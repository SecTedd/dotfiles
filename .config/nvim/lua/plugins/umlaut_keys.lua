-- ö ä Ö Ä as names of the bracket text objects and surroundings (diö = di[, gsdÖ = gsd{).
-- mini.ai and mini.surround read that key themselves, past the stand-ins in config/keymaps.lua.
local BRACKET_OF = { ["ö"] = "[", ["ä"] = "]", ["Ö"] = "{", ["Ä"] = "}" }

local function same_textobject_as(bracket)
  return function(ai_type, _, opts)
    return require("mini.ai").find_textobject(ai_type, bracket, opts)
  end
end

local function textobjects()
  local objects = {}
  for umlaut, bracket in pairs(BRACKET_OF) do
    objects[umlaut] = same_textobject_as(bracket)
  end
  return objects
end

-- mini.surround has no way to say "same as [": these are copies of its own [ ] { } entries
-- (H.builtin_surroundings in lua/mini/surround.lua). The health check types both keys and
-- compares, so a copy that has drifted from the plugin shows there.
local surroundings = {
  ["ö"] = { input = { "%b[]", "^.%s*().-()%s*.$" }, output = { left = "[ ", right = " ]" } },
  ["ä"] = { input = { "%b[]", "^.().*().$" }, output = { left = "[", right = "]" } },
  ["Ö"] = { input = { "%b{}", "^.%s*().-()%s*.$" }, output = { left = "{ ", right = " }" } },
  ["Ä"] = { input = { "%b{}", "^.().*().$" }, output = { left = "{", right = "}" } },
}

return {
  { "nvim-mini/mini.ai", opts = { custom_textobjects = textobjects() } },
  { "nvim-mini/mini.surround", opts = { custom_surroundings = surroundings } },
}
