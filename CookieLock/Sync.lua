-- Shares who has a healthstone with other warlocks who run CookieLock, over
-- hidden addon messages. Nothing here reaches chat. What to believe is up to
-- the model; this file only decides what to send, and when.
local _, ns = ...

local plain = ns.Plain
local Sync = {askers = {}, waitUntil = 0, blockedUntil = 0}
ns.Sync = Sync

-- Three kinds of message, all written the same way:
--   H hello   says what you know and asks for the rest
--   R reply   what the one who said hello was missing
--   C change  what just changed, for everyone
-- 1H|7F3A09C1:2:12,7F3B1180:0:40|7F3A1C52,32,1,1700 is the version and kind,
-- then who:status:age for each player, then your own ID, Soul Shards,
-- healthstone and soulstone seconds.
local PREFIX, VERSION = "CookieLock", "1"
local KINDS = {H = "hello", R = "reply", C = "change"}
local PEOPLE, LONGEST = 10, 200         -- per message; the game allows 255
-- WoW allows 10 messages at once and then one a second.
local BURST = 10
local LONGEST_PAUSE, BLOCKED_PAUSE = 60, 10
local SCAN_PATIENCE = 10
local LOG_LINES, LOG_TRIM, LOG_SHOWN = 3000, 1000, 400

----------------------------------------------------------------
-- The debug log: /cookie debug
----------------------------------------------------------------

