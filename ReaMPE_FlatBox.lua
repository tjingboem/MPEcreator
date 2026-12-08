-- ReaMPE: make the content of the box flat.
-- A very small action script: it only tells the running ReaMPE_Linux.lua what to do. Add it to REAPER's MIDI Editor section of the Action List
-- (Actions > Show action list > section "MIDI Editor" > New action > Load ReaScript).
reaper.SetExtState("ReaMPE", "cmd", "flat_box", false)
