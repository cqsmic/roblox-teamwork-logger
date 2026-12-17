# Roblox Teamwork Logger

Logs who worked on a Roblox game, per account and device, and turns it into shares you can use to split revenue.
It is a Claude Code plugin that installs a Roblox Studio plugin.

## Install

You need Python 3 and Roblox Studio. In Claude Code:

```
/plugin marketplace add cqsmic/roblox-teamwork-logger
/plugin install roblox-teamwork-logger@roblox-teamwork-logger
```

Then run `/roblox-teamwork-logger:setup` and restart Studio. Without Claude Code: put `studio/RobloxTeamworkLogger.lua` in your Studio
plugins folder (Plugins tab > Plugins Folder) and restart Studio.

In Studio, open the game and click **Teamwork Logger** in the Plugins tab. The project lead (the owner of the game or its group)
presses **Turn on for this game** once. Everyone then presses **Start logging** on each PC they use. The game needs
File > Experience Settings > Security > **Enable Studio Access to API Services**.

## Past work and other PCs

Live logging starts when you install it. For earlier work done with Claude Code, run `/roblox-teamwork-logger:history` on **each**
PC you used, then paste the text into the Teamwork Logger window. Time on two PCs at once counts once.

Claude Code deletes old session logs (after 30 days by default) when it starts. On a PC you haven't used in a while, copy
the `.claude/projects` folder in your user folder somewhere safe **before** opening Claude Code, then point the script at
the copy with `--logs`.

Used two Roblox accounts? The project lead can link them so they count as one person.

## How work is valued

| 5-minute block | Points per hour |
|---|---|
| Hands-on | 10 |
| AI working on its own | 3 |
| Studio just open | 0 |

These are starting values. Agree on your own as a team, and the project lead sets them in the window. Points measure time,
not quality or how much the work earned. Added and imported work needs approval from someone else; the project lead can
approve their own, and the window shows that they did.

## Privacy and security

- No API keys, passwords, cookies or accounts. Nothing in this repo is secret, and it never asks for a secret.
- No web requests. The log is saved in the game's own DataStore, readable by anyone who can edit the game.
- Records time blocks, number of edits, and names of scripts edited (kept 60 days). It doesn't record code, messages, IP
  addresses or hardware details.
- Teammates in the same Studio session are added to the list by username so missing work shows up. No times are kept for
  anyone who hasn't pressed Start logging.
- None of your work is recorded until the project lead turns it on and you press Start logging. Pause stops it at any time.
- The history script reads only message times from your session logs, and checks its result before writing it.

What it can't do: stop a teammate with edit access from changing the log with their own script. Only give edit access to
people you trust, and treat the log as evidence to discuss, not proof.

## Before you push a change

```
python scripts/check_safe.py
```
