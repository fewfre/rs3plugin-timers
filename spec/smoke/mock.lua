-- spec/smoke/mock.lua — The mock RS3 plugin API and PrettyUI 1.3.0 that spec/ui_smoke.lua
-- runs main.lua against, and the helpers its area files share. Loaded once, first;
-- what the areas use is global (they are separate chunks, each with its own
-- 200-local limit), the mock's internals stay local.
--
-- The mock models client behaviour found in the beta client, so regressions show
-- up here first: callbacks PrettyUI fires run as the PrettyUI plugin (no
-- `prettyui`, PersistentDB writes fail); SpriteButtons need a content-container
-- parent; PrettyUI's shared panel Logic subscription is lost if dropped and
-- re-added in one tick; resize handles are all re-shown on every refresh. It is a
-- mock: sizes and layout are approximations, and nothing here replaces a look in
-- the client.

-- The mock swaps the typed client API for loose tables, so these checks only add noise here.
---@diagnostic disable: need-check-nil, lowercase-global, redundant-parameter

played, logic, layerSub, writes = {}, nil, nil, 0
objs = {} -- live PrettyUI objects needing Destroy
function comp(parent)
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
LAYER = { kids = {}, width = 1600, height = 900 }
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
  Font={MUSEO_SANS_15PT_REGULAR=1, CINZEL_13PT_BOLD=2, MUSEO_SANS_11PT_REGULAR=3, CINZEL_18PT_BOLD=4,
    NOTOSANS_BOLD_12=12, NOTOSANS_BOLD_11=11, NOTOSANS_BOLD_10=10, NOTOSANS_10=100, NOTOSANS_9=9}, Sound=MOCK_SOUND,
  Sprite={RS3_ICON_INFO_21PX_2=503, AIF_DROP_DOWN_ARROW=318, RS3_ICON_DIRECTION_UP_32PX_2=501, RS3_ICON_DIRECTION_DOWN_32PX_2=502,
    RS3_ICON_DIRECTION_LEFT_32PX_2=511, RS3_ICON_DIRECTION_RIGHT_32PX_2=512,
    RS3_HUD_WINDOW_TOP_TILE=18196, RS3_HUD_WINDOW_BOTTOM_TILE=18197,
    RS3_CHILD_COMPACT_CLOSE_BUTTON=18444, RS3_CHILD_COMPACT_CLOSE_BUTTON_OVER=18445, RS3_ICON_TIMER_23PX=10432,
    RS3_AUDIO_OPTION_ICONS_5=505, BP3_MISSION_ICON_SKILL_ATTACK=4588, BP3_MISSION_ICON_SKILL_FLETCHING=6904,
    BP3_MISSION_ICON_SKILL_CONSTITUTION=4589} }
