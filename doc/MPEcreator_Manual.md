# MPEcreator

## Contents

- What MPEcreator does
- What you need
- Where it comes from
- The idea in one minute
- A first run
- The window
  - The main page
  - Settings
  - History
- Shortcut card
- The box
  - What the box is
  - Changing the box
  - Waiting, then Apply
  - The red end point
  - Example: from the end of a stroke to a later note
- The buttons on the roll
  - Clear curve
  - The lane buttons: CC74, Pressure, Velocity, Lift
- Freehand
- Points
- Importing a curve from ReaCat or ReaNvelopes
- Editing part of a note
  - The time selection
  - Shift+Ctrl+Win: make the box
  - The edit session and its steps
  - The selection
  - Alt-smoothing
- Connect notes
  - Two views of one curve
  - Connect!
  - The seeds, Reach and the shapes
  - The red line
  - Bending a glide
  - Waiting, Apply and Cancel
  - The history of Connect notes
  - Channels are checked for you
- Snapping to the corners of the notes
- Channels and resets
  - Moving notes by hand
- The preview of all curves
  - Colours of the channels
- The keys
  - The same keys in every mode
  - The modifier keys
  - The F-key choice (for Windows and Mac users)
  - Setting REAPER's Mouse Modifiers (do this once)
- Settings
  - Keys, range and channels
  - Freehand / Points
- MPEcreator and ReaSnap
- Undo
  - Ctrl+Z or the History page
- Things to know
- If something goes wrong
- Other systems

## What MPEcreator does

MPEcreator lets you draw the pitch of a single note, right on top of REAPER's own MIDI editor. You hold a key combination, press the left mouse button on a note and drag: the line you draw becomes the pitch curve of that note. Up raises the pitch, down lowers it, and the curve is stored as ordinary MIDI pitch bend. Nothing is added to the project that REAPER cannot play without MPEcreator.

Every note gets its own pitch bend, because MPEcreator puts each note on its own MIDI channel when needed. This is how MPE (MIDI Polyphonic Expression) works: a chord can have one note gliding up while the others stay still. It needs an instrument that understands per-note pitch bend.

MPEcreator is a script for REAPER. It was written and tried on **Linux** with KDE; other systems are not tried yet (see Other systems). It was called ReaMPE until 9 December 2026. It has three tools, which you choose in the window:

- **Freehand**: draw the curve with the mouse, with an optional smoothing.
- **Points**: a curve with handles, which you move, bend, add and delete.
- **Connect notes**: connect one note to another, as a legato: the pitch of the first note bends to the pitch where the second note starts, so the two flow into each other (a portamento, by contrast, moves one pitch to another without playing the second note). Select several notes and press **Connect!**: the notes are connected by chance, with seeds you can keep or roll again, and you shape each glide with presets or with the arrow handle on its red line.

Freehand and Points work on the **white box** around a selected note: in it you stretch, shift, scale and warp the curve, you draw, you import curves from ReaCat and ReaNvelopes, and nothing is final until you press **Apply**. Buttons on the piano roll itself (Edit, Apply, Cancel, Clear curve, Smooth, Copy, Paste, Undo, Redo) do the work, and seven buttons at the top right help: Connections? (in Connect notes: Freehand?) shows the other view of the curves while you hold it, Ch? shows the channel of each selected note while you hold it, Pitch, CC74, Pressure, Velocity and Lift show those lanes under the roll.

A vibrato is not a tool of MPEcreator: use the LFO of the instrument, an envelope or REAPER's own LFO, or import a vibrato curve from ReaCat or ReaNvelopes.

In MPE terms: the pitch bend is the glide, CC74 the slide, channel pressure the press, the note-on velocity the strike and the note-off velocity the lift. MPEcreator draws the glide; the other four you draw with REAPER's own lanes.

You can change a whole note, a part of a note given by REAPER's time selection, a stretch inside the white box (the selection), or only the stretch you draw over. Every written step is one REAPER undo step.

## What you need

- REAPER, with the **js_ReaScriptAPI** extension and **ReaImGui** (both from ReaPack).
- The MIDI editor in the standard piano roll mode, with all pitch rows visible.
- An instrument that plays per-note pitch bend, set up as an MPE lower zone: manager channel 1, member channels 2 to 16. MPEcreator writes bends on the member channels.
- The pitch bend range of that instrument. MPEcreator assumes 48 semitones. If your instrument uses another range, set it in Settings (see Pitch bend range).
- **An MPE instrument in REAPER: Amaranth.** The patched version of Saike's granular synth Amaranth, in the JSFX repository, has an MPE mode. Ctrl+click its MPE box (under the Seed box) to set ±48, the range MPEcreator assumes. Each channel is then one note: Amaranth follows its pitch bend, velocity, pressure and Lift, and its CC74 opens Filter 1 for that note when the small box next to Filter 1's Cutoff is set to M. See the chapter MPE in the Amaranth manual.
- **REAPER's mouse settings, changed once.** MPEcreator listens for a mouse button together with modifier keys (Shift+Win by default). REAPER must not react to those combinations itself: in Options > Preferences > Editing Behavior > Mouse Modifiers, set them to No action in the three contexts of the MIDI editor. Which combinations, for which key choice, is in Setting REAPER's Mouse Modifiers, under The keys. On Linux the window manager must leave the combination alone too.
- **Keyboard shortcuts, if you want them.** MPEcreator.lua starts from the Action List; there you can give it a key of your own. The small scripts MPEcreator_ApplyBox.lua, MPEcreator_CancelBox.lua and MPEcreator_FlatBox.lua do what Apply, Cancel and Clear curve do: load them in the MIDI Editor section of the Action List and give them keys of your choice.
- **Made with MPE in mind, not limited to it.** MPEcreator writes the bends per channel and gives a note its own channel when it needs one, as MPE does. Nothing stops you from using it another way, for example with a different instrument on every MIDI channel: each channel then bends its own instrument. Keep in mind that MPEcreator may move a note to another channel (see Channels and resets); when the channel decides the sound, tick **Never move notes to another channel** in Settings. That holds in every mode, Connect notes included. For one curve on one channel of a single instrument, ReaCat's Send To MIDI CC is the simpler way: it writes a curve into the CC lane last clicked in the MIDI editor, pitch bend included.

MPEcreator does not set up the instrument. It only writes the MIDI.

## Where it comes from

MPEcreator was inspired by reaper-mpe, a REAPER extension for Windows and macOS that draws per-note pitch curves in the MIDI editor. It showed that such a curve can be drawn over the piano roll and written as MPE pitch bend. MPEcreator is a separate work: a new script in Lua, written from scratch for Linux, with its own design. None of the code of reaper-mpe is used. A few facts about how REAPER lays out its editor (the editor view in the item chunk, the default range of 48 semitones, the offset of 62 pixels on the author's system) were found by looking at how reaper-mpe deals with them.

MPEcreator has a great deal that reaper-mpe does not have: the smoothing slider and Alt-smoothing, drawing inside a time selection or only where you draw, drawing past the end of the note for the release, an automatic return to neutral, a pitch bend range setting, a preview of all curves, the white box with Apply and Cancel, the Points tool, curves imported from ReaCat, the lane buttons, and Connect notes with its automatic channel assignment and its connections by chance.

## The idea in one minute

When MPEcreator is on, it draws a thin layer over the piano roll. You see these lines:

- A **cyan frame** on the note under the mouse. It shows where MPEcreator thinks the note is. The line through the middle is the neutral pitch: a curve on this line means no bend.
- A **white box** around the note you selected. It is the universe of that note's curve (see The box).
- A **green line** while you drag, and while something waits for Apply: a line that can still be edited.
- A **yellow line** once it is written and fixed. It shows for every selected note that has a bend, all the time: select a note (in REAPER, or by pressing on it with the gesture) and its curve, with the lead-in before the note and the release tail after it, shows in yellow, on top of the curves of the other notes. (With a note color map set in REAPER, every curve takes the colour of its channel instead: see Colours of the channels.)
- **Colored curves** on every note that has a bend (grey without a note color map), so you can see all the curves in the take at once (see The preview of all curves).
- A **cyan dashed box** inside the white box: the selection (see The selection).
- A **red line with an arrow** over every selected note in Connect notes: the glide that connects the note to a later note. Its end spot moves up and down, and the arrow in the middle bends the line (see The red line).

A curve is measured in piano roll rows from the middle of the note: one row up is one semitone up, as long as the Pitch bend range in Settings is the same as the range of your instrument. That is why this setting matters.

## A first run

1. Check the keys. The default gesture is Shift+Win (Linux) with the left mouse button. Your window manager must leave it alone, and REAPER's own mouse actions on that combination must be set to No action or check that they show no action at all (see Setting REAPER's Mouse Modifiers, under The keys).
2. Open a MIDI item with a few notes in the MIDI editor.
3. Run MPEcreator.lua from the Action List. A small window opens and keeps running. Closing the window stops MPEcreator.
4. Hover over a note. The cyan frame must sit on the note. If not, open Settings in MPEcreator and move Offset X and Offset Y until it does (Offset Y is 62 by default).
5. Select the note with Shift+Win and a click. The white box shows around it.
6. Hold Shift and Win, press the left mouse button inside the box and drag. A green line follows the mouse. Let go: the curve is written, still green, and waits.
7. Press the blinking **Apply** at the top left of the roll (Shift+Win and click). The line turns yellow.
8. Play the note. You hear the pitch follow your line.
9. Press Ctrl+Z to take it back. Every written step is one undo step.

## The window

The window is 350 by 400 pixels and keeps that size on every page and in every mode, so it does not jump when you switch. In MPEcreator, hover over a control and a tooltip tells what it does. The title bar shows the state of MPEcreator by its colour: **yellow** while MPEcreator is on, **blinking green** while a box edit is open (after Edit, or while you drag a handle), **cyan** while a selection exists (see The selection). When ReaSnap opens the window, the title says **MPEcreator #1**, #2 and so on, so that you can tell several windows apart.

The window has three pages: the main page, **Settings** and **History**. The **Settings** button at the top right and the **History** button left of it open them; each has a **<** button in its top left corner that goes back to the main page. Settings and History scroll when their content is longer than the window.

### The main page

