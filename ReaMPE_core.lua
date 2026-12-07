--[[
ReaMPE_core.lua (7 Dec 2026) -- the logic of the ReaMPE Linux prototype that does not need REAPER:
reading the editor's view from the item chunk, the mapping between screen pixels and PPQ / pitch, turning a drawn stroke into pitch
bend values, and thinning them to MIDI events. The ideas and the numbers follow reaper-mpe-main (src/view_state.h and src/curve.h);
this is a fresh Lua version, not a copy of its code.
]]
local M = {}

-- ---- the view of the MIDI editor, from the item chunk (undocumented CFGEDITVIEW / CFGEDIT, also used by js_Mouse editing scripts) ----
-- take_number: 0 for the first take. Returns { left, zoom, topPitch, rowHeight, timebase, lanesHeight } or nil.
function M.parse_view(chunk, take_number)
    take_number = take_number or 0
    local function next_take(from)
        local p = from
        while true do
            p = chunk:find("\nTAKE", p, true)
            if not p then return nil end
            local after = p + 5
            local c = chunk:sub(after, after)
            if c == "" or c == " " or c == "\n" or c == "\r" then return p end
            p = after
        end
    end
    local start = 1
    for _ = 1, take_number do
        start = next_take(start)
        if not start then return nil end
        start = start + 1
    end
    local stop = next_take(start)
    local section = chunk:sub(start, stop and (stop - 1) or #chunk)
    local view, edit, lanes = nil, nil, 0
    for line in section:gmatch("[^\r\n]+") do
        if line:sub(1, 12) == "CFGEDITVIEW " then view = line
        elseif line:sub(1, 8) == "CFGEDIT " then edit = line
        elseif line:sub(1, 8) == "VELLANE " then
            local _, h = line:match("^VELLANE (%S+) (%S+)")
            lanes = lanes + (tonumber(h) or 0)
        end
    end
    if not view or not edit then return nil end
    local v = {}
    for w in view:gmatch("%S+") do v[#v + 1] = w end
    local left, zoom, top, row = tonumber(v[2]), tonumber(v[3]), tonumber(v[4]), tonumber(v[5])
    if not (left and zoom and top and row) then return nil end
    local e = {}
    for w in edit:gmatch("%S+") do e[#e + 1] = w end
    local timebase = tonumber(e[20])          -- e[1] is the key, so the 19th value is e[20]
    if not timebase then return nil end
    if zoom <= 0 or row <= 0 then return nil end
    return { left = left, zoom = zoom, topPitch = 127 - top, rowHeight = row, timebase = math.floor(timebase), lanesHeight = lanes }
end

-- ---- the mapping. `conv` = { ppq_to_time = f, time_to_ppq = f } (only needed when the editor shows seconds, timebase not 0 or 4) ----
function M.beats(view) return view.timebase == 0 or view.timebase == 4 end
function M.new_mapper(view, xoff, yoff, conv)
    local m = { view = view, xoff = xoff or 0, yoff = yoff or 0 }
    function m.x(ppq)
        if M.beats(view) then return (ppq - view.left) * view.zoom + m.xoff end
        return (conv.ppq_to_time(ppq) - conv.ppq_to_time(view.left)) * view.zoom + m.xoff
    end
    function m.ppq(x)
        x = x - m.xoff
        if M.beats(view) then return view.left + x / view.zoom end
        return conv.time_to_ppq(conv.ppq_to_time(view.left) + x / view.zoom)
    end
    function m.y(pitch) return m.yoff + (view.topPitch - pitch + 0.5) * view.rowHeight end
    function m.pitch_row(y) return math.floor(view.topPitch + 0.5 - (y - m.yoff) / view.rowHeight + 0.5) end   -- the pitch whose row contains y
    return m
end

-- ---- pitch bend values ----
M.RANGE = 48       -- semitones the member channel's pitch bend covers (+-48, as in the MPE zone the extension expects)
function M.value_from_y(y, baseline_y, row_height)
    local v = math.floor(8192 + (baseline_y - y) / row_height / M.RANGE * 8192 + 0.5)
    if v < 0 then v = 0 elseif v > 16383 then v = 16383 end
    return v
end
function M.y_from_value(value, baseline_y, row_height)
    return baseline_y - (value - 8192) / 8192 * M.RANGE * row_height
end

-- A stroke (points {x, y} in pixels) -> { {f, value}, ... } with f from 0 to 1 over the note. Going back over earlier time repaints that
-- stretch with the newest stroke. The first and last value extend to the note's ends.
function M.stroke_to_bends(points, x_left, x_right, baseline_y, row_height)
    local out = {}
    if x_right <= x_left or #points == 0 then return out end
    local prev
    for _, p in ipairs(points) do
        local f = (p.x - x_left) / (x_right - x_left)
        if f < 0 then f = 0 elseif f > 1 then f = 1 end
        local value = M.value_from_y(p.y, baseline_y, row_height)
        if prev then
            local lo, hi = math.min(prev, f), math.max(prev, f)
            local k = 1
            while k <= #out do
                if out[k].f > lo and out[k].f < hi then table.remove(out, k) else k = k + 1 end
            end
        end
        prev = f
        local placed = false
        for k = 1, #out do
            if out[k].f == f then out[k].value = value; placed = true; break end
            if out[k].f > f then table.insert(out, k, { f = f, value = value }); placed = true; break end
        end
        if not placed then out[#out + 1] = { f = f, value = value } end
    end
    if #out == 1 then out = { { f = 0, value = out[1].value }, { f = 1, value = out[1].value } } end
    if out[1].f > 0 then table.insert(out, 1, { f = 0, value = out[1].value }) end
    if out[#out].f < 1 then out[#out + 1] = { f = 1, value = out[#out].value } end
    return out
end

-- bends -> MIDI events { {ppq, value} } on whole ticks inside the note; samples on the same tick are merged (the later wins, the note end
-- always wins on the last tick before note-off); thinned so a long stroke does not make thousands of events.
function M.bends_to_events(bends, note_start, note_end, min_ticks, min_delta)
    min_ticks, min_delta = min_ticks or 10, min_delta or 40
    local last_tick = math.max(note_start, math.ceil(note_end) - 1)
    local merged = {}
    for _, b in ipairs(bends) do
        local tick = math.floor(note_start + b.f * (note_end - note_start) + 0.5)
        if tick < note_start then tick = note_start elseif tick > last_tick then tick = last_tick end
        local n = #merged
        if n > 0 and merged[n].ppq == tick then merged[n].value = b.value else merged[n + 1] = { ppq = tick, value = b.value } end
    end
    local out = {}
    for i, e in ipairs(merged) do
        local keep = i == 1 or i == #merged
        if not keep then
            local l = out[#out]
            keep = (e.ppq - l.ppq >= min_ticks) or math.abs(e.value - l.value) >= min_delta
        end
        if keep then out[#out + 1] = e end
    end
    return out
end

-- value of a channel's pitch bend at a ppq: events sorted by ppq, linear between them; 8192 before the first.
function M.value_at(events, ppq)
    local n = #events
    if n == 0 or ppq < events[1].ppq then return 8192 end
    local lo, hi = 1, n
    while lo < hi do
        local mid = (lo + hi + 1) // 2
        if events[mid].ppq <= ppq then lo = mid else hi = mid - 1 end
    end
    local a, b = events[lo], events[lo + 1]
    if not b then return a.value end
    return a.value + (b.value - a.value) * (ppq - a.ppq) / (b.ppq - a.ppq)
end

-- ---- vibrato ----
-- baseline: events {ppq, value} of the note's existing curve (empty = neutral). set: depth (cents, peak), rate (Hz), start, ramp (fractions of
-- the note: nothing before `start`, rising linearly over `ramp`), a short fade-out over the last 5%. conv: { ppq_to_time, time_to_ppq }.
-- Returns events {ppq, value} on whole ticks inside the note (the last one before note-off), at most about 4096 of them.
M.VIB_DEFAULT = { depth = 35, rate = 5.5, start = 0.15, ramp = 0.35 }
function M.vibrato_events(note_s, note_e, baseline, set, conv)
    local t0, t1 = conv.ppq_to_time(note_s), conv.ppq_to_time(note_e)
    local dur = t1 - t0
    local last_tick = math.max(note_s, math.ceil(note_e) - 1)
    if dur <= 0 then return {} end
    local step = 1 / (math.max(set.rate, 0.1) * 16)
    if dur / step > 4096 then step = dur / 4096 end
    local out = {}
    local t = 0
    local function env(f)
        local e
        if f < set.start then e = 0
        elseif set.ramp <= 0 or f >= set.start + set.ramp then e = 1
        else e = (f - set.start) / set.ramp end
        if f > 0.95 then e = e * math.max(0, (1 - f) / 0.05) end
        return e
    end
    while true do
        local f = math.min(t / dur, 1)
        local tick = math.floor(conv.time_to_ppq(t0 + t) + 0.5)
        if tick < note_s then tick = note_s elseif tick > last_tick then tick = last_tick end
        local semis = set.depth / 100 * env(f) * math.sin(2 * math.pi * set.rate * t)
        local v = math.floor(M.value_at(baseline, tick) + semis / M.RANGE * 8192 + 0.5)
        if v < 0 then v = 0 elseif v > 16383 then v = 16383 end
        local n = #out
        if n > 0 and out[n].ppq == tick then out[n].value = v else out[n + 1] = { ppq = tick, value = v } end
        if t >= dur then break end
        t = math.min(t + step, dur)
    end
    return out
end

function M.serialize(events)
    local t = {}
    for i, e in ipairs(events) do t[i] = e.ppq .. ":" .. e.value end
    return table.concat(t, ";")
end

-- ---- preview ----
-- The curve a note plays: events = the channel's pitch bends sorted by ppq. Returns points {ppq, value} from note start to just before note
-- end, or nil when the note sits at neutral pitch all the way (nothing to show).
function M.curve_points(events, note_s, note_e, tolerance)
    tolerance = tolerance or 8
    local last = math.max(note_s, math.ceil(note_e) - 1)
    local pts = { { ppq = note_s, value = M.value_at(events, note_s) } }
    for _, e in ipairs(events) do
        if e.ppq > note_s and e.ppq < last then pts[#pts + 1] = { ppq = e.ppq, value = e.value } end
    end
    if last > note_s then pts[#pts + 1] = { ppq = last, value = M.value_at(events, last) } end
    local moved = false
    for _, p in ipairs(pts) do if math.abs(p.value - 8192) > tolerance then moved = true break end end
    return moved and pts or nil
end

return M
