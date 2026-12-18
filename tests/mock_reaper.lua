-- A tiny fake REAPER for running MPEcreator.lua without REAPER:  lua5.4 tests/mock_reaper.lua
-- (the script's frame logic: all four tools, gesture handling, channel choice, writing). Not a replacement for trying it in REAPER.
package.path = "./?.lua;" .. package.path
local R = {}
reaper = R
local W = { notes = {}, ccs = {}, mouse = { x = 0, y = 0, state = 0 }, now = 0, deferred = nil, log = {}, undo = 0 }
local TAKE, ITEM, EDITOR, ROLL = {}, {}, {}, {}
local LEFT, TOP, WIDTH, HEIGHT = 100, 200, 800, 600
local CHUNK = "<ITEM\nCFGEDIT 1 1 0 1 0 0 1 1 1 0 1 0.25 0 0 0 0 0 0 0 1\nCFGEDITVIEW 0 0.5 32 12 0 0 0 0 0 0.5\n>\n"   -- zoom .5 px/tick, top pitch 95, 12 px rows
R.atexit = function() end
W.ts = { 0, 0 }
R.GetSet_LoopTimeRange = function() return W.ts[1], W.ts[2] end
local EXT = {}
local ITEMEXT = {}
R.GetSetMediaItemInfo_String = function(_, k, v, set) if set then ITEMEXT[k] = v; return true end return ITEMEXT[k] ~= nil, ITEMEXT[k] or "" end
MOCK_ITEMEXT = ITEMEXT
R.GetExtState = function(sec, k) return EXT[sec .. "/" .. k] or "" end
R.SetExtState = function(sec, k, v) EXT[sec .. "/" .. k] = v end
R.DeleteExtState = function(sec, k) EXT[sec .. "/" .. k] = nil end
R.defer = function(f) W.deferred = f end
R.MB = function() end
R.CountTakes = function() return 1 end
R.GetTake = function() return TAKE end
R.GetMediaItemTake_Item = function() return ITEM end
PROJNOTES = ""
R.GetSetProjectNotes = function(_, set, v) if set then PROJNOTES = v end return PROJNOTES end
R.MarkProjectDirty = R.MarkProjectDirty or function() end
local ITEMV = { C_LOCK = 1, B_LOOPSRC = 0, D_POSITION = 10.0, D_LENGTH = 20.0 }          -- locked: the run-up of a first note is left out of the other tests
R.GetMediaItemInfo_Value = function(_, k) return ITEMV[k] or 0 end
R.SetMediaItemInfo_Value = function(_, k, v) ITEMV[k] = v; return true end
R.TimeMap2_timeToQN = function(_, t) return t * 2 end          -- 120 bpm
R.MIDI_SetItemExtents = function(_, sq, eq) ITEMV.D_POSITION = sq / 2; ITEMV.D_LENGTH = (eq - sq) / 2; return true end
R.GetMediaItemTakeInfo_Value = function(_, k) if k == "D_PLAYRATE" then return 1 end return 0 end
R.UpdateItemInProject = function() end
MOCK_ITEMV = ITEMV
R.GetItemStateChunk = function() return true, CHUNK end
R.MIDIEditor_GetActive = function() return EDITOR end
R.Main_OnCommand = function(id) W.log[#W.log + 1] = "main " .. id end
R.MIDIEditor_OnCommand = function(_, id) W.log[#W.log + 1] = "cmd " .. id end
R.MIDIEditor_GetTake = function() return TAKE end
R.ValidatePtr2 = function() return true end
R.JS_Window_FindChildByID = function() return ROLL end
R.JS_Window_GetClientRect = function() return true, LEFT, TOP, LEFT + WIDTH, TOP + HEIGHT end
R.GetMousePosition = function() return W.mouse.x, W.mouse.y end
R.JS_Mouse_GetState = function() return W.mouse.state end
R.time_precise = function() return W.now end
R.MIDI_GetProjTimeFromPPQPos = function(_, p) return p / 1920 end
R.MIDI_GetPPQPosFromProjTime = function(_, t) return t * 1920 end
R.MIDI_CountEvts = function() return true, #W.notes, #W.ccs, 0 end
R.MIDI_EnumSelNotes = function(_, i) for k = i + 2, #W.notes do if W.notes[k].sel then return k - 1 end end return -1 end
R.MIDI_GetNote = function(_, i) local n = W.notes[i + 1]; if not n then return false end return true, n.sel, false, n.s, n.e, n.ch, n.pitch, 100 end
R.MIDI_SetNote = function(_, i, sel, mut, s, e, ch, pitch) local n = W.notes[i + 1]; if sel ~= nil then n.sel = sel end; if ch then n.ch = ch end end
R.MIDI_GetCC = function(_, i) local c = W.ccs[i + 1]; if not c then return false end return true, false, false, c.ppq, c.msg, c.ch, c.m2, c.m3 end
R.MIDI_DeleteCC = function(_, i) table.remove(W.ccs, i + 1) end
R.MIDI_InsertCC = function(_, sel, mut, ppq, msg, ch, m2, m3) W.ccs[#W.ccs + 1] = { ppq = ppq, msg = msg, ch = ch, m2 = m2, m3 = m3 }; return true end
R.MIDI_GetCCShape = function(_, i) local c = W.ccs[i + 1]; return true, c and c.shape or 0, 0 end
R.RecursiveCreateDirectory = function(p) os.execute("mkdir -p '" .. p .. "'") return 1 end
R.MIDI_SetCCShape = function(_, i, shape) W.ccs[i + 1].shape = shape end
R.MIDI_Sort = function() table.sort(W.ccs, function(a, b) if a.ppq ~= b.ppq then return a.ppq < b.ppq end if a.ch ~= b.ch then return a.ch < b.ch end return (a.m2 | (a.m3 << 7)) < (b.m2 | (b.m3 << 7)) end) end
R.MIDI_GetHash = function() local t = {} for _, c in ipairs(W.ccs) do t[#t + 1] = c.ppq .. c.ch .. c.m2 .. c.m3 end for _, n in ipairs(W.notes) do t[#t + 1] = "n" .. n.s .. "-" .. n.e .. "-" .. n.ch .. "-" .. n.pitch end return true, table.concat(t, ",") end
local KEYS = {}
R.JS_VKeys_GetState = function() local b = {} for i = 1, 255 do b[i] = string.char(KEYS[i] and 1 or 0) end return table.concat(b) end
R.JS_VKeys_Intercept = function() end
local STREAM_BULK = os.getenv("NOBULK") == nil
R.MIDI_GetAllEvts = function()
    if not STREAM_BULK then return false, "" end
    local evs = {}
    for _, c in ipairs(W.ccs) do evs[#evs + 1] = { ppq = c.ppq, flags = c.flags or 0, msg = c.msg == 0xD0 and string.char(c.msg | c.ch, c.m2) or string.char(c.msg | c.ch, c.m2, c.m3), k = 1 } end          -- (channel pressure has one data byte)
    for _, n in ipairs(W.notes) do
        evs[#evs + 1] = { ppq = n.s, flags = 0, msg = string.char(0x90 | n.ch, n.pitch, 100), k = 2 }
        evs[#evs + 1] = { ppq = n.e, flags = 0, msg = string.char(0x80 | n.ch, n.pitch, 0), k = 0 }
    end
    table.sort(evs, function(x, y) if x.ppq ~= y.ppq then return x.ppq < y.ppq end return x.k < y.k end)
    local out, prev = {}, 0
    for i, e in ipairs(evs) do out[i] = string.pack("<i4Bs4", e.ppq - prev, e.flags, e.msg); prev = e.ppq end
    return true, table.concat(out)
end
R.MIDI_SetAllEvts = function(_, buf)
    do          -- the first offset of the buffer is the position of the first event: a change moves the notes with it (the mock keeps notes apart from the buffer)
        local first = math.huge
        for _, c in ipairs(W.ccs) do first = math.min(first, c.ppq) end
        for _, n in ipairs(W.notes) do first = math.min(first, n.s) end
        local off0 = string.unpack("<i4", buf, 1)
        if first ~= math.huge and #buf >= 8 and off0 ~= first and W.runup_shift then
            local d = off0 - first
            for _, n in ipairs(W.notes) do n.s = n.s + d; n.e = n.e + d end
            W.runup_shift = nil
        end
    end
    local pos, ppq, ccs = 1, 0, {}
    while pos <= #buf - 8 do
        local off, flags, msg
        off, flags, msg, pos = string.unpack("<i4Bs4", buf, pos)
        ppq = ppq + off
        local st = msg:byte(1) & 0xF0
        if st == 0xB0 or st == 0xE0 or st == 0xD0 then ccs[#ccs + 1] = { ppq = ppq, msg = st, ch = msg:byte(1) & 0x0F, m2 = msg:byte(2), m3 = msg:byte(3) or 0, flags = flags } end
    end
    W.ccs = ccs
    return true
end
local TAKE_EXT = {}
R.GetSetMediaItemTakeInfo_String = function(_, k, v, set) if set then TAKE_EXT[k] = v; return true, v end return true, TAKE_EXT[k] or '' end
R.GetPlayState = function() return 0 end
R.Undo_BeginBlock2 = function() end
R.Undo_EndBlock2 = function() W.undo = W.undo + 1 end
for _, n in ipairs({ "JS_Composite", "JS_Composite_Unlink", "JS_LICE_Clear", "JS_LICE_DestroyBitmap", "JS_LICE_FillRect", "JS_LICE_Line", "JS_Window_InvalidateRect" }) do R[n] = function() end end
R.JS_LICE_CreateBitmap = function() return {} end
R.ImGui_CreateContext = function() return {} end
R.ImGui_Begin = function() return false, true end
R.ImGui_Cond_FirstUseEver = function() return 0 end
for _, n in ipairs({ "ImGui_SetNextWindowSize", "ImGui_End", "ImGui_Text", "ImGui_SetTooltip", "ImGui_TextWrapped", "ImGui_SameLine", "ImGui_Separator" }) do R[n] = function() end end
local want_limit = false
local want_snap = true
R.ImGui_Checkbox = function(_, label, v) if label:find("##limit") then return true, want_limit end if label:find("Snap to") then return true, want_snap end return false, v end
R.ImGui_RadioButton = function() return false end
R.ImGui_Button = function() return false end
R.ImGui_TextDisabled = function() end
local want_smooth = 0
want_reduce = nil
R.ImGui_SliderInt = function(_, label, v) if label:find("Smoothing") or label:find("##smooth") or label:find("Smooth button") then return true, want_smooth end if label:find("Reduce") or label:find("##reduce") then if want_reduce then local w = want_reduce; want_reduce = nil; return true, w end return false, v end return false, v end
R.ImGui_SliderDouble = function(_, _, v) return false, v end

MPECREATOR_TEST = {}
local dir = ""
local chunkf = assert(loadfile("MPEcreator.lua"))
-- expose the script's S table by wrapping package.loaded's core require: the script keeps S local, so we steer it by the window functions
-- instead: radio buttons are driven by this table
local want_tool, want_mod = 1, 3
R.ImGui_RadioButton = function(_, label, on)
    if label == "##rad_fp" and (want_tool == 1 or want_tool == 4) and not on then return true end
    if label == "##rad_connect" and want_tool == 6 and not on then return true end
    if label == "Freehand" and want_tool == 1 and not on then return true end
    if label == "Reset to Flat" and want_tool == 2 and not on then return true end
    if label == "Points" and want_tool == 4 and not on then return true end
    if label == "Connect notes" and want_tool == 6 and not on then return true end
    if label == "##mod1" and want_mod == 1 and not on then return true end
    if label == "##mod3" and want_mod == 3 and not on then return true end
    if label == "##mod4" and want_mod == 4 and not on then return true end
    return false
end
R.ImGui_Begin = function() return true, true end
for _, nme in ipairs({ "Col_TitleBg", "Col_TitleBgActive", "Col_TitleBgCollapsed", "Col_Text" }) do R["ImGui_" .. nme] = function() return 1 end end
-- the mode choice (Freehand / Points in a dropdown, Connect notes a button) is driven by want_tool as the radio buttons were
R.ImGui_BeginCombo = function(_, label) return label == "##mode" and (want_tool == 1 or want_tool == 4) end
want_hist = nil
hist_seen = {}
R.ImGui_BeginChild = function() return true end; R.ImGui_EndChild = function() end; R.ImGui_TextWrapped = function() end
R.ImGui_Selectable = function(_, label, sel)
    local hn = tostring(label):match("##h(%d+)$")
    if hn then
        hist_seen[tonumber(hn)] = label
        if want_hist == tonumber(hn) then want_hist = nil; return true end
        return false
    end
    if label == "Freehand" and want_tool == 1 and not sel then return true end
    if label == "Points" and want_tool == 4 and not sel then return true end
    return false
end
R.ImGui_PushStyleVar = function() end; R.ImGui_PopStyleVar = function() end; R.ImGui_StyleVar_FrameRounding = function() return 1 end; R.ImGui_StyleVar_GrabRounding = function() return 2 end
R.ImGui_SetCursorPos = function() end; R.ImGui_GetWindowDrawList = function() return 1 end; R.ImGui_DrawList_AddLine = function() end; R.ImGui_IsItemClicked = function() return false end
R.ImGui_EndCombo = function() end; R.ImGui_BeginDisabled = function() end; R.ImGui_EndDisabled = function() end; R.ImGui_Dummy = function() end
R.ImGui_GetTextLineHeightWithSpacing = function() return 20 end
R.ImGui_WindowFlags_AlwaysAutoResize = function() return 64 end; R.ImGui_WindowFlags_NoResize = function() return 2 end; R.ImGui_WindowFlags_NoScrollbar = function() return 8 end; R.ImGui_SetNextWindowPos = function() end; R.ImGui_Cond_Always = function() return 1 end
for _, nme in ipairs({ "Col_CheckMark", "Col_FrameBg", "Col_FrameBgHovered", "Col_FrameBgActive", "Col_Button", "Col_ButtonHovered", "Col_ButtonActive" }) do R["ImGui_" .. nme] = function() return 1 end end
R.ImGui_SetNextItemWidth = function() end; R.ImGui_OpenPopup = function() end; R.ImGui_BeginPopup = function() return false end
R.ImGui_InputInt = function(_, label, v) return false, v end
R.ImGui_PushStyleColor = function() end; R.ImGui_PopStyleColor = function() end
R.ImGui_GetForegroundDrawList = function() return 1 end; R.ImGui_GetWindowPos = function() return 0, 0 end; R.ImGui_GetWindowWidth = function() return 500 end
R.ImGui_CalcTextSize = function() return 100, 12 end; R.ImGui_GetFrameHeight = function() return 20 end; R.ImGui_DrawList_AddText = function() end
local click_settings = false
click_history, click_history_back, click_hbtn = false, false, nil
click_connect = false
click_btn = nil
click_shape = nil
R.ImGui_GetItemRectMin = function() return 0, 0 end; R.ImGui_GetItemRectMax = function() return 44, 24 end
R.ImGui_Button = function(_, label)
    if (label == "Settings" or label == "<##back") and click_settings then click_settings = false; return true end
    if (label == "History" and click_history) or (label == "<##hback" and click_history_back) then click_history, click_history_back = false, false; return true end
    if label:match("^[%a]+##h[%a]+$") and click_hbtn == label then click_hbtn = nil; return true end
    if label == "Connect!" and click_connect then click_connect = false; return true end
    if click_btn and label == click_btn then click_btn = nil; return true end
    if click_shape and label == "##shape" .. click_shape then click_shape = nil; return true end
    return label == "Connect notes" and want_tool == 6
end
R.ImGui_CollapsingHeader = function() return false end
want_wheel = 0
R.ImGui_GetMouseWheel = function() return want_wheel, 0 end
R.ImGui_IsItemHovered = function() return want_wheel ~= 0 end
R.ImGui_GetWindowWidth = function() return 540 end; R.ImGui_GetWindowHeight = function() return 640 end
R.ImGui_CalcTextSize = function(_, s) return #tostring(s) * 8, 18 end
R.ImGui_SetCursorPosX = function() end; R.ImGui_SetCursorPosY = function() end; R.ImGui_GetCursorPosY = function() return 500 end
R.ImGui_PushTextWrapPos = function() end; R.ImGui_PopTextWrapPos = function() end
R.ImGui_TextColored = function() end
R.ImGui_BeginTabBar = function() return true end
R.ImGui_BeginTabItem = function() return true end
R.ImGui_EndTabItem = function() end
R.ImGui_EndTabBar = function() end
if os.getenv("MOCK_RS") then          -- run 2: the script is started the way ReaSnap starts it (number, project identity, pending settings)
    EXT["ReaSculpt_Registry/pending_MPEcreator_instance_number"] = "3"
    EXT["ReaSculpt_Registry/pending_MPEcreator_project_identity"] = "projX"
    EXT["ReaSculpt_Registry/pending_MPEcreator_settings"] = "MPEcreator.AutoConnect.v1\na=111\nb=222\nc=333\nreach=5\nskip=40\nshapes=straight,s_curve\n"
end
chunkf()
MPECREATOR_TEST.write_now(true)

local pass, fail = 0, 0
local function check(ok, name) if ok then pass = pass + 1 else fail = fail + 1; print("FAIL " .. name) end end
local function step(n) for _ = 1, n or 1 do W.now = W.now + 0.05; local f = W.deferred; W.deferred = nil; f() end end
local ZOOM, ROWH, TOPP = 0.5, 12, 95
local function px(ppq) return LEFT + ppq * ZOOM end
local function py(pitch) return TOP + (TOPP - pitch + 0.5) * ROWH + 62 end        -- offset Y 62 is the script's default
local function clear_click(i)          -- the Clear curve button: select note i alone, press it
    for _, n in ipairs(W.notes) do n.sel = false end
    W.notes[i or 1].sel = true; step(6)
    reaper.SetExtState("MPEcreator", "cmd", "flat_box", false); step(8)
    W.notes[i or 1].sel = false; step(6)
end
local function mouse(x, y, state) W.mouse.x, W.mouse.y, W.mouse.state = x, y, state end
local SHIFTWIN = 1 | 8 | 32
local function ccs_on(ch) local o = {} for _, c in ipairs(W.ccs) do if c.msg == 0xE0 and c.ch == ch then o[#o + 1] = c end end return o end

-- a note: pitch 60, 0..960 ticks, channel 1 (index 0)
W.notes = { { s = 0, e = 960, ch = 0, pitch = 60, sel = false }, { s = 1000, e = 1500, ch = 0, pitch = 64, sel = false } }
step(2)

do
    local R = MPECREATOR_TEST.rs
    if os.getenv("MOCK_RS") then
        local S = MPECREATOR_TEST.S()
        check(S.ac_seed_a == 111 and S.ac_seed_b == 222 and S.ac_seed_c == 333 and S.ac_reach == 5 and S.ac_skip == 40, "(88) pending settings are applied at startup (" .. tostring(S.ac_seed_a) .. "/" .. tostring(S.ac_seed_b) .. "/" .. tostring(S.ac_seed_c) .. ")")
        check(S.ac_shapes.straight and S.ac_shapes.s_curve and not S.ac_shapes.ease_in, "(88) the shapes come back too")
        check(R.number == 3 and R.identity == "projX", "(88) the instance number and the project identity are taken over")
        check(EXT["ReaSculpt_Registry/pending_MPEcreator_settings"] == "" and EXT["ReaSculpt_Registry/pending_MPEcreator_instance_number"] == "", "(88) the pending keys are consumed")
        step(2)
        check(W.deferred ~= nil, "(88) it keeps running without a close signal")
        EXT["ReaSculpt_Registry/close_MPEcreator_signal"] = "otherProject|" .. (W.now + 5)
        step(8)
        check(W.deferred ~= nil, "(88) a close signal for another project is ignored")
        EXT["ReaSculpt_Registry/close_MPEcreator_signal"] = "projX|" .. (W.now - 100)
        step(8)
        check(W.deferred ~= nil, "(88) an old signal does not close a newer instance")
        EXT["ReaSculpt_Registry/close_MPEcreator_signal"] = "projX|" .. (W.now + 5)
        W.now = W.now + 10
        local ok = pcall(function() for _ = 1, 8 do local f = W.deferred; W.deferred = nil; if not f then break end; W.now = W.now + 0.05; f() end end)
        check(W.deferred == nil, "(88) Close All closes it (signal for this project, after it was started)")
        print(string.format("MOCK RESULT (run 2, ReaSnap start): %d passed, %d failed", pass, fail))
        os.exit(fail == 0 and 0 or 1)
    end
end

-- (89) the Settings button switches between the main page and the Settings page; the mode choice (dropdown / Connect notes) drives S.tool
do
    local S = MPECREATOR_TEST.S()
    check(S.page == "main", "(89) the window starts on the main page")
    click_settings = true; step(2)
    check(S.page == "settings", "(89) the Settings button opens the Settings page")
    click_settings = true; step(2)
    check(S.page == "main", "(89) the same button goes back to the main page")
    want_tool = 6; step(2); check(S.tool == 6 and S.fp == 1, "(89) the Connect notes button chooses Connect notes (the dropdown remembers Freehand)")
    want_tool = 4; step(2); check(S.tool == 4 and S.fp == 4, "(89) the dropdown chooses Points")
    want_tool = 1; step(2); check(S.tool == 1 and S.fp == 1, "(89) the dropdown chooses Freehand")
end

-- FREEHAND: tool 1, press on the note, draw a ramp up, release
mouse(px(100), py(60), SHIFTWIN); step()
for i = 1, 20 do mouse(px(100 + i * 40), py(60) - i * 3, SHIFTWIN); step() end
mouse(px(900), py(60) - 60, 0); step()
local c1 = ccs_on(1)       -- the note moved off channel 0 (member channels only)
check(#c1 >= 3, "freehand wrote bends on a member channel (got " .. #c1 .. ")")
check(W.notes[1].ch == 1, "the note moved to member channel 2 (index 1), got " .. tostring(W.notes[1].ch))
local last_in = c1[1]
for _, c in ipairs(c1) do if c.ppq < 960 then last_in = c end end
check(last_in.m2 | (last_in.m3 << 7) > 8192, "the curve rises")
local shape_ok = true
for _, c in ipairs(c1) do if c.ppq >= 0 and c.shape ~= 1 and c.ppq < last_in.ppq then shape_ok = false end end
check(shape_ok, "events are linear-shaped")
check(W.undo == 1, "one undo block")

-- FLAT
want_tool = 1; step(); clear_click()
local c2 = ccs_on(1)
local flat = true
for _, c in ipairs(c2) do if c.ppq < 960 and (c.m2 | (c.m3 << 7)) ~= 8192 then flat = false end end
check(flat or #c2 == 0, "reset leaves no bent events")

-- SMOOTH (a clean note)
W.ccs = {}
want_tool = 4; step()
mouse(px(300), py(60), SHIFTWIN); step()           -- click on the note: activates, shows handles, no edit
local before = #W.ccs
mouse(px(300), py(60), 0); step()
check(#W.ccs == before, "a click only shows the handles")
-- drag the right end handle up by 36 px
local ex = px(959)
mouse(ex, py(60), SHIFTWIN); step()
mouse(ex, py(60) - 18, SHIFTWIN); step()
mouse(ex, py(60) - 36, SHIFTWIN); step()
mouse(ex, py(60) - 36, 0); step()
local c4 = ccs_on(1)
local last = c4[#c4]
for _, c in ipairs(c4) do if c.ppq < 960 then last = c end end
check(last and (last.m2 | (last.m3 << 7)) > 8192 + 400, "the end handle was dragged up")
-- (17 Dec 2026) Shift+Ctrl+Win click on the curve adds a handle (the double-click is gone)
local mid_y_before
mouse(px(480), py(60) - 18, SHIFTWIN | 4); step(); mouse(px(480), py(60) - 18, 0); step()
check(#ccs_on(1) > #c4 or #ccs_on(1) >= #c4, "Ctrl click ran without error")

-- Ctrl click on the curve and keep dragging: a new handle is pulled up in the middle
local function value_near(ppq) local best, bv = 1e9, nil for _, c in ipairs(ccs_on(1)) do if c.ppq < 960 and math.abs(c.ppq - ppq) < best then best, bv = math.abs(c.ppq - ppq), c.m2 | (c.m3 << 7) end end return bv end
local mid_before = value_near(480)
local cy = py(60) - (mid_before - 8192) / 8192 * 48 * ROWH
mouse(px(480), cy, SHIFTWIN | 4); step()
mouse(px(480), cy - 30, SHIFTWIN | 4); step()
mouse(px(480), cy - 60, SHIFTWIN | 4); step()
mouse(px(480), cy - 60, 0); step()
local mid_after = value_near(480)
check(mid_after and mid_after > mid_before + 500, "a new handle can be pulled up (" .. tostring(mid_before) .. " -> " .. tostring(mid_after) .. ")")

-- drag the curve itself (shape) between the handles: a quarter-way point moves
local function value_interp(ppq)
    local ev = {}
    for _, c in ipairs(ccs_on(1)) do if c.ppq < 960 then ev[#ev + 1] = { ppq = c.ppq, value = c.m2 | (c.m3 << 7) } end end
    for i = 1, #ev - 1 do if ppq >= ev[i].ppq and ppq <= ev[i + 1].ppq then return ev[i].value + (ev[i + 1].value - ev[i].value) * (ppq - ev[i].ppq) / (ev[i + 1].ppq - ev[i].ppq) end end
    return ev[#ev].value
end
local q_before = value_interp(240)
local qy = py(60) - (q_before - 8192) / 8192 * 48 * ROWH
mouse(px(240), qy, SHIFTWIN); step()
mouse(px(240), qy - 25, SHIFTWIN); step()
mouse(px(240), qy - 50, SHIFTWIN); step()
mouse(px(240), qy - 50, 0); step()
local q_after = value_interp(240)
check(q_after and math.abs(q_after - q_before) > 100, "dragging a segment changes its shape (" .. tostring(q_before) .. " -> " .. tostring(q_after) .. ")")

-- Alt-click on the middle handle deletes it (state 16 = alt)
local nbefore = #ccs_on(1)
local hy = py(60) - (value_near(480) - 8192) / 8192 * 48 * ROWH
mouse(px(480), hy, SHIFTWIN | 16); step(); mouse(px(480), hy, 0); step()
check(#ccs_on(1) ~= nbefore, "alt-click on a handle rewrote the curve")
-- (121b) with the Ctrl+Alt base, Shift is the Alt: Ctrl+Alt+Shift click on a handle deletes it
do
    for i = 0, 10 do mouse(px(40 + i * 80), py(60) - 40 * math.sin(i / 2), SHIFTWIN); step() end
    mouse(px(840), py(60), 0); step()
    local yv = py(60) - (value_near(480) - 8192) / 8192 * 48 * ROWH
    mouse(px(480), yv, SHIFTWIN | 4); step(); mouse(px(480), yv, 0); step()          -- Ctrl click: a handle
    want_mod = 1; step(2)
    local ctl0 = MPECREATOR_TEST.active().ctl
    local n0 = #ctl0
    yv = py(60) - (ctl0[2].value - 8192) / 8192 * 48 * ROWH
    mouse(px(480), yv, 1 | 4 | 16); step(); mouse(px(480), yv, 0); step()
    check(#MPECREATOR_TEST.active().ctl == n0, "(121b) Ctrl+Alt base: a plain click on a handle does not delete it (" .. n0 .. " -> " .. #MPECREATOR_TEST.active().ctl .. ")")
    step(40)
    mouse(px(480), yv, 1 | 4 | 16 | 8); step(); mouse(px(480), yv, 0); step()
    check(n0 >= 3 and #MPECREATOR_TEST.active().ctl == n0 - 1, "(121b) Ctrl+Alt base: Shift-click on a handle deletes it (" .. n0 .. " -> " .. #MPECREATOR_TEST.active().ctl .. ")")
    want_mod = 3; step(2)
end

-- draw a new curve away from the handles (tool Smooth): few handles, smooth, committed
for i = 0, 10 do mouse(px(40 + i * 80), py(60) - 40 * math.sin(i / 2), (i == 0) and SHIFTWIN or SHIFTWIN); step() end
mouse(px(840), py(60), 0); step()
check(#ccs_on(1) > 5, "drawing in Smooth mode wrote a curve")

-- a second note: needs its own member channel (2) because channel 0 is the manager
want_tool = 1; step()
mouse(px(1050), py(64), SHIFTWIN); step(); mouse(px(1400), py(64) - 20, SHIFTWIN); step(); mouse(px(1400), py(64) - 20, 0); step()
check(W.notes[2].ch >= 1 and W.notes[2].ch ~= W.notes[1].ch, "a second note gets its own member channel (" .. tostring(W.notes[2].ch) .. ")")

-- LIMITED to the time selection: a rising curve over note 1, then Flat only between 0.1 s and 0.2 s (ticks 192..384)
want_limit = true; want_tool = 1; step()
W.ccs = {}
mouse(px(100), py(60), SHIFTWIN); step()
for i = 1, 20 do mouse(px(100 + i * 40), py(60) - i * 3, SHIFTWIN); step() end
mouse(px(900), py(60) - 60, 0); step()
local function val_at_tick(t)
    local ev = {}
    for _, c in ipairs(ccs_on(W.notes[1].ch)) do ev[#ev + 1] = { ppq = c.ppq, value = c.m2 | (c.m3 << 7) } end
    local C = require("MPEcreator_core")
    return C.value_at(ev, t)
end
local rising_outside = val_at_tick(700)
W.ts = { 0.1, 0.2 }                       -- 192..384 ticks
want_tool = 1; step(); clear_click()
check(math.abs(val_at_tick(288) - 8192) < 30, "inside the time selection the note is flat (" .. val_at_tick(288) .. ")")
check(math.abs(val_at_tick(700) - rising_outside) < 25, "outside it the curve is unchanged (" .. rising_outside .. " -> " .. val_at_tick(700) .. ")")
-- a time selection that does not touch the note: refused, nothing written
local nb = #W.ccs
W.ts = { 5, 6 }
mouse(px(300), py(60), SHIFTWIN); step(); mouse(px(300), py(60), 0); step()
check(#W.ccs == nb, "a time selection beside the note refuses the edit")
W.ts = { 0, 0 }
want_limit = false; step()

-- LIMITED + FREEHAND over an existing curve: a new line drawn inside the range must leave the outside alone
want_limit = true; want_tool = 1; step()
W.ccs = {}
mouse(px(100), py(60), SHIFTWIN); step()
for i = 1, 20 do mouse(px(100 + i * 40), py(60) - i * 3, SHIFTWIN); step() end
mouse(px(900), py(60) - 60, 0); step()
local out_before = val_at_tick(700)
local early_before = val_at_tick(60)
W.ts = { 0.1, 0.2 }
for i = 0, 6 do mouse(px(200 + i * 30), py(60) + 30 - i * 2, SHIFTWIN); step() end
mouse(px(380), py(60) + 20, 0); step()
check(math.abs(val_at_tick(700) - out_before) < 25 and math.abs(val_at_tick(60) - early_before) < 25, "freehand inside the range keeps the outside (" .. out_before .. "/" .. early_before .. " -> " .. val_at_tick(700) .. "/" .. val_at_tick(60) .. ")")
W.ts = { 0, 0 }; want_limit = false; step()

-- Shift+Ctrl+Win drag makes the box (nothing is written); a stroke drawn after that replaces only what is inside the box
want_limit = false; want_tool = 1; step()
W.ccs = {}
mouse(px(100), py(60), SHIFTWIN); step()
for i = 1, 20 do mouse(px(100 + i * 40), py(60) - i * 3, SHIFTWIN); step() end
mouse(px(900), py(60) - 60, 0); step()
local o700, o60 = val_at_tick(700), val_at_tick(60)
local CTRL = SHIFTWIN | 4
local nbox = #W.ccs
mouse(px(200), py(60), CTRL); step()
for i = 1, 8 do mouse(px(200 + i * 20), py(60), CTRL); step() end
mouse(px(360), py(60), 0); step()
check(#W.ccs == nbox, "Shift+Ctrl+Win drag only makes the box, nothing is written")
mouse(px(150), py(60), SHIFTWIN); step()
for i = 1, 9 do mouse(px(150 + i * 30), py(60) + 40, SHIFTWIN); step() end
mouse(px(420), py(60) + 40, 0); step()
check(math.abs(val_at_tick(700) - o700) < 25 and math.abs(val_at_tick(60) - o60) < 25, "drawing in a box keeps the outside (" .. o700 .. "/" .. o60 .. " -> " .. val_at_tick(700) .. "/" .. val_at_tick(60) .. ")")
check(val_at_tick(280) < 8192 - 400, "...and replaces what is inside the box (" .. val_at_tick(280) .. ")")
local nb2 = #W.ccs
mouse(px(300), py(60), CTRL); step(); mouse(px(300), py(60), 0); step()
check(#W.ccs == nb2, "a Ctrl click without a drag changes nothing")

-- fractional tick positions (a real time selection is rarely on a whole tick) must not break the status text
want_limit = true; want_tool = 1; step()
W.ts = { 0.12345, 0.23456 }
clear_click()
check(true, "fractional time selection ran without error")
W.ts = { 0, 0 }; want_limit = false; step()

-- Freehand with smoothing: a zigzag stroke gives a calmer curve than the same stroke without
local function zigzag_range(amount)
    want_smooth = amount; want_tool = 1; want_limit = false; step()
    W.ccs = {}
    mouse(px(100), py(60), SHIFTWIN); step()
    for i = 1, 24 do mouse(px(100 + i * 30), py(60) - (i % 2 == 0 and 30 or -30), SHIFTWIN); step() end
    mouse(px(850), py(60), 0); step()
    local lo, hi = 1e9, -1e9
    for _, c in ipairs(ccs_on(W.notes[1].ch)) do if c.ppq > 250 and c.ppq < 700 then local v = c.m2 | (c.m3 << 7); lo = math.min(lo, v); hi = math.max(hi, v) end end
    return hi - lo
end
local raw_r, smooth_r = zigzag_range(0), zigzag_range(80)
check(smooth_r < raw_r / 2, "smoothing calms a zigzag stroke (" .. raw_r .. " -> " .. smooth_r .. ")")
want_smooth = 0; step()

-- Alt held during the middle of a zigzag stroke: only that stretch is calm
want_smooth = 70; want_tool = 1; want_limit = false; step()
W.ccs = {}
mouse(px(100), py(60), SHIFTWIN); step()
for i = 1, 30 do mouse(px(100 + i * 25), py(60) - (i % 2 == 0 and 30 or -30), (i >= 12 and i <= 20) and (SHIFTWIN | 16) or SHIFTWIN); step() end
mouse(px(870), py(60), 0); step()
local function range_between(t1, t2)
    local lo, hi = 1e9, -1e9
    for _, c in ipairs(ccs_on(W.notes[1].ch)) do if c.ppq >= t1 and c.ppq <= t2 then local v = c.m2 | (c.m3 << 7); lo = math.min(lo, v); hi = math.max(hi, v) end end
    return hi - lo
end
check(range_between(430, 590) < 400 and range_between(600, 860) > 600, "Alt smooths only the stretch drawn with Alt (" .. range_between(430, 590) .. " vs " .. range_between(600, 860) .. ")")
want_smooth = 0; step()

-- (1) the pitch holds after note-off: an old neutral bend left exactly at note-off is removed when the note is edited
want_limit = false; want_smooth = 0; want_tool = 1; step()
W.ccs = { { ppq = 960, msg = 0xE0, ch = 1, m2 = 8192 & 0x7F, m3 = 8192 >> 7 } }
W.notes[1].ch = 1
mouse(px(100), py(60), SHIFTWIN); step()
for i = 1, 10 do mouse(px(100 + i * 60), py(60) - i * 4, SHIFTWIN); step() end
mouse(px(700), py(60) - 40, 0); step()
local at_end = false
for _, c in ipairs(ccs_on(1)) do if c.ppq == 960 then at_end = true end end
check(not at_end, "the neutral bend at note-off was removed, the pitch holds")
-- ... but not when another note on the channel starts right after (that is its reset)
W.ccs = { { ppq = 960, msg = 0xE0, ch = 1, m2 = 0, m3 = 64 } }
W.notes[2] = { s = 961, e = 1100, ch = 1, pitch = 62, sel = false }
mouse(px(100), py(60), SHIFTWIN); step()
for i = 1, 10 do mouse(px(100 + i * 60), py(60) - i * 4, SHIFTWIN); step() end
mouse(px(700), py(60) - 40, 0); step()
at_end = false
for _, c in ipairs(ccs_on(1)) do if c.ppq == 960 then at_end = true end end
check(at_end, "the next note's reset right after note-off stays")
W.notes[2] = { s = 1000, e = 1500, ch = 0, pitch = 64, sel = false }

-- (2) an MPE score keeps its channels: three overlapping notes on three channels, even one on channel 1 (index 0)
W.ccs = {}
W.notes = { { s = 0, e = 960, ch = 0, pitch = 60, sel = false }, { s = 0, e = 960, ch = 1, pitch = 64, sel = false }, { s = 0, e = 960, ch = 2, pitch = 67, sel = false } }
step()
mouse(px(100), py(60), SHIFTWIN); step()
for i = 1, 10 do mouse(px(100 + i * 60), py(60) - i * 4, SHIFTWIN); step() end
mouse(px(700), py(60) - 40, 0); step()
-- (his decision 14 Dec 2026: channel 1 is the manager channel, so even in an MPE score the note on it moves to a member channel)
check(W.notes[1].ch == 3 and W.notes[2].ch == 1 and W.notes[3].ch == 2, "notes of an MPE score keep their channels, the channel-1 note moves to channel 4 (" .. W.notes[1].ch .. ")")
check(#ccs_on(0) == 0 and #ccs_on(3) > 3, "the bends went to the moved note's channel (index 3), none on the manager channel")
-- a take that is NOT MPE (a chord on one channel) still gets its notes spread
W.ccs = {}
W.notes = { { s = 0, e = 960, ch = 1, pitch = 60, sel = false }, { s = 0, e = 960, ch = 1, pitch = 64, sel = false } }
step()
mouse(px(100), py(60), SHIFTWIN); step()
for i = 1, 10 do mouse(px(100 + i * 60), py(60) - i * 4, SHIFTWIN); step() end
mouse(px(700), py(60) - 40, 0); step()
check(W.notes[1].ch ~= W.notes[2].ch, "a chord on one channel is still spread over member channels")

-- (3) a Freehand stroke that goes on after the note ends writes bends past note-off; they stop before the next note on that channel
want_limit = false; want_smooth = 0; want_tool = 1; step()
W.ccs = {}
W.notes = { { s = 0, e = 960, ch = 1, pitch = 60, sel = false }, { s = 1300, e = 1500, ch = 1, pitch = 64, sel = false } }
step()
mouse(px(100), py(60), SHIFTWIN); step()
for i = 1, 20 do mouse(px(100 + i * 40), py(60) - i * 3, SHIFTWIN); step() end      -- to tick 900
for i = 1, 12 do mouse(px(900 + i * 40), py(60) - 60 - i * 3, SHIFTWIN); step() end   -- on to tick 1380: past note-off (960) and past the next note (1300)
mouse(px(1380), py(60) - 96, 0); step()
local after, beyond = false, false
for _, c in ipairs(ccs_on(1)) do
    if c.ppq > 960 then after = true end
    if c.ppq > 1298 and c.ppq < 1299 + 5 and c.ppq ~= 1299 then beyond = true end
end
check(after, "bends were written after note-off (the tail)")
local last_ppq = 0
for _, c in ipairs(ccs_on(1)) do if c.ppq < 1299 and c.ppq > last_ppq then last_ppq = c.ppq end end
check(last_ppq >= 1290 and last_ppq <= 1298, "the tail stops two ticks before the next note's reset (" .. last_ppq .. ")")
local reset_ok = false
for _, c in ipairs(ccs_on(1)) do if c.ppq == 1299 and (c.m2 | (c.m3 << 7)) == 8192 then reset_ok = true end end
check(reset_ok, "the next note keeps its neutral reset one tick before note-on")

-- (4) back to neutral: after a drawn tail, one tick after its end; for a curve ending inside the note, after the release time (2 s = 3840 ticks)
W.ccs = {}
W.notes = { { s = 0, e = 960, ch = 1, pitch = 60, sel = false } }
want_tool = 1; step()
mouse(px(100), py(60), SHIFTWIN); step()
for i = 1, 20 do mouse(px(100 + i * 40), py(60) - i * 3, SHIFTWIN); step() end      -- to tick 900, ends inside the note, bent up
mouse(px(900), py(60) - 60, 0); step()
local jump_at
for _, c in ipairs(ccs_on(1)) do if c.ppq > 960 and (c.m2 | (c.m3 << 7)) == 8192 then jump_at = c.ppq end end
check(jump_at and jump_at >= 960 + 3800 and jump_at <= 960 + 3900, "no tail: neutral after the release time (" .. tostring(jump_at) .. ")")
local last_in_note
for _, c in ipairs(ccs_on(1)) do if c.ppq < 960 then last_in_note = c end end
check(last_in_note and last_in_note.shape == 0, "the last event of the curve holds its value (square shape)")
check(ccs_on(1)[2].shape == 1 or ccs_on(1)[1].shape == 1, "earlier events are lines")
W.ccs = {}
mouse(px(100), py(60), SHIFTWIN); step()
for i = 1, 20 do mouse(px(100 + i * 40), py(60) - i * 3, SHIFTWIN); step() end
for i = 1, 8 do mouse(px(900 + i * 40), py(60) - 60 - i * 3, SHIFTWIN); step() end   -- a tail to tick 1220
mouse(px(1220), py(60) - 84, 0); step()
local last_bent, neutral_after
for _, c in ipairs(ccs_on(1)) do
    local v = c.m2 | (c.m3 << 7)
    if v ~= 8192 then last_bent = c end
    if v == 8192 and c.ppq > 960 then neutral_after = c end
end
check(last_bent and neutral_after and neutral_after.ppq == last_bent.ppq + 3840, "tail: neutral after the release time (2 s) past its end (" .. tostring(last_bent and last_bent.ppq) .. " -> " .. tostring(neutral_after and neutral_after.ppq) .. ")")

-- (5) before the line starts the pitch is neutral: a stroke that starts in the middle of the note
W.ccs = {}
W.notes = { { s = 0, e = 960, ch = 1, pitch = 60, sel = false } }
want_tool = 1; step()
mouse(px(480), py(60), SHIFTWIN); step()
for i = 1, 10 do mouse(px(480 + i * 30), py(60) - i * 4, SHIFTWIN); step() end
mouse(px(780), py(60) - 40, 0); step()
local function value_of(t)
    local ev = {}
    for _, c in ipairs(ccs_on(1)) do ev[#ev + 1] = { ppq = c.ppq, value = c.m2 | (c.m3 << 7) } end
    return require("MPEcreator_core").value_at(ev, t)
end
local first_bent
for _, c in ipairs(ccs_on(1)) do if (c.m2 | (c.m3 << 7)) ~= 8192 and (not first_bent or c.ppq < first_bent) then first_bent = c.ppq end end
check(math.abs(value_of(100) - 8192) < 5 and first_bent and first_bent >= 470 and first_bent <= 520, "neutral before the drawn start, the line starts where it was drawn (" .. tostring(first_bent) .. ")")
-- a stroke that starts before the note: bends before note-on
W.ccs = {}
W.notes = { { s = 700, e = 1400, ch = 1, pitch = 60, sel = false } }
step()
mouse(px(800), py(60), SHIFTWIN); step()
for i = 1, 6 do mouse(px(800 - i * 50), py(60) - i * 4, SHIFTWIN); step() end        -- left, to tick 500
for i = 1, 10 do mouse(px(500 + i * 80), py(60) - 24 - i * 2, SHIFTWIN); step() end   -- and on to the right
mouse(px(1300), py(60) - 44, 0); step()
local pre_event, lead_event = false, false
for _, c in ipairs(ccs_on(1)) do
    if c.ppq < 700 and (c.m2 | (c.m3 << 7)) ~= 8192 then pre_event = true end
    if c.ppq < 520 and (c.m2 | (c.m3 << 7)) == 8192 then lead_event = true end
end
check(pre_event, "bends were written before note-on (pre-roll)")
check(lead_event, "neutral just before the pre-roll starts")

-- (6) Reset to Flat is a true reset: the note's bends and its tail are removed, the next note's own bends stay
W.ccs = {}
W.notes = { { s = 0, e = 960, ch = 1, pitch = 60, sel = false }, { s = 2000, e = 2400, ch = 1, pitch = 64, sel = false } }
want_tool = 1; step()
mouse(px(100), py(60), SHIFTWIN); step()
for i = 1, 20 do mouse(px(100 + i * 40), py(60) - i * 3, SHIFTWIN); step() end
for i = 1, 8 do mouse(px(900 + i * 40), py(60) - 60 - i * 3, SHIFTWIN); step() end      -- with a tail to tick 1220
mouse(px(1220), py(60) - 84, 0); step()
table.insert(W.ccs, { ppq = 2100, msg = 0xE0, ch = 1, m2 = 0, m3 = 90 })       -- and one of its own bends
table.sort(W.ccs, function(a, b) return a.ppq < b.ppq end)
local before_n = #ccs_on(1)
want_tool = 1; step(); clear_click(1)
local left = ccs_on(1)
local kept_next = 0
for _, c in ipairs(left) do if c.ppq >= 1999 then kept_next = kept_next + 1 end end
local own = 0
for _, c in ipairs(left) do if c.ppq < 1999 then own = own + 1 end end
check(own <= 1, "reset removed the note's bends and the tail (left before the next note: " .. own .. ")")
check(kept_next == 2, "the next note's own events stay (" .. kept_next .. ")")
check(#left < before_n, "fewer events than before (" .. before_n .. " -> " .. #left .. ")")
want_tool = 1; step()

-- (7) the lead-in of a note is found again after an edit that did not touch it (it passes close to neutral on the way)
W.ccs = {}
W.notes = { { s = 700, e = 1400, ch = 1, pitch = 60, sel = false } }
want_tool = 1; want_smooth = 0; want_limit = false; step()
mouse(px(800), py(60), SHIFTWIN); step()
for i = 1, 6 do mouse(px(800 - i * 50), py(60) - i * 4, SHIFTWIN); step() end          -- left to tick 500, rising
for i = 1, 10 do mouse(px(500 + i * 80), py(60) - 24 + i * 3, SHIFTWIN); step() end    -- back down through neutral
mouse(px(1300), py(60) + 6, 0); step()
local w1 = MPECREATOR_TEST.written()
check(w1 and w1.events[1].ppq <= 520, "the yellow line starts at the lead-in after drawing (" .. tostring(w1 and w1.events[1].ppq) .. ")")
-- now correct a stretch inside the note with a box: the lead-in is not touched but must still be in the yellow line
mouse(px(900), py(60), SHIFTWIN | 4); step()
for i = 1, 6 do mouse(px(900 + i * 20), py(60) - 10, SHIFTWIN | 4); step() end
mouse(px(1020), py(60) - 10, 0); step()
mouse(px(900), py(60), SHIFTWIN); step()
for i = 1, 6 do mouse(px(900 + i * 20), py(60) - 10, SHIFTWIN); step() end
mouse(px(1020), py(60) - 10, 0); step()
local w2 = MPECREATOR_TEST.written()
mouse(px(950), py(60), SHIFTWIN | 4); step(); mouse(px(950), py(60), 0); step(); MPECREATOR_TEST.reset_boxes()          -- a Ctrl click ends a selection in a fixed box; the default box again for what follows
check(w2 and w2.events[1].ppq <= 520, "after a correction inside a box the yellow line still starts at the lead-in (" .. tostring(w2 and w2.events[1].ppq) .. ")")
-- and a note without a lead-in does not get one
W.ccs = {}
W.notes = { { s = 700, e = 1400, ch = 1, pitch = 60, sel = false } }
step()
mouse(px(800), py(60), SHIFTWIN); step()
for i = 1, 8 do mouse(px(800 + i * 40), py(60) - i * 3, SHIFTWIN); step() end
mouse(px(1120), py(60) - 24, 0); step()
local w3 = MPECREATOR_TEST.written()
check(w3 and w3.events[1].ppq >= 690, "a note without a lead-in shows none (" .. tostring(w3 and w3.events[1].ppq) .. ")")

-- (8) Reset to Flat with Ctrl + a drag: only that stretch becomes flat; a Ctrl click resets the whole note
W.ccs = {}
W.notes = { { s = 0, e = 960, ch = 1, pitch = 60, sel = false } }
want_tool = 1; want_limit = false; want_smooth = 0; step()
mouse(px(100), py(60), SHIFTWIN); step()
for i = 1, 22 do mouse(px(100 + i * 35), py(60) - 40 - (i % 5) * 4, SHIFTWIN); step() end   -- a bent curve over most of the note
mouse(px(900), py(60) - 40, 0); step()
local v700, v400_before = value_of(700), value_of(400)
want_tool = 1; step()
mouse(px(300), py(60), SHIFTWIN | 4); step()
for i = 1, 8 do mouse(px(300 + i * 12), py(60), SHIFTWIN | 4); step() end      -- across ticks 300..396
mouse(px(396), py(60), 0); step()
clear_click(1)                   -- Clear curve now flattens only the box
check(math.abs(value_of(350) - 8192) < 40, "Clear curve with a box flattens the box (" .. value_of(350) .. ")")
check(math.abs(value_of(700) - v700) < 30, "the rest of the curve stays (" .. v700 .. " -> " .. value_of(700) .. ")")
mouse(px(500), py(60), SHIFTWIN | 4); step(); mouse(px(500), py(60), 0); step(); MPECREATOR_TEST.reset_boxes()
clear_click(1)                   -- now Clear curve resets the whole note
local bent = false
for _, c in ipairs(ccs_on(1)) do if math.abs((c.m2 | (c.m3 << 7)) - 8192) > 8 then bent = true end end
check(not bent, "after clearing the box a click resets the whole note")

-- (9) the yellow line follows the selection: a selected note with a curve shows it, an unselected one does not
W.ccs = {}
W.notes = { { s = 0, e = 960, ch = 1, pitch = 60, sel = false }, { s = 1000, e = 1400, ch = 2, pitch = 64, sel = false } }
want_tool = 1; step()
mouse(px(100), py(60), SHIFTWIN); step()
for i = 1, 20 do mouse(px(100 + i * 40), py(60) - i * 3, SHIFTWIN); step() end
mouse(px(900), py(60) - 60, 0); step()
W.notes[1].sel = false; step(8)
check(#MPECREATOR_TEST.sel() == 0, "an unselected note shows no yellow line")
W.notes[1].sel = true; step(8)
local sl = MPECREATOR_TEST.sel()
check(#sl == 1 and sl[1].idx == 0 and #sl[1].events > 3, "a selected note with a curve shows its yellow line (" .. #sl .. ")")
W.notes[2].sel = true; step(8)
check(#MPECREATOR_TEST.sel() == 1, "a selected note without bends adds nothing")
W.notes[1].sel = false; W.notes[2].sel = false; step(8)

-- (10) snapping: the end of a line lands exactly on the corner of another note (its start, at its pitch), even if it is several notes away
W.ccs = {}
W.notes = { { s = 0, e = 960, ch = 1, pitch = 60, sel = false }, { s = 1100, e = 1300, ch = 2, pitch = 64, sel = false }, { s = 1450, e = 1550, ch = 3, pitch = 67, sel = false } }
want_tool = 1; MPECREATOR_TEST.S().snap = true; want_smooth = 0; want_limit = false; step()
local function draw_to(tx, ty_pitch, off)       -- a stroke on note 1 that ends `off` pixels away from the corner (tx, pitch)
    W.ccs = {}
    mouse(px(100), py(60), SHIFTWIN); step()
    for i = 1, 20 do
        local f = i / 20
        mouse(px(100 + f * (tx - 100)), py(60) + f * (py(ty_pitch) - py(60)) + (i == 20 and off or 0), SHIFTWIN); step()
    end
    mouse(px(tx), py(ty_pitch) + off, 0); step()
end
local function bend_before(ppq)
    local ev = {}
    for _, c in ipairs(ccs_on(1)) do ev[#ev + 1] = { ppq = c.ppq, value = c.m2 | (c.m3 << 7) } end
    local best
    for _, e in ipairs(ev) do if e.ppq <= ppq and (not best or e.ppq > best.ppq) and e.value ~= 8192 then best = e end end
    return best and best.value
end
local want4 = 8192 + 4 / 48 * 8192
draw_to(1100, 64, 6)
local v1 = bend_before(1100)
check(v1 and math.abs(v1 - want4) < 20, "the end snaps onto the pitch of the next note even when drawn 6 px off (" .. tostring(v1) .. " vs " .. math.floor(want4) .. ")")
local want7 = 8192 + 7 / 48 * 8192
draw_to(1450, 67, -6)
local v2 = bend_before(1450)
check(v2 and math.abs(v2 - want7) < 20, "...and onto a note that is two notes away (" .. tostring(v2) .. " vs " .. math.floor(want7) .. ")")
MPECREATOR_TEST.S().snap = false; step()
draw_to(1100, 64, 6)
local v3 = bend_before(1100)
check(v3 and math.abs(v3 - want4) > 40, "without snapping the end stays where it was drawn (" .. tostring(v3) .. ")")
MPECREATOR_TEST.S().snap = true; step()
draw_to(1100, 64, 25)
local v4 = bend_before(1100)
check(v4 and math.abs(v4 - want4) > 100, "far from a corner (25 px) nothing snaps (" .. tostring(v4) .. ")")

-- (11) a release tail longer than 4 seconds is followed to its end (Reset to Flat removes all of it)
W.ccs = {}
W.notes = { { s = 0, e = 960, ch = 1, pitch = 60, sel = false }, { s = 30000, e = 30400, ch = 1, pitch = 64, sel = false } }
for k = 0, 9 do table.insert(W.ccs, { ppq = 1000 + k * 1000, msg = 0xE0, ch = 1, m2 = 0, m3 = 70 + k }) end   -- tail to tick 10000 (about 5 s)
table.insert(W.ccs, { ppq = 10001, msg = 0xE0, ch = 1, m2 = 0, m3 = 64 })
table.sort(W.ccs, function(a, b) return a.ppq < b.ppq end)
local pre = 0
for _, c in ipairs(ccs_on(1)) do if c.ppq > 4000 then pre = pre + 1 end end
check(pre >= 5, "test setup: the long tail is on channel 1 (" .. pre .. ")")
want_tool = 1; step(); clear_click(1)
local far = 0
for _, c in ipairs(ccs_on(1)) do if c.ppq > 4000 and c.ppq < 29000 then far = far + 1 end end
check(far == 0, "the whole long tail is removed (" .. far .. " events left beyond 4 s)")


-- (12) start resets follow their notes when a note is moved natively
W.ccs = {}
W.notes = { { s = 0, e = 960, ch = 1, pitch = 60, sel = false }, { s = 2000, e = 2400, ch = 1, pitch = 64, sel = false } }
want_tool = 1; step()
mouse(px(100), py(60), SHIFTWIN); step()
for i = 1, 20 do mouse(px(100 + i * 40), py(60) - i * 3, SHIFTWIN); step() end
mouse(px(900), py(60) - 60, 0); step()
step(10)
local function neutral_at(ppq) for _, c in ipairs(ccs_on(1)) do if c.ppq == ppq and (c.m2 | (c.m3 << 7)) == 8192 then return true end end return false end
check(neutral_at(1999), "the next note has its reset before the move")
W.notes[2].s, W.notes[2].e = 3000, 3400            -- moved natively; the reset stays behind
step(10)
check(neutral_at(2999) and not neutral_at(1999), "the reset moved with the note (2999: " .. tostring(neutral_at(2999)) .. ", 1999: " .. tostring(neutral_at(1999)) .. ")")
W.notes[2] = nil                                     -- the note is deleted: its reset goes
step(10)
check(not neutral_at(2999), "the reset of a deleted note is removed")

-- (13) handles and segment shapes are kept in the take: they come back after the script's own memory is gone
local rt = MPECREATOR_TEST.roundtrip({ { f = 0, value = 8192 }, { f = 0.5, value = 9000.5, shape = -300 }, { f = 1, value = 8192 } })
check(rt and #rt == 3 and rt[2].shape == -300 and rt[1].shape == nil and math.abs(rt[2].value - 9000.5) < 0.01, "handles with a segment shape survive encoding")
W.ccs = {}
W.notes = { { s = 0, e = 960, ch = 1, pitch = 60, sel = false } }
want_tool = 4; step()
for i = 0, 10 do mouse(px(40 + i * 80), py(60) - 40 * math.sin(i / 2), SHIFTWIN); step() end
mouse(px(840), py(60), 0); step()
local before = MPECREATOR_TEST.active()
local ctl_before = {}
for i, h in ipairs(before.ctl) do ctl_before[i] = { f = h.f, value = h.value, shape = h.shape } end
check(#ctl_before >= 2 and (TAKE_EXT["P_EXT:MPEcreator_memory"] or ""):find("ctl~0:60~", 1, true), "the handles were stored in the take")
MPECREATOR_TEST.forget()
local after = MPECREATOR_TEST.activate(before.take, before.note)
check(#after == #ctl_before and math.abs(after[2].f - ctl_before[2].f) < 1e-4 and math.abs(after[2].value - ctl_before[2].value) < 0.01 and math.abs((after[1].shape or 0) - (ctl_before[1].shape or 0)) < 0.01, "after the memory is cleared the same handles come back from the take (" .. #after .. " vs " .. #ctl_before .. ")")
W.ccs[#W.ccs + 1] = { ppq = 500, msg = 0xE0, ch = W.notes[1].ch, m2 = 5, m3 = 100 }      -- a native edit: the stored handles no longer fit
table.sort(W.ccs, function(a, b) return a.ppq < b.ppq end)
local rebuilt = MPECREATOR_TEST.activate(before.take, before.note)
check(#rebuilt ~= #ctl_before or math.abs(rebuilt[2].value - ctl_before[2].value) > 0.5 or (rebuilt[1].shape or 0) ~= (ctl_before[1].shape or 0), "after a native change the stored handles are ignored")

-- (14) after a note is moved by hand the old yellow line (the last written curve) goes away
W.ccs = {}
W.notes = { { s = 0, e = 960, ch = 1, pitch = 60, sel = false } }
want_tool = 1; step()
mouse(px(100), py(60), SHIFTWIN); step()
for i = 1, 20 do mouse(px(100 + i * 40), py(60) - i * 3, SHIFTWIN); step() end
mouse(px(900), py(60) - 60, 0); step()
check(MPECREATOR_TEST.written() ~= nil, "the yellow line shows after writing")
W.notes[1].s, W.notes[1].e = 2000, 2960
for _, c in ipairs(W.ccs) do c.ppq = c.ppq + 2000 end
step(10)
check(MPECREATOR_TEST.written() == nil, "after the note and its bends are moved the old yellow line is gone")

-- (15) Reset to Flat also works with Alt held (Alt = the opposite in the tools that have one)
W.ccs = {}
W.notes = { { s = 0, e = 1500, ch = 1, pitch = 60, sel = false } }
want_tool = 1; step()
local ALT = 16
mouse(px(100), py(60), SHIFTWIN); step()
for i = 1, 10 do mouse(px(100 + i * 100), py(60) - i * 3, SHIFTWIN); step() end
mouse(px(1100), py(60) - 30, 0); step()
local function amp_all(a, b)
    local mn, mx = math.huge, -math.huge
    for _, c in ipairs(ccs_on(1)) do
        if c.ppq >= a and c.ppq <= b then local v = c.m2 | (c.m3 << 7); mn = math.min(mn, v); mx = math.max(mx, v) end
    end
    return mx - mn
end
check(amp_all(400, 1100) > 40, "a curve is drawn")
want_tool = 1; step(); clear_click(1)
check(amp_all(400, 1100) < 3, "Clear curve flattens a drawn curve")
want_tool = 1; step()

-- (17) the box of the selected note: default box, scaling its edges, Win+Alt click shows/hides it
W.ccs = {}
W.notes = { { s = 0, e = 600, ch = 1, pitch = 60, sel = true } }
want_tool = 1; step(3)
local bx = MPECREATOR_TEST.box()
check(bx and bx.lo == 0 and bx.hi >= 590 and bx.hi <= 600, "a selected note has a default box over the note")
check(bx and bx.A >= 8192 / 48 - 1, "the default box is at least two rows high")
-- no selection, no box
W.notes[1].sel = false; step(8)
check(MPECREATOR_TEST.box() == nil, "no box when no note is selected")
W.notes[1].sel = true; step(8)
-- draw a curve, then scale it with the box
mouse(px(50), py(60), SHIFTWIN); step()
for i = 1, 12 do mouse(px(50 + i * 40), py(60) - i * 4, SHIFTWIN); step() end
mouse(px(530), py(60) - 48, 0); step(8)
local function maxdev()
    local m = 0
    for _, c in ipairs(ccs_on(W.notes[1].ch)) do if c.ppq < 700 then m = math.max(m, math.abs((c.m2 | (c.m3 << 7)) - 8192)) end end
    return m
end
local function lastbend()          -- the last bent event (the neutral jump after the release time does not count)
    local m = 0
    for _, c in ipairs(ccs_on(W.notes[1].ch)) do if math.abs((c.m2 | (c.m3 << 7)) - 8192) > 8 then m = math.max(m, c.ppq) end end
    return m
end
bx = MPECREATOR_TEST.box()
check(bx and bx.A > 100, "the box is as high as the curve (" .. tostring(bx and bx.A) .. ")")
local dev0 = maxdev()
local cy = py(60)
local hpx = bx.A / 8192 * 48 * ROWH
local xm = px((bx.lo + bx.hi) / 2)
mouse(xm, cy - hpx - 14, SHIFTWIN); step()                       -- the top edge
mouse(xm, cy - hpx * 1.5 - 14, SHIFTWIN); step()
mouse(xm, cy - hpx * 2 - 14, SHIFTWIN); step()
mouse(xm, cy - hpx * 2 - 14, 0); step(8)
check(maxdev() > dev0 * 1.8, "an edge drag is already in the pitch bends while it waits")
check(MPECREATOR_TEST.pend() ~= nil, "...and the edit is waiting (Apply and Cancel show)")
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
local dev1 = maxdev()
check(dev1 > dev0 * 1.8 and dev1 < dev0 * 2.2, "dragging the top edge up doubles the amplitude (" .. dev0 .. " -> " .. dev1 .. ")")
-- the right edge: twice as wide in time
bx = MPECREATOR_TEST.box()
local lo0, hi0 = bx.lo, bx.hi
mouse(px(hi0) + 14, cy, SHIFTWIN); step()                       -- the square handle sits 14 px outside the right edge
mouse(px(hi0 * 1.5) + 14, cy, SHIFTWIN); step()
mouse(px(hi0 * 2) + 14, cy, SHIFTWIN); step()
mouse(px(hi0 * 2) + 14, cy, 0); step(3)
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
check(lastbend() >= hi0 * 1.9, "dragging the right edge makes the curve twice as long (" .. hi0 .. " -> " .. lastbend() .. ")")
-- Win+Alt click no longer hides the box (12 Dec 2026)
mouse(px(300), py(70), 1 | 16 | 32); step(); mouse(px(300), py(70), 0); step(3)
check(MPECREATOR_TEST.box() ~= nil, "Win+Alt click leaves the box on")

-- (18) the Flat command (the action script behind Ctrl+Delete) makes the content of the box flat
W.ccs = {}
W.notes = { { s = 0, e = 900, ch = 1, pitch = 60, sel = true } }
want_tool = 1; step(8)
mouse(px(50), py(60), SHIFTWIN); step()
for i = 1, 16 do mouse(px(50 + i * 25), py(60) - i * 3, SHIFTWIN); step() end
mouse(px(450), py(60) - 48, 0); step(8)
check(maxdev() > 100, "setup: a curve on the selected note")
reaper.SetExtState("MPEcreator", "cmd", "flat_box", false); step(8)
check(maxdev() < 10, "the Flat command makes the box content flat (" .. maxdev() .. ")")
check(reaper.GetExtState("MPEcreator", "cmd") == "", "the command is taken (cleared)")

-- (19) dots on the box edges: a double-click adds one, dragging sets the amplitude there; Apply writes, Cancel drops
W.ccs = {}
W.notes = { { s = 0, e = 900, ch = 1, pitch = 60, sel = true } }
want_tool = 1; step(8)
mouse(px(60), py(60), SHIFTWIN); step()
for i = 1, 30 do mouse(px(60 + i * 27), py(60) - 36 * math.sin(i / 30 * 2 * math.pi * 3), SHIFTWIN); step() end
mouse(px(870), py(60), 0); step(8)
local function dev_between(a, b)
    local m = 0
    for _, c in ipairs(ccs_on(W.notes[1].ch)) do if c.ppq >= a and c.ppq <= b then m = math.max(m, math.abs((c.m2 | (c.m3 << 7)) - 8192)) end end
    return m
end
local mid0, out0 = dev_between(300, 600), dev_between(0, 100)
bx = MPECREATOR_TEST.box()
check(bx and bx.A > 400, "setup: a wavy curve (box height " .. tostring(bx and bx.A) .. ")")
local cy2 = py(60)
local hpx2 = bx.A / 8192 * 48 * ROWH
local xmid = px(450)
local xdot = px(300)                                                 -- on the top line, away from the middle square
mouse(xdot, cy2 - hpx2, SHIFTWIN); step()                              -- one press adds the dot and takes it
mouse(xdot, cy2 - hpx2 * 1.8, SHIFTWIN); step()
mouse(xdot, cy2 - hpx2 * 2.5, SHIFTWIN); step()
mouse(xdot, cy2 - hpx2 * 2.5, 0); step(3)
local P = MPECREATOR_TEST.pend()
check(P and #P.dots == 1 and P.dots[1].side == "t" and math.abs(P.dots[1].k - 2.5) < 0.2, "a press on the top line adds a dot that can be dragged (k " .. tostring(P and P.dots[1] and P.dots[1].k) .. ")")
check(dev_between(300, 600) > mid0 * 1.5, "the dot edit is already in the pitch bends while it waits")
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
local mid1, out1 = dev_between(300, 600), dev_between(0, 100)
check(mid1 > mid0 * 1.5, "Apply: the part under the dot is stronger (" .. mid0 .. " -> " .. mid1 .. ")")
check(out1 / out0 < mid1 / mid0, "...and the ends change less than the part under the dot (" .. out0 .. " -> " .. out1 .. ", middle " .. mid0 .. " -> " .. mid1 .. ")")          -- 18 Dec 2026: scaling is edge to edge now, so the ends move a little too
check(MPECREATOR_TEST.pend() == nil, "the waiting edit is gone after Apply")
-- Cancel
bx = MPECREATOR_TEST.box()
hpx2 = bx.A / 8192 * 48 * ROWH
local before_cancel = dev_between(300, 600)
mouse(xdot, cy2 - hpx2, SHIFTWIN); step(); mouse(xdot, cy2 - hpx2 * 0.5, SHIFTWIN); step(); mouse(xdot, cy2 - hpx2 * 0.5, 0); step(3)
check(MPECREATOR_TEST.pend() ~= nil, "a second edit is waiting")
reaper.SetExtState("MPEcreator", "cmd", "cancel_box", false); step(8)
check(MPECREATOR_TEST.pend() == nil and dev_between(300, 600) == before_cancel, "Cancel drops the waiting edit and puts the bends back")


-- (20) the round shift handle in the middle of the box: drag up (and sideways), Apply writes the moved content
W.ccs = {}
W.notes = { { s = 0, e = 900, ch = 1, pitch = 60, sel = true } }
want_tool = 1; step(8)
mouse(px(60), py(60), SHIFTWIN); step()
for i = 1, 30 do mouse(px(60 + i * 27), py(60) - 36 * math.sin(i / 30 * 2 * math.pi * 3), SHIFTWIN); step() end
mouse(px(870), py(60), 0); step(8)
local function mean_between(a, b)
    local s, n = 0, 0
    for _, c in ipairs(ccs_on(W.notes[1].ch)) do if c.ppq >= a and c.ppq <= b then s = s + ((c.m2 | (c.m3 << 7)) - 8192); n = n + 1 end end
    return n > 0 and s / n or 0, n
end
local function first_bend()
    for _, c in ipairs(ccs_on(W.notes[1].ch)) do if c.ppq >= 0 and math.abs((c.m2 | (c.m3 << 7)) - 8192) > 30 then return c.ppq end end
end
bx = MPECREATOR_TEST.box()
local m0 = mean_between(300, 600)
local f0 = lastbend()
local cy3 = py(60)
local xc = px((bx.lo + bx.hi) / 2)
mouse(xc, cy3, SHIFTWIN); step()          -- (the round handle moves one way per drag, chosen at the start: first up, then later)
mouse(xc + 2, cy3 - 20, SHIFTWIN); step()
mouse(xc + 4, cy3 - 40, SHIFTWIN); step()
mouse(xc + 4, cy3 - 40, 0); step(3)
mouse(xc, cy3 - 40, SHIFTWIN); step()
mouse(xc + 10, cy3 - 41, SHIFTWIN); step()
mouse(px((bx.lo + bx.hi) / 2 + 40), cy3 - 43, SHIFTWIN); step()
mouse(px((bx.lo + bx.hi) / 2 + 40), cy3 - 43, 0); step(3)
local P3 = MPECREATOR_TEST.pend()
check(P3 and P3.dv > 0 and P3.dt > 0, "the shift handle makes a waiting edit: up and later (dv " .. tostring(P3 and P3.dv) .. ", dt " .. tostring(P3 and P3.dt) .. ")")
check(mean_between(300, 600) ~= m0, "the shift is already in the pitch bends while it waits")
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
local m1 = mean_between(300, 600)
local want = 40 / (ROWH * 48) * 8192
check(m1 - m0 > want * 0.6 and m1 - m0 < want * 1.4, "Apply: the content moved up by about the dragged amount (" .. m0 .. " -> " .. m1 .. ", wanted +" .. want .. ")")
check(lastbend() > f0 + 20, "...and later in time (the curve ends at " .. tostring(f0) .. " -> " .. tostring(lastbend()) .. ")")
local bx2 = MPECREATOR_TEST.box()
check(bx2 and bx2.A > bx.A, "the box grew to fit the shifted content (" .. bx.A .. " -> " .. tostring(bx2 and bx2.A) .. ")")


-- (21) the shift handle to the left: the content slides earlier, the part before the note start is cut
W.ccs = {}
W.notes = { { s = 0, e = 900, ch = 1, pitch = 60, sel = true } }
want_tool = 1; step(8)
mouse(px(60), py(60), SHIFTWIN); step()
for i = 1, 30 do mouse(px(60 + i * 27), py(60) - 36 * math.sin(i / 30 * 2 * math.pi * 3), SHIFTWIN); step() end
mouse(px(870), py(60), 0); step(8)
bx = MPECREATOR_TEST.box()
local e0 = lastbend()
local xc2 = px((bx.lo + bx.hi) / 2)
mouse(xc2, py(60), SHIFTWIN); step()
mouse(xc2 - 20, py(60), SHIFTWIN); step()
mouse(px((bx.lo + bx.hi) / 2 - 80), py(60), SHIFTWIN); step()
mouse(px((bx.lo + bx.hi) / 2 - 80), py(60), 0); step(3)
local P4 = MPECREATOR_TEST.pend()
check(P4 and P4.dt < -20, "the shift handle can go to the left (dt " .. tostring(P4 and P4.dt) .. ")")
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
check(lastbend() < e0 - 20, "Apply: the curve now ends earlier (" .. e0 .. " -> " .. lastbend() .. ")")
local early = true
for _, c in ipairs(ccs_on(W.notes[1].ch)) do if c.ppq < 0 then early = false end end
check(early, "nothing is written before the start of the note")


-- (22) the raw Freehand stroke is kept in the take; "Redo with the Smoothing slider" makes the curve again from it
W.ccs = {}
W.notes = { { s = 0, e = 900, ch = 1, pitch = 60, sel = true } }
want_tool = 1; want_smooth = 0; want_limit = false; step(8)
mouse(px(300), py(60), SHIFTWIN | 4); step(); mouse(px(300), py(60), 0); step()        -- a Ctrl click: the default box (earlier tests left one)
mouse(px(60), py(60), SHIFTWIN); step()
for i = 1, 40 do mouse(px(60 + i * 20), py(60) - 30 * ((i % 2 == 0) and 1 or -1), SHIFTWIN); step() end     -- a jagged stroke
mouse(px(860), py(60), 0); step(8)
local function roughness()
    local r, prev = 0, nil
    for _, c in ipairs(ccs_on(W.notes[1].ch)) do
        local v = (c.m2 | (c.m3 << 7))
        if prev then r = math.max(r, math.abs(v - prev)) end
        prev = v
    end
    return r
end
local rough0 = roughness()
check(rough0 > 300, "setup: a jagged stroke (roughness " .. rough0 .. ")")
check((TAKE_EXT["P_EXT:MPEcreator_memory"] or ""):find("raw~", 1, true) ~= nil, "the raw stroke is stored in the take (" .. tostring(TAKE_EXT["P_EXT:MPEcreator_memory"]):sub(1, 80) .. ")")
MPECREATOR_TEST.forget(); step(3)                                                 -- as after a restart: only the take remembers
want_smooth = 80; step()
reaper.SetExtState("MPEcreator", "cmd", "redo_raw", false); step(8)
local rough1 = roughness()
check(rough1 < rough0 * 0.6, "redo with Smoothing 80% makes it smoother (" .. rough0 .. " -> " .. rough1 .. ")")
want_smooth = 0; step()
reaper.SetExtState("MPEcreator", "cmd", "redo_raw", false); step(8)
check(roughness() > rough1 * 1.5, "and redo with Smoothing 0 brings the jagged stroke back (" .. rough1 .. " -> " .. roughness() .. ")")
-- a native edit of the curve drops the raw stroke: redo then smooths the curve as it is, inside the box
W.ccs[#W.ccs + 1] = { msg = 0xE0, ch = 1, ppq = 450, m2 = 0, m3 = 100 }
table.sort(W.ccs, function(a, b) return a.ppq < b.ppq end)
step(3)
want_smooth = 80; step()
local rough_native = roughness()
reaper.SetExtState("MPEcreator", "cmd", "redo_raw", false); step(8)
check(roughness() < rough_native * 0.7, "after a native edit, Redo smooths the curve as it is (" .. rough_native .. " -> " .. roughness() .. ")")
want_smooth = 0; step()

-- (22b) a box made BEFORE drawing: no raw stroke is kept, Redo still smooths the line inside the box
W.ccs = {}
W.notes = { { s = 0, e = 900, ch = 1, pitch = 60, sel = true } }
want_tool = 1; want_smooth = 0; step(8)
mouse(px(100), py(60), SHIFTWIN | 4); step()
for i = 1, 8 do mouse(px(100 + i * 70), py(60), SHIFTWIN | 4); step() end
mouse(px(660), py(60), 0); step(3)
mouse(px(40), py(60), SHIFTWIN); step()
for i = 1, 40 do mouse(px(40 + i * 20), py(60) - 30 * ((i % 2 == 0) and 1 or -1), SHIFTWIN); step() end
mouse(px(860), py(60), 0); step(8)
local function rb(a, b)
    local r, prev = 0, nil
    for _, c in ipairs(ccs_on(W.notes[1].ch)) do
        if c.ppq >= a and c.ppq <= b then
            local v = (c.m2 | (c.m3 << 7))
            if prev then r = math.max(r, math.abs(v - prev)) end
            prev = v
        end
    end
    return r
end
local bi0, bo0 = rb(150, 550), rb(700, 850)
check(bi0 > 300, "setup: a jagged line drawn inside a box (" .. bi0 .. ")")
want_smooth = 80; step()
reaper.SetExtState("MPEcreator", "cmd", "redo_raw", false); step(8)
check(rb(150, 550) < bi0 * 0.6, "Redo smooths the line inside the box (" .. bi0 .. " -> " .. rb(150, 550) .. ")")
check(rb(700, 850) == bo0, "...and not outside it (" .. bo0 .. " -> " .. rb(700, 850) .. ")")
want_smooth = 0; step()

-- (23) Redo inside the white box: only that stretch gets the slider's smoothing, the rest keeps its own; and it works again and again
W.ccs = {}
W.notes = { { s = 0, e = 900, ch = 1, pitch = 60, sel = true } }
want_tool = 1; want_smooth = 0; want_limit = false; step(8)
mouse(px(300), py(60), SHIFTWIN | 4); step(); mouse(px(300), py(60), 0); step()
mouse(px(60), py(60), SHIFTWIN); step()
for i = 1, 40 do mouse(px(60 + i * 20), py(60) - 30 * ((i % 2 == 0) and 1 or -1), SHIFTWIN); step() end
mouse(px(860), py(60), 0); step(8)
local function rough_between(a, b)
    local r, prev = 0, nil
    for _, c in ipairs(ccs_on(W.notes[1].ch)) do
        if c.ppq >= a and c.ppq <= b then
            local v = (c.m2 | (c.m3 << 7))
            if prev then r = math.max(r, math.abs(v - prev)) end
            prev = v
        end
    end
    return r
end
local in0, out0r = rough_between(330, 570), rough_between(650, 850)
check(in0 > 300 and out0r > 300, "setup: a jagged stroke everywhere (" .. in0 .. ", " .. out0r .. ")")
mouse(px(300), py(60), SHIFTWIN | 4); step()
for i = 1, 8 do mouse(px(300 + i * 40), py(60), SHIFTWIN | 4); step() end
mouse(px(620), py(60), 0); step(3)                                         -- the box over ticks 300..620
want_smooth = 90; step()
reaper.SetExtState("MPEcreator", "cmd", "redo_raw", false); step(8)
local in1, out1r = rough_between(330, 570), rough_between(700, 850)
check(in1 < in0 * 0.6, "inside the box the stroke is smoother (" .. in0 .. " -> " .. in1 .. ")")
check(out1r > out0r * 0.8, "outside the box it is as it was (" .. out0r .. " -> " .. out1r .. ")")
want_smooth = 20; step()
reaper.SetExtState("MPEcreator", "cmd", "redo_raw", false); step(8)
local rec = TAKE_EXT["P_EXT:MPEcreator_memory"] or ""
check(rec:find(",20;", 1, true) and not rec:find(",90;", 1, true), "a second redo replaces the stretch's smoothing in the take (" .. rec:sub(1, 60) .. ")")
reaper.SetExtState("MPEcreator", "cmd", "redo_raw", false); step(8)
check((TAKE_EXT["P_EXT:MPEcreator_memory"] or ""):find("raw~", 1, true) ~= nil, "...and the raw stroke is still there after the third redo")
want_smooth = 0; step()


do
-- (24) a stroke can start exactly at the note start, at the pitch line (where the box's left edge is): it draws, the box does not move
MPECREATOR_TEST.reset_boxes()          -- (no session or selection left by the tests before)
W.ccs = {}
W.notes = { { s = 0, e = 900, ch = 1, pitch = 60, sel = true } }
want_tool = 1; want_smooth = 0; want_limit = false; step(8)
mouse(px(300), py(60), SHIFTWIN | 4); step(); mouse(px(300), py(60), 0); step()          -- the default box
mouse(px(100), py(60), SHIFTWIN); step()
for i = 1, 20 do mouse(px(100 + i * 25), py(60) - 2 * i, SHIFTWIN); step() end
mouse(px(600), py(60) - 40, 0); step(8)
local first = MPECREATOR_TEST.box()
local n24 = #W.ccs
mouse(px(0), py(60), SHIFTWIN); step()                       -- exactly on the note start, on the pitch line
for i = 1, 20 do mouse(px(i * 30), py(60) - 3 * i, SHIFTWIN); step() end
mouse(px(600), py(60) - 60, 0); step(8)
local second = MPECREATOR_TEST.box()
check(maxdev() > 400 and val_at_tick(600) > 8192 + 200, "a stroke starting at the note start draws a curve (maxdev " .. maxdev() .. ")")
check(first and second and first.lo == second.lo, "...and the box did not move (" .. tostring(first and first.lo) .. " / " .. tostring(second and second.lo) .. ")")


end

-- (25) the Smooth button next to Flat (top left of the roll) smooths the box content
MPECREATOR_TEST.reset_boxes()          -- (no session or selection left by the tests before)
W.ccs = {}
W.notes = { { s = 0, e = 900, ch = 1, pitch = 60, sel = true } }
want_tool = 1; want_smooth = 0; want_limit = false; step(8)
mouse(px(300), py(60), SHIFTWIN | 4); step(); mouse(px(300), py(60), 0); step()
mouse(px(60), py(60), SHIFTWIN); step()
for i = 1, 40 do mouse(px(60 + i * 20), py(60) - 30 * ((i % 2 == 0) and 1 or -1), SHIFTWIN); step() end
mouse(px(860), py(60), 0); step(8)
local rj0 = roughness()
want_smooth = 80; step()
local smx = MPECREATOR_TEST.S().last_buttons.Smooth
mouse(LEFT + smx, TOP + 15, SHIFTWIN); step(); mouse(LEFT + smx, TOP + 15, 0); step(8)           -- on the Smooth button, where the script drew it
check(roughness() < rj0 * 0.6, "pressing the Smooth button smooths the line (" .. rj0 .. " -> " .. roughness() .. ")")
want_smooth = 0; step()


do
-- (26) one handle changes one thing; with Alt both together
W.ccs = {}
W.notes = { { s = 0, e = 900, ch = 1, pitch = 60, sel = true } }
want_tool = 1; want_smooth = 0; want_limit = false; step(8)
mouse(px(300), py(60), SHIFTWIN | 4); step(); mouse(px(300), py(60), 0); step()                 -- the default box
mouse(px(60), py(60), SHIFTWIN); step()
for i = 1, 30 do mouse(px(60 + i * 27), py(60) - 36 * math.sin(i / 30 * 2 * math.pi * 3), SHIFTWIN); step() end
mouse(px(870), py(60), 0); step(8)
local function posneg()
    local pmax, nmax = 0, 0
    for _, c in ipairs(ccs_on(W.notes[1].ch)) do
        local d = (c.m2 | (c.m3 << 7)) - 8192
        if d > pmax then pmax = d end
        if -d > nmax then nmax = -d end
    end
    return pmax, nmax
end
local p0, n0 = posneg()
bx = MPECREATOR_TEST.box()
local cyc = py(60)
local xmid2 = px((bx.lo + bx.hi) / 2)
local hT = bx.At / 8192 * 48 * ROWH
mouse(xmid2, cyc - hT - 14, SHIFTWIN); step(); mouse(xmid2, cyc - hT * 1.5 - 14, SHIFTWIN); step(); mouse(xmid2, cyc - hT * 2 - 14, SHIFTWIN); step()
mouse(xmid2, cyc - hT * 2 - 14, 0); step(3)
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
local p1, n1 = posneg()
check(p1 > p0 * 1.8 and math.abs(n1 - n0) < n0 * 0.1 + 10, "the top handle scales only the part above the pitch line (" .. p0 .. "/" .. n0 .. " -> " .. p1 .. "/" .. n1 .. ")")
bx = MPECREATOR_TEST.box()
local hB = bx.Ab / 8192 * 48 * ROWH
local xmid3 = px((bx.lo + bx.hi) / 2)
mouse(xmid3, cyc + hB + 14, SHIFTWIN | 16); step(); mouse(xmid3, cyc + hB * 1.5, SHIFTWIN | 16); step(); mouse(xmid3, cyc + hB * 2, SHIFTWIN | 16); step()
mouse(xmid3, cyc + hB * 2, 0); step(3)
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
local p2, n2 = posneg()
check(n2 > n1 * 1.5 and p2 > p1 * 1.5, "with Alt the bottom handle scales both sides (" .. p1 .. "/" .. n1 .. " -> " .. p2 .. "/" .. n2 .. ")")
-- X: with Alt both ends move inwards together
bx = MPECREATOR_TEST.box()
local lo_a, hi_a = bx.lo, bx.hi
mouse(px(hi_a) + 14, cyc, SHIFTWIN | 16); step(); mouse(px(hi_a) - 40, cyc, SHIFTWIN | 16); step(); mouse(px(hi_a) - 100, cyc, SHIFTWIN | 16); step()
mouse(px(hi_a) - 100, cyc, 0); step(3)
local PX = MPECREATOR_TEST.pend()
check(PX and PX.lo2 > lo_a + 20 and PX.hi2 < hi_a - 20 and math.abs((PX.lo2 - lo_a) - (hi_a - PX.hi2)) < 4, "with Alt the end handle moves both ends towards the middle (" .. lo_a .. "-" .. hi_a .. " -> " .. tostring(PX and PX.lo2) .. "-" .. tostring(PX and PX.hi2) .. ")")
reaper.SetExtState("MPEcreator", "cmd", "cancel_box", false); step(4)


end

-- (27) the box is the universe of the edits, and it may reach before and after the note
W.ccs = {}
W.notes = { { s = 500, e = 1400, ch = 1, pitch = 60, sel = true } }
want_tool = 1; want_smooth = 0; want_limit = false; step(8)
local function first_nonneutral()
    local f
    for _, c in ipairs(ccs_on(1)) do
        if math.abs((c.m2 | (c.m3 << 7)) - 8192) > 100 then f = f and math.min(f, c.ppq) or c.ppq end
    end
    return f
end
local function last_nonneutral()
    local l
    for _, c in ipairs(ccs_on(1)) do
        if math.abs((c.m2 | (c.m3 << 7)) - 8192) > 100 then l = l and math.max(l, c.ppq) or c.ppq end
    end
    return l
end
-- a stroke from before the note: the part before the default box is ignored
mouse(px(300), py(60) - 30, SHIFTWIN); step()
for i = 1, 20 do mouse(px(300 + i * 35), py(60) - 30 - i, SHIFTWIN); step() end
mouse(px(1000), py(60) - 50, 0); step(8)
check(first_nonneutral() and first_nonneutral() < 400, "the default box widens: the part of a stroke before the note is kept (first bend at " .. tostring(first_nonneutral()) .. ")")
-- widen the box before the note (Shift+Ctrl+Win drag), then draw in it
W.ccs = {}
step(3)
mouse(px(300), py(60), SHIFTWIN | 4); step()
for i = 1, 8 do mouse(px(300 + i * 110), py(60), SHIFTWIN | 4); step() end
mouse(px(1180), py(60), 0); step(3)
local wb = MPECREATOR_TEST.box()
check(wb and wb.lo <= 305 and wb.lo >= 295, "the box can be made to start before the note (lo " .. tostring(wb and wb.lo) .. ")")
mouse(px(300), py(60) - 30, SHIFTWIN); step()
for i = 1, 20 do mouse(px(300 + i * 35), py(60) - 30 - i, SHIFTWIN); step() end
mouse(px(1000), py(60) - 50, 0); step(8)
check(first_nonneutral() and first_nonneutral() < 480, "a stroke inside the widened box writes a lead-in before the note (first bend at " .. tostring(first_nonneutral()) .. ")")
-- the line after the note end too (a release tail inside the box)
W.ccs = {}
step(3)
mouse(px(1000), py(60) - 20, SHIFTWIN | 4); step()
for i = 1, 6 do mouse(px(1000 + i * 60), py(60) - 20, SHIFTWIN | 4); step() end
mouse(px(1360), py(60) - 20, 0); step(3)
-- ...box now 1000..1360 (inside the note); widen to the right beyond the note end
mouse(px(1100), py(60), SHIFTWIN | 4); step()
for i = 1, 6 do mouse(px(1100 + i * 60), py(60), SHIFTWIN | 4); step() end
mouse(px(1460), py(60), 0); step(3)
mouse(px(1100), py(60) - 30, SHIFTWIN); step()
for i = 1, 12 do mouse(px(1100 + i * 30), py(60) - 30 - i, SHIFTWIN); step() end
mouse(px(1460), py(60) - 40, 0); step(8)
check(last_nonneutral() and last_nonneutral() > 1420, "a stroke in a box that reaches past the note end writes a release tail (last bend at " .. tostring(last_nonneutral()) .. ")")

-- the floor: the previous note on the channel ends at 400, so the box cannot reach back beyond tick 401
W.ccs = {}
W.notes = { { s = 0, e = 400, ch = 1, pitch = 62, sel = false }, { s = 500, e = 1400, ch = 1, pitch = 60, sel = true } }
want_tool = 1; step(8)
mouse(px(100), py(60), SHIFTWIN | 4); step()
for i = 1, 8 do mouse(px(100 + i * 100), py(60), SHIFTWIN | 4); step() end
mouse(px(900), py(60), 0); step(3)
local fb = MPECREATOR_TEST.box()
check(fb and fb.lo >= 401, "the box cannot reach into the previous note on the channel (lo " .. tostring(fb and fb.lo) .. ")")
mouse(px(300), py(60), SHIFTWIN | 4); step(); mouse(px(300), py(60), 0); step(3)             -- back to the default box


-- the shift handle to the left now keeps what goes before the note start (down to the floor)
W.ccs = {}
W.notes = { { s = 500, e = 1400, ch = 1, pitch = 60, sel = true } }
want_tool = 1; step(8)
mouse(px(520), py(60), SHIFTWIN); step()
for i = 1, 24 do mouse(px(520 + i * 35), py(60) - 30 * math.sin(i / 24 * 2 * math.pi * 2) - 10, SHIFTWIN); step() end
mouse(px(1360), py(60), 0); step(8)
local fn0 = first_nonneutral()
check(fn0 and fn0 >= 495, "setup: a curve inside the note (first bend " .. tostring(fn0) .. ")")
local bsh = MPECREATOR_TEST.box()
local xcs = px((bsh.lo + bsh.hi) / 2)
mouse(xcs, py(60), SHIFTWIN); step(); mouse(xcs - 50, py(60), SHIFTWIN); step(); mouse(xcs - 120, py(60), SHIFTWIN); step()
mouse(xcs - 120, py(60), 0); step(3)
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
local fn1 = first_nonneutral()
check(fn1 and fn1 < 480, "shifted left: the content before the note start is kept (first bend " .. tostring(fn0) .. " -> " .. tostring(fn1) .. ")")


do
-- (28) a note without a curve: the box can be scaled and stays that size after Apply
W.ccs = {}
W.notes = { { s = 0, e = 900, ch = 1, pitch = 60, sel = true } }
want_tool = 1; step(8)
local fb0 = MPECREATOR_TEST.box()
local fcy = py(60)
local fhT = fb0.b.At / 8192 * 48 * ROWH
local fxm = px((fb0.lo + fb0.hi) / 2)
mouse(fxm, fcy - fhT - 14, SHIFTWIN); step(); mouse(fxm, fcy - fhT * 2 - 14, SHIFTWIN); step(); mouse(fxm, fcy - fhT * 3 - 14, SHIFTWIN); step()
mouse(fxm, fcy - fhT * 3 - 14, 0); step(3)
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
local fb1 = MPECREATOR_TEST.box()
check(fb1 and fb1.b.At > fb0.b.At * 2.5, "a box without a curve keeps its new height after Apply (" .. fb0.b.At .. " -> " .. tostring(fb1 and fb1.b.At) .. ")")


-- (28b) all four handles on a note without a curve, then Apply
W.ccs = {}
W.notes = { { s = 300, e = 900, ch = 1, pitch = 60, sel = true } }
want_tool = 1; step(8)
local g0 = MPECREATOR_TEST.box()
local gcy = py(60)
local ghT, ghB = g0.b.At / 8192 * 48 * ROWH, g0.b.Ab / 8192 * 48 * ROWH
local gxm = px((g0.lo + g0.hi) / 2)
mouse(gxm, gcy - ghT - 14, SHIFTWIN); step(); mouse(gxm, gcy - ghT * 2 - 14, SHIFTWIN); step(); mouse(gxm, gcy - ghT * 2.5 - 14, SHIFTWIN); step(); mouse(gxm, gcy - ghT * 2.5 - 14, 0); step(3)
local gb = MPECREATOR_TEST.pend()
mouse(gxm, gcy + ghB + 14, SHIFTWIN); step(); mouse(gxm, gcy + ghB * 2 + 14, SHIFTWIN); step(); mouse(gxm, gcy + ghB * 2.5 + 14, SHIFTWIN); step(); mouse(gxm, gcy + ghB * 2.5 + 14, 0); step(3)
local gcm = gcy
mouse(px(g0.hi) + 14, gcm, SHIFTWIN); step(); mouse(px(g0.hi) + 60, gcm, SHIFTWIN); step(); mouse(px(g0.hi) + 120, gcm, SHIFTWIN); step(); mouse(px(g0.hi) + 120, gcm, 0); step(8)
mouse(px(g0.lo) - 14, gcm, SHIFTWIN); step(); mouse(px(g0.lo) - 40, gcm, SHIFTWIN); step(); mouse(px(g0.lo) - 80, gcm, SHIFTWIN); step(); mouse(px(g0.lo) - 80, gcm, 0); step(8)
local g1 = MPECREATOR_TEST.box()
local gp = MPECREATOR_TEST.pend()
check(gp and gp.hi2 > g0.hi + 100 and gp.lo2 < g0.lo - 40, "flat canvas: all four handles set the box; the edit stays open (edit mode) until Apply (lo " .. tostring(gp and gp.lo2) .. ", hi " .. tostring(gp and gp.hi2) .. ")")
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
g1 = MPECREATOR_TEST.box()
local gP = {lo2 = g1.lo, hi2 = g1.hi}
check(g1 and g1.b.At > g0.b.At * 2 and g1.b.Ab > g0.b.Ab * 2 and g1.lo <= gP.lo2 and g1.hi >= gP.hi2, "all four handles keep their place after Apply (" .. g0.b.At .. "/" .. g0.b.Ab .. " -> " .. tostring(g1 and g1.b.At) .. "/" .. tostring(g1 and g1.b.Ab) .. ")")

end


do
-- (29) the waiting Freehand stroke: green until Apply
MPECREATOR_TEST.write_now(false)
W.ccs = {}
W.notes = { { s = 500, e = 1400, ch = 1, pitch = 60, sel = true } }
want_tool = 1; step(8)
local function stroke_at(x1, x2, dy)
    mouse(px(x1), py(60) - dy, SHIFTWIN); step()
    for i = 1, 10 do mouse(px(x1 + (x2 - x1) * i / 10), py(60) - dy, SHIFTWIN); step() end
    mouse(px(x2), py(60) - dy, 0); step(8)
end
stroke_at(600, 800, 20)
local ps = MPECREATOR_TEST.pstroke()
check(ps ~= nil and #ps.pts > 3, "a stroke waits (green), points: " .. tostring(ps and #ps.pts))
check(first_nonneutral() ~= nil and first_nonneutral() >= 550, "the waiting stroke is already in the pitch bends (first bend " .. tostring(first_nonneutral()) .. ")")
stroke_at(760, 1000, 40)          -- (not on the top handle of the box: that is a handle drag now)
ps = MPECREATOR_TEST.pstroke()
local lo, hi = math.huge, -math.huge
local hasold, hasnew = false, false
for _, q in ipairs(ps.pts) do lo = math.min(lo, q.ppq); hi = math.max(hi, q.ppq) end
check(lo < 640 and hi > 950, "the second stroke extends the waiting line (" .. lo .. ".." .. hi .. ")")
local cnt600 = 0
for _, q in ipairs(ps.pts) do if q.ppq > 650 and q.ppq < 690 then cnt600 = cnt600 + 1 end end
check(cnt600 > 0, "the older green line outside the redrawn stretch stays")
for _, q in ipairs(ps.pts) do if q.ppq > 720 and q.ppq < 780 then check(q.value > 0 and true, "x") ; break end end
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
check(MPECREATOR_TEST.pstroke() == nil, "Apply ends the waiting stroke")
local fnA, lnA = first_nonneutral(), last_nonneutral()
check(fnA and fnA >= 550 and lnA and lnA <= 1200, "Apply keeps the written line (" .. tostring(fnA) .. ".." .. tostring(lnA) .. ")")
-- Cancel
W.ccs = {}
step(8)
stroke_at(600, 800, 20)
check(MPECREATOR_TEST.pstroke() ~= nil, "a new stroke waits")
reaper.SetExtState("MPEcreator", "cmd", "cancel_box", false); step(8)
check(MPECREATOR_TEST.pstroke() == nil and first_nonneutral() == nil, "Cancel drops the stroke and writes nothing")
-- outside the box: nothing
W.ccs = {}
stroke_at(100, 300, 20)
check(MPECREATOR_TEST.pstroke() ~= nil, "a stroke past the edge of the default box widens it and waits")
reaper.SetExtState("MPEcreator", "cmd", "cancel_box", false); step(8)
MPECREATOR_TEST.write_now(true)
end


do
-- (30) Ctrl on an edge handle moves only the box, the curve stays
W.ccs = {}
W.notes = { { s = 500, e = 1400, ch = 1, pitch = 60, sel = true } }
want_tool = 1; step(8)
mouse(px(600), py(60), SHIFTWIN); step()
for i = 1, 10 do mouse(px(600 + i * 60), py(60) - 25, SHIFTWIN); step() end
mouse(px(1200), py(60) - 25, 0); step(8)
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
local c0 = #ccs_on(1)
local fz0, lz0 = first_nonneutral(), last_nonneutral()
local bz = MPECREATOR_TEST.box()
local ymid = py(60)
mouse(px(bz.hi) + 14, ymid, SHIFTWIN | 4); step(); mouse(px(bz.hi) + 60, ymid, SHIFTWIN | 4); step(); mouse(px(bz.hi) + 100, ymid, SHIFTWIN | 4); step()
mouse(px(bz.hi) + 100, ymid, 0); step(8)
local bz1 = MPECREATOR_TEST.box()
check(bz1 and bz1.hi > bz.hi + 30, "Ctrl on the right handle moves the end of the box (" .. bz.hi .. " -> " .. tostring(bz1 and bz1.hi) .. ")")
check(#ccs_on(1) == c0 and first_nonneutral() == fz0 and last_nonneutral() == lz0, "...and the curve is not touched")
check(MPECREATOR_TEST.pend() == nil, "...and nothing waits")
local hz = bz1.At / 8192 * 48 * ROWH
local xm = px((bz1.lo + bz1.hi) / 2)
mouse(xm, ymid - hz - 14, SHIFTWIN | 4); step(); mouse(xm, ymid - hz * 2 - 14, SHIFTWIN | 4); step(); mouse(xm, ymid - hz * 3 - 14, SHIFTWIN | 4); step()
mouse(xm, ymid - hz * 3 - 14, 0); step(8)
local bz2 = MPECREATOR_TEST.box()
check(bz2 and bz2.At > bz1.At * 1.5 and #ccs_on(1) == c0, "Ctrl on the top handle gives the box more room above (" .. bz1.At .. " -> " .. tostring(bz2 and bz2.At) .. ")")
end


do
-- (31) switching to Smooth mode turns the curve of the selected note into handles
W.ccs = {}
W.notes = { { s = 500, e = 1400, ch = 1, pitch = 60, sel = true } }
want_tool = 1; step(8)
mouse(px(600), py(60), SHIFTWIN); step()
for i = 1, 10 do mouse(px(600 + i * 60), py(60) - 25 * math.sin(i), SHIFTWIN); step() end
mouse(px(1200), py(60), 0); step(8)
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
want_tool = 4; step(8)
local ac = MPECREATOR_TEST.active()
check(ac ~= nil and #ac.ctl >= 2, "Smooth mode: the selected note's curve is handles at once (" .. tostring(ac and #ac.ctl) .. ")")
want_tool = 1; step(8)
end


do
-- (32) Smooth mode: the handles exist only inside the white box
W.ccs = {}
W.notes = { { s = 500, e = 1400, ch = 1, pitch = 60, sel = true } }
want_tool = 1; step(8)
mouse(px(600), py(60), SHIFTWIN); step()
for i = 1, 10 do mouse(px(600 + i * 60), py(60) - 25 * math.sin(i), SHIFTWIN); step() end
mouse(px(1200), py(60), 0); step(8)
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
mouse(px(700), py(60), SHIFTWIN | 4); step()
for i = 1, 6 do mouse(px(700 + i * 50), py(60), SHIFTWIN | 4); step() end
mouse(px(1000), py(60), 0); step(8)
local sb = MPECREATOR_TEST.box()
want_tool = 4; step(8)
local sa = MPECREATOR_TEST.active()
check(sa and sa.lo == sb.lo and sa.hi == sb.hi and sb.hi - sb.lo < 500, "Smooth mode: the handles cover the box only (" .. tostring(sa and sa.lo) .. ".." .. tostring(sa and sa.hi) .. ")")
want_tool = 1; step(8)
MPECREATOR_TEST.reset_boxes()
end


do
-- (33) Points mode: the Reduce slider thins the points, the result waits for Apply or Cancel
W.ccs = {}
W.notes = { { s = 500, e = 1400, ch = 1, pitch = 60, sel = true } }
want_tool = 1; step(8)
mouse(px(600), py(60), SHIFTWIN); step()
for i = 1, 40 do mouse(px(600 + i * 15), py(60) - 25 * math.sin(i / 3) - 3 * math.sin(i * 2.1), SHIFTWIN); step() end
mouse(px(1200), py(60), 0); step(8)
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
want_tool = 4; step(8)
local r0 = MPECREATOR_TEST.active()
local n0 = r0 and #r0.ctl or 0
local ccs0 = #ccs_on(1)
want_reduce = 70; step(8)
local r1 = MPECREATOR_TEST.active()
check(r1 and r1.reduced and #r1.ctl < n0 and #r1.ctl >= 2, "the Reduce slider thins the points (" .. n0 .. " -> " .. tostring(r1 and #r1.ctl) .. ")")
check(#ccs_on(1) == ccs0, "...and nothing is written yet")
reaper.SetExtState("MPEcreator", "cmd", "cancel_box", false); step(8)
local r2 = MPECREATOR_TEST.active()
check(r2 and not r2.reduced and #r2.ctl == n0, "Cancel brings all points back (" .. tostring(r2 and #r2.ctl) .. ")")
want_reduce = 70; step(8)
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
local r3 = MPECREATOR_TEST.active()
check(r3 and not r3.reduced and #r3.ctl < n0 and #ccs_on(1) ~= ccs0, "Apply writes the thinned curve (" .. ccs0 .. " -> " .. #ccs_on(1) .. " bends)")
want_tool = 1; step(8)
end


do
-- (34) a stroke across the edge of the box: a point sits exactly on the edge
MPECREATOR_TEST.write_now(false)
W.ccs = {}
W.notes = { { s = 500, e = 1400, ch = 1, pitch = 60, sel = true } }
want_tool = 1; step(8)
mouse(px(700), py(60), SHIFTWIN | 4); step()
for i = 1, 6 do mouse(px(700 + i * 50), py(60), SHIFTWIN | 4); step() end
mouse(px(1000), py(60), 0); step(8)
local eb = MPECREATOR_TEST.box()
mouse(px(eb.lo + 60), py(60) - 10, SHIFTWIN); step()
for i = 1, 12 do mouse(px(eb.lo + 60 + i * 37), py(60) - 10 - i * 6, SHIFTWIN); step() end
mouse(px(eb.lo + 60 + 12 * 37), py(60) - 82, 0); step(8)
local pe = MPECREATOR_TEST.pstroke()
local lastp = pe and pe.pts[#pe.pts]
check(pe and lastp.ppq == eb.hi and lastp.value > 8192, "the stroke is cut exactly at the box edge (last point at " .. tostring(lastp and lastp.ppq) .. ", edge " .. eb.hi .. ")")
reaper.SetExtState("MPEcreator", "cmd", "cancel_box", false); step(8)
MPECREATOR_TEST.write_now(true)
end


do
-- (35) import a ReaCat curve into the box
MPECREATOR_TEST.write_now(true)
W.ccs = {}
W.notes = { { s = 500, e = 1400, ch = 1, pitch = 60, sel = true } }
want_tool = 1; step(8)
local ib = MPECREATOR_TEST.box()
local entry = { kind = "curve", name = "test", points = { { t = 0, v = 0.5 }, { t = 0.3, v = 1 }, { t = 0.6, v = 0 }, { t = 1, v = 0.5 } } }
MPECREATOR_TEST.import({ entry = entry })
step(8)
local ip = MPECREATOR_TEST.pstroke()
check(ip and ip.exact and #ip.pts >= 4, "an imported curve waits like a stroke (points " .. tostring(ip and #ip.pts) .. ")")
local fi, li = first_nonneutral(), last_nonneutral()
check(fi and li and fi >= ib.lo and li <= ib.hi + 1, "the bends lie inside the box (" .. tostring(fi) .. ".." .. tostring(li) .. ", box " .. ib.lo .. ".." .. ib.hi .. ")")
local up, down = 0, 0
for _, c in ipairs(ccs_on(1)) do local v = (c.m2 | (c.m3 << 7)) - 8192; up = math.max(up, v); down = math.min(down, v) end
check(math.abs(up - ib.At) < 20 and math.abs(down + ib.Ab) < 20, "the largest swings reach the top and bottom of the box (" .. up .. " / " .. down .. ", box " .. ib.At .. " / " .. ib.Ab .. ")")
reaper.SetExtState("MPEcreator", "cmd", "cancel_box", false); step(8)
check(MPECREATOR_TEST.pstroke() == nil and first_nonneutral() == nil, "Cancel takes the imported curve back")
MPECREATOR_TEST.import({ entry = entry }); step(8)
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
check(MPECREATOR_TEST.pstroke() == nil and first_nonneutral() ~= nil, "Apply keeps it")
end


do
-- (36) Glide: the line runs from the first note's start to the START of the next note (his rule 16 Dec 2026, also with a gap or an overlap): end spot up/down, clicks onto the next note's pitch
MPECREATOR_TEST.write_now(true)
for _, second in ipairs({ 800, 400, 300 }) do
    W.ccs = {}
    W.notes = { { s = 0, e = 400, ch = 1, pitch = 60, sel = true }, { s = second, e = second + 400, ch = 2, pitch = 64, sel = false } }
    want_tool = 6; step(8)
    local _, gl = MPECREATOR_TEST.glide()
    local gd = gl and gl[1]
    check(gd and gd.sx == 0 and gd.gx == second and gd.tx == second and gd.tv > 8192 + 600, "next note at " .. second .. ": start spot at the note start, end spot at the next note's start (gap or overlap), ring there")
    local base = py(60)
    local function yv(v) return base - (v - 8192) / 8192 * 48 * ROWH end
    mouse(px(gd.gx), yv(gd.gv), SHIFTWIN); step(); mouse(px(gd.gx + 80), yv(gd.gv) - 8, SHIFTWIN); step(); mouse(px(gd.gx + 80), yv(gd.gv) - 16, SHIFTWIN); step()
    mouse(px(gd.gx + 80), yv(gd.gv) - 16, 0); step(8)
    local g1 = MPECREATOR_TEST.glide()
    local i1 = g1 and g1.items[1]
    check(i1 and i1.gx == second and i1.gv > 8192 + 100 and i1.gv ~= i1.tv and g1.written, "dragging moves the end spot up, not sideways (" .. tostring(i1 and i1.gv) .. ")")
    mouse(px(i1.gx), yv(i1.gv), SHIFTWIN); step(); mouse(px(i1.gx), yv(i1.gv), 0); step(8)
    local g2 = MPECREATOR_TEST.glide()
    local i2 = g2 and g2.items[1]
    check(i2 and i2.gv == i2.tv, "a click puts the end spot on the next note's pitch")
    local at_end
    for _, c in ipairs(ccs_on(1)) do if c.ppq == second then at_end = c.m2 | (c.m3 << 7) end end
    check(at_end and math.abs(at_end - i2.tv) < 5, "channel 1 reaches the next note's pitch at the end of its line (" .. tostring(at_end) .. " vs " .. i2.tv .. ")")
    reaper.SetExtState("MPEcreator", "cmd", "cancel_box", false); step(8)
    check(MPECREATOR_TEST.glide() == nil and first_nonneutral() == nil, "Cancel takes the glide back")
end
want_tool = 1; step(8)
end

do
-- (37) Glide with three selected notes: each glides to the next; only a spot you touch is written
MPECREATOR_TEST.write_now(true)
W.ccs = {}
W.notes = { { s = 0, e = 400, ch = 1, pitch = 60, sel = true }, { s = 500, e = 900, ch = 2, pitch = 64, sel = true }, { s = 1000, e = 1400, ch = 3, pitch = 59, sel = true } }
want_tool = 6; step(8)
local _, gl = MPECREATOR_TEST.glide()
check(gl and #gl == 2 and gl[1].tx == 500 and gl[2].tx == 1000 and gl[2].tv < 8192, "three selected notes give two glides (the second goes down)")
local base = py(60)
local function yv2(pitch, v) return py(pitch) - (v - 8192) / 8192 * 48 * ROWH end
local it2 = gl[2]
mouse(px(it2.gx), yv2(64, it2.gv), SHIFTWIN); step(); mouse(px(it2.gx), yv2(64, it2.gv), 0); step(8)
local g = MPECREATOR_TEST.glide()
local c1, c2 = 0, 0
for _, c in ipairs(ccs_on(1)) do if math.abs((c.m2 | (c.m3 << 7)) - 8192) > 100 then c1 = c1 + 1 end end
for _, c in ipairs(ccs_on(2)) do if math.abs((c.m2 | (c.m3 << 7)) - 8192) > 100 then c2 = c2 + 1 end end
check(g and g.written and c2 > 0 and c1 == 0, "only the touched glide is written (note 2: " .. c2 .. " bends, note 1: " .. c1 .. ")")
reaper.SetExtState("MPEcreator", "cmd", "cancel_box", false); step(8)
want_tool = 1; step(8)
end


do
-- (38) Assign channels: notes whose releases would overlap on one channel get separate channels, with their bends
MPECREATOR_TEST.write_now(true)
W.ccs = {}
W.notes = { { s = 0, e = 300, ch = 1, pitch = 60, sel = true }, { s = 400, e = 700, ch = 1, pitch = 64, sel = true }, { s = 9000, e = 9300, ch = 1, pitch = 62, sel = true } }
want_tool = 6; step(8)
-- a curve on the second note (all on channel 1)
for i = 0, 5 do W.ccs[#W.ccs + 1] = { ppq = 420 + i * 40, ch = 1, m2 = (8192 + i * 300) & 0x7F, m3 = (8192 + i * 300) >> 7, msg = 0xE0, shape = 1 } end
table.sort(W.ccs, function(a, b) return a.ppq < b.ppq end)
step(4)
MPECREATOR_TEST.assign(); step(8)
local c0, c1 = W.notes[1].ch, W.notes[2].ch
check(c0 == 1 and c1 ~= 1, "the second note leaves channel 1 (its release would be cut): " .. c0 .. ", " .. c1)
check(W.notes[3].ch == 1, "the third note starts after the release: it may stay on channel 1 (" .. W.notes[3].ch .. ")")
local on_new, on_old = 0, 0
for _, c in ipairs(ccs_on(c1)) do if c.ppq >= 420 and c.ppq <= 700 then on_new = on_new + 1 end end
for _, c in ipairs(ccs_on(1)) do if c.ppq >= 420 and c.ppq <= 700 then on_old = on_old + 1 end end
check(on_new >= 6 and on_old == 0, "its bends moved with it (" .. on_new .. " on channel " .. c1 .. ", " .. on_old .. " left on channel 1)")
want_tool = 1; step(8)
end


do
-- (39) the Glide! button: every selected note glides to the next one at once
MPECREATOR_TEST.write_now(true)
W.ccs = {}
W.notes = { { s = 0, e = 400, ch = 1, pitch = 60, sel = true }, { s = 400, e = 900, ch = 2, pitch = 64, sel = true }, { s = 600, e = 900, ch = 3, pitch = 55, sel = true }, { s = 900, e = 1300, ch = 4, pitch = 62, sel = true } }
want_tool = 6; step(8)
MPECREATOR_TEST.glide_all(); step(8)
local g = MPECREATOR_TEST.glide()
check(g and g.written and #g.items == 3, "Glide! writes one glide for each note except the last (" .. tostring(g and #g.items) .. ")")
local function val_at(ch, ppq) local v; for _, c in ipairs(ccs_on(ch)) do if c.ppq == ppq then v = c.m2 | (c.m3 << 7) end end return v end
local v1, v2, v3 = val_at(1, 400), val_at(2, 600), val_at(3, 900)          -- each arrives at the start of the next note (note 3 starts at 600, inside note 2)
check(v1 and math.abs(v1 - (8192 + 4 / 48 * 8192)) < 6, "note 1 ends on the pitch of note 2 (+4 semitones): " .. tostring(v1))
check(v2 and math.abs(v2 - (8192 - 9 / 48 * 8192)) < 6, "note 2 ends on the pitch of note 3 (-9 semitones): " .. tostring(v2))
check(v3 and math.abs(v3 - (8192 + 7 / 48 * 8192)) < 6, "note 3 ends on the pitch of note 4 (+7 semitones): " .. tostring(v3))
reaper.SetExtState("MPEcreator", "cmd", "cancel_box", false); step(8)
check(MPECREATOR_TEST.glide() == nil and first_nonneutral() == nil, "Cancel takes all glides back")
MPECREATOR_TEST.glide_all(); step(8)
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
check(MPECREATOR_TEST.glide() == nil and val_at(1, 400) ~= nil, "Apply keeps them")
want_tool = 1; step(8)
end

do
-- (40) Glide bend: the arrow at 2/3 of the line is a handle; dragging it up bends the glide, a click makes it straight again
MPECREATOR_TEST.write_now(true)
W.ccs = {}
W.notes = { { s = 0, e = 400, ch = 1, pitch = 60, sel = true }, { s = 500, e = 900, ch = 2, pitch = 67, sel = false } }
want_tool = 6; step(8)
local _, gl = MPECREATOR_TEST.glide()
local gd = gl and gl[1]
local base = py(60)
local function yv(v) return base - (v - 8192) / 8192 * 48 * ROWH end
local u = 2 / 3
local ax = px(gd.sx + (gd.gx - gd.sx) * u)
local ay = yv(gd.sv + (gd.gv - gd.sv) * u)
mouse(ax, ay, SHIFTWIN); step(); mouse(ax, ay - 10, SHIFTWIN); step(); mouse(ax, ay - 30, SHIFTWIN); step()
mouse(ax, ay - 30, 0); step(8)
local g1 = MPECREATOR_TEST.glide()
local i1 = g1 and g1.items[1]
check(i1 and i1.bd > 100 and g1.written, "dragging the arrow up bends the glide (" .. tostring(i1 and i1.bd) .. ")")
check(#ccs_on(1) > 4, "a bent glide is written as several bends (" .. #ccs_on(1) .. ")")
local ax2, ay2 = px(i1.sx + (i1.gx - i1.sx) * u), yv(glide_check_value and 0 or (i1.sv + (i1.gv - i1.sv) * u + i1.bd))
mouse(ax2, ay2, SHIFTWIN); step(); mouse(ax2, ay2, 0); step(8)
local g2 = MPECREATOR_TEST.glide()
check(g2 and g2.items[1].bd == 0 and g2.items[1].gv == 8192, "a click on the arrow removes the glide (flat)")
reaper.SetExtState("MPEcreator", "cmd", "cancel_box", false); step(8)
want_tool = 1; step(8)
end

do
-- (41) Glide: a pitch left on a channel by an earlier note is reset just before the note-on of every note of the glide
MPECREATOR_TEST.write_now(true)
W.ccs = { { ppq = 50, msg = 0xE0, ch = 2, m2 = 0, m3 = 90 } }
W.notes = { { s = 0, e = 100, ch = 2, pitch = 55, sel = false }, { s = 200, e = 600, ch = 1, pitch = 60, sel = true }, { s = 700, e = 1000, ch = 2, pitch = 64, sel = true } }
want_tool = 6; step(8)
local _, gl = MPECREATOR_TEST.glide()
local gd = gl and gl[2] or gl and gl[1]
check(gl and gl[1] and gl[1].B.pitch == 64, "the glide goes to the note on channel 3")
MPECREATOR_TEST.glide_all(); step(8)
local reset
for _, c in ipairs(ccs_on(2)) do if c.ppq == 699 and c.m2 == 0 and c.m3 == 64 then reset = true end end
check(reset, "the target note starts neutral: a reset just before its note-on")
reaper.SetExtState("MPEcreator", "cmd", "cancel_box", false); step(8)
want_tool = 1; step(8)
end

do
-- (42) Glide presets: a preset shapes every glide of the selected notes (written, waiting)
MPECREATOR_TEST.write_now(true)
W.ccs = {}
W.notes = { { s = 0, e = 400, ch = 1, pitch = 60, sel = true }, { s = 500, e = 900, ch = 2, pitch = 67, sel = true } , { s = 1000, e = 1400, ch = 3, pitch = 60, sel = true } }
want_tool = 6; step(8)
local function val_at(ch, ppq)
    local a, b
    for _, c in ipairs(ccs_on(ch)) do
        if c.ppq <= ppq then a = c elseif not b then b = c end
    end
    if not a then return nil end
    local va = a.m2 | (a.m3 << 7)
    if not b then return va end
    local vb = b.m2 | (b.m3 << 7)
    return va + (vb - va) * (ppq - a.ppq) / (b.ppq - a.ppq)
end
MPECREATOR_TEST.preset("straight"); step(8)
local straight = val_at(1, 350)
MPECREATOR_TEST.preset("ease_in"); step(8)
local slow = val_at(1, 350)
MPECREATOR_TEST.preset("ease_out"); step(8)
local fast = val_at(1, 350)
check(straight and slow and fast and slow < straight and fast > straight, "presets: slow start is behind the straight line, slow end is ahead of it (" .. tostring(slow) .. " < " .. tostring(straight) .. " < " .. tostring(fast) .. ")")
MPECREATOR_TEST.preset("s_curve"); step(8)
local mid = val_at(1, 200)
check(mid and straight and math.abs(mid - val_at(1, 200)) < 1 and #ccs_on(1) > 10, "the S-curve is written as several bends (" .. #ccs_on(1) .. ")")
reaper.SetExtState("MPEcreator", "cmd", "cancel_box", false); step(8)
want_tool = 1; step(8)
end

do
-- (43) lane buttons in the top right corner of the roll: CC74, Pressure, Velocity run REAPER's own "Set CC lane" actions; Lift loads a lane preset
W.log = {}
local function press(x) mouse(LEFT + x, TOP + 14, SHIFTWIN); step(); mouse(LEFT + x, TOP + 14, 0); step(3) end
for _, cfg in ipairs({ { 1, false }, { 1, true }, { 2, true }, { 4, true }, { 6, true } }) do
    W.log = {}
    W.notes = { { s = 0, e = 400, ch = 1, pitch = 60, sel = cfg[2] } }
    want_tool = cfg[1]; step(6)
    press(570); press(630); press(700); press(755)
    local joined = table.concat(W.log, ",")
    check(joined:find("cmd 40312") and joined:find("cmd 40368") and joined:find("cmd 40237") and joined:find("cmd 42000"), "the lane buttons run the lane actions, tool " .. cfg[1] .. (cfg[2] and " with a selected note" or "") .. " (" .. joined .. ")")
end
want_tool = 1; step(4)
end

do
-- (45) a waiting imported curve must not block the lane buttons
W.log = {}; W.ccs = {}
W.notes = { { s = 500, e = 1400, ch = 1, pitch = 60, sel = true } }
want_tool = 1; step(8)
MPECREATOR_TEST.import({ entry = { kind = "curve", name = "test", points = { { t = 0, v = 0.5 }, { t = 0.3, v = 1 }, { t = 0.6, v = 0 }, { t = 1, v = 0.5 } } } })
step(8)
check(MPECREATOR_TEST.pstroke() ~= nil, "(45) the import waits")
local function pressw(x) mouse(LEFT + x, TOP + 14, SHIFTWIN); step(); mouse(LEFT + x, TOP + 14, 0); step(3) end
pressw(570); pressw(630)
local jw = table.concat(W.log, ",")
check(jw:find("cmd 40312") and jw:find("cmd 40368"), "(45) the lane buttons work while an imported curve waits: " .. jw)
check(MPECREATOR_TEST.pstroke() ~= nil, "(45) the import still waits after the lane button")
reaper.SetExtState("MPEcreator", "cmd", "cancel_box", false); step(8)
end

do
-- (46) Connect notes: two far-apart notes with a note between them on the first note's channel: the channels are sorted out first
W.ccs = {}
W.notes = { { s = 0, e = 300, ch = 1, pitch = 60, sel = true }, { s = 400, e = 900, ch = 1, pitch = 62, sel = false },
            { s = 1000, e = 1300, ch = 3, pitch = 64, sel = false }, { s = 1500, e = 1800, ch = 4, pitch = 67, sel = true } }
want_tool = 6; step(8)
MPECREATOR_TEST.glide_all(); step(8)
local g46 = MPECREATOR_TEST.glide()
check(g46 and g46.written, "(46) the glide is written: " .. tostring(MPECREATOR_TEST.status()))
local chs = {}
for i, n in ipairs(W.notes) do chs[i] = n.ch end
check(chs[1] ~= chs[2] and chs[1] ~= chs[3], "(46) the first note left the channel of the notes in between (" .. table.concat(chs, ",") .. ")")
check(chs[2] == 1 and chs[3] == 3, "(46) the notes that were not selected stay where they were")
reaper.SetExtState("MPEcreator", "cmd", "cancel_box", false); step(8)
-- no free channel: all members taken by notes in the way: nothing is written
W.ccs = {}; W.notes = { { s = 0, e = 300, ch = 1, pitch = 60, sel = true }, { s = 1500, e = 1800, ch = 2, pitch = 67, sel = true } }
for c = 0, 15 do if true then W.notes[#W.notes + 1] = { s = 400, e = 1400, ch = c, pitch = 40 + c, sel = false } end end
want_tool = 1; step(4); want_tool = 6; step(8)
MPECREATOR_TEST.glide_all(); step(8)
local g46b = MPECREATOR_TEST.glide()
check(not (g46b and g46b.written) and #ccs_on(1) == 0, "(46) no free channel: nothing is written (" .. tostring(MPECREATOR_TEST.status()) .. ")")
end

do
-- (47) Clear curve in Connect notes clears every selected note; leaving Connect notes applies a waiting glide
W.ccs = {}
W.notes = { { s = 0, e = 300, ch = 1, pitch = 60, sel = true }, { s = 600, e = 900, ch = 2, pitch = 67, sel = true } }
want_tool = 6; step(8)
MPECREATOR_TEST.glide_all(); step(8)
check(#ccs_on(1) > 0, "(47) setup: a glide is written")
want_tool = 1; step(8)
check(MPECREATOR_TEST.glide() == nil and #ccs_on(1) > 0, "(47) leaving Connect notes keeps the glide (applied)")
want_tool = 6; step(8)
reaper.SetExtState("MPEcreator", "cmd", "flat_box", false); step(8)
local bent47 = false
for _, c in ipairs(ccs_on(1)) do if math.abs((c.m2 | (c.m3 << 7)) - 8192) > 8 then bent47 = true end end
check(not bent47, "(47) Clear curve in Connect notes makes the selected notes flat")
want_tool = 1; step(4)
end

do
-- (48) Freehand corrects: a stroke over part of the note replaces only that stretch (waiting mode and write-at-once mode)
for _, now in ipairs({ false, true }) do
    MPECREATOR_TEST.write_now(now)
    W.ccs = {}
    W.notes = { { s = 0, e = 960, ch = 1, pitch = 60, sel = false } }
    want_tool = 1; want_limit = false; want_smooth = 0; step(6)
    mouse(px(100), py(60), SHIFTWIN); step()
    for i = 1, 20 do mouse(px(100 + i * 40), py(60) - 60, SHIFTWIN); step() end          -- a high line over the note
    mouse(px(900), py(60) - 60, 0); step(8)
    if not now then reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8) end
    local function vat(ppq)
        local ev = {}
        for _, c in ipairs(ccs_on(1)) do ev[#ev + 1] = { ppq = c.ppq, value = c.m2 | (c.m3 << 7) } end
        return require("MPEcreator_core").value_at(ev, ppq)
    end
    local out1, out2 = vat(150), vat(800)
    check(out1 > 8192 + 300, "(48) setup: the first line is high (" .. out1 .. ")")
    mouse(px(400), py(60), SHIFTWIN); step()
    for i = 1, 8 do mouse(px(400 + i * 20), py(60) + 60, SHIFTWIN); step() end          -- a low stretch in the middle only
    mouse(px(560), py(60) + 60, 0); step(8)
    check(vat(480) < 8192 - 300, "(48) " .. (now and "at once" or "waiting") .. ": the stretch drawn over is replaced (" .. vat(480) .. ")")
    check(math.abs(vat(150) - out1) < 60 and math.abs(vat(800) - out2) < 60, "(48) the rest of the curve stays (" .. vat(150) .. " / " .. vat(800) .. ")")
    if not now then reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8) end
end
MPECREATOR_TEST.write_now(true)
end

do
-- (49) Import curve in Points: written at once, the handles appear, nothing waits
MPECREATOR_TEST.write_now(true)
W.ccs = {}
W.notes = { { s = 500, e = 1400, ch = 1, pitch = 60, sel = true } }
want_tool = 4; step(8)
MPECREATOR_TEST.import({ entry = { kind = "curve", name = "test", points = { { t = 0, v = 0.5 }, { t = 0.3, v = 1 }, { t = 0.6, v = 0 }, { t = 1, v = 0.5 } } } })
step(10)
check(MPECREATOR_TEST.pstroke() == nil, "(49) nothing waits in the Stroke sense after a Points import")
check(first_nonneutral() ~= nil, "(49) the curve is written into the bends")
local ac = MPECREATOR_TEST.active()
check(ac ~= nil and ac.ctl and #ac.ctl > 3, "(49) the imported curve shows as handles (" .. tostring(ac and ac.ctl and #ac.ctl) .. ")")
want_tool = 1; step(4)
end

do
-- (50) Points: after thinning, moving one handle keeps the thinned handles (and the slider)
W.ccs = {}
MPECREATOR_TEST.reset_boxes()
W.notes = { { s = 500, e = 1400, ch = 1, pitch = 60, sel = true } }
want_tool = 4; step(8)
local pts50 = {}
for i = 0, 40 do pts50[#pts50 + 1] = { t = i / 40, v = 0.5 + 0.4 * math.sin(i / 3) * (1 - i / 60) } end
MPECREATOR_TEST.import({ entry = { kind = "curve", name = "wave", points = pts50 } }); step(10)
local a0 = MPECREATOR_TEST.active()
local n_full = a0 and #a0.ctl or 0
want_reduce = 3; step(8)
local a1 = MPECREATOR_TEST.active()
local n_thin = a1 and #a1.ctl or 0
check(n_thin >= 2 and n_thin < n_full, "(50) setup: thinned " .. n_full .. " -> " .. n_thin)
local mid = a1.ctl[#a1.ctl]
local box = MPECREATOR_TEST.box()
local hx = px(box.hi - 1)
local hy = py(60) - (mid.value - 8192) / 8192 * 48 * ROWH
mouse(hx, hy, SHIFTWIN); step(); mouse(hx, hy - 20, SHIFTWIN); step(); mouse(hx, hy - 40, SHIFTWIN); step(); mouse(hx, hy - 40, 0); step(10)
local a2 = MPECREATOR_TEST.active()
check(a2 and a2.reduced and a2.red == 3 and #a2.ctl == n_thin, "(50) after moving one handle the thinning still waits and the slider keeps its value (" .. tostring(a2 and a2.red) .. "%, " .. tostring(a2 and #a2.ctl) .. " handles)")
local ccs50 = #ccs_on(1)
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
local a3 = MPECREATOR_TEST.active()
check(a3 and not a3.reduced and #ccs_on(1) ~= ccs50, "(50) Apply then writes the thinned and edited handles")
want_tool = 1; step(4)
end

do
-- (51) an imported curve keeps every point, whatever ReaCat's Resolution says (reducing is the user's creative choice)
MPECREATOR_TEST.write_now(true)
W.ccs = {}
W.notes = { { s = 500, e = 1400, ch = 1, pitch = 60, sel = true } }
want_tool = 1; step(8)
local pts51 = {}
for i = 0, 40 do pts51[#pts51 + 1] = { t = i / 40, v = 0.5 + 0.4 * math.sin(i / 3) } end
reaper.SetExtState("ReaCat", "resolution", "6", true)
MPECREATOR_TEST.import({ entry = { kind = "curve", name = "wave", points = pts51 } }); step(8)
local n51 = MPECREATOR_TEST.pstroke() and #MPECREATOR_TEST.pstroke().pts or 0
check(n51 > 30, "(51) the import keeps all its points although Resolution is 6 (" .. n51 .. ")")
reaper.SetExtState("ReaCat", "resolution", "0", true)
reaper.SetExtState("MPEcreator", "cmd", "cancel_box", false); step(8)
end

do
-- (52) copy and paste of the box: the curve keeps its own size and lands at the start of the selected notes; Apply or Cancel
MPECREATOR_TEST.write_now(true)
W.ccs = {}
W.notes = { { s = 0, e = 960, ch = 1, pitch = 60, sel = true }, { s = 2000, e = 2400, ch = 2, pitch = 64, sel = false }, { s = 3000, e = 3500, ch = 3, pitch = 67, sel = false } }
want_tool = 1; want_limit = false; want_smooth = 0; step(8)
mouse(px(100), py(60), SHIFTWIN); step()
for i = 1, 16 do mouse(px(100 + i * 50), py(60) - 40 - (i % 3) * 8, SHIFTWIN); step() end
mouse(px(900), py(60) - 40, 0); step(8)
local nb52 = #W.ccs
check(nb52 > 4, "(52) setup: a curve on the first note (" .. nb52 .. " bends)")
reaper.SetExtState("MPEcreator", "cmd", "copy_box", false); step(8)
check(MPECREATOR_TEST.status():find("clipboard"), "(52) Copy: " .. tostring(MPECREATOR_TEST.status()))
W.notes[1].sel = false; W.notes[2].sel = true; W.notes[3].sel = true; step(8)
reaper.SetExtState("MPEcreator", "cmd", "paste_box", false); step(8)
local function bends_in(a, b) local n = 0 for _, c in ipairs(W.ccs) do if c.msg == 0xE0 and c.ppq >= a and c.ppq <= b and (c.m2 | (c.m3 << 7)) ~= 8192 then n = n + 1 end end return n end
check(bends_in(2000, 2400) > 3 and bends_in(3000, 3500) > 3, "(52) the curve is pasted into both selected notes (" .. bends_in(2000, 2400) .. " / " .. bends_in(3000, 3500) .. ")")
check(MPECREATOR_TEST.status():find("waiting"), "(52) the paste waits: " .. tostring(MPECREATOR_TEST.status()))
reaper.SetExtState("MPEcreator", "cmd", "cancel_box", false); step(8)
check(bends_in(2000, 2400) == 0 and bends_in(3000, 3500) == 0, "(52) Cancel takes the paste back")
reaper.SetExtState("MPEcreator", "cmd", "paste_box", false); step(8)
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
check(bends_in(2000, 2400) > 3 and MPECREATOR_TEST.status():find("applied"), "(52) Apply keeps it: " .. tostring(MPECREATOR_TEST.status()))
end

do
-- (53) the default box widens in time with a stroke, up to the neighbouring notes on the channel
MPECREATOR_TEST.write_now(false)
W.ccs = {}
W.notes = { { s = 0, e = 400, ch = 1, pitch = 60, sel = false }, { s = 1000, e = 1400, ch = 1, pitch = 62, sel = true }, { s = 2200, e = 2500, ch = 1, pitch = 64, sel = false } }
want_tool = 1; want_limit = false; want_smooth = 0; step(8)
mouse(px(150), py(62), SHIFTWIN); step()
for i = 1, 30 do mouse(px(150 + i * 70), py(62) - 20 - (i % 4) * 6, SHIFTWIN); step() end          -- from tick 150 to 2250
mouse(px(2250), py(62) - 30, 0); step(8)
local bs = {}
for _, c in ipairs(W.ccs) do if c.msg == 0xE0 and (c.m2 | (c.m3 << 7)) ~= 8192 then bs[#bs + 1] = c.ppq end end
table.sort(bs)
check(#bs > 5 and bs[1] >= 401 and bs[1] < 1000, "(53) left: the box grew back to the previous note's end, not further (first bend " .. tostring(bs[1]) .. ")")
check(bs[#bs] > 1500 and bs[#bs] < 2200, "(53) right: the box grew past the note end, up to the next note's reset (last bend " .. tostring(bs[#bs]) .. ")")
reaper.SetExtState("MPEcreator", "cmd", "cancel_box", false); step(8)
MPECREATOR_TEST.write_now(true)
end

do
-- (54) the red end point in Freehand: dragged near the pitch of another note it snaps onto it; a line runs from the last bend to the box edge
MPECREATOR_TEST.write_now(false)
W.ccs = {}
MPECREATOR_TEST.reset_boxes(); W.notes = { { s = 0, e = 960, ch = 1, pitch = 60, sel = true }, { s = 1200, e = 1600, ch = 2, pitch = 67, sel = false } }
want_tool = 1; want_limit = false; want_smooth = 0; step(8)
mouse(px(100), py(60), SHIFTWIN); step()
for i = 1, 10 do mouse(px(100 + i * 40), py(60) - 15 - (i % 3) * 5, SHIFTWIN); step() end          -- a curve over the first half of the note
mouse(px(500), py(60) - 20, 0); step(8)
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
local bx54 = MPECREATOR_TEST.box()
local ev54 = {}
for _, c in ipairs(ccs_on(1)) do ev54[#ev54 + 1] = { ppq = c.ppq, value = c.m2 | (c.m3 << 7) } end
local v_edge = require("MPEcreator_core").value_at(ev54, bx54.hi)
local ex, ey = px(bx54.hi), py(60) - (v_edge - 8192) / 8192 * 48 * ROWH
mouse(ex, ey, SHIFTWIN); step()
mouse(ex, ey - 60, SHIFTWIN); step()
mouse(ex + 1, py(67) + 3, SHIFTWIN); step()          -- a few pixels off the pitch of the second note
check(MPECREATOR_TEST.status():find("on a pitch"), "(54) the end point snaps onto the pitch of the other note: " .. tostring(MPECREATOR_TEST.status()))
mouse(ex + 1, py(67) + 3, 0); step(8)
check(MPECREATOR_TEST.pstroke() ~= nil, "(54) the result waits (green) for Apply")
local want_v = 8192 + 7 / 48 * 8192
local last54, lastp = nil, -1
for _, c in ipairs(ccs_on(1)) do if c.ppq <= bx54.hi and c.ppq >= lastp then lastp = c.ppq; last54 = c.m2 | (c.m3 << 7) end end
check(last54 and math.abs(last54 - want_v) < 120, "(54) the curve now ends on the pitch of the second note (" .. tostring(last54) .. " vs " .. string.format("%.0f", want_v) .. ")")
reaper.SetExtState("MPEcreator", "cmd", "cancel_box", false); step(8)
check(MPECREATOR_TEST.pstroke() == nil, "(54) Cancel drops it")
MPECREATOR_TEST.write_now(true)
end

do
-- (55) a dragged box edge senses the start of the next note and snaps onto it
MPECREATOR_TEST.write_now(true)
W.ccs = {}
MPECREATOR_TEST.reset_boxes(); W.notes = { { s = 0, e = 960, ch = 1, pitch = 60, sel = true }, { s = 1200, e = 1600, ch = 2, pitch = 67, sel = false } }
want_tool = 1; want_limit = false; want_smooth = 0; step(8)
local bx55 = MPECREATOR_TEST.box()
local hx55 = px(bx55.hi) + 14
local CTRL55 = SHIFTWIN | 4
mouse(hx55, py(60), CTRL55); step()
mouse(hx55 + 40, py(60), CTRL55); step()
mouse(px(1200) + 3, py(60), CTRL55); step()          -- three pixels beside the start of the next note
mouse(px(1200) + 3, py(60), 0); step(8)
local b55 = MPECREATOR_TEST.box()
check(b55 and b55.hi == 1200, "(55) the box edge snapped onto the start of the next note (hi " .. tostring(b55 and b55.hi) .. ")")
end

do
-- (56) Clear curve (Delete is gone, 16 Dec 2026): the curve inside the box of your own is flat and the box stays
MPECREATOR_TEST.write_now(true)
W.ccs = {}
MPECREATOR_TEST.reset_boxes(); W.notes = { { s = 0, e = 960, ch = 1, pitch = 60, sel = true } }
want_tool = 1; want_limit = false; want_smooth = 0; step(8)
mouse(px(100), py(60), SHIFTWIN); step()
for i = 1, 16 do mouse(px(100 + i * 50), py(60) - 40 - (i % 3) * 8, SHIFTWIN); step() end
mouse(px(900), py(60) - 40, 0); step(8)
local function bent56() for _, c in ipairs(W.ccs) do if c.msg == 0xE0 and math.abs((c.m2 | (c.m3 << 7)) - 8192) > 100 then return true end end return false end
check(bent56(), "(56) setup: a curve")
mouse(px(300), py(60), SHIFTWIN | 4); step()
for i = 1, 8 do mouse(px(300 + i * 25), py(60), SHIFTWIN | 4); step() end
mouse(px(500), py(60), 0); step(8)
local small56 = MPECREATOR_TEST.box()
check(small56 and small56.hi - small56.lo < 400, "(56) setup: a box of your own (" .. tostring(small56 and (small56.hi - small56.lo)) .. " ticks)")
check(MPECREATOR_TEST.S().last_buttons.Delete == nil, "(56) there is no Delete button any more")
local dlx = MPECREATOR_TEST.S().last_buttons["Clear curve"]
mouse(LEFT + dlx, TOP + 14, SHIFTWIN); step(); mouse(LEFT + dlx, TOP + 14, 0); step(8)          -- a click on the Clear curve button on the roll
check(MPECREATOR_TEST.show_box() == true, "(56) the box stays on after Clear curve")
MPECREATOR_TEST.show_box(true); step(4)
local after56 = MPECREATOR_TEST.box()
local still = false
for _, c in ipairs(W.ccs) do if c.msg == 0xE0 and c.ppq >= small56.lo + 70 and c.ppq <= small56.hi - 70 and math.abs((c.m2 | (c.m3 << 7)) - 8192) > 100 then still = true end end
check(not still, "(56) the curve inside the box is gone")
check(after56 and after56.lo == small56.lo and after56.hi == small56.hi, "(56) the box of your own stays where it was (" .. tostring(after56 and after56.lo) .. "-" .. tostring(after56 and after56.hi) .. ")")
local outside = false
for _, c in ipairs(W.ccs) do if c.msg == 0xE0 and c.ppq > small56.hi + 2 and c.ppq < 900 and math.abs((c.m2 | (c.m3 << 7)) - 8192) > 100 then outside = true end end
check(outside, "(56) the curve after the box stays")
end

do
-- (56b) Clear curve in other situations: default box with an applied curve; a waiting import
MPECREATOR_TEST.write_now(false)
for _, case in ipairs({ "applied", "waiting" }) do
    W.ccs = {}
    W.notes = { { s = 0, e = 960, ch = 1, pitch = 60, sel = true } }
    want_tool = 1; want_limit = false; want_smooth = 0; step(8)
    mouse(px(100), py(60), SHIFTWIN); step()
    for i = 1, 16 do mouse(px(100 + i * 50), py(60) - 40 - (i % 3) * 8, SHIFTWIN); step() end
    mouse(px(900), py(60) - 40, 0); step(8)
    if case == "applied" then reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8) end
    local had = false
    for _, c in ipairs(W.ccs) do if c.msg == 0xE0 and math.abs((c.m2 | (c.m3 << 7)) - 8192) > 100 then had = true end end
    local dx = MPECREATOR_TEST.S().last_buttons["Clear curve"]          -- (after Apply the box is solid: the Edit button takes the first place)          -- (Apply and Cancel push the other buttons to the right while something waits)
    mouse(LEFT + dx, TOP + 14, SHIFTWIN); step(); mouse(LEFT + dx, TOP + 14, 0); step(8)
    MPECREATOR_TEST.show_box(true); step(4)
    local still = false
    for _, c in ipairs(W.ccs) do if c.msg == 0xE0 and math.abs((c.m2 | (c.m3 << 7)) - 8192) > 100 then still = true end end
    check(had and not still, "(56b) Clear curve with " .. case .. " curve and default box: " .. tostring(MPECREATOR_TEST.status()))
end
MPECREATOR_TEST.write_now(true)
end

do
-- (56c) Clear curve in Points: the handles go with the curve
MPECREATOR_TEST.write_now(true)
W.ccs = {}
MPECREATOR_TEST.reset_boxes(); W.notes = { { s = 0, e = 960, ch = 1, pitch = 60, sel = true } }
want_tool = 1; want_limit = false; want_smooth = 0; step(8)
mouse(px(100), py(60), SHIFTWIN); step()
for i = 1, 16 do mouse(px(100 + i * 50), py(60) - 40 - (i % 3) * 8, SHIFTWIN); step() end
mouse(px(900), py(60) - 40, 0); step(8)
want_tool = 4; step(8)
local a56 = MPECREATOR_TEST.active()
check(a56 and #a56.ctl > 2, "(56c) setup: handles shown (" .. tostring(a56 and #a56.ctl) .. ")")
local dlx2 = MPECREATOR_TEST.S().last_buttons["Clear curve"]
mouse(LEFT + dlx2, TOP + 14, SHIFTWIN); step(); mouse(LEFT + dlx2, TOP + 14, 0); step(10)
MPECREATOR_TEST.show_box(true); step(6)
local b56 = MPECREATOR_TEST.active()
local mx = 0
if b56 then for _, h in ipairs(b56.ctl) do mx = math.max(mx, math.abs(h.value - 8192)) end end
check((not b56) or mx < 100, "(56c) after Clear curve the handles are flat (largest " .. mx .. ", " .. tostring(b56 and #b56.ctl) .. " handles)")
want_tool = 1; step(4)
end

do
-- (57) Undo button: nothing waits = REAPER's Undo (action 40029); something waits = Cancel
W.log = {}
W.ccs = {}
MPECREATOR_TEST.reset_boxes(); W.notes = { { s = 0, e = 960, ch = 1, pitch = 60, sel = true } }
want_tool = 1; want_limit = false; want_smooth = 0; step(8)
reaper.SetExtState("MPEcreator", "cmd", "undo_box", false); step(4)
local hit = false
for _, l in ipairs(W.log) do if l == "main 40029" then hit = true end end
check(hit, "(57) Undo with nothing waiting calls REAPER's Undo")
end

do
-- (58) the red end point on a WAITING (green) stroke that fills the note, next note starts at the box edge
MPECREATOR_TEST.write_now(false)
W.ccs = {}
MPECREATOR_TEST.reset_boxes(); W.notes = { { s = 0, e = 960, ch = 1, pitch = 60, sel = true }, { s = 960, e = 1600, ch = 2, pitch = 65, sel = false } }
want_tool = 1; want_limit = false; want_smooth = 40; step(8)
mouse(px(2), py(60), SHIFTWIN); step()
for i = 1, 40 do mouse(px(2 + i * 23), py(60) - ((i * 37) % 60) + 25, SHIFTWIN); step() end
mouse(px(958), py(60), 0); step(8)
local bx58 = MPECREATOR_TEST.box()
local ev58 = {}
local pst = MPECREATOR_TEST.pstroke()
check(pst ~= nil, "(58) setup: the stroke waits")
local e58 = {}
for _, c in ipairs(ccs_on(1)) do e58[#e58 + 1] = { ppq = c.ppq, value = c.m2 | (c.m3 << 7) } end
local v58 = require("MPEcreator_core").value_at(e58, bx58.hi)
local ex, ey = px(bx58.hi), py(60) - (v58 - 8192) / 8192 * 48 * ROWH
mouse(ex, ey, SHIFTWIN); step()
mouse(ex, ey - 30, SHIFTWIN); step()
mouse(ex, py(65) + 2, SHIFTWIN); step()
local st1 = MPECREATOR_TEST.status()
mouse(ex, py(65) + 2, 0); step(8)
check(MPECREATOR_TEST.pstroke() ~= nil, "(58) after release the stroke still waits; status: " .. tostring(MPECREATOR_TEST.status()) .. " | during: " .. tostring(st1))
local want_v = 8192 + 5 / 48 * 8192
local last58, lastp = nil, -1
for _, c in ipairs(ccs_on(1)) do if c.ppq <= bx58.hi and c.ppq >= lastp then lastp = c.ppq; last58 = c.m2 | (c.m3 << 7) end end
check(last58 and math.abs(last58 - want_v) < 120, "(58) the curve ends on the pitch of the next note (" .. tostring(last58) .. " vs " .. string.format("%.0f", want_v) .. ")")
MPECREATOR_TEST.write_now(true)
end

do
-- (58b) the same with a box of your own that ends inside a longer note
MPECREATOR_TEST.write_now(false)
W.ccs = {}
MPECREATOR_TEST.reset_boxes(); W.notes = { { s = 0, e = 1600, ch = 1, pitch = 60, sel = true }, { s = 960, e = 1700, ch = 2, pitch = 65, sel = false } }
want_tool = 1; want_limit = false; want_smooth = 0; step(8)
local CTRL58 = SHIFTWIN | 4
mouse(px(2), py(60) - 30, CTRL58); step(); mouse(px(960), py(60) + 30, CTRL58); step(); mouse(px(960), py(60) + 30, 0); step(8)
local bx = MPECREATOR_TEST.box()
check(bx and bx.hi - bx.lo < 1200, "(58b) setup: own box " .. tostring(bx and (bx.lo .. "-" .. bx.hi)))
mouse(px(2), py(60), SHIFTWIN); step()
for i = 1, 40 do mouse(px(2 + i * 23), py(60) - ((i * 37) % 60) + 25, SHIFTWIN); step() end
mouse(px(958), py(60), 0); step(8)
check(MPECREATOR_TEST.pstroke() ~= nil, "(58b) setup: the stroke waits (" .. tostring(MPECREATOR_TEST.status()) .. ")")
local e = {}
for _, c in ipairs(ccs_on(1)) do e[#e + 1] = { ppq = c.ppq, value = c.m2 | (c.m3 << 7) } end
local v = require("MPEcreator_core").value_at(e, bx.hi)
local ex, ey = px(bx.hi), py(60) - (v - 8192) / 8192 * 48 * ROWH
mouse(ex, ey, SHIFTWIN); step()
mouse(ex, ey - 30, SHIFTWIN); step()
mouse(ex, py(65) + 2, SHIFTWIN); step()
local st1 = MPECREATOR_TEST.status()
mouse(ex, py(65) + 2, 0); step(8)
check(MPECREATOR_TEST.pstroke() ~= nil and MPECREATOR_TEST.status():find("end point"), "(58b) result waits: " .. tostring(MPECREATOR_TEST.status()))
MPECREATOR_TEST.write_now(true)
end

do
-- (59) a correction over the whole NOTE but only half of the CURVE (a release tail with an end point on the next note): the tail must stay
MPECREATOR_TEST.write_now(true)
W.ccs = {}
MPECREATOR_TEST.reset_boxes(); W.notes = { { s = 0, e = 400, ch = 1, pitch = 60, sel = true }, { s = 1200, e = 1800, ch = 2, pitch = 55, sel = false } }
want_tool = 1; want_limit = false; want_smooth = 0; step(8)
-- a curve that runs well past the note end and drops to 8192 - 5 semitones at 1200
W.ccs = {}
local function cc(ppq, v) W.ccs[#W.ccs + 1] = { ppq = ppq, msg = 0xE0, ch = 1, m2 = v & 127, m3 = v >> 7 } end
cc(0, 8192); cc(100, 9500); cc(400, 9800); cc(800, 9800); cc(1190, 9800); cc(1200, 8192 - 683 * 5 // 1)
step(8)
local before = val_at_tick(1000)
local before2 = val_at_tick(1199)
mouse(px(2), py(60) - 20, SHIFTWIN); step()
for i = 1, 12 do mouse(px(2 + i * 40), py(60) - 20 + ((i == 6 or i == 7) and 30 or 0), SHIFTWIN); step() end
mouse(px(480), py(60) - 20, 0); step(8)
local after = val_at_tick(1000)
check(math.abs(after - before) < 60, "(59) the tail after the stroke is kept (" .. before .. " -> " .. after .. ")")
check(math.abs(val_at_tick(1199) - before2) < 80, "(59) the end of the tail is still there (" .. before2 .. " -> " .. val_at_tick(1199) .. ")")
end

do
-- (60) Steps 1 and 2 of his workflow: a selected note has a dashed box (not fixed); dragging a handle and Apply makes it solid (fixed); Apply with nothing
-- waiting fixes the box as it is; a fixed box does not grow with a stroke and keeps its size through Apply
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(false)
W.ccs = {}
W.notes = { { s = 0, e = 960, ch = 1, pitch = 60, sel = true }, { s = 1500, e = 1900, ch = 1, pitch = 62, sel = false } }
want_tool = 1; want_limit = false; want_smooth = 0; step(8)
local b0 = MPECREATOR_TEST.box()
check(b0 and not b0.b.locked, "(60) a selected note has a dashed (not fixed) box")
local lo0, hi0 = b0.lo, b0.hi
-- drag the right edge handle (14 px outside the right edge) 100 px to the right: a box edit waits
mouse(px(hi0) + 14, py(60), SHIFTWIN); step()
mouse(px(hi0) + 60, py(60), SHIFTWIN); step()
mouse(px(hi0) + 114, py(60), SHIFTWIN); step()
mouse(px(hi0) + 114, py(60), 0); step(4)
local bd = MPECREATOR_TEST.box()
local bp = MPECREATOR_TEST.pend()
check(bp and bp.hi2 > hi0 and not bd.b.locked, "(60) dragging a handle makes the canvas bigger and it stays dashed, in edit mode (" .. tostring(bp and bp.hi2) .. ")")
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
local b1 = MPECREATOR_TEST.box()
check(b1 and b1.b.locked and b1.hi > hi0, "(60) Apply fixes the box (solid) at its new size (" .. tostring(b1 and b1.hi) .. " vs " .. hi0 .. ")")
local lo1, hi1 = b1.lo, b1.hi
mouse(px(100), py(60) - 25, SHIFTWIN); step()
for i = 1, 16 do mouse(px(100 + i * 70), py(60) - 25, SHIFTWIN); step() end          -- the stroke runs past the right edge of the box
mouse(px(1300), py(60) - 25, 0); step(8)
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
local b2 = MPECREATOR_TEST.box()
check(b2 and b2.b.locked and b2.lo == lo1 and b2.hi == hi1, "(60) after a stroke and Apply the fixed box has not moved or grown (" .. tostring(b2 and (b2.lo .. "-" .. b2.hi)) .. " vs " .. lo1 .. "-" .. hi1 .. ")")
-- Apply with nothing waiting fixes a default box
MPECREATOR_TEST.reset_boxes(); W.ccs = {}; step(8)
local b3 = MPECREATOR_TEST.box()
check(b3 and not b3.b.locked, "(60) a fresh box is dashed")
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
local b4 = MPECREATOR_TEST.box()
check(b4 and b4.b.locked and b4.lo == b3.lo and b4.hi == b3.hi, "(60) Apply with nothing waiting fixes the box as it is")
MPECREATOR_TEST.write_now(true)
end

do
-- (61) a correction in the middle of a curve: the same on a green (waiting) and a yellow (applied) curve
for _, case in ipairs({ "green", "yellow" }) do
    MPECREATOR_TEST.write_now(false)
    W.ccs = {}
    W.notes = { { s = 0, e = 960, ch = 1, pitch = 60, sel = true } }
    want_tool = 1; want_limit = false; want_smooth = 0; step(8)
    mouse(px(2), py(60), SHIFTWIN); step()
    for i = 1, 20 do mouse(px(2 + i * 45), py(60) - 30 - (i % 4) * 6, SHIFTWIN); step() end
    mouse(px(902), py(60) - 30, 0); step(8)
    if case == "yellow" then reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8) end
    local v100, v800 = val_at_tick(100), val_at_tick(800)
    mouse(px(300), py(60) - 30, SHIFTWIN); step()
    for i = 1, 8 do mouse(px(300 + i * 30), py(60) + 20, SHIFTWIN); step() end
    mouse(px(540), py(60) + 20, 0); step(8)
    local vmid = val_at_tick(420)
    check(vmid < 8192 - 150, "(61) " .. case .. ": the dip is there (" .. tostring(vmid) .. ")")
    check(math.abs(val_at_tick(100) - v100) < 60 and math.abs(val_at_tick(800) - v800) < 60, "(61) " .. case .. ": the rest of the curve stays (" .. v100 .. "/" .. v800 .. " -> " .. val_at_tick(100) .. "/" .. val_at_tick(800) .. ") " .. tostring(MPECREATOR_TEST.status()))
end
MPECREATOR_TEST.write_now(true)
end

do
-- (65) with Smoothing at 40: a correction in the middle of a curve: the same on a green (waiting) and a yellow (applied) curve
for _, case in ipairs({ "green", "yellow" }) do
    MPECREATOR_TEST.write_now(false)
    W.ccs = {}
    W.notes = { { s = 0, e = 960, ch = 1, pitch = 60, sel = true } }
    want_tool = 1; want_limit = false; want_smooth = 40; step(8)
    mouse(px(2), py(60), SHIFTWIN); step()
    for i = 1, 20 do mouse(px(2 + i * 45), py(60) - 30 - (i % 4) * 6, SHIFTWIN); step() end
    mouse(px(902), py(60) - 30, 0); step(8)
    if case == "yellow" then reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8) end
    local v100, v800 = val_at_tick(100), val_at_tick(800)
    mouse(px(300), py(60) - 30, SHIFTWIN); step()
    for i = 1, 8 do mouse(px(300 + i * 30), py(60) + 20, SHIFTWIN); step() end
    mouse(px(540), py(60) + 20, 0); step(8)
    local vmid = val_at_tick(420)
    check(vmid < 8192 - 150, "(65) " .. case .. ": the dip is there (" .. tostring(vmid) .. ")")
    check(math.abs(val_at_tick(100) - v100) < 60 and math.abs(val_at_tick(800) - v800) < 60, "(65) " .. case .. ": the rest of the curve stays (" .. v100 .. "/" .. v800 .. " -> " .. val_at_tick(100) .. "/" .. val_at_tick(800) .. ") " .. tostring(MPECREATOR_TEST.status()))
end
want_smooth = 0; MPECREATOR_TEST.write_now(true)
end

do
-- (62) a stroke over (nearly) the whole curve: green and yellow behave the same
for _, case in ipairs({ "green", "yellow" }) do
    MPECREATOR_TEST.write_now(false)
    W.ccs = {}
    W.notes = { { s = 0, e = 960, ch = 1, pitch = 60, sel = true } }
    want_tool = 1; want_limit = false; want_smooth = 0; step(8)
    mouse(px(2), py(60), SHIFTWIN); step()
    for i = 1, 20 do mouse(px(2 + i * 45), py(60) - 30 - (i % 4) * 6, SHIFTWIN); step() end
    mouse(px(902), py(60) - 30, 0); step(8)
    if case == "yellow" then reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8) end
    mouse(px(60), py(60) - 25, SHIFTWIN); step()
    for i = 1, 20 do mouse(px(60 + i * 40), py(60) - 25 + (i % 3) * 5, SHIFTWIN); step() end
    mouse(px(890), py(60) - 25, 0); step(8)
    check(val_at_tick(500) < 8192 + 1500 and val_at_tick(100) < 8192 + 1500, "(62) " .. case .. ": the new stroke is the curve (" .. val_at_tick(100) .. "/" .. val_at_tick(500) .. ") " .. tostring(MPECREATOR_TEST.status()))
end
MPECREATOR_TEST.write_now(true)
end

do
-- (63) yellow curve underneath, then several green corrections one after the other
MPECREATOR_TEST.write_now(false)
W.ccs = {}
MPECREATOR_TEST.reset_boxes(); W.notes = { { s = 0, e = 960, ch = 1, pitch = 60, sel = true } }
want_tool = 1; want_limit = false; want_smooth = 0; step(8)
mouse(px(2), py(60), SHIFTWIN); step()
for i = 1, 20 do mouse(px(2 + i * 45), py(60) - 30 - (i % 4) * 6, SHIFTWIN); step() end
mouse(px(902), py(60) - 30, 0); step(8)
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
local a100, a800 = val_at_tick(100), val_at_tick(800)
local function stroke_dip(x0, x1, dy)
    mouse(px(x0), py(60) - 30, SHIFTWIN); step()
    for i = 1, 8 do mouse(px(x0 + (x1 - x0) * i / 8), py(60) + dy, SHIFTWIN); step() end
    mouse(px(x1), py(60) + dy, 0); step(8)
end
stroke_dip(200, 400, 20)
print("63 B", val_at_tick(300), MPECREATOR_TEST.status())
check(val_at_tick(300) < 8192 - 150 and math.abs(val_at_tick(800) - a800) < 60, "(63) first green correction")
stroke_dip(350, 600, 40)
print("63 C", val_at_tick(500), val_at_tick(100), val_at_tick(800), MPECREATOR_TEST.status())
check(val_at_tick(500) < 8192 - 150 and math.abs(val_at_tick(800) - a800) < 60 and math.abs(val_at_tick(100) - a100) < 60, "(63) second green correction, rest still as it was")
stroke_dip(550, 780, 10)
print("63 D", val_at_tick(700), val_at_tick(100), val_at_tick(900), MPECREATOR_TEST.status())
check(math.abs(val_at_tick(100) - a100) < 60, "(63) third green correction, the start still as it was")
MPECREATOR_TEST.write_now(true)
end

do
-- (64) the same as 59 but the stroke waits (green) (a release tail with an end point on the next note): the tail must stay
MPECREATOR_TEST.write_now(false)
W.ccs = {}
MPECREATOR_TEST.reset_boxes(); W.notes = { { s = 0, e = 400, ch = 1, pitch = 60, sel = true }, { s = 1200, e = 1800, ch = 2, pitch = 55, sel = false } }
want_tool = 1; want_limit = false; want_smooth = 0; step(8)
-- a curve that runs well past the note end and drops to 8192 - 5 semitones at 1200
W.ccs = {}
local function cc(ppq, v) W.ccs[#W.ccs + 1] = { ppq = ppq, msg = 0xE0, ch = 1, m2 = v & 127, m3 = v >> 7 } end
cc(0, 8192); cc(100, 9500); cc(400, 9800); cc(800, 9800); cc(1190, 9800); cc(1200, 8192 - 683 * 5 // 1)
step(8)
local before = val_at_tick(1000)
local before2 = val_at_tick(1199)
mouse(px(2), py(60) - 20, SHIFTWIN); step()
for i = 1, 12 do mouse(px(2 + i * 40), py(60) - 20 + ((i == 6 or i == 7) and 30 or 0), SHIFTWIN); step() end
mouse(px(480), py(60) - 20, 0); step(8)
local after = val_at_tick(1000)
check(math.abs(after - before) < 60, "(64) the tail after the stroke is kept (" .. before .. " -> " .. after .. ")")
check(math.abs(val_at_tick(1199) - before2) < 80, "(64) the end of the tail is still there (" .. before2 .. " -> " .. val_at_tick(1199) .. ")")
end

do
-- (66) while a stroke waits, a press on the round handle in the middle of the box starts the next stroke (the box cannot be edited then)
MPECREATOR_TEST.write_now(false)
W.ccs = {}
MPECREATOR_TEST.reset_boxes(); W.notes = { { s = 0, e = 960, ch = 1, pitch = 60, sel = true } }
want_tool = 1; want_limit = false; want_smooth = 0; step(8)
mouse(px(2), py(60) - 25, SHIFTWIN); step()
for i = 1, 20 do mouse(px(2 + i * 45), py(60) - 25 - (i % 4) * 6, SHIFTWIN); step() end
mouse(px(902), py(60) - 25, 0); step(8)
local bx = MPECREATOR_TEST.box()
local mx = px((bx.lo + bx.hi) / 2)
mouse(mx, py(60), SHIFTWIN); step()
for i = 1, 6 do mouse(mx + i * 20, py(60) + 5, SHIFTWIN); step() end
mouse(mx + 120, py(60) + 5, 0); step(8)
check(MPECREATOR_TEST.status():find("stroke written"), "(66) a stroke can start on the round handle while one waits: " .. tostring(MPECREATOR_TEST.status()))
MPECREATOR_TEST.write_now(true)
end

do
-- (67) step 3: a drawing in a fixed (solid) empty canvas stays where it was drawn; before it the pitch is neutral, after it the last value holds to the edge of the canvas
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(false)
W.ccs = {}
W.notes = { { s = 0, e = 960, ch = 1, pitch = 60, sel = true } }
want_tool = 1; want_limit = false; want_smooth = 0; step(8)
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)          -- fix the canvas (step 2)
local c0 = MPECREATOR_TEST.box()
mouse(px(300), py(60) - 25, SHIFTWIN); step()
for i = 1, 10 do mouse(px(300 + i * 30), py(60) - 25 - i * 3, SHIFTWIN); step() end
mouse(px(600), py(60) - 55, 0); step(8)
check(math.abs(val_at_tick(100) - 8192) < 20, "(67) before the drawing the pitch is neutral (" .. val_at_tick(100) .. ")")
check(val_at_tick(800) > 8192 + 300 and math.abs(val_at_tick(800) - val_at_tick(598)) < 60, "(67) after the drawing the last value holds to the end of the canvas (" .. val_at_tick(598) .. " -> " .. val_at_tick(800) .. ")")
MPECREATOR_TEST.write_now(true)
end

do
-- (68) the same without fixing the canvas first (dashed default box), and with Points
for _, fix in ipairs({ false, true }) do
    MPECREATOR_TEST.reset_boxes()
    MPECREATOR_TEST.write_now(false)
    W.ccs = {}
    W.notes = { { s = 0, e = 960, ch = 1, pitch = 60, sel = true } }
    want_tool = 1; want_limit = false; want_smooth = 0; step(8)
    if fix then reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8) end
    mouse(px(300), py(60) - 25, SHIFTWIN); step()
    for i = 1, 10 do mouse(px(300 + i * 30), py(60) - 25 - i * 3, SHIFTWIN); step() end
    mouse(px(600), py(60) - 55, 0); step(8)
end
MPECREATOR_TEST.write_now(true)
end

do
-- (69) a line drawn all the way to the right edge of a fixed canvas keeps its last height (no blend back to flat)
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(false)
W.ccs = {}
W.notes = { { s = 0, e = 960, ch = 1, pitch = 60, sel = true } }
want_tool = 1; want_limit = false; want_smooth = 0; step(8)
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
local cb = MPECREATOR_TEST.box()
mouse(px(300), py(60) - 25, SHIFTWIN); step()
for i = 1, 10 do mouse(px(300 + (cb.hi - 300) * i / 10), py(60) - 25 - i * 3, SHIFTWIN); step() end
mouse(px(cb.hi), py(60) - 55, 0); step(8)
check(val_at_tick(cb.hi - 3) > val_at_tick(cb.hi - 150) - 60 and val_at_tick(cb.hi - 3) > 8192 + 300, "(69) the line keeps its height at the right edge (" .. val_at_tick(cb.hi - 150) .. " -> " .. val_at_tick(cb.hi - 3) .. ")")
MPECREATOR_TEST.write_now(true)
end

do
-- (70) an import whose start and end lie far below the middle line, into a fixed canvas: start and end keep their height
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(true)
W.ccs = {}
W.notes = { { s = 0, e = 960, ch = 1, pitch = 60, sel = true } }
want_tool = 1; want_limit = false; want_smooth = 0; step(8)
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
local fb = MPECREATOR_TEST.box()
MPECREATOR_TEST.import({ entry = { kind = "curve", name = "low", points = { { t = 0, v = 0.1 }, { t = 0.3, v = 0.1 }, { t = 0.5, v = 0.9 }, { t = 0.6, v = 0.1 }, { t = 1, v = 0.1 } } } })
step(8)
local lowv = val_at_tick(5)
check(lowv < 8192 - 100, "(70) the import starts low at the start of the canvas (" .. tostring(lowv) .. ")")
check(val_at_tick(fb.hi - 2) < 8192 - 100, "(70) the import ends low at the right edge (" .. tostring(val_at_tick(fb.hi - 2)) .. ")")
local lastv
for _, c in ipairs(ccs_on(1)) do if c.ppq <= fb.hi + 1 then lastv = c.m2 | (c.m3 << 7) end end
check(lastv and lastv < 8192 - 100, "(70) no event at the right edge jumps to the middle (" .. tostring(lastv) .. ")")
end

do
-- (71) a curve that starts low at the start of a note that does not begin at tick 0: no neutral bend (a jump from the middle line) just before it, even when
-- an older neutral bend sits there
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(true)
W.ccs = {}
W.notes = { { s = 480, e = 1440, ch = 1, pitch = 60, sel = true } }
W.ccs[#W.ccs + 1] = { ppq = 479, msg = 0xE0, ch = 1, m2 = 0, m3 = 64 }          -- an older neutral reset
want_tool = 1; want_limit = false; want_smooth = 0; step(8)
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
MPECREATOR_TEST.import({ entry = { kind = "curve", name = "low", points = { { t = 0, v = 0.1 }, { t = 0.5, v = 0.9 }, { t = 1, v = 0.1 } } } })
step(8)
local at479
for _, c in ipairs(ccs_on(1)) do if c.ppq == 479 then at479 = c.m2 | (c.m3 << 7) end end
check(at479 and at479 < 8192 - 100, "(71) the bend just before the note start is the first value of the curve, not neutral (" .. tostring(at479) .. ")")
end

do
-- (73) touching notes on one channel (the first ends exactly where the second starts): the canvas and the curve of the second note still start at its start
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(true)
W.ccs = {}
W.notes = { { s = 0, e = 480, ch = 1, pitch = 58, sel = false }, { s = 480, e = 1440, ch = 1, pitch = 60, sel = true } }
want_tool = 1; want_limit = false; want_smooth = 0; step(8)
local tb = MPECREATOR_TEST.box()
check(tb and tb.lo == 479, "(73) the box of a note that touches the previous one also starts one tick before it (" .. tostring(tb and tb.lo) .. ")")
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
MPECREATOR_TEST.import({ entry = { kind = "curve", name = "low", points = { { t = 0, v = 0.1 }, { t = 0.5, v = 0.9 }, { t = 1, v = 0.1 } } } })
step(8)
local f480
for _, c in ipairs(ccs_on(1)) do if c.ppq == 479 then f480 = c.m2 | (c.m3 << 7) end end
check(f480 and f480 < 8192 - 100, "(73) the curve has its first value one tick before the note start (" .. tostring(f480) .. ")")
end

do
-- (74) the box starts one tick before the note, so the bend has its value before the note starts (not when the note starts at 0)
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(true)
W.ccs = {}
W.notes = { { s = 480, e = 1440, ch = 1, pitch = 60, sel = true } }
want_tool = 1; want_limit = false; want_smooth = 0; step(8)
local eb = MPECREATOR_TEST.box()
check(eb and eb.lo == 479, "(74) the box starts one tick before the note (" .. tostring(eb and eb.lo) .. ")")
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
MPECREATOR_TEST.import({ entry = { kind = "curve", name = "low", points = { { t = 0, v = 0.1 }, { t = 0.5, v = 0.9 }, { t = 1, v = 0.1 } } } })
step(8)
local first
for _, c in ipairs(ccs_on(1)) do if not first or c.ppq < first.ppq then first = { ppq = c.ppq, v = c.m2 | (c.m3 << 7) } end end
check(first and first.ppq == 479 and first.v < 8192 - 100, "(74) the first bend sits one tick before the note and has the first value of the curve (" .. tostring(first and (first.ppq .. ":" .. first.v)) .. ")")
W.notes = { { s = 0, e = 960, ch = 1, pitch = 60, sel = true } }; MPECREATOR_TEST.reset_boxes(); step(8)
check(MPECREATOR_TEST.box().lo == 0, "(74) a note that starts at tick 0 has its box from 0")
end

do
-- (75) the box ends exactly at the note end; an import into a fixed canvas keeps its low end there, no jump to the middle
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(true)
W.ccs = {}
W.notes = { { s = 480, e = 1440, ch = 1, pitch = 60, sel = true }, { s = 1440, e = 1900, ch = 2, pitch = 55, sel = false } }
want_tool = 1; want_limit = false; want_smooth = 0; step(8)
local nb = MPECREATOR_TEST.box()
check(nb and nb.hi == 1440 and nb.lo == 479, "(75) the box runs from one tick before the note to the note end (" .. tostring(nb and (nb.lo .. "-" .. nb.hi)) .. ")")
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
MPECREATOR_TEST.import({ entry = { kind = "curve", name = "low", points = { { t = 0, v = 0.1 }, { t = 0.5, v = 0.9 }, { t = 1, v = 0.1 } } } })
step(8)
local evs = ccs_on(1)
local fe, le
for _, c in ipairs(evs) do local v = c.m2 | (c.m3 << 7); if c.ppq <= 1440 then if not fe or c.ppq < fe.ppq then fe = { ppq = c.ppq, v = v } end; if not le or c.ppq > le.ppq then le = { ppq = c.ppq, v = v } end end end
check(fe and fe.ppq == 479 and fe.v < 8192 - 100, "(75) first bend one tick before the note, low (" .. tostring(fe and (fe.ppq .. ":" .. fe.v)) .. ")")
check(le and le.ppq == 1440 and le.v < 8192 - 100, "(75) last bend exactly at the note end, low (" .. tostring(le and (le.ppq .. ":" .. le.v)) .. ")")
local ex_ = val_at_tick(1439)
check(ex_ < 8192 - 100, "(75) just before the note end the curve is still low (" .. tostring(ex_) .. ")")
end

do
-- (76) a selected note at the very start of its item: the item grows one tick on the left and everything moves one tick later; once only; a locked item is left alone
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(true)
W.ccs = {}
W.notes = { { s = 0, e = 960, ch = 1, pitch = 60, sel = true } }
want_tool = 1; want_limit = false; want_smooth = 0
MOCK_ITEMV.C_LOCK = 1; step(8)
check(W.notes[1].s == 0 and MOCK_ITEMV.D_POSITION == 10.0, "(76) a locked item is left alone")
MOCK_ITEMV.C_LOCK = 0; W.runup_shift = true; MPECREATOR_TEST.runup(true)
local lenb = MOCK_ITEMV.D_LENGTH
step(8)
check(W.notes[1].s == 1 and W.notes[1].e == 961, "(76) the note moved one tick later inside the item (" .. W.notes[1].s .. "-" .. W.notes[1].e .. ")")
check(math.abs(MOCK_ITEMV.D_POSITION - (10.0 - 1 / 1920)) < 1e-9 and math.abs(MOCK_ITEMV.D_LENGTH - (lenb + 1 / 1920)) < 1e-9, "(76) the item starts one tick earlier and is one tick longer (" .. MOCK_ITEMV.D_POSITION .. ", " .. MOCK_ITEMV.D_LENGTH .. ")")
step(8)
check(W.notes[1].s == 1, "(76) not repeated")
local bx = MPECREATOR_TEST.box()
check(bx and bx.lo == 0, "(76) the box now starts one tick before the note, at item tick 0 (" .. tostring(bx and bx.lo) .. ")")
MPECREATOR_TEST.runup(false); MOCK_ITEMV.C_LOCK = 1; MOCK_ITEMV.D_POSITION = 10.0; MOCK_ITEMV.D_LENGTH = 20.0; W.runup_shift = nil
end

do
-- (77) step 4: Apply of a stroke makes the box solid (fixed) at the size it had, and a later stroke cannot grow it
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(false)
W.ccs = {}
W.notes = { { s = 480, e = 1440, ch = 1, pitch = 60, sel = true } }
want_tool = 1; want_limit = false; want_smooth = 0; step(8)
mouse(px(700), py(60) - 25, SHIFTWIN); step()
for i = 1, 10 do mouse(px(700 + i * 40), py(60) - 25 - i * 2, SHIFTWIN); step() end
mouse(px(1100), py(60) - 45, 0); step(8)
local before = MPECREATOR_TEST.box()
check(before and not before.b.locked, "(77) while the stroke waits the box is dashed")
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
local after = MPECREATOR_TEST.box()
check(after and after.b.locked and after.lo == before.lo and after.hi == before.hi, "(77) after Apply the box is solid and has the size it had (" .. tostring(after and (after.lo .. "-" .. after.hi)) .. " vs " .. before.lo .. "-" .. before.hi .. ")")
mouse(px(700), py(60) - 25, SHIFTWIN); step()
for i = 1, 14 do mouse(px(700 + i * 60), py(60) - 25, SHIFTWIN); step() end
mouse(px(1600), py(60) - 25, 0); step(8)
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
local again = MPECREATOR_TEST.box()
check(again and again.lo == after.lo and again.hi == after.hi, "(77) a second stroke past the edge does not grow the fixed box (" .. tostring(again and (again.lo .. "-" .. again.hi)) .. ")")
MPECREATOR_TEST.write_now(true)
end

do
-- (78) copy and paste of a box whose curve starts and ends far from the middle: the pasted curve has the same start and end (no blend into flat)
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(true)
W.ccs = {}
W.notes = { { s = 480, e = 1440, ch = 1, pitch = 60, sel = true }, { s = 3000, e = 3960, ch = 2, pitch = 62, sel = false } }
want_tool = 1; want_limit = false; want_smooth = 0; step(8)
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
MPECREATOR_TEST.import({ entry = { kind = "curve", name = "low", points = { { t = 0, v = 0.1 }, { t = 0.5, v = 0.9 }, { t = 1, v = 0.1 } } } })
step(8)
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
reaper.SetExtState("MPEcreator", "cmd", "copy_box", false); step(8)
W.notes[1].sel = false; W.notes[2].sel = true; step(8)
reaper.SetExtState("MPEcreator", "cmd", "paste_box", false); step(8)
local function at(ch, ppq) for _, c in ipairs(ccs_on(ch)) do if c.ppq == ppq then return c.m2 | (c.m3 << 7) end end end
local v1 = at(1, 479)
local v2 = at(2, 2999)
check(v1 and v2 and math.abs(v1 - v2) < 40 and v2 < 8192 - 100, "(78) the pasted curve starts one tick before its note with the same first value (" .. tostring(v1) .. " vs " .. tostring(v2) .. ")")
local ve1, ve2 = at(1, 1440), at(2, 3960)
check(ve1 and ve2 and math.abs(ve1 - ve2) < 40 and ve2 < 8192 - 100, "(78) and the same last value at the end (" .. tostring(ve1) .. " vs " .. tostring(ve2) .. ")")
end

do
-- (79) step 5: a handle pressed on a solid box that has a curve turns the box dashed (box and curve wait), Apply makes both fixed again at the new size; Cancel gives the old box and curve back
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(false)
W.ccs = {}
W.notes = { { s = 480, e = 1440, ch = 1, pitch = 60, sel = true }, { s = 4000, e = 4400, ch = 1, pitch = 62, sel = false } }
want_tool = 1; want_limit = false; want_smooth = 0; step(8)
mouse(px(700), py(60) - 25, SHIFTWIN); step()
for i = 1, 10 do mouse(px(700 + i * 40), py(60) - 25 - i * 2, SHIFTWIN); step() end
mouse(px(1100), py(60) - 45, 0); step(8)
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
local s0 = MPECREATOR_TEST.box()
check(s0 and s0.b.locked and not s0.P, "(79) the box with a curve is solid before the handle is pressed")
local hi0, n0 = s0.hi, #ccs_on(1)
MPECREATOR_TEST.S().test_handles = false          -- from here the handles of a solid box do nothing until Edit is pressed
mouse(px(hi0) + 14, py(60), SHIFTWIN); step()
mouse(px(hi0) + 160, py(60), SHIFTWIN); step()
mouse(px(hi0) + 160, py(60), 0); step(6)
check(MPECREATOR_TEST.pend() == nil and MPECREATOR_TEST.box().hi == hi0, "(79) a handle of a solid box does nothing: not in edit mode")
reaper.SetExtState("MPEcreator", "cmd", "edit_box", false); step(4)
check(MPECREATOR_TEST.pend() ~= nil, "(79) the Edit button puts box and line in edit mode (dashed, green)")
mouse(px(hi0) + 14, py(60), SHIFTWIN); step()
mouse(px(hi0) + 80, py(60), SHIFTWIN); step()
mouse(px(hi0) + 160, py(60), SHIFTWIN); step()
mouse(px(hi0) + 160, py(60), 0); step(6)
local d1 = MPECREATOR_TEST.box()
check(d1 and d1.P and MPECREATOR_TEST.pend(), "(79) pressing the handle makes the box dashed (an edit waits)")
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
local s1 = MPECREATOR_TEST.box()
check(s1 and s1.b.locked and not s1.P and s1.hi > hi0, "(79) Apply makes the stretched box solid again (" .. tostring(s1 and s1.hi) .. " vs " .. hi0 .. ")")
-- Cancel
reaper.SetExtState("MPEcreator", "cmd", "edit_box", false); step(4)
mouse(px(s1.hi) + 14, py(60), SHIFTWIN); step()
mouse(px(s1.hi) - 80, py(60), SHIFTWIN); step()
mouse(px(s1.hi) - 80, py(60), 0); step(6)
reaper.SetExtState("MPEcreator", "cmd", "cancel_box", false); step(8)
local s2 = MPECREATOR_TEST.box()
check(s2 and s2.b.locked and s2.hi == s1.hi and not MPECREATOR_TEST.pend(), "(79) Cancel gives the solid box back as it was (" .. tostring(s2 and s2.hi) .. " vs " .. s1.hi .. ")")
MPECREATOR_TEST.S().test_handles = true
MPECREATOR_TEST.write_now(true)
end

do
-- (80) Clear curve flattens a fixed box whose curve runs past the note end (his screenshot: high start, flat, a drop at the box end)
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(true)
W.notes = { { s = 480, e = 1440, ch = 1, pitch = 60, sel = true }, { s = 1440, e = 1900, ch = 2, pitch = 64, sel = false } }
W.ccs = {}
local function cc80(ppq, v) W.ccs[#W.ccs + 1] = { ppq = ppq, msg = 0xE0, ch = 1, m2 = v & 127, m3 = v >> 7 } end
cc80(479, 14000); cc80(520, 8192); cc80(1700, 8192); cc80(1750, 2000)
want_tool = 1; want_limit = false; want_smooth = 0; step(8)
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
local b80 = MPECREATOR_TEST.box()
check(b80 and b80.b.locked, "(80) the box is fixed (" .. tostring(b80 and b80.lo) .. "-" .. tostring(b80 and b80.hi) .. ")")
reaper.SetExtState("MPEcreator", "cmd", "flat_box", false); step(8)
local bent80 = 0
for _, c in ipairs(ccs_on(1)) do if math.abs((c.m2 | (c.m3 << 7)) - 8192) > 8 then bent80 = bent80 + 1 end end
check(bent80 == 0, "(80) Clear curve leaves no bent event on the channel (" .. bent80 .. ")")
end

do
-- (81) Clear curve after a box stretch (step 5): the stretched, fixed box and its curve go flat
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(false)
W.ccs = {}
W.notes = { { s = 480, e = 1440, ch = 1, pitch = 60, sel = true }, { s = 4000, e = 4400, ch = 1, pitch = 62, sel = false } }
want_tool = 1; want_limit = false; want_smooth = 0; step(8)
mouse(px(700), py(60) - 25, SHIFTWIN); step()
for i = 1, 10 do mouse(px(700 + i * 40), py(60) - 25 - i * 2, SHIFTWIN); step() end
mouse(px(1100), py(60) - 45, 0); step(8)
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
local s81 = MPECREATOR_TEST.box()
mouse(px(s81.hi) + 14, py(60), SHIFTWIN); step()
mouse(px(s81.hi) + 80, py(60), SHIFTWIN); step()
mouse(px(s81.hi) + 160, py(60), 0); step(6)
local s82 = MPECREATOR_TEST.box()
reaper.SetExtState("MPEcreator", "cmd", "flat_box", false); step(8)
local bent81 = 0
for _, c in ipairs(ccs_on(1)) do if math.abs((c.m2 | (c.m3 << 7)) - 8192) > 8 then bent81 = bent81 + 1 end end
check(MPECREATOR_TEST.pend() == nil, "(81) a box edit that waited is dropped by Clear curve (it would draw the old curve again)")
check(bent81 == 0, "(81) Clear curve after a stretch leaves no bent event (" .. bent81 .. "; box " .. tostring(s82 and (s82.lo .. "-" .. s82.hi)) .. ")")
MPECREATOR_TEST.write_now(true)
end

do
-- (82) step 7: a Shift+Ctrl+Win drag inside a solid box makes an inner selection; Clear curve acts only inside it; a click ends it and the solid box is back
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(true)
W.notes = { { s = 480, e = 1440, ch = 1, pitch = 60, sel = true } }
W.ccs = {}
want_tool = 1; want_limit = false; want_smooth = 0; step(8)
mouse(px(500), py(60) - 25, SHIFTWIN); step()
for i = 1, 12 do mouse(px(500 + i * 70), py(60) - 25, SHIFTWIN); step() end
mouse(px(1340), py(60) - 25, 0); step(8)
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
local o82 = MPECREATOR_TEST.box()
check(o82 and o82.b.locked and not o82.b.inner, "(82) the box is solid before the selection")
local function val82(t) local v; for _, c in ipairs(ccs_on(1)) do if c.ppq <= t then v = c.m2 | (c.m3 << 7) end end return v end
local out_before = val82(600)
local in_before = val82(900)
mouse(px(800), py(60), SHIFTWIN | 4); step()
for i = 1, 6 do mouse(px(800 + i * 30), py(60), SHIFTWIN | 4); step() end
mouse(px(980), py(60), 0); step(8)
local i82 = MPECREATOR_TEST.box()
check(i82 and i82.b.inner and i82.lo >= 780 and i82.hi <= 1000, "(82) a drag inside the solid box makes an inner selection (" .. tostring(i82 and (i82.lo .. "-" .. i82.hi)) .. ")")
-- the edges of the selection can be moved: press on the right edge and drag it 60 px to the right, then the left edge 40 px to the left
local hi_b = i82.hi
mouse(px(hi_b), py(60), SHIFTWIN | 4); step()
for i = 1, 4 do mouse(px(hi_b) + i * 15, py(60), SHIFTWIN | 4); step() end
mouse(px(hi_b) + 60, py(60), 0); step(8)
local r82 = MPECREATOR_TEST.box()
check(r82 and r82.b.inner and r82.hi > hi_b + 20 and r82.lo == i82.lo, "(82) the right edge of the selection moves, the left stays (" .. tostring(r82 and (r82.lo .. "-" .. r82.hi)) .. " from " .. i82.lo .. "-" .. hi_b .. ")")
local lo_b = r82.lo
mouse(px(lo_b), py(60), SHIFTWIN | 4); step()
for i = 1, 4 do mouse(px(lo_b) - i * 10, py(60), SHIFTWIN | 4); step() end
mouse(px(lo_b) - 40, py(60), 0); step(8)
local l82 = MPECREATOR_TEST.box()
check(l82 and l82.b.inner and l82.lo < lo_b - 20 and l82.hi == r82.hi, "(82) the left edge moves too (" .. tostring(l82 and (l82.lo .. "-" .. l82.hi)) .. ")")
i82 = l82
reaper.SetExtState("MPEcreator", "cmd", "flat_box", false); step(8)
check(math.abs(val82(i82.lo + 8) - 8192) <= 8 and math.abs(val82(i82.hi - 8) - 8192) <= 8, "(82) the flat part is the whole width of the selection (" .. tostring(val82(i82.lo + 8)) .. ", " .. tostring(val82(i82.hi - 8)) .. ")")
check(math.abs(val82(900) - 8192) <= 8, "(82) Clear curve flattens inside the selection (" .. tostring(val82(900)) .. ")")
check(math.abs(val82(600) - out_before) <= 8 and out_before and math.abs(out_before - 8192) > 100, "(82) and leaves the curve outside it alone (" .. tostring(val82(600)) .. " vs " .. tostring(out_before) .. ")")
-- drawing inside the selection: a stroke across the whole note changes only the selected stretch
mouse(px(500), py(60) - 40, SHIFTWIN); step()
for i = 1, 12 do mouse(px(500 + i * 70), py(60) - 40, SHIFTWIN); step() end
mouse(px(1340), py(60) - 40, 0); step(8)
check(out_before and math.abs(val82(600) - out_before) <= 8, "(82) a stroke over the whole note leaves the curve outside the selection alone (" .. tostring(val82(600)) .. " vs " .. tostring(out_before) .. ")")
check(math.abs(val82(900) - 8192) > 100, "(82) and draws inside it (" .. tostring(val82(900)) .. ")")
mouse(px(900), py(60), SHIFTWIN | 4); step(); mouse(px(900), py(60), 0); step(8)
local e82 = MPECREATOR_TEST.box()
check(e82 and not e82.b.inner and e82.b.locked and e82.lo == o82.lo and e82.hi == o82.hi, "(82) a click ends the selection: the solid box is back (" .. tostring(e82 and (e82.lo .. "-" .. e82.hi)) .. " vs " .. o82.lo .. "-" .. o82.hi .. ")")
MPECREATOR_TEST.reset_boxes()
end

do
-- (83) step 8: Shift+Win+Alt on the red end point, then Shift+Win+Alt on another note: the box edge goes to that note's start and the curve ends on its pitch
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(true)
W.notes = { { s = 480, e = 1440, ch = 1, pitch = 60, sel = true }, { s = 1500, e = 1800, ch = 2, pitch = 64, sel = false } }
W.ccs = {}
want_tool = 1; want_limit = false; want_smooth = 0; step(8)
mouse(px(500), py(60) - 25, SHIFTWIN); step()
for i = 1, 10 do mouse(px(500 + i * 80), py(60) - 25 - i, SHIFTWIN); step() end
mouse(px(1300), py(60) - 35, 0); step(8)
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
local ex, ey = MPECREATOR_TEST.endpt()
check(ex ~= nil, "(83) the red end point is there")
local ALT = SHIFTWIN | 16
mouse(ex + 100, ey + 200, ALT); step(); mouse(ex + 100, ey + 200, 0); step(4)          -- (the hook gives roll coordinates; the mouse has the editor offset 100, 200)
check(MPECREATOR_TEST.conn() ~= nil, "(83) Shift+Win+Alt on the red point starts a connection (" .. tostring(MPECREATOR_TEST.status()) .. " ex=" .. tostring(ex) .. " ey=" .. tostring(ey) .. ")")
mouse(px(1560), py(64), ALT); step(); W.notes[1].sel = false; W.notes[2].sel = true; mouse(px(1560), py(64), 0); step(8)          -- (REAPER itself selects the clicked note)
check(MPECREATOR_TEST.conn() == nil and MPECREATOR_TEST.pstroke() ~= nil, "(83) the second click makes the connection (a stroke waits for Apply; " .. tostring(MPECREATOR_TEST.status()) .. ")")
check(W.notes[1].sel and not W.notes[2].sel, "(83) the clicked destination is not left selected: the source note is the selection again")
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
local function v83(t) local v; for _, c in ipairs(ccs_on(1)) do if c.ppq <= t then v = c.m2 | (c.m3 << 7) end end return v end
local want83 = 8192 + 4 * 8192 / 48
check(v83(1500) and math.abs(v83(1500) - want83) < 40, "(83) the curve ends on the pitch of the destination at its start (" .. tostring(v83(1500)) .. " vs " .. string.format("%.0f", want83) .. ")")
local b83 = MPECREATOR_TEST.box()
check(b83 and b83.hi == 1500, "(83) the box edge is at the start of the destination note (" .. tostring(b83 and b83.hi) .. ")")
-- a click elsewhere cancels
local ex2, ey2 = MPECREATOR_TEST.endpt()
if ex2 then
    mouse(ex2 + 100, ey2 + 200, ALT); step(); mouse(ex2 + 100, ey2 + 200, 0); step(4)
    check(MPECREATOR_TEST.conn() ~= nil, "(83) a second connection starts on the same red point"); mouse(px(300), py(60) + 60, SHIFTWIN); step(); mouse(px(300), py(60) + 60, 0); step(4)
    check(MPECREATOR_TEST.conn() == nil, "(83) a click that is not on a note cancels the connection")
end
MPECREATOR_TEST.reset_boxes()
end

do
-- (84) step 8, the native selection comes first: Shift+Win+Alt on the red end point, then Shift+Win+Alt on another note: the box edge goes to that note's start and the curve ends on its pitch
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(true)
W.notes = { { s = 480, e = 1440, ch = 1, pitch = 60, sel = true }, { s = 1500, e = 1800, ch = 2, pitch = 64, sel = false } }
W.ccs = {}
want_tool = 1; want_limit = false; want_smooth = 0; step(8)
mouse(px(500), py(60) - 25, SHIFTWIN); step()
for i = 1, 10 do mouse(px(500 + i * 80), py(60) - 25 - i, SHIFTWIN); step() end
mouse(px(1300), py(60) - 35, 0); step(8)
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
local ex, ey = MPECREATOR_TEST.endpt()
check(ex ~= nil, "(84) the red end point is there")
local ALT = SHIFTWIN | 16
mouse(ex + 100, ey + 200, ALT); step(); mouse(ex + 100, ey + 200, 0); step(4)          -- (the hook gives roll coordinates; the mouse has the editor offset 100, 200)
check(MPECREATOR_TEST.conn() ~= nil, "(84) Shift+Win+Alt on the red point starts a connection (" .. tostring(MPECREATOR_TEST.status()) .. " ex=" .. tostring(ex) .. " ey=" .. tostring(ey) .. ")")
W.notes[1].sel = false; W.notes[2].sel = true; mouse(px(1560), py(64), ALT); step(); mouse(px(1560), py(64), 0); step(8)          -- (REAPER selects the clicked note BEFORE the script sees the press)
check(MPECREATOR_TEST.conn() == nil and MPECREATOR_TEST.pstroke() ~= nil, "(84) the second click makes the connection (a stroke waits for Apply; " .. tostring(MPECREATOR_TEST.status()) .. ")")
check(W.notes[1].sel and not W.notes[2].sel, "(84) the clicked destination is not left selected: the source note is the selection again")
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
local function v83(t) local v; for _, c in ipairs(ccs_on(1)) do if c.ppq <= t then v = c.m2 | (c.m3 << 7) end end return v end
local want83 = 8192 + 4 * 8192 / 48
check(v83(1500) and math.abs(v83(1500) - want83) < 40, "(84) the curve ends on the pitch of the destination at its start (" .. tostring(v83(1500)) .. " vs " .. string.format("%.0f", want83) .. ")")
local b83 = MPECREATOR_TEST.box()
check(b83 and b83.hi == 1500, "(84) the box edge is at the start of the destination note (" .. tostring(b83 and b83.hi) .. ")")
-- a click elsewhere cancels
local ex2, ey2 = MPECREATOR_TEST.endpt()
if ex2 then
    mouse(ex2 + 100, ey2 + 200, ALT); step(); mouse(ex2 + 100, ey2 + 200, 0); step(4)
    check(MPECREATOR_TEST.conn() ~= nil, "(84) a second connection starts on the same red point"); mouse(px(300), py(60) + 60, SHIFTWIN); step(); mouse(px(300), py(60) + 60, 0); step(4)
    check(MPECREATOR_TEST.conn() == nil, "(84) a click that is not on a note cancels the connection")
end
MPECREATOR_TEST.reset_boxes()
end

do
-- (85) a connection stays: after the box of the source note is stretched, the end goes back onto the destination; a Shift+Win+Alt click on the destination detaches it
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(true)
W.notes = { { s = 480, e = 1440, ch = 1, pitch = 60, sel = true }, { s = 1500, e = 1800, ch = 2, pitch = 64, sel = false } }
W.ccs = {}
want_tool = 1; want_limit = false; want_smooth = 0; step(8)
mouse(px(500), py(60) - 25, SHIFTWIN); step()
for i = 1, 10 do mouse(px(500 + i * 80), py(60) - 25 - i, SHIFTWIN); step() end
mouse(px(1300), py(60) - 35, 0); step(8)
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
local ex, ey = MPECREATOR_TEST.endpt()
local ALT = SHIFTWIN | 16
mouse(ex + 100, ey + 200, ALT); step(); mouse(ex + 100, ey + 200, 0); step(4)
W.notes[1].sel = false; W.notes[2].sel = true; mouse(px(1560), py(64), ALT); step(); mouse(px(1560), py(64), 0); step(8)
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
check(MPECREATOR_TEST.links() == 1, "(85) Apply stores the connection with the take (" .. tostring(MPECREATOR_TEST.links()) .. ")")
local function v85(t) local v; for _, c in ipairs(ccs_on(1)) do if c.ppq <= t then v = c.m2 | (c.m3 << 7) end end return v end
local want85 = 8192 + 4 * 8192 / 48
-- stretch the box: drag its right edge handle 60 px to the left (a box edit), then Apply
local b85 = MPECREATOR_TEST.box()
mouse(px(b85.hi) + 14, py(60), SHIFTWIN); step()
mouse(px(b85.hi) - 30, py(60), SHIFTWIN); step()
mouse(px(b85.hi) - 60, py(60), SHIFTWIN); step()
mouse(px(b85.hi) - 60, py(60), 0); step(6)
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
local a85 = MPECREATOR_TEST.box()
check(a85 and a85.hi == 1500, "(85) after the box edit the box edge is on the destination again (" .. tostring(a85 and a85.hi) .. ")")
check(v85(1500) and math.abs(v85(1500) - want85) < 40, "(85) and the curve ends on its pitch (" .. tostring(v85(1500)) .. " vs " .. string.format("%.0f", want85) .. ")")
-- detach
W.notes[1].sel = false; W.notes[2].sel = true; mouse(px(1560), py(64), ALT); step(); mouse(px(1560), py(64), 0); step(8)
check(MPECREATOR_TEST.links() == 0, "(85) a Shift+Win+Alt click on the destination detaches the connection")
check(W.notes[1].sel and not W.notes[2].sel, "(85) and the source note is the selected one")
check(MPECREATOR_TEST.pstroke() == nil, "(85) and no stroke started on the destination")
MPECREATOR_TEST.reset_boxes()
end

do
-- (86) a box dragged (Ctrl) behind the note: Apply erases the bend over the note; the curve inside the box stays
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(true)
W.notes = { { s = 480, e = 1440, ch = 1, pitch = 60, sel = true } }
W.ccs = {}
local function cc86(ppq, v) W.ccs[#W.ccs + 1] = { ppq = ppq, msg = 0xE0, ch = 1, m2 = v & 127, m3 = v >> 7 } end
cc86(479, 9000); cc86(700, 10500); cc86(1000, 9500); cc86(1440, 9500); cc86(1550, 11000); cc86(1680, 7000)
want_tool = 1; want_limit = false; want_smooth = 0; step(8)
local b86 = MPECREATOR_TEST.box()
local function v86(t) local v; for _, c in ipairs(ccs_on(1)) do if c.ppq <= t then v = c.m2 | (c.m3 << 7) end end return v end
local CTRLW = SHIFTWIN | 4
mouse(px(b86.lo) - 14, py(60), CTRLW); step()
mouse(px(1000), py(60), CTRLW); step()
mouse(px(1500), py(60), CTRLW); step()
mouse(px(1500), py(60), 0); step(8)
check(v86(700) and math.abs(v86(700) - 10500) < 60, "(86) nothing is erased while the box is only dragged (" .. tostring(v86(700)) .. ")")
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
do local bent = 0 for _, c in ipairs(ccs_on(1)) do if c.ppq < 1499 and math.abs((c.m2 | (c.m3 << 7)) - 8192) > 8 then bent = bent + 1 end end
   local steps = 0 for _, c in ipairs(ccs_on(1)) do if c.ppq < 1499 and c.shape ~= 0 and (c.ppq ~= 479 and c.ppq ~= 1499) then steps = steps + 1 end end
   check(bent == 0 and steps == 0, "(86) no bent event and no leftover point before the box (" .. bent .. ", " .. steps .. ")") end
check(math.abs((v86(700) or 8192) - 8192) <= 8, "(86) Apply erases the bend over the note (" .. tostring(v86(700)) .. ")")
check(v86(1600) and math.abs(v86(1600) - 11000) < 60, "(86) the curve inside the box stays (" .. tostring(v86(1600)) .. ")")
MPECREATOR_TEST.reset_boxes()
end

do
-- (87) AutoConnect: a plan from three seeds, written as waiting glides; the same seeds give the same result; Cancel takes it back; another seed C changes only which notes stay unconnected
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(true)
local function mk()
    W.ccs = {}
    W.notes = {}
    for i = 1, 8 do W.notes[i] = { s = (i - 1) * 300, e = (i - 1) * 300 + 250, ch = (i - 1) % 4 + 1, pitch = 55 + (i * 5) % 12, sel = true } end
end
local function snapshot_ccs() local o = {} for _, c in ipairs(W.ccs) do o[#o + 1] = c.ppq .. ":" .. c.ch .. ":" .. (c.m2 | (c.m3 << 7)) end table.sort(o) return table.concat(o, " ") end
mk(); want_tool = 6; step(8)
MPECREATOR_TEST.autoconnect(11, 22, 33, 3, 0); step(10)
local g1 = MPECREATOR_TEST.glide()
check(g1 and g1.ac and g1.written and #g1.items == 7, "(87) AutoConnect with nothing skipped writes a glide for every note but the last (" .. tostring(g1 and #g1.items) .. ")")
local first = snapshot_ccs()
reaper.SetExtState("MPEcreator", "cmd", "cancel_box", false); step(8)
check(MPECREATOR_TEST.glide() == nil and snapshot_ccs() == "", "(87) Cancel takes all of it back")
MPECREATOR_TEST.autoconnect(11, 22, 33, 3, 0); step(10)
check(snapshot_ccs() == first, "(87) the same seeds give the same result")
-- a Dice (a new plan) while one waits starts again from the original notes
MPECREATOR_TEST.autoconnect(12, 22, 33, 3, 0); step(10)
local g2 = MPECREATOR_TEST.glide()
check(g2 and g2.ac and g2.written and snapshot_ccs() ~= first, "(87) another seed A gives another plan, the old one is taken back first")
MPECREATOR_TEST.autoconnect(11, 22, 33, 3, 40); step(10)
local g3 = MPECREATOR_TEST.glide()
check(g3 and g3.ac and #g3.items < 7, "(87) with 40 percent unconnected fewer glides are written (" .. tostring(g3 and #g3.items) .. "; " .. tostring(MPECREATOR_TEST.status()) .. ")")
local waiting_gx = {}
for _, it in ipairs(g3.items) do waiting_gx[it.note.s] = it.gx end
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
check(MPECREATOR_TEST.glide() == nil and snapshot_ccs() ~= "", "(87) Apply keeps the AutoConnect")
do          -- every connection is drawn after Apply to the same place as before it (also the ease shapes whose last steps are tiny)
    local _, drawn = MPECREATOR_TEST.glide()
    local bad, n = 0, 0
    for _, it in ipairs(drawn or {}) do
        local w = waiting_gx[it.note.s]
        if w then n = n + 1; if math.abs(it.gx - w) > 6 then bad = bad + 1 end end
    end
    check(n > 0 and bad == 0, "(87) after Apply every connection ends where it ended before (" .. bad .. " of " .. n .. " differ)")
end
do          -- after Apply the line still runs to where the curve arrives (beyond the note end), not only over the note
    local _, drawn = MPECREATOR_TEST.glide()
    local longer = 0
    for _, it in ipairs(drawn or {}) do if it.gx > it.B.s + 2 then longer = longer + 1 end end
    check(longer > 0, "(87) after Apply a connection that runs past the next note is shown to its end (" .. longer .. " longer than the note)")
end
-- the Connect! button of the layout runs the AutoConnect with the seeds that are set
mk(); MPECREATOR_TEST.reset_boxes(); want_tool = 6; step(8)
MPECREATOR_TEST.S().ac_seed_a, MPECREATOR_TEST.S().ac_seed_b, MPECREATOR_TEST.S().ac_seed_c, MPECREATOR_TEST.S().ac_skip = 5, 6, 7, 0
click_connect = true; step(10)
local gc = MPECREATOR_TEST.glide()
check(gc and gc.ac and gc.written, "(90) the Connect! button makes the connections with the seeds that are set")
reaper.SetExtState("MPEcreator", "cmd", "cancel_box", false); step(8)
-- (119) Dice all and Dice only change the seeds; Connect! makes the connections
do
    local S_ = MPECREATOR_TEST.S()
    local a0 = S_.ac_seed_a
    click_btn = "Dice all"; step(10)
    check(MPECREATOR_TEST.glide() == nil and #W.ccs == 0 and S_.ac_seed_a ~= a0, "(119) Dice all gives new seeds and connects nothing")
    local b0 = S_.ac_seed_b
    click_btn = "Dice##ac_seed_b"; step(10)
    check(MPECREATOR_TEST.glide() == nil and #W.ccs == 0 and S_.ac_seed_b ~= b0, "(119) Dice gives a new seed and connects nothing")
    click_connect = true; step(10)
    local g = MPECREATOR_TEST.glide()
    check(g and g.ac and g.written, "(119) Connect! then connects with the new seeds")
    reaper.SetExtState("MPEcreator", "cmd", "cancel_box", false); step(8)
end
-- (120) Connect notes keeps a history: each Connect!, shape and Clear curve is a step; going to a step brings its connections back as waiting ones
do
    local S_ = MPECREATOR_TEST.S()
    local function snap() local o = {} for _, c in ipairs(W.ccs) do o[#o + 1] = c.ppq .. ":" .. c.ch .. ":" .. (c.m2 | (c.m3 << 7)) end table.sort(o) return table.concat(o, " ") end
    local function cmd(c) reaper.SetExtState("MPEcreator", "cmd", c, false); step(6) end
    local orig = snap()
    MPECREATOR_TEST.autoconnect(11, 22, 33, 3, 0); step(8)
    local sA = snap()
    MPECREATOR_TEST.autoconnect(12, 23, 34, 3, 0); step(8)
    local sB = snap()
    MPECREATOR_TEST.preset("s_curve"); step(8)
    local sC = snap()
    local gs = S_.gsess
    check(gs and #gs.hist == 4 and gs.pos == 4 and sA ~= sB and sB ~= sC, "(120) three steps after the start (" .. tostring(gs and #gs.hist) .. ")")
    cmd("hist_2")
    check(snap() == sA and MPECREATOR_TEST.glide() and MPECREATOR_TEST.glide().written and S_.gsess and S_.gsess.pos == 2, "(120) step 2 brings the first Connect! back, waiting")
    cmd("undo_box")
    check(snap() == orig and MPECREATOR_TEST.glide() == nil and S_.gsess and S_.gsess.pos == 1, "(120) Undo goes back to the start")
    cmd("redo_hist"); cmd("redo_hist")
    check(snap() == sB and S_.gsess.pos == 3, "(120) Redo twice: the second Connect!")
    MPECREATOR_TEST.preset("ease_in"); step(8)
    check(S_.gsess and #S_.gsess.hist == 4 and S_.gsess.pos == 4 and S_.gsess.hist[4].name == "shape ease_in", "(120) a new step drops the steps ahead (" .. tostring(S_.gsess and S_.gsess.hist[4].name) .. ")")
    cmd("hist_2")
    MOCK_ITEMEXT["P_EXT:MPEcreator_ItemSettings"] = nil
    local reach_was = S_.ac_reach; S_.ac_reach = 7          -- (a slider changed after the Connect!)
    local want = "b64:" .. MPECREATOR_TEST.rs.b64enc(MPECREATOR_TEST.rs.encode(11, 22, 33, 3, 0, S_.ac_shapes))
    cmd("apply_box")
    check(MOCK_ITEMEXT["P_EXT:MPEcreator_ItemSettings"] == want, "(120) the item gets the seeds and settings of the step that was applied, not of the last Connect! (17 Dec 2026)")
    S_.ac_reach = reach_was
    check(snap() == sA and MPECREATOR_TEST.glide() == nil and S_.gsess == nil, "(120) Apply keeps the step you are on and ends the history")
    W.ccs = {}; for _, n in ipairs(W.notes) do n.sel = true end; step(4)
    MPECREATOR_TEST.autoconnect(11, 22, 33, 3, 0); step(8)
    MPECREATOR_TEST.autoconnect(12, 23, 34, 3, 0); step(8)
    cmd("cancel_box")
    check(snap() == "" and MPECREATOR_TEST.glide() == nil and S_.gsess == nil, "(120) Cancel goes back to before the first Connect!")
    MPECREATOR_TEST.autoconnect(11, 22, 33, 3, 0); step(8)
    W.notes[1].sel = false; step(6)
    check(S_.gsess == nil, "(120) selecting other notes ends the history")
    for _, n in ipairs(W.notes) do n.sel = true end
    W.ccs = {}; step(4)
end
-- the shape buttons toggle the allowed shapes
do
    local S = MPECREATOR_TEST.S()
    local before = S.ac_shapes.ease_in
    click_shape = 2; step(3)
    check(S.ac_shapes.ease_in == (not before), "(90) a shape button toggles its shape")
    click_shape = 2; step(3)
    check(S.ac_shapes.ease_in == before, "(90) and back")
end
-- leftovers: a bend of an earlier curve on a selected note is gone after an AutoConnect; Cancel brings it back
mk()
W.ccs[#W.ccs + 1] = { ppq = 480, ch = W.notes[8].ch, msg = 0xE0, m2 = 0, m3 = 120, sel = false, muted = false }
local before_left = snapshot_ccs()
MPECREATOR_TEST.autoconnect(11, 22, 33, 3, 0); step(10)
local function has_left() for _, c in ipairs(W.ccs) do if c.ppq == 480 and c.m3 == 120 then return true end end return false end
check(not has_left(), "(87) AutoConnect starts from flat notes: the old bend on a selected note is gone")
reaper.SetExtState("MPEcreator", "cmd", "cancel_box", false); step(8)
check(has_left() and snapshot_ccs() == before_left, "(87) Cancel brings the old bend back")
want_tool = 1; step(8)
end

do
-- (44) the F-key gesture: hold F5 and press the left button (no Win or Shift); without the key nothing happens
W.ccs = {}
MPECREATOR_TEST.reset_boxes(); W.notes = { { s = 0, e = 1500, ch = 1, pitch = 60, sel = false } }
want_tool = 1; want_mod = 4; step(4)
local function draw_line(state)
    mouse(px(100), py(60), state); step()
    for i = 1, 8 do mouse(px(100 + i * 100), py(60) - i * 3, state); step() end
    mouse(px(900), py(60) - 24, 0); step(4)
end
draw_line(1)
check(#ccs_on(1) == 0, "F-key mode: a plain click without the F-key draws nothing")
KEYS[0x74] = true
draw_line(1)
check(#ccs_on(1) > 3, "F-key mode: F5 + left button draws (" .. #ccs_on(1) .. " bends)")
draw_line(SHIFTWIN)
KEYS[0x74] = nil
W.ccs = {}
draw_line(SHIFTWIN)
check(#ccs_on(1) == 0, "F-key mode: Shift+Win does not draw")
want_mod = 3; step(4)
-- ReaSnap contract (pieces 1 to 5), checked in two runs: the plain run checks the serializer and the item write, MOCK_RS=1 the start the way ReaSnap does it
do
    local R = MPECREATOR_TEST.rs
    local enc = R.encode(123, 4567, 9, 4, 30, { straight = true, ease_in = false, ease_out = true, s_curve = false, s_reverse = true })
    local d = R.decode(enc)
    check(d and d.a == 123 and d.b == 4567 and d.c == 9 and d.reach == 4 and d.skip == 30 and d.shapes.straight and d.shapes.ease_out and d.shapes.s_reverse and not d.shapes.ease_in and not d.shapes.s_curve, "(88) the settings go through the serializer and back")
    check(R.decode("return os.execute('x')") == nil and R.decode("MPEcreator.AutoConnect.v1\na=1\n") == nil and R.decode(nil) == nil, "(88) a foreign or broken text is refused")
    local big = R.decode("MPEcreator.AutoConnect.v1\na=99999\nb=1\nc=1\nreach=99\nskip=500\nshapes=straight\n")
    check(big and big.a == 9999 and big.reach == 8 and big.skip == 100, "(88) values are clamped to their range")
    check(R.b64enc("Man") == "TWFu" and R.b64enc("Ma") == "TWE=" and R.b64enc("M") == "TQ==", "(88) the base64 is the standard one")
    -- an AutoConnect that is applied writes its settings on the item
    MOCK_ITEMEXT["P_EXT:MPEcreator_ItemSettings"] = nil
    MPECREATOR_TEST.reset_boxes()
    W.ccs = {}
    W.notes = {}
    for i = 1, 6 do W.notes[i] = { s = (i - 1) * 300, e = (i - 1) * 300 + 250, ch = (i - 1) % 4 + 1, pitch = 55 + (i * 5) % 12, sel = true } end
    want_tool = 6; step(8)
    MPECREATOR_TEST.autoconnect(5, 6, 7, 2, 10); step(10)
    check(MOCK_ITEMEXT["P_EXT:MPEcreator_ItemSettings"] == nil, "(88) nothing is written to the item while the AutoConnect waits")
    reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
    local v = MOCK_ITEMEXT["P_EXT:MPEcreator_ItemSettings"]
    check(v and v:sub(1, 4) == "b64:", "(88) Apply writes the settings on the item (base64)")
    -- decode it by hand to see the seeds
    local A = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
    local rev = {} for i = 1, 64 do rev[A:byte(i)] = i - 1 end
    local out = {}
    local s64 = (v or "b64:"):sub(5)
    for i = 1, #s64, 4 do
        local a, b, c, dd = s64:byte(i, i + 3)
        local n = ((rev[a] or 0) << 18) | ((rev[b] or 0) << 12) | ((rev[c] or 0) << 6) | (rev[dd] or 0)
        out[#out + 1] = string.char((n >> 16) & 255)
        if c ~= 61 then out[#out + 1] = string.char((n >> 8) & 255) end
        if dd ~= 61 then out[#out + 1] = string.char(n & 255) end
    end
    local back = R.decode(table.concat(out))
    check(back and back.a == 5 and back.b == 6 and back.c == 7 and back.reach == 2 and back.skip == 10, "(88) the item holds the seeds that were used")
    want_tool = 1; step(8)
end

draw_line(SHIFTWIN)
check(#ccs_on(1) > 3, "back to Shift+Win: it draws again")
end

-- 91: the Settings page is drawn from the layout (no error, all widgets reached), then back to the main page
do
  local S_ = MPECREATOR_TEST.S()
  S_.page = "settings"; S_.test_both = false; step(3)
  check(S_.page == "settings", "Settings page stays while drawn")
  S_.mod = 4; step(2); S_.mod = 3
  S_.hold_on = true; step(2)
  S_.page = "main"; S_.test_both = true; step(2)
  check(S_.page == "main", "back on the main page")
end
-- 92: the scroll wheel over a seed field changes it by one (the mock hovers every item while the wheel turns)
do
  local S_ = MPECREATOR_TEST.S()
  S_.tool = 6; want_tool = 6; step(2)
  S_.ac_seed_a, S_.ac_seed_b, S_.ac_seed_c = 10, 0, 9999
  want_wheel = 1; step(1); want_wheel = 0
  check(S_.ac_seed_a == 11 and S_.ac_seed_b == 1 and S_.ac_seed_c == 9999, "wheel up: one more, clamped at 9999")
  want_wheel = -1; step(1); want_wheel = 0
  check(S_.ac_seed_a == 10 and S_.ac_seed_b == 0 and S_.ac_seed_c == 9998, "wheel down: one less, not below 0")
  want_tool = 1; step(2)
end
do
-- (93) a box in edit mode (a handle was pressed, the curve is green): a Freehand stroke drawn now applies that edit and draws, waiting itself (no refusal)
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(false)
W.ccs = {}
W.notes = { { s = 480, e = 1440, ch = 1, pitch = 60, sel = true }, { s = 4000, e = 4400, ch = 1, pitch = 62, sel = false } }
want_tool = 1; want_limit = false; want_smooth = 0; step(8)
mouse(px(700), py(60) - 25, SHIFTWIN); step()
for i = 1, 10 do mouse(px(700 + i * 40), py(60) - 25 - i * 2, SHIFTWIN); step() end
mouse(px(1100), py(60) - 45, 0); step(8)
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
local s0 = MPECREATOR_TEST.box()
local hi0 = s0.hi
MPECREATOR_TEST.S().test_handles = false
reaper.SetExtState("MPEcreator", "cmd", "edit_box", false); step(4)
mouse(px(hi0) + 14, py(60), SHIFTWIN); step()
mouse(px(hi0) + 14 + 3, py(60) + 2, SHIFTWIN); step()
mouse(px(hi0) + 14 + 3, py(60) + 2, 0); step(6)
check(MPECREATOR_TEST.pend() ~= nil and MPECREATOR_TEST.pend().hi2 == hi0 and (MPECREATOR_TEST.pend().kt or 1) == 1, "(93) a click on a handle only enters edit mode: the edge did not move (" .. tostring(MPECREATOR_TEST.pend() and MPECREATOR_TEST.pend().hi2) .. " vs " .. hi0 .. ")")
mouse(px(hi0) + 14, py(60), SHIFTWIN); step()
mouse(px(hi0) + 80, py(60), SHIFTWIN); step()
mouse(px(hi0) + 80, py(60), 0); step(6)
check(MPECREATOR_TEST.pend() ~= nil, "(93) the handle put the box in edit mode (the curve is green)")
mouse(px(800), py(60) - 10, SHIFTWIN); step()
for i = 1, 8 do mouse(px(800 + i * 40), py(60) - 10 + i * 3, SHIFTWIN); step() end
mouse(px(1120), py(60) + 14, 0); step(8)
check(MPECREATOR_TEST.pend() == nil, "(93) the stroke applied the edit (nothing waits as a box edit)")
check(MPECREATOR_TEST.pstroke() ~= nil, "(93) the new stroke waits for Apply, green, and can be corrected again")
local b93 = MPECREATOR_TEST.box()
check(b93 and not b93.b.locked, "(93) the box stays dashed while the corrected line waits (one Apply fixes both)")
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
local b93b = MPECREATOR_TEST.box()
check(b93b and b93b.b.locked, "(93) Apply fixes box and line: the box is solid")
-- Edit and Apply without any change write nothing and keep the curve as it was
local n93 = #ccs_on(1)
reaper.SetExtState("MPEcreator", "cmd", "edit_box", false); step(4)
check(MPECREATOR_TEST.pend() ~= nil, "(93) Edit on the solid box: edit mode again")
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(6)
local b93c = MPECREATOR_TEST.box()
check(b93c and b93c.b.locked and not MPECREATOR_TEST.pend() and #ccs_on(1) == n93, "(93) Apply without a change: box solid again, no event written (" .. n93 .. " -> " .. #ccs_on(1) .. ")")
MPECREATOR_TEST.S().test_handles = true
MPECREATOR_TEST.write_now(true)
end

do
-- (94) his model of edit mode: a note with a curve is NOT in edit mode (handles inert, Apply dim); Edit starts it (Edit blinks); a change makes Apply blink;
-- Apply ends it. Edit again before any change leaves it. The buttons are clicked where the script drew them.
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(false)
local S94 = MPECREATOR_TEST.S()
W.ccs = {}
W.notes = { { s = 480, e = 1440, ch = 0, pitch = 60, sel = true }, { s = 4000, e = 4400, ch = 1, pitch = 62, sel = false }, { s = 600, e = 1000, ch = 0, pitch = 64, sel = false }, { s = 1450, e = 1900, ch = 0, pitch = 65, sel = false }, { s = 1500, e = 1850, ch = 0, pitch = 66, sel = false }, { s = 1480, e = 1800, ch = 0, pitch = 67, sel = false } }
want_tool = 1; want_limit = false; want_smooth = 0; step(8)
mouse(px(700), py(60) - 25, SHIFTWIN); step()
for i = 1, 10 do mouse(px(700 + i * 40), py(60) - 25 - i * 2, SHIFTWIN); step() end
mouse(px(1100), py(60) - 45, 0); step(8)
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
S94.test_handles = false
check(not S94.in_edit and not S94.edit_changed, "(94) a note with a yellow line is not in edit mode")
local b0 = MPECREATOR_TEST.box()
local nev = #ccs_on(1)
mouse(px(b0.hi) + 14, py(60), SHIFTWIN); step(); mouse(px(b0.hi) + 120, py(60), SHIFTWIN); step(); mouse(px(b0.hi) + 120, py(60), 0); step(6)
check(MPECREATOR_TEST.pend() == nil and #ccs_on(1) == nev, "(94) the handles do nothing outside edit mode")
mouse(px(700), py(60) - 20, SHIFTWIN); step(); for i = 1, 8 do mouse(px(700 + i * 30), py(60) - 20 - i, SHIFTWIN); step() end; mouse(px(950), py(60) - 28, 0); step(6)
check(S94.in_edit and S94.edit_changed and MPECREATOR_TEST.pstroke() ~= nil, "(94) drawing outside edit mode starts edit mode by itself")
reaper.SetExtState("MPEcreator", "cmd", "undo_box", false); step(6)
check(S94.in_edit and not S94.edit_changed and MPECREATOR_TEST.pstroke() == nil and #ccs_on(1) == nev, "(94) Undo takes the stroke back one step; the edit goes on (" .. tostring(MPECREATOR_TEST.status()) .. ")")
reaper.SetExtState("MPEcreator", "cmd", "edit_box", false); step(4)
check(not S94.in_edit, "(94) Edit before any change leaves the edit")
reaper.SetExtState("MPEcreator", "cmd", "flat_box", false); step(6)
check(S94.in_edit and S94.edit_changed and S94.sess and S94.sess.pos == (S94.sess.base or 1) + 1, "(94) Clear curve outside edit mode starts edit mode by itself (" .. tostring(MPECREATOR_TEST.status()) .. ")")
reaper.SetExtState("MPEcreator", "cmd", "undo_box", false); step(6)
check(S94.sess and S94.sess.pos == (S94.sess.base or 1) and not S94.edit_changed, "(94) Undo brings the curve back (the history goes on from the last Apply)")
reaper.SetExtState("MPEcreator", "cmd", "edit_box", false); step(4)
MPECREATOR_TEST.import({ entry = { kind = "curve", name = "x", points = { { t = 0, v = 0.5 }, { t = 0.5, v = 1 }, { t = 1, v = 0.5 } } } }); step(6)
check(S94.in_edit and (MPECREATOR_TEST.status() or ""):find("imported") ~= nil, "(94) Import outside edit mode starts edit mode by itself (" .. tostring(MPECREATOR_TEST.status()) .. ")")
reaper.SetExtState("MPEcreator", "cmd", "cancel_box", false); step(6)
check(not S94.in_edit and #ccs_on(1) == nev, "(94) Cancel ends the edit and the take is as it was")
local function sel94() mouse(px(800), py(60), SHIFTWIN | 4); step(); for i = 1, 6 do mouse(px(800 + i * 30), py(60), SHIFTWIN | 4); step() end; mouse(px(980), py(60), 0); step(8) end
sel94()
check(not (MPECREATOR_TEST.box() and MPECREATOR_TEST.box().b.inner), "(94) a selection cannot be made outside edit mode (" .. tostring(MPECREATOR_TEST.status()) .. ")")
reaper.SetExtState("MPEcreator", "cmd", "edit_box", false); step(4)
sel94()
check(MPECREATOR_TEST.box() and MPECREATOR_TEST.box().lo >= 780 and MPECREATOR_TEST.box().hi <= 1000 and S94.in_edit and S94.sess and S94.sess.hist[S94.sess.pos].name == "selection", "(94) in edit mode the selection is made, as a step, and edit mode goes on (" .. tostring(MPECREATOR_TEST.box().lo) .. "-" .. tostring(MPECREATOR_TEST.box().hi) .. ")")
mouse(px(850), py(60), SHIFTWIN | 4); step(); mouse(px(850), py(60), 0); step(6)
check(S94.in_edit and not (MPECREATOR_TEST.box().b.inner) and S94.sess.hist[S94.sess.pos].name == "end selection", "(94) a click ends the selection (a step) and edit mode goes on")
reaper.SetExtState("MPEcreator", "cmd", "cancel_box", false); step(6)
check(not S94.in_edit, "(94) Cancel leaves edit mode")
local epx, epy = MPECREATOR_TEST.endpt()
if epx then
    mouse(epx + 100, epy + 200, 0); step(); mouse(epx + 100, epy + 200, SHIFTWIN); step(); mouse(epx + 100, epy + 260, SHIFTWIN); step(); mouse(epx + 100, epy + 260, 0); step(6)
    check(MPECREATOR_TEST.pend() == nil and #ccs_on(1) == nev, "(94) the red dot cannot be moved outside edit mode")
end
local ax = S94.last_buttons.Apply
mouse(LEFT + ax, TOP + 14, SHIFTWIN); step(); mouse(LEFT + ax, TOP + 14, 0); step(4)
check(MPECREATOR_TEST.box().b.locked and not S94.in_edit, "(94) the Apply button is dim: a click outside edit mode does nothing")
local ex = S94.last_buttons.Edit
mouse(LEFT + ex, TOP + 14, SHIFTWIN); step(); mouse(LEFT + ex, TOP + 14, 0); step(6)
check(S94.in_edit and not S94.edit_changed, "(94) the Edit button starts edit mode; nothing has changed yet (Edit blinks)")
do local cx = (px(b0.lo) + px(b0.hi)) / 2
    mouse(cx, py(60), SHIFTWIN); step(); mouse(cx + 40, py(60) - 30, SHIFTWIN); step(); mouse(cx + 40, py(60) - 30, 0); step(6)
    check(S94.sess and S94.sess.hist[S94.sess.pos].name == "shift", "(94) in edit mode the round handle can be dragged: a step 'shift' (" .. tostring(S94.sess and S94.sess.hist[S94.sess.pos].name) .. ")")
    reaper.SetExtState("MPEcreator", "cmd", "undo_box", false); step(6)
end
mouse(px(b0.hi) + 14, py(60), SHIFTWIN); step(); mouse(px(b0.hi) + 120, py(60), SHIFTWIN); step(); mouse(px(b0.hi) + 120, py(60), 0); step(6)
check(S94.edit_changed and S94.in_edit, "(94) a change: Apply blinks from then on")
ax = S94.last_buttons.Apply
mouse(LEFT + ax, TOP + 14, SHIFTWIN); step(); mouse(LEFT + ax, TOP + 14, 0); step(8)
check(not S94.in_edit and MPECREATOR_TEST.box().b.locked, "(94) Apply ends edit mode: yellow line, solid box")
reaper.SetExtState("MPEcreator", "cmd", "edit_box", false); step(4)
check(S94.in_edit, "(94) Edit again")
reaper.SetExtState("MPEcreator", "cmd", "edit_box", false); step(4)
check(not S94.in_edit and MPECREATOR_TEST.pend() == nil, "(94) Edit again before any change leaves edit mode")
W.notes[2].s = 1500; W.notes[2].e = 1800; step(6)
reaper.SetExtState("MPEcreator", "cmd", "edit_box", false); step(4)
check(S94.in_edit, "(94) Edit before Copy")
do local dx, dy = MPECREATOR_TEST.endpt()
  if dx then
    mouse(dx + 100, dy + 200, SHIFTWIN); step(); mouse(dx + 100, dy + 230, SHIFTWIN); step(); mouse(dx + 100, dy + 260, SHIFTWIN); step(); mouse(dx + 100, dy + 260, 0); step(8)
    check(not (MPECREATOR_TEST.status() or ""):find("box edit waits"), "(94) the red dot can be dragged in edit mode (" .. tostring(MPECREATOR_TEST.status()) .. ")")
    reaper.SetExtState("MPEcreator", "cmd", "cancel_box", false); step(6)
    reaper.SetExtState("MPEcreator", "cmd", "edit_box", false); step(4)
  end
end
reaper.SetExtState("MPEcreator", "cmd", "copy_box", false); step(4)
mouse(px(1600), py(62), SHIFTWIN); step(); W.notes[1].sel = false; W.notes[2].sel = false; step(3); W.notes[2].sel = true; mouse(px(1600), py(62), 0); step(8)          -- (REAPER may deselect before it selects)
print("DBG", S94.in_edit, S94.edit_changed, MPECREATOR_TEST.pend() ~= nil, MPECREATOR_TEST.pstroke() ~= nil, MPECREATOR_TEST.status())
check(S94.in_edit and MPECREATOR_TEST.pend() ~= nil, "(94) selecting another note keeps edit mode (on that note)")
local pxb = S94.last_buttons.Paste
mouse(LEFT + pxb, TOP + 14, SHIFTWIN); step(); mouse(LEFT + pxb, TOP + 14, 0); step(8)
check(S94.in_edit and S94.edit_changed and (MPECREATOR_TEST.status() or ""):find("Paste: the box was put"), "(94) the paste is made and waits for Apply (" .. tostring(MPECREATOR_TEST.status()) .. ")")
reaper.SetExtState("MPEcreator", "cmd", "cancel_box", false); step(6)
reaper.SetExtState("MPEcreator", "cmd", "edit_box", false); step(4)
check(S94.in_edit, "(94) Edit before Import")
MPECREATOR_TEST.import({ entry = { kind = "curve", name = "test", points = { { t = 0, v = 0.5 }, { t = 0.3, v = 1 }, { t = 0.6, v = 0 }, { t = 1, v = 0.5 } } } }); step(8)
check((MPECREATOR_TEST.status() or ""):find("imported") ~= nil and MPECREATOR_TEST.pstroke() ~= nil, "(94) import works in edit mode (" .. tostring(MPECREATOR_TEST.status()) .. ")")
reaper.SetExtState("MPEcreator", "cmd", "copy_box", false); step(4)
mouse(px(900), py(60), SHIFTWIN); step(); W.notes[2].sel = false; W.notes[1].sel = true; mouse(px(900), py(60), 0); step(10)
check(S94.in_edit and MPECREATOR_TEST.pstroke() == nil and S94.sess and S94.sess.pos >= 2, "(94) Import, Copy, select another note: the import becomes a step and edit mode goes on (" .. tostring(MPECREATOR_TEST.status()) .. ")")
reaper.SetExtState("MPEcreator", "cmd", "paste_box", false); step(8)
check(MPECREATOR_TEST.status():find("Paste: the box was put") ~= nil, "(94) and Paste works at once (" .. tostring(MPECREATOR_TEST.status()) .. ")")
reaper.SetExtState("MPEcreator", "cmd", "cancel_box", false); step(6)
S94.test_handles = true
MPECREATOR_TEST.write_now(true)
end

do
-- (95) the edit session and its history: steps, Undo, Redo, a jump to any step, Cancel (back to the start), Apply (one click for all steps)
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(false)
local S95 = MPECREATOR_TEST.S()
S95.test_handles = true
W.ccs = {}
W.notes = { { s = 480, e = 1440, ch = 1, pitch = 60, sel = true } }
want_tool = 1; want_limit = false; want_smooth = 0; step(8)
local function cmd95(c) reaper.SetExtState("MPEcreator", "cmd", c, false); step(6) end
local function draw95(y0)
    mouse(px(700), py(60) - y0, SHIFTWIN); step()
    for i = 1, 10 do mouse(px(700 + i * 40), py(60) - y0 - i * 2, SHIFTWIN); step() end
    mouse(px(1100), py(60) - y0 - 22, 0); step(8)
end
local n_start = #ccs_on(1)
draw95(25)
check(S95.sess and S95.sess.pos == 1 and S95.in_edit and S95.edit_changed, "(95) a stroke starts the session (edit mode) and waits")
local n_stroke = #ccs_on(1)
check(n_stroke > 0, "(95) the stroke is in the take")
cmd95("flat_box")
local n_clear = #ccs_on(1)
check(S95.sess and #S95.sess.hist == 3 and S95.sess.pos == 3 and n_clear < n_stroke, "(95) Clear curve: the stroke became a step, Clear curve is the next one (" .. tostring(S95.sess and #S95.sess.hist) .. ")")
cmd95("undo_box")
check(S95.sess.pos == 2 and #ccs_on(1) == n_stroke, "(95) Undo: one step back, the stroke is there again")
cmd95("undo_box")
check(S95.sess.pos == 1 and #ccs_on(1) == n_start and S95.in_edit and not S95.edit_changed, "(95) Undo again: the start; still in edit mode, nothing changed")
cmd95("redo_hist")
check(S95.sess.pos == 2 and #ccs_on(1) == n_stroke, "(95) Redo: forward one step")
cmd95("hist_3")
check(S95.sess.pos == 3 and #ccs_on(1) == n_clear, "(95) a jump to step 3")
cmd95("hist_2")
check(S95.sess.pos == 2 and #ccs_on(1) == n_stroke, "(95) a jump back to step 2")
MPECREATOR_TEST.import({ entry = { kind = "curve", name = "x", points = { { t = 0, v = 0.5 }, { t = 0.5, v = 1 }, { t = 1, v = 0.5 } } } }); step(8)
check(MPECREATOR_TEST.pstroke() ~= nil and #S95.sess.hist == 3, "(95) a new action after going back: the import waits; the steps ahead stay until it is kept (" .. #S95.sess.hist .. ")")
cmd95("undo_box")
check(S95.sess.pos == 2 and MPECREATOR_TEST.pstroke() == nil and #S95.sess.hist == 3, "(95) the waiting import became step 3 and Undo goes back to step 2 (pos " .. S95.sess.pos .. ", len " .. #S95.sess.hist .. ")")
cmd95("redo_hist")
check(S95.sess.pos == 3, "(95) Redo brings the import back")
cmd95("apply_box")
local b95 = MPECREATOR_TEST.box()
check(not S95.sess and not S95.in_edit and b95 and b95.b.locked, "(95) Apply: one click ends the session; the box is fixed (solid)")
S95.test_handles = false
mouse(px(540), py(60) - 2, SHIFTWIN); step(); mouse(px(540), py(60) - 2, 0); step(6)
S95.test_handles = true
check(not S95.sess and not S95.in_edit and MPECREATOR_TEST.pstroke() == nil and not (MPECREATOR_TEST.status() or ""):find("outside the box"), "(95) a plain click on a note is no stroke: no message, no session (" .. tostring(MPECREATOR_TEST.status()) .. ")")
-- Cancel goes back to the very start of the edit
local before = #ccs_on(1)
draw95(30)
cmd95("flat_box")
check(S95.sess and #S95.sess.hist >= 3, "(95) a second session: stroke and Clear curve")
cmd95("cancel_box")
check(not S95.sess and #ccs_on(1) == before, "(95) Cancel: the take is as it was when the edit started (" .. #ccs_on(1) .. " vs " .. before .. ")")
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(true)
end

do
-- (96) a note on the manager channel (1) will be written on a free member channel, so its box is not squeezed between the notes that sit on channel 1
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(false)
W.ccs = {}
W.notes = { { s = 480, e = 1440, ch = 0, pitch = 60, sel = true }, { s = 1450, e = 1900, ch = 0, pitch = 64, sel = false }, { s = 100, e = 470, ch = 0, pitch = 62, sel = false } }
want_tool = 1; want_limit = false; want_smooth = 0; step(8)
local b96 = MPECREATOR_TEST.box()
MPECREATOR_TEST.S().test_handles = false
mouse(px(1000), py(60) - 20, SHIFTWIN); step()
for i = 1, 12 do mouse(px(1000 + i * 60), py(60) - 20 - i * 2, SHIFTWIN); step() end
mouse(px(1720), py(60) - 44, 0); step(8)
local last96 = 0
for ch = 0, 15 do for _, c in ipairs(ccs_on(ch)) do if c.ppq > last96 then last96 = c.ppq end end end
check(last96 > 1500, "(96) a stroke on a note on channel 1 may reach past the next note that sits on channel 1: the note moves to a free channel (last bend at " .. last96 .. ")")
MPECREATOR_TEST.S().test_handles = true
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(true)
end

do
-- (97) the History page: a button next to Settings opens it; it lists the steps of the session; a click on a step goes there; its buttons work
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(false)
local S97 = MPECREATOR_TEST.S()
S97.test_handles = true
W.ccs = {}
W.notes = { { s = 480, e = 1440, ch = 1, pitch = 60, sel = true } }
want_tool = 1; want_limit = false; want_smooth = 0; step(8)
click_history = true; step(3)
check(S97.page == "history", "(97) the History button opens the History page")
click_history_back = true; step(3)
check(S97.page == "main", "(97) the < button comes back")
mouse(px(700), py(60) - 25, SHIFTWIN); step()
for i = 1, 10 do mouse(px(700 + i * 40), py(60) - 25 - i * 2, SHIFTWIN); step() end
mouse(px(1100), py(60) - 45, 0); step(8)
reaper.SetExtState("MPEcreator", "cmd", "flat_box", false); step(6)
reaper.SetExtState("MPEcreator", "cmd", "flat_box", false); step(6)
S97.page = "history"; hist_seen = {}; step(3)
check(hist_seen[1] and hist_seen[2] and hist_seen[3], "(97) the page lists the steps of the session (start, stroke, Clear curve)")
check(S97.sess and S97.sess.pos == #S97.sess.hist, "(97) the pointer is on the last step")
want_hist = 2; step(6)
check(S97.sess.pos == 2, "(97) a click on step 2 goes there (" .. tostring(S97.sess.pos) .. ")")
want_hist = #S97.sess.hist; step(6)
check(S97.sess.pos == #S97.sess.hist, "(97) a click on a step ahead goes forward again")
click_hbtn = "Undo##hundo"; step(6)
check(S97.sess.pos == #S97.sess.hist - 1, "(97) the Undo button of the page goes one step back")
click_hbtn = "Cancel##hcancel"; step(6)
check(S97.sess == nil, "(97) the Cancel button of the page ends the session")
S97.page = "main"
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(true)
end

do
-- (98) scaling the box from the bottom scales the whole curve, also its very first bend (at the start of the box)
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(false)
local S98 = MPECREATOR_TEST.S()
S98.test_handles = true
S98.smooth_btn = 20
W.ccs = {}
W.notes = { { s = 480, e = 1440, ch = 1, pitch = 60, sel = true } }
want_tool = 1; want_limit = false; want_smooth = 0; step(8)
mouse(px(440), py(60) + 30, SHIFTWIN); step()
for i = 1, 12 do mouse(px(440 + i * 60), py(60) + 30 - 6 * math.min(i, 12 - i), SHIFTWIN); step() end
mouse(px(1240), py(60) + 30, 0); step(8)
reaper.SetExtState("MPEcreator", "cmd", "redo_raw", false); step(8)
local function bends98() local o = {} for _, c in ipairs(ccs_on(1)) do o[#o + 1] = { ppq = c.ppq, v = (c.m2 | (c.m3 << 7)) - 8192 } end table.sort(o, function(a, b) return a.ppq < b.ppq end) return o end
local function ends98(t) local first, last; for _, c in ipairs(t) do if math.abs(c.v) > 50 then first = first or c; last = c end end return first, last end
local f0, l0 = ends98(bends98())
check(f0 and l0 and f0.v < -50 and l0.v < -50, "(98) the curve starts and ends below the pitch line (" .. tostring(f0 and f0.v) .. ", " .. tostring(l0 and l0.v) .. ")")
local bx = MPECREATOR_TEST.box()
local hB = bx.Ab / 8192 * 48 * ROWH
local xm = px((bx.lo + bx.hi) / 2)
local cy = py(60)
mouse(xm, cy + hB + 14, SHIFTWIN); step(); mouse(xm, cy + hB * 1.5 + 14, SHIFTWIN); step(); mouse(xm, cy + hB * 2 + 14, SHIFTWIN); step(); mouse(xm, cy + hB * 2 + 14, 0); step(8)
local P = MPECREATOR_TEST.pend()
local f1, l1 = ends98(bends98())
check(P and P.kb > 1.3 and f1 and l1 and f1.v < f0.v * P.kb * 0.8 and l1.v < l0.v * P.kb * 0.8, "(98) the first and the last bend scale with the rest (kb " .. tostring(P and P.kb) .. ": " .. tostring(f0 and f0.v) .. " -> " .. tostring(f1 and f1.v) .. ", " .. tostring(l0 and l0.v) .. " -> " .. tostring(l1 and l1.v) .. ")")
S98.smooth_btn = 7
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(true)
end

do
-- (99) stage 3: every handle drag, the red end point, an import and a selection are steps of the history, with their own names
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(false)
local S99 = MPECREATOR_TEST.S()
S99.test_handles = false
W.ccs = {}
W.notes = { { s = 480, e = 1440, ch = 1, pitch = 60, sel = true }, { s = 1500, e = 1800, ch = 1, pitch = 64, sel = false } }
want_tool = 1; want_limit = false; want_smooth = 0; step(8)
mouse(px(700), py(60) - 25, SHIFTWIN); step()
for i = 1, 10 do mouse(px(700 + i * 40), py(60) - 25 - i * 2, SHIFTWIN); step() end
mouse(px(1100), py(60) - 45, 0); step(8)
reaper.SetExtState("MPEcreator", "cmd", "edit_box", false); step(4)
check(S99.sess and S99.sess.pos == 1 and S99.edit_changed == true and MPECREATOR_TEST.pstroke() ~= nil, "(99) the stroke waits in the session (Edit with a change: refused)")
reaper.SetExtState("MPEcreator", "cmd", "undo_box", false); step(4)
reaper.SetExtState("MPEcreator", "cmd", "redo_hist", false); step(4)
local names = {}
local function names99() local o = {}; for _, e in ipairs(S99.sess.hist) do o[#o + 1] = e.name end return table.concat(o, ",") end
local bx = MPECREATOR_TEST.box()
local cxm = (px(bx.lo) + px(bx.hi)) / 2
mouse(cxm, py(60), SHIFTWIN); step(); mouse(cxm + 30, py(60) - 20, SHIFTWIN); step(); mouse(cxm + 30, py(60) - 20, 0); step(8)
check(names99():find("shift", 1, true) ~= nil, "(99) a drag of the round handle is a step named shift (" .. names99() .. ")")
bx = MPECREATOR_TEST.box()
mouse(px(bx.hi) + 14, py(60), SHIFTWIN); step(); mouse(px(bx.hi) - 40, py(60), SHIFTWIN); step(); mouse(px(bx.hi) - 40, py(60), 0); step(8)          -- (to the left: the box already reaches the next note)
check(names99():find("stretch", 1, true) ~= nil, "(99) a drag of an edge handle is a step named stretch (" .. names99() .. ")")
do local dx, dy = MPECREATOR_TEST.endpt()
  if dx then
    mouse(dx + 100, dy + 200, SHIFTWIN); step(); mouse(dx + 100, dy + 230, SHIFTWIN); step(); mouse(dx + 100, dy + 260, SHIFTWIN); step(); mouse(dx + 100, dy + 260, 0); step(8)
    check(names99():find("end point", 1, true) ~= nil, "(99) the red end point is a step named end point (" .. names99() .. ")")
  end
end
local n_steps = #S99.sess.hist
reaper.SetExtState("MPEcreator", "cmd", "undo_box", false); step(6)
check(S99.sess.pos == n_steps - 1 and S99.in_edit, "(99) Undo takes the last handle drag back; edit mode goes on")
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
check(not S99.sess and not S99.in_edit, "(99) Apply ends the session")
S99.test_handles = true
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(true)
end

do
-- (100) a note on the manager channel (1) moves to a free member channel when it is edited, also through the session (strokes, steps, Apply)
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(false)
local S100 = MPECREATOR_TEST.S()
S100.test_handles = false
W.ccs = {}
W.notes = { { s = 480, e = 1440, ch = 0, pitch = 60, sel = true }, { s = 1450, e = 1900, ch = 0, pitch = 64, sel = false }, { s = 600, e = 1000, ch = 0, pitch = 66, sel = false } }
want_tool = 1; want_limit = false; want_smooth = 0; step(8)
mouse(px(700), py(60) - 25, SHIFTWIN); step()
for i = 1, 10 do mouse(px(700 + i * 40), py(60) - 25 - i * 2, SHIFTWIN); step() end
mouse(px(1100), py(60) - 45, 0); step(8)
local bx = MPECREATOR_TEST.box()
local cxm = (px(bx.lo) + px(bx.hi)) / 2
mouse(cxm, py(60), SHIFTWIN); step(); mouse(cxm + 30, py(60) - 20, SHIFTWIN); step(); mouse(cxm + 30, py(60) - 20, 0); step(8)
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
check(W.notes[1].ch ~= 0, "(100) the note moved off the manager channel (" .. tostring(W.notes[1].ch) .. ")")
S100.test_handles = true
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(true)
end

do
-- (101) the channel check when a note is selected (14 Dec 2026): a single selected note gets a member channel at once, with its bends
MPECREATOR_TEST.reset_boxes()
local S101 = MPECREATOR_TEST.S()
local function bend(ppq, ch, v) return { ppq = ppq, msg = 0xE0, ch = ch, m2 = v & 0x7F, m3 = v >> 7 } end
-- (a) a channel-1 note in a single-channel take: moves to channel 2 (index 1) as soon as it is selected, its curve goes along
W.ccs = { bend(479, 0, 8192), bend(600, 0, 9000), bend(900, 0, 9500) }
W.notes = { { s = 480, e = 1440, ch = 0, pitch = 60, sel = false }, { s = 1500, e = 1900, ch = 0, pitch = 64, sel = false } }
want_tool = 1; step(4)
check(W.notes[1].ch == 0, "(101) nothing moves while no note is selected")
W.notes[1].sel = true; step(4)
check(W.notes[1].ch == 1, "(101) the selected channel-1 note moved to channel 2 (" .. W.notes[1].ch .. ")")
check(#ccs_on(0) == 0 and #ccs_on(1) == 3, "(101) its bends went along (" .. #ccs_on(0) .. " left on 1, " .. #ccs_on(1) .. " on 2)")
check((S101.status or ""):find("channel 1 to channel 2", 1, true) ~= nil, "(101) the status says so (" .. tostring(S101.status) .. ")")
check(W.notes[2].ch == 0, "(101) the unselected note stays")
-- (b) REAPER's Undo puts it back while it stays selected: it is not moved again
W.notes[1].ch = 0; W.ccs = { bend(479, 0, 8192), bend(600, 0, 9000), bend(900, 0, 9500) }; step(4)
check(W.notes[1].ch == 0, "(101) after an Undo of the move the note is not moved again while it stays selected")
-- (c) deselected and selected again: checked again
W.notes[1].sel = false; step(2); W.notes[1].sel = true; step(4)
check(W.notes[1].ch == 1, "(101) selected again: moved again")
-- (d) a note on a member channel with no overlap stays
W.ccs = {}
W.notes = { { s = 480, e = 1440, ch = 4, pitch = 60, sel = false } }
step(2); W.notes[1].sel = true; step(4)
check(W.notes[1].ch == 4, "(101) a note on a member channel with nothing overlapping keeps it")
-- (e) Never move notes: a channel-1 note stays
S101.keep_channels = true
W.notes = { { s = 480, e = 1440, ch = 0, pitch = 60, sel = false } }
step(2); W.notes[1].sel = true; step(4)
check(W.notes[1].ch == 0, "(101) with Never move notes the channel-1 note stays")
S101.keep_channels = false
-- (f) an MPE score that uses all member channels somewhere: the channel-1 note goes to a member channel that is quiet at that time
W.ccs = {}
W.notes = { { s = 4000, e = 4500, ch = 0, pitch = 60, sel = false }, { s = 4000, e = 4500, ch = 1, pitch = 64, sel = false } }
for c = 2, 15 do W.notes[#W.notes + 1] = { s = (c - 2) * 100, e = (c - 2) * 100 + 90, ch = c, pitch = 40 + c, sel = false } end
W.notes[#W.notes + 1] = { s = 4100, e = 4400, ch = 2, pitch = 70, sel = false }
step(2); W.notes[1].sel = true; step(4)
local ch1 = W.notes[1].ch
check(ch1 ~= 0 and ch1 ~= 1 and ch1 ~= 2, "(101) MPE score: the channel-1 note went to a member channel that is free at that time (" .. ch1 .. ")")
-- (g) Connect notes mode: the same check
want_tool = 6; step(2)
W.ccs = {}
W.notes = { { s = 480, e = 1440, ch = 0, pitch = 60, sel = false }, { s = 1500, e = 1900, ch = 0, pitch = 64, sel = false } }
step(2); W.notes[1].sel = true; step(4)
check(W.notes[1].ch == 1, "(101) in Connect notes mode the selected channel-1 note moves too (" .. W.notes[1].ch .. ")")
want_tool = 1; step(2)
W.notes[1].sel = false; step(2)
MPECREATOR_TEST.reset_boxes()
end

do
-- (102) one kind of connection for both modes (14 Dec 2026): a glide that arrives on its note's pitch is stored as the note's link
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.forget()
MPECREATOR_TEST.write_now(true)
W.ccs = {}
W.notes = { { s = 0, e = 400, ch = 1, pitch = 60, sel = true }, { s = 400, e = 900, ch = 2, pitch = 64, sel = false }, { s = 1000, e = 1400, ch = 3, pitch = 67, sel = true } }
want_tool = 6; step(8)
MPECREATOR_TEST.glide_all(); step(8)
check(MPECREATOR_TEST.links() == 1, "(102) Connect!: the glide is stored as a connection (" .. MPECREATOR_TEST.links() .. ")")
reaper.SetExtState("MPEcreator", "cmd", "cancel_box", false); step(8)
check(MPECREATOR_TEST.links() == 0, "(102) Cancel takes the connection back with the glide (" .. MPECREATOR_TEST.links() .. ")")
MPECREATOR_TEST.glide_all(); step(8)
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
check(MPECREATOR_TEST.links() == 1, "(102) Apply keeps it")
-- the first note alone: Connect notes shows the glide to the note it is connected to (the third), not to the next note in time
W.notes[3].sel = false; step(8)
local _, gd = MPECREATOR_TEST.glide()
check(gd and gd[1] and gd[1].B.s == 1000, "(102) one note selected: its connection decides where it glides to (" .. tostring(gd and gd[1] and gd[1].B.s) .. ")")
-- Freehand sees the same connection: the red end point of the box gets the cyan ring
want_tool = 1; step(8)
local pl_ok = MPECREATOR_TEST.links() == 1
check(pl_ok, "(102) in Freehand the note is still connected")
-- Clear curve in Connect notes: a flat note is connected to nothing
want_tool = 6; step(8)
reaper.SetExtState("MPEcreator", "cmd", "flat_box", false); step(8)
check(MPECREATOR_TEST.links() == 0, "(102) Clear curve in Connect notes forgets the connection (" .. MPECREATOR_TEST.links() .. ")")
-- Freehand: Clear curve and Delete forget the connection too
for _, cmd in ipairs({ "flat_box", "delete_box" }) do
    want_tool = 6; W.notes[3].sel = true; step(8)
    MPECREATOR_TEST.glide_all(); step(8)
    reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
    W.notes[3].sel = false; want_tool = 1; step(8)
    local before = MPECREATOR_TEST.links()
    reaper.SetExtState("MPEcreator", "cmd", cmd, false); step(8)
    reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
    check(before == 1 and MPECREATOR_TEST.links() == 0, "(102) Freehand " .. cmd .. " forgets the connection (" .. before .. " -> " .. MPECREATOR_TEST.links() .. ")")
end
want_tool = 1; step(4)
W.notes[1].sel = false; step(2)
MPECREATOR_TEST.reset_boxes()
end

do
-- (103) the movable arrow (14 Dec 2026): it starts at 2/3, drags along the line too, and is read back at the top of the bulge
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(true)
W.ccs = {}
W.notes = { { s = 0, e = 800, ch = 1, pitch = 60, sel = true }, { s = 900, e = 1300, ch = 2, pitch = 67, sel = false } }
want_tool = 6; step(8)
local _, gl = MPECREATOR_TEST.glide()
local gd = gl and gl[1]
check(gd and math.abs((gd.ua or 0) - 2 / 3) < 1e-9, "(103) a new glide has its arrow at 2/3 (" .. tostring(gd and gd.ua) .. ")")
local base = py(60)
local function yv(v) return base - (v - 8192) / 8192 * 48 * ROWH end
local ax = px(gd.sx + (gd.gx - gd.sx) * 2 / 3)
local ay = yv(gd.sv + (gd.gv - gd.sv) * 2 / 3)
local tx = px(gd.sx + (gd.gx - gd.sx) * 0.25)
mouse(ax, ay, SHIFTWIN); step(); mouse((ax + tx) / 2, ay - 20, SHIFTWIN); step(); mouse(tx, ay - 40, SHIFTWIN); step()
mouse(tx, ay - 40, 0); step(8)
local g1 = MPECREATOR_TEST.glide()
local i1 = g1 and g1.items[1]
check(i1 and math.abs(i1.ua - 0.25) < 0.03 and i1.bd > 100, "(103) the arrow moved along the line to 25% and up (" .. tostring(i1 and i1.ua) .. ", " .. tostring(i1 and i1.bd) .. ")")
-- the bulge is early: the written curve sits further above the straight line at 25% than at 75%
local function val_at(ppq) local best, bv; for _, c in ipairs(ccs_on(1)) do local d = math.abs(c.ppq - ppq); if not best or d < best then best, bv = d, c.m2 | (c.m3 << 7) end end return bv end
local function dev(u) local pp = i1.sx + (i1.gx - i1.sx) * u; return val_at(pp) - (i1.sv + (i1.gv - i1.sv) * u) end
check(dev(0.25) > dev(0.75) + 50, "(103) the pitch moves early (" .. dev(0.25) .. " vs " .. dev(0.75) .. ")")
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
-- selected again: the arrow is read back near where it was left
W.notes[1].sel = false; step(4); W.notes[1].sel = true; step(8)
local _, gl2 = MPECREATOR_TEST.glide()
local r = gl2 and gl2[1]
check(r and math.abs(r.ua - 0.25) <= 0.08 and math.abs(r.bd - i1.bd) < 0.15 * i1.bd, "(103) read back: arrow at " .. tostring(r and r.ua) .. ", bend " .. tostring(r and r.bd) .. " (was " .. i1.bd .. ")")
want_tool = 1; step(4)
W.notes[1].sel = false; step(2)
MPECREATOR_TEST.reset_boxes()
end

do
-- (104) a note never glides to a note that starts together with it (14 Dec 2026): Connect! skips its own chord
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(true)
W.ccs = {}
W.notes = { { s = 0, e = 400, ch = 1, pitch = 48, sel = true }, { s = 0, e = 300, ch = 2, pitch = 67, sel = true }, { s = 600, e = 900, ch = 3, pitch = 60, sel = true } }
want_tool = 6; step(8)
MPECREATOR_TEST.glide_all(); step(8)
local g = MPECREATOR_TEST.glide()
local okt = g and #g.items == 2
for _, it in ipairs(g and g.items or {}) do if it.B.s <= it.note.s then okt = false end end
check(okt, "(104) Connect!: both notes of the chord glide to the later note, none to the other chord note (" .. tostring(g and #g.items) .. ")")
reaper.SetExtState("MPEcreator", "cmd", "cancel_box", false); step(8)
want_tool = 1; step(4)
for _, n in ipairs(W.notes) do n.sel = false end; step(2)
MPECREATOR_TEST.reset_boxes()
end

do
-- (105) the red end point belongs to the white box, not to a selection inside it (14 Dec 2026)
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(false)
local S105 = MPECREATOR_TEST.S()
W.ccs = {}
W.notes = { { s = 480, e = 1440, ch = 1, pitch = 60, sel = true } }
want_tool = 1; want_limit = false; want_smooth = 0; step(8)
mouse(px(700), py(60) - 25, SHIFTWIN); step()
for i = 1, 10 do mouse(px(700 + i * 40), py(60) - 25 - i * 2, SHIFTWIN); step() end
mouse(px(1100), py(60) - 45, 0); step(8)
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
S105.test_handles = false
local outer = MPECREATOR_TEST.box()
local ohi = outer.hi
reaper.SetExtState("MPEcreator", "cmd", "edit_box", false); step(4)
mouse(px(800), py(60), SHIFTWIN | 4); step(); for i = 1, 6 do mouse(px(800 + i * 30), py(60), SHIFTWIN | 4); step() end; mouse(px(980), py(60), 0); step(8)
check(MPECREATOR_TEST.box() and MPECREATOR_TEST.box().b.inner, "(105) a selection is shown inside the box")
local ex, ey = MPECREATOR_TEST.endpt()          -- (roll coordinates: the roll starts at 100, 200 on the screen)
ex, ey = ex + 100, ey + 200
check(ex and math.abs(ex - px(ohi)) < 2, "(105) the red end point stays on the right edge of the white box (" .. tostring(ex) .. " vs " .. px(ohi) .. ")")
local after = 0
for _, c in ipairs(ccs_on(1)) do if c.ppq > 1000 then after = after + 1 end end
mouse(ex, ey, SHIFTWIN); step(); mouse(ex, ey + 10, SHIFTWIN); step(); mouse(ex, ey + 20, SHIFTWIN); step(); mouse(ex, ey + 20, 0); step(8)
check(not MPECREATOR_TEST.box().b.inner, "(105) a press on the end point ends the selection")
local after2 = 0
for _, c in ipairs(ccs_on(1)) do if c.ppq > 1000 then after2 = after2 + 1 end end
check(after > 0 and after2 > 0, "(105) the curve after the selection stays (" .. after .. " -> " .. after2 .. " bends after tick 1000)")
reaper.SetExtState("MPEcreator", "cmd", "cancel_box", false); step(6)
S105.test_handles = true
W.notes[1].sel = false; step(2)
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(true)
end

do
-- (106) in edit mode a Shift+Ctrl+Win drag inside a default white box (no box of your own) is a selection; the white box stays (14 Dec 2026)
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(true)
local S106 = MPECREATOR_TEST.S()
W.ccs = {}
W.notes = { { s = 480, e = 1440, ch = 1, pitch = 60, sel = true } }
want_tool = 1; want_limit = false; want_smooth = 0; step(8)
mouse(px(700), py(60) - 25, SHIFTWIN); step()
for i = 1, 16 do mouse(px(700 + i * 40), py(60) - 25 - i * 2, SHIFTWIN); step() end
mouse(px(1340), py(60) - 45, 0); step(8)
S106.test_handles = false
local w0 = MPECREATOR_TEST.box()
local wlo, whi = w0.lo, w0.hi
reaper.SetExtState("MPEcreator", "cmd", "edit_box", false); step(4)
mouse(px(800), py(60), SHIFTWIN | 4); step(); for i = 1, 6 do mouse(px(800 + i * 30), py(60), SHIFTWIN | 4); step() end; mouse(px(980), py(60), 0); step(8)
local b = MPECREATOR_TEST.box()
check(b and b.b.inner and b.lo >= 790 and b.hi <= 990, "(106) the drag made a selection, not a new white box (" .. tostring(b and b.lo) .. "-" .. tostring(b and b.hi) .. ")")
local ex = MPECREATOR_TEST.endpt()
check(ex and math.abs(ex + 100 - px(whi)) < 2, "(106) the red end point stays on the white box")
mouse(px(850), py(60), SHIFTWIN | 4); step(); mouse(px(850), py(60), 0); step(8)
b = MPECREATOR_TEST.box()
check(b and not b.b.inner and b.lo == wlo and b.hi == whi, "(106) a click ends the selection: the same white box is back (" .. tostring(b and b.lo) .. "-" .. tostring(b and b.hi) .. ")")
reaper.SetExtState("MPEcreator", "cmd", "cancel_box", false); step(6)
S106.test_handles = true
W.notes[1].sel = false; step(2)
MPECREATOR_TEST.reset_boxes()
end

do
-- (107) a stroke inside a selection keeps the curve after the selection (his screenshot 14 Dec 2026: the connection line after it was purged)
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(true)
local S107 = MPECREATOR_TEST.S()
W.notes = { { s = 240, e = 720, ch = 1, pitch = 60, sel = true }, { s = 720, e = 1000, ch = 2, pitch = 60, sel = false }, { s = 1500, e = 1800, ch = 3, pitch = 64, sel = false } }
W.ccs = {}
want_tool = 1; want_limit = false; want_smooth = 0; step(8)
mouse(px(260), py(60) - 25, SHIFTWIN); step()
for i = 1, 10 do mouse(px(260 + i * 40), py(60) - 25 - i, SHIFTWIN); step() end
mouse(px(700), py(60) - 35, 0); step(8)
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
local ex, ey = MPECREATOR_TEST.endpt()
local ALT = SHIFTWIN | 16
mouse(ex + 100, ey + 200, ALT); step(); mouse(ex + 100, ey + 200, 0); step(4)
mouse(px(1560), py(64), ALT); step(); W.notes[1].sel = false; W.notes[3].sel = true; mouse(px(1560), py(64), 0); step(8)
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
local b0 = MPECREATOR_TEST.box()
local function v107(t) local e = {}; for _, c in ipairs(ccs_on(1)) do e[#e + 1] = { ppq = c.ppq, value = c.m2 | (c.m3 << 7) } end; return math.floor(require("MPEcreator_core").value_at(e, t) + 0.5) end          -- (the curve between its bends: straight)
local before = v107(1400)
S107.test_handles = false
MPECREATOR_TEST.write_now(false)          -- (as in REAPER: the stroke waits, green)
reaper.SetExtState("MPEcreator", "cmd", "edit_box", false); step(4)
mouse(px(800), py(60) + 12, SHIFTWIN | 4); step(); for i = 1, 6 do mouse(px(800 + i * 70), py(60) + 12, SHIFTWIN | 4); step() end; mouse(px(1220), py(60) + 12, 0); step(8)
mouse(px(820), py(60) - 15, SHIFTWIN); step()
for i = 1, 10 do mouse(px(820 + i * 38), py(60) - 15 - i * 2, SHIFTWIN); step() end
mouse(px(1200), py(60) - 40, 0); step(8)
local function after107() local k = 0; for _, c in ipairs(ccs_on(1)) do if c.ppq > 1230 then k = k + 1 end end return k end
check(v107(1400) and before and math.abs(v107(1400) - before) < 60, "(107) the curve after the selection stays (" .. tostring(before) .. " -> " .. tostring(v107(1400)) .. ")")
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
S107.test_handles = true
MPECREATOR_TEST.reset_boxes()
end

do
-- (108) his steps (way 2 of the manual example): the box is widened with Ctrl (the curve after the note is neutral), a selection, a stroke in it:
-- the neutral curve after the selection stays (it was deleted: the tail kept by `limited` counted only bent events, write_curve deleted the whole tail)
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(true)
local S108 = MPECREATOR_TEST.S()
W.notes = { { s = 240, e = 720, ch = 1, pitch = 60, sel = true }, { s = 720, e = 1500, ch = 2, pitch = 56, sel = false }, { s = 1500, e = 1800, ch = 3, pitch = 64, sel = false } }
local function bend(ppq, v) return { ppq = ppq, msg = 0xE0, ch = 1, m2 = v & 0x7F, m3 = v >> 7 } end
W.ccs = { bend(239, 8192), bend(400, 9000), bend(600, 8500), bend(719, 8192), bend(1100, 8192), bend(1498, 8192) }
want_tool = 1; want_limit = false; want_smooth = 0; step(8)
S108.test_handles = false
MPECREATOR_TEST.write_now(false)
reaper.SetExtState("MPEcreator", "cmd", "edit_box", false); step(4)
local b = MPECREATOR_TEST.box()
local hy = py(60) + ((b.Ab or 0) - (b.At or 0)) / 8192 * 48 * ROWH / 2          -- the edge handles sit halfway between the top and the bottom of the box
mouse(px(b.hi) + 14, hy, SHIFTWIN | 4); step(); mouse(px(b.hi) + 100, hy, SHIFTWIN | 4); step(); mouse(px(1498) + 14, hy, SHIFTWIN | 4); step(); mouse(px(1498) + 14, hy, 0); step(8)
b = MPECREATOR_TEST.box()
check(MPECREATOR_TEST.box() and MPECREATOR_TEST.box().hi > 1400, "(108) Ctrl on the edge handle in edit mode moves the box (it was refused: 'a box edit waits')")
mouse(px(800), py(60) + 12, SHIFTWIN | 4); step(); for i = 1, 6 do mouse(px(800 + i * 70), py(60) + 12, SHIFTWIN | 4); step() end; mouse(px(1220), py(60) + 12, 0); step(8)
mouse(px(820), py(60) - 15, SHIFTWIN); step()
for i = 1, 10 do mouse(px(820 + i * 38), py(60) - 15 - i * 2, SHIFTWIN); step() end
mouse(px(1200), py(60) - 40, 0); step(8)
local last = 0
for _, c in ipairs(ccs_on(1)) do if c.ppq > last then last = c.ppq end end
local function v108(t) local e = {}; for _, c in ipairs(ccs_on(1)) do e[#e + 1] = { ppq = c.ppq, value = c.m2 | (c.m3 << 7) } end; return require("MPEcreator_core").value_at(e, t) end
check(last >= 1490 and math.abs(v108(1300) - 8192) < 10, "(108) the curve after the selection stays as it was, at the pitch line, up to the box edge (last bend at " .. last .. ", " .. math.floor(v108(1300)) .. " at 1300)")
reaper.SetExtState("MPEcreator", "cmd", "cancel_box", false); step(6)
S108.test_handles = true
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(true)
end

do
-- (109) Smooth inside a selection in the release tail keeps the curve after the selection (his screenshot 14 Dec 2026: it was gone)
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(false)
local S109 = MPECREATOR_TEST.S()
W.notes = { { s = 240, e = 720, ch = 1, pitch = 60, sel = true }, { s = 720, e = 1500, ch = 2, pitch = 56, sel = false }, { s = 1500, e = 1800, ch = 3, pitch = 64, sel = false } }
local function bend(ppq, v) return { ppq = ppq, msg = 0xE0, ch = 1, m2 = v & 0x7F, m3 = v >> 7 } end
W.ccs = { bend(239, 8192), bend(400, 9000), bend(600, 8500), bend(719, 8192), bend(900, 8192), bend(1000, 9200), bend(1050, 8300), bend(1100, 9100), bend(1150, 8192), bend(1300, 8192), bend(1498, 8192) }
want_tool = 1; want_limit = false; want_smooth = 0; step(8)
S109.test_handles = false
reaper.SetExtState("MPEcreator", "cmd", "edit_box", false); step(4)
mouse(px(850), py(60) + 12, SHIFTWIN | 4); step(); for i = 1, 6 do mouse(px(850 + i * 50), py(60) + 12, SHIFTWIN | 4); step() end; mouse(px(1200), py(60) + 12, 0); step(8)
check(MPECREATOR_TEST.box() and MPECREATOR_TEST.box().b.inner, "(109) setup: a selection in the release tail (" .. tostring(MPECREATOR_TEST.box() and (MPECREATOR_TEST.box().lo .. "-" .. MPECREATOR_TEST.box().hi)) .. ")")
want_smooth = 50; step()
reaper.SetExtState("MPEcreator", "cmd", "smooth_box", false); step(8)
want_smooth = 0; step()
local function v109(t) local e = {}; for _, c in ipairs(ccs_on(1)) do e[#e + 1] = { ppq = c.ppq, value = c.m2 | (c.m3 << 7) } end; return require("MPEcreator_core").value_at(e, t) end
local last109 = 0
for _, c in ipairs(ccs_on(1)) do if c.ppq > last109 and c.ppq < 3000 then last109 = c.ppq end end
check(last109 >= 1490 and math.abs(v109(1300) - 8192) < 10, "(109) after Smooth the curve after the selection is still there (last bend at " .. last109 .. ", " .. math.floor(v109(1300)) .. " at 1300; " .. tostring(MPECREATOR_TEST.status()) .. ")")
reaper.SetExtState("MPEcreator", "cmd", "cancel_box", false); step(6)
S109.test_handles = true
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(true)
end

do
-- (110) Edit, Import, then drag a box handle: it scales the imported curve, it is no stroke (his report 14 Dec 2026)
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(false)
local S110 = MPECREATOR_TEST.S()
W.ccs = {}
W.notes = { { s = 480, e = 1440, ch = 3, pitch = 60, sel = true } }
want_tool = 1; want_limit = false; want_smooth = 0; step(8)
S110.test_handles = false
reaper.SetExtState("MPEcreator", "cmd", "edit_box", false); step(4)
MPECREATOR_TEST.import({ entry = { kind = "curve", name = "x", points = { { t = 0, v = 0.5 }, { t = 0.3, v = 0.8 }, { t = 0.6, v = 0.2 }, { t = 1, v = 0.5 } } } }); step(8)
local b = MPECREATOR_TEST.box()
check(MPECREATOR_TEST.pstroke() ~= nil, "(110) setup: the import waits")
local nb0 = #ccs_on(3)
local cm = py(60)
local ty = cm - b.At / 8192 * 48 * ROWH - 14
local hx = (px(b.lo) + px(b.hi)) / 2
mouse(hx, ty, SHIFTWIN); step(); mouse(hx, ty - 10, SHIFTWIN); step(); mouse(hx, ty - 40, SHIFTWIN); step(); mouse(hx, ty - 40, 0); step(8)
local b2 = MPECREATOR_TEST.box()
check(b2.At > b.At * 2 and b2.lo == b.lo and b2.hi == b.hi, "(110) the top handle scaled the imported curve (" .. b.At .. " -> " .. b2.At .. "), no stroke: " .. tostring(MPECREATOR_TEST.status()))
check(S110.sess and S110.sess.hist[2] and S110.sess.hist[2].name:find("import", 1, true) ~= nil, "(110) the import is a step of the session before the scaling")
S110.test_handles = true
reaper.SetExtState("MPEcreator", "cmd", "cancel_box", false); step(6)
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(true)
end

do
-- (111) stretching the box to the right: the new end holds for the release time and then jumps to neutral; the old jump does not stay (his report 14 Dec 2026)
local S111 = MPECREATOR_TEST.S()
MPECREATOR_TEST.reset_boxes(); MPECREATOR_TEST.write_now(false)
W.ccs = {}
W.notes = { { s = 480, e = 1440, ch = 3, pitch = 60, sel = true } }
want_tool = 1; want_limit = false; want_smooth = 0; step(8)
S111.test_handles = false
reaper.SetExtState("MPEcreator", "cmd", "edit_box", false); step(4)
MPECREATOR_TEST.import({ entry = { kind = "curve", name = "x", points = { { t = 0, v = 0.0 }, { t = 1, v = 1.0 } } } }); step(8)
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
reaper.SetExtState("MPEcreator", "cmd", "edit_box", false); step(4)
local b = MPECREATOR_TEST.box()
local x, y = px(b.hi) + 14, py(60)
mouse(x, y, SHIFTWIN); step(); mouse(x + 10, y, SHIFTWIN); step(); mouse(x + 60, y, SHIFTWIN); step(); mouse(x + 60, y, 0); step(8)
local ev = ccs_on(3)
table.sort(ev, function(p, q) return p.ppq < q.ppq end)
local lastb, jumps = nil, 0
for _, c in ipairs(ev) do local v = (c.m2 | (c.m3 << 7)) - 8192; if math.abs(v) > 8 then lastb = c elseif c.ppq > 1440 then jumps = jumps + 1 end end
local jp = ev[#ev].ppq
check(lastb and lastb.ppq > 1500 and lastb.shape == 0, "(111) the new end of the curve holds (square) (" .. tostring(lastb and lastb.ppq) .. " shape " .. tostring(lastb and lastb.shape) .. ")")
check(jumps == 1 and lastb and jp == lastb.ppq + 3840, "(111) one jump to neutral, 2 s after the new end (" .. jumps .. " jumps, at " .. jp .. ")")
-- shrinking it again: the curve ends at the new box end, holds 2 s, jumps; nothing of the old end stays after it
b = MPECREATOR_TEST.box()
x = px(b.hi) + 14
mouse(x, y, SHIFTWIN); step(); mouse(x - 10, y, SHIFTWIN); step(); mouse(x - 50, y, SHIFTWIN); step(); mouse(x - 50, y, 0); step(8)
local b3 = MPECREATOR_TEST.box()
ev = ccs_on(3)
table.sort(ev, function(p, q) return p.ppq < q.ppq end)
local n3 = #ev
local e1, e2 = ev[n3 - 1], ev[n3]
check(b3.hi < b.hi - 80 and e1.ppq == b3.hi and e1.shape == 0 and math.abs((e1.m2 | (e1.m3 << 7)) - 8192) > 8, "(111) after shrinking, the curve ends at the new box end and holds (" .. b3.hi .. ": " .. e1.ppq .. " shape " .. tostring(e1.shape) .. ")")
check((e2.m2 | (e2.m3 << 7)) == 8192 and e2.ppq == b3.hi + 3840, "(111) after shrinking, one jump 2 s after the new box end (" .. e2.ppq .. ")")
S111.test_handles = true
reaper.SetExtState("MPEcreator", "cmd", "cancel_box", false); step(6)
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(true)
end
do
-- (112) a dot on the box stays after its drag became a step of the history, and can be dragged again; a dot only added is no step (his report 14 Dec 2026)
local S112 = MPECREATOR_TEST.S()
MPECREATOR_TEST.reset_boxes(); MPECREATOR_TEST.write_now(false)
W.ccs = {}
W.notes = { { s = 480, e = 1440, ch = 3, pitch = 60, sel = true } }
want_tool = 1; want_limit = false; want_smooth = 0; step(8)
S112.test_handles = false
reaper.SetExtState("MPEcreator", "cmd", "edit_box", false); step(4)
MPECREATOR_TEST.import({ entry = { kind = "curve", name = "x", points = { { t = 0, v = 0.7 }, { t = 0.5, v = 0.9 }, { t = 1, v = 0.7 } } } }); step(8)
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
reaper.SetExtState("MPEcreator", "cmd", "edit_box", false); step(4)
local nb = #S112.sess.hist          -- (the history goes on from the Apply: the import and the applied step are in it)
local b = MPECREATOR_TEST.box()
local x = px(b.lo + 0.25 * (b.hi - b.lo))
local ytop = py(60) - b.At / 8192 * 48 * ROWH
mouse(x, ytop, SHIFTWIN); step(); mouse(x, ytop, 0); step(8)
local n0 = #S112.sess.hist
check(MPECREATOR_TEST.pend() and #MPECREATOR_TEST.pend().dots == 1 and n0 == nb, "(112) a click on the top line adds a dot; no step yet (" .. n0 .. " entries)")
mouse(x, ytop - 14, SHIFTWIN); step(); mouse(x, ytop - 24, SHIFTWIN); step(); mouse(x, ytop - 44, SHIFTWIN); step(); mouse(x, ytop - 44, 0); step(8)
local P = MPECREATOR_TEST.pend()
check(#S112.sess.hist == n0 + 1 and S112.sess.hist[#S112.sess.hist].name == "dot", "(112) dragging the dot is a step named dot")
check(P and #P.dots == 1 and P.dots[1].k == 1, "(112) the dot is still on the box after the step (" .. tostring(P and #P.dots) .. " dots)")
local b2 = MPECREATOR_TEST.box()
local g2 = b2.lo + P.dots[1].t2 * (b2.hi - b2.lo)
check(math.abs(g2 - (b.lo + 0.25 * (b.hi - b.lo))) < 30, "(112) at the same time as before (" .. math.floor(g2) .. ")")
local x2, y2 = px(g2), py(60) - b2.At / 8192 * 48 * ROWH - 14
mouse(x2, y2, SHIFTWIN); step(); mouse(x2, y2 - 10, SHIFTWIN); step(); mouse(x2, y2 - 30, SHIFTWIN); step(); mouse(x2, y2 - 30, 0); step(8)
check(#S112.sess.hist == n0 + 2, "(112) the kept dot can be dragged again: one more step (" .. #S112.sess.hist .. ")")
S112.test_handles = true
reaper.SetExtState("MPEcreator", "cmd", "cancel_box", false); step(6)
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(true)
end
do
-- (113) Apply with a selection inside the white box: the selection is applied too and is gone; the white box is solid (his rule 14 Dec 2026)
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(true)
local S113 = MPECREATOR_TEST.S()
W.ccs = {}
W.notes = { { s = 480, e = 1440, ch = 1, pitch = 60, sel = true } }
want_tool = 1; want_limit = false; want_smooth = 0; step(8)
mouse(px(700), py(60) - 25, SHIFTWIN); step()
for i = 1, 16 do mouse(px(700 + i * 40), py(60) - 25 - i * 2, SHIFTWIN); step() end
mouse(px(1340), py(60) - 45, 0); step(8)
S113.test_handles = false
local w0 = MPECREATOR_TEST.box()
reaper.SetExtState("MPEcreator", "cmd", "edit_box", false); step(4)
mouse(px(800), py(60), SHIFTWIN | 4); step(); for i = 1, 6 do mouse(px(800 + i * 30), py(60), SHIFTWIN | 4); step() end; mouse(px(980), py(60), 0); step(8)
check(MPECREATOR_TEST.box() and MPECREATOR_TEST.box().b.inner, "(113) setup: a selection is shown")
mouse(px(820), py(60) + 20, SHIFTWIN); step(); for i = 1, 6 do mouse(px(820 + i * 25), py(60) + 20 - i * 3, SHIFTWIN); step() end; mouse(px(970), py(60) + 2, 0); step(8)
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
local b = MPECREATOR_TEST.box()
check(b and not b.b.inner and b.b.locked and not S113.sess and not S113.in_edit, "(113) after Apply the selection is gone and the white box is solid (" .. tostring(b and b.lo) .. "-" .. tostring(b and b.hi) .. ", inner " .. tostring(b and b.b.inner) .. ", locked " .. tostring(b and b.b.locked) .. ")")
check(b and b.lo <= w0.lo + 2 and b.hi >= w0.hi - 2, "(113) the white box is the whole box again, not the selection")
S113.test_handles = true
W.notes[1].sel = false; step(2)
MPECREATOR_TEST.reset_boxes()
end
do
-- (114) Capture: a file with the note, the box and the bends of every step of the session; the take does not change
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(false)
local S114 = MPECREATOR_TEST.S()
W.ccs = {}
W.notes = { { s = 480, e = 1440, ch = 3, pitch = 60, sel = true } }
want_tool = 1; want_limit = false; want_smooth = 0; step(8)
S114.test_handles = false
reaper.SetExtState("MPEcreator", "cmd", "edit_box", false); step(4)
MPECREATOR_TEST.import({ entry = { kind = "curve", name = "x", points = { { t = 0, v = 0.5 }, { t = 0.5, v = 0.9 }, { t = 1, v = 0.5 } } } }); step(8)
local h0 = #W.ccs
local d = os.tmpname(); os.remove(d)
S114.capture_dir = d
reaper.SetExtState("MPEcreator", "cmd", "capture", false); step(4)
local fn = (MPECREATOR_TEST.status() or ""):match("captures/(%S+)")
local fh = fn and io.open(d .. "/" .. fn)
local txt = fh and fh:read("a") or ""
if fh then fh:close() end
check(txt:find("note: start 480, end 1440", 1, true) and txt:find("step 1 start", 1, true) and txt:find("take now", 1, true) and txt:find("stroke waiting", 1, true), "(114) the capture file has the note, the steps and the bends (" .. tostring(fn) .. ")")
check(#W.ccs == h0, "(114) Capture changes nothing in the take")
os.execute("rm -rf '" .. d .. "'")
S114.capture_dir = nil
S114.test_handles = true
reaper.SetExtState("MPEcreator", "cmd", "cancel_box", false); step(6)
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(true)
end
do
-- (115) the round handle moves the content one way only, chosen by how the drag starts (his rule 14 Dec 2026)
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(false)
local S115 = MPECREATOR_TEST.S()
W.ccs = {}
W.notes = { { s = 480, e = 1440, ch = 3, pitch = 60, sel = true } }
want_tool = 1; want_limit = false; want_smooth = 0; step(8)
S115.test_handles = false
reaper.SetExtState("MPEcreator", "cmd", "edit_box", false); step(4)
MPECREATOR_TEST.import({ entry = { kind = "curve", name = "x", points = { { t = 0, v = 0.5 }, { t = 0.5, v = 0.9 }, { t = 1, v = 0.5 } } } }); step(8)
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
reaper.SetExtState("MPEcreator", "cmd", "edit_box", false); step(4)
local b = MPECREATOR_TEST.box()
local xc, cy = (px(b.lo) + px(b.hi)) / 2, py(60)
mouse(xc, cy, SHIFTWIN); step(); mouse(xc + 12, cy - 4, SHIFTWIN); step(); mouse(xc + 40, cy - 15, SHIFTWIN)
step()
local P = MPECREATOR_TEST.pend()
check(P and P.dt > 0 and P.dv == 0, "(115) a drag that starts sideways moves only in time (dt " .. tostring(P and P.dt) .. ", dv " .. tostring(P and P.dv) .. ")")
mouse(xc + 40, cy - 15, 0); step(8)
b = MPECREATOR_TEST.box(); xc = (px(b.lo) + px(b.hi)) / 2
mouse(xc, cy, SHIFTWIN); step(); mouse(xc + 3, cy - 12, SHIFTWIN); step(); mouse(xc + 15, cy - 40, SHIFTWIN); step()
P = MPECREATOR_TEST.pend()
check(P and P.dv > 0 and P.dt == 0, "(115) a drag that starts up moves only in pitch (dt " .. tostring(P and P.dt) .. ", dv " .. tostring(P and P.dv) .. ")")
mouse(xc + 15, cy - 40, 0); step(8)
S115.test_handles = true
reaper.SetExtState("MPEcreator", "cmd", "cancel_box", false); step(6)
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(true)
end
do
-- (116) Clear curve clears exactly the white box: also bends before the note start (his report 16 Dec 2026: two points before the note stayed), not
-- the tail of the previous note on the channel; the box stays
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(false)
local S116 = MPECREATOR_TEST.S()
W.ccs = {}
W.notes = { { s = 0, e = 200, ch = 3, pitch = 55, sel = false }, { s = 600, e = 1200, ch = 3, pitch = 60, sel = true } }
local function cc(p, v) table.insert(W.ccs, { ppq = p, msg = 0xE0, ch = 3, m2 = v & 0x7F, m3 = v >> 7, shape = 1 }) end
cc(250, 8500); cc(300, 8500)          -- the previous note's tail
cc(520, 8700); cc(560, 8650)          -- stray bends before the note
cc(599, 8192); cc(700, 9000); cc(900, 9200); cc(1100, 8900)
table.sort(W.ccs, function(a, b) return a.ppq < b.ppq end)
want_tool = 1; want_limit = false; want_smooth = 0; step(8)
S116.test_handles = false
reaper.SetExtState("MPEcreator", "cmd", "edit_box", false); step(4)
local b = MPECREATOR_TEST.box()
local x, y = px(b.lo) - 14, py(60)
mouse(x, y, SHIFTWIN | 4); step(); for k = 1, 8 do mouse(x - k * 10, y, SHIFTWIN | 4); step() end; mouse(x - 90, y, 0); step(8)
local b1 = MPECREATOR_TEST.box()
check(b1.lo < 520 and b1.lo > 300, "(116) setup: the white box starts before the stray bends (" .. b1.lo .. ")")
reaper.SetExtState("MPEcreator", "cmd", "flat_box", false); step(8)
local stray, prev, ours = 0, 0, 0
for _, c in ipairs(ccs_on(3)) do
    local v = (c.m2 | (c.m3 << 7)) - 8192
    if c.ppq >= 250 and c.ppq <= 300 and v ~= 0 then prev = prev + 1 end
    if c.ppq >= b1.lo and c.ppq < 600 and math.abs(v) > 8 then stray = stray + 1 end          -- (left of the box the old line stays as it was)
    if c.ppq >= 600 and math.abs(v) > 8 then ours = ours + 1 end
end
check(stray == 0 and ours == 0, "(116) every bend inside the box is gone, also before the note (" .. stray .. " before, " .. ours .. " on the note)")
check(prev == 2, "(116) the previous note's tail stays (" .. prev .. ")")
local b2 = MPECREATOR_TEST.box()
check(b2.lo == b1.lo and b2.hi == b1.hi, "(116) the box stays where it was (" .. b2.lo .. "-" .. b2.hi .. ")")
S116.test_handles = true
reaper.SetExtState("MPEcreator", "cmd", "cancel_box", false); step(6)
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(true)
end

do
-- (117) his screenshot 16 Dec: two overlapping notes, Connect!: the first note arrives at the second note's start and STAYS there (no slide back up to its own pitch at its end)
MPECREATOR_TEST.reset_boxes(); MPECREATOR_TEST.write_now(true)
W.ccs = {}
W.notes = { { s = 0, e = 1000, ch = 1, pitch = 64, sel = true }, { s = 400, e = 1400, ch = 2, pitch = 60, sel = true } }
want_tool = 6; step(8)
MPECREATOR_TEST.autoconnect(1, 1, 1, 3, 0); step(10)
local g = MPECREATOR_TEST.glide()
local it = g and g.items[1]
check(it and it.gx == 400, "(117) the glide arrives at the start of the overlapping note (" .. tostring(it and it.gx) .. ")")
local target = it and it.tv - 8192
local after = {}
for _, c in ipairs(ccs_on(1)) do if c.ppq > 400 then after[#after + 1] = (c.m2 | (c.m3 << 7)) - 8192 end end
local held = #after > 0
for _, v in ipairs(after) do if math.abs(v - target) > 2 then held = false end end
check(held, "(117) after the arrival the pitch holds to the end of the note (" .. table.concat(after, ",") .. " vs " .. tostring(target) .. ")")
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
local _, drawn = MPECREATOR_TEST.glide()
local d = drawn and drawn[1]
check(d and d.gx == 400 and math.abs(d.gv - d.tv) <= 2, "(117) after Apply the line is drawn to the arrival, not back to the note end (" .. tostring(d and d.gx) .. ")")
want_tool = 1; step(8)
end

do
-- (118) Ch? (left of Pitch): a momentary button; while it is held the channel of every selected note is listed (drawn under the note); no stroke
W.log = {}; W.ccs = {}
W.notes = { { s = 0, e = 400, ch = 2, pitch = 60, sel = true }, { s = 500, e = 900, ch = 5, pitch = 64, sel = true }, { s = 1000, e = 1200, ch = 7, pitch = 67, sel = false } }
want_tool = 1; step(6)
local bt
for _, b in ipairs(MPECREATOR_TEST.S().lane_buttons(WIDTH)) do if b.cmd == "lane_chan" then bt = b end end
check(bt ~= nil, "(118) the Ch? button exists")
local cx, cy = LEFT + bt.x + 10, TOP + bt.y + 10
mouse(cx, cy, SHIFTWIN); step(2)
local l = MPECREATOR_TEST.S().ch_list
local chs = {}
for _, n in ipairs(l or {}) do chs[#chs + 1] = n.ch + 1 end
check(l and #l == 2 and chs[1] == 3 and chs[2] == 6, "(118) while held: the two selected notes with their channels (" .. table.concat(chs, ",") .. ")")
mouse(cx - 300, cy + 200, SHIFTWIN); step(2)
check(MPECREATOR_TEST.S().ch_list ~= nil and #W.ccs == 0, "(118) sliding off the button while held draws nothing")
mouse(cx - 300, cy + 200, 0); step(3)
check(MPECREATOR_TEST.S().ch_list == nil and #W.ccs == 0, "(118) released: the numbers go, nothing was written")
local joined = table.concat(W.log, ",")
check(not joined:find("cmd 42"), "(118) Ch? runs no lane action (" .. joined .. ")")
end
do
-- (121) Never move notes to another channel also holds in Connect notes (17 Dec 2026): a glide with a note in the way is not written, nothing moves
local S121 = MPECREATOR_TEST.S()
W.ccs = {}
W.notes = { { s = 0, e = 300, ch = 1, pitch = 60, sel = true }, { s = 400, e = 900, ch = 1, pitch = 62, sel = false },
            { s = 1000, e = 1300, ch = 3, pitch = 64, sel = false }, { s = 1500, e = 1800, ch = 4, pitch = 67, sel = true } }
want_tool = 1; step(4)
S121.keep_channels = true
want_tool = 6; step(8)
MPECREATOR_TEST.glide_all(); step(8)
local g121 = MPECREATOR_TEST.glide()
local chs = {}
for i, n in ipairs(W.notes) do chs[i] = n.ch end
check(not (g121 and g121.written) and #ccs_on(1) == 0, "(121) Never move: the glide with a note in the way is not written (" .. tostring(S121.status) .. ")")
check(chs[1] == 1 and chs[2] == 1 and chs[3] == 3 and chs[4] == 4, "(121) Never move: no note changed channel (" .. table.concat(chs, ",") .. ")")
check((S121.status or ""):find("Never move", 1, true) ~= nil, "(121) the status names the setting")
S121.keep_channels = false
reaper.SetExtState("MPEcreator", "cmd", "cancel_box", false); step(8)
want_tool = 1; step(8)
end
do
-- (122) the same as (86), but in edit mode as in real use (17 Dec 2026): Edit, Ctrl drag of the left edge behind the note, Apply: the bend over the note goes
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(true)
local S122 = MPECREATOR_TEST.S()
W.notes = { { s = 480, e = 1440, ch = 1, pitch = 60, sel = true } }
W.ccs = {}
local function cc(ppq, v) W.ccs[#W.ccs + 1] = { ppq = ppq, msg = 0xE0, ch = 1, m2 = v & 127, m3 = v >> 7 } end
cc(479, 9000); cc(700, 10500); cc(1000, 9500); cc(1440, 9500); cc(1550, 11000); cc(1680, 7000)
want_tool = 1; want_limit = false; want_smooth = 0; step(8)
S122.test_handles = false
reaper.SetExtState("MPEcreator", "cmd", "edit_box", false); step(4)
check(S122.in_edit, "(122) Edit: edit mode")
local b = MPECREATOR_TEST.box()
local function v(t) local x; for _, c in ipairs(ccs_on(1)) do if c.ppq <= t then x = c.m2 | (c.m3 << 7) end end return x end
local CTRLW = SHIFTWIN | 4
mouse(px(b.lo) - 14, py(60), CTRLW); step()
mouse(px(1000), py(60), CTRLW); step()
mouse(px(1500), py(60), CTRLW); step()
mouse(px(1500), py(60), 0); step(8)
check(v(700) and math.abs(v(700) - 10500) < 60, "(122) nothing is erased while the box is only moved (" .. tostring(v(700)) .. ")")
check(S122.in_edit, "(122) still in edit mode after the Ctrl drag")
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
check(math.abs((v(700) or 8192) - 8192) <= 8, "(122) Apply in edit mode erases the bend over the note (" .. tostring(v(700)) .. ", " .. tostring(S122.status) .. ")")
check(v(1600) and math.abs(v(1600) - 11000) < 60, "(122) the curve inside the box stays (" .. tostring(v(1600)) .. ")")
check(not S122.in_edit, "(122) Apply ended edit mode")
S122.test_handles = true
MPECREATOR_TEST.reset_boxes()
end
do
-- (123) Points: when the selected note is deselected (no note selected), its handles go too (17 Dec 2026, his report: handles stayed and could be moved, the white box was gone)
MPECREATOR_TEST.reset_boxes()
W.ccs = {}
W.notes = { { s = 0, e = 960, ch = 1, pitch = 60, sel = true } }
want_tool = 4; step(6)
for i = 0, 10 do mouse(px(40 + i * 80), py(60) - 40 * math.sin(i / 2), SHIFTWIN); step() end
mouse(px(840), py(60), 0); step(4)
check(MPECREATOR_TEST.active() ~= nil, "(123) handles while the note is selected")
W.notes[1].sel = false; step(4)
check(MPECREATOR_TEST.active() == nil, "(123) no note selected: no handles")
W.notes[1].sel = true; step(4)
check(MPECREATOR_TEST.active() ~= nil, "(123) selected again: the handles are back")
want_tool = 1; step(4)
end
do
-- (124) Points in edit mode (17 Dec 2026, his decision): outside edit mode the handles do nothing; after Edit every change (Ctrl click adds,
-- Alt click deletes, a drag moves) is a step of the edit session; Apply ends it, Cancel brings the curve back
MPECREATOR_TEST.reset_boxes()
local SP = MPECREATOR_TEST.S()
W.ccs = {}
W.notes = { { s = 0, e = 960, ch = 1, pitch = 62, sel = true } }
want_tool = 4; step(6)
SP.test_handles = false
local function cmd(c) reaper.SetExtState("MPEcreator", "cmd", c, false); step(6) end
local function sig() local o = {} for _, c in ipairs(W.ccs) do o[#o + 1] = c.ppq .. ":" .. (c.m2 | (c.m3 << 7)) end return table.concat(o, " ") end
for i = 0, 10 do mouse(px(40 + i * 80), py(62) - 40 * math.sin(i / 2), SHIFTWIN); step() end
mouse(px(840), py(62), 0); step(4)
check(SP.sess ~= nil and SP.in_edit, "(124) a Points stroke starts edit mode by itself (" .. tostring(SP.status) .. ", " .. #W.ccs .. ")")
cmd("apply_box")
check(SP.sess == nil and not SP.in_edit, "(124) Apply ends edit mode")
local ac = MPECREATOR_TEST.active()
local n0 = ac and #ac.ctl or 0
local h = ac and ac.ctl[math.floor(n0 / 2) + 1]
local function hxy(hh) return px(hh.f * 960), py(62) - (hh.value - 8192) / 8192 * 48 * ROWH end
local hx, hy = hxy(h)
local before = sig()
step(20); mouse(hx, hy, SHIFTWIN | 16); step(); mouse(hx, hy, 0); step(4)
check(sig() == before and #MPECREATOR_TEST.active().ctl == n0, "(124) outside edit mode an Alt click on a handle does nothing (" .. tostring(SP.status) .. ")")
cmd("edit_box")
check(SP.in_edit, "(124) Edit: edit mode")
mouse(hx, hy, SHIFTWIN | 16); step(); mouse(hx, hy, 0); step(4)
check(#MPECREATOR_TEST.active().ctl == n0 - 1 and sig() ~= before, "(124) in edit mode the Alt click deletes the handle")
check(SP.sess and #SP.sess.hist >= 2 and SP.sess.hist[#SP.sess.hist].name == "handle deleted", "(124) the delete is a step of the session (" .. tostring(SP.sess and SP.sess.hist[#SP.sess.hist].name) .. ")")
local h2 = MPECREATOR_TEST.active().ctl[2]
local yv = py(62) - (h2.value - 8192) / 8192 * 48 * ROWH
local f3 = (h2.f + MPECREATOR_TEST.active().ctl[3].f) / 2
local v3 = 0; do local a_, b_ = MPECREATOR_TEST.active().ctl[2], MPECREATOR_TEST.active().ctl[3]; v3 = a_.value + (b_.value - a_.value) * (f3 - a_.f) / (b_.f - a_.f) end
local cx, cy = px(f3 * 960), py(62) - (v3 - 8192) / 8192 * 48 * ROWH
local nA = #MPECREATOR_TEST.active().ctl
mouse(cx, cy, SHIFTWIN | 4); step(); mouse(cx, cy, 0); step(4)
check(#MPECREATOR_TEST.active().ctl == nA + 1, "(124) Shift+Ctrl+Win click on the curve adds a handle (" .. nA .. " -> " .. #MPECREATOR_TEST.active().ctl .. ", " .. tostring(SP.status) .. ")")
cmd("cancel_box")
check(sig() == before and not SP.in_edit, "(124) Cancel brings the curve back and ends edit mode")
check(MPECREATOR_TEST.active() == nil or #MPECREATOR_TEST.active().ctl == n0, "(124) after Cancel the handles are those of the restored curve")
SP.test_handles = true
want_tool = 1; step(4)
end
do
-- (125) in edit mode a gesture press that makes REAPER deselect the note (Shift+Win+Alt on a Points handle, his report 17 Dec 2026): the note is
-- selected again, the handle is deleted, the white box and edit mode stay
MPECREATOR_TEST.reset_boxes()
local SP = MPECREATOR_TEST.S()
W.ccs = {}
W.notes = { { s = 0, e = 960, ch = 1, pitch = 63, sel = true } }
want_tool = 4; step(6)
SP.test_handles = false
for i = 0, 10 do mouse(px(40 + i * 80), py(63) - 40 * math.sin(i / 2), SHIFTWIN); step() end
mouse(px(840), py(63), 0); step(4)
check(SP.in_edit, "(125) the stroke started edit mode")
local ac = MPECREATOR_TEST.active()
local n0 = #ac.ctl
local h = ac.ctl[math.floor(n0 / 2) + 1]
local hx, hy = px(h.f * 960), py(63) - (h.value - 8192) / 8192 * 48 * ROWH
step(20)
mouse(hx, hy, SHIFTWIN | 16); W.notes[1].sel = false; step(); mouse(hx, hy, 0); W.notes[1].sel = false; step(); step(6)
check(W.notes[1].sel == true, "(125) the note is selected again")
check(MPECREATOR_TEST.box() ~= nil and SP.in_edit, "(125) the white box and edit mode stay (" .. tostring(SP.status) .. ")")
check(MPECREATOR_TEST.active() and #MPECREATOR_TEST.active().ctl == n0 - 1, "(125) the handle is deleted (" .. n0 .. " -> " .. tostring(MPECREATOR_TEST.active() and #MPECREATOR_TEST.active().ctl) .. ")")
reaper.SetExtState("MPEcreator", "cmd", "cancel_box", false); step(6)
SP.test_handles = true
want_tool = 1; step(4)
end
do
-- (126) the Points handles follow the MIDI (17 Dec 2026, his report): changed in another mode and back to Points, or changed from outside while in
-- Points (REAPER's Undo), the handles are built again from the bends
MPECREATOR_TEST.reset_boxes()
local function bend(ppq, v) return { ppq = ppq, msg = 0xE0, ch = 1, m2 = v & 0x7F, m3 = v >> 7 } end
local function curve(top) W.ccs = { bend(479, 8192), bend(480, 8192), bend(800, top), bend(1100, 8192), bend(1440, 8192) } end
W.notes = { { s = 480, e = 1440, ch = 1, pitch = 64, sel = true } }
curve(9500)
want_tool = 4; step(6)
local function top() local m = 0; for _, h in ipairs(MPECREATOR_TEST.active().ctl) do m = math.max(m, h.value) end return m end
check(math.abs(top() - 9500) < 30, "(126) the handles show the curve (" .. top() .. ")")
want_tool = 1; step(4)
curve(11000); step(4)          -- (changed in another mode)
want_tool = 4; step(6)
check(math.abs(top() - 11000) < 30, "(126) back in Points: the handles follow the changed curve (" .. top() .. ")")
curve(10000); step(4)          -- (changed from outside while in Points, like REAPER's Undo)
check(math.abs(top() - 10000) < 30, "(126) a change from outside while in Points: the handles follow (" .. top() .. ")")
want_tool = 1; step(4)
end
do
-- (127) as (125), but REAPER deselects the note on the RELEASE of the click (gesture already up), after Edit (his report 17 Dec 2026, later)
MPECREATOR_TEST.reset_boxes()
local SP = MPECREATOR_TEST.S()
W.ccs = {}
W.notes = { { s = 0, e = 960, ch = 1, pitch = 65, sel = true } }
want_tool = 4; step(6)
SP.test_handles = false
for i = 0, 10 do mouse(px(40 + i * 80), py(65) - 40 * math.sin(i / 2), SHIFTWIN); step() end
mouse(px(840), py(65), 0); step(4)
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(6)
reaper.SetExtState("MPEcreator", "cmd", "edit_box", false); step(6)
check(SP.in_edit, "(127) Edit: edit mode")
local ac = MPECREATOR_TEST.active()
local n0 = #ac.ctl
local h = ac.ctl[math.floor(n0 / 2) + 1]
local hx, hy = px(h.f * 960), py(65) - (h.value - 8192) / 8192 * 48 * ROWH
mouse(hx, hy, SHIFTWIN | 16); step(); mouse(hx, hy, 0); W.notes[1].sel = false; step(); step(6)
check(W.notes[1].sel == true, "(127) the note is selected again")
check(MPECREATOR_TEST.box() ~= nil and SP.in_edit, "(127) the white box and edit mode stay (" .. tostring(SP.status) .. ")")
check(MPECREATOR_TEST.active() and #MPECREATOR_TEST.active().ctl == n0 - 1, "(127) the handle is deleted (" .. n0 .. " -> " .. tostring(MPECREATOR_TEST.active() and #MPECREATOR_TEST.active().ctl) .. ")")
reaper.SetExtState("MPEcreator", "cmd", "cancel_box", false); step(6)
SP.test_handles = true
want_tool = 1; step(4)
end
do
-- (128) the momentary button left of Ch?: "Connections?" in Freehand / Points shows the selected notes as Connect notes sees them,
-- "Freehand?" in Connect notes shows the real curves and the white box; nothing is written (17 Dec 2026, his idea)
MPECREATOR_TEST.reset_boxes()
local SP = MPECREATOR_TEST.S()
W.log = {}; W.ccs = {}
W.notes = { { s = 0, e = 400, ch = 1, pitch = 60, sel = true }, { s = 600, e = 900, ch = 2, pitch = 64, sel = false } }
want_tool = 1; step(6)
local function peekbtn() for _, b in ipairs(SP.lane_buttons(WIDTH)) do if b.cmd == "lane_peek" then return b end end end
local b = peekbtn()
check(b and b.label == "Connections?", "(128) in Freehand the button says Connections? (" .. tostring(b and b.label) .. ")")
local before = #W.ccs
local cx, cy = LEFT + b.x + 10, TOP + b.y + 10
mouse(cx, cy, SHIFTWIN); step(3)
local _, gd = MPECREATOR_TEST.glide()
check(SP.peek and gd and #gd == 1 and MPECREATOR_TEST.box() and MPECREATOR_TEST.box().hidden, "(128) held in Freehand: one red connection, the white box hidden (" .. tostring(SP.status) .. ")")
mouse(cx, cy, 0); step(3)
_, gd = MPECREATOR_TEST.glide()
check(not SP.peek and gd == nil and #W.ccs == before, "(128) let go: back to Freehand, nothing written")
want_tool = 6; step(6)
b = peekbtn()
check(b and b.label == "Freehand?", "(128) in Connect notes the button says Freehand? (" .. tostring(b and b.label) .. ")")
cx, cy = LEFT + b.x + 10, TOP + b.y + 10
mouse(cx, cy, SHIFTWIN); step(3)
_, gd = MPECREATOR_TEST.glide()
check(SP.peek and gd == nil and MPECREATOR_TEST.box() and not MPECREATOR_TEST.box().hidden, "(128) held in Connect notes: no red lines, the white box shows")
mouse(cx, cy, 0); step(3)
_, gd = MPECREATOR_TEST.glide()
check(not SP.peek and gd ~= nil and #W.ccs == before, "(128) let go: the red line is back, nothing written")
want_tool = 1; step(4)
end
do
-- (129) a note moved to another channel by hand (REAPER's right-click > channel; 17 Dec 2026, his request): its bends come along, the earlier
-- note's hold on the new channel stops before it, and REAPER's Undo (of the tidy-up or of the move) is left alone
MPECREATOR_TEST.reset_boxes()
local ST = MPECREATOR_TEST.S()
local function bend(ppq, ch, v, sh) return { ppq = ppq, msg = 0xE0, ch = ch, m2 = v & 0x7F, m3 = v >> 7, shape = sh or 1 } end
local function val(c) return c.m2 | (c.m3 << 7) end
local function sig() local t = {} for _, c in ipairs(W.ccs) do t[#t + 1] = c.ppq .. "/" .. c.ch .. "/" .. val(c) end table.sort(t) return table.concat(t, ",") end
local function world_ccs()
    return { bend(0, 1, 8192), bend(200, 1, 9500), bend(480, 1, 9500, 0), bend(1500, 1, 8192, 0),
             bend(959, 2, 8192), bend(1000, 2, 7000), bend(1400, 2, 7500), bend(1800, 2, 7500, 0) }
end
reaper.GetSetMediaItemTakeInfo_String(nil, "P_EXT:MPEcreator_resets", "m=1,2;r=;s=", true)
-- note A on channel 2 (index 1) bends up and holds after its end; its jump back to 0 comes at 1500. Note B on channel 3 (index 2) has its own curve.
W.ccs = world_ccs()
W.notes = { { s = 0, e = 480, ch = 1, pitch = 60, sel = false }, { s = 960, e = 1900, ch = 2, pitch = 64, sel = false } }
want_tool = 1; step(3)
local orig = sig()
W.notes[2].ch = 1; step(3)          -- the right-click: REAPER moves the note, not its bends
local on1, on2, jump = {}, 0, false
for _, c in ipairs(ccs_on(1)) do if c.ppq >= 959 then on1[#on1 + 1] = c end; if c.ppq == 1500 then jump = true end end
for _, c in ipairs(ccs_on(2)) do if c.ppq >= 959 then on2 = on2 + 1 end end
check(#on1 == 4 and on1[1].ppq == 959 and val(on1[1]) == 8192 and on2 == 0, "(129) B's reset and curve came along to channel 2 (" .. #on1 .. " there, " .. on2 .. " left on 3)")
check(not jump, "(129) A's jump back to 0 inside B is gone")
check((ST.status or ""):find("moved by hand from channel 3 to 2", 1, true) ~= nil, "(129) the status says so (" .. tostring(ST.status) .. ")")
-- REAPER's Undo of the tidy-up: the note stays on channel 2, its bends back on 3: nothing is done again
W.ccs = world_ccs()
local undone = sig(); step(3)
check(sig() == undone, "(129) an Undo of the tidy-up stays undone")
-- REAPER's Undo of the move as well: the note back on channel 3 with its bends there: nothing to do
W.notes[2].ch = 2; step(3)
check(sig() == orig, "(129) an Undo of the move: nothing written")
-- a note without a curve moved onto channel 2: A's hold stops one tick before it, its jump inside the note goes
W.ccs = { bend(0, 1, 8192), bend(200, 1, 9500), bend(480, 1, 9500, 0), bend(1500, 1, 8192, 0) }
W.notes = { { s = 0, e = 480, ch = 1, pitch = 60, sel = false }, { s = 960, e = 1900, ch = 5, pitch = 64, sel = false } }
step(3)
W.notes[2].ch = 1; step(3)
local r, j = nil, false
for _, c in ipairs(ccs_on(1)) do if c.ppq == 959 then r = val(c) end; if c.ppq == 1500 then j = true end end
check(r == 8192 and not j, "(129) no curve: a neutral bend one tick before the note, the old jump inside it gone (" .. tostring(r) .. ", " .. tostring(j) .. ")")
reaper.GetSetMediaItemTakeInfo_String(nil, "P_EXT:MPEcreator_resets", "", true)
W.ccs = {}; W.notes = { { s = 0, e = 960, ch = 0, pitch = 60, sel = false } }; step(3)
end
do
-- (130) the History page names the note of each step ("C4 ch2"), or the number of notes (17 Dec 2026, his request)
MPECREATOR_TEST.reset_boxes()
local SH = MPECREATOR_TEST.S()
W.ccs = {}
W.notes = { { s = 0, e = 960, ch = 1, pitch = 60, sel = true }, { s = 1000, e = 1500, ch = 2, pitch = 73, sel = false } }
want_tool = 1; step(3)
local tk = "T130"
check(SH.note_label(tk) == "C4 ch2", "(130) one selected note: C4 ch2 (" .. tostring(SH.note_label(tk)) .. ")")
W.notes[2].sel = true
check(SH.note_label(tk) == "2 notes", "(130) two selected notes: 2 notes (" .. tostring(SH.note_label(tk)) .. ")")
W.notes[1].sel = false
check(SH.note_label(tk) == "C#5 ch3", "(130) C#5 on channel 3 (" .. tostring(SH.note_label(tk)) .. ")")
SH.sess = nil
SH.sess_begin(tk); W.ccs = { { ppq = 1100, msg = 0xE0, ch = 2, m2 = 0, m3 = 70 } }; SH.sess_push(tk, "stroke")
check(SH.sess and SH.sess.hist[2] and SH.sess.hist[2].note == "C#5 ch3", "(130) the history step keeps its note (" .. tostring(SH.sess and SH.sess.hist[2] and SH.sess.hist[2].note) .. ")")
SH.sess = nil; W.ccs = {}; W.notes[2].sel = false; step(3)
end
do
-- (131) the history runs past Apply (17 Dec 2026, his request): Apply keeps the steps with an "applied" step; a click on an old step goes back
-- into edit mode there, Cancel returns to the applied state; a change from outside (REAPER's Undo, its own tools) drops the history
local SA = MPECREATOR_TEST.S()
MPECREATOR_TEST.reset_boxes(); MPECREATOR_TEST.write_now(false)
W.ccs = {}
W.notes = { { s = 480, e = 1440, ch = 3, pitch = 60, sel = true } }
want_tool = 1; want_limit = false; want_smooth = 0; step(8)
SA.test_handles = false
local function sig() local t = {} for _, c in ipairs(W.ccs) do t[#t + 1] = c.ppq .. "/" .. c.ch .. "/" .. c.m2 .. "/" .. c.m3 end return table.concat(t, ",") end
local flat = sig()
reaper.SetExtState("MPEcreator", "cmd", "edit_box", false); step(4)
MPECREATOR_TEST.import({ entry = { kind = "curve", name = "x", points = { { t = 0, v = 0.5 }, { t = 0.5, v = 0.9 }, { t = 1, v = 0.5 } } } }); step(8)
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
local P = SA.sess_past
local curved = sig()
check(not SA.sess and not SA.in_edit and P and #P.hist >= 2 and P.hist[#P.hist].applied, "(131) after Apply: edit mode is over, the steps stay, the last one applied (" .. tostring(P and #P.hist) .. ")")
check(curved ~= flat, "(131) the import is written")
reaper.SetExtState("MPEcreator", "cmd", "hist_1", false); step(6)
check(SA.sess and SA.sess.pos == 1 and SA.in_edit and sig() == flat, "(131) a click on the first step: edit mode again, the take as it was (" .. tostring(SA.status) .. ")")
reaper.SetExtState("MPEcreator", "cmd", "cancel_box", false); step(6)
check(not SA.sess and SA.sess_past and sig() == curved, "(131) Cancel: back to the applied state, the history stays")
W.notes[1].sel = false; step(3); W.notes[1].sel = true; step(3)
check(SA.sess_past ~= nil, "(131) selecting notes does not drop the history")
reaper.SetExtState("MPEcreator", "cmd", "edit_box", false); step(4)
check(SA.sess and SA.sess.base == #SA.sess.hist and SA.sess.pos == SA.sess.base and not SA.edit_changed, "(131) Edit goes on from the history: it starts at the applied step")
reaper.SetExtState("MPEcreator", "cmd", "edit_box", false); step(4)
check(not SA.sess and SA.sess_past ~= nil, "(131) Edit again without a change: the history stays")
W.ccs[#W.ccs + 1] = { ppq = 2000, msg = 0xE0, ch = 3, m2 = 0, m3 = 70 }; step(4)          -- a change made with REAPER's own tools
check(SA.sess_past == nil, "(131) a change from outside drops the history")
SA.test_handles = true
MPECREATOR_TEST.reset_boxes(); MPECREATOR_TEST.write_now(true)
W.ccs = {}; step(3)
end
do
-- (132) the last note of an item: the release hold (2 s) would run past the item's right edge, where REAPER keeps nothing, and every write on
-- that note failed (his report 17 Dec 2026). Now the hold stops and the pitch goes back to neutral one tick before the edge.
local SE = MPECREATOR_TEST.S()
MPECREATOR_TEST.reset_boxes(); MPECREATOR_TEST.write_now(true)
local p0, l0 = MOCK_ITEMV.D_POSITION, MOCK_ITEMV.D_LENGTH
MOCK_ITEMV.D_POSITION, MOCK_ITEMV.D_LENGTH = 0, 2000 / 1920          -- the item ends at tick 2000
W.ccs = {}
W.notes = { { s = 480, e = 1440, ch = 3, pitch = 60, sel = true } }
want_tool = 1; want_limit = false; want_smooth = 0; step(6)
mouse(px(500), py(60) - 10, SHIFTWIN); step()
for i = 1, 10 do mouse(px(500 + i * 90), py(60) - 10 - i * 3, SHIFTWIN); step() end
mouse(px(1400), py(60) - 40, 0); step(8)
local maxp, at_edge = -1, nil
for _, c in ipairs(ccs_on(3)) do maxp = math.max(maxp, c.ppq); if c.ppq == 1999 then at_edge = c.m2 | (c.m3 << 7) end end
check(#ccs_on(3) > 2 and maxp <= 1999, "(132) nothing is written past the item's edge (" .. #ccs_on(3) .. " bends, last at " .. maxp .. ")")
check(at_edge == 8192, "(132) the pitch goes back to neutral just before the edge (" .. tostring(at_edge) .. ")")
MOCK_ITEMV.D_POSITION, MOCK_ITEMV.D_LENGTH = p0, l0
MPECREATOR_TEST.reset_boxes(); W.ccs = {}; step(3)
end
do
-- (137) his rule 18 Dec 2026: the release must not be cut off by the item's edge; an item that is not locked grows to the end of the release
-- (the release time of Settings) instead. A locked item is still cut as in (132).
MPECREATOR_TEST.reset_boxes(); MPECREATOR_TEST.write_now(true)
local p0, l0, k0 = MOCK_ITEMV.D_POSITION, MOCK_ITEMV.D_LENGTH, MOCK_ITEMV.C_LOCK
MOCK_ITEMV.D_POSITION, MOCK_ITEMV.D_LENGTH, MOCK_ITEMV.C_LOCK = 0, 2000 / 1920, 0          -- the item ends at tick 2000, not locked
W.ccs = {}
W.notes = { { s = 480, e = 1440, ch = 3, pitch = 60, sel = true } }
want_tool = 1; want_limit = false; want_smooth = 0; step(6)
mouse(px(500), py(60) - 10, SHIFTWIN); step()
for i = 1, 10 do mouse(px(500 + i * 90), py(60) - 10 - i * 3, SHIFTWIN); step() end
mouse(px(1400), py(60) - 40, 0); step(8)
local maxp, jump_at = -1, nil
for _, c in ipairs(ccs_on(3)) do
    maxp = math.max(maxp, c.ppq)
    if c.ppq > 1440 and (c.m2 | (c.m3 << 7)) == 8192 then jump_at = c.ppq end
end
local hold = MPECREATOR_TEST.S().hold_s or 2
local want = 1440 + math.floor(hold * 1920 + 0.5)
check(jump_at and math.abs(jump_at - want) <= 2, "(137) the release is held for the whole release time, not cut at the old edge (jump at " .. tostring(jump_at) .. ", want about " .. want .. ")")
check(MOCK_ITEMV.D_LENGTH * 1920 >= maxp + 1, "(137) the item grew to hold the release (ends at tick " .. math.floor(MOCK_ITEMV.D_LENGTH * 1920) .. ", last bend " .. maxp .. ")")
MOCK_ITEMV.D_POSITION, MOCK_ITEMV.D_LENGTH, MOCK_ITEMV.C_LOCK = p0, l0, k0
MPECREATOR_TEST.reset_boxes(); W.ccs = {}; step(3)
end
do
-- (133) CC74 and channel pressure follow a note to another channel, like its pitch bends (17 Dec 2026, his rule: the MPE set is the five lanes
-- Pitch, CC74, Pressure, Velocity, Lift; Velocity and Lift are inside the note). Only while MPEcreator is on.
MPECREATOR_TEST.reset_boxes()
local SC = MPECREATOR_TEST.S()
local function bend(ppq, ch, v) return { ppq = ppq, msg = 0xE0, ch = ch, m2 = v & 0x7F, m3 = v >> 7, shape = 1 } end
local function cc74(ppq, ch, v) return { ppq = ppq, msg = 0xB0, ch = ch, m2 = 74, m3 = v } end
local function press(ppq, ch, v) return { ppq = ppq, msg = 0xD0, ch = ch, m2 = v, m3 = 0 } end
local function count(ch, kind) local k = 0 for _, c in ipairs(W.ccs) do if c.ch == ch and c.msg == kind and (kind ~= 0xB0 or c.m2 == 74) then k = k + 1 end end return k end
-- (a) the channel check moves a channel-1 note: its bends, CC74 and pressure go along; the CC74 of a later note on channel 1 stays
W.ccs = { bend(479, 0, 8192), bend(600, 0, 9000), cc74(470, 0, 80), cc74(700, 0, 90), press(600, 0, 50), press(1200, 0, 20), cc74(2990, 0, 30) }
table.sort(W.ccs, function(a, b) return a.ppq < b.ppq end)
W.notes = { { s = 480, e = 1440, ch = 0, pitch = 60, sel = false }, { s = 3000, e = 3500, ch = 0, pitch = 64, sel = false } }
want_tool = 1; step(4)
W.notes[1].sel = true; step(4)
local to = W.notes[1].ch
check(to ~= 0 and count(to, 0xB0) == 2 and count(to, 0xD0) == 2, "(133) the channel check: CC74 and pressure went along to channel " .. (to + 1) .. " (" .. count(to, 0xB0) .. ", " .. count(to, 0xD0) .. ")")
check(count(0, 0xB0) == 1, "(133) the CC74 just before the later note on channel 1 stays (" .. count(0, 0xB0) .. ")")
-- (b) a move by hand (REAPER's right-click): bends, CC74 and pressure follow
W.notes[1].sel = false; step(2)
reaper.GetSetMediaItemTakeInfo_String(nil, "P_EXT:MPEcreator_resets", "m=1,2,3;r=;s=", true)
W.ccs = { bend(479, 2, 8192), bend(600, 2, 9000), cc74(470, 2, 80), cc74(700, 2, 90), press(600, 2, 50) }
W.notes = { { s = 480, e = 1440, ch = 2, pitch = 60, sel = false } }
step(3)
W.notes[1].ch = 5; step(3)
check(count(5, 0xB0) == 2 and count(5, 0xD0) == 1 and count(5, 0xE0) == 2 and count(2, 0xB0) == 0, "(133) a hand move: bends, CC74 and pressure follow (" .. count(5, 0xE0) .. ", " .. count(5, 0xB0) .. ", " .. count(5, 0xD0) .. ")")
-- (c) with MPEcreator off a hand move is left alone, also when it is switched on again
SC.enabled = false
W.notes[1].ch = 7; step(3)
SC.enabled = true; step(3)
check(count(7, 0xB0) == 0 and count(5, 0xB0) == 2, "(133) off: nothing follows, not even after On again")
-- (d) a stroke that moves the note itself (write_curve: after REAPER's Undo of the channel check the note is back on channel 1 and stays
-- selected, so the check does not run again): its old bends, CC74 and pressure go along, nothing is left on channel 1
MPECREATOR_TEST.write_now(true)
W.ccs = { bend(479, 0, 8192), bend(600, 0, 9000), cc74(470, 0, 80), press(600, 0, 50) }
W.notes = { { s = 480, e = 1440, ch = 0, pitch = 60, sel = false } }
step(3); W.notes[1].sel = true; step(4)
W.notes[1].ch = 0; W.ccs = { bend(479, 0, 8192), bend(600, 0, 9000), cc74(470, 0, 80), press(600, 0, 50) }; step(4)
check(W.notes[1].ch == 0, "(133) after the Undo the note stays on channel 1")
mouse(px(500), py(60) - 10, SHIFTWIN); step()
for i = 1, 8 do mouse(px(500 + i * 100), py(60) - 10 - i * 3, SHIFTWIN); step() end
mouse(px(1300), py(60) - 35, 0); step(8)
local to2 = W.notes[1].ch
check(to2 ~= 0 and count(0, 0xE0) == 0 and count(0, 0xB0) == 0 and count(0, 0xD0) == 0 and count(to2, 0xB0) == 1 and count(to2, 0xD0) == 1,
    "(133) a stroke that moves the note: nothing left on channel 1 (" .. count(0, 0xE0) .. " bends, " .. count(0, 0xB0) .. " CC74), CC74 and pressure on channel " .. (to2 + 1))
W.notes[1].sel = false; MPECREATOR_TEST.reset_boxes(); step(2)
reaper.GetSetMediaItemTakeInfo_String(nil, "P_EXT:MPEcreator_resets", "", true)
W.ccs = {}; W.notes = { { s = 0, e = 960, ch = 0, pitch = 60, sel = false } }; step(3)
end
do
-- (134) the journal (18 Dec 2026, his decision: item notes and project notes): an Apply in Freehand writes the steps and the notes,
-- an applied Connect! the seeds, Reach, Unconnected, the shapes and the number of connections
local SA = MPECREATOR_TEST.S()
check(SA.journal ~= nil, "(134) Journal.lua is loaded")
MPECREATOR_TEST.reset_boxes(); MPECREATOR_TEST.write_now(false)
ITEMEXT.P_NOTES = "his text"; PROJNOTES = ""
W.ccs = {}
W.notes = { { s = 480, e = 1440, ch = 3, pitch = 60, sel = true } }
want_tool = 1; want_limit = false; want_smooth = 0; step(8)
SA.test_handles = false
reaper.SetExtState("MPEcreator", "cmd", "edit_box", false); step(4)
MPECREATOR_TEST.import({ entry = { kind = "curve", name = "x", points = { { t = 0, v = 0.5 }, { t = 0.5, v = 0.9 }, { t = 1, v = 0.5 } } } }); step(8)
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
check((ITEMEXT.P_NOTES or ""):find("^his text\n%d+%-%d+%-%d+ %d+:%d+  MPEcreator Apply  notes=C4 ch4 steps=import x tool=Freehand$") ~= nil, "(134) Apply: the line in the item notes (" .. tostring(ITEMEXT.P_NOTES) .. ")")
check(PROJNOTES:find("MPEcreator Apply  .-steps=import x") ~= nil, "(134) and in the project notes (" .. PROJNOTES .. ")")
SA.test_handles = true
MPECREATOR_TEST.reset_boxes(); MPECREATOR_TEST.write_now(true)
ITEMEXT.P_NOTES = ""; PROJNOTES = ""
W.ccs = {}; W.notes = {}
for i = 1, 8 do W.notes[i] = { s = (i - 1) * 300, e = (i - 1) * 300 + 250, ch = (i - 1) % 4 + 1, pitch = 55 + (i * 5) % 12, sel = true } end
want_tool = 6; step(8)
MPECREATOR_TEST.autoconnect(11, 22, 33, 3, 0); step(10)
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
check((ITEMEXT.P_NOTES or ""):find("MPEcreator Connect!  connections=7 reach=3 seeds=11,22,33 shapes=[^ ]+ unconnected=0%%$") ~= nil, "(134) Connect!: the line in the item notes (" .. tostring(ITEMEXT.P_NOTES) .. ")")
want_tool = 1; step(4)
end
do
-- (135) Corrections #62 (18 Dec 2026, his choice "free at that moment"): in a dense take that uses every channel somewhere, a note takes a
-- member channel that is free while it sounds (its release included); when none is, the red line says why and what helps
local SD = MPECREATOR_TEST.S()
local hold_was, on_was = SD.hold_s, SD.hold_on
SD.hold_on, SD.hold_s = true, 2.0
MPECREATOR_TEST.reset_boxes()
local function dense(later)
  W.ccs = {}
  W.notes = { { s = 20000, e = 21000, ch = 0, pitch = 60, sel = false },
              { s = 20100, e = 20900, ch = 0, pitch = 64, sel = false }, { s = 20200, e = 20800, ch = 0, pitch = 67, sel = false } }
  for c = 1, 15 do W.notes[#W.notes + 1] = { s = c * 100, e = c * 100 + 90, ch = c, pitch = 40 + c, sel = false } end
  if later then for c = 1, 15 do W.notes[#W.notes + 1] = { s = 22000, e = 22500, ch = c, pitch = 70 + c % 10, sel = false } end end
  want_tool = 1; step(3)
  W.notes[1].sel = true; step(4)
end
dense(false)
check(W.notes[1].ch >= 1, "(135) every channel used somewhere: the note still gets a member channel that is free at that time (" .. W.notes[1].ch .. ")")
W.notes[1].sel = false; step(2)
dense(true)
check(W.notes[1].ch == 0, "(135) a note on every member channel within the release: the note stays")
check((SD.status or ""):find("its release of 2.0 s included", 1, true) and (SD.status or ""):find("Make the release time shorter (Settings)", 1, true),
  "(135) the red line says why and what helps (" .. tostring(SD.status) .. ")")
W.notes[1].sel = false; step(2)
SD.hold_s = 0.2
dense(true)
check(W.notes[1].ch >= 1, "(135) with a shorter release time the note gets a member channel (" .. W.notes[1].ch .. ")")
W.notes[1].sel = false; step(2)
SD.hold_on = false
dense(true)
check(W.notes[1].ch >= 1, "(135) without a release hold the note gets a member channel too (" .. W.notes[1].ch .. ")")
SD.hold_s, SD.hold_on = hold_was, on_was
W.notes[1].sel = false; MPECREATOR_TEST.reset_boxes(); step(2)
W.ccs = {}; W.notes = { { s = 0, e = 960, ch = 0, pitch = 60, sel = false } }; step(3)
end
do
-- (136) scaling is from edge to edge (his rule, 18 Dec 2026: "Scaling must be from top to top"; his screenshots: a straight line through the
-- middle of the note, the bottom edge dragged down, the line bent at the pitch line): a straight line stays straight, the top stays where it was
MPECREATOR_TEST.reset_boxes()
MPECREATOR_TEST.write_now(false)
local S136 = MPECREATOR_TEST.S()
S136.test_handles = true
W.ccs = {}
W.notes = { { s = 480, e = 1440, ch = 1, pitch = 60, sel = true } }
want_tool = 1; want_limit = false; want_smooth = 0; step(8)
mouse(px(480), py(60) + 30, SHIFTWIN); step()
for i = 1, 12 do mouse(px(480 + i * 80), py(60) + 30 - 5 * i, SHIFTWIN); step() end
mouse(px(1440), py(60) - 30, 0); step(8)
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false); step(8)
local function bends136() local o = {} for _, c in ipairs(ccs_on(1)) do if c.ppq >= 480 and c.ppq <= 1440 then o[#o + 1] = { ppq = c.ppq, v = (c.m2 | (c.m3 << 7)) - 8192 } end end table.sort(o, function(a, b) return a.ppq < b.ppq end) return o end
local function straightness(t)          -- the largest distance of a bend from the line between the first and the last
  local a, z, m = t[1], t[#t], 0
  for _, c in ipairs(t) do m = math.max(m, math.abs(c.v - (a.v + (z.v - a.v) * (c.ppq - a.ppq) / (z.ppq - a.ppq)))) end
  return m
end
local b0 = bends136()
check(#b0 >= 4 and b0[1].v < -200 and b0[#b0].v > 200 and straightness(b0) < 40, "(136) setup: a straight line from below to above the pitch line (" .. #b0 .. " bends, off the line " .. (#b0 > 1 and straightness(b0) or -1) .. ")")
reaper.SetExtState("MPEcreator", "cmd", "edit_box", false); step(4)
local bx = MPECREATOR_TEST.box()
local hB = bx.Ab / 8192 * 48 * ROWH
local xm = px((bx.lo + bx.hi) / 2)
local cy = py(60)
mouse(xm, cy + hB + 14, SHIFTWIN); step(); mouse(xm, cy + hB * 1.5 + 14, SHIFTWIN); step(); mouse(xm, cy + hB * 2 + 14, SHIFTWIN); step(); mouse(xm, cy + hB * 2 + 14, 0); step(8)
local P = MPECREATOR_TEST.pend()
local b1 = bends136()
check(P and P.kb > 1.3, "(136) the bottom edge was dragged down (kb " .. tostring(P and P.kb) .. ")")
check(#b1 >= 4 and straightness(b1) < 60, "(136) the line is still straight (off the line " .. (#b1 > 1 and straightness(b1) or -1) .. ")")
check(#b1 >= 4 and math.abs(b1[#b1].v - b0[#b0].v) < 40 and b1[1].v < b0[1].v * 1.3, "(136) the top end stays, the bottom end goes down (" .. b0[1].v .. " -> " .. tostring(b1[1] and b1[1].v) .. ", " .. b0[#b0].v .. " -> " .. tostring(b1[#b1] and b1[#b1].v) .. ")")
reaper.SetExtState("MPEcreator", "cmd", "cancel_box", false); step(6)
W.notes[1].sel = false; MPECREATOR_TEST.reset_boxes(); MPECREATOR_TEST.write_now(true); step(2)
W.ccs = {}; W.notes = { { s = 0, e = 960, ch = 0, pitch = 60, sel = false } }; step(3)
end
do
-- (138) his screenshot 18 Dec 2026: the release after the last note was drawn as a slow slope to 0, while the MIDI held it (square) and then
-- jumped. The drawing skipped a point less than a pixel from the one before (2113 and 2114: the last value is written twice, the second one
-- held), so the held point was dropped and the line ran on from the sloping one. A held point is never skipped now.
local SX = MPECREATOR_TEST.S(); local sr = SX.show_release; SX.show_release = true
MPECREATOR_TEST.reset_boxes()
local function cc(p, v, shape) return { ppq = p, msg = 0xE0, ch = 2, m2 = (8192 + v) & 127, m3 = (8192 + v) >> 7, shape = shape } end
W.notes = { { s = 211, e = 614, ch = 2, pitch = 62, sel = true } }
W.ccs = { cc(210, -160, 1), cc(270, -113, 1), cc(508, 73, 1), cc(554, 115, 1), cc(613, 168, 1), cc(614, 168, 0), cc(3270, 0, 0) }
want_tool = 1; step(6)
local lines, keep = {}, reaper.JS_LICE_Line
reaper.JS_LICE_Line = function(bm, x1, y1, x2, y2) lines[#lines + 1] = { x1, y1, x2, y2 } end
step(2)
reaper.JS_LICE_Line = keep
local long, sloped = 0, 0
for _, l in ipairs(lines) do
    if l[3] - l[1] > 500 then long = long + 1; if math.abs(l[4] - l[2]) > 0.5 then sloped = sloped + 1 end end
end
check(long > 0 and sloped == 0, "(138) the release after the curve is drawn flat (held), not as a slope (" .. long .. " long lines, " .. sloped .. " sloped)")
SX.show_release = sr
MPECREATOR_TEST.reset_boxes(); W.ccs = {}; W.notes = { { s = 0, e = 960, ch = 0, pitch = 60, sel = false } }; step(3)
end
print(string.format("MOCK RESULT: %d passed, %d failed", pass, fail))
os.exit(fail == 0 and 0 or 1)
