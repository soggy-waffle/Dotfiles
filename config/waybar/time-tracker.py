#!/usr/bin/env python3
"""Waybar multi-timer time tracker.

State file: ~/.config/waybar/time-tracker.json
  {"active": "name"|None,
   "timers": {"name": {"elapsed": float, "started": float|None}},
   "boot_id": str|None}

Fix 1: timers auto-pause on reboot (boot_id change), so a forgotten
running timer never shows 20h after next boot.
Fix 2: multiple named timers. Driven from wlr-which-key (t menu):
toggle / add / rename / delete the active timer. Every change signals
waybar (SIGRTMIN+8) so the bar updates at once.
"""
import json
import os
import re
import subprocess
import sys
import tempfile
import time
from pathlib import Path

STATE = Path.home() / ".config" / "waybar" / "time-tracker.json"
BOOT_ID_FILE = Path("/proc/sys/kernel/random/boot_id")
MAX_NAME_LEN = 20
CHECKPOINT_SECS = 60


def current_boot_id():
    try:
        return BOOT_ID_FILE.read_text().strip()
    except OSError:
        return None


def blank_state():
    return {"active": None, "timers": {}, "boot_id": current_boot_id()}


def load():
    """Load state, migrate old single-timer format, auto-pause on reboot."""
    try:
        with STATE.open() as file:
            raw = json.load(file)
    except (FileNotFoundError, json.JSONDecodeError, OSError):
        return blank_state()

    # Migrate v1: {"elapsed": float, "started": float|None}
    if "timers" not in raw:
        try:
            elapsed = float(raw.get("elapsed", 0))
        except (TypeError, ValueError):
            elapsed = 0
        started = raw.get("started")
        if not isinstance(started, (int, float)):
            started = None
        raw = {"active": "main", "timers": {"main": {"elapsed": elapsed, "started": started}},
               "boot_id": raw.get("boot_id")}

    # Normalize timers
    timers = {}
    if isinstance(raw.get("timers"), dict):
        for name, entry in raw["timers"].items():
            if not isinstance(name, str) or not isinstance(entry, dict):
                continue
            name = name.strip()
            if not name:
                continue
            try:
                elapsed = float(entry.get("elapsed", 0))
            except (TypeError, ValueError):
                elapsed = 0
            started = entry.get("started")
            if not isinstance(started, (int, float)):
                started = None
            timers[name] = {"elapsed": max(0, elapsed), "started": started}

    active = raw.get("active")
    if active not in timers:
        active = next(iter(timers), None)

    state = {"active": active, "timers": timers, "boot_id": raw.get("boot_id")}

    # Auto-pause on reboot: discard time while the machine was off.
    # A running timer is stopped, elapsed keeps only counted time.
    boot_id = current_boot_id()
    if state["boot_id"] != boot_id:
        for entry in timers.values():
            entry["started"] = None
        state["boot_id"] = boot_id
        save(state)

    return state


def save(state):
    state["boot_id"] = state.get("boot_id") or current_boot_id()
    STATE.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile("w", dir=STATE.parent, delete=False) as file:
        json.dump(state, file)
        file.flush()
        os.fsync(file.fileno())
        temporary = file.name
    os.replace(temporary, STATE)
    # Tell waybar to redraw now ("signal": 8 in waybar/config.json).
    subprocess.run(["pkill", "-RTMIN+8", "-x", "waybar"], check=False)


def total(entry, now=None):
    now = time.time() if now is None else now
    extra = max(0, now - entry["started"]) if entry["started"] is not None else 0
    return entry["elapsed"] + extra


def fmt(seconds):
    seconds = int(seconds)
    return f"{seconds // 3600:02d}:{seconds // 60 % 60:02d}:{seconds % 60:02d}"


def clean_name(name):
    name = " ".join(str(name).split())[:MAX_NAME_LEN].strip()
    return name


def unique_name(timers, want):
    want = clean_name(want) or "timer"
    if want not in timers:
        return want
    i = 2
    while f"{want} ({i})" in timers:
        i += 1
    return f"{want} ({i})"


# --- actions ---------------------------------------------------------------

def do_toggle(state, name=None):
    name = name or state["active"]
    if name is None or name not in state["timers"]:
        return False
    now = time.time()
    entry = state["timers"][name]
    if entry["started"] is None:
        # start: pause any other running timer so only one counts at a time
        for other, other_entry in state["timers"].items():
            if other != name and other_entry["started"] is not None:
                other_entry["elapsed"] += max(0, now - other_entry["started"])
                other_entry["started"] = None
        entry["started"] = now
        state["active"] = name
    else:
        entry["elapsed"] += max(0, now - entry["started"])
        entry["started"] = None
    save(state)
    return True


