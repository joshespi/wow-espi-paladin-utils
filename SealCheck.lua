-- SealCheck: in-combat "no seal" warning for WoW Forever.
-- Buffs are secret in combat, so seal state comes from:
--   out of combat: real aura scan (also learns each seal's duration + icon)
--   in combat:     your own seal casts + learned duration
-- Judgement doesn't consume the seal on Forever, so it isn't tracked.
-- Default macros live in Macros.lua; the two files share state through ns.

local _, ns = ...

local ADDON_TITLE = "Espi Paladin Utils"
local SEAL_PATTERN = "^Seal of "   -- English fallback when a name isn't in SEAL_NAMES
-- One rank of each seal; spell names don't change by rank, so these give the
-- client's localized names. Filled into SEAL_NAMES at login.
local SEAL_SPELL_IDS = {
    20154, -- Seal of Righteousness
    21082, -- Seal of the Crusader
    20375, -- Seal of Command
    20164, -- Seal of Justice
    20165, -- Seal of Light
    20166, -- Seal of Wisdom
}
local SEAL_NAMES = {}
-- Judgements that deal damage. The Classic combat log gives spellId 0, so
-- crits are matched by these localized names (filled at login).
local JUDGE_SPELL_IDS = {
    20187, -- Judgement of Righteousness
    20467, -- Judgement of Command
}
local JUDGE_NAMES = {}
local JUDGE_PATTERN = "^Judgement of "   -- English fallback
local JUDGE_MSG = "BIG DAM JUDGE!"
local DI_SPELL_IDS = {
    19752, -- Divine Intervention
}
local DI_NAMES = {}
local DI_PATTERN = "^Divine Intervention$"   -- English fallback
local DI_MSG = "Divine Intervention on %s! You're the chosen one. Hide somewhere safe, wait for the mobs to reset, and hopefully you can rez us :D"
local DI_MSG_NONAME = "Divine Intervention is out! Whoever got it: hide somewhere safe, wait for the mobs to reset, and hopefully you can rez us :D"
local DEFAULT_DURATION = 30
local TICK = 0.2
local TEST_SECS = 3
local FALLBACK_ICON = "Interface\\Icons\\Ability_ThunderBolt"
local ATTACK_ICON = "Interface\\Icons\\Ability_MeleeDamage"
local AUTO_ATTACK_ID = 6603
local SWING_HOLD = 3    -- seconds a failed-swing warning stays up after the last error
local NOATTACK_DELAY = 0.5  -- seconds not swinging before the cue shows
local SOFT_COOLDOWN = 2     -- min seconds between soft cues, so flapping states don't spam

-- Red error text the client prints when an auto-attack swing can't land.
local SWING_ERRORS = {}
if ERR_BADATTACKPOS then SWING_ERRORS[ERR_BADATTACKPOS] = "toofar" end        -- "You are too far away!"
if ERR_BADATTACKFACING then SWING_ERRORS[ERR_BADATTACKFACING] = "facing" end  -- "You are facing the wrong way!"

local defaults = {
    enabled = true,
    sound = true,
    soundOther = true,   -- soft one-shot cue for expiring / no attack / range / facing
    alertSound = "RAID_WARNING",  -- SOUNDKIT key for the "no seal" alert
    softSound = "MAP_PING",       -- SOUNDKIT key for the soft cues
    size = 64,
    point = { "CENTER", "UIParent", "CENTER", 0, 180 },
    warnTime = 5,        -- seconds left to show the "expiring" cue, 0 = off
    repeatEvery = 0,     -- re-ping sound every N sec while unsealed, 0 = off
    attackAlert = true,  -- warn when in combat but not auto attacking
    grace = 1,           -- seconds after combat start before alerting
    hideMounted = true,
    hideVehicle = true,
    judgeShout = false,  -- say JUDGE_MSG on Judgement crits
    judgeCooldown = 60,  -- min seconds between shouts
    diAnnounce = false,  -- announce Divine Intervention to group chat
    durations = {},      -- learned seal durations, by seal name
    macroPerChar = true, -- default macros go in per-character slots (false = account-wide)
    macroBlessing = 19740, -- spell ID the "blessing" macro casts (Blessing of Might)
    auraWatch = true,      -- warn when another Paladin in your party runs the same aura
    auraAnnounce = "self", -- also tell the group about a duplicate: "self" | "party" | "say"
}

-- Choices for auraAnnounce. The local warning always shows; these add a group message.
local AURA_ANNOUNCE = {
    { key = "self",  label = "Only me" },
    { key = "party", label = "Party chat" },
    { key = "say",   label = "Say" },   -- instances only; see the dropdown tooltip
}

local VISUALS = {
    alert  = { color = { 1, 0.25, 0.25 }, text = "NO SEAL", pulse = true },
    warn   = { color = { 1, 0.85, 0.2 },  text = "SEAL EXPIRING" },
    noattack = { color = { 1, 0.5, 0.1 }, text = "NO AUTO ATTACK", icon = ATTACK_ICON },
    toofar = { color = { 1, 0.5, 0.1 },   text = "TOO FAR", icon = ATTACK_ICON },
    facing = { color = { 1, 0.5, 0.1 },   text = "FACE TARGET", icon = ATTACK_ICON },
    unlock = { color = { 0.3, 1, 0.4 },   text = "DRAG ME" },
}

local issecret = issecretvalue or function() return false end

-- Dropdown choices (SOUNDKIT key, label). Entries the client lacks are dropped.
-- TELL_MESSAGE is deliberately absent: it's the whisper sound.
local SOUND_CHOICES = {}
local soundLabels = {}
for _, c in ipairs({
    { "RAID_WARNING", "Raid Warning" },
    { "MAP_PING", "Map Ping" },
    { "READY_CHECK", "Ready Check" },
    { "ALARM_CLOCK_WARNING_3", "Alarm Clock" },
    { "UI_BNET_TOAST", "Toast" },
    { "IG_PLAYER_INVITE", "Party Invite" },
    { "PVP_THROUGH_QUEUE", "PvP Queue" },
    { "LEVELUP", "Level Up" },
    { "AUCTION_WINDOW_OPEN", "Auction Bell" },
    { "IG_MAINMENU_OPTION_CHECKBOX_ON", "Click" },
}) do
    if SOUNDKIT and SOUNDKIT[c[1]] then
        SOUND_CHOICES[#SOUND_CHOICES + 1] = { key = c[1], label = c[2] }
        soundLabels[#soundLabels + 1] = c[2]
    end
end
local SOUND_LABELS = table.concat(soundLabels, " | ")   -- "Raid Warning | Map Ping | ...", for slash usage text

-- The entry of choices ({ key, label } entries) with this exact key, or nil.
local function FindChoice(key, choices)
    for _, c in ipairs(choices) do
        if c.key == key then return c end
    end
end

local function FindAnnounce(key)
    return FindChoice(key, AURA_ANNOUNCE) or AURA_ANNOUNCE[1]   -- unknown value acts as "Only me"
end

-- Unknown/missing key falls back to the per-setting default (fallbackKey).
local function SoundLabel(key, fallbackKey)
    local c = FindChoice(key, SOUND_CHOICES) or FindChoice(fallbackKey, SOUND_CHOICES)
    return c and c.label or "Default"
end

local function PlayChoice(key, fallbackKey)
    local id = SOUNDKIT and (SOUNDKIT[key] or (fallbackKey and SOUNDKIT[fallbackKey]))
    if id then PlaySound(id, "Master") end
end

-- Matches typed text to one of choices ({ key, label } entries) by label or key,
-- ignoring case, spaces, underscores.
local function Squash(s) return (s:lower():gsub("[%s_]", "")) end
local function MatchChoice(text, choices)
    local want = Squash(text)
    if want == "" then return nil end
    for _, c in ipairs(choices) do
        if Squash(c.label) == want or Squash(c.key) == want then return c end
    end
end

local db
local category              -- Settings category, if registered
local inCombat = false
local combatStart = 0
local blind = false         -- own cast came back secret; can't track this fight
local sealExpires = 0       -- GetTime() the current seal ends, 0 = none
local visual                -- current visual state: "alert" | "warn" | "unlock" | nil
local timerText = ""
local lastPing = 0
local unlocked = false
local testUntil = 0
local autoAttacking = false
local swingFail             -- "toofar" | "facing": why the last swing couldn't land
local swingFailUntil = 0    -- GetTime() that warning lapses unless the error repeats
local lastSoft = 0          -- GetTime() of the last soft cue
local noAttackSince         -- GetTime() we first saw "in combat, not swinging", nil = n/a
local lastJudgeShout = 0    -- GetTime() of the last judge shout

-- shown in the options panel; each list also backs its slash command
local FEEDBACK_LINKS = {   -- /seal discord
    { label = "Discord",       text = "https://discord.gg/6QXzmaSjW" },
    { label = "GitHub issues", text = "https://github.com/joshespi/espi-paladin-utils/issues" },
}
local DONATE_LINKS = {     -- /seal donate
    { label = "Bitcoin (BTC)",   text = "bc1q3742790fs0xe93nlcj3e4ta5m0fenykkt5euqq" },
    { label = "Venmo",           text = "https://venmo.com/u/Josh-Espinoza-18" },
    { label = "GitHub Sponsors", text = "https://github.com/sponsors/joshespi" },
}

local VERSION = (C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata)("SealCheck", "Version") or "?"

local function Print(msg)
    print("|cffff5555" .. ADDON_TITLE .. "|r: " .. msg)
end

-- for Macros.lua (db is set at login, so it's handed out through a function)
ns.Print = Print
ns.GetDB = function() return db end
ns.issecret = issecret

-- The soft cue, throttled; also used by AuraWatch.lua.
local function PlaySoftSound()
    local now = GetTime()
    if not db.soundOther or now - lastSoft < SOFT_COOLDOWN then return end
    PlayChoice(db.softSound, defaults.softSound)
    lastSoft = now
end
ns.PlaySoftSound = PlaySoftSound

-- name is a known localized spell name, or matches the English fallback pattern.
local function MatchesSpell(name, names, pattern)
    if issecret(name) or type(name) ~= "string" then return false end
    return names[name] or name:find(pattern) ~= nil
end

local function IsSeal(name) return MatchesSpell(name, SEAL_NAMES, SEAL_PATTERN) end

local function LearnNames(ids, into)
    for _, id in ipairs(ids) do
        local name = C_Spell.GetSpellName(id)
        if type(name) == "string" and not issecret(name) then
            into[name] = true
        end
    end
end

local function LearnSpellNames()
    LearnNames(SEAL_SPELL_IDS, SEAL_NAMES)
    LearnNames(JUDGE_SPELL_IDS, JUDGE_NAMES)
    LearnNames(DI_SPELL_IDS, DI_NAMES)
end

local function IsJudgement(name) return MatchesSpell(name, JUDGE_NAMES, JUDGE_PATTERN) end

-- Say in instances; SAY outside them needs a keypress, so emote instead.
local function JudgeShout()
    local now = GetTime()
    if now - lastJudgeShout < db.judgeCooldown then return end
    lastJudgeShout = now
    SendChatMessage(JUDGE_MSG, IsInInstance() and "SAY" or "EMOTE")
end

local function IsDivineIntervention(name) return MatchesSpell(name, DI_NAMES, DI_PATTERN) end

-- Group channels don't need a hardware event, unlike SAY outside instances.
local function DIAnnounce(destName)
    local channel = IsInRaid() and "RAID" or IsInGroup() and "PARTY"
    if not channel then return end
    local named = type(destName) == "string" and not issecret(destName) and destName ~= ""
    SendChatMessage(named and DI_MSG:format(destName) or DI_MSG_NONAME, channel)
end

-- Combat log: shout when one of our own Judgements crits, announce our Divine Intervention casts.
-- Own frame, registered only while the judge shout or DI announce is on: the
-- combat log fires constantly and most users leave these off.
-- Cheap sub-event and setting checks run first; most events stop there.
local combatLogFrame = CreateFrame("Frame")
local playerGUID   -- set by ApplyCombatLog, before the frame can see any event
combatLogFrame:SetScript("OnEvent", function()
    local _, sub, _, src, _, _, _, _, destName, _, _, _, spellName, _, _, _, _, _, _, _, crit =
        CombatLogGetCurrentEventInfo()
    if issecret(sub) then return end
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
local function ApplyCombatLog()
    playerGUID = UnitGUID("player")
    local want = db.judgeShout or db.diAnnounce
    local has = combatLogFrame:IsEventRegistered("COMBAT_LOG_EVENT_UNFILTERED")
    if want and not has then
        combatLogFrame:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
    elseif has and not want then
        combatLogFrame:UnregisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
    end
end

-- warning frame

local warn = CreateFrame("Frame", "SealCheckWarning", UIParent)
warn:SetFrameStrata("HIGH")
warn:SetClampedToScreen(true)
warn:SetMovable(true)
warn:EnableMouse(false)
warn:RegisterForDrag("LeftButton")
warn:Hide()

local icon = warn:CreateTexture(nil, "ARTWORK")
icon:SetAllPoints()
icon:SetDesaturated(true)

local border = warn:CreateTexture(nil, "BACKGROUND", nil, -1)
border:SetPoint("TOPLEFT", -2, 2)
border:SetPoint("BOTTOMRIGHT", 2, -2)
border:SetColorTexture(1, 1, 1, 1)

local label = warn:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
label:SetPoint("TOP", warn, "BOTTOM", 0, -4)

local timer = warn:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
timer:SetPoint("CENTER", warn, "CENTER", 0, 0)
timer:SetTextColor(1, 1, 1)

local pulse = warn:CreateAnimationGroup()
pulse:SetLooping("BOUNCE")
local fade = pulse:CreateAnimation("Alpha")
fade:SetFromAlpha(1)
fade:SetToAlpha(0.3)
fade:SetDuration(0.5)

warn:SetScript("OnDragStart", warn.StartMoving)
warn:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local p, _, rp, x, y = self:GetPoint()
    db.point = { p, "UIParent", rp, x, y }
end)

local fontPath = GameFontNormalLarge:GetFont()

local function ApplyLayout()
    local p = db.point
    warn:ClearAllPoints()
    warn:SetPoint(p[1], UIParent, p[3], p[4], p[5])
    warn:SetSize(db.size, db.size)
    label:SetFont(fontPath, math.max(10, math.floor(db.size * 0.28)), "OUTLINE")
    timer:SetFont(fontPath, math.max(10, math.floor(db.size * 0.4)), "OUTLINE")
end

local function SetIcon(tex)
    if tex and not issecret(tex) then
        db.lastIcon = tex   -- applied to the frame by ApplyVisual
    end
end

-- state

-- Event frame doubles as the ticker: its OnUpdate only runs while it is shown,
-- and Update() shows it only while something can change on its own.
local ev = CreateFrame("Frame")

local function CombatState(now)
    -- cleared on every path; only the no-attack branch below keeps it alive
    local since = noAttackSince
    noAttackSince = nil
    if not db.enabled or not inCombat then return nil end
    if UnitIsDeadOrGhost("player") then return nil end
    if db.hideMounted and IsMounted() then return nil end
    if db.hideVehicle and UnitInVehicle and UnitInVehicle("player") then return nil end

    local settled = now >= combatStart + db.grace
    if not blind then
        if now >= sealExpires then
            if settled then return "alert" end
        elseif db.warnTime > 0 and sealExpires - now <= db.warnTime then
            return "warn"
        end
    end

    local wantsSwing = settled and db.attackAlert
        and UnitExists("target") and UnitCanAttack("player", "target")
        and not UnitIsDeadOrGhost("target") and UnitAffectingCombat("target")
    if wantsSwing and not autoAttacking then
        -- brief debounce so a swing toggling on doesn't flash the cue
        noAttackSince = since or now
        if now - noAttackSince >= NOATTACK_DELAY then return "noattack" end
        return nil
    end
    -- auto attack is on, but swings are bouncing off range/facing
    if wantsSwing and now < swingFailUntil then return swingFail end
    return nil
end

local function GetState(now)
    if now < testUntil then return "alert" end
    return CombatState(now) or (unlocked and "unlock" or nil)
end

local function ApplyVisual(state)
    if state == visual then return end
    visual = state
    local v = state and VISUALS[state]
    if v and v.pulse then
        pulse:Play()
    else
        pulse:Stop()
        warn:SetAlpha(1)
    end
    if not v then
        warn:Hide()
        return
    end
    local r, g, b = unpack(v.color)
    icon:SetTexture(v.icon or db.lastIcon or FALLBACK_ICON)
    icon:SetVertexColor(r, g, b)
    border:SetVertexColor(r, g, b)
    label:SetTextColor(r, g, b)
    label:SetText(v.text)
    warn:Show()
end

local function Update()
    local now = GetTime()
    local state = GetState(now)

    if state == "alert" then
        local fresh = visual ~= "alert"
        local again = db.repeatEvery > 0 and now - lastPing >= db.repeatEvery
        if db.sound and (fresh or again) then
            PlayChoice(db.alertSound, defaults.alertSound)
            lastPing = now
        end
    elseif state and state ~= "unlock" and state ~= visual then
        PlaySoftSound()
    end

    -- countdown on the icon while the seal is about to drop
    local t = state == "warn" and string.format("%d", math.max(0, math.ceil(sealExpires - now))) or ""
    if t ~= timerText then
        timer:SetText(t)
        timerText = t
    end

    ApplyVisual(state)

    if inCombat or now < testUntil then ev:Show() else ev:Hide() end
end

-- settings: every change from the options panel or slash commands goes through here

local refreshers = {}

local function RefreshOptions()
    for _, r in ipairs(refreshers) do r() end
end
ns.RefreshOptions = RefreshOptions   -- Macros.lua calls this after creating/updating

local NUMBERS = {
    { key = "size",        cmd = "size",   lo = 16, hi = 256, step = 4,   fmt = "%d px",  onChange = ApplyLayout,
      panel = "Icon size",                    chat = "size",               unit = "px" },
    { key = "warnTime",    cmd = "warn",   lo = 0,  hi = 15,  step = 1,   fmt = "%d s",
      panel = "Expiring warning (0 = off)",   chat = "expiring warning",   unit = "s (0 = off)" },
    { key = "repeatEvery", cmd = "repeat", lo = 0,  hi = 30,  step = 1,   fmt = "%d s",
      panel = "Repeat sound every (0 = off)", chat = "repeat sound",       unit = "s (0 = off)" },
    { key = "grace",       cmd = "grace",  lo = 0,  hi = 5,   step = 0.5, fmt = "%.1f s",
      panel = "Combat-start grace",           chat = "combat-start grace", unit = "s" },
    { key = "judgeCooldown", cmd = "judgecd", lo = 0, hi = 300, step = 5, fmt = "%d s",
      panel = "Judge shout cooldown",         chat = "judge shout cooldown", unit = "s" },
}

-- AuraWatch.lua loads after this file, so look it up when called.
local function ApplyAuraWatch() ns.AuraWatch.Apply() end

local TOGGLES = {
    { key = "enabled",     panel = "Enable " .. ADDON_TITLE, onChange = ApplyAuraWatch },
    { key = "sound",       panel = "Play warning sound",      cmd = "sound",   chat = "sound" },
    { key = "soundOther",  panel = "Soft sound for other warnings", cmd = "sound2", chat = "soft warning sound" },
    { key = "attackAlert", panel = "Warn when not auto attacking or swings can't land", cmd = "attack", chat = "auto attack warning" },
    { key = "hideMounted", panel = "Hide while mounted",      cmd = "mounted", chat = "hide while mounted" },
    { key = "hideVehicle", panel = "Hide while in a vehicle", cmd = "vehicle", chat = "hide in vehicle" },
    { key = "judgeShout",  panel = 'Say "' .. JUDGE_MSG .. '" on Judgement crits', cmd = "judge", chat = "judge shout",
      onChange = ApplyCombatLog },
    { key = "diAnnounce",  panel = "Announce Divine Intervention to your group", cmd = "di", chat = "divine intervention announce",
      onChange = ApplyCombatLog },
    -- no cmd: /seal auras also has subcommands, so the slash handler toggles it
    { key = "auraWatch",   panel = "Warn when another Paladin in your party runs the same aura", chat = "aura watch",
      onChange = ApplyAuraWatch },
}

local SOUND_SLOTS = {
    { key = "alertSound", cmd = "alertsound", panel = "Alert sound (no seal)",       chat = "alert sound" },
    { key = "softSound",  cmd = "softsound",  panel = "Soft sound (other warnings)", chat = "soft sound" },
}

local NUMBER_CMDS, TOGGLE_CMDS, TOGGLE_KEYS, SOUND_CMDS = {}, {}, {}, {}
for _, n in ipairs(NUMBERS) do NUMBER_CMDS[n.cmd] = n end
for _, t in ipairs(TOGGLES) do
    TOGGLE_KEYS[t.key] = t
    if t.cmd then TOGGLE_CMDS[t.cmd] = t end
end
for _, s in ipairs(SOUND_SLOTS) do SOUND_CMDS[s.cmd] = s end

local function SetNumber(n, v)
    v = math.floor(v / n.step + 0.5) * n.step
    db[n.key] = math.max(n.lo, math.min(n.hi, v))
    if n.onChange then n.onChange() end
    Update()
end

local function SetToggle(key, v)
    db[key] = v
    local t = TOGGLE_KEYS[key]
    if t and t.onChange then t.onChange() end
    Update()
end

local function SetSound(key, choice)
    db[key] = choice.key
    PlayChoice(choice.key)   -- preview
    RefreshOptions()
end

local function SetAnnounce(choice)
    db.auraAnnounce = choice.key
    RefreshOptions()
end

local function SetUnlocked(v)
    unlocked = v
    warn:EnableMouse(v)
    RefreshOptions()
    Update()
end

local function StartTest()
    testUntil = GetTime() + TEST_SECS
    Update()
end

local function ResetLayout()
    db.point = { unpack(defaults.point) }
    db.size = defaults.size
    ApplyLayout()
    RefreshOptions()
end

-- Only trusted out of combat. Bails without touching state if anything is secret.
-- Auras can stay secret past combat lockdown (e.g. just after a fight); reading
-- one then is an error, not a secret value, so check first and pcall the read.
local function ScanAuras()
    if inCombat or InCombatLockdown() then return end
    if C_Secrets and C_Secrets.ShouldAurasBeSecret and C_Secrets.ShouldAurasBeSecret() then return end
    local expires = 0
    local i = 1
    while true do
        local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
        if not ok then return end
        if aura == nil then break end
        if issecret(aura) or issecret(aura.name) then return end
        if IsSeal(aura.name) then
            local dur, exp = aura.duration, aura.expirationTime
            if issecret(dur) or issecret(exp) then return end
            if dur and dur > 0 then
                db.durations[aura.name] = dur
                expires = exp
            else
                expires = math.huge
            end
            SetIcon(aura.icon)
            break
        end
        i = i + 1
    end
    sealExpires = expires
end

-- Returns true if the cast changed tracked state.
local function OnCast(spellID)
    if issecret(spellID) then
        if not inCombat then return false end
        blind = true
        return true
    end
    local name = C_Spell.GetSpellName(spellID)
    if not IsSeal(name) then return false end
    sealExpires = GetTime() + (db.durations[name] or DEFAULT_DURATION)
    blind = false   -- a seen seal cast means we know the seal again
    SetIcon(C_Spell.GetSpellTexture(spellID))
    return true
end

-- options panel

-- Shared widgets for both option pages. Each registers its own refresher.

-- Checkbox with a clickable label at (x, y). Returns the CheckButton.
-- isChecked(): current state. onToggle(value): called with the new boolean.
local function MakeCheckbox(panel, x, y, label, isChecked, onToggle)
    local cb = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
    cb:SetPoint("TOPLEFT", x, y)
    local fs = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    fs:SetPoint("LEFT", cb, "RIGHT", 4, 0)
    fs:SetText(label)
    cb:SetHitRectInsets(0, -(fs:GetStringWidth() + 4), 0, 0)  -- label clickable too (after SetText: needs the width)
    cb:SetScript("OnClick", function(self)
        onToggle(self:GetChecked() and true or false)
    end)
    refreshers[#refreshers + 1] = function() cb:SetChecked(isChecked()) end
    return cb
end

-- Labelled dropdown with its label at (x, y); the dropdown hangs below it.
-- choiceText(c): menu entry text. isChecked(c): is this the current choice.
-- onPick(c): called after the menu closes. getText(): the closed dropdown's text.
local function MakeDropdown(panel, frameName, x, y, label, choices, choiceText, isChecked, onPick, getText)
    local fs = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    fs:SetPoint("TOPLEFT", x, y)
    fs:SetText(label)
    local dd = CreateFrame("Frame", frameName, panel, "UIDropDownMenuTemplate")
    dd:SetPoint("TOPLEFT", fs, "BOTTOMLEFT", -16, -2)
    UIDropDownMenu_SetWidth(dd, 180)
    UIDropDownMenu_Initialize(dd, function()
        for _, c in ipairs(choices) do
            local info = UIDropDownMenu_CreateInfo()
            info.text = choiceText(c)
            info.checked = isChecked(c)
            info.func = function()
                CloseDropDownMenus()
                onPick(c)
            end
            UIDropDownMenu_AddButton(info)
        end
    end)
    refreshers[#refreshers + 1] = function() UIDropDownMenu_SetText(dd, getText()) end
    return dd
end

local macroCategory         -- "Macros" subcategory (or legacy sub-panel), if registered
local MACRO_ROW_HEIGHT = 50
local MACRO_ROW_WIDTH = 560

-- Macros get their own sub-page: the main page is already full height.
-- parent: the Settings category (modern) or the main panel (legacy).
local function BuildMacroOptions(parent)
    local M = ns.Macros

    local panel = CreateFrame("Frame")
    panel.name = "Macros"
    panel.parent = ADDON_TITLE   -- legacy InterfaceOptions nesting

    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalHuge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("Macros")

    local sub = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
    sub:SetText("Ready-made Paladin macros. Create puts one on your cursor for an action bar.")

    -- per-character checkbox
    MakeCheckbox(panel, 16, -64, "Per-character macros",
        function() return db.macroPerChar end,
        function(v) SetToggle("macroPerChar", v) end)

    -- blessing dropdown, to the right of the checkbox
    local function BlessingLabel(id) return M.SpellName(id) or ("spell " .. id) end
    MakeDropdown(panel, "SealCheckDropdownMacroBlessing", 260, -60, '"Blessing" macro casts',
        M.blessings, BlessingLabel,
        function(id) return M.CurrentBlessing() == id end,
        function(id) M.SetBlessing(id) end,
        function() return BlessingLabel(M.CurrentBlessing()) end)

    -- template rows in a scroll frame
    local scroll = CreateFrame("ScrollFrame", "SealCheckMacroScroll", panel, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 16, -120)
    scroll:SetPoint("BOTTOMRIGHT", -32, 16)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(MACRO_ROW_WIDTH, #M.templates * MACRO_ROW_HEIGHT)
    scroll:SetScrollChild(content)

    for i, t in ipairs(M.templates) do
        local row = CreateFrame("Frame", nil, content)
        row:SetSize(MACRO_ROW_WIDTH, MACRO_ROW_HEIGHT)
        row:SetPoint("TOPLEFT", 0, -(i - 1) * MACRO_ROW_HEIGHT)

        local ic = row:CreateTexture(nil, "ARTWORK")
        ic:SetSize(32, 32)
        ic:SetPoint("TOPLEFT", 0, -2)

        local btn = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
        btn:SetSize(90, 22)
        btn:SetPoint("TOPRIGHT", 0, -2)
        btn:SetScript("OnClick", function() M.Create(t.key) end)

        local nameFs = row:CreateFontString(nil, "ARTWORK", "GameFontNormal")
        nameFs:SetPoint("TOPLEFT", ic, "TOPRIGHT", 8, 0)
        nameFs:SetJustifyH("LEFT")

        local descFs = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        descFs:SetPoint("LEFT", nameFs, "RIGHT", 8, 0)
        descFs:SetPoint("RIGHT", btn, "LEFT", -8, 0)
        descFs:SetJustifyH("LEFT")
        descFs:SetWordWrap(false)

        local prevFs = row:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
        prevFs:SetPoint("TOPLEFT", nameFs, "BOTTOMLEFT", 0, -4)
        prevFs:SetPoint("RIGHT", btn, "LEFT", -8, 0)
        prevFs:SetJustifyH("LEFT")

        refreshers[#refreshers + 1] = function()
            local info = M.Info(t)
            ic:SetTexture(info.icon or FALLBACK_ICON)
            ic:SetDesaturated(not info.learned)
            nameFs:SetText(t.name .. " - " .. (info.spellName or "?"))
            if info.learned then
                nameFs:SetTextColor(1, 0.82, 0)
                descFs:SetText(t.desc)
            else
                nameFs:SetTextColor(0.5, 0.5, 0.5)
                descFs:SetText("Not learned yet")
            end
            prevFs:SetText(info.body and (info.body:gsub("\n", "   ")) or "")
            btn:SetText(info.exists and "Update" or "Create")
            btn:SetEnabled(info.learned)
        end
    end

    panel:SetScript("OnShow", RefreshOptions)
    -- keep Create/Update labels right when macros change elsewhere (e.g. /macro);
    -- OnShow covers changes made while the page was hidden
    panel:RegisterEvent("UPDATE_MACROS")
    panel:SetScript("OnEvent", function(self)
        if self:IsVisible() then RefreshOptions() end
    end)

    if Settings and Settings.RegisterCanvasLayoutSubcategory and type(parent) == "table" and parent.GetID then
        macroCategory = Settings.RegisterCanvasLayoutSubcategory(parent, panel, panel.name)
    elseif InterfaceOptions_AddCategory then
        InterfaceOptions_AddCategory(panel)
        macroCategory = panel
    end
end

local function BuildOptions()
    local panel = CreateFrame("Frame")
    panel.name = ADDON_TITLE

    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalHuge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText(ADDON_TITLE)

    local sub = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
    sub:SetText("Warns you in combat when you have no Seal active.  v" .. VERSION)

    local y = -80

    local function Check(t)
        MakeCheckbox(panel, 16, y, t.panel,
            function() return db[t.key] end,
            function(v) SetToggle(t.key, v) end)
        y = y - 28
    end

    local sliderCount = 0
    local function Slider(n)
        sliderCount = sliderCount + 1
        local name = "SealCheckSlider" .. sliderCount
        local s = CreateFrame("Slider", name, panel, "OptionsSliderTemplate")
        s:SetPoint("TOPLEFT", 24, y - 16)
        s:SetWidth(220)
        s:SetMinMaxValues(n.lo, n.hi)
        s:SetValueStep(n.step)
        if s.SetObeyStepOnDrag then s:SetObeyStepOnDrag(true) end
        local low = s.Low or _G[name .. "Low"]
        local high = s.High or _G[name .. "High"]
        local txt = s.Text or _G[name .. "Text"]
        if low then low:SetText(n.lo) end
        if high then high:SetText(n.hi) end
        local updating = false
        local function show(v)
            if txt then txt:SetText(n.panel .. ": " .. string.format(n.fmt, v)) end
        end
        s:SetScript("OnValueChanged", function(_, v)
            show(v)
            if not updating then SetNumber(n, v) end
        end)
        refreshers[#refreshers + 1] = function()
            updating = true
            s:SetValue(db[n.key])
            show(db[n.key])
            updating = false
        end
        y = y - 48
    end

    local function Button(text, onClick, x)
        local b = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
        b:SetSize(120, 24)
        b:SetPoint("TOPLEFT", x, y)
        b:SetText(text)
        b:SetScript("OnClick", onClick)
        return b
    end

    local DROPDOWN_X, DROPDOWN_COL_WIDTH, DROPDOWN_ROW_HEIGHT = 16, 244, 56

    local function SoundDropdown(s, x)
        local key = s.key
        MakeDropdown(panel, "SealCheckDropdown" .. key, x, y, s.panel,
            SOUND_CHOICES,
            function(c) return c.label end,
            function(c) return db[key] == c.key end,
            function(c) SetSound(key, c) end,   -- refresh sets the dropdown text
            function() return SoundLabel(db[key], defaults[key]) end)
    end

    for _, t in ipairs(TOGGLES) do Check(t) end
    y = y - 8
    -- side by side to save vertical space
    for i, s in ipairs(SOUND_SLOTS) do
        SoundDropdown(s, DROPDOWN_X + (i - 1) * DROPDOWN_COL_WIDTH)
    end
    y = y - DROPDOWN_ROW_HEIGHT
    -- aura watch group message, its own row
    local announceDD = MakeDropdown(panel, "SealCheckDropdownAuraAnnounce",
        DROPDOWN_X, y, "Also tell the group",
        AURA_ANNOUNCE,
        function(c) return c.label end,
        function(c) return FindAnnounce(db.auraAnnounce).key == c.key end,
        SetAnnounce,
        function() return FindAnnounce(db.auraAnnounce).label end)
    announceDD:EnableMouse(true)
    announceDD:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Also tell the group")
        GameTooltip:AddLine("Sends a short message for a sure double aura. The local warning always shows.", 1, 1, 1, true)
        GameTooltip:AddLine("Say only works inside instances; outside, you just get the local warning.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    announceDD:SetScript("OnLeave", function() GameTooltip:Hide() end)
    y = y - DROPDOWN_ROW_HEIGHT
    for _, n in ipairs(NUMBERS) do Slider(n) end
    y = y - 8

    local lockBtn = Button("Unlock", function() SetUnlocked(not unlocked) end, 16)
    refreshers[#refreshers + 1] = function() lockBtn:SetText(unlocked and "Lock" or "Unlock") end
    Button("Test", StartTest, 144)
    Button("Reset position", ResetLayout, 272)
    y = y - 40

    local function CopyBox(label, text)
        local fs = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        fs:SetPoint("TOPLEFT", 16, y - 3)
        fs:SetText(label)
        local box = CreateFrame("EditBox", nil, panel, "InputBoxTemplate")
        box:SetSize(340, 20)
        box:SetPoint("TOPLEFT", 136, y)
        box:SetAutoFocus(false)
        box:SetText(text)
        box:SetCursorPosition(0)
        box:SetScript("OnEditFocusGained", box.HighlightText)
        box:SetScript("OnTextChanged", function(self, user)
            if user then self:SetText(text); self:HighlightText() end
        end)
        box:SetScript("OnEscapePressed", box.ClearFocus)
        y = y - 24
    end

    local links = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    links:SetPoint("TOPLEFT", 16, y)
    links:SetText("Feedback and donations (Ctrl+C to copy)")
    y = y - 20
    for _, l in ipairs(FEEDBACK_LINKS) do CopyBox(l.label, l.text) end
    for _, l in ipairs(DONATE_LINKS) do CopyBox(l.label, l.text) end

    panel:SetScript("OnShow", RefreshOptions)

    -- the Macros page is optional: a failure there mustn't cost the main panel
    local function AddMacroPage(parent)
        local ok, err = pcall(BuildMacroOptions, parent)
        if not ok then Print("macro options failed: " .. tostring(err)) end
    end

    if Settings and Settings.RegisterCanvasLayoutCategory then
        category = Settings.RegisterCanvasLayoutCategory(panel, panel.name)
        AddMacroPage(category)
        Settings.RegisterAddOnCategory(category)
    elseif InterfaceOptions_AddCategory then
        InterfaceOptions_AddCategory(panel)
        category = panel
        AddMacroPage(panel)
    end
end

local function OpenCategory(cat)
    if Settings and Settings.OpenToCategory and cat.GetID then
        Settings.OpenToCategory(cat:GetID())
    elseif InterfaceOptionsFrame_OpenToCategory then
        -- called twice: the first call on a fresh UI can land on the wrong page
        InterfaceOptionsFrame_OpenToCategory(cat)
        InterfaceOptionsFrame_OpenToCategory(cat)
    end
end

local function OpenOptions()
    if not category then
        Print("options panel unavailable")
    else
        OpenCategory(category)
    end
end

local function OpenMacroOptions()
    if macroCategory then
        OpenCategory(macroCategory)
    elseif category then
        OpenCategory(category)
        Print("macro page unavailable; use /seal macro list and /seal macro create <key>")
    else
        Print("options panel unavailable; use /seal macro list and /seal macro create <key>")
    end
end

-- events

ev:RegisterEvent("PLAYER_LOGIN")

local acc = 0
local function OnTick(_, dt)
    acc = acc + dt
    if acc < TICK then return end
    acc = 0
    Update()
end

ev:SetScript("OnEvent", function(self, event, ...)
    if event == "PLAYER_LOGIN" then
        local _, class = UnitClass("player")
        if class ~= "PALADIN" then return end

        LearnSpellNames()
        SealCheckDB = SealCheckDB or {}
        db = SealCheckDB
        for k, v in pairs(defaults) do
            if db[k] == nil then
                db[k] = type(v) == "table" and { unpack(v) } or v
            end
        end
        ApplyLayout()

        local ok, err = pcall(BuildOptions)
        if not ok then Print("options panel failed: " .. tostring(err)) end

        self:RegisterEvent("PLAYER_ENTERING_WORLD")
        self:RegisterEvent("PLAYER_REGEN_DISABLED")
        self:RegisterEvent("PLAYER_REGEN_ENABLED")
        self:RegisterEvent("PLAYER_DEAD")
        self:RegisterEvent("PLAYER_ENTER_COMBAT")
        self:RegisterEvent("PLAYER_LEAVE_COMBAT")
        self:RegisterEvent("PLAYER_TARGET_CHANGED")
        self:RegisterEvent("UI_ERROR_MESSAGE")
        self:RegisterUnitEvent("UNIT_AURA", "player")
        self:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
        self:SetScript("OnUpdate", OnTick)

    elseif event == "PLAYER_ENTERING_WORLD" then
        LearnSpellNames()   -- again, in case a name wasn't cached yet at login
        ApplyCombatLog()    -- here, not at PLAYER_LOGIN, where the client can block it
        ns.AuraWatch.Init()   -- same: register nothing until loading is done
        inCombat = InCombatLockdown()
        local isCurrent = C_Spell and C_Spell.IsCurrentSpell or IsCurrentSpell
        autoAttacking = isCurrent and isCurrent(AUTO_ATTACK_ID) and true or false
        if inCombat then
            -- reloaded mid-fight: auras are secret and we missed the casts
            combatStart = GetTime()
            blind = true
        end
        ScanAuras()

    elseif event == "PLAYER_ENTER_COMBAT" then
        autoAttacking = true

    elseif event == "PLAYER_LEAVE_COMBAT" then
        autoAttacking = false
        swingFailUntil = 0

    elseif event == "PLAYER_TARGET_CHANGED" then
        swingFailUntil = 0

    elseif event == "UI_ERROR_MESSAGE" then
        -- (errorType, message) on current clients, (message) on old ones
        local a, b = ...
        local msg = b or a
        if issecret(msg) or type(msg) ~= "string" then return end
        local fail = SWING_ERRORS[msg]
        if not fail then return end
        swingFail = fail
        swingFailUntil = GetTime() + SWING_HOLD

    elseif event == "PLAYER_REGEN_DISABLED" then
        inCombat = true
        combatStart = GetTime()
        blind = false

    elseif event == "PLAYER_REGEN_ENABLED" then
        inCombat = false
        blind = false
        swingFailUntil = 0
        ScanAuras()

    elseif event == "PLAYER_DEAD" then
        sealExpires = 0

    elseif event == "UNIT_AURA" then
        if inCombat then return end   -- auras are secret; the tick covers combat
        ScanAuras()

    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        local _, _, spellID = ...
        if not OnCast(spellID) then return end
    end

    Update()
end)

-- slash

local function OnOff(v) return v and "on" or "off" end

-- Slash toggle: flip, sync the panel, print the new state.
local function FlipToggle(t)
    SetToggle(t.key, not db[t.key])
    RefreshOptions()
    Print(t.chat .. " " .. OnOff(db[t.key]))
end

local function PrintLinks(links)
    for _, l in ipairs(links) do Print(l.label .. ": " .. l.text) end
end

local HELP = {
    "/seal config - open options panel",
    "/seal unlock | lock - move the icon",
    "/seal test - preview the alert",
    "/seal toggle | sound | sound2 | attack | mounted | vehicle | judge | di - toggles",
    "/seal size <16-256> | warn <sec> | repeat <sec> | grace <sec> | judgecd <sec>",
    "/seal alertsound <name> | softsound <name> - pick sounds",
    "/seal reset | status",
    "/seal auras - toggle the double-aura warning",
    "/seal auras list | announce <self|party|say> - party auras, group message",
    "/seal macros - open the macro options",
    "/seal macro list | create <key> - default Paladin macros",
    "/seal discord - Discord and GitHub issues",
    "/seal donate - donation links",
}

SLASH_SEALCHECK1 = "/sealcheck"
SLASH_SEALCHECK2 = "/seal"
SlashCmdList.SEALCHECK = function(msg)
    if not db then
        Print("paladin only")
        return
    end
    local cmd, arg = (msg or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
    local n, t, snd = NUMBER_CMDS[cmd], TOGGLE_CMDS[cmd], SOUND_CMDS[cmd]

    if snd then
        local c = MatchChoice(arg, SOUND_CHOICES)
        if c then
            SetSound(snd.key, c)
            Print(snd.chat .. " set to " .. c.label)
        else
            if arg ~= "" then Print("unknown sound: " .. arg) end
            Print(string.format("%s is %s. Usage: /seal %s <%s>",
                snd.chat, SoundLabel(db[snd.key], defaults[snd.key]), cmd, SOUND_LABELS))
        end
    elseif n then
        local num = tonumber(arg)
        if num then
            SetNumber(n, num)
            RefreshOptions()
            Print(string.format("%s set to %s%s", n.chat, tostring(db[n.key]), n.unit))
        else
            Print(string.format("%s is %s%s. Usage: /seal %s <%s-%s>",
                n.chat, tostring(db[n.key]), n.unit, cmd, n.lo, n.hi))
        end
    elseif t then
        FlipToggle(t)
    elseif cmd == "toggle" then
        SetToggle("enabled", not db.enabled)
        RefreshOptions()
        Print(db.enabled and "enabled" or "disabled")
    elseif cmd == "config" or cmd == "options" then
        OpenOptions()
    elseif cmd == "unlock" then
        SetUnlocked(true)
        Print("unlocked, drag to move. /seal lock when done")
    elseif cmd == "lock" then
        SetUnlocked(false)
        Print("locked")
    elseif cmd == "test" then
        StartTest()
        Print(string.format("previewing alert for %ds", TEST_SECS))
    elseif cmd == "macros" then
        OpenMacroOptions()
    elseif cmd == "macro" then
        local sub, key = arg:match("^(%S*)%s*(.-)$")
        if sub == "list" then
            ns.Macros.List()
        elseif sub == "create" and key ~= "" then
            ns.Macros.Create(key)
        else
            Print("Usage: /seal macro list | /seal macro create <key>")
        end
    elseif cmd == "auras" then
        local sub, rest = arg:match("^(%S*)%s*(.-)$")
        if sub == "" then
            FlipToggle(TOGGLE_KEYS.auraWatch)
        elseif sub == "list" then
            ns.AuraWatch.List()
        elseif sub == "announce" then
            local c = MatchChoice(rest, AURA_ANNOUNCE)
            if c then
                SetAnnounce(c)
                Print("aura announce set to " .. c.label)
            else
                if rest ~= "" then Print("unknown choice: " .. rest) end
                Print(string.format("aura announce is %s. Usage: /seal auras announce <self|party|say>",
                    FindAnnounce(db.auraAnnounce).label))
            end
        else
            Print("Usage: /seal auras | /seal auras list | /seal auras announce <self|party|say>")
        end
    elseif cmd == "discord" then
        PrintLinks(FEEDBACK_LINKS)
    elseif cmd == "donate" then
        PrintLinks(DONATE_LINKS)
    elseif cmd == "reset" then
        ResetLayout()
        Print("position and size reset")
    elseif cmd == "status" then
        local left = sealExpires - GetTime()
        local s = sealExpires == 0 and "none"
            or sealExpires == math.huge and "no expiry"
            or left > 0 and string.format("%.0fs left (est.)", left)
            or "expired"
        Print("v" .. VERSION .. " " .. OnOff(db.enabled))
        Print("seal: " .. s .. (blind and ", blind this fight" or ""))
        Print(string.format("judge shout: %s, %ds cooldown", OnOff(db.judgeShout), db.judgeCooldown))
        Print("divine intervention announce: " .. OnOff(db.diAnnounce))
        Print(string.format("aura watch: %s, also tell: %s", OnOff(db.auraWatch), FindAnnounce(db.auraAnnounce).label))
        for name, dur in pairs(db.durations) do
            Print(string.format("  %s = %ds", name, dur))
        end
    else
        for _, line in ipairs(HELP) do Print(line) end
    end
end
