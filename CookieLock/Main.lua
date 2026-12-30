-- Starts CookieLock, listens to the game and handles /cookie.
local addonName, ns = ...

----------------------------------------------------------------
-- Messages. Both only reach your own screen; CookieLock never sends chat.
----------------------------------------------------------------

function ns.Print(message)
    print("|cff66cc66CookieLock:|r " .. message)
end

function ns.Hint(message)
    UIErrorsFrame:AddMessage(message, 1, 0.82, 0)
end

----------------------------------------------------------------
-- What is on screen
----------------------------------------------------------------

-- The model to draw: the made-up raid in test mode, otherwise the real one.
function ns.Shown()
    return ns.testModel or ns.model
end

local function hiddenForCombat()
    return ns.db.options.hideInCombat and ns.Game:Fighting()
end

local function hasRaidToShow()
    return ns.testModel ~= nil or ns.Game:InGroup()
end

-- After a fight the window stays hidden until someone needs a cookie, even if
-- you left it open.
function ns.WindowOpen()
    return ns.db.view == "window" and not ns.shrunk
end

local function draw()
    ns.drawQueued = false
    local hidden = hiddenForCombat()
    ns.visible = hasRaidToShow() and not hidden
    local open = ns.visible and ns.WindowOpen()
    if not ns.Style.Locked(ns.Window.frame) then ns.Window.frame:SetShown(open) end
    ns.MiniIcon.frame:SetShown(ns.visible)
    if ns.visible then
        local summary = ns.Shown():Summary()
        if open then ns.Window:Refresh(summary) end
        ns.MiniIcon:Refresh(summary)
    end
    ns.Report:Refresh(ns.Report:IsOpen() and not hidden)
    if hidden then ns.Menu:Close() end
    ns.FrameStones:Refresh()
end

-- Many events can arrive at once; they are drawn together on the next frame.
function ns.Refresh()
    if not ns.ready or ns.drawQueued then return end
    ns.drawQueued = true
    C_Timer.After(0, draw)
end

function ns.SetView(view)
    ns.db.view, ns.shrunk = view, false
    ns.Refresh()
end

function ns.ToggleWindow()
    ns.SetView(ns.WindowOpen() and "icon" or "window")
end

function ns.ApplySettings()
    if not ns.ready then return end
    local scale = ns.db.options.scale / 100
    for _, part in ipairs({ns.Window, ns.MiniIcon, ns.Report}) do
        if part.frame and not ns.Style.Locked(part.frame) then part.frame:SetScale(scale) end
    end
    ns.Refresh()
end

function ns.ClickRaider(guid)
    if not ns.db.options.trading then return end
    if ns.testModel then
        ns.testModel:Trade(guid, {stones = 1, others = 0}, "completed", time(), true)
        ns.Refresh()
    else
        ns.Game:StartTrade(guid)
    end
end

-- Runs once the uses from a pull have been read.
function ns.AfterPull()
    if ns.model:Summary().count == 0 then return end
    ns.SetView(ns.db.options.afterPull == "window" and "window" or ns.db.view)
end

----------------------------------------------------------------
-- Starting up
----------------------------------------------------------------

local events = CreateFrame("Frame")

local function start()
    CookieLockAccountDB = CookieLockAccountDB or {warlocksOnly = true}
    ns.account = CookieLockAccountDB
    local _, class = UnitClass("player")
    ns.isWarlock = class == "WARLOCK"
    -- Off on other classes, unless you allow it. There everything is read only.
    if not ns.isWarlock and ns.account.warlocksOnly then return events:UnregisterAllEvents() end

    CookieLockDB = CookieLockDB or {}
    local db = CookieLockDB
    ns.db = db
    db.options, db.ignored, db.positions = db.options or {}, db.ignored or {}, db.positions or {}
    db.view = db.view or "icon"
    for key, value in pairs(ns.Model.defaults) do
        if type(db.options[key]) ~= type(value) then db.options[key] = value end
    end
    ns.model = ns.Model.New(db.options, db.ignored)
    ns.saved, ns.loginAt, db.state = db.state, time(), nil

    ns.Game:LoadSpells()
    ns.Window:Create()
    ns.MiniIcon:Create()
    events:UnregisterEvent("ADDON_LOADED")
    ns.ready = true
    ns.ApplySettings()
    ns.Settings:Create()
    if ns.isWarlock then ns.Sync:Start() end
    C_Timer.NewTicker(1, function()
        ns.Game:Tick()
        if ns.isWarlock then ns.Sync:Tick() end
        if ns.visible and not ns.Game:Fighting() then
            ns.Window:RefreshRange()
            ns.FrameStones:Refresh()
        end
    end)
end

local handlers = {}

function handlers.ADDON_LOADED(name)
    if name == addonName and not ns.ready then start() end
end

function handlers.PLAYER_ENTERING_WORLD(isLogin, isReload)
    if isReload and ns.saved then
        ns.model:RestoreSessions(ns.saved)
    elseif isLogin or isReload then
        ns.Game:SkipOldSessions()
    end
    ns.Game:ReadRoster()
    ns.Game:WantScan()
    if ns.Plain(UnitAffectingCombat("player")) then handlers.PLAYER_REGEN_DISABLED() end
    ns.Refresh()
end

