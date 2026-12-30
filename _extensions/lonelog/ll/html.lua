-- HTML renderer
local U = require('ll.util')
local T = require('ll.tags')
local P = require('ll.parse')
local Cards = require('ll.cards')
local Map = require('ll.map')
local Stats = require('ll.stats')

local H = {}
local esc, fmt, signed = U.esc, string.format, U.signed

-- ---------------------------------------------------------------------------
-- Icon sprite (stroke icons, 24x24)
-- ---------------------------------------------------------------------------
local ICONS = {
  PC = '<path d="M12 3l7 3v5.5c0 4.2-2.8 7.4-7 9.5-4.2-2.1-7-5.3-7-9.5V6z"/>',
  N = '<circle cx="12" cy="8" r="3.4"/><path d="M5.5 20c.6-3.6 3.2-5.5 6.5-5.5s5.9 1.9 6.5 5.5"/>',
  F = '<path d="M5 5l14 14M19 5L5 19"/><circle cx="5" cy="5" r="1.4"/><circle cx="19" cy="5" r="1.4"/>',
  L = '<path d="M12 21s-6-5.6-6-10.2A6 6 0 0 1 18 10.8C18 15.4 12 21 12 21z"/><circle cx="12" cy="10.5" r="2.3"/>',
  R = '<path d="M6 21V4h12v17M4 21h16"/><circle cx="14.5" cy="12.5" r=".9"/>',
  Thread = '<path d="M3.5 8c3.5-4 6 4 9 0s5-3 7 0M3.5 16c3.5-4 6 4 9 0s5-3 7 0"/>',
  E = '<path d="M12 3l1.8 5.2L19 10l-5.2 1.8L12 17l-1.8-5.2L5 10l5.2-1.8z"/>',
  Clock = '<circle cx="12" cy="12" r="8.5"/><path d="M12 7v5l3.5 2"/>',
  Track = '<path d="M6 21V4M6 5h11l-2.5 3.5L17 12H6"/>',
  Timer = '<path d="M7 3h10M7 21h10M8 3v4l4 5-4 5v4M16 3v4l-4 5 4 5v4"/>',
  Inv = '<path d="M6 8h12l1.5 12h-15zM9 8V6.5A3 3 0 0 1 15 6.5V8"/>',
  Wealth = '<circle cx="12" cy="12" r="8.5"/><path d="M12 7v10M9.5 9.5h4a1.8 1.8 0 0 1 0 3.5h-3a1.8 1.8 0 0 0 0 3.5h4.5"/>',
  Unit = '<rect x="4" y="7" width="16" height="10" rx="1.5"/><path d="M8 7v10M16 7v10"/>',
  Force = '<path d="M3.5 20L12 4l8.5 16zM9 20l3-6 3 6"/>',
  Faction = '<path d="M4 20V9l8-5 8 5v11M9 20v-6h6v6"/>',
  Deck = '<rect x="6" y="3.5" width="11" height="15" rx="1.5"/><path d="M9 21h9a1.5 1.5 0 0 0 1.5-1.5V8"/>',
  Goal = '<circle cx="12" cy="12" r="8.5"/><circle cx="12" cy="12" r="4.5"/><circle cx="12" cy="12" r="1"/>',
  Quest = '<path d="M12 3l2.6 5.6 6.1.7-4.5 4.2 1.2 6L12 16.5 6.6 19.5l1.2-6L3.3 9.3l6.1-.7z"/>',
  Party = '<circle cx="8" cy="9" r="2.5"/><circle cx="16" cy="9" r="2.5"/><path d="M3.5 19c.4-3 2.2-4.5 4.5-4.5M20.5 19c-.4-3-2.2-4.5-4.5-4.5M8.5 19c.4-3.2 1.7-4.5 3.5-4.5s3.1 1.3 3.5 4.5"/>',
  Loot = '<path d="M7 4h10l4 5-9 11L3 9z"/><path d="M3 9h18M9.5 4L8 9l4 11 4-11-1.5-5"/>',
  Advance = '<path d="M12 20V6M6 12l6-6 6 6"/>',
  Scenario = '<path d="M3 6l6-2 6 2 6-2v14l-6 2-6-2-6 2z"/>',
  gen = '<path d="M3 12V4h8l10 10-8 8z"/><circle cx="7.5" cy="8.5" r="1.2"/>',
}

