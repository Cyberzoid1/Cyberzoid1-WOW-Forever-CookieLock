-- The whole addon, loaded into a stand-in for WoW and taken through a raid.
local T = ...
local test, equal = T.test, T.equal

local Fake = assert(loadfile(T.root .. "tests/fake_game.lua"))()
local STONE = 19012
local EVERYONE = "Set everyone to assumed"

local function raid()
    return {
        {"me", "Nix", "Ember", "WARLOCK", "DAMAGER", 1}, {"tank", "Korva", "Stone", "WARRIOR", "TANK", 1},
        {"heal", "Tilly", "Marsh", "PRIEST", "HEALER", 1}, {"dps", "Dunmore", "Vale", "ROGUE", "DAMAGER", 2},
        {"none", "Maple", "Reed", "DRUID", nil, 2},
    }
end

local function start(saved, meter) return Fake.Start(T, raid(), saved, meter) end

-- Right-click the window itself, away from any name.
local function windowMenu(world, button)
    local frame = world.ns.Window.frame
    frame.scripts.OnMouseUp(frame, button or "RightButton")
end

local function press(world, item)
    windowMenu(world)
    world.click(world.menu()[item])
end

local function rowFor(world, guid)
    for _, row in ipairs(world.ns.Window.rows) do
        if row.guid == guid and row.shown then return row end
    end
end

T.area = "In a raid"

test("starts as a gray mini icon, with settings in place", function()
    local world = start()
    equal(world.ns.MiniIcon.frame.shown, true)
    equal(world.ns.Window.frame.shown, false)
    equal(world.ns.Shown():Summary().color, "gray")
    equal(world.settingsRegistered, true)
end)

test("a pull, a red tank, a trade, a green tank", function()
    local world = start()
    world.click(world.ns.MiniIcon.frame)
    equal(world.ns.Window.frame.shown, true)
    press(world, EVERYONE)
    world.pull(1, {tank = 1200})
    equal(world.ns.model:Status("tank"), "assumed", "nothing is read right away")
    world.wait(5)
    equal(world.ns.model:Status("tank"), "needs")
    equal(world.ns.Window.count.text, "1 needs one")
    equal(world.ns.MiniIcon.count.text, "1")

    world.click(rowFor(world, "tank"))
    equal(world.trades[1], "tank")
    world.trade("tank", {STONE}, "UI_INFO_MESSAGE", "Trade complete.")
    equal(world.ns.model:Status("tank"), "has")
    equal(world.ns.Window.count.text, "All set")
end)

test("the mini icon stays up and opens or hides the window", function()
    local world = start()
    local icon, window = world.ns.MiniIcon.frame, world.ns.Window.frame
    world.click(icon)
    equal(window.shown, true)
    equal(icon.shown, true)
    world.click(icon)
    equal(window.shown, false)
    equal(icon.shown, true)
end)

test("everything hides in a fight", function()
    local world = start()
    world.slash("")
    world.enterCombat()
    equal(world.ns.Window.frame.shown, false)
    equal(world.ns.MiniIcon.frame.shown, false)
    world.leaveCombat()
    equal(world.ns.MiniIcon.frame.shown, true)
end)

test("the window only comes back after a pull if someone needs one", function()
    local world = start()
    world.slash("")
    press(world, EVERYONE)
    world.pull(1, {})
    equal(world.ns.Window.frame.shown, false, "right after the fight")
    world.wait(5)
    equal(world.ns.Window.frame.shown, false, "nobody needs one")
    equal(world.ns.MiniIcon.frame.shown, true)
    world.pull(2, {tank = 900})
    world.wait(5)
    equal(world.ns.Window.frame.shown, true, "the tank needs one")
    world.click(world.ns.Window.collapse)
    world.trade("tank", {STONE}, "UI_INFO_MESSAGE", "Trade complete.")
    world.pull(3, {tank = 900})
    world.wait(5)
    equal(world.ns.Window.frame.shown, false, "you left it hidden")
end)

test("opening the window after a quiet pull sticks", function()
    local world = start()
    world.slash("")
    press(world, EVERYONE)
    world.pull(1, {})
    world.click(world.ns.MiniIcon.frame)
    equal(world.ns.Window.frame.shown, true)
    world.wait(5)
    equal(world.ns.Window.frame.shown, true)
    world.slash("")
    equal(world.ns.Window.frame.shown, false)
end)

test("the create button casts the best rank you know", function()
    local world = start()
    world.slash("")
    local create = world.ns.Window.create
    equal(create.attributes.type, "spell")
    equal(create.attributes.spell, 5699)
    world.spells[11730] = true
    world.fire("SPELLS_CHANGED")
    equal(create.attributes.spell, 11730)
    world.spells = {}
    world.fire("SPELLS_CHANGED")
    equal(create.enabled, false)
    equal(create.attributes.type, nil)
end)

-- Everyone needs one, and you have none.
local function outOfStones()
    local world = start()
    world.slash("")
    world.bags = 0
    world.fire("BAG_UPDATE_DELAYED")
    return world
end

