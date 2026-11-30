-- Addon entry: SavedVariables, the selftest contract, the events that feed the model (Logic.lua), the bar
-- and /shotclock.
local ADDON, ns = ...

ShotClock = ns

local L = ns.Logic

ns.VERSION = "0.1.2"
local AUTO_SHOT = 75
local RANGED, MAIN_HAND = 2, 0
local MAX_LATENCY = 0.3
local MAX_MARGIN = 0.5
-- 0.1.0's bar ended too early after a refused shot; a wind-up of 0.65 was the stopgap for it
local STOPGAP_WINDUP = 0.65

-- Position: screen centre offsets of the bar's centre. The defaults put it under the shot row of the Hunter
-- Beast Mastery aura set. margin: seconds the stop has to be earlier than the latency alone. alpha: of the
-- whole bar, so it stays in the corner of the eye.
local DEFAULTS = { x = 233, y = 17, width = 166, height = 5, alpha = 0.7, lead = true, margin = L.MARGIN }
local OLD_HEIGHT = 8 -- the default up to 0.1.1

local COLORS = {
	run = { 0.50, 0.52, 0.55 }, -- Slate: move freely
	stop = { 0.98, 0.72, 0.26 }, -- Amber: stop now
	wind = { 0.86, 0.44, 0.96 }, -- Orchid: stand, the shot is winding up
	late = { 0.98, 0.72, 0.26 }, -- Amber still: moving past the cooldown's end; the bar's end pulses instead
	add = { 1.00, 0.26, 0.22 }, -- Alarm: the bar's end while time is being added to the swing
	wait = { 0.55, 0.36, 0.60 }, -- dim Orchid: standing, the shot is overdue
}

local function isSecret(v)
	return issecretvalue ~= nil and issecretvalue(v)
end

local function print(line)
	DEFAULT_CHAT_FRAME:AddMessage(line)
end

local selftest = {}
ns.selftest = selftest
ns.secret = { swing = 0, fail = 0, speed = 0, moving = 0 }

local function version()
	local ok, v = pcall(C_AddOns.GetAddOnMetadata, ADDON, "Version")
	if not ok or type(v) ~= "string" or v:find("@", 1, true) then
		return ns.VERSION
	end
	return v
end

function ns.initDB(saved)
	local db = type(saved) == "table" and saved or {}
	db.config = type(db.config) == "table" and db.config or {}
	-- coming from 0.1.0 (no margin saved yet) with the stopgap wind-up: the lead margin replaces it
	ns.upgradeNote = nil
	local w = db.config.windup
	if db.config.margin == nil and type(w) == "number" and math.abs(w - STOPGAP_WINDUP) < 0.001 then
		db.config.windup = nil
		ns.upgradeNote = ("wind-up was %.2f s (the 0.1.0 stopgap): set back to %.1f s, the lead margin replaces it"):format(
			w,
			L.WINDUP
		)
	end
	-- coming from 0.1.1 or older (no alpha saved yet): the words are gone and the default bar is thinner
	if db.config.alpha == nil then
		db.config.text = nil
		if db.config.height == OLD_HEIGHT then
			db.config.height = nil
		end
	end
	for k, v in pairs(DEFAULTS) do
		if db.config[k] == nil then
			db.config[k] = v
		end
	end
	db.samples = type(db.samples) == "table" and db.samples or {}
	db.selftest = db.selftest or {}
	ns.db = db
	ShotClockDB = db
	ns.state = L.new({ windup = db.config.windup })
	return db
end

function selftest.snapshot(phase)
	local okB, buildVersion, buildNumber, _, interface = pcall(GetBuildInfo)
	local s = ns.state
	ns.db.selftest = {
		phase = phase,
		version = version(),
		build = okB and (tostring(buildVersion) .. "." .. tostring(buildNumber)) or "GetBuildInfo failed",
		interface = okB and interface or nil,
		project = WOW_PROJECT_ID,
		loadedAt = selftest.loadedAt,
		savedAt = date("%Y-%m-%d %H:%M:%S"),
		-- the broken link, when the bar cannot run: not a hunter, or nothing wrong
		status = ns.status,
		model = {
			windup = s.windup,
			retry = s.retry,
			windupSetByUser = ns.db.config.windup ~= nil,
			margin = ns.db.config.margin,
			lead = ns.lead(),
		},
		upgradeNote = ns.upgradeNote,
		speed = s.speed,
		latency = ns.latency,
		counters = s.counters,
		secret = ns.secret,
		samples = #ns.db.samples,
		summary = L.summarize(ns.db.samples),
		lastError = selftest.lastError,
	}
	return ns.db.selftest
end

