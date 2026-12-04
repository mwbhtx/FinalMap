--------------------------------------------------------------------------------
-- Theme: two looks for everything FinalMap draws.
--   Blizzard  the game's own: warm dark panels with a bronze edge, gold headings, Friz Quadrata.
--   Modern    flat and quiet: cool near-black panels, a hairline edge, one blue accent, a clean sans.
-- A theme is a table of tokens (colours, and which fonts); frames take their colours from it and ask to be
-- restyled when it changes (Theme.Register). Fonts are font objects shared by every text, so changing the
-- theme changes them all at once.
--------------------------------------------------------------------------------

local _, ns = ...
local Deck = ns.Deck

local Theme = {}
Deck.Theme = Theme

-- colours are { r, g, b, a }; a missing alpha is 1
Theme.defs = {
	blizzard = {
		name = "Blizzard",
		panel      = { 0.05, 0.04, 0.03, 0.96 },     -- a floating list
		panelSolid = { 0, 0, 0, 1 },                 -- the list in the sidebar: black (covers what's under it)
		bar        = { 0.03, 0.025, 0.02, 0.55 },    -- the toolbar's backing
		strip      = { 0.025, 0.02, 0.015, 1 },      -- the title row and the sidebar's top row
		box        = { 0, 0, 0, 0.55 },              -- search boxes
		line       = { 0.55, 0.42, 0.25, 0.9 },      -- edges: bronze
		accent     = { 1, 0.82, 0, 1 },              -- gold
		text       = { 1, 1, 1, 1 },
		dim        = { 0.6, 0.6, 0.6, 1 },
		header     = { 0.80, 0.76, 0.66, 1 },        -- Nearest / All: the quest log's zone headings are a pale warm grey
		headerBg   = { 0.13, 0.05, 0.04, 0.95 },     -- the dark red-brown bar behind a heading, as the quest log's zones have
		rule       = { 0.50, 0.36, 0.20, 0.9 },      -- the thin bronze rules above and below it
		art        = { atlas = "QuestLog-main-background", alpha = 0 },     -- the quest log's own background art: off, the panel is black
		inset      = "InsetFrameTemplate",   -- the game's recessed-panel border, where this client has it
		hover      = { 1, 0.82, 0.3, 0.14 },
		row        = { 0.12, 0.05, 0.04, 0.88 },      -- a row that opens a menu: a dark red-brown bar
		rowLine    = { 0.42, 0.30, 0.17, 0.85 },      -- with a thin bronze edge, as the quest log's headings
		btn        = { 0, 0, 0, 0.45 },              -- toolbar buttons
		btnOn      = { 1, 0.82, 0.3, 0.22 },         -- the view that's showing
		btnHl      = { 1, 0.82, 0.3, 0.25 },
		fonts      = { row = "GameFontHighlight", small = "GameFontDisableSmall", title = "GameFontNormal", hint = "GameFontDisable" },
	},
	modern = {
		name = "Modern",
		panel      = { 0.07, 0.08, 0.10, 0.97 },
		panelSolid = { 0.07, 0.08, 0.10, 1 },
		bar        = { 0.07, 0.08, 0.10, 0 },
		strip      = { 0.06, 0.07, 0.09, 1 },
		box        = { 1, 1, 1, 0.06 },
		line       = { 1, 1, 1, 0.07 },
		accent     = { 0.30, 0.70, 1, 1 },
		text       = { 0.93, 0.95, 0.98, 1 },
		dim        = { 0.55, 0.60, 0.68, 1 },
		header     = { 0.30, 0.70, 1, 1 },
		headerBg   = { 1, 1, 1, 0.03 },
		hover      = { 0.30, 0.70, 1, 0.12 },
		row        = { 1, 1, 1, 0.04 },               -- a row that opens a menu: its bar
		rowLine    = { 1, 1, 1, 0.06 },               -- and its edge
		btn        = { 1, 1, 1, 0.05 },
		btnOn      = { 0.30, 0.70, 1, 0.20 },
		btnHl      = { 0.30, 0.70, 1, 0.22 },
		-- (a clean sans where the client's alphabet allows; the client's own font for Korean, Chinese, Russian)
		font       = { path = "Fonts\\ARIALN.TTF", row = 13, small = 11, title = 14, hint = 12 },
	},
	-- A dark mode in the spirit of Dialogue UI's: near-black panels, soft grey text (titles brightest, body a step
	-- down), pale gold headings, a warm cream highlight, and a deep red where something is on (as its Accept button)
	dark = {
		name = "Dark",
		panel      = { 0.055, 0.055, 0.060, 0.97 },
		panelSolid = { 0.055, 0.055, 0.060, 1 },
		bar        = { 0.055, 0.055, 0.060, 0 },
		strip      = { 0.045, 0.045, 0.050, 1 },
		box        = { 1, 1, 1, 0.06 },
		line       = { 1, 1, 1, 0.10 },
		accent     = { 1, 0.98, 0.80, 1 },            -- warm cream
		text       = { 0.90, 0.90, 0.90, 1 },
		dim        = { 0.50, 0.50, 0.50, 1 },
		header     = { 0.796, 0.784, 0.584, 1 },      -- pale gold
		headerBg   = { 1, 1, 1, 0.04 },
		hover      = { 1, 0.98, 0.80, 0.10 },
		row        = { 1, 1, 1, 0.05 },
		rowLine    = { 1, 1, 1, 0.07 },
		btn        = { 1, 1, 1, 0.05 },
		btnOn      = { 0.62, 0.11, 0.11, 0.60 },      -- deep red
		btnHl      = { 1, 0.98, 0.80, 0.15 },
		-- (the game's own Friz Quadrata, the serif the quest windows use)
		font       = { path = "Fonts\\FRIZQT__.TTF", row = 13, small = 11, title = 15, hint = 12 },
	},
}
Theme.order = { "blizzard", "modern", "dark" }

-- the quest log's greys, in every theme (all their panels are dark): a quest's own text, and its objectives
-- a step darker
Theme.questText = { 0.82, 0.82, 0.82 }
Theme.questObjective = { 0.62, 0.62, 0.62 }

-- the font objects every text of ours uses
local FONTS = {
	row   = CreateFont("FinalMapDeckRow"),
	small = CreateFont("FinalMapDeckSmall"),
	title = CreateFont("FinalMapDeckTitle"),
	hint  = CreateFont("FinalMapDeckHint"),
}

local NON_LATIN = { koKR = true, zhCN = true, zhTW = true, ruRU = true }

local function ApplyFonts(th)
	if th.font and not NON_LATIN[GetLocale and GetLocale() or ""] then
		for key, object in pairs(FONTS) do
			object:SetFont(th.font.path, th.font[key] or 13, "")
		end
		FONTS.row:SetTextColor(th.text[1], th.text[2], th.text[3])
		FONTS.small:SetTextColor(th.dim[1], th.dim[2], th.dim[3])
		FONTS.title:SetTextColor(th.header[1], th.header[2], th.header[3])
		FONTS.hint:SetTextColor(th.dim[1], th.dim[2], th.dim[3])
	else
		local from = th.fonts or Theme.defs.blizzard.fonts
		for key, object in pairs(FONTS) do
			local source = _G[from[key]]
			if source then object:CopyFontObject(source) end
		end
	end
end

local listeners = {}

function Theme.Get()
	local name = Deck.db and Deck.db.theme
	return Theme.defs[name] or Theme.defs.blizzard
end

function Theme.Name()
	local name = Deck.db and Deck.db.theme
	return Theme.defs[name] and name or "blizzard"
end

-- fn(theme) is called now, and again every time the theme changes
function Theme.Register(fn)
	listeners[#listeners + 1] = fn
end

local function Notify()
	local th = Theme.Get()
	for _, fn in ipairs(listeners) do
		local ok, err = pcall(fn, th)
		if not ok then geterrorhandler()(err) end
	end
end

function Theme.Set(name)
	if not Theme.defs[name] then return false end
	Deck.db.theme = name
	ApplyFonts(Theme.Get())
	Notify()
	return true
end

-- at login, before anything is drawn: the fonts for the saved theme
function Theme.Init()
	ApplyFonts(Theme.Get())
end
