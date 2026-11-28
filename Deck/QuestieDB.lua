--------------------------------------------------------------------------------
-- QuestieDB, and only QuestieDB: the data addon ("the database Questie consumes", no quest
-- tracking, no map pins of its own), read through its public LibQuestieDB. FinalMap never
-- needs the Questie addon.
--
-- This shapes it the way Townsfolk.lua (and Deck/Data.lua) read Questie's database:
--   db    = { NPCPointers = { [npcID] = true }, npcFlags = { VENDOR = bit, ... },
--             QueryNPCSingle(npcID, field), QueryObjectSingle(objectID, field) }
--   zones = { GetUiMapIdByAreaId(self, areaID) }
-- and registers it with the map as its townsfolk database (FinalMapAPI.RegisterTownsfolkProvider).
--------------------------------------------------------------------------------

local _, ns = ...
local Deck = ns.Deck

local CONTRACT = 4          -- the QuestieDB contract this was written against (LibQuestieDB.contractVersion)

local db, zones, failed

-- QuestieDB's mistakes in an NPC's record, put right as it's read
local FIXES = {
	-- (Anathamaas Aetherwind, Valanaar's mage trainer: titled with an unfilled placeholder, so no class's trainer)
	[252373] = { subName = "Mage Trainer" },
}

-- the area -> uiMapID table: QuestieDB ships it as the text of a Lua table, with an override
-- table of the same shape on top (0 there: no map for that area)
local function Decode(text)
	if type(text) == "table" then return text end
	if type(text) ~= "string" then return {} end
	local fn = loadstring(text)
	local ok, t = pcall(fn or function() end)
	return ok and type(t) == "table" and t or {}
end

local function BuildZones(lib)
	local mod = lib.Support and lib.Support.Get and lib.Support.Get("ZoneDB")
	local p = mod and mod.private
	if not p then return end
	local map = Decode(p.areaIdToUiMapId)
	for areaID, uiMapID in pairs(Decode(p.areaIdToUiMapIdOverride)) do map[areaID] = uiMapID end
	return {
		GetUiMapIdByAreaId = function(_, areaID)
			local id = map[areaID]
			if id and id ~= 0 then return id end
		end,
	}
end

-- db, zones; nil, reason when QuestieDB isn't there or isn't one this was written for
function Deck.QDB()
	if db then return db, zones end
	if failed then return nil, failed end
	local lib = _G.LibQuestieDB
	if not lib or not lib.Npc then return nil, "QuestieDB isn't loaded" end
	if lib.RequireContract then
		local ok, message = lib.RequireContract(CONTRACT)
		if not ok then failed = message return nil, message end
	end
	local npc, object = lib.Npc, lib.Object
	local z = BuildZones(lib)
	if not z then failed = "QuestieDB has no zone table" return nil, failed end
	local ids = npc.GetAllIds(true)
	db = {
		NPCPointers = ids,
		npcFlags = lib.Enum and lib.Enum.npcFlags or {},
		QueryNPCSingle = function(id, field)
			local fix = FIXES[id]
			if fix and fix[field] ~= nil then return fix[field] end
			return npc.Get(id, field)
		end,
		QueryObjectSingle = object and function(id, field) return object.Get(id, field) end or nil,
	}
	local item, quest = lib.Item, lib.Quest
	if item then
		db.QueryItemSingle = function(id, field) return item.Get(id, field) end
		db.ItemIds = function() return item.GetAllIds(true) end
	end
	if quest then db.QueryQuestSingle = function(id, field) return quest.Get(id, field) end end
	zones = z
	return db, zones
end
