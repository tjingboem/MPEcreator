# MPEcreator: to do

Made 11 Dec 2026 from his random thoughts. Nothing here is built yet. The .odt is the master of the manual; the md follows it.

## 1. Make the UI more logical (his series of questions, in progress)

1. Import curve shows only in Freehand mode, below the Smoothing slider. Switching tool drops a pending import. It needs a white box, so it makes no sense in Glide or Reset.
2. Reset to Flat stops being a tool and becomes the action Clear Curve: a roll button next to the lane buttons, present in Freehand, Points and Glide. It clears the selected notes, or only the part inside the white box when one is drawn. In Glide it clears the whole note including its glide. The tool row becomes Freehand, Points, Glide. Open: the old click-on-a-note reset goes away (he has not said yes to that yet). Tool number 2 stays unused.
3. Smarter connections in Glide (see section 2).
4. More questions from him to come; add them here.

## 2. Glide: connect any two notes safely

1. Selecting two far-apart notes (REAPER's Ctrl+click) and pressing Glide! already works.
2. Automatic channel check in Glide! and when an end spot is dragged by hand: for each pair look at the stretch from the start of the first note to the start of the second, plus 2 ticks. If a note he did not select sits on the first note's channel in that stretch, run the channel assignment for the selected notes first. The status line says what moved. If no channel is free, write nothing and say which pair failed.
3. Assign channels stays as a separate button; the manual no longer tells him to press it first.
4. Mock test: two notes ten notes apart, with a note in between on the same channel.
5. Rename: the Glide option (tool radio and the mode in the UI) is called Connect notes. Decide what the Glide! button is called then (Connect!), and change the manual and README wording to match.

## 3. Manual

1. The paragraph "Two notes far apart" waits for him to paste it into the .odt, then it is copied into the md. Text is in the 11 Dec conversation.
2. After the UI changes: Import curve (Freehand only), Clear Curve (replaces the Reset to Flat section), Glide channel check (drop the Assign channels advice).
3. Do not rebuild the .odt from the md; he edits it by hand. Changes go to him as text.

## 4. Older open items

1. F-key option: REAPER sees a plain click, Shift+F-key opens Save screenset. Ideas: F-key as a Win replacement with a freed mouse modifier, unbind the screenset keys, JS_VKeys_Intercept on Win/Mac, move the box toggle off Shift. Experimental until looked at again.
2. Glide: second Bezier handle.
3. Glide: remember the preset name (an S-curve read back from the take shows as a parabola).
4. Glide: do Apply and Cancel stay? (advice was to keep them.)
5. Glide: a waiting glide that is dropped leaves its trial bends; restore on drop.
6. Licence file: not decided; MPEcreator may be sold. Check the licences of js_ReaScriptAPI and ReaImGui.
7. Courtesy message to the author of reaper-mpe.
8. Windows and macOS support (parked); the box copy and paste idea (parked).
9. "Automate this renaming" (README question of 11 Dec): never clarified what he meant (Lift preset or Mouse Modifiers set-up). Ask again.
