"""Copy the Teamwork Logger into this computer's Roblox Studio plugins folder. No downloads, no web requests."""
import os, re, shutil, sys
from pathlib import Path

FILE = "RobloxTeamworkLogger.lua"
SOURCE = Path(__file__).resolve().parent.parent / "studio" / FILE

def roblox_folder():
    if sys.platform == "win32":
        return Path(os.environ["LOCALAPPDATA"]) / "Roblox"
    if sys.platform == "darwin":
        return Path.home() / "Documents" / "Roblox"
    return None

def version(path):
    """The version written in a copy of the Studio plugin, as numbers. Copies from before 1.4.0 don't have one."""
    m = re.search(r'local APP = "(\d+)\.(\d+)\.(\d+)"', path.read_text(encoding="utf-8", errors="ignore"))
    return tuple(map(int, m.groups())) if m else (0, 0, 0)

def copy(source, dest):
    part = dest.with_suffix(".part")  # so Studio never sees half a file
    shutil.copyfile(source, part)
    os.replace(part, dest)

if __name__ == "__main__":
    roblox = roblox_folder()
    if not roblox:
        sys.exit("Roblox Studio runs on Windows and Mac only.")
    if not roblox.is_dir():
        sys.exit(f"Roblox Studio isn't set up here: {roblox} doesn't exist. Install Studio and open it once.")
    dest = roblox / "Plugins" / FILE
    dest.parent.mkdir(exist_ok=True)
    copy(SOURCE, dest)
    print(f"Installed: {dest}\nRestart Roblox Studio to load it.")
