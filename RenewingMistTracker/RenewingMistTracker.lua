local addonName = ...

-- Constants
local RENEWING_MIST_SPELL_ID = 119611      -- Renewing Mist HoT aura
local RENEWING_MIST_ICON_SPELL_ID = 115151 -- cast spell, used only for icon lookup
local MISTWEAVER_SPEC_ID = 270
local GLOW_THRESHOLD_M_PLUS = 5
local GLOW_THRESHOLD_RAID = 12

-- Confirmed in a live 12.0.7 client: Renewing Mist (119611) is NOT on Blizzard's
-- non-secret aura whitelist, so its data is a *secret value* inside restricted
-- content (M+/raid/PvP) — `aura.spellId` cannot be read there by any addon. With
-- this false, the addon shows a neutral "—" in those instances instead of a
-- misleading count; the live scan still works fully in non-restricted content.
-- Set back to true only if a future patch whitelists ReM (re-run the in-game test).
local ASSUME_REM_READABLE = false

-- State
local db
local updatePending
local secretNotified

--======================================================================
-- UI Setup
--======================================================================
local frame = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
frame:SetSize(50, 50)
frame:SetPoint("CENTER", UIParent, "CENTER", 0, -150)
frame:SetMovable(true)
frame:SetClampedToScreen(true)
frame:EnableMouse(true)
frame:RegisterForDrag("LeftButton")
frame:Hide()  -- stay hidden until the first UpdateUI decides visibility

local bg = frame:CreateTexture(nil, "BACKGROUND")
bg:SetPoint("TOPLEFT", frame, "TOPLEFT", -2, 2)
bg:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 2, -2)
bg:SetColorTexture(0, 0, 0, 1)

local icon = frame:CreateTexture(nil, "ARTWORK")
icon:SetAllPoints(frame)
icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

local glow = CreateFrame("Frame", nil, frame, "BackdropTemplate")
glow:SetPoint("TOPLEFT", frame, "TOPLEFT", -5, 5)
glow:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 5, -5)
glow:SetFrameLevel(frame:GetFrameLevel() + 10)
glow:SetBackdrop({
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    edgeSize = 6,
})
glow:SetBackdropBorderColor(0, 1, 0.5, 1)
glow:Hide()

local text = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightOutline")
text:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -2, 2)
text:SetFont("Fonts\\FRIZQT__.TTF", 20, "THICKOUTLINE")

--======================================================================
-- Logic
--======================================================================

-- Resolves the current spec ID across the 11.2.0 deprecation of GetSpecialization.
-- Prefers the modern APIs, falls back to the legacy globals if unavailable.
local function GetCurrentSpecID()
    if PlayerUtil and PlayerUtil.GetCurrentSpecID then
        local ok, id = pcall(PlayerUtil.GetCurrentSpecID)
        if ok and id then return id end
    end
    local getSpec = (C_SpecializationInfo and C_SpecializationInfo.GetSpecialization) or GetSpecialization
    local specIndex = getSpec and getSpec()
    if not specIndex then return nil end
    return (GetSpecializationInfo(specIndex))
end

local function IsMistweaver()
    if select(2, UnitClass("player")) ~= "MONK" then return false end
    return GetCurrentSpecID() == MISTWEAVER_SPEC_ID
end

-- Secrecy-safe predicate. aura.spellId is a *secret value* in restricted content
-- (12.0 aura-secrecy); comparing it can throw, so callers must pcall this.
local function AuraIsMyReM(aura)
    return aura.spellId == RENEWING_MIST_SPELL_ID
        and (aura.isFromPlayerOrPlayerPet == true or aura.sourceUnit == "player")
end

