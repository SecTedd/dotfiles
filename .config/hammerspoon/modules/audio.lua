-- Audio and Bluetooth:
--   ⌃⌥⌘ 8   Bluetooth devices: a list in the panel, ⏎ connects or disconnects
--   ⌃⌥⌘ 9   next audio output, a box names it
--   ⌃⌥⌘ 0   AirPods: noise cancellation <-> transparency (you hear the switch)
--
-- Another way to reach what macOS offers anyway, for paired devices only: nothing is
-- paired, scanned or made visible. Everything happens on a key press; no timer and no
-- watcher runs in between. Only while the Bluetooth list shows, its devices are read
-- again every few seconds (the panel's timer, gone with the list).
--
-- Hammerspoon has no Bluetooth binding and can't reach the AirPods' mode, so a small
-- helper does those parts: audio/helper.swift, compiled by setup.sh into audio/helper
-- (git-ignored). For Bluetooth it needs Hammerspoon's permission, which macOS can't
-- ask for: add Hammerspoon by hand under System Settings → Privacy & Security →
-- Bluetooth. Names and kinds come from macOS's system_profiler (the names as in
-- System Settings), the connection state and the battery from the helper.
--
-- This Mac (config.local.lua): audio = { ignoreOutputs = { "<output name>", ... } }
-- leaves outputs out of the ⌃⌥⌘ 9 round.

local ui = require("core.ui")
local shortcuts = require("core.shortcuts")
local machine = require("core.machine")

local M = {}

M.helper = hs.configdir .. "/modules/audio/helper"
local PROFILER = "/usr/sbin/system_profiler"
local MODS = { "ctrl", "alt", "cmd" }
local NO_AIRPODS = 3 -- the helper's exit code when no connected device has a listening mode
local REFRESH = 5    -- s between two reads of the devices while their list shows

local GLYPH = { -- Nerd Font, Material Design set
  bluetooth = utf8.char(0xF00AF), headphones = utf8.char(0xF02CB), headset = utf8.char(0xF02CE),
  mouse = utf8.char(0xF037D), keyboard = utf8.char(0xF030C), speaker = utf8.char(0xF04C3),
  monitor = utf8.char(0xF0379), laptop = utf8.char(0xF0322), volume = utf8.char(0xF057E),
}
local KIND_GLYPH = { -- by system_profiler's device_minorType
  Headphones = GLYPH.headphones, Headset = GLYPH.headset, Speaker = GLYPH.speaker,
  Mouse = GLYPH.mouse, Keyboard = GLYPH.keyboard,
}
local OUTPUT_GLYPH = { -- by hs.audiodevice's transport type
  ["Built-in"] = GLYPH.laptop, Bluetooth = GLYPH.headphones, ["Bluetooth Low Energy"] = GLYPH.headphones,
  DisplayPort = GLYPH.monitor, HDMI = GLYPH.monitor,
}

local inFlight = {} -- running tasks, held so they aren't garbage-collected before they end

local NOT_STARTED = -1 -- start's exit code for a program macOS would not run

-- start(program, arguments, done): run it in the background, then done(code, stdout, stderr, killed).
-- killed: macOS ended it with a signal, which is what happens to a Bluetooth call without the permission
local function start(program, arguments, done)
  local task
  task = hs.task.new(program, function(code, out, err)
    inFlight[task] = nil
    done(code, out or "", err or "", task:terminationReason() == "interrupt")
  end, arguments)
  if not task:start() then return done(NOT_STARTED, "", "", false) end
  inFlight[task] = true
end

-- A file that is no program counts as missing too
local function helperMissing()
  local helper = hs.fs.attributes(M.helper)
  return not (helper and helper.permissions:find("x"))
end

---------------------------------------------------------------------------
-- ⌃⌥⌘ 9: next audio output

