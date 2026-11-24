-- src/dev.lua — Telling a dev plugin (loaded from dev_plugins) from a published one.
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

-- Log a message to the developer console, for dev plugins only (a published plugin
-- stays quiet). `log` is called from a Lua function, so the client knows whose it is:
-- it puts the plugin's name in front of each line.
function M.log(message)
	if M.isDevPlugin() and type(log) == "function" then
		pcall(function()
			log(tostring(message))
		end)
	end
end

return M
