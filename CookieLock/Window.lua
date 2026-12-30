-- The cookies window: one column per raid group, with who needs a cookie.
local _, ns = ...

local Style = ns.Style
local Window = {rows = {}}
ns.Window = Window

local PAD, HEADER, ROW, GAP, FOOTER = 6, 22, 18, 2, 22
local COLUMN = 109
local REPORT = 62           -- extra width for another warlock's shards and soulstone
local HATCH = 7             -- between the lines of an ignored row
local MIN_WIDTH = PAD * 2 + COLUMN * 2 + GAP
local SHARDS_WIDTH, CREATE_WIDTH = 60, 82

local ROW_LOOKS = {
    has = {0.18, 0.62, 0.22, 0.60},
    assumed = {0.16, 0.55, 0.20, 0.14},
    needs = {0.75, 0.16, 0.13, 0.50},
    unsure = {1, 1, 1, 0.10},
    ignored = {0.4, 0.4, 0.42, 0.18},
}

local STATUS_TEXT = {
    has = "Has one", assumed = "Assumed to have one", needs = "Needs one",
    unsure = "Not sure", ignored = "Ignored",
}

----------------------------------------------------------------
-- Another warlock's Soul Shards and soulstone, as their CookieLock reports them
----------------------------------------------------------------

local function secondsLeft(report)
    return report.readyAt and math.max(0, report.readyAt - time())
end

local function shortTime(seconds)
    if seconds == 0 then return "" end
    return seconds > 60 and math.ceil(seconds / 60) .. "m" or seconds .. "s"
end

local function createReport(row)
    local function part(itemID, x)
        local icon = row:CreateTexture(nil, "ARTWORK")
        icon:SetTexture(C_Item.GetItemIconByID(itemID))
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        icon:SetSize(11, 11)
        icon:SetPoint("LEFT", x, 0)
        local text = Style.Text(row)
        text:SetPoint("LEFT", x + 13, 0)
        return {icon = icon, text = text}
    end
    row.shards = part(ns.Game.SHARD, COLUMN - 17)
    row.soulstone = part(ns.Game.SOULSTONE, COLUMN + 11)
end

-- The time left counts down here, without any messages.
local function drawSoulstone(row)
    local left = secondsLeft(row.report)
    if left == row.soulstone.left then return end
    row.soulstone.left = left
    row.soulstone.icon:SetShown(left ~= nil)
    row.soulstone.icon:SetDesaturated(left ~= 0)
    row.soulstone.text:SetText(left and shortTime(left) or "")
end

local function drawReport(row, report)
    row.report = report
    if not row.shards then
        if not report then return end
        createReport(row)
    end
    for _, part in ipairs({row.shards, row.soulstone}) do
        part.icon:SetShown(report ~= nil)
        part.text:SetShown(report ~= nil)
    end
    if not report then return end
    row.shards.text:SetText(report.shards)
    row.soulstone.left = false
    drawSoulstone(row)
end

