-- A small stand-in for WoW: enough to load every addon file, walk through a
-- raid and catch mistakes such as a misspelled function. It can't show how the
-- real game behaves; the checks in the README are for that.
local HIDDEN = {}   -- stands for a value the game is hiding

local Fake = {HIDDEN = HIDDEN}

local function set(list)
    local result = {}
    for word in list:gmatch("%S+") do result[word] = true end
    return result
end

-- Only what exists in the WoW Forever client. Anything else is an error.
local METHODS = set([[
    ClearAllPoints CreateFontString CreateLine CreateTexture EnableMouse GetFrameLevel GetFrameStrata GetPoint
    Hide IsShown IsVisible RegisterEvent RegisterForClicks RegisterForDrag SetAllPoints SetAlpha
    SetAtlas SetBackdrop SetBackdropBorderColor SetBackdropColor SetClampedToScreen SetColorTexture
    SetDesaturated SetFrameLevel SetFrameStrata SetHighlightFontObject SetJustifyH SetMovable
    SetNormalFontObject SetPoint SetScale SetScript SetShown SetSize SetTexCoord SetText SetTextColor
    SetTexture SetVertexColor SetWidth SetWordWrap Show StartMoving StopMovingOrSizing
    SetMouseClickEnabled SetOwner AddLine AddMessage SetMotionScriptsWhileDisabled SetDisabledFontObject
    SetStartPoint SetEndPoint SetThickness
    SetMultiLine SetAutoFocus SetScrollChild SetFocus HighlightText
    SetFontObject GetStringWidth GetEffectiveScale IsMouseOver UnregisterEvent UnregisterAllEvents SetChecked SetHitRectInsets
]])

local widget = {}

local unpack = table.unpack or unpack
local function newWidget(kind, parent, template)
    return setmetatable({
        kind = kind, parent = parent, template = template, shown = true, scripts = {},
        points = {}, children = {}, level = 1, events = {},
    }, widget)
end

