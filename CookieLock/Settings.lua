-- The settings page, in WoW's own menu: Esc, Options, AddOns, CookieLock.
-- The controls are CookieLock's own. WoW's dropdowns run an addon's code while
-- they build their menu, which makes every menu after it fail in raids.
local _, ns = ...

local Style = ns.Style
local Page = {controls = {}}
ns.Settings = Page

local LEFT, CONTROL, WIDTH, ROW, HEADING = 16, 300, 220, 23, 27

local COLORS = {{"red", "Red"}, {"yellow", "Yellow"}, {"green", "Stay green"}}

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
        items[#items + 1] = {
            text = type(name) == "string" and name or "Unknown",
            click = function()
                ns.model:SetIgnored(guid, false)
                ns.Refresh()
            end,
        }
    end
    table.sort(items, function(a, b) return a.text < b.text end)
    table.insert(items, 1, {title = #items == 0 and "Nobody is ignored" or "Click a name to stop ignoring them"})
    ns.Menu:Open(items)
end

-- The controls are only made the first time you open the page.
function Page:Build()
    local frame, y = self.frame, -12

    local function label(text, font, x)
        local line = Style.Text(frame, font)
        line:SetPoint("TOPLEFT", x, y - 4)
        line:SetText(text)
    end
    local function heading(text)
        y = y - 6
        label(text, "GameFontNormal", LEFT)
        y = y - HEADING + 6
    end
    local function button(text, width, x)
        local control = Style.Button(frame, text, width)
        control:SetPoint("TOPLEFT", x, y - 1)
        return control
    end

    -- A button that shows the current choice and lists the others.
    local function choice(key, name, choices, tooltip)
        label(name, "GameFontHighlight", LEFT + 10)
        local control = button("", WIDTH, CONTROL)
        control:SetScript("OnClick", function()
            local items = {{title = name}}
            for index, entry in ipairs(choices) do
                items[index + 1] = {
                    text = entry[2], checked = ns.db.options[key] == entry[1],
                    click = function() Page:Set(key, entry[1]) end,
                }
            end
            ns.Menu:Open(items)
        end)
        explain(control, name, tooltip)
        self.controls[key] = {button = control, show = function()
            for _, entry in ipairs(choices) do
                if entry[1] == ns.db.options[key] then control:SetText(entry[2]) end
            end
        end}
        y = y - ROW
    end
    local function checkbox(key, name, tooltip)
        label(name, "GameFontHighlight", LEFT + 10)
        local control = CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
        control:SetSize(24, 24)
        control:SetPoint("TOPLEFT", CONTROL - 3, y + 1)
        control:SetScript("OnClick", function() Page:Set(key, not ns.db.options[key]) end)
        explain(control, name, tooltip)
        self.controls[key] = {button = control, show = function()
            control:SetChecked(ns.db.options[key])
        end}
        y = y - ROW
    end
    -- Two buttons with the number between them.
    local function stepper(key, name, low, high, step, suffix)
        label(name, "GameFontHighlight", LEFT + 10)
        local less, more = button("-", 26, CONTROL), button("+", 26, CONTROL + 96)
        local value = Style.Text(frame, "GameFontHighlight", "CENTER")
        value:SetPoint("TOPLEFT", CONTROL + 28, y - 4)
        value:SetWidth(66)
        local function change(by)
            Page:Set(key, math.max(low, math.min(high, ns.db.options[key] + by)))
        end
        less:SetScript("OnClick", function() change(-step) end)
        more:SetScript("OnClick", function() change(step) end)
        self.controls[key] = {button = more, less = less, value = value, show = function()
            value:SetText(ns.db.options[key] .. suffix)
            less:SetEnabled(ns.db.options[key] > low)
            more:SetEnabled(ns.db.options[key] < high)
        end}
        y = y - ROW
    end

    label("CookieLock", "GameFontNormalLarge", LEFT)
    y = y - 22

    heading("Mini icon color")
    choice("colorBy", "Color by", {{"role", "Role"}, {"share", "Share of the raid"}},
        "Role uses the three colors below, and the most urgent one wins. "
        .. "Share of the raid is yellow up to a third of the raid, and red above that.")
    choice("tankColor", "Tank needs one", COLORS)
    choice("healerColor", "Healer needs one", COLORS)
    choice("damageColor", "Damage needs one", COLORS, "Raiders with no role count as damage.")

    heading("When to show")
    choice("afterPull", "If someone needs one after a pull, show",
        {{"last", "The window, if it was open"}, {"window", "The window, always"}},
        "If nobody needs one, only the mini icon comes back.")
    choice("readyCheck", "On a ready check, open the window",
        {{"off", "Off"}, {"red", "If red"}, {"yellow", "If yellow or red"}, {"anyone", "If anyone needs one"}})
    checkbox("hideInCombat", "Hide in combat")

    heading("Raid and party frames")
    checkbox("stones", "Show a stone on their frame", "Marks anyone who needs a cookie.")
    choice("stoneClick", "Clicking a stone", {{"window", "Opens the window"}, {"trade", "Starts a trade"}})
    stepper("stoneSize", "Stone size", 10, 24, 1, " px")
    choice("stoneCorner", "Stone corner", {
        {"BOTTOMRIGHT", "Bottom right"}, {"BOTTOMLEFT", "Bottom left"},
        {"TOPRIGHT", "Top right"}, {"TOPLEFT", "Top left"},
    })

    heading("Ignored players")
    choice("ignoredTrade", "If they take a cookie", {{"stop", "Stop ignoring"}, {"keep", "Keep ignoring"}})
    label("Who is ignored", "GameFontHighlight", LEFT + 10)
    self.ignoredList = button("Show list", WIDTH, CONTROL)
    self.ignoredList:SetScript("OnClick", openIgnoredList)
    y = y - ROW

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
