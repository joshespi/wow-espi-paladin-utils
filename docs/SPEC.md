# Espi Paladin Utils — Specification

This document describes the intended behavior of the addon (internally named **SealCheck**: folder `SealCheck`, saved variable `SealCheckDB`, slash command `/seal`). Reviews should check changes against it. It covers user-facing behavior, settings, and commands. It deliberately does not cover internal function structure or layout pixel values.

## 1. Purpose and scope

Espi Paladin Utils is a small Paladin-only addon. Its main job is to warn the player, in combat, when no Seal is active. Alongside that it warns about missing or failing auto attacks, can optionally shout on Judgement crits, can optionally announce Divine Intervention to the group, warns when another Paladin in your party runs the same aura as you (section 6c), and can create a set of default smart-cast macros on request (section 9).

### Supported client

- The only supported client is **WoW Forever**, the client matching `## Interface: 16001` in `SealCheck.toc`.
- Other Classic flavors (Era, Hardcore, Season of Discovery, Anniversary) are **out of scope**. Nothing is promised there, and no code should be added only to support them.

### Out of scope

- Classes other than Paladin. On any other class the addon does nothing (nothing shown, no events beyond the login class check, no panel, no slash behavior beyond the message "paladin only").
- Buffs and auras other than Seals and Paladin auras. Paladin auras of other players are tracked only by aura watch (section 6c).
- Tracking other players' seals, or raid-wide seal tracking.
- Aura tracking outside your own party (other raid subgroups).
- Donation and feedback links are non-functional content (see section 7). The URLs themselves are not part of this spec.

## 2. Constraints

- **Client API only as available on the target client.** Older API variants are not supported. The only fallbacks to old globals are for `GetAddOnMetadata`, `SendChatMessage` and `IsCurrentSpell`.
- **No hidden buff reads in combat.** In combat, buffs and many event values are "secret". The addon must never read player auras in combat, and must treat any secret value as unusable (skip it, never error on it). Aura scanning happens only out of combat. This includes aura watch (section 6c), which never reads auras in combat.
- **Low CPU.** The per-tick work (`OnTick` / `Update`) must stay cheap. The ticker runs at most every 0.2 s and only while in combat or during a test preview. The combat log is registered only while the addon is enabled and the judge shout or the Divine Intervention announce is on (on their own shared frame), so it costs nothing when both are off and never triggers a warning-frame update. The addon registers or unregisters it only when that state actually changes, because the client can block the call at login; with both options off it never touches the combat log at all.
- **Paladin only.** The class check happens at login. All state and events are set up only for Paladins.
- **Macros are never touched in combat** and never created automatically (section 9).

## 3. Inputs

| Input | Used for |
|---|---|
| Player's own `UNIT_SPELLCAST_SUCCEEDED` | Detecting seal casts, which set the estimated seal expiry. |
| Out-of-combat aura scan (`UNIT_AURA`, combat end, entering world) | Learning the real active seal, its expiry, its icon, and its duration. |
| `PLAYER_REGEN_DISABLED` / `PLAYER_REGEN_ENABLED` | Combat start and end. |
| `PLAYER_ENTER_COMBAT` / `PLAYER_LEAVE_COMBAT` | Auto attack on / off. Auto attack state is also read from the client on entering the world. |
| `PLAYER_TARGET_CHANGED` | Clears any range or facing warning. |
| `UI_ERROR_MESSAGE` | The client's "You are too far away!" and "You are facing the wrong way!" swing errors. |
| `COMBAT_LOG_EVENT_UNFILTERED` | The player's own Judgement damage crits, for the optional shout, and the player's own Divine Intervention casts, for the optional announce. |
| `PLAYER_DEAD` | Forgets the tracked seal. |
| `GROUP_ROSTER_UPDATE`, `UNIT_AURA` (player, `party1`–`party4`), `UPDATE_SHAPESHIFT_FORM`, `PLAYER_REGEN_ENABLED` | Aura watch only (section 6c): triggers a debounced out-of-combat scan. `GROUP_ROSTER_UPDATE` is registered while `auraWatch` and the addon are on (so joining a group is noticed); the others only while the player is also in a group. |
| `UPDATE_MACROS` | Refreshes the Macros options page (only while it is shown), so Create/Update labels stay right when macros change elsewhere. |
| Mount and vehicle state, target state | Hiding, and deciding whether an auto attack is expected. |

