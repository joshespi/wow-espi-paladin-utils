-- Aura watch: warns when another Paladin in your party runs the same aura.
-- Paladin auras only reach your own party (5-man subgroup) and same-name
-- auras don't stack, so two Paladins on Devotion in one party waste one aura.
-- Paladins in other raid subgroups never count.
--
-- Our aura comes from the shapeshift form (stance bar); other Paladins' auras
-- come from the sourceUnit of the aura buffs on player and party1..4.
-- Only reads auras out of combat; any secret value aborts the scan without
-- changing state. Event driven and debounced; the only polling is a slow
-- recheck while a same-aura Paladin is out of range or auras are unreadable.
-- SealCheck.lua loads first, owns the settings, and calls Init once the
-- player has entered the world (never for non-Paladins).

local _, ns = ...

local issecret, Print = ns.issecret, ns.Print   -- set by SealCheck.lua, which loads first
local SpellName, IsKnown = ns.Macros.SpellName, ns.Macros.IsKnown   -- Macros.lua also loads first

-- Rank 1 IDs; aura buff names don't include the rank. Filled into the name
-- tables at Init. Order is the order of the "free" list.
local AURA_SPELL_IDS = {
    465,   -- Devotion Aura
    7294,  -- Retribution Aura
    19746, -- Concentration Aura
    19876, -- Shadow Resistance Aura
    19888, -- Frost Resistance Aura
    19891, -- Fire Resistance Aura
    20218, -- Sanctity Aura (talent)
}
local AURA_BY_NAME = {}   -- localized name -> spell ID
local AURA_NAME = {}      -- spell ID -> localized name ("Devotion Aura")
local AURA_SHORT = {}     -- spell ID -> short name ("Devotion"; English " Aura" dropped)

local UNITS = { "player", "party1", "party2", "party3", "party4" }
local WATCHED = {}
for _, u in ipairs(UNITS) do WATCHED[u] = true end
-- RegisterUnitEvent takes at most two units, so UNIT_AURA is split over three frames.
local UNIT_PAIRS = { { "player", "party1" }, { "party2", "party3" }, { "party4" } }

local DEBOUNCE = 1        -- seconds after the first trigger before scanning; later triggers fold in
local GUESS_DELAY = 2.5   -- seconds a hidden-aura guess must hold before warning
local SLOW_RECHECK = 5    -- seconds between scans while a same-aura Paladin is out of range or auras are unreadable
local ANNOUNCE_GAP = 30   -- min seconds between group messages
local CUE_COLOR = { r = 1, g = 0.5, b = 0.1 }   -- matches the soft warnings

local ready = false       -- Init ran; nothing registers before that
local scanPending = false
local recheckAt          -- GetTime() the next scheduled recheck runs, nil = none
-- partner GUID -> {
--   key       = "dup:<id>" | "maybe:<id>" already warned about, or nil
--   since     = GetTime() their aura first looked hidden, or nil
--   announced = true once key was sent to the group
--   waiting   = true while the group message waits out ANNOUNCE_GAP
-- }
local partners = {}
local lastAnnounce = -ANNOUNCE_GAP

local eventFrame = CreateFrame("Frame")
local auraFrames = {}

local function LearnNames()
    for _, id in ipairs(AURA_SPELL_IDS) do
        local name = SpellName(id)
        if name then
            AURA_BY_NAME[name] = id
            AURA_NAME[id] = name
            AURA_SHORT[id] = name:gsub("%s+Aura$", "")
        end
    end
end

local function AuraName(id) return AURA_NAME[id] or ("spell " .. id) end
local function AuraShort(id) return AURA_SHORT[id] or AuraName(id) end

local function InCombat()
    return InCombatLockdown() or UnitAffectingCombat("player")
end

-- Our aura from the active shapeshift form. Current clients return
-- (icon, active, castable, spellID); old ones (icon, name, active, castable).
local function FormAura()
    if not GetShapeshiftForm then return nil end
    local idx = GetShapeshiftForm()
    if issecret(idx) or not idx or idx <= 0 then return nil end
    local _, second, _, fourth = GetShapeshiftFormInfo(idx)
    local name
    if not issecret(fourth) and type(fourth) == "number" then
        name = SpellName(fourth)
    elseif not issecret(second) and type(second) == "string" then
        name = second
    end
    if issecret(name) or type(name) ~= "string" then return nil end
    return AURA_BY_NAME[name]
