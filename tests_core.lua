-- plain Lua test of ReaMPE_core.lua:  lua5.4 tests_core.lua
package.path = "./?.lua;" .. package.path
local C = require("ReaMPE_core")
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

print(string.format("RESULT: %d passed, %d failed", pass, fail))
os.exit(fail == 0 and 0 or 1)
