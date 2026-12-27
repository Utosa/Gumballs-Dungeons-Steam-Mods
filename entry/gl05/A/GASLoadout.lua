-- Native single-position equipment slots in Build 25202915.
-- The caller owns the lifetime and supplies a current-context check.
local M = {}

local function current(slot)
    return EquipM.getEquip(slot, 1)
end

local function eligible(slot, id)
    if EquipM.query(id, "type") ~= slot then return false end
    -- Build 25202915 original_equips contains exactly these nine IDs.
    -- UIEquips routes them to UIStoneEquip with its own checks.
    if id >= 16575 and id <= 16583 then return false end
    local flags = EquipM.query(id, "dbase") or {}
    local req = EquipM.query(id, "require") or {}
    return not req.not_equip and flags.forbid_unequip ~= 1
        and flags.not_auto_equip ~= 1 and flags.force_equip ~= 1
        and flags.hide_equip_btn ~= 1
end

M.eligible = eligible

local function permitted(slot, from, to)
    if to and (not eligible(slot, to) or not EquipM.canEquip(to)) then return false end
    if from then
        if ItemM.getAmount(ME.user, from) >= ItemM.getMaxAmount(from)
            or not EquipM.canUnequip(slot, 1) then return false end
        local ui = setmetatable({classId=to or from}, {__index=UIEquipsOperation})
        if not ui:canUnequip(from, to ~= nil) then return false end
    end
    return true
end

local function choose(row, old, log)
    local slot = row.slot
    for _, id in ipairs(row.ids) do
        if id == old then return id end
        local why
        if not eligible(slot, id) then why = "ineligible"
        elseif ItemM.getAmount(ME.user, id) < 1 then why = "missing"
        elseif old and not eligible(slot, old) then why = "protected_old"
        elseif not permitted(slot, old, id) then why = "restricted"
        else return id end
        log("CANDIDATE slot=" .. slot .. " id=" .. id .. " " .. why)
    end
end

function M.plan(config, log, onChoice)
    local rows, changes = {}, 0
    for _, row in ipairs(config.slots) do
        local slot = row.slot
        if FormulaM.invoke("FETCH_CAN_EQUIP_AMOUNT_LIMIT", slot) ~= 1
            or EquipM.getEquip(slot, 2) then return nil, "unexpected_capacity" end
        local old = current(slot)
        local target = choose(row, old, log)
        if onChoice then onChoice(slot, old, target) end
        if not target and config.mode == "complete" then
            return nil, "incomplete slot=" .. slot
        end
        if target and target ~= old then changes = changes + 1 end
        -- Track unchanged slots too. A later action may invalidate a match.
        rows[#rows+1] = {slot=slot, old=old, target=target or old}
    end
    if changes == 0 then return nil, "no_change" end
    return rows
end

-- Check only the two stacks immediately around each native action.
-- A floor transition can grant items, so never compare across the floor.
local function amount(id)
    return id and ItemM.getAmount(ME.user, id) or 0
end

local function change(slot, from, to, valid)
    local beforeFrom, beforeTo = amount(from), amount(to)
    local result
    if to then
        result = DungeonActionM.go("do_equip", from and 1 or 0, to)
    else
        result = DungeonActionM.go("do_unequip", 1, slot)
    end
    if not valid() then return false, "context_changed" end
    if result ~= true then
        if current(slot) == from and amount(from) == beforeFrom and amount(to) == beforeTo then
            return false, "rejected slot=" .. slot
        end
        return false, "inconsistent_result slot=" .. slot
    end
    if current(slot) ~= to or (from and amount(from) ~= beforeFrom + 1)
        or (to and amount(to) ~= beforeTo - 1) then
        return false, "inconsistent_result slot=" .. slot
    end
    return true
end

local function matches(rows, original)
    for _, r in ipairs(rows) do
        local expected = r.old
        if not original and r.attempted then expected = r.target end
        if current(r.slot) ~= expected then return false end
    end
    return true
end

function M.apply(rows, valid, log)
    for _, r in ipairs(rows) do
        if r.old ~= r.target then
            if not valid() or not matches(rows, false) then return false, "state_changed" end
            if not permitted(r.slot, r.old, r.target) then return false, "recheck_failed" end
            -- Mark before dispatch so a thrown action can be cleaned up too.
            r.attempted = true
            local changed, why = change(r.slot, r.old, r.target, valid)
            if not changed then return false, why end
            if not matches(rows, false) then return false, "unexpected_slot=" .. r.slot end
            log("EQUIP_OK slot=" .. r.slot .. " id=" .. r.target .. " old=" .. (r.old or "empty"))
        end
    end
    return true
end

local function restoreOne(r, valid)
    if not valid() then return false end
    local now = current(r.slot)
    if now == r.old then return true end
    if now ~= r.target or not permitted(r.slot, now, r.old) then return false end
    return change(r.slot, now, r.old, valid)
end

function M.restore(rows, valid, log)
    local restored = true
    for i = #rows, 1, -1 do
        local r = rows[i]
        if r.attempted then
            local ok, done = pcall(restoreOne, r, valid)
            if not ok or not done then
                restored = false
                log("RESTORE_FAILED slot=" .. r.slot .. " old=" .. (r.old or "empty")
                    .. (ok and "" or " error=" .. tostring(done)))
            else
                log("SLOT_OK slot=" .. r.slot .. " old=" .. (r.old or "empty"))
            end
        end
    end
    return restored and valid() and matches(rows, true)
end

return M
