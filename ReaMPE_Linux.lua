--[[
ReaMPE Linux prototype (7 Dec 2026)
Draw a pitch curve over ONE note in REAPER's MIDI editor: hold Ctrl+Alt and drag with the left mouse button, starting over a note that is
selected (or under the cursor). On release the curve is written as pitch bend on that note's channel (+-48 semitones, MPE style).
Needs: js_ReaScriptAPI, ReaImGui, SWS not needed. Timebase of the MIDI editor must be Beats.
Setup once: Preferences > Editing Behavior > Mouse Modifiers > "MIDI piano roll" > "Left drag" > Ctrl+Alt: set to "No action".
Run the script from the Action List (it keeps running; close its small window to stop).
Overlay: green line = your stroke, dashed grey = the note as this script computes it. If the grey box does not sit on the note, move
"Offset X/Y" in the window until it does and tell Claude the numbers.
]]
local info = debug.getinfo(1, "S")
local dir = info.source:match("^@(.*[/\\])") or ""
package.path = dir .. "?.lua;" .. package.path
local C = require("ReaMPE_core")

if not reaper.JS_Window_FindChildByID or not reaper.ImGui_CreateContext then
    reaper.MB("This script needs js_ReaScriptAPI and ReaImGui (install both with ReaPack).", "ReaMPE", 0)
    return
end

local ctx = reaper.ImGui_CreateContext("ReaMPE Linux")
local S = { enabled = true, xoff = 0, yoff = 62, min_ticks = 10, status = "waiting for a MIDI editor", range = 48, mod = 3 }   -- mod 1 = Ctrl+Alt, 2 = Win, 3 = Shift+Win
local ov = { bm = nil, roll = nil, w = 0, h = 0 }
local stroke = nil          -- { pts = {}, note = {...}, view = ..., rect = {...} }
local last_draw = 0
local written = nil      -- { note, events, t }: the last written curve, shown for a few seconds

-- ---------- helpers ----------
local function editor_state()
    local ed = reaper.MIDIEditor_GetActive()
    if not ed then return nil end
    local take = reaper.MIDIEditor_GetTake(ed)
    if not take or not reaper.ValidatePtr2(0, take, "MediaItem_Take*") then return nil end
    local roll = reaper.JS_Window_FindChildByID(ed, 1001)
    if not roll then return nil end
    local ok, l, t, r, b = reaper.JS_Window_GetClientRect(roll)
    if not ok then return nil end
    if t > b then t, b = b, t end
    return { ed = ed, take = take, roll = roll, l = l, t = t, w = r - l, h = b - t }
end

local function take_view(take)
    local item = reaper.GetMediaItemTake_Item(take)
    local ok, chunk = reaper.GetItemStateChunk(item, "", false)
    if not ok then return nil end
    local n = 0
    for i = 0, reaper.CountTakes(item) - 1 do
        if reaper.GetTake(item, i) == take then n = i break end
    end
    return C.parse_view(chunk, n)
end

local function note_info(take, idx)
    local ok, sel, muted, s, e, ch, pitch, vel = reaper.MIDI_GetNote(take, idx)
    if not ok then return nil end
    return { idx = idx, sel = sel, s = s, e = e, ch = ch, pitch = pitch }
end

-- the note to shape: a selected one that holds the cursor, else the note under the cursor, else the first selected
local function pick_note(take, mapper, px, py)
    local under, first_sel
    local ppq = mapper.ppq(px)
    local row = mapper.pitch_row(py)
    for i = 0, ({ reaper.MIDI_CountEvts(take) })[2] - 1 do
        local n = note_info(take, i)
        if n then
            if n.sel and not first_sel then first_sel = n end
            if n.pitch == row and ppq >= n.s and ppq <= n.e then
                if n.sel then return n end
                under = under or n
            end
        end
    end
    return under or first_sel
end

local function overlaps(a_s, a_e, b_s, b_e) return a_s < b_e and b_s < a_e end

-- the channel for the note: its own if no other note overlaps in time on it, else the first free one
local function choose_channel(take, note)
    local busy = {}
    for i = 0, ({ reaper.MIDI_CountEvts(take) })[2] - 1 do
        if i ~= note.idx then
            local n = note_info(take, i)
            if n and overlaps(note.s, note.e, n.s, n.e) then busy[n.ch] = true end
        end
    end
    if not busy[note.ch] then return note.ch end
    for ch = 0, 15 do if not busy[ch] then return ch end end
    return note.ch
end

