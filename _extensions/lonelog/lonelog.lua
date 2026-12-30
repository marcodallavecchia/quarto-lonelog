-- Lonelog for Quarto
-- Renders Lonelog solo-RPG notation (core + all add-ons) as rich HTML and Typst (PDF).
-- https://lonelog.org  ·  extension licence: MIT
local U = require('ll.util')
local T = require('ll.tags')
local P = require('ll.parse')
local H = require('ll.html')
local Lx = require('ll.typst')
local Stats = require('ll.stats')

local VERSION = '0.1.0'
local stringify = pandoc.utils.stringify

-- ---------------------------------------------------------------------------
-- Options
-- ---------------------------------------------------------------------------
local function meta_bool(v, default)
  if v == nil then return default end
  if type(v) == 'boolean' then return v end
  local s = stringify(v):lower()
  if s == 'false' or s == 'no' or s == 'off' or s == '0' then return false end
  if s == 'true' or s == 'yes' or s == 'on' or s == '1' then return true end
  return default
end

local BOOL_OPTS = { auto = 'auto', cover = 'cover', toolbar = 'toolbar', codex = 'codex', index = 'index', map = 'map',
  ['auto-roster'] = 'auto_roster', ['theme-picker'] = 'theme_picker', ['session-summary'] = 'session_summary', checks = 'checks', stats = 'stats' }
local STR_OPTS = { theme = 'theme', ['sans-font'] = 'sans_font', ['mono-font'] = 'mono_font', ['index-types'] = 'index_types', ['index-title'] = 'index_title',
  ['stats-edge-words'] = 'edge_words' }

local function read_opts(meta)
  local m = meta.lonelog
  local o = { auto = true, cover = true, toolbar = true, codex = true, index = false, map = true,
    auto_roster = true, theme = 'none', theme_picker = true, index_title = 'Campaign index', session_summary = true, checks = true, stats = true }
  if type(m) == 'table' and (m.t == 'MetaMap' or not m.t) then
    for k, f in pairs(BOOL_OPTS) do o[f] = meta_bool(m[k], o[f]) end
    for k, f in pairs(STR_OPTS) do if m[k] then o[f] = stringify(m[k]) end end
    o.theme = o.theme:lower()
    -- false | true (sessions) | scenes (sessions and scenes)
    local split = m['split-sessions']
    o.split = split ~= nil and stringify(split):lower() == 'scenes' and 'scenes' or meta_bool(split, false)
  elseif m ~= nil and meta_bool(m, true) == false then
    o.auto = false
  end
  return o
end

