--[[
MPEcreator_core.lua (7 Dec 2026) -- the logic of the MPEcreator that does not need REAPER:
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

-- Gaussian smoothing of a drawn curve: bends {f, value} (sorted by f); amount 0..1 (1 = a kernel width of 20% of the stroke's own extent).
-- Returns about 120 points over the same extent; the ends are kept (the kernel is renormalised at the edges).
function M.smooth_bends(bends, amount)
    if not amount or amount <= 0 or #bends < 3 then return bends end
    local f0, f1 = bends[1].f, bends[#bends].f
    local span = f1 - f0
    if span <= 0 then return bends end
    local n = 120
    local v, k = {}, 1
    for i = 1, n do
        local f = f0 + span * (i - 1) / (n - 1)
        while k < #bends - 1 and bends[k + 1].f < f do k = k + 1 end
        local a, b = bends[k], bends[k + 1]
        local t = (b.f > a.f) and math.max(0, math.min(1, (f - a.f) / (b.f - a.f))) or 0
        v[i] = a.value + (b.value - a.value) * t
    end
    local sig = amount * 0.2 * n          -- in samples
    local reach = math.max(1, math.ceil(3 * sig))
    local out = {}
    for i = 1, n do
        local sum, wsum = 0, 0
        for j = math.max(1, i - reach), math.min(n, i + reach) do
            local w = math.exp(-((i - j) ^ 2) / (2 * sig * sig))
            sum = sum + w * v[j]
            wsum = wsum + w
        end
        out[i] = { f = f0 + span * (i - 1) / (n - 1), value = math.floor(sum / wsum + 0.5) }
    end
    out[1].value, out[n].value = math.floor(v[1] + 0.5), math.floor(v[n] + 0.5)
    return out
end

-- Smooth only the points flagged `alt` (drawn while Alt was held): the smoothed curve is blended in where flagged points are, over a few
-- neighbouring points, so the stretch joins the raw part without a jump. Unflagged strokes are returned untouched.
function M.smooth_masked(bends, amount)
    local any = false
    for _, b in ipairs(bends) do if b.alt then any = true break end end
    if not any then return bends end
    local sm = M.smooth_bends(bends, amount)
    local function sm_at(f)
        if f <= sm[1].f then return sm[1].value end
        if f >= sm[#sm].f then return sm[#sm].value end
        local lo, hi = 1, #sm
        while hi - lo > 1 do local mid = (lo + hi) // 2; if sm[mid].f <= f then lo = mid else hi = mid end end
        local a, b = sm[lo], sm[hi]
        return a.value + (b.value - a.value) * (f - a.f) / (b.f - a.f)
    end
    local n, out = #bends, {}
    for i, b in ipairs(bends) do
        local cnt, tot = 0, 0
        for j = math.max(1, i - 3), math.min(n, i + 3) do tot = tot + 1; if bends[j].alt then cnt = cnt + 1 end end
        local w = cnt / tot
        out[i] = { f = b.f, value = math.floor(b.value * (1 - w) + sm_at(b.f) * w + 0.5) }
    end
    return out
end

-- value of a bend list { {f, value} } at f (linear between, flat outside)
function M.bends_at(b, f)
    local n = #b
    if n == 0 then return 8192 end
    if f <= b[1].f then return b[1].value end
    if f >= b[n].f then return b[n].value end
    local lo, hi = 1, n
    while hi - lo > 1 do local mid = (lo + hi) // 2; if b[mid].f <= f then lo = mid else hi = mid end end
    local x, y = b[lo], b[hi]
    if y.f == x.f then return y.value end
    return x.value + (y.value - x.value) * (f - x.f) / (y.f - x.f)
end
-- b0 everywhere, b1 between f_lo and f_hi, crossfaded over `edge` (in f) on both sides of that stretch. Both lists are evaluated at every f of both.
function M.bends_blend(b0, b1, f_lo, f_hi, edge)
    local fs, seen = {}, {}
    local function add(f) if not seen[f] then seen[f] = true; fs[#fs + 1] = f end end
    for _, b in ipairs(b0) do add(b.f) end
    for _, b in ipairs(b1) do if b.f >= f_lo - edge and b.f <= f_hi + edge then add(b.f) end end
    add(f_lo); add(f_hi)
    table.sort(fs)
    local out = {}
    for _, f in ipairs(fs) do
        local w
        if f >= f_lo and f <= f_hi then w = 1
        elseif edge > 0 and f < f_lo and f > f_lo - edge then w = (f - (f_lo - edge)) / edge
        elseif edge > 0 and f > f_hi and f < f_hi + edge then w = 1 - (f - f_hi) / edge
        else w = 0 end
        local v0 = M.bends_at(b0, f)
        out[#out + 1] = { f = f, value = math.floor(v0 + (M.bends_at(b1, f) - v0) * w + 0.5) }
    end
    return out
end

-- A stroke (points {x, y} in pixels) -> { {f, value}, ... } with f from 0 to 1 over the note. Going back over earlier time repaints that
-- stretch with the newest stroke. The first and last value extend to the note's ends.
function M.stroke_to_bends(points, x_left, x_right, baseline_y, row_height, smoothing, alt_only, tail)
    local out = {}
    if x_right <= x_left or #points == 0 then return out end
    local prev
    for _, p in ipairs(points) do
        local f = (p.x - x_left) / (x_right - x_left)
        if not tail then if f < 0 then f = 0 elseif f > 1 then f = 1 end end      -- tail: the stroke may start before and go on after the note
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
            if out[k].f == f then out[k].value = value; out[k].alt = p.alt; placed = true; break end
            if out[k].f > f then table.insert(out, k, { f = f, value = value, alt = p.alt }); placed = true; break end
        end
        if not placed then out[#out + 1] = { f = f, value = value, alt = p.alt } end
    end
    if smoothing and smoothing > 0 and #out >= 3 then
        if alt_only then out = M.smooth_masked(out, smoothing) else out = M.smooth_bends(out, smoothing) end
    end
    if #out == 1 then out = { { f = 0, value = out[1].value }, { f = 1, value = out[1].value } } end
    if out[1].f > 0 and not tail then table.insert(out, 1, { f = 0, value = out[1].value }) end      -- (with a tail the stroke starts where it was drawn)
    if out[#out].f < 1 then out[#out + 1] = { f = 1, value = out[#out].value } end
    return out
end

-- bends -> MIDI events { {ppq, value} } on whole ticks inside the note; samples on the same tick are merged (the later wins, the note end
-- always wins on the last tick before note-off); thinned so a long stroke does not make thousands of events.
function M.bends_to_events(bends, note_start, note_end, min_ticks, min_delta, tail)
    min_ticks, min_delta = min_ticks or 10, min_delta or 40
    local last_tick = math.max(note_start, math.ceil(note_end) - 1)
    local merged = {}
    for _, b in ipairs(bends) do
        local tick = math.floor(note_start + b.f * (note_end - note_start) + 0.5)
        if tick < note_start and not tail then tick = note_start elseif tick > last_tick and (not tail or b.f <= 1) then tick = last_tick end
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

-- Vibrato with a free envelope: a sine at `rate` Hz over [lo, hi] (ppq) on top of `base` (events of the curve under it, may be empty). env = nil:
-- a flat depth of `depth` cents. Otherwise env = { {ppq, cents}, ... } sorted by ppq: the depth (peak, in cents) over time, linear in between and 0
-- outside the first and last point. The depth falls to 0 over the last half cycle, so the pitch ends on the curve under it (nothing odd holds
-- after note-off). Returns events {ppq, value} on whole ticks, at most about 4096.
function M.vibrato_envelope(base, lo, hi, env, depth, rate, conv)
    lo, hi = math.ceil(lo), math.floor(hi)
    local t0, t1 = conv.ppq_to_time(lo), conv.ppq_to_time(hi)
    local dur = t1 - t0
    if dur <= 0 then return {} end
    rate = math.max(rate, 0.1)
    local dt = 1 / (rate * 16)
    if dur / dt > 4096 then dt = dur / 4096 end
    local half_cycle = 0.5 / rate
    local function cents_at(ppq)
        if not env then return depth end
        local n = #env
        if n == 0 or ppq < env[1].ppq or ppq > env[n].ppq then return 0 end
        local a, b = 1, n
        while a < b do
            local mid = (a + b + 1) // 2
            if env[mid].ppq <= ppq then a = mid else b = mid - 1 end
        end
        local p, q = env[a], env[a + 1]
        if not q or q.ppq == p.ppq then return p.cents end
        return p.cents + (q.cents - p.cents) * (ppq - p.ppq) / (q.ppq - p.ppq)
    end
    local out = {}
    local t = 0
    while true do
        local ppq_f = conv.time_to_ppq(t0 + t)
        local tick = math.max(lo, math.min(hi, math.floor(ppq_f + 0.5)))
        local c = math.max(0, math.min(600, cents_at(ppq_f)))
        local taper = math.min(1, (dur - t) / half_cycle)
        local semis = c / 100 * taper * math.sin(2 * math.pi * rate * t)
        local v = math.floor(M.value_at(base, tick) + semis / M.RANGE * 8192 + 0.5)
        v = math.max(0, math.min(16383, v))
        local m = #out
        if m > 0 and out[m].ppq == tick then out[m].value = v else out[m + 1] = { ppq = tick, value = v } end
        if t >= dur then break end
        t = math.min(t + dt, dur)
    end
    return out
end

-- Vibrato stronger / weaker over a stretch [lo, hi] (ppq). The wobble is what remains of the curve after its own average over one cycle of
-- `set.rate` is taken off. mode "less": wobble / (1 + step). mode "more": wobble * (1 + step) (at most 600 cents); where there is hardly any
-- wobble yet, a new vibrato of set.depth is added instead, its ramp-in and fade-out measured inside the stretch.
-- Returns events {ppq, value} over the stretch.
function M.vibrato_scale(existing, lo, hi, mode, set, conv, step)

    lo, hi = math.ceil(lo), math.floor(hi)                       -- whole ticks
    local t0, t1 = conv.ppq_to_time(lo), conv.ppq_to_time(hi)
    local dur = t1 - t0
    if dur <= 0 then return {} end
    local rate = math.max(set.rate, 0.1)
    local dt = 1 / (rate * 16)
    if dur / dt > 4096 then dt = dur / 4096 end
    local n = math.max(1, math.floor(dur / dt + 0.5))
    local W = math.max(1, math.floor(1 / rate / dt + 0.5))      -- samples in one cycle
    local half = W // 2
    local vals = {}
    for i = -half, n + half do vals[i + half + 1] = M.value_at(existing, conv.time_to_ppq(t0 + i * dt)) end
    local pre = { 0 }                                           -- prefix sums
    for i = 1, #vals do pre[i + 1] = pre[i] + vals[i] end
    local avg, wob, amp = {}, {}, 0
    for i = 0, n do
        local a, b = i + 1, i + W                                -- window of W samples centred on i (index shift: sample i is vals[i + half + 1])
        local lo_i, hi_i = math.max(1, a), math.min(#vals, b)
        avg[i] = (pre[hi_i + 1] - pre[lo_i]) / (hi_i - lo_i + 1)
        wob[i] = vals[i + half + 1] - avg[i]
        amp = math.max(amp, math.abs(wob[i]))
    end
    local du = set.depth / 100 / M.RANGE * 8192
    local cap = 6 * 8192 / M.RANGE
    local add = mode == "more" and amp < 0.25 * du
    local k = mode == "less" and 1 / (1 + step) or 1 + step
    local function env(f)
        local e
        if f < set.start then e = 0
        elseif set.ramp <= 0 or f >= set.start + set.ramp then e = 1
        else e = (f - set.start) / set.ramp end
        if f > 0.95 then e = e * math.max(0, (1 - f) / 0.05) end
        return e
    end
    local out = {}
    for i = 0, n do
        local t = i * dt
        local v
        if add then
            v = vals[i + half + 1] + du * env(i / n) * math.sin(2 * math.pi * rate * t)
        else
            local w = wob[i] * k
            if mode == "more" and math.abs(w) > cap then w = (w < 0 and -cap or cap) end
            v = avg[i] + w
        end
        v = math.max(0, math.min(16383, math.floor(v + 0.5)))
        local tick = math.max(lo, math.min(hi, math.floor(conv.time_to_ppq(t0 + t) + 0.5)))
        local m = #out
        if m > 0 and out[m].ppq == tick then out[m].value = v else out[m + 1] = { ppq = tick, value = v } end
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

-- ---- handles (Smooth tool) ----
-- A curve as control points ctl = { {f = 0..1 along the note, value = 0..16383, shape = optional}, ... }, first f = 0, last f = 1, at most
-- CTL_MAX. `shape` sits on the LEFT point of a segment: a bow in pitch-bend units (positive = up) added to the segment's curve.
M.CTL_MAX = math.huge          -- no cap: curves imported from ReaCat / ReaNvelope must keep their points (the Reduce slider thins them)

local function rdp_keep(xs, ys, eps)
    local n = #xs
    local keep = { [1] = true, [n] = true }
    local stack = { { 1, n } }
    while #stack > 0 do
        local seg = table.remove(stack)
        local a, b = seg[1], seg[2]
        if b - a > 1 then
            local dmax, idx = -1, nil
            for k = a + 1, b - 1 do
                local t = (xs[k] - xs[a]) / (xs[b] - xs[a])
                local d = math.abs(ys[k] - (ys[a] + t * (ys[b] - ys[a])))
                if d > dmax then dmax, idx = d, k end
            end
            if dmax > eps then
                keep[idx] = true
                stack[#stack + 1] = { a, idx }
                stack[#stack + 1] = { idx, b }
            end
        end
    end
    return keep
end

-- points {ppq, value} (see curve_points) -> control points, thinned until there are at most `maxn`
function M.ctl_from_curve(pts, note_s, note_e, maxn, eps0)
    maxn = math.min(maxn or M.CTL_MAX, M.CTL_MAX)
    if not pts or #pts < 2 then
        return { { f = 0, value = pts and pts[1] and pts[1].value or 8192 }, { f = 1, value = pts and pts[1] and pts[1].value or 8192 } }
    end
    local xs, ys = {}, {}
    local span = math.max(1, note_e - note_s)
    for i, p in ipairs(pts) do xs[i] = (p.ppq - note_s) / span; ys[i] = p.value end
    xs[1] = 0
    xs[#xs] = 1
    local eps = eps0 or 30
    local keep
    repeat
        keep = rdp_keep(xs, ys, eps)
        local c = 0
        for _ in pairs(keep) do c = c + 1 end
        if c <= maxn then break end
        eps = eps * 1.5
    until false
    local ctl = {}
    for i = 1, #xs do if keep[i] and (#ctl == 0 or xs[i] > ctl[#ctl].f) then ctl[#ctl + 1] = { f = xs[i], value = ys[i] } end end
    return ctl
end

local function tangents(ctl)
    local n, m, d = #ctl, {}, {}
    if n == 1 then return { 0 } end
    for k = 1, n - 1 do d[k] = (ctl[k + 1].value - ctl[k].value) / (ctl[k + 1].f - ctl[k].f) end
    m[1], m[n] = d[1], d[n - 1]
    for k = 2, n - 1 do
        if d[k - 1] * d[k] <= 0 then m[k] = 0
        else
            local h0, h1 = ctl[k].f - ctl[k - 1].f, ctl[k + 1].f - ctl[k].f
            local w1, w2 = 2 * h1 + h0, h1 + 2 * h0
            m[k] = (w1 + w2) / (w1 / d[k - 1] + w2 / d[k])
        end
    end
    return m
end

local function seg_value(ctl, m, i, u, smooth)
    local a, b = ctl[i], ctl[i + 1]
    local v
    if not smooth then v = a.value + (b.value - a.value) * u
    else
        local h = b.f - a.f
        local u2, u3 = u * u, u * u * u
        v = (2 * u3 - 3 * u2 + 1) * a.value + (u3 - 2 * u2 + u) * h * m[i] + (-2 * u3 + 3 * u2) * b.value + (u3 - u2) * h * m[i + 1]
    end
    if a.shape then
        v = v + a.shape * math.sin(math.pi * u)
        if a.value ~= b.value then      -- a rising or falling segment stays between its two end values
            local lo, hi = math.min(a.value, b.value), math.max(a.value, b.value)
            if v < lo then v = lo elseif v > hi then v = hi end
        end
    end
    return v
end

local function clamp_bend(v)
    v = math.floor(v + 0.5)
    if v < 0 then return 0 elseif v > 16383 then return 16383 end
    return v
end

function M.ctl_value(ctl, f, smooth)
    local n = #ctl
    if f <= ctl[1].f then return ctl[1].value end
    if f >= ctl[n].f then return ctl[n].value end
    local m = tangents(ctl)
    for i = 1, n - 1 do
        if f <= ctl[i + 1].f then return seg_value(ctl, m, i, (f - ctl[i].f) / (ctl[i + 1].f - ctl[i].f), smooth) end
    end
    return ctl[n].value
end

-- bends {f, value} for writing; straight segments need only their end points, curved ones are sampled `per_seg` times
function M.ctl_sample(ctl, smooth, per_seg)
    per_seg = per_seg or 16
    local m = tangents(ctl)
    local out = {}
    for i = 1, #ctl - 1 do
        local a, b = ctl[i], ctl[i + 1]
        local k = (smooth or a.shape) and per_seg or 1
        for j = 0, k - 1 do
            out[#out + 1] = { f = a.f + (b.f - a.f) * j / k, value = clamp_bend(seg_value(ctl, m, i, j / k, smooth)) }
        end
    end
    out[#out + 1] = { f = 1, value = clamp_bend(ctl[#ctl].value) }
    return out
end

local function flat(ctl, i) return ctl[i].value == ctl[i + 1].value end
function M.move_handle(ctl, i, f, value)
    local n = #ctl
    if value < 0 then value = 0 elseif value > 16383 then value = 16383 end
    if i > 1 and i < n then
        local lo, hi = ctl[i - 1].f + 0.002, ctl[i + 1].f - 0.002
        if f < lo then f = lo elseif f > hi then f = hi end
        ctl[i].f = f
    end
    local before_l, before_r = i > 1 and flat(ctl, i - 1), i < n and flat(ctl, i)
    ctl[i].value = value
    if i > 1 and before_l ~= flat(ctl, i - 1) then ctl[i - 1].shape = nil end
    if i < n and before_r ~= flat(ctl, i) then ctl[i].shape = nil end
end

-- adds a handle on the curve at f; returns its index, or nil (too close to a neighbour, or already at the maximum)
function M.add_handle(ctl, f, smooth)
    if #ctl >= M.CTL_MAX then return nil end
    for i = 1, #ctl - 1 do
        if f > ctl[i].f + 0.01 and f < ctl[i + 1].f - 0.01 then
            local v = clamp_bend(M.ctl_value(ctl, f, smooth))
            ctl[i].shape = nil
            table.insert(ctl, i + 1, { f = f, value = v })
            return i + 1
        end
    end
    return nil
end

function M.delete_handle(ctl, i)
    if i <= 1 or i >= #ctl then return false end
    table.remove(ctl, i)
    ctl[i - 1].shape = nil
    return true
end

-- the bow of segment i (between handle i and i+1), added to its curve with the shape of a half sine: bow = pitch-bend units at the middle,
-- positive = up. Rising/falling segments cannot leave the range between their two end values.
function M.set_shape(ctl, i, base_shape, up_units)
    ctl[i].shape = (base_shape or 0) + up_units
end

-- fewer control points: pct 0 = all of them, 100 = a coarse outline. The two ends stay. Points that lie (almost) on the line between their
-- neighbours go first (the pitch error allowed grows with pct, in bend units).
function M.ctl_reduce(ctl, pct)
    if pct <= 0 or #ctl <= 2 then return M.copy_ctl(ctl) end
    local xs, ys = {}, {}
    for i, h in ipairs(ctl) do xs[i] = h.f; ys[i] = h.value end
    local eps = (pct / 100) ^ 2 * 2000
    local keep = rdp_keep(xs, ys, eps)
    local out = {}
    for i, h in ipairs(ctl) do if keep[i] then out[#out + 1] = { f = h.f, value = h.value } end end
    return out
end


-- ---- a ReaCat curve (points t, v both 0..1, shape of each segment) as a list of samples ----
-- Every point is kept. A segment with a curved shape (2 slow start/end, 3 fast start, 4 fast end, 5 cubic) gets `per` extra samples; a step
-- (shape 1) holds its value until just before the next point (the extra sample is at t of the next point minus `eps`).
local function seg_curve(a, b, u)
    local sh = a.shape or 0
    if sh == 1 then return a.v end
    if sh == 2 then u = u * u * (3 - 2 * u)
    elseif sh == 3 then u = 1 - (1 - u) * (1 - u)
    elseif sh == 4 then u = u * u
    elseif sh == 5 then
        local c1 = a.c1 or (a.v + (b.v - a.v) / 3)
        local c2 = a.c2 or (a.v + (b.v - a.v) * 2 / 3)
        local w = 1 - u
        return w * w * w * a.v + 3 * w * w * u * c1 + 3 * w * u * u * c2 + u * u * u * b.v
    end
    return a.v + (b.v - a.v) * u
end
function M.curve_samples(points, per, eps)
    per, eps = per or 12, eps or 1e-6
    local pts = {}
    for i, p in ipairs(points or {}) do pts[i] = p end
    table.sort(pts, function(a, b) return a.t < b.t end)
    local out = {}
    for i, a in ipairs(pts) do
        out[#out + 1] = { t = a.t, v = a.v }
        local b = pts[i + 1]
        if b then
            local sh = a.shape or 0
            if sh == 1 then
                if b.t - eps > a.t then out[#out + 1] = { t = b.t - eps, v = a.v } end
            elseif sh >= 2 then
                for k = 1, per do
                    local u = k / (per + 1)
                    out[#out + 1] = { t = a.t + (b.t - a.t) * u, v = seg_curve(a, b, u) }
                end
            end
        end
    end
    return out
end

function M.copy_ctl(ctl)
    local c = {}
    for i, h in ipairs(ctl) do c[i] = { f = h.f, value = h.value, shape = h.shape } end
    return c
end

-- ---- editing only a part of a note ----
-- existing: the channel's bends (sorted, may be empty); new_events: the full-note curve a tool made. Returns events over the whole note in
-- which only [lo, hi) follows the new curve (blended in over `edge` ticks at both ends, so there is no jump), and the rest is the existing
-- curve (sampled at its own events). Values are always read by linear interpolation.
-- first (optional, default note_s): the earliest tick the edit may reach, before the note start (a lead-in); events before it are not touched
function M.limit_events(existing, new_events, note_s, note_e, lo, hi, edge, tail, first)
    first = first or note_s
    local last = math.max(note_s, math.ceil(note_e) - 1)
    if tail and tail > last then last = math.floor(tail) end
    lo, hi = math.max(first, math.floor(lo)), math.min(last + 1, math.floor(hi))
    edge = math.max(1, math.min(edge or 60, (hi - lo) // 3))
    local at = { [first] = true, [last] = true, [lo] = true, [math.max(first, hi - 1)] = true, [math.min(last, lo + edge)] = true, [math.max(first, hi - edge)] = true }
    for _, e in ipairs(existing) do if e.ppq >= first and e.ppq <= last then at[e.ppq] = true end end
    for _, e in ipairs(new_events) do if e.ppq >= lo and e.ppq < hi then at[e.ppq] = true end end
    local ticks = {}
    for t in pairs(at) do ticks[#ticks + 1] = t end
    table.sort(ticks)
    local out = {}
    for _, t in ipairs(ticks) do
        local ex = M.value_at(existing, t)
        local v = ex
        if t >= lo and t < hi then
            local w = math.min(1, (t - lo + 1) / edge, (hi - t) / edge)
            if w < 0 then w = 0 end
            v = ex * (1 - w) + M.value_at(new_events, t) * w
        end
        v = math.floor(v + 0.5)
        if v < 0 then v = 0 elseif v > 16383 then v = 16383 end
        out[#out + 1] = { ppq = t, value = v }
    end
    return out
end

-- ---- release tails ----
-- The release tail of a note: the chain of pitch bends that follow note-off on its channel. events = the channel's bends sorted by ppq. The chain
-- goes on while the next event is at most `gap` ticks after the previous one, stops after a neutral jump (a neutral bend right after a bent one),
-- and never passes `lim`. Returns the ppq of the last event of the tail, or nil when there is none.
function M.tail_chain(events, note_e, lim, gap)
    local prev, last, prev_neutral = note_e, nil, true
    for _, e in ipairs(events) do
        if e.ppq >= note_e then
            if e.ppq > lim or e.ppq - prev > gap then break end
            local neutral = math.abs(e.value - 8192) <= 8
            last = e.ppq
            if neutral and not prev_neutral and e.ppq - prev <= 1 then break end      -- the jump back to neutral ends the tail
            prev, prev_neutral = e.ppq, neutral
        end
    end
    return last
end

return M
