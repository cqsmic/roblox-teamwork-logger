--!nocheck
-- Roblox Teamwork Logger: a Studio plugin that logs who worked on a game, per account and device, and gives the work a value.
--
-- What it can touch, so you can check it yourself:
--   * Writes only to the open game's own DataStore "WorkLog_v1" and to this plugin's local settings.
--   * Makes no web requests, holds no keys or passwords, and never downloads or runs other code.
--   * Records nothing live until the project lead turns it on for the game AND you press Start logging.
--   * Records 5-minute blocks (hands-on / AI / open), a count of edits, and names of scripts you edit. Never their contents.
--   * Teammates in the same Studio session are only added to the list by username, so missing work shows up.
--   * The project lead can import the place's version history, which Roblox already shows to everyone who can edit the game.

local STORE = "WorkLog_v1"
local SLOTS = 288 -- 5-minute blocks in a day, UTC
-- p = Studio open, t = a version was saved with others in the session, s = saved alone, a = AI working, h = hands-on
local RANK = { ["."] = 0, p = 1, t = 2, s = 3, a = 4, h = 5 }
local SAVE_EVERY = 120
local REFRESH_EVERY = 60 -- while the window is open
local RATES = { hands = 10, ai = 3, alone = 3, together = 0 }

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local DSS = game:GetService("DataStoreService")
local CHS = game:GetService("ChangeHistoryService")
local SES = game:GetService("ScriptEditorService")
local Studio = game:GetService("StudioService")
local UIS = game:GetService("UserInputService")
local Selection = game:GetService("Selection")
local Http = game:GetService("HttpService") -- only for GenerateGUID

if RunService:IsRunning() then
	-- A playtest: leave a local note for the Edit copy of this plugin that a person is playing.
	if RunService:IsClient() then
		local last = 0
		UIS.InputBegan:Connect(function()
			if os.time() - last >= 20 then
				last = os.time()
				plugin:SetSetting("PlayInput", last)
			end
		end)
	end
	return
end

for _ = 1, 60 do
	if game.GameId ~= 0 then break end
	task.wait(1)
end
if game.GameId == 0 then return end -- not a published game, so there is nowhere to save

----------------------------------------------------------------- time blocks
local function expand(rle)
	local out, n = {}, 0
	for ch, count in string.gmatch(rle, "([%.ptsah])(%d*)") do
		for _ = 1, math.min(tonumber(count) or 1, SLOTS) do
			n += 1
			if n <= SLOTS then out[n] = ch end
		end
	end
	for i = n + 1, SLOTS do out[i] = "." end
	return out
end

local function pack(slots)
	local out, i, last = {}, 1, SLOTS
	while last > 0 and slots[last] == "." do last -= 1 end
	while i <= last do
		local j = i
		while j < last and slots[j + 1] == slots[i] do j += 1 end
		table.insert(out, slots[i] .. (j > i and tostring(j - i + 1) or ""))
		i = j + 1
	end
	return table.concat(out)
end

-- The stronger mark wins, so two windows, two PCs or two accounts at the same time never add time twice.
local function merge(a, b)
	local x, y = expand(a or ""), expand(b or "")
	for i = 1, SLOTS do
		if RANK[y[i]] > RANK[x[i]] then x[i] = y[i] end
	end
	return pack(x)
end

local function count(rle)
	local c = { h = 0, a = 0, s = 0, t = 0, p = 0 }
	for _, ch in expand(rle or "") do
		if c[ch] then c[ch] += 1 end
	end
	return c
end

-- Rates saved before version history could be imported have no values for saves.
local function ratesOf(r)
	local out = table.clone(RATES)
	for k, v in r or {} do out[k] = v end
	return out
end
local function value(c, rates)
	return (c.h * rates.hands + c.a * rates.ai + c.s * rates.alone + c.t * rates.together) / 12
end

local function utcDay(t) return os.date("!%Y-%m-%d", t) end
local function utcSlot(t) local d = os.date("!*t", t) return (d.hour * 60 + d.min) // 5 + 1 end

----------------------------------------------------------------- who is who
local me = Studio:GetUserId()
local lead -- UserId of the game's owner, or of the group's owner
pcall(function()
	if game.CreatorType == Enum.CreatorType.Group then
		lead = game:GetService("GroupService"):GetGroupInfoAsync(game.CreatorId).Owner.Id
	else
		lead = game.CreatorId
	end
end)

local settings, records, names = {}, {}, {}

-- Linked accounts count as one person.
local function person(uid)
	return settings.links and settings.links[tostring(uid)] or uid
end
local function isLead() return lead ~= nil and person(me) == person(lead) end

