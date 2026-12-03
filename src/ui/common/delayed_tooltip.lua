-- src/ui/common/delayed_tooltip.lua — PrettyUI tooltips that wait a moment before showing.
--
-- Not a PrettyUI component of its own: a plain `prettyui.Tooltip.attach`, given
-- hover handlers (PrettyUI 1.3.x, `hoverHandlers`: types/local.d.lua) that start
-- a countdown instead of showing it at once. It shows once the pointer has stayed
-- DELAY ticks, so sweeping across a row of them doesn't flash each one; leaving
-- hides it, or stops the countdown. `onButton` does the same for a SpriteButton,
-- whose own tooltip PrettyUI shows at once.
--
-- One set per owner (`new()`), driven by its Event.Logic tick (`onTick`); only
-- one tooltip waits at a time, the last one the pointer came onto. The owner
-- destroys the tooltips (`Destroy()`), and calls `forget()` when it does.

local M = {}

-- Ticks the pointer stays before the tooltip shows (200 ms; feels right in the
-- client, Nov 2026).
M.DELAY = 10

---@class DelayedTooltips
---@field attach fun(target: ui.Component, parent: any, text: string): PrettyUI.Tooltip?
---@field onButton fun(button: PrettyUI.SpriteButton, parent: any, text: string): PrettyUI.Tooltip?
---@field onTick fun()
---@field forget fun()

---@return DelayedTooltips
function M.new()
	local waiting, wait = nil, 0 -- the tooltip waiting to show, and the ticks left

	local set = {}

	-- A tooltip with `text` on `target` (in `parent`, as Tooltip.attach takes
	-- them), above it (PrettyUI falls back to another side when there's no room).
	function set.attach(target, parent, text)
		return prettyui.Tooltip.attach(target, parent, { text = text, placement = "above" }, {
			-- These run as PrettyUI: upvalues and method calls only.
			onMouseOver = function(tip)
				waiting, wait = tip, M.DELAY
			end,
			onMouseLeave = function(tip)
				if waiting == tip then
					waiting = nil
				end
				tip:Hide()
			end,
		})
	end

	-- Give SpriteButton `button` (made without a tooltip) a delayed one instead,
	-- kept where PrettyUI keeps its own (`button.tooltip`, which callers may Hide),
	-- with SetTooltip changing its text. Returns the tooltip.
	function set.onButton(button, parent, text)
		local raw = button --[[@as table]]
		raw.tooltip = set.attach(button.root, parent, text)
		raw.SetTooltip = function(self, newText)
			if self.tooltip then
				self.tooltip:SetText(newText)
			end
		end
		return raw.tooltip
	end

	-- Per Event.Logic tick: count down, and show the waiting tooltip when due, unless
	-- its target was hidden meanwhile (a button that hid itself when clicked).
	function set.onTick()
		if not waiting then
			return
		end
		wait = wait - 1
		if wait <= 0 then
			local target = waiting.target
			if target and not target.hidden then
				waiting:Show()
			end
			waiting = nil
		end
	end

	-- The tooltips are being destroyed: nothing waits any more.
	function set.forget()
		waiting = nil
	end

	return set
end

return M
