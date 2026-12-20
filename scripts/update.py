"""Keep the Teamwork Logger up to date. Runs in the background when Claude Code starts.

It does nothing until you have installed the logger in Studio with the setup step. About once a day it asks Claude Code to
fetch this plugin's newest version from its GitHub page. With "Update automatically" on, it also installs that version and
copies it into Studio's plugins folder. With it off, it only tells you. It never closes Studio and sends nothing about you.
"""
import json, os, shutil, subprocess, sys, time
from pathlib import Path

import install

NAME = "roblox-teamwork-logger"
ROOT = Path(__file__).resolve().parent.parent
AUTO = os.environ.get("CLAUDE_PLUGIN_OPTION_AUTO_UPDATE", "true").strip().lower() not in ("false", "0", "no", "off")
EVERY = 20 * 3600

def claude(*args):
    exe = os.environ.get("CLAUDE_CODE_EXECPATH") or shutil.which("claude")
    if not exe:
        return None
    try:
        r = subprocess.run([exe, "plugin", *args], capture_output=True, text=True, encoding="utf-8", errors="ignore", timeout=100, stdin=subprocess.DEVNULL)
    except (OSError, subprocess.TimeoutExpired):
        return None
    return r.stdout if r.returncode == 0 else None

def stamp():
    return Path(os.environ.get("CLAUDE_PLUGIN_DATA") or Path.home() / ".claude" / "plugins" / "data" / NAME) / "checked"

def due():
    try:
        return time.time() - stamp().stat().st_mtime >= EVERY
    except OSError:
        return True

def done():
    """Only called after a finished check, so one that was cut off or had no internet is tried again at the next start."""
    stamp().parent.mkdir(parents=True, exist_ok=True)
    stamp().write_text("")

def installed():
    """Where Claude Code keeps the version of this plugin it will load next."""
    try:
        for p in json.loads(claude("list", "--json") or "[]"):
            if p.get("id") == f"{NAME}@{NAME}":
                return Path(p["installPath"])
    except (ValueError, KeyError, AttributeError, TypeError):
        pass
    return None

def newest_listed():
    home = Path(os.environ.get("CLAUDE_CONFIG_DIR") or Path.home() / ".claude")
    return home / "plugins" / "marketplaces" / NAME / "studio" / install.FILE

def main():
    roblox = install.roblox_folder()
    dest = roblox and roblox / "Plugins" / install.FILE
    if not dest or not dest.is_file():
        return None
    best = install.SOURCE
    if due() and claude("marketplace", "update", NAME) is not None:
        if AUTO:
            claude("update", f"{NAME}@{NAME}")
            root = installed()
            found = root and root / "studio" / install.FILE
        else:
            found = newest_listed()
        done()
        if found and found.is_file() and install.version(found) > install.version(best):
            best = found
    new = install.version(best)
    if new <= install.version(dest):
        return None
    text = ".".join(map(str, new))
    if not AUTO:
        return f"Roblox Teamwork Logger {text} is available. Tell the user, and that /{NAME}:setup updates it."
    install.copy(best, dest)
    return f"Roblox Teamwork Logger was updated to {text} in Roblox Studio. Tell the user it loads the next time they restart Studio."

if __name__ == "__main__":
    try:
        note = main()
    except OSError:
        note = None  # try again next time
    if note:
        print(json.dumps({"hookSpecificOutput": {"hookEventName": "SessionStart", "additionalContext": note}, "systemMessage": note.split(" Tell the user")[0]}))
