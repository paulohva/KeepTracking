--------------------------------------------------------------------------------
-- Keep Tracking: keeps the tracking you choose (Find Herbs, Find Minerals, a
-- hunter's tracks...) on. Whenever one goes off (you died, a loading screen),
-- it is turned back on as soon as you are alive and out of combat.
--
-- What to keep is chosen in the addon's window (/ktr), from the tracking spells
-- this character knows. The first time a character logs in with the addon, the
-- tracking that is on then is checked. /ktr config opens the options.
--------------------------------------------------------------------------------

local ADDON_NAME = ...

local L = {
	backOn = "%s is back on.",
	blocked = "the game didn't let the addon turn tracking on by itself. From now on (until /reload) a button shows up to turn it back on with a click.",
	tracking = "Keep these on:",
	noTracking = "This character knows no tracking spell yet (Find Herbs comes with Herbalism, Find Minerals with Mining).",
	settings = "Options...",
	autoName = "Turn it back on by itself",
	autoTooltip = "On: the addon turns the tracking back on as soon as it can.\n\nOff: a button shows up instead, and one click on it turns it back on.",
	announceName = "Say so in the chat",
	announceTooltip = "A line in the chat each time the addon turns a tracking back on.",
	oneAtATime = "only one tracking can be on at a time: %s is no longer kept, %s is.",
	buttonHint = "Click: turn it back on",
	buttonForget = "Right-click: don't keep it",
	buttonMove = "Shift-drag: move this button",
	combat = "The options can't be opened in combat. Try again after the fight.",
	noOptions = "This game version has no options panel for addons.",
	keeping = "Keeping: %s.",
	nothing = "Nothing is kept: type /ktr to choose.",
	on = "on",
	off = "off",
	forgotten = "%s won't be turned back on any more.",
	help = "/ktr: choose what to keep   /ktr config: options   /ktr status: what is kept",
}
if GetLocale() == "ptBR" then
	L.backOn = "%s religado."
	L.blocked = "o jogo não deixou o addon religar o rastreamento sozinho. A partir de agora (até um /reload) aparece um botão para religar com um clique."
	L.tracking = "Manter ligado:"
	L.noTracking = "Este personagem ainda não conhece nenhum feitiço de rastreamento (Encontrar Ervas vem com Herborismo, Encontrar Minerais com Mineração)."
	L.settings = "Opções..."
	L.autoName = "Religar sozinho"
	L.autoTooltip = "Ligado: o addon religa o rastreamento assim que puder.\n\nDesligado: aparece um botão no lugar, e um clique nele religa."
	L.announceName = "Avisar no chat"
	L.announceTooltip = "Uma linha no chat cada vez que o addon religa um rastreamento."
	L.oneAtATime = "só dá para ter um rastreamento ligado de cada vez: %s deixa de ser mantido, %s continua."
	L.buttonHint = "Clique: religar"
	L.buttonForget = "Botão direito: não manter mais"
	L.buttonMove = "Shift + arrastar: mover este botão"
	L.combat = "As opções não podem ser abertas em combate. Tente de novo depois da luta."
	L.noOptions = "Esta versão do jogo não tem painel de opções para addons."
	L.keeping = "Mantendo: %s."
	L.nothing = "Nada está sendo mantido: digite /ktr para escolher."
	L.on = "ligado"
	L.off = "desligado"
	L.forgotten = "%s não vai mais ser religado."
	L.help = "/ktr: escolher o que manter   /ktr config: opções   /ktr status: o que está sendo mantido"
end

local function Print(text)
	print("|cffffd100Keep Tracking|r: " .. text)
end

local function Call(fn, ...)
	if type(fn) ~= "function" then return nil end
	local ok, a, b = pcall(fn, ...)
	if ok then return a, b end
end

local db   -- KeepTrackingDB (account): auto, announce, buttonPos
local char -- KeepTrackingCharDB (this character): kept[spellID] = spell name, seeded

local CHECK_DELAY = 2  -- after asking for a tracking: time for the cast (and the global cooldown) before looking again
local MAX_TRIES = 4    -- attempts in a row before falling back to the button

--------------------------------------------------------------------------------
-- The tracking list: only the tracking spells this character knows (entries
-- with a spell ID). The town filters (mailbox, trainers...) are options the
-- game keeps on its own.
--   list[spellID] = { index, name, texture, active }
--------------------------------------------------------------------------------

local function Scan()
	local list, count = {}, 0
	if not C_Minimap then return list, count end
	for index = 1, Call(C_Minimap.GetNumTrackingTypes) or 0 do
		local info = Call(C_Minimap.GetTrackingInfo, index)
		if info then
			local spellID = info.spellID
			if not spellID then
				local filter = Call(C_Minimap.GetTrackingFilter, index)
				spellID = filter and filter.spellID
			end
			if spellID then
				list[spellID] = { index = index, name = info.name or ("#" .. spellID), texture = info.texture, active = info.active and true or false }
				count = count + 1
			end
		end
	end
	return list, count
end

-- the list's spell IDs, by name
local function Sorted(list)
	local ids = {}
	for spellID in pairs(list) do table.insert(ids, spellID) end
	table.sort(ids, function(a, b) return list[a].name < list[b].name end)
	return ids
end

-- the first tracking to keep that the character knows and that is off (lowest spell ID first, so it's always the same one)
local function FirstMissing(list)
	local found
	for spellID in pairs(char.kept) do
		local entry = list[spellID]
		if entry and not entry.active and (not found or spellID < found) then found = spellID end
	end
	return found
end

-- a tracking spell can be cast: alive, out of combat, not on a flight, not casting
local function CanCast()
	if UnitIsDeadOrGhost("player") then return false end
	if (InCombatLockdown and InCombatLockdown()) or UnitAffectingCombat("player") then return false end
	if UnitOnTaxi and UnitOnTaxi("player") then return false end
	if UnitCastingInfo and UnitCastingInfo("player") then return false end
	if UnitChannelInfo and UnitChannelInfo("player") then return false end
	return true
end

--------------------------------------------------------------------------------
-- State
--------------------------------------------------------------------------------

local loading = true  -- between PLAYER_LEAVING_WORLD and PLAYER_ENTERING_WORLD (and before the first)
local blocked = false -- the game refused our SetTracking: only the button from now on
local tries = 0       -- attempts since the last fresh start (coming back to life, end of combat...)
local ours = {}       -- spells we asked to turn on, to say so once they are: [spellID] = true
local lastCall        -- our last SetTracking: { spellID, before = the kept tracking that was on }

local Evaluate, RefreshPanel -- below

local timerAt -- when the scheduled Evaluate runs (one at a time, the soonest wins)
local function Schedule(delay)
	local at = GetTime() + delay
	if timerAt and timerAt <= at then return end
	timerAt = at
	C_Timer.After(delay, function()
		if timerAt ~= at then return end
		timerAt = nil
		Evaluate()
	end)
end

local function SetKept(spellID, name)
	char.kept[spellID] = name
	tries = 0
	Evaluate()
	RefreshPanel()
end

--------------------------------------------------------------------------------
-- The button: used when "Turn it back on by itself" is off, or the game
-- refused. A secure action button, so the click casts the spell like an action
-- bar would. Attributes and visibility only change out of combat.
--------------------------------------------------------------------------------

local button
local buttonSpell -- the spell the button casts now

local function SavePosition()
	local point, _, relativePoint, x, y = button:GetPoint(1)
	db.buttonPos = { point, relativePoint, x, y }
end

local function ShowButtonTooltip()
	if not buttonSpell then return end
	GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
	if not (GameTooltip.SetSpellByID and pcall(GameTooltip.SetSpellByID, GameTooltip, buttonSpell)) then
		GameTooltip:SetText(char.kept[buttonSpell] or "?")
	end
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine(L.buttonHint, 0.5, 0.8, 1)
	GameTooltip:AddLine(L.buttonForget, 0.5, 0.8, 1)
	GameTooltip:AddLine(L.buttonMove, 0.5, 0.5, 0.5)
	GameTooltip:Show()
end

local function Forget(spellID)
	local name = char.kept[spellID]
	if not name then return end
	Print(L.forgotten:format(name))
	SetKept(spellID, nil)
end

local function CreateButton()
	button = CreateFrame("Button", "KeepTrackingButton", UIParent, "SecureActionButtonTemplate")
	button:SetSize(40, 40)
	button:SetFrameStrata("MEDIUM")
	local pos = db.buttonPos
	if pos then
		button:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
	else
		button:SetPoint("CENTER", UIParent, "CENTER", 0, 180)
	end
	button:SetClampedToScreen(true)
	button:Hide()

	button.Icon = button:CreateTexture(nil, "ARTWORK")
	button.Icon:SetAllPoints()
	button.Icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	button:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
	button:SetPushedTexture("Interface\\Buttons\\UI-Quickslot-Depress")

	-- left click casts (the template acts on the mouse button's release); right click is ours
	button:RegisterForClicks("AnyUp", "AnyDown")
	button:SetAttribute("type1", "spell")
	button:SetScript("PostClick", function(_, mouseButton, down)
		if mouseButton == "RightButton" and not down and buttonSpell then Forget(buttonSpell) end
		Schedule(CHECK_DELAY)
	end)

	button:SetMovable(true)
	button:RegisterForDrag("LeftButton")
	button:SetScript("OnDragStart", function(self)
		if IsShiftKeyDown() and not InCombatLockdown() then self:StartMoving() end
	end)
	button:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		SavePosition()
	end)
	button:SetScript("OnEnter", ShowButtonTooltip)
	button:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function ShowButton(entry, spellID)
	if InCombatLockdown() then return end -- PLAYER_REGEN_ENABLED looks again
	if not button then CreateButton() end
	if buttonSpell ~= spellID then
		buttonSpell = spellID
		button:SetAttribute("spell1", spellID)
	end
	button.Icon:SetTexture(entry.texture or 134400) -- question mark
	button:Show()
	if GameTooltip:IsOwned(button) then ShowButtonTooltip() end
end

local function HideButton()
	if button and button:IsShown() and not InCombatLockdown() then button:Hide() end
end

--------------------------------------------------------------------------------
-- The decision, after each change of the tracking list and each event that
-- may let a spell be cast again.
--------------------------------------------------------------------------------

-- turns one missing tracking back on (the others follow, one per check)
local function Restore(list, spellID)
	local entry = list[spellID]
	if not CanCast() then return end -- the events that end what prevents it look again
	if not db.auto or blocked or tries >= MAX_TRIES then
		ShowButton(entry, spellID)
		return
	end
	HideButton()
	tries = tries + 1
	ours[spellID] = true
	local before = {}
	for id in pairs(char.kept) do
		if list[id] and list[id].active then before[id] = true end
	end
	lastCall = { spellID = spellID, before = before }
	Call(C_Minimap.SetTracking, entry.index, true)
	Schedule(CHECK_DELAY)
end

function Evaluate()
	if loading or not char then return end
	local list, count = Scan()
	if count == 0 then return end -- not known yet (logging in), or no tracking spell at all

	-- a character's first time: keep what is on now
	if not char.seeded then
		char.seeded = true
		for spellID, entry in pairs(list) do
			if entry.active then char.kept[spellID] = entry.name end
		end
	end

	-- turning ours on turned another kept one off: only one at a time in this game
	if lastCall then
		local now = list[lastCall.spellID]
		if now and now.active then
			for id in pairs(lastCall.before) do
				local entry = list[id]
				if char.kept[id] and entry and not entry.active then
					char.kept[id] = nil
					Print(L.oneAtATime:format(entry.name, now.name))
				end
			end
			lastCall = nil
			RefreshPanel()
		end
	end

	for spellID in pairs(ours) do
		local entry = list[spellID]
		if entry and entry.active then
			ours[spellID] = nil
			if db.announce then Print(L.backOn:format(entry.name)) end
		end
	end

	local missing = FirstMissing(list)
	if missing then
		Restore(list, missing)
	else
		tries = 0
		ours = {}
		HideButton()
	end
end

--------------------------------------------------------------------------------
-- The window (/ktr): the tracking spells this character knows, each with a
-- check box. Our own frame, filled each time it shows. The gear opens the
-- options (/ktr config).
--------------------------------------------------------------------------------

local PORTRAIT = "Interface\\AddOns\\KeepTracking\\Media\\Portrait"
local WIDTH = 300
local ROW_HEIGHT = 28

local window
local rows = {} -- reused: a check box, the spell's icon and name
local OpenOptions -- below

local function Row(i)
	local row = rows[i]
	if row then return row end
	row = CreateFrame("CheckButton", nil, window.Inset or window, "UICheckButtonTemplate")
	row:SetSize(26, 26)
	row.Icon = row:CreateTexture(nil, "ARTWORK")
	row.Icon:SetSize(20, 20)
	row.Icon:SetPoint("LEFT", row, "RIGHT", 4, 0)
	row.Label = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	row.Label:SetPoint("LEFT", row.Icon, "RIGHT", 6, 0)
	row.Label:SetPoint("RIGHT", window, "RIGHT", -16, 0)
	row.Label:SetJustifyH("LEFT")
	row.Label:SetWordWrap(false)
	row:SetScript("OnClick", function(self)
		SetKept(self.spellID, self:GetChecked() and self.name or nil)
	end)
	row:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		if not (GameTooltip.SetSpellByID and pcall(GameTooltip.SetSpellByID, GameTooltip, self.spellID)) then
			GameTooltip:SetText(self.name)
		end
		GameTooltip:Show()
	end)
	row:SetScript("OnLeave", function() GameTooltip:Hide() end)
	rows[i] = row
	return row
end

function RefreshPanel()
	if not (window and window:IsShown() and char) then return end
	local list = Scan()
	local ids = Sorted(list)
	local inset = window.Inset or window
	for i, spellID in ipairs(ids) do
		local entry, row = list[spellID], Row(i)
		row.spellID, row.name = spellID, entry.name
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", inset, "TOPLEFT", 8, -6 - (i - 1) * ROW_HEIGHT)
		row:SetChecked(char.kept[spellID] ~= nil)
		row.Icon:SetTexture(entry.texture)
		row.Label:SetText(entry.name)
		row:Show()
	end
	for i = #ids + 1, #rows do rows[i]:Hide() end
	window.None:SetShown(#ids == 0)
	-- as tall as the list: title bar and help line above the list, a border below it
	local listHeight = #ids > 0 and (#ids * ROW_HEIGHT + 12) or (window.None:GetStringHeight() + 24)
	window:SetHeight(math.max(140, 92 + listHeight))
end

local function BuildWindow()
	window = CreateFrame("Frame", "KeepTrackingFrame", UIParent, "ButtonFrameTemplate")
	window:SetSize(WIDTH, 200)
	window:SetFrameStrata("DIALOG")
	window:SetToplevel(true)
	window:SetClampedToScreen(true)
	window:SetMovable(true)
	window:EnableMouse(true)
	window:RegisterForDrag("LeftButton")
	window:SetScript("OnDragStart", window.StartMoving)
	window:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		local point, _, relativePoint, x, y = self:GetPoint(1)
		db.windowPos = { point, relativePoint, x, y }
	end)
	local pos = db.windowPos
	if pos then
		window:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
	else
		window:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
	end

	if window.SetTitle then window:SetTitle("Keep Tracking")
	elseif window.TitleText then window.TitleText:SetText("Keep Tracking") end
	if window.SetPortraitToAsset then pcall(window.SetPortraitToAsset, window, PORTRAIT) end
	if ButtonFrameTemplate_HideButtonBar then pcall(ButtonFrameTemplate_HideButtonBar, window) end

	-- one line between the title bar and the list, on the gear's line
	local help = window:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	help:SetPoint("LEFT", window, "TOPLEFT", 64, -43)
	help:SetPoint("RIGHT", window, "TOPRIGHT", -34, -43) -- room for the gear
	help:SetJustifyH("LEFT")
	help:SetWordWrap(false)
	help:SetText(L.tracking)

	window.None = window:CreateFontString(nil, "ARTWORK", "GameFontDisable")
	window.None:SetPoint("TOPLEFT", window.Inset or window, "TOPLEFT", 10, -10)
	window.None:SetPoint("RIGHT", window, "RIGHT", -16, 0)
	window.None:SetJustifyH("LEFT")
	window.None:SetText(L.noTracking)

	-- a small, quiet gear under the title bar, as in Forever Survival Buffs: opens
	-- the options (closing this window, which would cover them)
	local gear = CreateFrame("Button", nil, window)
	gear:SetSize(16, 16)
	gear:SetPoint("TOPRIGHT", window, "TOPRIGHT", -12, -35)
	local gearIcon = gear:CreateTexture(nil, "ARTWORK")
	gearIcon:SetAllPoints()
	if not (gearIcon.SetAtlas and pcall(gearIcon.SetAtlas, gearIcon, "QuestLog-icon-setting")) then
		gearIcon:SetTexture("Interface\\Buttons\\UI-OptionsButton")
	end
	gearIcon:SetDesaturated(true)
	gear:SetAlpha(0.45)
	gear:SetScript("OnClick", function()
		window:Hide()
		OpenOptions()
	end)
	gear:SetScript("OnEnter", function(self)
		self:SetAlpha(1)
		gearIcon:SetDesaturated(false)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine(L.settings, 1, 1, 1)
		GameTooltip:Show()
	end)
	gear:SetScript("OnLeave", function(self)
		self:SetAlpha(0.45)
		gearIcon:SetDesaturated(true)
		GameTooltip:Hide()
	end)

	-- the template's close button uses HideUIPanel, protected in combat: hide directly
	local close = window.CloseButton or _G["KeepTrackingFrameCloseButton"]
	if close then close:SetScript("OnClick", function() window:Hide() end) end

	window:SetScript("OnShow", RefreshPanel)
	tinsert(UISpecialFrames, "KeepTrackingFrame")
	window:Hide()
end

local function ToggleWindow()
	if not char then return end
	if not window then BuildWindow() end
	window:SetShown(not window:IsShown())
end

--------------------------------------------------------------------------------
-- Options panel (Esc > Options > AddOns > Keep Tracking, or /ktr config)
--------------------------------------------------------------------------------

local optionsCategory

local function BuildOptions()
	if not (Settings and Settings.RegisterVerticalLayoutCategory and Settings.RegisterProxySetting) then return end
	local category
	-- under Zul's Toolkit's options when it's installed (it loads first: OptionalDeps in the
	-- .toc), on its own page otherwise; the addon never needs the toolkit
	local parent, nested = ZulsToolkit_SettingsCategory, false
	if parent and Settings.RegisterVerticalLayoutSubcategory then
		local ok, sub, subLayout = pcall(Settings.RegisterVerticalLayoutSubcategory, parent, "Keep Tracking")
		if ok and sub then
			category = sub
			nested = true
		end
	end
	if not nested then category = Settings.RegisterVerticalLayoutCategory("Keep Tracking") end
	optionsCategory = category
	local varType = Settings.VarType and Settings.VarType.Boolean or "boolean"

	local function Option(key, name, tooltip, default)
		local setting = Settings.RegisterProxySetting(category, "KeepTracking_" .. key, varType, name, default,
			function() return db[key] end,
			function(value)
				db[key] = value and true or false
				tries = 0
				Evaluate()
			end)
		Settings.CreateCheckbox(category, setting, tooltip)
	end
	Option("auto", L.autoName, L.autoTooltip, true)
	Option("announce", L.announceName, L.announceTooltip, true)

	if not nested then Settings.RegisterAddOnCategory(category) end
