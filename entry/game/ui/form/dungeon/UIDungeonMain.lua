-- One shadow, one original per VM. A failed or partial install is never retried.
local name=...
local run=os.getenv("GL05_RUN")
local function log(message)
    pcall(function()
        assert(run and run:match("^%x+$") and #run==32)
        local f=assert(io.open("Gumballs_Loader/logs/"..run..".lua.log","a"))
        f:write(os.date("%H:%M:%S "),"[",run,"] ",(message:gsub("[\r\n]+"," ")),"\n")
        f:close()
    end)
end
local key="gl05:UIDungeonMain"
local prior=package.loaded[key]
if prior then
    if prior.failed then error(prior.err,0) end
    assert(prior.done,"recursive UIDungeonMain")
    return prior.result
end
local state={}
package.loaded[key]=state
log("LUA_ENTRY "..tostring(name))
local prefix="Gumballs_Loader/entry/?.lua;"
local full=package.path
local function findOriginal()
    assert(name=="game/ui/form/dungeon/UIDungeonMain" or
           name=="game.ui.form.dungeon.UIDungeonMain","unexpected entry")
    local first,last=full:find(prefix,1,true)
    assert(first and not full:find(prefix,last+1,true),"invalid loader path")
    package.path=full:sub(1,first-1)..full:sub(last+1)
    for _,search in ipairs(package.loaders) do
        local chunk=search(name)
        if type(chunk)=="function" then return chunk end
    end
    error("original UIDungeonMain missing")
end
local found,chunk=pcall(findOriginal)
package.path=full
local function abort(reason)
    state.failed,state.err=true,reason
    pcall(function() log("ORIGINAL_FAILED "..tostring(reason)) end)
    error(reason,0)
end
if not found then abort(chunk) end
local ok,result=pcall(chunk,name)
if not ok then abort(result) end
state.done,state.result=true,result
log("ORIGINAL_OK")

local function dispatch()
    local selected=os.getenv("GL05_MODULES") or ""
    local main=UIDungeonMain
    if type(main)~="table" or type(main.create)~="function" or selected~="A" then
        log("COMMON_FAILED invalid main or selection")
        return
    end
    local menu,door,touch,keyHandler
    local function capabilities()
        local function marked(fn,k)
            return type(fn)=="function" and rawget(getfenv(fn),k)~=nil
        end
        local m=menu and UISystemSetting and menu==UISystemSetting.initSystemItem
        local d=door and door==main.registerEventCallback and marked(door,"__gasRegister")
        local t=touch and touch==main.registerTouchEvent and keyHandler==main.registerKeyEventHandler
            and marked(touch,"__gasTitle") and marked(keyHandler,"__gasTitle")
        return not not m,not not d,not not t
    end
    local function write(line) log("A "..line) end
    local before=UISystemSetting and UISystemSetting.initSystemItem
    local success,outcome=pcall(function()
        return require("gl05/A/AutoEquipmentSwap").install(main,write)
    end)
    menu=UISystemSetting and UISystemSetting.initSystemItem
    if menu==before then menu=nil end
    door,touch,keyHandler=main.registerEventCallback,main.registerTouchEvent,main.registerKeyEventHandler
    local m,d,t=capabilities()
    write("HOOKS menu="..tostring(m).." door="..tostring(d).." title="..tostring(t).." exit=deferred")
    if success and not (m and d and t) then success,outcome=false,"incomplete hooks" end
    if success and type(outcome)~="function" then success,outcome=false,"missing guard" end
    write(success and "INSTALLED" or "FAILED restart_required "..tostring(outcome))
    log("LOAD_END")
end
local dispatched,why=pcall(dispatch)
if not dispatched then pcall(function() log("COMMON_FAILED "..tostring(why)) end) end
return result
