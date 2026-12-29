-- Dice, table and oracle statistics.
-- S.record turns every roll, table roll and oracle question of a beat into a flat record for the
-- HTML stats drawer (lonelog.js computes the expected distributions) and the static summary.
-- Nothing here knows a particular game: labels are split by generic rules (tracked character
-- names, advantage words, a reason in brackets), and the dice mechanic comes
-- from the notation itself (sum, keep/drop, success pool, Fate). Roll labels are free text, so they
-- are never grouped: the drawer searches them instead.
local U = require('ll.util')
local S = {}

-- ---------------------------------------------------------------------------
-- Names: grouping keys and label splitting
-- ---------------------------------------------------------------------------
-- "Room Themes" / "room theme" / "Room Themes:" -> "room theme"
function S.key(s)
  s = (s or ''):lower():gsub('%b()', ' '):gsub('[^%w%s]', ' '):gsub('%s+', ' ')
  s = U.trim(s)
  local head, last = s:match('^(.-)(%S+)$')
  if last and #last > 3 then
    if last:match('ies$') then last = last:sub(1, -4) .. 'y'
    elseif last:match('[sxz]es$') or last:match('[cs]hes$') then last = last:sub(1, -3)
    elseif last:match('[^su]s$') then last = last:sub(1, -2) end
    s = head .. last
  end
  return s
end

-- advantage words (more with the `stats-edge-words` option, e.g. "boon=adv, bane=dis")
local EDGE = { adv = 'adv', advantage = 'adv', dis = 'dis', disadv = 'dis', disadvantage = 'dis' }
local MULT = { double = 2, triple = 3 }
function S.set_edge_words(spec)
  for w, kind in (spec or ''):gmatch('([%w%-]+)%s*=%s*(%a+)') do
    kind = kind:lower()
    if kind == 'adv' or kind == 'dis' then EDGE[w:lower()] = kind end
  end
end

