-- Layer 5d: Flight log.
--
-- One CSV line per flight, written once, at the moment the flight ends. The
-- numbers a pilot wants afterwards are all session extremes the State layer is
-- already tracking, so this owns no telemetry logic - it decides when a flight
-- counts, formats it, and gets it onto the card without losing what was there
-- before.
--
-- CSV rather than anything cleverer because it opens in a spreadsheet, appends
-- readably, and survives being edited by hand. Rotorflight's own scripts keep
-- a flights-count.csv for the same reasons.
--
-- Read-modify-write rather than append: EdgeTX's Lua io is a reduced
-- implementation and this codebase has only ever exercised "r" and "w", so
-- betting a flight record on "a" being present is a bet with no upside. Going
-- through Host.writeFile buys the atomic temp-and-rename it already does, and
-- it is what makes the record cap below possible at all.

return function(ZD)

local Host  = ZD.Host
local State = ZD.State

local FlightLog = {}
ZD.FlightLog = FlightLog

-- /LOGS/ is where EdgeTX keeps its own telemetry CSVs, so it is where a pilot
-- already looks and where a file manager already points. It also survives
-- reinstalling the widget, which the widget's own folder does not - copying a
-- new build over the top would take the flight history with it.
--
-- "SD card" is the wrong word for this and has been all along: EdgeTX presents
-- one path namespace whether the storage is a card or internal flash, and Lua
-- cannot tell the difference. It is just the radio's storage.
FlightLog.DIR      = "/LOGS/"
FlightLog.FILE     = "zeliondash.csv"

-- Where a record that is not a record goes.
--
-- The log rewrites the whole file on every flight, so a radio losing power
-- mid-rewrite leaves a row of binary fragments in the middle of it - one such
-- row has been sitting in a real log since 13 Sep, and one is enough to stop a
-- spreadsheet opening the file at all.
--
-- Dropping the row would be two lines and is the reason this went unfixed:
-- deleting a pilot's data to tidy up is not the widget's call to make, and a
-- row that looks like garbage here is still the only trace of that flight.
-- So it is MOVED rather than removed, and the move happens before the main log
-- is rewritten without it. If the quarantine file cannot be written the row
-- stays exactly where it is, corrupt log and all, because a corrupt log a
-- pilot can still recover from beats a tidy one missing a flight.
FlightLog.QUARANTINE = "zeliondash.bad.csv"

-- Where a flight goes when the log itself cannot safely be rewritten.
--
-- The log is rewritten whole on every landing from what was read out of it,
-- so a read that did not understand the file - a header a spreadsheet changed
-- on save, or a file the read had to cut short - used to mean a rewrite that
-- kept nothing: one landing turned 160 flights into one. Now the log is left
-- exactly as it was, the flight is written here instead, and the sensor map
-- says so. Nothing is ever merged back automatically; that is the pilot's call.
FlightLog.HELD = "zeliondash.held.csv"

-- A quarantine file past this size is renamed aside and a fresh one started,
-- so it never grows past what one read can hold. Renamed, never trimmed.
FlightLog.QUARANTINE_ROTATE_BYTES = 32 * 1024
FlightLog.FALLBACK = nil       -- set if /LOGS/ turns out not to be writable

-- Below this a "flight" is a spool-up test, a bench run, or a bounced start.
-- Logging those buries the real ones.
FlightLog.MIN_SECONDS = 20

-- Storage is not infinite and nobody reads the five-hundredth flight back.
-- Oldest records fall off the top; the header always survives.
FlightLog.MAX_RECORDS = 200

-- How long to wait after a landing before writing, so the pack has recovered
-- and end_cell is a RESTED voltage rather than one still climbing.
--
-- This is the one place this widget trades reliability for data, so it is
-- worth being plain about. Before this, a flight was on the card the instant
-- it ended and could not be lost. Now a radio switched off inside this window
-- loses it. Everything else that can go wrong is handled - telemetry dropping,
-- the pack being unplugged, the next flight starting - but a power switch
-- cannot be caught, and 45 seconds is chosen to be shorter than the walk back
-- to the bench rather than long enough for a pack to fully relax.
--
-- The melody below exists because of this: it is the sound of the row being
-- on the card, which is the only honest way to tell a pilot when it is safe.
FlightLog.SETTLE = Host.seconds(45)

-- Three rising notes, synthesised rather than played from a file.
--
-- EdgeTX does have system sounds, but which ones exist depends on the firmware
-- build and the installed language pack, and a confirmation that is silent on
-- somebody's radio is worse than no confirmation at all. host.lua has always
-- taken this line for the alerts - "there is no asset to install or lose" -
-- and the same reasoning applies here.
--
-- A major arpeggio, deliberately unlike anything else this widget makes: the
-- alerts are a haptic buzz and a spoken number, so there is nothing to confuse
-- this with. { frequency Hz, duration ms, pause ms }
FlightLog.MELODY = {
  { 880, 60, 10 },    -- A5
  { 1108, 60, 10 },   -- C#6
  { 1318, 110, 0 },   -- E6
}

-- And a double beep while the wait is still running, on this interval.
--
-- The box on the dashboard says how much is left, but only to somebody looking
-- at it, and the pilot in that window is walking back to the bench with the
-- radio under an arm and the screen pointing at the ground. The sound is the
-- half of the message that reaches them anyway: not finished yet, do not
-- switch off.
--
-- Two notes rather than one, because a single beep is what every other thing
-- on a radio does. One pitch, well above the alert engine's band (180-340 Hz),
-- so it cannot be heard as a warning - nothing is wrong. The three rising
-- notes above are the all-clear, and they are the only sound here that means
-- the flight is safe on the card.
FlightLog.HOLD_BEEP = Host.seconds(10)
FlightLog.HOLD_TONE = { 1568, 40, 70 }    -- G6, twice

