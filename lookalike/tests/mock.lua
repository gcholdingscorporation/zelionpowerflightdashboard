-- Just enough EdgeTX for ZelionShow: lcd calls are recorded, Bitmap.open reads
-- the real tiles off disk (their PNG header gives the size), and the radio's
-- constants come through a read-only lookup the way they do on hardware.
local M = {}

local ROOT = "lookalike"     -- /WIDGETS/... on the card is lookalike/WIDGETS/... here

local function pngSize(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local head = f:read(24); f:close()
  if not head or #head < 24 or head:sub(2, 4) ~= "PNG" then return nil end
  return string.unpack(">I4", head, 17), string.unpack(">I4", head, 21)
end

local CONST = {
  SMLSIZE = 0x0200, MIDSIZE = 0x0400, BOLD = 0x0100, CENTER = 0x0004,
  EVT_TOUCH_FIRST = 0x6000, EVT_TOUCH_BREAK = 0x6001, EVT_TOUCH_SLIDE = 0x6002,
  EVT_TOUCH_TAP = 0x6003,
  EVT_VIRTUAL_ENTER = 0x0062, EVT_VIRTUAL_EXIT = 0x0061,
  EVT_VIRTUAL_NEXT = 0x0065, EVT_VIRTUAL_PREV = 0x0066,
  EVT_KEY_SYS = 0x0070, EVT_KEY_MODEL = 0x0071, EVT_KEY_TELE = 0x0072,
}
M.C = CONST

function M.install(w, h)
  M.time, M.draws, M.opens = 0, {}, 0
  M.missing = {}
  local env = {}
  for k, v in pairs(CONST) do env[k] = v end
  env.LCD_W, env.LCD_H = w, h
  setmetatable(_G, { __index = env, __newindex = function(t, k, v) rawset(t, k, v) end })
  _G.getTime = function() return M.time end
  _G.Bitmap = {
    open = function(path)
      M.opens = M.opens + 1
      local file = ROOT .. path
      if M.missing[path] then file = "/nonexistent" end
      local bw, bh = pngSize(file)
      -- Like the radio: a placeholder, not nil, for a file it cannot read.
      return { path = path, w = bw or 0, h = bh or 0 }
    end,
    getSize = function(b) return b.w, b.h end,
  }
  local function rec(op) return function(...) M.draws[#M.draws + 1] = { op, ... } end end
  _G.lcd = {
    -- Like EdgeTX: RGB565 in the upper 16 bits, so it can be added to font
    -- and alignment flags without colliding with them.
    RGB = function(r, g, b)
      return ((((r or 0) >> 3) << 11) | (((g or 0) >> 2) << 5) | ((b or 0) >> 3)) << 16
    end,
    drawBitmap = rec("bitmap"),
    drawFilledRectangle = rec("rect"),
    drawText = rec("text"),
    sizeText = function(text, flags)
      local f = flags or 0
      local hh = (f & 0x0200) ~= 0 and 23 or 29
      if w < 800 then hh = (f & 0x0200) ~= 0 and 17 or 21 end
      return #tostring(text) * math.floor(hh * 0.55), hh
    end,
  }
end

function M.load()
  return dofile(ROOT .. "/WIDGETS/ZelionShow/main.lua")
end

-- One refresh with the drawing list reset first.
function M.frame(def, wgt, event, touch)
  M.draws = {}
  def.refresh(wgt, event, touch)
  return M.draws
end

function M.count(op)
  local n = 0
  for _, d in ipairs(M.draws) do if d[1] == op then n = n + 1 end end
  return n
end

function M.texts()
  local t = {}
  for _, d in ipairs(M.draws) do if d[1] == "text" then t[#t + 1] = d[4] end end
  return table.concat(t, " | ")
end

return M
