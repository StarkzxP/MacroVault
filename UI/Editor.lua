local _, ns = ...

-------------------------------------------------------------------------------
-- The editor column: icon, name and body of the selected macro. Live macros
-- are edited in place and saved when you press Save, pick another macro or
-- close the window; macros of logged-out characters are shown read-only.
-------------------------------------------------------------------------------

local Editor = {}
ns.Editor = Editor

local panel, placeholder
local iconButton, nameBox, iconHint, bodyScroll, bodyBox, counter, info
local saveButton, deleteButton, copyAccountButton, copyCharacterButton, cancelButton, cancelMoveButton

-- Gray for instructions, lighter than GameFontDisableSmall so it reads.
local HINT_R, HINT_G, HINT_B = 0.78, 0.78, 0.78

local current          -- entry shown
local currentSource    -- source key of that entry
local dirty = false    -- fields differ from the saved macro
local pendingIcon      -- icon picked but not saved yet
local loading = false  -- fields are being filled from code, not typed

-------------------------------------------------------------------------------
-- State
-------------------------------------------------------------------------------

local function UpdateCounter()
    local count = ns.LetterCount(bodyBox:GetText())
    counter:SetFormattedText("%d/%d", count, ns.MAX_BODY_LETTERS)
    if count >= ns.MAX_BODY_LETTERS then
        counter:SetTextColor(1, 0.3, 0.3)
    else
        counter:SetTextColor(0.6, 0.6, 0.6)
    end
end

local BUTTON_BOTTOM, BUTTON_STEP = 10, 26
-- Between the top button and the body: counter, unsaved mark and info.
local BODY_GAP = 40

function Editor.UpdateButtons()
    if not panel then return end
    local inCombat = InCombatLockdown()
    local live = current and not current.readOnly
    local snapshot = current and current.readOnly and not current.pending
    local pending = current and current.pending

    saveButton:SetShown(live)
    deleteButton:SetShown(live)
    saveButton:SetEnabled(dirty and not inCombat)
    deleteButton:SetEnabled(not inCombat)

    copyAccountButton:SetShown(snapshot)
    copyCharacterButton:SetShown(snapshot)
    copyAccountButton:SetEnabled(not inCombat)
    copyCharacterButton:SetEnabled(not inCombat)

    cancelButton:SetShown(pending)

    -- Buttons stack up from the bottom; the body ends above them, leaving
    -- room for the counter and two lines of info.
    local outgoing = current and current.outgoing
    local rows = 0
    if live or pending then rows = 1 elseif snapshot then rows = 2 end
    cancelMoveButton:SetShown(outgoing and true or false)
    cancelMoveButton:SetEnabled(not inCombat)
    if outgoing then
        cancelMoveButton:SetPoint("BOTTOM", 0, BUTTON_BOTTOM + rows * BUTTON_STEP)
        rows = rows + 1
    end
    bodyScroll:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -32, BUTTON_BOTTOM + rows * BUTTON_STEP + BODY_GAP)
end

local unsavedMark

-- Every change of "dirty" goes through here, to keep the markers in step.
local function SetDirty(value)
    dirty = value
    if unsavedMark then
        unsavedMark:SetShown(value)
    end
    ns.UI.UpdateUnsavedMarks()
end

local function MarkDirty()
    if loading or dirty then return end
    SetDirty(true)
    Editor.UpdateButtons()
end

-- Drops unsaved edits; the next refresh shows the saved macro again.
function Editor.Discard()
    if not dirty then return end
    SetDirty(false)
    pendingIcon = nil
    current = nil
end

function Editor.IsDirty()
    return dirty
end

function Editor.GetCurrentName()
    local name = nameBox and strtrim(nameBox:GetText()) or ""
    if name == "" and current then
        name = current.name
    end
    return name
end

-------------------------------------------------------------------------------
-- Showing a macro
-------------------------------------------------------------------------------

