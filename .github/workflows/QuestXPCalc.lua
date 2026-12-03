local dbDefaults = {
    openOnStartup = false,
    minimapAngle = 45,
}

local XP_TABLE_80_TO_90 = {
    [80] = 403725,
    [81] = 423390,
    [82] = 443395,
    [83] = 463740,
    [84] = 484430,
    [85] = 505455,
    [86] = 526825,
    [87] = 548535,
    [88] = 570590,
    [89] = 592980,
}

local TARGET_TITLE = "delver's call"
local SPELL_WINDS = 1214848
local SPELL_SURGE = 1221184
local ITEM_BOTTLE = 239142

local SPELL_TIMEWAYS_MASTERY = 1269518
local TIMEWAYS_KNOWLEDGE_ID = 1269517
local TIMEWAYS_KNOWLEDGE_NAME = "Knowledge of Timeways"
local TIMEWAYS_PER_STACK = 0.05
local TIMEWAYS_MASTERY_BONUS = 0.30

local WARBAND_MENTOR_ACHIEVEMENTS = {
    { id = 42332, bonus = 25 },
    { id = 42331, bonus = 20 },
    { id = 42330, bonus = 15 },
    { id = 42329, bonus = 10 },
    { id = 42328, bonus = 5  },
}

local auraCache = {}

local function HasAura(spellID)
    if InCombatLockdown() then
        return auraCache[spellID] or false
    end

    if C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID then
        local success, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, spellID)
        if success and aura then
            auraCache[spellID] = true
            return true
        end
    end

    auraCache[spellID] = false
    return false
end

local function GetTimewaysBonus()
    if InCombatLockdown() and auraCache.timeways then
        local c = auraCache.timeways
        return c.bonus, c.expires, c.name
    end

    local ok, bonus, expires, name = pcall(function()
        local aura = C_UnitAuras.GetPlayerAuraBySpellID(SPELL_TIMEWAYS_MASTERY)
        if aura then
            return TIMEWAYS_MASTERY_BONUS, aura.expirationTime, "Mastery of Timeways"
        end

        if TIMEWAYS_KNOWLEDGE_ID then
            aura = C_UnitAuras.GetPlayerAuraBySpellID(TIMEWAYS_KNOWLEDGE_ID)
        else
            for i = 1, 40 do
                local a = C_UnitAuras.GetAuraDataByIndex("player", i, "HELPFUL")
                if not a then break end
                if a.name == TIMEWAYS_KNOWLEDGE_NAME then aura = a break end
            end
        end

        if aura then
            local stacks = math.min(math.max(aura.applications or 1, 1), 3)
            return stacks * TIMEWAYS_PER_STACK, aura.expirationTime,
                   "Knowledge of Timeways x" .. stacks
        end
        return 0
    end)

    if ok then
        auraCache.timeways = { bonus = bonus, expires = expires, name = name }
        return bonus, expires, name
    end
    local c = auraCache.timeways
    if c then return c.bonus, c.expires, c.name end
    return 0
end

local function GetWarbandMentorBonus()
    for _, tier in ipairs(WARBAND_MENTOR_ACHIEVEMENTS) do
        local _, _, _, completed = GetAchievementInfo(tier.id)
        if completed then
            return tier.bonus
        end
    end
    return 0
end

local function GetXPRequiredForLevel(level)
    if level < 80 then
        return UnitXPMax("player")
    end
    return XP_TABLE_80_TO_90[level] or 592980
end

local function GetWarModeBonusFraction()
    if C_PvP and C_PvP.GetWarModeRewardBonus then
        local bonus = C_PvP.GetWarModeRewardBonus()
        if bonus and bonus > 0 then
            return bonus / 100
        end
    end
    return 0.10
end

local function IsWarModeActive()
    if C_PvP and C_PvP.IsWarModeDesired then
        return C_PvP.IsWarModeDesired()
    end

    if HasAura(269083) or HasAura(282559) then
        return true
    end

    return false
end

local function IsQuestReady(questID)
    if C_QuestLog.IsComplete(questID) then
        return true
    end
    if C_QuestLog.ReadyForTurnIn and C_QuestLog.ReadyForTurnIn(questID) then
        return true
    end
    return false
