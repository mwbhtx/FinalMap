--------------------------------------------------------------------------------
-- Data: what FinalMap can search for, from Questie's NPC database (its QuestieDB and
-- ZoneDB modules), and where each match is on OpenMap's stitched world (u, v: 0..1
-- across and down, as FinalMapAPI uses).
--
-- The database is read once into an index (flag -> NPC ids), a few hundred NPCs a
-- frame so nothing stalls. A query then turns the ids of one category into places,
-- each NPC at its spawn nearest you, nearest first.
--------------------------------------------------------------------------------

local _, ns = ...
local Deck = ns.Deck
local Data = {}
Deck.Data = Data

local TRACK = "Interface\\Minimap\\Tracking\\"

-- key, what the menu calls it, Questie's npcFlags name, its icon. `trainer` splits TRAINER:
-- "class" keeps class trainers, "profession" the rest.
Data.CATEGORIES = {
	{ key = "innkeeper", label = "Innkeeper", flag = "INNKEEPER", icon = TRACK .. "Innkeeper" },
	{ key = "banker", label = "Bank", flag = "BANKER", icon = TRACK .. "Banker" },
	{ key = "auctioneer", label = "Auction house", flag = "AUCTIONEER", icon = TRACK .. "Auctioneer" },
	{ key = "stable", label = "Stable master", flag = "STABLEMASTER", icon = TRACK .. "StableMaster" },
	{ key = "repair", label = "Repair", flag = "REPAIR", icon = TRACK .. "Repair" },
	{ key = "vendor", label = "Vendor", flag = "VENDOR", icon = "Interface\\GossipFrame\\VendorGossipIcon" },
	{ key = "classTrainer", label = "Class trainer", flag = "TRAINER", trainer = "class", icon = TRACK .. "Class" },
	{ key = "profTrainer", label = "Profession trainer", flag = "TRAINER", trainer = "profession", icon = TRACK .. "Profession" },
}
local BY_KEY = {}
for _, c in ipairs(Data.CATEGORIES) do BY_KEY[c.key] = c end
function Data.Category(key) return BY_KEY[key] end

-- the classes a trainer can be for, in the order the menu lists them
Data.CLASSES = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }

-- the professions a trainer can teach (and the other things non-class trainers do), each found by words in the
-- trainer's title ("Journeyman Blacksmith", "Mining Trainer", "Trauma Surgeon"); `other`: not a profession
Data.PROFESSIONS = {
	{ key = "alchemy", name = "Alchemy", words = { "alchem" } },
	{ key = "blacksmithing", name = "Blacksmithing", words = { "blacksmith", "armorsmith", "weaponsmith", "armor crafter", "weapon crafter" } },
	{ key = "cooking", name = "Cooking", words = { "cook", "butcher" } },
	{ key = "enchanting", name = "Enchanting", words = { "enchant" } },
	{ key = "engineering", name = "Engineering", words = { "engineer" } },
	{ key = "firstaid", name = "First Aid", words = { "first aid", "physician", "medic", "surgeon" } },
	{ key = "fishing", name = "Fishing", words = { "fish" } },
	{ key = "herbalism", name = "Herbalism", words = { "herbal" } },
	{ key = "leatherworking", name = "Leatherworking", words = { "leatherwork", "leathercraft" } },
	{ key = "mining", name = "Mining", words = { "mining", "miner" } },
	{ key = "skinning", name = "Skinning", words = { "skinn" } },
	{ key = "tailoring", name = "Tailoring", words = { "tailor" } },
	{ key = "riding", name = "Riding", words = { "riding", "mechanostrider pilot" }, other = true },
	{ key = "weapons", name = "Weapon skills", words = { "weapon master" }, other = true },
	{ key = "pet", name = "Pet", words = { "pet trainer" }, other = true },
	{ key = "portal", name = "Portal", words = { "portal trainer" }, other = true },
}