local function write_curve(take, note, events)
    local ch = choose_channel(take, note)
    reaper.Undo_BeginBlock2(0)
    if ch ~= note.ch then reaper.MIDI_SetNote(take, note.idx, nil, nil, nil, nil, ch, nil, nil, true) end
    -- delete this channel's pitch bends inside the note (and the neutral reset just before it)
    local _, _, ncc = reaper.MIDI_CountEvts(take)
    for i = ncc - 1, 0, -1 do
        local ok, _, _, ppq, cmsg, cch = reaper.MIDI_GetCC(take, i)
        if ok and cmsg == 0xE0 and cch == ch and ppq >= note.s - 1 and ppq <= note.e then reaper.MIDI_DeleteCC(take, i) end
    end
    local function bend(ppq, v) reaper.MIDI_InsertCC(take, false, false, ppq, 0xE0, ch, v & 0x7F, v >> 7, true) end
    if note.s > 0 then bend(note.s - 1, 8192) end
    for _, e in ipairs(events) do bend(e.ppq, e.value) end
    bend(note.e, 8192)
    reaper.MIDI_Sort(take)
    reaper.Undo_EndBlock2(0, "ReaMPE: pitch curve on one note", -1)
    return ch
end

-- ---------- overlay ----------
local function ensure_overlay(st)
    if ov.roll ~= st.roll or ov.w ~= st.w or ov.h ~= st.h then
        if ov.bm then
            if ov.roll then reaper.JS_Composite_Unlink(ov.roll, ov.bm) end
            reaper.JS_LICE_DestroyBitmap(ov.bm)
        end
        ov.bm = reaper.JS_LICE_CreateBitmap(true, st.w, st.h)
        ov.roll, ov.w, ov.h = st.roll, st.w, st.h
    end
end
local function remove_overlay()
    if ov.bm then
        if ov.roll then reaper.JS_Composite_Unlink(ov.roll, ov.bm) end
        reaper.JS_LICE_DestroyBitmap(ov.bm)
        ov.bm, ov.roll = nil, nil
    end
end
local function thick(bm, x1, y1, x2, y2, col)
    for d = -1, 1 do
        reaper.JS_LICE_Line(bm, x1, y1 + d, x2, y2 + d, col, 1, "COPY", true)
        reaper.JS_LICE_Line(bm, x1 + d, y1, x2 + d, y2, col, 1, "COPY", true)
    end
end
local function dashed_rect(bm, x1, y1, x2, y2, col)
    local function seg(a, b, c, d) reaper.JS_LICE_Line(bm, a, b, c, d, col, 0.8, "COPY", false) end
    seg(x1, y1, x2, y1); seg(x1, y2, x2, y2); seg(x1, y1, x1, y2); seg(x2, y1, x2, y2)
end
local function draw(st, mapper, note, pts, curve)
    ensure_overlay(st)
    reaper.JS_LICE_Clear(ov.bm, 0)
    if note then
        local x1, x2 = mapper.x(note.s), mapper.x(note.e)
        local y1, y2 = mapper.y(note.pitch) - mapper.view.rowHeight / 2, mapper.y(note.pitch) + mapper.view.rowHeight / 2
        dashed_rect(ov.bm, x1, y1, x2, y2, 0xFFAAAAAA)
        reaper.JS_LICE_Line(ov.bm, x1, mapper.y(note.pitch), x2, mapper.y(note.pitch), 0xFF666666, 0.6, "COPY", false)
    end
    if pts and #pts > 1 then
        for i = 2, #pts do thick(ov.bm, pts[i - 1].x, pts[i - 1].y, pts[i].x, pts[i].y, 0xFF40FF70) end
    end
    if curve then
        local base = mapper.y(curve.note.pitch)
        local px, py
        for _, e in ipairs(curve.events) do
            local x, y = mapper.x(e.ppq), C.y_from_value(e.value, base, mapper.view.rowHeight)
            if px then thick(ov.bm, px, py, x, y, 0xFFFFD040) end
            px, py = x, y
        end
    end
    reaper.JS_Composite(st.roll, 0, 0, st.w, st.h, ov.bm, 0, 0, st.w, st.h, true)
    reaper.JS_Window_InvalidateRect(st.roll, 0, 0, st.w, st.h, false)
end

