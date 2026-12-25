-- SealCheck: in-combat "no seal" warning for WoW Forever.
-- Buffs are secret in combat, so seal state comes from:
--   out of combat: real aura scan (also learns each seal's duration + icon)
--   in combat:     your own seal casts + learned duration
-- Judgement doesn't consume the seal on Forever, so it isn't tracked.
-- Macros.lua, Shouts.lua, AuraWatch.lua and Options.lua load after this file and share helpers
-- through ns. The Judgement shout and Divine Intervention announce are in Shouts.lua.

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
local JUDGE_MSG = "BIG DAM JUDGE!"
local DEFAULT_DURATION = 30
local TICK = 0.2
local TEST_SECS = 3
local FALLBACK_ICON = "Interface\\Icons\\Ability_ThunderBolt"
local ATTACK_ICON = "Interface\\Icons\\Ability_MeleeDamage"
local AUTO_ATTACK_ID = 6603
local AURA_RETRY = 5    -- seconds between scan attempts while auras are unreadable out of combat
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

local announceKeys = {}
for _, c in ipairs(AURA_ANNOUNCE) do announceKeys[#announceKeys + 1] = c.key end
local ANNOUNCE_KEYS = table.concat(announceKeys, "|")   -- "self|party|say", for slash usage text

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
local inCombat = false
local combatStart = 0
local blind = true          -- seal state unknown (no scan yet, or a hidden cast), until a scan or a seal cast
local sealExpires = 0       -- GetTime() the current seal ends, 0 = none
local visual                -- current visual state: a VISUALS key, or nil
local timerText = ""
local lastPing = 0
local unlocked = false
local testUntil = 0
local autoAttacking = false
local swingFail             -- "toofar" | "facing": why the last swing couldn't land
local swingFailUntil = 0    -- GetTime() that warning lapses unless the error repeats
local lastSoft = 0          -- GetTime() of the last soft cue
local noAttackSince         -- GetTime() we first saw "in combat, not swinging", nil = n/a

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

-- Localized spell name, or nil if it isn't loaded yet or is secret.
local function SpellName(id)
    local name = C_Spell.GetSpellName(id)
    if not issecret(name) and type(name) == "string" and name ~= "" then return name end
end

-- A secret answer counts as known rather than lock the user out.
local function IsKnown(id)
    if not id then return false end
    local known = IsPlayerSpell(id)
    if issecret(known) then return true end
    return known and true or false
end

-- The global is deprecated on newer clients.
local SendChat = C_ChatInfo and C_ChatInfo.SendChatMessage or SendChatMessage

-- True in a battleground or other instance group, where party and raid chat can fail.
local function InInstanceGroup()
    return LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) or false
end

-- Only touch a registration when it has to change: the client can block these calls.
-- Extra arguments are the units for a unit event.
local function SetEvent(frame, event, on, ...)
    local has = frame:IsEventRegistered(event)
    if on and not has then
        if select("#", ...) > 0 then
            frame:RegisterUnitEvent(event, ...)
        else
            frame:RegisterEvent(event)
        end
    elseif has and not on then
        frame:UnregisterEvent(event)
    end
end

-- True while the client says auras can't be read.
local function AurasHidden()
    return C_Secrets and C_Secrets.ShouldAurasBeSecret and C_Secrets.ShouldAurasBeSecret() or false
end

-- Reads unit's helpful aura number i. Returns true, aura (nil past the last one),
-- or false if it can't be read. Reading a hidden aura is an error, not a secret
-- value, hence the pcall.
local function ReadBuff(unit, i)
    local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, "HELPFUL")
    if not ok or issecret(aura) then return false end
    if aura and issecret(aura.name) then return false end
    return true, aura
end

