-- Health check: the panel page and its springs (check_panel_motion in checks/hammerspoon.sh).
local page = require("modules.panel").page()
print("PLACEHOLDERS=" .. select(2, page:gsub("__%u[%u_]*__", "")))
local function shape(name)
  local points = {}
  local curve = page:match("%-%-" .. name .. ": %d+ms linear%((.-)%)") or ""
  for value in curve:gmatch("[%d.]+") do points[#points + 1] = tonumber(value) end
  local turns = 0
  for i = 3, #points do
    if (points[i] - points[i - 1]) * (points[i - 1] - points[i - 2]) < 0 then turns = turns + 1 end
  end
  return turns .. " turn, ends at " .. tostring(points[#points])
end
print("APPEAR=" .. shape("appear"))
print("RESIZE=" .. shape("resize"))
