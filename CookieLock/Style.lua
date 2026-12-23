-- Shared looks: panels, the stone picture, role icons and saved positions.
local _, ns = ...

local Style = {}
ns.Style = Style

local WHITE = "Interface\\Buttons\\WHITE8X8"

Style.colors = {
    green = {0.25, 0.78, 0.30}, yellow = {0.95, 0.77, 0.20},
    red = {0.90, 0.24, 0.20}, gray = {0.50, 0.52, 0.55},
}

function Style.Panel(parent)
    local panel = CreateFrame("Frame", nil, parent or UIParent, "BackdropTemplate")
    panel:SetBackdrop({bgFile = WHITE, edgeFile = WHITE, edgeSize = 1})
    panel:SetBackdropColor(0.05, 0.05, 0.06, 0.9)
    panel:SetBackdropBorderColor(0.35, 0.35, 0.38, 1)
    panel:SetFrameStrata("MEDIUM")
    panel:SetClampedToScreen(true)
    panel:EnableMouse(true)
    return panel
end

function Style.Text(parent, font, justify)
    local text = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    text:SetJustifyH(justify or "LEFT")
    text:SetWordWrap(false)
    return text
end

-- The game won't let an addon move, resize, show or hide a protected frame in
-- combat. Holding the create button makes the window one.
function Style.Locked(frame)
    return InCombatLockdown() and (frame:IsProtected())
end

function Style.Button(parent, label, width, template)
    local button = CreateFrame("Button", nil, parent, template or "UIPanelButtonTemplate")
    button:SetSize(width, 18)
    button:SetNormalFontObject("GameFontNormalSmall")
    button:SetHighlightFontObject("GameFontHighlightSmall")
    button:SetDisabledFontObject("GameFontDisableSmall")
    button:SetText(label)
    return button
end

function Style.Stone(parent, size)
    local stone = parent:CreateTexture(nil, "ARTWORK")
    stone:SetTexture(ns.ICON)
    stone:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    stone:SetSize(size, size)
    return stone
end

-- The picture is green already. Tinting it directly turns it brown, so the
-- color is taken out first.
function Style.TintStone(stone, color)
    local natural = color == "green"
    stone:SetDesaturated(not natural)
    if natural then
        stone:SetVertexColor(1, 1, 1)
    else
        local tint = Style.colors[color]
        stone:SetVertexColor(0.35 + tint[1] * 0.65, 0.35 + tint[2] * 0.65, 0.35 + tint[3] * 0.65)
    end
end

function Style.DimStone(stone)
    stone:SetDesaturated(true)
    stone:SetVertexColor(0.65, 0.65, 0.68)
end

-- Role icon, or the class icon when no role is set.
function Style.RoleIcon(texture, role, class)
    if role then
        texture:SetTexCoord(0, 1, 0, 1)
        texture:SetAtlas(GetMicroIconForRole(role))
        texture:Show()
    elseif class and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[class] then
        texture:SetTexture("Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES")
        texture:SetTexCoord(unpack(CLASS_ICON_TCOORDS[class]))
        texture:Show()
    else
        texture:Hide()
    end
end

function Style.Tooltip(owner, title, lines)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText(title, 1, 1, 1)
    for _, line in ipairs(lines) do GameTooltip:AddLine(line, 0.8, 0.8, 0.8, true) end
    GameTooltip:Show()
end

----------------------------------------------------------------
-- Dragging, with the spot saved per character
----------------------------------------------------------------

function Style.Place(frame)
    if Style.Locked(frame) then return end
    local spot = ns.db.positions[frame.spotKey] or frame.defaultSpot
    frame:ClearAllPoints()
    frame:SetPoint(spot[1], UIParent, spot[2], spot[3], spot[4])
end

function Style.Movable(frame, handle, key, defaultSpot)
    frame.spotKey, frame.defaultSpot = key, defaultSpot
    frame:SetMovable(true)
    handle:RegisterForDrag("LeftButton")
    handle:SetScript("OnDragStart", function()
        if not ns.db.options.locked and not Style.Locked(frame) then frame:StartMoving() end
    end)
    handle:SetScript("OnDragStop", function()
        if Style.Locked(frame) then return end
        frame:StopMovingOrSizing()
        local point, _, relativePoint, x, y = frame:GetPoint(1)
        ns.db.positions[key] = {point, relativePoint, x, y}
    end)
    Style.Place(frame)
end
