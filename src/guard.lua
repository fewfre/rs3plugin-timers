-- src/guard.lua — Keeping the plugin running when one part of it fails.
--
-- The plugin leans on things that may change under it: PrettyUI's internals (the
-- combo box's, the panel's resize handles, its scroll controller: CLIENT_TESTING.md
-- lists them) and undocumented client behaviour. Each of those is checked for before
-- use, but one could still be there and work differently. So:
--   * `run` calls a part of the plugin (a tick's overlay update, a deferred click, a
--     destroy at shutdown) in a pcall: if it fails, the rest still runs, and the
--     timers keep counting, saving, and playing their alarms;
--   * `replace` and `after` change a PrettyUI method such that, if our version ever
--     fails, PrettyUI's own takes over for good (the fix is lost, not the control).
-- A failure is noted once per name and error a load (up to a few errors a name, so
-- one that repeats with changing text can't flood the console), and logged to the
-- developer console (published plugins too, for bug reports) on our next tick
-- (`flush`): `replace` and `after` may fail while running as PrettyUI, where our own
-- globals, and so `log`, aren't there.
-- ponytail: only run headless (spec/smoke/guards.lua), by breaking internals on
-- purpose; no failure has been seen in the client yet (CLIENT_TESTING.md).

local dev = require("src/dev")

local M = {}

-- Each failure's first error, by name, while the module stays loaded (the smoke
-- test checks it's empty after each area, across that area's loads).
M.failures = {}
local ERRORS_A_NAME = 3 -- different errors logged for one name a load
local noted = {} -- by name, this load: the errors noted (and how many)
local unlogged = {} -- { name, err } noted but not yet logged

-- Note that `name` failed with `err`: a failure that repeats every tick, once; a
-- different one under the same name (another deferred action, say), again. Standard
-- library only: may run as PrettyUI.
function M.report(name, err)
	local text = tostring(err)
	local seen = noted[name]
	if not seen then
		seen = { n = 0, texts = {} }
		noted[name] = seen
	end
	if not seen.texts[text] and seen.n < ERRORS_A_NAME then
		seen.texts[text] = true
		seen.n = seen.n + 1
		M.failures[name] = M.failures[name] or text
		unlogged[#unlogged + 1] = { name = name, err = text }
	end
end

-- At load: failures are noted (and logged) afresh. Modules stay loaded across
-- main.lua's loads (maybe the client's `prl` too), so a failure seen before a reload
-- would otherwise never be logged again.
function M.reset()
	noted, unlogged = {}, {}
end

-- Log the failures noted since the last call (from our own context: each tick).
function M.flush()
	while #unlogged > 0 do
		local f = table.remove(unlogged, 1)
		dev.warn(f.name .. " failed, carrying on without it: " .. f.err)
	end
end

-- Call fn(...) as part `name`: true if it ran, false (noted) if it failed.
function M.run(name, fn, ...)
	local ok, err = pcall(fn, ...)
	if not ok then
		M.report(name, err)
	end
	return ok
end

-- Replace method `key` of `obj` with `replacement`. Should it fail, the original
-- runs instead, then and from then on (anything the replacement did before failing
-- stays done: write replacements that the original can safely follow).
function M.replace(name, obj, key, replacement)
	local original = obj[key]
	local failed = false
	obj[key] = function(...)
		if not failed then
			local results = table.pack(pcall(replacement, ...))
			if results[1] then
				return table.unpack(results, 2, results.n)
			end
			failed = true
			M.report(name, results[2])
		end
		return original(...)
	end
end

-- Run `extra(...)` after method `key` of `obj`, with the same arguments, returning
-- the original's results. Should `extra` fail, it's dropped from then on.
function M.after(name, obj, key, extra)
	local original = obj[key]
	local failed = false
	obj[key] = function(...)
		local results = table.pack(original(...))
		if not failed then
			local ok, err = pcall(extra, ...)
			if not ok then
				failed = true
				M.report(name, err)
			end
		end
		return table.unpack(results, 1, results.n)
	end
end

return M
