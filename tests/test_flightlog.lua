-- Flight log: what gets written, when, and what survives a bad card.
--
-- The record is written once, at the moment a flight ends, and the file it
-- goes into is the only durable thing this widget produces. Most of these test
-- that it does not lose what was already there.

return function(H, Mock, Loader)

local PATH = "/LOGS/zeliondash.csv"

-- Derived from the header rather than written down. Every column added to this
-- log used to mean hunting the hard-coded widths in here and bumping them,
-- which is a test that fails for the one reason that is never interesting.
local function columns(ZD)
  local n = 1
  for _ in ZD.FlightLog.HEADER:gmatch(",") do n = n + 1 end
  return n
end

local function fresh(setup, atomic)
  Mock.reset()
  Mock.removeRf2()
  Mock.state.dateTime = { year = 2026, mon = 8, day = 5,
                          hour = 14, min = 32, sec = 9 }
  Mock.state.modelName = "GOBLIN 700"
  if setup then setup() end
  Mock.install()
  -- After install and before the load: Host takes its rename at load time.
  if atomic then Mock.enableAtomicWrites() end
  local ZD = Loader.load()
  ZD.State.reloadModel()
  ZD.FlightLog.reset()
  return ZD
end

local function run(ZD, seconds)
  for _ = 1, math.floor(seconds * 10) do
    Mock.advanceSeconds(0.1)
    ZD.State.service(Mock.state.time)
    ZD.FlightLog.service()
  end
end

-- Spool up, hold for `seconds`, land, and wait out the settle window. The
-- rotor is what marks a flight when the flight controller publishes no ARM
-- flags.
--
-- The wait is not padding. The row is formatted at the landing but held back
-- until the pack has recovered, so end_cell is a rested voltage rather than one
-- still climbing - nothing reaches the card until then. Derived from the
-- constant so that tuning the window does not mean editing every test here.
local function settleSeconds(ZD)
  return ZD.FlightLog.SETTLE / 100 + 2
end

local function land(ZD)
  Mock.setSensor("Hspd", 0)
  run(ZD, 8)                      -- the disarm itself needs a moment to latch
  run(ZD, settleSeconds(ZD))
end

local function flight(ZD, seconds)
  Mock.setSensor("Hspd", 1850)
  run(ZD, seconds)
  land(ZD)
end

local function loaded()
  Mock.addSensor("Hspd", 18, 0)
  Mock.addSensor("Vcel", 1, 3.95)
  Mock.addSensor("Vbat", 1, 47.4)
  Mock.addSensor("Curr", 2, 5)
  Mock.addSensor("Tesc", 11, 30)
  Mock.addSensor("Capa", 14, 0)
end