end

-- the game's options panel is protected while fighting
function OpenOptions()
	if not (optionsCategory and Settings and Settings.OpenToCategory) then
		Print(L.noOptions)
	elseif InCombatLockdown() then
		Print(L.combat)
	else
		local id = optionsCategory.GetID and optionsCategory:GetID() or optionsCategory.ID
		if not pcall(Settings.OpenToCategory, id) then Print(L.noOptions) end
	end
end

--------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function(_, event, ...)
	if event == "PLAYER_LOGIN" then
		KeepTrackingDB = KeepTrackingDB or {}
		KeepTrackingCharDB = KeepTrackingCharDB or {}
		db, char = KeepTrackingDB, KeepTrackingCharDB
		if db.auto == nil then db.auto = true end
		if db.announce == nil then db.announce = true end
		char.kept = char.kept or {}
		pcall(BuildOptions)

		events:RegisterEvent("PLAYER_ENTERING_WORLD")
		events:RegisterEvent("PLAYER_LEAVING_WORLD")
		events:RegisterEvent("MINIMAP_UPDATE_TRACKING")
		events:RegisterEvent("SPELLS_CHANGED")
		events:RegisterEvent("PLAYER_ALIVE")
		events:RegisterEvent("PLAYER_UNGHOST")
		events:RegisterEvent("PLAYER_REGEN_ENABLED")
		events:RegisterEvent("PLAYER_CONTROL_GAINED")
		events:RegisterEvent("ADDON_ACTION_BLOCKED")
		events:RegisterEvent("ADDON_ACTION_FORBIDDEN")
		events:RegisterUnitEvent("UNIT_SPELLCAST_STOP", "player")
		events:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_STOP", "player")
		-- PLAYER_ENTERING_WORLD comes after PLAYER_LOGIN, so the first look happens there
		return
	end

	if event == "PLAYER_LEAVING_WORLD" then
		loading = true
	elseif event == "PLAYER_ENTERING_WORLD" then
		loading = false
		tries = 0
		Schedule(1)
	elseif event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then
		if ... == ADDON_NAME and not blocked then
			blocked = true
			Print(L.blocked)
			Schedule(0.5)
		end
	elseif event == "MINIMAP_UPDATE_TRACKING" or event == "SPELLS_CHANGED" then
		Schedule(0.5)
		RefreshPanel()
	elseif event == "UNIT_SPELLCAST_STOP" or event == "UNIT_SPELLCAST_CHANNEL_STOP" then
		Schedule(0.5)
	else
		-- back to life, out of combat, landed: a fresh start
		tries = 0
		Schedule(0.5)
	end
end)

--------------------------------------------------------------------------------
-- /ktr opens the options; /ktr status says what is kept
--------------------------------------------------------------------------------

local function Status()
	local list = Scan()
	local parts = {}
	local ids = {}
	for spellID in pairs(char.kept) do table.insert(ids, spellID) end
	table.sort(ids)
	for _, spellID in ipairs(ids) do
		local entry = list[spellID]
		local name = entry and entry.name or char.kept[spellID]
		table.insert(parts, ("%s (%s)"):format(name, entry and entry.active and L.on or L.off))
	end
	if #parts == 0 then
		Print(L.nothing)
	else
		Print(L.keeping:format(table.concat(parts, ", ")))
	end
end

SLASH_KEEPTRACKING1 = "/ktr"
SLASH_KEEPTRACKING2 = "/keeptracking"
SlashCmdList.KEEPTRACKING = function(msg)
	msg = (msg or ""):lower():match("^%s*(.-)%s*$")
	if msg == "status" then
		if char then Status() end
	elseif msg == "config" or msg == "options" then
		OpenOptions()
	elseif msg == "help" or msg == "?" then
		Print(L.help)
	else
		ToggleWindow()
	end
end
