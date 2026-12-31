-- Every rule in CookieLock. This file makes no game calls: the time and
-- everything read from the game are passed in, so the tests run without WoW.
local _, ns = ...

local Model = {}
Model.__index = Model
ns.Model = Model

-- Conjured healthstones vanish, and memories go stale, after this long offline.
local FORGET_SECONDS = 15 * 60

local HAVE_ONE = {has = true, assumed = true}
local URGENCY = {green = 0, yellow = 1, red = 2}

Model.defaults = {
    colorBy = "role",           -- role, share
    tankColor = "red",          -- red, yellow, green
    healerColor = "red",
    damageColor = "yellow",
    trading = true,             -- off: never opens or fills a trade
    fillTrade = true,
    groupOnly = true,
    ignoreWarlocks = true,
    sync = true,
    ignoredTrade = "stop",      -- stop, keep
    readyCheck = "red",         -- off, red, yellow, anyone
    afterPull = "last",         -- last, window
    stoneClick = "window",      -- window, trade
    stones = true,
    stoneSize = 14,
    stoneCorner = "BOTTOMRIGHT",
    hideInCombat = true,
    scale = 100,
    locked = false,
}

-- options and ignored are the saved tables themselves, so changes stick.
-- A raider's status is has, assumed, needs or unsure. Ignoring is kept apart,
-- so a raider's real status is still there when you stop ignoring them.
function Model.New(options, ignored)
    return setmetatable({
        options = options,
        ignored = ignored,
        players = {},           -- guid -> status record
        list = {},              -- the current group, in order
        roster = {},            -- guid -> entry in list
        sessions = {},          -- damage meter sessions from the last one read onward
        lastRead = nil,         -- the id of that session
        report = {},            -- guid -> cookies used and died with; never saved
        known = {},             -- guid -> entry, also for those who left; never saved
        warlocks = {},          -- guid -> what another warlock's CookieLock reports; never saved
        news = {},              -- guid -> true for what other warlocks should hear
    }, Model)
end

local function isStale(since, now)
    return since ~= nil and now - since >= FORGET_SECONDS
end

----------------------------------------------------------------
-- Who is in the group
----------------------------------------------------------------

-- Same group: at least half of the smaller of the two groups is in both.
local function sameGroup(shared, before, after)
    return shared * 2 >= math.min(before, after)
end

-- members: {guid, name, class, role, group, online, isSelf} in raid order.
function Model:SetRoster(members, now)
    local before, after, shared = 0, 0, 0
    for _ in pairs(self.lastGroup or {}) do before = before + 1 end
    for _, member in ipairs(members) do
        if not member.isSelf then
            after = after + 1
            local record = self.players[member.guid]
            if self.lastGroup and self.lastGroup[member.guid] and record
                and not isStale(record.leftAt, now) then
                shared = shared + 1
            end
        end
    end
    if before > 0 and after > 0 and not sameGroup(shared, before, after) then
        self.players = {}
    end

    local roster = {}
    for _, member in ipairs(members) do
        roster[member.guid] = member
        self.known[member.guid] = member
        local record = self.players[member.guid]
        if not record or isStale(record.leftAt, now) then
            record = {status = "unsure", since = 0}
            self.players[member.guid] = record
        end
        record.leftAt = nil
        if isStale(record.offlineSince, now) and HAVE_ONE[record.status] then
            record.status, record.since = "unsure", now
        end
        if member.online == false then
            record.offlineSince = record.offlineSince or now
        else
            record.offlineSince = nil
        end
    end
    for guid, record in pairs(self.players) do
        if not roster[guid] then
            record.leftAt = record.leftAt or now
            if isStale(record.leftAt, now) then self.players[guid] = nil end
        end
    end

    for guid in pairs(self.warlocks) do
        if not roster[guid] or roster[guid].online == false then self.warlocks[guid] = nil end
    end

    self.list, self.roster = members, roster
    if after > 0 then
        self.lastGroup = {}
        for _, member in ipairs(members) do
            if not member.isSelf then self.lastGroup[member.guid] = true end
        end
    end
end

----------------------------------------------------------------
-- What you do
----------------------------------------------------------------

-- settled: nothing used in the pull being read can have come after this.
-- proof: when this was last really known, if that is older. For other warlocks.
local function setStatus(record, status, now, settled, proof)
    record.status, record.since, record.settled, record.proof = status, now, settled or nil, proof
end

function Model:SetStatus(guid, status, now)
    local member, record = self.roster[guid], self.players[guid]
    if not member or member.isSelf then return end
    setStatus(record, status, now, true)
    self.news[guid] = status == "has" or nil
