--------------------------------------------------------------------------------
-- Islands the game's world map doesn't have: Forever's Zephras Isle is on a continent of its own (2991), on no map of the
-- world, so there was no place for it on the stitched map and a quest there showed Blizzard's map instead. Each is placed
-- here by hand, in open sea beside a zone it's near, as a zone of the stitched world: its art drawn there, its quests, its
-- pins, and the player on it all found by the place it was given (S.Rect, and S.ChainAt for a point on it).
--
-- Nothing is placed unless its art can be read, its place is free of every zone, and it's inside the world; /fmdeck island off
-- (Deck/Core.lua) leaves them out, from the next /reload.
--------------------------------------------------------------------------------

local _, ns = ...
local S = ns.MapStitch
-- (the map's module and its saved settings are looked up when the placement runs, not as this file loads: it's listed
-- right after Stitch.lua, before the module is set up; extraIslands is on unless it's been turned off)
local function Settings()
	local ok, mod = pcall(ns.GetModule, ns, "worldmap", true)
	return ok and mod and mod.db or nil
end

local ISLANDS = {
	-- mapID, the zone it lies near (its map's id: Westfall's, else Elwynn Forest's), its width as a share of that zone's
	{ mapID = 2521, near = { 1436, 1429 }, share = 0.9 },
}

-- whether a point is free of every zone (the sea): the game's chain there goes no deeper than a continent
local function Free(u, v)
	local chain = S.ChainAt(u, v)
	return #chain <= 2
end

S.extraWhy = {}                 -- mapID -> why an island wasn't placed (/fmdeck island)

S.extraRan = 0                  -- how many times the placement has run

function S.PlaceExtraZones()
	S.extraRan = S.extraRan + 1
	local db = Settings()
	if db and db.extraIslands == false then
		for _, isle in ipairs(ISLANDS) do S.extraWhy[isle.mapID] = "turned off (/fmdeck island on)" end
		return
	end
	local W, H = S.Size()
	if not (W and H and W > 0 and H > 0) then
		for _, isle in ipairs(ISLANDS) do S.extraWhy[isle.mapID] = "the world's size isn't known yet" end
		return
	end
	for _, isle in ipairs(ISLANDS) do
		local id = isle.mapID
		local okIsle, errIsle = pcall(function()
		if not S.extraRects[id] then
			local layers = C_Map.GetMapArtLayers and C_Map.GetMapArtLayers(id)
			local layer = layers and layers[1]
			local files = C_Map.GetMapArtLayerTextures and C_Map.GetMapArtLayerTextures(id, 1)
			local nl, nr, nt, nb
			for _, near in ipairs(isle.near) do
				nl, nr, nt, nb = S.Rect(near)
				if nl then break end
			end
			if not (layer and layer.layerWidth and layer.layerWidth > 0 and layer.layerHeight and layer.layerHeight > 0) then
				S.extraWhy[id] = "the game gives no art layer for its map"
			elseif not (files and #files > 0) then
				S.extraWhy[id] = "the game gives no art tiles for its map"
			elseif not nl then
				S.extraWhy[id] = "the zones it should lie beside (Westfall, Elwynn Forest) have no place on the world"
			else
				local wu = (nr - nl) * isle.share
				local hv = wu * W * (layer.layerHeight / layer.layerWidth) / H
				local cv = (nt + nb) / 2
				local tries = {
					{ nl - wu * 1.4, cv - hv / 2 },                 -- west of it
					{ nl - wu * 2.2, cv - hv / 2 },                 -- farther west
					{ nl - wu * 1.4, nb + hv * 0.2 },               -- south-west
					{ nl - wu * 1.4, nt - hv * 1.2 },               -- north-west
				}
				local notes = {}
				for k, p in ipairs(tries) do
					local l, t = p[1], p[2]
					local r, b = l + wu, t + hv
					if not (l >= 0.01 and r <= 0.99 and t >= 0.01 and b <= 0.99) then
						notes[#notes + 1] = k .. ": outside the world (" .. ("%.2f-%.2f, %.2f-%.2f"):format(l, r, t, b) .. ")"
					elseif not (Free(l, t) and Free(r, t) and Free(l, b) and Free(r, b) and Free((l + r) / 2, (t + b) / 2)) then
						notes[#notes + 1] = k .. ": over a zone"
					else
						S.extraRects[id] = { l, r, t, b }
						S.extraWhy[id] = nil
						break
					end
				end
				if not S.extraRects[id] then S.extraWhy[id] = "no free place: " .. table.concat(notes, "; ") end
			end
		end
		end)
		if not okIsle then S.extraWhy[id] = "an error: " .. tostring(errIsle) end
	end
end