-- Returns the approver's UserId, or nil. Nobody can approve their own work, from any linked account,
-- except the project lead, and then the window says so.
local function approvedBy(item, owner)
	local own
	for uid in item.ok or {} do
		uid = tonumber(uid)
		if person(uid) ~= person(owner) then return uid end
		if lead and person(uid) == person(lead) then own = uid end
	end
	return own
end

-- Totals for one person over all their accounts. from/to are "YYYY-MM-DD" or nil.
local function totals(accounts, rates, from, to)
	local t = { hands = 0, ai = 0, alone = 0, together = 0, claimed = 0, edits = 0, points = 0, pending = 0, live = 0, days = {}, devices = {}, work = {}, scripts = {} }
	local function inside(d) return (not from or d >= from) and (not to or d <= to) end
	local byDay, pend = {}, {}
	for _, uid in accounts do
		local rec = records[uid] or {}
		for id, dev in rec.devices or {} do
			local ok = not dev.imp or approvedBy(dev, uid) ~= nil
			local row = { uid = uid, id = id, dev = dev, hands = 0, ai = 0, alone = 0, together = 0, ok = ok }
			if not dev.imp then t.live += 1 end
			for day, d in dev.days or {} do
				if inside(day) then
					local c = count(d.s)
					row.hands += c.h / 12
					row.ai += c.a / 12
					row.alone += c.s / 12
					row.together += c.t / 12
					local into = ok and byDay or pend
					into[day] = merge(into[day], d.s)
					for _, n in d.e or {} do t.edits += n end
					for _, n in d.f or {} do
						t.scripts[day] = t.scripts[day] or {}
						if not table.find(t.scripts[day], n) then table.insert(t.scripts[day], n) end
					end
				end
			end
			table.insert(t.devices, row)
		end
		for _, w in rec.work or {} do
			if inside(w.date) then
				local ok = approvedBy(w, uid) ~= nil
				if ok then t.claimed += w.hours else t.pending += w.hours * rates.hands end
				table.insert(t.work, { uid = uid, w = w, ok = ok })
			end
		end
	end
	table.sort(t.devices, function(a, b)
		if a.uid ~= b.uid then return a.uid < b.uid end
		return (a.dev.n or 0) < (b.dev.n or 0)
	end)
	for day, s in byDay do
		local c = count(s)
		t.hands += c.h / 12
		t.ai += c.a / 12
		t.alone += c.s / 12
		t.together += c.t / 12
		t.points += value(c, rates)
		t.days[day] = { hands = c.h / 12, ai = c.a / 12, saved = (c.s + c.t) / 12 }
	end
	for day, s in pend do -- only what approval would add on top of time that already counts
		t.pending += value(count(merge(byDay[day], s)), rates) - value(count(byDay[day]), rates)
	end
	t.points += t.claimed * rates.hands
	return t
end

----------------------------------------------------------------- storage
local store
local function update(k, uid, fn)
	local err
	for try = 1, 4 do
		local ok, res = pcall(function()
			return store:UpdateAsync(k, function(old)
				return fn(old or {}), uid and { uid } or {}
			end)
		end)
		if ok then return res end
		err = res
		task.wait(2 ^ try)
	end
	return nil, tostring(err)
end

local joined = {}
local function joinTeam(uid)
	if joined[uid] or settings.team and table.find(settings.team, uid) then return end
	local s, err = update("Settings", nil, function(s)
		s.team = s.team or {}
		if table.find(s.team, uid) then return nil end
		table.insert(s.team, uid)
		return s
	end)
	if not err then joined[uid] = true end
	if s then settings = s end
end

local function fetchName(id)
	local ok, name = pcall(function() return Players:GetNameFromUserIdAsync(id) end)
	return ok and name or nil -- a deleted account has no name
end

local loadErr
local function read()
	store = store or DSS:GetDataStore(STORE)
	local s = store:GetAsync("Settings") or {}
	local ids, recs = {}, {}
	local function add(id) if id and not table.find(ids, id) then table.insert(ids, id) end end
	add(lead)
	for _, id in s.team or {} do add(id) end
	for alt, main in s.links or {} do add(tonumber(alt)) add(main) end
	if s.enabled then
		for _, id in ids do
			recs[id] = store:GetAsync("User_" .. id) or {}
			names[id] = recs[id].name or names[id] or fetchName(id)
		end
	end
	names[me] = names[me] or fetchName(me)
	return s, recs
end
local function load()
	local ok, s, recs = pcall(read)
	if ok then settings, records = s, recs end
	loadErr = not ok and tostring(s) or nil
end

----------------------------------------------------------------- recorder
local CONSENT = "Consent_" .. game.GameId .. "_" .. me
local consent = plugin:GetSetting(CONSENT) == true
local paused = plugin:GetSetting("Paused") == true
local deviceId = plugin:GetSetting("Device_" .. me)
if type(deviceId) ~= "string" then
	deviceId = string.sub(Http:GenerateGUID(false), 1, 8) -- random, not read from the PC
	plugin:SetSetting("Device_" .. me, deviceId)
