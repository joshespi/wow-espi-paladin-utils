-- Built-in default macros: a small library of Paladin macros the user can
-- create with one click (options panel) or /seal macro create <key>.
-- Nothing is created automatically. Only macros named with PREFIX are touched,
-- and they are looked up by name every time (nothing stored in SealCheckDB).
-- Macro bodies get the client's localized spell names from spell IDs.

local _, ns = ...

local PREFIX = "EPU "
local MAX_NAME = 16          -- client limit on macro names
local MAX_BODY = 255         -- client limit on macro text
local NAME_MARGIN = 40       -- room left in each raw body for a long localized spell name
local ICON = "INV_MISC_QUESTIONMARK"   -- lets #showtooltip pick the spell's icon
local FALLBACK_MAX_ACCOUNT, FALLBACK_MAX_CHAR = 120, 18
local POPUP = "SEALCHECK_MACRO_UPDATE"

local issecret, Print = ns.issecret, ns.Print   -- set by SealCheck.lua, which loads first

-- friendly: mouseover, then friendly target, then yourself
local HELP_BODY = "#showtooltip\n/cast [@mouseover,help,nodead][help,nodead][@player] %s"
-- friendly only, no self fallback (for spells that can't target yourself)
local FRIEND_BODY = "#showtooltip\n/cast [@mouseover,help,nodead][help,nodead] %s"
-- heal friends, hurt enemies
local SHOCK_BODY = "#showtooltip\n/cast [@mouseover,help,nodead][@mouseover,harm][help,nodead][harm][@player] %s"
local JUDGE_BODY = "#showtooltip\n/cast %s\n/startattack"
local HARM_BODY = "#showtooltip\n/cast [@mouseover,harm,nodead][] %s"

-- Choices for the "blessing" template (rank 1 IDs), stored as db.macroBlessing.
local BLESSINGS = {
    19740, -- Blessing of Might
    19742, -- Blessing of Wisdom
    20217, -- Blessing of Kings
    1038,  -- Blessing of Salvation
}
local DEFAULT_BLESSING = BLESSINGS[1]

-- spellID: rank 1 spell to cast (names don't change by rank).
-- fallbackID: cast this instead when spellID isn't known.
-- requires: rank 1 spell that must be known to offer the macro (default: spellID).
-- blessing: spell comes from db.macroBlessing.
local TEMPLATES = {
    { key = "hl",       label = "HL",       spellID = 635,   body = HELP_BODY,  -- Holy Light
      desc = "Big heal: mouseover, target, or you" },
    { key = "fol",      label = "FoL",      spellID = 19750, body = HELP_BODY,  -- Flash of Light
      desc = "Fast heal: mouseover, target, or you" },
    { key = "loh",      label = "LoH",      spellID = 633,   body = HELP_BODY,  -- Lay on Hands
      desc = "Full heal: mouseover, target, or you" },
    { key = "cleanse",  label = "Cleanse",  spellID = 4987,  fallbackID = 1152, requires = 1152, body = HELP_BODY,  -- Cleanse, else Purify
      desc = "Dispel (Purify until Cleanse is learned)" },
    { key = "bop",      label = "BoP",      spellID = 1022,  body = HELP_BODY,  -- Blessing of Protection
      desc = "Physical immunity: mouseover, target, or you" },
    { key = "bof",      label = "BoF",      spellID = 1044,  body = HELP_BODY,  -- Blessing of Freedom
      desc = "Snare/root immunity: mouseover, target, or you" },
    { key = "bos",      label = "BoS",      spellID = 6940,  body = FRIEND_BODY,  -- Blessing of Sacrifice
      desc = "Take damage for a friend: mouseover or target" },
    { key = "blessing", label = "Blessing", blessing = true,                   body = HELP_BODY,
      desc = "Your chosen Blessing: mouseover, target, or you" },
    { key = "hs",       label = "HS",       spellID = 20473, body = SHOCK_BODY, -- Holy Shock (talent)
      desc = "Heals friends, hits enemies (talent)" },
    { key = "judge",    label = "Judge",    spellID = 20271, body = JUDGE_BODY, -- Judgement
      desc = "Judgement, then start auto attack" },
    { key = "hoj",      label = "HoJ",      spellID = 853,   body = HARM_BODY,  -- Hammer of Justice
      desc = "Stun: mouseover enemy, else target" },
}

local BY_KEY = {}
for _, t in ipairs(TEMPLATES) do
    t.name = PREFIX .. t.label
    assert(#t.name <= MAX_NAME, "macro name too long: " .. t.name)
    assert(#t.body - 2 + NAME_MARGIN < MAX_BODY, "macro body too long: " .. t.key)
    assert(not BY_KEY[t.key], "duplicate macro key: " .. t.key)
    BY_KEY[t.key] = t
end

-- spells

local function SpellName(id)
    local name = C_Spell.GetSpellName(id)
    if type(name) == "string" and not issecret(name) and name ~= "" then return name end
end

local function SpellIcon(id)
    local tex = C_Spell.GetSpellTexture(id)
    if tex and not issecret(tex) then return tex end
end

-- A secret answer counts as known rather than lock the user out.
local function IsKnown(id)
    if not id then return false end
    local known = IsPlayerSpell(id)
    if issecret(known) then return true end
    return known and true or false
end

local function SetBlessing(id)
    ns.GetDB().macroBlessing = id
    ns.RefreshOptions()   -- updates the dropdown text and the blessing row
end

local function CurrentBlessing()
    local db = ns.GetDB()
    local id = db and db.macroBlessing
    for _, b in ipairs(BLESSINGS) do
        if b == id then return id end
    end
    return DEFAULT_BLESSING
end

-- The spell this template's macro will cast right now.
local function SpellFor(t)
    if t.blessing then return CurrentBlessing() end
    if t.fallbackID and not IsKnown(t.spellID) then return t.fallbackID end
    return t.spellID
end

-- id: SpellFor(t), when the caller already has it
local function Learned(t, id)
    return IsKnown(t.requires or id or SpellFor(t))
end

-- Filled macro text, or nil + reason. name: the spell name, if already looked up.
local function Body(t, name)
    name = name or SpellName(SpellFor(t))
    if not name then return nil, "spell name not loaded yet, try again in a moment" end
    local body = string.format(t.body, name)
    if #body >= MAX_BODY then return nil, "macro text too long (" .. #body .. " chars)" end
    return body
end

-- macros

local function IndexOf(name)
    local index = GetMacroIndexByName(name)
    if index and index > 0 then return index end
end

local function Exists(t)
    return IndexOf(t.name) ~= nil
end

local function Finish(index, name, verb)
    Print(string.format("%s %s. It's on your cursor: drop it on an action bar.", name, verb))
    if index then PickupMacro(index) end
    ns.RefreshOptions()
end

local function CanEdit()
    if InCombatLockdown() then
        Print("can't change macros in combat, try again after the fight")
        return false
    end
    return true
end

-- t: the template. The body is rebuilt here, in case a setting (e.g. the
-- chosen blessing) changed while the confirm popup was open.
local function ApplyUpdate(t)
    if not CanEdit() then return end
    local index = IndexOf(t.name)
    if not index then
        Print(t.name .. " no longer exists. Use Create to make it again.")
        ns.RefreshOptions()
        return
    end
    local body, err = Body(t)
    if not body then
        Print(t.name .. ": " .. err)
        return
    end
    local newIndex = EditMacro(index, t.name, ICON, body)
    Finish(newIndex or IndexOf(t.name), t.name, "updated")
end

StaticPopupDialogs[POPUP] = {
    text = 'Macro "%s" already exists. Replace it with the default? Any changes you made to it will be lost.',
    button1 = YES or "Yes",
    button2 = NO or "No",
    OnAccept = function(_, data) if data then ApplyUpdate(data) end end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

local function Create(key)
    local t = BY_KEY[key]
    if not t then
        Print("unknown macro: " .. tostring(key) .. ". /seal macro list shows them.")
        return
    end
    if not CanEdit() then return end
    if not Learned(t) then
        Print(t.name .. ": not learned yet")
        return
    end
    local body, err = Body(t)
    if not body then
        Print(t.name .. ": " .. err)
        return
    end

    if Exists(t) then
        -- the user may have customized it, so always ask first
        StaticPopup_Show(POPUP, t.name, nil, t)
        return
    end

    local db = ns.GetDB()
    local perChar = not db or db.macroPerChar ~= false
    local numAccount, numChar = GetNumMacros()
    local kind, count, max, hint
    if perChar then
        kind, count, max, hint = "character", numChar, MAX_CHARACTER_MACROS or FALLBACK_MAX_CHAR, "off"
    else
        kind, count, max, hint = "account", numAccount, MAX_ACCOUNT_MACROS or FALLBACK_MAX_ACCOUNT, "on"
    end
    count = count or 0
    if count >= max then
        Print(string.format("%s macros are full (%d/%d). Delete one in /macro, or turn %s Per-character macros.",
            kind, count, max, hint))
        return
    end

    local index = CreateMacro(t.name, ICON, body, perChar)
    if not index or index == 0 then
        Print(t.name .. ": couldn't create the macro")
        return
    end
    Finish(index, t.name, "created")
end

-- Everything the options panel needs for one template row.
local function Info(t)
    local id = SpellFor(t)
    local name = SpellName(id)
    return {
        spellName = name,
        icon = SpellIcon(id),
        learned = Learned(t, id),
        exists = Exists(t),
        body = name and (Body(t, name)),
    }
end

local function List()
    Print("default macros (/seal macro create <key>):")
    for _, t in ipairs(TEMPLATES) do
        local info = Info(t)
        Print(string.format("  %s - %s (%s)%s%s", t.key, t.name, info.spellName or "?",
            info.learned and "" or ", not learned yet",
            info.exists and ", exists" or ""))
    end
end

ns.Macros = {
    templates = TEMPLATES,
    blessings = BLESSINGS,
    Create = Create,
    Info = Info,
    List = List,
    SpellName = SpellName,
    IsKnown = IsKnown,
    CurrentBlessing = CurrentBlessing,
    SetBlessing = SetBlessing,
}
