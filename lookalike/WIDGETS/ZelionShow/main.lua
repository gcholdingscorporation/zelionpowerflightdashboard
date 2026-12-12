-- ZelionShow: a picture of ZelionDash in flight, and nothing else.
--
-- It reads no telemetry, no switches and no files beyond its own pictures.
-- The screen is a set of PNG tiles rendered from ZelionDash's real layout
-- (lookalike/make.sh); this file only puts them on the glass, plus a small
-- menu that can lock the screen against touches and keys.
--
-- What the lock can and cannot do, read in EdgeTX v2.12.0's source:
--   * Only in full screen does a widget receive touches and keys at all.
--     There, SYS / MDL / TELE / PAGE / short RTN / the wheel go to this script
--     and nowhere else (Widget::onEvent does not pass them on), so no radio
--     menu opens from them whether locked or not.
--   * Holding RTN always leaves full screen. That is in EdgeTX's C++
--     (Widget::onEvent, EVT_KEY_LONG(KEY_EXIT)) and Lua cannot stop it.
--   * Lua cannot enter full screen by itself. Turn on "App mode" for the
--     screen layout and one long press goes straight in, with no menu.
-- So "locked" means this widget's own menu cannot be opened by a tap or a key;
-- the only way back to it is holding a finger on the top-left corner for two
-- seconds. Leaving full screen clears the lock, since by then the radio's
-- menus are reachable anyway and a stuck lock helps nobody.
--
-- Each tile stays under 320x180 = 57,600 pixels: a 500x281 PNG once drew as
-- corrupted scanlines on a TX16S Mk3, so one 800x480 picture is not risked.

local NAME = "ZelionShow"
local DIR  = "/WIDGETS/ZelionShow/img/"

-- Picture sets, one per screen size the tiles were cut for.
local SETS = {
  { w = 800, h = 480, cols = 4, rows = 2 },
  { w = 480, h = 320, cols = 2, rows = 2 },
}

local HOLD_TICKS = 200          -- 2 s, in getTime()'s 10 ms ticks
local TOAST_TICKS = 150         -- how long "LOCKED" / "UNLOCKED" shows

local function flag(name)
  local ok, v = pcall(function() return _G[name] end)
  return ok and v or nil
end

