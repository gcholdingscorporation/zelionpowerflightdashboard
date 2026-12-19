-- Layer 5c: Alert engine.
--
-- The dashboard shows you a problem. This tells you about one - which is the
-- part that matters, because for most of a flight you are looking at the
-- helicopter and not at the screen.
--
-- Reads State, drives Host's audio and haptic. Owns no telemetry logic and
-- draws nothing, so the whole thing is testable off-radio.
--
-- Three rules keep it from becoming noise, which is the only way an alert
-- system fails in practice:
--
--   Hysteresis. Every alert clears at a different value from the one that
--   triggers it. A cell sagging across 3.40V under load would otherwise
--   announce itself on every rotor beat.
--
--   Repeat, don't chatter. While a condition holds, it repeats on a timer
--   rather than every service pass, and the timer is long enough to be
--   ignorable and short enough to not be forgotten.
--
--   Settle first. Nothing fires until telemetry has been live for a few
--   seconds. A pack reads 0.00V for the instant before the ESC reports, and
--   an alarm on power-up teaches the pilot to ignore alarms.

return function(ZD)

local Host   = ZD.Host
local State  = ZD.State
local Config = ZD.Config

local Alerts = {}
ZD.Alerts = Alerts

Alerts.enabled = true

-- Telemetry has to be live this long before anything can fire.
Alerts.SETTLE = Host.seconds(4)

-- The pack check waits longer than the others. A pack just plugged in is still
-- settling - the ESC's inrush pulls the rail down for a moment - and calling a
-- full pack half-empty on the strength of that dip is how a useful check
-- becomes one nobody listens to.
Alerts.PACK_SETTLE = Host.seconds(8)

-- A gap in telemetry longer than this is a pack change, not a dropout, and it
-- re-arms the once-per-pack checks. Short enough that a real swap is always
-- caught, long enough that a flaky link on the ground does not re-announce.
Alerts.REPLUG = Host.seconds(5)

Alerts.fired = {}          -- id -> true while the condition is held
Alerts.lastSpoken = nil    -- id of the most recent alert, for the UI
Alerts.count = 0           -- total fires this session, for tests and diagnostics

local liveSince = nil
local lastLive  = nil
local state = {}           -- id -> { active, nextAt }

--------------------------------------------------------------------------
-- Definitions
--------------------------------------------------------------------------

-- trigger/clear are deliberately asymmetric. speak() is called on every fire,
-- after the haptic, and may say nothing at all - a governor fault has no
-- number worth reading out.
-- Cell voltage is chemistry, not aircraft: a LiPo cell is in trouble at 3.4 V
-- whether it is one of two or one of fourteen. ESC temperature is aircraft -
-- a small ESC in a tight canopy is struggling well before a 700's is - so it
-- goes through the profile, which still lets sensors.cfg overrule it.
local function cellLow()  return Config.setting("alertCell") end
local function escHigh()  return ZD.Profiles.setting("alertEsc") end

local GOV_FAULT = { ["THR-OFF"] = true, ["LOST-HS"] = true, AUTOROT = true }

-- A throttle cut the pilot made on purpose. With the hold switch on, THR-OFF
-- and AUTOROT are the switch doing its job, and the head coasting down
-- afterwards is no longer proof enough to be called "stopped" - so hold is
-- not granted yet (State.rotorStopped) and the governor alarm would buzz at
-- every landing until it was. LOST-HS stays an alarm whatever the switch says:
-- that one the pilot did not cause.
local GOV_CUT = { ["THR-OFF"] = true, AUTOROT = true }

local function govFault()
  if not State.valid("governor") then return false end
  local g = State.governorText()
  if GOV_FAULT[g] ~= true then return false end
  if State.holdSwitch and GOV_CUT[g] then return false end
  return true
end

