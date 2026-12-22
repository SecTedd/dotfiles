-- Health check: the centered window sizes (check_window_steps in checks/hammerspoon.sh).
local s = dofile(hs.configdir .. "/modules/windows/steps.lua")
local screen = { x = 0, y = 0, w = 1000, h = 500 }
local function at(step) return s.frame(step, screen) end
local first, second, last = s.STEPS[1], s.STEPS[2], s.STEPS[#s.STEPS]
print("ORDERED=" .. tostring(first.w == 1 and second.w < first.w and last.w < second.w))
print("FULL_SMALLER=" .. tostring(s.smaller(at(first), screen) == second))
print("FULL_LARGER=" .. tostring(s.larger(at(first), screen) == nil))
local near = at(second); near.w = near.w - 10
print("TOLERANT=" .. tostring(s.smaller(near, screen) == s.STEPS[3] and s.larger(near, screen) == first))
print("SMALLEST_SMALLER=" .. tostring(s.smaller(at(last), screen) == nil))
local f = s.frame({ w = 0.8, h = 0.9 }, { x = 10, y = 20, w = 1000, h = 500 })
print("FRAME=" .. f.x .. "," .. f.y .. "," .. f.w .. "," .. f.h)
local c = s.centered({ x = 0, y = 0, w = 300, h = 100 }, { x = 10, y = 20, w = 1000, h = 500 })
print("CENTERED=" .. c.x .. "," .. c.y .. "," .. c.w .. "," .. c.h)
