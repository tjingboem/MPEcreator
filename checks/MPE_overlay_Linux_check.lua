--[[
MPE_overlay_Linux_check.lua (7 Dec 2026)

Checks whether the idea of reaper-mpe-main (curves drawn OVER REAPER's MIDI editor) can work in THIS REAPER on THIS system.
It changes nothing in your project. It only looks, and it draws a red frame with a cross over the piano roll for 6 seconds.

How to run:
  1. Open a project with a MIDI item, double-click it so the MIDI editor opens (piano roll mode), and leave the MIDI editor in front.
  2. Actions > Show action list > New action > Load ReaScript..., choose this file, and run it (run it from the Main section or the MIDI Editor section).
  3. Look at the piano roll for 6 seconds: do you see a red frame with a cross over it?
  4. Copy the text from the ReaScript console (it opens by itself) and show it to Claude. The same text is saved next to this script
     as MPE_overlay_Linux_check_result.txt.
Needs: the extension js_ReaScriptAPI (ReaPack: ReaTeam Extensions).
]]
local out = {}
local function say(s) out[#out + 1] = s end
local function try(label, fn)
    local ok, a, b, c, d, e, f = pcall(fn)
    if not ok then say(string.format("  %-44s ERROR: %s", label, tostring(a))) return nil end
    return a, b, c, d, e, f
end
local function has(fname) return reaper[fname] ~= nil end

say("== REAPER MPE overlay check ==")
say("REAPER " .. reaper.GetAppVersion() .. " on " .. reaper.GetOS())

-- 1. extensions ---------------------------------------------------------------------------------------------------------------
say("\n1. Extensions")
local js = has("JS_ReaScriptAPI_Version")
say("  js_ReaScriptAPI:      " .. (js and ("yes, version " .. tostring(reaper.JS_ReaScriptAPI_Version())) or "NOT FOUND (install it with ReaPack; nothing below works without it)"))
say("  SWS:                  " .. (has("CF_GetSWSVersion") and "yes" or "no"))
say("  ReaImGui:             " .. (has("ImGui_CreateContext") and "yes" or "no"))
for _, f in ipairs({ "JS_Window_FindChildByID", "JS_Window_ListAllChild", "JS_Window_GetClientRect", "JS_Composite", "JS_Composite_Unlink",
                     "JS_LICE_CreateBitmap", "JS_LICE_FillRect", "JS_LICE_Line", "JS_Mouse_GetState", "JS_Window_FromPoint" }) do
    say(string.format("  %-28s %s", f, has(f) and "present" or "MISSING"))
end
if not js then
    local txt = table.concat(out, "\n")
    reaper.ShowConsoleMsg(txt .. "\n")
    return
end

-- 2. the MIDI editor ----------------------------------------------------------------------------------------------------------
say("\n2. The MIDI editor")
local editor = reaper.MIDIEditor_GetActive()
if not editor then
    say("  No MIDI editor is open. Open one (double-click a MIDI item), keep it in front, and run this script again.")
    local txt = table.concat(out, "\n"); reaper.ShowConsoleMsg(txt .. "\n"); return
end
say("  MIDI editor window found: " .. tostring(editor))
local take = reaper.MIDIEditor_GetTake(editor)
say("  active take: " .. (take and "yes" or "none"))
local _, el, et, er, eb = reaper.JS_Window_GetRect(editor)
say(string.format("  editor window rectangle (screen): left %s top %s right %s bottom %s", tostring(el), tostring(et), tostring(er), tostring(eb)))

-- 3. the piano roll child window (ID 1001, as the extension expects) ---------------------------------------------------------
say("\n3. The piano roll window")
local roll = try("JS_Window_FindChildByID(editor, 1001)", function() return reaper.JS_Window_FindChildByID(editor, 1001) end)
local rl, rt, rr, rb
if roll then
    local ok, l, t, r, b = reaper.JS_Window_GetClientRect(roll)
    rl, rt, rr, rb = l, t, r, b
    say("  piano roll child (ID 1001): FOUND")
    say(string.format("  its client rectangle (screen): left %s top %s right %s bottom %s  (size %s x %s)", tostring(l), tostring(t), tostring(r), tostring(b),
        tostring(r and l and (r - l) or "?"), tostring(b and t and (b - t) or "?")))
else
    say("  piano roll child (ID 1001): NOT FOUND")
end
say("  all child windows of the editor (class / id / size):")
local cnt, list = reaper.JS_Window_ListAllChild(editor)
local n = 0
for addr in tostring(list):gmatch("[^,]+") do
    n = n + 1
    local h = reaper.JS_Window_HandleFromAddress(tonumber(addr) or addr)
    if h and n <= 40 then
        local _, cls = reaper.JS_Window_GetClassName(h, "")
        local id = reaper.JS_Window_GetLongPtr(h, "ID")
        local _, l, t, r, b = reaper.JS_Window_GetClientRect(h)
        say(string.format("    %-22s id %-8s %s x %s", tostring(cls), tostring(id), tostring(r and l and (r - l) or "?"), tostring(b and t and (b - t) or "?")))
    end
end
say("    (" .. tostring(cnt) .. " child windows in all)")

-- 4. the editor's view settings in the item chunk (the extension reads these) ---------------------------------------------------
say("\n4. The editor's zoom and scroll settings in the item (CFGEDITVIEW / CFGEDIT)")
if take then
    local item = reaper.GetMediaItemTake_Item(take)
    local ok, chunk = reaper.GetItemStateChunk(item, "", false)
    local view = chunk and chunk:match("\n(CFGEDITVIEW[^\n]*)")
    local cfg = chunk and chunk:match("\n(CFGEDIT [^\n]*)")
    say("  CFGEDITVIEW: " .. (view or "not found"))
    say("  CFGEDIT:     " .. (cfg and (cfg:sub(1, 100) .. (#cfg > 100 and " ..." or "")) or "not found"))
else
    say("  no take, skipped")
end

-- 5. the drawing test: composite a red frame over the piano roll -------------------------------------------------------------
say("\n5. Drawing over the piano roll (6 seconds)")
local bm, drawn
if roll and rl and rr and rr > rl then
    local w, h = rr - rl, rb - rt
    if w > 4000 or h > 4000 then w, h = math.min(w, 4000), math.min(h, 4000) end
    bm = try("JS_LICE_CreateBitmap", function() return reaper.JS_LICE_CreateBitmap(true, w, h) end)
    if bm then
        try("JS_LICE_FillRect (clear)", function() return reaper.JS_LICE_FillRect(bm, 0, 0, w, h, 0x00000000, 1, "COPY") end)
        local red = 0xFFFF0000
        for k = 0, 3 do   -- a 4 px frame
            reaper.JS_LICE_Line(bm, 0, k, w - 1, k, red, 1, "COPY", false); reaper.JS_LICE_Line(bm, 0, h - 1 - k, w - 1, h - 1 - k, red, 1, "COPY", false)
            reaper.JS_LICE_Line(bm, k, 0, k, h - 1, red, 1, "COPY", false); reaper.JS_LICE_Line(bm, w - 1 - k, 0, w - 1 - k, h - 1, red, 1, "COPY", false)
        end
        reaper.JS_LICE_Line(bm, 0, 0, w - 1, h - 1, red, 1, "COPY", true)
        reaper.JS_LICE_Line(bm, 0, h - 1, w - 1, 0, red, 1, "COPY", true)
        local rv = try("JS_Composite", function() return reaper.JS_Composite(roll, 0, 0, w, h, bm, 0, 0, w, h, true) end)
        say("  JS_Composite returned: " .. tostring(rv) .. "  (1 = accepted)")
        drawn = (rv ~= nil and rv ~= 0)
    end
else
    say("  skipped: no piano roll window to draw on")
end

-- the text goes out now; the overlay is removed after 6 seconds ----------------------------------------------------------------
say("\nQuestion for you: did you see a red frame with a cross over the piano roll? (yes / no / only partly / it flickered)")
local txt = table.concat(out, "\n")
reaper.ShowConsoleMsg(txt .. "\n")
local path = ({ reaper.get_action_context() })[2]
if path then
    local dir = path:match("^(.*)[/\\]") or "."
    local f = io.open(dir .. "/MPE_overlay_Linux_check_result.txt", "w")
    if f then f:write(txt, "\n"); f:close() end
end

local t0 = reaper.time_precise()
local function finish()
    if reaper.time_precise() - t0 < 6 then reaper.defer(finish) return end
    if bm and roll then
        pcall(reaper.JS_Composite_Unlink, roll, bm, true)
        pcall(reaper.JS_LICE_DestroyBitmap, bm)
    end
    reaper.ShowConsoleMsg("(overlay removed)\n")
end
if bm then reaper.defer(finish) end