local DEFS = {
  {
    -- The main pack has gone and the flight controller is running on whatever
    -- is left - a backup buffer, or just the ESC's capacitors. Seconds.
    --
    -- Outranks the cell alert and silences it, because the readings that alert
    -- would be shouting about are the decay, not the pack.
    id = "power",
    label = "MAIN POWER LOST",
    test  = function() return State.powerLost == true end,
    clear = function() return State.powerLost ~= true end,
    -- Fast, and it does not stop. There is no acknowledging this one.
    repeatAfter = 6,
    haptic = { 120, 60, 3 },
    tone = { 340, 250, 50 },
    speak = function()
      -- Count the buffer down out loud. The BEC rail where the aircraft has
      -- one, the pack otherwise - and nothing at all rather than an invented
      -- number, which is the failure this alert exists to replace.
      for _, role in ipairs({ "becVoltage", "packVoltage" }) do
        if State.valid(role) then
          Host.playNumber(math.floor(State.num(role) * 100 + 0.5),
                          Host.UNIT_VOLTS, Host.PREC2)
          return
        end
      end
    end,
  },
  {
    -- Asked once, on the ground, after the pack has settled: is this thing
    -- actually charged? A half pack flies exactly like a full one for the
    -- first minute, which is the whole problem with finding out later.
    id = "pack",
    label = "PACK NOT FULL",
    once  = true,
    delay = Alerts.PACK_SETTLE,
    test  = function()
      if State.armed then return false end
      if not State.trusted("cellVoltage") then return false end
      local v = State.num("cellVoltage")
      if v < State.MIN_PLAUSIBLE_CELL then return false end
      return v < Config.setting("cellFull")
    end,
    haptic = { 40, 40, 2 },
    speak = function()
      Host.playNumber(math.floor(State.num("cellVoltage") * 100 + 0.5),
                      Host.UNIT_VOLTS, Host.PREC2)
    end,
  },
  {
    -- The ESC already knows. It has been logging a desync, or sitting over
    -- temperature, while the dashboard showed a number climbing slowly enough
    -- that nobody read it as a fault.
    --
    -- Only fires on a DECODED fault from a vendor whose bits are documented.
    -- An unknown ESC's status reaches the sensor map and stops there - see
    -- escfault.lua for why a general "non-zero is bad" rule would alarm on
    -- every flight of a perfectly healthy OpenYGE.
    id = "esc-fault",
    label = "ESC FAULT",
    test  = function() return ZD.EscFault.critical() end,
    clear = function() return not ZD.EscFault.critical() end,
    repeatAfter = 12,
    haptic = { 80, 70, 3 },
    -- No number worth reading out, and the pilot is busy. The text is on the
    -- sensor map for afterwards; right now the buzz is the message.
    tone = { 300, 220, 45 },
  },
  {
    id = "cell",
    -- The one the pilot actually flies to. A margin of 0.10V on the way back
    -- up: a pack that has hit its floor does not recover quietly.
    -- Trusted, not merely present: a value still falling has not been shown
    -- to be a reading, and announcing one is how a decay gets read out as a
    -- flat pack.
    test  = function() return not State.powerLost
                          and State.trusted("cellVoltage")
                          and State.num("cellVoltage") <= cellLow() end,
    clear = function() return not State.valid("cellVoltage")
                          or State.num("cellVoltage") >= cellLow() + 0.10 end,
    repeatAfter = 15,
    haptic = { 60, 80, 2 },
    speak = function()
      Host.playNumber(math.floor(State.num("cellVoltage") * 100 + 0.5),
                      Host.UNIT_VOLTS, Host.PREC2)
    end,
  },
  {
    id = "esc",
    test  = function() return State.valid("escTemperature")
                          and State.num("escTemperature") >= escHigh() end,
    clear = function() return not State.valid("escTemperature")
                          or State.num("escTemperature") <= escHigh() - 8 end,
    repeatAfter = 20,
    haptic = { 90, 90, 2 },
    speak = function()
      Host.playNumber(math.floor(State.num("escTemperature") + 0.5),
                      Host.UNIT_CELSIUS, 0)
    end,
  },
  {
    id = "governor",
    -- No number to read out: the state is the message, and the pilot has
    -- rather more urgent things to do than listen to a word.
    test  = function() return govFault() end,
    clear = function() return not govFault() end,
    repeatAfter = 10,
    haptic = { 40, 60, 3 },
    tone = { 260, 200, 40 },
  },
  {
    id = "link",
    -- Link quality and nothing else. Only meaningful once a link has
    -- existed, which a valid reading already says.
    --
    -- RF Tool's connected flag used to drive this too, and it must not. That
    -- flag is the MSP handshake between RF Tool and the flight controller,
    -- not the radio link: it reads "disconnected" on any FC that is not
    -- Rotorflight, while the heli flies perfectly. Worse, the test read RF
    -- Tool and the clear read link quality, so with RF Tool disconnected and
    -- a good link the alert fired, cleared on the next pass and fired again -
    -- a constant beep with the controls working normally. Test and clear now
    -- read the same signal, so the 30/45 hysteresis holds. RF Tool's state
    -- still shows in the footer and the sensor map, where it is information
    -- rather than an alarm.
    test = function()
      return State.valid("linkQuality") and State.num("linkQuality") <= 30
    end,
    clear = function()
      return not State.valid("linkQuality") or State.num("linkQuality") >= 45
    end,
    repeatAfter = 12,
    haptic = { 50, 50, 2 },
    tone = { 180, 300, 60 },
  },
}

Alerts.DEFS = DEFS

--------------------------------------------------------------------------
-- Firing
--------------------------------------------------------------------------

