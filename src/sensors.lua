-- Layer 2c: The sensor resolver.
--
-- Binds each role to a real telemetry source, in strict priority order:
--
--   1. override   the pilot named it in sensors.cfg - always wins
--   2. name       one of the role's candidate names exists on this model
--   3. unit       exactly one unclaimed sensor carries the role's unit
--
-- Step 3 is deliberately timid. It binds only when the match is unambiguous,
-- because a confidently wrong binding (showing MCU temperature in the ESC tile)
-- is far worse than an empty tile.
--
-- Binding is not one-shot. Helis are routinely powered on after the radio, so
-- unbound roles are re-probed on a timer, and a binding that goes stale is
-- released so it can re-resolve instead of pinning the model to a dead id.

return function(ZD)

local Host   = ZD.Host
local Roles  = ZD.Roles
local Config = ZD.Config

local Sensors = {}
ZD.Sensors = Sensors

-- Re-probe unbound roles once a second. Frequent enough that a heli powered on
-- mid-session lights up promptly, rare enough that a model with genuinely
-- absent sensors is not re-scanned every frame.
local REPROBE_INTERVAL = Host.seconds(1)

-- After this many probes in a row that bound nothing, probe every
-- REPROBE_SLOW instead. Most models carry roles that never bind - no tail
-- speed, no BEC sensor - and probing for them every second for the rest of
-- the session was 3,300 instructions a second on a busy model (issue #42).
-- A sensor being discovered still re-probes at once: the slot after the last
-- one listed is checked every second, which is one call, not sixty.
local REPROBE_MISSES = 5
local REPROBE_SLOW   = Host.seconds(15)
local probeMisses    = 0
local nextSlot       = 0
-- Roles that were bound and lost their binding to a stale read - a link
-- dropout, a pack unplugged. Their sensors still exist, so no new slot will
-- announce them coming back, and they are the readings a pilot is waiting
-- for: while any is missing the probe never backs off.
local dropped        = {}

-- bindings[role] = { id=<source id>, name=<sensor name>, how=<"override"|"name"|"unit"> }
Sensors.bindings   = {}
Sensors.unresolved = {}
Sensors.overrides  = {}
Sensors.disabled   = {}
Sensors.modelName  = nil

-- "off" in sensors.cfg means the role stays unbound, and pass 3 must not fill
-- it in either. Until this existed there was no way to reject a wrong guess:
-- an ExpressLRS setup publishes no Thr sensor, so throttle fell through to the
-- unit pass, which matched the first spare percent sensor on the radio - TQly,
-- the transmitter link quality - and showed a confident, permanent THR 100%.
-- Naming a different sensor could not help, because a name the firmware does
-- not know falls through to the same guess.
local OFF_VALUES = { off = true, none = true, no = true, ["-"] = true }

local lastProbe = -1e9

local function lower(s) return string.lower(tostring(s or "")) end

--------------------------------------------------------------------------
-- Binding
--------------------------------------------------------------------------

-- Try one concrete sensor name. Returns id when the firmware confirms it
-- exists. A firmware without getFieldInfo returns "unknown", in which case we
-- optimistically accept the name and let the read path sort it out.
local function tryName(name)
  local id, known = Host.fieldId(name)
  if id ~= nil then return id end
  if not known then return name end
  return nil
end

local function bindByOverride(role)
  local wanted = Sensors.overrides[role]
  if not wanted then return nil end
  local id = tryName(wanted)
  if id == nil then return nil, wanted end
  return { id = id, name = wanted, how = "override" }
end

local function bindByName(role)
  local def = Roles.get(role)
  if not def or not def.names then return nil end
  for i = 1, #def.names do
    local candidate = def.names[i]
    local id = tryName(candidate)
    if id ~= nil then
      return { id = id, name = candidate, how = "name" }
    end
  end
  return nil
end

-- Sensors already spoken for by a name/override binding are off the table for
-- unit discovery, so two temperature roles cannot both grab the same sensor.
local function claimedNames()
  local claimed = {}
  for _, b in pairs(Sensors.bindings) do
    if b and b.name then claimed[lower(b.name)] = true end
  end
  return claimed
end

-- Every sensor name any role knows, lowercased. A sensor on this list is
-- never handed out as a unit guess for a different role: the widget knows
-- what it is, and "what it is" is not the role asking.
--
-- Cost of not having this, twice over. Rotorflight publishes no Thr sensor
-- unless it is switched on in the CRSF telemetry list, so throttle fell
-- through to the unit pass, which found one spare percent sensor - TQly, the
-- transmitter link quality - and showed THR 100% on a disarmed heli at 0 rpm.
-- First on the OSF03, where "throttle = off" in sensors.cfg was the fix; then
-- on the M7R, whose config section said it needed nothing because it
-- "publishes a real throttle", until the day it did not. TQly is a linkQuality
-- candidate by name. A resolver that can read that list has no business
-- guessing it is a throttle.
local knownNames = nil
local function isKnownName(name)
  if not knownNames then
    knownNames = {}
    for _, def in pairs(Roles.defs) do
      for _, n in ipairs(def.names or {}) do knownNames[lower(n)] = true end
    end
  end
  return knownNames[lower(name)] == true
end

local function bindByUnit(role, sensorList, claimed)
  local def = Roles.get(role)
  if not def or not def.unit then return nil end
  local match = nil
  for i = 1, #sensorList do
    local s = sensorList[i]
    if s.unit == def.unit and not claimed[lower(s.name)]
       and not isKnownName(s.name) then
      -- A second candidate makes this ambiguous. Bind nothing.
      if match then return nil end
      match = s
    end
  end
  if not match then return nil end
  local id = tryName(match.name)
  if id == nil then return nil end
  return { id = id, name = match.name, how = "unit" }
end

--------------------------------------------------------------------------
-- Resolution pass
--------------------------------------------------------------------------

-- Resolve every currently-unbound role. Cheap when everything is already
-- bound, which is the steady state.
-- How many probes have run. State.service compares it across a pass to
-- tell whether this callback has already paid for one.
Sensors.probes = 0

function Sensors.resolve(force)
  Sensors.probes = Sensors.probes + 1
  if force then
    Sensors.bindings = {}
  end

  local pending = {}
  Sensors.disabled = {}
  for i = 1, #Roles.order do
    local role = Roles.order[i]
    if OFF_VALUES[lower(Sensors.overrides[role])] then
      -- Cleared rather than skipped: the role may already hold a binding from
      -- before the pilot switched it off.
      Sensors.bindings[role] = nil
      Sensors.disabled[role] = true
    elseif not Sensors.bindings[role] then
      pending[#pending + 1] = role
    end
  end
  if #pending == 0 then
    Sensors.unresolved = {}
    dropped = {}
    return
  end

  -- Pass 1 and 2: explicit override, then candidate names.
  local stillPending = {}
  for i = 1, #pending do
    local role = pending[i]
    local binding = bindByOverride(role) or bindByName(role)
    if binding then
      Sensors.bindings[role] = binding
    else
      stillPending[#stillPending + 1] = role
    end
  end

  -- Pass 3: unit-based discovery, only for what is left.
  if #stillPending > 0 then
    local sensorList = Host.listSensors()
    local last = sensorList[#sensorList]
    nextSlot = last and (last.index + 1) or 0
    if #sensorList > 0 then
      local claimed = claimedNames()
      local remaining = {}
      for i = 1, #stillPending do
        local role = stillPending[i]
        local binding = bindByUnit(role, sensorList, claimed)
        if binding then
          Sensors.bindings[role] = binding
          claimed[lower(binding.name)] = true
        else
          remaining[#remaining + 1] = role
        end
      end
      stillPending = remaining
    end
  end

  Sensors.unresolved = stillPending
  for role in pairs(dropped) do
    if Sensors.bindings[role] then dropped[role] = nil end
  end
end

-- Called when the active model changes: overrides differ per model, so every
-- binding has to be reconsidered from scratch.
function Sensors.reload(modelName, craftName, cells)
  Sensors.modelName = modelName or Host.modelName()
  Sensors.craftName = craftName
  Sensors.cells     = cells
  Sensors.overrides = Config.overridesFor(Sensors.modelName, craftName, cells)
  -- Settings are scoped to the same aircraft as the bindings, and this is the
  -- one call that already knows which aircraft that is. A reserve written for
  -- a craft has to arrive the moment that craft does, not at the next reload:
  -- the flight controller renaming itself mid-session is exactly the case
  -- [craft] sections exist for.
  Config.scope(Sensors.modelName, craftName, cells)
  probeMisses, dropped = 0, {}
  Sensors.resolve(true)
  -- That was a full probe, so the next one waits its interval like any other.
  -- This used to reset the clock instead, and the first service pass after an
  -- option change ran the whole probe a second time - about 3,300 instructions
  -- on a busy model, in the frame that also builds the sensor map.
  lastProbe = Host.now()
end

function Sensors.service(now)
  now = now or Host.now()
  if #Sensors.unresolved == 0 then return end
  if (now - lastProbe) < REPROBE_INTERVAL then return end
  if probeMisses >= REPROBE_MISSES and next(dropped) == nil
     and (now - lastProbe) < REPROBE_SLOW then
    -- Backed off. Only a new sensor brings the probe forward.
    if not Host.sensorSlotUsed(nextSlot) then
      lastProbe = now - REPROBE_SLOW + REPROBE_INTERVAL
      -- That keeps the slow clock and checks the slot again in a second.
      return
    end
  end
  lastProbe = now
  local before = #Sensors.unresolved
  Sensors.resolve(false)
  if #Sensors.unresolved < before then
    probeMisses = 0
  else
    probeMisses = probeMisses + 1
  end
  -- Says a probe ran, so State.service can leave the sampling pass for the
  -- next frame rather than spend both in one callback.
  return true
end

--------------------------------------------------------------------------
-- Reading
--------------------------------------------------------------------------

-- Read a role.
--
-- Returns: value, status
--   status "ok"      live reading inside the sanity window
--          "unbound" no sensor fills this role
--          "stale"   bound, but the host is not reporting live data
--          "insane"  bound and live, but the number is outside plausible range
--
-- Callers use the status rather than a nil check so the UI can say "--" for an
-- absent sensor and something louder for one that is present but reporting
-- nonsense.
function Sensors.read(role)
  local binding = Sensors.bindings[role]
  if not binding then return nil, "unbound" end

  local value, current = Host.read(binding.id)
  if value == nil or not current then
    -- Source ids shift as telemetry is discovered. Drop the binding so the
    -- next probe re-resolves it rather than reading a dead id forever.
    Sensors.bindings[role] = nil
    Sensors.unresolved[#Sensors.unresolved + 1] = role
    dropped[role] = true
    return nil, "stale"
  end

  if not Roles.isSane(role, value) then
    return nil, "insane"
  end

  return value, "ok"
end

function Sensors.boundTo(role)
  local b = Sensors.bindings[role]
  return b and b.name or nil
end

function Sensors.howBound(role)
  local b = Sensors.bindings[role]
  return b and b.how or nil
end

-- Diagnostics feed: every role, what it bound to and how. This is what the
-- on-radio setup screen renders, and it is the first thing to look at when a
-- panel shows dashes.
function Sensors.report()
  local rows = {}
  for i = 1, #Roles.order do
    local role = Roles.order[i]
    local def = Roles.get(role)
    local b = Sensors.bindings[role]
    local value, status = Sensors.read(role)
    rows[#rows + 1] = {
      role      = role,
      label     = def and def.label or role,
      sensor    = b and b.name or nil,
      how       = b and b.how or nil,
      value     = value,
      status    = status,
      -- Switched off in sensors.cfg reads differently from never found: one
      -- is a decision, the other is a gap worth chasing.
      off       = Sensors.disabled[role] == true,
      important = Roles.important[role] == true,
    }
  end
  return rows
end

return Sensors

end
