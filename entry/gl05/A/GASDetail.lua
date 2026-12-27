-- Read data and format descriptions only. The native equipment forms also
-- install gameplay callbacks (including merge), even in SHOW mode.
local M={}
local function read(fn,...)
    if type(fn)~="function" then return end
    local ok,value=pcall(fn,...)
    if ok then return value end
end
local function plain(s)
    if type(s)~="string" or s:match("^formula_") or s:match("^script_") then return "" end
    return (s:gsub("%[[%a#%d%-]+%]",""):gsub("\r",""):match("^%s*(.-)%s*$"))
end

function M.describe(e,item)
    local id=item.id
    local info=ItemM.query(id) or {}
    local eq=EquipM.query(id) or {}
    local held=e.inside and e.bag[id]~=nil
    local artifact=(ITEM_TYPE_ARTIFACT~=nil and info.type==ITEM_TYPE_ARTIFACT)
        or read(ArtifactM and ArtifactM.isArtifact,id)
    local result={name=item.name..(item.duplicate and "  #"..id or ""),lines={}}
    local function add(s,style,gap)
        s=plain(s)
        if s~="" then table.insert(result.lines,{text=s,style=style,gap=gap}) end
    end
    local level
    if artifact and held then level=read(ArtifactM and ArtifactM.getArtifactLevel,id) end
    local known=not artifact or (type(level)=="number" and level>=0)
    if held and known then result.rank=read(EquipM.getRealRank,id) end
    if not artifact then result.rank=result.rank or item.rank end
    local desc=plain(read(ItemM.getItemDesc,id))
    add(desc~="" and desc or info.desc,"ink")
    local effect=plain(eq.detail)
    if known and (held or (not artifact and e.inside)) then
        local props=read(EquipM.fetchEquipProp,id)
        if type(props)=="table" and (#props>0 or effect=="") then
            local text=plain(read(EquipM.getEquipPropDesc,props,id,e.bag[id]=="穿戴中"))
            if text~="" then effect=text end
        end
    end
    add(effect,"blue",true)
    local sid=eq.suit
    local suit=sid and sid~=0 and read(SuitM and SuitM.query,sid)
    if suit and type(suit.active)=="table" then
        local members,used,complete={},0,e.inside
        for _,member in ipairs(suit.active) do
            local name=read(ItemM.query,member,"name")
            local slot=read(EquipM.query,member,"type")
            local wearing=e.inside and e.bag[member]=="穿戴中"
            if not name or not slot or slot<1 or slot>9 then complete=false end
            if wearing then used=used+1 end
            members[#members+1]={name=name or ("#"..member),style=wearing and "ink"
                or (e.bag[member] and "green" or "grey")}
        end
        local total=#members
        local caption=suit.name or "套装"
        if complete and total>0 then caption=caption.."("..used.."/"..total..")" end
        add(caption,"red",true)
        for _,m in ipairs(members) do add(m.name,m.style) end
        local text=plain(suit.desc)
        if e.inside and text=="" then
            local props=read(SuitM.calcSuitBaseProp,sid)
            if type(props)=="table" then
                if type(suit.desc)=="string" and suit.desc:match("^formula_") then
                    text=plain(read(FormulaM.invoke,suit.desc:sub(9),suit.desc,props,sid))
                else text=plain(read(EquipM.getEquipPropDesc,props)) end
            end
        end
        local required=complete and read(SuitM.correctActiveSuitCount,total)
        local active=type(required)=="number" and required>0 and used>=required
            and read(SuitM.isForbidSuitProp)==false
        add(text,active and "blue" or "grey",true)
    end
    if artifact and known then
        add("神器等级 "..level,"red",true)
        add(read(ArtifactM.getUpgradePropDesc,id,level),"blue")
    end
    if #result.lines==0 then add("暂无可显示的基础说明","grey") end
    return result
end
return M