config = { Font = { MUSEO_SANS_15PT_REGULAR = { GetStringWidth = function(_, s) return #s * 7 end },
    -- "DONE": 36, 32, 31, 31, 24 (as in the client)
    NOTOSANS_BOLD_12 = { GetStringWidth = function(_, s) return #s * 9 end },
    NOTOSANS_BOLD_11 = { GetStringWidth = function(_, s) return #s * 8 end },
    NOTOSANS_BOLD_10 = { GetStringWidth = function(_, s) return #s * 7.75 end },
    NOTOSANS_10 = { GetStringWidth = function(_, s) return #s * 7.75 end },
    NOTOSANS_9 = { GetStringWidth = function(_, s) return #s * 6 end } },
  Cursor = { TOPLEVEL_V2_SCALE_HORZ = { id = 555 }, TOPLEVEL_V2_MOVE = { id = 556 } } }
INSTANCES = {}
STOPWATCHES = {} -- every stopwatch window made, oldest first
function playingNames() local n = {} for _, i in ipairs(INSTANCES) do if i.playing then n[#n+1] = i.name end end return table.concat(n, ",") end
ALT = false
Keyboard = { IsAvailable=function() return true end, IsBlocked=function() return false end, IsAltDown=function() return ALT end }
db = {}
-- the game clock: epoch minutes
var = { VarPlayer = { CLOCK_TIME_DATE_MINUTES = { value = 29000000 } } }
function setMinute(m) var.VarPlayer.CLOCK_TIME_DATE_MINUTES.value = m end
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
TimersModule.toStored = function(list, ...) LIVE["persistent-timers"] = list; return realToStored(list, ...) end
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
-- The PC's clock through Lua (src/time/system_clock.lua): as in the client,
-- math.randomseed() with no arguments returns the Unix time (SYS_TIME), then a
-- second seed. SYS_TIME nil (the default) fails it, as if it couldn't be used, so
-- the checks below get the game clock and the chat line unless they set it.
SYS_TIME, SYS_READS = nil, 0
_VERSION = "Lua 5.4" -- the client's (src/time/system_clock.lua reads it), whatever runs the specs
-- No `os` in the client: hidden here too (plain Lua's os.time would give the real
-- time). A check that sets `os = { time = ... }` gets that instead.
os = nil
local realRandomseed = math.randomseed
---@diagnostic disable-next-line: duplicate-set-field
math.randomseed = function(...)
  if select("#", ...) > 0 then return realRandomseed(...) end
  SYS_READS = SYS_READS + 1
  if SYS_TIME == nil then error("mock: no PC clock") end
  return SYS_TIME, 12345
end
-- Chat as seen in the client: Chat.AddMessage queues the line; the next logic
-- update delivers it to ChatMessage subscribers with a Unix-seconds timestamp, and
-- whatever text they leave is what the chat box shows (CHATLOG).
CHAT_OK, CHAT_TS, CHATLOG = false, nil, {}
local chatQueue = {}
chatSubs = {}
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
-- player activity and XP events (src/triggers/activity.lua, src/triggers/xp.lua): PROBE_SUBS[event][name] = callback
PROBE_SUBS = {}
for _, n in ipairs({ "KeyDown", "MiniMenuEntrySelected", "SkillTransmit" }) do
  PROBE_SUBS[n] = {}
  Event[n] = { Subscribe=function(name, f) PROBE_SUBS[n][name]=f end, Unsubscribe=function(name) PROBE_SUBS[n][name]=nil end }
end
-- Our own unsubscribes stay outside pcall (AGENTS.md): none inside a guard.run
-- (GUARD_DEPTH, counted by spec/ui_smoke.lua; the guard notes the error, and the
-- runner fails on it).
GUARD_DEPTH = 0
for _, n in ipairs({ "ChatMessage", "KeyDown", "MiniMenuEntrySelected", "SkillTransmit" }) do
  local unsubscribe = Event[n].Unsubscribe
  Event[n].Unsubscribe = function(name)
    assert(GUARD_DEPTH == 0, n .. " unsubscribed inside a guard.run")
    unsubscribe(name)
  end
end
Plugin = {
  HasPermission = function(p) return p == PluginPermissions.chatAccess and CHAT_OK end }
-- The game's login music volume (a client option), which "Custom volume" holds.
LOGIN_MUSIC = { setting = 40, min = 0, max = 255, sets = 0 }
---@diagnostic disable-next-line: duplicate-set-field
function LOGIN_MUSIC:Set(v) self.setting = v; self.setType = math.type(v); self.sets = self.sets + 1; return true end
game = { options = { VolumeLoginMusic = LOGIN_MUSIC } }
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
buttons = {}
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
    function b:SetDisabled(d) self.disabled = d end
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
    function c:pick(i) self.id = i; if onChange then onChange(self, i, "x") end end
    -- PrettyUI 1.3.0's ordered combo box: its list's entry-click handler selects, then closes
    if o.entries[1] and o.entries[1].order then
      c.open = false
      -- opening empties the field: queued as PrettyUI's own text, whose content event
      -- never comes (as in the client), then filtered
      c._pendingInputContents = {}
      function c:_Open() self.open = true; self._pendingInputContents[#self._pendingInputContents + 1] = ""
        self:_Filter(""); self.dropdown.root:MoveToFront() end
      -- the player's typing: PrettyUI's content handler skips its own queued text
      function c:typeText(s)
        for i, pending in ipairs(self._pendingInputContents) do
          if pending == s then for _ = 1, i do table.remove(self._pendingInputContents, 1) end return end
        end
        self:_Filter(s)
      end
      function c:Select(entryID, trigger) self.id = entryID; if trigger and onChange then onChange(self, entryID, "x") end return true end
      function c:_Close() self.open = false end
      c.dropdown = { _onEntryClick = function(_, entryID) c:Select(entryID, true); c:_Close() end,
        entriesByID = {}, rebuilds = 0, root = comp(LAYER) }
      function c.dropdown:_RebuildRows() self.rebuilds = self.rebuilds + 1 end
      function c.dropdown:SetSelected() end
      if not COMBO_NO_SCROLL then function c.dropdown:SetScrollPosition() end end -- a later PrettyUI's may not have it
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
    -- like PrettyUI's FancyButton (a SimpleButton has neither)
    function b:SetText(t) self.label = t end
    function b:SetVariant(v) self.variant = v end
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
    -- PrettyUI 1.3.3 allocates the entry's components by these options' policy:
    -- without "auto", legacy (and its console notice)
    assert(o.categoryID == "auto", "a buff bar entry without categoryID = \"auto\"")
    -- like PrettyUI 1.3.0's handles: its entry (with its background) by id, in its bar
    local h = { kind = kind, o = o, live = true, _id = #BUFFS + 1000 * (MOCK_BUFF_IDS or 0),
      _bar = { entriesByID = {} } }
    MOCK_BUFF_IDS = (MOCK_BUFF_IDS or 0) + 1
    -- (and, with a tooltip, the layer it hangs on: click-through, as PrettyUI 1.4.0
    -- makes it; 1.3.3 left it taking the mouse)
    local target = o.tooltip ~= nil and comp(nil) or nil
    if target then target.clickthrough = true end
    h._bar.entriesByID[h._id] = { background = { rgba = o.backgroundRgba or 0 }, tooltipTarget = target }
    function h:click() local t = self._bar.entriesByID[self._id].tooltipTarget
      if t.clickthrough then return nil end -- the click goes to the game instead
      return t.hooks[ui.Hook.ONCLICK]() end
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
  -- `hover` (PrettyUI's hoverHandlers) replaces showing on mouse-over and hiding on
  -- leave; t:over() and t:leave() stand in for the pointer.
  Tooltip = { attach = function(target, parent, v, hover)
      -- `text` is the text, whether given as a string or in options (`spec`: its options)
      local t = track({ text = type(v) == "table" and v.text or v, spec = v, target = target, parent = parent, hover = hover, shown = false })
      function t:SetText(x) self.text = x end
      function t:Show() self.shown = true end
      function t:Hide() self.shown = false; self.hides = (self.hides or 0) + 1 end
      function t:over() if self.hover and self.hover.onMouseOver then self.hover.onMouseOver(self) else self:Show() end end
      function t:leave() if self.hover and self.hover.onMouseLeave then self.hover.onMouseLeave(self) else self:Hide() end end
      TIPS[#TIPS+1] = t; return t end,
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
    if o.title and o.title:find("FINISHED") then POPUP = w
    elseif o.title == "STOPWATCH" then STOPWATCHES[#STOPWATCHES + 1] = w
    else WINDOW = w end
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
function btn(sprite, n) local k = 0
  for _, b in ipairs(buttons) do if objs[b] and b.sprite == sprite and not (b.root and b.root.hidden) then
    k = k + 1; if k == (n or 1) then return b end end end end
function rowsShown() local n = 0 for _, b in ipairs(buttons) do if objs[b] and b.sprite == "MENU" then n = n + 1 end end return n end
function fieldsOf(w) local f = {} for _, a in ipairs(w.added) do if a.GetText then f[#f+1] = a end end return f end
function ticks(n) for _ = 1, n do logic() end end
function popupShows(text)
  if not POPUP or not objs[POPUP] then return false end
  for _, k in ipairs(POPUP.content.kids) do if k.content == text then return true end end
  return false
end

-- Helpers shared by the area files (each first written for one of them).
function barClose()
  for _, k in ipairs(LAYER.kids) do
    if (k.spriteID == 18444 or k.spriteID == 18445) and not k.dead then return k end
  end
end
function nextMinute() setMinute(var.VarPlayer.CLOCK_TIME_DATE_MINUTES.value + 1) end
M0 = 29000100
function L() return LIVE["persistent-timers"] end -- the plugin's live list
function overlayText(s)
  local function walk(c)
    for _, k in ipairs(c.kids or {}) do
      if k.content == s or walk(k) then return true end
    end
  end
  return walk(PANEL.content)
end
function cells()
  local out = {}
  for _, k in ipairs(PANEL.content.kids) do if k.kids and #k.kids >= 4 then
    out[#out + 1] = setmetatable({ y = k.y + PANEL.dock.scroll.root.y }, { __index = k }) end end
  return out
end
function dragLayer()
  local found
  for _, k in ipairs(LAYER.kids) do if not k.dead and k.hooks and k.hooks[ui.Hook.ONHOLD] and k.hooks[ui.Hook.ONRELEASE] then found = k end end
  return found
end
