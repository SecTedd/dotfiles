-- The lists opened over the panel's shortcuts (core/shortcuts.lua describes them). They
-- stack: ⏎ on an entry or a row that has a list goes one layer down, Esc one up.
--
-- Whatever comes up shows at once, with the rows of its last reading, and is read anew
-- in the background; the new rows replace the ones on screen. Until they are in, the
-- rows on screen are from before (M.waiting). A list can ask to be read again every
-- few seconds while it shows; no timer outlives that.

local M = {}

local panel = nil     -- the window's side, see M.attach
local stack = {}      -- the open lists; the last one is showing, none: the shortcuts are
local shownRows = {}  -- the showing list's rows, as last sent to the page
local loading = 0     -- counts the readings, so rows arriving for an earlier one are dropped
local rowsWaiting = false -- the showing list is being read, and its rows are remembered ones
local remembered = setmetatable({}, { __mode = "k" }) -- list -> its rows as last read
-- M.refresher: the timer that has the showing list read again, while it asks for that

-- attach(window): what the lists need of the panel's window, as functions
--   js(code)       run it in the page
--   isOpen()       the panel is showing
--   exists()       the window is there (unused for a while it is released)
--   showWaiting()  the page learns whether ⏎ waits
function M.attach(window)
  panel = window
end

-- The list that is showing; none: the shortcuts are
function M.showing()
  return stack[#stack]
end

function M.waiting()
  return rowsWaiting
end

function M.row(position)
  return shownRows[position]
end

-- What the page needs per row of an opened list (no functions)
local function pageRows(rows)
  local out = {}
  for i, r in ipairs(rows) do
    out[i] = { glyph = r.glyph or "", name = r.name or "", status = r.status or "", tone = r.tone or "off" }
  end
  return out
end

-- No list is being read any more: rows that still arrive are dropped, and the
-- showing list's refresh ends
local function dropReading()
  loading = loading + 1
  if M.refresher then M.refresher:stop(); M.refresher = nil end
end

-- Back to the shortcuts: no list is open
function M.leave()
  stack, shownRows, rowsWaiting = {}, {}, false
  dropReading()
end

-- The page's call that brings a list up with shownRows, one layer down.
-- move: "down", or "none": the panel is opening straight at it
local function listCall(list, move)
  local meta = {
    placeholder = list.placeholder or "", hint = list.hint or "",
    glyph = list.glyph or "", empty = list.empty or "",
  }
  return ("panelOpenList(%s, %s, %q)"):format(hs.json.encode(meta), hs.json.encode(pageRows(shownRows)), move)
end

local function sendRows()
  panel.js("panelSetRows(" .. hs.json.encode(pageRows(shownRows)) .. ")")
end

-- Read the list that comes up. With rows remembered from its last reading it comes up
-- at once and ⏎ waits for the new ones; a list never read before comes up with its
-- first rows, so it only appears with something in it. present(): bring the list up
-- with shownRows. Later rows replace the ones on screen, also those of the readings a
-- list asks for while it shows (its refresh)
function M.read(list, present)
  dropReading()
  local mine = loading
  local known = remembered[list]
  shownRows, rowsWaiting = known or {}, known ~= nil
  local presented = false

  local function bringUp()
    if presented then sendRows() else present() end
    presented = true
    panel.showWaiting()
  end

  local function show(rows)
    if mine ~= loading or not panel.exists() then return end
    remembered[list], shownRows, rowsWaiting = rows, rows, false
    bringUp()
  end

  if known then bringUp() end
  list.load(show)
  if list.refresh then
    M.refresher = hs.timer.doEvery(list.refresh, function()
      if panel.isOpen() then list.load(show) else dropReading() end
    end)
  end
end

-- The panel opens straight at this list, with the rows M.read brought
function M.openAt(list)
  stack = { list }
  panel.js(listCall(list, "none"))
end

-- One layer down: the list takes the place of what is showing
function M.descend(list)
  M.read(list, function()
    stack[#stack + 1] = list
    panel.js(listCall(list, "down"))
  end)
end

-- One layer up: the page brings back what was left, as it was; a list is then read anew
function M.ascend()
  stack[#stack] = nil
  panel.js("panelUp()")
  local below = stack[#stack]
  if below then return M.read(below, sendRows) end
  M.leave()
  panel.showWaiting()
end

return M
