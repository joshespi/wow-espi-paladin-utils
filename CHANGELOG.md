# Changelog

## 1.3.0

- Added: **NO AURA** warning, on by default. It shows when you're in combat with no Paladin aura on and no other warning is showing, and its sound plays once per fight. Turn it off with `/seal noaura`, or under Auras in the options panel.
- Added: optional pre-pull seal check, off by default (`/seal prepull`, or the options panel). In a dungeon or raid, targeting an enemy before the fight shows a yellow warning if your seal is missing or about to expire.
- Added: optional quieter seal warnings for healers, off by default (`/seal needtarget`, or the options panel). In combat, NO SEAL and SEAL EXPIRING show only while a living enemy is targeted.
- Added: `/seal test all` and a Preview all button show every warning in turn.
- Added: `/seal resetall` and a Reset all settings button put every setting back to its default, after asking first. Learned seal durations are kept.
- Changed: the options page is grouped under headings, and every control on it has a tooltip.
- Fixed: Seal of Command's extra damage no longer counts as casting the seal, so SEAL EXPIRING and NO SEAL show on time.

## 1.2.3

- Fixed: disabling the addon now also turns off the Judgement shout and the Divine Intervention announce.
- Fixed: the Divine Intervention announce and the aura watch party message go to instance chat in a battleground or other instance group, where raid and party chat can fail.
- Fixed: seal tracking checks again when your buffs are briefly unreadable out of combat. If it had lost track of your seal, seal warnings stay paused until it can read your buffs or sees a seal cast.
- Fixed: a cast hidden from addons outside combat now triggers a fresh seal check instead of being ignored.
- Fixed: switching your own aura restarts the short wait before the "may be doubled" warning.
- Fixed: the Holy Shock macro skips dead enemies under your mouse. Click Update on the Macros page to get it.
- Changed: aura watch no longer reads party buffs when there is no other Paladin in your party.
- Changed: the main options page scrolls, so everything fits.

## 1.2.2

- Fixed: a delayed group message is no longer sent while the other Paladin's aura isn't showing, so it can't claim a doubled aura that may be gone.
- Changed: aura watch stops rechecking an out-of-range Paladin once there is nothing left to warn or announce about them.

## 1.2.1

- Fixed: aura watch no longer warns about a Paladin who is too far away for your auras to overlap. It warns once you're back in range if you're still on the same aura.
- Fixed: aura watch checks again when auras are briefly unreadable out of combat, instead of missing a doubled aura.
- Fixed: a delayed group message could name the wrong aura if you had just switched.

## 1.2.0

- Added: aura watch, on by default (`/seal auras`, or the options panel). Warns you when another Paladin in your party runs the same aura you do (chat line, soft sound and center-screen text, all just for you), and suggests free auras. Also warns locally when a Paladin's aura isn't showing and may be doubled. Out of combat only; in a raid it only looks at your own subgroup.
- Added: optional "Also tell the group" for aura watch (`/seal auras announce <self|party|say>`), Only me by default. Sends one short message per doubled pair, at most once per 30s; Say works only inside an instance.
- Added: `/seal auras list` shows each Paladin in your party and their aura. `/seal status` shows the aura watch state.

## 1.1.2

- Fixed: "SealCheck has been blocked from an action" popup on login and `/reload`. The addon no longer touches the combat log unless the Judgement shout or Divine Intervention announce is turned on, and then only once loading has finished.

## 1.1.1

- Added: optional Divine Intervention announce, off by default (`/seal di`, or the options panel). Posts to raid chat in a raid or party chat in a party, naming the target.
- Fixed: "SealCheck has been blocked from an action" popup and Lua errors when buffs stayed hidden after combat. The addon now waits for them instead of reading them too early.

## 1.1.0

- Added: optional "BIG DAM JUDGE!" shout when your Judgement crits, off by default (`/seal judge`, or the options panel). Uses `/say` in dungeons and raids and an emote in the open world, where addons can't `/say` on their own. `/seal judgecd <sec>` sets the minimum time between shouts (default 60s).
- Added: ready-made Paladin macros on a new Macros options page, or `/seal macros`, `/seal macro list` and `/seal macro create <key>`. Heals, Cleanse and Blessings cast on your mouseover, then your target, then yourself (Blessing of Sacrifice skips yourself); Holy Shock, Judgement and Hammer of Justice are included too. Macros are named `EPU ...`, made per character by default, and the addon always asks before replacing one.

## 1.0.8

- Added: `/seal alertsound <name>` and `/seal softsound <name>` to pick sounds from chat (no name lists the choices).
- Added: seals are recognized on non-English clients (detection uses the client's own seal names, with the English "Seal of ..." match as a fallback).
- Changed: the download zip no longer includes the internal `docs` folder.
- Fixed: seal warnings could stop showing for the rest of a fight after a reload or a hidden cast mid-combat; casting a seal now brings them back.

## 1.0.7

- Added: Venmo and GitHub Sponsors donation links (`/seal donate` and the options panel).
- Changed: options panel links are now one compact row each under a "Feedback and donations" heading.
- Changed: `/seal help` lists `/seal discord` and `/seal donate` instead of printing the links.

## 1.0.6

- Changed: the soft cue sound no longer uses the whisper sound; now a map ping.
- Added: sound dropdowns in the options panel to pick the alert and soft sounds (selecting one previews it).

## 1.0.5

- Added: soft one-shot sound for the expiring, no auto attack, too far and facing warnings (`/seal sound2`, or the options panel).
- Added: short debounce on the NO AUTO ATTACK warning so it doesn't flash when swings toggle on.
- Added: `/seal discord` and `/seal donate`, plus copyable feedback and donation links in the options panel.
- Added: addon version shown in the options panel and `/seal status`.

## 1.0.4

- Changed: addon renamed to Espi Paladin Utils (display name only; settings and `/seal` commands are unchanged).

## 1.0.3

- Added: orange "TOO FAR" / "FACE TARGET" warning when auto attack is on but your swings can't land (out of melee range or facing the wrong way). Shares the `/seal attack` toggle.

## 1.0.2

- Added: orange "NO AUTO ATTACK" warning when you're in combat with an attackable, engaged target but aren't auto-attacking. Silent; toggle with `/seal attack` or the options panel.

## 1.0.1

- Removed: Judgement no longer clears the tracked seal (on Forever it doesn't consume your seal), fixing a false NO SEAL after judging.

## 1.0.0

Initial release.

- In-combat "NO SEAL" warning for Paladins, with an optional sound alert.
- Icon shows your last-used Seal and remembers it between sessions.
- Casting Judgement clears the tracked seal, so NO SEAL fires right after you judge.
- "SEAL EXPIRING" cue with a countdown when a seal is about to drop (default 5s, configurable, 0 = off).
- Optional repeating warning sound while unsealed.
- Combat-start grace period (default 1s) so the alert doesn't flash while you cast your opening seal.
- Reloading mid-fight doesn't trigger a false NO SEAL; warnings pause until that fight ends.
- Optional hiding while mounted or in a vehicle.
- Draggable icon; warning text scales with icon size. Unlocked mode shows a green "DRAG ME" frame so it can't be mistaken for an alert.
- Options panel (`/seal config`) and slash commands (`warn`, `repeat`, `grace`, `mounted`, `vehicle`, `config`, and more). Every change is confirmed in chat.
