# dotfiles

All my macOS config in one place. The folder mirrors `~`; [GNU Stow](https://www.gnu.org/software/stow/)
links everything into place. Nothing in here is tied to one Mac or one job: identity, hosts and
work paths live in git-ignored local files (see below), so the same repo serves a work Mac
(Bitbucket) and a private one (GitHub).

## New Mac

1. Install [Homebrew](https://brew.sh) (it installs the Xcode command line tools, which bring `git`).
   An Apple Silicon Mac is assumed: the scripts look for Homebrew in `/opt/homebrew`.
2. ```
   git clone <repo> ~/dotfiles && ~/dotfiles/setup.sh
   ```
   `setup.sh` installs the Brewfile packages, links the repo into `~`, sets up fish (login
   shell, Oh My Fish), the tmux plugins and the yazi flavor, points Hammerspoon at its config
   and compiles its helpers, creates the local files from `templates/`, sets the macOS
   preferences (`macos.sh`) and finishes with the health check. It asks for your password twice
   (fish as login shell) and before it moves anything that is in the way aside.
3. By hand afterwards:
   - System Settings → Privacy & Security: Hammerspoon under Accessibility and under Bluetooth
     (`+`; macOS never asks for this one), the terminal under Full Disk Access (two screen zoom
     preferences need it)
   - fill in the local files, add SSH keys
   - `nvm install --lts`, `pyenv install ...`

`setup.sh --dry-run` prints what it would do and changes nothing, `--verbose` also lists what
was already fine, `--help` lists the options.

## Updating a Mac

```
cd ~/dotfiles && git pull && ./setup.sh
```
Every step checks first and only does what's missing (new packages, plugins, links, templates,
helpers). Nothing is upgraded; `brew upgrade` stays a separate decision.

## Pins

Everything `setup.sh` downloads is pinned to a commit or tag from its official repo (the list is
at the top of the script); an installed copy at another commit is moved back to the pin. Also
pinned: the Catppuccin tag in `tmux.conf`, the yazi flavor in `.config/yazi/package.toml`, the
nvim plugins in `lazy-lock.json`. Homebrew has no pins; it installs current versions.

```
./setup.sh --pins   # pinned / installed / latest upstream, per piece (read-only)
```
To update deliberately: read the upstream changes, change the pin in the repo, pull on each
Mac and run `setup.sh`. For nvim: `:Lazy update` rewrites the lock file; commit it.

## Health check

```
bash ~/dotfiles/health-check.sh            # read-only, ~15 s
bash ~/dotfiles/health-check.sh --online   # also tests the SSH login to every host in ~/.ssh/config.local
bash ~/dotfiles/health-check.sh --verbose  # also every passed check (default: warnings, failures, notes)
```
It is the verification for everything in here: every feature has its checks there, and it
proves at the end that it changed no file in the repo.

## Machine-specific settings (local files)

Whatever differs per Mac or job stays out of the repo. It lives in git-ignored local files
(`*.local`, `*.local.*`) that the shared config includes when they exist. `setup.sh` creates
each from its template in `templates/`, which shows the format. Examples:

- `~/.config/git/config.local`: name, email, host rules, a second identity
- `~/.ssh/config.local`: the git hosts and their keys
- `~/.claude/plugins.local.json`: the Claude Code plugins of this Mac

## Hammerspoon

`init.lua` loads the shared `core/`, then each module in `modules/` on its own: a broken one
shows its error in a box and the rest keeps working. Every shortcut is listed in the panel
(⌃⌥⌘ Space), and none starts while the screen is locked.

| Module | Keys | Does |
|---|---|---|
| `apps` | ⌃⌥⌘ + letter | focus an app, cycle its windows, hide |
| `tabs` | ⌃⌥⌘ H / L | previous / next tab in any app |
| `scroll` | ⌃⌥⌘ J / K | smooth scroll in any app |
| `chrome` | ⌃⌥⌘ O / I | back / forward in Chrome |
| `windows` | ⌃⌥ + ⏎, arrows, H L U I J K C, + - | maximize, monitors, halves, quarters, center, grow / shrink |
| `windowmode` | ⌃⌥ W | move and resize a window with hjkl |
| `caffeine` | menu bar icon, tmux `prefix C` | keep the display awake |
| `claude` | menu bar icon | Claude Code alerts and their sound switch |
| `colorpicker` | ⌃⌥⌘ C | pick a color from the screen; its hex goes to the clipboard |
| `bluetooth` | ⌃⌥⌘ 8 | the paired devices as a list in the panel, `⏎` connects or disconnects one |
| `audio` | ⌃⌥⌘ 9 / 0 | next audio output / AirPods: noise cancellation ↔ transparency |
| `panel` | ⌃⌥⌘ Space | searchable list of every shortcut (Hammerspoon, tmux, fish), `⏎` runs it |

## Claude Code

Three layers keep a Claude session in check; the health check covers each.

- **Guard** (`.claude/claude-guard.sh`): every shell command passes through it. A match in
  `guard-ask` prompts for approval, also in auto mode; a match in `guard-deny` is refused.
- **Read-only mode** (tmux `prefix R`): for the Claude in the current pane. Edits and shell
  commands that write are refused, the ones that read run, anything else asks.
- **Sandbox** (`sandbox` in `settings.json`): shell commands write only inside the project
  folder, a temp dir and the package caches, reach only the allowed hosts (package registries,
  GitHub, Bitbucket) and cannot read `~/.ssh` and the other key files. Start Claude in the
  project folder, not in `~`, or the writable area is your whole home.

## Good to know

- **German keyboard.** In nvim, lazygit and yazi `ö` `ä` `Ö` `Ä` stand in for `[` `]` `{` `}`.
- **Ghostty** shows no title bar: move the window with the ⌃⌥ keys, or ⌥-drag its frame.
- **macOS preferences.** To take on a system keyboard shortcut: change it in System Settings,
  `./macos.sh --save <its number>`, commit.
- **Rust** is a per-Mac install, not a Brewfile entry: rustup with `--no-modify-path`.
- **`~/.ssh/config`** is in this repo: keep the Includes of tools that offer to "manage" it in
  `~/.ssh/config.local`.

## Licenses and credits

This repo is MIT licensed (`LICENSE`). The adapted third-party code below keeps its own licenses:

- Claude Code integration (`.claude/claude-announce.sh`, `claude-fleet.sh`, `claude-menu.sh`,
  `hammerspoon/modules/claude.lua`, parts of `tmux.conf`): adapted from [scorphus/tmux-claude-integration](https://github.com/scorphus/tmux-claude-integration),
  BSD 3-Clause, see `LICENSES/tmux-claude-integration.txt`.
- `hammerspoon/core/icon.lua` and the menu bar icons in `hammerspoon/modules/caffeine.lua` and
  `modules/claude.lua`, `macos.sh`, `tmux/window-menu.sh` and fish copy key bindings: adapted
  from [scorphus/scorphiles](https://github.com/scorphus/scorphiles), Apache 2.0, see
  `LICENSES/scorphiles-Apache-2.0.txt`.
- `.config/nvim/`: based on the [LazyVim starter](https://github.com/LazyVim/starter), Apache 2.0
  (`.config/nvim/LICENSE`).
- `fish/functions/y.fish`: shell wrapper from the [Yazi docs](https://yazi-rs.github.io).

Own code that follows someone else's idea:

- `Ctrl-hjkl` across tmux panes and nvim windows (`tmux.conf`, `nvim/lua/config/tmux_navigate.lua`):
  the idea of [christoomey/vim-tmux-navigator](https://github.com/christoomey/vim-tmux-navigator) (MIT).
- `fish/functions/nvm.fish`: nvm through foreign-env, as [derekstavis/plugin-nvm](https://github.com/derekstavis/plugin-nvm)
  (MIT) did it; loaded on first use instead of at every start.
- The pixel-fade status bar (`tmux.conf`), the window keys through Ghostty (`Ctrl-Tab`,
  `⌘1`-`⌘9`), the fleet dropping the least recently active sessions and the centered window
  sizes (`hammerspoon/modules/windows/steps.lua`): ideas from
  [scorphus/scorphiles](https://github.com/scorphus/scorphiles) (Apache 2.0), written for this config.
- The `catppuccin-lean` fish prompt: the layout of [Powerlevel10k](https://github.com/romkatv/powerlevel10k)'s
  lean style (MIT), written in fish.
- Colors everywhere: the [Catppuccin](https://github.com/catppuccin/catppuccin) Mocha palette (MIT).

Downloaded by `setup.sh` at their pins, not included here: Oh My Fish, foreign-env, tpm,
catppuccin/tmux, the yazi flavor, the Homebrew packages, the nvim plugins.
