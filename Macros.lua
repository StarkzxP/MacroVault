local _, ns = ...

-------------------------------------------------------------------------------
-- The live macro sets (account and logged-in character): reading, writing,
-- and moving or copying macros between any two sources.
-------------------------------------------------------------------------------

local Macros = {}
ns.Macros = Macros

local GetSelectedMacroIcon = C_Macro and C_Macro.GetSelectedMacroIcon

-- Action slots a macro can sit in: 12 buttons on each of 15 action pages.
local NUM_ACTION_SLOTS = 180
-- How long to keep waiting for the slots of a deleted macro to empty.
local RESTORE_SLOTS_TIMEOUT = 3

-- Live lists, read once per change; UPDATE_MACROS invalidates them.
local cache = {}

function Macros.Invalidate()
    cache.account = nil
    cache.character = nil
end

-- First index minus one, number of macros in use, and the limit.
local function Range(key)
    local numAccount, numCharacter = GetNumMacros()
    if key == ns.ACCOUNT then
        return 0, numAccount or 0, ns.MAX_ACCOUNT_MACROS
    end
    return ns.MAX_ACCOUNT_MACROS, numCharacter or 0, ns.MAX_CHARACTER_MACROS
end

function Macros.GetCounts(key)
    local _, count, max = Range(key)
    return count, max
end

-- Entries: { index, name, icon (as stored, for copying), display (as drawn), body }.
-- The returned table belongs to the cache; do not change it.
function Macros.ReadLive(key)
    local slot = key == ns.ACCOUNT and "account" or "character"
    local list = cache[slot]
    if list then return list end

    list = {}
    local base, count = Range(key)
    for i = 1, count do
        local index = base + i
        local name, display, body = GetMacroInfo(index)
        if name then
            local icon = GetSelectedMacroIcon and GetSelectedMacroIcon(index) or display
            list[#list + 1] = {
                index = index,
                name = name,
                icon = icon or ns.QUESTION_MARK_ICON,
                display = display or icon,
                body = body or "",
            }
        end
    end
    cache[slot] = list
    return list
end

function Macros.FindLive(key, name, body)
    local list = Macros.ReadLive(key)
    for i = 1, #list do
        local m = list[i]
        if m.name == name and m.body == body then
            return m
        end
    end
end

function Macros.HasRoom(key)
    local count, max = Macros.GetCounts(key)
    return count < max
end

-------------------------------------------------------------------------------
-- Writes (never in combat; callers check ns.CanWrite)
-------------------------------------------------------------------------------

function Macros.CreateLive(key, name, icon, body, quiet)
    local count, max = Macros.GetCounts(key)
    if count >= max then
        if not quiet then
            ns.Print("%s has no free macro slots (%d/%d).", ns.Store.DisplayName(key), count, max)
        end
        return nil
    end
    local index = CreateMacro(name, icon or ns.QUESTION_MARK_ICON, body or "", key ~= ns.ACCOUNT)
    Macros.Invalidate()
    ns.QueueMacrosChanged()
    return index
end

-- Returns the macro's index after the edit, which can differ from the old one.
function Macros.EditLive(index, name, icon, body)
    local newIndex = EditMacro(index, name, icon, body)
    Macros.Invalidate()
    ns.QueueMacrosChanged()
    return newIndex or index
end

function Macros.DeleteLive(index)
    DeleteMacro(index)
    Macros.Invalidate()
    ns.QueueMacrosChanged()
end

function Macros.DeleteMatching(key, name, body)
    local m = Macros.FindLive(key, name, body)
    if not m then return false end
    Macros.DeleteLive(m.index)
    return true
end

-- Undoes a queued move: the macro stays where it was. A copy the target
-- already made is deleted when the target is live; on a logged-out target
-- it can't be, and stays there as a copy.
function Macros.CancelMove(transfer)
    if transfer.created and ns.IsLive(transfer.to) then
        if not ns.CanWrite() then return end
        Macros.DeleteMatching(transfer.to, transfer.name, transfer.body)
    end
    ns.Store.CancelTransfer(transfer.id)
