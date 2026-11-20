-- The mock swaps the typed client API for loose tables, so these checks only add noise here.
---@diagnostic disable: need-check-nil, lowercase-global, redundant-parameter
-- Headless smoke test: runs main.lua against a mock of the RS3 plugin API and
-- PrettyUI 1.3.0. From the plugin root:  lua spec/ui_smoke.lua
--
-- The mock models client behaviour found in the beta client, so regressions show
-- up here first: callbacks PrettyUI fires run as the PrettyUI plugin (no
-- `prettyui`, PersistentDB writes fail); SpriteButtons need a content-container
-- parent; PrettyUI's shared panel Logic subscription is lost if dropped and
-- re-added in one tick; resize handles are all re-shown on every refresh. It is a
-- mock: sizes and layout are approximations, and nothing here replaces a look in
-- the client.
local played, logic, layerSub, writes = {}, nil, nil, 0
local objs = {} -- live PrettyUI objects needing Destroy
local function comp(parent)
  local c = { hidden=false, content="", kids={}, width=0, height=0 }
  if parent and parent.kids then parent.kids[#parent.kids+1]=c end
  function c:SetPos(x,y) self.x, self.y = x, y end
  function c:SetSize(w,h) self.width, self.height = w, h end
  function c:AlignTo() end
  function c:MoveToFront() FRONT = (FRONT or 0) + 1; self.front = FRONT end
  function c:Subscribe(hook, idOrFn, fn) self.hooks = self.hooks or {}; self.hooks[hook] = fn or idOrFn end
  function c:Destroy() if self.dead then return end self.dead=true for _,k in ipairs(self.kids) do k:Destroy() end end
  return c
end
local LAYER = { kids = {}, width = 1600, height = 900 }
LAYER_GONE = false -- true: no plugin layer (e.g. a loading screen)
DEAD = {} -- interface ids the client has unloaded
ui = { Interfaces = { GetComponent = function() if not LAYER_GONE then return LAYER end end,
    GetInterface = function(_, id) if not DEAD[id] then return {} end end },
  Layer={new=comp}, Rectangle={new=comp}, Text={new=comp},
  AlignMode={BOTTOMRIGHT=2, CENTRE=1}, Hook={ONCLICK=7, ONMOUSEOVER=8, ONMOUSELEAVE=9}, InputFieldFilterMode={NUMERIC=3} }
id = { Component={TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP=1}, Font={MUSEO_SANS_15PT_REGULAR=1, CINZEL_13PT_BOLD=2}, Sound={ARCH_INFO_POPUP=99},
  Sprite={RS3_ICON_DIRECTION_UP_32PX_2=501, RS3_ICON_DIRECTION_DOWN_32PX_2=502} }
config = { Font = { MUSEO_SANS_15PT_REGULAR = { GetStringWidth = function(_, s) return #s * 7 end } },
  Cursor = { TOPLEVEL_V2_SCALE_HORZ = { id = 555 } } }
INSTANCES = {}
local function playingNames() local n = {} for _, i in ipairs(INSTANCES) do if i.playing then n[#n+1] = i.name end end return table.concat(n, ",") end
ALT = false
Keyboard = { IsAvailable=function() return true end, IsBlocked=function() return false end, IsAltDown=function() return ALT end }
local db = {}
-- the game clock: epoch minutes
var = { VarPlayer = { CLOCK_TIME_DATE_MINUTES = { value = 29000000 } } }
local function setMinute(m) var.VarPlayer.CLOCK_TIME_DATE_MINUTES.value = m end
-- In the client, callbacks PrettyUI fires run as the PrettyUI plugin: our globals
-- (prettyui) are missing and PersistentDB writes fail. asPrettyUI models that.
local inPrettyUI = false
-- The client's store keeps numbers as 32-bit floats (34.86 reads back as
-- 34.86000061035156): stored copies are rounded the same way.
LIVE = {} -- what the plugin last passed in (its live tables), for checks between saves
local function float32(v)
  if math.type(v) == "float" or math.type(v) == "integer" then return (string.unpack("f", string.pack("f", v))) end
  if type(v) ~= "table" then return v end
  local out = {}; for k, x in pairs(v) do out[k] = float32(x) end; return out
end
PersistentDB = { GetStructuredData=function(_,k) return db[k] end,
  SetStructuredData=function(_,k,v)
    if inPrettyUI then error("Unable to set persistent DB value - missing local plugin information") end
    writes=writes+1 db[k]=float32(v); LIVE[k]=v end }
local function asPrettyUI(fn)
  if not fn then return nil end
  return function(...)
    local saved = prettyui
    inPrettyUI, prettyui = true, nil
    local res = table.pack(pcall(fn, ...))
    inPrettyUI, prettyui = false, saved
    if not res[1] then error(res[2], 0) end
    return table.unpack(res, 2, res.n)
  end
end
-- Chat as seen in the client: Chat.AddMessage queues the line; the next logic
-- update delivers it to ChatMessage subscribers with a Unix-seconds timestamp, and
-- whatever text they leave is what the chat box shows (CHATLOG).
CHAT_OK, CHAT_TS, CHATLOG = false, nil, {}
local chatQueue, chatSubs = {}, {}
PluginPermissions = { chatAccess = { name = "chatAccess" } }
Chat = { AddMessage = function(m) chatQueue[#chatQueue + 1] = m end }
local function deliverChat()
  local q = chatQueue; chatQueue = {}
  for _, m in ipairs(q) do
    local ev = { chatMessage = m, timestamp = CHAT_TS, chatType = 33 }
    for _, f in pairs(chatSubs) do f(ev) end
    CHATLOG[#CHATLOG + 1] = ev.chatMessage
  end
end
Event = { Logic = { Subscribe=function(_, f) logic=function(...) TICK = TICK + 1; deliverChat(); return f(...) end end, Unsubscribe=function() logic=nil end },
  ContentLayerReady = { Subscribe=function(_, f) layerSub=f end, Unsubscribe=function() layerSub=nil end },
  ChatMessage = { Subscribe=function(name, f) chatSubs[name]=f end, Unsubscribe=function(name) chatSubs[name]=nil end },
  OptionalPermissionChanged = { Subscribe=function() end, Unsubscribe=function() end } }
Plugin = { resources = { bell = { name="bell" }, alarm2 = { name="alarm2" } },
  HasPermission = function(p) return p == PluginPermissions.chatAccess and CHAT_OK end }
audio = { AudioBus={SFX=0}, SoundPlaybackParams={ new=function() return {} end }, Play=function(r) played[#played+1]=r.name
  local inst = { name = r.name, playing = true }
  function inst:Stop() self.playing = false end
  INSTANCES[#INSTANCES+1] = inst
  return inst end }

TICK = 0
local livePanels, droppedAt = 0, nil
SUBSCRIPTION_LOST = false
local function panelCreated()
  if livePanels == 0 and droppedAt == TICK then SUBSCRIPTION_LOST = true end
  livePanels = livePanels + 1
end
local function panelDestroyed()
  livePanels = livePanels - 1
  if livePanels == 0 then droppedAt = TICK end
end
local function track(o) objs[o] = true; local d = o.Destroy; o.Destroy = function(self) objs[self]=nil; if d then d(self) end end; return o end
local buttons = {}
TIPS = {}
local function host(root)
  local h = { root = root, content = comp(root), added = {} }
  h.content.isContent = true -- a PrettyUI content container
  h.content.width = (root.width or 300) - 12
  function h:AddText(v) local t = comp(self.content); t.content = type(v)=="table" and v.text or v; self.added[#self.added+1]=t; return t end
  h.AddTitle = h.AddText
  function h:AddTextField(o) local f = { text = o.text or "", o = { onChange = asPrettyUI(o.onChange), placeholder = o.placeholder, tooltip = o.tooltip, width = o.width } }; function f:GetText() return self.text end; self.added[#self.added+1]=f; return f end
  function h:AddCheckboxButton(choices, o) local g = { sel = {}, o = o or {}, choices = choices }
    g.onChange = asPrettyUI(g.o.onChange)
    for _, c in ipairs(choices) do g.sel[c.value] = c.selected == true end
    function g:IsSelected(v) return self.sel[v] end
    function g:SetSelected(v, s) self.sel[v] = s end
    function g:click(v) self.sel[v] = not self.sel[v]; if self.onChange then self.onChange(self, {}, v, self.sel[v]) end end
    self.added[#self.added+1]=g; return g end
  function h:AddComboBox(o) local c = { id = o.selectedID, o = o }
    function c:GetSelectedID() return self.id end
    local onChange = asPrettyUI(o.onChange)
    function c:pick(i) self.id = i; onChange(self, i, "x") end
    self.added[#self.added+1]=c; return c end
  function h:AddFancyButton(label, fn, o) local b = { label = label, fn = asPrettyUI(fn), o = o or {} }; function b:SetDisabled(d) self.disabled = d end; self.added[#self.added+1]=b; return b end
  h.AddSimpleButton = h.AddFancyButton
  function h:SetContentHeight(v) self.contentHeight = v end
  function h:Destroy() root:Destroy() end
  function h:find(label) for _, a in ipairs(self.added) do if a.label == label then return a end end end
  return h
end
prettyui = {
  NewComponent = function(kind, parent) return kind.new(parent) end,
  Text = { new = function(p, o) local t = comp(p); t.content = o.text; return t end },
  Tooltip = { attach = function(_, _, v) local t = track({ text = v }); function t:SetText(x) self.text = x end; TIPS[#TIPS+1] = t; return t end },
  SpriteButton = { new = function(p, sprite, action, o)
    -- its tooltip builds a container in p, which PrettyUI only allows in content
    -- (the plugin layer itself is fine: a static parent)
    assert(p.isContent or p == LAYER, "SpriteButton " .. sprite .. " parent is not a content container")
    local b = track({ sprite = sprite, action = asPrettyUI(action), disabled = false, tooltip = o.tooltip, comp = comp(p) })
    b.root = b.comp
    function b:SetSprite(s) self.sprite = s end
    function b:SetTooltip(t) self.tooltip = t end
    function b:SetDisabled(d) self.disabled = d end
    local d = b.Destroy; b.Destroy = function(self) self.comp:Destroy(); d(self) end
    buttons[#buttons+1] = b
    return b end },
  Panel = { new = function(parent, o) local root = comp(parent); root.width = o.width
    root.x, root.y = o.x, o.y
    root.height = o.height
    local p = track(host(root))
    panelCreated()
    local baseDestroy = p.Destroy
    p.Destroy = function(self) panelDestroyed(); baseDestroy(self) end
    -- the overlay (it sets contentHeight), or a row's action menu
    if o.contentHeight then PANEL = p else MENU = p end
    if o.resizable then
      -- like PrettyUI's Resize: twelve handles; a refresh resets a handle's
      -- clickthrough and cursor only when it enables or disables it
      local handles = {}
      for _, k in ipairs({ "n", "s", "e", "w", "nw_v", "nw_h", "ne_v", "ne_h", "sw_v", "sw_h", "se_v", "se_h" }) do
        local h = comp(LAYER)
        h.cursorConfig = {}
        h.opConfig = { ClearOpCursors = function() end, SetOpCursor = function(self, _, cid) self.cursor = cid end }
        h.edgeCursor = (k == "e" or k == "w") and "horizontal" or (k == "n" or k == "s") and "vertical" or "diagonal"
        handles[k] = h
      end
      p.dockResize = { handles = handles, root = root, off = false }
      function p.dockResize:_Refresh()
        for _, h in pairs(self.handles) do
          local enabled = not self.off
          if h.enabled ~= enabled then
            h.enabled = enabled; h.clickthrough = not enabled
            h.cursorConfig.mouseOverCursor = enabled and h.edgeCursor or -1
          end
        end
      end
      function p.dockResize:Refresh() self:_Refresh(true) end
    end
    p.width = o.width
    -- like PrettyUI's: resize handles call it; it updates width and contentWidth
    function p:SetSize(w, h) self.width = w; self.contentWidth = w - 8; root.width = w end
    p.opts = {}; for k, v in pairs(o) do p.opts[k] = v end
    p.opts.onPositionChange = asPrettyUI(o.onPositionChange)
    p.SetContentHeight = nil -- real 1.3.0 Panel has none (only its content owners)
    p.contentWidth = o.width - 8
    return p end },
  Window = { new = function(parent, o) local root = comp(parent); root.width = o.width
    local w = track(host(root)); w.opts = o
    function w:Show() end
    function w:Close() if o.onClose then o.onClose(self) end self:Destroy() end
    w.contentHeight = 380 -- what PrettyUI's flow layout would report for the form
    function w:SetSize(width, height) self.fitted = { width, height } end
    if o.title and o.title:find("FINISHED") then POPUP = w else WINDOW = w end
    w.opts = {}; for k, v in pairs(o) do w.opts[k] = v end
    w.opts.onPositionChange = asPrettyUI(o.onPositionChange)
    return w end },
  SimpleView = { new = function(parent, o) local v = track(host(comp(parent))); VIEW = v; return v end },
  Confirm = { new = function(parent, o) local d = track({ o = {} })
    -- like PrettyUI: the dialog closes after a callback unless it returns false
    for _, k in ipairs({ "onConfirm", "onCancel" }) do
      local cb = asPrettyUI(o[k])
      d.o[k] = function() local r = cb and cb() if r ~= false then d:Destroy() end return r end
    end
    d.o.body = o.body
    CONFIRM = d; return d end },
  -- PrettyUI 1.3.0's formula, with Cinzel at 9 px a character
  FancyButton = { getSize = function(text)
    return math.max(75, 50 + math.ceil((#text * 9 + 24) / 25) * 25), 27 end },
}
local function btn(sprite, n) local k = 0
  for _, b in ipairs(buttons) do if objs[b] and b.sprite == sprite then k = k + 1; if k == (n or 1) then return b end end end end
local function rowsShown() local n = 0 for _, b in ipairs(buttons) do if objs[b] and b.sprite == "MENU" then n = n + 1 end end return n end
local function fieldsOf(w) local f = {} for _, a in ipairs(w.added) do if a.GetText then f[#f+1] = a end end return f end
local function ticks(n) for _ = 1, n do logic() end end
local function popupShows(text)
  if not POPUP or not objs[POPUP] then return false end
  for _, k in ipairs(POPUP.content.kids) do if k.content == text then return true end end
  return false
end

-- start with one stored timer (blank name, 90 min, half done) and a saved overlay spot
db["persistent-timers"] = { { name = "", length = 5400, remaining = 2700, sound = "alarm2" } }
db["persistent-timers-overlay"] = { x = 500, y = 200, visible = true }
dofile("main.lua")
assert(PANEL and PANEL.opts.x == 500 and PANEL.opts.y == 200, "overlay restored at saved position")
assert(rowsShown() == 1, "one row")
-- bottom inset matches the sides: header 28 + one row 28 + PAD 6, plus the 4 px frame top and bottom
assert(PANEL.opts.height == 26 + 28 + 4 + 8, "panel height: " .. PANEL.opts.height)
-- only horizontal resizing shows: top/bottom handles take no clicks (no cursor), the
-- corner arms on the sides get the horizontal cursor, the side edges keep theirs
local rz = PANEL.dockResize
local function checkHandles(when)
  for k, h in pairs(rz.handles) do
    if k == "e" or k == "w" then assert(not h.clickthrough and h.cursorConfig.mouseOverCursor == "horizontal", k .. " untouched " .. when)
    elseif k:sub(-2) == "_v" then assert(not h.clickthrough and h.cursorConfig.mouseOverCursor == 555, k .. " horizontal cursor " .. when)
    else assert(h.clickthrough, k .. " takes no clicks " .. when) end
  end
end
checkHandles("after build")
-- nothing is rewritten on later refreshes (PrettyUI's own per-tick refresh)
rz.handles.n.clickthrough = false
rz:_Refresh(false)
assert(rz.handles.n.clickthrough == false, "no per-tick writes")
rz.handles.n.clickthrough = true
-- after PrettyUI disables and re-enables the handles (it resets them), re-applied
rz.off = true; rz:_Refresh(false); rz.off = false; rz:_Refresh(false)
checkHandles("after re-enable")
-- overlay tooltips sit above what they label, so a row's name and time stay visible
local more = btn("MENU")
assert(type(more.tooltip) == "table" and more.tooltip.placement == "above" and more.tooltip.text == "More actions", "row tooltip above")
-- a row has just pause and the menu button; restart / edit / delete live in the menu
for _, sprite in ipairs({ "REFRESH", "PENCIL", "CROSS" }) do assert(not btn(sprite), sprite .. " not on the row") end
-- each row has a thin outline (a non-filled rectangle)
local outlines = 0
for _, k in ipairs(PANEL.content.kids) do for _, r in ipairs(k.kids) do if r.fill == false and r.outlineThickness == 1 then outlines = outlines + 1 end end end
assert(outlines == 1, "one outlined row: " .. outlines)
-- a click anywhere else on the overlay closes the action menu
local catcher = PANEL.content.kids[1]
assert(catcher.hooks and catcher.hooks[ui.Hook.ONCLICK] and catcher.clickthrough == false, "click catcher sits behind everything")
local titleText; for _, k in ipairs(PANEL.content.kids) do if k.content == "TIMERS" then titleText = k end end
assert(titleText.hooks and titleText.hooks[ui.Hook.ONCLICK], "clicking the title closes the menu too")
btn("MENU").action(); logic()
assert(objs[MENU], "menu open")
catcher.hooks[ui.Hook.ONCLICK](catcher, 10, 10); logic()
assert(not objs[MENU], "clicking the overlay closes the menu")
local hint; for _, t in ipairs(TIPS) do if type(t.text) == "table" and t.text.text:find("Hold Alt and drag to move") and t.text.text:find("resize") then hint = t end end
assert(hint and hint.text.placement == "above", "move hint above the title")

-- add a timer via +: 0h 1m, name with markup, notify, Reception Bell
-- clicks run as PrettyUI, so their effects land on our next tick
btn("PLUS").action(); logic()
-- wide enough for "Add timer" (175) + gap (8) + "Cancel" (150) + sides (44)
-- plus the scrollbar (18): the form is taller than the window
-- no scrollbar now: the window fits its content
assert(WINDOW.opts.width == 377 and WINDOW.opts.x == -189, "add window fits both buttons: " .. WINDOW.opts.width)
assert(WINDOW.fitted and WINDOW.fitted[2] == 380 + 32 + 8, "window height fitted to the form: " .. tostring(WINDOW.fitted and WINDOW.fitted[2]))
assert(WINDOW.root.y == -(380 + 40) // 2, "and centred again")
local f = fieldsOf(WINDOW)
-- hours fill the left half, minutes the right: (377 - 44 sides - 8 gap) // 2 = 162 per half,
-- each a 64 px label + 8 px gap + field
assert(f[2].o.width == 162 - 64 - 8 and f[3].o.width == 162 - 64 - 8, "equal halves: " .. f[2].o.width)
assert(f[2].text == "" and f[3].text == "" and f[2].o.placeholder == "0" and f[3].o.placeholder == "0", "new timer: 0h 0m as placeholders, nothing to delete")
local popupChoice; for _, a in ipairs(WINDOW.added) do if a.IsSelected then popupChoice = a end end
assert(popupChoice.choices[1].tooltip:find("Drag the popup by its title bar"), "popup checkbox says the popup can be moved")
f[1].text = "Herb<br> run"; f[2].text = "0"; f[3].text = "1"
for _, a in ipairs(WINDOW.added) do if a.IsSelected then a:click("notify"); a:click("pulse") end end
local combo; for _, a in ipairs(WINDOW.added) do if a.GetSelectedID then combo = a end end
combo:pick(2); logic()
assert(playingNames() == "alarm2", "first preview plays")
combo:pick(3); logic()
assert(playingNames() == "bell", "picking another stops the previous preview: " .. playingNames())
assert(played[#played] == "bell", "sound preview on pick")
WINDOW:find("Add timer").fn()
assert(#db["persistent-timers"] == 1, "nothing saved inside the click itself")
logic()
assert(#db["persistent-timers"] == 2 and db["persistent-timers"][2].name == "Herb run", "added, name cleaned")
assert(rowsShown() == 2, "row added on the same tick")

assert(playingNames() == "", "closing the editor stops the preview: " .. playingNames())
for _, i in ipairs(INSTANCES) do i.playing = false end -- alarms play out

-- validation: zero duration keeps the window open with Alt1's message
btn("PLUS").action(); logic()
f = fieldsOf(WINDOW); f[2].text = "0"; f[3].text = "0"
WINDOW:find("Add timer").fn(); logic()
local err; for _, a in ipairs(WINDOW.added) do if type(a.content)=="string" and a.content:find("greater than 0") then err = a end end
assert(err and #db["persistent-timers"] == 2, "zero duration rejected")
WINDOW:find("Cancel").fn(); logic()
assert(objs[WINDOW] == nil, "cancel closes")

-- run 60 s: Herb run finishes -> bell + popup without its own jingle
local before = #played
ticks(60 * 50 + 30)
assert(played[#played] == "bell" and #played == before + 1, "alarm on finish")
assert(popupShows("Herb run") and objs[POPUP], "finish popup shows the name")
assert(POPUP.opts.x == (1600 - 300) // 2 and POPUP.opts.y == 20, "default spot: top centre")
assert(POPUP.opts.respectInterfaceLock == false and POPUP.opts.title == "TIMER FINISHED", "a Window: drags by its title, no Alt")
-- the pointer over it (as when dragging) keeps it up; it closes 5 s after it leaves
POPUP.root.hooks[ui.Hook.ONMOUSEOVER](); ticks(20 * 50)
assert(objs[POPUP], "kept while the pointer is over it")
POPUP.opts.onPositionChange(POPUP, 50, 60); logic()
assert(db["persistent-timers-overlay"].popupX == 50 and db["persistent-timers-overlay"].popupY == 60, "dragged spot saved")
POPUP.root.hooks[ui.Hook.ONMOUSELEAVE](); ticks(5 * 50 - 2)
assert(objs[POPUP], "still up just before 5 s")
ticks(3)
assert(not objs[POPUP], "closed after 5 s")
-- no Alt-held arrows any more
ALT = true; logic()
assert(not btn("ARROW_UP") and not btn("ARROW_DOWN"), "no reorder arrows on the overlay")
ALT = false

-- the action menu has Up and Down on one line, with the ends disabled
btn("MENU", 2).action(); logic()
local upItem, downItem = MENU:find(501), MENU:find(502) -- arrow icons
assert(upItem.o.tooltip == "Move up" and downItem.o.tooltip == "Move down", "arrows explained")
assert(upItem and downItem and downItem.o.inline and not upItem.o.inline, "Up and Down share a line")
assert(not upItem.disabled and downItem.disabled, "the last timer can't move down")
assert(MENU.opts.height == 2 * 4 + 2 * 6 + 4 * 24 + 3 * 4, "four lines tall: " .. MENU.opts.height)
upItem.fn(); logic()
assert(db["persistent-timers"][1].name == "Herb run", "moved up")
assert(objs[MENU] and MENU:find(501).disabled and not MENU:find(502).disabled, "menu reopens under the moved timer")
assert(MENU.opts.y == 200 + 4 + 30 + 20 + 2, "now under row 1: " .. MENU.opts.y)
MENU:find(502).fn(); logic()
assert(db["persistent-timers"][2].name == "Herb run", "moved back down")
catcherClose = PANEL.content.kids[1]; catcherClose.hooks[ui.Hook.ONCLICK](); logic()
assert(not objs[MENU], "closed")

-- Herb run was added with "Pulse when finished": its bar swings between two ambers
local doneFill
for _, k in ipairs(PANEL.content.kids) do if k.kids and k.kids[5] and k.kids[5].content == "DONE" then doneFill = k.kids[2] end end
local seen = {}
for _ = 1, 100 do logic(); seen[doneFill.rgba] = true end
local n = 0; for c in pairs(seen) do n = n + 1; assert(c >= 0x7A5A14CC and c <= 0xD9A030CC, string.format("colour in range: %08X", c)) end
assert(n > 10, "it changes smoothly over 2 s: " .. n .. " shades")
assert(db["persistent-timers"][2].pulse == true and db["persistent-timers"][1].pulse == false, "pulse is per timer")

-- a finished row's main button restarts
local restartBtn = btn("REFRESH")
assert(restartBtn and restartBtn.tooltip == "Restart", "finished row shows restart")
restartBtn.action(); logic()
assert(db["persistent-timers"][2].remaining > 59.9 and not btn("REFRESH"), "restarted (then one tick ran); back to pause")
ticks(60 * 50 + 30) -- let it finish again for the steps below
assert(btn("REFRESH"), "done again")

-- pause the first timer: sprite flips to PLAY
btn("PAUSE").action(); logic()
assert(db["persistent-timers"][1].paused == true)
assert(btn("PLAY") and btn("PLAY").tooltip == "Resume", "play sprite shown when paused")

-- the action menu opens under row 2's menu button, right edges aligned
btn("MENU", 2).action(); logic()
assert(MENU and objs[MENU], "menu open")
assert(MENU.opts.x == 500 + 4 + 264 + 20 - 110 and MENU.opts.y == 200 + 4 + 62 + 20 + 2, "menu placed under its button: " .. MENU.opts.x .. "," .. MENU.opts.y)
btn("MENU", 2).action(); logic()
assert(not objs[MENU], "menu button again closes it")
btn("MENU", 2).action(); logic()
local firstMenu = MENU
btn("MENU", 1).action(); logic()
assert(not objs[firstMenu] and objs[MENU], "another row's menu replaces it")
btn("PLAY").action(); logic() -- row 1 is paused here
assert(not objs[MENU], "other overlay buttons close the menu")
btn("PAUSE").action(); logic() -- pause it again for the steps below

-- edit the finished timer from its menu, then delete it while the editor is open
btn("MENU", 2).action(); logic()
MENU:find("Edit").fn(); logic()
assert(not objs[MENU] and WINDOW and objs[WINDOW], "edit from the menu opens the editor and closes the menu")
local editWin = WINDOW
btn("MENU", 2).action(); logic()
MENU:find("Delete").fn(); logic()
assert(CONFIRM.o.body == 'Delete "Herb run"?')
CONFIRM.o.onConfirm(); logic()
assert(#db["persistent-timers"] == 1, "deleted")
assert(objs[editWin] == nil, "editor closed when its timer is deleted")
logic()
assert(rowsShown() == 1)

-- edit keeps elapsed time when lengthening (45 of 90 min elapsed -> 2h leaves 75 min)
local elapsedBefore = db["persistent-timers"][1].length - db["persistent-timers"][1].remaining
btn("MENU").action(); logic()
MENU:find("Edit").fn(); logic()
f = fieldsOf(WINDOW)
assert(f[2].text == "1" and f[3].text == "30", "editor pre-filled 1h 30m")
assert(WINDOW.opts.width == 377, "edit window is the same size as the add window: " .. WINDOW.opts.width)
assert(WINDOW:find("Save").o.width == 175, "Save is as wide as Add timer")
f[2].text = "2"; f[3].text = "0"
WINDOW:find("Save").fn(); logic()
local t1 = db["persistent-timers"][1]
assert(t1.length == 7200 and math.abs(t1.remaining - (7200 - elapsedBefore)) < 1e-6, "elapsed kept: " .. t1.remaining)
assert(t1.paused == true, "pause kept across edit")

-- drag saves position
PANEL.opts.onPositionChange(PANEL, 610, 220, false); logic()
assert(db["persistent-timers-overlay"].x == 610)

-- the overlay moves with Alt alone, even while the game interface is locked
assert(PANEL.opts.respectInterfaceLock == false)

-- hide via HIDE, then show again from the ribbon window
btn("HIDE").action(); logic()
assert(rowsShown() == 0 and db["persistent-timers-overlay"].visible == false, "hidden")
layerSub({ component = comp() })
local toggle; for _, a in ipairs(VIEW.added) do if a.IsSelected then toggle = a end end
assert(toggle:IsSelected("overlay") == false)
toggle:click("overlay"); logic()
assert(rowsShown() == 1, "shown again from ribbon")
-- resize the overlay from its edge: rows lay out again, the time stays centred
assert(PANEL.opts.resizable and PANEL.opts.minHeight == PANEL.opts.maxHeight, "resizable, width only")
PANEL:SetSize(400, PANEL.opts.height); logic()
local menuBtn = btn("MENU")
local inner = 400 - 8 - 8
assert(menuBtn.root.x == 4 + inner - 2 * 20 - 2 - 4 + 22, "buttons follow the right edge: " .. tostring(menuBtn.root.x))
local timeCell; for _, k in ipairs(PANEL.content.kids) do for _, t in ipairs(k.kids) do if t.x == inner // 2 - 35 then timeCell = t end end end
assert(timeCell, "countdown centred in the wider row")
assert(db["persistent-timers-overlay"].width ~= 400, "not saved mid-drag")
ticks(25)
assert(db["persistent-timers-overlay"].width == 400, "width saved once the edge is still")
-- a click on the overlay's frame closes the menu too
btn("MENU").action(); logic()
PANEL.root.hooks[ui.Hook.ONCLICK](); logic()
assert(not objs[MENU], "frame click closes the menu")
VIEW:find("Reset position and size").fn(); logic()
assert(PANEL.opts.x == 40 and PANEL.opts.width == 300, "position and width reset")
-- the plugin window can hide the overlay's header: rows move up, add/hide go
local header; for _, a in ipairs(VIEW.added) do if a.IsSelected then header = a end end
assert(header:IsSelected("header") == true, "header shown by default")
header:click("header"); logic()
assert(db["persistent-timers-overlay"].showHeader == false, "saved")
assert(not btn("PLUS") and not btn("HIDE"), "no add/hide buttons without the header")
local hasTitle = false; for _, k in ipairs(PANEL.content.kids) do if k.content == "TIMERS" then hasTitle = true end end
assert(not hasTitle, "no title")
assert(btn("MENU").root.y == 4 + 4, "first row near the top: " .. btn("MENU").root.y)
header:click("header"); logic()
assert(btn("PLUS") and btn("MENU").root.y == 26 + 4, "header back")

-- the plugin window shows a test popup at the saved spot, and resets it
-- popup duration: a whole number >= 0; anything else is refused with a message
local secs; for _, a in ipairs(VIEW.added) do if a.GetText and a.text == "5" then secs = a end end
assert(secs, "duration field shows the default 5")
assert(secs.o.tooltip:find("0 keeps a popup open"), "0 explained in its tooltip")
secs.text = "-2"; secs.o.onChange(secs); logic()
assert(db["persistent-timers-overlay"].popupSeconds ~= -2, "negative refused")
local errText; for _, a in ipairs(VIEW.added) do if type(a.content) == "string" and a.content:find("whole number") then errText = a end end
assert(errText, "error shown")
secs.text = "0"; secs.o.onChange(secs); logic()
assert(db["persistent-timers-overlay"].popupSeconds == 0 and errText.content == "", "0 accepted, error cleared")
VIEW:find("Show test popup").fn(); logic()
ticks(50 * 30)
assert(objs[POPUP], "0 keeps the popup open")
POPUP:Close(); logic()
secs.text = "2"; secs.o.onChange(secs); logic()
VIEW:find("Show test popup").fn(); logic()
ticks(2 * 50 + 1)
assert(not objs[POPUP], "closes after the chosen 2 s")
secs.text = "5"; secs.o.onChange(secs); logic()
VIEW:find("Show test popup").fn(); logic()
assert(objs[POPUP] and POPUP.opts.x == 50 and POPUP.opts.y == 60, "test popup at the saved spot")
VIEW:find("Reset popup position").fn(); logic()
assert(objs[POPUP] and POPUP.opts.x == 650 and POPUP.opts.y == 20 and db["persistent-timers-overlay"].popupX == nil, "reset to top centre")
POPUP:Close(); logic() -- the window's own X
assert(not objs[POPUP], "its X dismisses it")
-- a popup with nothing to draw on doesn't keep its name for a later one
LAYER_GONE = true
VIEW:find("Show test popup").fn(); logic()
LAYER_GONE = false
assert(not objs[POPUP] or POPUP.opts.title == "TIMER FINISHED")
VIEW:find("Show test popup").fn(); logic()
assert(POPUP.opts.title == "TIMER FINISHED", "only the new name: " .. POPUP.opts.title)
POPUP:Close(); logic()

-- two Save clicks in one tick add one timer, not two
local countBefore = #db["persistent-timers"]
VIEW:find("Add timer").fn(); logic()
local ff = fieldsOf(WINDOW); ff[3].text = "5"
WINDOW:find("Add timer").fn(); WINDOW:find("Add timer").fn(); logic()
assert(#db["persistent-timers"] == countBefore + 1, "one timer added: " .. #db["persistent-timers"] - countBefore)
logic()

-- the plugin window closed by the client: refresh leaves its dead parts alone
local summaryText = VIEW.added[2]
summaryText.interfaceID = 77; DEAD[77] = true
summaryText.content = "untouched"
ticks(25)
assert(summaryText.content == "untouched", "no writes to a closed plugin window")
DEAD[77] = nil
objs[VIEW] = nil -- the client unloaded it; the plugin forgot it rather than destroying it
layerSub({ component = comp() }) -- reopening the plugin window mounts a fresh view

-- remounting the ribbon destroys the previous view
local oldView = VIEW
layerSub({ component = comp() })
assert(objs[oldView] == nil, "old ribbon view destroyed on remount")

-- a game clock that stops changing (hidden) puts a warning on the overlay; a change clears it
local function warning()
  for _, k in ipairs(PANEL.content.kids) do
    if type(k.content) == "string" and k.content:find("Game clock hidden") then return k end
  end
end
local function nextMinute() setMinute(var.VarPlayer.CLOCK_TIME_DATE_MINUTES.value + 1) end
nextMinute(); ticks(25)
assert(not warning(), "no warning while the clock is changing")
local plainHeight = PANEL.opts.height
ticks(60 * 50)
assert(not warning(), "a minute without a change is normal")
ticks(20 * 50)
local w = warning()
assert(w, "warning after 75 s without a change")
assert(PANEL.opts.height == plainHeight + 4 + 20, "the overlay grows to fit it: " .. PANEL.opts.height)
local tipFound; for _, t in ipairs(TIPS) do if objs[t] and type(t.text) == "table" and t.text.text:find("Settings > Interfaces > Game Clock") then tipFound = true end end
assert(tipFound, "its tooltip says how to show the clock")
nextMinute(); ticks(25)
assert(not warning() and PANEL.opts.height == plainHeight, "cleared as soon as the clock changes")

-- no rebuild dropped and re-added PrettyUI's panel subscription in one tick
assert(not SUBSCRIPTION_LOST, "a rebuild lost PrettyUI's resize / Alt-drag subscription")

-- shutdown leaves nothing
btn("PLUS").action(); logic()
assert(objs[WINDOW], "editor open at shutdown")
btn("MENU").action(); logic()
assert(objs[MENU], "a menu open at shutdown too")
PluginShutdown()
local leftover = 0 for o in pairs(objs) do leftover = leftover + 1; realPrintLeft = (o.o and "confirm") or (o.sprite and "button:" .. o.sprite) or (o.opts and "host") or "tooltip"; print("left:", realPrintLeft) end
assert(leftover == 0, "prettyui objects left: " .. leftover)
assert(logic == nil and layerSub == nil)
print("OK; writes:", writes)

-- log back in after 10 minutes away: running timers catch up, paused ones don't
local M0 = 29000100
db["persistent-timers"] = {
  { name = "long", length = 3600, remaining = 1000 },
  { name = "short", length = 600, remaining = 100, sound = "bell", notify = true },
  { name = "held", length = 600, remaining = 300, paused = true },
  { name = "other", length = 600, remaining = 50, sound = "bell", notify = true },
}
db["persistent-timers-clock"] = { wall = M0 * 60 }
setMinute(M0 + 10)
before = #played
dofile("main.lua")
local function L() return LIVE["persistent-timers"] end -- the plugin's live list
-- caught up at load, before the overlay's first draw: at least 600 s away
assert(math.abs(L()[1].remaining - 400) < 1e-3, "long caught up at load: " .. L()[1].remaining)
local shown; for _, k in ipairs(PANEL.content.kids) do for _, t in ipairs(k.kids or {}) do if t.content == "06:40" then shown = true end end end
assert(shown, "overlay's first build already shows the caught-up time")
ticks(25)
assert(math.abs(L()[1].remaining - 399.5) < 1e-3, "then counts down normally: " .. L()[1].remaining)
-- "short" and "other" both finished while away, both with the bell: one bell, one popup with both
assert(L()[2].remaining == 0 and L()[4].remaining == 0, "both finished while away")
assert(played[#played] == "bell" and #played == before + 1, "the shared alarm plays once: " .. (#played - before))
assert(popupShows("short") and popupShows("other") and POPUP.opts.title == "TIMERS FINISHED", "one popup listing both")
assert(L()[3].remaining == 300, "paused timer untouched")
-- the minute changes 0.5 s later: exactly 660 s have now passed since the save
setMinute(M0 + 11); ticks(25)
assert(math.abs(L()[1].remaining - (1000 - 660)) < 1e-3, "missed seconds added: " .. L()[1].remaining)
PluginShutdown()
assert(math.abs(tonumber(db["persistent-timers-clock"].wall) - (M0 + 11) * 60) < 1e-6, "save time kept exactly (a 32-bit float would round it to 128 s)")
print("OK: catch-up after time away")

-- clock not readable at load: catch up on the first tick instead
db["persistent-timers"] = { { name = "x", length = 3600, remaining = 1000 } }
db["persistent-timers-clock"] = { wall = M0 * 60 }
setMinute(nil)
dofile("main.lua")
assert(db["persistent-timers"][1].remaining == 1000, "nothing to go on at load")
setMinute(M0 + 5); logic()
assert(math.abs(db["persistent-timers"][1].remaining - (1000 - 300)) < 1e-6, "caught up on the first tick: " .. db["persistent-timers"][1].remaining)
PluginShutdown()
print("OK: catch-up when the clock arrives after load")

-- with chat access: the exact time from the plugin's own chat line, even with the
-- game clock hidden (its value stale, before the save)
CHAT_OK = true
db["persistent-timers"] = {
  { name = "a", length = 3600, remaining = 1000 },
  { name = "b", length = 600, remaining = 100 },
  { name = "c", length = 600, remaining = 300, paused = true },
}
db["persistent-timers-clock"] = { wall = tostring(M0 * 60 + 20) }
setMinute(M0) -- stale: the clock is hidden
CHAT_TS = M0 * 60 + 20 + 615 -- 10m 15s after the save
local logBefore = #CHATLOG
dofile("main.lua")
assert(#CHATLOG == logBefore, "nothing in chat until the next update")
logic()
assert(#CHATLOG == logBefore + 1, "one chat line")
assert(CHATLOG[#CHATLOG] == "[Persistent Timers] Away 10m 15s: 2 timers counted down, 1 finished.",
  "the line is rewritten into a summary: " .. CHATLOG[#CHATLOG])
local live = LIVE["persistent-timers"]
assert(math.abs(live[1].remaining - (1000 - 615 - 0.02)) < 1e-3, "exact catch-up: " .. live[1].remaining)
assert(live[2].remaining == 0 and live[3].remaining == 300, "finished one; paused one untouched")
assert(math.abs(tonumber(db["persistent-timers-clock"].wall) - CHAT_TS) < 0.05, "saved at the exact time")
ticks(80 * 50)
local warned = false
for _, k in ipairs(PANEL.content.kids) do if type(k.content) == "string" and k.content:find("Game clock hidden") then warned = true end end
assert(not warned, "no 'game clock hidden' warning when chat gives the time")
PluginShutdown()
assert(next(chatSubs) == nil, "chat subscription removed on shutdown")

-- nothing running at load: no chat line
db["persistent-timers"] = { { name = "p", length = 600, remaining = 300, paused = true } }
logBefore = #CHATLOG
dofile("main.lua"); logic(); logic()
assert(#CHATLOG == logBefore, "no chat line when there's nothing to catch up")
PluginShutdown()

-- an unusable timestamp: say so, and leave catch-up to the game clock
db["persistent-timers"] = { { name = "a", length = 3600, remaining = 1000 } }
db["persistent-timers-clock"] = { wall = tostring(M0 * 60 + 20) }
CHAT_TS = 0
dofile("main.lua"); logic()
assert(CHATLOG[#CHATLOG]:find("Couldn't read the time"), "fallback line: " .. CHATLOG[#CHATLOG])
assert(math.abs(LIVE["persistent-timers"][1].remaining - 1000) < 1, "no catch-up from a bad timestamp")
PluginShutdown()
-- dev plugin: chatAccess is self-granted once (ppr, then ppe); turned off later
-- (ppd), it stays off, and the plugin falls back to the game clock with no line
CHAT_OK = false
Plugin.RemoteID = -7
local consoleCalls = {}
ExecuteConsoleCommand = function(cmd)
  consoleCalls[#consoleCalls + 1] = cmd
  if cmd == "ppe persistent-timers chatAccess" then CHAT_OK = true end
end
db["persistent-timers-dev-chat-grant"] = nil
db["persistent-timers"] = { { name = "a", length = 3600, remaining = 1000 } }
db["persistent-timers-clock"] = { wall = tostring(M0 * 60 + 20) }
CHAT_TS = M0 * 60 + 20 + 100
logBefore = #CHATLOG
dofile("main.lua"); logic()
assert(#consoleCalls == 2 and consoleCalls[1] == "ppr persistent-timers" and consoleCalls[2] == "ppe persistent-timers chatAccess",
  "dev self-grant: request, then enable")
assert(#CHATLOG == logBefore + 1, "granted at load, so the chat line goes out the same load")
PluginShutdown()
CHAT_OK = false -- the developer ran ppd persistent-timers chatAccess
db["persistent-timers"] = { { name = "a", length = 3600, remaining = 1000 } }
db["persistent-timers-clock"] = { wall = tostring(M0 * 60 + 20) }
logBefore = #CHATLOG
dofile("main.lua"); logic()
assert(#consoleCalls == 2, "not granted again: ppd sticks")
assert(#CHATLOG == logBefore, "without chat access: no chat line")
assert(math.abs(LIVE["persistent-timers"][1].remaining - (1000 - 0.02)) < 1e-3, "and no chat catch-up (the game clock is stale here)")
PluginShutdown()
Plugin.RemoteID = nil
ExecuteConsoleCommand = nil
CHAT_OK = false
print("OK: exact catch-up from a chat line")

-- without PrettyUI the plugin loads nothing and says why
prettyui = nil
local printed
local realPrint = print
print = function(s) printed = s end
dofile("main.lua")
print = realPrint
assert(printed and printed:find("PrettyUI"), "missing dependency message")
print("OK: missing PrettyUI handled")