def do_switch(state, name):
    if name not in state["timers"]:
        return False
    state["active"] = name
    save(state)
    return True


def do_add(state, name):
    name = unique_name(state["timers"], name)
    state["timers"][name] = {"elapsed": 0, "started": None}
    state["active"] = name
    save(state)
    return name


def do_reset(state, name=None):
    names = [name] if name else [state["active"]]
    for key in names:
        if key in state["timers"]:
            state["timers"][key] = {"elapsed": 0, "started": None}
    save(state)


def do_delete(state, name):
    if name in state["timers"]:
        del state["timers"][name]
        if state["active"] == name:
            state["active"] = next(iter(state["timers"]), None)
        save(state)
        return True
    return False


def do_rename(state, old, new):
    new = unique_name({k: v for k, v in state["timers"].items() if k != old}, new)
    if old in state["timers"]:
        state["timers"][new] = state["timers"].pop(old)
        if state["active"] == old:
            state["active"] = new
        save(state)
        return new
    return None


def parse_duration(text):
    """Parse '1h20m', '90m', '45s', '01:20:00', '10:00' to seconds. Plain number = minutes."""
    s = text.strip().lower()
    if not s:
        return None
    if ":" in s:
        try:
            parts = [float(p) for p in s.split(":")]
        except ValueError:
            return None
        if len(parts) == 2:
            minutes, seconds = parts
            return int(minutes * 60 + seconds)
        if len(parts) == 3:
            hours, minutes, seconds = parts
            return int(hours * 3600 + minutes * 60 + seconds)
        return None
    seconds = 0
    found = False
    for value, unit in re.findall(r"(\d+(?:\.\d+)?)\s*([hms])?", s):
        found = True
        value = float(value)
        if unit == "h":
            seconds += value * 3600
        elif unit == "s":
            seconds += value
        else:  # "m" or no unit: minutes
            seconds += value * 60
    if not found:
        return None
    return int(seconds)


def do_set_total(state, name, seconds):
    if name not in state["timers"]:
        return False
    seconds = max(0, int(seconds))
    entry = state["timers"][name]
    if entry["started"] is not None:
        entry["elapsed"] = seconds
        entry["started"] = time.time()
    else:
        entry["elapsed"] = seconds
    save(state)
    return True


def do_adjust(state, name, delta):
    if name not in state["timers"]:
        return False
    new_total = max(0, int(total(state["timers"][name]) + delta))
    return do_set_total(state, name, new_total)


def apply_adjust_text(state, name, text):
    """Apply '+30m' / '-10m' delta or '01:20:00' set. Return True on success."""
    text = (text or "").strip()
    if not text or name not in state["timers"]:
        return False
    if text[0] in ("+", "-"):
        sign = 1 if text[0] == "+" else -1
        amount = parse_duration(text[1:])
        if amount is None:
            return False
        return do_adjust(state, name, sign * amount)
    amount = parse_duration(text)
    if amount is None:
        return False
    return do_set_total(state, name, amount)


# --- waybar output ---------------------------------------------------------

def show():
    state = load()
    now = time.time()
    timers = state["timers"]
    active = state["active"]

    if not timers or active not in timers:
        print(json.dumps({"text": "no timer", "class": "paused"}))
        return

    entry = timers[active]
    running = entry["started"] is not None
    if running and now - entry["started"] >= CHECKPOINT_SECS:
        # Checkpoint: bank counted time so a shutdown only loses seconds.
        entry["elapsed"] = total(entry, now)
        entry["started"] = now
        save(state)
    print(json.dumps({"text": f"{active}: {fmt(total(entry, now))}",
                      "class": "running" if running else "paused"}))


# --- rofi UI ---------------------------------------------------------------

def rofi_base(extra=()):
    cmd = ["rofi", "-dmenu", "-i"]
    theme = Path.home() / ".config" / "rofi" / "nemo-warm.rasi"
    if theme.exists():
        cmd += ["-theme", str(theme)]
    return cmd + list(extra)


def rofi_pick(items, prompt):
    """Show items in rofi, return chosen string or None."""
    lines = max(1, min(max(len(items), 5), 12))
    try:
        proc = subprocess.run(
            rofi_base(["-p", prompt, "-l", str(lines), "-no-custom", "-format", "s"]),
            input="\n".join(items), capture_output=True, text=True, timeout=120)
    except (FileNotFoundError, subprocess.SubprocessError):
        return None
    if proc.returncode != 0:
        return None
    return proc.stdout.strip() or None


