-- Build 25202915. Only the shared door callback gets this action adapter.
local Loadout = require("gl05/A/GASLoadout")
local Config = require("gl05/A/GASConfig")
local busy = false
local serial, confirmed = 0, true
local Title = require("gl05/A/GASTitle")
local Shop = require("gl05/A/GASShop")

local function playing()
    return not isVerifyClient() and not StatusM.check(ME.user, "PLAYING_RECORD")
        and DungeonM.getState() == DUNGEON_GAMING
        and DungeonM.checkDungeonAction()
end

-- Only the first UIGrid frame identifies the exit. #47 is the accepted
-- unclaimed-boss-box prompt after clickDoorSpecial2 has declined it.
local function doorOrigin()
    local source = debug.getinfo(UIGrid.initDoor, "S").source
    local level = 2
    while true do
        local frame = debug.getinfo(level, "Sl")
        if not frame then return end
        if frame.source == source then
            if frame.currentline == 823 or frame.currentline == 825 then return "normal" end
            if frame.linedefined == 805 and frame.currentline == 807 then return "box" end
            return
        end
        level = level + 1
    end
end

-- isInSpecailLayer short-circuits at Boss, so test overlapping modes first.
local function excluded()
    if ME.dummy or not playing() then return "not_playing" end
    if DungeonInstanceM.isInInstance() then return "instance" end
    if UnrealDungeonM.isInUnreal() then return "unreal" end
    if MisteriousDungeonM.is_in_misterious_dungeon() then return "mystery" end
    if ActivityDungeonM.isInActivityDungeon() then return "activity" end
    if ArenaM.isInArena() then return "arena" end
    if AdventurerVillageM.isInAdventurerVillage() then return "village" end
    if SkyInstanceM.isInSkyInstance() then return "sky_instance" end
end

local function matchesLayer(id, floor, boss)
    return DungeonM.currentLayer() == floor and not excluded()
        and not DungeonM.isCustomizedLayer(id, floor)
        and DungeonBossM.isInBossLayer() == boss
        and DungeonM.isInSpecailLayer() == boss
end

local function plan(config, log)
    local reason = excluded()
    if reason then return nil, reason end
    local origin = doorOrigin()
    if not origin then return nil, "door_source" end
    if DungeonM.isMaxLayer() then return nil, "final_layer" end
    local id, floor = DungeonM.getDungeonId(), DungeonM.currentLayer()
    if id <= 0 or floor < 1 then return nil, "layer_unknown" end
    if DungeonM.isCustomizedLayer(id, floor) then return nil, "custom" end
    if DungeonM.isCustomizedLayer(id, floor + 1) then return nil, "next_custom" end
    local boss = DungeonBossM.isBossLayer(id, floor)
    local nextBoss = DungeonBossM.isBossLayer(id, floor + 1)
    if not matchesLayer(id, floor, boss) then return nil, "layer_mismatch" end
    if origin == "box" and not boss then return nil, "box_source" end
    local door = CombatM.filterByClass(DungeonM.getCurrentDungeon(), GRID_TYPE_DOOR)[1]
    if not door or not door:isOpened() then return nil, "door_closed" end
    local dungeon = DungeonM.getDungeonContainer()
    if not dungeon then return nil, "no_container" end
    local nextFloor,start=DungeonM.nextFloor,DungeonM.startDungeon
    if debug.getinfo(nextFloor,"S").linedefined~=282 or debug.getinfo(start,"S").linedefined~=627
        or getfenv(nextFloor)~=DungeonM then return nil,"unknown_transition" end
    local rows, why = Loadout.plan(config, log)
    if not rows then return nil, why end
    return {user=ME.user, dungeon=dungeon, id=id, floor=floor, rows=rows, nextFloor=nextFloor,start=start,
        boss=boss, nextBoss=nextBoss, origin=origin}
end

-- Build 25202915: nextFloor L301 calls startDungeon(nil,true), then
-- broadcasts DATA_CHANGE and START_NEXT_FLOOR_1. Only intercept that call.
-- This function has no nested closures in this build. Restore its environment
-- before entering any dungeon initialization code, and on all other exits.
local function goThroughDoor(p,afterEntry)
    local nextFloor,go=p.nextFloor,DungeonActionM.go
    local base=getfenv(nextFloor)
    if base~=DungeonM or base.nextFloor~=nextFloor or base.startDungeon~=p.start then return false end
    local start=p.start
    local owner=coroutine.running()
    local env=setmetatable({}, {__index=base,__newindex=base})
    local function detach()
        if getfenv(nextFloor)==env then setfenv(nextFloor,base) end
    end
    local function finish(...)
        afterEntry()
        return ...
    end
    local function enter(...)
        local caller=debug.getinfo(2,"fl")
        local action=debug.getinfo(3,"f")
        local scope=debug.getinfo(5,"f")
        if coroutine.running()~=owner or not caller or caller.func~=nextFloor
            or caller.currentline~=301 or not action or action.func~=go
            or not scope or scope.func~=goThroughDoor or getfenv(nextFloor)~=env
            or select("#",...)~=2 or (...)~=nil or select(2,...)~=true then
            return base.startDungeon(...)
        end
        detach()
        if base.startDungeon~=start then return base.startDungeon(...) end
        return finish(start(...))
    end
    rawset(env,"startDungeon",enter)
    setfenv(nextFloor,env)
    local ok,result=pcall(go,"next_floor")
    detach()
    if not ok then error(result,0) end
    return result
