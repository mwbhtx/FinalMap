--------------------------------------------------------------------------------
-- Deck: FinalMap's shortcut bar and menu-driven search, on the stitched map.
--   QuestieDB.lua  the NPC data (QuestieDB only, never the Questie addon)
--   Data.lua       what can be searched for, nearest first
--   UI.lua         the bar and the search menu
-- Everything lives in ns.Deck (the map's own `ns` has methods of its own), its settings in
-- FinalMapDeckDB (FinalMapDB is the map's).
--------------------------------------------------------------------------------

local ADDON, ns = ...
local Deck = {}
ns.Deck = Deck

function Deck.Print(...)
	print("|cff66ccffFinalMap|r: " .. strjoin(" ", tostringall(...)))
end

-- A shortcut is { id, label, cat = category key, sub = class token or "PLAYER" (your own class) }.
-- "Find me" and "Search" are always first on the bar and are not in this list.
local DEFAULT_SHORTCUTS = {}

-- "Stable master" -> "Find Stable Master": a shortcut's name says what it does
function Deck.FindLabel(label)
	label = tostring(label or "")
	if label:find("^Find ") then return label end
	return "Find " .. label:gsub("(%a)([%w']*)", function(a, b) return a:upper() .. b end)
end

local function CopyShortcuts()
	local out = {}
	for i, s in ipairs(DEFAULT_SHORTCUTS) do
		out[i] = { id = s.id, label = s.label, cat = s.cat, sub = s.sub }
	end
	return out
end

local function InitDB()
	FinalMapDeckDB = type(FinalMapDeckDB) == "table" and FinalMapDeckDB or {}
	local d = FinalMapDeckDB
	if type(d.shortcuts) ~= "table" then d.shortcuts = CopyShortcuts() end
	-- (shortcuts saved before they were named for what they do: "Nearest bank" is now "Find Banks", once)
	if d.findLabels ~= 1 then
		d.findLabels = 1
		local named = {}
		for _, s in ipairs(DEFAULT_SHORTCUTS) do named[s.id] = s.label end
		for _, s in ipairs(d.shortcuts) do s.label = named[s.id] or Deck.FindLabel(s.label) end
	end
	-- (the bank, auction house and class trainer buttons are no longer on the bar: taken off saved bars once;
	-- one added back from the search stays)
	if d.barTrimmed ~= 1 then
		d.barTrimmed = 1
		local gone = { bank = true, ah = true, mytrainer = true }
		for i = #d.shortcuts, 1, -1 do
			if gone[d.shortcuts[i].id] then table.remove(d.shortcuts, i) end
		end
	end
	if type(d.questCollapsed) ~= "table" then d.questCollapsed = {} end   -- zone headings folded in the Modern quest list
	if type(d.theme) ~= "string" then d.theme = "dark" end   -- blizzard | modern | dark (Deck/Theme.lua)
	local ZOOM = 14                                          -- the map's zoom: 1 is the whole world; results fly in to this
	-- (the first default was 6, too far out to see where a pin is: a saved 6 that nobody chose is replaced, once)
	if type(d.panZoom) ~= "number" or (d.zoomDefault ~= ZOOM and d.panZoom == 6) then d.panZoom = ZOOM end
	d.zoomDefault = ZOOM
	Deck.db = d
end

function Deck.ResetShortcuts()
	Deck.db.shortcuts = CopyShortcuts()
	if Deck.UI and Deck.UI.Layout then Deck.UI.Layout() end
end

-- the shortcut bar's settings back to a new install's (Init.lua's Restore defaults, which reloads after)
local SETTINGS = { "shortcuts", "theme", "panZoom", "arrow", "arrowPos", "routeColors", "routeWidth", "walkSpeed",
	"minimapTrail", "blizzardLog" }
function Deck.RestoreDefaults()
	if not Deck.db then return end
	for _, key in ipairs(SETTINGS) do Deck.db[key] = nil end
	InitDB()
end

-- the map's townsfolk (pins for vendors, innkeepers...) come from QuestieDB too: given to the map as
-- its database, so it never looks for the Questie addon
local function GiveMapItsData()
	local db, zones = Deck.QDB()
	if db and _G.FinalMapAPI and FinalMapAPI.RegisterTownsfolkProvider then
		FinalMapAPI.RegisterTownsfolkProvider("FinalMap", { db = db, zones = zones })
	end
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", function(_, event, name)
	if event == "ADDON_LOADED" and name == ADDON then
		InitDB()
	elseif event == "PLAYER_LOGIN" then
		if not Deck.db then InitDB() end
		if Deck.Theme then Deck.Theme.Init() end
		local worldmap = ns:GetModule("worldmap")
		-- "Always open with search" is off by default: saves from when it was on are switched off, once
		if worldmap and worldmap.db and not worldmap.db.openSearchOffSet then
			worldmap.db.openSearchOffSet = true
			worldmap.db.openSearch = false
		end
		local ok, err = pcall(GiveMapItsData)
		if not ok then geterrorhandler()(err) end
		if Deck.UI and Deck.UI.Init then Deck.UI.Init() end
	end
end)

SLASH_FINALMAPDECK1 = "/fmdeck"
SlashCmdList["FINALMAPDECK"] = function(msg)
	msg = strtrim((msg or ""):lower())
	if msg == "reset" then
		Deck.ResetShortcuts()
		Deck.Print("shortcuts reset to the defaults.")
	elseif msg:match("^theme") then
		local name = msg:match("^theme%s+(%a+)")
		if name and Deck.Theme and Deck.Theme.Set(name) then
			Deck.Print("theme: " .. Deck.Theme.Get().name)
		else
			Deck.Print("/fmdeck theme blizzard | modern | dark (now " .. (Deck.Theme and Deck.Theme.Name() or "?") .. ")")
		end
	elseif msg:match("^atlas") then
		if Deck.UI and Deck.UI.DumpAtlases then Deck.UI.DumpAtlases(msg:match("^atlas%s*(.*)")) end
	elseif msg:match("^arrow") then
		local what = msg:match("^arrow%s+(%a+)")
		if what == "off" then Deck.db.arrow = false Deck.Print("the destination arrow is off.")
		elseif what == "on" then Deck.db.arrow = true Deck.Print("the destination arrow is on.")
		elseif what == "reset" then if Deck.Arrow then Deck.Arrow.ResetPosition() end Deck.Print("the arrow is back at the top of the screen.")
		else Deck.Print("/fmdeck arrow on | off | reset (the destination arrow: drag it to move it, right-click it to stop)") end
	elseif msg:match("^color") then
		local mode, hex = msg:match("^color%s+(%a+)%s*(%S*)")
		local R = Deck.Route
		if not (mode and R and R.DEFAULT_COLORS[mode]) then
			Deck.Print("/fmdeck color walk | flight | ship <hex, like ff8800> (or 'reset'): the colour of that part of a route")
		elseif hex == "reset" or hex == "" then
			R.SetColor(mode) Deck.Print(mode .. " colour back to its default.")
		else
			local r, g, b = R.ParseHex(hex)
			if r then R.SetColor(mode, r, g, b) Deck.Print(mode .. " colour set to " .. hex .. ".")
			else Deck.Print("a colour is six hex digits, like ff8800.") end
		end
	elseif msg == "island on" or msg == "island off" then
		local wm = ns:GetModule("worldmap")
		wm.db.extraIslands = (msg == "island on")
		Deck.Print("islands the game's world map lacks (Zephras Isle) are " .. (wm.db.extraIslands and "on" or "off") .. "; /reload to apply.")
	elseif msg == "island" then
		local wm = ns:GetModule("worldmap")
		local S = ns.MapStitch
		local l, r, t, b = S.Rect(2521)
		Deck.Print(("Zephras Isle on the stitched map: %s (islands %s)"):format(
			(S.PlaceExtraZones == nil and "the placement code isn't loaded (ExtraZones.lua: the game's file list is read at launch)")
			or (S.extraRan == 0 and "the placement has never run (the map hasn't been built yet: open it)")
			or (S.extraRects and S.extraRects[2521]) and ("placed at %.3f-%.3f, %.3f-%.3f"):format(l, r, t, b) or ("not placed: " .. tostring(S.extraWhy and S.extraWhy[2521] or "it hasn't been tried yet (open the map once)")),
			wm.db.extraIslands == false and "off" or "on") .. " | always-on art tiles: " .. tostring(S.extraTiles and S.extraTiles[2521] or "none"))
			if S.FadeReport then Deck.Print("fade: " .. S.FadeReport()) end
	elseif msg:match("^islandtone") then
		local a, b, c = msg:match("^islandtone%s+([%d%.]+)%s+([%d%.]+)%s*([%d%.]*)")
		local d, m, o = ns.MapStitch.IslandTone(tonumber(a), tonumber(b), tonumber(c))
		Deck.Print(("island tone: desaturation %.2f, brightness %.2f, opacity %.2f (/fmdeck islandtone <desaturation 0-1> <brightness 0.3-1.2> <opacity 0.1-1>)"):format(d, m, o))
	elseif msg == "area" then
		local wm = ns:GetModule("worldmap")
		Deck.Print(wm.QuestAreaStatus and wm.QuestAreaStatus() or "quest areas: not loaded")
	elseif msg == "edge" then
		if Deck.UI and Deck.UI.EdgeReport then Deck.UI.EdgeReport() end
	elseif msg == "plan" then
		local R = Deck.Route
		if not (R and R.Active()) then Deck.Print("click a result first, then /fmdeck plan")
		else
			Deck.Print("last plan: " .. tostring(R.lastWhy) .. "; flight masters you've learned: " .. tostring(Deck.Planner.knownCount))
			if R.plan then R.Describe(R.plan) end
		end
	elseif msg:match("^speed") then
		local n = tonumber(msg:match("^speed%s+(%S+)"))
		if n and n > 0 then Deck.db.walkSpeed = n Deck.Print("route planning walks at " .. n .. " yards a second.")
		else Deck.db.walkSpeed = nil Deck.Print("walking speed back to automatic. /fmdeck speed <yards a second> to set it (a mount is about 11).") end
	elseif msg == "quest" then
		-- what the game gives for the first quest in your log (for finding why a quest page is empty)
		local QL = Deck.QuestLog
		local g = QL.Read()[1]
		local q = g and g.quests[1]
		if not q then Deck.Print("no quests in your log.")
		else
			local d = QL.Detail(q)
			Deck.Print(("%s (id %s, log index %s): text %d chars, summary %d chars, %d choices, %d rewards, %s copper, %s xp"):format(
				tostring(q.title), tostring(q.id), tostring(q.index), #d.desc, #d.summary, #d.choices, #d.items, tostring(d.money), tostring(d.xp)))
			Deck.Print("calls here: GetQuestLogQuestText " .. tostring(GetQuestLogQuestText ~= nil) .. ", GetQuestLogRewardInfo " .. tostring(GetQuestLogRewardInfo ~= nil)
				.. ", GetNumQuestLogChoices " .. tostring(GetNumQuestLogChoices ~= nil) .. ", QuestPage " .. tostring(Deck.QuestPage ~= nil))
		end
	elseif msg:match("^width") then
		local n = tonumber(msg:match("^width%s+(%S+)"))
		if n and n >= 1 and n <= 10 then Deck.db.routeWidth = n Deck.Print("the route line is " .. n .. " px wide.")
		else Deck.db.routeWidth = nil Deck.Print("/fmdeck width <1 to 10>: how thick the route line is (back to the default, 3).") end
		if Deck.Route then Deck.Route.SetColor("walk", Deck.Route.Color("walk")) end   -- (lays the line again)
	elseif msg:match("^minimap") then
		local what = msg:match("^minimap%s+(%a+)")
		Deck.db.minimapTrail = what ~= "off"
		Deck.Print("the route on the minimap is " .. (Deck.db.minimapTrail and "on" or "off") .. ".")
	elseif msg == "frames" then
		if Deck.UI and Deck.UI.DumpFrames then Deck.UI.DumpFrames() end
	elseif msg:match("^zoom%s+%d") then
		local z = tonumber(msg:match("^zoom%s+([%d%.]+)"))
		if z and z >= 1 and z <= 48 then
			Deck.db.panZoom = z
			Deck.Print("results fly to zoom", z)
		end
	else
		Deck.Print("the bar sits at the top of the world map. /fmdeck reset (default shortcuts), /fmdeck zoom <n> (how far in results fly; now " .. Deck.db.panZoom .. ")")
	end
end
