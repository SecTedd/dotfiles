-- Health check: the registry's lock guard (check_lock_guard in checks/hammerspoon.sh).
local shortcuts = require("core.shortcuts")
local ran = 0
local function count() ran = ran + 1 end
shortcuts.guarded(count, function() return true end)()
print("LOCKED_RUNS=" .. ran)
shortcuts.guarded(count, function() return false end)()
print("UNLOCKED_RUNS=" .. ran)
print("NOTHING=" .. tostring(shortcuts.guarded(nil)))