local function fire(def)
  local h = def.haptic
  if h then
    for _ = 1, (h[3] or 1) do Host.playHaptic(h[1], h[2], Host.PLAY_NOW) end
  end
  if def.tone then
    Host.playTone(def.tone[1], def.tone[2], def.tone[3], Host.PLAY_NOW)
  end
  if def.speak then pcall(def.speak) end
  Alerts.lastSpoken = def.id
  Alerts.count = Alerts.count + 1
end

-- Fires one alert on demand, so "are the alerts working" can be answered
-- without waiting for a flat pack or editing a threshold in sensors.cfg and
-- editing it back afterwards. Also the honest pre-flight check: it proves the
-- volume is up and the haptic is on, which are radio settings this widget has
-- no way to see.
--
-- Speaks the live cell voltage when there is one, so the answer includes
-- "and it is reading the right sensor".
function Alerts.selfTest()
  local def = DEFS[1]
  local h = def.haptic
  for _ = 1, (h[3] or 1) do Host.playHaptic(h[1], h[2], Host.PLAY_NOW) end
  -- Speaks the live cell voltage, and says NOTHING when there is not one.
  -- It used to fall back to the alert threshold, which made a test with no
  -- telemetry indistinguishable from the real low-cell alarm - a plausible
  -- number, in the right voice, for a reading nobody had. The buzz alone is
  -- the honest test: it proves the alert path works without asserting a
  -- voltage that does not exist.
  if State.valid("cellVoltage") then
    Host.playNumber(math.floor(State.num("cellVoltage") * 100 + 0.5),
                    Host.UNIT_VOLTS, Host.PREC2)
  end
  Alerts.lastSpoken = "test"
  Alerts.count = Alerts.count + 1
  return true
end

function Alerts.reset()
  state = {}
  liveSince = nil
  lastLive  = nil
  Alerts.fired = {}
  Alerts.lastSpoken = nil
  Alerts.count = 0
end

-- Any live flight value counts as telemetry being up. Deliberately the same
-- test the dashboard once used to decide it had something worth drawing.
local function telemetryLive()
  -- powerLost is in the list because a collapse refuses both voltages, which
  -- would otherwise read as "no telemetry" and shut the alert engine down at
  -- the exact moment it has something worth saying. It is armed-only and
  -- clears on disarm, so it cannot keep the engine awake after a normal unplug.
  return State.valid("cellVoltage") or State.valid("packVoltage")
      or State.valid("headspeed") or State.valid("batteryPercent")
      or State.valid("current") or State.powerLost == true
end

function Alerts.service(now)
  now = now or Host.now()
  if not Alerts.enabled then
    liveSince = nil
    return
  end

  if not telemetryLive() then
    -- Losing telemetry is not itself an alert - a dropout is common and the
    -- dashboard already says so. Clear the settle timer so a reconnect gets
    -- its grace period back rather than firing on the first noisy sample.
    liveSince = nil
    -- A long enough gap is a pack change. Re-arm the once-per-pack checks so
    -- the next pack is asked about too - and only then, or a flaky link on the
    -- ground would announce the same pack over and over.
    if lastLive and (now - lastLive) >= Alerts.REPLUG then
      for _, st in pairs(state) do st.done = nil end
    end
    return
  end
  lastLive = now
  if liveSince == nil then liveSince = now end
  if (now - liveSince) < Alerts.SETTLE then return end

  -- A held hold switch means the pilot is deliberately parked with the model
  -- powered. Freezing the extremes without silencing the alarms would make
  -- the feature useless on the bench.
  if State.holdActive then return end

  for _, def in ipairs(DEFS) do
    local s = state[def.id]
    if not s then s = { active = false, nextAt = 0 }; state[def.id] = s end

    if (now - liveSince) < (def.delay or Alerts.SETTLE) then
      -- Not this one's turn yet. A per-alert settle, so the pack check can
      -- wait out the inrush without holding everything else up.
    elseif def.once then
      -- Asked once per pack, and marked answered whichever way it went: a
      -- check that passed is finished, not still pending.
      if not s.done then
        s.done = true
        if def.test() then fire(def) end
      end
    elseif s.active then
      if def.clear() then
        s.active = false
        Alerts.fired[def.id] = nil
      elseif now >= s.nextAt then
        fire(def)
        s.nextAt = now + Host.seconds(def.repeatAfter)
      end
    elseif def.test() then
      s.active = true
      Alerts.fired[def.id] = true
      fire(def)
      s.nextAt = now + Host.seconds(def.repeatAfter)
    end
  end
end

-- What is currently sounding, worst first, for anything that wants to show it.
function Alerts.active()
  local out = {}
  for _, def in ipairs(DEFS) do
    if Alerts.fired[def.id] then out[#out + 1] = def.label or def.id end
  end
  return out
end

return Alerts

end
