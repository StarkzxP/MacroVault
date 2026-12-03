local ADDON_NAME, ns = ...

-------------------------------------------------------------------------------
-- Constants
-------------------------------------------------------------------------------

-- Patch 12.1 moved the macro limits into Constants.MacroConsts; older clients
-- still have the globals.
local MacroConsts = Constants and Constants.MacroConsts
ns.MAX_ACCOUNT_MACROS = (MacroConsts and MacroConsts.MAX_ACCOUNT_MACROS) or MAX_ACCOUNT_MACROS or 120
ns.MAX_CHARACTER_MACROS = (MacroConsts and MacroConsts.MAX_CHARACTER_MACROS) or MAX_CHARACTER_MACROS or 30
ns.MAX_NAME_LETTERS = 16
ns.MAX_BODY_LETTERS = 255

-- Source key of the account-wide macros. Characters use "Name-Realm".
ns.ACCOUNT = "account"

ns.ICON = "Interface\\AddOns\\MacroVault\\Media\\MacroVaultIcon"

-- What Blizzard passes for the dynamic "?" icon.
ns.QUESTION_MARK_ICON = 134400

-------------------------------------------------------------------------------
-- Output
-------------------------------------------------------------------------------

local PREFIX = "|cff18a8ffMacroVault|r: "

function ns.Print(message, ...)
    if select("#", ...) > 0 then
        message = message:format(...)
    end
    print(PREFIX .. message)
end

-------------------------------------------------------------------------------
-- Internal callbacks
-------------------------------------------------------------------------------

local listeners = {}

function ns.On(event, callback)
    local list = listeners[event]
    if not list then
        list = {}
        listeners[event] = list
    end
    list[#list + 1] = callback
end

function ns.Fire(event, ...)
    local list = listeners[event]
    if not list then return end
    for i = 1, #list do
        list[i](...)
    end
end

-- UPDATE_MACROS comes in bursts (one per created, edited or deleted macro), so
-- every change in a frame is folded into a single MACROS_CHANGED on the next.
local changeQueued = false

local function FireMacrosChanged()
    changeQueued = false
    ns.Fire("MACROS_CHANGED")
end

function ns.QueueMacrosChanged()
    if changeQueued then return end
    changeQueued = true
    C_Timer.After(0, FireMacrosChanged)
end

-------------------------------------------------------------------------------
-- Helpers
-------------------------------------------------------------------------------

-- The account and the logged-in character are the only macro sets that can
-- be read and written right now; every other character is a snapshot.
function ns.IsLive(key)
    return key == ns.ACCOUNT or key == ns.charKey
end

-- Creating, editing and deleting macros is refused by the client in combat.
function ns.CanWrite()
    if InCombatLockdown() then
        ns.Print("Macros can't be changed in combat.")
        return false
    end
    return true
end

-- Whether a macro dropped right now moves (true) or copies (false).
function ns.DropIsMove()
    local shift = IsShiftKeyDown()
    if ns.Store.db.options.shiftCopies then
        return not shift
    end
    return shift
end

function ns.DragHint()
    if ns.Store.db.options.shiftCopies then
        return "Drag a macro onto a character to move it. Hold Shift to copy."
    end
    return "Drag a macro onto a character to copy it. Hold Shift to move."
end

local strlenutf8 = strlenutf8 or string.len
ns.LetterCount = strlenutf8

-------------------------------------------------------------------------------
-- Events
-------------------------------------------------------------------------------

local MACROS_READY_TIMEOUT = 10

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")

local function MarkMacrosReady()
    if ns.macrosReady then return end
    ns.macrosReady = true
    ns.Fire("MACROS_READY")
end

events:SetScript("OnEvent", function(self, event, arg1)
    if event == "UPDATE_MACROS" then
        ns.Macros.Invalidate()
        MarkMacrosReady()
        ns.QueueMacrosChanged()
    elseif event == "PLAYER_REGEN_DISABLED" then
        ns.Fire("COMBAT_CHANGED", true)
    elseif event == "PLAYER_REGEN_ENABLED" then
        ns.Fire("COMBAT_CHANGED", false)
    elseif event == "PLAYER_LOGOUT" then
        ns.Store.CaptureCurrent()
    elseif event == "ADDON_LOADED" then
        if arg1 == ADDON_NAME then
            self:UnregisterEvent("ADDON_LOADED")
            ns.Store.Init()
        end
    elseif event == "PLAYER_LOGIN" then
        -- WoW Forever characters have a first and a last name, and
        -- UnitFullName returns the last name where other clients put the
        -- realm. Anything there that is not the realm is part of the name.
        local first, second = UnitFullName("player")
        local realm = GetNormalizedRealmName() or ""
        local name = UnitName("player") or first
        if second and second ~= "" and second ~= realm and not name:find(" ", 1, true) then
            name = name .. " " .. second
        end
        ns.charName, ns.charRealm = name, realm
        ns.charKey = name .. "-" .. realm
        -- Version 0.1 keyed characters "First-Last"; move this one's data over.
        ns.Store.MigrateCharacterKey(first .. "-" .. ((second and second ~= "") and second or realm))

        self:RegisterEvent("UPDATE_MACROS")
        self:RegisterEvent("PLAYER_REGEN_DISABLED")
        self:RegisterEvent("PLAYER_REGEN_ENABLED")
        self:RegisterEvent("PLAYER_LOGOUT")

        -- Macros arrive from the server after login and announce themselves
        -- with UPDATE_MACROS. If that never comes (it should), stop waiting.
        local numAccount, numCharacter = GetNumMacros()
        if (numAccount or 0) + (numCharacter or 0) > 0 then
            MarkMacrosReady()
        else
            C_Timer.After(MACROS_READY_TIMEOUT, MarkMacrosReady)
        end
        ns.Fire("LOGIN")
    end
end)

-------------------------------------------------------------------------------
-- Slash commands
-------------------------------------------------------------------------------

SLASH_MACROVAULT1 = "/macrovault"
SLASH_MACROVAULT2 = "/mvault"
SlashCmdList.MACROVAULT = function()
    ns.UI.Toggle()
end
