# If you come from bash you might have to change your $PATH.
# export PATH=$HOME/bin:$HOME/.local/bin:/usr/local/bin:$PATH

# Path to your Oh My Zsh installation.
export ZSH="$HOME/.oh-my-zsh"

# Set name of the theme to load --- if set to "random", it will
# load a random theme each time Oh My Zsh is loaded, in which case,
# to know which specific one was loaded, run: echo $RANDOM_THEME
# See https://github.com/ohmyzsh/ohmyzsh/wiki/Themes
ZSH_THEME="robbyrussell"

# Set list of themes to pick from when loading at random
# Setting this variable when ZSH_THEME=random will cause zsh to load
# a theme from this variable instead of looking in $ZSH/themes/
# If set to an empty array, this variable will have no effect.
# ZSH_THEME_RANDOM_CANDIDATES=( "robbyrussell" "agnoster" )

# Uncomment the following line to use case-sensitive completion.
# CASE_SENSITIVE="true"

# Uncomment the following line to use hyphen-insensitive completion.
# Case-sensitive completion must be off. _ and - will be interchangeable.
# HYPHEN_INSENSITIVE="true"

# Uncomment one of the following lines to change the auto-update behavior
# zstyle ':omz:update' mode disabled  # disable automatic updates
# zstyle ':omz:update' mode auto      # update automatically without asking
# zstyle ':omz:update' mode reminder  # just remind me to update when it's time

# Uncomment the following line to change how often to auto-update (in days).
# zstyle ':omz:update' frequency 13

# Uncomment the following line if pasting URLs and other text is messed up.
# DISABLE_MAGIC_FUNCTIONS="true"

# Uncomment the following line to disable colors in ls.
# DISABLE_LS_COLORS="true"

# Uncomment the following line to disable auto-setting terminal title.
# DISABLE_AUTO_TITLE="true"

# Uncomment the following line to enable command auto-correction.
# ENABLE_CORRECTION="true"

# Uncomment the following line to display red dots whilst waiting for completion.
# You can also set it to another string to have that shown instead of the default red dots.
# e.g. COMPLETION_WAITING_DOTS="%F{yellow}waiting...%f"
# Caution: this setting can cause issues with multiline prompts in zsh < 5.7.1 (see #5765)
# COMPLETION_WAITING_DOTS="true"

# Uncomment the following line if you want to disable marking untracked files
# under VCS as dirty. This makes repository status check for large repositories
# much, much faster.
# DISABLE_UNTRACKED_FILES_DIRTY="true"

# Uncomment the following line if you want to change the command execution time
# stamp shown in the history command output.
# You can set one of the optional three formats:
# "mm/dd/yyyy"|"dd.mm.yyyy"|"yyyy-mm-dd"
# or set a custom format using the strftime function format specifications,
# see 'man strftime' for details.
# HIST_STAMPS="mm/dd/yyyy"

# Would you like to use another custom folder than $ZSH/custom?
# ZSH_CUSTOM=/path/to/new-custom-folder

# Which plugins would you like to load?
# Standard plugins can be found in $ZSH/plugins/
# Custom plugins may be added to $ZSH_CUSTOM/plugins/
# Example format: plugins=(rails git textmate ruby lighthouse)
# Add wisely, as too many plugins slow down shell startup.
plugins=(git zsh-autosuggestions zsh-syntax-highlighting)

source $ZSH/oh-my-zsh.sh

# User configuration

# export MANPATH="/usr/local/man:$MANPATH"

# You may need to manually set your language environment
# export LANG=en_US.UTF-8

# Preferred editor for local and remote sessions
# if [[ -n $SSH_CONNECTION ]]; then
#   export EDITOR='vim'
# else
#   export EDITOR='nvim'
# fi

# Compilation flags
# export ARCHFLAGS="-arch $(uname -m)"

# Set personal aliases, overriding those provided by Oh My Zsh libs,
# plugins, and themes. Aliases can be placed here, though Oh My Zsh
# users are encouraged to define aliases within a top-level file in
# the $ZSH_CUSTOM folder, with .zsh extension. Examples:
# - $ZSH_CUSTOM/aliases.zsh
# - $ZSH_CUSTOM/macos.zsh
# For a full list of active aliases, run `alias`.
#
# Example aliases
# alias zshconfig="mate ~/.zshrc"
# alias ohmyzsh="mate ~/.oh-my-zsh"
alias dry-run-blog="bundle exec jekyll serve"

# In kitty, `kitten ssh` copies kitty's terminfo to the remote host (like
# Ghostty's ssh-terminfo), so the remote shell understands TERM=xterm-kitty.
[[ $TERM == xterm-kitty ]] && (( $+commands[kitten] )) && alias ssh='kitten ssh'

# Inside Zellij, a Claude Code conversation is named after the Zellij session
# (`claude --name <session>`: shown in Claude's prompt box and in the /resume
# picker). Also when you resume or continue one (-r/--resume, -c/--continue):
# it's renamed after the Zellij session you're in now. Not when you give your
# own --name, use -p/--print, or run a subcommand (claude mcp, claude update, ...).
claude() {
  if [[ -n $ZELLIJ_SESSION_NAME ]]; then
    local arg name=1
    case ${1:-} in
      agents|attach|auth|auto-mode|doctor|gateway|import|install|logs|mcp|plugin|plugins|purge|respawn|rm|setup-token|stop|kill|ultrareview|update|upgrade) name=0 ;;
    esac
    for arg in "$@"; do
      case $arg in
        -n|--name|--name=*|-p|--print|--cloud|--cloud=*|-h|--help|-v|--version) name=0 ;;
      esac
    done
    (( name )) && set -- --name "$ZELLIJ_SESSION_NAME" "$@"
  fi
  command claude "$@"
}
# Machine-specific settings (not in the dotfiles repo). install.sh writes the
# WORKSPACE folder here; put anything else that differs per machine in it too.
[[ -f ~/.zshrc.local ]] && source ~/.zshrc.local

# Where project repositories are cloned (set in ~/.zshrc.local by install.sh).
export WORKSPACE="${WORKSPACE:-$HOME/workspace}"
alias transform-to-blog='"$WORKSPACE/ObsidianToGithubPages/obsidian_to_githubpages.py" --obsidian_local_vault "$WORKSPACE/pusthaka" --github_pages_repo_local "$WORKSPACE/harsha-kadekar.github.io" --blog_folder "Blog"'

typeset -U path   # keep PATH entries unique
path=("$HOME/.local/bin" $path)

# Homebrew: first location that exists (Linux system, Linux user, Apple Silicon, Intel macOS)
for _brew in /home/linuxbrew/.linuxbrew/bin/brew "$HOME/.linuxbrew/bin/brew" /opt/homebrew/bin/brew /usr/local/bin/brew; do
  [[ -x $_brew ]] && { eval "$("$_brew" shellenv zsh)"; break; }
done
unset _brew

(( $+commands[mise] )) && eval "$(mise activate zsh)"
umask 002
