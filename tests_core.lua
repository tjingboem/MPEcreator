-- plain Lua test of MPEcreator_core.lua:  lua5.4 tests_core.lua
package.path = "./?.lua;" .. package.path
local C = require("MPEcreator_core")
local pass, fail = 0, 0
local function check(ok, name) if ok then pass = pass + 1 else fail = fail + 1; print("FAIL " .. name) end end
local function near(a, b, e) return math.abs(a - b) <= (e or 1e-9) end

-- the chunk from his Linux check
local chunk = "<ITEM\nPOSITION 1\nLENGTH 4\n<SOURCE MIDI\nHASDATA 1 960 QN\n>\nCFGEDIT 1 1 0 1 0 0 1 1 1 0 1 0.25 126 75 1854 954 0 0 0 1 0.0625 0 0 0 0 0.5 0 0 1 64\nCFGEDITVIEW 0 0.017023 32 12 0 0 0 0 0 0.5\nVELLANE 1 50 0\nVELLANE 2 30 0\n>\n"
local v = C.parse_view(chunk, 0)
check(v and near(v.zoom, 0.017023) and v.topPitch == 95 and v.rowHeight == 12 and v.timebase == 0 and v.left == 0 and v.lanesHeight == 80, "parse_view of the real chunk")
check(C.beats(v), "beats timebase")
check(C.parse_view("<ITEM\n>\n", 0) == nil, "no view = nil")
-- two takes: the view of the second one
local two = "<ITEM\nCFGEDITVIEW 0 0.1 10 8\nCFGEDIT 1 1 0 1 0 0 1 1 1 0 1 0.25 0 0 0 0 0 0 0 1\nTAKE\nCFGEDITVIEW 5 0.2 20 16\nCFGEDIT 1 1 0 1 0 0 1 1 1 0 1 0.25 0 0 0 0 0 0 4 1\n>\n"
local t0, t1 = C.parse_view(two, 0), C.parse_view(two, 1)
check(t0 and t0.rowHeight == 8 and t1 and t1.rowHeight == 16 and t1.left == 5 and t1.timebase == 4, "view of take 0 and take 1")
check(C.parse_view(two, 2) == nil, "take 2 does not exist")

-- mapping
local m = C.new_mapper(v, 10, 62)
check(near(m.x(0), 10) and near(m.x(960), 960 * 0.017023 + 10), "x of ppq")
check(near(m.ppq(m.x(1234)), 1234, 1e-6), "ppq(x(p)) = p")
check(near(m.y(95), 62 + 0.5 * 12), "y of the top pitch row (centre)")
check(near(m.y(60), 62 + (95 - 60 + 0.5) * 12), "y of pitch 60")
check(m.pitch_row(m.y(60)) == 60 and m.pitch_row(m.y(60) + 5) == 60 and m.pitch_row(m.y(60) - 5) == 60, "pitch_row finds the row")
check(m.pitch_row(m.y(61)) == 61, "pitch_row, the row above")

-- values
check(C.value_from_y(100, 100, 12) == 8192, "same y = no bend")
check(C.value_from_y(100 - 12, 100, 12) == 8192 + math.floor(8192 / 48 + 0.5), "one row up = one semitone")
check(C.value_from_y(-5000, 100, 12) == 16383 and C.value_from_y(5000, 100, 12) == 0, "values are clamped")
check(near(C.y_from_value(C.value_from_y(70, 100, 12), 100, 12), 70, 0.1), "y -> value -> y")

