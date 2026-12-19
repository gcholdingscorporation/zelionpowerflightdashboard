-- Layer 3b: Why the flight controller will not arm.
--
-- "It won't arm" is the most common bench question there is, and the answer
-- has always been on the flight controller - a laptop and the configurator's
-- status line away. Rotorflight publishes the same bits two ways, and this
-- reads whichever the aircraft offers:
--
--   1. Telemetry: the ARMD sensor (Rotorflight sensor 91, a 32-bit field). Free
--      - it arrives with everything else - when it is in the telemetry list.
--   2. RF Tool: MSP_STATUS (command 101), whose reply carries the same field at
--      byte 18. One small request a second, only while disarmed, only with
--      RF Tool connected and its queue idle, and only when telemetry has not
--      already said.
--
-- Shown only once the pilot has tried. Rotorflight sets ARMSWITCH when the arm
-- switch is on and something else is blocking (src/main/fc/core.c), and clears
-- it when the switch goes off. A list of reasons shown all the time would be a
-- standing line saying THROTTLE whenever the stick is not at the bottom, which
-- is the normal state of a heli on the bench; shown when the switch has been
-- flipped and nothing happened, it is the answer to the question just asked.

return function(ZD)

local Host  = ZD.Host
local State = ZD.State
local RF2   = ZD.RF2

local Arming = {}
ZD.Arming = Arming

-- Rotorflight's own names for the bits, in bit order, as the firmware's CLI
-- `status` command prints them (src/main/fc/runtime_config.c,
-- armingDisableFlagNames). The pilot can search for these and find the
-- Rotorflight documentation; a name of our own invention could not.
Arming.NAMES = {
  [0] = "NOGYRO", "FAILSAFE", "RXLOSS", "BADRX", "BOXFAILSAFE", "GOVERNOR",
  "RPM SIGNAL", "THROTTLE", "ANGLE", "BOOTGRACE", "NOPREARM", "LOAD",
  "CALIB", "CLI", "CMS", "BST", "MSP", "PARALYZE", "GPS", "RESCUE SW",
  "RPMFILTER", "REBOOT REQD", "DSHOT BBANG", "NO ACC CAL", "MOTOR PROTO",
  "OVERRIDE",
}
Arming.ARMSWITCH_BIT = 26

Arming.POLL      = Host.seconds(1)
Arming.TIMEOUT   = Host.seconds(3)   -- a request with no reply is given up
Arming.STALE     = Host.seconds(3)   -- an answer older than this is not shown
Arming.MSP_STATUS = 101

Arming.text  = nil     -- what the strip shows, or nil
Arming.flags = nil     -- the last field read, for the sensor map
Arming.source = nil    -- "telemetry" | "rf tool" | nil

local pending, sentAt, readAt = false, nil, nil
local api, apiFor = nil, nil

-- Bit n of a non-negative integer. Arithmetic rather than bit32 or the 5.3
-- operators: EdgeTX's Lua and a desktop 5.4 agree on division, and the field
-- is at most 2^32, well inside a double.
local function bit(v, n)
  return math.floor(v / 2 ^ n) % 2 == 1
end

-- The strip's line for a flags field, or nil when there is nothing to say.
function Arming.describe(flags)
  flags = tonumber(flags)
  if not flags or flags <= 0 then return nil end
  if not bit(flags, Arming.ARMSWITCH_BIT) then return nil end
  local reasons, n = {}, 0
  for i = 0, Arming.ARMSWITCH_BIT - 1 do
    if bit(flags, i) then
      n = n + 1
      if n <= 2 then reasons[n] = Arming.NAMES[i] or ("BIT " .. i) end
    end
  end
  if n == 0 then
    -- Nothing else is blocking: the switch was already on when the flight
    -- controller came up, and it wants to see it go off first.
    return "NO ARM: SWITCH ARM OFF AND ON"
  end
  local t = "NO ARM: " .. table.concat(reasons, ", ")
  if n > 2 then t = t .. " +" .. (n - 2) end
  return t
end

local function rf2Queue(rf2)
  local q = rf2 and rf2.mspQueue
  if type(q) ~= "table" or type(q.isProcessed) ~= "function" then return nil end
  return q
end

local function onStatus(_, status)
  pending = false
  local f = type(status) == "table" and tonumber(status.armingDisableFlags)
  if f then
    Arming.flags, Arming.source, readAt = f, "rf tool", Host.now()
  end
end

-- One MSP_STATUS, if RF Tool can take it now. Returns true when one was sent.
local function requestStatus(now)
  local rf2 = rawget(_G, "rf2")
  if type(rf2) ~= "table" or type(rf2.useApi) ~= "function" then return false end
  local q = rf2Queue(rf2)
  if not q then return false end
  local ok, idle = pcall(q.isProcessed, q)
  if not ok or not idle then return false end
  -- Loaded once per RF Tool instance: useApi compiles the file from the card
  -- and runs a garbage collection every time it is called.
  if apiFor ~= rf2 then
    local okApi, mod = pcall(rf2.useApi, "mspStatus")
    api, apiFor = (okApi and type(mod) == "table") and mod or nil, rf2
  end
  if not api or type(api.getStatus) ~= "function" then return false end
  pending, sentAt = true, now
  if not pcall(api.getStatus, onStatus, nil) then
    pending = false
    return false
  end
  return true
end

local function clear()
  Arming.text, Arming.flags, Arming.source = nil, nil, nil
  readAt = nil
end

function Arming.service(now)
  now = now or Host.now()
  -- Armed, the question is answered. And nothing is sent in the air.
  if State.armed then
    clear()
    return
  end

  local f, ok = State.get("armDisable")
  if ok then
    Arming.flags, Arming.source, readAt = f, "telemetry", now
  else
    if pending and sentAt and (now - sentAt) >= Arming.TIMEOUT then
      pending = false
    end
    if RF2.connected == true and not pending
       and (sentAt == nil or (now - sentAt) >= Arming.POLL) then
      requestStatus(now)
    end
    if readAt and (now - readAt) >= Arming.STALE then clear() end
  end

  Arming.text = Arming.describe(Arming.flags)
end

function Arming.reset()
  clear()
  pending, sentAt = false, nil
  api, apiFor = nil, nil
end

return Arming

end
