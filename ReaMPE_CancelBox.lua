-- ReaMPE: drop the waiting edit of the box (nothing is written).
-- A very small action script: it only tells the running ReaMPE_Linux.lua what to do. Add it to the MIDI Editor section of the Action List
-- (Actions > Show action list > section "MIDI Editor" > New action > Load ReaScript).
reaper.SetExtState("ReaMPE", "cmd", "cancel_box", false)