end

-- Aura range is 30 yd. CheckInteractDistance 4 is about 28 yd; UnitInRange
-- (about 40 yd) is the fallback. Offline, dead or unseen members never count.
local function InAuraRange(unit)
    if not UnitIsConnected(unit) or UnitIsDeadOrGhost(unit) then return false end
    if UnitIsVisible and not UnitIsVisible(unit) then return false end
    if CheckInteractDistance then
        local ok, r = pcall(CheckInteractDistance, unit, 4)
        if ok and not issecret(r) then return r and true or false end
    end
    if UnitInRange then
        local r, checked = UnitInRange(unit)
        if issecret(r) or issecret(checked) then return false end
        return (checked and r) and true or false
    end
    return false
end

-- Adds "caster GUID -> aura ID" for every Paladin aura buff on unit.
-- Returns false if anything was secret or the read failed.
local function ReadUnitAuras(unit, sources)
    local i = 1
    while true do
        local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, "HELPFUL")
        if not ok then return false end
        if aura == nil then return true end
        if issecret(aura) or issecret(aura.name) then return false end
        local id = AURA_BY_NAME[aura.name]
        if id then
            local src = aura.sourceUnit
            if issecret(src) then return false end
            if src then
                local guid = UnitGUID(src)
                if issecret(guid) then return false end
                if guid then sources[guid] = id end
            end
        end
        i = i + 1
    end
end

-- Reads the party's auras. Returns nil, touching nothing, in combat or on any
-- secret value. Otherwise { mine = id|nil, pals = {...}, running = { [id] = true } }.
local function Snapshot()
    if InCombat() then return nil end
    if C_Secrets and C_Secrets.ShouldAurasBeSecret and C_Secrets.ShouldAurasBeSecret() then return nil end
    local playerGUID = UnitGUID("player")
    if issecret(playerGUID) then return nil end

    local sources = {}
    for _, unit in ipairs(UNITS) do
        if UnitExists(unit) and not ReadUnitAuras(unit, sources) then return nil end
    end

    -- party1..4 are your own subgroup in a raid too, so no raid-wide scan
    local pals = {}
    for i = 1, 4 do
        local unit = "party" .. i
        if UnitExists(unit) then
            local _, class = UnitClass(unit)
            if issecret(class) then return nil end
            if class == "PALADIN" then
                local guid, name = UnitGUID(unit), UnitName(unit)
                if issecret(guid) or issecret(name) then return nil end
                if guid then
                    pals[#pals + 1] = { unit = unit, guid = guid, name = name or "?",
                        aura = sources[guid], inRange = InAuraRange(unit) }
                end
            end
        end
    end

    local mine = FormAura() or sources[playerGUID]
    local running = {}
    for _, id in pairs(sources) do running[id] = true end
    if mine then running[mine] = true end
    return { mine = mine, pals = pals, running = running }
end

