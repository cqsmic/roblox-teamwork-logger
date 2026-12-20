---
name: history
description: Rebuild past work hours on a Roblox game from this computer's Claude Code session logs, ready to paste into the Teamwork Logger window. Use when the user wants to count past work, or work done on another PC.
---

# Count past work from this computer

It only sees work done with Claude Code on this computer, under this computer login. Run it on every PC the user worked from.

1. Run `python "${CLAUDE_PLUGIN_ROOT}/scripts/worklog_history.py"` to list project folders. Pick the folders for this game;
   ask the user if it isn't clear which ones are. Never include folders of other projects.
2. Run it again with those folders and a PC name:
   `python "${CLAUDE_PLUGIN_ROOT}/scripts/worklog_history.py" --project "<part of the folder name>" --name "<PC name>"`
3. Report the days and hours it found, and the path of the text file it wrote.
4. Tell the user to open the Teamwork Logger window in Studio, signed in to the Roblox account they want the hours under, paste the
   text into **Paste history here**, and press **Import**. It then needs the project lead's approval.

Don't open the session logs yourself or quote from them: they can contain private text and keys. The script reads only
message times, message types and tool names. Don't change the text file: the hours have to match what the script found. Hours it can't see
(manual Studio work, Blender, other apps) go in "Add work done outside Studio".
