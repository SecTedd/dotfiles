-- Audio:
--   ⌃⌥⌘ 9   next audio output, a box names it
--   ⌃⌥⌘ 0   AirPods: noise cancellation <-> transparency (you hear the switch)
--
-- Another way to reach what macOS offers anyway. Everything happens on a key press; no
-- timer and no watcher runs in between.
--
-- Hammerspoon can't reach the AirPods' mode, so a small helper does that part:
-- audio/helper.swift, compiled by setup.sh into audio/helper (git-ignored).
--
-- This Mac (config.local.lua): audio = { ignoreOutputs = { "<output name>", ... } }
-- leaves outputs out of the ⌃⌥⌘ 9 round.

local ui = require("core.ui")
local shortcuts = require("core.shortcuts")
local machine = require("core.machine")
local program = require("core.program")

local M = {}

M.helper = hs.configdir .. "/modules/audio/helper"
local MODS = { "ctrl", "alt", "cmd" }
local NO_AIRPODS = 3 -- the helper's exit code when no connected device has a listening mode

local GLYPH = { -- Nerd Font, Material Design set
  headphones = utf8.char(0xF02CB), monitor = utf8.char(0xF0379),
  laptop = utf8.char(0xF0322), volume = utf8.char(0xF057E),
}
local OUTPUT_GLYPH = { -- by hs.audiodevice's transport type
  ["Built-in"] = GLYPH.laptop, Bluetooth = GLYPH.headphones, ["Bluetooth Low Energy"] = GLYPH.headphones,
  DisplayPort = GLYPH.monitor, HDMI = GLYPH.monitor,
}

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

function M.toggleMode()
  if switching then return end
  if program.missing(M.helper) then
    return ui.error("AirPods mode: helper missing (modules/audio/helper)\nrun ~/dotfiles/setup.sh")
  end
  switching = true
  program.start(M.helper, { "mode", "toggle" }, function(code, _, err)
    switching = false
    if code == NO_AIRPODS then
      ui.flash("No AirPods connected")
    elseif code ~= 0 then
      ui.error("AirPods mode: " .. program.failure(code, err))
    end
  end)
end

---------------------------------------------------------------------------

M.hotkeys = {
  nextOutput = shortcuts.bind(MODS, "9", "Audio", "Next audio output", M.nextOutput),
  toggleMode = shortcuts.bind(MODS, "0", "Audio", "AirPods: noise cancellation / transparency", M.toggleMode),
}

return M
