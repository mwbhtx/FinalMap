--------------------------------------------------------------------------------
-- Planner: the fastest way from where you are to a place, over a small graph of how to travel:
--   walk     straight between two places on the same continent (the speed is yours to set)
--   flight   from a flight master you've LEARNED to another you've learned, along the game's real flight network
--            (a flight master you haven't learned is never used: not to fly from, not to fly to, not to walk to)
--   ship     a boat or zeppelin between its two ports, for your faction (the only way between the continents)
-- Every place is a node (you, the target, each usable flight master, each usable port); the edges are the three
-- ways above, each with a time in seconds; the cheapest way through them is found by Dijkstra's search (the graph
-- is about a hundred nodes, so the plain version is fast). The answer is a list of legs, each with the points it
-- goes through (for drawing), its mode and its time.
--
-- The plan is made with walks as straight lines (a little padded), which is quick enough for the whole graph. Each
-- walking leg of the chosen plan is then worked out again over the client's terrain (Deck/Terrain.lua: a grid of
-- walkable cells, searched by A*, from the Lodestar addon, MIT), so the line goes round mountains, cliffs and lakes
-- instead of through them (Planner.Refine), and, between zones, through the openings from one to the next
-- (Deck/Zones.lua) -- a leg that can't be walked on the terrain at all still leaves the zone you're in and crosses
-- the ones between. Where there's no terrain for a place (cities, other continents) the
-- leg stays a straight line.
--------------------------------------------------------------------------------

local _, ns = ...
local Deck = ns.Deck
local Data = Deck.Data
local S = ns.MapStitch
local mod = ns:GetModule("worldmap")

local Planner = {}
Deck.Planner = Planner

local TAXI_OVERHEAD = 20        -- seconds: finding the flight master, taking off
local SHIP_WAIT = 45            -- seconds waiting at a dock, on average
local SHIP_SPEED = 14           -- yards a second, a boat or zeppelin's way
local DETOUR = 1.25             -- a walk's straight line, padded when choosing between plans (the real path bends)
local NEUTRAL = { ["Booty Bay - Ratchet"] = true, ["Steamwheedle Port - Powderfuse Port"] = true }

-- yards a second on foot (or mounted): /fmdeck speed sets it; otherwise a mount's pace from level 40
function Planner.WalkSpeed()
	local s = Deck.db and tonumber(Deck.db.walkSpeed)
	if s and s > 0 then return s end
	return (UnitLevel("player") or 1) >= 40 and 11 or 7
end

local function Short(name)
	return (name or ""):match("^[^,]+") or name or "?"
end

