# Health check, section "Neovim": Lua syntax, the plugin pins, a headless start, the
# umlaut keys.

NVIM_DATA="$HOME/.local/share/nvim/lazy"

check_nvim_lua_syntax() {
  local bad="" count=0 f
  for f in $(find -L "$CONFIG/nvim" -name '*.lua' -not -path '*/.git/*'); do
    count=$((count + 1))
    luajit -b "$f" /dev/null 2>/dev/null || bad="$bad $f"
  done
  if [ -z "$bad" ] && [ $count -gt 0 ]; then
    ok "Lua syntax of the $count nvim config files (luajit)"
  else
    fail "nvim Lua syntax errors:$bad"
  fi
}

check_nvim_lockfile() {
  local lock="$CONFIG/nvim/lazy-lock.json" bad="" count=0 name want have
  for name in $(jq -r 'keys[]' "$lock"); do
    count=$((count + 1))
    want="$(jq -r --arg n "$name" '.[$n].commit' "$lock")"
    have="$(git -C "$NVIM_DATA/$name" rev-parse HEAD 2>/dev/null)"
    [ "$want" = "$have" ] || bad="$bad $name"
  done
  if [ -z "$bad" ]; then
    ok "all $count plugins installed at the commits in lazy-lock.json"
  else
    warn "plugins differ from lazy-lock.json (:Lazy restore or :Lazy sync):$bad"
  fi
}

# lazy.nvim wrapped so a headless start installs nothing, checks nothing and skips Mason
NVIM_HOOK='lua package.preload["lazy"] = function()
  package.preload["lazy"] = nil
  local lazy = dofile(vim.fn.stdpath("data") .. "/lazy/lazy.nvim/lua/lazy/init.lua")
  package.loaded["lazy"] = lazy
  local setup = lazy.setup
  lazy.setup = function(opts)
    opts.install = vim.tbl_extend("force", opts.install or {}, { missing = false })
    opts.checker = { enabled = false }
    opts.change_detection = { enabled = false }
    table.insert(opts.spec, { "mason-org/mason.nvim", enabled = false })
    table.insert(opts.spec, { "mason-org/mason-lspconfig.nvim", enabled = false })
    return setup(opts)
  end
  return lazy
end'

# After startup: how many plugins loaded, and every error message
NVIM_REPORT='lua vim.defer_fn(function()
  local s = require("lazy").stats()
  local errs = vim.tbl_filter(function(m) return m:match("[Ee]rror") ~= nil end,
    vim.split(vim.api.nvim_exec2("messages", { output = true }).output, "\n"))
  io.stdout:write("LOADED=" .. s.loaded .. "/" .. s.count .. "\n")
  for _, e in ipairs(errs) do io.stdout:write("ERR=" .. e .. "\n") end
  vim.cmd("qa!")
end, 1500)'

# Headless start with state and cache redirected to the temp dir
check_nvim_startup() {
  local out
  out="$(cd "$TMP" && XDG_STATE_HOME="$TMP/state" XDG_CACHE_HOME="$TMP/cache" NVIM_LOG_FILE="$TMP/nvim.log" \
    with_timeout 30 nvim --headless -i NONE --cmd "$NVIM_HOOK" -c "$NVIM_REPORT" 2>&1)"
  if printf '%s\n' "$out" | grep -q '^LOADED=' && ! printf '%s\n' "$out" | grep -qE '^ERR=|E[0-9]+:|stack traceback'; then
    ok "nvim starts headless without errors ($(value_of "$out" LOADED) plugins loaded at startup)"
  else
    fail "nvim start problems:"
    detail "$out"
  fi
}

