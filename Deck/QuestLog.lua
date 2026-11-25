--------------------------------------------------------------------------------
-- QuestLog: your quest log, read for the Modern theme's own quest list (Deck/UI.lua). The game's calls are
-- looked up as they're used (the retail-style C_QuestLog where it has them, the classic globals otherwise), so
-- whichever this client has works. Read-only, except tracking a quest and opening every zone's heading (the
-- log's own expanded state, which Blizzard's quest log shares).
--------------------------------------------------------------------------------

local _, ns = ...
local Deck = ns.Deck

local QL = {}
Deck.QuestLog = QL

local function Count()
	if C_QuestLog and C_QuestLog.GetNumQuestLogEntries then return (C_QuestLog.GetNumQuestLogEntries()) or 0 end
	if GetNumQuestLogEntries then return (GetNumQuestLogEntries()) or 0 end
	return 0
end

-- one line of the log: { index, title, level, header, collapsed, id, hidden, complete }
local function Info(i)
	if C_QuestLog and C_QuestLog.GetInfo then
		local info = C_QuestLog.GetInfo(i)
		if not info then return end
		return { index = i, title = info.title, level = info.level or info.questLevel, header = info.isHeader and true or false,
			collapsed = info.isCollapsed and true or false, id = info.questID, hidden = info.isHidden and true or false }
	end
	if GetQuestLogTitle then
		local title, level, _, isHeader, isCollapsed, isComplete, _, questID = GetQuestLogTitle(i)
		if not title then return end
		return { index = i, title = title, level = level, header = isHeader and true or false,
			collapsed = isCollapsed and true or false, id = questID, complete = isComplete == 1 }
	end
end

-- how many quests, and the most you can have
function QL.Counts()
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

function QL.IsTracked(q)
	if C_QuestLog and C_QuestLog.GetQuestWatchType and q.id then return C_QuestLog.GetQuestWatchType(q.id) ~= nil end
	if IsQuestWatched then return IsQuestWatched(q.index) and true or false end
	return false
end

function QL.Toggle(q)
	pcall(function()
		if QL.IsTracked(q) then
			if C_QuestLog and C_QuestLog.RemoveQuestWatch and q.id then C_QuestLog.RemoveQuestWatch(q.id)
			elseif RemoveQuestWatch then RemoveQuestWatch(q.index) end
		else
			if C_QuestLog and C_QuestLog.AddQuestWatch and q.id then C_QuestLog.AddQuestWatch(q.id)
			elseif AddQuestWatch then AddQuestWatch(q.index) end
		end
	end)
end

-- the colour of a quest's level against yours, as the log shows it
function QL.Color(level)
	if level and GetQuestDifficultyColor then
		local c = GetQuestDifficultyColor(level)
		if c then return c.r, c.g, c.b end
	end
end

