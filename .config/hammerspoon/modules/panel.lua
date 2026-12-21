-- ⌃⌥⌘ Space: the shortcut panel, a searchable list of every shortcut.
--
--   type          filter (fzf, fuzzy and ranked; keys also by name: "ctrl l", "cmd space", "enter")
--   ⌃J ⌃K ⌃N ⌃P   move (arrows work too)
--   ⏎ / click     run it. Hammerspoon: the action; tmux: the keys go to your active
--                 tmux client; fish (and copy-mode keys): copied to the clipboard
--   Esc, click outside, ⌃⌥⌘ Space   close
--
-- An entry can open a list of its own instead (core/shortcuts.lua describes lists;
-- the Bluetooth devices of modules/audio.lua are one): it takes the shortcuts' place,
-- typing filters it, ⏎ runs a row and the panel stays open, Esc goes back. A row can
-- open a further list, so lists stack: ⏎ goes a layer down, Esc a layer up. Such an
-- entry's own shortcut opens the panel straight at its list.
--
-- Files
--   panel.lua            this: the window (hs.webview), its JS bridge, show/hide, ⏎
--   panel/panel.html     the page: Catppuccin card, search field with count, list, footer
--   panel/entries.lua    collects the entries (Hammerspoon registry, tmux, fish data)
--   panel/search.lua     fzf --filter over the entries + modifier/key-aware ranking
--   panel/keys.lua       key labels: parsing, search words, query hints
--   panel/tmux.lua       tmux bindings read live, key presses sent to the active client
--   ../data/shortcuts.lua  fish entries and plugin-bound tmux keys (data only)
--
-- The window is created at load and shown/hidden, so opening is instant. Unused
-- for IDLE_RELEASE seconds it is released again, with its WebKit process
-- (30-100 MB); the next open creates it anew (~0.1 s). It opens centered on the
-- screen of the active window; sizes are fixed numbers shared with the page
-- (nothing is measured at run time).

local ui = require("core.ui")
local shortcuts = require("core.shortcuts")
local entries = require("modules.panel.entries")
local search = require("modules.panel.search")

local M = {}

local HTML = hs.configdir .. "/modules/panel/panel.html"

