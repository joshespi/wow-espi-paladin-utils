> Delete this file once every section below is done (or moved elsewhere). Remove a section as soon as it's completed.

# Spec plan: Espi Paladin Utils (SealCheck)

## Write the addon spec

**Why**: The repo has no spec, so reviews cannot check changes against intended behavior. Only the README and CHANGELOG describe what the addon should do.

**Where the spec should live**: `docs/SPEC.md` (new). Link it from `README.md`.

**What the repo does, as far as the code shows** (`SealCheck.lua`, `SealCheck.toc`):
- WoW Classic addon (`## Interface: 16001`), Paladin only. Does nothing on other classes.
- Tracks the active Seal by watching the player's own seal casts (`OnCast`) and seal durations learned out of combat (`ScanAuras`), because buffs are hidden in combat.
- Shows a draggable, resizable icon with states from `CombatState` / `GetState`: NO SEAL (pulsing, alert sound), SEAL EXPIRING (countdown), NO AUTO ATTACK (debounced), TOO FAR, FACE TARGET.
- Combat-start grace period, optional repeat sound, soft one-shot sound for non-seal warnings, hide while mounted or in a vehicle.
- Options panel (`BuildOptions`): toggles, sound dropdowns with preview, sliders, Lock/Test/Reset buttons, copyable feedback and donation links.
- Slash commands `/seal` and `/sealcheck` (see the `SlashCmdList.SEALCHECK` handler).
- Settings saved in `SealCheckDB`.

**What the spec should cover**:
- Behaviors: each warning state, its trigger, priority order between states, sound rules, grace period, debounce.
- Inputs: combat log / cast events, aura scans, mount and vehicle state, auto attack state, range and facing errors.
- Outputs: icon, text, sounds, chat messages.
- Settings: every `SealCheckDB` key, default, valid range, and which slash command and panel control sets it.
- Constraints: Classic API only, no hidden buff reads in combat, low CPU in `OnTick`.
- Out of scope: other classes, other buffs, raid-wide seal tracking.

**Sources to draw from**: `README.md` (features, commands), `CHANGELOG.md` (history of intended changes), `SealCheck.lua` (defaults tables `TOGGLES`, `NUMBERS`, `SOUND_CHOICES`, `defaults`), commit history (`git log`), GitHub issues at https://github.com/joshespi/espi-paladin-utils/issues.

**Door**: two-way. A new doc only.

**Risks / open questions** (only the user can answer):
- Which state wins when several apply at once (e.g. NO SEAL and TOO FAR)? Is the current order intended?
- Is the seal-duration learning expected to persist across sessions, or relearn each login?
- Which Classic versions must be supported (Era, Hardcore, Season of Discovery, Anniversary)?
- Should donation and feedback links be part of the spec, or treated as non-functional content?

**Suggested scope**: In: user-facing behavior, settings, commands. Out: internal function structure, layout pixel values.
