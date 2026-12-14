# MPEcreator: to do

Made 11 Dec 2026 from his random thoughts; last updated 12 Dec 2026 (end of the session). The .odt is the master of the manual; the md follows it.

## STATE AT THE END OF 13 DEC 2026 (read this first, then the two open issues below)

PUSHED today (3ff9616): the edit session with history (S.sess: steps, Undo/Redo/jump, one Apply, Cancel back to the start), the History page (button left of Settings, default positions in code, not from ReaLayout), stage 3 (handle drags, red end point, connect, import, selection are named steps), edit session always visible (dashed box, green line), box edits scale the first and last bend (limited edge = 1, range rhi + 1), Smooth button default 7, the note's own line drawn after a committed handle drag. All tried by him in REAPER except the last three items (scale ends, Smooth 7, line after drag: not yet confirmed).

UNCOMMITTED (small, mock only, 442 / 8 / 92 pass): write_curve looks the note up again before MIDI_SetNote and reads the channel back (warning in the status); the status after a waiting stroke names the channel move "(note channel A -> B)" and says "the take looks like MPE: notes keep their channel" when that rule is why the note stayed; test 100.

OPEN ISSUE A, DECISION NEEDED FROM HIM: a note on channel 1 stays on channel 1 after draw + Apply (status said "note channel 1 -> 1"). His settings are right (Never move notes unticked, MPE member channels only ticked), so the only path left is `cache.mpe_like` in choose_channel: a take with notes on >= 2 channels, some sounding together, no channel with overlapping notes counts as MPE and every note keeps its channel, also channel 1 (his own documented rule, test "notes of an MPE score keep their channels"). Probable cause: his own earlier edits moved the other notes off channel 1, the take became MPE-like, the last note on channel 1 stays and its bend lands on the manager channel (bends every note). I did NOT change the rule. Options: (1) a note on channel 1 always moves to a free member channel when a bend is written (my recommendation; the keep-rule then holds for channels 2-16; the old test must change), (2) keep the rule, (3) keep and warn in the status. Ask him first thing. To check the guess: repeat the stroke and read the status text.

## OPEN ISSUE (his note, 13 Dec 2026): the start of the stroke and the middle of the pitch

After a box is scaled (a handle dragged), the START of the stroke keeps attaching itself to the middle line of the pitch (the neutral value at the left edge of the box) instead of moving with the rest of the curve. On 13 Dec the blend at both ends of a box edit was removed (limited(..., edge = 1), the range now includes the tick at the box end; test 98) and that fixed the first and last bend in the mock, but he reports the start still sticks in REAPER. To investigate next: the neutral reset bend one tick before the note (note.s - 1) versus the first value of the stroke (the lead tick), what b.pts holds at b.lo, and where the box starts when a stroke starts to the left of the note. Test with a stroke that starts below the pitch line, then drag the bottom handle, and read the first events of the channel.

## State at the end of 12 Dec 2026 (read this first)

PUSHED (1718b07, incl. the red end point, the box edge snap and the crosshair cursor): UI clean-up (Clear curve button, Connect notes + channel check, Import in Freehand and Points with all points, thinned Points handles keep waiting, Freehand correction of a stretch, red larger centred status line, Help tab gone), copy and paste of the box (+ copy flash 0.3 s), faint curves BBBBBB, the default box widening in time with a stroke.

BUILT AND PUSHED, TRIED BY HIM IN REAPER (works, 12 Dec): the red end point (Freehand: new handle on the right box edge, snaps vertically to the pitch of other notes, waiting green line; Points: last handle snaps to the pitch lines). Mock tests 230 pass; the Points snap is not covered by a mock test. Waiting for his "commit and push".

ALSO BUILT AND PUSHED: the box edge snaps onto the start/end of notes while dragged (red vertical line), so the red end point can arrive exactly at the start of the next note (mock test 55).

NEVER SEEN IN REAPER BY HIM (all built 12 Dec): red status font and its centring (ImGui_Attach), Freehand correction (90% rule), Connect! channel check, Clear curve button, Copy/Paste of the box, box widening in time, red end point, Import in Points.

AutoConnect with three seeds BUILT 14 Dec (section 2d), awaiting his REAPER test; the ReaSnap integration contract is NOT built; manual text for him (section 3).

