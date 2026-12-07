#!/usr/bin/env bash
# Set up this machine from the dotfiles repository.
# Supported: macOS, Ubuntu/Debian, Fedora, RHEL/Rocky/AlmaLinux, Arch Linux.
#
# It first detects the operating system and picks the matching package manager
# (brew, apt, dnf, pacman), package names and install methods. Then, for every
# tool, it checks whether the software is installed; if it is missing you are
# asked to install it or skip it. Configs are only symlinked for tools that are
# installed. Existing files are moved to a backup folder first.
#
# Usage: ./install.sh [--dry-run]
#   --dry-run   show what would happen without changing anything
# Testing: DOTFILES_OS=macos|debian|fedora|rhel|arch overrides OS detection.
#
# Written for bash 3.2 too (macOS's /bin/bash): no ${var,,}, associative
# arrays or GNU-only sed flags.

set -euo pipefail

DOTFILES="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BACKUP_DIR="$HOME/.dotfiles_backup/$(date +%Y%m%d-%H%M%S)"
DRY_RUN=0
JBMONO_VERSION="2.304"         # https://github.com/JetBrains/JetBrainsMono/releases (direct download)
LOCAL_ZSHRC="$HOME/.zshrc.local"   # machine-specific settings, not in the repo
[[ "${1:-}" == "--dry-run" || "${1:-}" == "-n" ]] && DRY_RUN=1

bold=$'\e[1m'; green=$'\e[32m'; yellow=$'\e[33m'; red=$'\e[31m'; blue=$'\e[34m'; rst=$'\e[0m'
info()    { printf '%s==>%s %s\n' "$blue" "$rst" "$*"; }
ok()      { printf '  %s✔%s %s\n' "$green" "$rst" "$*"; }
warn()    { printf '  %s!%s %s\n' "$yellow" "$rst" "$*"; }
fail()    { printf '  %s✘%s %s\n' "$red" "$rst" "$*"; }
run()     { if (( DRY_RUN )); then printf '  [dry-run] %s\n' "$*"; else "$@"; fi; }
have()    { command -v "$1" >/dev/null 2>&1; }
lower()   { printf '%s' "$1" | tr '[:upper:]' '[:lower:]'; }
# Can we ask questions? (no terminal, e.g. piped or in CI: every question = skip/no)
HAVE_TTY=0; if { : </dev/tty; } 2>/dev/null; then HAVE_TTY=1; fi
# sudo only when not already root (containers and minimal installs have no sudo)
SUDO=""; if [[ "$(id -u)" -ne 0 ]]; then SUDO="sudo"; fi

# ---- operating system -------------------------------------------------------
# OS  = macos | debian (Ubuntu, Debian, ...) | fedora | rhel (RHEL, Rocky, Alma, CentOS) | arch
# PKG = brew | apt | dnf | pacman
OS=""; PKG=""; OS_NAME=""
detect_os() {
  OS="${DOTFILES_OS:-}"
  if [[ -z "$OS" ]]; then
    case "$(uname -s)" in
      Darwin) OS=macos; OS_NAME="macOS $(sw_vers -productVersion 2>/dev/null || true)" ;;
      Linux)
        local id="" like=""
        if [[ -r /etc/os-release ]]; then
          id="$(. /etc/os-release; echo "${ID:-}")"
          like="$(. /etc/os-release; echo "${ID_LIKE:-}")"
          OS_NAME="$(. /etc/os-release; echo "${PRETTY_NAME:-Linux}")"
        fi
        case " $id $like " in
          *" arch "*)                       OS=arch ;;
          *" fedora "*|*" rhel "*|*" centos "*)
            if [[ "$id" == fedora ]]; then OS=fedora; else OS=rhel; fi ;;
          *" debian "*|*" ubuntu "*)        OS=debian ;;
        esac ;;
    esac
  fi
  case "$OS" in
    macos)  PKG=brew ;;
    debian) PKG=apt ;;
    fedora|rhel) PKG=dnf ;;
    arch)   PKG=pacman ;;
    *) fail "unsupported system: $(uname -s) ${OS_NAME:-}. Supported: macOS, Ubuntu/Debian, Fedora, RHEL/Rocky/Alma, Arch."
       exit 1 ;;
  esac
  [[ -n "$OS_NAME" ]] || OS_NAME="$OS (DOTFILES_OS override)"
}

