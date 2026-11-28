--------------------------------------------------------------------------------
-- Items and recipes, from QuestieDB: found by name in the sidebar's search, and where to get one: who sells it
-- (your faction's vendors), what drops it, what holds it, the quests that reward it. A recipe ("Pattern: ...") is
-- tied to what it makes by its name, both ways. A recipe a trainer teaches isn't an item, so it isn't here.
-- The UI draws it (Deck/UI.lua).
--------------------------------------------------------------------------------

local _, ns = ...
local Deck = ns.Deck
local Data = Deck.Data

local Items = {}
Deck.Items = Items

local RECIPE = 9            -- the item class of recipes
local MAX_FOUND = 30        -- of every item matching a search, the best ones shown
local MAX_LOOKED = 500      -- of an item's many droppers, this many are placed on the map
local MAX_PLACES = 30       -- ... and the nearest of those listed

--------------------------------------------------------------------------------
-- The name index: every item's name, read a few hundred a frame
--------------------------------------------------------------------------------

local idx = { ids = {}, name = {}, lower = {}, n = 0 }
local made = {}             -- a thing's name (lower case) -> its item id
local recipes = {}          -- ... and -> the ids of the recipes for it
local status = "none"       -- none | building | ready
local waiting = {}

function Items.Ready() return status == "ready" end
function Items.Building() return status == "building" end

local function Flush(ok)
	local list = waiting
	waiting = {}
	for _, cb in ipairs(list) do
		local good, err = pcall(cb, ok)
		if not good then geterrorhandler()(err) end
	end
end

-- "pattern: red linen bag" -> "red linen bag" (what a recipe's name says it makes)
local function MadeBy(lower)
	return lower:match("^[^:]+:%s*(.+)$")
end

function Items.EnsureNames(cb)
	if status == "ready" then return cb(true) end
	waiting[#waiting + 1] = cb
	if status == "building" then return end
	local QDB = Deck.QDB()
	if not QDB or not QDB.QueryItemSingle then return Flush(false) end
	status = "building"
	local ids = {}
	for id in pairs(QDB.ItemIds()) do ids[#ids + 1] = id end
	table.sort(ids)
	local i = 0
	local function Chunk()
		for _ = 1, 250 do
			i = i + 1
			local id = ids[i]
			if not id then return true end
			local name = QDB.QueryItemSingle(id, "name")
			if type(name) == "string" and name ~= "" then
				local n, lower = idx.n + 1, name:lower()
				idx.n = n
				idx.ids[n], idx.name[n], idx.lower[n] = id, name, lower
				local product = QDB.QueryItemSingle(id, "class") == RECIPE and MadeBy(lower)
				if product then
					recipes[product] = recipes[product] or {}
					table.insert(recipes[product], id)
				elseif not made[lower] then
					made[lower] = id
				end
			end
		end
	end
	local function Step()
		local ok, finished = pcall(Chunk)
		if not ok then
			geterrorhandler()(finished)
			idx, made, recipes = { ids = {}, name = {}, lower = {}, n = 0 }, {}, {}
			status = "none"
			return Flush(false)
		end
		if finished then
			status = "ready"
			return Flush(true)
		end
		C_Timer.After(0, Step)
	end
	Step()
end

-- the items matching a search, best first, added to `out` ({ kind = "item", id, name }); score: Search's
function Items.Match(words, q, score, out)
	if status ~= "ready" then return end
	local found = {}
	for n = 1, idx.n do
		local s = score(idx.lower[n], words, q)
		if s > 0 then found[#found + 1] = { kind = "item", score = s, id = idx.ids[n], name = idx.name[n] } end
	end
	table.sort(found, function(a, b)
		if a.score ~= b.score then return a.score > b.score end
		if a.name ~= b.name then return a.name < b.name end
		return a.id < b.id
	end)
	for k = 1, math.min(#found, MAX_FOUND) do out[#out + 1] = found[k] end
end

function Items.Name(id)
	local QDB = Deck.QDB()
	return QDB and QDB.QueryItemSingle and QDB.QueryItemSingle(id, "name") or ("item " .. tostring(id))
end

--------------------------------------------------------------------------------
-- Where to get one
--------------------------------------------------------------------------------

-- the places of a list of NPC or object ids, nearest first; keep(id): whether to look at one
local function Places(ids, place, keep)
	local out, looked = {}, 0
	for _, id in ipairs(ids or {}) do
		if looked >= MAX_LOOKED then break end
		if not keep or keep(id) then
			looked = looked + 1
			local p = place(id)
			if p then out[#out + 1] = p end
		end
	end
	table.sort(out, function(a, b)
		if a.yards and b.yards and a.yards ~= b.yards then return a.yards < b.yards end
		if (a.yards ~= nil) ~= (b.yards ~= nil) then return a.yards ~= nil end
		if a.dist ~= b.dist then return a.dist < b.dist end
		return a.name < b.name
	end)
	for n = #out, MAX_PLACES + 1, -1 do out[n] = nil end
	return out
end

-- { vendors, drops, objects (places), inside, recipes (item ids), makes (an item id), quests (names) }
function Items.Sources(id)
	local QDB = Deck.QDB()
	if not QDB or not QDB.QueryItemSingle then return end
	local function Get(field) return QDB.QueryItemSingle(id, field) end
	local faction = UnitFactionGroup("player") == "Horde" and "H" or "A"
	local function Sells(npc) return (QDB.QueryNPCSingle(npc, "friendlyToFaction") or ""):find(faction, 1, true) ~= nil end
	local s = {
		vendors = Places(Get("vendors"), Data.NpcPlace, Sells),
		drops = Places(Get("npcDrops"), Data.NpcPlace),
		objects = Places(Get("objectDrops"), Data.ObjectPlace),
		inside = Get("itemDrops") or {},
		recipes = {},
		quests = {},
	}
	for _, p in ipairs(s.drops) do
		local lo, hi = QDB.QueryNPCSingle(p.id, "minLevel"), QDB.QueryNPCSingle(p.id, "maxLevel")
		if lo and lo > 0 then p.level = (hi and hi ~= lo) and (lo .. "-" .. hi) or tostring(lo) end
	end
	for _, quest in ipairs(Get("questRewards") or {}) do
		local name = QDB.QueryQuestSingle and QDB.QueryQuestSingle(quest, "name")
		if name then s.quests[#s.quests + 1] = name end
	end
	local lower = (Get("name") or ""):lower()
	local product = Get("class") == RECIPE and MadeBy(lower)
	if product then s.makes = made[product] else s.recipes = recipes[lower] or {} end
	return s
end