end

local function CalculateDelversCallXP()
    local hasWinds = HasAura(SPELL_WINDS)
    local hasSurge = HasAura(SPELL_SURGE)
	local twBonus, twExpires, twName = GetTimewaysBonus()
    local warbandBonus = GetWarbandMentorBonus()
    local warModeActive = IsWarModeActive()
    local playerInSanctuary = IsResting()
    local wmBonusFraction = GetWarModeBonusFraction()

    local bottleCount = 0
    if C_Item and C_Item.GetItemCount then
        bottleCount = C_Item.GetItemCount(ITEM_BOTTLE) or 0
    elseif GetItemCount then
        bottleCount = GetItemCount(ITEM_BOTTLE) or 0
    end

    if InCombatLockdown() and auraCache["hasBottle"] ~= nil then
        bottleCount = auraCache["hasBottle"] and 1 or 0
    else
        auraCache["hasBottle"] = (bottleCount > 0)
    end
    local hasBottleInBags = (bottleCount > 0)

    local totalBonusFraction = 0
    if warbandBonus > 0 then
        totalBonusFraction = totalBonusFraction + (warbandBonus / 100)
    end
    if hasWinds then
        totalBonusFraction = totalBonusFraction + 0.20
    end
    if hasSurge then
        totalBonusFraction = totalBonusFraction + 0.10
    end
	
	totalBonusFraction = totalBonusFraction + twBonus

    local activeMultiplier = 1.00 + totalBonusFraction
    if warModeActive and not playerInSanctuary then
        activeMultiplier = activeMultiplier + wmBonusFraction
    end

    if activeMultiplier < 1.00 then
        activeMultiplier = 1.00
    end

    local questList = {}
    local numEntries = C_QuestLog.GetNumQuestLogEntries()

    for i = 1, numEntries do
        local info = C_QuestLog.GetInfo(i)
        if info and not info.isHeader and not info.isHidden then
            if string.find(info.title:lower(), TARGET_TITLE, 1, true) and IsQuestReady(info.questID) then
                local rawXP = GetQuestLogRewardXP(info.questID) or 0
                if rawXP > 0 then
                    table.insert(questList, rawXP)
                end
            end
        end
    end

    local matchCount = #questList
    local totalXP = 0
    local adjustedQuests = {}

    for idx, rawXP in ipairs(questList) do
        local finalXP = rawXP

        if warModeActive then
            local trueBaseXP = rawXP / activeMultiplier
            local baseWMSlice = math.floor(trueBaseXP * wmBonusFraction + 0.5)

            if matchCount == 10 then
                if idx <= 4 then
                    finalXP = playerInSanctuary and rawXP or (rawXP - baseWMSlice)
                else
                    finalXP = playerInSanctuary and (rawXP + baseWMSlice) or rawXP
                end
            else
                finalXP = rawXP
            end
        end

        totalXP = totalXP + finalXP
        table.insert(adjustedQuests, finalXP)
    end

    local startLevel = UnitLevel("player")
    local currentXP = UnitXP("player")
    local simLevel = startLevel
    local simXP = currentXP
    local questsUsedToCap = 0
    local hitCap = false

    for _, questXP in ipairs(adjustedQuests) do
        if simLevel >= 90 then
            hitCap = true
            break
        end

        simXP = simXP + questXP
        questsUsedToCap = questsUsedToCap + 1

        local xpToNext = GetXPRequiredForLevel(simLevel)
        while simXP >= xpToNext and simLevel < 90 do
            simXP = simXP - xpToNext
            simLevel = simLevel + 1
            xpToNext = GetXPRequiredForLevel(simLevel)
            if simLevel >= 90 then
                hitCap = true
                break
            end
        end
    end

    local finalXPMax = (simLevel >= 90) and 0 or GetXPRequiredForLevel(simLevel)
    local nextLevelPct = (finalXPMax > 0) and ((simXP / finalXPMax) * 100) or 100

    local levelsGained = simLevel - startLevel
    local maxPotentialDriftXP = (levelsGained * 1350 * activeMultiplier) + (matchCount * 2)
    local driftPct = (finalXPMax > 0) and ((maxPotentialDriftXP / finalXPMax) * 100) or 0
    if driftPct < 0.1 and matchCount > 0 then
        driftPct = 0.1
    end

    return {
        matchCount = matchCount,
        questsUsedToCap = questsUsedToCap,
        totalXP = totalXP,
        startLevel = startLevel,
        finalLevel = simLevel,
        remainderXP = simXP,
        maxLevelXP = finalXPMax,
        percentIntoLevel = nextLevelPct,
        driftPct = driftPct,
        hitCap = hitCap,
        warModeActive = warModeActive,
        wmBonusPct = math.floor(wmBonusFraction * 100 + 0.5),
        hasWinds = hasWinds,
        hasSurge = hasSurge,
        hasBottleInBags = hasBottleInBags,
        warbandBonus = warbandBonus,
		timewaysBonus = twBonus,
		timewaysExpires = twExpires,
		timewaysName = twName,
    }
