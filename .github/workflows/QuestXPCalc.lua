-- XPCalc: sums the XP reward of Delver's Call quests ready to turn in,
-- applies the Turbulent Timeways XP buff, and shows how far that carries you.

local ADDON_NAME = ...

XPCalcDB = XPCalcDB or {}

local ROW_HEIGHT = 20
local MAX_ROWS = 20

-- Only quests whose title contains this string are counted (case-insensitive).
local TITLE_FILTER = "delver's call"

-- XP required to go FROM each level TO the next (Midnight, 80-90).
-- Blizzard can retune this in future patches; update here if numbers drift.
local XP_TABLE = {
	[80] = 403725, [81] = 423390, [82] = 443395, [83] = 463740,
	[84] = 484430, [85] = 505455, [86] = 526825, [87] = 548535,
	[88] = 570590, [89] = 592980,
}
local MAX_LEVEL = 90

-- Turbulent Timeways buffs (recurring event).
--   Knowledge of Timeways: +5% XP per stack (up to 3 stacks)
--   Mastery of Timeways:   +30% XP (4 stacks become this)
local MASTERY_SPELL_ID = 1229050
local KNOWLEDGE_NAME = "Knowledge of Timeways" -- matched by name (English client)
local KNOWLEDGE_PER_STACK = 0.05
local MASTERY_BONUS = 0.30

local function GetXPToNextLevel(level)
	if XP_TABLE[level] then
		return XP_TABLE[level]
	elseif level == UnitLevel("player") then
		return UnitXPMax("player")
	end
	return nil
end

----------------------------------------------------------------------
-- Timeways buff detection
----------------------------------------------------------------------

local lastBonus, lastTimeLeft, lastBuffName = 0, nil, nil

-- Returns bonus (e.g. 0.30), seconds remaining, and a display name.
local function ScanTimewaysBuff()
	local masteryName = C_Spell.GetSpellName(MASTERY_SPELL_ID) or "Mastery of Timeways"
	local bonus, expires, name = 0, nil, nil

	for i = 1, 40 do
		local aura = C_UnitAuras.GetAuraDataByIndex("player", i, "HELPFUL")
		if not aura then break end

		if aura.spellId == MASTERY_SPELL_ID or aura.name == masteryName then
			bonus, expires, name = MASTERY_BONUS, aura.expirationTime, masteryName
			break
		elseif aura.name == KNOWLEDGE_NAME then
			local stacks = math.max(aura.applications or 1, 1)
			bonus = stacks * KNOWLEDGE_PER_STACK
			expires = aura.expirationTime
			name = string.format("%s x%d", KNOWLEDGE_NAME, stacks)
		end
	end

	local timeLeft = expires and expires > 0 and (expires - GetTime()) or nil
	return bonus, timeLeft, name
end

local function GetTimewaysBonus()
	if XPCalcDB.timewaysOff then
		return 0, nil, nil
	end
	-- pcall: aura data can be restricted in some combat situations; if the
	-- scan fails, fall back to the last known value instead of erroring.
	local ok, bonus, timeLeft, name = pcall(ScanTimewaysBuff)
	if ok then
		lastBonus, lastTimeLeft, lastBuffName = bonus, timeLeft, name
	end
	return lastBonus, lastTimeLeft, lastBuffName
end

local function FormatDuration(seconds)
	seconds = math.max(0, math.floor(seconds))
	return string.format("%dh %02dm", math.floor(seconds / 3600), math.floor((seconds % 3600) / 60))
end

----------------------------------------------------------------------
-- Calculator window
----------------------------------------------------------------------

local frame = CreateFrame("Frame", "XPCalcFrame", UIParent, "BackdropTemplate")
frame:SetSize(340, 120)
frame:SetPoint("CENTER")
frame:SetMovable(true)
frame:EnableMouse(true)
frame:RegisterForDrag("LeftButton")
frame:SetScript("OnDragStart", frame.StartMoving)
frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
frame:SetBackdrop({
	bgFile = "Interface/Tooltips/UI-Tooltip-Background",
	edgeFile = "Interface/Tooltips/UI-Tooltip-Border",
	tile = true, tileSize = 16, edgeSize = 16,
	insets = { left = 4, right = 4, top = 4, bottom = 4 },
})
frame:SetBackdropColor(0, 0, 0, 0.85)
frame:Hide()

