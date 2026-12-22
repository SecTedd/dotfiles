-- Health check: programs in the background (check_program in checks/hammerspoon.sh).
local program = require("core.program")
local missing = { program.missing("/nonexistent/helper"), program.missing(hs.configdir .. "/init.lua"), program.missing("/bin/sh") }
print("MISSING=" .. tostring(missing[1]) .. " " .. tostring(missing[2]) .. " " .. tostring(missing[3]))
print("FAILURE=" .. table.concat({
  program.failure(program.NOT_STARTED, ""), program.failure(4, ""), program.failure(1, "no such color space\n"),
}, ", "))