end

local function CreateSleekButton(parent, width, height, text)
    local btn = CreateFrame("Button", nil, parent, "BackdropTemplate")
    btn:SetSize(width, height)
    btn:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8",
        edgeSize = 1,
    })
    btn:SetBackdropColor(0.12, 0.16, 0.22, 0.9)
    btn:SetBackdropBorderColor(0.25, 0.32, 0.40, 0.8)

    local fontString = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fontString:SetPoint("CENTER")
    fontString:SetText(text)
    btn.text = fontString

    btn:SetScript("OnEnter", function(self)
        self:SetBackdropColor(0.18, 0.24, 0.32, 1.0)
        self:SetBackdropBorderColor(0.4, 0.55, 0.7, 1.0)
    end)
    btn:SetScript("OnLeave", function(self)
        self:SetBackdropColor(0.12, 0.16, 0.22, 0.9)
        self:SetBackdropBorderColor(0.25, 0.32, 0.40, 0.8)
    end)

    return btn
end

local frame = CreateFrame("Frame", "QuestXPCalcFrame", UIParent, "BackdropTemplate")
frame:SetSize(340, 230)
frame:SetPoint("CENTER")
frame:SetMovable(true)
frame:EnableMouse(true)
frame:RegisterForDrag("LeftButton")
frame:SetScript("OnDragStart", frame.StartMoving)
frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
frame:SetClampedToScreen(true)
frame:Hide()

frame:SetBackdrop({
    bgFile = "Interface\\Buttons\\WHITE8x8",
    edgeFile = "Interface\\Buttons\\WHITE8x8",
    edgeSize = 1,
    insets = { left = 1, right = 1, top = 1, bottom = 1 }
})
frame:SetBackdropColor(0.06, 0.08, 0.11, 0.95)
frame:SetBackdropBorderColor(0.25, 0.32, 0.40, 0.8)

local header = CreateFrame("Frame", nil, frame)
header:SetPoint("TOPLEFT", 1, -1)
header:SetPoint("TOPRIGHT", -1, -1)
header:SetHeight(26)

local headerBg = header:CreateTexture(nil, "BACKGROUND")
headerBg:SetAllPoints()
headerBg:SetColorTexture(0.12, 0.16, 0.22, 1.0)

local titleText = header:CreateFontString(nil, "OVERLAY", "GameFontNormal")
titleText:SetPoint("LEFT", header, "LEFT", 10, 0)
titleText:SetText("|cffffd100DELVER'S CALL|r XP TRACKER")

local closeBtn = CreateSleekButton(header, 20, 20, "x")
closeBtn:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -4, -4)
closeBtn.text:SetFontObject("GameFontHighlightSmall")
closeBtn.text:SetTextColor(0.8, 0.8, 0.8, 1)
closeBtn:SetScript("OnClick", function() frame:Hide() end)
closeBtn:HookScript("OnEnter", function(self) self.text:SetTextColor(1, 1, 1, 1) end)
closeBtn:HookScript("OnLeave", function(self) self.text:SetTextColor(0.8, 0.8, 0.8, 1) end)

