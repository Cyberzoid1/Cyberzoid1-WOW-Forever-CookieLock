-- The rules, on their own. Times are plain seconds.
local T = ...
local test, equal = T.test, T.equal

local Model = T.load("Model.lua", {}).Model
local MINUTES = 60

local RAID = {
    {"me", "Nix Ember", "DAMAGER", 1}, {"tank", "Korva Stone", "TANK", 1},
    {"heal", "Tilly Marsh", "HEALER", 1}, {"dps1", "Dunmore Vale", "DAMAGER", 2},
    {"dps2", "Pesh Alder", "DAMAGER", 2}, {"none", "Maple Reed", nil, 2},
}
local STONE = {stones = 1, others = 0}

local function members(without, offline)
    local list = {}
    for _, raider in ipairs(RAID) do
        if raider[1] ~= without then
            list[#list + 1] = {
                guid = raider[1], name = raider[2], role = raider[3], group = raider[4],
                online = raider[1] ~= offline, isSelf = raider[1] == "me",
            }
        end
    end
    return list
end

local function newModel(options)
    local all = {}
    for key, value in pairs(Model.defaults) do all[key] = value end
    for key, value in pairs(options or {}) do all[key] = value end
    local model = Model.New(all, {})
    model:SetRoster(members(), 0)
    model:SetOwnCount(1, 0)
    return model
end

-- A raid that was set to assumed at 10 seconds.
local function startedModel(options)
    local model = newModel(options)
    model:EveryoneHasOne(10)
    return model
end

-- One whole pull, read two seconds after it ends.
local function pull(model, id, start, stop, uses, deaths)
    model:PullStarted(start)
    model:SessionSeen(id, start)
    model:PullEnded(stop)
    model:ReadSession(id, uses or {}, deaths or {}, stop + 2)
end

----------------------------------------------------------------
T.area = "Trades"

test("a completed trade gives them one", function()
    local model = newModel()
    model:Trade("tank", STONE, "completed", 5)
    equal(model:Status("tank"), "has")
end)

test("a refused stone means they already have one", function()
    local model = newModel()
    model:Trade("tank", STONE, "refused", 5)
    equal(model:Status("tank"), "has")
end)

test("a refusal with other items offered changes nothing", function()
    local model = newModel()
    model:Trade("tank", {stones = 1, others = 1}, "refused", 5)
    equal(model:Status("tank"), "unsure")
end)

test("a completed trade still counts with other items in it", function()
    local model = newModel()
    model:Trade("tank", {stones = 1, others = 2}, "completed", 5)
    equal(model:Status("tank"), "has")
end)

test("a trade without a healthstone changes nothing", function()
    local model = newModel()
    model:Trade("tank", {stones = 0, others = 1}, "completed", 5)
    equal(model:Status("tank"), "unsure")
end)

test("trading a stranger is ignored", function()
    equal(newModel():Trade("stranger", STONE, "completed", 5), false)
end)

----------------------------------------------------------------
T.area = "Uses"

test("a use turns them red, even without a trade", function()
    local model = startedModel()
    pull(model, 1, 100, 160, {tank = 900})
    equal(model:Status("tank"), "needs")
    equal(model:Status("heal"), "assumed")
end)

test("reading the same pull again counts nothing new", function()
    local model = startedModel()
    pull(model, 1, 100, 160, {tank = 900})
    model:Trade("tank", STONE, "completed", 170)
    model:ReadSession(1, {tank = 900}, {}, 180)
    equal(model:Status("tank"), "has")
    equal(model:Report().used, 1)
end)

test("a pull that ended before the trade never cancels the new cookie", function()
    local model = startedModel()
    model:PullStarted(100)
    model:SessionSeen(1, 100)
    model:PullEnded(160)
    model:Trade("tank", STONE, "completed", 165)
    model:ReadSession(1, {tank = 900}, {}, 170)
    equal(model:Status("tank"), "has")
end)

