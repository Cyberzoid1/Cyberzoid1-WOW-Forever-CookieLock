-- A dim stone on Blizzard's raid and party frames for anyone who needs a cookie.
-- The stones are CookieLock's own buttons sitting on top. Blizzard's frames are
-- only looked at, never changed.
local _, ns = ...

local Style = ns.Style
local FrameStones = {stones = {}}
ns.FrameStones = FrameStones

local INSET = 2

-- Pets, targets and arena frames use other unit names.
local function raiderOn(frame)
    local unit = ns.Plain(frame.unit)
    if type(unit) ~= "string" then return nil end
    if unit ~= "player" and not unit:match("^raid%d+$") and not unit:match("^party%d$") then return nil end
    return ns.Plain(UnitGUID(unit))
end

-- Every name Blizzard may give one of these frames.
local FRAME_NAMES = {}
for index = 1, 40 do FRAME_NAMES[#FRAME_NAMES + 1] = "CompactRaidFrame" .. index end
for group = 1, 8 do
    for index = 1, 5 do FRAME_NAMES[#FRAME_NAMES + 1] = "CompactRaidGroup" .. group .. "Member" .. index end
end
for index = 1, 5 do FRAME_NAMES[#FRAME_NAMES + 1] = "CompactPartyFrameMember" .. index end

local function eachUnitFrame(visit)
    for _, name in ipairs(FRAME_NAMES) do
        local frame = _G[name]
        if frame then visit(frame) end
    end
    if PartyFrame and PartyFrame.PartyMemberFramePool then
        for frame in PartyFrame.PartyMemberFramePool:EnumerateActive() do visit(frame) end
    end
end

local function clickTrades()
    return ns.isWarlock and ns.db.options.trading and ns.db.options.stoneClick == "trade"
end

local function createStone()
    local stone = CreateFrame("Button", nil, UIParent)
    stone.border = stone:CreateTexture(nil, "BACKGROUND")
    stone.border:SetAllPoints()
    stone.border:SetColorTexture(0.90, 0.24, 0.20, 1)
    stone.back = stone:CreateTexture(nil, "BORDER")
    stone.back:SetPoint("TOPLEFT", 1, -1)
    stone.back:SetPoint("BOTTOMRIGHT", -1, 1)
    stone.back:SetColorTexture(0, 0, 0, 1)
    stone.picture = stone:CreateTexture(nil, "ARTWORK")
    stone.picture:SetTexture(ns.ICON)
    stone.picture:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    stone.picture:SetPoint("TOPLEFT", 1, -1)
    stone.picture:SetPoint("BOTTOMRIGHT", -1, 1)
    Style.DimStone(stone.picture)
    stone:SetScript("OnClick", function(self)
        if clickTrades() then
            ns.Game:StartTrade(self.guid)
        else
            ns.SetView("window")
        end
    end)
    stone:SetScript("OnEnter", function(self)
        Style.Tooltip(self, self.name .. " needs a cookie", {
            clickTrades() and "Click to trade" or "Click to open CookieLock",
        })
    end)
    stone:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return stone
end

function FrameStones:Refresh()
    local options, used = ns.db.options, 0
    if options.stones and ns.visible and ns.model:SomeoneNeedsOne() then
        local corner, fighting = options.stoneCorner, ns.Game:Fighting()
        eachUnitFrame(function(frame)
            if ns.Plain(frame:IsVisible()) ~= true then return end
            local guid = raiderOn(frame)
            local member = guid and ns.model.roster[guid]
            if not member or ns.model:Status(guid) ~= "needs" then return end
            used = used + 1
            local stone = self.stones[used] or createStone()
            self.stones[used] = stone
            stone.guid, stone.name = guid, member.name
            stone:SetSize(options.stoneSize, options.stoneSize)
            stone:SetFrameStrata(ns.Plain(frame:GetFrameStrata()) or "MEDIUM")
            stone:SetFrameLevel((ns.Plain(frame:GetFrameLevel()) or 1) + 20)
            stone:ClearAllPoints()
            stone:SetPoint(corner, frame, corner,
                corner:find("LEFT") and INSET or -INSET, corner:find("TOP") and -INSET or INSET)
            -- If they stay up in combat, clicks go through to the raid frame.
            stone:EnableMouse(not fighting and not member.isSelf)
            stone:Show()
        end)
    end
    for index = used + 1, #self.stones do self.stones[index]:Hide() end
end
