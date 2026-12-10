# MPEcreator

## What MPEcreator does

MPEcreator lets you draw the pitch of a single note, right on top of REAPER's own MIDI editor. You hold a key combination, press the left mouse button on a note and drag: the line you draw becomes the pitch curve of that note. Up raises the pitch, down lowers it, and the curve is stored as ordinary MIDI pitch bend. Nothing is added to the project that REAPER cannot play without MPEcreator.

Every note gets its own pitch bend, because MPEcreator puts each note on its own MIDI channel when needed. This is how MPE (MIDI Polyphonic Expression) works: a chord can have one note gliding up while the others stay still. It needs an instrument that understands per-note pitch bend.

MPEcreator is a script for REAPER. It was written and tried on **Linux** with KDE; other systems are not tried yet (see the section on other systems). It was called ReaMPE until 9 December 2026. It has these tools:

- **Freehand**: draw the curve with the mouse, with an optional smoothing.
- **Reset to Flat**: remove all the bends of a note, with its release tail.
- **Points** (formerly Smooth): a curve with handles, which you move, bend, add and delete.
- **Glide**: let notes glide into each other, like a portamento. Select several notes, give them their own channels (**Assign channels**), make all the connections at once (**Glide!**), and shape each glide with presets or with the arrow handle on its red line.

A vibrato is not a tool of MPEcreator: use the LFO of the instrument, an envelope or REAPER's own LFO, or import a vibrato curve from ReaCat or ReaNvelopes.

Next to these there is the **white box** around a note, in which you stretch, shift, scale and warp its curve before you press Apply, the **import** of curves from ReaCat and ReaNvelopes, and the **lane buttons** that show the CC74, Pressure, Velocity and Lift lanes under the piano roll. In MPE terms: the pitch bend is the *glide*, CC74 the *slide*, channel pressure the *press*, the note-on velocity the *strike* and the note-off velocity the *lift*. MPEcreator draws the glide; the other four you draw with REAPER's own lanes.

You can change a whole note, a part of a note given by REAPER's time selection, or only the stretch you draw over. All of it is one undo step per edit.

## The lane buttons: CC74, Pressure, Velocity, Lift

MPE has more than the pitch. In the top right corner of the roll there are five small buttons that show another lane under the piano roll: **Pitch**, **CC74** (Slide), **Pressure** (Press), **Velocity** (Strike) and **Lift** (the note-off velocity). Press them with Shift+Win and a click, like the other buttons on the roll. You then draw in that lane with REAPER's own tools; MPEcreator does not draw these curves.

Pitch, CC74, Pressure and Velocity use REAPER's own actions "CC: Set CC lane to ...", so they need nothing from you. REAPER has no such action for the note-off velocity, so **Lift** loads a **lane preset**. Make it once: show the Off velocity lane in the MIDI editor (right-click the lane label), then use REAPER's action "Save CC/velocity lane preset..." and give it a name. Then set the **Lift button: lane preset number** slider in the Settings tab to the position of that preset in the list (1 to 10). Loading a preset also changes the other lanes to what was saved in it.

## What you need

- REAPER, with the **js_ReaScriptAPI** extension and **ReaImGui** (both from ReaPack).
- The MIDI editor in the standard piano roll mode, with all pitch rows visible.
- An instrument that plays per-note pitch bend, set up as an MPE lower zone: manager channel 1, member channels 2 to 16. MPEcreator writes bends on the member channels.
- The pitch bend range of that instrument. MPEcreator assumes **48 semitones**. If your instrument uses another range, set it in the window (see Pitch bend range).

MPEcreator does not set up the instrument. It only writes the MIDI.

## Where it comes from

MPEcreator was inspired by **reaper-mpe**, a REAPER extension for Windows and macOS that draws per-note pitch curves in the MIDI editor. It showed that such a curve can be drawn over the piano roll and written as MPE pitch bend. MPEcreator is a separate work: a new script in Lua, written from scratch for Linux, with its own design. None of the code of reaper-mpe is used. A few facts about how REAPER lays out its editor (the editor view in the item chunk, the default range of 48 semitones, the offset of 62 pixels on the author's system) were found by looking at how reaper-mpe deals with them.

MPEcreator has a great deal that reaper-mpe does not have: the smoothing slider and Alt-smoothing, drawing inside a time selection or only where you draw, drawing past the end of the note for the release, an automatic return to neutral, a pitch bend range setting, a faint preview of all curves, the white box with Apply and Cancel, the Points tool, curves imported from ReaCat, the lane buttons, and the Glide tool with its automatic channel assignment.

## The idea in one minute

When MPEcreator is on, it draws a thin layer over the piano roll. You see three kinds of line:

- **A cyan box** on the note under the mouse. It shows where MPEcreator thinks the note is. The line through the middle is the neutral pitch: a curve on this line means no bend.
- **A green line** while you drag: your raw stroke.
- **A yellow line** after you let go: the curve as it was written to the note. It stays until your next stroke or until you press Clear curve. It also shows for **every selected note** that has a bend, all the time: select a note (in REAPER, or by pressing on it with the gesture) and its curve, with the lead-in before the note and the release tail after it, shows in yellow, on top of the faint grey curves of the other notes.

A faint **grey curve** also shows on every note that has a bend, so you can see all the curves in the take at once.

A curve is measured in piano roll rows from the middle of the note: **one row up is one semitone up**, as long as the Pitch bend range in the window is the same as the range of your instrument. That is why this setting matters (see The window).

## A first run

- **1. Check the keys.** The default gesture is Shift+Win with the left mouse button. Your window manager must leave it alone, and REAPER's own mouse actions on that combination must be set to No action (see Setting REAPER's Mouse Modifiers, under The modifier keys).
- **2. Open a MIDI item** with a few notes in the MIDI editor.
- **3. Run MPEcreator.lua** from the Action List. A small window opens and keeps running. Closing the window stops MPEcreator.
- **4. Hover over a note.** The cyan box must sit on the note. If not, move Offset X and Offset Y in the window until it does (Offset Y is 62 by default).
- **5. Hold Shift and Win, press the left mouse button on the note and drag.** A green line follows the mouse. Let go: the curve is written and shows in yellow.
- **6. Play the note.** You hear the pitch follow your line.
- **7. Press Ctrl+Z** to take it back. Every edit is one step.

