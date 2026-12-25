-- Shouts: says JUDGE_MSG when one of your Judgements crits, and announces your
-- Divine Intervention casts to the group. Both are off by default.
-- SealCheck.lua loads first, owns the settings, and calls Init once the
-- player has entered the world (never for non-Paladins).

local _, ns = ...

local issecret, SendChat, SetEvent = ns.issecret, ns.SendChat, ns.SetEvent   -- set by SealCheck.lua, which loads first
local InInstanceGroup, JUDGE_MSG = ns.InInstanceGroup, ns.JUDGE_MSG
local MatchesSpell, LearnNames = ns.MatchesSpell, ns.LearnNames

-- Judgements that deal damage. The Classic combat log gives spellId 0, so
-- crits are matched by these localized names (filled at entering world).
local JUDGE_SPELL_IDS = {
    20187, -- Judgement of Righteousness
    20467, -- Judgement of Command
}
local JUDGE_NAMES = {}
local JUDGE_PATTERN = "^Judgement of "   -- English fallback
local DI_SPELL_IDS = {
    19752, -- Divine Intervention
}
local DI_NAMES = {}
local DI_PATTERN = "^Divine Intervention$"   -- English fallback
local DI_MSG = "Divine Intervention on %s! You're the chosen one. Hide somewhere safe, wait for the mobs to reset, and hopefully you can rez us :D"
local DI_MSG_NONAME = "Divine Intervention is out! Whoever got it: hide somewhere safe, wait for the mobs to reset, and hopefully you can rez us :D"
local lastJudgeShout = 0    -- GetTime() of the last judge shout

local function IsJudgement(name) return MatchesSpell(name, JUDGE_NAMES, JUDGE_PATTERN) end

-- Say in instances; SAY outside them needs a keypress, so emote instead.
local function JudgeShout()
    local db = ns.GetDB()
    local now = GetTime()
    if now - lastJudgeShout < db.judgeCooldown then return end
    lastJudgeShout = now
    SendChat(JUDGE_MSG, IsInInstance() and "SAY" or "EMOTE")
end

local function IsDivineIntervention(name) return MatchesSpell(name, DI_NAMES, DI_PATTERN) end

-- Group channels don't need a hardware event, unlike SAY outside instances.
local function DIAnnounce(destName)
    local channel = InInstanceGroup() and "INSTANCE_CHAT" or IsInRaid() and "RAID" or IsInGroup() and "PARTY"
    if not channel then return end
    local named = type(destName) == "string" and not issecret(destName) and destName ~= ""
    SendChat(named and DI_MSG:format(destName) or DI_MSG_NONAME, channel)
end

-- Combat log: shout when one of our own Judgements crits, announce our Divine Intervention casts.
-- Own frame, registered only while the addon and the judge shout or DI announce are on: the
-- combat log fires constantly and most users leave these off.
-- Cheap sub-event and setting checks run first; most events stop there.
local combatLogFrame = CreateFrame("Frame")
local playerGUID   -- set by Apply, before the frame can see any event
combatLogFrame:SetScript("OnEvent", function()
    local _, sub, _, src, _, _, _, _, destName, _, _, _, spellName, _, _, _, _, _, _, _, crit =
        CombatLogGetCurrentEventInfo()
    if issecret(sub) then return end
    local db = ns.GetDB()
    local judge = sub == "SPELL_DAMAGE" and db.judgeShout
    local di = sub == "SPELL_CAST_SUCCESS" and db.diAnnounce
    if not (judge or di) then return end
    if issecret(src) or src ~= playerGUID then return end
    if judge then
        if not issecret(crit) and crit and IsJudgement(spellName) then JudgeShout() end
    elseif IsDivineIntervention(spellName) then
        DIAnnounce(destName)
    end
end)

-- The client blocks (un)registering the combat log from addon code at times
-- (e.g. on login), so only touch it when the state actually has to change:
-- with both options off, which is the default, it's never touched.
local function Apply()
    local db = ns.GetDB()
    playerGUID = UnitGUID("player")
    SetEvent(combatLogFrame, "COMBAT_LOG_EVENT_UNFILTERED", db.enabled and (db.judgeShout or db.diAnnounce))
end

-- Called by SealCheck.lua on every PLAYER_ENTERING_WORLD (Paladins only).
local function Init()
    -- each time, in case a name wasn't cached yet
    LearnNames(JUDGE_SPELL_IDS, JUDGE_NAMES)
    LearnNames(DI_SPELL_IDS, DI_NAMES)
    Apply()
end

ns.Shouts = { Init = Init, Apply = Apply }