end

local function descend(config, log)
    local checked, p, reason = pcall(plan, config, log)
    if not checked or not p then
        log(checked and ("SKIP " .. tostring(reason)) or ("PRECHECK_ERROR " .. tostring(p)))
        return DungeonActionM.go("next_floor")
    end

    log("ROUTE " .. (p.boss and "boss" or "normal") .. "->"
        .. (p.nextBoss and "boss" or "normal") .. " via=" .. p.origin)
    local floor, boss = p.floor, p.boss
    local function validAt(layer,isBoss)
        return ME.user == p.user and DungeonM.getDungeonContainer() == p.dungeon
            and DungeonM.getDungeonId() == p.id and matchesLayer(p.id,layer,isBoss)
    end
    local function valid() return validAt(floor,boss) end
    local attempted,cleaned,restored=false
    local function restore()
        attempted=true
        cleaned,restored=pcall(Loadout.restore,p.rows,valid,log)
    end
    local function afterEntry()
        local checked,match=pcall(validAt,p.floor+1,p.nextBoss)
        if not checked or not match then return end
        floor,boss=p.floor+1,p.nextBoss
        restore()
        log("ENTRY_RESTORE "..floor.." "..(cleaned and restored and "ok" or "unconfirmed"))
    end
    local function verify()
        if not valid() then return false end
        for _,row in ipairs(p.rows) do
            if EquipM.getEquip(row.slot,1)~=row.old then return false end
        end
        return true
    end

    local applied, ready, failure = pcall(Loadout.apply, p.rows, valid, log)
    local ok, result
    if applied and ready then
        ok, result = pcall(goThroughDoor, p, afterEntry)
        log("DOOR_RESULT " .. (ok and tostring(result) or "error"))
        if ok and result == true then floor, boss = p.floor + 1, p.nextBoss end
    else
        log("EQUIP_FAILED " .. tostring(applied and failure or ready))
    end

    local missed = not attempted and ok and result==true
    if not attempted then
        if missed then log("ENTRY_RESTORE_MISSED check save") end
        restore()
    else
        -- Do not retry a refused, partial or throwing restore after sampling.
        local verified,match=pcall(verify)
        restored=restored and verified and match
    end
    if applied and not ready and failure:match("^inconsistent_result") then
        restored = false
    end
    if not cleaned or not restored then
        confirmed = false
        log("RESTORE_UNCONFIRMED check equipment")
        pcall(alert, "自动换装未能确认恢复，请检查装备栏和背包。", false)
    elseif missed then
        confirmed = false
        log("RESTORE_LATE SAVE_UNCONFIRMED")
        pcall(alert, "装备已换回，但未能确认存档中的装备，请检查后再保存。", false)
    elseif ok and result == true then
        log("RESTORE_OK")
    else
        log("ROLLBACK_OK")
    end
    if not applied then error(ready, 0) end
    if not ready then
        -- A clean native refusal can continue with the original outfit.
        -- Never send another door action after an attempted transition.
        if cleaned and restored and (failure:match("^rejected") or failure == "recheck_failed") then
            log("FALLBACK original")
            return DungeonActionM.go("next_floor")
        end
        return false
    end
    if not ok then error(result, 0) end
    return result
end

