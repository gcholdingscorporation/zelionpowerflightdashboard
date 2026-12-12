-- ZelionShow tests. Run from the repo root:  lua5.4 lookalike/tests/run.lua
package.path = "./lookalike/tests/?.lua;" .. package.path
local M = require("mock")
local C = M.C

local pass, fail = 0, 0
local function check(name, cond, detail)
  if cond then pass = pass + 1
  else fail = fail + 1; print("FAIL " .. name .. (detail and (": " .. detail) or "")) end
end

local function fresh(w, h)
  M.install(w, h)
  local def = M.load()
  local wgt = def.create({ x = 0, y = 0, w = w, h = h }, {})
  return def, wgt
end

local function tap(def, wgt, x, y)
  M.frame(def, wgt, C.EVT_TOUCH_FIRST, { x = x, y = y })
  M.time = M.time + 10
  M.frame(def, wgt, C.EVT_TOUCH_BREAK, nil)
  return M.frame(def, wgt, C.EVT_TOUCH_TAP, { x = x, y = y, tapCount = 1 })
end

local function hold(def, wgt, x, y, ticks)
  M.frame(def, wgt, C.EVT_TOUCH_FIRST, { x = x, y = y })
  M.time = M.time + ticks
  return M.frame(def, wgt, C.EVT_TOUCH_BREAK, nil)
end

-- Find a menu button's centre from what was drawn: the rect under its label.
local function buttonAt(label)
  local tx, ty
  for _, d in ipairs(M.draws) do
    if d[1] == "text" and d[4] == label then tx, ty = d[2], d[3] end
  end
  if not tx then return nil end
  return tx, ty + 5
end

