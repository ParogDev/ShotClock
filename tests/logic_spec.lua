local mock = require("tests.wow_mock")

describe("Logic", function()
	local L, s

	before_each(function()
		mock.install()
		L = mock.loadAddon(".").Logic
		s = L.new()
		L.onAuto(s, 9, true)
		L.onShot(s, 10, 2.5) -- cooldown ends at 12.0, the shot leaves at 12.5
	end)

	it("standing still: the end is one weapon speed after the shot, the marker one wind-up before it", function()
		local v = L.view(s, 11, 0)
		assert.equal("run", v.phase)
		assert.near(0.4, v.fill, 1e-9)
		assert.near(0.8, v.marker, 1e-9)
		assert.near(1.5, v.endsIn, 1e-9)
		assert.near(1.0, v.stopIn, 1e-9)
		v = L.view(s, 12.25, 0)
		assert.equal("wind", v.phase)
		assert.near(0.9, v.fill, 1e-9)
		assert.near(0.25, v.endsIn, 1e-9)
		assert.equal(0, v.lateBy)
	end)

	it("moving in the cooldown costs nothing", function()
		L.setHeld(s, 10.1, true)
		assert.near(1.5, L.view(s, 11, 0).endsIn, 1e-9)
		L.setHeld(s, 11.9, false)
		local v = L.view(s, 12.2, 0)
		assert.equal("wind", v.phase)
		assert.near(0.3, v.endsIn, 1e-9)
		assert.equal("intime", L.onShot(s, 12.5, 2.5).kind)
	end)

	it("moving past the marker pins the fill there and slides the end by as much as the shot is delayed", function()
		L.setHeld(s, 10.1, true)
		local v = L.view(s, 12.3, 0)
		assert.equal("late", v.phase)
		assert.near(v.marker, v.fill, 1e-9)
		assert.near(0.5, v.endsIn, 1e-9) -- stop now: one wind-up
		assert.near(0.3, v.lateBy, 1e-9)
		v = L.view(s, 12.7, 0)
		assert.near(0.5, v.endsIn, 1e-9)
		assert.near(0.7, v.lateBy, 1e-9)
	end)

	it("after a late stop with no refusal seen, the shot is one wind-up away", function()
		L.setHeld(s, 10.1, true)
		L.setHeld(s, 12.4, false)
		local v = L.view(s, 12.65, 0)
		assert.equal("wind", v.phase)
		assert.near(0.25, v.endsIn, 1e-9)
		assert.near(0.9, v.fill, 1e-9)
		assert.near(0.4, v.lateBy, 1e-9)
	end)

	it("after a refusal the wind-up waits for the next retry of the 0.5 s grid", function()
		L.setHeld(s, 10.1, true)
		L.onFail(s, 12.0) -- next tries at 12.5, 13.0, ...
		assert.near(12.5 + 0.5, L.rawEnd(s, 12.3), 1e-9)
		assert.near(13.0 + 0.5, L.rawEnd(s, 12.6), 1e-9)
		L.setHeld(s, 12.6, false)
		local v = L.view(s, 12.8, 0)
		assert.equal("wind", v.phase)
		assert.near(v.marker, v.fill, 1e-9) -- waiting for the retry: the wind-up has not started
		assert.near(0.7, v.endsIn, 1e-9)
		local sample = L.onShot(s, 13.5, 2.5)
		assert.equal("delayed", sample.kind)
		assert.near(0.9, sample.stand, 1e-9)
		assert.near(1.5, sample.fail, 1e-9)
		assert.near(1.0, sample.late, 1e-9)
		assert.near(0, sample.pred, 1e-9)
	end)

	it("ignores a refusal while reloading and a duplicate within 50 ms", function()
		L.onFail(s, 11.0)
		assert.is_nil(s.nextAttempt)
		L.onFail(s, 12.2)
		L.onFail(s, 12.22)
		assert.near(12.7, s.nextAttempt, 1e-9)
		assert.equal(1, s.counters.fails)
		assert.equal(2, s.counters.failsIgnored)
	end)

	it("a refusal while standing moves the end to refusal + retry + wind-up", function()
		L.setHeld(s, 10.1, true)
		L.setHeld(s, 11.95, false) -- 0.05 s before the cooldown ends: too late for the server
		assert.near(12.5, L.rawEnd(s, 11.96), 1e-9)
		L.onFail(s, 12.02)
		assert.near(13.02, L.rawEnd(s, 12.03), 1e-9)
		local v = L.view(s, 12.3, 0)
		assert.equal("wind", v.phase)
		assert.near(v.marker, v.fill, 1e-9) -- waiting for the retry
		assert.near(0.72, v.endsIn, 1e-9)
		assert.near(0.52, v.lateBy, 1e-9)
		local sample = L.onShot(s, 13.02, 2.5)
		assert.equal("delayed", sample.kind)
		assert.near(0.05, sample.stopLead, 1e-9)
		assert.near(1.0, sample.fail, 1e-9)
		assert.near(0, sample.pred, 1e-9)
		assert.equal(1, sample.fails)
	end)

	it("a second refusal while standing moves the end again; one while moving only sets the grid", function()
		L.onFail(s, 12.0)
		L.onFail(s, 12.5)
		assert.near(13.5, L.rawEnd(s, 12.6), 1e-9)
		L.onShot(s, 13.5, 2.5) -- cooldown ends at 15.5
		L.setHeld(s, 14, true)
		L.onFail(s, 15.5)
		assert.is_nil(s.windStart)
		assert.is_nil(s.lateStop)
		assert.near(16.5, L.rawEnd(s, 15.7), 1e-9)
	end)

	it("records how early the stop was: positive before the cooldown end, negative after, none standing", function()
		assert.is_nil(L.sample(s, 12.5, 2.5).stopLead)
		L.setHeld(s, 10.1, true)
		L.setHeld(s, 11.4, false)
		s.lead = 0.18
		local a = L.onShot(s, 12.5, 2.5) -- cooldown ends at 14.5
		assert.equal("intime", a.kind)
		assert.near(0.6, a.stopLead, 1e-9)
		assert.near(0.18, a.lead, 1e-9)
		L.setHeld(s, 13, true)
		L.setHeld(s, 14.7, false)
		assert.near(-0.2, L.onShot(s, 15.2, 2.5).stopLead, 1e-9)
	end)

	it("summarizes the earliest refused stop and the latest stop that was on time", function()
		local sl = L.summarize({
			{ kind = "delayed", stopLead = 0.09, fails = 1, late = 0.5, lat = 0.08 },
			{ kind = "delayed", stopLead = 0.03, fails = 1, late = 0.5 },
			{ kind = "delayed", stopLead = -0.3, late = 0.8 },
			{ kind = "intime", stopLead = 0.66, late = 0.01, lat = 0.07 },
			{ kind = "intime", stopLead = 0.21, late = 0.0, lat = 0.09 },
			{ kind = "intime", stopLead = 0.12, late = 0.48 }, -- late with no refusal seen: counts as refused
			{ kind = "still", late = 0.02 },
		}).stopLead
		assert.equal(4, sl.refused)
		assert.near(0.12, sl.refusedMax, 1e-9)
		assert.equal(2, sl.onTime)
		assert.near(0.21, sl.onTimeMin, 1e-9)
		assert.near(0.09, sl.onTimeLat, 1e-9)
		local empty = L.summarize({}).stopLead
		assert.equal(0, empty.refused)
		assert.is_nil(empty.refusedMax)
	end)

	it("moving inside the wind-up cancels it", function()
		L.setHeld(s, 12.3, true)
		assert.equal("late", L.view(s, 12.35, 0).phase)
		L.setHeld(s, 12.4, false)
		assert.near(12.9, L.rawEnd(s, 12.4), 1e-9)
	end)

	it("a standing player whose shot does not come sees a full bar that waits", function()
		local v = L.view(s, 13.2, 0)
		assert.equal("wait", v.phase)
		assert.near(1, v.fill, 1e-9)
		assert.near(0, v.endsIn, 1e-9)
	end)

	it("the latency lead turns the last stretch of the cooldown into stop", function()
		assert.equal("run", L.view(s, 11.85, 0.1).phase)
		local v = L.view(s, 11.95, 0.1)
		assert.equal("stop", v.phase)
		assert.near(0.8 - 0.1 / 2.5, v.leadMark, 1e-9)
	end)

	it("the view takes the lead from the state when none is given", function()
		s.lead = 0.18
		local v = L.view(s, 11.83)
		assert.equal("stop", v.phase)
		assert.near(0.8 - 0.18 / 2.5, v.leadMark, 1e-9)
		assert.equal("run", L.view(s, 11.81).phase)
		assert.near(12.5, L.rawEnd(s, 11.83), 1e-9) -- the lead moves the marker, never the on-time end
	end)

	it("the first shot leaves one wind-up and one lead after the later of Auto Shot on and the stop", function()
		local f = L.new({ lead = 0.18 })
		L.onAuto(f, 5, true)
		assert.near(5.68, L.rawEnd(f, 5.1), 1e-9)
		assert.near(0, L.onShot(f, 5.68, 2.5).pred, 1e-9)
		local g = L.new({ lead = 0.18 })
		L.setHeld(g, 4, true)
		L.onAuto(g, 5, true)
		assert.near(5.3 + 0.68, L.rawEnd(g, 5.3), 1e-9) -- still moving: counted from now
		L.setHeld(g, 5.4, false)
		assert.near(6.08, L.rawEnd(g, 5.9), 1e-9)
		-- Auto Shot switched on again inside a cooldown: the cooldown decides when it is the later one
		L.onShot(g, 6.08, 2.5) -- cooldown ends at 8.08
		L.onAuto(g, 6.5, false)
		L.onAuto(g, 7, true)
		assert.near(8.58, L.rawEnd(g, 7.1), 1e-9)
	end)

	it("Auto Shot going on forgets an older refusal", function()
		L.setHeld(s, 10.1, true)
		L.onFail(s, 12.0)
		L.onAuto(s, 12.1, false)
		L.setHeld(s, 12.2, false)
		L.onAuto(s, 300, true)
		assert.is_nil(s.failAt)
		assert.is_nil(s.nextAttempt)
		local sample = L.onShot(s, 300.5, 2.5)
		assert.equal("first", sample.kind)
		assert.is_nil(sample.fail)
		assert.is_nil(sample.fails)
		assert.is_nil(sample.stopLead)
	end)

	it("the first shot winds up from the later of Auto Shot on and the stop", function()
		local f = L.new()
		L.setHeld(f, 4, true)
		L.onAuto(f, 5, true)
		assert.is_true(L.view(f, 5.2, 0).active)
		assert.equal("late", L.view(f, 5.2, 0).phase)
		L.setHeld(f, 5.4, false)
		assert.near(5.9, L.rawEnd(f, 5.5), 1e-9)
		local sample = L.onShot(f, 5.9, 2.5)
		assert.equal("first", sample.kind)
		assert.near(0.5, sample.stand, 1e-9)
		assert.is_nil(sample.late)
	end)

	it("classifies still and moving shots, and a still shot's lateness", function()
		local a = L.onShot(s, 12.52, 2.5)
		assert.equal("still", a.kind)
		assert.near(0.02, a.late, 1e-9)
		assert.is_nil(a.stand)
		L.setHeld(s, 13, true)
		assert.equal("moving", L.onShot(s, 15.02, 2.5).kind)
	end)

	it("a speed change scales what is left of the swing", function()
		L.onSpeed(s, 11.5, 1.25) -- 1.0 s left at half the speed: 0.5 s left
		assert.near(12.0, s.shotAt + s.speed, 1e-9)
		assert.near(11.5, L.ready(s), 1e-9)
		assert.equal(1, s.counters.speedChanges)
	end)

	it("hides when Auto Shot is off and the cooldown has run out", function()
		L.onAuto(s, 10.5, false)
		assert.is_true(L.view(s, 12, 0).active)
		assert.is_false(L.view(s, 12.6, 0).active)
	end)

	it("summarizes by kind with medians and the smallest value", function()
		local sum = L.summarize({
			{ kind = "still", late = 0.02 },
			{ kind = "still", late = 0.04 },
			{ kind = "still", late = -0.01 },
			{ kind = "delayed", stand = 0.9, fail = 1.4, pred = 0.1 },
			{ kind = "delayed", stand = 0.7, fail = 1.0, pred = -0.1 },
		})
		assert.equal(3, sum.still.n)
		assert.near(0.02, sum.still.late, 1e-9)
		assert.near(0.8, sum.delayed.stand, 1e-9)
		assert.near(0.7, sum.delayed.standMin, 1e-9)
		assert.equal(0, sum.first.n)
	end)

	it("keeps the newest samples only", function()
		local list = {}
		for i = 1, L.MAX_SAMPLES + 5 do
			L.push(list, { i = i })
		end
		assert.equal(L.MAX_SAMPLES, #list)
		assert.equal(6, list[1].i)
	end)
end)

describe("Core", function()
	local ns

	before_each(function()
		mock.install()
	end)

	it("runs the bar from the client's events and records the shot", function()
		ns = mock.loadAddon(".")
		mock.fire("START_AUTOREPEAT_SPELL")
		mock.advance(0.5)
		mock.fire("PLAYER_SWING", 2.5, 2)
		assert.is_true(ns.bar:IsShown())
		assert.equal("first", ns.db.samples[1].kind)
		assert.near(0.06, ns.db.samples[1].lat, 1e-9)
		-- latency 0.06 + margin 0.10: the first shot was expected at +0.66 s and came at +0.5 s
		assert.near(0.16, ns.db.samples[1].lead, 1e-9)
		assert.near(-0.16, ns.db.samples[1].pred, 1e-9)
		assert.near(0.8 - 0.16 / 2.5, ns.lastView.leadMark, 1e-9)
		mock.advance(1)
		assert.equal("MOVE", ns.bar.text:GetText())
		mock.moving = true
		mock.advance(1.3)
		assert.equal("STOP +0.3", ns.bar.text:GetText())
		mock.fire("UNIT_SPELLCAST_FAILED_QUIET", "player", "guid", 75)
		mock.moving = false
		mock.advance(0.1)
		-- refused at +2.3 s, so the retry is at +2.8 s and the shot at +3.3 s: 0.8 s after the on-time shot
		assert.equal("STAND +0.8", ns.bar.text:GetText())
		mock.advance(0.9)
		mock.fire("PLAYER_SWING", 2.5, 2)
		assert.equal("delayed", ns.db.samples[2].kind)
		mock.fire("STOP_AUTOREPEAT_SPELL")
		mock.advance(3)
		assert.is_false(ns.bar:IsShown())
	end)

	it("counts a melee swing and ignores other units and spells", function()
		ns = mock.loadAddon(".")
		mock.fire("START_AUTOREPEAT_SPELL")
		mock.fire("PLAYER_SWING", 2.0, 0)
		mock.fire("UNIT_SPELLCAST_FAILED_QUIET", "pet", "guid", 75)
		mock.fire("UNIT_SPELLCAST_FAILED_QUIET", "player", "guid", 2973)
		assert.equal(1, ns.state.counters.melee)
		assert.equal(0, ns.state.counters.fails)
		assert.equal(0, #ns.db.samples)
	end)

	it("counts secret values instead of reading them", function()
		ns = mock.loadAddon(".")
		local secret = {}
		mock.secret[secret] = true
		mock.fire("PLAYER_SWING", secret, 2)
		mock.fire("UNIT_SPELLCAST_FAILED_QUIET", "player", "guid", secret)
		assert.equal(1, ns.secret.swing)
		assert.equal(1, ns.secret.fail)
		assert.equal(0, #ns.db.samples)
	end)

	it("stays off on another class and says so", function()
		mock.class = "ROGUE"
		ns = mock.loadAddon(".")
		assert.is_nil(ns.bar)
		assert.matches("not a hunter", ns.db.selftest.status)
		SlashCmdList.SHOTCLOCK("")
		assert.matches("not a hunter", mock.chat[#mock.chat])
	end)

	it("writes the selftest with the code's version, the model and the summary", function()
		ns = mock.loadAddon(".")
		mock.fire("PLAYER_LOGOUT")
		local st = ShotClockDB.selftest
		assert.equal("logout", st.phase)
		assert.equal(ns.VERSION, st.version)
		assert.equal(0.5, st.model.windup)
		assert.is_false(st.model.windupSetByUser)
		assert.equal(0, st.summary.still.n)
	end)

	it("/shotclock windup sets and resets the wind-up; pos moves the bar", function()
		ns = mock.loadAddon(".")
		SlashCmdList.SHOTCLOCK("windup 0.3")
		assert.equal(0.3, ns.state.windup)
		assert.equal(0.3, ns.db.config.windup)
		SlashCmdList.SHOTCLOCK("windup reset")
		assert.equal(0.5, ns.state.windup)
		SlashCmdList.SHOTCLOCK("pos 10 -40")
		assert.equal(10, ns.db.config.x)
		assert.equal(-40, ns.db.config.y)
		SlashCmdList.SHOTCLOCK("")
		assert.matches("ShotClock 0.1.1: 0 shots recorded", mock.chat[#mock.chat - 5])
		assert.matches("stop lead: 0.16 s %(latency %+ margin 0.10%)", mock.chat[#mock.chat])
	end)

	it("/shotclock margin sets the lead margin, refuses nonsense and resets", function()
		ns = mock.loadAddon(".")
		assert.near(0.16, ns.lead(), 1e-9)
		SlashCmdList.SHOTCLOCK("margin 0.2")
		assert.equal(0.2, ns.db.config.margin)
		assert.near(0.26, ns.lead(), 1e-9)
		SlashCmdList.SHOTCLOCK("margin 3")
		assert.equal(0.2, ns.db.config.margin)
		assert.matches("margin <0 to 0.5>", mock.chat[#mock.chat])
		SlashCmdList.SHOTCLOCK("margin reset")
		assert.equal(0.1, ns.db.config.margin)
		SlashCmdList.SHOTCLOCK("lead")
		assert.equal(0, ns.lead())
	end)

	it("draws the white marker at the stop moment and the thin line at the cooldown's end", function()
		ns = mock.loadAddon(".")
		mock.fire("START_AUTOREPEAT_SPELL")
		mock.advance(0.5)
		mock.fire("PLAYER_SWING", 2.5, 2)
		mock.advance(1)
		local v = ns.lastView
		assert.is_true(v.leadMark < v.marker)
		assert.is_true(ns.bar.readyLine:IsShown())
		assert.is_true(ns.bar.stopZone:IsShown())
		SlashCmdList.SHOTCLOCK("lead")
		mock.advance(0.1)
		assert.is_false(ns.bar.readyLine:IsShown())
		assert.is_false(ns.bar.stopZone:IsShown())
	end)

	it("a refusal while standing shows in the words under the bar", function()
		ns = mock.loadAddon(".")
		mock.fire("START_AUTOREPEAT_SPELL")
		mock.advance(0.5)
		mock.fire("PLAYER_SWING", 2.5, 2)
		mock.moving = true
		mock.advance(1.95)
		mock.moving = false
		mock.advance(0.1) -- stood at +2.05 s at the latest: past the cooldown end at +2.0 s
		mock.fire("UNIT_SPELLCAST_FAILED_QUIET", "player", "guid", 75)
		mock.advance(0.1)
		-- refused at +2.05 s: retry at +2.55 s, shot at +3.05 s
		assert.matches("^STAND %+0%.[56]", ns.bar.text:GetText())
	end)

	it("sets the 0.65 s stopgap wind-up of 0.1.0 back once, and keeps one chosen later", function()
		ns = mock.loadAddon(".", { config = { windup = 0.65 } })
		assert.equal(0.5, ns.state.windup)
		assert.is_nil(ns.db.config.windup)
		assert.matches("stopgap", ns.upgradeNote)
		assert.matches("stopgap", ns.db.selftest.upgradeNote)
		ns = mock.loadAddon(".", { config = { windup = 0.65, margin = 0.1 } })
		assert.equal(0.65, ns.state.windup)
		assert.is_nil(ns.upgradeNote)
	end)

	it("keeps a saved wind-up and samples across a reload", function()
		ns = mock.loadAddon(".", { config = { windup = 0.4 }, samples = { { kind = "still", late = 0 } } })
		assert.equal(0.4, ns.state.windup)
		assert.equal(1, #ns.db.samples)
		assert.equal(233, ns.db.config.x)
	end)
end)
