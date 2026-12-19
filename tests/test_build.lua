-- Exercises the amalgamated dist/ file, not the src/ modules.
--
-- A build that compiles but does not run is the failure mode that matters:
-- on the radio it surfaces as an opaque "widget script error" with no hint of
-- which module broke. So load the real artifact and drive full lifecycles
-- through it, on both screens and on both of its screens.

return function(H, Mock, Loader)

local DIST = "dist/WIDGETS/ZelionDash/main.lua"

-- Read out of the built artifact rather than hard-coded, so a version bump
-- does not need this file edited - and so the test still means something.
local ZD_VERSION = (function()
  local realIo = Mock.realIo or io
  local f = realIo.open(DIST, "r")
  if not f then return "?" end
  local head = f:read(2048) or ""
  f:close()
  return string.match(head, 'VERSION%s*=%s*"([^"]+)"') or "?"
end)()

local ZD_HEADER =
  "date,time,model,seconds,max_rpm,min_cell,min_pack,max_amps," ..
  "max_esc_c,used_mah,end_pct,start_pack,start_cell,avg_amps,min_lq"

local function loadDist()
  local chunk, err = loadfile(DIST)
  if not chunk then error("built file does not compile: " .. tostring(err)) end
  return chunk()
end

local function boot(w, h, opts, setup)
  Mock.reset()
  Mock.removeRf2()
  Mock.state.lcdW, Mock.state.lcdH = w, h
  if setup then setup() end
  Mock.install()
  Mock.installLvgl()
  Mock.installLogos()
  opts = opts or {}
  local widgetDef = loadDist()
  local widget = widgetDef.create({ x = 0, y = 0, w = w, h = h }, opts)
  widgetDef.update(widget, opts)
  -- update() no longer builds the screen - it hands that to the next refresh
  -- so the two do not share one EdgeTX instruction budget (see Widget.update).
  -- The radio calls refresh every 50 ms, so a built screen is still what a
  -- caller has a moment later; boot() spends that frame here rather than
  -- making every test do it.
  widgetDef.refresh(widget, 0, nil)
  Mock.advanceSeconds(0.2)
  return widgetDef, widget
end

local function flying()
  Mock.addSensor("Hspd", 18, 1850)
  Mock.addSensor("Vcel", 1, 3.94)
  Mock.addSensor("Vbat", 1, 47.3)
  Mock.addSensor("Bat%", 13, 68)
  Mock.addSensor("Curr", 2, 42)
  Mock.addSensor("Tesc", 11, 71)
  Mock.addSensor("Gov",  nil, 4)
end

-- What the radio does after a test jumps the clock: keeps refreshing, every
-- 50 ms. A refresh after a long gap may spend itself on a sensor probe and
-- leave sampling to the next call (State.service, splitProbe), and the slow
-- roles - temperatures, Tx battery, cell count - are read every half second
-- (Roles.defs, slow), so this runs long enough for both: 0.6 s of frames.
local function settle(def, widget)
  def.refresh(widget, 0, nil)
  for _ = 1, 12 do
    Mock.advanceSeconds(0.05)
    def.refresh(widget, 0, nil)
  end
end

H.group("build: things the radio cannot do")

-- EdgeTX registers `string` as a plain table and never calls luaopen_string,
-- so strings have no metatable and `s:gsub(...)` raises "attempt to index a
-- string value". Desktop Lua sets that metatable, so nothing here or in the
-- mock can catch it by running the code - it works everywhere except the one
-- place it matters. A scan of the shipped file is the only honest test.
--
-- Cost of learning this the other way: a flight lost to Host.mkdir doing
-- tostring(path):gsub("/+$", "") on the first line that touched the card.

