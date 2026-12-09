# MPEcreator (7 Dec 2026)

Draw a pitch curve over one note in the MIDI editor: **Ctrl+Alt+left drag** over a note.

1. Preferences > Editing Behavior > Mouse Modifiers > "MIDI piano roll": set Ctrl+Alt+left drag to **No action**.
2. MIDI editor timebase = Beats.
3. Run `MPEcreator.lua` from the Action List. Needs js_ReaScriptAPI and ReaImGui.
4. The grey dashed box is where the script thinks the note is. If it is off, move Offset X/Y until it fits (report the numbers).
5. Result: pitch bends (+-48 semitones) on the note's channel (a free channel if another note overlaps), one undo step.

`MPEcreator_core.lua` holds the testable logic (`lua5.4 tests_core.lua`). Mapping ideas follow reaper-mpe-main (not his code).

## Tools (window)

**The box:** select one note and a white box appears around its curve (from the note start to the end of its release, as far above and below the pitch line as the curve goes, at least one row each side). The round handle in the middle shifts the content (up/down, sideways) and waits for Apply. Drag its handles (one handle = one edge or one side; with Alt both together: both ends, or both sides). Drag its left/right edges to stretch the content in time (the right edge may go into the release), its top/bottom edges to scale the amplitude around the pitch line; the new curve is written when you let go. Win+Alt click shows or hides the box. **Flat**, **Apply** and **Cancel** are buttons at the top edge of the roll (Shift+Win click); `MPEcreator_ApplyBox.lua`, `MPEcreator_CancelBox.lua` and `MPEcreator_FlatBox.lua` are tiny action scripts for the MIDI Editor section if you want shortcuts.

**Same keys in every tool:** Shift+Win = whole note; Shift+Ctrl+Win drag = make the box over a stretch of the note, and Freehand, Reset to Flat and Vibrato then work only inside it; add Alt = the opposite (Freehand: smoothed, Vibrato: weaker, Smooth: delete a handle, Reset: the same). See the manual for the table.

