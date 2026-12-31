-- Reads the game and hands plain values to the model. In a fight much of what
-- WoW returns is a hidden ("secret") value, so everything is checked first.
local _, ns = ...

local Game = {spells = {}}
ns.Game = Game

ns.ICON = "Interface\\Icons\\INV_Stone_04"

-- Every rank of healthstone, with its heal where the item data gives it late.
local STONES = {
    [5512] = 6262, [5511] = 6263, [5509] = 5720, [5510] = 5723, [9421] = 11732,
    [19004] = false, [19005] = false, [19006] = false, [19007] = false, [19008] = false,
    [19009] = false, [19010] = false, [19011] = false, [19012] = false, [19013] = false,
}

-- Weakest to strongest, for picking the best one to hand out.
local STRENGTH = {}
for index, itemID in ipairs({
    5512, 19004, 19005, 5511, 19006, 19007, 5509, 19008, 19009, 5510, 19010, 19011, 9421, 19012, 19013,
}) do STRENGTH[itemID] = index end

-- Create Healthstone, best rank first.
local CREATE_SPELLS = {11730, 11729, 5699, 6202, 6201}

Game.SHARD, Game.SOULSTONE = 6265, 5232
local SOULSTONES, SOULSTONE_LEVEL = {5232, 16892, 16893, 16895, 16896}, 18

local RETRY_SECONDS, MAX_TRIES = 2, 60
local TRADE_SLOTS = 6
-- Casting takes a few seconds; after this long a planned trade is dropped.
local MAKE_SECONDS = 8
-- A trade that opens this soon after you clicked a name is that one.
local CLICK_SECONDS = 10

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
    ns.Refresh()
end

----------------------------------------------------------------
-- Healthstones
----------------------------------------------------------------

-- Item data can arrive late; asking for it makes the game send it.
function Game:LoadSpells()
    for itemID in pairs(STONES) do
        self:LoadSpell(itemID)
        C_Item.RequestLoadItemDataByID(itemID)
    end
end

function Game:LoadSpell(itemID)
    local known = STONES[itemID]
    if known == nil then return end
    local _, spellID = C_Item.GetItemSpell(itemID)
    spellID = plain(spellID) or known
    if spellID then self.spells[spellID] = true end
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
    ns.model:SetOwnCount(total, time())
    local shards = plain(C_Item.GetItemCount(self.SHARD)) or self.shards
    if total ~= self.ownStones or shards ~= self.shards then ns.Refresh() end
    self.ownStones, self.shards = total, shards
    if total > 0 then
        self:TradePlanned()
        self:FillTrade()
    end
end

-- When you can use a soulstone again, in time(). 0 is now, nil is unknown.
function Game:SoulstoneReadyAt()
    if (plain(UnitLevel("player")) or 0) < SOULSTONE_LEVEL then return nil end
    local latest
    for _, itemID in ipairs(SOULSTONES) do
        local start, duration = C_Container.GetItemCooldown(itemID)
        start, duration = plain(start), plain(duration)
        -- Shorter ones are only the pause after casting something else.
        if start and duration then
            latest = math.max(latest or 0, duration > 60 and start + duration or 0)
        end
    end
    if not latest then return nil end
    return latest > GetTime() and math.floor(time() + latest - GetTime() + 0.5) or 0
end

----------------------------------------------------------------
-- The damage meter
----------------------------------------------------------------

function Game:MeterProblem()
    if not C_DamageMeter then return "WoW's damage meter is missing" end
    if plain(C_CVar.GetCVarBool("damageMeterEnabled")) == false then
        return "WoW's damage meter is off"
    end
end

