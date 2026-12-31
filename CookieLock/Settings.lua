-- The settings page, in WoW's own menu: Esc, Options, AddOns, CookieLock.
-- The controls are CookieLock's own. WoW's dropdowns run an addon's code while
-- they build their menu, which makes every menu after it fail in raids.
local addonName, ns = ...

local Style = ns.Style
local Page = {controls = {}}
ns.Settings = Page

local LEFT, CONTROL, WIDTH, ROW, HEADING = 16, 270, 372, 21, 25
local LABEL, OPTION = "GameFontHighlightMedium", "GameFontHighlight"

local COLORS = {{"red", "Red", "red"}, {"yellow", "Yellow", "yellow"}, {"green", "Stay green", "green"}}

function Page:Set(key, value)
    ns.db.options[key] = value
    ns.ApplySettings()
    self:Refresh()
end

function Page:Refresh()
    for _, control in pairs(self.controls) do control.show() end
end

local function explain(control, title, text)
    if not text then return end
    control:SetScript("OnEnter", function(self) Style.Tooltip(self, title, {text}) end)
    control:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function openIgnoredList()
    local items = {}
    for guid, name in pairs(ns.db.ignored) do
        if name then
            items[#items + 1] = {
                text = type(name) == "string" and name or "Unknown",
                click = function()
                    ns.model:SetIgnored(guid, false)
                    ns.Refresh()
                    Page:Refresh()
                end,
            }
        end
    end
    table.sort(items, function(a, b) return a.text < b.text end)
    table.insert(items, 1, {title = "Click a name to stop ignoring them"})
    ns.Menu:Open(items)
end

-- One of the options in a row. The chosen one is gold.
local function createOption(row, text, color)
    local option = CreateFrame("Button", nil, row, "BackdropTemplate")
    option:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1,
    })
    option.text = Style.Text(option, OPTION, "CENTER")
    option.text:SetPoint("CENTER", color and 8 or 0, 0)
    option.text:SetText(text)
    if color then
        local swatch = option:CreateTexture(nil, "ARTWORK")
        swatch:SetSize(10, 10)
        swatch:SetPoint("RIGHT", option.text, "LEFT", -6, 0)
        swatch:SetColorTexture(unpack(Style.colors[color]))
    end
    local highlight = option:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints()
    highlight:SetColorTexture(1, 1, 1, 0.08)
    return option
end

local function drawOption(option, chosen)
    if chosen then
        option:SetBackdropColor(0.36, 0.27, 0.04, 0.95)
        option:SetBackdropBorderColor(1, 0.82, 0, 1)
        option.text:SetTextColor(1, 1, 1)
    else
        option:SetBackdropColor(0.08, 0.08, 0.09, 0.85)
        option:SetBackdropBorderColor(0.32, 0.32, 0.35, 1)
        option.text:SetTextColor(0.72, 0.72, 0.74)
    end
end

