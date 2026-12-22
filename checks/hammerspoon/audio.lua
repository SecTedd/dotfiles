-- Health check: the audio module (check_audio in checks/hammerspoon.sh).
local shortcuts, audio = require("core.shortcuts"), require("modules.audio")
local keys = {}
for _, e in ipairs(shortcuts.all()) do
  if e.group == "Audio" then keys[#keys + 1] = e.key end
end
print("KEYS=" .. table.concat(keys, ", "))
local enabled = 0
for _, hotkey in pairs(audio.hotkeys) do if hotkey.enabled then enabled = enabled + 1 end end
print("ENABLED=" .. enabled)
if hs.fs.attributes(audio.helper) then
  local _, _, kind, code = hs.execute("\"" .. audio.helper .. "\" state 2>/dev/null")
  print("HELPER=" .. tostring(kind) .. " " .. tostring(code))
end
