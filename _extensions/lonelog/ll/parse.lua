-- Lonelog parser: text of one notation block -> list of structured items.
-- Core notation (@ ? d: tbl: -> =>), tags, scenes, meta notes, and the add-ons: Combat, Dungeon
-- Crawling, Resource Tracking, Dice and Card Notation, Solo Wargaming, plus Partylog.
-- Ground truth: https://lonelog.org/docs/en/lonelog.html and the add-ons linked there.
-- The parser is stateful across blocks through `ctx`, because tags accumulate through the document.
local U = require('ll.util')
local T = require('ll.tags')
local Cards = require('ll.cards')
local Stats = require('ll.stats')
local P = {}

-- ---------------------------------------------------------------------------
-- Outcome tone
-- ---------------------------------------------------------------------------
local ANSWER_CODES = {
  Y = 'Yes', N = 'No', Ya = 'Yes, and…', Yb = 'Yes, but…', Na = 'No, and…', Nb = 'No, but…',
  Yx = 'Exceptional yes', Nx = 'Exceptional no', S = 'Success', F = 'Fail',
}
P.ANSWER_CODES = ANSWER_CODES
local CODE_TONE = { ya = 'great', yx = 'great', na = 'worse', nx = 'worse', yb = 'mixed', nb = 'mixed', y = 'good', s = 'good', n = 'bad', f = 'bad' }
local TONE_WORDS = {
  { 'great', { 'exceptional yes', '^yes,? and', 'critical hit', 'critical success', 'strong hit', '^strong', 'full success', '^crit' } },
  { 'worse', { 'exceptional no', '^no,? and', 'critical fail', 'fumble', 'critical miss', 'catastroph' } },
  { 'mixed', { '%f[%a]but%f[%A]', 'partial', 'mixed', 'weak hit', 'with a cost', 'complication', '7%-9', '7–9', 'step down', 'depleted' } },
  { 'bad', { '^no%f[%A]', '^none%f[%A]', '^nothing%f[%A]', '^not%f[%A]', 'fail', '%f[%a]miss%f[%A]', '%f[%a]missed%f[%A]', '%f[%a]misses%f[%A]', 'defeat', 'broken', '^lose', '^lost', '^dead' } },
  { 'good', { '^yes', 'success', '%f[%a]hits?%f[%A]', 'steady', 'victory', '^win', 'rallied', '^strong' } },
}
function P.tone(text)
  if not text then return nil end
  local s = U.trim(text:lower():gsub('%b()', ''))
  if s == '' then return nil end
  if CODE_TONE[s] then return CODE_TONE[s] end
  for _, tw in ipairs(TONE_WORDS) do
    for _, p in ipairs(tw[2]) do
      if s:find(p) and not (tw[1] == 'great' and s:find('fail')) then return tw[1] end
    end
  end
  return 'neutral'
end

-- ---------------------------------------------------------------------------
-- Brackets: typed tags, movement [Far>Close], stage directions, roll context +[...]/-[...]
-- Each bracket is replaced by a placeholder \1n\2 that points into `items`.
-- ---------------------------------------------------------------------------
local PH = '\1(%d+)\2'

