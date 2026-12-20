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
presses **Turn on for this game** once. Everyone then presses **Start logging** on each PC they use. An open window shows
what teammates saved or approved within about a minute. The game needs
File > Experience Settings > Security > **Enable Studio Access to API Services**.

## Updates

When you install the plugin it asks whether to **update automatically** (on unless you turn it off; change it any time in the
plugin's settings in Claude Code). It checks about once a day, when Claude Code starts.

- **On:** the newest version is installed into Roblox Studio for you and loads the next time you restart Studio.
- **Off:** you are told when there is a new version, and `/roblox-teamwork-logger:setup` installs it.

The Teamwork Logger window also says so when someone on your team has a newer version, and marks devices that still run an
old one. Nothing is put into Studio until you have run the setup step once. Installed it before 1.4.0? Update once by hand:

```
/plugin marketplace update roblox-teamwork-logger
/plugin update roblox-teamwork-logger@roblox-teamwork-logger
/roblox-teamwork-logger:setup
```

Automatic updates mean new code from this repo runs in your Studio without you reading it first. Turn them off if you want to
check each version yourself.

## Past work

Live logging starts when you install it. Two steps rebuild what came before.

**1. Every saved version of the game, for the whole team.** With the game open in Studio, one person runs
`/roblox-teamwork-logger:versions`. It reads Roblox's own version history: when each version was saved and who was in the session, on any
PC. The project lead pastes the result into the Teamwork Logger window, and each person's part needs approval.

It shows when people worked, not what they changed. When several people were in the session, Roblox doesn't record who made the
change, so that time is listed separately and worth 0 points until your team agrees on a value.

**2. Claude Code sessions, per PC.** This adds the hours Claude worked for you. They all count as AI work, also
the time you spent writing to Claude, if it led to a change. Run `/roblox-teamwork-logger:history` on **each**
PC you used, then paste the text into the Teamwork Logger window. Time on two PCs at once counts once.

Do both steps for everyone before you compare shares. Someone with only saved versions will look like they did less.

Claude Code deletes old session logs (after 30 days by default) when it starts. On a PC you haven't used in a while, copy
the `.claude/projects` folder in your user folder somewhere safe **before** opening Claude Code, then point the script at
the copy with `--logs`.

Used two Roblox accounts? The project lead can link them so they count as one person.

## How work is valued

| 5-minute block | Points per hour |
|---|---|
| Hands-on | 10 |
| AI work, with or without you directing it, up to 8 hours a day | 3 |
| Only a saved version, alone in the session | 3 |
| Only a saved version, with others in the session | 0 |
| Studio just open | 0 |

These are starting values. Agree on your own as a team, and the project lead sets them in the window, the AI limit too.
Points measure time, not quality or how much the work earned.

## Keeping it fair

- **Nothing counts until the project lead approves it.** Logged time is approved week by week, added and imported work item
  by item. Time logged after an approval waits for a new one. The lead can also decline. The lead approves their own work
  too, and everyone sees that they did.
- **Only changes count as hands-on.** A block counts if you edited a script, or added, removed, moved or set something in the
  game during it. Clicks, key presses, selecting things and playtesting never count, so an autoclicker earns nothing.
  Switching the same setting back and forth doesn't count either. Real testing sessions can be added as extra work.
- **Time from older versions of the logger**, which counted clicks, is left out of hands-on.
- **AI work** earns points for 8 hours a day at most.
- **Days worth a second look are marked CHECK**, for everyone and with the reason: hours of AI with almost no changes by hand, the same
  kinds of things added and removed over and over, many hours with few changes, 4 hours without a 5-minute break, or more
  than 16 hours in a day.

A CHECK is a question, not proof: honest work can trigger one. No logger can tell whether a change was useful, so look at
what was made before you approve a week.

## Privacy and security

- No API keys, passwords, cookies or accounts. Nothing in this repo is secret, and it never asks for a secret.
- The Studio plugin makes no web requests. The versions step asks Roblox for the version history through Studio's built-in MCP
  server, with the access you gave Studio. It only reads.
- The log is saved in the game's own DataStore, readable by anyone who can edit the game.
- Records time blocks, number of edits, whether things were added and removed over and over, and names of scripts edited (kept
  60 days). It doesn't record code, messages, IP
  addresses or hardware details.
- Teammates in the same Studio session are added to the list by username so missing work shows up.
- The project lead can import the version history for everyone, including people who haven't pressed Start logging. Roblox already
  shows that history to everyone who can edit the game.
- Live logging doesn't start until the project lead turns it on and you press Start logging. Pause stops it at any time.
- The history script reads only message times and the names of the tools Claude used from your session logs, and checks its
  result before writing it.
- The update check asks Claude Code to fetch this repo from GitHub. It sends nothing about you or your game.

What it can't do: stop a teammate with edit access from changing the log with their own script. Only give edit access to
people you trust, and treat the log as evidence to discuss, not proof.

## Before you push a change

```
python scripts/check_safe.py
```
