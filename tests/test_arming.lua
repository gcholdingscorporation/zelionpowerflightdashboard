-- Why the flight controller will not arm: the decoding, and the two ways the
-- flags arrive (telemetry first, RF Tool's MSP_STATUS when telemetry has not
-- said).

return function(H, Mock, Loader)

local SWITCH   = 2 ^ 26     -- ARMSWITCH: the pilot has tried
local THROTTLE = 2 ^ 7
local ANGLE    = 2 ^ 8
local NOGYRO   = 1
local RXLOSS   = 2 ^ 2

local function fresh(setup)
  Mock.reset()
  Mock.removeRf2()
  if setup then setup() end
  Mock.install()
  local ZD = Loader.load()
  ZD.State.reloadModel()
  ZD.Arming.reset()
  return ZD
end

local function run(ZD, seconds)
  for _ = 1, math.floor(seconds * 10) do
    Mock.advanceSeconds(0.1)
    ZD.State.service(Mock.state.time)
    ZD.RF2.service(Mock.state.time)
    ZD.Arming.service(Mock.state.time)
  end
end

H.group("arming: what the strip says")

H.test("nothing until the arm switch has been tried", function()
  -- THROTTLE is set whenever the stick is up, which on the bench is often.
  local ZD = fresh()
  H.nilv(ZD.Arming.describe(THROTTLE + ANGLE))
  H.nilv(ZD.Arming.describe(0))
  H.nilv(ZD.Arming.describe(nil))
end)

H.test("names the reasons once it has", function()
  local ZD = fresh()
  H.eq(ZD.Arming.describe(SWITCH + THROTTLE), "NO ARM: THROTTLE")
  H.eq(ZD.Arming.describe(SWITCH + THROTTLE + ANGLE), "NO ARM: THROTTLE, ANGLE")
end)

H.test("two names and a count, so it fits the strip", function()
  local ZD = fresh()
  H.eq(ZD.Arming.describe(SWITCH + NOGYRO + RXLOSS + THROTTLE + ANGLE),
       "NO ARM: NOGYRO, RXLOSS +2")
end)

H.test("the switch on its own means cycle it", function()
  -- Nothing else blocking: it was on when the flight controller came up.
  local ZD = fresh()
  H.eq(ZD.Arming.describe(SWITCH), "NO ARM: SWITCH ARM OFF AND ON")
end)

H.test("every bit below the switch has a name", function()
  local ZD = fresh()
  for i = 0, 25 do
    H.truthy(ZD.Arming.NAMES[i], "bit " .. i)
  end
end)

H.group("arming: from telemetry")

H.test("the ARMD sensor is read when the aircraft sends it", function()
  local ZD = fresh(function() Mock.addSensor("ARMD", nil, SWITCH + THROTTLE) end)
  run(ZD, 1)
  H.eq(ZD.Arming.text, "NO ARM: THROTTLE")
  H.eq(ZD.Arming.source, "telemetry")
end)

H.test("and cleared when the reason goes", function()
  local ZD = fresh(function() Mock.addSensor("ARMD", nil, SWITCH + THROTTLE) end)
  run(ZD, 1)
  Mock.setSensor("ARMD", 0)
  run(ZD, 1)
  H.nilv(ZD.Arming.text)
end)

H.test("armed, nothing is shown", function()
  local ZD = fresh(function()
    Mock.addSensor("ARMD", nil, SWITCH + THROTTLE)
    Mock.addSensor("ARM", nil, 1)
  end)
  run(ZD, 1)
  H.nilv(ZD.Arming.text)
end)

H.test("with telemetry saying, RF Tool is not asked", function()
  local ZD = fresh(function()
    Mock.addSensor("ARMD", nil, 0)
    Mock.installRf2({ apiVersion = 12.09 })
  end)
  run(ZD, 5)
  H.eq(Mock.rf2StatusSent, 0, "no MSP for something telemetry already says")
end)

H.group("arming: from RF Tool")

H.test("asks MSP_STATUS and shows the answer", function()
  local ZD = fresh(function() Mock.installRf2({ apiVersion = 12.09 }) end)
  run(ZD, 1.5)
  H.truthy(Mock.rf2StatusSent >= 1, "asked")
  Mock.rf2Reply(SWITCH + ANGLE)
  run(ZD, 0.2)
  H.eq(ZD.Arming.text, "NO ARM: ANGLE")
  H.eq(ZD.Arming.source, "rf tool")
end)

H.test("about once a second, never stacked", function()
  local ZD = fresh(function() Mock.installRf2({ apiVersion = 12.09 }) end)
  for _ = 1, 10 do
    run(ZD, 1)
    Mock.rf2Reply(0)
  end
  H.truthy(Mock.rf2StatusSent >= 8 and Mock.rf2StatusSent <= 11,
           "sent " .. tostring(Mock.rf2StatusSent))
  H.truthy(Mock.rf2UseApi <= 2, "the API file is loaded once, not per request")
end)

H.test("a busy queue is left alone", function()
  -- RF Tool's queue retries forever; adding to one that is not draining
  -- would only make it longer.
  local ZD = fresh(function() Mock.installRf2({ apiVersion = 12.09 }) end)
  run(ZD, 1.5)
  local sent = Mock.rf2StatusSent
  run(ZD, 10)                               -- never answered
  H.eq(Mock.rf2StatusSent, sent, "nothing more while the first is outstanding")
end)

H.test("not asked while armed", function()
  local ZD = fresh(function()
    Mock.addSensor("ARM", nil, 1)
    Mock.installRf2({ apiVersion = 12.09 })
  end)
  run(ZD, 5)
  H.eq(Mock.rf2StatusSent, 0, "nothing is sent in the air")
end)

H.test("not asked without a flight controller connected", function()
  local ZD = fresh(function() Mock.installRf2({ apiVersion = nil }) end)
  run(ZD, 5)
  H.eq(Mock.rf2StatusSent, 0)
end)

H.test("an RF Tool with no queue to check is not used", function()
  local ZD = fresh(function()
    Mock.installRf2({ apiVersion = 12.09, noQueue = true })
  end)
  run(ZD, 5)
  H.eq(Mock.rf2StatusSent, 0)
end)

H.test("an old answer is dropped", function()
  local ZD = fresh(function() Mock.installRf2({ apiVersion = 12.09 }) end)
  run(ZD, 1.5)
  Mock.rf2Reply(SWITCH + ANGLE)
  run(ZD, 0.2)
  H.truthy(ZD.Arming.text)
  run(ZD, 5)                                -- asked again, never answered
  H.nilv(ZD.Arming.text, "a reason nobody has confirmed for seconds is not shown")
end)

H.test("RF Tool absent is no problem", function()
  local ZD = fresh()
  local ok = pcall(run, ZD, 3)
  H.truthy(ok)
  H.nilv(ZD.Arming.text)
end)

end