-- Known auras nobody in the party is running, short names, comma separated.
local function FreeList(snap)
    local free = {}
    for _, id in ipairs(AURA_SPELL_IDS) do
        if not snap.running[id] and AURA_NAME[id] and IsKnown(id) then
            free[#free + 1] = AuraShort(id)
        end
    end
    return table.concat(free, ", ")
end

-- Center-screen text, local only.
local function Cue(text)
    if RaidNotice_AddMessage and RaidWarningFrame then
        RaidNotice_AddMessage(RaidWarningFrame, text, CUE_COLOR)
    elseif UIErrorsFrame then
        UIErrorsFrame:AddMessage(text, CUE_COLOR.r, CUE_COLOR.g, CUE_COLOR.b)
    end
end

-- Optional group message, certain duplicates only. Party chat needs no
-- keypress; SAY outside instances does, so there it's skipped and only the
-- local warning shows. A message held back only by ANNOUNCE_GAP is marked
-- waiting, and Scan retries it once the gap has passed and they're in range.
local function Announce(p, id, rec, free)
    if rec.announced then return end
    local mode = ns.GetDB().auraAnnounce
    local channel
    if mode == "party" then
        channel = IsInGroup() and "PARTY"
    elseif mode == "say" then
        channel = IsInInstance() and "SAY"
    end
    if not channel then
        rec.waiting = nil
        return
    end
    local now = GetTime()
    if now - lastAnnounce < ANNOUNCE_GAP then
        rec.waiting = true
        return
    end
    local msg = string.format("%s and I are both on %s.", p.name, AuraName(id))
    if free ~= "" then msg = msg .. " Free: " .. free .. "." end
    SendChatMessage(msg, channel)
    rec.announced, rec.waiting = true, nil
    lastAnnounce = now
end

-- rec: the partner's record for this warning (Announce marks it).
local function Warn(p, kind, id, rec, snap)
    if kind == "dup" then
        local free = FreeList(snap)
        Print(string.format("%s is doubled up with %s. One of you should switch%s.",
            AuraName(id), p.name, free ~= "" and (" (free: " .. free .. ")") or ""))
        Cue(string.format("DOUBLE AURA: %s (%s)", AuraShort(id), p.name))
        Announce(p, id, rec, free)
    else
        Print(string.format("%s's aura isn't showing; you may be running the same one.", p.name))
        Cue(string.format("AURA MAY BE DOUBLED (%s)", p.name))
    end
    ns.PlaySoftSound()
end

local function Reset()
    partners = {}
end

-- One Paladin against our aura. old is their record from the last scan.
-- Returns kind ("dup" | "maybe" | nil = nothing new to warn about),
-- key (the warning to remember, nil = none) and since (hidden-aura guess start, nil = not guessing).
local function Classify(p, mine, old, now)
    if not mine then return end
    if p.aura ~= nil and p.aura ~= mine then return end
    local dupKey, maybeKey = "dup:" .. mine, "maybe:" .. mine
    if not p.inRange then
        -- too far apart (or dead or offline) for the auras to overlap: never warn,
        -- but remember an earlier warning so coming back doesn't repeat it
        if old.key == dupKey or old.key == maybeKey then return nil, old.key end
        return
    end
    if p.aura == mine then return "dup", dupKey end
    -- both on one aura shows a single caster, so they can look aura-less
    local since = old.since or now
    -- not settled yet: keep the old warning so a brief gap doesn't re-arm it
    if now - since < GUESS_DELAY then return nil, old.key, since end
    -- already warned for sure about this aura: the guess is nothing new
    if old.key == dupKey then return nil, old.key, since end
    return "maybe", maybeKey, since
end

local Scan

-- Scan again in delay seconds, unless a recheck is already due by then.
-- A later timer that an earlier one replaced does nothing when it fires.
local function ScheduleRecheck(delay)
    local at = GetTime() + delay
    if recheckAt and recheckAt <= at then return end
    recheckAt = at
    C_Timer.After(delay, function()
        if recheckAt ~= at then return end
        recheckAt = nil
        Scan()
    end)
end

Scan = function()
    local db = ns.GetDB()
    if not ready or not db or not db.auraWatch or not db.enabled then return end
    if not IsInGroup() then
        Reset()
        return
    end
    local snap = Snapshot()
    if not snap then
        -- auras can stay secret for a moment out of combat; combat end rescans by itself
        if not InCombat() then ScheduleRecheck(SLOW_RECHECK) end
        return
    end

    local now = GetTime()
    local nextPartners = {}
    local recheckIn   -- seconds until the soonest needed recheck, nil = none
    for _, p in ipairs(snap.pals) do
        local old = partners[p.guid] or {}
        local kind, key, since = Classify(p, snap.mine, old, now)
        if since and now - since < GUESS_DELAY then
            -- recheck when the guess settles, not a full delay from now
            local settle = GUESS_DELAY - (now - since)
            recheckIn = math.min(recheckIn or settle, settle)
        end
        if snap.mine and p.aura == snap.mine and not p.inRange then
            -- walking back into range may fire no event, so look again
            recheckIn = math.min(recheckIn or SLOW_RECHECK, SLOW_RECHECK)
        end
        if key or since then
            -- cleared or changed pairs drop out, so the same duplicate warns and announces again if it comes back
            local same = key ~= nil and old.key == key
            local rec = { key = key, since = since,
                announced = same and old.announced or nil,
                waiting = same and old.waiting or nil }
            nextPartners[p.guid] = rec
            -- key can still be for our previous aura while theirs looks hidden
            local canAnnounce = p.inRange and key == "dup:" .. snap.mine
            if kind and old.key ~= key then
                Warn(p, kind, snap.mine, rec, snap)
            elseif rec.waiting and canAnnounce then
                Announce(p, snap.mine, rec, FreeList(snap))
            end
            if rec.waiting and canAnnounce then
                local wait = lastAnnounce + ANNOUNCE_GAP - now + 0.1
                recheckIn = math.min(recheckIn or wait, wait)
            end
        end
    end
    partners = nextPartners
    if recheckIn then ScheduleRecheck(recheckIn) end
end

local function RequestScan()
    if scanPending then return end
    scanPending = true
    C_Timer.After(DEBOUNCE, function()
        scanPending = false
        Scan()
    end)
end

-- Only touch a registration when it has to change.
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

-- True when a UNIT_AURA payload says only existing auras were refreshed
-- (nothing added or removed), so the Paladin auras can't have changed.
-- No payload, or anything secret: assume it may matter.
local function OnlyRefreshed(info)
    if type(info) ~= "table" or issecret(info) then return false end
    local full, added, removed = info.isFullUpdate, info.addedAuras, info.removedAuraInstanceIDs
    if issecret(full) or issecret(added) or issecret(removed) then return false end
    return not full and (added == nil or #added == 0) and (removed == nil or #removed == 0)
end

local function OnUnitAura(_, _, unit, info)
    if issecret(unit) or not WATCHED[unit] then return end
    if InCombat() then return end   -- auras are secret; combat end rescans
    if OnlyRefreshed(info) then return end
    RequestScan()
end

for i, units in ipairs(UNIT_PAIRS) do
    local fr = CreateFrame("Frame")
    fr.units = units
    fr:SetScript("OnEvent", OnUnitAura)
    auraFrames[i] = fr
end

-- GROUP_ROSTER_UPDATE stays registered while the setting (and the addon) is on, so joining a
-- group turns scanning on; everything else only while in a group.
local function Apply()
    if not ready then return end
    local db = ns.GetDB()
    local on = db and db.auraWatch and db.enabled and true or false   -- the master switch silences it too
    local active = on and IsInGroup() and true or false
    SetEvent(eventFrame, "GROUP_ROSTER_UPDATE", on)
    SetEvent(eventFrame, "UPDATE_SHAPESHIFT_FORM", active)
    SetEvent(eventFrame, "PLAYER_REGEN_ENABLED", active)
    for _, fr in ipairs(auraFrames) do
        SetEvent(fr, "UNIT_AURA", active, unpack(fr.units))
    end
    if active then RequestScan() else Reset() end
end

eventFrame:SetScript("OnEvent", function(_, event)
    if event == "GROUP_ROSTER_UPDATE" then
        Apply()   -- joins/leaves change registrations; the scan rebuilds the Paladin list
    else
        -- a guess timed across a fight isn't "stable"; start it over
        if event == "PLAYER_REGEN_ENABLED" then
            for _, rec in pairs(partners) do rec.since = nil end
        end
        RequestScan()
    end
end)

-- /seal auras list
local function List()
    if InCombat() then
        Print("can't read auras in combat")
        return
    end
    local snap = Snapshot()
    if not snap then
        Print("auras are hidden right now; try again in a moment")
        return
    end
    Print("your aura: " .. (snap.mine and AuraName(snap.mine) or "none"))
    if not IsInGroup() then
        Print("not in a group")
        return
    end
    if #snap.pals == 0 then
        Print("no other Paladins in your party")
        return
    end
    for _, p in ipairs(snap.pals) do
        local s = p.aura and AuraName(p.aura) or (p.inRange and "none seen" or "out of range")
        Print(string.format("  %s: %s", p.name, s))
    end
end

-- Called by SealCheck.lua on every PLAYER_ENTERING_WORLD (Paladins only).
local function Init()
    LearnNames()   -- each time, in case a name wasn't cached yet
    ready = true
    Apply()
end

ns.AuraWatch = { Init = Init, Apply = Apply, List = List }
