-- The cookie report: who used theirs, and who died with one. For fun, and only
-- for this session.
local _, ns = ...

local Style = ns.Style
local Report = {rows = {}}
ns.Report = Report

local WIDTH, PAD, HEADER, ROW = 210, 8, 22, 16

local function createRow(parent, font)
    local row = {
        name = Style.Text(parent, font), used = Style.Text(parent, font, "RIGHT"),
        died = Style.Text(parent, font, "RIGHT"),
    }
    row.name:SetWidth(90)
    return row
end

local function placeRow(row, parent, y)
    row.name:SetPoint("TOPLEFT", parent, "TOPLEFT", PAD, y)
    row.used:SetPoint("TOPRIGHT", parent, "TOPLEFT", 128, y)
    row.died:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -PAD, y)
end

local function fillRow(row, name, used, died)
    row.name:SetText(name)
    row.used:SetText(used)
    row.died:SetText(died)
end

function Report:Create()
    local frame = Style.Panel()
    self.frame = frame
    Style.Movable(frame, frame, "report", {"CENTER", "CENTER", 0, 0})
    local title = Style.Text(frame, "GameFontNormalSmall")
    title:SetPoint("TOPLEFT", PAD, -6)
    title:SetText("Cookie report")

    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    close:SetSize(20, 20)
    close:SetPoint("TOPRIGHT", -1, -1)
    close:SetScript("OnClick", function() self:Toggle() end)

    self.headings = createRow(frame, "GameFontDisableSmall")
    placeRow(self.headings, frame, -(HEADER + 2))
    fillRow(self.headings, "Raider", "Used", "Died with one")
    self.empty = Style.Text(frame, "GameFontHighlightSmall")
    self.empty:SetPoint("TOPLEFT", PAD, -(HEADER + 2 + ROW))
    self.empty:SetText("No cookies used yet.")
    self.total = createRow(frame, "GameFontNormalSmall")
    frame:Hide()
end

function Report:IsOpen()
    return self.open == true
end

function Report:Toggle()
    self.open = not self.open
    ns.Refresh()
end

-- The window is only made the first time you open it.
function Report:Refresh(show)
    if not self.frame then
        if not show then return end
        self:Create()
        ns.ApplySettings()
    end
    self.frame:SetShown(show)
    if not show then return end
    local report = ns.Shown():Report()
    local y = -(HEADER + 2 + ROW)
    for index, data in ipairs(report.rows) do
        local row = self.rows[index]
        if not row then
            row = createRow(self.frame)
            placeRow(row, self.frame, y)
            self.rows[index] = row
        end
        fillRow(row, data.name, data.used, data.died)
        y = y - ROW
    end
    for index = #report.rows + 1, #self.rows do fillRow(self.rows[index], "", "", "") end
    self.empty:SetShown(#report.rows == 0)
    if #report.rows == 0 then y = y - ROW end

    for _, text in pairs(self.total) do text:ClearAllPoints() end
    placeRow(self.total, self.frame, y - 4)
    fillRow(self.total, "Whole raid", report.used, report.died)
    self.frame:SetSize(WIDTH, -y + 4 + ROW + 4)
end
