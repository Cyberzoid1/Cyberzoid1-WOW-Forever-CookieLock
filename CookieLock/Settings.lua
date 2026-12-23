-- The settings page, in WoW's own menu: Esc, Options, AddOns, CookieLock.
local _, ns = ...

local Page = {}
ns.Settings = Page

local COLORS = {{"red", "Red"}, {"yellow", "Yellow"}, {"green", "Stay green"}}

local function openIgnoredList()
    MenuUtil.CreateContextMenu(UIParent, function(_, menu)
        menu:CreateTitle("Click a name to stop ignoring them")
        local ignored = {}
        for guid, name in pairs(ns.db.ignored) do
            ignored[#ignored + 1] = {guid = guid, name = type(name) == "string" and name or "Unknown"}
        end
        table.sort(ignored, function(a, b) return a.name < b.name end)
        for _, entry in ipairs(ignored) do
            menu:CreateButton(entry.name, function()
                ns.model:SetIgnored(entry.guid, false)
                ns.Refresh()
            end)
        end
        if #ignored == 0 then menu:CreateTitle("Nobody is ignored") end
    end)
end

function Page:Create()
    local category, layout = Settings.RegisterVerticalLayoutCategory("CookieLock")
    self.category = category

    local function register(key, name)
        local default = ns.Model.defaults[key]
        local setting = Settings.RegisterAddOnSetting(category, "CookieLock_" .. key, key,
            ns.db.options, type(default), name, default)
        setting:SetValueChangedCallback(function() ns.ApplySettings() end)
        return setting
    end
    local function heading(name)
        layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(name))
    end
    local function dropdown(key, name, choices, tooltip)
        Settings.CreateDropdown(category, register(key, name), function()
            local container = Settings.CreateControlTextContainer()
            for _, choice in ipairs(choices) do container:Add(choice[1], choice[2]) end
            return container:GetData()
        end, tooltip)
    end
    local function checkbox(key, name, tooltip)
        Settings.CreateCheckbox(category, register(key, name), tooltip)
    end
    local function slider(key, name, low, high, step, suffix)
        local options = Settings.CreateSliderOptions(low, high, step)
        options:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right,
            function(value) return value .. suffix end)
        Settings.CreateSlider(category, register(key, name), options)
    end

    heading("Mini icon color")
    dropdown("colorBy", "Color by", {{"role", "Role"}, {"share", "Share of the raid"}},
        "Role uses the three colors below, and the most urgent one wins. "
        .. "Share of the raid is yellow up to a third of the raid, and red above that.")
    dropdown("tankColor", "Tank needs one", COLORS)
    dropdown("healerColor", "Healer needs one", COLORS)
    dropdown("damageColor", "Damage needs one", COLORS, "Raiders with no role count as damage.")

    heading("When to show")
    dropdown("afterPull", "If someone needs one after a pull, show",
        {{"last", "The window, if it was open"}, {"window", "The window, always"}},
        "If nobody needs one, only the mini icon comes back.")
    dropdown("readyCheck", "On a ready check, open the window",
        {{"off", "Off"}, {"red", "If red"}, {"yellow", "If yellow or red"}, {"anyone", "If anyone needs one"}})
    checkbox("hideInCombat", "Hide in combat")

    heading("Raid and party frames")
    checkbox("stones", "Show a stone on their frame", "Marks anyone who needs a cookie.")
    dropdown("stoneClick", "Clicking a stone", {{"window", "Opens the window"}, {"trade", "Starts a trade"}})
    slider("stoneSize", "Stone size", 10, 24, 1, " px")
    dropdown("stoneCorner", "Stone corner", {
        {"BOTTOMRIGHT", "Bottom right"}, {"BOTTOMLEFT", "Bottom left"},
        {"TOPRIGHT", "Top right"}, {"TOPLEFT", "Top left"},
    })

    heading("Ignored players")
    dropdown("ignoredTrade", "If they take a cookie", {{"stop", "Stop ignoring"}, {"keep", "Keep ignoring"}})
    layout:AddInitializer(CreateSettingsButtonInitializer("Ignored players", "Show list",
        openIgnoredList, "See who is ignored, and remove anyone.", true))

    heading("Window")
    slider("scale", "Scale", 70, 130, 5, "%")
    checkbox("locked", "Lock position")

    Settings.RegisterAddOnCategory(category)
end

function Page:Open()
    if InCombatLockdown() then return ns.Hint("Settings can't open in combat.") end
    Settings.OpenToCategory(self.category:GetID())
end
