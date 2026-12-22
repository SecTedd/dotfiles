-- Health check: the Bluetooth module (check_bluetooth in checks/hammerspoon.sh).
local shortcuts, bluetooth = require("core.shortcuts"), require("modules.bluetooth")
local keys = {}
for _, e in ipairs(shortcuts.all()) do
  if e.group == "Bluetooth" then keys[#keys + 1] = e.key .. (e.list and " (list)" or "") end
end
print("KEYS=" .. table.concat(keys, ", "))
local lists = 0
for _, e in ipairs(require("modules.panel").entries()) do
  if e.group == "Bluetooth" and e.list then lists = lists + 1 end
end
print("PANELLISTS=" .. lists)
print("REFRESH=" .. tostring(bluetooth.deviceList.refresh))
print("ENABLED=" .. tostring(bluetooth.hotkey.enabled))
local report = [[{"SPBluetoothDataType":[{"device_connected":[{"Zeta":{"device_address":"AA:BB:CC:00:11:22",
  "device_minorType":"Headphones"}}],"device_not_connected":[{"alpha":{"device_address":"11:22:33:44:55:66"}}]}]}]]
local parsed = {}
for _, d in ipairs(bluetooth.parseDevices(report) or {}) do
  parsed[#parsed + 1] = d.name .. " " .. d.address .. " " .. tostring(d.kind) .. " " .. tostring(d.connected)
end
print("PARSED=" .. table.concat(parsed, ", "))
print("NODEVICES=" .. #(bluetooth.parseDevices([[{"SPBluetoothDataType":[{}]}]]) or { "unreadable" }))
local odd = [[{"SPBluetoothDataType":[{"device_connected":[7,{"Nameless":3},[{"device_address":"AA:BB:CC:00:11:22"}] ],
  "device_not_connected":"none"}]}]]
print("ODDSHAPES=" .. #(bluetooth.parseDevices(odd) or { "unreadable" }))
local function status(device)
  local text, tone = bluetooth.status(device)
  return text .. " = " .. tone
end
print("STATUS=" .. table.concat({
  status({ connected = true, battery = { single = 92 } }),
  status({ connected = true, battery = { left = 80, right = 75, case = 60 } }),
  status({ connected = true }), status({ connected = false }),
  status({ connected = true, busy = "Disconnecting…" }), status({ connected = false, problem = "Could not connect" }),
}, ", "))
if hs.fs.attributes(bluetooth.helper) then
  local _, _, kind, code = hs.execute("\"" .. bluetooth.helper .. "\" state")
  print("HELPER=" .. tostring(kind) .. " " .. tostring(code))
end
