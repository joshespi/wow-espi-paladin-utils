> Delete this file once every section below is done (or moved elsewhere). Remove a section as soon as it's completed.

# Refactor plan: options panel UI helpers

## Share the checkbox and dropdown builders between the main and Macros pages

**Why**: `BuildMacroOptions` hand-builds a checkbox (CheckButton + label FontString + `SetHitRectInsets` + refresher) and a `UIDropDownMenu` that are near-copies of `Check()` and `SoundDropdown()` inside `BuildOptions`. About 40 lines of UI boilerplate now has to be kept in step in two places.

**Where**:
- `SealCheck.lua`, `BuildMacroOptions` (the "per-character checkbox" and "blessing dropdown" blocks)
- `SealCheck.lua`, `BuildOptions`, local helpers `Check(t)` and `SoundDropdown(s, x)`

**Proposed approach**:
- Hoist file-level helpers above both builders, e.g. `MakeCheckbox(panel, x, y, key, label)` and `MakeDropdown(panel, frameName, x, y, label, choices, isChecked, onPick, getText)`. Each registers its own refresher in `refreshers`.
- `Check(t)` and `SoundDropdown(s, x)` become thin callers that also advance `y`.
- The Macros page calls the same helpers for `macroPerChar` and the blessing choice.
- Keep frame names stable (`SealCheckDropdown<key>`, `SealCheckDropdownMacroBlessing`) in case anything else references them.

**Door**: two-way. Internal UI code only; no saved-variable or command changes.

**Risks / open questions**:
- No automated tests and no Lua runtime in the repo: verify in-game that both pages still lay out, click, and refresh (toggle, pick a sound, pick a blessing, `/seal reset`).
- The checkbox's label-width hit rect must still be computed after `SetText`.

**Suggested scope**: In: the checkbox and dropdown helpers and their three call sites. Out: sliders, buttons, copy boxes, moving the macro page into `Macros.lua`.
