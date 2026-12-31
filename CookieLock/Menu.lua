-- CookieLock's own right-click menu. WoW's built-in menus break when an addon
-- opens one inside a dungeon or raid: the game hides whether the mouse is over
-- the menu, and every later menu raises an error until the next reload.
local _, ns = ...

local Style = ns.Style
local Menu = {rows = {}, items = {}}
ns.Menu = Menu

local PAD, ROW, DIVIDER, MARK = 6, 18, 7, 16

local function createRow(parent)
    local row = CreateFrame("Button", nil, parent)
    row:RegisterForClicks("LeftButtonUp")
    row.mark = row:CreateTexture(nil, "ARTWORK")
    row.mark:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
    row.mark:SetSize(MARK, MARK)
    row.mark:SetPoint("LEFT", 0, 0)
    row.text = Style.Text(row)
    row.line = row:CreateTexture(nil, "ARTWORK")
    row.line:SetColorTexture(0.35, 0.35, 0.38, 1)
    row.line:SetPoint("LEFT", 2, 0)
    row.line:SetPoint("RIGHT", -2, 0)
    row.line:SetSize(1, 1)
    local highlight = row:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints()
    highlight:SetColorTexture(1, 1, 1, 0.12)
    row:SetScript("OnClick", function(self)
        local click = self.item.click
        Menu:Close()
        click()
    end)
    return row
end

local function create()
    local frame = Style.Panel()
    frame:SetFrameStrata("FULLSCREEN_DIALOG")
    -- A click anywhere else closes it.
    frame:SetScript("OnEvent", function(self)
        if ns.Plain(self:IsMouseOver()) ~= true then Menu:Close() end
    end)
    return frame
end

-- items, top to bottom: {title = text}, {divider = true}, or
-- {text = text, click = function, checked = true, false or nil for no mark}.
function Menu:Open(items)
    self.frame = self.frame or create()
    self.items = items
    local frame, y, width, marks = self.frame, -PAD, 80, false
    for _, item in ipairs(items) do marks = marks or item.checked ~= nil end
    for index, item in ipairs(items) do
        local row = self.rows[index] or createRow(frame)
        self.rows[index], row.item = row, item
        local height = item.divider and DIVIDER or ROW
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", PAD, y)
        row:SetPoint("TOPRIGHT", -PAD, y)
        row:SetSize(1, height)
        row:EnableMouse(item.click ~= nil)
        row.line:SetShown(item.divider == true)
        row.mark:SetShown(item.checked == true)
        row.text:SetFontObject(item.title and "GameFontNormalSmall" or "GameFontHighlightSmall")
        row.text:SetText(item.title or item.text or "")
        row.text:ClearAllPoints()
        row.text:SetPoint("LEFT", marks and not item.title and MARK + 2 or 2, 0)
        width = math.max(width, row.text:GetStringWidth() + (marks and MARK + 2 or 2) + 4)
        row:Show()
        y = y - height
    end
    for index = #items + 1, #self.rows do self.rows[index]:Hide() end

    local x, bottom = GetCursorPosition()
    local scale = UIParent:GetEffectiveScale()
    frame:SetSize(width + PAD * 2, PAD - y)
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / scale, bottom / scale)
    frame:Show()
    frame:RegisterEvent("GLOBAL_MOUSE_DOWN")
end

function Menu:IsOpen()
    return self.frame ~= nil and self.frame:IsShown()
end

function Menu:Close()
    if not self:IsOpen() then return end
    self.frame:UnregisterEvent("GLOBAL_MOUSE_DOWN")
    self.frame:Hide()
end
