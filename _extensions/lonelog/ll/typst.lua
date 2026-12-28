-- Typst renderer (Quarto's built-in PDF engine).  Mirrors ll/html.lua item by item.
-- Everything is built from the functions in lonelog.typ; dice, clocks and bars are drawn
-- with Typst primitives, the map is an inline SVG.
local U = require('ll.util')
local T = require('ll.tags')
local P = require('ll.parse')
local Cards = require('ll.cards')
local Map = require('ll.map')

local L = {}
local typ = U.typ

-- ---------------------------------------------------------------------------
-- Colours (single source of truth; emitted into the preamble by L.preamble)
-- ---------------------------------------------------------------------------
local TYPE_COLORS = {
  PC = '2F6FD0', N = 'C2691F', F = 'C0392B', L = '23826A', R = '6D8A22', Thread = '7B52C1', E = 'B98A00',
  Clock = 'D4572A', Track = '1F9A8D', Timer = 'C24D83', Inv = '8A6D3B', Wealth = 'A8841B', Unit = '486581',
  Force = '355A9A', Faction = '8E44AD', Deck = '5F6CAF', Quest = 'A3541C',
  Goal = '2D8F8F', Party = '2B7A9B', Loot = 'A07A2C', Scenario = '7A5C3E', Advance = '2F9A4B', OOC = '7A8794',
  gen = '6B7785',
}
local TONES = { 'great', 'good', 'mixed', 'bad', 'worse', 'neutral' }
local function tone_col(tone) return 'll' .. (tone or 'neutral') end

local DEFAULT = {
  paper = 'FFFFFF', ink = '000000', pilltext = 'FFFFFF', accent = '3B6FD4', ask = '7B52C1', event = 'D98A12', world = '8A5A2B',
  muted = '6B7280', sand = 'F3E8C8', cardred = 'B3232F',
  tones = { great = '138A8A', good = '2C8A5F', mixed = 'C78A14', bad = 'C2492F', worse = '8F2A45', neutral = '7A8794' },
}

local THEMES = {
  fantasy = { dark = false, paper = 'F4EAD2', ink = '34261A', pilltext = 'F6E7B8', accent = '7A1F2E', ask = '5B3A8A', event = 'B8860B', world = '8A6420',
    muted = '7B6648', sand = 'EFDFB0', cardred = 'A3262A',
    tones = { great = 'B8860B', good = '3F7A3C', mixed = 'B9731B', bad = 'A3262A', worse = '5A1622', neutral = '7D6B55' } },
  scifi = { dark = true, paper = '070B17', ink = 'CFE3FF', pilltext = '04101F', accent = '2FB8FF', ask = 'C07BFF', event = 'FFB02E', world = '5FF3FF',
    muted = '7F98C4', sand = '16264A', cardred = 'B3232F',
    tones = { great = '3DFFD0', good = '46E68A', mixed = 'FFC233', bad = 'FF5C7A', worse = 'FF2E9A', neutral = '7189B3' } },
  noir = { dark = false, paper = 'EFEDE8', ink = '141414', pilltext = 'EFEDE8', accent = '141414', ask = '4A4A4A', event = 'A31616', world = '5D5D5D',
    muted = '5D5D5D', sand = 'FFFFFF', cardred = 'A31616', mono = true,
    tones = { great = '141414', good = '3C3C3C', mixed = '7A7A7A', bad = 'A31616', worse = '6E0D0D', neutral = '9A9A9A' } },
  terminal = { dark = true, paper = '050805', ink = '7DFF7D', pilltext = '050805', accent = '7DFF7D', ask = 'FFD24A', event = 'FFB000', world = '5FD35F',
    muted = '4FBF4F', sand = '0E2A0E', cardred = 'FF6B4A',
    tones = { great = 'B6FFB6', good = '5FE05F', mixed = 'FFB000', bad = 'FF6B4A', worse = 'FF3B3B', neutral = '4F8F4F' } },
}
L.THEMES = THEMES

local function lighten(hex, t)
  local r, g, b = tonumber(hex:sub(1, 2), 16), tonumber(hex:sub(3, 4), 16), tonumber(hex:sub(5, 6), 16)
  r, g, b = r + (255 - r) * t, g + (255 - g) * t, b + (255 - b) * t
  return string.format("%02X%02X%02X", math.floor(r + .5), math.floor(g + .5), math.floor(b + .5))
end

-- Theme fonts: must stay in sync with the --ll-*-font variables in lonelog-themes.css.  Only used when
-- the document puts the bundled fonts on Typst's font path (font-paths: [_extensions/lonelog/fonts]).
local THEME_FONTS = {
  fantasy  = { body = 'EB Garamond', body_weight = 'medium', body_size = '1.15em', head = 'Cinzel', sans = 'EB Garamond', sid = 'head', pill = 'head' },
  scifi    = { body = 'Inter', head = 'Orbitron', sans = 'Inter', mono = 'JetBrains Mono' },
  noir     = { body = 'Special Elite', head = 'Special Elite', sans = 'Special Elite', mono = 'Special Elite', sid = 'head', pill = 'head' },
  terminal = { body = 'IBM Plex Mono', head = 'IBM Plex Mono', sans = 'IBM Plex Mono', mono = 'IBM Plex Mono', sid = 'head', pill = 'head' },
}

local ACTIVE = DEFAULT   -- palette in use (needed for the map SVG)

function L.preamble(theme, opts)
  L.sans = opts and opts.sans_font or nil
  L.mono = opts and opts.mono_font or nil
  local th = THEMES[theme or '']
  local pal = th or DEFAULT
  ACTIVE = pal
  local o = {}
  local function def(n, v) o[#o + 1] = string.format('#let %s = rgb("#%s")', n, v) end
  def('llpaper', pal.paper); def('llink', pal.ink); def('llpilltext', pal.pilltext); def('llaccent', pal.accent)
  def('llask', pal.ask); def('llevent', pal.event); def('llworld', pal.world); def('llmuted', pal.muted)
  def('llsand', pal.sand); def('llcardred', pal.cardred)
  for _, tone in ipairs(TONES) do def('ll' .. tone, pal.tones[tone]) end
  local keys = {}
  for k in pairs(TYPE_COLORS) do keys[#keys + 1] = k end
  table.sort(keys)
  for _, k in ipairs(keys) do
    local hex = TYPE_COLORS[k]
    if th then
      if th.mono then hex = (k == 'F' or k == 'Clock') and 'A31616' or '141414'
      elseif th.dark then hex = lighten(hex, 0.38) end
    end
    def('llt_' .. k, hex)
  end
  local tf = (opts and opts.fonts and th) and THEME_FONTS[theme] or nil
  local sans = L.sans or (tf and tf.sans)
  o[#o + 1] = '#let llsans = ' .. (sans and U.typstr(sans) or 'none')
  o[#o + 1] = '#let llmono = ' .. U.typstr(L.mono or (tf and tf.mono) or 'DejaVu Sans Mono')
  o[#o + 1] = '#let llhead = ' .. (tf and tf.head and U.typstr(tf.head) or 'none')
  o[#o + 1] = '#let llsidhead = ' .. ((tf and tf.sid) and 'true' or 'false')
  o[#o + 1] = '#let llpillhead = ' .. ((tf and tf.pill) and 'true' or 'false')
  L.body_font = tf and tf.body or nil
  L.body_weight = tf and tf.body_weight or nil
  L.body_size = tf and tf.body_size or nil
  o[#o + 1] = '#set text(fill: llink)'
  if th then o[#o + 1] = '#set page(fill: llpaper)' end
  return table.concat(o, '\n') .. '\n'
end

-- Emitted *after* the template's own `set text(font: ...)` (which runs inside #show: doc => article).
function L.body_preamble()
  if L.body_font then
    return '#set text(font: ' .. U.typstr(L.body_font) .. (L.body_weight and (', weight: "' .. L.body_weight .. '"') or '') .. (L.body_size and (', size: ' .. L.body_size) or '') .. ')\n'
  end
  return ''
end

local function tcol(ty)
  local k = ty:gsub('[^%w]', '')
  return 'llt_' .. (TYPE_COLORS[k] and k or 'gen')
end

-- ---------------------------------------------------------------------------
-- Text helpers
-- ---------------------------------------------------------------------------
-- Build a call:  C('llchip', 'llt_PC', body) -> #{llchip(llt_PC)[body]}
local function C(name, args, body)
  local s = '#{' .. name .. '(' .. (args or '') .. ')'
  if body ~= nil then s = s .. '[' .. body .. ']' end
  return s .. '}'
end

local function text(s)
  s = s:gsub('%*%*([^%s*][^*]-)%*%*', '\1B%1\2')
  s = s:gsub('%*([^%s*][^*]-)%*', '\1E%1\2')
  s = typ(s)
  s = s:gsub('\1B(.-)\2', '#strong[%1]'):gsub('\1E(.-)\2', '#emph[%1]')
  return s
end

local signed = U.signed
local function display_name(tag) return T.display_name(tag.type, tag.name) end

local function bold(s) return '#strong[' .. s .. ']' end
local function ital(s) return '#emph[' .. s .. ']' end
local function col(c, s) return C('text', 'fill: ' .. c, s) end
local function gray(s) return col('llmuted', s) end
local function sz(size, s) return C('text', 'size: ' .. size, s) end
local function mono(s, size) return C('text', 'font: llmono, size: ' .. (size or '.9em'), s) end
local function strike(s) return C('llstrike', nil, s) end
local ARROW = '→'

-- ---------------------------------------------------------------------------
-- Dice, cards, meters
-- ---------------------------------------------------------------------------
local function die_face(n, state)
  local c = state == 'drop' and 'llx(llink, 30)' or (state == 'keep' and 'llgood' or 'llx(llink, 75)')
  if not (n >= 1 and n <= 6) then return C('llnum', c, typ(tostring(n))) end
  return '#{lldie(' .. n .. ', ' .. c .. ')}'
end

local function card_tex(card, label)
  local ink = card.color == 'red' and 'llcardred' or 'black'
  local face
  if card.kind == 'std' then face = typ(card.rank) .. ' ' .. typ(card.glyph or '')
  elseif card.kind == 'joker' then face = '★ Joker'
  elseif card.kind == 'color' then face = typ(card.rank)
  elseif card.kind == 'major' then face = typ(card.rank) .. ' ' .. sz('.6em', typ(card.name or ''))
  elseif card.kind == 'minor' then face = typ(card.rank) .. ' ' .. sz('.6em', typ((card.name or ''):match('of (.+)$') or ''))
  else face = sz('.6em', typ(card.name or card.tok)) end
  if card.rev then face = C('rotate', '180deg', face) end
  local bg = (card.kind == 'major' or card.kind == 'minor') and 'llsand' or 'white'
  local box = C('llcardbox', ink .. ', ' .. bg, face)
  if label and label ~= '' and label ~= 'draw' then
    return '#{llcardlab(' .. box:sub(2) .. ', ' .. U.typstr(label) .. ')}'
  end
  return box
end

local function mini_card(card)
  local ink = card.color == 'red' and 'llcardred' or 'black'
  local face = typ(card.rank or card.tok) .. typ(card.glyph or '')
  if card.rev then face = face .. '#super[r]' end
  return C('llcardbox', ink .. ', white', face)
end

local function clock_tex(cur, max, kind)
  cur = cur or 0
  local c = kind == 'track' and 'llt_Track' or 'llt_Clock'
  if not max then return C('text', 'fill: ' .. c .. ', weight: "bold"', typ(tostring(cur))) end
  return '#{llclock(' .. cur .. ', ' .. max .. ', ' .. c .. ')}'
end

local function timer_tex(cur) return '#{lltimer(' .. (cur or 0) .. ', llt_Timer)}' end

local function hp_bar(v, max)
  if not v or not max or max <= 0 then return '' end
  local pct = math.max(0, math.min(1, v / max))
  local c = pct <= 0.25 and 'llbad' or (pct <= 0.6 and 'llmixed' or 'llgood')
  return string.format('#{llhp(%.3f, %s)}', pct, c)
end

-- ---------------------------------------------------------------------------
-- Tag values & chips
-- ---------------------------------------------------------------------------
local is_hp = T.is_hp
-- statuses that mean "out of the story": the chip is struck through and muted
local OUT_STATUS = { closed = true, abandoned = true, resolved = true, completed = true, complete = true, done = true,
  failed = true, dead = true, killed = true, destroyed = true, petrified = true, fled = true, routed = true,
  down = true, claimed = true, consumed = true, depleted = true, usedup = true, lost = true, expired = true, stopped = true }

local function item_tex(cat, item)
  local c = Cards.parse(item)
  local lc = cat:lower()
  if c and (lc == 'hand' or lc == 'out' or lc == 'deck' or lc == 'discard') then return mini_card(c) end
  if lc == 'exits' then
    local dir, rest = item:match('^(%u%u?)%s+(.+)$')
    if dir and T.DIRS[dir] then return col('llmuted', C('text', 'size: .75em, weight: "bold"', dir)) .. ' ' .. typ(rest) end
  end
  return typ(item)
end

local function lab(s) return col('llmuted', C('text', 'size: .75em, weight: "bold"', typ(s))) .. '#h(.15em)' end
local function neg(n, s) return col(n < 0 and 'llbad' or 'llgood', bold(s)) end
local function times(n) return '×' .. tostring(n) end

local function value_tex(v, snap)
  local k = v.k
  if k == 'plain' then return typ(v.v)
  elseif k == 'rm' then return strike(typ(v.v))
  elseif k == 'repl' then return strike(typ(v.from)) .. ARROW .. typ(v.to)
  elseif k == 'cat' then
    local items = {}
    for _, it in ipairs(v.items) do
      local inner = item_tex(v.cat, it.v)
      if it.op == 'add' then inner = col('llgood', bold('+')) .. inner
      elseif it.op == 'rm' then inner = strike(inner) end
      items[#items + 1] = inner
    end
    if #items == 0 then items[1] = ital('none') end
    return lab(v.cat) .. table.concat(items, ' · ')
  elseif k == 'count' then
    if v.op == 'delta' then return neg(v.v, times(signed(v.v))) end
    if v.op == 'change' then return strike(times(v.from)) .. ARROW .. bold(times(v.v)) end
    return bold(times(v.v))
  elseif k == 'stat' then
    local after = T.find_stat(snap, v.label)
    if v.op == 'delta' then
      local aft = ''
      if after and after.v ~= nil and not after.rel then
        aft = ' ' .. sz('.75em', gray(ARROW .. typ(tostring(after.v) .. (after.max and ('/' .. after.max) or ''))))
        if is_hp(v.label) then aft = aft .. ' ' .. hp_bar(after.v, after.max or after.peak) end
      end
      return lab(v.label) .. neg(v.v, typ(signed(v.v))) .. aft
    elseif v.op == 'change' then
      return lab(v.label) .. strike(typ(tostring(v.from))) .. ARROW .. bold(typ(tostring(v.v)))
    end
    local val = tostring(v.v) .. (v.max and ('/' .. tostring(v.max)) or '') .. (v.each and (' ' .. v.each) or '')
    local bar = ''
    if is_hp(v.label) or v.max then bar = ' ' .. hp_bar(v.v, v.max or (after and after.peak)) end
    return lab(v.label) .. bold(typ(val)) .. bar
  elseif k == 'die' then
    if v.from then return lab(v.label) .. strike(typ(v.from)) .. ARROW .. bold(typ(v.v)) end
    return lab(v.label) .. bold(typ(v.v))
  elseif k == 'armor' then
    local o = {}
    for _, l in ipairs(v.locs) do
      o[#o + 1] = C('text', 'size: .75em, weight: "bold"', typ(l.code)) .. (l.from and (strike(typ(tostring(l.from))) .. ARROW .. typ(tostring(l.v))) or typ(tostring(l.v)))
    end
    return lab('Armor') .. table.concat(o, ' ')
  end
  return typ(v.raw or '')
end

local function counter_tex(tag, snap)
  local ty = tag.type
  local c = tag.counter
  local after = snap and snap.counter
  local d = ''
  if c and c.op == 'delta' then d = neg(c.v, typ(signed(c.v))) .. ' ' end
  if ty == 'Timer' then return d .. timer_tex((after and after.v) or (c and c.v) or 0) end
  local kind = (ty == 'Track') and 'track' or 'clock'
  return d .. clock_tex((after and after.v) or (c and c.v), (after and after.max) or (c and c.max), kind)
end

local function chip(seg, R)
  local tag = seg.tag
  local ty = tag.type
  local snap = R.store.snaps[seg.snap]
  local nm = bold(typ(display_name(tag)))
  if tag.ref and not seg.actor then nm = col(tcol(ty), '←') .. nm end
  local _, st_slug = T.status_of(ty, snap)
  local out = st_slug and OUT_STATUS[st_slug]
  if out then nm = strike(nm) end
  local parts = { col(out and 'llmuted' or tcol(ty), nm) }
  if tag.counter then parts[#parts + 1] = counter_tex(tag, snap) end
  for _, v in ipairs(tag.vals) do parts[#parts + 1] = value_tex(v, snap) end
  return C('llchip', tcol(ty), table.concat(parts, ' '))
end
L.chip = chip

-- actor / speaker name: the element's chip, or a plain look-alike when no tag tracks the name
local function actor_chip(seg, R)
  if not seg then return '' end
  if seg.tag then return chip(seg, R) end
  return C('llchip', tcol(seg.type or 'N'), ital(typ(seg.name)))
end
local function actors(segs, mode, R)
  if not segs or #segs == 0 then return '' end
  local o = {}
  for _, sg in ipairs(segs) do o[#o + 1] = actor_chip(sg, R) end
  return table.concat(o, mode == 'assist' and ' ▷ ' or (mode == 'joint' and ' \\+ ' or ' '))
end

local function segs(list, R)
  local o = {}
  for _, s in ipairs(list or {}) do
    if type(s) == 'string' then o[#o + 1] = text(s)
    elseif s.tag then o[#o + 1] = chip(s, R)
    elseif s.move then o[#o + 1] = bold(typ(s.move.from)) .. ARROW .. bold(typ(s.move.to))
    elseif s.dir then o[#o + 1] = ital('\\[' .. typ(s.dir) .. '\\]')
    elseif s.ctx then
      o[#o + 1] = C('llctx', s.ctx.sign == '+' and 'llgood' or 'llbad', (s.ctx.sign == '+' and '+' or '−') .. '\\[' .. typ(s.ctx.inner) .. '\\]')
    end
  end
  local r = table.concat(o, ' ')
  r = r:gsub('%s+([,.;:!?])', '%1')
  return r
end

-- ---------------------------------------------------------------------------
-- Rows
-- ---------------------------------------------------------------------------
local function pill(txt, tone, code)
  local r = C('llpill', tone_col(tone), typ(txt))
  if code then r = r .. '#h(.2em)' .. col('llmuted', C('text', 'font: llmono, size: 5.5pt', typ(code))) end
  return r
end

local function dice(d)
  if not d then return '' end
  if d.card then
    return (d.expr and d.expr ~= '' and (gray(mono(typ(d.expr))) .. ' = ') or '') .. card_tex(d.card)
  end
  local o = {}
  if d.expr and d.expr ~= '' then o[#o + 1] = gray(mono(typ(d.expr))) end
  if d.multi then return table.concat(o, ' ') end
  local sides = d.sides
  if d.faces and #d.faces > 0 and #d.faces <= 12 then
    local fs = {}
    for i, f in ipairs(d.faces) do
      local st = d.keep and d.keep[i] or nil
      fs[#fs + 1] = (sides == 6) and die_face(f, st) or C('llnum', st == 'drop' and 'llx(llink, 30)' or (st == 'keep' and 'llgood' or 'llx(llink, 75)'), tostring(f))
    end
    o[#o + 1] = '\\= ' .. table.concat(fs, '#h(.15em)')
    if d.detail and not d.detail:match('^[%d,%s%-]+$') then
      local extra = d.detail:gsub('^[%d,%s%-]+', '')
      if extra ~= '' then o[#o + 1] = gray(sz('.75em', typ(U.trim(extra)))) end
    end
  elseif d.total and sides == 6 and d.n == 1 and tonumber(d.total) and tonumber(d.total) >= 1 and tonumber(d.total) <= 6 and not d.expr:find('[%+%-]') then
    o[#o + 1] = '\\= ' .. die_face(tonumber(d.total))
    return table.concat(o, ' ')
  end
  if d.total then o[#o + 1] = '\\= ' .. bold(typ(tostring(d.total))) end
  return table.concat(o, ' ')
end

local function rrow(sym, body) return '#llrow([' .. sym .. '], [' .. body .. '])' end
local function sans(s) return C('lltxt', 'size: .9em', s) end

local function row(rw, R)
  local r = rw.r
  if r == 'action' then
    local who = rw.actor and actors(rw.actor.segs, rw.actor.mode, R) or ''
    local color = (rw.actor and rw.actor.mode == 'single') and 'llworse' or 'llaccent'
    return rrow(C('llbadge', color, '\\@'), (who ~= '' and (who .. ' ') or '') .. segs(rw.segs, R))
  elseif r == 'question' then
    local like = rw.likelihood and (' ' .. C('llctx', 'llask', typ(rw.likelihood))) or ''
    return rrow(C('llbadge', 'llask', '?'), ital(segs(rw.segs, R)) .. like)
  elseif r == 'roll' then
    local o = {}
    if rw.who_segs then o[#o + 1] = actors(rw.who_segs, rw.who_mode, R) end
    if rw.label then o[#o + 1] = bold(text(rw.label)) end
    for _, c in ipairs(rw.ctx_plus or {}) do o[#o + 1] = C('llctx', 'llgood', '\\+' .. typ(c)) end
    for _, c in ipairs(rw.ctx_minus or {}) do o[#o + 1] = C('llctx', 'llbad', '−' .. typ(c)) end
    for _, c in ipairs(rw.ctx_legacy or {}) do o[#o + 1] = C('llctx', 'llmuted', typ(c)) end
    o[#o + 1] = dice(rw.dice)
    if rw.desc then o[#o + 1] = gray(ital(typ(rw.desc))) end
    for _, x in ipairs(rw.extra or {}) do
      o[#o + 1] = gray(',') .. ' ' .. dice(x.dice)
      if x.desc then o[#o + 1] = gray(ital(typ(x.desc))) end
    end
    if rw.cmp and rw.target then
      o[#o + 1] = gray(typ(rw.cmp)) .. ' ' .. C('llbox', nil, segs(rw.target, R))
    end
    if rw.outcome_text then
      local tone = P.tone(rw.outcome_text) or 'neutral'
      if rw.outcome_text:find('\1', 1, true) and rw.outcome then
        o[#o + 1] = ARROW .. ' ' .. bold(segs(rw.outcome, R))
      else
        o[#o + 1] = ARROW .. ' ' .. pill(rw.outcome_text, tone, P.ANSWER_CODES[rw.outcome_text] and rw.outcome_text or nil)
      end
      if rw.outcome_extra then o[#o + 1] = gray('(' .. typ(rw.outcome_extra) .. ')') end
    end
    return rrow(C('llbadgeo', nil, 'd'), sans(table.concat(o, ' ')))
  elseif r == 'table' then
    local o = {}
    if rw.cards then
      if rw.name then o[#o + 1] = bold(typ(rw.name)) end
      local cs = {}
      for _, c in ipairs(rw.cards) do cs[#cs + 1] = card_tex(c.card, c.label) end
      o[#o + 1] = table.concat(cs, '#h(.15em)')
      if rw.desc then o[#o + 1] = gray(ital(typ(rw.desc))) end
    else
      if rw.name then o[#o + 1] = bold(text(rw.name)) end
      if rw.deftype then o[#o + 1] = C('llbox', nil, mono(typ(rw.deftype), '.75em')) end
      if rw.dice then o[#o + 1] = dice(rw.dice) end
      if rw.desc then o[#o + 1] = gray(ital(typ(rw.desc))) end
    end
    local key = rw.name and rw.name:lower() or nil
    local def = key and R.defs[key]
    if rw.options and not rw.result then
      local ops = {}
      for _, op in ipairs(rw.options) do ops[#ops + 1] = C('llopt', nil, typ(op)) end
      o[#o + 1] = table.concat(ops, ' ')
    end
    if rw.entries then
      local es = {}
      for _, e in ipairs(rw.entries) do es[#es + 1] = C('llbox', nil, bold(typ(e.key)) .. ' ' .. segs(e.segs, R)) end
      o[#o + 1] = table.concat(es, ' ')
    end
    if rw.axes then
      for _, ax in ipairs(rw.axes) do
        o[#o + 1] = ' \\ ' .. lab(ax.label) .. (ax.dice and dice(ax.dice) or '') ..
            (ax.result and ((ax.dice and (' ' .. ARROW .. ' ') or '') .. bold(segs(ax.result, R))) or '')
      end
    end
    if rw.result then
      o[#o + 1] = ARROW .. ' ' .. bold(segs(rw.result, R))
      if def and def.options then
        local picked = P.plain_text(rw.result):lower()
        local ops = {}
        for _, op in ipairs(def.options) do ops[#ops + 1] = (op:lower() == picked) and C('llpick', nil, typ(op)) or C('llopt', nil, typ(op)) end
        o[#o + 1] = table.concat(ops, ' ')
      end
    end
    if key and (rw.options or rw.entries) then R.defs[key] = rw end
    return rrow(C('llbadgeo', nil, 'tbl'), sans(table.concat(o, ' ')))
  elseif r == 'answer' then
    local tone = P.tone(rw.text) or 'neutral'
    local label = rw.code and P.ANSWER_CODES[rw.code] or rw.text
    local extra = rw.ref and (' ' .. gray(mono(typ(rw.ref), '.75em'))) or ''
    local body = (rw.text:find('\1', 1, true) and rw.segs) and bold(segs(rw.segs, R)) or pill(label, tone, rw.code)
    return rrow(C('llbadge', 'llask', ARROW), sans(body .. extra))
  elseif r == 'cons' then
    return rrow(gray('⇒'), segs(rw.segs, R))
  elseif r == 'event' then
    return rrow(C('llbadge', 'llevent', '!'), bold(segs(rw.segs, R)))
  elseif r == 'tags' then
    return rrow('', segs(rw.segs, R))
  elseif r == 'note' then
    return '#llnote([' .. typ(rw.label) .. '], [' .. segs(rw.segs, R) .. '])'
  end
  return ''
end

-- ---------------------------------------------------------------------------
-- Rosters, scenes, sheets, rooms
-- ---------------------------------------------------------------------------
local function roster_auto(list, R)
  local cells = {}
  for _, s in ipairs(list or {}) do
    if s.stats or s.count or s.armor or s.plain or s.cats then
      local bits = {}
      for _, st in ipairs(s.stats or {}) do
        if st.v ~= nil then
          local t = lab(st.label) .. bold(typ(tostring(st.v) .. (st.max and ('/' .. st.max) or '')))
          if is_hp(st.label) then t = t .. ' ' .. hp_bar(st.v, st.max or st.peak) end
          bits[#bits + 1] = t
        elseif st.die then bits[#bits + 1] = lab(st.label) .. bold(typ(st.die)) end
      end
      if s.count then bits[#bits + 1] = bold(times(s.count)) end
      for _, c in ipairs(s.cats or {}) do
        local lc = c.name:lower()
        if lc == 'status' or lc == 'pos' or lc == 'zone' then bits[#bits + 1] = lab(c.name) .. typ(table.concat(c.items, ', ')) end
      end
      local dead = false
      for _, p in ipairs(s.plain or {}) do
        local f = T.FLAGS[p:lower()]
        if f then bits[#bits + 1] = col('llbad', bold(typ(p))); dead = dead or f == 'out' end
      end
      local nm = bold(typ(display_name({ type = s.type, name = s.name })))
      if dead then nm = strike(nm) end
      cells[#cells + 1] = C('llchip', tcol(s.type), col(tcol(s.type), nm) .. ' ' .. table.concat(bits, ' '))
    end
  end
  if #cells == 0 then return '' end
  return '#llroster[' .. table.concat(cells, ' ') .. ']'
end

local function scene_extras_inner(sc, R)
  local o = {}
  if sc.kind == 'flashback' then o[#o + 1] = C('text', 'size: .75em, weight: "bold"', 'FLASHBACK') end
  if sc.kind == 'montage' then o[#o + 1] = C('text', 'size: .75em, weight: "bold"', 'MONTAGE') end
  if sc.pov then o[#o + 1] = sz('.8em', 'POV:') .. ' ' .. actor_chip(sc.pov_seg or { name = sc.pov, type = 'PC' }, R) end
  for _, tg in ipairs(sc.tags or {}) do o[#o + 1] = chip(tg, R) end
  for _, n in ipairs(sc.notes or {}) do o[#o + 1] = C('llnotepill', 'llmuted', typ(n.label:upper())) .. ' ' .. sz('.8em', segs(n.segs, R)) end
  return o
end

function L.scene_extras(sc, R)
  local o = scene_extras_inner(sc, R)
  if #o == 0 then return '' end
  return '#llextras[' .. table.concat(o, ' ') .. ']\n'
end

local function scene_line(sc, R)
  local o = { C('llsid', nil, typ(sc.id)) }
  if sc.ctx then o[#o + 1] = sz('1.3em', ital(text(sc.ctx))) end
  for _, x in ipairs(scene_extras_inner(sc, R)) do o[#o + 1] = x end
  return '#llsceneline[' .. table.concat(o, ' ') .. ']'
end

local function resources_sheet(tags, R)
  local groups = { PC = {}, Wealth = {}, Inv = {}, other = {} }
  for _, sg in ipairs(tags) do
    local ty = sg.tag.type
    if groups[ty] then table.insert(groups[ty], sg) else table.insert(groups.other, sg) end
  end
  local o = {}
  local function section(title, list)
    if #list == 0 then return end
    local items = {}
    for _, sg in ipairs(list) do
      if sg.tag.type == 'Inv' then
        local snap = R.store.snaps[sg.snap]
        local props = {}
        for _, p in ipairs(snap and snap.plain or {}) do props[#props + 1] = typ(p) end
        for _, st in ipairs(snap and snap.stats or {}) do props[#props + 1] = lab(st.label) .. typ(tostring(st.v or '') .. (st.max and ('/' .. st.max) or '')) end
        for _, c in ipairs(snap and snap.cats or {}) do props[#props + 1] = lab(c.name) .. typ(table.concat(c.items, ', ')) end
        local cnt = snap and snap.count and (' ' .. bold(times(snap.count))) or ''
        items[#items + 1] = C('llchip', 'llt_Inv', col('llt_Inv', bold(typ(sg.tag.name))) .. cnt .. ' ' .. table.concat(props, ' '))
      else
        items[#items + 1] = chip(sg, R)
      end
    end
    o[#o + 1] = string.format('#llsec([%s], [%s])', typ(title), table.concat(items, ' '))
  end
  section('Character', groups.PC)
  section('Wealth', groups.Wealth)
  section('Inventory', groups.Inv)
  section('Other', groups.other)
  return table.concat(o, '\n')
end

local function rooms_cards(tags, R)
  local items = {}
  for _, sg in ipairs(tags) do
    if sg.tag.type == 'R' then
      local snap = R.store.snaps[sg.snap]
      local status, exits = {}, nil
      for _, c in ipairs(snap and snap.cats or {}) do
        if c.name:lower() == 'status' then status = c.items end
        if c.name:lower() == 'exits' then exits = c.items end
      end
      local desc = snap and snap.plain and table.concat(snap.plain, ', ') or ''
      local ex = {}
      for _, e in ipairs(exits or {}) do ex[#ex + 1] = item_tex('exits', e) end
      local bits = { col('llt_R', bold(typ(display_name(sg.tag)))) }
      if desc ~= '' then bits[#bits + 1] = ital(typ(desc)) end
      for _, s in ipairs(status) do bits[#bits + 1] = C('llopt', nil, typ(s:upper())) end
      if #ex > 0 then bits[#bits + 1] = lab('exits') .. table.concat(ex, ' ') end
      items[#items + 1] = '#llroomrow[' .. table.concat(bits, ' ') .. ']'
    end
  end
  return table.concat(items, '\n')
end

function L.map_typst(R, opts)
  opts = opts or {}
  local rooms = T.rooms(R.store)
  if #rooms == 0 then return '' end
  local levels = Map.build(rooms, { explored_only = not opts.all, trail = T.trail(R.store) })
  if #levels == 0 then return '' end
  local o = {}
  for _, lv in ipairs(levels) do
    local svg, w = Map.svg_static(lv, ACTIVE)
    -- Inlined as bytes (Typst >= 0.13), so no temporary files land next to the document.
    o[#o + 1] = string.format('#align(center, layout(sz => image(bytes(%s), format: "svg", width: calc.min(sz.width, %gpt))))', U.typstr(svg), w * 0.5)
  end
  local key = {}
  for _, k in ipairs(Map.key(levels)) do key[#key + 1] = '*' .. U.typ(k.label) .. '* ' .. U.typ(table.concat(k.features, ' · ')) end
  if #key > 0 then o[#o + 1] = '#align(center, text(size: .85em)[' .. table.concat(key, ' #h(1em) ') .. '])' end
  o[#o + 1] = '#align(center, text(size: .8em, fill: llmuted)[' .. (opts.all and 'All rooms in the log. Dashed = unexplored'
    or 'Explored so far. Dashed stub = exit not yet taken') .. ', arrows = route taken (small numbers = order), filled door = locked, S = secret, triangle = trap.])'
  -- keep the map and its caption on the same page
  return '#block(breakable: false, width: 100%)[\n' .. table.concat(o, '\n') .. '\n]'
end

-- ---------------------------------------------------------------------------
-- Dispatcher
-- ---------------------------------------------------------------------------
local BLOCK_META = {
  ['COMBAT'] = { color = 'llbad', title = 'COMBAT' },
  ['BATTLE'] = { color = 'llt_Unit', title = 'BATTLE' },
  ['CAMPAIGN'] = { color = 'llt_Inv', title = 'CAMPAIGN STATE' },
  ['RESOURCES'] = { color = 'llt_Wealth', title = 'RESOURCES' },
  ['DUNGEON STATUS'] = { color = 'llt_R', title = 'DUNGEON STATUS' },
}

-- Blocks (combat, resources...) may open in one code block and close in another, so they are
-- emitted as "#llblock(...)[" ... "]" pairs spread over several raw blocks.
local function block_open(meta) return string.format('#llblock(%s, %s)[', meta.color, U.typstr(meta.title)) end

-- one grid for the whole exchange, so speakers line up whatever the length of their names
local function dialogue(it, R)
  local cells = {}
  for _, l in ipairs(it.lines) do
    local seg = l.seg or { name = l.name or l.who, type = l.who == 'PC' and 'PC' or 'N' }
    local who = actor_chip(seg, R)
    if l.how then who = who .. ' ' .. sz('.75em', gray(ital(typ(l.how)))) end
    cells[#cells + 1] = '[' .. who .. ']'
    cells[#cells + 1] = '[' .. ital(segs(l.segs, R)) .. ']'
  end
  return '#lldlgs((' .. table.concat(cells, ', ') .. ',))'
end

function L.render_items(items, R)
  local out = {}
  local i = 1
  while i <= #items do
    local it = items[i]
    local t = it.t
    if t == 'beat' then
      local rows = {}
      for _, rw in ipairs(it.rows) do rows[#rows + 1] = row(rw, R) end
      local tone = it.kind == 'event' and 'llevent' or tone_col(it.tone)
      out[#out + 1] = string.format('#llbeat(%s, %s)[\n%s\n]', tone, it.open_question and 'true' or 'false', table.concat(rows, '\n'))
    elseif t == 'prose' or t == 'tags' then
      out[#out + 1] = '#llprose[' .. segs(it.segs, R) .. ']'
    elseif t == 'note' then
      out[#out + 1] = row({ r = 'note', label = it.label, segs = it.segs }, R)
    elseif t == 'dialogue' then
      out[#out + 1] = dialogue(it, R)
    elseif t == 'quote' then
      local lines = {}
      for _, l in ipairs(it.lines) do lines[#lines + 1] = text(l) end
      out[#out + 1] = '#lldoc[' .. table.concat(lines, ' \\\n') .. ']'
    elseif t == 'scene' then
      out[#out + 1] = scene_line(it.scene, R)
    elseif t == 'header' then
      local f = {}
      for _, fl in ipairs(it.fields) do f[#f + 1] = string.format('[%s], [%s]', bold(typ(fl.key)), segs(fl.segs, R)) end
      out[#out + 1] = string.format('#llhdr([%s], (%s,))', typ(it.title), table.concat(f, ', '))
    elseif t == 'divider' then
      out[#out + 1] = '#lldivider[' .. typ(it.title) .. ']'
    elseif t == 'round' then
      local label = (it.marker == 'Rd') and ('Round ' .. it.n) or ('Turn ' .. it.n)
      local extra = {}
      if it.phase then extra[#extra + 1] = sz('.8em', gray(bold(typ(it.phase:upper())))) end
      if it.init then
        local ch = {}
        for _, x in ipairs(it.init) do ch[#ch + 1] = actor_chip(x.seg or { name = x.name }, R) .. (x.v and (' ' .. bold(typ(tostring(x.v)))) or '') end
        extra[#extra + 1] = sz('.8em', gray('init:') .. ' ' .. table.concat(ch, ', '))
      end
      out[#out + 1] = string.format('#llround([%s], [%s])', typ(label), table.concat(extra, ' '))
      if it.roster then out[#out + 1] = '#llroster[' .. segs(it.roster, R) .. ']'
      elseif it.roster_auto then out[#out + 1] = roster_auto(it.roster_auto, R) end
    elseif t == 'end_round' then
      -- nothing: rounds are flat
    elseif t == 'open' then
      local meta = BLOCK_META[it.name] or { color = 'llneutral', title = it.name }
      out[#out + 1] = block_open(meta)
      local close_at, tags, notes = P.sheet(items, i)
      if close_at then
        if it.name == 'RESOURCES' then out[#out + 1] = resources_sheet(tags, R)
        else
          out[#out + 1] = rooms_cards(tags, R)
          if R.opts.map ~= false then out[#out + 1] = L.map_typst(R) end
        end
        local ns = {}
        for _, n in ipairs(notes) do ns[#ns + 1] = row({ r = 'note', label = n.label, segs = n.segs }, R) end
        out[#out + 1] = table.concat(ns, '\n')
        out[#out + 1] = ']'
        i = close_at
      end
    elseif t == 'close' then
      out[#out + 1] = ']'
    end
    i = i + 1
  end
  return table.concat(out, '\n\n')
end

-- Session meta strip
function L.session_meta(list)
  local o = {}
  for _, p in ipairs(list) do o[#o + 1] = sz('.75em', gray(bold(typ(p[1]:upper())))) .. ' ' .. typ(p[2]) end
  return '#llsessionmeta[' .. table.concat(o, '#h(1.2em)') .. ']'
end

-- End-of-session summary (T.changes): new elements on one line, then one line per element that changed
function L.summary(list, R)
  local new, rows = {}, {}
  for _, it in ipairs(list) do
    local bits = {}
    for k, c in ipairs(it.changes) do
      if not (k == 1 and c.text == 'new') then
        bits[#bits + 1] = (c.label and (gray(typ(c.label)) .. ' ') or '') ..
          (c.text and typ(c.text) or (gray(typ(c.from)) .. ' → ' .. bold(typ(c.to))))
      end
    end
    local line = chip({ tag = { type = it.e.type, name = it.e.name, vals = {} }, snap = it.snap, key = it.e.key }, R)
    if #bits > 0 then line = line .. ' ' .. sans(table.concat(bits, gray(' · '))) end
    if it.changes[1].text == 'new' then new[#new + 1] = '#box[' .. line .. ']'
    else rows[#rows + 1] = line end
  end
  if #new > 0 then table.insert(rows, 1, gray(sz('.75em', bold('NEW'))) .. ' ' .. table.concat(new, '#h(.7em)')) end
  return '#llsummary[' .. table.concat(rows, ' \\\n') .. ']'
end

-- Static dice / table statistics (Stats.sections)
function L.stats_typst(sections)
  if #sections == 0 then return '#emph[No rolls yet.]' end
  local o = {}
  for _, sec in ipairs(sections) do
    o[#o + 1] = '#llindexh(llaccent)[' .. typ(sec.title) .. ']'
    if sec.line then
      for _, l in ipairs(sec.line) do o[#o + 1] = sans(typ(l)) .. '\n' end
    else
      local h, cells = {}, {}
      for _, c in ipairs(sec.head) do h[#h + 1] = '[' .. typ(c:upper()) .. ']' end
      for _, r in ipairs(sec.rows) do for _, v in ipairs(r) do cells[#cells + 1] = '[' .. typ(v) .. ']' end end
      o[#o + 1] = string.format('#llstab(%d, (%s,), (%s,))', #sec.head, table.concat(h, ', '), table.concat(cells, ', '))
    end
  end
  return table.concat(o, '\n')
end

-- ---------------------------------------------------------------------------
-- Index and cover
-- ---------------------------------------------------------------------------
local function state_summary(snap)
  if not snap then return '' end
  local o = {}
  for _, p in ipairs(snap.plain or {}) do o[#o + 1] = typ(p) end
  for _, c in ipairs(snap.cats or {}) do
    local items = {}
    for _, it in ipairs(c.items) do items[#items + 1] = item_tex(c.name, it) end
    o[#o + 1] = lab(c.name) .. table.concat(items, ', ')
  end
  for _, st in ipairs(snap.stats or {}) do
    if st.die then o[#o + 1] = lab(st.label) .. bold(typ(st.die))
    elseif st.v ~= nil then
      local bar = (is_hp(st.label) or st.max) and (' ' .. hp_bar(st.v, st.max or st.peak)) or ''
      o[#o + 1] = lab(st.label) .. bold(typ(tostring(st.v) .. (st.max and ('/' .. st.max) or ''))) .. bar
    end
  end
  if snap.armor and #snap.armor > 0 then
    local l = {}
    for _, a in ipairs(snap.armor) do l[#l + 1] = sz('.75em', typ(a.code)) .. bold(typ(tostring(a.v))) end
    o[#o + 1] = lab('Armor') .. table.concat(l, '/')
  end
  if snap.count ~= nil then o[#o + 1] = bold(times(snap.count)) end
  return table.concat(o, '; ')
end

function L.index_typst(R, types)
  local elems = R.store:sorted(types)
  if #elems == 0 then return '#emph[No tracked elements yet.]' end
  local o = {}
  local cur, cells = nil, {}
  local function close()
    if #cells > 0 then o[#o + 1] = '#llitab((\n' .. table.concat(cells, ',\n') .. ',\n))' end
    cells = {}
  end
  for _, e in ipairs(elems) do
    if e.type ~= cur then
      close()
      cur = e.type
      o[#o + 1] = string.format('#llindexh(%s)[%s]', tcol(e.type), typ(T.type_info(e.type).plural))
    end
    local snap = R.store:current(e.type, e.name)
    local meter = ''
    if snap and snap.counter then
      meter = (e.type == 'Timer') and timer_tex(snap.counter.v) or clock_tex(snap.counter.v, snap.counter.max, e.type == 'Track' and 'track' or 'clock')
      meter = meter .. ' '
    end
    local st_label, st_slug = T.status_of(e.type, snap)
    local out = st_slug and OUT_STATUS[st_slug]
    local nm = bold(typ(display_name({ type = e.type, name = e.name })))
    cells[#cells + 1] = string.format('[%s]', out and col('llmuted', strike(nm)) or col(tcol(e.type), nm))
    local st = st_label and (C('llnotepill', out and 'llmuted' or tcol(e.type), typ(st_label:upper())) .. ' ') or ''
    cells[#cells + 1] = string.format('[%s%s%s]', st, meter, state_summary(T.without_status(snap, st_label)))
    cells[#cells + 1] = string.format('[%s]', typ(T.where_text(e.first)))
    cells[#cells + 1] = string.format('[%d]', #e.mentions)
  end
  close()
  return table.concat(o, '\n')
end

function L.cover_typst(fields, R)
  local o = {}
  for _, f in ipairs(fields) do
    local parts = {}
    for _, p in ipairs(T.cover_parts(R.store, f.text)) do parts[#parts + 1] = type(p) == 'string' and typ(p) or chip(p, R) end
    o[#o + 1] = string.format('#llcoverfield([%s], [%s])', typ(f.label:upper()), table.concat(parts))
  end
  return '#llcover[\n' .. table.concat(o, '\n') .. '\n]'
end

return L