end

-------------------------------------------------------------------------------
-- Action bar slots
-------------------------------------------------------------------------------

-- For a macro that shows a spell, GetActionInfo gives the spell's ID instead
-- of the macro's index, so the slot is matched by the macro's name as well.
function Macros.FindActionSlots(index, name)
    local slots
    for slot = 1, NUM_ACTION_SLOTS do
        local actionType, id = GetActionInfo(slot)
        if actionType == "macro" and (id == index or GetActionText(slot) == name) then
            slots = slots or {}
            slots[#slots + 1] = slot
        end
    end
    return slots
end

-- Puts a moved macro back on the slots its original held. The client empties
-- those slots some time after the delete, so each slot is filled when it
-- reports empty, until a timeout. A slot holding anything else is left alone.
local restoreFrame
local restores = {} -- { slots = { [slot] = true }, key, name, body, expires }

local function FillEmptySlots()
    if InCombatLockdown() then return end
    local now = GetTime()
    for i = #restores, 1, -1 do
        local r = restores[i]
        local m = Macros.FindLive(r.key, r.name, r.body)
        if m then
            for slot in pairs(r.slots) do
                if not HasAction(slot) then
                    ClearCursor()
                    PickupMacro(m.index)
                    PlaceAction(slot)
                    ClearCursor()
                    r.slots[slot] = nil
                end
            end
        end
        if not m or not next(r.slots) or now > r.expires then
            tremove(restores, i)
        end
    end
    if #restores == 0 then
        restoreFrame:UnregisterAllEvents()
        restoreFrame:SetScript("OnUpdate", nil)
    end
end

local function RestoreOnUpdate(self, elapsed)
    -- Also covers a slot that empties without an event, and the timeout.
    self.wait = (self.wait or 0) - elapsed
    if self.wait > 0 then return end
    self.wait = 0.25
    FillEmptySlots()
end

function Macros.RestoreActionSlots(slots, key, name, body)
    if not restoreFrame then
        restoreFrame = CreateFrame("Frame")
        restoreFrame:SetScript("OnEvent", FillEmptySlots)
    end
    local set = {}
    for i = 1, #slots do
        set[slots[i]] = true
    end
    restores[#restores + 1] = {
        slots = set, key = key, name = name, body = body,
        expires = GetTime() + RESTORE_SLOTS_TIMEOUT,
    }
    restoreFrame:RegisterEvent("ACTIONBAR_SLOT_CHANGED")
    restoreFrame.wait = 0
    restoreFrame:SetScript("OnUpdate", RestoreOnUpdate)
end

-------------------------------------------------------------------------------
-- Copy and move between sources
-------------------------------------------------------------------------------

-- macro: { name, icon, display, body, index (live only) }.
function Macros.Transfer(macro, from, to, move)
    if from == to then return end
    local Store = ns.Store
    local name = macro.name

    if not ns.IsLive(to) then
        -- The target is logged out: it creates the macro at its next login.
        if move and ns.IsLive(from) and not ns.CanWrite() then return end
        Store.AddTransfer(macro, from, to, move, false)
        ns.Print("\"%s\" will be %s to %s the next time that character logs in.",
            name, move and "moved" or "copied", Store.DisplayName(to))
        ns.QueueMacrosChanged()
        return
    end

    if not ns.CanWrite() then return end

    local slots = move and ns.Store.db.options.restoreSlots and ns.IsLive(from) and macro.index
        and Macros.FindActionSlots(macro.index, name)
    if not Macros.CreateLive(to, name, macro.icon, macro.body) then return end

    if move then
        if ns.IsLive(from) then
            Macros.DeleteMatching(from, name, macro.body)
            if slots then
                Macros.RestoreActionSlots(slots, to, name, macro.body)
            end
        else
            -- The original belongs to a logged-out character: it is deleted
            -- when that character logs in.
            Store.AddTransfer(macro, from, to, true, true)
        end
    end

    ns.Print("%s \"%s\" to %s.", move and "Moved" or "Copied", name, Store.DisplayName(to))
end
