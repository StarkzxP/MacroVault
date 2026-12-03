local _, ns = ...

-------------------------------------------------------------------------------
-- The main window: sources on the left, the macro list in the middle, the
-- editor on the right. Built on first open.
-------------------------------------------------------------------------------

local UI = {}
ns.UI = UI

local WIDTH, HEIGHT = 796, 500
local SOURCE_WIDTH = 206
local EDITOR_WIDTH = 270
local ROW_HEIGHT = 36
local SOURCE_HEIGHT = 32
local HEADER_HEIGHT = 22
local ACCOUNT_ICON = "Interface\\Icons\\INV_Misc_Book_09"
local CLASS_ICONS = "Interface\\TargetingFrame\\UI-Classes-Circles"

-- source: key being shown. selected / selectedKey: id and "name\0body" of
-- the selected macro; the key finds it again when indices shift.
local state = { source = nil, selected = nil, selectedKey = nil, filter = "" }
UI.state = state

local frame, sourceBox, listBox, searchBox, emptyText
local otherKeys = {}
local entries = {}
local drag, ghost

local function MacroKey(name, body)
    return name .. "\0" .. body
end

-- The first line that does something: skips blank lines and #showtooltip.
local function Preview(body)
    for line in body:gmatch("[^\n]+") do
        local trimmed = strtrim(line)
        if trimmed ~= "" and trimmed:sub(1, 1) ~= "#" then
            return trimmed
        end
    end
    return strtrim(body:match("[^\n]*") or "")
end

-------------------------------------------------------------------------------
-- Entries
-------------------------------------------------------------------------------

-- Macros of a source, live or from its snapshot, followed by macros on their
-- way to it. Entries: { id, index?, name, icon, display, body, preview, tag?,
-- readOnly?, pending?, transfer?, outgoing? }. "outgoing" is the queued move
-- of the macro to another source.
function UI.BuildEntries(key)
    local list = {}
    local transfers = ns.Store.GetTransfers()

    local outgoing
    for i = 1, #transfers do
        local t = transfers[i]
        if t.move and t.from == key then
            outgoing = outgoing or {}
            outgoing[MacroKey(t.name, t.body)] = t
        end
    end

    local live = ns.IsLive(key)
    local macros
    if live then
        macros = ns.Macros.ReadLive(key)
    else
        local character = ns.Store.GetCharacter(key)
        macros = character and character.macros or {}
    end

    for i = 1, #macros do
        local m = macros[i]
        local out = outgoing and outgoing[MacroKey(m.name, m.body)]
        list[#list + 1] = {
            id = live and m.index or ("s" .. i),
            index = live and m.index or nil,
            name = m.name,
            icon = m.icon,
            display = m.display or m.icon,
            body = m.body,
            preview = Preview(m.body),
            tag = out and ("Pending move to " .. ns.Store.DisplayName(out.to)) or nil,
            outgoing = out,
            readOnly = not live,
        }
    end

    for i = 1, #transfers do
        local t = transfers[i]
        if t.to == key and not t.created then
            list[#list + 1] = {
                id = "t" .. t.id,
                name = t.name,
                icon = t.icon,
                display = t.display or t.icon,
                body = t.body,
                preview = Preview(t.body),
                tag = "Pending",
                readOnly = true,
                pending = true,
                transfer = t,
            }
        end
    end
    return list
end

local function FindSelected()
    local byKey
    for i = 1, #entries do
        local e = entries[i]
        local key = MacroKey(e.name, e.body)
        if e.id == state.selected and (not state.selectedKey or key == state.selectedKey) then
            return e
        end
        if not byKey and key == state.selectedKey then
            byKey = e
        end
    end
    return byKey
end

local function Matches(entry, filter)
    if filter == "" then return true end
    return entry.name:lower():find(filter, 1, true) or entry.body:lower():find(filter, 1, true)
end

-------------------------------------------------------------------------------
-- Refresh
-------------------------------------------------------------------------------