# pkg_install <package>...  : install with the system package manager
APT_UPDATED=0; PACMAN_SYNCED=0
pkg_install() {
  case "$PKG" in
    brew)   run brew install "$@" ;;
    apt)    if (( ! APT_UPDATED )); then run $SUDO apt-get update -qq; APT_UPDATED=1; fi
            run $SUDO apt-get install -y "$@" ;;
    dnf)    run $SUDO dnf install -y "$@" ;;
    pacman) # first call: sync + full upgrade (Arch doesn't support partial upgrades)
            if (( ! PACMAN_SYNCED )); then run $SUDO pacman -Syu --needed --noconfirm "$@"; PACMAN_SYNCED=1
            else run $SUDO pacman -S --needed --noconfirm "$@"; fi ;;
  esac
}

# ask_install <name>  -> returns 0 if the user wants to install, 1 to skip
ask_install() {
  local answer
  (( HAVE_TTY )) || { warn "no terminal to ask: skipping $1"; return 1; }
  while true; do
    read -r -p "  ${bold}$1${rst} is not installed. [i]nstall or [s]kip? " answer </dev/tty 2>/dev/tty \
      || { echo; return 1; }   # no terminal to ask: skip
    case "$(lower "$answer")" in
      i|install) return 0 ;;
      s|skip)    return 1 ;;
    esac
  done
}

# ask_yes_no <question> -> 0 for yes
ask_yes_no() {
  local answer=""
  (( HAVE_TTY )) || return 1
  read -r -p "  $1 [y/N] " answer </dev/tty 2>/dev/tty || { echo; return 1; }
  answer="$(lower "$answer")"
  [[ "$answer" == y || "$answer" == yes ]]
}

# link <file in repo> <destination>
link() {
  local src="$DOTFILES/$1" dest="$2"
  if [[ -L "$dest" && "$(readlink "$dest")" == "$src" ]]; then
    ok "$dest already linked"
    return
  fi
  if [[ -e "$dest" || -L "$dest" ]]; then
    run mkdir -p "$BACKUP_DIR"
    run mv "$dest" "$BACKUP_DIR/"
    warn "backed up existing $dest to $BACKUP_DIR/"
  fi
  run mkdir -p "$(dirname "$dest")"
  run ln -s "$src" "$dest"
  ok "linked $dest -> $1"
}

# ensure <display name> <command to check> <install function>
# returns 0 when the tool is (now) installed
ensure() {
  local name="$1" cmd="$2" installer="$3"
  if have "$cmd"; then
    ok "$name is installed ($(command -v "$cmd"))"
    return 0
  fi
  if ask_install "$name"; then
    if "$installer"; then
      ok "$name installed"
      return 0
    fi
    fail "$name installation failed"
    return 1
  fi
  warn "skipped $name"
  return 1
}

# ---- installers -------------------------------------------------------------
install_git()  { pkg_install git; }
install_curl() { pkg_install curl; }
install_zsh()  { pkg_install zsh; }

install_brew() {
  # official installer: https://brew.sh (asks for your password, installs the Xcode tools)
  run /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
  load_brew
}
# put brew on PATH for this script (/opt/homebrew on Apple Silicon, /usr/local on Intel)
load_brew() {
  local b
  for b in /opt/homebrew/bin/brew /usr/local/bin/brew /home/linuxbrew/.linuxbrew/bin/brew "$HOME/.linuxbrew/bin/brew"; do
    if [[ -x "$b" ]]; then eval "$("$b" shellenv)"; return 0; fi
  done
  return 0
}

