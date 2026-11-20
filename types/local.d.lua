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
---@field hideCloseButton? boolean

---@class prettyui.SimpleViewOptions
---@field categoryID? "auto"

---@class prettyui.Panel
---@field root ui.Layer Outer layer of the docked surface.
---@field contentWidth number Width inside the frame (1.3.0 source).
---@field width number Current width, frame included (1.3.0 source; updated by SetSize).
---@field dock? { scroll?: { scrollY?: number } } Internal (1.3.0 source): the docked surface; read only for its scroll offset.
---@field dockResize? prettyui.ResizeController Internal (1.3.0 source): present when `resizable`.

--- Internal (1.3.0 src/core/resize.lua): a panel's resize handles and their refresh.
---@class prettyui.ResizeController
---@field handles table<string, ui.Layer> By edge: n, s, e, w, and nw_v / nw_h / ... for corner arms.
---@field root ui.Layer The resized component.
---@field dragState? { edge: string, captureExpanded: boolean }
---@field _Refresh fun(self: prettyui.ResizeController, raise: boolean) Places the handles; per tick and after changes.
---@field Refresh fun(self: prettyui.ResizeController)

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

--- Constructs a native component with PrettyUI's inherited ID policy and fresh
--- ID checks. Prefer this over raw `ui.X.new` beneath PrettyUI hosts.
---@generic T
---@param nativeType T A native component class such as `ui.Layer`.
---@param parent ui.Component
---@param options? { categoryID?: "auto" }
---@return any
function prettyui.NewComponent(nativeType, parent, options) end