function UI.RefreshList()
    if not (frame and frame:IsShown()) then return end

    entries = UI.BuildEntries(state.source)
    local selectedEntry = FindSelected()
    if selectedEntry then
        state.selected = selectedEntry.id
        state.selectedKey = MacroKey(selectedEntry.name, selectedEntry.body)
    else
        state.selected, state.selectedKey = nil, nil
    end

    local filtered = {}
    for i = 1, #entries do
        if Matches(entries[i], state.filter) then
            filtered[#filtered + 1] = entries[i]
        end
    end
    listBox:SetDataProvider(CreateDataProvider(filtered), ScrollBoxConstants.RetainScrollPosition)

    if #filtered == 0 then
        emptyText:SetText(#entries == 0 and "No macros here yet." or "No macros match your search.")
        emptyText:Show()
    else
        emptyText:Hide()
    end

    ns.Editor.Show(selectedEntry, state.source)
end

function UI.RefreshSources()
    if not (frame and frame:IsShown()) then return end
    local data = {
        { header = "Macros" },
        { key = ns.ACCOUNT },
        { key = ns.charKey },
    }
    local others = ns.Store.GetOtherCharacters(otherKeys)
    if #others > 0 then
        data[#data + 1] = { header = "Other characters" }
        for i = 1, #others do
            data[#data + 1] = { key = others[i] }
        end
    end
    sourceBox:SetDataProvider(CreateDataProvider(data), ScrollBoxConstants.RetainScrollPosition)
end

-- New macros go to the selected source, so only the account or this
-- character, and not in combat. PLAYER_REGEN_DISABLED comes just before the
-- lockdown starts, so the combat handler passes what it knows.
local function UpdateNewButton(inCombat)
    if inCombat == nil then
        inCombat = InCombatLockdown()
    end
    if frame then
        frame.NewButton:SetEnabled(ns.IsLive(state.source) and not inCombat)
    end
end

function UI.Refresh()
    UI.RefreshSources()
    UI.RefreshList()
    UpdateNewButton()
end

-------------------------------------------------------------------------------
-- Selection
-------------------------------------------------------------------------------

function UI.Select(entry)
    if entry and entry.id == state.selected then return end
    ns.Editor.Commit()
    if ns.Editor.IsDirty() then
        ns.Print("Unsaved changes can't be saved in combat. Finish them after combat.")
        return
    end
    state.selected = entry and entry.id
    state.selectedKey = entry and MacroKey(entry.name, entry.body)
    UI.RefreshList()
end

-- Called by the editor after it saved: the macro may have a new index.
function UI.SetSelected(id, name, body)
    state.selected = id
    state.selectedKey = MacroKey(name, body)
end

function UI.SelectSource(key)
    if key == state.source then return end
    ns.Editor.Commit()
    if ns.Editor.IsDirty() then
        ns.Print("Unsaved changes can't be saved in combat. Finish them after combat.")
        return
    end
    state.source = key
    state.selected, state.selectedKey = nil, nil
    UI.Refresh()
    listBox:ScrollToBegin()
end

local function UpdateUnsavedMark(row)
    if row.entry then
        row.Unsaved:SetShown(ns.Editor.IsDirty() and row.entry.id == state.selected)
    end
end

-- With unsaved edits, closing the window (close button, Escape, /mvault)
-- asks first. Escape closes UISpecialFrames with frame:Hide(), so Hide itself
-- is swapped, and only while there is something to lose.
local function GuardedHide(self)
    if ns.Editor.IsDirty() then
        StaticPopup_Show("MACROVAULT_UNSAVED", ns.Editor.GetCurrentName())
        return
    end
    self.Hide = nil
    self:Hide()
end

function UI.UpdateUnsavedMarks()
    if listBox then
        listBox:ForEachFrame(UpdateUnsavedMark)
    end
    if frame then
        frame.Hide = ns.Editor.IsDirty() and GuardedHide or nil
    end
end

function UI.GetSelectedEntry()
    return FindSelected()
end

function UI.NewMacro()
    local key = state.source
    if not ns.IsLive(key) then
        ns.Print("New macros can only be made for the account or for %s.", ns.charName)
        return
    end
    if not ns.CanWrite() then return end
    ns.Editor.Commit()
    local name = "New macro"
    local index = ns.Macros.CreateLive(key, name, ns.QUESTION_MARK_ICON, "")
    if not index then return end
    state.filter = ""
    searchBox:SetText("")
    UI.SetSelected(index, name, "")
    UI.Refresh()
    ns.Editor.FocusName()
end

-------------------------------------------------------------------------------
-- Drag and drop
-------------------------------------------------------------------------------

local function UpdateSourceRowState(row)
    local key = row.data and row.data.key
    if not key then return end
    row.Selected:SetShown(key == state.source)
    row.DropTarget:SetShown(drag ~= nil and key ~= drag.from)
end

local function UpdateSourceStates()
    if sourceBox then
        sourceBox:ForEachFrame(UpdateSourceRowState)
    end
end

local function GhostOnUpdate(self)
    -- The drag normally ends in OnDragStop; if the row that started it was
    -- recycled by its list on the way, the released button still ends it.
    if not IsMouseButtonDown("LeftButton") then
        UI.EndDrag()
        return
    end
    if self.cursor then
        -- The game puts its own cursor back whenever the mouse moves over
        -- something, so the icon is set again every frame. Over the game
        -- world that fight shows as flicker, and a snapshot macro can only be
        -- dropped in this window anyway, so outside it the cursor is normal.
        if frame:IsMouseOver() then
            SetCursor(self.cursor)
            self.cursorSet = true
        elseif self.cursorSet then
            self.cursorSet = false
            ResetCursor()
        end
        return
    end
    local x, y = GetCursorPosition()
    local scale = UIParent:GetEffectiveScale()
    self:ClearAllPoints()
    -- Where the game draws an icon held on the cursor: down and right of the tip.
    self:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / scale, y / scale)
end

-- A macro of a logged-out character has nothing to put on the cursor, so the
-- cursor itself becomes its icon. Without SetCursor an icon follows the mouse.
local function ShowGhost(texture)
    if not ghost then
        ghost = CreateFrame("Frame", nil, UIParent)
        ghost:SetSize(32, 32)
        ghost:SetFrameStrata("TOOLTIP")
        ghost.Icon = ghost:CreateTexture(nil, "ARTWORK")
        ghost.Icon:SetAllPoints()
        ghost:SetScript("OnUpdate", GhostOnUpdate)
    end
    texture = texture or ns.QUESTION_MARK_ICON
    if SetCursor and pcall(SetCursor, texture) then
        ghost.cursor, ghost.cursorSet = texture, true
        ghost.Icon:Hide()
    else
        ghost.cursor, ghost.cursorSet = nil, false
        ghost.Icon:SetTexture(texture)
        ghost.Icon:Show()
    end
    ghost:Show()
    GhostOnUpdate(ghost)
end

local function HideGhost()
    if not ghost or not ghost:IsShown() then return end
    ghost:Hide()
    if ghost.cursorSet then
        ResetCursor()
    end
    ghost.cursor, ghost.cursorSet = nil, false
end

function UI.BeginDrag(entry)
    if entry.pending then return end
    local wasSelected = entry.id == state.selected
    if ns.Editor.Commit() and wasSelected then
        -- The saved version is what moves; its index may have changed.
        entries = UI.BuildEntries(state.source)
        entry = FindSelected() or entry
    end
    drag = { entry = entry, from = state.source }
    if entry.index and not InCombatLockdown() then
        -- On the cursor it can also go straight to an action bar.
        ClearCursor()
        PickupMacro(entry.index)
    else
        ShowGhost(entry.display or entry.icon)
    end
    UpdateSourceStates()
end

local function SourceRowUnderMouse()
    local target
    sourceBox:ForEachFrame(function(row)
        if row.data and row.data.key and row:IsMouseOver() then
            target = row
        end
    end)
    return target
end

-- Drops what is being dragged, or a macro already on the cursor, onto a source.
function UI.DropOnSource(row)
    local to = row.data.key
    local d = drag
    if not d then
        local kind, index = GetCursorInfo()
        if kind ~= "macro" or not index then return false end
        local from = index > ns.MAX_ACCOUNT_MACROS and ns.charKey or ns.ACCOUNT
        local list = ns.Macros.ReadLive(from)
        for i = 1, #list do
            if list[i].index == index then
                d = { entry = list[i], from = from }
                break
            end
        end
        if not d then return false end
    end

    drag = nil
    HideGhost()
    ClearCursor()
    if to ~= d.from then
        ns.Macros.Transfer(d.entry, d.from, to, ns.DropIsMove())
    end
    UpdateSourceStates()
    return true
end

function UI.EndDrag()
    if not drag then return end
    local row = SourceRowUnderMouse()
    if row then
        UI.DropOnSource(row)
        return
    end
    -- Released elsewhere: an action bar takes the macro off the cursor itself.
    drag = nil
    HideGhost()
    UpdateSourceStates()
end

local function CancelDrag()
    if not drag then return end
    drag = nil
    HideGhost()
    UpdateSourceStates()
end

-------------------------------------------------------------------------------
-- Context menus
-------------------------------------------------------------------------------

local function Targets(exclude)
    local list = { ns.ACCOUNT, ns.charKey }
    local others = ns.Store.GetOtherCharacters({})
    for i = 1, #others do
        list[#list + 1] = others[i]
    end
    for i = #list, 1, -1 do
        if list[i] == exclude then
            tremove(list, i)
        end
    end
    return list
end

local function ShowMacroMenu(owner, entry)
    if not MenuUtil then return end
    local from = state.source
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle(entry.name)
        if entry.pending then
            root:CreateButton("Cancel transfer", function()
                ns.Store.CancelTransfer(entry.transfer.id)
            end)
            return
        end
        if entry.outgoing then
            root:CreateButton("Cancel move", function()
                ns.Macros.CancelMove(entry.outgoing)
            end)
            root:CreateDivider()
        end
        local targets = Targets(from)
        local moveMenu = root:CreateButton("Move to")
        local copyMenu = root:CreateButton("Copy to")
        for i = 1, #targets do
            local to = targets[i]
            local label = ns.Store.DisplayName(to)
            moveMenu:CreateButton(label, function()
                ns.Macros.Transfer(entry, from, to, true)
            end)
            copyMenu:CreateButton(label, function()
                ns.Macros.Transfer(entry, from, to, false)
            end)
        end
        if not entry.readOnly then
            root:CreateDivider()
            root:CreateButton("Delete", function()
                ns.Editor.ConfirmDelete(entry)
            end)
        end
    end)
end

local function ShowSourceMenu(owner, key)
    if not MenuUtil or ns.IsLive(key) then return end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle(ns.Store.DisplayName(key))
        root:CreateButton("Forget this character", function()
            StaticPopup_Show("MACROVAULT_FORGET_CHARACTER", ns.Store.DisplayName(key), nil, key)
        end)
    end)
end

-- Closing the window with unsaved edits: save and close, discard and close,
-- or keep editing with the window open.
StaticPopupDialogs.MACROVAULT_UNSAVED = {
    text = "\"%s\" has unsaved changes. They will be lost if you close MacroVault without saving.",
    button1 = SAVE,
    button2 = "Discard",
    button3 = "Keep editing",
    OnAccept = function()
        if InCombatLockdown() then
            ns.Print("Macros can't be saved in combat. Save them when combat ends.")
            return
        end
        ns.Editor.Commit()
        UI.Hide()
    end,
    OnCancel = function(_, _, reason)
        if reason == "clicked" then
            ns.Editor.Discard()
            UI.Hide()
        end
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = false,
    showAlert = true,
}

StaticPopupDialogs.MACROVAULT_FORGET_CHARACTER = {
    text = "Forget %s? MacroVault drops its copy of that character's macros and any transfers to or from it. The character's macros in the game are not touched.",
    button1 = YES,
    button2 = NO,
    OnAccept = function(_, key)
        if state.source == key then
            UI.SelectSource(ns.ACCOUNT)
        end
        ns.Store.ForgetCharacter(key)
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
}

-------------------------------------------------------------------------------
-- Rows
-------------------------------------------------------------------------------

local function MacroRow_OnClick(self, button)
    if button == "RightButton" then
        ShowMacroMenu(self, self.entry)
    else
        UI.Select(self.entry)
    end
end

local function MacroRow_OnEnter(self)
    local entry = self.entry
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(entry.name, 1, 1, 1)
    if entry.body ~= "" then
        GameTooltip:AddLine(entry.body, nil, nil, nil, true)
    end
    if entry.pending then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(("%s this macro when %s logs in."):format(
            entry.transfer.move and "Moves" or "Copies", ns.Store.DisplayName(entry.transfer.to)), 0.5, 0.5, 0.5, true)
    else
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(ns.DragHint(), 0.5, 0.5, 0.5, true)
    end
    GameTooltip:Show()
end

local function HideTooltip()
    GameTooltip:Hide()
end

local function MacroRow_OnDragStart(self)
    UI.BeginDrag(self.entry)
end

local function InitMacroRow(row, entry)
    if not row.mvReady then
        row.mvReady = true
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        row:RegisterForDrag("LeftButton")
        row:SetScript("OnClick", MacroRow_OnClick)
        row:SetScript("OnEnter", MacroRow_OnEnter)
        row:SetScript("OnLeave", HideTooltip)
        row:SetScript("OnDragStart", MacroRow_OnDragStart)
        row:SetScript("OnDragStop", UI.EndDrag)
        ns.Skin.MacroRow(row)
    end
    row.entry = entry
    row.Icon:SetTexture(entry.display or entry.icon or ns.QUESTION_MARK_ICON)
    row.Icon:SetDesaturated(entry.pending or false)
    row.Name:SetText(entry.name)
    row.Preview:SetText(entry.preview)
    row.Tag:SetText(entry.tag or "")
    row.Selected:SetShown(entry.id == state.selected)
    row.Unsaved:SetShown(ns.Editor.IsDirty() and entry.id == state.selected)
    row:SetAlpha(entry.pending and 0.6 or 1)
end

local function SourceRow_OnClick(self, button)
    if button == "RightButton" then
        ShowSourceMenu(self, self.data.key)
        return
    end
    if not UI.DropOnSource(self) then
        UI.SelectSource(self.data.key)
    end
end

local function SourceRow_OnReceiveDrag(self)
    UI.DropOnSource(self)
end

local function SourceRow_OnEnter(self)
    local key = self.data.key
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(ns.Store.DisplayName(key), 1, 1, 1)
    if key == ns.ACCOUNT then
        GameTooltip:AddLine("Shared by every character on the account.", nil, nil, nil, true)
    elseif key == ns.charKey then
        GameTooltip:AddLine("This character's own macros.", nil, nil, nil, true)
    else
        local character = ns.Store.GetCharacter(key)
        if character and character.updated then
            GameTooltip:AddLine("Last seen " .. date("%Y-%m-%d %H:%M", character.updated), nil, nil, nil, true)
        end
        GameTooltip:AddLine("Read-only until that character logs in. Macros dropped here are created then.", 0.5, 0.5, 0.5, true)
    end
    GameTooltip:Show()
end

local function CountIncoming(key)
    local n = 0
    local transfers = ns.Store.GetTransfers()
    for i = 1, #transfers do
        local t = transfers[i]
        if t.to == key and not t.created then
            n = n + 1
        end
    end
    return n
end

local function InitSourceRow(row, data)
    if not row.mvReady then
        row.mvReady = true
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        row:SetScript("OnClick", SourceRow_OnClick)
        row:SetScript("OnReceiveDrag", SourceRow_OnReceiveDrag)
        row:SetScript("OnEnter", SourceRow_OnEnter)
        row:SetScript("OnLeave", HideTooltip)
        ns.Skin.SourceRow(row)
    end
    row.data = data
    local key = data.key
    local count, max

    if key == ns.ACCOUNT then
        row.Icon:SetTexture(ACCOUNT_ICON)
        row.Icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        row.Label:SetText("Account")
        row.Label:SetTextColor(1, 1, 1)
        count, max = ns.Macros.GetCounts(key)
    else
        local character = ns.Store.GetCharacter(key)
        local class = character and character.class
        if key == ns.charKey then
            class = select(2, UnitClass("player"))
            count, max = ns.Macros.GetCounts(key)
        else
            count = character and character.macros and #character.macros or 0
        end
        local coords = class and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[class]
        if coords then
            row.Icon:SetTexture(CLASS_ICONS)
            row.Icon:SetTexCoord(unpack(coords))
        else
            row.Icon:SetTexture(ns.QUESTION_MARK_ICON)
            row.Icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        end
        row.Label:SetText(ns.Store.DisplayName(key))
        local color = class and C_ClassColor and C_ClassColor.GetClassColor(class)
        if color then
            row.Label:SetTextColor(color:GetRGB())
        else
            row.Label:SetTextColor(1, 1, 1)
        end
    end

    local text = max and (count .. "/" .. max) or tostring(count)
    local incoming = CountIncoming(key)
    if incoming > 0 then
        text = text .. " |cff40c040+" .. incoming .. "|r"
    end
    row.Count:SetText(text)
    UpdateSourceRowState(row)
end

local function InitHeader(header, data)
    header.Label:SetText(data.header)
    if not header.mvReady then
        header.mvReady = true
        ns.Skin.Header(header)
    end
end

-------------------------------------------------------------------------------
-- Construction
-------------------------------------------------------------------------------

local function CreateScrollList(parent, top)
    local box = CreateFrame("Frame", nil, parent, "WowScrollBoxList")
    box:SetPoint("TOPLEFT", 4, top)
    box:SetPoint("BOTTOMRIGHT", -18, 4)
    local bar = CreateFrame("EventFrame", nil, parent, "MinimalScrollBar")
    bar:SetPoint("TOPLEFT", box, "TOPRIGHT", 4, 0)
    bar:SetPoint("BOTTOMLEFT", box, "BOTTOMRIGHT", 4, 0)
    box.mvScrollBar = bar
    return box, bar
end

local function BuildOptionsMenu(_, root)
    local options = ns.Store.db.options
    do
        root:CreateTitle("MacroVault options")

        local function IsShiftCopies(value)
            return options.shiftCopies == value
        end
        local function SetShiftCopies(value)
            options.shiftCopies = value
            frame.Hint:SetText(ns.DragHint())
        end
        root:CreateRadio("Drag moves, Shift+drag copies", IsShiftCopies, SetShiftCopies, true)
        root:CreateRadio("Drag copies, Shift+drag moves", IsShiftCopies, SetShiftCopies, false)

        root:CreateDivider()
        root:CreateCheckbox("Open MacroVault instead of Blizzard's macro window",
            function() return options.replaceBlizzard end,
            function() options.replaceBlizzard = not options.replaceBlizzard end)
        root:CreateCheckbox("Put moved macros back on the action bars",
            function() return options.restoreSlots end,
            function() options.restoreSlots = not options.restoreSlots end)
        root:CreateCheckbox("Close in combat and reopen when it ends",
            function() return options.combatHide end,
            function() options.combatHide = not options.combatHide end)
        if ns.Skin.Available() then
            root:CreateCheckbox("Use the EllesmereUI skin",
                function() return options.ellesmereSkin end,
                function()
                    options.ellesmereSkin = not options.ellesmereSkin
                    if options.ellesmereSkin then
                        ns.Skin.Refresh()
                    elseif ns.Skin.IsActive() then
                        StaticPopup_Show("MACROVAULT_RELOAD_SKIN")
                    end
                end)
        end
    end
end

-- Taking the skin off needs a reload.
StaticPopupDialogs.MACROVAULT_RELOAD_SKIN = {
    text = "MacroVault goes back to the Blizzard look after a reload.",
    button1 = "Reload now",
    button2 = "Later",
    OnAccept = function()
        ReloadUI()
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
}

local function CreateOptionsButton()
    -- A DropdownButton opens its menu on click and closes it on the next one.
    local ok, button = pcall(CreateFrame, "DropdownButton", nil, frame)
    if ok and button.SetupMenu then
        button:SetupMenu(BuildOptionsMenu)
    else
        button = CreateFrame("Button", nil, frame)
        button:SetScript("OnClick", function(self)
            if MenuUtil then
                MenuUtil.CreateContextMenu(self, BuildOptionsMenu)
            end
        end)
    end
    button:SetSize(18, 18)
    local close = frame.CloseButton
    if close then
        button:SetPoint("RIGHT", close, "LEFT", -2, 0)
        button:SetFrameLevel(close:GetFrameLevel())
    else
        button:SetPoint("TOPRIGHT", -30, -3)
    end
    local texture = button:CreateTexture(nil, "ARTWORK")
    texture:SetAllPoints()
    if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("QuestLog-icon-setting") then
        texture:SetAtlas("QuestLog-icon-setting")
    else
        texture:SetTexture("Interface\\Buttons\\UI-OptionsButton")
    end
    button.Icon = texture
    button:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    button:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Options", 1, 1, 1)
        GameTooltip:Show()
    end)
    button:HookScript("OnLeave", HideTooltip)
    frame.OptionsButton = button
end

-- Just left of the title's text, which is centered: follows its width.
function UI.PlaceTitleIcon()
    local icon, text = frame.TitleIcon, frame.TitleTextRegion
    if not icon then return end
    -- Above the border and the title bar: Blizzard's border frame sits on a
    -- higher level than the window's own children.
    local level = frame:GetFrameLevel()
    for _, region in ipairs({ frame.NineSlice, frame.TitleContainer, frame.CloseButton }) do
        if region and region.GetFrameLevel then
            level = math.max(level, region:GetFrameLevel())
        end
    end
    icon:SetFrameLevel(level + 2)
    icon:ClearAllPoints()
    -- Whole pixels: at half a pixel the 16px icon loses an edge of its rim.
    icon:SetPoint("RIGHT", text, "CENTER", -math.floor(text:GetStringWidth() / 2 + 0.5) - 4, 0)
end

local function SavePosition(self)
    local point, _, relativePoint, x, y = self:GetPoint(1)
    local saved = ns.Store.db.window
    saved.point, saved.relativePoint, saved.x, saved.y = point, relativePoint, x, y
end

local function CreateWindow()
    frame = CreateFrame("Frame", "MacroVaultFrame", UIParent, "ButtonFrameTemplate")
    frame:SetSize(WIDTH, HEIGHT)
    frame:SetToplevel(true)
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        SavePosition(self)
    end)
    frame:Hide()

    local saved = ns.Store.db.window
    if saved.point then
        frame:SetPoint(saved.point, UIParent, saved.relativePoint, saved.x, saved.y)
    else
        frame:SetPoint("CENTER")
    end

    if ButtonFrameTemplate_HidePortrait then
        ButtonFrameTemplate_HidePortrait(frame)
    end
    if frame.SetTitle then
        frame:SetTitle("MacroVault")
    elseif frame.TitleText then
        frame.TitleText:SetText("MacroVault")
    end
    local titleText = (frame.TitleContainer and frame.TitleContainer.TitleText) or frame.TitleText
    if titleText then
        -- On its own frame above the title bar, which the EllesmereUI skin
        -- paints over the frame's own layers.
        local titleIcon = CreateFrame("Frame", nil, frame)
        titleIcon:SetSize(16, 16)
        local texture = titleIcon:CreateTexture(nil, "OVERLAY")
        texture:SetAllPoints()
        texture:SetTexture(ns.ICON)
        titleIcon.Texture = texture
        frame.TitleIcon, frame.TitleTextRegion = titleIcon, titleText
        UI.PlaceTitleIcon()
    end
    if frame.Inset then
        frame.Inset:Hide()
    end
    tinsert(UISpecialFrames, "MacroVaultFrame")
    -- The close button hides through here, so it asks about unsaved edits.
    frame.onCloseCallback = function()
        UI.Hide()
    end
    CreateOptionsButton()

    -- Columns
    local sourceInset = CreateFrame("Frame", nil, frame, "InsetFrameTemplate")
    sourceInset:SetPoint("TOPLEFT", 6, -26)
    sourceInset:SetPoint("BOTTOMLEFT", 6, 28)
    sourceInset:SetWidth(SOURCE_WIDTH)

    local editorInset = CreateFrame("Frame", nil, frame, "InsetFrameTemplate")
    editorInset:SetPoint("TOPRIGHT", -6, -26)
    editorInset:SetPoint("BOTTOMRIGHT", -6, 28)
    editorInset:SetWidth(EDITOR_WIDTH)

    local listInset = CreateFrame("Frame", nil, frame, "InsetFrameTemplate")
    listInset:SetPoint("TOPLEFT", sourceInset, "TOPRIGHT", 3, 0)
    listInset:SetPoint("BOTTOMRIGHT", editorInset, "BOTTOMLEFT", -3, 0)

    frame.SourceInset, frame.ListInset, frame.EditorInset = sourceInset, listInset, editorInset

    -- Sources
    local sourceBar
    sourceBox, sourceBar = CreateScrollList(sourceInset, -4)
    local sourceView = CreateScrollBoxListLinearView()
    sourceView:SetElementFactory(function(factory, data)
        if data.header then
            factory("MacroVaultHeaderTemplate", InitHeader)
        else
            factory("MacroVaultSourceTemplate", InitSourceRow)
        end
    end)
    sourceView:SetElementExtentCalculator(function(_, data)
        return data.header and HEADER_HEIGHT or SOURCE_HEIGHT
    end)
    ScrollUtil.InitScrollBoxListWithScrollBar(sourceBox, sourceBar, sourceView)

    -- Search and macro list
    searchBox = CreateFrame("EditBox", nil, listInset, "SearchBoxTemplate")
    searchBox:SetPoint("TOPLEFT", 12, -6)
    searchBox:SetPoint("TOPRIGHT", -8, -6)
    searchBox:SetHeight(20)
    if searchBox.Instructions then
        searchBox.Instructions:SetText("Search names and text")
    end
    searchBox:HookScript("OnTextChanged", function(self)
        local filter = strtrim(self:GetText()):lower()
        if filter ~= state.filter then
            state.filter = filter
            UI.RefreshList()
        end
    end)

    local listBar
    listBox, listBar = CreateScrollList(listInset, -30)
    local listView = CreateScrollBoxListLinearView()
    listView:SetElementInitializer("MacroVaultMacroRowTemplate", InitMacroRow)
    listView:SetElementExtent(ROW_HEIGHT)
    ScrollUtil.InitScrollBoxListWithScrollBar(listBox, listBar, listView)

    emptyText = listInset:CreateFontString(nil, "ARTWORK", "GameFontDisable")
    emptyText:SetPoint("CENTER", listBox, "CENTER")

    -- Editor
    ns.Editor.Create(editorInset)

    -- Footer
    local newButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    newButton:SetSize(110, 22)
    newButton:SetPoint("BOTTOMLEFT", 6, 4)
    newButton:SetText("New macro")
    newButton:SetScript("OnClick", UI.NewMacro)
    frame.NewButton = newButton

    local blizzardButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    blizzardButton:SetSize(140, 22)
    blizzardButton:SetPoint("BOTTOMRIGHT", -6, 4)
    blizzardButton:SetText("Blizzard window")
    blizzardButton:SetScript("OnClick", function()
        ns.OpenBlizzardWindow()
    end)
    frame.BlizzardButton = blizzardButton

    local hint = frame:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    hint:SetPoint("LEFT", newButton, "RIGHT", 10, 0)
    hint:SetPoint("RIGHT", blizzardButton, "LEFT", -10, 0)
    hint:SetText(ns.DragHint())
    hint:SetTextColor(0.78, 0.78, 0.78)
    frame.Hint = hint

    frame:SetScript("OnShow", function()
        PlaySound(SOUNDKIT.IG_CHARACTER_INFO_OPEN)
        UI.Refresh()
    end)
    frame:SetScript("OnHide", function()
        PlaySound(SOUNDKIT.IG_CHARACTER_INFO_CLOSE)
        CancelDrag()
        ns.IconPicker.Hide()
    end)

    frame.SourceBox, frame.SourceScrollBar = sourceBox, sourceBar
    frame.ListBox, frame.ListScrollBar = listBox, listBar
    frame.SearchBox = searchBox
    UI.frame = frame
    ns.Skin.Window(frame)