-- Columns are only ever appended, never reordered or removed. A spreadsheet
-- someone has already built a chart on is a contract, and an existing file
-- with an older header is migrated rather than abandoned - see FlightLog.read.
FlightLog.HEADER =
  "date,time,model,seconds,max_rpm,min_cell,min_pack,max_amps," ..
  "max_esc_c,used_mah,end_pct," ..
  "start_pack,start_cell,avg_amps,min_lq,ir_mohm,pack,end_pack,end_cell," ..
  "craft,cells"

-- Every header this file has ever had, oldest first, so a log written by an
-- earlier build is widened rather than orphaned. Without this, changing the
-- header silently starts a new file and leaves the old flights in a .bak
-- nobody thinks to look for.
FlightLog.LEGACY_HEADERS = {
  "date,time,model,seconds,max_rpm,min_cell,min_pack,max_amps," ..
  "max_esc_c,used_mah,end_pct",
  "date,time,model,seconds,max_rpm,min_cell,min_pack,max_amps," ..
  "max_esc_c,used_mah,end_pct," ..
  "start_pack,start_cell,avg_amps,min_lq",
  "date,time,model,seconds,max_rpm,min_cell,min_pack,max_amps," ..
  "max_esc_c,used_mah,end_pct," ..
  "start_pack,start_cell,avg_amps,min_lq,ir_mohm",
  "date,time,model,seconds,max_rpm,min_cell,min_pack,max_amps," ..
  "max_esc_c,used_mah,end_pct," ..
  "start_pack,start_cell,avg_amps,min_lq,ir_mohm,pack",
  "date,time,model,seconds,max_rpm,min_cell,min_pack,max_amps," ..
  "max_esc_c,used_mah,end_pct," ..
  "start_pack,start_cell,avg_amps,min_lq,ir_mohm,pack,end_pack,end_cell",
  "date,time,model,seconds,max_rpm,min_cell,min_pack,max_amps," ..
  "max_esc_c,used_mah,end_pct," ..
  "start_pack,start_cell,avg_amps,min_lq,ir_mohm,pack,end_pack,end_cell,craft",
}

local function columnCount(header)
  local n = 1
  for _ in string.gmatch(header, ",") do n = n + 1 end
  return n
end

-- Pads an old record out to the current column count. The new fields are
-- genuinely unknown for a flight flown before they existed, and blank is the
-- only honest value: a zero would average into every trend built on them.
local function widen(line, from)
  local pad = columnCount(FlightLog.HEADER) - columnCount(from)
  if pad <= 0 then return line end
  return line .. string.rep(",", pad)
end

FlightLog.lastError  = nil
FlightLog.lastWrite  = nil    -- the CSV line most recently written
FlightLog.written    = 0      -- records written this session
FlightLog.skipped    = 0      -- flights too short to bother with
FlightLog.madeDir    = nil    -- whether mkdir reported the folder usable
-- How many records the file holds. nil means "not counted yet"; counting costs
-- a file read, so it is done once and then maintained by the writes.
FlightLog.inFile     = nil
-- Rows the last read refused, waiting to be moved aside. Not a count of a
-- problem so much as a count of flights whose record is unreadable.
FlightLog.rejected   = {}
FlightLog.quarantined = 0     -- moved aside this session

-- Why nothing has been written, in the pilot's terms. "No file appeared" has
-- three completely different causes and they were indistinguishable: the log
-- is off, no flight has ended yet, or the write failed. Only the last is a
-- fault, and only the last is worth chasing.
-- Records in the file, counted once and then kept up to date by the writes.
-- Reading the file is real I/O in the same loop that draws the screen, so it
-- happens on the first question and never again.
--
-- Counted with one pattern call rather than by reading the records: the first
-- sensor-map frame asks this, and splitting and checking every row of a full
-- log there was about 4,000 instructions in a frame already near EdgeTX's
-- 20,000. A count that includes an unreadable row is still the right answer to
-- "how many lines are in the file"; the quarantine sorts them at the write.
local recognisedHeader   -- defined with the reader below

function FlightLog.count()
  if FlightLog.inFile == nil then
    local text = Host.readFile(FlightLog.path())
    local n = 0
    if text and text ~= "" then
      local header = string.match(text, "^[^\r\n]*")
      if recognisedHeader(header) then
        n = select(2, string.gsub(text, "\n[^\r\n]", ""))
      end
    end
    FlightLog.inFile = n
  end
  return FlightLog.inFile
end

-- Why nothing has been written, in the pilot's terms. "No file appeared" has
-- three completely different causes and they were indistinguishable: the log
-- is off, no flight has ended yet, or the write failed. Only the last is a
-- fault, and only the last is worth chasing.
--
-- The count is the FILE's, not this session's. Session counters cannot be
-- compared with anything: the row above this one carries the flight
-- controller's own lifetime total, and "1 written" against "2 flights" told a
-- pilot nothing about whether a flight had been lost, because restarting the
-- widget resets one number and not the other. Two totals of the same thing can
-- be read against each other at a glance, which is the entire point of putting
-- them on adjacent lines.
function FlightLog.status()
  if not FlightLog.enabled then return "off", "off" end
  if FlightLog.lastError then return FlightLog.lastError, "FAILED" end
  local n = FlightLog.count()
  if n > 0 then
    return FlightLog.path(), string.format("%d in log", n)
  end
  -- Only worth saying while the log is otherwise empty. Once there are records
  -- to count, the count is the more useful answer.
  if FlightLog.skipped > 0 then
    return FlightLog.path(),
           string.format("%d too short", FlightLog.skipped)
  end
  return FlightLog.path(), "no flight yet"
end

function FlightLog.path()
  if FlightLog.FALLBACK then return FlightLog.FALLBACK end
  return FlightLog.DIR .. FlightLog.FILE
end

-- Beside the log, wherever the log ended up - including the fallback, since a
-- radio that could not write /LOGS/ cannot write a quarantine file there
-- either.
function FlightLog.quarantinePath()
  if FlightLog.FALLBACK then
    return string.gsub(FlightLog.FALLBACK, "[^/]+$", FlightLog.QUARANTINE)
  end
  return FlightLog.DIR .. FlightLog.QUARANTINE
end

