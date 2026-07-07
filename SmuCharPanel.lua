-- SmuCharPanel.lua
-- Enchants & Gems tracker for WoW TBC Classic Anniversary
-- Shows enchant and gem status for all equipped items,
-- displayed to the right of the Character Frame.

------------------------------------------------------------------------
-- Slots that accept enchants in TBC Classic
-- Rings are excluded here (only self-enchantable by Enchanters)
------------------------------------------------------------------------
local ENCHANTABLE_SLOTS = {
    [1]  = true,   -- Head      (Arcanum of …)
    [3]  = true,   -- Shoulders (Inscription of …)
    [5]  = true,   -- Chest
    [7]  = true,   -- Legs      (Nethercobra / Cobrahide Leg Armor)
    [8]  = true,   -- Feet
    [9]  = true,   -- Wrists
    [10] = true,   -- Hands
    [15] = true,   -- Back
    [16] = true,   -- Main Hand
    [17] = true,   -- Off Hand / Shield
    [18] = true,   -- Ranged / Thrown
}

------------------------------------------------------------------------
-- All equipment slots in top-down display order
------------------------------------------------------------------------
local SLOT_LIST = {
    { id = 1,  name = "Head"      },
    { id = 2,  name = "Neck"      },
    { id = 3,  name = "Shoulders" },
    { id = 15, name = "Back"      },
    { id = 5,  name = "Chest"     },
    { id = 9,  name = "Wrists"    },
    { id = 10, name = "Hands"     },
    { id = 6,  name = "Waist"     },
    { id = 7,  name = "Legs"      },
    { id = 8,  name = "Feet"      },
    { id = 11, name = "Finger 1"  },
    { id = 12, name = "Finger 2"  },
    { id = 13, name = "Trinket 1" },
    { id = 14, name = "Trinket 2" },
    { id = 16, name = "Main Hand" },
    { id = 17, name = "Off Hand"  },
    { id = 18, name = "Ranged"    },
}

-- Colour codes for each socket type
local SOCKET_COLORS = {
    Meta      = "|cffaaaaaa",
    Red       = "|cffff6060",
    Yellow    = "|cffffff00",
    Blue      = "|cff6699ff",
    Prismatic = "|cffee55ff",
}

local C_GOLD  = "|cffffd700"   -- slot header
local C_GREEN = "|cff33cc33"   -- enchant / gem present
local C_RED   = "|cffff3333"   -- MISSING
local C_GRAY  = "|cffaaaaaa"   -- label text
local C_R     = "|r"

------------------------------------------------------------------------
-- Hidden tooltip used to detect socket types on a base item
------------------------------------------------------------------------
local scanTip = CreateFrame("GameTooltip", "SmuCharPanelScanTip", nil, "GameTooltipTemplate")
scanTip:SetOwner(WorldFrame, "ANCHOR_NONE")

------------------------------------------------------------------------
-- Helper: parse an item link into { itemId, enchantId, gems[1..4] }
-- Uses %d* (zero-or-more digits) so empty fields (::) don't break the match.
-- TBC item link format:
--   |Hitem:itemId:enchantId:gem1:gem2:gem3:gem4:suffixId:uniqueId:...|h
------------------------------------------------------------------------
local function ParseLink(link)
    if not link then return nil end
    local id, eid, g1, g2, g3, g4 =
        link:match("|Hitem:(%d+):(%d*):(%d*):(%d*):(%d*):(%d*)[:|]")
    if not id then return nil end
    return {
        itemId    = tonumber(id),
        enchantId = tonumber(eid) or 0,
        gems      = {
            tonumber(g1) or 0,
            tonumber(g2) or 0,
            tonumber(g3) or 0,
            tonumber(g4) or 0,
        },
    }
end

------------------------------------------------------------------------
-- Helper: scan the EQUIPPED item's tooltip for socket type lines.
-- Using SetInventoryItem is reliable because the item is already loaded.
-- Empty sockets appear as "Red Socket" etc.; filled sockets show gem
-- names (those are detected separately via gem IDs in the link).
------------------------------------------------------------------------
local function ScanEmptySockets(slotId)
    scanTip:ClearLines()
    local ok = pcall(scanTip.SetInventoryItem, scanTip, "player", slotId)
    if not ok or scanTip:NumLines() == 0 then return {} end

    local found = {}
    for i = 1, scanTip:NumLines() do
        local left = _G["SmuCharPanelScanTipTextLeft" .. i]
        if left then
            local t = left:GetText()
            if t then
                if     t:find("Meta Socket")     then table.insert(found, "Meta")
                elseif t:find("Red Socket")       then table.insert(found, "Red")
                elseif t:find("Yellow Socket")    then table.insert(found, "Yellow")
                elseif t:find("Blue Socket")      then table.insert(found, "Blue")
                elseif t:find("Prismatic Socket") then table.insert(found, "Prismatic")
                end
            end
        end
    end
    return found
