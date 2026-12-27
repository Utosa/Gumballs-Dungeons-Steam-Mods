-- Build 25202915. Only UIDungeonMain's two input handlers see the factory proxy.
local Loadout = require("gl05/A/GASLoadout")
local M = {}
local session, guardedMgr
local guardedPause, guardedLeave
local serial, confirmed, damaged = 0, true, false
local closeShop=function() end
function M.active() return session ~= nil end
function M.confirmed() return confirmed end

local function balance()
    local ok, n = pcall(function() return ME.user.dbase:query("search_point", 0) end)
    return ok and type(n) == "number" and n or "?"
end

local function finish(reason)
    local p = session
    if not p or p.closing then return end
    if p.applying then p.cancel = reason return end
    p.closing = true
    local ok, restored = pcall(Loadout.restore, p.rows, p.valid, p.log)
    local success = ok and restored and not p.inconsistent
    if not success then confirmed = false end
    p.log("END " .. reason .. " sp_open=" .. p.sp .. " sp_close="
        .. (ME and ME.user == p.user and balance() or "?") .. " "
        .. (success and "RESTORE_OK" or "RESTORE_UNCONFIRMED")
        .. (ok and "" or " error=" .. tostring(restored)))
    session = nil
    if not success then
        pcall(alert, "称号换装未能确认恢复，请检查装备栏和背包。", false)
    end
end

-- The native scene stores the parent even when a detail dialog has focus.
-- If removal did not deliver exit/cleanup, consume this click to recover.
function M.blocksDoor()
    if not session then return false end
    if not session.applying and not session.closing then
        local ok, open = pcall(function()
            return UIMgr.getCurrentScene():isOpen("UIHeroAttrib")
        end)
        if ok and open == false then finish("missing_form") end
    end
    return true
end

-- UIDungeonMgr loads UIDungeonMain before defining itself. Defer until the
-- first form is created. Restore before the native pause / leave action.
local function guardExit(log)
    local mgr = UIDungeonMgr
    if mgr == guardedMgr and mgr then
        assert(mgr.pauseDungeon==guardedPause and mgr.leaveDungeon==guardedLeave, "exit guard lost")
        return
    end
    local pause, leave = mgr.pauseDungeon, mgr.leaveDungeon
    assert(debug.getinfo(pause, "S").linedefined == 159
        and debug.getinfo(leave, "S").linedefined == 151, "unexpected dungeon manager")
    mgr.pauseDungeon = function(...)
        closeShop("pause")
        finish("pause")
        return pause(...)
    end
    mgr.leaveDungeon = function(...)
        closeShop("leave")
        finish("leave")
        return leave(...)
    end
    guardedMgr = mgr
    guardedPause, guardedLeave = mgr.pauseDungeon, mgr.leaveDungeon
    log("EXIT_GUARD_SET")
    -- Read-only evidence. The event identifies the attribute, not the reason.
    EventMgr.register("GAS_Title", event.COST_ATTRIB, function(data)
        if session and session.user == ME.user and type(data) == "table"
            and data.cost == "search_point" and type(data.search_point) == "number" then
            session.log("COST_ATTRIB sp=" .. data.search_point .. " balance=" .. balance())
        end
    end)
end
M.guardExit=guardExit

local function enter(form, token, config, log, excluded, matchesLayer, doorBusy)
    if session then
        if session.closing then return end
        if session.valid() then
            local first = not session.owners[token]
            session.owners[token] = true
            if first and session.applying then session.cancel = "overlap" end
            log("REUSE")
            return
        end
        finish("stale")
        return
    end
    if not config or not config.enabled then return end
    if doorBusy() then log("SKIP door_active") return end
    local why = excluded()
    if why then log("SKIP " .. why) return end
    if not form.pet or form.pet ~= ME.user:getActivePet() or ME.user.forbidToLearnSkill == true
        or CJDungeonM.isInCJDungeon() or form:needLock()
        or not DungeonGuideM.isGuideFinished() then log("SKIP locked") return end
    local id, floor = DungeonM.getDungeonId(), DungeonM.currentLayer()
    local boss, dungeon = DungeonBossM.isInBossLayer(), DungeonM.getDungeonContainer()
    if not dungeon or id <= 0 or floor < 1 or not matchesLayer(id, floor, boss) then
        log("SKIP layer") return
    end
    local user = ME.user
    local function valid()
        return ME.user == user and DungeonM.getDungeonContainer() == dungeon
            and DungeonM.getDungeonId() == id and matchesLayer(id, floor, boss)
    end
    local p = {user=user, valid=valid, owners={[token]=true}, rows={}, applying=true,
        log=log, sp=balance()}
    session = p
    serial = serial + 1
    log("BEGIN floor=" .. floor .. " sp=" .. p.sp)
    local rows, skip = Loadout.plan(config, log, function(slot, old, target)
        log("PLAN slot=" .. slot .. " old=" .. (old or "empty")
            .. " target=" .. (target or "keep"))
    end)
    if rows and not p.cancel then
        p.rows = rows
        local function canApply() return not p.cancel and valid() end
        local ok, failure = Loadout.apply(rows, canApply, log)
        if not ok then
            p.inconsistent = failure:match("^inconsistent_result")
            log("EQUIP_FAILED " .. failure)
            p.cancel = p.cancel or "rollback"
        elseif not p.cancel then
            -- ctor already drew the panel. Re-evaluate the learn hint and
            -- displayed attributes once, before any detail can be opened.
            form:redraw()
            log("READY")
        end
    elseif skip then
        log("SKIP " .. skip)
    end
    p.applying = false
    if p.cancel then finish(p.cancel) end