function Editor.Show(entry, source)
    if not panel then return end

    -- A refresh that brings back the macro being edited keeps the unsaved text.
    if dirty and current and entry and entry.id == current.id then
        current, currentSource = entry, source
        return
    end

    current, currentSource = entry, source
    SetDirty(false)
    pendingIcon = nil
    ns.IconPicker.Hide()

    if not entry then
        placeholder:Show()
        iconButton:Hide()
        nameBox:Hide()
        iconHint:Hide()
        bodyScroll:Hide()
        panel.BodyWell:Hide()
        counter:Hide()
        info:Hide()
        Editor.UpdateButtons()
        return
    end

    placeholder:Hide()
    iconButton:Show()
    nameBox:Show()
    bodyScroll:Show()
    panel.BodyWell:Show()
    counter:Show()

    loading = true
    iconButton.Icon:SetTexture(entry.display or entry.icon or ns.QUESTION_MARK_ICON)
    nameBox:SetText(entry.name)
    nameBox:SetCursorPosition(0)
    bodyBox:SetText(entry.body)
    bodyBox:SetCursorPosition(0)
    bodyScroll:SetVerticalScroll(0)
    loading = false
    UpdateCounter()

    local readOnly = entry.readOnly
    iconHint:SetShown(not readOnly)
    nameBox:SetEnabled(not readOnly)
    bodyBox:SetEnabled(not readOnly)
    if readOnly then
        nameBox:ClearFocus()
        bodyBox:ClearFocus()
    end

    if entry.outgoing then
        info:SetFormattedText("Moves to %s. Done when %s logs in.",
            ns.Store.DisplayName(entry.outgoing.to),
            ns.Store.DisplayName(entry.outgoing.created and entry.outgoing.from or entry.outgoing.to))
        info:Show()
    elseif entry.pending then
        local t = entry.transfer
        info:SetFormattedText("%s from %s. Created when %s logs in.",
            t.move and "Moving" or "Copying", ns.Store.DisplayName(t.from), ns.Store.DisplayName(t.to))
        info:Show()
    elseif readOnly then
        info:SetFormattedText("Saved copy from %s. Drag it onto a character to copy or move it.",
            ns.Store.DisplayName(source))
        info:Show()
    else
        info:Hide()
    end
    copyCharacterButton:SetText("Copy to " .. (ns.charName or "character"))

    Editor.UpdateButtons()
end

function Editor.FocusName()
    if nameBox and nameBox:IsShown() and nameBox:IsEnabled() then
        nameBox:SetFocus()
        nameBox:HighlightText()
    end
end

-------------------------------------------------------------------------------
-- Saving
-------------------------------------------------------------------------------

-- Saves pending edits of a live macro. Returns true if something was saved.
function Editor.Commit()
    if not (dirty and current and current.index) then return false end
    if InCombatLockdown() then return false end

    local name = (strtrim(nameBox:GetText()):gsub("\"", ""))
    if name == "" then
        name = current.name
    end
    local body = bodyBox:GetText()
    local icon = pendingIcon or current.icon

    local newIndex = ns.Macros.EditLive(current.index, name, icon, body)
    SetDirty(false)
    pendingIcon = nil
    ns.UI.SetSelected(newIndex, name, body)
    Editor.UpdateButtons()
    return true
end

function Editor.SetIcon(icon)
    if not (current and current.index) then return end
    pendingIcon = icon
    iconButton.Icon:SetTexture(icon)
    MarkDirty()
end

StaticPopupDialogs.MACROVAULT_DELETE = {
    text = "Delete the macro \"%s\"?",
    button1 = DELETE,
    button2 = CANCEL,
    OnAccept = function(_, data)
        if not ns.CanWrite() then return end
        if current and current.name == data.name and current.body == data.body then
            SetDirty(false)
    pendingIcon = nil
        end
        ns.Macros.DeleteMatching(data.key, data.name, data.body)
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    showAlert = true,
}