end

------------------------------------------------------------------------
-- Get the enchant display name for an equipped slot.
-- 1) GetSpellInfo works for traditional Enchanting enchants.
-- 2) For leg kits / blacksmith / LW enchants that have no spell name,
--    diff the live tooltip against the bare (unenchanted) item tooltip
--    to find the line that only the enchant adds.
------------------------------------------------------------------------
local function GetEnchantText(slotId, link, enchantId)
    -- Attempt 1: direct spell lookup
    local spName = GetSpellInfo(enchantId)
    if spName and spName ~= "" then
        return spName:match("^.+ %- (.+)$") or spName
    end

    -- Attempt 2: tooltip diff
    -- Collect lines from the ENCHANTED equipped item
    local equippedLines = {}
    scanTip:ClearLines()
    if pcall(scanTip.SetInventoryItem, scanTip, "player", slotId) then
        for i = 1, scanTip:NumLines() do
            local lt = _G["SmuCharPanelScanTipTextLeft" .. i]
            if lt then equippedLines[i] = lt:GetText() or "" end
        end
    end

    -- Collect lines from the BARE item (enchant stripped from link)
    local bareLines = {}
    local bareLink = link:gsub("(|Hitem:%d+):%d*:%d*:%d*:%d*:%d*:", "%1:0:0:0:0:0:")
    scanTip:ClearLines()
    local bareOk = pcall(scanTip.SetHyperlink, scanTip, bareLink)
    if bareOk and scanTip:NumLines() > 1 then
        for i = 1, scanTip:NumLines() do
            local lt = _G["SmuCharPanelScanTipTextLeft" .. i]
            if lt and lt:GetText() then bareLines[lt:GetText()] = true end
        end
        -- Return first line present only in the enchanted tooltip
        for i = 2, #equippedLines do
            local t = equippedLines[i]
            if t and t ~= "" and not bareLines[t]
               and not t:find("Socket")
               and not t:find("Durability")
               and not t:find("Requires")
               and not t:find("Item Level")
               and not t:find("Soulbound")
               and not t:find("Binds when")
               and not t:find("^Unique")
            then
                -- Strip WoW colour escape codes for plain display
                return (t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")):match("^%s*(.-)%s*$") or t
            end
        end
    end

    return "Enchanted"
end

------------------------------------------------------------------------
-- Main frame (WoW default dialog style)
------------------------------------------------------------------------
local FRAME_W = 230

-- Works with both pre-9.0 (SetBackdrop native) and 9.0+ (BackdropTemplate mixin)
local mainFrame = CreateFrame("Frame", "SmuCharPanelFrame", UIParent, "BackdropTemplate")
mainFrame:SetWidth(FRAME_W)
mainFrame:SetFrameStrata("HIGH")
if mainFrame.SetBackdrop then
    mainFrame:SetBackdrop({
        bgFile   = "Interface\\DialogFrame\\UI-DialogBox-Background",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
        tile     = true, tileSize = 32, edgeSize = 32,
        insets   = { left = 11, right = 12, top = 12, bottom = 11 },
    })
    mainFrame:SetBackdropColor(0, 0, 0, 1)
end

CreateFrame("Button", nil, mainFrame, "UIPanelCloseButton"):SetPoint("TOPRIGHT", mainFrame, "TOPRIGHT", 1, 1)

------------------------------------------------------------------------
-- Display system: table layout with one row per equipment slot.
------------------------------------------------------------------------
local TABLE_X      = 14
local HEADER_Y     = -18
local TABLE_START_Y = -43
local ROW_H        = 20
local ICON_SZ      = 16
local ICON_GAP     = 2
local SLOT_COL_W   = 74
local ENCHANT_COL_W = 44
local GEM_COL_W    = 78
local ENCHANT_X    = TABLE_X + SLOT_COL_W
local GEM_X        = ENCHANT_X + ENCHANT_COL_W + 8

-- WoW's built-in empty-socket slot graphics
local SOCK_EMPTY_TEX = {
    Meta      = "Interface\\ItemSocketingFrame\\UI-EmptySocket-Meta",
    Red       = "Interface\\ItemSocketingFrame\\UI-EmptySocket-Red",
    Yellow    = "Interface\\ItemSocketingFrame\\UI-EmptySocket-Yellow",
    Blue      = "Interface\\ItemSocketingFrame\\UI-EmptySocket-Blue",
    Prismatic = "Interface\\ItemSocketingFrame\\UI-EmptySocket-Prismatic",
}

local headerSlot = mainFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
headerSlot:SetPoint("TOPLEFT", mainFrame, "TOPLEFT", TABLE_X, HEADER_Y)
headerSlot:SetWidth(SLOT_COL_W - 4)
headerSlot:SetJustifyH("LEFT")
headerSlot:SetText("Slot")

local headerEnchant = mainFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
headerEnchant:SetPoint("TOPLEFT", mainFrame, "TOPLEFT", ENCHANT_X, HEADER_Y)
headerEnchant:SetWidth(ENCHANT_COL_W + 6)
headerEnchant:SetJustifyH("CENTER")
headerEnchant:SetText("Enchant")

local headerGems = mainFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
headerGems:SetPoint("TOPLEFT", mainFrame, "TOPLEFT", GEM_X + 2, HEADER_Y)
headerGems:SetWidth(GEM_COL_W)
headerGems:SetJustifyH("LEFT")
headerGems:SetText("Gems")

local headerLine = mainFrame:CreateTexture(nil, "ARTWORK")
headerLine:SetColorTexture(1, 1, 1, 0.15)
headerLine:SetPoint("TOPLEFT", mainFrame, "TOPLEFT", TABLE_X, HEADER_Y - 10)
headerLine:SetPoint("TOPRIGHT", mainFrame, "TOPRIGHT", -14, HEADER_Y - 10)
headerLine:SetHeight(1)

local footerLine = mainFrame:CreateTexture(nil, "ARTWORK")
footerLine:SetColorTexture(1, 1, 1, 0.15)
footerLine:SetPoint("BOTTOMLEFT", mainFrame, "BOTTOMLEFT", TABLE_X, 26)
footerLine:SetPoint("BOTTOMRIGHT", mainFrame, "BOTTOMRIGHT", -14, 26)
footerLine:SetHeight(1)

local footerText = mainFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
footerText:SetPoint("BOTTOMLEFT", mainFrame, "BOTTOMLEFT", TABLE_X, 10)
footerText:SetPoint("BOTTOMRIGHT", mainFrame, "BOTTOMRIGHT", -14, 10)
footerText:SetJustifyH("LEFT")
footerText:SetText(C_GRAY .. "Mouse over enchant icons or gems for details." .. C_R)

local MAX_ROWS = 32
local rowPool = {}
for i = 1, MAX_ROWS do
    local row = CreateFrame("Frame", nil, mainFrame)
    row:SetSize(FRAME_W - (TABLE_X * 2), ROW_H)
    row:SetFrameLevel(mainFrame:GetFrameLevel() + 1)
    row:Hide()

    row.slot = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    row.slot:SetPoint("LEFT", row, "LEFT", 0, 0)
    row.slot:SetWidth(SLOT_COL_W - 4)
    row.slot:SetJustifyH("LEFT")

    row.slotDivider = row:CreateTexture(nil, "ARTWORK")
    row.slotDivider:SetColorTexture(1, 1, 1, 0.08)
    row.slotDivider:SetPoint("TOPLEFT", row, "TOPLEFT", SLOT_COL_W, 0)
    row.slotDivider:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", SLOT_COL_W, 0)
    row.slotDivider:SetWidth(1)

    row.enchantBtn = CreateFrame("Button", nil, row)
    row.enchantBtn:SetSize(14, 14)
    row.enchantBtn:SetPoint("LEFT", row, "LEFT", SLOT_COL_W + 2, 0)
    row.enchantBtn:SetFrameLevel(row:GetFrameLevel() + 1)
    row.enchantBtn.tex = row.enchantBtn:CreateTexture(nil, "ARTWORK")
    row.enchantBtn.tex:SetAllPoints()
    row.enchantBtn:SetScript("OnEnter", function(self)
        if self.tooltipText then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(self.tooltipText, 1, 1, 1, true)
            GameTooltip:Show()
        end
    end)
    row.enchantBtn:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    row.enchantDivider = row:CreateTexture(nil, "ARTWORK")
    row.enchantDivider:SetColorTexture(1, 1, 1, 0.08)
    row.enchantDivider:SetPoint("TOPLEFT", row, "TOPLEFT", GEM_X - TABLE_X - 8, 0)
    row.enchantDivider:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", GEM_X - TABLE_X - 8, 0)
    row.enchantDivider:SetWidth(1)

    row.socketDash = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    row.socketDash:SetPoint("LEFT", row, "LEFT", GEM_X - TABLE_X, 0)
    row.socketDash:SetText("-")
    row.socketDash:Hide()

    row.gemButtons = {}
    for j = 1, 4 do
        local btn = CreateFrame("Button", nil, row)
        btn:SetSize(ICON_SZ, ICON_SZ)
        btn:SetFrameLevel(row:GetFrameLevel() + 1)
        btn.bg = btn:CreateTexture(nil, "ARTWORK")
        btn.bg:SetAllPoints()
        btn:Hide()
        row.gemButtons[j] = btn
    end

    row.divider = row:CreateTexture(nil, "ARTWORK")
    row.divider:SetColorTexture(1, 1, 1, 0.10)
    row.divider:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, -1)
    row.divider:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, -1)
    row.divider:SetHeight(1)

    rowPool[i] = row
