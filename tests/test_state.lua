-- State model: arm detection, session extremes, hold-freeze, flight timing,
-- derived power, and model switching.

return function(H, Mock, Loader)

local function fresh(setup)
  Mock.reset()
  if setup then setup() end
  Mock.install()
  local ZD = Loader.load()
  ZD.State.reloadModel()
  return ZD
end

-- Service repeatedly with time advancing, so multi-second behaviour can be
-- driven without hand-rolling the tick loop in every test.
local function run(ZD, seconds, opts)
  local steps = math.floor(seconds * 10)
  for _ = 1, steps do
    Mock.advanceSeconds(0.1)
    ZD.State.service(Mock.state.time, opts)
  end
end

H.group("state: slow roles")

H.test("a slow role is read every half second, a fast one every pass", function()
  -- Temperatures and the like are read on every fifth pass (Roles.defs, slow)
  -- to save a sixth of every sampling pass. Current is not, and must never
  -- lag; the temperature may, but only by half a second.
  local ZD = fresh(function()
    Mock.addSensor("Curr", 2, 40)
    Mock.addSensor("Tesc", 11, 60)
  end)
  run(ZD, 0.3)
  H.eq(ZD.State.num("escTemperature"), 60, "read on the first pass")
  Mock.setSensor("Curr", 55)
  Mock.setSensor("Tesc", 90)
  run(ZD, 0.1)
  H.eq(ZD.State.num("current"), 55, "current on the very next pass")
  run(ZD, 0.5)
  H.eq(ZD.State.num("escTemperature"), 90, "the temperature within half a second")
end)

H.test("every role a pilot needs without delay stays fast", function()
  local ZD = fresh()
  for _, role in ipairs({ "headspeed", "packVoltage", "cellVoltage", "current",
                          "becVoltage", "armFlags", "escStatus", "linkQuality",
                          "rssi1", "rssi2", "governor", "throttle" }) do
    H.falsy(ZD.Roles.defs[role].slow, role .. " must be read every pass")
  end
end)

H.group("state: arming")

H.test("ARM bit 0 set means armed", function()
  local ZD = fresh(function() Mock.addSensor("ARM", nil, 1) end)
  run(ZD, 0.3)
  H.truthy(ZD.State.armed)
  H.eq(ZD.State.armSource, "telemetry")
end)

H.test("odd ARM values are armed, even are not", function()
  local ZD = fresh(function() Mock.addSensor("ARM", nil, 3) end)
  run(ZD, 0.3)
  H.truthy(ZD.State.armed, "3 has bit 0 set")

  Mock.setSensor("ARM", 4)
  run(ZD, 0.3)
  H.falsy(ZD.State.armed, "4 does not have bit 0 set")
end)

H.test("nothing at all leaves the widget disarmed", function()
  local ZD = fresh()
  run(ZD, 0.3)
  H.falsy(ZD.State.armed)
  H.eq(ZD.State.armSource, "none")
end)

H.group("state: arming from the rotor")

-- Without this, a flight controller that publishes no ARM flags never records
-- a flight, never resets its peaks and never runs the flight timer - which is
-- every non-Rotorflight stack tried so far.

H.test("a turning head counts as a flight when nothing better exists", function()
  local ZD = fresh(function() Mock.addSensor("Hspd", 18, 1800) end)
  run(ZD, 0.3)
  H.truthy(ZD.State.armed)
  H.eq(ZD.State.armSource, "rotor")
end)

H.test("a stationary rotor does not", function()
  local ZD = fresh(function() Mock.addSensor("Hspd", 18, 0) end)
  run(ZD, 2)
  H.falsy(ZD.State.armed, "a powered heli on the bench is not flying")
end)

H.test("ARM telemetry always wins over the rotor", function()
  local ZD = fresh(function()
    Mock.addSensor("Hspd", 18, 1800)
    Mock.addSensor("ARM", nil, 0)
  end)
  run(ZD, 0.3)
  H.falsy(ZD.State.armed, "the flight controller said no")
  H.eq(ZD.State.armSource, "telemetry")
end)