end

-- Your own row comes from your bags.
function Model:SetOwnCount(count, now)
    for _, member in ipairs(self.list) do
        if member.isSelf then
            local record = self.players[member.guid]
            local status = count > 0 and "has" or "needs"
            if record.status ~= status then setStatus(record, status, now) end
        end
    end
end

function Model:EveryoneHasOne(now)
    for _, member in ipairs(self.list) do
        if not member.isSelf and not self.warlocks[member.guid] then
            local record = self.players[member.guid]
            if record.status == "has" then
                setStatus(record, "has", now, true, record.proof or record.since)
            else
                setStatus(record, "assumed", now, true)
                self.news[member.guid] = true
            end
        end
    end
end

function Model:Clear(now)
    for _, member in ipairs(self.list) do
        if not member.isSelf and not self.warlocks[member.guid] then
            setStatus(self.players[member.guid], "unsure", now, true)
        end
    end
end

-- Other warlocks make their own, so they start out ignored. There is a setting
-- for that. One whose CookieLock reports to yours is shown instead.
local function otherWarlock(member)
    return member ~= nil and member.class == "WARLOCK" and not member.isSelf
end

-- ignored holds only your own choices: a name when you ignored someone, and
-- false for a warlock you stopped ignoring.
function Model:IsIgnored(guid)
    local choice = self.ignored[guid]
    if choice == nil then
        return self.options.ignoreWarlocks and not self.warlocks[guid] and otherWarlock(self.known[guid])
    end
    return choice ~= false
end

function Model:SetIgnored(guid, ignore)
    if self:IsIgnored(guid) == ignore then return end
    local member = self.roster[guid]
    self.ignored[guid] = nil
    if self:IsIgnored(guid) == ignore then return end
    self.ignored[guid] = ignore and (member and member.name or true)
end

function Model:FillsTrades()
    return self.options.trading and self.options.fillTrade
end

-- A trade with this player has opened. "give" puts a healthstone in, any other
-- answer is why not, and nil leaves the trade alone without a word.
-- clicked: you opened it by clicking their name.
function Model:TradeWith(guid, clicked)
    if not self:FillsTrades() then return nil end
    if not self.roster[guid] then return not self.options.groupOnly and "give" or nil end
    local status = self:Status(guid)
    if status == "needs" and self:MakesOwn(guid) and not clicked then return nil end
    return (status == "needs" or status == "unsure") and "give" or status
end

-- offer: how many healthstones and how many other items you put in.
-- result: "completed", or "refused" because they already carry one.
-- settled: neither of you was in combat, so any use in the pull being read
-- came before this trade.
function Model:Trade(guid, offer, result, now, settled)
    if not self.roster[guid] or offer.stones == 0 then return false end
    if result == "refused" and offer.others > 0 then return false end
    setStatus(self.players[guid], "has", now, settled)
    -- In a fight they may have used it already.
    self.news[guid] = settled or nil
    if result == "completed" and self.options.ignoredTrade == "stop" then
        self:SetIgnored(guid, false)
    end
    return true
end

----------------------------------------------------------------
-- What the damage meter says
----------------------------------------------------------------

-- again: when you last went into combat. True when the pull was still going,
-- because someone else had not left combat yet.
function Model:PullStarted(now)
    if self.pull and not self.pull.stop then
        self.pull.again = now
        return true
    end
    self.pull = {start = now, again = now}
end

function Model:PullEnded(now)
    if not self.pull or self.pull.stop then return end
    self.pull.stop = now
    for _, session in pairs(self.sessions) do session.stop = session.stop or now end
end

-- The first sight of a session tells us when it can have started.
function Model:SessionSeen(id, now)
    if self.sessions[id] then return self.sessions[id] end
    local pull, start = self.pull, now
    if pull then
        start = pull.start
        local again = not pull.stop and pull.again
        if again and again > start then
            for _, other in pairs(self.sessions) do
                if not other.stop then other.stop, start = again, again end
            end
        end
    end
    local session = {start = start, stop = pull and pull.stop, uses = {}, died = {}}
    self.sessions[id] = session
    return session
end

-- Sessions up to this one are from before CookieLock was watching. What they
-- already hold is old news, so the first read only takes note of it.
function Model:SkipSessions(id, now)
    self:SessionSeen(id, now).old = true
    self.lastRead = id
end

function Model:ForgetSessions()
    self.sessions, self.lastRead = {}, nil
end

function Model:Tally(guid)
    local tally = self.report[guid]
    if not tally then
        tally = {used = 0, died = 0}
        self.report[guid] = tally
    end
    return tally