local infoBlock = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
infoBlock:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -34)
infoBlock:SetJustifyH("LEFT")
infoBlock:SetSpacing(3)
infoBlock:SetWidth(308)

local statusNotice = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
statusNotice:SetPoint("TOPLEFT", infoBlock, "BOTTOMLEFT", 0, -4)
statusNotice:SetJustifyH("LEFT")
statusNotice:SetSpacing(2)
statusNotice:SetWidth(308)

local barContainer = CreateFrame("Frame", nil, frame, "BackdropTemplate")
barContainer:SetSize(308, 18)
barContainer:SetPoint("TOPLEFT", statusNotice, "BOTTOMLEFT", 0, -8)
barContainer:SetBackdrop({
    edgeFile = "Interface\\Buttons\\WHITE8x8",
    edgeSize = 1,
})
barContainer:SetBackdropBorderColor(0.2, 0.25, 0.3, 1)

local statusBar = CreateFrame("StatusBar", nil, barContainer)
statusBar:SetAllPoints()
statusBar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
statusBar:SetStatusBarColor(0.2, 0.7, 1.0)

local barBg = statusBar:CreateTexture(nil, "BACKGROUND")
barBg:SetAllPoints()
barBg:SetColorTexture(0.04, 0.05, 0.07, 0.8)

local barText = statusBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
barText:SetPoint("CENTER", statusBar, "CENTER")

local startupCheckbox = CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
startupCheckbox:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 14, 10)
startupCheckbox:SetSize(20, 20)
local cbLabel = startupCheckbox:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
cbLabel:SetPoint("LEFT", startupCheckbox, "RIGHT", 4, 1)
cbLabel:SetText("Auto Open")

startupCheckbox:SetScript("OnClick", function(self)
    QuestXPCalcDB.openOnStartup = self:GetChecked()
end)

local refreshBtn = CreateSleekButton(frame, 70, 20, "Refresh")
refreshBtn:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -16, 10)

local function UpdateUI()
    local data = CalculateDelversCallXP()

    local projectedString
    if data.finalLevel >= 90 then
        projectedString = string.format("|cffff2525Level 90 (Cap at %d/%d quests)|r", data.questsUsedToCap, data.matchCount)
    else
        projectedString = string.format(
            "|cff00ff00%d|r  (|cffffd100%.1f%%|r |cff888888±%.1f%%|r to |cff00ff00%d|r)",
            data.finalLevel,
            data.percentIntoLevel,
            data.driftPct,
            data.finalLevel + 1
        )
    end

    local warningStr = ""
    if data.hitCap then
        warningStr = string.format("\n|cffff2020⚠ Warning: Hits Cap at %d of %d quests!|r", data.questsUsedToCap, data.matchCount)
    end

    infoBlock:SetText(string.format(
        "Ready to Turn In:  |cffffffff%d quests|r\n" ..
        "Combined XP:        |cffffd100%s XP|r\n\n" ..
        "Current Level:      |cffffffff%d|r  (%s XP)\n" ..
        "Projected Level:    %s%s",
        data.matchCount,
        BreakUpLargeNumbers(data.totalXP),
        data.startLevel,
        BreakUpLargeNumbers(UnitXP("player")),
        projectedString,
        warningStr
    ))

    local notices = {}
    if data.warModeActive then
        if data.matchCount == 10 then
            table.insert(notices, string.format("|cff66ccff[WM Active]|r +%d%% Enlisted on 6 World quests; 4 City base.", data.wmBonusPct))
        else
            table.insert(notices, string.format("|cff66ccff[WM Active]|r +%d%% Enlisted applied to outdoor quests.", data.wmBonusPct))
        end
    end

    if data.hasWinds then
        table.insert(notices, "|cff00ff00[Winds Active]|r Winds of Mysterious Wisdom (+20%) applied.")
    end

    if data.hasSurge then
        table.insert(notices, "|cff00ff00[Surge Active]|r Mysterious Wisdom (+10%) applied.")
    elseif data.hasBottleInBags then
        table.insert(notices, "|cffffaa00[Missing Buff]|r Use Bottle of Mysterious Wisdom for +10% XP!")
    end
	
	if data.timewaysBonus > 0 then
    local left = ""
    if data.timewaysExpires and data.timewaysExpires > 0 then
        local s = math.max(0, data.timewaysExpires - GetTime())
        left = string.format(" (%dh %02dm left)", math.floor(s / 3600), math.floor((s % 3600) / 60))
    end
    table.insert(notices, string.format("|cff00ff00[Timeways]|r %s (+%d%%) applied.%s",
        data.timewaysName, math.floor(data.timewaysBonus * 100 + 0.5), left))
	end

    if data.warbandBonus > 0 then
        table.insert(notices, string.format("|cff00ffcc[Warband Mentor]|r +%d%% Warband XP bonus active.", data.warbandBonus))
    end

    statusNotice:SetText(table.concat(notices, "\n"))
	
	frame:SetHeight(math.max(230, 34 + infoBlock:GetStringHeight() + 4
    + statusNotice:GetStringHeight() + 8 + 18 + 40))

    if data.finalLevel >= 90 then
        statusBar:SetMinMaxValues(0, 1)
        statusBar:SetValue(1)
        barText:SetText(string.format("Level 90 Reached (Caps at %d/%d turn-ins)", data.questsUsedToCap, data.matchCount))
        statusBar:SetStatusBarColor(0.85, 0.15, 0.15)
    else
        statusBar:SetMinMaxValues(0, data.maxLevelXP)
        statusBar:SetValue(data.remainderXP)
        barText:SetText(string.format("Projected: Lvl %d (%s / %s - %.1f%% ±%.1f%%)", 
            data.finalLevel,
            BreakUpLargeNumbers(data.remainderXP), 
            BreakUpLargeNumbers(data.maxLevelXP), 
            data.percentIntoLevel,
            data.driftPct
        ))
        statusBar:SetStatusBarColor(0.18, 0.58, 0.95)
    end
