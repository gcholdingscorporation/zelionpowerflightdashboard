-- tools/strip.lua: the build ships the widget without its comments. The build
-- itself compares bytecode before and after, which is the real proof; these
-- pin the cases a stripper most easily gets wrong, so a broken one fails here
-- with a readable message rather than only as a refused build.

return function(H)

local Strip = require("strip")

H.group("strip: comments out, program unchanged")

local function same(src)
  local out = Strip.strip(src)
  H.eq(string.dump(load(out), true), string.dump(load(src), true),
       "changed the program: " .. out)
  local _, a = string.gsub(src, "\n", "")
  local _, b = string.gsub(out, "\n", "")
  H.eq(b, a, "moved line numbers")
  return out
end

H.test("drops line and long comments, and indentation", function()
  local out = same("  local a = 1 -- one\n  --[[ two\n  three ]]\n  return a\n")
  H.eq(out, "local a = 1\n\n\nreturn a\n")
end)

H.test("leaves strings alone, even ones that look like comments", function()
  local out = same('local s = "x -- y" .. \'it\\\'s --\' .. [[ -- \n  kept ]]\nreturn s\n')
  H.truthy(string.find(out, '"x -- y"', 1, true), out)
  H.truthy(string.find(out, "[[ -- \n  kept ]]", 1, true), out)
end)

H.test("a comment between two tokens does not join them", function()
  same("local a, b = 2, 3\nreturn a--[[x]]and b\n")
  same("local a = 2\nreturn a--[==[\n]==]-1\n")
end)

H.test("an expression that only looks like a comment is code", function()
  local out = same("local a, b = 3, 1\nreturn a - -b\n")
  H.truthy(string.find(out, "a - -b", 1, true), out)
end)

H.test("the shipped file is the stripped build", function()
  local realIo = (require("mock_edgetx").realIo) or io
  local f = realIo.open("dist/WIDGETS/ZelionDash/main.lua", "r")
  local src = f:read("a"); f:close()
  -- Past the header, no line of code should still open with a comment.
  local first = string.find(src, "\nlocal ZD", 1, true)
  H.falsy(string.find(string.sub(src, first), "\n%-%-"), "a comment survived")
end)

end