-- for the other files (db is set at login, so it's handed out through a function)
ns.Print = Print
ns.GetDB = function() return db end
ns.issecret = issecret
ns.SpellName = SpellName
ns.IsKnown = IsKnown
ns.SendChat = SendChat
ns.InInstanceGroup = InInstanceGroup
ns.SetEvent = SetEvent
ns.AurasHidden = AurasHidden
ns.ReadBuff = ReadBuff
ns.JUDGE_MSG = JUDGE_MSG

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
        local name = SpellName(id)
        if name then into[name] = true end
    end
end
ns.MatchesSpell, ns.LearnNames = MatchesSpell, LearnNames   -- Shouts.lua uses them too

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
    if not issecret(tex) and tex then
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

-- Shouts.lua and AuraWatch.lua load after this file, so look them up when called.
local function ApplyShouts() ns.Shouts.Apply() end
local function ApplyAuraWatch() ns.AuraWatch.Apply() end

-- the master switch also silences the shout, the announce and aura watch
local function ApplyEnabled()
    ApplyShouts()
    ApplyAuraWatch()
end

local TOGGLES = {
    { key = "enabled",     panel = "Enable " .. ADDON_TITLE, onChange = ApplyEnabled },
    { key = "sound",       panel = "Play warning sound",      cmd = "sound",   chat = "sound" },
    { key = "soundOther",  panel = "Soft sound for other warnings", cmd = "sound2", chat = "soft warning sound" },
    { key = "attackAlert", panel = "Warn when not auto attacking or swings can't land", cmd = "attack", chat = "auto attack warning" },
    { key = "hideMounted", panel = "Hide while mounted",      cmd = "mounted", chat = "hide while mounted" },
    { key = "hideVehicle", panel = "Hide while in a vehicle", cmd = "vehicle", chat = "hide in vehicle" },
    { key = "judgeShout",  panel = 'Say "' .. JUDGE_MSG .. '" on Judgement crits', cmd = "judge", chat = "judge shout",
      onChange = ApplyShouts },
    { key = "diAnnounce",  panel = "Announce Divine Intervention to your group", cmd = "di", chat = "divine intervention announce",
      onChange = ApplyShouts },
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
    RefreshOptions()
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

-- for Options.lua (db and unlocked change after load, so neither is handed out as a value)
ns.Settings = {
    TOGGLES = TOGGLES,
    NUMBERS = NUMBERS,
    SOUND_SLOTS = SOUND_SLOTS,
    SOUND_CHOICES = SOUND_CHOICES,
    AURA_ANNOUNCE = AURA_ANNOUNCE,
    defaults = defaults,
    FEEDBACK_LINKS = FEEDBACK_LINKS,
    DONATE_LINKS = DONATE_LINKS,
    VERSION = VERSION,
    ADDON_TITLE = ADDON_TITLE,
    FALLBACK_ICON = FALLBACK_ICON,
    SetToggle = SetToggle,
    SetNumber = SetNumber,
    SetSound = SetSound,
    SetAnnounce = SetAnnounce,
    SetUnlocked = SetUnlocked,
    StartTest = StartTest,
    ResetLayout = ResetLayout,
    SoundLabel = SoundLabel,
    FindAnnounce = FindAnnounce,
    IsUnlocked = function() return unlocked end,
    AddRefresher = function(fn) refreshers[#refreshers + 1] = fn end,
}

-- When the active seal ends: 0 = no seal, math.huge = no expiry, nil = auras
-- unreadable. Also learns the seal's duration and icon.
local function ReadSealExpiry()
    if AurasHidden() then return nil end
    local expires = 0
    local i = 1
    while true do
        local ok, aura = ReadBuff("player", i)
        if not ok then return nil end
        if not aura then break end
        if IsSeal(aura.name) then
            local dur, exp = aura.duration, aura.expirationTime
            if issecret(dur) or issecret(exp) then return nil end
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
    return expires
end

-- Only trusted out of combat. Auras can stay secret past combat lockdown (e.g.
-- just after a fight); then the state, blind included, is left alone and the scan
-- is retried, so a stale estimate doesn't carry into the next fight.
local retryPending = false
local function ScanAuras()
    if inCombat or InCombatLockdown() then return end   -- combat end rescans
    local expires = ReadSealExpiry()
    if expires then
        sealExpires = expires
        blind = false
    elseif not retryPending then
        retryPending = true
        C_Timer.After(AURA_RETRY, function()
            retryPending = false
            ScanAuras()
        end)
    end
end

-- Returns true if the cast changed tracked state.
local function OnCast(spellID)
    if issecret(spellID) then
        if not inCombat then return false end
        blind = true
        return true
    end
    local name = SpellName(spellID)
    if not IsSeal(name) then return false end
    sealExpires = GetTime() + (db.durations[name] or DEFAULT_DURATION)
    blind = false   -- a seen seal cast means we know the seal again
    SetIcon(C_Spell.GetSpellTexture(spellID))
    return true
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

        LearnNames(SEAL_SPELL_IDS, SEAL_NAMES)
        SealCheckDB = SealCheckDB or {}
        db = SealCheckDB
        for k, v in pairs(defaults) do
            if db[k] == nil then
                db[k] = type(v) == "table" and { unpack(v) } or v
            end
        end
        ApplyLayout()

        -- wrapped: pcall(ns.Options.Build) would raise outside it if Options.lua failed to load
        local ok, err = pcall(function() ns.Options.Build() end)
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
        LearnNames(SEAL_SPELL_IDS, SEAL_NAMES)   -- again, in case a name wasn't cached yet at login
        ns.Shouts.Init()      -- here, not at PLAYER_LOGIN, where the client can block it
        ns.AuraWatch.Init()   -- same: register nothing until loading is done
        inCombat = InCombatLockdown()
        local isCurrent = C_Spell and C_Spell.IsCurrentSpell or IsCurrentSpell
        local attacking = isCurrent and isCurrent(AUTO_ATTACK_ID)
        autoAttacking = not issecret(attacking) and attacking and true or false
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
        local _, msg = ...
        if issecret(msg) or type(msg) ~= "string" then return end
        local fail = SWING_ERRORS[msg]
        if not fail then return end
        swingFail = fail
        swingFailUntil = GetTime() + SWING_HOLD

    elseif event == "PLAYER_REGEN_DISABLED" then
        inCombat = true
        combatStart = GetTime()

    elseif event == "PLAYER_REGEN_ENABLED" then
        inCombat = false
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

-- Slash toggle: flip, print the new state.
local function FlipToggle(t)
    SetToggle(t.key, not db[t.key])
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
    "/seal auras list | announce <" .. ANNOUNCE_KEYS .. "> - party auras, group message",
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
        Print(db.enabled and "enabled" or "disabled")
    elseif cmd == "config" or cmd == "options" then
        ns.Options.Open()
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
        ns.Options.OpenMacros()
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
                Print(string.format("aura announce is %s. Usage: /seal auras announce <%s>",
                    FindAnnounce(db.auraAnnounce).label, ANNOUNCE_KEYS))
            end
        else
            Print("Usage: /seal auras | /seal auras list | /seal auras announce <" .. ANNOUNCE_KEYS .. ">")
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
        Print("seal: " .. s .. (blind and ", blind until a seal cast or readable buffs" or ""))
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
