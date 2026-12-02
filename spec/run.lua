-- spec/run.lua — Run every spec, each in its own Lua process (each calls os.exit).
-- From the repo root: lua spec/run.lua. Exits non-zero if any fails.

-- The interpreter is arg's lowest index (options given to it come after it).
local i = -1
while arg[i - 1] do
	i = i - 1
end
local lua = arg[i] or "lua"

local specs = { "spec/timers_spec.lua", "spec/clock_spec.lua", "spec/ui_smoke.lua" }
local failed = {}
for _, spec in ipairs(specs) do
	print("== " .. spec)
	local ok = os.execute(string.format('"%s" %s', lua, spec))
	if not ok then
		failed[#failed + 1] = spec
	end
end
if #failed > 0 then
	print("FAILED: " .. table.concat(failed, ", "))
	os.exit(1)
end
print("All specs passed.")
