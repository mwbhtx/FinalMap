--------------------------------------------------------------------------------
-- Route: the way to a place, drawn as a solid line on the world map AND the minimap.
-- The way comes from Deck/Planner.lua: the fastest mix of walking, flights between flight masters you've
-- learned, and boats / zeppelins; each kind is its own colour (/fmdeck color, below). It's planned again every
-- few seconds as you move (and as a person you follow moves).
-- Walks are worked out over the client's terrain (Planner.Refine: round mountains, cliffs and lakes); where there's
-- none (a city, another continent) they stay straight.
--------------------------------------------------------------------------------

local _, ns = ...
local Deck = ns.Deck
local Data = Deck.Data
local S = ns.MapStitch
local mod = ns:GetModule("worldmap")

local Route = {}
Deck.Route = Route

local STEP = 1 / 30
local planDirty = true    -- the plan's lines on the world map need laying again
local REPLAN = 3            -- seconds between plans

-- the colours of each way of travelling (the settings may change them)
Route.DEFAULT_COLORS = {
	walk   = { 1, 0.82, 0.2 },
	flight = { 0.45, 0.8, 1 },
	ship   = { 0.5, 1, 0.6 },
}

function Route.Color(mode)
	local c = Deck.db and Deck.db.routeColors and Deck.db.routeColors[mode]
	if type(c) == "table" and #c >= 3 then return c[1], c[2], c[3] end
	local d = Route.DEFAULT_COLORS[mode] or Route.DEFAULT_COLORS.walk
	return d[1], d[2], d[3]
end

-- "ff8800" / "#ff8800" -> r, g, b
function Route.ParseHex(s)
	s = tostring(s or ""):gsub("^#", "")
	if #s ~= 6 or s:find("%X") then return end
	return tonumber(s:sub(1, 2), 16) / 255, tonumber(s:sub(3, 4), 16) / 255, tonumber(s:sub(5, 6), 16) / 255
end

function Route.SetColor(mode, r, g, b)
	if not Route.DEFAULT_COLORS[mode] then return false end
	Deck.db.routeColors = Deck.db.routeColors or {}
	if r then Deck.db.routeColors[mode] = { r, g, b } else Deck.db.routeColors[mode] = nil end
	planDirty = true
	return true
end

local set
local target                -- function() -> u, v
local plan                  -- the current plan (Planner.Plan)
local pts                   -- its points, flat: { u, v, cont, mode (of the way in) }
local planAt = -100
local acc = 0
local mapAt = 0
local ClearMap
local mapShown = true

--------------------------------------------------------------------------------
-- The plan as a line of points
--------------------------------------------------------------------------------

