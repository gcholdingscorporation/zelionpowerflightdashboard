-- Amalgamates src/*.lua into a single deployable main.lua.
--
--   lua5.4 tools/build.lua
--
-- EdgeTX can load additional Lua files at runtime, but doing so is fiddly
-- (path handling, .luac compilation, error reporting) and both reference
-- dashboards ship as one file for that reason. So: modular source for
-- development and testing, one file for the radio.
--
-- Each module is written as `return function(ZD) ... end`, which lets the same
-- text run under loadfile() in tests and inline here with no edits.

package.path = "./?.lua;./tools/?.lua;" .. package.path

local Loader = require("loader")
local Strip  = require("strip")

-- `--full` writes the file with every comment in it, line for line the same
-- as the shipped one, for reading the line an error on the radio names.
local FULL = arg and arg[1] == "--full"

local OUT_DIR  = "dist/WIDGETS/ZelionDash"
local OUT_FILE = OUT_DIR .. "/main.lua"
local VERSION  = "1.15.0"

local MODULES = {}
for _, name in ipairs(Loader.MODULES) do MODULES[#MODULES + 1] = name end
MODULES[#MODULES + 1] = "widget"

local function readFile(path)
  local f = assert(io.open(path, "r"), "cannot read " .. path)
  local content = f:read("*a")
  f:close()
  return content
end

local parts = {}
local function emit(s) parts[#parts + 1] = s end

emit(string.format([[
-- ZelionDash - RC helicopter telemetry dashboard for EdgeTX
-- Version %s
--
-- GENERATED FILE - do not edit.
-- Built from src/*.lua by tools/build.lua. Edit the sources and rebuild.

local ZD = { VERSION = %q }
]], VERSION, VERSION))

for _, name in ipairs(MODULES) do
  local path = "src/" .. name .. ".lua"
  emit(string.format(
    "\n-- ======== src/%s.lua ========\ndo\n  local factory = (function()\n%s\n  end)()\n  factory(ZD)\nend\n",
    name, readFile(path)))
end

emit([[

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
]])

-- The header keeps its comments: it is how a person who opens the file on the
-- card learns what it is, and the release workflow reads VERSION out of it.
local header = table.remove(parts, 1)
local body = table.concat(parts)
local stripped = Strip.strip(body)

-- Proof the strip changed nothing but comments and spacing: with debug
-- information left out, the two compile to the same bytes. Any slip in the
-- stripper - a string cut short, two tokens run together - changes the
-- bytecode and stops the build here.
local function bytecode(src)
  local fn, err = load(src, "=main.lua")
  if not fn then
    io.stderr:write("BUILD FAILED: " .. tostring(err) .. "\n")
    os.exit(1)
  end
  return string.dump(fn, true)
end
if bytecode(header .. body) ~= bytecode(header .. stripped) then
  io.stderr:write("BUILD FAILED: stripping comments changed the program\n")
  os.exit(1)
end
local _, fullLines = string.gsub(body, "\n", "")
local _, strippedLines = string.gsub(stripped, "\n", "")
if fullLines ~= strippedLines then
  io.stderr:write("BUILD FAILED: stripping comments moved line numbers\n")
  os.exit(1)
end

local text = header .. (FULL and body or stripped)
os.execute('mkdir -p "' .. OUT_DIR .. '"')
local outFile = FULL and (OUT_DIR .. "/main.full.lua") or OUT_FILE
local out = assert(io.open(outFile, "w"))
out:write(text)
out:close()

-- Compile-check the result. A build that produces a syntactically invalid file
-- is worse than no build: on the radio it fails as an opaque widget error.
local chunk, err = loadfile(outFile)
if not chunk then
  io.stderr:write("BUILD FAILED: " .. tostring(err) .. "\n")
  os.exit(1)
end

print(string.format("built %s (%d modules, %.1f KB, %.1f KB with comments)",
  outFile, #MODULES, #text / 1024, #(header .. body) / 1024))