local ENGLISH = {
	WARRIOR = "Warrior", PALADIN = "Paladin", HUNTER = "Hunter", ROGUE = "Rogue", PRIEST = "Priest",
	SHAMAN = "Shaman", MAGE = "Mage", WARLOCK = "Warlock", DRUID = "Druid", DEATHKNIGHT = "Death Knight",
	MONK = "Monk", DEMONHUNTER = "Demon Hunter", EVOKER = "Evoker",
}
function Data.ClassName(token)
	return (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[token]) or ENGLISH[token] or token
end

--------------------------------------------------------------------------------
-- QuestieDB (Deck/QuestieDB.lua: the data addon alone, never the Questie addon)
--------------------------------------------------------------------------------

local function Questie()
	local db, zones = Deck.QDB()
	return db, zones
end

function Data.HasQuestie() return Questie() ~= nil end

--------------------------------------------------------------------------------
-- The index
--------------------------------------------------------------------------------

local index = {}            -- npcFlags name -> { npc id, ... }
local trainerClass = {}     -- trainer npc id -> class token (none: a profession trainer)
local trainerProf = {}      -- ... and of those, id -> profession key (Data.PROFESSIONS)
local ready, building = false, false
local waiting = {}          -- callbacks to run when the index is ready

local function Finish(ok)
	building = false
	ready = ok
	local list = waiting
	waiting = {}
	for _, cb in ipairs(list) do
		local good, err = pcall(cb, ok)
		if not good then geterrorhandler()(err) end
	end
end

