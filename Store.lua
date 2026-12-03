local _, ns = ...

-------------------------------------------------------------------------------
-- Saved data, shared by every character on the account:
--   characters[key] = { name, realm, class, updated, macros = { {name, icon, display, body}, ... } }
--     a snapshot of each character's own macros, taken while it is logged in.
--   transfers = { {id, name, icon, display, body, from, to, move, created}, ... }
--     copies and moves that wait for a character to log in. "created" means
--     the macro exists at the target; a move then waits for its source to
--     log in to delete the original.
-------------------------------------------------------------------------------

local Store = {}
ns.Store = Store

local DB_VERSION = 1

local db

function Store.Init()
    if type(MacroVaultDB) ~= "table" then
        MacroVaultDB = {}
    end
    db = MacroVaultDB
    db.version = DB_VERSION
    db.characters = db.characters or {}
    db.transfers = db.transfers or {}
    db.nextTransferId = db.nextTransferId or 1
    db.window = db.window or {}
    db.options = db.options or {}
    local options = db.options
    -- Defaults: Shift copies, MacroVault opens instead of Blizzard's window,
    -- moved macros go back on the action bars.
    if options.shiftCopies == nil then options.shiftCopies = true end
    if options.replaceBlizzard == nil then options.replaceBlizzard = true end
    if options.restoreSlots == nil then options.restoreSlots = true end
    if options.combatHide == nil then options.combatHide = true end
    if options.ellesmereSkin == nil then options.ellesmereSkin = true end
    Store.db = db
end

-------------------------------------------------------------------------------
-- Character snapshots
-------------------------------------------------------------------------------

function Store.CaptureCurrent()
    if not (db and ns.charKey and ns.macrosReady) then return end

    local live = ns.Macros.ReadLive(ns.charKey)
    local macros = {}
    for i = 1, #live do
        local m = live[i]
        macros[i] = { name = m.name, icon = m.icon, display = m.display, body = m.body }
    end

    local entry = db.characters[ns.charKey]
    if not entry then
        entry = {}
        db.characters[ns.charKey] = entry
    end
    entry.name = ns.charName
    entry.realm = ns.charRealm
    entry.fullName = true
    entry.class = select(2, UnitClass("player"))
    entry.macros = macros
    entry.updated = time()
end

function Store.GetCharacter(key)
    return db.characters[key]
end

function Store.ForgetCharacter(key)
    if key == ns.charKey then return end
    db.characters[key] = nil
    -- Nothing can arrive at or leave from a character that is gone.
    local transfers = db.transfers
    for i = #transfers, 1, -1 do
        local t = transfers[i]
        if t.to == key or t.from == key then
            tremove(transfers, i)
        end
    end
    ns.QueueMacrosChanged()
end

local function CompareCharacters(a, b)
    local ca, cb = db.characters[a], db.characters[b]
    if ca.name ~= cb.name then
        return ca.name < cb.name
    end
    return (ca.realm or "") < (cb.realm or "")
end

