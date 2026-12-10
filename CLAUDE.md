# MPEcreator — working handover

Started 21 October 2026. A planned Lua/ReaImGui script for REAPER that highly automates adding MPE to the notes of a MIDI item.
Status (updated 9 Dec 2026): the Linux ReaMPE script (hand-shaping half) lives in this repo, history merged in; the rule-based generator is still idea only. Everything decided so far is in `MPEcreator_idea.md` (read it first); this file is the short form.

## Who and how

tjingboem, composer and developer, Groningen. Terse prose, no bullet lists in replies, no emojis, never the word "honest". Evidence
before code. He tests before committing and commits only when he says "commit and push". Commit messages end with
`Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`. Never kill REAPER. `gh` auth is broken; SSH git works.
Remote: `git@github.com:tjingboem/MPEcreator.git`, branch `master`.

## What it is

Not an editor. The user draws nothing note by note; he sets rules and the tool applies them to every note. The tool detects the
note-on moment, channel, pitch and duration of each note (like the red diamonds in ReaShapeM) and writes MPE: glide (pitch bend),
slide (CC74), press (channel pressure), lift (note-off velocity), and strike (note-on velocity) if wanted.

## Decided

1. At note-off the bend stays as it is. Nothing is reset at the end of a note. The next note on that channel writes its own start
   values just before its note-on (and pressure and slide again right after it).
2. Bends are per channel, so notes on one channel are first spread over channels 2 to 16 (channel 1 reserved) with a conflict graph:
   overlapping or touching notes never share a channel; seeded, so the result is repeatable.
3. Bend range: up to 96 semitones (14 bits is then 1.17 cents per step). Amount limits are set in semitones and converted with the range.
4. Rules are masks, as in ReaMaskM: each rule is a pair of Min and Max envelopes over the item, the range between them can change over
   time. Min above Max collapses to Max (not swapped). A value outside a hard bound is skipped, not clamped. Numbers are shown while
   dragging. Presets in the style of `.mask`; an audition runs the real writer.
5. Glide rules so far: where in the note (a range), how many bends (1 to 5), direction as two probability envelopes (chance of up, chance
   of down) over the item. How the two chances combine is OPEN (one roll per note, two independent rolls, or one roll per bend;
   Claude recommends one roll per bend).
6. The note reader of ReaShapeM becomes a shared library for ReaShapeM and MPEcreator. Not yet looked at how to lift it out.

## Learned from MPElodyne (someone else's MPE editor, licence unknown)

Ideas only; do not copy its code without asking the author. Read and write the raw event stream (`MIDI_GetAllEvts` / `MIDI_SetAllEvts`),
re-read the own output and refuse to write if ownership is ambiguous, event priorities at the same tick, pitch bend as semitones scaled
by the range, channel or polyphonic pressure, microtuning offsets as a base bend, a modulation stack with integrated rate, a pure-Lua
core tested with `lua5.4`.

## Reuse candidates (not yet checked for how easily they lift out)

ReaMaskM: envelope canvas, Min/Max collapse, `.mask` presets, AUDITION, MicroTuning with its MPE channel allocator. ReaNvelopes: curve
engine (`Curve.lua`), DRAW, OSC, RAND, `CurveOut.commitLift` for the note-off velocity. ReaSnap: Integration Contract (pieces 1 to 5).

## Open

The combining rule for up and down. Which bend range ReaSamp's MPE Tabs use in practice (the tool assumes up to 96). The licence of
MPElodyne. Whether the DRAW code is shared as a library or copied. A build order is at the end of `MPEcreator_idea.md`.

## 9 Dec 2026: ReaMPE joins this repo (his decision)

The repo becomes MPEcreator and keeps the history of the Linux ReaMPE (github.com/tjingboem/ReaMPE, left as it is). Two halves of one tool: DRAW (what exists now:
`ReaMPE_Linux.lua`, `ReaMPE_core.lua`, per-note pitch curves, white box, Freehand / Reset to Flat / Vibrato / Smooth, tests `lua5.4 tests_core.lua`,
`lua5.4 tests/mock_reaper.lua`, manual in `doc/ReaMPE_Manual.md`) and GENERATE (the rules and masks of `MPEcreator_idea.md`, not built). Generated curves become one more
source next to Freehand, Vibrato and ReaCat shapes; the lanes (Smoothing, Scale, Depth, Rate) mould any of them. Direction: non-destructive "clay"
(see the memory note project-reampe-clay-vision). File names still say ReaMPE; renaming files and the take keys (ReaMPE_memory, ReaMPE_resets) needs a migration, not done.