### Seal tracking rules

- A **seal** is a spell whose localized name matches one of the known Paladin seals (names are learned at login from spell IDs; the English pattern `Seal of ...` is the fallback).
- **Out of combat**, the aura scan is authoritative. It records the active seal's expiry and icon, and stores that seal's real duration in `SealCheckDB.durations` (keyed by seal name). A seal with no duration counts as having no expiry. If any aura value is secret, the scan stops without changing state and is tried again every 5 seconds until it succeeds or combat starts.
- **In combat**, the addon trusts only the player's own seal casts. A seal cast sets the expiry to now plus the learned duration for that seal, or 30 seconds if none has been learned.
- Learned durations **persist across sessions** (stored in `SealCheckDB.durations`). This is intended: it means the first fight after a login already uses real durations.
- Judgement does not consume the seal on this client and is not tracked for seal purposes.
- If a cast arrives with a secret spell ID, or the player reloads or goes through a loading screen mid-fight, the addon is **blind**: seal warnings (NO SEAL, SEAL EXPIRING) are paused until the next seal cast is seen or an out-of-combat aura scan succeeds. Out of combat, such a cast triggers a scan right away. If auras stay hidden after the fight, that carries into the next one. It also starts out blind at login, until the first scan or seal cast. Auto attack warnings still work while blind.
- The tracked seal is cleared when the player dies. A seal dispelled mid-fight is not noticed until combat ends (known limitation).

## 4. Behaviors: warning states

### States

| State | Text | Appearance | Trigger |
|---|---|---|---|
| NO SEAL | `NO SEAL` | Red, pulsing, last-used seal icon | In combat, past the grace period, not blind, and the tracked seal has expired or is absent. |
| SEAL EXPIRING | `SEAL EXPIRING` plus a whole-second countdown on the icon | Yellow, last-used seal icon | Seal not yet expired and `warnTime > 0` and remaining time is at most `warnTime`. Not gated by the grace period. |
| NO AUTO ATTACK | `NO AUTO ATTACK` | Orange, melee icon | See below. |
| TOO FAR | `TOO FAR` | Orange, melee icon | Auto attack is on, a recent "too far away" swing error, and the same preconditions as NO AUTO ATTACK. |
| FACE TARGET | `FACE TARGET` | Orange, melee icon | Auto attack is on, a recent "wrong way" swing error, and the same preconditions. |
| Unlocked | `DRAG ME` | Green | The icon is unlocked (not a warning; shown only if nothing else applies). |
| Test | Same as NO SEAL | Red, pulsing | `/seal test` or the panel's Test button, for 3 seconds. |

The icon for seal states is the player's last seen seal icon (saved as `lastIcon`), or a default lightning icon if none has been seen.

### Global suppression

Any combat state is suppressed (no warning shown) when any of these is true:

- the addon is disabled (`enabled` off),
- the player is not in combat,
- the player is dead or a ghost,
- `hideMounted` is on and the player is mounted,
- `hideVehicle` is on and the player is in a vehicle.

### Priority order

When several warnings could apply, exactly one is shown. This order is intended:

1. **Test mode** (while the 3-second preview runs) — always shows the NO SEAL visuals, regardless of combat.
2. **NO SEAL** / **SEAL EXPIRING** (mutually exclusive; one or the other, never both).
3. **NO AUTO ATTACK**.
4. **TOO FAR** / **FACE TARGET** (the most recent swing error decides which).
5. **Unlocked** (`DRAG ME`), only if none of the above applies.

### Auto attack warnings (NO AUTO ATTACK, TOO FAR, FACE TARGET)