-- Returns: hasReM (bool), sawSecret (bool).
-- Skips (does not crash on) auras whose fields are secret, flagging that it did so.
local function UnitHasMyReM(unit)
    if not UnitExists(unit) then return false, false end
    local i, sawSecret = 1, false
    while true do
        local aura = C_UnitAuras.GetAuraDataByIndex(unit, i, "HELPFUL")
        if not aura then return false, sawSecret end
        local ok, isMine = pcall(AuraIsMyReM, aura)
        if not ok then
            sawSecret = true
        elseif isMine then
            return true, sawSecret
        end
        i = i + 1
    end
end

-- Returns: count (number), blocked (bool).
-- blocked = true means aura data was secret, so the count cannot be trusted at all
-- (restricted content where ReM is not whitelisted). We surface "—" rather than a
-- partial/misleading number even if some units happened to be readable.
local function GetActiveRemCount()
    local count, sawSecret = 0, false

    local has, secret = UnitHasMyReM("player")
    if has then count = count + 1 end
    if secret then sawSecret = true end

    local prefix = IsInRaid() and "raid" or "party"
    local numMembers = IsInRaid() and GetNumGroupMembers() or GetNumSubgroupMembers()
    for i = 1, numMembers do
        local unit = prefix .. i
        if not UnitIsUnit(unit, "player") then
            has, secret = UnitHasMyReM(unit)
            if has then count = count + 1 end
            if secret then sawSecret = true end
        end
    end

    local blocked = (not ASSUME_REM_READABLE) and sawSecret
    return count, blocked
end

local function GetMaxRemTargets()
    if IsInRaid() then
        return GetNumGroupMembers()
    end
    return 1 + GetNumSubgroupMembers()
end

local function UpdateUI()
    if not db or not IsMistweaver() then
        frame:Hide()
        return
    end
    if db.hideInCombat and UnitAffectingCombat("player") then
        frame:Hide()
        return
    end
    if db.hideInInstance and IsInInstance() then
        frame:Hide()
        return
    end

    local count, blocked = GetActiveRemCount()

    if blocked then
        text:SetText("—")
        text:SetTextColor(0.6, 0.6, 0.6)
        glow:Hide()
        if not secretNotified then
            secretNotified = true
            print("|cff00ff88RenewingMistTracker|r: Blizzard verbirgt ReM-Aura-Daten in dieser Instanz (12.0 Aura-Secrecy) – genaue Z\195\164hlung hier nicht m\195\182glich.")
        end
        frame:Show()
        return
    end

    local max = GetMaxRemTargets()
    text:SetText(count .. "/" .. max)

    if count == 0 then text:SetTextColor(1, 0.2, 0.2)
    elseif count < 3 then text:SetTextColor(1, 0.8, 0)
    else text:SetTextColor(0.2, 1, 0.2) end

    local threshold = (db.glowThresholdMPlus and db.glowThresholdRaid)
        and (IsInRaid() and db.glowThresholdRaid or db.glowThresholdMPlus)
        or (IsInRaid() and GLOW_THRESHOLD_RAID or GLOW_THRESHOLD_M_PLUS)
    local atMax = (count == max)
    local atThreshold = (count >= threshold)
    local showGlow = (db.glowOnMaxOnly and atMax) or (not db.glowOnMaxOnly and (atMax or atThreshold))
    if showGlow then glow:Show() else glow:Hide() end

    frame:Show()
end

--======================================================================
-- Boilerplate & Events
--======================================================================

frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
frame:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    if db then
        local p, _, rp, x, y = self:GetPoint()
        db.pos = { p, rp, x, y }
    end
end)

local function ApplyFrameLock()
    if not db then return end
    frame:EnableMouse(true)
    if db.lockFrame then
        frame:RegisterForDrag()
    else
        frame:RegisterForDrag("LeftButton")
    end
end

local function ScheduleUpdate()
    if updatePending then return end
    updatePending = true
    C_Timer.After(0.05, function()
        updatePending = nil
        UpdateUI()
    end)
end

