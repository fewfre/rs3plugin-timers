---@meta
-- Local additions to the vendored stubs in types/rs3 and types/prettyui (which
-- stay unmodified). Each entry is documented upstream but missing from the
-- vendored copy; drop it once the vendored stubs catch up.

------------------------------------------------------------------ RS3 API ----

audio.SoundPlaybackParams = {}

--- Creates a playback-parameters object with default values.
---
--- [Docs](https://developer.runescape.com/rs/audio/index.html)
---@return audio.SoundPlaybackParams
function audio.SoundPlaybackParams.new() end

---@class PluginAPI
---@field RemoteID? integer Undocumented (UberMouse/rsplugins notes): negative for a plugin loaded from dev_plugins, the mod.io id when published.

----------------------------------------------- PrettyUI (newer than 1.2.0) ----
-- https://prettyui.j3.gg/#component-ids and #panel-api

---@class prettyui.FlowOptions
---@field categoryID? "auto" Managed ID allocation for this root's component tree.

---@class prettyui.PanelOptions
---@field onPositionChange? fun(panel: prettyui.Panel, x: number, y: number, poppedOut: boolean)
---@field respectInterfaceLock? boolean

---@class prettyui.WindowOptions
---@field categoryID? "auto"
---@field onPositionChange? fun(window: prettyui.Window, x: number, y: number)

---@class prettyui.SimpleViewOptions
---@field categoryID? "auto"

---@class prettyui.Sprite
---@field root ui.Sprite Its sprite (1.3.0 source).

---@class prettyui.Panel
---@field root ui.Layer Outer layer of the docked surface.
---@field width number Current width, frame included (1.3.0 source; updated by SetSize).
---@field height? number Current height, frame included (1.3.0 source; updated by SetSize).
---@field dock? prettyui.PanelSurface Internal (1.3.0 source): the docked surface.
---@field dockBounds? { Clamp: fun(self) } Internal (1.3.0 src/core/drag_bounds.lua): keeps the panel on screen; Clamp() after moving root.
---@field dragState? table Internal (1.3.0 source): set while an Alt-drag is moving the panel.
---@field dockDragLayer? ui.Layer Internal (1.3.0 source): over the panel, taking the mouse only while Alt is held (its Alt-drag).
---@field backgroundAlpha? number Internal (1.3.0 source): the background alpha asked for, 0 to 1.
---@field transparencyScale? number Internal (1.3.0 source): 1 unless it follows the game's transparency.
---@field dockResize? prettyui.ResizeController Internal (1.3.0 source): present when `resizable`.
---@field overlayResize? prettyui.ResizeController Internal (1.3.0 source): the popped-out surface's, when it has one.
---@field minHeight? number Internal (1.3.0 source): SetSize clamps the height to these.
---@field maxHeight? number

--- Internal (1.3.0 src/panel.lua createSurface): a panel surface. `container` is the
--- content container inside the frame; the scroll area fills it, unless moved.
---@class prettyui.PanelSurface
---@field container? ui.Layer
---@field background? ui.Sprite The tiled background; its alpha is backgroundAlpha * transparencyScale.
---@field scroll? prettyui.PanelScroll

--- Internal (1.3.0 src/core/scroll.lua): a panel surface's scroll controller.
---@class prettyui.PanelScroll
---@field scrollY? number How far the content is scrolled.
---@field scrollbarVisible? boolean Shown when scrollable and the content is taller than the view.
---@field _onScrollWheel? fun(component: ui.Component, delta: number): boolean Scrolls; PrettyUI's own parts forward wheel turns to it.
---@field root? ui.Layer
local PanelScroll = {}

---@param width number
---@param height number
---@param widthAnchor? number
---@param heightAnchor? number
function PanelScroll:SetSize(width, height, widthAnchor, heightAnchor) end

---@param contentHeight number
function PanelScroll:SetContentHeight(contentHeight) end

---@class prettyui.TooltipModule
local TooltipModule = {}

--- Internal (1.3.0 src/tooltip.lua): tooltips attached with `collection` as their
--- parent are built in `parent` and placed at `position(target)`.
---@param collection ui.Component
---@param parent ui.Component
---@param position fun(target: ui.Component): number, number
function TooltipModule.registerContext(collection, parent, position) end

---@param collection ui.Component
function TooltipModule.unregisterContext(collection) end

--- Internal (1.3.0 src/core/resize.lua): a panel's resize handles and their refresh.
---@class prettyui.ResizeController
---@field handles table<string, ui.Layer> By edge: n, s, e, w, and nw_v / nw_h / ... for corner arms.
---@field dragState? { edge: string, captureExpanded: boolean }
---@field _Refresh fun(self: prettyui.ResizeController, raise: boolean) Places the handles; per tick and after changes.
---@field Refresh fun(self: prettyui.ResizeController)
---@field minHeight? number A drag keeps the height within these (copied from the panel's options).
---@field maxHeight? number

---@class prettyui.SpriteButton
---@field root ui.Sprite The button's native sprite (1.3.0 source); SetPos moves it.

---@class prettyui.Window
---@field titleDrag? ui.Layer Internal (1.3.0 source): the title bar's drag layer, which covers the screen while dragging.

---@class prettyui.FancyButtonModule
local FancyButtonModule = {}

--- Width and height a FancyButton with this label takes (1.3.0 source).
---@param text string
---@param options? { width?: number }
---@return number width
---@return number height
function FancyButtonModule.getSize(text, options) end

---@class prettyui.CheckboxButton
local CheckboxButton = {}

--- Selects or clears one checkbox. `notify = false` skips onChange (1.3.0 source).
---@param value any
---@param selected boolean
---@param notify? boolean
function CheckboxButton:SetSelected(value, selected, notify) end

---@class prettyui.RadioButton
local RadioButton = {}

--- Selects a choice (nil clears it). `notify = false` skips onChange (1.3.0 source).
---@param value any
---@param notify? boolean
---@return boolean
function RadioButton:SetSelectedValue(value, notify) end

--- Constructs a native component with PrettyUI's inherited ID policy and fresh
--- ID checks. Prefer this over raw `ui.X.new` beneath PrettyUI hosts.
---@generic T
---@param nativeType T A native component class such as `ui.Layer`.
---@param parent ui.Component
---@param options? { categoryID?: "auto" }
---@return any
function prettyui.NewComponent(nativeType, parent, options) end
