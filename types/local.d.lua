---@meta
-- Local additions to the vendored stubs in types/rs3 and types/prettyui (which
-- stay unmodified): API missing from them, and PrettyUI internals this plugin
-- uses (each marked Internal). Drop an entry once the vendored stubs have it.

------------------------------------------------------------------ RS3 API ----

audio.SoundPlaybackParams = {}

--- Creates a playback-parameters object with default values.
---
--- [Docs](https://developer.runescape.com/rs/audio/index.html)
---@return audio.SoundPlaybackParams
function audio.SoundPlaybackParams.new() end

---@class PluginAPI
---@field RemoteID? integer Undocumented (UberMouse/rsplugins notes): negative for a plugin loaded from dev_plugins, the mod.io id when published.

------------------------------------------------------------ PrettyUI ----
-- Missing from (or mistyped in) PrettyUI's official LuaLS definitions, which
-- types/prettyui vendors. Where they disagree with what was found in the source
-- or the client, what was found wins (noted per entry). "1.3.x" means 1.3.0 to
-- 1.3.3 (the client's, Nov 2026); each internal was also checked in 1.4.0.

---@alias PrettyUI.ContentHost PrettyUI.Window|PrettyUI.SimpleView|PrettyUI.Panel Anything with the Add... methods.

---@class PrettyUI.FlowOptions
---@field categoryID? "auto" Managed ID allocation for this root's component tree.

---@class PrettyUI.WindowOptions
---@field categoryID? "auto"

---@class PrettyUI.BuffBarOptions
---@field categoryID? "auto" The entry's component IDs (source: 1.3.x and 1.4.0 buff_bar.lua, Components.policyOf).

---@class PrettyUI.Sprite
---@field root ui.Sprite Its sprite (source).

---@class PrettyUI.SpriteButton
---@field root ui.Sprite The button's native sprite (source); SetPos moves it.
---@field tooltip? PrettyUI.Tooltip Internal: its tooltip (Tooltip.bind); Hide() takes it down, as a mouse-leave would.

---@class PrettyUI.TextField
---@field root? ui.InputField Its native input field (source); `root.text` styles the text.

---@class PrettyUI.RadioButton
---@field root? ui.Layer Its layer (source); hiding it hides the choices.

---@class PrettyUI.Window
---@field titleDrag? ui.Layer Internal: the title bar's drag layer, which covers the screen while dragging.

---@class PrettyUI.Panel
---@field width number Current width, frame included (source; updated by SetSize).
---@field height? number Current height, frame included (source; updated by SetSize).
---@field dock? PrettyUI.PanelSurface Internal: the docked surface.
---@field dockBounds? { Clamp: fun(self) } Internal (src/core/drag_bounds.lua): keeps the panel on screen; Clamp() after moving root.
---@field dragState? table Internal: set while an Alt-drag is moving the panel.
---@field dockDragLayer? ui.Layer Internal: over the panel, taking the mouse only while Alt is held (its Alt-drag).
---@field backgroundAlpha? number Internal: the background alpha asked for, 0 to 1.
---@field transparencyScale? number Internal: 1 unless it follows the game's transparency.
---@field dockResize? PrettyUI.ResizeController Internal: present when `resizable`.
---@field overlayResize? PrettyUI.ResizeController Internal: the popped-out surface's, when it has one.
---@field minHeight? number Internal: SetSize clamps the height to these.
---@field maxHeight? number

--- Internal (src/panel.lua createSurface in 1.3.x, src/core/panel_surface.lua in
--- 1.4.0): a panel surface. `container` is the content container inside the frame;
--- the scroll area fills it, unless moved.
---@class PrettyUI.PanelSurface
---@field container? ui.Layer
---@field background? ui.Sprite The tiled background; its alpha is backgroundAlpha * transparencyScale.
---@field scroll? PrettyUI.PanelScroll

--- Internal (src/core/scroll.lua): a panel surface's scroll controller.
---@class PrettyUI.PanelScroll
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

--- Internal (src/core/resize.lua): a panel's resize handles and their refresh.
---@class PrettyUI.ResizeController
---@field handles table<string, ui.Layer> By edge: n, s, e, w, and nw_v / nw_h / ... for corner arms.
---@field dragState? { edge: string, captureExpanded: boolean }
---@field _Refresh fun(self: PrettyUI.ResizeController, raise: boolean) Places the handles; per tick and after changes.
---@field Refresh fun(self: PrettyUI.ResizeController)
---@field minHeight? number A drag keeps the height within these (copied from the panel's options).
---@field maxHeight? number

--- Internal: width and height a FancyButton with this label takes (source).
---@param text string
---@param options? { width?: number }
---@return number width
---@return number height
function prettyui.FancyButton.getSize(text, options) end

--- Constructs a native component with PrettyUI's inherited ID policy and fresh
--- ID checks. Prefer this over raw `ui.X.new` beneath PrettyUI hosts. (The
--- definitions give it as an empty class, with no signature; documented and in the
--- source.)
---@generic T
---@param nativeType T A native component class such as `ui.Layer`.
---@param parent ui.Component
---@param options? { categoryID?: "auto" }
---@return any
function prettyui.NewComponent(nativeType, parent, options) end

--- Shows a tooltip over `target` on hover. `hoverHandlers` (in the 1.3.x source,
--- not the definitions) replaces that: `onMouseOver` instead of Show, and
--- `onMouseLeave` instead of Hide; with an `onMouseLeave`, Hide only hides it,
--- keeping it built for the next hover. Both run as PrettyUI.
---@param target ui.Component
---@param parent any
---@param value string|PrettyUI.TooltipOptions|nil
---@param hoverHandlers? { onMouseOver?: fun(tip: PrettyUI.Tooltip), onMouseLeave?: fun(tip: PrettyUI.Tooltip), followCursor?: boolean }
---@return PrettyUI.Tooltip|nil
function prettyui.Tooltip.attach(target, parent, value, hoverHandlers) end
