#!/usr/bin/env bash
# CPU / per-core / load / memory for the zjstatus top bar in Zellij (Linux and macOS).
# Prints zjstatus format directives (#[fg=...,bg=...]); use rendermode "dynamic".
# Same thresholds as zsh_sysbar.zsh: yellow above 80%, red above 90%
# (load is compared with the number of cores). Per-core bars on Linux only:
# macOS has no per-core CPU counters without sudo.
# Works with bash 3.2 (macOS's /bin/bash): no associative arrays or ${var,,}.
# Goes to $HOME/.config/zellij/sysstat.sh (install.sh links it).

OS="${SYSSTAT_OS:-$(uname -s)}"   # Linux | Darwin (SYSSTAT_OS: for testing)

# Catppuccin Mocha colours (bar background = mantle)
BG="#181825"; TEXT="#cdd6f4"; LABEL="#9399b2"; SEP="#45475a"
YELLOW="#f9e2af"; RED="#f38ba8"
BLOCKS=(▁ ▂ ▃ ▄ ▅ ▆ ▇ █)

color() {   # $1 = percent
  if   [ "$1" -gt 90 ]; then printf '%s,bold' "$RED"
  elif [ "$1" -gt 80 ]; then printf '%s,bold' "$YELLOW"
  else                       printf '%s' "$TEXT"
  fi
}

cpu=0; cores=(); ncpu=1; mem=0; l1=0.00; l5=0.00; l15=0.00

if [ "$OS" = Darwin ]; then
  # ---- macOS ----------------------------------------------------------------
  ncpu=$(sysctl -n hw.ncpu 2>/dev/null || echo 1)
  # CPU: sum of every process's recent %CPU (100% = one core), over all cores
  cpu=$(ps -A -o %cpu= 2>/dev/null | awk -v n="$ncpu" '{ s += $1 } END { p = int(s / n); if (p > 100) p = 100; print p }')
  # Load: "{ 1.23 1.10 1.05 }"
  read -r _ l1 l5 l15 _ <<< "$(sysctl -n vm.loadavg 2>/dev/null)"
  # Memory used = active + wired + compressed pages (close to Activity Monitor)
  memsize=$(sysctl -n hw.memsize 2>/dev/null || echo 0)
  mem=$(vm_stat 2>/dev/null | awk -v total="$memsize" '
    /page size of/                 { for (i = 1; i <= NF; i++) if ($i == "of") page = $(i + 1) }
    /^Pages active:/               { gsub(/\./, "", $3); used += $3 }
    /^Pages wired down:/           { gsub(/\./, "", $4); used += $4 }
    /^Pages occupied by compressor:/ { gsub(/\./, "", $5); used += $5 }
    END { if (total > 0) printf "%d", used * page * 100 / total; else print 0 }')
else
  # ---- Linux ----------------------------------------------------------------
  # CPU usage needs two samples; keep the previous one between runs. The lines
  # of /proc/stat (cpu, cpu0, cpu1, ...) come in the same order every time, so
  # the saved values are matched by position.
  STATE="${XDG_RUNTIME_DIR:-/tmp}/zellij-sysstat-$(id -u)"
  prev_i=(); prev_t=()
  if [ -r "$STATE" ]; then
    n=0
    while read -r _ i t; do prev_i[n]=$i; prev_t[n]=$t; n=$((n + 1)); done < "$STATE"
  fi
  n=0; new_state=""
  while read -r key user nice system idle iowait irq softirq steal _; do
    case $key in cpu*) ;; *) break ;; esac
    i=$((idle + iowait))
    t=$((user + nice + system + idle + iowait + irq + softirq + steal))
    new_state="$new_state$key $i $t
"
    dt=$((t - ${prev_t[n]:-0})); di=$((i - ${prev_i[n]:-0}))
    if [ "$dt" -gt 0 ]; then pct=$(( 100 * (dt - di) / dt )); else pct=0; fi
    if [ "$key" = cpu ]; then cpu=$pct; else cores[${#cores[@]}]=$pct; fi
    n=$((n + 1))
  done < /proc/stat
  printf '%s' "$new_state" > "$STATE.$$" && mv -f "$STATE.$$" "$STATE"
  ncpu=${#cores[@]}

  read -r l1 l5 l15 _ < /proc/loadavg
  mem=$(awk '/^MemTotal:/{t=$2} /^MemAvailable:/{a=$2} END{printf "%d", (t-a)*100/t}' /proc/meminfo)
fi

[ "${ncpu:-0}" -gt 0 ] 2>/dev/null || ncpu=1
loadpct=$(awk -v l="$l1" -v n="$ncpu" 'BEGIN { printf "%d", l * 100 / n }')

bars=""
if [ ${#cores[@]} -gt 0 ]; then
  bars=" "
  for pct in "${cores[@]}"; do
    bars="$bars#[fg=$(color "$pct"),bg=$BG]${BLOCKS[pct * 8 / 101]}"
  done
fi

sep="#[fg=$SEP,bg=$BG] │ "
printf '#[fg=%s,bg=%s]CPU #[fg=%s,bg=%s]%3d%%%s%s#[fg=%s,bg=%s]LOAD #[fg=%s,bg=%s]%s %s %s%s#[fg=%s,bg=%s]MEM #[fg=%s,bg=%s]%3d%%' \
  "$LABEL" "$BG" "$(color "$cpu")" "$BG" "$cpu" "$bars" "$sep" \
  "$LABEL" "$BG" "$(color "$loadpct")" "$BG" "$l1" "$l5" "$l15" "$sep" \
  "$LABEL" "$BG" "$(color "$mem")" "$BG" "$mem"