end
local session = string.sub(Http:GenerateGUID(false), 1, 6)
local running, started, status = true, false, "not started"
local mine, conns = {}, {}
local aiOpen, lastAI = false, 0

local function active() return running and started and consent and settings.enabled and not paused end

local function bucket()
	local day = utcDay(os.time())
	mine[day] = mine[day] or { slots = expand(""), edits = 0, scripts = {} }
	return mine[day]
end
local function mark(ch)
	if not active() then return end
	local b, i = bucket(), utcSlot(os.time())
	if RANK[ch] > RANK[b.slots[i]] then b.slots[i] = ch end
end
local function edit(name)
	if not active() then return end
	local b = bucket()
	b.edits += 1
	if name then b.scripts[name] = true end
end

-- Studio names edits by its Assistant, and by AI tools working through it, "Assistant N".
local function byPerson() return not aiOpen and os.clock() - lastAI > 1.5 end
local function on(sig, fn) table.insert(conns, sig:Connect(fn)) end

local function listen()
	on(CHS.OnRecordingStarted, function(name)
		if string.find(name, "^Assistant") then
			aiOpen, lastAI = true, os.clock()
			mark("a")
		end
	end)
	on(CHS.OnRecordingFinished, function(name, _, _, op)
		local ai = string.find(name, "^Assistant") ~= nil
		if ai then aiOpen, lastAI = false, os.clock() end
		if ai or op == Enum.FinishRecordingOperation.Commit then mark(ai and "a" or "h") end
		if op == Enum.FinishRecordingOperation.Commit then edit() end
	end)
	local function human() if byPerson() then mark("h") end end
	on(UIS.InputBegan, human)
	on(Selection.SelectionChanged, human)
	on(Studio:GetPropertyChangedSignal("ActiveScript"), human)
	local lastEdit = {}
	on(SES.TextDocumentDidChange, function(doc, changes)
		local src = Studio.ActiveScript
		if not src or not byPerson() then return end
		local ok, same = pcall(function() return doc:GetScript() == src end)
		if not ok or not same then return end
		-- A teammate can type in the script I have open, so only changes at my own cursor count.
		local line = doc:GetSelectionStart()
		for _, c in changes do
			local _, added = string.gsub(c.text, "\n", "")
			if line >= c.range.start.line - 1 and line <= c.range["end"].line + added + 1 then
				mark("h")
				if os.clock() - (lastEdit[src] or -60) > 30 then
					lastEdit[src] = os.clock()
					edit(src.Name)
				end
				break
			end
		end
	end)
end

local function save()
	if next(mine) then
		local now = os.time()
		local old = utcDay(now - 60 * 86400)
		local _, err = update("User_" .. me, me, function(rec)
			rec.name = names[me] or rec.name
			rec.devices = rec.devices or {}
			local dev = rec.devices[deviceId]
			if not dev then
				local n = 1
				for _, d in rec.devices do if not d.imp then n += 1 end end
				dev = { n = n, label = "Device " .. n, first = now, days = {} }
				rec.devices[deviceId] = dev
			end
			dev.last = now
			for day, b in mine do
				local d = dev.days[day] or { s = "" }
				d.s = merge(d.s, pack(b.slots))
				d.e = d.e or {}
				d.e[session] = math.max(d.e[session] or 0, b.edits)
				d.f = d.f or {}
				for n in b.scripts do
					if #d.f < 40 and not table.find(d.f, n) then table.insert(d.f, n) end
				end
				dev.days[day] = d
			end
			for day, d in dev.days do if day < old then d.f = nil end end -- script names are kept 60 days
			return rec
		end)
		status = err and ("not saved yet: " .. err) or ("saved " .. os.date("%H:%M"))
		if not err then
			for day in mine do if day < utcDay(now) then mine[day] = nil end end
		end
	end
end

----------------------------------------------------------------- actions
local function setSettings(fn)
	if not isLead() then return end
	local s = update("Settings", nil, fn)
	if s then settings = s end
end

local function approve(uid, field, id)
	if person(uid) == person(me) and not isLead() then return end
	update("User_" .. uid, uid, function(rec)
		local item = field == "device" and rec.devices and rec.devices[id]
		for _, w in field == "work" and rec.work or {} do if w.id == id then item = w end end
		if not item then return nil end
		item.ok = item.ok or {}
		item.ok[tostring(me)] = os.time()
		return rec
	end)
end

local function addWork(title, hours, day)
	update("User_" .. me, me, function(rec)
		rec.name = names[me] or rec.name
		rec.work = rec.work or {}
		table.insert(rec.work, { id = string.sub(Http:GenerateGUID(false), 1, 8), date = day, title = string.sub(title, 1, 120), hours = hours, at = os.time() })
		return rec
	end)