def rofi_input(prompt):
    """Free-text input via rofi. Returns typed text or None."""
    try:
        proc = subprocess.run(
            rofi_base(["-p", prompt, "-l", "0", "-format", "s",
                       # Text input only: hide the empty list, line and (0/0) count.
                       "-theme-str", "listview { enabled: false; } "
                       "inputbar { children: [ prompt, textbox-arrow, entry ]; border: 0; padding: 0 8px; }"]),
            input="", capture_output=True, text=True, timeout=120)
    except (FileNotFoundError, subprocess.SubprocessError):
        return None
    if proc.returncode != 0:
        return None
    return proc.stdout.strip() or None


# --- vim-style time editor -------------------------------------------------
MAX_TOTAL = 99 * 3600 + 59 * 60 + 59


def split_hms(seconds):
    seconds = max(0, min(MAX_TOTAL, int(seconds)))
    return seconds // 3600, seconds // 60 % 60, seconds % 60


def adjust_tui(name):
    """Vim-style HH:MM:SS editor. Tab/h/l: field. k/j: +-1. u/d: +-10. Enter: save. q: quit."""
    import curses

    state = load()
    if name not in state["timers"]:
        print(f"unknown timer: {name}", file=sys.stderr)
        return False
    running = state["timers"][name]["started"] is not None
    current = int(total(state["timers"][name]))
    units = (3600, 60, 1)
    labels = ("HH", "MM", "SS")
    field = 1
    saved = False

    def run(stdscr):
        nonlocal current, field, saved
        try:
            curses.curs_set(0)
        except curses.error:
            pass
        stdscr.keypad(True)
        stdscr.timeout(500)
        while True:
            hours, minutes, seconds = split_hms(current)
            parts = (f"{hours:02d}", f"{minutes:02d}", f"{seconds:02d}")
            mark = "RUNNING" if running else "paused"
            stdscr.clear()
            stdscr.addstr(0, 0, f"Adjust '{name}'  {mark}   Enter: save   q: quit")
            col = 0
            for i, part in enumerate(parts):
                attr = curses.A_REVERSE if i == field else curses.A_NORMAL
                stdscr.addstr(2, col, part, attr)
                col += 2
                if i < 2:
                    stdscr.addstr(2, col, ":")
                    col += 1
            stdscr.addstr(4, 0, f"[{labels[field]}]  Tab/h/l: field   k/j: +-1   u/d: +-10")
            key = stdscr.getch()
            if key in (9, ord("l"), curses.KEY_RIGHT):  # Tab
                field = (field + 1) % 3
            elif key in (353, ord("h"), curses.KEY_LEFT):  # Shift-Tab
                field = (field - 1) % 3
            elif key in (ord("k"), curses.KEY_UP, ord("+"), ord("=")):
                current = min(MAX_TOTAL, current + units[field])
            elif key in (ord("j"), curses.KEY_DOWN, ord("-")):
                current = max(0, current - units[field])
            elif key in (ord("u"), ord("K"), curses.KEY_PPAGE):
                current = min(MAX_TOTAL, current + 10 * units[field])
            elif key in (ord("d"), ord("J"), curses.KEY_NPAGE):
                current = max(0, current - 10 * units[field])
            elif key in (10, 13):  # Enter
                saved = True
                return
            elif key in (ord("q"), 27):  # q / Esc
                return

    try:
        curses.wrapper(run)
    except curses.error as exc:
        print(f"terminal error: {exc}", file=sys.stderr)
        return False
    if saved:
        do_set_total(load(), name, current)
    return saved


def open_adjust_tui(name):
    """Open the vim-style editor here if a TTY, else in a kitty window."""
    if sys.stdin.isatty() and sys.stdout.isatty():
        return adjust_tui(name)
    try:
        subprocess.Popen(["kitty", "--title", f"Adjust {name}",
                          "-e", sys.argv[0], "adjust-tui", name],
                         start_new_session=True)
        return True
    except (FileNotFoundError, OSError):
        # No kitty: fall back to the text prompt.
        state = load()
        if name in state["timers"]:
            current = fmt(total(state["timers"][name]))
            text = rofi_input(f"Adjust '{name}' ({current}): +30m, -10m, 01:20:00:")
            if text:
                return apply_adjust_text(load(), name, text)
        return False