-- If /LOGS/ cannot be written - a radio whose firmware lays things out
-- differently, or a folder that simply is not there - fall back to the widget's
-- own folder rather than losing the flight. Tried once, then remembered, so a
-- failing write is not retried on every landing.
local function fallBack()
  if FlightLog.FALLBACK then return end
  FlightLog.FALLBACK = Host.widgetDir() .. FlightLog.FILE
end

--------------------------------------------------------------------------
-- Formatting
--------------------------------------------------------------------------

-- A missing reading is empty, never zero. A spreadsheet column of zeroes that
-- were really "no sensor" is worse than a gap, because it averages.
--
-- Rounds before formatting an integer. Telemetry values are floats, and Lua
-- 5.3 onwards refuses "%d" for one with a fractional part - the derived
-- battery percentage comes off a sigmoid, so it is 96.37 rather than 96, and
-- the whole record was failing to format because of it.
local function num(v, fmt)
  v = tonumber(v)
  if v == nil then return "" end
  if fmt == "%d" then
    -- math.floor can still hand back a float for a value with no integer
    -- representation - an infinity, or something enormous off a glitched
    -- sensor - and Lua 5.3's "%d" refuses those. Better a blank column than a
    -- lost flight.
    local n = math.floor(v + 0.5)
    if n ~= n or n == math.huge or n == -math.huge then return "" end
    local ok, s = pcall(string.format, "%d", n)
    return ok and s or ""
  end
  local ok, s = pcall(string.format, fmt, v)
  return ok and s or ""
end

-- Each field is built independently. A record is written once, at landing, and
-- there is no second chance at it: one column that will not format must cost
-- that column and nothing else. The whole record failing to format is exactly
-- what happened on hardware, and it took the flight with it.
local function safe(fn)
  local ok, v = pcall(fn)
  if not ok or v == nil then return "" end
  return tostring(v)
end

-- Commas and quotes in a model name would otherwise shift every column after
-- it. Quoting is the CSV answer; doubling the quote is how CSV escapes one.
local function field(s)
  -- Function form throughout: EdgeTX has no string metatable, so s:gsub()
  -- raises on the radio. See Host.mkdir.
  s = string.gsub(tostring(s or ""), '"', '""')
  if string.find(s, '[,"\n]') then return '"' .. s .. '"' end
  return s
end

-- Date parts are coerced individually. getDateTime is the radio's RTC and its
-- fields have to survive being absent, floating point, or something a
-- particular firmware decided to return instead.
local function clockPart(t, key, fallback)
  local v = math.floor(tonumber(t and t[key]) or fallback)
  if v ~= v or v == math.huge or v == -math.huge then return fallback end
  return v
end

function FlightLog.record()
  local ok, dt = pcall(Host.dateTime)
  local t = (ok and type(dt) == "table") and dt or {}

  return table.concat({
    safe(function()
      return string.format("%04d-%02d-%02d", clockPart(t, "year", 1970),
                           clockPart(t, "mon", 1), clockPart(t, "day", 1))
    end),
    safe(function()
      return string.format("%02d:%02d:%02d", clockPart(t, "hour", 0),
                           clockPart(t, "min", 0), clockPart(t, "sec", 0))
    end),
    safe(function() return field(State.modelName or Host.modelName()) end),
    safe(function() return num(State.flightSeconds, "%d") end),
    safe(function() return num(State.max("headspeed"), "%d") end),
    safe(function() return num(State.min("cellVoltage"), "%.2f") end),
    safe(function() return num(State.min("packVoltage"), "%.2f") end),
    safe(function() return num(State.max("current"), "%.1f") end),
    safe(function() return num(State.max("escTemperature"), "%d") end),
    safe(function() return num(State.max("capacity"), "%d") end),
    safe(function()
      if not State.valid("batteryPercent") then return "" end
      return num(State.num("batteryPercent"), "%d")
    end),
    -- Resting voltage before the rotor turned, the mean draw, and the worst
    -- link quality. Collected now because they cannot be recovered later: a
    -- flight flown without them is a row that will always be blank, and a
    -- trend needs flights behind it before it is worth building anything on.
    safe(function() return num(State.startPackVoltage, "%.2f") end),
    safe(function() return num(State.startCellVoltage, "%.2f") end),
    safe(function() return num(State.avgCurrent(), "%.1f") end),
    safe(function() return num(State.min("linkQuality"), "%d") end),
    -- Measured, not derived from the two columns beside it. Dividing this
    -- flight's voltage sag by its peak current looks like the same number and
    -- is not: those are the extremes of the whole flight and need not have
    -- happened together. See packhealth.lua.
    safe(function() return num(ZD.PackHealth.milliohms, "%.1f") end),
    -- The pilot's half of a pack's identity; the model column is the other
    -- half. Blank when unset, never 0: a pack numbered zero and a pack nobody
    -- named are different things, and only one of them should group.
    safe(function() return num(State.pack, "%d") end),
  }, ",")
end

-- The last flight's figures, kept as numbers for the sensor map's recap
-- block. Nothing here is written anywhere: the CSV row is the record, and
-- this is the same flight read back on the radio without pulling the card.
-- It adds what the row does not carry - peak watts, the lowest BEC and the
-- fastest tail - because those are the figures a landing check asks about.
FlightLog.recap = nil

function FlightLog.recapNow()
  local ok, dt = pcall(Host.dateTime)
  local t = (ok and type(dt) == "table") and dt or {}
  return {
    clock   = string.format("%02d:%02d", clockPart(t, "hour", 0),
                            clockPart(t, "min", 0)),
    seconds = State.flightSeconds,
    pack    = State.pack,
    rpm     = State.max("headspeed"),
    tail    = State.max("tailSpeed"),
    cell    = State.min("cellVoltage"),
    volts   = State.min("packVoltage"),
    amps    = State.max("current"),
    avgAmps = State.avgCurrent(),
    watts   = State.max("power"),
    esc     = State.max("escTemperature"),
    mah     = State.max("capacity"),
    pct     = State.valid("batteryPercent") and State.num("batteryPercent")
              or nil,
    bec     = State.min("becVoltage"),
    lq      = State.min("linkQuality"),
    ir      = ZD.PackHealth and ZD.PackHealth.milliohms or nil,
  }
