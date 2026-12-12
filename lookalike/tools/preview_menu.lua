-- Prints what ZelionShow draws with its menu open, for preview_menu.py.
--   lua5.4 lookalike/tools/preview_menu.lua <w> <h> [locked]
package.path = "./lookalike/tests/?.lua;" .. package.path
local M = require("mock")
local w, h = tonumber(arg[1]) or 800, tonumber(arg[2]) or 480
M.install(w, h)
local def = M.load()
local wgt = def.create({ x = 0, y = 0, w = w, h = h }, {})
wgt.locked = arg[3] == "locked"
M.frame(def, wgt, M.C.EVT_TOUCH_TAP, { x = w // 2, y = h // 2, tapCount = 1 })
if wgt.locked then wgt.menu, wgt.sel = true, 1 end
M.frame(def, wgt, 0, nil)
for _, d in ipairs(M.draws) do
  if d[1] == "rect" then
    print(string.format("rect\t%d\t%d\t%d\t%d\t%d", d[2], d[3], d[4], d[5], d[6]))
  elseif d[1] == "text" then
    print(string.format("text\t%d\t%d\t%d\t%s", d[2], d[3], d[5], d[4]))
  end
end
