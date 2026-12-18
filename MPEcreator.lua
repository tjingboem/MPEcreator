--[[
MPEcreator (7 Dec 2026)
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
local C = require("MPEcreator_core")

-- ReaCat: the catalogue the curves come from (ReaNvelopes sends there too). Optional: without the two files the Import menu does not show.
local ReaCatRx = (function()
    local ok, Cat = pcall(dofile, dir .. "ReaCat.lua")
    if not ok or type(Cat) ~= "table" then return nil end
    package.loaded["ReaCat"] = Cat
    local ok2, Picker = pcall(dofile, dir .. "ReaCatPicker.lua")
    if not ok2 or type(Picker) ~= "table" then return nil end
    return { Cat = Cat, Picker = Picker, st = Picker.new() }
end)()
local assign_req = false
local glide_req = false
local glide_preset_req = nil          -- the name of a glide curve preset the Tools tab asked for
local import_req = nil          -- a curve taken from ReaCat, waiting for the next frame (which knows the box)

if not reaper.JS_Window_FindChildByID or not reaper.ImGui_CreateContext then
    reaper.MB("This script needs js_ReaScriptAPI and ReaImGui (install both with ReaPack).", "MPEcreator", 0)
    return
end

-- count the undo steps this script creates (REAPER keeps them all in memory; a long session with many strokes and trial writes slows it down)
local undo_count, undo_last = 0, ""
do
    local orig = reaper.Undo_EndBlock2
    reaper.Undo_EndBlock2 = function(proj, label, flags)
        undo_count = undo_count + 1
        undo_last = label or ""
        return orig(proj, label, flags)
    end
end
local ctx = reaper.ImGui_CreateContext("MPEcreator")
local status_font = nil          -- a larger font for the red status line (made and attached once, as ReaSnap does; guarded so that no version can stop the script)
do
    local okf, f = pcall(reaper.ImGui_CreateFont, "sans-serif")
    if okf and f and pcall(reaper.ImGui_Attach, ctx, f) then status_font = f end
end
local S = { enabled = true, xoff = 0, yoff = 62, min_ticks = 10, status = "waiting for a MIDI editor", range = 48, mod = 3, tool = 1, members_only = true, show = true, straight = false, limit = false, smooth_amt = 0, keep_channels = false, hold_on = true, hold_s = 2.0, show_box = true, runup = false, write_now = false, reduce = 0, glide_order = "pitch", lift_preset = 1, smooth_btn = 7, show_sel = true, snap = true, snap_r = 10,
           }   -- tool 1 Freehand, 2 Flat, 4 Points, 6 Glide   -- mod 1 = Ctrl+Alt, 2 = Win, 3 = Shift+Win, 4 = an F-key (S.fkey)
local saved_range = tonumber(reaper.GetExtState("MPEcreator", "range")) or tonumber(reaper.GetExtState("ReaMPE", "range"))   -- (the old name as fallback)
S.lift_preset = tonumber(reaper.GetExtState("MPEcreator", "lift_preset")) or 1
-- AutoConnect (Connect notes): three seeds (0 = a new random one each time), reach, the share of notes that stay unconnected, and the allowed shapes
S.lay = require("MPEcreator_layout")          -- where the widgets of the main page sit (made from a ReaLayout layout by tools/make_layout_lua.py)
-- the window is 350 x 400 (his size, 16 Dec 2026); the layout was drawn 360 wide, so every x and width is squeezed into the window once here
-- (from the left padding of 8 to 8 from the right edge; on Settings also clear of the scrollbar, that page scrolls)
S.win_w, S.win_h = 350, 400
do
    local L = S.lay
    local function squeeze(part, right)
        if type(part) ~= "table" then return end
        local k = (right - 8) / ((L.width or 360) - 16)
        local function one(e) if type(e) == "table" and e.x then e.x = 8 + (e.x - 8) * k; if e.w then e.w = e.w * k end end end
        for key, e in pairs(part) do
            if key == "seps" then for _, l in ipairs(e) do one(l) end elseif key ~= "width" then one(e) end
        end
        part.width = S.win_w
    end
    squeeze(L.common, S.win_w - 8); squeeze(L.freehand, S.win_w - 8); squeeze(L.connect, S.win_w - 8)
    squeeze(L.history, S.win_w - 8); squeeze(L.settings, S.win_w - 8 - 14)
    L.width = S.win_w
end
S.ac_list = { { "straight", "Straight" }, { "ease_in", "Slow start" }, { "ease_out", "Slow end" }, { "s_curve", "S-curve" }, { "s_reverse", "Reverse S" } }
do
    local function num(k, d) local v = tonumber(reaper.GetExtState("MPEcreator", k)); return v or d end
    S.ac_seed_a, S.ac_seed_b, S.ac_seed_c = num("ac_a", 0), num("ac_b", 0), num("ac_c", 0)
    S.ac_reach, S.ac_skip = num("ac_reach", 3), num("ac_skip", 25)
    S.ac_shapes = {}
    local str = reaper.GetExtState("MPEcreator", "ac_shapes")
    for _, sh in ipairs(S.ac_list) do S.ac_shapes[sh[1]] = (str == "") and true or (str:find(sh[1], 1, true) ~= nil) end
end
S.ac_used = nil          -- the seeds the last AutoConnect really used { a, b, c }
-- ---------- ReaSnap Integration Contract (optional: MPEcreator works completely without ReaSnap) ----------
-- Only the AutoConnect settings (the three seeds that were used, reach, unconnected %, the allowed shapes) are part of it, not all MPEcreator settings.
-- Piece 1 own serializer (no load(), a few key=value lines), piece 2 instance number, piece 3 the settings go on the item at the Apply of an AutoConnect
-- (item P_EXT "MPEcreator_ItemSettings", base64, the same format as in the other tools), piece 4 pending settings at startup, piece 5 Close All.
-- Everything lives in S.rs (the main chunk is at the limit of 200 local variables).
S.rs = { number = nil, identity = nil, birth = reaper.time_precise(), last_check = 0 }
do
    local R = S.rs
    local n = reaper.GetExtState("ReaSculpt_Registry", "pending_MPEcreator_instance_number")
    if n ~= "" then R.number = tonumber(n); reaper.SetExtState("ReaSculpt_Registry", "pending_MPEcreator_instance_number", "", false) end
    local id = reaper.GetExtState("ReaSculpt_Registry", "pending_MPEcreator_project_identity")
    if id ~= "" then R.identity = id; reaper.SetExtState("ReaSculpt_Registry", "pending_MPEcreator_project_identity", "", false) end
    local A = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
    function R.b64enc(str)
        local out = {}
        for i = 1, #str, 3 do
            local a, b, c = str:byte(i, i + 2)
            local v = (a << 16) | ((b or 0) << 8) | (c or 0)
            local c1, c2, c3, c4 = (v >> 18) & 63, (v >> 12) & 63, (v >> 6) & 63, v & 63
            out[#out + 1] = A:sub(c1 + 1, c1 + 1) .. A:sub(c2 + 1, c2 + 1) .. (b and A:sub(c3 + 1, c3 + 1) or "=") .. (c and A:sub(c4 + 1, c4 + 1) or "=")
        end
        return table.concat(out)
    end
    -- the settings of an AutoConnect as text
    function R.encode(a, b, c, reach, skip, shapes)
        local t = {}
        for _, sh in ipairs(S.ac_list) do if shapes[sh[1]] then t[#t + 1] = sh[1] end end
        return string.format("MPEcreator.AutoConnect.v1\na=%d\nb=%d\nc=%d\nreach=%d\nskip=%d\nshapes=%s\n", a, b, c, reach, skip, table.concat(t, ","))
    end
    -- the text back to values (checked and clamped); nil when it is not ours
    function R.decode(str)
        if type(str) ~= "string" or str:sub(1, 25) ~= "MPEcreator.AutoConnect.v1" then return nil end
        local function num(k, lo, hi) local v = tonumber(str:match("\n" .. k .. "=(%d+)")); if not v then return nil end; return math.max(lo, math.min(hi, v)) end
        local a, b, c, reach, skip = num("a", 0, 9999), num("b", 0, 9999), num("c", 0, 9999), num("reach", 1, 8), num("skip", 0, 100)
        if not (a and b and c and reach and skip) then return nil end
        local shapes, list = {}, str:match("\nshapes=([^\n]*)") or ""
        for _, sh in ipairs(S.ac_list) do shapes[sh[1]] = (("," .. list .. ","):find("," .. sh[1] .. ",", 1, true) ~= nil) end
        return { a = a, b = b, c = c, reach = reach, skip = skip, shapes = shapes }
    end
    -- piece 3: at the Apply of an AutoConnect the settings go on the item (the seeds that were really used)
    function R.write_item(take, G)          -- G: the glide being applied; its cfg = the settings of the Connect! that made it (17 Dec 2026: also after
        -- going back in the History to an earlier Connect!, and when the sliders were changed after it)
        local c = G and G.cfg
        if not c and S.ac_used then c = { S.ac_used[1], S.ac_used[2], S.ac_used[3], S.ac_reach, S.ac_skip, S.ac_shapes } end
        if not (c and take) then return end
        local item = reaper.GetMediaItemTake_Item(take)
        if not item then return end
        reaper.GetSetMediaItemInfo_String(item, "P_EXT:MPEcreator_ItemSettings",
            "b64:" .. R.b64enc(R.encode(c[1], c[2], c[3], c[4], c[5], c[6])), true)
        -- the journal line of this Connect!: the seeds that were used, Reach, Unconnected, the allowed shapes, how many connections
        local shapes, n = {}, 0
        for name, on in pairs(c[6] or {}) do if on then shapes[#shapes + 1] = tostring(name) end end
        table.sort(shapes)
        for _, it in ipairs(G and G.items or {}) do if it.touched then n = n + 1 end end
        S.journal_write(take, "Connect!", { seeds = string.format("%s,%s,%s", tostring(c[1]), tostring(c[2]), tostring(c[3])), reach = c[4],
            unconnected = tostring(c[5]) .. "%", shapes = shapes, connections = n })
    end
    -- piece 4: settings that ReaSnap hands over when it reopens MPEcreator for a snapshot
    local pending = reaper.GetExtState("ReaSculpt_Registry", "pending_MPEcreator_settings")
    if pending ~= "" then
        reaper.SetExtState("ReaSculpt_Registry", "pending_MPEcreator_settings", "", false)
        local d = R.decode(pending)
        if d then
            S.ac_seed_a, S.ac_seed_b, S.ac_seed_c, S.ac_reach, S.ac_skip, S.ac_shapes = d.a, d.b, d.c, d.reach, d.skip, d.shapes
            local t = {}
            for _, sh in ipairs(S.ac_list) do if d.shapes[sh[1]] then t[#t + 1] = sh[1] end end
            for k, v in pairs({ ac_a = d.a, ac_b = d.b, ac_c = d.c, ac_reach = d.reach, ac_skip = d.skip }) do reaper.SetExtState("MPEcreator", k, tostring(v), true) end
            reaper.SetExtState("MPEcreator", "ac_shapes", table.concat(t, ","), true)
            S.status = string.format("Connect! settings restored by ReaSnap: seeds %d / %d / %d, reach %d, %d%% unconnected", d.a, d.b, d.c, d.reach, d.skip)
        end
    end
    -- piece 5: Close All (only an instance that ReaSnap launched has a project identity); checked about four times a second
    function R.close_asked()
        if not R.identity then return false end
        local now = reaper.time_precise()
        if now - R.last_check < 0.25 then return false end
        R.last_check = now
        local raw = reaper.GetExtState("ReaSculpt_Registry", "close_MPEcreator_signal")
        if raw == "" then return false end
        local proj, t = raw:match("^(.-)|([%d%.]+)$")
        t = tonumber(t)
        return proj == R.identity and t ~= nil and t > R.birth
    end
end
S.show_release = reaper.GetExtState("MPEcreator", "show_release") == "1"          -- the flat line of the release and its drop to neutral: hidden unless he switched it on (remembered)
S.runup = reaper.GetExtState("MPEcreator", "runup") == "1"
-- Curves in channel colours (16 Dec 2026, his request): a written curve takes the colour of its note's channel, as REAPER draws the note.
-- The colours come from the MIDI editor's default note colour map (Preferences > MIDI editor > default color map, reaper.ini
-- `mididefcolormap`, a .png): its last 16 columns are the 16 channels, row 0 is the plain colour of an unselected note. No colour map
-- set, or a file that cannot be read: the old yellow. Checked again every 2 s, so a change in Preferences is followed.
S.chan_col = reaper.GetExtState("MPEcreator", "chan_color") ~= "0"          -- default on (remembered)
S.keep_channels = reaper.GetExtState("MPEcreator", "keep_ch") == "1"          -- Never move notes to another channel: default off (remembered, 17 Dec 2026)
S.cmap = { path = nil, cols = nil, checked = -1 }
function S.chan_colors()
    local now = reaper.time_precise()
    if now - S.cmap.checked < 2 then return S.cmap.cols end
    S.cmap.checked = now
    local path = reaper.get_config_var_string and select(2, reaper.get_config_var_string("mididefcolormap")) or ""
    if path == S.cmap.path then return S.cmap.cols end
    S.cmap.path, S.cmap.cols = path, nil
    if path ~= "" and reaper.JS_LICE_LoadPNG then
        local bm = reaper.JS_LICE_LoadPNG(path)
        if bm then
            local w, h = reaper.JS_LICE_GetWidth(bm), reaper.JS_LICE_GetHeight(bm)
            if w and w >= 16 and h and h >= 1 then
                local cols = {}
                for ch = 0, 15 do cols[ch] = (reaper.JS_LICE_GetPixel(bm, w - 16 + ch, 0) & 0xFFFFFF) | 0xFF000000 end
                S.cmap.cols = cols
            end
            reaper.JS_LICE_DestroyBitmap(bm)
        end
    end
    return S.cmap.cols
end
function S.curve_col(note)          -- the colour of a written curve: its channel's colour, or the old yellow
    local cols = S.chan_col and S.chan_colors() or nil
    local c = cols and note and cols[note.ch]
    if not c then return 0xFFFFD040 end
    -- a thin line in a dark note colour (brown, dark blue) disappears on the dark roll: same hue, raised to full brightness
    -- (the brightest of R, G, B goes to 255), so every channel reads as well as the yellow one
    local r, g, b = (c >> 16) & 0xFF, (c >> 8) & 0xFF, c & 0xFF
    local m = math.max(r, g, b, 1)
    local k = 255 / m
    r, g, b = math.floor(r * k + 0.5), math.floor(g * k + 0.5), math.floor(b * k + 0.5)
    return 0xFF000000 | (r << 16) | (g << 8) | b
end          -- Tick in front: off unless he switched it on (remembered)
do          -- the gesture keys are remembered: 1..4 (see S above) and the number of the F-key (1 = F1 ... 19 = F19)
    local m, fk = tonumber(reaper.GetExtState("MPEcreator", "mod")), tonumber(reaper.GetExtState("MPEcreator", "fkey"))
    if m and m >= 1 and m <= 4 then S.mod = math.floor(m) end
    S.fkey = (fk and fk >= 1 and fk <= 19) and math.floor(fk) or 5
end
do local go = reaper.GetExtState("MPEcreator", "glide_order"); if go == "pitch" or go == "sequence" then S.glide_order = go end end
if saved_range and saved_range >= 1 and saved_range <= 96 then S.range = math.floor(saved_range) end
local ov = { bm = nil, roll = nil, w = 0, h = 0 }
local stroke = nil          -- { pts = {}, note = {...}, view = ..., rect = {...} }
local last_draw = 0
local mouse_roll = nil          -- the pointer on the roll this frame ({ x, y }) or nil, for things that grow when hovered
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

-- ticks in 2 seconds after a note end: the longest pause between two events of a release tail
local function gap_ppq(take, e)
    return reaper.MIDI_GetPPQPosFromProjTime(take, reaper.MIDI_GetProjTimeFromPPQPos(take, e) + math.max(2, S.hold_s + 1)) - e
end

-- ---------- faint preview of every curve in the take ----------
local cache = { take = nil, hash = nil, notes = {}, ev = {}, chan_used = {} }
local function refresh_cache(take)
    local _, h = reaper.MIDI_GetHash(take, false, "")
    if cache.take == take and cache.hash == h then return end
    local t0 = reaper.time_precise()
    cache.take, cache.hash, cache.notes, cache.ev, cache.chan_used = take, h, {}, {}, {}
    local _, nn, ncc = reaper.MIDI_CountEvts(take)
    for i = 0, nn - 1 do
        local ok, sel, muted, s_, e_, ch, pitch = reaper.MIDI_GetNote(take, i)
        if ok then cache.notes[#cache.notes + 1] = { s = s_, e = e_, ch = ch, pitch = pitch, muted = muted } end
    end
    for i = 0, ncc - 1 do
        local ok, _, _, ppq, cmsg, cch, m2, m3 = reaper.MIDI_GetCC(take, i)
        if ok then cache.chan_used[cch] = true end
        if ok and cmsg == 0xE0 then
            local l = cache.ev[cch]
            if not l then l = {}; cache.ev[cch] = l end
            local sq = false
            if reaper.MIDI_GetCCShape then local _, sh = reaper.MIDI_GetCCShape(take, i); sq = (sh == 0) end          -- a held value: the faint line draws a step
            l[#l + 1] = { ppq = ppq, value = m2 | (m3 << 7), square = sq }
        end
    end
    for _, l in pairs(cache.ev) do table.sort(l, function(a, b) return a.ppq < b.ppq end) end
    -- does the score look like MPE? >= 2 channels carry notes, and on no channel do two notes overlap
    local by = {}
    for _, n in ipairs(cache.notes) do
        local l = by[n.ch]
        if not l then l = {}; by[n.ch] = l end
        l[#l + 1] = n
    end
    local chans, clash = 0, false
    for _, l in pairs(by) do
        chans = chans + 1
        table.sort(l, function(a, b) return a.s < b.s end)
        for i = 2, #l do if l[i].s < l[i - 1].e then clash = true break end end
    end
    -- ... and some notes really sound together (a single line spread over two channels is not MPE)
    local sorted, poly, max_end = {}, false, -1
    for _, n in ipairs(cache.notes) do sorted[#sorted + 1] = n end
    table.sort(sorted, function(a, b) return a.s < b.s end)
    for _, n in ipairs(sorted) do
        if n.s < max_end then poly = true break end
        if n.e > max_end then max_end = n.e end
    end
    cache.mpe_like = chans >= 2 and not clash and poly
    -- for the preview: where the next note on the same channel starts, and the longest pause inside a release tail (2 s)
    for _, l in pairs(by) do
        for i, n in ipairs(l) do
            n.next_s = l[i + 1] and l[i + 1].s or nil
            n.gap = gap_ppq(take, n.e)
        end
    end
    S.t_cache = (reaper.time_precise() - t0) * 1000
    S.n_events = ncc
end
-- where a connection that runs past its note arrives: the first bend from which the curve holds its final value. The scan stops at the
-- limit (the next note on the channel) and at the neutral jump of the release (at least 0.9 x the hold time after a bent event). nil = no bend after the note start.
local function curve_arrival(take, ev, s, e, lim)
    local list, prev = {}, nil
    for _, x in ipairs(ev) do
        if x.ppq > lim then break end
        if x.ppq <= s then prev = x
        else
            if prev and x.ppq > e and math.abs(x.value - 8192) <= 8 and math.abs(prev.value - 8192) > 8
               and reaper.MIDI_GetProjTimeFromPPQPos(take, x.ppq) - reaper.MIDI_GetProjTimeFromPPQPos(take, prev.ppq) >= S.hold_s * 0.9 then break end
            list[#list + 1] = x; prev = x
        end
    end
    if #list == 0 then return nil end
    local final, arr = list[#list].value, nil
    for i = #list, 1, -1 do
        if list[i].value == final then arr = list[i].ppq else break end
    end
    return arr
end
-- the faint curves of the notes in view: list of { note, pts }
local faint_skip          -- (set below) for the Glide tool: true for a note that has a red line, so its written bends are not drawn twice
local function faint_curves(take, mapper, w, glide_mode)
    refresh_cache(take)
    local out = {}
    local skip = glide_mode and faint_skip and faint_skip(take) or nil
    for _, n in ipairs(cache.notes) do
        local l = cache.ev[n.ch]
        if skip and skip[n.s .. ":" .. n.pitch] then l = nil end
        local tail_end = n.e
        if l and n.gap then
            -- bends after note-off (the release tail) belong to the note: the chain of events up to the neutral jump, or the next note's reset
            local last = C.tail_chain(l, n.e, n.next_s and n.next_s - 2 or math.huge, n.gap)
            if last then
                tail_end = last + 1
                if not S.show_release then          -- the release (flat line and the drop to neutral some seconds later) is written, but not drawn
                    for i = #l, 2, -1 do
                        if l[i].ppq == last then
                            local a, b = l[i - 1], l[i]
                            if b.ppq > n.e and a.ppq >= n.s and math.abs(b.value - 8192) <= 8 and math.abs(a.value - 8192) > 8
                               and reaper.MIDI_GetProjTimeFromPPQPos(take, b.ppq) - reaper.MIDI_GetProjTimeFromPPQPos(take, a.ppq) >= S.hold_s * 0.9 then
                                tail_end = a.ppq
                            end
                            break
                        end
                    end
                end
            end
        end
        if l then          -- a connection that runs on to a later note is part of this note's curve
            local arr = curve_arrival(take, l, n.s, n.e, n.next_s and n.next_s - 2 or math.huge)
            if arr and arr + 1 > tail_end then tail_end = arr + 1 end
        end
        if l and mapper.x(tail_end) >= 0 and mapper.x(n.s) <= w then
            local pts = C.curve_points(l, n.s, tail_end)
            if pts then
                local k = 0
                for _, p in ipairs(pts) do          -- every point takes the shape of the last event at or before it
                    while l[k + 1] and l[k + 1].ppq <= p.ppq do k = k + 1 end
                    p.square = k > 0 and l[k].square or false
                end
                out[#out + 1] = { note = n, pts = pts }
            end
        end
    end
    return out
end

-- how far back before the note start a curve (a lead-in) may reach: just after the end of the previous note on the same channel
local function lead_floor(note)
    local lower = 0
    local ch = note.ch
    for _, n in ipairs(cache.notes) do
        if n.ch == ch and n.e <= note.s and n.e + 1 > lower then lower = n.e + 1 end
    end
    -- The tick before a note belongs to that note (its own reset tick, also when the previous note on the channel ends exactly at its start: that
    -- note's own curve stops two ticks before), so the curve may always start one tick before the note.
    return math.min(lower, math.max(0, note.s - 1))
end
-- Only inside the project's time selection (the range dragged in the ruler), when the checkbox is on:
-- nil = no limit (box off, or no time selection); false = a time selection exists but does not touch this note; else lo, hi in ticks.
local function time_range(take, note)
    if not S.limit or S.bypass then return nil end      -- Ctrl held (Win / Shift+Win): the drawn stretch decides, not the time selection
    local rs, re = reaper.GetSet_LoopTimeRange(false, false, 0, 0, false)
    if not rs or re - rs <= 0 then rs, re = reaper.GetSet_LoopTimeRange(false, true, 0, 0, false) end   -- no time selection: the loop points
    if not rs or re - rs <= 0 then return nil end
    local lo = math.max(note.s, reaper.MIDI_GetPPQPosFromProjTime(take, rs))
    local hi = math.min(note.e, reaper.MIDI_GetPPQPosFromProjTime(take, re))
    if hi - lo < 2 then return false end
    return lo, hi
end
-- the events a tool made for the whole note -> only the part inside the time selection changes (the rest stays as it is); nil = refused
local curve_end_of = function() return nil end          -- set after box_for: where the written curve of a note ends (its release tail included)
local function limited(take, note, events, drawn, forced, edge, keep_after, hold_to)
    refresh_cache(take)
    -- events may go on after note-off (a Freehand stroke drawn past the note end): the edit then covers that tail as well
    local tail = events[#events] and events[#events].ppq >= note.e and events[#events].ppq or nil
    local nn = { s = note.s, e = math.max(note.e, tail and tail + 1 or 0), ch = note.ch, pitch = note.pitch }
    local lo, hi
    if S.bypass or forced then
        -- Ctrl held (Shift+Ctrl+Win), or a range given by the tool (the box): only that stretch is replaced; no time selection needed.
        -- Tools without a drawn stretch (handles) edit the whole note.
        if not drawn then S.lim_note = "Ctrl held: whole note"; return events end
        lo, hi = math.max(lead_floor(note), drawn[1]), math.min(nn.e, drawn[2])          -- may reach before the note start (a lead-in)
        if hi - lo < 2 then S.lim_note = "the drawn stretch is too short"; return nil end
        if tail and tail > hi + 1 then          -- a correction or a box: the stroke's own hold and reset after the drawn stretch are not written, the rest of the curve stays
            local cut = {}
            for _, e in ipairs(events) do if e.ppq <= hi then cut[#cut + 1] = e end end
            events, tail = cut, nil
        end
    else
        lo, hi = time_range(take, nn)
        if lo == nil then
            local rs, re = reaper.GetSet_LoopTimeRange(false, false, 0, 0, false)
            S.lim_note = S.limit and string.format("limit ON but no time selection (%.2f-%.2f s): whole note", rs or 0, re or 0) or "limit off: whole note"
            return events
        end
        if lo == false then S.lim_note = "time selection does not touch the note"; return nil end
    end
    refresh_cache(take)
    local existing = cache.ev[note.ch] or {}
    if keep_after and (S.bypass or forced) then          -- a stroke over a stretch: the old curve after it (its release tail, an end point on the next note) stays in the result
        local ce = curve_end_of(take, note)
        if ce and (not tail or ce > tail) then tail = ce end
    end
    local cut          -- set below when the old end and its release jump are replaced: the result stops there
    if hi and hi >= note.e - 1 then          -- an edit of a stretch that reaches note-off or past it (into the release tail):
        -- the whole chain of bends after note-off counts, neutral ones too (a curve that went back to the pitch line after the note is still
        -- the curve): write_curve deletes that whole chain, so all of it must be in the result (14 Dec 2026: the part after a selection vanished,
        -- after a stroke and after Smooth)
        local lim = math.huge          -- (two ticks before the next note on the channel, as chan_limit, which is defined further down)
        for _, n2 in ipairs(cache.notes) do if n2.ch == note.ch and n2.s > note.e and n2.s - 2 < lim then lim = n2.s - 2 end end
        local chain = C.tail_chain(cache.ev[note.ch] or {}, note.e, lim, gap_ppq(take, note.e))
        -- the release jump (back to neutral S.hold_s after the end of the curve, or one tick after it) belongs to the OLD end: it is left out, so the
        -- new end holds and write_curve sets a new jump after it (14 Dec 2026: after a stretch the end slid down to the old jump instead)
        if chain then
            local j
            for i, e in ipairs(existing) do if e.ppq == chain then j = i end end
            local a, b = j and existing[j - 1], j and existing[j]
            if a and b.ppq > note.e and math.abs(b.value - 8192) <= 8 and math.abs(a.value - 8192) > 8
               and (b.ppq - a.ppq <= 1 or reaper.MIDI_GetProjTimeFromPPQPos(take, b.ppq) - reaper.MIDI_GetProjTimeFromPPQPos(take, a.ppq) >= S.hold_s * 0.9) then
                local copy = {}
                for i, e in ipairs(existing) do if i ~= j then copy[#copy + 1] = e end end
                existing, chain = copy, math.max(a.ppq, math.ceil(note.e) - 1)
                if a.ppq <= math.max(hi, (forced or S.bypass) and drawn and drawn[2] or hi) and events[#events] then cut = math.max(events[#events].ppq, math.ceil(note.e)) end          -- the old end is replaced: the new curve ends where the edit ends (a shrunk box), its end value holds from there
                if tail and tail >= b.ppq then tail = nil end
            end
        end
        if chain and (not tail or chain > tail) then tail = chain end
    end
    S.lim_note = string.format("%s ticks %.0f-%.0f of note %.0f-%.0f; %d existing bends kept as base", (S.bypass or forced) and "only the stretch:" or "limited to", lo, hi, note.s, note.e, #existing)
    local hold          -- a line drawn inside a canvas whose rest is empty stops where you stopped: its last value holds to the end of the canvas
    if hold_to and keep_after and (S.bypass or forced) and hold_to >= hi - 2 then
        hold = hold_to
        for _, e in ipairs(existing) do
            if e.ppq > hi and e.ppq <= hold_to and math.abs(e.value - 8192) > 8 then hold = nil; break end
        end
    end
    local out = C.limit_events(existing, events, note.s, note.e, lo, hi, edge or 60, tail, math.min(note.s, lo), hold)
    if cut and hold and hold > cut then cut = hold end          -- (a line that holds to the end of its canvas keeps that hold)
    if cut and out then          -- (write_curve deletes the whole old tail chain, so nothing of the old end survives after the cut)
        local kept = {}
        for _, e in ipairs(out) do if e.ppq <= cut then kept[#kept + 1] = e end end
        if kept[#kept] and kept[#kept].ppq < cut then kept[#kept + 1] = { ppq = cut, value = kept[#kept].value } end
        out = kept
    end
    return out
end

-- CC events are kept in ppq order (after MIDI_Sort): the index of the first event at or after `ppq`, by binary search, so edits only touch
-- the events around the note instead of scanning the whole take
local function cc_lower_bound(take, ppq)
    local _, _, ncc = reaper.MIDI_CountEvts(take)
    local lo, hi = 0, ncc
    while lo < hi do
        local mid = (lo + hi) // 2
        local ok, _, _, p = reaper.MIDI_GetCC(take, mid)
        if ok and p < ppq then lo = mid + 1 else hi = mid end
    end
    return lo
end

-- the channel for the note.
-- Member-channels mode (default): the note keeps its channel if that is a member channel (2-16) with no overlapping note; otherwise it gets a
-- member channel that has no notes and no channel events anywhere in this take. nil = none left (the edit is refused).
-- With members_only off: the note's own channel unless an overlapping note uses it, else the first channel free at that time.
local mark_managed
-- why write_curve returned nothing: no channel (choose_channel), or the MIDI did not come back as written (write_stream; S.ws_fail)
-- the last tick inside the item (its right edge, in the take's ticks): REAPER does not keep events written past it (his report 17 Dec 2026:
-- the release hold of the last note, 2 s after it, made every write on that note fail). nil when it cannot be read.
S.item_last = function(take)
    local item = reaper.GetMediaItemTake_Item and reaper.GetMediaItemTake_Item(take)
    if not item then return nil end
    if reaper.GetMediaItemInfo_Value(item, "B_LOOPSRC") == 1 then return nil end          -- (a looped item: its source length is what counts; left alone)
    local e = reaper.GetMediaItemInfo_Value(item, "D_POSITION") + reaper.GetMediaItemInfo_Value(item, "D_LENGTH")
    local se = S.src_end(take, item)
    if se and se < e then e = se end          -- an item longer than its MIDI source (triangles inside the item): the source end counts
    return math.floor(reaper.MIDI_GetPPQPosFromProjTime(take, e)) - 1
end
-- S.src_end(take, item): project time where the take's MIDI source ends (start offset 0, rate 1 assumed); nil when it cannot be read
S.src_end = function(take, item)
    if not (reaper.GetMediaItemTake_Source and reaper.GetMediaSourceLength) then return nil end
    local src = reaper.GetMediaItemTake_Source(take)
    if not src then return nil end
    local l, isqn = reaper.GetMediaSourceLength(src)
    if not l or l <= 0 then return nil end
    local pos = reaper.GetMediaItemInfo_Value(item, "D_POSITION")
    if isqn then
        if not (reaper.TimeMap2_timeToQN and reaper.TimeMap2_QNToTime) then return nil end
        return reaper.TimeMap2_QNToTime(0, reaper.TimeMap2_timeToQN(0, pos) + l)
    end
    return pos + l
end
-- S.item_grow(take, ppq): make the item end at the tick ppq (only longer, never shorter); not for locked or looped items. MIDI_SetItemExtents
-- (REAPER's call for MIDI items, it lengthens the source too; measured 18 Dec: D_LENGTH alone does not, so there is no fallback). Sets S.grown = seconds added, for the status.
S.item_grow = function(take, ppq)
    local item = reaper.GetMediaItemTake_Item and reaper.GetMediaItemTake_Item(take)
    if not item then return false end
    local function iv(k) return reaper.GetMediaItemInfo_Value(item, k) end
    if (math.floor(iv("C_LOCK")) & 1) == 1 or iv("B_LOOPSRC") == 1 then return false end
    local pos, len = iv("D_POSITION"), iv("D_LENGTH")
    local t_end = reaper.MIDI_GetProjTimeFromPPQPos(take, ppq)
    local have = pos + len
    local se = S.src_end(take, item)
    if se and se < have then have = se end          -- a source shorter than the item is made long again too
    if not (t_end > have) then return false end
    t_end = math.max(t_end, pos + len)          -- never shorter than the item is
    if not (reaper.MIDI_SetItemExtents and reaper.TimeMap2_timeToQN) then return false end          -- D_LENGTH alone leaves the source short
    local qp = reaper.TimeMap2_timeToQN(0, pos)
    -- a source already shorter than the item: the same extents again change nothing (measured), so first back to the source end, then out
    if se and se < pos + len - 1e-6 then reaper.MIDI_SetItemExtents(item, qp, reaper.TimeMap2_timeToQN(0, se)) end
    reaper.MIDI_SetItemExtents(item, qp, reaper.TimeMap2_timeToQN(0, t_end))
    reaper.UpdateItemInProject(item)
    S.grown = iv("D_LENGTH") - len
    return S.grown > 0
end
-- The MPE set (his rule, the lane buttons of the roll): Pitch, CC74, Pressure, Velocity, Lift. Velocity and Lift are inside the note; pitch
-- bend, CC74 and channel pressure are channel messages, and when a note changes channel they go with it. S.is_slide_press(e, ch): a CC74 or
-- channel-pressure event of the raw stream on channel ch.
S.is_slide_press = function(e, ch)
    local m = e.msg
    if #m == 3 and m:byte(1) == (0xB0 | ch) and m:byte(2) == 74 then return true end
    return #m == 2 and m:byte(1) == (0xD0 | ch)
end
-- The stretch of channel ch whose CC74 and pressure belong to note n (n not counted itself): from a short moment (50 ms) before it, or just
-- after the previous note on ch when that ends later; without a previous note, back to the release time before it. Up to a short moment
-- before the next note on ch (its own starting values stay), or the release time after the note end.
S.mpe_span = function(take, n, ch)
    local function ticks(at, sec) return math.floor(reaper.MIDI_GetPPQPosFromProjTime(take, reaper.MIDI_GetProjTimeFromPPQPos(take, at) + sec) + 0.5) - at end
    local pre = math.max(1, ticks(n.s, -0.05) * -1)
    local rel = math.max(1, ticks(n.e, S.hold_s or 2))
    local prev, nxt
    for _, o in ipairs(cache.notes) do
        if o.ch == ch and not (o.s == n.s and o.pitch == n.pitch) then
            if o.s < n.s and (not prev or o.e > prev.e) then prev = o end
            if o.s > n.s and (not nxt or o.s < nxt.s) then nxt = o end
        end
    end
    local lo = prev and math.max(prev.e + 1, n.s - pre) or math.max(0, n.s - math.max(pre, ticks(n.s, -(S.hold_s or 2)) * -1))
    local hi = nxt and math.max(math.min(n.e, nxt.s - 1), nxt.s - pre - 1) or (n.e + rel)
    return lo, hi
end
S.refused_msg = function()
    if S.ws_fail then return "not written: the MIDI did not come back as written, the old MIDI was restored (" .. S.ws_fail .. ")" end
    return "refused: " .. (S.refuse_why or "no free member channel (2-16) left in this take")
end
local function choose_channel(take, note)
    S.ws_fail = nil
    refresh_cache(take)            -- notes and channels of all events, read once per change of the take
    local busy, used = {}, {}
    for i, n in ipairs(cache.notes) do
        used[n.ch] = true
        if i - 1 ~= note.idx and overlaps(note.s, note.e, n.s, n.e) then busy[n.ch] = true end
    end
    -- a score that is already MPE (several channels, never two overlapping notes on one channel) keeps every note on its own channel, except a note on
    -- channel 1: that is the manager channel, a bend there moves every sounding note (his decision 14 Dec 2026)
    if S.keep_channels then return note.ch end
    local mpe_ch1 = cache.mpe_like and S.members_only and note.ch == 0
    if cache.mpe_like and not mpe_ch1 then return note.ch end
    if not S.members_only then
        if not busy[note.ch] then return note.ch end
        for ch = 0, 15 do if not busy[ch] then return ch end end
        return note.ch
    end
    if note.ch >= 1 and not busy[note.ch] then return note.ch end
    for ch in pairs(cache.chan_used) do used[ch] = true end
    for ch = 1, 15 do if not used[ch] then return ch end end
    -- Corrections #62 (18 Dec 2026, his choice: "free at that moment"): every channel is used somewhere in the take (a dense item), so the note
    -- takes a member channel that is free WHILE IT SOUNDS: no other note on it from just before this note's start to the end of its release
    -- (the last pitch is held for the release time, the sound still rings), the other notes counted with their own release too, and no pitch
    -- bend of another curve in that stretch. The channel that was quiet longest wins.
    local function ticks(at, sec) return math.floor(reaper.MIDI_GetPPQPosFromProjTime(take, reaper.MIDI_GetProjTimeFromPPQPos(take, at) + sec) + 0.5) - at end
    local function rel_of(n) return S.hold_on and math.max(2, ticks(n.e, S.hold_s or 2)) or 2 end
    local lo, hi = note.s - 2, note.e + rel_of(note)
    local last, others = {}, 0
    for i, n in ipairs(cache.notes) do
        if i - 1 ~= note.idx then
            if n.ch >= 1 and n.e <= note.s - 2 then last[n.ch] = math.max(last[n.ch] or -1, n.e) end
            if n.s - 2 < hi and n.e + rel_of(n) > lo then others = others + 1 end
        end
    end
    local best
    for ch = 1, 15 do
        local free = true
        for i, n in ipairs(cache.notes) do
            if i - 1 ~= note.idx and n.ch == ch and n.s - 2 < hi and n.e + rel_of(n) > lo then free = false break end
        end
        if free then
            for _, e in ipairs(cache.ev[ch] or {}) do if e.ppq > lo and e.ppq < hi then free = false break end end
        end
        if free and (not best or (last[ch] or -1) < (last[best] or -1)) then best = ch end
    end
    if best then return best end
    if mpe_ch1 then          -- an MPE score: a member channel with no note sounding at that time (2 ticks room on both sides), release not counted
        local best1
        for ch = 1, 15 do
            local free = true
            for i, n in ipairs(cache.notes) do
                if i - 1 ~= note.idx and n.ch == ch and n.s < note.e + 2 and n.e + 2 > note.s then free = false break end
            end
            if free and (not best1 or (last[ch] or -1) < (last[best1] or -1)) then best1 = ch end
        end
        if best1 then return best1 end
    end
    -- refused: say why and what helps (his idea: a warning with a way out)
    if S.hold_on then
        S.refuse_why = string.format("no member channel (2-16) is free while this note sounds, its release of %.1f s included: %d other note(s) sound in that time. "
            .. "Make the release time shorter (Settings), or spread the notes over two items.", S.hold_s or 2, others)
    else
        S.refuse_why = string.format("no member channel (2-16) is free while this note sounds: %d other note(s) sound at the same time. "
            .. "Spread the notes over two items.", others)
    end
    return nil
end

-- The start (a ppq) of the lead-in of a note, or nil. A lead-in before the note (drawn from before note-on) belongs to the note: it starts with a
-- neutral bend one tick before its first point. Collect the bends before the note start on this channel (after the previous note on it), then
-- walk back from the note over the curve points up to that neutral bend. A neutral bend with a gap after it ends something earlier (the previous
-- note's tail): stop there.
local function find_leadin(take, note, ch)
    local lower = 0
    for _, n in ipairs(cache.notes) do
        if n.ch == ch and n.e <= note.s and n.e + 1 > lower then lower = n.e + 1 end
    end
    local pre = {}
    local k0, k1 = cc_lower_bound(take, lower), cc_lower_bound(take, note.s)
    for k = k0, k1 - 1 do
        local ok, _, _, ppq, cmsg, cch, m2, m3 = reaper.MIDI_GetCC(take, k)
        if ok and cmsg == 0xE0 and cch == ch then pre[#pre + 1] = { ppq = ppq, value = m2 | (m3 << 7) } end
    end
    local start
    local function neutral(e) return math.abs(e.value - 8192) <= 8 end
    for i = #pre, 1, -1 do
        local e, nx = pre[i], pre[i + 1]
        if neutral(e) then
            if nx and not neutral(nx) and nx.ppq - e.ppq <= 1 then start = e.ppq end   -- the lead-in's own neutral start
            break
        end
        start = e.ppq
    end
    return start
end

-- ---------- bulk editing of the take's MIDI ----------
-- Single calls (MIDI_InsertCC / MIDI_DeleteCC) cost milliseconds each in a take with thousands of events; a curve of 2800 bends took 30 s.
-- So the take's whole event stream is read once, changed in Lua and written back once (checked afterwards; restored if the counts differ).
local function read_stream(take)
    if not reaper.MIDI_GetAllEvts or not reaper.MIDI_SetAllEvts then return nil end
    local ok, buf = reaper.MIDI_GetAllEvts(take, "")
    if not ok or not buf then return nil end
    local evs, pos, ppq, n = {}, 1, 0, #buf
    while pos <= n - 8 do
        local off, flags, msg
        off, flags, msg, pos = string.unpack("<i4Bs4", buf, pos)
        ppq = ppq + off
        evs[#evs + 1] = { ppq = ppq, flags = flags, msg = msg }
    end
    if pos ~= n + 1 then return nil end
    return { evs = evs, buf = buf }
end
local function stream_to_buf(evs)
    local out, prev = {}, 0
    for i, e in ipairs(evs) do
        out[i] = string.pack("<i4Bs4", e.ppq - prev, e.flags, e.msg)
        prev = e.ppq
    end
    return table.concat(out)
end
local function is_bend(e, ch)
    local m = e.msg
    return #m == 3 and m:byte(1) == (0xE0 | ch)
end
-- keep[i] == false deletes event i; adds = { {ppq, value}, ... } are put in (before an existing event at the same tick)
local function write_stream(take, st, keep, adds, ch)
    for _, a_ in ipairs(adds) do a_[1] = math.floor(a_[1] + 0.5) end        -- whole ticks only (the bulk format has no fractions)
    table.sort(adds, function(a, b) return a[1] < b[1] end)
    local out, ai, na = {}, 1, #adds
    local deleted = 0
    for i, e in ipairs(st.evs) do
        if keep[i] == false then deleted = deleted + 1
        else
            while ai <= na and adds[ai][1] <= e.ppq do
                local v = adds[ai][2]
                out[#out + 1] = { ppq = adds[ai][1], flags = 0, msg = string.char(0xE0 | (adds[ai][3] or ch), v & 0x7F, v >> 7) }
                ai = ai + 1
            end
            out[#out + 1] = e
        end
    end
    while ai <= na do
        local v = adds[ai][2]
        out[#out + 1] = { ppq = adds[ai][1], flags = 0, msg = string.char(0xE0 | (adds[ai][3] or ch), v & 0x7F, v >> 7) }
        ai = ai + 1
    end
    local _, notes0, cc0, tx0 = reaper.MIDI_CountEvts(take)
    reaper.MIDI_SetAllEvts(take, stream_to_buf(out))
    local _, notes1, cc1, tx1 = reaper.MIDI_CountEvts(take)
    if notes1 ~= notes0 or tx1 ~= tx0 or cc1 ~= cc0 - deleted + #adds then
        local last = 0
        for _, a_ in ipairs(adds) do if a_[1] > last then last = a_[1] end end
        local fin = st.evs[#st.evs]
        S.ws_fail = string.format("notes %d -> %d, CC %d -> %d where %d was meant, text %d -> %d; last new bend at %d, last event of the take at %d",
            notes0, notes1, cc0, cc1, cc0 - deleted + #adds, tx0, tx1, last, fin and fin.ppq or -1)
        reaper.MIDI_SetAllEvts(take, st.buf)          -- not what was meant: put the old stream back
        return false
    end
    return true
end

-- ---------- start resets follow their notes ----------
-- The neutral bend one tick before a note start is a "reset". When a note is moved natively the reset stays behind, and the note starts with
-- the pitch the channel was left at. The take remembers (in its own P_EXT data, not in the MIDI) which channels this script has written, which
-- resets stood there and where the notes started; a reset whose note start is gone, while a note start appeared on that channel, is moved
-- along with it. A reset whose note was deleted is removed.
local EXT = "P_EXT:MPEcreator_resets"
local OLD_EXT = "P_EXT:ReaMPE_resets"            -- the name before 9 Dec 2026: read when the new key is empty
local function load_reg(take)
    local _, str = reaper.GetSetMediaItemTakeInfo_String(take, EXT, "", false)
    if str == "" then _, str = reaper.GetSetMediaItemTakeInfo_String(take, OLD_EXT, "", false) end
    local reg = { m = {}, r = {}, s = {} }
    for key, list in (str or ""):gmatch("(%a)=([^;]*)") do
        if key == "m" then for c in list:gmatch("%d+") do reg.m[tonumber(c)] = true end
        elseif reg[key] then for c, p in list:gmatch("(%d+):(%d+)") do reg[key][c .. ":" .. p] = true end end
    end
    return reg
end
local function save_reg(take, reg)
    local function join(t) local l = {} for k in pairs(t) do l[#l + 1] = k end table.sort(l) return table.concat(l, ",") end
    local m = {}
    for c in pairs(reg.m) do m[#m + 1] = c end
    table.sort(m)
    reaper.GetSetMediaItemTakeInfo_String(take, EXT, "m=" .. table.concat(m, ",") .. ";r=" .. join(reg.r) .. ";s=" .. join(reg.s), true)
end
mark_managed = function(take, ch)
    local reg = load_reg(take)
    if reg.m[ch] then return end
    reg.m[ch] = true
    save_reg(take, reg)
end
local reconciled_hash, reconcile_t = nil, 0
local function reconcile_resets(take)
    local now = reaper.time_precise()
    if now - reconcile_t < 0.25 then return end
    reconcile_t = now
    if reaper.GetPlayState() ~= 0 then return end
    local reg = load_reg(take)
    if next(reg.m) == nil then return end
    local _, h = reaper.MIDI_GetHash(take, false, "")
    if h == reconciled_hash then return end
    local st = read_stream(take)
    if not st then return end
    -- the notes' starts and the neutral bends on the managed channels
    local starts, bend_at, neutral_at = {}, {}, {}      -- starts[ch][s], bend_at["ch:ppq"] = true, neutral_at["ch:ppq"] = event index
    for i, e in ipairs(st.evs) do
        local m = e.msg
        if #m == 3 then
            local status, ch = m:byte(1) & 0xF0, m:byte(1) & 0x0F
            if reg.m[ch] then
                if status == 0x90 and m:byte(3) > 0 then
                    starts[ch] = starts[ch] or {}
                    starts[ch][e.ppq] = true
                elseif status == 0xE0 then
                    bend_at[ch .. ":" .. e.ppq] = true
                    if math.abs((m:byte(2) | (m:byte(3) << 7)) - 8192) <= 8 then neutral_at[ch .. ":" .. e.ppq] = i end
                end
            end
        end
    end
    local cur_r, cur_s = {}, {}
    for ch, set in pairs(starts) do
        for s_ in pairs(set) do
            cur_s[ch .. ":" .. s_] = true
            if s_ > 0 and neutral_at[ch .. ":" .. (s_ - 1)] then cur_r[ch .. ":" .. (s_ - 1)] = true end
        end
    end
    -- orphans: a remembered reset that is still there but whose note start is gone
    local orphans = {}
    for key in pairs(reg.r) do
        local c, p = key:match("(%d+):(%d+)")
        c, p = tonumber(c), tonumber(p)
        if neutral_at[key] and not cur_r[key] and not (starts[c] and starts[c][p + 1]) then orphans[#orphans + 1] = { ch = c, ppq = p, key = key } end
    end
    -- targets: note starts that are new since the last look and have no bend at their start
    local targets = {}
    for ch, set in pairs(starts) do
        for s_ in pairs(set) do
            if s_ > 0 and not reg.s[ch .. ":" .. s_] and not bend_at[ch .. ":" .. (s_ - 1)] and not bend_at[ch .. ":" .. s_] and next(reg.s) ~= nil then
                targets[#targets + 1] = { ch = ch, s = s_ }
            end
        end
    end
    local keep, adds = {}, {}
    table.sort(orphans, function(a, b) return a.ppq < b.ppq end)
    for _, o in ipairs(orphans) do
        keep[neutral_at[o.key]] = false
        local best, bi
        for i, t in ipairs(targets) do
            if t.ch == o.ch and (not best or math.abs(t.s - o.ppq - 1) < math.abs(best.s - o.ppq - 1)) then best, bi = t, i end
        end
        cur_r[o.key] = nil
        if best then
            table.remove(targets, bi)
            adds[#adds + 1] = { best.s - 1, 8192, best.ch }
            cur_r[best.ch .. ":" .. (best.s - 1)] = true
        end
    end
    if #orphans > 0 then
        reaper.Undo_BeginBlock2(0)
        if write_stream(take, st, keep, adds, 0) then
            reaper.Undo_EndBlock2(0, "MPEcreator: resets follow their notes", -1)
        else
            reaper.Undo_EndBlock2(0, "MPEcreator: nothing written", -1)
            cur_r, cur_s = reg.r, reg.s
        end
        reaper.MIDI_Sort(take)
    end
    reg.r, reg.s = cur_r, cur_s
    save_reg(take, reg)
    local _, h2 = reaper.MIDI_GetHash(take, false, "")
    reconciled_hash = h2
end

local function write_curve(take, note, events, label, lead)
    local t0 = reaper.time_precise()
    local ch = choose_channel(take, note)
    if not ch then return nil end
    mark_managed(take, ch)
    reaper.Undo_BeginBlock2(0)
    reaper.MIDI_Sort(take)
    if ch ~= note.ch then
        -- the note is looked up again after the sort (its index may have changed), by start, pitch and the channel it has now
        local nidx = note.idx
        local _, nn = reaper.MIDI_CountEvts(take)
        for i = 0, nn - 1 do
            local okn, _, _, s_, _, c_, p_ = reaper.MIDI_GetNote(take, i)
            if okn and s_ == note.s and p_ == note.pitch and c_ == note.ch then nidx = i; break end
        end
        S.own_moves[note.s .. ":" .. note.pitch] = true
        do          -- its pitch bends, CC74 and pressure go along (in the stream pass below); the new curve then replaces the bends where it is written
            local clo, chi = S.mpe_span(take, note, note.ch)
            local lim0 = math.huge
            for _, o in ipairs(cache.notes) do if o.ch == note.ch and o.s > note.e and o.s - 2 < lim0 then lim0 = o.s - 2 end end
            local blo = (find_leadin(take, note, note.ch) or note.s) - 1
            local bhi = math.min(lim0, C.tail_chain(cache.ev[note.ch] or {}, note.e, lim0, gap_ppq(take, note.e)) or note.e)
            S.wc_span = { note.ch, clo, chi, blo, bhi }
        end
        reaper.MIDI_SetNote(take, nidx, nil, nil, nil, nil, ch, nil, nil, true)
        local okc, _, _, _, _, c2 = reaper.MIDI_GetNote(take, nidx)
        if okc and c2 ~= ch then S.status = string.format("warning: the note did not move to channel %d (it is on %d)", ch + 1, c2 + 1) end
    end
    -- delete this channel's pitch bends inside the note; remember whether one already sits just before it (the neutral reset)
    local has_reset = false
    -- The pitch must hold after note-off, or the release of the sound flips back to 0. So a neutral bend sitting exactly at note-off (left by
    -- an older version, or by a tool) is removed too, unless a note on this channel starts right after it: that is the next note's reset.
    local next_note_follows = false
    for _, n in ipairs(cache.notes) do
        if n.ch == ch and n.s > note.e and n.s <= note.e + 2 then next_note_follows = true break end
    end
    -- A curve that goes on after note-off (the release tail) ends where the next note on this channel gets its reset, two ticks before it.
    local lim = math.huge
    for _, n in ipairs(cache.notes) do
        if n.ch == ch and n.s > note.e and n.s - 2 < lim then lim = n.s - 2 end
    end
    local ext = events[#events] and events[#events].ppq or note.e
    local has_tail = ext >= note.e
    if has_tail and ext > lim then
        local cut = {}
        for _, e in ipairs(events) do if e.ppq <= lim then cut[#cut + 1] = e end end
        if #cut == 0 or cut[#cut].ppq < lim then cut[#cut + 1] = { ppq = lim, value = math.floor(C.value_at(events, lim) + 0.5) } end
        events, ext = cut, lim
    end
    -- A curve may also start before the note (a scoop into it). It cannot reach back into the previous note on this channel: it starts after that
    -- note's end.
    local lower = 0
    for _, n in ipairs(cache.notes) do
        if n.ch == ch and n.e <= note.s and n.e + 1 > lower then lower = n.e + 1 end
    end
    lower = math.min(lower, math.max(0, note.s - 1))          -- touching notes: the tick before the note is still the note's own
    if events[1] and events[1].ppq < lower then
        local cut = {}
        if events[#events].ppq >= lower then cut[1] = { ppq = lower, value = math.floor(C.value_at(events, lower) + 0.5) } end
        for _, e in ipairs(events) do if e.ppq > lower then cut[#cut + 1] = e end end
        events = cut
        if #events == 0 then events = { { ppq = note.s, value = 8192 } } end
    end
    -- nothing is written past the item's right edge (REAPER would not keep it); a curve that runs on past it ends one tick before the edge,
    -- so the jump back to neutral still fits at the edge
    local edge = S.item_last(take)
    -- 18 Dec 2026 (his rule): the release must not be cut off by the item's edge, so the item is made longer first, to the end of the curve
    -- (the release time of Settings included), also when that runs over the start of the next item (his choice). Only when that is not
    -- possible (a locked item) or did not work is the curve cut one tick before the edge as before.
    -- Measured 18 Dec in REAPER: MIDI_SetItemExtents lengthens the MIDI source too (its end marker moves), D_LENGTH alone does not; and
    -- MIDI_SetAllEvts with a stream read BEFORE the growth puts the old end marker back, so the source shrinks again (the triangles inside the
    -- item, and nothing written after them is kept). So the item grows here, before read_stream, to the furthest point this write can reach:
    -- the end of the curve, or the end of the release after it.
    if edge and events[#events] then
        local reach = events[#events].ppq
        local lv = events[#events].value
        if lv and math.abs(lv - 8192) > 8 and not S.glide_writing then
            local from = (reach >= note.e) and reach or note.e
            if S.hold_on then reach = math.max(reach, math.floor(reaper.MIDI_GetPPQPosFromProjTime(take, reaper.MIDI_GetProjTimeFromPPQPos(take, from) + S.hold_s) + 0.5))
            else reach = math.max(reach, from + 1) end
        end
        reach = math.min(reach, lim)
        if reach >= edge then S.item_grow(take, reach + 2); edge = S.item_last(take) end
    end
    if edge and events[#events] and events[#events].ppq >= edge then
        local cut = {}
        for _, e in ipairs(events) do if e.ppq < edge - 1 then cut[#cut + 1] = e end end
        if edge - 1 > (cut[#cut] and cut[#cut].ppq or -1) and events[1].ppq <= edge - 1 then cut[#cut + 1] = { ppq = edge - 1, value = math.floor(C.value_at(events, edge - 1) + 0.5) } end
        if #cut > 0 then events = cut; ext = events[#events].ppq; has_tail = ext >= note.e end
    end
    local first = events[1] and events[1].ppq or note.s
    local pre = first < note.s
    local find_leadin_cached = not lead and find_leadin(take, note, ch) ~= nil     -- an existing lead-in stays: no reset cutting it off
    -- a curve that starts at the note start with a bent value sets that value one tick before note-on itself (no neutral bend before it: that would draw a
    -- jump from the middle line at the left edge); an older neutral bend there is replaced
    local start_here = (not pre) and (not find_leadin_cached) and note.s > 0 and events[1] and events[1].ppq <= note.s + 4 and math.abs(events[1].value - 8192) > 8 and true or false
    -- Before the line you drew the pitch is neutral, and jumps to its first value (like the jump back to neutral after its end).
    local lead_at
    if lead and events[1] and math.abs(events[1].value - 8192) > 8 and first - 1 >= math.max(0, lower - 1) and first - 1 ~= note.s - 1 then lead_at = first - 1 end
    -- an older tail is replaced only when a new one is written (the old chain of events after the note, or as far as the new one goes)
    local del_end = note.e
    if has_tail then
        local old_end = C.tail_chain(cache.ev[ch] or {}, note.e, lim, gap_ppq(take, note.e))
        del_end = math.min(lim, math.max(old_end or note.e, ext))
    end
    -- Where the old curve is deleted from: a new lead-in replaces the old one from its own start; a whole-note line (lead) starts clean at the neutral
    -- bend before note-on; an edit of a part (time selection, Ctrl) leaves what is before the note start alone, so an existing lead-in stays intact.
    local del_from = pre and (first - 1) or (lead and note.s - 1 or note.s)
    local tp = reaper.time_precise()
    local lo_ppq, hi_ppq = math.min(note.s, first) - 1, del_end
    local stream = read_stream(take)
    local keep = {}
    local span = S.wc_span
    S.wc_span = nil
    if stream and span then
        for _, e in ipairs(stream.evs) do
            if (e.ppq >= span[2] and e.ppq <= span[3] and S.is_slide_press(e, span[1])) or (e.ppq >= span[4] and e.ppq <= span[5] and is_bend(e, span[1])) then
                e.msg = string.char((e.msg:byte(1) & 0xF0) | ch) .. e.msg:sub(2)
            end
        end
    end
    if stream then
        for i, e in ipairs(stream.evs) do
            if e.ppq >= lo_ppq and e.ppq <= hi_ppq and is_bend(e, ch) then
                local ppq = e.ppq
                local v = e.msg:byte(2) | (e.msg:byte(3) << 7)
                if ppq >= del_from and (ppq < note.e or has_tail) then keep[i] = false
                elseif ppq == note.e and v == 8192 and not next_note_follows then keep[i] = false
                elseif ppq == note.s - 1 then if start_here then keep[i] = false else has_reset = true end end
            end
        end
    else
        local lo, hi = cc_lower_bound(take, lo_ppq), cc_lower_bound(take, hi_ppq + 1)
        for i = hi - 1, lo, -1 do
            local ok, _, _, ppq, cmsg, cch, m2, m3 = reaper.MIDI_GetCC(take, i)
            if ok and cmsg == 0xE0 and cch == ch then
                if ppq >= del_from and (ppq < note.e or has_tail) then reaper.MIDI_DeleteCC(take, i)
                elseif ppq == note.e and (m2 | (m3 << 7)) == 8192 and not next_note_follows then reaper.MIDI_DeleteCC(take, i)
                elseif ppq == note.s - 1 then if start_here then reaper.MIDI_DeleteCC(take, i) else has_reset = true end end
            end
        end
    end
    local adds = {}
    S.t_del = (reaper.time_precise() - tp) * 1000; tp = reaper.time_precise()
    local function bend(ppq, v)
        if stream then adds[#adds + 1] = { ppq, v } else reaper.MIDI_InsertCC(take, false, false, ppq, 0xE0, ch, v & 0x7F, v >> 7, true) end
    end
    -- The last value now holds after note-off, so the next note on this channel gets its neutral reset (unless it already has a bend of its own
    -- at its start), or it would start with this note's pitch. (Checked before the new events go in: the list is still sorted.)
    local nxt
    for _, n in ipairs(cache.notes) do
        if n.ch == ch and n.s > note.e and (not nxt or n.s < nxt.s) then nxt = n end
    end
    local next_reset
    if nxt and nxt.s > 0 then
        local has = false
        local a, b = cc_lower_bound(take, nxt.s - 1), cc_lower_bound(take, nxt.s + 1)
        for i = a, b - 1 do
            local ok, _, _, _, cmsg, cch = reaper.MIDI_GetCC(take, i)
            if ok and cmsg == 0xE0 and cch == ch then has = true break end
        end
        if not has then next_reset = nxt.s - 1 end
    end
    -- a neutral bend just before note-on, so what an earlier note left behind does not leak in; nothing at note-off (a longer note holds its last pitch)
    if note.s > 0 and not has_reset and not pre and (lead or not find_leadin_cached) then bend(note.s - 1, start_here and math.floor(events[1].value + 0.5) or 8192) end
    if lead_at then bend(lead_at, 8192) end
    -- Back to neutral, ready for whatever comes next on this channel: right after the end of a tail you drew; for a curve that ends inside the
    -- note, after the release time of the window (an older tail after the note is left alone). Skipped when the curve already ends neutral,
    -- and never past the next note's own reset.
    local jump
    local last_val = events[#events] and events[#events].value
    if last_val and math.abs(last_val - 8192) > 8 then
        if has_tail and not S.hold_on then jump = ext + 1
        elseif has_tail then          -- the sound is still in its release after the tail: hold the last pitch for the release time
            jump = math.floor(reaper.MIDI_GetPPQPosFromProjTime(take, reaper.MIDI_GetProjTimeFromPPQPos(take, ext) + S.hold_s) + 0.5)
        elseif S.hold_on then
            jump = math.floor(reaper.MIDI_GetPPQPosFromProjTime(take, reaper.MIDI_GetProjTimeFromPPQPos(take, note.e) + S.hold_s) + 0.5)
            if stream then          -- bends that stay after the old tail has been taken out
                for i, e in ipairs(stream.evs) do
                    if keep[i] ~= false and e.ppq > note.e and e.ppq <= jump and is_bend(e, ch) then jump = nil break end
                end
            else
                local a, b = cc_lower_bound(take, note.e + 1), cc_lower_bound(take, jump + 1)
                for i = a, b - 1 do
                    local ok, _, _, _, cmsg, cch = reaper.MIDI_GetCC(take, i)
                    if ok and cmsg == 0xE0 and cch == ch then jump = nil break end
                end
            end
        end
        if S.glide_writing then jump = nil end          -- Glide: no jump back to neutral, the last pitch stays
        if jump and edge and jump > edge then jump = edge end          -- the release is cut short at the item's edge: back to neutral just before it
        if jump and (jump > lim or jump <= (events[#events].ppq or 0)) then jump = nil end
    end
    S.t_ins0 = (reaper.time_precise() - tp) * 1000; tp = reaper.time_precise()
    for _, e in ipairs(events) do bend(e.ppq, e.value) end
    if jump then bend(jump, 8192) end
    if next_reset then bend(next_reset, 8192) end
    if stream and not write_stream(take, stream, keep, adds, ch) then
        reaper.Undo_EndBlock2(0, "MPEcreator: nothing written", -1)
        S.status = "the take's MIDI did not come back as expected; the old MIDI was restored"
        return nil
    end
    S.t_ins = (reaper.time_precise() - tp) * 1000; tp = reaper.time_precise()
    reaper.MIDI_Sort(take)
    S.t_sort = (reaper.time_precise() - tp) * 1000; tp = reaper.time_precise()
    -- joined by straight lines (REAPER's default shape is square = steps)
    lo, hi = cc_lower_bound(take, math.min(note.s, first)), cc_lower_bound(take, has_tail and ext + 1 or note.e)
    local last_ppq = events[#events] and events[#events].ppq or math.huge
    for i = lo, hi - 1 do
        local ok, _, _, ppq, cmsg, cch = reaper.MIDI_GetCC(take, i)
        -- the last event of the curve holds its value (square); a line from it to the next event would glide there slowly
        if ok and cmsg == 0xE0 and cch == ch then reaper.MIDI_SetCCShape(take, i, ppq >= last_ppq and 0 or 1, 0, true) end
    end
    reaper.MIDI_Sort(take)
    S.t_shape = (reaper.time_precise() - tp) * 1000
    reaper.Undo_EndBlock2(0, "MPEcreator: " .. (label or "pitch curve") .. " on one note", -1)
    S.t_write = (reaper.time_precise() - t0) * 1000
    return ch
end

-- the pitch bends now inside the note on a channel (not the reset just before it, nor the one at note-off)
-- Reset to Flat for a whole note: every pitch bend of the note on its channel is removed, the release tail after it too (up to the next note
-- on the channel, as far as its chain of events goes), and one neutral bend goes just before note-on so the note starts at its own pitch.
local function reset_note(take, note)
    local t0 = reaper.time_precise()
    refresh_cache(take)
    local ch = note.ch
    mark_managed(take, ch)
    local lim = math.huge
    for _, n in ipairs(cache.notes) do
        if n.ch == ch and n.s > note.e and n.s - 2 < lim then lim = n.s - 2 end
    end
    local stop = math.min(lim, C.tail_chain(cache.ev[ch] or {}, note.e, lim, gap_ppq(take, note.e)) or note.e)
    local from = find_leadin(take, note, ch) or note.s            -- the lead-in before the note goes too
    reaper.Undo_BeginBlock2(0)
    reaper.MIDI_Sort(take)
    local removed = 0
    local stream = read_stream(take)
    local done = false
    if stream then
        local keep, adds = {}, {}
        for i, e in ipairs(stream.evs) do
            if e.ppq >= from - 1 and e.ppq <= stop and is_bend(e, ch) then keep[i] = false; removed = removed + 1 end
        end
        if note.s > 0 then adds[1] = { note.s - 1, 8192 } end
        done = write_stream(take, stream, keep, adds, ch)
        if not done then removed = 0 end
    end
    if not done then
        local lo, hi = cc_lower_bound(take, from - 1), cc_lower_bound(take, stop + 1)
        for i = hi - 1, lo, -1 do
            local ok, _, _, ppq, cmsg, cch = reaper.MIDI_GetCC(take, i)
            if ok and cmsg == 0xE0 and cch == ch then reaper.MIDI_DeleteCC(take, i); removed = removed + 1 end
        end
        if note.s > 0 then reaper.MIDI_InsertCC(take, false, false, note.s - 1, 0xE0, ch, 8192 & 0x7F, 8192 >> 7, false) end
    end
    reaper.MIDI_Sort(take)
    reaper.Undo_EndBlock2(0, "MPEcreator: reset to flat on one note", -1)
    S.t_write = (reaper.time_precise() - t0) * 1000
    return removed
end
-- Clear curve (his rule 16 Dec 2026): every pitch bend of the note's channel inside [lo, hi] goes and the curve is flat there, exactly as wide as the
-- white box (or the selection), also before the note start (back to the end of the previous note on the channel) and in the tail (up to two ticks
-- before the next note on the channel). Outside the range nothing changes: the old curve goes on right after it (hard edges). Returns the number
-- of bends removed, or nil when the range is empty.
S.flat_range = function(take, note, lo, hi)
    refresh_cache(take)
    local ch = note.ch
    local lower, lim = 0, math.huge
    for _, n in ipairs(cache.notes) do
        if n.ch == ch and n.e <= note.s and n.e + 1 > lower then lower = n.e + 1 end
        if n.ch == ch and n.s > note.e and n.s - 2 < lim then lim = n.s - 2 end
    end
    lower = math.min(lower, math.max(0, note.s - 1))
    lo, hi = math.max(math.floor(lo), lower), math.min(math.floor(hi + 0.5), lim)
    if hi - lo < 1 then return nil end
    local ev = cache.ev[ch] or {}
    local function val(t)          -- the old curve at tick t (a held value stays until the next event)
        local a, b
        for _, e in ipairs(ev) do if e.ppq <= t then a = e else b = e; break end end
        if not a then return 8192 end
        if a.square or not b then return a.value end
        return a.value + (b.value - a.value) * (t - a.ppq) / (b.ppq - a.ppq)
    end
    local at, before_own, after_bent = {}, false, false
    for _, e in ipairs(ev) do
        at[e.ppq] = true
        if e.ppq >= lower and e.ppq < lo then before_own = true end
        if e.ppq > hi and e.ppq <= lim and math.abs(e.value - 8192) > 8 then after_bent = true end
    end
    local del_hi = hi
    if not after_bent then          -- nothing bent of the curve after the range: its leftover neutral events (the jump after the release hold) go too
        local ce = C.tail_chain(ev, note.e, lim, gap_ppq(take, note.e))
        if ce and ce > hi then del_hi = ce end
    end
    mark_managed(take, ch)
    reaper.Undo_BeginBlock2(0)
    reaper.MIDI_Sort(take)
    local removed = 0
    local a, b = cc_lower_bound(take, lo), cc_lower_bound(take, del_hi + 1)
    for i = b - 1, a, -1 do
        local ok, _, _, _, cmsg, cch = reaper.MIDI_GetCC(take, i)
        if ok and cmsg == 0xE0 and cch == ch then reaper.MIDI_DeleteCC(take, i); removed = removed + 1 end
    end
    local function put(t, v)
        v = math.max(0, math.min(16383, math.floor(v + 0.5)))
        reaper.MIDI_InsertCC(take, false, false, t, 0xE0, ch, v & 0x7F, v >> 7, true)
    end
    local bent_before = before_own and math.abs(val(lo - 1) - 8192) > 8
    if bent_before and lo - 1 >= lower and not at[lo - 1] then put(lo - 1, val(lo - 1)) end          -- the old curve up to the edge
    if bent_before or (note.s > 0 and lo <= note.s - 1) then put(lo, 8192) end          -- flat from the edge (also the neutral reset before note-on)
    if after_bent then
        put(hi, 8192)
        if not at[hi + 1] then put(hi + 1, val(hi + 1)) end          -- ...and the old curve from the other edge on
    end
    reaper.MIDI_Sort(take)
    -- joined by straight lines: a one-tick step at each edge, flat in between (no held value that the tail rule would take for the end of the curve)
    a, b = cc_lower_bound(take, lo - 1), cc_lower_bound(take, hi + 2)
    for i = a, b - 1 do
        local ok, _, _, _, cmsg, cch = reaper.MIDI_GetCC(take, i)
        if ok and cmsg == 0xE0 and cch == ch then reaper.MIDI_SetCCShape(take, i, 1, 0, true) end
    end
    reaper.MIDI_Sort(take)
    reaper.Undo_EndBlock2(0, "MPEcreator: clear curve", -1)
    return removed
end

-- The curve of a note as it now stands in the take, for the yellow line: its bends from the first one (a lead-in before the note, or the note start)
-- through the release tail, up to the next note on the channel.
local function written_events(take, note, ch, first_ppq)
    refresh_cache(take)             -- the take has just been changed
    local lim = math.huge
    for _, n in ipairs(cache.notes) do
        if n.ch == ch and n.s > note.e and n.s - 2 < lim then lim = n.s - 2 end
    end
    local pre_start = find_leadin(take, note, ch) or note.s
    local start = math.min(note.s, first_ppq or note.s, pre_start)
    local stop = math.min(lim, C.tail_chain(cache.ev[ch] or {}, note.e, lim, gap_ppq(take, note.e)) or note.e)
    local out = {}
    local lo, hi = cc_lower_bound(take, start), cc_lower_bound(take, stop + 1)
    for i = lo, hi - 1 do
        local ok, _, _, ppq, cmsg, cch, m2, m3 = reaper.MIDI_GetCC(take, i)
        if ok and cmsg == 0xE0 and cch == ch then
            local e = { ppq = ppq, value = m2 | (m3 << 7) }
            if reaper.MIDI_GetCCShape then local _, sh = reaper.MIDI_GetCCShape(take, i); e.square = (sh == 0) end          -- a held value: drawn as a step
            out[#out + 1] = e
        end
    end
    return out
end

-- The yellow curves of the selected notes (at most 40), kept until the MIDI or the selection changes. `skip`: the note being edited right now.
local sel_cache = { key = nil, take = nil, list = {} }
local function selected_curves(take, skip)
    refresh_cache(take)
    local idxs, i = {}, -1
    while #idxs < 40 do
        i = reaper.MIDI_EnumSelNotes(take, i)
        if not i or i < 0 then break end
        idxs[#idxs + 1] = i
    end
    local key = tostring(cache.hash) .. "|" .. table.concat(idxs, ",")
    if sel_cache.key ~= key or sel_cache.take ~= take then
        local list = {}
        for _, idx in ipairs(idxs) do
            local n = note_info(take, idx)
            if n then
                local ev = written_events(take, n, n.ch, nil)
                local bent = false
                for _, e in ipairs(ev) do if math.abs(e.value - 8192) > 8 then bent = true break end end
                if bent then list[#list + 1] = { note = n, events = ev, idx = idx } end
            end
        end
        sel_cache = { key = key, take = take, list = list }
    end
    if not skip then return sel_cache.list end
    local out = {}
    for _, c in ipairs(sel_cache.list) do if c.idx ~= skip.idx then out[#out + 1] = c end end
    return out
end

local function note_bends(take, note, ch)
    local out = {}
    local lo, hi = cc_lower_bound(take, note.s), cc_lower_bound(take, note.e)
    for i = lo, hi - 1 do
        local ok, _, _, ppq, cmsg, cch, m2, m3 = reaper.MIDI_GetCC(take, i)
        if ok and cmsg == 0xE0 and cch == ch then out[#out + 1] = { ppq = ppq, value = m2 | (m3 << 7) } end
    end
    return out
end

local function conv_for(take)
    return { ppq_to_time = function(p) return reaper.MIDI_GetProjTimeFromPPQPos(take, p) end,
             time_to_ppq = function(t) return reaper.MIDI_GetPPQPosFromProjTime(take, t) end }
end

-- ---------- the box of the selected note ----------
-- A white box shows the stretch of the selected note's curve that the tools work on: by default from the note start to the end of its release
-- tail, as high as the curve's highest amplitude around the note's pitch line (at least two rows). Drag an edge to scale what is inside (left/right:
-- time, top/bottom: amplitude). Shift+Ctrl+Win drag makes the box smaller (only that stretch); a click gives the default back.
local boxes = {}          -- per note: the box the user made: { lo, hi, A, locked }
local function setbox(key, t) local old = boxes[key]; if old and old.locked then t.locked = true end; boxes[key] = t end
local function bkey(take, note) return tostring(take) .. ":" .. note.s .. ":" .. note.pitch end
-- Step 7: an inner selection box inside a solid box (Shift+Ctrl+Win drag inside it). While it exists it takes the place of the box of that note
-- (boxes[key] = the inner box, locked), so Clear curve, Import and Draw act only inside it; `outer` is the solid box that comes back when it ends.
local isel = nil          -- { key, outer = { lo, hi, At, Ab, locked } }
local last_sel = nil          -- the note that was selected until now (to see that a connection's destination was clicked)
local detach_press = false
local sel_fix = nil          -- after a connection: REAPER selects the destination note by itself when it is clicked; for a moment the source note is made the only selected one again
local conn = nil          -- step 8: a connection from the red end point waits for its destination note: { key, note }
-- how far a curve of this note may reach: two ticks before the next note on its channel
local function chan_limit(note)
    local lim = math.huge
    local ch = note.ch
    for _, n in ipairs(cache.notes) do if n.ch == ch and n.s > note.e and n.s - 2 < lim then lim = n.s - 2 end end
    return lim
end
local function sel_note(take)          -- the one selected note (nil when none or several)
    local i1 = reaper.MIDI_EnumSelNotes(take, -1)
    if not i1 or i1 < 0 then return nil end
    local i2 = reaper.MIDI_EnumSelNotes(take, i1)
    if i2 and i2 >= 0 then return nil end
    return note_info(take, i1)
end
local function find_note(take, note)
    local _, nn = reaper.MIDI_CountEvts(take)
    for i = 0, nn - 1 do
        local n = note_info(take, i)
        if n and n.s == note.s and n.pitch == note.pitch then return n end
    end
end
local function select_only(take, s, pitch)          -- the note at s with this pitch is the only selected one
    local _, nn = reaper.MIDI_CountEvts(take)
    for i = 0, nn - 1 do
        local okn, _, _, s_, _, _, p_ = reaper.MIDI_GetNote(take, i)
        if okn then reaper.MIDI_SetNote(take, i, s_ == s and p_ == pitch, nil, nil, nil, nil, nil, nil, true) end
    end
    reaper.MIDI_Sort(take)
end
local function box_for(take, note, nocustom)
    refresh_cache(take)
    C.RANGE = S.range
    local ch = note.ch
    local ev = cache.ev[ch] or {}
    local lim = chan_limit(note)
    local last = math.max(note.s, math.ceil(note.e))          -- the box reaches the note-off itself: a glide can arrive exactly where the next note starts
    local tail = C.tail_chain(ev, note.e, lim, gap_ppq(take, note.e))
    if tail then          -- the box ends at the last bent event: the neutral jump after the release time is not part of it
        local keep
        for _, e in ipairs(ev) do
            if e.ppq >= note.e and e.ppq <= tail and math.abs(e.value - 8192) > 8 then keep = e.ppq end
        end
        tail = keep
    end
    local b = (not nocustom) and boxes[bkey(take, note)] or nil
    local floor = lead_floor(note)
    local isl = isel and isel.key == bkey(take, note) and isel.outer or nil          -- the inner selection stays inside the box it was made in
    if isl and isl.lo then floor = math.max(floor, isl.lo); lim = math.min(lim, isl.hi) end
    -- by default from the lead-in (if the note has one), else from the tick before the note: the bend then has its value before the note starts (no jump from
    -- the middle line); not when the previous note on the channel still occupies that tick
    local lo, hi = find_leadin(take, note, ch) or ((note.s > 0 and floor <= note.s - 1) and note.s - 1 or note.s), math.max(last, tail or last)
    hi = math.min(hi, lim)          -- (two ticks before the next note on the channel)
    if b and b.lo then lo, hi = math.max(floor, b.lo), math.min(lim, b.hi) end
    if hi - lo < 4 then lo, hi = note.s, math.max(last, note.s + 4) end
    local pts = { { ppq = lo, value = C.value_at(ev, lo) } }
    for _, e in ipairs(ev) do if e.ppq > lo and e.ppq < hi then pts[#pts + 1] = { ppq = e.ppq, value = e.value } end end
    pts[#pts + 1] = { ppq = hi, value = C.value_at(ev, hi) }
    local At, Ab = 0, 0                              -- how far the curve goes above / below the pitch line
    for _, p in ipairs(pts) do
        local d = p.value - 8192
        if d > At then At = d end
        if -d > Ab then Ab = -d end
    end
    local A = math.max(At, Ab)
    local flat = A <= 8
    local Amin = 8192 / C.RANGE                      -- one row each side of the pitch line
    if flat then At, Ab = (b and (b.At or b.A)) or Amin, (b and (b.Ab or b.A)) or Amin
    elseif b then At, Ab = math.max(At, b.At or 0), math.max(Ab, b.Ab or 0) end          -- room above / below the curve, set by hand (Ctrl on a handle)
    At, Ab = math.max(At, Amin), math.max(Ab, Amin)
    local oAt, oAb          -- the solid box around an inner selection: as high as the whole curve inside it (so it follows a shifted selection)
    if isl and isl.lo then
        oAt, oAb = math.max(isl.At or 0, Amin), math.max(isl.Ab or 0, Amin)
        for _, e in ipairs(ev) do
            if e.ppq >= isl.lo and e.ppq <= isl.hi then
                local d = e.value - 8192
                if d > oAt then oAt = d end
                if -d > oAb then oAb = -d end
            end
        end
    end
    return { note = note, ch = ch, lo = lo, hi = hi, locked = (b and b.locked) or nil, inner = isl and true or nil, oAt = oAt, oAb = oAb, A = math.max(At, Ab), At = At, Ab = Ab, pts = pts, flat = flat, lim = lim, floor = floor }
end
-- Freehand corrects: when the note already has a curve and the stroke covers less than 90% of that curve (its whole span: lead-in, note, release tail,
-- up to the end point), only the stretch drawn over is replaced and the rest stays. A stroke across all of the curve, or on a note without a curve,
-- is the curve of the note.
local function is_correction(take, note, first, last)
    local bx = box_for(take, note, true)          -- the curve as written, not a box of your own
    local lo, hi = bx.lo, bx.hi
    local len = math.max(1, hi - lo)
    local a, b = math.max(first, lo), math.min(last, hi)
    if (b - a) >= 0.9 * len then return false end
    refresh_cache(take)
    for _, e in ipairs(cache.ev[note.ch] or {}) do
        if e.ppq >= lo and e.ppq <= hi and math.abs(e.value - 8192) > 8 then return true end          -- a neutral bend is no curve
    end
    return false
end
curve_end_of = function(take, note) local b = box_for(take, note, true); return b and b.hi end
local box_memo = { key = nil, box = nil }
local function end_isel()          -- the inner selection ends: the solid box it was made in is back
    if not isel then return end
    boxes[isel.key] = (isel.outer and not isel.outer.default) and isel.outer or nil          -- (a default box: no box of your own afterwards)
    isel = nil
    box_memo = { key = nil, box = nil }
end
local function get_box(take)
    local note = sel_note(take)
    if not note then return nil end
    refresh_cache(take)
    local b = boxes[bkey(take, note)]
    local key = table.concat({ tostring(cache.hash), note.s, note.pitch, note.ch, b and b.lo or "", b and b.hi or "", b and b.A or "", b and b.At or "", b and b.Ab or "", S.range, isel and "i" or "" }, "|")
    if box_memo.key ~= key then box_memo = { key = key, box = box_for(take, note) } end
    return box_memo.box
end
-- The box of the note being edited, as the universe of its edits: { lo, hi, custom }. nil when the box is off or this is not the one selected note.
local function box_universe(take, n)
    if not S.show_box then return nil end
    local sn = sel_note(take)
    if not (sn and sn.s == n.s and sn.pitch == n.pitch) then return nil end
    local b = get_box(take)
    if not b then return nil end
    local c = boxes[bkey(take, n)]
    return { lo = b.lo, hi = b.hi, custom = (c and c.lo) and true or false }
end
-- The default box adapts in time (his rule 12 Dec): a stroke past its right or left edge widens it to where the stroke ends, up to the reset before the next
-- note on the channel (right) and back to the end of the previous note on the channel (left). A box made by hand (Shift+Ctrl+Win+drag) never grows.
local function widened_universe(take, n, ub, first_ppq, last_ppq)
    if not ub or ub.custom then return ub end
    refresh_cache(take)
    local lo = math.min(ub.lo, math.max(first_ppq, lead_floor(n)))
    local hi = math.max(ub.hi, math.min(last_ppq, chan_limit(n)))
    return { lo = lo, hi = hi, custom = false, widened = (lo < ub.lo or hi > ub.hi) }
end
-- ---------- warping the box with dots ----------
-- A pending edit of the box: P = { b = the box as it was, lo2, hi2 = its new ends, kt, kb = scale of the part above / below the pitch line,
-- dots = { { u = original place 0..1 along the box, t2 = new place 0..1, k = scale there, side = "t" or "b" } } }.
-- The dots of both edges bend time (u -> t2, straight between them); the dots of one edge also set the scale of that side over the new time.
local function pl(knots, x, ix, iy)          -- straight pieces through knots (sorted by ix); flat outside
    local n = #knots
    if x <= knots[1][ix] then return knots[1][iy] end
    if x >= knots[n][ix] then return knots[n][iy] end
    for i = 1, n - 1 do
        local a, b = knots[i], knots[i + 1]
        if x <= b[ix] then
            if b[ix] == a[ix] then return b[iy] end
            return a[iy] + (b[iy] - a[iy]) * (x - a[ix]) / (b[ix] - a[ix])
        end
    end
    return knots[n][iy]
end
local function warp_knots(P)
    local ds = {}
    for _, d in ipairs(P.dots) do ds[#ds + 1] = { d.u, d.t2 } end
    table.sort(ds, function(x, y) return x[1] < y[1] end)
    local k = { { 0, 0 } }
    for _, d in ipairs(ds) do k[#k + 1] = d end
    k[#k + 1] = { 1, 1 }
    return k
end
local function side_knots(P, side)             -- scale of one side over the NEW time: (t2, k), 1 at both ends
    local ds = {}
    for _, d in ipairs(P.dots) do if d.side == side then ds[#ds + 1] = { d.t2, d.k } end end
    table.sort(ds, function(x, y) return x[1] < y[1] end)
    local k = { { 0, 1 } }
    for _, d in ipairs(ds) do k[#k + 1] = d end
    k[#k + 1] = { 1, 1 }
    return k
end
local take_snapshot, restore_snapshot          -- the take as it was before a waiting edit wrote into it (defined below)
S.dots_moved = function(P)          -- a dot changes the curve only once it has been dragged (a dot kept from the last step, or one just added, does not)
    for _, d in ipairs(P.dots) do
        if d.k0 == nil or math.abs(d.k - d.k0) > 1e-6 or math.abs(d.t2 - d.t20) > 1e-6 then return true end
    end
    return false
end
S.dots_at = function(P)          -- the dots of a box edit as ticks and sides, so they can stay on the box after the edit is a step of the history
    if not (P and #P.dots > 0) then return nil end
    local out = { key = P.key }
    local lo, span = P.lo2 + (P.dt or 0), P.hi2 - P.lo2
    for _, d in ipairs(P.dots) do out[#out + 1] = { ppq = lo + d.t2 * span, side = d.side } end
    return out
end
S.put_dots = function(P)          -- the kept dots go onto the new box edit (amplitude x1: they change nothing until dragged)
    local kd = S.keep_dots
    S.keep_dots = nil
    if not (kd and P and kd.key == P.key) then return end
    local span = P.b.hi - P.b.lo
    if span <= 0 then return end
    for _, k in ipairs(kd) do
        local u = (k.ppq - P.b.lo) / span
        if u > 0.005 and u < 0.995 then P.dots[#P.dots + 1] = { u = u, t2 = u, k = 1, side = k.side, k0 = 1, t20 = u } end
    end
    table.sort(P.dots, function(a, b) return a.u < b.u end)
end
S.pend_changed = function(P)          -- has the edit that waits changed anything yet?
    return (P.written or S.dots_moved(P) or P.kt ~= 1 or P.kb ~= 1 or (P.dv or 0) ~= 0 or (P.dt or 0) ~= 0 or P.lo2 ~= P.b.lo or P.hi2 ~= P.b.hi) and true or false
end
local function new_pend(take, b)
    S.sess_begin(take)
    return { take = take, key = bkey(take, b.note), b = b, hash = cache.hash, lo2 = b.lo, hi2 = b.hi, kt = 1, kb = 1, dv = 0, dt = 0, dots = {} }
end
-- the box's content, moved, warped and scaled. Neutral where the old box was and the new one is not. Returns the events and the range they replace.
local function pend_events(P)
    local b = P.b
    local span = b.hi - b.lo
    local dt, dv = P.dt or 0, P.dv or 0                 -- the shift: later (+) / earlier (-) in ticks, up (+) / down (-) in bend units
    local clo, chi = P.lo2 + dt, P.hi2 + dt             -- where the content now lies
    local rlo, rhi = math.max(b.floor or b.note.s, math.min(b.lo, clo)), math.max(b.hi, chi)
    local out = {}
    local function put(ppq, v)
        ppq = math.floor(ppq + 0.5)
        v = math.max(0, math.min(16383, math.floor(v + 0.5)))
        local n = #out
        if n > 0 and out[n].ppq >= ppq then out[n].value = v; return end
        out[n + 1] = { ppq = ppq, value = v }
    end
    local pts = {}
    for i, p in ipairs(b.pts) do
        -- the neutral reset one tick before the note (the start of a lead-in) stays neutral when the box is scaled
        pts[#pts + 1] = { u = (p.ppq - b.lo) / span, v = p.value, reset = (i == 1 and p.ppq < b.note.s and p.value == 8192) or nil }
    end
    for _, d in ipairs(P.dots) do                  -- a point at every dot, so the scale can change between the original points
        local ppq = b.lo + d.u * span
        pts[#pts + 1] = { u = d.u, v = C.value_at(b.pts, ppq) }
    end
    table.sort(pts, function(x, y) return x.u < y.u end)
    local wk, tk, bk = warp_knots(P), side_knots(P, "t"), side_knots(P, "b")
    if clo > rlo then put(rlo, 8192); put(clo - 1, 8192) end                 -- (a content that starts before the note is cut at the note start)
    local ns = b.floor or b.note.s                   -- the content cannot go before the earliest tick the box may reach
    local before                                   -- the last point that fell before the start of the note (a shift to the left)
    for _, p in ipairs(pts) do
        local u2 = pl(wk, p.u, 1, 2)
        local dev = p.v - 8192
        -- scaling stretches the curve from edge to edge (his rule, 18 Dec 2026: "scaling must be from top to top"): the box's old bottom and top
        -- (B, T) go to the new ones (B2, T2) and every value in between moves in proportion, so a straight line stays straight and the edge
        -- that is not dragged stays where it is. A box without a curve (flat) keeps the old rule (each side scaled from the pitch line).
        local T, B = (b.At or 0), -(b.Ab or 0)
        local T2, B2 = T * pl(tk, u2, 1, 2) * P.kt, B * pl(bk, u2, 1, 2) * P.kb
        local nd
        if p.reset then nd = 0
        elseif T - B >= 1 and not b.flat then nd = B2 + (dev - B) * (T2 - B2) / (T - B)
        else nd = dev * (dev >= 0 and pl(tk, u2, 1, 2) * P.kt or pl(bk, u2, 1, 2) * P.kb) end
        local ppq, v = clo + u2 * (P.hi2 - P.lo2), 8192 + nd + dv
        if ppq < ns then
            before = { ppq, v }
        else
            if before and ppq > ns then put(ns, before[2] + (v - before[2]) * (ns - before[1]) / (ppq - before[1])) end
            before = nil
            put(ppq, v)
        end
    end
    -- where the old box was and the new one is not: neutral, except after a box that reached note-off: there the end value holds (the release hold
    -- and the jump back to neutral follow it, his rule 14 Dec 2026)
    if chi < rhi and b.hi < b.note.e - 1 then put(chi + 1, 8192); put(rhi, 8192) end
    return out, rlo, rhi
end
local function box_events(b, lo2, hi2, ky)
    return pend_events({ b = b, lo2 = lo2, hi2 = hi2, kt = ky, kb = ky, dots = {} })
end
local pend = nil          -- the waiting edit of the box (see above), nil when none
S.sess_begin = function() end          -- replaced below (the edit session)
S.sess_snap = function(take) return take_snapshot and take_snapshot(take) end
local active                -- (the handles of Points: set further down)
local glide = nil          -- Glide mode, a glide that is being set: { note, B, sx, sv, gx, gv, tx, tv, maxx, snap, written, hash, key }
local glide_draw = nil     -- what draw() shows for the Glide tool: the same table (waiting) or a fresh one
local pstroke = nil       -- the waiting Freehand stroke(s) of the selected note: { take, key, hash, note, pts = { {ppq, value, alt} } }, nil when none
-- where the box is drawn: geometry of the box with a waiting edit applied
local function box_geom(mapper, b, P)
    local rh = mapper.view.rowHeight
    local g = { cy = mapper.y(b.note.pitch), hpxT = b.At / 8192 * C.RANGE * rh, hpxB = b.Ab / 8192 * C.RANGE * rh }
    local lo2, hi2, kt, kb = b.lo, b.hi, 1, 1
    g.dvpx = 0
    if P then
        lo2, hi2, kt, kb = P.lo2 + (P.dt or 0), P.hi2 + (P.dt or 0), P.kt, P.kb
        g.dvpx = (P.dv or 0) / 8192 * C.RANGE * rh              -- a shift up moves the box up while you drag; Apply gives the fitting box back
    end
    g.cm = g.cy - g.dvpx                                        -- the middle of the box
    g.x1, g.x2, g.kt, g.kb, g.P = mapper.x(lo2), mapper.x(hi2), kt, kb, P
    g.tk, g.bk = P and side_knots(P, "t") or { { 0, 1 }, { 1, 1 } }, P and side_knots(P, "b") or { { 0, 1 }, { 1, 1 } }
    function g.top(u2) return g.cm - g.hpxT * kt * pl(g.tk, u2, 1, 2) end
    function g.bot(u2) return g.cm + g.hpxB * kb * pl(g.bk, u2, 1, 2) end
    function g.px(u2) return g.x1 + u2 * (g.x2 - g.x1) end
    return g
end
-- the buttons above the white box: Apply and Cancel while an edit waits, Flat always (pressed with the base gesture, like everything else)
local BTN = { { "edit_box", "Edit", 46, false }, { "apply_box", "Apply", 52, true }, { "cancel_box", "Cancel", 56, true }, { "flat_box", "Clear curve", 80, false, false, true }, { "redo_raw", "Smooth", 60, false }, { "copy_box", "Copy", 44, false }, { "paste_box", "Paste", 50, false }, { "undo_box", "Undo", 46, false, false, true }, { "redo_hist", "Redo", 46, false, false, false },
              { "gp_straight", "Straight", 66, false, true }, { "gp_ease_in", "Slow start", 78, false, true }, { "gp_ease_out", "Slow end", 70, false, true },
              { "gp_s_curve", "S-curve", 64, false, true }, { "gp_s_reverse", "Reverse S", 78, false, true } }          -- 5th field: the Glide curve presets (shown only in Glide mode)
local function box_buttons(mapper, b, P, roll_w, waiting)
    local g = box_geom(mapper, b, P)
    local ytop = g.cm - g.hpxT * g.kt
    for _, kn in ipairs(g.tk) do ytop = math.min(ytop, g.top(kn[1])) end
    local total, list = 0, {}
    for _, d in ipairs(BTN) do
        local show
        if S.tool == 6 then show = d[1] ~= "edit_box" and ((waiting and d[4]) or d[5] or d[6])          -- Connect notes: no box; Apply and Cancel while a glide waits, and the curve presets
        elseif d[5] then show = false
        elseif d[1] == "redo_hist" then show = (S.sess and S.sess.pos < #S.sess.hist) and true or false          -- only while there is a step to go forward to
        elseif d[1] == "edit_box" or d[1] == "apply_box" then show = true          -- the two buttons of edit mode are always there
        elseif d[4] then show = S.edit_changed or waiting or false          -- Cancel: only when there is something to take back
        else show = true end
        if show then list[#list + 1] = d; total = total + d[3] + 4 end
    end
    local x = 6                        -- fixed in the top left corner: it does not move with zoom or scrolling
    local y = 4                      -- a row at the top edge of the roll
    local out = {}
    for _, d in ipairs(list) do
        out[#out + 1] = { cmd = d[1], label = d[2], x = math.floor(x), y = math.floor(y), w = d[3], h = 22 }
        x = x + d[3] + 4
    end
    return out
end
-- the lane buttons in the top right corner of the roll: they show another lane under the piano roll (REAPER's own "CC: Set CC lane to ..." actions;
-- a script cannot set the lane in any other way). Lift (the note-off velocity) has no such action: it loads a lane preset (Settings: slot number).
local LANE_BTN = { { "lane_peek", "Connections?", nil, 96 }, { "lane_chan", "Ch?", nil, 36 }, { "lane_pitch", "Pitch", 40366, 44 }, { "lane_slide", "CC74", 40312, 44 }, { "lane_press", "Pressure", 40368, 66 },
                   { "lane_vel", "Velocity", 40237, 64 }, { "lane_lift", "Lift", nil, 38 } }
local function lane_buttons(roll_w)
    -- (17 Dec 2026, his idea) the first button is a momentary look at the other view of the same pitch bends: "Connections?" in Freehand and
    -- Points (the selected notes as Connect notes sees them), "Freehand?" in Connect notes (the real curves, as Freehand and Points see them)
    local function lw(d) if d[1] == "lane_peek" then return S.tool == 6 and 76 or 96 end return d[4] end
    local function ll(d) if d[1] == "lane_peek" then return S.tool == 6 and "Freehand?" or "Connections?" end return d[2] end
    local total = 0
    for _, d in ipairs(LANE_BTN) do total = total + lw(d) + 4 end
    local x = roll_w - total - 22          -- (the scroll bar of the roll is at the far right)
    local out = {}
    for _, d in ipairs(LANE_BTN) do
        out[#out + 1] = { cmd = d[1], label = ll(d), x = math.floor(x), y = 4, w = lw(d), h = 22, action = d[3] }
        x = x + lw(d) + 4
    end
    return out
end
S.lane_buttons = lane_buttons          -- (for the mock test)
local function lane_button_at(roll_w, x, y)
    for _, bt in ipairs(lane_buttons(roll_w)) do
        if x >= bt.x and x < bt.x + bt.w and y >= bt.y and y < bt.y + bt.h then return bt end
    end
end
local function button_at(mapper, b, P, roll_w, x, y, waiting)
    for _, bt in ipairs(box_buttons(mapper, b, P, roll_w, waiting)) do
        if x >= bt.x and x < bt.x + bt.w and y >= bt.y and y < bt.y + bt.h then return bt end
    end
end
-- Flat: the content of the box becomes neutral (the whole box = what Reset to Flat does, with the release tail)
-- a box of your own that is smaller than the written curve (it covers only a stretch); a canvas that covers the whole curve counts as no box here
local function partial_box(take, n)
    local c = boxes[bkey(take, n)]
    if not (c and c.lo) then return nil end
    local d = box_for(take, n, true)
    if c.lo <= d.lo + 1 and c.hi >= d.hi - 1 then return nil end
    return c
end
local function flat_box(take, b)
    local n = find_note(take, b.note)
    if not n then return end
    local custom = partial_box(take, n)
    if not (custom and custom.lo) then
        local removed = reset_note(take, n)
        written = nil
        S.status = string.format("box flat: %d bends removed", removed)
        return
    end
    local out = limited(take, n, { { ppq = b.lo, value = 8192 }, { ppq = b.hi, value = 8192 } }, { b.lo, b.hi }, true, 0)          -- edge 0: the flat part is the whole width of the box or selection, no blending into the old curve
    local ch = out and write_curve(take, n, out, "flat box", false)
    written = nil
    S.status = ch and "box flat" or (S.lim_note or "nothing to change here")
end
local function pend_preview(take, P)
    local evs, rlo, rhi = pend_events(P)
    P.pre = { note = P.b.note, events = limited(take, P.b.note, evs, { rlo, rhi + 1 }, true, 1) or {}, glo = rlo, ghi = rhi }
end
-- a box edit is written to the pitch bends when you let go (so it can be judged), and stays "waiting" until Apply; Cancel puts the take back
local function pend_trial(take)
    local t0 = reaper.time_precise()
    local P = pend
    if not P or P.b.flat then return end
    if P.snap and P.written then restore_snapshot(take, P.snap) end
    P.snap = P.snap or take_snapshot(take)
    P.written = false
    local n = find_note(take, P.b.note)
    local evs, rlo, rhi = pend_events(P)
    local out = n and limited(take, n, evs, { rlo, rhi + 1 }, true, 1)
    local ch = out and write_curve(take, n, out, "warp box (waiting)", false)
    if ch then
        P.written = true
        written = nil
        local _, h = reaper.MIDI_GetHash(take, false, "")
        P.hash = h
        S.t_trial = (reaper.time_precise() - t0) * 1000
    else
        S.status = S.lim_note or "nothing to change here"
    end
end
local relink_hook = nil          -- set after connect_notes: after a box edit the end of a connected curve goes back onto its destination
local function drop_pend(take)
    if pend and pend.snap and pend.written then restore_snapshot(take, pend.snap) end
    pend = nil
end
local function apply_pend(take, keep_open)          -- keep_open: a canvas without a curve is only resized; it stays dashed until Apply fixes it
    local P = pend
    if not P then return end
    pend = nil
    if P.b.flat then
        boxes[P.key] = { lo = P.lo2, hi = P.hi2, At = P.b.At * P.kt, Ab = P.b.Ab * P.kb, locked = (not keep_open) or nil }
        S.status = "box resized (it has no curve yet)"
        return
    end
    local function put_box(t)          -- the edit is written: the box takes its new size; solid, unless the edit goes on (a stroke follows): then it stays dashed
        if keep_open then t.locked = nil; boxes[P.key] = t else t.locked = true; setbox(P.key, t) end
    end
    if P.written then
        put_box({ lo = math.max(P.b.floor or P.b.note.s, P.lo2 + (P.dt or 0)), hi = P.hi2 + (P.dt or 0) })
        written = nil
        S.status = "box applied"
        if relink_hook then relink_hook(take, P.b.note) end
        return
    end
    if not S.dots_moved(P) and P.kt == 1 and P.kb == 1 and (P.dv or 0) == 0 and (P.dt or 0) == 0 and P.lo2 == P.b.lo and P.hi2 == P.b.hi then
        local c = boxes[P.key]          -- edit mode without any change: nothing is written, the box is only fixed (or kept open) as it is
        put_box({ lo = P.b.lo, hi = P.b.hi, At = c and c.At, Ab = c and c.Ab })
        S.status = keep_open and "edit mode" or "box applied"
        return
    end
    local n = find_note(take, P.b.note)
    local evs, rlo, rhi = pend_events(P)
    local out = n and limited(take, n, evs, { rlo, rhi + 1 }, true, 1)
    local ch = out and write_curve(take, n, out, "warp box", false)
    if ch then
        put_box({ lo = math.max(P.b.floor or P.b.note.s, P.lo2 + (P.dt or 0)), hi = P.hi2 + (P.dt or 0) })
        written = nil
        S.status = "box applied"
        if relink_hook then relink_hook(take, P.b.note) end
    else
        S.status = S.lim_note or "nothing to change here"
    end
end
-- what a press at (x, y) hits on the box: a dot (kind "dot"), an edge or its handle (kind "edge"; x = "l"/"r", y = "t"/"b"), or nothing
local function box_hit(mapper, b, x, y)
    local g = box_geom(mapper, b, pend)
    if pend then
        for i, d in ipairs(pend.dots) do
            local dx = g.px(d.t2)
            local dy = d.side == "t" and g.top(d.t2) - 14 or g.bot(d.t2) + 14
            if (x - dx) ^ 2 + (y - dy) ^ 2 <= 324 then return { kind = "dot", i = i } end          -- grab radius 18
        end
    end
    if not b.flat and (x - g.px(0.5)) ^ 2 + (y - g.cm) ^ 2 <= 484 then return { kind = "move" } end          -- grab radius 22     -- the round handle in the middle shifts the content
    local tol = 8
    local in_x = x >= g.x1 - tol and x <= g.x2 + tol
    local u2 = (x - g.x1) / math.max(1, g.x2 - g.x1)
    local ytop = in_x and g.top(math.max(0, math.min(1, u2))) or nil
    local ybot = in_x and g.bot(math.max(0, math.min(1, u2))) or nil
    local hi_y, lo_y = g.cm - g.hpxT * g.kt, g.cm + g.hpxB * g.kb
    local in_y = y >= math.min(hi_y, ytop or hi_y) - tol and y <= math.max(lo_y, ybot or lo_y) + tol
    -- the left and right edges are NOT grabbable along their line (a stroke must be able to start at the note start): only their square handles,
    -- which sit 14 px outside the box
    -- (the grab area is an ellipse: 13 px across the edge, so that the start of the note stays free, and 26 px along it)
    local ex = (((x - (g.x1 - 14)) / 13) ^ 2 + ((y - g.cm) / 26) ^ 2 <= 1 and "l") or (((x - (g.x2 + 14)) / 13) ^ 2 + ((y - g.cm) / 26) ^ 2 <= 1 and "r") or nil
    -- the top and bottom handles also sit 14 px outside the box (above the top line, below the bottom line), in the middle of the box
    local hx = g.px(0.5)
    local ey, on_handle
    if ((x - hx) / 26) ^ 2 + ((y - (g.top(0.5) - 14)) / 13) ^ 2 <= 1 then ey, on_handle = "t", true
    elseif ((x - hx) / 26) ^ 2 + ((y - (g.bot(0.5) + 14)) / 13) ^ 2 <= 1 then ey, on_handle = "b", true
    elseif not b.flat then          -- the line itself adds a dot; a box without a curve has no dots: its lines are free for drawing
        ey = (ytop and math.abs(y - ytop) <= tol and "t") or (ybot and math.abs(y - ybot) <= tol and "b") or nil
    end
    if ex or ey then return { kind = "edge", x = ex, y = ey, line = ey and not on_handle or nil, u2 = u2, g = g } end
end

-- ---------- what the take remembers (handles, segment shapes, the raw stroke) ----------
-- Kept in the take's own P_EXT data (saved with the project, not MIDI). An entry is valid only while the note's bends are still exactly what the
-- script wrote: it stores a hash of them, and a native edit makes the hash differ, so the entry is then ignored. Key = note start:pitch.
local PEXT = "P_EXT:MPEcreator_memory"
local OLD_PEXT = "P_EXT:ReaMPE_memory"          -- the name before 9 Dec 2026
local PERS = {}
local function hashstr(str)
    local h = 2166136261
    for i = 1, #str do h = ((h ~ str:byte(i)) * 16777619) & 0xFFFFFFFF end
    return string.format("%08x%d", h, #str)
end
local function enc_ctl(ctl)
    local t = {}
    for i, h in ipairs(ctl) do t[i] = string.format("%.6g,%.6g,%s", h.f, h.value, h.shape and string.format("%.6g", h.shape) or "") end
    return table.concat(t, "/")
end
local function dec_ctl(str)
    local ctl = {}
    for f, v, sh in str:gmatch("([^,/]+),([^,/]+),([^/]*)") do ctl[#ctl + 1] = { f = tonumber(f), value = tonumber(v), shape = tonumber(sh) } end
    return #ctl >= 2 and ctl or nil
end
local function enc_base(base)
    local t = {}
    for i, e in ipairs(base) do t[i] = string.format("%.0f:%d", e.ppq, e.value) end
    return table.concat(t, "/")
end
local function dec_base(str)
    local base = {}
    for p_, v in str:gmatch("(%d+):(%d+)") do base[#base + 1] = { ppq = tonumber(p_), value = tonumber(v) } end
    return base
end
-- the raw Freehand stroke (the clay): range, then points ppq,value,alt (value in 14-bit bend units before any smoothing)
local function enc_raw(raw)
    local t, g = {}, {}
    for i, p in ipairs(raw.pts) do t[i] = string.format("%.0f,%.0f,%d", p.ppq, p.value, p.alt and 1 or 0) end
    for i, sg in ipairs(raw.segs or {}) do g[i] = string.format("%.0f,%.0f,%d", sg.lo, sg.hi, sg.amt) end
    return raw.range .. ";" .. (raw.base or 0) .. ";" .. table.concat(g, "/") .. ";" .. table.concat(t, "/")
end
local function dec_raw(str)
    local range, base, segstr, body = str:match("^(%d+);(%d+);([^;]*);(.*)$")
    if not range then
        range, body = str:match("^(%d+);(.*)$")        -- the first form (7 Dec build): no smoothing record
        base, segstr = "0", ""
    end
    if not range then return nil end
    local pts, segs = {}, {}
    for p_, v, a in body:gmatch("(%-?%d+),(%d+),(%d)") do pts[#pts + 1] = { ppq = tonumber(p_), value = tonumber(v), alt = a == "1" } end
    for lo, hi, amt in segstr:gmatch("(%-?%d+),(%-?%d+),(%d+)") do segs[#segs + 1] = { lo = tonumber(lo), hi = tonumber(hi), amt = tonumber(amt) } end
    if #pts < 1 then return nil end
    return { range = tonumber(range), base = tonumber(base), segs = segs, pts = pts }
end
local function pers_load(take)
    local d = PERS[take]
    if d then return d end
    d = { ctl = {}, vib = {}, raw = {}, link = {} }
    local _, str = reaper.GetSetMediaItemTakeInfo_String(take, PEXT, "", false)
    if str == "" then _, str = reaper.GetSetMediaItemTakeInfo_String(take, OLD_PEXT, "", false) end
    for rec in (str or ""):gmatch("[^%^]+") do
        local kind, key, hash, payload = rec:match("^(%a+)~([^~]*)~([^~]*)~(.*)$")
        if kind == "ctl" then
            local ctl = dec_ctl(payload)
            if ctl then d.ctl[key] = { hash = hash, ctl = ctl } end
        elseif kind == "vib" then d.vib[key] = { hash = hash, base = dec_base(payload) }
        elseif kind == "lnk" then
            local ls, lp = payload:match("^(%-?%d+):(%d+)$")
            if ls then d.link[key] = { s = tonumber(ls), p = tonumber(lp) } end          -- a connection to a note: its start and pitch
        elseif kind == "raw" then
            local raw = dec_raw(payload)
            if raw then d.raw[key] = { hash = hash, raw = raw } end
        end
    end
    PERS[take] = d
    return d
end
local function pers_save(take)
    local d = PERS[take]
    local alive
    if cache.take == take then alive = {} for _, n in ipairs(cache.notes) do alive[n.s .. ":" .. n.pitch] = true end end
    local recs = {}
    for key, e in pairs(d.ctl) do if not alive or alive[key] then recs[#recs + 1] = "ctl~" .. key .. "~" .. e.hash .. "~" .. enc_ctl(e.ctl) end end
    for key, e in pairs(d.vib) do if not alive or alive[key] then recs[#recs + 1] = "vib~" .. key .. "~" .. e.hash .. "~" .. enc_base(e.base) end end
    for key, e in pairs(d.link) do if not alive or alive[key] then recs[#recs + 1] = "lnk~" .. key .. "~0~" .. e.s .. ":" .. e.p end end
    for key, e in pairs(d.raw) do if not alive or alive[key] then recs[#recs + 1] = "raw~" .. key .. "~" .. e.hash .. "~" .. enc_raw(e.raw) end end
    table.sort(recs)
    reaper.GetSetMediaItemTakeInfo_String(take, PEXT, table.concat(recs, "^"), true)
end
local function pers_set(take, kind, key, value)
    pers_load(take)[kind][key] = value
    pers_save(take)
end
local function note_key(take, note) return note.s .. ":" .. note.pitch end
-- the raw Freehand stroke of a note (the clay): valid while the note's bends are still exactly what was written from it
local function raw_for(take, note)
    local mem = pers_load(take).raw[note_key(take, note)]
    if not mem or mem.raw.range ~= S.range then return nil end
    if mem.hash ~= hashstr(C.serialize(note_bends(take, note, note.ch))) then return nil end
    return mem.raw
end
local function raw_store(take, note, ch, pts, mapper, rowh)
    local raw = { range = S.range, base = S.smooth_amt, segs = {}, pts = {} }
    C.RANGE = S.range
    local cy = mapper.y(note.pitch)
    for _, p in ipairs(pts) do raw.pts[#raw.pts + 1] = { ppq = math.floor(mapper.ppq(p.x) + 0.5), value = C.value_from_y(p.y, cy, rowh), alt = p.alt and true or false } end
    local moved = { s = note.s, e = note.e, pitch = note.pitch, ch = ch }
    pers_set(take, "raw", note_key(take, note), { hash = hashstr(C.serialize(note_bends(take, moved, ch))), raw = raw })
end
-- the stored stroke -> events again: the Smoothing it was drawn with (base), then the stretches that were smoothed again later (segs)
local function raw_events(raw, n)
    C.RANGE = S.range
    local pts, any_alt = {}, false
    for _, p in ipairs(raw.pts) do
        pts[#pts + 1] = { x = p.ppq, y = -(p.value - 8192) * C.RANGE / 8192, alt = p.alt }
        if p.alt then any_alt = true end
    end
    local amount = raw.base or 0
    if any_alt and amount <= 0 then amount = 50 end
    local bends = C.stroke_to_bends(pts, n.s, n.e, 0, 1, amount / 100, any_alt, true)
    local span = n.e - n.s
    for _, sg in ipairs(raw.segs or {}) do
        local b1 = C.stroke_to_bends(pts, n.s, n.e, 0, 1, sg.amt / 100, false, true)
        bends = C.bends_blend(bends, b1, (sg.lo - n.s) / span, (sg.hi - n.s) / span, 0.02)
    end
    return C.bends_to_events(bends, n.s, n.e, S.min_ticks, nil, true)
end
-- Redo from the raw stroke: the selected note's curve is made again from the stored stroke with the current Smoothing slider
local function redo_raw(take)
    local n = sel_note(take)
    if not n then S.status = "redo: select exactly one note"; return end
    local raw = raw_for(take, n)
    if not raw then          -- no raw stroke kept: smooth what is there, inside the white box
        local b = get_box(take)
        if not b or b.flat or S.smooth_btn <= 0 then
            S.status = (b and b.flat) and "smooth: the box has no curve in it" or (S.smooth_btn <= 0 and "smooth: set the Smooth button slider above 0" or "smooth: no box")
            return
        end
        local bends = {}
        for _, p in ipairs(b.pts) do bends[#bends + 1] = { f = (p.ppq - b.lo) / (b.hi - b.lo), value = p.value } end
        local sm = C.smooth_bends(bends, S.smooth_btn / 100)
        local evs = {}
        for _, p in ipairs(sm) do
            local ppq = math.floor(b.lo + p.f * (b.hi - b.lo) + 0.5)
            if #evs > 0 and evs[#evs].ppq >= ppq then evs[#evs].value = p.value else evs[#evs + 1] = { ppq = ppq, value = p.value } end
        end
        local out = limited(take, n, evs, { b.lo, b.hi }, true)
        local ch = out and write_curve(take, n, out, "smooth box", false)
        written = nil
        S.status = ch and string.format("smoothed the curve inside the box (%d%%); no raw stroke was kept, so this is from the curve as it is", S.smooth_btn) or (S.lim_note or "nothing to change here")
        return
    end
    local box = S.show_box and boxes[bkey(take, n)] or nil
    if box and box.lo then            -- inside the white box only: that stretch gets the slider's smoothing, the rest stays as it was
        local segs = {}
        for _, sg in ipairs(raw.segs) do
            if sg.hi < box.lo or sg.lo > box.hi then segs[#segs + 1] = sg end          -- an older stretch that the new one does not touch
        end
        segs[#segs + 1] = { lo = box.lo, hi = box.hi, amt = S.smooth_btn }
        raw.segs = segs
    else                              -- no box: the whole curve
        raw.base, raw.segs = S.smooth_btn, {}
    end
    local events = raw_events(raw, n)
    local ch = write_curve(take, n, events, "redo from the raw stroke", true)
    if not ch then S.status = S.refused_msg(); return end
    written = nil
    local moved = { s = n.s, e = n.e, pitch = n.pitch, ch = ch }
    pers_set(take, "raw", note_key(take, n), { hash = hashstr(C.serialize(note_bends(take, moved, ch))), raw = raw })
    S.raw_key = nil
    S.status = string.format("redone from the raw stroke: %d bends, smoothing %d%%%s", #events, S.smooth_btn, box and box.lo and " inside the box" or " everywhere")
end

-- ---------- a Freehand stroke that waits for Apply ----------
-- The points of a stroke in time order; going back over earlier time repaints that stretch.
local function stroke_clean(pts)
    local out, prev = {}, nil
    for _, p in ipairs(pts) do
        if prev then
            local lo, hi = math.min(prev, p.ppq), math.max(prev, p.ppq)
            local k = 1
            while k <= #out do
                if out[k].ppq > lo and out[k].ppq < hi then table.remove(out, k) else k = k + 1 end
            end
        end
        prev = p.ppq
        local placed = false
        for k = 1, #out do
            if out[k].ppq == p.ppq then out[k] = p; placed = true; break end
            if out[k].ppq > p.ppq then table.insert(out, k, p); placed = true; break end
        end
        if not placed then out[#out + 1] = p end
    end
    return out
end
-- a new stroke replaces the stretch it covers; what was drawn earlier outside it stays
local function stroke_merge(old, new)
    if #new == 0 then return old end
    local lo, hi = new[1].ppq, new[#new].ppq
    local out = {}
    for _, p in ipairs(old) do if p.ppq < lo or p.ppq > hi then out[#out + 1] = p end end
    for _, p in ipairs(new) do out[#out + 1] = p end
    table.sort(out, function(a, b) return a.ppq < b.ppq end)
    return out
end
-- what the waiting stroke would write: the note, the events, whether it is a whole-note line (lead), the raw record
local function pstroke_result(take)
    local n = find_note(take, pstroke.note)
    if not n or #pstroke.pts < 2 then return nil end
    local raw = { range = S.range, base = pstroke.exact and 0 or S.smooth_amt, segs = {}, pts = pstroke.pts }
    local events = raw_events(raw, n)
    local first, last = pstroke.pts[1].ppq, pstroke.pts[#pstroke.pts].ppq
    local cb = boxes[bkey(take, n)]
    local out, lead
    if cb and cb.lo then          -- a canvas: only inside it
        out = limited(take, n, events, { math.max(first, cb.lo), math.min(last, cb.hi) }, true, nil, true, cb.hi)
        lead = false
    else
        out = limited(take, n, events, { first, last }, is_correction(take, n, first, last), nil, true)          -- a correction: only the stretch drawn over is replaced, the rest of the curve stays
        lead = out == events
    end
    return n, out, lead, raw, cb and cb.lo and true or false
end
-- The waiting stroke is written to the pitch bends at once, so it can be judged in the CC lane and by ear, but it stays green on screen until
-- Apply. Every new stroke first puts the take back as it was (snapshot) and writes the merged line again; Cancel puts the take back.
take_snapshot = function(take)
    local ok, buf = reaper.MIDI_GetAllEvts(take, "")
    local _, mem = reaper.GetSetMediaItemTakeInfo_String(take, PEXT, "", false)
    local _, rst = reaper.GetSetMediaItemTakeInfo_String(take, EXT, "", false)
    refresh_cache(take)
    local c = { take = cache.take, hash = cache.hash, notes = cache.notes, ev = cache.ev, chan_used = cache.chan_used, mpe_like = cache.mpe_like }
    return ok and { evs = buf, mem = mem, rst = rst, cache = c } or nil
end
restore_snapshot = function(take, snap)
    reaper.MIDI_SetAllEvts(take, snap.evs)
    reaper.GetSetMediaItemTakeInfo_String(take, PEXT, snap.mem, true)
    reaper.GetSetMediaItemTakeInfo_String(take, EXT, snap.rst, true)
    PERS[take] = nil          -- the stored data (raw strokes, handles, connections) is read again from what was restored
    reaper.MIDI_Sort(take)
    -- the cache of that moment is still right (the tables are only ever replaced, never changed): no slow rebuild
    local _, h = reaper.MIDI_GetHash(take, false, "")
    for k, v in pairs(snap.cache) do cache[k] = v end
    cache.hash = h
end
local function pstroke_trial(take)
    local t0 = reaper.time_precise()
    if pstroke.snap and pstroke.written then restore_snapshot(take, pstroke.snap) end
    pstroke.written = false
    pstroke.amt = S.smooth_amt
    local n, out, lead, raw = pstroke_result(take)
    if not n or not out then S.status = S.lim_note or "nothing to write"; return false end
    local ch = write_curve(take, n, out, "pitch curve (stroke waiting)", lead)
    if not ch then S.status = S.refused_msg(); return false end
    S.chan_note = string.format("note channel %d -> %d%s", n.ch + 1, ch + 1, (cache.mpe_like and ch == n.ch and ch ~= 0) and ", the take looks like MPE: notes keep their channel" or "")
    local moved = { s = n.s, e = n.e, pitch = n.pitch, ch = ch }
    if lead then
        pers_set(take, "raw", note_key(take, n), { hash = hashstr(C.serialize(note_bends(take, moved, ch))), raw = raw })
    else
        pers_set(take, "raw", note_key(take, n), nil)
    end
    pstroke.written = true
    written = nil
    S.raw_key = nil
    local _, h = reaper.MIDI_GetHash(take, false, "")
    pstroke.hash = h
    S.t_trial = (reaper.time_precise() - t0) * 1000
    return true
end
-- Apply fixes the box: the canvas you sized (a box of your own) or else the default box that fits the written curve becomes solid (`locked`)
-- Apply of a box that was moved (Ctrl on an edge) erases every bend of the note's curve that lies outside the box (his rule): the note starts neutral, what is
-- inside the box stays. Returns true when something was erased.
local function erase_outside(take, n, nb)
    refresh_cache(take)
    local ev = cache.ev[n.ch] or {}
    local d = box_for(take, n, true)          -- the curve as written
    local lo, hi = math.floor(nb.lo), math.floor(math.min(nb.hi, chan_limit(n)))
    local outside = false
    for _, e in ipairs(ev) do
        if e.ppq >= d.lo and e.ppq <= d.hi and (e.ppq < lo or e.ppq > hi) and math.abs(e.value - 8192) > 8 then outside = true break end
    end
    if not outside then return false end
    local evs = {}
    if n.s > 0 and lo > n.s - 1 then evs[1] = { ppq = math.max(lead_floor(n), n.s - 1), value = 8192 } end          -- the note starts neutral
    local v_lo = math.floor(C.value_at(ev, lo) + 0.5)
    if evs[1] and math.abs(v_lo - 8192) > 8 and lo - 1 > evs[1].ppq then evs[#evs + 1] = { ppq = lo - 1, value = 8192 } end          -- neutral right up to the box, then the jump (no slanted line over the empty stretch)
    evs[#evs + 1] = { ppq = lo, value = v_lo }
    for _, e in ipairs(ev) do if e.ppq > lo and e.ppq < hi then evs[#evs + 1] = { ppq = e.ppq, value = e.value } end end
    evs[#evs + 1] = { ppq = hi, value = math.floor(C.value_at(ev, hi) + 0.5) }
    return write_curve(take, n, evs, "erase outside the box", false) ~= nil
end
local function fix_box(take, note)
    local key = bkey(take, note)
    local c = boxes[key]
    if c and c.locked then return end
    refresh_cache(take)
    local b = (c and c.lo) and box_for(take, note) or box_for(take, note, true)
    boxes[key] = { lo = b.lo, hi = b.hi, At = b.At, Ab = b.Ab, locked = true }
    box_memo = { key = nil, box = nil }
end
S.isel_apply = function(take)          -- Apply with a selection inside the white box: the selection ends too, the white box is fixed (it fits the curve)
    if not isel then return end
    local key = isel.key
    end_isel()
    local c = boxes[key]
    if c then c.locked = nil end
    refresh_cache(take)
    for _, n in ipairs(cache.notes) do
        if bkey(take, n) == key then fix_box(take, find_note(take, n) or n) break end
    end
end
local function apply_stroke(take)
    local n = find_note(take, pstroke.note)
    if not (n and pstroke.written) and not pstroke_trial(take) then pstroke = nil; return end
    n = find_note(take, pstroke.note)
    fix_box(take, n)          -- Apply: a fixed box (solid) and a fixed curve (yellow); a canvas that was already fixed stays as it is
    if pstroke.link then pers_set(take, "link", n.s .. ":" .. n.pitch, pstroke.link) end          -- a connection to a note stays until it is detached
    written = nil
    pstroke = nil
    S.status = "applied: the line is final, the box fits it"
end
-- ---------- the red end point (Freehand and Points) ----------
-- It lives on the right edge of the box, at the value the curve has there. Dragged up or down near the pitch of another note it snaps to it (a pitch line;
-- the lines show only while it is dragged). The time is where the box edge is: with the edge at the start of the next note the glide arrives as that note
-- starts (two attacks); with the edge inside the note the curve touches the pitch and the last value holds (one attack, a flat line that imitates a note).
local function pitch_lines(take, mapper, n)
    refresh_cache(take)
    local rh = mapper.view.rowHeight
    local base = mapper.y(n.pitch)
    local out, seen = {}, {}
    for _, B in ipairs(cache.notes) do
        if not (B.s == n.s and B.pitch == n.pitch) then
            local vB = C.value_at(cache.ev[B.ch] or {}, B.s)
            local absB = B.pitch + (vB - 8192) / 8192 * S.range
            local key = string.format("%.2f", absB)
            if not seen[key] then
                seen[key] = true
                local val = 8192 + (absB - n.pitch) / S.range * 8192
                if val >= 0 and val <= 16383 then out[#out + 1] = { v = val, y = C.y_from_value(val, base, rh) } end
            end
        end
    end
    return out
end
-- the value for a mouse height, snapped onto a pitch line within the snap distance; returns value, the line it snapped to (or nil)
local function snap_pitch(take, mapper, n, ry)
    C.RANGE = S.range
    local base, rh = mapper.y(n.pitch), mapper.view.rowHeight
    local want = math.max(0, math.min(16383, C.value_from_y(ry, base, rh)))
    local best, bd = nil, math.max(8, S.snap_r or 8)
    for _, l in ipairs(pitch_lines(take, mapper, n)) do
        local d = math.abs(ry - l.y)
        if d <= bd then best, bd = l, d end
    end
    if best then return best.v, best end
    -- no note pitch near: a whole semitone (a row of the roll) within 2 px pulls the dot onto it, and only then is the guide line shown
    local semis = (want - 8192) / 8192 * S.range
    local r = math.floor(semis + 0.5)
    local vr = 8192 + r / S.range * 8192
    if vr >= 0 and vr <= 16383 then
        local yr = C.y_from_value(vr, base, rh)
        if math.abs(ry - yr) <= 2 then return vr, { v = vr, y = yr } end
    end
    return want, nil
end
-- the end point of a box: the value of the curve at the right edge. The red end point always belongs to the white box (the canvas), never to a
-- selection inside it (14 Dec 2026): with a selection, the box it was made in.
S.endpt_box = function(b)
    if b and b.inner and isel and isel.outer and isel.outer.lo then return { note = b.note, lo = isel.outer.lo, hi = isel.outer.hi } end
    return b
end
local function endpt_xy(take, mapper, b)
    b = S.endpt_box(b)
    refresh_cache(take)
    C.RANGE = S.range
    local v = C.value_at(cache.ev[b.note.ch] or {}, b.hi)
    return mapper.x(b.hi), C.y_from_value(v, mapper.y(b.note.pitch), mapper.view.rowHeight), v
end
-- released: the curve inside the box is kept up to its last bend; from there a line runs to the end point on the right edge (a waiting, green curve)
local function endpt_release(take, st, sk)
    local b = sk.box
    local n = find_note(take, b.note)
    if not n then S.status = "end point: the note is gone (the selection changed?), nothing written"; return end
    S.sess_begin(take)
    S.sess_flush(take)          -- what waits becomes a step of the edit; this one is the next
    local cur = sel_note(take)
    if not (cur and cur.s == n.s and cur.pitch == n.pitch) then S.status = "end point: another note got selected while dragging, nothing written"; return end
    refresh_cache(take)
    local key = bkey(take, n)
    -- the curve as it is written in the take (a waiting stroke is already written there, smoothed as it was): the same starting point
    -- for a yellow and a green curve, so the end point behaves the same on both
    local base = {}
    base[1] = { ppq = b.lo, value = C.value_at(cache.ev[n.ch] or {}, b.lo), alt = false }
    local base_hi = sk.base_hi or b.hi          -- (a connection reaches past the old end: only the curve up to the old end is the base)
    for _, e in ipairs(cache.ev[n.ch] or {}) do
        if e.ppq > b.lo and e.ppq < base_hi then base[#base + 1] = { ppq = e.ppq, value = e.value, alt = false } end
    end
    local pts = {}
    for _, p in ipairs(base) do if p.ppq < b.hi and p.ppq < base_hi then pts[#pts + 1] = { ppq = p.ppq, value = p.value, alt = p.alt } end end
    local lastp = pts[#pts]
    local hi = math.floor(b.hi)
    if lastp and hi - lastp.ppq < 4 and #pts > 1 then pts[#pts] = nil end          -- the curve touches the edge: its last point is the end point
    pts[#pts + 1] = { ppq = hi, value = math.max(0, math.min(16383, math.floor(sk.v + 0.5))), alt = false }
    pts = stroke_clean(pts)
    if #pts < 2 then S.status = "end point: too few points left, nothing written"; return end
    if pstroke and pstroke.key == key then pstroke.pts = pts; pstroke.exact = true          -- Cancel still goes back to before the first stroke
    else pstroke = { take = take, key = key, hash = cache.hash, note = n, pts = pts, snap = S.sess_snap(take), exact = true, label = "end point" } end
    if pstroke_trial(take) then
        S.status = sk.snap_hit and "end point on the pitch of a note: Apply to finish, Cancel to take it back" or "end point moved: Apply to finish, Cancel to take it back"
    else pstroke = nil end
end

-- Step 8: the connection. The red end point of the box (hover = bigger), Shift+Win+Alt on it, then Shift+Win+Alt on the destination note: the box
-- edge goes to the start of that note and the curve ends on its pitch there (its pitch plus its own bend at the start). Waits for Apply like an end point.
local function connect_notes(take, st, cb, dest)
    local n = find_note(take, cb.note)
    if not n then S.status = "connect: the note is gone"; return end
    S.sess_begin(take)
    S.sess_flush(take)          -- what waits becomes a step of the edit; this one is the next
    refresh_cache(take)
    local tx = math.floor(math.min(dest.s, chan_limit(n)))
    if tx <= cb.lo + 8 then S.status = "connect: that note starts before the start of the box"; return end
    local vB = C.value_at(cache.ev[dest.ch] or {}, dest.s)
    local absB = dest.pitch + (vB - 8192) / 8192 * S.range
    local val = 8192 + (absB - n.pitch) / S.range * 8192
    if val < 0 or val > 16383 then S.status = "connect: that pitch is outside the bend range"; return end
    local key = bkey(take, n)
    local c = boxes[key]
    boxes[key] = { lo = cb.lo, hi = tx, At = c and c.At, Ab = c and c.Ab, locked = c and c.locked or nil }
    box_memo = { key = nil, box = nil }
    endpt_release(take, st, { box = { lo = cb.lo, hi = tx, note = cb.note }, v = val, snap_hit = true, base_hi = cb.hi })
    if pstroke then pstroke.link = { s = dest.s, p = dest.pitch }; pstroke.label = "connect" end          -- stored with the take when Apply is pressed
    if pstroke then sel_fix = { take = take, s = n.s, pitch = n.pitch, t_end = reaper.time_precise() + 1.0 } end
    if pstroke then S.status = string.format("connected to the note at tick %d (pitch %d): Apply to finish, Cancel to take it back", tx, dest.pitch)
    else boxes[key] = c end
end

-- A connection stays: when the box of the source note was moved or stretched (and applied), the end of the curve goes back onto the destination.
relink_hook = function(take, note)
    local lk = pers_load(take).link[note.s .. ":" .. note.pitch]
    if not lk then return end
    local n = find_note(take, note)
    local dest = find_note(take, { s = lk.s, pitch = lk.p })
    if not (n and dest) then S.status = "the connection's destination note is gone (detach it with Shift+Win+Alt on the note)"; return end
    local cb = box_for(take, n)
    if cb.hi == math.floor(math.min(dest.s, chan_limit(n))) then return end          -- the end is still there
    connect_notes(take, nil, cb, dest)
    if pstroke then apply_stroke(take); S.status = "connected: the end of the curve stays on the destination note" end
end

-- A dragged box edge senses the starts and ends of the notes: within the snap distance it jumps onto one, so a line can be drawn right up to the start of the
-- note you want to connect to. Returns the ppq (snapped or as it was) and sets edge_snap_x.
local function snap_edge_ppq(take, mapper, rxx, ppq)
    edge_snap_x = nil
    if not S.snap or S.snap_r <= 0 then return ppq end
    refresh_cache(take)
    local best, bd = nil, S.snap_r
    for _, n in ipairs(cache.notes) do
        for _, c in ipairs({ n.s, n.e }) do
            local d = math.abs(mapper.x(c) - rxx)
            if d <= bd then best, bd = c, d end
        end
    end
    if best then edge_snap_x = mapper.x(best); return math.floor(best) end
    return ppq
end
-- a curve from ReaCat fills the white box (start to start, end to end, every point kept); its middle line (v = 0.5) is the pitch line of the note,
-- and its largest swing reaches the top or bottom of the box. It waits like a stroke: green, already in the bends, Apply or Cancel.
local cancel_stroke
local function do_import(take, b, taken)
    local e = taken.entry
    if ReaCatRx and taken.id then e = ReaCatRx.Cat.get(taken.id) or e end
    if not e or e.kind ~= "curve" or not e.points or #e.points < 2 then S.status = "that entry has no curve"; return end
    S.sess_begin(take)
    S.sess_flush(take)          -- what waits becomes a step of the edit; the import is the next one
    local samples = C.curve_samples(e.points, 12)
    local m = 0
    for _, p in ipairs(samples) do m = math.max(m, math.abs(p.v - 0.5)) end
    local pts = {}
    for _, p in ipairs(samples) do
        local d = m > 1e-9 and (p.v - 0.5) / m or 0
        local off = d >= 0 and d * b.At or d * b.Ab
        pts[#pts + 1] = { ppq = math.floor(b.lo + p.t * (b.hi - b.lo) + 0.5), value = math.max(0, math.min(16383, math.floor(8192 + off + 0.5))), alt = false }
    end
    pts = stroke_clean(pts)
    refresh_cache(take)
    pstroke = { take = take, key = bkey(take, b.note), hash = cache.hash, note = b.note, pts = pts, snap = S.sess_snap(take), exact = true, label = "import " .. tostring(e.name or "curve") }
    if pstroke_trial(take) then
        S.status = string.format("imported \"%s\" (%d points) into the box: Apply to finish, Cancel to take it back", e.name or "curve", #pts)
    else pstroke = nil end
end
-- ---------- Glide: the first note glides to the pitch where the next note starts ----------
-- The line runs over the first note (start spot anchored at the note start, end spot at the note end, moving up and down; it clicks onto the pitch where
-- the next note starts). It is written on the first note's own channel, relative to that note's pitch; the last value then holds (the usual tail).
-- A note starts neutral. If the channel still holds a pitch from an earlier note (no bend of its own at the note start), that pitch has leaked in.
local function leaked_start(ev, s)
    if math.abs(C.value_at(ev, s) - 8192) <= 8 then return false end
    for _, e in ipairs(ev) do
        if e.ppq >= s - 1 and e.ppq <= s then return false end
        if e.ppq > s then break end
    end
    return true
end
local function glide_item(take, A, B, to_target)
    C.RANGE = S.range
    local ev = cache.ev[A.ch] or {}
    -- the glide runs over the note: the start spot sits at the note start (anchored), the end spot at the note end (up/down only)
    -- his rule (16 Dec 2026): a connection always arrives at the START of the later note, whether the notes overlap or have a gap between
    -- them (an arrival anywhere else is Freehand's job). Replaces: the length of the note itself (15 Dec) and, for AutoConnect, max(note end, target start).
    local gx = B.s
    local vB = C.value_at(cache.ev[B.ch] or {}, B.s)
    local absB = B.pitch + (vB - 8192) / 8192 * S.range
    local tv = math.max(0, math.min(16383, math.floor(8192 + (absB - A.pitch) / S.range * 8192 + 0.5)))
    do          -- a curve already written on the note is shown to where it really arrives (a connection read back after Apply, which may be
                -- paired with another B than the one it was connected to, or one written by an older version); Connect! itself flattens first
        local arr = curve_arrival(take, ev, A.s, A.e, chan_limit(A))
        if arr and arr > A.s + 4 then gx = arr end
    end
    local sv = leaked_start(ev, A.s) and 8192 or C.value_at(ev, A.s)          -- a note starts neutral
    local gv = C.value_at(ev, math.max(A.s, gx - 1))
    -- a glide that is already written keeps its shape: the arrow goes where the curve is furthest from the straight line (the top of its bulge),
    -- the bend is that distance. A straight glide has its arrow at 2/3 of the way.
    local bd, ua = 0, 2 / 3
    if gx - A.s > 4 then
        for k = 2, 38 do
            local u = k / 40
            local d = C.value_at(ev, A.s + (gx - 1 - A.s) * u) - (sv + (gv - sv) * u)
            if math.abs(d) > math.abs(bd) then bd, ua = d, u end
        end
        if math.abs(bd) < 40 then bd, ua = 0, 2 / 3 end
    end
    return { note = A, B = B, sx = A.s, sv = math.floor(sv + 0.5), gx = gx, gv = math.floor(gv + 0.5), tx = B.s, tv = tv, bd = math.floor(bd + 0.5), ua = ua }
end
-- the selected notes in glide order (Glide works on several: every note is a note to glide to and a note to glide from).
-- S.glide_order "pitch": by start time, notes that start together (within min_ticks) by pitch, low to high.
-- S.glide_order "sequence": in the order they were selected (REAPER does not tell that, so the script remembers it from frame to frame).
local sel_seq = {}
local function glide_notes(take)
    local out, i = {}, -1
    while true do
        i = reaper.MIDI_EnumSelNotes(take, i)
        if not i or i < 0 then break end
        local n = note_info(take, i)
        if n then n.key = n.s .. ":" .. n.pitch; out[#out + 1] = n end
    end
    table.sort(out, function(a, b) if a.s ~= b.s then return a.s < b.s end return a.pitch < b.pitch end)
    -- keep the selection order: still selected notes keep their place, new ones go to the end (a box selection: in time order)
    local by, seq = {}, {}
    for _, n in ipairs(out) do by[n.key] = n end
    for _, k in ipairs(sel_seq) do if by[k] then seq[#seq + 1] = k; by[k] = nil end end
    for _, n in ipairs(out) do if by[n.key] then seq[#seq + 1] = n.key end end
    sel_seq = seq
    if S.glide_order == "sequence" then
        local pos = {}
        for r, k in ipairs(seq) do pos[k] = r end
        table.sort(out, function(a, b) return pos[a.key] < pos[b.key] end)
        return out
    end
    local res, g = {}, {}
    local function flush()
        table.sort(g, function(a, b) return a.pitch < b.pitch end)
        for _, n in ipairs(g) do res[#res + 1] = n end
        g = {}
    end
    for _, n in ipairs(out) do
        if #g > 0 and n.s - g[#g].s > S.min_ticks then flush() end
        g[#g + 1] = n
    end
    flush()
    return res
end
faint_skip = function(take)
    local set = {}
    for _, n in ipairs(glide_notes(take)) do set[n.key] = true end
    return set
end
local function glide_sig(notes)
    local t = {}
    for i, n in ipairs(notes) do t[i] = n.s .. ":" .. n.pitch end
    return table.concat(t, ",")
end
-- one glide per selected note except the last: it glides to the next selected note. One note selected: it glides to the next note in time.
local function glide_items(take, notes)
    refresh_cache(take)
    if #notes == 0 then return nil, "Glide: select a note (Shift+Win click)" end
    local items = {}
    if #notes == 1 then
        local A, B = notes[1], nil
        local lk = pers_load(take).link[A.s .. ":" .. A.pitch]          -- a connection it already has (Freehand or Connect notes): that note
        if lk then for _, n in ipairs(cache.notes) do if n.s == lk.s and n.pitch == lk.p and n.s > A.s then B = n end end end
        if not B then
            for _, n in ipairs(cache.notes) do
                if n.s > A.s and (not B or n.s < B.s) then B = n end
            end
        end
        if not B then return nil, "Glide: there is no next note to glide to" end
        items[1] = glide_item(take, A, B)
    else
        -- every note glides to the next note in the order that starts later (more than min_ticks): never to a note of its own chord or an earlier one
        for i = 1, #notes - 1 do
            local A = notes[i]
            for j = i + 1, #notes do
                if notes[j].s - A.s > S.min_ticks then items[#items + 1] = glide_item(take, A, notes[j]); break end
            end
        end
        if #items == 0 then return nil, "Glide: no selected note starts later than another" end
    end
    return items
end
-- ---------- Clear curve: the button on the roll (Freehand, Points and Glide) ----------
-- Glide: every selected note is made flat (bends and release tail removed). Freehand and Points: the note with the white box; with a box of your own
-- only inside it, with a time selection (and "Only inside the time selection" ticked) only inside that, else the whole note.
local function clear_curve(take, cb)
    if S.tool == 6 then
        local ns = glide_notes(take)
        if #ns == 0 then S.status = "Clear curve: select a note (Shift+Win click)"; return end
        local removed = 0
        for _, n in ipairs(ns) do removed = removed + reset_note(take, n) end
        local lk = pers_load(take).link
        for _, n in ipairs(ns) do lk[n.s .. ":" .. n.pitch] = nil end          -- a flat note is connected to nothing
        pers_save(take)
        glide = nil; written = nil
        S.status = string.format("Clear curve: %d notes flat, %d bends removed", #ns, removed)
        return
    end
    if not cb then S.status = "Clear curve: select exactly one note"; return end
    local n = find_note(take, cb.note)
    if not n then return end
    local function unlink()          -- Freehand too: a cleared curve no longer arrives anywhere, its connection is forgotten (his decision 14 Dec 2026)
        local lk = pers_load(take).link
        if lk[n.s .. ":" .. n.pitch] then lk[n.s .. ":" .. n.pitch] = nil; pers_save(take) end
    end
    if not S.limit then          -- the white box, or the selection in it: flat over exactly that width (his rule 16 Dec 2026)
        local removed = S.flat_range(take, n, cb.lo, cb.hi)
        written = nil
        if removed then unlink() end
        S.status = removed and string.format("Clear curve: flat inside the %s (%d bends removed)", cb.inner and "selection" or "white box", removed) or "Clear curve: nothing to clear here"
        return
    end
    local custom = partial_box(take, n)
    if not (custom and custom.lo) then
        local rlo = time_range(take, n)
        if rlo == false then S.status = "Clear curve: the time selection does not touch this note"; return end
        if rlo then
            local out = limited(take, n, { { ppq = n.s, value = 8192 }, { ppq = math.max(n.s, math.ceil(n.e) - 1), value = 8192 } }, nil, false)
            local ch = out and write_curve(take, n, out, "flat", false)
            written = nil
            if ch then unlink() end
            S.status = ch and "Clear curve: flat inside the time selection" or (S.lim_note or "nothing to change here")
            return
        end
    end
    flat_box(take, cb)
    unlink()
end
-- ---------- Copy and paste of the box (Freehand and Points) ----------
-- Copy takes the bends inside the white box of the one selected note (positions relative to the box start). Paste puts them, at their own size and
-- with the same bend values, at the start of every selected note (not scaled to the note: the box may be narrower or wider than the note; what lies
-- beyond the note end becomes its release tail) and gives each note a box of that size. Written at once, waiting for Apply (Cancel puts the take back).
local clip = nil          -- { w, ev = { { d, v, sq } } }
local paste = nil         -- the paste that waits: { take, snap, hash, keys }
-- ---------- the edit session ----------
-- Edit mode is a session on one take. The first editing action (or the Edit button) starts it with a snapshot of the take and its boxes. Every
-- action that is finished (a run of strokes, an import, a paste, Clear curve, a box edit) adds one entry to the history. Undo, Redo and a click on
-- an entry put the take and the boxes back to that entry. Apply ends the session and fixes the boxes (solid); Cancel goes back to the first entry.
do
local HIST_MAX = 50
local function boxes_copy(src)
    local c = {}
    for k, v in pairs(src) do local t = {}; for a, b in pairs(v) do t[a] = b end; c[k] = t end
    return c
end
local function boxes_sig(b)
    local keys = {}
    for k in pairs(b) do keys[#keys + 1] = k end
    table.sort(keys)
    local out = {}
    for _, k in ipairs(keys) do
        local v, f = b[k], {}
        for a in pairs(v) do f[#f + 1] = a end
        table.sort(f)
        for _, a in ipairs(f) do out[#out + 1] = k .. "." .. a .. "=" .. tostring(v[a]) end
    end
    return table.concat(out, ";")
end
-- the note(s) a history step belongs to, as the History page shows it: "C4 ch2", or "3 notes" (pitch 60 = C4, as REAPER names it by default)
-- Journal (18 Dec 2026, tjingboem: "both, item notes and project notes"): an Apply in Freehand / Points and an applied Connect! write one line into the
-- item's notes and the project notes (the SWS Notes window shows both). Journal.lua sits next to this file (a copy of ReaTjingboem/lib/Journal.lua);
-- without it nothing is written. In S: the main chunk is at Lua's 200-locals limit.
S.journal = (function()
    local ok, mod = pcall(dofile, dir .. "Journal.lua")
    if ok and type(mod) == "table" then return mod end
    S.journal_err = "Journal.lua could not be loaded from " .. dir .. " (" .. tostring(mod) .. ")"
    return nil
end)()
S.journal_write = function(take, action, settings)          -- a failure is kept in S.journal_err; the Apply status names it (journal_note)
    if not S.journal then return end
    if not take then S.journal_err = "no take"; return end
    local ok, err = pcall(function()
        local item = reaper.GetMediaItemTake_Item(take)
        if not item then error("the take has no item") end
        S.journal.write(item, "MPEcreator", action, settings)
    end)
    S.journal_err = (not ok) and tostring(err) or S.journal_err
end
S.journal_note = function()          -- appended to the status of an Apply: nothing when the journal works
    return S.journal_err and ("; journal not written: " .. S.journal_err) or ""
end
S.note_label = function(take, notes)
    local NN = { "C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B" }
    if not notes then
        notes = {}
        local i = reaper.MIDI_EnumSelNotes(take, -1)
        while i and i >= 0 and #notes < 3 do
            local n = note_info(take, i)
            if n then notes[#notes + 1] = n end
            i = reaper.MIDI_EnumSelNotes(take, i)
        end
        if #notes == 0 and S.sess and S.sess.take == take and #S.sess.touched > 0 then notes = { S.sess.touched[#S.sess.touched] } end
    end
    if #notes == 0 then return nil end
    if #notes > 1 then
        local k, i = 0, reaper.MIDI_EnumSelNotes(take, -1)
        while i and i >= 0 do k = k + 1; i = reaper.MIDI_EnumSelNotes(take, i) end
        return string.format("%d notes", math.max(k, #notes))
    end
    local n = notes[1]
    return string.format("%s%d ch%d", NN[n.pitch % 12 + 1], n.pitch // 12 - 1, n.ch + 1)
end
local function sess_entry(take, name, snap)
    snap = snap or take_snapshot(take)
    if not snap then return nil end
    local is
    if isel then is = { key = isel.key, outer = {} }; for a, b in pairs(isel.outer or {}) do is.outer[a] = b end end
    return { name = name, snap = snap, boxes = boxes_copy(boxes), isel = is, note = S.note_label(take) }
end
-- The history runs past Apply (his request, 17 Dec 2026): Apply and Cancel close the session into S.sess_past (same steps, an "applied" step
-- at the end); the next edit of that take continues it (`base` = the step it started from: Cancel goes back there). A change of the MIDI that
-- MPEcreator did not make (REAPER's Undo, an edit with REAPER's tools, Connect notes) drops it: going to an old step puts the whole take back,
-- which would wipe that change. The comparison ignores the selection (S.midi_sig).
S.midi_sig = function(take)
    local ok, buf = reaper.MIDI_GetAllEvts(take, "")
    if not ok or not buf then return nil end
    local out, pos, n = {}, 1, #buf
    while pos <= n - 8 do
        local off, flags, msg
        off, flags, msg, pos = string.unpack("<i4Bs4", buf, pos)
        out[#out + 1] = string.pack("<i4Bs4", off, flags & 0xFE, msg)          -- (bit 1 = selected)
    end
    return table.concat(out)
end
S.past_check = function(take)          -- drops the closed history when the take changed from outside
    local p = S.sess_past
    if not p then return end
    if p.take ~= take then S.sess_past = nil; return end
    local _, h = reaper.MIDI_GetHash(take, false, "")
    if h == p.hash then return end
    local sg = S.midi_sig(take)
    if sg and sg == p.sig then p.hash = h else S.sess_past = nil end          -- (no signature: not sure, so it goes)
end
S.sess_close = function(take, upto)          -- the session ends; its steps (up to `upto`) stay as the history of the take
    local s = S.sess
    S.sess = nil
    if not s then return end
    for i = #s.hist, (upto or s.pos) + 1, -1 do s.hist[i] = nil end
    local real = 0
    for _, e in ipairs(s.hist) do if e.name ~= "start" then real = real + 1 end end
    if real == 0 then S.sess_past = nil; return end
    local _, h = reaper.MIDI_GetHash(take, false, "")
    S.sess_past = { take = take, hist = s.hist, hash = h, sig = S.midi_sig(take) }
end
S.past_push = function(take, name)          -- a change made by MPEcreator outside an edit (a note moved to its own channel) is a step of the closed history
    local p = S.sess_past
    if not p or p.take ~= take then return end
    local e = sess_entry(take, name)
    if not e then return end
    p.hist[#p.hist + 1] = e
    if #p.hist > HIST_MAX then table.remove(p.hist, 1) end
    local _, h = reaper.MIDI_GetHash(take, false, "")
    p.hash, p.sig = h, S.midi_sig(take)
end
S.sess_begin = function(take)          -- returns the snapshot when the session was started just now
    if S.sess and S.sess.take == take then return nil end
    S.past_check(take)
    local p = S.sess_past
    if p and p.take == take then          -- the edit goes on from the history of this take
        S.sess_past = nil
        S.sess = { take = take, hist = p.hist, pos = #p.hist, base = #p.hist, touched = {} }
        local last = p.hist[#p.hist]
        last.boxes = boxes_copy(boxes)          -- (the boxes as they are now: the step's own were from when it was made)
        return last.snap
    end
    local e = sess_entry(take, "start")
    if not e then return nil end
    S.sess = { take = take, hist = { e }, pos = 1, touched = {} }
    return e.snap
end
S.sess_snap = function(take) return S.sess_begin(take) or take_snapshot(take) end
local function sess_touch(note) if S.sess and note then S.sess.touched[#S.sess.touched + 1] = { s = note.s, pitch = note.pitch, e = note.e, ch = note.ch, idx = note.idx } end end
S.sess_touch = sess_touch
S.sess_push = function(take, name)          -- the take as it is now becomes the newest entry (what lay ahead of the pointer is dropped)
    local s = S.sess
    if not s then return end
    for i = #s.hist, s.pos + 1, -1 do s.hist[i] = nil end
    local e = sess_entry(take, name)
    if not e then return end
    local last = s.hist[#s.hist]
    if last and last.snap.evs == e.snap.evs and last.snap.mem == e.snap.mem and boxes_sig(last.boxes) == boxes_sig(e.boxes) and ((last.isel and 1 or 0) == (e.isel and 1 or 0)) then return end          -- nothing changed: no entry
    s.hist[#s.hist + 1] = e
    if #s.hist > HIST_MAX then
        if (s.base or 1) > 1 then table.remove(s.hist, 1); s.base = s.base - 1          -- the oldest step goes; the step this edit started from stays (Cancel needs it)
        else table.remove(s.hist, 2) end
    end
    s.pos = #s.hist
end
S.sess_flush = function(take)          -- whatever waits (a stroke, a paste, a box edit) becomes an entry of the history
    if not S.sess then return end
    local name
    if pend then
        if S.pend_changed(pend) then
            sess_touch(pend.b.note)
            name = pend.label or "box edit"
            apply_pend(take, true)
        else drop_pend(take) end
    end
    if pstroke then
        if not pstroke.written and not pstroke_trial(take) then pstroke = nil
        else
            local n = find_note(take, pstroke.note)
            if n and pstroke.link then pers_set(take, "link", n.s .. ":" .. n.pitch, pstroke.link) end
            sess_touch(n or pstroke.note)
            name = pstroke.label or "stroke"
            pstroke = nil
        end
    end
    if paste then
        for _, nn in ipairs(paste.notes or {}) do sess_touch(nn) end
        paste = nil
        name = "paste"
    end
    written = nil
    if name then S.sess_push(take, name) end
end
local function sess_restore(take, e)
    pend, pstroke, paste, active, written = nil, nil, nil, nil, nil
    restore_snapshot(take, e.snap)
    boxes = boxes_copy(e.boxes)
    isel = nil
    if e.isel then isel = { key = e.isel.key, outer = {} }; for a, b in pairs(e.isel.outer) do isel.outer[a] = b end end
    box_memo = { key = nil, box = nil }
    S.raw_key = nil
end
S.sess_goto = function(take, i)
    local s = S.sess
    if not s then return end
    S.sess_flush(take)
    i = math.max(1, math.min(#s.hist, i))
    s.pos = i
    sess_restore(take, s.hist[i])
    S.status = string.format("history: step %d of %d (%s)", i, #s.hist, s.hist[i].name)
end
S.sess_undo = function(take)
    local s = S.sess
    if not s then return end
    S.sess_flush(take)
    if s.pos <= 1 then S.status = "nothing to undo in this edit"; return end
    S.sess_goto(take, s.pos - 1)
end
S.sess_redo = function(take)
    local s = S.sess
    if not s then return end
    if s.pos >= #s.hist then S.status = "nothing to redo"; return end
    S.sess_goto(take, s.pos + 1)
end
S.sess_cancel = function(take)
    local s = S.sess
    if not s then return end
    local base = s.base or 1
    sess_restore(take, s.hist[base])
    S.sess_close(take, base)
    S.status = "cancelled: the take is as it was when the edit started"
end
S.sess_apply = function(take)
    local s = S.sess
    if not s then return end
    if pend and S.pend_changed(pend) then          -- a box edit that waits is applied for good (the box is fixed, a connection goes back onto its note)
        sess_touch(pend.b.note)
        local pname = pend.label or "box edit"
        apply_pend(take)
        S.sess_push(take, pname)
    end
    S.sess_flush(take)
    refresh_cache(take)
    local erased = 0
    for key, c in pairs(boxes) do          -- a box moved with Ctrl on an edge handle (only the box): what lies outside it goes (his rule, 14 Dec 2026)
        if c.moved and c.lo and not c.locked and not (isel and isel.key == key) then
            local n = find_note(take, c.moved)
            if n and erase_outside(take, n, c) then erased = erased + 1 end
            c.moved = nil
            if n then sess_touch(n) end
        end
    end
    if erased > 0 then refresh_cache(take) end
    for _, nt in ipairs(s.touched) do
        local n = find_note(take, nt)
        if n then fix_box(take, n) end
    end
    local steps = s.pos - (s.base or 1)
    if steps > 0 then          -- the journal line: the steps of this edit and the notes they touched
        local names, notes = {}, {}
        for i = (s.base or 1) + 1, s.pos do
            local h = s.hist[i]
            if h and not h.applied and h.name then names[#names + 1] = h.name end
        end
        for _, nt in ipairs(s.touched) do
            local n = find_note(take, nt)
            local lb = n and S.note_label(take, { n })
            if lb then notes[#notes + 1] = lb end
        end
        S.journal_write(take, "Apply", { steps = table.concat(names, "; "), notes = table.concat(notes, "; "), tool = (S.tool == 4) and "Points" or "Freehand" })
    end
    S.isel_apply(take)
    written = nil
    local n0 = #s.hist
    S.sess_push(take, "applied")
    if #s.hist == n0 then s.pos = #s.hist end
    s.hist[s.pos].applied = true
    S.sess_close(take, s.pos)
    S.status = (steps > 0 and string.format("applied: %d step(s), the lines are final, the boxes fit them", steps) or "applied") .. (erased > 0 and "; the curve outside the moved box is erased (Undo brings it back)" or "") .. S.journal_note()
end
end
-- Capture (History page): what the selected note's curve was at every step of the edit session, written to a text file in captures/, so a
-- problem that cannot be repeated can still be looked at afterwards. Reads only; the take is not changed.
S.capture = function(take)
    local note = sel_note(take)
    if not note then S.status = "Capture: select exactly one note"; return end
    refresh_cache(take)
    local L = {}
    local function add(...) L[#L + 1] = string.format(...) end
    local function f(v) return v == nil and "-" or tostring(v) end
    add("MPEcreator capture %s", os.date("%Y-%m-%d %H:%M:%S"))
    add("settings: range %s, release hold %s (%s s), smoothing %s, Smooth button %s, tool %s, members only %s, snap %s, show release %s",
        f(S.range), f(S.hold_on), f(S.hold_s), f(S.smooth_amt), f(S.smooth_btn), f(S.tool), f(S.members_only), f(S.snap), f(S.show_release))
    add("note: start %d, end %d, channel %d, pitch %d (ticks of the item; one bend unit = %.3f cents)", note.s, note.e, note.ch + 1, note.pitch, S.range * 100 / 8192)
    do
        local item = reaper.GetMediaItemTake_Item and reaper.GetMediaItemTake_Item(take)
        local ipos = item and reaper.GetMediaItemInfo_Value(item, "D_POSITION") or 0
        local ilen = item and reaper.GetMediaItemInfo_Value(item, "D_LENGTH") or 0
        local endppq = reaper.MIDI_GetPPQPosFromProjTime(take, ipos + ilen)
        local _, nn, nc, nt = reaper.MIDI_CountEvts(take)
        local st_ = read_stream(take)
        local fin = st_ and st_.evs[#st_.evs]
        add("item: end at tick %.0f; %d notes, %d CC, %d text; last event of the take at %s (%s)", endppq, nn, nc, nt, fin and tostring(fin.ppq) or "?",
            fin and string.format("%02X", fin.msg:byte(1) or 0) or "?")
        add("last refusal: %s", S.ws_fail or "-")
    end
    local others = {}
    for _, n in ipairs(cache.notes) do
        if n.ch == note.ch and not (n.s == note.s and n.pitch == note.pitch) and n.e >= note.s - 20000 and n.s <= note.e + 40000 then others[#others + 1] = string.format("%d-%d pitch %d", n.s, n.e, n.pitch) end
    end
    add("other notes on this channel nearby: %s", #others > 0 and table.concat(others, ", ") or "none")
    local function ftc(t) return reaper.MIDI_GetPPQPosFromProjTime(take, reaper.MIDI_GetProjTimeFromPPQPos(take, t) + 1) - t end
    add("ticks per second at the note end: %.0f; tail gap limit %.0f ticks", ftc(note.e), gap_ppq(take, note.e))
    local key = bkey(take, note)
    local c = boxes[key]
    add("box of your own: %s", c and string.format("lo %s hi %s At %s Ab %s locked %s", f(c.lo), f(c.hi), f(c.At), f(c.Ab), f(c.locked)) or "none (default box)")
    local b = box_for(take, note)
    if b then add("box shown: lo %s hi %s At %s Ab %s inner %s floor %s lim %s", f(b.lo), f(b.hi), f(b.At), f(b.Ab), f(b.inner), f(b.floor), f(b.lim)) end
    if isel then add("selection: outer lo %s hi %s default %s", f(isel.outer and isel.outer.lo), f(isel.outer and isel.outer.hi), f(isel.outer and isel.outer.default)) end
    if pend then
        add("box edit waiting (%s): lo2 %s hi2 %s kt %s kb %s dv %s dt %s written %s, box lo %s hi %s At %s Ab %s", f(pend.label), f(pend.lo2), f(pend.hi2), f(pend.kt), f(pend.kb), f(pend.dv), f(pend.dt), f(pend.written), f(pend.b.lo), f(pend.b.hi), f(pend.b.At), f(pend.b.Ab))
        for i, d in ipairs(pend.dots) do add("  dot %d: side %s u %.4f t2 %.4f k %.4f", i, f(d.side), d.u, d.t2, d.k) end
    end
    if pstroke then add("stroke waiting: %s, %d points, written %s", f(pstroke.label or "stroke"), #(pstroke.pts or {}), f(pstroke.written)) end
    add("status: %s", f(S.status))
    -- the bends of the note's channel around the note: value as offset from the pitch line (0 = no bend), s = held (square), l = line to the next
    local function bends(ev, ch, n)
        local out = {}
        for _, e in ipairs(ev[ch] or {}) do
            if e.ppq >= n.s - 200 and e.ppq <= n.e + 20000 then out[#out + 1] = string.format("%d:%d%s", e.ppq, e.value - 8192, e.square and "s" or "l") end
        end
        return #out > 0 and table.concat(out, " ") or "(none)"
    end
    local function find_in(notes)          -- the note in that step (its channel may differ)
        for _, n in ipairs(notes or {}) do if n.s == note.s and n.pitch == note.pitch then return n end end
    end
    local sess = S.sess
    if sess then
        add("")
        add("edit session: %d entries, now at %d", #sess.hist, sess.pos)
        for i, e in ipairs(sess.hist) do
            local sc = e.snap and e.snap.cache
            local n = sc and find_in(sc.notes)
            local bx = e.boxes and e.boxes[key]
            add("step %d %s%s: channel %s; box %s", i, i == 1 and "start" or f(e.name), i == sess.pos and " (current)" or "", n and tostring(n.ch + 1) or "?",
                bx and string.format("lo %s hi %s At %s Ab %s locked %s", f(bx.lo), f(bx.hi), f(bx.At), f(bx.Ab), f(bx.locked)) or "default")
            add("  %s", n and bends(sc.ev, n.ch, n) or "(note not found in this step)")
        end
    else
        add("")
        add("no edit session")
    end
    add("")
    add("take now (channel %d): %s", note.ch + 1, bends(cache.ev, note.ch, note))
    local folder = S.capture_dir or (dir .. "captures")          -- (the mock test writes elsewhere)
    reaper.RecursiveCreateDirectory(folder, 0)
    local name = folder .. "/capture_" .. os.date("%Y%m%d_%H%M%S") .. ".txt"
    local fh = io.open(name, "w")
    if not fh then S.status = "Capture: could not write " .. name; return end
    fh:write(table.concat(L, "\n"), "\n")
    fh:close()
    S.status = "Capture written: captures/" .. name:match("[^/\\]+$")
end
local function copy_box(take, cb)
    if not cb then S.status = "Copy: select exactly one note"; return end
    refresh_cache(take)
    local ev = {}
    for _, e in ipairs(cache.ev[cb.note.ch] or {}) do
        if e.ppq >= cb.lo and e.ppq <= cb.hi then ev[#ev + 1] = { d = e.ppq - cb.lo, v = e.value, sq = e.square } end
    end
    if #ev < 2 then S.status = "Copy: there is no curve inside the box"; return end
    clip = { w = cb.hi - cb.lo, ev = ev }
    S.flash_until = reaper.time_precise() + 0.3          -- the box flashes for 0.3 s: copied
    S.status = string.format("Copy: %d points (%d ticks) are on the clipboard", #ev, clip.w)
end
local function paste_box(take)
    if not clip then S.status = "Paste: nothing copied yet (Copy with one note selected)"; return end
    S.sess_begin(take)
    S.sess_flush(take)          -- what waits becomes a step of the edit; the paste is the next one
    if glide or (active and active.reduced) then S.status = "Paste: something waits for Apply or Cancel; finish it first"; return end
    local notes = glide_notes(take)
    if #notes == 0 then S.status = "Paste: select the note(s) to paste into"; return end
    local snap = S.sess_snap(take)
    local keys, done = {}, 0
    for _, nn in ipairs(notes) do
        local n = find_note(take, nn)
        if n then
            local evs = {}
            -- the copied box began one tick before its note (the tick in front), so the pasted one does too
            local base = (n.s > 0 and lead_floor(n) <= n.s - 1) and n.s - 1 or n.s
            for _, c in ipairs(clip.ev) do evs[#evs + 1] = { ppq = math.floor(base + c.d + 0.5), value = c.v } end
            local out = limited(take, n, evs, { base, base + clip.w }, true, nil, true, base + clip.w)          -- the pasted line keeps its own start and end (no blend into flat)
            local ch = out and write_curve(take, n, out, "paste box", false)
            if ch then
                done = done + 1
                local nn2 = find_note(take, nn)
                local key = bkey(take, nn2 or n)
                boxes[key] = { lo = base, hi = base + clip.w }
                keys[#keys + 1] = key
            end
        end
    end
    if done == 0 then S.status = "Paste: " .. (S.lim_note or "nothing could be written"); return end
    refresh_cache(take)
    local _, h = reaper.MIDI_GetHash(take, false, "")
    paste = { take = take, snap = snap, hash = h, keys = keys, notes = notes }
    written = nil
    S.status = string.format("Paste: the box was put on %d notes, still waiting: Apply to finish, Cancel to take it back", done)
end

-- Notes move to other channels and take their pitch bends along (reset, lead-in, curve and tail). plan = { { note = <note_info>, to = ch }, ... }.
-- Used by Assign channels and by the channel check when a note is selected. One undo step. Returns the number of bends carried (-1: failed, undone).
S.move_notes = function(take, plan, undo_name)
    -- where each moving note's bends are, on its old channel (found before anything changes)
    local ranges = {}
    for _, pl_ in ipairs(plan) do
        local n = pl_.note
        local lim = chan_limit(n)
        local lo = (find_leadin(take, n, n.ch) or n.s) - 1
        local stop = math.min(lim, C.tail_chain(cache.ev[n.ch] or {}, n.e, lim, gap_ppq(take, n.e)) or n.e)
        local clo, chi = S.mpe_span(take, n, n.ch)
        ranges[#ranges + 1] = { lo = lo, hi = stop, from = n.ch, to = pl_.to, clo = clo, chi = chi }
    end
    reaper.Undo_BeginBlock2(0)
    for _, pl_ in ipairs(plan) do
        S.own_moves[pl_.note.s .. ":" .. pl_.note.pitch] = true          -- moved by this script (and so maybe by REAPER's Undo of it): see S.tidy_channels
        reaper.MIDI_SetNote(take, pl_.note.idx, nil, nil, nil, nil, pl_.to, nil, nil, true)
    end
    reaper.MIDI_Sort(take)
    local stream = read_stream(take)
    local moved = 0
    if stream then
        for _, e in ipairs(stream.evs) do
            for _, r in ipairs(ranges) do
                if e.ppq >= r.lo and e.ppq <= r.hi and is_bend(e, r.from) then
                    e.msg = string.char(0xE0 | r.to, e.msg:byte(2), e.msg:byte(3))
                    moved = moved + 1
                    break
                elseif e.ppq >= r.clo and e.ppq <= r.chi and S.is_slide_press(e, r.from) then          -- CC74 and pressure go along too
                    e.msg = string.char((e.msg:byte(1) & 0xF0) | r.to) .. e.msg:sub(2)
                    break
                end
            end
        end
        local _, n0, c0, t0 = reaper.MIDI_CountEvts(take)
        reaper.MIDI_SetAllEvts(take, stream_to_buf(stream.evs))
        local _, n1, c1, t1 = reaper.MIDI_CountEvts(take)
        if n1 ~= n0 or c1 ~= c0 or t1 ~= t0 then reaper.MIDI_SetAllEvts(take, stream.buf); moved = -1 end
    end
    reaper.MIDI_Sort(take)
    for _, r in ipairs(ranges) do mark_managed(take, r.to) end
    reaper.Undo_EndBlock2(0, undo_name, -1)
    S.raw_key = nil
    return moved
end

-- ---------- a note moved to another channel by hand (REAPER's right-click > channel) ----------
-- REAPER moves the note but not its pitch bends. So each change of the take is compared with the channels the notes had before; for a note
-- that changed channel without this script:
--   (1) its own bends (reset, lead-in, curve, tail) still on the old channel come along to the new one;
--   (2) on the new channel the hold and release jump of the earlier note that lie over the moved note go, and a neutral bend one tick before it
--       ends that hold;
--   (3) on the old channel a neutral bend goes where its reset was, if the pitch there would otherwise stay bent.
-- The undo guard: nothing is done when the new channel already has a bend one tick before the note (or at its lead-in): then the note's start
-- is already there (REAPER's Undo of a move, or this script moved it and wrote its curve). (1) only when the old channel was written by this
-- script and has bends where the note was; (2) only when the new channel was. One undo step, so REAPER's Undo takes the tidy-up back alone.
S.own_moves = S.own_moves or {}          -- "s:pitch" of notes this script moved to another channel (their bends went along)
S.chmap = nil          -- { take, hash, ch = { ["s:pitch"] = channel }, dup = { ["s:pitch"] = true } }
S.tidy_channels = function(take)
    refresh_cache(take)
    local function snap_map()
        local m, dup = {}, {}
        for _, n in ipairs(cache.notes) do
            local k = n.s .. ":" .. n.pitch
            if m[k] ~= nil then dup[k] = true end
            m[k] = n.ch
        end
        S.chmap = { take = take, hash = cache.hash, ch = m, dup = dup }
    end
    if not S.chmap or S.chmap.take ~= take then snap_map(); return 0 end
    if S.chmap.hash == cache.hash then return 0 end
    if not S.enabled then snap_map(); return 0 end          -- (his rule: notes are followed while MPEcreator is on; a move made while it is off is left alone)
    local moved = {}
    local seen = {}
    for _, n in ipairs(cache.notes) do
        local k = n.s .. ":" .. n.pitch
        if seen[k] then seen[k] = 2 else seen[k] = 1 end
    end
    for i, n in ipairs(cache.notes) do
        local k = n.s .. ":" .. n.pitch
        local was = S.chmap.ch[k]
        if was and was ~= n.ch and not S.chmap.dup[k] and seen[k] == 1 then moved[#moved + 1] = { s = n.s, e = n.e, pitch = n.pitch, from = was, to = n.ch } end
    end
    local done = 0
    if #moved > 0 then
        local reg = load_reg(take)
        local function ev_at(ch, ppq)
            for _, e in ipairs(cache.ev[ch] or {}) do if e.ppq == ppq then return e end; if e.ppq > ppq then break end end
        end
        local function neutral(v) return math.abs(v - 8192) <= 8 end
        local begun = false
        for _, m in ipairs(moved) do
            refresh_cache(take)
            local fake = { s = m.s, e = m.e, ch = m.from, pitch = m.pitch, idx = -1 }
            -- where the note's own bends are on the old channel
            local lo = m.s - 1
            local li = find_leadin(take, fake, m.from)
            if li then local e0 = ev_at(m.from, li); if e0 and neutral(e0.value) then lo = li - 1 end end
            local lim_old = chan_limit(fake)
            local hi = math.min(lim_old, C.tail_chain(cache.ev[m.from] or {}, m.e, lim_old, gap_ppq(take, m.e)) or m.e)
            local start_new = ev_at(m.to, m.s - 1) or (lo < m.s - 1 and ev_at(m.to, lo + 1))
            if m.s > 0 and not start_new then
                local stream = read_stream(take)
                if stream then
                    local carry = reg.m[m.from] and true or false
                    local has_old = false
                    for _, e in ipairs(cache.ev[m.from] or {}) do if e.ppq >= lo and e.ppq <= hi then has_old = true break end end
                    carry = carry and has_old
                    local clo, chi = S.mpe_span(take, fake, m.from)
                    local cc_carry = reg.m[m.from] and true or false          -- CC74 and pressure of the note go along too
                    -- the next note on the new channel and where its own bends begin (its lead-in), so its start is not touched
                    local nxt
                    for _, n in ipairs(cache.notes) do
                        if n.ch == m.to and n.s > m.s and (not nxt or n.s < nxt.s) then nxt = n end
                    end
                    local stop_new = math.huge
                    if nxt then
                        local nli = find_leadin(take, nxt, m.to)
                        stop_new = math.min(nxt.s, nli or nxt.s) - 2
                    end
                    -- an earlier note on the new channel that still sounds at the moved note's start: nothing to cut (the user's choice)
                    local overlap = false
                    for _, n in ipairs(cache.notes) do
                        if n.ch == m.to and not (n.s == m.s and n.pitch == m.pitch) and n.s < m.s and n.e > m.s - 2 then overlap = true end
                    end
                    -- what lies on the new channel over the note is the earlier note's hold only when the note's own bends came from the old
                    -- channel now, or when this script never moved this note (else they may be its own: moved along, or put back by REAPER's Undo)
                    local own = S.own_moves[m.s .. ":" .. m.pitch]
                    local cut = reg.m[m.to] and not overlap and (carry or not own)
                    local keep, adds = {}, {}
                    local carried, cut_n = 0, 0
                    local last_new, last_old          -- the last bend left before the note's start on each channel
                    local cc_n = 0
                    for i, e in ipairs(stream.evs) do
                        if cc_carry and e.ppq >= clo and e.ppq <= chi and S.is_slide_press(e, m.from) then
                            e.msg = string.char((e.msg:byte(1) & 0xF0) | m.to) .. e.msg:sub(2)
                            cc_n = cc_n + 1
                        elseif carry and e.ppq >= lo and e.ppq <= hi and is_bend(e, m.from) then
                            e.msg = string.char(0xE0 | m.to, e.msg:byte(2), e.msg:byte(3))
                            carried = carried + 1
                        elseif cut and e.ppq >= lo and e.ppq <= stop_new and is_bend(e, m.to) then
                            keep[i] = false
                            cut_n = cut_n + 1
                        elseif e.ppq < lo and is_bend(e, m.to) then last_new = e.msg:byte(2) | (e.msg:byte(3) << 7)
                        elseif carry and e.ppq < lo and is_bend(e, m.from) then last_old = e.msg:byte(2) | (e.msg:byte(3) << 7)
                        end
                    end
                    local first_carried = carry and carried > 0 and lo or nil
                    if cut and not first_carried and ((last_new and not neutral(last_new)) or cut_n > 0) then adds[#adds + 1] = { m.s - 1, 8192, m.to } end
                    if carried > 0 and last_old and not neutral(last_old) then adds[#adds + 1] = { lo, 8192, m.from } end
                    if carried > 0 or #adds > 0 or cut_n > 0 or cc_n > 0 then
                        if not begun then reaper.Undo_BeginBlock2(0); begun = true end
                        if write_stream(take, stream, keep, adds, m.to) then
                            done = done + 1
                            mark_managed(take, m.to)
                        end
                        reaper.MIDI_Sort(take)
                    end
                end
            end
        end
        if begun then reaper.Undo_EndBlock2(0, done > 0 and "MPEcreator: pitch bends follow a note to its new channel" or "MPEcreator: nothing written", -1) end
        if done > 0 then
            local m = moved[1]
            S.status = #moved == 1 and string.format("the note moved by hand from channel %d to %d: its pitch bends came along, the channel was tidied", m.from + 1, m.to + 1)
                or string.format("%d notes moved by hand to other channels: their pitch bends came along, the channels were tidied", done)
        end
    end
    refresh_cache(take)
    snap_map()
    return done
end

-- ---------- Assign channels: the selected notes get channels so that no release is cut off ----------
-- A note keeps its channel while it needs it: from its start until its end plus the release time (the last pitch is held that long). A later
-- note may take that channel only after that. The channels already used by the other notes of the take are respected. A note that changes
-- channel takes its pitch bends (reset, curve and tail) along. One undo step.
local function assign_channels(take, single_next, targets)          -- single_next: the one selected note glides to this (unselected) note; targets (AutoConnect): note key -> start of the note it glides to
    local sel = glide_notes(take)
    if #sel < 2 and not (#sel == 1 and single_next) and not targets then S.status = "Assign channels: select two or more notes"; return 0, 0 end
    refresh_cache(take)
    local nxt_s = {}          -- no release time in Glide: a note's channel is busy until its glide has arrived (the start of the next note in the glide order)
    for i, n in ipairs(sel) do nxt_s[n.key] = sel[i + 1] and sel[i + 1].s or nil end
    if #sel == 1 and single_next then nxt_s[sel[1].key] = single_next.s end
    if targets then nxt_s = targets end
    local function occ_end(n)
        return math.max(n.e, nxt_s[n.key] or 0) + 2
    end
    local chans = {}
    for c = (S.members_only and 1 or 0), 15 do chans[#chans + 1] = c end
    local isel = {}
    for _, n in ipairs(sel) do isel[n.idx] = true end
    local busy = {}          -- the notes that stay where they are: busy[ch] = { {s, e_occ}, ... }
    local _, nnotes = reaper.MIDI_CountEvts(take)
    for i = 0, nnotes - 1 do
        local n = note_info(take, i)
        if n and not isel[i] then
            busy[n.ch] = busy[n.ch] or {}
            busy[n.ch][#busy[n.ch] + 1] = { n.s, occ_end(n) }
        end
    end
    local last_end = {}
    local function free(ch, n, e_occ)
        if (last_end[ch] or -1) >= n.s then return false end
        for _, b in ipairs(busy[ch] or {}) do
            if b[1] <= e_occ and n.s <= b[2] then return false end
        end
        return true
    end
    local plan, failed = {}, {}
    for _, n in ipairs(sel) do
        local e_occ = occ_end(n)
        local pick
        if free(n.ch, n, e_occ) then
            for _, c in ipairs(chans) do if c == n.ch then pick = c end end          -- keeps its channel (a member channel)
        end
        if not pick then
            local best
            for _, c in ipairs(chans) do
                if free(c, n, e_occ) and (not best or (last_end[c] or -1) < (last_end[best] or -1)) then best = c end
            end
            pick = best
        end
        if pick then
            last_end[pick] = e_occ
            if pick ~= n.ch then plan[#plan + 1] = { note = n, to = pick } end
        else
            failed[#failed + 1] = n
        end
    end
    if #plan == 0 then
        S.status = #failed > 0 and string.format("Assign channels: %d notes could not be placed (no free channel)", #failed) or "Assign channels: the notes are already on separate channels"
        return 0, #failed
    end
    local moved = S.move_notes(take, plan, "MPEcreator: assign channels")
    S.status = string.format("Assign channels: %d notes moved, %d bends carried along%s", #plan, math.max(moved, 0), #failed > 0 and string.format("; %d notes could not be placed (no free channel)", #failed) or "")
    return #plan, #failed
end

-- the glide curve: the straight line plus a bulge `bd` (bend units) that is largest where the arrow (the handle) sits: at `ua` of the way (0.1..0.9,
-- 2/3 for a new glide). The arrow moves along the line too (14 Dec 2026): early makes the pitch move early, late makes it move late.
local GLIDE_U = 2 / 3
local function glide_bump(ua, u)          -- 0 at both ends, 1 at ua, its top there: (u/ua)^p ((1-u)/(1-ua))^q with p/(p+q) = ua (ua 0.5: the parabola)
    if u <= 0 or u >= 1 then return 0 end
    return (u / ua) ^ (2 * ua) * ((1 - u) / (1 - ua)) ^ (2 * (1 - ua))
end
-- `sc` (-1..1) blends in an S-curve (smoothstep) and its reverse; `bd` is the bend on top of that, largest at the arrow
local function glide_base(it, u)
    local sm = u * u * (3 - 2 * u)
    return it.sv + (it.gv - it.sv) * (u + (it.sc or 0) * (sm - u))
end
local function glide_value(it, u)
    return glide_base(it, u) + (it.bd or 0) * glide_bump(it.ua or GLIDE_U, u)
end
-- presets: name -> { sc, bd as a fraction of the glide's pitch change }
local GLIDE_PRESETS = {
    straight = { sc = 0, f = 0 }, ease_in = { sc = 0, f = -1 / 4.5 }, ease_out = { sc = 0, f = 1 / 4.5 },
    s_curve = { sc = 1, f = 0 }, s_reverse = { sc = -1, f = 0 },
}
local function glide_set_preset(it, name)
    local p = GLIDE_PRESETS[name]
    if not p then return end
    it.sc = p.sc
    it.ua = 0.5          -- the presets keep their shape (a symmetric bulge); the arrow sits on its top
    it.bd = (it.gv - it.sv) * p.f * 1.125
end
local function glide_events(it)
    local ev = { { ppq = it.sx, value = math.floor(it.sv + 0.5) } }
    if ((it.bd or 0) ~= 0 or (it.sc or 0) ~= 0) and it.gx - it.sx > 4 then
        local n = 16
        for k = 1, n - 1 do
            local u = k / n
            ev[#ev + 1] = { ppq = math.floor(it.sx + (it.gx - it.sx) * u + 0.5), value = math.max(0, math.min(16383, math.floor(glide_value(it, u) + 0.5))) }
        end
    end
    ev[#ev + 1] = { ppq = it.gx, value = it.gv }
    return ev
end
-- Before a glide is written: the bend lives on the first note's channel from its start until the next note starts. Any other note on that channel in
-- that stretch (also one that lies between two far-apart notes) would be bent too. Then the notes are spread over free channels first; when no channel
-- is free nothing is written.
local function glide_conflicts(take, G)
    refresh_cache(take)
    local bad = {}
    for _, it in ipairs(G.items) do
        if it.touched then
            local A, B = it.note, it.B
            for _, n in ipairs(cache.notes) do if n.s == A.s and n.pitch == A.pitch then A = n; break end end          -- (its channel as it is now)
            local lo, hi = A.s, math.max(math.ceil(A.e), B.s) + 2
            for _, n in ipairs(cache.notes) do
                if n.ch == A.ch and not (n.s == A.s and n.pitch == A.pitch) and n.e >= lo and n.s <= hi then bad[#bad + 1] = n; break end
            end
        end
    end
    return bad
end
local function glide_guard(take, G)
    local bad = glide_conflicts(take, G)
    if #bad == 0 then return true end
    if S.keep_channels then          -- 17 Dec 2026 (his rule): Never move notes to another channel holds here too; a glide without room is not written
        S.status = string.format("Connect: %d notes in the way on the channel, and Never move notes to another channel is ticked: nothing written", #bad)
        return false
    end
    local single = #glide_notes(take) == 1 and G.items[1] and G.items[1].B or nil
    local moved = assign_channels(take, single, G.targets)
    local again = glide_conflicts(take, G)
    if #again > 0 then
        S.status = string.format("Connect: no free channel for the glide (%d notes in the way): nothing written", #again)
        return false
    end
    S.status = string.format("Connect: %d notes moved to other channels so that the glide stays clear of the notes in between", moved or 0)
    G.moved = true
    return true
end
local function ac_flatten(take)          -- AutoConnect starts from flat notes: no leftovers of earlier curves on the selected notes (Cancel brings them back)
    for _, n in ipairs(glide_notes(take)) do reset_note(take, n) end
    refresh_cache(take)
end
local function glide_trial(take)
    local G = glide
    if G.snap and G.written then restore_snapshot(take, G.snap); if G.ac then ac_flatten(take) end end
    if not G.snap then G.snap = take_snapshot(take) end
    G.written = false
    if not glide_guard(take, G) then return false end
    local any = false
    do          -- every note of the glide starts at 0: a pitch left on the channel by an earlier note is reset just before the note-on
        refresh_cache(take)
        local done, any_reset = {}, false
        local function reset(n)
            if not n or done[n.s .. ":" .. n.pitch] or n.s <= 0 then return end
            done[n.s .. ":" .. n.pitch] = true
            if leaked_start(cache.ev[n.ch] or {}, n.s) then
                reaper.MIDI_InsertCC(take, false, false, n.s - 1, 0xE0, n.ch, 0, 64, true)
                any_reset = true
            end
        end
        for _, it in ipairs(G.items) do reset(it.note); reset(it.B) end
        if any_reset then reaper.MIDI_Sort(take); refresh_cache(take) end
    end
    local hold_was = S.hold_on
    S.hold_on = false; S.glide_writing = true          -- Glide has no release time and no jump back to neutral: the glide stays on its last pitch
    for _, it in ipairs(G.items) do
        if it.touched then
            refresh_cache(take)
            local n = find_note(take, it.note)
            local events = glide_events(it)
            local hi = it.gx + 1
            if n and events[#events] and it.gx < math.ceil(n.e) then          -- the next note starts inside this one (overlap): the arrived pitch holds
                -- to the end of the note (16 Dec 2026: without this the rest of the note kept its old, neutral value and the line slid back up to it)
                events[#events + 1] = { ppq = math.ceil(n.e), value = events[#events].value }
                hi = math.ceil(n.e) + 1
            end
            local out = n and limited(take, n, events, { it.sx, hi }, true, 0)          -- no blend at the ends: the glide must arrive exactly
            local ch = out and write_curve(take, n, out, "glide (waiting)", false)
            if not ch then S.hold_on = hold_was; S.glide_writing = false; S.status = S.lim_note or "glide: nothing to write"; return false end
            any = true
        end
    end
    S.hold_on = hold_was; S.glide_writing = false
    do          -- a glide that arrives on the pitch of its note is a connection, the same as one made in Freehand with the red end point (14 Dec 2026):
        -- stored as a link of the note it leaves, so Freehand shows the cyan ring and keeps the end on that note. A glide that ends elsewhere is no
        -- connection: an older one of that note is forgotten. AutoConnect starts from flat notes: their old connections go first.
        local lk = pers_load(take).link
        if G.ac then for _, n in ipairs(glide_notes(take)) do lk[n.s .. ":" .. n.pitch] = nil end end
        for _, it in ipairs(G.items) do
            if it.touched then
                local k = it.note.s .. ":" .. it.note.pitch
                if math.abs((it.gv or 0) - (it.tv or -99)) <= 8 then lk[k] = { s = it.B.s, p = it.B.pitch } else lk[k] = nil end
            end
        end
        pers_save(take)
    end
    G.written = any
    written = nil
    local _, h = reaper.MIDI_GetHash(take, false, "")
    G.hash = h
    return true
end
-- the history of Connect notes (16 Dec 2026, his request): every Connect!, shape preset, end spot or arrow drag and Clear curve is a step
-- (the take as a snapshot + a copy of the waiting connections). Going to a step brings its connections back as waiting ones. A new step
-- drops the steps ahead. Apply keeps the step you are on, Cancel goes back to the take before the first Connect!. Selecting other notes,
-- a change of the MIDI from outside, another take or leaving Connect notes ends it (what is written stays). In S: the main chunk is at its limit.
do
    local function gcopy(G)
        if not G then return nil end
        local c = {}
        for k, v in pairs(G) do c[k] = v end
        c.items = {}
        for i, it in ipairs(G.items or {}) do local t = {}; for k, v in pairs(it) do t[k] = v end; c.items[i] = t end
        if G.targets then c.targets = {}; for k, v in pairs(G.targets) do c.targets[k] = v end end
        return c
    end
    local function mhash(take) local _, h = reaper.MIDI_GetHash(take, false, ""); return h end
    S.gsess_push = function(take, name, orig)
        local s = S.gsess
        if not s or s.take ~= take then
            local snap0 = orig or (glide and glide.snap)
            if not snap0 then return end
            s = { take = take, hist = { { name = "start", snap = snap0 } }, pos = 1 }
            S.gsess = s
        end
        for i = #s.hist, s.pos + 1, -1 do s.hist[i] = nil end
        local snap = take_snapshot(take)
        if not snap then return end
        s.hist[#s.hist + 1] = { name = name, snap = snap, glide = gcopy(glide), note = S.note_label(take) }
        if #s.hist > 50 then table.remove(s.hist, 2) end
        s.pos = #s.hist
        s.hash = mhash(take)
        s.key = glide_sig(glide_notes(take))
    end
    S.gsess_goto = function(take, i)
        local s = S.gsess
        if not s then return end
        i = math.max(1, math.min(#s.hist, i))
        s.pos = i
        local e = s.hist[i]
        restore_snapshot(take, e.snap)
        refresh_cache(take)
        glide = gcopy(e.glide)
        if glide then glide.hash = mhash(take) end
        s.hash = mhash(take)
        written = nil
        S.status = string.format("history: step %d of %d (%s)", i, #s.hist, i == 1 and "start" or e.name)
    end
    S.gsess_undo = function(take)
        local s = S.gsess
        if not s then return end
        if s.pos <= 1 then S.status = "nothing to undo in these connections"; return end
        S.gsess_goto(take, s.pos - 1)
    end
    S.gsess_redo = function(take)
        local s = S.gsess
        if not s then return end
        if s.pos >= #s.hist then S.status = "nothing to redo"; return end
        S.gsess_goto(take, s.pos + 1)
    end
    S.gsess_cancel = function(take)
        local s = S.gsess
        if not s then return end
        restore_snapshot(take, s.hist[1].snap)
        refresh_cache(take)
        glide, written, S.gsess = nil, nil, nil
        S.status = "cancelled: the take is as it was before the first Connect!"
    end
    S.gsess_apply = function(take)
        if glide and glide.ac and glide.written then S.rs.write_item(take, glide) end
        local steps = S.gsess and (S.gsess.pos - 1) or 0
        glide, written, S.gsess = nil, nil, nil
        S.status = string.format("applied: the connections of step %d are final", steps + 1) .. S.journal_note()
    end
end
cancel_stroke = function(take)
    if pstroke and pstroke.snap and pstroke.written then restore_snapshot(take, pstroke.snap); S.status = "cancelled: the take is as it was" end
    pstroke = nil
end

local function glide_press(st, mapper, rx, ry)
    local notes = glide_notes(st.take)
    local items = glide and glide.items
    if not items then
        local why
        items, why = glide_items(st.take, notes)
        if not items then S.status = why; return nil end
    end
    C.RANGE = S.range
    local rh = mapper.view.rowHeight
    local hit, best = nil, 169
    -- the arrow at 2/3 of a line is a handle: drag it up or down to bend the glide (a click removes the glide)
    for _, it in ipairs(items) do
        local ua = it.ua or GLIDE_U
        local ax, ay = mapper.x(it.sx + (it.gx - it.sx) * ua), C.y_from_value(glide_value(it, ua), mapper.y(it.note.pitch), rh)
        local len = math.abs(mapper.x(it.gx) - mapper.x(it.sx))
        local d = (rx - ax) ^ 2 + (ry - ay) ^ 2
        if len > 30 and d <= 100 and d < best then
            if not glide then glide = { items = items, key = glide_sig(notes), hash = cache.hash } end
            it.touched = true
            return { tool = 6, kind = "bend", item = it, x0 = rx, y0 = ry, moved = false, pts = {} }
        end
    end
    for _, it in ipairs(items) do
        local ex, ey = mapper.x(it.gx), C.y_from_value(it.gv, mapper.y(it.note.pitch), rh)
        local d = (rx - ex) ^ 2 + (ry - ey) ^ 2
        if d <= best then hit, best = it, d end
    end
    if not hit then S.status = "Glide: grab a red end spot (up and down) or the arrow on a line (bends the glide)"; return nil end
    if not glide then glide = { items = items, key = glide_sig(notes), hash = cache.hash } end
    hit.touched = true
    return { tool = 6, kind = "glide", item = hit, x0 = rx, y0 = ry, moved = false, pts = {} }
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
        if ov.roll then
            reaper.JS_Composite_Unlink(ov.roll, ov.bm)
            -- the picture stays on the screen until the window is painted again: ask for it, over the whole window
            pcall(reaper.JS_Window_InvalidateRect, ov.roll, 0, 0, math.max(ov.w, 4000), math.max(ov.h, 3000), true)
            pcall(function() if reaper.JS_Window_Update then reaper.JS_Window_Update(ov.roll) end end)
        end
        reaper.JS_LICE_DestroyBitmap(ov.bm)
        ov.bm, ov.roll = nil, nil
    end
end
local function thick(bm, x1, y1, x2, y2, col)          -- a 3 px line: three lines side by side, shifted across the line (up/down for a flat one, left/right for a steep one)
    local flat = math.abs(x2 - x1) >= math.abs(y2 - y1)
    for d = -1, 1 do
        if flat then reaper.JS_LICE_Line(bm, x1, y1 + d, x2, y2 + d, col, 1, "COPY", true)
        else reaper.JS_LICE_Line(bm, x1 + d, y1, x2 + d, y2, col, 1, "COPY", true) end
    end
end
S.off_screen = function(x1, y1, x2, y2)          -- a segment wholly left, right, above or below the roll is not drawn (17 Dec 2026: drawing time)
    local w, h = ov.w, ov.h
    return (x1 < -2 and x2 < -2) or (x1 > w + 2 and x2 > w + 2) or (y1 < -2 and y2 < -2) or (y1 > h + 2 and y2 > h + 2)
end
local function dashed_rect(bm, x1, y1, x2, y2, col)
    local function seg(a, b, c, d) reaper.JS_LICE_Line(bm, a, b, c, d, col, 0.8, "COPY", false) end
    seg(x1, y1, x2, y1); seg(x1, y2, x2, y2); seg(x1, y1, x1, y2); seg(x2, y1, x2, y2)
end
local box_view = nil
local edge_snap_x = nil          -- x of the note start or end a dragged box edge has snapped to (drawn as a thin red line)
local endpt_view = nil          -- the red end point on the right edge of the box (Freehand and Points): { x, y, lines = { {y, snapped} } while it is dragged }
local btn_font = nil
local btn_was = false
local lbtn_was = false
local lane_req = nil          -- a lane button was pressed (handled in the next frame)
local green_range, green_note = nil, nil          -- while an edit waits: the part of that note's curve inside this ppq range is green (editable), the rest yellow
local function draw(st, mapper, note, pts, curve, faint, handles, selcurves, dots, hit)
    ensure_overlay(st)
    reaper.JS_LICE_Clear(ov.bm, 0)
    if faint then
        local rh = mapper.view.rowHeight
        for _, f in ipairs(faint) do
            local base = mapper.y(f.note.pitch)
            local px, py, pp
            local fcol = (S.chan_col and S.chan_colors()) and S.curve_col(f.note) or 0xFFBBBBBB          -- other notes: their channel colour, fainter
            local np = #f.pts
            for ip, p in ipairs(f.pts) do
                local x, y = mapper.x(p.ppq), C.y_from_value(p.value, base, rh)
                if px and px > ov.w + 2 then break end          -- (the points run left to right: the rest is off the roll)
                if px and ip < np and math.abs(x - px) < 1 and math.abs(y - py) < 1 and not (pp and pp.square) and not p.square then goto next_faint end          -- (a held point is never skipped: it carries the hold to the next one)          -- less than a pixel further: one line covers both
                if px and not S.off_screen(px, py, x, y) then
                    local a = (f.note.muted and 0.45 or 1) * (fcol ~= 0xFFBBBBBB and 0.85 or 1)
                    if pp and pp.square and y ~= py then          -- a held value: flat, then the step (as REAPER draws it)
                        reaper.JS_LICE_Line(ov.bm, px, py, x, py, fcol, a, "COPY", true)
                        reaper.JS_LICE_Line(ov.bm, px, py - 1, x, py - 1, fcol, a, "COPY", true)
                        reaper.JS_LICE_Line(ov.bm, px, py + 1, x, py + 1, fcol, a, "COPY", true)
                        px = x
                    end
                    reaper.JS_LICE_Line(ov.bm, px, py, x, y, fcol, a, "COPY", true)
                    reaper.JS_LICE_Line(ov.bm, px, py - 1, x, y - 1, fcol, a, "COPY", true)
                    reaper.JS_LICE_Line(ov.bm, px, py + 1, x, y + 1, fcol, a, "COPY", true)
                end
                px, py, pp = x, y, p
                ::next_faint::
            end
        end
    end
    if note then
        local x1, x2 = mapper.x(note.s), mapper.x(note.e)
        local rh = mapper.view.rowHeight
        local cy = mapper.y(note.pitch)
        local y1, y2 = cy - rh / 2, cy + rh / 2
        -- soft tint over the note, a clear cyan frame, and the baseline (neutral pitch) through the middle
        reaper.JS_LICE_FillRect(ov.bm, math.floor(x1), math.floor(y1), math.max(1, math.floor(x2 - x1)), math.max(1, math.floor(rh)), 0xFF40C8FF, 0.15, "COPY")
        for d = 0, 1 do
            reaper.JS_LICE_Line(ov.bm, x1, y1 + d, x2, y1 + d, 0xFF40C8FF, 0.9, "COPY", false)
            reaper.JS_LICE_Line(ov.bm, x1, y2 - d, x2, y2 - d, 0xFF40C8FF, 0.9, "COPY", false)
            reaper.JS_LICE_Line(ov.bm, x1 + d, y1, x1 + d, y2, 0xFF40C8FF, 0.9, "COPY", false)
            reaper.JS_LICE_Line(ov.bm, x2 - d, y1, x2 - d, y2, 0xFF40C8FF, 0.9, "COPY", false)
        end
        reaper.JS_LICE_Line(ov.bm, x1, cy, x2, cy, 0xFF40C8FF, 0.5, "COPY", false)
        if S.rng then   -- the part inside the time selection
            local rx1, rx2 = math.floor(mapper.x(S.rng[1])), math.floor(mapper.x(S.rng[2]))
            reaper.JS_LICE_FillRect(ov.bm, rx1, math.floor(y1), math.max(1, rx2 - rx1), math.max(1, math.floor(rh)), 0xFFFFA040, 0.4, "COPY")
        end
    end
    if pts and #pts > 1 then
        for i = 2, #pts do thick(ov.bm, pts[i - 1].x, pts[i - 1].y, pts[i].x, pts[i].y, 0xFF40FF70) end
    end
    if pstroke and not pstroke.written and #pstroke.pts > 1 then          -- the stroke that waits for Apply: green, until it becomes the yellow line
        local base, rh = mapper.y(pstroke.note.pitch), mapper.view.rowHeight
        local qx, qy
        for _, p in ipairs(pstroke.pts) do
            local x, y = mapper.x(p.ppq), C.y_from_value(p.value, base, rh)
            if qx then thick(ov.bm, qx, qy, x, y, 0xFF40FF70) end
            qx, qy = x, y
        end
    end
    -- the release: the last pitch holds and drops to neutral some seconds later; that long flat line and drop are written, but not drawn (unless asked)
    local function shown(c)
        local ev = c.events
        local n = #ev
        if S.show_release or n < 3 then return ev end
        local a, b = ev[n - 1], ev[n]
        if math.abs(b.value - 8192) <= 8 and math.abs(a.value - 8192) > 8 and b.ppq > c.note.e then
            local dt = reaper.MIDI_GetProjTimeFromPPQPos(st.take, b.ppq) - reaper.MIDI_GetProjTimeFromPPQPos(st.take, a.ppq)
            if dt >= S.hold_s * 0.9 then
                local out = {}
                for i = 1, n - 1 do out[i] = ev[i] end
                return out
            end
        end
        return ev
    end
    local function yellow(c, dashed, gr)
        local base = mapper.y(c.note.pitch)
        local ycol = S.curve_col(c.note)          -- the channel colour of the note (or yellow)
        local px, py
        local run = 0                                   -- along the line, for the dashes
        local pe
        local evs = shown(c)
        local ne = #evs
        for ie, e in ipairs(evs) do
            local x, y = mapper.x(e.ppq), C.y_from_value(e.value, base, mapper.view.rowHeight)
            if px and px > ov.w + 2 then break end          -- (left to right: the rest is off the roll)
            if px and not dashed and ie < ne and math.abs(x - px) < 1 and math.abs(y - py) < 1 and not pe.square and not e.square then goto next_yellow end          -- (a held point is never skipped: skipping it drew the release as a slope, 18 Dec)          -- less than a pixel further
            if px and (dashed or not S.off_screen(px, math.min(py, y), x, math.max(py, y))) then
                if not dashed then
                    if pe.square and y ~= py then          -- a held value (square shape): flat, then the step
                        thick(ov.bm, px, py, x, py, (gr and (pe.ppq + e.ppq) / 2 >= gr[1] and (pe.ppq + e.ppq) / 2 <= gr[2]) and 0xFF40FF70 or ycol)
                        px = x
                    end
                    local mid = (pe.ppq + e.ppq) / 2
                    thick(ov.bm, px, py, x, y, (gr and mid >= gr[1] and mid <= gr[2]) and 0xFF40FF70 or ycol)
                else          -- the old curve while a new one is shown: 8 px on, 6 px off
                    local len = math.sqrt((x - px) ^ 2 + (y - py) ^ 2)
                    local pos = 0
                    while pos < len do
                        local ph = run % 14
                        local step = math.min(len - pos, ph < 8 and 8 - ph or 14 - ph)
                        if ph < 8 then
                            reaper.JS_LICE_Line(ov.bm, px + (x - px) * pos / len, py + (y - py) * pos / len, px + (x - px) * (pos + step) / len, py + (y - py) * (pos + step) / len, ycol, 0.8, "COPY", true)
                        end
                        pos = pos + step
                        run = run + step
                    end
                end
            end
            px, py, pe = x, y, e
            ::next_yellow::
        end
    end
    for _, d in ipairs(dots or {}) do
        reaper.JS_LICE_FillRect(ov.bm, math.floor(d.x) - 1, math.floor(d.y) - 1, 3, 3, 0xFF40C8FF, 0.9, "COPY")
    end
    if hit then      -- the corner the point snapped to: a ring
        local x, y = math.floor(hit.x), math.floor(hit.y)
        reaper.JS_LICE_FillRect(ov.bm, x - 6, y - 6, 13, 2, 0xFFFFFFFF, 1, "COPY")
        reaper.JS_LICE_FillRect(ov.bm, x - 6, y + 5, 13, 2, 0xFFFFFFFF, 1, "COPY")
        reaper.JS_LICE_FillRect(ov.bm, x - 6, y - 6, 2, 13, 0xFFFFFFFF, 1, "COPY")
        reaper.JS_LICE_FillRect(ov.bm, x + 5, y - 6, 2, 13, 0xFFFFFFFF, 1, "COPY")
    end
    for _, c in ipairs(selcurves or {}) do
        -- the curve that is written now is dashed while a preview of the same note is shown (so the two do not look like one)
        local same = green_note and c.note.s == green_note.s and c.note.pitch == green_note.pitch
        yellow(c, curve and curve.note and c.note.s == curve.note.s and c.note.pitch == curve.note.pitch, same and green_range or ((S.sess and S.tool ~= 6) and { -math.huge, math.huge } or nil))          -- (in an edit session the line of the selected note is green, whatever step it is at)
    end
    if curve then yellow(curve, false, green_range) end
    if handles then
        for _, h in ipairs(handles.ctl) do
            local x, y = math.floor(mapper.x(handles.lo + h.f * (handles.hi - handles.lo))), math.floor(C.y_from_value(h.value, mapper.y(handles.note.pitch), mapper.view.rowHeight))
            reaper.JS_LICE_FillRect(ov.bm, x - 5, y - 5, 11, 11, 0xFF000000, 1, "COPY")
            reaper.JS_LICE_FillRect(ov.bm, x - 4, y - 4, 9, 9, 0xFFFFFFFF, 1, "COPY")
        end
    end
    if box_view and not box_view.hidden then                 -- the white box of the selected note (with its dots when an edit is waiting)
        local bv = box_view
        local g = box_geom(mapper, bv.b, bv.P)
        if S.flash_until and reaper.time_precise() < S.flash_until then          -- a short flash after Copy
            local fy1, fy2 = math.floor(math.min(g.top(0.5), g.cm)), math.floor(math.max(g.bot(0.5), g.cm))
            reaper.JS_LICE_FillRect(ov.bm, math.floor(g.x1), fy1, math.max(1, math.floor(g.x2 - g.x1)), math.max(1, fy2 - fy1), 0xFFFFFFFF, 0.5, "COPY")
        end
        local col, a_ = 0xFFFFFFFF, (bv.dragging or bv.P) and 1 or 0.85
        if bv.b.inner and isel and isel.outer and isel.outer.lo then          -- the solid box the selection was made in (white), the selection itself is cyan and dashed
            local ox1, ox2 = math.floor(mapper.x(isel.outer.lo)), math.floor(mapper.x(isel.outer.hi))
            local rhpx = mapper.view.rowHeight * S.range / 8192
            local oy1, oy2 = math.floor(g.cm - (bv.b.oAt or bv.b.At) * rhpx), math.floor(g.cm + (bv.b.oAb or bv.b.Ab) * rhpx)
            reaper.JS_LICE_Line(ov.bm, ox1, oy1, ox2, oy1, 0xFFFFFFFF, 0.85, "COPY", false)
            reaper.JS_LICE_Line(ov.bm, ox1, oy2, ox2, oy2, 0xFFFFFFFF, 0.85, "COPY", false)
            reaper.JS_LICE_Line(ov.bm, ox1, oy1, ox1, oy2, 0xFFFFFFFF, 0.85, "COPY", false)
            reaper.JS_LICE_Line(ov.bm, ox2, oy1, ox2, oy2, 0xFFFFFFFF, 0.85, "COPY", false)
            col = (math.floor(reaper.time_precise() / 0.3) % 2 == 0) and 0xFF40C8FF or 0xFFC8F4FF          -- the selection flashes: cyan and pale cyan, so it is not missed inside the white box
        end
        local function seg(x1, y1, x2, y2) reaper.JS_LICE_Line(ov.bm, math.floor(x1), math.floor(y1), math.floor(x2), math.floor(y2), col, a_, "COPY", false) end
        -- the border: dashed while the box can still change by itself (it follows and widens with the curve), solid when it is locked
        local locked = not bv.b.inner and not bv.P and not bv.waiting and not bv.dragging and not bv.sess          -- dashed = edit mode (Edit pressed, or something waits), solid = not
        local function bseg(x1, y1, x2, y2)
            if locked then return seg(x1, y1, x2, y2) end
            local dx, dy = x2 - x1, y2 - y1
            local len = math.sqrt(dx * dx + dy * dy)
            if len < 1 then return end
            local on, off, pos = 6, 4, 0
            while pos < len do
                local e = math.min(len, pos + on)
                seg(x1 + dx * pos / len, y1 + dy * pos / len, x1 + dx * e / len, y1 + dy * e / len)
                pos = e + off
            end
        end
        local px_, py_
        for _, kn in ipairs(g.tk) do
            local x, y = g.px(kn[1]), g.top(kn[1])
            if px_ then bseg(px_, py_, x, y) end
            px_, py_ = x, y
        end
        px_, py_ = nil, nil
        for _, kn in ipairs(g.bk) do
            local x, y = g.px(kn[1]), g.bot(kn[1])
            if px_ then bseg(px_, py_, x, y) end
            px_, py_ = x, y
        end
        bseg(g.x1, g.top(0), g.x1, g.bot(0))
        bseg(g.x2, g.top(1), g.x2, g.bot(1))
        if bv.b.flat then          -- a canvas without a curve: the flat line on the pitch of the note, green while the box can still change, yellow once it is solid
            local waits = bv.P or bv.dragging or bv.waiting or bv.sess
            thick(ov.bm, g.x1, g.cm, g.x2, g.cm, waits and 0xFF40FF70 or 0xFFFFD040)
        end
        local function square(x, y, fill)
            x, y = math.floor(x), math.floor(y)
            reaper.JS_LICE_FillRect(ov.bm, x - 6, y - 6, 13, 13, 0xFF000000, 1, "COPY")
            reaper.JS_LICE_FillRect(ov.bm, x - 5, y - 5, 11, 11, fill, 1, "COPY")
        end
        local editing = bv.P or bv.dragging or bv.waiting or bv.sess          -- edit mode: the handles show; a solid box shows its edge handles only while Ctrl is held (they move only the box)
        if editing or S.bypass then
            seg(g.x1 - 8, g.cm, g.x1, g.cm); seg(g.x2, g.cm, g.x2 + 8, g.cm)
            local hcol = 0xFFE0A800          -- the four box handles have the yellow of the written line
            square(g.x1 - 14, g.cm, hcol); square(g.x2 + 14, g.cm, hcol)
            seg(g.px(0.5), g.top(0.5), g.px(0.5), g.top(0.5) - 8); seg(g.px(0.5), g.bot(0.5), g.px(0.5), g.bot(0.5) + 8)
            square(g.px(0.5), g.top(0.5) - 14, hcol); square(g.px(0.5), g.bot(0.5) + 14, hcol)
        end
        if editing and not bv.b.flat and reaper.JS_LICE_FillCircle then          -- the round shift handle in the middle
            local hx, hy = math.floor(g.px(0.5)), math.floor(g.cm)
            -- small until the pointer is on it (like the red end point), then its full size; full size also while it is dragged
            local big = bv.round_drag or bv.P or (mouse_roll and (mouse_roll.x - hx) ^ 2 + (mouse_roll.y - hy) ^ 2 <= 22 * 22)
            local r1, r2, r3 = 8, 7, 3
            if not big then r1, r2, r3 = 4, 3, 1.5 end
            reaper.JS_LICE_FillCircle(ov.bm, hx, hy, r1, 0xFF000000, 1, "COPY", true)
            reaper.JS_LICE_FillCircle(ov.bm, hx, hy, r2, 0xFFFFFFFF, 1, "COPY", true)
            reaper.JS_LICE_FillCircle(ov.bm, hx, hy, r3, 0xFF000000, 1, "COPY", true)
        end
        if bv.P then
            for _, d in ipairs(bv.P.dots) do          -- the dots sit 14 px outside their line, like the other handles
                local dx, dl = g.px(d.t2), d.side == "t" and g.top(d.t2) or g.bot(d.t2)
                local off = d.side == "t" and -14 or 14
                seg(dx, dl, dx, dl + off / 14 * 8); square(dx, dl + off, 0xFF40C8FF)
            end
        end
    end
    for _, g in ipairs(glide_draw or {}) do          -- Glide: the red line and spots (start = end of the curve, end = movable, ring = start pitch of the next note)
        local base, rh = mapper.y(g.note.pitch), mapper.view.rowHeight
        local x1, y1 = mapper.x(g.sx), C.y_from_value(g.sv, base, rh)
        local x2, y2 = mapper.x(g.gx), C.y_from_value(g.gv, base, rh)
        local xt, yt = mapper.x(g.tx), C.y_from_value(g.tv, base, rh)
        x1, y1, x2, y2 = math.floor(x1), math.floor(y1), math.floor(x2), math.floor(y2)
        local function cpt(u)
            return mapper.x(g.sx + (g.gx - g.sx) * u), C.y_from_value(glide_value(g, u), base, rh)
        end
        do          -- the line (a curve when it has a bend), thin: two pixels
            local n = ((g.bd or 0) ~= 0 or (g.sc or 0) ~= 0) and 24 or 1
            local px, py = x1, y1
            for k = 1, n do
                local qx, qy = cpt(k / n)
                if k == n then qx, qy = x2, y2 end
                qx, qy = math.floor(qx), math.floor(qy)
                reaper.JS_LICE_Line(ov.bm, px, py, qx, qy, 0xFFE53935, 1, "COPY", true)
                reaper.JS_LICE_Line(ov.bm, px, py + 1, qx, qy + 1, 0xFFE53935, 1, "COPY", true)
                px, py = qx, qy
            end
        end
        do          -- ">" at 2/3 of the line: the direction of the glide, and the handle that bends it
            local dx, dy = x2 - x1, y2 - y1
            local len = math.sqrt(dx * dx + dy * dy)
            if len > 30 then
                local ua = g.ua or GLIDE_U
                local ax, ay = cpt(ua - 0.03)
                local bx2, by2 = cpt(ua + 0.03)
                local tx, ty = cpt(ua)
                local ux, uy = bx2 - ax, by2 - ay
                local ul = math.sqrt(ux * ux + uy * uy)
                if ul > 0 then
                    ux, uy = ux / ul, uy / ul
                    for _, sgn in ipairs({ -1, 1 }) do
                        local c, sn = math.cos(0.7), math.sin(0.7) * sgn
                        local bx, by = -(ux * c - uy * sn) * 8, -(ux * sn + uy * c) * 8
                        thick(ov.bm, math.floor(tx), math.floor(ty), math.floor(tx + bx), math.floor(ty + by), 0xFFFFFFFF)
                    end
                end
            end
        end
        if reaper.JS_LICE_FillCircle then
            local function spot(x, y, r, fill)
                x, y = math.floor(x), math.floor(y)
                reaper.JS_LICE_FillCircle(ov.bm, x, y, r + 1, 0xFF000000, 1, "COPY", true)
                reaper.JS_LICE_FillCircle(ov.bm, x, y, r, fill, 1, "COPY", true)
            end
            spot(xt, yt, 4, 0xFFE53935); spot(xt, yt, 2, 0xFF202020)          -- the ring: where the next curve starts
            local function open_spot(x, y, r)          -- an open circle: half the old size, only the outline
                x, y = math.floor(x), math.floor(y)
                if reaper.JS_LICE_Circle then
                    reaper.JS_LICE_Circle(ov.bm, x, y, r, 0xFFE53935, 1, "COPY", true)
                    reaper.JS_LICE_Circle(ov.bm, x, y, r - 1, 0xFFE53935, 1, "COPY", true)
                else spot(x, y, r, 0xFFE53935) end
            end
            open_spot(x1, y1, 2)
            open_spot(x2, y2, 4)
        end
    end
    if btn_font == nil then
        btn_font = false
        pcall(function()
            local f = reaper.JS_LICE_CreateFont()
            local gdi = reaper.JS_GDI_CreateFont(15, 600, 0, false, false, false, "Arial")
            reaper.JS_LICE_SetFontFromGDI(f, gdi, "")
            reaper.JS_LICE_SetFontColor(f, 0xFFFFFFFF)
            btn_font = f
        end)
    end
    if S.yoff > 0 and S.yoff < st.h then          -- nothing of the curves is drawn over the ruler above the notes (his screenshot 17 Dec 2026); the buttons
        reaper.JS_LICE_FillRect(ov.bm, 0, 0, st.w, S.yoff, 0, 1, "COPY")          -- on the roll are drawn after this, so they stay. Offset Y is where the rows start
    end
    for _, bt in ipairs(lane_buttons(st.w)) do          -- the lane buttons (always there)
        local held = (bt.cmd == "lane_chan" and S.ch_list ~= nil) or (bt.cmd == "lane_peek" and S.peek)
        reaper.JS_LICE_FillRect(ov.bm, bt.x, bt.y, bt.w, bt.h, held and 0xFFFFD040 or 0xFF8C8C8C, 1, "COPY")
        reaper.JS_LICE_FillRect(ov.bm, bt.x + 1, bt.y + 1, bt.w - 2, bt.h - 2, held and 0xFF5A4A10 or 0xFF2B2B2B, 1, "COPY")
        if btn_font then pcall(reaper.JS_LICE_DrawText, ov.bm, btn_font, bt.label, #bt.label, bt.x + 5, bt.y + 3, bt.x + bt.w, bt.y + bt.h) end
    end
    if S.ch_list and btn_font then          -- Ch? held: the channel number under every selected note, yellow on a dark plate
        local rh = mapper.view.rowHeight
        reaper.JS_LICE_SetFontColor(btn_font, 0xFFFFD040)
        for _, n in ipairs(S.ch_list) do
            local x, y = math.floor(mapper.x(n.s)), math.floor(mapper.y(n.pitch) + rh / 2 + 2)
            if x > -40 and x < st.w and y > -20 and y < st.h then
                local txt = "ch " .. (n.ch + 1)
                reaper.JS_LICE_FillRect(ov.bm, x, y, 8 * #txt + 6, 18, 0xFF202020, 0.85, "COPY")
                pcall(reaper.JS_LICE_DrawText, ov.bm, btn_font, txt, #txt, x + 3, y + 1, x + 8 * #txt + 6, y + 18)
            end
        end
        reaper.JS_LICE_SetFontColor(btn_font, 0xFFFFFFFF)
    end
    if edge_snap_x then reaper.JS_LICE_Line(ov.bm, math.floor(edge_snap_x), 0, math.floor(edge_snap_x), st.h, 0xFFE03030, 0.7, "COPY", true) end
    if endpt_view then          -- the red end point on the right edge of the box; the pitch lines of the other notes only while it is dragged
        local ex, ey = math.floor(endpt_view.x), math.floor(endpt_view.y)
        for _, l in ipairs(endpt_view.lines or {}) do          -- only while the dot is exactly on a pitch (a note's pitch or a whole semitone): a guide
            local ly = math.floor(l.y)
            for dy = 0, 1 do reaper.JS_LICE_Line(ov.bm, 0, ly + dy, st.w, ly + dy, 0xFFFF2020, 1, "COPY", true) end
        end
        if reaper.JS_LICE_FillCircle then
            if endpt_view.linked then reaper.JS_LICE_FillCircle(ov.bm, ex, ey, endpt_view.big and 10 or 7, 0xFF40C8FF, 1, "COPY", true) end          -- a cyan ring: this end is connected to a note
            reaper.JS_LICE_FillCircle(ov.bm, ex, ey, endpt_view.big and 6.5 or 3.5, 0xFFFFFFFF, 1, "COPY", true)
            reaper.JS_LICE_FillCircle(ov.bm, ex, ey, endpt_view.big and 5 or 2.5, (conn and math.floor(reaper.time_precise() / 0.3) % 2 == 1) and 0xFFFFFFFF or 0xFFE03030, 1, "COPY", true)          -- flashing while a connection waits for its note
        else
            reaper.JS_LICE_FillRect(ov.bm, ex - 2, ey - 2, 5, 5, 0xFFE03030, 1, "COPY")
        end
    end
    if box_view then
        S.last_buttons = {}
        for _, bt in ipairs(box_buttons(mapper, box_view.b, box_view.P, st.w, box_view.waiting)) do
            S.last_buttons[bt.label] = bt.x + bt.w / 2          -- (the tests click the buttons where they are)
            reaper.JS_LICE_FillRect(ov.bm, bt.x, bt.y, bt.w, bt.h, 0xFFFFFFFF, 1, "COPY")
            local blink = (math.floor(reaper.time_precise() / 0.3) % 2 == 0) and 0xFF4CD964 or 0xFF2E7D32
            local fill = 0xFF333333
            if S.tool ~= 6 then
                if bt.cmd == "edit_box" then fill = S.in_edit and (S.edit_changed and 0xFF2E7D32 or blink) or 0xFF333333          -- Edit blinks while you are in edit mode and nothing has changed yet
                elseif bt.cmd == "apply_box" then fill = S.edit_changed and blink or (S.in_edit and 0xFF2E7D32 or 0xFF1F1F1F) end          -- Apply blinks once something has changed; dim before edit mode
            elseif bt.cmd == "apply_box" then fill = blink end
            if bt.cmd == "cancel_box" then fill = 0xFF8E2B2B end
            reaper.JS_LICE_FillRect(ov.bm, bt.x + 1, bt.y + 1, bt.w - 2, bt.h - 2, fill, 1, "COPY")
            if btn_font then pcall(reaper.JS_LICE_DrawText, ov.bm, btn_font, bt.label, #bt.label, bt.x + 6, bt.y + 3, bt.x + bt.w, bt.y + bt.h) end
        end
    end
    do          -- nothing is drawn over the CC lanes under the notes (his screenshot 16 Dec 2026: connections spilled into the Pitch lane): the lanes'
                -- heights come from the take (VELLANE lines; each height includes its divider), so the note area ends st.h - their sum
        local lh = mapper.view and mapper.view.lanesHeight or 0
        if lh > 0 and lh < st.h then reaper.JS_LICE_FillRect(ov.bm, 0, st.h - lh, st.w, lh, 0, 1, "COPY") end
    end
    reaper.JS_Composite(st.roll, 0, 0, st.w, st.h, ov.bm, 0, 0, st.w, st.h, true)
    reaper.JS_Window_InvalidateRect(st.roll, 0, 0, st.w, st.h, false)
    local v = mapper.view          -- the roll scrolled or zoomed: repaint at once, not at REAPER's next paint (17 Dec 2026: the curves lagged behind the notes)
    local vsig = string.format("%s %s %s %s %d %d", v.left, v.zoom, v.topPitch, v.rowHeight, st.w, st.h)
    local moved = vsig ~= S.last_vsig
    S.last_vsig = vsig
    if (moved or (box_view and (box_view.waiting or box_view.P or box_view.b.inner or conn))) and reaper.JS_Window_Update then reaper.JS_Window_Update(st.roll) end          -- (and the flashing Apply button must repaint also while the mouse rests)
end

-- ---------- snapping to the corners of the notes ----------
-- Every note offers two corners: its start and its end, at its own pitch. A point you draw (or a handle you drag) that comes within the snap
-- distance of a corner jumps onto it, so a curve can end exactly on the pitch of any note in the take at the time that note starts.
local snap_hit = nil          -- the corner the last point snapped to
local function snap_point(mapper, x, y)
    snap_hit = nil
    if not S.snap or S.snap_r <= 0 then return x, y end
    local best, bd = nil, S.snap_r * S.snap_r
    for _, n in ipairs(cache.notes) do
        local ty = mapper.y(n.pitch)
        for k = 1, 2 do
            local tx = mapper.x(k == 1 and n.s or n.e)
            local d = (tx - x) ^ 2 + (ty - y) ^ 2
            if d <= bd then bd, best = d, { x = tx, y = ty } end
        end
    end
    snap_hit = best
    if best then return best.x, best.y end
    return x, y
end
-- the corners close to the mouse, drawn as dots (at most 30)
local function snap_dots(mapper, x, y, radius)
    local out = {}
    if not S.snap then return out end
    for _, n in ipairs(cache.notes) do
        local ty = mapper.y(n.pitch)
        if math.abs(ty - y) <= radius then
            for k = 1, 2 do
                local tx = mapper.x(k == 1 and n.s or n.e)
                if math.abs(tx - x) <= radius and #out < 30 then out[#out + 1] = { x = tx, y = ty } end
            end
        end
    end
    return out
end

-- ---------- Points tool (formerly Smooth): handles ----------
active = nil          -- { take, note, ctl }: the note whose handles are shown (declared near pend and pstroke)
local last_press = nil
local function ctl_key(take, note, lo, hi)          -- the stored handles: of the whole note, or of a stretch of it (the white box)
    local k = note.s .. ":" .. note.pitch
    if lo and (lo ~= note.s or hi ~= note.e) then k = k .. ":" .. lo .. ":" .. hi end
    return k
end
local function refind(take, note)
    local _, nn = reaper.MIDI_CountEvts(take)
    for i = 0, nn - 1 do
        local n = note_info(take, i)
        if n and n.s == note.s and n.pitch == note.pitch then return n end
    end
end
-- The handles cover the white box (the universe of the edits): lo..hi, by default the note; the stored handles are only for the whole note.
local function activate(take, note, lo, hi)
    refresh_cache(take)
    lo, hi = lo or note.s, hi or note.e
    local whole = lo == note.s and hi == note.e
    local mem = pers_load(take).ctl[ctl_key(take, note, lo, hi)]
    local ctl
    if mem and mem.hash == hashstr(C.serialize(note_bends(take, note, note.ch))) then
        ctl = C.copy_ctl(mem.ctl)
    else
        ctl = C.ctl_from_curve(C.curve_points(cache.ev[note.ch] or {}, lo, hi, 0), lo, hi, nil, 1)          -- every point that matters (1 unit = a tiny fraction of a cent)
    end
    active = { take = take, note = note, ctl = ctl, lo = lo, hi = hi }
    S.reduce = 0
end
local function ctl_events(note, ctl)
    return C.bends_to_events(C.ctl_sample(ctl, not S.straight, 16), active.lo, active.hi, 4, 15)
end
local function handle_xy(mapper, note, h)
    return mapper.x(active.lo + h.f * (active.hi - active.lo)), C.y_from_value(h.value, mapper.y(note.pitch), mapper.view.rowHeight)
end
local function f_at(mapper, note, x) return (mapper.ppq(x) - active.lo) / (active.hi - active.lo) end

local function commit_ctl(take)
    if active then active.reduced, active.base, active.red, active.pre = false, nil, 0, nil; S.reduce = 0 end
    local n = refind(take, active.note)
    if not n then S.status = "note not found"; return end
    local events          -- the white box is the universe of the edit: handles over a stretch only change that stretch
    if active.drawn or (active.lo == n.s and active.hi == n.e) then events = limited(take, n, ctl_events(n, active.ctl), active.drawn)
    else events = limited(take, n, ctl_events(n, active.ctl), { active.lo, active.hi }, true) end
    if not events then S.status = S.lim_note or "nothing to change here"; return end
    local ch = write_curve(take, n, events, "smooth curve")
    if not ch then S.status = S.refused_msg(); return end
    written = { note = n, events = written_events(take, n, ch, events[1] and events[1].ppq), t = reaper.time_precise(), hash = cache.hash }
    local moved = { s = n.s, e = n.e, pitch = n.pitch, ch = ch }
    pers_set(take, "ctl", ctl_key(take, n, active.lo, active.hi), { ctl = C.copy_ctl(active.ctl), hash = hashstr(C.serialize(note_bends(take, moved, ch))) })
    local old = n.ch
    n.ch = ch
    active.note = n
    if time_range(take, n) or (S.bypass and active.drawn) then pers_set(take, "ctl", ctl_key(take, n, active.lo, active.hi), nil); activate(take, n, active.lo, active.hi) end   -- only part was changed: rebuild the handles from the MIDI
    S.status = string.format("smooth: %d handles, %d bends; channel %d -> %d%s", #active.ctl, #events, old + 1, ch + 1, ch ~= old and " (moved)" or "")
end

-- the preview of the thinned handles (also after an edit of one of them): not written until Apply
local function reduce_preview(take)
    local n = refind(take, active.note)
    active.pre = n and { note = n, events = limited(take, n, ctl_events(n, active.ctl), { active.lo, active.hi }, true) or {} } or nil
    S.status = string.format("%d points left: Apply to write, Cancel to go back", #active.ctl)
end
-- the Reduce slider: thin the handles of the box; the result waits for Apply (it is previewed, not written)
local function reduce_step(take)
    if not (active and active.take == take) then return end
    if S.reduce == (active.red or 0) then return end
    if (active.red or 0) == 0 or not active.base then active.base = C.copy_ctl(active.ctl) end
    active.ctl = C.ctl_reduce(active.base, S.reduce)
    active.red = S.reduce
    active.reduced = S.reduce > 0
    if not active.reduced then active.base, active.pre = nil, nil; return end
    reduce_preview(take)
end
local function reduce_cancel()
    if active and active.reduced and active.base then active.ctl = active.base end
    if active then active.reduced, active.base, active.red, active.pre = false, nil, 0, nil end
    S.reduce = 0
end

local function smooth_press(st, mapper, rx, ry, alt, ctrl)
    -- 17 Dec 2026 (his decisions): Shift+Ctrl+Win click on the curve adds a handle (the double-click is gone: REAPER inserted a note with it), and the
    -- handles belong to edit mode: outside it a press on a handle or on the curve does nothing ('press Edit first'). Every change is a step of the edit session.
    local smooth = not S.straight
    local editing = S.in_edit or S.test_handles
    local function refuse() S.status = "press Edit first: the handles work in edit mode"; return { tool = 4, kind = "none", pts = {} } end
    if active and active.take == st.take then
        local n, ctl = active.note, active.ctl
        for i, h in ipairs(ctl) do
            local hx, hy = handle_xy(mapper, n, h)
            if (rx - hx) ^ 2 + (ry - hy) ^ 2 <= 81 then
                if not editing then return refuse() end
                if alt then
                    if C.delete_handle(ctl, i) then S.status = "handle deleted"; return { tool = 4, kind = "commit", pts = {}, label = "handle deleted" } end
                    S.status = "the end handles cannot be deleted"
                    return { tool = 4, kind = "none", pts = {} }
                end
                return { tool = 4, kind = "handle", i = i, x0 = rx, y0 = ry, dirty = false, pts = {}, label = "handle moved" }
            end
        end
        local f = f_at(mapper, n, rx)
        if f >= 0 and f <= 1 then
            local cy = C.y_from_value(C.ctl_value(ctl, f, smooth), mapper.y(n.pitch), mapper.view.rowHeight)
            if math.abs(ry - cy) <= 7 and editing then          -- (outside edit mode a press on the curve starts a stroke, as everywhere else)
                if ctrl then
                    local i = C.add_handle(ctl, f, smooth)
                    if i then S.status = "handle added: drag it, or let go"; return { tool = 4, kind = "handle", i = i, x0 = rx, y0 = ry, dirty = true, pts = {}, label = "handle added" } end
                else
                    for i = 1, #ctl - 1 do
                        if f <= ctl[i + 1].f then
                            return { tool = 4, kind = "shape", i = i, x0 = rx, y0 = ry, base = ctl[i].shape, dirty = false, pts = {}, label = "segment shape" }
                        end
                    end
                end
            end
        end
    end
    local note = pick_note(st.take, mapper, rx, ry)
    if not note then return nil end
    if not (active and active.take == st.take and active.note.s == note.s and active.note.pitch == note.pitch) then activate(st.take, note) end
    S.status = string.format("handles of note %d (pitch %d)", note.idx, note.pitch)
    local sx, sy = snap_point(mapper, rx, ry)
    return { tool = 4, kind = "draw", pts = { { x = sx, y = sy } }, x0 = rx, y0 = ry, label = "points: draw" }
end

-- returns the preview curve while dragging
local function smooth_drag(st, mapper, rx, ry)
    local sk = stroke
    local n, ctl = active.note, active.ctl
    local rh = mapper.view.rowHeight
    if sk.kind == "draw" then
        local last = sk.pts[#sk.pts]
        local sx, sy = snap_point(mapper, rx, ry)
        if math.abs(last.x - sx) >= 1 or math.abs(last.y - sy) >= 1 then sk.pts[#sk.pts + 1] = { x = sx, y = sy } end
        return nil
    elseif sk.kind == "handle" then
        if sk.dirty or math.abs(rx - sk.x0) > 2 or math.abs(ry - sk.y0) > 2 then
            sk.dirty = true
            local sx, sy = snap_point(mapper, rx, ry)
            if sk.i == #ctl then          -- the end handle is the red end point: it snaps to the pitch of another note
                local v, line = snap_pitch(st.take, mapper, n, ry)
                sk.snap_y = line and line.y or nil
                if line then sy = line.y; S.status = "end point: on a pitch" end
            end
            C.move_handle(ctl, sk.i, f_at(mapper, n, sx), C.value_from_y(sy, mapper.y(n.pitch), rh))
        end
    elseif sk.kind == "shape" then
        if sk.dirty or math.abs(ry - sk.y0) > 2 then
            sk.dirty = true
            -- the bow is a half sine, so a drag at u along the segment needs 1/sin(pi u) times as much bow to follow the mouse there
            local a_, b_ = ctl[sk.i], ctl[sk.i + 1]
            local u = (f_at(mapper, n, sk.x0) - a_.f) / (b_.f - a_.f)
            C.set_shape(ctl, sk.i, sk.base, (sk.y0 - ry) / rh / C.RANGE * 8192 / math.max(0.25, math.sin(math.pi * u)))
        end
    else
        return nil
    end
    if active.lo == n.s and active.hi == n.e then return { note = n, events = limited(st.take, n, ctl_events(n, ctl)) or {} } end
    return { note = n, events = limited(st.take, n, ctl_events(n, ctl), { active.lo, active.hi }, true) or {} }
end

local function smooth_release(st, mapper)
    local sk = stroke
    if not active then return end
    if sk.kind == "draw" then
        if #sk.pts >= 4 and (math.abs(sk.pts[#sk.pts].x - sk.x0) > 6 or math.abs(sk.pts[#sk.pts].y - sk.y0) > 6) then
            local n = active.note
            local bends = C.stroke_to_bends(sk.pts, mapper.x(active.lo), mapper.x(active.hi), mapper.y(n.pitch), mapper.view.rowHeight)
            local pts = {}
            for i, b in ipairs(bends) do pts[i] = { ppq = active.lo + b.f * (active.hi - active.lo), value = b.value } end
            active.ctl = C.ctl_from_curve(pts, active.lo, active.hi, 12)
            local x1, x2 = math.huge, -math.huge
            for _, p in ipairs(sk.pts) do x1 = math.min(x1, p.x); x2 = math.max(x2, p.x) end
            active.drawn = { mapper.ppq(x1), mapper.ppq(x2) }
            if not S.test_handles then S.sess_begin(st.take) end          -- (a Points stroke starts edit mode by itself, like a Freehand stroke)
            commit_ctl(st.take)
            active.drawn = nil
            if S.sess then S.sess_touch(active and active.note); S.sess_push(st.take, sk.label or "points: draw") end
        end
    elseif sk.kind == "commit" or sk.dirty then
        if active.reduced then reduce_preview(st.take)          -- thinned handles wait for Apply: an edit changes the preview, the slider keeps its value
        else
            if not S.test_handles then S.sess_begin(st.take) end
            commit_ctl(st.take)
            if S.sess and active then S.sess_touch(active.note); S.sess_push(st.take, sk.label or "points") end
        end
    end
end

-- the events for a Freehand stroke, smoothed by the slider
-- Alt held while drawing smooths just those stretches (by the slider; at 0 %, 50 %); no Alt = the slider smooths the whole stroke
local function freehand_events(pts, n, mapper, view)
    local any_alt = false
    for _, p in ipairs(pts) do if p.alt then any_alt = true break end end
    local amount = S.smooth_amt
    if any_alt and amount <= 0 then amount = 50 end
    local bends = C.stroke_to_bends(pts, mapper.x(n.s), mapper.x(n.e), mapper.y(n.pitch), view.rowHeight, amount / 100, any_alt, true)
    return C.bends_to_events(bends, n.s, n.e, S.min_ticks, nil, true)
end

-- ---------- the loop ----------
local toggle_was = false
local cross_cursor = nil          -- the crosshair cursor (loaded once; false when it cannot be loaded)
-- ---------- the run-up of the first note of an item ----------
-- A bend that gets its value one tick before the note cannot do that for a note at the very start of its MIDI item (nothing exists before tick 0). While
-- MPEcreator is on and such a note is selected, the item is made one tick longer on the left and every event moves one tick later inside it, so the notes
-- stay where they were in the project and the note gets its tick of run-up. Once per item and session (Undo takes it back and it is not repeated).
local runup_done = {}
local function maybe_runup(take)
    local item = reaper.GetMediaItemTake_Item and reaper.GetMediaItemTake_Item(take)
    if not S.runup or not item or runup_done[item] then return end
    local sn = sel_note(take)
    if not sn or sn.s >= 1 then return end
    local function iv(k) return reaper.GetMediaItemInfo_Value(item, k) end
    if (math.floor(iv("C_LOCK")) & 1) == 1 or iv("B_LOOPSRC") ~= 0 then return end          -- locked or looped: left alone
    if reaper.GetMediaItemTakeInfo_Value and (reaper.GetMediaItemTakeInfo_Value(take, "D_STARTOFFS") ~= 0 or reaper.GetMediaItemTakeInfo_Value(take, "D_PLAYRATE") ~= 1) then return end
    runup_done[item] = true          -- tried: not again, whatever the result
    local pos, len = iv("D_POSITION"), iv("D_LENGTH")
    local dt = reaper.MIDI_GetProjTimeFromPPQPos(take, 1) - reaper.MIDI_GetProjTimeFromPPQPos(take, 0)
    if not (dt > 0 and dt < 0.1) then return end
    local ok, buf = reaper.MIDI_GetAllEvts(take, "")
    if not ok or not buf or #buf < 12 then return end
    local off0 = string.unpack("<i4", buf, 1)
    reaper.Undo_BeginBlock2(0)
    reaper.MIDI_SetAllEvts(take, string.pack("<i4", off0 + 1) .. buf:sub(5))
    reaper.SetMediaItemInfo_Value(item, "D_POSITION", pos - dt)
    reaper.SetMediaItemInfo_Value(item, "D_LENGTH", len + dt)
    reaper.MIDI_Sort(take)
    local n2 = sel_note(take)
    if n2 and n2.s == sn.s + 1 then
        reaper.UpdateItemInProject(item)
        reaper.Undo_EndBlock2(0, "MPEcreator: item one tick longer on the left (run-up of the first note)", -1)
        S.status = "first note at the item start: the item now starts one tick earlier, so its bend has a tick of run-up"
    else
        reaper.MIDI_SetAllEvts(take, buf)          -- not as expected: put it back
        reaper.SetMediaItemInfo_Value(item, "D_POSITION", pos); reaper.SetMediaItemInfo_Value(item, "D_LENGTH", len)
        reaper.Undo_EndBlock2(0, "MPEcreator: nothing written", -1)
        S.status = "first note at the item start: extending the item did not work, put back"
    end
end
local function frame()
    local st = editor_state()
    if st and S.sess_past and not S.sess then S.past_check(st.take) end          -- the history after Apply goes when the take is changed from outside
    if st and not stroke and (reaper.JS_Mouse_GetState(1) & 1) == 0 and reaper.GetPlayState() == 0 then S.tidy_channels(st.take) end          -- before the resets: a hand-moved note takes its reset along
    if st and not stroke and (reaper.JS_Mouse_GetState(1) & 1) == 0 then reconcile_resets(st.take) end
    if not (S.enabled and st) then
        if ov.bm then remove_overlay() end
        stroke = nil
        S.status = st and "off" or "waiting for a MIDI editor"
        return
    end
    if S.status == "waiting for a MIDI editor" or S.status == "off" then S.status = "" end          -- (an old message: the editor is there now)
    local view = take_view(st.take)
    if not view then S.status = "cannot read the editor view"; return end
    S.tb = view.timebase
    C.RANGE = S.range
    local mapper = C.new_mapper(view, S.xoff, S.yoff, conv_for(st.take))
    local mx, my = reaper.GetMousePosition()
    local rx, ry = mx - st.l, my - st.t
    local inside = rx >= 0 and ry >= 0 and rx < st.w and ry < st.h
    local state = reaper.JS_Mouse_GetState(1 | 4 | 16 | 8 | 32)
    S.keys = state
    -- The F-key gesture (S.mod == 4): hold the chosen F-key and press the left button. One key is the base, so Ctrl (the box), Alt (the opposite)
    -- and Shift (+ F-key + click shows or hides the box) all stay free. Meant for Windows and macOS, where the Win key is not free.
    local fdown = false
    if S.mod == 4 and reaper.JS_VKeys_GetState then
        local ks = reaper.JS_VKeys_GetState(reaper.time_precise())
        fdown = ks and ks:byte(0x6F + S.fkey) ~= nil and ks:byte(0x6F + S.fkey) ~= 0 or false
    end
    S.fkey_down = fdown
    local want = (S.mod == 4) and 1 or (S.mod == 3) and (1 | 8 | 32) or (S.mod == 2) and (1 | 32) or (1 | 4 | 16)
    local mask = 1 | 4 | 16 | 8 | 32
    if S.mod ~= 1 then mask = mask & ~4 end                 -- with Win / Shift+Win, Ctrl may be added: it ignores the time selection
    if S.mod == 4 then mask = 1 | 8 | 32 end                -- F-key: Shift and Win must not be held (Shift + F-key + click is the box toggle)
    if S.mod ~= 1 then mask = mask & ~16 end  -- Points: Alt-click deletes a handle; Freehand: Alt held while drawing = smooth that stretch
    local gesture = (state & mask) == want and (S.mod ~= 4 or fdown)
    if S.mod == 1 then          -- Ctrl+Alt base (17 Dec 2026 fix): Ctrl and Alt are the base, so Shift takes the role of Alt (the opposite) and Win
        -- the role of Ctrl (the box). Before, Shift or Win switched the gesture off, the Ctrl and Alt gestures were missing and in Points every
        -- press on a handle deleted it (the Alt bit is always on with this base).
        gesture = (state & (1 | 4 | 16)) == (1 | 4 | 16)
        state = (state & 1) | ((state & 8) ~= 0 and 16 or 0) | ((state & 32) ~= 0 and 4 or 0)
    end
    local live_bypass = (state & 4) ~= 0
    if stroke and stroke.bypass ~= nil then S.bypass = stroke.bypass else S.bypass = live_bypass end
    if gesture and inside and S.enabled and reaper.JS_Mouse_SetCursor and reaper.JS_Mouse_LoadCursor then          -- a crosshair while the gesture is held over the roll
        if cross_cursor == nil then
            local okc, cur = pcall(reaper.JS_Mouse_LoadCursor, 32515)          -- IDC_CROSS
            cross_cursor = (okc and cur) or false
        end
        if cross_cursor then pcall(reaper.JS_Mouse_SetCursor, cross_cursor) end
    end
    -- the box of the selected note is always there (his decision 12 Dec 2026; the Win+Alt toggle and its Settings checkbox are gone)
    local tg = (S.mod == 3 and (state & (1 | 4 | 8 | 16 | 32)) == (1 | 16 | 32)) or (S.mod == 4 and fdown and (state & (1 | 4 | 8 | 16 | 32)) == (1 | 8))
    S.show_box = true
    toggle_was = tg
    if S.enabled and not stroke and not pend and not pstroke and not paste then maybe_runup(st.take) end
    do          -- a Shift+Win+Alt click on the destination of the selected note's connection detaches it (REAPER selects the clicked note first)
        local cs = S.enabled and sel_note(st.take)
        if cs then
            if last_sel and last_sel.take == st.take and (last_sel.note.s ~= cs.s or last_sel.note.pitch ~= cs.pitch) and (state & 16) ~= 0 and S.tool == 1 and not conn then
                local pl = pers_load(st.take)
                local lk = pl.link[last_sel.note.s .. ":" .. last_sel.note.pitch]
                if lk and lk.s == cs.s and lk.p == cs.pitch then
                    pers_set(st.take, "link", last_sel.note.s .. ":" .. last_sel.note.pitch, nil)
                    select_only(st.take, last_sel.note.s, last_sel.note.pitch)
                    sel_fix = { take = st.take, s = last_sel.note.s, pitch = last_sel.note.pitch, t_end = reaper.time_precise() + 1.0 }
                    detach_press = true
                    S.status = "connection detached: the curve stays as it is"
                    cs = last_sel.note
                end
            end
            last_sel = { take = st.take, note = cs }
        end
    end
    local has_sel_ = sel_note(st.take) ~= nil
    local lost_sel_ = S.had_sel and not has_sel_
    S.had_sel = has_sel_
    local on_other_ = false
    if lost_sel_ and last_sel then          -- a press on another note is a new selection (REAPER may deselect before it selects): leave it alone
        local pn = pick_note(st.take, mapper, rx, ry)
        on_other_ = pn ~= nil and not (pn.s == last_sel.note.s and pn.pitch == last_sel.note.pitch)
    end
    if gesture then S.gesture_t = reaper.time_precise() end          -- (REAPER may deselect on the release of the click, when the gesture is already up)
    local recent_ = gesture or (S.gesture_t and reaper.time_precise() - S.gesture_t < 0.4)
    if S.enabled and S.in_edit and recent_ and lost_sel_ and not on_other_ and last_sel and last_sel.take == st.take and S.tool ~= 6 then
        -- (17 Dec 2026, his report) in edit mode a gesture press beside the note (a Points handle or a box handle above or below it, e.g. Shift+Win+Alt
        -- to delete a handle) made REAPER deselect the note: the white box, the handles and edit mode were gone. The note is selected again at once
        -- and for a moment after (REAPER may deselect on the release too).
        select_only(st.take, last_sel.note.s, last_sel.note.pitch)
        sel_fix = { take = st.take, s = last_sel.note.s, pitch = last_sel.note.pitch, t_end = reaper.time_precise() + 0.5 }
        S.had_sel = true
    end
    if sel_fix then
        if sel_fix.take ~= st.take or reaper.time_precise() > sel_fix.t_end then sel_fix = nil
        else
            local sn = sel_note(st.take)
            if not (sn and sn.s == sel_fix.s and sn.pitch == sel_fix.pitch) then
                select_only(st.take, sel_fix.s, sel_fix.pitch)
            end
        end
    end
    do          -- the channel check: a newly selected single note gets a channel of its own (member channel 2-16) before anything is drawn on it.
        -- The same for Freehand, Points and Connect notes: every mode writes pitch bends on the note's channel. Not while something of another
        -- note waits (it is applied first) or a stroke is on; a note that was checked once is not checked again until it is deselected (so REAPER's
        -- Undo of the move stays undone).
        local cs = S.enabled and sel_note(st.take)
        if not cs then S.chk_key = nil
        else
            local key = bkey(st.take, cs)
            local other = (pend and pend.key ~= key) or (pstroke and pstroke.key ~= key) or paste or glide or stroke or conn or sel_fix
            if S.chk_key ~= key and not other then
                S.chk_key = key
                S.refuse_why = nil
                local to = choose_channel(st.take, cs)
                if to and to ~= cs.ch then
                    local why = cs.ch == 0 and "channel 1 is the manager channel" or "another note overlaps it on that channel"
                    local moved = S.move_notes(st.take, { { note = cs, to = to } }, string.format("MPEcreator: note to channel %d", to + 1))
                    refresh_cache(st.take)
                    if moved < 0 then S.status = "the note could not be moved to another channel (the take was left as it was)"
                    else
                        S.status = string.format("note moved from channel %d to channel %d (%s)", cs.ch + 1, to + 1, why)
                        if S.sess and S.sess.take == st.take then S.sess_push(st.take, string.format("channel %d -> %d", cs.ch + 1, to + 1))
                        else S.past_push(st.take, string.format("channel %d -> %d", cs.ch + 1, to + 1)) end
                    end
                elseif not to then
                    S.status = "this note has no channel of its own: " .. (S.refuse_why or "all member channels are in use")
                end
            end
        end
    end
    if conn then
        local sn = S.enabled and sel_note(st.take)
        if sn and S.tool == 1 and bkey(st.take, sn) ~= conn.key and (state & 16) ~= 0 and not conn.dest then
            -- REAPER selects a clicked note by itself, before this script sees the click: with Alt held that is the destination of the connection
            conn.dest = sn
            select_only(st.take, conn.note.s, conn.note.pitch)          -- the source note is the selected one again, at once
            sn = sel_note(st.take)
        end
        if not sn or bkey(st.take, sn) ~= conn.key or S.tool ~= 1 then conn = nil end
    end
    if isel then          -- the selection ends when another note (or none) is selected, or the tool is off
        local sn = S.enabled and sel_note(st.take)
        if not sn or bkey(st.take, sn) ~= isel.key then end_isel() end
    end
    local cur_box = S.show_box and get_box(st.take) or nil
    if S.tool == 6 and S.enabled then          -- Glide: no white box, but the Apply / Cancel buttons need a place: the first selected note
        local gn = glide_notes(st.take)
        cur_box = gn[1] and box_for(st.take, gn[1]) or nil
    end
    if S.reedit then          -- a selection was made or moved in edit mode: edit mode goes on, now on the selection
        if cur_box and S.tool ~= 6 then
            S.reedit = nil
            if not pend then pend = new_pend(st.take, cur_box); S.put_dots(pend) end
        elseif reaper.time_precise() > (S.reedit_until or 0) then S.reedit = nil; S.keep_dots = nil end          -- (still no note: wait a moment for the new selection)
    end
    if S.tool == 4 and active and cur_box and active.note.s == cur_box.note.s and active.note.pitch == cur_box.note.pitch then active.from_sel = true end
    if S.tool == 4 and active and active.from_sel and not cur_box and not stroke and not active.reduced then active = nil end          -- (17 Dec 2026, his report) no note selected: no
    -- handles either; before, the handles of the last note stayed on the roll and could still be moved while its white box was gone
    if S.tool == 4 and S.enabled and cur_box and not stroke and not cur_box.flat then
        local same_note = active and active.take == st.take and active.note.s == cur_box.note.s and active.note.pitch == cur_box.note.pitch
        local same_range = same_note and active.lo == cur_box.lo and active.hi == cur_box.hi
        -- Points mode: the curve inside the box of the selected note turns into handles at once (a note picked by hand with a click stays)
        local just_switched = S.tool_prev ~= 4
        -- (17 Dec 2026, his report) the handles are a view of the pitch bends in the MIDI, which are the truth: they are built again when you come
        -- back to Points and whenever the MIDI changed (Connect notes, Freehand, REAPER's Undo). After a Points edit of its own the handles stored
        -- with the curve come back exactly (activate uses them when the bends match).
        local changed = same_range and active.mhash ~= cache.hash and not active.reduced
        if (not same_range and (just_switched or not active or active.take ~= st.take or active.auto or same_note)) or (same_range and just_switched) or changed then
            activate(st.take, cur_box.note, cur_box.lo, cur_box.hi)
            active.auto = true
            active.mhash = cache.hash
        end
    end
    if paste and ((paste.hash ~= cache.hash and not stroke) or S.tool == 6) then paste = nil end          -- the MIDI changed (or Connect notes opened): the paste stays as it is
    if S.tool_prev == 6 and S.tool ~= 6 then S.gsess = nil end
    if S.tool_prev == 6 and S.tool ~= 6 and glide then if glide.ac and glide.written then S.rs.write_item(st.take, glide) end; glide = nil; S.status = "the glide was applied (you left Connect notes)" end          -- a waiting glide stays in the take
    if S.tool_prev == 1 and S.tool ~= 1 and pstroke and not stroke then apply_stroke(st.take) end          -- a waiting Freehand stroke or import: applied
    S.tool_prev = S.tool
    if S.tool == 4 and not stroke then reduce_step(st.take) end

    do          -- is a raw Freehand stroke kept for the selected note?
        local key = tostring(cache.hash) .. ":" .. S.range
        local sn = sel_note(st.take)
        if sn then
            key = key .. ":" .. sn.s .. ":" .. sn.pitch
            if S.raw_key ~= key then S.raw_key = key; S.raw_state = raw_for(st.take, sn) and "raw stroke kept" or "no raw stroke kept" end
        else S.raw_key = nil; S.raw_state = "" end
    end
    -- another note is selected while an edit with changes waits (in edit mode): that edit is applied, and edit mode goes on with the new note
    if pend and cur_box and (not stroke or stroke.kind == "none") and pend.key ~= bkey(st.take, cur_box.note) and pend.hash == cache.hash and S.pend_changed(pend) then
        S.sess_flush(st.take)
        S.reedit = true; S.reedit_until = reaper.time_precise() + 1.5
        S.status = "the step was kept; edit mode goes on with the newly selected note"
    end
    if pstroke and cur_box and (not stroke or stroke.kind == "none") and pstroke.key ~= bkey(st.take, cur_box.note) and pstroke.hash == cache.hash then
        S.sess_flush(st.take)
        S.reedit = true; S.reedit_until = reaper.time_precise() + 1.5
        S.status = "the step was kept; edit mode goes on with the newly selected note"
    end
    if pend and (not cur_box or pend.key ~= bkey(st.take, cur_box.note) or (pend.hash ~= cache.hash and not stroke)) then
        local carry = (not cur_box or pend.key ~= bkey(st.take, cur_box.note)) and not S.pend_changed(pend)          -- (no note for a moment: REAPER may deselect before it selects)
        pend = nil
        if carry then S.reedit = true; S.reedit_until = reaper.time_precise() + 1.5; S.status = "edit mode goes on with the newly selected note"          -- (nothing had changed: Edit, Copy, select another note, Paste)
        else S.status = "box edit dropped (the note or its MIDI changed)" end
    end
    if pend and cur_box and pend.b then cur_box = pend.b end          -- while an edit waits, the box is the one the edit started from
    if pstroke and (not cur_box or pstroke.key ~= bkey(st.take, cur_box.note) or (pstroke.hash ~= cache.hash and not stroke)) then
        pstroke = nil
        S.status = "the waiting stroke was dropped (the note or its MIDI changed)"
    end
    if glide_req then
        glide_req = false
        if not stroke then
            local gnotes = glide_notes(st.take)
            local items, why
            if glide then items = glide.items else items, why = glide_items(st.take, gnotes) end
            if not items then S.status = why or "Connect!: nothing to connect"
            else
                refresh_cache(st.take)
                if not glide then glide = { items = items, key = glide_sig(gnotes), hash = cache.hash } end
                for _, it in ipairs(items) do it.touched = true; it.gv = it.tv end          -- every end spot onto the next note's pitch
                local okg = glide_trial(st.take)
                refresh_cache(st.take)          -- (this frame's checks compare with the take as it is now)
                if okg then S.gsess_push(st.take, "Connect! (each note to the next)"); S.status = string.format("Connect!: %d glides written%s, still waiting: Apply to finish, Cancel to take them back", #items, glide.moved and " (notes moved to free channels)" or "") end
            end
        end
    end
    if S.ac_req then
        S.ac_req = false
        if not stroke then
            local gnotes = glide_notes(st.take)
            if #gnotes < 2 then S.status = "Connect!: select two or more notes"
            else
                -- a waiting AutoConnect or Connect is taken back first, so the new plan starts from the original notes and channels (Dice = Cancel + plan again)
                if glide and glide.snap and glide.written then restore_snapshot(st.take, glide.snap) end
                glide = nil
                local used, k = {}, 0
                for _, name in ipairs({ "a", "b", "c" }) do
                    k = k + 1
                    local v = S["ac_seed_" .. name]
                    used[name] = (v and v >= 1) and math.floor(v) or (math.floor(reaper.time_precise() * 1000 + k * 7919) % 9999) + 1
                end
                local shapes = {}
                for _, sh in ipairs(S.ac_list) do if S.ac_shapes[sh[1]] then shapes[#shapes + 1] = sh[1] end end
                if #shapes == 0 then S.status = "Connect!: tick at least one shape"
                else
                    local snap0 = take_snapshot(st.take)
                    ac_flatten(st.take)
                    local starts = {}
                    for i, n in ipairs(gnotes) do starts[i] = n.s end
                    local plan = C.autoconnect_plan(#gnotes, { seed_a = used.a, seed_b = used.b, seed_c = used.c, reach = S.ac_reach, skip = S.ac_skip, shapes = shapes, starts = starts, gap = S.min_ticks })
                    refresh_cache(st.take)
                    local items, targets = {}, {}
                    for i, e in ipairs(plan) do
                        if e then
                            local it = glide_item(st.take, gnotes[i], gnotes[e.to], true)
                            it.touched = true
                            it.gv = it.tv
                            glide_set_preset(it, e.shape)
                            items[#items + 1] = it
                            targets[gnotes[i].key] = gnotes[e.to].s
                        end
                    end
                    S.ac_used = { used.a, used.b, used.c }
                    if #items == 0 then restore_snapshot(st.take, snap0); S.status = string.format("Connect!: no connection came out (seeds %d / %d / %d): try other seeds or skip fewer notes", used.a, used.b, used.c)
                    else
                        local shc = {}
                        for k_, v_ in pairs(S.ac_shapes) do shc[k_] = v_ end
                        glide = { items = items, key = glide_sig(gnotes), hash = cache.hash, targets = targets, ac = true, snap = snap0,
                                  cfg = { used.a, used.b, used.c, S.ac_reach, S.ac_skip, shc } }
                        local okg = glide_trial(st.take)
                        refresh_cache(st.take)
                        if not okg then restore_snapshot(st.take, snap0); refresh_cache(st.take) end
                        if okg then S.gsess_push(st.take, string.format("Connect! %d / %d / %d", used.a, used.b, used.c), snap0) end
                        if okg then S.status = string.format("Connect!: %d connections, seeds %d / %d / %d (notes, shapes, unconnected), waiting: Apply to finish, Cancel to take them back", #items, used.a, used.b, used.c)
                        else glide = nil end
                    end
                end
            end
        end
    end
    if glide_preset_req then
        local name = glide_preset_req
        glide_preset_req = nil
        if not stroke then
            local gnotes = glide_notes(st.take)
            local items, why
            if glide then items = glide.items else items, why = glide_items(st.take, gnotes) end
            if not items then S.status = why or "Glide preset: nothing to glide"
            else
                refresh_cache(st.take)
                if not glide then glide = { items = items, key = glide_sig(gnotes), hash = cache.hash } end
                for _, it in ipairs(items) do
                    it.touched = true
                    if math.abs(it.gv - it.sv) <= 8 then it.gv = it.tv end          -- a glide that is still flat goes to the next note first
                    glide_set_preset(it, name)
                end
                local okg = glide_trial(st.take)
                refresh_cache(st.take)
                if okg then S.gsess_push(st.take, "shape " .. tostring(name)) end
                if okg then S.status = string.format("glide preset on %d glides, still waiting: Apply to finish, Cancel to take them back", #items) end
            end
        end
    end
    if lane_req then
        local lb = lane_req
        lane_req = nil
        local ed = reaper.MIDIEditor_GetActive and reaper.MIDIEditor_GetActive()
        if not ed then S.status = "lane: no active MIDI editor"
        elseif lb.action then reaper.MIDIEditor_OnCommand(ed, lb.action); S.status = "lane: " .. lb.label
        else
            reaper.MIDIEditor_OnCommand(ed, 41999 + math.max(1, math.min(10, S.lift_preset or 1)))          -- "Load CC/velocity lane preset N"
            S.status = "lane: Lift (lane preset " .. (S.lift_preset or 1) .. ")"
        end
    end
    if assign_req then
        assign_req = false
        if stroke then
        elseif (glide and glide.written) or pstroke or pend then S.status = "Assign channels: something waits for Apply or Cancel (a glide, a stroke or a box edit); finish it first"
        else assign_channels(st.take) end
    end
    if import_req then
        local tk = import_req
        import_req = nil
        if cur_box and not stroke then
            do_import(st.take, cur_box, tk)
            if S.tool == 4 and pstroke then          -- Points: the curve is written and turns into handles at once (the Reduce slider thins them)
                apply_stroke(st.take)
                active = nil
                S.status = "imported into the box as handles: thin them with the Reduce slider, Undo takes it back"
            end
        else S.status = "import: select exactly one note (Shift+Win click) so its white box shows" end
    end
    if S.tool == 6 and S.enabled then
        local gnotes = glide_notes(st.take)
        if glide and (glide.key ~= glide_sig(gnotes) or (glide.hash ~= cache.hash and not stroke)) then
            glide = nil
            S.status = "the glide was dropped (the notes or their MIDI changed)"
        end
        local gs = S.gsess
        if gs and not stroke and (gs.take ~= st.take or gs.key ~= glide_sig(gnotes) or gs.hash ~= cache.hash) then S.gsess = nil end          -- other notes or a change from outside: the history ends
        glide_draw = glide and glide.items or nil
        if not glide_draw and not stroke then
            local items, why = glide_items(st.take, gnotes)
            glide_draw = items
            if not items and why and not pstroke and not pend then S.status = why end
        end
    else
        glide_draw = glide and glide.items or nil
    end
    if pstroke and not stroke and not pstroke.exact and pstroke.amt ~= S.smooth_amt then pstroke_trial(st.take) end        -- the Smoothing slider moved
    -- edit mode (his model, 13 Dec 2026): the box and its line are in ONE mode. Edit (button) starts it, a stroke waiting, a paste, thinned points
    -- or a box edit are in it too. `changed` = something is different from the written line: then Apply blinks; before that the Edit button blinks.
    if S.sess and S.sess.take ~= st.take then S.sess = nil end          -- another take: the session is over (nothing is lost, it was written all along)
    S.edit_changed = (pstroke ~= nil or paste ~= nil or (active and active.reduced and S.tool == 4) or (glide and glide.written) or (pend ~= nil and S.pend_changed(pend)) or (S.sess ~= nil and S.sess.pos ~= (S.sess.base or 1))) and true or false
    S.in_edit = S.edit_changed or pend ~= nil or S.sess ~= nil
    local btn = cur_box and gesture and not stroke and inside and not S.bypass and button_at(mapper, cur_box, pend, st.w, rx, ry, pstroke ~= nil or paste ~= nil or (active and active.reduced and S.tool == 4) or (glide and glide.written) or false) or nil
    local lbtn = gesture and not stroke and inside and not S.bypass and lane_button_at(st.w, rx, ry) or nil
    local btn_cmd = nil
    if btn and not btn_was then btn_cmd = btn.cmd end
    if btn_cmd == "apply_box" and S.tool ~= 6 and not S.in_edit then btn_cmd = nil end          -- Apply is dim until you are in edit mode
    if lbtn and lbtn.cmd == "lane_chan" then          -- Ch? (16 Dec 2026): a momentary button, the channel of each selected note shows under it while held
        if not lbtn_was then stroke = { tool = 5, kind = "none", chanbtn = true, pts = {}, x0 = rx, y0 = ry } end          -- the press is used up (no stroke when the pointer slides off)
    elseif lbtn and lbtn.cmd == "lane_peek" then          -- Connections? / Freehand? (17 Dec 2026): momentary, nothing is written
        if not lbtn_was then stroke = { tool = 5, kind = "none", peekbtn = true, pts = {}, x0 = rx, y0 = ry } end
    elseif lbtn and not lbtn_was then lane_req = lbtn end
    lbtn_was = lbtn ~= nil
    S.ch_list = nil
    if stroke and stroke.chanbtn then
        local l, i = {}, -1
        while true do
            i = reaper.MIDI_EnumSelNotes(st.take, i)
            if not i or i < 0 or #l >= 200 then break end
            local n = note_info(st.take, i)
            if n then l[#l + 1] = n end
        end
        S.ch_list = l
        S.status = #l == 0 and "Ch?: no note selected" or string.format("Ch?: %d selected note(s)", #l)
    end
    S.peek = (stroke and stroke.peekbtn) and true or false
    if S.peek and S.tool == 6 then
        glide_draw = nil
        S.status = "Freehand?: the curves as they are (what you hear); let go to go back to the connections"
    elseif S.peek then
        local items, why = glide_items(st.take, glide_notes(st.take))
        glide_draw = items
        S.status = items and string.format("Connections?: %d connection(s) as Connect notes sees them; let go to go back", #items) or ("Connections?: " .. tostring(why or "no connection"))
    end
    btn_was = btn ~= nil
    local cmd = reaper.GetExtState("MPEcreator", "cmd")
    if cmd == "" and btn_cmd then cmd = btn_cmd end
    if cmd ~= "" then
        reaper.DeleteExtState("MPEcreator", "cmd", false)
        if cmd == "delete_box" then cmd = "flat_box" end          -- (Delete and Clear curve are one button now: Clear curve, his decision 16 Dec 2026)
        if cmd == "undo_box" and not stroke then
            if S.tool == 6 and S.gsess then cmd = "undo_hist"          -- Connect notes with a history: one step back
            elseif S.sess and S.tool ~= 6 then cmd = "undo_hist"          -- in an edit: one step back
            elseif paste or glide or pstroke or pend or (active and active.reduced) then cmd = "cancel_box"      -- something waits: Undo is Cancel
            else reaper.Main_OnCommand(40029, 0); S.status = "Undo (REAPER's own Undo)"; cmd = "" end
        end
        if cmd == "" then
        elseif cmd == "flat_box" then
            if stroke then
            elseif S.tool == 6 then clear_curve(st.take, nil); if S.gsess then S.gsess_push(st.take, "Clear curve") end
            elseif cur_box then
                S.sess_begin(st.take); S.sess_flush(st.take)
                if pstroke then cancel_stroke(st.take) end
                if active and active.reduced then reduce_cancel() end
                cur_box = get_box(st.take); clear_curve(st.take, cur_box); active = nil          -- (the box stays where it is)
                S.sess_push(st.take, "Clear curve")
            else S.status = "Clear curve: select exactly one note" end
        elseif cmd == "capture" then S.capture(st.take)
        elseif S.tool == 6 and (cmd == "undo_hist" or cmd == "redo_hist" or cmd:sub(1, 5) == "hist_") then
            if stroke then
            elseif cmd == "undo_hist" then S.gsess_undo(st.take)
            elseif cmd == "redo_hist" then S.gsess_redo(st.take)
            else S.gsess_goto(st.take, tonumber(cmd:sub(6)) or 1) end
        elseif cmd == "apply_box" and S.gsess and S.tool == 6 and not stroke then S.gsess_apply(st.take)
        elseif cmd == "cancel_box" and S.gsess and S.tool == 6 and not stroke then S.gsess_cancel(st.take)
        elseif cmd == "undo_hist" then S.sess_undo(st.take)
        elseif cmd == "redo_hist" then S.sess_redo(st.take)
        elseif cmd:sub(1, 5) == "hist_" then
            if not S.sess then S.sess_begin(st.take) end          -- a step of the history after Apply: edit mode again, from there
            S.sess_goto(st.take, tonumber(cmd:sub(6)) or 1)
        elseif cmd == "apply_box" and S.sess and S.tool ~= 6 and not stroke and not (active and active.reduced) then S.sess_apply(st.take)
        elseif cmd == "cancel_box" and S.sess and S.tool ~= 6 and not stroke and not (active and active.reduced) then S.sess_cancel(st.take)
        elseif cmd == "apply_box" then
            if paste and not stroke then for _, k in ipairs(paste.keys) do if boxes[k] then boxes[k].locked = true end end; paste = nil; S.status = "paste applied"
            elseif glide and glide.written and not stroke then
                if glide.ac then S.rs.write_item(st.take, glide) end
                glide = nil; S.status = "glide applied"
            elseif pstroke and not stroke then apply_stroke(st.take)
            elseif pend and not stroke then apply_pend(st.take)
            elseif active and active.reduced and not stroke then commit_ctl(st.take); S.status = "points reduced and written"
            elseif cur_box and S.tool ~= 6 and not stroke and not cur_box.locked then
                local key = bkey(st.take, cur_box.note)          -- nothing waits: Apply fixes the box as it is (solid)
                local c = boxes[key]
                local erased = false
                if c and c.lo and not cur_box.inner then          -- a box of your own: what lies outside it goes
                    local nn = find_note(st.take, cur_box.note)
                    if nn then erased = erase_outside(st.take, nn, cur_box) end
                end
                boxes[key] = { lo = cur_box.lo, hi = cur_box.hi, At = cur_box.At, Ab = cur_box.Ab, locked = true }
                box_memo = { key = nil, box = nil }
                written = nil
                S.status = erased and "box fixed: the curve outside it is erased (Undo brings it back)" or "box fixed: it keeps this size; press Edit to change it again"
            else S.status = "Apply arrived, but nothing is waiting" end
            if S.tool ~= 6 and not stroke then S.isel_apply(st.take) end
        elseif cmd == "edit_box" then
            if S.tool == 6 or stroke or not cur_box then S.status = "Edit: select exactly one note (not in Connect notes)"
            elseif S.edit_changed then S.status = "something has changed: Apply or Cancel"
            elseif pend or S.sess then drop_pend(st.take); S.sess_close(st.take, S.sess and (S.sess.base or 1)); S.status = "edit mode off"          -- Edit again, before any change: leave edit mode
            else
                pend = new_pend(st.take, cur_box)          -- box and line in edit mode: dashed box, green line, until Apply
                S.status = "edit mode: change the line or the box; Apply fixes it"
            end
        elseif cmd == "copy_box" then
            if S.tool ~= 6 and not stroke then copy_box(st.take, cur_box) end
        elseif cmd == "paste_box" then
            if S.tool ~= 6 and not stroke then paste_box(st.take) end
        elseif cmd:sub(1, 3) == "gp_" then
            if S.tool == 6 and not stroke then glide_preset_req = cmd:sub(4) end
        elseif cmd == "redo_raw" or cmd == "smooth_box" then
            if not stroke then
                S.sess_begin(st.take); S.sess_flush(st.take)
                redo_raw(st.take)
                S.sess_push(st.take, "Smooth")
            end
        elseif cmd == "cancel_box" then
            if paste then
                restore_snapshot(st.take, paste.snap)
                for _, k in ipairs(paste.keys) do boxes[k] = nil end
                paste = nil; S.status = "paste cancelled: the take is as it was"
            elseif glide then
                if glide.written and glide.snap then restore_snapshot(st.take, glide.snap) end
                glide = nil; S.status = "glide cancelled"
            elseif active and active.reduced then reduce_cancel(); S.status = "cancelled: the points are back"
            elseif pstroke or pend then cancel_stroke(st.take); drop_pend(st.take); S.status = "cancelled" else S.status = "Cancel arrived, but nothing is waiting" end
        else
            S.status = "unknown command: " .. cmd
        end
    end
    local bh = cur_box and S.tool ~= 6 and gesture and not stroke and inside and not btn and not lbtn and box_hit(mapper, cur_box, rx, ry) or nil          -- (no box in Glide mode)
    if bh and S.tool == 4 and active and active.take == st.take then          -- Points: a handle of the curve wins over the box handles (the round handle sits in the middle)
        for _, h in ipairs(active.ctl) do
            local hx, hy = handle_xy(mapper, active.note, h)
            if (rx - hx) ^ 2 + (ry - hy) ^ 2 <= 81 then bh = nil; break end
        end
    end
    if S.bypass and bh and not (bh.kind == "edge" and not bh.line) then bh = nil end
    if bh and not S.in_edit and not S.bypass and not S.test_handles then bh = nil end          -- a solid box is not in edit mode: its handles do nothing until Edit is pressed (Ctrl edge handles still move only the box)
    if pstroke and bh and S.sess and not S.test_handles and (bh.kind == "move" or not bh.line) then
        -- a handle of the box while a stroke or an import waits (14 Dec 2026, his report: Edit, Import, drag a handle to scale it): the waiting
        -- stroke becomes a step of the session, and the press goes on as a handle drag on the box as it is now
        S.sess_flush(st.take)
        refresh_cache(st.take)
        cur_box = get_box(st.take)
        bh = cur_box and box_hit(mapper, cur_box, rx, ry) or nil
        if bh and bh.line and bh.kind ~= "move" then bh = nil end
        if not bh then stroke = { tool = 5, kind = "none", note = cur_box and cur_box.note, pts = {}, x0 = rx, y0 = ry }; S.status = "the stroke was kept as a step; the box changed under the pointer, press the handle again" end
    end
    if pstroke and bh and (bh.kind == "move" or bh.line) then bh = nil end          -- while a stroke waits the box cannot be edited: the round handle and the lines are free for the next stroke (only the square handles refuse)          -- Ctrl: only the edge handles (they move the box alone)

    local eh = nil          -- the red end point on the right edge of the box (Freehand)
    if cur_box and S.tool == 1 and S.enabled and gesture and not stroke and inside and not btn and not lbtn and not S.bypass and (S.in_edit or S.test_handles) then
        local ex, ey, ev_ = endpt_xy(st.take, mapper, cur_box)
        if (rx - ex) ^ 2 + (ry - ey) ^ 2 <= (bh and 36 or 100) then eh = { x = ex, y = ey, v = ev_ } end          -- (where the dot and a box handle overlap, the handle wins unless the pointer is right on the dot)
        if eh and cur_box.inner then end_isel(); cur_box = get_box(st.take) end          -- a press on the end point ends a selection first: the end point belongs to the white box
    end
    local preview = nil
    if gesture and S.snap then refresh_cache(st.take) end        -- the corners of all notes, read once per change of the take
    if conn and conn.dest and cur_box and not stroke then          -- the destination was clicked (and selected by REAPER): make the connection from the source note
        local d = conn.dest
        conn = nil
        connect_notes(st.take, st, cur_box, d)
        if gesture then stroke = { tool = 5, kind = "none", note = cur_box.note, pts = {}, x0 = rx, y0 = ry } end          -- the button is still down: this press is used up (no stroke on the destination note)
    end
    if detach_press then
        detach_press = false
        if gesture and not stroke and cur_box then stroke = { tool = 5, kind = "none", note = cur_box.note, pts = {}, x0 = rx, y0 = ry } end          -- the press that detached is used up
    end
    local conn_hit = conn and gesture and not stroke and inside and not btn and not lbtn
    if conn_hit then          -- the second click of a connection: on the destination note (with Alt); anywhere else it is cancelled
        local dest = pick_note(st.take, mapper, rx, ry)
        stroke = { tool = 5, kind = "none", note = cur_box.note, pts = {}, x0 = rx, y0 = ry }          -- (only takes the press: nothing to drag)
        if (state & 16) ~= 0 and dest and not (dest.s == cur_box.note.s and dest.pitch == cur_box.note.pitch) then connect_notes(st.take, st, cur_box, dest)
            if not S.test_handles and S.sess and pstroke then S.sess_flush(st.take) end          -- the connection is a step of the history at once
        else S.status = "connection cancelled" end
        conn = nil
    elseif eh and (state & 16) ~= 0 then          -- Shift+Win+Alt on the red end point: a connection starts, the destination note is next
        conn = { key = bkey(st.take, cur_box.note), note = cur_box.note }
        stroke = { tool = 5, kind = "none", note = cur_box.note, pts = {}, x0 = rx, y0 = ry }
        S.status = "connect: Shift+Win+Alt on the note to connect to (anywhere else cancels)"
    elseif eh then
        stroke = { tool = 8, kind = "endpt", box = cur_box, note = cur_box.note, pts = {}, x0 = rx, y0 = ry, v = eh.v }
        S.status = "end point: drag it up or down near the pitch of a note"
    elseif bh and pstroke and not cur_box.flat then
        S.status = "a stroke is waiting: Apply or Cancel it first"
        stroke = { tool = 5, kind = "none", note = cur_box.note, pts = {}, x0 = rx, y0 = ry }          -- the press is used up (it went on as a stroke when the pointer left the handle)
    elseif bh and S.bypass then
        if pend and S.pend_changed(pend) and not cur_box.flat then
            S.status = "a box edit waits: Apply or Cancel it first"
        else
            local re = pend ~= nil          -- an unchanged edit (edit mode itself) does not refuse: it starts again on the moved box
            if pend then drop_pend(st.take) end
            stroke = { tool = 5, kind = "boxedge", edge = bh, box = cur_box, note = cur_box.note, pts = {}, x0 = rx, y0 = ry, bypass = true, reedit = re or nil }
            S.status = "box edge: only the box moves, the curve stays (Ctrl)"
        end
    elseif bh then
        local alt = (state & 16) ~= 0
        local now = reaper.time_precise()
        local nb = cur_box.note
        if bh.kind == "move" then
            pend = pend or new_pend(st.take, cur_box)
            pend.label = "shift"
            stroke = { tool = 5, kind = "move", note = nb, pts = {}, x0 = rx, y0 = ry, dv0 = pend.dv or 0, dt0 = pend.dt or 0 }
            S.status = "shift: drag the content up/down and sideways"
        elseif bh.kind == "dot" then
            if alt then
                table.remove(pend.dots, bh.i)
                pend_preview(st.take, pend)
                stroke = { tool = 5, kind = "none", note = nb, pts = {}, x0 = rx, y0 = ry }
                S.status = "dot removed"
            else
                pend.label = "dot"
                stroke = { tool = 5, kind = "dot", i = bh.i, note = nb, pts = {}, x0 = rx, y0 = ry }
            end
        else
            if bh.line and not bh.x then            -- a press on the top or bottom line (away from the middle square) adds a dot and takes it
                pend = pend or new_pend(st.take, cur_box)
                pend.label = "dot"
                local u2 = math.max(0.02, math.min(0.98, bh.u2))
                local u = pl(warp_knots(pend), u2, 2, 1)
                local k = pl(side_knots(pend, bh.y), u2, 1, 2)
                pend.dots[#pend.dots + 1] = { u = u, t2 = u2, k = k, side = bh.y, k0 = k, t20 = u2 }
                stroke = { tool = 5, kind = "dot", i = #pend.dots, note = nb, pts = {}, x0 = rx, y0 = ry }
                S.status = "dot added: drag it (up/down = amplitude, sideways = time)"
            else
                pend = pend or new_pend(st.take, cur_box)          -- every box edit waits for Apply (or Cancel)
                pend.label = (bh.x == "l" or bh.x == "r") and "stretch" or "scale"
                stroke = { tool = 5, kind = "edge", edge = bh, box = pend.b, note = nb, pts = {}, x0 = rx, y0 = ry, sym = alt, lo0 = pend.lo2, hi0 = pend.hi2, kt0 = pend.kt, kb0 = pend.kb }
                S.status = string.format("box of note %d (pitch %d, channel %d): drag an edge", nb.idx, nb.pitch, cur_box.ch + 1)
            end
        end
    elseif btn or lbtn then
        -- a press on one of the buttons on the roll: handled above, no stroke
    elseif gesture and not stroke and inside and S.tool == 6 then
        stroke = glide_press(st, mapper, rx, ry)
    elseif gesture and not stroke and inside and S.tool == 4 then
        stroke = smooth_press(st, mapper, rx, ry, (state & 16) ~= 0, S.bypass)
        if not stroke then S.status = "no note under the cursor and none selected" end
    elseif gesture and not stroke and inside then
        local note = pick_note(st.take, mapper, rx, ry)
        if note and cur_box and S.in_edit and not S.bypass and not S.test_handles and (note.s ~= cur_box.note.s or note.pitch ~= cur_box.note.pitch) then
            -- a press on another note while in edit mode only selects it (REAPER does that); nothing is drawn, and edit mode goes on with that note
            stroke = { tool = 5, kind = "none", note = note, pts = {}, x0 = rx, y0 = ry }
            S.status = "selecting another note: edit mode goes on with it"
        elseif note then
            local sx, sy = snap_point(mapper, rx, ry)
            stroke = { pts = { { x = sx, y = sy, alt = (state & 16) ~= 0 } }, note = note, st = st, tool = S.tool, x0 = rx, y0 = ry }
            if S.bypass and cur_box and cur_box.note.s == note.s and cur_box.note.pitch == note.pitch and not S.in_edit and not S.test_handles then
                S.status = "press Edit first: the selection is made in edit mode"          -- (editing, and so its selection, belongs to edit mode only)
                stroke = { tool = 5, kind = "none", note = note, pts = {}, x0 = rx, y0 = ry }
            elseif S.bypass and cur_box and cur_box.note.s == note.s and cur_box.note.pitch == note.pitch and pend and S.pend_changed(pend) then
                S.status = "Apply or Cancel the edit first, then make the selection"
                stroke = { tool = 5, kind = "none", note = note, pts = {}, x0 = rx, y0 = ry }
            elseif S.bypass and cur_box and cur_box.note.s == note.s and cur_box.note.pitch == note.pitch then          -- step 7: a drag that starts inside a solid box selects a part of it
                if pend then drop_pend(st.take); stroke.reedit = true end          -- (nothing has changed yet: the edit starts again on the selection)
                local o = (isel and isel.key == bkey(st.take, note) and isel.outer) or (boxes[bkey(st.take, note)] and boxes[bkey(st.take, note)].locked and boxes[bkey(st.take, note)]) or nil
                if not o and not cur_box.inner and S.in_edit then          -- in edit mode any white box is the canvas (14 Dec 2026): a drag inside it is a selection, also in a default box or one not
                    local bk = boxes[bkey(st.take, note)]          -- yet fixed; when the selection ends that box comes back as it was (a default box stays a default box)
                    o = bk and { lo = bk.lo, hi = bk.hi, At = bk.At, Ab = bk.Ab, locked = bk.locked, A = bk.A } or { lo = cur_box.lo, hi = cur_box.hi, At = cur_box.At, Ab = cur_box.Ab, default = true }
                    if not o.lo then o.lo, o.hi = cur_box.lo, cur_box.hi end
                end
                local pp = mapper.ppq(rx)
                if o and o.lo and pp >= o.lo and pp <= o.hi then stroke.inner = true; stroke.outer = { lo = o.lo, hi = o.hi, At = o.At, Ab = o.Ab, locked = o.locked, default = o.default, A = o.A } end
                local cur = isel and isel.key == bkey(st.take, note) and boxes[isel.key] or nil          -- a press on an edge of the existing selection moves that edge only
                if cur and stroke.inner then
                    if math.abs(rx - mapper.x(cur.lo)) <= 8 and math.abs(rx - mapper.x(cur.lo)) <= math.abs(rx - mapper.x(cur.hi)) then stroke.edge = "l"
                    elseif math.abs(rx - mapper.x(cur.hi)) <= 8 then stroke.edge = "r" end
                end
            end
            S.status = string.format("note %d (pitch %d, channel %d)", note.idx, note.pitch, note.ch + 1)
        else
            S.status = "no note under the cursor and none selected"
        end
    elseif gesture and stroke then
        local rxx = math.max(0, math.min(st.w, rx)); local ryy = math.max(0, math.min(st.h, ry))
        -- a click on a handle only puts the box in edit mode: nothing moves until the pointer is 5 px away from the press (then the handle follows
        -- by the distance moved, so it does not jump either)
        local handle_drag = stroke.tool == 5 and (stroke.kind == "dot" or stroke.kind == "move" or stroke.kind == "edge")
        if handle_drag and not stroke.dragged and (rxx - stroke.x0) ^ 2 + (ryy - stroke.y0) ^ 2 >= 25 then stroke.dragged = true end
        if handle_drag and not stroke.dragged then
            -- (nothing: a click)
        elseif stroke.tool == 6 then
            local G = stroke.item
            if G and stroke.kind == "bend" then
                C.RANGE = S.range
                local base, rh = mapper.y(G.note.pitch), mapper.view.rowHeight
                -- the arrow moves along the line (10..90 %, it clicks onto the middle and onto 2/3) and up or down (it clicks onto the straight line)
                local x1, x2 = mapper.x(G.sx), mapper.x(G.gx)
                local ua = G.ua or GLIDE_U
                if math.abs(x2 - x1) > 1 then ua = math.max(0.1, math.min(0.9, (rxx - x1) / (x2 - x1))) end
                for _, sn in ipairs({ 0.5, GLIDE_U }) do if math.abs(rxx - (x1 + (x2 - x1) * sn)) <= 6 then ua = sn end end
                G.ua = ua
                local line = G.sv + (G.gv - G.sv) * ua
                local bd = C.value_from_y(ryy, base, rh) - glide_base(G, ua)
                if math.abs(ryy - C.y_from_value(line, base, rh)) <= 6 then bd = 0; G.sc = 0 end          -- clicks onto the straight line
                G.bd = math.max(-16383, math.min(16383, bd))
                if math.abs(rxx - stroke.x0) > 3 or math.abs(ryy - stroke.y0) > 3 then stroke.moved = true end
                S.status = string.format("glide bend: %+.2f semitones from the straight line, at %d%% of the way", G.bd / 8192 * S.range, math.floor(ua * 100 + 0.5))
            elseif G then
                C.RANGE = S.range
                local base, rh = mapper.y(G.note.pitch), mapper.view.rowHeight
                -- the end spot moves up and down only; it clicks onto the pitch where the next note starts (the ring)
                local gv = math.max(0, math.min(16383, math.floor(C.value_from_y(ryy, base, rh) + 0.5)))
                if math.abs(ryy - C.y_from_value(G.tv, base, rh)) <= 10 then gv = G.tv end
                G.gv = gv
                local gx = G.gx
                if math.abs(rxx - stroke.x0) > 3 or math.abs(ryy - stroke.y0) > 3 then stroke.moved = true end
                S.status = string.format("glide: the note ends %+.2f semitones from its pitch%s", (G.gv - 8192) / 8192 * S.range, G.gv == G.tv and " (on the next note's pitch)" or "")
            end
        elseif stroke.tool == 8 then
            local v, line = snap_pitch(st.take, mapper, stroke.box.note, ryy)
            stroke.v, stroke.snap_hit, stroke.snap_y = v, line ~= nil, line and line.y
            snap_hit = nil          -- the white ring: the dot sits on the corner (start or end) of a note at the box edge
            if line and S.snap then
                local ex_ = mapper.x(stroke.box.hi)
                for _, nn in ipairs(cache.notes) do
                    local cy = mapper.y(nn.pitch)
                    for k = 1, 2 do
                        local cx = mapper.x(k == 1 and nn.s or nn.e)
                        local cppq = k == 1 and nn.s or nn.e          -- the box edge is one tick short of the note-off, so the match is in ticks as well as in pixels
                        if (math.abs(cx - ex_) <= 3 or math.abs(cppq - stroke.box.hi) <= 2) and math.abs(cy - line.y) <= 1.5 then snap_hit = { x = ex_, y = cy } end
                    end
                end
            end
            S.status = line and "end point: on a pitch" or string.format("end point: %+.2f semitones from the note's pitch", (v - 8192) / 8192 * S.range)
        elseif stroke.tool == 1 and not S.bypass then
            local last = stroke.pts[#stroke.pts]
            local sx, sy = snap_point(mapper, rxx, ryy)
            if math.abs(last.x - sx) >= 1 or math.abs(last.y - sy) >= 1 then stroke.pts[#stroke.pts + 1] = { x = sx, y = sy, alt = (state & 16) ~= 0 } end
            -- the smoothed result, live (yellow) next to the raw stroke (green)
            if (S.smooth_amt > 0 or stroke.pts[#stroke.pts].alt or stroke.used_alt) and #stroke.pts >= 4 then stroke.used_alt = stroke.used_alt or stroke.pts[#stroke.pts].alt; preview = { note = stroke.note, events = freehand_events(stroke.pts, stroke.note, mapper, view) } end
        elseif stroke.tool == 5 and stroke.kind == "dot" then
            local P = pend
            local d = P and P.dots[stroke.i]
            if d then
                local g = box_geom(mapper, P.b, P)
                stroke.t0 = stroke.t0 or d.t2; stroke.k0 = stroke.k0 or d.k          -- the dot as it was at the press (the handle sits outside the line: no jump)
                local u2 = math.max(0.01, math.min(0.99, stroke.t0 + (rxx - stroke.x0) / math.max(1, g.x2 - g.x1)))
                local lo_t, hi_t = 0.005, 0.995              -- the time order of the dots stays as it was
                for _, o in ipairs(P.dots) do
                    if o ~= d and o.u < d.u then lo_t = math.max(lo_t, o.t2 + 0.005) end
                    if o ~= d and o.u > d.u then hi_t = math.min(hi_t, o.t2 - 0.005) end
                end
                d.t2 = math.max(lo_t, math.min(hi_t, u2))
                d.k = math.max(0, math.min(8, stroke.k0 + (d.side == "t" and (stroke.y0 - ryy) / (g.hpxT * P.kt) or (ryy - stroke.y0) / (g.hpxB * P.kb))))
                local tnow = reaper.time_precise()
                if not stroke.pt or tnow - stroke.pt > 0.08 then stroke.pt = tnow; pend_preview(st.take, P) end
                S.status = string.format("dot: amplitude x%.2f, at %.0f%% of the box", d.k, d.t2 * 100)
            end
        elseif stroke.tool == 5 and stroke.kind == "move" then
            local P = pend
            -- one direction only, chosen by how the drag starts (his rule 14 Dec 2026): mostly sideways = time only, mostly up/down = pitch only;
            -- the choice is made once the pointer is 8 px from the press and holds until release
            if not stroke.axis and (rxx - stroke.x0) ^ 2 + (ryy - stroke.y0) ^ 2 >= 64 then
                stroke.axis = math.abs(rxx - stroke.x0) > math.abs(ryy - stroke.y0) and "x" or "y"
            end
            if P and stroke.axis then
                local rh = mapper.view.rowHeight
                local mx, my = rxx, ryy
                if stroke.axis == "x" then my = stroke.y0 else mx = stroke.x0 end
                P.dv = stroke.dv0 + (stroke.y0 - my) / (rh * C.RANGE) * 8192
                local dt = stroke.dt0 + (mapper.ppq(mx) - mapper.ppq(stroke.x0))
                P.dt = math.max(P.b.floor + 20 - P.hi2, math.min(P.b.lim - P.hi2, math.floor(dt + 0.5)))      -- the part before the note start is cut; not into the next note
                local tnow = reaper.time_precise()
                if not stroke.pt or tnow - stroke.pt > 0.08 then stroke.pt = tnow; pend_preview(st.take, P) end
                S.status = stroke.axis == "x" and string.format("shift in time: %+.0f ticks (start again to move up or down)", P.dt) or string.format("shift in pitch: %+.0f cents (start again to move sideways)", P.dv / 8192 * C.RANGE * 100)
            end
        elseif stroke.tool == 5 and stroke.kind == "none" then
            -- nothing to drag
        elseif stroke.tool == 5 and stroke.kind == "boxedge" then
            -- Ctrl on an edge handle: only the box (the universe of the edits) changes; the curve is not touched
            local b, e = stroke.box, stroke.edge
            local key = bkey(st.take, b.note)
            local c = boxes[key]
            local nb = { lo = c and c.lo or b.lo, hi = c and c.hi or b.hi, At = c and c.At, Ab = c and c.Ab }
            local here = math.floor(mapper.ppq(rxx))
            if e.x then here = snap_edge_ppq(st.take, mapper, rxx, here) else edge_snap_x = nil end
            if e.x == "l" then nb.lo = math.max(b.floor, math.min(here, nb.hi - 20))
            elseif e.x == "r" then nb.hi = math.min(b.lim, math.max(here, nb.lo + 20)) end
            if e.y then
                local rh = mapper.view.rowHeight
                local cm = mapper.y(b.note.pitch)
                local want = math.max(8192 / C.RANGE, ((e.y == "t" and (cm - ryy) or (ryy - cm)) / (rh * C.RANGE)) * 8192)
                if e.y == "t" then nb.At = want else nb.Ab = want end
            end
            nb.moved = b.note          -- (17 Dec 2026) Apply erases what lies outside a box moved this way, also from edit mode (sess_apply)
            boxes[key] = nb
            S.status = string.format("box: %d to %d ticks (the curve stays)", nb.lo, nb.hi)
        elseif stroke.tool == 5 then
            -- an edge handle: one handle changes one thing (that edge in time, or that side in height); with Alt (read at the press) both together
            local P = pend
            local b, e = P.b, stroke.edge
            local sdt = P.dt or 0                                   -- a shift that waits moves the edges with it
            local here = 0
            if e.x then          -- the edge as it was at the press plus the distance moved (the square handle sits outside the line: no jump on the first move)
                local base = e.x == "l" and stroke.lo0 or stroke.hi0
                local shown = math.floor(base + sdt + (mapper.ppq(rxx) - mapper.ppq(stroke.x0)) + 0.5)
                here = snap_edge_ppq(st.take, mapper, mapper.x(shown), shown) - sdt
            else edge_snap_x = nil end
            local lo2, hi2 = P.lo2, P.hi2
            if e.x then
                if stroke.sym then                                  -- both ends move, around the middle of the box
                    local center = (stroke.lo0 + stroke.hi0) / 2
                    local half = e.x == "l" and (center - here) or (here - center)
                    half = math.max(10, math.min(half, center - b.floor, b.lim - center))
                    lo2, hi2 = math.floor(center - half + 0.5), math.floor(center + half + 0.5)
                elseif e.x == "l" then lo2 = math.max(b.floor, math.min(here, hi2 - 20))
                else hi2 = math.min(b.lim, math.max(here, lo2 + 20)) end
            end
            if e.y then
                local rh = mapper.view.rowHeight
                local cm = mapper.y(b.note.pitch) - (P.dv or 0) / 8192 * C.RANGE * rh        -- the middle of the box
                if e.y == "t" then
                    local k = math.max(0.05, math.min(8, (stroke.kt0 or 1) + (stroke.y0 - ryy) / (b.At / 8192 * C.RANGE * rh)))
                    P.kt = k
                    if stroke.sym then P.kb = k end
                else
                    local k = math.max(0.05, math.min(8, (stroke.kb0 or 1) + (ryy - stroke.y0) / (b.Ab / 8192 * C.RANGE * rh)))
                    P.kb = k
                    if stroke.sym then P.kt = k end
                end
            end
            P.lo2, P.hi2 = lo2, hi2
            local tnow = reaper.time_precise()
            if not stroke.pt or tnow - stroke.pt > 0.08 then stroke.pt = tnow; pend_preview(st.take, P) end
            preview = P.pre
            S.status = string.format("box: time x%.2f, above x%.2f, below x%.2f%s", (hi2 - lo2) / (b.hi - b.lo), P.kt, P.kb, stroke.sym and " (both together)" or "")
        elseif stroke.tool == 4 then
            preview = smooth_drag(st, mapper, rxx, ryy)
        elseif stroke.tool <= 3 and S.bypass then
            -- Shift+Ctrl+Win (every tool): drag a box over a stretch of the note; nothing is written
            stroke.x1 = math.min(stroke.x1 or stroke.x0, rxx)
            stroke.x2 = math.max(stroke.x2 or stroke.x0, rxx)
            if stroke.edge and isel and boxes[isel.key] then          -- one edge of the selection follows the pointer; the other stays
                local cur, o = boxes[isel.key], isel.outer
                local here = math.floor(mapper.ppq(rxx) + 0.5)
                local nb = { lo = cur.lo, hi = cur.hi, At = cur.At, Ab = cur.Ab, locked = true }
                if stroke.edge == "l" then nb.lo = math.max(o.lo, math.min(here, cur.hi - 4)) else nb.hi = math.min(o.hi, math.max(here, cur.lo + 4)) end
                boxes[isel.key] = nb
                stroke.moved = true
                S.status = string.format("selection: ticks %.0f-%.0f (a click ends it)", nb.lo, nb.hi)
            elseif stroke.x2 - stroke.x1 >= 6 then
                local n = stroke.note
                refresh_cache(st.take)
                local bx = { lo = math.max(lead_floor(n), math.ceil(mapper.ppq(stroke.x1))), hi = math.min(chan_limit(n), math.floor(mapper.ppq(stroke.x2))) }
                if stroke.inner then          -- the inner selection (cyan): inside the solid box, which comes back when it ends
                    local o = stroke.outer
                    bx.lo, bx.hi = math.max(bx.lo, o.lo), math.min(bx.hi, o.hi)
                    bx.At, bx.Ab, bx.locked = o.At, o.Ab, true
                    if bx.hi - bx.lo >= 4 then
                        local key = bkey(st.take, n)
                        if not (isel and isel.key == key) then isel = { key = key, outer = stroke.outer } end
                        boxes[key] = bx
                        S.status = string.format("selection: ticks %.0f-%.0f (a click ends it)", bx.lo, bx.hi)
                    end
                else
                    setbox(bkey(st.take, n), bx)
                    S.status = string.format("box: ticks %.0f-%.0f (note %.0f-%.0f)", bx.lo, bx.hi, n.s, n.e)
                end
            end
        end
    elseif stroke and not gesture and stroke.tool == 8 then
        endpt_release(st.take, st, stroke)
        if not S.test_handles and S.sess and pstroke then S.sess_flush(st.take) end          -- the end point is a step of the history at once
        stroke = nil
    elseif stroke and not gesture and stroke.tool == 5 and stroke.kind == "boxedge" then
        if stroke.reedit then S.reedit = true; S.reedit_until = reaper.time_precise() + 1.5 end          -- (edit mode goes on, on the moved box)
        stroke = nil
        S.status = "box set: tools now work inside it (Apply erases the curve outside it)"
        elseif stroke and not gesture and stroke.tool == 5 then
        local b, p = stroke.box, stroke.p
        if pend and pend.b.flat and #pend.dots == 0 then
            S.status = "box resized (it has no curve yet): Apply to finish, Cancel to take it back"          -- nothing to write: the edit just waits, in edit mode, until Apply
            p = nil
            if not S.test_handles and S.sess and S.pend_changed(pend) and stroke.kind ~= "none" then
                S.sess_flush(st.take)
                S.reedit = true; S.reedit_until = reaper.time_precise() + 1.5
            end
        elseif pend and not S.pend_changed(pend) then          -- a dot only added (not dragged): nothing to write, it stays on the box
            p = nil
        elseif pend then
            pend_preview(st.take, pend)
            pend_trial(st.take)
            S.status = string.format("box edit written to the pitch bends in %.0f ms, still waiting: Apply to finish, Cancel to take it back", S.t_trial or 0)
            p = nil
            if not S.test_handles and S.sess and S.pend_changed(pend) and stroke.kind ~= "none" then          -- every handle drag is a step of the history
                local kd = S.dots_at(pend)
                S.sess_flush(st.take)
                S.keep_dots = kd          -- (the dots stay on the box for the next drag)
                S.reedit = true; S.reedit_until = reaper.time_precise() + 1.5
                S.status = string.format("step %d: %s (Undo goes back, the History page lists the steps)", S.sess.pos, S.sess.hist[S.sess.pos].name)
            end
        end
        if p and (p.lo2 ~= b.lo or p.hi2 ~= b.hi or math.abs(p.ky - 1) > 0.01) then
            local key = bkey(st.take, b.note)
            if b.flat then
                setbox(key, { lo = p.lo2, hi = p.hi2, A = b.A * p.ky })          -- nothing to scale yet: the box is just made that size
                S.status = "box resized (it has no curve yet)"
            else
                local n = find_note(st.take, b.note)
                local evs, rlo, rhi = box_events(b, p.lo2, p.hi2, p.ky)
                local out = n and limited(st.take, n, evs, { rlo, rhi + 1 }, true, 1)
                local ch = out and write_curve(st.take, n, out, "scale box", false)
                if ch then
                    setbox(key, { lo = p.lo2, hi = p.hi2 })
                    written = nil
                    S.status = string.format("scaled: time x%.2f, height x%.2f", (p.hi2 - p.lo2) / (b.hi - b.lo), p.ky)
                else
                    S.status = S.lim_note or "nothing to change here"
                end
            end
        end
        stroke = nil
    elseif stroke and not gesture and stroke.tool == 6 then
        if glide and stroke.item then
            if not stroke.moved and stroke.kind == "bend" then          -- a click on the arrow removes the glide: the note is flat again
                local it = stroke.item
                it.sv, it.gv, it.bd, it.ua = 8192, 8192, 0, GLIDE_U
            elseif not stroke.moved then stroke.item.gv = stroke.item.tv end          -- a click puts the end spot on the next note's start pitch
            local gname = stroke.kind == "bend" and (stroke.moved and "bend" or "glide removed") or (stroke.moved and "end spot" or "end spot onto the next note")
            if glide_trial(st.take) then S.gsess_push(st.take, gname); S.status = "glide written to the pitch bends, still waiting: Apply to finish, Cancel to take it back" end
        end
        stroke = nil
    elseif stroke and not gesture and stroke.tool == 4 then
        smooth_release(st, mapper)
        stroke = nil
    elseif stroke and not gesture then
        local n = stroke.note
        local events, lead
        if S.bypass and stroke.tool <= 3 then
            -- Shift+Ctrl+Win only makes the box: a drag set it, a click gives the default box back
            if stroke.reedit then S.reedit = true; S.reedit_until = reaper.time_precise() + 1.5 end          -- (edit mode goes on, now on the box or the selection that is shown)
            if stroke.edge then S.status = "selection edge moved (a click elsewhere ends it)"
            elseif not (stroke.x1 and stroke.x2 - stroke.x1 >= 6) then
                if isel then end_isel(); S.status = "selection ended"
                else boxes[bkey(st.take, n)] = nil; S.status = "box: back to the default (the whole note and its release)" end
            end
            if S.sess then S.sess_push(st.take, stroke.edge and "selection edge" or (stroke.x1 and stroke.x2 - stroke.x1 >= 6) and "selection" or "end selection") end
            stroke = nil
            goto done
        end
        if stroke.tool == 1 and not S.bypass then          -- a click (the press that selects a note) is not a stroke: nothing is drawn, nothing is said
            local x1, x2, y1, y2 = math.huge, -math.huge, math.huge, -math.huge
            for _, q in ipairs(stroke.pts) do x1 = math.min(x1, q.x); x2 = math.max(x2, q.x); y1 = math.min(y1, q.y); y2 = math.max(y2, q.y) end
            if #stroke.pts < 2 or (x2 - x1 < 4 and y2 - y1 < 4) then stroke = nil; goto done end
        end
        if stroke.tool == 1 and pend then
            -- a box edit waits (green, the box in edit mode): a stroke drawn now corrects that line: the edit is written and stays dashed, the stroke draws
            -- on it and waits too; one Apply fixes box and line (his rule 13 Dec: edit mode is one mode, box and line)
            apply_pend(st.take, true)
            refresh_cache(st.take)
            if pend then stroke = nil; goto done end
        end
        if stroke.tool == 1 and not S.write_now then
            local ub = box_universe(st.take, n)
            if ub then
            local function stroke_span()          -- the ppq range of the stroke
                local x1, x2 = math.huge, -math.huge
                for _, p in ipairs(stroke.pts) do x1 = math.min(x1, p.x); x2 = math.max(x2, p.x) end
                return mapper.ppq(x1), mapper.ppq(x2)
            end
                do local f1, f2 = stroke_span(); ub = widened_universe(st.take, n, ub, f1, f2) end          -- the default box grows with the stroke
                -- the stroke waits for Apply: it is kept in ppq / value, only the part inside the box (the universe of the edit)
                local rh = view.rowHeight
                local base = mapper.y(n.pitch)
                C.RANGE = S.range
                local raw_pts = {}
                -- the stroke is cut at the edges of the box; where it crosses an edge a point is put exactly there (on the line you drew), so the
                -- written line follows your trajectory up to the edge and does not slope away from the last point inside
                local prev
                for _, p in ipairs(stroke.pts) do
                    local ppq = mapper.ppq(p.x)
                    local cur = { ppq = ppq, value = C.value_from_y(p.y, base, rh), alt = p.alt and true or false }
                    if prev then
                        for _, edge in ipairs({ ub.lo, ub.hi }) do
                            if (prev.ppq < edge and cur.ppq > edge) or (prev.ppq > edge and cur.ppq < edge) then
                                local t = (edge - prev.ppq) / (cur.ppq - prev.ppq)
                                raw_pts[#raw_pts + 1] = { ppq = edge, value = prev.value + (cur.value - prev.value) * t, alt = cur.alt }
                            end
                        end
                    end
                    if ppq >= ub.lo and ppq <= ub.hi then raw_pts[#raw_pts + 1] = { ppq = math.floor(ppq + 0.5), value = cur.value, alt = cur.alt } end
                    prev = cur
                end
                local clean = stroke_clean(raw_pts)
                if #clean < 2 then
                    S.status = "the stroke lies outside the box: widen the box first (Shift+Ctrl+Win drag, or the end handles)"
                    stroke = nil
                    goto done
                end
                refresh_cache(st.take)
                local key = bkey(st.take, n)
                if pstroke and pstroke.key == key then pstroke.pts = stroke_merge(pstroke.pts, clean)
                else pstroke = { take = st.take, key = key, hash = cache.hash, note = n, pts = clean, snap = S.sess_snap(st.take) } end
                if pstroke_trial(st.take) then
                    S.status = string.format("stroke written to the pitch bends in %.0f ms (%s), still green: Apply to finish it, Cancel to take it back; draw again to redo a stretch", S.t_trial or 0, S.chan_note or "")
                end
                stroke = nil
                goto done
            end
        end
        if stroke.tool == 1 then
            local ub = box_universe(st.take, n)
            if ub and not ub.custom then
            local function stroke_span()          -- the ppq range of the stroke
                local x1, x2 = math.huge, -math.huge
                for _, p in ipairs(stroke.pts) do x1 = math.min(x1, p.x); x2 = math.max(x2, p.x) end
                return mapper.ppq(x1), mapper.ppq(x2)
            end
                do local f1, f2 = stroke_span(); ub = widened_universe(st.take, n, ub, f1, f2) end          -- the default box grows with the stroke
                -- the default box is the universe of the edit: it grows with the stroke up to the neighbouring notes; what lies beyond is ignored
                local x1, x2 = mapper.x(ub.lo), mapper.x(ub.hi)
                local kept = {}
                for _, p in ipairs(stroke.pts) do if p.x >= x1 and p.x <= x2 then kept[#kept + 1] = p end end
                if #kept < 2 then
                    S.status = "the stroke lies outside the box and beyond the neighbouring notes: nothing to write"
                    stroke = nil
                    goto done
                end
                stroke.pts = kept
            end
            events = freehand_events(stroke.pts, n, mapper, view)
        elseif stroke.tool == 2 then
            events = { { ppq = n.s, value = 8192 }, { ppq = math.max(n.s, math.ceil(n.e) - 1), value = 8192 } }
        else
            events = {}
        end
        local vrange, vforced       -- the stretch to replace (nil: the tool decides), whether a range was given by the box
        local cbox = boxes[bkey(st.take, n)]
        cbox = cbox and cbox.lo and S.show_box and cbox or nil          -- the box the user made is the region of Freehand and Reset to Flat
        if stroke.tool == 2 and cbox then
            pend = nil
            flat_box(st.take, { note = n, lo = cbox.lo, hi = cbox.hi })
            stroke = nil
            goto done
        end
        if stroke.tool == 2 then
            local rlo = time_range(st.take, n)         -- nil: the whole note; false: refused below; a number: only inside the time selection
            if rlo == nil then
                local removed = reset_note(st.take, n)
                written = nil
                S.status = string.format("reset to flat: %d bends removed (the note's own, with its release tail)", removed)
                S.lim_note = ""
                stroke = nil
                goto done
            end
        end
        if #events > 0 then
            local drawn = vrange
            if stroke.tool == 1 then
                local x1, x2 = math.huge, -math.huge
                for _, p in ipairs(stroke.pts) do x1 = math.min(x1, p.x); x2 = math.max(x2, p.x) end
                drawn = { mapper.ppq(x1), mapper.ppq(x2) }
                if cbox then drawn = { math.max(drawn[1], cbox.lo), math.min(drawn[2], cbox.hi) } end   -- only inside the box
                if is_correction(st.take, n, drawn[1], drawn[2]) then vforced = true end          -- a correction: only the stretch drawn over is replaced
            end
            local before = events
            events = limited(st.take, n, events, drawn, vforced, nil, true, cbox and cbox.hi or nil)
            lead = stroke.tool == 1 and events == before       -- a whole-note stroke: neutral before the line starts
            if not events then
                S.status = S.lim_note or "nothing to change here"
                stroke = nil
                goto done
            end
            local ch = write_curve(st.take, n, events, stroke.tool == 2 and "flat" or "pitch curve", lead)
            if not ch then
                S.status = S.refused_msg()
                stroke = nil
                goto done
            end
            written = { note = n, events = written_events(st.take, n, ch, events[1] and events[1].ppq), t = reaper.time_precise(), hash = cache.hash }
            if stroke.tool == 1 then
                if lead and #stroke.pts >= 2 then raw_store(st.take, n, ch, stroke.pts, mapper, view.rowHeight)       -- keep the raw stroke: the clay
                else pers_set(st.take, "raw", note_key(st.take, n), nil) end
            end
            local what = ({ "wrote %d bends", "flat: %d bends" })[stroke.tool] or "wrote %d bends"
            S.status = string.format(what .. "; note channel %d -> %d%s", #events, n.ch + 1, ch + 1, ch ~= n.ch and " (moved: overlap)" or "")
        end
        stroke = nil
    end
    if stroke and stroke.bypass == nil then stroke.bypass = live_bypass end
    ::done::

    local now = reaper.time_precise()
    if stroke or now - last_draw > 0.15 then
        last_draw = now
        local show = stroke and stroke.note
        if not show then
            -- the note the cursor is over, so you can see where the script thinks it is
            if inside then show = pick_note(st.take, mapper, rx, ry) end
        end
        if stroke then written = nil end
        box_view = nil
        if cur_box then
            box_view = { note = cur_box.note, lo = cur_box.lo, hi = cur_box.hi, A = cur_box.A, At = cur_box.At, Ab = cur_box.Ab, b = cur_box, P = pend, hidden = (S.tool == 6) ~= (S.peek or false), waiting = pstroke ~= nil or paste ~= nil or (active and active.reduced and S.tool == 4) or (glide and glide.written) or false, sess = (S.sess ~= nil and S.tool ~= 6),
                         round_drag = (stroke and stroke.tool == 5 and stroke.kind == "move") or false }
            mouse_roll = inside and { x = rx, y = ry } or nil
            if stroke and stroke.tool == 5 and stroke.p and not pend then
                local pp = stroke.p
                box_view.P = { b = cur_box, lo2 = pp.lo2, hi2 = pp.hi2, kt = pp.ky, kb = pp.ky, dots = {} }
                box_view.dragging = true
            end
        end
        if not stroke then edge_snap_x = nil end
        endpt_view = nil          -- the red end point on the right edge of the box
        if cur_box and (S.tool == 1 or S.tool == 4) and S.enabled and not S.peek then
            local ex, ey = endpt_xy(st.take, mapper, cur_box)
            if stroke and stroke.tool == 8 then ey = C.y_from_value(stroke.v, mapper.y(cur_box.note.pitch), mapper.view.rowHeight) end
            local over = conn ~= nil or (stroke and stroke.tool == 8) or (S.tool == 4 and stroke and stroke.kind == "handle" and active and stroke.i == #active.ctl)
            if not stroke and inside and (S.in_edit or S.test_handles) and (rx - ex) ^ 2 + (ry - ey) ^ 2 <= 100 then over = true end          -- the pointer is on it, or it is being dragged
            endpt_view = { x = ex, y = ey, big = over and true or false, linked = pers_load(st.take).link[cur_box.note.s .. ":" .. cur_box.note.pitch] ~= nil }
            local dragging = (stroke and stroke.tool == 8) and stroke.snap_y or nil
            if (stroke and stroke.tool == 8) or (S.tool == 4 and stroke and stroke.kind == "handle" and active and stroke.i == #active.ctl) then
                local sy_ = dragging or (stroke.kind == "handle" and stroke.snap_y) or nil
                endpt_view.lines = sy_ and { { y = sy_ } } or {}
            end
        end
        refresh_cache(st.take)
        if written and written.hash ~= cache.hash then written = nil end      -- the MIDI changed since (a note moved by hand): the old yellow line goes
        S.rng = nil
        if show and S.limit then local lo, hi = time_range(st.take, show); if lo then S.rng = { lo, hi } end end
        green_range, green_note = nil, nil
        if pend and pend.pre and pend.pre.glo and (preview == nil or preview == pend.pre) then green_range, green_note = { pend.pre.glo, pend.pre.ghi }, pend.pre.note
        elseif pstroke and cur_box then green_range, green_note = { cur_box.lo, cur_box.hi }, cur_box.note
        elseif S.tool == 4 and active and active.take == st.take and active.reduced and active.pre then green_range, green_note = { active.lo, active.hi }, active.note end          -- thinned (and edited) handles wait for Apply: green
        local vconn = (S.tool == 6) ~= (S.peek or false)          -- the view drawn: Connect notes, or Freehand / Points (the momentary button swaps them)
        draw(st, mapper, show, stroke and (stroke.tool == 1 or stroke.kind == "draw" or (stroke.tool == 3 and not S.bypass and not stroke.weaker)) and stroke.pts or nil, not vconn and not S.peek and (preview or (pend and pend.pre) or (S.tool == 4 and active and active.reduced and active.take == st.take and active.pre) or written) or nil, S.show and faint_curves(st.take, mapper, st.w, vconn) or nil,
             S.tool == 4 and not S.peek and active and active.take == st.take and active or nil,
             S.show_sel and not vconn and selected_curves(st.take, (stroke and stroke.note) or (pend and pend.pre and find_note(st.take, pend.b.note))) or nil,
             S.snap and inside and snap_dots(mapper, rx, ry, 50) or nil, stroke and snap_hit or nil)
    end
end

local function import_menu(w)
    if ReaCatRx then          -- a curve from ReaCat / ReaNvelopes goes into the white box of the selected note
        local want_pick = false
        reaper.ImGui_SetNextItemWidth(ctx, w or 150)
        if reaper.ImGui_BeginCombo(ctx, "##importcurve", "Import curve") then
            if reaper.ImGui_Selectable(ctx, "Latest", false) then
                local taken, why = ReaCatRx.Picker.takeLatest({ kind = "curve" })
                if taken then import_req = taken else S.status = why or "nothing to take yet" end
            end
            if reaper.ImGui_Selectable(ctx, "ReaCat...", false) then want_pick = true end
            reaper.ImGui_EndCombo(ctx)
        end
        if want_pick then reaper.ImGui_OpenPopup(ctx, "##reacatmpe") end
        local taken = ReaCatRx.Picker.popup(ctx, ReaCatRx.st, "##reacatmpe", { kind = "curve", width = 680, noRange = true })
        if taken then import_req = taken end
    end
end
local function gui()
    S.page = S.page or "main"
    local on_settings = S.page == "settings"
    local on_history = S.page == "history"
    -- the title bar is the yellow of the written line while MPEcreator is ON (dark text on it), and the green of the waiting line while something
    -- waits for Apply or Cancel (a stroke, a paste, a box edit, a glide, thinned points): visible in a minimized window too
    local pushed = 0
    if S.enabled then
        local waiting = (pstroke or paste or pend or (glide and glide.written) or (active and active.reduced)) and true or false
        -- while something waits the title bar blinks in step with the Apply button (light green / dark green, 0.3 s each)
        local light = math.floor(reaper.time_precise() / 0.3) % 2 == 0
        local tcol = waiting and (light and 0x4CD964FF or 0x2E7D32FF) or isel and 0x40C8FFFF or 0xD9BE6AFF
        for _, c in ipairs({ reaper.ImGui_Col_TitleBg(), reaper.ImGui_Col_TitleBgActive(), reaper.ImGui_Col_TitleBgCollapsed() }) do
            reaper.ImGui_PushStyleColor(ctx, c, tcol); pushed = pushed + 1
        end
        reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Text(), (waiting and not light) and 0xFFFFFFFF or 0x202020FF); pushed = pushed + 1
    end
    -- ONE size for every page and mode, 350 x 400 (S.win_w, S.win_h): a native window that changes size is rebuilt by REAPER/ReaImGui on Linux
    -- (it vanished for a moment and came back), so the size never changes. Settings (and History when its list is long) scroll.
    local flags = reaper.ImGui_WindowFlags_NoResize()
    if not on_settings and not on_history then flags = flags | reaper.ImGui_WindowFlags_NoScrollbar() end
    do
        local key = S.page .. (S.tool == 6 and "c" or "f")
        if S.win_key and S.win_key ~= key then S.win_hold = 6 end
        S.win_key = key
        if S.win_pos and (S.win_hold or 0) > 0 then
            reaper.ImGui_SetNextWindowPos(ctx, S.win_pos[1], S.win_pos[2], reaper.ImGui_Cond_Always())
            S.win_hold = S.win_hold - 1
        end
        reaper.ImGui_SetNextWindowSize(ctx, S.win_w, S.win_h, reaper.ImGui_Cond_Always())
    end
    local visible, open = reaper.ImGui_Begin(ctx, S.rs.number and ("MPEcreator #" .. S.rs.number .. "###MPEcreator_rs") or "MPEcreator", true, flags)
    if pushed > 0 then reaper.ImGui_PopStyleColor(ctx, pushed) end
    if visible then
        if (S.win_hold or 0) == 0 then S.win_pos = { reaper.ImGui_GetWindowPos(ctx) } end
        do          -- "tjingboem productions" in grey at the right of the title bar, like the other tools
            local label = "tjingboem productions"
            local dl = reaper.ImGui_GetForegroundDrawList(ctx)
            local wx, wy = reaper.ImGui_GetWindowPos(ctx)
            local ww = reaper.ImGui_GetWindowWidth(ctx)
            local lw, lh = reaper.ImGui_CalcTextSize(ctx, label)
            local th = reaper.ImGui_GetFrameHeight(ctx)
            reaper.ImGui_DrawList_AddText(dl, wx + ww - lw - 30, wy + (th - lh) * 0.5, S.enabled and 0x5A4A10FF or 0x8C8C8CFF, label)
        end
        local function push(list)
            for _, p in ipairs(list) do reaper.ImGui_PushStyleColor(ctx, p[1](), p[2]) end
            return #list
        end
        local function tip(text) if reaper.ImGui_IsItemHovered(ctx) then reaper.ImGui_SetTooltip(ctx, text) end end
        local function width(w) reaper.ImGui_SetNextItemWidth(ctx, w) end
        local function rounded(f, ...)          -- every slider has round ends (and a round grab)
            reaper.ImGui_PushStyleVar(ctx, reaper.ImGui_StyleVar_FrameRounding(), 10)
            reaper.ImGui_PushStyleVar(ctx, reaper.ImGui_StyleVar_GrabRounding(), 10)
            local r1, r2 = f(ctx, ...)
            reaper.ImGui_PopStyleVar(ctx, 2)
            return r1, r2
        end
        local function slider_int(...) return rounded(reaper.ImGui_SliderInt, ...) end
        local function slider_dbl(...) return rounded(reaper.ImGui_SliderDouble, ...) end
        -- ---------- the main page: every widget sits where the layout (MPEcreator_layout.lua, made from ReaLayout) puts it ----------
        local LAY = S.lay
        local part = S.tool == 6 and LAY.connect or LAY.freehand
        local SET = LAY.settings
        local function el(id, t) if t then return t[id] end return part[id] or LAY.common[id] end
        local function put(id, f, t)          -- the widget of that id at its place (nothing when the layout does not have it); t = another layout part
            local e = el(id, t)
            if not e then return nil end
            reaper.ImGui_SetCursorPos(ctx, e.x, e.y)
            return f(e)
        end
        local function label(id, fallback, t)          -- the text of the layout; true when it was clicked (a label works like the widget)
            local e = el(id, t)
            if not e then return false end
            reaper.ImGui_SetCursorPos(ctx, e.x, e.y)
            reaper.ImGui_Text(ctx, e.text or fallback or "")
            return reaper.ImGui_IsItemClicked(ctx, 0)
        end
        local function lines(list)
            local dl = reaper.ImGui_GetWindowDrawList(ctx)
            local wx, wy = reaper.ImGui_GetWindowPos(ctx)
            for _, l in ipairs(list or {}) do reaper.ImGui_DrawList_AddLine(dl, wx + l.x, wy + l.y + 0.5, wx + l.x + l.w, wy + l.y + 0.5, 0x6E6E8080, 1) end
        end
        local function settings_page()          -- the Settings page: every widget where the layout (settings part) puts it
            local function chk(cid, lid, hid, v, tp)          -- checkbox + its label; returns the new value
                local nv = v
                put(cid, function() local _, c = reaper.ImGui_Checkbox(ctx, hid, v); nv = c; if tp then tip(tp) end end, SET)
                if label(lid, nil, SET) then nv = not v end
                return nv
            end
            local function sli(id, lid, hid, v, lo, hi, tp, dbl, fmt)          -- slider + its label; returns the new value
                local nv = v
                put(id, function(e)
                    width(e.w)
                    local _, x
                    if dbl then _, x = slider_dbl(hid, v, lo, hi, fmt) else _, x = slider_int(hid, v, lo, hi) end
                    nv = x; if tp then tip(tp) end
                end, SET)
                if lid then label(lid, nil, SET) end
                return nv
            end
            -- the page has a "<" button in the top left corner that goes back to the main page
            if not SET.btn_back then SET.btn_back = { x = 10, y = 30, w = 30, h = 19 } end
            put("btn_back", function(e)
                if reaper.ImGui_Button(ctx, "<##back", e.w, e.h) then S.page = "main" end
                tip("Back to the main page")
            end, SET)
            label("hdr_general", nil, SET); label("hdr_keys", nil, SET)
            for i = 1, 4 do
                put("rad_mod" .. i, function() if reaper.ImGui_RadioButton(ctx, "##mod" .. i, S.mod == i) then S.mod = i end
                    if i == 1 then tip("Ctrl and Alt are the base here, so Shift takes the role of Alt (the opposite) and Win the role of Ctrl (the box).") end
                    if i == 4 then tip("Meant for Windows and Mac users (there the Win key is not free). Pick an F-key that REAPER and the system do not use;\non a Mac, hold fn too unless the F-keys are set as standard function keys. Untested outside Linux.") end end, SET)
                if label("lbl_mod" .. i, nil, SET) then S.mod = i end
            end
            if S.mod ~= (tonumber(reaper.GetExtState("MPEcreator", "mod")) or 3) then reaper.SetExtState("MPEcreator", "mod", tostring(S.mod), true) end
            if S.mod == 4 then
                local fk = sli("sld_fkey", nil, "##fkey", S.fkey, 1, 19, string.format("F-key (F1 ... F19). Hold F%d and press the left mouse button. Ctrl, Alt and Shift keep their meaning.", S.fkey))
                if fk ~= S.fkey then S.fkey = fk; reaper.SetExtState("MPEcreator", "fkey", tostring(fk), true) end
            end
            local rg = sli("sld_range", "lbl_range", "##range", S.range, 1, 96); S.range = rg
            if rg ~= saved_range then saved_range = rg; reaper.SetExtState("MPEcreator", "range", tostring(rg), true) end
            local ru = chk("chk_tick", "lbl_tick", "##tick", S.runup, "A first note at the very start of its item gets one tick of room before it for its bend:\nthe item is made one tick longer on the left and everything inside moves one tick later.")
            if ru ~= S.runup then S.runup = ru; reaper.SetExtState("MPEcreator", "runup", ru and "1" or "0", true) end
            local kc_ = chk("chk_keep_ch", "lbl_keep_ch", "##keepch", S.keep_channels, cache.mpe_like and "This take already looks like MPE: notes keep their channels." or nil)
            if kc_ ~= S.keep_channels then S.keep_channels = kc_; reaper.SetExtState("MPEcreator", "keep_ch", kc_ and "1" or "0", true) end
            S.members_only = chk("chk_members", "lbl_members", "##members", S.members_only)
            local lp = sli("sld_lift", "lbl_lift", "##lift", S.lift_preset, 1, 10)
            if lp ~= S.lift_preset then S.lift_preset = lp; reaper.SetExtState("MPEcreator", "lift_preset", tostring(lp), true) end
            label("hdr_overlay", nil, SET)
            S.xoff = sli("sld_xoff", "lbl_xoff", "##xoff", S.xoff, -100, 100)
            S.yoff = sli("sld_yoff", "lbl_yoff", "##yoff", S.yoff, -150, 150)
            put("btn_default_box", function(e) if reaper.ImGui_Button(ctx, "Back to the default box", e.w, e.h) then boxes = {} end; tip("Forgets the boxes you made; no MIDI changes.") end, SET)
            lines(SET.seps)
            label("hdr_freehand", nil, SET)
            S.smooth_btn = sli("sld_smooth_btn", "lbl_smooth_btn", "##smoothbtn", S.smooth_btn, 0, 100, "The Smooth button on the roll smooths the line inside the box by this value.")
            S.snap_r = sli("sld_snap_dist", "lbl_snap_dist", "##snapdist", S.snap_r, 1, 30)
            S.limit = chk("chk_limit", "lbl_limit", "##limit", S.limit, "Freehand and Points only: a stroke or an edit is cut at the edges of the time selection.")
            local sr_ = chk("chk_release_line", "lbl_release_line", "##relline", S.show_release, "After a note the last pitch is held for the release time and then goes back to neutral.\nThat long flat line and the drop are written in the pitch bend lane either way; this only draws them on the piano roll.")
            if sr_ ~= S.show_release then S.show_release = sr_; reaper.SetExtState("MPEcreator", "show_release", sr_ and "1" or "0", true) end
            if not SET.chk_chancol then          -- not in his layout yet: under the release time
                SET.chk_chancol = { x = 10, y = 568, w = 19, h = 19 }
                SET.lbl_chancol = { x = 33, y = 571, w = 200, h = 13, text = "Curves in the colours of the channels" }
            end
            local cc_ = chk("chk_chancol", "lbl_chancol", "##chancol", S.chan_col, "A written curve takes the colour of its note's channel, from the MIDI editor's default color map\n(Preferences > MIDI editor). Green still means: waiting for Apply. Off, or no color map set: yellow.")
            if cc_ ~= S.chan_col then S.chan_col = cc_; reaper.SetExtState("MPEcreator", "chan_color", cc_ and "1" or "0", true) end
            S.hold_on = chk("chk_hold", "lbl_hold", "##hold", S.hold_on)
            if S.hold_on then S.hold_s = sli("sld_release_time", "lbl_release_time", "##holdtime", S.hold_s, 0.2, 8, "Not used by Connect notes: a connection stays on the pitch it arrived at.", true, "%.1f") end
            local bottom = 0
            for k, e in pairs(SET) do if type(e) == "table" and e.y and k ~= "seps" then bottom = math.max(bottom, e.y + (e.h or 0)) end end
            if reaper.GetExtState("MPEcreator", "diag") == "1" then          -- hidden: for finding problems (ExtState MPEcreator / diag = 1)
                reaper.ImGui_SetCursorPos(ctx, 10, bottom + 12)
                reaper.ImGui_Text(ctx, string.format("mouse/key state: %d (1 left, 4 ctrl, 8 shift, 16 alt, 32 win)", S.keys or 0))
                reaper.ImGui_Text(ctx, string.format("editor time base: %s (%s)", tostring(S.tb), S.tb and (C.beats({ timebase = S.tb }) and "beats" or "seconds") or "?"))
                reaper.ImGui_Text(ctx, string.format("last write %.0f ms; preview refresh %.0f ms; box preview %.0f ms (%d CC events)", S.t_write or 0, S.t_cache or 0, S.t_prev or 0, S.n_events or 0))
                reaper.ImGui_Text(ctx, string.format("Undo steps since the script started: %d (last: %s)", undo_count, undo_last))
                reaper.ImGui_Text(ctx, (S.raw_state or "") .. "   " .. (S.lim_note or ""))
                if reaper.ImGui_Button(ctx, "Capture##dcapture", 78, 19) then reaper.SetExtState("MPEcreator", "cmd", "capture", false) end
                tip("Writes the curve of the selected note at every step of the edit (the History) to a file in the captures folder, for Claude to look at. Press it right after something went wrong. Changes nothing.")
                bottom = reaper.ImGui_GetCursorPosY(ctx) - 12
            end
            reaper.ImGui_SetCursorPos(ctx, 8, bottom + 11)
            reaper.ImGui_Dummy(ctx, SET.width - 16 - 14, 1)
        end
        if not on_settings and not on_history then
            if S.tool == 2 or S.tool == 3 then S.tool = 1 end
            if S.tool == 1 or S.tool == 4 then S.fp = S.tool end
            local fp_on = S.tool ~= 6
            put("chk_on", function() local _, en = reaper.ImGui_Checkbox(ctx, "##on", S.enabled); S.enabled = en end)
            if label("lbl_on", "On") then S.enabled = not S.enabled end
            put("btn_settings", function(e)
                local n = push({ { reaper.ImGui_Col_Button, 0x4A6FA5FF } })
                if reaper.ImGui_Button(ctx, "Settings", e.w, e.h) then S.page = "settings" end
                reaper.ImGui_PopStyleColor(ctx, n)
            end)
            if not LAY.common.btn_history then LAY.common.btn_history = { x = 214, y = 27, w = 61, h = 19 } end          -- (left of Settings; the layout can move it)
            put("btn_history", function(e)
                local n = push({ { reaper.ImGui_Col_Button, 0x4A6FA5FF } })
                if reaper.ImGui_Button(ctx, "History", e.w, e.h) then S.page = "history" end
                reaper.ImGui_PopStyleColor(ctx, n)
                tip("The steps of the edit that goes on: go back or forward to any step")
            end)
            -- two systems, each with a selection circle: Freehand / Points (a dropdown, they share the white box; yellow circle) and Connect notes (a system of its own; red circle)
            local function circle(id, on, col)
                reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_CheckMark(), col)
                local hit = put(id, function() return reaper.ImGui_RadioButton(ctx, "##" .. id, on) end)
                reaper.ImGui_PopStyleColor(ctx, 1)
                return hit
            end
            if circle("rad_fp", fp_on, 0xF2D13AFF) then S.tool = S.fp or 1 end
            put("cmb_mode", function(e)
                width(e.w)
                if reaper.ImGui_BeginCombo(ctx, "##mode", S.fp == 4 and "Points" or "Freehand") then
                    if reaper.ImGui_Selectable(ctx, "Freehand", S.tool == 1) then S.tool = 1 end
                    if reaper.ImGui_Selectable(ctx, "Points", S.tool == 4) then S.tool = 4 end
                    reaper.ImGui_EndCombo(ctx)
                end
                tip("Freehand and Points work in the white box.\nDraw with Shift+Win. Alt while drawing smooths only that stretch.")
            end)
            if circle("rad_connect", not fp_on, 0xE53935FF) then S.tool = 6 end
            tip("Connect notes (red line): select notes (Shift+Win click); a red line runs over each note.\nDrag the red end spot; click it, or drag it near the ring, to snap it to the pitch where the next curve starts.\nThe curve presets are the buttons at the top of the roll. Apply or Cancel.")
            if label("lbl_connect", "Connect notes") then S.tool = 6 end
            lines(LAY.common.seps); lines(part.seps)
            if part ~= LAY.connect then lines(LAY.connect.seps) end          -- the line above the red status box, at the Connect notes place in every mode
            if S.tool ~= 6 then
                local pts = S.tool == 4
                reaper.ImGui_BeginDisabled(ctx, pts)          -- smoothing belongs to Freehand strokes; Points has handles
                put("sld_smooth", function(e) width(e.w); local _, sa = slider_int("##smooth", S.smooth_amt, 0, 100); if not pts then S.smooth_amt = sa end end)
                label("lbl_smooth", "Smoothing (%)")
                reaper.ImGui_EndDisabled(ctx)
                reaper.ImGui_BeginDisabled(ctx, not pts)          -- thinning belongs to Points
                put("sld_reduce", function(e) width(e.w); local _, rd = slider_int("##reduce", S.reduce, 0, 100); if pts then S.reduce = rd end end)
                reaper.ImGui_EndDisabled(ctx)
                tip("Points: thins the points inside the box (the two ends stay); the result waits for Apply or Cancel.\nDrag a handle; drag the curve up/down to bend a segment; double-click the curve to add a handle;\nAlt-click a handle deletes it; drag elsewhere to draw a new curve.")
                reaper.ImGui_BeginDisabled(ctx, not pts)
                label("lbl_reduce", "Reduce points (%)")
                reaper.ImGui_EndDisabled(ctx)
                put("cmb_import", function(e) import_menu(e.w) end)
            else
                local function save_ac()
                    reaper.SetExtState("MPEcreator", "ac_a", tostring(S.ac_seed_a), true); reaper.SetExtState("MPEcreator", "ac_b", tostring(S.ac_seed_b), true)
                    reaper.SetExtState("MPEcreator", "ac_c", tostring(S.ac_seed_c), true); reaper.SetExtState("MPEcreator", "ac_reach", tostring(S.ac_reach), true)
                    reaper.SetExtState("MPEcreator", "ac_skip", tostring(S.ac_skip), true)
                    local t = {}
                    for _, sh in ipairs(S.ac_list) do if S.ac_shapes[sh[1]] then t[#t + 1] = sh[1] end end
                    reaper.SetExtState("MPEcreator", "ac_shapes", table.concat(t, ","), true)
                end
                for _, sd in ipairs({ { "A", "ac_seed_a", "which note glides to which later note" }, { "B", "ac_seed_b", "the shape of each glide" }, { "C", "ac_seed_c", "which notes get no glide" } }) do
                    local key = sd[2]
                    put("inp_seed" .. sd[1], function(e)
                        width(e.w)
                        local ch, v = reaper.ImGui_InputInt(ctx, "##" .. key, S[key], 0, 0)
                        if ch then S[key] = math.max(0, math.min(9999, v)); save_ac() end
                        if reaper.ImGui_IsItemHovered(ctx) then          -- the scroll wheel over the field: up = one more, down = one less (0 to 9999)
                            local wheel = reaper.ImGui_GetMouseWheel and reaper.ImGui_GetMouseWheel(ctx) or 0
                            if wheel ~= 0 then S[key] = math.max(0, math.min(9999, S[key] + (wheel > 0 and 1 or -1))); save_ac() end
                        end
                        tip("Seed " .. sd[1] .. ": " .. sd[3] .. ".\nThe scroll wheel over the field changes it by one.\n0 = a new random seed every time (the seeds used are in the red line when it is made).")
                    end)
                    label("lbl_seed" .. sd[1], "")
                    put("btn_dice" .. sd[1], function(e)
                        if reaper.ImGui_Button(ctx, "Dice##" .. key, e.w, e.h) then S[key] = math.floor(reaper.time_precise() * 1000 + #key * 31) % 9999 + 1; save_ac() end
                        tip("A new seed " .. sd[1] .. ". Nothing is connected until you press Connect!")
                    end)
                end
                put("sld_reach", function(e) width(e.w); local cr, rv = slider_int("##reach", S.ac_reach, 1, 8); if cr then S.ac_reach = rv; save_ac() end; tip("How many notes ahead a connection may go.") end)
                label("lbl_reach", "Reach")
                put("sld_skip", function(e) width(e.w); local cs, sv = slider_int("##skip", S.ac_skip, 0, 100); if cs then S.ac_skip = sv; save_ac() end end)
                label("lbl_skip", "Unconnected (%)")
                -- the five shapes: one toggle button each with a small drawing of the curve; dark red = the shape may be chosen (layout ids shape1..shape5,
                -- else a row of 44 x 30 buttons from the place of chk_shape1)
                local function smoother(u) return u * u * u * (u * (6 * u - 15) + 10) end
                local function steep_s(u) return 0.5 * (smoother(u) + smoother(smoother(u))) end
                local function reverse_s(y)          -- the mirror image of the steep S (steep ends, flat middle), by bisection
                    local lo, hi = 0, 1
                    for _ = 1, 24 do local m = (lo + hi) / 2; if steep_s(m) < y then lo = m else hi = m end end
                    return (lo + hi) / 2
                end
                local SHAPE_F = {          -- drawn stronger than the real presets, so that the small pictures are easy to tell apart
                    straight = function(u) return u end,
                    ease_in = function(u) return u * u * u end,
                    ease_out = function(u) return 1 - (1 - u) ^ 3 end,
                    s_curve = steep_s,
                    s_reverse = reverse_s,
                }
                local base = el("chk_shape1")
                for i, sh in ipairs(S.ac_list) do
                    local e = el("shape" .. i) or (base and { x = base.x + (i - 1) * 48, y = base.y, w = 44, h = 30 })
                    if e then
                        local on = S.ac_shapes[sh[1]]
                        reaper.ImGui_SetCursorPos(ctx, e.x, e.y)
                        local n = on and push({ { reaper.ImGui_Col_Button, 0x8E1B1BFF }, { reaper.ImGui_Col_ButtonHovered, 0xA32424FF }, { reaper.ImGui_Col_ButtonActive, 0x771515FF } }) or 0          -- a dark red
                        reaper.ImGui_PushStyleVar(ctx, reaper.ImGui_StyleVar_FrameRounding(), 9)          -- rounded edges
                        if reaper.ImGui_Button(ctx, "##shape" .. i, e.w, e.h) then S.ac_shapes[sh[1]] = not on; save_ac() end
                        reaper.ImGui_PopStyleVar(ctx, 1)
                        if n > 0 then reaper.ImGui_PopStyleColor(ctx, n) end
                        tip(sh[2])
                        local x0, y0 = reaper.ImGui_GetItemRectMin(ctx)
                        local x1, y1 = reaper.ImGui_GetItemRectMax(ctx)
                        local dl = reaper.ImGui_GetWindowDrawList(ctx)
                        local f, col = SHAPE_F[sh[1]], on and 0xFFFFFFFF or 0xB0B0B0FF
                        local m, px, py = 5, nil, nil
                        for k = 0, 16 do
                            local u = k / 16
                            local cx, cy = x0 + m + (x1 - x0 - 2 * m) * u, y1 - m - (y1 - y0 - 2 * m) * f(u)
                            if px then reaper.ImGui_DrawList_AddLine(dl, px, py, cx, cy, col, 2) end
                            px, py = cx, cy
                        end
                    end
                end
                put("btn_diceall", function(e)
                    if reaper.ImGui_Button(ctx, "Dice all", e.w, e.h) then
                        local t = math.floor(reaper.time_precise() * 1000)
                        S.ac_seed_a, S.ac_seed_b, S.ac_seed_c = t % 9999 + 1, (t * 7 + 13) % 9999 + 1, (t * 13 + 29) % 9999 + 1
                        save_ac()          -- only new seeds; Connect! makes the connections (his rule, 16 Dec 2026)
                    end
                    tip("Three new seeds. Nothing is connected until you press Connect!")
                end)
                put("rad_pitch", function() if reaper.ImGui_RadioButton(ctx, "##pitch", S.glide_order == "pitch") then S.glide_order = "pitch"; reaper.SetExtState("MPEcreator", "glide_order", "pitch", true) end end)
                tip("Order of the connections: by pitch for notes that start together.")
                if label("lbl_pitch", "by pitch") then S.glide_order = "pitch"; reaper.SetExtState("MPEcreator", "glide_order", "pitch", true) end
                put("rad_seq", function() if reaper.ImGui_RadioButton(ctx, "##seq", S.glide_order == "sequence") then S.glide_order = "sequence"; reaper.SetExtState("MPEcreator", "glide_order", "sequence", true) end end)
                tip("Order of the connections: the order in which you selected the notes.")
                if label("lbl_seq", "by selection order") then S.glide_order = "sequence"; reaper.SetExtState("MPEcreator", "glide_order", "sequence", true) end
                put("btn_connect", function(e)
                    if reaper.ImGui_Button(ctx, "Connect!", e.w, e.h) then S.ac_req = true end
                    tip("Connects the selected notes with the seeds above (the same seeds give the same connections).")
                end)
            end
        end
        local function status_box(sx, sy, sw, sh)          -- the red status text, centred line by line in its box; a faint grey X when there is nothing to say
            local pushed_f = status_font and (pcall(reaper.ImGui_PushFont, ctx, status_font, 15))
            reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Text(), 0xD03030FF)
            local msg = S.status or ""
            reaper.ImGui_SetCursorPos(ctx, sx, sy)
            if msg == "" then          -- a big grey X from corner to corner of the status box: this space is empty on purpose
                local dl = reaper.ImGui_GetWindowDrawList(ctx)
                local wx, wy = reaper.ImGui_GetWindowPos(ctx)
                local x0, y0, x1, y1 = wx + sx, wy + sy, wx + sx + sw, wy + sy + sh
                reaper.ImGui_DrawList_AddLine(dl, x0, y0, x1, y1, 0x6E6E6E70, 1)
                reaper.ImGui_DrawList_AddLine(dl, x0, y1, x1, y0, 0x6E6E6E70, 1)
            else          -- the message is centred: broken into lines by words, every line in the middle of the box
                local function tw(t) local ok, w = pcall(reaper.ImGui_CalcTextSize, ctx, t); return ok and w or #t * 8 end
                local lines_, cur = {}, ""
                for para in (msg .. "\n"):gmatch("([^\n]*)\n") do          -- a new line in the message stays a new line
                    cur = ""
                    for word in para:gmatch("%S+") do
                        local try = cur == "" and word or (cur .. " " .. word)
                        if cur ~= "" and tw(try) > sw then lines_[#lines_ + 1] = cur; cur = word else cur = try end
                    end
                    lines_[#lines_ + 1] = cur
                end
                local lh = reaper.ImGui_GetTextLineHeight and (reaper.ImGui_GetTextLineHeight(ctx) - 1) or 14          -- lines close together (no item spacing), so four fit in the box
                for k, l in ipairs(lines_) do
                    reaper.ImGui_SetCursorPos(ctx, sx + (sw - tw(l)) / 2, sy + (k - 1) * lh)
                    reaper.ImGui_Text(ctx, l)
                end
            end
            reaper.ImGui_SetCursorPos(ctx, 8, sy + sh - 1)
            reaper.ImGui_Dummy(ctx, sw, 1)
            reaper.ImGui_PopStyleColor(ctx)
            if pushed_f then reaper.ImGui_PopFont(ctx) end
        end
        local function history_page()          -- the History page: the steps of the edit session; a click goes to that step
            local HL = LAY.history or {}
            local function at(id, d) local e = HL[id] or d; reaper.ImGui_SetCursorPos(ctx, e.x, e.y); return e end
            local back = at("btn_back", { x = 10, y = 30, w = 30, h = 19 })
            if reaper.ImGui_Button(ctx, "<##hback", back.w, back.h) then S.page = "main" end
            tip("Back to the main page")
            local tt = at("lbl_title", { x = 50, y = 33 })
            reaper.ImGui_Text(ctx, S.tool == 6 and "Connect notes" or "Edit")
            tip(S.tool == 6 and "The history of the connections: every Connect!, shape, end spot or arrow drag" or "The history of the edit: every stroke, handle change, import, paste or clear until Apply or Cancel")
            local sess = S.tool == 6 and S.gsess or S.sess          -- Connect notes has its own history (the connections)
            local past = false
            if not sess and S.tool ~= 6 and S.sess_past then sess = S.sess_past; sess.pos = #sess.hist; past = true end          -- the history after Apply: a click goes back into edit mode at that step
            local function cmd_btn(id, label, hid, d, cmd, enabled)
                local e = at(id, d)
                if not enabled then reaper.ImGui_BeginDisabled(ctx) end
                if reaper.ImGui_Button(ctx, label .. hid, e.w, e.h) then reaper.SetExtState("MPEcreator", "cmd", cmd, false) end
                if not enabled then reaper.ImGui_EndDisabled(ctx) end
            end
            local waiting = S.tool ~= 6 and (pstroke or paste or pend) and true or false
            cmd_btn("btn_undo", "Undo", "##hundo", { x = 112, y = 30, w = 50, h = 19 }, past and sess and ("hist_" .. (sess.pos - 1)) or "undo_box", sess and (sess.pos > 1 or waiting))
            cmd_btn("btn_redo", "Redo", "##hredo", { x = 166, y = 30, w = 48, h = 19 }, "redo_hist", sess and sess.pos < #sess.hist and not waiting and not past)
            cmd_btn("btn_apply", "Apply", "##happly", { x = 218, y = 30, w = 56, h = 19 }, "apply_box", sess ~= nil and not past)
            cmd_btn("btn_cancel", "Cancel", "##hcancel", { x = 278, y = 30, w = 60, h = 19 }, "cancel_box", sess ~= nil and not past)
            local lst = HL.list or { x = 8, y = 62, w = S.win_w - 16, h = 200 }
            reaper.ImGui_SetCursorPos(ctx, lst.x, lst.y)
            if reaper.ImGui_BeginChild(ctx, "##histlist", lst.w, lst.h) then
                if not sess and S.tool == 6 then
                    reaper.ImGui_TextWrapped(ctx, "No connections are waiting. Press Connect! on the main page: every Connect!, shape, end spot or arrow drag then shows here as a step.")
                elseif not sess then
                    reaper.ImGui_TextWrapped(ctx, "No edit is going on. Draw a stroke, import a curve, press Clear curve or press Edit on the main page: the steps of the edit then show here.")
                else
                    for i = 1, #sess.hist do
                        if waiting and i > sess.pos then break end          -- (the steps ahead go as soon as the waiting step is kept)
                        local e = sess.hist[i]
                        local ahead = i > sess.pos
                        local col = ahead and 0x8C8C8CFF or (e.applied and 0xF0D040FF) or nil          -- applied steps in yellow, like a written line
                        if col then reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Text(), col) end
                        local what = e.name == "start" and "start (the take as it was)" or e.applied and "applied" or ((e.note and (e.note .. "   ") or "") .. e.name)
                        local txt = string.format("%d   %s%s", i, what, i == sess.pos and not waiting and "   <" or "")
                        if reaper.ImGui_Selectable(ctx, txt .. "##h" .. i, i == sess.pos and not waiting) then reaper.SetExtState("MPEcreator", "cmd", "hist_" .. i, false) end
                        if col then reaper.ImGui_PopStyleColor(ctx, 1) end
                    end
                    if waiting then
                        reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Text(), 0x4CD964FF)
                        local wname = pend and "box edit" or paste and "paste" or (pstroke and (pstroke.label or "stroke")) or "step"
                        local wn = S.note_label(sess.take)
                        reaper.ImGui_Selectable(ctx, string.format("%d   %s%s (waiting)   <##hw", sess.pos + 1, wn and (wn .. "   ") or "", wname), true)
                        reaper.ImGui_PopStyleColor(ctx, 1)
                    end
                end
                reaper.ImGui_EndChild(ctx)
            end
            -- (the Capture button moved to the diagnostics of the Settings page, 18 Dec 2026, his decision: it is for finding problems only)
            local sb = HL.status or { x = 8, y = lst.y + lst.h + 6, w = S.win_w - 16, h = 66 }
            status_box(sb.x, sb.y, sb.w, sb.h)          -- the same red box as on the main page
        end
        if on_settings or S.test_both then settings_page() end
        if on_history or S.test_both then history_page() end
        if not on_settings and not on_history then
            -- the main page has the size of its contents: the red line sits where the layout puts it; a last item at the bottom right fixes the window size
            local e = LAY.connect.status or part.status          -- one place in both modes: where Connect notes has it (his choice)
            status_box(e and e.x or 8, e and e.y or 194, e and e.w or 344, e and e.h or 66)
        end
        reaper.ImGui_End(ctx)
    end
    return open
end

local function main()
    local open = gui()
    if open and S.rs.close_asked() then open = false end
    frame()
    if open then reaper.defer(main) else remove_overlay() end
end
reaper.atexit(remove_overlay)
if MPECREATOR_TEST then MPECREATOR_TEST.written = function() return written end; MPECREATOR_TEST.sel = function() return sel_cache.list end
    MPECREATOR_TEST.active = function() return active end; MPECREATOR_TEST.box = function() return box_view end; MPECREATOR_TEST.pend = function() return pend end; MPECREATOR_TEST.forget = function() PERS = {} end; MPECREATOR_TEST.conn = function() return conn end; MPECREATOR_TEST.rs = S.rs; S.test_both = true; S.test_handles = true; MPECREATOR_TEST.S = function() return S end; MPECREATOR_TEST.links = function() local n = 0; for _ in pairs(pers_load(cache.take).link) do n = n + 1 end; return n end; MPECREATOR_TEST.sel_fix = function() return sel_fix end; MPECREATOR_TEST.reset_boxes = function() S.sess = nil; S.sess_past = nil; boxes = {}; isel = nil; conn = nil; last_sel = nil; detach_press = false; box_memo = { key = nil, box = nil } end; MPECREATOR_TEST.write_now = function(v) S.write_now = v end; MPECREATOR_TEST.runup = function(v) S.runup = v and true or false end; MPECREATOR_TEST.show_box = function(v) if v ~= nil then S.show_box = v end; return S.show_box end; MPECREATOR_TEST.pstroke = function() return pstroke end; MPECREATOR_TEST.endpt = function() if endpt_view then return endpt_view.x, endpt_view.y end end; MPECREATOR_TEST.status = function() return S.status end; MPECREATOR_TEST.import = function(t) import_req = t end; MPECREATOR_TEST.assign = function() assign_req = true end; MPECREATOR_TEST.glide_all = function() glide_req = true end; MPECREATOR_TEST.autoconnect = function(a, b, c, reach, skip) S.ac_seed_a, S.ac_seed_b, S.ac_seed_c = a, b, c; S.ac_reach, S.ac_skip = reach or 3, skip or 0; S.ac_req = true end; MPECREATOR_TEST.preset = function(n) glide_preset_req = n end; MPECREATOR_TEST.glide = function() return glide, glide_draw end
    MPECREATOR_TEST.roundtrip = function(ctl) return dec_ctl(enc_ctl(ctl)) end; MPECREATOR_TEST.activate = function(take, note) activate(take, note) return active.ctl end end   -- for tests/mock_reaper.lua only
main()
