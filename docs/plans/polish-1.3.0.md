> Delete this file once every section below is done (or moved elsewhere) and reviewed. Mark finished sections [done]; don't remove them.

# Espi Paladin Utils 1.3.0: polish and new warnings

## Context

- **Goal**: three new warnings (no aura, pre-pull seal check, quieter NO SEAL for healers) and four polish items (grouped options page, reset all, preview every warning, Lua check on GitHub), shipped as one release, 1.3.0.
- **Done when**: every section is `[done]`, the in-game checklist in section 9 passes, and the user has released 1.3.0.
- **Out of scope**: a test suite (see `CLAUDE.md`), other classes, other Classic clients, translations, minimap button, tracking buffs other than seals and Paladin auras, detecting seals dispelled mid-fight.
- **Today**: WoW Forever addon, Lua 5.1, no build step, version 1.2.3. Files share helpers through the addon table `ns`.
  - `SealCheck.lua`: settings tables (`defaults`, `TOGGLES`, `NUMBERS`, `SOUND_SLOTS`), warning states (`VISUALS`, `CombatState`, `GetState`, `Update`), slash commands.
  - `Options.lua`: options pages. `BuildOptions` lays out one flat list. `AuraWatch.lua`: `FormAura` reads your aura from the stance bar.
  - `docs/SPEC.md` is the behavior spec. Each section below that changes behavior also updates it and the README.
- **Hidden values**: in combat the client returns "secret" values that error on any truth test or comparison. Always call `issecret(x)` before using `x`.
- **Decisions**:
  - Defaults: only the no-aura warning is on after updating. The other two start off, so existing alerts don't change. Rejected: all off, or pre-pull on too.
  - No-aura shows in combat only, solo or grouped. Rejected: group only (misses solo play), out of combat (nags in town).
  - Pre-pull works in dungeons and raids only. Rejected: everywhere (nags while questing).
  - Game checks come first. One release, not two.
- **Assumptions** (chosen by Claude, not confirmed with the user):
  - The quieter mode covers SEAL EXPIRING as well as NO SEAL.
  - NO AURA is the lowest-priority combat warning and sounds once per fight.
  - Battlegrounds don't count for the pre-pull check.
  - "Reset all" keeps learned seal durations and the last seal icon, since they are learned data, not settings.
  - Preview is a new button and `/seal test all`. Plain `/seal test` is unchanged.
  - Nothing was checked in game, and GitHub issues weren't read (`gh` isn't logged in).
- **Risks**:
  - *Too many alerts*: one warning at a time, a switch for each, careful defaults, and sound limits in sections 6 to 8.
  - *Hidden game values*: section 1 tests them before section 8 is built.
  - *Broken options page*: section 9 checks every control.

## [done] 1. Run the in-game checks

- **Why**: seal procs may be mistaken for seal casts, which would delay NO SEAL. The no-aura warning also depends on whether the stance bar can be read in combat.
- **Where**: in game. Background for A and B is in `docs/plans/refactor-file-split.md`.
- **Who**: user. Claude must not attempt this. Report what each check prints.
- **Proposed approach**:
  - **A. Seal procs.** Run the line below, then auto attack with Seal of Righteousness on, then with Seal of Command. Note anything printed when you didn't press a button. `/reload` afterwards.
    ```
    /run local f=CreateFrame("Frame")f:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED","player")f:SetScript("OnEvent",function(_,_,_,_,i)if issecretvalue(i)then print("hidden")else print(i,C_Spell.GetSpellName(i))end end)
    ```
  - **B. Old fallbacks.** Run both and note any `nil`:
    ```
    /dump C_AddOns.GetAddOnMetadata, C_ChatInfo.SendChatMessage, C_Spell.IsCurrentSpell
    /dump SealCheckSlider1.Low, SealCheckSlider1.High, SealCheckSlider1.Text
    ```
  - **C. Aura in combat.** The line below prints every 3 seconds for 30 seconds. Run it in combat once with an aura on and once with none. Expected: 1 or higher with an aura, 0 without. `hidden` means the value can't be read.
    ```
    /run C_Timer.NewTicker(3,function()local i=GetShapeshiftForm()print(issecretvalue(i)and"hidden"or i)end,10)
    ```
