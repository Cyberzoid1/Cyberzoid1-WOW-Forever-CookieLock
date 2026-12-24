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
    return ns.testModel ~= nil or ns.isWarlock and ns.Game:InGroup()
end

-- After a fight the window stays hidden until someone needs a cookie, even if
-- you left it open.
function ns.WindowOpen()
    return ns.db.view == "window" and not ns.shrunk
end

local function draw()
    ns.drawQueued = false
    ns.visible = hasRaidToShow() and not hiddenForCombat()
    local reportOpen = ns.Report:IsOpen() and not hiddenForCombat()
    local open = ns.visible and ns.WindowOpen()
    if not ns.Style.Locked(ns.Window.frame) then ns.Window.frame:SetShown(open) end
    ns.MiniIcon.frame:SetShown(ns.visible)
    ns.Report.frame:SetShown(reportOpen)
    if ns.visible then
        ns.Window:Refresh()
        ns.MiniIcon:Refresh()
    end
    if reportOpen then ns.Report:Refresh() end
    if hiddenForCombat() then ns.Menu:Close() end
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
        if not ns.Style.Locked(part.frame) then part.frame:SetScale(scale) end
    end
    ns.Refresh()
end

function ns.ClickRaider(guid)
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

local function start()
    CookieLockDB = CookieLockDB or {}
    local db = CookieLockDB
    ns.db = db
    db.options, db.ignored, db.positions = db.options or {}, db.ignored or {}, db.positions or {}
    db.view = db.view or "icon"
    for key, value in pairs(ns.Model.defaults) do
        if type(db.options[key]) ~= type(value) then db.options[key] = value end
    end
    local _, class = UnitClass("player")
    ns.isWarlock = class == "WARLOCK"
    ns.model = ns.Model.New(db.options, db.ignored)
    ns.saved, ns.loginAt, db.state = db.state, time(), nil

    ns.Game:LoadSpells(true)
    ns.Window:Create()
    ns.MiniIcon:Create()
    ns.Report:Create()
    ns.ready = true
    ns.ApplySettings()
    ns.Settings:Create()
    C_Timer.NewTicker(1, function()
        ns.Game:Tick()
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
end

function handlers.PLAYER_LOGOUT()
    -- Still waiting for the group list: keep what was saved last time.
    ns.db.state = ns.saved or ns.model:Save(time())
    if ns.viewBeforeTest and ns.testModel then ns.db.view = ns.viewBeforeTest end
end

function handlers.GROUP_ROSTER_UPDATE()
    ns.Game:ReadRoster()
end
handlers.PLAYER_ROLES_ASSIGNED = handlers.GROUP_ROSTER_UPDATE
handlers.UNIT_CONNECTION = handlers.GROUP_ROSTER_UPDATE

-- Drawing again picks up a new rank of Create Healthstone.
function handlers.SPELLS_CHANGED() end

function handlers.ENCOUNTER_START()
    ns.model:PullStarted(time())
    ns.Game:NoteSessions()
    ns.Game.afterPullDue = true
    ns.Game:WantScan()
    if ns.db.options.hideInCombat and not ns.testModel then ns.shrunk = true end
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
end

function handlers.PLAYER_REGEN_ENABLED()
    ns.Game.inCombat = false
    ns.Game:WantScan()
end

function handlers.DAMAGE_METER_COMBAT_SESSION_UPDATED(_, sessionID)
    sessionID = ns.Plain(sessionID)
    if sessionID then
        ns.model:SessionSeen(sessionID, time())
        ns.Game.dirty[sessionID] = true
    end
    if not ns.Game.scanWanted then ns.Game:WantScan() end
end

function handlers.DAMAGE_METER_RESET()
    ns.model:ForgetSessions()
    ns.Game.dirty = {}
end

function handlers.READY_CHECK()
    if not ns.Game:Fighting() and ns.model:OpensOnReadyCheck() then ns.SetView("window") end
end

function handlers.BAG_UPDATE_DELAYED() ns.Game:ReadBags() end
function handlers.ITEM_DATA_LOAD_RESULT(itemID)
    if ns.Game:IsStone(itemID) then ns.Game:LoadSpells(false) end
end
function handlers.TRADE_SHOW() ns.Game:TradeOpened() end
function handlers.TRADE_PLAYER_ITEM_CHANGED() ns.Game:TradeChanged() end
function handlers.TRADE_ACCEPT_UPDATE(mine) ns.Game:TradeAccepted(mine) end
function handlers.TRADE_CLOSED() ns.Game:TradeClosed() end
function handlers.UI_INFO_MESSAGE(_, message) ns.Game:Message(message) end
handlers.UI_ERROR_MESSAGE = handlers.UI_INFO_MESSAGE

function handlers.ADDON_ACTION_FORBIDDEN(name, action)
    if name == addonName then ns.Game:ActionRefused(action) end
end
handlers.ADDON_ACTION_BLOCKED = handlers.ADDON_ACTION_FORBIDDEN

local events = CreateFrame("Frame")
for event in pairs(handlers) do
    -- The meter reports many times a second in a fight, so only listen if it's used.
    if ns.Game.readsMeter or not event:find("^DAMAGE_METER") then events:RegisterEvent(event) end
end
events:SetScript("OnEvent", function(_, event, ...)
    if event ~= "ADDON_LOADED" and not ns.ready then return end
    handlers[event](...)
    ns.Refresh()
end)

-- Casts come in by the hundred, so they get their own frame and only redraw
-- when it was a healthstone.
local casts = CreateFrame("Frame")
casts:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
casts:SetScript("OnEvent", function(_, _, unit, _, spellID)
    if ns.ready and ns.Game:CastSucceeded(unit, spellID) then ns.Refresh() end
end)

----------------------------------------------------------------
-- /cookie
----------------------------------------------------------------

local commands = {
    [""] = function()
        if not hasRaidToShow() then
            ns.Print("CookieLock shows up when your warlock is in a group. To try it now, type /cookie test.")
            return
        end
        ns.ToggleWindow()
    end,
    test = function() ns.ToggleTest() end,
    report = function() ns.Report:Toggle() end,
    settings = function() ns.Settings:Open() end,
    reset = function()
        ns.db.positions = {}
        for _, part in ipairs({ns.Window, ns.MiniIcon, ns.Report}) do ns.Style.Place(part.frame) end
    end,
    status = function()
        for _, line in ipairs(ns.Game:StatusLines()) do ns.Print(line) end
    end,
}

SLASH_COOKIELOCK1 = "/cookie"
SLASH_COOKIELOCK2 = "/cookielock"
SlashCmdList.COOKIELOCK = function(message)
    local run = commands[message:lower():match("^%s*(%S*)")]
    if run then
        run()
    else
        ns.Print("/cookie opens or hides the window. Also: /cookie test, report, settings, reset, status.")
    end
end