UNFINISHED BUSINESS before the AutoConnect idea:
1. The red end point is uncommitted: test in REAPER, then commit.
2. The box widening: check that the box really follows a stroke past the note end and back to the previous note.
3. Still open from before: what the end point does when the curve does not reach the right edge (now: the held value at the edge); the part of a pasted box before the note start; moving the box alone while a stroke waits (proposed); the F-key choice is remembered between sessions and made the box look dead (open: do not remember it); after thinning in Points moving the slider again re-thins from the full set and loses the edit (no warning); manual text; the "automate this renaming" question; licence file; Windows and macOS (parked).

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

6. BUILT 12 Dec (Freehand and Points, not tried in REAPER; Points snap untested in the mock; open: the end point when the curve does not reach the right edge is the held value at the edge). His idea (12 Dec), answers given: the red end point lives on the RIGHT EDGE of the box, where the curve touches it (value of the curve there). It is dragged near a note and snaps to that note's pitch: the snap is vertical (a pitch line), the time is where the box edge is (moved with the existing Ctrl edge handle). The snap pitches are shown only while the end point is dragged. Two ways to reach a pitch: (1) a note as target: the box edge sits where the second note starts, so the first note is heard, the glide arrives, the second note is heard (two attacks, as Connect notes); (2) a flat line: the box edge lies inside one note, the curve reaches the pitch and the last value holds, so no second attack but the pitch is touched (the plateau imitates a note). Both are the same mechanism; no extra feature for the flat line. Result written as a waiting (green) curve, Apply or Cancel. Connect notes stays the automatic multi-note tool. Open: where the end point is when the curve does not touch the right edge; Freehand has no handles (the end point is a new handle there); Points: the last handle is the end point; the snap pitch of a target note includes the bend that note has at its start.

7. The box adapts in time (his idea and decision, 12 Dec): a stroke drawn past the right or left edge of the DEFAULT box widens the box to where the stroke ends (as it already does for the amplitude), instead of cutting the stroke: right up to the reset before the next note on the channel, left back to the lead-in (just after the end of the previous note on the channel); beyond that the stroke is cut and the status line says why. A box he made himself (Shift+Ctrl+Win+drag) stays fixed: it protects the rest of the note. The red end point moves with the box edge. BUILT 12 Dec (the widening, not yet tried in REAPER).

## 2c. Copy and paste of the box (his idea, 12 Dec) - BUILT 12 Dec (not yet tried in REAPER; open: the part of a box before the note start; the box is only a custom box of the pasted size)

1. Copy takes the white box of the selected note with its content (the curve). Paste puts that box on the selected note(s) at its own size: NOT scaled to the note, so the box may be narrower or wider than the target note. The scaling is done afterwards with the box handles, as for any box. Same bend amounts and same duration as the original.
2. Roll buttons Copy and Paste next to Clear curve in Freehand and Points. Paste waits for Apply or Cancel.
3. Decided (12 Dec): the pasted box starts at the start of the target note; the part beyond the note end becomes the release tail (as a stroke drawn past the end); several target notes are allowed, one Apply for all. Still open: the part before the note start; clipboard only in memory at first.
4. Channels (12 Dec): Paste uses the same automatic channel check as a Freehand stroke (`choose_channel` in `write_curve`): a note on the same channel in the stretch of the pasted box plus its tail moves the target note to a free member channel; none free = nothing written; the setting "Never move notes to another channel" still applies. Several targets: one by one.

## 2d. AutoConnect with a seed (his wild idea, 12 Dec; fits the Michaela family)

1. Connect notes: select notes, press AutoConnect, random connections are made; a seed makes it repeatable (same seed and same selection = same result).
2. My proposal (not decided): what is random = which note glides to which later note (reach: how many notes ahead), which notes stay unconnected (probability), the shape of each glide (one of the 5 presets) and its bend amount. Each note has at most one outgoing glide (one bend per channel); several may arrive at one note. Result written as waiting glides (Apply or Cancel), channel check as in Connect!. Seed field and a Dice button (new seed); the seed is shown in the red status line and remembered. Small parameters first: probability, reach, which shapes are allowed, bend range.
3. His answers (12 Dec): THREE seeds, so one aspect can be varied while the others stay: (a) which note glides to which, (b) the shape of each glide, (c) which notes stay unconnected. Seed range 0 to 9999, 0 = system time (as in his other tools). The settings (seeds and parameters) become part of the ReaSnap system: the ReaSnap Integration Contract (doc/ReaSnap_Integration_Contract.md in ~/Claude/ReaSnap): own serializer, instance number, settings written per item GUID at the Apply of the AutoConnect (SetProjExtState "MPEcreator_ItemSettings"), pending-settings apply at startup, optional Close All, and one line in KNOWN_SCRIPTS in ReaSnap_Core.lua. Proposal: first AutoConnect standalone, then the contract; only the AutoConnect settings go into the snapshot, not all MPEcreator settings. With seed 0 the seed that was used is shown in the status line so the result can be found again. Open: min/max envelopes later.