- **Freehand**: drag over a note to draw its pitch curve. The raw stroke is kept in the take: The **Smooth** button (next to Flat, top left of the roll) makes the curve again from it with another smoothing. The **Smoothing** slider (0-100%) smooths the stroke while you draw: the smoothed curve shows live in yellow next to your raw green stroke, and the smoothed one is written. It works together with the time selection and Shift+Ctrl+Win. **Hold Alt while drawing to smooth only that stretch** (by the slider, or 50% if the slider is at 0); the rest of the stroke stays raw. Needs the Shift+Win or Win choice (Alt is part of Ctrl+Alt).
- **Reset to Flat**: click a note to delete all its pitch bends and its release tail (as far as the chain of its bends goes, up to the next note on the channel); one neutral bend goes just before note-on. With a time selection touching the note, only that range is made flat; with Shift+Ctrl+Win, drag across a stretch to flatten only that stretch.
- **Vibrato**: a sine at the Rate with a depth envelope. Shift+Ctrl+Win drag across a note makes the box cover only that stretch (a click gives the whole note back). Shift+Win click = flat vibrato at the Depth over the box or the note; Shift+Win drag = draw the envelope (the line is the upper edge: height above the note's pitch line = depth, a row = 100 cents; only where you draw). Shift+Alt+Win click = weaker by one step (Weaker step slider). Depth 0-600 cents, Rate 2-10 Hz. The curve under the vibrato is remembered in the take.
- **Points** (formerly Smooth): click a note to show its handles (white squares; remembered in the take with their segment shapes while the note's bends are as MPEcreator wrote them, otherwise built from the note's bends; no limit). Drag a handle to move it in pitch and time (the two end handles keep their time). Drag the curve between two handles up/down to bow that segment (it stays between its end values unless it is flat). Double-click the curve to add a handle (keep dragging to place it). Alt-click a handle to delete it (the ends cannot be deleted). Drag away from the curve to draw a new one, which becomes a few handles. Segments are smoothed with a monotone cubic (no overshoot); "Reduce points" joins the handles with straight lines. Needs the Shift+Win or Win choice for Alt-click (Ctrl+Alt cannot).

## Only inside the time selection

Tick "Only inside the time selection" and drag a time selection in REAPER's ruler. Every tool then changes only the part of the note inside that range; the rest of the note's curve stays as it is, and the new part is blended in over a few ticks at both edges (no jump). The hovered note shows the range in orange. **Draw with Shift+Ctrl+Win (or Ctrl+Win) and no time selection is needed: only the stretch you draw over is replaced** (Freehand, and drawing in Smooth; Vibrato and handle edits then use the whole note (Reset to Flat uses the stretch dragged across)). No time selection = the whole note; a time selection that does not touch the note refuses the edit. Undo is REAPER's own (one step per edit). Note: with the box on, the whole note's bends are re-written (outside the range with the same values, now linear-shaped).

## Snapping

Every note offers its start and end corner (at its own pitch). Points of a Freehand or Points stroke, and dragged Points handles, within the snap distance (default 10 px) of a corner of ANY note in the take jump onto it; cyan dots show the corners near the mouse, a white ring the one snapped to. This lets a curve end exactly on the pitch of the next note (or one several notes away) at its start. Checkbox "Snap to the corners of the notes" and slider "Snap distance (px)".

## Preview

Selected notes with a bend show their full curve (lead-in, note, tail) in yellow, on top of the grey ones; the checkbox "Yellow line for the selected notes" turns it off.

Every note in the active take with a non-neutral pitch bend shows a thin grey curve (muted notes dimmer). It follows scroll and zoom and re-reads the take only when its MIDI hash changes. Checkbox "Show all curves" turns it off.

## Channels, resets, timebase

- **Channels:** with "MPE member channels only" on (default), a note keeps its channel if that is a member channel (2-16) with no overlapping note. Otherwise it moves to a member channel that has no notes and no channel events anywhere in the take. If none is left, the edit is refused (status line says so). Off = the old rule (own channel unless an overlapping note uses it).
- **MPE scores:** a take that already looks like MPE (two or more channels, some notes sounding together, no overlap on one channel) keeps every note on its own channel; "Never move notes to another channel" forces it.
- **Before the line (Freehand):** the pitch is neutral until the line starts (one neutral bend one tick before its first point); the line may start before the note once the white box has been widened to reach there (the box is the universe of the edits: what is drawn outside it is ignored), but not before the previous note on that channel has ended. With a time selection or Shift+Ctrl+Win the old curve stays around the part you draw.
- **Draw past the note end (Freehand):** with the box widened past the note end, the stroke may continue after note-off; the bends are written there (the release tail), up to two ticks before the next note on that channel, which gets a neutral reset one tick before its start.
- **Back to neutral:** after the Release time (default 2 s), counted from the end of a drawn tail or from the note end for a curve that ends inside the note, so a release still sounding is not flipped to 0 (default 2 s; checkbox "Back to neutral after the release"). The last event of every curve holds its value (square shape), earlier ones are lines.
- **Moving notes by hand:** the reset before a note follows it when you move it with REAPER's own tools (on channels the script has written to; a moment after you let go, not during playback; its own undo step). The reset of a deleted note is removed. The note's own curve is not moved.
- **Hold after note-off:** a neutral bend sitting exactly at note-off is removed on editing (unless a note on that channel starts right after), so the release keeps the pitch.
- **Resets:** a neutral pitch bend one tick before note-on (only if there is none there yet); nothing at note-off, so a longer note holds its last pitch.
- **Timebase:** Beats and Seconds both work. Seconds mode follows reaper-mpe's mapping and is untested here: check that the grey box fits the note.

## Credit

The idea (a per-note pitch curve drawn over the piano roll, written as MPE pitch bend) and the numbers behind the mapping (editor view in the item chunk, +-48 semitone range, the 62 px offset) come from **reaper-mpe** (`reaper-mpe-main`, a REAPER extension for Windows and macOS). This is a new Lua implementation; none of its code is copied, and its files are not part of this folder. That project has no license file, so before publishing this, ask its author.

## Files

- `MPEcreator.lua`, `MPEcreator_core.lua`, `tests_core.lua`: the prototype and its core tests; `tests/mock_reaper.lua` runs the script against a fake REAPER (`lua5.4 tests/mock_reaper.lua`).
- `checks/`: the two scripts used on 7 Dec 2026 to find out what js_ReaScriptAPI can do on Linux (overlay and polled mouse work; message interception does not).

**Import from ReaCat / ReaNvelopes:** the *Import curve* menu in the Tools tab puts a catalogue curve into the white box of the selected note (waits for Apply). Needs ReaCat.lua and ReaCatPicker.lua next to MPEcreator.lua (copies of the ReaCat library).

**Glide** (fifth tool): select a note; a red line runs over it: the start spot (note start) is anchored, the end spot (note end) moves up and down and clicks onto the ring, the pitch where the next note starts. Apply. Written on the first note's channel.
