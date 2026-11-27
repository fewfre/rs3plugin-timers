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
  function c:Subscribe(hook, idOrFn, fn) self.hooks = self.hooks or {}; self.hooks[hook] = fn or idOrFn
    if fn then self.named = self.named or {}; self.named[hook .. ":" .. idOrFn] = fn end end
  function c:Unsubscribe(hook, id)
    -- in the client, touching a component of an unloaded interface can crash it
    assert(not (self.interfaceID and DEAD[self.interfaceID]), "Unsubscribe on a component of an unloaded interface")
    if self.named and id then self.named[hook .. ":" .. id] = nil end end
  function c:Destroy() if self.dead then return end self.dead=true for _,k in ipairs(self.kids) do k:Destroy() end end
  return c
end
local LAYER = { kids = {}, width = 1600, height = 900 }
LAYER_GONE = false -- true: no plugin layer (e.g. a loading screen)
DEAD = {} -- interface ids the client has unloaded
-- the game's buff bar: its first native slot is BUFF_SLOT wide (icons 2 less)
BUFF_SLOT = 38 -- large
-- the buff and debuff bars' render layers: interfaces 177 and 178 (id.Component: interface << 16 | component)
BUFF_IDS = { 177 << 16 | 5, 178 << 16 | 5 }
BUFF_LAYER = { IterateStaticComponents = function(_, f) f({ width = BUFF_SLOT }, true) end }
ui = { Interfaces = { GetComponent = function(_, cid)
      if cid == BUFF_IDS[1] or cid == BUFF_IDS[2] then return BUFF_LAYER end
      if not LAYER_GONE then return LAYER end end,
    GetInterface = function(_, id) if not DEAD[id] then return {} end end },
  Layer={new=comp}, Rectangle={new=comp}, Text={new=comp}, Sprite={new=comp},
  AlignMode={BOTTOMRIGHT=2, CENTRE=1}, InputFieldFilterMode={NUMERIC=3},
  Hook={ONCLICK=7, ONMOUSEOVER=8, ONMOUSELEAVE=9, ONHOLD=10, ONRELEASE=11, ONDRAGCOMPLETE=12, ONSCROLLWHEEL=13} }
-- the raw mouse, in window pixels (MOUSE_SCALE pixels per interface unit)
MOUSE = { x = 0, y = 0 }
Mouse = { GetPosition = function() return { x = MOUSE.x, y = MOUSE.y } end }
-- id.Sound: every name resolves (these three to fixed numbers, any other to its
-- own from 1001) except those a test marks as gone from the game
REMOVED_SOUNDS = {}
SOUND_OVERRIDES = {} -- name -> what id.Sound answers instead (e.g. a -1 placeholder)
local soundNumbers, lastSound = { ARCH_INFO_POPUP=99, CHEEVO_ACHIEVEMENT_COMPLETE_SOUND_V3=11, LEVEL_UP_SPARKLE=12 }, 1000
MOCK_SOUND = setmetatable({}, { __index = function(_, name)
  if SOUND_OVERRIDES[name] ~= nil then return SOUND_OVERRIDES[name] end
  if REMOVED_SOUNDS[name] or name:find("^PERSISTENT_TIMERS_") then return nil end
  if not soundNumbers[name] then lastSound = lastSound + 1; soundNumbers[name] = lastSound end
  return soundNumbers[name] end })
id = { Component={TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP=1, BUFF_BAR__BUFF_RENDER_LAYER=BUFF_IDS[1], DEBUFF_BAR__BUFF_RENDER_LAYER=BUFF_IDS[2]},
  Font={MUSEO_SANS_15PT_REGULAR=1, CINZEL_13PT_BOLD=2, MUSEO_SANS_11PT_REGULAR=3,
    NOTOSANS_BOLD_12=12, NOTOSANS_BOLD_11=11, NOTOSANS_BOLD_10=10, NOTOSANS_10=100, NOTOSANS_9=9}, Sound=MOCK_SOUND,
  Sprite={RS3_ICON_INFO_21PX_2=503, AIF_DROP_DOWN_ARROW=318, RS3_ICON_DIRECTION_UP_32PX_2=501, RS3_ICON_DIRECTION_DOWN_32PX_2=502,
    RS3_HUD_WINDOW_TOP_TILE=18196, RS3_HUD_WINDOW_BOTTOM_TILE=18197,
    RS3_CHILD_COMPACT_CLOSE_BUTTON=18444, RS3_CHILD_COMPACT_CLOSE_BUTTON_OVER=18445, RS3_ICON_TIMER_23PX=10432,
    RS3_AUDIO_OPTION_ICONS_5=505} }