## 9 Dec 2026 (late): import from ReaCat
`ReaCat.lua` and `ReaCatPicker.lua` are identical copies of the ReaCat library (as in ReaIR; never edit them here, copy from ~/Claude/ReaCat/lib). `MPEcreator.lua` loads them with pcall (optional). Tools tab: Import curve (Latest / ReaCat...). `do_import` turns the curve into a waiting stroke (`pstroke.exact`, no smoothing): t 0..1 over the box, v 0.5 = pitch line, largest swing = box top/bottom. `C.curve_samples` in the core. Points-mode handles have no cap now (`CTL_MAX = math.huge`). Not tested with a real REAPER/ReaCat yet.

## Glide (9 Dec 2026, night)
Tool 6 (`S.tool == 6`; 5 is used by the box-edit strokes). His spec: the line runs over the FIRST note: start spot at the note start (anchored), end spot at the note end (up/down only), ring = absolute start pitch of the next note (any channel); the end spot snaps to the ring (vertically), a click puts it there. `glide_info`, `glide_press`, `glide_trial` (snapshot, 2-event line via `limited(..., {sx, gx+1}, true, 0)`, edge blend 0), `glide` state = waiting (Apply/Cancel via the same cmd handlers), `glide_draw` for the red spots in `draw`. Straight line only; Bezier handles and presets planned (memory project-mpecreator-glide-idea). The earlier idea (glide from the end of a curve through the gap) was replaced on his word. Mock test (36). The overlay draws held (square) events as a step (`written_events` reads the CC shape).
Glide now handles several selected notes: `glide_notes` (selection in time order), `glide_items` (one item per note except the last; a single selected note glides to the next note in time), `glide = { items, key = signature of the selection, snap, written, hash }`; an item is written only when `touched`. In Glide mode `cur_box` is a `box_for` of the first selected note only so the Apply/Cancel buttons have a place.
`assign_channels(take)` (button Assign channels in the Glide tools; request flag `assign_req`): greedy by start time over the selected notes; occupancy = start..end + release (`S.hold_s` if `S.hold_on`, else 2 ticks); unselected notes keep their channels and block theirs; a note keeps its channel when free, else it takes the free member channel that was free the longest; bends (from the lead-in/reset to the end of the tail chain on the old channel) are re-addressed in the raw stream, flags kept. Mock test (38).
Glide! button (`glide_req`): sets every item `touched` with `gv = tv`, one `glide_trial`, then `refresh_cache` so the same frame's validity check (hash) does not drop it. Mock test (39). The mock's `MIDI_Sort` now orders equal ticks by channel and value so hashes are stable.

10 Dec: `S.glide_order` ("pitch" default / "sequence", ExtState glide_order): `glide_notes` keeps `sel_seq`, the selection order across frames; pitch mode sorts notes that start within `min_ticks` by pitch. Red line thinner (2 px), one white chevron, start spot radius 2.
Glide bend: item field `bd` (bend units, largest at u = 2/3 = GLIDE_U); `glide_value`, `glide_events` (16 samples when bd ~= 0); the arrow is the handle (`glide_press` kind "bend", click resets). Mock test (40).
Glide ignores the release time: `glide_trial` sets S.hold_on false while writing (jump right after the last event); `assign_channels` occupancy = max(note end, start of the next note in glide order) + 2.
11 Dec: the Vibrato tool is REMOVED (his decision: vibrato from the instrument's LFO, envelopes, REAPER's LFO, or imported from ReaCat). Gone: tool 3 and its UI, vib_* functions, the vibrato functions of the core and their tests. Take records of kind "vib" from older versions are still read and written back untouched; tool number 3 stays unused.
Glide writes no jump back to neutral: S.glide_writing (set in glide_trial) makes write_curve skip `jump`.
Glide: `leaked_start(ev, s)`; `glide_trial` resets (8192 at s-1) the channel of every note A and B of the items when a pitch has leaked in; `glide_item` reads sv = 8192 for such a note. Mock test (41).
A click on the glide arrow now removes the glide (sv = gv = 8192, bd = 0, written flat) instead of straightening it.
Glide presets (`GLIDE_PRESETS`, `glide_set_preset`, request `glide_preset_req`): item fields `sc` (S-curve blend -1..1, smoothstep) and `bd`; buttons in the Glide Tools tab; mock test (42). A read-back item has sc = 0 (shown as the nearest parabola bend).
Glide presets are roll buttons (BTN entries with 5th field, cmd gp_<name>), no longer in the Tools tab.
11 Dec: lane buttons (LANE_BTN, `lane_buttons`, `lane_button_at`, request `lane_req`) in the top right of the roll, always shown: REAPER actions 40366 Pitch, 40312 CC74, 40368 Channel Pressure, 40237 Velocity via MIDIEditor_OnCommand; Lift = 'Load CC/velocity lane preset N' (42000 + N - 1, S.lift_preset, Settings slider, ExtState lift_preset) because there is no off-velocity lane action. MIDIEditor_SetSetting_int 'last_clicked_cc_lane' returns false (read only), tested in REAPER 10 Dec. Mock test (43).
11 Dec: gesture choice 4 = F-key (S.fkey 1..19, VK = 0x6F + n via JS_VKeys_GetState(time_precise)); base = left button + the F-key, Ctrl/Alt/Shift free (Shift + F + click toggles the box). S.mod and S.fkey are remembered (ExtState mod, fkey). Meant for Windows and macOS; untested outside Linux. Mock test (44).
Manual build (11 Dec 2026): `python3 tools/make_manual.py doc/MPEcreator_Manual.md doc/MPEcreator.odt "December 2026"` makes the .odt in the house style (pale yellow page, Arial 10, blue headings with a rule, title page with "user guide", house tables). Copy of ReaIR/tools/make_manual.py plus numbered lists, nested bullets, *italic* and `code`. Do NOT build the .odt with markdown + soffice any more. Markup: `# title`, `## ` chapter, `### ` section, `- ` bullets (indented `- ` = nested), `1. ` numbered, tables with a `|---|` header line, `**bold**`.

