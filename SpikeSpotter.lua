-- SpikeSpotter
-- Copyright (c) 2026 Bencepo. All rights reserved.
--
-- Finds the addons behind short FPS drops. Every frame it notes how long the frame took; when one
-- takes much longer than usual, it reads the client's own addon profiler (C_AddOnProfiler, LastTime)
-- and records which addons used that frame and which game events fired just before. The ranking
-- and a copyable log are shown in a window of its own; the log is also kept in SpikeSpotterDB.

local ADDON, ns = ...
local L = ns.L
local pairs, ipairs, tostring, pcall, wipe, type = pairs, ipairs, tostring, pcall, wipe, type
local max, min, floor = math.max, math.min, math.floor
local tconcat, tsort = table.concat, table.sort
local format, date = format, date

local VERSION = C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON, "Version") or ""
if VERSION:find("@") then VERSION = "dev" end
local BUG_URL = "https://github.com/Bencepo/SpikeSpotter/issues/new/choose"
local PREFIX = "|cffff8a3dSpikeSpotter:|r "
local ACCENT = { 0.898, 0.224, 0.176, 1 } -- the red of the logo
local UI = LibStub("BencepoUI-1.0") -- loaded before this file (.toc)

local P = C_AddOnProfiler
local M = Enum and Enum.AddOnProfilerMetric

local LOG_MAX = 1000
local EV_KEEP = 12
local WARMUP = 120        -- frames after login before spikes count (loading)
local LOADING_MS = 250    -- longer frames are loading screens, not spikes
local ROWS = 10

local DEFAULTS = { ms = 40, enabled = true, chat = false, spikes = 0, engine = 0 }

local db
local addons = {}               -- loaded addon names, without SpikeSpotter
local addonSet = {}             -- [name] = true for O(1) ADDON_LOADED append
local prev, cur = {}, {}        -- LastTime per addon index: previous and current frame
local events, evPos = {}, 0
local avg = 16
local warm = 0
local lastChat = 0
local monitor, eventFrame, settingsWin, reportWin, copyFrame, LDBIcon
local running = false           -- OnUpdate and events are on (Apply)
local refreshQueued = false
local ShowAddonReport -- the addon report window (below the main window)

local GetAddOnMetric
local LAST_TIME
local issecret = issecretvalue

-- Events that fire constantly in combat and carry no useful spike context. Every UNIT_POWER*
-- event is skipped too; OnEvent caches the decision per event name (true = skip, false = keep).
local IGNORED = {
	COMBAT_LOG_EVENT_UNFILTERED = true,
	UNIT_AURA = true,
}

---------------------------------------------------------------------------
-- Measuring
---------------------------------------------------------------------------

local function AddAddon(name)
	if not name or name == ADDON or addonSet[name] then return end
	-- Validate once so OnUpdate can read the metric directly without pcall overhead.
	if not pcall(GetAddOnMetric, name, LAST_TIME) then return end
	addonSet[name] = true
	local idx = #addons + 1
	addons[idx] = name
	prev[idx], cur[idx] = 0, 0
end

local function CollectAddons()
	wipe(addons)
	wipe(addonSet)
	wipe(prev)
	wipe(cur)
	for i = 1, C_AddOns.GetNumAddOns() do
		local name = C_AddOns.GetAddOnInfo(i)
		if name and C_AddOns.IsAddOnLoaded(i) then AddAddon(name) end
	end
end

