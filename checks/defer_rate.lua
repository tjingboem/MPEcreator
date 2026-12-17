-- How often REAPER runs a script frame on this computer (17 Dec 2026, for MPEcreator's lag while scrolling).
-- Run it from the Action List with MPEcreator CLOSED. It measures 6 seconds without a window, then 6 seconds with a small
-- empty ReaImGui window, and prints both to the ReaScript console. Touch nothing while it runs. Normal is about 33 ms.
local phase, t_start, last, gaps, worst = 1, reaper.time_precise(), nil, 0, 0
local n, ctx, report = 0, nil, {}
local function step()
    local now = reaper.time_precise()
    if last then local g = (now - last) * 1000; gaps = gaps + g; n = n + 1; if g > worst then worst = g end end
    last = now
    if phase == 2 then
        reaper.ImGui_SetNextWindowSize(ctx, 350, 400, reaper.ImGui_Cond_FirstUseEver())
        local visible, open = reaper.ImGui_Begin(ctx, "defer rate test", true)
        if visible then reaper.ImGui_Text(ctx, "measuring, touch nothing ..."); reaper.ImGui_End(ctx) end
    end
    if now - t_start >= 6 then
        report[#report + 1] = string.format("%s: time between frames %.0f ms average, %.0f ms worst (%d frames)",
            phase == 1 and "no window" or "empty ReaImGui window", gaps / math.max(1, n), worst, n)
        if phase == 1 then
            phase, t_start, last, gaps, worst, n = 2, now, nil, 0, 0, 0
            ctx = reaper.ImGui_CreateContext("defer rate test")
        else
            reaper.ShowConsoleMsg(table.concat(report, "\n") .. "\n")
            return
        end
    end
    reaper.defer(step)
end
reaper.ShowConsoleMsg("defer rate test: 12 seconds, touch nothing\n")
step()
