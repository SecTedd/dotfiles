-- Health check: the menu bar icons (check_menubar_icons in checks/hammerspoon.sh).
local function size(image) local s = image:size(); return string.format("%gx%g", s.w, s.h) end
local caffeine, claude = require("modules.caffeine"), require("modules.claude")
print("CAFFEINE=" .. size(caffeine.awake.spec.menubar.on) .. " " .. size(caffeine.awake.spec.menubar.off))
print("CLAUDE=" .. size(claude.sounds.spec.menubar.on) .. " " .. size(claude.sounds.spec.menubar.off))
local rows = 0
for _, e in ipairs(require("core.shortcuts").all()) do if e.icon and e.iconTemplate then rows = rows + 1 end end
print("ICONROWS=" .. rows)