local function guard(where, fn, ...)
	local ok, err = pcall(fn, ...)
	if not ok then
		selftest.lastError = { where = where, error = tostring(err), at = date("%Y-%m-%d %H:%M:%S") }
	end
end

-- ---------------------------------------------------------------------------------------------------------
-- Reading the client
-- ---------------------------------------------------------------------------------------------------------
-- Moving or in the air. A secret answer counts as "not known" and falls through to the next source.
function ns.held()
	local moving = IsPlayerMoving()
	if isSecret(moving) then
		ns.secret.moving = ns.secret.moving + 1
	elseif moving then
		return true
	end
	local falling = IsFalling()
	if not isSecret(falling) and falling then
		return true
	end
	local speed = GetUnitSpeed("player")
	return (not isSecret(speed)) and type(speed) == "number" and speed > 0
end

-- World latency in seconds, the measured part of the lead.
function ns.readLatency()
	local _, _, _, world = GetNetStats()
	if isSecret(world) or type(world) ~= "number" then
		ns.latency = nil
		return
	end
	ns.latency = math.min(MAX_LATENCY, world / 1000)
end

-- How much earlier than the cooldown's end the stop has to be: latency plus the margin. Stops only a
-- latency early were refused in play (0.01 to 0.09 s before the cooldown end at 80 ms).
function ns.lead()
	local c = ns.db.config
	if not c.lead then
		return 0
	end
	return (ns.latency or 0) + (c.margin or 0)
end

-- ---------------------------------------------------------------------------------------------------------
-- Events
-- ---------------------------------------------------------------------------------------------------------
local on = {}

function on.PLAYER_SWING(duration, swingType)
	if isSecret(duration) or isSecret(swingType) then
		ns.secret.swing = ns.secret.swing + 1
		return
	end
	if swingType == MAIN_HAND then
		L.onMelee(ns.state)
	elseif swingType == RANGED and type(duration) == "number" and duration > 0 and duration < 20 then
		local t = GetTime()
		L.setHeld(ns.state, t, ns.held())
		local sample = L.onShot(ns.state, t, duration)
		sample.lat = ns.latency
		L.push(ns.db.samples, sample)
		-- after the sample, so it keeps the lead and the latency the bar drew for that swing
		ns.readLatency()
		ns.state.lead = ns.lead()
	end
end

function on.START_AUTOREPEAT_SPELL()
	ns.state.lead = ns.lead()
	L.setHeld(ns.state, GetTime(), ns.held())
	L.onAuto(ns.state, GetTime(), true)
end

function on.STOP_AUTOREPEAT_SPELL()
	L.onAuto(ns.state, GetTime(), false)
end

function on.UNIT_SPELLCAST_FAILED_QUIET(unit, _castGUID, spellID)
	if unit ~= "player" then
		return
	end
	if isSecret(spellID) then
		ns.secret.fail = ns.secret.fail + 1
		return
	end
	if spellID == AUTO_SHOT and ns.state.auto then
		L.onFail(ns.state, GetTime())
	end
end

function on.UNIT_ATTACK_SPEED(unit)
	if unit ~= "player" then
		return
	end
	local _, _, ranged = UnitAttackSpeed("player")
	if isSecret(ranged) then
		ns.secret.speed = ns.secret.speed + 1
		return
	end
	if type(ranged) == "number" then
		L.onSpeed(ns.state, GetTime(), ranged)
	end
end

function on.PLAYER_ENTERING_WORLD()
	ns.readLatency()
	ns.state.lead = ns.lead()
	local isOn = C_Spell.IsAutoRepeatSpell(AUTO_SHOT)
	if not isSecret(isOn) then
		L.onAuto(ns.state, GetTime(), isOn == true)
	end
end
ns.on = on

-- ---------------------------------------------------------------------------------------------------------
-- The bar
-- ---------------------------------------------------------------------------------------------------------
local function solid(parent, layer, sub, r, g, b, a)
	local tex = parent:CreateTexture(nil, layer, nil, sub)
	tex:SetColorTexture(r, g, b, a or 1)
	return tex
end