local function pickSet(w, h)
  for _, s in ipairs(SETS) do
    if s.w == w and s.h == h then return s end
  end
  -- No exact match: the largest set that fits, else the smallest there is.
  local best
  for _, s in ipairs(SETS) do
    if s.w <= w and s.h <= h and (not best or s.w > best.w) then best = s end
  end
  return best or SETS[#SETS]
end

local function loadTiles(set)
  local tiles = {}
  local tw, th = set.w // set.cols, set.h // set.rows
  for r = 0, set.rows - 1 do
    for c = 0, set.cols - 1 do
      local path = string.format("%s%dx%d/r%dc%d.png", DIR, set.w, set.h, r, c)
      local ok, bmp = pcall(Bitmap.open, path)
      if not ok then bmp = nil end
      -- Bitmap.open hands back a placeholder rather than nil for a file it
      -- cannot read, so the size is the real test.
      if bmp then
        local sok, bw, bh = pcall(Bitmap.getSize, bmp)
        if not sok or bw ~= tw or bh ~= th then bmp = nil end
      end
      tiles[#tiles + 1] = { bmp = bmp, x = c * tw, y = r * th, w = tw, h = th }
    end
  end
  return tiles
end

---------------------------------------------------------------------------
-- Menu
---------------------------------------------------------------------------

local function menuItems(wgt)
  if wgt.locked then
    return { { id = "unlock", text = "UNLOCK SCREEN" }, { id = "close", text = "CLOSE" } }
  end
  return { { id = "lock", text = "LOCK SCREEN" }, { id = "close", text = "CLOSE" } }
end

-- Text heights come from the radio (lcd.sizeText), so the panel fits the font
-- set it is actually drawn with; the fallbacks are EdgeTX 2.11's line heights.
local function textH(flags, fallback)
  local ok, _, h = pcall(lcd.sizeText, "Ag", flags)
  if ok and type(h) == "number" and h > 0 then return h end
  return fallback
end

local function menuRect(wgt)
  local w, h = wgt.zone.w, wgt.zone.h
  local big = w >= 800
  local mw = math.min(w - 40, big and 440 or 300)
  local bh = big and 56 or 40
  local th = textH(0, big and 29 or 21)
  local sh = textH(SMLSIZE, big and 23 or 17)
  local mh = 8 + th + 8 + bh * 2 + 8 + 10 + sh + 12
  return { x = (w - mw) // 2, y = (h - mh) // 2, w = mw, h = mh,
           bh = bh, th = th, sh = sh }
end

local function buttonRects(wgt)
  local m = menuRect(wgt)
  local pad = m.w >= 400 and 16 or 10
  local top = m.y + 8 + m.th + 8
  local rects = {}
  for i = 1, 2 do
    rects[i] = { x = m.x + pad, y = top + (i - 1) * (m.bh + 8),
                 w = m.w - pad * 2, h = m.bh }
  end
  return rects
end

local function choose(wgt, id)
  if id == "lock" then
    wgt.locked = true
    wgt.toast, wgt.toastAt = "LOCKED", getTime()
  elseif id == "unlock" then
    wgt.locked = false
    wgt.toast, wgt.toastAt = "UNLOCKED", getTime()
  end
  wgt.menu = false
end

local function openMenu(wgt)
  wgt.menu, wgt.sel = true, 1
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

local function inCorner(wgt, x, y)
  return x ~= nil and y ~= nil
     and x < wgt.zone.w * 0.18 and y < wgt.zone.h * 0.18
end

local function handle(wgt, event, touch)
  local TAP, FIRST, BREAK = flag("EVT_TOUCH_TAP"), flag("EVT_TOUCH_FIRST"), flag("EVT_TOUCH_BREAK")
  local ENTER, EXIT = flag("EVT_VIRTUAL_ENTER"), flag("EVT_VIRTUAL_EXIT")
  local NEXT, PREV = flag("EVT_VIRTUAL_NEXT"), flag("EVT_VIRTUAL_PREV")

  -- The hidden way back in while locked: a two-second hold on the corner.
  if FIRST and event == FIRST and touch then
    wgt.downAt, wgt.downX, wgt.downY = getTime(), touch.x, touch.y
    return
  end
  if BREAK and event == BREAK then
    local held = wgt.downAt and (getTime() - wgt.downAt) or 0
    if wgt.locked and not wgt.menu and held >= HOLD_TICKS
       and inCorner(wgt, wgt.downX, wgt.downY) then
      openMenu(wgt)
    end
    wgt.downAt = nil
    return
  end

  if wgt.menu then
    local items = menuItems(wgt)
    if TAP and event == TAP and touch then
      for i, r in ipairs(buttonRects(wgt)) do
        if touch.x >= r.x and touch.x < r.x + r.w
           and touch.y >= r.y and touch.y < r.y + r.h then
          choose(wgt, items[i].id)
          return
        end
      end
      local m = menuRect(wgt)
      if touch.x < m.x or touch.x >= m.x + m.w or touch.y < m.y or touch.y >= m.y + m.h then
        wgt.menu = false     -- a tap outside the panel closes it
      end
    elseif NEXT and event == NEXT then
      wgt.sel = wgt.sel % #items + 1
    elseif PREV and event == PREV then
      wgt.sel = (wgt.sel - 2) % #items + 1
    elseif ENTER and event == ENTER then
      choose(wgt, items[wgt.sel].id)
    elseif EXIT and event == EXIT then
      wgt.menu = false
    end
    return
  end

  -- Locked: every tap and key is swallowed here and does nothing.
  if wgt.locked then return end

  if (TAP and event == TAP) or (ENTER and event == ENTER) then
    openMenu(wgt)
  end
end

---------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------

local function rgb(r, g, b) return lcd.RGB(r, g, b) end

local function drawPicture(wgt)
  local zx, zy = wgt.zone.x or 0, wgt.zone.y or 0
  local set = wgt.set
  if wgt.zone.w >= set.w and wgt.zone.h >= set.h then
    for _, t in ipairs(wgt.tiles) do
      if t.bmp then
        lcd.drawBitmap(t.bmp, zx + t.x, zy + t.y)
      else
        lcd.drawFilledRectangle(zx + t.x, zy + t.y, t.w, t.h, rgb(10, 14, 28))
        lcd.drawText(zx + t.x + 6, zy + t.y + 6, "image missing", SMLSIZE + rgb(160, 60, 60))
      end
    end
  else
    -- A smaller zone (a layout with the top bar on): scale the tiles down.
    -- Rounding can leave a hairline between tiles; Full Screen layout avoids it.
    local s = math.min(wgt.zone.w / set.w, wgt.zone.h / set.h)
    local pct = math.floor(s * 100)
    for _, t in ipairs(wgt.tiles) do
      if t.bmp then
        lcd.drawBitmap(t.bmp, zx + math.floor(t.x * s), zy + math.floor(t.y * s), pct)
      end
    end
  end
end

local function drawMenu(wgt)
  local m = menuRect(wgt)
  local green = rgb(124, 210, 66)
  local ink = rgb(235, 240, 245)
  local dim = rgb(140, 150, 165)
  local navy = rgb(10, 14, 28)
  lcd.drawFilledRectangle(m.x - 2, m.y - 2, m.w + 4, m.h + 4, green)
  lcd.drawFilledRectangle(m.x, m.y, m.w, m.h, navy)
  lcd.drawText(m.x + m.w // 2, m.y + 8,
               wgt.locked and "SCREEN LOCKED" or "ZELION SHOW", BOLD + CENTER + ink)
  local items = menuItems(wgt)
  for i, r in ipairs(buttonRects(wgt)) do
    local selected = (i == wgt.sel)
    lcd.drawFilledRectangle(r.x, r.y, r.w, r.h, selected and green or rgb(32, 40, 58))
    lcd.drawText(r.x + r.w // 2, r.y + (r.h - m.th) // 2, items[i].text,
                 CENTER + (selected and navy or ink))
  end
  local hint = wgt.locked and "To reopen: hold top-left corner 2 s"
               or "Locked: taps and keys do nothing"
  lcd.drawText(m.x + m.w // 2, m.y + m.h - 12 - m.sh, hint, SMLSIZE + CENTER + dim)
end

local function drawToast(wgt)
  if not wgt.toast then return end
  if getTime() - wgt.toastAt > TOAST_TICKS then wgt.toast = nil; return end
  local w = wgt.zone.w
  local tw = w >= 800 and 220 or 150
  local th = w >= 800 and 44 or 32
  local x, y = (w - tw) // 2, wgt.zone.h - th - 12
  lcd.drawFilledRectangle(x, y, tw, th, rgb(124, 210, 66))
  lcd.drawText(x + tw // 2, y + (th - textH(BOLD, w >= 800 and 29 or 21)) // 2,
               wgt.toast, BOLD + CENTER + rgb(10, 14, 28))
end

---------------------------------------------------------------------------
-- EdgeTX entry points
---------------------------------------------------------------------------

local function create(zone, options)
  local wgt = { zone = zone, options = options, locked = false, menu = false, sel = 1 }
  wgt.set = pickSet(LCD_W or zone.w, LCD_H or zone.h)
  wgt.tiles = loadTiles(wgt.set)
  return wgt
end

local function update(wgt, options)
  wgt.options = options
end

local function refresh(wgt, event, touchState)
  -- EdgeTX passes nil for the event unless the widget is full screen.
  local full = (event ~= nil)
  if not full then
    -- Out of full screen the radio owns every touch and key; drop the lock
    -- and the menu so coming back in starts clean.
    wgt.locked, wgt.menu, wgt.toast, wgt.downAt = false, false, nil, nil
  elseif event ~= 0 then
    handle(wgt, event, touchState)
  end

  drawPicture(wgt)
  if wgt.menu then drawMenu(wgt) end
  drawToast(wgt)
end

return {
  name = NAME,
  options = {},
  create = create,
  update = update,
  refresh = refresh,
}
