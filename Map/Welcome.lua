--------------------------------------------------------------------------------
-- There is no first-run question. FinalMap IS the map: it takes over the world map from the first time it opens,
-- with its own defaults, and nothing asks which map to use (the choices live in FinalMap's menu, /finalmap).
-- (presetAsked stays in the saved settings, always true, as other files read it: Friends.lua waits for it.)
--------------------------------------------------------------------------------

local _, ns = ...
local mod = ns:GetModule("worldmap")

local boot = CreateFrame("Frame")
boot:RegisterEvent("PLAYER_LOGIN")
boot:SetScript("OnEvent", function(self)
	self:UnregisterEvent("PLAYER_LOGIN")
	mod.db.presetAsked = true
end)
