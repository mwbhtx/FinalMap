--------------------------------------------------------------------------------
-- Pin: the one marker the search shows on the map, for the result you're pointing at: its
-- category's icon, and a gold ring round it that swells and fades, over and over, so it's
-- easy to find among the map's other icons. It's a pin of the map's own (Stitch.lua's pin
-- sets), so it pans and zooms with the map and never changes size on screen.
--------------------------------------------------------------------------------

local _, ns = ...
local Deck = ns.Deck
local S = ns.MapStitch

local Pin = {}
Deck.Pin = Pin

local SIZE = 24             -- the icon
local RING = 46             -- the ring, at rest; it swells to PULSE times that and fades
local PULSE = 1.7
local SECONDS = 1.3         -- one pulse
local GOLD = { 1, 0.82, 0.2 }

local set, pin

local function Ring(parent, size, color)
	local ring = parent:CreateTexture(nil, "BACKGROUND")
	local GOLD = color or GOLD
	ring:SetSize(size or RING, size or RING)
	ring:SetPoint("CENTER")
	ring:SetVertexColor(GOLD[1], GOLD[2], GOLD[3], 1)
	-- a plain ring: the group-dot ring the map already draws, or the game's own minimap ping
	if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("WhiteCircle-RaidBlips") then
		ring:SetAtlas("WhiteCircle-RaidBlips")
	else
		ring:SetTexture("Interface\\Minimap\\Ping\\ping2")
	end
	ring:SetVertexColor(GOLD[1], GOLD[2], GOLD[3], 1)

	local group = ring:CreateAnimationGroup()
	group:SetLooping("REPEAT")
	local grow = group:CreateAnimation("Scale")
	grow:SetScaleFrom(1 / PULSE, 1 / PULSE)
	grow:SetScaleTo(1, 1)
	grow:SetDuration(SECONDS)
	grow:SetOrigin("CENTER", 0, 0)
	local fade = group:CreateAnimation("Alpha")
	fade:SetFromAlpha(0.95)
	fade:SetToAlpha(0)
	fade:SetDuration(SECONDS)
	ring.pulse = group
	return ring
end

