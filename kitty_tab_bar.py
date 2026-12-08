# Kitty tab bar with a status bar on the right (Linux and macOS).
#
#   💻 1:zsh  ☁️ 2:build-box ●              💻  CPU 12% ▁▂▁▃ │ LOAD 0.52 0.61 0.70 │ MEM 31%
#
# * Tabs: 💻 or ☁️ (where the tab's window runs), then the title: the Zellij
#   session name when it runs Zellij. The active one in blue; ● after a tab
#   whose window rang the bell (e.g. Claude Code waiting for you).
# * 💻 when the focused window runs on this computer, a peach ☁️ <host> when it
#   runs `ssh <host>` (or `kitten ssh <host>`). Inside Zellij, from the focused
#   pane's title, which Zellij passes on as kitty's window title (zellij_target).
# * CPU % with one bar per core, load average and memory used, every
#   INTERVAL seconds: of the remote host while you're on one (see Remote
#   hosts below; "…" while connecting, "no stats" if it can't log in), else of
#   this computer.
#   Yellow above 80%, red above 90%; load is compared with the number of cores.
# * Parts are dropped when the window is too narrow: first the per-core bars,
#   then the 5- and 15-minute load, then the whole status.
#
# Kitty runs this inside its own process, so it must stay cheap: Linux reads
# /proc; macOS asks the kernel for per-core CPU ticks (host_processor_info, the
# call htop uses; no sudo needed) and runs `vm_stat` for memory, in a background
# thread, never in drawing.
# Goes to $HOME/.config/kitty/tab_bar.py (install.sh links it); kitty.conf
# selects it with `tab_bar_style custom`.

import json
import os
import re
import shlex
import socket
import subprocess
import threading
import time

from kitty.fast_data_types import Screen, add_timer, get_boss, wcswidth
from kitty.tab_bar import DrawData, ExtraData, TabBarData, as_rgb

INTERVAL = 2.0  # seconds between refreshes

# Kanagawa Dragon (the theme in kitty.conf and ghostty_config)
BAR_BG = 0x0D0C0C       # tab_bar_background in kitty.conf
TEXT = 0xC5C9C5
LABEL = 0x737C73        # dragonAsh
SEP = 0x393836
TAB_BG = 0x282727
TAB_FG = 0xA6A69C
ACTIVE_BG = 0x8BA4B0    # dragonBlue
ACTIVE_FG = 0x0D0C0C
BELL = 0xE6C384
YELLOW = 0xC4B28A
RED = 0xE46876
SSH_BG = 0xB6927B       # dragonOrange
BLOCKS = '▁▂▃▄▅▆▇█'

# Powerline look for the tabs and the 💻 / ☁️ marker: 'angled' or 'slanted'
# (tabs joined, pointing into the next) or 'round' (each tab a separate pill,
# rounded on both ends). Kitty draws these glyphs itself, so no font needed.
POWERLINE = 'round'
# (separator after a tab, thin separator between two tabs of the same colour,
#  left end of the marker)
SEPARATORS = {
    'angled':  ('\ue0b0', '\ue0b1', '\ue0b2'),
    'slanted': ('\ue0bc', '╱', '\ue0ba'),
    'round':   ('\ue0b4', '\ue0b5', '\ue0b6'),
}

IS_LINUX = os.path.exists('/proc/stat')
NCPU = os.cpu_count() or 1

stats = {'cpu': 0, 'cores': [], 'load': (0.0, 0.0, 0.0), 'mem': 0, 'ncpu': NCPU}
_prev: dict = {}


# ---- Parsing (shared by this computer and remote hosts) ----------------------

