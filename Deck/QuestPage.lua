--------------------------------------------------------------------------------
-- QuestPage: one quest, opened from the quest list, laid out like a quest dialogue (in the spirit of Dialogue UI's):
-- the title, the quest's text, an Objectives heading with what's left to do, a Rewards heading with the items,
-- experience and money, and the buttons under it: Show on map, Track, Share and Abandon.
-- It lives inside the sidebar panel (Deck/UI.lua makes one, over the list) and takes its colours and fonts from
-- the theme. Everything on it is built here; the data comes from Deck/QuestLog.lua.
--------------------------------------------------------------------------------

local _, ns = ...
local Deck = ns.Deck
local Theme = Deck.Theme
local QL = Deck.QuestLog

local QuestPage = {}
Deck.QuestPage = QuestPage

local PAD = 14
local FOOT_H = 78
local BTN_H = 26

-- the game's own coin string for an amount of copper
local function Money(copper)
	if GetCoinTextureString then return GetCoinTextureString(copper) end
	return copper .. "c"
end

function QuestPage.Create(parent, headH, hooks)
	local page = CreateFrame("Frame", nil, parent)
	page:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -headH)
	page:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)
	page:Hide()

	-- the scrolling body
	local scroll = CreateFrame("ScrollFrame", nil, page)
	scroll:SetPoint("TOPLEFT", page, "TOPLEFT", 0, 0)
	scroll:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 0, FOOT_H)
	local body = CreateFrame("Frame", nil, scroll)
	body:SetSize(10, 10)
	scroll:SetScrollChild(body)
	page.scroll, page.body = scroll, body
	scroll:SetScript("OnSizeChanged", function(self, w) body:SetWidth(math.max(10, w)) if page.quest then page:Layout() end end)
	page:EnableMouseWheel(true)
	page:SetScript("OnMouseWheel", function(_, delta)
		local max = math.max(0, body:GetHeight() - scroll:GetHeight())
		scroll:SetVerticalScroll(math.min(max, math.max(0, scroll:GetVerticalScroll() - delta * 40)))
	end)

	-- text pieces, made as needed and reused
	local texts = {}
	local function Text(i, font)
		local fs = texts[i]
		if not fs then
			fs = body:CreateFontString(nil, "OVERLAY", font or "FinalMapDeckRow")
			fs:SetJustifyH("LEFT")
			fs:SetJustifyV("TOP")
			texts[i] = fs
		end
		fs:SetFontObject(font or "FinalMapDeckRow")
		return fs
	end

	-- a heading: a faint bar with the label on it, as the sidebar's own headings
	local heads = {}
	local function Head(i, label)
		local h = heads[i]
		if not h then
			h = CreateFrame("Frame", nil, body)
			h.bg = h:CreateTexture(nil, "BACKGROUND")
			h.bg:SetAllPoints()
			h.line = h:CreateTexture(nil, "BORDER")
			h.line:SetPoint("BOTTOMLEFT") h.line:SetPoint("BOTTOMRIGHT") h.line:SetHeight(1)
			h.text = h:CreateFontString(nil, "OVERLAY", "FinalMapDeckTitle")
			h.text:SetPoint("LEFT", 8, 0)
			heads[i] = h
		end
		local th = Theme.Get()
		h.bg:SetColorTexture(th.headerBg[1], th.headerBg[2], th.headerBg[3], math.max(th.headerBg[4] or 0, 0.05))
		h.line:SetColorTexture(th.line[1], th.line[2], th.line[3], th.line[4] or 0.5)
		h.text:SetTextColor(th.header[1], th.header[2], th.header[3])
		h.text:SetText(label)
		h:SetHeight(24)
		h:Show()
		return h
	end

	-- a reward: its icon, its name in its quality's colour, and a count; the item's tooltip on pointing at it
	local rewardRows = {}
	local function Reward(i)
		local r = rewardRows[i]
		if not r then
			r = CreateFrame("Button", nil, body)
			r:SetHeight(32)
			r.bg = r:CreateTexture(nil, "BACKGROUND")
			r.bg:SetAllPoints()
			r.hl = r:CreateTexture(nil, "HIGHLIGHT")
			r.hl:SetAllPoints()
			r.icon = r:CreateTexture(nil, "ARTWORK")
			r.icon:SetSize(26, 26)
			r.icon:SetPoint("LEFT", 4, 0)
			r.name = r:CreateFontString(nil, "OVERLAY", "FinalMapDeckRow")
			r.name:SetPoint("LEFT", r.icon, "RIGHT", 8, 0)
			r.name:SetPoint("RIGHT", -8, 0)
			r.name:SetJustifyH("LEFT")
			r.name:SetWordWrap(false)
			r:SetScript("OnEnter", function(self)
				if self.link then
					GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
					GameTooltip:SetHyperlink(self.link)
					GameTooltip:Show()
				end
			end)
			r:SetScript("OnLeave", GameTooltip_Hide)
			rewardRows[i] = r
		end
		return r
	end

	-- the buttons
	local foot = CreateFrame("Frame", nil, page)
	foot:SetPoint("BOTTOMLEFT") foot:SetPoint("BOTTOMRIGHT") foot:SetHeight(FOOT_H)
	foot.line = foot:CreateTexture(nil, "BORDER")
	foot.line:SetPoint("TOPLEFT") foot.line:SetPoint("TOPRIGHT") foot.line:SetHeight(1)
	page.foot = foot
	local buttons = {}
	local function MakeButton(key, label)
		local b = CreateFrame("Button", nil, foot)
		b:SetHeight(BTN_H)
		b.bg = b:CreateTexture(nil, "BACKGROUND")
		b.bg:SetAllPoints()
		b.edges = {}
		for k = 1, 4 do b.edges[k] = b:CreateTexture(nil, "BORDER") end
		local e = b.edges
		e[1]:SetPoint("TOPLEFT") e[1]:SetPoint("TOPRIGHT") e[1]:SetHeight(1)
		e[2]:SetPoint("BOTTOMLEFT") e[2]:SetPoint("BOTTOMRIGHT") e[2]:SetHeight(1)
		e[3]:SetPoint("TOPLEFT") e[3]:SetPoint("BOTTOMLEFT") e[3]:SetWidth(1)
		e[4]:SetPoint("TOPRIGHT") e[4]:SetPoint("BOTTOMRIGHT") e[4]:SetWidth(1)
		b.hl = b:CreateTexture(nil, "HIGHLIGHT")
		b.hl:SetAllPoints()
		b.label = b:CreateFontString(nil, "OVERLAY", "FinalMapDeckRow")
		b.label:SetPoint("CENTER")
		b.label:SetText(label)
		b.key = key
		b:SetScript("OnClick", function()
			local q = page.quest
			if q and hooks[key] then hooks[key](q) end
		end)
		buttons[key] = b
		return b
	end
	MakeButton("map", "Route")
	MakeButton("focus", "Focus")
	MakeButton("track", "Track")
	MakeButton("share", "Share")
	MakeButton("abandon", "Abandon")

	function page:Paint()
		local th = Theme.Get()
		foot.line:SetColorTexture(th.line[1], th.line[2], th.line[3], th.line[4] or 0.5)
		for key, b in pairs(buttons) do
			local primary = false                    -- (Route: a button like the others)
			local fill = primary and th.btnOn or th.row
			b.bg:SetColorTexture(fill[1], fill[2], fill[3], primary and math.max(fill[4] or 0, 0.5) or (fill[4] or 0.1))
			b.hl:SetColorTexture(th.btnHl[1], th.btnHl[2], th.btnHl[3], th.btnHl[4])
			local c = primary and th.accent or th.rowLine
			for _, e in ipairs(b.edges) do e:SetColorTexture(c[1], c[2], c[3], c[4] or 1) end
			if key == "abandon" then b.label:SetTextColor(1, 0.42, 0.35) else b.label:SetTextColor(th.text[1], th.text[2], th.text[3]) end
		end
	end

	-- the buttons in two rows across the foot: Route, Focus, Track; then Share (where it can be used) and Abandon
	local function LayoutButtons(q)
		local rows = { { "map", "focus", "track" }, { "abandon" } }
		if q.id and hooks.canShare and hooks.canShare(q.id) then table.insert(rows[2], 1, "share") end
		for _, b in pairs(buttons) do b:Hide() end
		local w = foot:GetWidth() - PAD * 2
		local gap = 6
		for r, keys in ipairs(rows) do
			local each = math.floor((w - gap * (#keys - 1)) / #keys)
			for i, key in ipairs(keys) do
				local b = buttons[key]
				b:ClearAllPoints()
				b:SetPoint("TOPLEFT", foot, "TOPLEFT", PAD + (i - 1) * (each + gap), -(8 + (r - 1) * (BTN_H + 6)))
				b:SetWidth(each)
				b:Show()
			end
		end
		buttons.track.label:SetText(QL.IsTracked(q) and "Untrack" or "Track")
	end

	-- the whole page, top to bottom
	function page:Layout()
		local q = self.quest
		if not q then return end
		local th = Theme.Get()
		local d = self.data
		local width = math.max(60, body:GetWidth() - PAD * 2)
		local y = PAD
		local ti, hi, ri = 0, 0, 0
		local function Put(fs, text, color, gap, indent)
			ti = ti + 1
			indent = indent or 0
			fs = Text(ti, fs)
			fs:ClearAllPoints()
			fs:SetPoint("TOPLEFT", body, "TOPLEFT", PAD + indent, -y)
			fs:SetWidth(width - indent)
			fs:SetWordWrap(true)
			fs:SetText(text)
			fs:SetTextColor(color[1], color[2], color[3])
			fs:Show()
			y = y + math.ceil(fs:GetStringHeight()) + (gap or 8)
			return fs
		end
		local function Section(label)
			hi = hi + 1
			local h = Head(hi, label)
			h:ClearAllPoints()
			h:SetPoint("TOPLEFT", body, "TOPLEFT", PAD, -y)
			h:SetPoint("TOPRIGHT", body, "TOPRIGHT", -PAD, -y)
			y = y + 24 + 8
		end

		-- the title, and the level under it
		Put("FinalMapDeckTitle", q.title or "?", th.text, 2)
		local meta = q.level and ("Level " .. q.level) or ""
		if q.complete then meta = meta .. ((meta ~= "" and "  -  " or "") .. "|cff80dd80Ready to turn in|r") end
		if meta ~= "" then Put("FinalMapDeckSmall", meta, th.dim, 10) end

		-- the quest's own text in light grey, its objectives a step darker (Theme.lua)
		local body_c = { th.text[1] * 0.85, th.text[2] * 0.85, th.text[3] * 0.85 }
		if d.desc ~= "" then Put("FinalMapDeckRow", d.desc, Theme.questText, 12)
		elseif d.summary == "" then Put("FinalMapDeckRow", "The game didn't give this quest's text.", th.dim, 12) end

		-- what's left to do
		Section("Objectives")
		if d.summary ~= "" then Put("FinalMapDeckRow", d.summary, Theme.questObjective, 8) end
		local objectives = QL.Objectives(q)
		if #objectives == 0 then
			Put("FinalMapDeckRow", q.complete and "Return to whoever gave you the quest." or "No objectives.", th.dim, 8)
		end
		-- (some quests' one objective is the summary over again: shown once)
		local function Plain(s) return (tostring(s or ""):lower():gsub("[%s%p]", "")) end
		local said = Plain(d.summary)
		for _, o in ipairs(objectives) do
			-- (indented, no bullet; progress lighter than the summary, so where you're up to stands out)
			if said == "" or Plain(o.text) ~= said then
				if o.finished then Put("FinalMapDeckRow", "|cff80dd80" .. o.text .. "|r", { 0.5, 0.87, 0.5 }, 5, 20)
				else Put("FinalMapDeckRow", o.text, Theme.questText, 5, 20) end
			end
		end
		if q.complete then
			Put("FinalMapDeckRow", "|TInterface\\RaidFrame\\ReadyCheck-Ready:14:14|t |cff80dd80Complete|r", { 0.5, 0.87, 0.5 }, 5)
		end
		y = y + 8

		-- what it gives
		local any = #d.choices > 0 or #d.items > 0 or (d.money or 0) > 0 or (d.xp or 0) > 0
		for _, r in ipairs(rewardRows) do r:Hide() end
		if any then
			Section("Rewards")
			local function List(items, heading)
				if #items == 0 then return end
				Put("FinalMapDeckRow", heading, body_c, 6)
				for _, it in ipairs(items) do
					ri = ri + 1
					local r = Reward(ri)
					r:ClearAllPoints()
					r:SetPoint("TOPLEFT", body, "TOPLEFT", PAD, -y)
					r:SetPoint("TOPRIGHT", body, "TOPRIGHT", -PAD, -y)
					r.bg:SetColorTexture(th.row[1], th.row[2], th.row[3], th.row[4] or 0.05)
					r.hl:SetColorTexture(th.hover[1], th.hover[2], th.hover[3], th.hover[4])
					r.icon:SetTexture(it.icon)
					r.link = it.link
					local qc = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[it.quality]
					if qc then r.name:SetTextColor(qc.r, qc.g, qc.b) else r.name:SetTextColor(th.text[1], th.text[2], th.text[3]) end
					r.name:SetText(it.name .. ((it.count or 1) > 1 and ("  x" .. it.count) or ""))
					r:Show()
					y = y + 34
				end
				y = y + 4
			end
			List(d.choices, "You will be able to choose one of these rewards:")
			List(d.items, #d.choices > 0 and "You will also receive:" or "You will receive:")
			if (d.xp or 0) > 0 then Put("FinalMapDeckRow", "Experience: " .. d.xp, body_c, 4) end
			if (d.money or 0) > 0 then Put("FinalMapDeckRow", "Money: " .. Money(d.money), body_c, 4) end
		end
		for i = ti + 1, #texts do texts[i]:Hide() end
		for i = hi + 1, #heads do heads[i]:Hide() end
		body:SetHeight(y + PAD)
		local max = math.max(0, body:GetHeight() - scroll:GetHeight())
		if scroll:GetVerticalScroll() > max then scroll:SetVerticalScroll(max) end
	end

	-- show a quest (read afresh each time: its objectives change as you play)
	function page:ShowQuest(q)
		local same = self.quest and q and self.quest.id == q.id
		self.quest = q
		self.data = QL.Detail(q)
		if not same then scroll:SetVerticalScroll(0) end
		self:Paint()
		LayoutButtons(q)
		self:Show()
		body:SetWidth(math.max(10, scroll:GetWidth()))
		self:Layout()
	end

	function page:Close()
		self.quest = nil
		self:Hide()
	end

	Theme.Register(function()
		if page.quest and page:IsShown() then page:Paint() page:Layout() end
	end)
	return page
end