function H.sprite()
  local names = {}
  for k in pairs(ICONS) do names[#names + 1] = k end
  table.sort(names)
  local o = { '<svg xmlns="http://www.w3.org/2000/svg" style="display:none" aria-hidden="true">' }
  for _, k in ipairs(names) do
    o[#o + 1] = fmt('<symbol id="ll-i-%s" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">%s</symbol>', k, ICONS[k])
  end
  return table.concat(o) .. '</svg>'
end

local function icon(ty) return fmt('<svg class="ll-ic" aria-hidden="true"><use href="#ll-i-%s"/></svg>', ICONS[ty] and ty or 'gen') end
local function type_class(ty) return 'll-t-' .. ty:gsub('[^%w]', '') end
local function text_html(s)
  return (esc(s):gsub('%*%*([^%s*][^*]-)%*%*', '<strong>%1</strong>'):gsub('%*([^%s*][^*]-)%*', '<em>%1</em>'))
end
local function span(cls, body) return '<span class="' .. cls .. '">' .. body .. '</span>' end
local function maxs(st) return st.max and ('/' .. st.max) or '' end

-- ---------------------------------------------------------------------------
-- Dice, cards, meters
-- ---------------------------------------------------------------------------
local PIPS = {
  { { 10, 10 } },
  { { 6, 6 }, { 14, 14 } },
  { { 6, 6 }, { 10, 10 }, { 14, 14 } },
  { { 6, 6 }, { 14, 6 }, { 6, 14 }, { 14, 14 } },
  { { 6, 6 }, { 14, 6 }, { 10, 10 }, { 6, 14 }, { 14, 14 } },
  { { 6, 6 }, { 14, 6 }, { 6, 10 }, { 14, 10 }, { 6, 14 }, { 14, 14 } },
}
local function die_face(n, state)
  local pips = PIPS[n]
  if not pips then return span('ll-die ll-die-n', esc(tostring(n))) end
  local o = { fmt('<svg class="ll-die%s" viewBox="0 0 20 20" role="img" aria-label="%d"><rect x="1.2" y="1.2" width="17.6" height="17.6" rx="4"/>', state and (' ' .. state) or '', n) }
  for _, p in ipairs(pips) do o[#o + 1] = fmt('<circle cx="%d" cy="%d" r="1.7"/>', p[1], p[2]) end
  return table.concat(o) .. '</svg>'
end

local function card_html(card, label)
  local k, face = card.kind, nil
  if k == 'std' then face = fmt('<b>%s</b><i>%s</i>', esc(card.rank), card.glyph)
  elseif k == 'joker' then face = '<b>★</b><small>Joker</small>'
  elseif k == 'color' then face = '<b>' .. esc(card.rank) .. '</b>'
  elseif k == 'major' then face = fmt('<b>%s</b><small>%s</small>', esc(card.rank), esc(card.name))
  elseif k == 'minor' then face = fmt('<b>%s</b><small>%s</small>', esc(card.rank), esc(card.name:match('of (.+)$') or ''))
  else face = '<small>' .. esc(card.name) .. '</small>' end           -- oracle card
  local fig = fmt('<span class="ll-card ll-card-%s ll-ink-%s%s" title="%s%s">%s</span>', k, card.color or 'ink', card.rev and ' ll-rev' or '',
    esc(card.name or card.tok), card.rev and ' (reversed)' or '', face)
  if label and label ~= '' and label ~= 'draw' then return span('ll-cardfig', fig .. span('ll-cardcap', esc(label))) end
  return fig
end

local function mini_card(card)
  return fmt('<span class="ll-mcard ll-ink-%s%s" title="%s">%s%s</span>', card.color or 'ink', card.rev and ' ll-rev' or '',
    esc(card.name or card.tok), esc(card.rank or card.tok), card.glyph or '')
end

local function clock_html(cur, max, kind)
  cur = cur or 0
  if not max then return fmt('<span class="ll-meter ll-meter-%s"><b class="ll-mnum">%s</b></span>', kind, esc(tostring(cur))) end
  if max <= 12 then
    local o = { fmt('<span class="ll-meter ll-clock ll-meter-%s" title="%d/%d">', kind, cur, max) }
    for i = 1, max do o[#o + 1] = '<i class="ll-seg' .. (i <= cur and ' on' or '') .. '"></i>' end
    o[#o + 1] = fmt('<b class="ll-mnum">%d/%d</b></span>', cur, max)
    return table.concat(o)
  end
  local pct = max > 0 and math.min(100, math.max(0, cur / max * 100)) or 0
  return fmt('<span class="ll-meter ll-bar ll-meter-%s" title="%d/%d"><span class="ll-barfill" style="width:%.0f%%"></span><b class="ll-mnum">%d/%d</b></span>', kind, cur, max, pct, cur, max)
end

local function timer_html(cur)
  cur = cur or 0
  local o = { fmt('<span class="ll-meter ll-timer" title="%d left">', cur) }
  if cur <= 12 then o[#o + 1] = cur == 0 and '<i class="ll-pip off"></i>' or ('<i class="ll-pip"></i>'):rep(cur) end
  return table.concat(o) .. '<b class="ll-mnum">' .. cur .. '</b></span>'
end

local function meter(ty, c)
  if ty == 'Timer' then return timer_html(c.v) end
  return clock_html(c.v, c.max, ty == 'Track' and 'track' or 'clock')
end

local function hp_bar(v, max)
  if not v or not max or max <= 0 then return '' end
  local pct = math.min(100, math.max(0, v / max * 100))
  return fmt('<span class="ll-hp%s" title="%s/%s"><span style="width:%.0f%%"></span></span>', pct <= 25 and ' low' or (pct <= 60 and ' mid' or ''), tostring(v), tostring(max), pct)
end

-- ---------------------------------------------------------------------------
-- Tag values & chips
-- ---------------------------------------------------------------------------
local CARD_CATS = { hand = 1, out = 1, deck = 1, discard = 1 }
local function item_html(cat, item)
  local c, lc = Cards.parse(item), cat:lower()
  if c and CARD_CATS[lc] then return mini_card(c) end
  if lc == 'exits' then
    local dir, rest = item:match('^(%u%u?)%s+(.+)$')
    if dir and T.DIRS[dir] then return fmt('<span class="ll-exit"><b>%s</b>%s</span>', dir, esc(rest)) end
  end
  return esc(item)
end

local function pn(n) return n < 0 and 'neg' or 'pos' end
local function v_span(cls, body) return span('ll-v' .. (cls and (' ll-v-' .. cls) or ''), body) end
local function change(from, to) return '<s>' .. from .. '</s><i>→</i><b>' .. to .. '</b>' end

local function value_html(v, snap)
  local k = v.k
  if k == 'plain' then return v_span(nil, esc(v.v))
  elseif k == 'rm' then return '<span class="ll-v ll-v-rm" title="removed">' .. esc(v.v) .. '</span>'
  elseif k == 'repl' then return v_span('repl', fmt('<s>%s</s><i>→</i>%s', esc(v.from), esc(v.to)))
  elseif k == 'cat' then
    local items = {}
    for _, it in ipairs(v.items) do
      local inner = item_html(v.cat, it.v)
      if it.op == 'add' then inner = span('ll-add', '+') .. inner
      elseif it.op == 'rm' then inner = span('ll-rmi', inner) end
      items[#items + 1] = span('ll-ci', inner)
    end
    if #items == 0 then items[1] = span('ll-ci ll-none', 'none') end
    return v_span('cat', '<em>' .. esc(v.cat) .. '</em>' .. table.concat(items))
  elseif k == 'count' then
    if v.op == 'delta' then return v_span('count', fmt('<b class="%s">×%s</b>', pn(v.v), signed(v.v))) end
    if v.op == 'change' then return v_span('count', change('×' .. v.from, '×' .. v.v)) end
    return v_span('count', '<b>×' .. v.v .. '</b>')
  elseif k == 'stat' then
    local after, lab = T.find_stat(snap, v.label), '<em>' .. esc(v.label) .. '</em>'
    if v.op == 'delta' then
      local aft = ''
      if after and after.v ~= nil and not after.rel then
        aft = span('ll-after', tostring(after.v) .. maxs(after))
        if T.is_hp(v.label) then aft = aft .. hp_bar(after.v, after.max or after.peak) end
      end
      return v_span('stat', fmt('%s<b class="%s">%s</b>%s', lab, pn(v.v), signed(v.v), aft))
    elseif v.op == 'change' then
      return v_span('stat', lab .. change(tostring(v.from), tostring(v.v)))
    end
    local val = tostring(v.v) .. (v.max and ('/' .. tostring(v.max)) or '') .. (v.each and (' ' .. v.each) or '')
    local bar = (T.is_hp(v.label) or v.max) and hp_bar(v.v, v.max or (after and after.peak)) or ''
    return v_span('stat', lab .. '<b>' .. esc(val) .. '</b>' .. bar)
  elseif k == 'die' then
    return v_span('die', '<em>' .. esc(v.label) .. '</em>' .. (v.from and change(esc(v.from), esc(v.v)) or ('<b>' .. esc(v.v) .. '</b>')))
  elseif k == 'armor' then
    local o = {}
    for _, l in ipairs(v.locs) do
      o[#o + 1] = span('ll-loc', '<em>' .. esc(l.code) .. '</em>' .. (l.from and fmt('<s>%d</s>→%d', l.from, l.v) or tostring(l.v)))
    end
    return v_span('armor', '<em>Armor</em>' .. table.concat(o))
  end
  return v_span(nil, esc(v.raw or ''))
end

local function counter_html(tag, snap)
  local c, after = tag.counter, snap and snap.counter or {}
  local d = c.op == 'delta' and ('<b class="ll-delta ' .. pn(c.v) .. '">' .. signed(c.v) .. '</b>') or ''
  if tag.type == 'Timer' then return d .. timer_html(after.v or c.v or 0) end
  return d .. clock_html(after.v or c.v, after.max or c.max, tag.type == 'Track' and 'track' or 'clock')
end

local function chip_html(seg, R)
  local tag = seg.tag
  local ty, snap, name = tag.type, R.store.snaps[seg.snap], T.display_name(tag.type, tag.name)
  local parts = { icon(ty), '<b class="ll-tn">' .. esc(name) .. '</b>' }
  if tag.counter then parts[#parts + 1] = counter_html(tag, snap) end
  for _, v in ipairs(tag.vals) do parts[#parts + 1] = value_html(v, snap) end
  local _, st = T.status_of(ty, snap)
  local cls = 'll-tag ' .. type_class(ty) .. (tag.ref and ' ll-ref' or '') .. (seg.actor and ' ll-as-actor' or '') .. (st and (' ll-st-' .. st) or '')
  return fmt('<span class="%s" data-key="%s" data-snap="%d" tabindex="0" role="button" title="%s: %s">%s</span>',
    cls, esc(seg.key), seg.snap, esc(T.type_info(ty).label), esc(name), table.concat(parts))
end
H.chip = chip_html

-- An actor / speaker name: a tag chip when the log tracks it, otherwise a dashed look-alike.
local function actor_chip(seg, R)
  if seg.tag then return chip_html(seg, R) end
  local ty = seg.type or 'N'
  return fmt('<span class="ll-tag ll-as-actor ll-unlinked %s" title="%s (no tag tracks this name)">%s<b class="ll-tn">%s</b></span>',
    type_class(ty), esc(seg.name), icon(ty), esc(seg.name))
end

local JOIN = { assist = '<i class="ll-join" title="assists">›</i>', joint = '<i class="ll-join" title="together">+</i>' }
local function actors_html(segs, mode, R)
  if not segs or #segs == 0 then return '' end
  local o = {}
  for _, sg in ipairs(segs) do o[#o + 1] = actor_chip(sg, R) end
  return span('ll-actors', table.concat(o, JOIN[mode] or ''))
end

local function segs_html(segs, R)
  local o = {}
  for _, s in ipairs(segs or {}) do
    if type(s) == 'string' then o[#o + 1] = text_html(s)
    elseif s.tag then o[#o + 1] = chip_html(s, R)
    elseif s.move then o[#o + 1] = fmt('<span class="ll-move"><b>%s</b><i>→</i><b>%s</b></span>', esc(s.move.from), esc(s.move.to))
    elseif s.dir then o[#o + 1] = '<em class="ll-dir">' .. esc(s.dir) .. '</em>'
    elseif s.ctx then
      local plus = s.ctx.sign == '+'
      o[#o + 1] = span('ll-ctx ' .. (plus and 'plus' or 'minus'), (plus and '+' or '−') .. '[' .. esc(s.ctx.inner) .. ']')
    end
  end
  return (table.concat(o, ' '):gsub(' </', '</'):gsub('%s+([,.;:!?])', '%1'))
end

-- ---------------------------------------------------------------------------
-- Rows
-- ---------------------------------------------------------------------------
local function pill(text, tone, code)
  return fmt('<span class="ll-pill ll-tone-%s">%s</span>', tone or 'neutral', esc(text)) ..
      (code and fmt('<span class="ll-code" title="shorthand">%s</span>', esc(code)) or '')
end

local function dice_html(d)
  if not d then return '' end
  local expr = (d.expr and d.expr ~= '') and span('ll-expr', esc(d.expr)) or ''
  if d.card then return span('ll-dice', (expr ~= '' and (expr .. '<span class="ll-eq">=</span>') or '') .. card_html(d.card)) end
  local o = { expr }
  if d.multi then return span('ll-dice', expr) end
  local total = tonumber(d.total)
  if d.faces and #d.faces > 0 and #d.faces <= 12 then
    o[#o + 1] = '<span class="ll-faces">'
    for i, f in ipairs(d.faces) do
      local st = d.keep and d.keep[i] or nil
      o[#o + 1] = d.sides == 6 and die_face(f, st) or span('ll-die ll-die-n' .. (st and (' ' .. st) or ''), f)
    end
    o[#o + 1] = '</span>'
    local extra = d.detail and U.trim(d.detail:gsub('^[%d,%s%-]+', '')) or ''
    if extra ~= '' then o[#o + 1] = span('ll-detail', esc(extra)) end
  elseif d.sides == 6 and d.n == 1 and total and total >= 1 and total <= 6 and not d.expr:find('[%+%-]') then
    return span('ll-dice', expr .. '<span class="ll-eq">=</span>' .. die_face(total))
  end
  if d.total then o[#o + 1] = '<span class="ll-eq">=</span><b class="ll-total">' .. esc(d.total) .. '</b>' end
  return span('ll-dice', table.concat(o))
end

local function desc(s) return s and span('ll-desc', esc(s)) or '' end
local function row_div(cls, sym, title, body) return fmt('<div class="ll-row %s"><span class="ll-sym" title="%s">%s</span><div class="ll-rb">%s</div></div>', cls, title, sym, body) end
-- shown instead of "d" / "tbl" when the reader hides mechanics
local STORY_SYM = '<span class="ll-sym ll-sym-story" title="Result">→</span>'
local function mech_row(cls, sym, title, has_out, body)
  return fmt('<div class="ll-row %s%s"><span class="ll-sym ll-sym-%s" title="%s">%s</span>%s<div class="ll-rb">%s</div></div>',
    cls, has_out and ' ll-has-out' or '', sym:sub(1, 1), title, sym, has_out and STORY_SYM or '', body)
end

local function note_html(n, inline)
  local tag = inline and 'span' or 'div'
  return fmt('<%s class="ll-note ll-note-%s%s"><span class="ll-nl">%s</span><span class="ll-nt">%s</span></%s>',
    tag, esc(inline and n.label or n.label:gsub('%s+', '-')), inline and ' inline' or '', esc(n.label), segs_html(n.segs, n.R), tag)
end

local function row_html(row, R)
  local r = row.r
  if r == 'action' then
    local who = row.actor and actors_html(row.actor.segs, row.actor.mode, R) or ''
    return row_div('ll-action' .. (row.actor and row.actor.mode == 'single' and ' ll-other' or ''), '@', 'Action', who .. segs_html(row.segs, R))
  elseif r == 'question' then
    return row_div('ll-question', '?', 'Oracle question', segs_html(row.segs, R) .. (row.likelihood and span('ll-like', esc(row.likelihood)) or ''))
  elseif r == 'roll' then
    -- Mechanics (label, dice, target) sit in .ll-mech; the verdict in .ll-out stays visible when
    -- the reader hides mechanics, so every question and action keeps its conclusion.
    local m = {}
    if row.label then m[#m + 1] = span('ll-rlabel', text_html(row.label)) end
    for _, c in ipairs(row.ctx_plus) do m[#m + 1] = span('ll-ctx plus', '+' .. esc(c)) end
    for _, c in ipairs(row.ctx_minus) do m[#m + 1] = span('ll-ctx minus', '−' .. esc(c)) end
    for _, c in ipairs(row.ctx_legacy or {}) do m[#m + 1] = span('ll-ctx', esc(c)) end
    m[#m + 1] = dice_html(row.dice) .. desc(row.desc)
    for _, x in ipairs(row.extra or {}) do m[#m + 1] = span('ll-join', ',') .. dice_html(x.dice) .. desc(x.desc) end
    if row.cmp and row.target then m[#m + 1] = span('ll-cmp', esc(row.cmp)) .. span('ll-target', segs_html(row.target, R)) end
    local o = { actors_html(row.who_segs, row.who_mode, R), span('ll-mech', table.concat(m)) }
    local ot = row.outcome_text
    if ot then
      local body = (ot:find('\1', 1, true) and row.outcome) and ('<b>' .. segs_html(row.outcome, R) .. '</b>')
        or pill(ot, P.tone(ot), P.ANSWER_CODES[ot] and ot or nil)
      o[#o + 1] = span('ll-out', '<span class="ll-arrow">→</span>' .. body .. (row.outcome_extra and span('ll-detail', '(' .. esc(row.outcome_extra) .. ')') or ''))
    end
    return mech_row('ll-roll', 'd', 'Roll', ot ~= nil, table.concat(o))
  elseif r == 'table' then
    local has_out = (row.result or row.axes or row.cards) and true or false
    -- in story mode a generator keeps its name ("Weather: cold"); an oracle shows only its answer
    local lname = row.name and row.name:lower()
    local oracle = lname and (lname:find('oracle') or lname:find('fate'))
    local label_cls = ((has_out and not oracle) and 'll-rlabel ll-keep' or 'll-rlabel ll-mech') .. (row.name and row.name:find(':%s*$') and ' ll-colon' or '')
    local o = {}
    if row.cards then
      if row.name then o[#o + 1] = span(label_cls, esc(row.name)) end
      local cs = {}
      for _, c in ipairs(row.cards) do cs[#cs + 1] = card_html(c.card, c.label) end
      o[#o + 1] = span('ll-spread', table.concat(cs)) .. desc(row.desc)
    else
      if row.name then o[#o + 1] = span(label_cls, text_html(row.name)) end
      local m = (row.deftype and span('ll-deftype', esc(row.deftype)) or '') .. dice_html(row.dice) .. desc(row.desc)
      if m ~= '' then o[#o + 1] = span('ll-mech', m) end
    end
    local def = lname and R.defs[lname]
    if row.options and not row.result then
      o[#o + 1] = '<div class="ll-opts">'
      for _, op in ipairs(row.options) do o[#o + 1] = '<span class="ll-opt" data-opt="' .. esc(op:lower()) .. '">' .. esc(op) .. '</span>' end
      o[#o + 1] = '</div>'
    end
    if row.entries then
      o[#o + 1] = '<ol class="ll-entries">'
      for _, e in ipairs(row.entries) do o[#o + 1] = fmt('<li><b>%s</b><span>%s</span></li>', esc(e.key), segs_html(e.segs, R)) end
      o[#o + 1] = '</ol>'
    end
    if row.axes then
      o[#o + 1] = '<dl class="ll-axes">'
      for _, ax in ipairs(row.axes) do
        o[#o + 1] = fmt('<dt>%s</dt><dd>%s%s</dd>', esc(ax.label),
          ax.dice and span('ll-mech', dice_html(ax.dice) .. '<span class="ll-arrow">→</span>') or '',
          ax.result and span('ll-result', segs_html(ax.result, R)) or '')
      end
      o[#o + 1] = '</dl>'
    end
    if row.result then
      o[#o + 1] = span('ll-out', '<span class="ll-arrow">→</span>' .. span('ll-result', segs_html(row.result, R)))
      -- show the options that were in play when a filtered set was defined earlier
      if def and def.options then
        local picked = P.plain_text(row.result):lower()
        o[#o + 1] = '<div class="ll-opts ll-opts-ctx">'
        for _, op in ipairs(def.options) do o[#o + 1] = span('ll-opt' .. (op:lower() == picked and ' pick' or ''), esc(op)) end
        o[#o + 1] = '</div>'
      end
    end
    if lname and (row.options or row.entries) then R.defs[lname] = row end
    return mech_row('ll-tbl', 'tbl', 'Table / generator', has_out, table.concat(o))
  elseif r == 'answer' then
    local body = (row.text:find('\1', 1, true) and row.segs) and ('<b>' .. segs_html(row.segs, R) .. '</b>')
      or pill(row.code and P.ANSWER_CODES[row.code] or row.text, P.tone(row.text), row.code)
    return row_div('ll-answer', '→', 'Answer', body .. (row.ref and ('<span class="ll-ref-roll" title="roll">' .. esc(row.ref) .. '</span>') or ''))
  elseif r == 'cons' then return row_div('ll-cons', '⇒', 'Consequence', segs_html(row.segs, R))
  elseif r == 'event' then return row_div('ll-event', '!', 'World event', segs_html(row.segs, R))
  elseif r == 'tags' then return '<div class="ll-tagrow">' .. segs_html(row.segs, R) .. '</div>'
  elseif r == 'note' then return note_html({ label = row.label, segs = row.segs, R = R })
  end
  return ''
end

-- ---------------------------------------------------------------------------
-- Rosters, scene lines, blocks
-- ---------------------------------------------------------------------------
local ROSTER_CATS = { status = 1, pos = 1, zone = 1 }
local function roster_auto_html(list, R)
  local cells = {}
  for _, s in ipairs(list) do
    if s.stats or s.count or s.armor or s.plain or s.cats then
      local bits, out = {}, false
      for _, st in ipairs(s.stats or {}) do
        if st.v ~= nil then
          bits[#bits + 1] = span('ll-rs-stat', '<em>' .. esc(st.label) .. '</em><b>' .. tostring(st.v) .. maxs(st) .. '</b>' ..
            (T.is_hp(st.label) and hp_bar(st.v, st.max or st.peak) or ''))
        elseif st.die then bits[#bits + 1] = span('ll-rs-stat', '<em>' .. esc(st.label) .. '</em><b>' .. esc(st.die) .. '</b>') end
      end
      if s.count then bits[#bits + 1] = span('ll-rs-stat', '<b>×' .. s.count .. '</b>') end
      for _, c in ipairs(s.cats or {}) do
        if ROSTER_CATS[c.name:lower()] then bits[#bits + 1] = span('ll-rs-cat', '<em>' .. esc(c.name) .. '</em>' .. esc(table.concat(c.items, ', '))) end
      end
      for _, p in ipairs(s.plain or {}) do
        local f = T.FLAGS[p:lower()]
        if f then bits[#bits + 1] = span('ll-rs-flag ' .. p:lower(), esc(p)); out = out or f == 'out' end
      end
      cells[#cells + 1] = fmt('<span class="ll-rs ll-tag %s%s" data-key="%s" tabindex="0" role="button">%s<b class="ll-rs-n ll-tn">%s</b>%s</span>',
        type_class(s.type), out and ' out' or '', esc(s.key), icon(s.type), esc(T.display_name(s.type, s.name)), table.concat(bits))
    end
  end
  if #cells == 0 then return '' end
  return '<div class="ll-roster" title="State at the start of this round">' .. table.concat(cells) .. '</div>'
end

local BLOCK_META = {
  ['COMBAT'] = { 'combat', 'Combat', 'F' },
  ['BATTLE'] = { 'battle', 'Battle', 'Unit' },
  ['CAMPAIGN'] = { 'campaign', 'Campaign state', 'Force' },
  ['RESOURCES'] = { 'resources', 'Resources', 'Inv' },
  ['DUNGEON STATUS'] = { 'dungeon', 'Dungeon status', 'R' },
}

local function skind(sc) return (sc.kind == 'flashback' or sc.kind == 'montage') and span('ll-skind', sc.kind) or '' end
-- POV, tags and notes of a scene header
local function scene_bits(sc, R)
  local o = ''
  if sc.pov then o = '<span class="ll-spov" title="point of view"><em>POV</em>' .. actor_chip(sc.pov_seg, R) .. '</span>' end
  for _, tg in ipairs(sc.tags) do o = o .. chip_html(tg, R) end
  for _, n in ipairs(sc.notes) do o = o .. note_html({ label = n.label, segs = n.segs, R = R }, true) end
  return o
end

local function scene_line_html(sc, R)
  return fmt('<div class="ll-sceneline ll-sc-%s"><span class="ll-sid">%s</span>%s%s%s</div>', sc.kind, esc(sc.id), skind(sc),
    sc.ctx and span('ll-sctx', text_html(sc.ctx)) or '', scene_bits(sc, R))
end

-- Everything in a scene header except the id/context (those live in the real heading).
function H.scene_extras_html(sc, R)
  local o = skind(sc) .. scene_bits(sc, R)
  return o ~= '' and ('<div class="ll-sceneextras">' .. o .. '</div>') or ''
end

-- Resource / campaign / dungeon blocks: grouped tag sheets
local function resources_sheet(tags, R)
  local groups = { PC = {}, Wealth = {}, Inv = {}, other = {} }
  for _, sg in ipairs(tags) do table.insert(groups[sg.tag.type] or groups.other, sg) end
  local o = { '<div class="ll-sheet">' }
  for _, sec in ipairs({ { 'Character', 'PC', 'pc' }, { 'Wealth', 'Wealth', 'wealth' }, { 'Inventory', 'Inv', 'inv' }, { 'Other', 'other', 'other' } }) do
    local list = groups[sec[2]]
    if #list > 0 then
      o[#o + 1] = fmt('<div class="ll-sheet-sec ll-sheet-%s"><h5>%s</h5><div class="ll-sheet-items">', sec[3], sec[1])
      for _, sg in ipairs(list) do
        if sg.tag.type == 'Inv' then
          local snap = R.store.snaps[sg.snap] or {}
          local props = {}
          for _, p in ipairs(snap.plain or {}) do props[#props + 1] = v_span(nil, esc(p)) end
          for _, st in ipairs(snap.stats or {}) do props[#props + 1] = v_span('stat', '<em>' .. esc(st.label) .. '</em><b>' .. tostring(st.v or '') .. maxs(st) .. '</b>') end
          for _, c in ipairs(snap.cats or {}) do props[#props + 1] = v_span('cat', '<em>' .. esc(c.name) .. '</em>' .. esc(table.concat(c.items, ', '))) end
          o[#o + 1] = fmt('<span class="ll-item" data-key="%s" data-snap="%d" tabindex="0">%s<span class="ll-iname">%s</span>%s<span class="ll-iprops">%s</span></span>',
            esc(sg.key), sg.snap, icon('Inv'), esc(sg.tag.name), snap.count and ('<b class="ll-icount">×' .. snap.count .. '</b>') or '', table.concat(props))
        else
          o[#o + 1] = chip_html(sg, R)
        end
      end
      o[#o + 1] = '</div></div>'
    end
  end
  return table.concat(o) .. '</div>'
end

local function rooms_cards(tags, R)
  local o = { '<div class="ll-rooms">' }
  for _, sg in ipairs(tags) do
    if sg.tag.type == 'R' then
      local snap = R.store.snaps[sg.snap] or {}
      local status, exits = {}, {}
      for _, c in ipairs(snap.cats or {}) do
        if c.name:lower() == 'status' then status = c.items end
        if c.name:lower() == 'exits' then exits = c.items end
      end
      local desc_ = snap.plain and table.concat(snap.plain, ', ') or ''
      local scls, st, ex = '', {}, {}
      for _, s in ipairs(status) do
        local c = ' st-' .. s:lower():gsub('[^%w]', '')
        scls = scls .. c
        st[#st + 1] = span('ll-status' .. c, esc(s))
      end
      for _, e in ipairs(exits) do ex[#ex + 1] = span('ll-ci', item_html('exits', e)) end
      o[#o + 1] = fmt('<div class="ll-room%s" data-key="%s" data-snap="%d" tabindex="0"><div class="ll-room-h">%s<b>%s</b></div>%s<div class="ll-room-s">%s</div>%s</div>',
        scls, esc(sg.key), sg.snap, icon('R'), esc(T.display_name('R', sg.tag.name)), desc_ ~= '' and ('<div class="ll-room-d">' .. esc(desc_) .. '</div>') or '',
        table.concat(st), #ex > 0 and ('<div class="ll-room-x">' .. table.concat(ex) .. '</div>') or '')
    end
  end
  return table.concat(o) .. '</div>'
end

-- opts.all: draw every room (campaign index); otherwise only rooms explored so far, with a short
-- stub where an exit leads somewhere not yet visited.
function H.map_html(R, opts)
  opts = opts or {}
  local rooms = T.rooms(R.store)
  if #rooms == 0 then return '' end
  local levels = Map.build(rooms, { explored_only = not opts.all, trail = T.trail(R.store) })
  if #levels == 0 then return '' end
  local o = { '<figure class="ll-mapfig">' }
  for _, lv in ipairs(levels) do o[#o + 1] = Map.svg(lv) end
  local key = Map.key(levels)
  if #key > 0 then
    o[#o + 1] = '<ul class="ll-map-key">'
    for _, k in ipairs(key) do o[#o + 1] = fmt('<li><b>%s</b> %s</li>', esc(k.label), esc(table.concat(k.features, ' · '))) end
    o[#o + 1] = '</ul>'
  end
  o[#o + 1] = '<figcaption>' .. (opts.all and 'All rooms in the log · dashed = unexplored' or 'Explored so far · dashed stub = exit not yet taken') ..
    ' · arrows = route taken, small numbers = order · filled door = locked · <b>S</b> = secret · ▲ = trap</figcaption></figure>'
  return table.concat(o)
end

-- ---------------------------------------------------------------------------
-- Item dispatcher
-- ---------------------------------------------------------------------------
function H.new_R(store, opts) return { store = store, opts = opts or {}, defs = {} } end

local function dialogue_html(it, R)
  local o = { '<div class="ll-dlg">' }
  for _, l in ipairs(it.lines) do
    o[#o + 1] = fmt('<div class="ll-line ll-%s"><span class="ll-who">%s%s</span><div class="ll-said">%s</div></div>',
      l.who == 'PC' and 'pc' or 'npc', actor_chip(l.seg, R), l.how and span('ll-how', esc(l.how)) or '', segs_html(l.segs, R))
  end
  return table.concat(o) .. '</div>'
end

-- No wrapper element: blocks (COMBAT, DUNGEON STATUS, ...) may open in one code block and close in
-- another, so the output is a flat run of elements with <section> opened and closed as items go.
function H.render_items(items, R)
  local out, i = {}, 1
  while i <= #items do
    local it = items[i]
    local t = it.t
    if t == 'beat' then
      local rows = {}
      for _, row in ipairs(it.rows) do
        local h = row_html(row, R)
        rows[#rows + 1] = row.sid and h:gsub('^<div ', '<div data-roll="' .. row.sid .. '" ', 1) or h
      end
      out[#out + 1] = '<div class="ll-beat' .. (it.tone and (' ll-tone-' .. it.tone) or '') .. (it.open_question and ' is-open' or '') ..
        (it.kind == 'event' and ' ll-beat-event' or '') .. '">' .. table.concat(rows) .. '</div>'
    elseif t == 'prose' then out[#out + 1] = '<p class="ll-prose">' .. segs_html(it.segs, R) .. '</p>'
    elseif t == 'tags' or t == 'note' then out[#out + 1] = row_html({ r = t, label = it.label, segs = it.segs }, R)
    elseif t == 'dialogue' then out[#out + 1] = dialogue_html(it, R)
    elseif t == 'quote' then
      local lines = {}
      for _, l in ipairs(it.lines) do lines[#lines + 1] = text_html(l) end
      out[#out + 1] = '<blockquote class="ll-doc">' .. table.concat(lines, '<br>') .. '</blockquote>'
    elseif t == 'scene' then out[#out + 1] = scene_line_html(it.scene, R)
    elseif t == 'header' then
      local f = {}
      for _, fl in ipairs(it.fields) do f[#f + 1] = fmt('<dt>%s</dt><dd>%s</dd>', esc(fl.key), segs_html(fl.segs, R)) end
      out[#out + 1] = fmt('<div class="ll-hdr"><div class="ll-hdr-t">%s</div>%s</div>', esc(it.title), #f > 0 and ('<dl>' .. table.concat(f) .. '</dl>') or '')
    elseif t == 'divider' then out[#out + 1] = '<div class="ll-divider"><span>' .. esc(it.title) .. '</span></div>'
    elseif t == 'round' then
      local head = { '<header class="ll-round-h"><span class="ll-rn">' .. (it.marker == 'Rd' and 'Round ' or 'Turn ') .. it.n .. '</span>' }
      if it.phase then head[#head + 1] = span('ll-phase', esc(it.phase)) end
      if it.init then
        local ch = {}
        for _, x in ipairs(it.init) do ch[#ch + 1] = span('ll-init', actor_chip(x.seg, R) .. (x.v and ('<b>' .. x.v .. '</b>') or '')) end
        head[#head + 1] = '<span class="ll-inits" title="initiative"><em>init</em>' .. table.concat(ch) .. '</span>'
      end
      out[#out + 1] = '<section class="ll-round ll-round-' .. it.marker:lower() .. '">' .. table.concat(head) .. '</header>'
      if it.roster then out[#out + 1] = '<div class="ll-roster ll-roster-explicit"><em>Roster</em>' .. segs_html(it.roster, R) .. '</div>'
      elseif it.roster_auto then out[#out + 1] = roster_auto_html(it.roster_auto, R) end
    elseif t == 'end_round' or t == 'close' then out[#out + 1] = '</section>'
    elseif t == 'open' then
      local m = BLOCK_META[it.name] or { 'generic', U.cap(it.name:lower()), 'gen' }
      out[#out + 1] = fmt('<section class="ll-block ll-block-%s"><header class="ll-block-h">%s<span>%s</span></header>', m[1], icon(m[3]), esc(m[2]))
      local close_at, tags, notes = P.sheet(items, i)
      if close_at then
        if it.name == 'RESOURCES' then out[#out + 1] = resources_sheet(tags, R)
        else
          out[#out + 1] = rooms_cards(tags, R)
          if R.opts.map ~= false then out[#out + 1] = H.map_html(R) end
        end
        for _, n in ipairs(notes) do out[#out + 1] = row_html({ r = 'note', label = n.label, segs = n.segs }, R) end
        out[#out + 1] = '</section>'
        i = close_at
      end
    end
    i = i + 1
  end
  return table.concat(out)
end

-- ---------------------------------------------------------------------------
-- Index (static tables), cover, session meta
-- ---------------------------------------------------------------------------
local function state_summary_html(snap)
  if not snap then return '' end
  local o = {}
  for _, p in ipairs(snap.plain or {}) do o[#o + 1] = v_span(nil, esc(p)) end
  for _, c in ipairs(snap.cats or {}) do
    local items = {}
    for _, it in ipairs(c.items) do items[#items + 1] = span('ll-ci', item_html(c.name, it)) end
    o[#o + 1] = v_span('cat', '<em>' .. esc(c.name) .. '</em>' .. table.concat(items))
  end
  for _, st in ipairs(snap.stats or {}) do
    if st.die then o[#o + 1] = v_span('die', '<em>' .. esc(st.label) .. '</em><b>' .. esc(st.die) .. '</b>')
    elseif st.v ~= nil then
      local bar = (T.is_hp(st.label) or st.max) and hp_bar(st.v, st.max or st.peak) or ''
      o[#o + 1] = v_span('stat', '<em>' .. esc(st.label) .. '</em><b>' .. tostring(st.v) .. maxs(st) .. '</b>' .. bar)
    end
  end
  if snap.count ~= nil then o[#o + 1] = v_span('count', '<b>×' .. snap.count .. '</b>') end
  if snap.armor then
    local l = {}
    for _, a in ipairs(snap.armor) do l[#l + 1] = span('ll-loc', '<em>' .. esc(a.code) .. '</em>' .. a.v) end
    o[#o + 1] = v_span('armor', '<em>Armor</em>' .. table.concat(l))
  end
  return table.concat(o)
end

function H.index_html(R, types)
  local elems = R.store:sorted(types)
  if #elems == 0 then return '<div class="ll-index ll-empty">No tracked elements yet.</div>' end
  local o, cur = { '<div class="ll-index">' }, nil
  for _, e in ipairs(elems) do
    if e.type ~= cur then
      if cur then o[#o + 1] = '</tbody></table>' end
      cur = e.type
      o[#o + 1] = fmt('<h4 class="ll-index-h %s">%s%s</h4><table class="ll-itab"><thead><tr><th>Name</th><th>State</th><th>First seen</th><th>Mentions</th></tr></thead><tbody>',
        type_class(e.type), icon(e.type), esc(T.type_info(e.type).plural))
    end
    local snap = R.store:current(e.type, e.name)
    local st_label, st = T.status_of(e.type, snap)
    local name = fmt('<span class="ll-tag %s%s" data-key="%s" tabindex="0" role="button">%s<b class="ll-tn">%s</b></span>',
      type_class(e.type), st and (' ll-st-' .. st) or '', esc(e.key), icon(e.type), esc(T.display_name(e.type, e.name)))
    o[#o + 1] = fmt('<tr><td>%s</td><td>%s%s%s</td><td class="ll-where">%s</td><td class="ll-num">%d</td></tr>', name,
      st_label and fmt('<span class="ll-status st-%s">%s</span>', st, esc(st_label)) or '', snap and snap.counter and meter(e.type, snap.counter) or '',
      state_summary_html(T.without_status(snap, st_label)), esc(T.where_text(e.first)), #e.mentions)
  end
  return table.concat(o) .. '</tbody></table></div>'
end

H.COVER_KEYS = {
  { 'ruleset', 'Ruleset' }, { 'system', 'System' }, { 'genre', 'Genre' }, { 'setting', 'Setting' },
  { 'player', 'Player' }, { 'pcs', 'Characters' }, { 'start_date', 'Started' }, { 'last_update', 'Updated' },
  { 'tools', 'Tools' }, { 'themes', 'Themes' }, { 'tone', 'Tone' }, { 'inspiration', 'Inspiration' },
  { 'safety_tools', 'Safety tools' }, { 'notes', 'Notes' },
}

-- fields: list of {key=, label=, text=}  (text may contain tags, e.g. pcs: [PC:...])
function H.cover_html(fields, R)
  local o = { '<div class="ll-cover"><dl>' }
  for _, f in ipairs(fields) do
    local parts = {}
    for _, p in ipairs(T.cover_parts(R.store, f.text)) do parts[#parts + 1] = type(p) == 'string' and esc(p) or chip_html(p, R) end
    o[#o + 1] = fmt('<div class="ll-cv-%s"><dt>%s</dt><dd>%s</dd></div>', esc(f.key), esc(f.label), table.concat(parts))
  end
  return table.concat(o) .. '</dl></div>'
end

-- Session meta strip: "Date: 2025-09-03 | Duration: 1h30 | Scenes: S1-S2"
function H.session_meta_html(list)
  local o = {}
  for _, p in ipairs(list) do o[#o + 1] = fmt('<span class="ll-sm"><em>%s</em>%s</span>', esc(p[1]), esc(p[2])) end
  return '<div class="ll-sessionmeta">' .. table.concat(o) .. '</div>'
end

-- End-of-session summary (T.changes): new elements on one line, then one line per element that changed
function H.summary_html(list, R)
  local new, rows = {}, {}
  for _, it in ipairs(list) do
    local bits = {}
    for k, c in ipairs(it.changes) do
      if not (k == 1 and c.text == 'new') then
        bits[#bits + 1] = span('ll-sum-c', (c.label and ('<em>' .. esc(c.label) .. '</em> ') or '') ..
          (c.text and esc(c.text) or change(esc(c.from), esc(c.to))))
      end
    end
    local chip = chip_html({ tag = { type = it.e.type, name = it.e.name, vals = {} }, snap = it.snap, key = it.e.key }, R)
    if it.changes[1].text == 'new' then new[#new + 1] = span('ll-sum-n', chip .. table.concat(bits))
    else rows[#rows + 1] = '<li>' .. chip .. table.concat(bits) .. '</li>' end
  end
  return '<details class="ll-summary" open><summary>What changed this session</summary>' ..
    (#new > 0 and ('<div class="ll-sum-new"><em>New</em>' .. table.concat(new) .. '</div>') or '') ..
    (#rows > 0 and ('<ul>' .. table.concat(rows) .. '</ul>') or '') .. '</details>'
end

-- Static dice / table statistics (Stats.sections)
function H.stats_html(sections)
  if #sections == 0 then return '<div class="ll-index ll-empty">No rolls yet.</div>' end
  local o = { '<div class="ll-index ll-statsum">' }
  for _, sec in ipairs(sections) do
    o[#o + 1] = '<h4 class="ll-index-h">' .. esc(sec.title) .. '</h4>'
    if sec.line then
      for _, l in ipairs(sec.line) do o[#o + 1] = '<p>' .. esc(l) .. '</p>' end
    else
      local h = {}
      for _, c in ipairs(sec.head) do h[#h + 1] = '<th>' .. esc(c) .. '</th>' end
      o[#o + 1] = '<table class="ll-itab"><thead><tr>' .. table.concat(h) .. '</tr></thead><tbody>'
      for _, r in ipairs(sec.rows) do
        local c = {}
        for i, v in ipairs(r) do c[#c + 1] = (i == 1 and '<td>' or '<td class="ll-num">') .. esc(v) .. '</td>' end
        o[#o + 1] = '<tr>' .. table.concat(c) .. '</tr>'
      end
      o[#o + 1] = '</tbody></table>'
    end
  end
  return table.concat(o) .. '</div>'
end

-- ---------------------------------------------------------------------------
-- JSON data for the interactive layer
-- ---------------------------------------------------------------------------
local function list_or_array(t) return #t > 0 and t or U.array() end

function H.data_script(R)
  local snaps, elems, sessions, seen = {}, {}, {}, {}
  for i = 1, #R.store.snaps do snaps[i] = R.store.snaps[i] or U.array() end
  for _, e in ipairs(R.store:sorted()) do
    local cur = R.store:current(e.type, e.name)
    local st_label, st = T.status_of(e.type, cur)
    -- timeline: every mention, with what it changed  [snap id, where, change text, is reference, session]
    local m, ses, ses_seen = {}, {}, {}
    for _, mn in ipairs(e.mentions) do
      if mn.where and mn.where.scene ~= 'cover' then
        local sname = mn.where.session or ''
        m[#m + 1] = { mn.snap, T.where_text(mn.where), mn.change or '', mn.ref and 1 or 0, sname }
        if sname ~= '' and not ses_seen[sname] then ses_seen[sname] = true; ses[#ses + 1] = sname end
      end
    end
    elems[#elems + 1] = { key = e.key, type = e.type, name = T.display_name(e.type, e.name), first = T.where_text(e.first), n = #m,
      state = cur, status = st_label, st = st, m = list_or_array(m), ses = list_or_array(ses) }
  end
  for _, sname in ipairs(R.sessions or {}) do
    if not seen[sname] then seen[sname] = true; sessions[#sessions + 1] = sname end
  end
  local types = {}
  for k, v in pairs(T.TYPES) do types[k] = { label = v.label, plural = v.plural, order = v.order } end
  local rolls = (R.opts.stats ~= false and R.rolls and #R.rolls > 0) and Stats.export(R.rolls) or U.array()
  local blob = { snaps = snaps, elems = list_or_array(elems), types = types, sessions = list_or_array(sessions), rolls = rolls,
    options = { theme = R.opts.theme or 'none', picker = R.opts.theme_picker ~= false, toolbar = R.opts.toolbar ~= false, codex = R.opts.codex ~= false, stats = R.opts.stats ~= false, split = R.opts.split or false } }
  return '<script type="application/json" id="ll-data">' .. U.json(blob) .. '</script>'
end

return H