local function extract_brackets(line)
  local items, buf, i, n = {}, {}, 1, #line
  while i <= n do
    local c, j = line:sub(i, i), nil
    if c == '[' then
      local depth = 0
      for k = i, n do
        local ck = line:sub(k, k)
        if ck == '[' then depth = depth + 1 elseif ck == ']' then depth = depth - 1; if depth == 0 then j = k; break end end
      end
    end
    if j then
      local raw = line:sub(i, j)
      local inner, item = raw:sub(2, -2), nil
      local last, before = buf[#buf], buf[#buf - 1]
      local signed = (last == '+' or last == '-') and (before == nil or before:match('%s'))
      -- "+[power: …]" is roll context with a category (core §4.1.9), unless the prefix is a real tag type
      if T.is_tag(raw) and not (signed and not T.TYPES[inner:match('^#?([%a][%w_]*)')]) then item = { kind = 'tag', raw = raw }
      else
        local a, b = inner:match('^([%a ]+)%s*>%s*([%a ]+)$')
        item = a and { kind = 'move', from = U.trim(a), to = U.trim(b), raw = raw } or { kind = 'bracket', inner = inner, raw = raw }
        if signed then
          item = { kind = 'ctx', sign = last, inner = inner, raw = raw }
          buf[#buf] = nil
        end
      end
      items[#items + 1] = item
      buf[#buf + 1] = '\1' .. #items .. '\2'
      i = j + 1
    else
      buf[#buf + 1] = c
      i = i + 1
    end
  end
  return table.concat(buf), items
end

-- Put bracket items back into text (inverse of extract_brackets).
local function expand(text, items)
  return (text:gsub(PH, function(idx)
    local it = items[tonumber(idx)]
    return it and ((it.kind == 'ctx' and it.sign or '') .. it.raw) or ''
  end))
end

-- Join physical lines so that multi-line tags become one logical line.
local function join_logical(lines)
  local out, i = {}, 1
  local function bal(s) return select(2, s:gsub('%[', '')) - select(2, s:gsub('%]', '')) end
  while i <= #lines do
    local line, j, open = lines[i], i, bal(lines[i])
    while open > 0 and j < #lines and j - i < 14 do
      j = j + 1
      local nxt = U.trim(lines[j])
      -- analog multi-line tag (core §4.1.8): "[PC:Jonah" / "trait: friendly | status: wounded" / "stat: HP 8]".
      -- The first continuation line, and any that starts with "category:", begins a new value.
      local sep = ' '
      if line:match('^%s*%[#?%a[%w_]*%s*:') and not line:match('|%s*$') and not nxt:match('^[|%]]')
        and (not line:find('|', 1, true) or nxt:match('^%a[%w_]*%s*:')) then sep = ' | ' end
      line = line .. sep .. nxt
      open = open + bal(nxt)
    end
    if open > 0 then line, j = lines[i], i end   -- unbalanced: leave alone
    out[#out + 1] = line
    i = j + 1
  end
  return out
end

-- ---------------------------------------------------------------------------
-- Segments: text + tags + movement + stage directions
-- ---------------------------------------------------------------------------
local function push_text(segs, s)
  if s == '' then return end
  if type(segs[#segs]) == 'string' then segs[#segs] = segs[#segs] .. s else segs[#segs + 1] = s end
end
local function append_segs(dst, src)
  push_text(dst, ' ')
  for _, sg in ipairs(src) do if type(sg) == 'string' then push_text(dst, sg) else dst[#dst + 1] = sg end end
end

local COMBATANT = { PC = 1, N = 1, F = 1, Unit = 1, Force = 1 }
local function where_now(ctx) return { session = ctx.where.session, scene = ctx.where.scene } end

local function make_tag_seg(ctx, raw)
  local tag = T.parse_tag(raw)
  if not tag then return raw end
  local top = ctx.stack[#ctx.stack]
  local e, snap = ctx.store:apply(tag, where_now(ctx), top == 'DUNGEON STATUS' or top == 'RESOURCES')
  if ctx.block_keys and not tag.ref and COMBATANT[tag.type] and not ctx.block_keys[e.key] then
    ctx.block_keys[e.key] = true
    ctx.block_key_list[#ctx.block_key_list + 1] = e.key
  end
  return { tag = tag, snap = snap, key = e.key, ref = tag.ref }
end
P.make_tag_seg = make_tag_seg

local function segs_from(ctx, text, items)
  local segs, pos = {}, 1
  while true do
    local s, e, idx = text:find(PH, pos)
    if not s then break end
    push_text(segs, text:sub(pos, s - 1))
    local it = items[tonumber(idx)]
    if it.kind == 'tag' then segs[#segs + 1] = make_tag_seg(ctx, it.raw)
    elseif it.kind == 'move' then segs[#segs + 1] = { move = { from = it.from, to = it.to } }
    elseif it.kind == 'ctx' then segs[#segs + 1] = { ctx = { sign = it.sign, inner = it.inner } }
    elseif it.inner:match('^%l[%w%s%-%.,\']*$') then segs[#segs + 1] = { dir = it.inner }
    else push_text(segs, it.raw) end
    pos = e + 1
  end
  push_text(segs, text:sub(pos))
  local out = {}
  for i, sg in ipairs(segs) do
    if type(sg) == 'string' then
      sg = sg:gsub('%s+', ' ')
      if i == 1 then sg = sg:gsub('^%s+', '') end
      if i == #segs then sg = sg:gsub('%s+$', '') end
    end
    if sg ~= '' then out[#out + 1] = sg end
  end
  return out
end

-- true when the text holds tag placeholders and nothing else but separators
local function only_tags(text, items)
  local rest = text:gsub(PH, function(idx) return items[tonumber(idx)].kind == 'tag' and '' or 'X' end)
  return rest:match('^[%s,;]*$') ~= nil and text:find('\1', 1, true) ~= nil
end

-- ---------------------------------------------------------------------------
-- Actor / speaker names -> the tracked element they name
-- ---------------------------------------------------------------------------
-- "@(Eldon)", "N (Eldon):", "d(Kael):", "@(Alex)" POV and initiative names carry no brackets, but they
-- name a character the log tracks. They resolve to that element as a reference, like [#N:Eldon].
local ACTOR_TYPES = { 'PC', 'N', 'F', 'Unit', 'Force', 'Party', 'Faction' }
local SPEAKER = { PC = { 'PC', 'N', 'F' }, N = { 'N', 'F', 'PC', 'Unit', 'Party', 'Faction' } }

local function find_entity(ctx, name, order)
  local lname = name:lower()
  for _, ty in ipairs(order) do
    local e = ctx.store.elems[ty .. ':' .. lname]
    if e then return e end
  end
  -- a unique element whose name starts with these words: "Barsaba" -> "Barsaba Beauforce"
  local allowed, hit = {}, nil
  for _, ty in ipairs(order) do allowed[ty] = true end
  for _, key in ipairs(ctx.store.order) do
    local e = ctx.store.elems[key]
    if allowed[e.type] and e.name:lower():sub(1, #lname + 1) == lname .. ' ' then
      if hit then return nil end
      hit = e
    end
  end
  return hit
end

-- Who a bare "@" means: the storyline's POV character, else the primary (first) PC (core §3.1.1, §5.3.3)
function P.default_actor(ctx)
  if ctx.pov then return ctx.pov end
  for _, key in ipairs(ctx.store.order) do
    local e = ctx.store.elems[key]
    if e.type == 'PC' then return e.name end
  end
end

local function sole_pc(ctx)
  local found
  for _, key in ipairs(ctx.store.order) do
    local e = ctx.store.elems[key]
    if e.type == 'PC' then
      if found then return nil end
      found = e
    end
  end
  return found
end

-- a linked tag segment, or { name =, unlinked = true, type = } for a name no tag tracks
local function actor_seg(ctx, name, order, fallback_type, e)
  name = U.trim(name)
  e = e or (name ~= '' and find_entity(ctx, name, order or ACTOR_TYPES))
  if not e then return { name = name, unlinked = true, type = fallback_type } end
  local tag = { type = e.type, name = e.name, ref = true, vals = {}, raw = '[#' .. e.type .. ':' .. e.name .. ']' }
  local _, snap = ctx.store:apply(tag, where_now(ctx))
  return { tag = tag, snap = snap, key = e.key, ref = true, actor = true }
end

-- "A > B" (lead and assist) or "A+B" (joint) -> names, mode
local function split_actors(spec)
  local a, b = spec:match('^(.-)%s*>%s*(.+)$')
  if a then return { U.trim(a), U.trim(b) }, 'assist' end
  a, b = spec:match('^(.-)%s*%+%s*(.+)$')
  if a then return { U.trim(a), U.trim(b) }, 'joint' end
  return { U.trim(spec) }, 'single'
end

-- ---------------------------------------------------------------------------
-- Meta notes (label: text); legacy labels read as their current names (core §4.5)
-- ---------------------------------------------------------------------------
local LEGACY_LABELS = { reminder = 'todo', ['house rule'] = 'house' }
local function note_label(label) return LEGACY_LABELS[label:lower()] or label:lower() end

local function extract_notes(ctx, text, items)
  local notes = {}
  local cleaned = text:gsub('%((%a[%w_ ]-):%s*([^()]*)%)', function(label, body)
    notes[#notes + 1] = { label = note_label(label), segs = segs_from(ctx, body, items) }
    return ''
  end)
  return cleaned, notes
end

-- ---------------------------------------------------------------------------
-- Scene ids: S1, S5a (flashback), S7.1 (montage), T1-S1 (storyline)
-- ---------------------------------------------------------------------------
local function ends_word(s) return s == '' or s:match('^%s') end
local function parse_scene_id(line)
  local st, num, suf, rest = line:match('^(T%d+)%-S(%d+)([a-z]?)(.*)$')
  if st then
    if ends_word(rest) then return { id = st .. '-S' .. num .. suf, kind = 'storyline', storyline = st }, U.trim(rest) end
    return nil
  end
  -- "T1+T2-S7": storylines merge (deprecated in v1.7, core §E.3)
  local mst, mnum, mrest = line:match('^(T%d+[%+T%d]*%+T%d+)%-S(%d+)(.*)$')
  if mst and ends_word(mrest) then return { id = mst .. '-S' .. mnum, kind = 'storyline' }, U.trim(mrest) end
  local m1, m2, after = line:match('^S(%d+)%.(%d+)(.*)$')
  if m1 and ends_word(after) then return { id = 'S' .. m1 .. '.' .. m2, kind = 'montage' }, U.trim(after) end
  local n, suf2, after2 = line:match('^S(%d+)([a-z]?)(.*)$')
  if n and ends_word(after2) then return { id = 'S' .. n .. suf2, kind = suf2 ~= '' and 'flashback' or 'scene' }, U.trim(after2) end
end
P.parse_scene_id = parse_scene_id

-- ---------------------------------------------------------------------------
-- Tokenizer for core symbols (standard and compact form). A symbol starts a word.
-- ---------------------------------------------------------------------------
local function tokenize(s)
  local marks, i, n = {}, 1, #s
  while i <= n do
    local m
    if i == 1 or s:sub(i - 1, i - 1):match('%s') then
      local rest = s:sub(i)
      local spec = rest:match('^@(%b())')
      if rest:match('^=>') or rest:match('^%->') then m = { sym = rest:sub(1, 2), len = 2 }
      elseif spec then m = { sym = '@', len = 1 + #spec, actor = spec:sub(2, -2) }
      elseif rest:match('^@') then m = { sym = '@', len = 1 }
      elseif rest:match('^d%b():') then
        spec = rest:match('^d(%b())')
        m = { sym = 'd:', len = 2 + #spec, who = spec:sub(2, -2) }
      elseif rest:match('^d:') then m = { sym = 'd:', len = 2 }
      elseif rest:match('^tbl:') or rest:match('^gen:') then m = { sym = 'tbl:', len = 4 }   -- gen: is pre-v1.7 (core §4.3)
      elseif rest:match('^%?') then m = { sym = '?', len = 1 }
      elseif i == 1 and rest:match('^![%s%a%[]') then m = { sym = '!', len = 1 } end
    end
    if m then m.pos = i; marks[#marks + 1] = m; i = i + m.len else i = i + 1 end
  end
  local toks = {}
  for k, m in ipairs(marks) do
    local stop = (marks[k + 1] and marks[k + 1].pos or n + 1) - 1
    toks[k] = { sym = m.sym, actor = m.actor, who = m.who, text = U.trim(s:sub(m.pos + m.len, stop)) }
  end
  return U.trim(s:sub(1, (marks[1] and marks[1].pos or n + 1) - 1)), toks, marks[1] and marks[1].pos
end

-- ---------------------------------------------------------------------------
-- Dice (core §3.2 and the Dice Notation add-on)
-- ---------------------------------------------------------------------------
local function looks_like_expr_token(tok)
  return tok:find('=', 1, true) or tok:match('^[%+%-]?%d*[dD][%d%%F]')
    -- groups "{4d6, 2d10}k2" and computed counts "(4-2)d10"
    or tok:match('^{') or tok:match('^%(.-%)[dD]')
end
local function has_dice(t)
  return t:match('%d[dD]%d') or t:match('%f[%w][dD]%d') or t:match('[dD]%%') or t:match('[dD]F') or t:find('{', 1, true)
end
-- "[6, 4d, 5, 3]": individual results; a trailing d marks a dropped die. Dice rollers also mark
-- exploded (6!), successful (8*) and failed (2_) dice.
local function is_faces_list(inner)
  for piece in (inner .. ','):gmatch('([^,]*),') do
    if not U.trim(piece):match('^[%+%-]?%d+[dD]?[!%*_]*$') then return false end
  end
  return true
end

-- Verdict comparison operators (core §3.2.2): vs, ≥ / >=, ≤ / <=, <. A compare point glued to a dice
-- expression ("5d10>=7", "4d6r<=3") belongs to the dice, so it is skipped.
local CMP_OPS = { { ' vs ', 'vs' }, { '≥', '≥' }, { '≤', '≤' }, { '>=', '≥' }, { '<=', '≤' }, { '<', '<' } }
local function find_cmp(s)
  local cands = {}
  for _, op in ipairs(CMP_OPS) do
    local init = 1
    while true do
      local a, b = s:find(op[1], init, true)
      if not a then break end
      cands[#cands + 1] = { a = a, b = b, sym = op[2] }
      init = b + 1
    end
  end
  table.sort(cands, function(x, y) if x.a ~= y.a then return x.a < y.a end return x.b - x.a > y.b - y.a end)
  for _, c in ipairs(cands) do
    local before = s:sub(1, c.a - 1)
    if c.sym == 'vs' or before:find('=', 1, true) or not has_dice(before) or not before:match('%S$') then return c end
  end
end

-- Which dice count, from keep/drop modifiers (kh/k, kl, dl/d, dh) or "keep/take highest|lowest".
local KEEP_MODS = { { 'kh', 'kh' }, { 'kl', 'kl' }, { 'dh', 'dh' }, { 'dl', 'dl' }, { 'k', 'kh' }, { 'd', 'dl' } }
local function keep_flags(d)
  local faces = d.faces
  if not faces or #faces < 2 then return nil end
  local rest = (d.expr or ''):lower():match('^%(?%d*d[%d%%f]+(.*)$') or ''
  local mode, n
  for _, m in ipairs(KEEP_MODS) do
    -- two-letter forms may follow other modifiers; bare k / d only directly after NdS
    local num = rest:match('^' .. m[1] .. '(%d*)') or (#m[1] == 2 and rest:match('[^%a]' .. m[1] .. '(%d*)'))
    if num and (m[1] ~= 'd' or num ~= '') then mode, n = m[2], tonumber(num) or 1; break end
  end
  if not mode then
    local words = ((d.detail or '') .. ' ' .. (d.expr or '')):lower()
    mode = words:find('highest') and 'kh' or words:find('lowest') and 'kl' or nil
    n = 1
  end
  if not mode then return nil end
  local idx, high = {}, mode == 'kh' or mode == 'dh'
  for i = 1, #faces do idx[i] = i end
  table.sort(idx, function(a, b)
    if faces[a] ~= faces[b] then return (faces[a] > faces[b]) == high end
    return a < b
  end)
  local flags, keep = {}, mode == 'kh' or mode == 'kl'
  for rank, i in ipairs(idx) do flags[i] = ((rank <= n) == keep) and 'keep' or 'drop' end
  return flags
end

-- Take "[…]" individual results out of `s` into d.faces (and d.keep when dice are marked dropped).
local function take_faces(d, s)
  local fb = s:match('%[([%d,%s%-%+dD!%*_]+)%]')
  if not (fb and is_faces_list(fb)) then return s end
  d.faces, d.keep = {}, {}
  local marked = false
  for v, m in fb:gmatch('(%-?%d+)%s*([dD]?)') do
    d.faces[#d.faces + 1] = tonumber(v)
    d.keep[#d.faces] = m ~= '' and 'drop' or 'keep'
    marked = marked or m ~= ''
  end
  if not marked then d.keep = nil end
  return (s:gsub('%s*%[[%d,%s%-%+dD!%*_]+%]', ''))
end

-- "d20+3=17"  "2d6=2,4 keep highest"  "4d6=6,6,4,2"  "2d6[4, 4]=8"  "d%=42"  "5d10>=7 =3"
local function parse_dice_part(expr)
  local d = { raw = expr }
  local function finish(e)
    d.expr = U.trim(e)
    local nd, sides = d.expr:match('^(%d*)[dD](%d+)')
    if sides then d.n, d.sides = tonumber(nd) or 1, tonumber(sides) end
    d.keep = d.keep or keep_flags(d)
    return d
  end
  -- "space before =" rule: with a compare point or modifier ("5d10>=7 =3", "2d6! =13") the result follows " ="
  local cl, ct = expr:match('^(.*%S)%s+=%s*(.-)%s*$')
  if cl and cl:find('[=<>!]') then
    d.total = ct
    return finish(take_faces(d, cl))
  end
  local left, right = expr:match('^(.-)=(.*)$')
  if not left then return finish(take_faces(d, U.trim(expr))) end   -- "2d100[74,87]": results, no total
  left, right = take_faces(d, left), U.trim(right)
  -- several rolls, verbatim: "d8=3,d10=7", "d20+2=15, d20+2=9", or one die with several totals "d20+2=15,9"
  local one = left:match('^%s*1?[dD]%d+%s*[%+%-]?%s*%d*%s*$')
  if right:match('%f[%w]%d*[dD]%d+[%s%w%+%-]*=') or (one and not d.faces and right:match('^%-?%d+[%d,%s%-]*,[%d,%s%-]*$')) then
    d.expr, d.multi = U.trim(expr), true
    return d
  end
  local detail, total = right:match('^(.-)=%s*(%S+)$')
  local function nums(s) local o = {} for v in s:gmatch('%-?%d+') do o[#o + 1] = tonumber(v) end return o end
  if detail then
    d.detail, d.total = U.trim(detail), total
    local ns = nums(detail)
    if detail:match('^[%d,%s%-]+') and #ns > 1 and not d.faces then d.faces = ns end
  elseif right:match('^%-?%d+[%d,%s]*$') and right:find(',', 1, true) then d.faces = nums(right)
  else d.total = right end
  finish(left)
  local card = Cards.parse(d.total or '')
  if card and d.expr:match('^%a*$') then d.card = card end
  return d
end

-- Log check: results a plain roll (NdX, NdX+M) cannot produce.
local function check_dice(ctx, d)
  if not (d and d.sides and not d.multi) then return end
  local mod = d.expr:match('^%d*[dD]%d+%s*([%+%-]%s*%d+)$')
  if not (d.expr:match('^%d*[dD]%d+$') or mod) then return end
  mod = tonumber(((mod or '0'):gsub('[%s+]', '')))
  local function warn(msg) ctx.store:warn(where_now(ctx), d.raw .. ': ' .. msg) end
  local total = tonumber(d.total or '')
  if d.faces then
    local sum = 0
    for _, f in ipairs(d.faces) do
      sum = sum + f
      if f < 1 or f > d.sides then return warn(string.format('a d%d cannot roll %d', d.sides, f)) end
    end
    if #d.faces ~= d.n then return warn(string.format('%d dice rolled but %d results listed', d.n, #d.faces)) end
    -- (not for "15,8 keep highest=15": the words say how the total was taken)
    if total and sum + mod ~= total and not (d.detail or ''):find('%a') then warn(string.format('the dice add up to %d, not %d', sum + mod, total)) end
  elseif total and (total - mod < d.n or total - mod > d.n * d.sides) then
    warn(string.format('%s cannot total %d', d.expr, total))
  end
end

local function parse_roll(ctx, text, items)
  local r = { r = 'roll', ctx_plus = {}, ctx_minus = {} }
  local legacy = {}
  local s = text:gsub(PH, function(idx)
    local it = items[tonumber(idx)]
    if it.kind == 'ctx' then table.insert(it.sign == '+' and r.ctx_plus or r.ctx_minus, it.inner); return '' end
    if it.kind == 'bracket' then
      if is_faces_list(it.inner) then return it.raw end            -- 2d6[4, 4]=8
      legacy[#legacy + 1] = it.inner                                -- legacy context "2d6 [Naive] = 8" (core §4.1.9)
      return ''
    end
  end)
  if #legacy > 0 then r.ctx_legacy = legacy end
  s = U.trim(s:gsub('%s+', ' '))
  -- verdict from an oracle deck: "d: draw // Mythic Fate=Exceptional Yes"
  local deck, dcard = s:match('^draw%s*//%s*(.-)%s*=%s*(.-)%s*$')
  if deck and dcard ~= '' then
    r.dice = { expr = 'draw', card = { kind = 'oracle', name = dcard, deck = deck } }
    return r
  end
  -- several labelled rolls on one line: "d: 4d6dl1 // STR=14, 4d6dl1 // DEX=11"
  if s:find('//', 1, true) and s:find(',', 1, true) then
    local parts = {}
    for piece in (s .. ','):gmatch('([^,]*),') do
      local e, lab, tot = U.trim(piece):match('^(%S+)%s*//%s*(.-)%s*=%s*(%S+)$')
      if not (e and has_dice(e)) then parts = nil; break end
      parts[#parts + 1] = { dice = parse_dice_part(e .. '=' .. tot), desc = lab }
      check_dice(ctx, parts[#parts].dice)
    end
    if parts and #parts > 1 then
      r.dice, r.desc = parts[1].dice, parts[1].desc
      r.extra = { table.unpack(parts, 2) }
      return r
    end
  end
  -- one labelled roll: "d: 4d6dl1 // STR=15"
  local le, ln, lt = s:match('^(%S+)%s*//%s*([^=]-)%s*=%s*(%-?%d+)$')
  if le and has_dice(le) and not le:find('=%-?%d+$') then
    r.dice, r.desc = parse_dice_part(le .. '=' .. lt), ln
    check_dice(ctx, r.dice)
    return r
  end
  -- trailing description: "d: Ability 4d6dl1=11 // Ability score"
  local main_part, desc = s:match('^(.-)%s+//%s*(.*)$')
  if main_part then s = U.trim(main_part); r.desc = desc ~= '' and desc or nil end
  local left, c = s, find_cmp(s)
  if c then
    left, r.cmp = U.trim(s:sub(1, c.a - 1)), c.sym
    local right = U.trim(s:sub(c.b + 1))
    -- "d: 5≥4 S": outcome flag without "->" (deprecated in v1.7, core §E.3)
    local before_flag, flag = right:match('^(%S+)%s+([SF])$')
    if flag then
      right, r.outcome_text = before_flag, flag
      r.outcome = segs_from(ctx, flag, items)
    end
    if right ~= '' then r.target = segs_from(ctx, right, items) end
  end
  -- label / expression split
  local toks, k = {}, nil
  for w in left:gmatch('%S+') do toks[#toks + 1] = w; if not k and looks_like_expr_token(w) then k = #toks end end
  if not k and left:match('^[%d%+%-%s]+$') then k = 1 end
  if k then
    r.label = k > 1 and table.concat(toks, ' ', 1, k - 1) or nil
    r.dice = parse_dice_part(table.concat(toks, ' ', k))
    check_dice(ctx, r.dice)
  else
    r.label = left ~= '' and left or nil
  end
  return r
end

-- ---------------------------------------------------------------------------
-- Tables (tbl:) and cards
-- ---------------------------------------------------------------------------
local function split_arrow(s)
  local a, b = s:find('%->')
  if a then return U.trim(s:sub(1, a - 1)), U.trim(s:sub(b + 1)) end
  return s
end

local function parse_table_axis(ctx, label, rest, items)
  local roll_text, result = split_arrow(rest)
  local ax = { label = label }
  if roll_text ~= '' then
    if looks_like_expr_token(roll_text) then ax.dice = parse_dice_part(roll_text)
    else result = (result and result ~= '') and (roll_text .. ' ' .. result) or roll_text end
  end
  if result then ax.result = segs_from(ctx, result, items) end
  return ax
end

local function parse_table(ctx, text, items)
  local row = { r = 'table' }
  local body, result = split_arrow(text)
  -- options list [A, B, C]; individual die results 2d100[93,55] stay with the dice
  body = body:gsub(PH, function(idx)
    local it = items[tonumber(idx)]
    if it.kind ~= 'bracket' then return nil end
    if is_faces_list(it.inner) then return it.raw end
    row.options = {}
    for _, piece in ipairs(U.split_top(it.inner, ',')) do
      piece = U.trim(piece)
      if piece ~= '' then row.options[#row.options + 1] = piece end
    end
    return ''
  end)
  -- oracle deck: "draw // Deck Name=Card Name"
  local deckname, deckcard = body:match('^draw%s*//%s*(.-)%s*=%s*(.+)$')
  if deckname then
    row.cards = { { label = deckname, card = { kind = 'oracle', name = deckcard, deck = deckname } } }
    body = ''
  end
  local main, desc = body:match('^(.-)%s*//%s*(.*)$')
  if main then body, row.desc = main, U.trim(desc) end
  row.deftype = body:match('%((d%d+)%)')                            -- "(d6)"
  body = U.trim(body:gsub('%s*%(d%d+%)', ''))
  -- cards: "draw=Qs", spreads "Past=5s, Present=Ks"
  if not row.cards then
    local pieces = {}
    for _, piece in ipairs(U.split_top(body, ',')) do
      local lab, val = piece:match('^%s*(.-)%s*=%s*(%S+)%s*$')
      local card = val and Cards.parse(val)
      if not card then pieces = nil; break end
      pieces[#pieces + 1] = { label = lab, card = card }
    end
    if pieces and #pieces > 0 then row.cards, body = pieces, '' end
  end
  -- short oracle-deck prefix: "tbl: Crow=The Lantern -> Safe passage"
  if not row.cards then
    local lab, val = body:match('^([^=]-)%s*=%s*(.-)%s*$')
    if lab and lab ~= '' and val ~= '' and not lab:find('%d') and not looks_like_expr_token(lab) then
      row.cards = { { label = lab, card = { kind = 'oracle', name = val, deck = lab:lower() ~= 'draw' and lab or nil } } }
    end
  end
  if not row.cards then                                             -- name + roll
    local toks, k, depth = {}, nil, 0
    for w in body:gmatch('%S+') do
      toks[#toks + 1] = w
      if w:sub(1, 1) == '(' and not w:match('^%b()[dD]') then depth = depth + 1 end   -- "(custom d6 tables)" is part of the name
      if not k and depth == 0 and (#toks > 1 and looks_like_expr_token(w) or #toks == 1 and w:find('=', 1, true)) then k = #toks end
      if depth > 0 and w:sub(-1) == ')' then depth = depth - 1 end
    end
    if k then
      row.name = k > 1 and table.concat(toks, ' ', 1, k - 1) or nil
      row.dice = parse_dice_part(table.concat(toks, ' ', k))
    else
      row.name = body ~= '' and body or nil
    end
  end
  if result and result ~= '' then row.result = segs_from(ctx, result, items) end
  return row
end

-- ---------------------------------------------------------------------------
-- Dialogue: PC: "…"  PC (Alex, whisper): "…"  N (Guard): "…"
-- ---------------------------------------------------------------------------
local function parse_dialogue(ctx, line)
  local who, paren, text = line:match('^(PC)%s*(%b())%s*:%s*(.*)$')
  if not who then who, paren, text = line:match('^(N)%s*(%b())%s*:%s*(.*)$') end
  if not who then who, text = line:match('^(PC)%s*:%s*(.*)$') end
  if not who then who, text = line:match('^(N)%s*:%s*(.*)$') end
  if not who then return nil end
  local name, how
  if paren then
    local inner = paren:sub(2, -2)
    name, how = inner:match('^(.-)%s*,%s*(.*)$')
    name = name or inner
  end
  local seg
  if name then seg = actor_seg(ctx, name, SPEAKER[who], who)
  elseif who == 'PC' then
    local pc = sole_pc(ctx)
    seg = pc and actor_seg(ctx, pc.name, nil, 'PC', pc) or { name = 'PC', unlinked = true, type = 'PC' }
  else seg = { name = 'NPC', unlinked = true, type = 'N' } end
  local clean, items = extract_brackets(text)
  return { who = who, name = name, how = how, seg = seg, segs = segs_from(ctx, clean, items) }
end

-- ---------------------------------------------------------------------------
-- Beats
-- ---------------------------------------------------------------------------
local function finalize_beat(beat)
  local first_q
  for i, row in ipairs(beat.rows) do
    -- "tbl:" gives content, never a verdict (core §3.2.2): only answers and rolls colour the beat
    local tt = P.tone(row.r == 'answer' and row.text or row.r == 'roll' and row.outcome_text or nil)
    if tt then beat.tone = tt end
    if row.r == 'question' and not first_q then first_q = i end
  end
  -- open question: a "?" with nothing resolving it
  if first_q then
    beat.open_question = true
    for i = first_q + 1, #beat.rows do
      local r = beat.rows[i].r
      if r == 'roll' or r == 'answer' or r == 'table' or r == 'cons' then beat.open_question = false end
    end
  end
  return beat
end

local TEXT_ROWS = { action = true, question = true, cons = true, event = true, answer = true }

function P.new_ctx(store, opts)
  -- stack: open [BLOCK]s; block_keys: combatants seen in the current block (for rosters)
  -- scenes: ids seen per session; dates: session dates in log order (for last_update)
  return { store = store, where = {}, stack = {}, round_open = false, block_key_list = {}, opts = opts or {}, scenes = {}, dates = {}, povs = {},
    rolls = {} }   -- rolls: dice / table / oracle records for the statistics
end

local function roster_snapshot(ctx)
  local list = {}
  for _, key in ipairs(ctx.block_key_list) do
    local e = ctx.store.elems[key]
    if e then
      local id = ctx.store:snapshot(e)
      list[#list + 1] = ctx.store.snaps[id]
      ctx.store.snaps[id] = nil
    end
  end
  return list
end

local BLOCK_NAMES = { COMBAT = true, BATTLE = true, CAMPAIGN = true, RESOURCES = true, ['DUNGEON STATUS'] = true }

-- [COMBAT] / [/COMBAT] and the analog --- COMBAT --- / --- END COMBAT --- (--- END STATUS --- closes DUNGEON STATUS)
local function block_marker(line)
  local close, name = line:match('^%[(/?)([A-Z][A-Z ]*[A-Z])%]')
  if close then
    return close == '/' and 'close' or 'open', name, U.trim(line:gsub('^%[/?[A-Z][A-Z ]*[A-Z]%]', ''))
  end
  local dn = line:match('^%-%-%-%s*END%s+([%u ]-)%s*%-%-%-$')
  if dn then return 'close', dn == 'STATUS' and 'DUNGEON STATUS' or dn, '' end
  local on = line:match('^%-%-%-%s*([%u][%u ]*[%u])%s*%-%-%-$')
  if on then return 'open', on, '' end
end

-- Analog RESOURCES lines (Resource Tracking add-on §4) read as the tags they stand for:
--   PC:  Kael | HP 12/15            -> [PC:Kael|HP 12/15]
--   Wealth: Gold 52 | Silver 8      -> [Wealth:<the PC named above>|Gold 52|Silver 8]
--   Inv: Shield (cracked), Torch ×2 -> [Inv:Shield|cracked] [Inv:Torch|×2]   (may run over several lines)
-- Returns the tag line and the index of the last line used, or nil and i.
local ANALOG_RES = { PC = true, Wealth = true, Inv = true }
local function analog_resources(lines, i)
  local ty, body = U.trim(lines[i]):match('^(%a+)%s*:%s*(.-)%s*$')
  if not ANALOG_RES[ty] or body == '' or body:match('^"') then return nil, i end
  if ty == 'PC' then return '[PC:' .. body:gsub('%s*|%s*', '|') .. ']', i end
  if ty == 'Wealth' then
    local owner = 'Party'
    for k = i - 1, 1, -1 do
      local pc = U.trim(lines[k]):match('^PC%s*:%s*([^|]-)%s*|') or lines[k]:match('%[PC:([^|%]]+)')
      if pc then owner = pc; break end
    end
    return '[Wealth:' .. owner .. '|' .. body:gsub('%s*|%s*', '|') .. ']', i
  end
  while lines[i + 1] and lines[i + 1]:match('^%s+%S') and not U.trim(lines[i + 1]):match('^%a+%s*:') do
    i = i + 1
    body = body:gsub(',$', '') .. ', ' .. U.trim(lines[i])
  end
  local out = {}
  for _, piece in ipairs(U.split_top(body, ',')) do
    piece = U.trim(piece)
    local vals = {}
    local rest, note = piece:match('^(.-)%s*%(([^()]*)%)$')
    if rest and rest ~= '' then piece = rest else note = nil end
    local name, n, unit = piece:match('^(.-)%s*×%s*(%d+)%s*(.*)$')
    if name and name ~= '' then
      vals[1] = '×' .. n
      if unit ~= '' then vals[2] = unit end
    else name = piece end
    if note then vals[#vals + 1] = note end
    if name ~= '' then out[#out + 1] = '[Inv:' .. name .. (#vals > 0 and ('|' .. table.concat(vals, '|')) or '') .. ']' end
  end
  return table.concat(out, ' '), i
end

function P.parse_block(ctx, text)
  local lines = join_logical(U.split_lines(text))
  local items, beat, prose, i = {}, nil, nil, 1

  local function push(item) items[#items + 1] = item end
  local function flush_beat() if beat then push(finalize_beat(beat)); Stats.record(ctx, beat, P); beat = nil end end
  local function flush_prose() if prose then push({ t = 'prose', segs = prose }); prose = nil end end
  local function flush() flush_beat(); flush_prose() end
  local function end_round()
    if ctx.round_open then flush(); push({ t = 'end_round' }); ctx.round_open = false end
  end
  local function new_beat(kind) flush_prose(); beat = { t = 'beat', rows = {}, kind = kind } end
  local function add_row(row) beat.rows[#beat.rows + 1] = row; return row end
  -- a row inside the current beat, or a free-standing item
  local function put(t, fields)
    if beat then fields.r = t; add_row(fields) else flush_prose(); fields.t = t; push(fields) end
  end
  local function put_notes(notes) for _, n in ipairs(notes) do put('note', { label = n.label, segs = n.segs }) end end
  local function open_block(name)
    ctx.stack[#ctx.stack + 1] = name
    ctx.block_keys, ctx.block_key_list = {}, {}
    push({ t = 'open', name = name })
  end

  local function handle_tokens(tk_items, toks)
    for _, tok in ipairs(toks) do
      local sym = tok.sym
      if sym == '@' or sym == '?' then
        if not beat or (beat.resolved or (sym == '@' and beat.has_q)) then flush_beat(); new_beat() end
      elseif sym == '!' then flush_beat(); new_beat('event')
      elseif not beat then new_beat() end
      if sym == '@' then
        local actor
        if tok.actor then
          local names, mode = split_actors(tok.actor)
          actor = { names = names, mode = mode, segs = {} }
          for k, nm in ipairs(names) do actor.segs[k] = actor_seg(ctx, nm, nil, 'N') end
        end
        add_row({ r = 'action', actor = actor, segs = segs_from(ctx, tok.text, tk_items) })
      elseif sym == '?' then
        beat.has_q = true
        local q, like = tok.text:match('^(.-)%s*%(([^()=:]-)%)%s*$')    -- "(Likely)"
        if not (q and #like < 24) then q, like = tok.text, nil end
        add_row({ r = 'question', segs = segs_from(ctx, q, tk_items), likelihood = like })
      elseif sym == '!' then
        add_row({ r = 'event', segs = segs_from(ctx, tok.text, tk_items) })
      elseif sym == 'd:' then
        local row = parse_roll(ctx, tok.text, tk_items)
        if tok.who then                                                -- Partylog "d(Mira > Kael):"
          local names, mode = split_actors(tok.who)
          row.who_segs, row.who_mode = {}, mode == 'assist' and 'assist' or 'single'
          if mode == 'joint' then names = { tok.who } end
          for k, nm in ipairs(names) do row.who_segs[k] = actor_seg(ctx, nm, nil, 'PC') end
        end
        add_row(row)
      elseif sym == 'tbl:' then add_row(parse_table(ctx, tok.text, tk_items))
      elseif sym == '->' then
        local last = beat.rows[#beat.rows]
        local base, ref = tok.text:match('^(.-)%s*%(([^()]*)%)%s*$')    -- "-> No, but... (d6=3)"
        if last and last.r == 'roll' and not last.outcome_text then
          last.outcome_text = tok.text
          if ref and ref ~= '' and base and base ~= '' then last.outcome_text, last.outcome_extra = base, ref end
          last.outcome = segs_from(ctx, last.outcome_text, tk_items)
        elseif last and last.r == 'table' and not last.result then
          last.result, last.outcome_text = segs_from(ctx, tok.text, tk_items), tok.text
        else
          if not base or base == '' then base, ref = tok.text, nil end
          add_row({ r = 'answer', text = base, code = ANSWER_CODES[base] and base or nil, ref = ref, segs = segs_from(ctx, base, tk_items) })
        end
      elseif sym == '=>' then
        add_row({ r = 'cons', segs = segs_from(ctx, tok.text, tk_items) })
      end
      if sym ~= '@' and sym ~= '?' then beat.resolved = true end
    end
  end

  local function handle_line_text(raw_line)
    local clean0, tk_items = extract_brackets(raw_line)
    local clean, notes = extract_notes(ctx, clean0, tk_items)
    clean = U.trim(clean)
    local lead, toks = tokenize(clean)
    if #toks == 0 then
      if clean == '' then                                              -- notes only
      elseif only_tags(clean, tk_items) then put('tags', { segs = segs_from(ctx, clean, tk_items) })
      else                                                             -- prose continues the last text row
        local segs = segs_from(ctx, clean, tk_items)
        local last = beat and beat.rows[#beat.rows]
        if last and TEXT_ROWS[last.r] then append_segs(last.segs, segs)
        else
          flush_beat()
          if prose then append_segs(prose, segs) else prose = segs end
        end
      end
    else
      if lead ~= '' then                                               -- text before the first symbol
        if only_tags(lead, tk_items) then put('tags', { segs = segs_from(ctx, lead, tk_items) })
        else flush(); prose = segs_from(ctx, lead, tk_items); flush_prose() end
      end
      handle_tokens(tk_items, toks)
    end
    put_notes(notes)
  end

  -- indented lines under a tbl: definition entries ("1-2: Nothing") or generator axes ("Role: d6=3 -> Merchant")
  local function consume_table_body(base_indent)
    local row = beat.rows[#beat.rows]
    while lines[i + 1] and not lines[i + 1]:match('^%s*$') and #lines[i + 1]:match('^(%s*)') > base_indent do
      local body = U.trim(lines[i + 1])
      local k, v = body:match('^(%d[%d%-–]*)%s*:%s*(.*)$')
      local label, rest = body:match('^([^:]+):%s*(.*)$')
      if k then
        row.entries = row.entries or {}
        row.entries[#row.entries + 1] = { key = k, segs = segs_from(ctx, extract_brackets(v)) }
      elseif label then
        row.axes = row.axes or {}
        row.axes[#row.axes + 1] = parse_table_axis(ctx, U.trim(label), extract_brackets(rest))
      else break end
      i = i + 1
    end
  end

  -- Rd# / Tn# [Phase:] [(init: A 18, B 12)] [Roster: tags] [rest of the line]
  local function round_marker(line)
    local mk, num, rest = line:match('^(Rd)(%d+)(.*)$')
    if not mk then mk, num, rest = line:match('^(Tn)(%d+)(.*)$') end
    local upto = rest and rest:match('^[%-–]+(%d+)')                   -- "Tn4-6": several turns at once
    if upto then rest = rest:gsub('^[%-–]+%d+', '') end
    if not (mk and (rest == '' or rest:match('^[%s%(:]'))) then return false end
    flush()
    end_round()
    local item = { t = 'round', marker = mk, n = upto and (num .. '–' .. upto) or tonumber(num) }
    rest = U.trim(rest)
    if mk == 'Tn' then
      local phase, r2 = rest:match('^(%a+):%s*(.*)$')
      if phase then item.phase, rest = phase, r2 end
    end
    local ro = rest:match('^Roster:%s*(.*)$')
    if ro then item.roster, rest = segs_from(ctx, extract_brackets(ro)), '' end
    rest = rest:gsub('%(init:%s*([^()]*)%)', function(v)
      item.init = {}
      for _, piece in ipairs(U.split_top(v, ',')) do
        local nm, n = U.trim(piece):match('^(.-)%s+(%-?%d+)$')
        nm = nm or U.trim(piece)
        item.init[#item.init + 1] = { name = nm, v = tonumber(n), seg = actor_seg(ctx, nm, nil, 'N') }
      end
      return ''
    end)
    if ctx.opts.auto_roster ~= false then item.roster_auto = roster_snapshot(ctx) end
    push(item)
    ctx.round_open = true
    rest = U.trim(rest)
    if rest ~= '' then handle_line_text(rest) end
    return true
  end

  -- S1 [L:Docks] *context* @(POV) (note: …) [COMBAT]  …compact notation…
  local function scene_line(line)
    local sc, srest = parse_scene_id(line)
    if not sc then return false end
    flush()
    end_round()
    ctx.where.scene = sc.id                                            -- header tags and POV belong to this scene
    -- the same id twice in a session is a slip, unless it repeats the scene just opened
    -- (a "### S2" heading followed by a compact "S2 @..." line)
    local seen = (ctx.where.session or '') .. '\0' .. sc.id
    if ctx.scenes[seen] and ctx.last_scene ~= seen then ctx.store:warn(where_now(ctx), 'scene ' .. sc.id .. ' appears twice in this session') end
    ctx.scenes[seen], ctx.last_scene = true, seen
    local opens
    srest = srest:gsub('%s*%[([A-Z][A-Z ]*[A-Z])%]', function(nm)
      if BLOCK_NAMES[nm] and not opens then opens = nm; return '' end
    end)
    local clean0, tk_items = extract_brackets(srest)
    local clean, notes = extract_notes(ctx, clean0, tk_items)
    clean = U.trim(clean)
    local lead, toks, fpos = tokenize(clean)
    local head, tail = clean, nil
    if #toks > 0 then
      head = lead
      if #toks == 1 and toks[1].sym == '@' and toks[1].actor and toks[1].text == '' then
        sc.pov = toks[1].actor
        sc.pov_seg = actor_seg(ctx, sc.pov, nil, 'PC')
      else
        tail = expand(clean:sub(fpos), tk_items)
      end
    end
    -- POV: declared on a storyline's first scene line, it holds for the whole storyline (core §5.3.3)
    if sc.storyline then
      if sc.pov then ctx.povs[sc.storyline] = sc.pov end
      ctx.pov = ctx.povs[sc.storyline]
    else ctx.pov = sc.pov end
    sc.ctx = head:match('%*(.-)%*')
    local segs_head = segs_from(ctx, sc.ctx and head:gsub('%*.-%*', '', 1) or head, tk_items)
    local plain = {}
    sc.tags, sc.notes = {}, notes
    for _, sg in ipairs(segs_head) do
      if type(sg) == 'string' then plain[#plain + 1] = sg elseif sg.tag then sc.tags[#sc.tags + 1] = sg end
    end
    if not sc.ctx and U.trim(table.concat(plain, ' ')) ~= '' then sc.ctx = U.trim(table.concat(plain, ' ')) end
    push({ t = 'scene', scene = sc })
    if opens then open_block(opens) end
    if tail and tail ~= '' then handle_line_text(tail) end
    return true
  end

  while i <= #lines do
    local raw = lines[i]
    local indent = #raw:match('^(%s*)')
    local line = U.trim(raw)
    -- analog dungeon status line "R1: cleared, looted (entry cave)" reads as [R:1|status:…|entry cave]
    if ctx.stack[#ctx.stack] == 'DUNGEON STATUS' then
      local rid, rest = line:match('^R(%w+)%s*:%s*(.-)%s*$')
      if rid and rest ~= '' then
        local st, desc = rest:match('^(.-)%s*%((.-)%)$')
        st = st or rest
        line = '[R:' .. rid .. (st ~= '' and ('|status:' .. st) or '') .. ((desc and desc ~= '') and ('|' .. desc) or '') .. ']'
      end
    end
    if ctx.stack[#ctx.stack] == 'RESOURCES' then
      local joined
      joined, i = analog_resources(lines, i)
      line = joined or line
    end
    local kind, bname, after = block_marker(line)
    local header = items[#items] and items[#items].t == 'header'
    local open = select(2, line:gsub('%[', '')) - select(2, line:gsub('%]', ''))
    if open ~= 0 then ctx.store:warn(where_now(ctx), string.format('unbalanced brackets (%s): %s', open > 0 and 'missing ]' or 'extra ]', line)) end

    if line == '' then flush()
    elseif line:match('^\\%-%-%-') then                                -- in-fiction document  \--- … ---\
      flush()
      local body = {}
      local single = line:match('^\\%-%-%-%s*(.-)%s*%-%-%-\\$')
      if single then body[1] = single
      else
        local first = line:gsub('^\\%-%-%-%s*', '')
        if first ~= '' then body[1] = first end
        while lines[i + 1] do
          i = i + 1
          local endm = U.trim(lines[i]):match('^(.-)%s*%-%-%-\\$')
          if endm then
            if endm ~= '' then body[#body + 1] = endm end
            break
          end
          body[#body + 1] = U.trim(lines[i])
        end
      end
      push({ t = 'quote', lines = body })
    elseif line:match('^===.-===$') then                               -- analog header  === Session 1 ===
      flush()
      push({ t = 'header', title = U.trim(line:match('^===%s*(.-)%s*===$')), fields = {} })
    elseif header and line:match('^%[[%a][%w ]*%]%s+%S') and not BLOCK_NAMES[line:match('^%[([^%]]*)%]')] then   -- [Date]  2025-09-03, [GM]  Ann
      local k, v = line:match('^%[([%a][%w ]*)%]%s+(.*)$')
      local f = items[#items].fields
      f[#f + 1] = { key = k, segs = segs_from(ctx, extract_brackets(v)) }
      if k:lower() == 'date' then ctx.dates[#ctx.dates + 1] = U.trim(v) end
    elseif kind then
      flush()
      end_round()
      if kind == 'open' then open_block(bname)
      else
        for s = #ctx.stack, 1, -1 do                                   -- pop to the matching opener
          if ctx.stack[s] == bname then
            for _ = s, #ctx.stack do table.remove(ctx.stack) end
            push({ t = 'close', name = bname })
            ctx.block_keys, ctx.block_key_list = nil, {}
            break
          end
        end
      end
      if after ~= '' then handle_line_text(after) end                 -- "[/COMBAT] => Captain escapes"
    elseif line:match('^%-%-%-%s*.-%S%s*%-%-%-$') then                -- --- End of Session 7 ---
      flush()
      push({ t = 'divider', title = line:match('^%-%-%-%s*(.-)%s*%-%-%-$') })
    elseif round_marker(line) or scene_line(line) then
    else
      local dlg = (line:match('^PC[%s%(:]') or line:match('^N[%s%(:]')) and parse_dialogue(ctx, line)
      if dlg then
        flush()
        local last = items[#items]
        if last and last.t == 'dialogue' then last.lines[#last.lines + 1] = dlg else push({ t = 'dialogue', lines = { dlg } }) end
      elseif line:match('^%((.-)%)$') and not line:match('^%(.-%).-%(') then   -- whole-line meta note
        local clean0, tk_items = extract_brackets(line)
        local inner = clean0:match('^%((.*)%)$')
        local label, body = inner:match('^(%a[%w_ ]-):%s*(.*)$')
        put('note', { label = label and note_label(label) or 'note', segs = segs_from(ctx, body or inner, tk_items) })
      else
        handle_line_text(line)
        local last = beat and beat.rows[#beat.rows]
        if last and last.r == 'table' then consume_table_body(indent) end
      end
    end
    i = i + 1
  end
  flush()
  return items
end

-- Close anything still open (at a document heading or the end of the document).
function P.finish(ctx)
  local items = {}
  if ctx.round_open then items[1] = { t = 'end_round' }; ctx.round_open = false end
  for s = #ctx.stack, 1, -1 do items[#items + 1] = { t = 'close', name = ctx.stack[s] } end
  ctx.stack, ctx.block_keys, ctx.block_key_list = {}, nil, {}
  return items
end

-- ---------------------------------------------------------------------------
-- Helpers for the renderers
-- ---------------------------------------------------------------------------
function P.plain_text(segs)
  local o = {}
  for _, s in ipairs(segs or {}) do
    if type(s) == 'string' then o[#o + 1] = s elseif s.tag then o[#o + 1] = s.tag.name end
  end
  return table.concat(o, ' ')
end

-- A RESOURCES / DUNGEON STATUS block holding only tags and notes, opened at items[i] and closed in
-- the same code block, is drawn as a sheet. Returns the index of its close, its tags and its notes.
function P.sheet(items, i)
  local name = items[i].name
  if name ~= 'RESOURCES' and name ~= 'DUNGEON STATUS' then return nil end
  local tags, notes = {}, {}
  for j = i + 1, #items do
    local it = items[j]
    if it.t == 'close' and it.name == name then return j, tags, notes end
    if it.t == 'tags' then
      for _, sg in ipairs(it.segs) do if type(sg) == 'table' and sg.tag then tags[#tags + 1] = sg end end
    elseif it.t == 'note' then notes[#notes + 1] = it
    else return nil end
  end
end

-- Auto-detection of plain fenced blocks: at least half the lines look like Lonelog.
local DETECT = {
  '^@', '^%?%s', '^d:', '^tbl:', '^gen:', '^%->', '^=>', '^%[#?[%a][%w_]*:', '^[ST]?%d*%-?S%d+[a-z%.%d]*%f[%s%z]',
  '^Rd%d', '^Tn%d', '^%[/?[A-Z][A-Z ]+%]', '^%(%a[%w_ ]-:', '^[PN]C?%s*%(?.-%)?:%s*"',
  '^%-%-%- ', '^===', '^\\%-%-%-', '^! ', '^d%b():', '^%d+:',
  '^[%a][%w \'-]*:%s*%d*[dD]%d+%s*=.-%->',                          -- generator axis: "Role: d6=3 -> Merchant"
}
function P.looks_like_lonelog(text)
  local total, hit = 0, 0
  -- an analog header (=== Session 1 ===, with its [Field] lines), a known --- BLOCK --- or a \--- document ---\ settles it
  local first = U.trim(text):match('^[^\r\n]*')
  local kind, name = block_marker(first)
  if kind == 'open' and BLOCK_NAMES[name] then return true end
  if first:match('^\\%-%-%-') and text:match('%-%-%-\\%s*$') then return true end   -- in-fiction document
  if first:match('^===%s*%S.-===$') and text:match('\n%s*%[%u[%w ]*%]%s+%S') then return true end
  for _, line in ipairs(join_logical(U.split_lines(text))) do        -- a multi-line tag counts as one line
    local l = U.trim(line)
    if l ~= '' then
      total = total + 1
      for _, p in ipairs(DETECT) do if l:match(p) then hit = hit + 1; break end end
    end
  end
  return hit >= 1 and hit * 2 >= total
end

return P