function Sync:Log(...)
    if not ns.db.debug then return end
    local log = ns.db.log
    if #log >= LOG_LINES then
        log = {unpack(log, LOG_TRIM + 1)}
        ns.db.log = log
    end
    local line = date("%m-%d %H:%M:%S") .. "  " .. table.concat({...}, "  ")
    log[#log + 1] = line
    -- Saved data only reaches the disk on a reload or logout. WoW's own log may
    -- be written sooner.
    pcall(C_Log.LogMessage, "CookieLock  " .. line)
end

local function createLogWindow()
    local window = ns.Style.Panel()
    window:SetSize(620, 340)
    window:SetPoint("CENTER")
    window:SetFrameStrata("DIALOG")
    local title = ns.Style.Text(window)
    title:SetPoint("TOPLEFT", 10, -9)
    title:SetText("Press Ctrl+C to copy the log, then Esc to close.")
    window.close = CreateFrame("Button", nil, window, "UIPanelCloseButton")
    window.close:SetPoint("TOPRIGHT", 0, 0)
    window.close:SetScript("OnClick", function() window:Hide() end)
    local scroll = CreateFrame("ScrollFrame", nil, window, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 10, -28)
    scroll:SetPoint("BOTTOMRIGHT", -30, 10)
    local box = CreateFrame("EditBox", nil, scroll)
    box:SetMultiLine(true)
    box:SetAutoFocus(false)
    box:SetFontObject("GameFontHighlightSmall")
    box:SetWidth(575)
    box:SetScript("OnEscapePressed", function() window:Hide() end)
    scroll:SetScrollChild(box)
    window.box = box
    return window
end

-- /cookie log: the newest lines, selected and ready to copy.
function Sync:ShowLog()
    local log = ns.db.log
    if not log then return ns.Print("There is no log yet. Type /cookie debug to start one.") end
    self.logWindow = self.logWindow or createLogWindow()
    local text = table.concat(log, "\n", math.max(1, #log - LOG_SHOWN + 1))
    self.logWindow:Show()
    local box = self.logWindow.box
    -- WoW reads a | as the start of a color or link.
    box:SetText((text:gsub("|", "/")))
    box:SetFocus()
    box:HighlightText()
end

function Sync:ToggleDebug()
    ns.db.debug = not ns.db.debug
    if ns.db.debug then
        ns.db.log = {}
        self:Log("log started", C_AddOns.GetAddOnMetadata("CookieLock", "Version"))
    end
    return ns.db.debug
end

----------------------------------------------------------------
-- Player IDs
----------------------------------------------------------------

local function ownGUID()
    for _, member in ipairs(ns.model.list) do
        if member.isSelf then return member.guid end
    end
end

local function shortID(guid)
    return guid:match("^Player%-%d+%-(%x+)$") or guid
end

-- Two players from different realms can share the last part of their ID. They
-- are sent in full.
local function readIDs()
    local ids, shared = {}, {}
    for guid in pairs(ns.model.roster) do
        local id = shortID(guid)
        if ids[id] then shared[id] = true end
        ids[id] = guid
    end
    return ids, shared
end

local function idOf(guid, shared)
    local id = shortID(guid)
    return shared[id] and guid or id
end

local function whoIs(id, ids, shared)
    if ns.model.roster[id] then return id end
    return not shared[id] and ids[id] or nil
end

----------------------------------------------------------------
-- When it runs
----------------------------------------------------------------

local function channel()
    if plain(IsInGroup(LE_PARTY_CATEGORY_INSTANCE)) then return "INSTANCE_CHAT" end
    if not ns.Game:InGroup() then return nil end
    return IsInRaid() and "RAID" or "PARTY"
end

-- With no other warlock around there is nobody to tell. The debug log sends
-- anyway, so one warlock can see what the game lets through.
local function wanted()
    return ns.db.options.sync and channel() ~= nil and (ns.db.debug or ns.model:HasOtherWarlock()) or false
end

-- Hidden counts as blocked.
function Sync:IsBlocked()
    return plain(C_ChatInfo.InChatMessagingLockdown()) ~= false or GetTime() < self.blockedUntil
end

-- Shown in the window's title.
function Sync:Restricted()
    return self.active and self.blocked or false
end

function Sync:Start()
    self.tokens = BURST
    C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
    if ns.db.debug then ns.Print("The debug log is on. Type /cookie debug to stop it.") end
end

-- A few seconds at random, so that not everyone says hello at once.
function Sync:SayHello(why)
    self.helloAt = GetTime() + math.random(1, 3)
    self:Log("hello planned", why)
end

----------------------------------------------------------------
-- Sending
----------------------------------------------------------------

-- What other copies are told about you, or nil while it isn't known yet.
local function readOwn()
    local shards, stones = ns.Game.shards, ns.Game.ownStones
    if not shards or not stones then return nil end
    return {shards = shards, stone = stones > 0, readyAt = ns.Game:SoulstoneReadyAt()}
end

local function secondsLeft(readyAt)
    return readyAt and math.max(0, readyAt - time())
end

-- Every single shard isn't worth a message.
local function ownChanged(told, own)
    if told.stone ~= own.stone or (told.shards == 0) ~= (own.shards == 0) then return true end
    local before, after = secondsLeft(told.readyAt), secondsLeft(own.readyAt)
    if not before or not after then return before ~= after end
    return math.abs(before - after) > 5
end

local function write(kind, facts, own)
    local _, shared = readIDs()
    local tail = ("|%s,%d,%d,%s"):format(idOf(ownGUID(), shared), own.shards, own.stone and 1 or 0,
        secondsLeft(own.readyAt) or "")
    local messages, people, length, now = {}, {}, 0, time()
    local function finish()
        messages[#messages + 1] = VERSION .. kind .. "|" .. table.concat(people, ",") .. tail
        people, length = {}, 0
    end
    for _, fact in ipairs(facts) do
        local entry = ("%s:%d:%d"):format(idOf(fact.guid, shared), fact.code, math.max(0, now - fact.since))
        if #people == PEOPLE or length + #entry > LONGEST then finish() end
        people[#people + 1], length = entry, length + #entry + 1
    end
    if #people > 0 or #messages == 0 then finish() end
    return messages
end

local function resultName(result)
    for name, value in pairs(Enum.SendAddonMessageResult) do
        if value == result then return name end
    end
    return "result " .. tostring(result)
end

-- True once all of it is sent. Otherwise it is written again later, so the ages
-- are always right.
function Sync:Send(kind, facts)
    local own = readOwn()
    if not own or not ownGUID() then return false end
    local messages, where = write(kind, facts, own), channel()
    if #messages > self.tokens then
        self:Log("waiting", KINDS[kind], #messages .. " to send, room for " .. self.tokens)
        return false
    end
    for _, message in ipairs(messages) do
        local ok, result = pcall(C_ChatInfo.SendAddonMessage, PREFIX, message, where)
        result = ok and plain(result) or nil
        self.tokens = self.tokens - 1
        self:Log("sent", KINDS[kind], where, resultName(result), message)
        if result ~= Enum.SendAddonMessageResult.Success then
            self:Refused(result)
            return false
        end
    end
    self.pause, self.told, self.ownAt = nil, own, nil
    return true
end

-- Each refusal in a row doubles the wait.
function Sync:Refused(result)
    if result == Enum.SendAddonMessageResult.AddOnMessageLockdown then
        self.blockedUntil = GetTime() + BLOCKED_PAUSE
        return
    end
    self.pause = math.min((self.pause or 1) * 2, LONGEST_PAUSE)
    self.waitUntil, self.tokens = GetTime() + self.pause, 0
    self:Log("slowing down", self.pause .. " seconds")
end

-- What at least one of those who said hello doesn't know yet.
function Sync:Answer()
    local facts = {}
    for _, fact in ipairs(ns.model:Facts()) do
        for _, theirs in pairs(self.askers) do
            if ns.model.IsNews(fact, theirs[fact.guid]) then
                facts[#facts + 1] = fact
                break
            end
        end
    end
    return facts
end

-- While a pull is being read, what you know may just have become old news. So a
-- hello or reply that is due waits for that, but not for long.
local function isDue(at, now)
    return at ~= nil and now >= at and (not ns.Game.scanWanted or now >= at + SCAN_PATIENCE)
end

function Sync:SendNext()
    local now, model = GetTime(), ns.model
    if isDue(self.helloAt, now) then
        if self:Send("H", model:Facts()) then self.helloAt, model.news = nil, {} end
    elseif isDue(self.askedAt, now) then
        if self:Send("R", self:Answer()) then self.askers, self.askedAt = {}, nil end
    elseif self.helloAt then
        return      -- it will hold everything else too
    elseif next(model.news) then
        local facts = model:Facts(model.news)
        if #facts == 0 or self:Send("C", facts) then model.news = {} end
    elseif self.told then
        self:SendOwn(now)
    end
end

-- After a pull everyone's changes at once, so that waits a moment too.
function Sync:SendOwn(now)
    local own = readOwn()
    if not own or not ownChanged(self.told, own) then
        self.ownAt = nil
    elseif ns.Game.scanWanted then
        self.ownAt, self.afterPull = nil, true
        return
    else
        self.ownAt = self.ownAt or now + (self.afterPull and math.random(1, 3) or 0)
        if now >= self.ownAt then self:Send("C", {}) end
    end
    self.afterPull = false
end

-- Called every second.
function Sync:Tick()
    self.tokens = math.min(BURST, self.tokens + 1)
    local active = wanted()
    if active ~= (self.active or false) then
        self.active, self.where, self.blocked = active, nil, false
        self:Log(active and "sync on" or "sync off")
        if not active then
            self.askers, self.askedAt, self.told, self.helloAt = {}, nil, nil, nil
            ns.model:ForgetWarlocks()
        end
        ns.Refresh()
    end
    if not active then
        ns.model.news = {}
        return
    end
    if channel() ~= self.where then
        self.where = channel()
        self:SayHello("now in " .. self.where)
    end
    local blocked = self:IsBlocked()
    if blocked ~= self.blocked then
        self.blocked = blocked
        local _, place = IsInInstance()
        self:Log(blocked and "BLOCKED by the game" or "no longer blocked", "in: " .. tostring(plain(place)),
            "fighting: " .. tostring(ns.Game:Fighting()))
        if not blocked then self:SayHello("messages work again") end
        ns.Refresh()
    end
    if blocked or ns.Game:Fighting() or GetTime() < self.waitUntil then return end
    self:SendNext()
end

----------------------------------------------------------------
-- Receiving
----------------------------------------------------------------

function Sync:Receive(prefix, message, where, sender)
    if plain(prefix) ~= PREFIX then return end
    message = plain(message)
    self:Log("got ", tostring(plain(where)), tostring(plain(sender)), message or "(hidden)")
    if not message or not self.active then return end

    local version, kind, list, id, shards, stone, left =
        message:match("^(%d+)(%u)|([^|]*)|([^,|]+),(%d+),([01]),(%d*)$")
    if version ~= VERSION or not KINDS[kind] then return self:Log("  not understood") end
    local ids, shared = readIDs()
    local from, model, now = whoIs(id, ids, shared), ns.model, time()
    if from and model.roster[from].isSelf then return self:Log("  my own") end
    left = tonumber(left)
    if not from or not model:HearWarlock(from, tonumber(shards), stone == "1", left and now + left, now) then
        return self:Log("  not from a warlock in this group")
    end

    local known = kind == "H" and (self.askers[from] or {}) or {}
    for who, code, age in list:gmatch("([^:,]+):([012]):(%d+)") do
        local guid = whoIs(who, ids, shared)
        if guid then
            local fact = {guid = guid, code = tonumber(code), since = now - tonumber(age)}
            known[guid] = fact
            if model:Hear(fact) then
                self:Log("  " .. model.roster[guid].name .. " is now " .. model:Status(guid))
            end
        else
            self:Log("  unknown player " .. who)
        end
    end
    if kind == "H" then self.askers[from], self.askedAt = known, self.askedAt or GetTime() end
    ns.Refresh()
end

function Sync:StatusLines()
    local others, own = 0, readOwn()
    for _ in pairs(ns.model.warlocks) do others = others + 1 end
    local left = own and secondsLeft(own.readyAt)
    return {
        ("Sync: %s, other copies heard: %d"):format(not ns.db.options.sync and "off"
            or self.active and "running" or "waiting for another warlock", others),
        "Addon messages: " .. (self:IsBlocked() and "blocked by the game right now" or "allowed"),
        "Your player ID: " .. tostring(ownGUID()),
        "Soulstone: " .. (left and (left == 0 and "ready" or left .. " seconds left") or "can't be read"),
        "Debug log: " .. (ns.db.debug and "on, " .. #ns.db.log .. " lines" or "off"),
    }
end