end

-- Layout state
local usedRows = 0
local curY = TABLE_START_Y   -- running Y offset from mainFrame TOPLEFT

local function ResetLayout()
    for i = 1, usedRows do rowPool[i]:Hide() end
    usedRows = 0
    curY = TABLE_START_Y
end

local READY_TEX = "Interface\\RaidFrame\\ReadyCheck-Ready"
local NOT_READY_TEX = "Interface\\RaidFrame\\ReadyCheck-NotReady"

local function AddTableRow(slotName, enchantText, enchantShown, enchantMissing, filledGems, emptySockets)
    if usedRows >= MAX_ROWS then return end
    usedRows = usedRows + 1

    local row = rowPool[usedRows]
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", mainFrame, "TOPLEFT", TABLE_X, curY)

    if slotName:find("^Loading") or slotName:find("^No enchantable") then
        row.slot:SetText(slotName)
    else
        row.slot:SetText(C_GOLD .. slotName .. C_R)
    end

    if enchantShown then
        row.enchantBtn:Show()
        row.enchantBtn.tex:SetTexture(READY_TEX)
        row.enchantBtn.tex:SetVertexColor(0.2, 1.0, 0.2)
        row.enchantBtn.tooltipText = enchantText or "Enchanted"
    elseif enchantMissing then
        row.enchantBtn:Show()
        row.enchantBtn.tex:SetTexture(NOT_READY_TEX)
        row.enchantBtn.tex:SetVertexColor(1.0, 0.2, 0.2)
        row.enchantBtn.tooltipText = "Missing enchant"
    else
        row.enchantBtn:Hide()
        row.enchantBtn.tooltipText = nil
    end

    local idx = 1
    if #filledGems == 0 and #emptySockets == 0 then
        row.socketDash:Show()
    else
        row.socketDash:Hide()
    end

    for _, gemId in ipairs(filledGems) do
        local btn = row.gemButtons[idx]
        if btn then
            row.socketDash:Hide()
            btn:ClearAllPoints()
            btn:SetPoint("LEFT", row, "LEFT", GEM_X - TABLE_X + (idx - 1) * (ICON_SZ + ICON_GAP), 0)
            local _, _, _, _, _, _, _, _, _, tex = GetItemInfo(gemId)
            btn.bg:SetTexture(tex or "Interface\\Icons\\INV_Misc_QuestionMark")
            local gid = gemId
            btn:SetScript("OnEnter", function(self)
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:SetHyperlink("item:" .. gid .. ":0:0:0:0:0:0:0")
                GameTooltip:Show()
            end)
            btn:SetScript("OnLeave", function()
                GameTooltip:Hide()
            end)
            btn:Show()
            idx = idx + 1
        end
    end

    for _, sockType in ipairs(emptySockets) do
        local btn = row.gemButtons[idx]
        if btn then
            row.socketDash:Hide()
            btn:ClearAllPoints()
            btn:SetPoint("LEFT", row, "LEFT", GEM_X - TABLE_X + (idx - 1) * (ICON_SZ + ICON_GAP), 0)
            btn.bg:SetTexture(SOCK_EMPTY_TEX[sockType] or SOCK_EMPTY_TEX.Red)
            local st = sockType
            local sc = SOCKET_COLORS[st] or "|cffffffff"
            btn:SetScript("OnEnter", function(self)
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:ClearLines()
                GameTooltip:AddLine(sc .. st .. " Socket|r")
                GameTooltip:AddLine(C_RED .. "MISSING|r")
                GameTooltip:Show()
            end)
            btn:SetScript("OnLeave", function()
                GameTooltip:Hide()
            end)
            btn:Show()
            idx = idx + 1
        end
    end

    for j = idx, 4 do
        if row.gemButtons[j] then
            row.gemButtons[j]:Hide()
        end
    end

    row:Show()
    row.divider:Show()
    curY = curY - ROW_H