end

-- Text from worklog_history.py. Each PC has its own id, so history from a second PC is added, never swapped in.
local function putPast(uid, id, label, days)
	update("User_" .. uid, uid, function(rec)
		rec.name = names[uid] or rec.name
		rec.devices = rec.devices or {}
		local dev = rec.devices[id] or { n = 0, imp = true, first = os.time(), days = {} }
		dev.label = label
		dev.last = os.time()
		for day, s in days do
			local was = dev.days[day] and dev.days[day].s or ""
			local now = merge(was, s)
			if now ~= was then
				dev.days[day] = { s = now }
				dev.ok = nil -- new time needs a new approval
			end
		end
		rec.devices[id] = dev
		return rec
	end)
end

local function importHistory(text)
	local pc = string.match(text, "pc=(%x+)") or "manual"
	local label = string.match(text, "name=([%w _%-]+)")
	local days, n, limit = {}, 0, utcDay(os.time() + 86400)
	for day, rle in string.gmatch(text, "(%d%d%d%d%-%d%d%-%d%d) ([%.pah%d]+)") do
		if day >= "2006-01-01" and day <= limit and n < 3000 then
			days[day] = pack(expand(rle))
			n += 1
		end
	end
	if n == 0 then return 0 end
	putPast(me, "pc_" .. string.sub(pc, 1, 12), "Past work, " .. string.sub(label or "imported", 1, 30), days)
	return n
end

-- Text from worklog_versions.py: the whole team's saved versions of one place. Project lead only.
local function importSaves(text)
	if not isLead() then return 0 end
	local place, limit = string.match(text, "place=(%d+)"), utcDay(os.time() + 86400)
	local people, uid, n = {}, nil, 0
	for part in string.gmatch(text, "[^;]+") do
		uid = tonumber(string.match(part, "^%s*u(%d+)%s*$")) or uid
		local day, rle = string.match(part, "(%d%d%d%d%-%d%d%-%d%d) ([%.st%d]+)")
		if uid and day and day >= "2006-01-01" and day <= limit and n < 20000 then
			people[uid] = people[uid] or {}
			people[uid][day] = pack(expand(rle))
			n += 1
		end
	end
	for id, days in people do
		putPast(id, "saves_" .. string.sub(place or "0", 1, 20), "Saved versions of the game", days)
		joinTeam(id)
	end
	return n
end

local function findUser(name)
	local ok, id = pcall(function() return Players:GetUserIdFromNameAsync(name) end)
	return ok and id or nil
end

----------------------------------------------------------------- window
local C = {
	bg = Color3.fromRGB(30, 31, 36), card = Color3.fromRGB(42, 44, 51), line = Color3.fromRGB(62, 65, 75),
	text = Color3.fromRGB(236, 238, 243), dim = Color3.fromRGB(160, 165, 178), accent = Color3.fromRGB(86, 156, 255),
	warn = Color3.fromRGB(255, 190, 92), good = Color3.fromRGB(96, 208, 140),
}
local host = plugin:CreateDockWidgetPluginGuiAsync("RobloxTeamworkLogger", DockWidgetPluginGuiInfo.new(Enum.InitialDockState.Float, false, false, 540, 720, 380, 320))
host.Title = "Teamwork Logger"
local open = plugin:CreateToolbar("Teamwork Logger"):CreateButton("Teamwork Logger", "Who worked on what, and each person's share", "")
open.ClickableWhenViewportHidden = true
open.Click:Connect(function() host.Enabled = not host.Enabled end)

local scroll = Instance.new("ScrollingFrame")
scroll.Size = UDim2.fromScale(1, 1)
scroll.BackgroundColor3 = C.bg
scroll.BorderSizePixel = 0
scroll.ScrollBarThickness = 8
scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
scroll.CanvasSize = UDim2.new()
scroll.Parent = host

local order, busy, clicks, boxes = 0, false, 0, {}
local function pad(p, n)
	local u = Instance.new("UIPadding")
	u.PaddingTop, u.PaddingBottom, u.PaddingLeft, u.PaddingRight = UDim.new(0, n), UDim.new(0, n), UDim.new(0, n), UDim.new(0, n)
	u.Parent = p
end
local function round(p, n)
	local r = Instance.new("UICorner")
	r.CornerRadius = UDim.new(0, n)
	r.Parent = p
end
local function list(p, gap, horizontal)
	local l = Instance.new("UIListLayout")
	l.Padding = UDim.new(0, gap)
	l.SortOrder = Enum.SortOrder.LayoutOrder
	if horizontal then
		l.FillDirection = Enum.FillDirection.Horizontal
		l.VerticalAlignment = Enum.VerticalAlignment.Center
		l.Wraps = true
	end
	l.Parent = p
