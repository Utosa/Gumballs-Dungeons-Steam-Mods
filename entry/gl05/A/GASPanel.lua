-- B editor, 620 x 900 logical points. The surrounding settings form owns back/exit.
local Editor,List,Detail=require("gl05/A/GASEditor"),require("gl05/A/GASList"),require("gl05/A/GASDetail")
local M={}
local colors={ink={72,42,25},red={148,47,24},tan={133,82,39},cream={255,239,183},
    blue={43,96,164},green={28,113,62},grey={128,107,89},dark={47,26,16},gold={234,181,94}}
local function color(k) return cc.c3b(unpack(colors[k])) end
local function block(parent,x,y,w,h,k,alpha)
    local t=ccui.Layout:create()
    t:setAnchorPoint(cc.p(.5,.5))
    t:setPosition(x,y);t:setContentSize(cc.size(w,h))
    if k then
        t:setBackGroundColorType(ccui.LayoutBackGroundColorType.solid)
        t:setBackGroundColor(color(k))
        if alpha then t:setBackGroundColorOpacity(alpha) end
    end
    parent:addChild(t)
    return t
end
local function text(parent,s,x,y,size,k,max,left)
    local t=ccui.Text:create()
    t:setFontName("fonts/simhei.ttf");t:setFontSize(size);t:setString(s)
    t:setColor(color(k or "ink"))
    if left then t:setAnchorPoint(cc.p(0,.5)) end
    t:setPosition(x,y)
    local width=t:getContentSize().width
    if max and width>max then t:setScale(max/width) end
    parent:addChild(t)
    return t
end
local function pic(parent,path,x,y,w,h)
    local t=ccui.ImageView:create()
    t:loadTexture(path);t:ignoreContentAdaptWithSize(false)
    t:setContentSize(cc.size(w,h));t:setPosition(x,y)
    parent:addChild(t)
    return t
end
local function ui(parent,id,x,y,w,h)
    return pic(parent,"images/ui/"..id..".png",x,y,w,h)
end
local function paper(parent,x,y,w,h)
    -- The native asset is one quadrant, with torn edges at the top and left.
    for i=-1,1,2 do for j=-1,1,2 do
        local t=ui(parent,"common_bg/bg_paper_large",x+i*w/4,y+j*h/4,w/2+1,h/2+1)
        if i==1 then t:setScaleX(-1) end
        if j==-1 then t:setScaleY(-1) end
    end end
end
local function framed(p,s,x,y,z,w)
    text(p,s,x+1,y-2,z,"dark",w);text(p,s,x,y,z,"cream",w)
end
local function rule(p,x,y,w)
    block(p,x,y,w,1,"tan",110);block(p,x,y-1,w,1,"cream",180)
end
local function icon(p,item,x,y,size)
    ui(p,"frame/frame_wood",x,y,size,size)
    if item and item.icon then pic(p,getItemIconPath(item.icon),x,y,size*.85,size*.85) end
