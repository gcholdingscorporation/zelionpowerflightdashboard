-- Widget entry point.
--
-- Owns the EdgeTX lifecycle and nothing else: which screen is showing, when to
-- rebuild it, and servicing telemetry from both refresh() and background().
--
-- Two screens. The dashboard is the product; the sensor map is a diagnostics
-- view, reachable from the settings, that shows which telemetry sensor got
-- bound to each role. It is the first place to look when a panel reads "--".

return function(ZD)

local Host    = ZD.Host
local Roles   = ZD.Roles
local Config  = ZD.Config
local Sensors = ZD.Sensors
local RF2     = ZD.RF2
local State   = ZD.State
local Alerts  = ZD.Alerts
local FlightLog = ZD.FlightLog
local FlightTime = ZD.FlightTime
local PackHealth = ZD.PackHealth
local EscFault = ZD.EscFault
local Profiles = ZD.Profiles
local Theme   = ZD.Theme
local Dashboard = ZD.Dashboard

local Widget = {}
ZD.Widget = Widget

-- EdgeTX publishes its constants through a read-only global lookup table
-- rather than as raw entries in _G, so rawget() alone returns nil for every
-- one of them. Missing this silently collapses every font size and alignment
-- to 0: on hardware the dashboard rendered entirely in the default font,
-- left-aligned, with no error anywhere to say why.
local function flag(name, fallback)
  local v = rawget(_G, name)
  if v == nil then v = _G[name] end
  if v == nil then v = fallback end
  return v
end
local SOURCE = flag("SOURCE", 1)
local BOOL   = flag("BOOL", 2)
local VALUE  = flag("VALUE", 0)
local CHOICE = flag("CHOICE", 10)
local SMLSIZE, BOLD, RIGHT = flag("SMLSIZE", 0), flag("BOLD", 0), flag("RIGHT", 0)

Widget.showSensors = false
local built = nil          -- "dash" | "sensors" | nil
local lastFullscreen = nil -- fullscreen state last seen by refresh, nil unknown
local scroll = 0
local zoneW, zoneH = nil, nil

-- EdgeTX gives each widget a zone, which is only the whole screen when it sits
-- in a full-screen layout slot. LVGL objects are children of the widget, so
-- anything laid out against LCD_W/LCD_H gets clipped at the zone edge - the
-- dashboard renders with its right-hand side simply missing.
local function readZone(widget)
  local z = widget and widget.zone
  local w = tonumber(z and z.w) or Host.lcdW
  local h = tonumber(z and z.h) or Host.lcdH
  if w <= 0 then w = Host.lcdW end
  if h <= 0 then h = Host.lcdH end
  return w, h
end

--------------------------------------------------------------------------
-- Diagnostics screen
--------------------------------------------------------------------------
--
-- Builds the row data only. The drawing lives in Dashboard, because a widget
-- that declares useLvgl gets no immediate-mode drawing at all: EdgeTX calls
-- refresh(nullptr) on that path and every lcd.draw* bails on the null buffer.
-- This screen used lcd.drawText and therefore rendered nothing whatsoever.

local HOW = { override = "cfg", name = "auto", unit = "guess" }

-- Units on the diagnostics screen, not on the dashboard - the tiles carry
-- their own headers and a unit twice is noise. Here it is the thing that
-- catches a wrong binding: this screen exists to check that "Curr (guess)"
-- grabbed a current sensor, and "42 V" says it did not where a bare "42"
-- says nothing at all.
--
-- Written out per role rather than mapped back from the EdgeTX unit id. The
-- ids are read from the host with a fallback, so a firmware that numbers them
-- differently would print a confidently wrong unit - and a wrong unit on the
-- screen you consult to find a wrong binding is the worst place for one.
-- Volts are always two decimals. The adaptive rule below rounds anything
-- within 0.05 of a whole number to an integer, which is right for rpm and mAh
-- and wrong here: the same column then reads 45 V one moment and 45.09 V the
-- next, and two formats in one column read as two different kinds of number.
local DECIMALS = {
  packVoltage = 2, cellVoltage = 2, becVoltage = 2, txVoltage = 2,
}

local SUFFIX = {
  headspeed = "rpm", tailSpeed = "rpm",
  packVoltage = "V", cellVoltage = "V", becVoltage = "V", txVoltage = "V",
  batteryPercent = "%", throttle = "%", linkQuality = "%",
  current = "A", capacity = "mAh", power = "W",
  escTemperature = "°C", mcuTemperature = "°C",
  rssi1 = "dBm", rssi2 = "dBm",
}

local function formatValue(row)
  if row.status == "unbound" then return "--" end
  if row.status == "stale"   then return "no data" end
  if row.status == "insane"  then return "out of range" end
  local v = row.value
  if v == nil then return "--" end

  -- A coded reading is shown as both. The dashboard prints ACTIVE and this
  -- screen printed 4, so the screen you open when something is wrong told you
  -- less than the one you were already looking at. The number stays because
  -- this is the screen where a code the widget has no name for still has to
  -- be readable.
  if row.role == "governor" then
    local name = State.GOV_STATES[math.floor(v)]
    if name then return string.format("%d %s", math.floor(v), name) end
  end

  local text
  local dp = DECIMALS[row.role]
  if dp then
    text = string.format("%." .. dp .. "f", v)
  elseif math.abs(v - math.floor(v + 0.5)) < 0.05 then
    text = string.format("%d", math.floor(v + 0.5))
  else
    text = string.format("%.2f", v)
  end
  local suffix = SUFFIX[row.role]
  return suffix and (text .. " " .. suffix) or text
