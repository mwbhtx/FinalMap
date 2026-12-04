--------------------------------------------------------------------------------
-- The quests in your log on the stitched map, from every zone and at any zoom. Blizzard's map
-- shows a zone's quests only on that zone's own map (its QuestDataProvider: MapUtil.
-- ShouldMapTypeShowQuests), so zoomed out, or over the next zone, there were none until the map
-- underneath became theirs. Here every stitched map's quests (C_QuestLog.GetQuestsOnMap) are
-- FinalMap's own icons, in the look of Blizzard's (its map legend's); the map underneath keeps
-- Blizzard's own pins for its quests (and a continent its super-tracked quest's).
--
-- In the controller view (PadView.lua) Blizzard's map is under the view, unseen, and so are its pins:
-- every quest is FinalMap's icon there, the zone Blizzard's map is on too (with "all quests" off, only
-- that zone's). A click there tracks the quest and zooms to it, but doesn't open Blizzard's quest
-- log: nothing of Blizzard's map or quest log is changed from FinalMap's code while that view is on.
-- The "!" of the quests you can start there are FinalMap's icons too: the zone Blizzard's map is on, its
-- quest lines' starts (C_QuestLine.GetAvailableQuestLines), as its own pins for them show.
--------------------------------------------------------------------------------

local _, ns = ...
local S = ns.MapStitch
local mod = ns:GetModule("worldmap")
local L = ns.L
-- (the quest log's functions: the game's, looked up as they're used)
local function G(name) return _G[name] end

mod.defaults.allQuests = true   -- the quests in your log from every zone (off: Blizzard's, the zone's own map only)
mod.defaults.ownQuestIcons = true   -- FinalMap's icons for every zone's quests, the one Blizzard's map is on too (its own pins made see-through,
                                    -- so the icons look the same wherever you pan); off: Blizzard's for that one zone, as before

local BADGE = { atlas = "UI-QuestPoi-QuestNumber", texture = "Interface\\GossipFrame\\ActiveQuestIcon", size = 22 }
local IN_PROGRESS = { atlas = "Quest-In-Progress-Icon-yellow", texture = "Interface\\GossipFrame\\IncompleteQuestIcon" }
local TURN_IN = { atlas = "UI-QuestPoi-QuestBangTurnIn", texture = "Interface\\GossipFrame\\ActiveQuestIcon" }
local FOCUSED = { atlas = "UI-QuestPoi-QuestNumber-SuperTracked", texture = "Interface\\GossipFrame\\ActiveQuestIcon", size = 22 }
local OFFER = { atlas = "QuestNormal", texture = "Interface\\GossipFrame\\AvailableQuestIcon", size = 22 }
mod.defaults.questTurnIns = "finalmap"   -- with the Questie addon too, whose "?" show: "finalmap", "questie" or "both"
mod.defaults.questScale = 1         -- quest markers at this times their own size, on top of Icon size
mod.defaults.questMarkScale = 2     -- the "?" or state mark inside a quest marker, at this times its own size
local SAME = 0.002              -- world (normalized): one quest's icons this close are one
local EVERY = 0.5               -- seconds: the quest log changes in bursts
local READ_MS = 3               -- ms a frame spent reading the zones' quests (READ_MAPS: zones a frame, with no clock)
local READ_MAPS = 3
local NONE = {}
local set, offerSet, map, maps, events
local drawn = {}                -- the quests' icons up now (Draw)
local dirty = false             -- a refresh is wanted (Soon)
local waiting = false           -- ... and on its timer
local reading                   -- the zones being read: { list, at, found, seen, ids, ... } (RefreshQuests)
local lastRead                  -- the last reading, for /finalmap status: { zones, ms, frames, worst }

-- the controller view is the map now (Blizzard's under it, unseen)
-- (and the own view in a fight, OwnView.lua: Blizzard's quest pins under it, unseen)
local function PadView() return (mod.PadViewOn and mod.PadViewOn()) or (mod.OwnViewOn and mod.OwnViewOn()) end

-- the maps the quests are read from: the stitched zones and cities (a city's quests are its zone's
-- too, at the same place: one icon, SAME)
local function Maps()
	if maps then return maps end
	maps = {}
	for _, info in ipairs(C_Map.GetMapChildrenInfo(S.WORLD, Enum.UIMapType.Zone, true) or NONE) do
		if S.Rect(info.mapID) then maps[#maps + 1] = info.mapID end
	end
	for id in pairs(S.extraRects or NONE) do maps[#maps + 1] = id end      -- (islands placed by hand: ExtraZones.lua)
	return maps
end

local areaFrame, areaFailed, areaQuest   -- (the quest-area frame below; if this client can't make one, Blizzard's own pins and areas are left alone)
local function Own() return mod.db.ownQuestIcons ~= false and not areaFailed end

--------------------------------------------------------------------------------
-- FinalMap's icons for every zone, so Blizzard's own pins for the map's zone are made see-through (and unclickable)
--------------------------------------------------------------------------------
-- a pin kept see-through while it's one of those hidden: the game sets its alpha again as the map zooms and pans
local held = setmetatable({}, { __mode = "k" })      -- pins whose SetAlpha is watched
local hidden = setmetatable({}, { __mode = "k" })    -- pins to keep see-through now

local function HidePin(pin, hide)
	if not ((pin.questID ~= nil or (pin.GetQuestID and pin:GetQuestID())) and pin.SetAlpha) then return end
	if hide then
		hidden[pin] = true
		if not held[pin] then
			held[pin] = true
			hooksecurefunc(pin, "SetAlpha", function(self, a)
				if hidden[self] and a ~= 0 then self:SetAlpha(0) end
			end)
		end
		pin:SetAlpha(0)
		if pin.EnableMouse then pin:EnableMouse(false) end
	elseif hidden[pin] then
		hidden[pin] = nil
		pin:SetAlpha(1)
		if pin.EnableMouse then pin:EnableMouse(true) end
	end
end

-- every pin of the game's on the map: those its list gives, and those on its canvas. The list leaves some out on this
-- client (a quest's QuestPinTemplate, seen on screen and not in it)
local function StockPins()
	local pins = {}
	if map.EnumerateAllPins then
		for pin in map:EnumerateAllPins() do pins[pin] = true end
	end
	local canvas = map.GetCanvas and map:GetCanvas()
	if canvas then
		for _, child in ipairs({ canvas:GetChildren() }) do
			if child.pinTemplate then pins[child] = true end       -- (FinalMap's own frames there have none)
		end
	end
	return pins
end

local function HideStockPins()
	if not map then return end
	local hide = Own() and mod.IsStitched() and not PadView()
	pcall(function()
		for pin in pairs(StockPins()) do
			-- (each on its own: one that fails doesn't leave the rest showing)
			pcall(HidePin, pin, hide)
		end
	end)
end

--------------------------------------------------------------------------------
-- A quest's area, shaded as Blizzard's map does for its own icons (its QuestPOIFrame, here FinalMap's own): the one
-- pointed at, else the focused one. On the canvas over the quest's zone, over the art and under the icons.
--------------------------------------------------------------------------------
local hoverQ, hoverM, focusQ, focusM
local holdQ, holdM                -- the quest whose page is open: lit as if pointed at, until the page closes

local areaDrawOk, areaDrawErr
local function DrawAreaNow(f, questID)
	f:GetParent():GetRect()
	f:GetRect()
	pcall(f.DrawNone, f)
	local ok, err = pcall(f.DrawBlob, f, questID, true)
	areaDrawOk, areaDrawErr = ok, err
	return ok
end

local nativeOn = false        -- the game's own area is up for the quest pointed at (NativeHover): ours stays down
local function ShowAreaNow()
	local questID, mapID = hoverQ, hoverM
	if not questID then questID, mapID = holdQ, holdM end
	if not questID then questID, mapID = focusQ, focusM end
	-- (a quest with objective dots on the map has no area: Deck/Dots.lua)
	if mod.DotsCover and mod.DotsCover(questID) then questID = nil end
	-- (the zone the game's own map is on draws the focused quest's area itself, and the pointed-at one's by NativeHover)
	if nativeOn or (mapID and mapID == (mod.HostMap and mod.HostMap())) then questID = nil end
	local canvas = map and map.GetCanvas and map:GetCanvas()
	local root = S.Roots and (S.Roots())
	local l, r, t, b
	if mapID then l, r, t, b = S.Rect(mapID) end
	local f = areaFrame
	if not (questID and l and root and canvas and Own() and mod.IsStitched() and map:IsShown() and not PadView()) then
		if f then pcall(f.DrawNone, f) f:Hide() end
		areaQuest = nil
		return
	end
	if not f then
		if areaFailed then return end
		local ok, made = pcall(CreateFrame, "QuestPOIFrame", nil, canvas)
		if not ok or not made or not made.DrawBlob then areaFailed = true return end
		-- (Blizzard's look for them: its QuestBlobDataProvider's)
		pcall(made.SetFillTexture, made, "Interface\\WorldMap\\UI-QuestBlob-Inside")
		pcall(made.SetBorderTexture, made, "Interface\\WorldMap\\UI-QuestBlob-Outside")
		pcall(made.SetMaskTexture, made, "Interface\\WorldMap\\UI-QuestBlob-Mask")
		pcall(made.SetFillAlpha, made, 128)
		pcall(made.SetBorderAlpha, made, 192)
		pcall(made.SetBorderScalar, made, 1.0)
		made:EnableMouse(false)
		areaFrame, f = made, made
	end
	f:SetFrameLevel((S.artTop or (canvas:GetFrameLevel() + 80)) + 1)
	local W, H = S.Size()
	f:ClearAllPoints()
	f:SetPoint("TOPLEFT", root, "TOPLEFT", l * W, -t * H)
	f:SetSize((r - l) * W, (b - t) * H)
	if f.SetMapID then pcall(f.SetMapID, f, mapID) end
	f:SetAlpha(1)
	f:Show()
	if DrawAreaNow(f, questID) then areaQuest = questID else f:Hide() areaQuest = nil return end
	-- (the game lays the frame out a moment after it's placed and shown, and the area is worked out from that place: drawn in
	-- the same instant it can come out empty, and then nothing draws it again. So it's drawn again over the next frames)
	for _, delay in ipairs({ 0, 0.05, 0.2 }) do
		C_Timer.After(delay, function()
			if areaFrame and areaQuest == questID and areaFrame:IsShown() then DrawAreaNow(areaFrame, questID) end
		end)
	end
end

-- the quest's own icon on the map, marked while its area is shown: the turning tail of the group's dots
local RING_SCALE = 1.05         -- the trail's width, times the icon's: it runs just outside the badge
local glowPin
local LitLook                   -- (the icon's gold look, on or back to its own: set below, with the other looks)
local function ShowRing(pin, on)
	if not pin.Ring then return end
	pin.Ring:Hide()                  -- (no still ring here: only the tail going round)
	pin.Spin:SetShown(on)
	if on and not pin.SpinTurn:IsPlaying() then pin.SpinTurn:Play() end
end
local function GlowPin(id)
	local target
	if id then
		for _, pin in ipairs(drawn) do
			if pin.data and pin.data.id == id then
				target = pin.fmLead or pin        -- (merged into another's icon: that one is marked, where it is)
				break
			end
		end
	end
	if glowPin and glowPin ~= target then
		ShowRing(glowPin, false)
		if LitLook then LitLook(glowPin, false) end
	end
	glowPin = target
	if not target then return end
	if mod.SpinRing then mod.SpinRing(target, target:GetWidth() * RING_SCALE - 4) end
	if not (target.Spin and target.Spin:IsShown() and target.SpinTurn:IsPlaying()) then ShowRing(target, true) end
	if LitLook then LitLook(target, true) end
end

-- Pointing at a quest as the game's own map does: its own pin for the quest (made see-through here, but still there) is
-- told the pointer is on it, which is what makes the game shade the quest's area. Its tooltip is put away at once.
-- Only the zone the game's map is on has such pins.
local nativePin
local function NativeHover(id)
	if nativePin then
		local p = nativePin
		nativePin = nil
		pcall(function() if p.OnMouseLeave then p:OnMouseLeave() end end)
	end
	if not (id and map and map.EnumerateAllPins) then return false end
	local found
	pcall(function()
		for pin in map:EnumerateAllPins() do
			if pin.questID == id and pin.OnMouseEnter then found = pin break end
		end
	end)
	if not found then return false end
	local ok = pcall(found.OnMouseEnter, found)
	GameTooltip:Hide()
	if not ok then return false end
	nativePin = found
	return true
end

-- The game's own area on the zone its map is on (its QuestBlobPin: the focused quest's, or the one pointed at):
-- unseen while the quest it would be for has objective dots (Deck/Dots.lua)
local blobHidden = setmetatable({}, { __mode = "k" })
local function HideStockAreas()
	if not (map and map.EnumeratePinsByTemplate) then return end
	local id = hoverQ or holdQ
	if not id and C_SuperTrack and C_SuperTrack.GetSuperTrackedQuestID then id = C_SuperTrack.GetSuperTrackedQuestID() end
	if id == 0 then id = nil end
	local hide = mod.db.dotsMap and mod.IsStitched() and (not id or (mod.DotsCover and mod.DotsCover(id))) and true or false
	pcall(function()
		for pin in map:EnumeratePinsByTemplate("QuestBlobPinTemplate") do
			if hide then
				blobHidden[pin] = true
				pin:SetAlpha(0)
			elseif blobHidden[pin] then
				blobHidden[pin] = nil
				pin:SetAlpha(1)
			end
		end
	end)
end

local function HoverArea(id, mapID)
	hoverQ, hoverM = id, id and mapID or nil
	local lit = hoverQ or holdQ                    -- (pointing at nothing: the quest whose page is open stays lit)
	GlowPin(lit)
	if mod.DotsHighlight then mod.DotsHighlight(lit) end
	local covered = mod.DotsCover and mod.DotsCover(lit)
	nativeOn = NativeHover(not covered and lit or nil) and true or false
	ShowAreaNow()
	if not InCombatLockdown() then HideStockAreas() end
end

-- the dots changed: which quests have an area follows
function mod.RefreshQuestAreas()
	if not (map and map:IsShown()) then return end
	ShowAreaNow()
	if not InCombatLockdown() then HideStockAreas() end
end

-- a quest kept lit (its area shaded, its icon glowing) while its page is open, whatever else is pointed at; nil: let go
function mod.QuestHold(id)
	holdQ, holdM = nil, nil
	if id then
		for _, pin in ipairs(drawn) do
			if pin.data and pin.data.id == id then holdQ, holdM = id, pin.data.map break end
		end
		if not holdQ then holdQ = id end            -- (its icon isn't up yet: found when the icons are drawn)
	end
	HoverArea(hoverQ, hoverM)
end

local function FocusArea(id, mapID)
	focusQ, focusM = id, id and mapID or nil
	ShowAreaNow()
end

-- a pan or zoom: the area is drawn again for where the map is now (the game works its place out as it next lays out)
if S.viewHooks then
	tinsert(S.viewHooks, function()
		if areaFrame and areaFrame:IsShown() and areaQuest then DrawAreaNow(areaFrame, areaQuest) end
	end)
end

-- for Deck/UI.lua's quest list: pointing at a quest there shades its area, as pointing at its icon does
function mod.QuestHoverArea(id)
	if not id then return HoverArea(nil) end
	for _, pin in ipairs(drawn) do
		if pin.data and pin.data.id == id then return HoverArea(id, pin.data.map) end
	end
end

local function Enter(pin)
	local q = pin.data
	if not q then return end
	GameTooltip:SetOwner(pin, "ANCHOR_RIGHT")
	local title = C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(q.id)
	-- (its level and difficulty colour, "[39+] ", as Blizzard's own quest pins show it: their
	-- QuestPinMixin:OnMouseEnter, WoW Forever's DifficultyUtil)
	local decorate = G("SetQuestTitleLevelAndDifficultyColor")
	if title and decorate then title = decorate(q.id, title) end
	GameTooltip:SetText(title or "?", 1, 0.82, 0)
	local index = C_QuestLog.GetLogIndexForQuestID and C_QuestLog.GetLogIndexForQuestID(q.id)
	if q.complete then
		GameTooltip:AddLine(_G.QUEST_WATCH_QUEST_READY or L["Completed"], 0.5, 0.95, 0.4)
	elseif index and G("GetNumQuestLeaderBoards") and G("GetQuestLogLeaderBoard") then
		for i = 1, G("GetNumQuestLeaderBoards")(index) or 0 do
			local text, _, finished = G("GetQuestLogLeaderBoard")(i, index)
			if text and not finished then GameTooltip:AddLine((_G.QUEST_DASH or "- ") .. text, 1, 1, 1, true) end
		end
	end
	if pin.fmOthers then
		GameTooltip:AddLine(" ")
		for _, other in ipairs(pin.fmOthers) do
			local name = C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(other.id) or "?"
			if decorate then name = decorate(other.id, name) end
			GameTooltip:AddLine("+ " .. name .. (other.complete and ("  |cff80f070" .. L["Completed"] .. "|r") or ""), 1, 0.82, 0)
		end
	end
	GameTooltip:AddLine(pin.fmOthers and L["Click: zoom in until they're apart"]
		or (PadView() or (map and map.IsMaximized and map:IsMaximized())) and L["Click: track this quest and zoom to it"]
		or L["Click: track this quest, zoom to it and show it in the quest log"], 0.6, 0.6, 0.6)
	GameTooltip:Show()
	-- (the controller view: the quest's area, as Blizzard's map shows it for its own icons: PadView.lua)
	if PadView() then
		if mod.PadQuestArea then mod.PadQuestArea(q.id, q.map) end
	else
		HoverArea(q.id, q.map)
	end
end

local function Leave()
	GameTooltip_Hide()
	if mod.PadQuestArea then mod.PadQuestArea(nil) end
	HoverArea(nil)
end

-- The controller view: the focused (super-tracked) quest's icon in Blizzard's look for it (gold), and
-- its area shown while no other quest is hovered (PadView.lua), as Blizzard's map shows its own. (The
-- usual map has Blizzard's own icons and areas for this: left as it is)
local focusTint                 -- (a client without the gold atlas: the badge tinted gold instead)
local focusedPin                -- the one of them in the focused look (Focus)
-- one icon in a look: the badge, or the focused quest's gold one
local function Style(pin, on)
	local look = on and FOCUSED or BADGE
	pin.look = look
	S.Look(pin.Icon, look)
	S.Look(pin.Highlight, look)
	if on and focusTint then pin.Icon:SetVertexColor(1, 0.82, 0) else pin.Icon:SetVertexColor(1, 1, 1) end
end

LitLook = function(pin, on)
	Style(pin, on or pin == focusedPin)
end

local function Focus()
	if not set or not (PadView() or Own()) then return end
	if focusTint == nil then
		focusTint = not (C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(FOCUSED.atlas))
	end
	local tracked = C_SuperTrack and C_SuperTrack.GetSuperTrackedQuestID and C_SuperTrack.GetSuperTrackedQuestID()
	local found
	if tracked then
		for _, pin in ipairs(drawn) do
			if pin.data and pin.data.id == tracked then found = pin break end
		end
	end
	if found ~= focusedPin then
		if focusedPin then Style(focusedPin, false) end
		if found then Style(found, true) end
		focusedPin = found
	end
	if PadView() then
		if mod.PadQuestFocus then mod.PadQuestFocus(found and tracked or nil, found and found.data.map or nil) end
	else
		FocusArea(found and tracked or nil, found and found.data.map or nil)
	end
end

-- a quest you can start: its name, and the quest line it begins (the game's own words)
local function EnterOffer(pin)
	local q = pin.data
	if not q then return end
	GameTooltip:SetOwner(pin, "ANCHOR_RIGHT")
	GameTooltip:SetText(q.name or "?", 1, 0.82, 0)
	if q.line and q.line ~= "" and q.line ~= q.name then GameTooltip:AddLine(q.line, 0.6, 0.6, 0.6) end
	GameTooltip:Show()
end

-- a click: the quest tracked (as Blizzard's own quest icons do), the view in on it, and on the windowed
-- map its details in the quest log beside it, opened if it was closed. Not full screen: Blizzard's
-- details call takes the map out of full screen into the windowed map with its log. Never in combat:
-- opening the log lays the window out again
local ZOOM_TO = 6
local OVERLAP = 0.7             -- two icons nearer than this share of an icon's width are one (Merge, below)

-- an icon standing for several quests: in until they're all apart, centred among them. false when no further in
-- would part any (they're at one spot, or the view is as far in as it goes): the click is then an ordinary one
local function ZoomApart(pin)
	local _, _, zoom = mod.ViewNow()
	local x, y = pin:GetCenter()
	if not (zoom and x) then return false end
	local group = { pin }
	for _, other in ipairs(drawn) do
		if other.fmLead == pin and other.data and other.data.id ~= pin.data.id then group[#group + 1] = other end
	end
	local factor = 1                -- how much further in parts the nearest two that can be parted
	local u0, v0, u1, v1 = pin.u, pin.v, pin.u, pin.v
	for i, a in ipairs(group) do
		u0, v0, u1, v1 = math.min(u0, a.u), math.min(v0, a.v), math.max(u1, a.u), math.max(v1, a.v)
		local ax, ay = a:GetCenter()
		for j = i + 1, #group do
			local b = group[j]
			local bx, by = b:GetCenter()
			if ax and bx and a.data.id ~= b.data.id then
				local scale = a:GetEffectiveScale()
				local apart = math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2) * scale
				if apart > 0.5 then factor = math.max(factor, a:GetWidth() * scale * OVERLAP / apart) end
			end
		end
	end
	local target = math.min(zoom * factor * 1.2, mod.db.maxZoom)
	-- (never so far in that one of them is off the view: the ones still together are parted by another click)
	local hu, hv = mod.ViewHalfExtents(1)
	if u1 > u0 then target = math.min(target, hu * 0.8 / ((u1 - u0) / 2)) end
	if v1 > v0 then target = math.min(target, hv * 0.8 / ((v1 - v0) / 2)) end
	if factor <= 1 or target <= zoom * 1.05 then return false end
	mod.Glide((u0 + u1) / 2, (v0 + v1) / 2, target)
	GameTooltip_Hide()
	return true
end

local function Click(pin)
	local q = pin.data
	if not q then return end
	if pin.fmOthers and ZoomApart(pin) then return end
	if C_SuperTrack and C_SuperTrack.SetSuperTrackedQuestID then
		if C_QuestLog.AddQuestWatch and not (C_QuestLog.GetQuestWatchType and C_QuestLog.GetQuestWatchType(q.id)) then
			pcall(C_QuestLog.AddQuestWatch, q.id)
		end
		C_SuperTrack.SetSuperTrackedQuestID(q.id)
	end
	Focus()                                         -- (at once: the redraw the event asks for comes later)
	if S.GlideToWorld then S.GlideToWorld(pin.u, pin.v, ZOOM_TO) end
	-- (the controller view: Blizzard's quest log is left as it is, as a dungeon's map is: its details
	-- would set the pad's buttons from FinalMap's code)
	if PadView() then return end
	-- (in combat with the gamepad's UI, Blizzard's quest details would set the pad's buttons from
	-- FinalMap's code, which combat blocks: they wait, as a dungeon's map does)
	if mod.PadWaits and mod.PadWaits() then return end
	local log = map and map.QuestLog
	local details = G("QuestMapFrame_ShowQuestDetails")
	if not log or not details or (map.IsMaximized and map:IsMaximized()) then return end
	if not log:IsShown() and not InCombatLockdown() and map.HandleUserActionOpenSidePanel then
		map:HandleUserActionOpenSidePanel()
		if map.SidePanelToggle and map.SidePanelToggle.Refresh then map.SidePanelToggle:Refresh() end
	end
	if log:IsShown() then details(q.id) end
end

--------------------------------------------------------------------------------
-- Icons that would cover one another are merged: one stays, with how many quests are there, its tooltip naming the
-- others; they're apart again once the view is far enough in. Worked out from where the icons are on screen
--------------------------------------------------------------------------------
local function Unmerge()
	for _, pin in ipairs(drawn) do
		if pin.fmMerged or pin.fmYield then pin:SetAlpha(1) pin:EnableMouse(true) pin.fmMerged, pin.fmYield = nil, nil end
		pin.fmOthers, pin.fmLead = nil, nil
		if pin.fmCount then pin.fmCount:Hide() end
	end
end

-- which of them stays: the focused one, then one to turn in. (Never by what is pointed at: the icon stays put)
local function Rank(pin)
	if pin == focusedPin then return 2 end
	return pin.data and pin.data.complete and 1 or 0
end

-- a turn-in icon of ours standing down for Questie's (db.questTurnIns "questie"), or back
local function Yield(pin, on)
	if on == (pin.fmYield == true) then return end
	pin.fmYield, pin.fmMerged = on or nil, nil
	pin:SetAlpha(on and 0 or 1)
	pin:EnableMouse(not on)
	if on then
		pin.fmOthers, pin.fmLead = nil, nil
		if pin.fmCount then pin.fmCount:Hide() end
	end
end

local function Merge()
	local theirs = NONE
	if mod.SortQuestieTurnIns then
		local ours = {}
		for _, pin in ipairs(drawn) do
			if pin.data and pin.data.complete and pin:IsVisible() then ours[pin.data.id] = true end
		end
		theirs = mod.SortQuestieTurnIns(ours)
	end
	local order = {}
	for _, pin in ipairs(drawn) do
		local x, y = pin:GetCenter()
		Yield(pin, mod.db.questTurnIns == "questie" and pin.data ~= nil and pin.data.complete and theirs[pin.data.id] == true)
		if x and pin.data and not pin.fmYield then
			local scale = pin:GetEffectiveScale()
			order[#order + 1] = { pin = pin, x = x * scale, y = y * scale, size = pin:GetWidth() * scale, rank = Rank(pin) }
		end
	end
	table.sort(order, function(a, b)
		if a.rank ~= b.rank then return a.rank > b.rank end
		return a.pin.data.id < b.pin.data.id           -- (the same one stays from one look to the next)
	end)
	local leaders = {}
	for _, o in ipairs(order) do
		local into
		for _, l in ipairs(leaders) do
			local dx, dy, near = o.x - l.x, o.y - l.y, o.size * OVERLAP
			if dx * dx + dy * dy < near * near then into = l break end
		end
		if into then
			local id = o.pin.data.id
			if id ~= into.pin.data.id and not into.ids[id] then
				into.ids[id] = true
				into.others[#into.others + 1] = o.pin.data
			end
		else
			o.ids, o.others = {}, {}
			leaders[#leaders + 1] = o
		end
		local pin, merged = o.pin, into ~= nil
		pin.fmLead = into and into.pin or nil
		if merged ~= (pin.fmMerged == true) then
			pin.fmMerged = merged or nil
			pin:SetAlpha(merged and 0 or 1)
			pin:EnableMouse(not merged)
		end
		if merged then
			pin.fmOthers = nil
			if pin.fmCount then pin.fmCount:Hide() end
		end
	end
	for _, l in ipairs(leaders) do
		local pin, n = l.pin, #l.others
		pin.fmOthers = n > 0 and l.others or nil
		if n > 0 and not pin.fmCount then
			pin.fmCount = pin:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
			pin.fmCount:SetPoint("CENTER", pin, "TOPRIGHT", -2, -2)
		end
		if pin.fmCount then
			pin.fmCount:SetText(n + 1)
			pin.fmCount:SetShown(n > 0)
		end
	end
	GlowPin(hoverQ or holdQ)                 -- (which icon stands for it can change as the view does)
end

-- the state mark over a pin's badge (made once: pins are pooled, and this set's are only ever quests)
local function Mark(pin, complete)
	if not pin.questMark then
		pin.questMark = pin:CreateTexture(nil, "OVERLAY")
		pin.questMark:SetPoint("CENTER")
	end
	local m, size = pin.questMark, BADGE.size * 0.6 * (mod.db.questMarkScale or 1)
	m:SetSize(size, size)
	S.Look(m, complete and TURN_IN or IN_PROGRESS)
	m:Show()
end

-- the controller view's "!": the quests you can start in the zone Blizzard's map is on (its quest
-- lines' pins, unseen under the view, show the same); not those in your log (drawn above), nor
-- another floor's, nor a hidden one
local function Offers(ids)
	local zone = map and map.GetMapID and map:GetMapID()
	if not (offerSet and zone and S.Rect(zone) and C_QuestLine and C_QuestLine.GetAvailableQuestLines) then return end
	S.SetPinSetOn(offerSet, true)
	local same = Enum.QuestLineFloorLocation and Enum.QuestLineFloorLocation.Same or 2
	local seen = {}
	for _, q in ipairs(C_QuestLine.GetAvailableQuestLines(zone) or NONE) do
		local id = q.questID
		if id and q.x and q.y and not q.isHidden and not q.inProgress and not ids[id] and not seen[id]
			and (q.floorLocation == nil or q.floorLocation == same) then
			seen[id] = true
			local u, v = mod.ToWorld(zone, q.x, q.y)
			local pin = S.AddPin(offerSet, u, v, OFFER, { id = id, name = q.questName, line = q.questLineName })
			pin:SetScript("OnEnter", EnterOffer)
			pin:SetScript("OnLeave", GameTooltip_Hide)
		end
	end
end

-- Reading the zones' quests is a call into the game for every stitched zone and city (C_QuestLog.
-- GetQuestsOnMap: dozens of them), and it all landed in one frame half a second after every opening of
-- the map, again after each burst of quest log updates while it was open (and once more after it
-- closed, if one was still waiting). So: the zones are read a few a frame (READ_MS), and the icons are
-- put up together once every zone is in, those on the map staying until then. The map closed, they're
-- still read as the log changes, and kept: put up the moment it next opens, not a second or so after
-- (ReadClosed). /finalmap status says what the last reading cost.

-- one zone's quests into the reading `r`
local function ReadMap(r, mapID)
	if mapID == r.host and not r.own then return end
	local have = G("HaveQuestData")
	for _, q in ipairs(C_QuestLog.GetQuestsOnMap(mapID) or NONE) do
		local id = q.questID
		if id and q.x and q.y and not q.isMapIndicatorQuest and (not have or have(id))
			and not (r.continent and id == r.tracked and not r.own) then
			local u, v = mod.ToWorld(mapID, q.x, q.y)
			local key = u and (id .. ":" .. math.floor(u / SAME) .. ":" .. math.floor(v / SAME))
			local onHost = u and r.hostQuests[id] and r.hl and u >= r.hl and u <= r.hr and v >= r.ht and v <= r.hb
			if key and not r.seen[key] and not onHost then
				r.seen[key] = true
				r.ids[id] = true
				r.found[#r.found + 1] = { u, v, id, C_QuestLog.IsComplete and C_QuestLog.IsComplete(id) or false, mapID }
			end
		end
	end
end

-- every zone read: the icons, all at once
local function Draw(r)
	if offerSet then
		S.ClearPinSet(offerSet)
		S.SetPinSetOn(offerSet, false)
	end
	if focusedPin then Style(focusedPin, false) focusedPin = nil end   -- (its tint: AddPin keeps it)
	Unmerge()
	S.ClearPinSet(set)
	wipe(drawn)
	set.scale = mod.db.questScale or 1
	if offerSet then offerSet.scale = set.scale end
	for _, f in ipairs(r.found) do
		local pin = S.AddPin(set, f[1], f[2], BADGE, { id = f[3], complete = f[4], map = f[5] })
		Mark(pin, f[4])
		ShowRing(pin, false)                          -- (pooled pins: a ring left from another quest goes out)
		pin.Highlight:Hide()                          -- (the ring marks the one pointed at: no brightening too)
		pin:SetScript("OnEnter", Enter)
		pin:SetScript("OnLeave", Leave)
		pin.OnClick = Click
		drawn[#drawn + 1] = pin
	end
	Focus()
	HideStockPins()
	Merge()
	if holdQ then
		for _, pin in ipairs(drawn) do
			if pin.data and pin.data.id == holdQ then holdM = pin.data.map break end
		end
	end
	HoverArea(hoverQ, hoverM)                      -- (the glow of a pin from before is gone with it: lit again)
	if r.pad then Offers(r.ids) end
	if mod.SyncDots then mod.SyncDots() end        -- (the map's built by now: Deck/Dots.lua)
end

local Soon
local ready                     -- a reading made with the map closed, put up as it opens
local stale = false             -- ... or one still wanted
local closedWaiting = false
local reader = CreateFrame("Frame")
reader:Hide()
reader:SetScript("OnUpdate", function(self)
	local r = reading
	if not r then self:Hide() return end
	local list, n = r.list, 0
	local t0 = debugprofilestop and debugprofilestop()
	while r.at <= #list do
		local mapID = list[r.at]
		r.at, n = r.at + 1, n + 1
		local ok, err = pcall(ReadMap, r, mapID)
		if not ok then                               -- (a client difference: said once, the icons left as they are)
			reading = nil
			self:Hide()
			geterrorhandler()(err)
			return
		end
		if t0 and debugprofilestop() - t0 >= READ_MS or not t0 and n >= READ_MAPS then break end
	end
	r.frames = r.frames + 1
	if t0 then
		local ms = debugprofilestop() - t0
		r.ms, r.worst = r.ms + ms, math.max(r.worst, ms)
	end
	if r.at <= #list then return end
	reading = nil
	self:Hide()
	lastRead = { zones = #list, ms = r.ms, frames = r.frames, worst = r.worst }
	if r.closed and not map:IsShown() then ready, stale = r, false return end
	Draw(r)
	if dirty then Soon() end                        -- (the quest log changed while it was read: once more)
end)

-- the zone (uiMapID) the map shows a quest's own icon in, if it has one up
function mod.QuestMapFor(id)
	for _, pin in ipairs(drawn) do
		if pin.data and pin.data.id == id and pin.data.map then return pin.data.map end
	end
end

-- for /fmdeck area: whether the quest-area frame could be made, and where it is
function mod.QuestAreaStatus()
	local canvas = map and map.GetCanvas and map:GetCanvas()
	local root = S.Roots and (S.Roots())
	local rect = "-"
	if areaFrame and areaFrame.GetRect then
		local l, b, w, h = areaFrame:GetRect()
		if l then rect = ("%.0f,%.0f %.0fx%.0f"):format(l, b, w, h) end
	end
	return ("quest areas: frame %s%s, failed %s, showing quest %s (hover %s, focus %s); FinalMap quest icons %s; canvas %s, art root %s; last draw %s %s; frame %s level %s"):format(
		areaFrame and "made" or "not made", areaFrame and (areaFrame:IsShown() and " (shown)" or " (hidden)") or "", tostring(areaFailed),
		tostring(areaQuest), tostring(hoverQ), tostring(focusQ), Own() and "on" or "off",
		canvas and "yes" or "no", root and "yes" or "no", tostring(areaDrawOk), tostring(areaDrawErr or ""),
		rect, areaFrame and tostring(areaFrame:GetFrameLevel()) or "-")
end

-- for /finalmap status: what the last reading of the zones' quests cost
function mod.QuestsStatus()
	if not lastRead then return "Quests from every zone: not read yet." end
	return ("Quests from every zone: %d zones read in %.0f ms over %d frames (the longest %.1f ms)%s."):format(
		lastRead.zones, lastRead.ms, lastRead.frames, lastRead.worst, reading and "; reading again now" or "")
end

-- the map closed: the same reading, kept for its opening. Only for FinalMap's own icons on every zone (the
-- others depend on the map Blizzard's is on, known once it's open)
local function ClosedReads()
	return S.IsBuilt() and mod.db.allQuests ~= false and Own() and not PadView() and C_QuestLog.GetQuestsOnMap ~= nil
		and not (GetCVarBool and not GetCVarBool("questPOI"))
end

-- what was read with the map closed, put up (the map open)
local function Put()
	local r = ready
	if not (r and map and map:IsShown()) then return end
	ready = nil
	if set and ClosedReads() then Draw(r) end
end

function mod:RefreshQuests()
	Put()                                           -- (first: the opening's own refresh can come before Opened)
	dirty, stale = false, false
	reading = nil                                   -- (one under way was for how things were)
	reader:Hide()
	if not set and S.IsBuilt() then set = S.PinSet("quests", 1, 5) end   -- (built as the map first opens)
	if not set then return end
	if not offerSet and S.IsBuilt() then offerSet = S.PinSet("questoffers", 1, 4) end   -- (under the quests' icons)
	-- (and as Blizzard's own quests: not with the map's Quest Objectives off, its questPOI)
	local pad = PadView()
	local all = mod.db.allQuests ~= false
	local on = (all or pad) and (mod.IsStitched() or pad) and C_QuestLog.GetQuestsOnMap ~= nil
		and not (GetCVarBool and not GetCVarBool("questPOI"))
	S.SetPinSetOn(set, on)
	if not on then                                  -- (off: gone at once)
		if offerSet then
			S.ClearPinSet(offerSet)
			S.SetPinSetOn(offerSet, false)
		end
		if focusedPin then Style(focusedPin, false) focusedPin = nil end
		Unmerge()
		S.ClearPinSet(set)
		wipe(drawn)
		HideStockPins()
		if PadView() then
			if mod.PadQuestFocus then mod.PadQuestFocus(nil) end   -- (no icons: no focused quest's area either)
		else
			FocusArea(nil)
		end
		return
	end
	-- the controller view with "all quests" off: the zone (or city) Blizzard's map is on, whose quests
	-- no pin of Blizzard's shows there
	local list = Maps()
	if pad and not all then
		local zone = map and map.GetMapID and map:GetMapID()
		list = zone and S.Rect(zone) and { zone } or NONE
	end
	-- the map underneath: Blizzard draws its quests (a continent, only the super-tracked one). Not under the
	-- controller view, nor the own view in a fight: its pins are there unseen, so its quests are FinalMap's too
	local host = not pad and mod.HostMap() or nil
	local hostInfo = host and C_Map.GetMapInfo(host)
	local continent = hostInfo and hostInfo.mapType == Enum.UIMapType.Continent
	local tracked = C_SuperTrack and C_SuperTrack.GetSuperTrackedQuestID and C_SuperTrack.GetSuperTrackedQuestID()
	local hostQuests = {}
	if host and not continent and not Own() then
		for _, q in ipairs(C_QuestLog.GetQuestsOnMap(host) or NONE) do hostQuests[q.questID] = true end
	end
	local hl, hr, ht, hb
	if host then hl, hr, ht, hb = S.Rect(host) end
	-- (the zones read over the next frames, the icons put up once all are in: the reader, above)
	reading = { list = list, at = 1, found = {}, seen = {}, ids = {}, pad = pad, host = host, hostQuests = hostQuests, own = Own(),
		continent = continent, tracked = tracked, hl = hl, hr = hr, ht = ht, hb = hb, ms = 0, frames = 0, worst = 0 }
	reader:Show()
end

-- (a burst of quest log updates: one refresh)
Soon = function()
	dirty = true
	if waiting then return end
	waiting = true
	C_Timer.After(EVERY, function()
		waiting = false
		-- (the map closed meanwhile: it's read as it next opens; a reading under way: again once it's done)
		if dirty and not reading and map and map:IsShown() then mod:RefreshQuests() end
	end)
end

local function ReadClosed()
	if not ClosedReads() then return end
	if not set then set = S.PinSet("quests", 1, 5) end
	if not offerSet then offerSet = S.PinSet("questoffers", 1, 4) end
	ready = nil
	reading = { list = Maps(), at = 1, found = {}, seen = {}, ids = {}, hostQuests = {}, own = true, closed = true,
		ms = 0, frames = 0, worst = 0 }
	reader:Show()
end

local function ClosedSoon()
	stale = true
	if closedWaiting then return end
	closedWaiting = true
	C_Timer.After(1, function()
		closedWaiting = false
		if stale and not map:IsShown() then ReadClosed() end
	end)
end

-- the map opening: what was read while it was closed goes up at once; still to be read, it's started now
local function Opened()
	if stale then mod:RefreshQuests() return end
	Put()
	Soon()                                          -- (and read again, in case the game moved one as it opened)
end

function mod:SetupQuests(worldMap)
	map = worldMap
	if events then return end                   -- (once: its events and hooks)
	events = CreateFrame("Frame")
	for _, e in ipairs({ "QUEST_LOG_UPDATE", "QUEST_POI_UPDATE", "QUEST_WATCH_LIST_CHANGED", "SUPER_TRACKING_CHANGED", "CVAR_UPDATE", "QUESTLINE_UPDATE", "ZONE_CHANGED_NEW_AREA" }) do
		pcall(events.RegisterEvent, events, e)
	end
	events:SetScript("OnEvent", function(_, event, cvar)
		if event == "CVAR_UPDATE" and cvar ~= "questPOI" then return end
		if map:IsShown() then
			Soon()
			C_Timer.After(0.2, HideStockPins)
		else
			ClosedSoon()
		end
	end)
	hooksecurefunc(map, "OnMapChanged", Soon)
	-- (Blizzard's own quest pins, made see-through, are made again as its map lays them out)
	hooksecurefunc(map, "OnMapChanged", function() C_Timer.After(0, HideStockPins) end)
	if map.RefreshAllDataProviders then
		hooksecurefunc(map, "RefreshAllDataProviders", function() C_Timer.After(0, HideStockPins) end)
	end
	map:HookScript("OnShow", Opened)
	-- (the game puts its pins up, or back, at times none of the above says: looked at a few times a second while the
	-- map's open. Not in combat, where touching some of them is refused)
	local watch, since = CreateFrame("Frame", nil, map), 0
	local mergeSince = 0
	watch:SetScript("OnUpdate", function(_, elapsed)
		mergeSince = mergeSince + elapsed
		if mergeSince >= 0.1 then mergeSince = 0 Merge() end          -- (a zoom brings icons together or apart)
		since = since + elapsed
		if since < 0.2 then return end
		since = 0
		if not InCombatLockdown() then
			HideStockPins()
			HideStockAreas()
		end
	end)
	-- (closed: read once more for its next opening, in case something was still being read or waited for)
	map:HookScript("OnHide", ClosedSoon)
	map:HookScript("OnHide", function() if mod.RestoreQuestieTurnIns then mod.RestoreQuestieTurnIns() end end)
end

-- (FinalMap) where a quest of your log is on the stitched world now: u, v of its icon on the map, nil when it has
-- none shown (Deck/UI.lua's quest list takes the map there)
-- Where a quest is on the stitched world (u, v), for the quest page's "Show on map". The icon drawn for it, if there
-- is one; else the game's next waypoint for it; else the zones' own quest lists, read until it's in one (a quest you
-- can turn in is where it's turned in). nil where the game gives it no place.
function mod.QuestPinFor(id)
	for _, pin in ipairs(drawn) do
		if pin.data and pin.data.id == id and pin.u then return pin.u, pin.v end
	end
	if C_QuestLog and C_QuestLog.GetNextWaypoint then
		local ok, mapID, x, y = pcall(C_QuestLog.GetNextWaypoint, id)
		if ok and mapID and x and y then
			local u, v = mod.ToWorld(mapID, x, y)
			if u then return u, v end
		end
	end
	if C_QuestLog and C_QuestLog.GetQuestsOnMap then
		for _, mapID in ipairs(Maps()) do
			local ok, list = pcall(C_QuestLog.GetQuestsOnMap, mapID)
			if ok and list then
				for _, q in ipairs(list) do
					if q.questID == id and q.x and q.y then
						local u, v = mod.ToWorld(mapID, q.x, q.y)
						if u then return u, v end
					end
				end
			end
		end
	end
end
