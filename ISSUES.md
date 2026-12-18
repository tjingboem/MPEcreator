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

(none known)

### 3. Missing (something you expect is not there)

(none known)

### 4. Confusing (it works, but it is hard to know what to do)

(none known)

### 5. Manual


## New

(write here)

## Done

- 17 Dec - any mode - Clear curve, the channel tidy-up and the note reset on the last note of an item - they do not stop at the item's right edge, so a write past it can fail (REAPER keeps nothing there). Only the stroke writes (write_curve) stop there since 17 Dec (0db127e). Found by Claude, not seen by him yet. 18 Dec: CLOSED (his word): since ff6bfb3 the item grows to hold the release, so nothing is written past the edge any more; he could Clear curve on the last note.
- 18 Dec - any mode - the last note of an item, with a release - the pitch went back to 0 one tick before the item edge while the release was still sounding (the 17 Dec fix, 0db127e). His rule: make the item longer, to the end of the release time of Settings. BUILT 18 Dec (S.item_grow in write_curve, also over the start of the next item, his choice; a locked item is still cut). Test 137. His first try (18 Dec): the item grew but the source stayed short (triangles at the old end) and the curve was refused; cause measured in REAPER (the stream read before the growth put the old end back); fixed the same evening; CONFIRMED by him in REAPER (18 Dec).
- 18 Dec - Freehand - a line on the last note, then Apply - the release after the note was drawn as a slow slope down to 0 (it sounded right: the MIDI holds, then drops; capture_20261218_215508). Only the drawing: a held point 1 tick after a sloping one was skipped. FIXED (test 138), CONFIRMED by him in REAPER (18 Dec).
- 18 Dec - History page - no layout of its own in ReaLayout (the places are set in the code). DROPPED on his word: the page has nothing to arrange.
- REAPER's own Undo (Ctrl+Z) after Apply takes back one step of the edit session, not the whole session. 18 Dec, his decision: not a fault; the History page goes back over the whole edit, the manual says so (fd50507).
- 18 Dec - any mode - an item with lots of notes - nothing is written, "no channel of its own and none is free". SOLVED 18 Dec (72aed80): a channel free while the note sounds, release included; the red line names the release time and two items as ways out. Tested by him. (Corrections #62)
- 13 Dec - Freehand - scale the box (top or bottom handle) - the start of the stroke stays attached to the middle of the pitch. SOLVED 18 Dec (468e906), his rule "scaling must be from top to top": the top and bottom handles scale from edge to edge, a straight line stays straight, the neutral reset before the note stays neutral. Tested by him.
- 17 Dec - Freehand - a stroke or an import on the last note of an item - refused: no free member channel (capture_20261217_163609). Cause: the 2 s release hold after the note lay past the item's right edge, REAPER kept nothing there, the count check failed and the MIDI was put back; the message was wrong. His fix (built, test 132, CONFIRMED by him in REAPER): the hold stops and the pitch goes to neutral one tick before the item edge; a curve past the edge ends there. A failed write now says so with the counts (S.refused_msg), Capture records the item end.
- 17 Dec - History - click Apply - the History page is empty: the steps are gone (his question). Built 17 Dec on his choice: the history runs past Apply (test 131); CONFIRMED by him in REAPER.
- 16 Dec - any mode - move a note to another channel by hand (right-click in REAPER), close after a note on that channel that has a curve - the earlier note's held pitch (release time, e.g. 2 s) carries into the moved note: no reset to 0 just before it, and the jump back to 0 lands inside it. Found by Claude reading the code (his question), not seen yet. When MPEcreator writes a curve and the next note on the channel is already there, it is right: the hold stops and the reset goes in one tick before that note (write_curve: `lim`, `next_reset`). Only a note that arrives on the channel later is not handled. Fix proposed; was ON HOLD on his word. 17 Dec: BUILT on his word (`S.tidy_channels`: bends come along, the earlier hold is cut, a neutral on the old channel; undo guard: a bend one tick before the note on its new channel = already there; notes this script moved itself are not cut). Mock test 129. CONFIRMED by him in REAPER 17 Dec. Corrections #61.
- 17 Dec - Points - Shift+Win double-click on the curve - REAPER inserts a note (and the handle is added). Built (his decision, pushed 981b515): Shift+Ctrl+Win click on the curve adds a handle, the double-click is gone (test 124, older tests changed).
- 17 Dec - Points - Shift+Win+Alt click removes a handle; then Apply - the handles stay on the roll and can still be moved, but the white box is gone. Fix built (uncommitted): handles of the selected note go when no note is selected (test 123). Not yet clear why the note lost its selection; probably REAPER's own Shift+Alt+Win click outside the note. Also built (his decision): Points handles work in edit mode only (Edit first), every change is a step of the session, a stroke starts edit mode by itself, Apply/Cancel/Undo as in Freehand; a handle of the curve wins over a box handle in the same spot (test 124). Later the same day, his test: Shift+Win+Alt on a handle still removed the white box, the handles and edit mode (REAPER deselected the note). Built: a selection lost during a gesture press in edit mode is put back at once (test 125). Still happened after that (his report): now also when REAPER deselects on the release of the click (test 127); if it still happens, the red status line text tells more. CONFIRMED by him in REAPER 17 Dec after 4376f8a: deleting a handle stays in edit mode.
- 17 Dec - Points - after changing a curve in Connect notes, Points still showed the old handles (fixed: handles rebuilt from the MIDI, test 126, pushed 4376f8a; CONFIRMED by him in REAPER).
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