-- Every known character except the one logged in, sorted by name.
function Store.GetOtherCharacters(out)
    out = out or {}
    wipe(out)
    for key in pairs(db.characters) do
        if key ~= ns.charKey then
            out[#out + 1] = key
        end
    end
    sort(out, CompareCharacters)
    return out
end

-- "Account", a character's name, or "Name-Realm" for another realm.
function Store.DisplayName(key)
    if key == ns.ACCOUNT then
        return "Account"
    end
    if key == ns.charKey then
        return ns.charName
    end
    local entry = db.characters[key]
    if not entry then
        return key
    end
    if not entry.fullName then
        -- Saved by version 0.1 on WoW Forever: "realm" holds the last name.
        return entry.realm and (entry.name .. " " .. entry.realm) or entry.name
    end
    if entry.realm and entry.realm ~= ns.charRealm then
        return entry.name .. "-" .. entry.realm
    end
    return entry.name
end

-- Moves the logged-in character's snapshot and transfers from an old key.
function Store.MigrateCharacterKey(oldKey)
    local newKey = ns.charKey
    if not db or oldKey == newKey then return end
    local old = db.characters[oldKey]
    if old then
        db.characters[oldKey] = nil
        if not db.characters[newKey] then
            db.characters[newKey] = old
        end
    end
    local transfers = db.transfers
    for i = 1, #transfers do
        local t = transfers[i]
        if t.from == oldKey then t.from = newKey end
        if t.to == oldKey then t.to = newKey end
    end
end

-------------------------------------------------------------------------------
-- Transfers
-------------------------------------------------------------------------------

function Store.AddTransfer(macro, from, to, move, created)
    local t = {
        id = db.nextTransferId,
        name = macro.name,
        icon = macro.icon,
        display = macro.display,
        body = macro.body,
        from = from,
        to = to,
        move = move and true or false,
        created = created and true or false,
    }
    db.nextTransferId = db.nextTransferId + 1
    db.transfers[#db.transfers + 1] = t
    return t
end

function Store.CancelTransfer(id)
    local transfers = db.transfers
    for i = #transfers, 1, -1 do
        if transfers[i].id == id then
            tremove(transfers, i)
            ns.QueueMacrosChanged()
            return
        end
    end
end

function Store.GetTransfers()
    return db.transfers
end

-- Runs whatever this login makes possible: creates macros sent to the account
-- or to this character, and deletes the originals of finished moves. Returns
-- true if anything changed.
function Store.ProcessTransfers()
    if InCombatLockdown() then return false end

    local transfers = db.transfers
    local changed = false
    for i = #transfers, 1, -1 do
        local t = transfers[i]

        if not t.created and ns.IsLive(t.to) then
            if ns.Macros.CreateLive(t.to, t.name, t.icon, t.body, true) then
                t.created = true
                changed = true
                ns.Print("Created \"%s\" on %s (from %s).", t.name, Store.DisplayName(t.to), Store.DisplayName(t.from))
            end
        end

        if t.created then
            if not t.move then
                tremove(transfers, i)
                changed = true
            elseif ns.IsLive(t.from) then
                local original = ns.Macros.FindLive(t.from, t.name, t.body)
                if original then
                    -- Its action slots take the moved copy, when that copy is
                    -- one this character can place.
                    local slots = db.options.restoreSlots and ns.IsLive(t.to)
                        and ns.Macros.FindActionSlots(original.index, t.name)
                    ns.Macros.DeleteLive(original.index)
                    if slots then
                        ns.Macros.RestoreActionSlots(slots, t.to, t.name, t.body)
                    end
                else
                    ns.Print("\"%s\" was moved, but the original on %s was edited or deleted, so it was left as it is.",
                        t.name, Store.DisplayName(t.from))
                end
                tremove(transfers, i)
                changed = true
            end
        end
    end

    if changed then
        ns.QueueMacrosChanged()
    end
    return changed
end

-------------------------------------------------------------------------------
-- Lifecycle
-------------------------------------------------------------------------------

local transfersProcessed = false

-- Action bars are read a moment after login, so transfers wait for that too.
local SETTLE_DELAY = 2
local settled = false

local function TryProcessTransfers()
    if transfersProcessed or not settled or not ns.macrosReady or not ns.charKey then return end
    if InCombatLockdown() then return end
    transfersProcessed = true
    Store.ProcessTransfers()
end

ns.On("MACROS_READY", TryProcessTransfers)
ns.On("LOGIN", function()
    C_Timer.After(SETTLE_DELAY, function()
        settled = true
        TryProcessTransfers()
    end)
end)
ns.On("MACROS_READY", Store.CaptureCurrent)
ns.On("COMBAT_CHANGED", function(inCombat)
    if not inCombat then
        TryProcessTransfers()
    end
end)
ns.On("MACROS_CHANGED", Store.CaptureCurrent)