H.test("spooling down does not end the flight until it stays down", function()
  local ZD = fresh(function() Mock.addSensor("Hspd", 18, 1800) end)
  run(ZD, 1)
  H.truthy(ZD.State.armed)
  Mock.setSensor("Hspd", 60)          -- autorotation, or a bounced landing
  run(ZD, 3)
  H.truthy(ZD.State.armed, "still counting")
  run(ZD, 4)
  H.falsy(ZD.State.armed, "and then it is over")
end)

H.test("a telemetry dropout is not a landing", function()
  local ZD = fresh(function() Mock.addSensor("Hspd", 18, 1800) end)
  run(ZD, 1)
  Mock.removeSensor("Hspd")
  run(ZD, 20)
  H.truthy(ZD.State.armed, "losing the sensor says nothing about the rotor")
end)

H.test("the rotor latch does not follow you to the next model", function()
  -- resetSession clears it, but the `local` it was clearing was declared
  -- further down the file and so was not in scope: the assignment made a
  -- global and the latch survived. A model selected while the previous one was
  -- spinning then started out flying.
  local ZD = fresh(function() Mock.addSensor("Hspd", 18, 1800) end)
  run(ZD, 1)
  H.truthy(ZD.State.armed)

  Mock.state.modelName = "A DIFFERENT HELI"
  Mock.removeSensor("Hspd")           -- the new model has no headspeed at all
  run(ZD, 0.3)
  H.falsy(ZD.State.armed, "a freshly selected model is not in the air")
  H.eq(ZD.State.armSource, "none")
end)

H.group("state: a switch that is round the wrong way")

-- EdgeTX reports a two-position switch as -1024 and +1024. Nothing in the
-- value says which end the pilot calls "armed" - that is how the switch is
-- mounted - so getting it backwards is silent, and the widget cannot tell.

H.test("a switch at +1024 arms, as before", function()
  local ZD = fresh(function() Mock.addSensor("SA", nil, 1024) end)
  ZD.State.armSwitch = "SA"
  run(ZD, 0.3)
  H.truthy(ZD.State.armed)
  H.eq(ZD.State.armSource, "switch")
end)

H.test("a reversed switch reads as permanently armed without the option", function()
  -- Pins the bug the option exists for: on the bench this runs the flight
  -- timer, and switching off at the end logs a flight that never happened.
  local ZD = fresh(function() Mock.addSensor("SA", nil, -1024) end)
  ZD.State.armSwitch = "SA"
  run(ZD, 0.3)
  H.falsy(ZD.State.armed, "reads disarmed while the pilot has it armed")
end)

H.test("inverting it puts the flight the right way round", function()
  local ZD = fresh(function() Mock.addSensor("SA", nil, -1024) end)
  ZD.State.armSwitch = "SA"
  ZD.State.armInvert = true
  run(ZD, 0.3)
  H.truthy(ZD.State.armed)
  Mock.setSensor("SA", 1024)
  run(ZD, 0.3)
  H.falsy(ZD.State.armed, "and disarms at the other end")
end)

H.test("the sensor map says the switch is inverted", function()
  -- Otherwise "arm source switch" looks identical whichever way round it is,
  -- and a pilot chasing a wrong flight time has nothing to go on.
  local ZD = fresh(function() Mock.addSensor("SA", nil, -1024) end)
  ZD.State.armSwitch = "SA"
  ZD.State.armInvert = true
  run(ZD, 0.3)
  H.eq(ZD.State.armSource, "switch (inv)")
end)

H.test("inverting does not touch telemetry or the rotor", function()
  local ZD = fresh(function()
    Mock.addSensor("SA", nil, -1024)
    Mock.addSensor("ARM", nil, 0)
  end)
  ZD.State.armSwitch = "SA"
  ZD.State.armInvert = true
  run(ZD, 0.3)
  H.falsy(ZD.State.armed, "the flight controller still wins, and said no")
  H.eq(ZD.State.armSource, "telemetry")
end)

H.group("state: session extremes")

H.test("tracks a maximum across the session", function()
  local ZD = fresh(function() Mock.addSensor("Hspd", 18, 1000) end)
  run(ZD, 0.3)
  Mock.setSensor("Hspd", 2100)
  run(ZD, 0.3)
  Mock.setSensor("Hspd", 1500)
  run(ZD, 0.3)
  H.eq(ZD.State.num("headspeed"), 1500)
  H.eq(ZD.State.max("headspeed"), 2100)
end)