local function reportLines(row, lines)
    if row.status == "needs" and row.report.shards > 0 then
        lines[#lines + 1] = "Has the Soul Shards to make their own"
    end
    lines[#lines + 1] = row.report.shards .. (row.report.shards == 1 and " Soul Shard" or " Soul Shards")
    local left = secondsLeft(row.report)
    if left then
        lines[#lines + 1] = left == 0 and "Soulstone ready" or "Soulstone ready in " .. shortTime(left)
    end
end

----------------------------------------------------------------
-- Right-click menus
----------------------------------------------------------------

-- For the whole group: right-click the window anywhere but on a name.
local function openGroupMenu(_, button)
    if button ~= "RightButton" then return end
    local function item(text, change)
        return {text = text, click = function()
            change(ns.Shown(), time())
            ns.Refresh()
        end}
    end
    ns.Menu:Open({
        item("Set everyone to assumed", ns.Model.EveryoneHasOne),
        item("Clear", ns.Model.Clear),
    })
end

local function openMenu(row)
    local model, guid = ns.Shown(), row.guid
    local items = {{title = row.fullName}}
    -- A warlock whose CookieLock reports to yours sets their own status.
    if not row.isSelf and not model.warlocks[guid] then
        for _, status in ipairs({"has", "needs", "unsure"}) do
            items[#items + 1] = {
                text = STATUS_TEXT[status],
                checked = model.players[guid].status == status,
                click = function()
                    model:SetStatus(guid, status, time())
                    ns.Refresh()
                end,
            }
        end
        items[#items + 1] = {divider = true}
    end
    local ignored = model:IsIgnored(guid)
    items[#items + 1] = {
        text = "Ignore", checked = ignored,
        click = function()
            model:SetIgnored(guid, not ignored)
            ns.Refresh()
        end,
    }
    ns.Menu:Open(items)
end

----------------------------------------------------------------
-- Rows
----------------------------------------------------------------

local function isDead(row)
    local member = not ns.testModel and not row.isSelf and ns.model.roster[row.guid]
    return member and ns.Game:IsDead(member.unit)
end

local function rowTooltip(owner, row)
    local lines = {STATUS_TEXT[row.status]}
    if row.report then reportLines(row, lines) end
    if owner ~= row and row.isSelf then
        lines[#lines + 1] = "Click to make a stone"
    elseif owner ~= row then
        lines[#lines + 1] = ns.db.clickTwice and "Click to make a stone, then click again to trade"
            or "Click to make a stone and trade it"
    elseif isDead(row) then
        lines[#lines + 1] = "Dead, so no trade for now"
    elseif not row.isSelf and ns.isWarlock and ns.db.options.trading then
        lines[#lines + 1] = "Click to trade"
    end
    if ns.isWarlock then lines[#lines + 1] = "Right-click to change" end
    Style.Tooltip(owner, row.fullName, lines)
end

-- Thin diagonal lines across an ignored row. Made the first time a row needs
-- them at that width.
local function hatch(row, shown, width)
    if row.hatch and (not shown or row.hatch.width ~= width) then
        for _, line in ipairs(row.hatch) do line:Hide() end
        row.hatch = nil
    end
    if not shown then return end
    row.hatches = row.hatches or {}
    row.hatch = row.hatches[width]
    if not row.hatch then
        row.hatch = {width = width}
        row.hatches[width] = row.hatch
        for x = HATCH - ROW, width - 1, HATCH do
            local line = row:CreateLine(nil, "BORDER")
            line:SetThickness(1)
            line:SetColorTexture(1, 1, 1, 0.13)
            line:SetStartPoint("BOTTOMLEFT", row, math.max(x, 0), math.max(-x, 0))
            line:SetEndPoint("BOTTOMLEFT", row, math.min(x + ROW, width), math.min(width - x, ROW))
            row.hatch[#row.hatch + 1] = line
        end
    end
    for _, line in ipairs(row.hatch) do line:Show() end
end

local function createRow(parent)
    local row = CreateFrame("Button", nil, parent)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row.fill = row:CreateTexture(nil, "BACKGROUND")
    row.fill:SetAllPoints()
    row.role = row:CreateTexture(nil, "ARTWORK")
    row.role:SetSize(12, 12)
    row.role:SetPoint("LEFT", 3, 0)
    row.stone = Style.Stone(row, 13)
    row.stone:SetPoint("RIGHT", -3, 0)
    row.mark = Style.Text(row, "GameFontDisableSmall", "CENTER")
    row.mark:SetPoint("CENTER", row, "RIGHT", -9, 0)
    row.name = Style.Text(row)
    row.name:SetPoint("LEFT", 18, 0)
    row.name:SetWidth(COLUMN - 37)
    local highlight = row:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints()
    highlight:SetColorTexture(1, 1, 1, 0.12)

    row:SetScript("OnClick", function(self, button)
        if not ns.isWarlock then return end
        if button == "RightButton" then
            openMenu(self)
        elseif not self.isSelf then
            ns.ClickRaider(self.guid)
        end
    end)
    row:SetScript("OnEnter", function(self)
        rowTooltip(self, self)
        Window.hovered = self
        Window:CoverHovered()
    end)
    row:SetScript("OnLeave", function(self)
        GameTooltip:Hide()
        if Window.hovered == self and Window.covered ~= self then Window.hovered = nil end
    end)
    return row
end

local function drawRow(row, data, width)
    row:SetSize(width, ROW)
    row.guid, row.isSelf, row.fullName, row.status = data.guid, data.isSelf, data.name, data.status
    row.online = data.online
    local status = data.status
    row.fill:SetColorTexture(unpack(ROW_LOOKS[status]))
    hatch(row, status == "ignored", width)
    drawReport(row, data.report)
    Style.RoleIcon(row.role, data.role, data.class)
    row.name:SetText(data.label)

    row.stone:SetShown(status == "has" or status == "assumed" or status == "needs")
    if status == "needs" then Style.DimStone(row.stone) else Style.TintStone(row.stone, "green") end
    row.stone:SetAlpha(status == "assumed" and 0.45 or 1)
    row.mark:SetText(status == "unsure" and "?" or status == "ignored" and "-" or "")
    if status == "ignored" then
        row.name:SetTextColor(0.55, 0.55, 0.57)
    else
        row.name:SetTextColor(1, 1, 1)
    end
end

-- A dim name can't be traded with now: too far away, offline or dead.
function Window:RefreshRange()
    if not self.frame or not self.frame:IsShown() then return end
    for _, row in ipairs(self.rows) do
        if row:IsShown() then
            local near = row.online
            if near and not row.isSelf and not ns.testModel then
                local member = ns.model.roster[row.guid]
                near = member ~= nil and ns.Game:CanReach(member.unit)
            end
            row.name:SetAlpha(near and 1 or 0.5)
            if row.report then drawSoulstone(row) end
        end
    end
    self:CoverHovered()
end

----------------------------------------------------------------
-- The window
----------------------------------------------------------------

function Window:Create()
    local frame = Style.Panel()
    self.frame = frame
    Style.Movable(frame, "window", {"RIGHT", "RIGHT", -260, 60})

    self.stone = Style.Stone(frame, 14)
    self.stone:SetPoint("TOPLEFT", PAD, -4)
    self.title = Style.Text(frame, "GameFontNormalSmall")
    self.title:SetPoint("LEFT", self.stone, "RIGHT", 5, 0)

    self.collapse = CreateFrame("Button", nil, frame)
    self.collapse:SetSize(18, 18)
    self.collapse:SetPoint("TOPRIGHT", -3, -2)
    self.collapse.bar = self.collapse:CreateTexture(nil, "ARTWORK")
    self.collapse.bar:SetSize(9, 2)
    self.collapse.bar:SetPoint("CENTER")
    self.collapse.bar:SetColorTexture(0.8, 0.8, 0.8, 1)
    self.collapse:SetScript("OnClick", function() ns.SetView("icon") end)
    self.collapse:SetScript("OnEnter", function(button) Style.Tooltip(button, "Hide the window", {}) end)
    self.collapse:SetScript("OnLeave", function() GameTooltip:Hide() end)

    self.count = Style.Text(frame, "GameFontHighlightSmall", "RIGHT")
    self.count:SetPoint("RIGHT", self.collapse, "LEFT", -4, 0)

    self.restricted = Style.Text(frame, "GameFontDisableSmall", "CENTER")
    self.restricted:SetPoint("LEFT", self.title, "RIGHT", 5, 0)
    self.restricted:SetPoint("RIGHT", self.count, "LEFT", -5, 0)
    self.restricted:SetText("Sync restricted")

    frame:Hide()
    -- Read only on other classes: nothing to change, and no Soul Shards.
    if not ns.isWarlock then return end
    frame:SetScript("OnMouseUp", openGroupMenu)

    local shards = CreateFrame("Frame", nil, frame)
    self.shards = shards
    shards:SetSize(SHARDS_WIDTH, 18)
    shards:SetPoint("BOTTOMLEFT", PAD, 4)
    shards.icon = shards:CreateTexture(nil, "ARTWORK")
    shards.icon:SetTexture(C_Item.GetItemIconByID(ns.Game.SHARD))
    shards.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    shards.icon:SetSize(14, 14)
    shards.icon:SetPoint("LEFT")
    shards.count = Style.Text(shards)
    shards.count:SetPoint("LEFT", shards.icon, "RIGHT", 5, 0)
    shards:EnableMouse(true)
    -- Still drags the window and opens its menu.
    shards:SetMouseClickEnabled(false)
    shards:SetScript("OnEnter", function(owner)
        Style.Tooltip(owner, "Your Soul Shards", {"Each healthstone you make uses one."})
    end)
    shards:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

----------------------------------------------------------------
-- The two buttons that cast Create Healthstone. Only a protected button may
-- cast a spell, and the window can't hide or resize in combat while it holds
-- one. So both are taken out just before a fight and put back after it.
----------------------------------------------------------------

local function createTooltip(button)
    local lines = {}
    if ns.testModel then
        lines[1] = "Off in test mode."
    elseif not ns.Game:CreateSpell() then
        lines[1] = "You don't know this spell yet."
    else
        lines[1] = "Makes the best one you know. Uses a Soul Shard."
        lines[2] = "The game only lets you carry one of each kind."
    end
    Style.Tooltip(button, "Create Healthstone", lines)
end

function Window:AttachCreate()
    if not ns.isWarlock or ns.Game:Fighting() then return end
    local button = self.create
    if not button then
        button = Style.Button(self.frame, "Create stone", CREATE_WIDTH,
            "SecureActionButtonTemplate, UIPanelButtonTemplate")
        button:RegisterForClicks("LeftButtonUp")
        button:SetAttribute("useOnKeyDown", false)
        button:SetMotionScriptsWhileDisabled(true)
        button:SetScript("OnEnter", createTooltip)
        button:SetScript("OnLeave", function() GameTooltip:Hide() end)
        self.create = button
    end
    if not self.createAttached then
        button:SetParent(self.frame)
        button:SetFrameStrata(self.frame:GetFrameStrata())
        button:SetFrameLevel(self.frame:GetFrameLevel() + 2)
        button:SetPoint("BOTTOMRIGHT", self.frame, "BOTTOMRIGHT", -PAD, 4)
        button:Show()
        self.createAttached = true
    end
    local spellID = not ns.testModel and ns.Game:CreateSpell() or nil
    button:SetAttribute("type", spellID and "spell" or nil)
    button:SetAttribute("spell", spellID)
    button:SetEnabled(spellID ~= nil)
end

-- When you have no stone, an invisible button lies over the name under the
-- mouse. Its click makes the stone, and the trade follows.
local function createCover()
    local cover = CreateFrame("Button", nil, UIParent, "SecureActionButtonTemplate")
    cover:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    cover:SetAttribute("useOnKeyDown", false)
    cover:SetAttribute("type1", "spell")
    local highlight = cover:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints()
    highlight:SetColorTexture(1, 1, 1, 0.12)
    cover:SetScript("PostClick", function(_, button)
        local row = Window.covered
        if not row then return end
        if button == "RightButton" then openMenu(row) else ns.Game:PlanTrade(row.guid) end
    end)
    cover:SetScript("OnEnter", function(self)
        if Window.covered then rowTooltip(self, Window.covered) end
    end)
    cover:SetScript("OnLeave", function()
        GameTooltip:Hide()
        Window.hovered = nil
        Window:Uncover()
    end)
    return cover
end

function Window:CoverHovered()
    local row = self.hovered
    if not row or not row:IsShown() or not row.guid or ns.testModel or not ns.Game:MustMakeFirst(row.guid) then
        return self:Uncover()
    end
    if self.covered == row or InCombatLockdown() then return end
    self.cover = self.cover or createCover()
    local cover = self.cover
    cover:SetAttribute("spell1", ns.Game:CreateSpell())
    cover:SetParent(self.frame)
    cover:SetFrameStrata(self.frame:GetFrameStrata())
    cover:SetFrameLevel(row:GetFrameLevel() + 5)
    cover:ClearAllPoints()
    cover:SetAllPoints(row)
    cover:Show()
    self.covered = row
end

function Window:Uncover()
    if not self.covered or InCombatLockdown() then return end
    self.covered = nil
    self.cover:Hide()
    self.cover:ClearAllPoints()
    self.cover:SetParent(UIParent)
end

function Window:DetachButtons()
    self:Uncover()
    if not self.createAttached or InCombatLockdown() then return end
    self.create:Hide()
    self.create:ClearAllPoints()
    self.create:SetParent(UIParent)
    self.createAttached = false
end

function Window:Refresh(summary)
    self:AttachCreate()
    local model = ns.Shown()
    local groups = model:Groups()
    local used, tallest, right = 0, 1, PAD
    for _, group in ipairs(groups) do
        tallest = math.max(tallest, #group)
        local width = COLUMN
        for _, data in ipairs(group) do
            if data.report then width = COLUMN + REPORT end
        end
        for index, data in ipairs(group) do
            used = used + 1
            local row = self.rows[used] or createRow(self.frame)
            self.rows[used] = row
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", right, -(HEADER + (index - 1) * (ROW + GAP)))
            drawRow(row, data, width)
            row:Show()
        end
        right = right + width + GAP
    end
    for index = used + 1, #self.rows do self.rows[index]:Hide() end

    if not Style.Locked(self.frame) then
        self.frame:SetSize(math.max(MIN_WIDTH, right - GAP + PAD),
            HEADER + tallest * (ROW + GAP) + (ns.isWarlock and FOOTER + 2 or PAD - GAP))
    end

    if self.shards then
        local shards = ns.Game.shards
        self.shards.count:SetText(shards or "")
        if shards == 0 then
            self.shards.count:SetTextColor(1, 0.31, 0.25)
        else
            self.shards.count:SetTextColor(1, 1, 1)
        end
    end

    Style.TintStone(self.stone, summary.color)
    local problem = not ns.testModel and ns.Game:MeterProblem()
    self.restricted:SetShown(not ns.testModel and ns.Sync:Restricted())
    self.title:SetText(ns.testModel and "Cookies (test)" or "Cookies")
    if problem then
        self.count:SetText("|cffff5040Damage meter off|r")
    elseif summary.count > 0 then
        self.count:SetText(summary.count .. (summary.count == 1 and " needs one" or " need one"))
    else
        self.count:SetText(summary.unsure > 0 and summary.unsure .. " not sure" or "All set")
    end
    self:RefreshRange()
end
