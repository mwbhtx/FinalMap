--------------------------------------------------------------------------------
-- Init: loaded last. Settings at ADDON_LOADED; the map, options and slash
-- commands at PLAYER_LOGIN.
--
--   /finalmap (/omap)        options
--   /finalmap status         what the map is doing
--   /finalmap notes          map notes (paint areas, say what's there, export them)
--   /finalmap debug          the debug overlay (frame rate, frame times, what FinalMap costs)
--   /finalmap bench [zoom]   times the map at several zooms, each part off in turn (Bench.lua)
--   /finalmap pins           the map pins (Pins.lua)
--   /finalmap news           what's new in this version (News.lua)
--   /finalmap draw           the quill: draw on the map (Sketch.lua)
--   /finalmap dungeons       which map each dungeon entrance opens (Dungeons.lua)
--   /finalmap entrance <name>  where you stand, as a dungeon entrance for tools/map-data (Dungeons.lua)
--   /finalmap highlights     where the game draws each zone's highlight, for tools/map-preview (Debug.lua)
--------------------------------------------------------------------------------

local ADDON, ns = ...
if ns.loadMs.start then ns.loadMs.files = debugprofilestop() - ns.loadMs.start end

--------------------------------------------------------------------------------
-- Restore defaults: every setting back to a new install's, then a reload
--------------------------------------------------------------------------------

-- kept: what you've made or the game has taught FinalMap, and the marks of one-time changes and questions
local KEEP = {
	pins = true, paint = true, sketch = true, flightTimes = true, bossPlaced = true, entrances = true,
	newsSeen = true, dungeonHints = true, shareAsked = true, presetAsked = true, favFixed = true, trayStarted = true,
	fpsCap60 = true, fpsCapGame = true, zoomHidePinsOff = true, softenOff = true, openSearchOffSet = true,
}

local function RestoreDefaults()
	local mod = ns:GetModule("worldmap")
	for key in pairs(mod.db) do
		if not KEEP[key] then mod.db[key] = nil end
	end
	ns.Fill(mod.db, mod.defaults)
	mod.char.unexploredOwn, mod.char.unexplored = nil, nil
	if ns.Deck then ns.Deck.RestoreDefaults() end
	local reload = C_UI and C_UI.Reload or ReloadUI
	reload()
end

StaticPopupDialogs.FINALMAP_RESTORE_DEFAULTS = {
	text = ns.L["Put every FinalMap setting back to its default? Your pins, notes, drawings and learned flight times are kept. The interface reloads."],
	button1 = ns.L["Restore defaults"],
	button2 = CANCEL,
	OnAccept = RestoreDefaults,
	-- (over FinalMap's settings window, which is in the same strata and far up in it)
	OnShow = function(self)
		self.fmStrata = self:GetFrameStrata()
		self:SetFrameStrata("FULLSCREEN_DIALOG")
	end,
	OnHide = function(self) if self.fmStrata then self:SetFrameStrata(self.fmStrata) end end,
	timeout = 0,
	whileDead = true,
	hideOnEscape = true,
	preferredIndex = 3,
}

function ns.ConfirmRestoreDefaults()
	StaticPopup_Show("FINALMAP_RESTORE_DEFAULTS")
end

local function Options()
	local mod = ns:GetModule("worldmap")
	local args = mod.Options and mod:Options() or {}
	args.enabled = { type = "toggle", name = ns.L["Enable FinalMap"], order = 0, width = "full",
		desc = ns.L["Turning FinalMap off takes a reload."],
		get = function() return mod.db.enabled end,
		set = function(_, v) mod.db.enabled = v; ns:Print(ns.L["Takes effect after a /reload."]) end }
	args.padWaits = { type = "description", order = 0.5, fontSize = "medium",
		name = function() return "|cffff8040" .. mod.PadOffText() .. "|r" end,
		hidden = function() return not mod.padWaits or (mod.PadViewOn and mod.PadViewOn()) or false end }
	args.restoreDefaults = { type = "execute", name = ns.L["Restore defaults"], order = 2.5,
		desc = ns.L["Every FinalMap setting back to how it comes. Your pins, notes, drawings and learned flight times are kept."],
		func = ns.ConfirmRestoreDefaults }
	return { type = "group", name = "|cff" .. ns.ACCENT .. "FinalMap|r " .. ns.version, args = args }
end

-- FinalMap's settings are the map's own menu (Panel.lua); with the map off (no menu), the options window,
-- which can turn it back on
local function OpenOptions()
	local mod = ns:GetModule("worldmap")
	if mod.enabled and mod.OpenMenu and mod:OpenMenu() then return end
	local ACD = LibStub("AceConfigDialog-3.0", true)
	if ACD then ACD:Open("FinalMap") end
end
ns.OpenOptions = OpenOptions

local function Slash(msg)
	local raw = (msg or ""):match("^%s*(.-)%s*$")
	msg = raw:lower()
	local mod = ns:GetModule("worldmap")
	local word, rest = msg:match("^(%S+)%s+(.+)$")
	local takes = { bench = true, entrance = true }  -- (/finalmap bench 16: at that zoom; /finalmap entrance Dire Maul - East)
	if takes[word] then msg, rest = word, raw:match("^%S+%s+(.+)$") end
	local run = {
		status = "Diag", paint = "TogglePaint", notes = "TogglePaint", debug = "ToggleDebugOverlay",
		bench = "Bench", pins = "TogglePins", news = "ToggleNews", entrance = "Entrance", draw = "ToggleSketch", dungeons = "DungeonDiag", bosses = "ToggleBossPlacer", forgetflights = "ForgetFlights",
		highlights = "Highlights", warm = "ToggleWarm",
		reset = "ResetWindow",   -- (reset: the windowed map's size and place, for one off the screen)
		combatcheck = "CombatCheck",   -- (the map in a fight, OwnView.lua: where its frames are, saved for a report)
	}
	-- (the controller view's diagnostics: it runs while FinalMap's usual map is off, PadView.lua)
	if msg == "padview" and mod.PadViewDiag then return mod.PadViewDiag() end
	-- the controller view's map (PadView.lua): what works on it, its status its own
	if run[msg] and mod.padWaits and mod.PadViewOn and mod.PadViewOn() then
		local onView = { pins = true, draw = true, news = true }
		if msg == "status" and mod.PadViewDiag then mod.PadViewDiag()
		elseif onView[msg] and mod[run[msg]] then mod[run[msg]](mod)
		else ns:Print(ns.L["That isn't available with the Gamepad UI yet."]) end
		return
	end
	if run[msg] then
		if mod.enabled and mod[run[msg]] then mod[run[msg]](mod, takes[msg] and rest or nil)
		elseif mod.padWaits then ns:Print(mod.PadOffText())
		else ns:Print(ns.L["The map is off."]) end
	else
		OpenOptions()
	end
end

local boot = CreateFrame("Frame")
boot:RegisterEvent("ADDON_LOADED")
boot:RegisterEvent("PLAYER_LOGIN")
boot:SetScript("OnEvent", function(self, event, name)
	if event == "ADDON_LOADED" and name == ADDON then
		ns:InitDB()
		self:UnregisterEvent("ADDON_LOADED")
	elseif event == "PLAYER_LOGIN" then
		local t0 = debugprofilestop and debugprofilestop()
		ns:EnableModules()
		if t0 then ns.loadMs.login = debugprofilestop() - t0 end
		local AC = LibStub("AceConfig-3.0", true)
		if AC then AC:RegisterOptionsTable("FinalMap", Options) end
		-- a page in Blizzard's settings that opens the options window
		if Settings and Settings.RegisterCanvasLayoutCategory then
			local panel = CreateFrame("Frame")
			local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalHuge")
			title:SetPoint("TOPLEFT", 16, -16)
			title:SetText("|cff" .. ns.ACCENT .. "Final|rMap")
			local button = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
			button:SetSize(180, 26)
			button:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -12)
			button:SetText(ns.L["Open FinalMap's settings"])
			button:SetScript("OnClick", function()
				if SettingsPanel then HideUIPanel(SettingsPanel) end
				OpenOptions()
			end)
			local restore = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
			restore:SetSize(180, 26)
			restore:SetPoint("TOPLEFT", button, "BOTTOMLEFT", 0, -8)
			restore:SetText(ns.L["Restore defaults"])
			restore:SetScript("OnClick", ns.ConfirmRestoreDefaults)
			Settings.RegisterAddOnCategory(Settings.RegisterCanvasLayoutCategory(panel, "FinalMap"))
		end
		SLASH_FINALMAP1, SLASH_FINALMAP2 = "/finalmap", "/omap"
		SlashCmdList.FINALMAP = Slash
		self:UnregisterEvent("PLAYER_LOGIN")
	end
end)

function ns.NotifyOptions()
	local ACR = LibStub("AceConfigRegistry-3.0", true)
	if ACR then ACR:NotifyChange("FinalMap") end
end