end

-- uses: guid -> healing from healthstones in this session so far.
-- deaths: guid -> true for everyone who died in it.
-- Safe to call again with the same session: only what is new counts.
function Model:ReadSession(id, uses, deaths, now)
    local session = self:SessionSeen(id, now)
    local pull = self.pull or {start = 0}
    local again = pull.again or pull.start
    -- Anything new happened between these two moments.
    local from = session.read and math.max(session.read, pull.start) or session.start
    local to = session.read and now or session.stop or now

    local used = {}
    for guid, amount in pairs(uses) do
        local before = session.uses[guid]
        if not before or amount > before then
            session.uses[guid] = amount
            used[guid] = true
        end
    end

    for guid in pairs(deaths) do
        local record = self.players[guid]
        if not session.died[guid] then
            session.died[guid] = true
            if not session.old and record and not session.uses[guid]
                and HAVE_ONE[record.status] and record.since <= from then
                local tally = self:Tally(guid)
                tally.died = tally.died + 1
            end
        end
    end

    if not session.old then
        for guid in pairs(used) do
            local record, member = self.players[guid], self.roster[guid]
            if record then
                local tally = self:Tally(guid)
                tally.used = tally.used + 1
                if not (member and member.isSelf) then
                    if record.since <= from then
                        -- When it was used is hidden, so date it to the start. A
                        -- stone handed out right after the pull is then newer.
                        setStatus(record, "needs", from)
                    elseif record.since <= to
                        and (not record.settled or record.since < again and again < to) then
                        record.status = "unsure"
                    end
                end
            end
        end
    end
    session.read, session.old = now, nil

    -- Only the last session can still grow, so the older ones can go.
    self.lastRead = id
    for other in pairs(self.sessions) do
        if other < id then self.sessions[other] = nil end
    end
end

----------------------------------------------------------------
-- What other warlocks' copies know
----------------------------------------------------------------

local CODES = {needs = 0, assumed = 1, has = 2}
local STATUS = {[0] = "needs", "assumed", "has"}