test("a cookie eaten between pulls is noticed when the session grows", function()
    local model = startedModel()
    pull(model, 1, 100, 160, {tank = 900})
    model:Trade("tank", STONE, "completed", 170)
    model:ReadSession(1, {tank = 1800}, {}, 200)
    equal(model:Status("tank"), "unsure", "traded and used between two reads")
    model:SetStatus("tank", "has", 210)
    model:ReadSession(1, {tank = 1800}, {}, 220)
    model:ReadSession(1, {tank = 2700}, {}, 230)
    equal(model:Status("tank"), "needs")
end)

test("a new pull that carries on in the same session", function()
    local model = startedModel()
    pull(model, 1, 100, 160, {tank = 900})
    model:Trade("tank", STONE, "completed", 170, true)
    model:PullStarted(200)
    model:PullEnded(260)
    model:ReadSession(1, {tank = 1800}, {}, 262)
    equal(model:Status("tank"), "needs")
end)

test("one long pull in one session, with a trade in a quiet moment", function()
    local model = startedModel()
    model:PullStarted(100)
    model:SessionSeen(1, 100)
    model:Trade("tank", STONE, "completed", 150, true)
    model:PullStarted(160)
    model:PullEnded(200)
    model:ReadSession(1, {tank = 900}, {}, 202)
    equal(model:Status("tank"), "unsure", "before or after the trade")
end)

test("a use healing for nothing still counts", function()
    local model = startedModel()
    pull(model, 1, 100, 160, {tank = 0})
    equal(model:Status("tank"), "needs")
end)

test("two pulls read together keep their own times", function()
    local model = startedModel()
    model:PullStarted(100)
    model:SessionSeen(1, 100)
    model:PullEnded(160)
    model:Trade("tank", STONE, "completed", 170)
    model:PullStarted(200)
    model:SessionSeen(2, 200)
    model:PullEnded(260)
    model:ReadSession(1, {tank = 900}, {}, 262)
    equal(model:Status("tank"), "has", "after the old pull")
    model:ReadSession(2, {tank = 900}, {}, 262)
    equal(model:Status("tank"), "needs", "after the new pull")
end)

test("only the last session is kept, however long the raid", function()
    local model = startedModel()
    for id = 1, 50 do pull(model, id, id * 100, id * 100 + 60, {tank = 900}) end
    local kept = 0
    for _ in pairs(model.sessions) do kept = kept + 1 end
    equal(kept, 1)
    equal(model:Report().used, 50)
end)

