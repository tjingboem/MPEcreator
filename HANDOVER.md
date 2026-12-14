# MPEcreator handover (14 Dec 2026)

For the next model. Read CLAUDE.md (rules and dated notes), TODO.md (top sections), then this file.

## Working rules (his, standing)
- Terse prose, no emojis, never the word "honest". Stay inside /home/tjingboem/Claude.
- Commit and push ONLY when he says "commit and push": message ends `[skip ci]` and `Co-Authored-By: ...`, then `git push origin master`.
- Never kill REAPER. Stop only processes you started.
- `doc/MPEcreator.odt` is HIS to edit: do not rebuild or change it without asking. Update `doc/MPEcreator_Manual.md` instead.
- He tests in REAPER (Linux/KDE, ReaImGui 0.10.0.5) and directs step by step. Propose, then wait for his yes.
- Main chunk of MPEcreator.lua is at the 200-locals limit: new state goes into S fields or `do ... end` blocks.
- Tests: `lua5.4 tests/mock_reaper.lua` (442 passed), `MOCK_RS=1 lua5.4 tests/mock_reaper.lua` (8), `lua5.4 tests_core.lua` (92).

## State
- Last pushed commit: 3ff9616 (edit session with history, History page, stage 3 steps).
- UNCOMMITTED (small): `write_curve` finds the note again after MIDI_Sort before MIDI_SetNote and reads the channel back (warning if the note did not move); status "note channel A -> B" (+ note when the take looks like MPE); waiting-stroke status text; test 100; notes in CLAUDE.md and TODO.md. Commit only on his word.

## Open issues
1. **Channel 1 note stays on channel 1 (decision needed).** A channel-1 note, drawn on and Applied, kept channel 1; status showed "note channel 1 -> 1". His settings: "Never move notes" unticked, "MPE member channels only (2-16)" ticked. Only remaining path: `cache.mpe_like` in `choose_channel` (`S.keep_channels or cache.mpe_like` returns note.ch). Probably his edits made the take MPE-like. Mock cannot reproduce it (test 100 passes in non-MPE takes). A global change (channel-1 notes always move) broke the documented rule "notes of an MPE score keep their channels" and was reverted.
2. **Proposed design, not yet agreed: check the channel when a single note is selected while MPEcreator is ON.** Settles issue 1. Agreed in principle ("is that not the best place?"); his follow-up concern was Freehand vs Connect notes being independent subsystems. My answer (he has not replied): both write plain pitch bends on the note's channel; the note owns its bends, the MIDI is the truth; "raw", "link", "ctl" metadata are optional and valid only while their hash matches. Plan, two steps:
   - Step 1: one shared `ensure_channel` on newly selected single note, used by Freehand/Points and Connect. Moves channel-1 notes and notes overlapping another note on their own channel (when members-only ticked); "Never move notes" switches it off; the curve moves with the note (reuse Assign-channels code); its own REAPER undo step; decide MPE-like takes (channel-1 note also moves?). A note moving does not break a glide: glides connect by pitch values and each note's bends stay on its own channel.
   - Step 2: Connect saves a "link" record per glide (same pers key as Freehand's red end point: partner note, kind "glide") so both modes show the same connection; either mode treats the other's stroke as the note's current curve (replace = history step).
   - 14 Dec: he said yes; step 1 BUILT (mock test 101, 453 passed), not yet tried in REAPER, uncommitted. Channel-1 notes move even in MPE-like takes (his decision). Step 2 BUILT 14 Dec (test 102; Connect glides stored as links, single note in Connect follows its link, Clear curve in Connect drops links, restore_snapshot clears PERS), not yet tried in REAPER.
3. **Start of the stroke sticks to the middle of the pitch after scaling the box** (TODO.md, "OPEN ISSUE"). The edge-blend fix (`limited(..., {rlo, rhi+1}, true, 1)`) was not confirmed in REAPER. Check the neutral reset bend at note.s-1 against the lead/first value, and `b.pts` at `b.lo`.
4. **One REAPER undo block per session** not done: REAPER's own Undo after Apply should take back the whole session in one step.
5. **History page layout from ReaLayout** not done (defaults in code, `LAY.history`).
6. **Manual**: md updated; odt text for edit mode / session / history still to be written by him (ask before touching).

## Not yet confirmed by him in REAPER
First/last bend scaling after the edge fix; Smooth default 7; line staying after a committed handle drag; earlier: ReaSnap Capture/Restore untested.

## Parked
- Windows/Mac testing (lists in ReaTjingboem: TestList_Windows.md / TestList_Mac.md).
- Tools aware of each other (TODO 2b), AutoConnect with seeds (2d), older items (TODO 4).
- ReaSnap is NOT used for the session history (project level, rebuilds tracks); only an F10 safety net.

## Design anchors (built, pushed, confirmed by him)
Edit session per take (`S.sess`, history of snapshots, Undo/Redo/jump, one Apply or Cancel); actions (stroke, import, paste, Clear curve, Delete, Smooth) start edit mode by themselves; handles, red end dot and selection need a deliberate Edit; History page next to Settings; dashed box and green line while a session is open; selecting another note carries the session (1.5 s grace for REAPER's brief deselect); a plain click is no stroke.
