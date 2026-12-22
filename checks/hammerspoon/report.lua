-- Health check: the running config as a whole (check_hammerspoon_report in checks/hammerspoon.sh).
print("ACC=" .. tostring(hs.accessibilityState())); print("DIR=" .. hs.configdir)
local c = hs.console.getConsole() or ""; local n = 0
for l in c:gmatch("[^\n]+") do if l:match("%*%* ") or l:match("[Ee]rror") then n = n + 1; print("ERRLINE=" .. l) end end
print("ERRS=" .. n)
local names = {}; for k in pairs(modules or {}) do table.insert(names, k) end; table.sort(names)
print("MODULES=" .. table.concat(names, " ")); print("FAILED=" .. table.concat(failedModules or {}, " "))
print("WATCHER=" .. tostring(configWatcher ~= nil))
local okr, reg = pcall(function() return #require("core.shortcuts").all() end); print("SHORTCUTS=" .. (okr and reg or 0))
local okt, tm = pcall(function() local t = require("modules.panel.tmux"); return #t.parse(hs.execute(t.command()) or "") end)
print("TMUXENTRIES=" .. (okt and tm or 0))
local execute, waits = hs.execute, 0; hs.execute = function(...) waits = waits + 1; return execute(...) end
pcall(require("modules.panel.entries").all); hs.execute = execute; print("OPENWAITS=" .. waits)
local panel = modules and modules.panel or {}; local open = panel.webview ~= nil and panel.webview:isVisible()
print("PANELTIMER=" .. (open and "open" or tostring((panel.lists or {}).refresher ~= nil)))

-- Hammerspoon runs Lua 5.4, so its own loadfile checks the syntax of every config file
-- (it compiles a file and runs nothing)
local function luaFiles(folder, found)
  for name in hs.fs.dir(folder) do
    local path = folder .. "/" .. name
    if name ~= "." and name ~= ".." then
      if hs.fs.attributes(path, "mode") == "directory" then
        luaFiles(path, found)
      elseif name:match("%.lua$") then
        found[#found + 1] = path
      end
    end
  end
  return found
end
local files = luaFiles(hs.configdir, {})
for _, path in ipairs(files) do
  local compiled, problem = loadfile(path)
  if not compiled then print("SYNTAX=" .. tostring(problem)) end
end
print("LUAFILES=" .. #files)