local function font_resources()
  local list = {}
  local fh = io.open(PANDOC_SCRIPT_FILE:gsub('[^/\\]*$', '') .. 'fonts/FILES.txt', 'r')
  if not fh then return list end
  for name in fh:read('*a'):gmatch('[^\r\n]+') do
    list[#list + 1] = { name = 'fonts/' .. name .. '.woff2', path = 'fonts/' .. name .. '.woff2' }
  end
  fh:close()
  return list
end

local function detect_format()
  if quarto.doc.is_format('typst') then return 'typst' end
  if quarto.doc.is_format('latex') or quarto.doc.is_format('pdf') then
    quarto.log.warning('lonelog: LaTeX/PDF output is no longer supported; use `format: typst` for PDF.')
    return 'other'
  end
  return quarto.doc.is_format('html') and 'html' or 'other'
end

-- ---------------------------------------------------------------------------
-- State shared across the traversal
-- ---------------------------------------------------------------------------
local opts, fmt, store, pctx, R
local drawn = false        -- html or typst: the formats this filter draws
local placeholders = {}
local ses_start            -- snapshot id where the current session began (nil: not in a session)
local stat_slots = {}      -- .lonelog-stats placeholders, filled once every roll is known

local function raw(s) return pandoc.RawBlock(fmt, s) end
local function emit(s) return (drawn and s and s ~= '') and raw(s) or nil end
local function render_items(items) return fmt == 'html' and H.render_items(items, R) or Lx.render_items(items, R) end
local function map_block(all)
  if not drawn then return nil end
  return emit(fmt == 'html' and H.map_html(R, { all = all }) or Lx.map_typst(R, { all = all }))
end

local function flush_open(out)
  local items = P.finish(pctx)
  if #items > 0 and drawn then out[#out + 1] = emit(render_items(items)) end
end

-- End of a session: what changed in it (threads, clocks, stats, items, rooms ...).
local function close_session(out)
  if ses_start and drawn and opts.session_summary then
    local ch = T.changes(store, ses_start, #store.snaps)
    if #ch > 0 then out[#out + 1] = raw(fmt == 'html' and H.summary_html(ch, R) or Lx.summary(ch, R)) end
  end
  ses_start = nil
end

-- Which code blocks are Lonelog?
local function is_lonelog_block(cb)
  local forced, skip, textish = false, false, (#cb.classes == 0)
  for _, c in ipairs(cb.classes) do
    if c == 'lonelog' or c == 'log' or c == 'lonelog-block' then forced = true end
    if c == 'nolonelog' or c == 'no-lonelog' then skip = true end
    if c == 'text' or c == 'txt' or c == 'plain' then textish = true end
  end
  if skip then return false end
  return forced or (opts.auto and textish and P.looks_like_lonelog(cb.text))
end

-- ---------------------------------------------------------------------------
-- Headings: ## Session, ### S1 *context* [tags]
-- ---------------------------------------------------------------------------
local function handle_header(h, out)
  local text = stringify(h)
  if h.level <= 2 then flush_open(out); close_session(out) end
  if h.level == 1 then
    pctx.where.session, pctx.where.scene = nil, nil
  elseif h.level == 2 then
    pctx.where.session, pctx.where.scene = text, nil
    R.sessions = R.sessions or {}
    R.sessions[#R.sessions + 1] = text
    local interlude = text:match('^Interlude') or text:match('^End of Session')
    h.classes:insert(interlude and 'll-interlude' or 'll-session')
    if not interlude then ses_start = #store.snaps end
  else
    local sc, rest = P.parse_scene_id(text)
    if not sc then pctx.where.scene = text; out[#out + 1] = h; return end
    -- rebuild the "S# *context* [tags]" line the parser understands
    local inls, emph_i = h.content, nil
    for i, el in ipairs(inls) do if el.t == 'Emph' then emph_i = i; break end end
    local line = sc.id .. ' ' .. rest
    if emph_i then
      -- tags may come before the context too: "S1 [L:Docks] *context*"
      local head = U.trim(stringify(pandoc.Inlines({ table.unpack(inls, 1, emph_i - 1) })))
      head = U.trim(head:sub(1, #sc.id) == sc.id and head:sub(#sc.id + 1) or head)
      local tail = U.trim(stringify(pandoc.Inlines({ table.unpack(inls, emph_i + 1) })))
      line = sc.id .. (head ~= '' and (' ' .. head) or '') .. ' *' .. stringify(inls[emph_i].content) .. '*' .. (tail ~= '' and (' ' .. tail) or '')
    end
    local items = P.parse_block(pctx, line)
    local scene
    for _, it in ipairs(items) do if it.t == 'scene' then scene = it.scene end end
    local new = pandoc.List({ pandoc.Span({ pandoc.Str(sc.id) }, pandoc.Attr('', { 'll-sid' }, { { 'data-kind', sc.kind } })) })
    local cinl = emph_i and inls[emph_i].content or (scene and scene.ctx and { pandoc.Str(scene.ctx) })
    if cinl and #cinl > 0 then new:extend({ pandoc.Space(), pandoc.Span(cinl, pandoc.Attr('', { 'll-sctx' })) }) end
    h.content = new
    h.classes:extend({ 'll-scene', 'll-sc-' .. sc.kind })
    out[#out + 1] = h
    if not drawn then return end
    -- extras: POV, tags, notes, opened blocks, compact notation after the context
    local extras = {}
    for _, it in ipairs(items) do
      if it.t == 'scene' then
        extras[#extras + 1] = fmt == 'html' and H.scene_extras_html(it.scene, R) or Lx.scene_extras(it.scene, R)
      elseif it.t == 'open' or it.t == 'beat' or it.t == 'tags' or it.t == 'prose' then
        extras[#extras + 1] = render_items({ it })
      end
    end
    out[#out + 1] = emit(table.concat(extras))
    return
  end
  out[#out + 1] = h
end

-- Session meta line:  *Date: 2025-09-03 | Duration: 1h30 | Scenes: S1-S2*
local function parse_session_meta(block)
  if block.t ~= 'Para' or #block.content ~= 1 or block.content[1].t ~= 'Emph' then return nil end
  local s = stringify(block.content[1])
  if not (s:match('^Date:') or s:match('^Duration:') or s:match('^Scenes:') or s:match('^Session:')) then return nil end
  local list = {}
  for _, piece in ipairs(U.split_top(s, '|')) do
    local k, v = U.trim(piece):match('^(%a[%w ]*):%s*(.*)$')
    if k and U.trim(v) ~= '' then list[#list + 1] = { k, U.trim(v) } end
  end
  return #list > 0 and list or nil
end

local CALLOUTS = { Recap = 1, Goals = 1, Hook = 1, Mood = 1, Notes = 1, Setting = 1 }
local function callout_kind(block)
  local first = block.content[1]
  if block.t ~= 'Para' or not first or first.t ~= 'Strong' then return nil end
  local s = stringify(first):gsub(':$', '')
  return CALLOUTS[s] and s:lower() or nil
end

-- ---------------------------------------------------------------------------
-- Tags written in running prose:  "... [N:Jonah|friendly] ..."
-- ---------------------------------------------------------------------------
local TAG_START = '^%[#?[%a][%w_]*:'
local function process_inlines(inls)
  local has = false
  for _, el in ipairs(inls) do if el.t == 'Str' and el.text:match(TAG_START) then has = true; break end end
  if not has then return nil end
  local out, i, n, changed = pandoc.List(), 1, #inls, false
  while i <= n do
    local el, used = inls[i], false
    if el.t == 'Str' and el.text:match(TAG_START) then
      -- gather Str / Space pieces until the brackets balance
      local buf, j, depth = {}, i, 0
      while j <= n do
        local e2 = inls[j]
        local piece = e2.t == 'Str' and e2.text or ((e2.t == 'Space' or e2.t == 'SoftBreak') and ' ')
        if not piece then break end
        buf[#buf + 1] = piece
        for ch in piece:gmatch('[%[%]]') do depth = depth + (ch == '[' and 1 or -1) end
        if depth <= 0 then break end
        j = j + 1
      end
      if depth <= 0 then
        -- trailing punctuation after "]" (e.g. "].") stays text
        local tagtext, trail = table.concat(buf):gsub('’', "'"):gsub('‘', "'"):match('^(%b[])(.*)$')
        local seg = tagtext and T.is_tag(tagtext) and P.make_tag_seg(pctx, tagtext)
        if type(seg) == 'table' then
          out:insert(pandoc.RawInline(fmt, fmt == 'html' and H.chip(seg, R) or Lx.chip(seg, R)))
          if trail ~= '' then out:insert(pandoc.Str(trail)) end
          changed, used, i = true, true, j + 1
        end
      end
    end
    if not used then out:insert(el); i = i + 1 end
  end
  return changed and out or nil
end

-- Index for formats this filter does not draw (docx, gfm, ...): a plain bullet list.
local function index_fallback(types)
  local items = {}
  for _, e in ipairs(store:sorted(types)) do
    local snap = store:current(e.type, e.name) or {}
    local bits = {}
    for _, p in ipairs(snap.plain or {}) do bits[#bits + 1] = p end
    for _, st in ipairs(snap.stats or {}) do bits[#bits + 1] = T.stat_text(st) end
    if snap.counter then bits[#bits + 1] = tostring(snap.counter.v) .. (snap.counter.max and ('/' .. snap.counter.max) or '') end
    items[#items + 1] = { pandoc.Plain({ pandoc.Strong({ pandoc.Str(e.name) }), pandoc.Str(' (' .. T.type_info(e.type).label .. ')' .. (#bits > 0 and (' — ' .. table.concat(bits, ', ')) or '')) }) }
  end
  return pandoc.BulletList(items)
end

local function type_set(s)
  if not s or s == '' then return nil end
  local set = {}
  for t in s:gmatch('[^,%s]+') do set[t] = true end
  return set
end

-- ---------------------------------------------------------------------------
-- Block traversal (document order)
-- ---------------------------------------------------------------------------
local process_blocks

local function process_block(b, out)
  local t = b.t
  if t == 'CodeBlock' and is_lonelog_block(b) then
    local items = P.parse_block(pctx, b.text)
    out[#out + 1] = drawn and raw(render_items(items)) or b
  elseif t == 'Header' then
    handle_header(b, out)
  elseif t == 'Div' and b.classes:includes('lonelog-index') then
    placeholders[#placeholders + 1] = { list = out, idx = #out + 1, types = b.attributes.types }
    out[#out + 1] = pandoc.Null()
  elseif t == 'Div' and b.classes:includes('lonelog-stats') then
    stat_slots[#stat_slots + 1] = { list = out, idx = #out + 1 }
    out[#out + 1] = pandoc.Null()
  elseif t == 'Div' and b.classes:includes('lonelog-map') then
    -- drawn now, so the map shows the dungeon as it stands at this point of the story:
    -- explored rooms only, unless the placeholder says all="true"
    out[#out + 1] = map_block(meta_bool(b.attributes.all, false))
  elseif t == 'Div' or t == 'BlockQuote' then
    b.content = process_blocks(b.content)
    out[#out + 1] = b
  elseif (t == 'Para' or t == 'Plain') and drawn then
    local ck = callout_kind(b)
    b.content = process_inlines(b.content) or b.content
    if not ck then out[#out + 1] = b
    elseif fmt == 'html' then out[#out + 1] = pandoc.Div({ b }, pandoc.Attr('', { 'll-callout', 'll-' .. ck }))
    else out:extend({ raw('#llcallout['), b, raw(']') }) end
  else
    out[#out + 1] = b
  end
end

process_blocks = function(blocks)
  local out = pandoc.List()
  for _, b in ipairs(blocks) do
    -- session meta strip directly after a session heading
    local prev = out[#out]
    local sm = prev and prev.t == 'Header' and prev.classes:includes('ll-session') and parse_session_meta(b)
    if sm then
      for _, kv in ipairs(sm) do if kv[1] == 'Date' then pctx.dates[#pctx.dates + 1] = kv[2] end end
    end
    if sm and drawn then out:insert(raw(fmt == 'html' and H.session_meta_html(sm) or Lx.session_meta(sm)))
    else process_block(b, out) end
  end
  return out
end

-- campaign cover (YAML front matter). An unquoted "- [PC:Felix]" is a YAML flow sequence, so pandoc
-- hands us a nested list: put the brackets back so the tag is recognised.
local function meta_text(v)
  if pandoc.utils.type(v) ~= 'List' then return stringify(v) end
  local parts = {}
  for _, item in ipairs(v) do
    if pandoc.utils.type(item) == 'List' then
      local inner = {}
      for _, x in ipairs(item) do inner[#inner + 1] = stringify(x) end
      parts[#parts + 1] = '[' .. table.concat(inner, ', ') .. ']'
    else
      parts[#parts + 1] = stringify(item)
    end
  end
  return table.concat(parts, ', ')
end

-- Theme fonts are only requested when a font-paths entry really contains them; otherwise Typst
-- would print an "unknown font family" warning for every use.
local function has_theme_fonts(meta)
  local fp = meta['font-paths']
  if fp == nil then return false end
  for _, p in ipairs(pandoc.utils.type(fp) == 'List' and fp or { fp }) do
    local fh = io.open((stringify(p):gsub('/+$', '')) .. '/Cinzel_400Regular.ttf', 'rb')
    if fh then fh:close(); return true end
  end
  return false
end

-- ---------------------------------------------------------------------------
-- The filter
-- ---------------------------------------------------------------------------
function Pandoc(doc)
  opts = read_opts(doc.meta)
  fmt = detect_format()
  drawn = fmt == 'html' or fmt == 'typst'
  store = T.new_store()
  pctx = P.new_ctx(store, { auto_roster = opts.auto_roster })
  R = H.new_R(store, opts)
  R.rolls = pctx.rolls
  Stats.set_edge_words(opts.edge_words)
  opts.fonts = has_theme_fonts(doc.meta)
  if fmt == 'typst' and not opts.fonts and Lx.THEMES[opts.theme] then
    quarto.log.warning('lonelog: theme fonts not found for the PDF. Set `font-paths` under `format: typst` to the folder `_extensions/lonelog/fonts`, relative to this document (for example `../_extensions/lonelog/fonts` if the document is in a subfolder). Using built-in fonts instead.')
  end

  local blocks = process_blocks(doc.blocks)
  local tail = pandoc.List()
  flush_open(tail)
  close_session(tail)

  -- start_date / last_update from the sessions' Date lines, when the front matter leaves them
  -- empty (or "auto"); a written last_update older than the latest session is moved forward
  local dates, auto = pctx.dates, {}
  if #dates > 0 then
    local function iso(d) return d and d:match('^%d%d%d%d%-%d%d%-%d%d$') end
    local function given(k) local v = doc.meta[k]; v = v ~= nil and meta_text(v) or ''; return v ~= '' and v:lower() ~= 'auto' and v or nil end
    local latest = dates[#dates]
    for _, d in ipairs(dates) do if iso(d) and iso(latest) and d > latest then latest = d end end
    auto.start_date = not given('start_date') and dates[1] or nil
    local lu = given('last_update')
    if not lu or (iso(lu) and iso(latest) and latest > lu) then auto.last_update = latest end
  end

  local cover_fields = {}
  for _, kv in ipairs(H.COVER_KEYS) do
    local v = doc.meta[kv[1]]
    local s = auto[kv[1]] or (v ~= nil and meta_text(v) or '')
    if s:lower() ~= 'auto' and s ~= '' then cover_fields[#cover_fields + 1] = { key = kv[1], label = kv[2], text = s } end
  end

  -- appended index, unless the document already placed one with a .lonelog-index div
  if opts.index and #placeholders == 0 and drawn then
    tail:insert(pandoc.Header(2, { pandoc.Str(opts.index_title) }, pandoc.Attr('campaign-index', { 'unnumbered' })))
    placeholders[1] = { list = tail, idx = #tail + 1, types = opts.index_types }
    tail:insert(pandoc.Null())
    -- the campaign index shows every room, explored or not
    if opts.map and #store:sorted({ R = true }) > 0 then tail:insert(map_block(true)) end
    -- in the PDF, a static summary of the dice and tables (HTML has the Stats drawer)
    if fmt == 'typst' and opts.stats and #pctx.rolls > 0 then
      tail:insert(pandoc.Header(3, { pandoc.Str('Dice and tables') }, pandoc.Attr('', { 'unnumbered' })))
      stat_slots[#stat_slots + 1] = { list = tail, idx = #tail + 1 }
      tail:insert(pandoc.Null())
    end
  end
  if #stat_slots > 0 and drawn then
    local secs = Stats.sections(Stats.summary(pctx.rolls))
    for _, sl in ipairs(stat_slots) do sl.list[sl.idx] = raw(fmt == 'html' and H.stats_html(secs) or Lx.stats_typst(secs)) end
  end

  -- fill index placeholders now that the whole document has been folded
  for _, ph in ipairs(placeholders) do
    local types = type_set(ph.types)
    ph.list[ph.idx] = fmt == 'html' and raw(H.index_html(R, types)) or fmt == 'typst' and raw(Lx.index_typst(R, types)) or index_fallback(types)
  end
  blocks:extend(tail)

  if drawn and opts.cover and #cover_fields > 0 then
    blocks:insert(1, raw(fmt == 'html' and H.cover_html(cover_fields, R) or Lx.cover_typst(cover_fields, R)))
  end

  -- assets
  if fmt == 'html' then
    quarto.doc.add_html_dependency({
      name = 'lonelog', version = VERSION,
      stylesheets = { 'lonelog-fonts.css', 'lonelog.css', 'lonelog-themes.css' },
      resources = font_resources(),
      scripts = { { path = 'lonelog.js', afterBody = true } },
    })
    quarto.doc.include_text('in-header', '<script>(function(){var t="' .. opts.theme:gsub('[^%w%-]', '') .. '";try{var s=localStorage.getItem("ll:theme");if(s)t=s;}catch(e){}if(t&&t!=="none")document.documentElement.setAttribute("data-ll-theme",t);})();</script>')
    quarto.doc.include_text('before-body', H.sprite())
    quarto.doc.include_text('after-body', H.data_script(R))
  elseif fmt == 'typst' then
    quarto.doc.include_text('in-header', Lx.preamble(opts.theme, opts))
    quarto.doc.include_file('in-header', 'lonelog.typ')
    local bp = Lx.body_preamble()
    if bp ~= '' then quarto.doc.include_text('before-body', bp) end
  end

  -- log checks, once each, in log order
  if opts.checks then
    store:check_refs()
    Stats.check_names(pctx)
    local said = {}
    for _, is in ipairs(store.issues) do
      local where = T.where_text(is.where)
      local line = 'lonelog: ' .. (where ~= '' and (where .. ': ') or '') .. is.msg
      if not said[line] then said[line] = true; quarto.log.warning(line) end
    end
  end

  doc.blocks = blocks
  -- `notes:` is a Lonelog campaign field (shown on the cover); Quarto's Typst template would
  -- otherwise print it a second time as endnotes
  if fmt == 'typst' and #cover_fields > 0 then doc.meta.notes = nil end
  return doc
end