local function scanForStringMethods(path)
  -- Mock.realIo, not io: by now the mock has swapped _G.io for its virtual
  -- filesystem and the built file is on the actual disk.
  local realIo = Mock.realIo or io
  local f = realIo.open(path, "r")
  H.truthy(f, "built file is readable: " .. path)
  local src = f:read("*a")
  f:close()

  local methods = "gsub gmatch find sub lower upper format rep len byte match reverse"
  local offenders = {}

  -- Line by line, with comments stripped: the prose explaining why this rule
  -- exists is full of the very syntax it bans, and a checker that flags its
  -- own rationale gets switched off.
  local n = 0
  for line in string.gmatch(src, "[^\n]*") do
    n = n + 1
    local code = string.gsub(line, "%-%-.*$", "")
    local pos = 1
    while true do
      local s, e, name = string.find(code, "[%w_%)\"'%]]:(%a+)%(", pos)
      if not s then break end
      if string.find(methods, name, 1, true) then
        offenders[#offenders + 1] = string.format("line %d: :%s(", n, name)
      end
      pos = e
    end
  end
  H.eq(#offenders, 0, path .. ": use string." .. "fn(s, ...) instead -- "
       .. table.concat(offenders, ", "))
end

H.test("no string method syntax survives into the build", function()
  scanForStringMethods(DIST)
end)

H.group("build: a hold switch round the wrong way")

-- Reversed, the hold switch freezes the extremes and silences the alerts for
-- the whole flight while looking exactly like a working one. Driven through
-- the built artifact because the inversion lives in the widget's option
-- handling, and the observable effect is a peak that stops moving.

local function heldPeak(invert, switchValue)
  local widgetDef, widget = boot(800, 480,
    { HoldSwitch = "SH", HoldInvert = invert },
    function()
      flying()
      Mock.addSensor("SH", nil, switchValue)
    end)
  -- Parked: hold is only granted with the rotor stopped (State.rotorStopped).
  Mock.setSensor("Hspd", 0)
  Mock.advanceSeconds(0.2)
  settle(widgetDef, widget)
  Mock.setSensor("Curr", 96)            -- a new peak, if it is allowed through
  Mock.advanceSeconds(0.5)
  settle(widgetDef, widget)
  return Mock.lvglText()
end

-- EdgeTX builds the screen while fullscreen (it calls update() on the way in),
-- and LVGL boxes built then stay clickable. Nothing is called on the way out,
-- so unless the widget rebuilds itself those panels sit over the home screen
-- and swallow the tap-and-hold that opens the widget menu (EdgeTX 2.12, Glenn's
-- TX16S). The rebuild has to happen exactly once per change, not every frame.
H.test("leaving fullscreen rebuilds the screen once", function()
  local widgetDef, widget = boot(800, 480, {}, flying)
  widgetDef.refresh(widget, 0, nil)
  local before = Mock.lv.cleared
  Mock.lv.fullscreen = false
  widgetDef.refresh(widget, nil, nil)
  H.eq(Mock.lv.cleared, before + 1, "rebuilt on leaving fullscreen")
  Mock.advanceSeconds(0.1)
  widgetDef.refresh(widget, nil, nil)
  widgetDef.refresh(widget, nil, nil)
  H.eq(Mock.lv.cleared, before + 1, "and not again while it stays out")
  H.truthy(string.find(Mock.lvglText(), "MAX", 1, true), "the dashboard is back")
  Mock.lv.fullscreen = true
  widgetDef.refresh(widget, 0, nil)
  H.eq(Mock.lv.cleared, before + 2, "rebuilt again on going back in")
end)

H.test("held normally, the peak stops moving", function()
  local text = heldPeak(0, 1024)
  H.falsy(string.find(text, "MAX 96", 1, true), "frozen while held")
end)

H.test("not held, the peak follows", function()
  local text = heldPeak(0, -1024)
  H.truthy(string.find(text, "MAX 96", 1, true))
end)

H.test("inverted, the far end of the switch is what holds", function()
  local text = heldPeak(1, -1024)
  H.falsy(string.find(text, "MAX 96", 1, true), "held, the other way round")
end)

H.test("inverted, the near end no longer holds", function()
  local text = heldPeak(1, 1024)
  H.truthy(string.find(text, "MAX 96", 1, true))
end)

H.group("build: RF Tool reaches the screen")

H.test("the RF Tool rows appear on the sensor map", function()
  Mock.reset()
  Mock.state.lcdW, Mock.state.lcdH = 800, 480
  flying()
  Mock.installRf2({ apiVersion = 12.09, modelName = "GOBLIN 700" })
  Mock.install(); Mock.installLvgl(); Mock.installLogos()
  local opts = { SensorMap = 1 }
  local def = loadDist()
  local widget = def.create({ x = 0, y = 0, w = 800, h = 480 }, opts)
  def.update(widget, opts)
  for _ = 1, 70 do
    Mock.advanceSeconds(0.1)
    def.refresh(widget, 0, nil)
  end
  local t = Mock.lvglText()
  H.truthy(string.find(t, "RF TOOL", 1, true), "the row is there")
  H.truthy(string.find(t, "GOBLIN 700", 1, true), "with the FC craft name")
  H.truthy(string.find(t, "137 flights", 1, true), "and the FC's own total")
end)

H.test("and say 'not installed' rather than nothing when it is absent", function()
  local def, widget = boot(800, 480, { SensorMap = 1 }, flying)
  def.refresh(widget, 0, nil)
  local t = Mock.lvglText()
  H.truthy(string.find(t, "RF TOOL", 1, true))
  H.truthy(string.find(t, "not installed", 1, true),
           "absence has to be visible too - a blank row proves nothing")
end)

H.group("build: which timer is being overwritten")

-- Point Time Timer at a timer already in use and it quietly stops being that
-- timer. Nothing else on the radio says which one this widget has taken, so a
-- wrong setting would only surface in the air.

H.test("the flight row names the timer being driven", function()
  local def, widget = boot(800, 480, { SensorMap = 1, TimeTimer = 3 }, flying)
  def.refresh(widget, 0, nil)
  H.truthy(string.find(Mock.lvglText(), "-> T3", 1, true),
           "a wrong timer has to be obvious on the ground")
end)

H.test("and says nothing when no timer is being driven", function()
  local def, widget = boot(800, 480, { SensorMap = 1, TimeTimer = 0 }, flying)
  def.refresh(widget, 0, nil)
  H.falsy(string.find(Mock.lvglText(), "-> T", 1, true),
          "off means off, not a dangling arrow")
end)

H.test("option 1 means EdgeTX timer 1, not timer 2", function()
  -- Timers are 0-based in Lua and 1-based on the settings page. Getting that
  -- wrong would overwrite the neighbouring timer, which is precisely the
  -- accident this label exists to catch.
  local def, widget = boot(800, 480, { SensorMap = 1, TimeTimer = 1 }, flying)
  def.refresh(widget, 0, nil)
  H.truthy(string.find(Mock.lvglText(), "-> T1", 1, true))
end)

H.group("build: artifact")

H.test("exports the EdgeTX widget interface", function()
  Mock.reset(); Mock.install(); Mock.installLvgl()
  local w = loadDist()
  H.eq(w.name, "ZelionDash")
  for _, fn in ipairs({"create","update","refresh","background"}) do
    H.truthy(type(w[fn]) == "function", fn .. " must be a function")
  end
  H.truthy(type(w.options) == "table")
  H.truthy(w.useLvgl, "the dashboard is retained-mode")
end)

H.group("build: dashboard lifecycle")

H.test("a decimal session peak survives a rebuild without safe mode", function()
  -- Session extremes are raw readings. A current sensor reports tenths, so
  -- the MAX under the current tile was 42.3 - and the label formats it with
  -- "%d", which Lua 5.3 and later refuse for a number with a fraction. In a
  -- rebuild that raise failed the build, the ladder retried it twice more and
  -- the pilot got the safe-mode screen, for changing the pack number after a
  -- flight. Every test before this used whole-number sensors.
  local def, widget = boot(800, 480, { Pack = 1 }, function()
    flying()
    Mock.state.sensors[5].value = 42.3          -- Curr
    Mock.state.sensors[6].value = 71.6          -- Tesc
    Mock.state.sensors[1].value = 1849.6        -- Hspd
  end)
  -- A second of flying: the ESC temperature is a slow role, read every
  -- half second, and an extreme needs two readings.
  for _ = 1, 10 do Mock.advanceSeconds(0.1); def.refresh(widget, 0, nil) end
  def.update(widget, { Pack = 2 })
  def.refresh(widget, 0, nil)
  Mock.advanceSeconds(0.1)
  def.refresh(widget, 0, nil)
  H.truthy(Mock.lvglShows("MAX 42"), "the current peak, rounded: " .. Mock.lvglText())
  H.truthy(Mock.lvglShows("MAX 72"), "the ESC peak, rounded")
  H.truthy(Mock.lvglShows("MAX 1850"), "the headspeed peak, rounded")
  def.update(widget, { Pack = 2, SensorMap = 1 })
  def.refresh(widget, 0, nil)
  Mock.advanceSeconds(0.1)
  def.refresh(widget, 0, nil)
  H.falsy(string.find(Mock.lvglText(), "-- SCREEN --", 1, true),
          "the rebuild did not degrade: " .. Mock.lvglText())
end)


H.test("full lifecycle at 800x480 (TX16S Mk3)", function()
  local def, widget = boot(800, 480, nil, flying)
  def.background(widget)
  def.refresh(widget, 0, nil)
  local t = Mock.lvglText()
  H.truthy(string.find(t, "1850", 1, true), "headspeed on screen")
  H.truthy(string.find(t, "HEADSPEED", 1, true))
  H.truthy(string.find(t, "ACTIVE", 1, true), "governor state")
end)

H.test("full lifecycle at 480x320 (TX15)", function()
  local def, widget = boot(480, 320, nil, flying)
  def.refresh(widget, 0, nil)
  H.truthy(string.find(Mock.lvglText(), "1850", 1, true))
end)

H.test("full lifecycle at 480x272", function()
  local def, widget = boot(480, 272, nil, flying)
  def.refresh(widget, 0, nil)
  H.truthy(string.find(Mock.lvglText(), "1850", 1, true))
end)

H.test("repeated frames do not rebuild the screen", function()
  local def, widget = boot(800, 480, nil, flying)
  def.refresh(widget, 0, nil)
  local clears = Mock.lv.cleared
  for _ = 1, 20 do
    Mock.advanceSeconds(0.15)
    def.refresh(widget, 0, nil)
  end
  H.eq(Mock.lv.cleared, clears, "steady state must not tear down and rebuild")
end)

H.group("build: before the heli is powered")

H.test("the dashboard is up before any telemetry arrives", function()
  -- There is no standby screen. A splash used to stand in until telemetry
  -- appeared; showing the real layout says more, because you can see the
  -- widget is alive and waiting on named values rather than just waiting.
  local def, widget = boot(800, 480)
  def.refresh(widget, 0, nil)
  local t = Mock.lvglText()
  H.truthy(string.find(t, "BATTERY", 1, true), "the real layout, immediately")
  H.truthy(string.find(t, "HEADSPEED", 1, true))
  H.truthy(string.find(t, "--", 1, true), "with honest blanks, not zeroes")
  H.truthy(#Mock.lvglImages() > 0, "and the brand is on screen anyway")
end)

H.test("telemetry arriving fills the same screen in place", function()
  local def, widget = boot(800, 480)
  def.refresh(widget, 0, nil)
  local built = Mock.lv.cleared

  -- Heli powered on after the radio. Unbound roles are re-probed on a one
  -- second timer, so the values are not instantaneous by design.
  flying()
  for _ = 1, 15 do
    Mock.advanceSeconds(0.15)
    def.refresh(widget, 0, nil)
  end
  H.truthy(string.find(Mock.lvglText(), "1850", 1, true), "values arrived")
  H.eq(Mock.lv.cleared, built,
       "and nothing was torn down to show them - this transition is where the "
       .. "emergency-mode reboot used to happen")
end)

H.group("build: FC integration")

H.test("shows the flight controller's flight count", function()
  Mock.reset(); Mock.removeRf2()
  Mock.state.lcdW, Mock.state.lcdH = 800, 480
  flying()
  Mock.install(); Mock.installLvgl(); Mock.installLogos()
  Mock.installRf2({ apiVersion = 12.09, modelName = "Goblin 700" })

  local def = loadDist()
  local opts = {}
  local widget = def.create({ x=0, y=0, w=800, h=480 }, opts)
  def.update(widget, opts)
  for _ = 1, 70 do
    Mock.advanceSeconds(0.1)
    def.background(widget)
  end
  def.refresh(widget, 0, nil)

  local t = Mock.lvglText()
  H.truthy(string.find(t, "137 FLIGHTS", 1, true), "FC counter shown")
  H.truthy(string.find(t, "Goblin 700", 1, true), "FC craft name used")
end)

H.group("build: never fault the radio")

H.test("an out-of-memory build degrades instead of raising", function()
  -- EdgeTX puts the transmitter into EMERGENCY MODE when a widget raises.
  -- Running out of memory mid-build must never do that.
  local def, widget = boot(800, 480, nil, flying)
  def.refresh(widget, 0, nil)

  Mock.lvglFailAfter = 20        -- dashboard needs ~65 objects
  local ok = pcall(function()
    for _ = 1, 5 do
      Mock.advanceSeconds(0.2)
      def.refresh(widget, 0, nil)
    end
  end)
  Mock.lvglFailAfter = nil
  H.truthy(ok, "refresh must not propagate the failure")
end)

H.test("safe mode still shows the values that matter", function()
  Mock.reset(); Mock.removeRf2()
  Mock.state.lcdW, Mock.state.lcdH = 800, 480
  flying()
  Mock.install(); Mock.installLvgl(); Mock.installLogos()
  local ZD = Loader.load()
  ZD.State.reloadModel()
  Mock.advanceSeconds(0.2); ZD.State.service(Mock.state.time)

  ZD.Dashboard.buildMinimal(800, 480)
  local t = Mock.lvglText()
  H.truthy(string.find(t, "SAFE MODE", 1, true), "says it is degraded")
  H.truthy(string.find(t, "68%", 1, true), "battery still shown")
  H.truthy(string.find(t, "1850 RPM", 1, true), "headspeed still shown")
  H.truthy(string.find(t, "3.94", 1, true), "cell voltage still shown")
  H.eq(#Mock.lvglImages(), 0, "no bitmap in safe mode")
end)

H.test("safe mode is a fraction of the full dashboard", function()
  local def, widget = boot(800, 480, nil, flying)
  def.refresh(widget, 0, nil)
  local full = #Mock.lv.objects
  local ZD = Loader.load()
  ZD.Dashboard.buildMinimal(800, 480)
  H.truthy(#Mock.lv.objects < full / 3,
           string.format("safe mode %d vs full %d", #Mock.lv.objects, full))
end)

H.test("the full dashboard is what a fresh install shows", function()
  -- There used to be a Level option that stepped the renderer down one
  -- construct at a time, defaulting to safe mode. It existed only to bisect
  -- the emergency-mode reboot on hardware, and that turned out to be
  -- XXLSIZE + BOLD selecting a font index EdgeTX has no font for. Option gone;
  -- the automatic ladder below is the part that still matters.
  Mock.reset(); Mock.removeRf2()
  Mock.state.lcdW, Mock.state.lcdH = 800, 480
  flying()
  Mock.install(); Mock.installLvgl(); Mock.installLogos()
  local def = loadDist()
  local widget = def.create({ x=0, y=0, w=800, h=480 }, {})
  def.update(widget, {})            -- no options at all
  Mock.advanceSeconds(0.2)
  -- Two frames, because the first one is the build and the second is the one
  -- that fills it in. See Widget.refresh for why those are separate calls.
  def.refresh(widget, 0, nil)
  def.refresh(widget, 0, nil)
  local t = Mock.lvglText()
  H.falsy(string.find(t, "SAFE MODE", 1, true), "not degraded out of the box")
  H.truthy(string.find(t, "1850", 1, true), "headspeed on screen")
  H.truthy(#Mock.lvglImages() > 0, "and the artwork is on")
  for _, name in ipairs({"ArmSwitch", "HoldSwitch", "SensorMap"}) do
    local found = false
    for _, o in ipairs(def.options) do if o[1] == name then found = true end end
    H.truthy(found, name .. " must survive")
  end
  for _, o in ipairs(def.options) do
    H.truthy(o[1] ~= "Level", "the Level option is gone")
  end
end)

H.test("a build that keeps failing still lands on something drawable", function()
  -- The ladder: full -> no logo -> no rounded corners -> safe mode. Nothing
  -- selects those any more, so this is the only thing exercising them.
  local def, widget = boot(800, 480, nil, flying)
  def.refresh(widget, 0, nil)
  Mock.lvglFailAfter = 3
  local ok = pcall(function()
    Mock.advanceSeconds(5)
    Mock.setSensor("Hspd", 0)
    for _ = 1, 20 do Mock.advanceSeconds(0.3); def.refresh(widget, 0, nil) end
  end)
  Mock.lvglFailAfter = nil
  H.truthy(ok, "a failing build must never propagate out of refresh")
end)

H.group("build: alerts")

H.test("a sounding alert names itself on the strip", function()
  -- The radio may be muted, and a buzz pattern is not self-explanatory.
  local def, widget = boot(800, 480, nil, flying)
  for _ = 1, 80 do
    Mock.advanceSeconds(0.1)
    def.refresh(widget, 0, nil)
  end
  H.falsy(string.find(Mock.lvglText(), "ALERT", 1, true), "quiet so far")

  Mock.setSensor("Vcel", 3.20)
  for _ = 1, 20 do
    Mock.advanceSeconds(0.1)
    def.refresh(widget, 0, nil)
  end
  local t = Mock.lvglText()
  H.truthy(string.find(t, "ALERT: CELL", 1, true), "and says which")
  H.falsy(string.find(t, "NO HYPE", 1, true), "the slogan stands down")
end)

H.test("alerts sound while another screen is in front", function()
  -- background() runs when the widget is not the visible one. A low cell does
  -- not stop mattering because the pilot opened the model setup page.
  local def, widget = boot(800, 480, nil, flying)
  for _ = 1, 80 do
    Mock.advanceSeconds(0.1)
    def.background(widget)
  end
  Mock.played = {}
  Mock.setSensor("Vcel", 3.10)
  for _ = 1, 20 do
    Mock.advanceSeconds(0.1)
    def.background(widget)
  end
  H.truthy(#Mock.played > 0, "still audible off-screen")
end)

H.test("ENTER on the sensor map sounds one alert, and only one", function()
  -- This was an option, edge-triggered on being switched from off to on, and
  -- it took two bugs to make a toggle behave like a button. It is a button now:
  -- EdgeTX allows ten widget options and this widget wanted eleven, so the
  -- least valuable slot paid for the pack number.
  local def, widget = boot(800, 480, { SensorMap = 1 }, flying)
  def.refresh(widget, 0, nil)
  Mock.played = {}

  def.refresh(widget, EVT_VIRTUAL_ENTER, nil)
  local afterPress = #Mock.played
  H.truthy(afterPress > 0, "the press sounded nothing")

  -- Every frame after it is an ordinary refresh, not a held key.
  for _ = 1, 20 do def.refresh(widget, 0, nil) end
  H.eq(#Mock.played, afterPress, "one press, one alert")

  def.refresh(widget, EVT_VIRTUAL_ENTER, nil)
  H.truthy(#Mock.played > afterPress, "a second press sounds another")
end)

H.test("and nowhere else - ENTER on the dashboard is not a control", function()
  -- The sensor map is a page you go to on purpose. The dashboard is what is in
  -- front of a pilot in the air, and a key that buzzes there is a key that gets
  -- pressed by accident with the heli flying.
  local def, widget = boot(800, 480, nil, flying)
  def.refresh(widget, 0, nil)
  Mock.played = {}
  def.refresh(widget, EVT_VIRTUAL_ENTER, nil)
  H.eq(#Mock.played, 0, "the dashboard answered a key press")
end)

H.test("the option switches them off", function()
  local def, widget = boot(800, 480, { Alerts = 0 }, flying)
  Mock.setSensor("Vcel", 3.10)
  for _ = 1, 150 do
    Mock.advanceSeconds(0.1)
    def.refresh(widget, 0, nil)
  end
  H.eq(#Mock.played, 0)
end)

H.group("build: sensor map")

-- These assert on LVGL objects, not on lcd.draw* calls. The screen was written
-- in immediate mode and drew literally nothing on hardware for its entire
-- existence - a widget that declares useLvgl gets refresh(nullptr), so every
-- lcd.draw* returns on the null buffer. The tests passed anyway, because the
-- mock recorded calls the radio was discarding.

H.test("nothing anywhere tries to draw in immediate mode", function()
  -- The guard against that whole class of bug returning.
  local def, widget = boot(800, 480, { SensorMap = 1 }, flying)
  Mock.immediateDrawAttempts = 0
  def.refresh(widget, 0, nil)
  def.refresh(widget, 0, nil)
  H.eq(Mock.immediateDrawAttempts, 0,
       "lcd.draw* is a no-op on an LVGL widget - use lvgl objects")

  local def2, w2 = boot(800, 480, nil, flying)
  Mock.immediateDrawAttempts = 0
  def2.refresh(w2, 0, nil)
  H.eq(Mock.immediateDrawAttempts, 0, "and on the dashboard too")
end)

H.test("the option switches to the diagnostics screen", function()
  local def, widget = boot(800, 480, { SensorMap = 1 }, flying)
  def.refresh(widget, 0, nil)
  local t = Mock.lvglText()
  H.truthy(string.find(t, "SENSOR MAP", 1, true), "diagnostics header")
  H.truthy(string.find(t, "Hspd", 1, true), "bound sensor listed")
  H.truthy(string.find(t, "Headspeed", 1, true), "under its role name")
end)

H.test("switching back rebuilds the dashboard", function()
  local def, widget = boot(800, 480, { SensorMap = 1 }, flying)
  def.refresh(widget, 0, nil)
  H.truthy(string.find(Mock.lvglText(), "SENSOR MAP", 1, true))

  def.update(widget, { SensorMap = 0 })
  def.refresh(widget, 0, nil)
  local t = Mock.lvglText()
  H.falsy(string.find(t, "SENSOR MAP", 1, true), "diagnostics gone")
  H.truthy(string.find(t, "1850", 1, true), "dashboard is back")
end)

H.test("the diagnostics list scrolls on the small screen", function()
  local def, widget = boot(480, 320, { SensorMap = 1 }, flying)
  def.refresh(widget, 0, nil)
  local first = Mock.lvglText()
  for _ = 1, 8 do def.refresh(widget, 100, nil) end
  H.truthy(first ~= Mock.lvglText(), "roles past the fold must be reachable")
end)

H.test("scrolling cannot run off either end of the list", function()
  local def, widget = boot(800, 480, { SensorMap = 1 }, flying)
  def.refresh(widget, 0, nil)
  local top = Mock.lvglText()
  for _ = 1, 40 do def.refresh(widget, 101, nil) end   -- PREV, past the start
  H.eq(Mock.lvglText(), top, "held at the top")
  for _ = 1, 200 do def.refresh(widget, 100, nil) end  -- NEXT, past the end
  local bottom = Mock.lvglText()
  for _ = 1, 20 do def.refresh(widget, 100, nil) end
  H.eq(Mock.lvglText(), bottom, "and at the bottom")
end)

H.test("scrolling does not rebuild the screen", function()
  local def, widget = boot(800, 480, { SensorMap = 1 }, flying)
  def.refresh(widget, 0, nil)
  local built, objects = Mock.lv.cleared, #Mock.lv.objects
  for _ = 1, 30 do def.refresh(widget, 100, nil) end
  H.eq(Mock.lv.cleared, built, "rows are rewritten, not recreated")
  H.eq(#Mock.lv.objects, objects)
end)

H.test("the flight log reports itself, since it is otherwise silent", function()
  -- It writes once, at landing, and says nothing. Without this line there is
  -- no way to tell it is working short of pulling the card.
  local def, widget = boot(800, 480, { SensorMap = 1 }, flying)
  def.refresh(widget, 0, nil)
  local t = Mock.lvglText()
  H.truthy(string.find(t, "FLIGHT LOG", 1, true))
  H.truthy(string.find(t, "zeliondash.csv", 1, true), "and where it writes")
  H.truthy(string.find(t, "FLYING, from rotor", 1, true),
           "and how it decided the heli is flying")
  H.truthy(string.find(t, "no flight yet", 1, true),
           "an empty log says why, rather than looking like a failure")
end)

-- The diagnostics screen is consulted to find out why a tile shows dashes, so
-- the value column has to say more than the dashboard, not less.

H.test("a coded reading is shown by name, not just by number", function()
  local def, widget = boot(800, 480, { SensorMap = 1 }, flying)
  def.refresh(widget, 0, nil)
  local t = Mock.lvglText()
  H.truthy(string.find(t, "4 ACTIVE", 1, true),
           "the dashboard says ACTIVE; a bare 4 here tells the pilot less "
           .. "than the screen they were already looking at")
end)

H.test("values carry their units", function()
  local def, widget = boot(800, 480, { SensorMap = 1 }, flying)
  def.refresh(widget, 0, nil)
  local t = Mock.lvglText()
  -- The point is not decoration: this screen exists to catch a binding that
  -- grabbed the wrong sensor, and the unit is the tell.
  H.truthy(string.find(t, "1850 rpm", 1, true), "headspeed in rpm")
  H.truthy(string.find(t, "47.30 V", 1, true), "pack voltage in volts")
  H.truthy(string.find(t, "42 A", 1, true), "current in amps")
  H.truthy(string.find(t, "71 ", 1, true), "esc temperature carries a unit")
end)

H.test("roles that bound to nothing fold into one counted line", function()
  local def, widget = boot(800, 480, { SensorMap = 1 }, flying)
  def.refresh(widget, 0, nil)
  local t = Mock.lvglText()

  H.truthy(string.find(t, "unbound", 1, true), "the fold line is present")
  -- Folded, not hidden. The names still have to be there or the screen has
  -- stopped answering "which roles found nothing".
  H.truthy(string.find(t, "Tail speed", 1, true), "and still names them")
  H.truthy(string.find(t, "Power", 1, true))

  -- The whole point of folding: every bound role reaches the first page,
  -- which is what the ten dead rows used to cost.
  for _, role in ipairs({ "Headspeed", "Pack voltage", "Cell voltage",
                          "Battery %", "Current", "ESC temp", "Governor" }) do
    H.truthy(string.find(t, role, 1, true),
             role .. " must be on the first page without scrolling")
  end
end)

-- Is this role drawn as a row of its own, or only mentioned inside the fold?
--
-- Exact match, and that is the whole point. A folded role still puts its name
-- on the screen, inside a comma-separated list, so any substring search
-- answers yes either way and proves nothing. Only a row has a label equal to
-- the role name.
local function hasOwnRow(role)
  for _, o in ipairs((Mock.lv or {}).objects or {}) do
    if o.kind == "label" and tostring(o.props.text or "") == role then
      return true
    end
  end
  return false
end

H.test("an important role that bound to nothing is never folded away", function()
  -- Only headspeed and pack voltage bound, so Battery %, Current, ESC temp and
  -- Governor are all unbound AND important. An unbound important role is a
  -- warning drawn amber; folded into a list of names it is a warning nobody
  -- reads. These are the rows the fold must leave alone.
  local def, widget = boot(800, 480, { SensorMap = 1 }, function()
    Mock.addSensor("Hspd", 18, 1850)
    Mock.addSensor("Vbat", 1, 47.3)
  end)
  def.refresh(widget, 0, nil)

  H.truthy(string.find(Mock.lvglText(), "unbound", 1, true),
           "the fold must have happened for this to mean anything")
  for _, role in ipairs({ "Battery %", "Current", "ESC temp", "Governor" }) do
    H.truthy(hasOwnRow(role),
             role .. " is important and unbound - it must keep its own row, "
             .. "not be folded into the list")
  end
  -- And the roles that are not important did fold, or nothing was gained.
  H.falsy(hasOwnRow("Tail speed"),
          "an ordinary unbound role should have folded away")
end)

-- Every label on the sensor map fits the box it was given. The dashboard's
-- overlap test clamps a label to its box before checking neighbours, which is
-- right for the tiles - their boxes are deliberately wider than their text -
-- but wrong here, where the box IS the column and anything past it is clipped
-- by LVGL on the radio. A clipped sensor name on the diagnostics screen is a
-- diagnostics screen that lies by omission.
local function assertSensorMapFits(what)
  local over = {}
  for _, o in ipairs(Mock.lv.objects) do
    local text = o.props.text
    if o.kind == "label" and (text or "") ~= "" and (o.props.w or 0) > 0 then
      local h  = Mock.fontHeight(o.props.font)
      local tw = math.floor(#text * h * 0.55)
      if tw > o.props.w then
        over[#over + 1] = string.format("%q needs %dpx, box is %dpx",
                                        text, tw, o.props.w)
      end
    end
  end
  H.eq(#over, 0, what .. ": " .. table.concat(over, "; "))
end

H.test("every sensor map label fits its column", function()
  for _, size in ipairs({ {800, 480}, {480, 320} }) do
    for _, withRf in ipairs({ false, true }) do
      local w, h = size[1], size[2]
      local def, widget = boot(w, h, { SensorMap = 1, TimeTimer = 3 }, function()
        flying()
        Mock.addSensor("Capa", 14, 1240)
        Mock.addSensor("Vbec", 1, 8.1)
        Mock.addSensor("RQly", 12, 92)
        if withRf then
          Mock.installRf2({ apiVersion = 12.09, modelName = "OMPHOBBY M7R" })
        end
      end)
      def.refresh(widget, 0, nil)
      -- Fly long enough for the time-remaining figure to appear on the flight
      -- row: it is the longest thing that row ever says.
      local used = 1240
      for _ = 1, 30 do
        used = used + 10
        Mock.setSensor("Capa", used)
        Mock.setSensor("Bat%", 68 - (used - 1240) / 25)
        Mock.advanceSeconds(1)
        def.refresh(widget, 0, nil)
      end
      local what = string.format("%dx%d %s RF Tool", w, h, withRf and "with" or "without")
      assertSensorMapFits(what .. " page 1")
      for _ = 1, 30 do def.refresh(widget, 100, nil) end
      assertSensorMapFits(what .. " last page")
    end
  end
end)

H.test("the sensor map says which build is running", function()
  -- It was knowable only by spotting which features were present, which is a
  -- guess dressed as a diagnosis. "Have you copied the new file yet?" has no
  -- answer without this, and it is asked on every single update.
  local def, widget = boot(800, 480, { SensorMap = 1 }, flying)
  def.refresh(widget, 0, nil)
  local t = Mock.lvglText()
  H.truthy(string.find(t, "SENSOR MAP", 1, true), "still says what it is")
  H.truthy(string.find(t, tostring(ZD_VERSION), 1, true),
           "and which version drew it")
end)

H.test("the log row counts the file, not the session", function()
  -- The row above it carries the flight controller's lifetime total. A session
  -- counter cannot be read against that: restarting the widget resets one
  -- number and not the other, so "1 written" beside "2 flights" said nothing
  -- about whether a flight had been lost. Two totals of the same thing can.
  local def, widget = boot(800, 480, { SensorMap = 1 }, flying)
  Mock.writeFile("/LOGS/zeliondash.csv",
                 ZD_HEADER .. "\n" ..
                 "2026-01-01,10:00,A,120," .. string.rep(",", 10) .. "\n" ..
                 "2026-01-01,10:30,A,140," .. string.rep(",", 10) .. "\n")
  def.refresh(widget, 0, nil)
  local t = Mock.lvglText()
  H.truthy(string.find(t, "2 in log", 1, true),
           "two records already on the card, before this session flew any")
  H.falsy(string.find(t, "written", 1, true), "not a session counter")
end)

H.test("an empty log still says so rather than showing a zero", function()
  local def, widget = boot(800, 480, { SensorMap = 1 }, flying)
  def.refresh(widget, 0, nil)
  H.truthy(string.find(Mock.lvglText(), "no flight yet", 1, true))
end)

H.test("volts read as volts, not sometimes as whole numbers", function()
  -- The adaptive rule rounds anything within 0.05 of a whole number to an
  -- integer, which is right for rpm and mAh. In a voltage column it means the
  -- same field reads 45 V one moment and 45.09 V the next.
  local def, widget = boot(800, 480, { SensorMap = 1 }, function()
    flying()
    Mock.setSensor("Vbat", 45.00)
    Mock.addSensor("Vbec", 1, 8.00)
  end)
  def.refresh(widget, 0, nil)
  local t = Mock.lvglText()
  H.truthy(string.find(t, "45.00 V", 1, true), "pack voltage keeps its decimals")
  H.truthy(string.find(t, "8.00 V", 1, true), "and so does the BEC rail")
  H.falsy(string.find(t, "|45 V", 1, true), "never the bare integer")
end)

H.test("the config row names the sections that applied", function()
  local def, widget = boot(800, 480, { SensorMap = 1 }, function()
    flying()
    Mock.writeFile("/WIDGETS/ZelionDash/sensors.cfg",
                   "[*]\nescTemperature = Tesc\n")
  end)
  def.refresh(widget, 0, nil)
  local t = Mock.lvglText()
  H.truthy(string.find(t, "CONFIG", 1, true), "the row is there")
  H.truthy(string.find(t, "[*]", 1, true), "and names what applied")
  H.truthy(string.find(t, "1 override", 1, true), "and how much of it")
end)

H.test("a config that reached this model at all says so", function()
  -- A section header is a MODEL name, not an aircraft name. One written for
  -- the helicopter rather than for the EdgeTX model it flies on matches
  -- nothing, applies nothing, and is otherwise completely silent: the roles
  -- just fall back to guessing. This is the row that says so.
  local def, widget = boot(800, 480, { SensorMap = 1 }, function()
    flying()
    Mock.state.modelName = "Omphobby M7R"
    Mock.writeFile("/WIDGETS/ZelionDash/sensors.cfg",
                   "[>Rotorflight]\nthrottle = off\n")
  end)
  def.refresh(widget, 0, nil)
  local t = Mock.lvglText()
  H.truthy(string.find(t, "no section for this model", 1, true),
           "a file that applied nothing here must not look like one that did")
  H.truthy(string.find(t, "0 overrides", 1, true))
end)

H.test("a settings-only config counts as having applied", function()
  -- [battery] is a reserved section rather than a role table, so it was
  -- invisible to the row that reports what applied: a file whose only override
  -- was a reserve or a threshold read "no section for this model", in amber,
  -- while that override was in force. The row exists to catch a config that is
  -- silently doing nothing, and this was it pointed the wrong way.
  local def, widget = boot(800, 480, { SensorMap = 1 }, function()
    flying()
    Mock.state.modelName = "Omphobby M7R"
    Mock.writeFile("/WIDGETS/ZelionDash/sensors.cfg",
                   "[battery]\nreservePct = 40\n")
  end)
  def.refresh(widget, 0, nil)
  local t = Mock.lvglText()
  H.falsy(string.find(t, "no section for this model", 1, true),
          "a reserve that IS in force must not read as one that applied nothing")
  H.truthy(string.find(t, "battery", 1, true), "and names the section")
  H.truthy(string.find(t, "1 override", 1, true))
end)

H.test("a config that applied nothing does not look like one that worked", function()
  -- The words alone are not enough. This row is read at a glance among a dozen
  -- others, and if the failure is drawn in the same colour as the success it
  -- is not a diagnostic - it is another line of text to skim past.
  local function configColour(setup)
    local def, widget = boot(800, 480, { SensorMap = 1 }, setup)
    def.refresh(widget, 0, nil)
    for _, o in ipairs(Mock.lv.objects) do
      local t = tostring(o.props.text or "")
      if string.find(t, "override", 1, true) then return o.props.color end
    end
  end

  local worked = configColour(function()
    flying()
    Mock.state.modelName = "Goblin 700"
    Mock.writeFile("/WIDGETS/ZelionDash/sensors.cfg",
                   "[Goblin 700]\nescTemperature = Tesc\n")
  end)
  local silent = configColour(function()
    flying()
    Mock.state.modelName = "Goblin 700"
    Mock.writeFile("/WIDGETS/ZelionDash/sensors.cfg",
                   "[Some Other Heli]\nescTemperature = Tesc\n")
  end)

  H.truthy(worked ~= nil and silent ~= nil, "both rows must exist")
  H.truthy(worked ~= silent,
           "a config that reached this model and one that did not are drawn "
           .. "the same colour")
end)

H.test("no config file, no config row", function()
  -- The normal case. Everything auto-detects, and a row saying "no file" every
  -- time is a row spent on nothing.
  local def, widget = boot(800, 480, { SensorMap = 1 }, flying)
  def.refresh(widget, 0, nil)
  H.falsy(string.find(Mock.lvglText(), "CONFIG", 1, true))
end)

H.test("a failed write says so on the sensor map", function()
  local def, widget = boot(800, 480, { SensorMap = 1 }, flying)
  Mock.state.readOnly = true
  Mock.setSensor("Hspd", 1850)
  for _ = 1, 300 do Mock.advanceSeconds(0.1); def.refresh(widget, 0, nil) end
  Mock.setSensor("Hspd", 0)
  -- Long enough to clear the settle window: the row is formatted at the landing
  -- but held back for its rested voltage, so the card is not touched - and the
  -- write cannot have failed - until that window is out.
  for _ = 1, 600 do Mock.advanceSeconds(0.1); def.refresh(widget, 0, nil) end
  Mock.state.readOnly = false
  H.truthy(string.find(Mock.lvglText(), "FAILED", 1, true),
           "a card that will not take the write must not fail quietly")
end)

-- Moving a pilot's data, even wreckage, happens behind their back, so the one
-- screen that reports this widget to itself has to say it did.
--
-- The wreckage is injected into a log the widget wrote rather than into a
-- hand-built file: that is how the damage actually happens - a power cut
-- during the whole-file rewrite - and it keeps the header out of this test,
-- where a hard-coded copy would go stale on the next column.
H.test("rows moved out of the log are reported, with the file that has them",
function()
  local def, widget = boot(800, 480, { SensorMap = 1 }, flying)
  local function fly()
    Mock.setSensor("Hspd", 1850)
    for _ = 1, 300 do Mock.advanceSeconds(0.1); def.refresh(widget, 0, nil) end
    Mock.setSensor("Hspd", 0)
    for _ = 1, 600 do Mock.advanceSeconds(0.1); def.refresh(widget, 0, nil) end
  end

  fly()
  local log = Mock.state.files["/LOGS/zeliondash.csv"]
  H.truthy(log, "a flight reached the card")
  Mock.state.files["/LOGS/zeliondash.csv"] = log .. "2026-08-02,10:0\0\1GOB\4\0,3.6\n"

  fly()
  local t = Mock.lvglText()
  H.truthy(string.find(t, "unreadable", 1, true), "the screen says so")
  H.truthy(string.find(t, "zeliondash.bad.csv", 1, true),
           "and names the file the rows are in")
  H.truthy(string.find(Mock.state.files["/LOGS/zeliondash.bad.csv"] or "",
                       "GOB", 1, true),
           "which really does hold them")
end)

H.test("the roles come first; healthy artwork does not lead the list", function()
  -- The full artwork block used to lead, from when a missing PNG was the open
  -- problem. Seven rows of it pushed the governor - the row actually being
  -- looked for - off the bottom of the screen. Then a one-line "2 ok" summary
  -- led instead, which at the larger row font was still a row the roles
  -- needed. Now it heads its own detail block at the bottom, and only leads
  -- when it has something to report (see the missing-PNG test below).
  local def, widget = boot(800, 480, { SensorMap = 1 }, flying)
  def.refresh(widget, 0, nil)
  local t = Mock.lvglText()
  H.falsy(string.find(t, "ARTWORK", 1, true),
          "artwork that loaded has nothing to say on the first page")
  H.truthy(string.find(t, "RF TOOL", 1, true), "the status block leads")
  H.truthy(string.find(t, "Governor", 1, true), "the roles fit on one screen")

  -- Still there, and still says whether they loaded - at the bottom.
  for _ = 1, 30 do def.refresh(widget, 100, nil) end
  local bottom = Mock.lvglText()
  H.truthy(string.find(bottom, "ARTWORK", 1, true), "summary heads the detail")
  H.truthy(string.find(bottom, "2 ok", 1, true), "and says whether they loaded")
end)

H.test("holding the sensor map open does not re-probe the artwork", function()
  -- The dashboard's rebuild path has been guarded against this since the heap
  -- exhaustion that faulted the script; the sensor map's had not been. It
  -- rebuilds its rows on EVERY refresh, and the artwork block was the one part
  -- of them that touches the card - a directory listing and a Bitmap.open per
  -- PNG, where probing costs what displaying costs. Left open, that decoded
  -- the whole artwork set at the radio's frame rate: the map dropped frames,
  -- and the heap it churned was no longer enough for Dashboard.build to afford
  -- its own bitmap, so the logo silently fell off the dashboard.
  local def, widget = boot(800, 480, { SensorMap = 1 }, flying)
  def.refresh(widget, 0, nil)
  local after = Mock.bitmapOpens
  for _ = 1, 30 do def.refresh(widget, 0, nil) end
  H.eq(Mock.bitmapOpens, after, "the artwork must be probed once, not per frame")
end)

H.test("a reading that comes back to where it was is drawn again", function()
  -- The per-frame writers skip the work when the value has not changed, which
  -- means the record of what a label shows has to be updated by EVERY path
  -- that writes it. A "--" written around the gate would leave the memo
  -- claiming a number the label no longer shows, and the radio going quiet and
  -- returning at the same voltage would keep "--" on screen.
  -- "TxBt" is the name the transmitter battery role actually binds; a name
  -- that binds nothing lands on a spare tile instead and exercises a
  -- different writer, which is how an earlier version of this test passed
  -- while the top bar was broken.
  local def, widget = boot(800, 480, { SensorMap = 0 }, function()
    flying()
    Mock.addSensor("TxBt", 1, 7.9)
  end)
  def.refresh(widget, 0, nil)
  H.truthy(Mock.lvglShows("7.9"), "drawn to begin with")

  Mock.removeSensor("TxBt")
  Mock.advanceSeconds(5)
  settle(def, widget)
  H.falsy(Mock.lvglShows("7.9"), "gone when the sensor is")

  Mock.addSensor("TxBt", 1, 7.9)
  Mock.advanceSeconds(5)
  settle(def, widget)
  H.truthy(Mock.lvglShows("7.9"), "and drawn again on its return")
end)

H.test("a rebuilt screen is drawn from scratch, not from what the last one showed", function()
  -- The shadow is cleared on a rebuild and the memos have to go with it.
  -- One outliving the other would skip writes the empty shadow was counting
  -- on, and the screen would come back with holes in it.
  local def, widget = boot(800, 480, { SensorMap = 0 }, flying)
  def.refresh(widget, 0, nil)
  H.truthy(string.find(Mock.lvglText(), "1850", 1, true), "headspeed is drawn")

  def.update(widget, { SensorMap = 0 })     -- an options change rebuilds
  def.refresh(widget, 0, nil)
  H.truthy(string.find(Mock.lvglText(), "1850", 1, true), "and drawn again after a rebuild")
  H.truthy(string.find(Mock.lvglText(), "3.94", 1, true), "cell voltage too")
end)

H.test("a screen that is not moving stops building strings for it", function()
  -- The point of the memos. Before them the dashboard formatted about
  -- thirty-seven strings a frame whether or not a reading had moved, which on
  -- a radio with this little heap is the whole cost of the screen. A number
  -- here in the hundreds means a writer has gone back to formatting first and
  -- asking questions afterwards.
  local def, widget = boot(800, 480, { SensorMap = 0 }, flying)
  def.refresh(widget, 0, nil)

  local real, n = string.format, 0
  string.format = function(...) n = n + 1; return real(...) end
  for _ = 1, 20 do
    Mock.advance(2)
    def.refresh(widget, 0, nil)
  end
  string.format = real
  H.truthy(n < 40, "built " .. n .. " strings over 20 still frames, expected well under 40")
end)

H.test("gating the strings does not freeze the clock", function()
  -- Every lazy line is keyed on the readings behind it, and the clock's key is
  -- whole seconds. A key that missed would leave the timer reading 0:00 for
  -- the whole flight, which is the failure this whole change risks.
  local def, widget = boot(800, 480, { SensorMap = 0 }, flying)
  def.refresh(widget, 0, nil)
  H.truthy(Mock.lvglShows("0:00"), "starts at zero")

  Mock.advanceSeconds(75)
  settle(def, widget)
  H.falsy(Mock.lvglShows("0:00"), "and does not stay there")
end)

H.test("the pack line follows the cell count as well as the voltage", function()
  -- One line built from two readings. Keyed on the voltage alone it would
  -- still say "47.3 V" after the cell count arrived.
  local def, widget = boot(800, 480, { SensorMap = 0 }, flying)
  def.refresh(widget, 0, nil)
  H.truthy(Mock.lvglShows("47.3 V"), "voltage on its own to begin with")

  Mock.addSensor("Cel#", nil, 12)     -- the name the role binds, not "Cels"
  Mock.advanceSeconds(5)
  settle(def, widget)
  H.truthy(Mock.lvglShows("12S 47.3 V"), "and qualified once the cell count lands")
end)

H.test("the footnotes still follow the session extremes", function()
  -- The three battery footnotes and the three headspeed ones stopped being
  -- built through a table of strings. Each is memoised on its own reading now,
  -- so each has to still move on its own.
  local def, widget = boot(800, 480, { SensorMap = 0 }, flying)
  def.refresh(widget, 0, nil)
  Mock.advanceSeconds(5)              -- an extreme needs a second sample
  settle(def, widget)
  H.truthy(Mock.lvglShows("MAX 1850"), "headspeed max is recorded")

  Mock.setSensor("Hspd", 2100)
  Mock.advanceSeconds(5)
  settle(def, widget)
  H.truthy(Mock.lvglShows("MAX 2100"), "and rises with the session")
end)

H.test("a degraded screen says so, and says why, on the sensor map", function()
  -- Three rounds of diagnosis went into a radio showing the wordmark instead of
  -- the logo, because the ladder that keeps a raise from faulting the
  -- transmitter also swallowed the message that named the fault. The screen
  -- came back one rung down and looked healthy. Now it says which rung, and
  -- what the first attempt raised.
  local def, widget = boot(800, 480, { SensorMap = 0 }, function()
    flying()
  end)
  -- Break the draw the way a PNG the image decoder will not take breaks it:
  -- the probe is happy, the draw raises.
  local realImage = lvgl.image
  lvgl.image = function() error("cannot open logo_panel.png", 0) end
  def.update(widget, { SensorMap = 0 })
  def.refresh(widget, 0, nil)
  lvgl.image = realImage

  -- The pilot now goes looking on the sensor map, which is an option change.
  -- The first frame builds that screen and the second fills its rows.
  def.update(widget, { SensorMap = 1 })
  def.refresh(widget, 0, nil)
  def.refresh(widget, 0, nil)
  local t = Mock.lvglText()
  H.truthy(string.find(t, "-- SCREEN --", 1, true), "the fault is reported")
  H.truthy(string.find(t, "no-logo", 1, true), "naming the rung it settled on")
  H.truthy(string.find(t, "cannot open logo_panel.png", 1, true),
           "and so is the reason the build gave")
end)

H.test("holding the sensor map open does not rebuild its rows every frame", function()
  -- The artwork probe was one half of what that screen cost; rebuilding the
  -- whole list was the other. Every refresh re-read every role, re-formatted
  -- every reading and re-measured the folded names against the column - five
  -- times the text measurement the dashboard does, for a screen nobody flies
  -- on. Counting lcd.sizeText is how the difference was found, so it is what
  -- this asserts: the list is rebuilt on a clock now, not on a frame.
  local def, widget = boot(800, 480, { SensorMap = 1 }, flying)
  def.refresh(widget, 0, nil)

  local measured = 0
  local realSizeText = lcd.sizeText
  lcd.sizeText = function(...) measured = measured + 1; return realSizeText(...) end
  for _ = 1, 30 do def.refresh(widget, 0, nil) end
  lcd.sizeText = realSizeText

  H.eq(measured, 0, "thirty refreshes inside one interval must rebuild nothing")
end)

H.test("the sensor map still follows the telemetry", function()
  -- The cache must expire, or the screen freezes on whatever it read first -
  -- which would be a worse bug than the one it fixes.
  local def, widget = boot(800, 480, { SensorMap = 1 }, flying)
  def.refresh(widget, 0, nil)
  H.truthy(string.find(Mock.lvglText(), "1850 rpm", 1, true), "reads the headspeed")

  Mock.setSensor("Hspd", 1420)
  def.refresh(widget, 0, nil)
  H.truthy(string.find(Mock.lvglText(), "1850 rpm", 1, true),
           "and does not chase it inside the interval")

  Mock.advanceSeconds(1)
  settle(def, widget)
  H.truthy(string.find(Mock.lvglText(), "1420 rpm", 1, true),
           "but catches up once the interval is past")
end)

H.test("the artwork detail is still reachable, at the bottom", function()
  local def, widget = boot(800, 480, { SensorMap = 1 }, flying)
  def.refresh(widget, 0, nil)
  H.falsy(string.find(Mock.lvglText(), "FIB", 1, true), "not on the first page")
  -- "the PNGs are in the folder" and "the widget cannot load them" were
  -- indistinguishable for three rounds. The radio can still say which.
  for _ = 1, 30 do def.refresh(widget, 100, nil) end
  local t = Mock.lvglText()
  H.truthy(string.find(t, "logo_panel.png", 1, true), "each expected file probed")
  H.truthy(string.find(t, "FIB", 1, true), "per-probe result shown")
end)

H.test("a missing PNG is called out on the summary line", function()
  Mock.reset(); Mock.removeRf2()
  Mock.state.lcdW, Mock.state.lcdH = 800, 480
  flying()
  Mock.noDefaultLogos = true
  Mock.install(); Mock.installLvgl()
  local def = loadDist()
  local opts = { SensorMap = 1 }
  local widget = def.create({ x=0, y=0, w=800, h=480 }, opts)
  def.update(widget, opts)
  -- Build, then fill. The logos stay absent across both, or the probe the
  -- second frame runs would find the files this test is hiding.
  def.refresh(widget, 0, nil)
  def.refresh(widget, 0, nil)
  Mock.noDefaultLogos = nil
  H.truthy(string.find(Mock.lvglText(), "MISSING", 1, true),
           "without having to scroll for it")
end)

H.test("no single callback spends more than EdgeTX will give it", function()
  -- The bug this exists to stop: EdgeTX hook-counts every widget callback and
  -- kills it at 20,000 Lua VM instructions with the error "CPU limit"
  -- (radio/src/lua/lua_widget.cpp, MAX_INSTRUCTIONS; figure and mechanism from
  -- an EdgeTX developer in issue #42). A killed build is not a crash the pilot
  -- sees - the ladder in ensureScreen catches it and comes back one rung down,
  -- so the screen looks healthy apart from a missing logo. 1.11.4 pushed the
  -- rebuild after an option change from 19,923 to 20,369 on a 46-sensor radio
  -- and that is exactly what happened, on an aircraft in the field.
  --
  -- These counts come from desktop Lua against the mock, so they are a proxy
  -- for the radio's, not a copy of them, which is why this asserts a margin
  -- rather than the limit itself.
  --
  -- The margin was 18,000 while the first serviced frame after a build sat at
  -- about 17.8k, the 17.9k an EdgeTX developer measured against 1.11.3. In
  -- 1.14.1 that frame lost its second full sensor probe (Sensors.reload no
  -- longer resets the probe clock after the probe it has just done) and the
  -- worst callback here came down to about 12,600, so the line moves down
  -- with it: any creep back towards the ceiling fails here, not on a radio.
  local LIMIT, MARGIN = 20000, 15000

  local function count(fn)
    local n = 0
    debug.sethook(function() n = n + 1 end, "", 1)
    fn()
    debug.sethook()
    return n
  end

  Mock.reset(); Mock.removeRf2()
  Mock.state.lcdW, Mock.state.lcdH = 800, 480
  flying()
  -- A real radio carries far more than the roles this widget binds. The extra
  -- ones are not free: every unbound role walks its candidate names against
  -- the whole sensor list, so a busy model is the worst case, not a quiet one.
  for _, n in ipairs({"1RSS","2RSS","RSNR","ANT","RFMD","TPWR","TRSS","TQly","TSNR",
    "Ptch","Roll","Yaw","GPS","GSpd","Hdg","Alt","Sats","FM","ARM","Vcc","Thr","PID",
    "RTE","Accx","Accy","Accz","Bec%","EscV","EscI","Erpm","Tmcu","Tair","Hea","Vel"}) do
    Mock.addSensor(n, 0, 1)
  end
  Mock.install(); Mock.installLvgl(); Mock.installLogos()

  local def = loadDist()
  local widget = def.create({ x=0, y=0, w=800, h=480 }, {})
  local worst, where = 0, "nothing ran"
  local function watch(name, fn)
    local n = count(fn)
    if n > worst then worst, where = n, name end
  end

  watch("update on a fresh install", function() def.update(widget, {}) end)
  watch("the build frame", function() def.refresh(widget, 0, nil) end)
  for i = 1, 40 do
    Mock.advanceSeconds(0.1)
    watch("a flying frame", function() def.refresh(widget, 0, nil) end)
  end
  -- An option change is the expensive moment: it reloads the config, re-resolves
  -- every role and throws the screen away, and then something has to rebuild it.
  watch("update into the sensor map", function() def.update(widget, { SensorMap = 1 }) end)
  watch("building the sensor map", function() def.refresh(widget, 0, nil) end)
  watch("a sensor map frame", function() def.refresh(widget, 0, nil) end)
  watch("update back to the dashboard", function() def.update(widget, {}) end)
  watch("rebuilding the dashboard", function() def.refresh(widget, 0, nil) end)
  for i = 1, 10 do
    Mock.advanceSeconds(0.1)
    watch("a flying frame after the rebuild", function() def.refresh(widget, 0, nil) end)
  end

  H.truthy(worst < MARGIN, string.format(
    "worst callback was %d instructions (%d%% of EdgeTX's %d) at: %s",
    worst, math.floor(100 * worst / LIMIT), LIMIT, where))
end)

H.test("a real pilot's setup stays well inside the budget too", function()
  -- The test above runs with no sensors.cfg, no flight log and whole-number
  -- sensors, and three ways past the budget hid behind that: parsing a real
  -- config on every option change, reading a full log on the first
  -- sensor-map frame, and a decimal session peak failing a rebuild into safe
  -- mode three times over. This one has all three - the maintainer's own
  -- config from docs/, a full log, and readings with decimals.
  --
  -- It counts only the widget's own instructions. On the radio the LVGL calls
  -- are C and cost nothing against the budget; the mock's Lua versions of them
  -- are not the widget's to spend.
  local LIMIT, MARGIN = 20000, 16000
  local SRC = "@" .. DIST
  local getinfo = debug.getinfo
  local function count(fn)
    local n = 0
    debug.sethook(function()
      local i = getinfo(2, "S")
      if i and i.source == SRC then n = n + 1 end
    end, "", 1)
    fn()
    debug.sethook()
    return n
  end

  local f = Mock.realIo.open("docs/GCsensor.cfg", "r")
  local cfg = f:read("a"); f:close()
  local rows = { "date,time,model,seconds,max_rpm,min_cell,min_pack,max_amps," ..
    "max_esc_c,used_mah,end_pct,start_pack,start_cell,avg_amps,min_lq,ir_mohm," ..
    "pack,end_pack,end_cell,craft,cells" }
  for k = 1, 200 do
    rows[#rows + 1] = string.format("2026-10-%02d,12:00:00,Test Heli,240,2100," ..
      "3.61,43.30,121.4,68,2400,22,50.40,4.20,58.2,98,1.%d,%d,47.10,3.92," ..
      "Omphobby M7R,12", 1 + k % 28, k % 9, 1 + k % 5)
  end

  Mock.reset(); Mock.removeRf2()
  Mock.state.lcdW, Mock.state.lcdH = 800, 480
  flying()
  Mock.addSensor("Vbec", 1, 8.1); Mock.addSensor("Capa", 14, 1240)
  Mock.addSensor("RQly", 12, 92); Mock.addSensor("TxBt", 1, 7.9)
  for _, n in ipairs({"1RSS","2RSS","RSNR","ANT","RFMD","TPWR","TRSS","TQly","TSNR",
    "Ptch","Roll","Yaw","GPS","GSpd","Hdg","Alt","Sats","FM","Vcc","Thr","PID",
    "RTE","Accx","Accy","Accz","Bec%","EscV","EscI","Erpm","Tmcu","Tair","Hea","Vel"}) do
    Mock.addSensor(n, 0, 1)
  end
  Mock.state.files["/WIDGETS/ZelionDash/sensors.cfg"] = cfg
  Mock.state.files["/LOGS/zeliondash.csv"] = table.concat(rows, "\n") .. "\n"
  Mock.install(); Mock.installLvgl(); Mock.installLogos()

  local def = loadDist()
  local worst, where = 0, "nothing ran"
  local flyingWorst = 0
  local function watch(name, fn)
    local n = count(fn)
    if n > worst then worst, where = n, name end
    if name == "a flying frame" and n > flyingWorst then flyingWorst = n end
  end
  local function wobble(k)
    Mock.setSensor("Curr", 40 + (k % 7) * 3.7)
    Mock.setSensor("Hspd", 1850 + (k % 5) * 1.3)
    Mock.setSensor("Tesc", 70 + (k % 3) * 0.4)
    Mock.setSensor("Vcel", 3.90 - (k % 4) * 0.013)
  end

  local opts = { Pack = 3 }
  local widget
  watch("create", function() widget = def.create({ x=0, y=0, w=800, h=480 }, opts) end)
  watch("update", function() def.update(widget, opts) end)
  watch("the build frame", function() def.refresh(widget, 0, nil) end)
  -- Long enough for the sensor probe to come round several times: a probe
  -- and a sampling pass in one callback was the heaviest frame of a flight.
  for k = 1, 200 do
    wobble(k); Mock.advanceSeconds(0.05)
    watch("a flying frame", function() def.refresh(widget, 0, nil) end)
  end
  local smap = { Pack = 3, SensorMap = 1 }
  watch("update into the sensor map", function() def.update(widget, smap) end)
  for k = 1, 12 do
    wobble(k); Mock.advanceSeconds(0.05)
    watch("a sensor map frame", function() def.refresh(widget, 0, nil) end)
  end
  local back = { Pack = 4 }
  watch("update back, new pack", function() def.update(widget, back) end)
  watch("the rebuild", function() def.refresh(widget, 0, nil) end)
  for k = 1, 12 do
    wobble(k); Mock.advanceSeconds(0.05)
    watch("a frame after the rebuild", function() def.refresh(widget, 0, nil) end)
  end

  H.falsy(string.find(Mock.lvglText(), "SAFE MODE", 1, true), "the rebuild degraded")
  -- In flight the probe and the sampling pass take separate callbacks
  -- (State.service, splitProbe), which held the worst flying frame here to
  -- about 6,100 where it had been 9,900. Back over 8,000 means they have
  -- been put together again.
  H.truthy(flyingWorst < 8000, string.format(
    "worst flying frame was %d widget instructions; the probe and the " ..
    "sampling pass belong in separate callbacks", flyingWorst))
  H.truthy(worst < MARGIN, string.format(
    "worst callback was %d widget instructions (%d%% of EdgeTX's %d) at: %s",
    worst, math.floor(100 * worst / LIMIT), LIMIT, where))
end)

-- Flies one flight with Pack 4 against a log holding `rows`, and returns the
-- most instructions any callback after the landing took. `rested` sits the
-- pack on the ground first, so the row records the resting voltages its cell
-- count is worked out from - without them a craft-less row matches nothing.
H.group("build: the KSE-inspired additions")

local function has(text) return string.find(Mock.lvglText(), text, 1, true) end

H.test("the header names the PID and rate banks the FC is flying", function()
  local def, widget = boot(800, 480, {}, function()
    flying(); Mock.addSensor("PID#", nil, 2); Mock.addSensor("RTE#", nil, 1)
  end)
  settle(def, widget)
  H.truthy(has("PID 2 / RTE 1"), "roomy header spells it out")

  def, widget = boot(480, 320, {}, function()
    flying(); Mock.addSensor("PID#", nil, 3); Mock.addSensor("RTE#", nil, 2)
  end)
  settle(def, widget)
  H.truthy(has("P3 / R2"), "tight header abbreviates")

  def, widget = boot(800, 480, {}, function()
    flying(); Mock.addSensor("PID#", nil, 2)
  end)
  settle(def, widget)
  H.falsy(has("PID 2"), "half a pair is not shown")
end)

H.test("the header still fits with the banks on it", function()
  for _, size in ipairs({ {800, 480}, {480, 320} }) do
    local def, widget = boot(size[1], size[2], { TimeTimer = 3 }, function()
      flying(); Mock.addSensor("PID#", nil, 6); Mock.addSensor("RTE#", nil, 6)
    end)
    settle(def, widget)
    assertSensorMapFits(size[1] .. "x" .. size[2] .. " header")
  end
end)

H.test("Profile is a named drop-down, Auto first", function()
  local def = loadDist()
  local found
  for _, o in ipairs(def.options) do if o[1] == "Profile" then found = o end end
  H.truthy(found, "the option exists")
  H.eq(found[2], 10, "CHOICE, not a number box")
  H.eq(found[3], 1, "defaults to the first entry")
  H.eq(found[4][1], "Auto"); H.eq(found[4][2], "Rotorflight")
  H.eq(found[4][3], "OMPHOBBY OSF03")
end)

H.test("the drop-down's 1-based value picks the right profile", function()
  local cases = { [1] = "auto", [2] = "Rotorflight", [3] = "OMPHOBBY OSF03" }
  for value, want in pairs(cases) do
    local def, widget = boot(800, 480, { SensorMap = 1, Profile = value }, flying)
    settle(def, widget)
    H.truthy(has(want), "Profile " .. value .. " should read " .. want)
  end
  -- A 0 left over from the old number box is not a profile: it is Auto.
  local def, widget = boot(800, 480, { SensorMap = 1, Profile = 0 }, flying)
  settle(def, widget)
  H.truthy(has("auto"), "an old 0 falls back to Auto")
end)

H.test("a hold refused mid-air says so on the strip", function()
  local def, widget = boot(800, 480, { HoldSwitch = "SH" }, function()
    flying(); Mock.addSensor("SH", nil, 1024)
  end)
  settle(def, widget)
  H.truthy(has("HOLD IGNORED: ROTOR TURNING"), "the refusal is visible")
  Mock.setSensor("Hspd", 0)
  Mock.advanceSeconds(0.5)
  settle(def, widget)
  H.falsy(has("HOLD IGNORED"), "and goes once the head has stopped")
end)

H.test("an arming refusal from the FC is named on the strip", function()
  local SWITCH, THROTTLE = 2 ^ 26, 2 ^ 7
  local def, widget = boot(800, 480, {}, function()
    flying(); Mock.addSensor("ARMD", nil, SWITCH + THROTTLE)
  end)
  Mock.setSensor("Hspd", 0); Mock.setSensor("Gov", 0)
  Mock.advanceSeconds(1)
  settle(def, widget)
  H.truthy(has("NO ARM: THROTTLE"), "the reason is on the strip")
  Mock.setSensor("ARMD", THROTTLE)        -- switch back off: no attempt now
  Mock.advanceSeconds(1)
  settle(def, widget)
  H.falsy(has("NO ARM"), "only while the pilot is trying to arm")
end)

H.test("the sensor map recaps the last flight after landing", function()
  local def, widget = boot(800, 480, { SensorMap = 1 }, function()
    flying(); Mock.addSensor("Watt", nil, 3800); Mock.addSensor("Vbec", nil, 7.8)
  end)
  H.falsy(has("-- LAST FLIGHT --"), "nothing before a flight")
  for _ = 1, 400 do Mock.advanceSeconds(0.1); def.refresh(widget, 0, nil) end
  Mock.setSensor("Hspd", 0); Mock.setSensor("Curr", 0); Mock.setSensor("Gov", 0)
  for _ = 1, 100 do Mock.advanceSeconds(0.1); def.refresh(widget, 0, nil) end
  H.truthy(has("-- LAST FLIGHT --"), "the recap appears at the landing")
  H.truthy(has("1850 rpm"), "headspeed max")
  H.truthy(has("3.8 kW"), "peak power")
  H.truthy(has("7.80 V"), "lowest BEC")
  assertSensorMapFits("recap")
end)

local function landingCost(rowFor, rested)
  Mock.reset(); Mock.removeRf2()
  Mock.state.lcdW, Mock.state.lcdH = 800, 480
  flying()
  Mock.install(); Mock.installLvgl(); Mock.installLogos()
  local header = "date,time,model,seconds,max_rpm,min_cell,min_pack,max_amps," ..
    "max_esc_c,used_mah,end_pct,start_pack,start_cell,avg_amps,min_lq,ir_mohm," ..
    "pack,end_pack,end_cell,craft,cells"
  local rows = { header }
  for k = 1, 199 do rows[#rows + 1] = rowFor(k) end
  Mock.state.files["/LOGS/zeliondash.csv"] = table.concat(rows, "\n") .. "\n"

  local opts = { Pack = 4 }
  local def = loadDist()
  local widget = def.create({ x=0, y=0, w=800, h=480 }, opts)
  def.update(widget, opts)
  def.refresh(widget, 0, nil)
  if rested then
    Mock.setSensor("Hspd", 0)
    Mock.setSensor("Curr", 0)
    for _ = 1, 30 do
      Mock.advanceSeconds(0.1)
      def.refresh(widget, 0, nil)
    end
    Mock.setSensor("Hspd", 1850)
  end

  -- Fly long enough to measure, with the current swinging.
  for k = 1, 400 do
    local amps = 60 + 45 * ((k % 20) / 20)
    Mock.setSensor("Curr", amps)
    Mock.setSensor("Vcel", math.floor((3.95 - amps * 0.003) * 100 + 0.5) / 100)
    Mock.advanceSeconds(0.1)
    def.refresh(widget, 0, nil)
  end
  Mock.setSensor("Hspd", 0)
  Mock.setSensor("Curr", 0)

  local worst, written = 0, false
  for _ = 1, 600 do
    Mock.advanceSeconds(0.1)
    local before = Mock.state.files["/LOGS/zeliondash.csv"]
    local n = 0
    debug.sethook(function() n = n + 1 end, "", 1)
    def.refresh(widget, 0, nil)
    debug.sethook()
    if n > worst then worst = n end
    if Mock.state.files["/LOGS/zeliondash.csv"] ~= before then written = true end
  end
  H.truthy(written, "the flight was never written")
  H.truthy(string.find(Mock.lvglText(), "PACK 4  IR", 1, true),
           "the landed reading was not on screen")
  return worst
end

local LIMIT, MARGIN = 20000, 18000

local function withinBudget(worst)
  H.truthy(worst < MARGIN, string.format(
    "the worst landed frame was %d instructions (%d%% of EdgeTX's %d)",
    worst, math.floor(100 * worst / LIMIT), LIMIT))
end

H.test("the landing write, comparison and all, stays inside the budget", function()
  -- The write is the one callback that reads the whole log, and since the
  -- same pack's last IR reading is looked up in it, the frame after walks
  -- it. A full log of rows from the same model slot that never match is the
  -- worst case: every row passes the cheap filter, is parsed, and none ends
  -- the search early.
  withinBudget(landingCost(function(k)
    return string.format("2026-10-%02d,12:00:00,Test Heli,240,2100," ..
      "3.61,43.30,121.4,68,2400,22,50.40,4.20,58.2,98,%.1f,%d,47.10,3.92," ..
      "Some Heli,12", 1 + k % 28, 1 + k % 3 / 10, 1 + k % 9)
  end))
end)

H.test("a whole log flown today stays inside the budget too", function()
  -- The place among today's reads every row with today's date before the
  -- last reading is looked for. A full log of one day on the same aircraft is
  -- the most that can be: every row is today's and every row is parsed.
  local worst = landingCost(function(k)
    return string.format("2026-01-01,12:00:00,Test Heli,240,2100," ..
      "3.61,43.30,121.4,68,2400,22,50.40,4.20,58.2,98,%.1f,%d,47.10,3.92,,12",
      1 + k % 3 / 10, 10 + k)
  end, true)
  withinBudget(worst)
  H.truthy(string.find(Mock.lvglText(), " OF 200", 1, true),
           "the pack was not placed among today's: " .. Mock.lvglText())
end)

H.test("survives a model with no telemetry at all", function()
  local def, widget = boot(800, 480, { SensorMap = 1 })
  def.refresh(widget, 0, nil)
  H.truthy(string.find(Mock.lvglText(), "0 bound", 1, true),
           "reports nothing bound rather than erroring")
end)

end
