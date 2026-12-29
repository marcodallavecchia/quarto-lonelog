-- Tag grammar + accumulation ("tags accumulate", Lonelog §4.1).
--   [Type:Name|value|value...]   define / update
--   [#Type:Name]                 reference (changes nothing)
-- T.parse_tag: string -> tag with values classified by what they are
-- Store:apply: folds a tag into its element's running state and records a snapshot
local U = require('ll.util')
local T = {}

-- Type metadata: display names and the order used by the index and the codex.
T.TYPES = {}
for i, t in ipairs({
  { 'PC', 'Player character', 'Player characters' }, { 'N', 'NPC', 'NPCs' }, { 'F', 'Foe', 'Foes' },
  { 'Faction', 'Faction', 'Factions' }, { 'L', 'Location', 'Locations' }, { 'R', 'Room', 'Rooms' },
  { 'Thread', 'Thread', 'Threads' }, { 'Quest', 'Quest', 'Quests' }, { 'Goal', 'Goal', 'Goals' },
  { 'E', 'Event', 'Events' }, { 'Clock', 'Clock', 'Clocks' }, { 'Track', 'Track', 'Tracks' },
  { 'Timer', 'Timer', 'Timers' }, { 'Inv', 'Item', 'Inventory' }, { 'Wealth', 'Wealth', 'Wealth' },
  { 'Loot', 'Loot', 'Loot' }, { 'Party', 'Party', 'Party' }, { 'Deck', 'Deck', 'Decks' },
  { 'Unit', 'Unit', 'Units' }, { 'Force', 'Force', 'Forces' }, { 'Scenario', 'Scenario', 'Scenarios' },
  { 'Advance', 'Advancement', 'Advancements' }, { 'OOC', 'Table note', 'Table notes' },
}) do T.TYPES[t[1]] = { label = t[2], plural = t[3], order = i } end
function T.type_info(ty) return T.TYPES[ty] or { label = ty, plural = ty .. 's', order = 100 } end

T.DIRS = { N = 1, S = 1, E = 1, W = 1, NE = 1, NW = 1, SE = 1, SW = 1, U = 1, D = 1 }

-- Hit-point-like stats never drop below 0.
local HP = { hp = 1, health = 1, ['hit points'] = 1, hits = 1, wounds = 1, structure = 1 }
function T.is_hp(label) return HP[(label or ''):lower()] ~= nil end

-- ---------------------------------------------------------------------------
-- Value classification
-- ---------------------------------------------------------------------------
local function parse_cat_items(rest)
  local items = {}
  rest = U.trim(rest)
  if rest == '' or rest:lower() == 'none' then return items, true end
  for _, piece in ipairs(U.split_top(rest, ',')) do
    piece = U.trim(piece)
    if piece ~= '' then
      local op, v = 'set', piece
      local sign, body = piece:match('^([%+%-])%s*(%D.*)$')
      if sign then op, v = (sign == '+') and 'add' or 'rm', body end
      items[#items + 1] = { op = op, v = U.trim(v:match('>%s*(.+)$') or v) }
    end
  end
  return items, false
end

-- Armor "CT22/RT18/LT18" or "CT22>2/RT18"
local function parse_armor(rest)
  local locs = {}
  for piece in rest:gmatch('[^/]+') do
    local code, a, to = piece:match('^%s*(%u%u?)%s*(%-?%d+)%s*>%s*(%-?%d+)%s*$')
    if not code then code, a = piece:match('^%s*(%u%u?)%s*(%-?%d+)%s*$') end
    if not code then return nil end
    locs[#locs + 1] = { code = code, v = tonumber(to or a), from = to and tonumber(a) }
  end
  return #locs > 0 and locs or nil
end

function T.classify_value(raw)
  local s = U.trim((raw:gsub('→', '>')))          -- "→" and ">" are equivalent inside tags
  if s == '' then return nil end
  s = s:gsub('^[xX]%s*([%+%-]?%d)', '×%1')         -- "x5" is accepted as "×5"

  -- ×N counts: ×6  ×-1  ×+2  ×3>1
  local sign, n1, rest = s:match('^×%s*([%+%-]?)(%d+)(.*)$')
  if n1 then
    local to = rest:match('^%s*>%s*(%d+)')
    if to then return { k = 'count', op = 'change', from = tonumber(n1), v = tonumber(to), raw = s } end
    local n = tonumber(n1) * (sign == '-' and -1 or 1)
    return { k = 'count', op = sign == '' and 'set' or 'delta', v = n, raw = s }
  end
  -- category:value,value (the first colon decides)
  local cat, crest = s:match('^([%a][%w_]*)%s*:%s*(.*)$')
  if cat then
    local items, cleared = parse_cat_items(crest)
    return { k = 'cat', cat = cat, items = items, cleared = cleared, raw = s }
  end
  local arest = s:match('^[Aa]rmor%s+(%u%u?%s*%-?%d.*)$')
  local locs = arest and parse_armor(arest)
  if locs then return { k = 'armor', locs = locs, raw = s } end
  -- old>new: stat change, die step, or plain replacement
  local from, to = s:match('^(.-)%s*>%s*(.+)$')
  if from and from ~= '' then
    local l1, a = from:match('^(%a[%w ]-)%s+(%-?[%d%.]+)$')
    if l1 and to:match('^%-?[%d%.]+$') then return { k = 'stat', label = l1, op = 'change', from = tonumber(a), v = tonumber(to), raw = s } end
    local d1, da = from:match('^(%a[%w ]-)%s+(d%d+)$')
    if d1 and (to:match('^d%d+$') or to:lower() == 'depleted') then return { k = 'die', label = d1, v = to, from = da, raw = s } end
    local g1, ga = from:match('^(%u%a?)(%d+)$')                      -- Lv4>Lv5  Ld8>7
    local gb = g1 and (to:match('^' .. g1 .. '(%d+)$') or to:match('^(%d+)$'))
    if gb then return { k = 'stat', label = g1, op = 'change', from = tonumber(ga), v = tonumber(gb), raw = s } end
    return { k = 'repl', from = from, to = to, raw = s }
  end
  -- delta: HP-2  Gold+15  charges-1 (sign touches the label), or "Gold -5"
  local dl, dsign, dn = s:match('^(%a[%w ]-)([%+%-])(%d+)$')
  if dl and not dl:match('%s$') then return { k = 'stat', label = dl, op = 'delta', v = tonumber(dn) * (dsign == '-' and -1 or 1), raw = s } end
  dl, dn = s:match('^(%a[%w ]-)%s+%-(%d+)$')
  if dl then return { k = 'stat', label = dl, op = 'delta', v = -tonumber(dn), raw = s } end
  -- usage die: Supply d8 / Supply depleted
  local ul, ud = s:match('^(%a[%w ]-)%s+(d%d+)$')
  if not ul then ul, ud = s:match('^(%a[%w ]-)%s+(depleted)$') end
  if ul then return { k = 'die', label = ul, v = ud, raw = s } end
  -- set: HP 8  HP 12/15  ATK +3  charges 2/5  HP 3 each
  local sl, sv, srest = s:match('^(%a[%w ]-)%s+([%+%-]?%d[%d%./]*)(.*)$')
  if sl and (srest:match('^%s*$') or srest:match('^%s*each%s*$')) then
    local each = srest:match('each') and 'each' or nil
    local cur, mx = sv:match('^([%+%-]?%d+%.?%d*)/(%d+%.?%d*)$')
    local v = tonumber(((cur or sv):gsub('^%+', '')))
    if v then return { k = 'stat', label = sl, op = 'set', v = v, max = tonumber(mx), raw = s, each = each } end
  end
  -- glued stats: WS4 / Ld8, and their changes Lv4>Lv5 (handled above)
  local cl, cn = s:match('^(%u%a?)(%d+)$')          -- WS4 / Ld8
  if cl then return { k = 'stat', label = cl, op = 'set', v = tonumber(cn), raw = s } end
  local rm = s:match('^%-%s*(%D.*)$')
  if rm then return { k = 'rm', v = U.trim(rm), raw = s } end
  return { k = 'plain', v = U.trim(s:match('^%+%s*(.+)$') or s), raw = s }
end

-- ---------------------------------------------------------------------------
-- Tag parsing
-- ---------------------------------------------------------------------------
function T.is_tag(s) return s:match('^%[#?[%a][%w_]*%s*:') ~= nil end

-- Clock/Track: "Alert 1/6" "Alert+1"; Timer: "Dawn 3" "Dawn-1"; legacy [E:Name X/Y] is a clock (core §4.1.3)
local function split_counter(ty, namepart)
  namepart = U.trim(namepart)
  local progress = ty == 'Clock' or ty == 'Track' or ty == 'Timer'
  if ty ~= 'E' and not progress then return namepart end
  local nm, cur, mx = namepart:match('^(.-)%s+(%d+)%s*/%s*(%d+)$')
  if not nm and progress then nm, cur, mx = namepart:match('^(.-)(%d+)%s*/%s*(%d+)$') end
  if nm and nm ~= '' then return U.trim(nm), { op = 'set', v = tonumber(cur), max = tonumber(mx) } end
  if not progress then return namepart end
  local sgn, d
  nm, sgn, d = namepart:match('^(.-)%s*([%+%-])%s*(%d+)$')
  if nm and nm ~= '' then return U.trim(nm), { op = 'delta', v = tonumber(d) * (sgn == '-' and -1 or 1) } end
  if ty == 'Timer' then
    nm, cur = namepart:match('^(.-)%s+(%d+)$')
    if nm then return U.trim(nm), { op = 'set', v = tonumber(cur) } end
  end
  return namepart
end

-- Tag forms deprecated in v1.7 that readers must still understand (core §E.3). Returns the name.
local ROOM_STATUS = { unexplored = 1, active = 1, explored = 1, cleared = 1, looted = 1, locked = 1, trapped = 1, collapsed = 1, safe = 1 }
local function legacy_forms(ty, name, vals)
  local base, n = name:match('^(.-%S)%s*×%s*(%d+)$')                 -- [N:Bandits×6] = [N:Bandits|×6]
  if base then
    table.insert(vals, 1, T.classify_value('×' .. n))
    return base
  end
  if ty == 'Wealth' then                                             -- [Wealth:Gold 45], [Wealth:Gold+15]: no owner,
    local cur, sign, amount = name:match('^(%a[%a ]-)%s*([%+%-]?)(%d+)$')   -- so the currency is the element
    if cur then
      table.insert(vals, 1, T.classify_value('×' .. sign .. amount))
      return cur
    end
  elseif ty == 'R' and vals[1] and vals[1].k == 'plain' and ROOM_STATUS[vals[1].v:lower()] then
    for _, v in ipairs(vals) do if v.k == 'cat' and v.cat:lower() == 'status' then return name end end
    vals[1] = T.classify_value('status:' .. vals[1].v)               -- [R:3|cleared|library] = [R:3|status:cleared|library]
  end
  return name
end

function T.parse_tag(raw)
  local body = raw:match('^%[(.*)%]$')
  if not body then return nil end
  body = body:gsub('%s*\n%s*', ' ')
  local ref = body:sub(1, 1) == '#'
  local ty, rest = body:sub(ref and 2 or 1):match('^([%a][%w_]*)%s*:%s*(.*)$')
  if not ty then return nil end
  local parts = U.split_top(rest, '|')
  local name, counter = split_counter(ty, parts[1] or '')
  if ty == 'E' and counter then ty = 'Clock' end
  local vals = {}
  -- Partylog: "[Loot: -Ancient Silver Ring]" takes the item out of the shared loot
  if ty == 'Loot' and name:match('^%-%s*%S') then
    name = U.trim(name:sub(2))
    vals = { T.classify_value('-unassigned'), T.classify_value('claimed') }
  end
  for i = 2, #parts do vals[#vals + 1] = T.classify_value(parts[i]) end
  if not ref then name = legacy_forms(ty, name, vals) end
  -- a category repeated within one tag is one list: "rule:Night fight|rule:Reinforcements"
  local cats, merged = {}, {}
  for _, v in ipairs(vals) do
    local first = v.k == 'cat' and cats[v.cat:lower()]
    if first and not v.cleared then
      for _, it in ipairs(v.items) do first.items[#first.items + 1] = it end
      first.raw, first.cleared = first.raw .. ' | ' .. v.raw, false
    else
      if v.k == 'cat' then cats[v.cat:lower()] = v end
      merged[#merged + 1] = v
    end
  end
  vals = merged
  return { type = ty, name = name, ref = ref, vals = vals, counter = counter, raw = raw }
end

-- What a tag writes, as short text for timelines ("HP-4", "Open>Closed", "+1").
function T.change_text(tag)
  local bits, c = {}, tag.counter
  if c then bits[1] = c.op == 'set' and (c.v .. (c.max and ('/' .. c.max) or '')) or ((c.v >= 0 and '+' or '') .. c.v) end
  for _, v in ipairs(tag.vals) do bits[#bits + 1] = v.raw end
  return #bits > 0 and table.concat(bits, ' | ') or nil
end

-- ---------------------------------------------------------------------------
-- State store (accumulation)
-- ---------------------------------------------------------------------------
local Store = {}
Store.__index = Store
function T.new_store() return setmetatable({ elems = {}, order = {}, snaps = {}, issues = {} }, Store) end
-- log checks: likely mistakes, reported as render warnings
function Store:warn(where, msg) self.issues[#self.issues + 1] = { where = where, msg = msg } end
local function key_of(ty, name) return ty .. ':' .. name:lower() end
function Store:get(ty, name) return self.elems[key_of(ty, name)] end

local function list_remove(list, v)
  v = v:lower()
  for i = #list, 1, -1 do if list[i]:lower() == v then table.remove(list, i) end end
end
local function list_add(list, v)
  for _, x in ipairs(list) do if x:lower() == v:lower() then return end end
  list[#list + 1] = v
end

local function set_stat(e, label, fields)
  local lk = label:lower()
  local st = e.stats[lk]
  if not st then st = { label = label }; e.stats[lk] = st; e.statorder[#e.statorder + 1] = lk end
  for k, v in pairs(fields) do st[k] = v end
  return st
end

-- `sib` is the same character's other sheet ([PC:Wren] <-> [Wealth:Wren]): their shared stats stay in sync,
-- and a delta with no known base may start from the value kept there.
local THREADLIKE = { Thread = true, Quest = true, Goal = true }
local THREAD_STATE = { open = 1, closed = 1, abandoned = 1, resolved = 1, completed = 1, complete = 1, done = 1, failed = 1 }
local function apply_value(e, v, sib)
  local k = v.k
  if k == 'plain' then
    -- a thread holds one state: restating it (deprecated, core §E.3) replaces the earlier one
    if THREADLIKE[e.type] and THREAD_STATE[v.v:lower()] then
      for i = #e.plain, 1, -1 do if THREAD_STATE[e.plain[i]:lower()] then table.remove(e.plain, i) end end
    end
    list_add(e.plain, v.v)
  elseif k == 'rm' then
    list_remove(e.plain, v.v)
    for _, c in ipairs(e.catorder) do list_remove(e.cats[c], v.v) end
  elseif k == 'repl' then list_remove(e.plain, v.from); list_add(e.plain, v.to)
  elseif k == 'cat' then
    local ck = v.cat:lower()
    if not e.cats[ck] then e.cats[ck] = {}; e.catorder[#e.catorder + 1] = ck end
    local list = e.cats[ck]
    list.name = v.cat
    local replace = v.cleared
    for _, it in ipairs(v.items) do if it.op == 'set' then replace = true end end
    if replace then for i = #list, 1, -1 do list[i] = nil end end
    for _, it in ipairs(v.items) do if it.op == 'rm' then list_remove(list, it.v) else list_add(list, it.v) end end
  elseif k == 'count' then
    e.count = math.max(0, v.op == 'delta' and (e.count or 0) + v.v or v.v)
  elseif k == 'stat' then
    local lk = v.label:lower()
    local st, sst = e.stats[lk], sib and sib.stats[lk]
    if v.op ~= 'delta' then
      st = set_stat(e, v.label, { v = v.v, max = v.max, rel = false, each = v.each,
        peak = math.max(st and st.peak or v.v, v.v, v.max or v.v) })
    else
      if (not st or st.v == nil or st.rel) and sst and sst.v ~= nil and not sst.rel then
        st = set_stat(e, v.label, { v = sst.v, max = sst.max, peak = sst.peak, rel = false })
      end
      if st and st.v then
        st.v = st.v + v.v
        if T.is_hp(v.label) and st.v < 0 then st.v = 0 end
        if st.peak and st.v > st.peak then st.peak = st.v end
      else
        st = set_stat(e, v.label, { v = v.v, rel = true })
      end
    end
    if sst then
      if st.rel and sst.rel then sst.v = st.v
      elseif not st.rel then sst.v, sst.max, sst.peak, sst.rel = st.v, st.max or sst.max, st.peak, false end
    end
  elseif k == 'die' then set_stat(e, v.label, { die = v.v, v = nil })
  elseif k == 'armor' then
    e.armor = e.armor or { order = {}, loc = {} }
    for _, l in ipairs(v.locs) do
      local cell = e.armor.loc[l.code]
      if not cell then
        e.armor.loc[l.code] = { v = l.v, max = l.from or l.v }
        e.armor.order[#e.armor.order + 1] = l.code
      else
        cell.v, cell.max = l.v, math.max(cell.max, l.v)
      end
    end
  end
end

-- a room status that puts the party inside it (for the exploration trail)
local VISIT = { active = true, explored = true, cleared = true }

-- Apply a parsed tag; returns (elem, snapshot id). summary: the tag restates state (a DUNGEON
-- STATUS or RESOURCES block), so a room status there is not a visit.
function Store:apply(tag, where, summary)
  -- [Inv:Torch-1] = [Inv:Torch|×-1] (deprecated, core §E.3), when Torch is known and "Torch-1" is not
  if tag.type == 'Inv' and not tag.ref and not self:get('Inv', tag.name) then
    local base, sign, n = tag.name:match('^(.-%S)%s*([%+%-])(%d+)$')
    if base and self:get('Inv', base) then
      tag.name = base
      table.insert(tag.vals, 1, T.classify_value('×' .. sign .. n))
    end
  end
  local ty, name = tag.type, tag.name
  local key = key_of(ty, name)
  local e = self.elems[key]
  if not e then
    e = { type = ty, name = name, order = #self.order + 1, key = key, first = where,
      plain = {}, cats = {}, catorder = {}, stats = {}, statorder = {}, mentions = {} }
    self.elems[key] = e
    self.order[#self.order + 1] = key
  end
  if not tag.ref then
    local sib = self.elems[key_of(({ PC = 'Wealth', Wealth = 'PC' })[ty] or '', name)]
    for _, v in ipairs(tag.vals) do
      -- a change with nothing to change from: "HP-2" before any "HP 6", "×-1" before any "×3"
      local lk = v.k == 'stat' and v.op == 'delta' and v.label:lower()
      if lk and not (e.stats[lk] or (sib and sib.stats[lk] and sib.stats[lk].v ~= nil)) then
        self:warn(where, string.format('%s changes %s on %s:%s, but %s was never set', v.raw, v.label, ty, name, v.label))
      elseif v.k == 'count' and v.op == 'delta' and e.count == nil then
        self:warn(where, string.format('%s on %s:%s, but no count was set before', v.raw, ty, name))
      end
      apply_value(e, v, sib)
    end
    local cc = tag.counter
    if cc and cc.op == 'set' and cc.max and cc.v > cc.max then
      self:warn(where, string.format('%s:%s is set to %d/%d, past its maximum', ty, name, cc.v, cc.max))
    end
    if cc and cc.op == 'delta' and not (e.counter and e.counter.v) then
      self:warn(where, string.format('%s:%s changes by %+d, but it was never set', ty, name, cc.v))
    end
    if cc then
      local c = e.counter or {}
      c.v = cc.op == 'set' and cc.v or (c.v or 0) + cc.v
      c.max = cc.max or c.max
      if c.max and c.v > c.max then c.v = c.max end
      c.v = math.max(0, c.v)
      e.counter = c
    end
  end
  local id, visit = self:snapshot(e), nil
  if ty == 'R' and not tag.ref and not summary then
    for _, v in ipairs(tag.vals) do
      if v.k == 'cat' and v.cat:lower() == 'status' then
        for _, it in ipairs(v.items) do visit = visit or (it.op ~= 'rm' and VISIT[it.v:lower()]) or nil end
      end
    end
  end
  e.mentions[#e.mentions + 1] = { where = where, snap = id, ref = tag.ref or nil, visit = visit,
    change = not tag.ref and T.change_text(tag) or nil }
  return e, id
end

function Store:snapshot(e)
  local snap = { type = e.type, name = e.name, key = e.key, count = e.count }
  if #e.plain > 0 then snap.plain = U.copy(e.plain) end
  for _, ck in ipairs(e.catorder) do
    local l = e.cats[ck]
    if #l > 0 then
      snap.cats = snap.cats or {}
      snap.cats[#snap.cats + 1] = { name = l.name, items = { table.unpack(l) } }
    end
  end
  for _, lk in ipairs(e.statorder) do
    local st = e.stats[lk]
    snap.stats = snap.stats or {}
    snap.stats[#snap.stats + 1] = { label = st.label, v = st.v, max = st.max, peak = st.peak, die = st.die, rel = st.rel or nil, each = st.each }
  end
  if e.counter then snap.counter = { v = e.counter.v, max = e.counter.max } end
  if e.armor then
    snap.armor = {}
    for _, code in ipairs(e.armor.order) do
      local c = e.armor.loc[code]
      snap.armor[#snap.armor + 1] = { code = code, v = c.v, max = c.max }
    end
  end
  self.snaps[#self.snaps + 1] = snap
  return #self.snaps
end

-- Current state, without recording a snapshot.
function Store:current(ty, name)
  local e = self:get(ty, name)
  if not e then return nil end
  local id = self:snapshot(e)
  local snap = self.snaps[id]
  self.snaps[id] = nil
  return snap
end

-- Elements sorted for display: by type order, then first appearance.
function Store:sorted(types)
  local list = {}
  for _, k in ipairs(self.order) do
    local e = self.elems[k]
    if not types or types[e.type] then list[#list + 1] = e end
  end
  table.sort(list, function(a, b)
    local oa, ob = T.type_info(a.type).order, T.type_info(b.type).order
    if oa ~= ob then return oa < ob end
    return a.order < b.order
  end)
  return list
end

-- ---------------------------------------------------------------------------
-- Status: a one-word summary for chips, filters and the index. Returns label, slug (or nil).
-- ---------------------------------------------------------------------------
local function find_word(list, words)
  for i = #list, 1, -1 do
    local lv = list[i]:lower()
    for _, w in ipairs(words) do
      if lv == w or lv:find('%f[%a]' .. w .. '%f[%A]') then return w end
    end
  end
end
local GONE = { 'dead', 'killed', 'destroyed', 'petrified', 'fled', 'routed', 'captured', 'missing' }

function T.status_of(ty, snap)
  if not snap then return nil end
  local plain, sc = snap.plain or {}, {}
  for _, c in ipairs(snap.cats or {}) do if c.name:lower() == 'status' then sc = c.items end end
  local function out(w) return U.cap(w), (w:gsub('[^%w]', '')) end
  local last = plain[#plain] and plain[#plain]:lower()
  if ty == 'Thread' or ty == 'Quest' or ty == 'Goal' then
    return out(find_word(plain, { 'closed', 'abandoned', 'resolved', 'completed', 'complete', 'done', 'failed' }) or last or 'open')
  elseif ty == 'Clock' or ty == 'Track' or ty == 'Timer' then
    local w, c = find_word(plain, { 'closed', 'resolved', 'abandoned', 'stopped' }), snap.counter
    if w then return out(w) end
    if c and ty == 'Timer' and c.v and c.v <= 0 then return out('expired') end
    if c and c.max and c.v and c.v >= c.max then return out(ty == 'Track' and 'complete' or 'filled') end
    return out('running')
  elseif ty == 'PC' or ty == 'N' or ty == 'F' or ty == 'Unit' then
    local w = find_word(plain, GONE) or find_word(sc, GONE)
    if w then return out(w) end
    for _, st in ipairs(snap.stats or {}) do
      if T.is_hp(st.label) and st.v and not st.rel and st.v <= 0 then return out('down') end
    end
    if snap.count == 0 and ty ~= 'PC' then return out('defeated') end   -- [F:Goblins|×0]
    return out(sc[#sc] and sc[#sc]:lower() or 'active')
  elseif ty == 'R' then
    if sc[1] then return out(sc[1]:lower()) end
  elseif ty == 'Loot' then
    return out(find_word(plain, { 'claimed' }) or last or 'unassigned')
  elseif ty == 'Inv' then
    local w = find_word(plain, { 'consumed', 'depleted', 'used', 'lost', 'broken', 'destroyed', 'given' })
    return out(w or (snap.count == 0 and 'used up') or 'held')
  end
end

-- The snapshot minus the values that only repeat the status label (the index shows the label as a pill).
function T.without_status(snap, label)
  if not snap or not label then return snap end
  local l, c = label:lower(), U.copy(snap)
  local function keep(list)
    local o = {}
    for _, p in ipairs(list or {}) do if p:lower() ~= l then o[#o + 1] = p end end
    return o
  end
  c.plain, c.cats = keep(snap.plain), {}
  for _, ct in ipairs(snap.cats or {}) do
    if ct.name:lower() ~= 'status' then c.cats[#c.cats + 1] = ct
    else
      local items = keep(ct.items)
      if #items > 0 then c.cats[#c.cats + 1] = { name = ct.name, items = items } end
    end
  end
  return c
end

function T.stat_text(st)
  if st.die then return st.label .. ' ' .. st.die end
  if st.v == nil then return st.label end
  return st.label .. ' ' .. st.v .. (st.max and ('/' .. st.max) or '')
end

-- ---------------------------------------------------------------------------
-- Shared by both renderers
-- ---------------------------------------------------------------------------
-- "R3" / "3" -> "R3"; any other name as written
function T.display_name(ty, name)
  if ty ~= 'R' then return name end
  if name:match('^[Rr]%d%w*$') then return 'R' .. name:sub(2) end
  return 'R' .. name
end

function T.find_stat(snap, label)
  for _, st in ipairs(snap and snap.stats or {}) do if st.label:lower() == label:lower() then return st end end
end

-- "S3 · Session 2"
function T.where_text(w)
  if not w then return '' end
  local s, ses = w.scene or '', w.session or ''
  if ses == '' then return s end
  return s ~= '' and (s .. ' · ' .. ses) or ses
end

-- current state of every room
function T.rooms(store)
  local list = {}
  for _, e in ipairs(store:sorted({ R = true })) do
    local snap = store:current(e.type, e.name)
    -- the last recorded state, so a click on the map can show "at this point in the story"
    snap.sid = #e.mentions > 0 and e.mentions[#e.mentions].snap or nil
    list[#list + 1] = snap
  end
  return list
end

-- Room names in the order the log enters them, repeats collapsed.
function T.trail(store)
  local ev, out = {}, {}
  for _, e in ipairs(store:sorted({ R = true })) do
    for _, m in ipairs(e.mentions) do if m.visit then ev[#ev + 1] = { m.snap, e.name } end end
  end
  table.sort(ev, function(a, b) return a[1] < b[1] end)
  for _, v in ipairs(ev) do if out[#out] ~= v[2] then out[#out + 1] = v[2] end end
  return out
end

-- [#Type:Name] for an element no tag defines (the cover's front matter counts)
function Store:check_refs()
  for _, k in ipairs(self.order) do
    local e, defined = self.elems[k], false
    for _, m in ipairs(e.mentions) do if not m.ref then defined = true; break end end
    if not defined then
      self:warn(e.first, string.format('[#%s:%s] refers to an element no [%s:%s] tag defines', e.type, e.name, e.type, e.name))
    end
  end
end

-- ---------------------------------------------------------------------------
-- What changed between two points of the log (snapshot ids from < id <= to), for session summaries.
-- Returns { { e =, snap = (last state), changes = { {label=, text=} | {label=, from=, to=} } } } in index order.
-- ---------------------------------------------------------------------------
local QUIET = { active = 1, open = 1, running = 1, held = 1, unassigned = 1 }   -- statuses not worth saying for a new element

-- values added (+x) and removed (−x), in log order; skip: words not to mention
local function set_diff(o, before, after, skip, prefix)
  local function has(list, v) for _, x in ipairs(list or {}) do if x:lower() == v:lower() then return true end end end
  local d = {}
  for _, v in ipairs(after or {}) do if not skip[v:lower()] and not has(before, v) then d[#d + 1] = '+' .. v end end
  for _, v in ipairs(before or {}) do if not skip[v:lower()] and not has(after, v) then d[#d + 1] = '−' .. v end end
  if #d > 0 then o[#o + 1] = { label = prefix, text = table.concat(d, ', ') } end
end
local function cats_of(snap)
  local m = {}
  for _, c in ipairs(snap and snap.cats or {}) do m[c.name:lower()] = c.items end
  return m
end
local function counter_text(c) return c and c.v and (c.v .. (c.max and ('/' .. c.max) or '')) end
local function stat_val(st) return st and (st.die or (st.v ~= nil and not st.rel and tostring(st.v)) or nil) end

local function diff(ty, b, a)
  local o, la = {}, T.status_of(ty, a)
  if not b then
    o[1] = { text = 'new' }
    if la and not QUIET[la:lower()] then o[2] = { text = la:lower() } end
    if counter_text(a.counter) then o[#o + 1] = { text = counter_text(a.counter) } end
    if a.count then o[#o + 1] = { text = '×' .. a.count } end
    return o
  end
  local lb = T.status_of(ty, b)
  if la ~= lb and la then o[#o + 1] = { from = lb and lb:lower() or '–', to = la:lower() } end
  local kb, ka = counter_text(b.counter), counter_text(a.counter)
  if ka and ka ~= kb then o[#o + 1] = { from = kb or '–', to = ka } end
  if a.count and a.count ~= b.count then o[#o + 1] = { from = b.count and ('×' .. b.count) or '–', to = '×' .. a.count } end
  for _, st in ipairs(a.stats or {}) do
    local va, vb = stat_val(st), stat_val(T.find_stat(b, st.label))
    if va and va ~= vb then o[#o + 1] = { label = st.label, from = vb or '–', to = va } end
  end
  -- values that only restate the status word are already said above
  local skip = { [(la or ''):lower()] = true, [(lb or ''):lower()] = true }
  set_diff(o, b.plain, a.plain, skip, nil)
  local cb, ca = cats_of(b), cats_of(a)
  local function cat(name)
    local k = name:lower()
    set_diff(o, cb[k], ca[k], skip, k ~= 'status' and name or nil)
  end
  for _, c in ipairs(a.cats or {}) do cat(c.name) end
  for _, c in ipairs(b.cats or {}) do if not ca[c.name:lower()] then cat(c.name) end end
  return o
end

function T.changes(store, from, to)
  local out = {}
  for _, e in ipairs(store:sorted()) do
    local before, after, changed
    for _, m in ipairs(e.mentions) do
      if m.snap <= from then before = m.snap
      elseif m.snap <= to then after = m.snap; changed = changed or not m.ref end
    end
    if changed then
      local list = diff(e.type, before and store.snaps[before], store.snaps[after])
      if #list > 0 then out[#out + 1] = { e = e, snap = after, changes = list } end
    end
  end
  return out
end

-- roster flags worth showing at a glance; the first two put the combatant out of the fight
T.FLAGS = { dead = 'out', fled = 'out', wounded = true, staggered = true, broken = true, routed = true }

-- Cover field text with tags in it: { 'text', tagseg, ... }; tags are applied to the store.
function T.cover_parts(store, text)
  local parts, pos = {}, 1
  while true do
    local s, e = text:find('%[#?[%a][%w_]*:.-%]', pos)
    if not s then break end
    if s > pos then parts[#parts + 1] = text:sub(pos, s - 1) end
    local tag = T.parse_tag(text:sub(s, e))
    if tag then
      local _, snap = store:apply(tag, { scene = 'cover' })
      parts[#parts + 1] = { tag = tag, snap = snap, key = key_of(tag.type, tag.name) }
    else parts[#parts + 1] = text:sub(s, e) end
    pos = e + 1
  end
  if pos <= #text then parts[#parts + 1] = text:sub(pos) end
  return parts
end

return T
