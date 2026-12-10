# MPEcreator: to do

Made 11 Dec 2026 from his random thoughts. 12 Dec: sections 1 and 2 are BUILT and pushed (his tests in REAPER still to come for most of it); section 2b is not built (see there); section 3 waits for him. The .odt is the master of the manual; the md follows it.

## 1. Make the UI more logical (his series of questions, in progress) - BUILT 12 Dec

1. Import curve shows only in Freehand mode, below the Smoothing slider. Switching tool drops a pending import. It needs a white box, so it makes no sense in Glide or Reset.
2. Reset to Flat stops being a tool and becomes the action Clear Curve: a roll button next to the lane buttons, present in Freehand, Points and Glide. It clears the selected notes, or only the part inside the white box when one is drawn. In Glide it clears the whole note including its glide. The tool row becomes Freehand, Points, Glide. Open: the old click-on-a-note reset goes away (he has not said yes to that yet). Tool number 2 stays unused.
3. Smarter connections in Glide (see section 2).
4. Move the button "Back to the default box" from the Tools tab to the Settings tab (it forgets all remembered boxes; it changes no MIDI). Manual to follow.
5. The status line (the helpful messages such as "Glide!: 1 glides written, still waiting: Apply to finish, Cancel to take them back") is shown in red at the bottom of the window. His exception to the rule of keeping comments out of the UI: only messages that help, not explanations. Today it is plain text at the bottom ([MPEcreator.lua:2929](MPEcreator.lua#L2929)); make it red, and check that long messages wrap and that old messages are cleared when they no longer apply.
6. Remove the Help tab (the third tab, [MPEcreator.lua:2914](MPEcreator.lua#L2914)); the manual is the help. Move anything in it that is still needed (for example the Mouse Modifiers hint) to the Settings tab or the manual first.
7. More questions from him to come; add them here.

## 2. Glide: connect any two notes safely - BUILT 12 Dec

1. Selecting two far-apart notes (REAPER's Ctrl+click) and pressing Glide! already works.
2. Automatic channel check in Glide! and when an end spot is dragged by hand: for each pair look at the stretch from the start of the first note to the start of the second, plus 2 ticks. If a note he did not select sits on the first note's channel in that stretch, run the channel assignment for the selected notes first. The status line says what moved. If no channel is free, write nothing and say which pair failed.
3. Assign channels stays as a separate button; the manual no longer tells him to press it first.
4. Mock test: two notes ten notes apart, with a note in between on the same channel.
5. Rename: the Glide option (tool radio and the mode in the UI) is called Connect notes. Decide what the Glide! button is called then (Connect!), and change the manual and README wording to match.

## 2b. The tools aware of each other (his thought, 11 Dec) - NOT built: design open

1. Freehand, Points and Connect notes all show the existing connections (glides) and the existing curves, and know about each other.
2. Example: a note has a weird Freehand curve. Connect notes should then continue from where that curve ends and run to the selected next note, instead of drawing its own line over the whole first note (today it writes over the first note's span and so replaces that curve). The start spot would sit at the end of the existing curve, anchored there.
3. The other way round: Freehand and Points show a glide that already lies on the note, so a curve is drawn with the glide in view and can join it.
4. His correction (11 Dec): the release lets a curve run on past the note's end, so the curve of a note has its own end, usually later than the note. Connect notes puts a red point at that end (the last bend of the chain, release tail included) and connects from there to the selected note; with no curve the point sits at the note's own end as now. The line from that point to the next note is the only part written; the curve before it stays.
5. Why it waits: a glide that is already written is itself a chain of bends from the note start to the next note, so "the end of the curve" would move to the end of the glide and the read-back of a written glide (end spot, Bezier handle) would break. We need a way to tell a drawn curve from a written glide (a mark in the take memory, like the Freehand records) before building. Design question to settle first: where does the "end of the curve" lie when the note has several bends, and does the glide start there or at the last bend that is not the neutral reset? Earlier (9 Dec) he replaced the idea of a glide from the end of a curve through the gap by the line over the first note; this thought brings it back in a refined form. Decide how the two live together.

6. His idea (12 Dec), answers given: the red end point lives on the RIGHT EDGE of the box, where the curve touches it (value of the curve there). It is dragged near a note and snaps to that note's pitch: the snap is vertical (a pitch line), the time is where the box edge is (moved with the existing Ctrl edge handle). The snap pitches are shown only while the end point is dragged. Two ways to reach a pitch: (1) a note as target: the box edge sits where the second note starts, so the first note is heard, the glide arrives, the second note is heard (two attacks, as Connect notes); (2) a flat line: the box edge lies inside one note, the curve reaches the pitch and the last value holds, so no second attack but the pitch is touched (the plateau imitates a note). Both are the same mechanism; no extra feature for the flat line. Result written as a waiting (green) curve, Apply or Cancel. Connect notes stays the automatic multi-note tool. Open: where the end point is when the curve does not touch the right edge; Freehand has no handles (the end point is a new handle there); Points: the last handle is the end point; the snap pitch of a target note includes the bend that note has at its start.

7. The box adapts in time (his idea and decision, 12 Dec): a stroke drawn past the right or left edge of the DEFAULT box widens the box to where the stroke ends (as it already does for the amplitude), instead of cutting the stroke: right up to the reset before the next note on the channel, left back to the lead-in (just after the end of the previous note on the channel); beyond that the stroke is cut and the status line says why. A box he made himself (Shift+Ctrl+Win+drag) stays fixed: it protects the rest of the note. The red end point moves with the box edge. BUILT 12 Dec (the widening, not yet tried in REAPER; the red end point is not built).

## 2c. Copy and paste of the box (his idea, 12 Dec) - BUILT 12 Dec (not yet tried in REAPER; open: the part of a box before the note start; the box is only a custom box of the pasted size)

1. Copy takes the white box of the selected note with its content (the curve). Paste puts that box on the selected note(s) at its own size: NOT scaled to the note, so the box may be narrower or wider than the target note. The scaling is done afterwards with the box handles, as for any box. Same bend amounts and same duration as the original.
2. Roll buttons Copy and Paste next to Clear curve in Freehand and Points. Paste waits for Apply or Cancel.
3. Decided (12 Dec): the pasted box starts at the start of the target note; the part beyond the note end becomes the release tail (as a stroke drawn past the end); several target notes are allowed, one Apply for all. Still open: the part before the note start; clipboard only in memory at first.
4. Channels (12 Dec): Paste uses the same automatic channel check as a Freehand stroke (`choose_channel` in `write_curve`): a note on the same channel in the stretch of the pasted box plus its tail moves the target note to a free member channel; none free = nothing written; the setting "Never move notes to another channel" still applies. Several targets: one by one.

## 3. Manual

1. The paragraph "Two notes far apart" waits for him to paste it into the .odt, then it is copied into the md. Text is in the 11 Dec conversation.
2. After the UI changes: Import curve (Freehand only), Clear Curve (replaces the Reset to Flat section), Glide channel check (drop the Assign channels advice).
3. Manual pointer (his decision, 12 Dec: no Ignore Channels button, no non-MPE mode): MPEcreator is MPE only. For one global curve on one channel (a non-MPE instrument) use ReaCat's Send To MIDI CC, which writes a curve into the CC lane last clicked in the MIDI editor, pitch bend included. Text given to him; goes into the .odt (chapter "What you need" or "Things to know"), then into the md.
4. Do not rebuild the .odt from the md; he edits it by hand. Changes go to him as text.

## 4. Older open items

1. F-key option: REAPER sees a plain click, Shift+F-key opens Save screenset. Ideas: F-key as a Win replacement with a freed mouse modifier, unbind the screenset keys, JS_VKeys_Intercept on Win/Mac, move the box toggle off Shift. Experimental until looked at again.
2. Glide: remember the preset name (an S-curve read back from the take shows as a parabola).
3. Glide: a waiting glide that is dropped leaves its trial bends; restore on drop.
4. Licence file: not decided; MPEcreator may be sold. Check the licences of js_ReaScriptAPI and ReaImGui.
5. Windows and macOS support (parked); the box copy and paste idea (parked).
6. "Automate this renaming" (README question of 11 Dec): never clarified what he meant (Lift preset or Mouse Modifiers set-up). Ask again.
7. Moving the box alone (Shift+Win+Ctrl on an edge) while something waits: allow it for a waiting stroke or paste, keep refusing it for a waiting box edit. Proposed, not decided; needed for Paste.
8. The F-key choice is remembered between sessions and made the box and the lane buttons look dead (12 Dec): do not remember it, or warn on the roll while it is active.
9. Built 12 Dec but never seen in REAPER: red status font (needs ImGui_Attach), Freehand correction of a stretch, Connect! channel check, Clear curve button, import only in Freehand. His tests first.

Dropped / done 12 Dec: second Bezier handle (dropped, his decision); courtesy message to the author of reaper-mpe (not needed: he will say "inspired by reaper-mpe, but disappointed by the absence of a Linux version I started my own script" in his own forum topic when he presents MPEcreator); Import curve in Points (built: the curve is written at once and turns into handles, Reduce thins them, Undo takes it back).

Rule (his, 12 Dec): reducing points is always a creative choice, never imposed. The import takes every point of the curve (ReaCat's Resolution setting is ignored); thinning is the Reduce points slider in Points, with preview and Apply or Cancel. The earlier idea of thinning an import automatically to about 10 handles is withdrawn. Built 12 Dec: while the slider is above 0 an edit of a handle stays part of the waiting preview and the slider keeps its value; Apply writes, Cancel brings the full set back. Not decided: moving the slider again after an edit re-thins from the full set and loses the edit (no warning yet).

Decided 12 Dec: Apply and Cancel stay in Connect notes. The red status line is centred at the bottom of the window (built).