frame:SetScript("OnEvent", function(self, event, arg1)
    if event == "ADDON_LOADED" and arg1 == addonName then
        RenewingMistTrackerDB = RenewingMistTrackerDB or {}
        db = RenewingMistTrackerDB
        if db.lockFrame == nil then db.lockFrame = false end
        if db.glowOnMaxOnly == nil then db.glowOnMaxOnly = false end
        if db.glowThresholdMPlus == nil then db.glowThresholdMPlus = GLOW_THRESHOLD_M_PLUS end
        if db.glowThresholdRaid == nil then db.glowThresholdRaid = GLOW_THRESHOLD_RAID end
        if db.hideInCombat == nil then db.hideInCombat = false end
        if db.hideInInstance == nil then db.hideInInstance = false end
        local info = C_Spell.GetSpellInfo(RENEWING_MIST_ICON_SPELL_ID)
        if info then icon:SetTexture(info.iconID) end
        if db.pos then
            self:ClearAllPoints()
            self:SetPoint(db.pos[1], UIParent, db.pos[2], db.pos[3], db.pos[4])
        end
        ApplyFrameLock()
        if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
            local optFrame = CreateFrame("Frame")
            optFrame.name = "RenewingMistTracker"
            optFrame:SetSize(600, 400)

            local title = optFrame:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
            title:SetPoint("TOPLEFT", 16, -16)
            title:SetText("RenewingMistTracker")

            local function CreateOptionCheckbox(parent, yOffset, labelText, getValue, setValue)
                local cb = CreateFrame("CheckButton", nil, parent)
                cb:SetSize(24, 24)
                cb:SetPoint("TOPLEFT", 16, yOffset)
                local cbBg = cb:CreateTexture(nil, "BACKGROUND")
                cbBg:SetAllPoints(cb)
                cbBg:SetColorTexture(0.3, 0.3, 0.3, 0.8)
                local check = cb:CreateTexture(nil, "ARTWORK")
                check:SetAllPoints(cb)
                check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
                cb:SetCheckedTexture(check)
                cb:SetChecked(getValue())
                cb:SetScript("OnClick", function(self) setValue(self:GetChecked()) end)
                local lbl = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
                lbl:SetPoint("LEFT", cb, "RIGHT", 8, 0)
                lbl:SetText(labelText)
                return cb
            end

            CreateOptionCheckbox(optFrame, -52,  "Rahmen sperren (nicht verschiebbar)",         function() return db.lockFrame     end, function(v) db.lockFrame     = v; ApplyFrameLock() end)
            CreateOptionCheckbox(optFrame, -86,  "Leuchten nur bei Maximum (alle haben Buff)",   function() return db.glowOnMaxOnly end, function(v) db.glowOnMaxOnly = v; UpdateUI() end)
            CreateOptionCheckbox(optFrame, -120, "Nicht im Kampf anzeigen",                      function() return db.hideInCombat  end, function(v) db.hideInCombat  = v; UpdateUI() end)
            CreateOptionCheckbox(optFrame, -154, "Nicht in Instanzen anzeigen",                  function() return db.hideInInstance end, function(v) db.hideInInstance = v; UpdateUI() end)

            local category = Settings.RegisterCanvasLayoutCategory(optFrame, "RenewingMistTracker")
            Settings.RegisterAddOnCategory(category)
        end

    elseif event == "UNIT_AURA" then
        ScheduleUpdate()

    else
        -- PLAYER_ENTERING_WORLD, GROUP_ROSTER_UPDATE, ZONE_CHANGED_NEW_AREA,
        -- PLAYER_REGEN_ENABLED/DISABLED, PLAYER_SPECIALIZATION_CHANGED
        if event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
            secretNotified = nil  -- allow the secrecy notice again in a new zone
        end
        UpdateUI()
    end
end)

frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:RegisterEvent("GROUP_ROSTER_UPDATE")
frame:RegisterEvent("UNIT_AURA")
frame:RegisterEvent("PLAYER_REGEN_ENABLED")
frame:RegisterEvent("PLAYER_REGEN_DISABLED")
frame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
frame:RegisterEvent("PLAYER_SPECIALIZATION_CHANGED")