-- 1. The picture: all eight tiles, found, drawn where they belong.
do
  local def, wgt = fresh(800, 480)
  M.frame(def, wgt, nil, nil)
  check("800x480 draws 8 tiles", M.count("bitmap") == 8, M.count("bitmap"))
  check("no tile missing", not M.texts():find("missing"), M.texts())
  check("tiles opened once, at create", M.opens == 8, M.opens)
  M.frame(def, wgt, nil, nil)
  check("no re-open per frame", M.opens == 8)
  local last = M.draws[8]
  check("last tile at 600,240", last[3] == 600 and last[4] == 240, last[3] .. "," .. last[4])
  check("nothing but the picture", #M.draws == 8)
end

do
  local def, wgt = fresh(480, 320)
  M.frame(def, wgt, nil, nil)
  check("480x320 draws 4 tiles", M.count("bitmap") == 4 and not M.texts():find("missing"))
end

-- 2. Not full screen: events are nil, nothing reacts.
do
  local def, wgt = fresh(800, 480)
  M.frame(def, wgt, nil, { x = 400, y = 240 })
  check("no menu outside full screen", not wgt.menu)
end

-- 3. Tap opens the menu; LOCK locks; while locked, taps and keys do nothing.
do
  local def, wgt = fresh(800, 480)
  tap(def, wgt, 400, 240)
  check("tap opens menu", wgt.menu)
  M.frame(def, wgt, 0, nil)
  check("menu shows LOCK SCREEN", M.texts():find("LOCK SCREEN", 1, true), M.texts())
  local x, y = buttonAt("LOCK SCREEN")
  tap(def, wgt, x, y)
  check("LOCK locks", wgt.locked and not wgt.menu)
  M.frame(def, wgt, 0, nil)
  check("toast says LOCKED", M.texts():find("LOCKED", 1, true))
  M.time = M.time + 200
  M.frame(def, wgt, 0, nil)
  check("toast goes away", #M.draws == 8, #M.draws)

  for _, ev in ipairs({ C.EVT_VIRTUAL_ENTER, C.EVT_VIRTUAL_EXIT, C.EVT_VIRTUAL_NEXT,
                        C.EVT_KEY_SYS, C.EVT_KEY_MODEL, C.EVT_KEY_TELE }) do
    M.frame(def, wgt, ev, nil)
  end
  tap(def, wgt, 400, 240)
  tap(def, wgt, 10, 10)
  check("locked: taps and keys open nothing", not wgt.menu and wgt.locked)

  hold(def, wgt, 10, 10, 150)
  check("1.5 s corner hold is not enough", not wgt.menu)
  hold(def, wgt, 400, 240, 300)
  check("hold away from the corner does nothing", not wgt.menu)
  hold(def, wgt, 10, 10, 210)
  check("2 s corner hold opens the menu", wgt.menu)
  M.frame(def, wgt, 0, nil)
  check("locked menu offers UNLOCK", M.texts():find("UNLOCK SCREEN", 1, true), M.texts())
  x, y = buttonAt("UNLOCK SCREEN")
  tap(def, wgt, x, y)
  check("UNLOCK unlocks", not wgt.locked and not wgt.menu)
end

-- 4. Keys only (no touch): ENTER opens, NEXT moves, ENTER picks, RTN closes.
do
  local def, wgt = fresh(480, 320)
  M.frame(def, wgt, C.EVT_VIRTUAL_ENTER, nil)
  check("ENTER opens menu", wgt.menu)
  M.frame(def, wgt, C.EVT_VIRTUAL_NEXT, nil)
  M.frame(def, wgt, C.EVT_VIRTUAL_ENTER, nil)
  check("NEXT then ENTER = CLOSE", not wgt.menu and not wgt.locked)
  M.frame(def, wgt, C.EVT_VIRTUAL_ENTER, nil)
  M.frame(def, wgt, C.EVT_VIRTUAL_EXIT, nil)
  check("short RTN closes the menu", not wgt.menu)
  M.frame(def, wgt, C.EVT_VIRTUAL_ENTER, nil)
  M.frame(def, wgt, C.EVT_VIRTUAL_ENTER, nil)
  check("ENTER ENTER locks", wgt.locked)
  -- 5. Leaving full screen clears the lock.
  M.frame(def, wgt, nil, nil)
  check("leaving full screen unlocks", not wgt.locked)
end

-- 6. A tap outside the open panel closes it.
do
  local def, wgt = fresh(800, 480)
  tap(def, wgt, 400, 240)
  tap(def, wgt, 5, 470)
  check("tap outside closes the menu", not wgt.menu and not wgt.locked)
end

-- 7. A missing tile is drawn as a labelled box, not a crash.
do
  M.install(800, 480)
  M.missing["/WIDGETS/ZelionShow/img/800x480/r0c1.png"] = true
  local def = M.load()
  local wgt = def.create({ x = 0, y = 0, w = 800, h = 480 }, {})
  M.frame(def, wgt, nil, nil)
  check("missing tile labelled", M.count("bitmap") == 7 and M.texts():find("image missing", 1, true))
end

-- 8. Smaller zone (top bar on): scaled, still 8 tiles.
do
  M.install(800, 480)
  local def = M.load()
  local wgt = def.create({ x = 0, y = 0, w = 800, h = 440 }, {})
  M.frame(def, wgt, nil, nil)
  local d = M.draws[1]
  check("small zone scales tiles", M.count("bitmap") == 8 and d[5] == 91, tostring(d[5]))
end

-- 9. CPU: EdgeTX kills a callback past 20,000 Lua instructions.
do
  local def, wgt = fresh(800, 480)
  local worst = 0
  local function measure(ev, t)
    local n = 0
    debug.sethook(function() n = n + 1 end, "", 1)
    def.refresh(wgt, ev, t)
    debug.sethook()
    if n > worst then worst = n end
  end
  M.draws = {}
  measure(nil, nil)
  measure(C.EVT_TOUCH_TAP, { x = 400, y = 240, tapCount = 1 })   -- menu open
  measure(0, nil)
  measure(C.EVT_VIRTUAL_NEXT, nil)
  M.draws = {}
  local n = 0
  debug.sethook(function() n = n + 1 end, "", 1)
  def.create({ x = 0, y = 0, w = 800, h = 480 }, {})
  debug.sethook()
  print(string.format("worst refresh %d instructions (%.1f%% of 20,000); create %d", worst, worst / 200, n))
  check("refresh far under the CPU limit", worst < 4000, worst)
  check("create far under the CPU limit", n < 4000, n)
end

print(string.format("%d passed, %d failed", pass, fail))
os.exit(fail == 0 and 0 or 1)