# Ghostty is a GUI app, so it comes from the system, not mise.
# https://ghostty.org/docs/install/binary
have_ghostty() {
  have ghostty || [[ -d /Applications/Ghostty.app || -d "$HOME/Applications/Ghostty.app" ]]
}
install_ghostty() {
  case "$OS" in
    macos)  run brew install --cask ghostty ;;
    arch)   pkg_install ghostty ;;                       # Arch [extra] repo
    fedora) # community COPR repository (listed in Ghostty's docs)
            run $SUDO dnf copr enable -y scottames/ghostty && pkg_install ghostty ;;
    debian) # official package from Ubuntu 26.04; otherwise the snap
            if apt-cache policy ghostty 2>/dev/null | grep -q 'Candidate: [0-9]'; then
              pkg_install ghostty
            elif have snap; then
              run $SUDO snap install ghostty --classic
            else
              fail "no Ghostty package here; see https://ghostty.org/docs/install/binary (community .deb)"
              return 1
            fi ;;
    rhel)   fail "Ghostty has no package for RHEL/Rocky/Alma; build it from source: https://ghostty.org/docs/install/build"
            return 1 ;;
  esac
}

# kitty is a GUI app too, so it comes from the system, not mise.
# https://sw.kovidgoyal.net/kitty/binary/
# kitty_tab_bar.py's session save/restore needs kitty >= KITTY_MIN (sessions came
# in 0.43, the session file's focus_tab in 0.44). Where the distribution's
# package is older (e.g. Ubuntu before 26.04), use kitty's official installer.
KITTY_MIN="0.44"
version_ge() {  # version_ge 0.45.0 0.44 -> true (bash 3.2 / BSD friendly)
  awk -v a="$1" -v b="$2" 'BEGIN { na = split(a, x, "."); nb = split(b, y, ".")
    for (i = 1; i <= (na > nb ? na : nb); i++) { if (x[i] + 0 > y[i] + 0) exit 0; if (x[i] + 0 < y[i] + 0) exit 1 }
    exit 0 }'
}
kitty_version() {  # installed kitty's version, e.g. 0.45.0
  local k
  k=$(command -v kitty 2>/dev/null || true)
  [[ -z "$k" && -x /Applications/kitty.app/Contents/MacOS/kitty ]] && k=/Applications/kitty.app/Contents/MacOS/kitty
  [[ -n "$k" ]] && "$k" --version 2>/dev/null | awk '{print $2}'
}
repo_kitty_version() {  # version the package manager would install ('' if unknown)
  case "$OS" in
    debian) apt-cache policy kitty 2>/dev/null | awk '/Candidate:/ {print $2}' | sed 's/^[0-9]*://; s/[-+~].*//' ;;
    fedora) dnf info -q kitty 2>/dev/null | awk '$1 == "Version" {print $3; exit}' ;;
    arch)   pacman -Si kitty 2>/dev/null | awk '$1 == "Version" {print $3; exit}' | sed 's/-.*//' ;;
  esac
}
have_kitty() {
  have kitty || [[ -d /Applications/kitty.app || -d "$HOME/Applications/kitty.app" ]]
}
install_kitty_official() {  # into ~/.local/kitty.app, with links in ~/.local/bin and the app menu
  run sh -c 'curl -fsSL https://sw.kovidgoyal.net/kitty/installer.sh | sh /dev/stdin launch=n' || return 1
  run mkdir -p "$HOME/.local/bin" "$HOME/.local/share/applications"
  run ln -sf "$HOME/.local/kitty.app/bin/kitty" "$HOME/.local/kitty.app/bin/kitten" "$HOME/.local/bin/"
  if (( DRY_RUN )); then
    printf '  [dry-run] add kitty to the app menu (~/.local/share/applications)\n'
  else
    local f
    for f in kitty.desktop kitty-open.desktop; do
      [[ -f "$HOME/.local/kitty.app/share/applications/$f" ]] || continue
      sed -e "s|Icon=kitty|Icon=$HOME/.local/kitty.app/share/icons/hicolor/256x256/apps/kitty.png|" \
          -e "s|Exec=kitty|Exec=$HOME/.local/kitty.app/bin/kitty|" \
          "$HOME/.local/kitty.app/share/applications/$f" > "$HOME/.local/share/applications/$f"
    done
  fi
}
install_kitty() {
  local v
  case "$OS" in
    macos) run brew install --cask kitty ;;   # Homebrew has the latest release
    rhel)  install_kitty_official ;;          # not in the RHEL repositories
    arch|debian|fedora)
      v=$(repo_kitty_version)
      if [[ -n "$v" ]] && version_ge "$v" "$KITTY_MIN"; then
        pkg_install kitty
      else
        warn "the ${OS} package of kitty is ${v:-unknown}, older than $KITTY_MIN: using kitty's official installer"
        install_kitty_official
      fi ;;
  esac
}