-- Layout in pixels; the page gets the same numbers (placeholders in panel.html)
local LAYOUT = {
  ROW_H = 34, MAX_ROWS = 14, HEADER_H = 48, FOOTER_H = 30,
  MAX_WIDTH = 820,    -- card width: WIDTH_PERCENT of the screen, at most this (14" MacBook: 756)
  WIDTH_PERCENT = 50,
  TOP_PERCENT = 22,   -- card top at this share of the screen height (Spotlight-like)
}
local SHADOW = 40 -- px around the card that its shadow needs
local SPRING_POINTS = 40 -- samples of a spring's path handed to the page
local SPRING_SETTLE = 8  -- the way back takes this many of its time constants; then it is at rest

-- spring(ms, bounce) -> a CSS transition timing ("<duration>ms linear(...)") that moves
-- like a spring let go once: to its end, past it to a far point, and softly back to
-- rest, without a second swing.
--   ms      the pace: one full swing of the spring would take this long; less is faster
--   bounce  how far past, above 0 and below 1 (0.2 is barely noticeable, 0.6 a clear dip)
-- Up to the far point this is the damped spring Apple describes for its own (duration
-- and bounce); a real one would swing on from there
local function spring(ms, bounce)
  local damping = 1 - bounce
  local pace = 2 * math.pi / (ms / 1000)
  local decay = damping * pace
  local swing = pace * math.sqrt(1 - damping ^ 2)
  local turn = math.pi / swing
  local overshoot = math.exp(-decay * turn)

  local function wayLeft(t)
    if t <= turn then
      return math.exp(-decay * t) * (math.cos(swing * t) + decay / swing * math.sin(swing * t))
    end
    local back = pace * (t - turn)
    return -overshoot * (1 + back) * math.exp(-back)
  end

  local restAfter = turn + SPRING_SETTLE / pace
  local points = {}
  for i = 0, SPRING_POINTS - 1 do
    points[#points + 1] = ("%.4f"):format(1 - wayLeft(restAfter * i / SPRING_POINTS))
  end
  points[#points + 1] = "1"
  return ("%dms linear(%s)"):format(math.floor(restAfter * 1000 + 0.5), table.concat(points, ", "))
end

-- Motion; the page gets these values (placeholders in panel.html). Three kinds:
local MOTION = {
  -- appear / disappear: the card comes in from APPEAR_SCALE times its width, fading
  -- in, and springs into place; it leaves growing to DISAPPEAR_SCALE times its size
  -- and fading
  APPEAR = spring(250, 0.62), APPEAR_SCALE = 1.07, APPEAR_FADE_MS = 110,
  DISAPPEAR_MS = 140, DISAPPEAR_SCALE = 1.05,
  -- grow / shrink: the list's height follows its rows on a soft spring, also
  -- while lists trade places
  RESIZE = spring(320, 0.22),
  -- step in / out: a list moves STEP_PX aside and fades while the next one comes in
  -- (a row that a changed filter brings in does the same from ROW_PX above)
  STEP_MS = 140, STEP_PX = 36, ROW_PX = 8,
}

-- The window's transparent border around the card: room for its shadow and for the
-- larger card it appears from and disappears to
local widest = math.max(MOTION.APPEAR_SCALE, MOTION.DISAPPEAR_SCALE)
LAYOUT.MARGIN = SHADOW + math.ceil(LAYOUT.MAX_WIDTH * (widest - 1) / 2)

local FOCUS_DELAY = 0.03 -- s between showing the window and focusing the search field
local RUN_DELAY = 0.05   -- s between giving the focus back and running the chosen action
local IDLE_RELEASE = 600 -- s unused after which the window and its WebKit process are released

---------------------------------------------------------------------------
-- State of one opening

local index = nil    -- search index over the current entries (search.index)
local previous = nil -- window or app that had the focus before the panel opened
local pageReady = false -- panel.html finished loading in the current window
local pending = nil -- a show() waiting for the page to load: { list =, rows = }
local closing = nil -- timer while the card fades out, before the window is hidden
local idleTimer = nil

-- Lists opened over the shortcuts (core/shortcuts.lua describes them). They stack:
-- ⏎ on an entry or a row that has a list goes one layer down, Esc one up
local stack = {}      -- the open lists; the last one is showing, none: the shortcuts are
local shownRows = {}  -- the showing list's rows, as last sent to the page
local loading = 0     -- counts the loads, so rows arriving for an earlier one are dropped

local function js(code)
  M.webview:evaluateJavaScript(code)
end

local createWindow -- defined below (needs hide/show)

-- What the page needs per entry (no functions)
local function pageEntries()
  local out = {}
  for i, e in ipairs(index.entries) do
    out[i] = {
      index = e.index, key = e.key, description = e.description, group = e.group,
      icon = e.icon and e.icon:encodeAsURLString(false, "PNG") or nil,
      iconTemplate = e.iconTemplate or false,
    }
  end
  return out
end

local function showResults(list)
  local indices = {}
  for i, e in ipairs(list) do indices[i] = e.index end
  js("panelSetResults(" .. hs.json.encode(indices) .. ")")
end

-- What the page needs per row of an opened list (no functions)
local function pageRows(rows)
  local out = {}
  for i, r in ipairs(rows) do
    out[i] = { glyph = r.glyph or "", name = r.name or "", status = r.status or "", tone = r.tone or "off" }
  end
  return out
end

local function leaveLists()
  stack, shownRows = {}, {}
  loading = loading + 1
end

-- The page's call that brings a list up with its rows, one layer down.
-- move: "down", or "none": the panel is opening straight at it
local function listCall(list, rows, move)
  local meta = {
    placeholder = list.placeholder or "", hint = list.hint or "",
    glyph = list.glyph or "", empty = list.empty or "",
  }
  return ("panelOpenList(%s, %s, %q)"):format(hs.json.encode(meta), hs.json.encode(pageRows(rows)), move)
end

local function sendRows(rows)
  js("panelSetRows(" .. hs.json.encode(pageRows(rows)) .. ")")
end

-- Read a list's rows. The first ones go to present(rows); later ones replace the
-- showing list's rows
local function readRows(list, present)
  loading = loading + 1
  local mine = loading
  local presented = false
  list.load(function(rows)
    if mine ~= loading or not M.webview then return end
    shownRows = rows
    if presented then return sendRows(rows) end
    presented = true
    present(rows)
  end)
end

-- One layer down: the list takes the place of what is showing, once its rows are
-- there, so a list only appears with something in it
local function descend(list)
  readRows(list, function(rows)
    stack[#stack + 1] = list
    js(listCall(list, rows, "down"))
  end)
end

-- One layer up: the page brings back what was left, as it was; a list is then read anew
local function ascend()
  stack[#stack] = nil
  shownRows = {}
  loading = loading + 1
  js("panelUp()")
  local below = stack[#stack]
  if below then readRows(below, sendRows) end
end

-- Frame on the screen of the active window
local function place()
  local win = hs.window.frontmostWindow()
  local screen = (win and win:screen()) or hs.mouse.getCurrentScreen() or hs.screen.mainScreen()
  local sf = screen:frame()
  local cardW = math.min(LAYOUT.MAX_WIDTH, math.floor(sf.w * LAYOUT.WIDTH_PERCENT / 100))
  local cardH = LAYOUT.HEADER_H + LAYOUT.MAX_ROWS * LAYOUT.ROW_H + LAYOUT.FOOTER_H
  local w, h = cardW + 2 * LAYOUT.MARGIN, cardH + 2 * LAYOUT.MARGIN
  M.webview:frame({
    x = sf.x + math.floor((sf.w - w) / 2),
    y = sf.y + math.floor(sf.h * LAYOUT.TOP_PERCENT / 100) - LAYOUT.MARGIN,
    w = w, h = h,
  })
  js("document.documentElement.style.setProperty('--width', '" .. cardW .. "px')")
end

local function focusPrevious()
  if previous and previous.focus then
    previous:focus()
  elseif previous and previous.activate then
    previous:activate()
  end
  previous = nil
end

-- Release the window when it hasn't been used for a while (memory), recreate on demand
function M.release()
  if idleTimer then idleTimer:stop(); idleTimer = nil end
  if M.webview and not M.webview:isVisible() then
    M.webview:delete()
    M.webview, pageReady, index = nil, false, nil
  end
end

local function releaseWhenIdle()
  if idleTimer then idleTimer:stop() end
  idleTimer = hs.timer.doAfter(IDLE_RELEASE, M.release)
end

-- Have the window and its page ready (created at load, and again after a release)
function M.warm()
  if M.webview then return end
  createWindow()
  releaseWhenIdle()
end

local function isOpen()
  return M.webview ~= nil and M.webview:isVisible() and not closing
end

local function putAway()
  if closing then closing:stop(); closing = nil end
  js("panelHide()") -- reset the page while it still renders (a hidden webview defers scripts)
  M.webview:hide()
  releaseWhenIdle()
end

-- Close and give the focus back. The card disappears first; with something to run
-- afterwards (once the focus has moved) the window goes at once, out of that action's way
local function hide(afterwards)
  if not isOpen() then return end
  leaveLists()
  if afterwards then
    putAway()
    focusPrevious()
    hs.timer.doAfter(RUN_DELAY, afterwards)
    return
  end
  js("panelFade()")
  focusPrevious()
  closing = hs.timer.doAfter(MOTION.DISAPPEAR_MS / 1000, putAway)
end

-- show([list, rows]): open the panel, at that list with its rows if given
local function show(list, rows)
  if closing then putAway() end
  M.warm()
  if not pageReady then pending = { list = list, rows = rows }; return end -- shown by the navigation callback
  if idleTimer then idleTimer:stop(); idleTimer = nil end
  previous = hs.window.frontmostWindow() or hs.application.frontmostApplication()
  index = search.index(entries.all())
  js("panelSetEntries(" .. hs.json.encode(pageEntries()) .. ")")
  showResults(index.entries)
  if list then
    stack = { list }
    js(listCall(list, rows, "none"))
  else
    leaveLists()
  end
  place()
  M.webview:show()
  local win = M.webview:hswindow()
  if win then win:focus() else hs.application.get("org.hammerspoon.Hammerspoon"):activate() end
  -- the field can take the focus once the window is key, a moment later
  hs.timer.doAfter(FOCUS_DELAY, function() js("panelShow()") end)
end

function M.toggle()
  if isOpen() then hide() else show() end
end

-- A list's own shortcut: open the panel at the list; pressed again, close it
function M.showList(list)
  if isOpen() and stack[#stack] == list then return hide() end
  if isOpen() then return descend(list) end
  M.warm()
  releaseWhenIdle() -- from now, so the window can't be released while the rows are read
  leaveLists()
  readRows(list, function(rows) show(list, rows) end)
end

-- Every entry, in display order (the health check counts them)
M.entries = entries.all

---------------------------------------------------------------------------
-- Messages from the page

local function run(i)
  local e = index and index.entries[i]
  if not e then return end
  if e.list then
    descend(e.list)
  elseif e.run then
    hide(e.run)
  elseif e.copy then
    hs.pasteboard.setContents(e.copy)
    hide()
    ui.flash("Copied: " .. e.copy)
  else
    hide()
  end
end

-- ⏎ on a row of a list: the panel stays open. The page names the row it means, so
-- rows that changed on the way here can't make ⏎ hit another one
local function runRow(position, name)
  local row = shownRows[position]
  if not row or (row.name or "") ~= name then return end
  if row.list then descend(row.list) elseif row.run then row.run() end
end

local bridge = hs.webview.usercontent.new("panel"):setCallback(function(message)
  if not isOpen() then return end -- a click while the card fades out comes too late
  local body = message.body or {}
  if body.action == "query" then
    search.query(index, tostring(body.text or ""), showResults)
  elseif body.action == "run" then
    run(tonumber(body.index))
  elseif body.action == "runRow" then
    runRow(tonumber(body.index), body.name)
  elseif body.action == "back" then
    ascend()
  elseif body.action == "close" then
    hide()
  end
end)

---------------------------------------------------------------------------
-- The window

local function pageHtml()
  local f = assert(io.open(HTML, "r"), "panel.html missing: " .. HTML)
  local html = f:read("a")
  f:close()
  return (html:gsub("__(%u[%u_]*)__", function(name)
    if name == "CARD_W" then return tostring(LAYOUT.MAX_WIDTH) end
    return tostring(LAYOUT[name] or MOTION[name] or ("__" .. name .. "__"))
  end))
end

-- The page as the window loads it (the health check reads its motion values)
M.page = pageHtml

createWindow = function()
  local w = hs.webview.new({ x = 0, y = 0, w = 100, h = 100 }, { developerExtrasEnabled = false }, bridge)
  w:windowStyle({ "borderless" })
  w:transparent(true):shadow(false) -- the card draws its own shadow, so it shrinks with the list
  w:level(hs.drawing.windowLevels.modalPanel)
  w:behavior(hs.drawing.windowBehaviors.moveToActiveSpace)
  w:allowTextEntry(true):allowGestures(false):allowNewWindows(false):deleteOnClose(false)
  w:windowCallback(function(action, _, state)
    if action == "focusChange" and state == false then hide() end -- a click outside closes it
  end)
  w:navigationCallback(function(action)
    if action == "didFinishNavigation" then
      pageReady = true
      if pending then
        local waiting = pending
        pending = nil
        show(waiting.list, waiting.rows)
      end
    end
  end)
  M.webview = w
  w:html(pageHtml())
end

M.warm()

M.hotkey = shortcuts.bind({ "ctrl", "alt", "cmd" }, "space", "General",
  "Shortcut panel: search all shortcuts", M.toggle)

shortcuts.presenter = M.showList

return M
