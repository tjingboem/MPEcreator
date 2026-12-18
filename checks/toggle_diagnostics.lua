-- Switches MPEcreator's diagnostics on or off (ExtState MPEcreator / diag). With them on, the bottom of the Settings page shows the
-- mouse/key state, timings, the undo count and the Capture button. Run it once to switch; the message says which way it went.
local on = reaper.GetExtState("MPEcreator", "diag") == "1"
reaper.SetExtState("MPEcreator", "diag", on and "0" or "1", true)
reaper.MB("MPEcreator diagnostics are now " .. (on and "OFF" or "ON") .. ".\nThey show at the bottom of the Settings page (scroll down).", "MPEcreator", 0)
