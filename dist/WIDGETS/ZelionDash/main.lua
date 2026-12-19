-- ZelionDash - RC helicopter telemetry dashboard for EdgeTX
-- Version 1.17.0
--
-- GENERATED FILE - do not edit.
-- Built from src/*.lua by tools/build.lua. Edit the sources and rebuild.

local ZD = { VERSION = "1.17.0" }


do
local factory = (function()










return function(ZD)

local Host = {}
ZD.Host = Host




local function g(name)
local v = rawget(_G, name)
if v == nil then v = _G[name] end
return v
end

local getTimeFn        = g("getTime")
local getValueFn       = g("getValue")
local getFieldInfoFn   = g("getFieldInfo")
local getSourceValueFn = g("getSourceValue")
local getVersionFn     = g("getVersion")
local modelTbl         = g("model")
local ioTbl            = g("io")
local dirTbl           = g("dir")
local osTbl            = g("os")
local mkdirFn          = g("mkdir")
local fstatFn          = g("fstat")
local bitmapTbl        = g("Bitmap")

Host.hasSourceValue = type(getSourceValueFn) == "function"
Host.hasLvgl        = type(g("lvgl")) == "table"








Host.TICKS_PER_SECOND = 100

function Host.now()
if not getTimeFn then return 0 end
local ok, t = pcall(getTimeFn)
if not ok then return 0 end
return tonumber(t) or 0
end

function Host.seconds(n)
return math.floor((tonumber(n) or 0) * Host.TICKS_PER_SECOND)
end







Host.lcdW = tonumber(g("LCD_W")) or 480
Host.lcdH = tonumber(g("LCD_H")) or 272

local radioName, versionString = nil, nil
if getVersionFn then
local ok, a, b = pcall(getVersionFn)
if ok then
radioName     = a
versionString = b
end
end
Host.radioName     = tostring(radioName or "unknown")
Host.versionString = tostring(versionString or "")








function Host.fieldId(name)
if not getFieldInfoFn then return nil, false end
local ok, info = pcall(getFieldInfoFn, name)
if not ok then return nil, false end
if type(info) ~= "table" or info.id == nil then


return nil, true
end
return info.id, true
end











function Host.read(source)
if source == nil then return nil, false, false end

if getSourceValueFn then
local ok, v, current, fresh = pcall(getSourceValueFn, source)
if not ok then return nil, false, false end
if type(v) == "table" then v = v.value end
if v == nil or current == false then
return nil, false, fresh ~= false
end
return tonumber(v), true, fresh ~= false
end

if not getValueFn then return nil, false, false end
local ok, v = pcall(getValueFn, source)
if not ok or v == nil then return nil, false, false end
if type(v) == "table" then v = v.value end
return tonumber(v), true, true
end





function Host.dateTime()
local fn = g("getDateTime")
if type(fn) == "function" then
local ok, t = pcall(fn)
if ok and type(t) == "table" and tonumber(t.year) then
return { year = tonumber(t.year) or 1970, mon = tonumber(t.mon) or 1,
day = tonumber(t.day) or 1, hour = tonumber(t.hour) or 0,
min = tonumber(t.min) or 0, sec = tonumber(t.sec) or 0 }
end
end
return { year = 1970, mon = 1, day = 1, hour = 0, min = 0, sec = 0 }
end












local PREC1 = g("PREC1") or 0x10
local PREC2 = g("PREC2") or 0x20

Host.PREC1, Host.PREC2 = PREC1, PREC2
Host.UNIT_VOLTS   = tonumber(g("UNIT_VOLTS"))   or 1
Host.UNIT_CELSIUS = tonumber(g("UNIT_CELSIUS")) or 11
Host.UNIT_RPMS    = tonumber(g("UNIT_RPMS"))    or 18
Host.UNIT_PERCENT = tonumber(g("UNIT_PERCENT")) or 13
Host.PLAY_NOW     = tonumber(g("PLAY_NOW"))     or 1

local function optional(name)
return function(...)
local fn = g(name)
if type(fn) ~= "function" then return false end
local ok = pcall(fn, ...)
return ok
end
end

Host.playNumber = optional("playNumber")
Host.playTone   = optional("playTone")
Host.playHaptic = optional("playHaptic")
Host.playFile   = optional("playFile")
















local FALLBACK_ADVANCE = 0.55

function Host.textWidth(text, font, lineHeight)
text = tostring(text or "")
if text == "" then return 0 end
local sizeText = type(lcd) == "table" and lcd.sizeText
if type(sizeText) == "function" then
local ok, w = pcall(sizeText, text, font or 0)
if ok and tonumber(w) and tonumber(w) > 0 then return math.floor(tonumber(w)) end
end
return math.floor(#text * (tonumber(lineHeight) or 0) * FALLBACK_ADVANCE)
end

Host.hasTextMeasurement = type(lcd) == "table" and type(lcd.sizeText) == "function"








local MAX_SENSOR_SLOTS = 60



function Host.sensorSlotUsed(i)
if type(modelTbl) ~= "table" or type(modelTbl.getSensor) ~= "function" then
return false
end
local ok, s = pcall(modelTbl.getSensor, i)
return ok and type(s) == "table" and s.name ~= nil and tostring(s.name) ~= ""
end

function Host.listSensors()
local out = {}
if type(modelTbl) ~= "table" or type(modelTbl.getSensor) ~= "function" then
return out
end
for i = 0, MAX_SENSOR_SLOTS - 1 do
local ok, s = pcall(modelTbl.getSensor, i)
if ok and type(s) == "table" then
local name = s.name and tostring(s.name) or ""
if name ~= "" then
out[#out + 1] = {
index = i,
name  = name,
unit  = tonumber(s.unit),
prec  = tonumber(s.prec),
}
end
end
end
return out
end












local WIDGET_DIR_CANDIDATES = {
"/WIDGETS/zelion/",     "/WIDGETS/Zelion/",     "/WIDGETS/ZELION/",
"/WIDGETS/ZelionDash/", "/WIDGETS/zeliondash/", "/WIDGETS/ZELIONDASH/",
"/WIDGETS/Zeliondash/", "/WIDGETS/ZelionPower/", "/WIDGETS/zelionpower/",
}

Host.WIDGET_PROBE_FILE = "logo_panel.png"
Host.widgetDirSource = "unknown"

local resolvedWidgetDir = nil


local function dirFromChunkSource()
local dbg = g("debug")
if type(dbg) ~= "table" or type(dbg.getinfo) ~= "function" then return nil end
local ok, info = pcall(dbg.getinfo, 1, "S")
if not ok or type(info) ~= "table" then return nil end
local src = tostring(info.source or "")
src = string.gsub(src, "^@", "")
local dir = string.match(src, "^(.*[/\\])[^/\\]*$")
if dir and dir ~= "" and string.find(dir, "WIDGETS") then return dir end
return nil
end

function Host.widgetDir()
if resolvedWidgetDir then return resolvedWidgetDir end

local fromChunk = dirFromChunkSource()
if fromChunk then
resolvedWidgetDir = fromChunk
Host.widgetDirSource = "chunk"
return resolvedWidgetDir
end

for _, d in ipairs(WIDGET_DIR_CANDIDATES) do
if Host.imageLoads(d .. Host.WIDGET_PROBE_FILE) then
resolvedWidgetDir = d
Host.widgetDirSource = "probe"
return d
end
end




resolvedWidgetDir = "/WIDGETS/ZelionDash/"
Host.widgetDirSource = "fallback"
return resolvedWidgetDir
end







function Host.listDir(path)
if type(dirTbl) ~= "function" then return nil end
local out = {}
local ok = pcall(function()
for name in dirTbl(path) do
out[#out + 1] = tostring(name)
if #out >= 32 then break end
end
end)
if not ok then return nil end
return out
end
















local probeCache = {}

function Host.probeImage(path)
local cached = probeCache[path]
if cached ~= nil then return cached end
local r = { fstat = false, io = false, bmp = false, size = nil, w = nil }
if fstatFn then
local ok, info = pcall(fstatFn, path)
if ok and info ~= nil then
r.fstat = true
r.size = tonumber(info.size)
end
end
if type(ioTbl) == "table" then
local f = ioTbl.open(path, "r")
if f then
r.io = true
pcall(ioTbl.close, f)
end
end
if type(bitmapTbl) == "table" and type(bitmapTbl.open) == "function" then
local ok, bmp = pcall(bitmapTbl.open, path)
if ok and bmp ~= nil then
r.bmp = true
if type(bitmapTbl.getSize) == "function" then
local sized, w = pcall(bitmapTbl.getSize, bmp)
if sized then r.w = tonumber(w) end
end
end




bmp = nil
if Host.collect then Host.collect() end
end
probeCache[path] = r
return r
end





function Host.modelName()
if type(modelTbl) ~= "table" or type(modelTbl.getInfo) ~= "function" then
return "MODEL"
end
local ok, info = pcall(modelTbl.getInfo)
local n = ok and info and info.name or nil
if not n or n == "" then return "MODEL" end
return tostring(n)
end









function Host.setTimer(index, fields)
if type(modelTbl) ~= "table" or type(modelTbl.setTimer) ~= "function" then
return false
end
if type(fields) ~= "table" then return false end
return (pcall(modelTbl.setTimer, index or 0, fields))
end

function Host.timer(index)
if type(modelTbl) ~= "table" or type(modelTbl.getTimer) ~= "function" then
return nil
end
local ok, t = pcall(modelTbl.getTimer, index or 0)
if not ok or type(t) ~= "table" then return nil end
return t
end





local READ_CHUNK     = 1024
local READ_MAX_BYTES = 64 * 1024





local function openFile(path, mode)
if type(ioTbl) ~= "table" or type(ioTbl.open) ~= "function" then return nil end
local ok, f = pcall(ioTbl.open, path, mode)
if not ok then return nil end
return f
end

function Host.exists(path)
if fstatFn then
local ok, info = pcall(fstatFn, path)
if ok and info ~= nil then return true end
end
if type(ioTbl) == "table" then
local f = openFile(path, "r")
if f then
pcall(ioTbl.close, f)
return true
end
end
return false
end












local imageProbeCache = {}

local function collect()
local gc = g("collectgarbage")
if type(gc) == "function" then pcall(gc) end
end

function Host.imageLoads(path)
local cached = imageProbeCache[path]
if cached ~= nil then return cached end
if type(bitmapTbl) ~= "table" or type(bitmapTbl.open) ~= "function" then
imageProbeCache[path] = false
return false
end
local result = false
local ok, bmp = pcall(bitmapTbl.open, path)
if ok and bmp ~= nil then
if type(bitmapTbl.getSize) ~= "function" then
result = true
else
local sized, w = pcall(bitmapTbl.getSize, bmp)
result = sized and tonumber(w) ~= nil and tonumber(w) > 0
end
end
bmp = nil
collect()
imageProbeCache[path] = result
return result
end

Host.collect = collect





function Host.resetImageProbes()
probeCache, imageProbeCache = {}, {}
end

function Host.imageExists(path)
if Host.imageLoads(path) then return true end
return Host.exists(path)
end










function Host.readFile(path)
if type(ioTbl) ~= "table" then return nil end
local f = openFile(path, "r")
if not f then return nil end
local parts, total, truncated = {}, 0, false
local ok = pcall(function()
while true do
local chunk = ioTbl.read(f, READ_CHUNK)
if chunk == nil or chunk == "" then break end
total = total + #chunk
if total > READ_MAX_BYTES then truncated = true; break end
parts[#parts + 1] = chunk
if #chunk < READ_CHUNK then break end
end
end)
pcall(ioTbl.close, f)
if not ok then return nil end
return table.concat(parts), truncated
end

Host.READ_MAX_BYTES = READ_MAX_BYTES



local function writeDirect(path, content)
if type(ioTbl) ~= "table" then return false end
local f = openFile(path, "w")
if not f then return false end
local called, result = pcall(ioTbl.write, f, content)
local closed = pcall(ioTbl.close, f)
return called and result ~= nil and result ~= false and closed
end

local renameFn = (type(dirTbl) == "table" and dirTbl.rename)
or (type(osTbl) == "table" and osTbl.rename)
local deleteFn = (type(dirTbl) == "table" and dirTbl.del)
or (type(osTbl) == "table" and osTbl.remove)






local function tryRename(from, to)
if not renameFn then return false end
pcall(renameFn, from, to)
return Host.exists(to) and not Host.exists(from)
end



Host.rename = tryRename

local function tryDelete(path)
if not deleteFn then return false end
pcall(deleteFn, path)
return not Host.exists(path)
end








function Host.writeFile(path, content, keepBackup)
content = content or ""
if not renameFn then



if keepBackup then
local old = Host.readFile(path)
if old and old ~= "" then writeDirect(path .. ".bak", old) end
end
return writeDirect(path, content)
end

local tmp, backup = path .. ".tmp", path .. ".bak"
tryDelete(tmp)
if not writeDirect(tmp, content) then
tryDelete(tmp)
return false
end

local hadExisting = Host.exists(path)
local movedExisting = false
if hadExisting then
tryDelete(backup)
movedExisting = tryRename(path, backup)
if not movedExisting then
tryDelete(tmp)
return false
end
end

if tryRename(tmp, path) then
if movedExisting and not keepBackup then tryDelete(backup) end
return true
end

if movedExisting then tryRename(backup, path) end
tryDelete(tmp)
return false
end












Host.MKDIR_OK, Host.MKDIR_EXISTS = 0, 8

function Host.mkdir(path)
if type(mkdirFn) ~= "function" then return false end




path = string.gsub(tostring(path or ""), "/+$", "")
if path == "" then return false end
local ok, res = pcall(mkdirFn, path)
if not ok then return false end
res = tonumber(res)


if res == nil then return true end
return res == Host.MKDIR_OK or res == Host.MKDIR_EXISTS
end

return Host

end

end)()
factory(ZD)
end


do
local factory = (function()



















return function(ZD)

local Roles = {}
ZD.Roles = Roles





local function unit(name, fallback)
local v = rawget(_G, name)
if v == nil then v = _G[name] end
if v == nil then v = fallback end
return v
end

local U_VOLTS   = unit("UNIT_VOLTS", 1)
local U_AMPS    = unit("UNIT_AMPS", 2)
local U_CELSIUS = unit("UNIT_CELSIUS", 11)
local U_PERCENT = unit("UNIT_PERCENT", 13)
local U_MAH     = unit("UNIT_MAH", 14)
local U_RPMS    = unit("UNIT_RPMS", 18)

Roles.unitIds = {
volts = U_VOLTS, amps = U_AMPS, celsius = U_CELSIUS,
percent = U_PERCENT, mah = U_MAH, rpm = U_RPMS,
}










Roles.order = {
"headspeed", "tailSpeed",
"packVoltage", "cellVoltage", "cellCount", "batteryPercent",
"current", "capacity", "power",
"becVoltage", "escTemperature", "mcuTemperature",
"governor", "armFlags", "throttle", "batteryProfile",
"pidProfile", "rateProfile", "armDisable",
"escSignature", "escStatus",
"linkQuality", "rssi1", "rssi2",
"txVoltage", "flightMode",
}

Roles.defs = {
headspeed = {
label = "Headspeed",
names = { "Hspd", "HSpd", "RPM", "Rpm", "NR", "Hspeed" },
unit = U_RPMS, min = 0, max = 100000, track = "max",
},
tailSpeed = {
label = "Tail speed",
names = { "Tspd", "TSpd", "TailRPM" },
unit = U_RPMS, min = 0, max = 100000, track = "max",
},

packVoltage = {
label = "Pack voltage",
names = { "Vbat", "VBat", "RxBt", "A2", "Batt" },


unit = U_VOLTS, min = 0, max = 72, track = "min",
},
cellVoltage = {
label = "Cell voltage",
names = { "Vcel", "VCel", "Cels", "CelV" },
unit = U_VOLTS, min = 0, max = 4.5, track = "min",
},
cellCount = {
label = "Cell count",
names = { "Cel#", "Cels#", "CellCount" },
min = 1, max = 16, int = true, slow = true,
},
batteryPercent = {
label = "Battery %",
names = { "Bat%", "Fuel", "Bat" },
unit = U_PERCENT, min = 0, max = 100, track = "min",
},

current = {
label = "Current",
names = { "Curr", "Cur", "A1" },

unit = U_AMPS, min = -500, max = 1000, track = "max",
},
capacity = {
label = "Capacity used",
names = { "Capa", "mAh", "Used" },
unit = U_MAH, min = 0, max = 100000, track = "max",
},
power = {
label = "Power",
names = { "Pwr", "Watt", "Power" },
min = 0, max = 100000, track = "max",
},

becVoltage = {
label = "BEC voltage",
names = { "Vbec", "VBec", "Bec" },
unit = U_VOLTS, min = 0, max = 30, track = "min",
},
escTemperature = {
label = "ESC temp",
names = { "Tesc", "TEsc", "Temp", "Tmp1", "Tmp" },
unit = U_CELSIUS, min = -40, max = 250, track = "max", slow = true,
},
mcuTemperature = {
label = "MCU temp",
names = { "Tmcu", "TMcu", "Tmp2" },
unit = U_CELSIUS, min = -40, max = 250, track = "max", slow = true,
},

governor = {
label = "Governor",
names = { "Gov", "GOV" },
min = 0, max = 15, int = true,
},
armFlags = {
label = "Arm flags",
names = { "ARM", "Arm" },
min = 0, max = 255, int = true,
},
throttle = {
label = "Throttle",
names = { "Thr", "Thro", "THR" },
unit = U_PERCENT, min = -100, max = 100, track = "max",
},




escSignature = {
label = "ESC vendor",
names = { "Esc#", "ESC#", "EscN" },
min = 0, max = 255, int = true, slow = true,
},
escStatus = {
label = "ESC status",
names = { "EscF", "ESCF", "EscS" },


min = 0, max = 4294967295, int = true,
},

batteryProfile = {
label = "Battery profile",
names = { "BAT#", "Bat#", "Prof" },
min = 0, max = 99, int = true, slow = true,
},





pidProfile = {
label = "PID profile",
names = { "PID#", "Pid#" },
min = 1, max = 6, int = true, slow = true,
},
rateProfile = {
label = "Rate profile",
names = { "RTE#", "Rte#" },
min = 1, max = 6, int = true, slow = true,
},



armDisable = {
label = "Arming blocks",
names = { "ARMD", "Armd" },
min = 0, max = 4294967295, int = true, slow = true,
},

linkQuality = {
label = "Link quality",
names = { "RQly", "RQLY", "LQ", "TQly" },
unit = U_PERCENT, min = 0, max = 100, track = "min",
},
rssi1 = {
label = "RSSI 1",
names = { "1RSS", "RSSI", "RSS1" },
min = -130, max = 20, track = "min",
},
rssi2 = {
label = "RSSI 2",
names = { "2RSS", "RSS2" },
min = -130, max = 20, track = "min",
},

txVoltage = {
label = "TX battery",
names = { "tx-voltage", "TxBt", "txbatt" },
unit = U_VOLTS, min = 0, max = 20, slow = true,
},
flightMode = {
label = "Flight mode",
names = { "FM", "FlightMode" },
min = 0, max = 8, int = true,
},
}




Roles.important = {
headspeed = true, packVoltage = true, current = true,
batteryPercent = true, escTemperature = true, governor = true,
}

function Roles.get(name)
return Roles.defs[name]
end







function Roles.isSane(role, value)
local def = Roles.defs[role]
if not def or value == nil then return false end
local v = tonumber(value)
if v == nil then return false end
if def.min and v < def.min then return false end
if def.max and v > def.max then return false end
if def.int and v ~= math.floor(v) then return false end

local P = ZD.Profiles
local w = P and P.window(role)
if w then
if (w.min and v < w.min) or (w.max and v > w.max) then



P.noteRejection(role)
return false
end
P.noteAccept(role)
end
return true
end

return Roles

end

end)()
factory(ZD)
end


do
local factory = (function()





















return function(ZD)

local Host  = ZD.Host
local Roles = ZD.Roles

local Config = {}
ZD.Config = Config



function Config.path()
return Host.widgetDir() .. "sensors.cfg"
end

local function trim(s)
return (string.gsub(tostring(s or ""), "^%s*(.-)%s*$", "%1"))
end




Config.SETTINGS_SECTION = "battery"









Config.NAME_KEY = "craftName"


Config.CELLS_PREFIX = "cells:"








Config.sectionSettings = {}


Config.names = {}




local SETTINGS = {
cellFull = { default = 4.00, min = 3.00, max = 4.50 },
cellMin  = { default = 3.30, min = 2.50, max = 4.00 },


alertCell = { default = 3.40, min = 2.80, max = 4.10 },
alertEsc  = { default = 110,  min = 40,   max = 200 },


reservePct = { default = 20, min = 0, max = 60 },
}








Config.explicit = {}




local function rangeProblem(lineNo, key, value, spec)
if not tonumber(value) and string.find(value, "[#;]") then
return string.format("line %d: put the comment on its own line", lineNo)
end
return string.format("line %d: %s must be %.2f..%.2f", lineNo, key,
spec.min, spec.max)
end

function Config.parse(text)
local sections, problems = {}, {}
local settings = {}
local explicit = {}
local names = {}
local scoped = {}
for k, spec in pairs(SETTINGS) do settings[k] = spec.default end
if not text or text == "" then
Config.explicit, Config.names = explicit, names
Config.sectionSettings = scoped
return sections, problems, settings
end

local current = "*"
sections[current] = sections[current] or {}
local lineNo = 0





text = string.gsub(text, "^\239\187\191", "")

for rawLine in string.gmatch(text, "[^\r\n]*") do
lineNo = lineNo + 1






local first = string.match(rawLine, "^%s*(%S)")
if first and first ~= "#" and first ~= ";" then
local line = trim(rawLine)
local section = string.match(line, "^%[(.+)%]$")
if section then
current = string.lower(trim(section))

if current ~= Config.SETTINGS_SECTION then
sections[current] = sections[current] or {}
end
else
local key, value = string.match(line, "^([^=]+)=(.*)$")
key   = trim(key)
value = trim(value)
if key == "" or value == "" then
problems[#problems + 1] =
string.format("line %d: expected 'role = sensor'", lineNo)
elseif current == Config.SETTINGS_SECTION then
local spec = SETTINGS[key]
local n = tonumber(value)
if not spec then
problems[#problems + 1] =
string.format("line %d: unknown [battery] setting '%s'", lineNo, key)
elseif not n or n < spec.min or n > spec.max then
problems[#problems + 1] =
rangeProblem(lineNo, key, value, spec)
else
settings[key] = n
explicit[key] = true
end
elseif key == Config.NAME_KEY then
names[current] = value
elseif SETTINGS[key] then



local spec = SETTINGS[key]
local n = tonumber(value)
if not n or n < spec.min or n > spec.max then
problems[#problems + 1] =
rangeProblem(lineNo, key, value, spec)
else
scoped[current] = scoped[current] or {}
scoped[current][key] = n
end
elseif not Roles.get(key) then
problems[#problems + 1] =
string.format("line %d: unknown role '%s'", lineNo, key)
else
sections[current][key] = value
end
end
end
end

if settings.cellMin >= settings.cellFull then
problems[#problems + 1] = "cellMin must be below cellFull"
settings.cellMin  = SETTINGS.cellMin.default
settings.cellFull = SETTINGS.cellFull.default
explicit.cellMin, explicit.cellFull = nil, nil
end






for key, vals in pairs(scoped) do
if vals.cellMin or vals.cellFull then
local lo = vals.cellMin or settings.cellMin
local hi = vals.cellFull or settings.cellFull
if lo >= hi then
problems[#problems + 1] =
string.format("[%s]: cellMin must be below cellFull", key)
vals.cellMin, vals.cellFull = nil, nil
end
end
end

Config.explicit, Config.names = explicit, names
Config.sectionSettings = scoped
return sections, problems, settings
end

Config.sections = {}
Config.problems = {}
Config.settings = {}
Config.loaded   = false



Config.present  = false





Config.baseSettings = {}
Config.baseExplicit = {}




Config.scopeModel, Config.scopeCraft, Config.scopeCells = nil, nil, nil










function Config.applyScope()
local settings, explicit = {}, {}
for k, v in pairs(Config.baseSettings) do settings[k] = v end
for k, v in pairs(Config.baseExplicit) do explicit[k] = v end
for _, key in ipairs(Config.keysFor(Config.scopeModel, Config.scopeCraft,
Config.scopeCells)) do
local vals = key and Config.sectionSettings[string.lower(trim(key))]
if vals then
for k, v in pairs(vals) do
settings[k] = v




explicit[k] = true
end
end
end
Config.settings, Config.explicit = settings, explicit
end



function Config.scope(modelName, craftName, cells)
if not Config.loaded then Config.load() end
Config.scopeModel, Config.scopeCraft, Config.scopeCells =
modelName, craftName, cells
Config.applyScope()
end




function Config.setting(name)
if not Config.loaded then Config.load() end
local v = Config.settings[name]
if v ~= nil then return v end
return SETTINGS[name] and SETTINGS[name].default
end




local parsed = nil

function Config.load()
Config.sections = {}
Config.problems = {}
Config.loaded   = true
Config.present  = false
local text = Host.readFile(Config.path())
if text and parsed and parsed.text == text then
Config.sections, Config.problems = parsed.sections, parsed.problems
Config.names, Config.sectionSettings = parsed.names, parsed.scoped
Config.baseSettings, Config.baseExplicit = parsed.settings, parsed.explicit
Config.applyScope()
Config.present = true
return true
end
if not text then


local _, _, defaults = Config.parse(nil)
Config.baseSettings, Config.baseExplicit = defaults, {}
Config.applyScope()
return false
end
local sections, problems, settings = Config.parse(text)
Config.sections, Config.problems = sections, problems
Config.baseSettings, Config.baseExplicit = settings, Config.explicit
parsed = { text = text, sections = sections, problems = problems,
names = Config.names, scoped = Config.sectionSettings,
settings = settings, explicit = Config.explicit }
Config.applyScope()
Config.present = true
return true
end




















function Config.appliedFor(modelName, craftName, cells)
if not Config.loaded then Config.load() end




local names, count = {}, 0
local seen = {}
local function take(key, shown)
key = string.lower(trim(key or ""))
if key == "" or seen[key] then return end
local sect = Config.sections[key]
local n = 0
if sect then for _ in pairs(sect) do n = n + 1 end end

if Config.names[key] then n = n + 1 end

local vals = Config.sectionSettings[key]
if vals then for _ in pairs(vals) do n = n + 1 end end
if n == 0 then return end
seen[key] = true
names[#names + 1] = shown
count = count + n
end
take(modelName, tostring(modelName))
if cells then
local k = Config.CELLS_PREFIX .. tostring(cells)
take(k, k)
end
if craftName then take(craftName, tostring(craftName)) end
take("*", "*")










local n = 0
for _ in pairs(Config.baseExplicit) do n = n + 1 end
if n > 0 then
names[#names + 1] = "battery"
count = count + n
end
return names, count
end



















local function keysFor(modelName, craftName, cells)
local keys = { "*", modelName }
if cells then keys[#keys + 1] = Config.CELLS_PREFIX .. tostring(cells) end
keys[#keys + 1] = craftName
return keys
end

Config.keysFor = keysFor

function Config.overridesFor(modelName, craftName, cells)
if not Config.loaded then Config.load() end
local out = {}
for _, key in ipairs(keysFor(modelName, craftName, cells)) do
local sect = key and Config.sections[string.lower(trim(key))]
if sect then
for role, sensor in pairs(sect) do out[role] = sensor end
end
end
return out
end



function Config.nameFor(modelName, craftName, cells)
if not Config.loaded then Config.load() end
local found = nil
for _, key in ipairs(keysFor(modelName, craftName, cells)) do
local n = key and Config.names[string.lower(trim(key))]
if n and n ~= "" then found = n end
end
return found
end

return Config

end

end)()
factory(ZD)
end


do
local factory = (function()
























return function(ZD)

local Config = ZD.Config
local Host   = ZD.Host

local Profiles = {}
ZD.Profiles = Profiles

Profiles.AUTO, Profiles.LARGE, Profiles.SMALL = 0, 1, 2




Profiles.defs = {
[Profiles.LARGE] = {
id    = "rotorflight",
label = "Rotorflight",
note  = "6S and up",
windows = {
headspeed   = { max =   4000 },
packVoltage = { max =     72 },
current     = { max =    400 },
capacity    = { max =  20000 },
power       = { max =  20000 },
},

spinUp = 250, spinDown = 100,
settings = { alertEsc = 110 },
},
[Profiles.SMALL] = {
id    = "osf03",
label = "OMPHOBBY OSF03",
note  = "2S-3S",
windows = {
headspeed   = { max =  12000 },
packVoltage = { max =   13.5 },
current     = { max =     80 },
capacity    = { max =   3000 },
power       = { max =   1000 },
},

spinUp = 1000, spinDown = 400,

settings = { alertEsc = 90 },
},
}




Profiles.AUTO_VOLTS = 15

Profiles.selected = Profiles.AUTO
Profiles.detected = nil









Profiles.SETTLE = Host.seconds(3)

local firstSeen, peakVolts = nil, nil

function Profiles.observe(volts, ok, now)
if Profiles.detected ~= nil then return end
if not ok then return end
volts = tonumber(volts)
if volts == nil or volts <= 0 then return end

now = now or Host.now()
if firstSeen == nil then firstSeen = now end
if peakVolts == nil or volts > peakVolts then peakVolts = volts end
if (now - firstSeen) < Profiles.SETTLE then return end

Profiles.detected =
(peakVolts >= Profiles.AUTO_VOLTS) and Profiles.LARGE or Profiles.SMALL
end









Profiles.REJECTS_BEFORE_REDETECT = 20






local rejectStreak = {}

function Profiles.noteRejection(role)



if Profiles.selected ~= Profiles.AUTO then return end
if Profiles.detected == nil then return end
local n = (rejectStreak[role] or 0) + 1
rejectStreak[role] = n
if n >= Profiles.REJECTS_BEFORE_REDETECT then
Profiles.redetections = (Profiles.redetections or 0) + 1
Profiles.reset()
end
end

function Profiles.noteAccept(role)
rejectStreak[role] = 0
end



function Profiles.reset()
Profiles.detected = nil
firstSeen, peakVolts = nil, nil
rejectStreak = {}
end

function Profiles.set(n)
n = tonumber(n)
if n ~= Profiles.LARGE and n ~= Profiles.SMALL then n = Profiles.AUTO end
if n ~= Profiles.selected then
Profiles.selected = n
Profiles.reset()
end
end





function Profiles.current()
if Profiles.selected ~= Profiles.AUTO then
return Profiles.defs[Profiles.selected]
end
if Profiles.detected ~= nil then return Profiles.defs[Profiles.detected] end
return nil
end




function Profiles.how()
if Profiles.selected ~= Profiles.AUTO then return "set" end
if Profiles.detected ~= nil then



if (Profiles.redetections or 0) > 0 then return "auto*" end
return "auto"
end
return "waiting"
end

Profiles.redetections = 0

function Profiles.label()
local p = Profiles.current()
if not p then return "--" end
return p.label
end






function Profiles.window(role)
local sel, p = Profiles.selected, nil
if sel ~= Profiles.AUTO then
p = Profiles.defs[sel]
elseif Profiles.detected ~= nil then
p = Profiles.defs[Profiles.detected]
end
if not p then return nil end
return p.windows[role]
end

function Profiles.spin()
local p = Profiles.current()
if not p then return nil, nil end
return p.spinUp, p.spinDown
end



function Profiles.setting(name)
if Config.explicit and Config.explicit[name] then
return Config.setting(name)
end
local p = Profiles.current()
if p and p.settings[name] ~= nil then return p.settings[name] end
return Config.setting(name)
end

return Profiles

end

end)()
factory(ZD)
end


do
local factory = (function()
















return function(ZD)

local Host   = ZD.Host
local Roles  = ZD.Roles
local Config = ZD.Config

local Sensors = {}
ZD.Sensors = Sensors




local REPROBE_INTERVAL = Host.seconds(1)







local REPROBE_MISSES = 5
local REPROBE_SLOW   = Host.seconds(15)
local probeMisses    = 0
local nextSlot       = 0




local dropped        = {}


Sensors.bindings   = {}
Sensors.unresolved = {}
Sensors.overrides  = {}
Sensors.disabled   = {}
Sensors.modelName  = nil








local OFF_VALUES = { off = true, none = true, no = true, ["-"] = true }

local lastProbe = -1e9

local function lower(s) return string.lower(tostring(s or "")) end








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



local function claimedNames()
local claimed = {}
for _, b in pairs(Sensors.bindings) do
if b and b.name then claimed[lower(b.name)] = true end
end
return claimed
end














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

if match then return nil end
match = s
end
end
if not match then return nil end
local id = tryName(match.name)
if id == nil then return nil end
return { id = id, name = match.name, how = "unit" }
end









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



function Sensors.reload(modelName, craftName, cells)
Sensors.modelName = modelName or Host.modelName()
Sensors.craftName = craftName
Sensors.cells     = cells
Sensors.overrides = Config.overridesFor(Sensors.modelName, craftName, cells)





Config.scope(Sensors.modelName, craftName, cells)
probeMisses, dropped = 0, {}
Sensors.resolve(true)




lastProbe = Host.now()
end

function Sensors.service(now)
now = now or Host.now()
if #Sensors.unresolved == 0 then return end
if (now - lastProbe) < REPROBE_INTERVAL then return end
if probeMisses >= REPROBE_MISSES and next(dropped) == nil
and (now - lastProbe) < REPROBE_SLOW then

if not Host.sensorSlotUsed(nextSlot) then
lastProbe = now - REPROBE_SLOW + REPROBE_INTERVAL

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


return true
end
















function Sensors.read(role)
local binding = Sensors.bindings[role]
if not binding then return nil, "unbound" end

local value, current = Host.read(binding.id)
if value == nil or not current then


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


off       = Sensors.disabled[role] == true,
important = Roles.important[role] == true,
}
end
return rows
end

return Sensors

end

end)()
factory(ZD)
end


do
local factory = (function()





















return function(ZD)

local Host = ZD.Host

local RF2 = {}
ZD.RF2 = RF2




local FLIGHT_STATS_MIN_API = 12.09



local REGISTER_RETRY = Host.seconds(5)

RF2.registered   = false
RF2.linkState    = nil
RF2.connected    = nil
RF2.apiVersion   = nil
RF2.craftName    = nil

RF2.totalFlights       = nil
RF2.totalFlightSeconds = nil
RF2.totalDistanceM     = nil


RF2.statsStatus = "none"

local lastAttempt = -1e9






local polledApi = nil

local polledCraft = nil

local function rf2Table()
local t = rawget(_G, "rf2")
if type(t) ~= "table" then return nil end
return t
end

function RF2.available()
return rf2Table() ~= nil
end





local function statValue(stats, field)
local entry = stats and stats[field]
if type(entry) ~= "table" then return nil end
return tonumber(entry.value)
end

local function onReceivedStats(_, stats)
local flights = statValue(stats, "stats_total_flights")
if flights == nil then

RF2.statsStatus = "error"
return
end
RF2.totalFlights       = flights
RF2.totalFlightSeconds = statValue(stats, "stats_total_time_s")
RF2.totalDistanceM     = statValue(stats, "stats_total_dist_m")
RF2.statsStatus        = "ok"
end

local function requestFlightStats()
local rf2 = rf2Table()
if not rf2 then return end

local api = tonumber(rf2.apiVersion)
RF2.apiVersion = api
if api == nil then


return
end
if api < FLIGHT_STATS_MIN_API then
RF2.statsStatus = "unsupported"
return
end

local ok, api_module = pcall(rf2.useApi, "mspFlightStats")
if not ok or type(api_module) ~= "table"
or type(api_module.read) ~= "function" then
RF2.statsStatus = "error"
return
end

RF2.statsStatus = "pending"
if not pcall(api_module.read, onReceivedStats, nil) then
RF2.statsStatus = "error"
end
end

RF2.requestFlightStats = requestFlightStats





local function clearFcData()
RF2.totalFlights       = nil
RF2.totalFlightSeconds = nil
RF2.totalDistanceM     = nil
RF2.craftName          = nil
RF2.apiVersion         = nil
RF2.statsStatus        = "none"
end

local function handleStateChange(newState)
RF2.linkState = newState

if newState == "disconnected" then
RF2.connected = false
clearFcData()


local tbl = rf2Table()
polledApi = tbl and tonumber(tbl.apiVersion) or nil
polledCraft = tbl and tbl.modelName or nil
return
end

RF2.connected = true
local rf2 = rf2Table()
if rf2 then
RF2.craftName  = rf2.modelName
RF2.apiVersion = tonumber(rf2.apiVersion)
end



if newState == "connected" or newState == "disarmed" then
requestFlightStats()
end
end





RF2.proxy = {
onStateChanged = function(_, newState)
handleStateChange(newState)
end,
}







function RF2.service(now)
now = now or Host.now()

if not RF2.registered then
if (now - lastAttempt) < REGISTER_RETRY then return end
lastAttempt = now
local tbl = rf2Table()
if not tbl or type(tbl.registerWidget) ~= "function" then return end
if not pcall(tbl.registerWidget, RF2.proxy) then return end
RF2.registered = true
end












local rf2 = rf2Table()
if not rf2 then return end











local api   = tonumber(rf2.apiVersion)
local craft = rf2.modelName
if api == polledApi and craft == polledCraft then return end
polledApi, polledCraft = api, craft

if api ~= nil then
RF2.apiVersion = api
RF2.connected  = true
RF2.craftName  = craft
requestFlightStats()
else

RF2.connected = false
clearFcData()
end
end













function RF2.status()
if not RF2.available() then


return "not installed", "optional", "unbound"
end
if not RF2.registered then
return "found, not registered", "waiting", "insane"
end

local detail = RF2.craftName or "registered"
if RF2.apiVersion then
detail = detail .. string.format("  api %.2f", RF2.apiVersion)
end

if RF2.connected == false then return detail, "no link", "unbound" end
if RF2.connected == nil then return detail, "waiting", "unbound" end
return detail, RF2.linkState or "connected", "ok"
end




function RF2.statsText()
if not RF2.available() then return "--", "off", "unbound" end
if RF2.statsStatus == "unsupported" then
return "needs MSP API 12.09", "too old", "unbound"
end
if RF2.statsStatus == "ok" then
local s = string.format("%d flights", RF2.totalFlights or 0)
local secs = tonumber(RF2.totalFlightSeconds)
if secs then
s = s .. string.format(", %dh %02dm",
math.floor(secs / 3600),
math.floor((secs % 3600) / 60))
end
return s, "ok", "ok"
end
if RF2.statsStatus == "error" then return "no usable reply", "FAILED", "insane" end
return "--", RF2.statsStatus, "unbound"
end

function RF2.reset()
RF2.registered = false
RF2.linkState  = nil
RF2.connected  = nil
lastAttempt    = -1e9
polledApi      = nil
polledCraft    = nil
clearFcData()
end

return RF2

end

end)()
factory(ZD)
end


do
local factory = (function()













return function(ZD)

local Host    = ZD.Host
local Roles   = ZD.Roles
local Sensors = ZD.Sensors
local Config  = ZD.Config
local RF2     = ZD.RF2

local State = {}
ZD.State = State






State.linkConnected = nil



State.SERVICE_INTERVAL = Host.seconds(0.1)


State.values     = {}
State.modelName  = nil
State.armed      = false
State.holdActive = false



State.flightSeconds   = 0
State.sessionStarted  = false








State.startPackVoltage = nil
State.startCellVoltage = nil


State.craft = nil


State.cellsSeen = nil

local cellsPending = false


local servicePasses = 0
local SLOW_EVERY = 5



State.pack = nil


















State.packStale = true




local PACK_UNSEEN = {}
local lastPack = PACK_UNSEEN



State.restPackVoltage = nil
State.restCellVoltage = nil
State.lastServiceTick = -1e9

local lastSecondTick = nil
local restPack, restCell = nil, nil
local currentSum, currentCount = 0, 0





local spunUp, belowSince = false, nil


















































State.COLLAPSE_FALL_CELL = 0.8

State.FALL_EPSILON       = 0.05




State.ARMED_SETTLE       = Host.seconds(0.3)
State.VOLT_SETTLE        = Host.seconds(3)



State.MIN_PLAUSIBLE_CELL = 1.0


State.supplyCollapsed = false


State.powerLost = false








local function recordExtreme(s, value)
if not s.hasExtremes then
s.min, s.max, s.hasExtremes = value, value, true
return
end



if value > s.max then s.max = value end
if value < s.min then s.min = value end
end

local function blank()
return { value = nil, valid = false, status = "unbound",
min = nil, max = nil, hasExtremes = false }
end

local function slot(role)
local s = State.values[role]
if not s then
s = blank()
State.values[role] = s
end
return s
end







function State.get(role)
local s = State.values[role]
if not s then return nil, false end
return s.value, s.valid
end

function State.num(role, default)
local s = State.values[role]
if not s or not s.valid then return default or 0 end
return s.value
end

function State.valid(role)
local s = State.values[role]
return s ~= nil and s.valid
end

function State.status(role)
local s = State.values[role]
return s and s.status or "unbound"
end

function State.max(role)
local s = State.values[role]
if not s or not s.hasExtremes then return nil end
return s.max
end

function State.min(role)
local s = State.values[role]
if not s or not s.hasExtremes then return nil end
return s.min
end





function State.resetExtremes()
for role, s in pairs(State.values) do
s.min = nil
s.max = nil
s.hasExtremes = false
end
end



function State.avgCurrent()
if currentCount == 0 then return nil end
return currentSum / currentCount
end



function State.trusted(role)
local s = State.values[role]
return s ~= nil and s.valid == true and s.trusted ~= false
end

function State.resetSession()
State.resetExtremes()
currentSum, currentCount = 0, 0
State.startPackVoltage, State.startCellVoltage = nil, nil
spunUp, belowSince = false, nil
latch = {}
cellsCache = nil
State.supplyCollapsed, State.powerLost = false, false
State.flightSeconds  = 0
State.sessionStarted = false
lastSecondTick = nil
end





function State.craftName()
local n = RF2.craftName
if type(n) ~= "string" or n == "" then return nil end
return n
end















function State.namedAircraft()
return State.craftName()
or ZD.Config.nameFor(Host.modelName(), nil, State.cells())
end

function State.aircraft()
return State.namedAircraft() or Host.modelName()
end

function State.reloadModel()
local name = Host.modelName()
State.modelName = name
State.craft     = State.craftName()
State.cellsSeen = State.cells()
cellsPending = false
servicePasses = 0
State.values = {}
Sensors.reload(name, State.craft, State.cellsSeen)

ZD.Profiles.reset()
State.resetSession()



State.packStale = true
lastPack = PACK_UNSEEN
end







local GOV_STATES = {
[0]="OFF", [1]="IDLE", [2]="SPOOLUP", [3]="RECOVERY", [4]="ACTIVE",
[5]="THR-OFF", [6]="LOST-HS", [7]="AUTOROT", [8]="BAILOUT", [9]="BYPASS",
}

State.GOV_STATES = GOV_STATES



function State.governorText()
local g, ok = State.get("governor")
if not ok then return "--" end
return GOV_STATES[math.floor(g)] or "UNKNOWN"
end
























local GOV_PARKED = { OFF = true, IDLE = true }


function State.rotorStopped()
local hs, hsOk = State.get("headspeed")
if hsOk then
local _, spinDown = ZD.Profiles.spin()
return hs < (spinDown or State.SPIN_DOWN), "headspeed"
end
if State.valid("governor") then
return GOV_PARKED[State.governorText()] == true, "governor"
end
if State.armSource == "telemetry" then
return not State.armed, "arm flags"
end



if not (State.valid("packVoltage") or State.valid("cellVoltage")
or State.valid("current") or State.valid("batteryPercent")) then
return true, "no telemetry"
end
return false, "no rotor data"
end



State.holdSwitch  = false


State.holdRefused = nil

local function applyHold(requested)
State.holdSwitch = requested
if not requested then
State.holdActive, State.holdRefused = false, nil
return
end
local stopped, why = State.rotorStopped()
State.holdActive = stopped
if stopped then
State.holdRefused = nil
elseif why == "no rotor data" then
State.holdRefused = why
else
State.holdRefused = "rotor turning"
end
end








local function armedFromFlags(flags)
if flags == nil then return nil end
return (math.floor(flags) % 2) == 1
end




State.armSwitch = nil







State.armInvert = false













State.SPIN_UP        = 250
State.SPIN_DOWN      = 100
State.LANDED_SECONDS = 5

local function spinThresholds()
local up, down = ZD.Profiles.spin()
return up or State.SPIN_UP, down or State.SPIN_DOWN
end

local function armedFromRotor(now)
local hs, ok = State.get("headspeed")
if not ok then

return spunUp
end
local spinUp, spinDown = spinThresholds()
if hs >= spinUp then
spunUp, belowSince = true, nil
elseif spunUp and hs < spinDown then
if belowSince == nil then belowSince = now end
if (now - belowSince) >= Host.seconds(State.LANDED_SECONDS) then
spunUp, belowSince = false, nil
end
else
belowSince = nil
end
return spunUp
end

local function readArmed(now)
local flags, status = Sensors.read("armFlags")
if status == "ok" then
local a = armedFromFlags(flags)
if a ~= nil then return a, "telemetry" end
end
if State.armSwitch and State.armSwitch ~= 0 then
local v = Host.read(State.armSwitch)
if v ~= nil then
local on = v > 0
if State.armInvert then on = not on end
return on, State.armInvert and "switch (inv)" or "switch"
end
end
if State.valid("headspeed") or spunUp then
return armedFromRotor(now or Host.now()), "rotor"
end
return false, "none"
end

State.armSource = "none"









local cellsCache = nil

function State.cells()
local n, ok = State.get("cellCount")
if ok and n and n >= 1 then
cellsCache = math.floor(n + 0.5)
return cellsCache
end
local pack, pOk = State.get("packVoltage")
local cell, cOk = State.get("cellVoltage")
if pOk and cOk and pack and cell and cell > State.MIN_PLAUSIBLE_CELL then
local guess = math.floor(pack / cell + 0.5)
if guess >= 1 and guess <= 16 then cellsCache = guess end
end
return cellsCache
end


local latch = {}






local function latchVoltage(role, raw, scale, now)
local eps    = State.FALL_EPSILON       * scale
local total  = State.COLLAPSE_FALL_CELL * scale
local floor  = State.MIN_PLAUSIBLE_CELL * scale
local settle = State.armed and State.ARMED_SETTLE or State.VOLT_SETTLE

local L = latch[role]
if not L then L = {}; latch[role] = L end
L.staleSince = nil



if raw < floor then
L.run = nil
State.supplyCollapsed = true
return nil, false
end

local held = L.held
if held == nil then
L.held, L.run = raw, nil
return raw, true
end


if raw >= held - eps then
L.held, L.run = raw, nil
return raw, true
end

local run = L.run
if run == nil then
L.run = { from = held, last = raw, t = now }
return raw, false
end
if raw < run.last - eps then
run.last, run.t = raw, now
end


if (run.from - raw) > total then
State.supplyCollapsed = true
return nil, false
end

if (now - run.t) >= settle then
L.held, L.run = raw, nil
return raw, true
end
return raw, false
end




local function forgetIfStale(role, now)
local L = latch[role]
if not L or L.held == nil then return end
if L.staleSince == nil then L.staleSince = now; return end
if (now - L.staleSince) >= State.VOLT_SETTLE then latch[role] = nil end
end




local function voltScale(role)
if role == "cellVoltage" then return 1 end
if role == "packVoltage" then return State.cells() end
return nil
end

local function sampleRole(role, now)
local s = slot(role)
local value, status = Sensors.read(role)
s.status = status

local trusted = true
local scale = voltScale(role)
if scale then
now = now or Host.now()
if status == "ok" then
local kept, ok = latchVoltage(role, value, scale, now)
if kept == nil then


s.value, s.valid, s.status, s.trusted = nil, false, "collapsed", false
return
end
value, trusted = kept, ok
else
forgetIfStale(role, now)
end
end

if status ~= "ok" then


s.value = nil
s.valid = false
s.trusted = false
return
end

s.value = value
s.valid = true
s.trusted = trusted

local def = Roles.get(role)
if not def or not def.track then return end
if State.holdActive then return end



if not trusted then return end
recordExtreme(s, value)
end




local function derivePower()
local s = slot("power")
if s.valid then return end
local v, vOk = State.get("packVoltage")
local a, aOk = State.get("current")
if not vOk or not aOk then return end
local watts = v * a
if not Roles.isSane("power", watts) then return end
s.value  = watts
s.valid  = true
s.status = "derived"
if State.holdActive then return end
recordExtreme(s, watts)
end



























local function expApprox(x)


local n = 1 + x / 256
for _ = 1, 8 do n = n * n end
return n
end

local function chargeFromCellVoltage(cell, cellMin, cellFull)
if cell >= cellFull then return 100 end
if cell <= cellMin  then return 0 end
local scaled = 3.0 + ((cell - cellMin) / (cellFull - cellMin)) * 1.2
if scaled < 3.0 then scaled = 3.0 elseif scaled > 4.2 then scaled = 4.2 end
local charge = 1 / (1 + expApprox(-12 * (scaled - 3.7)))
if charge < 0 then charge = 0 elseif charge > 1 then charge = 1 end
return charge * 100
end

State.chargeFromCellVoltage = chargeFromCellVoltage

local function deriveFuel()
local s = slot("batteryPercent")
if s.valid then return end
local cell, cellOk = State.get("cellVoltage")
if not cellOk then return end
local pct = chargeFromCellVoltage(cell,
Config.setting("cellMin"),
Config.setting("cellFull"))
if not Roles.isSane("batteryPercent", pct) then return end
s.value  = pct
s.valid  = true
s.status = "derived"
if State.holdActive then return end
recordExtreme(s, pct)
end

local function updateFlightTimer(now)


local second = math.floor(now / Host.TICKS_PER_SECOND)
if lastSecondTick == nil then
lastSecondTick = second
return
end
if second == lastSecondTick then return end
local elapsed = second - lastSecondTick
lastSecondTick = second
if State.armed and not State.holdActive and elapsed > 0 then
State.flightSeconds = State.flightSeconds + elapsed
end
end





local function splitAfterProbe(opts, probes, lastTick)
if opts.splitProbe and Sensors.probes ~= probes then
State.lastServiceTick = lastTick
return true
end
return false
end

function State.service(now, opts)
now = now or Host.now()
if (now - State.lastServiceTick) < State.SERVICE_INTERVAL then
return false
end
local lastTick = State.lastServiceTick
State.lastServiceTick = now

opts = opts or {}



applyHold(opts.hold == true)









local probes = Sensors.probes

if State.modelName ~= Host.modelName() then
State.reloadModel()
end
if cellsPending then

cellsPending = false
Sensors.reload(State.modelName, State.craft, State.cellsSeen)
end
Sensors.service(now)
if splitAfterProbe(opts, probes, lastTick) then return false end
RF2.service(now)













local craft = State.craftName()
if craft and craft ~= State.craft then
State.reloadModel()
if splitAfterProbe(opts, probes, lastTick) then return false end
end





do
local v, ok = Sensors.read("packVoltage")
ZD.Profiles.observe(v, ok == "ok")
end

State.supplyCollapsed = false


local slowPass = (servicePasses % SLOW_EVERY) == 0
servicePasses = servicePasses + 1
local order, defs = Roles.order, Roles.defs
for i = 1, #order do
local role = order[i]
if slowPass or not defs[role].slow then
sampleRole(role, now)
end
end
deriveFuel()
derivePower()












local cells = State.cells()
if cells and cells ~= State.cellsSeen then
State.cellsSeen = cells


if opts.splitProbe then
cellsPending = true
else
Sensors.reload(State.modelName, State.craft, cells)
end
end
State.linkConnected = RF2.connected



local wasArmed = State.armed
local armed, source = readArmed(now)
State.armed = armed
State.armSource = source



if not armed then
State.powerLost = false
elseif State.supplyCollapsed then
State.powerLost = true
elseif State.trusted("packVoltage") or State.trusted("cellVoltage") then
State.powerLost = false
end

if armed and not wasArmed then

State.resetExtremes()
currentSum, currentCount = 0, 0

State.startPackVoltage = restPack
State.startCellVoltage = restCell
State.flightSeconds  = 0
State.sessionStarted = true
lastSecondTick = nil
elseif wasArmed and not armed then



State.disarmPending = true


State.packStale = true
end



if State.pack ~= lastPack then
if lastPack ~= PACK_UNSEEN then State.packStale = false end
lastPack = State.pack
end

if armed then
if not State.holdActive then
local amps, ampsOk = State.get("current")
if ampsOk then
currentSum = currentSum + amps
currentCount = currentCount + 1
end
end
else

local pv, pOk = State.get("packVoltage")
local cv, cOk = State.get("cellVoltage")
if pOk then restPack = pv end
if cOk then restCell = cv end



State.restPackVoltage, State.restCellVoltage = restPack, restCell
end

updateFlightTimer(now)
return true
end


State.disarmPending = false

function State.consumeDisarm()
if not State.disarmPending then return false end
State.disarmPending = false
return true
end

return State

end

end)()
factory(ZD)
end


do
local factory = (function()





















return function(ZD)

local Host  = ZD.Host
local State = ZD.State
local RF2   = ZD.RF2

local Arming = {}
ZD.Arming = Arming





Arming.NAMES = {
[0] = "NOGYRO", "FAILSAFE", "RXLOSS", "BADRX", "BOXFAILSAFE", "GOVERNOR",
"RPM SIGNAL", "THROTTLE", "ANGLE", "BOOTGRACE", "NOPREARM", "LOAD",
"CALIB", "CLI", "CMS", "BST", "MSP", "PARALYZE", "GPS", "RESCUE SW",
"RPMFILTER", "REBOOT REQD", "DSHOT BBANG", "NO ACC CAL", "MOTOR PROTO",
"OVERRIDE",
}
Arming.ARMSWITCH_BIT = 26

Arming.POLL      = Host.seconds(1)
Arming.TIMEOUT   = Host.seconds(3)
Arming.STALE     = Host.seconds(3)
Arming.MSP_STATUS = 101

Arming.text  = nil
Arming.flags = nil
Arming.source = nil

local pending, sentAt, readAt = false, nil, nil
local api, apiFor = nil, nil




local function bit(v, n)
return math.floor(v / 2 ^ n) % 2 == 1
end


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


local function requestStatus(now)
local rf2 = rawget(_G, "rf2")
if type(rf2) ~= "table" or type(rf2.useApi) ~= "function" then return false end
local q = rf2Queue(rf2)
if not q then return false end
local ok, idle = pcall(q.isProcessed, q)
if not ok or not idle then return false end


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

end)()
factory(ZD)
end


do
local factory = (function()
























return function(ZD)

local Host   = ZD.Host
local State  = ZD.State
local Config = ZD.Config

local Alerts = {}
ZD.Alerts = Alerts

Alerts.enabled = true


Alerts.SETTLE = Host.seconds(4)





Alerts.PACK_SETTLE = Host.seconds(8)




Alerts.REPLUG = Host.seconds(5)

Alerts.fired = {}
Alerts.lastSpoken = nil
Alerts.count = 0

local liveSince = nil
local lastLive  = nil
local state = {}












local function cellLow()  return Config.setting("alertCell") end
local function escHigh()  return ZD.Profiles.setting("alertEsc") end

local GOV_FAULT = { ["THR-OFF"] = true, ["LOST-HS"] = true, AUTOROT = true }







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





id = "power",
label = "MAIN POWER LOST",
test  = function() return State.powerLost == true end,
clear = function() return State.powerLost ~= true end,

repeatAfter = 6,
haptic = { 120, 60, 3 },
tone = { 340, 250, 50 },
speak = function()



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








id = "esc-fault",
label = "ESC FAULT",
test  = function() return ZD.EscFault.critical() end,
clear = function() return not ZD.EscFault.critical() end,
repeatAfter = 12,
haptic = { 80, 70, 3 },


tone = { 300, 220, 45 },
},
{
id = "cell",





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


test  = function() return govFault() end,
clear = function() return not govFault() end,
repeatAfter = 10,
haptic = { 40, 60, 3 },
tone = { 260, 200, 40 },
},
{
id = "link",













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









function Alerts.selfTest()
local def = DEFS[1]
local h = def.haptic
for _ = 1, (h[3] or 1) do Host.playHaptic(h[1], h[2], Host.PLAY_NOW) end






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



local function telemetryLive()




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



liveSince = nil



if lastLive and (now - lastLive) >= Alerts.REPLUG then
for _, st in pairs(state) do st.done = nil end
end
return
end
lastLive = now
if liveSince == nil then liveSince = now end
if (now - liveSince) < Alerts.SETTLE then return end




if State.holdActive then return end

for _, def in ipairs(DEFS) do
local s = state[def.id]
if not s then s = { active = false, nextAt = 0 }; state[def.id] = s end

if (now - liveSince) < (def.delay or Alerts.SETTLE) then


elseif def.once then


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


function Alerts.active()
local out = {}
for _, def in ipairs(DEFS) do
if Alerts.fired[def.id] then out[#out + 1] = def.label or def.id end
end
return out
end

return Alerts

end

end)()
factory(ZD)
end


do
local factory = (function()





















return function(ZD)

local Host   = ZD.Host
local State  = ZD.State
local Config = ZD.Config

local FlightTime = {}
ZD.FlightTime = FlightTime






FlightTime.WINDOW   = Host.seconds(30)

FlightTime.MIN_SPAN = Host.seconds(8)


FlightTime.MAX_PCT  = 95
FlightTime.CAP      = 3600

FlightTime.seconds = nil
FlightTime.rate    = nil
FlightTime.why     = "idle"

local samples = {}
local floorSeconds = nil







local lastUsed = nil



local function reset()
samples = {}
FlightTime.seconds = nil
FlightTime.rate    = nil
end


local function newPack()
reset()
floorSeconds = nil
lastUsed = nil
end

FlightTime.reset = newPack

local function reserve()
return Config.setting("reservePct")
end


local function estimate(now)
local used, usedOk = State.get("capacity")
local pct,  pctOk  = State.get("batteryPercent")
if not usedOk then return nil, "no capacity sensor" end
if not pctOk  then return nil, "no battery percent" end









if lastUsed and used < lastUsed - 1 then
newPack()
lastUsed = used
return nil, "new pack"
end
lastUsed = used

samples[#samples + 1] = { t = now, used = used }
while #samples > 1 and (now - samples[1].t) > FlightTime.WINDOW do
table.remove(samples, 1)
end

local first = samples[1]
local span  = now - first.t
if span < FlightTime.MIN_SPAN then return nil, "measuring" end





local drawn = used - first.used
if drawn < 0 then
newPack()
return nil, "new pack"
end

local seconds_span = span / Host.TICKS_PER_SECOND
local rate = drawn / seconds_span
FlightTime.rate = rate
if rate <= 0 then return nil, "not drawing" end





if pct > FlightTime.MAX_PCT then






floorSeconds = nil
return nil, "pack too full to tell"
end
local left = pct - reserve()
if left <= 0 then return 0, nil end



local remaining = used * left / (100 - pct)
local secs = remaining / rate
if secs ~= secs or secs == math.huge then return nil, "cannot tell" end
if secs > FlightTime.CAP then secs = FlightTime.CAP end
return secs, nil
end

function FlightTime.service(now)
now = now or Host.now()

if not State.armed then





reset()
FlightTime.why = "idle"
return
end

local secs, why = estimate(now)
if secs == nil then
FlightTime.seconds = nil
FlightTime.why = why or "cannot tell"
return
end






if floorSeconds == nil or secs < floorSeconds then
floorSeconds = secs
end
FlightTime.seconds = floorSeconds
FlightTime.why = "ok"
end














FlightTime.timerIndex = nil

local lastWritten = nil











local function idleValue(idx)
local t = Host.timer(idx)
local start = t and tonumber(t.start)
if start and start > 0 then return math.floor(start) end
return 0
end

function FlightTime.driveTimer()
local idx = FlightTime.timerIndex
if idx == nil then return false end
















local secs = FlightTime.seconds
if secs == nil then secs = idleValue(idx) else secs = math.floor(secs + 0.5) end



if lastWritten == secs then return false end
lastWritten = secs

return Host.setTimer(idx, { value = secs })
end




function FlightTime.clock()
local s = FlightTime.seconds
if s == nil then return "--" end
s = math.floor(s + 0.5)
return string.format("%d:%02d", math.floor(s / 60), s % 60)
end










function FlightTime.timerLabel()
local idx = FlightTime.timerIndex
if idx == nil then return nil end
return string.format("T%d", idx + 1)
end

function FlightTime.resetTimerWrite()
lastWritten = nil
end

return FlightTime

end

end)()
factory(ZD)
end


do
local factory = (function()





























return function(ZD)

local Host  = ZD.Host
local State = ZD.State

local PackHealth = {}
ZD.PackHealth = PackHealth



PackHealth.WINDOW = Host.seconds(3)















PackHealth.MIN_SPREAD_A       = 8
PackHealth.SPREAD_FLOOR_A     = 3
PackHealth.SPREAD_OF_PEAK     = 0.3



PackHealth.MIN_WINDOWS = 5




PackHealth.MIN_MOHM, PackHealth.MAX_MOHM = 0.5, 200

PackHealth.milliohms = nil
PackHealth.windows   = 0









PackHealth.landed = nil

local samples = {}
local results = {}
local windowStart = nil
local peak = 0

local function reset()
samples, results = {}, {}
windowStart = nil
peak = 0
PackHealth.milliohms = nil
PackHealth.windows   = 0
PackHealth.landed    = nil
end


function PackHealth.spreadNeeded(peakAmps)
local need = PackHealth.SPREAD_OF_PEAK * (tonumber(peakAmps) or 0)
if need < PackHealth.SPREAD_FLOOR_A then need = PackHealth.SPREAD_FLOOR_A end
if need > PackHealth.MIN_SPREAD_A then need = PackHealth.MIN_SPREAD_A end
return need
end

PackHealth.reset = reset


local wasArmed = false



local function solve()






local n = #samples
if n < 2 then return nil end

local lo, hi = samples[1].i, samples[1].i
for k = 2, n do
local i = samples[k].i
if i < lo then lo = i end
if i > hi then hi = i end
end
if (hi - lo) < PackHealth.spreadNeeded(peak) then return nil end

local si, sv, sii, siv = 0, 0, 0, 0
for k = 1, n do
local i, v = samples[k].i, samples[k].v
si, sv = si + i, sv + v
sii, siv = sii + i * i, siv + i * v
end

local denom = n * sii - si * si
if denom <= 0 then return nil end




local slope = (n * siv - si * sv) / denom
return -slope * 1000
end

local function closeWindow()
local mohm = solve()
if mohm and mohm >= PackHealth.MIN_MOHM and mohm <= PackHealth.MAX_MOHM then
results[#results + 1] = mohm
end
samples = {}
end



local function median(t)
local n = #t
if n == 0 then return nil end
table.sort(t)
if n % 2 == 1 then return t[(n + 1) / 2] end
return (t[n / 2] + t[n / 2 + 1]) / 2
end

function PackHealth.service(now)
now = now or Host.now()









if not State.armed then


if wasArmed and PackHealth.milliohms then
PackHealth.landed = { mohm = PackHealth.milliohms, pack = State.pack }
end
wasArmed = false
return
end
if not wasArmed then
wasArmed = true
reset()
end

if State.holdActive then return end













if not State.valid("cellVoltage") then return end
local amps, ampsOk = State.get("current")
if not ampsOk then return end

samples[#samples + 1] = { i = amps, v = State.num("cellVoltage") }
if amps > peak then peak = amps end

if windowStart == nil then windowStart = now end
if (now - windowStart) < PackHealth.WINDOW then return end
windowStart = now
closeWindow()

if #results >= PackHealth.MIN_WINDOWS then


local copy = {}
for k = 1, #results do copy[k] = results[k] end
PackHealth.milliohms = median(copy)
PackHealth.windows   = #results
end
end

return PackHealth

end

end)()
factory(ZD)
end


do
local factory = (function()





























return function(ZD)

local State = ZD.State

local EscFault = {}
ZD.EscFault = EscFault





EscFault.VENDORS = {
[0x00] = "none",      [0xC8] = "BLHeli32",  [0x9B] = "HobbyWing V4",
[0x4B] = "Kontronik", [0xD0] = "OMPHOBBY",  [0xDD] = "ZTW",
[0xA0] = "APD",       [0xFD] = "HobbyWing V5", [0x53] = "Scorpion",
[0xA5] = "OpenYGE",   [0xA6] = "XDFly",     [0x73] = "FLYROTOR",
[0xC0] = "Graupner",  [0xC1] = "BLHeli_S",  [0xC2] = "AM32",
[0xCC] = "Castle",    [0xFF] = "RESTART",
}




EscFault.SILENT = {
[0xC8] = true, [0x9B] = true, [0xCC] = true, [0xC1] = true, [0xC2] = true,
}

local function bit(v, n)
return math.floor(v / (2 ^ n)) % 2 == 1
end


local PL5_FAULTS = {
[0] = "motor locked", [1] = "over temperature",
[2] = "throttle at startup", [3] = "throttle signal lost",
[4] = "over current", [5] = "low voltage",
[6] = "input voltage", [7] = "motor connection",
}




local TRIB_FAULTS = {
[1] = "BEC voltage", [2] = "temperature", [3] = "consumption",
[4] = "input voltage", [5] = "current", [7] = "throttle",
}

local function bitsToText(status, names)
local out = {}
for n = 0, 7 do
if names[n] and bit(status, n) then out[#out + 1] = names[n] end
end
if #out == 0 then return nil end
return table.concat(out, ", ")
end





local OYGE_STATE_POWER_CUT = 0x01
local OYGE_STATE_STARTING  = 0x08

local function openyge(status)
local state = status % 16
local warn  = status - state



if warn == 0xC0 then return "setpoint noise", "warn" end

local onBec = (warn % 256) >= 0x80
local code  = warn % 128
local where = onBec and "BEC " or ""

if code == 0x00 then


if state == OYGE_STATE_POWER_CUT then return "over voltage", "crit" end
return nil, nil
end
if code == 0x10 then
return where .. "under voltage", (state < OYGE_STATE_STARTING) and "crit" or "warn"
end
if code == 0x20 then
return where .. "over temperature", (state == OYGE_STATE_POWER_CUT) and "crit" or "warn"
end
if code == 0x40 then
return "over current", (state == OYGE_STATE_POWER_CUT) and "crit" or "warn"
end
return string.format("code 0x%02X", warn), "warn"
end




function EscFault.read()
local sig, sigOk = State.get("escSignature")
if not sigOk then return nil, nil, nil end
sig = math.floor(sig)
local vendor = EscFault.VENDORS[sig] or string.format("ESC 0x%02X", sig)









if sig == 0xFF then return "restart to apply settings", nil, vendor end

local status, statusOk = State.get("escStatus")
if not statusOk then return nil, nil, vendor end
status = math.floor(status)

if sig == 0xFD then
return bitsToText(status, PL5_FAULTS), "crit", vendor
end
if sig == 0x53 then
return bitsToText(status, TRIB_FAULTS), "crit", vendor
end
if sig == 0xA5 then
local text, sev = openyge(status)
return text, sev, vendor
end


if status == 0 then return nil, nil, vendor end
return string.format("code %d", status), nil, vendor
end


function EscFault.summary()
local text, sev, vendor = EscFault.read()
if not vendor then return nil end
if text then return vendor .. "  " .. text, sev end
if EscFault.SILENT[math.floor(State.num("escSignature") or -1)] then

return vendor .. "  no status sent", nil
end
return vendor .. "  ok", nil
end



function EscFault.critical()
local text, sev = EscFault.read()
return text ~= nil and sev == "crit"
end

return EscFault

end

end)()
factory(ZD)
end


do
local factory = (function()


















return function(ZD)

local Host  = ZD.Host
local State = ZD.State

local FlightLog = {}
ZD.FlightLog = FlightLog









FlightLog.DIR      = "/LOGS/"
FlightLog.FILE     = "zeliondash.csv"















FlightLog.QUARANTINE = "zeliondash.bad.csv"









FlightLog.HELD = "zeliondash.held.csv"



FlightLog.QUARANTINE_ROTATE_BYTES = 32 * 1024
FlightLog.FALLBACK = nil



FlightLog.MIN_SECONDS = 20



FlightLog.MAX_RECORDS = 200














FlightLog.SETTLE = Host.seconds(45)












FlightLog.MELODY = {
{ 880, 60, 10 },
{ 1108, 60, 10 },
{ 1318, 110, 0 },
}














FlightLog.HOLD_BEEP = Host.seconds(10)
FlightLog.HOLD_TONE = { 1568, 40, 70 }




FlightLog.HEADER =
"date,time,model,seconds,max_rpm,min_cell,min_pack,max_amps," ..
"max_esc_c,used_mah,end_pct," ..
"start_pack,start_cell,avg_amps,min_lq,ir_mohm,pack,end_pack,end_cell," ..
"craft,cells"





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




local function widen(line, from)
local pad = columnCount(FlightLog.HEADER) - columnCount(from)
if pad <= 0 then return line end
return line .. string.rep(",", pad)
end

FlightLog.lastError  = nil
FlightLog.lastWrite  = nil
FlightLog.written    = 0
FlightLog.skipped    = 0
FlightLog.madeDir    = nil


FlightLog.inFile     = nil


FlightLog.rejected   = {}
FlightLog.quarantined = 0














local recognisedHeader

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













function FlightLog.status()
if not FlightLog.enabled then return "off", "off" end
if FlightLog.lastError then return FlightLog.lastError, "FAILED" end
local n = FlightLog.count()
if n > 0 then
return FlightLog.path(), string.format("%d in log", n)
end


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




function FlightLog.quarantinePath()
if FlightLog.FALLBACK then
return string.gsub(FlightLog.FALLBACK, "[^/]+$", FlightLog.QUARANTINE)
end
return FlightLog.DIR .. FlightLog.QUARANTINE
end





local function fallBack()
if FlightLog.FALLBACK then return end
FlightLog.FALLBACK = Host.widgetDir() .. FlightLog.FILE
end












local function num(v, fmt)
v = tonumber(v)
if v == nil then return "" end
if fmt == "%d" then




local n = math.floor(v + 0.5)
if n ~= n or n == math.huge or n == -math.huge then return "" end
local ok, s = pcall(string.format, "%d", n)
return ok and s or ""
end
local ok, s = pcall(string.format, fmt, v)
return ok and s or ""
end





local function safe(fn)
local ok, v = pcall(fn)
if not ok or v == nil then return "" end
return tostring(v)
end



local function field(s)


s = string.gsub(tostring(s or ""), '"', '""')
if string.find(s, '[,"\n]') then return '"' .. s .. '"' end
return s
end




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




safe(function() return num(State.startPackVoltage, "%.2f") end),
safe(function() return num(State.startCellVoltage, "%.2f") end),
safe(function() return num(State.avgCurrent(), "%.1f") end),
safe(function() return num(State.min("linkQuality"), "%d") end),




safe(function() return num(ZD.PackHealth.milliohms, "%.1f") end),



safe(function() return num(State.pack, "%d") end),
}, ",")
end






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





local function restedTail(settled)




























local tail = "," .. safe(function()
return field(State.namedAircraft() or "")
end) .. "," .. safe(function() return num(State.cells(), "%d") end)
if not settled then return ",," .. tail end
return "," ..
safe(function() return num(State.restPackVoltage, "%.2f") end) .. "," ..
safe(function() return num(State.restCellVoltage, "%.2f") end) .. tail
end





local function splitLines(text)
local out = {}
for line in string.gmatch(tostring(text or ""), "[^\r\n]+") do
if line ~= "" then out[#out + 1] = line end
end
return out
end
















local function looksLikeRecord(line)
return string.find(line, "%c") == nil
end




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









local function normaliseHeader(h)
h = tostring(h or "")
h = string.gsub(h, "^\239\187\191", "")
h = string.gsub(h, '"', "")
h = string.gsub(h, "%s*,%s*", ",")
return (string.gsub(h, "^%s*(.-)%s*$", "%1"))
end



recognisedHeader = function(line)
local h = normaliseHeader(line)
if h == FlightLog.HEADER then return FlightLog.HEADER end
for _, old in ipairs(FlightLog.LEGACY_HEADERS) do
if h == old then return old end
end
return nil
end
FlightLog.recognisedHeader = recognisedHeader



FlightLog.unreadable = nil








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








local QUARANTINE_NOTE =
"# ZelionDash: rows moved out of " .. FlightLog.FILE .. " because they " ..
"were not readable as records. Nothing here has been deleted."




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









local HEAD_PATTERN = "^([^,]*),[^,]*,([^,]*)," .. string.rep("[^,]*,", 8) ..
"([^,]*),([^,]*),([^,]*),[^,]*,([^,]*),([^,]*)(.*)$"
local TAIL_PATTERN = "^,[^,]*,[^,]*,([^,]*),?([^,]*)"






local function rowCells(startPack, startCell, cells)
local p, c = tonumber(startPack), tonumber(startCell)
if p and c and c > 2 then return math.floor(p / c + 0.5) end
return tonumber(cells)
end

local function irFields(line)




if string.find(line, '"', 1, true) then return nil end
local date, model, sp, sc, avg, ir, pack, rest =
string.match(line, HEAD_PATTERN)
if not model then return nil end
local craft, cells = string.match(rest, TAIL_PATTERN)
return model, ir, pack, craft or "", rowCells(sp, sc, cells), date, avg
end



local function irKey(line)
local model, ir, pack, craft, cells, date, avg = irFields(line)
pack = tonumber(pack)
if not model or pack == nil then return nil end
avg = tonumber(avg)
if avg and avg <= 0 then avg = nil end


return { model = model, pack = pack, craft = craft, cells = cells,
ir = tonumber(ir), avg = avg, slot = "," .. model .. ",",
day = date and (date .. ",") or nil }
end




local function sameCraft(key, m, c, n)
return m == key.model
and (n == nil or key.cells == nil or n == key.cells)
and ((c ~= "" and c == key.craft)
or ((c == "" or key.craft == "") and n ~= nil
and key.cells ~= nil))
end


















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




local function placeOf(key, seen)
local place, of = 1, 0
for _, ir in pairs(seen) do
of = of + 1
if ir > key.ir then place = place + 1 end
end
return place, of
end




local function rankable(key)
return key ~= nil and key.ir ~= nil and key.day ~= nil
and string.sub(key.day, 1, 4) ~= "1970"
end





function FlightLog.todayRank(records, line, before)
local key = irKey(line)
if not rankable(key) then return nil end
local seen = { [key.pack] = key.ir }
scanToday(records, key, seen, before or #records, 1)
return placeOf(key, seen)
end

















function FlightLog.previousIr(records, line, before)
local key = irKey(line)
if not key then return nil end
local acc = { like = {} }
scanPack(records, key, acc, before or #records, 1)
return acc.prev
end



function FlightLog.rising(records, line, before)
local key = irKey(line)
if not key then return false end
local acc = { like = {} }
scanPack(records, key, acc, before or #records, 1)
return risingFrom(key, acc.like)
end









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





FlightLog.madeDir = Host.mkdir(FlightLog.DIR)

local records = keptRecords()
if FlightLog.unreadable then return holdFlight(line, FlightLog.unreadable) end
records[#records + 1] = line
while #records > FlightLog.MAX_RECORDS do table.remove(records, 1) end
local body = FlightLog.HEADER .. "\n" .. table.concat(records, "\n") .. "\n"

local ok = Host.writeFile(FlightLog.path(), body, true)
if not ok and not FlightLog.FALLBACK then
fallBack()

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

FlightLog.inFile = #records
FlightLog.lastError = nil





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





FlightLog.enabled = true



local pending, pendingSince, nextBeep = nil, nil, nil

FlightLog.pending = false

local function chime()
for _, note in ipairs(FlightLog.MELODY) do
Host.playTone(note[1], note[2], note[3], Host.PLAY_NOW)
end
end




local function holdBeep()
local t = FlightLog.HOLD_TONE
Host.playTone(t[1], t[2], t[3], Host.PLAY_NOW)
Host.playTone(t[1], t[2], 0, Host.PLAY_NOW)
end







function FlightLog.holdRemaining(now)
if not pending then return nil end
local left = FlightLog.SETTLE - ((now or Host.now()) - pendingSince)




if left <= 0 then return 1 end
return math.ceil(left / Host.TICKS_PER_SECOND)
end




local function telemetryGone()
return not (State.valid("packVoltage") or State.valid("cellVoltage"))
end




function FlightLog.service(now)
now = now or Host.now()




if irLookup then
lookUpIr()
return false
end

if State.disarmPending then
local seconds = State.flightSeconds



State.consumeDisarm()

if not FlightLog.enabled then return false end
if seconds < FlightLog.MIN_SECONDS then
FlightLog.skipped = FlightLog.skipped + 1
return false
end









FlightLog.lastError = "interrupted before the write"
local ok, line = pcall(FlightLog.record)
if not ok then
FlightLog.lastError = "fmt: " .. tostring(line)
return false
end
pending, pendingSince = line, now
nextBeep = now + FlightLog.HOLD_BEEP



local okRecap, recap = pcall(FlightLog.recapNow)
FlightLog.recap = okRecap and recap or nil
FlightLog.pending = true
return false
end

if not pending then return false end




local settled = (now - pendingSince) >= FlightLog.SETTLE
if not settled and not State.armed and not telemetryGone() then


if nextBeep and now >= nextBeep then
nextBeep = now + FlightLog.HOLD_BEEP
holdBeep()
end
return false
end

local line = pending .. restedTail(settled)
pending, pendingSince, nextBeep = nil, nil, nil
FlightLog.pending = false






FlightLog.lastError = "interrupted before the write"

local ok, wrote = pcall(FlightLog.append, line)
if not ok then



FlightLog.lastError = "write: " .. tostring(wrote)
return false
end



if wrote == true then chime() end
return wrote == true
end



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

FlightLog.inFile = nil
FlightLog.rejected, FlightLog.quarantined = {}, 0
FlightLog.unreadable = nil
end

return FlightLog

end

end)()
factory(ZD)
end


do
local factory = (function()











return function(ZD)

local Theme = {}
ZD.Theme = Theme






local function flag(name, fallback)
local v = rawget(_G, name)
if v == nil then v = _G[name] end
if v == nil then v = fallback end
return v
end




























Theme.font = {
tiny      = flag("TINSIZE", 0),
small     = flag("SMLSIZE", 0),
smallBold = flag("BOLD", 0),
normal    = flag("STDSIZE", 0),
mid       = flag("MIDSIZE", 0),
midBold   = flag("MIDSIZE", 0),
large     = flag("DBLSIZE", 0),
huge      = flag("XXLSIZE", flag("DBLSIZE", 0)),
}



Theme.FONT_MAX_INDEX = 6
local FONT_SHIFT, FONT_STEPS = 256, 16











Theme.fontClamps = 0

function Theme.safeFont(flags)
flags = tonumber(flags) or 0
local idx = math.floor(flags / FONT_SHIFT) % FONT_STEPS
if idx <= Theme.FONT_MAX_INDEX then return flags end
Theme.fontClamps = Theme.fontClamps + 1
return flags - (idx - Theme.FONT_MAX_INDEX) * FONT_SHIFT
end















local FONT_HEIGHTS = {

lrg = { [0]=29, 29, 17, 23, 46, 58, 102 },
std = { [0]=21, 20, 12, 17, 29, 40,  69 },
sml = { [0]=14, 14, 10, 12, 18, 26,  44 },
}

Theme.metrics = "std"

function Theme.useMetricsFor(w)
Theme.metrics = ((tonumber(w) or 0) >= 800) and "lrg" or "std"
return Theme.metrics
end


function Theme.fontHeight(flags)
local idx = math.floor((tonumber(flags) or 0) / FONT_SHIFT) % FONT_STEPS
local set = FONT_HEIGHTS[Theme.metrics] or FONT_HEIGHTS.std
return set[idx] or set[0]
end

Theme.built = false

function Theme.build()
if Theme.built then return end
if type(lcd) ~= "table" or type(lcd.RGB) ~= "function" then return end
local rgb = lcd.RGB








Theme.bg     = rgb(  9,  15,  35)
Theme.panel  = Theme.bg
Theme.track  = Theme.bg
Theme.rule   = rgb( 35,  48,  83)
Theme.ink    = rgb(242, 245, 248)
Theme.dim    = rgb(148, 163, 190)


Theme.lime     = rgb(139, 224,  74)
Theme.limeDark = rgb( 78, 143,  34)
Theme.steel    = rgb(127, 196, 238)


Theme.warn = rgb(245, 179,   1)
Theme.crit = rgb(239,  68,  68)



Theme.peak = rgb(185, 154,  74)





Theme.panelBr = Theme.lime






Theme.govRunBg  = Theme.bg
Theme.govRunBr  = Theme.lime
Theme.govWarnBg = rgb( 52,  40,  10)
Theme.govWarnBr = rgb(160, 118,  20)
Theme.govCritBg = rgb( 58,  16,  16)
Theme.govCritBr = rgb(170,  50,  50)
Theme.govIdleBg = Theme.bg
Theme.govIdleBr = Theme.lime

Theme.built = true
end





function Theme.batteryColor(pct)
if pct == nil then return Theme.dim end
if pct >= 50 then return Theme.lime end
if pct >= 20 then return Theme.warn end
return Theme.crit
end


function Theme.cellColor(v)
if v == nil then return Theme.dim end
if v <= 3.50 then return Theme.crit end
if v <= 3.65 then return Theme.warn end
return Theme.ink
end

function Theme.tempColor(c)
if c == nil then return Theme.dim end
if c >= 110 then return Theme.crit end
if c >= 95  then return Theme.warn end
return Theme.ink
end

function Theme.becColor(v)
if v == nil then return Theme.dim end
if v < 4.8 then return Theme.crit end
if v < 5.1 then return Theme.warn end
return Theme.ink
end

function Theme.linkColor(pct)
if pct == nil or pct <= 0 then return Theme.crit end
if pct >= 60 then return Theme.lime end
if pct >= 40 then return Theme.warn end
return Theme.crit
end


local GOV_RUNNING = { ACTIVE=true, SPOOLUP=true, RECOVERY=true, BAILOUT=true, BYPASS=true }
local GOV_CRIT    = { ["THR-OFF"]=true, ["LOST-HS"]=true }

function Theme.govColors(state)
if GOV_RUNNING[state] then
return Theme.lime, Theme.govRunBg, Theme.govRunBr
elseif GOV_CRIT[state] then
return Theme.crit, Theme.govCritBg, Theme.govCritBr
elseif state == "IDLE" or state == "AUTOROT" then
return Theme.warn, Theme.govWarnBg, Theme.govWarnBr
end
return Theme.dim, Theme.govIdleBg, Theme.govIdleBr
end

return Theme

end

end)()
factory(ZD)
end


do
local factory = (function()
















return function(ZD)

local Layout = {}
ZD.Layout = Layout

Layout.ROOMY_MIN_WIDTH = 700












local CLASS = {
roomy = {
name = "roomy", refH = 480,
pad = 10, gap = 10, barW = 96, rightW = 340,
topH = 40, stripH = 44, contentGap = 6, stripGap = 8,
chipH = 75, colGapV = 8,
heroGapV = 8, batShare = 0.508,
batValShare = 0.62, hsValShare = 0.78,
govH = 82, rowGapV = 8, tileH = 110, tileGapH = 3,


minHeroH = 150,
},
tight = {
name = "tight", refH = 320,
pad = 6, gap = 6, barW = 64, rightW = 190,
topH = 28, stripH = 36, contentGap = 6, stripGap = 8,
chipH = 61, colGapV = 7,
heroGapV = 6, batShare = 0.5,
batValShare = 0.62, hsValShare = 0.82,
govH = 52, rowGapV = 7, tileH = 74, tileGapH = 3,
minHeroH = 108,
},
}




local LOGO_ASPECT = 1522 / 2708

local function rect(x, y, w, h)
return { x = x, y = y, w = w, h = h }
end

local function round(v) return math.floor(v + 0.5) end

function Layout.classFor(w)
return (w >= Layout.ROOMY_MIN_WIDTH) and "roomy" or "tight"
end



function Layout.build(w, h)
local className = Layout.classFor(w)
local C = CLASS[className]
local L = { class = className, w = w, h = h, c = C }


L.top       = rect(0, 0, w, C.topH)
L.topRule   = C.topH
L.stripRule = h - C.stripH
L.strip     = rect(0, L.stripRule + 1, w, C.stripH - 1)

local contentTop = C.topH + C.contentGap
local contentH   = (L.stripRule - C.stripGap) - contentTop
L.content = rect(0, contentTop, w, contentH)



local barX   = C.pad
local heroX  = barX + C.barW + C.gap
local rightX = w - C.pad - C.rightW
local heroW  = rightX - C.gap - heroX
L.heroTooNarrow = heroW < 160


local chipH = C.chipH
L.cell = rect(barX, contentTop, C.barW, chipH)
local barY = contentTop + chipH + C.colGapV
L.bar = rect(barX, barY, C.barW, contentH - chipH - C.colGapV)







local govH  = C.govH
local tileH = C.tileH
L.gov = rect(rightX, contentTop, C.rightW, govH)

local tileY = contentTop + govH + C.rowGapV
local tileW = math.floor((C.rightW - C.tileGapH * 2) / 3)
L.tiles = {}
for i = 1, 3 do
L.tiles[i] = rect(rightX + (tileW + C.tileGapH) * (i - 1), tileY, tileW, tileH)
end

L.tiles[3].w = (rightX + C.rightW) - L.tiles[3].x

local logoY = tileY + tileH + C.rowGapV
local logoBox = rect(rightX, logoY, C.rightW, (contentTop + contentH) - logoY)
L.logoBox = logoBox









local heroAvail = contentH - C.heroGapV
local batH = govH + C.rowGapV + tileH
if batH > heroAvail - C.minHeroH then batH = heroAvail - C.minHeroH end
L.battery   = rect(heroX, contentTop, heroW, batH)
L.headspeed = rect(heroX, contentTop + batH + C.heroGapV, heroW,
heroAvail - batH)







local lw, lh = logoBox.w, round(logoBox.w * LOGO_ASPECT)
if lh > logoBox.h then
lh = logoBox.h
lw = round(lh / LOGO_ASPECT)
end
L.logo = rect(logoBox.x + round((logoBox.w - lw) / 2),
logoBox.y + round((logoBox.h - lh) / 2), lw, lh)

return L
end

return Layout

end

end)()
factory(ZD)
end


do
local factory = (function()










return function(ZD)

local Host   = ZD.Host
local State  = ZD.State
local Theme  = ZD.Theme
local Layout = ZD.Layout
local RF2    = ZD.RF2

local Dashboard = {}
ZD.Dashboard = Dashboard

local function assetDir() return Host.widgetDir() end







local function flag(name, fallback)
local v = rawget(_G, name)
if v == nil then v = _G[name] end
if v == nil then v = fallback end
return v
end
local ALIGN_CENTER = flag("CENTER", flag("CENTERED", 0))
local ALIGN_RIGHT  = flag("RIGHT", 0)

local V, SHADOW = {}, {}


local extremeMemo, numMemo, lazyMemo, resetMemos









local function remember(obj, props)
props.visible = true
SHADOW[obj] = props
return obj
end












Dashboard.noRound = false

local function safeRadius(w, h, rounded)
if Dashboard.noRound then return 0 end
local r = rounded or 0
if r <= 0 then return 0 end
local limit = math.floor(math.min(w or 0, h or 0) / 2)
if limit < 0 then limit = 0 end
if r > limit then return limit end
return r
end

local function setp(obj, props)
if not obj then return end
local st = SHADOW[obj]
if not st then st = {}; SHADOW[obj] = st end
if props.font ~= nil then props.font = Theme.safeFont(props.font) end


if props.w ~= nil or props.h ~= nil then
local w = props.w or st.w
local h = props.h or st.h
if st.rounded and st.rounded > 0 and w and h then
local r = safeRadius(w, h, st.rounded)
if r ~= st.rounded then props.rounded = r end
end
end
local changed = false
for k, v in pairs(props) do
if st[k] ~= v then st[k] = v; changed = true end
end
if changed then obj:set(props) end
end




local function setHidden(obj, hidden, bgColor)
if not obj then return end
if hidden then


local st = SHADOW[obj]
if st and st.h == 1 and st.color == bgColor then return end
setp(obj, { h = 1, color = bgColor })
end
end




local function label(x, y, w, text, font, color, align)
local p = { x=x, y=y, w=w or 0, h=0, text=text or "",
font=Theme.safeFont(font or 0),
color=color or Theme.ink, align=align or 0 }
return remember(lvgl.label(p), p)
end

local function rectangle(x, y, w, h, color, filled, rounded, thickness)
local p = { x=x, y=y, w=w, h=h, color=color,
filled=filled and 1 or 0, rounded=safeRadius(w, h, rounded),
thickness=thickness or 1 }
return remember(lvgl.rectangle(p), p)
end









local function panel(r, fill, border, rounded)
local rd = rounded or 5
return {
border = rectangle(r.x, r.y, r.w, r.h, border, true, rd, 0),
fill   = rectangle(r.x + 1, r.y + 1, r.w - 2, r.h - 2, fill, true,
rd > 1 and rd - 1 or rd, 0),
}
end



local setColor
local function setPanel(p, fill, border)
setColor(p.fill, fill)
setColor(p.border, border)
end







local function setText(obj, text)
if not obj then return end
local st = SHADOW[obj]
if st and st.text == text then return end
setp(obj, { text = text })
end

local function setTextColor(obj, text, color)
if not obj then return end
local st = SHADOW[obj]
if st and st.text == text and st.color == color then return end
setp(obj, { text = text, color = color })
end

function setColor(obj, color)
if not obj then return end
local st = SHADOW[obj]
if st and st.color == color then return end
setp(obj, { color = color })
end



local function setGauge(obj, y, h, color)
if not obj then return end
local st = SHADOW[obj]
if st and st.y == y and st.h == h and st.color == color then return end
setp(obj, { y = y, h = h, color = color })
end



local function setTextColorW(obj, text, color, w)
if not obj then return end
local st = SHADOW[obj]
if st and st.text == text and st.color == color and st.w == w then return end
setp(obj, { text = text, color = color, w = w })
end

















local function setNumber(obj, value, pattern, blank, color, suffix)
if not obj then return end
local m = numMemo[obj]
if m and m.v == value and m.c == color and m.b == blank then return end
local text = blank
if value ~= nil then
text = string.format(pattern, value)
if suffix then text = text .. suffix end
end
if m then m.v, m.c, m.b = value, color, blank
else numMemo[obj] = { v = value, c = color, b = blank } end
setTextColor(obj, text, color)
end









local function setLazy(obj, k1, k2, build)
if not obj then return end
local m = lazyMemo[obj]
if m and m.a == k1 and m.b == k2 then return end
if m then m.a, m.b = k1, k2 else lazyMemo[obj] = { a = k1, b = k2 } end
setText(obj, build(k1, k2))
end




resetMemos = function()
extremeMemo = setmetatable({}, { __mode = "k" })
numMemo     = setmetatable({}, { __mode = "k" })
lazyMemo    = setmetatable({}, { __mode = "k" })
end
resetMemos()












local function whole(v)
if v == nil then return nil end
return math.floor(v + 0.5)
end

local function fmtExtreme(prefix, value, pattern)
if value == nil then return prefix .. " --" end
return prefix .. " " .. string.format(pattern, value)
end










local function setExtreme(obj, prefix, value, pattern)
if not obj then return end
local m = extremeMemo[obj]
if m and m.v == value and m.p == prefix then return end
if m then m.v, m.p = value, prefix
else extremeMemo[obj] = { v = value, p = prefix } end
setp(obj, { text = prefix and fmtExtreme(prefix, value, pattern) or "" })
end




local function packVoltText(pack, cells)
if pack == nil then return "--" end
if cells then return string.format("%dS %.1f V", cells, pack) end
return string.format("%.1f V", pack)
end

local function clockText(seconds)
seconds = math.max(0, math.floor(seconds or 0))
return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
end



local function cellSag()
local now, ok = State.get("cellVoltage")
local best = State.max("cellVoltage")
if not ok or best == nil then return nil end
local sag = best - now
if sag < 0 then sag = 0 end
return sag
end



local function govText() return State.governorText() end





local L
local mode















Dashboard.logoMissing = false
Dashboard.missingPath = nil

function Dashboard.placeLogo(r, filename)
if Dashboard.noLogo then
local F = Theme.font
label(r.x, r.y + math.floor((r.h - Theme.fontHeight(F.mid)) / 2), r.w,
"ZELION POWER", F.mid, Theme.steel, ALIGN_CENTER)
return
end
local path = assetDir() .. filename

local ok = Host.imageExists(path)





if not ok then
Dashboard.logoMissing = true
Dashboard.missingPath = path



local F = Theme.font
label(r.x, r.y + math.floor((r.h - Theme.fontHeight(F.mid)) / 2), r.w,
"ZELION POWER", F.mid, Theme.steel, ALIGN_CENTER)
end



lvgl.image({ x=r.x, y=r.y, w=r.w, h=r.h, fill=false, file=path })
end






local function fh(font) return Theme.fontHeight(font) end

local function buildTopBar()
local F = Theme.font
local roomy = L.class == "roomy"



local nameW = roomy and 260 or 150
V.modelName = label(L.c.pad, L.top.y + (roomy and 5 or 4), nameW, "",
F.tiny, Theme.ink)


local timerW = roomy and 110 or 90
local timerX = math.floor((L.w - timerW) / 2)
V.timer = label(timerX, L.top.y + math.floor((L.c.topH - fh(F.small)) / 2),
timerW, "", F.small, Theme.ink, ALIGN_CENTER)


local barsX = L.w - L.c.pad - (L.class == "roomy" and 200 or 128)
local bankX = timerX + timerW + 4
V.banks = label(bankX, L.top.y + (roomy and 5 or 4), barsX - 8 - bankX, "",
F.tiny, Theme.steel, ALIGN_RIGHT)
local step  = L.class == "roomy" and 10 or 8
local unit  = L.class == "roomy" and 6 or 5
local baseY = L.class == "roomy" and 30 or 22
V.signal = {}
for i = 1, 4 do
local bh = 6 + (i - 1) * 4
V.signal[i] = rectangle(barsX + (i - 1) * step, baseY - bh, unit, bh,
Theme.rule, true, 0, 0)
end

local bw, bh = (L.class == "roomy" and 16 or 13), (L.class == "roomy" and 22 or 16)
local bx = L.w - L.c.pad - 36
local by = L.class == "roomy" and 14 or 10
rectangle(bx + math.floor((bw - 8) / 2), by - 4, 8, 3, Theme.dim, true, 1, 0)
V.txBody = panel({x=bx, y=by, w=bw, h=bh}, Theme.track, Theme.dim, 3)
V.txFill = rectangle(bx + 2, by + bh - 3, bw - 4, 1, Theme.lime, true, 2, 0)
V.txGeom = { x=bx, y=by, w=bw, h=bh }

local txW = roomy and 44 or 34
V.txText = label(bx - 6 - txW, by, txW, "", F.tiny, Theme.ink, ALIGN_RIGHT)

lvgl.hline({ x=0, y=L.topRule, w=L.w, h=1, color=Theme.rule })
end

local function buildLeftColumn()
local F = Theme.font
local c, b = L.cell, L.bar

local roomy = L.class == "roomy"
V.cellPanel = panel(c, Theme.panel, Theme.panelBr, 6)
local y = c.y + (roomy and 4 or 3)
label(c.x, y, c.w, "CELL", F.tiny, Theme.lime, ALIGN_CENTER)

V.cellValue = label(c.x, y + fh(F.tiny) + (roomy and 3 or 2), c.w, "",
F.smallBold, Theme.ink, ALIGN_CENTER)
V.cellMin = label(c.x, c.y + c.h - fh(F.tiny) - (roomy and 3 or 2), c.w, "",
F.tiny, Theme.peak, ALIGN_CENTER)



rectangle(b.x, b.y, b.w, b.h, Theme.lime, true, 7, 0)
rectangle(b.x + 2, b.y + 2, b.w - 4, b.h - 4, Theme.track, true, 5, 0)
V.barFill = rectangle(b.x + 3, b.y + b.h - 4, b.w - 6, 1, Theme.lime, true, 5, 0)
V.barGeom = { x=b.x + 3, y=b.y + 3, w=b.w - 6, h=b.h - 6 }
end












local function buildHeroTile(r, title, unitText, unitFont, slotCount, valShare)
local F = Theme.font
local roomy = L.class == "roomy"
local padX  = roomy and 14 or 8
local inner = r.w - padX * 2

panel(r, Theme.panel, Theme.panelBr)

local headY = r.y + (roomy and 6 or 4)
local headH = math.max(fh(F.tiny), fh(F.small))
label(r.x + padX, headY, math.floor(inner / 2), title, F.tiny, Theme.dim)

local footH = fh(F.tiny)
local footY = r.y + r.h - footH - (roomy and 6 or 4)
local ruleY = footY - (roomy and 6 or 4)




local bandTop = headY + headH
local valY = bandTop + math.max(0,
math.floor(((ruleY - bandTop) - fh(F.huge)) / 2))
local valW = math.floor(inner * valShare)

local value = label(r.x + padX, valY, valW, "", F.huge, Theme.ink)




local unit, unitGeom
if unitText then
local gap = roomy and 8 or 4
unitGeom = { x0 = r.x + padX, gap = gap, font = F.huge,
lineH = fh(F.huge), maxX = r.x + padX + valW + gap,
width = inner - valW - gap }
unit = label(unitGeom.maxX, valY + fh(F.huge) - fh(unitFont),
unitGeom.width, unitText, unitFont, Theme.dim)
end

lvgl.hline({ x=r.x + padX, y=ruleY, w=inner, h=1, color=Theme.rule })

local foots, slotW = {}, math.floor(inner / slotCount)
for i = 1, slotCount do
foots[i] = label(r.x + padX + slotW * (i - 1), footY, slotW, "",
F.tiny, Theme.dim)
end










local band = { x = r.x + padX, y = ruleY + 2, w = inner,
h = (r.y + r.h - 2) - (ruleY + 2) }


return value, foots, { x = r.x + padX + math.floor(inner / 2),
y = headY, w = math.floor(inner / 2) },
unit, unitGeom, band
end







local function setHeroValue(value, geom, unit, text)



local st = SHADOW[value]
if st and st.text == text then return end
setp(value, { text = text })
if not (unit and geom) then return end
local w = Host.textWidth(text, geom.font, geom.lineH)
local x = geom.x0 + w + geom.gap
if x > geom.maxX then x = geom.maxX end
setp(unit, { x = x, w = geom.width + (geom.maxX - x) })
end





local function setHeroNumber(value, geom, unit, num, pattern, blank)



if not value then return end
local m = numMemo[value]
if m and m.v == num then return end
if m then m.v = num else numMemo[value] = { v = num } end
setHeroValue(value, geom, unit, num and string.format(pattern, num) or blank)
end

local function buildHero()
local F = Theme.font
local roomy = L.class == "roomy"





local packSlot, band
V.batValue, V.batFoot, packSlot, V.batUnit, V.batUnitGeom, band =
buildHeroTile(L.battery, "BATTERY", "%", F.mid, 3, L.c.batValShare)



V.batPack = label(packSlot.x, packSlot.y, packSlot.w, "",
F.small, Theme.ink, ALIGN_RIGHT)


















V.batWarnH = band.h
V.batWarnBox = rectangle(band.x, band.y, band.w, band.h, Theme.bg, true, 4, 0)
setHidden(V.batWarnBox, true, Theme.bg)




local warnFont = F.tiny
for _, f in ipairs({ F.smallBold, F.small }) do
if fh(f) + 2 <= band.h then warnFont = f; break end
end
V.batWarn = label(band.x, band.y + math.floor((band.h - fh(warnFont)) / 2),
band.w, "", warnFont, Theme.ink, ALIGN_CENTER)



local _hsSlot
V.hsValue, V.hsFoot, _hsSlot, V.hsUnit, V.hsUnitGeom =
buildHeroTile(L.headspeed, "HEADSPEED", "RPM", F.small, roomy and 3 or 2,
L.c.hsValShare)
end

local function buildRightColumn()
local F = Theme.font
local roomy = L.class == "roomy"

local g = L.gov
V.govPanel = panel(g, Theme.govIdleBg, Theme.govIdleBr)


local govFont = roomy and F.large or F.mid
local gy = g.y + (roomy and 5 or 4)
label(g.x, gy, g.w, "GOVERNOR", F.tiny, Theme.dim, ALIGN_CENTER)
V.govState = label(g.x, gy + fh(F.tiny) + (roomy and 4 or 2), g.w, "",
govFont, Theme.dim, ALIGN_CENTER)





local defs = { "CURR A", "ESC °C", "BEC V" }



local tileFont = roomy and F.large or F.mid
V.tiles = {}
for i = 1, 3 do
local t = L.tiles[i]
local ty = t.y + (roomy and 6 or 4)
panel(t, Theme.panel, Theme.panelBr)
label(t.x + 6, ty, t.w - 12, defs[i], F.tiny, Theme.dim, ALIGN_CENTER)
V.tiles[i] = {
value = label(t.x + 6, ty + fh(F.tiny) + (roomy and 4 or 2), t.w - 12, "",
tileFont, Theme.ink, ALIGN_CENTER),
foot  = label(t.x + 6, t.y + t.h - fh(F.tiny) - (roomy and 6 or 4),
t.w - 12, "", F.tiny, Theme.peak, ALIGN_CENTER),
}
end


Dashboard.placeLogo(L.logo, roomy and "logo_panel.png" or "logo_small.png")
end

local function buildStrip()
local F = Theme.font
local roomy = L.class == "roomy"
lvgl.hline({ x=0, y=L.stripRule, w=L.w, h=1, color=Theme.rule })
local y = L.stripRule + (roomy and 10 or 7)




V.flights = label(L.c.pad, y, roomy and 460 or 300, "", F.tiny, Theme.dim)
if roomy then
V.tagline = label(0, y, L.w, "NO HYPE / JUST VOLTAGE / REAL POWER",
F.tiny, Theme.dim, ALIGN_CENTER)
end


V.link = label(L.c.pad, y, L.w - L.c.pad * 2, "", F.tiny, Theme.steel,
ALIGN_RIGHT)
end



Dashboard.MIN_W, Dashboard.MIN_H = 440, 250




function Dashboard.buildMinimal(w, h)
if type(lvgl) ~= "table" then return end





Theme.build()
lvgl.clear()
V, SHADOW = {}, {}
resetMemos()
Host.collect()
mode = "minimal"
local F = Theme.font
Theme.useMetricsFor(Host.lcdW or w)
rectangle(0, 0, w, h, Theme.bg, true, 0, 0)
V.modelName = label(8, 6, w - 16, "", F.tiny, Theme.ink)
local y = 6 + fh(F.tiny) + 4
label(0, y, w, "ZELIONDASH - SAFE MODE", F.tiny, Theme.warn, ALIGN_CENTER)


local rest = h - (y + fh(F.tiny) + 4)
local step = math.floor(rest / 3)
local top  = y + fh(F.tiny) + 4
V.minBat  = label(8, top + math.floor((step - fh(F.large)) / 2), w - 16, "",
F.large, Theme.ink, ALIGN_CENTER)
V.minHs   = label(8, top + step + math.floor((step - fh(F.large)) / 2), w - 16, "",
F.large, Theme.ink, ALIGN_CENTER)
V.minCell = label(8, top + step * 2 + math.floor((step - fh(F.mid)) / 2), w - 16, "",
F.mid, Theme.dim, ALIGN_CENTER)
Dashboard.update()
end

local function buildTooSmall(w, h)
local F = Theme.font
rectangle(0, 0, w, h, Theme.bg, true, 0, 0)
local y = math.floor(h / 2) - fh(F.mid)
label(0, y, w, "ZELIONDASH", F.mid, Theme.steel, ALIGN_CENTER)
y = y + fh(F.mid) + 2
label(0, y, w, "NEEDS A FULL SCREEN WIDGET SLOT",
F.tiny, Theme.warn, ALIGN_CENTER)
label(0, y + fh(F.tiny) + 2, w,
string.format("this zone is %dx%d, minimum is %dx%d",
w, h, Dashboard.MIN_W, Dashboard.MIN_H),
F.tiny, Theme.dim, ALIGN_CENTER)
end




function Dashboard.build(w, h)
if type(lvgl) ~= "table" then return end
Theme.build()
lvgl.clear()
V, SHADOW = {}, {}
resetMemos()


Host.collect()
Dashboard.logoMissing = false
w = w or Host.lcdW
h = h or Host.lcdH


Theme.useMetricsFor(Host.lcdW or w)

if w < Dashboard.MIN_W or h < Dashboard.MIN_H then
mode = "toosmall"
buildTooSmall(w, h)
return
end

mode = "dash"
L = Layout.build(w, h)
rectangle(0, 0, L.w, L.h, Theme.bg, true, 0, 0)
buildTopBar()
buildLeftColumn()
buildHero()
buildRightColumn()
buildStrip()
Dashboard.update()
end

Dashboard.mode = function() return mode end

















local SM = { rows = {}, visible = 0 }

Dashboard.sensorRows = 0

function Dashboard.buildSensorMap(w, h)
if type(lvgl) ~= "table" then return end
Theme.build()
lvgl.clear()
V, SHADOW = {}, {}
resetMemos()
Host.collect()
w = w or Host.lcdW
h = h or Host.lcdH
Theme.useMetricsFor(Host.lcdW or w)
mode = "sensors"

local F = Theme.font
local compact = w < 700
local pad = compact and 6 or 12
rectangle(0, 0, w, h, Theme.bg, true, 0, 0)












local rowFont = compact and F.tiny or F.small
local headerH = fh(F.small) + (compact and 4 or 8)




local ver = tostring(ZD.VERSION or "?")
label(pad, compact and 2 or 4, math.floor(w * 0.6),
compact and ("SENSOR MAP  " .. ver)
or ("ZELIONDASH " .. ver .. "  -  SENSOR MAP"),
F.small, Theme.steel)
V.smCount = label(w - pad - 160, compact and 4 or 7, 160, "",
F.tiny, Theme.dim, ALIGN_RIGHT)
lvgl.hline({ x = 0, y = headerH, w = w, h = 1, color = Theme.rule })

local rowH    = fh(rowFont) + (compact and 3 or 4)
local footerH = fh(F.tiny) + (compact and 4 or 8)
local listTop = headerH + (compact and 3 or 6)
SM.visible = math.max(1, math.floor((h - listTop - footerH) / rowH))


SM.rowFont = rowFont












local colRole   = pad
local colSensor = math.floor(w * (compact and 0.36 or 0.31))
local valueW    = math.floor(w * (compact and 0.25 or 0.22))
local colValue  = w - pad
local sensorW   = colValue - valueW - colSensor - 8





SM.sensorW = sensorW
SM.wideW   = colValue - colSensor

SM.rows = {}
for i = 1, SM.visible do
local y = listTop + (i - 1) * rowH
SM.rows[i] = {
role   = label(colRole, y, colSensor - colRole - 4, "", rowFont, Theme.ink),
sensor = label(colSensor, y, sensorW, "", rowFont, Theme.dim),
value  = label(colValue - valueW, y, valueW, "", rowFont, Theme.dim,
ALIGN_RIGHT),
}
end

local fy = h - footerH + (compact and 1 or 3)
V.smNote = label(pad, fy, w - pad * 2 - 90, "", F.tiny, Theme.dim)
V.smPage = label(w - pad - 90, fy, 90, "", F.tiny, Theme.dim, ALIGN_RIGHT)
end


function Dashboard.updateSensorMap(rows, scroll, bound, note, noteBad)
if mode ~= "sensors" then return end
rows = rows or {}
Dashboard.sensorRows = #rows
local n = SM.visible
if scroll > #rows - n then scroll = math.max(0, #rows - n) end
if scroll < 0 then scroll = 0 end

setText(V.smCount, string.format("%d bound", bound or 0))
setTextColor(V.smNote, note or "", noteBad and Theme.crit or Theme.dim)
setp(V.smPage, { text = (#rows > n)
and string.format("%d-%d/%d", scroll + 1,
math.min(#rows, scroll + n), #rows)
or "" })

for i = 1, n do
local r = SM.rows[i]
local row = rows[i + scroll]
if not row then
setText(r.role, ""); setText(r.sensor, ""); setText(r.value, "")
else
local color = Theme.dim
if row.status == "ok" or row.status == "derived" then color = Theme.lime
elseif row.status == "insane" then color = Theme.crit
elseif row.important then color = Theme.warn end

local sensor = row.sensor or "-"
if row.how then sensor = sensor .. " (" .. row.how .. ")" end
setTextColor(r.role, row.label or "",
row.important and Theme.steel or Theme.ink)



setTextColorW(r.sensor, sensor, color, row.wide and SM.wideW or SM.sensorW)
setTextColor(r.value, row.value or "", color)
end
end
return scroll
end




function Dashboard.sensorFoldWidth() return SM.wideW or 0 end
function Dashboard.sensorRowFont()  return SM.rowFont or Theme.font.tiny end





local function flightsText()
if RF2.statsStatus == "ok" and RF2.totalFlights then
local t = string.format("%d FLIGHTS", RF2.totalFlights)
if RF2.totalFlightSeconds then
local s = RF2.totalFlightSeconds
t = t .. string.format(" - %d:%02d:%02d", math.floor(s / 3600),
math.floor(s % 3600 / 60), s % 60)
end
return t
end
return ""
end













Dashboard.RANK_MIN_PACKS = 3

local function irText(landed, prev)
local t = string.format("IR %.1f mOhm", landed.mohm)
local pack = tonumber(landed.pack)
if pack then t = string.format("PACK %d  ", math.floor(pack)) .. t end
if prev then t = t .. string.format("  LAST %.1f", prev) end



if landed.rising then return t .. "  RISING" end
local place, of = tonumber(landed.place), tonumber(landed.of)
if place and of and of >= Dashboard.RANK_MIN_PACKS then
if place == 1 then
t = t .. string.format("  HIGH OF %d", of)
else
t = t .. string.format("  #%d OF %d", place, of)
end
end
return t
end




local function banksText(pid, rate)
if L.class == "roomy" then
return string.format("PID %d / RTE %d", pid, rate)
end
return string.format("P%d / R%d", pid, rate)
end

local function updateTopBar()
setText(V.modelName, RF2.craftName or State.modelName or Host.modelName())
local pid, pidOk = State.get("pidProfile")
local rate, rateOk = State.get("rateProfile")
if pidOk and rateOk then
setLazy(V.banks, math.floor(pid), math.floor(rate), banksText)
else
setText(V.banks, "")
end

setLazy(V.timer, math.floor(State.flightSeconds or 0), nil, clockText)

local lq = State.valid("linkQuality") and State.num("linkQuality") or nil
local bars = 0
if lq then
bars = (lq >= 80 and 4) or (lq >= 60 and 3) or (lq >= 40 and 2)
or (lq >= 20 and 1) or 0
end
local col = Theme.linkColor(lq)
for i = 1, 4 do
setColor(V.signal[i], (i <= bars) and col or Theme.rule)
end

local tx = State.valid("txVoltage") and State.num("txVoltage") or nil
if tx then

local pct = math.max(0, math.min(1, (tx - 7.0) / 1.4))
local fh = math.floor((V.txGeom.h - 4) * pct)
setGauge(V.txFill, V.txGeom.y + V.txGeom.h - 2 - fh, math.max(1, fh),
fh <= 0 and Theme.track
or (pct > 0.5 and Theme.lime
or (pct > 0.25 and Theme.warn or Theme.crit)))
setNumber(V.txText, tx, "%.1f", "--")
else
setHidden(V.txFill, true, Theme.track)
setNumber(V.txText, nil, "%.1f", "--")
end
end

local function updateLeftColumn()
local cell, ok = State.get("cellVoltage")
setNumber(V.cellValue, ok and cell or nil, "%.2f", "--",
ok and Theme.cellColor(cell) or Theme.dim)
setExtreme(V.cellMin, "MIN", State.min("cellVoltage"), "%.2f")

local pct = State.valid("batteryPercent") and State.num("batteryPercent") or nil
if pct then
local g = V.barGeom
local fh = math.floor(g.h * math.max(0, math.min(100, pct)) / 100)
setGauge(V.barFill, g.y + g.h - fh, math.max(1, fh),
fh <= 0 and Theme.track or Theme.batteryColor(pct))
else
setHidden(V.barFill, true, Theme.track)
end
end









local function warnText(kind, n)
if kind == "hold" then
return string.format("KEEP POWER ON  %ds", n)
elseif kind == "pack" then



return "CHECK PACK " .. n
end
return ""
end

local function updateHero()
local roomy = L.class == "roomy"

local pct = State.valid("batteryPercent") and State.num("batteryPercent") or nil
setHeroNumber(V.batValue, V.batUnitGeom, V.batUnit,
pct and math.floor(pct + 0.5) or nil, "%d", "--")
setColor(V.batValue, pct and Theme.ink or Theme.dim)

local pack, packOk = State.get("packVoltage")
setLazy(V.batPack, packOk and pack or nil,
State.valid("cellCount") and math.floor(State.num("cellCount")) or nil,
packVoltText)
setColor(V.batPack, packOk and Theme.ink or Theme.dim)





local kind, n
local FL = ZD.FlightLog
local left = FL and FL.holdRemaining()
if left then
kind, n = "hold", left
elseif State.packStale and State.pack and not State.armed
and (State.valid("cellVoltage") or State.valid("packVoltage")) then








kind, n = "pack", State.pack
end











if kind then
setExtreme(V.batFoot[1], nil)
setExtreme(V.batFoot[2], nil)
setNumber(V.batFoot[3], nil, "%d", "")
else
setExtreme(V.batFoot[1], "MIN", State.min("packVoltage"), "%.1fV")
setExtreme(V.batFoot[2], "SAG", cellSag(), "%.2f")
setNumber(V.batFoot[3],
State.valid("capacity") and math.floor(State.num("capacity")) or nil,
"%d", "-- mAh", nil, " mAh")
end
setLazy(V.batWarn, kind, n, warnText)
if kind then
setp(V.batWarnBox, { h = V.batWarnH, color = Theme.crit })
else
setHidden(V.batWarnBox, true, Theme.bg)
end

local hs, hsOk = State.get("headspeed")
setHeroNumber(V.hsValue, V.hsUnitGeom, V.hsUnit,
hsOk and math.floor(hs + 0.5) or nil, "%d", "--")
setColor(V.hsValue, hsOk and Theme.ink or Theme.dim)
setExtreme(V.hsFoot[1], "MAX", whole(State.max("headspeed")), "%d")
setExtreme(V.hsFoot[2], "TAIL",
State.valid("tailSpeed") and math.floor(State.num("tailSpeed")) or nil, "%d")
setExtreme(V.hsFoot[3], "THR",
State.valid("throttle") and math.floor(State.num("throttle")) or nil, "%d%%")

end

local function updateRightColumn()
local g = govText()
local fg, bg, br = Theme.govColors(g)
setPanel(V.govPanel, bg, br)
setTextColor(V.govState, g, fg)

local cur, curOk = State.get("current")
setNumber(V.tiles[1].value, curOk and math.floor(cur + 0.5) or nil, "%d", "--",
curOk and Theme.ink or Theme.dim)
setExtreme(V.tiles[1].foot, "MAX", whole(State.max("current")), "%d")

local esc, escOk = State.get("escTemperature")
setNumber(V.tiles[2].value, escOk and math.floor(esc + 0.5) or nil, "%d", "--",
escOk and Theme.tempColor(esc) or Theme.dim)
setExtreme(V.tiles[2].foot, "MAX", whole(State.max("escTemperature")), "%d")

local bec, becOk = State.get("becVoltage")
setNumber(V.tiles[3].value, becOk and bec or nil, "%.1f", "--",
becOk and Theme.becColor(bec) or Theme.dim)
setExtreme(V.tiles[3].foot, "MIN", State.min("becVoltage"), "%.1f")
end

local function updateStrip()




local PH = ZD.PackHealth
local landed = PH and PH.landed
local showIr = landed ~= nil and not State.armed
if showIr then
setLazy(V.flights, landed, landed.prev, irText)
setColor(V.flights, landed.rising and Theme.warn or Theme.steel)
else


setLazy(V.flights, RF2.statsStatus == "ok" and RF2.totalFlights or nil,
RF2.totalFlightSeconds, flightsText)
setColor(V.flights, Theme.dim)
end
local text, color = "", Theme.steel
if Dashboard.logoMissing then



setText(V.tagline, "")
setTextColor(V.link, "NO IMAGE: " .. tostring(Dashboard.missingPath), Theme.warn)
return
end



local ZD_Alerts = ZD.Alerts
local active = ZD_Alerts and ZD_Alerts.active() or {}
if #active > 0 then
setText(V.tagline, "")
setTextColor(V.link, "ALERT: " .. string.upper(table.concat(active, " + ")), Theme.crit)
return
end




if State.holdRefused then
setText(V.tagline, "")
setTextColor(V.link, "HOLD IGNORED: " .. string.upper(State.holdRefused),
Theme.warn)
return
end


local Arming = ZD.Arming
if Arming and Arming.text and not State.armed then
setText(V.tagline, "")
setTextColor(V.link, Arming.text, Theme.warn)
return
end


setText(V.tagline, showIr and "" or "NO HYPE / JUST VOLTAGE / REAL POWER")
if RF2.available() then
if State.linkConnected == false then
text, color = "RF2 DISCONNECTED", Theme.dim
elseif RF2.registered then
text = "RF2 LINKED"
end
end
setTextColor(V.link, text, color)
end

function Dashboard.update()
if type(lvgl) ~= "table" or mode == "toosmall" then return end
if mode == "minimal" then
setText(V.modelName, RF2.craftName or State.modelName or Host.modelName())
local pct = State.valid("batteryPercent") and State.num("batteryPercent") or nil
setNumber(V.minBat, pct and math.floor(pct + 0.5) or nil, "%d", "--",
pct and Theme.batteryColor(pct) or Theme.dim, "%")
local hs, hsOk = State.get("headspeed")
setNumber(V.minHs, hsOk and math.floor(hs + 0.5) or nil, "%d", "-- RPM",
hsOk and Theme.ink or Theme.dim, " RPM")
local cv, cvOk = State.get("cellVoltage")
setNumber(V.minCell, cvOk and cv or nil, "%.2f", "-- V/cell",
cvOk and Theme.cellColor(cv) or Theme.dim, " V/cell")
return
end
if not V.flights then return end
updateTopBar()
updateLeftColumn()
updateHero()
updateRightColumn()
updateStrip()
end

return Dashboard

end

end)()
factory(ZD)
end


do
local factory = (function()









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
local built = nil
local lastFullscreen = nil
local scroll = 0
local zoneW, zoneH = nil, nil





local function readZone(widget)
local z = widget and widget.zone
local w = tonumber(z and z.w) or Host.lcdW
local h = tonumber(z and z.h) or Host.lcdH
if w <= 0 then w = Host.lcdW end
if h <= 0 then h = Host.lcdH end
return w, h
end










local HOW = { override = "cfg", name = "auto", unit = "guess" }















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




local ASSET_FILES = { "logo_panel.png", "logo_small.png" }















local assetCache = nil












local SENSOR_MAP_REBUILD = Host.seconds(0.5)
local rowCache, rowCacheAt = nil, nil
local rowDeferred = false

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



local header = { label = "-- ARTWORK --", sensor = Host.widgetDirSource,
status = "ok", important = true }
assetCache = { summary, header, detail }
return summary, header, detail
end









local function screenRow()
if not Widget.degraded then return nil end
return { label = "-- SCREEN --", wide = true, status = "insane", important = true,
sensor = Widget.degraded .. " - " .. (Widget.buildError or "no reason recorded") }
end


local function resetAssetProbe()
assetCache = nil
rowCache, rowCacheAt, rowDeferred = nil, nil, false
Host.resetImageProbes()
end








local function foldRows(names)
if #names == 0 then return {} end

local width = Dashboard.sensorFoldWidth()
local font  = Dashboard.sensorRowFont()
local h     = Theme.fontHeight(font)

local out, line = {}, nil
for _, name in ipairs(names) do
local candidate = line and (line .. ", " .. name) or name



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


label  = (i == 1) and string.format("  %d unbound", #names) or "",
sensor = text,
wide   = true,
status = "folded",
}
end
return rows
end









local function rfToolRows()
local where, verdict, status = RF2.status()
local statsText, statsVerdict, statsStatus = RF2.statsText()







local stats = nil
if statsStatus == "ok" then
verdict = string.format("%d flights", RF2.totalFlights or 0)
elseif RF2.available() then
stats = { label = "  fc stats", sensor = statsText,
value = statsVerdict, status = statsStatus }
end





return { label = "-- RF TOOL --", sensor = where, value = verdict,
status = status, important = true },
stats
end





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



status = (count > 0) and "ok" or "unbound",
important = true,
}
end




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




local function alertsRow()
return {
label = "-- ALERTS --",
sensor = Alerts.enabled and "on - ENTER sounds one" or "off",
value = Alerts.count .. " fired",
status = Alerts.enabled and "ok" or "unbound",
important = true,
}
end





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




local flightRow = {
label = "  flight",
sensor = (State.armed and ("FLYING, from " .. State.armSource)
or ("idle, arm source " .. State.armSource))
.. (FlightTime.timerLabel()
and (" -> " .. FlightTime.timerLabel()) or ""),





value = FlightTime.seconds
and ("left " .. FlightTime.clock())
or string.format("%d:%02d min %ds",
math.floor(State.flightSeconds / 60),
math.floor(State.flightSeconds % 60),
FlightLog.MIN_SECONDS),
status = State.armed and "ok" or "unbound",
}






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





local summary, artHeader, detail = assetRows()
if summary.status ~= "ok" then
table.insert(rows, 1, summary)
add(artHeader)
else
add(summary)
end
for _, r in ipairs(detail) do add(r) end



local degraded = screenRow()
if degraded then table.insert(rows, 1, degraded) end

local note, bad = footerNote()
return rows, bound, note, bad
end



Widget.sensorMapRows = sensorMapRows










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




local function ensureScreen(widget)
local w, h = readZone(widget)
if w ~= zoneW or h ~= zoneH then
zoneW, zoneH = w, h
built = nil
end
if Widget.showSensors then
if built ~= "sensors" then


pcall(Dashboard.buildSensorMap, zoneW, zoneH)
built = "sensors"
drawnScreen = nil
scroll = 0
end
return
end



if built ~= "dash" then













Widget.degraded, Widget.buildError = nil, nil
local ok, err = pcall(Dashboard.build, zoneW, zoneH)
if not ok then Widget.buildError = tostring(err) end
if not ok and not Dashboard.noLogo then
Dashboard.noLogo = true
Widget.degraded = "no-logo"
ok = pcall(Dashboard.build, zoneW, zoneH)
end
if not ok and not Dashboard.noRound then
Dashboard.noRound = true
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

local prof = tonumber(options and options.Profile)
Profiles.set(prof and prof >= 1 and (prof - 1) or Profiles.AUTO)
local t = tonumber(options and options.TimeTimer) or 0


FlightTime.timerIndex = (t >= 1 and t <= 3) and (t - 1) or nil
FlightTime.resetTimerWrite()













Dashboard.noRound = false
Dashboard.noLogo  = false










resetAssetProbe()
pcall(Config.load)
pcall(Sensors.reload, Host.modelName(), State.craftName(), State.cells())
pcall(Alerts.reset)
built = nil














end

Widget.degraded = nil
Widget.buildError = nil




local function isFullscreen()
local f = lvgl and lvgl.isFullScreen
if type(f) ~= "function" then return nil end
local ok, fs = pcall(f)
if not ok then return nil end
return fs and true or false
end

function Widget.refresh(widget, event, touchState)









local fs = isFullscreen()
if fs ~= nil then
if lastFullscreen ~= nil and fs ~= lastFullscreen then built = nil end
lastFullscreen = fs
end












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


if sampled == true then pcall(ZD.Arming.service, now) end
ensureScreen(widget)

if Widget.showSensors then
if event == flag("EVT_VIRTUAL_NEXT", -1) then scroll = scroll + 1
elseif event == flag("EVT_VIRTUAL_PREV", -2) then scroll = scroll - 1




elseif event == flag("EVT_VIRTUAL_ENTER", -3) then pcall(Alerts.selfTest) end







local due = rowCacheAt == nil or (now - rowCacheAt) >= SENSOR_MAP_REBUILD
if due and sampled == true and rowCache ~= nil and not rowDeferred then
rowDeferred = true
due = false
end
if due then
rowDeferred = false
rowCacheAt = now
local ok, rows, bound, note, bad = pcall(sensorMapRows)





if ok then rowCache = { rows, bound, note, bad } end
end
if rowCache then
local clamped = Dashboard.updateSensorMap(rowCache[1], scroll, rowCache[2],
rowCache[3], rowCache[4])
if clamped then scroll = clamped end
end
else








if sampled == true or drawnScreen == nil or (now - drawnAt) >= DRAW_EVERY then
drawnScreen, drawnAt = built, now
pcall(Dashboard.update)
end
end
end





function Widget.background(widget)
local now = Host.now()
pcall(State.service, now, serviceOpts(widget, BACKGROUND_OPTS))
pcall(Alerts.service, now)


pcall(FlightTime.service, now)
pcall(PackHealth.service, now)
pcall(FlightTime.driveTimer)


pcall(FlightLog.service, now)
end

Widget.options = {













{ "Profile",    CHOICE, 1, { "Auto", "Rotorflight", "OMPHOBBY OSF03" } },




{ "TimeTimer",  VALUE,  0, 0, 3 },






{ "ArmSwitch",  SOURCE, 0 },
{ "ArmInvert",  BOOL,   0 },
{ "HoldSwitch", SOURCE, 0 },
{ "HoldInvert", BOOL,   0 },
{ "SensorMap",  BOOL,   0 },
{ "Alerts",     BOOL,   1 },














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

end)()
factory(ZD)
end

return {
name       = "ZelionDash",
options    = ZD.Widget.options,
create     = ZD.Widget.create,
update     = ZD.Widget.update,
refresh    = ZD.Widget.refresh,
background = ZD.Widget.background,
translate  = ZD.Widget.translate,
useLvgl    = true,
}