end

-- Appended to the diagnostics list. Answers, from the radio itself, what is
-- actually in the widget folder and what each probe makes of it - rather than
-- inferring any of it from this side of the link.
local ASSET_FILES = { "logo_panel.png", "logo_small.png" }

-- Returns a one-line summary and the full detail block separately. The detail
-- used to lead the list, from when a missing PNG was the open problem - but it
-- is seven rows, and it pushed the roles a pilot actually consults down past
-- the fold. The summary carries the only bit worth seeing every time: whether
-- the artwork loaded. Detail goes to the bottom, where it is still one scroll
-- away when something breaks.
-- Built once and kept. sensorMapRows runs on every refresh the sensor map is
-- up, and this block is the only part of it that touches the card: a directory
-- listing and a probe of each PNG, where probing costs what displaying costs.
-- Uncached that is the whole artwork set decoded at the radio's frame rate,
-- which is exactly what it felt like.
--
-- The rows are read-only once built - updateSensorMap only ever reads them -
-- so one table can serve every frame. Widget.update drops it.
local assetCache = nil

-- The rest of the rows are rebuilt rather than cached, and that is the other
-- half of the same cost. Every refresh re-reads every role, re-formats every
-- reading and re-measures the folded names against the column width, which is
-- five times the text measurement the dashboard does for a screen that is not
-- flown on. The dashboard earns its frame rate by only touching what changed;
-- this screen had no equivalent, so it gets the cheap version of one - the
-- whole list, rebuilt on a clock rather than on every frame.
--
-- Half a second is chosen against the reader, not the telemetry: it is faster
-- than anyone reads a row and slow enough to cost nothing. Scrolling does not
-- invalidate it, because scrolling picks a different slice of the same list.
local SENSOR_MAP_REBUILD = Host.seconds(0.5)
local rowCache, rowCacheAt = nil, nil
local rowDeferred = false
-- The screen the dashboard was last drawn on, and when (Widget.refresh).
local drawnScreen, drawnAt = nil, nil
local DRAW_EVERY = Host.seconds(0.1)

