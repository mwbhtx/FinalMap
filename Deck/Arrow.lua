--------------------------------------------------------------------------------
-- Arrow: a waypoint arrow on the screen, for whatever the trail is going to (Deck/Route.lua): an arrow that points
-- the way you'd have to turn, the destination's name and the distance under it. It works with the map closed, which
-- is when you need it, follows a person as they move, and goes when you arrive or right-click it. Drag it to move it.
--
-- The direction: the bearing from you to the target on the map (north is up on the stitched map), less the way you
-- face (GetPlayerFacing counts from north, anticlockwise). The map's picture is the same scale on both axes in
-- pixels but not in its own 0..1 units, so a vertical step is scaled by the view's ratio first.
--------------------------------------------------------------------------------

local _, ns = ...
local Deck = ns.Deck
local Data = Deck.Data
local Route = Deck.Route
local mod = ns:GetModule("worldmap")

local Arrow = {}
Deck.Arrow = Arrow

local ARRIVED = 12              -- yards: that near, you're there
local STEP = 0.05

local f = CreateFrame("Frame", "FinalMapDeckArrow", UIParent)
f:SetSize(170, 100)
f:SetFrameStrata("HIGH")
f:SetClampedToScreen(true)
f:SetMovable(true)
f:EnableMouse(true)
f:RegisterForDrag("LeftButton")
f:Hide()

f.arrow = f:CreateTexture(nil, "ARTWORK")
f.arrow:SetSize(56, 56)
f.arrow:SetPoint("TOP", 0, -2)
f.arrow:SetTexture("Interface\\Minimap\\MiniMap-QuestArrow")

f.name = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
f.name:SetPoint("TOP", f.arrow, "BOTTOM", 0, -2)
f.name:SetWidth(166)
f.name:SetWordWrap(false)

f.dist = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
f.dist:SetPoint("TOP", f.name, "BOTTOM", 0, -1)

local function Place()
	f:ClearAllPoints()
	local pos = Deck.db and Deck.db.arrowPos
	if pos then f:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
	else f:SetPoint("TOP", UIParent, "TOP", 0, -170) end
end
Place()

function Arrow.ResetPosition()
	if Deck.db then Deck.db.arrowPos = nil end
	Place()
end

f:SetScript("OnDragStart", function(self) self:StartMoving() end)
f:SetScript("OnDragStop", function(self)
	self:StopMovingOrSizing()
	local point, _, relPoint, x, y = self:GetPoint(1)
	if Deck.db and point then Deck.db.arrowPos = { point, relPoint, x, y } end
end)

-- stop going there: the trail, the marker, and the arrow
function Arrow.Cancel()
	if Deck.UI and Deck.UI.ClearAll then Deck.UI.ClearAll() else Route.Clear() end
end

f:SetScript("OnMouseUp", function(_, button) if button == "RightButton" then Arrow.Cancel() end end)
f:SetScript("OnEnter", function(self)
	GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
	GameTooltip:AddLine(Route.label or "Destination", 1, 0.82, 0)
	GameTooltip:AddLine("Drag to move it", 0.7, 0.7, 0.7)
	GameTooltip:AddLine("Right-click to stop going there", 0.7, 0.7, 0.7)
	GameTooltip:Show()
end)
f:SetScript("OnLeave", GameTooltip_Hide)

local function Secret(v) return issecretvalue and issecretvalue(v) end

local broken = false
local function Update()
	if Deck.db and Deck.db.arrow == false then f:Hide() return end
	if Route.straight then f:Hide() return end        -- (a straight line: its arrow is the minimap's, and it stays on arriving)
	local tu, tv = Route.Target()
	if not tu then f:Hide() return end
	if not f:IsShown() then Place() end   -- (its saved place, once the settings are in)
	f:Show()
	f.name:SetText(Route.label or "Destination")
	local pu, pv = Data.PlayerWorld()
	if not pu then
		f.dist:SetText("where you are isn't known here")
		f.arrow:SetAlpha(0.35)
		return
	end

	local yards = Data.DistanceTo(tu, tv)
	-- (the place to head for now: the next flight master or dock on the plan; the target when it's a straight walk)
	local nu, nv, nextText = Route.Next()
	local hu, hv = nu or tu, nv or tv
	if yards and yards < ARRIVED then
		Deck.Print("you've arrived: " .. (Route.label or "destination"))
		Arrow.Cancel()
		return
	end

	-- the bearing on the map (north up, east right), with a vertical step scaled to the same size as a horizontal one
	local ratio = 1
	local sc = _G.WorldMapFrame and WorldMapFrame.ScrollContainer
	if sc and mod.ViewHalfExtents and sc:GetWidth() > 0 then
		local ok, hu, hv = pcall(mod.ViewHalfExtents, 1)
		if ok and hu and hv and hv > 0 then ratio = (sc:GetHeight() * hu) / (sc:GetWidth() * hv) end
	end
	-- (the arrow points the way along the route: past the first bend, not through it)
	local au, av = Route.Heading()
	if au then hu, hv = au, av end
	local theta = math.atan2(hu - pu, -((hv - pv) * ratio))          -- clockwise from north
	local facing = GetPlayerFacing and GetPlayerFacing()
	if type(facing) ~= "number" or Secret(facing) then facing = 0 end
	f.arrow:SetRotation(-(theta + facing))                           -- (SetRotation turns anticlockwise)

	local toNext = nu and Data.DistanceTo(nu, nv)
	if nextText and toNext then
		f.arrow:SetAlpha(1)
		f.name:SetText(nextText)
		f.dist:SetText(Data.FormatYards(toNext) .. "  (" .. (Route.label or "destination") .. ": " .. Data.FormatYards(yards or toNext) .. ")")
	elseif yards then
		f.arrow:SetAlpha(1)
		f.dist:SetText(Data.FormatYards(yards))
	else
		f.arrow:SetAlpha(0.4)
		f.dist:SetText("on another continent")
	end
end

local driver = CreateFrame("Frame")
local acc = 0
driver:SetScript("OnUpdate", function(_, elapsed)
	if broken then return end
	acc = acc + elapsed
	if acc < STEP then return end
	acc = 0
	local ok, err = pcall(Update)
	if not ok then
		broken = true                     -- (a fault: off for this session, so it isn't an error every frame)
		f:Hide()
		geterrorhandler()(err)
	end
end)