4. Channels with AutoConnect (his worry, 12 Dec): plan first, move second. 1) the whole random plan from the three seeds (targets, shapes, unconnected notes); 2) ONE channel pass over the whole plan before anything is written (a note keeps its channel when free, else the free channel that has been free the longest: deterministic, so the same seeds give the same channels); 3) write all glides. Re-roll (Dice) = Cancel (snapshot restores notes and bends) then plan again from the original channels. After Apply the channels are final; a later AutoConnect moves a note only when its channel is not free. To check in REAPER: that restoring the snapshot also restores the notes' channels (the mock cannot).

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
9. Tried in REAPER 12 Dec and works: red end point on green and yellow curves, Delete, Undo, box always shown. Built 12 Dec but never seen in REAPER: red status font (needs ImGui_Attach), Freehand correction of a stretch, Connect! channel check, Clear curve button, import only in Freehand. His tests first.

Dropped / done 12 Dec: second Bezier handle (dropped, his decision); courtesy message to the author of reaper-mpe (not needed: he will say "inspired by reaper-mpe, but disappointed by the absence of a Linux version I started my own script" in his own forum topic when he presents MPEcreator); Import curve in Points (built: the curve is written at once and turns into handles, Reduce thins them, Undo takes it back).

Rule (his, 12 Dec): reducing points is always a creative choice, never imposed. The import takes every point of the curve (ReaCat's Resolution setting is ignored); thinning is the Reduce points slider in Points, with preview and Apply or Cancel. The earlier idea of thinning an import automatically to about 10 handles is withdrawn. Built 12 Dec: while the slider is above 0 an edit of a handle stays part of the waiting preview and the slider keeps its value; Apply writes, Cancel brings the full set back. Not decided: moving the slider again after an edit re-thins from the full set and loses the edit (no warning yet).

Decided 12 Dec: Apply and Cancel stay in Connect notes. The red status line is centred at the bottom of the window (built).

Decided 12 Dec (his choice, no change): MPEcreator does NOT ask "convert to channels 2-16?" and does NOT limit itself to selected notes. As now: Freehand and Points edit the note under the pointer, Connect notes and Clear curve/Copy/Paste the selected notes; the channel decision looks at ALL notes of the take, and only the edited note is moved, silently, to a free member channel. Not wanted: a conversion question row, an always-available Convert button, a selected-only rule.

## 5. His workflow (12 Dec 2026, evening): the basis to build on

Dashed = can still change, solid = fixed. Green = editable, yellow = written and fixed.
1. Nothing selected: grey faint curves (built).
2. Select a note: dashed box, flat green line (nothing written). Drag handles to size the canvas (the box stays dashed); Apply fixes the box (solid; the flat line turns yellow). BUILT 12 Dec: Apply with nothing waiting fixes the box; Apply of a box edit fixes it; Lock button removed; the Apply button shows while the box is dashed.
3. Draw or import into the empty canvas: green, stays where drawn, the rest of the canvas flat. BUILT 12 Dec night, CONFIRMED by him 14 Dec (draws anywhere in the box, only that spot changes): in a fixed canvas the line stops where you stopped and its last value holds to the canvas end (no blend back to neutral at the end, also when it reaches the right edge); no blend at the start when the canvas starts within 4 ticks of the note start; the first value is written one tick before note-on (no neutral bend, an older one is replaced); touching notes on one channel can start at their own start (lead_floor and write_curve `lower` clamp to note.s); the white ring on the red spot also matches in ticks (box edge is one tick short of note-off, left as it is).
4. Apply: yellow; a fixed box and a fixed curve; the red spot sits on the right edge of the box (at the end of the flat part). BUILT 13 Dec: Apply of a stroke, an import or a paste fixes the box (solid); not yet for the Points reduce Apply. CONFIRMED by him 14 Dec (red spot and pasting work).
5. Drag a handle or add a cyan dot on a solid box: the box turns dashed, box and curve stretch together (green); Apply makes both fixed again. CHECKED 14 Dec (he looked: 'step 5 looks okay'): this already works for a solid box with a curve (the edit waits as `pend`, so the border is dashed and the curve green until Apply or Cancel); mock test 79. Not yet checked in REAPER.
6. The round handle: same (box turns dashed, move up/down, Apply fixes). NOT yet checked.
7. Shift+Ctrl+Win drag inside the solid box: an inner box (cyan, dashed) = a selection; Clear curve, Import, Draw act only inside it; a click outside ends it. BUILT 14 Dec, awaiting his REAPER test: a Shift+Ctrl+Win drag that starts inside a SOLID box makes the selection (a dashed box keeps the old behaviour: it sets the box); the selection lives inside the solid box (white), is cyan and dashed, and everything acts on it as on a box of its own; a Shift+Ctrl+Win click ends it (so does selecting another note); title bar cyan while it exists (green while something waits). Mock test 82.
Title bar echoes the colours: yellow = on, green = something waits, cyan = selection (cyan not built). Step 8 BUILT 14 Dec, CONFIRMED by him in REAPER (his design): hover the red spot (it grows), Shift+Win+Alt on it = a connection starts (the spot flashes red/white), then Shift+Win+Alt on the destination note: the box edge goes to that note's start and the curve runs from its last bend to the destination's pitch (pitch + its own bend at its start); waits for Apply (green). Any other click cancels. Mock test 83.
Question left open: how a solid box becomes dashed again (a handle press, per step 5).

## 6. State at the end of 12 Dec 2026 (night)

Pushed up to the commit after d559fd9 (this one). Built today after the workflow: steps 1-2 (dashed/solid box, Apply fixes it, flat green line, Lock removed, handle grab radius 13/15), step 3 fixes (above), title bar green while something waits, correction rule on the whole curve span (not the note), the old curve after a corrected stretch stays, handles free while a stroke waits, Delete (curve + own box, flattens, drops Points handles), Undo (Cancel or REAPER undo), box always shown, red spot smaller (hover and drag bigger), guide line only on a whole semitone or a note pitch.
For tomorrow (his tests first): step 3 in REAPER (end height, start from the first value, touching notes, import low start/end), then step 4 (Apply of a stroke also fixes the box; red spot at the right edge), step 5 (handle on a solid box that has a curve: box turns dashed while editing), step 6 (round handle), step 7 (inner selection box, cyan, title bar cyan).
Open: manual odt has a "New text to sort" chapter at the end (his to place; then the md follows); Windows/macOS parked; licence file; F-key setting remembered between sessions; "Back to the default box" lives in Settings only.
Lesson: bugs that show only at big zoom (one tick) came from the box and the curve being one tick off the note edges; test with notes that do not start at tick 0 and with touching notes.

## Keep an eye on (14 Dec 2026)
Clear curve once did not flatten a fixed box whose curve ran past the note end (screenshot: high start, flat, drop at the box end). Not reproducible in the mock (tests 80, 81 pass) and it worked on the next try. If it happens again: note the status line text, whether the bend lane is flat, the state of the box (solid, dashed, smaller box inside) and the channels of the notes.

## State at the end of 14 Dec 2026
Pushed: b333e41 (step 4 fix_box, paste fix, step 5 test 79, release line hidden). UNCOMMITTED: tests 80 and 81 (Clear curve), the flashing Apply button with the repaint guess, TODO and CLAUDE notes.
Confirmed by him in REAPER: steps 3 and 4 (draw anywhere in the box, red spot, pasting), step 5 looks okay. Release line hidden on the roll by default (his choice; Settings "Show the release line"; the 2 s tail is still written, we talked about dropping it and he decided to keep it: bent channels would leak into notes without a curve).
Open: (flashing Apply fixed and confirmed by him); Clear curve once did not flatten (watch); step 6 (round handle) uses the step 5 path, check it; step 7 (inner cyan selection box, cyan title bar) not built; step 8 (red spot snapping to a note start) later; Points reduce Apply does not lock the box; manual odt "New text to sort" is his to place; F-key setting remembered; licence file; Windows/macOS parked; AutoConnect (three seeds) + ReaSnap unbuilt.

## State at the end of 14 Dec 2026 (later)
Pushed up to f51717a. All eight workflow steps are built and confirmed by him in REAPER, step 6 (round handle) too; the round handle is small until hovered. Step 8 connection: Shift+Win+Alt on the hovered red spot, then Shift+Win+Alt on the destination note; the link is stored with the take (confirmed saved after reloading the project), the end is re-pinned after a box edit, cyan ring on the red spot, detach with Shift+Win+Alt on the destination note. The destination keeps its channel (his choice: leave it).
Open: Points reduce Apply does not lock the box; Clear curve once did not flatten (watch); the link does not follow a moved destination note; manual odt "New text to sort" is his to place (md follows; the new features of 14 Dec are not in the manual yet); F-key setting remembered between sessions; licence file; Windows/macOS parked; AutoConnect (three seeds) + ReaSnap unbuilt.