test("sessions from before CookieLock started are skipped", function()
    local model = startedModel()
    model:SkipSessions(1, 20)
    model:ReadSession(1, {tank = 900}, {tank = true}, 22)
    equal(model:Status("tank"), "assumed")
    equal(#model:Report().rows, 0)
    model:ReadSession(1, {tank = 1800}, {}, 40)
    equal(model:Status("tank"), "needs", "a later use in it")
end)

test("your own row follows your bags, not the meter", function()
    local model = startedModel()
    pull(model, 1, 100, 160, {me = 900})
    equal(model:Status("me"), "has")
    model:SetOwnCount(0, 170)
    equal(model:Status("me"), "needs")
end)

----------------------------------------------------------------
T.area = "Unclear cases"

test("traded and used in the same pull", function()
    local model = startedModel()
    model:PullStarted(100)
    model:SessionSeen(1, 100)
    model:Trade("tank", STONE, "completed", 130)
    model:PullEnded(160)
    model:ReadSession(1, {tank = 900}, {}, 162)
    equal(model:Status("tank"), "unsure")
end)

test("a trade with both of you out of combat comes after the use", function()
    local model = startedModel()
    model:PullStarted(100)
    model:SessionSeen(1, 100)
    model:Trade("tank", STONE, "completed", 155, true)
    model:PullEnded(160)
    model:ReadSession(1, {tank = 900}, {}, 162)
    equal(model:Status("tank"), "has")
end)

test("joining late", function()
    local model = newModel()
    model:SetRoster(members("dps2"), 0)
    model:EveryoneHasOne(10)
    model:SetRoster(members(), 20 * MINUTES)
    equal(model:Status("dps2"), "unsure")
    equal(model:Status("dps1"), "assumed")
end)

test("leaving and coming back within 15 minutes changes nothing", function()
    local model = startedModel()
    model:SetRoster(members("tank"), 100)
    model:SetRoster(members(), 100 + 14 * MINUTES)
    equal(model:Status("tank"), "assumed")
end)

test("15 minutes offline", function()
    local model = startedModel()
    model:SetRoster(members(nil, "tank"), 100)
    model:SetRoster(members(), 100 + 14 * MINUTES)
    equal(model:Status("tank"), "assumed", "after 14 minutes")
    model:SetRoster(members(nil, "tank"), 2000)
    model:SetRoster(members(), 2000 + 15 * MINUTES)
    equal(model:Status("tank"), "unsure", "after 15 minutes")
end)

test("someone who needed one before going offline still needs one", function()
    local model = startedModel()
    model:SetStatus("tank", "needs", 50)
    model:SetRoster(members(nil, "tank"), 100)
    model:SetRoster(members(), 100 + 20 * MINUTES)
    equal(model:Status("tank"), "needs")
end)

----------------------------------------------------------------
T.area = "Buttons"

test("Everyone has one covers everyone but you, and keeps ignores", function()
    local model = newModel()
    model:SetOwnCount(0, 5)
    model:SetStatus("tank", "needs", 5)
    model:SetStatus("heal", "has", 5)
    model:SetIgnored("dps1", true)
    model:EveryoneHasOne(10)
    equal(model:Status("tank"), "assumed")
    equal(model:Status("heal"), "has", "someone you saw take one")
    equal(model:Status("dps1"), "ignored")
    equal(model:Status("me"), "needs")
end)

test("Clear makes everyone Not sure, and keeps ignores", function()
    local model = startedModel()
    model:SetStatus("tank", "needs", 20)
    model:SetIgnored("dps1", true)
    model:Clear(30)
    equal(model:Status("tank"), "unsure")
    equal(model:Status("heal"), "unsure")
    equal(model:Status("dps1"), "ignored")
    equal(model:Status("me"), "has")
    equal(model:Summary().color, "gray")
end)

test("right-click can set every status but your own", function()
    local model = newModel()
    for _, status in ipairs({"has", "needs", "unsure"}) do
        model:SetStatus("tank", status, 5)
        equal(model:Status("tank"), status)
    end
    model:SetStatus("me", "needs", 5)
    equal(model:Status("me"), "has")
end)

----------------------------------------------------------------
T.area = "Ignoring"

test("ignored raiders never count", function()
    local model = startedModel()
    model:SetIgnored("tank", true)
    pull(model, 1, 100, 160, {tank = 900})
    equal(model:Summary().count, 0)
    equal(model:Summary().color, "green")
end)

test("taking a cookie ends it", function()
    local model = startedModel()
    model:SetIgnored("tank", true)
    model:Trade("tank", STONE, "completed", 20)
    equal(model:Status("tank"), "has")
end)

test("unless the setting says to keep ignoring", function()
    local model = startedModel({ignoredTrade = "keep"})
    model:SetIgnored("tank", true)
    model:Trade("tank", STONE, "completed", 20)
    equal(model:Status("tank"), "ignored")
    model:SetIgnored("tank", false)
    equal(model:Status("tank"), "has", "the status underneath")
end)

test("a refused stone doesn't end it", function()
    local model = startedModel()
    model:SetIgnored("tank", true)
    model:Trade("tank", STONE, "refused", 20)
    equal(model:Status("tank"), "ignored")
end)

test("other warlocks start out ignored, until you say otherwise", function()
    local model = newModel()
    local list = members()
    list[1].class, list[4].class = "WARLOCK", "WARLOCK"
    model:SetRoster(list, 1)
    equal(model:Status("me"), "has", "not you")
    equal(model:Status("dps1"), "ignored")
    equal(model:TradeWith("dps1"), "ignored")
    equal(next(model.ignored), nil, "nothing to save")

    model:SetIgnored("dps1", false)
    equal(model:Status("dps1"), "unsure")
    local later = Model.New(model.options, model.ignored)
    later:SetRoster(list, 1)
    equal(later:Status("dps1"), "unsure", "it sticks")

    later:SetIgnored("dps1", true)
    equal(later:Status("dps1"), "ignored")
    equal(next(later.ignored), nil, "back to how they start out")
end)

test("an ignored warlock stays out of the report after leaving", function()
    local model = newModel()
    local list = members()
    list[4].class = "WARLOCK"
    model:SetRoster(list, 1)
    model:Tally("dps1").used = 1
    equal(#model:Report().rows, 0)
    table.remove(list, 4)
    model:SetRoster(list, 2)
    equal(#model:Report().rows, 0)
end)

test("unless the setting for warlocks is off", function()
    local model = newModel({ignoreWarlocks = false})
    local list = members()
    list[4].class = "WARLOCK"
    model:SetRoster(list, 1)
    equal(model:Status("dps1"), "unsure")
    model:SetIgnored("dps1", true)
    equal(model:Status("dps1"), "ignored", "one you ignored yourself")
    model:SetIgnored("dps1", false)
    equal(model:Status("dps1"), "unsure")
end)

test("handing a warlock a cookie yourself ends it too", function()
    local model = newModel()
    local list = members()
    list[4].class = "WARLOCK"
    model:SetRoster(list, 1)
    model:Trade("dps1", STONE, "completed", 20)
    equal(model:Status("dps1"), "has")
end)

----------------------------------------------------------------
T.area = "Mini icon"

local function summaryWith(options, needy)
    local model = startedModel(options)
    for _, guid in ipairs(needy) do model:SetStatus(guid, "needs", 20) end
    return model:Summary()
end

test("green without the button once everyone is known to have one", function()
    local model = newModel()
    for _, guid in ipairs({"tank", "heal", "dps1", "dps2"}) do
        model:Trade(guid, STONE, "completed", 5)
    end
    equal(model:Summary().color, "gray", "one raider is still Not sure")
    model:SetIgnored("none", true)
    equal(model:Summary().color, "green", "ignoring the last one")
    model:SetIgnored("none", false)
    model:Trade("none", STONE, "refused", 6)
    equal(model:Summary().color, "green", "everyone has one")
    model:SetStatus("dps1", "needs", 7)
    equal(model:Summary().color, "yellow", "someone used theirs")
end)

test("gray when nobody is known to need one, but some are Not sure", function()
    local model = newModel()
    model:Trade("tank", STONE, "completed", 5)
    model:Trade("heal", STONE, "completed", 5)
    equal(model:Summary().color, "gray", "tank and healer have one, damage unknown")
    equal(model:Summary().unsure, 3)
    model:EveryoneHasOne(6)
    equal(model:Summary().color, "green")
    model:SetStatus("dps1", "unsure", 7)
    equal(model:Summary().color, "gray", "also after Everyone has one")
end)

test("a known need shows, however many are Not sure", function()
    local model = newModel()
    model:SetStatus("dps1", "needs", 5)
    equal(model:Summary().color, "yellow")
    model:SetStatus("tank", "needs", 5)
    equal(model:Summary().color, "red")
    equal(model:OpensOnReadyCheck(), true)
    model.options.tankColor, model.options.damageColor = "green", "green"
    equal(model:Summary().color, "gray", "both roles stay green, the rest are unknown")
    model.options.colorBy = "share"
    equal(model:Summary().color, "yellow", "2 of 6")
end)

test("the most urgent role wins", function()
    equal(summaryWith({}, {}).color, "green")
    equal(summaryWith({}, {"dps1"}).color, "yellow")
    equal(summaryWith({}, {"dps1", "dps2"}).color, "yellow")
    equal(summaryWith({}, {"dps1", "heal"}).color, "red")
    equal(summaryWith({}, {"tank"}).color, "red")
    equal(summaryWith({}, {"dps1", "dps2", "tank"}).count, 3)
end)

test("no role counts as damage", function()
    equal(summaryWith({}, {"none"}).color, "yellow")
end)

test("every color setting is followed for every role", function()
    local settings = {tank = "tankColor", heal = "healerColor", dps1 = "damageColor"}
    for guid, key in pairs(settings) do
        for _, color in ipairs({"red", "yellow", "green"}) do
            local summary = summaryWith({[key] = color}, {guid})
            equal(summary.color, color, guid)
            equal(summary.count, 1, guid .. " count")
        end
    end
end)

test("share of the raid turns red above a third", function()
    local share = {colorBy = "share"}
    equal(summaryWith(share, {}).color, "green")
    equal(summaryWith(share, {"tank", "heal"}).color, "yellow", "2 of 6")
    equal(summaryWith(share, {"tank", "heal", "dps1"}).color, "red", "3 of 6")
end)

test("share of the raid leaves out ignored raiders", function()
    local model = startedModel({colorBy = "share"})
    model:SetIgnored("none", true)
    model:SetStatus("tank", "needs", 20)
    model:SetStatus("heal", "needs", 20)
    equal(model:Summary().color, "red", "2 of 5")
end)

test("a ready check opens the window only when the setting says so", function()
    local function opens(when, needy)
        local model = startedModel({readyCheck = when})
        for _, guid in ipairs(needy) do model:SetStatus(guid, "needs", 20) end
        return model:OpensOnReadyCheck()
    end
    equal(opens("off", {"tank"}), false)
    equal(opens("red", {"tank"}), true)
    equal(opens("red", {"dps1"}), false)
    equal(opens("yellow", {"dps1"}), true)
    equal(opens("yellow", {}), false)
    equal(opens("anyone", {"dps1"}), true)
    equal(opens("anyone", {}), false)
end)

----------------------------------------------------------------
T.area = "Report"

test("uses and deaths with one add up", function()
    local model = startedModel()
    pull(model, 1, 100, 160, {tank = 900}, {dps1 = true})
    pull(model, 2, 200, 260, {}, {dps1 = true, tank = true})
    local report = model:Report()
    equal(report.used, 1)
    equal(report.died, 2, "the tank had none left in the second pull")
    equal(report.rows[1].name, "Korva Stone", "most uses first")
    equal(report.rows[2].name, "Dunmore Vale")
    equal(report.rows[2].died, 2)
end)

test("dying after using it is not dying with one", function()
    local model = startedModel()
    pull(model, 1, 100, 160, {tank = 900}, {tank = true})
    equal(model:Report().died, 0)
end)

test("dying counts once, however often the pull is read", function()
    local model = startedModel()
    pull(model, 1, 100, 160, {}, {tank = true})
    model:ReadSession(1, {}, {tank = true}, 170)
    equal(model:Report().died, 1)
end)

test("your own uses and deaths count too", function()
    local model = startedModel()
    pull(model, 1, 100, 160, {}, {me = true})
    pull(model, 2, 200, 260, {me = 900})
    equal(model:Report().used, 1)
    equal(model:Report().died, 1)
end)

test("ignored raiders are left out", function()
    local model = startedModel()
    pull(model, 1, 100, 160, {tank = 900}, {})
    model:SetIgnored("tank", true)
    equal(#model:Report().rows, 0)
    equal(model:Report().used, 0)
end)

test("none of it reaches saved data", function()
    local model = startedModel()
    pull(model, 1, 100, 160, {tank = 900}, {dps1 = true})
    local saved = model:Save(200)
    equal(saved.report, nil)
    equal(saved.names, nil)
end)

----------------------------------------------------------------
T.area = "Saving"

local function reopened(saved, loginAt)
    local model = newModel()
    return model, model:Restore(saved, loginAt, loginAt + 5)
end

test("status survives a reload in the same raid", function()
    local model = startedModel()
    model:SetStatus("tank", "needs", 50)
    local after, restored = reopened(model:Save(100), 105)
    equal(restored, true)
    equal(after:Status("tank"), "needs")
    equal(after:Status("heal"), "assumed")
    equal(after:Summary().color, "red")
end)

test("it is dropped after 15 minutes", function()
    local after, restored = reopened(startedModel():Save(100), 100 + 15 * MINUTES)
    equal(restored, false)
    equal(after:Status("tank"), "unsure")
end)

test("it is dropped in a different raid", function()
    local saved = startedModel():Save(100)
    saved.lastGroup = {a = true, b = true, c = true, tank = true}
    local after, restored = reopened(saved, 105)
    equal(restored, false)
    equal(after:Status("tank"), "unsure")
end)

test("what you set by hand in a fight stands, whatever the meter says about before", function()
    for _, change in ipairs({"SetStatus", "EveryoneHasOne"}) do
        local model = startedModel()
        model:PullStarted(100)
        model:SessionSeen(1, 100)
        if change == "SetStatus" then model:SetStatus("tank", "has", 150) else model:EveryoneHasOne(150) end
        local expected = model:Status("tank")
        model:PullEnded(200)
        model:ReadSession(1, {tank = 900}, {}, 202)
        equal(model:Status("tank"), expected, change)
    end
end)

test("a new group starts over, a changed group doesn't", function()
    local model = startedModel()
    local function group(...)
        local list = {members()[1]}
        for _, guid in ipairs({...}) do
            list[#list + 1] = {guid = guid, name = guid, group = 1, online = true, isSelf = false}
        end
        return list
    end
    model:SetRoster(group("tank", "heal", "new1"), 20)
    equal(model:Status("tank"), "assumed", "most of them were here before")
    equal(model:Status("new1"), "unsure")
    model:SetRoster(group("tank", "a", "b", "c", "d"), 30)
    equal(model:Status("tank"), "unsure", "one familiar face isn't the same group")
end)

test("someone who left is remembered for 15 minutes", function()
    for _, minutes in ipairs({14, 16}) do
        local model = startedModel()
        model:SetRoster(members("tank"), 100)
        model:SetRoster(members("tank"), 100 + 5 * MINUTES)
        model:SetRoster(members(), 100 + minutes * MINUTES)
        equal(model:Status("tank"), minutes < 15 and "assumed" or "unsure")
    end
end)

test("the report lists the most used first, then who died, then names", function()
    local model = startedModel()
    for guid, tally in pairs({tank = {1, 0}, heal = {2, 0}, dps1 = {1, 2}, dps2 = {1, 0}}) do
        local entry = model:Tally(guid)
        entry.used, entry.died = tally[1], tally[2]
    end
    local names = {}
    for _, row in ipairs(model:Report().rows) do names[#names + 1] = row.name end
    equal(table.concat(names, ", "), "Tilly Marsh, Dunmore Vale, Korva Stone, Pesh Alder")
end)

test("a use is dated to the start of its pull, not to when it was read", function()
    local model = startedModel()
    model:EveryoneHasOne(100)
    model:PullStarted(200)
    model:SessionSeen(1, 200)
    model:PullEnded(260)
    model:ReadSession(1, {tank = 900}, {}, 263)
    equal(model:Status("tank"), "needs")
    equal(model.players.tank.since, 200)
end)

test("a pull read before the reload isn't counted again", function()
    local model = startedModel()
    pull(model, 1, 100, 160, {tank = 900})
    model:Trade("tank", STONE, "completed", 170)
    local saved = model:Save(180)
    local after = newModel()
    after:RestoreSessions(saved)
    after:Restore(saved, 185, 186)
    after:ReadSession(1, {tank = 900}, {}, 190)
    equal(after:Status("tank"), "has")
    equal(after:Report().used, 0)
end)

test("joining a different raid starts over, but keeps ignores", function()
    local model = startedModel()
    model:SetIgnored("tank", true)
    local others = {
        {guid = "me", name = "Nix Ember", isSelf = true}, {guid = "x", name = "Xan"},
        {guid = "y", name = "Yula"}, {guid = "z", name = "Zed"},
    }
    model:SetRoster(others, 100)
    equal(model:Summary().color, "gray")
    equal(model:Status("x"), "unsure")
    equal(model.ignored.tank, "Korva Stone")
end)

----------------------------------------------------------------
T.area = "Names"

test("first names, unless two raiders share one", function()
    local model = newModel()
    local list = members()
    list[3].name = "Korva Marsh"
    model:SetRoster(list, 0)
    local rows = model:Groups()[1]
    equal(rows[1].label, "You")
    equal(rows[2].label, "Korva Stone")
    equal(rows[3].label, "Korva Marsh")
    equal(model:Groups()[2][1].label, "Dunmore")
end)
