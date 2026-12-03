-- src/ui/buff_bar.lua — Finished timers in the game's own buff or debuff bar.
--
-- A timer with `buffBar` set ("buff" or "debuff") gets an entry in that bar
-- through PrettyUI's BuffBar while it's finished, or for a repeating timer (or
-- alarm) with "Show until dismissed", once it went off until dismissed
-- (Timers.isAlerting): a timer icon labelled DONE, its name in the tooltip, and
-- (buffs only; debuffs are always red) a border in its finished colour. Restarting, editing it off, or deleting the timer removes it;
-- after a reload, a timer still finished shows again. With "Pulse when finished"
-- a faint wash of the finished colour behind the icon pulses with the overlay's
-- bar: its background, which the handles can't change, so through a PrettyUI
-- 1.3.0 internal (backgroundOf); without that, no pulse. The label stays white,
-- like the game's own buffs.
--
-- Clicking an entry that's waiting to be dismissed (app.needsDismiss: ALARM, or
-- its sound repeating) dismisses it. BuffBar has no click option and its parts
-- are click-through; the click is hooked on the layer its tooltip hangs on,
-- through the same internal entry lookup (tooltipTargetOf). Without it, no click.
-- In PrettyUI 1.3.3 that layer takes the mouse; 1.4.0 makes it click-through too
-- (so the game's camera works under the entry), which would leave the hook no
-- click. So sync sets it to take clicks only while the entry is waiting to be
-- dismissed, and lets them through to the game otherwise. Seen working in the
-- client on 1.3.3 (Dec 2026).
-- ponytail: on 1.4.0 only read from its source (Dec 2026), not yet seen.
--
-- The label's font fits the game's icon size (its buff bar settings: small to
-- large), read from the bar's own slots as PrettyUI does; a size change adds the
-- entry again in the new font (BuffBar takes the font only when adding).
--
-- A bar's interface can go (logging out unloads the game's interfaces before
-- PluginShutdown runs), and touching a component of an unloaded interface can crash
-- the client, past any pcall (src/ui/common/interface.lua). PrettyUI's
-- removeBuff/removeDebuff destroy the entry's components without checking, so an
-- entry is only removed, and its background only pulsed, while its bar's interface
-- is loaded (checked by number, from its component id); otherwise it is forgotten,
-- its components gone with the interface. Logging out with an entry showing once
-- crashed the client; with this check it doesn't (seen in the client, Nov 2026),
-- though the crash wasn't reproduced without it, so its cause isn't proven.
-- PrettyUI's own per-tick layout (while any entry exists) and its BuffBar.Shutdown
-- also touch the bar without that check; nothing here can change those.
--
-- The icon is RS3_ICON_TIMER_23PX (from the cache's sprite names). All of this was
-- seen working in the client (Nov 2026), as were switching between the Modern and
-- Classic interface and hopping worlds with entries showing (no crash, no doubled
-- entry). Beyond that, how PrettyUI's entries behave when the game moves, hides, or
-- reloads its bars is PrettyUI's (it looks each bar up once and keeps it).

local Timers = require("src/timers")
local Colour = require("src/ui/colour")
local Interface = require("src/ui/common/interface") -- whether a bar's interface is loaded

local M = {}

-- Tried in order: the first name the client knows is used.
local SPRITE_NAMES = { "RS3_ICON_TIMER_23PX", "ICON_TIMER", "CLAN_ICON_HOURGLASS" }
local LABEL = "DONE"
local LABEL_RGBA = 0xFFFFFFFF -- BuffBar's default
-- The label's font: the first of these (largest first) whose DONE is narrower
-- than the icon, else the smallest. In the client (Nov 2026) the icons are 27, 32,
-- and 36 px (the game's small to large) and DONE is 36/32/31/31/24 px wide in
-- these, so: NOTOSANS_9, NOTOSANS_BOLD_10, NOTOSANS_BOLD_11 (PrettyUI's default,
-- NOTOSANS_BOLD_12, overflowed at all three).
local FONTS = { "NOTOSANS_BOLD_12", "NOTOSANS_BOLD_11", "NOTOSANS_BOLD_10", "NOTOSANS_10", "NOTOSANS_9" }
local DEFAULT_ICON = 28 -- when the bar's slots can't be read
-- The game's bars: their render layers, where the native slots are.
local LAYERS = { buff = "BUFF_BAR__BUFF_RENDER_LAYER", debuff = "DEBUFF_BAR__BUFF_RENDER_LAYER" }
local PULSE_EVERY = 2 -- ticks, as the overlay
-- The background's pulse: the bright end of the timer's finished colour's pulse
-- (for the default amber, the overlay's bright amber), from transparent to this
-- alpha (of 0xFF) at the pulse's bright moment.
local DEFAULT_WASH = 0xD9A03000
local WASH_ALPHA = 0x40
-- After an add fails (the bar isn't there, e.g. a loading screen; PrettyUI logs
-- each failure), wait this many syncs before trying again.
local RETRY_SYNCS = 20

local function spriteID()
	for _, name in ipairs(SPRITE_NAMES) do
		local ok, value = pcall(function()
			return id.Sprite[name]
		end)
		if ok and math.type(value) == "integer" and value > 0 then
			return value
		end
	end
	return nil
end

-- The icon size in a bar, as PrettyUI 1.3.0 reads it: its first native slot's
-- width less 2.
local function iconSize(kind)
	local size
	pcall(function()
		local layer = ui.Interfaces:GetComponent(id.Component[LAYERS[kind]]) --[[@as ui.ComponentCollection?]]
		if layer then
			layer:IterateStaticComponents(function(component)
				size = component.width - 2
				return true
			end)
		end
	end)
	return math.type(size) == "integer" and size > 0 and size or DEFAULT_ICON
end

local function labelWidth(fontName)
	local ok, width = pcall(function()
		return config.Font[fontName]:GetStringWidth(LABEL, false)
	end)
	return ok and type(width) == "number" and width or nil
end

-- The font (its name) for the label at an icon size.
local fontFor = {}
local function labelFont(size)
	if not fontFor[size] then
		local chosen, measured = FONTS[#FONTS], false
		for _, name in ipairs(FONTS) do
			local width = labelWidth(name)
			measured = measured or width ~= nil
			if width and width < size then
				chosen = name
				break
			end
		end
		if not measured then
			return chosen -- try again next time rather than keep a guess
		end
		fontFor[size] = chosen
	end
	return fontFor[size]
end

-- An entry's background rectangle, as PrettyUI 1.3.0's own handle methods find
-- the entry (Handle:SetLabel: `self._bar.entriesByID[self._id]`); nil if that
-- isn't there (a later PrettyUI, or the entry removed).
local function backgroundOf(handle)
	local ok, background = pcall(function()
		local entry = handle._bar.entriesByID[handle._id]
		return entry.background
	end)
	if ok and background ~= nil and pcall(function()
		return background.rgba
	end) then
		return background
	end
	return nil
end

-- The layer an entry's tooltip hangs on, the one part of an entry that isn't
-- click-through (PrettyUI 1.3.3's setTooltip: `entry.tooltipTarget`, made when the
-- entry has a tooltip, as ours always do); nil if that isn't there.
local function tooltipTargetOf(handle)
	local ok, target = pcall(function()
		local entry = handle._bar.entriesByID[handle._id]
		return entry.tooltipTarget
	end)
	if ok and target ~= nil and pcall(function()
		return target.Subscribe
	end) then
		return target
	end
	return nil
end

local HOOK_ID = "persistenttimers-buff"

-- Whether a bar's interface is loaded, by its number: the high 16 bits of the
-- render layer's component id (`id.Component`: interface << 16 | component), so
-- no component is touched to find out.
local function barLoaded(kind)
	local ok, combined = pcall(function()
		return id.Component[LAYERS[kind]]
	end)
	combined = ok and type(combined) == "number" and math.tointeger(combined)
	return combined and Interface.loaded(combined >> 16) or false
end

-- app fields used: timers (list), settings (the default colours), defer,
-- needsDismiss, actions.stopSound
function M.create(app)
	local entries = {} -- timer -> { handle, kind, key, wash? }
	local sprite -- resolved on first use
	local waitSyncs = 0

	local function api()
		local bar = prettyui and prettyui.BuffBar
		if type(bar) == "table" and bar.addBuff and bar.addDebuff and bar.removeBuff and bar.removeDebuff then
			return bar
		end
		return nil
	end

	local function remove(t)
		local e = entries[t]
		entries[t] = nil
		local bar = api()
		if e and bar and barLoaded(e.kind) then
			pcall(e.kind == "buff" and bar.removeBuff or bar.removeDebuff, e.handle)
		end
	end

	-- The entry a timer should have now: nil for none, else what it shows.
	local function wanted(t)
		if not Timers.BUFF_BARS[t.buffBar] or not Timers.isAlerting(t) then
			return nil
		end
		-- Its finished colour (its own, else the default: amber unless changed in the
		-- plugin window), so it stands out from the game's green-bordered buffs.
		local hex = Colour.doneOf(t, app.settings)
		local colour = Colour.rgba(hex)
		local border = t.buffBar == "buff" and colour or nil
		local tip = (t.wentOff and "Went off: " or "Timer finished: ") .. Timers.displayName(t)
		local font = labelFont(iconSize(t.buffBar))
		local wash = DEFAULT_WASH
		if hex ~= Colour.DEFAULT_DONE then
			wash = select(2, Colour.ends(colour)) & 0xFFFFFF00
		end
		wash = t.pulse and wash or nil -- its colour, alpha cleared
		return {
			kind = t.buffBar,
			tip = tip,
			border = border,
			font = font,
			wash = wash,
			key = table.concat({ t.buffBar, tostring(border), font, tostring(wash), tip }, "|"),
		}
	end

	local function add(t, want)
		local bar = api()
		if not bar then
			return
		end
		sprite = sprite or spriteID()
		local ok, handle = pcall(want.kind == "buff" and bar.addBuff or bar.addDebuff, {
			-- PrettyUI's automatic component IDs for the entry (and its tooltip), as for
			-- our roots. Without it, the entry takes the legacy allocation, which goes in
			-- PrettyUI v2 and logs a notice to the console; with it, no notice (both seen
			-- in the client, Nov 2026). Read from these options in PrettyUI 1.3.3's
			-- buff_bar.lua (Components.policyOf); the Buff Bar docs don't list it.
			-- ponytail: that the entries, their tooltips, and the pulse look the same with
			-- it isn't checked yet.
			categoryID = "auto",
			spriteID = sprite,
			label = LABEL,
			labelRgba = LABEL_RGBA,
			font = id.Font[want.font],
			borderRgba = want.border,
			tooltip = want.tip,
		})
		if ok and handle then
			local target = tooltipTargetOf(handle)
			entries[t] = { handle = handle, kind = want.kind, key = want.key, wash = want.wash, target = target }
			-- A click dismisses it (deferred: it may run as PrettyUI); the entry goes
			-- with the next sync. Returns true so later listeners still run.
			if target then
				local dismiss = app.defer(function()
					if entries[t] and app.needsDismiss(t) then
						app.actions.stopSound(t)
					end
				end)
				pcall(function()
					target:Subscribe(ui.Hook.ONCLICK, HOOK_ID, function()
						dismiss()
						return true
					end)
				end)
			end
		else
			waitSyncs = RETRY_SYNCS
		end
	end

	-- Bring the bars in line with the timers (per refresh, ~2 per second).
	local function sync()
		local timers = app.timers
		local listed = {}
		for _, t in ipairs(timers) do
			listed[t] = true
		end
		for t in pairs(entries) do
			if not listed[t] then
				remove(t) -- deleted
			end
		end
		if waitSyncs > 0 then
			waitSyncs = waitSyncs - 1
		end
		local loaded = { buff = barLoaded("buff"), debuff = barLoaded("debuff") }
		for _, t in ipairs(timers) do
			local e = entries[t]
			if e and not loaded[e.kind] then
				entries[t] = nil -- its interface is gone, and its components with it
				e = nil
			end
			-- (nothing read from a bar whose interface isn't loaded)
			local want = loaded[t.buffBar] and wanted(t) or nil
			-- SetVisible(true) is a no-op on a live entry, false once it's gone
			-- (PrettyUI's own shutdown removes every entry). Without the method (a
			-- later PrettyUI), taken as live.
			local live = e and (type(e.handle.SetVisible) ~= "function"
				or select(2, pcall(e.handle.SetVisible, e.handle, true)) == true)
			if e and (not want or e.key ~= want.key or not live) then
				remove(t)
				e = nil
			end
			if want and not e and waitSyncs == 0 then
				add(t, want)
				e = entries[t]
			end
			-- Takes clicks only while a click would dismiss it (the file's header).
			local through = not app.needsDismiss(t)
			if e and e.target and e.through ~= through then
				e.through = through
				pcall(function()
					e.target.clickthrough = through
				end)
			end
		end
	end

	return {
		sync = sync,
		-- Per Event.Logic tick (`ticks` since load): pulse the backgrounds that pulse.
		onTick = function(ticks)
			if ticks % PULSE_EVERY ~= 0 then
				return
			end
			local amount = Colour.amount(ticks)
			local loaded = {}
			for _, e in pairs(entries) do
				if e.wash and loaded[e.kind] == nil then
					loaded[e.kind] = barLoaded(e.kind)
				end
				local background = e.wash and loaded[e.kind] and backgroundOf(e.handle)
				if background then
					pcall(function()
						background.rgba = e.wash | math.floor(WASH_ALPHA * amount + 0.5)
					end)
				end
			end
		end,
		-- Remove every entry (PluginShutdown).
		destroy = function()
			for t in pairs(entries) do
				remove(t)
			end
		end,
	}
end

return M
