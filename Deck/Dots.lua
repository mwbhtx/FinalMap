--------------------------------------------------------------------------------
-- Dots: where each unfinished objective's creatures and objects spawn (QuestieDB, through
-- QuestLog.ObjectiveSpots), as small dots on the world map and on the minimap, a colour for each
-- quest. Each map has its own setting. While the world map's are on, a quest that has dots has no
-- blue area there (Map/Quests.lua asks mod.DotsCover).
--
-- Spots are kept as the game's own map places (uiMapID, x, y) and world yards, so the minimap's
-- dots don't need the stitched map, which isn't built until the world map is first opened.
--------------------------------------------------------------------------------

local _, ns = ...
local Deck = ns.Deck
local S = ns.MapStitch
local mod = ns:GetModule("worldmap")
local QL = Deck.QuestLog

mod.defaults.dotsMap = false         -- objective dots on the world map
mod.defaults.dotsMinimap = false     -- ... and on the minimap
mod.defaults.dotsFocused = false     -- only the focused quest's (off: every quest in the log)
mod.defaults.dotScale = 1

local DISC = ns.Media.path .. "Textures\\Disc.tga"
local MAP_SIZE, MINI_SIZE = 8, 6     -- px, times the dot size
local MIN_ZOOM = 3                   -- the world map's dots from this zoom in (further out they're only noise)
local APART = 20                     -- yards: one quest's spawns closer together than this are one dot
local PER_OBJECTIVE, IN_ALL = 150, 1500
local MINI_MAX = 300                 -- dots on the minimap at once
local MINI_EVERY = 0.05              -- seconds
-- (the minimap's diameter in yards at each zoom, as Route.lua's)
local OUTDOOR = { [0] = 466.67, 400, 333.33, 266.67, 200, 133.33 }
local INDOOR = { [0] = 300, 240, 180, 120, 80, 50 }

local COLOURS = {
	{ 0.25, 0.85, 1.00 }, { 1.00, 0.45, 0.85 }, { 1.00, 0.55, 0.15 }, { 0.55, 1.00, 0.35 },
	{ 0.70, 0.55, 1.00 }, { 1.00, 0.30, 0.30 }, { 1.00, 0.95, 0.35 }, { 0.30, 1.00, 0.75 },
}
local colourOf, colourNext = {}, 0

local dots = {}              -- { quest, idx, title, name, map, x, y, cont, wx, wy, colour }, one quest's together
local covered = {}           -- quest id -> it has dots
local lit                    -- the quest pointed at (or whose page is open)
local signature
local set                    -- the world map's pins
local setUp = false          -- ... are up now
local stale = false          -- ... and are of how things were (changed with the map closed)