-- characters the log tracks, longest name first, so "Ossian Crane" wins over "Ossian"
local function who_names(store)
  local list = {}
  for _, k in ipairs(store.order) do
    local e = store.elems[k]
    if e.type == 'PC' or e.type == 'N' or e.type == 'F' or e.type == 'Unit' then list[#list + 1] = e.name end
  end
  table.sort(list, function(a, b) return #a > #b end)
  return list
end

local function find_ci(text, word)
  local lo, w = text:lower(), word:lower()
  local init = 1
  while true do
    local s, e = lo:find(w, init, true)
    if not s then return nil end
    if (s == 1 or not lo:sub(s - 1, s - 1):match('[%w]')) and not lo:sub(e + 1, e + 1):match('[%w]') then return s, e end
    init = e + 1
  end
end

-- "Felix DEX with double ADV (due to foliage)" -> label "DEX", who {Felix}, edge adv2, note
function S.split(text, store)
  local out = { who = {} }
  text = (text or ''):gsub('%b()', function(p)
    out.note = (out.note and (out.note .. '; ') or '') .. U.trim(p:sub(2, -2))
    return ' '
  end)
  for _, nm in ipairs(who_names(store)) do
    local s, e = find_ci(text, nm)
    if s then out.who[#out.who + 1] = nm; text = text:sub(1, s - 1) .. ' ' .. text:sub(e + 1) end
  end
  local words = {}
  for w in text:gmatch('%S+') do
    w = w:gsub('^[%p]+', ''):gsub('[,:;.!?]+$', '')
    if w ~= '' and not w:match('^[%d<>=%+%-]+$') then words[#words + 1] = w end   -- a bare result ("save 12<14")
  end
  -- advantage: "ADV", "with ADV", "double ADV"
  local rest = {}
  for i, w in ipairs(words) do
    local lw, nx = w:lower(), (words[i + 1] or ''):lower()
    if EDGE[lw] then
      local m = MULT[(words[i - 1] or ''):lower()]
      out.edge = EDGE[lw] .. (m and tostring(m) or '')
    elseif not ((MULT[lw] and EDGE[nx]) or (lw == 'with' and (EDGE[nx] or MULT[nx]))) then rest[#rest + 1] = w end
  end
  out.label = table.concat(rest, ' ')
  out.key = S.key(out.label)
  return out
end

-- ---------------------------------------------------------------------------
-- Dice: what mechanic the notation describes
-- ---------------------------------------------------------------------------
local function sum_mods(s)
  if s == '' then return 0 end
  if not s:match('^[%+%-%d]+$') then return nil end
  local t = 0
  for sg, n in s:gmatch('([%+%-])(%d+)') do t = t + (sg == '-' and -1 or 1) * tonumber(n) end
  return t
end

-- -> { n, sides, mech = sum|keep|pool|fate|other, mode, k, mod, cmp, t, explode, faces, kept, v }
function S.dice(d)
  if not d or d.multi or d.card or not d.expr then return nil end
  local e = d.expr:gsub('%s', '')
  local n, sides, rest = e:match('^(%d*)[dD](%d+)(.*)$')
  local fate
  if not sides then
    local pn, pr = e:match('^(%d*)[dD]%%(.*)$')
    if pn then n, sides, rest = pn, '100', pr end
  end
  if not sides then
    n, rest = e:match('^(%d*)[dD][Ff](.*)$')
    fate = n ~= nil
    if not fate then return nil end
  end
  local x = { n = tonumber(n) or 1, sides = tonumber(sides), mech = 'other' }
  local mode, k, r2 = rest:match('^([kd][hl]?)(%d*)(.*)$')
  if mode then
    x.mode = ({ k = 'kh', d = 'dl' })[mode] or mode
    x.k, rest = tonumber(k) or 1, r2
  end
  x.explode = rest:find('!') and true or nil
  local cmp, t, r3 = rest:match('^([<>]=?)(%d+)(.*)$')
  if fate then x.mech = 'fate'
  elseif x.explode or rest:find('[rR]') then x.mech = 'other'
  elseif cmp and sum_mods(r3) == 0 then x.mech, x.cmp, x.t = 'pool', cmp, tonumber(t)
  elseif not cmp then x.mech = mode and 'keep' or 'sum' end
  x.mod = (x.mech == 'sum' or x.mech == 'keep' or x.mech == 'fate') and sum_mods(rest) or nil
  if x.mod == nil and x.mech ~= 'pool' and x.mech ~= 'other' then x.mech = 'other' end
  x.v = tonumber(d.total or '')
  -- Fate written with the skill added: "4dF=+1 (++0-) +3=4": the dice showed +1
  if fate and d.detail then
    local dv = tonumber(((d.detail:match('^([%+%-]?%d+)') or ''):gsub('^%+', '')))
    if dv then x.v = dv + (x.mod or 0) end
  end
  if d.faces and not fate then
    x.faces, x.kept = {}, {}
    for i, f in ipairs(d.faces) do
      x.faces[i] = f
      if not d.keep or d.keep[i] ~= 'drop' then x.kept[#x.kept + 1] = f end
    end
    if x.v == nil and x.mech ~= 'pool' and x.mod then
      x.v = x.mod
      for _, f in ipairs(x.kept) do x.v = x.v + f end
    end
  elseif x.n == 1 and x.mech == 'sum' and x.v and x.sides then
    local f = x.v - x.mod                                           -- "1d20+1+5 = 17": the die showed 11
    if f >= 1 and f <= x.sides then x.faces, x.kept = { f }, { f } end
  end
  -- "2d6[5,1] = 1", "2d20=15,8 = 15": the total is one die, not the sum, so one die was kept
  if x.mech == 'sum' and x.faces and #x.faces > 1 and x.v then
    local sum, hi, lo = 0, -math.huge, math.huge
    for _, f in ipairs(x.faces) do sum = sum + f; hi = math.max(hi, f); lo = math.min(lo, f) end
    local kv = x.v - x.mod
    if kv ~= sum and (kv == hi or kv == lo) then x.mech, x.mode, x.k, x.kept = 'keep', kv == hi and 'kh' or 'kl', 1, { kv } end
  end
  if x.mech == 'pool' and x.faces and x.v == nil then
    local c = 0
    for _, f in ipairs(x.faces) do
      if (x.cmp == '>=' and f >= x.t) or (x.cmp == '>' and f > x.t) or (x.cmp == '<=' and f <= x.t) or (x.cmp == '<' and f < x.t) then c = c + 1 end
    end
    x.v = c
  end
  return x
end

-- ---------------------------------------------------------------------------
-- Recording
-- ---------------------------------------------------------------------------
local ANSWER_FULL
local function plain(s) return s and U.trim((s:gsub('\1%d+\2', ''):gsub('%s+', ' '))) or nil end
local function segs_text(P, segs) return segs and U.trim(P.plain_text(segs):gsub('%s+', ' ')) or nil end

-- "Yes, but…" / "yes but" / "Yb" -> "yes but"
function S.answer_key(s)
  s = s or ''
  s = ANSWER_FULL[s] or s
  s = U.trim(s:lower():gsub('%b()', ''):gsub('[^%a%s]', ' '):gsub('%s+', ' '))
  -- "yes but it's very large" -> "yes but"
  local v = s:match('^exceptional %a+') or s:match('^yes and') or s:match('^yes but') or s:match('^no and') or s:match('^no but')
    or s:match('^yes%f[%A]') or s:match('^no%f[%A]')
  return v or s
end

local function add(ctx, rec, row)
  local list = ctx.rolls
  list[#list + 1] = rec
  rec.i = #list
  rec.ses, rec.sc = ctx.where.session, ctx.where.scene
  if row then row.sid = row.sid or rec.i end
  return rec
end

local function edge_check(ctx, rec, where_text)
  local x, e = rec.dice, rec.edge
  if not (x and x.mode and e) then return end
  local hi = x.mode == 'kh' or x.mode == 'dl'
  if (e:sub(1, 3) == 'adv') ~= hi then
    ctx.store:warn({ session = rec.ses, scene = rec.sc },
      string.format('%s says %s but %s keeps the %s dice', where_text, e:sub(1, 3) == 'adv' and 'advantage' or 'disadvantage', x.mode, hi and 'highest' or 'lowest'))
  end
end

local function roll_rec(ctx, P, kind, label, dice, outcome, row, extra)
  local sp = S.split(label, ctx.store)
  local rec = { k = kind, raw = label and U.trim(label) or nil, label = sp.label ~= '' and sp.label or nil, g = sp.key ~= '' and sp.key or nil,
    who = sp.who, edge = sp.edge, note = sp.note, expr = dice and dice.expr, dice = S.dice(dice),
    out = outcome, tone = kind == 'r' and outcome and P.tone(outcome) or nil }   -- tables give content, not verdicts
  for k, v in pairs(extra or {}) do rec[k] = v end
  add(ctx, rec, row)
  edge_check(ctx, rec, (kind == 't' and 'tbl: ' or 'd: ') .. (label or ''))
  return rec
end

function S.record(ctx, beat, P)
  if not ctx.rolls then return end
  ANSWER_FULL = ANSWER_FULL or P.ANSWER_CODES
  local rows = beat.rows
  local actor = {}                                                   -- who acts in this beat, for rolls that name no one
  for idx, row in ipairs(rows) do
    if row.r == 'action' then
      actor = {}
      if row.actor then                                              -- "@(Mira) covers the door"
        for _, nm in ipairs(row.actor.names or {}) do actor[#actor + 1] = nm end
      else                                                           -- a bare "@": the primary PC, or the storyline's POV
        actor[1] = P.default_actor(ctx)
      end
    elseif row.r == 'roll' and (row.dice or row.label) then
      local who = {}
      for _, s in ipairs(row.who_segs or {}) do who[#who + 1] = s.name or (s.tag and s.tag.name) end
      local out = row.outcome and segs_text(P, row.outcome) or plain(row.outcome_text)
      local rec = roll_rec(ctx, P, 'r', row.label or row.desc, row.dice, out, row,
        { target = row.target and segs_text(P, row.target), cmp = row.cmp })
      for _, w in ipairs(who) do rec.who[#rec.who + 1] = w end
      if #rec.who == 0 then for _, w in ipairs(actor) do rec.who[#rec.who + 1] = w end end
      for _, x in ipairs(row.extra or {}) do roll_rec(ctx, P, 'r', x.desc, x.dice, nil, nil) end
    elseif row.r == 'table' and not row.cards then
      local res = row.result and segs_text(P, row.result)
      if row.dice or res then roll_rec(ctx, P, 't', row.name, row.dice, res, row) end
      for _, ax in ipairs(row.axes or {}) do
        if ax.dice or ax.result then roll_rec(ctx, P, 't', ax.label, ax.dice, ax.result and segs_text(P, ax.result), nil) end
      end
    elseif row.r == 'question' then
      -- the oracle's answer: the first row after the question that resolves it
      for j = idx + 1, #rows do
        local a = rows[j]
        local ans = a.r == 'answer' and (a.code and P.ANSWER_CODES[a.code] or segs_text(P, a.segs) or a.text)
          or a.r == 'roll' and (a.outcome and segs_text(P, a.outcome) or plain(a.outcome_text)
            or (a.dice and a.dice.card and a.dice.card.kind == 'oracle' and a.dice.card.name))   -- "d: draw // Mythic Fate=Exceptional Yes"
          or a.r == 'table' and a.result and segs_text(P, a.result) or nil
        if ans or a.r == 'question' then
          -- only verdicts (yes / no / success ...) count; "? Which item -> Book" is a generator
          if ans and P.tone(ans) ~= 'neutral' then
            add(ctx, { k = 'q', q = segs_text(P, row.segs), like = row.likelihood, likekey = row.likelihood and S.key(row.likelihood),
              out = ans, a = S.answer_key(ans), tone = P.tone(ans) }, row)
          end
          break
        end
      end
    end
  end
end

-- ---------------------------------------------------------------------------
-- Log checks on names: likely misspellings of a table or a tag
-- ---------------------------------------------------------------------------
local function lev(a, b, cap)
  if math.abs(#a - #b) > cap then return cap + 1 end
  local prev = {}
  for j = 0, #b do prev[j] = j end
  for i = 1, #a do
    local cur, best = { [0] = i }, i
    for j = 1, #b do
      cur[j] = math.min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (a:byte(i) == b:byte(j) and 0 or 1))
      if cur[j] < best then best = cur[j] end
    end
    if best > cap then return cap + 1 end
    prev = cur
  end
  return prev[#b]
end
local function close(a, b)
  if #a < 5 or #b < 5 or a == b then return false end
  -- "Guard 1" / "Guard 2", "Goblin A" / "Goblin B": numbered individuals, not misspellings
  local na, nb = a:match('^(.-)%s*#?%d+$') or a:match('^(.-)%s+%a$'), b:match('^(.-)%s*#?%d+$') or b:match('^(.-)%s+%a$')
  if na and nb and na == nb then return false end
  -- two edits only for long names of about the same length ("Male name" is not "Female name")
  local cap = (#a >= 9 and math.abs(#a - #b) <= 1) and 2 or 1
  return lev(a, b, cap) <= cap
end

-- groups: list of { key, name, n, where }; warns about the rarer spelling of each close pair
local function typo_pairs(store, groups, what)
  for i = 1, #groups do
    for j = i + 1, #groups do
      local a, b = groups[i], groups[j]
      if close(a.key, b.key) then
        local rare, common = a, b
        if a.n > b.n or (a.n == b.n and a.first < b.first) then rare, common = b, a end
        store:warn(rare.where, string.format('%s looks like a misspelling of "%s" (used %d time%s)',
          what(rare.name), common.name, common.n, common.n == 1 and '' or 's'))
      end
    end
  end
end

function S.check_names(ctx)
  local store = ctx.store
  for _, kind in ipairs({ 't' }) do                                  -- roll labels are free text: not compared
    local by, list = {}, {}
    for _, r in ipairs(ctx.rolls) do
      if r.k == kind and r.g then
        local g = by[r.g]
        if not g then
          g = { key = r.g, name = r.label, n = 0, first = r.i, where = { session = r.ses, scene = r.sc } }
          by[r.g] = g; list[#list + 1] = g
        end
        g.n = g.n + 1
      end
    end
    typo_pairs(store, list, function(n) return 'tbl: ' .. n end)
  end
  local bytype = {}
  for _, k in ipairs(store.order) do
    local e = store.elems[k]
    bytype[e.type] = bytype[e.type] or {}
    local l = bytype[e.type]
    l[#l + 1] = { key = e.name:lower(), name = e.name, n = #e.mentions, first = e.order, where = e.first, type = e.type }
  end
  for ty, l in pairs(bytype) do
    if ty ~= 'R' then typo_pairs(store, l, function(n) return '[' .. ty .. ':' .. n .. ']' end) end
  end
end

-- ---------------------------------------------------------------------------
-- Static summary (PDF, and the .lonelog-stats placeholder): observed numbers only
-- ---------------------------------------------------------------------------
local TONES = { 'great', 'good', 'mixed', 'bad', 'worse' }
S.TONES = TONES

local function most(counts)
  local best, bn = nil, -1
  for k, n in pairs(counts) do if n > bn or (n == bn and k < best) then best, bn = k, n end end
  return best
end

function S.summary(rolls)
  local sm = { n = { r = 0, t = 0, q = 0 }, tones = {}, dice = { r = {}, t = {} }, answers = {}, checks = {} }
  local dice, checks, answers = { r = {}, t = {} }, {}, {}
  local function group(map, list, key, name)
    local g = map[key]
    if not g then g = { name = name, names = {}, n = 0, tones = {} }; map[key] = g; list[#list + 1] = g end
    g.n = g.n + 1
    if name then g.names[name] = (g.names[name] or 0) + 1 end
    return g
  end
  for _, r in ipairs(rolls) do
    sm.n[r.k] = sm.n[r.k] + 1
    if r.tone and r.tone ~= 'neutral' and r.k ~= 'q' then sm.tones[r.tone] = (sm.tones[r.tone] or 0) + 1 end
    local x = r.dice
    if x and x.sides and x.faces and r.k ~= 'q' then                 -- dice rolls and table rolls apart, per die size
      local d = dice[r.k][x.sides]
      if not d then d = { sides = x.sides, faces = 0, sum = 0, top = 0, low = 0, rolls = 0 }; dice[r.k][x.sides] = d; table.insert(sm.dice[r.k], d) end
      d.rolls = d.rolls + 1
      for _, f in ipairs(x.faces) do
        d.faces, d.sum = d.faces + 1, d.sum + f
        if f == x.sides then d.top = d.top + 1 end
        if f == 1 then d.low = d.low + 1 end
      end
    end
    if r.k == 'r' and r.tone and r.tone ~= 'neutral' then          -- checks: everyone, each character, each advantage
      local keys = { 'All rolls' }
      for _, w in ipairs(r.who or {}) do keys[#keys + 1] = w end
      keys[#keys + 1] = r.edge and (r.edge:sub(1, 3) == 'adv' and 'With advantage' or 'With disadvantage') or 'Without advantage'
      for _, k in ipairs(keys) do
        local g = group(checks, sm.checks, k, k)
        g.tones[r.tone] = (g.tones[r.tone] or 0) + 1
      end
    elseif r.k == 'q' and r.a ~= '' then
      group(answers, sm.answers, r.a, r.out)
    end
  end
  for _, list in ipairs({ sm.checks, sm.answers }) do
    for _, g in ipairs(list) do g.name = most(g.names) or g.name end
  end
  for _, g in ipairs(sm.answers) do                                 -- "yes but" -> "Yes, but"
    local k = S.answer_key(g.name)
    if k:match('^yes') or k:match('^no') or k:match('^exceptional') then g.name = U.cap((k:gsub(' (%a+)$', function(w) return (w == 'and' or w == 'but') and (', ' .. w) or (' ' .. w) end))) end
  end
  local RANK = { ['All rolls'] = 0, ['With advantage'] = 2, ['Without advantage'] = 3, ['With disadvantage'] = 4 }
  table.sort(sm.checks, function(a, b)
    local ra, rb = RANK[a.name] or 1, RANK[b.name] or 1
    if ra ~= rb then return ra < rb end
    return a.n > b.n
  end)
  for _, list in ipairs({ sm.answers }) do
    table.sort(list, function(a, b) if a.n ~= b.n then return a.n > b.n end return (a.name or '') < (b.name or '') end)
  end
  for _, k in ipairs({ 'r', 't' }) do table.sort(sm.dice[k], function(a, b) return a.sides < b.sides end) end
  return sm
end

-- The summary as format-neutral sections: { title, line = {text...} } or { title, head = {...}, rows = {{...}} }
local function pct(a, b) return b > 0 and string.format('%d%%', math.floor(a * 100 / b + .5)) or '–' end
function S.sections(sm)
  local out = {}
  local n = sm.n
  local total = {}
  if n.r > 0 then total[#total + 1] = n.r .. ' roll' .. (n.r == 1 and '' or 's') end
  if n.t > 0 then total[#total + 1] = n.t .. ' table roll' .. (n.t == 1 and '' or 's') end
  if n.q > 0 then total[#total + 1] = n.q .. ' oracle question' .. (n.q == 1 and '' or 's') end
  if #total == 0 then return out end
  local tl = {}
  for _, t in ipairs(TONES) do if sm.tones[t] then tl[#tl + 1] = t .. ' ' .. sm.tones[t] end end
  out[#out + 1] = { title = 'Overview', line = { table.concat(total, ' · '), #tl > 0 and ('Outcomes: ' .. table.concat(tl, ' · ')) or nil } }
  for _, kind in ipairs({ { 'r', 'Dice rolls' }, { 't', 'Table rolls' } }) do
    local rows = {}
    for _, d in ipairs(sm.dice[kind[1]]) do
      rows[#rows + 1] = { 'd' .. d.sides, tostring(d.rolls), tostring(d.faces),
        string.format('%.1f (%.1f)', d.sum / d.faces, (d.sides + 1) / 2),
        string.format('%s (%s)', pct(d.top, d.faces), pct(1, d.sides)), string.format('%s (%s)', pct(d.low, d.faces), pct(1, d.sides)) }
    end
    if #rows > 0 then
      out[#out + 1] = { title = kind[2] .. ' (expected in brackets)', head = { 'Die', 'Rolls', 'Dice', 'Average', 'Highest face', 'Lowest face' }, rows = rows }
    end
  end
  if #sm.checks > 0 then
    local rows = {}
    for _, g in ipairs(sm.checks) do
      local t, ok = g.tones, (g.tones.great or 0) + (g.tones.good or 0)
      rows[#rows + 1] = { g.name, tostring(g.n), string.format('%d/%d', ok, g.n), tostring(t.mixed or 0), tostring((t.bad or 0) + (t.worse or 0)) }
    end
    if #rows > 2 then out[#out + 1] = { title = 'Checks', head = { 'Who / how', 'Rolls', 'Success', 'Mixed', 'Failure' }, rows = rows } end
  end
  if #sm.answers > 0 then
    local l = {}
    for _, g in ipairs(sm.answers) do l[#l + 1] = g.name .. ' ×' .. g.n end
    out[#out + 1] = { title = 'Oracle answers', line = { table.concat(l, ' · ') } }
  end
  return out
end

-- JSON-ready records (drop the parser's internals)
function S.export(rolls)
  local out = {}
  for _, r in ipairs(rolls) do
    local x = r.dice
    out[#out + 1] = { k = r.k, i = r.i, ses = r.ses or '', sc = r.sc or '', raw = r.raw, who = r.who and #r.who > 0 and r.who or nil, edge = r.edge, note = r.note, expr = r.expr, out = r.out, tone = r.tone,
      target = r.target, q = r.q, like = r.like, lk = r.likekey, a = r.a,
      d = x and { n = x.n, s = x.sides, m = x.mech, mode = x.mode, kk = x.k, mod = x.mod, cmp = x.cmp, t = x.t, f = x.faces, kp = x.kept, v = x.v } or nil }
  end
  return out
end

return S