config = { Font = { MUSEO_SANS_15PT_REGULAR = { GetStringWidth = function(_, s) return #s * 7 end },
    -- "DONE": 36, 32, 31, 31, 24 (as in the client)
    NOTOSANS_BOLD_12 = { GetStringWidth = function(_, s) return #s * 9 end },
    NOTOSANS_BOLD_11 = { GetStringWidth = function(_, s) return #s * 8 end },
    NOTOSANS_BOLD_10 = { GetStringWidth = function(_, s) return #s * 7.75 end },
    NOTOSANS_10 = { GetStringWidth = function(_, s) return #s * 7.75 end },
    NOTOSANS_9 = { GetStringWidth = function(_, s) return #s * 6 end } },
  Cursor = { TOPLEVEL_V2_SCALE_HORZ = { id = 555 }, TOPLEVEL_V2_MOVE = { id = 556 } } }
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
-- The plugin saves its timers as one value, { savedAt, timers }, a running timer by
-- its end time (src/store.lua). For brevity the checks below read and write it in
-- the earlier shape: db["persistent-timers"], the list with each timer's remaining
-- time as of the save, and db["persistent-timers-clock"], { wall = savedAt }. Seeded
-- that way, a running timer's end time is the save time plus its remaining time.
local SAVED = "persistent-timers-saved"
local function copy(t) local c = {}; for k, v in pairs(t) do c[k] = v end; return c end
local function withEnds(list, wall)
  local out = {}
  for i, t in ipairs(list or {}) do
    local e = copy(t)
    local left = tonumber(e.remaining) or tonumber(e.length) or 0
    if wall and not e.paused and left > 0 and e.endsAt == nil then
      e.endsAt = string.format("%.3f", tonumber(wall) + left); e.remaining = nil
    end
    out[i] = e
  end
  return out
end
setmetatable(db, {
  __index = function(t, k)
    local saved = rawget(t, SAVED)
    if not saved then return nil end
    if k == "persistent-timers" then
      local wall, out = tonumber(saved.savedAt), {}
      for i, e in ipairs(saved.timers or {}) do
        local c = copy(e)
        if c.endsAt and wall then c.remaining = tonumber(c.endsAt) - wall end
        out[i] = c
      end
      return out
    elseif k == "persistent-timers-clock" then
      return saved.savedAt and { wall = saved.savedAt } or nil
    end
  end,
  __newindex = function(t, k, v)
    if k == "persistent-timers" then
      local saved = rawget(t, SAVED) or {}
      rawset(t, SAVED, { savedAt = saved.savedAt, timers = withEnds(v, saved.savedAt), seed = v })
    elseif k == "persistent-timers-clock" then
      local saved = rawget(t, SAVED) or { timers = {} }
      local wall = v and v.wall
      local timers = saved.seed and withEnds(saved.seed, wall) or saved.timers
      rawset(t, SAVED, { savedAt = wall and tostring(wall), timers = timers, seed = saved.seed })
    else
      rawset(t, k, v)
    end
  end,
})
-- LIVE["persistent-timers"]: the plugin's live list, as last passed in to be saved.
local TimersModule = require("src/timers")
local realToStored = TimersModule.toStored
---@diagnostic disable-next-line: duplicate-set-field
TimersModule.toStored = function(list, now) LIVE["persistent-timers"] = list; return realToStored(list, now) end
PersistentDB = { GetStructuredData=function(_,k) return db[k] end,
  Delete=function(_,k)
    if inPrettyUI then error("Unable to delete persistent DB value - missing local plugin information") end
    db[k] = nil; LIVE[k] = nil; return true end,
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
-- Event.Logic: named subscriptions, run in order; the same name twice keeps the first (as the client does)
LOGIC_SUBS, LOGIC_ORDER = {}, {}
local function logicSubscribe(name, f)
  if LOGIC_SUBS[name] then return end
  LOGIC_SUBS[name] = f; LOGIC_ORDER[#LOGIC_ORDER + 1] = name
  logic = function(...)
    TICK = TICK + 1; deliverChat()
    for _, n in ipairs(LOGIC_ORDER) do if LOGIC_SUBS[n] then LOGIC_SUBS[n](...) end end
  end
end
local function logicUnsubscribe(name)
  LOGIC_SUBS[name] = nil
  for i, n in ipairs(LOGIC_ORDER) do if n == name then table.remove(LOGIC_ORDER, i) break end end
  if #LOGIC_ORDER == 0 then logic = nil end
end
Event = { Logic = { Subscribe=logicSubscribe, Unsubscribe=logicUnsubscribe },
  ContentLayerReady = { Subscribe=function(_, f) layerSub=f end, Unsubscribe=function() layerSub=nil end },
  ChatMessage = { Subscribe=function(name, f) chatSubs[name]=f end, Unsubscribe=function(name) chatSubs[name]=nil end },
  OptionalPermissionChanged = { Subscribe=function() end, Unsubscribe=function() end } }
-- player activity and XP events (src/monitors/activity.lua, src/monitors/xp.lua): PROBE_SUBS[event][name] = callback
PROBE_SUBS = {}
for _, n in ipairs({ "KeyDown", "MiniMenuEntrySelected", "SkillTransmit" }) do
  PROBE_SUBS[n] = {}
  Event[n] = { Subscribe=function(name, f) PROBE_SUBS[n][name]=f end, Unsubscribe=function(name) PROBE_SUBS[n][name]=nil end }
end
Plugin = {
  HasPermission = function(p) return p == PluginPermissions.chatAccess and CHAT_OK end }
audio = { AudioBus={MASTER=0, SFX=1}, SoundPlaybackParams={ new=function() return {} end }, Play=function(r, params)
  local name = type(r) == "number" and ("#" .. r) or r.name -- game sounds play by number
  played[#played+1]=name; PLAY_VOLUME = params and params.volume; PLAY_BUS = params and params.audioBus; PLAY_PARAMS = params
  local inst = { name = name, playing = true }
  function inst:Stop() self.playing = false end
  INSTANCES[#INSTANCES+1] = inst
  return inst end }

TICK = 0
CONTEXTS = {}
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
  function h:AddText(v) local t = comp(self.content); t.content = type(v)=="table" and v.text or v; t.o = type(v)=="table" and v or nil; self.added[#self.added+1]=t; return t end
  function h:AddSprite(sprite, o) local sp = { sprite = sprite, o = o or {}, root = {} }; function sp:SetTooltip(t) self.o.tooltip = t end; self.added[#self.added+1]=sp; return sp end
  h.AddTitle = h.AddText
  function h:AddSpriteButton(sprite, action, o) local b = { sprite = sprite, fn = asPrettyUI(action), o = o,
    label = type(o.tooltip) == "table" and o.tooltip.text or o.tooltip, root = comp(self.content), tooltip = o.tooltip }
    if type(b.tooltip) == "table" then b.tooltip.Hide = function(t) t.hides = (t.hides or 0) + 1 end end
    self.added[#self.added+1] = b; return b end
  function h:AddTextField(o) local f = { text = o.text or "", o = { onChange = asPrettyUI(o.onChange), placeholder = o.placeholder, tooltip = o.tooltip, width = o.width, maxLength = o.maxLength, inline = o.inline }, root = { text = {} } }; function f:GetText() return self.text end; self.added[#self.added+1]=f; return f end
  function h:AddCheckboxButton(choices, o) local g = { sel = {}, o = o or {}, choices = choices }
    g.onChange = asPrettyUI(g.o.onChange)
    for _, c in ipairs(choices) do g.sel[c.value] = c.selected == true end
    function g:IsSelected(v) return self.sel[v] end
    function g:SetSelected(v, s) self.sel[v] = s end
    function g:SetDisabled(d) self.disabled = d end
    function g:click(v) self.sel[v] = not self.sel[v]; if self.onChange then self.onChange(self, {}, v, self.sel[v]) end end
    self.added[#self.added+1]=g; return g end
  -- like PrettyUI's RadioButton: SetSelectedValue(v, false) skips onChange
  function h:AddRadioButton(choices, o) local g = { o = o or {}, choices = choices, value = (o or {}).selectedValue, root = comp(self.content) }
    g.onChange = asPrettyUI(g.o.onChange)
    function g:GetSelectedValue() return self.value end
    g.disabled = g.o.disabled == true
    function g:SetDisabled(d) self.disabled = d end
    function g:SetSelectedValue(v, notify)
      if self.value == v then return true end
      self.value = v
      if notify ~= false and self.onChange then self.onChange(self, v) end
      return true
    end
    self.added[#self.added+1]=g; return g end
  function h:AddComboBox(o) local c = { id = o.selectedID, o = o, entries = o.entries }
    function c:GetSelectedID() return self.id end
    local onChange = asPrettyUI(o.onChange)
    function c:pick(i) self.id = i; onChange(self, i, "x") end
    -- PrettyUI 1.3.0's ordered combo box: its list's entry-click handler selects, then closes
    if o.entries[1] and o.entries[1].order then
      c.open = false
      function c:_Open() self.open = true; self.dropdown.root:MoveToFront() end
      function c:Select(entryID, trigger) self.id = entryID; if trigger then onChange(self, entryID, "x") end return true end
      function c:_Close() self.open = false end
      c.dropdown = { _onEntryClick = function(_, entryID) c:Select(entryID, true); c:_Close() end,
        entriesByID = {}, rebuilds = 0, root = comp(LAYER) }
      function c.dropdown:_RebuildRows() self.rebuilds = self.rebuilds + 1 end
      function c.dropdown:SetSelected() end
      function c.dropdown:SetScrollPosition() end
      function c.dropdown:SetEntryVisible(entryID, v) self.entriesByID[entryID].visible = v; self:_RebuildRows() end
      function c:_LayoutDropdown() end
      c.entries, c.entriesByID = {}, {}
      for _, e in ipairs(o.entries) do
        local entry = { id = e.id, label = e.label, order = e.order, visible = true }
        c.entries[#c.entries + 1] = entry; c.entriesByID[e.id] = entry
        c.dropdown.entriesByID[e.id] = { id = e.id, visible = true }
      end
      -- PrettyUI's own filter: one SetEntryVisible (a full rebuild) per entry
      function c:_Filter(value)
        local q = string.lower(tostring(value or ""))
        for _, entry in ipairs(self.entries) do
          entry.visible = q == "" or string.find(string.lower(entry.label), q, 1, true) ~= nil
          self.dropdown:SetEntryVisible(entry.id, entry.visible)
        end
      end
      function c:clickEntry(i) self.dropdown._onEntryClick(self.dropdown, i) end
      -- its window shows / hides the list on re-sync (PrettyUI's _RegisterOverlay)
      if self.overlays then
        self.overlays[c.dropdown.root] = { isVisible = function() return c.open and not c.clipped end }
      end
    end
    self.added[#self.added+1]=c; return c end
  function h:AddFancyButton(label, fn, o) local b = { label = label, fn = asPrettyUI(fn), o = o or {} }; function b:SetDisabled(d) self.disabled = d end; self.added[#self.added+1]=b
    -- like PrettyUI's SimpleButton with a sprite: its icon (`content`) in its root
    if type(label) == "number" then b.root = comp(root); b.content = comp(b.root); b.content.spriteID = label end
    return b end
  h.AddSimpleButton = h.AddFancyButton
  -- like PrettyUI's ColourPicker: its picker window (opened by `pick`) is its own,
  -- on the plugin layer; SetValue(v, false) skips onChange
  function h:AddColourPicker(o) local cp = track({ o = o, value = o.value, onChange = asPrettyUI(o.onChange) })
    function cp:GetValue() return self.value end
    function cp:SetValue(v, notify) local changed = v ~= self.value; self.value = v
      if changed and notify ~= false and self.onChange then self.onChange(self, v) end end
    -- `pickerWindow` (PrettyUI's own field) while its window is up; `window` stays for the tests
    function cp:pick(v) self.window = self.window or comp(o.windowParent or LAYER); self.pickerWindow = self.window; self:SetValue(v) end
    function cp:Close() if self.window then self.window:Destroy(); self.window, self.pickerWindow = nil, nil end end
    local d = cp.Destroy; cp.Destroy = function(self) if self.window then self.window:Destroy(); self.window, self.pickerWindow = nil, nil end; d(self) end
    self.added[#self.added+1]=cp; return cp end
  -- like PrettyUI's Slider: snaps to its step; SetValue(v, false) skips onChange
  function h:AddSlider(o) local sl = { o = o, value = o.value or o.min or 0, onChange = asPrettyUI(o.onChange) }
    function sl:GetValue() return self.value end
    sl.disabled = o.disabled == true
    function sl:SetDisabled(d) self.disabled = d end
    function sl:SetValue(v, notify)
      v = math.max(o.min, math.min(o.max, o.min + math.floor((v - o.min) / o.step + 0.5) * o.step))
      local changed = v ~= self.value; self.value = v
      if changed and notify ~= false and self.onChange then self.onChange(self, v) end
    end
    self.added[#self.added+1]=sl; return sl end
  function h:SetContentHeight(v) self.contentHeight = v end
  -- like PrettyUI's Window and SimpleView (Layout.destroyManaged): destroying a host
  -- destroys the colour pickers it added
  function h:Destroy() for i = #self.added, 1, -1 do local a = self.added[i]
    if type(a) == "table" and a.pick and a.GetValue then a:Destroy() end end root:Destroy() end
  function h:find(label) for _, a in ipairs(self.added) do if a.label == label then return a end end end
  return h
end
-- like PrettyUI's BuffBar: entries in the game's buff and debuff bars; nil while a
-- bar isn't there (BUFFBAR_MISSING); a removed handle's methods return false
BUFFS = {}
BUFFBAR_MISSING = false
do
  local function adder(kind) return function(o)
    if BUFFBAR_MISSING then return nil end
    -- like PrettyUI 1.3.0's handles: its entry (with its background) by id, in its bar
    local h = { kind = kind, o = o, live = true, _id = #BUFFS + 1000 * (MOCK_BUFF_IDS or 0),
      _bar = { entriesByID = {} } }
    MOCK_BUFF_IDS = (MOCK_BUFF_IDS or 0) + 1
    h._bar.entriesByID[h._id] = { background = { rgba = o.backgroundRgba or 0 } }
    function h:SetVisible() return self.live end
    function h:SetLabel(text, rgba) if not self.live then return false end
      self.o.label = text; self.o.labelRgba = rgba or self.o.labelRgba; return true end
    BUFFS[#BUFFS + 1] = h
    return h end end
  local function remover(kind) return function(h)
    if type(h) ~= "table" or h.kind ~= kind or not h.live then return false end
    h.live = false
    if h._bar then h._bar.entriesByID[h._id] = nil end
    for i, b in ipairs(BUFFS) do if b == h then table.remove(BUFFS, i) break end end
    return true end end
  MOCK_BUFFBAR = { addBuff = adder("buff"), addDebuff = adder("debuff"), removeBuff = remover("buff"),
    removeDebuff = remover("debuff") }
end
prettyui = {
  BuffBar = MOCK_BUFFBAR,
  -- As PrettyUI 1.3.0: a component made straight on the plugin layer is a root, and
  -- without categoryID = "auto" it would take PrettyUI's legacy allocation (and its
  -- console notice), to be dropped in v2. AGENTS.md: give every root "auto".
  NewComponent = function(kind, parent, o)
    assert(parent ~= LAYER or (o and o.categoryID == "auto"), "a root on the plugin layer without categoryID = \"auto\"")
    return kind.new(parent)
  end,
  Text = { new = function(p, o) local t = comp(p); t.content = o.text; t.o = o; return t end },
  Tooltip = { attach = function(target, parent, v) local t = track({ text = v, target = target, parent = parent }); function t:SetText(x) self.text = x end; TIPS[#TIPS+1] = t; return t end,
    -- tooltip contexts by collection (PrettyUI registers one for each panel's content)
    registerContext = function(c, parent, position) CONTEXTS[c] = { parent = parent, position = position } end,
    unregisterContext = function(c) CONTEXTS[c] = nil end },
  Sprites = { TITLEBAR_LEFT = 601, TITLEBAR_CENTRE_LEFT = 602 },
  SpriteButton = { new = function(p, sprite, action, o)
    -- its tooltip builds a container in p, which PrettyUI only allows in content
    -- (the plugin layer itself is fine: a static parent)
    assert(p.isContent or p == LAYER, "SpriteButton " .. sprite .. " parent is not a content container")
    local b = track({ sprite = sprite, action = asPrettyUI(action), disabled = false, tooltip = o.tooltip, comp = comp(p) })
    b.root = b.comp
    -- like PrettyUI's attached tooltip: Hide() takes it down (counted here)
    if type(b.tooltip) == "table" then b.tooltip.Hide = function(t) t.hides = (t.hides or 0) + 1 end end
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
      -- like PrettyUI's Resize: twelve handles; every refresh shows an enabled one
      -- again, and resets its clickthrough and cursor when it enables or disables it
      local handles = {}
      for _, k in ipairs({ "n", "s", "e", "w", "nw_v", "nw_h", "ne_v", "ne_h", "sw_v", "sw_h", "se_v", "se_h" }) do
        local h = comp(LAYER)
        h.cursorConfig = {}
        h.opConfig = { ClearOpCursors = function() end, SetOpCursor = function(self, _, cid) self.cursor = cid; CURSOR_WRITES = (CURSOR_WRITES or 0) + 1 end }
        h.edgeCursor = (k == "e" or k == "w") and "horizontal" or (k == "n" or k == "s") and "vertical" or "diagonal"
        handles[k] = h
      end
      p.dockResize = { handles = handles, root = root, off = false }
      function p.dockResize:_Refresh()
        for _, h in pairs(self.handles) do
          local enabled = not self.off
          if h.hidden ~= not enabled then h.hidden = not enabled end
          if h.enabled ~= enabled then
            h.enabled = enabled; h.clickthrough = not enabled
            h.cursorConfig.mouseOverCursor = enabled and h.edgeCursor or -1
          end
        end
      end
      function p.dockResize:Refresh() self:_Refresh(true) end
    end
    p.width, p.height = o.width, o.height
    -- PrettyUI's docked surface: the frame's content container, and in it the
    -- scroll controller (its root fills the container until moved; scrollY moves
    -- the content up)
    local frame = comp(root); frame.isContent = true
    local scrollRoot = comp(frame); scrollRoot.x, scrollRoot.y = 0, 0
    p.dock = { container = frame, scroll = { scrollY = 0, root = scrollRoot }, background = { alpha = o.backgroundAlpha },
      top = {}, bottom = {}, left = {}, right = {}, topLeft = {}, topRight = {}, bottomLeft = {}, bottomRight = {} }
    p.dockDragLayer = comp() -- PrettyUI's Alt-drag layer over the panel
    p.backgroundAlpha = o.backgroundAlpha
    function p.dock.scroll:SetSize(w, h, wa, ha) self.size = { w, h, wa, ha } end
    function p.dock.scroll:SetContentHeight(h) self.contentHeight = h end
    -- the wheel handler PrettyUI's own parts forward turns to (false: taken)
    function p.dock.scroll._onScrollWheel(_, delta) WHEELED = (WHEELED or 0) + delta; return false end
    -- like PrettyUI's DragBounds: Clamp() after the root moves
    p.dockBounds = { Clamp = function() CLAMPS = (CLAMPS or 0) + 1 end }
    -- like PrettyUI's: resize handles call it; it updates width and contentWidth
    function p:SetSize(w, h) self.width = w; self.height = h; self.contentWidth = w - 8; root.width = w; root.height = h end
    p.opts = {}; for k, v in pairs(o) do p.opts[k] = v end
    p.opts.onPositionChange = asPrettyUI(o.onPositionChange)
    p.SetContentHeight = nil -- real 1.3.0 Panel has none (only its content owners)
    p.contentWidth = o.width - 8
    return p end },
  Window = { new = function(parent, o) local root = comp(parent); root.width = o.width
    local w = track(host(root)); w.opts = o
    w.overlays = {}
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
-- the `n`th shown button with this sprite (hidden ones, as the overlay's speaker
-- and wide-row Restart can be, don't count)
local function btn(sprite, n) local k = 0
  for _, b in ipairs(buttons) do if objs[b] and b.sprite == sprite and not (b.root and b.root.hidden) then
    k = k + 1; if k == (n or 1) then return b end end end end
local function rowsShown() local n = 0 for _, b in ipairs(buttons) do if objs[b] and b.sprite == "MENU" then n = n + 1 end end return n end
local function fieldsOf(w) local f = {} for _, a in ipairs(w.added) do if a.GetText then f[#f+1] = a end end return f end
local function ticks(n) for _ = 1, n do logic() end end
local function popupShows(text)
  if not POPUP or not objs[POPUP] then return false end
  for _, k in ipairs(POPUP.content.kids) do if k.content == text then return true end end
  return false
end

-- start with one stored timer (blank name, 90 min, half done) and a saved overlay spot
db["persistent-timers"] = { { name = "", length = 5400, remaining = 2700, sound = "LEVEL_UP_SPARKLE" } }
db["persistent-timers-overlay"] = { x = 500, y = 200, visible = true }
dofile("main.lua")
assert(PANEL and PANEL.opts.x == 500 and PANEL.opts.y == 200, "overlay restored at saved position")
assert(rowsShown() == 1, "one row")
-- bottom inset matches the sides: header 28 + one row 28 + PAD 6, plus the 4 px frame top and bottom
assert(PANEL.opts.height == 26 + 28 + 4 + 8, "panel height: " .. PANEL.opts.height)
-- only horizontal resizing shows: top/bottom handles hidden (a click-through handle
-- still showed its cursor in the client), the corner arms on the sides get the
-- horizontal cursor, the side edges keep theirs
local rz = PANEL.dockResize
local function checkHandles(when)
  for k, h in pairs(rz.handles) do
    if k == "e" or k == "w" then assert(not h.clickthrough and h.cursorConfig.mouseOverCursor == "horizontal", k .. " untouched " .. when)
    elseif k:sub(-2) == "_v" then assert(not h.clickthrough and h.cursorConfig.mouseOverCursor == 555, k .. " horizontal cursor " .. when)
    else assert(h.clickthrough and h.hidden, k .. " hidden, no clicks " .. when) end
  end
end
checkHandles("after build")
-- only when PrettyUI enables or disables a handle: no cursor writes every tick
local writesBefore = CURSOR_WRITES
rz:_Refresh(false); rz:_Refresh(false)
assert(CURSOR_WRITES == writesBefore, "no writes while nothing changed")
checkHandles("after PrettyUI's refreshes")
-- after PrettyUI disables and re-enables the handles (it resets them), re-applied
rz.off = true; rz:_Refresh(false); rz.off = false; rz:_Refresh(false)
checkHandles("after re-enable")
-- overlay tooltips sit above what they label, so a row's name and time stay visible
local more = btn("MENU")
assert(type(more.tooltip) == "table" and more.tooltip.placement == "above" and more.tooltip.text == "More actions", "row tooltip above")
-- a row has pause and the menu button, and (284 wide: room for it) its own restart;
-- edit / delete live in the menu
assert(btn("PAUSE") and btn("REFRESH") and btn("REFRESH").tooltip.text == "Restart"
  and btn("PAUSE").root.x + 22 == btn("REFRESH").root.x and btn("REFRESH").root.x + 22 == btn("MENU").root.x,
  "wide row: pause, restart, menu, side by side")
for _, sprite in ipairs({ "PENCIL", "CROSS" }) do assert(not btn(sprite), sprite .. " not on the row") end
-- each row has a thin outline (a non-filled rectangle)
local outlines = 0
for _, k in ipairs(PANEL.content.kids) do for _, r in ipairs(k.kids) do if r.fill == false and r.outlineThickness == 1 then outlines = outlines + 1 end end end
assert(outlines == 1, "one outlined row: " .. outlines)
-- a click anywhere else on the overlay closes the action menu
local catcher = PANEL.content.kids[1]
assert(catcher.hooks and catcher.hooks[ui.Hook.ONCLICK] and catcher.clickthrough == false, "click catcher sits behind everything")
-- the header sits in the frame container, above the scroll area (moved down under it)
local titleText; for _, k in ipairs(PANEL.dock.container.kids) do if k.content == "TIMERS" then titleText = k end end
assert(PANEL.dock.scroll.root.y == 26 and PANEL.dock.scroll.size[2] == -26 and PANEL.dock.scroll.size[4] == 1.0,
  "scroll area under the header")
assert(CONTEXTS[PANEL.dock.container], "the header's tooltips are placed through a context")
assert(titleText.hooks and titleText.hooks[ui.Hook.ONCLICK], "clicking the title closes the menu too")
btn("MENU").action(); logic()
assert(objs[MENU], "menu open")
catcher.hooks[ui.Hook.ONCLICK](catcher, 10, 10); logic()
assert(not objs[MENU], "clicking the overlay closes the menu")
local hint; for _, t in ipairs(TIPS) do if type(t.text) == "table" and t.text.text:find("Unlock the game's interface") and t.text.text:find("resize") then hint = t end end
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
-- "Time", then HH : MM : SS on one row, each field as wide as three digits
-- (the mock font: 7 px a character, so 21) + 8 px margins + 4 for the caret
assert(f[2].o.width == 41 and f[3].o.width == 41 and f[4].o.width == 41, "three-digit fields: " .. f[2].o.width)
assert(f[2].o.inline and f[3].o.inline and f[4].o.inline, "on the Time label's row")
assert(f[2].o.maxLength == 3 and f[3].o.maxLength == 2 and f[4].o.maxLength == 2, "hours take 3 digits, the rest 2")
assert(f[2].root.text.alignHorizontal == ui.AlignMode.CENTRE and f[4].root.text.alignHorizontal == ui.AlignMode.CENTRE
  and f[1].root.text.alignHorizontal == nil, "time fields centred, the name field not")
assert(f[2].text == "" and f[3].text == "" and f[4].text == ""
  and f[2].o.placeholder == "HH" and f[3].o.placeholder == "MM" and f[4].o.placeholder == "SS",
  "new timer: HH MM SS as placeholders, nothing to delete")
do local colons = 0; for _, a in ipairs(WINDOW.added) do if a.content == ":" then colons = colons + 1 end end
assert(colons == 2, "two colons between them") end
-- the label and colons as tall as the fields (30), so centred on them; the label as wide as its text
for _, a in ipairs(WINDOW.added) do
  if a.content == "Time" then assert(a.o.height == 30 and a.o.width == 4 * 7 + 6, "Time label: field height, text width + 6") end
  if a.content == ":" then assert(a.o.height == 30, "colon: field height") end
end
local popupTip; for _, a in ipairs(WINDOW.added) do if a.sprite and a.o.tooltip and a.o.tooltip:find("^Shows a popup") then popupTip = a.o.tooltip end end
assert(popupTip and popupTip:find("Drag the popup by its title bar"), "the popup checkbox's info icon says the popup can be moved")
f[1].text = "Herb<br> run"; f[2].text = "0"; f[3].text = "1"
for _, a in ipairs(WINDOW.added) do if a.GetSelectedValue then assert(a.root.hidden, "no Buff / Debuff while off") end end
-- tick the popup, pulse and buff bar (not Repeat or the repeated alarm: covered later)
for _, a in ipairs(WINDOW.added) do
  if a.IsSelected and ({ notify = true, pulse = true, buff = true })[a.choices[1].value] then a:click(a.choices[1].value) end
end
-- the buff bar's Buff / Debuff choice: on its checkbox's row, shown only while it's ticked (just now)
for _, a in ipairs(WINDOW.added) do if a.GetSelectedValue then
  assert(a.o.inline and not a.root.hidden and a.value == "buff", "buff bar choice shown with its checkbox") end end
-- each checkbox has no tooltip of its own: an info icon after it carries it
local boxes, icons = {}, {}
for i, a in ipairs(WINDOW.added) do
  if a.IsSelected then
    boxes[#boxes + 1] = a
    local icon = WINDOW.added[i + 1]
    if icon and icon.sprite and icon.o.inline and icon.o.tooltip then icons[#icons + 1] = icon end
  end
end
assert(#boxes == 5 and #icons == 5, "five checkboxes, each followed by an info icon: " .. #boxes .. " " .. #icons)
for _, b in ipairs(boxes) do assert(b.choices[1].tooltip == nil and b.o.tooltip == nil, "no tooltip on the checkbox") end
assert(icons[1].o.tooltip:find("^Starts again") and icons[2].o.tooltip:find("^Shows a popup")
  and icons[3].o.tooltip:find("brightens and dims") and icons[4].o.tooltip:find("buff bar or debuff bar")
  and icons[5].o.tooltip:find("every 5 seconds"), "the icons say what each does")
assert(boxes[1].choices[1].text == "Repeat" and boxes[5].choices[1].text == "Repeat sound until dismissed",
  "Repeat first, the repeated alarm last (under the sound)")
assert(icons[1].root.spriteID == id.Sprite.RS3_ICON_INFO_21PX_2 and icons[1].o.size == 17, "the game's info icon, 17 px")
local combo; for _, a in ipairs(WINDOW.added) do if a.GetSelectedID then combo = a end end
-- Alt1's order (Nuclear Meltdown, unused there, last), kept by `order`: the game's combo sorts by label
assert(combo.o.maxVisibleEntries == 14, "sound dropdown shows more rows")
-- opening re-runs the filter: batched into one rebuild, none for a plain open (PrettyUI's
-- own did a full rebuild per entry, which froze the client with this many sounds)
local list = combo.dropdown
combo:_Filter("")
assert(list.rebuilds == 0, "plain open: no rebuild: " .. list.rebuilds)
combo:_Filter("cabbage")
local shown = 0; for _, e in pairs(list.entriesByID) do if e.visible then shown = shown + 1 end end
assert(list.rebuilds == 1 and shown == 4, "filter: one rebuild, the four cabbages: " .. list.rebuilds .. ", " .. shown)
combo:_Filter("")
assert(list.rebuilds == 2, "clearing the filter: one more rebuild")
-- picking from the list previews it and leaves the list open, to try the next
local catcher; for _, k in ipairs(WINDOW.root.kids) do if k.hooks and k.hooks[ui.Hook.ONCLICK] and k.hidden and not k.dead then catcher = k end end
assert(catcher, "a hidden click catcher for the sound list, inside the editor window")
for _, k in ipairs(LAYER.kids) do assert(k.hooks == nil or k.hooks[ui.Hook.ONCLICK] == nil or k ~= catcher, "not on the shared layer") end
combo:_Open()
assert(combo.open and not catcher.hidden and list.root.front > catcher.front, "open: catcher shown, under the list")
combo:clickEntry(2); logic()
assert(combo.open and combo.id == 2 and playingNames() == "#11", "list stays open after a pick: " .. playingNames())
-- a click anywhere else (on the catcher) closes it; the catcher hides again
catcher.hooks[ui.Hook.ONCLICK]()
assert(not combo.open and catcher.hidden, "a click elsewhere closes the list")
-- the window hiding the list on a re-sync (its field scrolled out of view) hides the catcher too
combo:_Open(); combo.clipped = true
local listOverlay = WINDOW.overlays[list.root]
assert(listOverlay.isVisible() == false and catcher.hidden, "list hidden by a re-sync: catcher hidden")
combo.clipped = false
assert(listOverlay.isVisible() == true and not catcher.hidden, "and back with it")
catcher.hooks[ui.Hook.ONCLICK]()
for _, i in ipairs(INSTANCES) do i.playing = false end
local labels = {}; for i, e in ipairs(combo.o.entries) do labels[i] = e.label; assert(e.order == i, "ordered entry " .. i) end
-- None first, then the catalog's own order
local Sound = require("src/sound")
-- (not the dev-only test entry, last: this isn't a dev plugin)
assert(labels[1] == "None" and #labels == #Sound.SOUNDS - 1 and Sound.SOUNDS[#Sound.SOUNDS].devTest,
  "None, then the catalog: " .. table.concat(labels, ","))
for i, e in ipairs(Sound.SOUNDS) do assert(e.devTest or labels[i] == e.label, "dropdown order matches the catalog at " .. i) end
-- a game sound is looked up by name and played by its number, with no parameters
local function pickLabel(label) for _, e in ipairs(combo.o.entries) do if e.label == label then combo:pick(e.id) end end; logic() end
pickLabel("Info popup (Archaeology)")
assert(playingNames() == "#99" and PLAY_VOLUME == nil, "game sound by name (mock id.Sound.ARCH_INFO_POPUP = 99): " .. playingNames())
pickLabel("Level up sparkle")
assert(playingNames() == "#12", "preview plays: " .. playingNames())
pickLabel("Achievement")
assert(playingNames() == "#11", "picking another stops the previous preview: " .. playingNames())
assert(played[#played] == "#11", "sound preview on pick")
WINDOW:find("Add timer").fn()
assert(#db["persistent-timers"] == 1, "nothing saved inside the click itself")
logic()
assert(#db["persistent-timers"] == 2 and db["persistent-timers"][2].name == "Herb run", "added, name cleaned")
assert(catcher.dead, "the sound list's click catcher goes with the editor window")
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

-- run 60 s: Herb run finishes -> its alarm + popup
local before = #played
ticks(60 * 50 + 30)
assert(played[#played] == "#11" and #played == before + 1, "alarm on finish")
assert(popupShows("Herb run") and objs[POPUP], "finish popup shows the name")
-- added with "Show in buff bar when finished" (Buff): the game's timer icon, DONE, its name
assert(#BUFFS == 1 and BUFFS[1].kind == "buff" and BUFFS[1].o.label == "DONE" and BUFFS[1].o.spriteID == 10432 and BUFFS[1].o.font == 11
  and BUFFS[1].o.tooltip == "Timer finished: Herb run" and BUFFS[1].o.borderRgba == 0x7A5A14FF, "in the buff bar once finished, with the default amber border")
assert(POPUP.opts.x == (1600 - 300) // 2 and POPUP.opts.y == 20, "default spot: top centre")
assert(POPUP.opts.respectInterfaceLock == true and POPUP.opts.title == "TIMER FINISHED", "a Window: drags by its title, no Alt, unless locked")
-- one name: exactly as tall as its line (title 32 + 12 + line 24 + 12 + border 8), not PrettyUI's 140 minimum
assert(POPUP.opts.height == 88 and POPUP.opts.minHeight == 88, "popup fits one line: " .. tostring(POPUP.opts.height))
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

-- these rows are wide (284): Restart is a button of its own; once done, Pause is greyed out
local restartBtn = btn("REFRESH", 2)
assert(restartBtn and restartBtn.tooltip.text == "Restart" and btn("PAUSE", 2).disabled and not btn("PAUSE", 1).disabled,
  "finished row: its own restart, pause greyed out")
btn("PAUSE", 2).action(); logic()
assert(db["persistent-timers"][2].remaining == 0, "the greyed-out pause does nothing")
restartBtn.action(); logic()
assert(db["persistent-timers"][2].remaining > 59.9 and not btn("PAUSE", 2).disabled, "restarted (then one tick ran); pause back")
ticks(25)
assert(#BUFFS == 0, "restarted: out of the buff bar")
ticks(60 * 50 + 30) -- let it finish again for the steps below
assert(btn("PAUSE", 2).disabled, "done again")
assert(#BUFFS == 1, "and back in the buff bar")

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

-- Alt-drag ignores the game's interface lock; resizing follows it (below)
assert(PANEL.opts.respectInterfaceLock == false)

-- hide via HIDE, then show again from the ribbon window
btn("HIDE").action(); logic()
assert(rowsShown() == 0 and db["persistent-timers-overlay"].visible == false, "hidden")
layerSub({ component = comp() })
local toggle; for _, a in ipairs(VIEW.added) do if a.IsSelected and a.sel.overlay ~= nil then toggle = a end end
assert(toggle:IsSelected("overlay") == false)
toggle:click("overlay"); logic()
assert(rowsShown() == 1, "shown again from ribbon")
-- resize the overlay from its edge: rows lay out again, the time stays centred
assert(PANEL.opts.resizable and PANEL.opts.minHeight == PANEL.opts.maxHeight and PANEL.opts.minWidth == 180, "resizable, width only, 180 at least")
PANEL:SetSize(400, PANEL.opts.height); logic()
local menuBtn = btn("MENU")
local inner = 400 - 8 - 8
assert(menuBtn.root.x == 4 + inner - 2 * 20 - 2 - 4 + 22, "buttons follow the right edge: " .. tostring(menuBtn.root.x))
-- the countdown cell is as wide as its text (mock font: 7 px a character) + 8, at
-- least "00:00" wide, and stays centred
local timeCell; for _, k in ipairs(PANEL.content.kids) do for _, t in ipairs(k.kids) do
  if type(t.content) == "string" and (t.content:find("%d:%d") or t.content == "PAUSED" or t.content == "DONE") then timeCell = t end end end
assert(timeCell, "a countdown cell")
local expectW = math.max(#timeCell.content, 5) * 7 + 8
assert(timeCell.width == expectW and timeCell.x == inner // 2 - expectW // 2,
  "countdown sized to its text and centred: " .. timeCell.width .. " for " .. timeCell.content)
assert(db["persistent-timers-overlay"].width ~= 400, "not saved mid-drag")
ticks(25)
assert(db["persistent-timers-overlay"].width == 400, "width saved once the edge is still")
-- a click on the overlay's frame closes the menu too
btn("MENU").action(); logic()
PANEL.root.hooks[ui.Hook.ONCLICK](); logic()
assert(not objs[MENU], "frame click closes the menu")
VIEW:find("Reset position and size").fn(); logic()
assert(PANEL.opts.x == 60 and PANEL.opts.y == 60 and PANEL.opts.width == 300, "position and width reset")
-- the plugin window can hide the overlay's header: rows move up, add/hide go
local header; for _, a in ipairs(VIEW.added) do if a.IsSelected and a.sel.header ~= nil then header = a end end
-- the header and height checkboxes: an info icon after each carries what it does
local function iconAfter(box) for i, a in ipairs(VIEW.added) do if a == box then local n = VIEW.added[i + 1]; return n and n.sprite and n.o.inline and n end end end
assert(header.choices[1].tooltip == nil and iconAfter(header) and iconAfter(header).o.tooltip:find("^The TIMERS title"), "header: tooltip on its info icon")
local heightBoxTip; for _, a in ipairs(VIEW.added) do if a.IsSelected and a.sel.height ~= nil then heightBoxTip = a end end
assert(heightBoxTip.choices[1].tooltip == nil and iconAfter(heightBoxTip).o.tooltip:find("^On: Drag"), "height: tooltip on its info icon")
local showOnly; for _, a in ipairs(VIEW.added) do if a.IsSelected and a.sel.overlay ~= nil then showOnly = a end end
-- the layouts explained on an info icon after the "Layout:" label, not on the choices;
-- Compact on its own info icon
local layoutLabel, layoutChoice, compactBoxTip; for _, a in ipairs(VIEW.added) do
  if a.content == "Layout:" then layoutLabel = a elseif a.GetSelectedValue then layoutChoice = a
  elseif a.IsSelected and a.sel.compact ~= nil then compactBoxTip = a end end
assert(iconAfter(layoutLabel) and iconAfter(layoutLabel).o.tooltip:find("^%- List") and iconAfter(layoutLabel).o.offsetY == (24 - 17) // 2
  and layoutChoice.o.tooltip == nil and layoutLabel.o.columnGap == 4, "layout: tooltip on the label's info icon (close after it), not the choices")
assert(compactBoxTip.choices[1].tooltip == nil and iconAfter(compactBoxTip).o.tooltip:find("^Smaller timers"), "compact: tooltip on its info icon")
assert(not iconAfter(showOnly), "no icon after Show timers overlay")
assert(header:IsSelected("header") == true, "header shown by default")
header:click("header"); logic()
assert(db["persistent-timers-overlay"].showHeader == false, "saved")
assert(not btn("PLUS") and not btn("HIDE"), "no add/hide buttons without the header")
-- the interface is unlocked (the mock's default): a thin bar along the top,
-- inside the frame (as the game's own interfaces show), with the frame's edges
-- under it, to drag it by; the rows start under it
local function titleBar()
  local fill, edge, extra
  for _, k in ipairs(PANEL.dock.container.kids) do
    if k.fill == true and k.rgba == 0x402816FF then fill = k end
    if k.spriteID == 18196 then edge = k end
    if k.spriteID == 18197 then extra = k end
  end
  assert(not extra, "one border under the bar, not two")
  return fill and edge and { fill = fill, edge = edge }
end
local bar = titleBar()
assert(bar and bar.fill.y == 0 and bar.fill.height == 9 and bar.fill.width == PANEL.width - 8, "thin bar while unlocked")
assert(bar.edge.y == 9 and bar.edge.height == 4 and bar.edge.isTiling, "the frame's top edge under it")
assert(PANEL.dock.scroll.root.y == 13 and btn("MENU").root.y == 4 + 4, "rows under it: " .. btn("MENU").root.y)
-- the game's little X over the frame's top-right corner, flush with it, as on the
-- game's own bars (on the plugin layer: the frame would clip it); the drag area
-- stops short of it
local function barClose()
  for _, k in ipairs(LAYER.kids) do
    if (k.spriteID == 18444 or k.spriteID == 18445) and not k.dead then return k end
  end
end
local x = barClose()
assert(x and x.width == 12 and x.height == 12 and x.x == PANEL.root.x + PANEL.width - 12
  and x.y == PANEL.root.y, "X over the top-right corner: " .. tostring(x and x.x) .. "," .. tostring(x and x.y))
assert(x.clickthrough == false and x.hooks[ui.Hook.ONCLICK], "it takes clicks")
x.hooks[ui.Hook.ONMOUSEOVER](x); assert(x.spriteID == 18445, "hover sprite")
x.hooks[ui.Hook.ONMOUSELEAVE](x); assert(x.spriteID == 18444, "and back")
local barDrag; for _, k in ipairs(LAYER.kids) do if not k.dead and k.hooks and k.hooks[ui.Hook.ONHOLD] and k.hooks[ui.Hook.ONRELEASE] then barDrag = k end end
assert(barDrag.x + barDrag.width == x.x - 2 and barDrag.height == 13, "drag area clear of the X: " .. barDrag.width)
assert((x.front or 0) > (barDrag.front or 0), "the X raised over the drag layer")
-- clicked: hides the overlay, as the header's hide button does (next tick)
x.hooks[ui.Hook.ONCLICK](x, 0, 0)
assert(objs[PANEL], "not destroyed inside its own click")
logic()
assert(db["persistent-timers-overlay"].visible == false and not objs[PANEL], "hidden")
assert(showOnly:IsSelected("overlay") == false, "the plugin window's box follows")
showOnly:click("overlay"); logic()
assert(barClose(), "shown again, with its X")
local unlockedH = PANEL.opts.height
var.VarPlayer.TOPLEVEL_V2_CUSTOMIZATION_LOCK = { value = 1 }
ticks(25)
assert(not titleBar() and not barClose() and PANEL.dock.scroll.root.y == 0, "no bar (nor X) while locked")
assert(PANEL.opts.height == unlockedH - 13 and btn("MENU").root.y == 4 + 4, "first row near the top: " .. PANEL.opts.height)
var.VarPlayer.TOPLEVEL_V2_CUSTOMIZATION_LOCK = nil
ticks(25)
assert(titleBar(), "unlocked again: the bar is back")
header:click("header"); logic()
assert(btn("PLUS") and btn("MENU").root.y == 4 and PANEL.dock.scroll.root.y == 26, "header back")

-- the plugin window shows a test popup at the saved spot, and resets it
-- popup duration: a whole number >= 0; anything else is refused with a message
local secs; for _, a in ipairs(VIEW.added) do if a.GetText and a.text == "5" then secs = a end end
assert(secs, "duration field shows the default 5")
local secsIcon; for i, a in ipairs(VIEW.added) do if a == secs then secsIcon = VIEW.added[i + 1] end end
assert(secs.o.tooltip == nil and secsIcon and secsIcon.sprite and secsIcon.o.inline
  and secsIcon.o.tooltip:find("0 keeps a popup open") and secsIcon.root.spriteID == id.Sprite.RS3_ICON_INFO_21PX_2
  and secsIcon.o.offsetY == (30 - 17) // 2, "0 explained on an info icon right of the field, not on the field")
secs.text = "-2"; secs.o.onChange(secs); logic()
assert(db["persistent-timers-overlay"].popupSeconds ~= -2, "negative refused")
local errText; for _, a in ipairs(VIEW.added) do if type(a.content) == "string" and a.content:find("whole number") then errText = a end end
assert(errText and errText.rgba == 0xFF6A5AFF, "error shown in the label, in red")
secs.text = "0"; secs.o.onChange(secs); logic()
assert(db["persistent-timers-overlay"].popupSeconds == 0 and errText.content == "Close popups after (seconds):" and errText.rgba ~= 0xFF6A5AFF, "0 accepted, label back")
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
-- ...nor does one reset with nothing to draw on
LAYER_GONE = true
VIEW:find("Reset popup position").fn(); logic()
LAYER_GONE = false
VIEW:find("Show test popup").fn(); logic()
assert(POPUP.opts.title == "TIMER FINISHED", "reset without a layer drops the names: " .. POPUP.opts.title)
POPUP:Close(); logic()

-- two Save clicks in one tick add one timer, not two
local countBefore = #db["persistent-timers"]
VIEW:find("Add timer").fn(); logic()
local ff = fieldsOf(WINDOW); ff[3].text = "5"
WINDOW:find("Add timer").fn(); WINDOW:find("Add timer").fn(); logic()
assert(#db["persistent-timers"] == countBefore + 1, "one timer added: " .. #db["persistent-timers"] - countBefore)
logic()

-- the plugin window closed by the client: refresh leaves its dead parts alone,
-- going by the interface id read at mount (its components aren't asked again)
local windowLayer = comp(); windowLayer.interfaceID = 77
layerSub({ component = windowLayer })
local summaryText = VIEW.added[2]
DEAD[77] = true
summaryText.content = "untouched"
ticks(25)
assert(summaryText.content == "untouched", "no writes to a closed plugin window")
-- nor a deferred callback queued as it closed (the seconds field submits on focus loss)
local closedSeconds; for _, a in ipairs(VIEW.added) do if a.GetText then closedSeconds = a end end
closedSeconds.text = "7"; closedSeconds.o.onChange(); logic()
assert(db["persistent-timers-overlay"].popupSeconds ~= 7, "closed window's field not read")
DEAD[77] = nil
objs[VIEW] = nil -- the client unloaded it; the plugin forgot it rather than destroying it
for _, a in ipairs(VIEW.added) do if a.pick and a.GetValue then objs[a] = nil end end -- its pickers with it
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
  { name = "short", length = 600, remaining = 100, sound = "CHEEVO_ACHIEVEMENT_COMPLETE_SOUND_V3", notify = true },
  { name = "held", length = 600, remaining = 300, paused = true },
  { name = "other", length = 600, remaining = 50, sound = "CHEEVO_ACHIEVEMENT_COMPLETE_SOUND_V3", notify = true },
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
-- "short" and "other" both finished while away, both with the same alarm: it plays once, one popup with both
assert(L()[2].remaining == 0 and L()[4].remaining == 0, "both finished while away")
assert(played[#played] == "#11" and #played == before + 1, "the shared alarm plays once: " .. (#played - before))
assert(popupShows("short") and popupShows("other") and POPUP.opts.title == "TIMERS FINISHED", "one popup listing both")
assert(L()[3].remaining == 300, "paused timer untouched")
-- the minute changes 0.5 s later: exactly 660 s have now passed since the save
setMinute(M0 + 11); ticks(25)
assert(math.abs(L()[1].remaining - (1000 - 660)) < 1e-3, "missed seconds added: " .. L()[1].remaining)
PluginShutdown()
assert(math.abs(tonumber(db["persistent-timers-clock"].wall) - (M0 + 11) * 60) < 1e-6, "save time kept exactly (a 32-bit float would round it to 128 s)")
local rawLong = rawget(db, "persistent-timers-saved").timers[1]
assert(type(rawLong.endsAt) == "string" and math.abs(tonumber(rawLong.endsAt) - (M0 * 60 + 1000)) < 1e-6 and rawLong.remaining == nil,
  "a running timer is saved by its end time, exactly: " .. tostring(rawLong.endsAt))
print("OK: catch-up after time away")

-- clock not readable at load: the timer waits, then catches up on the first tick
db["persistent-timers"] = { { name = "x", length = 3600, remaining = 1000 } }
db["persistent-timers-clock"] = { wall = M0 * 60 }
setMinute(nil)
dofile("main.lua")
assert(db["persistent-timers"][1].remaining == 1000, "nothing to go on at load")
local function overlayText(s)
  local function walk(c)
    for _, k in ipairs(c.kids or {}) do
      if k.content == s or walk(k) then return true end
    end
  end
  return walk(PANEL.content)
end
assert(overlayText("WAITING") and overlayText("Checking the time..."), "the timer waits; the overlay says why")
setMinute(M0 + 5); logic()
assert(math.abs(db["persistent-timers"][1].remaining - (1000 - 300)) < 1e-6, "caught up on the first tick: " .. db["persistent-timers"][1].remaining)
PluginShutdown()
print("OK: catch-up when the clock arrives after load")

-- missing alarms: one no longer in the list, one the game no longer has. Both play
-- the fallback (once, shared with a None timer's popup), and the editor says so
REMOVED_SOUNDS.LEVEL_UP_SPARKLE = true
db["persistent-timers"] = {
  { name = "gone", length = 600, remaining = 600, sound = "DOG_BARK_1", notify = true },
  { name = "removed", length = 600, remaining = 600, sound = "LEVEL_UP_SPARKLE" },
  { name = "quiet", length = 600, remaining = 600, sound = "", notify = true },
}
db["persistent-timers-clock"] = { wall = M0 * 60 }
setMinute(M0 + 1) -- a minute on (one in the save's own minute would wait for a change)
dofile("main.lua")
local Sound2 = require("src/sound")
assert(Sound2.isMissing("DOG_BARK_1") and Sound2.isMissing("LEVEL_UP_SPARKLE") and not Sound2.isMissing(""), "missing: not listed, or not in the game")
for _, e in ipairs(Sound2.comboEntries("")) do assert(e.label ~= "Level up sparkle", "a sound the game dropped isn't offered") end
btn("MENU").action(); logic()
MENU:find("Edit").fn(); logic()
local mcombo; for _, a in ipairs(WINDOW.added) do if a.GetSelectedID then mcombo = a end end
assert(mcombo.o.entries[1].label == "Missing: DOG_BARK_1" and mcombo.o.entries[1].order == 0, "a Missing entry first: " .. mcombo.o.entries[1].label)
assert(mcombo:GetSelectedID() == Sound2.MISSING_ID, "and selected")
local note; for _, a in ipairs(WINDOW.added) do if type(a.content) == "string" and a.content:find("no longer available") then note = a end end
assert(note and note.content:find("Achievement", 1, true), "the editor says it's missing and what plays instead: " .. tostring(note and note.content))
for _, i in ipairs(INSTANCES) do i.playing = false end
mcombo:pick(Sound2.MISSING_ID); logic()
assert(playingNames() == "#11", "previewing the Missing entry plays the fallback (Achievement): " .. playingNames())
for _, i in ipairs(INSTANCES) do i.playing = false end
WINDOW:find("Save").fn(); logic()
assert(L()[1].sound == "DOG_BARK_1", "saving without a new pick keeps the key")
before = #played
ticks(600 * 50 + 30)
-- the two missing alarms share the fallback; None's popup makes no sound of its own
assert(#played == before + 1 and played[#played] == "#11", "all three finish: the fallback plays once: " .. (#played - before))
-- the fallback the game no longer has is skipped for the next; with none left, nothing plays
REMOVED_SOUNDS.CHEEVO_ACHIEVEMENT_COMPLETE_SOUND_V3 = true
assert(Sound2.alarmID("DOG_BARK_1") == 99 and Sound2.fallbackLabel() == "Info popup (Archaeology)", "next fallback: Info popup")
REMOVED_SOUNDS.ARCH_INFO_POPUP = true; REMOVED_SOUNDS.MTX91_CHALLENGE_GEMS_WIN = true
assert(Sound2.alarmID("DOG_BARK_1") == nil and Sound2.fallbackLabel() == nil, "no fallback left: silent")
REMOVED_SOUNDS.CHEEVO_ACHIEVEMENT_COMPLETE_SOUND_V3 = nil; REMOVED_SOUNDS.ARCH_INFO_POPUP = nil; REMOVED_SOUNDS.MTX91_CHALLENGE_GEMS_WIN = nil
-- picking a real sound replaces it; the Missing entry is gone next time
btn("MENU").action(); logic()
MENU:find("Edit").fn(); logic()
for _, a in ipairs(WINDOW.added) do if a.GetSelectedID then mcombo = a end end
mcombo:pick(2); logic()
WINDOW:find("Save").fn(); logic()
assert(L()[1].sound == Sound2.keyForIndex(2), "replaced")
btn("MENU").action(); logic()
MENU:find("Edit").fn(); logic()
for _, a in ipairs(WINDOW.added) do if a.GetSelectedID then mcombo = a end end
assert(mcombo.o.entries[1].label == "None" and mcombo:GetSelectedID() == 2, "no Missing entry once replaced")
WINDOW:find("Cancel").fn(); logic()
-- a placeholder number for an unknown name (if the client answers with -1) is missing too
SOUND_OVERRIDES.CHURCH_BELL = -1
assert(Sound2.isMissing("CHURCH_BELL") and Sound2.alarmID("CHURCH_BELL") == 11, "-1 is not a sound")
SOUND_OVERRIDES.CHURCH_BELL = nil
-- dev plugins get a test entry the game doesn't have, listed anyway, to try this in the client
local testKey = Sound2.SOUNDS[#Sound2.SOUNDS].key
local function listed() for _, e in ipairs(Sound2.comboEntries("")) do if e.label:find("^Test: missing") then return true end end end
assert(not listed(), "no test entry when published")
Plugin.RemoteID = -5
assert(listed() and Sound2.isMissing(testKey), "dev plugin: the test entry, a missing sound")
Plugin.RemoteID = nil
PluginShutdown()
REMOVED_SOUNDS.LEVEL_UP_SPARKLE = nil
print("OK: missing alarms")

-- a popup with alarm None is silent: the popup plays no sound of its own
db["persistent-timers"] = { { name = "hush", length = 600, remaining = 1, sound = "", notify = true } }
db["persistent-timers-clock"] = { wall = M0 * 60 }
setMinute(M0 + 1) -- a minute on (one in the save's own minute would wait for a change)
dofile("main.lua")
before = #played
ticks(2 * 50)
assert(popupShows("hush") and #played == before, "popup shown, nothing played: " .. (#played - before))
PluginShutdown()

-- with chat access: the exact time from the plugin's own chat line, even with the
-- game clock hidden (its value stale: a minute that ended before the save)
CHAT_OK = true
db["persistent-timers"] = {
  { name = "a", length = 3600, remaining = 1000 },
  { name = "b", length = 600, remaining = 100 },
  { name = "c", length = 600, remaining = 300, paused = true },
  { name = "d", length = 600, remaining = 200, repeats = true }, -- finished while away, into its next round
}
db["persistent-timers-clock"] = { wall = tostring(M0 * 60 + 20) }
setMinute(M0 - 1) -- stale: the clock is hidden
CHAT_TS = M0 * 60 + 20 + 615 -- 10m 15s after the save
local logBefore = #CHATLOG
dofile("main.lua")
assert(#CHATLOG == logBefore, "nothing in chat until the next update")
assert(overlayText("Checking the time...") and overlayText("WAITING"), "waiting for the chat line's time")
logic()
assert(#CHATLOG == logBefore + 1, "one chat line")
assert(CHATLOG[#CHATLOG] == "[Persistent Timers] Away 10m 15s: 3 timers counted down, 2 finished.",
  "the line is rewritten into a summary: " .. CHATLOG[#CHATLOG])
local live = LIVE["persistent-timers"]
assert(math.abs(live[1].remaining - (1000 - 615 - 0.02)) < 1e-3, "exact catch-up (then one tick): " .. live[1].remaining)
assert(not overlayText("Checking the time...") and not overlayText("WAITING"), "the notice goes once the time is known")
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

-- an unusable timestamp: say so, and wait for the game clock (hidden: the time is unknown)
db["persistent-timers"] = { { name = "a", length = 3600, remaining = 1000 } }
db["persistent-timers-clock"] = { wall = tostring(M0 * 60 + 20) }
CHAT_TS = 0
dofile("main.lua"); logic()
assert(CHATLOG[#CHATLOG]:find("Couldn't read the time"), "fallback line: " .. CHATLOG[#CHATLOG])
ticks(2)
assert(overlayText("WAITING") and overlayText("Time unknown: show the game clock"), "no catch-up from a bad timestamp: time unknown")
local waitingPause; for _, b in ipairs(buttons) do if objs[b] and b.sprite == "PAUSE" then waitingPause = b end end
assert(waitingPause and waitingPause.disabled, "a waiting timer's pause is greyed out")
-- the game clock shown again: it moves on, and the timer settles from its end time
setMinute(M0 + 5); ticks(25)
assert(overlayText("12:00") and not overlayText("Time unknown: show the game clock"),
  "settled once the clock changes: 1000 + 20 - 300 s left")
local settledPause; for _, b in ipairs(buttons) do if objs[b] and b.sprite == "PAUSE" then settledPause = b end end
assert(settledPause and not settledPause.disabled, "its pause works again once settled")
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
setMinute(M0 - 1) -- the clock hidden (stale: a minute before the save)
logBefore = #CHATLOG
dofile("main.lua"); logic()
assert(#consoleCalls == 2, "not granted again: ppd sticks")
assert(#CHATLOG == logBefore, "without chat access: no chat line")
assert(overlayText("WAITING") and overlayText("Time unknown: show the game clock"),
  "and no chat catch-up: the time is unknown at once (the clock's reading is before the save)")
-- restarted, it counts from now: nothing waits any more, so the notice goes
btn("MENU").action(); logic()
MENU:find("Restart").fn(); logic(); ticks(2)
assert(not overlayText("WAITING") and not overlayText("Time unknown: show the game clock"),
  "the notice goes once nothing waits for the time")
PluginShutdown()

Plugin.RemoteID = nil
ExecuteConsoleCommand = nil
CHAT_OK = false
print("OK: exact catch-up from a chat line")

-- reloaded in the save's own minute, no chat: that reading might be kept from a clock
-- hidden then, so the timers wait ("checking") until the minute changes
db["persistent-timers"] = { { name = "q", length = 600, remaining = 300 } }
db["persistent-timers-clock"] = { wall = tostring(M0 * 60 + 20) }
setMinute(M0)
dofile("main.lua")
layerSub({ component = comp() }) -- the plugin window
ticks(60 * 50)
assert(overlayText("WAITING") and overlayText("Checking the time..."), "same minute as the save: still checking")
local function summary() for _, a in ipairs(VIEW.added) do if type(a.content) == "string" and a.content:find("finished%.$") then return a.content end end end
assert(summary() == "1 timer: 0 running, 1 waiting, 0 finished.", "the plugin window counts it as waiting: " .. tostring(summary()))
ticks(6 * 50)
assert(overlayText("Time unknown: show the game clock"), "no change after a minute: unknown")
setMinute(M0 + 1); ticks(25)
assert(overlayText("03:54") and not overlayText("WAITING"), "settled: the save plus the 66 s of ticks is past the minute's start: 300 - 66 s left")
assert(summary() == "1 timer: 1 running, 0 finished.", "running once settled: " .. tostring(summary()))
PluginShutdown()
print("OK: a reading in the save's own minute waits")

-- overlay layouts: list and cards, each normal or compact, picked in the plugin window
db["persistent-timers"] = {
  { name = "one", length = 3600, remaining = 600 },
  { name = "two", length = 3600, remaining = 1200, paused = true },
  { name = "three", length = 3600, remaining = 1800 },
  { name = "four", length = 3600, remaining = 2400 },
  { name = "five", length = 3600, remaining = 3000 },
}
db["persistent-timers-overlay"] = { x = 40, y = 120, width = 300, visible = true, layout = "multi" } -- old name: not supported
db["persistent-timers-clock"] = nil
dofile("main.lua")
layerSub({ component = comp() })
local layoutRadio; for _, a in ipairs(VIEW.added) do if a.GetSelectedValue then layoutRadio = a end end
local compactBox; for _, a in ipairs(VIEW.added) do if a.IsSelected and a.sel.compact ~= nil then compactBox = a end end
assert(layoutRadio and layoutRadio:GetSelectedValue() == "list", "layout choice in the plugin window: the old 'multi' falls back to List")
assert(layoutRadio.o.inline and #layoutRadio.choices == 2 and layoutRadio.choices[1].text == "List"
  and layoutRadio.choices[2].text == "Cards", "two radio buttons side by side")
assert(compactBox and compactBox:IsSelected("compact") == false and db["persistent-timers-overlay"].compact ~= true, "not compact by default")
-- the max columns slider: 1 to 10 (the default), live for the list
local columnSlider; for _, a in ipairs(VIEW.added) do if a.o and a.o.min == 1 and a.o.max == 10 then columnSlider = a end end
local columnLabel; for _, a in ipairs(VIEW.added) do if type(a.content) == "string" and a.content:find("^Max columns:") then columnLabel = a end end
assert(columnSlider and columnSlider:GetValue() == 10 and columnSlider.o.step == 1, "max columns slider, at 10")
assert(columnLabel.content == "Max columns: 10" and columnSlider.disabled == false, "labelled; enabled for the list")
-- the descriptions under the controls in a muted colour; labels and values in the default
local hints = 0
for _, a in ipairs(VIEW.added) do
  if type(a.content) == "string" and (a.content:find("^Unlock the game's interface") or a.content:find("^When enabled, alarms")
      or a.content:find("^Timers keep counting") or a.content:find("^Drag a popup")) then
    assert(a.o and a.o.colour == 0x8E8E8EFF and a.o.font == id.Font.MUSEO_SANS_11PT_REGULAR, "muted, smaller: " .. a.content)
    hints = hints + 1
  end
end
assert(hints == 4 and not columnLabel.o, "four descriptions muted; the column label isn't")
-- what it does: on the game's info icon just after its label's text; not on the
-- label (the icon has it) or the slider (its tooltip would only show between its parts)
assert(columnSlider.o.tooltip == nil, "no tooltip on the slider itself")
local infoIcon; for _, k in ipairs(VIEW.content.kids) do if k.spriteID == id.Sprite.RS3_ICON_INFO_21PX_2 then infoIcon = infoIcon or k end end -- the first: column width's
assert(infoIcon and infoIcon.width == 17, "info icon, a little smaller than 21 px")
local function tipOn(target) for _, t in ipairs(TIPS) do if t.target == target and objs[t] then return t end end end
assert(tipOn(infoIcon) and tipOn(infoIcon).text:find("^List only"), "its tooltip")
assert(tipOn(infoIcon).parent == VIEW.content and not tipOn(columnLabel), "on the icon only, not the label")
local iconX = infoIcon.x
assert(iconX and iconX > (columnLabel.x or 0), "after the label's text")
assert(PANEL.opts.maxWidth == nil, "no max width of our own (PrettyUI stops at the screen edge)")
-- the header's layout icon: a menu of the two layouts, the current one greyed out, and Compact
local layoutIcon = btn("LIST_LAYOUT")
assert(layoutIcon and layoutIcon.tooltip.text:find("%- List") and layoutIcon.tooltip.text:find("Compact: Smaller"),
  "layout icon with the layouts and Compact in its tooltip")
layoutIcon.action(); logic()
assert(objs[MENU] and #MENU.added == 3 and MENU.added[1].label == "List" and MENU.added[1].disabled
  and not MENU.added[2].disabled and MENU.added[3].sel.compact == false, "layout menu: two choices, current greyed, Compact off")
assert(MENU.opts.x == 40 + 4 + layoutIcon.root.x + 20 - 150 and MENU.opts.y == 120 + 4 + 2 + 20 + 2, "under the icon")
layoutIcon.action(); logic()
assert(not objs[MENU], "the icon closes it again")
btn("LIST_LAYOUT").action(); logic()
MENU:find("Cards").fn(); logic()
assert(db["persistent-timers-overlay"].layout == "cards" and btn("GRID_LAYOUT") and not btn("LIST_LAYOUT"),
  "chosen from the header; the icon shows the grid")
assert(layoutRadio:GetSelectedValue() == "cards", "the plugin window's choice follows: " .. tostring(layoutRadio:GetSelectedValue()))
assert(columnSlider.disabled == true, "the columns slider greys out for other layouts")
btn("GRID_LAYOUT").action(); logic()
MENU:find("List").fn(); logic()
assert(db["persistent-timers-overlay"].layout == "list" and columnSlider.disabled == false, "and back")
-- the cells, with y measured in the frame (the scroll area starts under the header)
local function cells()
  local out = {}
  for _, k in ipairs(PANEL.content.kids) do if k.kids and #k.kids >= 4 then
    out[#out + 1] = setmetatable({ y = k.y + PANEL.dock.scroll.root.y }, { __index = k }) end end
  return out
end
-- two columns: at 300 wide there's room for one (two of 140 are under 160);
-- widened to 500, two 240-wide columns, filled along each line
local c = cells()
assert(#c == 5 and c[1].x == 4 and c[5].x == 4 and c[1].width == 284, "one full-width column")
columnSlider:SetValue(2); logic()
assert(columnLabel.content == "Max columns: 2", "label follows: " .. columnLabel.content)
assert(infoIcon.x < iconX, "the icon follows the shorter text")
c = cells()
assert(#c == 5 and c[1].x == 4 and c[5].x == 4 and c[5].y == 26 + 4 * 32, "one column while narrow")
assert(db["persistent-timers-overlay"].columns ~= 2, "not saved mid-slide")
ticks(25)
assert(db["persistent-timers-overlay"].columns == 2, "saved once the slider is still")
local beforeMulti = PANEL
-- dragged wider: the height follows the fewer lines at once, mid-drag, and no
-- rebuild is needed once it settles
PANEL.dockResize.dragState = {}
PANEL:SetSize(500, PANEL.opts.height); logic()
local fitted = 26 + (3 * 28 + 2 * 4) + 4 + 8
assert(PANEL == beforeMulti and PANEL.height == fitted and PANEL.minHeight == fitted and PANEL.maxHeight == fitted
  and PANEL.dockResize.minHeight == fitted, "height follows the width mid-drag: " .. tostring(PANEL.height))
assert(PANEL.dock.scroll.contentHeight == fitted - 26 - 8, "content height follows: " .. tostring(PANEL.dock.scroll.contentHeight))
PANEL.dockResize.dragState = nil; ticks(27)
assert(PANEL == beforeMulti, "no rebuild once it settles")
c = cells()
assert(c[1].width == 240 and c[1].x == 4 and c[2].x == 4 + 244 and c[2].y == 26, "first line: timers 1 and 2")
assert(c[3].x == 4 and c[3].y == 26 + 32 and c[4].x == 4 + 244 and c[5].x == 4 and c[5].y == 26 + 2 * 32,
  "then 3-4, then 5: " .. c[4].x)
assert(PANEL.height == fitted, "height fits three lines: " .. PANEL.height)
assert(rowsShown() == 5 and btn("PAUSE"), "column rows keep their buttons")
-- dragged narrower again: one column, five lines, and the height grows with it
PANEL.dockResize.dragState = {}
PANEL:SetSize(300, PANEL.height); logic()
assert(PANEL == beforeMulti and PANEL.height == 26 + (5 * 28 + 4 * 4) + 4 + 8, "taller mid-drag: " .. PANEL.height)
PANEL.root.y = 50 -- as if PrettyUI had pushed it up to keep it on screen
PANEL:SetSize(500, PANEL.height); logic()
assert(PANEL.root.y == 120, "shorter again: back down where it was put: " .. PANEL.root.y)
PANEL.dockResize.dragState = nil; ticks(27)
assert(PANEL == beforeMulti and PANEL.height == fitted, "and back")
columnSlider:SetValue(1); logic()
c = cells()
assert(c[5].x == 4 and c[1].width == 484 and columnLabel.content == "Max columns: 1", "one column again")
ticks(25)
assert(db["persistent-timers-overlay"].columns == 1, "one column saved")
PANEL:SetSize(300, PANEL.opts.height); ticks(27) -- back to 300 for the rest

-- cards: each as wide as its name and buttons need, 110 at least (these short
-- names): two per line in 284 (300 less frame and padding)
layoutRadio:SetSelectedValue("cards"); logic()
assert(db["persistent-timers-overlay"].layout == "cards", "layout saved")
c = cells()
assert(#c == 5, "five cards: " .. #c)
assert(c[1].x == 4 and c[1].y == 26 and c[2].x == 4 + 114 and c[2].y == 26 and c[3].x == 4 and c[3].y == 26 + 48,
  "two cards per line: " .. c[2].x .. "," .. c[3].y)
assert(c[1].width == 110 and c[1].height == 44, "card size")
assert(PANEL.opts.height == 26 + (3 * 44 + 2 * 4) + 4 + 8, "height fits three lines: " .. PANEL.opts.height)
assert(rowsShown() == 5 and btn("PAUSE") and btn("PLAY"), "cards keep their pause and menu buttons")
-- buttons stacked on the right: pause / restart by the name, the menu by the countdown
local cardPause, cardMenu = btn("PAUSE"), btn("MENU")
local top = PANEL.dock.scroll.root.y -- buttons are in the scrolling content too
assert(cardPause.root.y + top == c[1].y + 2 and cardMenu.root.y + top == c[1].y + 22 and cardPause.root.x == cardMenu.root.x
  and cardMenu.root.x == c[1].x + 110 - 20 - 4, "card buttons stacked on the right: " .. cardMenu.root.x .. "," .. cardMenu.root.y)
local cardTime, cardName
for _, t in ipairs(c[1].kids) do
  if tostring(t.content):find("%d:%d") then cardTime = t elseif t.content == "one" then cardName = t end
end
assert(cardTime and cardTime.width == 110 - 12 - 20 - 4 and cardName.width == 110 - 12 - 20 - 4,
  "name and countdown both stop at the buttons: " .. tostring(cardTime and cardTime.width))
-- compact cards: pills each as wide as its name (7 px a letter in the mock, plus
-- 4 each side; 40 at least), no buttons; all five on one line at 300
compactBox:click("compact"); logic()
assert(db["persistent-timers-overlay"].compact == true and db["persistent-timers-overlay"].layout == "cards", "compact saved")
c = cells()
assert(#c == 5 and rowsShown() == 0 and not btn("PAUSE"), "pills, no buttons")
assert(c[1].width == 40 and c[3].width == 5 * 7 + 8 and c[4].x == 4 + 40 + 4 + 40 + 4 + 43 + 4 and c[5].x == c[4].x + 44
  and c[5].y == 26, "pills fit their own names: " .. c[3].width .. " " .. c[4].x)
assert(PANEL.opts.height == 26 + 22 + 4 + 8, "height fits one line: " .. PANEL.opts.height)
do
local pillName; for _, t in ipairs(c[3].kids) do if t.content == "three" then pillName = t end end
assert(pillName and pillName.width == 43 - 8, "the longest name shown in full")
end
ticks(25)
local tipOne; for _, t in ipairs(TIPS) do if objs[t] and type(t.text) == "string" and t.text:find("^one: ") then tipOne = t end end
assert(tipOne and tipOne.text:find("left"), "pill tooltip: name and time left: " .. tostring(tipOne and tipOne.text))
local tipTwo; for _, t in ipairs(TIPS) do if objs[t] and type(t.text) == "string" and t.text:find("^two: ") then tipTwo = t end end
assert(tipTwo and tipTwo.text:find("paused"), "paused pill says so")
-- a running one says when it ends (the time is known: the mock game clock), a paused one doesn't
assert(tipOne.text:find(", ends [%w ,]-%d%d:%d%d UTC$") and not tipTwo.text:find("ends"),
  "running pill: its end time: " .. tipOne.text)
-- clicking a pill opens its menu, with Pause (or Resume) first
c[1].hooks[ui.Hook.ONCLICK](); logic()
assert(MENU and objs[MENU] and MENU.added[1].label == "Pause", "pill menu has Pause first")
assert(MENU.opts.x == 40 + 4 + (4 + 40) - 110 and MENU.opts.y == 120 + 4 + 26 + 22 + 2, "menu under the pill")
MENU:find("Pause").fn(); logic()
assert(LIVE["persistent-timers"][1].paused == true, "paused from the pill menu")
c = cells(); c[2].hooks[ui.Hook.ONCLICK](); logic()
assert(MENU.added[1].label == "Resume", "a paused pill offers Resume")
c[2].hooks[ui.Hook.ONCLICK](); logic()
assert(not objs[MENU], "clicking the same pill closes it")
-- narrowed to 220: four pills per line, the fifth wraps, and the height follows
-- mid-drag, with no rebuild
local before = PANEL
PANEL:SetSize(220, PANEL.opts.height); logic()
assert(PANEL == before and PANEL.height == 26 + (2 * 22 + 4) + 4 + 8, "two lines, taller: " .. tostring(PANEL.height))
ticks(26)
assert(PANEL == before, "no rebuild once settled")
c = cells()
assert(c[4].x == 4 + 135 and c[4].y == 26 and c[5].x == 4 and c[5].y == 26 + 26, "the fifth wraps: " .. c[4].x)
-- compact list: 22-high rows in one column, the countdown at the right, no buttons
layoutRadio:SetSelectedValue("list"); logic()
c = cells()
assert(#c == 5 and rowsShown() == 0 and not btn("PAUSE") and c[1].height == 22 and c[1].width == 220 - 16
  and c[2].y == 26 + 26 and c[5].x == 4, "compact rows, one column: " .. c[2].y)
assert(PANEL.opts.height == 26 + (5 * 22 + 4 * 4) + 4 + 8, "height fits five short rows: " .. PANEL.opts.height)
local rowTime, rowName
for _, t in ipairs(c[3].kids) do
  if tostring(t.content):find("%d:%d") then rowTime = t elseif t.content == "three" then rowName = t end
end
assert(rowTime and rowName and rowTime.y == 1 and rowTime.o.alignHorizontal == ui.AlignMode.BOTTOMRIGHT
  and rowTime.x + rowTime.width == c[3].width - 6 and rowName.width == rowTime.x - 6,
  "name, then the countdown right-aligned 6 px in, the name up to it")
c[3].hooks[ui.Hook.ONCLICK](); logic()
assert(MENU and objs[MENU] and MENU.added[1].label == "Pause", "clicking a compact row opens its menu, with Pause")
c[3].hooks[ui.Hook.ONCLICK](); logic()
-- Compact off from the header's menu: full rows with buttons again
btn("LIST_LAYOUT").action(); logic()
assert(MENU.added[3].sel.compact == true, "the menu's Compact is ticked")
MENU.added[3]:click("compact"); logic()
assert(db["persistent-timers-overlay"].compact == false and compactBox:IsSelected("compact") == false and rowsShown() == 5,
  "unticked from the overlay: saved, the plugin window follows, buttons back")
PluginShutdown()
-- a long name: pills stop at 140 px, the name cut to fit
db["persistent-timers"] = { { name = "a very long timer name indeed", length = 3600, remaining = 600 },
  { name = "x", length = 3600, remaining = 600 } }
db["persistent-timers-overlay"] = { x = 40, y = 120, width = 300, visible = true, layout = "cards", compact = true }
dofile("main.lua")
layerSub({ component = comp() })
c = cells()
do
local cut; for _, t in ipairs(c[1].kids) do if type(t.content) == "string" and t.content:find("%.%.%.$") then cut = t end end
assert(c[1].width == 140 and c[2].width == 40 and cut, "140 px at most, the long name cut; the short one its own: " .. c[1].width)
end
PluginShutdown()
-- ...and full cards: the name plus the buttons (36), up to 220; the short one at its 110 least
db["persistent-timers-overlay"] = { x = 40, y = 120, width = 300, visible = true, layout = "cards" }
dofile("main.lua")
layerSub({ component = comp() })
c = cells()
assert(c[1].width == 220 and c[2].width == 110 and c[2].y > c[1].y, "cards: 220 at most, 110 at least: " .. c[1].width)
-- narrowed to 180 (164 inside): the 220 card shrinks to fit, its name cut shorter
PANEL:SetSize(180, PANEL.opts.height); logic()
c = cells()
assert(c[1].width == 164 and c[2].width == 110 and c[1].x == 4, "a card no wider than the overlay: " .. c[1].width)
PluginShutdown()
print("OK: overlay layouts")

-- list, wide: only as many columns as the timers need, stretched to fill
local function multiCells(n, width, columns, compact)
  local list = {}
  for i = 1, n do list[i] = { name = "m" .. i, length = 3600, remaining = 600 } end
  db["persistent-timers"] = list
  db["persistent-timers-overlay"] = { x = 40, y = 120, width = width, visible = true, layout = "list",
    columns = columns or 4, compact = compact }
  dofile("main.lua")
  layerSub({ component = comp() })
  local out = cells()
  PluginShutdown()
  return out
end
local wide = multiCells(3, 1024) -- 4 columns
assert(wide[1].width == (1008 - 2 * 4) // 3 and wide[3].x == 4 + 2 * (wide[1].width + 4), "3 timers: 3 wide columns: " .. wide[1].width)
do
wide = multiCells(5, 1024) -- all 4 columns, filled along each line: 1-4, then 5
local W = (1008 - 3 * 4) // 4
assert(wide[1].width == W and wide[2].x == 4 + W + 4 and wide[2].y == 26 and wide[4].x == 4 + 3 * (W + 4)
  and wide[4].y == 26 and wide[5].x == 4 and wide[5].y == 26 + 32,
  "5 timers: 4 columns, the fifth starts the next line: " .. wide[1].width .. " " .. wide[5].x)
wide = multiCells(4, 1024, 3) -- 3 columns asked for: 1-3, then 4
W = (1008 - 2 * 4) // 3
assert(wide[1].width == W and wide[3].x == 4 + 2 * (W + 4) and wide[3].y == 26
  and wide[4].x == 4 and wide[4].y == 26 + 32, "4 timers in 3 columns: 1-3, then 4: " .. wide[4].x)
wide = multiCells(7, 1024, 3) -- 1-3, 4-6, 7
assert(wide[3].x == 4 + 2 * (W + 4) and wide[3].y == 26 and wide[4].x == 4 and wide[4].y == 26 + 32
  and wide[6].x == 4 + 2 * (W + 4) and wide[6].y == 26 + 32 and wide[7].x == 4 and wide[7].y == 26 + 2 * 32,
  "7 timers in 3 columns: 3, 3, 1")
-- once the columns are full, adding a timer never moves the ones already there
do local six, seven = multiCells(6, 1024, 3), multiCells(7, 1024, 3)
for i = 1, 6 do assert(six[i].x == seven[i].x and six[i].y == seven[i].y, "timer " .. i .. " stays put") end end
end
-- no max width of our own beyond the screen: 1400 is kept, 2000 cut to the 1600 layer
wide = multiCells(8, 1400)
assert(wide[1].width == (1384 - 3 * 4) // 4 and wide[8].y == 26 + 32, "1400 wide: four columns, no more: " .. wide[1].width)
multiCells(1, 2000)
assert(PANEL.opts.width == 1600, "wider than the screen: cut to it: " .. PANEL.opts.width)
assert(db["persistent-timers-overlay"].width == 2000, "but the saved width is kept: " .. tostring(db["persistent-timers-overlay"].width))
-- the columns chosen, sharing the width
wide = multiCells(3, 1024, 1)
assert(wide[1].width == 1008 and wide[3].x == 4, "one column: " .. wide[1].width)
wide = multiCells(3, 1024, 2)
assert(wide[1].width == (1008 - 4) // 2 and wide[2].x == 4 + wide[1].width + 4 and wide[3].x == 4 and wide[3].y == 26 + 32, "two columns: " .. wide[1].width)
-- ...but none under 200: fewer while the overlay is too narrow
wide = multiCells(3, 330, 4)
assert(wide[1].width == 314 and wide[3].x == 4, "two of 155 would be too narrow: one column: " .. wide[1].width)
wide = multiCells(3, 340, 4)
assert(wide[1].width == 160 and wide[2].x == 4 + 164 and wide[3].x == 4, "two of 160 fit: " .. wide[1].width)
-- compact rows go down to 110: three columns at 400
wide = multiCells(3, 400, 4, true)
assert(wide[1].width == (384 - 8) // 3 and wide[3].x == 4 + 2 * (wide[1].width + 4), "compact: three of 125: " .. wide[1].width)

-- Auto-fit width (plugin window): every timer on one line, or as evenly as possible
-- over the fewest lines that fit the 1600-wide screen
local function autoFit(n, layout, columns, name)
  local list = {}
  for i = 1, n do list[i] = { name = name or ("m" .. i), length = 3600, remaining = 600 } end
  db["persistent-timers"] = list
  db["persistent-timers-overlay"] = { x = 1000, y = 120, width = 300, visible = true,
    layout = (layout:gsub("Compact$", "")), compact = layout:find("Compact$") ~= nil, columns = columns or 1 }
  dofile("main.lua")
  layerSub({ component = comp() })
  VIEW:find("Auto-fit width").fn(); logic()
  local saved, out = db["persistent-timers-overlay"], cells()
  assert(PANEL.opts.width == saved.width, "rebuilt at the fitted width")
  PluginShutdown()
  return saved.width, saved.x, out
end
local fw, fx, fc = autoFit(5, "cards")
assert(fw == 5 * 114 - 4 + 16 and fc[5].y == fc[1].y, "cards: five on one line: " .. fw)
assert(fx == 1000, "fits where it is: not moved: " .. fx)
fw, fx, fc = autoFit(5, "cardsCompact")
assert(fw == 5 * 44 - 4 + 16 and fc[5].y == fc[1].y and fx == 1000, "compact: pills at their 40 px least, one line: " .. fw)
-- 40 pills don't fit the 1600 screen on one line: the narrowest width for two, 20 each
fw, _, fc = autoFit(40, "cardsCompact")
assert(fw == 20 * 44 - 4 + 16 and fc[20].y == fc[1].y and fc[21].y > fc[1].y and fc[21].x == 4, "compact: two even lines: " .. fw)
-- a list of four columns: short names (168 with the countdown and buttons), and
-- five timers: 1-4 along the first line, then 5
fw, _, fc = autoFit(5, "list", 4)
assert(fw == 4 * 172 - 4 + 16 and fc[1].width == 168 and fc[2].y == fc[1].y and fc[4].x == 4 + 3 * 172
  and fc[5].x == 4 and fc[5].y > fc[1].y, "list: four columns of 168: " .. fw)
fw, fx, fc = autoFit(15, "cards")
assert(fw == 8 * 114 - 4 + 16 and fc[8].y == fc[1].y and fc[9].y > fc[1].y, "15 cards: 8 and 7: " .. fw)
assert(fx == 1600 - fw, "moved left to stay on screen: " .. fx)
local longName = "A rather long timer name"
fw, _, fc = autoFit(2, "list", nil, longName)
local shown; for _, k in ipairs(fc[1].kids) do if k.content == longName then shown = k end end
assert(fw > 300 and fc[1].width == fw - 16 and shown, "one column: the longest name in full: " .. fw)
-- compact list, one column: the name (168 px in the mock), gaps, and the widest
-- countdown ("1h 00:00", 64) at the right: no room for buttons
fw, _, fc = autoFit(2, "listCompact", nil, longName)
do
local full; for _, k in ipairs(fc[1].kids) do if k.content == longName then full = k end end
assert(fw == 6 + 168 + 6 + 64 + 6 + 16 and full, "compact list: the name in full beside the countdown: " .. fw)
end
-- lines that scroll: the scrollbar counts when choosing the lines. On a 1270-wide
-- screen eleven 110-wide cards fit one line (1266), but not with the scrollbar (1284): two
-- lines, 6 and 5
local layerW, layerH = LAYER.width, LAYER.height
LAYER.width, LAYER.height = 1270, 60
fw, _, fc = autoFit(11, "cards")
LAYER.width, LAYER.height = layerW, layerH
assert(fw == 6 * 114 - 4 + 16 + 18 and fc[6].y == fc[1].y and fc[7].y > fc[1].y, "scrollbar included: 6 and 5: " .. fw)
-- greyed out while the overlay is hidden (it measures the overlay as built)
db["persistent-timers"] = { { name = "h", length = 3600, remaining = 600 } }
db["persistent-timers-overlay"] = { x = 40, y = 120, width = 300, visible = false, layout = "cards" }
dofile("main.lua")
layerSub({ component = comp() })
local fitBtn = VIEW:find("Auto-fit width")
local fitIcon; for i, a in ipairs(VIEW.added) do if a == fitBtn then fitIcon = VIEW.added[i + 1] end end
assert(fitBtn.disabled and fitBtn.o.tooltip == nil, "hidden: Auto-fit greyed out; its tooltip is on the info icon")
assert(fitIcon and fitIcon.sprite and fitIcon.o.inline and fitIcon.o.offsetY == (24 - 17) // 2
  and fitIcon.o.tooltip:find("overlay is hidden"),
  "the info icon just right of the button, and while greyed out it says why")
fitBtn.fn(); logic()
assert(db["persistent-timers-overlay"].width == 300, "hidden: nothing fitted")
local showBox; for _, a in ipairs(VIEW.added) do if a.IsSelected and a.sel.overlay ~= nil then showBox = a end end
showBox:click("overlay"); for _ = 1, 30 do logic() end -- shown, then the plugin window's refresh
assert(not fitBtn.disabled and fitIcon.o.tooltip:find("^Size the overlay's width"), "shown: Auto-fit enabled again, the icon says what it does")
PluginShutdown()

-- too many timers for the game window: the overlay is as tall as the window and
-- scrolls, and nothing goes under the scrollbar (18)
local many = {}
for i = 1, 9 do many[i] = { name = "t" .. i, length = 3600, remaining = 600 * i } end
db["persistent-timers"] = many
db["persistent-timers-overlay"] = { x = 40, y = 120, width = 245, visible = true, layout = "list" }
LAYER.height = 250
dofile("main.lua")
layerSub({ component = comp() })
assert(PANEL.opts.scrollable and PANEL.opts.height == 250, "9 rows in the column list: it scrolls: " .. PANEL.opts.height)
c = cells()
assert(c[1].width == 245 - 8 - 8 - 18, "rows clear of the scrollbar: " .. c[1].width)
-- scrolled down, the layout menu still drops from the icon where it now is
PANEL.dock.scroll.scrollY = 30
btn("LIST_LAYOUT").action(); logic()
assert(MENU.opts.y == 120 + 4 + 2 + 20 + 2, "the header doesn't scroll, nor its menu: " .. MENU.opts.y)
MENU:find("Cards").fn(); logic()
-- cards at 245: two 110-wide cards would fit (229), but the scrollbar leaves room for one (211)
assert(PANEL.opts.scrollable, "cards: scroll too")
c = cells()
assert(c[2].x == 4 and c[2].y == 26 + 48, "one card per line beside the scrollbar: " .. c[2].x)
local settled = PANEL
PANEL:SetSize(245, PANEL.opts.height); ticks(27)
assert(PANEL == settled, "a resize to the same width doesn't rebuild")
c = cells()
assert(c[2].x == 4, "and still one per line")
PluginShutdown()
LAYER.height = 900
print("OK: overlay scrollbar")

-- the height fits every timer, up to the game window's height, and follows it
db["persistent-timers"] = many
db["persistent-timers-overlay"] = { x = 40, y = 120, width = 300, visible = true, layout = "list" }
nextMinute() -- past the last save's minute, so the time is known at once (no notice line)
dofile("main.lua")
layerSub({ component = comp() })
local allH = 26 + (9 * 28 + 8 * 4) + 4 + 8
assert(not PANEL.opts.scrollable and PANEL.opts.height == allH, "9 rows all show: " .. PANEL.opts.height)
assert(PANEL.opts.minHeight == allH and PANEL.opts.maxHeight == allH, "not resizable in height")
LAYER.height = 250; ticks(26)
assert(PANEL.opts.scrollable and PANEL.opts.height == 250, "a shorter game window: as tall as it, scrolling")
LAYER.height = 900; ticks(26)
assert(not PANEL.opts.scrollable and PANEL.opts.height == allH, "and back")
-- a window height change that doesn't touch it (taller, nothing cut) rebuilds nothing
local uncut = PANEL
LAYER.height = 1000; ticks(26)
assert(PANEL == uncut, "taller window, all timers already shown: no rebuild")
LAYER.height = 900; ticks(26)
assert(PANEL == uncut, "nor back to 900, still taller than the overlay")
-- fitted, a width resize doesn't save y: it may be where PrettyUI pushed a tall
-- overlay to keep it on screen, not where it was put
PANEL.root.y = 50
PANEL:SetSize(320, PANEL.opts.height); ticks(27)
assert(db["persistent-timers-overlay"].width == 320 and db["persistent-timers-overlay"].y == 120,
  "width saved, y kept: " .. tostring(db["persistent-timers-overlay"].y))
PANEL:SetSize(300, PANEL.opts.height); ticks(27)
-- a wheel turn over a cell's button, or over the cell (the catcher), scrolls the list
WHEELED = 0
assert(btn("MENU").root.hooks[ui.Hook.ONSCROLLWHEEL](btn("MENU").root, 1) == false, "taken by the scroll area")
local catcherNow; for _, k in ipairs(PANEL.content.kids) do if k.hooks and k.hooks[ui.Hook.ONCLICK] and k.hooks[ui.Hook.ONSCROLLWHEEL] and not k.kids[1] then catcherNow = k end end
catcherNow.hooks[ui.Hook.ONSCROLLWHEEL](catcherNow, -1)
assert(WHEELED == 0 and btn("PAUSE").root.hooks[ui.Hook.ONSCROLLWHEEL], "forwarded both ways: " .. WHEELED)
-- the plugin window's "by hand" box: the top and bottom edges set the height
local function heightToggle()
  for _, a in ipairs(VIEW.added) do if a.IsSelected and a.sel.height ~= nil then return a end end
end
local heightBox = heightToggle()
assert(heightBox and heightBox:IsSelected("height") == false, "fitted by default")
heightBox:click("height"); logic()
logic()
assert(db["persistent-timers-overlay"].manualHeight == true, "saved")
assert(db["persistent-timers-overlay"].height == allH, "the height it had is fixed at once: "
  .. tostring(db["persistent-timers-overlay"].height))
assert(PANEL.opts.height == allH and PANEL.opts.scrollable, "starts at the fitted height")
assert(PANEL.opts.minHeight == 26 + 28 + 4 + 8 and PANEL.opts.maxHeight == 900, "one line to the window: " .. PANEL.opts.minHeight)
assert(PANEL.dockResize.handles.n.clickthrough ~= true and PANEL.dockResize.handles.s.clickthrough ~= true,
  "top and bottom edges can be grabbed")
-- dragged shorter: PrettyUI adds the scrollbar; the cells make room straight away
PANEL.dock.scroll.scrollbarVisible = true
PANEL:SetSize(300, 150); logic()
assert(cells()[1].width == 300 - 8 - 8 - 18, "clear of the scrollbar mid-drag: " .. cells()[1].width)
local before = PANEL
ticks(26)
assert(db["persistent-timers-overlay"].height == 150, "height saved once still")
assert(PANEL ~= before and PANEL.opts.height == 150 and PANEL.opts.scrollable, "rebuilt with the scrollbar")
-- pushed up by PrettyUI (kept on screen), then widened by its right edge: that
-- borrowed y isn't saved
PANEL.root.y = 60; logic()
PANEL.dockResize.dragState = {}
PANEL:SetSize(320, 150); logic()
PANEL.dockResize.dragState = nil; ticks(27)
assert(db["persistent-timers-overlay"].width == 320 and db["persistent-timers-overlay"].y == 120,
  "side drag: y kept: " .. tostring(db["persistent-timers-overlay"].y))
-- dragged by its top edge (the bottom stays put): the new y is saved with the height
PANEL.dockResize.dragState = {}
PANEL.root.y = 40
PANEL:SetSize(320, 170); logic()
PANEL.dockResize.dragState = nil; ticks(27)
assert(db["persistent-timers-overlay"].y == 40 and db["persistent-timers-overlay"].height == 170,
  "top edge: y and height saved: " .. tostring(db["persistent-timers-overlay"].y))
PANEL:SetSize(300, 150); ticks(27)
-- kept across sessions, and the box shows it
PluginShutdown()
nextMinute() -- past the save's minute: no "checking" notice line in the height
dofile("main.lua")
layerSub({ component = comp() })
assert(PANEL.opts.height == 150, "height kept: " .. PANEL.opts.height)
VIEW:find("Reset position and size").fn(); logic()
logic()
assert(db["persistent-timers-overlay"].height == allH and PANEL.opts.height == allH, "reset: fitted again, and fixed there")
heightToggle():click("height"); logic()
assert(PANEL.opts.minHeight == PANEL.opts.maxHeight and PANEL.dockResize.handles.n.clickthrough, "off: fitted, width only")
PluginShutdown()
print("OK: overlay height")

-- the countdown re-sizes when its format changes, and the name gets the room back
db["persistent-timers"] = {
  { name = "A rather long timer name here", length = 7200, remaining = 3600.4 },
  { name = "week", length = 7 * 86400, remaining = 3 * 86400 + 3600 },
}
db["persistent-timers-overlay"] = { x = 40, y = 120, width = 300, visible = true, layout = "list" }
db["persistent-timers-clock"] = nil
dofile("main.lua")
layerSub({ component = comp() })
local function cellOf(name)
  for _, k in ipairs(PANEL.content.kids) do
    local nameT, timeT
    for _, t in ipairs(k.kids or {}) do
      if type(t.content) == "string" and t.content:find("^" .. name:sub(1, 3)) then nameT = t end
      if type(t.content) == "string" and (t.content:find("%d:%d") or t.content:find("%dd %dh")) then timeT = t end
    end
    if nameT and timeT then return nameT, timeT end
  end
end
local longName, longTime = cellOf("A rather")
assert(longTime.content == "1h 00:00" and longTime.width == 8 * 7 + 8, "hours: " .. longTime.content .. " " .. longTime.width)
local nameBefore = longName.width
local _, weekTime = cellOf("week")
assert(weekTime.content == "3d 1h" and weekTime.width == 5 * 7 + 8, "over 48 hours: days and hours: " .. weekTime.content)
ticks(50)
longName, longTime = cellOf("A rather")
assert(longTime.content == "59:59" and longTime.width == 5 * 7 + 8, "under an hour: narrower: " .. longTime.content .. " " .. longTime.width)
assert(longName.width > nameBefore and longName.width == (284 // 2) - (43 // 2) - 10, "the name gets the room: " .. longName.width)
PluginShutdown()

-- "Use master volume": the master bus (past the game's sound sliders), saved
db["persistent-timers"] = {}
db["persistent-timers-overlay"] = nil
dofile("main.lua")
layerSub({ component = comp() })
local function masterToggle()
  for _, a in ipairs(VIEW.added) do if a.IsSelected and a.sel.master ~= nil then return a end end
end
local function masterNote()
  for _, a in ipairs(VIEW.added) do if type(a.content) == "string" and a.content:find("even when they are at 100%%") then return a end end
end
local mt = masterToggle()
assert(mt and mt:IsSelected("master") == false and masterNote(), "off by default, and says it's louder")
local snd = require("src/sound")
snd.play("CHEEVO_ACHIEVEMENT_COMPLETE_SOUND_V3")
assert(PLAY_PARAMS == nil, "off: plays as before, no params")
mt:click("master"); logic()
assert(db["persistent-timers-overlay"].masterAlarms == true, "saved")
snd.play("CHEEVO_ACHIEVEMENT_COMPLETE_SOUND_V3")
assert(PLAY_BUS == audio.AudioBus.MASTER and PLAY_VOLUME == nil, "on: the master bus, no volume")
-- a timer finishing plays its alarm there too (not just the editor's preview)
PluginShutdown()
db["persistent-timers"] = { { name = "loud", length = 600, remaining = 1, sound = "LEVEL_UP_SPARKLE" } }
db["persistent-timers-clock"] = nil -- no catch-up at load: it finishes while running
dofile("main.lua")
PLAY_PARAMS, PLAY_BUS = nil, nil
before = #played
ticks(2 * 50)
assert(#played == before + 1 and played[#played] == "#12" and PLAY_BUS == audio.AudioBus.MASTER,
  "finish alarm on the master bus: " .. tostring(PLAY_BUS) .. " " .. (#played - before) .. " " .. tostring(played[#played]))
PluginShutdown()
dofile("main.lua")
layerSub({ component = comp() })
assert(masterToggle():IsSelected("master") == true, "kept after a reload")
snd.play("CHEEVO_ACHIEVEMENT_COMPLETE_SOUND_V3")
assert(PLAY_BUS == audio.AudioBus.MASTER, "and still applied")
masterToggle():click("master"); logic()
snd.play("CHEEVO_ACHIEVEMENT_COMPLETE_SOUND_V3")
assert(PLAY_PARAMS == nil and db["persistent-timers-overlay"].masterAlarms == false, "off again")
PluginShutdown()
for _, i in ipairs(INSTANCES) do i.playing = false end
print("OK: master volume alarms")



-- the interface lock: unlocked, the header (or the title bar) drags the overlay
-- with no Alt; locked, nothing does
local function dragLayer()
  local found
  for _, k in ipairs(LAYER.kids) do if not k.dead and k.hooks and k.hooks[ui.Hook.ONHOLD] and k.hooks[ui.Hook.ONRELEASE] then found = k end end
  return found
end
db["persistent-timers"] = { { name = "d1", length = 3600, remaining = 600 } }
db["persistent-timers-overlay"] = { x = 40, y = 120, width = 300, visible = true }
var.VarPlayer.TOPLEVEL_V2_CUSTOMIZATION_LOCK = nil
dofile("main.lua")
layerSub({ component = comp() })
local d = dragLayer()
assert(d and d.clickthrough == false, "unlocked: a drag layer over the header")
assert(d.x == 40 + 4 and d.y == 120 + 4 and d.height == 26, "on the band: " .. d.x .. "," .. d.y)
assert(d.width == btn("PLUS").root.x - 2 and btn("PLUS").root.x < btn("LIST_LAYOUT").root.x, "up to the header buttons (add, then layout): " .. d.width)
-- a drag: the overlay follows the raw mouse, held on screen, and the spot is saved
MOUSE.x, MOUSE.y = 100, 130
d.hooks[ui.Hook.ONCLICK](d, 50, 6)
MOUSE.x, MOUSE.y = 160, 100
d.hooks[ui.Hook.ONHOLD](d, 0, 0)
assert(PANEL.root.x == 100 and PANEL.root.y == 90, "moved with the mouse: " .. PANEL.root.x .. "," .. PANEL.root.y)
assert(d.x == 0 and d.width == LAYER.width, "the drag layer covers the screen while held")
assert(CLAMPS and CLAMPS > 0, "PrettyUI told where the panel is now")
MOUSE.x, MOUSE.y = -5000, 100
d.hooks[ui.Hook.ONHOLD](d, 0, 0)
assert(PANEL.root.x == 0, "held on screen: " .. PANEL.root.x)
d.hooks[ui.Hook.ONRELEASE](d); logic()
assert(db["persistent-timers-overlay"].x == 0 and db["persistent-timers-overlay"].y == 90, "spot saved")
assert(d.x == 0 + 4 and d.height == 26, "back over the band")
-- an Alt-drag by PrettyUI raises the panel over the drag layer: raised again after
PANEL.dragState = {}; logic()
PANEL.dragState = nil; logic()
assert(d.front == FRONT, "drag layer raised after PrettyUI's drag")
-- PrettyUI moved the panel (Alt-drag, or held on screen): the drag layer follows
PANEL.root.x = 300; logic()
assert(d.x == 300 + 4, "drag layer follows the panel: " .. d.x)
-- locked: no drag layer (and a click on a stale one does nothing)
var.VarPlayer.TOPLEVEL_V2_CUSTOMIZATION_LOCK = { value = 1 }
ticks(25)
assert(not dragLayer() and d.dead, "locked: no drag layer")
assert(not PANEL.opts.resizable and PANEL.opts.respectInterfaceLock == false, "locked: no resizing, but Alt-drag")
local before = PANEL.root.x
d.hooks[ui.Hook.ONCLICK](d, 5, 5); MOUSE.x = MOUSE.x + 50; d.hooks[ui.Hook.ONHOLD](d, 0, 0)
assert(PANEL.root.x == before, "and nothing moves")
var.VarPlayer.TOPLEVEL_V2_CUSTOMIZATION_LOCK = nil
ticks(25)
assert(dragLayer(), "unlocked again")
assert(PANEL.opts.resizable, "unlocked: resizable again")
-- the header's menu drops from the icon; a row's menu from its button, under the header
btn("MENU").action(); logic()
assert(MENU.opts.y == PANEL.root.y + 4 + 26 + 4 + 20 + 2, "row menu under the header: " .. MENU.opts.y)
PluginShutdown()
assert(not dragLayer(), "shutdown removes the drag layer")
assert(not next(CONTEXTS) or not CONTEXTS[PANEL.dock.container], "and the header's tooltip context")
-- header hidden: the drag layer covers the thin bar, inside the frame
db["persistent-timers-overlay"] = { x = 40, y = 120, width = 300, visible = true, showHeader = false }
dofile("main.lua")
layerSub({ component = comp() })
d = dragLayer()
assert(d and d.x == 44 and d.y == 124 and d.width == 300 - 12 - 4 - 2 and d.height == 13, "drag layer on the bar, short of its X: " .. d.width)
MOUSE.x, MOUSE.y = 100, 130
d.hooks[ui.Hook.ONCLICK](d, 60, 5)
MOUSE.x, MOUSE.y = 120, -500
d.hooks[ui.Hook.ONHOLD](d, 0, 0)
assert(PANEL.root.x == 60 and PANEL.root.y == 0, "moved, held on screen: " .. PANEL.root.y)
local movedX; for _, k in ipairs(LAYER.kids) do if k.spriteID == 18444 and not k.dead then movedX = k end end
assert(movedX.x == 60 + 300 - 12 and movedX.y == 0, "the X follows the drag: " .. movedX.x)
d.hooks[ui.Hook.ONRELEASE](d); logic()
assert(d.y == 4 and d.height == 13 and db["persistent-timers-overlay"].y == 0, "back on the bar, spot saved")
-- a release that never arrives (let go outside the game window): once the holds
-- stop, the drag ends and the layer shrinks back over the bar
MOUSE.x, MOUSE.y = 100, 10
d.hooks[ui.Hook.ONCLICK](d, 60, 5)
MOUSE.x = 300; d.hooks[ui.Hook.ONHOLD](d, 0, 0)
assert(d.width == LAYER.width, "dragging: covers the screen")
ticks(20)
assert(d.width == LAYER.width, "still held a moment later")
ticks(10)
assert(d.width == 300 - 12 - 4 - 2 and d.height == 13 and d.x == PANEL.root.x + 4, "no holds: the drag ended, layer back on the bar")
assert(db["persistent-timers-overlay"].x == PANEL.root.x, "and where it got to is saved")
-- PrettyUI hiding the panel (1.4.0, on the world map): the drag layer and the bar's
-- X, which aren't PrettyUI's, hide with it, and come back with it
PANEL.root.hidden = true; logic()
assert(d.hidden and barClose().hidden, "hidden with the panel")
PANEL.root.hidden = false; logic()
assert(not d.hidden and not barClose().hidden, "shown again with it")
PluginShutdown()
print("OK: interface lock and dragging")

-- background opacity: a slider in the plugin window, applied live (no rebuild),
-- saved once it stops, and kept across a reload
db["persistent-timers"] = { { name = "o1", length = 3600, remaining = 600 } }
db["persistent-timers-overlay"] = { x = 40, y = 120, width = 300, visible = true }
dofile("main.lua")
layerSub({ component = comp() })
assert(PANEL.opts.backgroundAlpha == 0.6, "60% by default: " .. tostring(PANEL.opts.backgroundAlpha))
local slider; for _, a in ipairs(VIEW.added) do if a.SetValue and a.o.step then slider = a end end
local label; for _, a in ipairs(VIEW.added) do if type(a.content) == "string" and a.content:find("Background opacity") then label = a end end
assert(slider and slider.value == 60 and slider.o.min == 0 and slider.o.max == 100, "slider at 60")
assert(label and label.content == "Background opacity: 60%", "label: " .. tostring(label and label.content))
local built = PANEL
slider:SetValue(25); logic()
assert(PANEL == built and PANEL.dock.background.alpha == 0.25, "applied live: " .. PANEL.dock.background.alpha)
assert(label.content == "Background opacity: 25%", "label follows")
assert(db["persistent-timers-overlay"].opacity ~= 25, "not saved mid-drag")
slider:SetValue(0); ticks(26)
assert(db["persistent-timers-overlay"].opacity == 0 and PANEL.dock.background.alpha == 0, "saved once still; 0 allowed")
PluginShutdown()
db["persistent-timers-overlay"].opacity = 63
dofile("main.lua")
layerSub({ component = comp() })
local snapped; for _, a in ipairs(VIEW.added) do if a.SetValue and a.o.step then snapped = a.value end end
assert(PANEL.opts.backgroundAlpha == 0.65 and snapped == 65, "a saved 63 reads as the slider's 65")
PluginShutdown()
db["persistent-timers-overlay"].opacity = 140
dofile("main.lua")
layerSub({ component = comp() })
assert(PANEL.opts.backgroundAlpha == 1, "out of range held to 100%: " .. PANEL.opts.backgroundAlpha)
PluginShutdown()
-- the border: shown by default; hidden (the interface locked), it shows again, with
-- the background at least 50%, while Alt is held or the interface is unlocked
db["persistent-timers-overlay"] = { x = 40, y = 120, width = 300, visible = true, opacity = 20 }
var.VarPlayer.TOPLEVEL_V2_CUSTOMIZATION_LOCK = { value = 1 }
dofile("main.lua")
layerSub({ component = comp() })
assert(not PANEL.dock.top.hidden and PANEL.dock.background.alpha == 0.2, "the border shows by default")
for _, a in ipairs(VIEW.added) do if a.IsSelected and a.sel.border ~= nil then a:click("border") end end
logic()
assert(db["persistent-timers-overlay"].showBorder == false and PANEL.dock.top.hidden and PANEL.dock.bottomRight.hidden
  and PANEL.dock.background.alpha == 0.2, "unticked: the frame hidden, the background as set")
ALT = true; logic()
assert(PANEL.dock.top.hidden and PANEL.dock.background.alpha == 0.2, "Alt alone (a game shortcut): still hidden")
PANEL.dockDragLayer.hooks[ui.Hook.ONMOUSEOVER](); logic()
assert(not PANEL.dock.top.hidden and PANEL.dock.top.alpha == 0.35 and PANEL.dock.background.alpha == 0.5,
  "Alt over the overlay: the frame faint, the background at 50%")
ALT = false; logic()
assert(PANEL.dock.left.hidden and PANEL.dock.background.alpha == 0.2, "let go: hidden again")
-- Alt again: the layer's hover isn't reported again, so the mouse's position (at
-- the scale that hover gave) decides
PANEL.root.xyGlobal = { x = PANEL.root.x, y = PANEL.root.y }
MOUSE.x, MOUSE.y = PANEL.root.x + 10, PANEL.root.y + 10
ALT = true; logic()
assert(not PANEL.dock.left.hidden, "Alt again with the mouse still over it: shown")
ALT = false; logic()
MOUSE.x = PANEL.root.x + PANEL.root.width + 50
ALT = true; logic()
assert(PANEL.dock.left.hidden, "Alt again with the mouse elsewhere: hidden")
ALT = false
PANEL.dragState = {}; logic()
assert(not PANEL.dock.top.hidden, "an Alt-drag going on: shown")
PANEL.dragState = nil; logic()
var.VarPlayer.TOPLEVEL_V2_CUSTOMIZATION_LOCK = nil; ticks(26) -- unlocked: rebuilt
assert(not PANEL.dock.top.hidden and PANEL.dock.top.alpha == 0.35 and PANEL.dock.background.alpha == 0.5,
  "unlocked: the frame shows, faint")
for _, a in ipairs(VIEW.added) do if a.IsSelected and a.sel.border ~= nil then a:click("border") end end
logic()
assert(not PANEL.dock.top.hidden and PANEL.dock.top.alpha == 1 and PANEL.dock.background.alpha == 0.2,
  "border on again: the full frame, the background as set")
PluginShutdown()
print("OK: overlay opacity")

-- the clock warning follows the lines; the overlay lets go of an unloaded layer;
-- the popup's duration and position after a reload
local four = {}
for i = 1, 4 do four[i] = { name = "w" .. i, length = 3600, remaining = 600 } end
db["persistent-timers"] = four
db["persistent-timers-overlay"] = { x = 40, y = 120, width = 300, visible = true, layout = "cards",
  popupSeconds = 5.0, popupX = 5000, popupY = 5000 }
LAYER.interfaceID = 88
nextMinute() -- past the save's minute: the time is known, then the clock stops changing
dofile("main.lua")
layerSub({ component = comp() })
ticks(76 * 50) -- the game clock not changing: the warning shows
local function warnLine()
  for _, k in ipairs(PANEL.content.kids) do
    if type(k.content) == "string" and k.content:find("Game clock hidden") then return k end
  end
end
assert(warnLine() and warnLine().y == 2 * 44 + 4 + 4, "warning under two lines of cards: " .. tostring(warnLine() and warnLine().y))
PANEL.dockResize.dragState = {}
PANEL:SetSize(600, PANEL.height); logic()
assert(warnLine().y == 44 + 4, "...and under the one line left after widening: " .. warnLine().y)
PANEL.dockResize.dragState = nil; ticks(27)
-- a duration saved as a float (as PersistentDB hands it back) shows as a whole number
local secsField; for _, a in ipairs(VIEW.added) do if a.GetText then secsField = a end end
assert(secsField.text == "5", "popup seconds after a reload: " .. secsField.text)
-- a popup position saved in a larger game window: shown on screen, the saved one kept
VIEW:find("Show test popup").fn(); logic()
assert(POPUP.opts.x + POPUP.opts.width <= LAYER.width and POPUP.opts.y + POPUP.opts.height <= LAYER.height,
  "popup on screen: " .. POPUP.opts.x .. ", " .. POPUP.opts.y)
assert(db["persistent-timers-overlay"].popupX == 5000, "saved position kept")
-- resetting the position keeps what the popup says
POPUP:Close(); logic()
VIEW:find("Show test popup").fn(); logic()
local popupLines = {}
for _, a in ipairs(POPUP.added) do popupLines[#popupLines + 1] = a.content end
VIEW:find("Reset popup position").fn(); logic()
local after = {}
for _, a in ipairs(POPUP.added) do after[#after + 1] = a.content end
assert(#after == #popupLines and after[1] == popupLines[1] and db["persistent-timers-overlay"].popupX == nil,
  "reset moves the popup, keeping its lines")
POPUP:Close(); logic()
-- a layer missing for a while with its interface loaded: the panel stays
local keptPanel = PANEL
LAYER_GONE = true; ticks(30); LAYER_GONE = false; logic()
assert(PANEL == keptPanel and objs[PANEL], "panel kept while its interface stays loaded")
-- the plugin layer unloaded (the lobby): the overlay forgets its panel without
-- touching its own plain parts there, and builds again once the layer is back
local oldPanel, oldDrag = PANEL, dragLayer()
assert(oldDrag, "unlocked: a drag layer")
DEAD[88] = true
logic()
assert(not objs[oldPanel] and not oldDrag.dead, "panel let go; the drag layer on the unloaded layer left alone")
DEAD[88] = nil
ticks(25)
assert(PANEL ~= oldPanel and objs[PANEL] and dragLayer(), "built again once the layer is back")
PluginShutdown()
LAYER.interfaceID = nil
-- a dev plugin logs what failed: an alarm that doesn't play
local devLogged = {}
log = function(text) devLogged[#devLogged + 1] = text end
local realPlay = audio.Play
audio.Play = function() error("no such sound") end
Plugin.RemoteID = -4
local Sound3 = dofile("src/sound.lua")
assert(Sound3.playID(123) == nil and #devLogged == 1 and devLogged[1]:find("sound 123 didn't play"), "dev: failed alarm logged")
Plugin.RemoteID = nil
assert(Sound3.playID(123) == nil and #devLogged == 1, "published: nothing logged")
audio.Play = realPlay
-- ...and when it loads and shuts down (to see whether logging out shuts it down)
Plugin.RemoteID = -4
db["persistent-timers"] = { { name = "l", length = 600, remaining = 300 } }
dofile("main.lua")
loggedLine = function(pattern) for _, l in ipairs(devLogged) do if l:find(pattern) then return l end end end
assert(loggedLine("loaded: 1 timers"), "dev: load logged")
PluginShutdown()
assert(devLogged[#devLogged - 1]:find("shutdown: start, 1 timers %(1 running%)") and devLogged[#devLogged]:find("shutdown: done"),
  "dev: shutdown logged, start and end")
Plugin.RemoteID = nil
log = nil
print("OK: review fixes")

do
-- dev plugins: "Reset all settings" puts every setting back to its default and
-- forgets the saved ones; the timers stay. Published plugins have no such button.
db["persistent-timers"] = { { name = "keep me", length = 600, remaining = 300 } }
db["persistent-timers-overlay"] = { x = 500, y = 300, width = 450, visible = false, showHeader = false, layout = "cards",
  compact = true, columns = 3, opacity = 20, manualHeight = true, height = 200, popupX = 10, popupY = 20,
  popupSeconds = 0, masterAlarms = true }
dofile("main.lua")
layerSub({ component = comp() })
assert(not VIEW:find("Reset all settings"), "published: no reset button")
PluginShutdown()
Plugin.RemoteID = -6
dofile("main.lua")
local r = { parent = comp() } -- one local: the main chunk is near Lua's 200
layerSub({ component = r.parent })
r.oldView = VIEW
assert(VIEW:find("Reset all settings"), "dev: the reset button")
for _, a in ipairs(VIEW.added) do if a.IsSelected and a.sel.overlay ~= nil then a:click("overlay") end end
logic(); logic() -- shown (it was saved hidden), then resized just before: its width save is pending
PANEL:SetSize(400, PANEL.opts.height); logic()
VIEW:find("Reset all settings").fn(); logic(); logic()
ticks(30) -- past when that save would have run
r.d = require("src/store").OVERLAY_DEFAULTS
assert(db["persistent-timers-overlay"] == nil, "saved settings forgotten")
assert(db["persistent-timers-saved"] and #LIVE["persistent-timers-saved"].timers == 1, "timers kept")
assert(PANEL and objs[PANEL] and PANEL.opts.x == r.d.x and PANEL.opts.width == r.d.width, "the overlay at the default spot and width")
assert(VIEW ~= r.oldView and not objs[r.oldView] and r.parent.kids[#r.parent.kids] == VIEW.root, "the plugin window built again in place")
for _, a in ipairs(VIEW.added) do
  if a.GetSelectedValue then r.layout = a:GetSelectedValue()
  elseif a.IsSelected and a.sel.compact ~= nil then r.compact = a:IsSelected("compact")
  elseif a.IsSelected and a.sel.master ~= nil then r.alarms = a:IsSelected("master")
  elseif a.o and a.o.min == 1 and a.o.max == 10 then r.columns = a:GetValue() end
end
assert(r.layout == "list" and r.compact == false and r.alarms == false and r.columns == 10, "the controls show the defaults")
PluginShutdown()
Plugin.RemoteID = nil
print("OK: dev reset all settings")
end

-- a timer's own bar colours and its buff bar entry
do
assert(#BUFFS == 0, "shutdown removed every buff bar entry")
db["persistent-timers"] = { { name = "Tea", length = 60, remaining = 60, buffBar = "debuff", fillColour = "zz" } }
db["persistent-timers-clock"] = {} -- saved without a time: it runs on from what's left
db["persistent-timers-overlay"] = { x = 40, y = 120, width = 300, visible = true }
dofile("main.lua")
layerSub({ component = comp() })
local r = {} -- one local: the main chunk is near Lua's 200
r.fill = function() for _, k in ipairs(PANEL.content.kids) do if k.kids and k.kids[2] and k.kids[2].fill then return k.kids[2] end end end
assert(r.fill().rgba == 0x2F5F7FCC, "a bad saved colour: the default")
btn("MENU").action(); logic()
MENU:find("Edit").fn(); logic()
for _, a in ipairs(WINDOW.added) do
  if a.GetSelectedValue then r.radio = a elseif a.IsSelected and a.sel.buff ~= nil then r.box = a
  elseif a.pick and a.GetValue then r.pickers = r.pickers or {}; r.pickers[#r.pickers + 1] = a
  elseif a.label == "Default" then r.default = a end
end
assert(r.box:IsSelected("buff") and r.radio.value == "debuff" and not r.radio.root.hidden, "the saved choice")
assert(#r.pickers == 2 and r.pickers[1].value == 0x2F5F7FFF and r.pickers[2].value == 0x7A5A14FF, "pickers at the defaults")
r.pickers[1]:pick(0x112233FF); r.pickers[2]:pick(0xFFFF00FF)
assert(r.pickers[1].window and not r.pickers[1].window.dead, "a picker's window, on the plugin layer")
r.default.fn(); logic()
assert(r.pickers[1].value == 0x2F5F7FFF and r.pickers[2].value == 0x7A5A14FF, "Default puts both back")
r.pickers[1]:pick(0x112233FF); r.pickers[2]:pick(0xFFFF00FF)
r.box:click("buff")
assert(r.radio.root.hidden, "unticked: the choice hides")
r.box:click("buff")
r.radio:SetSelectedValue("buff")
for _, a in ipairs(WINDOW.added) do if a.IsSelected and a.sel.pulse ~= nil and not a:IsSelected("pulse") then a:click("pulse") end end
r.window = r.pickers[1].window
WINDOW.added[#WINDOW.added - 1].fn(); logic() -- Save
assert(r.window.dead, "closing the editor closes an open picker window")
r.saved = db["persistent-timers"][1]
assert(r.saved.fillColour == "112233" and r.saved.doneColour == "FFFF00" and r.saved.buffBar == "buff", "saved per timer")
assert(r.fill().rgba == 0x112233CC, "its own running colour")
ticks(61 * 50)
assert(#BUFFS == 1 and BUFFS[1].kind == "buff" and BUFFS[1].o.borderRgba == 0xFFFF00FF, "a buff's border: the finished colour")
-- a bright finished colour pulses darker, never brighter
r.seen = {}
for _ = 1, 100 do logic(); r.seen[r.fill().rgba] = true end
-- a yellow from FFFF00 down towards black, by at most 35%
r.n, r.darkest = 0, 0xFF
for c in pairs(r.seen) do
  r.n = r.n + 1
  assert(c >> 24 == (c >> 16) & 0xFF and c & 0xFFFF == 0x00CC, string.format("a darker yellow: %08X", c))
  r.darkest = math.min(r.darkest, c >> 24)
end
assert(r.n > 10 and r.seen[0xFFFF00CC] and r.darkest == 0xA6, string.format("pulses darker: %d shades to %02X", r.n, r.darkest))
-- the bar gone for a while: no entry, tried again later
PluginShutdown()
assert(#BUFFS == 0, "shutdown removes it")
BUFFBAR_MISSING = true
dofile("main.lua")
layerSub({ component = comp() })
ticks(50)
assert(#BUFFS == 0, "no bar: nothing added")
BUFFBAR_MISSING = false
ticks(50)
assert(#BUFFS == 0, "not retried at once")
ticks(25 * 20)
assert(#BUFFS == 1, "added once tried again")
-- "Pulse when finished": the label stays white
r.labels = {}
for _ = 1, 100 do logic(); r.labels[BUFFS[1].o.labelRgba] = true end
assert(next(r.labels) == 0xFFFFFFFF and next(r.labels, 0xFFFFFFFF) == nil, "the label stays white, as the game's")
-- and a faint wash of the finished colour behind the icon (a PrettyUI internal: its entry's background)
r.washes = {}
for _ = 1, 100 do logic(); r.washes[BUFFS[1]._bar.entriesByID[BUFFS[1]._id].background.rgba] = true end
assert(r.washes[0xFFFF0000] and r.washes[0xFFFF0040], "the background pulses, at most 0x40 opaque")
for c in pairs(r.washes) do assert(c & 0xFFFFFF00 == 0xFFFF0000 and c & 0xFF <= 0x40, string.format("%08X", c)) end
-- without that internal (a later PrettyUI): the label still pulses
BUFFS[1]._bar = nil
ticks(100)
assert(BUFFS[1].live, "no internal: no pulse, nothing breaks")
-- smaller icons (the game's buff bar settings): the label in a smaller font, added again
BUFF_SLOT = 29; ticks(25)
assert(#BUFFS == 1 and BUFFS[1].o.font == 9, "small icons: the smallest font: " .. tostring(BUFFS[1].o.font))
BUFF_SLOT = 34; ticks(25)
assert(#BUFFS == 1 and BUFFS[1].o.font == 10, "medium: bold 10: " .. tostring(BUFFS[1].o.font))
BUFF_SLOT = 38; ticks(25)
assert(#BUFFS == 1 and BUFFS[1].o.font == 11, "large: bold 11")
-- an entry PrettyUI removed by itself (its own shutdown) comes back
BUFFS[1].live = false; table.remove(BUFFS, 1)
ticks(25)
assert(#BUFFS == 1 and BUFFS[1].live, "added again")
-- the buff bar's interface unloaded (logging out, before PluginShutdown): the entry is
-- forgotten, not removed (PrettyUI's removal would touch its components: a crash)
DEAD[177] = true; ticks(25)
assert(#BUFFS == 1 and BUFFS[1].live, "unloaded: not removed")
DEAD[177] = nil; ticks(25)
assert(#BUFFS == 2, "loaded again: added again (PrettyUI drops the old one itself)")
table.remove(BUFFS, 1)
DEAD[177] = true; PluginShutdown()
assert(#BUFFS == 1 and BUFFS[1].live, "shutdown with the bar unloaded: nothing removed")
DEAD[177] = nil; table.remove(BUFFS, 1)
dofile("main.lua")
layerSub({ component = comp() })
ticks(25)
assert(#BUFFS == 1, "after a reload, still finished: back")
-- deleted: out of the bar
btn("MENU").action(); logic()
MENU:find("Delete").fn(); logic()
CONFIRM.o.onConfirm(); logic()
ticks(25)
assert(#db["persistent-timers"] == 0 and #BUFFS == 0, "deleted: removed")
PluginShutdown()
print("OK: timer colours and buff bar")
end

-- the plugin window's default timer colours: for timers without their own
do
local r
db["persistent-timers"] = {
  { name = "Run", length = 600, remaining = 600 },
  { name = "Done", length = 60, remaining = 0, buffBar = "buff", pulse = true },
  { name = "Own", length = 600, remaining = 600, fillColour = "445566" },
}
db["persistent-timers-clock"] = {}
db["persistent-timers-overlay"] = { x = 40, y = 120, width = 300, visible = true }
dofile("main.lua")
r = { layer = comp() }; r.layer.interfaceID = 77 -- the plugin window's interface
layerSub({ component = r.layer })
ticks(25)
r.fills = function() local out = {} for _, k in ipairs(PANEL.content.kids) do if k.kids and k.kids[2] and k.kids[2].fill then out[#out + 1] = k.kids[2].rgba end end return out end
r.pickers = {}
for _, a in ipairs(VIEW.added) do if a.pick and a.GetValue then r.pickers[#r.pickers + 1] = a elseif a.label == "Reset" then r.reset = a end end
assert(#r.pickers == 2 and r.pickers[1].value == 0x2F5F7FFF and r.pickers[2].value == 0x7A5A14FF, "the built-in defaults")
assert(r.pickers[1].o.windowParent == LAYER, "picker windows on the plugin layer, not in the plugin window")
assert(#BUFFS == 1 and BUFFS[1].o.borderRgba == 0x7A5A14FF, "the built-in amber border")
r.pickers[1]:pick(0x112233FF); logic(); logic()
assert(db["persistent-timers-overlay"].fillColour == "112233", "saved")
assert(r.fills()[1] == 0x112233CC and r.fills()[3] == 0x445566CC, "a timer without its own follows; its own stays")
r.pickers[2]:pick(0xFF0000FF); logic(); ticks(25)
assert(#BUFFS == 1 and BUFFS[1].o.borderRgba == 0xFF0000FF, "the buff entry follows: " .. string.format("%08X", BUFFS[1].o.borderRgba or 0))
-- a new timer's edit window starts at the defaults, and keeps none of its own
btn("PLUS").action(); logic()
local wp = {}
for _, a in ipairs(WINDOW.added) do if a.pick and a.GetValue then wp[#wp + 1] = a end end
assert(wp[1].value == 0x112233FF and wp[2].value == 0xFF0000FF, "editor at the defaults")
-- the default changed while the edit window is open: saved untouched, it still follows
r.pickers[1]:pick(0x778899FF); logic(); logic()
fieldsOf(WINDOW)[3].text = "5"
WINDOW:find("Add timer").fn(); logic()
local saved = db["persistent-timers"][4]
assert(saved and saved.fillColour == nil and saved.doneColour == nil, "the defaults stored as none, even changed meanwhile")
-- picking the built-in colour stores none
r.pickers[1]:pick(0x2F5F7FFF); logic(); logic()
assert(db["persistent-timers-overlay"].fillColour == nil and r.fills()[1] == 0x2F5F7FCC, "the built-in: none")
-- Reset: both back, in one save
r.pickers[1]:pick(0x111111FF); logic(); logic()
r.pickers[1]:Close()
r.n = writes
r.reset.fn(); logic(); logic()
assert(db["persistent-timers-overlay"].doneColour == nil and db["persistent-timers-overlay"].fillColour == nil
  and r.pickers[2].value == 0x7A5A14FF, "Reset puts back the blue and amber")
assert(writes - r.n == 1, "one save for both: " .. (writes - r.n))
-- a picker window open when the client closes the plugin window: closed with it
r.pickers[1]:pick(0x334455FF); logic()
r.win = r.pickers[1].window
assert(r.win and not r.win.dead, "picker window open")
DEAD[77] = true; logic()
assert(r.win.dead, "closed with the plugin window, on the next tick")
DEAD[77] = nil
-- loaded again: kept
PluginShutdown()
dofile("main.lua")
layerSub({ component = comp() })
ticks(25)
assert(r.fills()[1] == 0x334455CC, "kept across a reload")
PluginShutdown()
print("OK: default timer colours")
end

-- "Add logout timer": a timer that starts over on any activity, finishing a minute
-- before the game's idle logout (its length from LOGOUT_TIMER_MINUTES)
do
local r = { sub = "persistent-timers-activity" }
db["persistent-timers"] = { { name = "Other", length = 600, remaining = 600 } }
db["persistent-timers-clock"] = {}
db["persistent-timers-overlay"] = { x = 40, y = 120, width = 300, visible = true }
var.VarPlayer.LOGOUT_TIMER_MINUTES = { value = 15 }
dofile("main.lua")
layerSub({ component = comp() })
ticks(25)
assert(PROBE_SUBS.KeyDown[r.sub] == nil, "no logout timer: not listening for activity")
-- it's behind the arrow after "Add timer"
r.arrow = function() for _, a in ipairs(VIEW.added) do if a.label == id.Sprite.AIF_DROP_DOWN_ARROW then return a end end end
-- the caret: the button's icon, flipped when open
r.caret = function() return r.arrow().content.isFlippedVertical == true end
assert(VIEW:find("Add logout timer") == nil and r.arrow() and r.arrow().o.inline and not r.arrow().o.active
  and r.arrow().o.tooltip == nil, "hidden behind a caret button, not pressed, no tooltip")
assert(r.caret() == false, "the caret points down")
r.arrow().fn(); logic()
assert(VIEW:find("Add logout timer") and r.arrow().o.active and r.caret() == true, "the caret shows it, pressed, pointing up")
r.arrow().fn(); logic()
assert(VIEW:find("Add logout timer") == nil, "and hides it again")
r.arrow().fn(); logic()
VIEW:find("Add logout timer").fn(); logic()
assert(VIEW:find("Add logout timer") == nil, "picked: hidden again")
-- it opens in the add window, filled in; added only on "Add timer"
assert(WINDOW and objs[WINDOW] and WINDOW.opts.title == "ADD TIMER" and WINDOW:find("Add timer"), "the add window opens")
assert(fieldsOf(WINDOW)[1]:GetText() == "AFK logout" and fieldsOf(WINDOW)[3]:GetText() == "14", "filled in: AFK logout, 14 minutes")
assert(#db["persistent-timers"] == 1, "nothing added yet")
WINDOW:find("Cancel").fn(); logic()
assert(#db["persistent-timers"] == 1 and #PANEL.content.kids > 0, "Cancel: nothing added")
r.arrow().fn(); logic()
VIEW:find("Add logout timer").fn(); logic()
r.note = false
for _, a in ipairs(WINDOW.added) do if type(a.content) == "string" and a.content:find("Starts over whenever") and a.content:find("Yours is currently 15 minutes.", 1, true) then r.note = true end end
assert(r.note, "the edit window says what it does")
-- no Repeat for it (activity restarts it already); its alarm can still repeat
r.repeatBox, r.soundBox = false, false
for _, a in ipairs(WINDOW.added) do if a.IsSelected and a.choices[1].value == "repeats" then r.repeatBox = true end
  if a.IsSelected and a.choices[1].value == "repeatSound" then r.soundBox = true end end
assert(not r.repeatBox and r.soundBox, "logout timer: no Repeat checkbox, but the repeated alarm")
-- the player turns its popup on
for _, a in ipairs(WINDOW.added) do if a.IsSelected and a.choices[1].value == "notify" then a:click("notify") end end
WINDOW:find("Add timer").fn(); logic()
r.t = db["persistent-timers"][2]
assert(r.t and r.t.restartOn == "activity" and r.t.length == 14 * 60 and r.t.notify == true, "added: a logout timer, 14 minutes, its popup on")
assert(PROBE_SUBS.KeyDown[r.sub] and PROBE_SUBS.MiniMenuEntrySelected[r.sub], "listening")
ticks(60 * 50)
-- a key press, a click (menu action) or the mouse moving: back to the full length
r.row = function(name) for _, k in ipairs(PANEL.content.kids) do if k.kids then for _, c in ipairs(k.kids) do if c.content == name then return k end end end end end
PROBE_SUBS.KeyDown[r.sub]({ gameKey = 1 }); logic()
ticks(25)
r.time = function() local row = r.row("AFK logout"); for _, c in ipairs(row.kids) do if type(c.content) == "string" and c.content:find("%d:%d") then return c.content end end end
assert(r.time() == "14:00" or r.time() == "13:59", "a key press: starts over: " .. tostring(r.time()))
ticks(60 * 50)
PROBE_SUBS.MiniMenuEntrySelected[r.sub]({ entry = {} }); logic(); ticks(25)
assert(r.time() == "14:00" or r.time() == "13:59", "a click: starts over: " .. tostring(r.time()))
ticks(60 * 50)
MOUSE.x = MOUSE.x + 3; logic(); ticks(25)
assert(r.time() == "14:00" or r.time() == "13:59", "the mouse moving: starts over: " .. tostring(r.time()))
-- left alone it finishes, with its popup; activity then starts it over at once
ticks(14 * 60 * 50 + 50)
assert(r.row("AFK logout") and POPUP and objs[POPUP] and popupShows("AFK logout"), "finished: popup")
MOUSE.x = MOUSE.x + 3; logic()
assert(r.time() == "14:00" or r.time() == "13:59", "finished, then activity: starts over at once: " .. tostring(r.time()))
assert(not (POPUP and objs[POPUP]), "and its popup closes")
-- sharing the popup with another line: only its own line goes (matched by timer),
-- and the popup then closes on time even if the pointer was over it
ticks(14 * 60 * 50 + 50)
VIEW:find("Show test popup").fn(); logic()
assert(popupShows("AFK logout") and popupShows("Test: drag the title bar to move it"), "two lines")
POPUP.root.hooks[ui.Hook.ONMOUSEOVER]()
MOUSE.x = MOUSE.x + 3; logic()
assert(POPUP and objs[POPUP] and not popupShows("AFK logout") and popupShows("Test: drag the title bar to move it"),
  "activity: its line goes, the other stays")
ticks(6 * 50)
assert(not (POPUP and objs[POPUP]), "closes on time after the rebuild (not held as hovered)")
-- saved and loaded again: it starts over (logging in resets the game's idle timer)
ticks(5 * 60 * 50)
PluginShutdown()
dofile("main.lua")
layerSub({ component = comp() })
ticks(25)
assert(r.time() == "14:00" or r.time() == "13:59", "after a reload: the full length, not waiting: " .. tostring(r.time()))
-- the clock then says minutes went by untracked (other timers catch up on that):
-- the logout timer, counting from login, doesn't
-- (the first reading past the save makes the time known; the next is the catch-up)
setMinute(var.VarPlayer.CLOCK_TIME_DATE_MINUTES.value + 40); ticks(25)
setMinute(var.VarPlayer.CLOCK_TIME_DATE_MINUTES.value + 3); ticks(25)
assert(r.time() == "13:59" or r.time() == "13:58", "a catch-up skips the logout timer: " .. tostring(r.time()))
-- the game's length unreadable: the shortest, 5 minutes (a 4-minute timer)
var.VarPlayer.LOGOUT_TIMER_MINUTES = { value = 0 }
assert(VIEW:find("Add logout timer") == nil, "a fresh plugin window: hidden")
r.arrow().fn(); logic()
VIEW:find("Add logout timer").fn(); logic()
r.note = false
for _, a in ipairs(WINDOW.added) do if type(a.content) == "string" and a.content:find("couldn't be read", 1, true) then r.note = true end end
assert(r.note, "unknown length: the note says so")
WINDOW:find("Add timer").fn(); logic()
assert(db["persistent-timers"][3].length == 4 * 60, "unknown length: 4 minutes")
PluginShutdown()
assert(next(PROBE_SUBS.KeyDown) == nil and next(PROBE_SUBS.MiniMenuEntrySelected) == nil, "shutdown: not listening")
var.VarPlayer.LOGOUT_TIMER_MINUTES = nil
print("OK: logout timer")
end

-- "Add XP timer": a timer that starts over on every XP gain
do
local r = { sub = "persistent-timers-xp" }
-- with a logout timer too, so activity is being watched and can be shown to leave it alone
db["persistent-timers"] = { { name = "Other", length = 600, remaining = 600 },
  { name = "AFK logout", length = 840, remaining = 840, restartOn = "activity" } }
db["persistent-timers-clock"] = {}
db["persistent-timers-overlay"] = { x = 40, y = 120, width = 300, visible = true }
dofile("main.lua")
layerSub({ component = comp() })
ticks(25)
assert(PROBE_SUBS.SkillTransmit[r.sub] == nil, "no XP timer: not listening for XP")
r.arrow = function() for _, a in ipairs(VIEW.added) do if a.label == id.Sprite.AIF_DROP_DOWN_ARROW then return a end end end
assert(VIEW:find("Add XP timer") == nil, "hidden behind the caret button")
r.arrow().fn(); logic()
VIEW:find("Add XP timer").fn(); logic()
assert(VIEW:find("Add XP timer") == nil, "picked: hidden again")
assert(WINDOW and objs[WINDOW] and WINDOW.opts.title == "ADD TIMER", "the add window opens")
assert(fieldsOf(WINDOW)[1]:GetText() == "No XP" and fieldsOf(WINDOW)[3]:GetText() == "02", "filled in: No XP, 2 minutes")
r.note = false
for _, a in ipairs(WINDOW.added) do if type(a.content) == "string" and a.content:find("gain XP in any skill", 1, true) then r.note = true end end
assert(r.note, "the edit window says what it does")
WINDOW:find("Add timer").fn(); logic()
r.t = db["persistent-timers"][3]
assert(r.t and r.t.restartOn == "xp" and r.t.length == 120, "added: an XP timer, 2 minutes")
assert(PROBE_SUBS.SkillTransmit[r.sub] and PROBE_SUBS.KeyDown["persistent-timers-activity"],
  "listening for XP, and for activity (the logout timer)")
r.row = function(name) for _, k in ipairs(PANEL.content.kids) do if k.kids then for _, c in ipairs(k.kids) do if c.content == name then return k end end end end end
r.time = function() local row = r.row("No XP"); for _, c in ipairs(row.kids) do if type(c.content) == "string" and c.content:find("%d:%d") then return c.content end end end
ticks(60 * 50)
-- activity alone, or a skill change without an XP gain (a boost), doesn't restart it
MOUSE.x = MOUSE.x + 3; logic()
PROBE_SUBS.SkillTransmit[r.sub]({ skill = 0, oldXP = 500, newXP = 500, oldGameplayLevel = 10, newGameplayLevel = 12 }); logic()
ticks(25)
assert(r.time() == "01:00" or r.time() == "00:59", "no XP gained: keeps counting: " .. tostring(r.time()))
PROBE_SUBS.SkillTransmit[r.sub]({ skill = 0, oldXP = 500, newXP = 525, oldGameplayLevel = 10, newGameplayLevel = 10 }); logic()
ticks(25)
assert(r.time() == "02:00" or r.time() == "01:59", "XP gained: starts over: " .. tostring(r.time()))
-- left alone it finishes; XP then starts it over at once
ticks(2 * 60 * 50 + 50)
r.texts = function() local out = {}; for _, c in ipairs(r.row("No XP").kids) do if type(c.content) == "string" then out[#out + 1] = c.content end end; return table.concat(out, "|") end
assert(r.texts():find("DONE", 1, true), "finished: " .. r.texts())
PROBE_SUBS.SkillTransmit[r.sub]({ skill = 0, oldXP = 525, newXP = 550, oldGameplayLevel = 10, newGameplayLevel = 10 }); logic()
assert(r.time() == "02:00" or r.time() == "01:59", "finished, then XP: starts over at once: " .. tostring(r.time()))
-- saved and loaded again: still an XP timer, starting over
ticks(60 * 50)
PluginShutdown()
assert(next(PROBE_SUBS.SkillTransmit) == nil, "shutdown: not listening")
dofile("main.lua")
layerSub({ component = comp() })
ticks(25)
assert(PROBE_SUBS.SkillTransmit[r.sub], "after a reload: listening again")
assert(r.time() == "02:00" or r.time() == "01:59", "after a reload: the full length: " .. tostring(r.time()))
PluginShutdown()
print("OK: XP timer")
end

-- seconds in the add window: saved, and filled in again when edited
do
db["persistent-timers"] = {}
db["persistent-timers-clock"] = {}
db["persistent-timers-overlay"] = { x = 40, y = 120, width = 300, visible = true }
dofile("main.lua")
layerSub({ component = comp() })
ticks(25)
VIEW:find("Add timer").fn(); logic()
local f = fieldsOf(WINDOW)
f[1].text = "Quick"; f[3].text = "1"; f[4].text = "30"
WINDOW:find("Add timer").fn(); logic()
assert(db["persistent-timers"][1].length == 90, "1 min 30 s: 90 s: " .. tostring(db["persistent-timers"][1].length))
f = {}; WINDOW = nil
btn("MENU").action(); logic()
MENU:find("Edit").fn(); logic()
f = fieldsOf(WINDOW)
assert(f[2].text == "" and f[3].text == "01" and f[4].text == "30", "edit: filled in as 01 : 30: "
  .. f[2].text .. "|" .. f[3].text .. "|" .. f[4].text)
f[3].text = ""; f[4].text = "45"
WINDOW:find("Save").fn(); logic()
assert(db["persistent-timers"][1].length == 45, "seconds alone: 45 s")
PluginShutdown()
print("OK: seconds in the editor")
end

-- editing a running timer below the time it has run finishes it (alarm once);
-- editing a finished one leaves it finished, with no second alarm
do
db["persistent-timers"] = {}
db["persistent-timers-clock"] = {}
db["persistent-timers-overlay"] = { x = 40, y = 120, width = 300, visible = true }
dofile("main.lua")
layerSub({ component = comp() })
ticks(25)
VIEW:find("Add timer").fn(); logic()
local f = fieldsOf(WINDOW)
f[1].text = "Shorten"; f[3].text = "1"; f[4].text = "30"
local sc; for _, a in ipairs(WINDOW.added) do if a.GetSelectedID then sc = a end end
for _, e in ipairs(sc.o.entries) do if e.label == "Achievement" then sc:pick(e.id) end end; logic()
for _, a in ipairs(WINDOW.added) do if a.IsSelected and a.choices[1].value == "notify" then a:click("notify") end end
WINDOW:find("Add timer").fn(); logic()
assert(db["persistent-timers"][1].notify == true, "the popup ticked")
ticks(60 * 50) -- 60 s of its 90
local before = #played
f = {}; WINDOW = nil
btn("MENU").action(); logic()
MENU:find("Edit").fn(); logic()
f = fieldsOf(WINDOW)
f[3].text = ""; f[4].text = "30"
WINDOW:find("Save").fn(); logic()
assert(#played == before + 1, "shortened below elapsed: the alarm plays once: " .. (#played - before))
assert(popupShows("Shorten") and objs[POPUP], "shortened below elapsed: the popup shows its name")
assert(db["persistent-timers"][1].remaining == 0, "shortened below elapsed: finished, not restarted: "
  .. tostring(db["persistent-timers"][1].remaining))
ticks(50)
assert(#played == before + 1, "no second alarm afterwards")
f = {}; WINDOW = nil
btn("MENU").action(); logic()
MENU:find("Edit").fn(); logic()
f = fieldsOf(WINDOW)
f[1].text = "Renamed"; f[3].text = "2"; f[4].text = ""
WINDOW:find("Save").fn(); logic()
ticks(50)
local s = db["persistent-timers"][1]
assert(#played == before + 1 and s.remaining == 0 and s.length == 120 and s.name == "Renamed",
  "editing a finished timer: stays finished, no alarm: " .. tostring(s.remaining) .. " " .. (#played - before))
PluginShutdown()
print("OK: editing past the end finishes")
end

-- Repeat, and "Repeat sound until dismissed", added through the add window (in a
-- function of its own: the file is at Lua's 200-locals limit)
;(function()
local function fresh(compact, layout)
  db["persistent-timers"] = {}
  db["persistent-timers-clock"] = {}
  db["persistent-timers-overlay"] = { x = 40, y = 120, width = 300, visible = true, layout = layout or "list",
    compact = compact }
  dofile("main.lua")
  layerSub({ component = comp() })
  ticks(25)
end
-- add a timer of `seconds` with the Achievement alarm and these checkboxes ticked
local function add(name, seconds, boxes)
  VIEW:find("Add timer").fn(); logic()
  local f = fieldsOf(WINDOW)
  f[1].text = name; f[4].text = tostring(seconds)
  for _, a in ipairs(WINDOW.added) do
    if a.GetSelectedID then for _, e in ipairs(a.o.entries) do if e.label == "Achievement" then a:pick(e.id) end end end
    if a.IsSelected and boxes[a.choices[1].value] then a:click(a.choices[1].value) end
  end
  logic()
  WINDOW:find("Add timer").fn(); logic()
end

-- Repeat greys out Pulse and the buff bar (and its Buff / Debuff), keeping their ticks
fresh()
VIEW:find("Add timer").fn(); logic()
do
local box = {}
for _, a in ipairs(WINDOW.added) do if a.IsSelected then box[a.choices[1].value] = a end
  if a.GetSelectedValue then box.radio = a end end
box.pulse:click("pulse"); logic()
-- the game's speaker before "Alarm sound", for looks: inline at the row's left, the label past it
local label, icon
for _, x in ipairs(WINDOW.added) do
  if x.content == "Alarm sound" then label = x end
  if x.sprite == 505 then icon = x end
end
assert(label and icon and icon.root.spriteID == 505 and icon.o.inline and icon.o.size == 16
  and icon.o.x + 16 + 6 == label.o.x and icon.o.offsetY == 4, "a speaker before Alarm sound")
assert(not box.pulse.disabled and not box.buff.disabled, "not greyed out to start with")
box.repeats:click("repeats"); logic()
assert(box.pulse.disabled and box.buff.disabled and box.radio.disabled and not box.notify.disabled,
  "Repeat ticked: Pulse and the buff bar greyed out, the popup not")
box.repeats:click("repeats"); logic()
assert(not box.pulse.disabled and not box.buff.disabled and box.pulse:IsSelected("pulse"), "unticked: back, Pulse still ticked")
end
WINDOW:find("Cancel").fn(); logic()
-- Repeat: the alarm and popup at the end of each round, never shown as finished
add("Loop", 10, { repeats = true, notify = true })
assert(db["persistent-timers"][1].repeats == true, "Repeat saved")
btn("MENU").action(); logic()
MENU:find("Edit").fn(); logic()
do local pulseBox; for _, a in ipairs(WINDOW.added) do if a.IsSelected and a.choices[1].value == "pulse" then pulseBox = a end end
assert(pulseBox.disabled, "editing a repeating timer: Pulse greyed out from the start") end
WINDOW:find("Cancel").fn(); logic()
local before = #played
ticks(10 * 50 + 5)
assert(#played == before + 1 and popupShows("Loop"), "end of a round: alarm and popup: " .. (#played - before))
assert(not overlayText("DONE") and db["persistent-timers"][1].remaining > 9, "straight into the next round, saved so")
ticks(10 * 50)
assert(#played == before + 2, "and again at the end of the next: " .. (#played - before))
PluginShutdown()

-- the repeated alarm: every 5 s once finished, until dismissed
fresh()
add("Nag", 3, { repeatSound = true, notify = true })
assert(db["persistent-timers"][1].repeatSound == true, "the repeated alarm saved")
before = #played
ticks(3 * 50 + 5)
assert(#played == before + 1 and popupShows("Nag"), "finished: the alarm and popup")
-- the popup's X (while it's up: it closes itself after 5 s) stops it
POPUP:Close(); logic()
ticks(12 * 50)
assert(#played == before + 1, "popup closed: no more: " .. (#played - before))
btn("MENU").action(); logic()
MENU:find("Restart").fn(); logic()
ticks(3 * 50 + 5)
assert(#played == before + 2, "restarted and finished again: the alarm")
ticks(5 * 50)
assert(#played == before + 3, "5 s later, again (the popup timing out doesn't stop it): " .. (#played - before))
ticks(5 * 50)
assert(#played == before + 4, "and again")
-- the menu has no Stop sound (the speaker button beside the others is it), and the
-- usual height
btn("MENU").action(); logic()
assert(MENU:find("Stop sound") == nil and MENU.added[1].label == "Restart" and MENU.opts.width == 110,
  "no Stop sound in the menu")
btn("MENU").action(); logic()
btn("AUDIO").action(); logic()
ticks(12 * 50)
assert(#played == before + 4, "stopped by the speaker: no more: " .. (#played - before))
-- full rows: while it plays, the game's speaker button just left of the main button
-- (still Restart), the countdown clear of it; it silences the timer, which stays done
btn("MENU").action(); logic()
MENU:find("Restart").fn(); logic()
assert(not btn("AUDIO"), "running: the speaker button hidden")
ticks(3 * 50 + 5)
assert(#played == before + 5, "finished once more")
do local stop, pause = btn("AUDIO"), btn("PAUSE")
assert(btn("REFRESH") and pause.disabled and stop.tooltip.text == "Stop sound"
  and stop.root.x == pause.root.x - 20 - 2 and stop.root.y == pause.root.y,
  "done (a wide row): Restart as ever, the speaker just left of the buttons: " .. stop.root.x .. " " .. pause.root.x) end
local stopped = btn("AUDIO")
stopped.action(); logic()
ticks(12 * 50)
assert(#played == before + 5 and stopped.root.hidden and (stopped.tooltip.hides or 0) >= 1
  and btn("REFRESH") and overlayText("DONE"),
  "silenced: no more, the button gone, the timer still done: " .. (#played - before))
-- and Restart in one click stops it too: 3 s on (its next alarm due in 2),
-- restarted: 2.5 s later, nothing (it isn't finished again yet either)
btn("REFRESH").action(); logic()
ticks(3 * 50 + 5)
assert(#played == before + 6, "and once more")
ticks(3 * 50)
btn("REFRESH").action(); logic()
ticks(125)
assert(#played == before + 6, "restarted in one click: the alarm stopped: " .. (#played - before))
PluginShutdown()

-- a narrow row: the centred countdown moves left to clear the speaker button
fresh()
PANEL:SetSize(180, PANEL.opts.height); ticks(27)
add("Narrow", 3, { repeatSound = true })
ticks(3 * 50 + 5 + 25)
do local cell, stop = cells()[1], btn("AUDIO")
local timeText ---@type table
for _, k in ipairs(cell.kids) do if k.content == "DONE" then timeText = k end end
assert(not stop.root.hidden and cell.x + timeText.x + timeText.width + 6 <= stop.root.x,
  "narrow: the countdown clear of the speaker: " .. (cell.x + timeText.x + timeText.width) .. " " .. stop.root.x)
btn("AUDIO").action(); logic(); ticks(25)
assert(timeText.x == cell.width // 2 - timeText.width // 2, "silenced: centred again: " .. timeText.x) end
-- narrow (164), Pause and Restart share one button: Restart once done
assert(btn("REFRESH") and btn("REFRESH").tooltip == "Restart" and not btn("PAUSE"), "narrow: the shared button restarts")
-- widened to 300 (284 inside): Pause, greyed out once done, and Restart of its own
PANEL:SetSize(300, PANEL.opts.height); ticks(27)
assert(btn("PAUSE") and btn("PAUSE").disabled and btn("REFRESH") and btn("REFRESH").tooltip.text == "Restart",
  "widened: Pause (greyed out) and Restart, two buttons")
PANEL:SetSize(180, PANEL.opts.height); ticks(27)
assert(btn("REFRESH") and not btn("PAUSE"), "narrowed again: shared again")
-- the shared button's click: Restart once done, then Pause while it runs
btn("REFRESH").action(); logic()
assert(db["persistent-timers"][1].remaining > 2.9 and btn("PAUSE") and not btn("PAUSE").disabled,
  "narrow: the shared button restarts it: " .. db["persistent-timers"][1].remaining)
btn("PAUSE").action(); logic()
assert(db["persistent-timers"][1].paused == true and btn("PLAY"), "and then pauses it")
PluginShutdown()

-- a repeating timer: Pause stays, the speaker beside it
fresh()
add("Both", 10, { repeats = true, repeatSound = true })
before = #played
ticks(10 * 50 + 5)
assert(#played == before + 1, "repeating: the alarm at the end of a round")
assert(btn("PAUSE") and btn("AUDIO"), "repeating: Pause, and the speaker beside it")
btn("AUDIO").action(); logic()
assert(not btn("AUDIO") and btn("PAUSE"), "stopped: just Pause")
ticks(8 * 50) -- past when it would have played again (5 s), before the round ends
assert(#played == before + 1, "stopped by the speaker: no more: " .. (#played - before))
PluginShutdown()

-- cards: the speaker left of the menu button, by the countdown; the card keeps its
-- width (no room kept for it), its countdown line shorter meanwhile
fresh(false, "cards")
add("C", 3, { repeatSound = true })
do local w0 = cells()[1].width
assert(w0 == 110, "no room kept for the speaker: the card as its name needs: " .. w0)
ticks(3 * 50 + 5 + 25)
local stop, menuBtn = btn("AUDIO"), btn("MENU")
local done; for _, k in ipairs(cells()[1].kids) do if k.content == "DONE" then done = k end end
assert(not stop.root.hidden and stop.root.x == menuBtn.root.x - 20 - 2 and stop.root.y == menuBtn.root.y
  and cells()[1].width == w0, "by the menu button, the card as wide as before: " .. stop.root.x .. " " .. menuBtn.root.x)
assert(done and done.width == 110 - 12 - 20 - 4 - 22, "DONE, whole, on the shorter line: " .. tostring(done and done.width))
btn("AUDIO").action(); logic()
assert(stop.root.hidden and (stop.tooltip.hides or 0) >= 1 and done.width == 110 - 12 - 20 - 4,
  "silenced: the button and its tooltip go, the line back to full") end
-- a card's main button: Restart once done
btn("REFRESH").action(); logic()
assert(db["persistent-timers"][1].remaining > 2.9 and btn("PAUSE"), "card: the main button restarts it")
PluginShutdown()
-- a repeating card's long countdown is cut to make room
db["persistent-timers"] = { { name = "R", length = 47 * 3600 + 59 * 60 + 59, remaining = 0.5, repeats = true,
  repeatSound = true, sound = "CHEEVO_ACHIEVEMENT_COMPLETE_SOUND_V3" } }
db["persistent-timers-clock"] = {}
db["persistent-timers-overlay"] = { x = 40, y = 120, width = 300, visible = true, layout = "cards" }
dofile("main.lua")
layerSub({ component = comp() })
ticks(50)
do local cut; for _, k in ipairs(cells()[1].kids) do
  if type(k.content) == "string" and k.content:find("^47h.*%.%.%.$") then cut = k end end
assert(cut and btn("AUDIO"), "repeating card: its 47h countdown cut beside the speaker") end
PluginShutdown()

-- a compact cell's speaker (the game's, 505 in the mock), hidden until its alarm repeats
local function speakerOf(cell) for _, k in ipairs(cell.kids) do if k.spriteID == 505 then return k end end end
local function nameOf(cell, name) for _, k in ipairs(cell.kids) do if k.content == name then return k end end end
-- compact: while it plays, a click on the cell stops it as it opens the menu (the
-- tooltip says so), so Restart is one more click, as without the alarm
fresh(true)
add("Pill", 3, { repeatSound = true })
local cell = cells()[1]
assert(speakerOf(cell) and speakerOf(cell).hidden, "compact row: the speaker hidden while it runs")
local runningNameW = nameOf(cell, "Pill").width
before = #played
ticks(3 * 50 + 5)
assert(#played == before + 1, "compact: finished, the alarm")
ticks(25)
cell = cells()[1]
do local sp = speakerOf(cell)
local timeText ---@type table
for _, k in ipairs(cell.kids) do if k.content == "DONE" then timeText = k end end
assert(not sp.hidden and sp.width == 16 and sp.x + 16 + 4 == timeText.x and not nameOf(cell, "Pill").hidden,
  "compact row: the speaker just left of the countdown, the name still shown: " .. sp.x .. " " .. timeText.x)
assert(nameOf(cell, "Pill").width <= timeText.x - 20 - 6 and nameOf(cell, "Pill").width < runningNameW + 1,
  "the name stops short of it") end
local tip; for _, t in ipairs(TIPS) do if objs[t] and type(t.text) == "string" and t.text:find("^Pill: ") then tip = t end end
assert(tip and tip.text == "Pill: sound playing, click to stop it", "compact tooltip: " .. tostring(tip and tip.text))
MENU = nil
cell.hooks[ui.Hook.ONCLICK](); logic()
assert(MENU and objs[MENU] and MENU:find("Restart") and not MENU:find("Stop sound"),
  "the click opens the menu, the alarm already stopped")
ticks(12 * 50)
assert(#played == before + 1, "compact: stopped by the click: " .. (#played - before))
assert(speakerOf(cell).hidden, "stopped: the speaker goes")
PluginShutdown()

-- a compact card (pill): the speaker in the middle, in place of the name
fresh(true, "cards")
add("Pill", 3, { repeatSound = true })
ticks(3 * 50 + 5 + 25)
cell = cells()[1]
do local sp = speakerOf(cell)
assert(not sp.hidden and nameOf(cell, "Pill").hidden and sp.x == (cell.width - 16) // 2
  and sp.y == (cell.height - 16) // 2, "pill: the speaker in the middle, the name hidden: " .. sp.x .. "," .. sp.y)
cell.hooks[ui.Hook.ONCLICK](); logic(); ticks(25)
assert(sp.hidden and not nameOf(cell, "Pill").hidden and cell.width == cells()[1].width, "stopped: the name back, same width") end
PluginShutdown()

-- a compact cell whose menu is open: a click that stops its sound leaves the menu open
fresh(true)
add("Open", 3, { repeatSound = true })
cells()[1].hooks[ui.Hook.ONCLICK](); logic()
assert(MENU and objs[MENU], "opened while it runs")
ticks(3 * 50 + 5)
assert(objs[MENU], "still open as it finishes")
before = #played
cells()[1].hooks[ui.Hook.ONCLICK](); logic()
ticks(12 * 50)
assert(MENU and objs[MENU] and #played == before, "the click stopped the sound, the menu still open: " .. (#played - before))
PluginShutdown()

-- a repeating timer's popup: one line, however many rounds, and it still closes
fresh()
add("Fast", 3, { repeats = true, notify = true })
ticks(3 * 50 + 5)
assert(popupShows("Fast"), "the first round's popup")
ticks(3 * 50) -- the second round ends while it's up
do local n = 0; for _, k in ipairs(POPUP.content.kids) do if k.content == "Fast" then n = n + 1 end end
assert(objs[POPUP] and n == 1, "the next round adds no line: " .. n) end
ticks(2 * 50 + 10)
assert(not objs[POPUP], "closed 5 s after it opened: the next round didn't hold it up")
PluginShutdown()

-- restarting a finished timer takes its line off the popup
fresh()
add("Ping", 3, { notify = true })
ticks(3 * 50 + 5)
assert(popupShows("Ping"), "finished: on the popup")
btn("REFRESH").action(); logic()
assert(not objs[POPUP], "restarted: its line (the only one) gone, so the popup")
-- and editing one (here, renaming it) does too: editing it is seeing it
ticks(3 * 50 + 5)
assert(popupShows("Ping"), "finished again: on the popup")
btn("MENU").action(); logic()
MENU:find("Edit").fn(); logic()
fieldsOf(WINDOW)[1].text = "Pong"
WINDOW:find("Save").fn(); logic()
assert(not objs[POPUP] and overlayText("DONE"), "edited: the popup gone, the timer still done")
PluginShutdown()

-- the plugin window's "Stop sound", while any sound repeats (say, the overlay hidden)
fresh()
add("Bell", 3, { repeatSound = true })
do local stop = VIEW:find("Stop sound")
assert(stop and stop.sprite == "AUDIO" and stop.root.hidden and stop.o.absolute, "nothing playing: the title's speaker hidden")
ticks(3 * 50 + 5 + 25)
assert(not stop.root.hidden and VIEW:find("Stop sound") == stop, "playing: shown, the window not rebuilt")
before = #played
stop.fn(); logic(); ticks(12 * 50)
assert(#played == before and stop.root.hidden and (stop.tooltip.hides or 0) >= 1 and not btn("AUDIO"),
  "stopped: no more, the speaker and its tooltip gone, the overlay's too: " .. (#played - before)) end
PluginShutdown()

-- one sound plays once a tick: B finishes in the tick A's repeat of the same sound
-- is due (A finishes in the first tick; its repeat comes 251 ticks in, as does B's end)
db["persistent-timers"] = {
  { name = "A", length = 600, remaining = 0.01, repeatSound = true, sound = "CHEEVO_ACHIEVEMENT_COMPLETE_SOUND_V3" },
  { name = "B", length = 600, remaining = 5.01, sound = "CHEEVO_ACHIEVEMENT_COMPLETE_SOUND_V3" } }
db["persistent-timers-clock"] = {}
db["persistent-timers-overlay"] = { x = 40, y = 120, width = 300, visible = true }
dofile("main.lua")
layerSub({ component = comp() })
before = #played
ticks(1)
assert(#played == before + 1, "A finished: its alarm")
ticks(249)
assert(#played == before + 1 and LIVE["persistent-timers"][2].remaining > 0, "nothing yet")
ticks(1)
assert(LIVE["persistent-timers"][2].remaining == 0 and #played == before + 2,
  "B's finish and A's repeat in one tick: one play: " .. (#played - before))
PluginShutdown()
print("OK: repeat and the repeated alarm")
end)()

-- no timers: the overlay says how to add one (default settings, not the last section's)
db["persistent-timers"] = {}
db["persistent-timers-overlay"] = nil
dofile("main.lua")
layerSub({ component = comp() })
local emptyText; for _, k in ipairs(PANEL.content.kids) do if tostring(k.content):find("No timers yet") then emptyText = k end end
assert(emptyText, "empty overlay: how to add a timer")
PluginShutdown()

-- without PrettyUI the plugin loads nothing and says why
prettyui = nil
local printed
local realPrint = print
print = function(s) printed = s end
dofile("main.lua")
print = realPrint
assert(printed and printed:find("PrettyUI"), "missing dependency message")
print("OK: missing PrettyUI handled")