-- Every ring is a pin of its own in the lowest layer, so it pulses UNDER the icons: its marker's own, the small
-- ones of the other matches, the map's and the player's arrow. (A ring made a child of its icon's pin was in the
-- icon's layer, above everything lower.)
local ringSet
local function MakeRing(u, v, size)
	ringSet = ringSet or S.PinSet("deck_ring", 1, 1)
	local p = S.AddPin(ringSet, u, v, { texture = "Interface\\Buttons\\WHITE8X8", size = 8 })
	p:EnableMouse(false)
	p.Icon:SetAlpha(0)                    -- (only the ring shows)
	p.ring = Ring(p, size)
	return p
end

local ringPin

local function Build(u, v, icon, coords)
	set = S.PinSet("deck_selected", 1, 12)      -- from the whole-world zoom in; over the map's other icons
	pin = S.AddPin(set, u, v, { texture = icon or "Interface\\Minimap\\ObjectIcons", coords = coords, size = SIZE })
	pin:EnableMouse(false)                     -- (a marker, not a button: the map under it still takes the cursor)
	ringPin = MakeRing(u, v, RING)
end

-- the marker at a place on the stitched world (u, v), with the icon of what's there
function Pin.Show(u, v, icon, coords)
	if not (S and S.IsBuilt and S.IsBuilt()) or not u then return end
	if not pin then
		Build(u, v, icon, coords)
	else
		S.MovePin(set, pin, u, v)
		S.MovePin(ringSet, ringPin, u, v)
		S.Look(pin.Icon, { texture = icon or "Interface\\Minimap\\ObjectIcons", coords = coords })
	end
	pin:SetShown(icon ~= false)             -- (false: no icon of ours; the map's own is there, and the pulse comes from behind it)
	ringPin:Show()
	ringPin.ring:Show()
	if not ringPin.ring.pulse:IsPlaying() then ringPin.ring.pulse:Play() end
end

function Pin.Hide()
	if not pin then return end
	ringPin.ring.pulse:Stop()
	ringPin.ring:Hide()
	ringPin:Hide()
	pin:Hide()
end

--------------------------------------------------------------------------------
-- Every match of the search at once: a small icon at each, with a tooltip. The one pointed at in the list
-- gets the big pulsing marker above (Pin.Show).
--
-- Icons that would sit on top of each other at this zoom are one icon with a count; zooming in pulls them
-- apart (they're grouped again each time the zoom changes), and clicking a group zooms in on it.
--------------------------------------------------------------------------------

local mod = ns:GetModule("worldmap")
local CELL = 24             -- px: icons in the same square of this size at the current zoom become one
local allSet, allKey, allPoints, allIcon, lastZoom, hooked

-- screen px per world unit at a zoom, across and down
local function Scale(zoom)
	local sc = _G.WorldMapFrame and WorldMapFrame.ScrollContainer
	if not (sc and mod.ViewHalfExtents) then return end
	local hu, hv = mod.ViewHalfExtents(zoom)
	if not hu or not hv or hu <= 0 or hv <= 0 then return end
	return sc:GetWidth() / (2 * hu), sc:GetHeight() / (2 * hv)
end

local function Tip(self, c)
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	if c.n == 1 then
		local r = c.items[1]
		GameTooltip:AddLine(r.name or "?", 1, 1, 1)
		if r.sub and r.sub ~= "" then GameTooltip:AddLine(r.sub, 0.7, 0.7, 0.7) end
		GameTooltip:AddLine((r.zone or "") .. (r.distText and ("  " .. r.distText) or ""), 1, 0.82, 0)
	else
		GameTooltip:AddLine(c.n .. " here (click to zoom in)", 1, 0.82, 0)
		for i = 1, math.min(c.n, 8) do
			local r = c.items[i]
			GameTooltip:AddLine((r.name or "?") .. (r.distText and ("  |cff8c8c8c" .. r.distText .. "|r") or ""), 1, 1, 1)
		end
		if c.n > 8 then GameTooltip:AddLine("... and " .. (c.n - 8) .. " more", 0.7, 0.7, 0.7) end
	end
	GameTooltip:Show()
end

-- one icon for a group (of one or more)
local function Draw(c, zoom)
	local u, v = c.su / c.n, c.sv / c.n
	local p = S.AddPin(allSet, u, v, { texture = allIcon, size = c.n > 1 and 20 or 16 })
	p:SetScript("OnEnter", function(self) Tip(self, c) end)
	p:SetScript("OnLeave", GameTooltip_Hide)
	-- the count (pins are pooled: made once, then kept)
	if not p.omCount then
		p.omCount = p:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		p.omCount:SetPoint("BOTTOMRIGHT", 5, -4)
		p.omCount:SetTextColor(1, 0.82, 0.2)
	end
	if c.n > 1 then
		p.omCount:SetText(c.n)
		p.omCount:Show()
		p:RegisterForClicks("LeftButtonUp")
		p:SetScript("OnClick", function()
			if _G.FinalMapAPI then FinalMapAPI.ShowWorld(u, v, math.min((zoom or 1) * 2.5, 48)) end
		end)
	else
		p.omCount:Hide()
		p:SetScript("OnClick", nil)
	end
end

local function Rebuild(zoom)
	if not (allSet and allPoints) then return end
	S.ClearPinSet(allSet)
	lastZoom = zoom
	local pxu, pxv = Scale(zoom or 1)
	local cells, order = {}, {}
	for _, r in ipairs(allPoints) do
		local key = pxu and (math.floor(r.u * pxu / CELL) .. ":" .. math.floor(r.v * pxv / CELL)) or tostring(r)
		local c = cells[key]
		if not c then
			c = { n = 0, su = 0, sv = 0, items = {} }
			cells[key] = c
			order[#order + 1] = c
		end
		c.n = c.n + 1
		c.su, c.sv = c.su + r.u, c.sv + r.v
		c.items[c.n] = r
	end
	for _, c in ipairs(order) do Draw(c, zoom) end
end

-- the view changed (the map calls this a few times a second at most): grouped again if the zoom did
function Pin.OnView(_, _, u, v, zoom)   -- (self, the event's name, then its arguments)
	if not allPoints or not zoom then return end
	if lastZoom and math.abs(zoom / lastZoom - 1) < 0.04 then return end
	Rebuild(zoom)
end

-- points: { { u, v, name, sub, zone, distText }, ... }; key says what they are, so the same ones aren't redrawn
function Pin.SetAll(points, icon, key)
	if not (S and S.IsBuilt and S.IsBuilt()) then return end
	if key and key == allKey then return end
	allKey, allPoints, allIcon = key, points, icon or "Interface\\Minimap\\ObjectIcons"
	allSet = allSet or S.PinSet("deck_all", 1, 4)
	if not hooked and _G.FinalMapAPI and FinalMapAPI.RegisterCallback then
		hooked = true
		FinalMapAPI.RegisterCallback(Pin, "FinalMap_ViewChanged", "OnView")
	end
	local _, _, zoom = mod.ViewNow()
	Rebuild(zoom)
end

function Pin.ClearAll()
	allKey, allPoints = nil, nil
	if allSet then S.ClearPinSet(allSet) end
end

-- the marker and all the small ones
function Pin.Reset()
	Pin.Hide()
	if Pin.HidePulse then Pin.HidePulse() end
	Pin.ClearAll()
end

--------------------------------------------------------------------------------
-- Where you are: a ring that swells and fades over your own place, for a few seconds (Find me), so the
-- map's arrow is easy to pick out. The same gold ring as a search result's, under the arrow.
--------------------------------------------------------------------------------

local youPin, youToken

function Pin.Pulse(u, v, seconds)
	if not (S and S.IsBuilt and S.IsBuilt()) or not u then return end
	if not youPin then
		youPin = MakeRing(u, v, 64)           -- (the same ring as a search result's, a little bigger)
	else
		S.MovePin(ringSet, youPin, u, v)
	end
	youPin:Show()
	youPin.ring:Show()
	if not youPin.ring.pulse:IsPlaying() then youPin.ring.pulse:Play() end
	local token = {}
	youToken = token
	C_Timer.After(seconds or 6, function() if youToken == token then Pin.HidePulse() end end)
end

function Pin.HidePulse()
	youToken = nil
	if not youPin then return end
	youPin.ring.pulse:Stop()
	youPin.ring:Hide()
	youPin:Hide()
end

-- is the marker, a ring or the set of result pins up now (the clear button's state)
-- the marker you chose (not the list's preview pins, which come back with the list)
function Pin.HasMarker()
	return ((ringPin and ringPin:IsShown()) or (pin and pin:IsShown()) or (youPin and youPin:IsShown())) and true or false
end

function Pin.Active()
	return (pin and pin:IsShown()) or (youPin and youPin:IsShown()) or allPoints ~= nil
end