# JetBrains Mono font (used by ghostty_config and kitty.conf)
have_font() {
  if [[ "$OS" == macos ]]; then
    ls "$HOME/Library/Fonts"/JetBrainsMono* /Library/Fonts/JetBrainsMono* >/dev/null 2>&1
  else
    [[ "$(fc-list : family 2>/dev/null)" == *"JetBrains Mono"* ]] \
      || [[ -n "$(find /usr/share/fonts "$HOME/.local/share/fonts" -iname 'JetBrainsMono*' -print 2>/dev/null | head -1)" ]]
  fi
}
install_font() {
  case "$OS" in
    macos)  run brew install --cask font-jetbrains-mono ;;
    debian) pkg_install fonts-jetbrains-mono ;;
    fedora) pkg_install jetbrains-mono-fonts ;;
    arch)   pkg_install ttf-jetbrains-mono ;;
    rhel)   install_font_download ;;   # not packaged for RHEL 9 (EPEL 10 only)
  esac
}
# Direct download from JetBrains' GitHub release into ~/.local/share/fonts
install_font_download() {
  local url="https://github.com/JetBrains/JetBrainsMono/releases/download/v$JBMONO_VERSION/JetBrainsMono-$JBMONO_VERSION.zip"
  local dest="$HOME/.local/share/fonts/JetBrainsMono" tmp
  have unzip || pkg_install unzip
  tmp="$(mktemp -d)"
  run curl -fsSLo "$tmp/font.zip" "$url" || { fail "font download failed ($url)"; rm -rf "$tmp"; return 1; }
  run mkdir -p "$dest"
  run unzip -qo -j "$tmp/font.zip" 'fonts/ttf/*.ttf' -d "$dest"
  rm -rf "$tmp"
  if have fc-cache; then run fc-cache -f "$dest"; fi
}

# Noto Sans Kannada UI (kitty.conf's symbol_map for the Kannada block)
have_kannada_font() {
  if [[ "$OS" == macos ]]; then
    ls "$HOME/Library/Fonts"/NotoSansKannadaUI* /Library/Fonts/NotoSansKannadaUI* >/dev/null 2>&1
  else
    [[ "$(fc-list : family 2>/dev/null)" == *"Noto Sans Kannada UI"* ]] \
      || [[ -n "$(find /usr/share/fonts "$HOME/.local/share/fonts" -iname 'NotoSansKannadaUI*' -print 2>/dev/null | head -1)" ]]
  fi
}
install_kannada_font() {
  case "$OS" in
    macos)  run brew install --cask font-noto-sans-kannada-ui ;;
    debian) pkg_install fonts-noto-ui-core ;;
    arch)   pkg_install noto-fonts ;;
    fedora) pkg_install google-noto-sans-kannada-ui-fonts || install_kannada_font_download ;;
    rhel)   install_kannada_font_download ;;
  esac
}
# Direct download of Regular and Bold from Google's Noto repository
install_kannada_font_download() {
  local base="https://github.com/notofonts/notofonts.github.io/raw/main/fonts/NotoSansKannada/hinted/ttf"
  local dest="$HOME/.local/share/fonts/NotoSansKannadaUI" f
  run mkdir -p "$dest"
  for f in NotoSansKannadaUI-Regular.ttf NotoSansKannadaUI-Bold.ttf; do
    run curl -fsSLo "$dest/$f" "$base/$f" || { fail "font download failed ($base/$f)"; return 1; }
  done
  if have fc-cache; then run fc-cache -f "$dest"; fi
}