end
local function frame(parent)
	order += 1
	local f = Instance.new("Frame")
	f.Size = UDim2.fromScale(1, 0)
	f.AutomaticSize = Enum.AutomaticSize.Y
	f.BackgroundTransparency = 1
	f.BorderSizePixel = 0
	f.LayoutOrder = order
	f.Parent = parent
	return f
end
local function card(parent)
	local f = frame(parent)
	f.BackgroundColor3 = C.card
	f.BackgroundTransparency = 0
	list(f, 6)
	pad(f, 12)
	round(f, 8)
	return f
end
local function rowOf(parent)
	local f = frame(parent)
	list(f, 8, true)
	return f
end
local function label(parent, text, size, color, bold)
	order += 1
	local l = Instance.new("TextLabel")
	l.Size = UDim2.fromScale(1, 0)
	l.AutomaticSize = Enum.AutomaticSize.Y
	l.BackgroundTransparency = 1
	l.Font = bold and Enum.Font.GothamBold or Enum.Font.Gotham
	l.TextSize = size or 13
	l.TextColor3 = color or C.text
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.TextWrapped = true
	l.RichText = false
	l.Text = text
	l.LayoutOrder = order
	l.Parent = parent
	return l
end
local function style(o, w)
	order += 1
	o.Size = UDim2.fromOffset(w, 30)
	o.BackgroundColor3 = C.line
	o.BorderSizePixel = 0
	o.Font = Enum.Font.GothamMedium
	o.TextSize = 13
	o.TextColor3 = C.text
	o.RichText = false
	o.LayoutOrder = order
	round(o, 6)
end
local function button(parent, text, w, fn, lit)
	local b = Instance.new("TextButton")
	style(b, w)
	b.Text = text
	if lit then b.BackgroundColor3 = C.accent end
	b.Parent = parent
	b.Activated:Connect(function()
		if busy then return end
		busy = true
		clicks += 1
		local ok, err = pcall(fn)
		busy = false
		if not ok then warn("[Teamwork Logger] " .. tostring(err)) end
	end)
	return b
end
local function box(parent, hint, w, value)
	local b = Instance.new("TextBox")
	style(b, w)
	b.BackgroundColor3 = C.bg
	b.PlaceholderText = hint
	b.PlaceholderColor3 = C.dim
	b.ClearTextOnFocus = false
	b.Text = value or ""
	b.ClipsDescendants = true
	b.Parent = parent
	boxes[b] = b.Text
	return b
end

local function comma(n)
	local s = tostring(math.floor(n + 0.5))
	while true do
		local r, k = string.gsub(s, "^(%-?%d+)(%d%d%d)", "%1,%2")
		s = r
		if k == 0 then return s end
	end
end
local function hrs(n) return string.format("%.1f h", n) end
local function nameOf(uid) return names[uid] or tostring(uid) end
local function noteOf(item, owner)
	local by = approvedBy(item, owner)
	if not by then return "  (needs approval)" end
	if person(by) == person(owner) then return "  (self-approved by project lead " .. nameOf(by) .. ")" end
	return "  (approved by " .. nameOf(by) .. ")"
end

local period, revenue, page, headLine = "month", 0, nil, nil
local function range()
	local d = os.date("!*t")
	if period == "month" then return string.format("%04d-%02d-01", d.year, d.month), nil end
	if period == "last" then
		local y, m = d.year, d.month - 1
		if m == 0 then y, m = y - 1, 12 end
		return string.format("%04d-%02d-01", y, m), string.format("%04d-%02d-31", y, m)
	end
	return nil, nil
end

local draw, begin
local function reload()
	load()
	draw()
end

local RECORDS = "Saved for everyone on this project to see: 5-minute blocks (hands-on, AI, or just open), number of edits, and names of scripts you edit. Never what's in them. Only in this game."

