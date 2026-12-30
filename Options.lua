-- Options pages: the addon's Settings panel and its Macros sub-page.
--
-- Settings, setters and refreshers stay in SealCheck.lua (ns.Settings); this
-- file only builds the widgets and opens the pages. Saved settings aren't set
-- until login, so they're fetched with ns.GetDB() at time of use.
-- SealCheck.lua loads first and calls Build at login (never for non-Paladins).

local _, ns = ...

local Print, SpellName, RefreshOptions = ns.Print, ns.SpellName, ns.RefreshOptions   -- set by SealCheck.lua, which loads first
local S = ns.Settings
local TOGGLES, NUMBERS, SOUND_SLOTS, SOUND_CHOICES = S.TOGGLES, S.NUMBERS, S.SOUND_SLOTS, S.SOUND_CHOICES
local AURA_ANNOUNCE, defaults, FEEDBACK_LINKS, DONATE_LINKS = S.AURA_ANNOUNCE, S.defaults, S.FEEDBACK_LINKS, S.DONATE_LINKS
local VERSION, ADDON_TITLE, FALLBACK_ICON, SetToggle = S.VERSION, S.ADDON_TITLE, S.FALLBACK_ICON, S.SetToggle
local SetNumber, SetChoice, SetSound, SetUnlocked = S.SetNumber, S.SetChoice, S.SetSound, S.SetUnlocked
local StartTest, ResetLayout, SoundLabel, FindAnnounce = S.StartTest, S.ResetLayout, S.SoundLabel, S.FindAnnounce
local StartPreview, ConfirmResetAll = S.StartPreview, S.ConfirmResetAll
local IsUnlocked, AddRefresher = S.IsUnlocked, S.AddRefresher

-- Shared widgets for both option pages. Each registers its own refresher.

-- Tooltip for any control. tip: one line of text, or a list of lines.
local function AddTooltip(frame, title, tip)
    local lines = type(tip) == "table" and tip or { tip }
    frame:EnableMouse(true)   -- dropdown frames ignore the mouse by default
    frame:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(title)
        for _, line in ipairs(lines) do GameTooltip:AddLine(line, 1, 1, 1, true) end
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- Checkbox with a clickable label at (x, y).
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
    AddRefresher(function() cb:SetChecked(isChecked()) end)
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
    AddRefresher(function() UIDropDownMenu_SetText(dd, getText()) end)
    return dd
end

local function MakeHeader(panel, title, subtitle)
    local fs = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalHuge")
    fs:SetPoint("TOPLEFT", 16, -16)
    fs:SetText(title)

    local sub = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    sub:SetPoint("TOPLEFT", fs, "BOTTOMLEFT", 0, -6)
    sub:SetText(subtitle)
end

local PAGE_WIDTH = 560

