-- Minimal WoW client globals so the addon loads under busted, plus a scriptable world: a clock, movement,
-- latency and secret values. Dumb tables, not a client; the real check is the in-game reload.
local M = {}

local function noop() end

local widgetMeta = {}

local function widget(w)
	w = setmetatable(w or {}, widgetMeta)
	function w:Show()
		self._shown = true
	end
	function w:Hide()
		self._shown = false
	end
	function w:SetShown(v)
		self._shown = v and true or false
	end
	function w:IsShown()
		return self._shown == true
	end
	function w:SetText(s)
		self._text = s
	end
	function w:GetText()
		return self._text
	end
	function w:SetWidth(v)
		self._width = v
	end
	return w
end
widgetMeta.__index = function(_, k)
	if type(k) == "string" and k:sub(1, 6) == "Create" then
		return function()
			return widget()
		end
	end
	return noop
end

local function newFrame()
	local f = widget({ _events = {} })
	function f:RegisterEvent(e)
		self._events[e] = true
	end
	function f:SetScript(k, fn)
		self["_" .. k] = fn
	end
	M.frames[#M.frames + 1] = f
	return f
end

function M.install()
	M.frames = {}
	M.clock = 1000
	M.secret = {}
	M.chat = {}
	M.class = "HUNTER"
	M.moving, M.falling, M.speed = false, false, 0
	M.worldLatency = 60
	M.rangedSpeed = 2.8
	M.autoRepeat = false
	_G.CreateFrame = newFrame
	_G.UIParent = widget()
	_G.GameFontHighlight = {}
	_G.DEFAULT_CHAT_FRAME = {
		AddMessage = function(_, line)
			M.chat[#M.chat + 1] = line
		end,
	}
	_G.SlashCmdList = {}
	_G.WOW_PROJECT_ID = 18
	_G.GetBuildInfo = function()
		return "1.60.1", "70790", "Nov 4 2026", 16001
	end
	_G.C_AddOns = {
		GetAddOnMetadata = function()
			return "@project-version@"
		end,
	}
	_G.date = function(fmt)
		return os.date(fmt)
	end
	_G.issecretvalue = function(v)
		return v ~= nil and M.secret[v] == true
	end
	_G.GetTime = function()
		return M.clock
	end
	_G.GetNetStats = function()
		return 0, 0, 30, M.worldLatency
	end
	_G.UnitClass = function()
		return "Hunter", M.class
	end
	_G.IsPlayerMoving = function()
		return M.moving
	end
	_G.IsFalling = function()
		return M.falling
	end
	_G.GetUnitSpeed = function()
		return M.speed, 7, 7, 4.72
	end
	_G.UnitAttackSpeed = function()
		return 2.0, nil, M.rangedSpeed
	end
	_G.C_Spell = {
		IsAutoRepeatSpell = function()
			return M.autoRepeat
		end,
	}
	_G.ShotClock = nil
	_G.ShotClockDB = nil
	return M
end

-- Loads the addon in TOC order with (ADDON_NAME, namespace) as varargs, then fires ADDON_LOADED and
-- PLAYER_LOGIN the way the client does.
function M.loadAddon(dir, saved)
	local ns = {}
	for _, f in ipairs({ "Logic.lua", "Core.lua" }) do
		local chunk, err = loadfile(dir .. "/" .. f)
		assert(chunk, err)
		chunk("ShotClock", ns)
	end
	_G.ShotClockDB = saved
	M.fire("ADDON_LOADED", "ShotClock")
	M.fire("PLAYER_LOGIN")
	M.ns = ns
	return ns
end

function M.fire(event, ...)
	for _, f in ipairs(M.frames) do
		if f._OnEvent and (f._events[event] or event == "ADDON_LOADED") then
			f._OnEvent(f, event, ...)
		end
	end
end

-- Moves the clock and runs one frame.
function M.advance(sec)
	M.clock = M.clock + sec
	for _, f in ipairs(M.frames) do
		if f._OnUpdate then
			f._OnUpdate(f, sec)
		end
	end
end

return M