H.test("arming clears the previous flight's extremes", function()
  local ZD = fresh(function()
    Mock.addSensor("Hspd", 18, 2100)
    Mock.addSensor("ARM", nil, 0)
  end)
  run(ZD, 0.3)
  H.eq(ZD.State.max("headspeed"), 2100, "peak from pre-arm bench running")

  Mock.setSensor("Hspd", 1200)
  Mock.setSensor("ARM", 1)
  run(ZD, 0.3)
  H.eq(ZD.State.max("headspeed"), 1200, "new flight starts a new peak")
end)

H.test("a telemetry dropout does not erase the recorded peak", function()
  local ZD = fresh(function() Mock.addSensor("Hspd", 18, 2100) end)
  run(ZD, 0.3)
  H.eq(ZD.State.max("headspeed"), 2100)

  Mock.setSensor("Hspd", 2100, false) -- link lost
  run(ZD, 0.5)
  H.falsy(ZD.State.valid("headspeed"), "current value is untrustworthy")
  H.eq(ZD.State.max("headspeed"), 2100, "but the peak still stands")
end)

H.group("state: hold")

H.test("hold freezes extremes but not the live value", function()
  -- Parked: the head reads zero, which is what lets the switch take effect.
  local ZD = fresh(function()
    Mock.addSensor("Curr", 2, 40)
    Mock.addSensor("Hspd", 18, 0)
  end)
  run(ZD, 0.3)
  H.eq(ZD.State.max("current"), 40)

  Mock.setSensor("Curr", 120)
  run(ZD, 0.5, { hold = true })
  H.eq(ZD.State.num("current"), 120, "live value keeps updating")
  H.eq(ZD.State.max("current"), 40, "peak is frozen while held")

  run(ZD, 0.3)
  H.eq(ZD.State.max("current"), 120, "and resumes when released")
end)

H.group("state: hold needs the rotor stopped")

-- The switch is a request. In the air - a switch knocked on the way past, or
-- one mapped round the wrong way - it used to freeze the record and silence
-- every alarm, looking exactly like a working one.

local function heldWith(setup, seconds)
  local ZD = fresh(setup)
  run(ZD, 0.3)
  run(ZD, seconds or 0.5, { hold = true })
  return ZD
end

H.test("a turning head refuses it", function()
  local ZD = heldWith(function()
    Mock.addSensor("Hspd", 18, 1850)
    Mock.addSensor("Curr", 2, 40)
  end)
  H.falsy(ZD.State.holdActive)
  H.truthy(ZD.State.holdSwitch, "the switch itself is still seen")
  H.eq(ZD.State.holdRefused, "rotor turning")
end)

H.test("a turning head keeps the peaks moving", function()
  local ZD = fresh(function()
    Mock.addSensor("Hspd", 18, 1850)
    Mock.addSensor("Curr", 2, 40)
  end)
  run(ZD, 0.3)
  Mock.setSensor("Curr", 120)
  run(ZD, 0.5, { hold = true })
  H.eq(ZD.State.max("current"), 120, "the flight is still being recorded")
end)

H.test("a head below spin-down grants it", function()
  local ZD = heldWith(function()
    Mock.addSensor("Hspd", 18, 40)
    Mock.addSensor("Curr", 2, 2)
  end)
  H.truthy(ZD.State.holdActive)
  H.nilv(ZD.State.holdRefused)
end)

H.test("a coasting head outranks a governor that says OFF", function()
  local ZD = heldWith(function()
    Mock.addSensor("Hspd", 18, 900)
    Mock.addSensor("Gov", nil, 0)
    Mock.addSensor("Curr", 2, 2)
  end)
  H.falsy(ZD.State.holdActive, "the head is still turning")
end)

H.test("with no headspeed, a parked governor grants it", function()
  local ZD = heldWith(function()
    Mock.addSensor("Gov", nil, 1)          -- IDLE
    Mock.addSensor("Curr", 2, 1)
  end)
  H.truthy(ZD.State.holdActive)
end)

