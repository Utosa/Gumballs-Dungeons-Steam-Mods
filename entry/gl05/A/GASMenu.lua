-- Build 25202915, UISystemSetting #8/#9/#11. Keep native slots and scroll handling.
local M = {}
local installed
local font = "fonts/simhei.ttf"

local function allowed()
    return ME and ME.isInGame and ME.user and not ME.dummy and not isVerifyClient()
        and not StatusM.check(ME.user,"PLAYING_RECORD")
end

local function open(form, log, state)
    if not allowed() then return end
    local owner = ME.user
    if form.gasWindow or UIMgr.getCurrentScene():getCurrentForm() ~= form then return end
    local frame = AlignM.frameSize
    local root = ccui.Layout:create()
    root:setName("GASWindow")
    root:setAnchorPoint(cc.p(0,0))
    root:setContentSize(cc.size(frame.width, frame.height))
    root:setBackGroundColorType(ccui.LayoutBackGroundColorType.solid)
    root:setBackGroundColor(cc.c3b(26,17,14))
    root:setBackGroundColorOpacity(225)
    root:setTouchEnabled(true)
    root:setSwallowTouches(true)
    local panel = cc.Node:create()
    local scale = math.min(frame.width/640, frame.height/920)
    panel:setScale(scale)
    panel:setPosition((frame.width-620*scale)/2, (frame.height-900*scale)/2)
    root:addChild(panel)
    local oldBack, oldNode = form.backEventHandler, form.backNode
    local back,dispose
    local function release()
        if form.gasWindow ~= root then return end
        form.gasWindow = nil
        if dispose then pcall(dispose) end
        form.backEventHandler, form.backNode = oldBack, oldNode
        log("UI_CLOSE")
    end
    local function close()
        if form.gasWindow ~= root then return end
        release()
        root:removeFromParent()
    end
    local function active()
        return form.gasWindow == root and ME and ME.user == owner and UIMgr.getCurrentScene():getCurrentForm() == form
    end
    root:registerScriptHandler(function(event)
        if event=="exit" and form.gasWindow==root then
            -- A scene can leave the stack and re-enter before cleanup.
            root:setVisible(false)
            root:setTouchEnabled(false)
        end
        if event=="exit" or event=="cleanup" then release() end
    end)
    back,dispose=require("gl05/A/GASPanel").draw(panel, close, active, state, log)
    form.node:addChild(root, 100)
    form.gasWindow = root
    form.backNode = root
    form.backEventHandler = function(_,event)
        if event == ccui.TouchEventType.ended and active() then back() end
    end
    log("UI_OPEN "..frame.width.."x"..frame.height)
end

local function append(form, idx, height, log, state)
    local list = form.scrollview
    local cell = replaceNodeWithWidget(cc.CSLoader:createNode("layout/workshop/StoreItem.csb")):clone()
    local label = ccui.Text:create()
    cell:setName("GASSettings")
    form:setItemPosition(cell, idx, label, height)
    form:checkTip(cell)
    cell:getChildByName("icon"):loadTexture(getItemIconPath(ItemM.query(5234,"icon")))
    label:setFontName(font)
    label:setFontSize(19)
    label:setString("自动换装设置")
    label:setColor(cc.c3b(79,43,26))
    cell:getChildByName("bg"):addTouchEventListener(function(_,event)
        if event ~= ccui.TouchEventType.ended then return end
        local ok, err = pcall(open, form, log, state)
        if not ok then
            log("UI_OPEN_ERROR "..tostring(err))
            pcall(alert,"自动换装设置打开失败，请查看 Mod 日志。",false)
        end
    end)
    list:addChild(cell)
    list:addChild(label)
    log("UI_ENTRY index="..idx)
end

function M.install(log, state)
    local settings = assert(UISystemSetting,"missing settings")
    local native = settings.initSystemItem
    if installed == native and native then return end
    assert(debug.getinfo(native,"S").linedefined==58 and
        debug.getinfo(settings.setItemPosition,"S").linedefined==52, "unknown settings")
    local function layout(form)
        if not allowed() then return end
        -- The native function's first upvalue is the post-filter array.
        local _, entries = debug.getupvalue(native,1)
        assert(type(entries)=="table","settings list unavailable")
        local idx = #entries+1
        return idx, math.max(form.oriHeight, math.ceil(idx/4)*160+10)
    end
    installed = function(form)
        local ready, idx, height = pcall(layout,form)
        if not ready then log("UI_ENTRY_ERROR "..tostring(idx)) end
        if not ready or not idx then return native(form) end
        local old = form.oriHeight
        form.oriHeight = height
        local ok, err = pcall(native, form)
        form.oriHeight = old
        if not ok then error(err,0) end
        ok, err = pcall(append,form,idx,height,log,state)
        if not ok then log("UI_ENTRY_ERROR "..tostring(err)) end
    end
    settings.initSystemItem = installed
    log("UI_HOOK_SET")
end
return M
