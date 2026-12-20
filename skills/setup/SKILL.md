---
name: setup
description: Install or update the Roblox Teamwork Logger plugin in Roblox Studio on this computer. Use when the user wants to set up, install or update the work log.
---

# Set up the Teamwork Logger in Roblox Studio

1. Say what it records before installing: 5-minute blocks (hands-on, AI, or just open; only real changes count as hands-on), number of edits, repeated adding and removing, and names of
   scripts edited, only in games where the project lead turned it on and only after the user presses Start logging.
2. Run `python "${CLAUDE_PLUGIN_ROOT}/scripts/install.py"` and show where it was copied.
3. Tell the user to restart Studio themselves. Never close Studio for them: a teammate or unsaved work may be in it.
4. Say that the plugin keeps itself up to date: "Update automatically" is on unless they turned it off at install. If they want to
   decide themselves, they switch it off in the plugin's settings in `/plugin`.
5. After the restart: open the game, click **Teamwork Logger** in the Plugins tab, then **Start logging**. The project lead
   first presses **Turn on for this game**.
6. If the window can't open the log, the project lead turns on File > Experience Settings > Security >
   Enable Studio Access to API Services.

Never ask for a password, API key, or cookie. The work log doesn't use any.
