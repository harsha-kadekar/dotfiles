# Pinned system bar for a plain terminal (Ghostty + zsh) on Linux and macOS.
# Reserves the top row of the terminal and shows:
#   💻 │ CPU <total%> <one bar per core> │ LOAD <1m 5m 15m> │ MEM <used%>
#   - refreshes every 2 seconds while the prompt is idle, and after every command
#   - a value turns yellow above 80% and red above 90%
#     (load is compared with the number of cores: 80% / 90% of them)
#   - per-core bars on Linux only (macOS has no per-core CPU counters without sudo)
#   - disabled inside zellij / tmux, and in non-interactive or dumb terminals
# Goes to $HOME/.zsh_sysbar.zsh and is sourced from ~/.zshrc.

[[ -o interactive && -t 1 && $TERM != dumb ]] || return
[[ -n $ZELLIJ || -n $TMUX ]] && return

typeset -g  _sysbar_os=${SYSBAR_OS:-$(uname -s)}   # Linux | Darwin (SYSBAR_OS: for testing)
case $_sysbar_os in
  Linux)  [[ -r /proc/stat && -r /proc/meminfo && -r /proc/loadavg ]] || return ;;
  Darwin) (( $+commands[sysctl] && $+commands[vm_stat] && $+commands[ps] )) || return ;;
  *)      return ;;
esac

typeset -g  SYSBAR_ICON='💻'      # personal computer
typeset -gi SYSBAR_INTERVAL=2
typeset -gA _sysbar_prev_idle _sysbar_prev_total   # Linux: per "cpu", "cpu0", "cpu1", ...
typeset -ga _sysbar_cores                          # per-core usage %, set by _sysbar_cpu
typeset -ga _sysbar_blocks=(▁ ▂ ▃ ▄ ▅ ▆ ▇ █)

# Number of CPUs and (macOS) total memory never change, so read them once.
typeset -gi _sysbar_ncpu=1 _sysbar_memsize=0
if [[ $_sysbar_os == Darwin ]]; then
  _sysbar_ncpu=$(sysctl -n hw.ncpu 2>/dev/null || echo 1)
  _sysbar_memsize=$(sysctl -n hw.memsize 2>/dev/null || echo 0)