local function drawPeople()
	local from, to = range()
	local rates, out = ratesOf(settings.rates), settings.excluded or {}
	local groups = {}
	for uid in records do
		local p = person(uid)
		groups[p] = groups[p] or {}
		table.insert(groups[p], uid)
	end
	local rows, total, gaps, unclear = {}, 0, {}, 0
	for p, accounts in groups do
		local t = totals(accounts, rates, from, to)
		local left = out[tostring(p)]
		if not left then
			total += t.points
			unclear = math.max(unclear, t.together)
			if t.live == 0 then table.insert(gaps, nameOf(p) .. " (no logger)") end
			if t.pending > 0 then table.insert(gaps, nameOf(p) .. " (waiting for approval)") end
		end
		table.insert(rows, { p = p, accounts = accounts, t = t, left = left })
	end
	table.sort(rows, function(a, b)
		if a.t.points ~= b.t.points then return a.t.points > b.t.points end
		return a.p < b.p
	end)

	local split = card(page)
	label(split, "Share of the work", 17, C.text, true)
	local pr = rowOf(split)
	for _, p in { { "month", "This month" }, { "last", "Last month" }, { "all", "All time" } } do
		button(pr, p[2], 96, function() period = p[1] draw() end, period == p[1])
	end
	local rv = box(pr, "Robux to split", 130, revenue > 0 and tostring(revenue) or "")
	rv.FocusLost:Connect(function()
		revenue = tonumber((string.gsub(rv.Text, "[^%d]", ""))) or 0
		draw()
	end)
	if #gaps > 0 then
		label(split, "NOT FINAL. Still missing: " .. table.concat(gaps, ", ") .. ". Don't pay from these shares yet.", 13, C.warn, true)
	end

	if unclear > 0 and rates.together == 0 then
		label(split, "Time saved with others in Studio counts as 0 points right now. Roblox doesn't say who made those changes, so agree on a value as a team.", 13, C.warn)
	end

	for _, r in rows do
		local t = r.t
		local f = card(page)
		local share = total > 0 and not r.left and t.points / total or 0
		label(f, nameOf(r.p) .. "   " .. string.format("%.1f%%", share * 100) .. "   " .. comma(t.points) .. " points" .. (revenue > 0 and ("   " .. comma(revenue * share) .. " R$") or ""), 16, C.text, true)
		if #r.accounts > 1 then
			local also = {}
			for _, uid in r.accounts do if uid ~= r.p then table.insert(also, nameOf(uid)) end end
			label(f, "Also works as: " .. table.concat(also, ", "), 13, C.dim)
		end
		label(f, "Hands-on " .. hrs(t.hands) .. "  |  AI " .. hrs(t.ai) .. "  |  Approved extra work " .. hrs(t.claimed) .. "  |  " .. comma(t.edits) .. " edits", 13, C.dim)
		if t.alone + t.together > 0 then
			label(f, "Only known from saved versions: " .. hrs(t.alone) .. " alone  |  " .. hrs(t.together) .. " with others in Studio", 13, C.dim)
		end
		if t.pending > 0 then label(f, comma(t.pending) .. " points waiting for approval", 13, C.warn) end
		if r.left then label(f, "Left out of the split by " .. r.left.by .. " on " .. os.date("%d %b", r.left.at), 13, C.warn) end
		if t.live == 0 then
			label(f, "No logger running yet, so only past work shows here.", 13, C.warn)
		end
		local function item(text, ok, uid, field, id)
			local line = rowOf(f)
			local l = label(line, text, 13, ok and C.text or C.warn)
			if not ok and (person(uid) ~= person(me) or isLead()) then
				l.Size = UDim2.new(1, -100, 0, 0)
				button(line, "Approve", 84, function() approve(uid, field, id) reload() end)
			end
		end
		for _, d in t.devices do
			local who = #r.accounts > 1 and (nameOf(d.uid) .. ", ") or ""
			item(who .. d.dev.label .. ": " .. (d.alone + d.together > 0 and (hrs(d.alone) .. " alone, " .. hrs(d.together) .. " with others") or (hrs(d.hands) .. " hands-on, " .. hrs(d.ai) .. " AI")) .. ", last " .. (d.dev.imp and "import " or "used ") .. os.date("%d %b %H:%M", d.dev.last or 0) .. (d.dev.imp and noteOf(d.dev, d.uid) or ""), d.ok, d.uid, "device", d.id)
		end
		for _, w in t.work do
			item(w.w.date .. "  " .. w.w.title .. "  (" .. hrs(w.w.hours) .. ")" .. noteOf(w.w, w.uid), w.ok, w.uid, "work", w.w.id)
		end
		local keys = {}
		for day in t.days do table.insert(keys, day) end
		table.sort(keys, function(a, b) return a > b end)
		for i = 1, math.min(5, #keys) do
			local x, s = t.days[keys[i]], t.scripts[keys[i]]
			label(f, keys[i] .. "  hands-on " .. hrs(x.hands) .. ", AI " .. hrs(x.ai) .. (x.saved > 0 and (", saves only " .. hrs(x.saved)) or "") .. (s and ("  scripts: " .. table.concat(s, ", ", 1, math.min(6, #s))) or ""), 12, C.dim)
		end
	end
	return rows
end

local function drawLead(rows)
	local rates = ratesOf(settings.rates)
	local f = card(page)
	label(f, "Project lead", 15, C.text, true)
	label(f, "Only " .. nameOf(lead) .. " sees this. People in the split:", 12, C.dim)
	local er = rowOf(f)
	for _, r in rows do
		button(er, (r.left and "Include " or "Leave out ") .. nameOf(r.p), 180, function()
			setSettings(function(s)
				s.excluded = s.excluded or {}
				s.excluded[tostring(r.p)] = not r.left and { by = nameOf(me), at = os.time() } or nil
				return s
			end)
			draw()
		end)
	end
	local ar = rowOf(f)
	local who = box(ar, "Teammate's username", 180)
	button(ar, "Add person", 100, function()
		local id = findUser(who.Text)
		if not id then who.Text = "" who.PlaceholderText = "No such username" return end
		joinTeam(id)
		reload()
	end)
	label(f, "Same person, two accounts? Link them so their work adds up once. Everyone can see the link.", 12, C.dim)
	local lr = rowOf(f)
	local alt, main = box(lr, "Other account", 140), box(lr, "Main account", 140)
	button(lr, "Link", 60, function()
		local a, m = findUser(alt.Text), findUser(main.Text)
		if not a or not m or a == m then alt.Text = "" alt.PlaceholderText = "Needs two usernames" return end
		setSettings(function(s)
			s.links = s.links or {}
			m = s.links[tostring(m)] or m
			if a == m then return nil end
			s.links[tostring(a)] = m
			for k, v in s.links do if v == a then s.links[k] = m end end
			return s
		end)
		reload()
	end)
	for a, m in settings.links or {} do
		button(rowOf(f), "Unlink " .. nameOf(tonumber(a)) .. " from " .. nameOf(m), 300, function()
			setSettings(function(s) s.links[a] = nil return s end)
			reload()
		end)
	end
	label(f, "Points per hour. Changing them re-values all work, past and future. " .. (rates.by and ("Last changed by " .. rates.by .. " on " .. os.date("%d %b", rates.at)) or "Starting values: agree on them before paying anyone."), 12, C.dim)
	local rr = rowOf(f)
	local r1 = box(rr, "Hands-on", 70, tostring(rates.hands))
	label(rr, "hands-on", 13, C.dim).Size = UDim2.fromOffset(70, 0)
	local r2 = box(rr, "AI", 70, tostring(rates.ai))
	label(rr, "AI", 13, C.dim).Size = UDim2.fromOffset(30, 0)
	local r3 = box(rr, "Saved alone", 70, tostring(rates.alone))
	label(rr, "saved alone", 13, C.dim).Size = UDim2.fromOffset(80, 0)
	local r4 = box(rr, "Saved with others", 70, tostring(rates.together))
	label(rr, "saved with others", 13, C.dim).Size = UDim2.fromOffset(110, 0)
	button(rr, "Save values", 100, function()
		local v = {}
		for k, b in { hands = r1, ai = r2, alone = r3, together = r4 } do
			v[k] = tonumber(b.Text)
			if not v[k] or v[k] < 0 or v[k] > 1e6 then return end
		end
		v.by, v.at = nameOf(me), os.time()
		setSettings(function(s)
			s.rates = v
			return s
		end)
		draw()
	end)
end

function draw()
	local at = scroll.CanvasPosition
	if page then page:Destroy() end
	order, headLine, boxes = 0, nil, {}
	task.delay(0.1, function() scroll.CanvasPosition = at end) -- keep the place you scrolled to
	page = Instance.new("Frame")
	page.Size = UDim2.fromScale(1, 0)
	page.AutomaticSize = Enum.AutomaticSize.Y
	page.BackgroundTransparency = 1
	page.Parent = scroll
	list(page, 10)
	pad(page, 12)
	local head = card(page)
	if loadErr then
		label(head, "Couldn't open the work log", 15, C.warn, true)
		label(head, "In Studio, turn on File > Experience Settings > Security > Enable Studio Access to API Services, then try again.", 13)
		label(head, loadErr, 12, C.dim)
		button(rowOf(head), "Try again", 100, function() reload() if consent then begin() end end, true)
		return
	end
	if not settings.enabled then
		label(head, "Teamwork Logger is off for this game", 15, C.text, true)
		if isLead() then
			label(head, "Turn it on to let your team log their work. Each person still has to press Start logging themselves.", 13)
			button(rowOf(head), "Turn on for this game", 170, function()
				setSettings(function(s) s.enabled = true return s end)
				reload()
			end, true)
		else
			label(head, "Only the project lead" .. (lead and " (the game's owner)" or "") .. " can turn it on.", 13)
		end
		return
	end
	if not consent then
		label(head, "Log your work on this game?", 15, C.text, true)
		label(head, RECORDS, 13)
		button(rowOf(head), "Start logging", 120, function()
			consent = true
			plugin:SetSetting(CONSENT, true)
			begin()
			save()
			reload()
		end, true)
	else
		local dev = records[me] and records[me].devices and records[me].devices[deviceId]
		local title = (paused and "PAUSED: " or "Logging ") .. nameOf(me) .. " on " .. (dev and dev.label or "this device")
		local line = label(head, title .. "  (" .. status .. ")", 15, paused and C.warn or C.good, true)
		headLine = function() line.Text = title .. "  (" .. status .. ")" end
		label(head, RECORDS, 12, C.dim)
		local hb = rowOf(head)
		button(hb, paused and "Resume" or "Pause", 80, function()
			paused = not paused
			plugin:SetSetting("Paused", paused)
			draw()
		end)
		button(hb, "Refresh", 80, function() save() reload() end)
		local nameBox = box(hb, "Name this device", 150)
		button(hb, "Rename", 80, function()
			local t = string.sub(nameBox.Text, 1, 30)
			if t == "" then return end
			save()
			update("User_" .. me, me, function(rec)
				local d = rec.devices and rec.devices[deviceId]
				if not d then return nil end
				d.label = t
				return rec
			end)
			reload()
		end)
	end

	local rows = drawPeople()

	local add = card(page)
	label(add, "Add work done outside Studio", 15, C.text, true)
	label(add, "Modelling, icons, videos, ads, testing. It counts once another teammate, or the project lead, approves it.", 12, C.dim)
	local ar = rowOf(add)
	local what = box(ar, "What you did", 220)
	local hours = box(ar, "Hours", 60)
	local date = box(ar, "YYYY-MM-DD", 100, utcDay(os.time()))
	button(ar, "Add", 60, function()
		local h = tonumber(hours.Text)
		if what.Text == "" or not h or h <= 0 or h > 24 or not string.match(date.Text, "^%d%d%d%d%-%d%d%-%d%d$") then
			what.PlaceholderText = "Needs text, 0-24 hours, a date"
			return
		end
		addWork(what.Text, h, date.Text)
		joinTeam(me)
		reload()
	end)
	label(add, "Past work with Claude Code: run the history step on each PC you used, then paste its text here. It needs approval too." .. (isLead() and " You can also paste the whole team's saved versions of the game (the versions step)." or ""), 12, C.dim)
	local ir = rowOf(add)
	local paste = box(ir, "Paste history here", 300)
	button(ir, "Import", 80, function()
		local saves = string.match(paste.Text, "^%s*saves1 ") ~= nil
		if (saves and importSaves or importHistory)(paste.Text) == 0 then
			paste.Text = ""
			paste.PlaceholderText = saves and not isLead() and "Only the project lead can import saves" or "No history found in that text"
			return
		end
		if not saves then joinTeam(me) end
		reload()
	end)

	if isLead() then drawLead(rows) end
end

----------------------------------------------------------------- run
function begin()
	if started or not consent or not settings.enabled then return end
	started = true
	joinTeam(me)
	listen()
	mark("p")
	task.spawn(function()
		local since = 0
		while running do
			task.wait(10)
			since += 10
			if active() then
				mark("p")
				local play = plugin:GetSetting("PlayInput")
				-- Playtest input counts as a person's unless AI has been driving Studio in the last 5 minutes.
				if type(play) == "number" and os.time() - play < 60 then
					mark(os.clock() - lastAI > 300 and "h" or "a")
				end
				for _, p in Players:GetPlayers() do
					if p.UserId ~= me and p.UserId > 0 then joinTeam(p.UserId) end
				end
			end
			if since >= SAVE_EVERY then
				since = 0
				save()
				if headLine then headLine() end
			end
		end
	end)
end

local function same(a, b)
	if type(a) ~= "table" or type(b) ~= "table" then return a == b end
	for k, v in a do if not same(v, b[k]) then return false end end
	for k in b do if a[k] == nil then return false end end
	return true
end
local function typing()
	for b, was in boxes do
		if b:IsFocused() or b.Text ~= was then return true end
	end
	return false
end

-- Shows what teammates saved. Waits while you are typing, and gives way if you press a button meanwhile.
local refreshing = false
local function refresh()
	if refreshing or busy or loadErr or not host.Enabled or typing() then return end
	refreshing = true
	local before = clicks
	local ok, s, recs = pcall(read)
	refreshing = false
	if not ok or not running or busy or clicks ~= before or typing() then return end
	if same(s, settings) and same(recs, records) then return end
	settings, records = s, recs
	if consent then begin() end
	draw()
end

plugin.Unloading:Connect(function()
	running = false
	for _, c in conns do c:Disconnect() end
	if started then save() end
end)

load()
if consent and settings.enabled then
	begin()
	save()
	load()
end
draw()
if settings.enabled and not consent then host.Enabled = true end
on(host:GetPropertyChangedSignal("Enabled"), refresh)
while running do
	task.wait(REFRESH_EVERY)
	refresh()
end
