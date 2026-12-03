local _, ns = ...

-------------------------------------------------------------------------------
-- Opens MacroVault wherever the game opens its macro window (/macro, the
-- game menu, key bindings): all of them go through ShowMacroFrame. The
-- "replaceBlizzard" option turns this off.
--
-- A post-hook, not a replacement: overwriting ShowMacroFrame would run addon
-- code inside the secure chat and menu handlers that call it and taint them.
-- The hook runs after Blizzard's frame is shown and closes it again.
--
-- Blizzard's window also gets a MacroVault button, to switch the other way.
-------------------------------------------------------------------------------

local bypass = false

local function OnShowMacroFrame()
    if bypass or not ns.Store.db.options.replaceBlizzard then return end
    if MacroFrame and MacroFrame:IsShown() then
        HideUIPanel(MacroFrame)
    end
    ns.UI.Show()
end

-- The footer's "Blizzard window" button.
function ns.OpenBlizzardWindow()
    if not ShowMacroFrame then return end
    -- Like picking another macro, switching windows saves pending edits.
    ns.Editor.Commit()
    ns.UI.Hide()
    bypass = true
    local ok, err = pcall(ShowMacroFrame)
    bypass = false
    if not ok then
        geterrorhandler()(err)
    end
end

local function AddButtonToBlizzardWindow()
    local macroFrame = MacroFrame
    if not macroFrame or macroFrame.MacroVaultButton then return end
    -- Just the icon, in the title bar next to the close button.
    local button = CreateFrame("Button", nil, macroFrame)
    button:SetSize(18, 18)
    local close = macroFrame.CloseButton
    if close then
        button:SetPoint("RIGHT", close, "LEFT", -4, 0)
        button:SetFrameLevel(close:GetFrameLevel())
    else
        button:SetPoint("TOPRIGHT", -30, -3)
    end
    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints()
    icon:SetTexture(ns.ICON)
    button:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    button:SetScript("OnClick", function()
        HideUIPanel(macroFrame)
        ns.UI.Show()
    end)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("MacroVault", 1, 1, 1)
        GameTooltip:AddLine("Open this macro window in MacroVault.", nil, nil, nil, true)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    macroFrame.MacroVaultButton = button
end

ns.On("LOGIN", function()
    if ShowMacroFrame then
        hooksecurefunc("ShowMacroFrame", OnShowMacroFrame)
    end
    if EventUtil and EventUtil.ContinueOnAddOnLoaded then
        EventUtil.ContinueOnAddOnLoaded("Blizzard_MacroUI", AddButtonToBlizzardWindow)
    end
end)
