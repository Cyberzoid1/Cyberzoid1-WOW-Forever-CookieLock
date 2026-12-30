-- Several copies of the addon in one raid, talking to each other.
local T = ...
local test, equal = T.test, T.equal
local unpack = table.unpack or unpack

local Fake = assert(loadfile(T.root .. "tests/fake_game.lua"))()
local STONE = 19012
local NIX, SABLE, ODA = "Player-4395-7F3A1C52", "Player-4395-7F3A09C1", "Player-4395-7F3B1180"
local EVERYONE = "Set everyone to assumed"

local RAID = {
    {NIX, "Nix", "Ember", "WARLOCK", "DAMAGER", 1}, {SABLE, "Sable", "Wick", "WARLOCK", "DAMAGER", 1},
    {"tank", "Korva", "Stone", "WARRIOR", "TANK", 1}, {"heal", "Tilly", "Marsh", "PRIEST", "HEALER", 1},
    {"dps", "Dunmore", "Vale", "ROGUE", "DAMAGER", 2}, {"none", "Maple", "Reed", "DRUID", nil, 2},
}

-- The raid as this player's own copy sees it: yourself first.
local function startAs(guid, raid, saved)
    local own = {}
    for _, member in ipairs(raid or RAID) do
        table.insert(own, member[1] == guid and 1 or #own + 1, member)
    end
    local world = Fake.Start(T, own, saved)
    world.guid = guid
    return world
end

local function connect(...)
    local worlds = {...}
    for _, world in ipairs(worlds) do
        world.listeners = {}
        for _, other in ipairs(worlds) do
            if other ~= world then world.listeners[#world.listeners + 1] = other end
        end
    end
    -- Time passes for everyone together.
    return function(seconds)
        for _ = 1, seconds do
            for _, world in ipairs(worlds) do world.wait(1) end
        end
    end
end

local function pair()
    local nix, sable = startAs(NIX), startAs(SABLE)
    return nix, sable, connect(nix, sable)
end

local function give(world, guid)
    world.ns.model:Trade(guid, {stones = 1, others = 0}, "completed", world.now, true)
end

local function status(world, guid) return world.ns.model:Status(guid) end

local function rowFor(world, guid)
    for _, row in ipairs(world.ns.Window.rows) do
        if row.guid == guid and row.shown then return row end
    end
end

T.area = "Sync"

test("saying hello fills in what the other one knows", function()
    local nix, sable, wait = pair()
    equal(status(nix, SABLE), "ignored", "until their copy is heard")
    give(nix, "tank")
    sable.ns.model:Hear({guid = "dps", code = 0, since = 990})
    wait(6)
    equal(status(sable, "tank"), "has")
    equal(status(nix, "dps"), "needs")
    equal(status(nix, "none"), "unsure", "nobody knows")
    equal(status(nix, SABLE), "has", "from their own bags")
    equal(sable.sent[1]:match("^%d%u"), "1H")
end)

test("messages are written as planned", function()
    local nix, _, wait = pair()
    nix.soulstone = {nix.now - 100, 1800}
    give(nix, "tank")
    wait(5)
    local hello = nix.sent[1]
    local age, left = hello:match("^1H|tank:2:(%d+)|7F3A1C52,32,1,(%d+)$")
    equal(age ~= nil, true, hello)
    equal(tonumber(age) + 1700 - tonumber(left), 2 * tonumber(age), "both count from the same moment")
end)

test("a trade reaches the other copy within a second or two", function()
    local nix, sable, wait = pair()
    wait(6)
    nix.trade("tank", {STONE}, "UI_INFO_MESSAGE", "Trade complete.")
    sable.wait(5)
    equal(status(sable, "tank"), "has")
    equal(nix.sent[#nix.sent]:match("^1C|tank:2:%d+|") ~= nil, true)
end)

test("a use never turns someone red whom the other one has just refilled", function()
    local nix, sable, wait = pair()
    wait(6)
    for _, world in ipairs({nix, sable}) do
        give(world, "tank")
        world.wait(10)
        world.pull(1, {tank = 900})
    end
    give(nix, "tank")
    wait(10)
    equal(status(nix, "tank"), "has")
    equal(status(sable, "tank"), "has", "newer than the use")
end)

test("uses only fill in what someone doesn't know", function()
    local model = startAs(NIX).ns.model
    local function hear(code, since) return model:Hear({guid = "tank", code = code, since = since}) end
    equal(hear(0, 500), true)
    equal(model:Status("tank"), "needs")
    equal(hear(1, 900), false, "a guess can't hide someone who needs one")
    equal(hear(2, 400), false, "older than the use")
    equal(hear(2, 600), true)
    equal(model:Status("tank"), "has")
    equal(hear(0, 990), false)
    equal(hear(1, 990), false)
    equal(model:Status("tank"), "has")
    model:Clear(1000)
    equal(hear(2, 600), false, "Clear wipes old news too")
    equal(hear(1, 1001), true)
    equal(model:Status("tank"), "assumed")
    equal(hear(0, 1002), false)
    equal(hear(2, 1002), true)
end)

test("Set everyone to assumed is shared, but wipes nobody's red", function()
    local nix, sable, wait = pair()
    wait(6)
    sable.ns.model:Hear({guid = "tank", code = 0, since = sable.now})
    nix.ns.model:EveryoneHasOne(nix.now)
    wait(3)
    equal(status(sable, "heal"), "assumed")
    equal(status(sable, "tank"), "needs")
end)

test("setting everyone to assumed doesn't make an old stone look new", function()
    local model = startAs(NIX).ns.model
    model:Hear({guid = "tank", code = 2, since = 500})
    model:EveryoneHasOne(1000)
    equal(model:Facts({tank = true})[1].since, 500)
end)

test("a warlock's row follows what their own copy says", function()
    local nix, sable, wait = pair()
    wait(6)
    nix.slash("")
    sable.soulstone = {sable.now, 1800}
    wait(3)
    local row = rowFor(nix, SABLE)
    equal(row.shards.text.text, "32")
    equal(row.soulstone.text.text, "30m")
    row.scripts.OnEnter(row)
    wait(1755)
    equal(row.soulstone.text.text:match("^%d+s$") ~= nil, true, "seconds at the end")
    wait(60)
    equal(row.soulstone.text.text, "")
    equal(row.soulstone.icon.desaturated, false, "bright when ready")

    -- No healthstone, but they can make one.
    sable.bags = 0
    sable.fire("BAG_UPDATE_DELAYED")
    wait(3)
    equal(status(nix, SABLE), "needs")
    equal(nix.ns.model:Summary().count, 0, "they make their own")
    equal(nix.openTrade(SABLE), nil, "they opened the trade for something else")
    nix.closeTrade()
    nix.clickName(rowFor(nix, SABLE))
    equal(nix.trades[1], SABLE)
    equal(nix.openTrade(SABLE), STONE, "you clicked their name")
    nix.closeTrade()

    -- Out of shards too.
    sable.shards = 0
    sable.fire("BAG_UPDATE_DELAYED")
    wait(3)
    equal(nix.ns.model:Summary().count, 1)
    equal(nix.openTrade(SABLE), STONE)
end)

test("one shard more or less isn't worth a message", function()
    local nix, sable, wait = pair()
    wait(8)
    local before = #sable.sent
    sable.shards = 31
    sable.fire("BAG_UPDATE_DELAYED")
    wait(5)
    equal(#sable.sent, before)
    equal(#nix.sent <= 2, true, "and nothing is sent for no reason")
end)

test("a warlock without the addon stays ignored, and one you ignored stays ignored", function()
    local nix, sable, wait = pair()
    wait(6)
    equal(status(nix, SABLE), "has")
    nix.ns.model:SetIgnored(SABLE, true)
    wait(6)
    give(sable, "tank")
    wait(3)
    equal(status(nix, SABLE), "ignored")
    equal(status(nix, "tank"), "has", "their news still counts")
    local alone = startAs(NIX)
    alone.wait(10)
    equal(status(alone, SABLE), "ignored")
    equal(#alone.sent, 1, "one hello, and no answer")
    equal(status(sable, NIX), "has")
end)

test("nothing is sent with no other warlock, or with sync off", function()
    local raid = {RAID[1], RAID[3], RAID[4]}
    local alone = startAs(NIX, raid)
    alone.wait(10)
    give(alone, "tank")
    alone.wait(10)
    equal(#alone.sent, 0)

    local nix, sable, wait = pair()
    wait(6)
    equal(status(nix, SABLE), "has")
    nix.openSettings()
    nix.click(nix.ns.Settings.controls.sync.button)
    local before = #nix.sent
    give(nix, "tank")
    give(sable, "heal")
    wait(10)
    equal(#nix.sent, before)
    equal(status(nix, "heal"), "unsure", "and it doesn't listen")
    equal(status(nix, SABLE), "ignored")
end)

test("while the game blocks messages it says so, waits, and catches up", function()
    local nix, sable, wait = pair()
    nix.slash("")
    wait(6)
    equal(nix.ns.Window.restricted.shown, false)
    nix.blocked = true
    wait(2)
    equal(nix.ns.Window.restricted.shown, true)
    equal(nix.ns.Window.restricted.text, "Sync restricted")
    local before = #nix.sent
    give(nix, "tank")
    wait(10)
    equal(#nix.sent, before)
    equal(status(sable, "tank"), "unsure")
    nix.blocked = false
    wait(6)
    equal(nix.ns.Window.restricted.shown, false)
    equal(status(sable, "tank"), "has")
    nix.blocked = Fake.HIDDEN
    wait(2)
    equal(nix.ns.Window.restricted.shown, true, "a hidden answer counts as blocked")
end)

test("a refused message counts as blocked too, even if the game doesn't say so", function()
    local nix, sable, wait = pair()
    nix.slash("")
    wait(6)
    nix.refuse = true
    give(nix, "tank")
    wait(3)
    equal(nix.ns.Window.restricted.shown, true)
    nix.refuse = false
    wait(20)
    equal(nix.ns.Window.restricted.shown, false)
    equal(status(sable, "tank"), "has")
end)

test("nothing is sent during a fight", function()
    local nix, sable, wait = pair()
    wait(6)
    nix.enterCombat()
    local before = #nix.sent
    give(nix, "tank")
    wait(10)
    equal(#nix.sent, before)
    nix.leaveCombat()
    wait(5)
    equal(status(sable, "tank"), "has")
end)

test("when the game says slow down, it waits longer each time", function()
    local nix, sable, wait = pair()
    wait(6)
    local tries, real = 0, nix.env.C_ChatInfo.SendAddonMessage
    nix.env.C_ChatInfo.SendAddonMessage = function() tries = tries + 1 return 3 end
    give(nix, "tank")
    wait(60)
    equal(tries >= 4 and tries <= 6, true, "2, 4, 8, 16, 32 seconds")
    nix.env.C_ChatInfo.SendAddonMessage = real
    wait(60)
    equal(status(sable, "tank"), "has")
    give(nix, "heal")
    wait(3)
    equal(status(sable, "heal"), "has", "back to normal")
end)

local function bigRaid()
    local raid = {RAID[1], RAID[2], {ODA, "Oda", "Fenn", "WARLOCK", "DAMAGER", 1}}
    for index = 4, 40 do
        raid[index] = {("Player-4395-%08X"):format(0xA0000000 + index), "Raider" .. index, "Test", "MAGE", "DAMAGER",
            math.floor((index - 1) / 5) + 1}
    end
    return raid
end

test("a raid of 40 takes four messages, well inside the limit", function()
    local raid = bigRaid()
    local nix = startAs(NIX, raid)
    nix.ns.model:EveryoneHasOne(0)
    nix.now = nix.now + 99999
    nix.wait(5)
    equal(#nix.sent, 4)
    for _, message in ipairs(nix.sent) do equal(#message <= 255, true, #message) end
end)

test("two players whose short IDs match are told apart", function()
    local raid = {RAID[1], RAID[2], {"Player-1-AAAA1111", "Bo", "A", "MAGE", "DAMAGER", 1},
        {"Player-2-AAAA1111", "Bo", "B", "MAGE", "DAMAGER", 1}}
    local nix, sable = startAs(NIX, raid), startAs(SABLE, raid)
    local wait = connect(nix, sable)
    wait(6)
    give(nix, "Player-2-AAAA1111")
    wait(3)
    equal(status(sable, "Player-2-AAAA1111"), "has")
    equal(status(sable, "Player-1-AAAA1111"), "unsure")
end)

test("nonsense and strangers change nothing", function()
    local nix, _, wait = pair()
    wait(6)
    for _, message in ipairs({"", "hello", "2H|tank:2:0|7F3A09C1,1,1,", "1Z|tank:2:0|7F3A09C1,1,1,",
        "1C|tank:2:0|12345678,1,1,", "1C|tank:2:0|heal,1,1,", "1C|tank:9:0|7F3A09C1,1,1,",
        "1C|tank:2:0|7F3A1C52,1,1,", "1C|ghost:2:0|7F3A09C1,1,1,", "1C|tank:2:0"}) do
        nix.fire("CHAT_MSG_ADDON", "CookieLock", message, "RAID", "Someone", "", 0, 0, "", 0)
    end
    nix.fire("CHAT_MSG_ADDON", "OtherAddon", "1C|tank:2:0|7F3A09C1,1,1,", "RAID", "Someone", "", 0, 0, "", 0)
    nix.fire("CHAT_MSG_ADDON", "CookieLock", Fake.HIDDEN, Fake.HIDDEN, Fake.HIDDEN, "", 0, 0, "", 0)
    equal(status(nix, "tank"), "unsure")
end)

test("the debug log writes everything down, and starts over each time", function()
    local nix, _, wait = pair()
    wait(6)
    equal(nix.ns.db.log, nil)
    nix.slash("log")
    equal(nix.ns.Sync.logWindow, nil, "nothing to show yet")
    nix.slash("debug")
    give(nix, "tank")
    wait(3)
    nix.blocked = true
    wait(2)
    local text = table.concat(nix.ns.db.log, "\n")
    equal(text:find("sent  change  RAID  Success  1C|tank:2:", 1, true) ~= nil, true, text)
    equal(text:find("my own", 1, true) ~= nil, true)
    equal(text:find("BLOCKED by the game", 1, true) ~= nil, true)
    equal(nix.gameLog:match("^CookieLock  %d%d%-%d%d ") ~= nil, true, "in the game's own log as well")
    nix.slash("log")
    local window = nix.ns.Sync.logWindow
    equal(window.shown, true)
    equal(window.box.text:find("1C/tank:2:", 1, true) ~= nil, true)
    equal(window.box.text:find("|", 1, true), nil)
    window.box.scripts.OnEscapePressed(window.box)
    equal(window.shown, false)
    nix.slash("status")
    for _ = 1, 4000 do nix.ns.Sync:Log("filler") end
    equal(#nix.ns.db.log <= 3000, true, "it can't grow forever")
    nix.slash("debug")
    local lines = #nix.ns.db.log
    nix.ns.Sync:Log("more")
    equal(#nix.ns.db.log, lines, "off, but still there to read")
    nix.slash("debug")
    equal(#nix.ns.db.log, 1)
end)

test("with the debug log on, one warlock alone still sends", function()
    local nix = startAs(NIX, {RAID[1], RAID[3]})
    nix.slash("debug")
    nix.wait(6)
    equal(#nix.sent, 1)
end)

test("three warlocks end up agreeing, whatever happens", function()
    for seed = 1, 25 do
        math.randomseed(seed)
        local raid = {}
        for index, member in ipairs(bigRaid()) do if index <= 13 then raid[index] = member end end
        local worlds = {startAs(NIX, raid), startAs(SABLE, raid), startAs(ODA, raid)}
        local wait = connect(unpack(worlds))
        wait(math.random(0, 6))
        for id = 1, 6 do
            for _ = 1, math.random(0, 6) do
                give(worlds[math.random(3)], raid[math.random(4, 13)][1])
                wait(math.random(0, 3))
            end
            local uses = {}
            for index = 4, 13 do
                -- Only someone who has one can use it.
                if status(worlds[1], raid[index][1]) == "has" and math.random() < 0.4 then uses[raid[index][1]] = 900 end
            end
            wait(4)
            for _, world in ipairs(worlds) do
                world.meter[id] = {uses = uses, deaths = {}}
                world.enterCombat()
            end
            local blocked = math.random() < 0.5
            for _, world in ipairs(worlds) do world.blocked = blocked end
            wait(20)
            for _, world in ipairs(worlds) do
                world.blocked = false
                world.leaveCombat()
            end
            if math.random() < 0.7 then give(worlds[math.random(3)], raid[math.random(4, 13)][1]) end
            wait(math.random(0, 2))
        end
        wait(15)
        for index = 4, 13 do
            local guid = raid[index][1]
            equal(status(worlds[2], guid), status(worlds[1], guid), "seed " .. seed)
            equal(status(worlds[3], guid), status(worlds[1], guid), "seed " .. seed)
        end
    end
end)