-- What you know: guid, code and since when. only: a set of guids to pick from.
function Model:Facts(only)
    local facts = {}
    for _, member in ipairs(self.list) do
        local guid = member.guid
        local record, code = self.players[guid], CODES[self:Status(guid)]
        if code and not member.isSelf and not self.warlocks[guid] and (not only or only[guid]) then
            facts[#facts + 1] = {guid = guid, code = code, since = record.proof or record.since}
        end
    end
    return facts
end

-- Would this change the mind of someone who believes theirs?
function Model.IsNews(fact, theirs)
    if not theirs then return true end
    return fact.code == 2 and (theirs.code == 1 or theirs.code == 0 and fact.since > theirs.since)
end

-- Another copy says this. It fills in what you don't know, and only a newer Has
-- one changes what you do know. True when it changed something.
function Model:Hear(fact)
    local member, record = self.roster[fact.guid], self.players[fact.guid]
    if not member or member.isSelf or self.warlocks[fact.guid] then return false end
    local status, since = record.status, fact.since
    if status == "unsure" then
        -- Older news is from before Clear, or before they went offline.
        if since < record.since then return false end
        setStatus(record, STATUS[fact.code], since, true)
        return true
    end
    if fact.code ~= 2 or status == "needs" and since <= record.since then return false end
    local proof = status == "has" and math.max(since, record.proof or record.since) or since
    setStatus(record, "has", math.max(since, record.since), true, proof)
    return status ~= "has"
end

-- What another warlock's copy says about its owner. Nobody knows better.
function Model:HearWarlock(guid, shards, stone, readyAt, now)
    if not otherWarlock(self.roster[guid]) then return false end
    self.warlocks[guid] = {shards = shards, readyAt = readyAt}
    setStatus(self.players[guid], stone and "has" or "needs", now, true)
    return true
end

function Model:ForgetWarlocks()
    self.warlocks = {}
end

function Model:HasOtherWarlock()
    for _, member in ipairs(self.list) do
        if otherWarlock(member) and member.online ~= false then return true end
    end
    return false
end

-- They have the shards to make their own healthstone.
function Model:MakesOwn(guid)
    local report = self.warlocks[guid]
    return report ~= nil and report.shards > 0
end

----------------------------------------------------------------
-- What to show
----------------------------------------------------------------

function Model:Status(guid)
    if self:IsIgnored(guid) then return "ignored" end
    return self.players[guid].status
end

local function firstName(name)
    return name:match("^(%S+)") or name
end

-- One list of rows per raid group, in raid order.
function Model:Groups()
    local seen = {}
    for _, member in ipairs(self.list) do
        local short = firstName(member.name)
        seen[short] = (seen[short] or 0) + 1
    end
    local groups, byNumber = {}, {}
    for _, member in ipairs(self.list) do
        local number = member.group or 1
        if not byNumber[number] then
            byNumber[number] = {number = number}
            groups[#groups + 1] = byNumber[number]
        end
        local rows, short = byNumber[number], firstName(member.name)
        rows[#rows + 1] = {
            guid = member.guid, name = member.name, class = member.class, role = member.role,
            online = member.online ~= false, isSelf = member.isSelf,
            label = member.isSelf and "You" or seen[short] > 1 and member.name or short,
            status = self:Status(member.guid),
            report = not self:IsIgnored(member.guid) and self.warlocks[member.guid] or nil,
        }
    end
    table.sort(groups, function(a, b) return a.number < b.number end)
    return groups
end

-- They need one, and it has to come from you.
function Model:NeedsYours(guid)
    return self:Status(guid) == "needs" and not self:MakesOwn(guid)
end

function Model:SomeoneNeedsOne()
    for _, member in ipairs(self.list) do
        if self:NeedsYours(member.guid) then return true end
    end
    return false
end

function Model:RoleColor(role)
    if role == "TANK" then return self.options.tankColor end
    if role == "HEALER" then return self.options.healerColor end
    return self.options.damageColor
end

-- color: red or yellow when someone is known to need one. Otherwise gray while
-- anyone is Not sure, and green once everyone has one.
function Model:Summary()
    local names, color, counted, unsure = {}, "green", 0, 0
    for _, member in ipairs(self.list) do
        local status = self:Status(member.guid)
        if status ~= "ignored" then counted = counted + 1 end
        if status == "unsure" then unsure = unsure + 1 end
        if self:NeedsYours(member.guid) then
            names[#names + 1] = member.isSelf and "You" or member.name
            local roleColor = self:RoleColor(member.role)
            if URGENCY[roleColor] > URGENCY[color] then color = roleColor end
        end
    end
    if self.options.colorBy == "share" then
        color = #names == 0 and "green" or #names * 3 <= counted and "yellow" or "red"
    end
    if color == "green" and unsure > 0 then color = "gray" end
    return {count = #names, names = names, color = color, unsure = unsure}
end

function Model:OpensOnReadyCheck()
    local summary, when = self:Summary(), self.options.readyCheck
    if when == "anyone" then return summary.count > 0 end
    if when == "yellow" then return summary.color == "yellow" or summary.color == "red" end
    return when == "red" and summary.color == "red"
end

function Model:Report()
    local rows, used, died = {}, 0, 0
    for guid, tally in pairs(self.report) do
        if not self:IsIgnored(guid) then
            local member = self.known[guid]
            rows[#rows + 1] = {name = member and member.name or "Unknown", used = tally.used, died = tally.died}
            used, died = used + tally.used, died + tally.died
        end
    end
    table.sort(rows, function(a, b)
        if a.used ~= b.used then return a.used > b.used end
        if a.died ~= b.died then return a.died > b.died end
        return a.name < b.name
    end)
    return {rows = rows, used = used, died = died}
end

----------------------------------------------------------------
-- Reloads and disconnects
----------------------------------------------------------------

-- Everything needed to carry on later. The report is left out on purpose.
function Model:Save(now)
    return {
        savedAt = now, players = self.players,
        lastGroup = self.lastGroup, sessions = self.sessions, pull = self.pull,
        lastRead = self.lastRead,
    }
end

-- loginAt: when you came back. The group list can arrive a little later.
-- Returns true when this is the group the saved statuses belong to.
function Model:Restore(saved, loginAt, now)
    if not saved.lastGroup or not saved.players or isStale(saved.savedAt, loginAt) then return false end
    local before, after, shared = 0, 0, 0
    for _ in pairs(saved.lastGroup) do before = before + 1 end
    for _, member in ipairs(self.list) do
        if not member.isSelf then
            after = after + 1
            if saved.lastGroup[member.guid] then shared = shared + 1 end
        end
    end
    if before == 0 or after == 0 or not sameGroup(shared, before, after) then return false end
    self.players, self.lastGroup = saved.players, saved.lastGroup
    self:SetRoster(self.list, now)
    return true
end

-- After a reload the meter still holds the sessions read before it.
function Model:RestoreSessions(saved)
    self.sessions, self.lastRead, self.pull = saved.sessions or {}, saved.lastRead, saved.pull
end
