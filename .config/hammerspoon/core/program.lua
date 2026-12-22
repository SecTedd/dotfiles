-- Programs in the background: a module starts a helper or a system tool and hears
-- how it ended, without Hammerspoon waiting for it.

local M = {}

M.NOT_STARTED = -1 -- the exit code start reports for a program macOS would not run

local inFlight = {} -- running tasks, held so they aren't garbage-collected before they end

-- start(path, arguments, done): run it, then done(code, stdout, stderr, killed).
-- killed: macOS ended it with a signal, which is what happens to a Bluetooth call
-- when the app that started it may not use Bluetooth
function M.start(path, arguments, done)
  local task
  task = hs.task.new(path, function(code, out, err)
    inFlight[task] = nil
    done(code, out or "", err or "", task:terminationReason() == "interrupt")
  end, arguments)
  if not task:start() then return done(M.NOT_STARTED, "", "", false) end
  inFlight[task] = true
end

-- failure(code, stderr): what went wrong, as text for an error box
function M.failure(code, err)
  if code == M.NOT_STARTED then return "helper could not be started" end
  local reason = err:gsub("%s+$", "")
  if reason == "" then return "helper exited with " .. code end
  return reason
end

-- missing(path): nothing there that can be run; a file that is no program counts too
function M.missing(path)
  local file = hs.fs.attributes(path)
  return not (file and file.permissions:find("x"))
end

return M