These all require `attackAlert` on. They are evaluated only when:

- the grace period has passed,
- the player has a target that exists, is attackable, is alive, and is in combat.

Then:

- If the player is **not auto attacking**, NO AUTO ATTACK is shown, after a **debounce of 0.5 seconds** of continuously being in that condition (so a swing toggling on does not flash the cue). During the debounce, nothing is shown, and the lower-priority range/facing warnings are not shown either.
- If the player **is** auto attacking and a swing error arrived within the last **3 seconds**, TOO FAR or FACE TARGET is shown. The warning lapses 3 seconds after the last error unless the error repeats, and is cleared immediately when the target changes, auto attack stops, or combat ends.

### Grace period

For `grace` seconds after combat starts, NO SEAL and all auto attack warnings are held back (so the player can cast an opening seal). SEAL EXPIRING is not held back.

### Sound rules

- **Alert sound** (`alertSound`) plays for NO SEAL only, when `sound` is on: once when the state first appears, and again every `repeatEvery` seconds while it remains, if `repeatEvery > 0`. The test preview plays it too (if `sound` is on).
- **Soft sound** (`softSound`) is a one-shot cue for every other warning (SEAL EXPIRING, NO AUTO ATTACK, TOO FAR, FACE TARGET), played when `soundOther` is on and the state changes into that warning. It is rate-limited to at most once per 2 seconds so flapping states do not spam. It is not played for the unlocked display.
- Sounds play on the Master channel. An unknown or missing sound key falls back to that setting's default.
- Choosing a sound (panel or command) previews it.

## 5. Outputs

- **Icon**: draggable, resizable, clamped to the screen, shown only while a state applies. Pulses for NO SEAL. Position and size are saved. Mouse interaction is enabled only while unlocked.
- **Text**: the state label under the icon, and the countdown on the icon for SEAL EXPIRING.
- **Sounds**: as described above, chosen from a fixed list (below).
- **Chat messages**: command feedback in the chat frame, prefixed with the addon title.
- **Optional shout**: see section 6.

### Sound choices

The alert and soft sounds are chosen from this list, labeled as shown. Entries the client does not have are dropped from the list. The whisper sound is deliberately excluded.

Raid Warning (`RAID_WARNING`), Map Ping (`MAP_PING`), Ready Check (`READY_CHECK`), Alarm Clock (`ALARM_CLOCK_WARNING_3`), Toast (`UI_BNET_TOAST`), Party Invite (`IG_PLAYER_INVITE`), PvP Queue (`PVP_THROUGH_QUEUE`), Level Up (`LEVELUP`), Auction Bell (`AUCTION_WINDOW_OPEN`), Click (`IG_MAINMENU_OPTION_CHECKBOX_ON`).

Typed names in commands match by label or key, ignoring case, spaces, and underscores.

## 6. Optional Judgement shout

- Off by default (`judgeShout`). Off while the addon is disabled (`enabled` off).
- When on, the addon reads the combat log and reacts only to the **player's own critical damage** from a Judgement that deals damage (matched by localized name, since the combat log spell ID is 0 on this client).
- It sends the text `BIG DAM JUDGE!` as `/say` when in an instance, otherwise as an emote (outside instances, say needs a hardware keypress).
- At most one shout per `judgeCooldown` seconds. A cooldown of 0 means every crit.
- Secret combat log values are ignored.

## 6b. Optional Divine Intervention announce

- Off by default (`diAnnounce`). Off while the addon is disabled (`enabled` off).
- When on, the addon reads the combat log (the same frame as the judge shout) and reacts only to a `SPELL_CAST_SUCCESS` from the **player** whose spell matches Divine Intervention by localized name (from spell ID 19752, with the English "Divine Intervention" as a fallback), since the combat log spell ID is 0 on this client. The target name is the combat log's destination name.
- Message: `Divine Intervention on <name>! You're the chosen one. Hide somewhere safe, wait for the mobs to reset, and hopefully you can rez us :D`. If the target name can't be read (secret or missing): `Divine Intervention is out! Whoever got it: hide somewhere safe, wait for the mobs to reset, and hopefully you can rez us :D`.
- Channel: instance chat when the client reports an instance group (e.g. a battleground), otherwise raid chat when in a raid, party chat when in a party, nothing when solo. Group channels don't need a hardware keypress.
- No cooldown setting.
- Secret combat log values are ignored.