- **On.** Switches MPEcreator on and off. When it is off the layer is removed and the MIDI editor works as before.
- **The mode.** A yellow circle with a dropdown (**Freehand** or **Points**; the dropdown remembers which of the two you used last, until you close MPEcreator; it starts in Freehand) and a red circle with **Connect notes**. The circle shows which one is chosen. Clicking the text of a circle chooses it too.
- **Freehand and Points** show the **Smoothing (%)** slider, the **Reduce points (%)** slider and the **Import curve** menu. Smoothing belongs to Freehand strokes and is greyed out in Points; Reduce points belongs to Points and is greyed out in Freehand.
- **Connect notes** shows the three seeds with their Dice buttons, **Unconnected (%)**, **Reach**, the five shape buttons, **Dice all**, the order of the notes (**by pitch** or **by selection order**) and the **Connect!** button (see Connect notes).
- **The status line.** The red text at the bottom, centred, tells what MPEcreator did, or why it refused. When there is no message the box shows a faint grey X, so you see that the space is empty on purpose.

### Settings

The Settings page holds what you set once; see Settings for every item.

### History

The History page lists the steps you can go back and forth between: in Freehand and Points the steps of the edit session (see The edit session and its steps), in Connect notes the steps of the connections (see The history of Connect notes). The title says which one it is: **Edit** or **Connect notes**. Each step names the note it was made on, with its channel ("C4 ch2   handle moved"), or the number of notes when several were selected ("3 notes   Connect! ..."). Click a step to go there. Undo, Redo, Apply and Cancel are on the page too. When there are no steps, the page says so. The red status box under the list is the same as on the main page.

## Shortcut card

The gestures on one page. The base is **Shift+Win** with the left mouse button (in Settings you can choose Win, Ctrl+Alt or an F-key instead: then read that wherever Shift+Win stands; with Ctrl+Alt, Win takes the place of Ctrl and Shift the place of Alt). Click = press and let go without moving; drag = press and move. The details are in the chapters after this one.

**Every mode**

| You want to | Keys | Good to know |
|---|---|---|
| Select one note (its white box shows) | Shift+Win click on the note | Its channel is checked at once |
| Press a button on the roll | Shift+Win click on the button | |
| Take back an edit after Apply | Ctrl+Z | One Ctrl+Z per written step; Ctrl+Shift+Z brings it back |
| See the other view of the curves | Hold Connections? (in Connect notes: Freehand?) at the top right | Nothing is written; let go to go back |

**Edit mode (Freehand and Points)**

| You want to | Keys | Good to know |
|---|---|---|
| Start edit mode | **Edit** button | A stroke, Import, Paste, Clear curve and Smooth start it by themselves |
| Go back one step | **Undo** button | **Redo** shows up when there is a step to go forward to |
| Go to any step | **History** button, click the step | |
| Keep everything | **Apply** button | |
| Throw the whole session away | **Cancel** button | |

**The white box** (press Edit first)

| You want to | Keys | Good to know |
|---|---|---|
| Stretch or squeeze the curve in time | Shift+Win drag the left or right edge handle | With Alt: both ends together |
| Scale the curve from the other edge | Shift+Win drag the top or bottom handle | With Alt: both edges |
| Shift the curve | Shift+Win drag the round handle in the middle | |
| Add a dot | Shift+Win press on the top or bottom line, drag | |
| Remove a dot | Shift+Alt+Win click on it | |
| Move only the box, not the curve | Shift+Ctrl+Win drag an edge handle | Also outside edit mode |
| Make a new white box | Shift+Ctrl+Win drag, starting outside the white box | |
| Get the default box back | Shift+Ctrl+Win click | When no selection is shown |

**The selection** (press Edit first)

| You want to | Keys | Good to know |
|---|---|---|
| Make a selection in the white box | Shift+Ctrl+Win drag inside the white box | Stroke, Smooth, Clear curve, Import and Copy then act only inside it |
| Move one of its edges | Shift+Ctrl+Win drag within 8 px of a cyan edge | |
| End it | Shift+Ctrl+Win click | Apply, selecting another note or pressing the red end point ends it too |

**The red end point** (press Edit first)

| You want to | Keys | Good to know |
|---|---|---|
| Move the end of the curve | Shift+Win drag the red dot up or down | It snaps onto the pitch of another note nearby, or onto a whole semitone |
| Connect the end to a later note | Shift+Win+Alt on the red dot, then Shift+Win+Alt on the note | Freehand only. A cyan ring shows the connection |
| Detach a connection | Select the note, then Shift+Win+Alt on the note it is connected to | Freehand only, also outside edit mode. The curve stays |

**Freehand**

| You want to | Keys | Good to know |
|---|---|---|
| Draw a curve | Shift+Win drag inside the white box | Green until Apply |
| Smooth a part while drawing | Hold Alt during that part | With Ctrl+Alt as base: Shift instead of Alt |
| Replace only a stretch | Draw over less than 90 % of the curve of a note that has one | The ends blend into the old curve |
| Smooth the box or the selection | **Smooth** button | How much: the Smooth slider in Settings |

**Points**

| You want to | Keys | Good to know |
|---|---|---|
| Move a handle | Shift+Win drag it | Edit first |
| Bend a segment | Shift+Win drag the curve between two handles | |
| Add a handle | Shift+Ctrl+Win click the curve | Edit first; keep dragging to place it |
| Delete a handle | Shift+Alt+Win click it | With Ctrl+Alt as base: Shift instead of Alt |
| Draw a new curve | Shift+Win drag away from the curve | |

**Connect notes**

| You want to | Keys | Good to know |
|---|---|---|
| Select the notes | Ctrl+click or a rectangle (REAPER); Shift+Win click one at a time for the order "by selection order" | |
| Connect them | **Connect!** button | Seeds, Reach, Unconnected and the shapes decide how |
| Set where a glide ends | Shift+Win drag the end spot up or down | It clicks onto the ring |
| End on the next note's pitch | Shift+Win click the end spot | |
| Bend a glide | Shift+Win drag the arrow: up or down how much, sideways where | It clicks onto the middle and onto 2/3 |
| Remove a glide | Shift+Win click the arrow | |
| Give all glides one shape | A preset button | |
| Make the notes flat | **Clear curve** | Their connections are forgotten too |

## The box

Select one note, and a white box appears around its curve. The box shows what Freehand and Points work on and lets you scale it. (Connect notes has no box.)

### What the box is