H.test("with no headspeed, a throttle cut is not parked", function()
  -- THR-OFF is an autorotation as easily as a landing.
  local ZD = heldWith(function()
    Mock.addSensor("Gov", nil, 5)          -- THR-OFF
    Mock.addSensor("Curr", 2, 1)
  end)
  H.falsy(ZD.State.holdActive)
  H.eq(ZD.State.holdRefused, "rotor turning")
end)

H.test("with neither, a disarmed flight controller grants it", function()
  local ZD = heldWith(function()
    Mock.addSensor("ARM", nil, 0)
    Mock.addSensor("Curr", 2, 1)
  end)
  H.truthy(ZD.State.holdActive)
end)

H.test("with neither, an armed flight controller refuses it", function()
  local ZD = heldWith(function()
    Mock.addSensor("ARM", nil, 1)
    Mock.addSensor("Curr", 2, 30)
  end)
  H.falsy(ZD.State.holdActive)
end)

H.test("no rotor evidence at all refuses it, and says why", function()
  local ZD = heldWith(function() Mock.addSensor("Curr", 2, 30) end)
  H.falsy(ZD.State.holdActive)
  H.eq(ZD.State.holdRefused, "no rotor data")
end)

H.test("no telemetry at all is nothing to refuse", function()
  local ZD = heldWith(nil)
  H.truthy(ZD.State.holdActive)
  H.nilv(ZD.State.holdRefused, "no message about an aircraft that is not there")
end)

H.test("switch off clears everything", function()
  local ZD = heldWith(function() Mock.addSensor("Hspd", 18, 1850) end)
  run(ZD, 0.3)
  H.falsy(ZD.State.holdSwitch)
  H.nilv(ZD.State.holdRefused)
end)

H.group("state: flight timer")

H.test("counts only while armed", function()
  local ZD = fresh(function() Mock.addSensor("ARM", nil, 0) end)
  run(ZD, 3)
  H.eq(ZD.State.flightSeconds, 0, "disarmed time is not flight time")

  Mock.setSensor("ARM", 1)
  run(ZD, 5)
  H.truthy(ZD.State.flightSeconds >= 4,
           "expected ~5s, got " .. tostring(ZD.State.flightSeconds))
end)

H.test("hold pauses the flight timer", function()
  local ZD = fresh(function()
    Mock.addSensor("ARM", nil, 1)
    Mock.addSensor("Hspd", 18, 0)
  end)
  run(ZD, 3)
  local before = ZD.State.flightSeconds
  run(ZD, 3, { hold = true })
  H.eq(ZD.State.flightSeconds, before, "held time does not accumulate")
end)

H.group("state: derived power")

H.test("derives watts from valid voltage and current", function()
  local ZD = fresh(function()
    Mock.addSensor("Vbat", 1, 50)
    Mock.addSensor("Curr", 2, 30)
  end)
  run(ZD, 0.3)
  H.eq(ZD.State.num("power"), 1500)
  H.eq(ZD.State.status("power"), "derived")
end)

H.test("does not invent power when a term is missing", function()
  local ZD = fresh(function() Mock.addSensor("Vbat", 1, 50) end)
  run(ZD, 0.3)
  H.falsy(ZD.State.valid("power"), "no current means no power reading")
end)

H.test("a published power sensor is preferred over derivation", function()
  local ZD = fresh(function()
    Mock.addSensor("Vbat", 1, 50)
    Mock.addSensor("Curr", 2, 30)
    Mock.addSensor("Pwr", nil, 1490)
  end)
  run(ZD, 0.3)
  H.eq(ZD.State.num("power"), 1490)
  H.eq(ZD.State.status("power"), "ok")
end)

H.group("state: model switching")

H.test("changing model rebinds sensors and clears the session", function()
  local ZD = fresh(function()
    Mock.addSensor("Hspd", 18, 2100)
    Mock.writeFile("/WIDGETS/ZelionDash/sensors.cfg",
      "[Other Heli]\nheadspeed = Alt\n")
    Mock.addSensor("Alt", 18, 900)
  end)
  run(ZD, 0.3)
  H.eq(ZD.Sensors.boundTo("headspeed"), "Hspd")
  H.eq(ZD.State.max("headspeed"), 2100)

  Mock.state.modelName = "Other Heli"
  run(ZD, 0.3)
  H.eq(ZD.Sensors.boundTo("headspeed"), "Alt", "override for the new model")
  H.eq(ZD.State.max("headspeed"), 900, "extremes do not carry across models")
end)

