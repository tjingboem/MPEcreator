# MPEcreator: issues

One line per thing that went wrong or felt wrong. Write it the moment it happens, in your own words:

    - date - mode - what I did - what I saw (screenshot name if there is one)

Example:

    - 14 Dec - Freehand - Smooth in a selection after the note - the curve after the selection was gone

Put new lines under **New** at the bottom. Claude sorts them into the groups below, worst first, and moves them to **Done** with the commit when they are fixed and you have tried them in REAPER.

## Open

### 1. Loses work (a curve or a setting is gone)

(none known)

### 2. Wrong result (it does something, but not what it should)


- 16 Dec - any mode - move a note to another channel by hand (right-click in REAPER), close after a note on that channel that has a curve - the earlier note's held pitch (release time, e.g. 2 s) carries into the moved note: no reset to 0 just before it, and the jump back to 0 lands inside it. Found by Claude reading the code (his question), not seen yet. When MPEcreator writes a curve and the next note on the channel is already there, it is right: the hold stops and the reset goes in one tick before that note (write_curve: `lim`, `next_reset`). Only a note that arrives on the channel later is not handled. Fix proposed, not built; ON HOLD on his word until he works with many notes (ReaMaskM items). Corrections #61.
- 13 Dec - Freehand - scale the box (top or bottom handle) - the start of the stroke stays attached to the middle of the pitch instead of scaling with the rest. A fix for the first and last bend is in (13 Dec). 14 Dec: it happens now and then, not yet known when, so it cannot be repeated yet. When it happens: History page, Capture, and say the file name. (TODO.md: OPEN ISSUE 13 Dec)


### 3. Missing (something you expect is not there)

- REAPER's own Undo (Ctrl+Z) after Apply takes back one step of the edit session, not the whole session in one go.

### 4. Confusing (it works, but it is hard to know what to do)

- The History page has no layout of its own in ReaLayout yet (the places are set in the code).

### 5. Manual

- The odt does not have the history of Connect notes (16 Dec: each Connect!, shape, end spot or arrow drag and Clear curve is a step on the History page; Undo/Redo, Apply keeps the step, Cancel goes back to before the first Connect!). The md has it.
- The odt still has the Delete button (16 Dec: Delete and Clear curve are one button, Clear curve, flat over exactly the white box; the md has it).
- The odt does not have the changes of 14 Dec yet: the channel check when a note is selected, one kind of connection for Freehand and Connect notes, the movable glide arrow, glides only to later notes, the white box as the canvas and the selection as a window in it (Shift+Ctrl+Win inside the box in edit mode makes a selection; a new box needs a drag that starts outside it). The md has them.
- The odt still says the red line of Connect notes runs over the note to its end (16 Dec: a connection always arrives at the start of the later note, also with a gap or an overlap; the md has it).
- The odt does not have the Ch? button (16 Dec: left of Pitch on the roll; held, it shows the channel of every selected note under the note). The md has it.
- The odt does not have the colours of the channels (16 Dec: written and faint curves in the colour of the note's channel, from REAPER's default note color map; Settings checkbox "Curves in the colours of the channels"). The md has it: section "Colours of the channels" under The faint preview, and a Settings bullet.
- The odt chapters "The box" (A smaller box) and "Editing part of a note" (Shift+Ctrl+Win: make the box) still describe the old rule for Shift+Ctrl+Win.

## New

(write here)

## Done

- 16 Dec - window - switching Freehand / Connect notes, or going to Settings, made the whole window vanish a moment and jump (fixed: one size for every page, 350 x 400, the layout squeezed to fit; Settings and History scroll; commit "window 350 x 400")
- 16 Dec - Freehand - Delete with the white box widened before the note left two bends there and the box jumped back; Clear curve looked redundant (changed: one button, Clear curve, flat over exactly the white box or the selection, the box stays; Delete is gone; commit "one Clear curve button")
- 14 Dec - Freehand - a curve drawn past the note end - part of it showed white (fixed: the curve crossed the pitch line with two bends one tick apart, which looked like the jump back to neutral; capture_20261214_151335; commit "white line")
- 14 Dec - Freehand - the round handle moved the curve in pitch and time at once (changed: one drag goes one way, chosen by how it starts; commit "round handle one way")
- 14 Dec - Freehand - Apply with a selection inside the white box - the selection stayed (fixed: Apply applies it and ends it, the white box is solid; commit "Apply ends the selection")
- 14 Dec - Freehand - Edit, add a dot (cyan handle) on the box - it showed for a moment and disappeared (fixed: dots stay on the box after a step; a dot only added is no step; commit "dots stay")
- 14 Dec - Freehand - drag the right handle of a box whose curve ends high - a line slid down to the middle of the pitch after the box (fixed: the end holds for the release time after the box, then jumps; stretch and shrink; commit "release hold after a box edit")
- 14 Dec - Freehand - Edit, Import Latest, drag a box handle - the drag became a stroke and added a peak (fixed: the import becomes a step, the handle scales; commit "handle after import")
- 14 Dec - Freehand - selection inside the white box - the red end point jumped to the selection edge; dragging it erased the curve after it (f407b52)
- 14 Dec - Freehand - Shift+Ctrl+Win drag in a default white box in edit mode - the selection became the white box (f407b52)
- 14 Dec - Freehand - stroke or Smooth in a selection after the note end - the curve after the selection was gone (87f5d3c)
- 14 Dec - Freehand - Ctrl on an edge handle in edit mode - refused with "a box edit waits" (87f5d3c)
- 14 Dec - Connect notes - AutoConnect - a note glided to a note of its own chord and ended in empty space (18a1f6f)
- 13 Dec - Freehand - a channel-1 note stayed on channel 1 after drawing and Apply (ca26566)
