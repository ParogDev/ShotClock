-- luacheck for a WoW: Forever addon. Run from this folder (tools\lua.ps1 does): the generated globals list
-- lives in the scaffolding root; standalone (CI in this repo) falls back to a short list.
std = "lua51"
max_line_length = 140
codes = true
ignore = {
	"212/self", -- unused self
	"212/_.*", -- unused args named _x
	"211/_.*", -- unused locals named _x
}

local ok, wow = pcall(dofile, "../../tools/luacheck-wow-globals.lua")
if ok and type(wow) == "table" then
	read_globals = {}
	for _, g in ipairs(wow.read_globals) do
		if g ~= "SlashCmdList" then
			read_globals[#read_globals + 1] = g
		end
	end
else
	-- CI in this repo runs standalone: every global the addon touches must be here.
	read_globals = {
		"CreateFrame", "C_AddOns", "C_Spell", "GetBuildInfo", "WOW_PROJECT_ID", "issecretvalue", "date",
		"GetTime", "GetNetStats", "IsPlayerMoving", "GetUnitSpeed", "IsFalling", "UnitAttackSpeed", "UnitClass",
	}
end
-- FrameXML globals the generated list doesn't carry (it is built from the C API lists).
for _, g in ipairs({ "DEFAULT_CHAT_FRAME", "UIParent", "GameFontHighlight" }) do
	read_globals[#read_globals + 1] = g
end

globals = { "ShotClock", "ShotClockDB", "SLASH_SHOTCLOCK1", "SlashCmdList" }

files["tests/"] = { std = "+busted", globals = { "ShotClock", "ShotClockDB", "_G" } }
exclude_files = { ".luacheckrc", ".release/" }