12 Dec 2026 (UI clean-up, from TODO.md): the Reset to Flat tool is gone (tool 2 stays unused; its old branches in the stroke code are dead). Its action is the roll button **Clear curve** (cmd `flat_box`, `clear_curve`): Freehand/Points = box of the selected note (own box, time selection, or whole note), Connect notes = every selected note (also drops a waiting glide). The Glide tool is called **Connect notes**, its button **Connect!** (radio label "Connect notes"; the mock keys on it). `glide_guard` / `glide_conflicts` run at the start of `glide_trial`: a note on the gliding note's channel in the stretch start..max(end, next start)+2 makes it call `assign_channels(take, single_next)` (single selected note: its target is the next note in time); no free channel = nothing written. `assign_channels` returns (moved, failed). Leaving Connect notes applies a waiting glide (glide = nil), leaving Freehand applies a waiting stroke or import. Import curve only shows in Freehand. "Back to the default box" lives in Settings; the Help tab is gone (diagnostics are a collapsing header in Settings); the status line is red at the bottom. NOT built: section 2b of TODO.md (Connect from the end of an existing curve): it conflicts with reading back a written glide, design open. Mock tests 45-47.
12 Dec 2026: Freehand corrects (`is_correction(take, note, first, last)`, used in `pstroke_result` and the write-at-once branch): when the note already has a bend between its start and its end and the stroke covers less than 90% of the note, `limited(..., forced = true)` replaces only the stretch drawn over (ends blended, rest kept). A whole-note stroke, a stroke past the note end, or a stroke on a note without a curve works as before (curve of the note, lead and tail, raw stroke kept for Smooth). A correction does not store a raw stroke. Mock test 48.
12 Dec 2026: Import curve also in Points (`import_menu()` in the Tools tab for tools 1 and 4): `do_import` then `apply_stroke` and `active = nil`, so the written curve turns into handles at once (no waiting stroke; Undo takes it back). Mock test 49.
12 Dec 2026: the import takes EVERY point of the curve and ignores ReaCat's Resolution setting (his rule: the ear hears a pitch that does not glide, so reducing points is a creative choice, never imposed). Thinning in Points is only the Reduce points slider (preview, Apply or Cancel). Mock test 51.
12 Dec 2026: while the Reduce points slider is above 0 (thinned handles waiting), an edit of a handle (move, add, delete) no longer commits: `smooth_release` calls `reduce_preview` (new) and the slider keeps its value; Apply writes the edited thinned set, Cancel brings the full set back (edits lost). Mock test 50.
12 Dec 2026 (later): copy and paste of the box (`copy_box`, `paste_box`, `clip`, `paste`; roll buttons Copy and Paste in Freehand and Points, plus "Copy box" and "Paste into the selected notes" in the Tools tab for several targets; cmd copy_box / paste_box). Copy = bends inside the box of the one selected note, relative to the box start. Paste = at the start of every selected note, own size and values, `limited(..., forced)` + `write_curve`, box = custom box of that size; written at once, waiting (`paste` = snapshot + hash, Apply keeps, Cancel restores and forgets the boxes, a changed MIDI hash or Connect notes drops the waiting state). Mock test 52. The red status line is centred at the bottom (CalcTextSize, wraps when long). Apply and Cancel STAY in Connect notes (his decision).
12 Dec 2026 (late): the default box widens in time with a Freehand stroke (`widened_universe` in both stroke paths: waiting and write-at-once): right up to chan_limit (reset before the next note on the channel), left back to lead_floor (end of the previous note on the channel); beyond that the stroke is cut. A box made by hand (Shift+Ctrl+Win+drag, `custom`) never grows. After the write the default box follows the written curve by itself (box_for reads the lead-in and the tail). `enc_raw` writes the values with %.0f (a fractional value broke it). Mock test 53; tests of the old cutting behaviour changed. The red end point on the right box edge is NOT built yet (TODO.md 2b item 6).
12 Dec 2026 (late): the red end point. `endpt_xy`, `pitch_lines`, `snap_pitch`, `endpt_release` (before do_import), `endpt_view` (drawn: white-rimmed red circle on the right box edge at the curve's value there; the pitch lines of the other notes only while it is dragged, the snapped one bright). Freehand (tool 1): press on the point = stroke `{ tool = 8, kind = "endpt" }`, drag snaps vertically to the pitch (note start pitch + its bend at the start) of any other note within max(8, S.snap_r) px; on release the curve inside the box is kept up to its last bend and a line runs to (box hi, value): a waiting `pstroke` (exact), green until Apply. If the curve already touches the edge its last point is replaced. Points (tool 4): the last handle is the end point; its drag snaps to the pitch lines (`smooth_drag`). Time = where the box edge is (Ctrl edge handle, or the default box that widens). Fixed on the way: `active` was used as a global in paste_box (declared too late); now a forward `local active` near pend and pstroke. Mock test 54 (Freehand only; the Points snap is untested in the mock).
12 Dec 2026 (night): a dragged box edge (left or right, Ctrl drag = only the box, and the normal scaling drag) snaps onto the start or end of any note within the Snap distance (`snap_edge_ppq`, needs the Snap setting on); `edge_snap_x` draws a thin red vertical line while it is snapped. So a line can be drawn right up to the start of the note to connect to (his idea, from the screenshot where the box overlapped the start of the next note). Mock test 55.
12 Dec 2026 (night): roll button **Delete** (cmd `delete_box`, Freehand and Points, one selected note): cancels whatever waits (paste, stroke, box edit, thinning), makes the curve flat (inside a box of your own, else the whole note: `clear_curve`) and forgets the box of your own. Mock test 56.
12 Dec 2026 (night, later): the box of the selected note is ALWAYS shown (his decision): the Win+Alt toggle and the Settings checkbox are gone, `S.show_box` is forced true each frame. Delete only flattens the curve (and drops Points handles, `active = nil`) and forgets a box of your own; a default box cannot go. The manual (.odt) still describes Win+Alt hide/show and the checkbox: lines to change in his odt (chapter "When it shows", the F-key paragraph "Shift + the F-key + click shows or hides the box", the Shift+Win table row "Win+Alt (this one shows or hides the box)").
12 Dec 2026 (night, later): roll button **Undo** (cmd `undo_box`, also in Connect notes): something waiting = Cancel, else REAPER Main_OnCommand 40029. Mock test 57.
12 Dec 2026 (night, workflow): his workflow is in TODO.md section 5 (dashed = can change, solid = fixed; green editable, yellow written). Built: box border dashed unless `locked` (boxes[key].locked; `setbox` keeps it; box_for returns `locked`); Apply with nothing waiting fixes the box (cmd apply_box, last branch); `apply_pend(take, keep_open)` fixes the box except for a flat (curve-less) resize; Apply shows while the box is dashed (box_buttons), so button positions shift by one place when nothing waits; Lock button removed; flat green line in a canvas without a curve; box handles grab radius 13 (squares, dots) and 15 (round handle); title bar green while something waits (pstroke, paste, pend, glide.written, active.reduced). Strokes in a fixed canvas (custom box): `limited(..., keep_after, hold_to)` + `limit_events(..., hold_to)`: no end blend, last value holds to the canvas end, no start blend when lo <= note_s + 4; `write_curve` `start_here` writes the first value at note.s - 1 instead of a neutral bend; `lead_floor` and write_curve `lower` clamp to note.s. `is_correction` uses `box_for(take, note, true)` (the written curve, not a custom box). Handles (round, lines) are free while a stroke waits. Test hooks: reset_boxes, show_box, endpt. Mock tests 56-73.
