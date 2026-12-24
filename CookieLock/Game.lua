-- Reads the game and hands plain values to the model. In a fight much of what
-- WoW returns is a hidden ("secret") value, so everything is checked first.
local _, ns = ...

local Game = {spells = {}, dirty = {}}

-- Off for now: only cast events are used, so a cookie eaten in a fight is missed
-- if WoW hides the cast. Set to true to read the damage meter after pulls again.
Game.readsMeter = false
ns.Game = Game

ns.ICON = "Interface\\Icons\\INV_Stone_04"

-- Every rank of healthstone, with its heal where the item data gives it late.
local STONES = {
    [5512] = 6262, [5511] = 6263, [5509] = 5720, [5510] = 5723, [9421] = 11732,
    [19004] = false, [19005] = false, [19006] = false, [19007] = false, [19008] = false,
    [19009] = false, [19010] = false, [19011] = false, [19012] = false, [19013] = false,
}

-- Create Healthstone, best rank first.
local CREATE_SPELLS = {11730, 11729, 5699, 6202, 6201}

local RETRY_SECONDS, MAX_TRIES = 2, 60
local TRADE_SLOTS = 6
-- Casting takes a few seconds; after this long a planned trade is dropped.
local MAKE_SECONDS = 8

----------------------------------------------------------------
-- Safe reading
----------------------------------------------------------------

-- The value, or nil when the game is hiding it.
local function plain(value)
    if issecretvalue and issecretvalue(value) then return nil end
    return value
end
ns.Plain = plain

local function plainTable(value)
    value = plain(value)
    if type(value) ~= "table" or (issecrettable and issecrettable(value)) then return nil end
    return value
end

local function query(method, ...)
    local ok, result = pcall(method, ...)
    if ok then return plainTable(result) end
end

----------------------------------------------------------------
-- The group
----------------------------------------------------------------

function Game:InGroup()
    return plain(IsInGroup()) and true or false
end

-- You are fighting. Used to hide everything. inCombat is set a moment before
-- the game locks protected frames.
function Game:Fighting()
    return self.inCombat or InCombatLockdown() or plain(C_InstanceEncounter.IsEncounterInProgress()) == true
end

-- Someone is still fighting, so the meter is not final yet.
function Game:GroupFighting()
    if self:Fighting() then return true end
    for _, member in ipairs(ns.model.list) do
        -- Someone fighting on the other side of the world doesn't count.
        if plain(UnitAffectingCombat(member.unit)) == true
            and plain(UnitIsVisible(member.unit)) ~= false then
            return true
        end
    end
    return false
end

-- WoW Forever gives a last name where other versions give a realm.
local function readName(unit)
    local first, last = UnitName(unit)
    first, last = plain(first), plain(last)
    if not first or first == UNKNOWNOBJECT then return nil end
    return last and last ~= "" and first .. " " .. last or first
end

local function readMember(unit, group, isMainTank)
    local guid, name = plain(UnitGUID(unit)), readName(unit)
    if not guid or not name then return nil end
    local _, class = UnitClass(unit)
    local role = plain(UnitGroupRolesAssigned(unit))
    if isMainTank then role = "TANK" end
    return {
        guid = guid, name = name, unit = unit, class = plain(class), group = group,
        role = role ~= "NONE" and role or nil,
        online = plain(UnitIsConnected(unit)) ~= false,
        isSelf = plain(UnitIsUnit(unit, "player")) == true,
    }
end

local function isHidden(unit)
    return issecretvalue and (issecretvalue(UnitGUID(unit)) or issecretvalue((UnitName(unit)))) or false
end

