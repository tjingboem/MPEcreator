-- MPEcreator: make the content of the box flat.
-- A very small action script: it only tells the running MPEcreator.lua what to do. Add it to REAPER's MIDI Editor section of the Action List
-- (Actions > Show action list > section "MIDI Editor" > New action > Load ReaScript).
reaper.SetExtState("MPEcreator", "cmd", "flat_box", false)