else
  _sysbar_ncpu=${#${(M)${(f)"$(</proc/stat)"}:#cpu[0-9]*}}
fi
(( _sysbar_ncpu > 0 )) || _sysbar_ncpu=1

zmodload -F zsh/datetime p:EPOCHREALTIME
typeset -gF _sysbar_last_sample=0
typeset -gi _sysbar_last_cpu=0

# REPLY = total CPU %, _sysbar_cores = usage % of each core (Linux only).
# A sample shorter than 1s is too noisy (e.g. redraw right after a prompt), so
# the previous reading is reused instead.
_sysbar_cpu() {
  if (( EPOCHREALTIME - _sysbar_last_sample < 1 )); then
    REPLY=$_sysbar_last_cpu; return
  fi
  _sysbar_last_sample=$EPOCHREALTIME
  if [[ $_sysbar_os == Darwin ]]; then _sysbar_cpu_darwin; else _sysbar_cpu_linux; fi
  _sysbar_last_cpu=$REPLY
}

# Linux: change of the /proc/stat counters since the previous sample.
_sysbar_cpu_linux() {
  local line key; local -a f; local -i idle total dt di pct
  _sysbar_cores=()
  for line in ${(M)${(f)"$(</proc/stat)"}:#cpu*}; do
    f=(${=line})   # cpuN user nice system idle iowait irq softirq steal ...
    key=$f[1]
    idle=$(( f[5] + f[6] ))
    total=$(( f[2] + f[3] + f[4] + f[5] + f[6] + f[7] + f[8] + f[9] ))
    dt=$(( total - ${_sysbar_prev_total[$key]:-0} ))
    di=$(( idle - ${_sysbar_prev_idle[$key]:-0} ))
    _sysbar_prev_total[$key]=$total _sysbar_prev_idle[$key]=$idle
    (( dt > 0 )) && pct=$(( 100 * (dt - di) / dt )) || pct=0
    if [[ $key == cpu ]]; then REPLY=$pct; else _sysbar_cores+=($pct); fi
  done
}

# macOS: sum of every process's recent %CPU (100% = one core), over all cores.
_sysbar_cpu_darwin() {
  local v; local -F sum=0
  for v in ${(f)"$(ps -A -o %cpu= 2>/dev/null)"}; do (( sum += ${v// /} )); done
  local -i pct=$(( sum / _sysbar_ncpu ))
  (( pct > 100 )) && pct=100
  _sysbar_cores=()
  REPLY=$pct
}

# REPLY = memory used %
_sysbar_mem() {
  local line; local -i t=0 a=0
  if [[ $_sysbar_os == Darwin ]]; then
    # used = active + wired + compressed pages (close to Activity Monitor's "Memory Used")
    local -i page=4096 used=0
    for line in "${(@f)$(vm_stat 2>/dev/null)}"; do
      case $line in
        *"page size of "*)                 page=${${line##*page size of }%% *} ;;
        "Pages active:"*|"Pages wired down:"*|"Pages occupied by compressor:"*)
                                           (( used += ${${line##*:}//[^0-9]/} )) ;;
      esac
    done
    (( _sysbar_memsize > 0 )) && REPLY=$(( 100 * used * page / _sysbar_memsize )) || REPLY=0
    return
  fi
  for line in "${(@f)$(</proc/meminfo)}"; do
    case $line in
      MemTotal:*)     t=${${line#*:}%kB} ;;
      MemAvailable:*) a=${${line#*:}%kB}; break ;;
    esac
  done
  (( t > 0 )) && REPLY=$(( 100 * (t - a) / t )) || REPLY=0
}

# reply = (1m 5m 15m) load averages
_sysbar_load() {
  if [[ $_sysbar_os == Darwin ]]; then
    reply=(${=${${"$(sysctl -n vm.loadavg 2>/dev/null)"//[\{\}]/}}})   # "{ 1.23 1.10 1.05 }"
  else
    reply=(${=$(</proc/loadavg)})
  fi
  (( ${#reply} >= 3 )) || reply=(0.00 0.00 0.00)
}

_sysbar_color() {   # $1 = percent -> escape for value colour
  if   (( $1 > 90 )); then REPLY=$'\e[1;38;5;196m'   # red
  elif (( $1 > 80 )); then REPLY=$'\e[1;38;5;220m'   # yellow
  else                     REPLY=$'\e[38;5;252m'     # normal
  fi
}

_sysbar_draw() {
  local -i cpu mem loadpct pct
  local bg=$'\e[48;5;238m' fg=$'\e[38;5;252m' rst=$'\e[0m' sep cc mc lc bars=""
  sep="${rst}${bg}${fg}  │  "
  _sysbar_cpu; cpu=$REPLY
  _sysbar_mem; mem=$REPLY
  _sysbar_color $cpu; cc=$REPLY
  _sysbar_color $mem; mc=$REPLY

  # one bar per core: ▁ (idle) .. █ (busy), coloured by that core's usage
  for pct in $_sysbar_cores; do
    _sysbar_color $pct
    bars+="${REPLY}${_sysbar_blocks[pct * 8 / 101 + 1]}"
  done

  # load average, coloured by the 1-minute load as a share of the cores
  _sysbar_load; local -a load=($reply)
  local -i ncores=${#_sysbar_cores}
  loadpct=$(( load[1] * 100 / _sysbar_ncpu ))
  _sysbar_color $loadpct; lc=$REPLY

  # Show the per-core bars only when the whole row fits in the window.
  # ${(m)#...} counts display columns, so the 2-column emoji is measured right.
  local plain=" ${SYSBAR_ICON}  │  CPU ${(l:3:)cpu}%  │  LOAD ${load[1]} ${load[2]} ${load[3]}  │  MEM ${(l:3:)mem}%"
  if (( ncores == 0 || ${(m)#plain} + 1 + ncores > COLUMNS )); then   # +1: space before the bars
    bars=""
  else
    bars=" $bars"
  fi

  # save cursor, no line wrap (narrow windows cut the bar off instead of
  # spilling onto row 2), go to row 1, paint grey row, wrap back on, restore cursor
  print -n -- $'\e7\e[?7l\e[1;1H'"${bg}${fg} ${SYSBAR_ICON}${sep}CPU ${cc}${(l:3:)cpu}%${rst}${bg}${bars}${sep}LOAD ${lc}${load[1]} ${load[2]} ${load[3]}${sep}MEM ${mc}${(l:3:)mem}%${rst}${bg}"$'\e[K'"${rst}"$'\e[?7h\e8' >/dev/tty
}

# Reserve row 1: scroll region = rows 2..LINES, keep cursor off row 1.
_sysbar_setup() {
  print -n -- $'\e7'"\e[2;${LINES}r"$'\e8' >/dev/tty
  _sysbar_draw
}

# Ensure the cursor is not sitting on the bar row (e.g. right after a clear).
_sysbar_home() {
  print -n -- $'\e[2;1H' >/dev/tty
}

_sysbar_precmd() { _sysbar_setup }   # full-screen apps (nvim, less) reset the region

TRAPALRM() { _sysbar_draw }          # fires every $TMOUT seconds while idle at prompt
TRAPWINCH() { _sysbar_setup }

# `clear` and Ctrl-L wipe row 1 and park the cursor there; redo the bar.
clear() { command clear "$@"; _sysbar_setup; _sysbar_home }
_sysbar_clear_screen() { zle .clear-screen; _sysbar_setup; _sysbar_home; zle reset-prompt }
zle -N clear-screen _sysbar_clear_screen

autoload -Uz add-zsh-hook
add-zsh-hook precmd _sysbar_precmd
TMOUT=$SYSBAR_INTERVAL

# First paint. If the cursor is on row 1 (fresh window) move it below the bar;
# otherwise (nested shell) scroll by one line so nothing on screen is overwritten.
_sysbar_cpu   # prime the CPU counters
() {
  local resp row
  print -n -- $'\e[6n' >/dev/tty
  read -s -t 0.3 -d R resp </dev/tty
  row=${${resp#*\[}%%;*}
  if [[ $row == 1 ]]; then _sysbar_home
  elif [[ -n $row ]]; then print -n -- $'\n' >/dev/tty
  fi
}
_sysbar_setup
