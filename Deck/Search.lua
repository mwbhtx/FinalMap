--------------------------------------------------------------------------------
-- Search: one search over everything the map can show you, ranked by how well it matches what was typed.
--   categories     Innkeeper, Bank ...             (open that category's list)
--   class trainers Warrior trainer ...             (open it)
--   places         zones, cities, dungeons, raids, flight masters (the map's own search knows them)
--   people         every NPC by name or title       (a name index, built in the background the first time)
--   your quests    by title
--   your group     by name
--   items, recipes by name          (Deck/Items.lua; listed apart, after the rest)
-- A query is words; every word has to be in a text, and a text scores by how the words sit in it: the whole text,
-- the start of it, the start of a word, anywhere. Shorter texts rank above longer ones, and the kinds are weighted a
-- little (what you can act on first). Run returns the list; the UI draws it (Deck/UI.lua).
--------------------------------------------------------------------------------

local _, ns = ...
local Deck = ns.Deck
local Data = Deck.Data
local mod = ns:GetModule("worldmap")

local Search = {}
Deck.Search = Search

local MAX_RESULTS = 60
local MAX_PEOPLE = 40       -- of every NPC that matches, this many (the best) are looked up for a place

--------------------------------------------------------------------------------
-- The name index: every NPC's name and title in lower case, read a few hundred a frame
--------------------------------------------------------------------------------

local idx = { ids = {}, name = {}, sub = {}, service = {}, n = 0 }
local status = "none"       -- none | building | ready
local waiting = {}

function Search.NamesReady() return status == "ready" end
function Search.NamesBuilding() return status == "building" end

local function Flush(ok)
	local list = waiting
	waiting = {}
	for _, cb in ipairs(list) do
		local good, err = pcall(cb, ok)
		if not good then geterrorhandler()(err) end
	end
end

-- cb(true) once the names are in, cb(false) if QuestieDB isn't there
function Search.EnsureNames(cb)
	if status == "ready" then return cb(true) end
	waiting[#waiting + 1] = cb
	if status == "building" then return end
	local QDB = Deck.QDB()
	if not QDB then return Flush(false) end
	status = "building"
	local ids = {}
	for id in pairs(QDB.NPCPointers) do ids[#ids + 1] = id end
	local i = 0
	local function Chunk()
		for _ = 1, 250 do
			i = i + 1
			local id = ids[i]
			if not id then return true end
			local name = QDB.QueryNPCSingle(id, "name")
			if type(name) == "string" and name ~= "" then
				local n = idx.n + 1
				idx.n = n
				idx.ids[n] = id
				idx.name[n] = name:lower()
				local sub = QDB.QueryNPCSingle(id, "subName")
				idx.sub[n] = type(sub) == "string" and sub:lower() or ""
				idx.service[n] = (QDB.QueryNPCSingle(id, "npcFlags") or 0) ~= 0
			end
		end
	end
	local function Step()
		local ok, finished = pcall(Chunk)
		if not ok then
			geterrorhandler()(finished)
			idx = { ids = {}, name = {}, sub = {}, service = {}, n = 0 }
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

--------------------------------------------------------------------------------
-- Scoring
--------------------------------------------------------------------------------

-- how well one word sits in a text: all of it, its start, the start of a later word, anywhere (0: not there)
local function WordScore(text, w)
	if text == w then return 100 end
	local at = text:find(w, 1, true)
	if not at then return 0 end
	if at == 1 then return 80 end
	if text:sub(at - 1, at - 1):match("[%s%-%'%(]") then return 60 end
	return 40
end

-- every word has to be in the text; the score is their mean, a little lower the longer the text
local function Score(text, words, whole)
	local sum = 0
	for _, w in ipairs(words) do
		local s = WordScore(text, w)
		if s == 0 then return 0 end
		sum = sum + s
	end
	local s = text == whole and 100 or sum / #words
	return s - math.min(#text, 60) * 0.05
end

--------------------------------------------------------------------------------
-- Run
--------------------------------------------------------------------------------

-- The results for a query, best first: entries { kind, score, name, ... } of kind category, class, place, quest,
-- member or npc (an npc has its `id`; its place is looked up by the UI for the ones it shows).
function Search.Run(query)
	local q = strtrim((query or ""):lower())
	if #q < 2 then return {} end
	local words = {}
	for w in q:gmatch("%S+") do words[#words + 1] = w end
	local out = {}

	for _, cat in ipairs(Data.CATEGORIES) do
		local s = Score(cat.label:lower(), words, q)
		if s > 0 then out[#out + 1] = { kind = "category", score = s + 10, name = cat.label, cat = cat, icon = cat.icon } end
	end
	local trainers = Data.Category("classTrainer")
	for _, token in ipairs(Data.CLASSES) do
		local label = Data.ClassName(token) .. " trainer"
		local s = Score(label:lower(), words, q)
		if s > 0 then out[#out + 1] = { kind = "class", score = s + 10, name = label, cat = trainers, token = token, icon = trainers.icon } end
	end
	local profs = Data.Category("profTrainer")
	for _, p in ipairs(Data.PROFESSIONS) do
		local label = p.name .. " trainer"
		local s = Score(label:lower(), words, q)
		if s > 0 then out[#out + 1] = { kind = "class", score = s + 10, name = label, cat = profs, token = p.key, icon = profs.icon } end
	end

	if mod.PlacesIndex then
		local ok, places = pcall(mod.PlacesIndex)
		if ok and places then
			for _, p in ipairs(places) do
				local s = Score(p.lower, words, q)
				if s > 0 then out[#out + 1] = { kind = "place", score = s + 6, name = p.name, place = p, label = p.kind } end
			end
		end
	end

	pcall(function()
		for _, g in ipairs(Deck.QuestLog.Read()) do
			for _, quest in ipairs(g.quests) do
				local s = Score((quest.title or ""):lower(), words, q)
				if s > 0 then out[#out + 1] = { kind = "quest", score = s + 5, name = quest.title, quest = quest } end
			end
		end
	end)

	pcall(function()
		for _, m in ipairs(Data.GroupMembers()) do
			local s = Score(m.name:lower(), words, q)
			if s > 0 and m.u then out[#out + 1] = { kind = "member", score = s + 8, name = m.name, member = m } end
		end
	end)

	if status == "ready" then
		local cand = {}
		for n = 1, idx.n do
			local s = Score(idx.name[n], words, q)
			if idx.sub[n] ~= "" then s = math.max(s, Score(idx.sub[n], words, q) * 0.6) end   -- (a title: "Innkeeper", "Mage Trainer")
			if s > 0 then cand[#cand + 1] = { n = n, score = s + (idx.service[n] and 4 or 0) } end
		end
		table.sort(cand, function(a, b) return a.score > b.score end)
		for k = 1, math.min(#cand, MAX_PEOPLE) do
			local c = cand[k]
			out[#out + 1] = { kind = "npc", score = c.score, id = idx.ids[c.n] }
		end
	end

	table.sort(out, function(a, b)
		if a.score ~= b.score then return a.score > b.score end
		return (a.name or "") < (b.name or "")
	end)
	for n = #out, MAX_RESULTS + 1, -1 do out[n] = nil end
	if Deck.Items then Deck.Items.Match(words, q, Score, out) end
	return out
end