-- class names to look for in a trainer's subname ("Warrior Trainer"), as Questie has them in English,
-- or translated; longest first so Demon Hunter is found before Hunter
local function ClassNames()
	local names = {}
	local function Add(t)
		for token, n in pairs(t or {}) do
			if type(n) == "string" and n ~= "" then names[#names + 1] = { n:lower(), token } end
		end
	end
	Add(ENGLISH)
	Add(LOCALIZED_CLASS_NAMES_MALE)
	Add(LOCALIZED_CLASS_NAMES_FEMALE)
	table.sort(names, function(a, b) return #a[1] > #b[1] end)
	return names
end

function Data.IndexReady() return ready end

-- onDone(true) once the index is built, onDone(false) if Questie's database isn't there (yet)
function Data.EnsureIndex(onDone)
	if ready then return onDone(true) end
	waiting[#waiting + 1] = onDone
	if building then return end
	local QDB = Questie()
	if not QDB then return Finish(false) end
	building = true

	local flags = QDB.npcFlags or {}
	local wanted = {}
	for _, c in ipairs(Data.CATEGORIES) do
		if flags[c.flag] and not wanted[c.flag] then wanted[c.flag] = flags[c.flag] end
	end
	local classNames = ClassNames()
	local ids = {}
	for id in pairs(QDB.NPCPointers) do ids[#ids + 1] = id end
	local i = 0

	local function Chunk()
		for _ = 1, 300 do
			i = i + 1
			local id = ids[i]
			if not id then return true end
			local f = QDB.QueryNPCSingle(id, "npcFlags") or 0
			if f ~= 0 then
				for name, bitValue in pairs(wanted) do
					if bit.band(f, bitValue) ~= 0 then
						local list = index[name]
						if not list then list = {} index[name] = list end
						list[#list + 1] = id
						if name == "TRAINER" then
							local sub = (QDB.QueryNPCSingle(id, "subName") or ""):lower()
							for _, c in ipairs(classNames) do
								if sub:find(c[1], 1, true) then trainerClass[id] = c[2] break end
							end
							if not trainerClass[id] then
								for _, p in ipairs(Data.PROFESSIONS) do
									for _, word in ipairs(p.words) do
										if sub:find(word, 1, true) then trainerProf[id] = p.key break end
									end
									if trainerProf[id] then break end
								end
							end
						end
					end
				end
			end
		end
	end

	local function Step()
		local ok, finished = pcall(Chunk)
		if not ok then
			geterrorhandler()(finished)
			index, trainerClass, trainerProf = {}, {}, {}
			return Finish(false)
		end
		if finished then return Finish(true) end
		C_Timer.After(0, Step)
	end
	Step()
end

--------------------------------------------------------------------------------
-- Where you are, and the results
--------------------------------------------------------------------------------

local function Secret(v) return issecretvalue and issecretvalue(v) end

-- your place on the stitched world (u, v), then the map you're on and where on it (0..1), or nil (in an
-- instance, unknown, or the map not ready)
function Data.UnitWorld(unit)
	if not _G.FinalMapAPI then return end
	local map = C_Map.GetBestMapForUnit(unit)
	if not map or Secret(map) then return end
	local pos = C_Map.GetPlayerMapPosition(map, unit)
	if not pos then return end
	local x, y = pos:GetXY()
	if not x or not y or Secret(x) or Secret(y) or (x == 0 and y == 0) then return end
	local u, v = FinalMapAPI.WorldFromMap(map, x, y)
	if not u then return end
	return u, v, map, x, y
end

function Data.PlayerWorld() return Data.UnitWorld("player") end

-- a place on a map (0..1) in the game's own world: its continent and yards (nil where there's none: an instance)
local function YardsPos(mapID, x, y)
	if not (mapID and x and y) or not C_Map.GetWorldPosFromMapPos then return end
	local ok, cont, pos = pcall(C_Map.GetWorldPosFromMapPos, mapID, CreateVector2D(x, y))
	if not ok or not cont or not pos then return end
	local wx, wy = pos:GetXY()
	if not wx or not wy or Secret(wx) or Secret(wy) then return end
	return cont, wx, wy
end

-- "412 yd", "1.2k yd"
function Data.FormatYards(yards)
	if not yards then return "" end
	if yards < 1000 then return ("%d yd"):format(math.floor(yards + 0.5)) end
	return ("%.1fk yd"):format(yards / 1000)
end

local MAX_RESULTS = 150
local MAX_POINTS = 12       -- of a wandering NPC's many spawn points, this many are looked at

local function ZoneName(uiMapID)
	local info = uiMapID and C_Map.GetMapInfo(uiMapID)
	return info and info.name or ""
end

-- The matches of one category (and, for class trainers, one class: a token, or "PLAYER" for yours),
-- nearest first: { id, name, sub, u, v, mapID, zone, dist }. Needs the index (EnsureIndex first).
function Data.Query(cat, sub)
	local QDB, ZoneDB = Questie()
	if not QDB or not ready then return {} end
	if sub == "PLAYER" then sub = select(2, UnitClass("player")) end
	local ids = index[cat.flag] or {}
	local faction = UnitFactionGroup("player") == "Horde" and "H" or "A"
	local pu, pv, pmap, px, py = Data.PlayerWorld()
	local pcont, pwx, pwy = YardsPos(pmap, px, py)
	local out = {}

	for _, id in ipairs(ids) do
		local keep = true
		if cat.trainer == "class" then
			local cls = trainerClass[id]
			keep = cls ~= nil and (sub == nil or cls == sub)
		elseif cat.trainer == "profession" then
			keep = trainerClass[id] == nil and (sub == nil or trainerProf[id] == sub)
		end
		if keep then
			local friendly = QDB.QueryNPCSingle(id, "friendlyToFaction") or ""
			keep = friendly:find(faction, 1, true) ~= nil
		end
		local spawns = keep and QDB.QueryNPCSingle(id, "spawns")
		if spawns then
			local best
			for areaID, coords in pairs(spawns) do
				local uiMapID = ZoneDB:GetUiMapIdByAreaId(areaID)
				if uiMapID then
					local step = math.max(1, math.floor(#coords / MAX_POINTS))
					for k = 1, #coords, step do
						local c = coords[k]
						if c and c[1] and c[1] >= 0 then
							local u, v = FinalMapAPI.WorldFromMap(uiMapID, c[1] / 100, c[2] / 100)
							if u then
								local d = pu and ((u - pu) ^ 2 + (v - pv) ^ 2) or 0
								if not best or d < best.dist then
									best = { u = u, v = v, mapID = uiMapID, x = c[1] / 100, y = c[2] / 100, dist = d }
								end
							end
						end
					end
				end
			end
			if best then
				best.id = id
				best.name = QDB.QueryNPCSingle(id, "name") or "?"
				best.sub = QDB.QueryNPCSingle(id, "subName")
				best.zone = ZoneName(best.mapID)
				-- how far, in yards, where it's on your continent (not across the sea, not from an instance)
				if pcont then
					local cont, wx, wy = YardsPos(best.mapID, best.x, best.y)
					if cont == pcont then
						best.yards = math.sqrt((wx - pwx) ^ 2 + (wy - pwy) ^ 2)
						best.distText = Data.FormatYards(best.yards)
					end
				end
				out[#out + 1] = best
			end
		end
	end

	if pu then
		-- nearest first: by yards where there are some, those before the ones on another continent (by the map's own distance)
		table.sort(out, function(a, b)
			if a.yards and b.yards and a.yards ~= b.yards then return a.yards < b.yards end
			if (a.yards ~= nil) ~= (b.yards ~= nil) then return a.yards ~= nil end
			if a.dist ~= b.dist then return a.dist < b.dist end
			return a.name < b.name
		end)
	else
		table.sort(out, function(a, b) if a.zone ~= b.zone then return a.zone < b.zone end return a.name < b.name end)
	end
	for n = #out, MAX_RESULTS + 1, -1 do out[n] = nil end
	out.hasPlayer = pu ~= nil
	return out
end

--------------------------------------------------------------------------------
-- Your group
--------------------------------------------------------------------------------

-- The people in your party or raid (not you), nearest first: { unit, name, class, u, v, mapID, zone, yards,
-- distText, online }. Where one can't be placed (another continent's instance, offline, not shared with
-- you), u is nil and they come last. Second value: whether you're in a group at all.
function Data.GroupMembers()
	local list = {}
	local prefix, count
	if IsInRaid() then prefix, count = "raid", GetNumGroupMembers()
	elseif IsInGroup() then prefix, count = "party", GetNumGroupMembers() - 1
	else return list, false end

	local _, _, pmap, px, py = Data.PlayerWorld()
	local pcont, pwx, pwy = YardsPos(pmap, px, py)
	for i = 1, count do
		local unit = prefix .. i
		if UnitExists(unit) and not UnitIsUnit(unit, "player") then
			local m = { unit = unit, name = UnitName(unit) or "?", class = select(2, UnitClass(unit)),
				online = UnitIsConnected(unit) and true or false }
			if m.online then
				local u, v, map, x, y = Data.UnitWorld(unit)
				if u then
					m.u, m.v, m.mapID, m.zone = u, v, map, ZoneName(map)
					local cont, wx, wy = YardsPos(map, x, y)
					if pcont and cont == pcont then
						m.yards = math.sqrt((wx - pwx) ^ 2 + (wy - pwy) ^ 2)
						m.distText = Data.FormatYards(m.yards)
					end
				end
			end
			list[#list + 1] = m
		end
	end
	table.sort(list, function(a, b)
		if (a.u ~= nil) ~= (b.u ~= nil) then return a.u ~= nil end
		if a.yards and b.yards and a.yards ~= b.yards then return a.yards < b.yards end
		if (a.yards ~= nil) ~= (b.yards ~= nil) then return a.yards ~= nil end
		return a.name < b.name
	end)
	return list, true
end

--------------------------------------------------------------------------------
-- One NPC's place (for a search by name): the spawn nearest you, as Query gives for a category
--------------------------------------------------------------------------------

-- (spawns: QuestieDB's, of an NPC or an object)
local function Nearest(ZoneDB, spawns)
	local pu, pv, pmap, px, py = Data.PlayerWorld()
	local pcont, pwx, pwy = YardsPos(pmap, px, py)
	local best
	for areaID, coords in pairs(spawns) do
		local uiMapID = ZoneDB:GetUiMapIdByAreaId(areaID)
		if uiMapID then
			local step = math.max(1, math.floor(#coords / MAX_POINTS))
			for k = 1, #coords, step do
				local c = coords[k]
				if c and c[1] and c[1] >= 0 then
					local u, v = FinalMapAPI.WorldFromMap(uiMapID, c[1] / 100, c[2] / 100)
					if u then
						local d = pu and ((u - pu) ^ 2 + (v - pv) ^ 2) or 0
						if not best or d < best.dist then
							best = { u = u, v = v, mapID = uiMapID, x = c[1] / 100, y = c[2] / 100, dist = d }
						end
					end
				end
			end
		end
	end
	if not best then return end
	best.zone = ZoneName(best.mapID)
	if pcont then
		local cont, wx, wy = YardsPos(best.mapID, best.x, best.y)
		if cont == pcont then
			best.yards = math.sqrt((wx - pwx) ^ 2 + (wy - pwy) ^ 2)
			best.distText = Data.FormatYards(best.yards)
		end
	end
	return best
end

function Data.NpcPlace(id)
	local QDB, ZoneDB = Questie()
	if not QDB or not id then return end
	local spawns = QDB.QueryNPCSingle(id, "spawns")
	local best = spawns and Nearest(ZoneDB, spawns)
	if not best then return end
	best.id = id
	best.name = QDB.QueryNPCSingle(id, "name") or "?"
	best.sub = QDB.QueryNPCSingle(id, "subName")
	return best
end

-- ... and one object's (a chest, a vein, a herb)
function Data.ObjectPlace(id)
	local QDB, ZoneDB = Questie()
	if not QDB or not id or not QDB.QueryObjectSingle then return end
	local spawns = QDB.QueryObjectSingle(id, "spawns")
	local best = spawns and Nearest(ZoneDB, spawns)
	if not best then return end
	best.id = id
	best.name = QDB.QueryObjectSingle(id, "name") or "?"
	return best
end

--------------------------------------------------------------------------------
-- How far a place on the stitched world is from you, in yards (nil: on another continent, or either is unknown)
--------------------------------------------------------------------------------

function Data.DistanceTo(u, v)
	local S, mod = ns.MapStitch, ns:GetModule("worldmap")
	if not (S and S.ChainAt and mod and mod.FromWorld) then return end
	local _, _, pmap, px, py = Data.PlayerWorld()
	local pcont, pwx, pwy = YardsPos(pmap, px, py)
	if not pcont then return end
	local chain = S.ChainAt(u, v)
	local mapID = chain and chain[#chain]
	if not mapID or mapID == S.WORLD then return end
	local x, y = mod.FromWorld(mapID, u, v)
	local cont, wx, wy = YardsPos(mapID, x, y)
	if cont ~= pcont then return end
	return math.sqrt((wx - pwx) ^ 2 + (wy - pwy) ^ 2)
end

--------------------------------------------------------------------------------
-- Which continent a place is on (the game's id: 0 Eastern Kingdoms, 1 Kalimdor), for the route planner
--------------------------------------------------------------------------------

function Data.ContinentAt(u, v)
	local S, mod = ns.MapStitch, ns:GetModule("worldmap")
	if not (S and S.ChainAt and mod and mod.FromWorld) then return end
	local chain = S.ChainAt(u, v)
	local mapID = chain and chain[#chain]
	if not mapID or mapID == S.WORLD then return end
	local x, y = mod.FromWorld(mapID, u, v)
	return (YardsPos(mapID, x, y))
end

function Data.PlayerContinent()
	local _, _, pmap, px, py = Data.PlayerWorld()
	return pmap and (YardsPos(pmap, px, py)) or nil
end