local function assetRows()
  if assetCache then
    return assetCache[1], assetCache[2], assetCache[3]
  end
  local dir = Host.widgetDir()
  local detail, bad = {}, 0

  local listing = Host.listDir(dir)
  if listing == nil then
    detail[#detail + 1] = { label = "  dir()", sensor = "unavailable",
                            status = "unbound" }
  elseif #listing == 0 then
    detail[#detail + 1] = { label = "  dir()", sensor = "EMPTY", status = "insane" }
    bad = bad + 1
  else
    for _, name in ipairs(listing) do
      detail[#detail + 1] = { label = "  " .. name, sensor = "", status = "ok" }
    end
  end

  for _, f in ipairs(ASSET_FILES) do
    local p = Host.probeImage(dir .. f)
    local ok = p.bmp and p.w and p.w > 0
    if not ok then bad = bad + 1 end
    local s = string.format("%s%s%s", p.fstat and "F" or "-",
                            p.io and "I" or "-", p.bmp and "B" or "-")
    if p.size then s = s .. " " .. tostring(p.size) .. "b" end
    if p.w then s = s .. " w" .. tostring(p.w) end
    detail[#detail + 1] = { label = "  " .. f, sensor = s,
                            status = ok and "ok" or "insane" }
  end

  local summary = {
    label = "-- ARTWORK --",
    sensor = dir,
    value = (bad == 0) and string.format("%d ok", #ASSET_FILES)
            or string.format("%d MISSING", bad),
    status = (bad == 0) and "ok" or "insane",
    important = true,
  }
  -- The block's own header, for when the summary has gone to the top of the
  -- list and is not there to head it. Carries how the folder was found, which
  -- is only worth reading when the folder is the problem.
  local header = { label = "-- ARTWORK --", sensor = Host.widgetDirSource,
                   status = "ok", important = true }
  assetCache = { summary, header, detail }
  return summary, header, detail
end

-- The screen the pilot is actually looking at, when it is not the one the code
-- meant to build. The degradation ladder exists so a raise cannot fault the
-- transmitter, and it works - but it also means the widget can come back a rung
-- down and look perfectly healthy apart from whatever it dropped. That is worth
-- one row on the screen whose whole job is answering "is this thing working".
--
-- Wide, and carrying the reason rather than a value: an EdgeTX error string is
-- longer than the value column and it is the part worth reading.
local function screenRow()
  if not Widget.degraded then return nil end
  return { label = "-- SCREEN --", wide = true, status = "insane", important = true,
           sensor = Widget.degraded .. " - " .. (Widget.buildError or "no reason recorded") }
end

-- For Widget.update, which is the pilot saying something changed.
local function resetAssetProbe()
  assetCache = nil
  rowCache, rowCacheAt, rowDeferred = nil, nil, false
  Host.resetImageProbes()
end

-- Wraps the folded role names across as few rows as they fit in, measured
-- against the width the renderer actually gave them rather than a character
-- count. EdgeTX's faces are not monospaced and the names run from "LQ" to
-- "Battery profile", so a guessed budget either clips the list or wastes a
-- line, and this screen is short of lines.
--
-- Returns an empty table when nothing folded, so the caller appends blindly.
local function foldRows(names)
  if #names == 0 then return {} end

  local width = Dashboard.sensorFoldWidth()
  local font  = Dashboard.sensorRowFont()
  local h     = Theme.fontHeight(font)

  local out, line = {}, nil
  for _, name in ipairs(names) do
    local candidate = line and (line .. ", " .. name) or name
    -- The first name on a line always goes on it, however long: a name that
    -- does not fit an empty row will not fit any row, and dropping it would
    -- silently lose the role from a list whose whole job is to be complete.
    if line and width > 0 and Host.textWidth(candidate, font, h) > width then
      out[#out + 1] = line
      line = name
    else
      line = candidate
    end
  end
  if line then out[#out + 1] = line end

  local rows = {}
  for i, text in ipairs(out) do
    rows[i] = {
      -- Counted on the first line only. Repeating it down the block reads as
      -- several separate findings rather than one list.
      label  = (i == 1) and string.format("  %d unbound", #names) or "",
      sensor = text,
      wide   = true,
      status = "folded",
    }
  end
  return rows
end

-- The status block: what the widget knows about itself, above the roles it
-- resolved. Each builder returns a row or nil, and nil rows are simply not
-- added - which is what lets RF Tool's stats line and the config line come and
-- go without anything downstream counting positions.
--
-- It was one function with the rows written inline and then spliced in with
-- table.insert(rows, statsRow and 3 or 2, cfgRow). That arithmetic is the kind
-- that is right until a third optional row exists.
local function rfToolRows()
  local where, verdict, status = RF2.status()
  local statsText, statsVerdict, statsStatus = RF2.statsText()

  -- The flight controller's flight count rides in the RF Tool row's value cell
  -- when it is good, and the totals take a line of their own only when they are
  -- not. Two rows saying "connected" and "ok" about the same link were a row
  -- the roles needed, and a count can only come over a link that is up, so it
  -- says "connected" better than the word did. A failure keeps its own row:
  -- "no usable reply" is not a count and should not sit in a count's cell.
  local stats = nil
  if statsStatus == "ok" then
    verdict = string.format("%d flights", RF2.totalFlights or 0)
  elseif RF2.available() then
    stats = { label = "  fc stats", sensor = statsText,
              value = statsVerdict, status = statsStatus }
  end

  -- Optional, and silent either way. Without this the only outward sign of RF
  -- Tool was the footer quietly showing the FC's craft name, which cannot
  -- distinguish "not installed" from "installed but never registered" from
  -- "registered but the FC never handshaked".
  return { label = "-- RF TOOL --", sensor = where, value = verdict,
           status = status, important = true },
         stats
end

-- Only when there is a file. Absence is the normal case - everything
-- auto-detects - and a row saying so every time would be a row spent on
-- nothing. Present, it answers the question the file raises: did any of it
-- apply to THIS model?
local function configRow()
  if not Config.present then return nil end
  local applied, count = Config.appliedFor(Host.modelName(), State.craftName(),
                                           State.cells())
  return {
    label = "-- CONFIG --",
    sensor = (#applied > 0)
             and ("[" .. table.concat(applied, "] + [") .. "]")
             or "no section for this model",
    value = string.format("%d override%s", count, count == 1 and "" or "s"),
    -- Amber when the file exists and none of it reached this model. Not an
    -- error - the sections may all belong to other helicopters - but it is the
    -- one state where a pilot's overrides are silently doing nothing.
    status = (count > 0) and "ok" or "unbound",
    important = true,
  }
end

-- Only when the ESC actually publishes a signature. Most setups do not have
-- Esc#/EscF switched on in Rotorflight's telemetry list, and a row explaining
-- that on every screen is a row the roles need.
local function escRow()
  local text, sev = EscFault.summary()
  if not text then return nil end
  return {
    label = "-- ESC --",
    sensor = text,
    value = sev and string.upper(sev) or "ok",
    status = (sev == "crit") and "insane" or (sev and "unbound" or "ok"),
    important = true,
  }
end

-- What the widget thinks it is bolted to. It decides which readings are
-- plausible, what headspeed counts as flying, and when the ESC is too hot, so
-- a wrong profile is quiet and consequential.
local function profileRow()
  local p = Profiles.current()
  return {
    label = "-- PROFILE --",
    sensor = Profiles.label() .. (p and ("  " .. p.note) or ""),
    value = Profiles.how(),
    status = p and "ok" or "unbound",
    important = true,
  }
end

-- Which pack is on the aircraft. Nothing in telemetry knows, so this row is
-- both the readout and the reminder to set it: an unset pack is not an error,
-- but every flight logged without one is a flight that cannot be attributed.
local function packRow()
  local pack = State.pack
  return {
    label = "-- PACK --",
    sensor = pack and (State.aircraft() .. " pack " .. pack)
                  or "not set - flights unnamed",
    value = pack and ("#" .. pack) or "unsaid",
    status = pack and "ok" or "unbound",
    important = true,
  }
end

-- Whether the alerts are armed, and where the self-test moved to. A control
-- nobody can discover is not a control, and the footer already carries the
-- config faults and the arm state - it is the wrong place to hide one.
local function alertsRow()
  return {
    label = "-- ALERTS --",
    sensor = Alerts.enabled and "on - ENTER sounds one" or "off",
    value = Alerts.count .. " fired",
    status = Alerts.enabled and "ok" or "unbound",
    important = true,
  }
end

-- The flight log is silent by design: it writes once, at landing, and says
-- nothing. That leaves no way to tell it is working without pulling the card,
-- so it reports itself here - where it writes, how many records are in the
-- file, and whether the last write landed.
local function flightLogRows()
  local where, verdict = FlightLog.status()
  if FlightLog.waiting() then
    where = "HOLDING - keep power on"
    verdict = "wait for beep"
  end
  local logRow = {
    label = "-- FLIGHT LOG --",
    sensor = where,
    value = verdict,
    status = FlightLog.lastError and "insane"
             or (FlightLog.written > 0 and "ok" or "unbound"),
    important = true,
  }

  -- The line that says whether a flight is even being detected. Without a
  -- flight there is nothing to write, and "no file appeared" reads exactly the
  -- same either way.
  local flightRow = {
    label = "  flight",
    sensor = (State.armed and ("FLYING, from " .. State.armSource)
              or ("idle, arm source " .. State.armSource))
             .. (FlightTime.timerLabel()
                 and (" -> " .. FlightTime.timerLabel()) or ""),
    -- Whichever figure is worth the cell. Until there is an estimate: the
    -- elapsed time, so the flight can be seen counting, and the 20s it has to
    -- reach to be logged. Once there is one: how long is left, which is the
    -- only number anyone wants mid-air - elapsed is on the dashboard header
    -- anyway. Both at once was the widest string on the screen.
    value = FlightTime.seconds
            and ("left " .. FlightTime.clock())
            or string.format("%d:%02d min %ds",
                             math.floor(State.flightSeconds / 60),
                             math.floor(State.flightSeconds % 60),
                             FlightLog.MIN_SECONDS),
    status = State.armed and "ok" or "unbound",
  }

  -- Only when there is something to say. Moving a row out of the log is not a
  -- fault and needs no colour, but it is a thing that happened to a pilot's
  -- data behind their back, and the one screen that reports this widget to
  -- itself is where it belongs. Naming the file is the point: the rows are
  -- still there, and nobody would guess where.
  if FlightLog.quarantined > 0 then
    return logRow, {
      label = "  unreadable",
      sensor = "moved to " .. FlightLog.QUARANTINE .. ", not deleted",
      value = string.format("%d row%s", FlightLog.quarantined,
                            FlightLog.quarantined == 1 and "" or "s"),
      status = "unbound",
    }, flightRow
  end
  return logRow, flightRow
end

-- The last flight, read back on the radio. Built from the figures FlightLog
-- kept at the landing, so it survives the next power-up of the screen but not
-- the next landing. Cached on the recap table itself: the sensor map rebuilds
-- its rows on every refresh it is open, and the recap only changes at a
-- landing.
local recapCache, recapFor = nil, nil

local function fmt(pattern, ...)
  for i = 1, select("#", ...) do
    if select(i, ...) == nil then return nil end
  end
  return string.format(pattern, ...)
end

local function recapRows()
  local r = FlightLog.recap
  if not r then return nil end
  if recapFor == r then return recapCache end

  local rows = {}
  local function line(label, sensor, value)
    if value then
      rows[#rows + 1] = { label = label, sensor = sensor, value = value,
                          status = "ok" }
    end
  end
  local secs = math.floor(tonumber(r.seconds) or 0)
  rows[1] = {
    label = "-- LAST FLIGHT --",
    sensor = "landed " .. r.clock
             .. (r.pack and ("  pack " .. math.floor(r.pack)) or ""),
    value = string.format("%d:%02d", math.floor(secs / 60), secs % 60),
    status = "ok", important = true,
  }
  local function int(x) return x and math.floor(x + 0.5) or nil end
  line("  headspeed", r.tail and "max, tail max" or "max",
       r.tail and fmt("%d / %d", int(r.rpm), int(r.tail))
              or fmt("%d rpm", int(r.rpm)))
  line("  battery", "lowest cell / pack",
       r.volts and fmt("%.2f / %.1f V", r.cell, r.volts) or fmt("%.2f V", r.cell))
  line("  current", r.avgAmps and "max / average" or "max",
       r.avgAmps and fmt("%.0f / %.0f A", r.amps, r.avgAmps)
                 or fmt("%.0f A", r.amps))
  line("  power", "max", r.watts and (r.watts >= 1000
       and string.format("%.1f kW", r.watts / 1000)
       or string.format("%d W", math.floor(r.watts + 0.5))))
  line("  ESC", "hottest", fmt("%d °C", int(r.esc)))
  line("  used", r.pct and "capacity, left at landing" or "capacity",
       r.pct and fmt("%d mAh  %d%%", int(r.mah), int(r.pct))
             or fmt("%d mAh", int(r.mah)))
  line("  BEC", "lowest", fmt("%.2f V", r.bec))
  line("  link", "worst LQ", fmt("%d", int(r.lq)))
  line("  pack IR", "per cell", fmt("%.1f mOhm", r.ir))

  recapCache, recapFor = rows, r
  return rows
end

-- The footer line: a config fault outranks everything, since a bad config
-- explains every other oddity on the screen.
local function footerNote()
  if #Config.problems > 0 then
    return "cfg: " .. Config.problems[1], true
  end
  local note = (State.armed and "ARMED" or "disarmed") .. "  " ..
               (RF2.craftName or Host.modelName())
  if #Sensors.unresolved > 0 then
    note = note .. "  (" .. #Sensors.unresolved .. " unresolved)"
  end
  return note, false
end

local function sensorMapRows()
  local sensorRows, bound = Sensors.report(), 0
  for _, r in ipairs(sensorRows) do if r.sensor then bound = bound + 1 end end

  local rows = {}
  local function add(row) if row then rows[#rows + 1] = row end end

  local rfRow, statsRow = rfToolRows()
  local logRow, flightRow = flightLogRows()
  add(rfRow); add(statsRow); add(configRow()); add(profileRow()); add(escRow())
  add(packRow()); add(alertsRow()); add(logRow); add(flightRow)
  for _, r in ipairs(recapRows() or {}) do add(r) end

  -- A role that bound to nothing has no sensor, no reading and no status worth
  -- a line of its own - only its name. There are usually ten of them, and as
  -- full rows they spend more than half the first page saying "nothing here".
  --
  -- Two things deliberately do NOT fold. An important role is left in place and
  -- drawn amber, because an unbound Governor is a warning and burying the one
  -- row that mattered in a list is how it stops being read. A role switched off
  -- in sensors.cfg is left alone too: that is a decision somebody made and may
  -- want to check, not a gap.
  local folded = {}
  for _, r in ipairs(sensorRows) do
    if r.status == "unbound" and not r.off and not r.important then
      folded[#folded + 1] = r.label
    else
      add({
        label = r.label, sensor = r.off and "off" or r.sensor, status = r.status,
        important = r.important, how = r.how and HOW[r.how] or nil,
        value = formatValue(r),
      })
    end
  end
  for _, line in ipairs(foldRows(folded)) do add(line) end

  -- The artwork summary led the list from when a missing PNG was the open
  -- problem. With both files loading it is a row saying "2 ok" above the roles,
  -- which is a row the roles needed. So it leads only when it has something to
  -- report, and otherwise heads its own detail block at the bottom.
  local summary, artHeader, detail = assetRows()
  if summary.status ~= "ok" then
    table.insert(rows, 1, summary)
    add(artHeader)
  else
    add(summary)
  end
  for _, r in ipairs(detail) do add(r) end

  -- Above everything, including the artwork: a screen that did not build the
  -- way it was written outranks anything it then managed to report.
  local degraded = screenRow()
  if degraded then table.insert(rows, 1, degraded) end

  local note, bad = footerNote()
  return rows, bound, note, bad
end

-- Exposed for tools/dump_screen.lua, so the documented sensor map is the one
-- the radio builds rather than a hand-written sample that drifts.
Widget.sensorMapRows = sensorMapRows

--------------------------------------------------------------------------
-- Lifecycle
--------------------------------------------------------------------------

-- One table per caller, reused every frame rather than built every frame.
-- Only the refresh path asks for the probe to be split from the sampling
-- pass (State.service): it is the one called again 50 ms later. Background
-- calls may come less often, and there a late sample is worth more than a
-- lighter callback.
local REFRESH_OPTS    = { hold = false, splitProbe = true }
local BACKGROUND_OPTS = { hold = false, splitProbe = false }

local function serviceOpts(widget, out)
  local opts = widget.options or {}
  State.armSwitch = opts.ArmSwitch
  State.armInvert = opts.ArmInvert == 1
  local pack = tonumber(opts.Pack) or 0
  State.pack = (pack >= 1) and math.floor(pack) or nil
  local hold = false
  if opts.HoldSwitch and opts.HoldSwitch ~= 0 then
    local v = Host.read(opts.HoldSwitch)
    if v ~= nil then
      hold = v > 0
      if opts.HoldInvert == 1 then hold = not hold end
    end
  end
  out.hold = hold
  return out
end

-- Rebuild only when the screen we should be showing actually changes.
-- Tearing down and recreating every LVGL object per frame would defeat the
-- entire point of retained mode.
local function ensureScreen(widget)
  local w, h = readZone(widget)
  if w ~= zoneW or h ~= zoneH then
    zoneW, zoneH = w, h
    built = nil          -- a resized zone needs a fresh layout
  end
  if Widget.showSensors then
    if built ~= "sensors" then
      -- It used to clear the screen and draw nothing, which is exactly what a
      -- widget looks like when it has disappeared.
      pcall(Dashboard.buildSensorMap, zoneW, zoneH)
      built = "sensors"
      drawnScreen = nil
      scroll = 0
    end
    return
  end

  -- One screen. It is built once and then only ever updated, so there is no
  -- longer a standby-to-dashboard transition to get wrong.
  if built ~= "dash" then
    -- A widget must never be able to fault the transmitter. Lua raises on
    -- memory exhaustion, and an unhandled raise from a widget is what puts
    -- EdgeTX into emergency mode - so every build is caught, and each failure
    -- steps down to something cheaper rather than propagating.
    --
    -- The rung it settles on is kept, and so is the reason the FIRST attempt
    -- gave. Three rounds went into working out why a radio was showing the
    -- wordmark, because a caught error is a silent one: the screen that comes
    -- back looks healthy apart from the missing artwork, and the message that
    -- would have named the fault was thrown away by the pcall that saved the
    -- transmitter. Keeping it costs one string and turns a guess into a
    -- reading. Only the first is kept - the later rungs fail for whatever the
    -- first did, and it is the first that says what actually went wrong.
    Widget.degraded, Widget.buildError = nil, nil
    local ok, err = pcall(Dashboard.build, zoneW, zoneH)
    if not ok then Widget.buildError = tostring(err) end
    if not ok and not Dashboard.noLogo then
      Dashboard.noLogo = true          -- retry without any bitmap
      Widget.degraded = "no-logo"
      ok = pcall(Dashboard.build, zoneW, zoneH)
    end
    if not ok and not Dashboard.noRound then
      Dashboard.noRound = true         -- then without rounded corners
      Widget.degraded = "no-round"
      ok = pcall(Dashboard.build, zoneW, zoneH)
    end
    if not ok then
      Widget.degraded = "safe-mode"
      pcall(Dashboard.buildMinimal, zoneW, zoneH)
    end
    built = "dash"
    drawnScreen = nil
  end
end

function Widget.create(zone, options)
  -- create() and update() were the two entry points still unguarded. Anything
  -- that raises here happens before a screen exists at all.
  pcall(Theme.build)
  pcall(Config.load)
  pcall(State.reloadModel)
  built = nil
  lastFullscreen = nil
  zoneW, zoneH = nil, nil
  return { zone = zone, options = options }
end

function Widget.update(widget, options)
  widget.options = options
  Widget.showSensors = (options and options.SensorMap == 1) or false
  Alerts.enabled = not (options and options.Alerts == 0)
  FlightLog.enabled = not (options and options.FlightLog == 0)
  -- 1-based CHOICE to Profiles' 0-based numbering; anything else is Auto.
  local prof = tonumber(options and options.Profile)
  Profiles.set(prof and prof >= 1 and (prof - 1) or Profiles.AUTO)
  local t = tonumber(options and options.TimeTimer) or 0
  -- EdgeTX timers are 0-based in Lua but 1-based on the settings page, so the
  -- option says "Timer 2" and we hand over index 1.
  FlightTime.timerIndex = (t >= 1 and t <= 3) and (t - 1) or nil
  FlightTime.resetTimerWrite()

  -- The alert self-test used to be an option here, edge-triggered on being
  -- switched from off to on. It is a key press on the sensor map now: EdgeTX
  -- 2.11 allows ten widget options and this widget wants eleven, so the least
  -- valuable slot paid for the pack number. A press is the better home anyway
  -- - a toggle that fires on its rising edge is a control whose position does
  -- not mean anything, and it took two bugs to get it behaving like one.
  -- There used to be a Level option here, stepping the renderer down one
  -- construct at a time. It existed only to bisect the emergency-mode reboot
  -- on hardware; the cause turned out to be XXLSIZE + BOLD selecting a font
  -- index EdgeTX has no font for (see Theme.font), so the option has done its
  -- job. The automatic ladder in ensureScreen() stays - it is the part that
  -- protects a radio nobody is standing next to.
  Dashboard.noRound = false
  Dashboard.noLogo  = false
  -- Widget.degraded and Widget.buildError are deliberately NOT cleared here.
  -- Switching the sensor map on is an option change, so it lands in this
  -- function - and that screen is where the verdict is read. Clearing it here
  -- would wipe the reason at the exact moment the pilot went looking for it,
  -- because turning the map on does not rebuild the dashboard. They are reset
  -- where they are set instead: at the top of the dashboard build.
  -- Re-probe the artwork. The ladder above is being given another go, so the
  -- cached verdict that the bitmap could not be afforded has to go with it -
  -- and this is also the one hook a pilot who just replaced a PNG can reach
  -- without rebooting.
  resetAssetProbe()
  pcall(Config.load)
  pcall(Sensors.reload, Host.modelName(), State.craftName(), State.cells())
  pcall(Alerts.reset)
  built = nil
  -- Deliberately not built here. EdgeTX gives each Lua callback 20,000 VM
  -- instructions and kills it with "CPU limit" past that
  -- (radio/src/lua/lua_widget.cpp, MAX_INSTRUCTIONS). Everything above -
  -- resetting the probes, Config.load, the sensor reload, the alert reset -
  -- plus a whole Dashboard.build measured 19,919 against the mock on a
  -- 46-sensor radio. That is 99.6% of the budget in one call, and over it on
  -- the aircraft that reported this. The ladder in ensureScreen then caught
  -- the raise and rebuilt without the bitmap, so the pilot got the wordmark
  -- instead of the logo and no other sign that anything had gone wrong.
  --
  -- Widget.refresh calls ensureScreen as well, 50 ms later, with a fresh
  -- 20,000 of its own. Leaving the build to it turns one call at the ceiling
  -- into two comfortably under it. The cost is one frame still showing the
  -- previous screen, which is the screen that was already there.
end

Widget.degraded = nil
Widget.buildError = nil

-- Whether EdgeTX has this widget in fullscreen, or nil when the radio cannot
-- say. lvgl.isFullScreen is in 2.11 and 2.12; anything older or a desktop
-- harness without it gets nil, and nil leaves the screen alone.
local function isFullscreen()
  local f = lvgl and lvgl.isFullScreen
  if type(f) ~= "function" then return nil end
  local ok, fs = pcall(f)
  if not ok then return nil end
  return fs and true or false
end

function Widget.refresh(widget, event, touchState)
  -- A screen built in fullscreen has to be rebuilt when fullscreen ends.
  -- EdgeTX calls update() on the way in, so the dashboard is rebuilt while
  -- fullscreen - and LVGL boxes built then are left clickable (EdgeTX clears
  -- the flag only for a widget that is NOT fullscreen, in
  -- lua_lvgl_widget.cpp LvglWidgetBox::build). Nothing is called on the way
  -- out, so those panels stayed on the home screen covering the widget, and
  -- because EdgeTX routes a press to the child it landed on, tap-and-hold
  -- never reached the widget and its menu never opened. Rebuilding on the
  -- change puts back panels that a finger passes straight through.
  local fs = isFullscreen()
  if fs ~= nil then
    if lastFullscreen ~= nil and fs ~= lastFullscreen then built = nil end
    lastFullscreen = fs
  end

  -- A pending rebuild gets this call to itself, and the servicing below waits
  -- for the next one 50 ms later. Splitting them is the whole point: a build
  -- costs about 13,000 VM instructions and a serviced frame about 17,000, and
  -- EdgeTX's ceiling for one callback is 20,000 (see Widget.update). Together
  -- they are half as much again as the budget, which is why a rebuild used to
  -- come back one rung down the ladder with its logo missing. Apart they are
  -- 65% and 85% of it.
  --
  -- Deferring one frame of telemetry costs nothing a pilot can see: it happens
  -- only on an option change, and the screen being serviced is the one this
  -- call is still building.
  if built == nil then
    ensureScreen(widget)
    return
  end

  local now = Host.now()
  local _, sampled = pcall(State.service, now, serviceOpts(widget, REFRESH_OPTS))
  pcall(Alerts.service, now)
  pcall(FlightTime.service, now)
  pcall(PackHealth.service, now)
  pcall(FlightTime.driveTimer)
  pcall(FlightLog.service, now)
  -- On the frames that sampled: its input moves no faster, and it is only
  -- wanted while the screen is in front, so not in background().
  if sampled == true then pcall(ZD.Arming.service, now) end
  ensureScreen(widget)

  if Widget.showSensors then
    if event == flag("EVT_VIRTUAL_NEXT", -1) then scroll = scroll + 1
    elseif event == flag("EVT_VIRTUAL_PREV", -2) then scroll = scroll - 1
    -- The alert self-test, on the page that already exists to answer "is this
    -- thing working". It proves the volume is up and the haptic is on, which
    -- are radio settings this widget cannot read - so it is the one pre-flight
    -- check that has to be a physical press rather than something inferred.
    elseif event == flag("EVT_VIRTUAL_ENTER", -3) then pcall(Alerts.selfTest) end
    -- Not in a frame that has just sampled every sensor: the two together
    -- were the heaviest callback this widget makes, about 13,000 of EdgeTX's
    -- 20,000. Sampling runs every other frame at the radio's usual 50 ms, so
    -- the list waits one frame. Not the first list, which a freshly opened map
    -- needs at once: that frame is about 12,500 and stays so. And only one
    -- frame: a radio calling refresh less often samples on every call, and a
    -- list that always gave way would never be built again.
    local due = rowCacheAt == nil or (now - rowCacheAt) >= SENSOR_MAP_REBUILD
    if due and sampled == true and rowCache ~= nil and not rowDeferred then
      rowDeferred = true
      due = false
    end
    if due then
      rowDeferred = false
      rowCacheAt = now
      local ok, rows, bound, note, bad = pcall(sensorMapRows)
      -- A failed build keeps the last good list on screen rather than blanking
      -- it: a diagnostic screen that empties itself the moment something goes
      -- wrong is the screen you needed at exactly that moment. The timestamp
      -- moves either way, so a build that keeps failing is not retried at the
      -- frame rate - which is the state the radio can least afford it in.
      if ok then rowCache = { rows, bound, note, bad } end
    end
    if rowCache then
      local clamped = Dashboard.updateSensorMap(rowCache[1], scroll, rowCache[2],
                                                 rowCache[3], rowCache[4])
      if clamped then scroll = clamped end
    end
  else
    -- Redrawn when there is something new to draw: on a frame that sampled
    -- the telemetry, the first frame of a screen, or when 100 ms have passed
    -- without either. Every reading on the screen moves only when it is
    -- sampled, every 100 ms, and refresh comes every 50 ms - so every other
    -- redraw used to recompute a screen identical to the last one, about half
    -- of what an unsampled frame costs. The 100 ms catch-all keeps the
    -- clocks, the landing band and anything else driven by time rather than
    -- by a reading no more than one frame late.
    if sampled == true or drawnScreen == nil or (now - drawnAt) >= DRAW_EVERY then
      drawnScreen, drawnAt = built, now
      pcall(Dashboard.update)
    end
  end
end

-- Telemetry is serviced here too, so session peaks and flight time are
-- recorded while another screen is in front - and, more to the point, so the
-- alerts still sound. A low cell does not stop mattering because the pilot
-- happened to be looking at the model setup page.
function Widget.background(widget)
  local now = Host.now()
  pcall(State.service, now, serviceOpts(widget, BACKGROUND_OPTS))
  pcall(Alerts.service, now)
  -- Kept running off-screen for the same reason the alerts are: the countdown
  -- has to be right when the pilot looks back, not start over.
  pcall(FlightTime.service, now)
  pcall(PackHealth.service, now)
  pcall(FlightTime.driveTimer)
  -- Logged from here too: a flight can end while the pilot is on another
  -- screen, and an unwritten flight is lost the moment the model changes.
  pcall(FlightLog.service, now)
end

Widget.options = {
  -- Auto, Rotorflight (6S and up), or OMPHOBBY OSF03 (200-size), by name.
  --
  -- This was a number, 0 to 2, on the belief that EdgeTX widget options had no
  -- list type. They do: CHOICE, in EdgeTX 2.11 (radio/src/lua/api_general.cpp),
  -- stored 1-based - the settings page writes the list index plus one
  -- (gui/colorlcd/mainview/widget_settings.cpp). Widget.update maps it back to
  -- Profiles' 0 to 2.
  --
  -- Changing the slot's type is safe on an upgrade, and safe in a known way:
  -- EdgeTX stores each option with its value type and resets one whose type no
  -- longer matches to the default (WidgetFactory::initPersistentData). A VALUE
  -- is stored signed and a CHOICE unsigned, so a radio upgrading from 1.16 comes
  -- up on Auto - never on a number read as the wrong name.
  { "Profile",    CHOICE, 1, { "Auto", "Rotorflight", "OMPHOBBY OSF03" } },
  -- Which EdgeTX timer to drive with the predicted time remaining. 0 is off;
  -- 1-3 pick a timer. Only the timer's running value is written - its name,
  -- countdown voice, minute calls and haptic stay yours, set on the timer
  -- page, and EdgeTX does the announcing in your own language.
  { "TimeTimer",  VALUE,  0, 0, 3 },
  -- EdgeTX reports a two-position switch as -1024 and +1024, and nothing in
  -- the value says which end the pilot calls "armed" - that depends on how the
  -- switch is mounted. Getting it backwards is silent and consequential in
  -- both cases: a reversed arm switch runs the flight timer on the bench and
  -- logs a flight when you switch off, and a reversed hold switch silences the
  -- alerts for the whole flight while looking exactly like a working one.
  { "ArmSwitch",  SOURCE, 0 },
  { "ArmInvert",  BOOL,   0 },
  { "HoldSwitch", SOURCE, 0 },
  { "HoldInvert", BOOL,   0 },
  { "SensorMap",  BOOL,   0 },
  { "Alerts",     BOOL,   1 },
  -- Which pack is on the aircraft, 0 when unsaid. Written to the flight log,
  -- where it is the pilot's half of a pack's identity - the model name is the
  -- other half, so pack 3 on the M7R and pack 3 on the micro are two packs.
  --
  -- Nothing about a pack reaches telemetry. Five packs were flown on one
  -- afternoon and nothing in the log could tell them apart, which makes a
  -- resistance trend an average over whichever packs happened to fly. This is
  -- the one number only the pilot can supply.
  --
  -- It sits in the slot the alert self-test used to hold, rather than on the
  -- end: EdgeTX stores widget options positionally, so appending after a
  -- removal would shift FlightLog up one and quietly read its setting out of
  -- the slot beside it. A radio upgrading from 1.5.x reads its old TestAlert
  -- 0 or 1 as pack 0 or 1, which is harmless and visible on the sensor map.
  { "Pack",       VALUE,  0, 0, 20 },
  { "FlightLog",  BOOL,   1 },
}

Widget.OPTION_LABELS = {
  ArmSwitch  = "Arm Switch (fallback)",
  HoldSwitch = "Hold Switch",
  SensorMap  = "Show Sensor Map",
  Alerts     = "Audio + Vibe Alerts",
  Pack       = "Pack Number (0 = unsaid)",
  FlightLog  = "Log Flights",
}

function Widget.translate(name)
  return Widget.OPTION_LABELS[name] or name
end

return Widget

end
