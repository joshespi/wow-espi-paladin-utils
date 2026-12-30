# Espi Paladin Utils

Espi Paladin Utils is a lightweight Paladin addon that warns you when you're in combat with **no Seal active**.

Buffs are hidden ("secret") in combat, so it tracks your seal by watching your own seal casts and the seal duration it learned out of combat. Nothing to configure to get started.

Download it from [CurseForge](https://www.curseforge.com/projects/1793360).

## Features
- Pulsing **NO SEAL** alert with sound when you're in combat without a seal
- Icon shows your actual last-used Seal
- **SEAL EXPIRING** cue with countdown (default 5s before it drops)
- Optional repeating sound while unsealed
- **NO AUTO ATTACK** warning when you're in combat but not auto-attacking
- **TOO FAR** / **FACE TARGET** warning when auto attack is on but your swings can't land
- Soft one-shot sound for every warning except the in-combat NO SEAL (separately toggleable)
- Pick the alert sound and the soft sound from dropdowns in the options panel (selecting one previews it)
- Optional, off by default: only warn about seals when an enemy is targeted, so healers aren't nagged all fight
- Optional, off by default: a yellow **NO SEAL** or **SEAL EXPIRING** warning before the pull, when you target an enemy in a dungeon or raid
- Combat-start grace period so it doesn't nag while you cast your opening seal
- Optional hiding while mounted or in a vehicle
- Optional, off by default: say **"BIG DAM JUDGE!"** when your Judgement crits (`/say` in dungeons and raids, an emote in the open world), at most once per cooldown (default 60s)
- Optional, off by default: announce **Divine Intervention** to your group when you cast it, naming the target (instance chat in a battleground, raid chat in a raid, party chat in a party, nothing when solo)
- **NO AURA** warning, on by default: shows when you're in combat with no Paladin aura on, if no other warning is showing. Its sound plays once per fight
- **Aura watch**, on by default: warns you (chat line, soft sound and `DOUBLE AURA` text, all just for you) when another Paladin in your party runs the same aura you do, since same-name auras don't stack. It suggests free auras, and also catches the case where the duplicate is hidden. Out of combat only. Different raid subgroups don't count
- Optional, off by default: also tell your group about a doubled aura (party chat or `/say` in an instance), at most once per pair and once per 30s
- One-click Paladin macros (heals, Cleanse, Blessings, Holy Shock, Judgement, Hammer of Justice). Heals, Cleanse and Blessings cast on your mouseover, then your target, then yourself (Blessing of Sacrifice skips yourself). Spell names match your client's language. Create them from the Macros options page or `/seal macro create <key>`
- Draggable, resizable icon; options panel via `/seal config`
- Does nothing on non-Paladin characters

## Commands
`/seal` or `/sealcheck`

| Command | Effect |
|---|---|
| `config` | Open the options panel |
| `unlock` / `lock` | Move the icon |
| `test` | Preview the alert for 3 seconds |
| `test all` | Preview every warning in turn, 3 seconds each (not in combat) |
| `toggle` | Enable / disable the addon, including the shout, the announce and aura watch |
| `sound` | Toggle the warning sound |
| `sound2` | Toggle the soft sound for every warning except the in-combat NO SEAL |
| `alertsound <name>` | Pick the NO SEAL alert sound (no name lists the choices) |
| `softsound <name>` | Pick the soft sound for the other warnings (no name lists the choices) |
| `attack` | Toggle the "NO AUTO ATTACK" and "TOO FAR" / "FACE TARGET" warnings |
| `needtarget` | Toggle warning about seals only when an enemy is targeted |
| `prepull` | Toggle the seal warning before the pull (dungeons and raids) |
| `mounted` / `vehicle` | Toggle hiding while mounted / in a vehicle |
| `judge` | Toggle the "BIG DAM JUDGE!" shout on Judgement crits |
| `judgecd <0-300>` | Minimum seconds between judge shouts (0 = every crit) |
| `di` | Toggle the Divine Intervention group announce |
| `noaura` | Toggle the "NO AURA" warning |
| `auras` | Toggle the doubled-aura warning |
| `auras announce <self\|party\|say>` | Also tell your group about a doubled aura (`self` = only you) |
| `auras list` | List the Paladins in your party and the aura each runs |
| `macros` | Open the Macros options page |
| `macro list` | List the ready-made macros, and whether each is learned and created |
| `macro create <key>` | Create one (asks before replacing one that already exists) |
| `size <16-256>` | Icon size in pixels |
| `warn <sec>` | Expiring-warning time (0 = off) |
| `repeat <sec>` | Repeat the sound every N seconds (0 = off) |
| `grace <sec>` | Delay after combat starts before alerting |
| `reset` | Reset position and size |
| `resetall` | Reset all settings to their defaults (asks first, keeps learned seal durations) |
| `status` | Show version, on/off state, tracked seal state, judge shout, Divine Intervention and aura watch state, and learned durations |
| `discord` | Print the Discord and GitHub issues links |
| `donate` | Print the Bitcoin address and the Venmo and GitHub Sponsors links |

## Spec

Intended behavior is written up in [docs/SPEC.md](docs/SPEC.md).

## Feedback
Request a feature or report a bug on [Discord](https://discord.gg/6QXzmaSjW) or through [GitHub Issues](https://github.com/joshespi/espi-paladin-utils/issues).

## Support
Donations are optional and appreciated.

- Bitcoin (BTC) address `bc1q3742790fs0xe93nlcj3e4ta5m0fenykkt5euqq`
- [Venmo](https://venmo.com/u/Josh-Espinoza-18)
- [GitHub Sponsors](https://github.com/sponsors/joshespi)

## Installation
Install from [CurseForge](https://www.curseforge.com/projects/1793360), or extract the `SealCheck` folder into your `Interface/AddOns` directory.

## Known limitations
- In combat the addon can't read your buffs, so it estimates seal time from your casts. If a seal is dispelled mid-fight, SealCheck won't know until combat ends.
- If your own spell cast is hidden from addons during a fight, or you `/reload` mid-fight, seal warnings are paused until your next seal cast or until your buffs can be read again after combat. Auto attack warnings keep working.
- Aura watch can't read buffs in combat either, so a doubled aura that starts mid-fight is noticed after combat ends.
- A hidden doubled aura is only guessed at, so a nearby Paladin with no aura turned on also gets the "may be doubled" warning. With three Paladins in one party you can get that warning even while running a different aura.

## License
MIT
