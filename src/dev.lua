-- src/dev.lua — Dev plugins (loaded from dev_plugins): telling one from a published
-- one, console logging, and the plugin window's "Crash client".
--
-- Plugin.RemoteID is undocumented: negative for dev plugins (UberMouse/rsplugins
-- notes), the mod.io id when published.

local M = {}

function M.isDevPlugin()
	local ok, remoteID = pcall(function()
		return Plugin.RemoteID
	end)
	return ok and type(remoteID) == "number" and remoteID < 0
end

-- Log a message to the developer console, dev plugins or published: only for what a
-- bug report needs (a part of the plugin that failed, src/guard.lua). `log` is called
-- from a Lua function, so the client knows whose it is: it puts the plugin's name in
-- front of each line.
-- ponytail: whether a published plugin's lines show in a player's console isn't known.
function M.warn(message)
	if type(log) == "function" then
		pcall(function()
			log(tostring(message))
		end)
	end
end

-- Log a message to the developer console, for dev plugins only (a published plugin
-- stays quiet).
function M.log(message)
	if M.isDevPlugin() then
		M.warn(message)
	end
end

-- The plugin window's dev-only "Crash client": crash the game client, so
-- PluginShutdown never runs, to test what a crash leaves (src/sound/controller.lua's
-- login music volume). Two ways the client has crashed before, in turn (the button
-- crashes it, seen in the client, Nov 2026; which of the two does isn't known):
-- - CRASH_SOUNDS: the sounds the alarm list played by mistake while its numbers were
--   one off (the neighbours of ARCH_INFO_POPUP, CUCKOO, and the "time grows short" voice
--   line); playing one of them crashed the game (Nov 2026; which one isn't known).
-- - a stylesheet's GetValue with a ui.StyleValue key of 2^31 or more (types/rs3
--   ui/stylesheets.lua; AGENTS.md "Stylesheets"). An unknown key such as 0xFFFFFFFF
--   doesn't crash it (seen in the client, Nov 2026), so these are the walked keys.
M.CRASH_SOUNDS = { 48144, 4858, 51525 }
function M.crashClient()
	if not M.isDevPlugin() then
		return
	end
	M.log("crashing the client (dev button)")
	for _, soundID in ipairs(M.CRASH_SOUNDS) do
		pcall(audio.Play, soundID)
	end
	pcall(function()
		local sheet = ui.StyleSheets:Find(id.StyleSheet.BUTTON_DEFAULT)
		if not sheet then
			return
		end
		local function walk(keys, depth)
			for _, value in pairs(keys) do
				if math.type(value) == "integer" and value >= 2 ^ 31 then
					sheet:GetValue(value)
				elseif type(value) == "table" and depth < 4 then
					walk(value, depth + 1)
				end
			end
		end
		walk(ui.StyleValue, 0)
	end)
	M.log("Crash client: still running (a sound may crash it a moment later)")
end

return M