-- ---------- the loop ----------
local function frame()
    local st = editor_state()
    if not (S.enabled and st) then
        if ov.bm then remove_overlay() end
        stroke = nil
        S.status = st and "off" or "waiting for a MIDI editor"
        return
    end
    local view = take_view(st.take)
    if not view then S.status = "cannot read the editor view"; return end
    if not C.beats(view) then S.status = "set the MIDI editor timebase to Beats"; remove_overlay(); return end
    local mapper = C.new_mapper(view, S.xoff, S.yoff)
    local mx, my = reaper.GetMousePosition()
    local rx, ry = mx - st.l, my - st.t
    local inside = rx >= 0 and ry >= 0 and rx < st.w and ry < st.h
    local state = reaper.JS_Mouse_GetState(1 | 4 | 16 | 8 | 32)
    S.keys = state
    local want = (S.mod == 3) and (1 | 8 | 32) or (S.mod == 2) and (1 | 32) or (1 | 4 | 16)
    local gesture = (state & (1 | 4 | 16 | 8 | 32)) == want

    if gesture and not stroke and inside then
        local note = pick_note(st.take, mapper, rx, ry)
        if note then
            stroke = { pts = { { x = rx, y = ry } }, note = note, st = st }
            -- the baseline of the note: the row centre of its pitch
            S.status = string.format("drawing on note %d (pitch %d, channel %d)", note.idx, note.pitch, note.ch + 1)
        else
            S.status = "no note under the cursor and none selected"
        end
    elseif gesture and stroke then
        local rxx = math.max(0, math.min(st.w, rx)); local ryy = math.max(0, math.min(st.h, ry))
        local last = stroke.pts[#stroke.pts]
        if math.abs(last.x - rxx) >= 1 or math.abs(last.y - ryy) >= 1 then stroke.pts[#stroke.pts + 1] = { x = rxx, y = ryy } end
    elseif stroke and not gesture then
        local n = stroke.note
        local xl, xr = mapper.x(n.s), mapper.x(n.e)
        local bends = C.stroke_to_bends(stroke.pts, xl, xr, mapper.y(n.pitch), view.rowHeight)
        local events = C.bends_to_events(bends, n.s, n.e, S.min_ticks)
        if #events > 0 then
            local ch = write_curve(st.take, n, events)
            written = { note = n, events = events, t = reaper.time_precise() }
            S.status = string.format("wrote %d bends; note channel %d -> %d%s", #events, n.ch + 1, ch + 1, ch ~= n.ch and " (moved: overlap)" or "")
        end
        stroke = nil
    end

    local now = reaper.time_precise()
    if stroke or now - last_draw > 0.15 then
        last_draw = now
        local show = stroke and stroke.note
        if not show then
            -- the note the cursor is over, so you can see where the script thinks it is
            if inside then show = pick_note(st.take, mapper, rx, ry) end
        end
        if stroke then written = nil end
        draw(st, mapper, show, stroke and stroke.pts, written)
    end
end

local function gui()
    reaper.ImGui_SetNextWindowSize(ctx, 380, 230, reaper.ImGui_Cond_FirstUseEver())
    local visible, open = reaper.ImGui_Begin(ctx, "ReaMPE Linux prototype", true)
    if visible then
        local _, en = reaper.ImGui_Checkbox(ctx, "On (modifier + left drag over a note)", S.enabled); S.enabled = en
        if reaper.ImGui_RadioButton(ctx, "Ctrl+Alt", S.mod == 1) then S.mod = 1 end
        reaper.ImGui_SameLine(ctx)
        if reaper.ImGui_RadioButton(ctx, "Win key", S.mod == 2) then S.mod = 2 end
        reaper.ImGui_SameLine(ctx)
        if reaper.ImGui_RadioButton(ctx, "Shift+Win", S.mod == 3) then S.mod = 3 end
        reaper.ImGui_Text(ctx, string.format("mouse/key state: %d (1 left, 4 ctrl, 8 shift, 16 alt, 32 win)", S.keys or 0))
        local _, xo = reaper.ImGui_SliderInt(ctx, "Offset X", S.xoff, -100, 100); S.xoff = xo
        local _, yo = reaper.ImGui_SliderInt(ctx, "Offset Y", S.yoff, -150, 150); S.yoff = yo
        local _, mt = reaper.ImGui_SliderInt(ctx, "Min ticks", S.min_ticks, 1, 60); S.min_ticks = mt
        if reaper.ImGui_Button(ctx, "Clear curve") then written = nil end
        reaper.ImGui_Text(ctx, S.status)
        reaper.ImGui_End(ctx)
    end
    return open
end

local function main()
    local open = gui()
    frame()
    if open then reaper.defer(main) else remove_overlay() end
end
reaper.atexit(remove_overlay)
main()