## 6c. Aura watch

- Own file, `AuraWatch.lua`, loaded after `SealCheck.lua`. Paladin only.
- On by default (`auraWatch`). Off while the addon is disabled (`enabled` off), like every other warning. Warns when another Paladin in your party runs the same Paladin aura you run. Same-name auras don't stack, so one of you is wasting the aura.
- **Scope**: your party. In a 5-man group that is the whole group. In a raid it is your own subgroup (`party1`–`party4`). Paladins in other raid subgroups on the same aura do not cause a warning.

### Inputs

- **Your own aura**: from the shapeshift form (`GetShapeshiftForm` / `GetShapeshiftFormInfo`).
- **Other Paladins' auras**: from the helpful buffs on `player` and `party1`–`party4` (`C_UnitAuras.GetAuraDataByIndex(unit, i, "HELPFUL")`), matched to a Paladin by the buff's `sourceUnit`.
- Aura names are **localized from spell IDs**: Devotion Aura 465, Retribution Aura 7294, Concentration Aura 19746, Shadow Resistance Aura 19876, Frost Resistance Aura 19888, Fire Resistance Aura 19891, Sanctity Aura 20218 (talent).

### When it runs

- **Out of combat only.** It never reads auras in combat. If any aura value is secret, the scan stops without changing state.
- Event-driven and debounced (about 1 second). No ticker, except that while a Paladin on your aura is out of range and you haven't had the certain warning yet, or an out-of-range Paladin still has a group message held back, it scans again every 5 seconds, since coming back into range may fire no event. It also scans once more when a hidden-aura guess has held long enough, and when the 30-second message gap ends. It also tries again every 5 seconds while auras are unreadable out of combat. With no other Paladin in the party, a scan stops before reading any buffs. A `UNIT_AURA` that only refreshed existing buffs (nothing added or removed) is ignored.
- Events: `GROUP_ROSTER_UPDATE`, `UNIT_AURA` (player, `party1`–`party4`), `UPDATE_SHAPESHIFT_FORM`, `PLAYER_REGEN_ENABLED`. `GROUP_ROSTER_UPDATE` is registered while `auraWatch` and the addon are on, so joining a group is noticed; the others only while the player is also in a group. Solo it costs one rarely-firing event; switched off it costs nothing.

### Warning (local)

Only for a Paladin in aura range (about 30 yards), connected and alive; farther apart the auras don't overlap, so nothing is shown or announced. Moving out of range and back does not repeat a warning, and neither does the other Paladin dying or disconnecting and coming back. The one exception: a "may be doubled" warning is followed by the certain one if their aura turns out to be the same as yours.

Shown once for each new duplicate, and again only when the situation changes (a different partner, a different aura, or after the duplicate cleared). All three parts are local to you; nothing is sent by the local warning.

- **Chat line**: `Espi Paladin Utils: Devotion Aura is doubled up with Bob. One of you should switch (free: Retribution, Concentration).` "Free" means auras you know that no Paladin in your party runs.
- **Sound**: a one-shot soft sound (the `softSound`, respecting the `soundOther` toggle and the same short throttle as the seal soft cues).
- **Center-screen text**: `DOUBLE AURA: Devotion (Bob)`, in the raid-warning style, shown only to you.
- Short names ("Devotion") drop the English " Aura" suffix only; other locales show the full name.

### Hidden duplicate

If you have an aura on, and another Paladin is in your party and in range, but no aura buff shows them as the source for a couple of seconds (counted again from the start when you switch aura), you may be running the same aura (the client hides the duplicate). The warning is local only:

- Chat: `Bob's aura isn't showing; you may be running the same one.`
- Center-screen text: `AURA MAY BE DOUBLED (Bob)`.

This is never announced to the group.

### Announce to the group (optional)

- `auraAnnounce` chooses where a short, neutral message goes in addition to the local warning: `self` (default, nothing is sent), `party`, or `say`.
- Message example: `Bob and I are both on Devotion Aura. Free: Retribution, Concentration.`
- Only certain duplicates are announced, never the hidden-duplicate case.
- `party` sends to the PARTY channel (also in a raid), or to instance chat when the client reports an instance group (e.g. a battleground), where everyone in that group sees it. Nothing is sent when solo.
- `say` works only inside an instance. Outside one it falls back to the local message only, since say needs a hardware keypress there.
- **Rate limit**: one group message per duplicate pair until it clears, and at most one per 30 seconds overall. A message held back by the 30-second gap is sent once the gap has passed, the Paladin is in range and their aura is showing as the same as yours. A message not sent because of the channel (`self`, solo, or `say` outside an instance) is not sent later.
- The local warning always shows when `auraWatch` is on, whatever `auraAnnounce` is.

### `/seal auras list`

Prints your own aura (or "none"), then each Paladin in your party and their aura, or "none seen" (no aura buff found for them) or "out of range". After your own aura it says so when you are not in a group or there are no other Paladins in your party. In combat, or when auras are hidden, it prints only that.

## 7. Settings

All settings live in the saved variable `SealCheckDB`. Missing keys are filled from the defaults at login; existing values are kept. Number values set through the panel or commands are rounded to the step and clamped to the range. Every change goes through one path, so the panel and the slash commands stay in sync and the icon updates immediately.

### Toggles

| Key | Default | Panel control | Command |
|---|---|---|---|
| `enabled` | `true` | "Enable Espi Paladin Utils" checkbox | `/seal toggle` |
| `sound` | `true` | "Play warning sound" | `/seal sound` |
| `soundOther` | `true` | "Soft sound for other warnings" | `/seal sound2` |
| `attackAlert` | `true` | "Warn when not auto attacking or swings can't land" | `/seal attack` |
| `hideMounted` | `true` | "Hide while mounted" | `/seal mounted` |
| `hideVehicle` | `true` | "Hide while in a vehicle" | `/seal vehicle` |
| `judgeShout` | `false` | `Say "BIG DAM JUDGE!" on Judgement crits` | `/seal judge` |
| `diAnnounce` | `false` | "Announce Divine Intervention to your group" | `/seal di` |
| `auraWatch` | `true` | "Warn when another Paladin in your party runs the same aura" | `/seal auras` |

### Numbers

| Key | Default | Range (step) | Panel control | Command |
|---|---|---|---|---|
| `size` | 64 | 16–256 (4), pixels | "Icon size" slider | `/seal size <n>` |
| `warnTime` | 5 | 0–15 (1), seconds; 0 = off | "Expiring warning (0 = off)" slider | `/seal warn <n>` |
| `repeatEvery` | 0 | 0–30 (1), seconds; 0 = off | "Repeat sound every (0 = off)" slider | `/seal repeat <n>` |
| `grace` | 1 | 0–5 (0.5), seconds | "Combat-start grace" slider | `/seal grace <n>` |
| `judgeCooldown` | 60 | 0–300 (5), seconds | "Judge shout cooldown" slider | `/seal judgecd <n>` |

Running a number command without a valid number prints the current value and usage.

### Sounds

| Key | Default | Panel control | Command |
|---|---|---|---|
| `alertSound` | `RAID_WARNING` | "Alert sound (no seal)" dropdown | `/seal alertsound <name>` |
| `softSound` | `MAP_PING` | "Soft sound (other warnings)" dropdown | `/seal softsound <name>` |

With no or an unknown name, the command prints the current choice and the list of valid names.

### Aura announce