local function outputs()
  local ignored = {}
  for _, name in ipairs(machine.get("audio").ignoreOutputs or {}) do ignored[name] = true end
  local list = {}
  for _, device in ipairs(hs.audiodevice.allOutputDevices()) do
    if not ignored[device:name()] then list[#list + 1] = device end
  end
  return list
end

function M.nextOutput()
  local list = outputs()
  if #list == 0 then return ui.flash("No audio output") end
  local current = hs.audiodevice.defaultOutputDevice()
  local position = 0 -- the current output is ignored or gone: start with the first
  for i, device in ipairs(list) do
    if current and device:uid() == current:uid() then position = i end
  end
  local output = list[position % #list + 1]
  local name = output:name() or "an unnamed output"
  if not output:setDefaultOutputDevice() then
    return ui.error("Audio output: could not switch to " .. name)
  end
  ui.flash((OUTPUT_GLYPH[output:transportType()] or GLYPH.volume) .. " " .. name)
end

---------------------------------------------------------------------------
-- ⌃⌥⌘ 0: the AirPods' listening mode

local switching = false

local function modeFailure(code, err)
  if code == NOT_STARTED then return "helper could not be started" end
  local reason = err:gsub("%s+$", "")
  if reason == "" then return "helper exited with " .. code end
  return reason
end

function M.toggleMode()
  if switching then return end
  if helperMissing() then
    return ui.error("AirPods mode: helper missing (modules/audio/helper)\nrun ~/dotfiles/setup.sh")
  end
  switching = true
  start(M.helper, { "mode", "toggle" }, function(code, _, err)
    switching = false
    if code == NO_AIRPODS then
      ui.flash("No AirPods connected")
    elseif code ~= 0 then
      ui.error("AirPods mode: " .. modeFailure(code, err))
    end
  end)
end

---------------------------------------------------------------------------
-- ⌃⌥⌘ 8: the Bluetooth list

-- "AA:BB:CC:00:11:22" (system_profiler) -> "aa-bb-cc-00-11-22" (the helper, IOBluetooth)
local function helperAddress(address)
  local dashed = address:lower():gsub(":", "-")
  return dashed
end

local function tableOrEmpty(value)
  if type(value) == "table" then return value end
  return {}
end

-- parseDevices(report): system_profiler's Bluetooth report as JSON -> the paired devices
-- by name, { { name =, address =, kind =, connected = }, ... }; nil if it can't be read
function M.parseDevices(report)
  local ok, data = pcall(hs.json.decode, report)
  local section = ok and tableOrEmpty(tableOrEmpty(data).SPBluetoothDataType)[1]
  if type(section) ~= "table" then return nil end
  local devices = {}
  local function collect(group, connected)
    for _, item in ipairs(tableOrEmpty(group)) do
      for name, facts in pairs(tableOrEmpty(item)) do
        local named = type(name) == "string" and type(facts) == "table"
        if named and type(facts.device_address) == "string" then
          devices[#devices + 1] = {
            name = name, address = helperAddress(facts.device_address),
            kind = facts.device_minorType, connected = connected,
          }
        end
      end
    end
  end
  collect(section.device_connected, true)
  collect(section.device_not_connected, false)
  table.sort(devices, function(a, b) return a.name:lower() < b.name:lower() end)
  return devices
end

local BATTERY_PARTS = { { "left", "L" }, { "right", "R" }, { "case", "Case" } }

local function batteryText(levels)
  if type(levels) ~= "table" then return "" end
  if type(levels.single) == "number" then return " · " .. levels.single .. " %" end
  local parts = {}
  for _, part in ipairs(BATTERY_PARTS) do
    local level = levels[part[1]]
    if type(level) == "number" then parts[#parts + 1] = part[2] .. " " .. level .. " %" end
  end
  if #parts == 0 then return "" end
  return " · " .. table.concat(parts, "  ")
end

-- status(device) -> the text right of its name, and the tone that colors it
function M.status(device)
  if device.busy then return device.busy, "busy" end
  if device.problem then return device.problem, "error" end
  if not device.connected then return "Not connected", "off" end
  return "Connected" .. batteryText(device.battery), "on"
end

-- parseStates(json): the helper's "state" output -> { [address] = { connected =, battery = } }
local function parseStates(json)
  local ok, states = pcall(hs.json.decode, json)
  return ok and tableOrEmpty(states) or {}
end

-- The helper's word on a device replaces system_profiler's: it has it from Bluetooth
-- itself, like its connect and disconnect
local function applyState(device, state)
  if type(state) ~= "table" then return end
  device.connected = state.connected == true
  device.battery = state.battery
end

-- readDevices(done): done(devices), or done(nil, name, status) with a message for one row.
-- system_profiler and the helper run side by side
local function readDevices(done)
  if helperMissing() then
    return done(nil, "Helper missing (modules/audio/helper)", "run ~/dotfiles/setup.sh")
  end
  local devices, states, denied
  local running = 2

  local function finish()
    running = running - 1
    if running > 0 then return end
    if denied then
      return done(nil, "Hammerspoon may not use Bluetooth", "System Settings → Privacy & Security → Bluetooth")
    end
    if not devices then return done(nil, "macOS gave no device list", "system_profiler failed") end
    for _, device in ipairs(devices) do applyState(device, states[device.address]) end
    done(devices)
  end

  start(PROFILER, { "SPBluetoothDataType", "-json" }, function(code, report)
    devices = code == 0 and M.parseDevices(report) or nil
    finish()
  end)
  start(M.helper, { "state" }, function(code, json, _, killed)
    denied = killed
    states = code == 0 and parseStates(json) or {}
    finish()
  end)
end

local function messageRow(name, status)
  return { { glyph = GLYPH.bluetooth, name = name, status = status, tone = "error" } }
end

-- The list's state outlives one coming-up of the list: the panel has it read again
-- while it shows, and a connect can still be under way when it comes up the next time
local devices = {}    -- the paired devices as last read
local present = nil   -- shows rows in the list as it is up now (the panel's show)
local reads = 0       -- counts the reads, so the answer to an earlier one is dropped
local reading = false -- the latest read is still under way
local working = false -- a connect or disconnect is; nothing else starts meanwhile
local failed = {}     -- address -> what went wrong there; gone with its next try or coming-up

local toggle -- defined below (a row calls it, and it shows the rows)

-- The devices as rows; ⏎ on one connects or disconnects it
local function showDevices()
  local rows = {}
  for i, device in ipairs(devices) do
    local status, tone = M.status(device)
    rows[i] = {
      glyph = KIND_GLYPH[device.kind] or GLYPH.bluetooth, name = device.name,
      status = status, tone = tone, run = function() toggle(device) end,
    }
  end
  present(rows)
end

local function read()
  reads = reads + 1
  local mine = reads
  reading = true
  readDevices(function(found, name, status)
    if mine ~= reads then return end
    reading = false
    if working then return end -- its row shows the progress; it ends with a read of its own
    if not found then return present(messageRow(name, status)) end
    devices = found
    for _, device in ipairs(devices) do device.problem = failed[device.address] end
    showDevices()
  end)
end

toggle = function(device)
  if working then return end
  working = true
  failed[device.address], device.problem = nil, nil
  device.busy = device.connected and "Disconnecting…" or "Connecting…"
  showDevices()
  start(M.helper, { device.connected and "disconnect" or "connect", device.address }, function(code)
    working = false
    if code == 0 then return read() end
    device.busy = nil
    device.problem = device.connected and "Could not disconnect" or "Could not connect"
    failed[device.address] = device.problem
    showDevices()
  end)
end

-- The list comes up (the panel hands a new show), or is due for its refresh (the same one)
local function loadDevices(show)
  if show ~= present then failed = {} end
  present = show
  if working then return showDevices() end
  if not reading then read() end
end

---------------------------------------------------------------------------

M.deviceList = {
  placeholder = "Bluetooth devices", hint = "connect / disconnect", glyph = GLYPH.bluetooth,
  empty = "No paired devices", load = loadDevices, refresh = REFRESH,
}

M.hotkeys = {
  devices = shortcuts.bind(MODS, "8", "Audio", "Bluetooth devices: connect or disconnect", M.deviceList),
  nextOutput = shortcuts.bind(MODS, "9", "Audio", "Next audio output", M.nextOutput),
  toggleMode = shortcuts.bind(MODS, "0", "Audio", "AirPods: noise cancellation / transparency", M.toggleMode),
}

return M