end

-------------------------------------------------------------------------------
-- Show and hide
-------------------------------------------------------------------------------

function UI.Show()
    if not ns.charKey then return end
    if not frame then
        CreateWindow()
    end
    state.source = state.source or ns.ACCOUNT
    UpdateNewButton()
    frame:Show()
    frame:Raise()
    UI.PlaceTitleIcon()
end

function UI.Hide()
    if frame then
        frame:Hide()
    end
end

function UI.Toggle()
    if frame and frame:IsShown() then
        UI.Hide()
    else
        UI.Show()
    end
end

function UI.IsShown()
    return frame ~= nil and frame:IsShown()
end

ns.On("MACROS_CHANGED", function()
    UI.Refresh()
end)

-------------------------------------------------------------------------------
-- Combat
-------------------------------------------------------------------------------

-- Macros can't be written in combat, so by default the window steps aside:
-- it closes when combat starts, unsaved edits kept, and comes back after.
local reopenAfterCombat = false

local COMBAT_POPUPS = { "MACROVAULT_UNSAVED", "MACROVAULT_DELETE", "MACROVAULT_FORGET_CHARACTER" }

ns.On("COMBAT_CHANGED", function(inCombat)
    if not frame then return end
    UpdateNewButton(inCombat)

    if inCombat then
        if frame:IsShown() and ns.Store.db.options.combatHide then
            reopenAfterCombat = true
            for i = 1, #COMBAT_POPUPS do
                StaticPopup_Hide(COMBAT_POPUPS[i])
            end
            -- Past the unsaved-edits question: the edits wait for the reopen.
            frame.Hide = nil
            frame:Hide()
            UI.UpdateUnsavedMarks()
        end
    elseif reopenAfterCombat then
        reopenAfterCombat = false
        UI.Show()
    end
end)
