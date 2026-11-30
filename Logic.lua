-- The Auto Shot model, as plain functions over a state table and a clock: no frames, no client calls.
--
-- One ranged swing is a cooldown (moving is free) followed by a wind-up (stand still, face the target). The
-- shot leaves at the end of the wind-up and the next cooldown starts there, so shot to shot is the weapon
-- speed when you stand. Moving in the wind-up cancels it. The server then retries on a 0.5 s grid: after you
-- stop, the wind-up starts at the next retry and the shot leaves one wind-up later. The cooldown is never
-- reset by moving.
--
-- What is the client's and what is Classic's assumption is listed in the scaffolding's hunter-auto-shot page;
-- every shot is recorded as a sample (L.sample) so play settles the assumed parts.
local _, ns = ...

local L = {}
ns.Logic = L

L.WINDUP = 0.5 -- assumed: the stand-still time before a shot
L.RETRY = 0.5 -- assumed: the server's retry interval while the shot is refused
L.DEFAULT_SPEED = 2.5 -- only to draw the first wind-up before any shot told us the speed
L.MAX_SAMPLES = 80
L.KINDS = { "still", "intime", "delayed", "first", "moving" }

function L.new(cfg)
	cfg = cfg or {}
	return {
		windup = cfg.windup or L.WINDUP,
		retry = L.RETRY,
		held = false,
		auto = false,
		counters = { shots = 0, fails = 0, failsIgnored = 0, melee = 0, speedChanges = 0 },
	}
end

-- When the cooldown ends: the earliest moment a wind-up can start. Without a shot yet, when Auto Shot went on.
local function ready(s)
	if s.shotAt then
		return s.shotAt + s.speed - s.windup
	end
	return s.autoAt
end
L.ready = ready

-- Where a wind-up starts for a player who stands from t on.
local function windStartFrom(s, t)
	local r = ready(s) or t
	if t <= r then
		return r
	end
	local tick = s.nextAttempt
	if not tick then
		return t
	end
	while tick < t - 0.001 do
		tick = tick + s.retry
	end
	return tick
end

-- The moment the shot leaves if the player stops now (when moving) or keeps standing. Not clamped to t.
function L.rawEnd(s, t)
	if s.held then
		return windStartFrom(s, t) + s.windup
	end
	return (s.windStart or ready(s) or t) + s.windup
end

-- held: moving or in the air, the things that cancel a wind-up.
function L.setHeld(s, t, held)
	held = held and true or false
	if held == s.held then
		return
	end
	s.held = held
	if held then
		s.moved = true
		s.windStart = nil
	else
		local r = ready(s)
		if r and t > r then
			s.lateStop = true
		end
		s.stopAt = t
		s.windStart = windStartFrom(s, t)
	end
end

function L.onAuto(s, t, on)
	on = on and true or false
	if on and not s.auto then
		s.autoAt = t
		s.first = true
		if not s.held then
			s.windStart = math.max(ready(s) or t, t)
		end
	end
	s.auto = on
end

-- The client refused a shot (UNIT_SPELLCAST_FAILED_QUIET for Auto Shot): one point of the retry grid.
function L.onFail(s, t)
	local r = ready(s)
	if (r and t < r - 0.05) or (s.failAt and t - s.failAt < 0.05) then
		s.counters.failsIgnored = s.counters.failsIgnored + 1
		return
	end
	s.counters.fails = s.counters.fails + 1
	s.failAt = t
	s.nextAttempt = t + s.retry
	s.failsThisSwing = (s.failsThisSwing or 0) + 1
end

function L.onMelee(s)
	s.counters.melee = s.counters.melee + 1
	s.melee = true
end

local function round(v)
	return v and math.floor(v * 1000 + 0.5) / 1000 or nil
end

-- What one shot tells about the model. Times in seconds, 1 ms steps.
--   kind      still: never moved since the last shot. intime: moved, stood before the cooldown ended.
--             delayed: still moving when the cooldown ended. first: first shot after Auto Shot went on.
--             moving: the shot left while moving (the model says that cannot happen).
--   late      interval minus the speed the last shot announced (0 = on time)
--   stand     last stop to this shot (delayed: retry wait + wind-up. intime: an upper bound of the wind-up)
--   fail      last refused shot to this shot
--   pred      this shot minus where the model put it (positive: the bar ended too early)
function L.sample(s, t, speed)
	local first = s.first or not s.shotAt
	local kind
	if s.held then
		kind = "moving"
	elseif first then
		kind = "first"
	elseif not s.moved then
		kind = "still"
	elseif s.lateStop then
		kind = "delayed"
	else
		kind = "intime"
	end
	local since = s.stopAt
	if first and s.autoAt and (not since or since < s.autoAt) then
		since = s.autoAt
	end
	return {
		kind = kind,
		speed = round(speed),
		interval = s.shotAt and round(t - s.shotAt) or nil,
		late = (s.shotAt and not first) and round(t - s.shotAt - s.speed) or nil,
		stand = (since and (first or s.moved)) and round(t - since) or nil,
		fail = s.failAt and round(t - s.failAt) or nil,
		fails = s.failsThisSwing,
		pred = round(t - L.rawEnd(s, t)),
		melee = s.melee or nil,
		windup = s.windup,
	}
