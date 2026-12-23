-- The mini icon: how many raiders need a cookie, colored by how urgent it is.
-- It stays up next to the window, and clicking it opens or hides the window.
local _, ns = ...

local Style = ns.Style
local MiniIcon = {}
ns.MiniIcon = MiniIcon

local SIZE = 36

local function openMenu(owner)
    MenuUtil.CreateContextMenu(owner, function(_, menu)
        menu:CreateButton("Cookie report", function() ns.Report:Toggle() end)
        menu:CreateButton("Settings", function() ns.Settings:Open() end)
    end)
end

local function showTooltip(owner)
    local summary, lines = ns.Shown():Summary(), {}
    local title = "Nobody needs a cookie"
    if summary.count > 0 then
        title = "Needs a cookie"
        for _, name in ipairs(summary.names) do lines[#lines + 1] = name end
    elseif summary.color == "gray" then
        title = "CookieLock"
        lines[1] = "Gray means someone is Not sure. Open the window and press Everyone has one to start."
    end
    local problem = not ns.testModel and ns.Game:MeterProblem()
    if problem then
        lines[#lines + 1] = "|cffff5040" .. problem .. ", so used cookies can't be seen.|r"
    end
    Style.Tooltip(owner, title, lines)
end

function MiniIcon:Create()
    local frame = CreateFrame("Button", nil, UIParent, "BackdropTemplate")
    self.frame = frame
    frame:SetSize(SIZE, SIZE)
    frame:SetFrameStrata("MEDIUM")
    frame:SetClampedToScreen(true)
    frame:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 2,
    })
    frame:SetBackdropColor(0.05, 0.05, 0.06, 0.8)
    self.stone = Style.Stone(frame, SIZE - 6)
    self.stone:SetPoint("CENTER")

    self.count = frame:CreateFontString(nil, "OVERLAY", "NumberFontNormalLarge")
    self.count:SetPoint("BOTTOMRIGHT", -3, 3)

    frame:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    frame:SetScript("OnClick", function(owner, button)
        GameTooltip:Hide()
        if button == "RightButton" then openMenu(owner) else ns.ToggleWindow() end
    end)
    frame:SetScript("OnEnter", showTooltip)
    frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
    Style.Movable(frame, frame, "icon", {"RIGHT", "RIGHT", -216, 115})
    frame:Hide()
end

function MiniIcon:Refresh()
    local summary = ns.Shown():Summary()
    Style.TintStone(self.stone, summary.color)
    local color = Style.colors[summary.color]
    self.frame:SetBackdropBorderColor(color[1], color[2], color[3], 1)
    self.count:SetText(summary.count > 0 and summary.count or "")
end
