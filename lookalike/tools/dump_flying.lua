-- Dumps ZelionDash's real dashboard, mid-flight on an M7R, for the lookalike.
--
-- Same pipeline as tools/dump_screen.lua - the widget's own layout built
-- against the recording LVGL mock - so the picture is what the code draws,
-- not a drawing of it. Only the numbers differ: these are invented, chosen
-- to look like a 12S 700-size helicopter about four minutes into a flight.
--
-- Run from the repo root:
--   lua5.4 lookalike/tools/dump_flying.lua <width> <height> > screen.txt

package.path = "./tools/?.lua;" .. package.path

local Mock   = dofile("tools/mock_edgetx.lua")
local Loader = dofile("tools/loader.lua")

local w = tonumber(arg[1]) or 800
local h = tonumber(arg[2]) or 480

Mock.reset()
Mock.removeRf2()
Mock.state.lcdW, Mock.state.lcdH = w, h
Mock.state.modelName = "OMPHOBBY M7R"

-- Start of flight: a fresh 12S pack, so the session extremes below are the
-- ones a real flight leaves behind (max headspeed and current, min voltages).
local start = {
  {"Hspd", 18, 2180}, {"Vcel", 1, 4.12}, {"Vbat", 1, 49.4},
  {"Bat%", 13, 97},   {"Curr", 2, 112},  {"Tesc", 11, 41},
  {"Vbec", 1, 8.4},   {"Gov", nil, 4},   {"Capa", 14, 120},
  {"RQly", 12, 100},  {"tx-voltage", 1, 8.1}, {"Cels", nil, 12},
  {"Tspd", 18, 9850}, {"Thr", 13, 74},
}
for _, s in ipairs(start) do Mock.addSensor(s[1], s[2], s[3]) end

Mock.install()
Mock.installLvgl()
Mock.installLogos()

local ZD = Loader.load()
ZD.State.reloadModel()

local function step(t)
  for k, v in pairs(t) do Mock.setSensor(k, v) end
  Mock.advanceSeconds(0.2)
  ZD.State.service(Mock.state.time)
end

local function hold(t, seconds)
  step(t)
  for _ = 1, math.ceil(seconds / 0.2) do step({}) end
end

step({})
-- A punch-out: the peaks the footnotes hold. Held past State.VOLT_SETTLE so
-- the voltage dip counts as a real minimum rather than a refused glitch.
hold({ Hspd = 2240, Curr = 148, Thr = 88, Tspd = 10400, Vcel = 3.71,
       Vbat = 44.5 }, 4)
-- Mid-flight cruise, the values on the big numbers.
step({ Hspd = 2150, Vcel = 3.86, Vbat = 46.3, ["Bat%"] = 58, Curr = 38,
       Tesc = 52, Vbec = 8.3, Capa = 2180, RQly = 98, ["tx-voltage"] = 7.9,
       Tspd = 9620, Thr = 61 })
step({ Tesc = 47, Vbec = 8.4 })

ZD.Dashboard.build(w, h)
ZD.State.flightSeconds = 3 * 60 + 42
ZD.Dashboard.update()

local function esc(s)
  return (tostring(s):gsub("\\", "\\\\"):gsub("\t", " "):gsub("\n", " "))
end

print(string.format("SCREEN\t%d\t%d\t%s\t%s", w, h, "dash", ZD.Theme.metrics))
for _, o in ipairs(Mock.lv.objects) do
  local p = o.props
  print(table.concat({
    o.kind,
    tostring(p.x or 0), tostring(p.y or 0),
    tostring(p.w or 0), tostring(p.h or 0),
    tostring(p.color or 0),
    tostring(p.font or 0),
    tostring(p.align or 0),
    tostring(p.rounded or 0),
    tostring(p.filled or 0),
    esc(p.text or p.file or ""),
  }, "\t"))
end