local title = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
title:SetPoint("TOP", 0, -10)
title:SetText("Delver's Call XP Calc")

local buffText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
buffText:SetPoint("TOP", title, "BOTTOM", 0, -4)

local closeButton = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
closeButton:SetPoint("TOPRIGHT", -2, -2)

local refreshButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
refreshButton:SetSize(80, 22)
refreshButton:SetPoint("BOTTOMRIGHT", -10, 10)
refreshButton:SetText("Refresh")

local totalText = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
totalText:SetPoint("BOTTOMLEFT", 10, 12)
totalText:SetWidth(240)
totalText:SetJustifyH("LEFT")

local rows = {}
local function GetRow(i)
	local row = rows[i]
	if not row then
		row = CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
		row:SetSize(20, 20)
		if i == 1 then
			row:SetPoint("TOPLEFT", 12, -50)
		else
			row:SetPoint("TOPLEFT", rows[i - 1], "BOTTOMLEFT", 0, -2)
		end
		row.label = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		row.label:SetPoint("LEFT", row, "RIGHT", 4, 0)
		row.label:SetJustifyH("LEFT")
		row.label:SetWidth(290)
		rows[i] = row
	end
	return row
end

----------------------------------------------------------------------
-- "Enough XP for level 90" banner
----------------------------------------------------------------------

local banner = CreateFrame("Frame", "XPCalcBanner", UIParent)
banner:SetSize(700, 80)
banner:SetPoint("TOP", UIParent, "TOP", 0, -180)
banner:Hide()

local bannerText = banner:CreateFontString(nil, "OVERLAY")
bannerText:SetFont("Fonts\\FRIZQT__.TTF", 36, "OUTLINE")
bannerText:SetPoint("CENTER")
bannerText:SetTextColor(1, 0.82, 0)
bannerText:SetText("You now have enough XP for Level 90!")

local pulse = 0
banner:SetScript("OnUpdate", function(_, elapsed)
	pulse = pulse + elapsed
	bannerText:SetScale(1 + 0.05 * math.sin(pulse * 3))
end)

local wasReady = false -- sound only plays when it flips from false to true
local function UpdateBanner(reachedMax)
	if reachedMax and not wasReady then
		banner:Show()
		PlaySound(SOUNDKIT.READY_CHECK, "Master")
	elseif not reachedMax then
		banner:Hide()
	end
	wasReady = reachedMax
end

----------------------------------------------------------------------
-- Core logic
----------------------------------------------------------------------

local function GetTurnInQuests()
	local list = {}
	for i = 1, C_QuestLog.GetNumQuestLogEntries() do
		local info = C_QuestLog.GetInfo(i)
		if info and not info.isHeader then
			local questID = info.questID
			local title = info.title or ""
			if questID and C_QuestLog.ReadyForTurnIn(questID)
				and string.find(string.lower(title), TITLE_FILTER, 1, true) then
				table.insert(list, {
					questID = questID,
					title = title,
					xp = C_QuestLog.GetQuestLogRewardXP(questID) or 0,
				})
			end
		end
	end
	return list
end

-- Walks the real per-level curve. Returns display text and whether the
-- total XP reaches level 90.
local function FormatLevelProgress(totalXP)
	local level = UnitLevel("player")
	if level >= MAX_LEVEL then
		return string.format("Already at max level (%d).", MAX_LEVEL), true
	end

	local remaining = UnitXP("player") + totalXP
	local levelsGained, workingLevel = 0, level

	while workingLevel < MAX_LEVEL do
		local xpNeeded = GetXPToNextLevel(workingLevel)
		if not xpNeeded or xpNeeded <= 0 or remaining < xpNeeded then break end
		remaining = remaining - xpNeeded
		levelsGained = levelsGained + 1
		workingLevel = workingLevel + 1
	end

	if workingLevel >= MAX_LEVEL then
		return string.format("Reaches level %d, %d xp to spare.", MAX_LEVEL, remaining), true
	end

	local xpNeeded = GetXPToNextLevel(workingLevel)
	if not xpNeeded then
		if levelsGained > 0 then
			return string.format("+%d level(s) (now level %d).", levelsGained, workingLevel), false
		end
		return "Unable to calculate for this level range.", false
	end

	local percent = (remaining / xpNeeded) * 100
	if levelsGained > 0 then
		return string.format("+%d level(s) -> %.1f%% into level %d.",
			levelsGained, percent, workingLevel + 1), false
	end
	return string.format("%.1f%% of the way to level %d.", percent, workingLevel + 1), false
