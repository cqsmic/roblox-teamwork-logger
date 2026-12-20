---
name: versions
description: Rebuild the whole team's past work on a Roblox game from Roblox's own version history (who was in each saved version, and when), ready to paste into the Teamwork Logger window. Use when the user wants to look back at past versions, or to see who worked on the game before the logger was installed.
---

# Look back through every saved version of the game

It covers everyone on the team, on any PC, back to the first saved version that has names. Only one person needs to run it, with the game
open in Roblox Studio.

1. Run `python "${CLAUDE_PLUGIN_ROOT}/scripts/worklog_versions.py"` to list the open places. Ask which one if it isn't clear.
2. Run it again with that place: `python "${CLAUDE_PLUGIN_ROOT}/scripts/worklog_versions.py" --place <place ID>`
3. Report days and hours per person, and the path of the text file it wrote.
4. Tell the project lead to open the Teamwork Logger window in Studio, paste the text into **Paste history here**, and press
   **Import**. Only the project lead can import it. Each person's part then needs the lead's approval.

If Roblox refuses, the user allows `universe.place:read` themselves in Studio's Assistant settings > MCP Permissions.

Always say what this can't show:
- It shows when someone was working and whether they were alone. It doesn't show what they changed.
- "Saved together" means others were in the session. Roblox doesn't record which of them made the change, so it is worth 0 points
  until the team agrees on a value. Don't guess who did it.
- It can't tell hands-on work from AI work. Someone with imported Claude Code history will look far ahead of someone with only
  saved versions, so don't compare shares until each person has run the history step on their own PCs.
- Work outside Studio doesn't appear. Work in another place needs that place's ID.

Don't change the text file.