local function RecentEvents()
	local out, seen = {}, {}
	for k = 0, EV_KEEP - 1 do
		local e = events[((evPos - k - 1) % EV_KEEP) + 1]
		if e and not seen[e] then
			seen[e] = true
			out[#out + 1] = e
		end
	end
	return tconcat(out, ", ")
end

local function Round(v) return floor(v * 10 + 0.5) / 10 end

local function SortByT(a, b) return a.t > b.t end
local function SortByMs(a, b) return a.s.ms > b.s.ms end
-- { key, count } pairs: most first, then by key
local function ByCount(a, b) return a[2] > b[2] or (a[2] == b[2] and a[1] < b[1]) end
local function Avg(s) return s.n > 0 and s.ms / s.n or 0 end

local function FlushRefresh()
	refreshQueued = false
	if settingsWin then settingsWin:Refresh() end
	if reportWin then reportWin:Refresh() end
end

local function ScheduleRefresh()
	if refreshQueued or not ((settingsWin and settingsWin:IsShown()) or (reportWin and reportWin:IsShown())) then return end
	refreshQueued = true
	C_Timer.After(0.5, FlushRefresh)
end

local function Record(frameMs)
	-- The profiler's "last frame" may still be the frame before: the larger of both counts.
	-- (After a spike or loading screen OnUpdate zeroes that frame, so its numbers do not carry over.)
	local list, sum = {}, 0
	for i = 1, #addons do
		local t = max(cur[i], prev[i])
		if t >= 1 then
			list[#list + 1] = { name = addons[i], t = t }
			sum = sum + t
		end
	end
	tsort(list, SortByT)

	db.spikes = db.spikes + 1
	if sum < frameMs * 0.3 then db.engine = db.engine + 1 end
	for i = 1, #list do
		local e = list[i]
		local s = db.byAddon[e.name]
		if not s then
			s = { n = 0, ms = 0, max = 0 }
			db.byAddon[e.name] = s
		end
		s.n, s.ms, s.max = s.n + 1, s.ms + e.t, max(s.max, e.t)
	end

	local top = {}
	for i = 1, min(8, #list) do top[#top + 1] = ("%s=%.1f"):format(list[i].name, list[i].t) end
	local log = db.log
	log[#log + 1] = {
		t = date("%Y-%m-%d %H:%M:%S"),
		frame = Round(frameMs),
		avg = Round(avg),
		addons = Round(sum),
		top = tconcat(top, " "),
		events = RecentEvents(),
		combat = InCombatLockdown() and 1 or 0,
		zone = GetRealZoneText and GetRealZoneText() or "",
	}
	-- Trim in batches so individual spikes do not pay an O(N) shift on every entry.
	if #log > LOG_MAX + 100 then
		local trimmed, start = {}, #log - LOG_MAX + 1
		for i = start, #log do trimmed[#trimmed + 1] = log[i] end
		db.log = trimmed
	end

	local now = GetTime()
	if db.chat and now - lastChat > 0.5 then
		lastChat = now
		local parts = {}
		for i = 1, min(3, #list) do parts[#parts + 1] = ("%s %.0f ms"):format(list[i].name, list[i].t) end
		print(PREFIX .. L["%.0f ms frame: %s"]:format(frameMs, #parts > 0 and tconcat(parts, ", ") or L["no addon (game)"]))
	end

	ScheduleRefresh()
end

local function OnUpdate(_, elapsed)
	prev, cur = cur, prev
	for i = 1, #addons do
		local v = GetAddOnMetric(addons[i], LAST_TIME)
		cur[i] = (type(v) == "number" and (not issecret or not issecret(v))) and v or 0
	end
	local ms = elapsed * 1000
	warm = warm + 1
	local threshold = db.ms
	local loading = ms >= LOADING_MS
	local spike = not loading and warm > WARMUP and ms > threshold and (ms > avg * 2.5 or ms > threshold * 2)
	if spike then Record(ms) end
	-- A spike's or loading screen's numbers must not carry into the next frame via prev.
	if spike or loading then
		for i = 1, #addons do cur[i] = 0 end
	end
	avg = avg * 0.95 + min(ms, 100) * 0.05
end

local function OnEvent(_, e, arg1)
	local skip = IGNORED[e]
	if skip == nil then
		skip = e:find("UNIT_POWER", 1, true) == 1
		IGNORED[e] = skip
	end
	if skip then return end
	-- an addon loaded on demand later (e.g. with its window): measure it from now on
	if e == "ADDON_LOADED" and arg1 then AddAddon(arg1) end
	evPos = evPos + 1
	if evPos > EV_KEEP then evPos = 1 end
	events[evPos] = e
end

-- Starts or stops the watching to match db.enabled; nothing happens when it already does.
local function Apply()
	if not monitor or running == db.enabled then return end
	running = db.enabled
	if running then
		CollectAddons()
		warm = 0
		monitor:SetScript("OnUpdate", OnUpdate)
		eventFrame:RegisterAllEvents()
	else
		monitor:SetScript("OnUpdate", nil)
		eventFrame:UnregisterAllEvents()
	end
end

local function Reset()
	db.spikes, db.engine, db.byAddon, db.log = 0, 0, {}, {}
	FlushRefresh()
end

---------------------------------------------------------------------------
-- Copyable report
---------------------------------------------------------------------------

local rankList, rankPool = {}, {}

local function Ranking()
	wipe(rankList)
	local n = 0
	for name, s in pairs(db.byAddon) do
		n = n + 1
		local e = rankPool[n]
		if not e then
			e = {}
			rankPool[n] = e
		end
		e.name, e.s = name, s
		rankList[n] = e
	end
	tsort(rankList, SortByMs)
	return rankList
end

local reportLines = {}

local function Line(text) reportLines[#reportLines + 1] = text end

-- client build, SpikeSpotter's version, now: the head of both copy texts
local function Stamp()
	return GetBuildInfo and (GetBuildInfo()) or "", VERSION, date("%Y-%m-%d %H:%M")
end

local function ReportText()
	wipe(reportLines)
	local build, ver, now = Stamp()
	Line(format("SpikeSpotter %s, client %s, %s", ver, build, now))
	Line(format("%d spikes over %d ms, %d without a notable addon share (game)", db.spikes, db.ms, db.engine))
	Line("")
	Line("Addon: total ms / spikes / worst ms")
	for i, e in ipairs(Ranking()) do
		if i > 20 then break end
		Line(format("%d. %s: %.0f / %d / %.0f", i, e.name, e.s.ms, e.s.n, e.s.max))
	end
	Line("")
	Line("Last spikes (time, frame ms, addon ms, combat, addons, events)")
	local log = db.log
	for i = max(1, #log - 99), #log do
		local r = log[i]
		Line(format("%s | %s | %s | %s | %s | %s", r.t, r.frame, r.addons, r.combat == 1 and "combat" or "-", r.top ~= "" and r.top or "-", r.events))
	end
	return tconcat(reportLines, "\n")
end

local WHITE = UI.BAR

local function Theme() return UI:Theme(ACCENT, db.style, UI:Look(db)) end

-- A text in the accent colour (headings).
local function Accent(fs, T)
	fs:SetTextColor(T.accent[1], T.accent[2], T.accent[3])
	return fs
end

-- A panel-coloured card across parent, y down from its top.
local function Card(parent, y, h, T)
	local card = CreateFrame("Frame", nil, parent, "BackdropTemplate")
	card:SetPoint("TOPLEFT", 0, y)
	card:SetPoint("TOPRIGHT", 0, y)
	card:SetHeight(h)
	card:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
	UI:Paint(card, T.panel, 1)
	card:SetBackdropBorderColor(T.line[1], T.line[2], T.line[3], 1)
	return card
end

-- A tooltip on frame; get() returns its title and text, no title: none.
local function Tip(frame, anchor, get)
	frame:SetScript("OnEnter", function(self)
		local title, text = get(self)
		if not title then return end
		GameTooltip:SetOwner(self, anchor)
		GameTooltip:SetText(title, 1, 1, 1)
		GameTooltip:AddLine(text, nil, nil, nil, true)
		GameTooltip:Show()
	end)
	frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- The report in a window of its own, in the look of the main window (opened only from there).
-- Read-only: typing puts the report back, so Ctrl+C always copies all of it. text and title: another
-- text to copy (an addon's summary); none: the full report.
local COPY_TITLE = L["SpikeSpotter report: Ctrl+C to copy"]
local function ShowCopy(text, title)
	if not copyFrame then
		local T = settingsWin.T
		local f = CreateFrame("Frame", "SpikeSpotterCopyFrame", UIParent, "BackdropTemplate")
		f:SetSize(560, 360)
		f:SetPoint("CENTER")
		f:SetFrameStrata("FULLSCREEN_DIALOG")
		f:SetToplevel(true)
		f:SetClampedToScreen(true)
		UI:Skin(f, T, { top = true })
		f:EnableMouse(true)
		f:SetMovable(true)
		f:RegisterForDrag("LeftButton")
		f:SetScript("OnDragStart", f.StartMoving)
		f:SetScript("OnDragStop", f.StopMovingOrSizing)
		tinsert(UISpecialFrames, "SpikeSpotterCopyFrame")
		local head = Accent(f:CreateFontString(nil, "OVERLAY", "GameFontNormal"), T)
		head:SetPoint("TOPLEFT", 12, -10)
		f.title = head
		local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
		close:SetPoint("TOPRIGHT", -2, -2)
		UI:SkinCloseButton(close, T, settingsWin.art)
		local scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
		scroll:SetPoint("TOPLEFT", 12, -32)
		scroll:SetPoint("BOTTOMRIGHT", -32, 12)
		local edit = CreateFrame("EditBox", nil, scroll)
		edit:SetMultiLine(true)
		edit:SetAutoFocus(false)
		edit:SetMaxLetters(0)
		edit:SetFontObject(ChatFontNormal)
		edit:SetWidth(510)
		edit:SetScript("OnEscapePressed", function() f:Hide() end)
		edit:SetScript("OnTextChanged", function(self, user)
			if user and f.text then self:SetText(f.text) self:HighlightText() end
		end)
		edit:SetScript("OnMouseUp", function(self) self:HighlightText() end)
		scroll:SetScrollChild(edit)
		f.edit = edit
		copyFrame = f
	end
	copyFrame.title:SetText(title or COPY_TITLE)
	copyFrame.text = text or ReportText()
	copyFrame.edit:SetText(copyFrame.text)
	copyFrame:Show()
	copyFrame.edit:SetFocus()
	copyFrame.edit:HighlightText()
end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------

local COLUMNS = { { 0, L["Addon"], 276 }, { 284, L["total ms"], 70 }, { 362, L["spikes"], 56 }, { 422, L["worst ms"], 66 } }

local function ApplyMinimap()
	if not LDBIcon then return end
	if db.minimap.hide then LDBIcon:Hide(ADDON) else LDBIcon:Show(ADDON) end
end

local function BuildSettings()
	-- colours of the logo family with SpikeSpotter's red; the player's style (Appearance) on top
	settingsWin = UI:CreateWindow({
		name = "SpikeSpotterFrame", title = "SpikeSpotter", addon = "SpikeSpotter", subtitle = VERSION,
		width = 520, height = 400, theme = Theme(),
		db = db, posKey = "settingsPoint", bugUrl = BUG_URL, compact = 52,
	})
	local w = settingsWin
	local X, PAD = 16, 10 -- left edge of the sections, of the banner
	local rows = {}

	-- always visible: the ranking is what SpikeSpotter is for
	-- menu audit (Dec 25): "Watch for spikes" sits in the banner (SpikeSpotter does nothing without it),
	-- everything under it moves down by DY
	local DY = 26
	local top = w:Banner(112 + DY + ROWS * 17)
	top:Tiles(0, 0, 496, 3, {
		{ "trash", L["Reset"], Reset, L["Clears the ranking and the log. Do this before a test."] },
		{ "chart", L["Addon report"], function() ShowAddonReport() end,
			L["One addon at a time: its spikes per day, the events just before them and plain tips, with a summary for its author."] },
		{ "copy", L["Copy report"], ShowCopy, L["Ranking and the last 100 spikes as text, to paste into a bug report or a forum post."] },
	}, 50)
	top:Check(0, -58, L["Watch for spikes"], L["Off: SpikeSpotter does nothing at all. Turn it off when you are done."],
		function() return db.enabled end, function(v) db.enabled = v Apply() end)
	local status = top:Text(2, -60 - DY, "", 490)
	-- the ranking on a card of its own
	local T = w.T
	status:SetTextColor(T.text[1], T.text[2], T.text[3]) -- figures to read, not a side note
	local card = Card(top, -82 - DY, 30 + ROWS * 17, T)
	for _, h in ipairs(COLUMNS) do
		-- the first column says what a click on a row does (menu audit)
		local head = top:Text(PAD + h[1], -90 - DY, h[1] == 0 and L["%s  (click a row for its report)"]:format(h[2]) or h[2], h[1] == 0 and h[3] or 120)
		Accent(head, T):SetParent(card)
	end
	for i = 1, ROWS do
		local y, r = -92 - DY - i * 17, {}
		for c, h in ipairs(COLUMNS) do
			r[c] = top:Text(PAD + h[1], y, "", h[3])
			r[c]:SetParent(card)
			r[c]:SetTextColor(T.text[1], T.text[2], T.text[3])
		end
		-- a click on a row opens the addon report for that addon
		local hit = CreateFrame("Button", nil, card)
		hit:SetPoint("TOPLEFT", card, "TOPLEFT", 1, y + 84 + DY)
		hit:SetPoint("TOPRIGHT", card, "TOPRIGHT", -1, y + 84 + DY)
		hit:SetHeight(17)
		local glow = hit:CreateTexture(nil, "HIGHLIGHT")
		glow:SetAllPoints()
		glow:SetColorTexture(T.accent[1], T.accent[2], T.accent[3], 0.12)
		hit:SetScript("OnClick", function() if r.name then ShowAddonReport(r.name) end end)
		Tip(hit, "ANCHOR_RIGHT", function() return r.name, L["Click: its spikes per day, the events before them and tips."] end)
		r.hit = hit
		rows[i] = r
	end
	w:OnRefresh(function()
		local list = Ranking()
		if not monitor then
			-- the client has no addon profiler (see the start): nothing can be measured
			status:SetText(L["|cffff8a3dThis client has no addon profiler (C_AddOnProfiler), SpikeSpotter cannot measure.|r"])
		else
			status:SetText(format(L["%d spikes recorded, %d of them without a notable addon share (the game itself).%s"],
				db.spikes, db.engine, db.enabled and "" or L[" |cffff8a3dMonitoring is off.|r"]))
		end
		for i, r in ipairs(rows) do
			local e = list[i]
			r.name = e and e.name
			r.hit:SetShown(e ~= nil)
			r[1]:SetText(e and (i .. ". " .. e.name) or "")
			r[2]:SetText(e and format("%.0f", e.s.ms) or "")
			r[3]:SetText(e and tostring(e.s.n) or "")
			r[4]:SetText(e and format("%.0f", e.s.max) or "")
		end
		if not list[1] then rows[1][1]:SetText(L["Nothing yet. Play as usual: kill, loot, fight."]) end
	end)

	-- collapsible sections, all closed at first
	local sec = w:Section("monitoring", L["Monitoring"], 56, "pulse")
	sec:Check(X, -8, L["Chat message per spike"], L["Prints the addons behind each spike to the chat as it happens."],
		function() return db.chat end, function(v) db.chat = v end)
	sec:Slider(260, -8, L["Spike threshold"], 20, 150, 5, function() return db.ms end,
		function(v) db.ms = v end, L["A frame counts as a spike when it takes at least this long and much longer than usual."], 220,
		function(v) return v .. " ms" end)

	local function CurrentStyle() return db.style or "logo" end
	sec = w:Section("style", L["Appearance"], 56, "palette")
	sec:Dropdown(X, -6, L["Style"], 200, UI:StyleChoices(), CurrentStyle, function(v)
		if v == CurrentStyle() then return end
		db.style = v
		UI:AskReload()
	end, L["Colours of SpikeSpotter's window. Applies after reloading the interface."])
	sec:Text(260, -10, L["A new style applies after reloading the interface (/reload)."], 230)
	-- the minimap switch sits with the look in every Bencepo addon (menu audit, Dec 25)
	sec:Check(X, -58, L["Minimap button"], L["Show the SpikeSpotter button at the minimap."],
		function() return not db.minimap.hide end, function(v) db.minimap.hide = not v ApplyMinimap() end)
	sec.h = 82
	sec:WindowLook(UI:Look(db))

	-- settings strings (BencepoUI 33)
	sec = w:Section("share", L["Share settings"], 40, "users")
	sec:ShareSettings(X, -8)
end

local function EnsureSettings()
	if not settingsWin then BuildSettings() end
	return settingsWin
end

---------------------------------------------------------------------------
-- Addon report: one addon's spikes per day, the events around them and plain tips
---------------------------------------------------------------------------
-- Everything is read from the log (the last LOG_MAX spikes); the totals at the top come from the
-- ranking (since the last Reset). Built on first use, in the main window's theme.

local DAYS_SHOWN = 10
local MONTHS = { L["Jan"], L["Feb"], L["Mar"], L["Apr"], L["May"], L["Jun"], L["Jul"], L["Aug"], L["Sep"], L["Oct"], L["Nov"], L["Dec"] }

-- Event groups for the tips, matched by name prefix, first match wins (BAG_UPDATE_COOLDOWN is a
-- cooldown, CHAT_MSG_LOOT is loot): { when, what to try turning off, prefixes }.
local EVENT_GROUPS = {
	{ L["on casts and cooldown updates"], L["its cooldown or action bar features"],
		{ "UNIT_SPELLCAST_", "SPELL_UPDATE_", "ACTIONBAR_", "BAG_UPDATE_COOLDOWN" } },
	{ L["when looting or when items reach your bags"], L["its loot or bag features"],
		{ "LOOT_", "CHAT_MSG_LOOT", "ITEM_DATA_LOAD_RESULT", "GET_ITEM_INFO_RECEIVED", "BAG_", "ITEM_PUSH" } },
	{ L["when combat starts or ends"], L["what it does at the start or end of combat"], { "PLAYER_REGEN_" } },
	{ L["on quest progress (kills, quest items)"], L["its quest tracking or map pins"], { "QUEST_", "UNIT_QUEST_LOG_CHANGED" } },
	{ L["after a loading screen or a zone change"], L["what it does on zone changes"],
		{ "PLAYER_ENTERING_WORLD", "ZONE_CHANGED", "LOADING_SCREEN_", "NEW_WMO_CHUNK" } },
	{ L["on target, mouseover or nameplate changes"], L["its unit frames or nameplates"],
		{ "PLAYER_TARGET_CHANGED", "PLAYER_FOCUS_CHANGED", "UPDATE_MOUSEOVER_UNIT", "NAME_PLATE_" } },
	{ L["on group changes"], L["its group or raid features"], { "GROUP_ROSTER_UPDATE", "RAID_ROSTER_UPDATE", "PARTY_" } },
	{ L["on chat messages"], L["its chat features"], { "CHAT_MSG_" } },
	{ L["when a vendor, bank, mailbox or the auction house opens"], L["its vendor, bank, mail or auction features"],
		{ "MERCHANT_", "BANKFRAME_", "MAIL_", "AUCTION_HOUSE_", "TRADE_" } },
}
local eventGroup = {} -- [event] = group index or false, decided once per name

local function GroupOf(e)
	local g = eventGroup[e]
	if g == nil then
		g = false
		for i = 1, #EVENT_GROUPS do
			for _, p in ipairs(EVENT_GROUPS[i][3]) do
				if e:sub(1, #p) == p then g = i break end
			end
			if g then break end
		end
		eventGroup[e] = g
	end
	return g
end

-- What earlier tests found (CLAUDE.md), only what was seen.
local LOOT_SEEN = L["Seen in earlier tests: busy when looting (ITEM_DATA_LOAD_RESULT, BAG_UPDATE_DELAYED)."]
local QUEST_SEEN = L["Seen in earlier tests: busy on kills with quest progress."]
local KNOWN = {
	ForeverFishing = LOOT_SEEN,
	WaylaidHelper = LOOT_SEEN,
	ItemRack = L["Seen in earlier tests: busy when combat starts or ends (its quick-access snapshots)."],
	QuestieTrace = QUEST_SEEN,
	Guidelime = QUEST_SEEN,
}

local function IsLibrary(name)
	return name:find("^Ace3") or name:find("^Lib") or name == "CallbackHandler-1.0"
end

local function DayLabel(day)
	return format(L["%d %s"], tonumber(day:sub(9, 10)) or 0, MONTHS[tonumber(day:sub(6, 7))] or "")
end

local function CountSorted(counts, limit)
	local list = {}
	for k, n in pairs(counts) do list[#list + 1] = { k, n } end
	tsort(list, ByCount)
	local out = {}
	for i = 1, min(limit, #list) do out[i] = format("%s (%d)", list[i][1], list[i][2]) end
	return tconcat(out, ", ")
end

-- One addon in the log: count, sum and worst of its ms, per day, the events and zones before its
-- spikes, the spikes per event group, and its last spikes (newest first).
local analysed, analysedName, analysedSpikes, analysedLog -- the last result and what it was for
local hit = {} -- event groups already counted for one spike

local function Analyse(name)
	-- the open report refreshes after every spike, the copy button reads the same: parse the log once
	if analysed and analysedName == name and analysedSpikes == db.spikes and analysedLog == db.log then return analysed end
	local a = { n = 0, sum = 0, max = 0, combat = 0, perDay = {}, events = {}, zones = {}, groups = {}, recent = {} }
	local allDays, seenDay = {}, {}
	local log = db.log
	-- top is "name=ms name=ms ..."; a plain search, as folder names may hold spaces
	local first, later = name .. "=", " " .. name .. "="
	for i = #log, 1, -1 do
		local r = log[i]
		local day = type(r.t) == "string" and r.t:sub(1, 10) or "?"
		if not seenDay[day] then
			seenDay[day] = true
			allDays[#allDays + 1] = day
		end
		local top, ms = r.top or "", nil
		local at = 0 ---@type integer?
		if top:sub(1, #first) ~= first then at = top:find(later, 1, true) end
		if at then ms = tonumber(top:match("^[%d%.]+", at + #later)) end
		if ms then
			a.n, a.sum, a.max = a.n + 1, a.sum + ms, max(a.max, ms)
			if r.combat == 1 then a.combat = a.combat + 1 end
			local d = a.perDay[day]
			if not d then
				d = { n = 0, sum = 0, max = 0 }
				a.perDay[day] = d
			end
			d.n, d.sum, d.max = d.n + 1, d.sum + ms, max(d.max, ms)
			wipe(hit)
			for e in (r.events or ""):gmatch("[^,%s]+") do
				a.events[e] = (a.events[e] or 0) + 1
				local g = GroupOf(e)
				if g and not hit[g] then
					hit[g] = true
					a.groups[g] = (a.groups[g] or 0) + 1
				end
			end
			if r.zone and r.zone ~= "" then a.zones[r.zone] = (a.zones[r.zone] or 0) + 1 end
			if #a.recent < 10 then a.recent[#a.recent + 1] = { r = r, ms = ms } end
		end
	end
	-- the newest days with any spike, oldest first, for the chart
	tsort(allDays)
	a.days = {}
	for i = max(1, #allDays - DAYS_SHOWN + 1), #allDays do a.days[#a.days + 1] = allDays[i] end
	analysed, analysedName, analysedSpikes, analysedLog = a, name, db.spikes, db.log
	return a
end

local function Tips(name, a)
	local tips = {}
	if KNOWN[name] then tips[#tips + 1] = KNOWN[name] end
	if IsLibrary(name) then
		tips[#tips + 1] = format(L["%s is a library: it runs code for the addons built on it, so the cause is one of those. Turn them off one at a time and watch %s in the ranking."], name, name)
	end
	if a.n > 0 then
		local groups = {}
		for g, c in pairs(a.groups) do
			if c >= 2 and c >= a.n / 3 then groups[#groups + 1] = { g, c } end
		end
		tsort(groups, ByCount)
		for i = 1, min(2, #groups) do
			local g, c = EVENT_GROUPS[groups[i][1]], groups[i][2]
			tips[#tips + 1] = format(L["%s was busy %s (%d of its %d logged spikes): try turning off %s."], name, g[1], c, a.n, g[2])
		end
		if a.n >= 3 and a.combat >= a.n * 0.6 then
			tips[#tips + 1] = L["Most of its spikes were in combat: look in its options for something it can do less of while you fight."]
		end
		if a.n >= 5 and a.sum / a.n < db.ms * 0.25 then
			tips[#tips + 1] = format(L["Small but frequent: %.0f ms on average. It adds to spikes more than it causes them alone."], a.sum / a.n)
		end
		if a.n < 3 then
			tips[#tips + 1] = format(a.n == 1 and L["Only %d logged spike so far: play longer before you judge it."] or L["Only %d logged spikes so far: play longer before you judge it."], a.n)
		end
	end
	if db.spikes >= 10 and db.engine >= db.spikes * 0.5 then
		tips[#tips + 1] = L["Half or more of all spikes are the game's own: turning addons off will not remove those."]
	end
	tips[#tips + 1] = L["To be sure: click Reset, turn it off, play the same way for a while and compare the ranking."]
	return tips
end

-- Plain text for a bug report to the addon's author.
local function Summary(name, a)
	local s = db.byAddon[name] or { n = 0, ms = 0, max = 0 }
	local okV, v = pcall(C_AddOns.GetAddOnMetadata, name, "Version")
	local ver = okV and type(v) == "string" and v or ""
	-- a dev copy keeps the packager's placeholder ("@project-version@"): it says "dev" instead
	if ver:find("@") then ver = "dev" end
	local lines = {
		format("%s%s: frame time spikes measured with SpikeSpotter", name, ver ~= "" and (" " .. ver) or ""),
		format("Client %s, SpikeSpotter %s, %s", Stamp()),
		format("Since the last Reset: in %d spikes (frames over %d ms), %.0f ms on average, worst %.0f ms.", s.n, db.ms, Avg(s), s.max),
		format("Logged: %d of the last %d spikes, %d of them in combat.", a.n, #db.log, a.combat),
		"Events just before its spikes: " .. (a.n > 0 and CountSorted(a.events, 8) or "-"),
		"Zones: " .. (next(a.zones) and CountSorted(a.zones, 5) or "-"),
		"",
		"Its last spikes (time | its ms | frame ms | events):",
	}
	for _, e in ipairs(a.recent) do
		lines[#lines + 1] = format("%s | %.1f | %s | %s", e.r.t or "", e.ms, tostring(e.r.frame), e.r.events or "")
	end
	lines[#lines + 1] = ""
	lines[#lines + 1] = "Measured with the client's addon profiler (C_AddOnProfiler, LastTime): a spike is a frame over the threshold and much longer than usual; its ms is the time this addon used in that frame."
	return tconcat(lines, "\n")
end

local reportPick -- the addon shown in the report

-- The addon to show: the one picked while it is in the ranking, else the top of the ranking.
local function Pick()
	if not (reportPick and db.byAddon[reportPick]) then
		local first = Ranking()[1]
		reportPick = first and first.name
	end
	return reportPick
end

local function BuildReport()
	local T = settingsWin.T
	reportWin = UI:CreateWindow({
		name = "SpikeSpotterReportFrame", title = L["Addon report"], addon = "SpikeSpotter", compact = true,
		width = 520, theme = T, db = db, posKey = "reportPoint",
	})
	local w = reportWin
	local CHART_H, BAR_H = 128, 50
	local b = w:Banner(470)
	b:Dropdown(0, 0, L["Addon"], 260, function()
		local items = {}
		for _, e in ipairs(Ranking()) do items[#items + 1] = { e.name, format("%s (%d)", e.name, e.s.n) } end
		return items
	end, Pick, function(v) reportPick = v end,
		L["The addons of the ranking, most total time first."], L["Nothing recorded yet"])
	local copy = b:Button(L["Copy for its author"], 180, function()
		local name = Pick()
		if not name then return end
		ShowCopy(Summary(name, Analyse(name)), L["%s summary: Ctrl+C to copy"]:format(name))
	end, L["A short summary to paste into a bug report or a comment for the addon's author."], "copy")
	copy:SetPoint("TOPLEFT", b, "TOPLEFT", 496 - copy:GetWidth(), -18)
	local stats = b:Text(0, -50, "", 496)
	stats:SetTextColor(T.text[1], T.text[2], T.text[3])

	-- the chart on a card: spikes per day, the count over the bar, the average under the date
	local card = Card(b, -86, CHART_H, T)
	local caption = Accent(card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"), T)
	caption:SetPoint("TOPLEFT", 10, -8)
	caption:SetText(L["Spikes per day (average ms under the date)"])
	local empty = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	empty:SetPoint("CENTER", 0, -6)
	empty:SetTextColor(T.muted[1], T.muted[2], T.muted[3])
	local colW = floor((496 - 20) / DAYS_SHOWN)
	local cols = {}
	for i = 1, DAYS_SHOWN do
		local x = 10 + (i - 1) * colW
		local c = CreateFrame("Frame", nil, card)
		c:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", x, 8)
		c:SetSize(colW, CHART_H - 30)
		c.bar = c:CreateTexture(nil, "ARTWORK")
		c.bar:SetColorTexture(T.accent[1], T.accent[2], T.accent[3], 0.85)
		c.bar:SetWidth(colW - 14)
		c.bar:SetPoint("BOTTOM", c, "BOTTOM", 0, 28)
		c.count = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		c.count:SetPoint("BOTTOM", c.bar, "TOP", 0, 2)
		c.day = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		c.day:SetPoint("BOTTOM", c, "BOTTOM", 0, 14)
		c.day:SetTextColor(T.text[1], T.text[2], T.text[3])
		c.avg = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		c.avg:SetPoint("BOTTOM", c, "BOTTOM", 0, 0)
		c.avg:SetTextColor(T.text[1], T.text[2], T.text[3])
		c:EnableMouse(true)
		Tip(c, "ANCHOR_TOP", function(self) if self.tip then return self.tip[1], self.tip[2] end end)
		cols[i] = c
	end

	Accent(b:Text(0, -224, L["Events just before its spikes"], 496), T)
	local evText = b:Text(0, -240, "", 496)
	evText:SetTextColor(T.text[1], T.text[2], T.text[3])
	local tipsHead = Accent(b:Text(0, -276, L["Tips"], 496), T)
	local tips = b:Text(0, -292, "", 496)
	tips:SetTextColor(T.text[1], T.text[2], T.text[3])
	tips:SetSpacing(3)

	w:OnRefresh(function()
		local name = Pick()
		if not name then
			stats:SetText(L["Nothing recorded yet. Play as usual, then come back here."])
			evText:SetText("")
			tips:SetText("")
			empty:SetText(L["No spikes yet"])
			for _, c in ipairs(cols) do c:Hide() end
			return
		end
		local a, s = Analyse(name), db.byAddon[name]
		stats:SetText(format(L["Since the last Reset: %d spikes, %.0f ms on average, worst %.0f ms. In the log: %d of the last %d spikes, %d of them in combat."],
			s.n, Avg(s), s.max, a.n, #db.log, a.combat))
		local top = 0
		for _, day in ipairs(a.days) do
			local d = a.perDay[day]
			if d and d.n > top then top = d.n end
		end
		empty:SetText(top == 0 and L["Not in the log (older spikes are dropped after %d)"]:format(LOG_MAX) or "")
		for i, c in ipairs(cols) do
			local day = a.days[i]
			c:SetShown(day ~= nil and top > 0)
			if day and top > 0 then
				local d = a.perDay[day]
				local n = d and d.n or 0
				c.bar:SetHeight(max(1, floor(BAR_H * n / top + 0.5)))
				c.bar:SetAlpha(n > 0 and 1 or 0.25)
				c.count:SetText(n > 0 and tostring(n) or "")
				c.day:SetText(DayLabel(day))
				c.avg:SetText(n > 0 and format("%.0f ms", d.sum / n) or "")
				c.tip = { DayLabel(day), n > 0 and format(L["%d spikes, %.0f ms on average, worst %.0f ms."], n, d.sum / n, d.max) or L["No spikes that day."] }
			end
		end
		evText:SetText(a.n > 0 and CountSorted(a.events, 6) or "-")
		-- long event names take three lines: the tips start below them
		local y = min(-276, -240 - math.ceil(evText:GetStringHeight() or 0) - 8)
		tipsHead:SetPoint("TOPLEFT", 0, y)
		tips:SetPoint("TOPLEFT", 0, y - 16)
		local t = Tips(name, a)
		for i = 1, #t do t[i] = "- " .. t[i] end
		tips:SetText(tconcat(t, "\n"))
	end)
end

-- name: the addon to show; none: the one shown last, else the top of the ranking.
function ShowAddonReport(name)
	if not db then return end
	EnsureSettings()
	if not reportWin then BuildReport() end
	if name then reportPick = name end
	if reportWin:IsShown() then reportWin:Refresh() else reportWin:Show() end
	reportWin:Raise()
end

local function ToggleSettings()
	if not db then return end
	EnsureSettings():Toggle()
end

SpikeSpotter_OnCompartmentClick = ToggleSettings

local function RegisterMinimap()
	local LDB = LibStub("LibDataBroker-1.1", true)
	LDBIcon = LibStub("LibDBIcon-1.0", true)
	if not (LDB and LDBIcon) then return end
	local obj = LDB:NewDataObject(ADDON, {
		type = "launcher",
		text = ADDON,
		icon = "Interface\\AddOns\\SpikeSpotter\\Icons\\minimap",
		OnClick = function(_, button)
			if button == "LeftButton" then ToggleSettings() end
		end,
		OnTooltipShow = function(tt)
			tt:AddLine(ADDON)
			tt:AddLine(L["|cffffffffLeft-click:|r settings"], 0.8, 0.8, 0.8)
		end,
	})
	LDBIcon:Register(ADDON, obj, db.minimap)
end

local function RegisterSettings()
	if not (Settings and Settings.RegisterVerticalLayoutCategory and Settings.RegisterAddOnCategory) then return end
	local category, layout = Settings.RegisterVerticalLayoutCategory("SpikeSpotter")
	if layout and CreateSettingsButtonInitializer then
		layout:AddInitializer(CreateSettingsButtonInitializer(L["SpikeSpotter has its own window"], L["Open"], function()
			-- the game's options stay open under it: HideUIPanel from addon code taints the game's
			-- panels (as closing the auction house did, BencepoUI minor 14)
			if not db then return end
			EnsureSettings():Show()
		end, L["Opens the SpikeSpotter window. It can be dragged anywhere and stays open while you play."], true))
	end
	Settings.RegisterAddOnCategory(category)
end

SLASH_SPIKESPOTTER1 = "/spike"
SLASH_SPIKESPOTTER2 = "/spikespotter"
SLASH_SPIKESPOTTER3 = "/ss"
SlashCmdList.SPIKESPOTTER = function(msg) -- /spike, /spike menu or /spike settings: the window
	UI:Trail(ADDON, "/spike " .. tostring(msg or ""))
	ToggleSettings()
end

---------------------------------------------------------------------------
-- Start
---------------------------------------------------------------------------

local boot = CreateFrame("Frame")
boot:RegisterEvent("PLAYER_LOGIN")
boot:SetScript("OnEvent", function(self)
	self:UnregisterEvent("PLAYER_LOGIN")
	SpikeSpotterDB = SpikeSpotterDB or {}
	db = SpikeSpotterDB
	for k, v in pairs(DEFAULTS) do
		if db[k] == nil then db[k] = v end
	end
	db.byAddon = db.byAddon or {}
	db.log = db.log or {}
	db.minimap = db.minimap or {}
	-- 1.1.0 kept the minimap setting as showMinimap; LibDBIcon's own minimap.hide is the only one now.
	if db.showMinimap ~= nil then
		db.minimap.hide = not db.showMinimap
		db.showMinimap = nil
	end
	db.quiet = nil
	RegisterMinimap()
	pcall(RegisterSettings)
	-- Report a bug, What's new and settings strings (BencepoUI 33): threshold, chat, look; no log
	pcall(function()
		UI:Register(ADDON, { sv = db, bugUrl = BUG_URL, site = "https://bencepo.github.io/spikespotter/",
			whatsNew = ns.WhatsNew, theme = function() return settingsWin and settingsWin.T or Theme() end,
			share = { version = 1, db = function() return db end,
				-- an imported "Watch for spikes" counts at once, also without the reload
				after = Apply,
				keys = { { "ms", L["Spike threshold"] }, { "enabled", L["Watch for spikes"] }, { "chat", L["Chat line per spike"] }, "style", "look" } } })
	end)
	if not (P and M and P.GetAddOnMetric and M.LastTime) then
		print(PREFIX .. L["this client has no addon profiler (C_AddOnProfiler), SpikeSpotter cannot measure."])
		return
	end
	GetAddOnMetric = P.GetAddOnMetric
	LAST_TIME = M.LastTime
	monitor = CreateFrame("Frame")
	eventFrame = CreateFrame("Frame")
	eventFrame:SetScript("OnEvent", OnEvent)
	Apply()
end)