# Default shell: chsh where available (Fedora minimal installs lack it)
set_default_shell() {
  local zsh_path; zsh_path="$(command -v zsh)"
  if have chsh; then run chsh -s "$zsh_path"
  else run $SUDO usermod -s "$zsh_path" "${USER:-$(id -un)}"
  fi
}

install_mise() {
  # official installer, puts the binary in ~/.local/bin/mise
  run sh -c "curl -fsSL https://mise.run | sh"
  export PATH="$HOME/.local/bin:$PATH"
}

MISE_SHIMS="${MISE_DATA_DIR:-$HOME/.local/share/mise}/shims"
mise_has() { have mise && [[ -n "$(mise ls --installed --quiet "$1" 2>/dev/null)" ]]; }

# ensure_mise_tool <display name> <mise tool name> <command>
# Installs a CLI tool through mise (version comes from mise_config.toml).
# Returns 0 when the command is available afterwards.
ensure_mise_tool() {
  local name="$1" tool="$2" cmd="$3" where
  if ! have mise; then
    fail "$name is installed through mise, which was skipped"
    return 1
  fi
  if mise_has "$tool"; then
    ok "$name is installed with mise"
    return 0
  fi
  if have "$cmd"; then
    where="$(command -v "$cmd")"
    if ask_yes_no "$name is installed at $where but not with mise. Install it with mise as well (mise's copy takes priority)?"; then
      run mise install "$tool" && ok "$name installed with mise"
    else
      ok "keeping $name at $where"
    fi
    return 0
  fi
  if ask_install "$name"; then
    run mise install "$tool" && { ok "$name installed with mise"; return 0; }
    fail "$name installation failed"
    return 1
  fi
  warn "skipped $name"
  return 1
}
install_ohmyzsh() {
  # KEEP_ZSHRC/RUNZSH: don't overwrite ~/.zshrc and don't start a new shell
  run env RUNZSH=no CHSH=no KEEP_ZSHRC=yes sh -c \
    "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)"
}

# ---- sections ---------------------------------------------------------------
setup_prereqs() {
  info "System: $OS_NAME (packages: $PKG)"
  if [[ "$OS" == macos ]]; then
    load_brew
    ensure "Homebrew" brew install_brew || { fail "Homebrew is required on macOS"; exit 1; }
  fi
  ensure "git"  git  install_git  || { fail "git is required"; exit 1; }
  ensure "curl" curl install_curl || { fail "curl is required"; exit 1; }
}