-- Returns nil while names are hidden, so the last known group stays up.
-- complete is false when someone has not loaded yet and is worth another look.
local function readGroup()
    local members, complete = {}, true
    if isHidden("player") or isHidden(IsInRaid() and "raid1" or "party1") then return nil end
    if IsInRaid() then
        for index = 1, GetNumGroupMembers() do
            local _, _, group, _, _, _, _, _, _, raidRole = GetRaidRosterInfo(index)
            local member = readMember("raid" .. index, plain(group) or 1, plain(raidRole) == "MAINTANK")
            if member then members[#members + 1] = member else complete = false end
        end
    else
        for index = 0, GetNumSubgroupMembers() do
            local member = readMember(index == 0 and "player" or "party" .. index, 1)
            if member then members[#members + 1] = member else complete = false end
        end
    end
    return members, complete
end

function Game:ReadRoster()
    local members, complete = readGroup()
    self.rosterPending = not complete
    if not members then return end
    ns.model:SetRoster(members, time())
    self:ReadBags()
    if ns.saved and #members > 1 then
        ns.model:Restore(ns.saved, ns.loginAt, time())
        ns.saved = nil
        self:ReadBags()
    end
end

----------------------------------------------------------------
-- Healthstones
----------------------------------------------------------------

function Game:LoadSpells(request)
    for itemID, known in pairs(STONES) do
        local _, spellID = C_Item.GetItemSpell(itemID)
        spellID = plain(spellID) or known
        if spellID then
            self.spells[spellID] = true
        end
        if request then C_Item.RequestLoadItemDataByID(itemID) end
    end
end

function Game:IsStone(itemID)
    return STONES[itemID] ~= nil
end

-- The best rank of Create Healthstone you know.
function Game:CreateSpell()
    for _, spellID in ipairs(CREATE_SPELLS) do
        if plain(C_SpellBook.IsSpellKnown(spellID)) then return spellID end
    end
end

function Game:ReadBags()
    local total = 0
    for itemID in pairs(STONES) do
        local count = plain(C_Item.GetItemCount(itemID))
        if not count then return end
        total = total + count
    end
    self.ownStones = total
    ns.model:SetOwnCount(total, time())
    if total > 0 then self:TradePlanned() end
end

----------------------------------------------------------------
-- The damage meter
----------------------------------------------------------------

function Game:MeterProblem()
    if not self.readsMeter then return nil end
    if not C_DamageMeter then return "WoW's damage meter is missing" end
    if plain(C_CVar.GetCVarBool("damageMeterEnabled")) == false then
        return "WoW's damage meter is off"
    end
end

local function sessionIDs()
    if not Game.readsMeter then return {} end
    local available = query(C_DamageMeter.GetAvailableCombatSessions)
    if not available then return nil end
    local ids = {}
    for _, entry in ipairs(available) do
        local id = plain(entry.sessionID)
        if not id then return nil end
        ids[#ids + 1] = id
    end
    table.sort(ids)
    return ids
end

function Game:SkipOldSessions()
    ns.model:SkipSessions(sessionIDs() or {}, time())
end

function Game:NoteSessions()
    for _, id in ipairs(sessionIDs() or {}) do ns.model:SessionSeen(id, time()) end
end

-- guid -> healing from healthstones, or nil when some of it is still hidden.
function Game:ReadUses(sessionID)
    local healing = Enum.DamageMeterType.HealingDone
    local session = query(C_DamageMeter.GetCombatSessionFromID, sessionID, healing)
    local sources = session and plainTable(session.combatSources)
    if not sources then return nil end
    local uses = {}
    for _, source in ipairs(sources) do
        local guid = plain(source.sourceGUID)
        if guid == nil and issecretvalue and issecretvalue(source.sourceGUID) then return nil end
        if guid and ns.model.players[guid] then
            local detail = query(C_DamageMeter.GetCombatSessionSourceFromID, sessionID, healing, guid)
            local spells = detail and plainTable(detail.combatSpells)
            if not spells then return nil end
            for _, spell in ipairs(spells) do
                local spellID, amount = plain(spell.spellID), plain(spell.totalAmount)
                if not spellID or not amount then return nil end
                if self.spells[spellID] then uses[guid] = (uses[guid] or 0) + amount end
            end
        end
    end
    return uses
end

-- Only for the cookie report, so anything hidden is simply left out.
function Game:ReadDeaths(sessionID)
    local deaths = {}
    local session = query(C_DamageMeter.GetCombatSessionFromID, sessionID, Enum.DamageMeterType.Deaths)
    for _, source in ipairs(session and plainTable(session.combatSources) or {}) do
        local guid = plain(source.sourceGUID)
        if guid then deaths[guid] = true end
    end
    return deaths
end

-- Reads every session that is new or has changed. True when all were readable.
function Game:Scan()
    local ids = sessionIDs()
    if not ids then return false end
    ns.model:KeepSessions(ids)
    local complete = true
    for _, id in ipairs(ids) do
        local session = ns.model:SessionSeen(id, time())
        if not session.read or self.dirty[id] then
            local uses = self:ReadUses(id)
            if uses then
                ns.model:ReadSession(id, uses, self:ReadDeaths(id), time())
                self.dirty[id] = nil
            else
                complete = false
            end
        end
    end
    return complete
end

function Game:WantScan()
    self.scanWanted, self.tries = true, 0
end

-- Called every second.
function Game:Tick()
    if self.rosterPending then
        self:ReadRoster()
        ns.Refresh()
    end
    if not self.scanWanted or not C_DamageMeter then return end
    if self:GroupFighting() then
        self.scanAt = nil
        return
    end
    ns.model:PullEnded(time())
    if not self.scanAt then
        self.scanAt = GetTime() + RETRY_SECONDS
        return
    end
    if GetTime() < self.scanAt then return end

    self.tries = self.tries + 1
    local complete = self:Scan()
    self.scanAt = GetTime() + RETRY_SECONDS
    if complete or self.tries >= MAX_TRIES then
        self.scanWanted, self.scanAt, self.scanFailed = false, nil, not complete
        if self.afterPullDue then
            self.afterPullDue = false
            ns.AfterPull()
        end
    end
    ns.Refresh()
end

----------------------------------------------------------------
-- Cast events
----------------------------------------------------------------

-- Everyone's casts arrive here. Outside a fight the spell can be read, so a
-- cookie eaten between pulls shows at once. In a fight WoW hides which spell
-- other players cast, unless Blizzard exempts it, and the meter fills the gap.
-- Returns true when it was someone in the group using a healthstone.
function Game:CastSucceeded(unit, spellID)
    unit, spellID = plain(unit), plain(spellID)
    if not unit or not spellID or not self.spells[spellID] then return false end
    local guid = plain(UnitGUID(unit))
    if not guid or not ns.model:CastSeen(guid, time()) then return false end
    self.castsSeen = (self.castsSeen or 0) + 1
    return true
end

-- What the game itself says about other players' healthstone casts.
function Game:CastSecrecy()
    local worst
    for spellID in pairs(self.spells) do
        local level = plain(C_Secrets.GetSpellCastSecrecy(spellID))
        if level == Enum.SecrecyLevel.AlwaysSecret then return "always hidden" end
        if level == Enum.SecrecyLevel.ContextuallySecret then worst = "hidden in fights" end
        if level == Enum.SecrecyLevel.NeverSecret then worst = worst or "never hidden" end
    end
    return worst or "unknown"
end

----------------------------------------------------------------
-- Trades
----------------------------------------------------------------

-- Click a name: opens the trade window. You put the stone in and press Trade.
function Game:StartTrade(guid)
    local member = ns.model.roster[guid]
    if not member or member.isSelf then return end
    if self:Fighting() then return ns.Hint("You can't trade in combat.") end
    if plain(UnitIsConnected(member.unit)) == false then
        return ns.Hint(member.name .. " is offline.")
    end
    if not self:InTradeRange(member.unit) then return ns.Hint(member.name .. " is too far away.") end
    InitiateTrade(member.unit)
end

-- With no stone left, clicking a name makes one first. True when that is what
-- a click on this raider should do.
function Game:MustMakeFirst(guid)
    local member = ns.model.roster[guid]
    return member ~= nil and not member.isSelf and self.ownStones == 0 and not self:Fighting()
        and self:CreateSpell() ~= nil and plain(UnitIsConnected(member.unit)) ~= false
        and self:InTradeRange(member.unit)
end

-- That click has cast the spell. The trade follows when the stone arrives.
function Game:PlanTrade(guid)
    self.planned = {guid = guid, at = GetTime()}
end

function Game:TradePlanned()
    local planned = self.planned
    self.planned = nil
    if not planned or GetTime() - planned.at > MAKE_SECONDS or self:Fighting() then return end
    local member = ns.model.roster[planned.guid]
    if not member then return end
    if ns.db.clickTwice then
        return ns.Hint("Stone ready. Click " .. member.name .. " again to trade.")
    end
    self.trade = nil
    self:StartTrade(planned.guid)
    C_Timer.After(2, function()
        if not self.trade and self.ownStones > 0 and not self:Fighting() then
            ns.Hint("Click " .. member.name .. " again to trade.")
        end
    end)
end

-- The game refused to open a trade without a click of its own. Stop trying.
function Game:ActionRefused(name)
    if type(name) == "string" and name:find("InitiateTrade") then ns.db.clickTwice = true end
end

function Game:InTradeRange(unit)
    if InCombatLockdown() then return true end
    return plain(CheckInteractDistance(unit, 2)) ~= false
end

local function readOffer()
    local offer = {stones = 0, others = 0}
    for slot = 1, TRADE_SLOTS do
        local name, _, _, _, _, _, _, itemID = GetTradePlayerItemInfo(slot)
        itemID = plain(itemID)
        if itemID and Game:IsStone(itemID) then
            offer.stones = offer.stones + 1
        elseif itemID or plain(name) then
            offer.others = offer.others + 1
        end
    end
    return offer
end

function Game:TradeOpened()
    self.trade = {guid = plain(UnitGUID("NPC")), offer = readOffer()}
end

-- The slots can empty just before the game says the trade went through, so an
-- offer that has only just disappeared is remembered for a moment.
function Game:TradeChanged()
    local trade = self.trade
    if not trade or trade.accepted then return end
    trade.guid = trade.guid or plain(UnitGUID("NPC"))
    local offer = readOffer()
    if offer.stones == 0 and trade.offer.stones > 0 then
        trade.lastOffer, trade.lastOfferAt = trade.offer, GetTime()
    end
    trade.offer = offer
end

function Game:TradeAccepted(mine)
    if not self.trade then return end
    self.trade.accepted = plain(mine) == 1
    if not self.trade.accepted then self:TradeChanged() end
end

function Game:TradeClosed()
    local trade = self.trade
    if trade then
        C_Timer.After(3, function()
            if self.trade == trade then self.trade = nil end
        end)
    end
end

function Game:Message(message)
    message = plain(message)
    local trade = self.trade
    if not message or not trade or not trade.guid then return end
    local result = message == ERR_TRADE_COMPLETE and "completed"
        or message == ERR_TRADE_TARGET_MAX_COUNT_EXCEEDED and "refused"
    if not result then return end

    local offer = trade.offer
    if offer.stones == 0 and trade.lastOffer and GetTime() - trade.lastOfferAt < 1 then
        offer = trade.lastOffer
    end
    local member = ns.model.roster[trade.guid]
    local settled = member and not InCombatLockdown()
        and plain(UnitAffectingCombat(member.unit)) == false
    ns.model:Trade(trade.guid, offer, result, time(), settled)
    if result == "completed" then self.trade = nil end
end

----------------------------------------------------------------
-- /cookie status: for checking what the game lets CookieLock see
----------------------------------------------------------------

function Game:StatusLines()
    local members, roles = #ns.model.list, 0
    for _, member in ipairs(ns.model.list) do
        if member.role then roles = roles + 1 end
    end
    local ids = C_DamageMeter and sessionIDs()
    local spells = 0
    for _ in pairs(self.spells) do spells = spells + 1 end
    local lines = {
        "Damage meter: " .. (not self.readsMeter and "not used" or self:MeterProblem() or "on"),
        ("Group: %d, with a role set: %d"):format(members, roles),
        ("Healthstone heals known: %d"):format(spells),
        ("Other players' healthstone casts: %s, seen so far: %d"):format(self:CastSecrecy(), self.castsSeen or 0),
        ("Refusal message: %s"):format(tostring(ERR_TRADE_TARGET_MAX_COUNT_EXCEEDED)),
        "Waiting to read a pull: " .. (self.scanWanted and "yes" or "no")
            .. (self.scanFailed and " (the last one stayed hidden)" or ""),
    }
    if not ids then
        lines[#lines + 1] = "Meter sessions: hidden right now"
        return lines
    end
    lines[#lines + 1] = ("Meter sessions: %d"):format(#ids)
    local latest = ids[#ids]
    if latest then
        local uses, deaths, used, died = self:ReadUses(latest), self:ReadDeaths(latest), 0, 0
        for _ in pairs(uses or {}) do used = used + 1 end
        for _ in pairs(deaths) do died = died + 1 end
        lines[#lines + 1] = uses
            and ("Latest session: %d used a cookie, %d died"):format(used, died)
            or "Latest session: healing is hidden right now"
    end
    return lines
end