local function Flatten(p)
	local out = {}
	for _, leg in ipairs(p.legs) do
		for i, q in ipairs(leg.pts) do
			out[#out + 1] = { q[1], q[2], q[3], leg.mode }
		end
	end
	if out[1] then out[1].live = true end     -- (the first point is you: moved to where you are every frame)
	return out
end

-- the plan told once, in the chat, when its walks are worked out
local function Announce(p)
	if Route.told then return end
	Route.told = true
	Route.Describe(p)
	if (Deck.Planner.knownCount or 0) == 0 then
		Deck.Print("FinalMap doesn't know which flight paths you've learned yet, so this route doesn't use any. Talk to any flight master and open its map once; it records them, and routes will start using flights.")
	end
end

local function Replan()
	-- (a straight line asked for, Route.Line: no planning, you to the place. The far end has its continent, so
	-- the minimap doesn't draw a line to a place across the sea)
	if Route.straight then
		planAt = GetTime()
		local tu, tv = target()
		local pu, pv = Data.PlayerWorld()
		plan, Route.plan = nil, nil
		pts = tu and pu and { { pu, pv, nil, "walk", live = true }, { tu, tv, Data.ContinentAt(tu, tv), "walk" } } or nil
		planDirty = true
		return
	end
	-- (a terrain search for the last plan still running: it's let finish, not started over every few seconds)
	if Deck.Planner.Busy() then planAt = GetTime() return end
	planAt = GetTime()
	local tu, tv = target()
	if not tu then plan, pts = nil, nil return end
	local ok, p, why = pcall(Deck.Planner.Plan, tu, tv, Route.label)
	Route.lastWhy = ok and (p and "planned" or why or "no plan (nothing returned)") or ("error: " .. tostring(p))
	if not ok then p = nil end
	if ok and p and #p.legs > 0 then
		-- (walks over the terrain: at once when they're known from before, else straight until the search ends)
		local okR, now = pcall(Deck.Planner.Refine, p, function(done)
			if plan == done then
				pts = Flatten(done)
				planDirty = true
				Announce(done)
			end
		end)
		if not okR then geterrorhandler()(now) now = true end
		plan = p
		pts = Flatten(p)
		if now then Announce(p) end
	else
		-- (no plan: a straight line from you, as before)
		local pu, pv = Data.PlayerWorld()
		plan = nil
		pts = pu and { { pu, pv, nil, "walk", live = true }, { tu, tv, nil, "walk" } } or nil
	end
	Route.plan = plan
	planDirty = true
end

--------------------------------------------------------------------------------
-- The world map's line: solid, one colour for each way of travelling. The plan's own segments are laid once per plan
-- (the map's own lines, anchored in the world, so they zoom with it); the first segment, from you to the plan's
-- next point, is laid again every frame as you move.
--------------------------------------------------------------------------------

local WIDTH = 3
local planSet, liveSet

local function Sets()
	planSet = planSet or S.PinSet("deck_route", 1, 6)
	liveSet = liveSet or S.PinSet("deck_route_live", 1, 6)
end

local function Width()
	local w = Deck.db and tonumber(Deck.db.routeWidth)
	return (w and w >= 1 and w <= 10) and w or WIDTH
end

function ClearMap()
	if planSet then S.ClearPinSet(planSet) end
	if liveSet then S.ClearPinSet(liveSet) end
	planDirty = true
end

local function DrawMap()
	if not pts or #pts < 2 then return ClearMap() end
	Sets()
	local w = Width()
	if planDirty then
		planDirty = false
		S.ClearPinSet(planSet)
		for i = 3, #pts do
			local a, c = pts[i - 1], pts[i]
			local r, g, b = Route.Color(c[4])
			S.AddLine(planSet, a[1], a[2], c[1], c[2], w, r, g, b, 0.95)
		end
		-- (a straight line's far end marked with what's there: its own marker, which stays as the sidebar changes)
		if Route.straight then
			local e = pts[#pts]
			local p = S.AddPin(planSet, e[1], e[2], { texture = Route.icon or "Interface\\Minimap\\ObjectIcons", coords = Route.coords, size = 20 })
			p:EnableMouse(false)
		end
	end
	S.ClearPinSet(liveSet)
	local a, c = pts[1], pts[2]
	local r, g, b = Route.Color(c[4])
	S.AddLine(liveSet, a[1], a[2], c[1], c[2], w, r, g, b, 0.95)
end

--------------------------------------------------------------------------------
-- The minimap's line: on the minimap's own frame, from your position and the minimap's zoom (the sizes the game's
-- minimap uses: a diameter in yards for each zoom, indoors and out). A segment is cut where it leaves the circle.
--------------------------------------------------------------------------------

local OUTDOOR = { [0] = 466.67, 400, 333.33, 266.67, 200, 133.33 }
local INDOOR = { [0] = 300, 240, 180, 120, 80, 50 }

local mini, minilines = nil, {}

local function MiniLine(i)
	local l = minilines[i]
	if not l then
		if not mini then
			mini = CreateFrame("Frame", "FinalMapDeckMinimapTrail", Minimap)
			mini:SetAllPoints(Minimap)
			mini:SetFrameLevel(Minimap:GetFrameLevel() + 3)
		end
		l = mini:CreateLine(nil, "OVERLAY")
		l:SetColorTexture(1, 1, 1, 1)
		minilines[i] = l
	end
	return l
end

-- a straight line's gold arrow on the minimap: at its edge, pointing the way, while the place is off it; a gold dot on
-- the place once it's on it
local miniArrow, miniDot

local function HideMini(from)
	for k = from, #minilines do minilines[k]:Hide() end
	if from == 1 then
		if miniArrow then miniArrow:Hide() end
		if miniDot then miniDot:Hide() end
	end
end

-- x, y: the place from the minimap's middle, px; R: the circle's radius
local function MiniMark(x, y, R)
	if not x then
		if miniArrow then miniArrow:Hide() miniDot:Hide() end
		return
	end
	if not miniArrow then
		MiniLine(1):Hide()                             -- (the frame they're on, made with the first line)
		miniArrow = mini:CreateTexture(nil, "OVERLAY", nil, 2)
		miniArrow:SetTexture("Interface\\Minimap\\MiniMap-QuestArrow")
		miniArrow:SetSize(32, 32)
		miniDot = mini:CreateTexture(nil, "OVERLAY", nil, 2)
		miniDot:SetTexture((ns.Media and ns.Media.path or "") .. "Textures\\Disc.tga")
		miniDot:SetVertexColor(1, 0.82, 0.2)
		miniDot:SetSize(10, 10)
	end
	local d, edge = math.sqrt(x * x + y * y), R - 10
	local far = d > edge
	miniArrow:SetShown(far)
	miniDot:SetShown(not far)
	if far then
		miniArrow:ClearAllPoints()
		miniArrow:SetPoint("CENTER", Minimap, "CENTER", x / d * edge, y / d * edge)
		miniArrow:SetRotation(-math.atan2(x, y))
	else
		miniDot:ClearAllPoints()
		miniDot:SetPoint("CENTER", Minimap, "CENTER", x, y)
	end
end

-- the part of the segment (x0, y0) -> (x1, y1) inside the circle of radius R at the origin: two fractions (nil: none)
local function ClipCircle(x0, y0, x1, y1, R)
	local dx, dy = x1 - x0, y1 - y0
	local A = dx * dx + dy * dy
	if A == 0 then return end
	local B = 2 * (x0 * dx + y0 * dy)
	local C = x0 * x0 + y0 * y0 - R * R
	local disc = B * B - 4 * A * C
	if disc < 0 then return end
	local s = math.sqrt(disc)
	local t0, t1 = (-B - s) / (2 * A), (-B + s) / (2 * A)
	if t1 < 0 or t0 > 1 then return end
	return math.max(0, t0), math.min(1, t1)
end

local function DrawMini()
	if Deck.db and Deck.db.minimapTrail == false then return HideMini(1) end
	if not pts or #pts < 2 or not Minimap or not Minimap:IsVisible() then return HideMini(1) end
	local _, _, pmap, px, py = Data.PlayerWorld()
	if not pmap then return HideMini(1) end
	local ok, cont, pos = pcall(C_Map.GetWorldPosFromMapPos, pmap, CreateVector2D(px, py))
	if not ok or not cont or not pos then return HideMini(1) end
	local pwx, pwy = pos:GetXY()
	local zoom = Minimap:GetZoom() or 0
	local sizes = (IsIndoors and IsIndoors()) and INDOOR or OUTDOOR
	local diam = sizes[zoom] or 266.67
	local ppy = Minimap:GetWidth() / diam                        -- px a yard
	local R = Minimap:GetWidth() / 2 - 3
	local rotate = GetCVar and GetCVar("rotateMinimap") == "1"
	local facing = rotate and GetPlayerFacing and GetPlayerFacing() or 0
	if type(facing) ~= "number" or (issecretvalue and issecretvalue(facing)) then facing = 0 end
	local cf, sf = math.cos(facing), math.sin(facing)

	-- the first point is you, where you are this frame (the plan's was where you were when it was made)
	if pts[1].live then pts[1].wx, pts[1].wy = pwx, pwy end
	local sx, sy = {}, {}
	for i = 1, #pts do
		local p = pts[i]
		if p[3] == cont or p[3] == nil then
			if not p.wx then p.wx, p.wy = S.ToYards(p[3] or cont, p[1], p[2]) end
			if p.wx then
				local dx, dy = (pwy - p.wy) * ppy, (p.wx - pwx) * ppy      -- east, north
				sx[i], sy[i] = dx * cf + dy * sf, -dx * sf + dy * cf
			end
		end
	end
	local w, n = Width(), 0
	for i = 2, #pts do
		if sx[i - 1] and sx[i] and n < 400 then
			local t0, t1 = ClipCircle(sx[i - 1], sy[i - 1], sx[i], sy[i], R)
			if t0 then
				local x0, y0, x1, y1 = sx[i - 1], sy[i - 1], sx[i], sy[i]
				n = n + 1
				local l = MiniLine(n)
				l:SetThickness(w)
				l:SetVertexColor(Route.Color(pts[i][4]))
				l:SetAlpha(0.95)
				l:ClearAllPoints()
				l:SetStartPoint("CENTER", Minimap, x0 + (x1 - x0) * t0, y0 + (y1 - y0) * t0)
				l:SetEndPoint("CENTER", Minimap, x0 + (x1 - x0) * t1, y0 + (y1 - y0) * t1)
				l:Show()
			end
		end
	end
	HideMini(n + 1)
	if Route.straight then MiniMark(sx[#pts], sy[#pts], R) elseif miniArrow then miniArrow:Hide() miniDot:Hide() end
end

--------------------------------------------------------------------------------
-- Driver
--------------------------------------------------------------------------------

local function Update()
	if not target or not (S.IsBuilt and S.IsBuilt()) then return end
	local now = GetTime()
	if now - planAt > REPLAN then Replan() end
	if pts and pts[1] and pts[1].live then
		local lu, lv = Data.PlayerWorld()
		if lu then pts[1][1], pts[1][2] = lu, lv end
	end
	if mapShown and now - mapAt >= STEP then
		mapAt = now
		DrawMap()
	elseif not mapShown then
		ClearMap()
	end
	DrawMini()
end

local driver = CreateFrame("Frame")
driver:Hide()
driver:SetScript("OnUpdate", function(_, elapsed)
	-- (every frame: the minimap's line has to move with you; the world map's first segment is laid 30 times a second)
	local ok, err = pcall(Update)
	if not ok then
		driver:Hide()
		geterrorhandler()(err)
	end
end)

-- a route to wherever getUV() says: a function returning the target's world place (u, v), read as it moves.
-- `owner` says whose it is (so the same click again can turn it off); `name` is what the arrow calls it
function Route.Describe(p)
	local parts = {}
	for i, leg in ipairs(p.legs) do
		if not (leg.mode == "walk" and leg.seconds < 2 and #p.legs > 1 and i < #p.legs) then
			parts[#parts + 1] = ("%d. %s (%d:%02d)"):format(#parts + 1, leg.text, math.floor(leg.seconds / 60), math.floor(leg.seconds % 60))
		end
	end
	Deck.Print("route: " .. table.concat(parts, "  >  "))
end

function Route.Track(getUV, owner, name)
	Route.straight, Route.icon, Route.coords = nil, nil, nil
	ClearMap()
	Route.told = false
	target = getUV
	Route.owner = owner
	Route.label = name
	Deck.Planner.Cancel()
	plan, pts, planAt, acc = nil, nil, -100, STEP
	Route.plan = nil
	driver:Show()
end

-- a route to a fixed place
function Route.To(u, v, owner, name)
	Route.Track(function() return u, v end, owner, name)
end

-- a straight line from you to a place, with no way planned: it stays, on both maps, until it's taken off
function Route.Line(u, v, owner, name, icon, coords)
	Route.To(u, v, owner, name)
	Route.straight, Route.icon, Route.coords = true, icon, coords
end

-- what a change of view takes off: a planned route, not a straight line
function Route.ClearPlanned()
	if not Route.straight then Route.Clear() end
end

function Route.Clear()
	Route.straight, Route.icon, Route.coords = nil, nil, nil
	Deck.Planner.Cancel()
	target = nil
	plan, pts = nil, nil
	Route.plan = nil
	Route.owner = nil
	Route.label = nil
	driver:Hide()
	ClearMap()
	HideMini(1)
end

-- The map closing: the world map's line goes (it's drawn on it); the minimap's stay, and the target, for the arrow
function Route.Pause()
	mapShown = false
	ClearMap()
end

function Route.Resume()
	mapShown = true
end

function Route.Active() return target ~= nil end

-- where the target is now: u, v on the stitched world (nil: none)
function Route.Target()
	if target then return target() end
end

-- the place to point at now: a little way on along the way, past the bends the terrain makes (u, v; nil: no plan)
function Route.Heading()
	if not (pts and pts[1] and pts[2]) then return end
	local pwx, pwy
	local _, _, pmap, px, py = Data.PlayerWorld()
	if pmap then
		local ok, cont, pos = pcall(C_Map.GetWorldPosFromMapPos, pmap, CreateVector2D(px, py))
		if ok and cont and pos then pwx, pwy = pos:GetXY() end
	end
	local mode = pts[2][4]
	for i = 2, #pts do
		local p = pts[i]
		if p[4] ~= mode then return pts[i - 1][1], pts[i - 1][2] end
		if pwx and p[3] then
			if not p.wx then p.wx, p.wy = S.ToYards(p[3], p[1], p[2]) end
			if p.wx and (p.wx - pwx) ^ 2 + (p.wy - pwy) ^ 2 >= 30 ^ 2 then return p[1], p[2] end
		end
	end
	return pts[#pts][1], pts[#pts][2]
end

-- the next place to head for (the end of the plan's first leg: a flight master, a dock, or the target itself) and
-- what to do there; nil when there's no plan (then the target is the place)
function Route.Next()
	local p = plan
	if not (p and p.legs and p.legs[1]) then return end
	-- (a leg of no length, you already at the flight master: the one after it)
	local k = 1
	if p.legs[1].mode == "walk" and p.legs[1].seconds < 2 and p.legs[2] then k = 2 end
	local leg = p.legs[k]
	local last = leg.pts[#leg.pts]
	return last[1], last[2], leg.text, leg.mode
end
