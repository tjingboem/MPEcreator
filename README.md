# ReaMPE Linux prototype (7 Dec 2026)

Draw a pitch curve over one note in the MIDI editor: **Ctrl+Alt+left drag** over a note.

1. Preferences > Editing Behavior > Mouse Modifiers > "MIDI piano roll": set Ctrl+Alt+left drag to **No action**.
2. MIDI editor timebase = Beats.
3. Run `ReaMPE_Linux.lua` from the Action List. Needs js_ReaScriptAPI and ReaImGui.
4. The grey dashed box is where the script thinks the note is. If it is off, move Offset X/Y until it fits (report the numbers).
5. Result: pitch bends (+-48 semitones) on the note's channel (a free channel if another note overlaps), one undo step.

`ReaMPE_core.lua` holds the testable logic (`lua5.4 tests_core.lua`). Mapping ideas follow reaper-mpe-main (not his code).

## Credit

The idea (a per-note pitch curve drawn over the piano roll, written as MPE pitch bend) and the numbers behind the mapping (editor view in the item chunk, +-48 semitone range, the 62 px offset) come from **reaper-mpe** (`reaper-mpe-main`, a REAPER extension for Windows and macOS). This is a new Lua implementation; none of its code is copied, and its files are not part of this folder. That project has no license file, so before publishing this, ask its author.

## Files

- `ReaMPE_Linux.lua`, `ReaMPE_core.lua`, `tests_core.lua`: the prototype.
- `checks/`: the two scripts used on 7 Dec 2026 to find out what js_ReaScriptAPI can do on Linux (overlay and polled mouse work; message interception does not).