H.group("state: disarm latch")

H.test("disarm is latched once and consumed once", function()
  local ZD = fresh(function() Mock.addSensor("ARM", nil, 1) end)
  run(ZD, 0.3)
  H.falsy(ZD.State.disarmPending)

  Mock.setSensor("ARM", 0)
  run(ZD, 0.3)
  H.truthy(ZD.State.disarmPending)
  H.truthy(ZD.State.consumeDisarm(), "first consumer gets the flight")
  H.falsy(ZD.State.consumeDisarm(), "second consumer must not re-log it")
end)

--------------------------------------------------------------------------
-- Battery charge
--------------------------------------------------------------------------
--
-- Rotorflight computes this on the flight controller (Smart Fuel) and ships it
-- as the Bat% sensor, so on a Rotorflight heli none of this runs. The fallback
-- exists for a flight controller that is not Rotorflight, or one with Smart
-- Fuel switched off, and it reproduces Rotorflight's own VOLTAGE-mode curve so
-- the two setups do not disagree about the same pack.

H.group("state: battery charge from voltage")

H.test("matches Rotorflight's curve", function()
  local ZD = fresh()
  local f = ZD.State.chargeFromCellVoltage
  -- The sigmoid from src/main/sensors/smartfuel.c, evaluated at the stock
  -- 3.30/4.00 thresholds. EdgeTX Lua has no reliable math.exp, so this is an
  -- approximation - it has to stay within a percentage point of the real one.
  for _, c in ipairs({ {4.20,100.0}, {4.00,100.0}, {3.90,98.1}, {3.80,86.8},
                       {3.75,70.2},  {3.70,45.7},  {3.65,23.1}, {3.60,9.7},
                       {3.50,1.4},   {3.30,0.0},   {3.20,0.0} }) do
    local got = f(c[1], 3.30, 4.00)
    H.truthy(math.abs(got - c[2]) < 1.0,
             string.format("%.2fV/cell: got %.1f%%, Rotorflight says %.1f%%",
                           c[1], got, c[2]))
  end
end)

H.test("never leaves 0..100, and never goes backwards", function()
  local ZD = fresh()
  local f, last = ZD.State.chargeFromCellVoltage, -1
  for mv = 250, 450 do
    local pct = f(mv / 100, 3.30, 4.00)
    H.truthy(pct >= 0 and pct <= 100,
             string.format("%.2fV gave %.2f%%", mv / 100, pct))
    H.truthy(pct >= last, "charge must rise with voltage")
    last = pct
  end
end)

H.test("derives a percentage when the flight controller publishes none", function()
  local ZD = fresh(function() Mock.addSensor("Vcel", 1, 3.80) end)
  run(ZD, 0.3)
  H.truthy(ZD.State.valid("batteryPercent"), "cell voltage is enough on its own")
  H.eq(ZD.State.status("batteryPercent"), "derived")
  H.truthy(math.abs(ZD.State.num("batteryPercent") - 86.8) < 1.0)
end)

H.test("the flight controller's own reading always wins", function()
  -- Rotorflight knows the pack's history, models sag from stick deflection and
  -- can count coulombs. Overriding that with a bare voltage curve would be a
  -- downgrade, so a valid Bat% is never touched.
  local ZD = fresh(function()
    Mock.addSensor("Vcel", 1, 3.80)      -- the curve would say ~87%
    Mock.addSensor("Bat%", 13, 42)
  end)
  run(ZD, 0.3)
  H.eq(ZD.State.num("batteryPercent"), 42)
  H.eq(ZD.State.status("batteryPercent"), "ok")
end)

H.test("no cell voltage means no guess", function()
  local ZD = fresh(function() Mock.addSensor("Hspd", 18, 1850) end)
  run(ZD, 0.3)
  H.falsy(ZD.State.valid("batteryPercent"),
          "a fabricated percentage is worse than an honest --")
end)

H.group("state: whether the pack number has been looked at")

