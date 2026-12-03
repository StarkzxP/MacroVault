local _, ns = ...

-------------------------------------------------------------------------------
-- EllesmereUI look, through its public skinning API (SKINNING_API.md in
-- EllesmereUI). Without EllesmereUI, with its third-party skinning off for
-- MacroVault, or with MacroVault's "EllesmereUI skin" option off, nothing
-- here runs and the window keeps Blizzard's frames.
-------------------------------------------------------------------------------

local Skin = {}
ns.Skin = Skin

local S -- EllesmereUI's skinning facade, once it hands it over

local SELECTED_ALPHA = 0.22
local DROP_ALPHA = 0.18

local function Font(fontString)
    if fontString then S.Font(fontString) end
end

local function Button(button)
    if not button then return end
    S.Button(button)
    S.StateButtonLabel(button)
end

-- Selection and drop highlights follow the user's accent color.
local function ColorHighlights(row)
    local r, g, b = S.GetAccentColor()
    if row.Selected then
        row.Selected:SetColorTexture(r, g, b, SELECTED_ALPHA)
    end
    if row.DropTarget then
        row.DropTarget:SetColorTexture(r, g, b, DROP_ALPHA)
    end
end

function Skin.MacroRow(row)
    if not S then return end
    S.SquareIcon(row.Icon, row)
    Font(row.Name)
    Font(row.Preview)
    Font(row.Tag)
    ColorHighlights(row)
end

function Skin.SourceRow(row)
    if not S then return end
    Font(row.Label)
    Font(row.Count)
    ColorHighlights(row)
end

-- MacroVault's button on Blizzard's macro window.
function Skin.Button(button)
    if not S then return end
    Button(button)
end

function Skin.Header(header)
    if not S then return end
    Font(header.Label)
end

function Skin.IconButton(button)
    if not S then return end
    S.SquareIcon(button.Icon, button)
end

function Skin.IconPicker(frame)
    if not S then return end
    S.Shell(frame)
    if frame.CloseButton then S.CloseButton(frame.CloseButton) end
    if frame.Inset then
        S.Inset(frame.Inset)
        S.Panel(frame.Inset, { inset = true })
    end
    S.ScrollBar(frame.ScrollBar)
    S.EditBox(frame.SearchBox)
    Font(frame.EmptyText)
    if frame.TitleContainer then Font(frame.TitleContainer.TitleText) end
    frame.ScrollBox:ForEachFrame(Skin.IconButton)
end

local function SkinEditor(panel)
    if not panel then return end
    -- Taller than Blizzard's 20px: EllesmereUI's font is bigger and its
    -- border sits on the box itself.
    panel.NameBox:SetHeight(26)
    panel.NameBox:SetPoint("TOPLEFT", panel.IconButton, "TOPRIGHT", 12, 0)
    S.EditBox(panel.NameBox)
    -- Room between the border and the text.
    panel.NameBox:SetTextInsets(6, 6, 0, 0)
    Font(panel.IconHint)
    -- EllesmereUI's border sits on the box's own edge.
    panel.IconHint:SetPoint("TOPLEFT", panel.NameBox, "BOTTOMLEFT", 0, -3)
    S.Panel(panel.BodyWell, { inset = true })
    if panel.BodyScroll.ScrollBar then S.ScrollBar(panel.BodyScroll.ScrollBar) end
    S.SquareIcon(panel.IconButton.Icon, panel.IconButton)
    Button(panel.SaveButton)
    Button(panel.DeleteButton)
    Button(panel.CopyAccountButton)
    Button(panel.CopyCharacterButton)
    Button(panel.CancelButton)
    Button(panel.CancelMoveButton)
end

function Skin.Window(frame)
    if not S then return end
    S.Shell(frame)
    if frame.CloseButton then S.CloseButton(frame.CloseButton) end
    if frame.TitleContainer then Font(frame.TitleContainer.TitleText) end
    ns.UI.PlaceTitleIcon()
    -- Each column on its own darker panel, so the sections read apart.
    for _, inset in ipairs({ frame.SourceInset, frame.ListInset, frame.EditorInset }) do
        S.Inset(inset)
        S.Panel(inset, { inset = true })
    end
    S.ScrollBar(frame.SourceScrollBar)
    S.ScrollBar(frame.ListScrollBar)
    S.EditBox(frame.SearchBox)
    Button(frame.NewButton)
    Button(frame.BlizzardButton)
    Font(frame.Hint)
    SkinEditor(ns.Editor.GetPanel())

    -- Rows made before the skin arrived.
    frame.SourceBox:ForEachFrame(function(row)
        if row.Count then
            Skin.SourceRow(row)
        elseif row.Label then
            Skin.Header(row)
        end
    end)
    frame.ListBox:ForEachFrame(Skin.MacroRow)
end

local function Recolor()
    local frame = ns.UI.frame
    if not frame then return end
    frame.SourceBox:ForEachFrame(ColorHighlights)
    frame.ListBox:ForEachFrame(ColorHighlights)
end

-- EllesmereUI hands over its facade when it is ready, which may be before
-- this addon's saved options are loaded, so the skin is applied once both
-- are there. The "ellesmereSkin" option can turn it off; undoing a skin
-- that was already applied takes a reload.
local facade

local function Activate()
    if S or not facade or not ns.Store.db or not ns.Store.db.options.ellesmereSkin then return end
    S = facade
    S.OnLooksChanged(Recolor)
    -- The windows are built on first open, usually after this.
    if ns.UI.frame then Skin.Window(ns.UI.frame) end
    if ns.IconPicker.frame then Skin.IconPicker(ns.IconPicker.frame) end
end

function Skin.Available()
    return EllesmereUI and EllesmereUI.RegisterSkin and true or false
end

function Skin.IsActive()
    return S ~= nil
end

-- Called when the option changes. Turning it on applies the skin now.
function Skin.Refresh()
    Activate()
end

if Skin.Available() then
    EllesmereUI.RegisterSkin("MacroVault", function(f)
        facade = f
        Activate()
    end)
    ns.On("LOGIN", Activate)
end