function ns.createBar()
	local f = CreateFrame("Frame", "ShotClockBar", UIParent)
	f:SetFrameStrata("MEDIUM")
	local border = solid(f, "BACKGROUND", 0, 0, 0, 0, 0.9)
	border:SetPoint("TOPLEFT", -1, 1)
	border:SetPoint("BOTTOMRIGHT", 1, -1)
	solid(f, "BACKGROUND", 1, 0, 0, 0, 0.62):SetAllPoints()
	-- the wind-up zone: from the cooldown's end to the right end
	f.zone = solid(f, "BORDER", 0, COLORS.wind[1], COLORS.wind[2], COLORS.wind[3], 0.28)
	f.zone:SetPoint("TOPRIGHT")
	f.zone:SetPoint("BOTTOMRIGHT")
	-- the stop zone: from the white marker (the moment to stop) to the cooldown's end
	f.stopZone = solid(f, "BORDER", 1, COLORS.stop[1], COLORS.stop[2], COLORS.stop[3], 0.34)
	f.fill = solid(f, "ARTWORK", 0, 1, 1, 1)
	f.fill:SetPoint("TOPLEFT")
	f.fill:SetPoint("BOTTOMLEFT")
	-- thin line: where the cooldown really ends. White marker: that minus the lead, the thing to aim at.
	-- Both stay inside the bar's height.
	f.readyLine = solid(f, "OVERLAY", 0, 1, 1, 1, 0.55)
	f.marker = solid(f, "OVERLAY", 1, 1, 1, 1, 0.95)
	ns.bar = f
	ns.place()
	f:Hide()
	return f
end

function ns.place()
	local c, f = ns.db.config, ns.bar
	f:ClearAllPoints()
	f:SetPoint("CENTER", UIParent, "CENTER", c.x, c.y)
	f:SetSize(c.width, c.height)
	f:SetAlpha(c.alpha)
end

-- t: the clock, for the pulse of the bar's end while time is being added.
function ns.draw(v, t)
	local f, c = ns.bar, ns.db.config
	local w = c.width
	local col = COLORS[v.phase]
	f.fill:SetColorTexture(col[1], col[2], col[3], 1)
	f.fill:SetWidth(math.max(0.001, w * v.fill))
	f.zone:SetWidth(math.max(0.001, w * (1 - v.marker)))
	-- moving with the cooldown over: the end of the bar beats red, once per retry, for as long as time is
	-- being added. It stops with the stop; nothing shows how much was added.
	if v.adding then
		f.zone:SetColorTexture(COLORS.add[1], COLORS.add[2], COLORS.add[3], 0.3 + 0.6 * L.pulse(t, v.retry))
	else
		f.zone:SetColorTexture(COLORS.wind[1], COLORS.wind[2], COLORS.wind[3], 0.28)
	end
	local hasLead = v.leadMark < v.marker - 0.005
	f.marker:ClearAllPoints()
	f.marker:SetPoint("CENTER", f, "LEFT", w * v.leadMark, 0)
	f.marker:SetSize(2, c.height)
	f.readyLine:ClearAllPoints()
	f.readyLine:SetPoint("CENTER", f, "LEFT", w * v.marker, 0)
	f.readyLine:SetSize(1, c.height)
	f.readyLine:SetShown(hasLead)
	f.stopZone:ClearAllPoints()
	f.stopZone:SetPoint("TOPLEFT", f, "TOPLEFT", w * v.leadMark, 0)
	f.stopZone:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", w * v.leadMark, 0)
	f.stopZone:SetWidth(math.max(0.001, w * (v.marker - v.leadMark)))
	f.stopZone:SetShown(hasLead)
end

-- Every frame: read movement, ask the model, draw. Driven from the event frame, which is always shown: the
-- bar hides itself and a hidden frame gets no OnUpdate.
function ns.tick()
	local s, t = ns.state, GetTime()
	s.lead = ns.lead()
	L.setHeld(s, t, ns.held())
	local v = L.view(s, t)
	ns.lastView = v
	if v.active then
		ns.draw(v, t)
		ns.bar:Show()
	else
		ns.bar:Hide()
	end
end

-- ---------------------------------------------------------------------------------------------------------
-- /shotclock
-- ---------------------------------------------------------------------------------------------------------
local function num(v)
	return v and ("%.2f"):format(v) or "-"
end