end

-- The rested pair, appended to a record formatted at the landing. Separate
-- from FlightLog.record because they are the only two figures on the row that
-- are not known when the flight ends: a pack straight off a hard flight reads
-- low and climbs for a minute afterwards, so these are read at the write.
local function restedTail(settled)
  -- Blank unless the pack actually rested.
  --
  -- A row written early - the pack unplugged, the next flight started - still
  -- has a last-known voltage sitting in State, taken seconds after a landing
  -- while the pack was climbing. Writing it would put a number in the column
  -- that is indistinguishable from a settled one and several hundredths below
  -- it, which is worse than an empty cell: this column exists to calibrate the
  -- reserve against a voltage, and a column that silently mixes the two units
  -- calibrates it wrong. Blank, never nearly - the same rule as the rest.
  -- The aircraft's name and its cell count.
  --
  -- The name is the RESOLVED one, not just the flight controller's: on an
  -- OSF03 there is no craft name to report, and a [cells:N] section in
  -- sensors.cfg is the only thing that can supply one. Blank when nothing
  -- anywhere names it, rather than repeating the model slot into a column that
  -- already sits beside it.
  --
  -- Cells is logged in its own right because it is the discriminator of last
  -- resort. It is what separated five aircraft in a log that had been flying
  -- them all under one model name, and it costs four characters a row.
  -- Written whenever anything names the aircraft, even when that name matches
  -- the model slot.
  --
  -- It used to be suppressed in that case, to avoid repeating the column
  -- beside it. That made blank mean two different things - "nothing named
  -- this" and "the name happens to match the slot" - and a log where an empty
  -- cell is ambiguous is a log that has to be cross-checked before it can be
  -- read. It cost nothing and it hid which aircraft flew.
  local tail = "," .. safe(function()
    return field(State.namedAircraft() or "")
  end) .. "," .. safe(function() return num(State.cells(), "%d") end)
  if not settled then return ",," .. tail end
  return "," ..
    safe(function() return num(State.restPackVoltage, "%.2f") end) .. "," ..
    safe(function() return num(State.restCellVoltage, "%.2f") end) .. tail
end

--------------------------------------------------------------------------
-- Persistence
--------------------------------------------------------------------------

