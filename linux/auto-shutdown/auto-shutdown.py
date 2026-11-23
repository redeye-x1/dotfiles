#!/usr/bin/python3 -I
"""Power the machine off when it has been idle for a while during the night.

Run every 5 minutes by auto-shutdown.timer. Each run compares counters with the
previous run; only consecutive idle intervals add up towards IDLE_MINUTES.
"""
import json
import os
import pwd
import subprocess
import sys
import time
from datetime import datetime

WINDOW_START_HOUR = 0
WINDOW_END_HOUR = 6  # exclusive
IDLE_MINUTES = 30

USER = os.environ.get("AUTO_SHUTDOWN_USER", "red")
DRY_RUN = os.environ.get("DRY_RUN", "1") != "0"

# Per-interval thresholds (one interval is ~5 minutes); tune from the dry-run logs.
MAX_LOAD5 = 0.5
# Agents waiting on the model use almost no CPU, so keep this low.
MAX_AGENT_CPU_SECONDS = 0.5
# Includes MCP servers that sit next to idle agents; tune from the dry-run logs.
MAX_T3_CPU_SECONDS = 3.0
MAX_NET_MB = 10.0
MAX_DISK_MB = 100.0
MIN_INPUT_IDLE_MINUTES = IDLE_MINUTES
# A gap longer than this between runs (suspend, timer stopped) restarts the count.
MAX_SAMPLE_GAP_SECONDS = 10 * 60

STATE_FILE = "/var/lib/auto-shutdown/state.json"
AGENT_NAMES = ("claude", "codex")
SHELL_NAMES = ("bash", "sh", "zsh", "dash")
# T3 runs agents, their tool commands and MCP servers in this cgroup.
T3_AGENTS_CGROUP = "/sys/fs/cgroup/user.slice/user-{uid}.slice/user@{uid}.service/app.slice/app-t3code.slice/app-t3code-agents.slice"
CLK_TCK = os.sysconf("SC_CLK_TCK")


def log(msg):
    print(msg, flush=True)


def scan_agents():
    """Return ({"pid:starttime": cpu ticks} for agent processes, number of tool
    shells they are running). Idle T3 threads keep their agent process alive, so
    CPU use is the signal, not process existence. A shell child of an agent is a
    running tool command (CI wait, download) that may use no CPU at all."""
    procs = {}
    for pid in filter(str.isdigit, os.listdir("/proc")):
        try:
            with open(f"/proc/{pid}/cmdline", "rb") as f:
                argv = f.read().split(b"\0")
            with open(f"/proc/{pid}/stat") as f:
                fields = f.read().rsplit(")", 1)[1].split()
        except OSError:
            continue
        exe = os.path.basename(argv[0].decode(errors="replace"))
        # fields[0] is stat field 3 (state): ppid is field 4, utime/stime 14/15, starttime 22.
        procs[pid] = (exe, argv, fields[1], int(fields[11]) + int(fields[12]), fields[19])
    ticks = {}
    agent_pids = set()
    for pid, (exe, argv, _, cpu, start) in procs.items():
        if exe in AGENT_NAMES and b"--chrome-native-host" not in argv:
            agent_pids.add(pid)
            ticks[f"{pid}:{start}"] = cpu
    tools = sum(
        1 for exe, argv, ppid, _, _ in procs.values()
        if ppid in agent_pids and os.path.basename(exe) in SHELL_NAMES
    )
    return ticks, tools


def t3_agents_cpu_usec():
    path = T3_AGENTS_CGROUP.format(uid=pwd.getpwnam(USER).pw_uid) + "/cpu.stat"
    try:
        with open(path) as f:
            return int(f.readline().split()[1])
    except (OSError, IndexError, ValueError):
        return 0


def net_bytes():
    total = 0
    with open("/proc/net/dev") as f:
        for line in f.readlines()[2:]:
            name, data = line.split(":", 1)
            # Physical NICs only: Docker bridges/veths carry idle container chatter
            # (counted twice), and Tailscale traffic already shows on the NIC.
            if not os.path.exists(f"/sys/class/net/{name.strip()}/device"):
                continue
            cols = data.split()
            total += int(cols[0]) + int(cols[8])
    return total


def disk_bytes():
    total = 0
    with open("/proc/diskstats") as f:
        for line in f:
            cols = line.split()
            name = cols[2]
            # Whole physical disks only; partitions, dm and loop would double count.
            if not os.path.exists(f"/sys/block/{name}/device"):
                continue
            total += (int(cols[5]) + int(cols[9])) * 512
    return total