- **When it shows.** Whenever exactly one note is selected (REAPER selects the note you press on) and MPEcreator is on, the box is there. It cannot be switched off. With several notes selected there is no box, and there is none in Connect notes. The button "Back to the default box" in Settings forgets a box you made smaller.
- **The universe of the curve.** The white box is not the note. It is the universe of the curve of that note, and it can be bigger: it can start before the note, it can reach far past the end of the note, and it can even lie completely behind the note and bend only the tail. The tools work inside it, and what lies outside it is left alone. A stroke that lies partly outside the box is cut at its edges; a stroke entirely outside it does nothing, and the status line says to widen the box. To edit a smaller stretch inside the box, use the selection (see The selection).
- **How big it is.** The box runs from one tick before the note (or from its lead-in, if it has one) to the end of the note, or to the end of its release tail. The tick before the note is there so that a bend can have its value before the note starts; the sound then does not jump from the middle line. It may start earlier, down to just after the previous note on the channel, and it may run on up to the next note's reset. It reaches as far above the pitch line as the curve goes above it, and as far below as the curve goes below it, with at least one row each side, so a note without a curve also has a box. A note at the very first tick of its MIDI item has no tick before it (see Tick in front).
- **Edit mode: dashed and solid.** The box and its line are in one mode. When you select a note, the white box and the yellow line show and nothing happens: you are not in edit mode, the border is solid, the handles do nothing and the **Apply** button is dim. Press **Edit** (the first button on the roll): the border turns dashed, the line turns green and the Edit button blinks, because you are in edit mode but have changed nothing yet. Make a change (drag a handle, a dot or the round handle, or draw a stroke): from then on **Apply** blinks, and Cancel appears next to it. Press Apply and edit mode is off: the line is yellow again and the box solid. Press Edit again before you have changed anything and you leave edit mode too. A Freehand stroke, an import, a paste or thinned points in Points also put you in edit mode by themselves (green, Apply blinks). While you are in edit mode a stroke can make the default box wider; a solid box keeps its size, and a stroke that goes past its edge is cut off there.
- **Green and yellow.** Green is a line that can still be edited, yellow is a line that is written and fixed (or the colour of the note's channel, see Colours of the channels). In a box without a curve, the flat line on the pitch of the note is green while the box is dashed and yellow when it is solid.
- **Blinking.** In edit mode one button blinks: Edit as long as nothing has changed, then Apply (also when the mouse rests), and the title bar of the window blinks green with it, until you press Apply or Cancel.
- **The default box widens with a Freehand stroke:** to the right up to the reset before the next note on the channel, to the left back to the end of the previous note on the channel. Beyond that the stroke is cut. A box you made yourself with Shift+Ctrl+Win and a drag never grows.

### Changing the box

- **Scaling.** Drag an edge (the small squares mark them). The left and right edges change the time. Their square handles sit a little outside the box, so the line of the edge itself is free: you can start a stroke exactly at the start of the note. The left and right edges stretch or squeeze the content in time, and the right edge may go past the end of the note, up to the next note on that same channel. The top and bottom handles sit outside the box too, so the lines stay free for dots and for drawing. The top and bottom handles scale the curve from edge to edge: the edge you do not drag stays where it is, and every value in between moves in proportion, so a straight line stays straight (also when it crosses the pitch line). The box can then be taller on one side. In a box without a curve each side is scaled from the pitch line, so the flat line stays on the pitch. With Alt (held when you press the handle) both together: the two end handles then both move towards or away from the middle of the box, and the top or bottom handle moves both edges by the same factor. After Apply the box fits the curve: as high above and as deep below the pitch line as the curve goes (at least one row each). A green preview follows the drag and the status line shows the factors. Wider content overwrites what is under the new box, on purpose, with hard edges. Where the old box was and the new one is not, the pitch goes back to neutral inside the note; after the note-off the last value holds and the release follows.
- **A box without a curve** can be resized too. Nothing is written, the box just has that size.
- **A smaller box.** In edit mode, Shift+Ctrl+Win and a drag that starts outside the white box makes a new box over that stretch; a drag inside the white box makes a selection (see The selection). A Shift+Ctrl+Win click without a drag gives the default box back.
- **Dots: warping the content.** Press (Shift+Win) on the top or bottom line, and a dot is added there (the cyan dot is drawn just outside the line, like the other handles; grab it there to move it again); keep the button down and drag it. The square in the middle of an edge scales the whole box; the rest of the line adds dots. (A double-click does not work: REAPER does its own thing with it and inserts a note.) Dragging a dot up or down sets how strong the content is at that moment (a dot on the top edge moves the top edge there, a dot on the bottom edge the bottom edge, and the curve at that moment is stretched from edge to edge); the straight line between the dots is the scale over time, and the ends stay at 1. Dragging a dot sideways moves that moment in time: the content before and after it is stretched or squeezed, so it is a time warp. Shift+Alt+Win click on a dot removes it. The green preview shows the result, and the dots are cyan squares.
- **Shifting: the round handle.** In the middle of the box is a round handle. It is full size in edit mode after Edit or a handle drag, and while you point at it or drag it; otherwise (for example after Smooth) it is small until the pointer comes near. Press it (Shift+Win) and drag: up or down moves the whole curve above or below the note's pitch line, sideways slides it later or earlier in time. One drag goes one way only: how you start decides it (mostly up or down: pitch only; mostly sideways: time only), and it holds until you let go. For both, drag twice. The shape stays the same. While you drag, the box moves with the content, and the green preview shows the result. A shift always waits for Apply (and can be combined with scaling and dots first). After Apply the box takes the size that fits the moved content: it grows if the curve went out of it. Sliding to the left, the part that moves before the start of the note is cut off (the curve then starts at the note start); to the right it stops at the next note on the channel. A box without a curve has no handle. Because the handle sits in the middle of the box, a Freehand stroke must not start exactly there.
- **Moving only the box (Ctrl).** Hold Ctrl as well (Shift+Win+Ctrl) when you press an edge handle and drag: only the box moves, the curve is not touched while you drag, and the box becomes dashed. The left and right handles set where the box begins and ends, the top and bottom handles give the box more room above or below the curve. The edge snaps onto the start or end of a note within the Snap distance (a thin red vertical line shows it). Use it to make room for a lead-in or tail before you draw, or to narrow the box to one stretch.
- **Apply erases what is outside.** When you press Apply (in edit mode) after moving only the box, every bend of the note's curve that lies outside the box is erased. The note starts neutral, with one neutral bend a tick before it, and the curve stays neutral up to the box. What is inside the box stays exactly as it was. If you move the box completely behind the note, the bend over the note is therefore erased and only the tail inside the box remains. One Undo brings it all back. A box that already covers the whole curve changes nothing. To edit only a stretch and keep the rest, use the selection instead.

### Waiting, then Apply

Every box edit (an edge drag, a dot, the shift handle) is written to the pitch bends when you let go, so you can judge it in the CC lane and by ear, and becomes a step of the edit (see The edit session and its steps): you can go on dragging dots and edges, and each drag starts from the result of the one before. While you are in edit mode the whole line of the note is green. It turns yellow (or the colour of its channel) when you press Apply. The Apply button finishes it (the box then takes the new shape); Cancel puts the bends back as they were. The status line reminds you. While an edit waits you are in edit mode, for the box and the line together: you can correct the green line at once by drawing a Freehand stroke on it. The box stays dashed and the line stays green until you press Apply, which fixes both. Cancel takes everything back to before the edit. After Apply the box is straight again on the new content.

A box that has no curve takes its new size when you let go of a handle. Nothing is written, because there is no curve yet, but the box stays dashed and waits for Apply, like any other box edit.

**Edit first, then the handles.** The handles of the box (the square edge handles, the dots on the top and bottom lines and the round handle) do nothing outside edit mode: press **Edit** first. In edit mode a click on a handle only selects it and moves nothing: the handle starts to follow once the pointer is about 5 pixels from where you pressed, and then follows the distance you move, without a jump. Box and curve stretch together, and the curve is green. You can also correct the green line by drawing a stroke on it: the box stays dashed. Apply fixes both again at the new size. Cancel gives the old box and the old curve back. Edit and Apply without a change write nothing. (With Shift+Ctrl+Win the four edge handles still move only the box, also outside edit mode; they show while you hold Ctrl.)

### The red end point

In Freehand and Points a small red dot sits on the right edge of the box, at the value of the curve there. It grows when the pointer comes near. Like the box handles, it only works in edit mode (press Edit first); outside edit mode you cannot move it or start a connection from it. It belongs to the white box, the canvas: while a selection (cyan) is shown inside the box, the dot stays on the right edge of the white box, and pressing it ends the selection first.

- **Moving it.** Drag it up or down: the dot snaps onto the pitch of another note within the Snap distance, or else onto a whole semitone, and a thin red line shows the pitch it is on. Let go and a line runs from the end of your curve to the dot, waiting for Apply. In Points the last handle is the end point.
- **The box edge.** If you drag a box edge, it snaps onto the start or end of any note nearby (a thin red vertical line shows it), so a curve can end exactly where the next note starts.
- **Connecting to a note.** Point at the red end point, press Shift+Win+Alt and click it: the dot flashes red and white, and the status line asks for the note to connect to. Then press Shift+Win+Alt and click that note. The right edge of the box moves to the start of that note (or two ticks before the next note on the same channel), and the curve runs from its last bend to the pitch of that note at its start, including a bend the note already has there. The result waits for Apply, green. Cancel takes it back. Any other click cancels the connection, so does selecting another note. It is refused, with a message, if the note starts before the start of the box, or if its pitch is outside the bend range. Freehand only.
- **The connection stays.** When you press Apply, the connection is stored with the MIDI item, so it is still there when you open the project again. A cyan ring round the red end point shows that this end is connected. If you stretch or shift the box afterwards and press Apply, the end of the curve goes back onto the destination note by itself, without another Apply.
- **Detaching.** Select the note with the connection, then Shift+Win+Alt and click the destination note. The connection is removed, the curve stays as it was written, and your first note stays selected.
- **Good to know.** The destination note is not changed: it keeps its channel and its pitch. If you move the destination note or change its pitch, the curve does not follow; the status line says the destination is gone, and you can detach.
- **One kind of connection for both modes.** A glide made in Connect notes that arrives on the pitch of its note is a connection too, stored the same way. Select that note in Freehand and its red end point has the cyan ring; select it alone in Connect notes and it glides to the note it is connected to (also one made in Freehand), not simply to the next note in time. A glide whose end spot you put elsewhere is no connection, and an older connection of that note is forgotten. Clear curve (in both modes) forgets the connection of the note they clear. Cancel takes a connection back together with its curve.

### Example: from the end of a stroke to a later note

Three notes: the first has a stroke, the second starts where the first ends, the third starts later. You want the end of the first note's curve to go to the third note, without scaling the stroke you drew. There are two ways.

**A straight line to the third note (a connection).**

1. Select the first note and press **Edit**.
2. Press Shift+Win+Alt on the red end point. The dot flashes.
3. Press Shift+Win+Alt on the third note.
4. Press **Apply**.

The right edge of the white box moves to the start of the third note. The stroke stays as it is up to its last bend, and a straight line runs from there to the pitch of the third note. The stroke is not scaled. The cyan ring shows the connection; if you move the box later, the end goes back onto that note.

**A line you draw yourself.**

1. Select the first note and press **Edit**.
2. Hold Ctrl and drag the right edge handle (the orange square) to the start of the third note. With Ctrl only the box moves, the stroke is not scaled, and the edge snaps onto the start of the note.
3. Shift+Ctrl+Win and drag inside the white box, from the old end of the stroke to the new edge: a selection.
4. Draw the stroke inside the selection, from the old end point to the pitch of the third note. Only the selected stretch changes; the stroke before it stays.
5. Press **Apply**.

To keep the end on the third note afterwards, make a connection on top of it (the first way): it moves only the end point, and what you drew stays.

**The second note's channel.** A curve cannot run past a note on its own channel: the box and the connection stop two ticks before it. The second note starts exactly where the first ends; notes that only touch are not moved to another channel, only notes that overlap. Select the second note to see its channel in the status line. If it is on the same channel as the first, the white box stops there.

## The buttons on the roll

In the top left corner of the roll, fixed, MPEcreator draws buttons. Press them with the base gesture (Shift+Win and click), like everything else in the roll.

- **Edit, Apply and Cancel.** **Edit** and **Apply** are the first two buttons, always there in Freehand and Points. Edit starts edit mode; it blinks while you are in edit mode and have changed nothing. Apply is dim outside edit mode and blinks once something has changed; it makes the edit final and ends edit mode. **Cancel** appears when something has changed and puts the take back as it was.
- **Clear curve.** Every pitch bend inside the white box goes and the curve is flat there, exactly as wide as the box: also before the note start (back to the end of the previous note on the same channel) and in the release tail. With a selection in the white box, only inside the selection. Outside it nothing changes, and the box stays where it is. A waiting stroke or paste is first kept as a step of the edit (Undo brings it back); waiting thinned points are cancelled. In Connect notes it makes every selected note flat. (Delete was the same button and is gone.)
- **Smooth.** Smooths the line inside the box with the value of the Smooth button (%) in Settings. See The raw stroke is kept, under Freehand.
- **Copy and Paste.** Copy takes the bends inside the box of the one selected note. Paste puts them at the start of every selected note, at their own size, not stretched to the note. What lies past the end of a note becomes its release tail. Each pasted note gets a box of that size. The paste waits for Apply or Cancel, like a stroke.
- **Undo.** In an edit session it goes back one step of the session (**Redo**, next to it, shows up when there is a step to go forward to); in Connect notes one step of the history of Connect notes. Otherwise it is REAPER's own Undo, one step back per click. See Undo.
- **In Connect notes** you see Apply and Cancel while a glide waits, plus Clear curve, Undo and the five curve presets (Straight, Slow start, Slow end, S-curve, Reverse S).
- **Other ways.** The small scripts MPEcreator_ApplyBox.lua, MPEcreator_CancelBox.lua and MPEcreator_FlatBox.lua can be put in the MIDI Editor section of the Action List with a shortcut of your choice.

### Clear curve

Clear curve is a button on the roll, not a tool. Select a note and press it. Freehand and Points: every pitch bend of the note's channel inside the white box goes, and the curve is flat over exactly the width of the box (or of the selection, if there is one). That includes the part before the note start, back to the end of the previous note on that channel, and the release tail, up to two ticks before the next note on that channel. Outside the box nothing changes: where the old curve goes on, it starts again right at the box edge. If nothing of the curve is left after the box, its leftover jump back to neutral goes too. The box stays where you put it, so you see what was cleared. Bends of other notes, and the next note's own reset, stay. With "Only inside the time selection" ticked and a time selection that touches the note, only that range is made flat. Connect notes: it makes every selected note flat and drops a waiting glide. Undo brings everything back in one step.

### The lane buttons: CC74, Pressure, Velocity, Lift

MPE has more than the pitch. In the top right corner of the roll are small buttons. Five of them show another lane under the piano roll: **Pitch**, **CC74** (Slide), **Pressure** (Press), **Velocity** (Strike) and **Lift** (the note-off velocity). Press them with Shift+Win and a click, like the other buttons on the roll. You then draw in that lane with REAPER's own tools; MPEcreator does not draw these curves.

**Connections?**, left of Ch?, is not a lane button either. Hold it and the selected notes show as Connect notes sees them: the red line from each note to the pitch it arrives at, with the ring on the note it connects to. In Connect notes the same button is called **Freehand?**: hold it and the red lines step aside, and the curves show as they are, as Freehand and Points see them, with the white box of the selected note. Let go and you are back. Nothing is written and nothing changes. See Two views of one curve.

**Ch?**, left of Pitch, is not a lane button: hold it (Shift+Win and keep the button down) and the channel number of every selected note shows in yellow under the note, as long as you hold it. Let go and the numbers go. It changes nothing.

Pitch, CC74, Pressure and Velocity use REAPER's own actions "CC: Set CC lane to ...", so they need nothing from you. REAPER has no such action for the note-off velocity, so **Lift** loads a **lane preset**. Make it once: show the Off velocity lane in the MIDI editor (right-click the lane label), then use REAPER's action "Save CC/velocity lane preset..." and give it a name. Then set the **Lift: lane preset number** slider in Settings to the position of that preset in the list (1 to 10). Loading a preset also changes the other lanes to what was saved in it.

## Freehand

Select a note, hold your gesture and drag inside its white box. The curve starts where your line starts and ends where it ends. Before the line the pitch is neutral, and it jumps to the first value of your line; after it the last value holds and then the pitch returns to neutral (see Back to neutral after the release). If you move backwards over earlier time, that part is repainted with the newest stroke.

- **A stroke waits for Apply.** When a note is selected (Shift+Win click) and you draw a Freehand stroke inside its white box, the stroke is written to the pitch bends at once, so you can judge it in the CC lane and by ear, but on the screen the part inside the box stays **green** (the part outside the box stays yellow) and the box stays as it was. The buttons **Apply** and **Cancel** appear at the top left of the roll. You can draw the line again as often as you like: a new stroke replaces only the stretch it draws over, and the older green line outside that stretch stays. A default box (not yet fixed by Apply) grows with a stroke that runs past it, up to the neighbouring notes on the channel. A box you made, or one fixed by Apply, does not grow: a part outside it is ignored. When you are satisfied, press **Apply** (Shift+Win and click): the line becomes the yellow line and the box adjusts itself to fit it. **Cancel** puts the take back as it was before the first stroke. If you press a box handle while a stroke waits, the stroke is kept as a step and the handle drag goes on. A box without a curve can be resized too: nothing is written, and the new size waits for Apply like any edit.
- **Drawing in the box.** You can draw anywhere in the box, and only that spot changes. In a box without a curve the line stays where you drew it, and the rest of the box is flat: the last value you drew holds to the right edge of the box, it does not blend back to the middle. The first value is written one tick before the note, so a line that starts low does not begin from the middle. A stroke starts edit mode by itself (see The edit session and its steps). While the line waits it is green, the box is dashed and the Apply button flashes. Apply makes the line yellow and the box solid, and the red end point sits on the right edge of the box, at the end of the flat part.
- **Before the start of the note, and after its end.** The white box is the universe of the edits of the selected note: only inside it can anything change. A default box grows with your stroke (see above); a box you made or fixed does not, and what you draw outside it is ignored. To draw before the note (a scoop into it) or after it (a release tail), widen the box first: drag its end handles, or drag a new box with Shift+Ctrl+Win, and then draw inside it. The bends are written before note-on or after note-off, and the curve around the box is left as it is. The box can reach back as far as just after the end of the previous note on the same channel (it replaces that note's release tail there, if it has one), and forward up to the next note's reset.
- **Past the end of the note.** You can draw on after the note ends. The bends are written there too, so the release of the sound follows your line. The curve stops two ticks before the next note on the same channel, which gets its own neutral reset one tick before its start. The last value holds until then. In the preview, the curves show this tail as well. The release tail belongs to Freehand; in Connect notes a glide ends at the start of the later note and then holds (no release tail).
- **The Smoothing (%) slider** smooths your stroke. While you draw, the green line is your raw stroke and a yellow line shows the smoothed result; the smoothed one is written. The slider starts at 0, which writes the stroke as you drew it.
- **The raw stroke is kept.** A Freehand stroke that replaces the whole curve of a note is stored in the take, as you drew it (before any smoothing), together with the note. The **Smooth** button on the roll makes the curve again from that stroke with the **Smooth button (%)** slider in Settings (default 7), so you can draw rough and decide the smoothing afterwards, and try again as often as you like (every redo is one undo step). If you made a white box (Shift+Ctrl+Win drag), only the stretch inside the box gets the new smoothing and the rest of the curve keeps what it had, so you can smooth one shaky part and leave a sharp corner pointy. The smoothing of every stretch is stored with the stroke. Without a box, the whole curve gets that smoothing. If no raw stroke is kept for the note (for example the line was drawn inside a box, or its bends were edited afterwards), the button smooths the curve as it is now, inside the box, with the same slider. It must be above 0. The stroke is kept only while the curve is still exactly what was written from it: if you edit the bends yourself or with another tool, or draw only inside a box or a time selection, the stored stroke is dropped and the button says so. The stroke is saved with the project.
- **Alt while drawing.** Hold Alt during a part of the stroke and only that part is smoothed, by the slider (or 50% if the slider is at 0). The rest stays as you drew it, and the smoothed part is blended into the raw parts without a jump. You can press and release Alt several times in one stroke. With Ctrl+Alt as the base, hold Shift instead of Alt.
- **Correcting a stretch.** When the note already has a curve, its box is not fixed, and your stroke covers less than 90% of that curve (lead-in and release tail included), the stroke only replaces the stretch you drew over. Its ends are blended into the old curve and the rest is kept. A stroke over the whole note, a stroke that runs past the end of the note, or a stroke on a note without a curve works as before and makes the curve of the note. A correction does not store a raw stroke for Smooth.

## Points

Switching to Points mode turns the curve inside the white box of the selected note into handles at once, so you can start dragging them without a first click. The white box is the universe: the handles exist only inside it, from its start to its end (the first and last handle sit on the box edges), and an edit changes only that stretch. Make the box smaller first (Shift+Win+Ctrl on its handles) to work on one part. A note with an empty box has nothing to turn into handles; a click on a note still shows the handles of the whole note.

Handles are white squares on the curve, no limit. They are built from the bends the note already has. A note without a bend gets two handles, one at each end. The pitch bends in the MIDI are the truth, the handles only show them: when the curve changes another way (Connect notes, Freehand, REAPER's Undo), the handles are built again from the bends, also when you come back to Points.

**Edit first.** The handles belong to edit mode, like the handles of the box: press Edit, then move, add or delete them. Outside edit mode a press on a handle does nothing, and the status line says so. Each change is written at once and becomes a step of the edit session (see The edit session and its steps): Undo goes back one step, Apply ends edit mode, Cancel brings the curve back as it was when you pressed Edit. A stroke that draws a new curve starts edit mode by itself. Where a handle of the curve and a handle of the box are in the same spot, the handle of the curve wins.

- **Move a handle.** Drag it up and down for pitch, and left and right for time. The two end handles keep their place in time.
- **Bend a segment.** Drag the curve between two handles up or down. A rising or falling segment stays between its two end values.
- **Add a handle.** Shift+Ctrl+Win click on the curve. Keep dragging to place it. (A double-click does not work: REAPER inserts a note with it.)
- **Delete a handle.** Alt-click it. The end handles cannot be deleted. With Ctrl+Alt as the base, Shift-click it.
- **Draw a new curve.** Drag away from the curve and the handles. Your stroke is turned into a few smooth handles.
- **Reduce points (%).** A slider that thins the points inside the box: points that lie almost on the line between their neighbours go first, and the two end points stay. The thinned curve is previewed (yellow) and waits: Apply writes it, Cancel brings all points back. At 0 nothing is removed. The pitch between the points is always a smooth curve; zoom in to check that no jump you want is lost, because the ear hears every pitch jump. Dragging a handle writes at once and resets the slider. While the slider is above 0, an edit of a handle does not commit: the slider keeps its value, Apply writes the edited thinned set and Cancel brings the full set back.

The curve between handles is smooth and never overshoots its handles. Each edit is written as ordinary pitch bend events, so the result plays without MPEcreator.

Handles, with their segment shapes (the bows), are remembered per note inside the take, saved with the project, so they are still there after closing REAPER. They are used only while the note's bends are still exactly what MPEcreator wrote, and they belong to a note by its start and pitch: if you move the note natively, or change its bends natively, they are built again from the MIDI. A very wavy curve then shows as fewer handles, and writing it again simplifies it.

## Importing a curve from ReaCat or ReaNvelopes

The **Import curve** menu on the main page has **Latest** (the curve ReaCat or ReaNvelopes sent last) and **ReaCat...** (the thumbnail picker). It works in Freehand and in Points, not in Connect notes. First select a note with Shift+Win click, so its white box shows; the curve goes into that box. It needs the files `ReaCat.lua` and `ReaCatPicker.lua` next to `MPEcreator.lua` (they are in the folder); without them the menu is not shown.

- **Fitting.** The curve starts at the start of the box and ends at its end. Every point is kept (a curved or stepped segment gets extra samples). The middle line of the curve (value 0.5, "Middle" in ReaCat) is the pitch line of the note, and the largest swing reaches the top or bottom of the box. Scale it afterwards with the top and bottom handles, or make the box taller first (Shift+Win+Ctrl on its handles).
- **Every point is kept.** MPEcreator ignores ReaCat's Resolution setting. The ear hears a pitch that does not glide, so reducing points is your creative choice, never imposed.
- **Waiting.** In Freehand the curve is written to the pitch bends at once and shown green inside the box; Apply makes it final, Cancel puts the take back. A new import goes over a waiting one; the earlier one stays a step of the edit (Undo goes back to it). In Points the curve is written at once and turns into handles; the Reduce points slider thins them (preview, then Apply or Cancel) and Undo takes the whole import back.
- **No smoothing.** The curve is written as it is.

## Editing part of a note

Four ways to change a part of a note and leave the rest as it is:

### The time selection

Tick **Only inside the time selection** in Settings and drag a time selection in REAPER's ruler. Freehand and Points then change only the part of the note inside the selection. The loop points work too if there is no time selection. The part inside the selection shows in orange on the note under the mouse.

- The new part is blended into the old curve over a few ticks at each end, so there is no jump.
- Without a time selection, the whole note is changed.
- A time selection that does not touch the note refuses the edit, and the window says so.
- With the box ticked, the whole note's bends are written again: outside the selection with the same values, but as straight lines.

### Shift+Ctrl+Win: make the box

Press Edit, add Ctrl to your gesture and drag across a stretch of the note, starting outside the white box: the white box takes that size (it may start before the note, back to just after the previous note on the channel, and run on into the release, up to the next note on the channel). Nothing is written. The box is then the region the tools work in: Freehand replaces only what is inside the box (a stroke drawn wider than the box is cut at its edges) and Clear curve flattens only the box. A Shift+Ctrl+Win click without a drag gives the default box back. No time selection is needed. This is for small corrections.

### The edit session and its steps

Edit mode is one session on the take. It starts when you press Edit, or by itself with the first action: a Freehand stroke, a stroke in Points, an import, Paste, Clear curve or Smooth. Everything you do until you press **Apply** belongs to the session, on one note or on several: selecting another note does not end it.

- **Steps.** Every finished action is a step: a run of strokes, an import, a paste, Clear curve, a box edit, a change of the Points handles (moved, added, deleted, a segment bent). The **Undo** button goes back one step and stays in the session; **Redo** (it shows up when there is a step to go forward to) goes forward again. If you do something new after going back, the steps ahead are dropped. The session keeps the last 50 steps.
- **The History page.** The **History** button, left of Settings, opens a page with the steps of the session, in order, the current one marked. Click any step and the take goes there, back or forward. A step that waits for Apply shows in green at the end. The page has Undo, Redo, Apply and Cancel too, and the red status line, and the "<" button takes you back to the main page. After Apply the steps stay on the page (see After Apply below); with no steps at all the page says so.
- **Apply.** One click ends the session: the boxes are fixed (solid) and edit mode is over. The steps stay in the history, with a yellow **applied** step at the end.
- **Cancel.** One click puts the take back as it was when the session started: at the last Apply, or at the start.
- **After Apply.** The Undo button on the roll is REAPER's own Undo again, but the History page keeps the steps. Click an older step and edit mode starts again at that step; Apply keeps the take from there (the steps after it go), Cancel goes back to the last applied step. The next edit of the take (Edit, a stroke, an import ...) goes on in the same history. The history ends when the MIDI of the take is changed by anything else than MPEcreator, because going back to an old step puts the whole take back and would wipe that change: REAPER's Ctrl+Z, an edit with REAPER's own tools, Connect notes. Selecting notes does not end it. Another take, or closing MPEcreator, ends it too.

### The selection

- **Making a selection.** Press Edit first: a selection is made in edit mode only (outside it the status line says so). Edit mode goes on afterwards, now on the selection, and a click that ends the selection keeps it too. If the edit already has a change waiting, Apply or Cancel it first. In edit mode, Shift+Ctrl+Win and drag inside the box makes a selection: a cyan dashed box inside the white box. The white box stays, as high as the whole curve. The cyan border flashes, so it is not missed, and the title bar turns cyan. This holds for every white box, also the default box and a dashed one: the white box is the canvas, the selection is a window in it, and the white box never takes the size of the selection. To change the white box itself, drag its edge handles, or start the Shift+Ctrl+Win drag outside the white box.
- **What it does.** Clear curve, Import, Copy and a Freehand stroke act only inside the selection. A stroke across the whole note changes only the selected stretch, and the curve outside it stays. Clear curve makes the whole width of the selection flat, with hard edges; the selection stays.
- **Moving its edges.** Press with Shift+Ctrl+Win within about 8 pixels of the left or right cyan edge and drag: only that edge moves, the other stays. An edge stops at the white box, and it stays at least 4 ticks from the other edge. To make a new selection, press away from the two edges.
- **Ending it.** A Shift+Ctrl+Win click ends the selection, and so does selecting another note or pressing the red end point. The white box is then back as it was (a default box stays a default box). Apply ends it too: what you did in the selection is applied, the selection is gone, and the white box is fixed (solid) around the whole curve.

### Alt-smoothing

Smooths one stretch of a stroke while you draw it (see Freehand).

## Connect notes

Choose the red circle **Connect notes**. The tool makes a note glide to the pitch where another note starts. The two notes are on different channels, so the glide is independent of the next note: it never matters whether the notes touch, overlap or have a gap. Apply and Cancel stay available here, and Undo and Clear curve are on the roll.

### Two views of one curve

What you hear is always the pitch bends in the MIDI. MPEcreator shows them in two ways, and both are true, but neither is the whole story.

- **Freehand and Points** show the curve itself: every movement of the pitch, as it is written, also the small turns on the way.
- **Connect notes** shows the movement from one pitch to another: the red line from the note to the pitch where the next note starts, in one of its own shapes (a straight line, a bend set by the arrow, a preset). A curve with detail inside, made in Freehand or Points, shows there as the nearest simple red line. It keeps sounding as it is, until you change it in Connect notes: moving the end spot or the arrow, or pressing Connect!, replaces it with a glide.

To see the other view without leaving the mode you work in, hold **Connections?** (in Freehand and Points) or **Freehand?** (in Connect notes) at the top right of the roll.

### Connect!

Select two or more notes with REAPER's own selection (Ctrl+click more notes, or draw a rectangle around them) and press **Connect!** at the bottom right of the window. Some of the notes get a glide to a later note, each with a shape of its own. The notes are taken in the order you choose in the window: **by pitch** (default: by start time, and notes that start together, such as a chord or parallel notes, from low to high, so a chord glides as one tidy fan) or **by selection order** (the order in which you selected the notes; you choose which voice goes to which). The script remembers the order from frame to frame, so select the notes one at a time with Shift+Win click. A rectangle selection counts in time order. The choice is remembered.

The glides are written and wait for Apply or Cancel, shown as red lines. Each note has at most one glide leaving it, because a channel has one pitch bend. Several glides may arrive at the same note, and the last note never glides on. A note only glides to a note that starts later: never to a note that starts together with it (a note of its own chord: less than 10 ticks apart) or before it. So the notes of the last chord have nothing to glide to, and Reach counts only the later notes. Connect! first makes every selected note flat, so the glide of a connected note starts from a flat note; notes that stay unconnected get no glide but are made flat too (Cancel brings the old curves back).

To connect every selected note to the next one with a straight line, set **Reach** to 1, **Unconnected** to 0 and allow only the shape **Straight** (red). Two notes far apart: select any two notes with Ctrl+click, even with ten other notes between them, and the first glides to the second (Reach counts only the selected notes, so 1 is enough); the notes in between are not touched.

### The seeds, Reach and the shapes

The randomness is split in three, each with its own seed from 0 to 9999, so that you can change one aspect and keep the other two. Type a number in a field, or press **Dice** next to it.

- **Which note connects to which note** (seed A) decides which later note a note glides to.
- **Connection shape** (seed B) decides the shape of each glide.
- **Which notes get no connection** (seed C) decides which notes stay unconnected.

Changing one seed never changes what the other two decide: with another seed B the same notes glide to the same notes, only with other shapes. The same seeds always give the same connections. A seed of 0 means a new random seed every time; the seeds that were really used are shown in the status line. Type them in the fields to get the same result again.

**Dice.** The Dice button next to a seed gives that seed a new value; **Dice all** gives the three seeds new values together. Dice only changes the numbers: nothing is connected until you press **Connect!**. Use the single Dice buttons to vary one aspect while you keep the others.

**Reach and Unconnected.** **Reach** is how many notes ahead a glide may go: at 1 every glide goes to the next note, at 3 to one of the next three. **Unconnected (%)** is the share of the notes that get no glide at all, 0 connects every note but the last. The **five shape buttons** (Straight, Slow start, Slow end, S-curve, Reverse S; hover for the name) decide which shapes seed B chooses from: a red button is allowed. Allow at least one. All these settings and the three seeds are remembered.

### The red line

Every selected note shows a red line (with a > in it that shows the direction of the glide) from the start of the note to the start of the note it connects to, with red spots:

- the **start spot**, at the start of the note, is anchored (it stays at the note's own pitch);
- the **end spot**, at the start of the next note, moves up and down only;
- the **ring** marks the pitch where the next note starts.

A connection always arrives at the start of the later note: when there is a gap between the notes, the glide runs on through the gap; when the notes overlap, the first note reaches the pitch of the second at the moment the second starts and then stays there with it, in unison, until it ends. To arrive anywhere else, use Freehand (the red end point). After Apply a written connection is drawn to where its curve arrives.

Drag the end spot up or down. Near the ring's pitch it clicks onto it. A plain click on the end spot puts it on the ring's pitch at once. When you let go, the line is written to the pitch bends of the note's channel (relative to that note's own pitch); the red line shows it and it waits for Apply or Cancel. After the end of the glide the last pitch holds. Only a glide whose end spot you touch is written; the others stay as they are. With one note selected it glides to the next note in time, whether that one is selected or not; if the note is already connected (in Freehand or here), it glides to that note instead.

In Connect notes there are no yellow lines (the glide is the red line; the yellow line returns when you choose another mode), and no white box. The curves of the other notes are shown only for the notes that have no red line (the notes you have not selected), so you can still see what is written elsewhere.

**Every note of a glide starts at 0.** When a glide is written, each note in it (the one that glides and the one it glides to) gets a neutral pitch bend just before its note-on if the channel still holds a pitch from an earlier note. The red start spot of such a note sits on the note's own pitch.

### Bending a glide

The arrow on the red line is a handle. A new glide has it at 2/3 of the line. Drag it up or down and the line becomes a curve with a bulge whose top is at the arrow: towards the target pitch makes the glide fast at first and slow at the end, away from it slow at first and fast at the end (go far enough and it overshoots the target and comes back). Drag it sideways too: the top of the bulge moves along the glide, between 10 % and 90 % of the way. Early, the pitch moves early and then glides slowly into the target; late, it stays close and moves late. Sideways it clicks onto the middle and onto 2/3; vertically it clicks onto the straight line (drag it there to make the glide straight). The status line shows the bend and where along the way the arrow is. When you select an applied glide again, the arrow sits at the top of its bulge. A plain click on the arrow removes the glide: the note goes flat again, and Apply or Cancel decides, like everything else. The curve is written as several pitch bends when you let go, and waits for Apply or Cancel like the rest. The bend stays when you move the end spot.

**Presets.** In Connect notes the buttons **Straight, Slow start, Slow end, S-curve** and **Reverse S** are in the row at the top left of the roll, next to Apply and Cancel. They shape the glides of all the selected notes at once (a glide that is still flat first goes to the next note's pitch). They are written and wait for Apply or Cancel. After a preset you can still bend one glide with its arrow; the arrow then moves the curve from the preset's shape. Slow start and Slow end put the arrow in the middle. When a written S-curve is read back later (you select the notes again), the arrow shows it as the nearest simple bend.

The glide replaces the bends of the first note. There is one handle, the arrow; a second handle was considered and dropped. The "next note" is the next note in time after the selected one, on any channel.

### Waiting, Apply and Cancel

The glides are written at once and wait. Apply makes them final, Cancel takes them all back. Before you press Apply you can still drag an end spot, bend a glide with its arrow, or press a preset button on the roll. Pressing Connect! again first takes the waiting glides back and then makes a new plan from the original notes, so nothing piles up.

### The history of Connect notes

Every Connect! (named with its seeds, for example "Connect! 1442 / 2296 / 4310"), every shape preset, every drag of an end spot or an arrow and Clear curve is a step. So you can try several seed combinations and go back to the one you liked. The steps are on the **History** page; the **Undo** button on the roll goes one step back, Redo on the History page one forward, and a click on a step goes there. Going to a step brings its connections back as waiting ones (red lines and arrows), and you can go on dragging from there; a change made there drops the steps that came after it. A new Connect! always starts from the original notes, not from the step you are on. **Apply** keeps the step you are on, **Cancel** brings the take back to how it was before the first Connect!. Selecting other notes, leaving Connect notes, or changing the MIDI outside MPEcreator ends the history; what is written stays.

### Channels are checked for you

The channels are looked at once for the whole plan before anything is written, and ALL notes of the take are considered, selected or not. A note keeps its channel when it is free from its start until its glide has arrived (the end of the note, or the start of the note it glides to when that comes later). If another note sits on that channel in that stretch, the gliding note is moved to a free member channel (2 to 16, unless you changed that setting): the one that has been free the longest. Any selected note may be moved, also a note that only receives a glide; notes you did not select are never moved. A moved note takes its pitch bends along (reset, curve and release). The channels already used by the notes you did not select are respected. The same seeds give the same channels. If no channel is free for a note, nothing is written and the status line says so. With **Never move notes to another channel** ticked in Settings no note is moved: when a note is in the way of a glide, Connect! writes nothing and the status line says so. After Apply the channels are final.

Connect notes ignores the Release time: a glide stays on the pitch it arrived at (there is no jump back to neutral; the next note on that channel resets the pitch itself).

## Snapping to the corners of the notes

Every note in the take offers two corners: its start and its end, each at the pitch of that note. Near the mouse the corners show as small cyan dots. A point of your line that comes within the snap distance of a corner (10 pixels by default) jumps onto it, and a white ring shows which corner it landed on.

This lets one note flow into another. Draw a line that ends on the start corner of the next note, or of a note several notes further on, and the curve ends exactly on that note's pitch at the moment that note starts. The corner of the note you are working on is also a target: at its start and end it is the neutral pitch, so a line can return to neutral exactly there.

- **Where it works.** In Freehand, for every point of the stroke; in Points, for a stroke drawn away from the curve and for a handle you drag. The red end point and the edges of the box snap too (see The box).
- Only the corners near the mouse count. A note 5 notes away is a target as soon as the mouse is close to its corner. Notes far from the mouse do not pull on the line.
- Snapping is always on. In Settings the slider **Snap distance (px)**, from 1 to 30, sets how close the pointer must be. A smaller distance gives you more freedom close to the notes.
- Clear curve does not use snapping.

## Channels and resets

An MPE instrument gives each note its own pitch bend, so each sounding note needs its own channel. MPEcreator takes care of it.

- **The channel is checked when you select a note.** While MPEcreator is on, a single note you select gets its channel checked at once, before you draw anything, in every mode (Freehand, Points and Connect notes). If it has to move, it moves then, with its pitch bends (reset, lead-in, curve and release), its CC74 and its pressure, and the status line says so ("note moved from channel 1 to channel 2 (channel 1 is the manager channel)"). The move is one step of REAPER's Undo; an Undo leaves the note where it was as long as it stays selected. Select it again later and it is checked again. Inside an edit session the move is a step of the history too. The same rules are used once more when a curve is written.
- **A score that is already MPE keeps its channels.** If the take has notes on at least two channels, some of them sound together, and on no channel two notes overlap, MPEcreator treats it as MPE: every note on channels 2 to 16 stays on its own channel, and the bends are written there. The tooltip of Never move notes to another channel in Settings says so ("This take already looks like MPE"). A note on channel 1 moves even then (with the member-channels tick on): to a member channel that is not used in the take, or else to the one that has no note at that time and has been quiet the longest. The setting Never move notes to another channel keeps every note where it is, in any take.
- Otherwise, with **MPE member channels only (2-16)** ticked (the default), a note keeps its channel if it is a member channel with no overlapping note on it. Otherwise it moves to a member channel with no notes and no channel events anywhere in the take. In a dense item, where every channel is used somewhere, it moves to a member channel that is free while the note sounds: no other note on it from just before the note's start to the end of its release time (the other notes counted with their release too), and no pitch bend of another curve in that stretch. If none is free, nothing moves and the red line says why and what helps: make the release time shorter in Settings, or spread the notes over two items.
- A note on channel 1 therefore always moves to a member channel, because a bend on the manager channel would bend every note.
- Without the tick, a note keeps its own channel unless an overlapping note uses it, and then it moves to a free one. Use this for instruments that are not set up as MPE.
- A neutral pitch bend is written one tick before the note starts, if none is there (unless your curve starts bent at the note start: then that value is written there), so that what an earlier note left on the channel does not leak into the new note. Nothing is written at the end of the note: a note that is made longer holds its last pitch.
- The bends are written as straight-line events, so the pitch lane shows lines and not steps.
- **The pitch holds after the note ends.** The last bend of a note stays in force after note-off, so the release of the sound does not flip back to neutral. If an older version, or another tool, left a neutral bend exactly at note-off, it is removed when you edit the note, unless another note on the channel starts right after it (that is the reset of that note). The next note on the channel gets a neutral reset one tick before it starts, if it has no bend of its own there, so it does not start with the pitch that the earlier note left behind. The last event of a curve holds its value (it is not a line towards the next event), so the pitch does not glide.
- **The MPE set follows the note.** MPE is the five lanes on the roll: Pitch, CC74, Pressure, Velocity and Lift. Velocity and Lift are part of the note itself. Pitch bend, CC74 and channel pressure are messages of the channel, so whenever a note changes channel (the channel check, Connect notes, a stroke that needs a channel of its own, or your own change with REAPER's tools while MPEcreator is on) they go with it. CC74 and pressure belong to the note from a short moment (50 ms) before it, or from the end of the previous note on that channel, up to a short moment before the next note on that channel, or up to the release time after the note when no note follows. Other CCs stay where they are.
- **The release tail.** After a note the last pitch holds for the release time (2 seconds unless you changed it) and then goes back to neutral, so the next note on the channel starts clean. Both are written in the pitch bend lane. By default MPEcreator does not draw that long flat line and the drop on the piano roll, because it clutters the roll (see Show the release line). Near the end of the item MPEcreator makes the item longer, so the whole release fits in it (REAPER keeps nothing past the right edge of an item). It does so even when the item then runs over the start of the next item on the track. A locked item is not made longer: there the release is cut short, the pitch goes back to neutral one tick before the edge, and a curve drawn past the edge ends there.

### Moving notes by hand

The neutral bend just before a note starts (its reset) stays behind when you move the note with REAPER's own tools. While the script runs and the MIDI editor is open, it follows: when a note on a channel the script has written to is moved, its reset is moved with it, and the reset of a deleted note is removed. This happens a moment after you let go of the mouse, and not during playback. It is one undo step of its own. The script remembers the channels, the resets and the note starts inside the take (in its own data, not in the MIDI). The pitch curve of the note itself is not moved: move it with the note by selecting its pitch bend events as well, or draw it again. Copied notes do not get a reset.

**Another channel by hand.** When you give a note another channel with REAPER's own tools (right-click > Note channel, or the channel field in the note properties), REAPER moves the note but not its pitch bends, CC74 or pressure. While MPEcreator is on, it tidies up, a moment after you let go of the mouse and not during playback (a channel change made while it is off is left alone, also when you switch it on later):

- The note's own bends (its reset, lead-in, curve and release), its CC74 and its pressure come along to the new channel.
- On the new channel, the held pitch and the jump back to neutral of an earlier note, as far as they lie over the moved note, are removed; the earlier note's pitch ends one tick before the moved note, with a neutral bend there.
- On the old channel a neutral bend is put where the note's reset was, if the pitch there would otherwise stay bent.

The status line says so ("the note moved by hand from channel 3 to 2: ..."). The tidy-up is one undo step of its own: REAPER's Undo takes back only the tidy-up, a second Undo the channel change, and MPEcreator leaves both alone. Nothing is done to a channel MPEcreator has never written to, to a note that already has a bend just before it on its new channel, to a note that overlaps an earlier note on its new channel (that part is left as it is), or to two notes with the same start and pitch.

## The preview of all curves

Every note in the take with a bend that is not neutral shows its curve, all the time, so you see every curve in the take at once. With a note color map set in REAPER each curve has the colour of its channel (see Colours of the channels); without one, or with that setting off, the curves of the other notes are grey and the curve of the selected note is yellow. The curves of the notes that are not selected are a little paler, those of muted notes much paler. The preview follows scrolling and zooming and reads the take again only when the MIDI changes. A held value is drawn as REAPER draws it: flat, then a step. The curve of every selected note (up to 40 notes) is drawn on top of the others. With channel colours it looks almost the same as the others: the cyan frame on the note shows which one is selected. In Connect notes the curves are shown only for the notes that have no red line.

### Colours of the channels

When the MIDI editor has a note color map (Preferences > MIDI editor > default color map, a .png such as the ones in REAPER's Colormaps folder), every written curve is drawn in the colour of its note's channel instead of yellow, and the curves of the other notes too. So a curve shows which channel, and which sound in ReaSamp, it belongs to. The colour has the hue of the note but is made as bright as it goes, because a thin line in a dark note colour (brown, dark blue) would disappear on the dark roll. Green keeps its meaning: a line that waits for Apply, or is part of an edit session, is green whatever its channel. MPEcreator reads the color map again every two seconds, so a new choice in Preferences shows by itself. Without a color map, or with the checkbox off (Settings: Curves in the colours of the channels), the curves are yellow and grey as before. With some color maps a channel colour comes close to the green of editing; the blinking Apply button and the dashed box still tell the two apart.

## The keys

### The same keys in every mode

Two keys have the same meaning in Freehand and Points. Connect notes has its own gestures, described above. **Ctrl** makes the box in Freehand: drag across a stretch of the note and the box takes that size; the tools then work only inside it. In Points, Ctrl replaces only the stretch you draw. **Alt** decides which way: without it, you add or set something; with it, the opposite (smoother, weaker, a handle removed). **Shift+Win** is always the base. With Ctrl+Alt as the base, Win plays Ctrl and Shift plays Alt.

| | Shift+Win | Shift+Ctrl+Win | Shift+Alt+Win | Shift+Ctrl+Alt+Win |
|---|---|---|---|---|
| | the tool's action | make the box | the opposite | the opposite, in the box |
| Freehand | draw the curve | in edit mode: a drag starting outside the white box makes the box; inside it, a selection; the next stroke replaces only what is inside | draw: the line is smoothed (by the slider) | the same as with Ctrl (Alt is ignored) |
| Points | click: handles; in edit mode drag a handle or a segment; drag away to draw | draw: only that stretch is replaced; click on the curve (edit mode): add a handle | click on a handle: delete it | the same as with Ctrl |

And at special places:

| Gesture | Where | What it does |
|---|---|---|
| Shift+Win+Alt | on the red end point (Freehand, edit mode) | start a connection to a note |
| Shift+Win+Alt | on a note, while a connection waits (Freehand) | make the connection |
| Shift+Win+Alt | on the destination note of a connection, with the source note selected (Freehand) | detach it |
| Shift+Ctrl+Win | drag inside the white box (Freehand, edit mode) | make a selection |
| Shift+Ctrl+Win | drag at an edge of a selection | move that edge |
| Shift+Ctrl+Win | drag on an edge handle of the box (also outside edit mode) | move only the box |
| Shift+Ctrl+Win | click (Freehand) | end the selection, or give the default box back |

### The modifier keys

MPEcreator listens for a mouse button together with modifier keys. Choose one in Settings, under Keys for the mouse gestures.

| Choice | Keys | Notes |
|---|---|---|
| Shift+Win | Shift, Win and the left button | The default. The Win key is free in REAPER by default. Needs your window manager to leave Win+drag alone. Alt-smoothing, Alt-click on a handle and Ctrl (the box, or in Points drawing only a stretch) all work. |
| Win key | Win and the left button | The same, with Shift left out. |
| F-key | One F-key (F5 by default) and the left button | For Windows and Mac users, where the Win key is not free. See below. |
| Ctrl+Alt | Ctrl, Alt and the left button | Needs Preferences, Editing Behavior, Mouse Modifiers, the three contexts of the MIDI editor (piano roll, note, note edge), set to "No action" for these combinations. Win takes the place of Ctrl (the box) and Shift the place of Alt (the opposite). |

### The F-key choice (for Windows and Mac users)

The Shift+Win gesture needs a free Win key, which Linux has and Windows and macOS do not (Windows keeps it for the system, the Mac has no Win key, and REAPER reads Cmd as Ctrl). So there is a fourth choice, **F-key**: hold one function key and press the left mouse button. Because only one key is the base, Ctrl (make the box) and Alt (the opposite) work as with Shift+Win. Do not hold Shift or Win: with them the F-key gesture does nothing. The slider chooses the key, F1 to F19; the default is F5. The choice is remembered.

Pick an F-key that REAPER and the system do not use: look in the MIDI editor section of the Actions list for the key, and keep F1 (help) and the keys your desktop uses. On a Mac the top row of the keyboard is usually brightness and volume until you hold fn, or until you switch on "Use F1, F2, etc. keys as standard function keys" in the keyboard settings; some F-keys also have system shortcuts (Mission Control and so on). External keyboards and the keys F13 to F19 (on extended keyboards) are free. Known problem: REAPER itself uses the F-keys (an F-key loads a screenset, Shift + an F-key saves one), so Shift + the F-key + click opens REAPER's "Save screenset" dialog; unbind the screenset shortcuts in the Actions list (Main section) for your F-key, or choose another key. This is being looked into. REAPER does not know an F-key as a mouse modifier, so it still handles the click as a plain click (see Setting REAPER's Mouse Modifiers); the F-key choice is therefore experimental. It is made for Windows and Mac users and has not been tried outside Linux; on Linux it also works, and it saves changing the window manager's modifier.

On KDE the window manager moves a window when you hold a modifier and drag. If the REAPER window moves, change the "Modifier key" in System Settings, Window Management, Window Behavior, Window Actions to a key you do not use here.

### Setting REAPER's Mouse Modifiers (do this once)

**Why.** MPEcreator only watches the mouse and the keys; it cannot stop REAPER from reacting to them. REAPER has its own action for most combinations of a mouse button and modifier keys in the MIDI editor: a plain left drag over a note moves it, a drag on its edge resizes it, a drag over empty space draws a selection box, a double-click inserts a note, and so on. If the combination you use for MPEcreator also has an action in REAPER, both happen: your curve is drawn and the note is moved, resized or changed. To prevent it you tell REAPER that your combinations do nothing. This is a setting of REAPER, not of MPEcreator, and it is kept in your REAPER settings for every project.

**Where.** In REAPER choose Options > Preferences (Ctrl+P), then Editing Behavior > Mouse Modifiers. The page has a drop-down called Context at the top. Each context is a part of REAPER's windows: the list below it shows every mouse gesture of that context (left click, left double-click, left drag, and the same with each combination of Ctrl, Shift, Alt and Win), and for each one the action it performs. The names of the contexts and rows differ a little between REAPER versions; look for the ones named here.

**The contexts to change.** Three contexts of the MIDI editor matter, and you must set the rows in each of them:

- MIDI piano roll (the empty space and the background of the roll),
- MIDI note (the middle of a note),
- MIDI note edge (the left and right ends of a note).

**What to set,** for the key choice you use. In every one of the three contexts, find the rows for the combinations below, for the Left drag and for the Left click (and if the list has one, also the Left double click), select the row and choose No action in the drop-down that shows its action.

| Your choice in Settings | Set these combinations to No action |
|---|---|
| Shift+Win (the default) | Shift+Win, Shift+Ctrl+Win, Shift+Alt+Win, Shift+Ctrl+Alt+Win |
| Win key | Win, Ctrl+Win, Alt+Win, Ctrl+Alt+Win |
| Ctrl+Alt | Ctrl+Alt, Shift+Ctrl+Alt, Ctrl+Alt+Win, Shift+Ctrl+Alt+Win |

That is up to four combinations, times left drag and left click, times three contexts. It takes a few minutes. If your REAPER does not list a combination, it has no action there and nothing needs to be done for it.

**What you will still see.** REAPER always selects the note you press on, even when its action is No action. This is wanted: it shows which note you work on, and the white box and Connect notes use the selected notes. The note itself must not change: not move, not get longer or shorter.

**How to check.** Switch MPEcreator on, hold your gesture and press on a note, then let go without moving the mouse. Then do the same with a small drag. The note must stay exactly where it was. If it moves, gets longer or shorter, is split, or a new note appears, one of the rows is still bound: go back to the table and check the combination that you were holding, in the context where it happened (a press in the middle of a note is the MIDI note context; on an end of a note, MIDI note edge; on empty space, MIDI piano roll). Ctrl+Z puts the note back.

**What you lose.** The combinations you set to No action no longer do their normal job in the MIDI editor (for example Shift+click to extend a selection, if you use a key combination with Shift). Everything else is as before. You can restore a row any time by choosing its old action again. If you want to see what a row did, look it up before you change it, and write it down.

**On Linux only: the window manager.** KDE and some other desktops move a window when you hold a modifier key and drag. If the whole REAPER window moves when you use your gesture, change the modifier of the window manager (in KDE: System Settings, Window Management, Window Behavior, Window Actions, "Modifier key") to a key you do not use here.

**The F-key choice and the mouse table.** REAPER's mouse table has no row for an F-key, so REAPER does not know that it is held: it treats the click as a plain left click and moves or selects the note as usual. For that reason the F-key choice does not work well yet and is experimental. Also keep in mind that REAPER uses the F-keys itself, as keyboard shortcuts: look in the Actions list, in the Main and MIDI editor sections, for the F-key that you choose.

## Settings

The Settings page holds what you set once. The **<** button in its top left corner goes back to the main page.

### Keys, range and channels

- **Keys for the mouse gestures.** Ctrl+Alt, Win key, Shift+Win or F-key. Shift+Win is the default. See The keys. With F-key, a slider for the F-key (F1 to F19) appears.
- **Pitchbend range (semitones).** From 1 to 96, default 48. It must be the range of your instrument. It is remembered between runs.
- **Tick in front for first note in Item.** Off by default, remembered. A bend can only have its value before a note starts if there is a tick before the note. Every note has one, except a note at the very first tick of its MIDI item. With Tick in front on, MPEcreator makes the item one tick longer on the left (about half a millisecond) when you select such a note, and moves everything inside the item one tick later, so all notes stay where they were in the project. The first note then gets its run-up like the others. It is done once per item, Undo takes it back, and a locked item or a looped one is left alone.
  - **The price.** The item no longer starts exactly on its grid line, it starts one tick earlier. If you copy and paste such an item, the pasted item starts at the paste position, and all the notes in it are one tick later than in the original. For most work this makes no difference. If you glue items, align them to the grid, or paste items between exact positions, leave Tick in front off. Without it the bend of a first note at the item start begins on the same tick as the note itself.
- **Never move notes to another channel.** Keeps every note on its own channel, whatever the take looks like, in every mode. In Connect notes a glide that would need a note to move is then not written. It is remembered. A take that already looks like MPE keeps its notes on their channels when you select them (except a note on channel 1), but Connect notes may still move notes there unless this is ticked. See Channels and resets.
- **MPE member channels only (2-16).** See Channels and resets.
- **Lift: lane preset number.** Which saved lane preset the Lift button loads (see The lane buttons).
- **Position of the overlay on the piano roll: Offset X, Offset Y.** Move the layer so that the cyan frame sits on the note. Offset Y is 62 by default, which fits the author's system. Offset X is 0.
- **Back to the default box.** Forgets the boxes you made; no MIDI changes.

### Freehand / Points

- **Smooth button (%).** How much the Smooth button on the roll smooths the line inside the box. The default is 7. It is separate from the Smoothing slider (which smooths a stroke while you draw it).
- **Snap distance (px).** See Snapping to the corners of the notes.
- **Only inside the time selection.** For Freehand and Points: a stroke or an edit is cut at the edges of the time selection. See The time selection.
- **Show the release line.** After a note the last pitch holds for the release time and then goes back to neutral. Both are written in the pitch bend lane either way. By default MPEcreator does not draw that long flat line and the drop on the piano roll. Tick this to draw it. It is remembered. It changes only what you see, not what is written.
- **Back to neutral after the release.** When ticked (the default), the pitch jumps back to neutral after the sound has been released, so the next note on the channel starts clean. The last value holds for the **Release time (s)** slider (0.2 to 8 seconds, default 2; it shows only while the box is ticked): counted from the note end for a curve that ends inside the note, and from the end of your line for a tail you drew past the note end (so a note that is still sounding its release does not flip to 0 when the next note starts). Then the pitch returns to neutral. If you untick the box, the jump comes one tick after a drawn tail. If a curve ends neutral, or an older tail already follows the note, nothing is added. The jump is never placed past the next note's own reset. Connect notes does not use it.
- **Curves in the colours of the channels.** On by default: the curves of the selected and of the other notes take the colour of their channel, from REAPER's default note color map (see Colours of the channels). Off: yellow and grey. It is remembered.

What is no longer a setting: Snap is always on; strokes always wait for Apply; the shortest distance between two written points of a Freehand stroke is fixed at 10 ticks; the curves of all notes are always shown; the box of the selected note is always shown. The diagnostic lines (mouse state, time base, write times) are hidden: set the ExtState `diag` of section `MPEcreator` to 1 if you need them.

**What is remembered.** The pitch bend range, the order of the notes in Connect notes, the Lift preset number, the key choice and the F-key, Tick in front, Never move notes to another channel, Show the release line, Curves in the colours of the channels and the Connect notes settings (seeds, Reach, Unconnected, shapes) are remembered when you close the window. The other settings are not.

## MPEcreator and ReaSnap

MPEcreator works together with ReaSnap, but does not need it: without ReaSnap nothing changes.

- **What is remembered.** What ReaSnap remembers are the Connect notes settings of an item: the three seeds that were used, Reach, Unconnected (%) and the allowed shapes. The notes and their pitch bends are MIDI and are part of the item anyway; the settings are what you need to make the same kind of connections again, or to roll the dice from the same starting point. They are the settings of the Connect! you applied, also when you went back to an earlier one in the History, or moved a slider after it. The other settings of MPEcreator (the gesture keys, Snap distance, Settings) stay as they are on your computer and are not part of a snapshot.
- **When it is written.** The settings are put on the item when you press Apply after a Connect!, and when you leave Connect notes while connections made by Connect! are still waiting. The seeds written are the ones that were really used, also when a seed was set to 0 (a new random seed every time). So a plan you liked can always be found back, even if you rolled the dice on a seed of 0.
- **Capture and Restore.** A ReaSnap Capture takes the settings of every item that has them, together with the settings of the other tools. A Restore puts them back on the items. MPEcreator has a row in the ReaSnap Launcher with its own icon, two notes joined by a red curve. As with the other tools, a Restore does not open any windows by itself: select the item and press S on the MPEcreator row, and MPEcreator opens with the seeds, Reach, Unconnected and the shapes of that snapshot. The status line says that ReaSnap restored them, and they are remembered like settings you typed yourself.
- **Several windows and Close All.** A window that ReaSnap opens is called MPEcreator #1, #2 and so on in the title bar, so that you can tell them apart. The Close All button of ReaSnap closes the MPEcreator windows of the project it belongs to, and leaves the windows of other projects alone.
- **If you do not use ReaSnap.** Then the settings stay on the item (you can ignore them) and MPEcreator remembers the last settings in REAPER itself.

## Undo

Every edit is a REAPER undo step: Ctrl+Z takes it back and Ctrl+Shift+Z brings it back. The curves and the handles follow.

The **Undo** button on the roll does the same as Ctrl+Z, except in three cases. During an edit session (Freehand and Points) it goes back one step of the session (see The edit session and its steps). In Connect notes, once a glide waits (after Connect!, a shape, the end spot or the arrow), it goes back one step of the history of Connect notes (see The history of Connect notes). When something else waits for Apply outside a session (a paste, thinned points), Undo cancels it. Both histories are on the History page, with Redo. **Cancel** takes a whole session or history back at once. After Apply, the Undo button is REAPER's own Undo again; the History page still holds the steps (see After Apply).

### Ctrl+Z or the History page

| | Ctrl+Z (REAPER's Undo) | The History page |
|---|---|---|
| What it goes back over | Every change in the project, MPEcreator's and yours, one at a time | Only MPEcreator's steps on this take (Freehand and Points; Connect notes has its own history) |
| How far per click | One step per press | Any step: click it, back or forward |
| Forward again | Ctrl+Shift+Z | Redo, or click a later step |
| After Apply | Goes on as always | The steps stay; a click on one starts edit mode there |
| A change made with REAPER's own tools | Taken back like any other | Ends the history (Ctrl+Z after Apply too) |
| Other takes, items, tracks | Yes | No: one take; another take ends it |
| How many steps | As set in REAPER | The last 50 |
| Names of the steps | "MPEcreator: ..." in REAPER's Undo History | The note and the action ("C4 ch2   handle moved") |
| The whole edit at once | No: one step per press | Cancel: back to the start of the edit or the last Apply |
| After closing MPEcreator | Still there (it is REAPER's) | Gone |

To take back a whole edit after Apply, use the History page, not Ctrl+Z: click the step before the edit and Apply. Ctrl+Z takes back one written step at a time, and once it has changed the MIDI, the History page has nothing left to go back to.

## Things to know

- MPEcreator edits the active take of the MIDI editor.
- The cyan frame must sit on the note. If it does not, move Offset X and Offset Y in Settings. In the time view of the editor (View, Time base, Project time) MPEcreator follows the same mapping as in the beats view.
- The pitch bend range is the setting of your instrument. MPEcreator cannot read it, so set the same number in Settings.
- A glide replaces the bends of the note that glides. If that note has a curve of its own from another mode, make the curves first and the glides after; Cancel gives the old curve back.
- A glide ignores the Release time and writes no jump back to neutral: it stays on the pitch it arrived at, and the next note on that channel resets the pitch itself.
- A dense curve, such as a played-in bend, is simplified when you edit it with Points and commit.
- Handles that were not drawn with MPEcreator are built from the MIDI and are an approximation.
- The yellow line shows the whole curve of the note as it is stored: the lead-in before the note, the note itself and the release tail. When you correct a part with a time selection, a selection or Shift+Ctrl+Win, the lead-in and the tail stay as they are.
- A curve before the note start or after its end belongs to that note: it is replaced when you draw the note again. MPEcreator stops it at the previous and the next note on the same channel.
- The note you press on is selected, and stays selected afterwards, so you see which note you work on. A selected note is also the one MPEcreator uses when the mouse is not over a note.
- Looking at a note changes nothing, but selecting one may: a note on channel 1, or one that overlaps another on its channel, is moved to a free channel (see Channels and resets), and with Tick in front the item may grow by one tick. The curve is only rewritten when you press on the note with the gesture.
- In edit mode the note stays selected while you work beside it. REAPER can deselect it when you press next to the note (for example Shift+Win+Alt on a handle above or below it); MPEcreator then selects it again at once, so the white box, the handles and edit mode stay. A press on another note selects that note, as always.
- The red line at the bottom of the window is the status line.
- Vibrato: see What MPEcreator does.

## If something goes wrong

| What you see | What to check |
|---|---|
| The REAPER window moves when I drag | Your window manager takes Win+drag. Change its modifier key (see The keys). |
| Nothing happens | The window must say On, the MIDI editor must be open, and the mouse must start over a note (or a note must be selected). |
| My line jumps to unexpected places | Snapping pulls points to the corners of notes. Lower the Snap distance in Settings. |
| The cyan frame is off the note | Move Offset X and Offset Y in Settings until it fits. |
| The wrong note is changed | A selected note is used when the mouse is not over a note. Click on the note you want. |
| A note jumps to another channel | It overlapped another note, it was on channel 1, or it was in the way of a glide in Connect notes. To prevent it, tick Never move notes to another channel in Settings. See Channels and resets. |
| "no member channel (2-16) is free while this note sounds" | More notes sound at once (with their release time) than there are member channels. Make the release time shorter in Settings, spread the notes over two items, untick the member channels setting, or tick Never move notes to another channel. |
| The curve is too big or too small in the sound | The Pitch bend range in Settings must match the instrument. |
| The edit changes the whole note | Tick "Only inside the time selection" in Settings and set a selection, or make a box or a selection with Shift+Ctrl+Win. |
| The time selection edit is refused | The selection does not touch the note. |
| A lane button does nothing | Press it with Shift+Win and a click. Lift needs a saved lane preset first (see The lane buttons). |
| A glide line floats away from its note | The channel still held a pitch from an earlier note. Press Connect! or a preset: every note of the glide is reset to 0. |
| The window shows an error message | Copy it and report it. REAPER's ReaScript console shows more. |

## Other systems

MPEcreator is written for Linux and has only been tried there. It uses js_ReaScriptAPI and ReaImGui, which exist for Windows and macOS too, and its core is plain Lua. For the keys, use the F-key choice (see The keys). Not tried elsewhere, and probably different: the Win key as a modifier (Windows keeps it for itself, and on macOS the keys are numbered differently), the screen position of the piano roll (the Offset X/Y sliders were found on Linux), whether the overlay drawing (JS_Composite) behaves the same, and where REAPER keeps `reaper-mouse.ini` for the mouse modifier setting. Until it is tried there, treat it as Linux only.
