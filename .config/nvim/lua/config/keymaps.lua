-- Keymaps are automatically loaded on the VeryLazy event
-- Default keymaps that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/keymaps.lua
-- Add any additional keymaps here

local map = vim.keymap.set

-- Exit insert mode with jk
map("i", "jk", "<Esc>", { desc = "Exit insert mode" })

-- Ctrl-hjkl: nvim windows and tmux panes alike (lua/config/tmux_navigate.lua)
for key, side in pairs({ h = "left", j = "down", k = "up", l = "right" }) do
  map("n", "<C-" .. key .. ">", function() require("config.tmux_navigate").go(key) end, { desc = "Window / tmux pane " .. side })
end

-- German layout: [ ] { } sit behind Option, so ö ä Ö Ä stand in for them. Recursive, so every
-- mapping on a bracket follows, also the ones a plugin adds later. The second key of [[ ]] [{ ...
-- is spelled out: the built-in commands read it without looking at mappings.
local function stand_in(keys)
  for umlaut, bracket in pairs(keys) do
    map({ "n", "x", "o" }, umlaut, bracket, { remap = true, desc = "Same as " .. bracket })
  end
end
stand_in({ ["ö"] = "[", ["ä"] = "]", ["Ö"] = "{", ["Ä"] = "}" })
stand_in({ ["[ö"] = "[[", ["[ä"] = "[]", ["]ö"] = "][", ["]ä"] = "]]", ["[Ö"] = "[{", ["]Ä"] = "]}" })

-- Keyboard scrolling (Hammerspoon ⌃⌥⌘ J/K, see ~/.config/hammerspoon/modules/scroll.lua) sends
-- Alt+wheel: scroll the current window by 3 lines, not the one under the mouse.
-- The real mouse wheel is unchanged.
map({ "n", "v", "i" }, "<M-ScrollWheelUp>", "<Cmd>normal! 3<C-y><CR>", { desc = "Scroll current window up" })
map({ "n", "v", "i" }, "<M-ScrollWheelDown>", "<Cmd>normal! 3<C-e><CR>", { desc = "Scroll current window down" })