local function install(main, log)
    local register = main.registerEventCallback
    assert(debug.getinfo(register, "S").linedefined == 703
        and debug.getinfo(UIGrid.initDoor, "S").linedefined == 635, "unexpected UI version")
    local base = getfenv(register)
    if rawget(base, "__gasRegister") == register then
        log("HOOK_ALREADY_SET")
        return
    end
    local state = Config.start()
    local okUI, uiError = pcall(function() require("gl05/A/GASMenu").install(log,state) end)
    if not okUI then log("UI_DISABLED " .. tostring(uiError)) end
    local menu = UISystemSetting and UISystemSetting.initSystemItem
    local function titleBlocked() return busy or Shop.active() or not Shop.confirmed() end
    local ok, readTitle = pcall(Title.install, main, log, excluded, matchesLayer, titleBlocked, state, Shop.finish)
    if not ok then log("TITLE_DISABLED " .. tostring(readTitle)) end
    if not state.door then
        log("CONFIG_ERROR " .. tostring(state.doorError) .. " inactive")
    elseif not state.door.enabled then log("CONFIG_OFF")
    else log("CONFIG_OK mode=" .. state.door.mode .. " slots=" .. #state.door.slots) end
    -- The game creates #286 and then #285 here. They inherit the local
    -- environment. No modification to EventMgr, _G or DungeonActionM.go.
    local actions = setmetatable({}, {__index=function(_, k) return base.DungeonActionM[k] end})
    function actions.go(cmd, ...)
        if cmd ~= "next_floor" then return base.DungeonActionM.go(cmd, ...) end
        local caller = debug.getinfo(2, "S")
        if select("#", ...) ~= 0 or not caller or caller.linedefined ~= 1320 then
            log("DOOR_BYPASS unexpected caller or arguments")
            return base.DungeonActionM.go(cmd, ...)
        end
        if busy then log("REENTRY_BLOCKED") return false end
        if Shop.blocksDoor() then log("DOOR_BLOCKED shop_active") return false end
        if Title.blocksDoor() then log("DOOR_BLOCKED title_active") return false end
        if not Shop.confirmed() then return base.DungeonActionM.go(cmd, ...) end
        local config = state.door
        if not config or not config.enabled then return base.DungeonActionM.go(cmd, ...) end
        log("DOOR_CALLBACK next_floor")
        if base.UIDungeonMain ~= main or main.registerEventCallback ~= register
            or getfenv(register).DungeonActionM ~= actions then
            log("HOOK_CHANGED class_or_method")
            return base.DungeonActionM.go(cmd, ...)
        end
        busy = true
        serial = serial + 1
        local ok, result = pcall(descend, config, log)
        busy = false
        if not ok then
            confirmed = false
            log("DOOR_ERROR restore status unknown")
            error(result, 0)
        end
        return result
    end
    -- Observe the native registration returning, not just setfenv succeeding.
    local events = setmetatable({}, {
        __index=function(_, k) return base.EventMgr[k] end,
        __newindex=function(_, k, value) base.EventMgr[k] = value end
    })
    -- Never keep an obsolete form alive through its event callback.
    local registered = setmetatable({}, {__mode="v"})
    local function observeRegistration(owner, id, callback, ...)
        if owner ~= "UIDungeonMain" or id ~= base.event.TRY_ENTER_NEXT_FLOOR then
            return base.EventMgr.register(owner, id, callback, ...)
        end
        registered[1] = nil
        local result = base.EventMgr.register(owner, id, callback, ...)
        local current = base.UIDungeonMain == main and main.registerEventCallback == register
        if current and getfenv(callback).DungeonActionM == actions then
            registered[1] = callback
            log("HOOK_REGISTERED TRY_ENTER_NEXT_FLOOR")
        else
            log("HOOK_CHANGED registration")
        end
        return result
    end
    rawset(events, "register", observeRegistration)
    local env = {DungeonActionM=actions, EventMgr=events, __gasRegister=register}
    setfenv(register, setmetatable(env, {__index=base, __newindex=base}))
    assert(getfenv(register) == env, "UI environment not retained")
    log("HOOK_SET door")
    assert(okUI and ok and type(readTitle)=="function", "incomplete settings or title hooks")
    local readShop = Shop.install(state, log, playing, function()
        return busy or Title.active() or not confirmed or not Title.confirmed()
    end)
    local go = actions.go
    -- Fresh scalar snapshot. A normal idle transition cannot clear a failed
    -- restore. The serial also spans sessions that fit between two samples.
    return function()
        local titleOK, exit, titleSerial, titleConfirmed = readTitle()
        local shopOK,shopSerial=readShop()
        local active = Title.active() or Shop.active()
        local callback = registered[1]
        local doorOK = callback~=nil and getfenv(callback)==env and UIDungeonMain==main
            and main.registerEventCallback==register and getfenv(register)==env
            and env.__gasRegister==register and env.DungeonActionM==actions and actions.go==go
            and env.EventMgr==events and events.register==observeRegistration
        local menuOK = UISystemSetting~=nil and UISystemSetting.initSystemItem==menu
        local configOK = state.door~=nil and state.title~=nil and state.shop~=nil
        return {serial=serial+titleSerial+shopSerial, busy=busy or active,
            restored=confirmed and titleConfirmed and Shop.confirmed() and not busy and not active,
            healthy=doorOK and titleOK and shopOK and menuOK and configOK,
            door=busy, title=Title.active(), shop=Shop.active(), shopHook=shopOK,
            doorHook=doorOK, titleHook=titleOK, menuHook=menuOK,
            config=configOK, exit=exit}
    end
end
return {install=install}
