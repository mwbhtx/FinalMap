--------------------------------------------------------------------------------
-- Zones: how the zones of a continent join, for walks. The terrain grid (Deck/Terrain.lua) has gaps where a real road
-- climbs a pass it takes for too steep, so a long walk can find no way at all. A walk can still be told which zones to
-- go through: out of the one you're in, through each one between, into the one you're going to.
--
-- Nothing has to be walked to learn it. The stitched map says which zone any point is in (S.ChainAt), so the continent
-- is sampled on a coarse grid, once, a few milliseconds a frame; wherever two neighbouring samples are in different
-- zones that's a border, and a place to cross. The zones' graph is searched for the chain of zones; in each border
-- the crossing is picked where the terrain is walkable and the detour smallest. Zones.Route gives the waypoints.
--------------------------------------------------------------------------------

local _, ns = ...
local Deck = ns.Deck
local S = ns.MapStitch

local Zones = {}
Deck.Zones = Zones

local STEP = 160                -- yards between samples
local KEEP = 300                -- crossing places kept for each pair of zones
local OFF = 200                 -- (sample indexes are made positive for the key)
local state = {}                -- [continent] = { ready, co, centre, border, adj }

-- the zone (or city) at a point on the stitched world; nil in the sea, a continent's own map, outside the world
local function ZoneAt(u, v)
	if not (u and S and S.ChainAt) then return end
	local chain = S.ChainAt(u, v)
	local id = chain and chain[#chain]
	if not id or id == S.WORLD then return end
	local _, kind = S.Stitched(id)
	if kind == 1 or kind == 2 then return id end
end
Zones.ZoneAt = ZoneAt

local function Key(ix, iy) return (ix + OFF) * 1000 + (iy + OFF) end

-- Samples a continent (inside a coroutine: `over()` says when to give the frame back). true when it's ready.
function Zones.Ensure(cont, over)
	local d = state[cont]
	if d and d.ready then return true end
	local me = coroutine.running()
	if d and d.co and d.co ~= me and coroutine.status(d.co) ~= "dead" then return false end   -- (another is building it)
	local yards = ns.MapWorld and ns.MapWorld.yards
	if not (yards and yards[cont] and S.FromYards) then return false end
	d = { co = me, centre = {}, border = {}, adj = {} }
	state[cont] = d

	local grid, n = {}, 0
	for _, r in ipairs(yards[cont]) do
		local x0, x1 = math.floor(r[1] / STEP), math.ceil(r[2] / STEP)
		local y0, y1 = math.floor(r[3] / STEP), math.ceil(r[4] / STEP)
		for ix = x0, x1 do
			for iy = y0, y1 do
				local k = Key(ix, iy)
				if grid[k] == nil then
					local u, v = S.FromYards(cont, ix * STEP, iy * STEP)
					grid[k] = (u and ZoneAt(u, v)) or false
					n = n + 1
					if me and n % 120 == 0 and over and over() then coroutine.yield() end
				end
			end
		end
	end

	-- the zones' centres, and where they touch
	local function Border(a, b, x, y)
		d.adj[a] = d.adj[a] or {}
		d.adj[a][b] = true
		d.border[a] = d.border[a] or {}
		local list = d.border[a][b]
		if not list then list = {} d.border[a][b] = list end
		if #list < KEEP then list[#list + 1] = { x, y } end
	end
	for k, zone in pairs(grid) do
		if zone then
			local ix, iy = math.floor(k / 1000) - OFF, k % 1000 - OFF
			local c = d.centre[zone]
			if not c then c = { 0, 0, 0 } d.centre[zone] = c end
			c[1], c[2], c[3] = c[1] + ix * STEP, c[2] + iy * STEP, c[3] + 1
			for _, off in ipairs({ { 1, 0 }, { 0, 1 } }) do
				local other = grid[Key(ix + off[1], iy + off[2])]
				if other and other ~= zone then
					local mx, my = (ix + off[1] / 2) * STEP, (iy + off[2] / 2) * STEP
					Border(zone, other, mx, my)
					Border(other, zone, mx, my)
				end
			end
		end
	end
	for _, c in pairs(d.centre) do c[1], c[2] = c[1] / c[3], c[2] / c[3] end
	d.ready = true
	return true
end

local function Dist(ax, ay, bx, by) return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2) end

-- The waypoints of a walk from `from` to `to` ({ c, x, y } in yards, one continent) through the zones between: a list
-- of { x, y } crossing places, in order (nil: same zone, no data, or no way through). `walkable(x, y)` says whether
-- the terrain there is passable, so a crossing is picked on walkable ground where there's any.
function Zones.Route(from, to, over, walkable)
	local cont = from.c
	if not Zones.Ensure(cont, over) then return end
	local d = state[cont]
	local fu, fv = S.FromYards(cont, from.x, from.y)
	local tu, tv = S.FromYards(cont, to.x, to.y)
	local za, zb = fu and ZoneAt(fu, fv), tu and ZoneAt(tu, tv)
	if not za or not zb or za == zb or not d.adj[za] then return end

	-- the cheapest chain of zones, from the centre of one to the next
	local dist, prev, done = { [za] = 0 }, {}, {}
	while true do
		local cur, best
		for z, dz in pairs(dist) do
			if not done[z] and (not best or dz < best) then cur, best = z, dz end
		end
		if not cur or cur == zb then break end
		done[cur] = true
		local cc = d.centre[cur]
		for z in pairs(d.adj[cur] or {}) do
			local zc = d.centre[z]
			if cc and zc and not done[z] then
				local nd = best + Dist(cc[1], cc[2], zc[1], zc[2])
				if not dist[z] or nd < dist[z] then dist[z], prev[z] = nd, cur end
			end
		end
	end
	if not dist[zb] then return end
	local chain, z = {}, zb
	while z do
		table.insert(chain, 1, z)
		z = prev[z]
	end

	-- where each border is crossed: walkable ground, and the least detour on the way from the last place to the next
	local out, px, py = {}, from.x, from.y
	for i = 1, #chain - 1 do
		local list = d.border[chain[i]] and d.border[chain[i]][chain[i + 1]]
		if not list or #list == 0 then return end
		local nextC = d.centre[chain[i + 2]]
		local ax, ay = to.x, to.y
		if nextC then ax, ay = nextC[1], nextC[2] end
		local bx, by, bs
		for _, p in ipairs(list) do
			local s = Dist(px, py, p[1], p[2]) + Dist(p[1], p[2], ax, ay)
			if walkable and not walkable(p[1], p[2]) then s = s + 800 end
			if not bs or s < bs then bx, by, bs = p[1], p[2], s end
		end
		out[#out + 1] = { bx, by }
		px, py = bx, by
	end
	return out
end