-- The controls are only made the first time you open the page.
function Page:Build()
    local frame, y = self.frame, -10

    local title = Style.Text(frame, "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", LEFT, y)
    title:SetText("CookieLock")
    local version = Style.Text(frame, "GameFontDisable")
    version:SetPoint("LEFT", title, "RIGHT", 8, -1)
    version:SetText("version " .. C_AddOns.GetAddOnMetadata(addonName, "Version"))
    y = y - 24

    local function heading(text)
        local line = Style.Text(frame, "GameFontNormalMed3")
        line:SetPoint("TOPLEFT", LEFT, y - 9)
        line:SetText(text)
        y = y - HEADING
    end
    -- used: when given, the row is dimmed and does nothing while it returns false.
    local function newRow(name, tooltip, used)
        local row = CreateFrame("Frame", nil, frame)
        row:SetPoint("TOPLEFT", 0, y)
        row:SetSize(CONTROL + WIDTH, ROW)
        local line = Style.Text(row, LABEL)
        line:SetPoint("LEFT", LEFT + 10, 0)
        line:SetText(name)
        row.name, row.tooltip = name, tooltip
        row:EnableMouse(tooltip ~= nil)
        explain(row, name, tooltip)
        function row.isOff() return used ~= nil and not used() end
        y = y - ROW
        return row
    end

    -- Every option side by side, so one click picks it.
    local function choice(key, name, choices, tooltip, used)
        local row, options, width = newRow(name, tooltip, used), {}, WIDTH / #choices
        for index, entry in ipairs(choices) do
            local option = createOption(row, entry[2], entry[3])
            option:SetSize(width - 3, ROW - 4)
            option:SetPoint("LEFT", CONTROL + (index - 1) * width, 0)
            option:SetScript("OnClick", function()
                if not row.isOff() then Page:Set(key, entry[1]) end
            end)
            explain(option, name, tooltip)
            options[entry[1]] = option
        end
        self.controls[key] = {row = row, options = options, show = function()
            row:SetAlpha(row.isOff() and 0.35 or 1)
            for value, option in pairs(options) do drawOption(option, value == ns.db.options[key]) end
        end}
    end
    -- account: saved for all your characters instead of just this one.
    local function checkbox(key, name, tooltip, used, account)
        local saved = account and ns.account or ns.db.options
        local row = newRow(name, tooltip, used)
        local control = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
        control:SetSize(24, 24)
        control:SetPoint("LEFT", CONTROL - 4, 0)
        -- Clicking the name works too.
        control:SetHitRectInsets(-(CONTROL - LEFT - 10), 0, 0, 0)
        control:SetScript("OnClick", function()
            if not row.isOff() then saved[key] = not saved[key] end
            ns.ApplySettings()
            Page:Refresh()
        end)
        explain(control, name, tooltip)
        self.controls[key] = {row = row, button = control, show = function()
            row:SetAlpha(row.isOff() and 0.35 or 1)
            control:SetChecked(saved[key])
        end}
    end
    local function button(row, text, width, x)
        local control = Style.Button(row, text, width)
        control:SetSize(width, ROW - 4)
        control:SetNormalFontObject("GameFontNormal")
        control:SetHighlightFontObject("GameFontHighlight")
        control:SetDisabledFontObject("GameFontDisable")
        control:SetPoint("LEFT", x, 0)
        return control
    end
    -- Two buttons with the number between them.
    local function stepper(key, name, low, high, step, suffix, used)
        local row = newRow(name, nil, used)
        local less, more = button(row, "-", 32, CONTROL), button(row, "+", 32, CONTROL + 104)
        local value = Style.Text(row, LABEL, "CENTER")
        value:SetPoint("LEFT", CONTROL + 34, 0)
        value:SetWidth(68)
        local function change(by)
            Page:Set(key, math.max(low, math.min(high, ns.db.options[key] + by)))
        end
        less:SetScript("OnClick", function() change(-step) end)
        more:SetScript("OnClick", function() change(step) end)
        self.controls[key] = {row = row, button = more, less = less, value = value, show = function()
            local off = row.isOff()
            row:SetAlpha(off and 0.35 or 1)
            value:SetText(ns.db.options[key] .. suffix)
            less:SetEnabled(not off and ns.db.options[key] > low)
            more:SetEnabled(not off and ns.db.options[key] < high)
        end}
    end

    local function byRole() return ns.db.options.colorBy == "role" end
    local function stonesOn() return ns.db.options.stones end
    local function tradingOn() return ns.db.options.trading end
    local function fillsTrades() return ns.model:FillsTrades() end

    heading("Mini icon color")
    choice("colorBy", "Color by", {{"role", "Role"}, {"share", "Share of raid"}},
        "Role uses the three colors below, and the most urgent one wins. "
        .. "Share of raid is yellow up to a third of the raid, and red above that.")
    choice("tankColor", "Tank needs one", COLORS, nil, byRole)
    choice("healerColor", "Healer needs one", COLORS, nil, byRole)
    choice("damageColor", "Damage needs one", COLORS, "Raiders with no role count as damage.", byRole)

    heading("When to show")
    choice("afterPull", "Open the window after a pull", {{"last", "If it was open"}, {"window", "Always"}},
        "Only when someone needs one. Otherwise just the mini icon comes back.")
    choice("readyCheck", "Open it on a ready check",
        {{"off", "Never"}, {"red", "If red"}, {"yellow", "Yellow or red"}, {"anyone", "Anyone"}},
        "Red and yellow are the mini icon's color. Anyone opens it whenever somebody needs one.")
    checkbox("hideInCombat", "Hide in combat")
    checkbox("warlocksOnly", "Only on warlocks",
        "For all your characters, after a reload. When off, other classes get a read-only view.", nil, true)

    heading("Raid and party frames")
    checkbox("stones", "Show a stone on their frame", "Marks anyone who needs a cookie.")
    if ns.isWarlock then
        choice("stoneClick", "Clicking a stone", {{"window", "Opens the window"}, {"trade", "Starts a trade"}},
            nil, function() return stonesOn() and tradingOn() end)
    end
    choice("stoneCorner", "Stone corner", {
        {"TOPLEFT", "Top left"}, {"TOPRIGHT", "Top right"},
        {"BOTTOMLEFT", "Bottom left"}, {"BOTTOMRIGHT", "Bottom right"},
    }, nil, stonesOn)
    stepper("stoneSize", "Stone size", 10, 24, 1, " px", stonesOn)

    -- Other classes never trade, so they don't get these.
    if ns.isWarlock then
        heading("Trading and other warlocks")
        checkbox("trading", "Trade from CookieLock",
            "When off, clicking a name does nothing and no healthstone is put in. "
            .. "Healthstones you trade yourself still count.")
        checkbox("fillTrade", "Put the healthstone in for me",
            "When a trade opens with someone who needs one, or might. You still press Trade.", tradingOn)
        checkbox("groupOnly", "Only for my party or raid",
            "Turn this off to hand cookies to anyone you trade with.", fillsTrades)
        checkbox("ignoreWarlocks", "Ignore other warlocks",
            "They make their own. Right-click one to stop ignoring just them.")
        checkbox("sync", "Sync with other warlocks",
            "Shares who has a healthstone with warlocks who also run CookieLock. It never uses chat.")
        choice("ignoredTrade", "If an ignored player takes one", {{"stop", "Stop ignoring"}, {"keep", "Keep ignoring"}})
        local ignored = newRow("Who is ignored")
        self.ignoredList = button(ignored, "", WIDTH / 2 - 3, CONTROL)
        self.ignoredList:SetScript("OnClick", openIgnoredList)
        self.controls.ignoredList = {row = ignored, show = function()
            local count = 0
            for _, name in pairs(ns.db.ignored) do
                if name then count = count + 1 end
            end
            self.ignoredList:SetText(count == 0 and "Nobody" or "Show list (" .. count .. ")")
            self.ignoredList:SetEnabled(count > 0)
        end}
    end

    heading("Window")
    stepper("scale", "Scale", 70, 130, 5, "%")
    checkbox("locked", "Lock position")
    self.height = -y
    self:Refresh()
end

function Page:Create()
    local frame = CreateFrame("Frame")
    self.frame = frame
    frame:Hide()
    frame:SetScript("OnShow", function()
        if not next(Page.controls) then Page:Build() end
    end)

    -- WoW calls these from the settings window.
    frame.OnRefresh = function() Page:Refresh() end
    frame.OnCommit = function() end
    frame.OnDefault = function()
        for key, value in pairs(ns.Model.defaults) do ns.db.options[key] = value end
        ns.account.warlocksOnly = true
        ns.ApplySettings()
        Page:Refresh()
    end

    self.category = Settings.RegisterCanvasLayoutCategory(frame, "CookieLock")
    Settings.RegisterAddOnCategory(self.category)
end

function Page:Open()
    if InCombatLockdown() then return ns.Hint("Settings can't open in combat.") end
    Settings.OpenToCategory(self.category:GetID())
end
