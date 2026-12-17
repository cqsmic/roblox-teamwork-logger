"""Rebuild past work from Roblox's own version history of a place: every saved version, when, and who was in the session.

    python worklog_versions.py                      list the places open in Studio
    python worklog_versions.py --place <place ID>   write the text to import

Needs Roblox Studio open on this PC, signed in to an account that can edit the game. It asks through Studio's built-in
MCP server, so it needs no API key or password. It only reads: one list of open places, and the version history.
The result holds dates, user IDs, the letters s, t and ".", and numbers. It is checked before it is written.

Blocks are 5 minutes, in UTC:
  s = a version was saved while this person was the only one in the session
  t = a version was saved while others were in the session too (Roblox doesn't record who made the change)
"""
import argparse, collections, datetime as dt, itertools, json, os, queue, re, subprocess, sys, threading, time
from pathlib import Path

SLOTS = 288
OUT = Path.home() / "roblox-teamwork-logger-versions.txt"

ap = argparse.ArgumentParser(description="Rebuild past work from a Roblox place's version history.")
ap.add_argument("--place", type=int, help="place ID, from the list this prints without it")
args = ap.parse_args()

if sys.platform == "win32":
    home = Path(os.environ["LOCALAPPDATA"]) / "Roblox"
    server, cmd = home / "mcp.bat", ["cmd.exe", "/c", str(home / "mcp.bat")]
else:
    server = Path("/Applications/RobloxStudio.app/Contents/MacOS/StudioMCP")
    home, cmd = server.parent, [str(server)]
if not server.exists():
    sys.exit("Studio's MCP server isn't on this PC. Update Roblox Studio and open it once, then try again.")

proc = subprocess.Popen(cmd, cwd=home, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, encoding="utf-8")
lines, last_id = queue.Queue(), 0
threading.Thread(target=lambda: [lines.put(l) for l in proc.stdout], daemon=True).start()

def send(msg):
    proc.stdin.write(json.dumps({"jsonrpc": "2.0", **msg}) + "\n")
    proc.stdin.flush()

def ask(method, params, wait=60):
    global last_id
    last_id += 1
    send({"id": last_id, "method": method, "params": params})
    end = time.time() + wait
    while time.time() < end:
        try:
            d = json.loads(lines.get(timeout=max(0.1, end - time.time())))
        except (ValueError, queue.Empty):
            continue
        if d.get("id") == last_id:
            return d.get("result") or {}
    sys.exit("Studio didn't answer. Is it open?")

def tool(name, arguments):
    content = ask("tools/call", {"name": name, "arguments": arguments}).get("content") or [{}]
    return content[0].get("text", "")

def open_places():
    for _ in range(10):  # Studio needs a moment to connect
        try:
            found = json.loads(tool("list_roblox_studios", {})).get("studios", [])
        except ValueError:
            found = []
        if found:
            return found
        time.sleep(1)
    sys.exit("No open Studio found. Open the game in Roblox Studio, then try again.")

def history(studio, place):
    rows, cursor, tries = [], "", 0
    while True:
        text = tool("open_cloud_invoke", {
            "studio_id": studio, "method": "GET", "scopes": ["universe.place:read"],
            "endpoint": f"/place-version-history-api/v1/{place}/history?pageSize=100" + (f"&cursor={cursor}" if cursor else ""),
        })
        if "-> 200" not in text[:400]:
            tries += 1
            if tries < 4 and re.search(r"-> (429|5\d\d)", text[:400]):
                time.sleep(15)
                continue
            sys.exit("Roblox didn't give the version history. If it says a scope isn't granted, allow universe.place:read in "
                     "Studio's Assistant settings > MCP Permissions.\n" + text[:300])
        page, tries = json.loads(text[text.index("\n{"):]), 0
        rows += page["placeVersions"]
        if not page["hasMore"] or page["nextCursor"] == cursor:
            return rows
        cursor = page["nextCursor"]
        time.sleep(0.6)  # the limit is 120 requests a minute

try:
    ask("initialize", {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "roblox-teamwork-logger", "version": "1"}})
    send({"method": "notifications/initialized"})
    studios = open_places()
    if not args.place:
        print("Places open in Studio (pass the ID with --place):")
        for s in studios:
            print(f"  {s.get('placeId')}  {s.get('name')}")
        sys.exit()
    rows = history(studios[0]["id"], args.place)
finally:
    try:
        proc.stdin.close()  # the server stops when its input closes
        proc.wait(5)
    except (OSError, subprocess.TimeoutExpired):
        proc.kill()

RANK = {".": 0, "t": 1, "s": 2}
days = collections.defaultdict(lambda: collections.defaultdict(lambda: ["."] * SLOTS))
months, published, no_names = collections.defaultdict(collections.Counter), collections.Counter(), 0
for r in rows:
    who = sorted({int(u) for u in r.get("contributors") or []})
    if not who:
        no_names += 1
        continue
    saved = dt.datetime.fromisoformat(r["createdTime"][:19] + "+00:00")
    if r.get("isPublished"):
        published[int(r["createdBy"])] += 1
    # Studio autosaves about every 4 minutes while there are changes, so the work sits just before the save.
    t, ch = saved - dt.timedelta(minutes=2), "s" if len(who) == 1 else "t"
    i = (t.hour * 60 + t.minute) // 5
    for u in who:
        day = days[u][t.strftime("%Y-%m-%d")]
        if RANK[ch] > RANK[day[i]]:
            day[i] = ch
if not days:
    sys.exit("No saved versions with names found for that place.")

def rle(slots):
    return "".join(k + (str(n) if n > 1 else "") for k, n in ((k, len(list(g))) for k, g in itertools.groupby("".join(slots).rstrip("."))))

parts = [f"saves1 place={args.place}"]
for u in sorted(days):
    parts.append(f"u{u}")
    parts += [f"{d} {rle(days[u][d])}" for d in sorted(days[u])]
text = "; ".join(parts)
if not re.fullmatch(r"saves1 place=\d+(; u\d+(; \d{4}-\d\d-\d\d [.st0-9]+)+)+", text):
    sys.exit("Stopped: the result contained something other than IDs, dates and blocks. Nothing was written.")
OUT.write_text(text)

print(f"{len(rows)} saved versions, {min(r['createdTime'] for r in rows)[:10]} to {max(r['createdTime'] for r in rows)[:10]}"
      + (f" ({no_names} without names, skipped)" if no_names else ""))
for u in sorted(days):
    for d, slots in days[u].items():
        months[u][d[:7], "s"] += slots.count("s")
        months[u][d[:7], "t"] += slots.count("t")
    alone, shared = (sum(n for (m, c), n in months[u].items() if c == x) / 12 for x in "st")
    print(f"User {u}: {len(days[u])} days, saved alone {alone:.1f} h, saved together {shared:.1f} h, published {published[u]} updates")
    for m in sorted({m for m, _ in months[u]}):
        print(f"  {m}: alone {months[u][m, 's'] / 12:.1f} h, together {months[u][m, 't'] / 12:.1f} h")
print(f"Saved: {OUT}\nThe project lead pastes it into the Teamwork Logger window in Studio (Paste history here, then Import).")