## The window

The window has three tabs and a status area. **Tools** holds what you use while you work. **Settings** holds what you set once. **Help** has the key summary and the lines for finding problems. The **On** tick at the top and the status lines at the bottom are always there.

- **Tools tab:** the tool (Freehand, Reset to Flat, Points, Glide) with the settings of the chosen tool (Smoothing, Reduce points, and for Glide the buttons Assign channels and Glide! and the order of the glides), the Import curve menu, the tick "Show the box of the selected note" and "Back to the default box".
- **Settings tab:** the keys for the mouse gestures (the modifier), what is shown, behaviour (snap, time selection, channels, writing strokes at once), pitch bend range, release and Min ticks, the Lift button's lane preset number, and the Offset X and Y of the overlay.
- **Help tab:** the key summary and the diagnostic lines (mouse state, time base, write times).

In detail:

- **On.** Switches MPEcreator on and off. When it is off the layer is removed and the MIDI editor works as before.
- **The modifier.** Ctrl+Alt, Win key or Shift+Win. Shift+Win is the default. See The modifier keys.
- **The tool.** Freehand, Reset to Flat, Points or Glide. The settings of the chosen tool appear below.
- **Lift button: lane preset number.** Which saved lane preset the Lift button loads (see The lane buttons).
- **Snap to the corners of the notes, Snap distance (px).** See Snapping to the corners of the notes.
- **Show all curves (faint).** The grey preview of every curve.
- **Yellow line for the selected notes.** Shows the full curve of each selected note in yellow (up to 40 notes). Untick it if you only want the yellow line after an edit.
- **Only inside the time selection.** See Editing part of a note.
- **Never move notes to another channel.** Keeps every note on its own channel, whatever the take looks like. A take that already looks like MPE does this by itself. See Channels.
- **MPE member channels only (2-16).** See Channels.
- **Offset X, Offset Y.** Move the layer so that the cyan box sits on the note. Offset Y is 62 by default, which fits the author's system. Offset X is 0.
- **Back to neutral after the release.** When ticked (the default), the pitch jumps back to neutral after the sound has been released, so the next note on the channel starts clean. The last value holds for the **Release time (s)** slider (0.2 to 8 seconds, default 2): counted from the note end for a curve that ends inside the note, and from the end of your line for a tail you drew past the note end (so a note that is still sounding its release does not flip to 0 when the next note starts). Then the pitch returns to neutral. If you untick the box, the jump comes one tick after a drawn tail. If a curve ends neutral, or an older tail already follows the note, nothing is added. The jump is never placed past the next note's own reset.
- **Pitch bend range (semitones).** From 1 to 96, default 48. It is remembered between runs.
- **Smooth button (%).** How much the **Smooth** button on the roll smooths the line inside the box. It is separate from the Smoothing slider of Freehand (which smooths a stroke while you draw it).
- **Min ticks.** How many ticks must pass between two written points of a Freehand stroke. A lower number keeps more detail and writes more events.
- **Clear curve.** Removes the yellow line.
- **The lines of text.** The time base the MIDI editor reports, the time the last write took, what the time selection did, and the status of the last action.

The pitch bend range, the order of the glides, the Lift preset number, the modifier choice and the F-key are remembered when you close the window. The other settings are not.

## The tools

### Freehand

Press on a note and drag. The curve starts where your line starts and ends where it ends. **Before the line the pitch is neutral**, and it jumps to the first value of your line; **after it** the last value holds and then the pitch returns to neutral (see the window, Back to neutral). If you move backwards over earlier time, that part is repainted with the newest stroke.