-- Nothing in telemetry knows which pack is fitted, so the number is the
-- pilot's to set, and the commonest way a log row goes wrong is that it was
-- not set: the last flight's number rides into the next row and every per-pack
-- comparison built on the log quietly averages two packs together.
--
-- State cannot fix that. What it can do is say when the number has not been
-- looked at since the last flight ended, which is what the dashboard's red
-- band is driven from.

local function packRun(ZD, seconds, pack)
  local steps = math.floor(seconds * 10)
  for _ = 1, steps do
    Mock.advanceSeconds(0.1)
    ZD.State.pack = pack
    ZD.State.service(Mock.state.time)
  end
end

H.test("stale at power-on, because the option came back from the model file", function()
  local ZD = fresh(function() Mock.addSensor("Hspd", 18, 0) end)
  H.truthy(ZD.State.packStale, "a number nobody has looked at this session")
  packRun(ZD, 0.5, 3)
  H.truthy(ZD.State.packStale,
           "the number being there is not the same as it having been read")
end)

H.test("moving the option is what clears it", function()
  local ZD = fresh(function() Mock.addSensor("Hspd", 18, 0) end)
  packRun(ZD, 0.5, 3)
  H.truthy(ZD.State.packStale)
  packRun(ZD, 0.5, 4)
  H.falsy(ZD.State.packStale, "the pilot set the number and it still nags")
end)

H.test("a landing makes it stale again", function()
  local ZD = fresh(function() Mock.addSensor("Hspd", 18, 0) end)
  packRun(ZD, 0.5, 3)
  packRun(ZD, 0.5, 4)
  H.falsy(ZD.State.packStale)

  Mock.setSensor("Hspd", 1850)
  packRun(ZD, 5, 4)
  H.truthy(ZD.State.armed, "never got into the air")
  H.falsy(ZD.State.packStale, "the number was set for THIS flight")

  Mock.setSensor("Hspd", 0)
  packRun(ZD, 8, 4)
  H.falsy(ZD.State.armed)
  H.truthy(ZD.State.packStale,
           "the pack just flown is finished with and the number says otherwise")
end)

H.test("and the landing wins the pass it happens on", function()
  -- The disarm edge and the option comparison are in the same service. If the
  -- comparison ran first, the landing would mark the number stale and the
  -- unchanged option would clear it again in the same breath, and the band
  -- would never once appear.
  local ZD = fresh(function() Mock.addSensor("Hspd", 18, 0) end)
  packRun(ZD, 0.5, 3)
  packRun(ZD, 0.5, 4)
  Mock.setSensor("Hspd", 1850)
  packRun(ZD, 5, 4)
  Mock.setSensor("Hspd", 0)
  -- One pass at a time, with the option never moving, so there is nowhere for
  -- a clear to come from except the bug.
  for _ = 1, 100 do
    Mock.advanceSeconds(0.1)
    ZD.State.pack = 4
    ZD.State.service(Mock.state.time)
    if not ZD.State.armed then break end
  end
  H.truthy(ZD.State.packStale, "cleared by the same pass that set it")
end)

H.test("a different model is a different pack series", function()
  local ZD = fresh(function() Mock.addSensor("Hspd", 18, 0) end)
  packRun(ZD, 0.5, 3)
  packRun(ZD, 0.5, 4)
  H.falsy(ZD.State.packStale)

  Mock.state.modelName = "OMP M4 MAX"
  ZD.State.reloadModel()
  H.truthy(ZD.State.packStale,
           "pack 4 on one helicopter is not pack 4 on another")
  -- And the option sitting at the same value does not clear it on the next
  -- pass either.
  packRun(ZD, 0.5, 4)
  H.truthy(ZD.State.packStale)
end)

H.test("a pilot who never sets a number is left alone", function()
  -- The flag is still true - nothing has been looked at - but there is no
  -- number to be wrong, and the dashboard is what decides not to nag. Here
  -- only that nil never reads as "the pilot just changed it".
  local ZD = fresh(function() Mock.addSensor("Hspd", 18, 0) end)
  packRun(ZD, 2, nil)
  H.truthy(ZD.State.packStale)
  H.eq(ZD.State.pack, nil)
end)

end
