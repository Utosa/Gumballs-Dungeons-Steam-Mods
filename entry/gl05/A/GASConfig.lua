-- UTF-8 text only. Never evaluate player configuration as Lua.
local M = {}

function M.parse(text, explicit)
    local config = {slots={}}
    local used, line = {}, 0
    text = text:gsub("^\239\187\191", "")
    for raw in (text .. "\n"):gmatch("([^\n]*)\n") do
        line = line + 1
        local s = raw:gsub("#.*", "")
        if s:find("%S") then
            local key, value = s:match("^%s*(%w+)%s*=%s*(.-)%s*$")
            local err = "line=" .. line .. " "
            if key == "enabled" then
                if config.enabled ~= nil or (value ~= "on" and value ~= "off") then
                    return nil, err .. "invalid_enabled"
                end
                config.enabled = value == "on"
            elseif key == "mode" then
                if config.mode or (value ~= "partial" and value ~= "complete") then
                    return nil, err .. "invalid_mode"
                end
                config.mode = value
            else
                if not key or not key:match("^[1-9]$") then return nil, err .. "invalid_slot" end
                local slot = tonumber(key)
                if used[slot] then return nil, err .. "duplicate_slot" end
                used[slot] = true
                local row, seen = {slot=slot, ids={}}, {}
                for field in (value .. ","):gmatch("([^,]*),") do
                    local id = tonumber(field:match("^%s*([1-9]%d*)%s*$"))
                    if not id or id > 2147483647 or seen[id] then return nil, err .. "invalid_id" end
                    seen[id] = true
                    row.ids[#row.ids + 1] = id
                end
                config.slots[#config.slots + 1] = row
            end
        end
    end
    if explicit and config.enabled == nil then return nil, "missing_enabled" end
    if config.enabled ~= false and #config.slots == 0 then return nil, "no_slots" end
    if config.enabled == nil then config.enabled = true end
    config.mode = config.mode or "partial"
    return config
end

M.shopDefault="enabled=off\n4=5201\n6=5202\n8=5203\n9=8487"
local files={door="loadout.txt",title="title.txt",shop="shop.txt"}
local function path(key)
    return "Gumballs_Loader/config/A/" .. assert(files[key])
end

local function read(fileName)
    local file, _, errno = io.open(fileName, "rb")
    if not file then return nil, errno end
    local text, err = file:read(65537)
    file:close()
    if err then return nil, err end
    return text or ""
end

function M.load(key)
    key=key==true and "title" or key or "door"
    local name = path(key)
    local text, code = read(name)
    -- A crash between the two Windows renames can leave only the old file.
    if not text and code == 2 then
        text, code = read(name..".gas-old")
        if not text and code == 2 then
            return M.parse(key=="shop" and M.shopDefault or "enabled = off",key~="door")
        end
    end
    if not text then return nil, "cannot_open" end
    if #text > 65536 then return nil, "empty_or_too_large" end
    return M.parse(text, key~="door")
end

function M.start()
    local state = {}
    state.door, state.doorError = M.load("door")
    state.title, state.titleError = M.load("title")
    state.shop, state.shopError = M.load("shop")
    return state
end

function M.encode(value,explicit)
    local lines = {}
    if explicit or not value.enabled then
        lines[1] = "enabled = " .. (value.enabled and "on" or "off")
    end
    lines[#lines+1] = "mode = " .. value.mode
    for _,r in ipairs(value.slots) do
        lines[#lines+1] = r.slot .. " = " .. table.concat(r.ids,", ")
    end
    return table.concat(lines,"\n").."\n"
end

-- Windows CRT rename will not overwrite an existing destination. Write and
-- verify a sibling first. Never open either active file for writing in place.
local function replace(name, text)
    local tmp, old = name..".gas-new", name..".gas-old"
    local previous, code = read(name)
    if not previous and code~=2 then return nil,"无法读取旧配置，请检查权限" end
    if not previous then
        local backup, err = read(old)
        if backup then
            if not os.rename(old,name) then return nil,"旧配置待恢复，请检查文件占用" end
            previous = backup
        elseif err~=2 then return nil,"无法检查配置备份" end
    end
    local f = io.open(tmp,"wb")
    if not f then return nil,"无法创建临时文件，请检查目录权限" end
    local wrote = f:write(text)
    local flushed = f:flush()
    local closed = f:close()
    if not wrote or not flushed or not closed or read(tmp)~=text then
        os.remove(tmp)
        return nil,"写入校验失败，请检查磁盘空间"
    end
    if previous then
        os.remove(old)
        if not os.rename(name,old) then
            os.remove(tmp)
            return nil,"无法备份配置，请检查文件占用"
        end
    end
    if not os.rename(tmp,name) then
        os.remove(tmp)
        if previous and not os.rename(old,name) then
            return nil,"写入失败，原配置保留在 .gas-old"
        end
        return nil,"替换失败，原配置已保留"
    end
    if previous then os.remove(old) end
    return true
end

function M.save(state, key, draft)
    assert(key=="door" or key=="title" or key=="shop")
    local explicit = key~="door"
    local text = M.encode(draft,explicit)
    if #text>65536 then return nil,"配置过长" end
    local parsed = M.parse(text,explicit)
    if not parsed then return nil,"启用前请至少添加一件装备" end
    for _,row in ipairs(parsed.slots) do
        for _,id in ipairs(row.ids) do
            if not require("gl05/A/GASLoadout").eligible(row.slot,id) or not ItemM.query(id,"name") then
                return nil,"存在禁用或不匹配的装备，请移除"
            end
        end
    end
    if type(os.rename)~="function" or type(os.remove)~="function" then
        return nil,"当前环境不支持安全替换文件"
    end
    local ran, ok, why = pcall(replace,path(key),text)
    if not ran then return nil,"文件操作失败，未更新运行配置" end
    if not ok then return nil,why end
    -- Running sessions keep their original rows until restoration.
    state[key], state[key.."Error"] = parsed,nil
    return true
end

return M