- **Depends on**: nothing.
- **Door**: two-way.
- **Risks / open questions**: the results decide sections 2 and 8.
- **Suggested scope**: checks only.
- **Verify**: results for A, B and C are written under this section.
- **Undo**: `/reload` clears the temporary code.
- **Results** (2026-12-28, from the user's screenshots):
  - A: button presses printed 20291 (Seal of Righteousness) and 20918 (Seal of Command). 20424 (Seal of Command) printed twice more with no matching press, so it is the proc. No Seal of Righteousness proc printed. Nothing printed `hidden`.
  - B: all three functions and all three slider labels exist.
  - C: printed 1 every time, never `hidden`. No run printed 0, so the no-aura case is still to be confirmed in the section 9 pass.

## [done] 2. Act on the check results

- **Why**: clears the older plan file before new work is built on seal tracking.
- **Where**: `SealCheck.lua` (`OnCast`, `VERSION`, `SendChat`, the `PLAYER_ENTERING_WORLD` handler), `Options.lua` (`Slider`), `docs/SPEC.md` sections 2 and 3.
- **Who**: Claude.
- **Proposed approach**:
  - A printed proc spell IDs: ignore those IDs in `OnCast`. Printed `hidden` on procs: stop and ask the user, since each proc would pause seal warnings. Printed nothing: no change.
  - B: drop each fallback whose modern version exists. Keep the others and list them in the spec.
  - Mark both sections `[done]` in `docs/plans/refactor-file-split.md`.
- **Depends on**: 1.
- **Door**: two-way.
- **Risks / open questions**: ignoring a real cast ID would cause false NO SEAL warnings, so ignore only IDs seen on procs and never on a button press.
- **Suggested scope**: in: these lines. Out: other seal tracking changes.
- **Verify**: in game, casting a seal still clears NO SEAL, and the seal timer no longer restarts on a proc.
- **Undo**: `git revert`.

## [done] 3. Check the Lua on GitHub

- **Why**: a typo can ship today, because the release workflow only checks version numbers.
- **Where**: new `.github/workflows/check.yml` and `.luacheckrc`; `.github/workflows/release.yml`; `.pkgmeta`.
- **Who**: Claude writes it. The user pushes it.
- **Proposed approach**:
  - `check.yml` runs on push to `main`, on pull requests, and through `workflow_call`, with read-only permissions. It installs Lua 5.1 and a pinned `luacheck`, then runs `luacheck .`.
  - `.luacheckrc` sets `std = "lua51"`, the addon's own globals (`SealCheckDB`, `SLASH_SEALCHECK1`, `SLASH_SEALCHECK2`, and writable `SlashCmdList` and `StaticPopupDialogs`), and the game functions the code uses as `read_globals`. Turn off line-length warnings.
  - `release.yml` gets a job that calls `check.yml`, and the `release` job `needs` it.
  - Add `.luacheckrc` to the `.pkgmeta` ignore list.
- **Depends on**: nothing.
- **Door**: two-way.
- **Risks / open questions**: a game function missing from the list fails the check. Add it to the list rather than turning the rule off.
- **Suggested scope**: in: lint only. Out: tests, formatting.
- **Verify**: the check passes on a pull request, and fails on a throwaway branch with a misspelled variable.
- **Undo**: remove the job from `release.yml` and delete the new files.

## [done] 4. Group the options page

- **Why**: the page is one long list, and only one control has a tooltip. Three more settings would make it worse.
- **Where**: `SealCheck.lua` (`TOGGLES`, `NUMBERS`, `SOUND_SLOTS`), `Options.lua` (`BuildOptions`, `MakeCheckbox`, `MakeDropdown`), `docs/SPEC.md` section 7.
- **Who**: Claude.
- **Proposed approach**:
  - Give each settings entry a `group` and a one-sentence `tip`. `BuildOptions` loops over an ordered group list and draws a heading, then that group's controls.
  - Move the existing announce tooltip code into one shared tooltip helper, and use it for every control.
  - Groups:

    | Group | Settings |
    |---|---|
    | General | `enabled`, `hideMounted`, `hideVehicle` |
    | Seal | `warnTime`, `grace` (sections 6 and 7 add theirs) |
    | Auto attack | `attackAlert` |
    | Auras | `auraWatch`, `auraAnnounce` (section 8 adds its own) |
    | Shouts and announcements | `judgeShout`, `judgeCooldown`, `diAnnounce` |
    | Sounds | `sound`, `alertSound`, `repeatEvery`, `soundOther`, `softSound` |
    | Icon | `size` and the buttons |
    | Links | feedback and donations |
- **Depends on**: nothing. Do it before 5 to 8.
- **Door**: two-way. Setting names and saved values don't change.
- **Risks / open questions**: overlapping controls, or a setting with no group disappearing. Print a chat error at login for any entry whose group is unknown.
- **Suggested scope**: in: main page layout and tooltips. Out: the Macros page, new widget styles.
- **Verify**: every setting in the table shows once, has a tooltip, and still matches its slash command.
- **Undo**: `git revert`.

## [done] 5. Add "reset all" and "preview every warning"

- **Why**: reset covers only position and size, and Test shows only NO SEAL.
- **Where**: `SealCheck.lua` (`ResetLayout`, `StartTest`, `GetState`, `Update`, slash handler, `HELP`), `Options.lua` buttons, `docs/SPEC.md` sections 4, 7 and 8, README commands.
- **Who**: Claude.
- **Proposed approach**:
  - **Reset all**: `/seal resetall` and a "Reset all settings" button, both behind a confirm popup like the one in `Macros.lua`. Copy every key from `defaults` except `durations`, and copy tables rather than sharing them. Then lock the icon, apply the layout, run `ApplyEnabled`, refresh the panel and call `Update`.
  - **Preview**: `/seal test all` and a "Preview all" button show each warning in `VISUALS` except `unlock`, 3 seconds each, with its normal sound. SEAL EXPIRING shows a made-up countdown instead of the real timer.
  - The preview is refused in combat and stops when combat starts, so it never hides a real warning.
- **Depends on**: 4.
- **Door**: two-way in code. For a player, confirming the reset can't be undone, which is why it asks first.
- **Risks / open questions**: none open.
- **Suggested scope**: in: these two features. Out: profiles, import and export.
- **Verify**: change several settings, reset, `/reload`, and confirm defaults are back while `/seal status` still lists learned durations. Preview shows each warning in turn and stops when a fight starts.
- **Undo**: `git revert`.

## [done] 6. Quieter NO SEAL for healers

- **Why**: a healing Paladin gets NO SEAL all fight, even when not attacking.
- **Where**: `SealCheck.lua` (`defaults`, `TOGGLES`, `CombatState`, `Update`), `docs/SPEC.md` sections 4 and 7, README.
- **Who**: Claude.
- **Proposed approach**:
  - New setting `sealNeedsTarget`, default `false`, command `/seal needtarget`, label "Only warn about seals when an enemy is targeted".
  - When on, `CombatState` skips NO SEAL and SEAL EXPIRING unless the target exists, can be attacked and is alive. Put that test in a helper; section 7 uses it too. Lower-priority warnings still run.
  - While it is on, play the alert sound at most once every 2 seconds, so switching targets doesn't spam it.
- **Depends on**: 4.
- **Door**: two-way.
- **Risks / open questions**: none open.
- **Suggested scope**: in: this one setting. Out: detecting talent spec or role.
- **Verify**: in combat with no seal, targeting a friend shows nothing and targeting an enemy shows NO SEAL. With the setting off, behavior matches 1.2.3.
- **Undo**: turn the setting off, or `git revert`.

## [done] 7. Pre-pull seal check

- **Why**: today you learn the seal is missing only after the fight starts.
- **Where**: `SealCheck.lua` (`defaults`, `TOGGLES`, `VISUALS`, `CombatState`, `GetState`, `Update`), `docs/SPEC.md` sections 2, 4 and 7, README.
- **Who**: Claude.
- **Proposed approach**:
  - New setting `prepull`, default `false`, command `/seal prepull`.
  - Applies when out of combat, not blind, `IsInInstance()` reports type `party` or `raid`, and the target passes the helper from section 6. Move the disabled, dead, mounted and vehicle checks out of `CombatState` so both paths share them.
  - No seal: new `prepull` visual, yellow, no pulse, text `NO SEAL`. Seal inside `warnTime`: the existing SEAL EXPIRING visual.
  - Soft sound only, at most once every 30 seconds for this check, so tabbing through a pack stays quiet.
  - Run the 0.2-second ticker out of combat only while those conditions hold. Update the spec's "Low CPU" rule to say so.
- **Depends on**: 4, 6.
- **Door**: two-way.
- **Risks / open questions**: the ticker must stop when the target is cleared or dies.
- **Suggested scope**: in: seals only. Out: aura or blessing checks before the pull.
- **Verify**: in a dungeon with no seal, targeting an enemy shows the yellow warning, and casting a seal or clearing the target removes it. Nothing shows in the open world. Entering combat switches to the normal red NO SEAL after the grace period.
- **Undo**: turn the setting off, or `git revert`.

## [done] 8. No-aura warning

- **Why**: the addon notices doubled auras but not a missing one.
- **Where**: `SealCheck.lua` (`defaults`, `TOGGLES`, `VISUALS`, `CombatState`, `Update`), `AuraWatch.lua` (`AURA_SPELL_IDS`, `FormAura`), `docs/SPEC.md` sections 4, 6c and 7, README.
- **Who**: Claude.
- **Proposed approach**:
  - New setting `noAura`, default `true`, command `/seal noaura`, text `NO AURA`, orange, Devotion Aura icon.
  - Add `ns.AuraWatch.HasNoAura()`. It returns true only when `GetShapeshiftForm()` is readable and equals 0, and the player knows at least one aura. Hidden or missing values return false, so the addon never guesses.
  - Check it last in `CombatState`, after the grace period and after the auto attack warnings. It works while seal tracking is blind and doesn't depend on `auraWatch`.
  - Soft sound once per fight.
- **Depends on**: 1 (check C), 4.
- **Door**: two-way.
- **Risks / open questions**: if check C printed `hidden`, don't build this version. Offer the user a smaller one: remember at combat start whether an aura was on, and clear the warning when an aura cast is seen.
- **Suggested scope**: in: your own missing aura. Out: suggesting which aura to use.
- **Verify**: fighting with no aura shows NO AURA and sounds once; turning one on clears it. NO SEAL still wins when both apply. A character with no aura learned sees nothing.
- **Undo**: turn the setting off, or `git revert`.

## 9. Final check and release

- **Why**: everything ships together, so it needs one full pass in game.
- **Where**: `SealCheck.toc`, `CHANGELOG.md`, `README.md`, `docs/SPEC.md`.
- **Who**: Claude prepares the files. The user does the in-game pass, commits, tags and pushes. Claude must not attempt those.
- **Proposed approach**:
  - Claude: set `## Version: 1.3.0`, add a `## 1.3.0` changelog entry that says the no-aura warning is on by default and how to turn it off, and check that `HELP`, README and spec list every new command.
  - User, in game with Lua errors shown (`/console scriptErrors 1`):
    1. Update over existing 1.2.3 settings and confirm they are kept.
    2. Click every control on the options page, `/reload`, and confirm each one saved.
    3. Run Preview all, then Reset all.
    4. Repeat the Verify lines of sections 2 and 5 to 8.
    5. Play one dungeon, and note any warning that felt like noise.
  - User: once that passes and the GitHub check is green, push the tag `1.3.0`.
- **Depends on**: 1 to 8.
- **Door**: one-way. Blast radius:
  - **Hits**: everyone who updates from CurseForge.
  - **Worst case**: Lua errors or constant false warnings in combat, noticed through Discord or GitHub issues.
  - **Way back**: a published version can't be recalled from players who installed it. Ship a 1.3.1 fix.
  - **Make it two-way?**: partly. Each new warning has an off switch.
- **Risks / open questions**: none open.
- **Suggested scope**: in: release files and checks. Out: new features found during testing.
- **Verify**: the release workflow passes and CurseForge shows 1.3.0.
- **Undo**: see Way back.
