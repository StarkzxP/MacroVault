local _, ns = ...

-------------------------------------------------------------------------------
-- Icon picker, docked to the right of the main window. Shows Blizzard's own
-- icon list (the one its macro window uses), built on open and released on
-- close, since it holds every icon in the game.
--
-- The client gives icons only as file IDs, without names, so the search
-- looks through what has a name: the spellbook, bags and equipped items. A
-- number is tried as a spell ID, an item ID and an icon file ID.
-------------------------------------------------------------------------------

local IconPicker = {}
ns.IconPicker = IconPicker

local COLUMNS = 8
local ICON_SIZE = 36
local SPACING = 4
local MAX_RESULTS = 400

local frame, box, scrollBar, searchBox, emptyText
local provider, onPick, selectedIcon
local named -- { {name, lower, icon}, ... } gathered once per open, on first search

-------------------------------------------------------------------------------
-- Named icons
-------------------------------------------------------------------------------

local function AddNamed(list, seen, name, icon)
    if not (name and icon) or name == "" then return end
    local key = name .. "\0" .. icon
    if seen[key] then return end
    seen[key] = true
    list[#list + 1] = { name = name, lower = name:lower(), icon = icon }
end

local function GatherSpellbook(list, seen)
    local book = C_SpellBook
    if not (book and book.GetNumSpellBookSkillLines and Enum.SpellBookSpellBank) then return end
    local bank = Enum.SpellBookSpellBank.Player
    for line = 1, book.GetNumSpellBookSkillLines() do
        local lineInfo = book.GetSpellBookSkillLineInfo(line)
        if lineInfo then
            local first = lineInfo.itemIndexOffset + 1
            for slot = first, first + lineInfo.numSpellBookItems - 1 do
                local item = book.GetSpellBookItemInfo(slot, bank)
                if item then
                    AddNamed(list, seen, item.name, item.iconID)
                end
            end
        end
    end
end

local function GatherBags(list, seen)
    local container = C_Container
    if not container then return end
    local lastBag = NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4
    for bag = 0, lastBag do
        for slot = 1, container.GetContainerNumSlots(bag) do
            local info = container.GetContainerItemInfo(bag, slot)
            if info then
                local name = info.itemName or (info.hyperlink and info.hyperlink:match("|h%[(.-)%]|h"))
                AddNamed(list, seen, name, info.iconFileID)
            end
        end
    end
end

local function GatherEquipped(list, seen)
    for slot = INVSLOT_FIRST_EQUIPPED or 1, INVSLOT_LAST_EQUIPPED or 19 do
        local link = GetInventoryItemLink("player", slot)
        if link then
            AddNamed(list, seen, link:match("|h%[(.-)%]|h"), GetInventoryItemTexture("player", slot))
        end
    end
end

local function GetNamed()
    if not named then
        named = {}
        local seen = {}
        GatherSpellbook(named, seen)
        GatherEquipped(named, seen)
        GatherBags(named, seen)
        sort(named, function(a, b) return a.lower < b.lower end)
    end
    return named
end

-- Results: { icon, name } tables, each icon once.
local function Search(text)
    local results, seenIcons = {}, {}
    local function Add(icon, name)
        if icon and not seenIcons[icon] and #results < MAX_RESULTS then
            seenIcons[icon] = true
            results[#results + 1] = { icon = icon, name = name }
        end
    end

    local id = tonumber(text)
    if id then
        local spellIcon = C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(id)
        local spellName = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id)
        Add(spellIcon, spellName and ("Spell: " .. spellName))
        local itemIcon = C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(id)
        local itemName = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)
        Add(itemIcon, itemName and ("Item: " .. itemName))
        Add(id, "Icon file " .. id)
        return results
    end

    local list = GetNamed()
    for i = 1, #list do
        local entry = list[i]
        if entry.lower:find(text, 1, true) then
            Add(entry.icon, entry.name)
        end
    end
    return results
end

-------------------------------------------------------------------------------
-- Grid
-------------------------------------------------------------------------------

local function IconButton_OnClick(self)
    local callback = onPick
    IconPicker.Hide()
    if callback and self.icon then
        callback(self.icon)
    end
end

local function IconButton_OnEnter(self)
    if not self.name then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(self.name, 1, 1, 1)
    GameTooltip:Show()
end

local function IconButton_OnLeave()
    GameTooltip:Hide()
end