local behavior = {}
function behavior.CreateTexture(self, _, layer)
    local region = newWidget("Texture", self)
    region.layer = layer
    self.children[#self.children + 1] = region
    return region
end
function behavior.CreateLine(self, _, layer)
    local region = newWidget("Line", self)
    region.layer = layer
    self.children[#self.children + 1] = region
    return region
end
function behavior.CreateFontString(self, _, layer, font)
    local region = newWidget("FontString", self)
    region.layer, region.font = layer, font
    self.children[#self.children + 1] = region
    return region
end
-- A frame is protected if it is a secure one or holds one. In combat the game
-- refuses to let an addon change those.
function behavior.IsProtected(self)
    if self.template and self.template:find("Secure") then return true end
    for _, child in ipairs(self.children) do
        if child:IsProtected() then return true end
    end
    return false
end
local function checkAllowed(self)
    -- Each copy of the addon has its own game.
    local world = rawget(self, "world")
    if world and world.lockdown and self:IsProtected() then error("blocked by the game in combat", 3) end
end
function behavior.Show(self) checkAllowed(self); self.shown = true end
function behavior.Hide(self) checkAllowed(self); self.shown = false end
function behavior.SetShown(self, shown) checkAllowed(self); self.shown = shown and true or false end
function behavior.SetAttribute(self, name, value)
    checkAllowed(self)
    self.attributes = self.attributes or {}
    self.attributes[name] = value
end
function behavior.SetChecked(self, on) self.checked = on end
function behavior.SetEnabled(self, enabled) self.enabled = enabled end
function behavior.SetParent(self, parent)
    checkAllowed(self)
    for index, child in ipairs(self.parent.children) do
        if child == self then table.remove(self.parent.children, index) break end
    end
    self.parent = parent
    parent.children[#parent.children + 1] = self
end
function behavior.GetStringWidth(self) return #(self.text or "") * 6 end
function behavior.GetEffectiveScale() return 1 end
function behavior.IsMouseOver(self) return self.mouseOver or false end
function behavior.UnregisterEvent(self, event) self.events[event] = nil end
function behavior.UnregisterAllEvents(self) self.events = {} end
function behavior.IsShown(self) return self.shown end
function behavior.IsVisible(self) return self.shown and (not self.parent or self.parent:IsVisible()) end
function behavior.SetScript(self, name, run) self.scripts[name] = run end
function behavior.SetText(self, text) self.text = tostring(text) end
function behavior.SetSize(self, width, height)
    checkAllowed(self)
    self.width, self.height = width, height
end
function behavior.SetWidth(self, width) self.width = width end
function behavior.SetPoint(self, ...)
    checkAllowed(self)
    self.points[#self.points + 1] = {...}
end
function behavior.SetAllPoints(self)
    checkAllowed(self)
    self.points = {{"TOPLEFT"}, {"BOTTOMRIGHT"}}
end
function behavior.ClearAllPoints(self) self.points = {} end
function behavior.GetPoint(self) return unpack(self.points[1]) end
function behavior.GetFrameLevel(self) return self.level end
function behavior.GetFrameStrata() return "MEDIUM" end
function behavior.RegisterEvent(self, event) self.events[event] = true end
function behavior.SetColorTexture(self, ...) self.color = {...} end
function behavior.SetBackdropColor(self, ...) self.color = {...} end
function behavior.SetBackdropBorderColor(self, ...) self.edge = {...} end
function behavior.SetTexture(self, texture) self.texture, self.atlas = texture, nil end
function behavior.SetAtlas(self, atlas) self.atlas, self.texture = atlas, nil end
function behavior.SetVertexColor(self, ...) self.tint = {...} end
function behavior.SetTextColor(self, ...) self.textColor = {...} end
function behavior.SetAlpha(self, alpha) self.alpha = alpha end
function behavior.SetJustifyH(self, justify) self.justify = justify end
function behavior.EnableMouse(self, on) self.mouse = on end
function behavior.SetDesaturated(self, on) self.desaturated = on end

widget.__index = function(_, key)
    if behavior[key] then return behavior[key] end
    if METHODS[key] then return function() end end
    -- Methods start with a capital; anything else is one of the addon's fields.
    if type(key) == "string" and key:match("^%u") then error("no such widget method: " .. key, 2) end
end

----------------------------------------------------------------

-- Names that may be missing in the real game too, so reading them is fine.
local function mayBeMissing(name)
    return name == "CookieLockDB" or name == "CookieLockAccountDB" or name:match("^Compact") or name:match("^SLASH_")
end

-- raid: {guid, first, last, class, role, group}, you first. Set world.party
-- for a party of five instead, or start with raid.party.
-- saved: saved data from before a reload. meter: sessions the game already has.
-- account: what is saved for all characters together.
function Fake.Start(T, raid, saved, meter, account)
    local world = {
        now = 1000, raid = raid, inRaid = true, party = raid.party, combat = {}, lockdown = false, encounter = false,
        far = {}, offline = {}, dead = {}, bags = 1, shards = 32, blocked = false, room = 10, sent = {}, listeners = {}, soulstone = {0, 0}, meter = meter or {}, meterOn = true, meterHidden = false,
        frames = {}, timers = {}, tickers = {}, printed = {}, hints = {}, trades = {},
        tradeSlots = {}, casts = {},
        -- What is in the first bag, by slot. bags is still how many stones you have.
        bag = {19012}, levels = {}, needs = {[19012] = 48, [5509] = 24}, spells = {[5699] = true, [6202] = true, [6201] = true},
    }
    local function raider(unit)
        if unit == "player" then return raid[1] end
        if unit == "NPC" then
            for _, member in ipairs(raid) do
                if member[1] == world.tradeWith then return member end
            end
            return world.tradeWith and {world.tradeWith, "Stranger", "", "MAGE"} or nil
        end
        local kind, index = unit:match("^(%a+)(%d+)$")
        if not world.inRaid or kind ~= (world.party and "party" or "raid") then return nil end
        -- In a party the units leave you out.
        return raid[tonumber(index) + (world.party and 1 or 0)]
    end
    local function field(index)
        return function(unit)
            local member = raider(unit)
            return member and member[index]
        end
    end

    local env = {
        issecretvalue = function(value) return value == HIDDEN end,
        issecrettable = function(value) return value == HIDDEN end,
        unpack = table.unpack or unpack,
        time = function() return world.now end,
        GetTime = function() return world.now end,
        print = function(message) world.printed[#world.printed + 1] = message end,
        UNKNOWNOBJECT = "Unknown",
        ERR_TRADE_COMPLETE = "Trade complete.",
        ERR_TRADE_TARGET_MAX_COUNT_EXCEEDED = "Your trade partner has too many of a unique item.",
        CLASS_ICON_TCOORDS = {DRUID = {0, 0.25, 0, 0.25}},
        SlashCmdList = {}, UIParent = newWidget("Frame"), UIErrorsFrame = newWidget("Frame"),
        GameTooltip = newWidget("GameTooltip"), PartyFrame = {},
        IsInRaid = function() return world.inRaid and not world.party end,
        IsInGroup = function(kind) return world.inRaid and (kind == nil or world.instanceGroup == true) end,
        LE_PARTY_CATEGORY_INSTANCE = 2,
        IsInInstance = function() return false, "none" end,
        date = os.date,
        C_Log = {LogMessage = function(line) world.gameLog = line end},
        C_ChatInfo = {
            RegisterAddonMessagePrefix = function(prefix) world.prefix = prefix return 0 end,
            InChatMessagingLockdown = function() return world.blocked end,
            SendAddonMessage = function(prefix, text, where)
                assert(prefix == world.prefix and #text <= 255 and where)
                if world.blocked == true or world.refuse then return 11 end
                if world.room < 1 then
                    world.tooFast = (world.tooFast or 0) + 1
                    return 3
                end
                world.room = world.room - 1
                world.sent[#world.sent + 1] = text
                -- You get your own back too.
                for _, other in ipairs({world, unpack(world.listeners)}) do
                    other.fire("CHAT_MSG_ADDON", prefix, text, where, raid[1][2] .. "-" .. raid[1][3], "", 0, 0, "", 0)
                end
                return 0
            end,
        },
        GetNumGroupMembers = function() return #raid end,
        GetNumSubgroupMembers = function() return world.party and #raid - 1 or 0 end,
        GetRaidRosterInfo = function(index)
            return raid[index][2], 0, raid[index][6], 60, "", "", "", true, false,
                raid[index][1] == world.mainTank and "MAINTANK" or nil
        end,
        UnitGUID = function(unit)
            if world.namesHidden or world.partnerHidden and unit == "NPC" then return HIDDEN end
            local member = raider(unit)
            return member and member[1]
        end,
        UnitName = function(unit)
            if world.namesHidden then return HIDDEN, HIDDEN end
            local member = raider(unit)
            if member then return member[2], member[3] end
        end,
        UnitClass = function(unit) return "", (field(4))(unit) end,
        UnitGroupRolesAssigned = function(unit) return field(5)(unit) or "NONE" end,
        UnitIsUnit = function(a, b) return raider(a) == raider(b) end,
        UnitIsVisible = function() return true end,
        UnitIsDeadOrGhost = function(unit)
            local dead = world.dead[field(1)(unit)]
            return dead == nil and false or dead
        end,
        UnitIsConnected = function(unit) return not world.offline[field(1)(unit)] end,
        UnitAffectingCombat = function(unit) return world.combat[field(1)(unit)] or false end,
        CheckInteractDistance = function(unit) return not world.far[field(1)(unit)] end,
        InCombatLockdown = function() return world.lockdown end,
        InitiateTrade = function(unit) world.trades[#world.trades + 1] = field(1)(unit) end,
        GetTradePlayerItemInfo = function(slot)
            local itemID = world.tradeSlots[slot]
            if itemID then return "item", 1, 1, 1, nil, false, false, itemID end
            -- The game gives an empty slot item number 0, not nil.
            return nil, nil, 0, nil, nil, false, false, 0
        end,
        UnitLevel = function(unit) return world.levels[field(1)(unit)] or 60 end,
        NUM_BAG_SLOTS = 4,
        C_Container = {
            GetItemCooldown = function()
                if world.soulstone == HIDDEN then return HIDDEN, HIDDEN, HIDDEN end
                return world.soulstone[1], world.soulstone[2], 1
            end,
            GetContainerNumSlots = function(bag) return bag == 0 and 16 or 0 end,
            GetContainerItemID = function(_, slot) return world.bags > 0 and world.bag[slot] or nil end,
            PickupContainerItem = function(_, slot)
                assert(not world.lockdown, "blocked by the game in combat")
                world.cursor = world.bag[slot]
            end,
        },
        GetCursorInfo = function() if world.cursor then return "item", world.cursor end end,
        ClearCursor = function() world.cursor = nil end,
        ClickTradeButton = function(slot)
            if world.tradeStuck then return end
            world.tradeSlots[slot], world.cursor = world.cursor, nil
            world.placed = (world.placed or 0) + 1
        end,
        GetMicroIconForRole = function(role) return "role-" .. role end,
        C_InstanceEncounter = {IsEncounterInProgress = function() return world.encounter end},
        C_CVar = {GetCVarBool = function(name)
            assert(name == "damageMeterEnabled")
            return world.meterOn
        end},
        C_AddOns = {GetAddOnMetadata = function(name, field)
            assert(name == "CookieLock" and field == "Version")
            return "1.2.3"
        end},
        C_SpellBook = {IsSpellKnown = function(spellID) return world.spells[spellID] or false end},
        C_Item = {
            GetItemSpell = function(itemID)
                if itemID == 19012 then return "Healthstone", 5555 end
            end,
            GetItemInfo = function(itemID)
                return "Healthstone", "link", 1, 1, world.needs[itemID]
            end,
            GetItemCount = function(itemID)
                if itemID == 6265 then return world.shards end
                return itemID == 19012 and world.bags or 0
            end,
            GetItemIconByID = function(itemID) return "icon-" .. itemID end,
            RequestLoadItemDataByID = function() end,
        },
        Enum = {
            DamageMeterType = {HealingDone = 2, Deaths = 9},
            SendAddonMessageResult = {Success = 0, AddonMessageThrottle = 3, AddOnMessageLockdown = 11},
        },
        GetCursorPosition = function() return 400, 300 end,
        CookieLockDB = saved, CookieLockAccountDB = account,
    }

    env.CreateFrame = function(kind, _, parent, template)
        local frame = newWidget(kind, parent, template)
        frame.world = world
        world.frames[#world.frames + 1] = frame
        if parent and parent.children then parent.children[#parent.children + 1] = frame end
        return frame
    end
    env.C_Timer = {
        After = function(delay, run) world.timers[#world.timers + 1] = {at = world.now + delay, run = run} end,
        NewTicker = function(_, run) world.tickers[#world.tickers + 1] = run end,
    }

    local function meterCall(build)
        return function(...)
            if world.meterHidden then return HIDDEN end
            return build(...)
        end
    end
    env.C_DamageMeter = {
        GetAvailableCombatSessions = function()
            local list = {}
            for id in pairs(world.meter) do list[#list + 1] = {sessionID = id, name = "Pull"} end
            return list
        end,
        GetCombatSessionFromID = meterCall(function(id, kind)
            local sources = {}
            for guid in pairs(world.meter[id][kind == 9 and "deaths" or "uses"]) do
                sources[#sources + 1] = {sourceGUID = guid}
            end
            return {combatSources = sources}
        end),
        GetCombatSessionSourceFromID = meterCall(function(id, _, guid)
            return {combatSpells = {
                {spellID = 1, totalAmount = 50}, {spellID = 5555, totalAmount = world.meter[id].uses[guid]},
            }}
        end),
    }

    local category = {GetID = function() return 7 end}
    env.Settings = {
        RegisterCanvasLayoutCategory = function(frame, name)
            assert(frame.OnRefresh and frame.OnCommit and frame.OnDefault and name == "CookieLock")
            return category
        end,
        RegisterAddOnCategory = function() world.settingsRegistered = true end,
        OpenToCategory = function(id) world.openedCategory = id end,
    }

    -- Anything the addon reads that isn't above, or writes by accident, fails.
    for name, value in pairs(_G) do
        if env[name] == nil then env[name] = value end
    end
    setmetatable(env, {
        __index = function(_, name)
            if not mayBeMissing(name) then error("unknown global: " .. name, 2) end
        end,
        __newindex = function(t, name, value)
            if not mayBeMissing(name) then error("accidental global: " .. name, 2) end
            rawset(t, name, value)
        end,
    })
    env._G = env

    local ns = {}
    for line in io.lines(T.root .. "CookieLock/CookieLock.toc") do
        local file = line:match("^([%w]+%.lua)")
        if file then
            local path, chunk = T.root .. "CookieLock/" .. file, nil
            if setfenv then
                chunk = setfenv(assert(loadfile(path)), env)
            else
                chunk = assert(loadfile(path, "t", env))
            end
            chunk("CookieLock", ns)
        end
    end
    world.ns, world.env = ns, env

    function world.fire(event, ...)
        for _, frame in ipairs(world.frames) do
            if frame.events[event] then frame.scripts.OnEvent(frame, event, ...) end
        end
        world.run()
    end
    function world.run()
        local waiting = world.timers
        world.timers = {}
        for _, timer in ipairs(waiting) do
            if timer.at <= world.now then timer.run() else world.timers[#world.timers + 1] = timer end
        end
    end
    function world.wait(seconds)
        for _ = 1, seconds do
            world.now = world.now + 1
            world.room = math.min(10, world.room + 1)
            for _, tick in ipairs(world.tickers) do tick() end
            world.run()
        end
    end
    function world.slash(text)
        env.SlashCmdList.COOKIELOCK(text)
        world.run()
    end
    function world.click(frame, button)
        frame.scripts.OnClick(frame, button or "LeftButton")
        world.run()
    end
    -- The settings window shows our page.
    function world.openSettings()
        ns.Settings.frame:Show()
        ns.Settings.frame.scripts.OnShow(ns.Settings.frame)
        ns.Settings.frame.OnRefresh()
    end
    -- world.settings.scale(80) changes a setting.
    world.settings = setmetatable({}, {__index = function(_, key)
        return function(value)
            ns.Settings:Set(key, value)
            world.run()
        end
    end})
    function world.showIgnored()
        world.openSettings()
        world.click(ns.Settings.ignoredList)
    end
    -- What the open menu offers, by its text.
    function world.menu()
        assert(ns.Menu:IsOpen(), "no menu is open")
        local byText = {title = ns.Menu.items[1].title, first = ns.Menu.items[1].text}
        for index, item in ipairs(ns.Menu.items) do
            if item.text then byText[item.text] = ns.Menu.rows[index] end
        end
        return byText
    end
    -- The mouse moves onto a name, and clicks whatever is on top of it.
    function world.clickName(row, button)
        local window = ns.Window
        if row.scripts.OnEnter then row.scripts.OnEnter(row) end
        if window.covered ~= row then return world.click(row, button) end
        local cover = window.cover
        row.scripts.OnLeave(row)
        cover.scripts.OnEnter(cover)
        if button ~= "RightButton" then
            assert(cover.attributes.type1 == "spell")
            world.casts[#world.casts + 1] = cover.attributes.spell1
        end
        cover.scripts.PostClick(cover, button or "LeftButton")
        world.run()
    end
    -- The game sends the event first and locks protected frames right after.
    function world.enterCombat()
        for _, frame in ipairs(world.frames) do
            if frame.events.PLAYER_REGEN_DISABLED then
                frame.scripts.OnEvent(frame, "PLAYER_REGEN_DISABLED")
            end
        end
        world.lockdown = true
        world.run()
    end
    function world.leaveCombat()
        world.lockdown = false
        world.fire("PLAYER_REGEN_ENABLED")
    end
    -- One whole pull. uses: guid -> healing, deaths: guid -> true.
    -- The meter has the new session before your own fight starts, as when the
    -- tank gets into combat first.
    function world.pull(id, uses, deaths)
        world.meter[id] = {uses = uses or {}, deaths = deaths or {}}
        world.enterCombat()
        world.wait(30)
        world.leaveCombat()
    end
    -- A trade window opens, whoever started it.
    function world.openTrade(guid)
        world.tradeWith, world.tradeSlots = guid, {}
        world.fire("TRADE_SHOW")
        if world.tradeSlots[1] then world.fire("TRADE_PLAYER_ITEM_CHANGED", 1) end
        return world.tradeSlots[1]
    end
    function world.closeTrade()
        world.tradeSlots = {}
        world.fire("TRADE_CLOSED")
        world.tradeWith = nil
        world.wait(5)
    end
    -- Opens a trade, puts items in, and ends it with the given message.
    function world.trade(guid, items, event, message)
        world.tradeWith, world.tradeSlots = guid, {}
        world.fire("TRADE_SHOW")
        world.tradeSlots = items
        world.fire("TRADE_PLAYER_ITEM_CHANGED", 1)
        world.fire("TRADE_ACCEPT_UPDATE", 1, 0)
        world.fire("TRADE_ACCEPT_UPDATE", 1, 1)
        world.tradeSlots = {}
        world.fire(event, 1, message)
        world.fire("TRADE_CLOSED")
        world.tradeWith = nil
        world.wait(5)
    end

    world.fire("ADDON_LOADED", "CookieLock")
    world.fire("PLAYER_ENTERING_WORLD", saved == nil, saved ~= nil)
    return world
end

return Fake