-- a quest's objectives: { { text, finished }, ... }
function QL.Objectives(q)
	local out = {}
	if C_QuestLog and C_QuestLog.GetQuestObjectives and q.id then
		for i, o in ipairs(C_QuestLog.GetQuestObjectives(q.id) or {}) do
			if o.text and o.text ~= "" then out[#out + 1] = { text = o.text, finished = o.finished and true or false, idx = i, kind = o.type } end
		end
	elseif GetNumQuestLeaderBoards and GetQuestLogLeaderBoard then
		for i = 1, GetNumQuestLeaderBoards(q.index) or 0 do
			local text, _, finished = GetQuestLogLeaderBoard(i, q.index)
			if text then out[#out + 1] = { text = text, finished = finished and true or false, idx = i } end
		end
	end
	return out
end

-- The log as { { title, quests = { ... } }, ... } in the log's order. A zone Blizzard has folded hides its quests
-- from the list the game gives, so once every heading is opened (shared with Blizzard's own log) to see them all.
local expanding = false
local groupRank, questRank, nextRank = {}, {}, 0       -- the order things were first seen in (see below)
function QL.Read()
	local groups
	local function Pass()
		groups = {}
		local current
		local anyCollapsed = false
		for i = 1, Count() do
			local e = Info(i)
			if e and not e.hidden then
				if e.header then
					current = { title = e.title or "?", quests = {} }
					groups[#groups + 1] = current
					if e.collapsed then anyCollapsed = true end
				else
					if not current then
						current = { title = "Quests", quests = {} }
						groups[#groups + 1] = current
					end
					current.quests[#current.quests + 1] = e
				end
			end
		end
		return anyCollapsed
	end
	if Pass() and not expanding then
		expanding = true
		pcall(function() if C_QuestLog and C_QuestLog.ExpandQuestHeader then C_QuestLog.ExpandQuestHeader(0) end end)
		pcall(function() if ExpandQuestHeader then ExpandQuestHeader(0) end end)
		Pass()
		expanding = false
	end
	-- The game hands the log back in an order that follows the map (moving the map to another zone fires a log update
	-- with the quests of the zone in view first), so the list jumped about whenever the map moved. Ours keeps the
	-- order each zone and quest was first seen in; one that's new goes after the others.
	for _, g in ipairs(groups) do
		if not groupRank[g.title] then nextRank = nextRank + 1 groupRank[g.title] = nextRank end
		for _, q in ipairs(g.quests) do
			local key = q.id or q.title
			if not questRank[key] then nextRank = nextRank + 1 questRank[key] = nextRank end
		end
		table.sort(g.quests, function(a, b) return questRank[a.id or a.title] < questRank[b.id or b.title] end)
	end
	table.sort(groups, function(a, b) return groupRank[a.title] < groupRank[b.title] end)
	for _, g in ipairs(groups) do
		for _, q in ipairs(g.quests) do
			if q.id and C_QuestLog and C_QuestLog.IsComplete then q.complete = C_QuestLog.IsComplete(q.id) and true or false end
			q.tracked = QL.IsTracked(q)
		end
	end
	return groups
end

-- A quest's page: its text and what it gives. This client's quest-log calls take the log index (the text) or the
-- quest's id (the rewards), as the retail ones do; each is tried that way first and the classic way (the quest
-- selected in the log) after, and anything the game withholds or doesn't have is left empty. Returns
-- { desc, summary, choices = { { name, icon, count, quality, link } }, items = { the same }, money (copper), xp }
local function Plain(v)
	if issecretvalue and issecretvalue(v) then return nil end
	return v
end

function QL.Detail(q)
	local d = { desc = "", summary = "", choices = {}, items = {}, money = 0, xp = 0 }
	local id, index = q.id, q.index

	-- the text
	local function Text(...)
		if not GetQuestLogQuestText then return end
		local ok, desc, summary = pcall(GetQuestLogQuestText, ...)
		if ok then
			desc, summary = Plain(desc), Plain(summary)
			if type(desc) == "string" and desc ~= "" then d.desc = desc end
			if type(summary) == "string" and summary ~= "" then d.summary = summary end
		end
	end
	if index then Text(index) end
	if d.desc == "" and d.summary == "" then
		pcall(function()
			if C_QuestLog and C_QuestLog.SetSelectedQuest and id then C_QuestLog.SetSelectedQuest(id)
			elseif SelectQuestLogEntry and index then SelectQuestLogEntry(index) end
		end)
		Text()
	end

	-- the rewards: by quest id, then (nothing found) the selected quest's
	local function Collect(count, info, kind, into)
		local tries = id and { id, false } or { false }
		for _, qid in ipairs(tries) do
			if #into == 0 then
				local arg = qid or nil
				local okN, n = pcall(count, arg)
				n = okN and Plain(n) or nil
				if type(n) == "number" then
					for i = 1, n do
						local ok, name, icon, num, quality = pcall(info, i, arg)
						name = ok and Plain(name) or nil
						if name then
							local link
							if GetQuestLogItemLink then
								local okL, l = pcall(GetQuestLogItemLink, kind, i, arg)
								link = okL and Plain(l) or nil
							end
							into[#into + 1] = { name = name, icon = Plain(icon), count = Plain(num) or 1, quality = Plain(quality) or 1, link = link }
						end
					end
				end
			end
		end
	end
	if GetNumQuestLogChoices and GetQuestLogChoiceInfo then Collect(GetNumQuestLogChoices, GetQuestLogChoiceInfo, "choice", d.choices) end
	if GetNumQuestLogRewards and GetQuestLogRewardInfo then Collect(GetNumQuestLogRewards, GetQuestLogRewardInfo, "reward", d.items) end
	if GetQuestLogRewardMoney then
		local ok, v = pcall(GetQuestLogRewardMoney, id)
		v = ok and Plain(v) or nil
		if type(v) == "number" then d.money = v end
	end
	if GetQuestLogRewardXP then
		local ok, v = pcall(GetQuestLogRewardXP, id)
		v = ok and Plain(v) or nil
		if type(v) == "number" then d.xp = v end
	end
	return d
end

-- Where a quest is (u, v on the stitched world), from QuestieDB, for when the game's own map gives it no place: where
-- it's turned in (a finished quest), else where its objectives are (the creatures and objects it asks for, and its
-- trigger area), else where it's handed in anyway. The spawn nearest you of all of those. nil: none known.
function QL.Place(id, complete)
	local lib = _G.LibQuestieDB
	local _, zones = Deck.QDB()
	if not (lib and lib.Quest and zones and _G.FinalMapAPI and FinalMapAPI.WorldFromMap and id) then return end
	local pu, pv = Deck.Data.PlayerWorld()

	local best, bestD
	local function Spawns(list)
		if type(list) ~= "table" then return end
		for areaID, coords in pairs(list) do
			local uiMapID = zones:GetUiMapIdByAreaId(areaID)
			if uiMapID and type(coords) == "table" then
				local step = math.max(1, math.floor(#coords / 40))
				for k = 1, #coords, step do
					local c = coords[k]
					if c and c[1] and c[1] >= 0 then
						local u, v = FinalMapAPI.WorldFromMap(uiMapID, c[1] / 100, c[2] / 100)
						if u then
							local d = pu and ((u - pu) ^ 2 + (v - pv) ^ 2) or 0
							if not bestD or d < bestD then best, bestD = { u, v }, d end
						end
					end
				end
			end
		end
	end
	local function Npcs(ids)
		for _, n in ipairs(ids or {}) do
			local ok, s = pcall(lib.Npc.spawns, n)
			if ok then Spawns(s) end
		end
	end
	local function Objects(ids)
		for _, o in ipairs(ids or {}) do
			local ok, s = pcall(lib.Object.spawns, o)
			if ok then Spawns(s) end
		end
	end
	local function Finish()
		local ok, f = pcall(lib.Quest.finishedBy, id)
		if ok and type(f) == "table" then Npcs(f[1]) Objects(f[2]) end
	end

	if complete then Finish() end
	if not best then
		local ok, o = pcall(lib.Quest.objectives, id)
		if ok and type(o) == "table" then
			for _, c in ipairs(o[1] or {}) do Npcs({ c[1] }) end
			for _, c in ipairs(o[2] or {}) do Objects({ c[1] }) end
			for _, c in ipairs(o[5] or {}) do Npcs(c[1]) end      -- (kill credit: any of these creatures)
		end
		local okT, trig = pcall(lib.Quest.triggerEnd, id)
		if okT and type(trig) == "table" then Spawns(trig[2]) end
	end
	if not best then Finish() end
	if not best then
		local ok, s = pcall(lib.Quest.startedBy, id)
		if ok and type(s) == "table" then Npcs(s[1]) Objects(s[2]) end
	end
	if best then return best[1], best[2] end
end

-- Where one objective of a quest is, from QuestieDB: { { u, v, name, sub }, ... } on the stitched world (nil: unknown).
-- `o` is one of QL.Objectives(q). The creatures, objects and items the quest asks for are matched to the objective by
-- name in its text (else by position); an item is where the creatures and objects that drop it are.
local objectiveCache = {}
function QL.ObjectiveSpots(q, o)
	local lib = _G.LibQuestieDB
	local _, zones = Deck.QDB()
	if not (lib and lib.Quest and zones and _G.FinalMapAPI and FinalMapAPI.WorldFromMap and q.id and o) then return end
	local key = q.id .. ":" .. (o.idx or 0)
	if objectiveCache[key] ~= nil then return objectiveCache[key] or nil end

	local function Name(kind, id)
		local api = lib[kind]
		if not (api and api.name) then return nil end
		local ok, n = pcall(api.name, id)
		return ok and type(n) == "string" and n or nil
	end
	local function Points(list, out, label, sub)
		if type(list) ~= "table" then return end
		for areaID, coords in pairs(list) do
			local uiMapID = zones:GetUiMapIdByAreaId(areaID)
			if uiMapID and type(coords) == "table" then
				local step = math.max(1, math.floor(#coords / 30))
				for k = 1, #coords, step do
					local c = coords[k]
					if c and c[1] and c[1] >= 0 then
						local u, v = FinalMapAPI.WorldFromMap(uiMapID, c[1] / 100, c[2] / 100)
						if u then out[#out + 1] = { u = u, v = v, name = label, sub = sub } end
					end
				end
			end
		end
	end
	local function Spawns(kind, ids, out, label, sub)
		for k, id in ipairs(ids or {}) do
			if k > 8 then break end
			local ok, s = pcall(lib[kind].spawns, id)
			if ok then Points(s, out, label or Name(kind, id), sub) end
		end
	end

	-- what the quest asks for, in the database's order: { name, kind, get(out) }
	local ok, obj = pcall(lib.Quest.objectives, q.id)
	if not (ok and type(obj) == "table") then objectiveCache[key] = false return end
	local ents = {}
	for _, c in ipairs(obj[1] or {}) do
		ents[#ents + 1] = { name = Name("Npc", c[1]) or c[2], get = function(out, n) Spawns("Npc", { c[1] }, out, n, o.text) end }
	end
	for _, c in ipairs(obj[2] or {}) do
		ents[#ents + 1] = { name = Name("Object", c[1]) or c[2], get = function(out, n) Spawns("Object", { c[1] }, out, n, o.text) end }
	end
	for _, c in ipairs(obj[3] or {}) do
		ents[#ents + 1] = { name = Name("Item", c[1]) or c[2], get = function(out, n)
			local okN, npcs = pcall(lib.Item.npcDrops, c[1])
			if okN then Spawns("Npc", npcs, out, nil, n) end
			local okO, objs = pcall(lib.Item.objectDrops, c[1])
			if okO then Spawns("Object", objs, out, nil, n) end
		end }
	end
	for _, c in ipairs(obj[5] or {}) do
		ents[#ents + 1] = { name = Name("Npc", c[2]) or c[3], get = function(out, n) Spawns("Npc", c[1], out, n, o.text) end }
	end

	local pick
	local text = (o.text or ""):lower()
	for _, e in ipairs(ents) do
		if e.name and e.name ~= "" and text:find(e.name:lower(), 1, true) then pick = e break end
	end
	if not pick then pick = #ents == 1 and ents[1] or ents[o.idx or 0] end

	local out = {}
	if pick then pick.get(out, pick.name) end
	if #out == 0 then
		local okT, trig = pcall(lib.Quest.triggerEnd, q.id)           -- (an area to reach)
		if okT and type(trig) == "table" then Points(trig[2], out, trig[1], o.text) end
	end
	objectiveCache[key] = #out > 0 and out or false
	return objectiveCache[key] or nil
end

-- the quest focused in the tracker (the one the tracker and the map point at)
function QL.IsFocused(q)
	if C_SuperTrack and C_SuperTrack.GetSuperTrackedQuestID and q.id then
		local ok, id = pcall(C_SuperTrack.GetSuperTrackedQuestID)
		return ok and id == q.id
	end
	return false
end

-- focus a quest in the tracker (it's added to the tracker first if it isn't there)
function QL.Focus(q)
	if not q.id then return end
	if not QL.IsTracked(q) then QL.Toggle(q) end
	pcall(function()
		if C_SuperTrack and C_SuperTrack.SetSuperTrackedQuestID then C_SuperTrack.SetSuperTrackedQuestID(q.id) end
	end)
end

-- focus a quest, or (already focused) let go of it: only one quest is focused at a time, so focusing another one
-- is what unfocuses the first
function QL.ToggleFocus(q)
	if QL.IsFocused(q) then
		pcall(function() if C_SuperTrack and C_SuperTrack.SetSuperTrackedQuestID then C_SuperTrack.SetSuperTrackedQuestID(0) end end)
	else
		QL.Focus(q)
	end
end