end

refreshBtn:SetScript("OnClick", UpdateUI)

local minimapBtn = CreateFrame("Button", "QuestXPCalcMinimapButton", Minimap)
minimapBtn:SetSize(31, 31)
minimapBtn:SetFrameStrata("MEDIUM")
minimapBtn:SetFrameLevel(8)
minimapBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
minimapBtn:RegisterForDrag("LeftButton")
minimapBtn:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

local icon = minimapBtn:CreateTexture(nil, "BACKGROUND")
icon:SetSize(18, 18)
icon:SetPoint("CENTER", 0, 0)
icon:SetTexture("Interface\\Icons\\inv_misc_coin_01")

local overlay = minimapBtn:CreateTexture(nil, "OVERLAY")
overlay:SetSize(53, 53)
overlay:SetPoint("TOPLEFT")
overlay:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

local function UpdateMinimapPosition(angle)
    local rad = math.rad(angle)
    local radius = 80
    minimapBtn:SetPoint("CENTER", Minimap, "CENTER", math.cos(rad) * radius, math.sin(rad) * radius)
end

minimapBtn:SetScript("OnDragStart", function(self)
    self.isDragging = true
    self:SetScript("OnUpdate", function()
        local mx, my = Minimap:GetCenter()
        local cx, cy = GetCursorPosition()
        local scale = Minimap:GetEffectiveScale()
        cx, cy = cx / scale, cy / scale
        local deg = math.deg(math.atan2(cy - my, cx - mx))
        QuestXPCalcDB.minimapAngle = deg
        UpdateMinimapPosition(deg)
    end)
end)

minimapBtn:SetScript("OnDragStop", function(self)
    self.isDragging = false
    self:SetScript("OnUpdate", nil)
end)

minimapBtn:SetScript("OnClick", function(self, button)
    if button == "LeftButton" then
        if frame:IsShown() then
            frame:Hide()
        else
            frame:Show()
            UpdateUI()
        end
    elseif button == "RightButton" then
        QuestXPCalcDB.openOnStartup = not QuestXPCalcDB.openOnStartup
        startupCheckbox:SetChecked(QuestXPCalcDB.openOnStartup)
        print("|cffffd100[QuestXPCalc]|r Open on startup: " .. (QuestXPCalcDB.openOnStartup and "|cff00ff00Enabled|r" or "|cffff2020Disabled|r"))
    end
end)

