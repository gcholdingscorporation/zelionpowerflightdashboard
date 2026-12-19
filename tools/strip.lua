-- Removes comments and indentation from Lua source, and nothing else.
--
-- The source of this widget is more than half prose, and that prose earns its
-- keep in src/, where people read it. On the radio it is only bytes: EdgeTX
-- reads the whole file off the card and compiles it before the widget can draw
-- anything, and comments are thrown away by that compile. So the build ships
-- the code without them.
--
-- Line breaks are kept, every one of them, including those inside a long
-- comment. An error the radio reports as "main.lua:4321" then names the same
-- line in the stripped file and in `lua5.4 tools/build.lua --full`, which
-- writes the file with its comments - the version a person can read the line
-- in. The cost is one byte a line.
--
-- Strings are copied exactly, long strings included, so a string that happens
-- to contain "--" or leading spaces is untouched. tools/build.lua proves the
-- result is the same program: it compiles both and compares the bytecode.

local Strip = {}

-- Returns the level of a long bracket opening at i ("[[" is 0, "[==[" is 2),
-- or nil if there is none there.
local function longOpen(src, i)
  local eqs = string.match(src, "^%[(=*)%[", i)
  if eqs then return #eqs end
  return nil
end

function Strip.strip(src)
  local out, n = {}, 0
  local function put(s) n = n + 1; out[n] = s end

  local i, len = 1, #src
  local lineStart = true

  -- Drops the spaces already written at the end of the current line, so a
  -- comment after code leaves no trailing blanks behind.
  local function trimTail()
    while n > 0 do
      local s = out[n]
      local t = string.match(s, "^(.-)[ \t]*$")
      if t == "" then
        out[n] = nil; n = n - 1
      else
        out[n] = t
        return
      end
    end
  end

  while i <= len do
    local c = string.sub(src, i, i)

    if lineStart and (c == " " or c == "\t") then
      i = i + 1

    elseif c == "\n" then
      trimTail()
      put("\n")
      lineStart = true
      i = i + 1

    elseif c == "-" and string.sub(src, i + 1, i + 1) == "-" then
      local level = longOpen(src, i + 2)
      if level then
        -- A long comment. Keep its line breaks; replace it with a space if it
        -- has none, so "a--[[x]]b" cannot become "ab".
        local close = "]" .. string.rep("=", level) .. "]"
        local _, e = string.find(src, close, i, true)
        if not e then error("unfinished long comment at byte " .. i) end
        local body = string.sub(src, i, e)
        local _, breaks = string.gsub(body, "\n", "")
        if breaks == 0 then
          if not lineStart then put(" ") end
        else
          trimTail()
          put(string.rep("\n", breaks))
          lineStart = true
        end
        i = e + 1
      else
        -- To the end of the line; the newline itself is handled above.
        local e = string.find(src, "\n", i, true) or (len + 1)
        i = e
      end

    elseif c == '"' or c == "'" then
      local j = i + 1
      while true do
        local d = string.sub(src, j, j)
        if d == "" then error("unfinished string at byte " .. i) end
        if d == "\\" then
          j = j + 2
        elseif d == c then
          break
        elseif d == "\n" then
          error("newline in string at byte " .. i)
        else
          j = j + 1
        end
      end
      put(string.sub(src, i, j))
      lineStart = false
      i = j + 1

    elseif c == "[" and longOpen(src, i) then
      local level = longOpen(src, i)
      local close = "]" .. string.rep("=", level) .. "]"
      local _, e = string.find(src, close, i, true)
      if not e then error("unfinished long string at byte " .. i) end
      put(string.sub(src, i, e))
      lineStart = false
      i = e + 1

    else
      -- Ordinary code, up to the next character that needs a decision.
      local e = string.find(src, "[\n%-\"'%[]", i) or (len + 1)
      if e == i then e = i + 1 end
      put(string.sub(src, i, e - 1))
      lineStart = false
      i = e
    end
  end
  trimTail()
  return table.concat(out, "", 1, n)
end

return Strip