function Editor.ConfirmDelete(entry)
    if entry.readOnly then return end
    local key = entry.index > ns.MAX_ACCOUNT_MACROS and ns.charKey or ns.ACCOUNT
    StaticPopup_Show("MACROVAULT_DELETE", entry.name, nil, { key = key, name = entry.name, body = entry.body })
end

-------------------------------------------------------------------------------
-- Shift-click links into the body
-------------------------------------------------------------------------------

-- Like Blizzard's macro window: at the start of a line a link becomes a
-- command (/cast, /use or /equip); anywhere else it becomes the plain name.
local function OnInsertLink(text)
    if not (text and bodyBox and bodyBox:IsVisible() and bodyBox:HasFocus()) then return end
    if ChatEdit_GetActiveWindow and ChatEdit_GetActiveWindow() then return end

    local name = text:match("|h%[(.-)%]|h") or text
    local isItem = text:find("|Hitem:", 1, true) ~= nil
    if isItem then
        name = (C_Item and C_Item.GetItemInfo and C_Item.GetItemInfo(text)) or name
    end

    local cursor = bodyBox:GetCursorPosition()
    local body = bodyBox:GetText()
    if cursor == 0 or body:sub(cursor, cursor) == "\n" then
        local command
        if isItem then
            local hasSpell = C_Item and C_Item.GetItemSpell and C_Item.GetItemSpell(text)
            command = hasSpell and (SLASH_USE1 or "/use") or (SLASH_EQUIP1 or "/equip")
        else
            command = SLASH_CAST1 or "/cast"
        end
        bodyBox:Insert(command .. " " .. name .. "\n")
    else
        bodyBox:Insert(name)
    end
end

-------------------------------------------------------------------------------
-- Construction
-------------------------------------------------------------------------------

local function CreateButton(parent, text, width)
    local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    button:SetSize(width, 22)
    button:SetText(text)
    return button
end

local function BodyOnCursorChanged(self, _, y, _, height)
    local top = -y
    local scroll = bodyScroll:GetVerticalScroll()
    local visible = bodyScroll:GetHeight()
    if top < scroll then
        bodyScroll:SetVerticalScroll(top)
    elseif top + height > scroll + visible then
        bodyScroll:UpdateScrollChildRect()
        bodyScroll:SetVerticalScroll(math.min(top + height - visible, bodyScroll:GetVerticalScrollRange()))
    end
end

