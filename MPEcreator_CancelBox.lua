-- MPEcreator: drop the waiting edit of the box (nothing is written).
-- A very small action script: it only tells the running MPEcreator.lua what to do. Add it to the MIDI Editor section of the Action List
-- (Actions > Show action list > section "MIDI Editor" > New action > Load ReaScript).
reaper.SetExtState("MPEcreator", "cmd", "cancel_box", false)
