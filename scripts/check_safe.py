"""Look for keys and private details in this folder. Run it before every push:  python scripts/check_safe.py
Add your own words to look for (names, game ids) after the command; they aren't saved. Exit code 1 means it found something."""
import re, sys
from pathlib import Path

root = Path(__file__).resolve().parent.parent
PATTERNS = {
    "private key": r"-----BEGIN [A-Z ]*PRIVATE KEY",
    "Roblox cookie": r"_\|WARNING:-DO-NOT-SHARE",
    "API key or token": r"\b(sk-[A-Za-z0-9_-]{16,}|gh[pousr]_[A-Za-z0-9]{20,}|github_pat_\w{20,}|AKIA[0-9A-Z]{16}|AIza[\w-]{30,}|xox[abprs]-[\w-]{10,}|eyJ[\w-]{20,}\.[\w-]{20,})",
    "Discord webhook": r"discord(app)?\.com/api/webhooks/\d+",
    "key written in code": r"(?i)\b(api[_-]?key|secret|password|passwd|auth[_-]?token|cookie)\b[\"']?\s*[:=]\s*[\"'][^\"'\s]{8,}",
    "long random text": r"\b(?=[A-Za-z0-9+/]*\d)(?=[A-Za-z0-9+/]*[A-Z])(?=[A-Za-z0-9+/]*[a-z])[A-Za-z0-9+/]{40,}",
    "email address": r"\b[\w.+-]+@[\w-]+\.[A-Za-z]{2,}\b",
    "user folder path": r"(?i)([A-Z]:[\\/]+Users[\\/]+|/Users/|/home/)[\w.-]+",
    "Roblox id": r"(?<![\d.])\d{8,}(?![\d.])",
    "work history": r"worklog1 pc=[0-9a-f]+ name=[\w -]+; \d{4}-",
}
BAD_FILES = re.compile(r"(?i)^(\.env.*|.*\.(pem|key|pfx|p12|jsonl|rbxl|rbxlx|log)|.*(history|versions).*\.txt|credentials.*|\.roblox-teamwork-logger-id)$")
words = {f"your word '{w}'": "(?i)" + re.escape(w) for w in sys.argv[1:]}

found = checked = 0
for f in sorted(root.rglob("*")):
    if not f.is_file() or ".git" in f.relative_to(root).parts:
        continue
    checked += 1
    rel = f.relative_to(root)
    if BAD_FILES.match(f.name):
        print(f"{rel}: this kind of file shouldn't be shared"); found += 1
    for n, line in enumerate(f.read_text(encoding="utf-8", errors="replace").splitlines(), 1):
        for what, pat in {**PATTERNS, **words}.items():
            if re.search(pat, line):
                print(f"{rel}:{n}: {what}"); found += 1
# Automatic updates compare these two, so they have to match.
manifest = re.search(r'"version": "([\d.]+)"', (root / ".claude-plugin" / "plugin.json").read_text(encoding="utf-8"))
studio = re.search(r'local APP = "([\d.]+)"', (root / "studio" / "RobloxTeamworkLogger.lua").read_text(encoding="utf-8"))
if not manifest or not studio or manifest[1] != studio[1]:
    print("The version in plugin.json and APP in RobloxTeamworkLogger.lua are different"); found += 1
print(f"{checked} files checked, {found} problem(s) found")
sys.exit(1 if found else 0)