local function splitLines(text)
  local out = {}
  for line in string.gmatch(tostring(text or ""), "[^\r\n]+") do
    if line ~= "" then out[#out + 1] = line end
  end
  return out
end

-- Whether a line is a record at all, as opposed to the wreckage of one.
--
-- Exactly one check, and it stays that way. A control character is the whole
-- signature of the damage this exists for: an interrupted rewrite leaves
-- fragments of the old file's bytes behind, and nothing this widget writes
-- contains a control character.
--
-- The obvious second check - the wrong number of columns - was written, and
-- two tests immediately failed on rows that are genuinely short. Columns are
-- only ever appended, so a record written by an older build is narrower than
-- today's header and is still that flight; widen() only runs when the HEADER
-- is a legacy one, which does nothing for a short row sitting under a current
-- header, and a spreadsheet that drops trailing empty fields on save produces
-- the same thing. Width says nothing about damage, and a check that quarantines
-- a real flight is worse than the corruption it was cleaning up.
local function looksLikeRecord(line)
  return string.find(line, "%c") == nil
end

-- Splits what was read into the records the log keeps and the wreckage it sets
-- aside. The rejects are held, not dropped: FlightLog.append moves them to the
-- quarantine file before it rewrites the log without them.
local function sift(lines)
  local keep = {}
  FlightLog.rejected = {}
  for _, line in ipairs(lines) do
    if looksLikeRecord(line) then
      keep[#keep + 1] = line
    else
      FlightLog.rejected[#FlightLog.rejected + 1] = line
    end
  end
  return keep
end

-- Returns the records already on the card, header excluded. A file that is
-- unreadable or has the wrong header is treated as absent rather than
-- appended to: half a flight log is more confusing than a fresh one, and the
-- previous file survives as the .bak that Host.writeFile leaves behind.
-- A header as this widget would have written it, from one a spreadsheet may
-- have touched: the UTF-8 byte-order mark Excel's "CSV UTF-8" puts in front,
-- quotes around the names, and stray spaces. None of those change what the
-- columns are, and each one on its own used to make the whole log unreadable.
local function normaliseHeader(h)
  h = tostring(h or "")
  h = string.gsub(h, "^\239\187\191", "")
  h = string.gsub(h, '"', "")
  h = string.gsub(h, "%s*,%s*", ",")
  return (string.gsub(h, "^%s*(.-)%s*$", "%1"))
end

-- Which header a first line is, after normalising: the current one, a legacy
-- one (returned so the rows can be widened), or nil for neither.
recognisedHeader = function(line)
  local h = normaliseHeader(line)
  if h == FlightLog.HEADER then return FlightLog.HEADER end
  for _, old in ipairs(FlightLog.LEGACY_HEADERS) do
    if h == old then return old end
  end
  return nil
end
FlightLog.recognisedHeader = recognisedHeader

-- Why the last read could not be trusted to rewrite from, or nil. Set by
-- FlightLog.read; FlightLog.append refuses to rewrite while it is set.
FlightLog.unreadable = nil

-- Returns the records already on the card, header excluded.
--
-- A file that is missing or empty is a fresh log. A file this cannot read -
-- a header it does not recognise, or one too big to read whole - returns no
-- records AND sets FlightLog.unreadable, and nothing may be written over it.
-- Treating it as absent is what this used to do, and the next landing then
-- replaced every flight in the file with one.
function FlightLog.read(path)
  FlightLog.unreadable = nil
  local text, truncated = Host.readFile(path or FlightLog.path())
  if not text then return {} end
  if truncated then
    FlightLog.unreadable = "too big to read whole"
    return {}
  end
  local lines = splitLines(text)
  if #lines == 0 then return {} end

  local header = recognisedHeader(table.remove(lines, 1))
  if header == FlightLog.HEADER then return sift(lines) end
  if header then
    for i = 1, #lines do lines[i] = widen(lines[i], header) end
    return sift(lines)
  end

  FlightLog.unreadable = "header not recognised"
  return {}
end

-- Moves the rows the last read refused into the quarantine file, appending to
-- whatever is already there. Returns whether they are safely elsewhere.
--
-- The note at the top is for whoever opens this file wondering what it is, and
-- it is written once. Nothing here is ever trimmed: these rows only appear
-- when a write was interrupted, so the file growing at all is news, and
-- capping it would mean deleting the very thing this exists to preserve.
local QUARANTINE_NOTE =
  "# ZelionDash: rows moved out of " .. FlightLog.FILE .. " because they " ..
  "were not readable as records. Nothing here has been deleted."

-- Renames a full quarantine file to the first free zeliondash.bad.N.csv, so
-- the next flush starts a new one. Returns whether the old one is out of the
-- way; if it is not, the caller appends to it as before.
local function rotateQuarantine(path)
  local stem = string.gsub(path, "%.csv$", "")
  for n = 1, 99 do
    local aside = stem .. "." .. n .. ".csv"
    if not Host.exists(aside) then
      return Host.rename(path, aside)
    end
  end
  return false
end

local function flushQuarantine()
  if #FlightLog.rejected == 0 then return true end
  local parts = {}
  local path = FlightLog.quarantinePath()
  local existing, truncated = Host.readFile(path)
  if existing and (truncated or #existing >= FlightLog.QUARANTINE_ROTATE_BYTES)
     and rotateQuarantine(path) then
    existing = nil
  elseif truncated then
    -- Too big to read whole and could not be moved aside: writing it back
    -- would cut it short. The rejects stay in the log instead.
    return false
  end
  if existing and existing ~= "" then
    parts[#parts + 1] = (string.gsub(existing, "%s+$", ""))
  else
    parts[#parts + 1] = QUARANTINE_NOTE
  end
  for _, bad in ipairs(FlightLog.rejected) do parts[#parts + 1] = bad end

  if not Host.writeFile(FlightLog.quarantinePath(),
                        table.concat(parts, "\n") .. "\n") then
    return false
  end
  FlightLog.quarantined = FlightLog.quarantined + #FlightLog.rejected
  FlightLog.rejected = {}
  return true
end

-- The log as it should be written, with the wreckage taken out - but only once
-- the wreckage is somewhere else. A failed quarantine write puts every refused
-- row straight back, so the rewrite preserves the file it found rather than
-- quietly finishing the job the power cut started.
local function keptRecords()
  local records = FlightLog.read()
  if FlightLog.unreadable then return records end
  if not flushQuarantine() then
    for i = #FlightLog.rejected, 1, -1 do
      table.insert(records, 1, FlightLog.rejected[i])
    end
  end
  return records
end

--------------------------------------------------------------------------
-- The same pack's last reading, and today's other packs
--------------------------------------------------------------------------

-- Date, model, start voltages, avg_amps, ir_mohm, pack, craft and cells out of one row,
-- in two pattern matches rather than a split. This runs against up to
-- MAX_RECORDS rows, and EdgeTX counts VM instructions, not C work: a per-field
-- loop is twenty-odd instructions a column, where a match is a call.
local HEAD_PATTERN = "^([^,]*),[^,]*,([^,]*)," .. string.rep("[^,]*,", 8) ..
                     "([^,]*),([^,]*),([^,]*),[^,]*,([^,]*),([^,]*)(.*)$"
local TAIL_PATTERN = "^,[^,]*,[^,]*,([^,]*),?([^,]*)"

-- The pack's cell count, from the resting voltages taken at arm when they are
-- there, and from the cells column only when they are not. The arm-time ratio
-- is the more trustworthy of the two: the cells column is read at the write,
-- and one real row logged 9 for a 12S pack because the flight controller
-- re-counted around the unplug.
local function rowCells(startPack, startCell, cells)
  local p, c = tonumber(startPack), tonumber(startCell)
  if p and c and c > 2 then return math.floor(p / c + 0.5) end
  return tonumber(cells)
end

local function irFields(line)
  -- A quoted field may hold a comma, and then every position after it is
  -- wrong. No pattern can follow that, so the row is passed over rather than
  -- misread: a missing comparison is honest, a comparison against the wrong
  -- column is not.
  if string.find(line, '"', 1, true) then return nil end
  local date, model, sp, sc, avg, ir, pack, rest =
    string.match(line, HEAD_PATTERN)
  if not model then return nil end
  local craft, cells = string.match(rest, TAIL_PATTERN)
  return model, ir, pack, craft or "", rowCells(sp, sc, cells), date, avg
end

-- What a row has to match, taken from the row being written. nil when the
-- flight has no pack number, which leaves nothing to compare.
local function irKey(line)
  local model, ir, pack, craft, cells, date, avg = irFields(line)
  pack = tonumber(pack)
  if not model or pack == nil then return nil end
  avg = tonumber(avg)
  if avg and avg <= 0 then avg = nil end
  -- The model is the third column, so in any row it sits between commas. The
  -- date is the first, so a row from the same day starts with it.
  return { model = model, pack = pack, craft = craft, cells = cells,
           ir = tonumber(ir), avg = avg, slot = "," .. model .. ",",
           day = date and (date .. ",") or nil }
end

-- Whether a row's aircraft is the key's: the model slot, and then the name
-- when both rows have one, or a cell count known on both and equal when
-- either does not. See FlightLog.previousIr.
local function sameCraft(key, m, c, n)
  return m == key.model
         and (n == nil or key.cells == nil or n == key.cells)
         and ((c ~= "" and c == key.craft)
              or ((c == "" or key.craft == "") and n ~= nil
                  and key.cells ~= nil))
end

-- Whether a pack is reading higher than it used to.
--
-- Only against the same pack's own earlier flights, never a fixed line: a
-- figure that means a tired pack on one aircraft is a fresh one on another,
-- and no pack in the log has failed yet to say where a line would go.
--
-- Only against flights that were no harder than this one. A gentle flight
-- reads higher on the same pack - pack 3 of the maintainer's M7R read 1.2 on
-- every flight averaging 40 A or more and 1.4 to 2.0 on ones around 25 A - so
-- a gentle hop held against a history of hard ones would cry wolf. An earlier
-- flight counts when its average current was at most RISE_AMPS_BAND times
-- this one's.
--
-- The last RISE_FLIGHTS such readings, at least RISE_MIN_FLIGHTS of them, and
-- this one at RISE_RATIO times their median or more. Run over the whole log
-- as it stood on 12 Nov 2026 it fires once in 75 readings: the M2 V3 pack
-- that went from 8.2 and 7.2 to 14.0.
FlightLog.RISE_RATIO       = 1.3
FlightLog.RISE_AMPS_BAND   = 1.2
FlightLog.RISE_MIN_FLIGHTS = 2
FlightLog.RISE_FLIGHTS     = 6

local function median(list)
  local s = {}
  for i = 1, #list do s[i] = list[i] end
  table.sort(s)
  local n = #s
  if n % 2 == 1 then return s[(n + 1) / 2] end
  return (s[n / 2] + s[n / 2 + 1]) / 2
end

local function risingFrom(key, like)
  if not key.ir or #like < FlightLog.RISE_MIN_FLIGHTS then return false end
  return key.ir >= median(like) * FlightLog.RISE_RATIO
end

-- Searches records[from] down to records[to] for the same pack, filling
-- `acc.prev` with the newest earlier reading and `acc.like` with the earlier
-- readings from flights no harder than this one, newest first. Returns true
-- once it has all it needs, false while the search may still go on below
-- `to`. The plain find throws out every other model slot in one C call before
-- the patterns run.
local function scanPack(records, key, acc, from, to)
  local like, band = acc.like, key.avg and key.avg * FlightLog.RISE_AMPS_BAND
  local wantLike = band ~= nil and key.ir ~= nil
  for k = from, to, -1 do
    local rec = records[k]
    if string.find(rec, key.slot, 1, true) then
      local m, ir, p, c, n, _, avg = irFields(rec)
      if tonumber(p) == key.pack and sameCraft(key, m, c, n) then
        ir = tonumber(ir)
        if ir then
          if acc.prev == nil then acc.prev = ir end
          avg = tonumber(avg)
          if wantLike and avg and avg > 0 and avg <= band then
            like[#like + 1] = ir
          end
          if not wantLike or #like >= FlightLog.RISE_FLIGHTS then
            return true
          end
        end
      end
    end
  end
  return false
end

-- Collects today's readings for the key's aircraft from records[from] down to
-- records[to] into `seen`, one per pack number, the newest winning. Returns
-- false once it has passed the first row from another day, true while today
-- may still go on below `to`.
--
-- Today is the run of rows at the end of the log that share this row's date.
-- The widget only ever appends, so the first row with another date is where
-- today began, and nothing older is read.
local function scanToday(records, key, seen, from, to)
  local day, len = key.day, #key.day
  for k = from, to, -1 do
    local rec = records[k]
    if string.sub(rec, 1, len) ~= day then return false end
    if string.find(rec, key.slot, 1, true) then
      local m, ir, p, c, n = irFields(rec)
      p, ir = tonumber(p), tonumber(ir)
      if p and ir and seen[p] == nil and sameCraft(key, m, c, n) then
        seen[p] = ir
      end
    end
  end
  return true
end

-- Where this pack sits among the packs flown on the same aircraft today:
-- its place counting down from the highest resistance, and how many packs
-- were compared. 1 is the highest. Packs that tie share a place.
local function placeOf(key, seen)
  local place, of = 1, 0
  for _, ir in pairs(seen) do
    of = of + 1
    if ir > key.ir then place = place + 1 end
  end
  return place, of
end

-- Whether a row can be placed among today's at all: it needs a pack number,
-- its own reading, and a date the clock actually set. A radio with no clock
-- writes 1970 on every row, and every flight it ever logged would be "today".
local function rankable(key)
  return key ~= nil and key.ir ~= nil and key.day ~= nil
         and string.sub(key.day, 1, 4) ~= "1970"
end

-- The place of the row being written among today's flights on the same
-- aircraft, and how many packs that is - or nil when it cannot be placed.
-- `before` is how many records to search, newest first; the row itself is
-- past the end of it. A pack flown twice today counts once, as its latest.
function FlightLog.todayRank(records, line, before)
  local key = irKey(line)
  if not rankable(key) then return nil end
  local seen = { [key.pack] = key.ir }
  scanToday(records, key, seen, before or #records, 1)
  return placeOf(key, seen)
end

-- The ir_mohm of the most recent earlier row flown on the same pack, or nil.
--
-- "The same pack" is the model slot, the pack number, AND the aircraft. The
-- pack number alone is the pilot's label and every aircraft has a pack 1; the
-- model slot alone has carried five aircraft in one real log.
--
-- The aircraft is its name when both rows have one. Rows from before the
-- craft column - and rows where nothing named the aircraft - have it blank,
-- and then the cell count has to stand in for it: known on both rows, and the
-- same. A name is not required on both sides because that rule found no
-- comparison at all for five M4 Max packs whose earlier flights predate it.
-- A count that cannot be known on both sides is no match - a missing
-- comparison costs a number on screen, a wrong one costs a pack.
--
-- `before` is how many records to search, newest first; the row being written
-- is past the end of it.
function FlightLog.previousIr(records, line, before)
  local key = irKey(line)
  if not key then return nil end
  local acc = { like = {} }
  scanPack(records, key, acc, before or #records, 1)
  return acc.prev
end

-- Whether the row being written reads higher than the same pack's earlier
-- flights that were no harder - see FlightLog.RISE_RATIO. Never nil.
function FlightLog.rising(records, line, before)
  local key = irKey(line)
  if not key then return false end
  local acc = { like = {} }
  scanPack(records, key, acc, before or #records, 1)
  return risingFrom(key, acc.like)
end

-- A comparison waiting to be made: the records the write just rewrote, what
-- to match, and how far down them the search has got.
--
-- Done a slice at a time, in callbacks of its own. A full log from one model
-- slot parses every row, and measured on the desktop that was about 14,000
-- instructions for 200 rows - most of EdgeTX's 20,000 for one callback, on
-- top of a frame that already costs four. Forty rows a call keeps it to a
-- few thousand, and the answer is on screen a quarter of a second later.
FlightLog.IR_ROWS_PER_CALL = 40
local irLookup = nil
local holdFlight

local function lookUpIr()
  local job = irLookup
  local landed = ZD.PackHealth and ZD.PackHealth.landed
  if not landed or landed.prev ~= nil or not job.key then
    irLookup = nil
    if landed and landed.prev == nil then landed.prev = false end
    return
  end
  -- Today's packs first, in slices of their own. Usually a handful of rows,
  -- but a day of hops on a micro is not, and the slice is what the budget is
  -- counted in. The place is filled in before the last reading, because the
  -- screen redraws when `prev` arrives and has to find both there.
  if job.seen then
    local stop = math.max(1, job.t - FlightLog.IR_ROWS_PER_CALL + 1)
    local ok, more = pcall(scanToday, job.records, job.key, job.seen,
                           job.t, stop)
    if ok and more and stop > 1 then
      job.t = stop - 1
      return
    end
    if ok then landed.place, landed.of = placeOf(job.key, job.seen) end
    job.seen = nil
    return
  end
  local stop = math.max(1, job.k - FlightLog.IR_ROWS_PER_CALL + 1)
  -- Its own pcall: nothing about a comparison is worth a flight record, or
  -- the frame it runs in. The rising flag is set before the last reading for
  -- the same reason the place is: `prev` arriving is what redraws the line.
  local ok, done = pcall(scanPack, job.records, job.key, job.acc, job.k, stop)
  if not ok or done or stop == 1 then
    irLookup = nil
    if ok then landed.rising = risingFrom(job.key, job.acc.like) end
    landed.prev = (ok and job.acc.prev) or false
    return
  end
  job.k = stop - 1
end

function FlightLog.heldPath()
  return string.gsub(FlightLog.path(), "[^/]+$", FlightLog.HELD)
end

-- The log could not be read safely, so it is left untouched and the flight is
-- appended to the held file beside it instead. Returns whether the flight is
-- on the card; either way lastError says why the log itself was not written,
-- because a pilot needs to fix that file before the next landing.
holdFlight = function(line, why)
  local reason = FlightLog.unreadable
  local held = FlightLog.heldPath()
  local records = FlightLog.read(held)
  local ok = false
  if not FlightLog.unreadable then
    records[#records + 1] = line
    ok = Host.writeFile(held, FlightLog.HEADER .. "\n" ..
                        table.concat(records, "\n") .. "\n", true)
  end
  FlightLog.unreadable = reason
  -- Nothing to compare against: the history is in a file this could not read.
  irLookup = { key = nil }
  if ok then
    FlightLog.lastWrite = line
    FlightLog.written = FlightLog.written + 1
    FlightLog.lastError = "log " .. why .. " - flight kept in " .. FlightLog.HELD
  else
    FlightLog.lastError = "log " .. why .. " - flight NOT saved"
  end
  return ok
end

function FlightLog.append(line)
  -- The folder first, before anything opens a file inside it. /LOGS/ is only
  -- there if the radio has logged telemetry before, and reading a path inside
  -- a folder that does not exist is not a quiet nil on this firmware - it
  -- raises. Doing the mkdir between the read and the write, which is where it
  -- used to sit, meant the read went first and took the flight with it.
  FlightLog.madeDir = Host.mkdir(FlightLog.DIR)

  local records = keptRecords()
  if FlightLog.unreadable then return holdFlight(line, FlightLog.unreadable) end
  records[#records + 1] = line
  while #records > FlightLog.MAX_RECORDS do table.remove(records, 1) end
  local body = FlightLog.HEADER .. "\n" .. table.concat(records, "\n") .. "\n"

  local ok = Host.writeFile(FlightLog.path(), body, true)
  if not ok and not FlightLog.FALLBACK then
    fallBack()
    -- Re-read: the fallback location may already hold a history of its own.
    records = keptRecords()
    if FlightLog.unreadable then return holdFlight(line, FlightLog.unreadable) end
    records[#records + 1] = line
    while #records > FlightLog.MAX_RECORDS do table.remove(records, 1) end
    body = FlightLog.HEADER .. "\n" .. table.concat(records, "\n") .. "\n"
    ok = Host.writeFile(FlightLog.path(), body, true)
  end

  if ok then
    FlightLog.lastWrite = line
    FlightLog.written = FlightLog.written + 1
    -- Already known, and known exactly - no second read to find it out.
    FlightLog.inFile = #records
    FlightLog.lastError = nil
    -- The records are already in memory for the rewrite, so this is the one
    -- moment the comparison costs no file read. It is held for the NEXT
    -- service rather than done here: walking a full log is several thousand
    -- instructions, and the write's own callback is the last place to spend
    -- them (see FlightLog.service).
    local okKey, key = pcall(irKey, line)
    key = okKey and key or nil
    irLookup = { records = records, key = key, k = #records - 1,
                 t = #records - 1, acc = { like = {} },
                 seen = rankable(key) and { [key.pack] = key.ir } or nil }
  else
    FlightLog.lastError = "write failed: " .. FlightLog.path()
  end
  return ok
end

--------------------------------------------------------------------------
-- Service
--------------------------------------------------------------------------

FlightLog.enabled = true

-- A flight waiting out its settle window: the row as it was at the landing,
-- and when that landing happened.
local pending, pendingSince, nextBeep = nil, nil, nil

FlightLog.pending = false     -- shown on the sensor map

local function chime()
  for _, note in ipairs(FlightLog.MELODY) do
    Host.playTone(note[1], note[2], note[3], Host.PLAY_NOW)
  end
end

-- The waiting sound. Two notes of the same pitch, the pause on the first one
-- separating them, which is what makes it a double beep rather than one long
-- one.
local function holdBeep()
  local t = FlightLog.HOLD_TONE
  Host.playTone(t[1], t[2], t[3], Host.PLAY_NOW)
  Host.playTone(t[1], t[2], 0, Host.PLAY_NOW)
end

-- Whole seconds left on the settle window, or nil when nothing is held.
--
-- Rounded UP, deliberately. A window with four tenths of a second left is
-- still a window the radio must not be switched off in, and a countdown that
-- shows 0 while the row is still in the widget's hands is the one reading this
-- box exists to prevent.
function FlightLog.holdRemaining(now)
  if not pending then return nil end
  local left = FlightLog.SETTLE - ((now or Host.now()) - pendingSince)
  -- Floored at one second as well, for the pass where the window has expired
  -- and the write has not run yet - the service order within a frame is not
  -- this function's to know, and "0s, still holding your flight" is the one
  -- reading the box exists to prevent.
  if left <= 0 then return 1 end
  return math.ceil(left / Host.TICKS_PER_SECOND)
end

-- Whether the pack is still talking. A row held for its rested voltage is
-- pointless once there is nothing left to read it from, and holding it any
-- longer only risks losing the flight.
local function telemetryGone()
  return not (State.valid("packVoltage") or State.valid("cellVoltage"))
end

-- Called every service pass. Until State latches a disarm this does nothing at
-- all, so the card is touched exactly once per flight rather than on a timer -
-- file I/O runs in the same loop that draws the screen.
function FlightLog.service(now)
  now = now or Host.now()

  -- The previous write's comparison, in callbacks of its own, and only that:
  -- nothing else this service does is urgent enough to share one with it. A
  -- landing that arrives meanwhile is latched in State and waits its turn.
  if irLookup then
    lookUpIr()
    return false
  end

  if State.disarmPending then
    local seconds = State.flightSeconds

    -- Consume it either way. A flight too short to log is still a flight that
    -- has ended, and leaving the latch set would write it at the next disarm.
    State.consumeDisarm()

    if not FlightLog.enabled then return false end
    if seconds < FlightLog.MIN_SECONDS then
      FlightLog.skipped = FlightLog.skipped + 1
      return false
    end

    -- Formatted NOW, at the landing, even though it will not be written for
    -- another three quarters of a minute.
    --
    -- Every figure on the row is a session extreme, and State resets those the
    -- moment the next flight arms. Holding the row unformatted and reading
    -- State at the write would mean a pilot who relit inside the window logged
    -- the new flight's numbers under the old flight's timestamp - or, worse,
    -- a row of blanks. So the wait costs the rested pair and nothing else.
    FlightLog.lastError = "interrupted before the write"
    local ok, line = pcall(FlightLog.record)
    if not ok then
      FlightLog.lastError = "fmt: " .. tostring(line)
      return false
    end
    pending, pendingSince = line, now
    nextBeep = now + FlightLog.HOLD_BEEP
    -- The recap the sensor map shows until the next flight lands. Taken here
    -- for the same reason as the row: the extremes are gone at the next arm.
    -- A failure costs the recap and never the row, which is already safe.
    local okRecap, recap = pcall(FlightLog.recapNow)
    FlightLog.recap = okRecap and recap or nil
    FlightLog.pending = true
    return false
  end

  if not pending then return false end

  -- Write early rather than lose it. Re-arming is the case that matters: the
  -- pack is under load again, so no rested reading is coming, and the flight
  -- must be on the card before the one now starting can end.
  local settled = (now - pendingSince) >= FlightLog.SETTLE
  if not settled and not State.armed and not telemetryGone() then
    -- Still waiting. Say so on the interval, and only on the interval: this
    -- runs every service pass, which is twenty times a second.
    if nextBeep and now >= nextBeep then
      nextBeep = now + FlightLog.HOLD_BEEP
      holdBeep()
    end
    return false
  end

  local line = pending .. restedTail(settled)
  pending, pendingSince, nextBeep = nil, nil, nil
  FlightLog.pending = false

  -- Marked before the attempt, cleared on success. Every silent failure so far
  -- has been a throw from somewhere nobody had enumerated, and the status line
  -- read "no flight yet" - the same thing it says when the heli never left the
  -- ground. Claiming the failure up front means an unknown one still shows up:
  -- whatever goes wrong from here, it cannot go wrong quietly.
  FlightLog.lastError = "interrupted before the write"

  local ok, wrote = pcall(FlightLog.append, line)
  if not ok then
    -- append raising was the one path that reported nothing at all. It is how
    -- a real 27-second flight vanished with the log still saying "no flight
    -- yet", and it is the reason for the marker above.
    FlightLog.lastError = "write: " .. tostring(wrote)
    return false
  end
  -- Only on a real write. The chime means "this flight is on the card, the
  -- radio can go off now" - it is the answer to the window this defers into,
  -- and saying it for a write that failed would be worse than silence.
  if wrote == true then chime() end
  return wrote == true
end

-- A landing that has not reached the card yet. Nothing else knows the widget
-- is holding a row, and a pilot who switches off during the wait loses it.
function FlightLog.waiting()
  return FlightLog.pending == true
end

function FlightLog.reset()
  irLookup = nil
  pending, pendingSince, nextBeep = nil, nil, nil
  FlightLog.pending = false
  FlightLog.written, FlightLog.skipped = 0, 0
  FlightLog.lastWrite, FlightLog.lastError = nil, nil
  FlightLog.recap = nil
  FlightLog.FALLBACK = nil
  -- The path can move with the fallback, so the count belongs to the old one.
  FlightLog.inFile = nil
  FlightLog.rejected, FlightLog.quarantined = {}, 0
  FlightLog.unreadable = nil
end

return FlightLog

end