end

local function Refresh()
	local quests = GetTurnInQuests()
	local bonus, timeLeft, buffName = GetTimewaysBonus()
	local multiplier = 1 + bonus
	local totalXP = 0

	-- Buff status line
	if XPCalcDB.timewaysOff then
		buffText:SetText("|cff888888Timeways bonus: disabled|r")
	elseif bonus > 0 then
		buffText:SetText(string.format("|cff33ff99%s: +%d%% xp%s|r",
			buffName or "Timeways", math.floor(bonus * 100 + 0.5),
			timeLeft and ("  (" .. FormatDuration(timeLeft) .. " left)") or ""))
	else
		buffText:SetText("|cff888888No Timeways buff active|r")
	end

	for i = 1, MAX_ROWS do
		local row = GetRow(i)
		local q = quests[i]
		if q then
			local boosted = math.floor(q.xp * multiplier)
			row:Show()
			row.label:Show()
			row.questID = q.questID
			if bonus > 0 then
				row.label:SetText(string.format("%s  |cffffd200(%d |cff33ff99> %d|cffffd200 xp)|r",
					q.title, q.xp, boosted))
			else
				row.label:SetText(string.format("%s  |cffffd200(%d xp)|r", q.title, q.xp))
			end

			local isExcluded = XPCalcDB.excluded[q.questID]
			row:SetChecked(not isExcluded)
			row:SetScript("OnClick", function(self)
				XPCalcDB.excluded[q.questID] = (not self:GetChecked()) or nil
				Refresh()
			end)

			if not isExcluded then
				totalXP = totalXP + boosted
			end
		else
			row:Hide()
			row.label:Hide()
		end
	end

	frame:SetHeight(math.max(90, 56 + math.min(#quests, MAX_ROWS) * ROW_HEIGHT + 44))

	if #quests == 0 then
		totalText:SetText("No Delver's Call quests ready to turn in.")
		UpdateBanner(false)
	else
		local progressText, reachedMax = FormatLevelProgress(totalXP)
		totalText:SetText(string.format("Total: %d xp - %s", totalXP, progressText))
		UpdateBanner(reachedMax)
	end
end

refreshButton:SetScript("OnClick", Refresh)

----------------------------------------------------------------------
-- Events / slash commands
----------------------------------------------------------------------

-- UNIT_AURA fires a lot; coalesce bursts into one refresh.
local refreshQueued = false
local function QueueRefresh()
	if refreshQueued then return end
	refreshQueued = true
	C_Timer.After(0.25, function()
		refreshQueued = false
		Refresh()
	end)
end

local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:RegisterEvent("QUEST_LOG_UPDATE")
eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
eventFrame:RegisterEvent("PLAYER_XP_UPDATE")
eventFrame:RegisterUnitEvent("UNIT_AURA", "player")
eventFrame:SetScript("OnEvent", function(_, event, arg1)
	if event == "ADDON_LOADED" then
		if arg1 == ADDON_NAME then
			-- Saved variables are loaded by now, so set defaults here.
			XPCalcDB.excluded = XPCalcDB.excluded or {}
		end
		return
	end
	-- Always refresh so the banner works even with the window closed.
	QueueRefresh()
end)

SLASH_XPCALC1 = "/xpcalc"
SlashCmdList["XPCALC"] = function(msg)
	msg = strtrim(msg or ""):lower()
	if msg == "timeways" then
		-- Escape hatch: turn the Timeways multiplier off (or back on), e.g.
		-- if the quest log's XP already includes the buff on your client.
		XPCalcDB.timewaysOff = not XPCalcDB.timewaysOff or nil
		print("XPCalc: Timeways bonus " .. (XPCalcDB.timewaysOff and "disabled." or "enabled."))
		Refresh()
	elseif frame:IsShown() then
		frame:Hide()
	else
		frame:Show()
		Refresh()
	end
end
