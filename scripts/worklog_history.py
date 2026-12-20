"""Rebuild past work hours from this computer's Claude Code session logs.

    python worklog_history.py                                        list project folders
    python worklog_history.py --project my-game --name "Home PC"     write the text to import

Session logs can contain private text and keys, so this reads only the time and type of each message, and
the names of the tools Claude used, not what it did with them. The result holds
dates, the letters h, a and ".", numbers, a random PC id and the name you type. It is checked before it is written.
No web requests.

Blocks are 5 minutes, in UTC:
  h = hands-on: a person sent a message in that block or the next one, and Claude then changed a file, the game or a model.
      Messages that led to no change don't count.
  a = AI working
"""
import argparse, collections, datetime as dt, itertools, json, os, re, secrets, sys
from pathlib import Path

SLOTS = 288
HOME = Path.home()
OUT = HOME / "roblox-teamwork-logger-history.txt"
ID_FILE = HOME / ".roblox-teamwork-logger-id"

ap = argparse.ArgumentParser(description="Rebuild past work hours from Claude Code session logs.")
ap.add_argument("--project", action="append", help="part of a project folder name; repeat it for several folders")
ap.add_argument("--name", default="Imported PC", help="a name for this PC, shown to your team")
ap.add_argument("--logs", help="projects folder to read, for example a backup copy")
args = ap.parse_args()

root = Path(args.logs) if args.logs else Path(os.environ.get("CLAUDE_CONFIG_DIR") or HOME / ".claude") / "projects"
if not root.is_dir():
    sys.exit(f"No Claude Code logs here: {root}")
folders = sorted(p for p in root.iterdir() if p.is_dir())
if not args.project:
    print("Project folders on this PC (pass part of a name with --project):")
    for p in folders:
        print(f"  {p.name}  ({sum(1 for _ in p.glob('*.jsonl'))} sessions)")
    sys.exit()
chosen = [p for p in folders if any(w.lower() in p.name.lower() for w in args.project)]
if not chosen:
    sys.exit("No project folder matches. Run it without --project to see the names.")

days = collections.defaultdict(lambda: ["."] * SLOTS)

def mark(t, ch):
    day = days[t.strftime("%Y-%m-%d")]
    i = (t.hour * 60 + t.minute) // 5
    if ch == "h" or day[i] == ".":
        day[i] = ch

# Tools that change something. Shell commands are left out: their name doesn't say whether they changed anything.
CHANGES = re.compile(r"^(Write|Edit|MultiEdit|NotebookEdit)$|multi_edit|execute_luau|insert_asset|generate_|upload|store_image|execute_blender")

def changed(d):
    content = (d.get("message") or {}).get("content")
    return any(isinstance(b, dict) and b.get("type") == "tool_use" and CHANGES.search(str(b.get("name"))) for b in (content if isinstance(content, list) else []))

def by_person(d):
    """True only for messages marked as sent by a person, not tool results, notices or other sessions."""
    if d.get("type") != "user" or d.get("isMeta") or d.get("isSidechain"):
        return False
    o = d.get("origin")
    return (o.get("kind") if isinstance(o, dict) else o) == "human"

sessions = collections.defaultdict(list)
for folder in chosen:
    for f in folder.rglob("*.jsonl"):
        with open(f, encoding="utf-8", errors="ignore") as lines:
            for line in lines:
                try:
                    d = json.loads(line)
                    if not isinstance(d, dict) or d.get("type") not in ("user", "assistant"):
                        continue
                    t = dt.datetime.fromisoformat(d["timestamp"].replace("Z", "+00:00")).astimezone(dt.timezone.utc)
                except (ValueError, KeyError, AttributeError, TypeError):
                    continue
                events = sessions[d.get("sessionId") or f.stem]
                if d["type"] == "assistant":
                    mark(t, "a")
                    if changed(d):
                        events.append((t, "change"))
                elif "subagents" not in f.parts and by_person(d):
                    events.append((t, "message"))

for events in sessions.values():
    asked = None
    for t, what in sorted(events):
        if what == "message":
            asked = t
        elif asked:
            mark(asked, "h")
            mark(asked - dt.timedelta(minutes=5), "h")
            asked = None

if not days:
    sys.exit("No dated messages in those folders.")

if not ID_FILE.exists():
    ID_FILE.write_text(secrets.token_hex(4))
pc = re.sub(r"[^0-9a-f]", "", ID_FILE.read_text())[:8] or "0"
name = re.sub(r"[^A-Za-z0-9 _-]", "", args.name).strip()[:30] or "Imported PC"

def rle(slots):
    return "".join(k + (str(n) if n > 1 else "") for k, n in ((k, len(list(g))) for k, g in itertools.groupby("".join(slots).rstrip("."))))

text = f"worklog1 pc={pc} name={name}; " + "; ".join(f"{d} {rle(days[d])}" for d in sorted(days))
if not re.fullmatch(r"worklog1 pc=[0-9a-f]+ name=[A-Za-z0-9 _-]+(; \d{4}-\d\d-\d\d [.ah0-9]+)+", text):
    sys.exit("Stopped: the result contained something other than dates and blocks. Nothing was written.")
OUT.write_text(text)

tot = collections.Counter(c for s in days.values() for c in s)
print("Folders read: " + ", ".join(p.name for p in chosen))
print(f"{len(days)} days, {min(days)} to {max(days)}: hands-on {tot['h'] / 12:.1f} h, AI {tot['a'] / 12:.1f} h")
print(f"Saved: {OUT}\nPaste it into the Teamwork Logger window in Studio (Paste history here, then Import).")
