-- The window the window keys act on: the focused one, unless it is one of this
-- config's own overlays. Those are Hammerspoon's windows without a title bar (the
-- shortcut panel, which has the focus while it is open); they stay where they are.
--
--   focused.window()        -> hs.window, or nil
--   focused.isOverlay(win)  -> true for one of those overlays

local M = {}

function M.isOverlay(win)
  local app = win:application()
  return not win:isStandard() and app ~= nil and app:bundleID() == hs.processInfo.bundleID
end

function M.window()
  local win = hs.window.focusedWindow()
  if win and not M.isOverlay(win) then return win end
  return nil
end

return M
