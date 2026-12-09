--[[
MPE_overlay_Linux_check2.lua (7 Dec 2026) -- part 2 of the check: can a script catch your mouse and your keys over the piano roll?

What it does for 25 seconds: it listens to the mouse over the piano roll and to the keys F, S, V, 0 and Escape, and it
tells you what arrived. While it listens, the mouse and those keys are held back from REAPER's MIDI editor (so a drag in the
piano roll does NOT select or move notes during the test). After 25 seconds, or when you close the console, everything is
released again. It changes nothing in your project.

How to run:
  1. Open a MIDI item in the MIDI editor (piano roll mode) and keep that window in front. No notes need to be selected.
  2. Run this script (Actions > New action > Load ReaScript, then run it).
  3. During the 25 seconds: (a) move the mouse over the piano roll, (b) press and hold the left button and DRAG a stroke
     (a green trail shows what the script sees; a red cross follows the position the script reads from the mouse messages),
     (c) press F, S, V, 0 and Escape once each, (d) turn the mouse wheel over the piano roll once.
  4. Copy the console text to Claude, and tell Claude what happened to your notes and to the window (did anything get
     selected, moved or split; did Escape close the MIDI editor; did the mouse wheel scroll the piano roll).
]]
local DURATION = 25
local editor = reaper.MIDIEditor_GetActive()
if not editor then reaper.ShowConsoleMsg("Open a MIDI editor first and run again.\n") return end
local roll = reaper.JS_Window_FindChildByID(editor, 1001)
if not roll then reaper.ShowConsoleMsg("Piano roll window (ID 1001) not found.\n") return end
local _, rl, rt, rr, rb = reaper.JS_Window_GetClientRect(roll)
local W, H = rr - rl, rb - rt