# ö ä Ö Ä stand in for [ ] { } (lua/config/keymaps.lua). In a plain nvim with only that file,
# every command is typed into a scratch buffer with the umlauts and with the real keys: mode,
# selection, cursor and text must come out the same, and the real keys must do something.
check_nvim_umlaut_keys() {
  local out
  out="$(cd "$TMP" && XDG_STATE_HOME="$TMP/state" NVIM_LOG_FILE="$TMP/nvim.log" with_timeout 20 \
    nvim --headless --clean --cmd "set rtp+=$CONFIG/nvim" -c 'lua require("config.keymaps")
      local TEXT = { "first", "", "{", "  call(list[1], { key = (1 + 2) })", "}", "", "{", "  second", "}", "", "last" }
      local INSIDE = { 4, 28 }
      local BRACKET_OF = { ["ö"] = "[", ["ä"] = "]", ["Ö"] = "{", ["Ä"] = "}" }
      local COMMANDS = { "Ö", "Ä", "2Ä", "öö", "ää", "öä", "äö", "öÖ", "äÄ", "ö(", "ä)", "ä<Space>",
        "dÄ", "dää", "döÖ", "vÖ", "väÄ" }
      local function say(key, value) io.stdout:write(key .. "=" .. tostring(value) .. "\n") end
      local function type_keys(typed) vim.api.nvim_feedkeys(vim.keycode(typed), "mx", false) end
      local function with_brackets(typed)
        for umlaut, bracket in pairs(BRACKET_OF) do typed = typed:gsub(umlaut, bracket) end
        return typed
      end
      local function state_after(typed)
        vim.api.nvim_buf_set_lines(0, 0, -1, false, TEXT)
        vim.api.nvim_win_set_cursor(0, INSIDE)
        type_keys(typed)
        local state = { vim.fn.mode(), vim.fn.getpos("v"), vim.fn.getpos("."), vim.api.nvim_buf_get_lines(0, 0, -1, false) }
        type_keys("<Esc>")
        return vim.json.encode(state)
      end
      local untouched = state_after("")
      for _, typed in ipairs(COMMANDS) do
        local wanted = state_after(with_brackets(typed))
        if wanted == untouched then say("NO_EFFECT", with_brackets(typed)) end
        if state_after(typed) ~= wanted then say("DIFFERENT", typed) end
      end
      state_after("oöäÖÄ")
      say("TYPED", vim.trim(vim.api.nvim_get_current_line()))
      say("PLAYED", #COMMANDS)' -c 'qa!' 2>&1)"
  if has_line "$out" 'TYPED=öäÖÄ' && [ -n "$(value_of "$out" PLAYED)" ] \
      && ! printf '%s\n' "$out" | grep -qE '^(NO_EFFECT|DIFFERENT)='; then
    ok "nvim: ö ä Ö Ä do what [ ] { } do ($(value_of "$out" PLAYED) commands typed both ways) and stay text in insert mode"
  else
    fail "nvim umlaut keys (lua/config/keymaps.lua) self-test:"
    detail "$out"
  fi
}

# ö ä Ö Ä also name the bracket text objects and surroundings (lua/plugins/umlaut_keys.lua).
# With the real config and its plugins, every command is typed with the umlaut and with the
# bracket: mode, cursor and text must come out the same. The surroundings are copies of
# mini.surround's own entries, so a copy that has drifted from the plugin fails here.
check_nvim_umlaut_objects() {
  local out
  out="$(cd "$TMP" && XDG_STATE_HOME="$TMP/state" XDG_CACHE_HOME="$TMP/cache" NVIM_LOG_FILE="$TMP/nvim.log" \
    with_timeout 30 nvim --headless -i NONE --cmd "$NVIM_HOOK" \
    -c 'lua require("lazy").load({ plugins = { "mini.ai", "mini.surround" } })
      local LINE = "x = { a: [ 1, 2, (3, word) ], b: [5, 6] }"
      local AT_START, IN_LIST, IN_PARENS = 1, 12, 22
      local BRACKET_OF = { ["ö"] = "[", ["ä"] = "]", ["Ö"] = "{", ["Ä"] = "}" }
      local COMMANDS = {
        [AT_START] = { "dinö", "cinÖx<Esc>" },
        [IN_LIST] = { "diö", "daö", "diä", "daä", "diÖ", "daÖ", "diÄ", "daÄ", "ciäx<Esc>", "viöd",
          "gsdö", "gsdä", "gsdÖ", "gsdÄ", "gsrö)", "gsrä)", "gsrÖ)", "gsrÄ)", "gsfä", "gsFö" },
        [IN_PARENS] = { "gsr)ö", "gsr)ä", "gsr)Ö", "gsr)Ä", "gsaiwö", "gsaiwä", "gsaiwÖ", "gsaiwÄ" },
      }
      local played = 0
      local function say(key, value) io.stdout:write(key .. "=" .. tostring(value) .. "\n") end
      local function type_keys(typed) vim.api.nvim_feedkeys(vim.keycode(typed), "mx", false) end
      local function with_brackets(typed)
        for umlaut, bracket in pairs(BRACKET_OF) do typed = typed:gsub(umlaut, bracket) end
        return typed
      end
      local function state_after(column, typed)
        vim.api.nvim_buf_set_lines(0, 0, -1, false, { LINE })
        vim.fn.cursor(1, column)
        type_keys(typed)
        local state = { vim.fn.mode(), vim.fn.getpos("."), vim.api.nvim_get_current_line() }
        type_keys("<Esc>")
        return vim.json.encode(state)
      end
      for column, commands in pairs(COMMANDS) do
        local untouched = state_after(column, "")
        for _, typed in ipairs(commands) do
          local wanted = state_after(column, with_brackets(typed))
          if wanted == untouched then say("NO_EFFECT", with_brackets(typed)) end
          if state_after(column, typed) ~= wanted then say("DIFFERENT", typed) end
          played = played + 1
        end
      end
      say("PLAYED", played)' -c 'qa!' 2>&1)"
  if [ -n "$(value_of "$out" PLAYED)" ] && ! printf '%s\n' "$out" | grep -qE '^(NO_EFFECT|DIFFERENT)=|E[0-9]+:'; then
    ok "nvim: ö ä Ö Ä name the same text objects and surroundings as [ ] { } ($(value_of "$out" PLAYED) commands typed both ways)"
  else
    fail "nvim umlaut text objects and surroundings (lua/plugins/umlaut_keys.lua) self-test:"
    detail "$out"
  fi
}

check_neovim() {
  check_nvim_lua_syntax
  check "nvim >= 0.11 (LazyVim requirement)" nvim --headless --clean -c 'if has("nvim-0.11") | qa | else | cq | endif'
  check_nvim_umlaut_keys
  if [ ! -d "$NVIM_DATA/lazy.nvim" ]; then
    warn "nvim plugins not installed yet: start nvim once (it installs lazy.nvim and the plugins from lazy-lock.json)"
    return
  fi
  check_nvim_lockfile
  check_nvim_startup
  check_nvim_umlaut_objects
}