-- strokes
local pts = { { x = 100, y = 200 }, { x = 150, y = 188 }, { x = 200, y = 176 } }
local b = C.stroke_to_bends(pts, 100, 200, 200, 12)
check(#b == 3 and b[1].f == 0 and b[3].f == 1, "three points over the whole note")
check(b[1].value == 8192 and b[3].value > b[2].value and b[2].value > b[1].value, "rising stroke rises")
local late = C.stroke_to_bends({ { x = 150, y = 188 }, { x = 160, y = 188 } }, 100, 200, 200, 12)
check(late[1].f == 0 and late[#late].f == 1 and late[1].value == late[2].value, "the first value extends back to the note start")
local back = C.stroke_to_bends({ { x = 100, y = 200 }, { x = 190, y = 176 }, { x = 140, y = 150 } }, 100, 200, 200, 12)
local has_mid = false
for _, e in ipairs(back) do if e.f > 0.41 and e.f < 0.89 then has_mid = true end end
check(not has_mid, "going back repaints the stretch it passes")
check(#C.stroke_to_bends({ { x = 120, y = 200 } }, 100, 200, 200, 12) == 2, "a single point is a flat line")
check(#C.stroke_to_bends({}, 100, 200, 200, 12) == 0, "no points, no bends")

-- events
local ev = C.bends_to_events({ { f = 0, value = 8192 }, { f = 0.5, value = 9000 }, { f = 1, value = 9500 } }, 1000, 2000)
check(ev[1].ppq == 1000 and ev[#ev].ppq == 1999 and #ev == 3, "events on ticks, the last one before note-off")
local dense = {}
for i = 0, 2000 do dense[#dense + 1] = { f = i / 2000, value = 8192 + (i % 3) } end   -- tiny wobble: thinned
local thin = C.bends_to_events(dense, 0, 960)
check(#thin < 200 and thin[1].ppq == 0 and thin[#thin].ppq == 959, "a dense stroke is thinned")
local same_tick = C.bends_to_events({ { f = 0, value = 1 }, { f = 0.0001, value = 2 }, { f = 1, value = 3 } }, 0, 100)
check(#same_tick == 2 and same_tick[1].value == 2, "samples on one tick are merged, the later wins")
check(C.value_at({ { ppq = 0, value = 8192 }, { ppq = 100, value = 8292 } }, 50) == 8242, "value_at interpolates")
check(C.value_at({}, 50) == 8192 and C.value_at({ { ppq = 10, value = 9000 } }, 5) == 8192 and C.value_at({ { ppq = 10, value = 9000 } }, 50) == 9000, "value_at edges")

-- seconds timebase
local vs = { left = 0, zoom = 100, topPitch = 95, rowHeight = 12, timebase = 1, lanesHeight = 0 }
local conv = { ppq_to_time = function(p) return p / 1920 end, time_to_ppq = function(t) return t * 1920 end }   -- 120 bpm: 1 s = 1920 ppq
local ms = C.new_mapper(vs, 0, 0, conv)
check(near(ms.x(1920), 100) and near(ms.ppq(100), 1920, 1e-6), "seconds timebase maps through the tempo")

-- vibrato (120 bpm, 960 ppq per quarter: 1 s = 1920 ppq)
local vset = { depth = 100, rate = 5, start = 0.2, ramp = 0.2 }
local ve = C.vibrato_events(0, 3840, {}, vset, conv)    -- a 2 s note
check(ve[1].ppq == 0 and ve[#ve].ppq <= 3839, "vibrato stays inside the note")
local early_flat, peak, last_ok = true, 0, true
for _, e in ipairs(ve) do
    if e.ppq < 0.2 * 3840 - 1 and e.value ~= 8192 then early_flat = false end
    peak = math.max(peak, math.abs(e.value - 8192))
end
check(early_flat, "no vibrato before the start")
check(math.abs(peak - 100 / 100 / 48 * 8192) < 25, "peak depth is the depth in cents")
local crossings = 0
local sgn = 0
for _, e in ipairs(ve) do local d = e.value - 8192; local g = d > 0 and 1 or d < 0 and -1 or 0; if g ~= 0 then if sgn ~= 0 and g ~= sgn then crossings = crossings + 1 end sgn = g end end
check(crossings >= 14 and crossings <= 18, "rate: about 2 crossings per cycle (got " .. crossings .. ")")
check(math.abs(ve[#ve].value - 8192) < 40, "it fades back to the baseline at the end")
local base = { { ppq = 0, value = 9000 }, { ppq = 3840, value = 9000 } }
local vb = C.vibrato_events(0, 3840, base, { depth = 0, rate = 5, start = 0, ramp = 0 }, conv)
check(vb[1].value == 9000 and vb[#vb].value == 9000, "depth 0 keeps the baseline")
check(#C.vibrato_events(0, 3840 * 100, {}, { depth = 50, rate = 10, start = 0, ramp = 0 }, conv) <= 4100, "event count is capped")
check(C.serialize({ { ppq = 1, value = 2 }, { ppq = 3, value = 4 } }) == "1:2;3:4", "serialize")

-- preview points
local cev = { { ppq = 90, value = 8192 }, { ppq = 100, value = 9000 }, { ppq = 150, value = 9500 }, { ppq = 300, value = 8192 } }
local cp = C.curve_points(cev, 100, 200)
check(cp and cp[1].ppq == 100 and cp[1].value == 9000 and cp[#cp].ppq == 199 and #cp == 3, "curve points: start, inner event, end")
check(C.curve_points({ { ppq = 0, value = 8192 } }, 100, 200) == nil and C.curve_points({}, 100, 200) == nil, "neutral note = no curve")
check(C.curve_points({ { ppq = 0, value = 9000 } }, 100, 200) ~= nil, "a held bend from before the note shows")

-- handles
local curve = {}
for i = 0, 100 do curve[#curve + 1] = { ppq = 1000 + i * 10, value = 8192 + i * 40 } end   -- a straight ramp over 1000 ticks
local ctl = C.ctl_from_curve(curve, 1000, 2000)
check(#ctl == 2 and ctl[1].f == 0 and ctl[2].f == 1, "a straight ramp needs two handles")
local wobbly = {}
for i = 0, 400 do wobbly[#wobbly + 1] = { ppq = 1000 + i * 2.5, value = 8192 + math.floor(2000 * math.sin(i / 20)) } end
local wc = C.ctl_from_curve(wobbly, 1000, 2000, 20)
check(#wc <= 20 and #wc >= 6 and wc[1].f == 0 and wc[#wc].f == 1, "dense curve thinned to the limit")
local c3 = { { f = 0, value = 8192 }, { f = 0.5, value = 10000 }, { f = 1, value = 9000 } }
local smp = C.ctl_sample(c3, true, 16)
local mx, mn = 0, 99999
for _, b in ipairs(smp) do mx = math.max(mx, b.value); mn = math.min(mn, b.value) end
check(mx <= 10000 and mn >= 8192, "smooth curve does not overshoot its handles")
check(smp[1].value == 8192 and smp[#smp].value == 9000 and #smp == 33, "smooth sampling: ends and count")
check(#C.ctl_sample(c3, false) == 3, "straight segments need no extra samples")
check(math.abs(C.ctl_value(c3, 0.25, false) - 9096) < 1, "straight value in the middle of a segment")
local m1 = C.copy_ctl(c3)
C.move_handle(m1, 2, 0.9999, 20000)
check(m1[2].value == 16383 and m1[2].f < 1 and m1[2].f > 0.99, "handle is clamped between neighbours and to the range")
C.move_handle(m1, 1, 0.3, 8000)
check(m1[1].f == 0 and m1[1].value == 8000, "endpoint keeps its time")
local a1 = C.copy_ctl(c3)
check(C.add_handle(a1, 0.25, true) == 2 and #a1 == 4 and a1[2].f == 0.25, "add a handle on the curve")
check(C.add_handle(a1, 0.002, true) == nil, "no handle too close to an end")
check(C.delete_handle(a1, 2) and #a1 == 3 and not C.delete_handle(a1, 1) and not C.delete_handle(a1, 3), "delete interior only")
local sh = { { f = 0, value = 8192 }, { f = 1, value = 9192 } }
local straight_mid = C.ctl_value(sh, 0.5, false)
C.set_shape(sh, 1, 0, 300)
check(C.ctl_value(sh, 0.5, false) == straight_mid + 300 - (straight_mid + 300 > 9192 and straight_mid + 300 - 9192 or 0), "bow lifts the middle (clamped to the end values)")
C.set_shape(sh, 1, 0, 3000)
check(C.ctl_value(sh, 0.5, true) == 9192, "a rising segment cannot leave its end values")
C.set_shape(sh, 1, 0, -3000)
check(C.ctl_value(sh, 0.5, true) == 8192, "nor downwards")
local fl = { { f = 0, value = 8192 }, { f = 1, value = 8192 } }
C.set_shape(fl, 1, 0, 400)
check(C.ctl_value(fl, 0.5, true) == 8592, "a flat segment bows up")
local mv = { { f = 0, value = 8192, shape = 400 }, { f = 1, value = 8192 } }
C.move_handle(mv, 2, 1, 9000)
check(mv[1].shape == nil, "moving a handle clears a flat bow")
local big = {}
for i = 0, 40 do big[#big + 1] = { f = i / 40, value = 8192 + i } end
check(C.add_handle(big, 0.9999, true) == nil, "no handle past the end")

-- limited edits
local ex = { { ppq = 1000, value = 9000 }, { ppq = 1500, value = 9000 }, { ppq = 2000, value = 9000 } }    -- flat at +800
local nw = { { ppq = 1000, value = 8192 }, { ppq = 1999, value = 8192 } }                              -- the tool made it neutral
local lim = C.limit_events(ex, nw, 1000, 2000, 1400, 1600, 60)
local function at(list, t) return C.value_at(list, t) end
check(math.abs(at(lim, 1100) - 9000) < 20 and math.abs(at(lim, 1900) - 9000) < 20, "outside the range the existing curve stays")
check(at(lim, 1500) == 8192, "inside the range the new curve applies")
check(at(lim, 1420) > 8192 and at(lim, 1420) < 9000, "blended at the edge, no jump")
check(lim[1].ppq == 1000 and lim[#lim].ppq == 1999, "covers the whole note")
local lim2 = C.limit_events({}, nw, 1000, 2000, 1000, 2000, 60)
check(at(lim2, 1500) == 8192, "no existing curve: neutral stays neutral")

-- smoothing
local zig = {}
for i = 0, 40 do zig[#zig + 1] = { f = i / 40, value = 8192 + (i % 2 == 0 and 600 or -600) } end
local zs = C.smooth_bends(zig, 0.5)
local function range_of(l) local lo, hi = 1e9, -1e9 for _, b in ipairs(l) do lo = math.min(lo, b.value); hi = math.max(hi, b.value) end return hi - lo end
local mid = {}
for i = 30, 90 do mid[#mid + 1] = zs[i] end
check(range_of(mid) < range_of(zig) / 3, "smoothing flattens a zigzag")
check(C.smooth_bends(zig, 0) == zig, "smoothing 0 returns the stroke as it is")
local ramp = {}
for i = 0, 40 do ramp[#ramp + 1] = { f = i / 40, value = 8192 + i * 50 } end
local rs = C.smooth_bends(ramp, 1)
check(rs[1].f == 0 and rs[#rs].f == 1 and rs[1].value == 8192 and rs[#rs].value == 8192 + 2000, "ends and extent are kept")
check(math.abs(rs[60].value - (8192 + 1000)) < 40, "a straight ramp stays straight in the middle")
local sb = C.stroke_to_bends({ { x = 100, y = 200 }, { x = 120, y = 150 }, { x = 140, y = 220 }, { x = 160, y = 140 }, { x = 180, y = 200 } }, 100, 200, 200, 12, 0.8)
check(sb[1].f == 0 and sb[#sb].f == 1 and #sb > 5, "stroke_to_bends smooths and still reaches the note ends")

-- smoothing only where Alt was held
local zp = {}
for i = 0, 40 do zp[#zp + 1] = { x = 100 + i * 5, y = 200 + (i % 2 == 0 and 40 or -40), alt = (i >= 20 and i <= 30) } end
local zm = C.stroke_to_bends(zp, 100, 300, 200, 12, 0.8, true)
local function span(l, f1, f2) local lo, hi = 1e9, -1e9 for _, b in ipairs(l) do if b.f >= f1 and b.f <= f2 then lo = math.min(lo, b.value); hi = math.max(hi, b.value) end end return hi - lo end
check(span(zm, 0.0, 0.35) > 800, "before the Alt section the stroke is raw (span " .. span(zm, 0.0, 0.35) .. ")")
check(span(zm, 0.55, 0.7) < 400, "inside the Alt section it is smoothed (span " .. span(zm, 0.55, 0.7) .. ")")
check(span(zm, 0.85, 1.0) > 800, "after it the stroke is raw again (span " .. span(zm, 0.85, 1.0) .. ")")
local zn = C.stroke_to_bends(zp, 100, 300, 200, 12, 0.8, false)
check(span(zn, 0.1, 0.35) < 400, "without alt_only the whole stroke is smoothed")

-- a stroke that goes on after the note ends (tail)
local tp = { { x = 100, y = 200 }, { x = 150, y = 190 }, { x = 200, y = 180 }, { x = 250, y = 150 }, { x = 300, y = 150 } }   -- the note is x 100..200
local tb = C.stroke_to_bends(tp, 100, 200, 200, 12, nil, nil, true)
check(tb[#tb].f == 2 and tb[#tb].value > tb[3].value, "with a tail the stroke keeps going past f = 1 (f " .. tb[#tb].f .. ")")
local tev = C.bends_to_events(tb, 1000, 2000, 10, 40, true)
check(tev[#tev].ppq == 3000 and tev[1].ppq == 1000, "events reach the tail (last tick " .. tev[#tev].ppq .. ")")
local nb2 = C.stroke_to_bends(tp, 100, 200, 200, 12)
check(nb2[#nb2].f == 1, "without a tail the stroke is cut at the note end")
local nev = C.bends_to_events({ { f = 0, value = 8192 }, { f = 1, value = 9000 } }, 1000, 2000, 10, 40, true)
check(nev[#nev].ppq == 1999, "a stroke that stops inside the note still ends before note-off")
local lt = C.limit_events({}, tev, 1000, 2000, 1500, 2900, 60, 3000)
check(lt[#lt].ppq == 3000, "limit_events can cover a tail (last " .. lt[#lt].ppq .. ")")

-- a stroke may start after / before the note start: no back-extension
local sp = { { x = 150, y = 190 }, { x = 175, y = 185 }, { x = 190, y = 180 } }       -- the note is x 100..200, the stroke starts in the middle
local sb2 = C.stroke_to_bends(sp, 100, 200, 200, 12, nil, nil, true)
check(sb2[1].f == 0.5 and sb2[#sb2].f == 1, "with a tail the stroke starts where it was drawn (f " .. sb2[1].f .. ")")
local sb3 = C.stroke_to_bends(sp, 100, 200, 200, 12)
check(sb3[1].f == 0, "without it the first value is extended back to the note start")
local pre = { { x = 80, y = 190 }, { x = 120, y = 185 }, { x = 190, y = 180 } }       -- starts before the note
local pb = C.stroke_to_bends(pre, 100, 200, 200, 12, nil, nil, true)
check(pb[1].f < 0, "a stroke can start before the note (f " .. pb[1].f .. ")")
local pev = C.bends_to_events(pb, 1000, 2000, 10, 40, true)
check(pev[1].ppq < 1000, "events can be written before note-on (" .. pev[1].ppq .. ")")

-- tails
local gap = 1920 * 2
local tl = { { ppq = 100, value = 9000 }, { ppq = 900, value = 9000 }, { ppq = 1000, value = 9300 }, { ppq = 4000, value = 9500 }, { ppq = 7000, value = 9700 }, { ppq = 9000, value = 9700 }, { ppq = 9001, value = 8192 } }
check(C.tail_chain(tl, 960, math.huge, gap) == 9001, "a tail longer than 4 s (chain of events) is followed to its neutral jump")
check(C.tail_chain(tl, 960, 6000, gap) == 4000, "the tail stops at the limit (the next note's reset)")
local tl2 = { { ppq = 1000, value = 9300 }, { ppq = 9000, value = 9500 } }
check(C.tail_chain(tl2, 960, math.huge, gap) == 1000, "a gap of more than the allowed time ends the tail")
check(C.tail_chain({ { ppq = 100, value = 9000 } }, 960, math.huge, gap) == nil, "no events after note-off = no tail")
check(C.tail_chain({ { ppq = 1000, value = 8192 }, { ppq = 1500, value = 9000 } }, 960, math.huge, gap) == 1500, "a neutral event that is not a jump (a gap before it) does not end the tail")

-- vibrato stronger / weaker over a stretch
do
    local set = { depth = 35, rate = 5, start = 0, ramp = 0 }
    local conv2 = { ppq_to_time = function(p) return p / 1920 end, time_to_ppq = function(t) return t * 1920 end }
    local function amp(evs, a, b)
        local mn, mx = math.huge, -math.huge
        for _, e in ipairs(evs) do if e.ppq >= a and e.ppq <= b then mn = math.min(mn, e.value); mx = math.max(mx, e.value) end end
        return mx - mn
    end
    local vib = C.vibrato_events(0, 7680, {}, set, conv2)          -- a 4 s note with a vibrato everywhere
    local a0 = amp(vib, 1920, 5760)
    local less = C.vibrato_scale(vib, 1920, 5760, "less", set, conv2, 0.4)
    local more = C.vibrato_scale(vib, 1920, 5760, "more", set, conv2, 0.4)
    check(amp(less, 1920, 5760) < a0 * 0.85, "weaker: the wobble in the stretch shrinks (" .. a0 .. " -> " .. amp(less, 1920, 5760) .. ")")
    check(amp(more, 1920, 5760) > a0 * 1.2, "stronger: the wobble grows (" .. a0 .. " -> " .. amp(more, 1920, 5760) .. ")")
    -- the slow curve underneath stays: a ramp with a vibrato on it
    local ramp = {}
    for _, e in ipairs(vib) do ramp[#ramp + 1] = { ppq = e.ppq, value = e.value + math.floor(e.ppq / 7680 * 800) } end
    local less2 = C.vibrato_scale(ramp, 1920, 5760, "less", set, conv2, 3)      -- a lot weaker
    local mid = C.value_at(less2, 3840)
    check(math.abs(mid - (8192 + 400)) < 60, "the slow curve under the vibrato stays (" .. mid .. " vs " .. 8592 .. ")")
    -- flat curve: stronger adds a vibrato of the set depth
    local added = C.vibrato_scale({}, 0, 3840, "more", { depth = 50, rate = 5, start = 0, ramp = 0 }, conv2, 0.4)
    local du = 50 / 100 / C.RANGE * 8192
    check(math.abs(amp(added, 0, 3840) / 2 - du) < du * 0.15, "stronger on a flat stretch adds a vibrato of the set depth (" .. amp(added, 0, 3840) / 2 .. " vs " .. du .. ")")
    local frac = C.vibrato_scale(vib, 1920.4, 5760.7, "less", set, conv2, 0.4)
    local whole = true
    for _, e in ipairs(frac) do if e.ppq ~= math.floor(e.ppq) then whole = false end end
    check(whole and #frac > 10, "a stretch with fractional ends gives events on whole ticks")
    local none = C.vibrato_scale({}, 0, 3840, "less", set, conv2, 0.4)
    check(amp(none, 0, 3840) < 3, "weaker on a flat stretch changes nothing")
end

-- vibrato with an envelope
do
    local conv2 = { ppq_to_time = function(p) return p / 1920 end, time_to_ppq = function(t) return t * 1920 end }
    local function amp(evs, a, b)
        local mn, mx = math.huge, -math.huge
        for _, e in ipairs(evs) do if e.ppq >= a and e.ppq <= b then mn = math.min(mn, e.value); mx = math.max(mx, e.value) end end
        return mx - mn
    end
    local per_cent = 8192 / C.RANGE / 100
    local flat = C.vibrato_envelope({}, 0, 3840, nil, 100, 5, conv2)
    check(math.abs(amp(flat, 200, 3000) / 2 - 100 * per_cent) < 100 * per_cent * 0.1, "flat envelope: peak depth is the set depth (" .. amp(flat, 200, 3000) / 2 .. " vs " .. 100 * per_cent .. ")")
    check(math.abs(flat[#flat].value - 8192) <= 2, "the pitch ends on the curve under the vibrato (" .. flat[#flat].value .. ")")
    local env = { { ppq = 1000, cents = 0 }, { ppq = 2000, cents = 200 }, { ppq = 3000, cents = 0 } }
    local shaped = C.vibrato_envelope({}, 0, 3840, env, 100, 5, conv2)
    check(amp(shaped, 0, 900) < 3 and amp(shaped, 3100, 3800) < 3, "depth is 0 outside the drawn envelope")
    check(amp(shaped, 1700, 2300) / 2 > 150 * per_cent and amp(shaped, 1000, 1300) < amp(shaped, 1700, 2300) * 0.5, "the envelope shapes the depth: big in the middle, small at its start")
    local over = C.vibrato_envelope({ { ppq = 0, value = 9000 } }, 0, 3840, nil, 50, 5, conv2)
    check(math.abs((over[10].value + over[11].value) / 2 - 9000) < 120, "vibrato lies on the curve under it")
    local whole = true
    for _, e in ipairs(C.vibrato_envelope({}, 100.4, 3000.7, nil, 50, 5, conv2)) do if e.ppq ~= math.floor(e.ppq) then whole = false end end
    check(whole, "events are on whole ticks")
end


do
local ctl = {}
for i = 0, 20 do ctl[#ctl + 1] = { f = i / 20, value = 8192 + (i % 2) * 40 + i * 10 } end
local r0, r50, r100 = C.ctl_reduce(ctl, 0), C.ctl_reduce(ctl, 50), C.ctl_reduce(ctl, 100)
check(#r0 == #ctl, "reduce 0 keeps every point")
check(#r100 < #r50 + 1 and #r100 >= 2 and #r50 < #ctl, "more reduction, fewer points (" .. #ctl .. " / " .. #r50 .. " / " .. #r100 .. ")")
check(r100[1].f == 0 and r100[#r100].f == 1, "the two ends stay")
end


do
local pts = { { t = 0, v = 0 }, { t = 0.5, v = 1, shape = 2 }, { t = 1, v = 0.5, shape = 1 }, { t = 1.0, v = 0.5 } }
local out = C.curve_samples({ { t = 0, v = 0, shape = 2 }, { t = 0.5, v = 1 }, { t = 1, v = 0.5 } }, 4)
check(#out == 3 + 4 and out[1].t == 0 and out[#out].t == 1, "curve_samples keeps every point and adds samples on a curved segment (" .. #out .. ")")
local st = C.curve_samples({ { t = 0, v = 0.2, shape = 1 }, { t = 1, v = 0.9 } }, 4)
check(#st == 3 and st[2].v == 0.2 and st[2].t < 1, "a step holds its value until just before the next point")
end

print(string.format("RESULT: %d passed, %d failed", pass, fail))
os.exit(fail == 0 and 0 or 1)
