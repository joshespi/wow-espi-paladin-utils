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
- Soft one-shot sound for the non-seal warnings (separately toggleable)
- Pick the alert sound and the soft sound from dropdowns in the options panel (selecting one previews it)
- Combat-start grace period so it doesn't nag while you cast your opening seal
- Optional hiding while mounted or in a vehicle
- Optional, off by default: say **"BIG DAM JUDGE!"** when your Judgement crits (`/say` in dungeons and raids, an emote in the open world), at most once per cooldown (default 60s)
- Optional, off by default: announce **Divine Intervention** to your group when you cast it, naming the target (raid chat in a raid, party chat in a party, nothing when solo)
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
| `toggle` | Enable / disable the addon |
| `sound` | Toggle the warning sound |
| `sound2` | Toggle the soft sound for expiring / auto attack / range / facing warnings |
| `alertsound <name>` | Pick the NO SEAL alert sound (no name lists the choices) |
| `softsound <name>` | Pick the soft sound for the other warnings (no name lists the choices) |
| `attack` | Toggle the "NO AUTO ATTACK" and "TOO FAR" / "FACE TARGET" warnings |
| `mounted` / `vehicle` | Toggle hiding while mounted / in a vehicle |
| `judge` | Toggle the "BIG DAM JUDGE!" shout on Judgement crits |
| `judgecd <0-300>` | Minimum seconds between judge shouts (0 = every crit) |
| `di` | Toggle the Divine Intervention group announce |
| `macros` | Open the Macros options page |
| `macro list` | List the ready-made macros, and whether each is learned and created |
| `macro create <key>` | Create one (asks before replacing one that already exists) |
| `size <16-256>` | Icon size in pixels |
| `warn <sec>` | Expiring-warning time (0 = off) |
| `repeat <sec>` | Repeat the sound every N seconds (0 = off) |
| `grace <sec>` | Delay after combat starts before alerting |
| `reset` | Reset position and size |
| `status` | Show tracked seal state and learned durations |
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
- If your own spell cast is hidden from addons during a fight, or you `/reload` mid-fight, warnings are paused until your next seal cast.

## License
MIT
