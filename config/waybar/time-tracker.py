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