end

local function attach(form, config, log, excluded, matchesLayer, doorBusy)
    guardExit(log)
    -- Separate inert child: never replace the native layer's script handler.
    local node, token = cc.Node:create(), {}
    node:registerScriptHandler(function(eventName)
        if eventName == "enter" then
            local ok, err = pcall(enter, form, token, config, log, excluded, matchesLayer, doorBusy)
            if not ok then
                confirmed = false
                log("ERROR " .. tostring(err))
                if session and session.owners[token] then
                    session.applying = false
                    finish("exception")
                end
            end
        elseif eventName == "exit" or eventName == "cleanup" then
            if session and session.owners[token] then
                session.owners[token] = nil
                if not next(session.owners) then finish(eventName) end
            end
        end
    end)
    form:addChild(node)
end

-- Observe only values the native detail views already request. CareerM,
-- the purchase callbacks and the cost/bonus functions remain untouched.
local function observe(fn, method, kind)
    local base = getfenv(fn)
    if rawget(base, "__gasQuote") then return end
    local proxy = setmetatable({}, {__index=function(_, k) return base.CareerM[k] end})
    proxy[method] = function(pet, id)
        local cost = base.CareerM[method](pet, id)
        if session and type(cost) == "table" and type(cost.search_point) == "number" then
            session.log("QUOTE " .. kind .. " id=" .. tostring(id) .. " sp=" .. cost.search_point
                .. " balance=" .. balance())
        end
        return cost
    end
    setfenv(fn, setmetatable({CareerM=proxy, __gasQuote=true}, {__index=base, __newindex=base}))
end

function M.install(main, write, excluded, matchesLayer, doorBusy, state, finishShop)
    closeShop = finishShop or function() end
    local initial = state.title
    if not initial then write("TITLE_CONFIG_ERROR " .. state.titleError)
    elseif not initial.enabled then write("TITLE_OFF") end
    local touch, key = main.registerTouchEvent, main.registerKeyEventHandler
    if rawget(getfenv(touch), "__gasTitle") then return end
    local hero = UIHeroAttrib
    assert(debug.getinfo(touch,"S").linedefined == 595 and debug.getinfo(key,"S").linedefined == 172
        and debug.getinfo(hero.ctor,"S").linedefined == 3
        and debug.getinfo(hero.registerEventCallback,"S").linedefined == 7, "unexpected title UI")
    local function log(msg) write("TITLE_" .. msg) end
    local proxy = setmetatable({}, {__index=hero})
    function proxy.create(...)
        local form = UIHeroAttrib.create(...)
        if main ~= UIDungeonMain or hero ~= UIHeroAttrib then damaged=true; log("UI_CHANGED") return form end
        local config = state.title
        if not session and (not config or not config.enabled) then return form end
        local ok, why = pcall(attach, form, config, log, excluded, matchesLayer, doorBusy)
        if not ok then damaged=true; log("ATTACH_FAILED " .. tostring(why)) end
        return form
    end
    for _, fn in ipairs({touch, key}) do
        local base = getfenv(fn)
        setfenv(fn, setmetatable({UIHeroAttrib=proxy, __gasTitle=true}, {__index=base, __newindex=base}))
    end
    if initial and initial.enabled then
        log("HOOK_SET mode=" .. initial.mode .. " slots=" .. #initial.slots)
    else log("HOOK_STANDBY") end
    local ok, why = pcall(function()
        observe(UISkillLearn.redrawSelectSkill, "calcJoinCost", "learn")
        observe(UISkillUpgrade.redrawSkillDetail, "calcUpgradeCost", "upgrade")
        observe(UISkillUpgradeSub.redrawSkillInfo, "calcUpgradeCost", "feature")
    end)
    if not ok then log("QUOTE_UNAVAILABLE " .. tostring(why)) end
    local factory = proxy.create
    local function intact(fn)
        local env = getfenv(fn)
        return rawget(env,"__gasTitle")==true and rawget(env,"UIHeroAttrib")==proxy
    end
    return function()
        -- No window queries or recovery here. A dormant exit guard is expected
        -- before the first enabled title form, never during an active session.
        local exit = "deferred"
        if guardedMgr then
            exit = guardedMgr==UIDungeonMgr and guardedMgr.pauseDungeon==guardedPause
                and guardedMgr.leaveDungeon==guardedLeave and "ready" or "lost"
        end
        local healthy = not damaged and hero==UIHeroAttrib and proxy.create==factory
            and main.registerTouchEvent==touch and main.registerKeyEventHandler==key
            and intact(touch) and intact(key) and exit~="lost" and (not session or exit=="ready")
        return healthy, exit, serial, confirmed
    end
end
return M
