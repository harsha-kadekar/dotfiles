# dotfiles

These are the dotfiles for my tools. I use following tools - 
- [Zellij](https://zellij.dev) - Its a terminal multiplexer with batteries. It allows to perform multiple activities in a single terminal.
- [Ghostty](https://ghostty.org) - Its a cross platform terminal emulator. This also comes with lots of feature as well as it is more visually pleasing.
- [NeoVim](https://neovim.io) - This will be my go to text editor. As of now, I am still learning nvim. 
- [Helix](https://helix-editor.com) - A modal text editor with batteries included.
- [mise](https://mise.jdx.dev) - Installs and manages command-line tools and language runtimes.
- [OhMyZsh](https://ohmyz.sh) - My default shell is zsh and ohmyzsh comes with lot of functions and added features which makes shell fun.


## Install

```sh
git clone git@github.com:harsha-kadekar/dotfiles.git ~/workspace/dotfiles
cd ~/workspace/dotfiles
./install.sh --dry-run   # preview, changes nothing
./install.sh
```

First it asks where your workspace folder (where project repositories are cloned) should be. The recommended choice is `~/workspace`, which is created if missing; you can also type a different path. The choice is saved as `WORKSPACE` in `~/.zshrc.local`, a machine-specific file that `zshrc` loads and that is not part of this repository. Put any other per-machine settings there too.

For each tool the script checks whether it is installed. If it is missing, it asks whether to **install** or **skip** it. A skipped tool's config is not linked. Configs are symlinked into place, so edits in the repo apply right away. Any existing file at a destination is moved to `~/.dotfiles_backup/<timestamp>/` first.

Supported systems: **macOS, Ubuntu/Debian, Fedora, RHEL/Rocky/AlmaLinux and Arch Linux**. The script detects the system first and uses its package manager. (Windows: use WSL2 with Ubuntu.)

| Tool | macOS | Ubuntu/Debian | Fedora | RHEL/Rocky/Alma | Arch |
|---|---|---|---|---|---|
| Package manager | Homebrew (installed if missing) | apt | dnf | dnf | pacman |
| git, curl, zsh | brew | apt | dnf | dnf | pacman |
| [mise](https://mise.jdx.dev) | official installer | official installer | official installer | official installer | official installer |
| Zellij, Neovim, Helix | mise | mise | mise | mise | mise |
| Ghostty | `brew --cask ghostty` | apt (Ubuntu 26.04+), else snap | COPR `scottames/ghostty` (community) | not packaged: [build from source](https://ghostty.org/docs/install/build) | pacman |
| kitty (0.44+) | `brew --cask kitty` | apt if it has 0.44+ (Ubuntu 26.04), else the official installer | dnf if 0.44+, else the official installer | [official installer](https://sw.kovidgoyal.net/kitty/binary/) to `~/.local/kitty.app` | pacman |
| JetBrains Mono font | `brew --cask font-jetbrains-mono` | `fonts-jetbrains-mono` | `jetbrains-mono-fonts` | download from JetBrains to `~/.local/share/fonts` | `ttf-jetbrains-mono` |
| Noto Sans Kannada UI font (kitty) | `brew --cask font-noto-sans-kannada-ui` | `fonts-noto-ui-core` | `google-noto-sans-kannada-ui-fonts` (else download) | download from Google's Noto repository to `~/.local/share/fonts` | `noto-fonts` |

Extras it offers everywhere: Oh My Zsh with zsh-autosuggestions and zsh-syntax-highlighting, zsh as the default shell, vim-plug, and the runtimes in `mise_config.toml`. On macOS the script also runs with the built-in bash 3.2. `DOTFILES_OS=macos|debian|fedora|rhel|arch` overrides detection, which is useful with `--dry-run` to preview another system. Without a terminal (piped/CI), every question is answered skip/no.

kitty's tab bar (CPU, per-core bars, load, memory) works the same on Linux and macOS. On macOS it reads the per-core counters with `host_processor_info()`, the call htop uses, which needs no `sudo`.

Command-line tools and language toolchains are installed with mise wherever possible. Rust is handled by mise through rustup (toolchains in `~/.rustup`, cargo in `~/.cargo`), and flutter is downloaded from Google's release archive.

Update rules in `mise_config.toml`:
- **mise itself** updates automatically (`self_update.auto`, checked weekly).
- **Tools** (zellij, helix, neovim, gh, rust, uv, ruff, language servers) have `auto_update = true`. mise checks at most once a day and updates a tool just before it runs.
- **Language runtimes** (node, npm, pnpm, java, python, ruby, go, flutter) are pinned to a version line and never update on their own. `mise up` moves each one to the newest release within its pin. `mise up --bump <tool>` jumps to a new major version and updates the pin. `mise outdated` shows what's available. Their versions live in `mise_config.toml`. If a tool already exists outside mise (snap, cargo, ...), the script asks whether to add a mise copy; the mise copy takes priority on PATH.

## File mapping

Each file in this repository and where it goes on the machine. `install.sh` symlinks each file to this location.

| Repository file | Location on machine |
|---|---|
| `zshrc` | `$HOME/.zshrc` |
| `zellij_config.kdl` | `$HOME/.config/zellij/config.kdl` |
| `zellij_layout_ai.kdl` | `$HOME/.config/zellij/layouts/AI.kdl` |
| `ghostty_config` | `$HOME/.config/ghostty/config` |
| `kitty.conf` | `$HOME/.config/kitty/kitty.conf` |
| `kitty_tab_bar.py` | `$HOME/.config/kitty/tab_bar.py` |
| `kn-cat` | `$HOME/.local/bin/kn-cat` |
| `init.vim` | `$HOME/.config/nvim/init.vim` |
| `helix_config.toml` | `$HOME/.config/helix/config.toml` |
| `mise_config.toml` | `$HOME/.config/mise/config.toml` |

## Zellij

Zellij needs very little customising. The configuration is `zellij_config.kdl` in this repository. It starts from Zellij 0.46.1's default config (`zellij setup --dump-config`), so every option is listed with its documentation, but everything is commented out (= default) except the settings marked "Customised":
- `theme "catppuccin-mocha"`, one of Zellij's built-in themes.
- `default_layout "AI"`, the layout below.
- `serialization_interval 300`, which saves sessions for resurrection every 5 minutes instead of every minute.

Keybindings come from Zellij's built-in `default` preset. The config goes to `$HOME/.config/zellij/config.kdl`.

The **AI layout** (`zellij_layout_ai.kdl`) opens two tabs, `vanara` and `code`, with Zellij's own bars:
- **Top:** Zellij's tab bar. It shows Zellij 0.46's attention status, e.g. a tab whose pane needs you. Claude Code rings the terminal bell when it needs you if `~/.claude/settings.json` has `"preferredNotifChannel": "terminal_bell"`.
- **Bottom:** Zellij's status bar with key hints.

**Claude Code in Zellij:** a Claude conversation started in a Zellij pane is named after the Zellij session. A `claude` shell function in `zshrc` adds `--name "$ZELLIJ_SESSION_NAME"`, so the name shows in Claude's prompt box and its `/resume` picker. Resuming or continuing a conversation (`claude -r`, `claude -c`) renames it after the Zellij session you're in now. It doesn't add a name when you pass your own `--name`, use `-p`, or run a subcommand such as `claude mcp`. The kitty tab shows the same Zellij session name.

CPU, load, memory and where you are (`💻` / `☁️ <host>`) are shown in kitty's tab bar, above Zellij (see [kitty](#kitty)).

## Ghostty

The configuration file of ghostty terminal is found in this repository as `ghostty_config`. It will go to `$HOME/.config/ghostty/config` location. 
I am currently using [Jetbrains Mono font](https://github.com/JetBrains/JetBrainsMono). The install script offers to install it.

## kitty

[kitty](https://sw.kovidgoyal.net/kitty/) is set up as an alternative to Ghostty, with the same look: `kitty.conf` uses the same Kanagawa Dragon colours (copied from Ghostty's theme), JetBrains Mono 16 and Ghostty's 2-point padding. Kannada letters (which JetBrains Mono lacks) are drawn with Noto Sans Kannada UI (`symbol_map U+0C80-U+0CFF`); the install script offers to install that font. A terminal still gives each Kannada syllable one narrow cell, so the letters come out squeezed. `kn-cat FILE` (linked to `~/.local/bin`) prints a file with each word sized to its real width (kitty's text-sizing escape). Use it in kitty itself, not in Zellij, which drops the escape. `kn-cat --calibrate FILE` shows other widths to compare. It goes to `$HOME/.config/kitty/kitty.conf`. Reload it with Ctrl+Shift+F5 (Linux) or Ctrl+Cmd+, (macOS).

Its tab bar, at the top, doubles as a status bar. `kitty_tab_bar.py` (linked as `$HOME/.config/kitty/tab_bar.py`) draws it:

```
 💻 1:zsh   ☁️ 2:build-box ●   💻 3:DotFileUpdates  💻  CPU   4% ▁▁▁▁▁▁▁▁▁▁▁▁ │ LOAD 1.27 1.01 1.23 │ MEM  25%
```

- **Look:** each tab is a pill, rounded on both ends, and so is the `💻`/`☁️` marker. `POWERLINE` at the top of `kitty_tab_bar.py` picks `round` (pills), or `angled`/`slanted`, where tabs are joined with arrow-shaped or slanted ends. Kitty draws these glyphs itself, so they need no special font.
- **Tabs:** each tab starts with `💻` or `☁️`, for where its window runs. A tab running Zellij is named after the Zellij session, and the name follows when you switch sessions. Zellij doesn't update the window title when you pick a session in its session card (Ctrl+o i), so the tab bar also asks Zellij every few seconds which sessions have clients, and follows a window that moved. This works for Zellij on this computer (`💻`, or `☁️` while the pane you're looking at is SSH'd into a host) and for Zellij opened on a remote host over `ssh` (`☁️`). The active tab is blue, and `●` follows a tab whose window rang the bell, e.g. Claude Code waiting for you. The bell makes no sound.
- **💻 / ☁️ host:** `💻` when the focused window is on this computer, and a peach `☁️ <host>` when it runs `ssh <host>`. On a remote host, the CPU, cores, load and memory are the remote host's. Inside Zellij it reads the focused pane's title, which Zellij passes on as kitty's window title: Oh My Zsh sets it to the running command (`ssh build-box`) or, at a prompt, to `user@host:dir`, which names the remote host after you log in. A remote program that sets its own title (e.g. Helix over SSH) shows as `💻` until you're back at a prompt.
- **Remote stats:** while you look at a remote host, the tab bar keeps one extra `ssh` connection to it, which runs a small `sh` loop printing the counters every 2 seconds. It closes 20 seconds after you look away. It reuses your `-p`, `-l`, `-i`, `-J`, `-F` and `-o` options, not forwards like `-L`. It never asks for a password, so it needs key or ssh-agent login, or `ControlMaster` in `~/.ssh/config` so it can reuse your open connection. Otherwise the bar shows `no stats`. It works with Linux and macOS hosts; a remote Mac shows no core bars.
- **CPU, load, memory:** every 2 seconds, yellow above 80% and red above 90%, as in the Zellij bar. The status always stays: with many tabs or a narrow window, the tabs shrink to make room (names are cut, then dropped to `💻 3`, then to just `3` on every tab), and the status drops the 5/15-minute load, then the whole load. It keeps the per-core bars until even bare tab numbers don't fit; only then do the bars go, and then its labels. Only a window too narrow for even the tab numbers loses the status.

**Session save and restore:** kitty reopens where you left off. Every 30 seconds `kitty_tab_bar.py` saves the OS windows, tabs, splits and working directories to `~/.config/kitty/last-session.kitty-session`, and `kitty.conf` loads it at start-up (`startup_session`). Each window also restarts what was running in it, if that's safe to start again:
- **Zellij:** reattaches to the session it was showing (`zellij attach --create <session>`), which resurrects it after a reboot.
- **Claude Code:** `claude --continue`.
- **Editors, pagers, `ssh`:** start again (`hx`, `nvim`, `vim`, `less`, `man`, `htop`, `btop`, `ssh`, `kitten ssh`).
- **Anything else:** just the shell, so a command like `rm` is never re-run.

Only the first kitty process saves. Changes made in the last 30 seconds before quitting may not be saved. To start a kitty without the saved session, run `kitty --session=none`. `install.sh` creates the first file, because kitty shows an error if `startup_session` points to a missing file.

**Editor:** kitty opens Helix (`hx`), not vim, when it edits a file itself, e.g. `kitty.conf` with Ctrl+Shift+F2. It also looks in mise's shims for programs, so it finds `hx` even when started from the desktop or Dock.

On macOS, the left Option key acts as Alt (for Zellij's and Helix's Alt shortcuts), and the right one still types special characters. In kitty, `ssh` runs `kitten ssh` (set in `zshrc`), which copies kitty's terminfo to the remote host, as Ghostty does.

kitty isn't in mise's registry, and it's a GUI app, so `install.sh` installs it with the system package manager. The session save and restore needs kitty 0.44 or newer. Where the package is older (e.g. Ubuntu 24.04 ships an older kitty), it uses kitty's official installer instead, into `~/.local/kitty.app` with a menu entry, and it offers that update when an older kitty is already installed.

## OhMyZsh

Zsh configuration is stored in `zshrc` file in this repository. It will go to `$HOME/.zshrc` location. To enhance some of the functionality, I use couple of plugins:
- To have the syntax highligted in the shell, I use [zsh-syntax-highlighting](https://github.com/zsh-users/zsh-syntax-highlighting)
- To have the auto completion or display commands based on previous executed ones, I use [zsh auto suggesions](https://github.com/zsh-users/zsh-autosuggestions)

CPU, load and memory are shown in kitty's tab bar (see [kitty](#kitty)), not in the shell.


## Helix

Helix configuration is stored in `helix_config.toml` in this repository. It will go to `$HOME/.config/helix/config.toml` location. It uses the built-in `kanagawa-dragon` theme (matching Ghostty's Kanagawa Dragon) and shows hidden files in the file picker.

## NeoVim

NeoVim configuration is stored in `init.vim`. It will go to location `$HOME/.config/nvim/init.vim`. I use couple of plugins as of now:
 - To have the directory tree for easy navigation within folder and match an IDE, I use [nerdtree](https://github.com/preservim/nerdtree) 
 - To have better status bar of the nvim, I use [vim-airline](https://github.com/vim-airline/vim-airline)
 - To have the git information like lines modified in the file, I use [vim-gitgutter](https://github.com/airblade/vim-gitgutter)
 - To have the common nvim properties set, I use [vim-sesnible](https://github.com/tpope/vim-sensible)

Most of the configuration is **inspired from others**. Though I do not have the exact links to their dotfiles, it has helped me a lot - thank you.