-- a boat or zeppelin is for your faction (zeppelins: the Horde's; two goblin routes: everyone's; boats: the Alliance's)
local function SailUsable(sail)
	local faction = UnitFactionGroup("player")
	if NEUTRAL[sail[2]] then return true end
	if sail[1] == "zeppelin" then return faction == "Horde" end
	return faction == "Alliance"
end

--------------------------------------------------------------------------------
-- Flights between learned flight masters (the cheapest way through the whole network, learned or not between them:
-- a flight passes through stops without landing)
--------------------------------------------------------------------------------

local flightCache, flightSig = {}, nil

local function FlightFrom(net, id)
	local c = flightCache[id]
	if c then return c end
	local dist, prev, via, done = { [id] = 0 }, {}, {}, {}
	while true do
		local best, bd
		for n, d in pairs(dist) do
			if not done[n] and (not bd or d < bd) then best, bd = n, d end
		end
		if not best then break end
		done[best] = true
		for _, e in ipairs(net.edges[best] or {}) do
			local nxt, path = e[1], e[2]
			if net.usable(nxt) then
				local nd = bd + (net.legTime(path))
				if not dist[nxt] or nd < dist[nxt] then dist[nxt], prev[nxt], via[nxt] = nd, best, path end
			end
		end
	end
	c = { dist = dist, prev = prev, via = via }
	flightCache[id] = c
	return c
end

-- the points of the flight from `a` to `b` (node ids) on the stitched world, and its time
local function FlightLeg(net, a, b)
	local c = FlightFrom(net, a)
	if not c.dist[b] then return end
	c.legs = c.legs or {}
	if c.legs[b] then return c.legs[b][1], c.legs[b][2] end
	local legs, id = {}, b
	while id ~= a do
		table.insert(legs, 1, c.via[id])
		id = c.prev[id]
	end
	local cont = net.nodes[a][2]
	local pts = {}
	for _, path in ipairs(legs) do
		local p = path[5]
		for k = 1, #p - 1, 2 do
			local u, v = S.FromYards(cont, p[k], p[k + 1])
			if u then pts[#pts + 1] = { u, v, cont } end
		end
	end
	c.legs[b] = { pts, c.dist[b] + TAXI_OVERHEAD }
	return pts, c.dist[b] + TAXI_OVERHEAD
end

--------------------------------------------------------------------------------
-- The plan
--------------------------------------------------------------------------------

-- nodes: { kind = start | target | fly | port, u, v, cont, name, wx, wy (yards), id / sail }
local function Walk(a, b, speed)
	return math.sqrt((a.wx - b.wx) ^ 2 + (a.wy - b.wy) ^ 2) / speed
end

-- Plan(tu, tv, label) -> { legs = { { mode, pts, seconds, text }, ... }, seconds, direct } (nil: no way to get there)
function Planner.Plan(tu, tv, label)
	if not (S and S.ToYards and mod.FlightNet) then return nil, "the flight data isn't loaded" end
	local su, sv = Data.PlayerWorld()
	local scont, tcont = Data.PlayerContinent(), Data.ContinentAt(tu, tv)
	if not su then return nil, "where you are isn't known" end
	if not scont then return nil, "your continent isn't known" end
	if not tcont then return nil, "the destination's continent isn't known" end
	local speed = Planner.WalkSpeed()
	local nodes = {}
	local function Add(kind, u, v, cont, name, extra)
		local wx, wy = S.ToYards(cont, u, v)
		if not wx then return end
		local n = { kind = kind, u = u, v = v, cont = cont, name = name, wx = wx, wy = wy }
		if extra then for k, val in pairs(extra) do n[k] = val end end
		nodes[#nodes + 1] = n
		return n
	end
	Add("start", su, sv, scont, "you")
	Add("target", tu, tv, tcont, label or "the destination")
	if #nodes < 2 then return end

	-- learned flight masters
	local net = mod.FlightNet()
	Planner.knownCount = 0
	local sig = 0
	local byId = {}
	for id, n in pairs(net.nodes) do
		if net.usable(id) and net.known(id) then
			local u, v = S.FromYards(n[2], n[3], n[4])
			if u then
				sig = sig + id
				Planner.knownCount = Planner.knownCount + 1
				byId[id] = Add("fly", u, v, n[2], Short(n[1]), { id = id })
			end
		end
	end
	if sig ~= flightSig then flightCache, flightSig = {}, sig end

	-- boats and zeppelins: each sailing is an edge between its two ends
	local sails = {}
	for _, sail in ipairs((ns.MapPlaces or {}).sailings or {}) do
		if SailUsable(sail) then
			local pts, length, lastCont = {}, 0, nil
			local prevU, prevV
			local firstNode, lastNode
			for pi, piece in ipairs(sail[3]) do
				local cont, p = piece[1], piece[2]
				for k = 1, #p - 1, 2 do
					local u, v = S.FromYards(cont, p[k], p[k + 1])
					if u then
						pts[#pts + 1] = { u, v, cont }
						local wx, wy = S.ToYards(cont, u, v)
						if wx and prevU and cont == lastCont then length = length + math.sqrt((wx - prevU) ^ 2 + (wy - prevV) ^ 2) end
						if wx then prevU, prevV, lastCont = wx, wy, cont end
					end
				end
				if pi == 1 and #pts > 0 then firstNode = { cont = cont, pt = pts[1] } end
				if #pts > 0 then lastNode = { cont = cont, pt = pts[#pts] } end
			end
			if firstNode and lastNode and #pts > 1 then
				local a = Add("port", firstNode.pt[1], firstNode.pt[2], firstNode.cont, Short(sail[2]), { sail = sail })
				local b = Add("port", lastNode.pt[1], lastNode.pt[2], lastNode.cont, Short(sail[2]), { sail = sail })
				if a and b then
					sails[sail] = { a = a, b = b, pts = pts, seconds = SHIP_WAIT + math.max(length, 600) / SHIP_SPEED }
				end
			end
		end
	end

	-- the cheapest way from the start (1) to the target (2)
	local N = #nodes
	local dist, prev, how, done = {}, {}, {}, {}
	for i = 1, N do dist[i] = math.huge end
	dist[1] = 0
	for _ = 1, N do
		local cur, best = nil, math.huge
		for i = 1, N do
			if not done[i] and dist[i] < best then cur, best = i, dist[i] end
		end
		if not cur or cur == 2 then break end
		done[cur] = true
		local a = nodes[cur]
		for j = 1, N do
			if not done[j] then
				local b = nodes[j]
				local cost, mode, data
				if a.cont == b.cont then cost, mode = Walk(a, b, speed) * DETOUR, "walk" end
				if a.kind == "fly" and b.kind == "fly" then
					local pts, seconds = FlightLeg(net, a.id, b.id)
					if pts and (not cost or seconds < cost) then cost, mode, data = seconds, "flight", pts end
				elseif a.kind == "port" and b.kind == "port" and a.sail == b.sail then
					local s = sails[a.sail]
					if s and (not cost or s.seconds < cost) then
						local forward = a == s.a
						local pts = {}
						if forward then for _, p in ipairs(s.pts) do pts[#pts + 1] = p end
						else for k = #s.pts, 1, -1 do pts[#pts + 1] = s.pts[k] end end
						cost, mode, data = s.seconds, "ship", pts
					end
				end
				if cost and dist[cur] + cost < dist[j] then dist[j], prev[j], how[j] = dist[cur] + cost, cur, { mode = mode, pts = data, cost = cost } end
			end
		end
	end
	if dist[2] == math.huge then return nil, "no way found" end

	-- the legs, start to target
	local order, at = {}, 2
	while at do
		table.insert(order, 1, at)
		at = prev[at]
	end
	local legs = {}
	for k = 2, #order do
		local a, b, h = nodes[order[k - 1]], nodes[order[k]], how[order[k]]
		local leg = { mode = h.mode, seconds = h.cost }
		if h.mode == "walk" then
			leg.pts = { { a.u, a.v, a.cont }, { b.u, b.v, b.cont } }
			leg.from, leg.to = { c = a.cont, x = a.wx, y = a.wy }, { c = b.cont, x = b.wx, y = b.wy }   -- (for Refine)
			leg.seconds = Walk(a, b, speed)                                                            -- (straight, until refined)
			leg.text = b.kind == "target" and ("Go to " .. b.name) or ("Walk to " .. (b.kind == "fly" and (b.name .. " flight master") or (b.name .. " dock")))
		elseif h.mode == "flight" then
			leg.pts = h.pts
			leg.text = "Fly to " .. b.name
		else
			leg.pts = h.pts
			leg.text = "Take the " .. (a.sail[1] == "zeppelin" and "zeppelin" or "boat") .. " to " .. b.name
		end
		legs[#legs + 1] = leg
	end
	local direct = (scont == tcont) and Walk(nodes[1], nodes[2], speed) or nil
	local total = 0
	for _, leg in ipairs(legs) do total = total + leg.seconds end
	return { legs = legs, seconds = total, direct = direct }
end

--------------------------------------------------------------------------------
-- Walking legs over the terrain
--------------------------------------------------------------------------------

local Terrain = ns.Terrain
local FAR = 25                  -- yards: a path made before is used again while you're this near it
local KEEP = 6                  -- paths kept for each destination
local FAIL_FOR = 60             -- seconds a "no path" answer is believed
local paths = {}                -- [continent:row:col of the goal] = { { from = {c,x,y}, path = { {c,x,y}... } | false, at } }
local job                       -- the search running now: { plan, co, done }
local sliceStart = 0
local worker = CreateFrame("Frame")
worker:Hide()

local function GridFor(c)
	ns.terrain = ns.terrain or {}
	if ns.terrain[c] then return true end
	local load = ns.terrainLoaders and ns.terrainLoaders[c]
	if not load then return false end
	ns.terrain[c] = load()                     -- (built once, the first time a walk on that continent is worked out)
	return true
end

local function GoalKey(to)
	local r, col = Terrain.Cell(to.x, to.y)
	return to.c .. ":" .. r .. ":" .. col
end

local function Apply(leg, path)
	local pts, length = {}, 0
	for i, q in ipairs(path) do
		local u, v = S.FromYards(q.c, q.x, q.y)
		if u then pts[#pts + 1] = { u, v, q.c } end
		local n = path[i + 1]
		if n then length = length + math.sqrt((n.x - q.x) ^ 2 + (n.y - q.y) ^ 2) end
	end
	if #pts >= 2 then
		leg.pts = pts
		leg.seconds = length / Planner.WalkSpeed()
		leg.terrain = true
	end
	leg.refined = true
end

-- a path made before that's still good for this leg: the walk from where you are now along it (nil: none)
local function Reuse(leg)
	local list = paths[GoalKey(leg.to)]
	if not list then return end
	for _, e in ipairs(list) do
		if e.path then
			local _, _, rest, off, nextAt = Terrain.Ahead(e.path, leg.from, 0)
			if off <= FAR then
				local out = { { c = leg.from.c, x = leg.from.x, y = leg.from.y } }
				for i = nextAt, #e.path do out[#out + 1] = e.path[i] end
				return out
			end
		elseif GetTime() - e.at < FAIL_FOR and (e.from.x - leg.from.x) ^ 2 + (e.from.y - leg.from.y) ^ 2 < 100 ^ 2 then
			return false
		end
	end
end

-- A path that's absurdly longer than the straight line means the grid has no real way through (a pass too steep
-- for it, a road over a mountain): it's not believed, and the leg stays a straight line.
local function Believable(leg, path)
	local length = 0
	for i = 1, #path - 1 do length = length + math.sqrt((path[i + 1].x - path[i].x) ^ 2 + (path[i + 1].y - path[i].y) ^ 2) end
	local straight = math.sqrt((leg.to.x - leg.from.x) ^ 2 + (leg.to.y - leg.from.y) ^ 2)
	return length <= straight * 2.5 + 400
end

-- The walk through the zones between (Deck/Zones.lua): out of the zone you're in, through the ones between, into the
-- one you're going to. Each hop between two crossings is searched on the terrain (a straight line where that finds
-- nothing). nil when the two ends are in the same zone, or the zones aren't known.
local function ZonePath(leg, over)
	local Zones = Deck.Zones
	if not Zones then return end
	local grid = ns.terrain[leg.from.c]
	local function walkable(x, y)
		local r, c = Terrain.Cell(x, y)
		local conn, water = Terrain.Info(grid, r, c)
		return conn ~= 0 and not water
	end
	if not Zones.Ensure(leg.from.c, over) then return end      -- (sampling the continent yields: not inside a pcall)
	local ok, marks = pcall(Zones.Route, leg.from, leg.to, over, walkable)
	if not (ok and marks) then return end
	local pts = { { c = leg.from.c, x = leg.from.x, y = leg.from.y } }
	local at = leg.from
	local goals = {}
	for _, m in ipairs(marks) do goals[#goals + 1] = { c = leg.from.c, x = m[1], y = m[2] } end
	goals[#goals + 1] = leg.to
	for _, goal in ipairs(goals) do
		local hop = { from = at, to = goal }
		local path = Terrain.Path(ns.terrain, at, goal, 60000, over)
		if path and not Believable(hop, path) then path = nil end
		if path then
			for i = 2, #path do pts[#pts + 1] = path[i] end
		else
			pts[#pts + 1] = { c = goal.c, x = goal.x, y = goal.y }     -- (a straight hop)
		end
		at = goal
	end
	return pts
end

local function Remember(leg, path)
	local key = GoalKey(leg.to)
	local list = paths[key] or {}
	paths[key] = list
	table.insert(list, 1, { from = leg.from, path = path or false, at = GetTime() })
	while #list > KEEP do table.remove(list) end
end

local function Total(p)
	local t = 0
	for _, leg in ipairs(p.legs) do t = t + leg.seconds end
	p.seconds = t
	p.refined = true
end

-- Works out the plan's walking legs over the terrain. Returns true when it's done at once (everything was known
-- already); otherwise the search runs a few milliseconds a frame and `done(plan)` is called when it ends.
function Planner.Refine(p, done)
	job = nil
	if not (Terrain and p and p.legs) then return true end
	local pending = {}
	for _, leg in ipairs(p.legs) do
		if leg.mode == "walk" and leg.from and leg.seconds > 2 and not leg.refined then
			if not GridFor(leg.from.c) then
				leg.refined = true                         -- (no terrain for this continent)
			else
				local known = Reuse(leg)
				if known then Apply(leg, known)
				elseif known == false then leg.refined = true
				else pending[#pending + 1] = leg end
			end
		end
	end
	if #pending == 0 then Total(p) return true end
	job = {
		plan = p, done = done,
		co = coroutine.create(function()
			local over = function() return debugprofilestop() - sliceStart > 6 end   -- (ms: give the frame back)
			for _, leg in ipairs(pending) do
				local path = ZonePath(leg, over)
				if not path then
					path = Terrain.Path(ns.terrain, leg.from, leg.to, 100000, over)
					if path and not Believable(leg, path) then path = nil end
				end
				Remember(leg, path)
				if path then Apply(leg, path) else leg.refined = true end
			end
		end),
	}
	worker:Show()
	return false
end

function Planner.Busy() return job ~= nil end

function Planner.Cancel()
	job = nil
	worker:Hide()
end

local function Finish(j)
	Total(j.plan)
	if j.done then j.done(j.plan) end
end

worker:SetScript("OnUpdate", function()
	local j = job
	if not j then worker:Hide() return end
	sliceStart = debugprofilestop()
	local ok, err = coroutine.resume(j.co)
	if not ok then
		job = nil
		worker:Hide()
		geterrorhandler()(err)
		Finish(j)                         -- (what was done stays; the rest is straight)
	elseif coroutine.status(j.co) == "dead" then
		job = nil
		worker:Hide()
		Finish(j)
	end
end)
