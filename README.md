# MPEcreator

MPEcreator draws the per-note expression of MPE on top of REAPER's MIDI editor (Linux, KDE; other systems not tried). The pitch bend of a note is its **glide**; the same tool lets notes glide into each other. The other MPE dimensions, **slide** (CC74), **press** (channel pressure), **strike** (velocity) and **lift** (note-off velocity), you draw in REAPER's own lanes, and MPEcreator has buttons that show those lanes.

Everything is plain MIDI: pitch bends on the notes' channels, one note per channel. Every edit is one undo step. The full description is in `doc/MPEcreator_Manual.md` (and `doc/MPEcreator.odt`).

## Start

1. Install **js_ReaScriptAPI** and **ReaImGui** (ReaPack).
2. In REAPER, Preferences > Editing Behavior > Mouse Modifiers: set Shift+Win, Shift+Ctrl+Win, Shift+Alt+Win, Shift+Ctrl+Alt+Win and Win+Alt (left drag and left click) to **No action** in the contexts MIDI piano roll, MIDI note and MIDI note edge, otherwise REAPER also moves or resizes the note you draw on. The manual has the full step-by-step, a table for each key choice, and how to check it. On KDE, give the window manager's drag modifier another key.
3. MIDI editor timebase = Beats, standard piano roll.
4. Run `MPEcreator.lua` from the Action List. The gesture is **Shift+Win + left mouse** (the default; Win, Ctrl+Alt or **an F-key** can be chosen in the Settings tab). The F-key choice is meant for **Windows and Mac users**, where the Win key is not free: hold F5 (or another F-key) and press the left button; Ctrl, Alt and Shift keep their meaning. Untried outside Linux; on a Mac hold fn too, or set the F-keys as standard function keys.
5. The cyan box must sit on the note under the mouse. If not, move Offset X and Y in the Settings tab.
6. Set **Pitch bend range** in the Settings tab to the range of your instrument (default 48 semitones).

## The tools

- **Freehand**: drag over a note to draw its pitch curve. The stroke is written at once and waits (green) for **Apply** or **Cancel**, the buttons at the top left of the roll. The raw stroke is kept, so the **Smooth** button can smooth it again afterwards. Smoothing slider, Alt-smoothing, drawing past the note end for the release.
- **Points**: the curve as handles (white squares) inside the box. Drag, bow a segment, add, delete (Alt), thin out with the Reduce slider, then Apply.
- **Connect notes** (the glide): select two or more notes (Shift+Win clicks, Ctrl+click or a rectangle; the notes need not be neighbours, notes in between are left alone). **Connect!** makes all connections and first sees to it that no other note sits on the channel of a gliding note (it moves the selected notes to free channels; when none is free nothing is written). **Assign channels** does the channel spreading on its own (each note glides to the next one; the order is by pitch for notes that start together, or the order in which you selected them: your choice). A red line over each note, with a **>** at two thirds that is the **Bezier handle**: drag it up or down to bend the glide, click it to remove the glide. Drag the red end spot up or down to change where it arrives. The presets **Straight, Slow start, Slow end, S-curve, Reverse S** are buttons at the top left of the roll. A glide stays on the pitch it arrived at and ignores the Release time; every note of a glide starts at 0. Apply or Cancel.

**The white box.** Select one note and a white box shows around its curve: the universe of the edits of that note. Green is editable inside it, yellow is written or outside it. Handles stretch, scale, shift and warp the content; everything waits for Apply or Cancel. Ctrl on an edge handle moves only the box. The box is always there while one note is selected. There is no box in Connect notes.

**Clear curve** is a button at the top left of the roll in all three tools: it makes the white box (the whole note when there is no box of your own) flat, bends and release tail removed; in Connect notes it clears every selected note.

**Same keys in every tool:** Shift+Win = whole note; Shift+Ctrl+Win drag = make the box over a stretch; add Alt = the opposite (smoother, weaker, delete a handle). See the manual for the table.

A vibrato is not a tool: use the LFO of the instrument, an envelope or REAPER's LFO, or import a vibrato curve from ReaCat or ReaNvelopes.

**Import:** the *Import curve* menu in the Tools tab (Freehand only) puts a curve from ReaCat or ReaNvelopes into the box of the selected note (waits for Apply). Needs `ReaCat.lua` and `ReaCatPicker.lua` next to `MPEcreator.lua`; they are in this folder (copies of the ReaCat library).

**Lane buttons:** in the top right corner of the roll: **Pitch, CC74, Pressure, Velocity, Lift** show that lane under the piano roll (REAPER's own "Set CC lane" actions). Lift (note-off velocity) loads a lane preset you save once with REAPER's "Save CC/velocity lane preset..."; set its number in the Settings tab. You draw these lanes with REAPER's own tools.

## Other things

- **Only inside the time selection**, **Snapping** to the start and end corners of all notes, a **faint preview** of every curve in the take (grey; the selected notes in yellow), and a **Preview** that follows scroll and zoom.
- **Channels:** with "MPE member channels only" (default) a note keeps its channel if it is a member channel (2-16) with no overlapping note; otherwise it moves to a free one. A take that already looks like MPE keeps its channels. A neutral bend one tick before each note-on keeps earlier pitches out of it.
- **Back to neutral** after the release (default 2 s) for the tools other than Glide; the last value of every curve holds.
- **Undo:** every edit is one REAPER undo step. The Settings tab shows the counter.

## Files

- `MPEcreator.lua` (the script), `MPEcreator_core.lua` (the testable logic), `ReaCat.lua` and `ReaCatPicker.lua` (import), `MPEcreator_ApplyBox.lua`, `MPEcreator_CancelBox.lua`, `MPEcreator_FlatBox.lua` (small action scripts for shortcuts).
- Tests: `lua5.4 tests_core.lua` and `lua5.4 tests/mock_reaper.lua` (runs the script against a fake REAPER).
- `doc/`: the manual (`.md` and `.odt`). `checks/`: scripts used in December 2026 to find out what js_ReaScriptAPI can do on Linux. `MPEcreator_idea.md` and `CLAUDE.md`: the plans and the working notes.
- It was called ReaMPE until 9 December 2026. Older takes are read under the old names and keep working.

## Credit

MPEcreator was inspired by **reaper-mpe** (a REAPER extension for Windows and macOS), which showed that a per-note pitch curve can be drawn over the piano roll and written as MPE pitch bend. MPEcreator is a separate work: a new script in Lua, written from scratch, with its own design, and none of that project's code is used. A few facts about how REAPER lays out its editor (the view in the item chunk, the +-48 semitone default range, the 62 px offset on the author's system) were found by looking at how reaper-mpe handles them. Everything else, the white box, Points, Glide, the channel assignment, the import from ReaCat and the lane buttons, is new.