def _usage(prev: dict, key: str, busy: int, idle: int, wrap: int = 0) -> int:
    """CPU % of one counter since the last sample (busy and idle are ticks).
    wrap: the counters are unsigned 32-bit and roll over (macOS)."""
    p_busy, p_idle = prev.get(key, (busy, idle))
    prev[key] = (busy, idle)
    db, di = busy - p_busy, idle - p_idle
    if wrap:
        db, di = db % wrap, di % wrap
    return max(0, min(100, 100 * db // (db + di))) if db + di > 0 else 0


def parse_linux(lines: list, prev: dict) -> dict:
    """Stats from the `cpu*` lines of /proc/stat, MemTotal/MemAvailable from
    /proc/meminfo and /proc/loadavg."""
    cpu, cores, mem, load = 0, [], {}, (0.0, 0.0, 0.0)
    for line in lines:
        parts = line.split()
        if not parts:
            continue
        if parts[0].startswith('cpu'):
            vals = [int(x) for x in parts[1:9]]
            idle = vals[3] + vals[4]
            pct = _usage(prev, parts[0], sum(vals) - idle, idle)
            if parts[0] == 'cpu':
                cpu = pct
            else:
                cores.append(pct)
        elif parts[0] in ('MemTotal:', 'MemAvailable:'):
            mem[parts[0]] = int(parts[1])
        elif len(parts) >= 3 and '/' in ' '.join(parts[3:4]):    # /proc/loadavg
            load = (float(parts[0]), float(parts[1]), float(parts[2]))
    total = mem.get('MemTotal:', 0)
    return {'cpu': cpu, 'cores': cores, 'load': load, 'ncpu': max(1, len(cores)),
            'mem': 100 * (total - mem.get('MemAvailable:', total)) // total if total else 0}


def mac_mem(vm_stat: str, memsize: int) -> int:
    """Memory used % = active + wired + compressed pages (close to Activity Monitor)."""
    page, used = 4096, 0
    for line in vm_stat.splitlines():
        if 'page size of' in line:
            page = int(line.split('page size of')[1].split()[0])
        elif line.startswith(('Pages active:', 'Pages wired down:', 'Pages occupied by compressor:')):
            used += int(line.split(':')[1].strip().rstrip('.'))
    return 100 * used * page // memsize if memsize else 0


def parse_mac(lines: list) -> dict:
    """Stats from a remote Mac: total %CPU of all processes, `sysctl -n hw.ncpu
    hw.memsize vm.loadavg`, then vm_stat. (Per-core needs host_processor_info,
    which a shell can't call, so there are no core bars for a remote Mac.)"""
    total, ncpu, memsize = float(lines[0] or 0), int(lines[1]), int(lines[2])
    l1, l5, l15 = (float(x) for x in lines[3].strip('{} ').split()[:3])
    return {'cpu': min(100, int(total / max(1, ncpu))), 'cores': [], 'ncpu': max(1, ncpu),
            'load': (l1, l5, l15), 'mem': mac_mem('\n'.join(lines[4:]), memsize)}


# ---- This computer -------------------------------------------------------------

def _sample_linux() -> None:
    with open('/proc/stat') as f:
        lines = [line for line in f if line.startswith('cpu')]
    with open('/proc/meminfo') as f:
        lines += [line for line in f if line.startswith(('MemTotal:', 'MemAvailable:'))]
    st = parse_linux(lines, _prev)
    st.update(load=os.getloadavg(), ncpu=NCPU)
    stats.update(st)


def _run(*cmd: str) -> str:
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=5).stdout
    except Exception:
        return ''


class _MachCPU:
    """Per-core CPU ticks on macOS from host_processor_info(), without sudo."""

    def __init__(self) -> None:
        import ctypes
        self.c = ctypes
        lib = ctypes.CDLL('/usr/lib/libSystem.B.dylib')
        lib.mach_host_self.restype = ctypes.c_uint
        lib.host_processor_info.argtypes = [
            ctypes.c_uint, ctypes.c_int, ctypes.POINTER(ctypes.c_uint),
            ctypes.POINTER(ctypes.POINTER(ctypes.c_uint)), ctypes.POINTER(ctypes.c_uint)]
        lib.vm_deallocate.argtypes = [ctypes.c_uint, ctypes.c_size_t, ctypes.c_size_t]
        self.lib = lib
        self.host = lib.mach_host_self()    # once: each call takes a port reference
        self.task = ctypes.c_uint.in_dll(lib, 'mach_task_self_').value

    def ticks(self) -> list:
        """[(busy, idle), ...] per core."""
        c = self.c
        ncpu, info, n = c.c_uint(), c.POINTER(c.c_uint)(), c.c_uint()
        # 2 = PROCESSOR_CPU_LOAD_INFO: per core user, system, idle, nice
        if self.lib.host_processor_info(self.host, 2, c.byref(ncpu), c.byref(info), c.byref(n)):
            raise OSError('host_processor_info failed')
        try:
            return [(info[4 * i] + info[4 * i + 1] + info[4 * i + 3], info[4 * i + 2])
                    for i in range(ncpu.value)]
        finally:
            self.lib.vm_deallocate(self.task, c.cast(info, c.c_void_p).value,
                                   n.value * c.sizeof(c.c_uint))


_mach = None


def _sample_macos() -> None:
    global _mach
    cpu, cores = None, []
    try:
        if _mach is None:
            _mach = _MachCPU()
        ticks = _mach.ticks()
        cores = [_usage(_prev, f'cpu{i}', b, d, 1 << 32) for i, (b, d) in enumerate(ticks)]
        busy, idle = sum(b for b, _ in ticks), sum(d for _, d in ticks)
        cpu = _usage(_prev, 'cpu', busy % (1 << 32), idle % (1 << 32), 1 << 32)
    except Exception:
        # Fallback: every process's recent %CPU (100% = one core), over all cores.
        total = sum(float(x) for x in _run('ps', '-A', '-o', '%cpu=').split()
                    if x.replace('.', '', 1).isdigit())
        cpu = min(100, int(total / NCPU))
    memsize = int(_run('sysctl', '-n', 'hw.memsize').strip() or 0)
    stats.update(cpu=cpu, cores=cores, load=os.getloadavg(), ncpu=NCPU,
                 mem=mac_mem(_run('vm_stat'), memsize))


def _macos_loop() -> None:
    while True:
        try:
            _sample_macos()
        except Exception:
            pass
        time.sleep(INTERVAL)


# ---- Remote hosts ----------------------------------------------------------------
# While the focused window (or Zellij pane) is logged in to a host, one extra
# `ssh` to that host runs this loop and prints raw counters every INTERVAL
# seconds; they are parsed here, as for this computer. POSIX sh, so it works
# whatever the login shell is, on Linux and macOS hosts. The connection is
# closed 20 s after you stop looking at that host.
# It logs in without asking (BatchMode): with a key / ssh-agent, or by reusing
# your open connection if ~/.ssh/config has ControlMaster. Otherwise the bar
# shows "no stats".

REMOTE_LOOP = """while :; do
if [ -r /proc/stat ]; then echo L; grep '^cpu' /proc/stat
  grep -E '^(MemTotal|MemAvailable):' /proc/meminfo; cat /proc/loadavg
else echo M; ps -A -o %cpu= | awk '{s+=$1} END {print s+0}'
  sysctl -n hw.ncpu hw.memsize vm.loadavg; vm_stat
fi; echo END; sleep """ + str(int(INTERVAL)) + """; done"""

# ssh options worth copying from your command line (the rest, like -L/-R
# forwards or -t, must not be repeated). Flags in VALUED take a value.
VALUED = 'BbcDEeFIiJLlmOopQRSWw'
KEEP = 'FiJlop46C'


def ssh_split(args: list) -> tuple:
    """(options to reuse, destination) from an ssh command line without `ssh`."""
    keep, i = [], 0
    while i < len(args):
        a = args[i]
        if a == '--kitten':                      # kitten ssh's own options
            i += 2
            continue
        if not a.startswith('-') or a == '-':
            return keep, a
        flag = a[1:2]
        if flag in VALUED:
            val = a[2:] if len(a) > 2 else (args[i + 1] if i + 1 < len(args) else '')
            if flag in KEEP:
                keep += ['-' + flag, val]
            i += 1 if len(a) > 2 else 2
            continue
        keep += ['-' + c for c in a[1:] if c in KEEP]
        i += 1
    return keep, ''


def ssh_host(args: list) -> str:
    """Destination of an ssh command line (without `ssh`): host only."""
    dest = ssh_split(args)[1]
    dest = dest[len('ssh://'):] if dest.startswith('ssh://') else dest
    return dest.rsplit('@', 1)[-1].split(':', 1)[0]


class Remote:
    """One background ssh to a host, streaming its stats."""
    KEEP_FOR = 20.0     # seconds to keep the connection after you look away
    RETRY = 30.0        # seconds before trying again after a failure

    def __init__(self, args: list) -> None:
        opts, dest = ssh_split(args)
        self.cmd = ['ssh', '-T', '-n', '-o', 'BatchMode=yes', '-o', 'ConnectTimeout=8',
                    '-o', 'ServerAliveInterval=15', '-o', 'ServerAliveCountMax=2',
                    *opts, dest, 'sh -c ' + shlex.quote(REMOTE_LOOP)]
        self.stats: dict = {}
        self.failed = False
        self.ended = 0.0
        self.seen = time.monotonic()
        self.proc = None
        threading.Thread(target=self._read, name='tab-bar-remote', daemon=True).start()

    def _read(self) -> None:
        try:
            self.proc = subprocess.Popen(
                self.cmd, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                stderr=subprocess.DEVNULL, text=True, start_new_session=True)
            _own_pids.add(self.proc.pid)
            prev, block = {}, []
            for line in self.proc.stdout:
                line = line.rstrip('\n')
                if line != 'END':
                    block.append(line)
                    continue
                try:
                    if block[:1] == ['L']:
                        self.stats = parse_linux(block[1:], prev)
                    elif block[:1] == ['M']:
                        self.stats = parse_mac(block[1:])
                except Exception:
                    pass
                block = []
            self.proc.wait()
        except Exception:
            pass
        self.failed = not self.stats
        self.stats = {}
        self.ended = time.monotonic()

    def stop(self) -> None:
        if self.proc and self.proc.poll() is None:
            self.proc.terminate()


_remotes: dict = {}
_own_pids: set = set()


def remote_for(args: list) -> 'Remote':
    key = tuple(args)
    r = _remotes.get(key)
    now = time.monotonic()
    if r is None or (r.ended and now - r.ended > Remote.RETRY):
        r = _remotes[key] = Remote(args)
    r.seen = now
    return r


def _reap() -> None:
    now = time.monotonic()
    for key, r in list(_remotes.items()):
        if now - r.seen > Remote.KEEP_FOR:
            r.stop()
            del _remotes[key]


# ---- Session auto-save -----------------------------------------------------------
# Every SAVE_EVERY seconds kitty's OS windows, tabs, splits and working
# directories are saved to SESSION_FILE, which kitty.conf loads at start-up
# (`startup_session`). Each window also restarts what was running in it, but
# only programs that are safe to start again: Zellij reattaches to the
# session it was showing (resurrecting it after a reboot), Claude Code
# continues its last conversation, editors, pagers and ssh start again. Any
# other command gets just the shell, so a half-finished `rm` is never re-run.
# Only the first kitty process saves, so a second instance can't overwrite it.

from kitty.constants import config_dir, unserialize_launch_flag

SESSION_FILE = os.path.join(config_dir, 'last-session.kitty-session')
SAVE_EVERY = 30.0
RESTARTABLE = {'ssh', 'hx', 'helix', 'nvim', 'vim', 'vi', 'nano', 'less', 'man',
               'htop', 'btop', 'top'}
SESSION_HEADER = ('# Saved automatically by kitty_tab_bar.py (tab_bar.py) every '
                  f'{int(SAVE_EVERY)} s; loaded by startup_session in kitty.conf.\n')

# the first save waits SAVE_EVERY, so restored windows have set their titles
_save = {'at': time.monotonic(), 'text': '', 'lock': None}


def _is_saver() -> bool:
    """True in the one kitty process that saves (holds an exclusive lock)."""
    if _save['lock'] is None:
        try:
            import fcntl
            f = open(SESSION_FILE + '.lock', 'w')
            fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)
            _save['lock'] = f          # keep it open: the lock lasts while kitty runs
        except Exception:
            _save['lock'] = False
    return bool(_save['lock'])


def restart_command(window: object, cmd: object) -> list:
    """What a restored window should run in its shell, or [] for nothing."""
    argv = shlex.split(cmd) if isinstance(cmd, str) else list(cmd or ())
    if not argv:
        return []
    name = os.path.basename(argv[0])
    if name == 'zellij':
        session = window_session(window, argv)
        return ['zellij', 'attach', '--create', session] if session else argv
    if name == 'claude':
        return ['claude', '--continue']
    if name in RESTARTABLE or (name == 'kitten' and argv[1:2] == ['ssh']):
        return argv
    return []


def _fix_launch(line: str, windows: dict) -> str:
    args = shlex.split(line)
    for i, a in enumerate(args):
        if a.startswith(unserialize_launch_flag):
            data = json.loads(a[len(unserialize_launch_flag):])
            cmd = restart_command(windows.get(data.get('id')), data.pop('cmd_at_shell_startup', None))
            if cmd:
                data['cmd_at_shell_startup'] = cmd
            args[i] = unserialize_launch_flag + json.dumps(data)
    return shlex.join(args)


def save_session() -> None:
    from kitty.config import atomic_save
    from kitty.session import parse_save_as_options_spec_args
    boss = get_boss()
    windows = {w.id: w for w in boss.all_windows}
    if not windows or not _is_saver():
        return                      # never replace a session with an empty one
    opts = parse_save_as_options_spec_args(['--use-foreground-process', '--save-only'])[0]
    lines = [_fix_launch(x, windows) if x.startswith('launch ') else x
             for x in boss.serialize_state_as_session(SESSION_FILE, opts)]
    text = SESSION_HEADER + '\n'.join(lines).strip('\n') + '\n'
    if text != _save['text']:
        atomic_save(text.encode(), SESSION_FILE)
        _save['text'] = text


def _maybe_save() -> None:
    now = time.monotonic()
    if now - _save['at'] >= SAVE_EVERY:
        _save['at'] = now
        try:
            save_session()
        except Exception:
            pass


# ---- Refresh -------------------------------------------------------------------

def _tick(timer_id: object = None) -> None:
    if IS_LINUX:
        try:
            _sample_linux()
        except Exception:
            pass
    _reap()
    try:
        _zellij_check()
    except Exception:
        pass
    _maybe_save()
    for tm in get_boss().all_tab_managers:
        tm.mark_tab_bar_dirty()


if IS_LINUX:
    _sample_linux()  # prime the CPU counters
else:
    threading.Thread(target=_macos_loop, name='tab-bar-stats', daemon=True).start()
add_timer(_tick, INTERVAL, True)


# ---- What runs in the focused window -----------------------------------------

# Zellij's window title: `<session> | <focused pane title>` (session names have no spaces)
ZELLIJ_TITLE = re.compile(r'^([^\s|]+) \| ')


def zellij_session(title: str, argv: object) -> str:
    """Name of the Zellij session a window shows: from Zellij's title
    (`<session> | <pane>`) when it has set one, which also follows session
    switches; else from the zellij command line (`zellij attach -c NAME`,
    `zellij -s NAME`), e.g. just after start-up, before Zellij sets its title
    and the title is still the command kitty's shell integration put there."""
    m = ZELLIJ_TITLE.match(title or '')
    if m:
        return m.group(1)
    args = shlex.split(argv) if isinstance(argv, str) else list(argv or ())
    args = args[1:]
    for i, a in enumerate(args):
        if a in ('-s', '--session') and i + 1 < len(args):
            return args[i + 1]
        if a.startswith('--session='):
            return a.split('=', 1)[1]
    if args[:1] in (['attach'], ['a']):
        for a in args[1:]:
            if not a.startswith('-'):
                return a
    return ''
LOCAL_HOST = socket.gethostname().split('.')[0].lower()
PROMPT_TITLE = re.compile(r'^[^@\s]+@([^:\s]+):')   # Oh My Zsh prompt: user@host:dir


def _short(host: str) -> str:
    return host.split('.')[0].lower()


def _command_args(line: str) -> list:
    """`ssh -p 22 host; sleep 3` -> ['-p', '22', 'host'] (ssh / kitten ssh only)."""
    try:
        lex = shlex.shlex(line, posix=True, punctuation_chars=True)
        lex.whitespace_split = True
        args = list(lex)
    except ValueError:
        args = [a.strip('\'"') for a in line.split()]
    for i, a in enumerate(args):
        if a and set(a) <= set(';|&'):
            args = args[:i]
            break
    if args[:2] == ['kitten', 'ssh']:
        return args[2:]
    return args[1:] if args[:1] == ['ssh'] else []


_scan = {'at': -1e9, 'procs': [], 'busy': False}


def _ssh_processes() -> list:
    """Command lines (without `ssh`) of the ssh sessions running on this
    computer, refreshed in the background at most every 5 seconds."""
    if time.monotonic() - _scan['at'] > 5 and not _scan['busy']:
        _scan['busy'] = True
        threading.Thread(target=_scan_now, name='tab-bar-ssh-scan', daemon=True).start()
    return _scan['procs']


def _scan_now() -> None:
    found = []
    try:
        if IS_LINUX:
            for pid in os.listdir('/proc'):
                if not pid.isdigit() or int(pid) in _own_pids:
                    continue
                try:
                    with open(f'/proc/{pid}/cmdline', 'rb') as f:
                        argv = f.read().decode(errors='replace').split('\0')[:-1]
                except OSError:
                    continue
                if argv and os.path.basename(argv[0]) == 'ssh':
                    found.append(argv[1:])
        else:
            for line in _run('ps', '-axo', 'pid=,command=').splitlines():
                pid, _, cmd = line.strip().partition(' ')
                if pid.isdigit() and int(pid) not in _own_pids:
                    args = _command_args(cmd.strip().replace('/usr/bin/ssh ', 'ssh ', 1))
                    if args:
                        found.append(args)
    except Exception:
        pass
    _scan.update(at=time.monotonic(), procs=found, busy=False)


def _args_for_prompt_host(host: str) -> list:
    """ssh arguments that reach `host`, the name a remote prompt shows: the
    running ssh session to it if one matches, else just the name."""
    procs = [a for a in _ssh_processes() if ssh_split(a)[1]]
    for args in procs:
        if _short(ssh_host(args)) == _short(host):
            return args
    if len(procs) == 1:          # one ssh session: that's the one (e.g. an alias)
        return procs[0]
    return [host]


def zellij_target(title: str) -> tuple:
    """(host label, ssh args) for the focused Zellij pane, or ('', []).

    Zellij sets kitty's window title to `<session> | <focused pane title>`, and
    Oh My Zsh sets the pane title to the command running (`ssh build-box`) or,
    at a prompt, to `user@host:dir` (a remote shell gives its own host)."""
    _, sep, pane = title.partition(' | ')
    if not sep:
        return '', []
    if pane.startswith(('ssh ', 'kitten ssh ')):
        args = _command_args(pane)
        host = ssh_host(args)
        return (host, args) if host else ('', [])
    m = PROMPT_TITLE.match(pane)
    if m and _short(m.group(1)) != LOCAL_HOST:
        return m.group(1), _args_for_prompt_host(m.group(1))
    return '', []


def zellij_host(title: str) -> str:
    return zellij_target(title)[0]


# Zellij doesn't always send a new title when you change session: picking a
# session in the session card (Ctrl+o i, then Tab) leaves the old session's
# name in the title until the focused pane's title changes. So every few
# seconds, while a kitty window runs Zellij here, ask Zellij which sessions
# have clients. A window whose session has none left has moved: to the one
# session with more clients than kitty windows showing it.
_zj = {'at': 0.0, 'busy': False, 'clients': None, 'fix': {}}
ZELLIJ_EVERY = 3.0
_ZELLIJ_ENV = {k: v for k, v in os.environ.items() if not k.startswith('ZELLIJ')}


def _zellij_poll() -> None:
    clients = None
    try:
        from kitty.utils import which
        exe = which('zellij') or 'zellij'

        def out(*args: str) -> str:
            return subprocess.run((exe,) + args, capture_output=True, text=True,
                                  timeout=3, env=_ZELLIJ_ENV).stdout

        clients = {}
        for line in out('list-sessions', '--no-formatting').splitlines():
            name = line.split(' ', 1)[0]
            if name and 'EXITED' not in line:
                rows = out('--session', name, 'action', 'list-clients').splitlines()
                clients[name] = sum(1 for r in rows[1:] if r.strip())
    except Exception:
        clients = None
    _zj.update(at=time.monotonic(), clients=clients, busy=False)


def _zellij_windows() -> list:
    """[(window, title, session from the title or command)] for the kitty
    windows running Zellij on this computer."""
    found = []
    for w in list(get_boss().window_id_map.values()):
        try:
            procs = w.child.foreground_processes
        except Exception:
            continue
        for p in procs:
            argv = p.get('cmdline') or []
            if argv and os.path.basename(argv[0]) == 'zellij':
                title = getattr(w, 'title', '') or ''
                found.append((w, title, zellij_session(title, argv)))
                break
    return found


def _zellij_check() -> None:
    """Called every INTERVAL: correct the session of windows that moved."""
    wins = _zellij_windows()
    fix = _zj['fix']
    live = {w.id for w, _, _ in wins}
    for wid in list(fix):                    # a new title from Zellij wins again
        w = get_boss().window_id_map.get(wid)
        if wid not in live or w is None or (getattr(w, 'title', '') or '') != fix[wid][0]:
            del fix[wid]
    if not wins:
        return
    if time.monotonic() - _zj['at'] > ZELLIJ_EVERY and not _zj['busy']:
        _zj['busy'] = True
        threading.Thread(target=_zellij_poll, name='tab-bar-zellij', daemon=True).start()
    clients = _zj['clients']
    if not clients:
        return
    shown = {w.id: (fix[w.id][1] if w.id in fix else s) for w, _, s in wins}
    claimed: dict = {}
    for wid, s in shown.items():
        if clients.get(s):
            claimed[s] = claimed.get(s, 0) + 1
    for w, title, _ in wins:
        if clients.get(shown[w.id]):
            continue
        moved = [s for s, n in clients.items() if n > claimed.get(s, 0)]
        if len(moved) == 1:
            fix[w.id] = (title, moved[0])
            claimed[moved[0]] = claimed.get(moved[0], 0) + 1


def window_session(w: object, argv: object) -> str:
    """The Zellij session a kitty window running Zellij is in."""
    title = getattr(w, 'title', '') or ''
    fixed = _zj['fix'].get(getattr(w, 'id', None))
    if fixed and fixed[0] == title:
        return fixed[1]
    return zellij_session(title, argv)


def window_target(w: object) -> tuple:
    """(host label, ssh args, Zellij session) for a kitty window: host '' and
    args [] when it's on this computer, session '' when it doesn't run Zellij."""
    if w is None:
        return '', [], ''
    try:
        procs = w.child.foreground_processes
    except Exception:
        return '', [], ''
    for p in procs:
        argv = p.get('cmdline') or []
        if not argv:
            continue
        name = os.path.basename(argv[0])
        if name == 'zellij':
            title = getattr(w, 'title', '') or ''
            host, args = zellij_target(title)
            return host, args, window_session(w, argv)
        if name == 'ssh':
            args = argv[1:]
        elif name == 'kitten' and argv[1:2] == ['ssh']:
            args = argv[2:]
        else:
            continue
        host = ssh_host(args)
        if host:
            # Zellij running on the remote host sets the same kind of title
            m = ZELLIJ_TITLE.match(getattr(w, 'title', '') or '')
            return host, args, (m.group(1) if m else '')
    return '', [], ''


def focused_target() -> tuple:
    """(host label, ssh args) of the remote host the focused window is on, or
    ('', []) when it's this computer."""
    return window_target(get_boss().active_window)[:2]


def tab_label(tab: TabBarData) -> tuple:
    """(icon, title) for a tab: 💻 / ☁️ for where its active window runs, and
    the Zellij session name as the title when it runs Zellij."""
    try:
        t = get_boss().tab_for_id(tab.tab_id)
        host, _, session = window_target(t.active_window if t else None)
    except Exception:
        host, session = '', ''
    return ('☁️' if host else '💻'), (session or tab.title)


# ---- Drawing -----------------------------------------------------------------

def _color(pct: int) -> tuple:
    if pct > 90:
        return RED, True
    if pct > 80:
        return YELLOW, True
    return TEXT, False


def status_segments(level: int = 0) -> list:
    """[(text, fg, bg, bold), ...] for the right side: this computer's stats, or
    the remote host's when the focused window (or Zellij pane) is logged in to one.
    level 0: everything; 1: only the 1-minute load; 2: no load; 3: also no
    per-core bars; 4: also no CPU/MEM labels."""
    host, args = focused_target()
    segs = []
    sep_right, _, sep_left = SEPARATORS.get(POWERLINE, SEPARATORS['angled'])
    if host:
        segs += [(sep_left, SSH_BG, BAR_BG, False), (f' ☁️ {host[:20]} ', ACTIVE_FG, SSH_BG, True),
                 (sep_right, SSH_BG, BAR_BG, False)]
        r = remote_for(args)
        st = r.stats
        if not st:
            note = ' no stats ' if r.failed else ' … '
            return segs + [(note, LABEL, BAR_BG, False)]
    else:
        segs += [(sep_left, TAB_BG, BAR_BG, False), (' 💻 ', TEXT, TAB_BG, False),
                 (sep_right, TAB_BG, BAR_BG, False)]
        st = stats
    sep = (' │ ', SEP, BAR_BG, False)
    cpu = st['cpu']
    fg, bold = _color(cpu)
    label = (lambda text: [(text, LABEL, BAR_BG, False)]) if level < 4 else (lambda text: [])
    segs += label(' CPU ') + [(f'{cpu:3d}%' if level < 4 else f' {cpu}%', fg, BAR_BG, bold)]
    if level < 3 and st['cores']:
        segs.append((' ', TEXT, BAR_BG, False))
        for c in st['cores']:
            fg, bold = _color(c)
            segs.append((BLOCKS[min(7, c * 8 // 101)], fg, BAR_BG, False))
    l1, l5, l15 = st['load']
    fg, bold = _color(int(l1 * 100 / st['ncpu']))
    load = f'{l1:.2f}' if level >= 1 else f'{l1:.2f} {l5:.2f} {l15:.2f}'
    if level < 2:
        segs += [sep] + label('LOAD ') + [(load, fg, BAR_BG, bold)]
    fg, bold = _color(st['mem'])
    segs += [sep] + label('MEM ') + [(f'{st["mem"]:3d}% ' if level < 4 else f'{st["mem"]}% ', fg, BAR_BG, bold)]
    return segs


def _width(segs: list) -> int:
    return sum(wcswidth(t) for t, *_ in segs)


def _draw_status(screen: Screen, level: int = 0) -> None:
    room = screen.columns - screen.cursor.x - 1  # keep a gap after the tabs
    for level in range(level, 5):
        segs = status_segments(level)
        if not segs or _width(segs) <= room:
            break
    if not segs or _width(segs) > room:
        return
    screen.cursor.x = screen.columns - _width(segs)
    for text, fg, bg, bold in segs:
        screen.cursor.fg, screen.cursor.bg, screen.cursor.bold = as_rgb(fg), as_rgb(bg), bold
        screen.draw(text)


# ---- Fitting the tabs and the status ----------------------------------------
# kitty calls draw_tab twice per redraw: first for every tab with no width limit
# (for_layout, to measure), then for real. The first pass records how wide each
# tab wants to be; at its last tab, _layout() shares out what the status leaves.

MIN_TAB = 12   # a tab narrower than this ("( 💻 1:ab… )") costs the status its detail
_fit = {'want': {}, 'parts': {}, 'width': {}, 'level': 0, 'bare': False}


def _layout(columns: int) -> None:
    """Choose the status detail and each tab's width. The status always stays;
    the tabs shrink to make room for it, down to "💻 3", or to "3" on every tab
    when even that doesn't fit. The status drops the 5- and 15-minute load,
    then the whole load, when tabs would get narrower than MIN_TAB; it keeps
    the per-core bars until even "3" tabs don't fit, then drops them, then
    its labels."""
    want, parts = _fit['want'], _fit['parts']

    def drawn(i: int, w: int, bare: bool) -> int:
        icon, name, x = parts[i]
        return x + wcswidth(_title(icon, name, i, w - x, bare))

    for level in (0, 1, 2, 3, 4):
        total = columns - _width(status_segments(level)) - 1
        for bare in (False, True):           # bare: no icon, just the number
            width = {i: drawn(i, 0, bare) for i in parts}
            if sum(width.values()) <= total:
                break
        left = total - sum(width.values())
        grown = True
        while grown:                         # the narrowest tab grows one step at a time
            grown = False
            for i in sorted(width, key=lambda i: (width[i], i)):
                step = next((d for d in range(width[i] + 1, min(want[i], width[i] + left) + 1)
                             if drawn(i, d, bare) > width[i]), 0)
                if step:
                    left -= step - width[i]
                    width[i] = step
                    grown = True
                    break
        if sum(width.values()) <= total and (
                level >= 2 or not bare and all(width[i] >= min(want[i], MIN_TAB) for i in want)):
            break
    _fit.update(width=width, level=level, bare=bare)


def _title(icon: str, name: str, index: int, limit: int, bare: bool = False) -> str:
    """The tab title in at most limit cells. The name is cut first, then goes;
    bare (too many tabs for every one to show its icon): no icon. The tab
    number always stays."""
    head = f'{index}:' if bare else f'{icon} {index}:'
    title = head + name
    if wcswidth(title) <= limit:
        return title
    if name and limit >= wcswidth(head) + 2:
        while wcswidth(title) > limit - 1:
            title = title[:-1]
        return title + '…'
    return head[:-1]


def draw_tab(
    draw_data: DrawData, screen: Screen, tab: TabBarData,
    before: int, max_tab_length: int, index: int, is_last: bool,
    extra_data: ExtraData,
) -> int:
    sep, soft_sep, left_cap = SEPARATORS.get(POWERLINE, SEPARATORS['angled'])
    pills = POWERLINE == 'round'            # each tab a separate pill, round on both ends
    measuring = getattr(extra_data, 'for_layout', False)
    if measuring and index == 1:
        _fit.update(want={}, parts={})
    active = tab.is_active
    bg = ACTIVE_BG if active else TAB_BG
    nxt = getattr(extra_data, 'next_tab', None)
    next_bg = (ACTIVE_BG if nxt.is_active else TAB_BG) if nxt and not pills else BAR_BG
    start = screen.cursor.x
    if pills:
        screen.cursor.fg, screen.cursor.bg, screen.cursor.bold = as_rgb(bg), as_rgb(BAR_BG), False
        screen.draw(left_cap)
    screen.cursor.fg = as_rgb(ACTIVE_FG if active else TAB_FG)
    screen.cursor.bg = as_rgb(bg)
    screen.cursor.bold = active
    if pills or screen.cursor.x == 0:
        screen.draw(' ')
    icon, name = tab_label(tab)
    bell = tab.needs_attention and not active
    # Cells around the title: caps, spaces, the bell and the gap to the next tab.
    extra = (screen.cursor.x - start) + (2 if bell else 0) + 2 + (1 if pills and not is_last else 0)
    if measuring:
        title = f'{icon} {index}:{name}'
        _fit['want'][index] = extra + wcswidth(title)
        _fit['parts'][index] = (icon, name, extra)
    elif index in _fit['width']:
        title = _title(icon, name, index, _fit['width'][index] - extra, _fit['bare'])
    else:                                    # kitty older than 0.44: no measuring pass
        title = _title(icon, name, index, max(1, max_tab_length - extra))
    screen.draw(title)
    if bell:                                 # bell rang in this tab
        screen.cursor.fg, screen.cursor.bold = as_rgb(BELL), True
        screen.draw(' ●')
    screen.draw(' ')
    screen.cursor.bold = False
    if next_bg == bg:                        # two inactive tabs: a thin line
        screen.cursor.fg = as_rgb(BAR_BG)
        screen.draw(soft_sep)
    else:                                    # the tab's colour points into the next
        screen.cursor.fg, screen.cursor.bg = as_rgb(bg), as_rgb(next_bg)
        screen.draw(sep)
    end = screen.cursor.x
    screen.cursor.fg, screen.cursor.bg = 0, as_rgb(BAR_BG)
    if pills and not is_last:                # a gap between pills
        screen.draw(' ')
        end = screen.cursor.x
    if is_last:
        if measuring:
            _layout(screen.columns)
        else:
            _draw_status(screen, _fit['level'])
    return end
