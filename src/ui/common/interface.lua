-- src/ui/common/interface.lua — Whether a game interface is still loaded, by its number.
--
-- A component of an unloaded interface must not be touched, not even to read its
-- id (PrettyUI's rule): that can crash the client, past any pcall. Logging out
-- unloads the game's interfaces before PluginShutdown, and closing the plugin
-- window unloads its own. So each user reads the interface's number while it's
-- there (a component's id >> 16, or `id.Component` value >> 16) and checks that
-- number here before touching anything of it.

local M = {}

-- Whether the interface with this number is loaded (nil: assume so).
---@param interfaceID number?
---@return boolean
function M.loaded(interfaceID)
	if interfaceID == nil then
		return true
	end
	local ok, iface = pcall(function()
		return ui.Interfaces:GetInterface(interfaceID)
	end)
	return ok and iface ~= nil
end

return M