| Key | Default | Panel control | Command |
|---|---|---|---|
| `auraAnnounce` | `"self"` | "Also tell the group" dropdown: Only me (`self`) / Party chat (`party`) / Say (`say`) | `/seal auras announce <self\|party\|say>` |

With no or an unknown value, the command prints the current choice and the valid values. Behavior is described in section 6c.

### Position, learned data, and other keys

| Key | Default | Set by |
|---|---|---|
| `point` | `{ "CENTER", "UIParent", "CENTER", 0, 180 }` | Dragging the icon while unlocked. Restored by the panel's "Reset position" button and `/seal reset`. |
| `durations` | `{}` | Learned automatically by the out-of-combat aura scan, keyed by seal name. Persists across sessions. Listed by `/seal status`. Not user-editable through any control. |
| `lastIcon` | (not in defaults; absent until a seal is seen) | Set automatically from the last seal seen. Not user-editable. |
| `macroPerChar` | `true` | "Per-character macros" checkbox on the Macros options page (section 9). |
| `macroBlessing` | spell ID of Blessing of Might | "Blessing" macro casts dropdown on the Macros options page (section 9). |

`/seal reset` and the panel's "Reset position" button restore `point` and `size` only. They do not reset any other setting.

### Panel buttons

- **Unlock / Lock**: toggles dragging of the icon (the unlocked state shows `DRAG ME`). Commands: `/seal unlock`, `/seal lock`.
- **Test**: shows the NO SEAL preview for 3 seconds. Command: `/seal test`.
- **Reset position**: see above.

### Links

The options panel shows copyable feedback and donation links, and `/seal discord` and `/seal donate` print them. This is non-functional content and is not specified further.

## 8. Slash commands

`/seal` and `/sealcheck` are equivalent. On a non-Paladin they print "paladin only". With no or an unknown subcommand they print the command help.

| Command | Effect |
|---|---|
| `config` (or `options`) | Open the options panel. |
| `unlock` / `lock` | Allow / stop moving the icon. |
| `test` | Preview the NO SEAL alert for 3 seconds. |
| `toggle`, `sound`, `sound2`, `attack`, `mounted`, `vehicle`, `judge`, `di` | Flip the matching toggle and print its new state. |
| `size`, `warn`, `repeat`, `grace`, `judgecd` `<n>` | Set the matching number (clamped); no valid number prints the current value and usage. |
| `alertsound`, `softsound` `<name>` | Set the matching sound (and preview it). |
| `reset` | Reset position and size. |
| `status` | Print version, enabled state, tracked seal state (none / no expiry / estimated time left / expired, plus "blind until a seal cast or readable buffs" while blind), judge shout state, Divine Intervention announce state, aura watch state with the aura announce choice (`aura watch: on, also tell: Only me`), and every learned duration. |
| `auras` | Toggle aura watch and print its new state. |
| `auras announce <self\|party\|say>` | Set where aura duplicates are also announced. |
| `auras list` | Print each Paladin in your party and their aura (or "none seen" / "out of range"). |
| `discord`, `donate` | Print the feedback / donation links. |
| `macros` | Open the Macros options page. |
| `macro list` | Print the macro templates and whether each is learned / created. |
| `macro create <key>` | Create or update the macro for the template key. |

## 9. Default macros

Default macros are **in scope** and live in `Macros.lua`, loaded after `SealCheck.lua`.

### Principles

- Nothing is created automatically. Macros are created only when the user presses a Create/Update button or runs `/seal macro create <key>`.
- Spell names in macro text are **localized from spell IDs**, so the macros work on non-English clients.
- Every macro the addon creates has a name starting with the prefix **`EPU `** (name limit is 16 characters). **Only macros with that prefix are ever read, updated, or deleted** by the addon. The user's other macros are never touched.
- No record of created macros is stored. The addon finds its macros by looking up the name.
- Macros are **per-character by default** (`macroPerChar`, default `true`). Turning it off creates account-wide macros instead.
- Macro bodies must stay under 255 characters.

### Macros options page

