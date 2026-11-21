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

return M
