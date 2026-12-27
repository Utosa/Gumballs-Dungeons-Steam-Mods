-- Build 25202915. Keep the same outfit from the first quote through the last
-- purchase. Only the main shop window owns the session, never its detail forms.
local Loadout = require("gl05/A/GASLoadout")
local Title = require("gl05/A/GASTitle")
local M = {}
local session, serial, confirmed = nil, 0, true
function M.active() return session~=nil end
function M.confirmed() return confirmed end

local function balance()
    local ok,n=pcall(function() return ME.user.dbase:query("search_point",0) end)
    return ok and type(n)=="number" and n or "?"
end

function M.finish(reason)
    local p=session
    if not p or p.closing then return end
    if p.applying then p.cancel=reason;return end
    p.closing=true
    local ok,restored=pcall(Loadout.restore,p.rows,p.valid,p.log)
    local clean=ok and restored and not p.inconsistent
    if not clean then confirmed=false end
    p.log("END "..reason.." sp_open="..p.sp.." sp_close="..balance()
        ..(clean and " RESTORE_OK" or " RESTORE_UNCONFIRMED"))
    session=nil
    if not clean then
        pcall(alert,"商店换装未能确认恢复，已暂停自动换装。请检查装备栏和背包。",false)
    end
end

function M.blocksDoor()
    local p=session
    if not p then return false end
    if not p.applying and not p.closing and p.created then
        local ok,open=pcall(function() return UIMgr.getCurrentScene():isOpen("UIDungeonShop") end)
        if ok and open==false then M.finish("missing_form") end
    end
    return true
end

-- Inspect the recorded shelf only. Never draw stock, quote an item or check
-- affordability here: equipping can make a previously unaffordable item viable.
local function eligible(key)
    local shelf=DungeonShopM.getSellGoodsByType(key)
    if type(shelf)~="table" then return false end
    for _,row in pairs(shelf) do
        if not row.soldOut and not row.extort and row.goodsId then
            local price=DungeonShopM.query(row.goodsId,"price")
            if type(price)=="table" and price[1]==2 and price[2]=="search_point"
                and type(price[3])=="number" and price[3]>0 then return true end
        end
    end
    return false
end

function M.install(state,write,playing,blocked)
    local grid,shop=UIGrid,UIDungeonShop
    local open,create=grid.openShop,shop.create
    assert(debug.getinfo(open,"S").linedefined==2947 and debug.getinfo(create,"S").linedefined==1
        and debug.getinfo(shop.ctor,"S").linedefined==2,"unexpected shop UI")
    local function log(s) write("SHOP_"..s) end
    local observed=false
    local function observe()
        if observed or not event.BUY_DUNGEON_GOODS then return end
        EventMgr.register("GAS_Shop",event.BUY_DUNGEON_GOODS,function(data)
            local p=session
            if p and type(data)=="table" and data.pos==p.pos and data.shopType==p.key
                and type(data.cost)=="table" and data.cost[2]=="search_point" then
                log("BUY goods="..tostring(data.goodsId).." sp="..tostring(data.cost[3]).." balance="..balance())
            end
        end)
        observed=true
    end
    local function prepare(p,config,pos,kind)
        if not confirmed or blocked() or ME.dummy or not playing() then return "blocked" end
        if not DungeonGuideM.isGuideFinished() then return "guide" end
        local cell=DungeonM.getGridByPos(pos)
        if not cell or cell.shopType~=kind then return "grid" end
        local key=kind..pos
        if not eligible(key) then return "no_sp_goods" end
        local user,dungeon,id,floor=ME.user,DungeonM.getDungeonContainer(),DungeonM.getDungeonId(),DungeonM.currentLayer()
        if not dungeon or id<=0 or floor<1 then return "layer" end
        local function valid()
            return ME.user==user and DungeonM.getDungeonContainer()==dungeon and DungeonM.getDungeonId()==id
                and DungeonM.currentLayer()==floor and not ME.dummy and playing()
        end
        local rows,skip=Loadout.plan(config,log)
        if not rows then return skip end
        Title.guardExit(log)
        local observedOK,err=pcall(observe)
        if not observedOK then log("RECEIPT_UNAVAILABLE "..tostring(err)) end
        -- Prepare the lifetime listener before the first equipment change.
        local node=cc.Node:create()
        node:registerScriptHandler(function(phase)
            if session==p and (phase=="exit" or phase=="cleanup") then M.finish(phase) end
        end)
        p.rows,p.valid,p.log,p.sp=rows,valid,log,balance()
        p.pos,p.key,p.node,p.applying=pos,key,node,true
        serial=serial+1
        session=p
        log("BEGIN type="..kind.." pos="..pos.." floor="..floor.." sp="..p.sp)
        local ready,why=Loadout.apply(rows,function() return not p.cancel and valid() end,log)
        p.applying=false
        if not ready then
            p.inconsistent=why:match("^inconsistent_result")
            log("EQUIP_FAILED "..why)
            M.finish(p.cancel or "rollback")
        elseif p.cancel then M.finish(p.cancel) end
    end
    local function factory(pos,kind)
        local config=state.shop
        if not config or not config.enabled or session then return create(pos,kind) end
        local p={}
        local ok,why=pcall(prepare,p,config,pos,kind)
        if not ok then
            log("PREPARE_ERROR "..tostring(why))
            if session==p then p.applying=false;M.finish("exception") end
        elseif why then log("SKIP "..why) end
        if session~=p then return create(pos,kind) end
        local made,form=pcall(create,pos,kind)
        if not made or not form then
            if session==p then M.finish("create_failed") end
            if not made then error(form,0) end
            return form
        end
        if session==p then
            local attached,err=pcall(function() form:addChild(p.node) end)
            p.node=nil
            if not attached then
                M.finish("attach_failed")
                -- Do not display a stale discounted quote or invoke create twice.
                log("ATTACH_ERROR "..tostring(err))
                form:initData()
                form:redraw()
            else
                p.created=true
                log("READY")
                if type(form.data)=="table" then
                    for _,r in ipairs(form.data) do
                        if type(r)=="table" and r[4]=="search_point" then
                            log("QUOTE goods="..tostring(r[2]).." sp="..tostring(r[5]))
                        end
                    end
                end
            end
        end
        return form
    end
    local function openGrid(self)
        if not session and not (state.shop and state.shop.enabled) then return open(self) end
        if session then M.blocksDoor() end
        local before=session
        local ok,result=pcall(open,self)
        if not ok then
            if session and session~=before then M.finish("open_failed") end
            error(result,0)
        end
        if session and session~=before then M.blocksDoor() end
        return result
    end
    shop.create,grid.openShop=factory,openGrid
    log(not state.shop and ("CONFIG_ERROR "..tostring(state.shopError))
        or state.shop.enabled and "HOOK_SET" or "HOOK_STANDBY")
    return function()
        return UIDungeonShop==shop and shop.create==factory and UIGrid==grid and grid.openShop==openGrid,serial
    end
end
return M
