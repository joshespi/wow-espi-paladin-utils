> Delete this file once every section below is done (or moved elsewhere) and reviewed. Mark finished sections [done]; don't remove them.

# Options page settings cleanup

## Context

Espi Paladin Utils is a WoW addon (Lua 5.1, no build step, no test suite). `docs/SPEC.md` is the behavior spec; section 7 fixes the options page layout. Settings metadata lives in `SealCheck.lua` (`TOGGLES`, `NUMBERS`, `SOUND_SLOTS`) and reaches `Options.lua` through `ns.Settings`. Neither section changes behavior. Do them after 1.3.0 ships, in either order.

## 1. One type for pick-from-a-list settings

- **Why**: `alertSound`, `softSound` and `auraAnnounce` each need their own dropdown builder and slash branch. A fourth would need another copy. The label, group and tooltip for `auraAnnounce` also sit in `Options.lua`, away from every other setting.
- **Where**: `SealCheck.lua`: `SOUND_SLOTS`, `AURA_ANNOUNCE`, `FindAnnounce`, `SoundLabel`, `SetSound`, `SetChoice`, and the `snd` and `auras announce` branches of the slash handler. `Options.lua`: `ANNOUNCE`, `SoundDropdown`, `AnnounceDropdown`.
- **Proposed approach**: one `CHOICES` list where each entry carries its choices, its fallback for an unknown saved value, and an optional `onPick` (sounds play a preview). One dropdown function and one slash helper read it.
- **Door**: two-way. Saved keys and values must not change.
- **Risks / open questions**: the two kinds handle an unknown saved value differently. Keep both behaviors.
- **Suggested scope**: in: these three settings. Out: `macroBlessing` on the Macros page.

## 2. Keep the page order in one place

- **Why**: page order is spread over hand-numbered `order` fields in three lists plus `ANNOUNCE`. Adding a control mid-group means renumbering across lists.
- **Where**: `Options.lua`: `GROUPS`, `Add` and the sort in `BuildOptions`. `SealCheck.lua`: the `group` and `order` fields.
- **Proposed approach**: each `GROUPS` row lists its setting keys in display order. Remove `group`, `order` and the sort.
- **Door**: two-way.
- **Risks / open questions**: a setting no group lists must still print the login message that SPEC section 7 describes.
- **Suggested scope**: in: ordering only. Out: layout or wording changes.