-- Scroll frame filling panel from top (a negative y offset) down. Returns the
-- content frame to put widgets on; the caller sets its height.
local function MakeScrollArea(panel, frameName, left, top)
    local scroll = CreateFrame("ScrollFrame", frameName, panel, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", left, top)
    scroll:SetPoint("BOTTOMRIGHT", -32, 16)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(PAGE_WIDTH, 1)
    scroll:SetScrollChild(content)
    return content
end

local category              -- Settings category, nil if the panel failed to build
local macroCategory         -- "Macros" subcategory, nil if the page failed to build
local MACRO_ROW_HEIGHT = 50

-- Macros get their own sub-page: the main page is long enough already.
-- parent: the main page's Settings category.
local function BuildMacroOptions(parent)
    local db = ns.GetDB()
    local M = ns.Macros

    local panel = CreateFrame("Frame")
    panel.name = "Macros"

    MakeHeader(panel, "Macros", "Ready-made Paladin macros. Create puts one on your cursor for an action bar.")

    -- per-character checkbox
    MakeCheckbox(panel, 16, -64, "Per-character macros",
        function() return db.macroPerChar end,
        function(v) SetToggle("macroPerChar", v) end)

    -- blessing dropdown, to the right of the checkbox
    local function BlessingLabel(id) return SpellName(id) or ("spell " .. id) end
    MakeDropdown(panel, "SealCheckDropdownMacroBlessing", 260, -60, '"Blessing" macro casts',
        M.blessings, BlessingLabel,
        function(id) return M.CurrentBlessing() == id end,
        function(id) SetChoice("macroBlessing", id) end,
        function() return BlessingLabel(M.CurrentBlessing()) end)

    -- template rows in a scroll frame
    local content = MakeScrollArea(panel, "SealCheckMacroScroll", 16, -120)
    content:SetHeight(#M.templates * MACRO_ROW_HEIGHT)

    for i, t in ipairs(M.templates) do
        local row = CreateFrame("Frame", nil, content)
        row:SetSize(PAGE_WIDTH, MACRO_ROW_HEIGHT)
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

        AddRefresher(function()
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
        end)
    end

    panel:SetScript("OnShow", RefreshOptions)
    -- keep Create/Update labels right when macros change elsewhere (e.g. /macro);
    -- OnShow covers changes made while the page was hidden
    panel:RegisterEvent("UPDATE_MACROS")
    panel:SetScript("OnEvent", function(self)
        if self:IsVisible() then RefreshOptions() end
    end)

    macroCategory = Settings.RegisterCanvasLayoutSubcategory(parent, panel, panel.name)
end

-- Headings on the main page, top to bottom. Each settings entry names its group by key.
local GROUPS = {
    { key = "general", title = "General" },
    { key = "seal",    title = "Seal" },
    { key = "attack",  title = "Auto attack" },
    { key = "auras",   title = "Auras" },
    { key = "shouts",  title = "Shouts and announcements" },
    { key = "sounds",  title = "Sounds" },
    { key = "icon",    title = "Icon" },
    { key = "links",   title = "Feedback and donations (Ctrl+C to copy)" },
}

-- auraAnnounce has its own dropdown, so its entry is here rather than in SealCheck.lua.
local ANNOUNCE = {
    key = "auraAnnounce", panel = "Also tell the group", group = "auras", order = 2,
    tip = {
        "Sends a short message for a sure double aura. The local warning always shows.",
        "Say only works inside instances; outside, you just get the local warning.",
    },
}

local function BuildOptions()
    local db = ns.GetDB()
    local page = CreateFrame("Frame")
    page.name = ADDON_TITLE
    -- taller than the settings window, so everything sits on a scrolling panel
    local panel = MakeScrollArea(page, "SealCheckOptionsScroll", 0, -8)

    MakeHeader(panel, ADDON_TITLE, "Warns you in combat when you have no Seal active.  v" .. VERSION)

    -- Each function below draws one control (or block) at y and moves y past it.
    local y = -72

    local function Check(t)
        local cb = MakeCheckbox(panel, 16, y, t.panel,
            function() return db[t.key] end,
            function(v) SetToggle(t.key, v) end)
        AddTooltip(cb, t.panel, t.tip)
        y = y - 28
    end

    local function Slider(n)
        local s = CreateFrame("Slider", "SealCheckSlider" .. n.key, panel, "OptionsSliderTemplate")
        s:SetPoint("TOPLEFT", 24, y - 16)   -- the title sits above the bar, lo/hi below it
        s:SetWidth(220)
        s:SetMinMaxValues(n.lo, n.hi)
        s:SetValueStep(n.step)
        if s.SetObeyStepOnDrag then s:SetObeyStepOnDrag(true) end
        s.Low:SetText(n.lo)
        s.High:SetText(n.hi)
        local updating = false
        local function show(v)
            s.Text:SetText(n.panel .. ": " .. string.format(n.fmt, v))
        end
        s:SetScript("OnValueChanged", function(_, v)
            show(v)
            if not updating then SetNumber(n, v) end
        end)
        AddRefresher(function()
            updating = true
            s:SetValue(db[n.key])
            show(db[n.key])
            updating = false
        end)
        AddTooltip(s, n.panel, n.tip)
        y = y - 48
    end

    local function Button(text, tip, onClick, x, width)
        local b = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
        b:SetSize(width or 120, 24)
        b:SetPoint("TOPLEFT", x, y)
        b:SetText(text)
        b:SetScript("OnClick", onClick)
        AddTooltip(b, text, tip)
        return b
    end

    -- The dropdown hangs below its label, so a row is label plus menu. The label starts
    -- a little lower than y to clear a checkbox above it.
    local DROPDOWN_X, DROPDOWN_TOP_GAP, DROPDOWN_ROW_HEIGHT = 16, 4, 56

    local function Dropdown(e, frameName, choices, isChecked, onPick, getText)
        local dd = MakeDropdown(panel, frameName, DROPDOWN_X, y - DROPDOWN_TOP_GAP, e.panel,
            choices, function(c) return c.label end, isChecked, onPick, getText)
        AddTooltip(dd, e.panel, e.tip)
        y = y - DROPDOWN_ROW_HEIGHT
    end

    local function SoundDropdown(s)
        local key = s.key
        Dropdown(s, "SealCheckDropdown" .. key, SOUND_CHOICES,
            function(c) return db[key] == c.key end,
            function(c) SetSound(key, c) end,   -- refresh sets the dropdown text
            function() return SoundLabel(db[key], defaults[key]) end)
    end

    -- aura watch group message
    local function AnnounceDropdown(a)
        Dropdown(a, "SealCheckDropdownAuraAnnounce", AURA_ANNOUNCE,
            function(c) return FindAnnounce(db.auraAnnounce).key == c.key end,
            function(c) SetChoice("auraAnnounce", c.key) end,
            function() return FindAnnounce(db.auraAnnounce).label end)
    end

    local function IconButtons()
        -- the refresher sets the button's text; "Unlock / Lock" stays as the tooltip title
        local lockBtn = Button("Unlock / Lock", "Lets you drag the icon; click again to lock it in place.",
            function() SetUnlocked(not IsUnlocked()) end, 16)
        AddRefresher(function() lockBtn:SetText(IsUnlocked() and "Lock" or "Unlock") end)
        Button("Test", "Shows the NO SEAL alert for a moment.", StartTest, 144)
        Button("Preview all", "Shows every warning in turn, with its sound (not in combat).", StartPreview, 272)
        y = y - 32
        Button("Reset position", "Puts the icon back to its default position and size.", ResetLayout, 16)
        Button("Reset all settings", "Puts every setting back to its default, after asking first.",
            ConfirmResetAll, 144, 150)
        y = y - 32
    end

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
        AddTooltip(box, label, "Click the text, then press Ctrl+C to copy it.")
        y = y - 24
    end

    local function Links()
        for _, l in ipairs(FEEDBACK_LINKS) do CopyBox(l.label, l.text) end
        for _, l in ipairs(DONATE_LINKS) do CopyBox(l.label, l.text) end
    end

    -- sort everything into its group, then draw the groups in order
    local items = {}
    for _, g in ipairs(GROUPS) do items[g.key] = {} end
    local function Add(entry, draw)
        local list = items[entry.group]
        if not list then
            Print(string.format("options: %s has an unknown group (%s), so it isn't shown",
                tostring(entry.key), tostring(entry.group)))
            return
        end
        list[#list + 1] = { entry = entry, draw = draw, order = entry.order or math.huge, added = #list }
    end
    for _, t in ipairs(TOGGLES) do Add(t, Check) end
    for _, n in ipairs(NUMBERS) do Add(n, Slider) end
    for _, s in ipairs(SOUND_SLOTS) do Add(s, SoundDropdown) end
    Add(ANNOUNCE, AnnounceDropdown)
    Add({ key = "buttons", group = "icon" }, IconButtons)
    Add({ key = "links", group = "links" }, Links)

    for _, g in ipairs(GROUPS) do
        local heading = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
        heading:SetPoint("TOPLEFT", 16, y)
        heading:SetText(g.title)
        y = y - 24
        local list = items[g.key]
        table.sort(list, function(a, b)
            if a.order ~= b.order then return a.order < b.order end
            return a.added < b.added
        end)
        for _, it in ipairs(list) do it.draw(it.entry) end
        y = y - 12
    end
    panel:SetHeight(-y + 16)

    page:SetScript("OnShow", RefreshOptions)

    category = Settings.RegisterCanvasLayoutCategory(page, page.name)
    -- the Macros page is optional: a failure there mustn't cost the main panel
    local ok, err = pcall(BuildMacroOptions, category)
    if not ok then Print("macro options failed: " .. tostring(err)) end
    Settings.RegisterAddOnCategory(category)
end

local function OpenCategory(cat)
    Settings.OpenToCategory(cat:GetID())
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

ns.Options = { Build = BuildOptions, Open = OpenOptions, OpenMacros = OpenMacroOptions }
