-- /cookie test: a made-up raid for trying out the look. It has its own model,
-- so nothing here touches the real one.
local _, ns = ...

local RAID = {
    {"You", "WARLOCK", "DAMAGER", 1, "has"},
    {"Korva Test", "WARRIOR", "TANK", 1, "needs"},
    {"Tilly Test", "PRIEST", "HEALER", 1, "has"},
    {"Dunmore Test", "ROGUE", "DAMAGER", 1, "needs"},
    {"Pesh Test", "MAGE", "DAMAGER", 1, "has"},
    {"Sable Test", "WARLOCK", "DAMAGER", 2, "synced"},
    {"Odette Test", "WARRIOR", "TANK", 2, "ignored"},
    {"Jorrik Test", "SHAMAN", "DAMAGER", 2, "needs"},
    {"Maple Test", "DRUID", nil, 2, "unsure"},
    {"Wren Test", "PALADIN", "HEALER", 2, "assumed"},
}
local REPORT = {[2] = {3, 0}, [4] = {2, 1}, [5] = {0, 2}}

function ns.BuildTestModel(options, now)
    local model, members = ns.Model.New(options, {}), {}
    for index, raider in ipairs(RAID) do
        members[index] = {
            guid = "Test-" .. index, name = raider[1], class = raider[2], role = raider[3],
            group = raider[4], online = true, isSelf = index == 1,
        }
    end
    model:SetRoster(members, now)
    model:SetOwnCount(1, now)
    model:EveryoneHasOne(now)
    for index, raider in ipairs(RAID) do
        local guid, status = "Test-" .. index, raider[5]
        if status == "synced" then
            model:HearWarlock(guid, 14, true, now + 90, now)
        elseif status == "ignored" then
            model:SetIgnored(guid, true)
        elseif status ~= "assumed" then
            model:SetStatus(guid, status, now)
        end
    end
    for index, tally in pairs(REPORT) do
        local entry = model:Tally("Test-" .. index)
        entry.used, entry.died = tally[1], tally[2]
    end
    return model
end

function ns.ToggleTest()
    if ns.testModel then
        ns.testModel = nil
        ns.Report.open = ns.reportWasOpen
        ns.db.view = ns.viewBeforeTest
        ns.Print("Test mode is off.")
    else
        ns.testModel = ns.BuildTestModel(ns.db.options, time())
        ns.viewBeforeTest, ns.reportWasOpen = ns.db.view, ns.Report.open
        ns.db.view, ns.shrunk, ns.Report.open = "window", false, true
        ns.Print("Test mode is on, with a made-up raid. "
            .. (ns.isWarlock and "Click a name to pretend you traded. " or "")
            .. "Type /cookie test again to stop.")
    end
    ns.Refresh()
end