local function On() return mod.db and (mod.db.dotsMap or mod.db.dotsMinimap) end
-- (the map's own Quest Objectives filter turns these off too)
local function Wanted() return not (GetCVarBool and not GetCVarBool("questPOI")) end

local function Focused()
	if C_SuperTrack and C_SuperTrack.GetSuperTrackedQuestID then
		local id = C_SuperTrack.GetSuperTrackedQuestID()
		if id and id ~= 0 then return id end
	end
end

local function Yards(mapID, x, y)
	local ok, cont, pos = pcall(C_Map.GetWorldPosFromMapPos, mapID, CreateVector2D(x, y))
	if not ok or not cont or not pos then return end
	local wx, wy = pos:GetXY()
	return cont, wx, wy
end

-- the quests that get dots now, with their unfinished objectives
local function Quests()
	local out = {}
	if not (On() and Wanted()) then return out end
	local only = mod.db.dotsFocused
	local focused = only and Focused() or nil
	for _, group in ipairs(QL.Read()) do
		for _, q in ipairs(group.quests) do
			if q.id and not q.complete and (not only or q.id == focused or q.id == lit) then
				local open = {}
				for _, o in ipairs(QL.Objectives(q)) do
					if not o.finished then open[#open + 1] = o end
				end
				if #open > 0 then out[#out + 1] = { q = q, open = open } end
			end
		end
	end
	return out
end

local function Collect(quests)
	wipe(dots)
	wipe(covered)
	for _, entry in ipairs(quests) do
		local q, taken = entry.q, {}
		if not colourOf[q.id] then
			colourNext = colourNext + 1
			colourOf[q.id] = COLOURS[(colourNext - 1) % #COLOURS + 1]
		end
		for _, o in ipairs(entry.open) do
			local n = 0
			for _, spot in ipairs(QL.ObjectiveSpots(q, o) or {}) do
				if n >= PER_OBJECTIVE or #dots >= IN_ALL then break end
				local cont, wx, wy = Yards(spot.map, spot.x, spot.y)
				if cont then
					local key = cont .. ":" .. math.floor(wx / APART) .. ":" .. math.floor(wy / APART)
					if not taken[key] then
						taken[key] = true
						n = n + 1
						covered[q.id] = true
						dots[#dots + 1] = { quest = q.id, idx = o.idx, title = q.title, name = spot.name,
							map = spot.map, x = spot.x, y = spot.y, cont = cont, wx = wx, wy = wy, colour = colourOf[q.id] }
					end
				end
			end
		end
	end
end

--------------------------------------------------------------------------------
-- The world map
--------------------------------------------------------------------------------

local function Tip(pin)
	local d = pin.data
	if not d then return end
	GameTooltip:SetOwner(pin, "ANCHOR_RIGHT")
	GameTooltip:SetText(d.title or "?", d.colour[1], d.colour[2], d.colour[3])
	-- (read now: the count moves on)
	for _, o in ipairs(QL.Objectives({ id = d.quest })) do
		if o.idx == d.idx then GameTooltip:AddLine(o.text, 1, 1, 1, true) break end
	end
	if d.name then GameTooltip:AddLine(d.name, 0.7, 0.7, 0.7) end
	GameTooltip:Show()
end

-- a dot's look: its quest's colour on a dark edge; the pointed-at or focused quest's bigger, the rest faded while
-- one is pointed at
local function Style(pin)
	local d = pin.data
	local strong = d.quest == lit or d.quest == Focused()
	local size = MAP_SIZE * (strong and 1.35 or 1)
	pin:SetSize(size, size)
	pin:SetAlpha((lit and d.quest ~= lit and covered[lit]) and 0.25 or 1)
end

local function ClearMap()
	if set and setUp then S.ClearPinSet(set) end
	setUp = false
end

local function DrawMap()
	stale = true
	local map = _G.WorldMapFrame
	if not (map and map:IsShown() and S.IsBuilt and S.IsBuilt()) then return end
	if not set then set = S.PinSet("questdots", MIN_ZOOM, 3) end      -- (under the quests' own icons)
	ClearMap()
	local on = mod.db.dotsMap and mod.IsStitched() and Wanted()
	S.SetPinSetOn(set, on and true or false)
	if not on then return end
	set.scale = mod.db.dotScale or 1
	for _, d in ipairs(dots) do
		local u, v = mod.ToWorld(d.map, d.x, d.y)
		if u then
			local pin = S.AddPin(set, u, v, { texture = DISC, size = MAP_SIZE, color = d.colour }, d)
			pin.Highlight:Hide()
			if not pin.fmEdge then
				pin.fmEdge = pin:CreateTexture(nil, "BACKGROUND")
				pin.fmEdge:SetPoint("TOPLEFT", -1.5, 1.5)
				pin.fmEdge:SetPoint("BOTTOMRIGHT", 1.5, -1.5)
				pin.fmEdge:SetTexture(DISC)
				pin.fmEdge:SetVertexColor(0, 0, 0, 0.85)
			end
			Style(pin)
			pin:SetScript("OnEnter", Tip)
			pin:SetScript("OnLeave", GameTooltip_Hide)
		end
	end
	setUp, stale = true, false
end

-- as the map opens or changes: shown or hidden for the map it's on, and only drawn again if they have to be (the map
-- changes under you as you pan from zone to zone)
local function SyncMap()
	local map = _G.WorldMapFrame
	if not (map and map:IsShown() and S.IsBuilt and S.IsBuilt()) then return end
	if stale or not setUp then return DrawMap() end
	S.SetPinSetOn(set, mod.db.dotsMap and mod.IsStitched() and Wanted() and true or false)
end
mod.SyncDots = SyncMap

--------------------------------------------------------------------------------
-- The minimap
--------------------------------------------------------------------------------

local mini, miniPool = nil, {}

local function MiniDot(i)
	local dot = miniPool[i]
	if not dot then
		local edge = mini:CreateTexture(nil, "ARTWORK")
		edge:SetTexture(DISC)
		edge:SetVertexColor(0, 0, 0, 0.85)
		local fill = mini:CreateTexture(nil, "OVERLAY")
		fill:SetTexture(DISC)
		fill:SetPoint("CENTER", edge)
		dot = { edge = edge, fill = fill }
		miniPool[i] = dot
	end
	return dot
end

local function HideMini(from)
	for i = from, #miniPool do
		miniPool[i].edge:Hide()
		miniPool[i].fill:Hide()
	end
end

local function Secret(v) return issecretvalue and issecretvalue(v) end

local function DrawMini()
	if not (mod.db and mod.db.dotsMinimap) or #dots == 0 or not (Minimap and Minimap:IsVisible()) then return HideMini(1) end
	local map = C_Map.GetBestMapForUnit("player")
	if not map or Secret(map) then return HideMini(1) end
	local pos = C_Map.GetPlayerMapPosition(map, "player")
	if not pos then return HideMini(1) end
	local x, y = pos:GetXY()
	if not x or Secret(x) or Secret(y) then return HideMini(1) end
	local cont, px, py = Yards(map, x, y)
	if not cont then return HideMini(1) end

	if not mini then
		mini = CreateFrame("Frame", nil, Minimap)
		mini:SetAllPoints(Minimap)
		mini:SetFrameLevel(Minimap:GetFrameLevel() + 2)       -- (under the route's line)
	end
	local sizes = (IsIndoors and IsIndoors()) and INDOOR or OUTDOOR
	local ppy = Minimap:GetWidth() / (sizes[Minimap:GetZoom() or 0] or 266.67)
	local radius = Minimap:GetWidth() / 2 - 5
	local facing = GetCVar and GetCVar("rotateMinimap") == "1" and GetPlayerFacing and GetPlayerFacing() or 0
	if type(facing) ~= "number" or Secret(facing) then facing = 0 end
	local cf, sf = math.cos(facing), math.sin(facing)
	local size = MINI_SIZE * (mod.db.dotScale or 1)

	local n = 0
	for _, d in ipairs(dots) do
		if d.cont == cont then
			local east, north = (py - d.wy) * ppy, (d.wx - px) * ppy
			local sx, sy = east * cf + north * sf, -east * sf + north * cf
			if sx * sx + sy * sy <= radius * radius then
				n = n + 1
				local dot = MiniDot(n)
				dot.edge:SetSize(size + 2, size + 2)
				dot.fill:SetSize(size, size)
				dot.fill:SetVertexColor(d.colour[1], d.colour[2], d.colour[3])
				dot.edge:ClearAllPoints()
				dot.edge:SetPoint("CENTER", Minimap, "CENTER", sx, sy)
				dot.edge:Show()
				dot.fill:Show()
				if n >= MINI_MAX then break end
			end
		end
	end
	HideMini(n + 1)
end

local ticker, since = CreateFrame("Frame"), 0
ticker:Hide()
ticker:SetScript("OnUpdate", function(self, elapsed)
	since = since + elapsed
	if since < MINI_EVERY then return end
	since = 0
	local ok, err = pcall(DrawMini)
	if not ok then
		self:Hide()
		geterrorhandler()(err)
	end
end)

--------------------------------------------------------------------------------
-- Keeping them up to date
--------------------------------------------------------------------------------

-- (the quest log changes often: nothing is redrawn unless what the dots are of has changed)
local function Update(force)
	if not mod.db or not Deck.QDB() then return end
	local quests = Quests()
	local parts = { tostring(mod.db.dotsMap), tostring(mod.db.dotsMinimap), tostring(Focused()), tostring(Wanted()) }
	for _, entry in ipairs(quests) do
		parts[#parts + 1] = entry.q.id
		for _, o in ipairs(entry.open) do parts[#parts + 1] = "." .. (o.idx or 0) .. (o.text or ""):gsub("%d+", "") end
	end
	local now = table.concat(parts, " ")
	if now == signature and not force then return end
	signature = now
	Collect(quests)
	DrawMap()
	ticker:SetShown(mod.db.dotsMinimap and #dots > 0)
	if not ticker:IsShown() then HideMini(1) end
	if mod.RefreshQuestAreas then mod.RefreshQuestAreas() end      -- (which quests have a blue area follows)
end

local waiting = false
local function Soon()
	if waiting then return end
	waiting = true
	C_Timer.After(0.5, function()
		waiting = false
		Update()
	end)
end

-- a setting changed
function mod.RefreshDots() Update(true) end

-- does this quest have dots on the world map (so no blue area there)?
function mod.DotsCover(id)
	return id ~= nil and mod.db.dotsMap and covered[id] and true or false
end

-- the quest pointed at, or whose page is open (Map/Quests.lua)
function mod.DotsHighlight(id)
	if id == lit then return end
	lit = id
	if not On() then return end
	if mod.db.dotsFocused then
		Update()                                       -- (the pointed-at quest's dots show too)
	elseif set and setUp then
		for _, pin in ipairs(set.pins) do Style(pin) end
	end
end

local events = CreateFrame("Frame")
local hooked = false
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "QUEST_LOG_UPDATE", "QUEST_ACCEPTED", "QUEST_REMOVED", "SUPER_TRACKING_CHANGED", "CVAR_UPDATE" }) do
	pcall(events.RegisterEvent, events, e)
end
events:SetScript("OnEvent", function(_, event, name)
	if event == "CVAR_UPDATE" and name ~= "questPOI" then return end
	local map = _G.WorldMapFrame
	if map and not hooked then
		hooked = true
		-- (the map's pins can only be placed once it's up and stitched)
		local function Later() C_Timer.After(0.1, SyncMap) end
		map:HookScript("OnShow", Later)
		hooksecurefunc(map, "OnMapChanged", Later)
	end
	Soon()
end)