-- Each handler redraws only if something changed. Some of these events come
-- many times a second.
function handlers.PLAYER_LOGOUT()
    -- Still waiting for the group list: keep what was saved last time.
    ns.db.state = ns.saved or ns.model:Save(time())
    if ns.viewBeforeTest and ns.testModel then ns.db.view = ns.viewBeforeTest end
end

-- These come in bursts, so the group is read once, within a second.
function handlers.GROUP_ROSTER_UPDATE()
    ns.Game.rosterPending = true
end
handlers.PLAYER_ROLES_ASSIGNED = handlers.GROUP_ROSTER_UPDATE
handlers.UNIT_CONNECTION = handlers.GROUP_ROSTER_UPDATE

-- Drawing again picks up a new rank of Create Healthstone.
function handlers.SPELLS_CHANGED() ns.Refresh() end

function handlers.ENCOUNTER_START()
    if ns.model:PullStarted(time()) then ns.Game:NoteSessions() end
    ns.Game.afterPullDue = true
    ns.Game:WantScan()
    if ns.db.options.hideInCombat and not ns.testModel then ns.shrunk = true end
    ns.Refresh()
end

-- This arrives just before the game locks protected frames, so the casting
-- buttons are put away and the window hidden right now, not on the next frame.
function handlers.PLAYER_REGEN_DISABLED()
    ns.Game.inCombat = true
    handlers.ENCOUNTER_START()
    ns.Window:DetachButtons()
    draw()
end

function handlers.ENCOUNTER_END()
    ns.Game:WantScan()
    ns.Refresh()
end

function handlers.PLAYER_REGEN_ENABLED()
    ns.Game.inCombat = false
    ns.Game:WantScan()
    ns.Refresh()
end

function handlers.DAMAGE_METER_RESET()
    ns.model:ForgetSessions()
end

function handlers.READY_CHECK()
    if not ns.Game:Fighting() and ns.model:OpensOnReadyCheck() then ns.SetView("window") end
end

function handlers.BAG_UPDATE_DELAYED() ns.Game:ReadBags() end
function handlers.ITEM_DATA_LOAD_RESULT(itemID) ns.Game:LoadSpell(itemID) end
function handlers.TRADE_SHOW() ns.Game:TradeOpened() end
function handlers.TRADE_PLAYER_ITEM_CHANGED() ns.Game:TradeChanged() end
function handlers.TRADE_ACCEPT_UPDATE(mine) ns.Game:TradeAccepted(mine) end
function handlers.TRADE_CLOSED() ns.Game:TradeClosed() end
function handlers.UI_INFO_MESSAGE(_, message) ns.Game:Message(message) end
handlers.UI_ERROR_MESSAGE = handlers.UI_INFO_MESSAGE

function handlers.CHAT_MSG_ADDON(...)
    if ns.isWarlock then ns.Sync:Receive(...) end
end

function handlers.ADDON_ACTION_FORBIDDEN(name, action)
    if name == addonName then ns.Game:ActionRefused(action) end
end
handlers.ADDON_ACTION_BLOCKED = handlers.ADDON_ACTION_FORBIDDEN

for event in pairs(handlers) do events:RegisterEvent(event) end
events:SetScript("OnEvent", function(_, event, ...)
    if ns.ready or event == "ADDON_LOADED" then handlers[event](...) end
end)

----------------------------------------------------------------
-- /cookie
----------------------------------------------------------------

local commands = {
    [""] = function()
        if not hasRaidToShow() then
            ns.Print("CookieLock shows up when you are in a group. To try it now, type /cookie test.")
            return
        end
        ns.ToggleWindow()
    end,
    test = function() ns.ToggleTest() end,
    report = function() ns.Report:Toggle() end,
    settings = function() ns.Settings:Open() end,
    reset = function()
        ns.db.positions = {}
        for _, part in ipairs({ns.Window, ns.MiniIcon, ns.Report}) do
            if part.frame then ns.Style.Place(part.frame) end
        end
    end,
    status = function()
        for _, line in ipairs(ns.Game:StatusLines()) do ns.Print(line) end
        if not ns.isWarlock then return end
        for _, line in ipairs(ns.Sync:StatusLines()) do ns.Print(line) end
    end,
    debug = function()
        if not ns.isWarlock then return end
        ns.Print(ns.Sync:ToggleDebug()
            and "Debug log on, until you type this again. To copy it, type /cookie log."
            or "Debug log off. To copy it, type /cookie log.")
    end,
    log = function()
        if ns.isWarlock then ns.Sync:ShowLog() end
    end,
}

SLASH_COOKIELOCK1 = "/cookie"
SLASH_COOKIELOCK2 = "/cookielock"
SlashCmdList.COOKIELOCK = function(message)
    local word = message:lower():match("^%s*(%S*)")
    if not ns.ready then
        if word == "on" and ns.account then
            ns.account.warlocksOnly = false
            return ns.Print("CookieLock now runs on every class. Type /reload to start it.")
        end
        return ns.Print("CookieLock runs only on warlocks. To see who needs a cookie on this character too, "
            .. "type /cookie on.")
    end
    local run = commands[word]
    if run then
        run()
    else
        ns.Print("/cookie opens or hides the window. Also: /cookie test, report, settings, reset, status, debug, log.")
    end
end
