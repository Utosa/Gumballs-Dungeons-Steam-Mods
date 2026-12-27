local Config, Loadout = require("gl05/A/GASConfig"), require("gl05/A/GASLoadout")
local M = {}
M.__index=M
M.slots={"头盔","铠甲","手套","腰带","项链","戒指","鞋子","披风","法宝"}
local defaults={door="9=5234",title="enabled=on\n4=5201\n6=5202\n8=5203\n9=6001"}
defaults.shop=Config.shopDefault

local function held()
    local owned={}
    if DungeonM.getState()~=DUNGEON_GAMING or not ME.user.equipments or not ME.user.items then
        return owned,false
    end
    for id in pairs(ME.user.items) do
        if EquipM.query(id,"type") and ItemM.getAmount(ME.user,id)>0 then owned[id]="背包" end
    end
    for slot=1,9 do
        -- Ownership is independent of the planner’s single-position restriction.
        for pos=1,2 do
            local id=EquipM.getEquip(slot,pos)
            if id then owned[id]="穿戴中" end
        end
    end
    return owned,true
end

function M.new(state)
    local _,data=debug.getupvalue(EquipM.query,1)
    assert(type(data)=="table" and data[5234] and EquipM.query(5234,"type")==9,"equipment data unavailable")
    local ok,bag,inside=pcall(held)
    if not ok then bag,inside={},false end
    local self=setmetatable({state=state,bag=bag,inside=inside,byId={},catalog={}},M)
    for slot=1,9 do self.catalog[slot]={} end
    local seen={}
    for id,row in pairs(data) do
        local slot=row.type
        if self.catalog[slot] and Loadout.eligible(slot,id) then
            local item=ItemM.query(id)
            if item and type(item.name)=="string" and item.name~="" then
                local entry={id=id,name=item.name,rank=tonumber(item.rank),icon=item.icon,slot=slot}
                local key=slot.."|"..entry.name.."|"..tostring(entry.rank)
                if seen[key] then entry.duplicate=true;seen[key].duplicate=true end
                seen[key]=entry
                self.byId[id]=entry
                table.insert(self.catalog[slot],entry)
            end
        end
    end
    assert(self.byId[5234],"localized names unavailable")
    self:select("door")
    return self
end

function M:select(key)
    if self.dirty then return false end
    local current=self.state[key]
    self.key=key
    self.draft=current and assert(Config.parse(Config.encode(current,key~="door"),key~="door"))
        or {enabled=false,mode="partial",slots={}}
    self.slot=key=="door" and 9 or 4
    self.message=current and "" or "配置缺失或有误，请恢复默认"
    return true
end

function M:change()
    self.dirty=true
    self.message=""
end
function M:reset()
    self.draft=assert(Config.parse(defaults[self.key],self.key~="door"))
    self:change()
end
function M:ids(slot)
    for i,r in ipairs(self.draft.slots) do if r.slot==slot then return r.ids,i end end
    return {}
end
function M:clear()
    local _,i=self:ids(self.slot)
    if i then table.remove(self.draft.slots,i); self:change() end
end
function M:remove(index)
    local ids=self:ids(self.slot)
    if not ids[index] then return end
    table.remove(ids,index)
    if #ids==0 then self:clear() end
    self:change()
end
function M:move(index,step)
    local ids=self:ids(self.slot)
    local to=index+step
    if index~=to and ids[index] and ids[to] then
        table.insert(ids,to,table.remove(ids,index))
        self:change()
        return to
    end
end
function M:add(id)
    local item=self.byId[id]
    if not item or item.slot~=self.slot then return end
    local ids,i=self:ids(self.slot)
    for _,other in ipairs(ids) do if other==id then return end end
    if not i then table.insert(self.draft.slots,{slot=self.slot,ids=ids}) end
    table.insert(ids,id)
    self:change()
    return #ids
end
-- "缺" describes ownership only. Unknown items or missing inventory are inconclusive.
function M:missing(slot)
    local ids=self:ids(slot)
    if not self.inside or #ids==0 then return false end
    for _,id in ipairs(ids) do
        if self.bag[id] or not self.byId[id] or self.byId[id].slot~=slot then return false end
    end
    return true
end
function M:search(query)
    local list=self.catalog[self.slot]
    if not list.sorted then
        table.sort(list,function(a,b)
            if (not self.bag[a.id])~=(not self.bag[b.id]) then return self.bag[a.id]~=nil end
            if (a.rank or 0)~=(b.rank or 0) then return (a.rank or 0)>(b.rank or 0) end
            return a.id<b.id
        end)
        list.sorted=true
    end
    local found,used={},{}
    for _,id in ipairs(self:ids(self.slot)) do used[id]=true end
    query=query:match("^%s*(.-)%s*$"):lower()
    for _,item in ipairs(list) do
        if not used[item.id] and item.name:lower():find(query,1,true) then table.insert(found,item) end
    end
    return found
end
function M:save()
    for _,row in ipairs(self.draft.slots) do
        for _,id in ipairs(row.ids) do
            local entry=self.byId[id]
            if not entry or entry.slot~=row.slot then
                self.message=M.slots[row.slot].."有不可用装备，请移除或恢复默认"
                return
            end
        end
    end
    local ok,why=Config.save(self.state,self.key,self.draft)
    if not ok then self.message=why return end
    self.dirty=false
    self.message="已保存，下次触发时生效"
    return true
end
return M