def menu():
    state = load()
    now = time.time()

    if not state["timers"]:
        name = rofi_input("New timer name:")
        if name:
            do_add(load(), name)
        return

    rows = ["+ New timer..."]
    names = sorted(state["timers"])
    for name in names:
        item = state["timers"][name]
        mark = "●" if item["started"] is not None else "○"
        star = " ← active" if name == state["active"] else ""
        rows.append(f"{mark} {name}  {fmt(total(item, now))}{star}")

    pick = rofi_pick(rows, "Timers")
    if not pick:
        return

    if pick.startswith("+"):
        name = rofi_input("New timer name:")
        if name:
            do_add(load(), name)
        return

    # Recover timer name from the picked row ("● NAME  01:02:03 ...").
    name = None
    for candidate in names:
        if pick[2:].startswith(candidate):
            name = candidate
            break
    if name is None:
        return

    state = load()  # reload in case state changed
    running = state["timers"][name]["started"] is not None
    actions = [
        ("Stop" if running else "Start"),
        "Make active",
        "Adjust time",
        "Reset to zero",
        "Rename",
        "Delete",
    ]
    action = rofi_pick(actions, name)
    if not action:
        return

    if action in ("Start", "Stop"):
        do_toggle(state, name)
    elif action == "Make active":
        do_switch(state, name)
    elif action == "Adjust time":
        open_adjust_tui(name)
    elif action == "Reset to zero":
        do_reset(state, name)
    elif action == "Rename":
        new = rofi_input(f"Rename '{name}' to:")
        if new:
            do_rename(state, name, new)
    elif action == "Delete":
        confirm = rofi_pick(["Cancel", f"Delete '{name}'"], "Confirm")
        if confirm and confirm != "Cancel":
            do_delete(state, name)


def main():
    action = sys.argv[1] if len(sys.argv) > 1 else "show"

    if action == "show":
        show()
    elif action == "toggle":
        state = load()
        name = clean_name(sys.argv[2]) if len(sys.argv) > 2 else None
        if not do_toggle(state, name):
            # No timer yet: ask for a name, create it and start it.
            new = rofi_input("New timer name:")
            if new:
                name = do_add(load(), new)
                do_toggle(load(), name)
    elif action == "start":
        state = load()
        name = clean_name(sys.argv[2]) if len(sys.argv) > 2 else state["active"]
        if name in state["timers"] and state["timers"][name]["started"] is None:
            do_toggle(state, name)
    elif action == "stop":
        state = load()
        name = clean_name(sys.argv[2]) if len(sys.argv) > 2 else state["active"]
        if name in state["timers"] and state["timers"][name]["started"] is not None:
            do_toggle(state, name)
    elif action == "switch":
        if len(sys.argv) > 2:
            do_switch(load(), clean_name(sys.argv[2]))
    elif action == "add":
        name = clean_name(" ".join(sys.argv[2:])) if len(sys.argv) > 2 else None
        if not name:
            name = rofi_input("New timer name:")
        if name:
            do_add(load(), name)
    elif action == "reset":
        state = load()
        if len(sys.argv) > 2 and clean_name(sys.argv[2]) == "--all":
            for key in list(state["timers"]):
                state["timers"][key] = {"elapsed": 0, "started": None}
            save(state)
        else:
            name = clean_name(sys.argv[2]) if len(sys.argv) > 2 else None
            do_reset(state, name)
    elif action == "delete":
        state = load()
        if len(sys.argv) > 2:
            do_delete(state, clean_name(sys.argv[2]))
        elif state["active"]:
            # From key: ask first, never delete on one press.
            confirm = rofi_pick(["Cancel", f"Delete '{state['active']}'"], "Confirm")
            if confirm and confirm != "Cancel":
                do_delete(load(), state["active"])
    elif action == "rename":
        state = load()
        if len(sys.argv) > 3:
            do_rename(state, clean_name(sys.argv[2]), clean_name(sys.argv[3]))
        elif state["active"]:
            # No names given: rename the active timer, ask for the new name.
            new = rofi_input(f"Rename '{state['active']}' to:")
            if new:
                do_rename(load(), state["active"], clean_name(new))
    elif action == "adjust":
        state = load()
        args = sys.argv[2:]
        if len(args) >= 2:
            apply_adjust_text(state, clean_name(args[0]), " ".join(args[1:]))
        elif len(args) == 1:
            probe = args[0].strip()
            if probe in state["timers"]:
                open_adjust_tui(probe)
            elif state["active"] in state["timers"]:
                apply_adjust_text(state, state["active"], probe)
        elif state["active"] in state["timers"]:
            open_adjust_tui(state["active"])
    elif action == "adjust-tui":
        state = load()
        name = clean_name(sys.argv[2]) if len(sys.argv) > 2 else state["active"]
        if name in state["timers"]:
            adjust_tui(name)
        else:
            print(f"unknown timer: {name}", file=sys.stderr)
            sys.exit(1)
    elif action == "list":
        state = load()
        now = time.time()
        for name, item in sorted(state["timers"].items()):
            print(f"{name}\t{fmt(total(item, now))}\t"
                  f"{'running' if item['started'] is not None else 'paused'}")
    elif action == "menu":
        menu()
    else:
        print(f"unknown action: {action}", file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()
