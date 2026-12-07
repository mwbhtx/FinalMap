--------------------------------------------------------------------------------
-- UI: a vertical toolbar of icon buttons over the map's right edge (beside the sidebar
-- when that's open), and the sidebar's menu:
--   Find me / Search, then your shortcuts (a saved search each).
--   Search menu: categories (Innkeeper, Bank, ... Class trainer -> Warrior) or type to
--   filter. A category lists its matches nearest first; hovering a row flies the map
--   there, clicking keeps it there, closing the menu without clicking flies back.
--   Right-click a category or class in the menu to put it on the bar; right-click a bar
--   button to take it off.
-- All of OpenMap's map is untouched: we only call FinalMapAPI.
--------------------------------------------------------------------------------

local _, ns = ...
local Deck = ns.Deck
local Data = Deck.Data
local Theme = Deck.Theme
local mod = ns:GetModule("worldmap")
local UI = {}
Deck.UI = UI

local BTN = 28              -- bar button size
local GAP = 4
local BAR_INSET = 8          -- the toolbar's distance from the map's top and right edges
local DUNGEON_HEAD = 40      -- (a dungeon view's own bar across its top, with its close button: the toolbar starts under it)
local ROW_H = 30            -- a row and the 2px between rows (its bar is 28 high)
local VISIBLE = 12          -- rows the menu shows at once (the wheel scrolls the rest)
local MAXROWS = 60          -- rows made (the quest panel's height decides how many show)
local PANEL_BOTTOM = 0.8      -- ... and its bottom edge this much higher still (about a pixel)
local PANEL_UP = 1.6          -- the docked list sits this far above the quest panel (about 2 pixels at the usual scale)
local MENU_W = 380
local HEAD_H = 36           -- the list's title row
local SEARCH_H = 46           -- the search box and the room around it (4 above, 10 below)
local SEARCH_BOX_H = 32          -- the sidebar's search box height
local STRIP_BOX_H = 32           -- the title row's (the row is about 38 high)
local PAD = 8                -- the list's side margin
local SEARCH_PAD = 18          -- the search box's side margin (more than the rows': its frame reaches past its edge)

local strip, bar, menu, search, title, back, close, empty, tabs, sectionMode, panelSearch, syncing, questFilter
local hoverGroup                    -- the quest whose rows (title and objectives) are lit together: the one pointed at
local pageReturnView                -- the map's view before a quest's page opened: { u, v, zoom }, put back by the page's Back button
local MapFocusQuest                 -- (marks a quest as the map's focused one; defined further down)
local FindFilter, FindByPlace, CandidatesByPlace   -- (the map's filter button; defined further down)
local filterButton           -- Blizzard's map filter button, once found: kept unseen, its menu opened from the toolbar
local buttons, rows = {}, {}
local state = { kind = "root" }     -- root | class (cat) | results (cat, sub, label, results)
local offset = 0
local committed, chosen, shownPoints, hovering, chosenKey

local FLAT = "Interface\\Buttons\\WHITE8X8"
local CLASS_TEX = "Interface\\TargetingFrame\\UI-Classes-Circles"      -- (the class icons sheet; CLASS_ICON_TCOORDS cuts them out)
-- The toolbar's icons are the game's own (the minimap tracking icons for the shortcuts), which players already know.
-- A button can take a picture of FinalMap's own instead: put it in Media/Toolbar/<name>.tga (square, a power of two:
-- 128 or 256) and list its name here; the button uses it, and the game's icon is the fallback while it isn't listed.
local ART = "Interface\\AddOns\\FinalMap\\Media\\Toolbar\\"
-- (the set made for the toolbar: one style, drawn at 128 px. Take a name out of this list to use the game's icon there)
local CUSTOM = {
	search = true, quests = true, group = true, me = true, filter = true, settings = true,
	cat_innkeeper = true, cat_banker = true, cat_auctioneer = true, cat_stable = true, cat_repair = true,
	cat_vendor = true, cat_classTrainer = true, cat_profTrainer = true,
}
local QUEST_ICON = "Interface\\GossipFrame\\ActiveQuestIcon"
-- the game's quest icons in the quest list (its atlas where the client has it, else the older picture)
-- (size: how big the atlas is drawn in the 24 px badge; its glyph is small in it, with clear room round it)
local QUEST_TURNIN = { atlas = "UI-QuestPoi-QuestBangTurnIn", size = 36, texture = "Interface\\GossipFrame\\ActiveQuestIcon" }
local QUEST_PROGRESS = { atlas = "Quest-In-Progress-Icon-yellow", size = 36, texture = "Interface\\GossipFrame\\IncompleteQuestIcon" }

--------------------------------------------------------------------------------
-- Small helpers
--------------------------------------------------------------------------------

-- Surfaces take their colours from the theme (Deck/Theme.lua): a kind says which, and they are painted again when
-- the theme changes. `noEdge`: no border.
local skinned, boxes = {}, {}

local function Restyle(f)
	local th = Theme.Get()
	local c = th[f.skinKind]
	if c and f.bg then f.bg:SetColorTexture(c[1], c[2], c[3], c[4] or 1) end
	local l = th.line
	for _, e in ipairs(f.edges or {}) do e:SetColorTexture(l[1], l[2], l[3], l[4] or 1) end
end

-- a 1px frame round a button
local function AddEdges(b)
	b.edges = {}
	for k = 1, 4 do b.edges[k] = b:CreateTexture(nil, "BORDER") end
	local e = b.edges
	e[1]:SetPoint("TOPLEFT") e[1]:SetPoint("TOPRIGHT") e[1]:SetHeight(1)
	e[2]:SetPoint("BOTTOMLEFT") e[2]:SetPoint("BOTTOMRIGHT") e[2]:SetHeight(1)
	e[3]:SetPoint("TOPLEFT") e[3]:SetPoint("BOTTOMLEFT") e[3]:SetWidth(1)
	e[4]:SetPoint("TOPRIGHT") e[4]:SetPoint("BOTTOMRIGHT") e[4]:SetWidth(1)
end

local function PaintEdges(b, on)
	local th = Theme.Get()
	local c = on and th.accent or th.line
	local w = on and 2 or 1          -- (the same thickness on every side; the one showing is a little heavier)
	local e = b.edges
	if e and e[1] then
		e[1]:SetHeight(w) e[2]:SetHeight(w) e[3]:SetWidth(w) e[4]:SetWidth(w)
	end
	for _, edge in ipairs(e or {}) do edge:SetColorTexture(c[1], c[2], c[3], c[4] or 1) end
end


local function StyleBox(b)
	local th = Theme.Get()
	local blizzard = th.art ~= nil
	if b.omTemplate then
		-- The game's own three-piece frame is drawn for one height: stretched taller its end caps distort, so it's
		-- never shown. In its place (Blizzard theme): the game's recessed-panel border round a dark field, which
		-- is built from fixed corners and so holds at any height; without that layout, a thin bronze edge. The
		-- magnifier, the hint and the clear button are the game's.
		for _, key in ipairs({ "Left", "Middle", "Right" }) do
			if b[key] then b[key]:Hide() end
		end
		if not b.omFrame then
			local f = CreateFrame("Frame", nil, b)
			f:SetAllPoints()
			f:SetFrameLevel(math.max(0, b:GetFrameLevel() - 1))
			f.fill = f:CreateTexture(nil, "BACKGROUND")
			f.fill:SetPoint("TOPLEFT", 3, -3)
			f.fill:SetPoint("BOTTOMRIGHT", -3, 3)
			f.fill:SetColorTexture(0, 0, 0, 0.8)
			local util = _G.NineSliceUtil
			local layoutName = Theme.defs.blizzard.inset   -- (made whichever theme is on: the Blizzard one may be chosen later)
			if layoutName and util and util.GetLayout and util.GetLayout(layoutName) then
				local ok, nine = pcall(CreateFrame, "Frame", nil, f, "NineSlicePanelTemplate")
				if ok and nine and pcall(util.ApplyLayoutByName, nine, layoutName) then
					nine:SetAllPoints()
					f.nine = nine
				end
			end
			if not f.nine then
				f.edges = {}
				for k = 1, 4 do f.edges[k] = f:CreateTexture(nil, "BORDER") end
				local e = f.edges
				e[1]:SetPoint("TOPLEFT") e[1]:SetPoint("TOPRIGHT") e[1]:SetHeight(1)
				e[2]:SetPoint("BOTTOMLEFT") e[2]:SetPoint("BOTTOMRIGHT") e[2]:SetHeight(1)
				e[3]:SetPoint("TOPLEFT") e[3]:SetPoint("BOTTOMLEFT") e[3]:SetWidth(1)
				e[4]:SetPoint("TOPRIGHT") e[4]:SetPoint("BOTTOMRIGHT") e[4]:SetWidth(1)
			end
			b.omFrame = f
		end
		b.omFrame:SetShown(blizzard)
		-- (room inside it: the magnifier, the hint and the clear button kept off its edges)
		if not b.omInset then
			b.omInset = true
			b:SetTextInsets(40, 36, 0, 0)
			if b.searchIcon then b.searchIcon:ClearAllPoints() b.searchIcon:SetPoint("LEFT", 16, 0) end
			if b.clearButton then b.clearButton:ClearAllPoints() b.clearButton:SetPoint("RIGHT", -14, 0) end
			if b.Instructions then
				b.Instructions:ClearAllPoints()
				b.Instructions:SetPoint("LEFT", 40, 0)
				b.Instructions:SetPoint("RIGHT", -36, 0)
			end
		end
		if b.omFrame.edges then
			local l = th.rowLine or th.line
			for _, e in ipairs(b.omFrame.edges) do e:SetColorTexture(l[1], l[2], l[3], l[4] or 1) end
		end
		if not b.bg then
			b.bg = b:CreateTexture(nil, "BACKGROUND")
			b.bg:SetAllPoints()
		end
		b.bg:SetShown(not blizzard)       -- (Modern: a flat box)
	end
	local c = th.box
	if b.bg then b.bg:SetColorTexture(c[1], c[2], c[3], c[4] or 1) end
end

-- A search box: the game's own (SearchBoxTemplate: the metal frame, the magnifier, the hint and the clear button)
-- where this client has it, else a plain edit box that draws those itself. Its scripts are hooked, not replaced,
-- so the template's own (the hint and the clear button) keep working.
local function NewBox(parent, name)
	local ok, box = pcall(CreateFrame, "EditBox", name, parent, "SearchBoxTemplate")
	if ok and box and box.Instructions then
		box.omTemplate = true
		return box
	end
	return CreateFrame("EditBox", name, parent)
end

-- the hint a box shows while it's empty
local function SetBoxHint(box, text)
	if box.hint then box.hint:SetText(text)
	elseif box.Instructions then box.Instructions:SetText(text) end
end

local function Skin(f, kind, noEdge)
	f.skinKind = kind
	f.bg = f:CreateTexture(nil, "BACKGROUND")
	f.bg:SetAllPoints()
	f.edges = {}
	if not noEdge then
		local function edge()
			local e = f:CreateTexture(nil, "BORDER")
			f.edges[#f.edges + 1] = e
			return e
		end
		local top, bottom, left, right = edge(), edge(), edge(), edge()
		top:SetPoint("TOPLEFT") top:SetPoint("TOPRIGHT") top:SetHeight(1)
		bottom:SetPoint("BOTTOMLEFT") bottom:SetPoint("BOTTOMRIGHT") bottom:SetHeight(1)
		left:SetPoint("TOPLEFT") left:SetPoint("BOTTOMLEFT") left:SetWidth(1)
		right:SetPoint("TOPRIGHT") right:SetPoint("BOTTOMRIGHT") right:SetWidth(1)
	end
	skinned[#skinned + 1] = f
	Restyle(f)
end

local function Ready()
	if not _G.FinalMapAPI then return false end
	if not FinalMapAPI.IsStitched() then
		Deck.Print("OpenMap's stitched map isn't showing (open the world map in OpenMap's view).")
		return false
	end
	return true
end

local function FlyTo(u, v)
	if u and Ready() then FinalMapAPI.ShowWorld(u, v, Deck.db.panZoom) end
end

-- The search box in the title row and the one at the top of the sidebar are one search: what's typed in
-- either is put in the other (without that setting off the other's own handler)
local function Mirror(from, to)
	if not (from and to) or to:GetText() == from:GetText() then return end
	syncing = true
	to:SetText(from:GetText())
	syncing = false
end

-- the quest panel beside the map (Blizzard's), by whichever name this client's map gives it
-- the quest view is Blizzard's log while "Use Blizzard's quest log" is on (as it comes); off, it's FinalMap's own
-- list in every theme, and Blizzard's log is there when asked for (a row at the end of the list shows it; the Quest Log button brings ours back)
local function OwnQuests()
	return not (mod.db.blizzardQuestLog or (Deck.db and Deck.db.blizzardLog))
end

local function FindLog()
	local map = _G.WorldMapFrame
	if not map then return end
	return map.QuestLog or map.QuestMapFrame or _G.QuestMapFrame
end

-- the sidebar opened, if it's closed (the search and party lists live in it)
local function OpenSide()
	local map = _G.WorldMapFrame
	if not map then return end
	local log = FindLog()
	-- (full screen: the map's side panel can count as open while the quest log itself is kept hidden there, so only the log
	-- frame is asked; windowed, either answer says it's open: the toggle must never close it)
	local maxed = mod.MaxQuestLog and mod.MaxQuestLog()
	local shown = (log and log:IsShown()) or (not maxed and map.IsSidePanelShown and map:IsSidePanelShown()) or false
	if shown then return end
	if InCombatLockdown() then
		Deck.Print("the quest sidebar can't be opened in combat.")
		return
	end
	-- (full screen: the map's own toggle would leave full screen; FinalMap shows the log over the map instead)
	if mod.MaxQuestLog and mod.MaxQuestLog() and mod.ToggleMaxQuestLog then
		pcall(mod.ToggleMaxQuestLog)
		return
	end
	if map.HandleUserActionToggleSidePanel then
		local ok, err = pcall(function()
			map:HandleUserActionToggleSidePanel()
			if map.SidePanelToggle and map.SidePanelToggle.Refresh then map.SidePanelToggle:Refresh() end
		end)
		if not ok then Deck.Print("the quest sidebar wouldn't open: " .. tostring(err)) end
	else
		Deck.Print("this map has no sidebar to open (/fmdeck frames lists what's on it).")
	end
end

-- A row's tooltip goes below and to the right of the cursor, out of the way of the rows and the map under them
local function PlaceTipAtCursor()
	local x, y = GetCursorPosition()
	local s = UIParent:GetEffectiveScale()
	GameTooltip:ClearAllPoints()
	GameTooltip:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / s + 20, y / s - 34)
end

-- (kept at the cursor every frame while a row's tooltip is up)
local tipFollow = CreateFrame("Frame")
local tipRow
tipFollow:Hide()
tipFollow:SetScript("OnUpdate", function()
	if tipRow and GameTooltip:IsShown() and GameTooltip:GetOwner() == tipRow then
		PlaceTipAtCursor()
	else
		tipRow = nil
		tipFollow:Hide()
	end
end)
local function FollowTip(row)
	tipRow = row
	tipFollow:Show()
end

-- What a click does, as a tooltip's lines: the name in gold, what it is, then the three ways to use it
local function ActionTip(title, detail, left, right)
	local t = { title }
	if detail and detail ~= "" then t[#t + 1] = detail end
	t[#t + 1] = "|cffffffffLeft-click|r  " .. left
	t[#t + 1] = "|cffffffffRight-click|r  " .. right
	return t
end

local GOTO = "go to it on the map"
local WAYPOINT = "set or clear a waypoint there (the game's arrow, and TomTom's); it replaces your current one"

-- a waypoint at a place on a map (0..1): the game's own, followed, and TomTom's if it's there (OpenMap's TrackPoint)
local waypointKey               -- the place of the waypoint set from the lists, to know the same click again
local function SetWaypoint(mapID, x, y, title)
	if not (mapID and x and y and mod.TrackPoint) then
		Deck.Print("a waypoint can't be set there.")
		return
	end
	local key = mapID .. ":" .. ("%.4f,%.4f"):format(x, y)
	-- The same place again, while a waypoint is still followed: off (Blizzard's, our own pin and TomTom's all go)
	if waypointKey == key and mod.WaypointPoint and mod.WaypointPoint() ~= nil then
		if mod.ClearPin then mod.ClearPin() end
		waypointKey = nil
		Deck.Print("waypoint cleared: " .. (title or "?"))
		return
	end
	mod.TrackPoint(mapID, x, y, title)
	waypointKey = key
	Deck.Print("waypoint set: " .. (title or "?") .. " (right-click it again to clear it)")
end

-- ... at a place on the stitched world
local function SetWaypointAt(u, v, title)
	local S = ns.MapStitch
	if not (S and S.ChainAt and mod.FromWorld) then return end
	local chain = S.ChainAt(u, v)
	local mapID = chain and chain[#chain]
	if not mapID or mapID == S.WORLD then
		Deck.Print("a waypoint can't be set there.")
		return
	end
	local x, y = mod.FromWorld(mapID, u, v)
	SetWaypoint(mapID, x, y, title)
end

--------------------------------------------------------------------------------
-- The menu's lists
--------------------------------------------------------------------------------

-- not pointing at a quest any more: its area and icon no longer lit (pointing never moves the map)
local questHoverOn             -- a quest in the list is pointed at: its area and icon are lit on the map (put out when the pointer leaves)
local function Overview()
	if not hovering and state.kind == "quests" and questHoverOn then
		questHoverOn = false
		if mod.QuestHoverArea then mod.QuestHoverArea(nil) end
	end
end

local function ClassColor(token)
	local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[token]
	if c then return c.r, c.g, c.b end
end

local Refresh, OpenResults, Anchor, UpdateTabs, EnsureTabs, told, UpdateClear

-- the sidebar closed: the list, and the map's side panel (the quest log section) with it, so the map has the whole width
local function CloseSide()
	menu:Hide()
	local map = _G.WorldMapFrame
	if not map or InCombatLockdown() then return end
	local log = FindLog()
	local shown = (log and log:IsShown()) or (map.IsSidePanelShown and map:IsSidePanelShown()) or false
	if shown then
		pcall(function()
			if mod.MaxQuestLog and mod.MaxQuestLog() and mod.ToggleMaxQuestLog then
				mod.ToggleMaxQuestLog()                  -- (full screen: the log over the map)
			elseif map.HandleUserActionToggleSidePanel then
				map:HandleUserActionToggleSidePanel()
				if map.SidePanelToggle and map.SidePanelToggle.Refresh then map.SidePanelToggle:Refresh() end
			end
		end)
	end
	C_Timer.After(0, function() if UpdateTabs then UpdateTabs() end end)
end


local function SetState(s)
	if pageReturnView then
		MapFocusQuest(nil)
		if mod.QuestHold then mod.QuestHold(nil) end
	end
	pageReturnView = nil
	if Deck.Pin then Deck.Pin.Reset() end
	chosen = nil chosenKey = nil
	if Deck.Route then Deck.Route.ClearPlanned() end
	state = s
	offset = 0
	search:SetText("")
	Refresh()
end

local function AddShortcut(label, catKey, sub)
	for _, s in ipairs(Deck.db.shortcuts) do
		if s.cat == catKey and s.sub == sub then
			Deck.Print(label .. " is already on the bar.")
			return
		end
	end
	label = Deck.FindLabel(label)
	Deck.db.shortcuts[#Deck.db.shortcuts + 1] = { id = tostring(time()) .. #Deck.db.shortcuts, label = label, cat = catKey, sub = sub }
	UI.Layout()
	Deck.Print("added " .. label .. " to the bar (right-click it there to remove).")
end

-- the root list: every category; typing turns it into a flat list of everything matching,
-- each class's trainers included
local function RootList(text)
	local list = {}
	for _, cat in ipairs(Data.CATEGORIES) do
		local drill = cat.trainer ~= nil                -- (a trainer: which class, or which profession, first)
		local choose = cat.trainer == "class" and "choose a class" or "choose a profession"
		local entry = {
			text = cat.label, icon = cat.icon, button = true, chevron = true,
			tip = { cat.label, drill and ("|cffffffffLeft-click|r  " .. choose) or "|cffffffffLeft-click|r  list them, nearest first", drill and "" or "|cffffffffRight-click|r  add it to Quick Searches" },
			onClick = function()
				if drill then SetState({ kind = "class", cat = cat })
				else OpenResults(cat, nil, cat.label) end
			end,
		}
		if not drill then entry.onRight = function() AddShortcut(cat.label, cat.key) end end
		if text == "" or cat.label:lower():find(text, 1, true) then list[#list + 1] = entry end
	end
	if text ~= "" then
		local trainers = Data.Category("classTrainer")
		for _, token in ipairs(Data.CLASSES) do
			local label = Data.ClassName(token) .. " trainer"
			if label:lower():find(text, 1, true) then
				local r, g, b = ClassColor(token)
				list[#list + 1] = {
					text = label, icon = trainers.icon, color = r and { r, g, b }, button = true, chevron = true,
					onClick = function() OpenResults(trainers, token, label) end,
					onRight = function() AddShortcut(label, trainers.key, token) end,
				}
			end
		end
		local profs = Data.Category("profTrainer")
		for _, p in ipairs(Data.PROFESSIONS) do
			local label = p.name .. " trainer"
			if label:lower():find(text, 1, true) then
				list[#list + 1] = {
					text = label, icon = profs.icon, button = true, chevron = true,
					onClick = function() OpenResults(profs, p.key, label) end,
					onRight = function() AddShortcut(label, profs.key, p.key) end,
				}
			end
		end
	end
	return list
end

-- which profession's trainers: the professions, then the other things trainers teach
local function ProfList(text)
	local cat = state.cat
	local th = Theme.Get()
	local list = {}
	local function Section(heading, other)
		local first = true
		for _, p in ipairs(Data.PROFESSIONS) do
			if (p.other or false) == other and (text == "" or p.name:lower():find(text, 1, true)) then
				if first then
					first = false
					if #list > 0 then list[#list + 1] = { text = "", dim = true } end
					list[#list + 1] = { header = true, text = heading, color = th.header }
				end
				local label = p.name .. " trainer"
				list[#list + 1] = {
					text = p.name, icon = cat.icon, button = true, chevron = true,
					tip = { label, "|cffffffffLeft-click|r  list them, nearest first", "|cffffffffRight-click|r  add it to Quick Searches" },
					onClick = function() OpenResults(cat, p.key, label) end,
					onRight = function() AddShortcut(label, cat.key, p.key) end,
				}
			end
		end
	end
	Section("Professions", false)
	Section("Other trainers", true)
	return list
end

local function ClassList(text)
	local cat = state.cat
	local me = select(2, UnitClass("player"))
	local th = Theme.Get()
	local function Row(token)
		local name = Data.ClassName(token)
		local label = name .. " trainer"
		local r, g, b = ClassColor(token)
		return {
			text = name, icon = cat.icon, color = r and { r, g, b }, button = true, chevron = true,
			tip = { name .. " trainer", "|cffffffffLeft-click|r  list them, nearest first", "|cffffffffRight-click|r  add it to Quick Searches" },
			onClick = function() OpenResults(cat, token, label) end,
			onRight = function() AddShortcut(label, cat.key, token) end,
		}
	end
	local function Matches(token)
		return text == "" or Data.ClassName(token):lower():find(text, 1, true)
	end
	local list = {}
	if me and Matches(me) then
		list[#list + 1] = { header = true, text = "Your Class", color = th.header }
		list[#list + 1] = Row(me)
	end
	local all = {}
	for _, token in ipairs(Data.CLASSES) do
		if Matches(token) then all[#all + 1] = token end
	end
	if #all > 0 then
		if #list > 0 then list[#list + 1] = { text = "", dim = true } end   -- (a blank row: space between the sections)
		list[#list + 1] = { header = true, text = "All Classes", color = th.header }
		for _, token in ipairs(all) do list[#list + 1] = Row(token) end
	end
	return list
end

-- The results: a Nearest section (the closest match) and an All section (every match, nearest first). The
-- search box narrows both. Only the All entries carry their place for the map's small pins (the nearest one
-- is in All too: it would be drawn twice).
local HEADER_COLOR = { 1, 0.82, 0.2 }

-- A left-click: the map flies to the place, and a straight line runs from you to it on both maps. The same one
-- clicked again takes it off
local function GoOrClear(key, u, v, icon, coords, fly, name)
	if Deck.Route.straight and Deck.Route.owner == key then
		Deck.Route.Clear()
		if Deck.Pin then Deck.Pin.Hide() end
		chosen, chosenKey = nil, nil
		UpdateClear()
		return false
	end
	if fly then fly() else FlyTo(u, v) end
	if Deck.Pin then Deck.Pin.Hide() end              -- (the line marks its own end)
	Deck.Route.Line(u, v, key, name, icon, coords)
	chosenKey = key
	chosen = { u = u, v = v }
	UpdateClear()
	return true
end

-- whether the row for `key` is the one being tracked now
local function IsTracked(key)
	if key and Deck.Route and Deck.Route.straight and Deck.Route.owner == key then return true end
	if not key or chosenKey ~= key then return false end
	return (Deck.Route and Deck.Route.Active() and Deck.Route.owner == key) or (Deck.Pin and Deck.Pin.Active()) or false
end

-- stop tracking: the route, the marker and the arrow
local function StopTracking()
	if Deck.Route then Deck.Route.Clear() end
	if Deck.Pin then Deck.Pin.Hide() end
	chosen, chosenKey = nil, nil
	UpdateClear()
	Refresh()
end


local function ResultList(text)
	local list = {}
	if state.err then
		list[1] = { text = state.err, dim = true }
		return list
	end
	if not state.results then
		list[1] = { text = "Loading QuestieDB...", dim = true }
		return list
	end

	local function Entry(r, withPoint)
		local key = "r" .. ("%.5f,%.5f"):format(r.u, r.v)
		local e = {
			key = key, onStop = StopTracking,
			text = r.name .. "  |cff8c8c8c" .. r.zone .. "|r", right = r.distText or "", icon = state.cat.icon,
			onClick = function()
				GoOrClear(key, r.u, r.v, state.cat.icon, nil, nil, r.name)
				committed = true
				if not sectionMode then menu:Hide() else Refresh() end
			end,
		}
		e.tip = ActionTip(r.name, ((r.sub and r.sub ~= "") and (r.sub .. " - ") or "") .. r.zone .. (r.distText and ("  " .. r.distText) or ""), GOTO, WAYPOINT)
		e.onRight = function() SetWaypoint(r.mapID, r.x, r.y, r.name) end
		if withPoint then e.r = r end
		return e
	end

	local matches = {}
	for _, r in ipairs(state.results) do
		local hay = (r.name .. " " .. (r.sub or "") .. " " .. r.zone):lower()
		if text == "" or hay:find(text, 1, true) then matches[#matches + 1] = r end
	end
	if #matches == 0 then
		list[1] = { text = "Nothing found.", dim = true }
		return list
	end

	-- (the nearest is only known where your own place is: not in an instance)
	if state.results.hasPlayer then
		list[#list + 1] = { header = true, text = "Nearest", color = Theme.Get().header }
		list[#list + 1] = Entry(matches[1], false)
	end
	list[#list + 1] = { header = true, text = "All (" .. #matches .. ")", color = Theme.Get().header }
	for _, r in ipairs(matches) do list[#list + 1] = Entry(r, true) end
	return list
end

-- where a group member is right now (the list's own place is from when it was last made)
local function LiveUnit(m)
	local u, v = Data.UnitWorld(m.unit)
	return u or m.u, v or m.v
end

-- follow a person: the trail to them (and the marker on them), as they move
-- the friends online (Map/Friends.lua): one who shares where they are with FinalMap can be gone to; for the rest,
-- their zone is shown
local function FriendRows(list, text)
	local th = Theme.Get()
	local friends = (mod.FriendsList and mod.FriendsList()) or {}
	local shown = {}
	for _, f in ipairs(friends) do
		if text == "" or (f.name or ""):lower():find(text, 1, true) then shown[#shown + 1] = f end
	end
	list[#list + 1] = { header = true, text = "Friends  (" .. #shown .. ")", color = th.header }
	if #shown == 0 then
		list[#list + 1] = { text = text ~= "" and "No friend by that name." or "No friends online.", dim = true }
		return
	end
	for _, f in ipairs(shown) do
		local r, g, b = ClassColor(f.class)
		local coords = CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[f.class]
		local entry = { text = (f.name or "?") .. (f.zone and ("  |cff8c8c8c" .. f.zone .. "|r") or ""), icon = CLASS_TEX, iconCoords = coords,
			color = r and { r, g, b } or nil }
		local u, v = f.u, f.v
		if f.sharing and u then
			local yards = Data.DistanceTo(u, v)
			entry.right = yards and Data.FormatYards(yards) or ""
			entry.tip = ActionTip(f.name, f.zone, GOTO, WAYPOINT)
			entry.onRight = function() SetWaypointAt(u, v, f.name) end
			entry.onClick = function()
				local nu, nv = f.place()                      -- (where they are now, not when the list was made)
				FlyTo(nu or u, nv or v)
				if Deck.Pin then Deck.Pin.Show(nu or u, nv or v, false) end
				committed = true
				if not sectionMode then menu:Hide() end
			end
		elseif f.zu then
			entry.tip = { f.name or "?", "|cffffffffLeft-click|r  show their zone on the map", "They don't share where they are. Friends using FinalMap can (its menu: Share where you are)." }
			entry.onClick = function() FlyTo(f.zu, f.zv) committed = true end
			entry.right = f.level and ("L" .. f.level) or ""
		else
			entry.dim = true
			entry.right = "location unknown"
		end
		list[#list + 1] = entry
	end
end

local function GroupList(text)
	local list = {}
	local th = Theme.Get()
	if not state.inGroup then
		list[#list + 1] = { header = true, text = "Party / raid", color = th.header }
		list[#list + 1] = { text = "You're not in a party or raid.", dim = true }
		FriendRows(list, text)
		return list
	end
	list[#list + 1] = { header = true, text = (IsInRaid() and "Raid" or "Party") .. "  (" .. #state.members .. ")", color = th.header }
	if #state.members == 0 then
		list[#list + 1] = { text = "Nobody else is in your group.", dim = true }
		FriendRows(list, text)
		return list
	end
	for _, m in ipairs(state.members) do
		if text == "" or m.name:lower():find(text, 1, true) then
			local r, g, b = ClassColor(m.class)
			local coords = CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[m.class]
			local entry = { text = m.name, icon = CLASS_TEX, iconCoords = coords, color = r and { r, g, b } }
			if not m.online then
				entry.color, entry.right = { 0.5, 0.5, 0.5 }, "offline"
			elseif m.u then
				entry.text = m.name .. "  |cff8c8c8c" .. (m.zone or "") .. "|r"
				entry.right = m.distText or ""
				entry.tip = ActionTip(m.name, m.zone, GOTO, WAYPOINT)
				entry.onRight = function() SetWaypointAt(m.u, m.v, m.name) end
				entry.onClick = function()
					local u, v = LiveUnit(m)
					FlyTo(u, v)
					if u and Deck.Pin then Deck.Pin.Show(u, v, false) end
					committed = true
					if not sectionMode then menu:Hide() end
				end
			else
				entry.right = "location unknown"
				entry.dim = true
			end
			list[#list + 1] = entry
		end
	end
	if #list == 1 then list[2] = { text = "Nobody by that name.", dim = true } end
	FriendRows(list, text)
	return list
end

-- Your quests, as FinalMap's own list in the sidebar: a zone's heading folds, a quest is coloured by its level against
-- yours with its state at the right, and what's left to do is under it. Left-click opens the quest's page (its text,
-- rewards and buttons); right-click tracks or untracks it.
local OpenQuestPage

-- where a quest is on the stitched world: the game's map first, then QuestieDB's (where it's done or handed in);
-- remembered, as looking it up can mean reading a lot of zones. false: nowhere known
local questSpots = {}
local function QuestSpot(q)
	if not q.id then return end
	local key = q.id .. (q.complete and "c" or "")
	local s = questSpots[key]
	if s == nil then
		local u, v
		local drawn = false                                  -- (the map has its own icon for the quest there)
		if mod.QuestPinFor then u, v = mod.QuestPinFor(q.id) drawn = u ~= nil end
		if not u then u, v = Deck.QuestLog.Place(q.id, q.complete) end
		s = u and { u, v, drawn } or false
		questSpots[key] = s
	end
	if s then return s[1], s[2], s[3] end
end

-- show a quest on the map: fly to it, mark it, draw the route to it
local function ShowQuestOnMap(q)
	if not q.id then return end
	local u, v, drawn = QuestSpot(q)
	if u then
		FlyTo(u, v)
		if Deck.Pin then Deck.Pin.Show(u, v, false) end   -- (never an icon of ours: the map draws the quest's own; only the pulse)
		if Deck.Route then Deck.Route.To(u, v, "q" .. q.id, q.title) end
		chosenKey = "q" .. q.id
	else
		Deck.Print("that quest has no place on the map.")
	end
end

-- pointing at a quest, or one of its objectives: its area shaded and its icon lit on the map, as the game's own quest log
-- does; the map isn't moved
local function ObjectiveHover(q)
	questHoverOn = true
	if mod.QuestHoverArea then mod.QuestHoverArea(q.id) end
end

-- focusing a quest (its icon in the list, the right-click, or its page's button) is when the map goes to it: over the
-- zone it belongs to, as close as lets the whole zone fill the map
local function ZoneOf(u, v)
	local S = ns.MapStitch
	if not (S and S.ChainAt and S.Stitched) then return end
	for _, id in ipairs(S.ChainAt(u, v)) do
		local _, kind = S.Stitched(id)
		if kind == 1 then return id end
	end
end

-- the quest marked as the map's focused one (what the game does as a quest's details open: its own quest areas are drawn
-- for it), and let go again
MapFocusQuest = function(id)
	local wm = _G.WorldMapFrame
	if not wm then return end
	if id then
		if wm.SetFocusedQuestID then pcall(wm.SetFocusedQuestID, wm, id) end
	elseif wm.ClearFocusedQuestID then
		pcall(wm.ClearFocusedQuestID, wm)
	end
end

-- the zone a quest belongs to, as the map has it: where the map's own icon for it is; else what the game says; else the
-- zone its place from the database is in
local function QuestZone(q, u, v)
	local zone = mod.QuestMapFor and mod.QuestMapFor(q.id)
	if zone then return zone end
	for _, fn in ipairs({ _G.GetQuestUiMapID, C_QuestLog and C_QuestLog.GetQuestUiMapID }) do
		if type(fn) == "function" then
			local ok, id = pcall(fn, q.id)
			if ok and type(id) == "number" and id > 0 and ns.MapStitch and ns.MapStitch.Rect(id) then return id end
		end
	end
	return ZoneOf(u, v)
end

-- Goes to a quest as the game's quest log does: the map is set to the quest's zone (FinalMap frames it as it does any
-- zone), and with `details` the quest is the map's focused one, so its areas are drawn.
local function GoToQuest(q, details)
	if not (q and q.id and Ready()) then return end
	local u, v = QuestSpot(q)
	if not u then return end
	local S = ns.MapStitch
	local zone = QuestZone(q, u, v)
	local wm = _G.WorldMapFrame
	if zone and wm and wm.SetMapID then
		if details then MapFocusQuest(q.id) end
		if pcall(wm.SetMapID, wm, zone) then return end
	end
	local l, r, t, b
	if zone and S and S.Rect then l, r, t, b = S.Rect(zone) end
	if l and mod.ViewHalfExtents then
		local hu1, hv1 = mod.ViewHalfExtents(1)
		if hu1 and hv1 and hu1 > 0 and hv1 > 0 then
			local needU, needV = (r - l) / 2 * 1.04, (b - t) / 2 * 1.04
			local z = math.max(1, math.min(hu1 / needU, hv1 / needV, 48))
			FinalMapAPI.ShowWorld((l + r) / 2, (t + b) / 2, z)
			return
		end
	end
	FinalMapAPI.ShowWorld(u, v, math.min(Deck.db.panZoom, 8))      -- (the zone's size isn't known: close on the quest)
end

local function FocusOnMap(q)
	if q and q.id and Deck.QuestLog.IsFocused(q) then GoToQuest(q) end
end

local function QuestEntry(q)
	local r, g, b = Deck.QuestLog.Color(q.level)
	return {
		text = (q.level and ("[" .. q.level .. "] ") or "") .. (q.title or "?"),
		color = r and { r, g, b } or nil,
		checked = q.tracked, onCheck = function() Deck.QuestLog.Toggle(q) Refresh() end,
		radioOn = Deck.QuestLog.IsFocused(q), onRadio = function() Deck.QuestLog.ToggleFocus(q) FocusOnMap(q) Refresh() end,
		rightColor = q.complete and { 0.4, 0.8, 0.4 } or nil,
		group = q.id,
		indent = 26, done = q.complete and true or false,     -- (its icon at the start is the game's quest icon: ? when it can be handed in, ... while it's going)
		onEnter = function()
			-- (pointing at it: its area is shaded on the map and its icon lit, as in the game's own quest log; the map
			-- doesn't move)
			ObjectiveHover(q)
		end,
		tip = { q.title or "?", "|cffffffffHover|r  shade its area and light its icon on the map", "|cffffffffLeft-click|r  open the quest: its text, rewards and buttons", "|cffffffffQuest icon (left)|r  focus it in the tracker (one at a time) and go to it on the map", "|cffffffffCheckbox (right)|r  add it to or remove it from the tracker" },
		onClick = function() OpenQuestPage(q) end,
		onRight = function() Deck.QuestLog.Focus(q) FocusOnMap(q) Refresh() end,
	}
end

StaticPopupDialogs["FINALMAPDECK_ABANDON"] = {
	text = "Abandon \"%s\"?",
	button1 = YES, button2 = NO,
	OnAccept = function(_, id)
		if id and C_QuestLog.SetSelectedQuest then
			C_QuestLog.SetSelectedQuest(id)
			C_QuestLog.SetAbandonQuest()
			C_QuestLog.AbandonQuest()
		end
	end,
	timeout = 0, whileDead = true, hideOnEscape = true,
}

local function AskAbandon(q)
	if q and q.id then StaticPopup_Show("FINALMAPDECK_ABANDON", q.title or "?", nil, q.id) end
end

local function CanShare(id)
	return IsInGroup() and C_QuestLog.IsPushableQuest and C_QuestLog.IsPushableQuest(id)
end

local function ShareQuest(id)
	pcall(function()
		C_QuestLog.SetSelectedQuest(id)
		if QuestLogPushQuest then QuestLogPushQuest() elseif C_QuestLog.ShareQuest then C_QuestLog.ShareQuest(id) end
	end)
end

-- the quest's page, over the list (built when first needed: its buttons call things made above)
local function EnsurePage()
	if menu.page then return menu.page end
	menu.page = Deck.QuestPage.Create(menu, HEAD_H, {
		map = function(q) ShowQuestOnMap(q) end,
		track = function(q)
			Deck.QuestLog.Toggle(q)
			q.tracked = Deck.QuestLog.IsTracked(q)
			if menu.page then menu.page:ShowQuest(q) end
		end,
		focus = function(q)
			Deck.QuestLog.Focus(q)
			FocusOnMap(q)
			q.tracked = Deck.QuestLog.IsTracked(q)
			if menu.page then menu.page:ShowQuest(q) end
		end,
		share = function(q) ShareQuest(q.id) end,
		abandon = function(q) AskAbandon(q) end,
		canShare = CanShare,
	})
	return menu.page
end

function OpenQuestPage(q)
	-- (with "Use Blizzard's quest log", a quest picked in the search opens in the game's log, not on our page)
	if mod.db.blizzardQuestLog then
		committed = true
		menu:Hide()
		OpenSide()
		local open = _G.QuestMapFrame_OpenToQuestDetails
		if not (q.id and type(open) == "function" and pcall(open, q.id)) then GoToQuest(q, true) end
		return
	end
	-- (as the game's quest log does: the map goes to the quest, and the Back button takes it back to where it was)
	if state.kind ~= "quest" and Ready() then
		local cu, cv, zoom = FinalMapAPI.GetView()
		pageReturnView = cu and { cu, cv, zoom } or nil
	end
	state = { kind = "quest", quest = q }
	offset = 0
	-- The game's own way, exactly as clicking the quest in its log: its function opens the quest's details, which sets the
	-- map to the quest's zone and makes the quest the map's focused one (its areas are drawn). Its details panel is under
	-- our page, unseen. Our own reading of the zone is the fallback. (The log's open hooks, below, are told to let it be.)
	local open = _G.QuestMapFrame_OpenToQuestDetails
	local show = _G.QuestMapFrame_ShowQuestDetails
	if q.id then
		UI.openingPage = true
		C_Timer.After(0.3, function() UI.openingPage = false end)
		if type(open) == "function" then
			-- (the game's: sets the map to the quest's zone, then opens the details)
			if not pcall(open, q.id) then GoToQuest(q, true) end
		else
			-- (the map is set to the quest's zone here, and the details opened: FinalMap frames the zone as they open)
			GoToQuest(q, true)
			if type(show) == "function" then pcall(show, q.id) end
		end
	else
		GoToQuest(q, true)
	end
	if mod.QuestHold then mod.QuestHold(q.id) end      -- (its area and icon stay lit while the page is open)
	Refresh()
end

-- a text split into lines no wider than `maxW` px (in the rows' own font), at spaces
local function WrapText(text, maxW)
	local lines, cur = {}, ""
	for word in tostring(text):gmatch("%S+") do
		local try = cur == "" and word or (cur .. " " .. word)
		menu.mLabel:SetText(try)
		if cur ~= "" and menu.mLabel:GetStringWidth() > maxW then
			lines[#lines + 1] = cur
			cur = word
		else
			cur = try
		end
	end
	if cur ~= "" then lines[#lines + 1] = cur end
	if #lines == 0 then lines[1] = "" end
	return lines
end

local function QuestList(text)
	local QL = Deck.QuestLog
	-- the room an objective's text has: the panel's width less the margins, the scroll bar, the indent, and the right column's room
	local room = math.max(80, (menu:GetWidth() or MENU_W) - PAD * 2 - 10 - (8 + 46) - 34 - 8)
	local th = Theme.Get()
	local list = {}
	local filter = ((sectionMode and questFilter) or text or ""):lower()
	local folded = Deck.db.questCollapsed
	for _, g in ipairs(QL.Read()) do
		local shown = {}
		for _, q in ipairs(g.quests) do
			if filter == "" or (q.title or ""):lower():find(filter, 1, true) then shown[#shown + 1] = q end
		end
		if #shown > 0 then
			local closed = filter == "" and folded[g.title]
			list[#list + 1] = {
				header = true, text = g.title .. "  (" .. #shown .. ")", right = closed and "+" or "-", color = th.header,
				tip = { g.title, "|cffffffffClick|r  fold or unfold this zone" },
				onClick = function() folded[g.title] = (not folded[g.title]) or nil Refresh() end,
			}
			if not closed then
				for _, q in ipairs(shown) do
					list[#list + 1] = QuestEntry(q)
					-- (what's left to do, under each quest still open; a finished one shows only its check)
					if not q.complete then
						for _, o in ipairs(QL.Objectives(q)) do
							-- (a long one wraps onto more rows, never cut off)
							for _, line in ipairs(WrapText(o.text, room)) do
								local row = o.finished and { text = "|cff66cc66" .. line .. "|r", indent = 46 } or { text = line, color = Theme.questObjective, indent = 46 }
								-- (one row with its quest's title: lit together, the same area and icon on the map, the same click)
								row.group = q.id
								row.onEnter = function() ObjectiveHover(q) end
								row.onClick = function() OpenQuestPage(q) end
								list[#list + 1] = row
							end
						end
					end
				end
			end
		end
	end
	if #list == 0 then list[1] = { text = filter ~= "" and "No quest matches that." or "No quests in your log.", dim = true } end
	list[#list + 1] = { text = "" , dim = true }
	list[#list + 1] = {
		text = "Open Blizzard's quest log", button = true, chevron = true,
		tip = { "Blizzard's quest log", "|cffffffffClick|r  shows the game's own log (the Quest Log button brings this list back)" },
		onClick = function()
			Deck.db.blizzardLog = true
			UI.QuestViewOnly()
		end,
	}
	return list
end


-- Search Results: what's typed in the search box, over everything (Deck/Search.lua), best match first. A category
-- or class opens its list; a place, a person or a group member is flown to on pointing at it (a pin on it) and kept
-- on a click, with the trail to it; a quest of yours is shown on the map.
local PLACE_ICON = "Interface\\Icons\\INV_Misc_Map_01"
local NPC_ICON = "Interface\\GossipFrame\\GossipGossipIcon"
local npcPlaces = {}            -- an NPC's place, kept: looking it up reads its spawns

-- fly to a place of the map's search (a point, or an area fitted to the view) and mark its middle
local function FlyToPlace(p)
	if not Ready() then return end
	local S = ns.MapStitch
	if p[1] == p[3] then
		local _, _, zoom = FinalMapAPI.GetView()
		FinalMapAPI.ShowWorld(p[1], p[2], math.max(Deck.db.panZoom, zoom or 1))
	elseif S and S.GlideToRect then
		S.GlideToRect(p[1], p[2], p[3], p[4], 0.95)
	end
	if Deck.Pin then Deck.Pin.Show((p[1] + p[3]) / 2, (p[2] + p[4]) / 2, PLACE_ICON) end
end

-- an item's row: its icon and name, the game's own tooltip on pointing at it; a click lists where to get it
local function ItemRow(id, name)
	local quality = C_Item and C_Item.GetItemQualityByID and C_Item.GetItemQualityByID(id)
	local c = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
	return {
		text = name, item = id, chevron = true, color = c and { c.r, c.g, c.b },
		icon = (C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(id)) or "Interface\\Icons\\INV_Misc_QuestionMark",
		tip = { "|cffffffffLeft-click|r  where to get it" },
		onClick = function()
			SetState({ kind = "item", item = id, label = name, from = state, fromText = search:GetText() })
		end,
	}
end

-- where to get an item: vendors, what drops it, what holds it, quests; its recipe, or what its recipe makes
local function ItemList(text)
	local Items = Deck.Items
	local th = Theme.Get()
	if not state.sources then
		-- (places are only known with the people indexed: QuestieDB's own reads, once)
		state.sources = Items.Sources(state.item)
	end
	local s = state.sources
	if not s then return { { text = "QuestieDB isn't available.", dim = true } } end
	local list = {}
	local function Heading(heading)
		if #list > 0 then list[#list + 1] = { text = "", dim = true } end
		list[#list + 1] = { header = true, text = heading, color = th.header }
	end
	local function Matches(hay) return text == "" or hay:lower():find(text, 1, true) ~= nil end

	-- (the item itself, to point at for its tooltip)
	local self = ItemRow(state.item, state.label)
	self.chevron, self.onClick, self.tip = nil, nil, nil
	list[#list + 1] = self

	local function ItemSection(heading, ids)
		local first = true
		for _, id in ipairs(ids) do
			local name = Items.Name(id)
			if Matches(name) then
				if first then first = false Heading(heading) end
				list[#list + 1] = ItemRow(id, name)
			end
		end
	end
	ItemSection("Recipe", s.recipes)
	ItemSection("Makes", s.makes and { s.makes } or {})

	local function PlaceSection(heading, places, icon)
		local first = true
		for _, r in ipairs(places) do
			local sub = (r.level and ("level " .. r.level)) or ((r.sub and r.sub ~= "") and r.sub) or nil
			if Matches(r.name .. " " .. (r.sub or "") .. " " .. r.zone) then
				if first then first = false Heading(heading) end
				local key = "r" .. ("%.5f,%.5f"):format(r.u, r.v)
				list[#list + 1] = {
					key = key, onStop = StopTracking, icon = icon,
					text = r.name .. "  |cff8c8c8c" .. (r.level and ("(" .. r.level .. ") ") or "") .. r.zone .. "|r",
					right = r.distText or "",
					tip = ActionTip(r.name, (sub and (sub .. " - ") or "") .. r.zone .. (r.distText and ("  " .. r.distText) or ""), GOTO, WAYPOINT),
					onRight = function() SetWaypoint(r.mapID, r.x, r.y, r.name) end,
					onClick = function()
						GoOrClear(key, r.u, r.v, icon, nil, nil, r.name)
						committed = true
						if not sectionMode then menu:Hide() else Refresh() end
					end,
				}
			end
		end
	end
	PlaceSection("Sold by", s.vendors, "Interface\\GossipFrame\\VendorGossipIcon")
	PlaceSection("Dropped by", s.drops, "Interface\\GossipFrame\\BattleMasterGossipIcon")
	PlaceSection("Found in", s.objects, "Interface\\Icons\\INV_Box_01")
	ItemSection("Inside", s.inside)

	local first = true
	for _, name in ipairs(s.quests) do
		if Matches(name) then
			if first then first = false Heading("Quest reward") end
			list[#list + 1] = { text = name, icon = QUEST_ICON, info = true }
		end
	end

	if #list == 1 then
		list[#list + 1] = { text = text == "" and "No vendor, drop or quest known for it." or "Nothing found.", dim = true }
		if text == "" then list[#list + 1] = { text = "A trainer may teach it.", dim = true } end
	end
	return list
end

-- the kinds of result a mixed search can be narrowed to, in the order their buttons show
local FILTERS = { { "all", "All" }, { "services", "Services" }, { "places", "Places" }, { "npcs", "NPCs" },
	{ "quests", "Quests" }, { "items", "Items" } }
local GROUP_OF = { category = "services", class = "services", place = "places", npc = "npcs", member = "npcs", quest = "quests" }

local function SearchList(text)
	local Sr = Deck.Search
	local th = Theme.Get()
	local list = {}
	if not Sr.NamesReady() then
		Sr.EnsureNames(function() if state.kind == "root" and menu and menu:IsShown() then Refresh() end end)
	end
	local Items = Deck.Items
	if Items and not Items.Ready() then
		Items.EnsureNames(function() if state.kind == "root" and menu and menu:IsShown() then Refresh() end end)
	end
	local entries, items = {}, {}
	local looked = 0
	for _, r in ipairs(Sr.Run(text)) do
		local e
		if r.kind == "category" then
			e = { text = r.name, icon = r.icon, button = true, chevron = true,
				onClick = function() OpenResults(r.cat, nil, r.name) end,
				tip = { r.name, "|cffffffffLeft-click|r  list them, nearest first", "|cffffffffRight-click|r  add it to Quick Searches" },
				onRight = function() AddShortcut(r.name, r.cat.key) end }
		elseif r.kind == "class" then
			local c, g, b = ClassColor(r.token)
			e = { text = r.name, icon = r.icon, color = c and { c, g, b }, button = true, chevron = true,
				onClick = function() OpenResults(r.cat, r.token, r.name) end,
				tip = { r.name, "|cffffffffLeft-click|r  list them, nearest first", "|cffffffffRight-click|r  add it to Quick Searches" },
				onRight = function() AddShortcut(r.name, r.cat.key, r.token) end }
		elseif r.kind == "place" then
			local p = r.place
			e = { key = "p:" .. r.name, onStop = StopTracking, text = r.name, icon = PLACE_ICON, right = r.label,
				tip = ActionTip(r.name, r.label, GOTO, WAYPOINT),
				onRight = function() SetWaypointAt((p[1] + p[3]) / 2, (p[2] + p[4]) / 2, r.name) end,
				onClick = function()
					local pu, pv = (p[1] + p[3]) / 2, (p[2] + p[4]) / 2
					GoOrClear("p:" .. r.name, pu, pv, PLACE_ICON, nil, function() FlyToPlace(p) end, r.name)
					committed = true
					if not sectionMode then menu:Hide() else Refresh() end
				end }
		elseif r.kind == "quest" then
			e = QuestEntry(r.quest)
		elseif r.kind == "member" then
			local m = r.member
			local c, g, b = ClassColor(m.class)
			local coords = CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[m.class]
			e = { text = m.name .. "  |cff8c8c8c" .. (m.zone or "") .. "|r", icon = CLASS_TEX, iconCoords = coords,
				color = c and { c, g, b }, right = m.distText or "",
				tip = ActionTip(m.name, m.zone, GOTO, WAYPOINT),
				onRight = function() SetWaypointAt(m.u, m.v, m.name) end,
				onClick = function()
					local u, v = LiveUnit(m)
					FlyTo(u, v)
					if u and Deck.Pin then Deck.Pin.Show(u, v, false) end
					committed = true
					if not sectionMode then menu:Hide() end
				end }
		elseif r.kind == "npc" and looked < 30 then
			looked = looked + 1
			local place = npcPlaces[r.id]
			if place == nil then
				place = Deck.Data.NpcPlace(r.id) or false
				npcPlaces[r.id] = place
			end
			if place then
				local sub = place.sub and place.sub ~= "" and (place.sub .. " - ") or ""
				e = { key = "n" .. ("%.5f,%.5f"):format(place.u, place.v), onStop = StopTracking,
					text = place.name .. "  |cff8c8c8c" .. sub .. place.zone .. "|r", icon = NPC_ICON, right = place.distText or "",
					tip = ActionTip(place.name, sub .. place.zone, GOTO, WAYPOINT),
					onRight = function() SetWaypoint(place.mapID, place.x, place.y, place.name) end,
					onClick = function()
						GoOrClear("n" .. ("%.5f,%.5f"):format(place.u, place.v), place.u, place.v, NPC_ICON, nil, nil, place.name)
						committed = true
						if not sectionMode then menu:Hide() else Refresh() end
					end }
			end
		end
		if r.kind == "item" then items[#items + 1] = ItemRow(r.id, r.name) end
		if e then
			e.group_of = GROUP_OF[r.kind]
			entries[#entries + 1] = e
		end
	end

	-- more than one kind matched: buttons to see only one of them (kept while typing, and on coming Back)
	local has, kinds = { items = #items > 0 or nil }, #items > 0 and 1 or 0
	for _, e in ipairs(entries) do
		if not has[e.group_of] then has[e.group_of] = true kinds = kinds + 1 end
	end
	local only = state.filter
	if only and not has[only] then only = nil end        -- (nothing of that kind for what's typed now: everything)
	if kinds > 1 then
		local chips = {}
		for _, f in ipairs(FILTERS) do
			local key = f[1]
			if key == "all" or has[key] then
				chips[#chips + 1] = { text = f[2], on = (only or "all") == key, onClick = function()
					state.filter = key ~= "all" and key or nil
					offset = 0
					Refresh()
				end }
			end
		end
		list[#list + 1] = { chips = chips, info = true, text = "" }
	end
	if only then
		if only ~= "items" then items = {} end
		local kept = {}
		for _, e in ipairs(entries) do
			if e.group_of == only then kept[#kept + 1] = e end
		end
		entries = kept
	end

	if #entries > 0 or #items == 0 then
		list[#list + 1] = { header = true, text = "Search Results  (" .. #entries .. ")", color = th.header }
		for _, e in ipairs(entries) do list[#list + 1] = e end
	end
	if #items > 0 then
		if #entries > 0 then list[#list + 1] = { text = "", dim = true } end
		list[#list + 1] = { header = true, text = "Items  (" .. #items .. ")", color = th.header }
		for _, e in ipairs(items) do list[#list + 1] = e end
	end
	if Sr.NamesBuilding() or (Items and Items.Building()) then
		list[#list + 1] = { text = "Looking through people, places and items... (the first time only)", dim = true }
	elseif #entries + #items == 0 then
		list[#list + 1] = { text = "Nothing found for " .. "\"" .. (text or "") .. "\"" .. ".", dim = true }
	end
	return list
end


-- Find me: a plain heading and where you are, for information only (nothing to click or track)
local function MeList()
	local th = Theme.Get()
	local list = { { header = true, text = "My Location", color = th.header } }
	local map = C_Map.GetBestMapForUnit("player")
	local pos = map and C_Map.GetPlayerMapPosition(map, "player")
	local zone = map and C_Map.GetMapInfo(map)
	local x, y
	if pos then x, y = pos:GetXY() end
	local sub = GetSubZoneText and GetSubZoneText() or ""
	local name = (zone and zone.name) or GetZoneText() or "?"
	list[#list + 1] = {
		info = true,
		text = name .. ((sub ~= "" and sub ~= name) and ("  |cff8c8c8c" .. sub .. "|r") or ""),
		right = (x and y and not (x == 0 and y == 0)) and ("%.1f, %.1f"):format(x * 100, y * 100) or "",
		icon = "Interface\\Icons\\Ability_Hunter_SniperShot",
	}
	return list
end

local function CurrentList()
	local text = strtrim(search:GetText() or ""):lower()
	if state.kind == "root" and strtrim(text or "") ~= "" then return SearchList(text) end
	if state.kind == "quests" then return QuestList(text) end
	if state.kind == "quest" then return {} end
	if state.kind == "group" then return GroupList(text) end
	if state.kind == "me" then return MeList() end
	if state.kind == "item" then return ItemList(text) end
	if state.kind == "class" then
		if state.cat.trainer == "profession" then return ProfList(text) end
		return ClassList(text)
	end
	if state.kind == "results" then return ResultList(text) end
	return RootList(text)
end

-- the full width of a text in a row's font (untruncated), kept per text
local lengths = { label = {}, right = {} }
local function TextWidth(kind, text)
	local cache = lengths[kind]
	local w = cache[text]
	if w then return w end
	local fs = kind == "label" and menu.mLabel or menu.mRight
	fs:SetText(text)
	w = fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth() or fs:GetStringWidth() or 0
	cache[text] = w
	return w
end

-- a row of filter buttons, sharing the row's width (the buttons are made as needed and kept with the row)
local function DrawChips(row, chips, th)
	row.chips = row.chips or {}
	local count = chips and #chips or 0
	local w = count > 0 and math.floor((menu:GetWidth() - PAD * 2 - 10 - (count - 1) * 3) / count) or 0
	for i = 1, math.max(count, #row.chips) do
		local b = row.chips[i]
		if i <= count then
			if not b then
				b = CreateFrame("Button", nil, row)
				b.bg = b:CreateTexture(nil, "BACKGROUND")
				b.bg:SetAllPoints()
				AddEdges(b)
				b.hl = b:CreateTexture(nil, "HIGHLIGHT")
				b.hl:SetAllPoints()
				b.t = b:CreateFontString(nil, "OVERLAY", "FinalMapDeckRow")
				b.t:SetPoint("LEFT", 1, 0)
				b.t:SetPoint("RIGHT", -1, 0)
				b.t:SetWordWrap(false)
				b:SetScript("OnClick", function(self) if self.chip then self.chip.onClick() end end)
				row.chips[i] = b
			end
			local chip = chips[i]
			b.chip = chip
			b:SetSize(w, 22)
			b:ClearAllPoints()
			b:SetPoint("LEFT", row, "LEFT", (i - 1) * (w + 3), 0)
			if chip.on then b.bg:SetColorTexture(th.accent[1], th.accent[2], th.accent[3], 0.35)
			else b.bg:SetColorTexture(th.row[1], th.row[2], th.row[3], th.row[4]) end
			for _, e in ipairs(b.edges) do e:SetColorTexture(th.rowLine[1], th.rowLine[2], th.rowLine[3], th.rowLine[4]) end
			b.hl:SetColorTexture(th.hover[1], th.hover[2], th.hover[3], th.hover[4])
			b.t:SetText(chip.text)
			if chip.on then b.t:SetTextColor(1, 0.82, 0.25) else b.t:SetTextColor(th.text[1], th.text[2], th.text[3]) end
			b:Show()
		else
			b.chip = nil
			b:Hide()
		end
	end
end

function Refresh()
	if not menu then return end
	local list = CurrentList()
	-- (the results view: every match on the map, for whatever the search box says)
	if state.kind == "results" and state.results and Deck.Pin then
		local pts = {}
		for _, d in ipairs(list) do if d.r then pts[#pts + 1] = d.r end end
		shownPoints = pts
		Deck.Pin.SetAll(pts, state.cat.icon, tostring(state.token) .. "|" .. strtrim(search:GetText() or ""):lower() .. "|" .. #pts)
	else
		shownPoints = nil
	end
	-- (in the quest panel: what its height holds; floating: a dozen)
	local th = Theme.Get()
	local cap = VISIBLE
	if sectionMode then cap = math.min(MAXROWS, math.max(6, math.floor(((menu:GetHeight() or 0) - HEAD_H - SEARCH_H - 10) / ROW_H))) end
	local overflow = #list > cap          -- (more than fits: the last slot is the "more" line, and a scroll bar shows)
	if overflow then cap = math.max(1, cap - 1) end
	local maxOffset = math.max(0, #list - cap)
	if offset > maxOffset then offset = maxOffset end
	-- Width: as wide as the widest name + zone and the widest distance in the whole list need (floating: the
	-- list grows to it, up to most of the screen; in the quest panel the panel's own width is what there is, and
	-- the distance column is just as wide as its numbers)
	local maxL, maxR, chev = 0, 0, false
	for _, d in ipairs(list) do
		local lw = TextWidth("label", d.text or "")
		if d.chevron then chev = true end
		if lw > maxL then maxL = lw end
		if d.right and d.right ~= "" then
			local rw = TextWidth("right", d.right)
			if rw > maxR then maxR = rw end
		end
	end
	local rightW = math.ceil(maxR) + 2
	if not sectionMode then
		-- icon (6 + 16 + 6) + name + gap + distance + the row's edge (8) and the menu's (4 each side)
		local need = math.ceil(32 + maxL + (maxR > 0 and 14 or 0) + rightW + (chev and 26 or 0) + PAD * 2 + 4)
		local most = math.max(MENU_W, math.floor((UIParent:GetWidth() or 1000) * 0.7))
		menu:SetWidth(math.max(MENU_W, math.min(need, most)))
	end
	for _, row in ipairs(rows) do row.right:SetWidth(math.max(20, rightW)) end
	for i = 1, MAXROWS do
		local row, d = rows[i], (i <= cap) and list[offset + i] or nil
		if d then
			row.data = d
			DrawChips(row, d.chips, th)
			row.icon:SetTexture(d.icon)
			if d.iconCoords then row.icon:SetTexCoord(unpack(d.iconCoords)) else row.icon:SetTexCoord(0, 1, 0, 1) end
			row.icon:SetShown(d.icon ~= nil)
			row.hl:SetShown((not d.header or d.onClick ~= nil) and not d.info and not d.group)
			row.hl:SetColorTexture(th.hover[1], th.hover[2], th.hover[3], th.hover[4])
			row.gh:SetColorTexture(th.hover[1], th.hover[2], th.hover[3], th.hover[4])
			row.gh:SetShown(d.group ~= nil and d.group == hoverGroup)
			-- (a heading: a bar behind it, in the heading font)
			if d.header then row.hdr:SetColorTexture(th.headerBg[1], th.headerBg[2], th.headerBg[3], th.headerBg[4]) row.hdr:Show() else row.hdr:Hide() end
			local rule = th.rule
			if d.header and rule then
				row.hdrTop:SetColorTexture(rule[1], rule[2], rule[3], rule[4]) row.hdrTop:Show()
				row.hdrBot:SetColorTexture(rule[1], rule[2], rule[3], rule[4]) row.hdrBot:Show()
			else row.hdrTop:Hide() row.hdrBot:Hide() end
			row.label:SetFontObject(d.header and FinalMapDeckTitle or FinalMapDeckRow)
			if d.button then
				row.btnBg:SetColorTexture(th.row[1], th.row[2], th.row[3], th.row[4]) row.btnBg:Show()
				for _, e in ipairs(row.btnEdges) do e:SetColorTexture(th.rowLine[1], th.rowLine[2], th.rowLine[3], th.rowLine[4]) e:Show() end
			else
				row.btnBg:Hide()
				for _, e in ipairs(row.btnEdges) do e:Hide() end
			end
			row.arrow:SetShown(d.chevron and true or false)
			row.arrow:SetVertexColor(th.accent[1], th.accent[2], th.accent[3])
			local tracked = IsTracked(d.key)
			row.check:SetShown(tracked)
			row.stop:SetShown(tracked)
			if tracked then row.sel:SetColorTexture(th.accent[1], th.accent[2], th.accent[3], 0.2) end
			row.sel:SetShown(tracked)
			local hasBox, hasRadio = d.onCheck ~= nil, d.onRadio ~= nil
			row.cb:SetShown(hasBox)
			if hasBox then row.cb.tick:SetShown(d.checked and true or false) end
			row.rb:SetShown(hasRadio)
			if hasRadio then
				-- (the game's own quest icon: the gold ? for a quest ready to hand in, the ... of one still going; the one
				-- focused in the tracker has a gold glow behind it)
				local look = d.done and QUEST_TURNIN or QUEST_PROGRESS
				if row.rb.lookKey ~= look then
					row.rb.lookKey = look
					if look.atlas and C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(look.atlas) then
						row.rb.icon:SetAtlas(look.atlas, false)
						row.rb.icon:SetSize(look.size, look.size)
					else
						row.rb.icon:SetTexture(look.texture)
						row.rb.icon:SetSize(20, 20)
					end
				end
				row.rb.icon:SetAlpha(1)
				-- (the badge: dark, lighter when pointed at, gold when it's the focused quest)
				row.rb.on = d.radioOn and true or false
				row.rb.turnin = d.done and true or false
				row.rb:Paint()
			end
			row.icon:ClearAllPoints()
			row.icon:SetPoint("LEFT", hasRadio and 30 or (tracked and 22 or 10), 0)
			row.right:ClearAllPoints()
			row.right:SetPoint("RIGHT", (tracked or d.chevron or hasBox) and -30 or -10, 0)
			row.label:ClearAllPoints()
			row.label:SetPoint("LEFT", d.icon and row.icon or row, d.icon and "RIGHT" or "LEFT", d.icon and 6 or (8 + (d.indent or 0)), 0)
			row.label:SetPoint("RIGHT", row.right, "LEFT", -4, 0)
			row.label:SetText(d.text or "")
			local c = d.color
			if c then row.label:SetTextColor(c[1], c[2], c[3])
			elseif d.dim then row.label:SetTextColor(th.dim[1], th.dim[2], th.dim[3])
			else row.label:SetTextColor(th.text[1], th.text[2], th.text[3]) end
			row.right:SetText(d.right or "")
			local rc = d.rightColor or (d.header and th.accent) or th.dim
			row.right:SetTextColor(rc[1], rc[2], rc[3])
			row:Show()
		else
			row.data = nil
			row:Hide()
		end
	end
	local shown = math.min(#list, cap)
	local top = HEAD_H + SEARCH_H
	if panelSearch then panelSearch:SetShown(state.kind ~= "quest") end
	for i, row in ipairs(rows) do
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", PAD, -(top + (i - 1) * ROW_H))
		row:SetPoint("TOPRIGHT", -(overflow and PAD + 10 or PAD), -(top + (i - 1) * ROW_H))
	end
	-- what's out of view: the bar's thumb (its size and place say how much and where), and under the last row a
	-- line with the counts
	if overflow then
		local above = offset
		local below = #list - (offset + cap)
		local trackH = cap * ROW_H
		menu.scroll:ClearAllPoints()
		menu.scroll:SetPoint("TOPRIGHT", menu, "TOPRIGHT", -4, -top)
		menu.scroll:SetHeight(trackH)
		menu.scroll.track:SetColorTexture(th.line[1], th.line[2], th.line[3], 0.3)
		local thumbH = math.max(24, trackH * cap / #list)
		local y = maxOffset > 0 and (offset / maxOffset) * (trackH - thumbH) or 0
		menu.scroll.thumb:ClearAllPoints()
		menu.scroll.thumb:SetPoint("TOP", menu.scroll, "TOP", 0, -y)
		menu.scroll.thumb:SetHeight(thumbH)
		menu.scroll.thumb:SetColorTexture(th.accent[1], th.accent[2], th.accent[3], 0.8)
		menu.scroll:Show()
		menu.more:ClearAllPoints()
		menu.more:SetPoint("TOPLEFT", menu, "TOPLEFT", PAD, -(top + cap * ROW_H))
		menu.more:SetPoint("TOPRIGHT", menu, "TOPRIGHT", -PAD, -(top + cap * ROW_H))
		menu.more.bg:SetColorTexture(th.strip[1], th.strip[2], th.strip[3], 0.96)   -- (the theme's dark strip: the heading colour is white in Modern and Dark)
		local parts = {}
		if below > 0 then parts[#parts + 1] = below .. " more below" end
		if above > 0 then parts[#parts + 1] = above .. " above" end
		menu.more.text:SetText(table.concat(parts, "  -  ") .. "  (scroll)")
		menu.more.text:SetTextColor(th.accent[1], th.accent[2], th.accent[3])
		menu.more.down:SetVertexColor(th.accent[1], th.accent[2], th.accent[3])
		menu.more.up:SetVertexColor(th.accent[1], th.accent[2], th.accent[3])
		menu.more.down:SetShown(below > 0)
		menu.more.up:SetShown(above > 0)
		menu.more:Show()
	else
		menu.scroll:Hide()
		menu.more:Hide()
	end

	if not sectionMode then menu:SetHeight(state.kind == "quest" and 460 or (top + (shown + (overflow and 1 or 0)) * ROW_H + 10)) end
	-- (a quest opened: its page covers the list; anything else: the page goes)
	if state.kind == "quest" then
		EnsurePage():ShowQuest(state.quest)
	elseif menu.page and menu.page:IsShown() then
		menu.page:Close()
	end

	if state.kind == "quests" or state.kind == "quest" then
		local n, max = Deck.QuestLog.Counts()
		title:SetText("Quest Log  " .. n .. "/" .. max)
	elseif state.kind == "me" then title:SetText("Find me")
	elseif state.kind == "group" then title:SetText("Group & friends")
	elseif state.kind == "root" then title:SetText(strtrim(search:GetText() or "") ~= "" and "Search Results" or "Search")
	elseif state.kind == "class" then title:SetText(state.cat.label)
	elseif state.kind == "item" then title:SetText(state.label)
	else
		local n = state.results and #state.results
		title:SetText((state.label or "") .. (n and (" (" .. n .. ")") or ""))
	end
	back:SetShown(state.kind ~= "root" and state.kind ~= "quests")
	-- (a button: its bar and edge from the theme, "Back" in its middle)
	back.bg:SetColorTexture(th.row[1], th.row[2], th.row[3], th.row[4])
	for _, e in ipairs(back.edges) do e:SetColorTexture(th.rowLine[1], th.rowLine[2], th.rowLine[3], th.rowLine[4]) end
	back.t:SetTextColor(1, 0.82, 0.25)   -- (gold)
	-- (the x: the same, round. A disc of the edge's colour, the panel's over its middle, then the fill)
	close.rim:SetVertexColor(unpack(th.rowLine))
	close.under:SetVertexColor(unpack(th.panelSolid))
	close.bg:SetVertexColor(unpack(th.row))
	close.hl:SetVertexColor(unpack(th.btnHl))
	close.x:SetVertexColor(1, 0.82, 0.25)
	title:ClearAllPoints()
	-- (both ends from the top of the title row: a left and right anchor alone would centre it on the whole panel)
	if back:IsShown() then title:SetPoint("TOPLEFT", back, "TOPRIGHT", 6, 3) else title:SetPoint("TOPLEFT", menu, "TOPLEFT", PAD + 6, -4) end
	title:SetPoint("TOPRIGHT", menu, "TOPRIGHT", -(PAD + 30), -4)
	if panelSearch then
		SetBoxHint(panelSearch, state.kind == "quests" and "Filter your quests..." or "Search places, services, trainers...")
	end
end

function OpenResults(cat, sub, label)
	if cat.trainer == "profession" and not sub then
		SetState({ kind = "class", cat = cat })
		if not menu:IsShown() then UI.OpenMenu() end
		return
	end
	local mine = {}
	if Deck.Pin then Deck.Pin.Reset() end
	chosen = nil chosenKey = nil
	if Deck.Route then Deck.Route.ClearPlanned() end
	state = { kind = "results", cat = cat, sub = sub, label = label, results = nil, token = mine }
	offset = 0
	search:SetText("")
	if not menu:IsShown() then UI.OpenMenu() end
	Refresh()
	Data.EnsureIndex(function(ok)
		if state.token ~= mine then return end     -- another list was picked while this loaded
		if not ok then
			state.err = "QuestieDB isn't available (is the QuestieDB addon installed and enabled?)"
		else
			state.results = Data.Query(cat, sub)
		end
		Refresh()
	end)
end

--------------------------------------------------------------------------------
-- The menu
--------------------------------------------------------------------------------

local function BuildMenu()
	menu = CreateFrame("Frame", "FinalMapDeckMenu", strip)
	menu:SetFrameStrata("DIALOG")      -- (over the quest log, which is HIGH)
	menu:SetFrameLevel(1)              -- (low in DIALOG: the settings window stays over it)
	menu:SetWidth(MENU_W)
	menu:SetPoint("TOPRIGHT", bar, "TOPLEFT", -4, 0)
	menu:EnableMouse(true)
	menu:EnableMouseWheel(true)
	menu:Hide()
	Skin(menu, "panel")

	back = CreateFrame("Button", nil, menu)
	back:SetSize(62, 22)
	back:SetPoint("TOPLEFT", PAD + 2, -7)
	back.bg = back:CreateTexture(nil, "BACKGROUND")
	back.bg:SetAllPoints()
	AddEdges(back)
	back.hl = back:CreateTexture(nil, "HIGHLIGHT")
	back.hl:SetAllPoints()
	back.hl:SetColorTexture(unpack(Theme.Get().btnHl))
	back.t = back:CreateFontString(nil, "OVERLAY", "FinalMapDeckRow")
	back.t:SetPoint("CENTER")
	back.t:SetText("<  Back")
	back:SetScript("OnClick", function()
		if state.kind == "quest" then
			state = { kind = "quests" }
			offset = 0
			local was = pageReturnView
			pageReturnView = nil
			if mod.QuestHold then mod.QuestHold(nil) end
			MapFocusQuest(nil)
			local back = _G.QuestMapFrame_ReturnFromQuestDetails or _G.QuestMapFrame_CloseQuestDetails
			if type(back) == "function" then
				UI.openingPage = true
				pcall(back)
				C_Timer.After(0.3, function() UI.openingPage = false end)
			end
			if was and Ready() then FinalMapAPI.ShowWorld(was[1], was[2], was[3]) end
			Refresh()
		elseif state.kind == "item" then
			local from, typed = state.from, state.fromText
			SetState(from or { kind = "root" })
			if typed and typed ~= "" then search:SetText(typed) Refresh() end
		elseif state.kind == "results" and state.cat.trainer and state.sub then
			SetState({ kind = "class", cat = state.cat })
		else
			SetState({ kind = "root" })
		end
	end)

	title = menu:CreateFontString(nil, "OVERLAY", "FinalMapDeckTitle")
	title:SetPoint("LEFT", back, "RIGHT", 4, 0)
	title:SetPoint("RIGHT", menu, "RIGHT", -30, 0)
	title:SetJustifyH("LEFT")
	title:SetHeight(HEAD_H - 8)
	-- (how wide a row's texts really are, whatever room they're given: for sizing the list to fit)
	menu.mLabel = menu:CreateFontString(nil, "OVERLAY", "FinalMapDeckRow")
	menu.mRight = menu:CreateFontString(nil, "OVERLAY", "FinalMapDeckSmall")
	-- (only measured with, never seen: hidden, far off the screen, and see-through, since a theme change showed one)
	for _, fs in ipairs({ menu.mLabel, menu.mRight }) do
		fs:SetPoint("TOPLEFT", UIParent, "TOPLEFT", -10000, 10000)
		fs:SetAlpha(0)
		fs:Hide()
	end

	close = CreateFrame("Button", nil, menu)
	close:SetSize(22, 22)
	close:SetPoint("TOPRIGHT", -(PAD + 2), -7)
	local function Disc(layer, inset)
		local t = close:CreateTexture(nil, layer)
		t:SetPoint("TOPLEFT", inset, -inset)
		t:SetPoint("BOTTOMRIGHT", -inset, inset)
		t:SetTexture((ns.Media and ns.Media.path or "") .. "Textures\\Disc.tga")      -- (a white circle, tinted)
		return t
	end
	close.rim, close.under, close.bg = Disc("BACKGROUND", 0), Disc("BORDER", 1), Disc("ARTWORK", 1)
	close.hl = Disc("HIGHLIGHT", 0)
	close.x = close:CreateTexture(nil, "OVERLAY")      -- (Lucide's x: a picture, so it sits dead in the middle)
	close.x:SetPoint("CENTER")
	close.x:SetSize(18, 18)
	close.x:SetTexture((ns.Media and ns.Media.path or "") .. "Textures\\Close.tga")
	close:SetScript("OnClick", CloseSide)
	-- (Blizzard theme: the game's own red close button, as its windows have)
	local okClose, blz = pcall(CreateFrame, "Button", nil, menu, "UIPanelCloseButton")
	if okClose and blz then
		blz:SetSize(26, 26)
		blz:SetPoint("TOPRIGHT", -(PAD - 2), -5)
		blz:SetFrameLevel(menu:GetFrameLevel() + 20)
		blz:SetScript("OnClick", CloseSide)
		close.blz = blz
	end

	-- the search box at the top of the sidebar's list (only while the list is in the sidebar)
	panelSearch = NewBox(menu, "FinalMapDeckPanelSearch")
	panelSearch:SetHeight(SEARCH_BOX_H)
	panelSearch:SetPoint("TOPLEFT", SEARCH_PAD, -(HEAD_H + 4))
	panelSearch:SetPoint("TOPRIGHT", -SEARCH_PAD, -(HEAD_H + 4))
	panelSearch:SetFontObject("FinalMapDeckRow")
	panelSearch:SetAutoFocus(false)
	if not panelSearch.omTemplate then panelSearch:SetTextInsets(28, 8, 0, 0) end
if not panelSearch.omTemplate then
	panelSearch.bg = panelSearch:CreateTexture(nil, "BACKGROUND")
	panelSearch.bg:SetAllPoints()
	boxes[#boxes + 1] = panelSearch StyleBox(panelSearch)
	panelSearch.icon = panelSearch:CreateTexture(nil, "OVERLAY")
	panelSearch.icon:SetTexture("Interface\\Common\\UI-Searchbox-Icon")
	panelSearch.icon:SetSize(14, 14)
	panelSearch.icon:SetPoint("LEFT", 8, 0)
	panelSearch.icon:SetAlpha(0.6)
	panelSearch.hint = panelSearch:CreateFontString(nil, "OVERLAY", "FinalMapDeckHint")
	panelSearch.hint:SetPoint("LEFT", 28, 0)
	panelSearch.hint:SetText("Search places, services, trainers...")
else
	boxes[#boxes + 1] = panelSearch StyleBox(panelSearch)
	panelSearch.Instructions:SetText("Search places, services, trainers...")
end
	local function PanelHint() if panelSearch.hint then panelSearch.hint:SetShown(panelSearch:GetText() == "" and not panelSearch:HasFocus()) end end
	panelSearch:HookScript("OnEditFocusGained", PanelHint)
	panelSearch:HookScript("OnEditFocusLost", PanelHint)
	panelSearch:HookScript("OnTextChanged", function()
		if syncing then return end
		if state.kind == "quests" then
			questFilter = panelSearch:GetText() or ""
			PanelHint()
			offset = 0
			Refresh()
			return
		end
		Mirror(panelSearch, search)
		PanelHint()
		offset = 0
		Refresh()
	end)
	panelSearch:HookScript("OnEscapePressed", function(self)
		if self:GetText() ~= "" then self:SetText("") else self:ClearFocus() menu:Hide() end
	end)
	panelSearch:HookScript("OnEnterPressed", function(self)
		for _, row in ipairs(rows) do
			if row:IsShown() and row.data and row.data.onClick then row.data.onClick() break end
		end
		self:ClearFocus()
	end)
	PanelHint()

	-- A scroll bar (a thin track and a thumb) down the right edge of the list, and a line under the last row that says
	-- what's out of view: both only while there's more than fits.
	menu.scroll = CreateFrame("Frame", nil, menu)
	menu.scroll:SetWidth(6)
	menu.scroll.track = menu.scroll:CreateTexture(nil, "BACKGROUND")
	menu.scroll.track:SetAllPoints()
	menu.scroll.thumb = menu.scroll:CreateTexture(nil, "ARTWORK")
	menu.scroll.thumb:SetWidth(6)
	menu.scroll:Hide()
	menu.more = CreateFrame("Frame", nil, menu)
	menu.more:SetHeight(ROW_H)
	menu.more.bg = menu.more:CreateTexture(nil, "BACKGROUND")
	menu.more.bg:SetPoint("TOPLEFT", 0, -2)
	menu.more.bg:SetPoint("BOTTOMRIGHT", 0, 2)
	menu.more.text = menu.more:CreateFontString(nil, "OVERLAY", "FinalMapDeckSmall")
	menu.more.text:SetPoint("CENTER")
	menu.more.down = menu.more:CreateTexture(nil, "OVERLAY")
	menu.more.down:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
	menu.more.down:SetSize(14, 14)
	menu.more.down:SetRotation(-math.pi / 2)
	menu.more.down:SetPoint("LEFT", 14, 0)
	menu.more.up = menu.more:CreateTexture(nil, "OVERLAY")
	menu.more.up:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
	menu.more.up:SetSize(14, 14)
	menu.more.up:SetRotation(math.pi / 2)
	menu.more.up:SetPoint("RIGHT", -14, 0)
	menu.more:Hide()


	for i = 1, MAXROWS do
		local row = CreateFrame("Button", nil, menu)
		row:SetHeight(ROW_H)
		row:SetPoint("TOPLEFT", PAD, -(HEAD_H + (i - 1) * ROW_H))
		row:SetPoint("TOPRIGHT", -PAD, -(HEAD_H + (i - 1) * ROW_H))
		row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		row.hdr = row:CreateTexture(nil, "BACKGROUND")
		row.hdr:SetPoint("TOPLEFT", 0, -2)
		row.hdr:SetPoint("BOTTOMRIGHT", 0, 2)
		row.hdr:Hide()
		row.hdrTop = row:CreateTexture(nil, "BACKGROUND", nil, 1)
		row.hdrTop:SetPoint("TOPLEFT", 0, -2) row.hdrTop:SetPoint("TOPRIGHT", 0, -2) row.hdrTop:SetHeight(1) row.hdrTop:Hide()
		row.hdrBot = row:CreateTexture(nil, "BACKGROUND", nil, 1)
		row.hdrBot:SetPoint("BOTTOMLEFT", 0, 2) row.hdrBot:SetPoint("BOTTOMRIGHT", 0, 2) row.hdrBot:SetHeight(1) row.hdrBot:Hide()
		-- (a row that opens a menu: a button's bar with its edge, and the game's own submenu arrow at the right)
		row.btnBg = row:CreateTexture(nil, "BACKGROUND")
		row.btnBg:SetPoint("TOPLEFT", 0, -1) row.btnBg:SetPoint("BOTTOMRIGHT", 0, 1) row.btnBg:Hide()
		row.btnEdges = {}
		for k = 1, 4 do row.btnEdges[k] = row:CreateTexture(nil, "BORDER") row.btnEdges[k]:Hide() end
		row.btnEdges[1]:SetPoint("TOPLEFT", 0, -1) row.btnEdges[1]:SetPoint("TOPRIGHT", 0, -1) row.btnEdges[1]:SetHeight(1)
		row.btnEdges[2]:SetPoint("BOTTOMLEFT", 0, 1) row.btnEdges[2]:SetPoint("BOTTOMRIGHT", 0, 1) row.btnEdges[2]:SetHeight(1)
		row.btnEdges[3]:SetPoint("TOPLEFT", 0, -1) row.btnEdges[3]:SetPoint("BOTTOMLEFT", 0, 1) row.btnEdges[3]:SetWidth(1)
		row.btnEdges[4]:SetPoint("TOPRIGHT", 0, -1) row.btnEdges[4]:SetPoint("BOTTOMRIGHT", 0, 1) row.btnEdges[4]:SetWidth(1)
		row.arrow = row:CreateTexture(nil, "OVERLAY")
		row.arrow:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
		row.arrow:SetSize(16, 16)
		row.arrow:SetPoint("RIGHT", -10, 0)
		row.arrow:Hide()
		row.hl = row:CreateTexture(nil, "HIGHLIGHT")
		row.hl:SetAllPoints()
		row.hl:SetColorTexture(1, 1, 1, 0.1)
		row.gh = row:CreateTexture(nil, "BACKGROUND", nil, 3)       -- (a quest's rows lit together: its title and its objectives)
		row.gh:SetAllPoints()
		row.gh:Hide()
		row.sel = row:CreateTexture(nil, "BACKGROUND", nil, 2)
		row.sel:SetAllPoints()
		row.sel:Hide()
		row.check = row:CreateTexture(nil, "OVERLAY")
		row.check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
		row.check:SetSize(20, 20)
		row.check:SetPoint("LEFT", 1, 0)
		row.check:Hide()
		-- (a row's checkbox: ticked when its quest is in the tracker)
		row.cb = CreateFrame("Button", nil, row)
		row.cb:SetSize(20, 20)
		row.cb:SetPoint("RIGHT", -6, 0)
		row.cb:SetNormalTexture("Interface\\Buttons\\UI-CheckBox-Up")
		row.cb:SetHighlightTexture("Interface\\Buttons\\UI-CheckBox-Highlight", "ADD")
		row.cb.tick = row.cb:CreateTexture(nil, "OVERLAY")
		row.cb.tick:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
		row.cb.tick:SetAllPoints()
		row.cb:Hide()
		row.cb:SetScript("OnClick", function(self)
			local d = self:GetParent().data
			if d and d.onCheck then d.onCheck() end
		end)
		row.cb:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:AddLine(self.tick:IsShown() and "Remove from the quest tracker" or "Add to the quest tracker", 1, 0.82, 0)
			GameTooltip:Show()
		end)
		row.cb:SetScript("OnLeave", GameTooltip_Hide)
		-- (a quest row's icon at its start: the game's own quest icon in a round, softly raised badge; click it to focus the
		-- quest: the rim goes gold)
		row.rb = CreateFrame("Button", nil, row)
		row.rb:SetSize(26, 26)
		row.rb:SetPoint("LEFT", 4, 0)
		-- a circle: a coloured texture cut round by the game's circular mask, at a size and offset from the badge's centre
		local function Disc(layer, sub, size, dx, dy, r, g, b, a)
			local t = row.rb:CreateTexture(nil, layer, nil, sub)
			t:SetSize(size, size)
			t:SetPoint("CENTER", dx, dy)
			t:SetColorTexture(r, g, b, a)
			local m = row.rb:CreateMaskTexture()
			m:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
			m:SetAllPoints(t)
			t:AddMaskTexture(m)
			return t
		end
		Disc("BACKGROUND", -3, 27, 0, 0, 0, 0, 0, 0.35)                              -- (a soft dark halo, centred: it was offset downward, which made the badge look low)
		row.rb.fill = Disc("BACKGROUND", 0, 24, 0, 0, 0.13, 0.13, 0.15, 1)           -- (the badge itself)
		row.rb.icon = row.rb:CreateTexture(nil, "ARTWORK")
		row.rb.icon:SetPoint("CENTER")
		row.rb.icon:SetSize(20, 20)
		-- the badge's look: dark; a little lighter when pointed at; gold, with a dark icon, for the focused quest
		row.rb.qmark = row.rb:CreateFontString(nil, "OVERLAY")                -- (the focused badge's ?: dark on the gold)
		row.rb.qmark:SetFont("Fonts\\FRIZQT__.TTF", 20, "")
		row.rb.qmark:SetPoint("CENTER", 0, -1)
		row.rb.qmark:SetTextColor(0.12, 0.09, 0.03)
		row.rb.qmark:SetText("?")
		row.rb.qmark:Hide()
		row.rb.dots = {}                                                      -- (... and its three dots)
		for k, dx in ipairs({ -6, 0, 6 }) do
			local d = Disc("ARTWORK", 2, 4, dx, 0, 0.12, 0.09, 0.03, 1)
			d:Hide()
			row.rb.dots[k] = d
		end
		function row.rb:Paint()
			if self.on then
				self.fill:SetColorTexture(1, 0.82, 0.2, 1)
				self.icon:Hide()
				self.qmark:SetShown(self.turnin and true or false)
				for _, d in ipairs(self.dots) do d:SetShown(not self.turnin) end
			else
				if self.hot then self.fill:SetColorTexture(0.3, 0.3, 0.33, 1) else self.fill:SetColorTexture(0.13, 0.13, 0.15, 1) end
				self.icon:Show()
				self.qmark:Hide()
				for _, d in ipairs(self.dots) do d:Hide() end
			end
		end
		row.rb:Hide()
		row.rb:SetScript("OnClick", function(self)
			local d = self:GetParent().data
			if d and d.onRadio then d.onRadio() end
		end)
		row.rb:SetScript("OnEnter", function(self)
			self.hot = true
			self:Paint()
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:AddLine(self.on and "Focused in the quest tracker (click to unfocus)" or "Click to focus it in the quest tracker", 1, 0.82, 0)
			GameTooltip:AddLine("Only one quest is focused at a time", 0.7, 0.7, 0.7)
			GameTooltip:Show()
		end)
		row.rb:SetScript("OnLeave", function(self)
			self.hot = false
			self:Paint()
			GameTooltip:Hide()
		end)
		row.stop = CreateFrame("Button", nil, row)
		row.stop:SetSize(18, 18)
		row.stop:SetPoint("RIGHT", -6, 0)
		row.stop:SetNormalTexture("Interface\\Buttons\\UI-StopButton")
		row.stop:SetHighlightTexture("Interface\\Buttons\\UI-StopButton", "ADD")
		row.stop:Hide()
		row.stop:SetScript("OnClick", function(self)
			local d = self:GetParent().data
			if d and d.onStop then d.onStop() end
		end)
		row.stop:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:AddLine("Stop tracking", 1, 0.82, 0)
			GameTooltip:Show()
		end)
		row.stop:SetScript("OnLeave", GameTooltip_Hide)
		row.icon = row:CreateTexture(nil, "ARTWORK")
		row.icon:SetSize(16, 16)
		row.icon:SetPoint("LEFT", 10, 0)
		row.right = row:CreateFontString(nil, "OVERLAY", "FinalMapDeckSmall")
		row.right:SetPoint("RIGHT", -8, 0)
		row.right:SetWidth(120)
		row.right:SetJustifyH("RIGHT")
		row.label = row:CreateFontString(nil, "OVERLAY", "FinalMapDeckRow")
		row.label:SetJustifyH("LEFT")
		row.label:SetWordWrap(false)
		row:SetScript("OnEnter", function(self)
			if self.data and self.data.item then
				GameTooltip:SetOwner(self, "ANCHOR_NONE")
				PlaceTipAtCursor()
				if GameTooltip.SetItemByID then GameTooltip:SetItemByID(self.data.item)
				else GameTooltip:SetHyperlink("item:" .. self.data.item) end
				if self.data.tip then
					GameTooltip:AddLine(" ")
					for _, line in ipairs(self.data.tip) do GameTooltip:AddLine(line, 0.7, 0.7, 0.7) end
				end
				GameTooltip:Show()
				FollowTip(self)
			elseif self.data and self.data.tip then
				GameTooltip:SetOwner(self, "ANCHOR_NONE")
				PlaceTipAtCursor()
				for k, line in ipairs(self.data.tip) do
					if k == 1 then GameTooltip:AddLine(line, 1, 0.82, 0) else GameTooltip:AddLine(line, 0.7, 0.7, 0.7) end
				end
				GameTooltip:Show()
				FollowTip(self)
			end
			if self.data and self.data.group then
				hoverGroup = self.data.group
				for _, r in ipairs(rows) do r.gh:SetShown(r.data ~= nil and r.data.group == hoverGroup) end
			end
			if self.data and self.data.onEnter then hovering = true committed = false self.data.onEnter() end
		end)
		row:SetScript("OnLeave", function(self)
			GameTooltip:Hide()
			if self.data and self.data.group then
				hoverGroup = nil
				for _, r in ipairs(rows) do r.gh:Hide() end
			end
			if not (self.data and self.data.onEnter) then return end
			hovering = false
			C_Timer.After(0.25, Overview)       -- (moving to the next row is not leaving: it checks again)
		end)
		row:SetScript("OnClick", function(self, button)
			local d = self.data
			if not d then return end
			if button == "RightButton" then
				if d.onRight then d.onRight() end
			elseif d.onClick then
				d.onClick()
			end
		end)
		rows[i] = row
	end

	local since = 0
	menu:SetScript("OnUpdate", function(_, elapsed)
		if state.kind ~= "group" then return end
		since = since + elapsed
		if since < 1.5 then return end
		since = 0
		state.members, state.inGroup = Data.GroupMembers()
		Refresh()
	end)
	menu:SetScript("OnMouseWheel", function(_, delta)
		offset = math.max(0, offset - delta * 3)
		Refresh()
	end)
	menu:SetScript("OnShow", function()
		Anchor()
		committed = false
		UpdateTabs()
		Refresh()
	end)
	menu:SetScript("OnSizeChanged", function() if sectionMode then Refresh() end end)
	menu:SetScript("OnHide", function()
		if mod.QuestHold then mod.QuestHold(nil) end         -- (a quest kept lit for its page: let go)
		search:ClearFocus()
		search:SetText("")
		-- closed: the small pins go; with a result clicked, that one stays marked
		if Deck.Pin then Deck.Pin.ClearAll() end
		if chosen then committed = true end
		hovering = false
		-- closed without picking: no marker (the map stays where it is)
		if not committed and Deck.Pin then Deck.Pin.Hide() end
		UpdateTabs()
	end)
end

function UI.OpenMenu()
	if not menu:IsShown() then menu:Show() end
	Refresh()
end

-- a category's results (the shortcuts, and a pick in the search) in the sidebar: Nearest, then All
function UI.ShowCategory(cat, sub, label)
	EnsureTabs()
	OpenSide()
	if not tabs and not told then
		told = true
		Deck.Print("couldn't find the quest panel to put the list in, so it floats under the search box (/fmdeck frames lists what's on the map).")
	end
	-- (the one that's showing, pressed again: stays)
	if menu:IsShown() and state.kind == "results" and state.cat == cat and state.sub == sub then
		UpdateTabs()
		return
	end
	OpenResults(cat, sub, label)
	UpdateTabs()
end

function UI.OpenGroup()
	EnsureTabs()
	OpenSide()
	if menu:IsShown() and state.kind == "group" then UpdateTabs() return end   -- (already showing: stays)
	local members, inGroup = Data.GroupMembers()
	SetState({ kind = "group", members = members, inGroup = inGroup })
	if not menu:IsShown() then menu:Show() end
	Refresh()
	UpdateTabs()          -- (the sidebar may have been showing another view already: no OnShow to light this one)
end

function UI.ToggleMenu()
	if menu:IsShown() then
		menu:Hide()
	else
		SetState({ kind = "root" })
		menu:Show()
	end
end

--------------------------------------------------------------------------------
-- The bar
--------------------------------------------------------------------------------

local function FindMe()
	if not Ready() then return end
	local u, v = Data.PlayerWorld()
	if not u then
		Deck.Print("can't tell where you are (an instance, or the map isn't ready).")
		return
	end
	committed = true
	EnsureTabs()
	OpenSide()
	if Deck.Pin then Deck.Pin.Reset() end
	if Deck.Route then Deck.Route.ClearPlanned() end
	chosen, chosenKey = nil, nil
	SetState({ kind = "me" })
	if not menu:IsShown() then menu:Show() end
	Refresh()
	UpdateTabs()
	FlyTo(u, v)
	if Deck.Pin and Deck.Pin.Pulse then Deck.Pin.Pulse(u, v, 6) end   -- (a ring at your place, so it's easy to see)
end

UI.FindMe = FindMe

-- A shortcut: no menu, no list. The map flies to the nearest match and puts the pin on it, which stays
-- until the next search, Find me, or the map closing.
local function GoNearest(cat, sub, label)
	if not Ready() then return end
	committed = true
	if not sectionMode and menu:IsShown() then menu:Hide() end
	if Deck.Pin then Deck.Pin.Reset() end
	if Deck.Route then Deck.Route.ClearPlanned() end
	if not Data.IndexReady() then Deck.Print("loading QuestieDB (a moment, the first time)...") end
	Data.EnsureIndex(function(ok)
		if not ok then
			Deck.Print("QuestieDB isn't available (is the QuestieDB addon installed and enabled?)")
			return
		end
		local first = Data.Query(cat, sub)[1]
		if not first then
			Deck.Print("nothing found for " .. label .. ".")
			return
		end
		committed = true
		FlyTo(first.u, first.v)
		if Deck.Pin then Deck.Pin.Show(first.u, first.v, cat.icon) end
	end)
end

-- Right-click on a shortcut: the trail to its nearest match, on or off
local function ToggleRoute(s, cat)
	if not Ready() then return end
	if Deck.Route.Active() and Deck.Route.owner == s.id then
		Deck.Route.Clear()
		return
	end
	if not Data.IndexReady() then Deck.Print("loading QuestieDB (a moment, the first time)...") end
	Data.EnsureIndex(function(ok)
		if not ok then
			Deck.Print("QuestieDB isn't available (is the QuestieDB addon installed and enabled?)")
			return
		end
		local first = Data.Query(cat, s.sub)[1]
		if not first then
			Deck.Print("nothing found for " .. s.label .. ".")
			return
		end
		Deck.Route.To(first.u, first.v, s.id, first.name)
		if Deck.Pin then Deck.Pin.Show(first.u, first.v, cat.icon) end
	end)
end

-- Blizzard's map filter menu, from the toolbar's button: the game's own button does the work, unseen, moved beside
-- ours so its menu opens there
function UI.OpenFilter(anchor)
	local f = filterButton
	if not f then
		Deck.Print("the map's filter button wasn't found.")
		return
	end
	if not (InCombatLockdown() and f:IsProtected()) then
		f:ClearAllPoints()
		f:SetPoint("TOPRIGHT", anchor, "TOPLEFT", -4, 0)
	end
	local ok, err = pcall(function()
		if f.SetMenuOpen and f.IsMenuOpen then f:SetMenuOpen(not f:IsMenuOpen()) else f:Click() end
	end)
	if not ok then Deck.Print("the map's filter menu wouldn't open: " .. tostring(err)) end
end

-- the buttons that open something of their own (not a view of the sidebar): lit while it is open
local function FilterOpen()
	return filterButton and filterButton.IsMenuOpen and filterButton:IsMenuOpen() and true or false
end
local function SettingsOpen()
	return mod.MenuShown and mod.MenuShown() and true or false
end

-- a shortcut run from elsewhere (the settings panel)
function UI.RunShortcut(s)
	local cat = Data.Category(s.cat)
	if cat then
		if mod.CloseMenu then mod.CloseMenu() end   -- (from the settings panel: it's over the map)
		local map = _G.WorldMapFrame
		if map and not map:IsShown() then           -- (from the settings on their own: the list is on the map)
			if InCombatLockdown() then return end
			ToggleWorldMap()
			C_Timer.After(0, function() if map:IsShown() then UI.ShowCategory(cat, s.sub, s.label) end end)
			return
		end
		UI.ShowCategory(cat, s.sub, s.label)
	end
end

local function Tip(button)
	GameTooltip:SetOwner(button, "ANCHOR_LEFT")
	GameTooltip:AddLine(button.tip, 1, 1, 1)
	if button.hint then GameTooltip:AddLine(button.hint, 0.6, 0.6, 0.6) end
	GameTooltip:Show()
end

-- the one showing: a faint wash of the accent colour in a thin outline of it, its icon at full strength; the others
-- are dimmed and have neither
local function PaintButton(b, on)
	b.lit = on and true or false
	local th = Theme.Get()
	local a = th.accent
	if on then
		b.bg:SetColorTexture(a[1], a[2], a[3], 0.16)
	else
		b.bg:SetColorTexture(unpack(th.btn))
	end
	for _, edge in ipairs(b.edges) do
		edge:SetColorTexture(a[1], a[2], a[3], 0.65)
		edge:SetShown(on and true or false)
	end
	b.icon:SetVertexColor(1, 1, 1)
	b.icon:SetAlpha(on and 1 or 0.6)
end

local function MakeButton()
	local b = CreateFrame("Button", nil, bar)
	b:SetSize(BTN, BTN)
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	b.bg = b:CreateTexture(nil, "BACKGROUND")
	b.bg:SetPoint("TOPLEFT", 1, -1)
	b.bg:SetPoint("BOTTOMRIGHT", -1, 1)
	b.bg:SetColorTexture(unpack(Theme.Get().btn))
	b.icon = b:CreateTexture(nil, "ARTWORK")
	b.icon:SetPoint("CENTER")
	b.icon:SetSize(BTN - 8, BTN - 8)
	b.hl = b:CreateTexture(nil, "HIGHLIGHT")
	b.hl:SetPoint("TOPLEFT", 1, -1)
	b.hl:SetPoint("BOTTOMRIGHT", -1, 1)
	b.hl:SetColorTexture(1, 1, 1, 0.09)             -- (pointing at it: the tile a little lighter)
	AddEdges(b)                     -- (the outline of the one showing: PaintButton)
	b.count = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	b.count:SetPoint("BOTTOMRIGHT", 1, 1)
	b:SetScript("OnEnter", Tip)
	b:SetScript("OnLeave", GameTooltip_Hide)
	return b
end

-- Clear: the trail, the marker and the result pins, and the waypoint set from the lists, in one click. Its button is on
-- the map's top right corner, and only there while there is something to clear; its tooltip says what that is.
function UI.ClearAll()
	if Deck.Pin then Deck.Pin.Reset() end
	if Deck.Route then Deck.Route.Clear() end
	chosen = nil chosenKey = nil
	if waypointKey then
		if mod.ClearPin then mod.ClearPin() end
		waypointKey = nil
	end
	UpdateClear()
	if Refresh and menu and (menu:IsShown() or sectionMode) then pcall(Refresh) end
end

function UpdateClear()
	local b = UI.clearOverlay
	if not b then return end
	local parts = {}
	if Deck.Route and Deck.Route.Active() then parts[#parts + 1] = "the trail" end
	if Deck.Pin and Deck.Pin.HasMarker() then parts[#parts + 1] = "the marker" end
	if waypointKey and mod.WaypointPoint and mod.WaypointPoint() ~= nil then parts[#parts + 1] = "the waypoint" end
	if #parts == 0 then
		b:Hide()
		return
	end
	b.hint = "Removes: " .. table.concat(parts, ", ")
	b:SetWidth(math.ceil(b.label:GetStringWidth()) + 48)
	b:Show()
end


-- Where the buttons go: one under the other
function UI.Arrange()
	if not bar then return end
	local n = 0
	for _, b in ipairs(buttons) do
		if b:IsShown() then
			b:ClearAllPoints()
			b:SetPoint("TOP", bar, "TOP", 0, -(4 + n * (BTN + GAP)))
			b:SetSize(BTN, BTN)
			local a = b.aspect or 1
			b.icon:SetSize((BTN - 8) * math.min(1, a), (BTN - 8) / math.max(1, a))      -- (a picture keeps its proportions)
			n = n + 1
		end
	end
	if n == 0 then return end
	bar:SetSize(BTN + 8, 8 + n * BTN + (n - 1) * GAP)
end

-- /fmdeck edge: the numbers the side panel's edges are placed by (to read where they go wrong)
function UI.EdgeReport()
	local wm = _G.WorldMapFrame
	local log = FindLog()
	local sc = wm and wm.ScrollContainer
	local function R(f) return f and f.GetRight and f:GetRight() and ("%.1f"):format(f:GetRight()) or "?" end
	local function L(f) return f and f.GetLeft and f:GetLeft() and ("%.1f"):format(f:GetLeft()) or "?" end
	local okF, filter = pcall(FindFilter, wm)
	Deck.Print(("map: left %s right %s; map canvas right %s"):format(L(wm), R(wm), R(sc)))
	Deck.Print(("quest panel: left %s right %s (shown %s)"):format(L(log), R(log), tostring(log and log:IsShown())))
	Deck.Print(("our list: left %s right %s (docked %s)"):format(L(menu), R(menu), tostring(sectionMode)))
	Deck.Print(("title row: right %s; filter button %s right %s"):format(R(wm and wm.NavBar), okF and filter and ((filter.GetName and filter:GetName()) or "unnamed") or "not found", R(okF and filter or nil)))
	local names = {}
	for _, f in ipairs(CandidatesByPlace(wm)) do
		names[#names + 1] = ("%s [%.0f-%.0f]"):format((f.GetName and f:GetName()) or "unnamed", f:GetLeft(), f:GetRight())
	end
	Deck.Print("small frames beside the title row: " .. (#names > 0 and table.concat(names, ", ") or "none"))
	local inset = wm and wm.BorderFrame and wm.BorderFrame.Inset
	Deck.Print(("window inner border (BorderFrame.Inset): %s"):format(inset and inset.GetRight and ("left %.1f right %.1f"):format(inset:GetLeft() or 0, inset:GetRight() or 0) or "not there"))
	Deck.Print(("saved: border %s, nav extra %s; scale %.3f"):format(tostring(Deck.db and Deck.db.navBorder), tostring(Deck.db and Deck.db.navExtra), wm and wm:GetEffectiveScale() or 0))
end

-- the buttons: Find me, Search, then each shortcut
function UI.Layout()
	if not bar then return end
	local specs = {
		-- the views of the section under the toolbar (the one showing is marked)
		{ icon = "Interface\\Common\\UI-Searchbox-Icon", art = "search", tip = "Map Search", view = "search", onClick = UI.ShowSearch },
		{ atlas = { "UI-HUD-MicroMenu-Questlog-Up" }, icon = "Interface\\Buttons\\UI-MicroButton-Quest-Up", art = "quests", tip = "Quest Log", view = "quests", onClick = UI.ShowQuests },
		{ atlas = { "UI-HUD-MicroMenu-Communities-Up", "socialqueuing-icon-group" }, icon = "Interface\\FriendsFrame\\UI-Toast-FriendOnlineIcon", art = "group", tip = "Party, raid and friends", view = "group", onClick = UI.OpenGroup },
		{ icon = "Interface\\Icons\\Ability_Hunter_SniperShot", art = "me", tip = "Find me", view = "me", onClick = FindMe },
	}
	for _, s in ipairs(Deck.db.shortcuts) do
		local cat = Data.Category(s.cat)
		if cat then
			specs[#specs + 1] = {
				icon = cat.icon, art = "cat_" .. cat.key, tip = s.label, hint = "Left-click: its results in the sidebar\nRight-click: show or hide the route to the nearest", shortcut = s,
				onRight = function() ToggleRoute(s, cat) end,
				onClick = function()
					UI.ShowCategory(cat, s.sub, s.label)
				end,
			}
		end
	end
	specs[#specs + 1] = {
		icon = "Interface\\Icons\\INV_Misc_Spyglass_03", art = "filter", tip = "Map filters", onClick = UI.OpenFilter, isOn = FilterOpen,
	}
	-- FinalMap's settings: the last button
	specs[#specs + 1] = {
		icon = "Interface\\Icons\\INV_Misc_Gear_01", art = "settings", tip = "FinalMap settings", isOn = SettingsOpen,
		onClick = function() if ns.OpenOptions then ns.OpenOptions() end end,
	}
	for i, spec in ipairs(specs) do
		local b = buttons[i] or MakeButton()
		buttons[i] = b
		b.tip, b.hint, b.shortcut, b.onClick, b.onRight = spec.tip, spec.hint, spec.shortcut, spec.onClick, spec.onRight
		b.view, b.isOn = spec.view, spec.isOn
		do   -- (painted again each time, so a new theme reaches them)
			local th = Theme.Get()
			b.bg:SetColorTexture(unpack(th.btn))
		end
		PaintButton(b, false)          -- (every button starts unlit, the ones that are never lit too)
		b.icon:SetTexCoord(0, 1, 0, 1)
		if spec.art and CUSTOM[spec.art] then
			b.aspect = nil
			b.icon:SetTexture(ART .. spec.art)
		else
			-- (the game's own picture, its toolbar's button: the first of the atlas names this client has, else the older icon)
			b.aspect = nil
			local found
			for _, name in ipairs(spec.atlas or {}) do
				local info = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(name)
				if info then
					b.icon:SetAtlas(name, false)
					if info.width and info.height and info.height > 0 then b.aspect = info.width / info.height end
					found = true
					break
				end
			end
			if not found then b.icon:SetTexture(spec.icon) end
		end
		b:SetScript("OnClick", function(self, button)
			if button == "RightButton" then
				if self.onRight then self.onRight() end
			elseif self.onClick then
				self.onClick(self)
			end
		end)
		b:Show()
	end
	for i = #specs + 1, #buttons do buttons[i]:Hide() end
	UI.Arrange()
	if UI.OnShortcutsChanged then UI.OnShortcutsChanged() end
	if UpdateTabs then UpdateTabs() end
	if UpdateClear then UpdateClear() end
end

local function BuildSearch()
	-- (the map's search text is held by a box that is never shown: the sidebar's box is the one you type in, and the
	-- two are kept the same. The title row is Blizzard's again: its zone breadcrumb.)
	search = CreateFrame("EditBox", "FinalMapDeckSearch", strip)
	search:SetAutoFocus(false)
	search:SetSize(1, 1)
	search:SetPoint("TOPLEFT")
	search:SetFontObject("FinalMapDeckRow")
	search:Hide()
	search:HookScript("OnTextChanged", function()
		if syncing then return end
		Mirror(search, panelSearch)
		offset = 0
		if menu and menu:IsShown() then Refresh() end
	end)
end

-- The Blizzard theme's panel is the quest log's: its own background art and the game's recessed-panel border
-- (NineSlice layout), each only where this client has it; the Modern theme's is flat with a hairline edge.
local function StyleMenuChrome()
	if not menu then return end
	local th = Theme.Get()
	local blizzard = th.art ~= nil
	if blizzard and not menu.art then
		menu.art = menu:CreateTexture(nil, "BACKGROUND", nil, 1)
		menu.art:SetAllPoints()
		if th.art.atlas and C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(th.art.atlas) then
			menu.art:SetAtlas(th.art.atlas)
		end
		menu.art:SetAlpha(th.art.alpha or 1)
		local util = _G.NineSliceUtil
		if th.inset and util and util.GetLayout and util.GetLayout(th.inset) then
			local ok, nine = pcall(CreateFrame, "Frame", nil, menu, "NineSlicePanelTemplate")
			if ok and nine and pcall(util.ApplyLayoutByName, nine, th.inset) then
				nine:SetAllPoints()
				nine:SetFrameLevel(menu:GetFrameLevel() + 1)
				menu.nine = nine
			end
		end
	end
	-- Blizzard's own quest log (the quest view in this theme): black behind it, its parchment art off
	local log = FindLog()
	if log then
		if not log.fmBlack then
			log.fmBlack = log:CreateTexture(nil, "BACKGROUND", nil, -8)
			log.fmBlack:SetAllPoints()
			log.fmBlack:SetColorTexture(0, 0, 0, 1)
		end
		-- (not with "Use Blizzard's quest log": then it's left as the game draws it)
		local black = blizzard and not mod.db.blizzardQuestLog
		log.fmBlack:SetShown(black)
		if log.Background and log.Background.SetAlpha then log.Background:SetAlpha(black and 0 or 1) end
	end
	if menu.art then menu.art:SetShown(blizzard) end
	-- (docked in the quest panel: no light recessed-panel border; a thin dark edge only, so it sits in the window's frame)
	local docked = sectionMode and true or false
	if menu.nine then menu.nine:SetShown(blizzard and not docked) end
	for _, e in ipairs(menu.edges or {}) do
		e:SetShown(docked or not (blizzard and menu.nine))
		if docked then e:SetColorTexture(0.03, 0.03, 0.03, 1) end
	end
	if close then
		if close.blz then close.blz:SetShown(blizzard) end
		close:SetShown(not (blizzard and close.blz))
	end
end


-- Where the list goes: over the quest panel (under the tab bar) when that's open; else floating under the
-- search box.
-- How far the docked list reaches left of the quest panel (to meet the map) and how far its right edge is held in (to sit
-- inside the window's brass border), from where things are now. Also whether both could be measured: they can't be while
-- the window is still laying itself out (the arrow button is placed after the panel opens), which is why the last good
-- values are kept and used the moment the panel opens.
local function PanelEdges(log)
	local wm = _G.WorldMapFrame
	local gap, inset, gapOk, insetOk = 0, 0, false, false
	local sc = wm and wm.ScrollContainer
	local pl, mr = log:GetLeft(), sc and sc:GetRight()
	if pl and mr and pl - mr > 0 and pl - mr < 16 then gap, gapOk = pl - mr, true end
	local mrr, lr = wm and wm:GetRight(), log:GetRight()
	local border = Deck.db and Deck.db.navBorder
	-- (the filter arrow button's right edge, when it can be found, is the line to keep to: its dark edge meets the border)
	local okF, filter = pcall(FindFilter, wm)
	local fr = okF and filter and filter.GetRight and filter:GetRight()
	-- (best: the window's own inner border frame, whose right edge is where its brass border begins)
	local inner = wm and wm.BorderFrame and wm.BorderFrame.Inset and wm.BorderFrame.Inset.GetRight and wm.BorderFrame.Inset:GetRight()
	if lr and inner and lr - inner > 0 and lr - inner < 16 then
		inset, insetOk = lr - inner, true
	elseif lr and fr and lr - fr > 0 and lr - fr < 16 then
		-- (the arrow button stops a little short of the brass border: trimmed only by what's left of the gap. 3.8 units
		-- is the estimate from two screenshots, one with the list over the border, one with a gap; /fmdeck edge has the numbers)
		inset, insetOk = math.max(0, (lr - fr) - 3.8), true
	elseif mrr and lr and border then
		local over = lr - (mrr - border)
		if over > 0 and over < 16 then inset, insetOk = over, true end
	end
	return gap, inset, gapOk and insetOk
end

-- measured again once the window has settled, and kept (in the saved settings too) for the next time it opens
function UI.RemeasurePanel()
	local log = FindLog()
	if not (menu and log and log:IsShown() and Deck.db) then return end
	local gap, inset, ok = PanelEdges(log)
	if ok then Deck.db.panelGap, Deck.db.panelInset = gap, inset end
end

function Anchor()
	local log = FindLog()
	menu:ClearAllPoints()
	if log and log:IsShown() then
		-- (the whole of the quest panel: straight on it, not on a frame beside it)
		sectionMode = true
		-- (the last settled values, at once: measured as it opens, the panel showed first where the window's layout had
		-- put things and then moved, by the amount they came to)
		local gap, inset = Deck.db and Deck.db.panelGap, Deck.db and Deck.db.panelInset
		if not (gap and inset) then gap, inset = PanelEdges(log) end
		menu:SetPoint("TOPLEFT", log, "TOPLEFT", -gap, PANEL_UP)
		menu:SetPoint("BOTTOMRIGHT", log, "BOTTOMRIGHT", -inset, PANEL_UP + PANEL_BOTTOM)
		menu.skinKind = "panelSolid" Restyle(menu) StyleMenuChrome()
	else
		sectionMode = false
		menu:SetPoint("TOPRIGHT", bar, "TOPLEFT", -4, 0)
		menu:SetWidth(MENU_W)
		menu.skinKind = "panel" Restyle(menu) StyleMenuChrome()
	end
end

local function QuestCounts()
	local n, max = 0, 40
	pcall(function()
		if C_QuestLog and C_QuestLog.GetNumQuestLogEntries then
			local _, q = C_QuestLog.GetNumQuestLogEntries()
			n = q or 0
		elseif GetNumQuestLogEntries then
			local _, q = GetNumQuestLogEntries()
			n = q or 0
		end
	end)
	pcall(function() if C_QuestLog and C_QuestLog.GetMaxNumQuestsCanAccept then max = C_QuestLog.GetMaxNumQuestsCanAccept() or 40 end end)
	return n, max
end

-- the toolbar's place: over the map's right edge. Anchored to the map's canvas, so with the sidebar open it is just
-- left of it. Lower in a dungeon's view, whose own bar has its close button in that corner.
local barDrop
local function PlaceBar()
	local map = _G.WorldMapFrame
	if not (bar and map) then return end
	local drop = BAR_INSET + ((mod.DungeonViewShown and mod.DungeonViewShown()) and DUNGEON_HEAD or 0)
	if drop == barDrop then return end
	barDrop = drop
	bar:ClearAllPoints()
	bar:SetPoint("TOPRIGHT", map.ScrollContainer or map, "TOPRIGHT", -BAR_INSET, -drop)
end

-- which view the section shows (marked on the toolbar), and the quest count
function UpdateTabs()
	if not bar or not menu then return end
	local log = FindLog()
	-- (the one view showing is the one lit: a shortcut's own results light that shortcut, Find me lights itself)
	local function ShortcutShowing(s)
		if not (menu:IsShown() and state.cat and state.cat.key == s.cat) then return false end
		return (state.kind == "results" and state.sub == s.sub) or (state.kind == "class" and s.sub == nil)
	end
	local anyShortcut = false
	for _, b in ipairs(buttons) do
		if b.shortcut and ShortcutShowing(b.shortcut) then anyShortcut = true end
	end
	-- (with the sidebar closed, none is lit)
	local view = (log and log:IsShown()) and "quests" or nil
	if menu:IsShown() then
		view = (state.kind == "group" and "group") or ((state.kind == "quests" or state.kind == "quest") and "quests") or (state.kind == "me" and "me")
			or (anyShortcut and "shortcut") or "search"
	end
	local n, max = QuestCounts()
	for _, b in ipairs(buttons) do
		if b.view then PaintButton(b, b.view == view)
		elseif b.shortcut then PaintButton(b, ShortcutShowing(b.shortcut) and true or false)
		elseif b.isOn then PaintButton(b, b.isOn()) end
		if b.view == "quests" then
			b.tip = "Quest Log  " .. n .. "/" .. max
			b.count:SetText("")                  -- (no number on the button: the tooltip has it)
		end
	end
end

-- the section's views: the quest log (Blizzard's, as it is) or the map search's lists
told = false
local function NoPanel()
	if not tabs and not told then
		told = true
		Deck.Print("couldn't find the quest panel to put the list in, so it floats under the search box (/fmdeck frames lists what's on the map).")
	end
end

function UI.ShowSearch()
	EnsureTabs()
	OpenSide()
	NoPanel()
	if not menu:IsShown() then
		state = { kind = "root" }
		offset = 0
		menu:Show()
	elseif state.kind ~= "root" then
		SetState({ kind = "root" })            -- (from any other view: Find me, a quest's page, a list of results too)
	end
	Refresh()
	UpdateTabs()
end

-- back to the quest view (the key, and the game's other ways in: the quest panel is open already)
function UI.QuestViewOnly()
	if OwnQuests() then
		if not (menu:IsShown() and state.kind == "quests") then
			SetState({ kind = "quests" })
			questFilter = ""
			if not menu:IsShown() then menu:Show() end
			Refresh()
		end
	elseif menu:IsShown() then
		menu:Hide()
	end
	UpdateTabs()
end

-- the Quest Log button: the quest view, and the quest panel opened if it was closed
function UI.ShowQuests()
	EnsureTabs()
	OpenSide()
	if Deck.db then Deck.db.blizzardLog = nil end     -- (ours again, if Blizzard's was showing)
	UI.QuestViewOnly()
	UpdateTabs()
end

-- "Use Blizzard's quest log" switched in the settings: the sidebar changes over at once
function UI.ApplyQuestLogSetting()
	if not menu then return end
	if Deck.db then Deck.db.blizzardLog = nil end
	StyleMenuChrome()
	if OwnQuests() then
		local l = FindLog()
		if not menu:IsShown() and l and l:IsVisible() then UI.QuestViewOnly() end
	elseif menu:IsShown() and (state.kind == "quests" or state.kind == "quest") then
		menu:Hide()
	end
	UpdateTabs()
end

-- the quest section's events: the list kept up to date, and following the panel opening and closing
local questPending = false
local function BuildTabs(map)
	local log = FindLog()
	if not log then return end
	tabs = CreateFrame("Frame", "FinalMapDeckTabs", map)
	tabs:RegisterEvent("QUEST_LOG_UPDATE")
	tabs:RegisterEvent("QUEST_WATCH_LIST_CHANGED")
	tabs:SetScript("OnEvent", function(_, event)
		if (event == "QUEST_LOG_UPDATE" or event == "QUEST_WATCH_LIST_CHANGED") and menu:IsShown() and state.kind == "quests" and not questPending then
			questPending = true
			C_Timer.After(0.3, function()
				questPending = false
				if menu:IsShown() and state.kind == "quests" then Refresh() end
			end)
		elseif (event == "QUEST_LOG_UPDATE" or event == "QUEST_WATCH_LIST_CHANGED") and menu:IsShown() and state.kind == "quest" and menu.page and not questPending then
			-- (a quest's page: only its layout is read again, its objectives; the page's own reading of the quest
			-- selects it in the log, which must not start another round of this)
			questPending = true
			C_Timer.After(0.3, function()
				questPending = false
				if menu:IsShown() and state.kind == "quest" and menu.page and menu.page:IsShown() then menu.page:Layout() end
			end)
		end
		UpdateTabs()
	end)
	-- the quest panel opening or closing: the list moves into it or out of it
	local function Moved()
		if menu:IsShown() then Anchor() Refresh() end
		-- (only a panel that's on screen: as the map closes the panel hides with it, still counting as shown, and the
		-- list put up then was floating over the map at its next opening)
		if OwnQuests() and not menu:IsShown() then
			local l = FindLog()
			if l and l:IsVisible() then UI.QuestViewOnly() end
		end
		UpdateTabs()
		-- (the window's layout settles a moment after the panel opens: the list's edge is measured again then)
		C_Timer.After(0.15, function()
			UI.RemeasurePanel()
			if menu:IsShown() and sectionMode then Anchor() end
		end)
		C_Timer.After(0.5, function() UI.RemeasurePanel() end)
	end
	log:HookScript("OnShow", Moved)
	log:HookScript("OnHide", function()
		-- (the panel closed, by the map's own question-mark button or any other way: the list in it goes with it, so the
		-- map has the whole width; as its x does)
		if menu:IsShown() and sectionMode and not InCombatLockdown() then menu:Hide() end
		Moved()
	end)
	-- the quest log's key (and the game's own ways to open it): back to the quest view
	for _, name in ipairs({ "ToggleQuestLog", "ShowQuestLog", "QuestMapFrame_Open", "QuestMapFrame_Toggle", "QuestLogFrame_Show" }) do
		if type(_G[name]) == "function" then
			hooksecurefunc(name, function()
				if UI.openingPage then return end
				local l = FindLog()
				if l and l:IsShown() then UI.QuestViewOnly()
				elseif menu:IsShown() and state.kind == "quests" then menu:Hide() end
			end)
		end
	end
	UpdateTabs()
end


-- (the panel may not exist yet at login: tried again when the map opens, and when a view is picked)
function EnsureTabs()
	if tabs then return end
	local map = _G.WorldMapFrame
	if map and FindLog() then BuildTabs(map) end
end

-- The settings panel's row of search shortcuts (Panel.lua calls this where OpenMap's own search box was):
-- the same ones as on the toolbar; click one to go, right-click to take it off. Returns the height it used.
function mod.BuildDeckShortcuts(parent, x, y, width)
	local head = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	head:SetPoint("TOPLEFT", x, y)
	head:SetText("Quick Searches")
	-- (a section heading: a thin bronze rule under it, as the menu's other sections have)
	local rule = parent:CreateTexture(nil, "ARTWORK")
	rule:SetColorTexture(0.66, 0.49, 0.28, 0.5)
	rule:SetHeight(1)
	rule:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y - 20)
	rule:SetPoint("TOPRIGHT", parent, "TOPLEFT", x + width, y - 20)

	local reset = CreateFrame("Button", nil, parent)
	reset:SetSize(60, 16)
	reset:SetPoint("TOPRIGHT", parent, "TOPLEFT", x + width, y + 2)
	reset.label = reset:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	reset.label:SetPoint("RIGHT")
	reset.label:SetText("Reset")
	reset:SetScript("OnClick", function() Deck.ResetShortcuts() end)
	reset:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine("Back to the default shortcuts", 1, 1, 1)
		GameTooltip:Show()
	end)
	reset:SetScript("OnLeave", GameTooltip_Hide)

	local hint = parent:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	hint:SetPoint("TOPLEFT", x, y - 66)
	hint:SetWidth(width)
	hint:SetJustifyH("LEFT")
	hint:SetText("Right-click one to remove it. To add one, right-click a category in Map Search.")

	-- the theme: Blizzard or Modern
	local themeHead = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	themeHead:SetPoint("TOPLEFT", x, y - 102)
	themeHead:SetText("Theme")
	local themeButtons = {}
	local function PaintThemes()
		local current = Theme.Name()
		for _, tb in ipairs(themeButtons) do
			local on = tb.key == current
			tb.label:SetTextColor(on and 1 or 0.6, on and 0.82 or 0.6, on and 0 or 0.6)
			tb.bar:SetShown(on)
		end
	end
	for k, key in ipairs(Theme.order) do
		local tb = CreateFrame("Button", nil, parent)
		tb:SetSize(86, 22)
		tb:SetPoint("TOPLEFT", parent, "TOPLEFT", x + 52 + (k - 1) * 92, y - 98)
		tb.key = key
		tb.bg = tb:CreateTexture(nil, "BACKGROUND")
		tb.bg:SetAllPoints()
		tb.bg:SetColorTexture(1, 1, 1, 0.08)
		tb.bar = tb:CreateTexture(nil, "OVERLAY")
		tb.bar:SetColorTexture(1, 0.82, 0, 1)
		tb.bar:SetPoint("BOTTOMLEFT")
		tb.bar:SetPoint("BOTTOMRIGHT")
		tb.bar:SetHeight(2)
		tb.label = tb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		tb.label:SetPoint("CENTER")
		tb.label:SetText(Theme.defs[key].name)
		tb:SetScript("OnClick", function() Theme.Set(key) PaintThemes() end)
		themeButtons[k] = tb
	end
	PaintThemes()

	local btns = {}
	local function Fill()
		local n = 0
		for _, s in ipairs(Deck.db.shortcuts) do
			local cat = Data.Category(s.cat)
			if cat then
				n = n + 1
				local b = btns[n]
				if not b then
					b = CreateFrame("Button", nil, parent)
					b:SetSize(32, 32)
					b.bg = b:CreateTexture(nil, "BACKGROUND")
					b.bg:SetAllPoints()
					b.bg:SetColorTexture(1, 1, 1, 0.08)
					b.icon = b:CreateTexture(nil, "ARTWORK")
					b.icon:SetPoint("TOPLEFT", 4, -4)
					b.icon:SetPoint("BOTTOMRIGHT", -4, 4)
					b.hl = b:CreateTexture(nil, "HIGHLIGHT")
					b.hl:SetAllPoints()
					b.hl:SetColorTexture(1, 1, 1, 0.18)
					b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
					b:SetScript("OnEnter", function(self)
						GameTooltip:SetOwner(self, "ANCHOR_TOP")
						GameTooltip:AddLine(self.shortcut.label, 1, 1, 1)
						GameTooltip:AddLine("Click: fly there. Right-click: remove.", 0.6, 0.6, 0.6)
						GameTooltip:Show()
					end)
					b:SetScript("OnLeave", GameTooltip_Hide)
					b:SetScript("OnClick", function(self, button)
						if button == "RightButton" then
							for k, sc in ipairs(Deck.db.shortcuts) do
								if sc == self.shortcut then table.remove(Deck.db.shortcuts, k) break end
							end
							GameTooltip:Hide()
							UI.Layout()
						else
							UI.RunShortcut(self.shortcut)
						end
					end)
					btns[n] = b
				end
				b.shortcut = s
				b.icon:SetTexture(cat.icon)
				b:ClearAllPoints()
				b:SetPoint("TOPLEFT", parent, "TOPLEFT", x + (n - 1) * 36, y - 28)
				b:Show()
			end
		end
		for i = n + 1, #btns do btns[i]:Hide() end
	end
	UI.OnShortcutsChanged = Fill
	Fill()
	return 130
end

-- Blizzard's map filter button (what the map shows: tracking, pins): found among the map's overlay frames,
-- hidden, and opened from the toolbar's own button instead. Looked for by name first, then by having a dropdown.
local filterFrame
-- the small frames beside the title row, nearest first: { frame, ... }
CandidatesByPlace = function(map)
	local nav = map and map.NavBar
	local nr, nt, nb = nav and nav:GetRight(), nav and nav:GetTop(), nav and nav:GetBottom()
	if not (nr and nt and nb) then return {} end
	local seen, out = {}, {}
	local function Consider(f)
		if not f or seen[f] or not f.GetRight or not f.IsShown or not f:IsShown() or f == nav or f == strip or f == bar then return end
		seen[f] = true
		local l, r, t, b = f:GetLeft(), f:GetRight(), f:GetTop(), f:GetBottom()
		if not (l and r and t and b) then return end
		local w, h = r - l, t - b
		local mid = (t + b) / 2
		if w <= 64 and h <= 64 and w >= 8 and mid <= nt and mid >= nb and l >= nr - 40 then out[#out + 1] = f end
	end
	for _, f in ipairs(map.overlayFrames or {}) do Consider(f) end
	for _, f in ipairs({ map:GetChildren() }) do Consider(f) end
	table.sort(out, function(a, b) return a:GetLeft() < b:GetLeft() end)
	return out
end
function FindByPlace(map)
	return CandidatesByPlace(map)[1]
end
FindFilter = function(map)
	if filterFrame then return filterFrame end
	local frames = map.overlayFrames or {}
	for _, f in ipairs(frames) do
		local name = ((f.GetName and f:GetName()) or ""):lower()
		if name:find("trackingoptions", 1, true) or name:find("filter", 1, true) then filterFrame = f return f end
	end
	for _, f in ipairs(frames) do
		if f.DropDown or f.ToggleMenu then filterFrame = f return f end
	end
	-- by where it is: the small button just right of the title row (the arrow in a box)
	local best = FindByPlace(map)
	if best then filterFrame = best return best end
end


-- /fmdeck atlas [words]: the names of this client's game art (atlases) that contain any of the words (a default
-- set for UI chrome), written to the saved variables (FinalMapDeckDB.atlasDump: /reload writes the file)
function UI.DumpAtlases(words)
	local names = C_Texture and C_Texture.GetAtlasElements and C_Texture.GetAtlasElements()
	if not names then
		Deck.Print("this client can't list its game art (C_Texture.GetAtlasElements).")
		return
	end
	local DEFAULT = "questlog quest-log common-dropdown inset nineslice header searchbox ornament redbutton uiframe gamemenu expand collapse plus minus scrollbar list tab frame-"
	local list = (words and words ~= "") and words or DEFAULT
	local keys = {}
	for w in list:gmatch("%S+") do keys[#keys + 1] = w:lower() end
	local out = {}
	for _, name in ipairs(names) do
		local lower = name:lower()
		for _, k in ipairs(keys) do
			if lower:find(k, 1, true) then out[#out + 1] = name break end
		end
		if #out >= 4000 then break end
	end
	table.sort(out)
	Deck.db.atlasDump = out
	Deck.Print(#out .. " of " .. #names .. " game art names recorded. /reload writes them to FinalMapDeckDB.lua; then tell Claude it's done.")
end


-- /fmdeck frames: every button and named frame under the map, with its place on the screen, written to the
-- saved variables (FinalMapDeckDB.frameDump: /reload writes the file) and the first ones to chat. For finding
-- Blizzard's own pieces by their real names.
function UI.DumpFrames()
	local map = _G.WorldMapFrame
	if not map then Deck.Print("no world map frame.") return end
	local out = {}
	local function R(v) return v and math.floor(v + 0.5) or "?" end
	local function Name(f)
		return (f.GetName and f:GetName()) or "(unnamed)"
	end
	local function Describe(f, depth, path)
		local kind = (f.GetObjectType and f:GetObjectType()) or "?"
		local l, t2, w, h = R(f.GetLeft and f:GetLeft()), R(f.GetTop and f:GetTop()), R(f.GetWidth and f:GetWidth()), R(f.GetHeight and f:GetHeight())
		local script = ((f.GetScript and (f:GetScript("OnClick") or f:GetScript("OnMouseDown"))) and " +click" or "") ..
			(f.GetFrameStrata and (" " .. f:GetFrameStrata() .. "/" .. (f:GetFrameLevel() or "?")) or "")
		return string.rep("  ", depth) .. Name(f) .. " [" .. kind .. (f:IsShown() and "" or ", hidden") .. "] at " ..
			l .. "," .. t2 .. " size " .. w .. "x" .. h .. " a=" .. string.format("%.1f", f:GetAlpha() or 0) ..
			script .. (f.DropDown and " +DropDown" or "") .. (f.ToggleMenu and " +ToggleMenu" or "") .. (path and ("  <" .. path .. ">") or "")
	end
	-- the map's own named parts that other code finds buttons by
	out[#out + 1] = "overlayFrames:"
	for i, f in ipairs(map.overlayFrames or {}) do out[#out + 1] = "  " .. i .. ": " .. Describe(f, 0) end
	for _, key in ipairs({ "NavBar", "QuestLog", "SidePanelToggle", "BorderFrame", "ScrollContainer" }) do
		local f = map[key]
		out[#out + 1] = key .. ": " .. (f and Describe(f, 0) or "none")
	end
	-- everything under the map that is a button, or has a name, to a few levels down
	local seen, count = {}, 0
	local function Walk(f, depth, path)
		if seen[f] or depth > 5 or count > 400 then return end
		seen[f] = true
		for _, c in ipairs({ f:GetChildren() }) do
			if not seen[c] then
				local named = c.GetName and c:GetName()
				local kind = c.GetObjectType and c:GetObjectType()
				if named or kind == "Button" or kind == "CheckButton" or c.DropDown or c.ToggleMenu then
					count = count + 1
					out[#out + 1] = Describe(c, depth, path)
				end
				Walk(c, depth + 1, (named or path))
			end
		end
	end
	out[#out + 1] = "tree under WorldMapFrame (named frames and buttons):"
	Walk(map, 1, "WorldMapFrame")
	local found = FindFilter(map)
	out[#out + 1] = "filter button taken to be: " .. (found and Describe(found, 0) or "not found")
	Deck.db.frameDump = out
	Deck.Print(#out .. " lines recorded. Type /reload to write them to FinalMapDeckDB.lua, then tell Claude it's done.")
	for i = 1, math.min(#out, 14) do Deck.Print(out[i]) end
end


-- the theme changed: every surface, box, button and list row is painted again (the texts follow by themselves:
-- they use the theme's font objects)
Theme.Register(function()
	for _, f in ipairs(skinned) do Restyle(f) end
	for _, b in ipairs(boxes) do StyleBox(b) end
	lengths.label, lengths.right = {}, {}       -- (text widths were measured in the old font)
	StyleMenuChrome()
	-- (the quest view: our list in Modern, Blizzard's own log otherwise)
	if menu then
		if OwnQuests() then
			local l = FindLog()
			if not menu:IsShown() and l and l:IsShown() then UI.QuestViewOnly() end
		elseif menu:IsShown() and state.kind == "quests" then
			menu:Hide()
		end
	end
	if UI.Layout then UI.Layout() end
	if menu then Refresh() end
	UpdateTabs()
end)

-- The clear button: left of the toolbar, a red X and "Clear FinalMap Routing", only while there's
-- something of ours on the map (UpdateClear shows and hides it).
local function BuildClear(map)
	local b = CreateFrame("Button", "FinalMapDeckClear", map)
	b:SetFrameStrata("DIALOG")
	b:SetFrameLevel(1)
	b:SetHeight(30)
	b:SetPoint("TOPRIGHT", bar, "TOPLEFT", -8, 0)
	Skin(b, "panel")
	b.icon = b:CreateTexture(nil, "OVERLAY")
	b.icon:SetTexture("Interface\\Buttons\\UI-StopButton")
	b.icon:SetSize(20, 20)
	b.icon:SetPoint("LEFT", 9, 0)
	b.label = b:CreateFontString(nil, "OVERLAY", "FinalMapDeckRow")
	b.label:SetPoint("LEFT", b.icon, "RIGHT", 7, 0)
	b.label:SetText("Clear FinalMap Routing")
	b.hl = b:CreateTexture(nil, "HIGHLIGHT")
	b.hl:SetAllPoints()
	b.hl:SetColorTexture(1, 0.3, 0.3, 0.15)
	b:SetWidth(math.ceil(b.label:GetStringWidth()) + 48)
	b:SetScript("OnClick", function() UI.ClearAll() end)
	b:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
		GameTooltip:AddLine("Clear FinalMap Routing", 1, 0.82, 0)
		if self.hint then GameTooltip:AddLine(self.hint, 0.7, 0.7, 0.7) end
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", GameTooltip_Hide)
	b:Hide()
	UI.clearOverlay = b
end


-- No top bar: Blizzard's zone breadcrumb and the filter arrow beside it are hidden, and the room above the map is
-- cut down to the window's title bar, so the map starts right under it. Blizzard showing them or sizing that room
-- again is undone. Only frames' visibility and size are touched (no fields written on Blizzard's frames).
local TITLE_H = 24           -- the room left above the map: the window's title bar
local function RemoveTopBar(map)
	local function Gone(f)
		if not f then return end
		local function Hide()
			if not (InCombatLockdown() and f:IsProtected()) then f:Hide() end
		end
		hooksecurefunc(f, "Show", Hide)
		hooksecurefunc(f, "SetShown", function(_, shown) if shown then Hide() end end)
		Hide()
	end
	-- the round map picture in the window's top-left corner: the frame in its no-portrait form (its corner art too),
	-- as the game does for the full-screen map; again whenever the game brings it back
	local function NoPortrait()
		local f = map.BorderFrame
		if not f then return end
		if type(_G.ButtonFrameTemplate_HidePortrait) == "function" then pcall(ButtonFrameTemplate_HidePortrait, f)
		elseif f.SetPortraitShown then pcall(f.SetPortraitShown, f, false) end
		local portrait = f.PortraitContainer or f.portrait or _G.WorldMapFramePortrait
		if portrait then portrait:Hide() end
	end
	for _, name in ipairs({ "Minimize", "Maximize", "SetDisplayState" }) do
		if map[name] then hooksecurefunc(map, name, NoPortrait) end
	end
	map:HookScript("OnShow", NoPortrait)
	NoPortrait()
	Gone(map.NavBar)
	-- Blizzard's map pin button (top-left of the map): found as WorldMap.lua finds it, by what it can do
	for _, f in ipairs(map.overlayFrames or {}) do
		if f.SetActive and f.ActiveTexture then Gone(f) end
	end
	-- the sidebar's show / hide button in the map's bottom-right corner (the toolbar opens it, its x closes it):
	-- Blizzard's, and FinalMap's copy of it for the full-screen map, which may be made after this
	Gone(map.SidePanelToggle)
	local maxToggle
	local function MaxToggle()
		if maxToggle or not mod.maxLogToggle then return end
		maxToggle = mod.maxLogToggle
		Gone(maxToggle)
	end
	map:HookScript("OnShow", function() MaxToggle() C_Timer.After(0, MaxToggle) end)
	MaxToggle()
	local border = map.BorderFrame
	Gone(border and border.InsetBorderTop)          -- (the line under the bar, where the window has one)

	-- (that room is a frame the map's canvas hangs under. The game sizes it by its anchors, a BOTTOMRIGHT point set
	-- again whenever the quest panel opens or closes, so SetHeight does nothing: that point is the one moved)
	local spacer = map.TitleCanvasSpacerFrame
	if spacer then
		local busy = false
		local function Shrink()
			if busy or (InCombatLockdown() and map:IsProtected()) then return end
			busy = true
			local anchored = false
			for i = 1, spacer:GetNumPoints() do
				local point, rel, relPoint, x, y = spacer:GetPoint(i)
				if point and point:find("^BOTTOM") and relPoint and relPoint:find("^TOP") then
					anchored = true
					if math.abs((y or 0) + TITLE_H) > 0.5 then spacer:SetPoint(point, rel, relPoint, x, -TITLE_H) end
				end
			end
			if not anchored and math.abs((spacer:GetHeight() or 0) - TITLE_H) > 0.5 then spacer:SetHeight(TITLE_H) end
			busy = false
		end
		hooksecurefunc(spacer, "SetPoint", Shrink)
		hooksecurefunc(spacer, "SetHeight", Shrink)
		hooksecurefunc(spacer, "SetSize", Shrink)
		map:HookScript("OnShow", Shrink)
		Shrink()
	end

	-- Blizzard's map filter button (the arrow in a box): the small button in the overlay's top-right corner. It has no
	-- name, so it's known by its place, once the map has laid itself out (looked for each time it opens, until found)
	local function Unseen()
		filterButton:SetAlpha(0)
		filterButton:EnableMouse(false)
	end
	local function Filter()
		local sc = map.ScrollContainer
		local right, top = sc and sc:GetRight(), sc and sc:GetTop()
		if filterButton then Unseen() return end
		if not (right and top) then return end
		for _, f in ipairs(map.overlayFrames or {}) do
			local r, t, w = f:GetRight(), f:GetTop(), f:GetWidth()
			if r and t and w and w >= 16 and w <= 40 and math.abs(r - right) <= 48 and math.abs(t - top) <= 48 then
				filterButton = f
				Unseen()
				return
			end
		end
	end
	map:HookScript("OnShow", function() C_Timer.After(0, Filter) C_Timer.After(0.2, Filter) end)
	if map:IsShown() then Filter() end
end

function UI.Init()
	if bar then return end
	local map = _G.WorldMapFrame
	if not map then
		Deck.Print("the world map frame wasn't found; FinalMap can't show its bar.")
		return
	end
	-- strip: what the sidebar's list and the search box hang from, over the map's title row (nothing of it is drawn)
	local nav = map.NavBar
	strip = CreateFrame("Frame", "FinalMapDeckStrip", map)
	strip:SetFrameStrata("HIGH")      -- (over the map; under the settings window, which is DIALOG)
	if nav and nav.GetObjectType then
		strip:SetAllPoints(nav)
	else
		strip:SetSize(MENU_W, BTN + 8)
		strip:SetPoint("TOP", map.ScrollContainer or map, "TOP", 0, -10)
	end
	bar = CreateFrame("Frame", "FinalMapDeckBar", map)
	bar:SetFrameStrata("DIALOG")      -- (over the map and what's on it)
	bar:SetFrameLevel(2)
	bar:EnableMouse(true)             -- (a click between the buttons doesn't reach the map)
	Skin(bar, "panel")
	PlaceBar()
	BuildSearch()
	BuildClear(map)
	RemoveTopBar(map)
	-- (a trail, a pin or a waypoint can change from many places: the clear button looks again a few times a second)
	local clearAcc = 0
	bar:SetScript("OnUpdate", function(_, elapsed)
		PlaceBar()
		for _, b in ipairs(buttons) do      -- (their menus open and close without telling us)
			if b.isOn and b.isOn() ~= b.lit then PaintButton(b, not b.lit) end
		end
		clearAcc = clearAcc + elapsed
		if clearAcc > 0.3 then clearAcc = 0 UpdateClear() end
	end)
	BuildMenu()
	StyleMenuChrome()
	UI.Layout()
	EnsureTabs()
	map:HookScript("OnShow", function() C_Timer.After(0, EnsureTabs) end)
	-- the map closing closes the menu (without flying anywhere)
	map:HookScript("OnHide", function()
		committed = true
		if menu:IsShown() then menu:Hide() end
		-- (what you're going to keeps its marker for when the map opens again; the list's own preview pins go)
		if Deck.Pin then
			if Deck.Route and Deck.Route.Active() then Deck.Pin.ClearAll() else Deck.Pin.Reset() end
		end
		if Deck.Route then Deck.Route.Pause() end   -- (the dots are drawn on the map; the target stays, for the arrow)
	end)
	map:HookScript("OnShow", function() if Deck.Route then Deck.Route.Resume() end end)
	-- A list still counted as shown from before, with no quest panel to be in, floats over the map as it opens: closed.
	-- Looked at again after the opening, as the game shuts its panel partway through it. (One opened on purpose along
	-- with the map has the panel open with it)
	local function NoStrayList()
		local log = FindLog()
		if menu:IsShown() and not (log and log:IsVisible()) then
			committed = true
			menu:Hide()
		end
	end
	-- "Always open with search": the sidebar on its search at each opening. Looked at once the opening is over: the
	-- quest panel up by then means the quest log was asked for (its key, a quest clicked in the tracker), and it's left
	local function SearchOnOpen()
		if not (mod.db.openSearch and map:IsShown()) or InCombatLockdown() then return end
		if mod.PadViewOn and mod.PadViewOn() then return end
		local log = FindLog()
		if menu:IsShown() or (log and log:IsVisible()) then return end
		UI.ShowSearch()
	end
	map:HookScript("OnShow", function()
		if menu:IsShown() then committed = true menu:Hide() end      -- (before it's drawn: nothing has asked for one yet)
		C_Timer.After(0, SearchOnOpen)
		C_Timer.After(0, NoStrayList)
		C_Timer.After(0.1, NoStrayList)
	end)
	-- ... and once the closing is over, whatever put one up during it: gone before the next opening, not flashed at it
	map:HookScript("OnHide", function()
		C_Timer.After(0, function()
			if not map:IsShown() and menu:IsShown() then committed = true menu:Hide() end
		end)
	end)
end