setup_workspace() {
  info "Workspace folder (where project repositories are cloned)"
  local default="$HOME/workspace" choice path="" current=""
  [[ -f "$LOCAL_ZSHRC" ]] && current="$(sed -n 's/^export WORKSPACE="\(.*\)"$/\1/p' "$LOCAL_ZSHRC")"
  [[ -n "$current" ]] && ok "currently set to $current"
  echo "    1) $default (recommended, created if missing)"
  echo "    2) enter a different path"
  [[ -n "$current" ]] && echo "    3) keep $current"
  while [[ -z "$path" ]]; do
    choice=1
    if (( HAVE_TTY )); then read -r -p "  Choose [1]: " choice </dev/tty 2>/dev/tty || choice=1; fi
    case "${choice:-1}" in
      1) path="$default" ;;
      2) read -r -p "  Workspace path: " path </dev/tty 2>/dev/tty || path=""
         path="${path/#\~/$HOME}"            # expand a leading ~
         [[ -n "$path" && "$path" != /* ]] && path="$PWD/$path" ;;
      3) [[ -n "$current" ]] && path="$current" ;;
    esac
  done
  if [[ -d "$path" ]]; then
    ok "$path exists"
  elif [[ "$path" == "$default" ]] || ask_yes_no "$path does not exist. Create it?"; then
    run mkdir -p "$path" && ok "created $path"
  else
    warn "not creating $path; it is still saved as WORKSPACE"
  fi
  # write/replace the WORKSPACE line in ~/.zshrc.local
  if (( DRY_RUN )); then
    printf '  [dry-run] set WORKSPACE="%s" in %s\n' "$path" "$LOCAL_ZSHRC"
  else
    touch "$LOCAL_ZSHRC"
    # drop the old WORKSPACE line (grep + mv instead of sed -i, which differs on macOS)
    grep -v '^export WORKSPACE=' "$LOCAL_ZSHRC" > "$LOCAL_ZSHRC.tmp" || true
    printf 'export WORKSPACE="%s"\n' "$path" >> "$LOCAL_ZSHRC.tmp"
    mv "$LOCAL_ZSHRC.tmp" "$LOCAL_ZSHRC"
  fi
  ok "WORKSPACE=$path (saved in $LOCAL_ZSHRC)"
}

setup_mise() {
  info "mise (installs the CLI tools below)"
  if ! ensure "mise" mise install_mise; then
    warn "without mise, Zellij, Neovim and Helix cannot be installed"
    return 0
  fi
  # A snap/apt/brew mise updates on that package manager's schedule; prefer the official one.
  if [[ "$(command -v mise)" != "$HOME/.local/bin/mise" ]]; then
    if ask_yes_no "mise is at $(command -v mise). Install the official build in ~/.local/bin (used first on PATH)?"; then
      install_mise
      warn "you can now remove the old mise (e.g. 'sudo snap remove mise' or 'brew uninstall mise')"
    fi
  fi
  link mise_config.toml "$HOME/.config/mise/config.toml"
  export PATH="$MISE_SHIMS:$PATH"   # make mise-installed tools visible to this script
  if ask_yes_no "Install the other tools in mise_config.toml now (rust, node, python, java, ruby, go, flutter, uv, ...)?"; then
    run mise install
  else
    warn "skipped; run 'mise install' later to install them"
  fi
}

setup_zsh() {
  info "Zsh + Oh My Zsh"
  ensure "zsh" zsh install_zsh || return 0

  if [[ -d "$HOME/.oh-my-zsh" ]]; then
    ok "Oh My Zsh is installed"
  elif ask_install "Oh My Zsh"; then
    install_ohmyzsh
  else
    warn "skipped Oh My Zsh (zshrc needs it, not linking zsh config)"
    return 0
  fi

  local custom="${ZSH_CUSTOM:-$HOME/.oh-my-zsh/custom}/plugins" name url
  for name in zsh-autosuggestions zsh-syntax-highlighting; do
    url="https://github.com/zsh-users/$name"
    if [[ -d "$custom/$name" ]]; then ok "plugin $name is installed"
    elif ask_install "Oh My Zsh plugin $name"; then run git clone --depth 1 "$url" "$custom/$name"
    else warn "skipped plugin $name"
    fi
  done

  link zshrc "$HOME/.zshrc"

  if [[ "$(basename "${SHELL:-}")" != zsh ]] && ask_yes_no "Make zsh your default shell?"; then
    set_default_shell
  fi
}

setup_ghostty() {
  info "Ghostty + JetBrains Mono font"
  # The font is useful in any terminal, so it is offered even without Ghostty.
  if have_font; then
    ok "JetBrains Mono font is installed"
  elif ask_install "JetBrains Mono font"; then
    install_font || warn "font not installed (terminals will fall back to their default font)"
  else
    warn "skipped JetBrains Mono font"
  fi
  if have_ghostty; then
    ok "Ghostty is installed"
  elif ask_install "Ghostty"; then
    install_ghostty || { warn "Ghostty not installed; not linking its config"; return 0; }
  else
    warn "skipped Ghostty"; return 0
  fi
  link ghostty_config "$HOME/.config/ghostty/config"
}

setup_kitty() {
  info "kitty"
  if have_kitty; then
    local v; v=$(kitty_version)
    if [[ -n "$v" ]] && ! version_ge "$v" "$KITTY_MIN"; then
      warn "kitty $v is older than $KITTY_MIN: session save/restore won't work"
      if ask_install "kitty (latest, official installer in ~/.local/kitty.app)"; then
        install_kitty_official || warn "kitty update failed"
      fi
    else
      ok "kitty ${v:-} is installed"
    fi
  elif ask_install "kitty"; then
    install_kitty || { warn "kitty not installed; not linking its config"; return 0; }
  else
    warn "skipped kitty"; return 0
  fi
  # kitty.conf maps Kannada letters to Noto Sans Kannada UI.
  if have_kannada_font; then
    ok "Noto Sans Kannada UI font is installed"
  elif ask_install "Noto Sans Kannada UI font (Kannada text in kitty)"; then
    install_kannada_font || warn "Kannada font not installed (kitty falls back to any font that has Kannada)"
  else
    warn "skipped Noto Sans Kannada UI font"
  fi
  link kitty.conf       "$HOME/.config/kitty/kitty.conf"
  link kitty_tab_bar.py "$HOME/.config/kitty/tab_bar.py"
  # cat for Kannada text, sized to fit kitty's cells (see kn-cat)
  link kn-cat           "$HOME/.local/bin/kn-cat"
  # kitty.conf restores this session at start-up and tab_bar.py keeps it saved;
  # kitty shows an error if the file is missing, so start with one plain window.
  local session="$HOME/.config/kitty/last-session.kitty-session"
  if [[ ! -e "$session" ]]; then
    if (( DRY_RUN )); then
      printf '  [dry-run] create %s\n' "$session"
    else
      printf '# kitty session, saved automatically by tab_bar.py\nlaunch\n' > "$session"
      ok "created $session"
    fi
  fi
}

setup_zellij() {
  info "Zellij"
  ensure_mise_tool "Zellij" zellij zellij || return 0
  link zellij_config.kdl     "$HOME/.config/zellij/config.kdl"
  link zellij_layout_ai.kdl  "$HOME/.config/zellij/layouts/AI.kdl"
}

setup_nvim() {
  info "Neovim"
  ensure_mise_tool "Neovim" aqua:neovim/neovim nvim || return 0
  local plug="${XDG_DATA_HOME:-$HOME/.local/share}/nvim/site/autoload/plug.vim"
  if [[ -f "$plug" ]]; then
    ok "vim-plug is installed"
  elif ask_install "vim-plug (Neovim plugin manager)"; then
    run curl -fsSLo "$plug" --create-dirs https://raw.githubusercontent.com/junegunn/vim-plug/master/plug.vim
  else
    warn "skipped vim-plug (plugins in init.vim won't load)"
  fi
  link init.vim "$HOME/.config/nvim/init.vim"
  if [[ -f "$plug" ]]; then ok "run :PlugInstall inside nvim to install plugins"; fi
}

setup_helix() {
  info "Helix"
  ensure_mise_tool "Helix" helix hx || return 0
  link helix_config.toml "$HOME/.config/helix/config.toml"
}

main() {
  detect_os
  if (( DRY_RUN )); then info "Dry run: nothing will be changed"; fi
  setup_prereqs
  setup_workspace
  setup_mise
  setup_zsh
  setup_ghostty
  setup_kitty
  setup_zellij
  setup_nvim
  setup_helix
  echo
  info "Done."
  if [[ -d "$BACKUP_DIR" ]]; then info "Replaced files were backed up to $BACKUP_DIR"; fi
  return 0
}

main "$@"