-- elementData is an index into Blizzard's list, or a search result.
local function InitIcon(button, data)
    if not button.mvReady then
        button.mvReady = true
        button:SetScript("OnClick", IconButton_OnClick)
        button:SetScript("OnEnter", IconButton_OnEnter)
        button:SetScript("OnLeave", IconButton_OnLeave)
        ns.Skin.IconButton(button)
    end
    local icon, name
    if type(data) == "table" then
        icon, name = data.icon, data.name
    else
        icon = provider and provider:GetIconByIndex(data)
    end
    button.icon, button.name = icon, name
    button.Icon:SetTexture(icon)
    button.Selected:SetShown(icon ~= nil and icon == selectedIcon)
end

local function ShowAll()
    emptyText:Hide()
    if provider then
        box:SetDataProvider(CreateIndexRangeDataProvider(provider:GetNumIcons()))
    end
end

local function OnSearchChanged(self)
    if not frame:IsShown() then return end
    local text = strtrim(self:GetText()):lower()
    if text == "" then
        ShowAll()
        return
    end
    local results = Search(text)
    box:SetDataProvider(CreateDataProvider(results))
    emptyText:SetShown(#results == 0)
end

-------------------------------------------------------------------------------
-- Construction
-------------------------------------------------------------------------------

local function Create()
    local main = ns.UI.frame
    frame = CreateFrame("Frame", "MacroVaultIconPicker", main, "ButtonFrameTemplate")
    frame:SetSize(COLUMNS * (ICON_SIZE + SPACING) + 44, main:GetHeight())
    frame:SetPoint("TOPLEFT", main, "TOPRIGHT", 2, 0)
    frame:EnableMouse(true)
    frame:Hide()

    if ButtonFrameTemplate_HidePortrait then
        ButtonFrameTemplate_HidePortrait(frame)
    end
    if ButtonFrameTemplate_HideButtonBar then
        ButtonFrameTemplate_HideButtonBar(frame)
    end
    if frame.SetTitle then
        frame:SetTitle("Choose an icon")
    end

    local parent = frame.Inset or frame

    searchBox = CreateFrame("EditBox", nil, parent, "SearchBoxTemplate")
    searchBox:SetPoint("TOPLEFT", 12, -6)
    searchBox:SetPoint("TOPRIGHT", -8, -6)
    searchBox:SetHeight(20)
    if searchBox.Instructions then
        searchBox.Instructions:SetText("Search spells and items")
    end
    searchBox:HookScript("OnTextChanged", OnSearchChanged)

    box = CreateFrame("Frame", nil, parent, "WowScrollBoxList")
    box:SetPoint("TOPLEFT", 6, -32)
    box:SetPoint("BOTTOMRIGHT", -20, 6)
    scrollBar = CreateFrame("EventFrame", nil, parent, "MinimalScrollBar")
    scrollBar:SetPoint("TOPLEFT", box, "TOPRIGHT", 4, 0)
    scrollBar:SetPoint("BOTTOMLEFT", box, "BOTTOMRIGHT", 4, 0)

    local view = CreateScrollBoxListGridView(COLUMNS, 0, 0, 0, 0, SPACING, SPACING)
    view:SetElementInitializer("MacroVaultIconButtonTemplate", InitIcon)
    ScrollUtil.InitScrollBoxListWithScrollBar(box, scrollBar, view)

    emptyText = parent:CreateFontString(nil, "ARTWORK", "GameFontDisable")
    emptyText:SetPoint("TOPLEFT", box, "TOPLEFT", 10, -20)
    emptyText:SetPoint("RIGHT", box, "RIGHT", -10, 0)
    emptyText:SetText("Nothing found. Icons can be searched by the name of a spell in your spellbook or an item you carry, or by a spell, item or icon ID.")
    emptyText:Hide()

    frame:SetScript("OnHide", function()
        onPick, selectedIcon, named = nil, nil, nil
        if provider then
            provider:Release()
            provider = nil
        end
    end)

    frame.ScrollBox, frame.ScrollBar, frame.SearchBox, frame.EmptyText = box, scrollBar, searchBox, emptyText
    IconPicker.frame = frame
    ns.Skin.IconPicker(frame)
end

function IconPicker.Toggle(icon, callback)
    if frame and frame:IsShown() then
        IconPicker.Hide()
        return
    end
    if not (IconDataProviderMixin and CreateAndInitFromMixin) then
        ns.Print("The icon list isn't available on this client.")
        return
    end
    if not frame then
        Create()
    end

    selectedIcon, onPick = icon, callback
    local extraType = IconDataProviderExtraType and IconDataProviderExtraType.Spellbook
    provider = CreateAndInitFromMixin(IconDataProviderMixin, extraType)
    frame:Show()
    searchBox:SetText("")
    ShowAll()
end

function IconPicker.Hide()
    if frame then
        frame:Hide()
    end
end