function ns.statsLines()
	local s, sum = ns.state, L.summarize(ns.db.samples)
	local out = {
		("ShotClock %s: %d shots recorded. Wind-up %.2f s (%s), retry %.1f s, weapon speed %s, latency %s"):format(
			version(),
			#ns.db.samples,
			s.windup,
			ns.db.config.windup and "set by you" or "assumed",
			s.retry,
			num(s.speed),
			ns.latency and ("%d ms"):format(ns.latency * 1000) or "?"
		),
		("  standing still: %d, late by %s s (0 = the bar's end is right)"):format(sum.still.n, num(sum.still.late)),
		("  stopped in time: %d, late by %s s, shortest stand before a shot %s s"):format(
			sum.intime.n,
			num(sum.intime.late),
			num(sum.intime.standMin)
		),
		("  stopped late: %d, stop to shot %s s (shortest %s), last refusal to shot %s s, bar off by %s s"):format(
			sum.delayed.n,
			num(sum.delayed.stand),
			num(sum.delayed.standMin),
			num(sum.delayed.fail),
			num(sum.delayed.pred)
		),
		("  first shots: %d, start to shot %s s, bar off by %s s. Shots that left while moving: %d"):format(
			sum.first.n,
			num(sum.first.stand),
			num(sum.first.pred),
			sum.moving.n
		),
		("  stop lead: %s s (latency + margin %s). Refused: %d, earliest %s s before the cooldown end. On time: %d, latest %s s"):format(
			num(ns.lead()),
			num(ns.db.config.margin),
			sum.stopLead.refused,
			num(sum.stopLead.refusedMax),
			sum.stopLead.onTime,
			num(sum.stopLead.onTimeMin)
		),
	}
	if ns.upgradeNote then
		out[#out + 1] = "  " .. ns.upgradeNote
	end
	if ns.status then
		out[#out + 1] = "  " .. ns.status
	end
	return out
end

SLASH_SHOTCLOCK1 = "/shotclock"
SlashCmdList.SHOTCLOCK = function(msg)
	msg = type(msg) == "string" and msg:lower() or ""
	local cmd, a, b = msg:match("^(%S*)%s*(%S*)%s*(%S*)")
	local c = ns.db.config
	if cmd == "windup" then
		local w = tonumber(a)
		if w and w >= 0.05 and w <= 1.5 then
			c.windup = w
		elseif a == "reset" then
			c.windup = nil
		else
			print("ShotClock: /shotclock windup <0.05 to 1.5> or /shotclock windup reset")
			return
		end
		ns.state.windup = c.windup or L.WINDUP
		print(("ShotClock: wind-up is %.2f s"):format(ns.state.windup))
	elseif cmd == "margin" then
		local m = tonumber(a)
		if m and m >= 0 and m <= MAX_MARGIN then
			c.margin = m
		elseif a == "reset" then
			c.margin = L.MARGIN
		else
			print(("ShotClock: /shotclock margin <0 to %.1f> or /shotclock margin reset"):format(MAX_MARGIN))
			return
		end
		print(
			("ShotClock: stop %.2f s before the cooldown ends (latency %s + margin %.2f)"):format(
				ns.lead(),
				num(ns.latency),
				c.margin
			)
		)
	elseif cmd == "pos" and tonumber(a) and tonumber(b) then
		c.x, c.y = tonumber(a), tonumber(b)
		ns.place()
		print(("ShotClock: bar centre at %d, %d from the screen centre"):format(c.x, c.y))
	elseif cmd == "size" and tonumber(a) and tonumber(b) then
		c.width, c.height = math.max(40, tonumber(a)), math.max(2, tonumber(b))
		ns.place()
	elseif cmd == "alpha" and tonumber(a) then
		c.alpha = math.min(1, math.max(0.2, tonumber(a)))
		ns.place()
		print(("ShotClock: bar opacity %.2f"):format(c.alpha))
	elseif cmd == "lead" then
		c.lead = not c.lead
		print(("ShotClock: stop lead (latency + margin) %s"):format(c.lead and "on" or "off"))
	elseif cmd == "reset" then
		ns.db.samples = {}
		print("ShotClock: samples cleared.")
	else
		for _, line in ipairs(ns.statsLines()) do
			print(line)
		end
		if cmd ~= "" and cmd ~= "stats" then
			print("  /shotclock margin <s> | windup <s> | pos <x> <y> | size <w> <h> | alpha <0.2 to 1> | lead | reset")
		end
	end
end

-- ---------------------------------------------------------------------------------------------------------
-- Wiring
-- ---------------------------------------------------------------------------------------------------------
local frame = CreateFrame("Frame")
ns.frame = frame
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("PLAYER_LOGOUT")
frame:SetScript("OnEvent", function(_, event, ...)
	if event == "ADDON_LOADED" then
		if ... == ADDON then
			ns.initDB(ShotClockDB)
		end
	elseif event == "PLAYER_LOGIN" then
		selftest.loadedAt = date("%Y-%m-%d %H:%M:%S")
		local _, class = UnitClass("player")
		if class == "HUNTER" then
			guard("createBar", ns.createBar)
			for e in pairs(on) do
				frame:RegisterEvent(e)
			end
			-- the bar hides itself, so the clock runs from this always-shown frame
			frame:SetScript("OnUpdate", function()
				guard("tick", ns.tick)
			end)
			guard("enter", on.PLAYER_ENTERING_WORLD)
			if ns.upgradeNote then
				print("ShotClock: " .. ns.upgradeNote)
			end
		else
			ns.status = "not a hunter: the bar and the recording are off on this character"
		end
		guard("snapshot", selftest.snapshot, "login")
	elseif event == "PLAYER_LOGOUT" then
		guard("snapshot", selftest.snapshot, "logout")
	elseif ns.db and on[event] then
		guard(event, on[event], ...)
	end
end)
