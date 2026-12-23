-- Every rule in CookieLock. This file makes no game calls: the time and
-- everything read from the game are passed in, so the tests run without WoW.
local _, ns = ...

local Model = {}
Model.__index = Model
ns.Model = Model

-- Conjured healthstones vanish, and memories go stale, after this long offline.
local FORGET_SECONDS = 15 * 60

-- One use can be reported more than once, but the cooldown is far longer.
local SAME_CAST_SECONDS = 5
-- How far the clock of a cast and that of a meter session may be apart.
local CLOCK_SLACK = 2

local HAVE_ONE = {has = true, assumed = true}
local URGENCY = {green = 0, yellow = 1, red = 2}

Model.defaults = {
    colorBy = "role",           -- role, share
    tankColor = "red",          -- red, yellow, green
    healerColor = "red",
    damageColor = "yellow",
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
        armed = false,          -- true once Everyone has one was pressed
        players = {},           -- guid -> status record
        list = {},              -- the current group, in order
        roster = {},            -- guid -> entry in list
        sessions = {},          -- damage meter sessions already seen
        casts = {},             -- guid -> uses seen that the meter hasn't reported
        lastCast = {},          -- guid -> the latest use seen
        report = {},            -- guid -> cookies used and died with; never saved
        names = {},             -- guid -> name, for the report; never saved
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
        self.players, self.armed = {}, false
    end

    local roster = {}
    for _, member in ipairs(members) do
        roster[member.guid] = member
        self.names[member.guid] = member.name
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
local function setStatus(record, status, now, settled)
    record.status, record.since, record.settled = status, now, settled or nil
end

function Model:SetStatus(guid, status, now)
    local member, record = self.roster[guid], self.players[guid]
    if not member or member.isSelf then return end
    setStatus(record, status, now, true)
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
    self.armed = true
    for _, member in ipairs(self.list) do
        if not member.isSelf then
            local record = self.players[member.guid]
            setStatus(record, record.status == "has" and "has" or "assumed", now, true)
        end
    end
end

function Model:Clear(now)
    self.armed = false
    for _, member in ipairs(self.list) do
        if not member.isSelf then setStatus(self.players[member.guid], "unsure", now, true) end
    end
end

function Model:SetIgnored(guid, ignore)
    if ignore then
        local member = self.roster[guid]
        self.ignored[guid] = member and member.name or true
    else
        self.ignored[guid] = nil
    end
end

-- offer: how many healthstones and how many other items you put in.
-- result: "completed", or "refused" because they already carry one.
-- settled: neither of you was in combat, so any use in the pull being read
-- came before this trade.
function Model:Trade(guid, offer, result, now, settled)
    if not self.roster[guid] or offer.stones == 0 then return false end
    if result == "refused" and offer.others > 0 then return false end
    setStatus(self.players[guid], "has", now, settled)
    if result == "completed" and self.options.ignoredTrade == "stop" then
        self:SetIgnored(guid, false)
    end
    return true
end

----------------------------------------------------------------
-- What the damage meter says
----------------------------------------------------------------

function Model:PullStarted(now)
    if self.pull and not self.pull.stop then return end
    self.pull = {start = now}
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
        if not pull.stop then
            for _, other in pairs(self.sessions) do
                if not other.stop then other.stop, start = now, now end
            end
        end
    end
    local session = {start = start, stop = pull and pull.stop, uses = {}, died = {}}
    self.sessions[id] = session
    return session
end

-- Sessions from before CookieLock was watching. What they already hold is
-- old news, so the first read only takes note of it.
function Model:SkipSessions(ids, now)
    for _, id in ipairs(ids) do self:SessionSeen(id, now).old = true end
end

function Model:KeepSessions(ids)
    local keep = {}
    for _, id in ipairs(ids) do keep[id] = true end
    for id in pairs(self.sessions) do
        if not keep[id] then self.sessions[id] = nil end
    end
end

function Model:ForgetSessions()
    self.sessions = {}
end

function Model:Tally(guid)
    local tally = self.report[guid]
    if not tally then
        tally = {used = 0, died = 0}
        self.report[guid] = tally
    end
    return tally
end

-- Someone was seen using a cookie, at exactly this moment. Better than the
-- meter, which only says that it happened somewhere in a pull.
function Model:CastSeen(guid, now)
    local record, member = self.players[guid], self.roster[guid]
    if not record or not member then return false end
    local casts = self.casts[guid] or {}
    self.casts[guid] = casts
    if self.lastCast[guid] and now - self.lastCast[guid] < SAME_CAST_SECONDS then return false end
    self.lastCast[guid] = now
    casts[#casts + 1] = now
    local tally = self:Tally(guid)
    tally.used = tally.used + 1
    if not member.isSelf then setStatus(record, "needs", now) end
    return true
end

-- True when a use the meter reports was already seen as a cast.
function Model:AlreadySeen(guid, from, to)
    local casts = self.casts[guid] or {}
    for index, at in ipairs(casts) do
        if at >= from - CLOCK_SLACK and at <= to + CLOCK_SLACK then
            table.remove(casts, index)
            return true
        end
    end
    return false
end

-- uses: guid -> healing from healthstones in this session so far.
-- deaths: guid -> true for everyone who died in it.
-- Safe to call again with the same session: only what is new counts.
function Model:ReadSession(id, uses, deaths, now)
    local session = self:SessionSeen(id, now)
    -- Anything new happened between these two moments.
    local from = session.read or session.start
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
            if record and not self:AlreadySeen(guid, from, to) then
                local tally = self:Tally(guid)
                tally.used = tally.used + 1
                if not (member and member.isSelf) then
                    if record.since <= from then
                        record.status = "needs"
                    elseif record.since <= to and not record.settled then
                        record.status = "unsure"
                    end
                end
            end
        end
    end
    session.read, session.old = now, nil
end

----------------------------------------------------------------
-- What to show
----------------------------------------------------------------

function Model:Status(guid)
    if self.ignored[guid] then return "ignored" end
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
        }
    end
    table.sort(groups, function(a, b) return a.number < b.number end)
    return groups
end

function Model:RoleColor(role)
    if role == "TANK" then return self.options.tankColor end
    if role == "HEALER" then return self.options.healerColor end
    return self.options.damageColor
end

-- color: green, yellow or red. Gray while someone is Not sure, unless you
-- pressed Everyone has one: green would be a guess.
function Model:Summary()
    local names, color, counted, unsure = {}, "green", 0, false
    for _, member in ipairs(self.list) do
        local status = self:Status(member.guid)
        if status ~= "ignored" then counted = counted + 1 end
        if status == "unsure" then unsure = true end
        if status == "needs" then
            names[#names + 1] = member.isSelf and "You" or member.name
            local roleColor = self:RoleColor(member.role)
            if URGENCY[roleColor] > URGENCY[color] then color = roleColor end
        end
    end
    if self.options.colorBy == "share" then
        color = #names == 0 and "green" or #names * 3 <= counted and "yellow" or "red"
    end
    if unsure and not self.armed then color = "gray" end
    return {count = #names, names = names, color = color}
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
        if not self.ignored[guid] then
            rows[#rows + 1] = {name = self.names[guid] or "Unknown", used = tally.used, died = tally.died}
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
        savedAt = now, armed = self.armed, players = self.players,
        lastGroup = self.lastGroup, sessions = self.sessions, pull = self.pull,
        casts = self.casts,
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
    self.players, self.lastGroup, self.armed = saved.players, saved.lastGroup, saved.armed
    self:SetRoster(self.list, now)
    return true
end

-- After a reload the meter still holds the sessions read before it.
function Model:RestoreSessions(saved)
    self.sessions, self.pull, self.casts = saved.sessions or {}, saved.pull, saved.casts or {}
end