end

------------------------------------------------------------------------
-- Data refresh
------------------------------------------------------------------------
-- Classes whose ranged slot holds a non-enchantable item (wand/totem/libram/idol)
local RANGED_SKIP_CLASSES = {
    PRIEST = true, MAGE = true, WARLOCK = true,
    PALADIN = true, SHAMAN = true, DRUID = true,
}

local function IsSupportedOffHand(link)
    if not link then return false end
    local _, _, _, _, _, itemType, itemSubType, _, itemEquipLoc = GetItemInfo(link)
    if itemEquipLoc ~= "INVTYPE_HOLDABLE" and itemEquipLoc ~= "INVTYPE_WEAPONOFFHAND" then
        return false
    end
    return itemType == "Weapon" or (itemType == "Armor" and itemSubType == "Shield")
end

local retryCount = 0

local function UpdateDisplay()
    ResetLayout()
    local anyShown = false
    local _, playerClass = UnitClass("player")

    for _, slot in ipairs(SLOT_LIST) do
        -- Skip ranged slot for classes that use wands/totems/librams/idols
        if slot.id == 18 and RANGED_SKIP_CLASSES[playerClass] then
            -- skip
        else
        local link    = GetInventoryItemLink("player", slot.id)
        local canEnch = ENCHANTABLE_SLOTS[slot.id] or false

        if slot.id == 17 and not IsSupportedOffHand(link) then
            -- skip unsupported off-hand items
        elseif link then
            local parsed = ParseLink(link)
            if parsed then
                local filledGems = {}
                for i = 1, 4 do
                    if parsed.gems[i] > 0 then
                        filledGems[#filledGems + 1] = parsed.gems[i]
                    end
                end

                local emptySockets = ScanEmptySockets(slot.id)

                if canEnch or #filledGems > 0 or #emptySockets > 0 then
                    anyShown = true
                    if canEnch then
                        if parsed.enchantId > 0 then
                            local n = GetEnchantText(slot.id, link, parsed.enchantId)
                            AddTableRow(slot.name, n, true, false, filledGems, emptySockets)
                        else
                            AddTableRow(slot.name, nil, false, true, filledGems, emptySockets)
                        end
                    else
                        AddTableRow(slot.name, nil, false, false, filledGems, emptySockets)
                    end
                end
            end
        end
        end  -- ranged/off-hand skip
    end

    if not anyShown then
        retryCount = retryCount + 1
        if retryCount <= 5 then
            AddTableRow("Loading... (" .. retryCount .. "/5)", nil, false, false, {}, {})
            C_Timer.After(0.5, UpdateDisplay)
        else
            AddTableRow("No enchantable or socketed items found.", nil, false, false, {}, {})
        end
    else
        retryCount = 0
    end
end

------------------------------------------------------------------------
-- Show / hide alongside CharacterFrame
------------------------------------------------------------------------
local function PositionFrame()
    mainFrame:ClearAllPoints()
    mainFrame:SetPoint("TOPLEFT", CharacterFrame, "TOPRIGHT", -32, -12)
    mainFrame:SetPoint("BOTTOMLEFT", CharacterFrame, "BOTTOMRIGHT", -32, 72)
    mainFrame:SetWidth(FRAME_W)
end

local function IsCharacterPaperDollVisible()
    return CharacterFrame and CharacterFrame:IsShown()
        and PaperDollFrame and PaperDollFrame:IsShown()
end

local function RefreshPanelVisibility()
    if not IsCharacterPaperDollVisible() then
        mainFrame:Hide()
        return
    end

    PositionFrame()
    mainFrame:Show()
    retryCount = 0
    UpdateDisplay() -- immediate attempt
    C_Timer.After(0.5, function()
        if mainFrame:IsShown() then
            UpdateDisplay()
        end
    end)
end

local function HookPanelVisibility(frame)
    if frame and frame.HookScript then
        frame:HookScript("OnShow", RefreshPanelVisibility)
        frame:HookScript("OnHide", RefreshPanelVisibility)
    end
end

HookPanelVisibility(CharacterFrame)
HookPanelVisibility(PaperDollFrame)
HookPanelVisibility(ReputationFrame)
HookPanelVisibility(SkillsFrame or SkillFrame)
HookPanelVisibility(TalentFrame or PlayerTalentFrame)
HookPanelVisibility(PVPFrame)

------------------------------------------------------------------------
-- Refresh on gear changes
------------------------------------------------------------------------
local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:SetScript("OnEvent", function(self, event)
    if mainFrame:IsShown() then UpdateDisplay() end
end)

RefreshPanelVisibility()