Macros have their own options page, "Macros", nested under Espi Paladin Utils (the main page is long enough already, and scrolls). It lists each template with its name, icon, a one-line description, a preview of the macro text, and a **Create** (or **Update**, when the macro already exists) button. It also has:

- a "Per-character macros" checkbox (`macroPerChar`),
- a **Blessing** dropdown (`macroBlessing`), which chooses the spell used by the `blessing` template (stored as a spell ID, default Blessing of Might).

Templates whose spell the character has not learned are greyed out, show "Not learned yet", and cannot be created.

### Commands

- `/seal macros` — open the Macros options page (falls back to the main panel with a hint if the sub-page could not be registered).
- `/seal macro list` — print each template key, macro name, spell, and whether it is learned and already exists.
- `/seal macro create <key>` — create (or, after confirmation, update) the macro for that key.

### Templates

Unless noted, every macro is `#showtooltip` followed by:

`/cast [@mouseover,help,nodead][help,nodead][@player] <Spell>`

That is: cast on the mouseover friendly target if any, otherwise the current friendly target, otherwise on yourself.

| Key | Spell | Notes |
|---|---|---|
| `hl` | Holy Light | Standard smart-cast line. |
| `fol` | Flash of Light | Standard smart-cast line. |
| `loh` | Lay on Hands | Standard smart-cast line. |
| `cleanse` | Cleanse | Falls back to Purify when Cleanse is not known. Standard smart-cast line. |
| `bop` | Blessing of Protection | Standard smart-cast line. |
| `bof` | Blessing of Freedom | Standard smart-cast line. |
| `bos` | Blessing of Sacrifice | `/cast [@mouseover,help,nodead][help,nodead] Blessing of Sacrifice` — no self fallback, since it can't target yourself. |
| `blessing` | The blessing chosen in `macroBlessing` | Standard smart-cast line. |
| `hs` | Holy Shock | `/cast [@mouseover,help,nodead][@mouseover,harm,nodead][help,nodead][harm][@player] Holy Shock` — heals a friendly or damages an enemy, mouseover first, then target, then self. |
| `judge` | Judgement | `/cast Judgement` followed by `/startattack`. |
| `hoj` | Hammer of Justice | `/cast [@mouseover,harm,nodead][] Hammer of Justice` — mouseover enemy, otherwise current target. |

### Create / update rules

- **In combat**: creating or updating is refused with a chat message (macro changes are not allowed in combat).
- **Macro slots full**: a clear chat message says so, and nothing is created.
- **Macro already exists** (by name with the `EPU ` prefix): the addon **always asks for confirmation** before overwriting, since the user may have edited it. Nothing is changed without a yes.
- **Updating** replaces both the text and the icon with the defaults.
- **Spell name not loaded yet** (client cache): refused with "try again in a moment"; a macro is never created with a placeholder.
- **After creating or updating**, the macro is put on the cursor and chat tells the user to drop it on an action bar.
- **Updating** rebuilds the macro text when the user confirms, so a setting changed while the confirm dialog was open (e.g. the chosen blessing) is used.
- A secret answer from the client about whether a spell is known counts as learned, so the user is never locked out.
- A template whose spell is unknown is refused with a "not learned" message. `cleanse` needs Purify learned, and casts Cleanse once that is known.

## 10. Known limitations

- A seal dispelled mid-fight is not noticed until combat ends.
- If the player's own cast is hidden from addons, or the UI is reloaded mid-fight, seal warnings are paused until the next seal cast or until buffs can be read again after combat. Auto attack warnings continue.
- Aura watch cannot see auras in combat, so a duplicate that starts mid-fight is noticed only after combat ends. A duplicate hidden by the client is only guessed at (section 6c, hidden duplicate), so a nearby Paladin who has no aura turned on triggers the same "may be doubled" warning. With three Paladins in one party, a Paladin whose aura is hidden behind the third Paladin's copy also looks aura-less, so you can get a "may be doubled" warning while running a different aura.
- Seal duration estimates in combat use the learned duration (or 30 seconds before one is learned), not a live read.
