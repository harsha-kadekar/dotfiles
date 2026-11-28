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
| JetBrains Mono font | `brew --cask font-jetbrains-mono` | `fonts-jetbrains-mono` | `jetbrains-mono-fonts` | download from JetBrains to `~/.local/share/fonts` | `ttf-jetbrains-mono` |

Extras it offers everywhere: Oh My Zsh with zsh-autosuggestions and zsh-syntax-highlighting, zsh as the default shell, vim-plug, the zjstatus plugin, and the runtimes in `mise_config.toml`. On macOS the script also runs with the built-in bash 3.2. `DOTFILES_OS=macos|debian|fedora|rhel|arch` overrides detection, which is useful with `--dry-run` to preview another system. Without a terminal (piped/CI), every question is answered skip/no.

The system bars work on Linux and macOS. macOS has no per-core CPU counters without `sudo`, so there it shows total CPU, load and memory without the core bars.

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
| `zsh_sysbar.zsh` | `$HOME/.zsh_sysbar.zsh` |
| `zellij_config.kdl` | `$HOME/.config/zellij/config.kdl` |
| `zellij_layout_ai.kdl` | `$HOME/.config/zellij/layouts/AI.kdl` |
| `zellij_sysstat.sh` | `$HOME/.config/zellij/sysstat.sh` |
| (downloaded) zjstatus `v0.25.0` | `$HOME/.config/zellij/plugins/zjstatus.wasm` |
| `ghostty_config` | `$HOME/.config/ghostty/config` |
| `init.vim` | `$HOME/.config/nvim/init.vim` |
| `helix_config.toml` | `$HOME/.config/helix/config.toml` |
| `mise_config.toml` | `$HOME/.config/mise/config.toml` |

## Zellij

Zellij needs very little customising. The configuration is `zellij_config.kdl` in this repository. It starts from Zellij 0.46.1's default config (`zellij setup --dump-config`), so every option is listed with its documentation, but everything is commented out (= default) except the settings marked "Customised":
- `theme "catppuccin-mocha"`, one of Zellij's built-in themes.
- `default_layout "AI"`, the layout below.
- `serialization_interval 300`, which saves sessions for resurrection every 5 minutes instead of every minute.

Keybindings come from Zellij's built-in `default` preset. The config goes to `$HOME/.config/zellij/config.kdl`.

The **AI layout** (`zellij_layout_ai.kdl`) opens two tabs, `vanara` and `code`:
- **Top bar:** [zjstatus](https://github.com/dj95/zjstatus) shows the mode, the tabs, `CPU % + one bar per core │ LOAD 1/5/15 │ MEM %`, and the session name, all in Catppuccin Mocha colours. `zellij_sysstat.sh` provides the stats every 2 seconds, with the same yellow > 80% / red > 90% rule as the zsh bar.
- **Bottom bar:** Zellij's own status bar with key hints.

The first time zjstatus runs (and after every zjstatus update), click or focus the top bar and press `y` to grant its permissions.

## Ghostty

The configuration file of ghostty terminal is found in this repository as `ghostty_config`. It will go to `$HOME/.config/ghostty/config` location. 
I am currently using [Jetbrains Mono font](https://github.com/JetBrains/JetBrainsMono). The install script offers to install it.

## OhMyZsh

Zsh configuration is stored in `zshrc` file in this repository. It will go to `$HOME/.zshrc` location. To enhance some of the functionality, I use couple of plugins:
- To have the syntax highligted in the shell, I use [zsh-syntax-highlighting](https://github.com/zsh-users/zsh-syntax-highlighting)
- To have the auto completion or display commands based on previous executed ones, I use [zsh auto suggesions](https://github.com/zsh-users/zsh-autosuggestions)

A pinned system bar (`zsh_sysbar.zsh`) shows a grey row at the top of the terminal: `💻 │ CPU 27% █▁▁▆▁▁▁▁█▃▁▁ │ LOAD 0.30 0.48 0.58 │ MEM 17%`. That's total CPU, one bar per core (▁ idle to █ busy), the 1/5/15-minute load average and memory used. It refreshes every 2 seconds while the prompt is idle, and after every command. Each value turns yellow above 80% and red above 90%; load counts against the number of cores, so on 12 cores it's yellow above 9.6. The per-core bars are hidden when the window is too narrow for the whole row (66 columns on 12 cores). It is skipped inside zellij/tmux. It goes to `$HOME/.zsh_sysbar.zsh` and is sourced at the end of `~/.zshrc`.


## Helix

Helix configuration is stored in `helix_config.toml` in this repository. It will go to `$HOME/.config/helix/config.toml` location. It uses the built-in `kanagawa-dragon` theme (matching Ghostty's Kanagawa Dragon) and shows hidden files in the file picker.

## NeoVim

NeoVim configuration is stored in `init.vim`. It will go to location `$HOME/.config/nvim/init.vim`. I use couple of plugins as of now:
 - To have the directory tree for easy navigation within folder and match an IDE, I use [nerdtree](https://github.com/preservim/nerdtree) 
 - To have better status bar of the nvim, I use [vim-airline](https://github.com/vim-airline/vim-airline)
 - To have the git information like lines modified in the file, I use [vim-gitgutter](https://github.com/airblade/vim-gitgutter)
 - To have the common nvim properties set, I use [vim-sesnible](https://github.com/tpope/vim-sensible)

Most of the configuration is **inspired from others**. Though I do not have the exact links to their dotfiles, it has helped me a lot - thank you.
