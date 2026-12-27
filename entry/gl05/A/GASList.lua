-- One clipped viewport and one input owner. Coordinates inside a row are
-- measured from its top left, even when the outer panel is scaled.
local M={}
local function clamp(x,hi) return math.max(0,math.min(x,hi)) end

function M.create(parent,opt)
    local w,h,r,n=opt.width,opt.height,opt.row,opt.count
    local limit=math.max(0,r*n-h)
    local offset=clamp(opt.offset or 0,limit)
    local pad=ccui.Layout:create()
    pad:setName("GASList")
    pad:setAnchorPoint(cc.p(0,0))
    pad:setPosition(opt.x,opt.y)
    pad:setContentSize(cc.size(w,h))
    pad:setClippingEnabled(true)
    pad:setTouchEnabled(not opt.disabled)
    pad:setSwallowTouches(true)
    parent:addChild(pad)
    local rows=cc.Node:create()
    pad:addChild(rows)
    local thumb
    if limit>0 then
        thumb=ccui.Layout:create()
        thumb:setContentSize(cc.size(4,math.max(26,h*h/(r*n))))
        thumb:setAnchorPoint(cc.p(1,1))
        thumb:setBackGroundColorType(ccui.LayoutBackGroundColorType.solid)
        thumb:setBackGroundColor(cc.c3b(170,114,58))
        pad:addChild(thumb,2)
    end

    local gesture,wheel,disposed,first,last,target
    local function draw(force)
        local start=math.floor(offset/r)+1
        local finish=math.min(n,math.ceil((offset+h)/r))
        local drag=gesture and gesture.drag
        local dest=drag and gesture.to or nil
        if force or start~=first or finish~=last or dest~=target then
            rows:removeAllChildren()
            first,last,target=start,finish,dest
            for j=start,finish do
                local id=j
                if drag then
                    local src=gesture.index
                    if j==dest then id=nil
                    elseif src<dest and j>=src and j<dest then id=j+1
                    elseif src>dest and j>dest and j<=src then id=j-1 end
                end
                if id then opt.paint(rows,id,j,h-(j-start+.5)*r,false) end
            end
        end
        rows:setPosition(0,offset-(start-1)*r)
        if thumb then thumb:setPosition(w,h-(h-thumb:getContentSize().height)*offset/limit) end
    end
    if opt.remember and opt.offset~=offset then opt.remember(offset) end
    if opt.disabled then draw();return end
    local function scroll(delta)
        offset=clamp(offset+delta,limit)
        if opt.remember then opt.remember(offset) end
        draw()
    end
    local function inside(x,y) return x>=0 and x<w and y>=0 and y<h end
    local function index(y) return math.floor((offset+y)/r)+1 end
    local function at(point)
        local p=pad:convertToNodeSpace(point)
        return p.x,h-p.y
    end
    local function stop()
        local a=gesture
        gesture=nil
        if a and a.drag then
            pad:unscheduleUpdate()
            a.float:removeFromParent()
            a.mark:removeFromParent()
            if not disposed then draw(true) end
        end
    end
    local function dragTo(a,x,y)
        a.cx,a.cy=x,y
        local pos=math.max(1,math.min(n,index(y)))
        if pos~=a.to then
            a.to=pos
            a.float:removeAllChildren()
            opt.paint(a.float,a.index,pos,0,true)
            draw()
        end
        a.float:setPosition(0,h-math.max(r/2,math.min(h-r/2,y)))
        a.mark:setPosition(0,math.max(1,math.min(h-3,h+offset-(pos-1)*r)))
    end
    local function startDrag(a)
        a.drag=true
        a.float=cc.Node:create()
        a.mark=ccui.Layout:create()
        a.mark:setContentSize(cc.size(w,3))
        a.mark:setAnchorPoint(cc.p(0,0))
        a.mark:setBackGroundColorType(ccui.LayoutBackGroundColorType.solid)
        a.mark:setBackGroundColor(cc.c3b(31,105,151))
        pad:addChild(a.float,3)
        pad:addChild(a.mark,4)
        pad:scheduleUpdateWithPriorityLua(function(dt)
            if disposed or gesture~=a then return end
            if not opt.active() then stop();return end
            local edge=math.min(48,r*.6)
            local rate=a.cy<edge and (a.cy-edge)/edge or math.max(0,(a.cy-h+edge)/edge)
            if rate~=0 then
                scroll(rate*math.min(dt,.08)*400)
                dragTo(a,a.cx,a.cy)
            end
        end,0)
    end
    local touch=ccui.TouchEventType
    pad:addTouchEventListener(function(sender,ev)
        if disposed then return end
        if not opt.active() or ev==touch.canceled then stop();return end
        if ev==touch.began then
            -- A second press must not turn an in-flight drag into a removal.
            if gesture then stop();return end
            local x,y=at(sender:getTouchBeganPosition())
            local i=index(y)
            gesture={x=x,y=y,offset=offset,index=i,zone=i<=n and opt.zone(x,i) or "empty"}
            return
        end
        local a=gesture
        if not a then return end
        local ended=ev==touch.ended
        local x,y=at(ended and sender:getTouchEndPosition() or sender:getTouchMovePosition())
        if a.zone=="drag" and not inside(x,y) then stop();return end
        if not a.moved and (math.abs(y-a.y)>7 or math.abs(x-a.x)>7) then
            a.moved=true
            if a.zone=="drag" and not ended then startDrag(a) end
        end
        if a.drag then
            dragTo(a,x,y)
            if ended then
                stop()
                if a.index~=a.to then opt.drop(a.index,a.to) end
            end
        elseif a.moved then
            scroll(a.offset+a.y-y-offset)
            if ended then stop() end
        elseif ended then
            stop()
            if inside(x,y) and a.index<=n and index(y)==a.index and opt.zone(x,a.index)==a.zone then
                opt.tap(a.zone,a.index)
            end
        end
    end)
    draw()
    -- Same event and Y conversion as ScrollTool #19. Its addMouseScroll
    -- keeps a private percentage which goes stale after touch/edge scrolling.
    if cc.EventListenerMouse and cc.Handler and cc.Handler.EVENT_MOUSE_SCROLL then
        wheel=cc.EventListenerMouse:create()
        wheel:registerScriptHandler(function(event)
            if disposed or not opt.active() then return end
            local p=event:getLocation()
            local x,y=at(cc.p(p.x,UIMgr.getCurrentScene():getContentSize().height-p.y))
            if not gesture and inside(x,y) then scroll(event:getScrollY()*math.min(r,80)) end
            if event.stopPropagation then event:stopPropagation() end
        end,cc.Handler.EVENT_MOUSE_SCROLL)
        pad:getEventDispatcher():addEventListenerWithSceneGraphPriority(wheel,pad)
    end
    local function dispose()
        if disposed then return end
        disposed=true
        stop()
        if wheel then
            if ScrollTool and ScrollTool.removeMouseScroll then ScrollTool.removeMouseScroll(pad,wheel)
            else pad:getEventDispatcher():removeEventListener(wheel) end
            wheel=nil
        end
    end
    return {dispose=dispose,cancel=stop,busy=function() return gesture~=nil end}
end
return M