def ssh_sessions():
    out = subprocess.run(
        ["ss", "-Htn", "state", "established", "( sport = :22 )"],
        capture_output=True, text=True,
    ).stdout
    return len(out.splitlines())


def input_idle_minutes():
    """Keyboard/mouse idle time of the VNC desktop, or None if unavailable."""
    home = pwd.getpwnam(USER).pw_dir
    env = {"DISPLAY": ":1", "XAUTHORITY": f"{home}/.Xauthority", "PATH": "/usr/bin:/bin"}
    try:
        out = subprocess.run(
            # Absolute path: the minimal PATH below (also used for the lookup) has no sbin.
            ["/usr/sbin/runuser", "-u", USER, "--", "xprintidle"],
            capture_output=True, text=True, env=env, timeout=10,
        )
    except (OSError, subprocess.TimeoutExpired):
        return None
    try:
        return int(out.stdout.strip()) / 60000 if out.returncode == 0 else None
    except ValueError:
        return None


def load_state():
    try:
        with open(STATE_FILE) as f:
            return json.load(f)
    except (OSError, ValueError):
        return {}


def save_state(state):
    os.makedirs(os.path.dirname(STATE_FILE), exist_ok=True)
    with open(STATE_FILE, "w") as f:
        json.dump(state, f)


def main():
    now = time.time()
    hour = datetime.now().hour
    prev = load_state()
    agents, tools = scan_agents()
    sample = {
        "time": now,
        "agents": agents,
        "t3_cpu": t3_agents_cpu_usec(),
        "net": net_bytes(),
        "disk": disk_bytes(),
    }

    if not (WINDOW_START_HOUR <= hour < WINDOW_END_HOUR):
        save_state(sample)
        return

    reasons = []
    gap = now - prev.get("time", 0)
    if gap > MAX_SAMPLE_GAP_SECONDS:
        reasons.append("no recent previous sample")
    else:
        prev_agents = prev.get("agents", {})
        new_agents = set(sample["agents"]) - set(prev_agents)
        if new_agents:
            reasons.append(f"agent started ({len(new_agents)})")
        agent_cpu = sum(
            max(0, t - prev_agents[key]) for key, t in sample["agents"].items() if key in prev_agents
        ) / CLK_TCK
        if agent_cpu > MAX_AGENT_CPU_SECONDS:
            reasons.append(f"agent cpu {agent_cpu:.1f}s")
        t3_cpu = max(0, sample["t3_cpu"] - prev.get("t3_cpu", 0)) / 1e6
        if t3_cpu > MAX_T3_CPU_SECONDS:
            reasons.append(f"t3 agents cgroup cpu {t3_cpu:.1f}s")
        net_mb = (sample["net"] - prev["net"]) / 1e6
        if net_mb > MAX_NET_MB:
            reasons.append(f"net {net_mb:.1f}MB")
        disk_mb = (sample["disk"] - prev["disk"]) / 1e6
        if disk_mb > MAX_DISK_MB:
            reasons.append(f"disk {disk_mb:.1f}MB")
        log(f"agent_cpu={agent_cpu:.1f}s t3_cpu={t3_cpu:.1f}s net={net_mb:.1f}MB disk={disk_mb:.1f}MB")

    with open("/proc/loadavg") as f:
        load5 = float(f.read().split()[1])
    if load5 > MAX_LOAD5:
        reasons.append(f"load5 {load5:.2f}")

    if tools:
        reasons.append(f"agent tool commands running ({tools})")

    ssh = ssh_sessions()
    if ssh:
        reasons.append(f"ssh sessions {ssh}")

    idle_input = input_idle_minutes()
    if idle_input is None:
        reasons.append("input idle time unavailable (is xprintidle installed?)")
    elif idle_input < MIN_INPUT_IDLE_MINUTES:
        reasons.append(f"input {idle_input:.0f}min ago")

    optout = os.path.join(pwd.getpwnam(USER).pw_dir, ".no-autoshutdown")
    if os.path.exists(optout):
        reasons.append(f"{optout} exists")

    if reasons:
        sample["idle_since"] = None
        save_state(sample)
        log("busy: " + ", ".join(reasons))
        return

    # Idle counts from the start of the first idle interval.
    sample["idle_since"] = prev.get("idle_since") or prev["time"]
    save_state(sample)
    idle_min = (now - sample["idle_since"]) / 60
    log(f"idle for {idle_min:.0f}min")
    if idle_min < IDLE_MINUTES:
        return

    if DRY_RUN:
        log("DRY RUN: would power off now")
        return
    log("powering off")
    subprocess.run(["systemctl", "poweroff"], check=False)


if __name__ == "__main__":
    sys.exit(main())