function Editor.Create(parent)
    panel = parent

    placeholder = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    placeholder:SetPoint("LEFT", 10, 0)
    placeholder:SetPoint("RIGHT", -10, 0)
    placeholder:SetJustifyH("CENTER")
    placeholder:SetJustifyV("MIDDLE")
    placeholder:SetTextColor(HINT_R, HINT_G, HINT_B)
    placeholder:SetText("Select a macro to edit it.")

    -- Icon: click to change it, drag to put the macro on an action bar.
    iconButton = CreateFrame("Button", nil, panel)
    iconButton:SetSize(40, 40)
    iconButton:SetPoint("TOPLEFT", 10, -10)
    iconButton.Icon = iconButton:CreateTexture(nil, "ARTWORK")
    iconButton.Icon:SetAllPoints()
    iconButton:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    iconButton:RegisterForDrag("LeftButton")
    iconButton:SetScript("OnClick", function()
        if current and not current.readOnly then
            ns.IconPicker.Toggle(pendingIcon or current.icon, Editor.SetIcon)
        end
    end)
    iconButton:SetScript("OnDragStart", function()
        if current and current.index and not InCombatLockdown() then
            Editor.Commit()
            local entry = ns.UI.GetSelectedEntry()
            if entry and entry.index then
                PickupMacro(entry.index)
            end
        end
    end)
    iconButton:SetScript("OnEnter", function(self)
        if not current or current.readOnly then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Click to choose an icon.", 1, 1, 1)
        GameTooltip:AddLine("Drag to put the macro on an action bar.", nil, nil, nil, true)
        GameTooltip:Show()
    end)
    iconButton:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    nameBox = CreateFrame("EditBox", nil, panel, "InputBoxTemplate")
    -- Blizzard's input art is drawn for 20px; EllesmereUI's skin makes it taller.
    nameBox:SetHeight(20)
    nameBox:SetPoint("TOPLEFT", iconButton, "TOPRIGHT", 12, -2)
    nameBox:SetPoint("RIGHT", panel, "RIGHT", -10, 0)
    nameBox:SetAutoFocus(false)
    nameBox:SetMaxLetters(ns.MAX_NAME_LETTERS)
    nameBox:SetScript("OnTextChanged", function(_, userInput)
        if userInput then MarkDirty() end
    end)
    nameBox:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
        bodyBox:SetFocus()
    end)
    nameBox:SetScript("OnEscapePressed", nameBox.ClearFocus)
    nameBox:SetScript("OnTabPressed", function()
        bodyBox:SetFocus()
    end)

    iconHint = panel:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    iconHint:SetPoint("TOPLEFT", nameBox, "BOTTOMLEFT", -4, -3)
    iconHint:SetText("Click the icon to change it.")
    iconHint:SetTextColor(HINT_R, HINT_G, HINT_B)

    -- Body
    bodyScroll = CreateFrame("ScrollFrame", nil, panel, "ScrollFrameTemplate")
    -- The well around it ends 10px from both sides of the column.
    bodyScroll:SetPoint("TOPLEFT", iconButton, "BOTTOMLEFT", 6, -14)
    bodyScroll:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -32, 76)

    bodyBox = CreateFrame("EditBox", nil, bodyScroll)
    bodyBox:SetMultiLine(true)
    bodyBox:SetAutoFocus(false)
    bodyBox:SetFontObject(GameFontHighlightSmall)
    bodyBox:SetMaxLetters(ns.MAX_BODY_LETTERS)
    bodyBox:SetCountInvisibleLetters(true)
    bodyBox:SetWidth(220)
    bodyBox:SetHeight(20)
    bodyBox:SetScript("OnTextChanged", function(_, userInput)
        UpdateCounter()
        if userInput then MarkDirty() end
    end)
    bodyBox:SetScript("OnCursorChanged", BodyOnCursorChanged)
    bodyBox:SetScript("OnEscapePressed", bodyBox.ClearFocus)
    bodyScroll:SetScrollChild(bodyBox)
    bodyScroll:SetScript("OnSizeChanged", function(_, width)
        bodyBox:SetWidth(width)
    end)

    -- Clicking anywhere in the body area focuses the text, not only on a line.
    -- Layers inside the column: well, then click catcher, then the text.
    local base = panel:GetFrameLevel()
    bodyScroll:SetFrameLevel(base + 3)
    local focusCatcher = CreateFrame("Button", nil, panel)
    focusCatcher:SetAllPoints(bodyScroll)
    focusCatcher:SetFrameLevel(base + 2)
    focusCatcher:SetScript("OnClick", function()
        if bodyBox:IsEnabled() then
            bodyBox:SetFocus()
            bodyBox:SetCursorPosition(bodyBox:GetNumLetters())
        end
    end)

    -- Dark well behind the body, like Blizzard's macro text box.
    local well = CreateFrame("Frame", nil, panel, "TooltipBackdropTemplate")
    well:SetPoint("TOPLEFT", bodyScroll, "TOPLEFT", -6, 6)
    well:SetPoint("BOTTOMRIGHT", bodyScroll, "BOTTOMRIGHT", 22, -6)
    well:SetFrameLevel(base + 1)
    panel.BodyWell = well

    counter = panel:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    counter:SetPoint("TOPRIGHT", well, "BOTTOMRIGHT", 0, -4)

    -- Shown while the macro has unsaved changes.
    unsavedMark = CreateFrame("Frame", nil, panel)
    unsavedMark:SetPoint("TOPLEFT", well, "BOTTOMLEFT", 2, -2)
    unsavedMark:SetSize(130, 16)
    unsavedMark:Hide()
    local markIcon = unsavedMark:CreateTexture(nil, "ARTWORK")
    markIcon:SetTexture("Interface\\DialogFrame\\UI-Dialog-Icon-AlertNew")
    markIcon:SetSize(14, 14)
    markIcon:SetPoint("LEFT")
    local markText = unsavedMark:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    markText:SetPoint("LEFT", markIcon, "RIGHT", 3, 0)
    markText:SetText("Unsaved changes")
    unsavedMark.Text = markText
    panel.UnsavedMark = unsavedMark

    info = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    info:SetPoint("TOPLEFT", well, "BOTTOMLEFT", 4, -4)
    info:SetPoint("RIGHT", counter, "LEFT", -6, 0)
    info:SetJustifyH("LEFT")
    info:SetJustifyV("TOP")

    -- Buttons along the bottom of the column.
    saveButton = CreateButton(panel, SAVE or "Save", 120)
    saveButton:SetPoint("BOTTOMLEFT", 10, 10)
    saveButton:SetScript("OnClick", function()
        if Editor.Commit() then
            ns.UI.RefreshList()
        end
    end)

    deleteButton = CreateButton(panel, DELETE or "Delete", 120)
    deleteButton:SetPoint("BOTTOMRIGHT", -10, 10)
    deleteButton:SetScript("OnClick", function()
        if current then
            Editor.ConfirmDelete(current)
        end
    end)

    copyAccountButton = CreateButton(panel, "Copy to Account", 240)
    copyAccountButton:SetPoint("BOTTOM", 0, 36)
    copyAccountButton:SetScript("OnClick", function()
        if current then
            ns.Macros.Transfer(current, currentSource, ns.ACCOUNT, false)
        end
    end)

    copyCharacterButton = CreateButton(panel, "Copy to character", 240)
    copyCharacterButton:SetPoint("BOTTOM", 0, 10)
    copyCharacterButton:SetScript("OnClick", function()
        if current then
            ns.Macros.Transfer(current, currentSource, ns.charKey, false)
        end
    end)

    cancelMoveButton = CreateButton(panel, "Cancel move", 240)
    cancelMoveButton:SetPoint("BOTTOM", 0, 10)
    cancelMoveButton:Hide()
    cancelMoveButton:SetScript("OnClick", function()
        if current and current.outgoing then
            ns.Macros.CancelMove(current.outgoing)
        end
    end)

    cancelButton = CreateButton(panel, "Cancel transfer", 240)
    cancelButton:SetPoint("BOTTOM", 0, 10)
    cancelButton:SetScript("OnClick", function()
        if current and current.transfer then
            ns.Store.CancelTransfer(current.transfer.id)
        end
    end)

    panel.IconHint = iconHint
    panel.IconButton, panel.NameBox, panel.BodyScroll, panel.BodyBox = iconButton, nameBox, bodyScroll, bodyBox
    panel.SaveButton, panel.DeleteButton = saveButton, deleteButton
    panel.CopyAccountButton, panel.CopyCharacterButton, panel.CancelButton = copyAccountButton, copyCharacterButton, cancelButton
    panel.CancelMoveButton = cancelMoveButton

    if ChatFrameUtil and ChatFrameUtil.InsertLink then
        hooksecurefunc(ChatFrameUtil, "InsertLink", OnInsertLink)
    elseif ChatEdit_InsertLink then
        hooksecurefunc("ChatEdit_InsertLink", OnInsertLink)
    end

    Editor.Show(nil)
end

function Editor.GetPanel()
    return panel
end

ns.On("COMBAT_CHANGED", function(inCombat)
    if not inCombat and dirty and not (ns.UI.IsShown()) then
        -- Edits left behind when the window closed in combat.
        Editor.Commit()
    end
    Editor.UpdateButtons()
end)
