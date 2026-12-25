> Delete this file once every section below is done (or moved elsewhere). Remove a section as soon as it's completed.

# Leftovers from the SealCheck.lua split

Espi Paladin Utils is a WoW addon (Lua 5.1, no build step, no test suite). `docs/SPEC.md` is the behavior spec. Load order is in `SealCheck.toc`; files share helpers through the addon table `ns`.

Both sections need answers from the game first. They don't depend on each other.

"Secret" values: in combat the client returns values that error on any truth test or comparison. `issecretvalue(x)` detects them, so the order in `not issecret(x) and x` matters. Keep it.

## Drop the last global fallbacks

- **Why**: the old-client branches are gone, but three one-line fallbacks to old globals stayed because nobody has confirmed the modern functions on this client.
- **Where**: `SealCheck.lua`: `VERSION` (`GetAddOnMetadata`), `SendChat` (`SendChatMessage`), and the `PLAYER_ENTERING_WORLD` handler (`IsCurrentSpell`). `docs/SPEC.md` section 2 names all three. Also `Options.lua`: `Slider` falls back to `_G[name .. "Low"]`, `"High"` and `"Text"` for the slider labels, which section 2 does not list.
- **Proposed approach**: run `/dump C_AddOns.GetAddOnMetadata, C_ChatInfo.SendChatMessage, C_Spell.IsCurrentSpell` in game. Drop the fallback for each one that isn't nil, and update the spec line. For the sliders, run `/dump SealCheckSlider1.Low, SealCheckSlider1.High, SealCheckSlider1.Text`: if all three print a table, drop the `_G` lookups and keep the slider's generated name only if something still needs it. Otherwise add the lookup to the spec's list.
- **Door**: two-way.
- **Risks / open questions**: if one prints nil, keep its fallback.
- **Suggested scope**: in: these three lines, the slider label lookup and the spec line. Out: the `issecretvalue` and `C_Secrets` guards.

## Check whether seal procs count as seal casts

- **Why**: `OnCast` matches seals by name only. If the client reports the extra damage from Seal of Command or Seal of Righteousness as a cast with the same name, every proc resets the seal timer and NO SEAL comes late or never. This is a suspicion, not a confirmed bug.
- **Where**: `SealCheck.lua`: `OnCast` and the `UNIT_SPELLCAST_SUCCEEDED` handler.
- **Proposed approach**: print the spell ID and name from that event with a temporary `/run` event frame, then auto attack a target with each of those seals on. If nothing prints on procs, delete this section. If something does, ignore those spell IDs in `OnCast`.
- **Door**: two-way.
- **Risks / open questions**: needs the user in game. Values can be secret in combat, so check `issecretvalue` before printing. A proc that reports a secret ID is also a problem: `OnCast` then sets `blind`, which pauses the seal warnings.
- **Suggested scope**: in: the check and, if needed, an ignore list. Out: any other change to seal tracking.