-- The sessions worth reading, oldest first: the last one read, which may have
-- grown, and everything after it.
local function sessionIDs()
    local available = query(C_DamageMeter.GetAvailableCombatSessions)
    if not available then return nil end
    local ids, lastRead, newest = {}, ns.model.lastRead or 0, nil
    for _, entry in ipairs(available) do
        local id = plain(entry.sessionID)
        if not id then return nil end
        newest = math.max(newest or id, id)
        if id >= lastRead then ids[#ids + 1] = id end
    end
    if newest and newest < lastRead then
        -- The meter started counting from one again.
        ns.model:ForgetSessions()
        return sessionIDs()
    end
    table.sort(ids)
    return ids
end

function Game:SkipOldSessions()
    local ids = sessionIDs()
    if ids and #ids > 0 then ns.model:SkipSessions(ids[#ids], time()) end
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

-- Reads what is new since the last pull. True when everything was readable.
function Game:Scan()
    local ids = sessionIDs()
    if not ids then return false end
    for _, id in ipairs(ids) do
        local uses = self:ReadUses(id)
        if not uses then return false end
        ns.model:ReadSession(id, uses, self:ReadDeaths(id), time())
    end
    return true
end

function Game:WantScan()
    self.scanWanted, self.tries = true, 0
end

-- Called every second.
function Game:Tick()
    if self.rosterPending then self:ReadRoster() end
    if not self.scanWanted or not C_DamageMeter then return end
    if self:GroupFighting() then
        self.scanAt = nil
        return
    end
    -- Now, not when the next pull starts: the meter can have its session before
    -- you are in combat yourself.
    if ns.model.pull and not ns.model.pull.stop then self:NoteSessions() end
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
-- Trades
----------------------------------------------------------------

function Game:IsDead(unit)
    return plain(UnitIsDeadOrGhost(unit)) == true
end

-- Alive, online and close enough. Being out of reach never changes a status:
-- the dead will want a stone once they are back up.
function Game:CanReach(unit)
    return plain(UnitIsConnected(unit)) ~= false and not self:IsDead(unit) and not self:IsDead("player")
        and self:InTradeRange(unit)
end

-- Click a name: opens the trade window. You press Trade. True once it asked for
-- a trade.
function Game:StartTrade(guid)
    local member = ns.model.roster[guid]
    if not member or member.isSelf or not ns.isWarlock then return end
    if self:Fighting() then return ns.Hint("You can't trade in combat.") end
    if self:IsDead("player") then return ns.Hint("You can't trade while you're dead.") end
    if plain(UnitIsConnected(member.unit)) == false then
        return ns.Hint(member.name .. " is offline.")
    end
    if self:IsDead(member.unit) then return ns.Hint(member.name .. " is dead.") end
    if not self:InTradeRange(member.unit) then return ns.Hint(member.name .. " is too far away.") end
    self.clicked = {guid = guid, at = GetTime()}
    InitiateTrade(member.unit)
    return true
end

-- With no stone left, clicking a name makes one first. True when that is what
-- a click on this raider should do. On your own name it only makes the stone.
function Game:MustMakeFirst(guid)
    local member = ns.model.roster[guid]
    if not member or self.ownStones ~= 0 or self:Fighting() or not self:CreateSpell() then
        return false
    end
    if member.isSelf then return not self:IsDead("player") end
    if not ns.db.options.trading then return false end
    -- Don't spend a Soul Shard on a trade that would be left empty.
    if ns.model:FillsTrades() and ns.model:TradeWith(guid, true) ~= "give" then return false end
    return self:CanReach(member.unit)
end

-- That click has cast the spell. The trade follows when the stone arrives.
function Game:PlanTrade(guid)
    local member = ns.model.roster[guid]
    if member and member.isSelf then return end
    self.planned = {guid = guid, at = GetTime()}
end

function Game:TradePlanned()
    local planned = self.planned
    self.planned = nil
    if not planned or GetTime() - planned.at > MAKE_SECONDS or self:Fighting() then return end
    local member = ns.model.roster[planned.guid]
    -- Someone else may have opened a trade with you in the meantime.
    if not member or self.trade and not self.trade.closed then return end
    if ns.db.clickTwice then
        return ns.Hint("Stone ready. Click " .. member.name .. " again to trade.")
    end
    self.trade = nil
    if not self:StartTrade(planned.guid) then return end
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
        -- An empty slot has item number 0.
        itemID, name = plain(itemID) or 0, plain(name) or ""
        if Game:IsStone(itemID) then
            offer.stones = offer.stones + 1
        elseif itemID ~= 0 or name ~= "" then
            offer.others = offer.others + 1
        end
    end
    return offer
end

-- The best healthstone in your bags that a player of this level can use.
local function findStone(level)
    local best, bestBag, bestSlot = 0, nil, nil
    for bag = 0, NUM_BAG_SLOTS do
        for slot = 1, plain(C_Container.GetContainerNumSlots(bag)) or 0 do
            local itemID = plain(C_Container.GetContainerItemID(bag, slot))
            local strength = itemID and STRENGTH[itemID]
            if strength and strength > best then
                local _, _, _, _, needed = C_Item.GetItemInfo(itemID)
                needed = plain(needed)
                if not needed or not level or needed <= level then
                    best, bestBag, bestSlot = strength, bag, slot
                end
            end
        end
    end
    return bestBag, bestSlot
end

-- Every trade comes through here: a name you clicked, one you started
-- yourself, or one they started.
function Game:TradeOpened()
    local trade, clicked = {offer = readOffer()}, self.clicked
    self.trade, self.clicked = trade, nil
    trade.clicked = clicked and GetTime() - clicked.at < CLICK_SECONDS and clicked.guid
    -- On another class the stone in your bags is your own.
    if not ns.isWarlock then return end
    self:AnswerTrade()
    if trade.answered or self:Fighting() or not ns.model:FillsTrades() then return end
    C_Timer.After(0.5, function()
        if self.trade ~= trade or trade.closed then return end
        self:AnswerTrade()
        if not trade.guid then
            ns.Hint("WoW isn't saying who this trade is with. Drag the healthstone in.")
        end
    end)
end

-- Decides once per trade, as soon as the game says who it is with.
function Game:AnswerTrade()
    local trade = self.trade
    trade.guid = trade.guid or plain(UnitGUID("NPC"))
    if not trade.guid or self:Fighting() then return end
    trade.answered = true
    -- They may have only just joined.
    if self.rosterPending then self:ReadRoster() end
    local answer, name = ns.model:TradeWith(trade.guid, trade.clicked == trade.guid), readName("NPC") or "This player"
    if answer == "has" then return ns.Hint(name .. " already has a healthstone.") end
    if answer == "assumed" then return ns.Hint(name .. " should already have a healthstone.") end
    if answer ~= "give" or trade.offer.stones + trade.offer.others > 0 then return end
    trade.wantsStone = true
    if self.ownStones == 0 then
        return ns.Hint("You have no healthstone. Make one now and it goes in.")
    end
    self:FillTrade()
end

-- Puts one healthstone in, once per trade. Also runs when a new stone lands in
-- your bags while the trade is open.
function Game:FillTrade()
    local trade = self.trade
    if not trade or not trade.wantsStone or trade.closed or self:Fighting() then return end
    trade.wantsStone = false
    -- You are already holding something, perhaps to put it in yourself.
    if GetCursorInfo() then return end
    local bag, slot = findStone(plain(UnitLevel("NPC")))
    if not bag then return ns.Hint("They are too low level for your healthstone.") end
    C_Container.PickupContainerItem(bag, slot)
    local held = GetCursorInfo() ~= nil
    if held then ClickTradeButton(1) end
    -- Still in your hand, or never picked up: the game said no.
    if not held or GetCursorInfo() then
        ClearCursor()
        ns.Hint("Drag the healthstone into the trade.")
    end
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
    -- You put something in yourself, so leave the rest to you.
    if offer.stones + offer.others > 0 then trade.wantsStone = false end
end

function Game:TradeAccepted(mine)
    if not self.trade then return end
    self.trade.accepted = plain(mine) == 1
    if not self.trade.accepted then self:TradeChanged() end
end

function Game:TradeClosed()
    local trade = self.trade
    if trade then
        trade.closed = true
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
    if ns.model:Trade(trade.guid, offer, result, time(), settled) then ns.Refresh() end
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
        "Damage meter: " .. (self:MeterProblem() or "on"),
        ("Group: %d, with a role set: %d"):format(members, roles),
        ("Healthstone heals known: %d"):format(spells),
        ("Refusal message: %s"):format(tostring(ERR_TRADE_TARGET_MAX_COUNT_EXCEEDED)),
        "Waiting to read a pull: " .. (self.scanWanted and "yes" or "no")
            .. (self.scanFailed and " (the last one stayed hidden)" or ""),
    }
    if not ids then
        lines[#lines + 1] = "Meter sessions: hidden right now"
        return lines
    end
    if #ids == 0 then lines[#lines + 1] = "Meter sessions: none yet" end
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