local res = {}
local function say(s) res[#res + 1] = s end

-- hold back the mouse over the piano roll, and the keys on the editor window and on the piano roll
local MOUSE = "WM_LBUTTONDOWN,WM_LBUTTONUP,WM_MOUSEMOVE,WM_MOUSEWHEEL"
local KEYS = "WM_KEYDOWN,WM_KEYUP,WM_CHAR"
local ok_m = reaper.JS_WindowMessage_Intercept(roll, MOUSE, false)
local ok_k1 = reaper.JS_WindowMessage_Intercept(editor, KEYS, false)
local ok_k2 = reaper.JS_WindowMessage_Intercept(roll, KEYS, false)
say(string.format("Intercept mouse on the piano roll: %s   keys on the editor: %s   keys on the piano roll: %s", tostring(ok_m), tostring(ok_k1), tostring(ok_k2)))

local released = false
local bm
local function release()
    if released then return end
    released = true
    pcall(reaper.JS_WindowMessage_ReleaseWindow, roll)
    pcall(reaper.JS_WindowMessage_ReleaseWindow, editor)
    if bm then pcall(reaper.JS_Composite_Unlink, roll, bm, true); pcall(reaper.JS_LICE_DestroyBitmap, bm) end
end
reaper.atexit(release)

bm = reaper.JS_LICE_CreateBitmap(true, W, H)
reaper.JS_LICE_Clear(bm, 0x00000000)
reaper.JS_Composite(roll, 0, 0, W, H, bm, 0, 0, W, H, true)

local seen = { down = 0, up = 0, move = 0, wheel = 0 }
local last = {}                       -- last timestamp seen per message
local keycount = {}                   -- virtual key code -> {down, up, char}
local first_move, first_poll
local maxdiff = 0
local lastx, lasty
local t0 = reaper.time_precise()
local polled_diff_samples = 0

local function peek(win, name)
    local ok, passed, time, wl, wh, ll, lh = reaper.JS_WindowMessage_Peek(win, name)
    if ok then return time, wl, wh, ll, lh, passed end
end
local function signed16(v) if v >= 32768 then return v - 65536 end return v end

local function loop()
    local now = reaper.time_precise()
    if now - t0 > DURATION or reaper.GetExtState("MPE_check2", "stop") == "1" then
        release()
        say(string.format("\nMouse messages seen (changes per poll, so fast moves count fewer): down %d, up %d, move %d, wheel %d", seen.down, seen.up, seen.move, seen.wheel))
        if first_move then say(string.format("First mouse position from messages: x %s y %s (relative to the piano roll). Largest difference to the polled position: %.1f px", first_move, "", maxdiff)) end
        say("Keys seen (virtual key code: keydown / keyup / char):")
        local names = { [70] = "F", [83] = "S", [86] = "V", [48] = "0", [27] = "Escape" }
        for vk, c in pairs(keycount) do say(string.format("  %3d %-7s  %d / %d / %d", vk, names[vk] or "", c.down, c.up, c.char)) end
        say("Messages that REAPER also received: all were held back (passthrough off) as long as this script ran.")
        say("\nNow tell Claude: did notes get selected, moved or split? did Escape close the MIDI editor? did the wheel scroll the piano roll?")
        local txt = table.concat(res, "\n"); reaper.ShowConsoleMsg(txt .. "\n")
        local path = ({ reaper.get_action_context() })[2]
        if path then local f = io.open((path:match("^(.*)[/\\]") or ".") .. "/MPE_overlay_Linux_check2_result.txt", "w"); if f then f:write(txt, "\n"); f:close() end end
        return
    end
    -- mouse, from the intercepted messages
    local tm, _, _, lx, ly = peek(roll, "WM_MOUSEMOVE")
    if tm and tm ~= last.move then last.move = tm; seen.move = seen.move + 1; lastx, lasty = signed16(lx), signed16(ly); first_move = first_move or lastx end
    tm = peek(roll, "WM_LBUTTONDOWN"); if tm and tm ~= last.down then last.down = tm; seen.down = seen.down + 1 end
    tm = peek(roll, "WM_LBUTTONUP"); if tm and tm ~= last.up then last.up = tm; seen.up = seen.up + 1 end
    tm = peek(roll, "WM_MOUSEWHEEL"); if tm and tm ~= last.wheel then last.wheel = tm; seen.wheel = seen.wheel + 1 end
    -- mouse, polled (screen position, and whether the left button is down)
    local mx, my = reaper.GetMousePosition()
    local px, py = mx - rl, my - rt
    local lmb = (reaper.JS_Mouse_GetState(1) & 1) == 1
    if lastx and px >= 0 and py >= 0 and px < W and py < H then
        local d = math.max(math.abs(px - lastx), math.abs(py - lasty))
        if d > maxdiff then maxdiff = d end
    end
    -- keys
    for _, win in ipairs({ editor, roll }) do
        for _, kind in ipairs({ "WM_KEYDOWN", "WM_KEYUP", "WM_CHAR" }) do
            local t, wl = peek(win, kind)
            local key = kind .. tostring(win)
            if t and t ~= last[key] then
                last[key] = t
                local vk = wl
                if kind == "WM_CHAR" then vk = string.byte(string.upper(string.char(wl % 256))) end
                keycount[vk] = keycount[vk] or { down = 0, up = 0, char = 0 }
                local f = kind == "WM_KEYDOWN" and "down" or kind == "WM_KEYUP" and "up" or "char"
                keycount[vk][f] = keycount[vk][f] + 1
            end
        end
    end
    -- the picture: green dot trail while the left button is down (polled), red cross at the position from the messages
    if lmb and px >= 0 and px < W and py >= 0 and py < H then
        reaper.JS_LICE_FillRect(bm, px - 2, py - 2, 5, 5, 0xFF00C000, 1, "COPY")
    end
    if lastx then
        reaper.JS_LICE_Line(bm, lastx - 12, lasty, lastx + 12, lasty, 0xFFFF0000, 1, "COPY", false)
        reaper.JS_LICE_Line(bm, lastx, lasty - 12, lastx, lasty + 12, 0xFFFF0000, 1, "COPY", false)
    end
    reaper.JS_Window_InvalidateRect(roll, 0, 0, W, H, false)
    reaper.defer(loop)
end

reaper.ShowConsoleMsg(string.format("Listening for %d seconds. Move the mouse over the piano roll, drag a stroke, press F S V 0 Escape, turn the wheel once.\n", DURATION))
loop()