local function lines()
  local text = Mock.state.files[PATH]
  local out = {}
  for l in tostring(text or ""):gmatch("[^\r\n]+") do out[#out + 1] = l end
  return out
end

H.group("flightlog: writing a flight")

H.test("a flight becomes one line, with a header above it", function()
  local ZD = fresh(loaded)
  flight(ZD, 40)
  local l = lines()
  H.eq(#l, 2, "header plus one record")
  H.eq(l[1], ZD.FlightLog.HEADER)
  H.truthy(string.find(l[2], "2026-08-05", 1, true), "dated from the radio clock")
  H.truthy(string.find(l[2], "GOBLIN 700", 1, true), "and named")
end)

H.test("records the flight's peaks, not the day's", function()
  local ZD = fresh(loaded)
  Mock.setSensor("Hspd", 1850)
  run(ZD, 10)
  Mock.setSensor("Hspd", 2150); run(ZD, 2)
  Mock.setSensor("Vcel", 3.51);  run(ZD, 2)
  Mock.setSensor("Curr", 96);    run(ZD, 2)
  Mock.setSensor("Tesc", 74);    run(ZD, 2)
  Mock.setSensor("Hspd", 1850); run(ZD, 15)
  land(ZD)

  local rec = lines()[2]
  H.truthy(string.find(rec, "2150", 1, true), "max headspeed")
  H.truthy(string.find(rec, "3.51", 1, true), "min cell")
  H.truthy(string.find(rec, "96.0", 1, true), "max current")
  H.truthy(string.find(rec, "74", 1, true),   "max ESC temp")
end)

H.test("a missing reading is blank, never zero", function()
  -- A spreadsheet column of zeroes that were really "no sensor" is worse than
  -- a gap, because it averages.
  local ZD = fresh(function() Mock.addSensor("Hspd", 18, 0) end)
  flight(ZD, 40)
  local rec = lines()[2]
  local fields = {}
  for f in (rec .. ","):gmatch("([^,]*),") do fields[#fields + 1] = f end
  H.eq(fields[6], "", "no cell sensor, so no cell figure")
  H.eq(fields[9], "", "no ESC temp either")
  H.truthy(tonumber(fields[5]) > 0, "but the headspeed it did have is there")
end)

H.test("the count keeps up with the file after a landing", function()
  -- The count is cached, because counting it is a file read in the same loop
  -- that draws the screen. A cache that is not maintained by the writes is
  -- worse than no cache: the row sits there showing yesterday's total, which
  -- is precisely the "did I lose a flight?" question it exists to answer.
  local ZD = fresh(loaded)
  local _, before = ZD.FlightLog.status()      -- asks, and so caches
  H.eq(before, "no flight yet")

  flight(ZD, 40)
  local _, after = ZD.FlightLog.status()
  H.eq(after, "1 in log", "the landing must move the count")

  flight(ZD, 40)
  local _, again = ZD.FlightLog.status()
  H.eq(again, "2 in log")
  H.eq(#lines(), 3, "and the file really does hold both")
end)

H.test("the count is the file's, not this session's", function()
  -- Records already on the card from previous sessions count. This is the
  -- whole difference: it can be read against the flight controller's own
  -- lifetime total on the row above, and a session counter cannot.
  local ZD = fresh(loaded)
  -- Written after load so the header is this build's, taken from the module
  -- itself: a hard-coded copy here would go stale on the next column and
  -- quietly start testing the migration path instead of this.
  Mock.writeFile(PATH, ZD.FlightLog.HEADER .. "\n"
                 .. "2026-01-01,09:00,OLD,300" .. string.rep(",", 11) .. "\n")
  ZD.FlightLog.reset()
  local _, verdict = ZD.FlightLog.status()
  H.eq(verdict, "1 in log", "before this session has flown anything")

  flight(ZD, 40)
  local _, after = ZD.FlightLog.status()
  H.eq(after, "2 in log", "and the new flight adds to it")
  H.eq(ZD.FlightLog.written, 1, "though only one was written this session")
end)

H.test("flights accumulate", function()
  local ZD = fresh(loaded)
  flight(ZD, 40)
  flight(ZD, 40)
  flight(ZD, 40)
  H.eq(#lines(), 4, "header plus three")
  H.eq(ZD.FlightLog.written, 3)
end)

H.group("flightlog: staying quiet")

H.test("a spool-up test is not a flight", function()
  local ZD = fresh(loaded)
  flight(ZD, 8)
  H.eq(#lines(), 0, "nothing written at all")
  H.eq(ZD.FlightLog.skipped, 1)
end)

H.test("a short flight does not get written at the next landing", function()
  -- The latch has to be consumed either way, or the short flight reappears
  -- attached to the next one.
  local ZD = fresh(loaded)
  flight(ZD, 8)
  flight(ZD, 40)
  H.eq(#lines(), 2, "one header, one real flight")
end)

H.test("the card is touched once per flight, not on a timer", function()
  local ZD = fresh(loaded)
  Mock.setSensor("Hspd", 1850)
  run(ZD, 60)
  H.eq(#lines(), 0, "nothing yet - the flight has not ended")
  local writes = Mock.state.writes or 0
  land(ZD)
  H.eq(#lines(), 2)
  H.truthy((Mock.state.writes or 0) - writes <= 3,
           "one record, not one per service pass")
end)

H.test("switching it off stops the writing but not the flying", function()
  local ZD = fresh(loaded)
  ZD.FlightLog.enabled = false
  flight(ZD, 40)
  H.eq(#lines(), 0)
  H.falsy(ZD.State.disarmPending, "the latch is still consumed")
end)

H.group("flightlog: not losing the file")

H.test("existing records survive a new one", function()
  local ZD = fresh(loaded)
  Mock.state.files[PATH] = ZD.FlightLog.HEADER ..
    "\n2026-08-01,10:00:00,GOBLIN 700,300,2100,3.60,44.0,90.0,70,1800,22\n"
  flight(ZD, 40)
  local l = lines()
  H.eq(#l, 3)
  H.truthy(string.find(l[2], "2026-08-01", 1, true), "the old one is still there")
  H.truthy(string.find(l[3], "2026-08-05", 1, true), "with the new one under it")
end)

H.test("oldest records fall off rather than growing forever", function()
  local ZD = fresh(loaded)
  ZD.FlightLog.MAX_RECORDS = 3
  for i = 1, 5 do flight(ZD, 40) end
  H.eq(#lines(), 4, "header plus the cap")
  ZD.FlightLog.MAX_RECORDS = 200
end)

H.test("a file with a foreign header is left alone, and the flight is held", function()
  -- This used to "start over": the next landing replaced the whole file with
  -- one row, and the .bak that was supposed to keep the old one was deleted as
  -- soon as the write succeeded. A real 160-flight log went that way in a test
  -- for nothing more than a spreadsheet's byte-order mark.
  local ZD = fresh(loaded)
  local foreign = "something,else,entirely\n1,2,3\n"
  Mock.state.files[PATH] = foreign
  flight(ZD, 40)
  H.eq(Mock.state.files[PATH], foreign, "the file is exactly as it was")
  local held = Mock.state.files["/LOGS/zeliondash.held.csv"]
  H.truthy(held, "the flight went to the held file")
  H.truthy(string.find(held, "GOBLIN 700", 1, true), "and it is the flight")
  H.truthy(string.find(ZD.FlightLog.lastError or "", "header not recognised", 1, true),
           "the sensor map says why: " .. tostring(ZD.FlightLog.lastError))
end)

H.test("a comma in the model name does not shift the columns", function()
  local ZD = fresh(function()
    loaded()
    Mock.state.modelName = 'GOBLIN 700, "Red"'
  end)
  flight(ZD, 40)
  local rec = lines()[2]
  H.truthy(string.find(rec, '"GOBLIN 700, ""Red"""', 1, true),
           "quoted and escaped the CSV way")
end)

H.test("a card that will not take the write does not raise", function()
  local ZD = fresh(loaded)
  Mock.state.readOnly = true
  local ok = pcall(flight, ZD, 40)
  Mock.state.readOnly = nil
  H.truthy(ok, "a widget must never fault the transmitter")
  H.truthy(ZD.FlightLog.lastError, "but it should say so")
end)

H.group("flightlog: one bad field must not cost the flight")

-- A record is written once, at landing, and there is no second chance at it.
-- On hardware the whole record failed to format and took the flight with it,
-- which is the failure this group exists to make impossible.

H.test("a value with no integer representation blanks its column only", function()
  local ZD = fresh(loaded)
  Mock.setSensor("Hspd", 1850)
  run(ZD, 40)
  Mock.setSensor("Tesc", math.huge)      -- a glitched sensor
  run(ZD, 2)
  land(ZD)
  local l = lines()
  H.eq(#l, 2, "the flight was still written")
  H.truthy(string.find(l[2], "1850", 1, true), "and the good columns survived")
end)

H.test("a clock that returns nonsense still dates the row", function()
  local ZD = fresh(function()
    loaded()
    Mock.state.dateTime = { year = "not a year", mon = nil, day = 1 / 0 }
  end)
  flight(ZD, 40)
  local l = lines()
  H.eq(#l, 2, "written anyway")
  H.truthy(string.find(l[2], "1970-01-01", 1, true), "with the honest fallback")
end)

H.test("a clock that raises does not lose the flight", function()
  local ZD = fresh(loaded)
  _G.getDateTime = function() error("no RTC on this radio") end
  local ok = pcall(flight, ZD, 40)
  H.truthy(ok)
  H.eq(#lines(), 2, "the flight is what matters, not the timestamp")
end)

H.test("switching model mid-flight abandons the flight", function()
  -- Not a bug: a flight that spans two models is not a flight, and the peaks
  -- belong to whichever aircraft produced them. Pinned because it is
  -- surprising, and because it looks identical to a lost record.
  local ZD = fresh(loaded)
  Mock.setSensor("Hspd", 1850)
  run(ZD, 40)
  Mock.state.modelName = "SOMETHING ELSE"
  run(ZD, 1)
  H.truthy(ZD.State.flightSeconds < 5, "the session started over")
  land(ZD)
  H.eq(#lines(), 0, "and nothing was written for the abandoned one")
end)

H.test("the real error is reported, not a generic one", function()
  -- "could not format the record" cost a round trip to hardware and said
  -- nothing about what had gone wrong.
  local ZD = fresh(loaded)
  ZD.FlightLog.record = function() error("something specific broke") end
  flight(ZD, 40)
  H.truthy(ZD.FlightLog.lastError, "reported")
  H.truthy(string.find(ZD.FlightLog.lastError, "something specific", 1, true),
           "and names what happened")
end)

H.group("flightlog: a folder that is not there yet")

-- /LOGS/ exists only if the radio has already logged telemetry. On a radio
-- where it did not, a real 27-second flight was lost and the status line still
-- read "no flight yet" - indistinguishable from never having taken off.

H.test("the folder is created before anything opens a file in it", function()
  local ZD = fresh(function()
    loaded()
    Mock.state.missingDirs["/LOGS/"] = true
  end)
  flight(ZD, 40)
  H.falsy(ZD.FlightLog.lastError, "no error: " .. tostring(ZD.FlightLog.lastError))
  H.eq(#lines(), 2, "header plus the flight")
  H.eq(ZD.FlightLog.written, 1)
end)

H.test("a flight that fails to write never reads as one that never happened", function()
  -- The whole point of the status line. "no flight yet" and "the write threw"
  -- are opposite problems and looked identical.
  local ZD = fresh(loaded)
  ZD.FlightLog.append = function() error("io: no such directory") end
  flight(ZD, 40)
  local _, verdict = ZD.FlightLog.status()
  H.eq(verdict, "FAILED")
  H.truthy(string.find(tostring(ZD.FlightLog.lastError), "no such directory",
                       1, true), "and it names the reason")
end)

H.test("an unenumerated failure still shows up", function()
  -- Neither record nor append raising, but nothing written either. Whatever
  -- that is, it must not present as a quiet success.
  local ZD = fresh(loaded)
  ZD.FlightLog.append = function() return false end
  flight(ZD, 40)
  local _, verdict = ZD.FlightLog.status()
  H.eq(verdict, "FAILED", "not 'no flight yet'")
end)

H.test("a flight recorded after a failed one clears the error", function()
  local ZD = fresh(loaded)
  Mock.state.readOnly = true
  flight(ZD, 40)
  H.truthy(ZD.FlightLog.lastError, "the first one failed")
  Mock.state.readOnly = nil
  flight(ZD, 40)
  H.falsy(ZD.FlightLog.lastError, "and the second one says so")
  H.eq(ZD.FlightLog.written, 1)
end)

H.test("no clock set is obvious rather than plausible", function()
  local ZD = fresh(function()
    loaded()
    Mock.state.dateTime = nil        -- no getDateTime at all
  end)
  flight(ZD, 40)
  H.truthy(string.find(lines()[2], "1970-01-01", 1, true),
           "reads as 'the clock was not set', which is the truth")
end)

H.group("flightlog: the columns added later")

-- These exist to be collected, not read. A trend needs flights behind it
-- before it is worth building anything on, and a flight flown without them is
-- a row that will always be blank.

H.test("records resting voltage, mean draw and worst link quality", function()
  local ZD = fresh(function()
    loaded()
    Mock.addSensor("RQly", 13, 100)
  end)
  -- Sit disarmed for a moment so a resting voltage is seen.
  run(ZD, 2)
  Mock.setSensor("Hspd", 1850)
  Mock.setSensor("Curr", 40)
  run(ZD, 20)
  Mock.setSensor("Curr", 60)
  Mock.setSensor("RQly", 62)
  run(ZD, 20)
  land(ZD)

  local f = {}
  for x in (lines()[2] .. ","):gmatch("([^,]*),") do f[#f + 1] = x end
  H.eq(#f, columns(ZD), "a record is exactly as wide as the header")
  H.eq(f[12], "47.40", "pack at rest, before the rotor turned")
  H.eq(f[13], "3.95",  "and the cell with it")
  H.truthy(tonumber(f[14]) > 40 and tonumber(f[14]) < 60,
           "mean draw sits between the two, got " .. tostring(f[14]))
  H.eq(f[15], "62", "the worst link quality of the flight")
end)

H.test("resting voltage is taken before the rotor, not at arm", function()
  -- With rotor arming the head is already turning by the time we call it a
  -- flight, so a voltage read at that moment is a voltage under load - which
  -- is the one number this is useless without.
  local ZD = fresh(loaded)
  run(ZD, 2)                          -- resting at 47.4
  Mock.setSensor("Vbat", 44.0)        -- sags the instant it spools
  Mock.setSensor("Hspd", 1850)
  run(ZD, 40)
  land(ZD)
  local f = {}
  for x in (lines()[2] .. ","):gmatch("([^,]*),") do f[#f + 1] = x end
  H.eq(f[12], "47.40", "the resting figure, not the sagged one")
end)

H.test("a flight with no link sensor leaves that column blank", function()
  local ZD = fresh(loaded)
  flight(ZD, 40)
  local f = {}
  for x in (lines()[2] .. ","):gmatch("([^,]*),") do f[#f + 1] = x end
  H.eq(f[15], "", "blank, never zero - a zero averages into every trend")
end)

H.group("flightlog: widening the file without losing it")

local OLD_HEADER =
  "date,time,model,seconds,max_rpm,min_cell,min_pack,max_amps," ..
  "max_esc_c,used_mah,end_pct"

H.test("flights logged by an older build survive the new columns", function()
  -- Changing the header naively starts a fresh file and leaves the history in
  -- a .bak nobody thinks to look for. There were thirteen real flights in
  -- there when this column was added.
  local ZD = fresh(loaded)
  Mock.state.files[PATH] = OLD_HEADER ..
    "\n2026-08-09,08:27:38,>Rotorflight,220,6872,3.31,6.50,17.4,37,251,37\n" ..
    "2026-08-09,08:45:32,>Rotorflight,231,6864,3.33,6.60,14.4,36,261,34\n"
  flight(ZD, 40)

  local l = lines()
  H.eq(l[1], ZD.FlightLog.HEADER, "the file is now on the new header")
  H.eq(#l, 4, "both old flights kept, plus the new one")
  H.truthy(string.find(l[2], "08:27:38", 1, true), "the first is still there")
  H.truthy(string.find(l[3], "08:45:32", 1, true), "and the second")
end)

H.test("an old row is padded, not left short", function()
  local ZD = fresh(loaded)
  Mock.state.files[PATH] = OLD_HEADER ..
    "\n2026-08-09,08:27:38,>Rotorflight,220,6872,3.31,6.50,17.4,37,251,37\n"
  flight(ZD, 40)

  local f = {}
  for x in (lines()[2] .. ","):gmatch("([^,]*),") do f[#f + 1] = x end
  H.eq(#f, columns(ZD),
       "same width as every other row, so columns still line up")
  H.eq(f[12], "", "and honestly blank for a flight flown before they existed")
end)

-- A log as it comes back from a spreadsheet: the same columns, touched on save.
local function realLog(ZD, n)
  local rows = { ZD.FlightLog.HEADER }
  for i = 1, n do
    rows[#rows + 1] = string.format(
      "2026-08-%02d,10:00:00,GOBLIN 700,240,2100,3.61,43.30,121.4,68,2400,22", 1 + i % 28)
  end
  return table.concat(rows, "\n") .. "\n"
end

for _, case in ipairs({
  { "a byte-order mark",        function(t) return "\239\187\191" .. t end },
  { "quoted column names",      function(t) return (string.gsub(t, "^date,time", '"date","time"', 1)) end },
  { "a trailing space",         function(t) return (string.gsub(t, "craft,cells\n", "craft,cells \n", 1)) end },
  { "Windows line endings",     function(t) return (string.gsub(t, "\n", "\r\n")) end },
}) do
  H.test("a header saved with " .. case[1] .. " keeps every flight", function()
    local ZD = fresh(loaded)
    Mock.state.files[PATH] = case[2](realLog(ZD, 160))
    flight(ZD, 40)
    local l = lines()
    H.eq(#l, 162, "160 old flights, the new one and the header")
    H.eq(l[1], ZD.FlightLog.HEADER, "written back with the plain header")
  end)
end

H.test("a log too big to read whole is never rewritten from the part that was", function()
  -- Card damage can bloat a file past what one read holds. The read stopped
  -- at the cap without saying so, and the rewrite then kept only the flights
  -- before the cut: a real log padded this way went from 161 rows to 3.
  local ZD = fresh(loaded)
  local log = realLog(ZD, 20)
  local a, b = string.match(log, "^(.-\n.-\n.-\n)(.*)$")
  local bloated = a .. string.rep("\1\2junk", 12000) .. "\n" .. b
  Mock.state.files[PATH] = bloated
  flight(ZD, 40)
  H.eq(Mock.state.files[PATH], bloated, "the file is exactly as it was")
  H.truthy(Mock.state.files["/LOGS/zeliondash.held.csv"], "the flight was held")
  H.truthy(string.find(ZD.FlightLog.lastError or "", "too big", 1, true),
           "and the sensor map says why")
end)

H.test("the previous log is kept as a .bak after a rewrite", function()
  local ZD = fresh(loaded, true)
  Mock.state.files[PATH] = realLog(ZD, 5)
  local before = Mock.state.files[PATH]
  flight(ZD, 40)
  H.eq(#lines(), 7)
  H.eq(Mock.state.files[PATH .. ".bak"], before, "the file as it was before the landing")
end)

H.test("the .bak is kept on firmware with no rename too", function()
  local ZD = fresh(loaded)
  Mock.state.files[PATH] = realLog(ZD, 5)
  local before = Mock.state.files[PATH]
  flight(ZD, 40)
  H.eq(Mock.state.files[PATH .. ".bak"], before)
end)

H.test("the record count is the file's, without reading every row", function()
  local ZD = fresh(loaded)
  Mock.state.files[PATH] = "\239\187\191" .. realLog(ZD, 37)
  H.eq(ZD.FlightLog.count(), 37)
  ZD.FlightLog.inFile = nil
  Mock.state.files[PATH] = "something,else\n1,2\n"
  H.eq(ZD.FlightLog.count(), 0, "a file it does not recognise holds no flights of its own")
end)


H.group("flightlog: the settle window")

-- The row is formatted at the landing and written 45 seconds later, so the
-- rested voltage has recovered. Everything here is about that gap: what is in
-- it, what gets out of it early, and what must not change inside it.

local function column(ZD, rec, want)
  local at, k = nil, 0
  for name in string.gmatch(ZD.FlightLog.HEADER, "[^,]+") do
    k = k + 1
    if name == want then at = k end
  end
  H.truthy(at ~= nil, "no " .. want .. " column")
  k = 0
  for field in string.gmatch(rec .. ",", "([^,]*),") do
    k = k + 1
    if k == at then return field end
  end
end

H.test("nothing reaches the card until the pack has recovered", function()
  local ZD = fresh(loaded)
  Mock.setSensor("Hspd", 1850)
  run(ZD, 40)
  Mock.setSensor("Hspd", 0)
  run(ZD, 8)
  H.eq(#lines(), 0, "written before the pack could possibly have rested")
  H.truthy(ZD.FlightLog.waiting(), "and nothing says it is being held")

  run(ZD, settleSeconds(ZD))
  H.eq(#lines(), 2, "the wait never ended")
  H.falsy(ZD.FlightLog.waiting())
end)

H.test("the rested voltage is the one after the flight, not before it", function()
  local ZD = fresh(loaded)
  Mock.setSensor("Vcel", 4.15); Mock.setSensor("Vbat", 49.8)
  run(ZD, 5)                                  -- resting, full, before the flight
  Mock.setSensor("Hspd", 1850)
  Mock.setSensor("Vcel", 3.55); Mock.setSensor("Vbat", 42.6)
  run(ZD, 40)
  Mock.setSensor("Hspd", 0)
  run(ZD, 8)
  -- The pack recovers while the row is held. This is the whole point: read at
  -- the landing it would say 3.55, and 3.55 is not a rested voltage.
  Mock.setSensor("Vcel", 3.78); Mock.setSensor("Vbat", 45.4)
  run(ZD, settleSeconds(ZD))

  local rec = lines()[2]
  H.eq(column(ZD, rec, "end_cell"), "3.78", "row: " .. rec)
  H.eq(column(ZD, rec, "end_pack"), "45.40")
  H.eq(column(ZD, rec, "start_cell"), "4.15", "and the pre-flight pair is intact")
end)

H.test("a chime says the row is on the card", function()
  local ZD = fresh(loaded)
  Mock.setSensor("Hspd", 1850)
  run(ZD, 40)
  Mock.setSensor("Hspd", 0)
  run(ZD, 8)
  H.eq(#Mock.played, 0, "sounded before the write")
  run(ZD, settleSeconds(ZD))
  H.truthy(#Mock.played > 0, "the pilot has no way to know it is safe to switch off")
  for _, p in ipairs(Mock.played) do H.eq(p.op, "tone", "not a spoken alert") end
end)

-- Every note of the melody, so a test can say "the all-clear did not sound"
-- without also having to say "and nothing else did either". The waiting beeps
-- share the window with it and mean something quite different.
local function chimed()
  for _, note in ipairs({ { 880 }, { 1108 }, { 1318 } }) do
    for _, p in ipairs(Mock.played) do
      if p.op == "tone" and p.freq == note[1] then return true end
    end
  end
  return false
end

H.test("and stays silent when the card refuses the write", function()
  -- Worse than no confirmation: a confirmation for a flight that was lost.
  --
  -- The waiting beeps still sound through a failed write, and should: they
  -- only ever meant "not finished yet". It is the melody that must not, and
  -- the melody is the only sound here that says the row is on the card.
  local ZD = fresh(loaded)
  Mock.setSensor("Hspd", 1850)
  run(ZD, 40)
  Mock.state.readOnly = true
  Mock.setSensor("Hspd", 0)
  run(ZD, 8)
  run(ZD, settleSeconds(ZD))
  Mock.state.readOnly = false
  H.falsy(chimed(), "chimed for a flight that never reached the card")
end)

-- The melody frequencies above are written out rather than read from
-- FlightLog.MELODY on purpose: a melody changed to the beep's own pitch would
-- make every test in this group pass while the two sounds became one.
H.test("the melody and the waiting beep are not the same sound", function()
  local ZD = fresh(loaded)
  for _, note in ipairs(ZD.FlightLog.MELODY) do
    H.truthy(note[1] ~= ZD.FlightLog.HOLD_TONE[1],
             "the all-clear uses a note the waiting beep also uses")
  end
  -- And clear of the alert engine's band, so "still waiting" cannot be heard
  -- as "something is wrong".
  for _, def in ipairs(ZD.Alerts.DEFS) do
    if def.tone then
      H.truthy(ZD.FlightLog.HOLD_TONE[1] > def.tone[1] + 400,
               "the waiting beep sits in the alerts' pitch band")
    end
  end
end)

H.test("a double beep says the wait is still running", function()
  local ZD = fresh(loaded)
  Mock.setSensor("Hspd", 1850)
  run(ZD, 40)
  Mock.setSensor("Hspd", 0)
  run(ZD, 8)
  H.eq(#Mock.played, 0, "beeped before the interval was up")

  -- Walked a tenth of a second at a time and noted where each burst lands,
  -- rather than run in interval-sized jumps: the disarm latches somewhere
  -- inside the eight seconds above, the interval is measured from there, and
  -- a test that assumed otherwise would pass or fail on where the latch
  -- happened to fall.
  local at, was = {}, 0
  for _ = 1, math.floor(settleSeconds(ZD) * 10) do
    Mock.advanceSeconds(0.1)
    ZD.State.service(Mock.state.time)
    ZD.FlightLog.service()
    if #Mock.played > was then
      at[#at + 1] = { t = Mock.state.time, n = #Mock.played - was }
      was = #Mock.played
    end
  end

  -- Four waiting bursts across a 45 second window, then the all-clear.
  H.truthy(#at >= 4, "sounded " .. #at .. " times in a 45 second wait")
  for i = 1, #at - 1 do
    H.eq(at[i].n, 2, "burst " .. i .. " is not a double beep")
    for _, p in ipairs(Mock.played) do H.eq(p.op, "tone") end
  end
  -- On a timer, not on the frame rate, which is twenty passes a second.
  for i = 2, #at - 1 do
    local gap = at[i].t - at[i - 1].t
    H.truthy(math.abs(gap - ZD.FlightLog.HOLD_BEEP) <= 2,
             "bursts " .. (i - 1) .. " and " .. i .. " are " .. gap .. " ticks apart")
  end
  H.eq(at[#at].n, 3, "the all-clear is three notes, not another double")
end)

H.test("the beeping stops at the chime rather than outliving it", function()
  local ZD = fresh(loaded)
  Mock.setSensor("Hspd", 1850)
  run(ZD, 40)
  Mock.setSensor("Hspd", 0)
  run(ZD, 8)
  run(ZD, settleSeconds(ZD))
  H.truthy(chimed(), "the row reached the card and said nothing")
  H.eq(#lines(), 2)

  Mock.played = {}
  run(ZD, (ZD.FlightLog.HOLD_BEEP / 100) * 3)
  H.eq(#Mock.played, 0, "still beeping with nothing left to wait for")
end)

H.test("the countdown says how much of the wait is left", function()
  local ZD = fresh(loaded)
  H.eq(ZD.FlightLog.holdRemaining(), nil, "counting down with no flight held")

  Mock.setSensor("Hspd", 1850)
  run(ZD, 40)
  H.eq(ZD.FlightLog.holdRemaining(), nil, "counting down in the air")

  Mock.setSensor("Hspd", 0)
  run(ZD, 8)
  local left = ZD.FlightLog.holdRemaining()
  -- The disarm latches part-way through that eight seconds, so the exact
  -- figure is not knowable here - only that it is inside the window and
  -- shrinking.
  H.truthy(left and left > 30 and left < 45, "got " .. tostring(left))

  run(ZD, 10)
  H.truthy(ZD.FlightLog.holdRemaining() < left - 8, "the countdown is not moving")

  run(ZD, settleSeconds(ZD))
  H.eq(ZD.FlightLog.holdRemaining(), nil, "still counting after the write")
end)

H.test("the countdown never reads zero while the row is still held", function()
  -- Rounded up, deliberately. A window with four tenths left is still a window
  -- the radio must not be switched off in, and a box reading 0s beside a row
  -- that has not been written is the exact reading it exists to prevent.
  local ZD = fresh(loaded)
  Mock.setSensor("Hspd", 1850)
  run(ZD, 40)
  Mock.setSensor("Hspd", 0)
  run(ZD, 8)
  -- Read BEFORE the log is serviced, which is the awkward order: on the pass
  -- where the window expires the row is still held and the arithmetic has
  -- already run out. The dashboard reads it after, but it is not this
  -- function's business which way round a frame happens to be.
  local sawZero = false
  for _ = 1, math.floor(settleSeconds(ZD) * 10) do
    Mock.advanceSeconds(0.1)
    ZD.State.service(Mock.state.time)
    local left = ZD.FlightLog.holdRemaining()
    if ZD.FlightLog.waiting() and left == 0 then sawZero = true end
    ZD.FlightLog.service()
  end
  H.falsy(sawZero, "read 0s with the flight still in the widget's hands")
  H.eq(#lines(), 2, "and the flight was written")
end)

H.test("relighting inside the window writes the flight first", function()
  -- The case that would lose data. State resets its extremes the moment the
  -- next flight arms, so a row still waiting to be formatted would be formatted
  -- from the NEW flight - or from nothing at all.
  local ZD = fresh(loaded)
  Mock.setSensor("Hspd", 1850)
  Mock.setSensor("Hspd", 2150)
  run(ZD, 40)
  Mock.setSensor("Hspd", 0)
  run(ZD, 8)
  H.eq(#lines(), 0, "still holding")

  Mock.setSensor("Hspd", 1850)              -- straight back up
  run(ZD, 3)
  H.eq(#lines(), 2, "the held flight was not written before the next one began")
  H.truthy(string.find(lines()[2], "2150", 1, true),
           "the wrong flight's peak: " .. lines()[2])
  H.eq(column(ZD, lines()[2], "end_cell"), "",
       "a pack back under load never rested")
end)

H.test("an unplugged pack writes the flight rather than waiting for it", function()
  local ZD = fresh(loaded)
  Mock.setSensor("Hspd", 1850)
  run(ZD, 40)
  Mock.setSensor("Hspd", 0)
  run(ZD, 8)
  H.eq(#lines(), 0, "still holding")

  -- Nothing left to read a rested voltage from, so waiting only risks the row.
  Mock.removeSensor("Vcel"); Mock.removeSensor("Vbat")
  run(ZD, 1)
  H.eq(#lines(), 2, "waited for a reading that was never coming")
  -- Blank, not the last thing State happened to be holding. That value was
  -- read seconds after a landing with the pack still climbing, and in this
  -- column it would be indistinguishable from a settled one.
  H.eq(column(ZD, lines()[2], "end_cell"), "",
       "passed off a half-recovered voltage as a rested one")
  H.truthy(string.find(lines()[2], "1850", 1, true), "and the flight survived")
end)

H.test("a flight too short to log is not held either", function()
  local ZD = fresh(loaded)
  Mock.setSensor("Hspd", 1850)
  run(ZD, 5)
  Mock.setSensor("Hspd", 0)
  run(ZD, 8)
  H.falsy(ZD.FlightLog.waiting(), "a spool-up test is not a landing to wait on")
  run(ZD, settleSeconds(ZD))
  H.eq(#lines(), 0)
  H.eq(#Mock.played, 0, "and nothing to announce")
end)



H.group("flightlog: one model slot, four helicopters")

-- A radio can be set up with one EdgeTX model per aircraft, or with ONE model
-- and the configuration kept on the flight controllers - which is a deliberate
-- choice, not an oversight: it stops four model slots drifting apart. Under
-- that setup the EdgeTX model name is a constant and says nothing about which
-- helicopter flew, so the flight controller's craft name is what identifies
-- the aircraft.

-- fresh() calls Mock.reset(), so the model name has to be set inside the setup
-- rather than around it.
local function withFc(craft, slot)
  return function()
    loaded()
    Mock.state.modelName = slot or ">Rotorflight"
    Mock.installRf2({ apiVersion = 12.09, modelName = craft })
  end
end

H.test("the craft name is logged beside the model name, not instead of it", function()
  local ZD = fresh(withFc("Omphobby M7R"))
  flight(ZD, 40)
  local rec = lines()[2]
  H.eq(column(ZD, rec, "craft"), "Omphobby M7R", "row: " .. rec)
  -- Both. The model column has meant "the radio's model slot" for every row
  -- already on the card, and quietly redefining a column is how a log stops
  -- being comparable with itself.
  H.eq(column(ZD, rec, "model"), ">Rotorflight")
end)

H.test("two helicopters on one model slot are told apart", function()
  local ZD = fresh(withFc("Omphobby M7R"))
  flight(ZD, 40)

  -- Land, power down, plug in the other helicopter. The model slot never
  -- changed; only the flight controller did. RF Tool re-reads on its own
  -- retry, so the new name arrives a few seconds after the link does - which
  -- is why this is watched every service pass and not only at power-on.
  _G.rf2.modelName = "ALZRC Devil 380"
  run(ZD, 12)
  flight(ZD, 40)

  local a, b = lines()[2], lines()[3]
  H.eq(column(ZD, a, "craft"), "Omphobby M7R")
  H.eq(column(ZD, b, "craft"), "ALZRC Devil 380",
       "both flights logged as the same aircraft: " .. b)
end)

H.test("the craft is written even when it matches the model slot", function()
  -- It used to be suppressed in that case, to avoid repeating the column
  -- beside it - which made an empty cell mean two different things: "nothing
  -- named this aircraft" and "its name happens to match the slot". A real log
  -- came back with the craft column blank on every row of an aircraft the
  -- flight controller had named perfectly well.
  local ZD = fresh(withFc("OMP M4 Max", "OMP M4 Max"))
  flight(ZD, 40)
  local rec = lines()[2]
  H.eq(column(ZD, rec, "craft"), "OMP M4 Max",
       "the flight controller named it and the log dropped it: " .. rec)
end)

H.test("a craft with no flight controller name still logs the flight", function()
  local ZD = fresh(loaded)                  -- no RF Tool at all
  flight(ZD, 40)
  local rec = lines()[2]
  H.eq(column(ZD, rec, "craft"), "", "invented a craft name from nowhere")
  H.eq(column(ZD, rec, "model"), "GOBLIN 700", "and the slot name carries it")
end)

H.group("flightlog: a row that is not a row")

local BAD_PATH = "/LOGS/zeliondash.bad.csv"
local GOOD = "2026-08-01,10:00:00,GOBLIN 700,300,2100,3.60,44.0,90.0,70,1800,22"
-- What an interrupted rewrite leaves: fragments of the old file's bytes.
local WRECKAGE = "2026-08-02,10:0\0\1\0GOBL\4\0\0,3.6"

local function withCorruptLog(ZD)
  Mock.state.files[PATH] = ZD.FlightLog.HEADER .. "\n"
    .. GOOD .. "\n" .. WRECKAGE .. "\n"
end

H.test("a row of wreckage is moved out of the log", function()
  local ZD = fresh(loaded)
  withCorruptLog(ZD)
  flight(ZD, 40)
  for _, l in ipairs(lines()) do
    H.falsy(string.find(l, "%c"), "nothing unreadable is left in the log")
  end
end)

-- The reason this went unfixed for so long: the two-line version deletes it.
H.test("the wreckage is moved, never deleted", function()
  local ZD = fresh(loaded)
  withCorruptLog(ZD)
  flight(ZD, 40)
  local kept = Mock.state.files[BAD_PATH]
  H.truthy(kept, "a quarantine file exists")
  H.truthy(string.find(kept, WRECKAGE, 1, true), "holding the row verbatim")
end)

H.test("a full quarantine file is moved aside whole, never cut short", function()
  -- It is read back and rewritten on every flush, through the same read cap
  -- as the log. Past the cap its oldest rows would have been cut off - in the
  -- one file whose note promises nothing in it has been deleted.
  local ZD = fresh(loaded, true)
  local old = "# old\n" .. string.rep("x", ZD.FlightLog.QUARANTINE_ROTATE_BYTES) .. "\n"
  Mock.state.files[BAD_PATH] = old
  withCorruptLog(ZD)
  flight(ZD, 40)
  H.eq(Mock.state.files["/LOGS/zeliondash.bad.1.csv"], old, "the full file, moved whole")
  H.truthy(string.find(Mock.state.files[BAD_PATH], WRECKAGE, 1, true),
           "and the new row starts a fresh one")
end)

H.test("the real flights either side of it survive", function()
  local ZD = fresh(loaded)
  withCorruptLog(ZD)
  flight(ZD, 40)
  local l = lines()
  H.eq(#l, 3, "header, the old flight, the new one")
  H.truthy(string.find(l[2], "2026-08-01", 1, true))
  H.truthy(string.find(l[3], "2026-08-05", 1, true))
end)

-- The ordering is the whole guarantee. If the row cannot be put somewhere
-- safe, it does not leave the log - otherwise "moved, never deleted" is only
-- true on a card that happens to be writable.
H.test("a quarantine that cannot be written leaves the log alone", function()
  local ZD = fresh(loaded)
  withCorruptLog(ZD)
  Mock.state.blockWrite = BAD_PATH
  flight(ZD, 40)
  Mock.state.blockWrite = nil
  local found = false
  for _, l in ipairs(lines()) do
    if string.find(l, WRECKAGE, 1, true) then found = true end
  end
  H.truthy(found, "the row is still in the log rather than gone from both")
  H.falsy(Mock.state.files[BAD_PATH], "and no quarantine file was written")
end)

-- Columns are only ever appended, so a record from an older build is narrower
-- than today's header and is still that flight. An earlier version of this
-- checked column count and would have quarantined every one of them.
H.test("a short record is a record, not wreckage", function()
  local ZD = fresh(loaded)
  Mock.state.files[PATH] = ZD.FlightLog.HEADER .. "\n"
    .. "2026-08-01,09:00,OLD,300" .. string.rep(",", 11) .. "\n"
  flight(ZD, 40)
  H.falsy(Mock.state.files[BAD_PATH], "nothing was quarantined")
  H.eq(#lines(), 3, "and the short row is still in the log")
end)

H.test("a second bad row joins the first rather than replacing it", function()
  local ZD = fresh(loaded)
  withCorruptLog(ZD)
  flight(ZD, 40)
  local other = "2026-08-03,11:00\0\0\7broken"
  Mock.state.files[PATH] = Mock.state.files[PATH] .. other .. "\n"
  flight(ZD, 40)
  local kept = Mock.state.files[BAD_PATH]
  H.truthy(string.find(kept, WRECKAGE, 1, true), "the first is still there")
  H.truthy(string.find(kept, other, 1, true), "with the second under it")
end)

H.test("the log says how many rows it set aside", function()
  local ZD = fresh(loaded)
  withCorruptLog(ZD)
  flight(ZD, 40)
  H.eq(ZD.FlightLog.quarantined, 1)
end)


-- The comparison the screen shows after a landing: this pack's figure beside
-- the last one the log holds for the SAME pack. Every aircraft has a pack 1
-- and one model slot has carried five of them, so most of these are about not
-- matching the wrong row.
H.group("flightlog: the same pack's last reading")

-- A row with only the columns this cares about filled, placed by name.
local function irRow(ZD, t)
  local names, out = {}, {}
  for name in ZD.FlightLog.HEADER:gmatch("[^,]+") do names[#names + 1] = name end
  for k, name in ipairs(names) do out[k] = t[name] or "" end
  return table.concat(out, ",")
end

local function row(ZD, model, pack, ir, craft, cells, startPack, startCell)
  return irRow(ZD, { date = "2026-10-10", model = model, pack = pack,
                     ir_mohm = ir, craft = craft, cells = cells,
                     start_pack = startPack, start_cell = startCell })
end

H.test("finds the newest earlier reading for that pack", function()
  local ZD = fresh()
  local recs = {
    row(ZD, "M4", "12", "2.5", "OMP M4 Max", "6"),
    row(ZD, "M4", "12", "2.9", "OMP M4 Max", "6"),
    row(ZD, "M4", "13", "2.6", "OMP M4 Max", "6"),
  }
  local now = row(ZD, "M4", "12", "3.2", "OMP M4 Max", "6")
  H.eq(ZD.FlightLog.previousIr(recs, now), 2.9)
end)

H.test("never compares against another aircraft's pack of the same number", function()
  local ZD = fresh()
  local recs = {
    row(ZD, "M4", "1", "2.5", "OMP M4 Max", "6"),
    row(ZD, "M4", "1", "1.2", "Omphobby M7R", "12"),   -- same slot, other heli
    row(ZD, "Micro", "1", "18.0", "", "2"),            -- other slot
    row(ZD, "M4", "1", "9.0", "OMP M4 Max", "3"),      -- other cell count
  }
  H.eq(ZD.FlightLog.previousIr(recs, row(ZD, "M4", "1", "2.7", "OMP M4 Max", "6")),
       2.5)
end)

H.test("a row with no reading is passed over, not compared as zero", function()
  local ZD = fresh()
  local recs = {
    row(ZD, "M4", "12", "2.5", "OMP M4 Max", "6"),
    row(ZD, "M4", "12", "", "OMP M4 Max", "6"),
  }
  H.eq(ZD.FlightLog.previousIr(recs, row(ZD, "M4", "12", "3.0", "OMP M4 Max", "6")),
       2.5)
end)

H.test("an unnumbered pack has nothing to compare with", function()
  local ZD = fresh()
  local recs = { row(ZD, "M4", "", "2.5", "OMP M4 Max", "6") }
  H.nilv(ZD.FlightLog.previousIr(recs, row(ZD, "M4", "", "3.0", "OMP M4 Max", "6")))
end)

H.test("a first flight on a pack has nothing to compare with", function()
  local ZD = fresh()
  H.nilv(ZD.FlightLog.previousIr({}, row(ZD, "M4", "3", "3.0", "", "")))
end)

H.test("rows from before the craft column match on their cell count", function()
  -- Five M4 Max packs flown on 10 Oct had their earlier readings in rows from
  -- 19 Sep, before the aircraft was named. The resting voltages at arm still
  -- say what pack it was: 25.2 V at 4.20 V a cell is a 6S.
  local ZD = fresh()
  local recs = { row(ZD, "M4", "12", "2.5", "", "", "25.20", "4.20") }
  H.eq(ZD.FlightLog.previousIr(recs,
         row(ZD, "M4", "12", "3.2", "OMP M4 Max", "6", "25.14", "4.19")), 2.5)
  -- A 3S on the same slot and number is a different pack.
  recs = { row(ZD, "M4", "12", "9.0", "", "", "12.60", "4.20") }
  H.nilv(ZD.FlightLog.previousIr(recs,
           row(ZD, "M4", "12", "3.2", "OMP M4 Max", "6", "25.14", "4.19")))
end)

H.test("an unnamed row with no way to count its cells is not guessed at", function()
  local ZD = fresh()
  local recs = { row(ZD, "M4", "3", "2.8", "", "") }
  H.nilv(ZD.FlightLog.previousIr(recs, row(ZD, "M4", "3", "3.0", "", "6")))
end)

H.test("the count at arm outranks a cells column the FC got wrong", function()
  -- A real 12S row logged cells 9: the flight controller re-counted around
  -- the unplug. Its start voltages still divide to 12.
  local ZD = fresh()
  local recs = { row(ZD, "M7R", "1", "1.2", "Omphobby M7R", "12", "50.40", "4.20") }
  H.eq(ZD.FlightLog.previousIr(recs,
         row(ZD, "M7R", "1", "1.1", "Omphobby M7R", "9", "50.59", "4.21")), 1.2)
end)

H.test("a quoted model name is skipped rather than misread", function()
  local ZD = fresh()
  local recs = { row(ZD, '"M4, spare"', "3", "2.8", "", "") }
  H.nilv(ZD.FlightLog.previousIr(recs, row(ZD, '"M4, spare"', "3", "3.0", "", "")))
end)

H.test("a short row from a spreadsheet does not raise", function()
  local ZD = fresh()
  local recs = { "2026-10-10,12:00:00,M4,90", "garbage" }
  H.nilv(ZD.FlightLog.previousIr(recs, row(ZD, "M4", "3", "3.0", "", "")))
end)

H.group("flightlog: the pack's place among today's")

local function dayRow(ZD, date, pack, ir, craft, cells)
  return irRow(ZD, { date = date, model = "M7R", pack = pack, ir_mohm = ir,
                     craft = craft or "Omphobby M7R", cells = cells or "12" })
end

H.test("ranks against the other packs flown on the same aircraft today", function()
  -- 27 Oct from the real log: packs 1, 2, 3 and 5 flown, then pack 4.
  local ZD = fresh()
  local recs = {
    dayRow(ZD, "2026-10-18", "4", "1.9"),                -- another day
    dayRow(ZD, "2026-10-27", "1", "1.1"),
    dayRow(ZD, "2026-10-27", "2", "1.2"),
    dayRow(ZD, "2026-10-27", "3", "1.4"),
    dayRow(ZD, "2026-10-27", "5", "1.9"),
  }
  local place, of = ZD.FlightLog.todayRank(recs, dayRow(ZD, "2026-10-27", "4", "2.4"))
  H.eq(place, 1); H.eq(of, 5)
  place, of = ZD.FlightLog.todayRank(recs, dayRow(ZD, "2026-10-27", "6", "1.3"))
  H.eq(place, 3, "1.9 and 1.4 are higher"); H.eq(of, 5)
end)

H.test("a pack flown twice today counts once, as its latest", function()
  local ZD = fresh()
  local recs = {
    dayRow(ZD, "2026-10-27", "1", "3.0"),
    dayRow(ZD, "2026-10-27", "2", "1.2"),
    dayRow(ZD, "2026-10-27", "1", "1.1"),
  }
  local place, of = ZD.FlightLog.todayRank(recs, dayRow(ZD, "2026-10-27", "3", "1.4"))
  H.eq(of, 3); H.eq(place, 1, "the stale 3.0 for pack 1 was counted")
  -- And the row being written is the latest of its own pack.
  place, of = ZD.FlightLog.todayRank(recs, dayRow(ZD, "2026-10-27", "1", "1.0"))
  H.eq(of, 2); H.eq(place, 2)
end)

H.test("other aircraft and other days are left out", function()
  local ZD = fresh()
  local recs = {
    dayRow(ZD, "2026-10-26", "2", "9.9"),
    dayRow(ZD, "2026-10-27", "2", "9.0", "OMP M4 Max", "6"),     -- same slot
    irRow(ZD, { date = "2026-10-27", model = "Micro", pack = "3",
                ir_mohm = "30.0", craft = "Omphobby M1 V3", cells = "2" }),
    dayRow(ZD, "2026-10-27", "", "8.0"),                          -- unnumbered
    dayRow(ZD, "2026-10-27", "4", ""),                            -- no reading
    dayRow(ZD, "2026-10-27", "1", "1.1"),
  }
  local place, of = ZD.FlightLog.todayRank(recs, dayRow(ZD, "2026-10-27", "5", "1.9"))
  H.eq(of, 2); H.eq(place, 1)
end)

H.test("today stops at the first row from another day", function()
  -- The widget only appends, so an older row below today's is where today
  -- began - even when a still older row carries today's date by accident.
  local ZD = fresh()
  local recs = {
    dayRow(ZD, "2026-10-27", "1", "9.0"),
    dayRow(ZD, "2026-10-26", "2", "1.0"),
    dayRow(ZD, "2026-10-27", "3", "1.0"),
  }
  local _, of = ZD.FlightLog.todayRank(recs, dayRow(ZD, "2026-10-27", "4", "2.0"))
  H.eq(of, 2)
end)

H.test("a radio with no clock is never ranked", function()
  local ZD = fresh()
  local recs = { dayRow(ZD, "1970-01-01", "1", "1.0"), dayRow(ZD, "1970-01-01", "2", "1.1") }
  H.nilv(ZD.FlightLog.todayRank(recs, dayRow(ZD, "1970-01-01", "3", "1.2")))
end)

H.test("a flight with no reading or no pack number has no place", function()
  local ZD = fresh()
  local recs = { dayRow(ZD, "2026-10-27", "1", "1.0") }
  H.nilv(ZD.FlightLog.todayRank(recs, dayRow(ZD, "2026-10-27", "2", "")))
  H.nilv(ZD.FlightLog.todayRank(recs, dayRow(ZD, "2026-10-27", "", "1.2")))
end)

H.group("flightlog: a pack reading higher than it used to")

local function ampsRow(ZD, pack, ir, amps, craft)
  return irRow(ZD, { date = "2026-11-12", model = "M7R", pack = pack,
                     ir_mohm = ir, avg_amps = amps,
                     craft = craft or "Omphobby M7R", cells = "12" })
end

H.test("flags a jump well above the pack's own history", function()
  -- The M2 V3 pack 5 from the real log: 8.2 and 7.2, then 14.0.
  local ZD = fresh()
  local recs = { ampsRow(ZD, "5", "8.2", "7.2"), ampsRow(ZD, "5", "7.2", "8.7") }
  H.truthy(ZD.FlightLog.rising(recs, ampsRow(ZD, "5", "14.0", "8.1")))
end)

H.test("a gentle flight is not held against hard ones", function()
  -- M7R pack 3: 1.2 on every hard flight, 2.0 on a 25 A one.
  local ZD = fresh()
  local recs = {
    ampsRow(ZD, "3", "1.2", "47.3"), ampsRow(ZD, "3", "1.2", "40.4"),
    ampsRow(ZD, "3", "1.2", "46.7"),
  }
  H.falsy(ZD.FlightLog.rising(recs, ampsRow(ZD, "3", "2.0", "25.2")))
  -- The same figure on a flight as hard as those is a rise.
  H.truthy(ZD.FlightLog.rising(recs, ampsRow(ZD, "3", "2.0", "44.0")))
end)

H.test("a gentler earlier flight still counts against a harder one", function()
  local ZD = fresh()
  local recs = { ampsRow(ZD, "4", "1.6", "30"), ampsRow(ZD, "4", "1.6", "38") }
  H.truthy(ZD.FlightLog.rising(recs, ampsRow(ZD, "4", "2.1", "42")))
end)

H.test("needs two earlier flights to compare with", function()
  local ZD = fresh()
  local recs = { ampsRow(ZD, "1", "1.0", "40") }
  H.falsy(ZD.FlightLog.rising(recs, ampsRow(ZD, "1", "3.0", "40")))
end)

H.test("ordinary wobble is not a rise", function()
  -- M7R pack 1 on 9 Nov: 1.5 against 1.2, 1.1 and 1.4.
  local ZD = fresh()
  local recs = {
    ampsRow(ZD, "1", "1.2", "39"), ampsRow(ZD, "1", "1.4", "37"),
    ampsRow(ZD, "1", "1.1", "36"),
  }
  H.falsy(ZD.FlightLog.rising(recs, ampsRow(ZD, "1", "1.5", "33.3")))
end)

H.test("other packs and other aircraft are not the pack's history", function()
  local ZD = fresh()
  local recs = {
    ampsRow(ZD, "2", "1.0", "40"), ampsRow(ZD, "2", "1.0", "40"),
    ampsRow(ZD, "4", "1.0", "40", "OMP M4 Max"),
    ampsRow(ZD, "4", "1.0", "40", "OMP M4 Max"),
  }
  H.falsy(ZD.FlightLog.rising(recs, ampsRow(ZD, "4", "2.0", "40")))
end)

H.test("only the last six like flights count", function()
  local ZD = fresh()
  local recs = {}
  for _ = 1, 4 do recs[#recs + 1] = ampsRow(ZD, "5", "1.0", "40") end
  for _ = 1, 6 do recs[#recs + 1] = ampsRow(ZD, "5", "1.8", "40") end
  H.falsy(ZD.FlightLog.rising(recs, ampsRow(ZD, "5", "2.0", "40")),
          "the old 1.0 readings were counted")
end)

H.test("no average current means no comparison, and the last reading still works", function()
  local ZD = fresh()
  local recs = { ampsRow(ZD, "1", "1.0", ""), ampsRow(ZD, "1", "1.0", "") }
  local now = ampsRow(ZD, "1", "3.0", "")
  H.falsy(ZD.FlightLog.rising(recs, now))
  H.eq(ZD.FlightLog.previousIr(recs, now), 1.0)
  H.falsy(ZD.FlightLog.rising(recs, ampsRow(ZD, "1", "3.0", "40")),
          "rows with no current were counted as like flights")
end)

-- End to end, in the widget's own service order: the figure measured in the
-- air, the row written after the settle window, and the comparison filled in
-- by that write.
local function flyPack(ZD, pack, mohm)
  ZD.State.pack = pack
  -- Rested before each arm, so every flight reads as the same 6S.
  Mock.setSensor("Vcel", 4.0)
  Mock.setSensor("Vbat", 24.0)
  for _ = 1, 10 do
    Mock.advanceSeconds(0.1)
    ZD.State.service(Mock.state.time)
  end
  Mock.setSensor("Hspd", 1850)
  for k = 1, 600 do
    local amps = 60 + 45 * ((k % 20) / 20)
    Mock.setSensor("Curr", amps)
    Mock.setSensor("Vcel", math.floor((4.0 - amps * mohm / 1000) * 100 + 0.5) / 100)
    Mock.advanceSeconds(0.1)
    ZD.State.service(Mock.state.time)
    ZD.PackHealth.service(Mock.state.time)
    ZD.FlightLog.service()
  end
  Mock.setSensor("Hspd", 0)
  Mock.setSensor("Curr", 0)
  for _ = 1, math.floor((8 + settleSeconds(ZD)) * 10) do
    Mock.advanceSeconds(0.1)
    ZD.State.service(Mock.state.time)
    ZD.PackHealth.service(Mock.state.time)
    ZD.FlightLog.service()
  end
end

H.test("the write fills in the same pack's last reading", function()
  local ZD = fresh(function()
    Mock.addSensor("Vcel", 1, 4.0)
    Mock.addSensor("Vbat", 1, 24.0)
    Mock.addSensor("Curr", 2, 0)
    Mock.addSensor("Hspd", 18, 0)
  end)
  flyPack(ZD, 4, 3.0)
  H.eq(ZD.FlightLog.written, 1, "the first flight was not written")
  H.eq(ZD.PackHealth.landed.prev, false, "a first flight on a pack has no last")

  flyPack(ZD, 5, 6.0)
  H.eq(ZD.PackHealth.landed.prev, false, "pack 5 matched pack 4")

  flyPack(ZD, 4, 4.0)
  H.eq(ZD.FlightLog.written, 3)
  H.near(ZD.PackHealth.landed.mohm, 4.0, 0.3)
  H.near(ZD.PackHealth.landed.prev, 3.0, 0.3,
         "got " .. tostring(ZD.PackHealth.landed.prev))
end)

H.test("the write fills in the pack's place among today's", function()
  local ZD = fresh(function()
    Mock.addSensor("Vcel", 1, 4.0)
    Mock.addSensor("Vbat", 1, 24.0)
    Mock.addSensor("Curr", 2, 0)
    Mock.addSensor("Hspd", 18, 0)
  end)
  flyPack(ZD, 1, 3.0)
  H.eq(ZD.PackHealth.landed.of, 1)
  flyPack(ZD, 2, 2.0)
  flyPack(ZD, 3, 6.0)
  H.eq(ZD.PackHealth.landed.of, 3, "got " .. tostring(ZD.PackHealth.landed.of))
  H.eq(ZD.PackHealth.landed.place, 1)
  flyPack(ZD, 4, 2.5)
  H.eq(ZD.PackHealth.landed.of, 4)
  H.eq(ZD.PackHealth.landed.place, 3, "got " .. tostring(ZD.PackHealth.landed.place))
end)

H.test("the write flags a pack reading higher than its own history", function()
  local ZD = fresh(function()
    Mock.addSensor("Vcel", 1, 4.0)
    Mock.addSensor("Vbat", 1, 24.0)
    Mock.addSensor("Curr", 2, 0)
    Mock.addSensor("Hspd", 18, 0)
  end)
  flyPack(ZD, 4, 2.0)
  H.eq(ZD.PackHealth.landed.rising, false)
  flyPack(ZD, 4, 2.0)
  H.eq(ZD.PackHealth.landed.rising, false, "one earlier flight is not a history")
  flyPack(ZD, 4, 2.1)
  H.eq(ZD.PackHealth.landed.rising, false, "wobble was flagged")
  flyPack(ZD, 4, 3.0)
  H.eq(ZD.PackHealth.landed.rising, true,
       "got " .. tostring(ZD.PackHealth.landed.mohm))
end)


H.group("flightlog: the last-flight recap")

H.test("a landing keeps the flight's figures for the recap", function()
  local ZD = fresh(function()
    loaded()
    Mock.addSensor("Watt", 3, 0)
    Mock.addSensor("Vbec", 1, 8.2)
  end)
  H.eq(ZD.FlightLog.recap, nil, "nothing before a flight")
  Mock.setSensor("Hspd", 2150); Mock.setSensor("Curr", 96)
  Mock.setSensor("Watt", 4300); Mock.setSensor("Vbec", 7.9)
  run(ZD, 30)
  land(ZD)
  local r = ZD.FlightLog.recap
  H.truthy(r, "a recap after the landing")
  H.eq(r.clock, "14:32")
  H.eq(r.rpm, 2150)
  H.eq(r.amps, 96)
  H.eq(r.watts, 4300, "peak watts, which the log row does not carry")
  H.truthy(math.abs(r.bec - 7.9) < 0.01, "lowest BEC, nor this")
  H.truthy(r.seconds >= 29, "the flight time, got " .. tostring(r.seconds))
end)

H.test("the recap survives the next arm and is replaced at the next landing", function()
  local ZD = fresh(loaded)
  Mock.setSensor("Hspd", 2150); run(ZD, 30); land(ZD)
  local first = ZD.FlightLog.recap
  Mock.setSensor("Hspd", 1700); run(ZD, 5)
  H.eq(ZD.FlightLog.recap, first, "still the last flight while flying")
  run(ZD, 25); land(ZD)
  H.truthy(ZD.FlightLog.recap ~= first, "a new landing, a new recap")
  H.eq(ZD.FlightLog.recap.rpm, 1700)
end)

H.test("a flight too short to log leaves the old recap alone", function()
  local ZD = fresh(loaded)
  Mock.setSensor("Hspd", 2150); run(ZD, 30); land(ZD)
  local first = ZD.FlightLog.recap
  Mock.setSensor("Hspd", 1850); run(ZD, 3); land(ZD)
  H.eq(ZD.FlightLog.recap, first, "a hop is not a flight")
end)

end
