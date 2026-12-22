-- Registry of every shortcut Hammerspoon provides, read by the panel
-- (modules/panel.lua). Modules bind their hotkeys through here instead of
-- hs.hotkey directly, so a shortcut can't exist without being listed.
-- While the screen is locked, nothing bound here starts.
--
--   shortcuts.bind(mods, key, group, description, pressed [, released [, repeatFn]])
--       binds and enables the hotkey; returns the hs.hotkey. pressed: a function, or a list (below)
--   shortcuts.new(...)        same, but not enabled (keys that only apply in one app)
--   shortcuts.add{ group=, key=<label>, description= [, run=fn | list=] [, icon=hs.image, iconTemplate=bool] }
--       an entry without a hotkey, e.g. a menu bar click (icon: shown in the panel row)
--   shortcuts.all()           the entries in registration order: { group, key, description, run | list }
--   shortcuts.label(mods, key)  -> "⌃⌥⌘ T"
--   shortcuts.guarded(fn [, locked])  fn, doing nothing while the screen is locked
--       (locked: a function to ask instead of the real lock test, for the health check)
--
-- Lists: instead of running something, an entry can open a list of its own in the panel.
-- ⏎ on it goes one layer down, Esc one layer up again. Its key opens the panel
-- straight at the list, and closes it when the list is showing. A list:
--   { placeholder = "Bluetooth devices", hint = "connect / disconnect", glyph = <text>,
--     empty = "No paired devices", load = function(show) ... end, refresh = <seconds> }
--   placeholder and glyph stand in the search field, hint next to ⏎, empty in a list without
--   rows; only load is required.
--   load runs each time the list comes up. It calls show(rows) once the rows are known
--   and again whenever they change (ignored once the list is left). The list comes up at
--   once with the rows of its last reading, and ⏎ does nothing until show brings new ones;
--   only a list never read before waits for them.
--   refresh: while the list shows, load runs again that often, with the same show, so it
--   must cope with being called while its last reading or a row's action is under way.
--   A row:
--   { glyph = <text>, name =, status =, tone = "on" | "off" | "busy" | "error", run = fn | list = }
--   tone colors the status. ⏎ calls run and the panel stays open, or opens the row's
--   own list a layer further down; a row with neither does nothing.
--   shortcuts.openList(list)  opens the panel at that list (the panel sets shortcuts.presenter)

local M = { entries = {} }

local MOD_NAME = { ctrl = "ctrl", control = "ctrl", alt = "alt", option = "alt", shift = "shift", cmd = "cmd", command = "cmd" }
local MOD_SYMBOL = { ctrl = "⌃", alt = "⌥", shift = "⇧", cmd = "⌘" }
local MOD_ORDER = { "ctrl", "alt", "shift", "cmd" } -- macOS order
local KEY_NAME = {
  ["return"] = "⏎", space = "Space", escape = "Esc", tab = "⇥", delete = "⌫", forwarddelete = "⌦",
  left = "←", right = "→", up = "↑", down = "↓", home = "Home", ["end"] = "End", pageup = "PgUp", pagedown = "PgDn",
}

function M.label(mods, key)
  local set = {}
  for _, m in ipairs(mods) do set[MOD_NAME[m:lower()] or m] = true end
  local label = ""
  for _, m in ipairs(MOD_ORDER) do
    if set[m] then label = label .. MOD_SYMBOL[m] end
  end
  local k = KEY_NAME[key:lower()] or (#key == 1 and key:upper() or key)
  return label .. " " .. k
end

function M.add(entry)
  assert(type(entry.group) == "string" and type(entry.key) == "string" and type(entry.description) == "string",
    "shortcuts.add needs group, key and description")
  M.entries[#M.entries + 1] = entry
  return entry
end

local function screenLocked()
  local session = hs.caffeinate.sessionProperties()
  return session ~= nil and session.CGSSessionScreenIsLocked == true
end

function M.guarded(fn, locked)
  if not fn then return nil end
  locked = locked or screenLocked
  return function()
    if not locked() then fn() end
  end
end

function M.openList(list)
  if M.presenter then M.presenter(list) end
end

-- What an entry's key does: the function itself, or for a list, opening it
-- (the entry then carries the list for the panel)
local function keyAction(entry, action)
  if type(action) ~= "table" then return action end
  entry.list = action
  return function() M.openList(action) end
end

local function register(enabled, mods, key, group, description, pressed, released, repeatFn)
  local entry = M.add({ group = group, key = M.label(mods, key), description = description })
  -- released stays unguarded: letting go only ever stops what a press started
  pressed = M.guarded(keyAction(entry, pressed))
  repeatFn = M.guarded(repeatFn)
  local hotkey = hs.hotkey.new(mods, key, pressed, released, repeatFn)
  if enabled then hotkey:enable() end
  if not entry.list then
    -- From the panel a hold-to-repeat key runs exactly one step
    entry.run = function()
      pressed()
      if released then released() end
    end
  end
  return hotkey
end

function M.bind(mods, key, group, description, pressed, released, repeatFn)
  return register(true, mods, key, group, description, pressed, released, repeatFn)
end

function M.new(mods, key, group, description, pressed, released, repeatFn)
  return register(false, mods, key, group, description, pressed, released, repeatFn)
end

function M.all()
  return M.entries
end

return M
