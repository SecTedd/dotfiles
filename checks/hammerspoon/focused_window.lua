-- Health check: the window the window keys act on (check_focused_window in checks/hammerspoon.sh).
local focused = require("core.focused")
local function window(standard, bundle)
  local app = bundle and { bundleID = function() return bundle end }
  return { isStandard = function() return standard end, application = function() return app end }
end
local own = hs.processInfo.bundleID
print("PANEL=" .. tostring(focused.isOverlay(window(false, own))))
print("OWN_STANDARD=" .. tostring(focused.isOverlay(window(true, own))))
print("OTHER_BORDERLESS=" .. tostring(focused.isOverlay(window(false, "com.example.app"))))
print("NO_APP=" .. tostring(focused.isOverlay(window(false, nil))))
local used = 0
for _, name in ipairs({ "windows", "windowmode" }) do
  local file = io.open(hs.configdir .. "/modules/" .. name .. ".lua")
  local source = file:read("a")
  file:close()
  if source:find("focused.window()", 1, true) and not source:find("hs.window.focusedWindow", 1, true) then used = used + 1 end
end
print("USED_BY=" .. used)