end

-- A ranged shot left (PLAYER_SWING, ranged): the anchor of everything. Returns the sample of the swing it ended.
function L.onShot(s, t, speed)
	local sample = L.sample(s, t, speed)
	s.counters.shots = s.counters.shots + 1
	s.shotAt, s.speed = t, speed
	s.moved = s.held
	s.first, s.lateStop, s.melee = nil, nil, nil
	s.failAt, s.nextAttempt, s.failsThisSwing = nil, nil, nil
	s.windStart = (not s.held) and ready(s) or nil
	return sample
end

-- Ranged speed changed in the middle of a swing (Rapid Fire, a proc): the rest of the swing scales with it.
function L.onSpeed(s, t, speed)
	if not s.shotAt or not speed or speed <= 0 or math.abs(speed - s.speed) < 0.005 then
		return
	end
	local left = s.shotAt + s.speed - t
	if left > 0 then
		s.counters.speedChanges = s.counters.speedChanges + 1
		s.shotAt = t + left * speed / s.speed - speed
		s.speed = speed
		if not s.held and not s.lateStop then
			s.windStart = ready(s)
		end
	end
end

local function clamp01(v)
	return v < 0 and 0 or (v > 1 and 1 or v)
end

-- What to draw at t. lead: seconds the stop must be early (latency).
--   fill     0..1, left to right; the right end is the moment the shot leaves
--   marker   where the wind-up starts: the last moment to be standing
--   leadMark the marker moved earlier by the latency
--   phase    run (cooldown, move freely), stop (inside the latency lead: stop now), wind (standing, shot is
--            winding up or waits for the retry), late (moving past the marker: the end is sliding), wait
--            (standing, the shot is overdue: out of range, not facing, or the model is wrong)
--   endsIn   seconds until the shot leaves if you stop now or keep standing
--   lateBy   how far the end has slid past the on-time shot
function L.view(s, t, lead)
	lead = lead or 0
	local speed = s.speed or L.DEFAULT_SPEED
	local windup = math.min(s.windup, speed * 0.9)
	local marker = (speed - windup) / speed
	local v = { marker = marker, leadMark = clamp01(marker - lead / speed), speed = speed, windup = windup }
	v.active = s.auto or (s.shotAt ~= nil and t < s.shotAt + s.speed)
	local r = ready(s)
	if s.shotAt and t < r then
		v.fill = clamp01((t - s.shotAt) / speed)
		v.phase = (r - lead - t <= 0) and "stop" or "run"
		v.stopIn = math.max(0, r - lead - t)
		v.endsIn = L.rawEnd(s, t) - t
		v.lateBy = 0
		return v
	end
	local rawEnd = L.rawEnd(s, t)
	local overdue = (not s.held) and t > rawEnd
	local finish = overdue and t or rawEnd
	v.fill = marker + (1 - marker) * clamp01((t - (finish - windup)) / windup)
	v.phase = s.held and "late" or (overdue and "wait" or "wind")
	v.stopIn = 0
	v.endsIn = finish - t
	v.lateBy = (s.shotAt and not s.first) and math.max(0, finish - (s.shotAt + s.speed)) or 0
	return v
end

local function median(list)
	if #list == 0 then
		return nil
	end
	table.sort(list)
	local n = #list
	if n % 2 == 1 then
		return list[(n + 1) / 2]
	end
	return round((list[n / 2] + list[n / 2 + 1]) / 2)
end

-- Per kind: how many, and the median (and smallest) of each measured value.
function L.summarize(samples)
	local out = {}
	for _, kind in ipairs(L.KINDS) do
		local lists = { late = {}, stand = {}, fail = {}, pred = {} }
		local n = 0
		for _, sm in ipairs(samples) do
			if sm.kind == kind then
				n = n + 1
				for key, list in pairs(lists) do
					if sm[key] then
						list[#list + 1] = sm[key]
					end
				end
			end
		end
		local row = { n = n }
		for key, list in pairs(lists) do
			row[key] = median(list)
			row[key .. "Min"] = list[1]
		end
		out[kind] = row
	end
	return out
end

function L.push(samples, sample)
	samples[#samples + 1] = sample
	while #samples > L.MAX_SAMPLES do
		table.remove(samples, 1)
	end
end