**Before the start of the note, and after its end.** The white box is the universe of the edits of the selected note: only inside it can anything change, and what you draw outside it is ignored. To draw before the note (a scoop into it) or after it (a release tail), **widen the box first**: drag its end handles, or drag a new box with Shift+Ctrl+Win, and then draw inside it. The bends are written before note-on or after note-off, and the curve around the box is left as it is. The box can reach back as far as just after the end of the previous note on the same channel (it replaces that note's release tail there, if it has one), and forward up to the next note's reset.

**Past the end of the note.** You can draw on after the note ends. The bends are written there too, so the release of the sound follows your line. The curve stops two ticks before the next note on the same channel, which gets its own neutral reset one tick before its start. The last value holds until then. In the preview, the grey curve and the yellow line show this tail as well. The tail belongs to Freehand; the other tools stay inside the note.

The **Smoothing (%)** slider smooths your stroke. While you draw, the green line is your raw stroke and a yellow line shows the smoothed result; the smoothed one is written. The slider starts at 0, which writes the stroke as you drew it.

**A stroke waits for Apply.** When a note is selected (Shift+Win click) and you draw a Freehand stroke inside its white box, the stroke is written to the **pitch bends** at once, so you can judge it in the CC lane and by ear, but on the screen the part inside the box stays **green** (the part outside the box stays yellow) and the box stays as it was. The buttons **Apply** and **Cancel** appear at the top left of the roll. You can draw the line again as often as you like: a new stroke replaces only the stretch it draws over, and the older green line outside that stretch stays. Only the part inside the white box counts; a part outside it is ignored. When you are satisfied, press **Apply** (Shift+Win and click): the line becomes the yellow line and the box adjusts itself to fit it. **Cancel** puts the take back as it was before the first stroke. While a stroke waits, the box handles are locked (first Apply or Cancel). Set the box first: a box without a curve takes its new size at once when you let go of a handle, without Apply, because there is nothing to write yet. To skip the waiting, tick **Write strokes at once (no Apply)** in the Settings tab. A stroke that replaces the whole note is stored as a raw stroke (see below).

**The raw stroke is kept.** A Freehand stroke that replaces the whole curve of a note is stored in the take, as you drew it (before any smoothing), together with the note. The window shows "raw stroke kept" when the selected note has one. The **Smooth** button (next to Flat, top left of the roll) makes the curve again from that stroke with the slider as it is now, so you can draw rough and decide the smoothing afterwards, and try again as often as you like (every redo is one undo step). **If you made a white box** (Shift+Ctrl+Win drag), only the stretch inside the box gets the new smoothing and the rest of the curve keeps what it had, so you can smooth one shaky part and leave a sharp corner pointy. The smoothing of every stretch is stored with the stroke. Without a box, the whole curve gets the slider's smoothing. If no raw stroke is kept for the note (for example the line was drawn inside a box, or its bends were edited afterwards), the button smooths the curve **as it is now**, inside the box, with the same slider. The slider must be above 0. The stroke is kept only while the curve is still exactly what was written from it: if you edit the bends yourself or with another tool, or draw only inside a box or a time selection, the stored stroke is dropped and the button says so. The stroke is saved with the project.

**Alt while drawing.** Hold Alt during a part of the stroke and only that part is smoothed, by the slider (or 50% if the slider is at 0). The rest stays as you drew it, and the smoothed part is blended into the raw parts without a jump. You can press and release Alt several times in one stroke. This needs the Shift+Win or the Win choice, because Alt is part of Ctrl+Alt.

### Reset to Flat

Click a note. This is a true reset: **all the pitch bends of the note are deleted**, on its channel, and so is **the release tail** after it (as far as the chain of its bends goes: it ends at the neutral jump, after a pause of more than 2 seconds, or at the next note on that channel). One neutral bend is put just before the note starts, so the note starts at its own pitch and the channel is clean. Bends of other notes, and the next note's own reset, stay. A click is enough, and a small drag also works. Undo brings everything back in one step.

With "Only inside the time selection" ticked and a time selection that touches the note, only that range is made flat (neutral values are written inside it, blended into the rest); the rest of the note keeps its curve.

**Flat for one stretch only.** Hold Shift+Ctrl+Win and drag across a stretch of the note: the white box then covers that stretch (nothing is written). A click on the note with Shift+Win now makes only the box flat, blended into the rest. A Shift+Ctrl+Win click without dragging gives the default box back, and the next click resets the whole note.

### Glide

The fifth tool, **Glide**, makes a note glide to the pitch where the next note starts. The two notes are on different channels, so the glide is independent of the next note: it never matters whether the notes touch, overlap or have a gap.

1. Select the first note with Shift+Win click and choose **Glide** in the Tools tab.
2. A **red line** appears over the note (with a **>** in its middle that shows the direction of the glide, from the start of the note to its end), with red spots:
   - the **start spot**, at the start of the note, is anchored (it stays at the note's own pitch);
   - the **end spot**, at the end of the note, moves **up and down** only. When there is a **gap** before the next note, the line runs on over the gap and the end spot sits at the start of the next note (the pitch bends are written there; only the release time after the note's end is heard of that stretch, so for a longer audible glide let the first note reach the next one);
   - the **ring** marks the pitch where the next note starts.
3. **Drag the end spot** up or down. Near the ring's pitch it **clicks** onto it. A plain **click** on the end spot puts it on the ring's pitch at once.
4. When you let go, the line is written to the pitch bends of the first note's channel (relative to that note's own pitch) and shown green. After the end of the glide the last pitch holds. **Apply** makes it final and **Cancel** takes it back.

In Glide mode there are **no yellow lines** either (the glide is the red line; the yellow line belongs to the other system and returns when you choose another tool). There is **no white box** (it is hidden and its handles do not react); only the red spots, and Apply and Cancel while a glide waits. **Several notes.** Every note is a note to glide to and a note to glide from. Select two or more notes (with REAPER's own selection: Ctrl+click more notes, or draw a rectangle around them) and each selected note gets its own red line that glides to the next selected note. Three notes give two glides. Only a glide whose end spot you touch is written; the others stay as they are. With one note selected it glides to the next note in time, whether that one is selected or not.

**The order of the glides.** In the Tools tab you choose how the selected notes are put in order: **by pitch** (default: by start time, and notes that start together, such as a chord or parallel notes, from low to high, so a chord glides as one tidy fan) or **by selection order** (the order in which you selected the notes; you choose which voice goes to which). The script remembers the order from frame to frame, so select the notes one at a time with Shift+Win click. A rectangle selection counts in time order. The choice is remembered.

**Every note of a glide starts at 0.** When a glide is written, each note in it (the one that glides and the one it glides to) gets a neutral pitch bend just before its note-on if the channel still holds a pitch from an earlier note. The red start spot of such a note sits on the note's own pitch.

**Assign channels.** In Glide mode the Tools tab has an **Assign channels** button. Select the notes first (two or more). The **Release time** setting does not apply to Glide: a glide stays on the pitch it arrived at (there is no jump back to neutral; the next note on that channel resets the pitch itself). A note keeps its channel while it needs it: from its start until its glide has arrived (the end of the note, or the start of the next selected note when that comes later). A later note may take that channel only after that. A note that is in the way moves to a free channel, the one that has been free the longest (member channels 2 to 16 unless you changed that setting). The channels already used by the notes you did not select are respected. A moved note takes its pitch bends along (reset, curve and release). One undo step. If no channel is free for a note, the status line says how many notes could not be placed and leaves them alone.

**Glide!** The button next to Assign channels makes all the connections at once: every selected note except the last gets its glide, with its end spot on the pitch where the next selected note starts (as if you had clicked every end spot). The glides are written and shown as a preview, waiting for **Apply** (or **Cancel**). You can still drag any end spot afterwards. The usual order for many notes: select them, press **Assign channels**, press **Glide!**, press **Apply**.

**Bending a glide.** The **arrow** at 2/3 of the red line is a handle. Drag it **up or down** and the line becomes a curve: up makes the glide fast at first and slow at the end, down makes it slow at first and fast at the end (go far enough and it overshoots the target and comes back). Near the straight line the handle clicks onto it (drag it there to make the glide straight). A plain **click on the arrow removes the glide**: the note goes flat again, and Apply or Cancel decides, like everything else. Glide! makes it again. The curve is written as several pitch bends when you let go, and waits for Apply or Cancel like the rest. The bend stays when you move the end spot.

**Presets.** In Glide mode the buttons **Straight**, **Slow start**, **Slow end**, **S-curve** and **Reverse S** are in the row at the top left of the roll, next to Apply and Cancel (press them with Shift+Win and a click, like the other buttons). They shape the glides of all the selected notes at once (a glide that is still flat first goes to the next note's pitch, like Glide!). They are written and wait for Apply or Cancel. After a preset you can still bend one glide with its arrow; the arrow then moves the curve from the preset's shape. When a written S-curve is read back later (you select the notes again), the arrow shows it as the nearest simple bend.

The glide replaces the bends of the first note. A second handle is planned. The "next note" is the next note in time after the selected one, on any channel.

### Import a curve from ReaCat or ReaNvelopes

> In the Tools tab, the **Import curve** menu has **Latest** (the curve ReaCat or ReaNvelopes sent last) and **ReaCat...** (the thumbnail picker). First select a note with Shift+Win click, so its white box shows; the curve goes into that box. It needs the files `ReaCat.lua` and `ReaCatPicker.lua` next to `MPEcreator.lua` (they are in the folder); without them the menu is not shown.
> **Fitting.** The curve starts at the start of the box and ends at its end. Every point is kept (a curved or stepped segment gets extra samples). The middle line of the curve (value 0.5, "Middle" in ReaCat) is the pitch line of the note, and the largest swing reaches the top or bottom of the box. Scale it afterwards with the top and bottom handles, or make the box taller first (Shift+Win+Ctrl on its handles).
> **Waiting.** The curve is written to the pitch bends at once and shown green inside the box. **Apply** makes it final, **Cancel** puts the take back. A new import replaces a waiting one.
> **No smoothing.** The curve is written as it is. In Points mode every point becomes a handle (there is no limit on the number), and the Reduce points slider thins them.

### Points

**Switching to Points mode** turns the curve inside the white box of the selected note into handles at once, so you can start dragging them without a first click. The white box is the universe: the handles exist only inside it, from its start to its end (the first and last handle sit on the box edges), and an edit changes only that stretch. Make the box smaller first (Shift+Win+Ctrl on its handles) to work on one part. A note with an empty box has nothing to turn into handles; a click on a note still shows the handles of the whole note.

Click a note to show its **handles**: white squares on the curve, no limit. They are built from the bends the note already has. A note without a bend gets two handles, one at each end.

- **Move a handle.** Drag it up and down for pitch, and left and right for time. The two end handles keep their place in time.
- **Bend a segment.** Drag the curve between two handles up or down. A rising or falling segment stays between its two end values.
- **Add a handle.** Double-click the curve. Keep dragging to place it.
- **Delete a handle.** Alt-click it. The end handles cannot be deleted. This needs the Shift+Win or the Win choice.
- **Draw a new curve.** Drag away from the curve and the handles. Your stroke is turned into a few smooth handles.
- **Reduce points (%).** A slider that replaces the old Straight segments tick. It thins the points inside the box: points that lie almost on the line between their neighbours go first, and the two end points stay. The thinned curve is previewed (yellow) and waits: **Apply** writes it, **Cancel** brings all points back. At 0 nothing is removed. The pitch between the points is always a smooth curve; zoom in to check that no jump you want is lost, because the ear hears every pitch jump. Dragging a handle writes at once and resets the slider.

The curve between handles is smooth and never overshoots its handles. Each edit is written as ordinary pitch bend events, so the result plays without MPEcreator.

Handles, with their segment shapes (the bows), are remembered per note **inside the take**, saved with the project, so they are still there after closing REAPER. They are used only while the note's bends are still exactly what MPEcreator wrote, and they belong to a note by its start and pitch: if you move the note natively, or change its bends natively, they are built again from the MIDI. A very wavy curve then shows as fewer handles, and writing it again simplifies it.

## Editing part of a note

Three ways to change a part of a note and leave the rest as it is:

### The time selection

Tick **Only inside the time selection** in the window and drag a time selection in REAPER's ruler. Every tool then changes only the part of the note inside the selection. The loop points work too if there is no time selection. The part inside the selection shows in orange on the note under the mouse.

- The new part is blended into the old curve over a few ticks at each end, so there is no jump.
- Without a time selection, the whole note is changed.
- A time selection that does not touch the note refuses the edit, and the window says so.
- With the box ticked, the whole note's bends are written again: outside the selection with the same values, but as straight lines.

### Shift+Ctrl+Win: make the box

Add Ctrl to your gesture and drag across a stretch of the note, in **any tool**: the white box takes that size (it may start before the note, back to just after the previous note on the channel, and run on into the release, up to the next note on the channel). Nothing is written. The box is then the region the tools work in: **Freehand** replaces only what is inside the box (a stroke drawn wider than the box is cut at its edges) and **Reset to Flat** flattens only the box. A Shift+Ctrl+Win click without a drag gives the default box back. No time selection is needed. This is for small corrections.

### Alt-smoothing

Smooths one stretch of a stroke while you draw it (see Freehand).

## Snapping to the corners of the notes

Every note in the take offers two **corners**: its start and its end, each at the pitch of that note. Near the mouse the corners show as small cyan dots. A point of your line that comes within the **snap distance** of a corner (10 pixels by default) jumps onto it, and a white ring shows which corner it landed on.

This lets one note flow into another. Draw a line that ends on the start corner of the next note, or of a note several notes further on, and the curve ends exactly on that note's pitch at the moment that note starts. The corner of the note you are working on is also a target: at its start and end it is the neutral pitch, so a line can return to neutral exactly there.

- **Where it works.** In Freehand, for every point of the stroke; in Points, for a stroke drawn away from the curve and for a handle you drag.
- **Only the corners near the mouse count.** A note 5 notes away is a target as soon as the mouse is close to its corner. Notes far from the mouse do not pull on the line.
- **The window** has a checkbox "Snap to the corners of the notes" and a slider "Snap distance (px)", from 1 to 30. With the checkbox off nothing snaps. A smaller distance gives you more freedom close to the notes.
- Reset to Flat does not use snapping.

## Channels and resets

An MPE instrument gives each note its own pitch bend, so each sounding note needs its own channel. MPEcreator takes care of it.

- **A score that is already MPE keeps its channels.** If the take has notes on at least two channels, some of them sound together, and on no channel two notes overlap, MPEcreator treats it as MPE: every note stays on its own channel, whatever its number, and the bends are written there. The window says so ("This take already looks like MPE"). The tick **Never move notes to another channel** forces this for any take.
- Otherwise, with **MPE member channels only (2-16)** ticked (the default), a note keeps its channel if it is a member channel with no overlapping note on it. Otherwise it moves to a member channel with no notes and no channel events anywhere in the take. If none is left, the edit is refused and the window says so.
- A note on channel 1 therefore moves to a member channel when you edit it, because a bend on the manager channel would bend every note.
- Without the tick, a note keeps its own channel unless an overlapping note uses it, and then it moves to a free one. Use this for instruments that are not set up as MPE.
- Bends already on the old channel stay there.
- A **neutral pitch bend** is written one tick before the note starts, if none is there, so that what an earlier note left on the channel does not leak into the new note. Nothing is written at the end of the note: a note that is made longer holds its last pitch.
- The bends are written as straight-line events, so the pitch lane shows lines and not steps.
- **The pitch holds after the note ends.** The last bend of a note stays in force after note-off, so the release of the sound does not flip back to neutral. If an older version, or another tool, left a neutral bend exactly at note-off, it is removed when you edit the note, unless another note on the channel starts right after it (that is the reset of that note). The next note on the channel gets a neutral reset one tick before it starts, if it has no bend of its own there, so it does not start with the pitch that the earlier note left behind. The last event of a curve holds its value (it is not a line towards the next event), so the pitch does not glide.

### Moving notes by hand

The neutral bend just before a note starts (its reset) stays behind when you move the note with REAPER's own tools. While the script runs and the MIDI editor is open, it follows: **when a note on a channel the script has written to is moved, its reset is moved with it**, and the reset of a deleted note is removed. This happens a moment after you let go of the mouse, and not during playback. It is one undo step of its own. The script remembers the channels, the resets and the note starts inside the take (in its own data, not in the MIDI). The pitch curve of the note itself is not moved: move it with the note by selecting its pitch bend events as well, or draw it again. Copied notes do not get a reset.

## The faint preview

Every note in the take with a bend that is not neutral shows a thin grey curve. Muted notes are dimmer. It follows scrolling and zooming and reads the take again only when the MIDI changes. Untick **Show all curves** to turn it off. A held value is drawn as REAPER draws it: flat, then a step. In Glide mode the grey curves are shown only for the notes that have no red line (the notes you have not selected), so you can still see what is written elsewhere.

## The box

Select one note, and a **white box** appears around its curve. The box shows what the tools work on and lets you scale it.

- **When it shows.** Only when exactly one note is selected (REAPER selects the note you press on) and MPEcreator is on. With several notes selected there is no box. **Win+Alt click** on the piano roll shows or hides it, and the window has the same tick ("Show the box of the selected note"). The window button "Back to the default box" forgets a box you made smaller.
- **How big it is.** It runs from the start of the note (or of its lead-in, if it has one) to the end of its release tail. It reaches as far above the pitch line as the curve goes above it, and as far below as the curve goes below it, with at least one row each side, so a note without a curve also has a box.
- **Scaling.** Drag an edge (the small squares mark them). The **left and right edges** change the time. Their square handles sit a little outside the box (14 px), so the line of the edge itself is free: you can start a stroke exactly at the start of the note. The **top and bottom handles** sit outside the box too (14 px above the top line and below the bottom line, in the middle), so the lines stay free for dots and for drawing. These two handles change the time: the content is stretched or squeezed, and the right edge may go past the end of the note, up to the next note on the channel. The **top handle** scales only the part of the curve above the pitch line, and the **bottom handle** only the part below it, so the box can be taller on one side. **With Alt** (held when you press the handle) both together: the two end handles then both move towards or away from the middle of the box, and the top or bottom handle scales both sides by the same factor. After Apply the box fits the curve: as high above and as deep below the pitch line as the curve goes (at least one row each). A yellow preview follows the drag and the status line shows the factors. When you let go, the edit waits: the **Apply** and **Cancel** buttons appear at the top left of the roll, and the new curve is written only when you press Apply (one undo step). Wider content overwrites what is under the new box, on purpose; the edges blend in. Where the old box was and the new one is not, the pitch goes back to neutral.
- **A box without a curve** can be resized too. Nothing is written, the box just has that size.
- **A smaller box.** Shift+Ctrl+Win drag in any tool makes the box cover only that stretch.
- **Dots: warping the content.** Press (Shift+Win) on the top or bottom line, and a **dot** is added there (the cyan dot is drawn 14 px outside the line, like the other handles; grab it there to move it again); keep the button down and drag it. The square in the middle of an edge scales the whole box; the rest of the line adds dots. (A double-click does not work: REAPER does its own thing with it and inserts a note.) Dragging a dot **up or down** sets how strong the content is at that moment (the top edge scales what lies above the pitch line, the bottom edge what lies below it, separately); the straight line between the dots is the scale over time, and the ends stay at 1. Dragging a dot **sideways** moves that moment in time: the content before and after it is stretched or squeezed, so it is a time warp. **Shift+Alt+Win click** on a dot removes it. The yellow preview shows the result, and the dots are cyan squares.
- **Shifting: the round handle.** In the middle of the box is a round handle. Press it (Shift+Win) and drag: **up or down** moves the whole curve above or below the note's pitch line, **sideways** slides it later or earlier in time. The shape stays the same. While you drag, the box moves with the content, and the yellow preview shows the result. A shift always waits for **Apply** (and can be combined with scaling and dots first). After Apply the box takes the size that fits the moved content: it grows if the curve went out of it. Sliding to the left, the part that moves before the start of the note is cut off (the curve then starts at the note start); to the right it stops at the next note on the channel. A box without a curve has no handle. Because the handle sits in the middle of the box, a Freehand stroke must not start exactly there.
- **Moving only the box (Ctrl).** Hold **Ctrl** as well (Shift+Win+Ctrl) when you press an edge handle and drag: only the **box** changes, the curve is not touched and nothing waits for Apply. The left and right handles set where the box begins and ends (back to just after the previous note on the channel, on to the next note's reset); the top and bottom handles give the box more room above or below the curve. Content that falls outside the new box is simply outside the universe of the edits. Use it to make room for a lead-in or tail before you draw, or to narrow the box to one stretch.
- **Waiting, then apply.** Every box edit (an edge drag, a dot, the shift handle) is written to the **pitch bends when you let go**, so you can judge it in the CC lane and by ear, but it stays *waiting*: you can go on dragging dots and edges (each time the take is put back first and the edit is written again from the original curve). While it waits, the part of the line **inside the box** is **green** (green means: editable), the rest of the note's curve outside the box stays yellow. Everything turns yellow when you press Apply. The **Apply** button above the box finishes it (the box then takes the new shape); **Cancel** puts the bends back as they were. The status line reminds you. While an edit waits, a Freehand stroke is refused (first Apply or Cancel). After Apply the box is straight again on the new content.
- **Flat.** **Flat** makes the content of the box flat: the box of the whole note does the same as Reset to Flat (with the release tail), a smaller box is made flat only inside.
- **Buttons above the box.** In the top left corner of the roll, fixed, MPEcreator draws **Flat** and **Smooth**, and while an edit waits also **Apply** and **Cancel**. **Smooth** smooths the line inside the box with the value of the Smoothing slider in the window. Press them with the base gesture (Shift+Win and click), like everything else in the roll.
- **Other ways.** The window has the same three commands as buttons, and the small scripts `MPEcreator_ApplyBox.lua`, `MPEcreator_CancelBox.lua` and `MPEcreator_FlatBox.lua` can be put in the MIDI Editor section of the Action List with a shortcut of your choice.
- **The box is the universe.** It belongs to the selected note, and only the stretch inside it is edited. A stroke that lies partly outside the default box is cut at its edges; a stroke entirely outside it does nothing, and the status line says to widen the box. The default box runs from the lead-in (if the note has one) to the end of the release tail. The box may start before the note, down to just after the previous note on the channel.

## The same keys in every tool

Two keys have the same meaning in the tools that edit a stroke or a curve (Freehand, Reset to Flat and Points). Glide has its own gestures, described above. **Ctrl** makes the box: drag across a stretch of the note and the box takes that size; the tools then work only inside it. **Alt** decides which way: without it, you add or set something; with it, the opposite (smoother, weaker, a handle removed). Shift+Win is always the base.

| | Shift+Win | Shift+Ctrl+Win | Shift+Alt+Win | Shift+Ctrl+Alt+Win |
|---|---|---|---|---|
| | the tool's action | make the box | the opposite | the opposite, in the box |
| **Freehand** | draw the curve | drag across: make the box; the next stroke replaces only what is inside it | draw: the line is smoothed (by the slider) | draw: smoothed, only inside the box |
| **Reset to Flat** | click: all bends and the release tail removed | drag across: make the box; the next click flattens only the box | the same as plain | the same as with Ctrl |
| **Points** | click: handles; drag a handle or a segment; drag away to draw; double-click adds a handle | draw: only that stretch is replaced | click on a handle: delete it | the same as with Ctrl |

## The modifier keys

MPEcreator listens for a mouse button together with modifier keys. Choose one in the window.

| Choice | Keys | Notes |
|---|---|---|
| Shift+Win | Shift, Win and the left button | The default. The Win key is free in REAPER by default. Needs your window manager to leave Win+drag alone. Alt-smoothing, Alt-click on a handle and Ctrl for drawing only where you draw all work. |
| Win key | Win and the left button | The same, with Shift left out. |
| F-key | One F-key (F5 by default) and the left button | For **Windows and Mac users**, where the Win key is not free. See below. |
| Ctrl+Alt | Ctrl, Alt and the left button | Needs Preferences, Editing Behavior, Mouse Modifiers, the contexts of the MIDI editor (piano roll and note), set to "No action" for this combination. No Alt-smoothing, no Alt-click and no Ctrl for drawing only where you draw. |

### The F-key choice (for Windows and Mac users)

The Shift+Win gesture needs a free Win key, which Linux has and Windows and macOS do not (Windows keeps it for the system, the Mac has no Win key, and REAPER reads Cmd as Ctrl). So there is a fourth choice in the Settings tab, **F-key**: hold one function key and press the left mouse button. Because only one key is the base, **Ctrl** (make the box), **Alt** (the opposite) and **Shift** stay free: Shift + the F-key + click shows or hides the box, in place of Win+Alt click. The slider chooses the key, F1 to F19; the default is F5. The choice is remembered.

Pick an F-key that REAPER and the system do not use: look in the MIDI editor section of the Actions list for the key, and keep F1 (help) and the keys your desktop uses. **On a Mac** the top row of the keyboard is usually brightness and volume until you hold **fn**, or until you switch on "Use F1, F2, etc. keys as standard function keys" in the keyboard settings; some F-keys also have system shortcuts (Mission Control and so on). External keyboards and the keys F13 to F19 (on extended keyboards) are free. **Known problem:** REAPER itself uses the F-keys (an F-key loads a screenset, Shift + an F-key saves one), so Shift + the F-key + click opens REAPER's "Save screenset" dialog; unbind the screenset shortcuts in the Actions list (Main section) for your F-key, or choose another key. This is being looked into. **Mouse table:** REAPER does not know an F-key as a mouse modifier, so it still handles the click as a plain click (see Setting REAPER's Mouse Modifiers); the F-key choice is therefore experimental. The F-key choice is made for Windows and Mac users and has not been tried outside Linux; on Linux it also works, and it saves changing the window manager's modifier.

On KDE the window manager moves a window when you hold a modifier and drag. If the REAPER window moves, change the "Modifier key" in System Settings, Window Management, Window Behavior, Window Actions to a key you do not use here.

### Setting REAPER's Mouse Modifiers (do this once)

**Why.** MPEcreator only *watches* the mouse and the keys; it cannot stop REAPER from reacting to them. REAPER has its own action for most combinations of a mouse button and modifier keys in the MIDI editor: a plain left drag over a note moves it, a drag on its edge resizes it, a drag over empty space draws a selection box, a double-click inserts a note, and so on. If the combination you use for MPEcreator also has an action in REAPER, **both** happen: your curve is drawn and the note is moved, resized or changed. To prevent it you tell REAPER that your combinations do **nothing**. This is a setting of REAPER, not of MPEcreator, and it is kept in your REAPER settings for every project.

**Where.** In REAPER choose *Options > Preferences* (Ctrl+P), then **Editing Behavior > Mouse Modifiers**. The page has a drop-down called **Context** at the top. Each context is a part of REAPER's windows: the list below it shows every mouse gesture of that context (left click, left double-click, left drag, and the same with each combination of Ctrl, Shift, Alt and Win), and for each one the action it performs. The names of the contexts and rows differ a little between REAPER versions; look for the ones named here.

**The contexts to change.** Three contexts of the MIDI editor matter, and you must set the rows in **each** of them:

- **MIDI piano roll** (the empty space and the background of the roll),
- **MIDI note** (the middle of a note),
- **MIDI note edge** (the left and right ends of a note).

**What to set, for the key choice you use.** In every one of the three contexts, find the rows for the combinations below, for the **Left drag** and for the **Left click** (and if the list has one, also the **Left double click**), select the row and choose **No action** in the drop-down that shows its action.

| Your choice in the Settings tab | Set these combinations to No action |
|---|---|
| **Shift+Win** (the default) | Shift+Win, Shift+Ctrl+Win, Shift+Alt+Win, Shift+Ctrl+Alt+Win, and Win+Alt (this one shows or hides the box) |
| **Win key** | Win, Ctrl+Win, Alt+Win, Ctrl+Alt+Win |
| **Ctrl+Alt** | Ctrl+Alt (nothing else; no Alt-smoothing, no Ctrl for the box) |

That is up to five combinations, times left drag and left click, times three contexts. It takes a few minutes. If your REAPER does not list a combination, it has no action there and nothing needs to be done for it.

**What you will still see.** REAPER always **selects** the note you press on, even when its action is No action. This is wanted: it shows which note you work on, and the white box and the Glide tool use the selected notes. The note itself must not change: not move, not get longer or shorter.

**How to check.** Switch MPEcreator on, hold your gesture and press on a note, then let go without moving the mouse. Then do the same with a small drag. The note must stay exactly where it was. If it moves, gets longer or shorter, is split, or a new note appears, one of the rows is still bound: go back to the table and check the combination that you were holding, in the context where it happened (a press in the middle of a note is the MIDI note context; on an end of a note, MIDI note edge; on empty space, MIDI piano roll). Ctrl+Z puts the note back.

**What you lose.** The combinations you set to No action no longer do their normal job in the MIDI editor (for example Shift+click to extend a selection, if you use a key combination with Shift). Everything else is as before. You can restore a row any time by choosing its old action again. If you want to see what a row did, look it up before you change it, and write it down.

**On Linux only: the window manager.** KDE and some other desktops move a window when you hold a modifier key and drag. If the whole REAPER window moves when you use your gesture, change the modifier of the window manager (in KDE: System Settings, Window Management, Window Behavior, Window Actions, "Modifier key") to a key you do not use here.

**The F-key choice and the mouse table.** REAPER's mouse table has no row for an F-key, so REAPER does not know that it is held: it treats the click as a plain left click and **moves or selects the note as usual**. For that reason the F-key choice does not work well yet (see The F-key choice above) and is experimental. Also keep in mind that REAPER uses the F-keys itself, as keyboard shortcuts: look in the Actions list, in the Main and MIDI editor sections, for the F-key that you choose.

## Undo

Every edit is one REAPER undo step: Ctrl+Z takes it back and Ctrl+Shift+Z brings it back. The faint curves and the handles follow.

## Things to know

- MPEcreator edits the **active take** of the MIDI editor.
- The cyan box must sit on the note. If it does not, move Offset X and Offset Y. In the time view of the editor (View, Time base, Project time) MPEcreator follows the same mapping as in the beats view. The line "editor time base" in the window shows which one it reads.
- The pitch bend range is the setting of your instrument. MPEcreator cannot read it, so set the same number in the window.
- The window forgets its settings when you close it, except the pitch bend range, the order of the glides, the Lift preset number, the modifier choice and the F-key.
- A glide replaces the bends of the note that glides. If that note has a curve of its own from another tool, make the curves first and the glides after; Cancel gives the old curve back.
- A glide ignores the Release time and writes no jump back to neutral: it stays on the pitch it arrived at, and the next note on that channel resets the pitch itself.
- A dense curve, such as a played-in bend, is simplified when you edit it with Points and commit.
- Handles that were not drawn with MPEcreator are built from the MIDI and are an approximation.
- The yellow line shows the whole curve of the note as it is stored: the lead-in before the note, the note itself and the release tail. When you correct a part with a time selection or Shift+Ctrl+Win, the lead-in and the tail stay as they are.
- A curve before the note start or after its end belongs to that note: it is replaced when you draw the note again. MPEcreator stops it at the previous and the next note on the same channel.
- The note you press on is selected, and stays selected afterwards, so you see which note you work on. A selected note is also the one MPEcreator uses when the mouse is not over a note.
- Looking at a note changes nothing. A note is only rewritten when you press on it with the gesture.

## If something goes wrong

| What you see | What to check |
|---|---|
| The REAPER window moves when I drag | Your window manager takes Win+drag. Change its modifier key (see The modifier keys). |
| Nothing happens | The window must say On, the MIDI editor must be open, and the mouse must start over a note (or a note must be selected). |
| My line jumps to unexpected places | Snapping pulls points to the corners of notes. Lower the snap distance or untick the snap checkbox. |
| The cyan box is off the note | Move Offset X and Offset Y until it fits. |
| The wrong note is changed | A selected note is used when the mouse is not over a note. Click on the note you want. |
| A note jumps to another channel | It overlapped another note, or it was on channel 1. See Channels. |
| "refused: no free member channel" | The take has no member channel without notes or events. Remove some, or untick the member channels box. |
| The curve is too big or too small in the sound | The pitch bend range in the window must match the instrument. |
| The edit changes the whole note | Tick "Only inside the time selection" and set a selection, or make a box with Shift+Ctrl+Win. |
| The time selection edit is refused | The selection does not touch the note. |
| A lane button does nothing | Press it with Shift+Win and a click. Lift needs a saved lane preset first (see The lane buttons). |
| A glide line floats away from its note | The channel still held a pitch from an earlier note. Press Glide! or a preset: every note of the glide is reset to 0. |
| The window shows an error message | Copy it and report it. REAPER's ReaScript console shows more. |

## Other systems

MPEcreator is written for Linux and has only been tried there. It uses js_ReaScriptAPI and ReaImGui, which exist for Windows and macOS too, and its core is plain Lua. For the keys, use the **F-key** choice in the Settings tab (see The modifier keys). Not tried elsewhere, and probably different: the Win key as a modifier (Windows keeps it for itself, and on macOS the keys are numbered differently), the screen position of the piano roll (the Offset X/Y sliders were found on Linux), whether the overlay drawing (JS_Composite) behaves the same, and where REAPER keeps `reaper-mouse.ini` for the mouse modifier setting. Until it is tried there, treat it as Linux only.