end
-- Wrap only at UTF-8 character boundaries. Non-ASCII glyphs reserve a full em.
local function wrap(s,em)
    local lines,line,len={},"",0
    for c in s:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        local width=c:byte()<128 and .55 or 1
        if c=="\n" or len+width>em then
            lines[#lines+1]=line;line,len="",0
        end
        if c~="\n" then line,len=line..c,len+width end
    end
    if line~="" then lines[#lines+1]=line end
    return lines
end
local function info(p,e,item,x,y,w,chooser)
    if not item then text(p,"不可用",x,y,20,"red",w,true);return end
    local lines=wrap(item.name,math.floor(w/22))
    local two=#lines>1
    text(p,two and lines[1] or item.name,x,y+(two and 25 or 12),22,"ink",w,true)
    if two then text(p,table.concat(lines,"",2),x,y+2,21,"ink",w,true) end
    local held=e.bag[item.id]
    local status=held or (e.inside and "未持有" or "预设")
    if item.rank and (chooser or item.duplicate) then status=status.."  "..item.rank.."星" end
    if item.duplicate then status=status.."  #"..item.id end
    text(p,status,x,y-(two and 23 or 14),18,held=="穿戴中" and "green" or held and "blue" or "tan",w,true)
end

local slots={4,6,7,11,3,2,10,5,1}
local scenes={{"door","下楼"},{"title","称号"},{"shop","商店"}}
local sceneName={door="下楼",title="称号",shop="商店"}
local function listKey(e) return e.key..e.slot end
function M.draw(panel,close,active,state,log)
    local e=Editor.new(state)
    local body,list,render,dialog,picker,detail
    local offsets,selected={},{door=9,title=4,shop=4}
    local function dispose()
        if list then list.dispose();list=nil end
        body=nil
    end
    local function run(fn)
        if not active() then return end
        local ok,err=pcall(function()
            fn()
            if active() then render() end
        end)
        if not ok then
            log("UI_ERROR "..tostring(err))
            close()
            pcall(alert,"自动换装设置遇到错误，请检查日志和配置。",false)
        end
    end
    local function ask(msg,yes,action)
        dialog={message=msg,yes=yes,action=action}
    end
    local function save()
        if not e.dirty then return end
        local ok=e:save()
        log((ok and "UI_SAVED " or "UI_SAVE_ERROR ")..e.key.." "..e.message)
        if ok then e.message="" else ask("未保存 · "..e.message,"重试",save) end
    end
    local function exit()
        if e.dirty then ask("修改尚未保存，放弃本次修改并关闭？","放弃修改",close)
        else close() end
    end
    local function back()
        if list and list.busy() then list.cancel();return end
        run(function()
            if dialog then dialog=nil
            elseif detail then detail=nil
            elseif picker then picker=nil
            else exit() end
        end)
    end
    local function pick(query)
        picker={query=query,results=e:search(query),offset=0}
    end
    local function inspect(item)
        if item then detail=Detail.describe(e,item) end
    end
    local function remove(i)
        local last=e.draft.enabled and #e.draft.slots==1 and #e:ids(e.slot)==1
        local function commit()
            if last then e.draft.enabled=false end
            e:remove(i);save()
        end
        if last then
            ask("移除最后一件并停用"..sceneName[e.key].."换装？","移除并停用",commit)
        else commit() end
    end

    render=function()
        local old=body
        dispose()
        local view=cc.Node:create()
        body=view
        local function current() return body==view and active() end
        local foreground=not dialog
        local function hit(name,x,y,w,h,fn)
            local t=block(view,x,y,w,h)
            if not foreground then return t end
            t:setName(name);t:setTouchEnabled(true);t:setSwallowTouches(true)
            local modal=dialog
            t:addTouchEventListener(function(_,ev)
                if ev==ccui.TouchEventType.ended and current() and dialog==modal and not (list and list.busy()) then
                    run(fn)
                end
            end)
            return t
        end
        local function button(s,x,y,w,h,fn,gold)
            local t=hit(s,x,y,w,h,fn)
            ui(t,gold and "button/btn_long_yellow1" or "button/btn_normal_blue1",w/2,h/2,w,h)
            framed(t,s,w/2,h/2+1,math.min(24,h*.43),w-24)
        end
        local function viewport(opt)
            opt.disabled=dialog~=nil
            opt.active=current
            list=List.create(view,opt)
        end
        local function header(title)
            ui(view,"common/title_bar3",310,859,280,79)
            framed(view,title,310,858,31,242)
            local t=hit("关闭",565,849,58,58,exit)
            ui(t,"common/close1",29,29,43,43)
        end
        local function drawPicker()
            header("添加"..Editor.slots[e.slot])
            local panelBack=hit("返回",86,844,108,50,function() picker=nil end)
            text(panelBack,"返回",54,25,23,"tan")
            block(view,215,783,366,54,"cream",230)
            local ok,box=pcall(function()
                local input=ccui.EditBox:create(cc.size(360,51),"images/ui/login/1.png")
                input:setPosition(215,783)
                input:setFontName(getLocFontName());input:setFontSize(23);input:setFontColor(color("ink"))
                input:setPlaceholderFontSize(21);input:setPlaceholderFontColor(color("tan"))
                input:setPlaceHolder("输入装备名称")
                input:setInputMode(cc.EDITBOX_INPUT_MODE_SINGLELINE)
                input:setReturnType(cc.KEYBOARD_RETURNTYPE_DONE)
                input:setMaxLength(48);input:setText(picker.query)
                view:addChild(input)
                return input
            end)
            if ok then
                button("搜索",449,783,96,54,function() pick(box:getText()) end,true)
                button("清除",544,783,86,54,function() pick("") end)
            else
                log("UI_SEARCH_UNAVAILABLE "..tostring(box))
                text(view,"输入框不可用，请滚动选择",215,783,20)
                button("显示全部",500,783,165,54,function() pick("") end)
            end
            local entries=picker.results
            text(view,(e.inside and "持有优先" or "预设").."  ·  可添加 "..#entries.." 件",310,730,19,"tan")
            if #entries==0 then text(view,"没有匹配的装备",310,430,24) end
            viewport{width=554,height=660,x=33,y=44,row=82,count=#entries,offset=picker.offset,
                remember=function(y) picker.offset=y end,
                zone=function(x) return x>=418 and "add" or "info" end,
                paint=function(p,i,_,y)
                    local item=entries[i]
                    icon(p,item,42,y,64);info(p,e,item,90,y,315,true)
                    ui(p,"button/btn_normal_blue1",483,y,119,50)
                    framed(p,"添加",483,y,21,90);rule(p,271,y-40,537)
                end,
                tap=function(zone,i) run(function()
                    if zone=="info" then inspect(entries[i]);return end
                    local index=e:add(entries[i].id)
                    if index then
                        offsets[listKey(e)]=math.max(0,(index-6)*98)
                        picker=nil;save()
                    end
                end) end}
        end
        local function drawMain()
            header("自动换装设置")
            local reset=hit("恢复默认",88,844,114,48,function()
                local name=sceneName[e.key]
                ask("只恢复「"..name.."换装」的默认配置？","恢复默认",function()
                    e:reset();offsets[listKey(e)]=0;save()
                end)
            end)
            text(reset,"恢复默认",57,24,21,"tan");rule(reset,57,8,86)
            local d=e.draft
            local step=550/#scenes
            for j,scene in ipairs(scenes) do
                local key,name=scene[1],scene[2]
                local tab=hit(name,35+(j-.5)*step,787,step-4,58,function()
                    if key==e.key then return end
                    if e.dirty then ask("当前场景尚未保存，请先重试","重试",save);return end
                    selected[e.key]=e.slot;e:select(key);e.slot=selected[key]
                end)
                local cx=(step-4)/2
                if key==e.key then ui(tab,"button/btn_long_yellow1",cx,29,step-4,58)
                else
                    block(tab,cx,28,step-13,48,"tan",140)
                    block(tab,cx,30,step-16,43,"cream",220)
                    block(tab,cx,51,step-18,2,"cream")
                end
                text(tab,name,cx,30,25,"ink")
            end
            local toggle=hit("启用",96,730,122,46,function()
                if not d.enabled and #d.slots==0 then
                    e.message="请先添加装备再启用";return
                end
                d.enabled=not d.enabled;e:change();save()
            end)
            ui(toggle,"button/check_box_normal",28,23,31,31)
            if d.enabled then ui(toggle,"button/check_box_active",28,23,31,31) end
            text(toggle,"启用",80,23,23)
            if e.dirty then
                local retry=hit("重试",234,730,150,46,save)
                text(retry,"未保存 · 重试",75,23,19,"red")
            elseif e.message~="" then
                text(view,e.message,229,730,18,"red",155)
            end
            text(view,"换装策略",356,730,19,"tan")
            local mode=hit("策略",492,730,175,44,function()
                d.mode=d.mode=="partial" and "complete" or "partial";e:change();save()
            end)
            block(mode,87,22,172,40,"tan",135);block(mode,87,22,169,37,"cream",245)
            text(mode,d.mode=="partial" and "能穿就穿" or "整套才穿",77,22,21)
            text(mode,"▼",150,22,16,"tan")
            rule(view,310,701,554)
            block(view,96,362,131,657,"tan",22);block(view,164,362,2,656,"tan",130)
            for slot,name in ipairs(Editor.slots) do
                local y=655-(slot-1)*73
                local t=hit(name,96,y,134,70,function() e.slot=slot end)
                if e.slot==slot then ui(t,"button/btn_small_yellow1",67,35,139,62)
                elseif slot<9 then rule(t,65,0,111) end
                for j=1,2 do ui(t,"equip/equip"..slots[slot],24,35,38,38) end
                text(t,name,67,35,21)
                local n=#e:ids(slot)
                if n>0 then
                    local missing=e:missing(slot)
                    block(t,109,35,25,25,missing and "red" or "ink",235)
                    text(t,missing and "缺" or tostring(n),109,35,17,"cream",23)
                end
            end
            local ids=e:ids(e.slot)
            text(view,Editor.slots[e.slot].." · "..#ids,185,659,25,"red",246,true)
            button("＋添加",520,659,124,48,function() pick("") end)
            rule(view,379,630,406)
            local key=listKey(e)
            viewport{width=410,height=588,x=176,y=40,row=98,count=#ids,offset=offsets[key],
                remember=function(y) offsets[key]=y end,
                zone=function(x)
                    if x>=347 then return #ids>1 and "drag" or "empty" end
                    if x>=278 then return "remove" end
                    return "info"
                end,
                paint=function(p,i,j,y,floating)
                    local item=e.byId[ids[i]]
                    if item and item.slot~=e.slot then item=nil end
                    if floating then
                        block(p,204,y-3,405,88,"tan",132);block(p,203,y,405,86,"cream")
                    end
                    text(p,tostring(j),18,y,23,"tan",31)
                    icon(p,item,69,y,62);info(p,e,item,113,y,157)
                    if not floating then
                        text(p,"移除",312,y,19,"red")
                        block(p,347,y,1,30,"tan",95)
                    end
                    for k=-1,1 do block(p,378,y+k*8,26,4,"tan",#ids>1 and 250 or 56) end
                    if not floating then rule(p,204,y-48,393) end
                end,
                tap=function(zone,i)
                    if zone=="remove" then run(function() remove(i) end)
                    elseif zone=="info" then run(function() inspect(e.byId[ids[i]]) end) end
                end,
                drop=function(i,to) run(function()
                    e:move(i,to-i);save()
                end) end}
        end
        local function drawDetail()
            block(view,310,450,620,900,"dark",178)
            paper(view,310,456,584,724)
            local n=tonumber(detail.rank) or 0
            local star=math.min(35,202/math.max(1,n))
            if n>0 and n<=10 then
                for j=1,n do ui(view,"symbol/star_large",543-(j-.5)*star,740,star,star*1.08) end
            end
            text(view,detail.name,66,740,29,"red",n>0 and 271 or 478,true)
            local lines={}
            for _,line in ipairs(detail.lines) do
                if line.gap and #lines>0 then lines[#lines+1]={text=""} end
                local size=line.style=="red" and 27 or 24
                for _,s in ipairs(wrap(line.text,math.floor(480/size))) do
                    lines[#lines+1]={text=s,size=size,style=line.style}
                end
            end
            viewport{width=496,height=458,x=65,y=242,row=31,count=#lines,
                zone=function() return "read" end,tap=function() end,
                paint=function(p,i,_,y)
                    local row=lines[i]
                    if row.text~="" then text(p,row.text,0,y,row.size,row.style,479,true) end
                end}
            button("返回",310,185,310,81,function() detail=nil end,true)
        end
        paper(view,310,443,614,882)
        if detail then drawDetail() elseif picker then drawPicker() else drawMain() end
        if dialog then
            local shade=block(view,310,450,620,900,"dark",181)
            shade:setTouchEnabled(true);shade:setSwallowTouches(true)
            paper(view,310,450,552,270)
            text(view,dialog.message,310,496,22,"ink",476)
            foreground=true
            button("返回",201,410,173,63,function() dialog=nil end)
            button(dialog.yes,416,410,184,63,function()
                local fn=dialog.action;dialog=nil;fn()
            end,true)
        end
        panel:addChild(view)
        if old then old:removeFromParent() end
    end
    render()
    return back,dispose
end
return M