minimapBtn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine("Delver's Call XP", 1, 0.82, 0)
    GameTooltip:AddLine("Left-Click: Toggle Window", 1, 1, 1)
    GameTooltip:AddLine("Right-Click: Toggle Startup Launch", 0.7, 0.7, 0.7)
    GameTooltip:AddLine("Drag: Move Minimap Button", 0.7, 0.7, 0.7)
    GameTooltip:Show()
end)

minimapBtn:SetScript("OnLeave", function()
    GameTooltip:Hide()
end)

local hasWarnedForCap = false
local dingedThisSession = false

local function IsSuppressed()
    return UnitLevel("player") >= 90 and not dingedThisSession
end

local eventWatcher = CreateFrame("Frame")
eventWatcher:RegisterEvent("ADDON_LOADED")
eventWatcher:RegisterEvent("PLAYER_LEVEL_UP")
eventWatcher:RegisterEvent("QUEST_LOG_UPDATE")
eventWatcher:RegisterEvent("QUEST_TURNED_IN")
eventWatcher:RegisterEvent("PLAYER_XP_UPDATE")
eventWatcher:RegisterEvent("PLAYER_FLAGS_CHANGED")
eventWatcher:RegisterEvent("ACHIEVEMENT_EARNED")
eventWatcher:RegisterEvent("UNIT_AURA")
eventWatcher:RegisterEvent("BAG_UPDATE_DELAYED")

eventWatcher:SetScript("OnEvent", function(self, event, arg1, ...)
    if event == "UNIT_AURA" and arg1 ~= "player" then
        return
    end

    if event == "ADDON_LOADED" and arg1 == "QuestXPCalc" then
        QuestXPCalcDB = QuestXPCalcDB or {}
        for k, v in pairs(dbDefaults) do
            if QuestXPCalcDB[k] == nil then
                QuestXPCalcDB[k] = v
            end
        end

        UpdateMinimapPosition(QuestXPCalcDB.minimapAngle)
        startupCheckbox:SetChecked(QuestXPCalcDB.openOnStartup)

        if IsSuppressed() then
            minimapBtn:Hide()
            frame:Hide()
            return
        end

        if QuestXPCalcDB.openOnStartup then
            frame:Show()
            UpdateUI()
        end
        return
    end

    if event == "PLAYER_LEVEL_UP" then
        local newLevel = arg1
        if newLevel >= 90 then
            dingedThisSession = true
            print("|cffffd100[QuestXPCalc]|r Level 90 reached! Tracker will stay active until your next logout.")
        end
    end

    if IsSuppressed() then
        if frame:IsShown() then frame:Hide() end
        if minimapBtn:IsShown() then minimapBtn:Hide() end
        return
    end

    if frame:IsShown() then
        UpdateUI()
    end

    local data = CalculateDelversCallXP()
    if data.hitCap then
        if not hasWarnedForCap then
            RaidNotice_AddMessage(RaidWarningFrame, "WARNING: Delver's Call quests will push you OVER Level 90!", ChatTypeInfo["RAID_WARNING"])
            print(string.format("|cffff2020[QuestXPCalc]|r Caps at Level 90 after turning in %d of %d quests!", data.questsUsedToCap, data.matchCount))
            PlaySound(SOUNDKIT.RAID_WARNING)
            hasWarnedForCap = true
        end
    else
        hasWarnedForCap = false
    end
end)

local function ToggleAddonWindow()
    if IsSuppressed() then
        print("|cffffd100[QuestXPCalc]|r You are Level 90. Delver's Call XP tracking is disabled for this character.")
        return
    end

    if frame:IsShown() then
        frame:Hide()
    else
        frame:Show()
        UpdateUI()
    end
end

SLASH_QUESTXPCALC1 = "/xpcalc"
SlashCmdList["QUESTXPCALC"] = ToggleAddonWindow

SLASH_DELVERSCALL1 = "/delverscall"
SlashCmdList["DELVERSCALL"] = ToggleAddonWindow
