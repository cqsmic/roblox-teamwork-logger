"""Copy the Teamwork Logger into this computer's Roblox Studio plugins folder. No downloads, no web requests."""
import os, shutil, sys
from pathlib import Path

src = Path(__file__).resolve().parent.parent / "studio" / "RobloxTeamworkLogger.lua"
if sys.platform == "win32":
    roblox = Path(os.environ["LOCALAPPDATA"]) / "Roblox"
elif sys.platform == "darwin":
    roblox = Path.home() / "Documents" / "Roblox"
else:
    sys.exit("Roblox Studio runs on Windows and Mac only.")
if not roblox.is_dir():
    sys.exit(f"Roblox Studio isn't set up here: {roblox} doesn't exist. Install Studio and open it once.")
dest = roblox / "Plugins"
dest.mkdir(exist_ok=True)
shutil.copyfile(src, dest / src.name)
print(f"Installed: {dest / src.name}\nRestart Roblox Studio to load it.")
