-- MPEcreator: apply the waiting edit of the box (the dots, or edge scaling made while dots wait).
-- A very small action script: it only tells the running MPEcreator.lua what to do. Add it to the MIDI Editor section of the Action List
-- (Actions > Show action list > section "MIDI Editor" > New action > Load ReaScript).
reaper.SetExtState("MPEcreator", "cmd", "apply_box", false)