test("with no stone, one click on a name makes one and then trades", function()
    local world = outOfStones()
    world.clickName(rowFor(world, "tank"))
    equal(world.casts[1], 5699)
    equal(#world.trades, 0, "nothing to trade yet")
    world.wait(3)
    world.bags = 1
    world.fire("BAG_UPDATE_DELAYED")
    equal(world.trades[1], "tank")
    equal(world.ns.Window.covered, nil, "the next click trades")
    world.fire("BAG_UPDATE_DELAYED")
    equal(#world.trades, 1, "only once")
end)

test("with a stone, a click trades right away", function()
    local world = start()
    world.slash("")
    world.clickName(rowFor(world, "tank"))
    equal(#world.casts, 0)
    equal(world.trades[1], "tank")
end)

test("a cast that never finished doesn't open a trade later", function()
    local world = outOfStones()
    world.clickName(rowFor(world, "tank"))
    world.wait(20)
    world.bags = 1
    world.fire("BAG_UPDATE_DELAYED")
    equal(#world.trades, 0)
end)

test("no stone is made for someone out of reach", function()
    local world = outOfStones()
    world.far.tank = true
    world.clickName(rowFor(world, "tank"))
    equal(#world.casts, 0)
end)

test("no stone is made for someone who wouldn't get it", function()
    local world = outOfStones()
    world.ns.model:SetStatus("tank", "has", world.now)
    world.clickName(rowFor(world, "tank"))
    equal(#world.casts, 0)
    equal(world.trades[1], "tank", "the trade still opens")
    world.settings.fillTrade(false)
    world.clickName(rowFor(world, "tank"))
    equal(#world.casts, 1, "you put it in yourself, so it's up to you")
end)

test("clicking your own name makes you a stone, and nothing more", function()
    local world = outOfStones()
    local hints = {}
    world.env.UIErrorsFrame.AddMessage = function(_, message) hints[#hints + 1] = message end
    world.far.me = true
    world.clickName(rowFor(world, "me"))
    equal(world.casts[1], 5699)
    world.wait(3)
    world.bags = 1
    world.fire("BAG_UPDATE_DELAYED")
    world.wait(3)
    equal(world.ns.model:Status("me"), "has")
    equal(#world.trades, 0)
    equal(#hints, 0)
    world.clickName(rowFor(world, "me"))
    equal(#world.casts, 1, "you already have one")
end)

test("right-click still opens the menu when you have no stone", function()
    local world = outOfStones()
    world.clickName(rowFor(world, "tank"), "RightButton")
    equal(#world.casts, 0)
    equal(world.menu().title, "Korva Stone")
end)

test("if the game refuses, it asks for a second click instead", function()
    local world = outOfStones()
    world.fire("ADDON_ACTION_FORBIDDEN", "OtherAddon", "InitiateTrade()")
    equal(world.ns.db.clickTwice, nil)
    world.fire("ADDON_ACTION_FORBIDDEN", "CookieLock", "InitiateTrade()")
    world.clickName(rowFor(world, "tank"))
    world.bags = 1
    world.fire("BAG_UPDATE_DELAYED")
    equal(#world.trades, 0)
    world.clickName(rowFor(world, "tank"))
    equal(world.trades[1], "tank")
end)

test("a fight starting with the mouse on a name blocks nothing", function()
    local world = outOfStones()
    local row = rowFor(world, "tank")
    row.scripts.OnEnter(row)
    equal(world.ns.Window.covered, row)
    world.enterCombat()
    equal(world.ns.Window.covered, nil)
    equal(world.ns.Window.frame:IsProtected(), false)
    world.wait(3)
    world.leaveCombat()
end)

test("the create button never gets the window blocked in combat", function()
    local world = start()
    world.settings.hideInCombat(false)
    world.slash("")
    equal(world.ns.Window.frame:IsProtected(), true)
    world.enterCombat()
    equal(world.ns.Window.frame:IsProtected(), false)
    equal(world.ns.Window.frame.shown, true)
    world.click(world.ns.Window.collapse)
    equal(world.ns.Window.frame.shown, false)
    world.click(world.ns.MiniIcon.frame)
    world.fire("GROUP_ROSTER_UPDATE")
    world.leaveCombat()
    equal(world.ns.Window.create.parent, world.ns.Window.frame)
    equal(world.ns.Window.create.shown, true)
end)

test("logging in during a fight is fine", function()
    local world = start()
    world.combat.me = true
    world.fire("PLAYER_ENTERING_WORLD", false, false)
    world.lockdown = true
    world.wait(3)
    equal(world.ns.MiniIcon.frame.shown, false)
    world.combat.me = nil
    world.leaveCombat()
    equal(world.ns.MiniIcon.frame.shown, true)
end)

test("a cookie you gave between pulls and they used in the next", function()
    local world = start()
    press(world, EVERYONE)
    world.pull(1, {tank = 1200})
    world.wait(5)
    equal(world.ns.model:Status("tank"), "needs")
    world.trade("tank", {STONE}, "UI_INFO_MESSAGE", "Trade complete.")
    equal(world.ns.model:Status("tank"), "has")
    world.wait(20)
    world.pull(2, {tank = 1200})
    world.wait(5)
    equal(world.ns.model:Status("tank"), "needs")
end)

test("the same when the healer never leaves combat in between", function()
    local world = start()
    press(world, EVERYONE)
    world.combat.heal = true
    world.pull(1, {tank = 1200})
    world.wait(5)
    world.ns.model:SetStatus("tank", "needs", world.now)
    world.trade("tank", {STONE}, "UI_INFO_MESSAGE", "Trade complete.")
    world.wait(10)
    world.pull(2, {tank = 1200})
    world.combat.heal = nil
    world.wait(5)
    equal(world.ns.model:Status("tank"), "needs")
end)

test("waits while others fight, and while healing is hidden", function()
    local world = start()
    press(world, EVERYONE)
    world.combat.heal = true
    world.pull(1, {tank = 1200})
    world.wait(10)
    equal(world.ns.model:Status("tank"), "assumed", "the healer is still fighting")
    world.combat.heal, world.meterHidden = nil, true
    world.wait(10)
    equal(world.ns.model:Status("tank"), "assumed", "the healing is hidden")
    world.meterHidden = false
    world.wait(5)
    equal(world.ns.model:Status("tank"), "needs")
end)

test("hidden names in a fight don't empty the window", function()
    local world = start()
    world.namesHidden = true
    world.fire("GROUP_ROSTER_UPDATE")
    world.wait(1)
    equal(#world.ns.model.list, 5)
    world.namesHidden = false
    world.wait(2)
    equal(#world.ns.model.list, 5)
end)

test("a cookie added to an old pull is picked up after the next one", function()
    local world = start()
    press(world, EVERYONE)
    world.pull(1, {heal = 300})
    world.wait(5)
    world.meter[1].uses.dps = 900
    world.pull(2, {})
    world.wait(5)
    equal(world.ns.model:Status("dps"), "needs")
end)

test("the meter is left alone during a fight and read once after it", function()
    local world = start()
    press(world, EVERYONE)
    local api, lists, reads = world.env.C_DamageMeter, 0, 0
    for name, call in pairs(api) do
        api[name] = function(...)
            assert(not world.lockdown, "the meter was read during a fight")
            if name == "GetAvailableCombatSessions" then lists = lists + 1 end
            if name == "GetCombatSessionSourceFromID" then reads = reads + 1 end
            return call(...)
        end
    end
    world.pull(1, {tank = 900})
    lists, reads = 0, 0
    world.wait(30)
    equal(world.ns.model:Status("tank"), "needs")
    equal(reads, 1, "the healing of the one healer")
    equal(lists, 2, "the list of pulls, as it ends and before reading")
end)

test("a refused stone counts, and other items make it unclear", function()
    local world = start()
    local refusal = world.env.ERR_TRADE_TARGET_MAX_COUNT_EXCEEDED
    world.trade("tank", {STONE}, "UI_ERROR_MESSAGE", refusal)
    equal(world.ns.model:Status("tank"), "has")
    world.trade("heal", {STONE, 777}, "UI_ERROR_MESSAGE", refusal)
    equal(world.ns.model:Status("heal"), "unsure")
end)

test("the slots emptying long before the trade completes is fine", function()
    local world = start()
    world.tradeWith = "tank"
    world.fire("TRADE_SHOW")
    world.tradeSlots = {STONE}
    world.fire("TRADE_PLAYER_ITEM_CHANGED", 1)
    world.fire("TRADE_ACCEPT_UPDATE", 1, 0)
    world.tradeSlots = {}
    world.fire("TRADE_PLAYER_ITEM_CHANGED", 1)
    world.wait(5)
    world.fire("UI_INFO_MESSAGE", 1, "Trade complete.")
    equal(world.ns.model:Status("tank"), "has")
end)

test("taking the stone back out before trading doesn't count", function()
    local world = start()
    world.tradeWith = "tank"
    world.fire("TRADE_SHOW")
    world.tradeSlots = {STONE}
    world.fire("TRADE_PLAYER_ITEM_CHANGED", 1)
    world.tradeSlots = {}
    world.fire("TRADE_PLAYER_ITEM_CHANGED", 1)
    world.wait(5)
    world.fire("TRADE_ACCEPT_UPDATE", 1, 1)
    world.fire("UI_INFO_MESSAGE", 1, "Trade complete.")
    equal(world.ns.model:Status("tank"), "unsure")
end)

test("a cancelled trade changes nothing", function()
    local world = start()
    world.trade("tank", {STONE}, "UI_INFO_MESSAGE", "Trade cancelled.")
    equal(world.ns.model:Status("tank"), "unsure")
end)

-- What CookieLock last wrote in the middle of your screen.
local function watchHints(world)
    local hints = {}
    world.env.UIErrorsFrame.AddMessage = function(_, message) hints[#hints + 1] = message end
    return hints
end

test("any trade with someone who needs one, or might, gets a stone", function()
    local world = start()
    world.ns.model:SetStatus("tank", "needs", world.now)
    equal(world.openTrade("tank"), STONE, "needs one")
    world.fire("TRADE_ACCEPT_UPDATE", 1, 1)
    world.fire("UI_INFO_MESSAGE", 1, "Trade complete.")
    world.closeTrade()
    equal(world.ns.model:Status("tank"), "has")
    equal(world.openTrade("heal"), STONE, "not sure")
    equal(#world.trades, 0, "nobody clicked a name")
end)

test("has one, assumed and ignored get nothing", function()
    local world = start()
    local hints = watchHints(world)
    press(world, EVERYONE)
    equal(world.openTrade("tank"), nil, "assumed")
    equal(hints[1], "Korva Stone should already have a healthstone.")
    world.closeTrade()
    world.ns.model:SetStatus("tank", "has", world.now)
    equal(world.openTrade("tank"), nil, "has one")
    equal(hints[2], "Korva Stone already has a healthstone.")
    world.closeTrade()
    world.ns.model:SetStatus("heal", "needs", world.now)
    world.ns.model:SetIgnored("heal", true)
    equal(world.openTrade("heal"), nil, "ignored")
    equal(#hints, 2)
    equal(world.cursor, nil)
end)

test("strangers get nothing unless you allow it, and it can be turned off", function()
    local world = start()
    equal(world.openTrade("stranger"), nil)
    world.closeTrade()
    world.settings.groupOnly(false)
    equal(world.openTrade("stranger"), STONE)
    world.closeTrade()
    world.settings.fillTrade(false)
    equal(world.openTrade("stranger"), nil)
    world.closeTrade()
    equal(world.openTrade("tank"), nil)
end)

test("someone who has only just joined gets a stone", function()
    local world = start()
    table.insert(world.raid, {"new", "Fern", "Hollow", "MAGE", "DAMAGER", 1})
    world.fire("GROUP_ROSTER_UPDATE")
    equal(world.openTrade("new"), STONE, "before the list is read again")
end)

test("waits a moment when the game doesn't say who the trade is with", function()
    local world = start()
    local hints = watchHints(world)
    world.partnerHidden = true
    equal(world.openTrade("tank"), nil)
    world.partnerHidden = false
    world.wait(1)
    equal(world.tradeSlots[1], STONE)
    equal(#hints, 0)
    world.closeTrade()

    world.partnerHidden = true
    world.openTrade("tank")
    world.wait(1)
    equal(world.tradeSlots[1], nil)
    equal(hints[1], "WoW isn't saying who this trade is with. Drag the healthstone in.")
end)

test("a stone you take out stays out, and your own items are left alone", function()
    local world = start()
    world.openTrade("tank")
    world.tradeSlots = {}
    world.fire("TRADE_PLAYER_ITEM_CHANGED", 1)
    world.fire("BAG_UPDATE_DELAYED")
    equal(world.tradeSlots[1], nil)
    equal(world.placed, 1)
    world.closeTrade()

    world.cursor = 777
    equal(world.openTrade("tank"), nil, "you are holding something")
    equal(world.cursor, 777)
    world.cursor = nil
    world.closeTrade()

    world.tradeWith, world.tradeSlots = "tank", {777}
    world.fire("TRADE_SHOW")
    equal(world.tradeSlots[2], nil, "something is already in")
    equal(world.placed, 1)
end)

test("with none left, one made while the trade is open goes in", function()
    local world = start()
    world.bags = 0
    world.fire("BAG_UPDATE_DELAYED")
    local hints = watchHints(world)
    equal(world.openTrade("tank"), nil)
    equal(hints[1], "You have no healthstone. Make one now and it goes in.")
    world.bags = 1
    world.fire("BAG_UPDATE_DELAYED")
    equal(world.tradeSlots[1], STONE)
    world.closeTrade()

    world.bags = 0
    world.fire("BAG_UPDATE_DELAYED")
    world.openTrade("tank")
    world.closeTrade()
    world.bags = 1
    world.fire("BAG_UPDATE_DELAYED")
    equal(world.placed, 1, "not after the trade has closed")
end)

test("they open a trade while you are making their stone", function()
    local world = start()
    world.slash("")
    world.bags = 0
    world.fire("BAG_UPDATE_DELAYED")
    world.clickName(rowFor(world, "tank"))
    world.openTrade("tank")
    world.bags = 1
    world.fire("BAG_UPDATE_DELAYED")
    equal(world.tradeSlots[1], STONE)
    equal(#world.trades, 0, "no second trade")
end)

test("picks the best stone they are high enough to use", function()
    local world = start()
    local hints = watchHints(world)
    world.bag = {5509, STONE}
    equal(world.openTrade("tank"), STONE)
    world.closeTrade()
    world.levels.tank = 30
    equal(world.openTrade("tank"), 5509)
    world.closeTrade()
    world.levels.tank = 10
    equal(world.openTrade("tank"), nil)
    equal(hints[1], "They are too low level for your healthstone.")
end)

test("a stone the game won't place is put back, and nothing happens in combat", function()
    local world = start()
    local hints = watchHints(world)
    world.tradeStuck = true
    equal(world.openTrade("tank"), nil)
    equal(world.cursor, nil)
    equal(hints[1], "Drag the healthstone into the trade.")
    world.closeTrade()
    world.tradeStuck = false
    world.enterCombat()
    equal(world.openTrade("tank"), nil)
end)

test("too far away, offline and in combat give a hint, not a trade", function()
    local world = start()
    world.slash("")
    world.far.tank, world.offline.heal = true, true
    world.click(rowFor(world, "tank"))
    world.click(rowFor(world, "heal"))
    world.lockdown = true
    world.click(rowFor(world, "dps"))
    equal(#world.trades, 0)
end)

test("you can't trade with the dead", function()
    local world = start()
    world.slash("")
    local hints, tooltip = {}, nil
    world.ns.Hint = function(text) hints[#hints + 1] = text end
    world.ns.Style.Tooltip = function(_, _, lines) tooltip = table.concat(lines, ", ") end
    world.ns.model:SetStatus("tank", "needs", world.now)
    world.dead.tank = true
    world.wait(1)
    local row = rowFor(world, "tank")
    equal(row.name.alpha, 0.5, "dimmed like someone out of reach")
    world.clickName(row)
    equal(#world.trades, 0)
    equal(hints[1], "Korva Stone is dead.")
    equal(tooltip:find("Click to trade", 1, true), nil)
    equal(tooltip:find("Dead", 1, true) ~= nil, true)

    -- No shard is spent on them either.
    world.bags = 0
    world.fire("BAG_UPDATE_DELAYED")
    world.wait(1)
    world.clickName(row)
    equal(#world.casts, 0)
    equal(world.ns.model:Status("tank"), "needs", "they still need one")
    equal(world.ns.model:Summary().count, 2, "they do, and so do you")

    -- Back on their feet.
    world.dead.tank = nil
    world.wait(1)
    equal(row.name.alpha, 1)
    world.clickName(row)
    equal(#world.casts, 1)
    -- They die again before the stone is ready. Say so once, and stop there.
    world.dead.tank = true
    hints = {}
    world.bags = 1
    world.fire("BAG_UPDATE_DELAYED")
    world.wait(4)
    equal(#world.trades, 0)
    equal(table.concat(hints, " "), "Korva Stone is dead.")

    -- A hidden answer isn't a reason to refuse.
    world.dead.tank = Fake.HIDDEN
    world.clickName(row)
    equal(#world.trades, 1)
end)

test("while you are dead yourself, clicking does nothing but say so", function()
    local world = start()
    world.slash("")
    local hints = {}
    world.ns.Hint = function(text) hints[#hints + 1] = text end
    world.dead.me = true
    world.wait(1)
    equal(rowFor(world, "tank").name.alpha, 0.5)
    world.clickName(rowFor(world, "tank"))
    equal(#world.trades, 0)
    equal(hints[1], "You can't trade while you're dead.")
    world.bags = 0
    world.fire("BAG_UPDATE_DELAYED")
    world.wait(1)
    world.clickName(rowFor(world, "me"))
    world.clickName(rowFor(world, "tank"))
    equal(#world.casts, 0)
end)

test("the right-click menu corrects and ignores", function()
    local world = start()
    world.slash("")
    press(world, EVERYONE)
    world.click(rowFor(world, "dps"), "RightButton")
    equal(world.menu().title, "Dunmore Vale")
    equal(world.menu()["Needs one"].item.checked, false)
    world.click(world.menu()["Needs one"])
    equal(world.ns.model:Status("dps"), "needs")
    equal(world.ns.Menu:IsOpen(), false, "it closes after a click")
    world.click(rowFor(world, "dps"), "RightButton")
    equal(world.menu()["Needs one"].item.checked, true)
    world.click(world.menu().Ignore)
    equal(world.ns.model:Status("dps"), "ignored")
    world.showIgnored()
    world.click(world.menu()["Dunmore Vale"])
    equal(world.ns.model:Status("dps"), "needs")
    equal(world.ns.Settings.ignoredList.text, "Nobody")
    equal(world.ns.Settings.ignoredList.enabled, false)
end)

test("only ignored rows are hatched", function()
    local world = start()
    world.slash("")
    equal(rowFor(world, "dps").hatch, nil, "nothing drawn before it's needed")
    world.ns.model:SetIgnored("dps", true)
    world.ns.Refresh()
    world.run()
    local lines = rowFor(world, "dps").hatch
    equal(lines[1].shown, true)
    equal(rowFor(world, "tank").hatch, nil)
    world.ns.model:SetIgnored("dps", false)
    world.ns.Refresh()
    world.run()
    equal(lines[1].shown, false)
end)

test("another warlock gets nothing until you stop ignoring them", function()
    local world = start()
    table.insert(world.raid, {"lock", "Sable", "Wick", "WARLOCK", "DAMAGER", 1})
    world.fire("GROUP_ROSTER_UPDATE")
    equal(world.openTrade("lock"), nil)
    world.closeTrade()
    world.slash("")
    world.click(rowFor(world, "lock"), "RightButton")
    equal(world.menu().Ignore.item.checked, true)
    world.click(world.menu().Ignore)
    equal(world.ns.model:Status("lock"), "unsure")
    world.openSettings()
    equal(world.ns.Settings.ignoredList.text, "Nobody")
    equal(world.openTrade("lock"), STONE)
end)

test("the warlock setting changes the window right away", function()
    local world = start()
    table.insert(world.raid, {"lock", "Sable", "Wick", "WARLOCK", "DAMAGER", 1})
    world.fire("GROUP_ROSTER_UPDATE")
    world.wait(2)
    world.slash("")
    equal(rowFor(world, "lock").status, "ignored")
    world.settings.ignoreWarlocks(false)
    equal(rowFor(world, "lock").status, "unsure")
end)

test("the settings page changes and shows every kind of setting", function()
    local world = start()
    equal(next(world.ns.Settings.controls), nil, "nothing is made before it's opened")
    world.openSettings()
    local controls, options = world.ns.Settings.controls, world.ns.db.options
    local function chosen(key)
        for value, option in pairs(controls[key].options) do
            if option.edge[1] == 1 then return value end
        end
    end
    equal(chosen("tankColor"), "red")
    world.click(controls.tankColor.options.yellow)
    equal(options.tankColor, "yellow")
    equal(chosen("tankColor"), "yellow")

    world.click(controls.colorBy.options.share)
    world.click(controls.tankColor.options.green)
    equal(options.tankColor, "yellow", "roles do nothing when coloring by share")
    equal(controls.tankColor.row.alpha, 0.35)
    world.click(controls.colorBy.options.role)
    equal(controls.tankColor.row.alpha, 1)

    world.click(controls.stones.button)
    equal(controls.stoneSize.button.enabled, false, "no size without stones")

    world.click(controls.locked.button)
    equal(options.locked, true)
    equal(controls.locked.button.checked, true)

    for _ = 1, 10 do world.click(controls.scale.button) end
    equal(options.scale, 130, "stops at the top")
    equal(controls.scale.button.enabled, false)
    world.click(controls.scale.less)
    equal(controls.scale.value.text, "125%")

    world.ns.Settings.frame.OnDefault()
    equal(options.tankColor, "red")
    equal(options.scale, 100)
    equal(controls.locked.button.checked, false)
    for key in pairs(world.ns.Model.defaults) do
        equal(controls[key] ~= nil, true, "a control for " .. key)
    end
end)

test("the menu closes on a click elsewhere, and when a fight starts", function()
    local world = start()
    world.slash("")
    world.click(world.ns.MiniIcon.frame, "RightButton")
    world.ns.Menu.frame.mouseOver = true
    world.fire("GLOBAL_MOUSE_DOWN", "LeftButton")
    equal(world.ns.Menu:IsOpen(), true, "a click on the menu itself")
    world.ns.Menu.frame.mouseOver = false
    world.fire("GLOBAL_MOUSE_DOWN", "LeftButton")
    equal(world.ns.Menu:IsOpen(), false)
    world.click(world.ns.MiniIcon.frame, "RightButton")
    world.enterCombat()
    equal(world.ns.Menu:IsOpen(), false)
end)

test("a ready check opens the window when a tank needs one", function()
    local world = start()
    press(world, EVERYONE)
    world.fire("READY_CHECK", Fake.HIDDEN, Fake.HIDDEN)
    equal(world.ns.Window.frame.shown, false)
    world.ns.model:SetStatus("tank", "needs", world.now)
    world.fire("READY_CHECK", Fake.HIDDEN, Fake.HIDDEN)
    equal(world.ns.Window.frame.shown, true)
end)

test("the window can open by itself after a pull", function()
    local world = start()
    world.settings.afterPull("window")
    press(world, EVERYONE)
    world.pull(1, {})
    world.wait(5)
    equal(world.ns.Window.frame.shown, false, "nobody needs one")
    world.pull(2, {dps = 900})
    world.wait(5)
    equal(world.ns.Window.frame.shown, true)
end)

test("a stone sits on the raid frame of whoever needs one", function()
    local world = start()
    local unitFrame = world.env.CreateFrame("Button")
    unitFrame.unit = "raid2"
    world.env.CompactRaidFrame1 = unitFrame
    local stones = world.ns.FrameStones.stones
    world.wait(1)
    equal(#stones, 0)
    world.ns.model:SetStatus("tank", "needs", world.now)
    world.wait(1)
    equal(stones[1].shown, true)
    world.click(stones[1])
    equal(world.ns.Window.frame.shown, true)
    world.settings.stoneClick("trade")
    world.click(stones[1])
    equal(world.trades[1], "tank")
    world.enterCombat()
    equal(stones[1].shown, false)
end)

test("pulls from before you logged in are left alone", function()
    local world = start(nil, {[1] = {uses = {tank = 1200}, deaths = {}}})
    press(world, EVERYONE)
    world.wait(5)
    equal(world.ns.model:Status("tank"), "assumed")
end)

test("a trade right after the pull isn't mixed up with it", function()
    local world = start()
    press(world, EVERYONE)
    world.pull(1, {tank = 1200})
    world.wait(1)
    -- Pulled again before the first pull was read.
    world.combat.tank = true
    world.wait(1)
    world.trade("tank", {STONE}, "UI_INFO_MESSAGE", "Trade complete.")
    world.combat.tank = nil
    world.wait(5)
    equal(world.ns.model:Status("tank"), "has")
end)

test("pulling again before the last pull was read keeps the two apart", function()
    local world = start()
    press(world, EVERYONE)
    world.pull(1, {tank = 1200})
    world.wait(1)
    equal(world.ns.model.pull.stop, world.now)
    world.ns.model:Trade("tank", {stones = 1, others = 0}, "completed", world.now, true)
    world.now = world.now + 1
    world.pull(2, {})
    world.wait(5)
    equal(world.ns.model:Status("tank"), "has")
end)

test("a reload keeps the statuses, the ignores and the pulls already read", function()
    local world = start()
    press(world, EVERYONE)
    world.pull(1, {tank = 1200})
    world.wait(5)
    world.ns.model:SetIgnored("heal", true)
    world.fire("PLAYER_LOGOUT")
    local after = start(world.env.CookieLockDB)
    after.meter = {[1] = {uses = {tank = 1200}, deaths = {}}}
    after.wait(5)
    equal(after.ns.model:Status("tank"), "needs")
    equal(after.ns.model:Status("dps"), "assumed")
    equal(after.ns.model:Status("heal"), "ignored")
    equal(#after.ns.model:Report().rows, 0, "the report starts empty")
end)

test("a switched-off damage meter is pointed out", function()
    local world = start()
    world.slash("")
    world.meterOn = false
    world.ns.Refresh()
    world.run()
    equal(world.ns.Window.count.text:match("Damage meter off") ~= nil, true)
end)

test("nothing shows outside a group", function()
    local world = start()
    world.inRaid = false
    world.fire("GROUP_ROSTER_UPDATE")
    world.wait(1)
    equal(world.ns.MiniIcon.frame.shown, false)
end)

-- How often the mini icon is drawn while something happens.
local function drawsDuring(world, happen)
    local draws, refresh = 0, world.ns.MiniIcon.Refresh
    world.ns.MiniIcon.Refresh = function(...)
        draws = draws + 1
        return refresh(...)
    end
    happen()
    world.ns.MiniIcon.Refresh = refresh
    return draws
end

test("everyday events and idle time redraw nothing", function()
    local world = start()
    press(world, EVERYONE)
    world.wait(5)
    equal(drawsDuring(world, function()
        for _ = 1, 100 do
            world.fire("UI_ERROR_MESSAGE", 1, "Not enough mana")
            world.fire("BAG_UPDATE_DELAYED")
            world.fire("ITEM_DATA_LOAD_RESULT", 99)
            world.wait(1)
        end
    end), 0)
    world.bags = 0
    equal(drawsDuring(world, function() world.fire("BAG_UPDATE_DELAYED") end), 1, "your stone is gone")
end)

test("a burst of group changes is read once", function()
    local world = start()
    world.wait(5)
    equal(drawsDuring(world, function()
        for _ = 1, 20 do world.fire("GROUP_ROSTER_UPDATE") end
        world.wait(3)
    end), 1)
end)

test("on other classes it makes nothing and listens to nothing", function()
    local others = raid()
    others[1][4] = "MAGE"
    local world = Fake.Start(T, others)
    equal(#world.frames, 1, "the frame that waited for login")
    equal(next(world.frames[1].events), nil)
    equal(#world.tickers, 0)
    equal(world.env.CookieLockDB, nil)
    world.slash("test")
    equal(world.printed[1]:match("only on warlocks") ~= nil, true)
    world.slash("on")
    equal(world.env.CookieLockAccountDB.warlocksOnly, false)
end)

test("other classes can look, once you allow it", function()
    local others = raid()
    others[1][4] = "MAGE"
    local world = Fake.Start(T, others, nil, nil, {warlocksOnly = false})
    world.wait(1)
    world.slash("")
    equal(world.ns.Window.frame.shown, true)
    equal(world.ns.Window.create, nil, "no button for a spell they can't have")
    world.pull(1, {tank = 1200})
    world.wait(5)
    equal(world.ns.model:Status("tank"), "needs")
    equal(world.openTrade("tank"), nil, "their own stone stays in their bags")
    equal(world.cursor, nil)
    world.closeTrade()
    world.click(rowFor(world, "tank"))
    equal(#world.trades, 0)
end)

test("on other classes the window is read only", function()
    local others = raid()
    others[1][4] = "MAGE"
    local world = Fake.Start(T, others, nil, nil, {warlocksOnly = false})
    world.wait(1)
    world.slash("")
    local window = world.ns.Window
    equal(window.frame.scripts.OnMouseUp, nil, "nothing to set for everyone")
    equal(window.shards, nil)
    equal(window.create, nil)
    world.click(rowFor(world, "tank"), "RightButton")
    equal(world.ns.Menu:IsOpen(), false, "nothing to correct by hand")
    rowFor(world, "tank").scripts.OnEnter(rowFor(world, "tank"))

    -- The stone on a raid frame opens the window, whatever the setting says.
    world.ns.model:SetStatus("tank", "needs", world.now)
    world.env.CompactRaidFrame1 = world.env.CreateFrame("Button")
    world.env.CompactRaidFrame1.unit = "raid2"
    world.ns.db.options.stoneClick = "trade"
    world.ns.SetView("icon")
    world.wait(1)
    world.click(world.ns.FrameStones.stones[1])
    equal(window.frame.shown, true)
    equal(#world.trades, 0)

    world.openSettings()
    equal(world.ns.Settings.controls.trading, nil, "no trading settings")
    equal(world.ns.Settings.controls.fillTrade, nil)
    equal(world.ns.Settings.controls.stoneClick, nil)
    equal(world.ns.Settings.controls.colorBy ~= nil, true)
    equal(start().ns.Window.shards ~= nil, true, "a warlock has all of it")
end)

test("right-clicking the window sets everyone at once", function()
    local world = start()
    world.slash("")
    windowMenu(world, "LeftButton")
    equal(world.ns.Menu:IsOpen(), false, "only the right button")
    world.ns.model:SetStatus("tank", "needs", world.now)
    world.ns.model:SetStatus("dps", "has", world.now)
    press(world, EVERYONE)
    equal(world.ns.Menu:IsOpen(), false)
    equal(world.ns.model:Status("tank"), "assumed")
    equal(world.ns.model:Status("dps"), "has", "already known to have one")
    press(world, "Clear")
    equal(world.ns.model:Status("tank"), "unsure")
    equal(world.ns.model:Status("dps"), "unsure")
end)

test("the window shows your Soul Shards", function()
    local world = start()
    world.slash("")
    local shards = world.ns.Window.shards
    equal(shards.count.text, "32")
    equal(shards.icon.texture, "icon-6265")
    world.shards = 0
    world.fire("BAG_UPDATE_DELAYED")
    equal(shards.count.text, "0")
    equal(shards.count.textColor[2] < 0.5, true, "red when you are out")
    world.shards = 3
    world.fire("BAG_UPDATE_DELAYED")
    equal(shards.count.text, "3")
    equal(shards.count.textColor[2], 1)
    shards.scripts.OnEnter(shards)
end)

local function party()
    local members = raid()
    members.party = true
    return Fake.Start(T, members)
end

test("everything works in a party of five", function()
    local world = party()
    world.slash("")
    equal(#world.ns.model.list, 5)
    equal(rowFor(world, "me").isSelf, true)
    press(world, EVERYONE)
    world.pull(1, {tank = 1200})
    world.wait(5)
    equal(world.ns.model:Status("tank"), "needs")
    equal(world.ns.model:Status("heal"), "assumed")
    equal(world.ns.MiniIcon.count.text, "1")

    world.env.CompactPartyFrameMember2 = world.env.CreateFrame("Button")
    world.env.CompactPartyFrameMember2.unit = "party1"
    world.wait(1)
    equal(world.ns.FrameStones.stones[1].guid, "tank")

    world.clickName(rowFor(world, "tank"))
    equal(world.trades[1], "tank")
    equal(world.openTrade("tank"), STONE)
    world.closeTrade()
    world.trade("tank", {STONE}, "UI_INFO_MESSAGE", "Trade complete.")
    equal(world.ns.model:Status("tank"), "has")
    world.wait(1)
    equal(world.ns.FrameStones.stones[1].shown, false)
end)

test("a party that becomes a raid keeps its statuses", function()
    local world = party()
    press(world, EVERYONE)
    world.party = false
    world.fire("GROUP_ROSTER_UPDATE")
    world.wait(1)
    equal(world.ns.model:Status("tank"), "assumed")
end)

test("someone still loading shows up as soon as the game knows them", function()
    for _, isParty in ipairs({true, false}) do
        local world = isParty and party() or start()
        local late = {"late", "Unknown", nil, "MAGE", "DAMAGER", 1}
        table.insert(world.raid, late)
        world.fire("GROUP_ROSTER_UPDATE")
        world.wait(2)
        equal(world.ns.model.roster.late, nil)
        late[2] = "Fern"
        world.wait(2)
        equal(world.ns.model:Status("late"), "unsure")
    end
end)

test("a raid's Main Tank counts as a tank", function()
    local world = start()
    world.mainTank = "none"
    world.fire("GROUP_ROSTER_UPDATE")
    world.wait(1)
    equal(world.ns.model.roster.none.role, "TANK")
    equal(world.ns.model.roster.dps.role, "DAMAGER")
end)

test("a trade in the middle of their fight leaves some doubt", function()
    -- The meter says they used one in that pull, before or after the trade.
    for _, fighting in ipairs({true, false}) do
        local world = start()
        press(world, EVERYONE)
        world.meter[1] = {uses = {tank = 900}, deaths = {}}
        world.enterCombat()
        world.wait(5)
        world.leaveCombat()
        world.combat.dps, world.combat.tank = true, fighting
        world.wait(2)
        world.trade("tank", {STONE}, "UI_INFO_MESSAGE", "Trade complete.")
        world.combat = {}
        world.wait(8)
        equal(world.ns.model:Status("tank"), fighting and "unsure" or "has")
    end
end)

test("a meter that stays hidden is given up on after two minutes", function()
    local world = start()
    press(world, EVERYONE)
    world.pull(1, {tank = 900})
    world.meterHidden = true
    world.wait(100)
    equal(world.ns.Game.scanWanted, true)
    world.wait(40)
    equal(world.ns.Game.scanWanted, false)
    equal(world.ns.Game.scanFailed, true)
    world.slash("status")
    world.meterHidden = false
    world.pull(2, {})
    world.wait(5)
    equal(world.ns.model:Status("tank"), "needs", "the next pull catches up")
end)

test("the stone on a raid frame sits in the corner you picked", function()
    local world = start()
    world.env.CompactRaidFrame1 = world.env.CreateFrame("Button")
    world.env.CompactRaidFrame1.unit = "raid2"
    world.ns.model:SetStatus("tank", "needs", world.now)
    for corner, offset in pairs({TOPLEFT = {2, -2}, TOPRIGHT = {-2, -2}, BOTTOMLEFT = {2, 2}, BOTTOMRIGHT = {-2, 2}}) do
        world.settings.stoneCorner(corner)
        local point = world.ns.FrameStones.stones[1].points[1]
        equal(point[1], corner)
        equal(point[4], offset[1], corner)
        equal(point[5], offset[2], corner)
    end
    equal(world.ns.FrameStones.stones[1].mouse, true)
end)

test("the settings fit on the page WoW gives them", function()
    local world = start()
    world.openSettings()
    equal(world.ns.Settings.height <= 601, true)
end)

test("trading can be switched off altogether", function()
    local world = start()
    world.slash("")
    world.openSettings()
    local controls = world.ns.Settings.controls
    world.click(controls.trading.button)
    equal(world.ns.db.options.trading, false)
    equal(controls.fillTrade.row.alpha < 1, true, "the options below it are dimmed")
    world.click(controls.fillTrade.button)
    equal(world.ns.db.options.fillTrade, true, "and do nothing")

    world.ns.model:SetStatus("tank", "needs", world.now)
    world.wait(1)
    world.clickName(rowFor(world, "tank"))
    equal(#world.trades, 0)
    equal(world.openTrade("tank"), nil)
    world.closeTrade()
    world.trade("tank", {STONE}, "UI_INFO_MESSAGE", "Trade complete.")
    equal(world.ns.model:Status("tank"), "has", "a trade you make yourself still counts")

    -- Out of stones: no shard is spent on someone else, but you can still make your own.
    world.bags = 0
    world.fire("BAG_UPDATE_DELAYED")
    world.ns.model:SetStatus("tank", "needs", world.now)
    world.wait(1)
    world.clickName(rowFor(world, "tank"))
    equal(#world.casts, 0)
    world.clickName(rowFor(world, "me"))
    equal(#world.casts, 1)

    world.env.CompactRaidFrame1 = world.env.CreateFrame("Button")
    world.env.CompactRaidFrame1.unit = "raid2"
    world.settings.stoneClick("trade")
    world.ns.SetView("icon")
    world.wait(1)
    world.click(world.ns.FrameStones.stones[1])
    equal(#world.trades, 0)
    equal(world.ns.Window.frame.shown, true, "a stone on a raid frame opens the window")
end)

test("the warlocks only setting is shared by all characters", function()
    local world = start()
    world.openSettings()
    local control = world.ns.Settings.controls.warlocksOnly
    equal(control.button.checked, true)
    world.click(control.button)
    equal(world.env.CookieLockAccountDB.warlocksOnly, false)
    equal(world.ns.db.options.warlocksOnly, nil)
    equal(control.button.checked, false)
    world.ns.Settings.frame.OnDefault()
    equal(world.env.CookieLockAccountDB.warlocksOnly, true)
end)

test("test mode never touches the real raid", function()
    local world = start()
    world.slash("test")
    equal(world.ns.Window.frame.shown, true)
    equal(world.ns.Report.frame.shown, true)
    equal(world.ns.Window.count.text, "3 need one")
    world.click(rowFor(world, "Test-2"))
    equal(world.ns.Window.count.text, "2 need one")
    equal(#world.trades, 0)
    equal(world.ns.Window.create.enabled, false, "no real casting")
    press(world, "Clear")
    equal(next(world.ns.db.ignored), nil)
    world.slash("test")
    equal(world.ns.Window.frame.shown, false)
    equal(world.ns.Report.frame.shown, false)
    equal(world.ns.model:Status("tank"), "unsure")
end)

test("every command and menu works", function()
    local world = start()
    for _, command in ipairs({"report", "settings", "reset", "status", "help", "report"}) do
        world.slash(command)
    end
    equal(world.openedCategory, 7)
    world.click(world.ns.MiniIcon.frame, "RightButton")
    equal(world.menu().first, "Cookie report")
    world.click(world.menu()["Cookie report"])
    world.run()
    equal(world.ns.Report.frame.shown, true)
end)

test("it never sends chat, or opens built-in menus", function()
    for line in io.lines(T.root .. "CookieLock/CookieLock.toc") do
        local file = line:match("^([%w]+%.lua)")
        if file then
            local handle = assert(io.open(T.root .. "CookieLock/" .. file))
            local code = handle:read("*a")
            handle:close()
            code = code:gsub("Send%a*AddonMessage%w*", file == "Sync.lua" and "" or "%0")
            equal(code:match("Send%a*Message"), nil, file)
            equal(code:match("Send%a*Whisper"), nil, file)
            for _, name in ipairs({"MenuUtil", "CreateDropdown", "DropdownTemplate", "UIDropDownMenu"}) do
                equal(code:match(name), nil, file .. ": built-in menus break in raids")
            end
        end
    end
end)
