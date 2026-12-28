-- Room map generated from Dungeon Crawling tags, drawn with Maplog conventions:
--   * walls are thick lines, a door is a small rectangle across a gap in the wall
--   * dashed = unconfirmed / unexplored (Maplog rule 5)
--   * a locked door is a solid rectangle; a secret door carries an "S";
--     a collapsed opening is a jagged line; a trapped room carries a triangle
--   * stairs show the way down by their narrow end; destinations are written beside them
-- State that Maplog leaves to the log (cleared, looted...) is shown only as a quiet tint.
-- A room's first plain value is its name (written in the box); later ones are features, listed
-- in a key under the map. The route the log took is drawn as arrows through the doorways, with
-- each room carrying the step numbers at which it was entered.
local U = require('ll.util')

local M = {}

local OFFS = {
  N = { 0, -1 }, S = { 0, 1 }, E = { 1, 0 }, W = { -1, 0 },
  NE = { 1, -1 }, NW = { -1, -1 }, SE = { 1, 1 }, SW = { -1, 1 },
}
local OPP = { N = 'S', S = 'N', E = 'W', W = 'E', NE = 'SW', SW = 'NE', NW = 'SE', SE = 'NW', U = 'D', D = 'U' }

local function norm_id(name)
  local s = tostring(name)
  local rest = s:match('^[Rr](%w+)$')
  if rest and rest:match('^%d') then return rest end
  return s
end

local function has(list, word)
  for _, v in ipairs(list or {}) do
    if v:lower():find(word, 1, true) then return true end
  end
  return false
end

local function cat_items(snap, name)
  for _, c in ipairs(snap.cats or {}) do
    if c.name:lower() == name then return c.items end
  end
  return nil
end

-- rooms: list of tag snapshots {name, cats, plain}  (in order of first appearance)
-- opts.explored_only: leave out rooms that are unexplored or only known as an exit target; a
-- passage towards one is drawn as a short dashed stub on the explored room.
-- opts.trail: room names in the order they were entered (T.trail).
function M.build(rooms, opts)
  opts = opts or {}
  local byid, order = {}, {}
  local function add(id, snap)
    if byid[id] then return byid[id] end
    local r = {
      id = id, label = 'R' .. id, status = {}, features = {}, exits = {}, stairs = {}, steps = {},
      level = '1', ghost = (snap == nil),
    }
    byid[id] = r
    order[#order + 1] = r
    return r
  end

  for _, snap in ipairs(rooms) do
    local r = add(norm_id(snap.name), snap)
    r.ghost = false
    r.key, r.sid = snap.key, snap.sid
    r.status = cat_items(snap, 'status') or {}
    local lv = cat_items(snap, 'level')
    if lv and lv[1] then r.level = lv[1] end
    local plain = snap.plain or {}
    r.name, r.features = plain[1], { table.unpack(plain, 2) }
    r.exits_raw = cat_items(snap, 'exits') or {}
  end

  -- parse exits (needs all rooms known first so ghosts can be added)
  for _, r in ipairs({ table.unpack(order) }) do
    for _, item in ipairs(r.exits_raw or {}) do
      local words = {}
      for w in item:gmatch('%S+') do words[#words + 1] = w end
      local dir, target, flags
      local k = 1
      if words[k] and OPP[words[k]:upper()] and #words >= 2 then dir = words[k]:upper(); k = k + 1 end
      if words[k] then
        target = norm_id(words[k])
        flags = {}
        for j = k + 1, #words do flags[#flags + 1] = words[j]:lower() end
      end
      if target then
        local tr = byid[target]
        if not tr then
          tr = add(target, nil)
          tr.level = r.level
          tr.status = { 'unexplored' }
        end
        r.exits[#r.exits + 1] = { dir = dir, to = target, flags = flags }
      end
    end
  end

  local trail = {}
  for _, name in ipairs(opts.trail or {}) do
    local r = byid[norm_id(name)]
    if r then trail[#trail + 1] = r; r.steps[#r.steps + 1] = #trail end
  end

  -- group by level
  local levels, lorder = {}, {}
  for _, r in ipairs(order) do
    if not levels[r.level] then levels[r.level] = { name = r.level, rooms = {} }; lorder[#lorder + 1] = r.level end
    local L = levels[r.level]
    L.rooms[#L.rooms + 1] = r
  end
  table.sort(lorder)

  local out = {}
  for _, lname in ipairs(lorder) do
    local L = levels[lname]
    -- undirected adjacency within the level (U/D become stairs)
    local adj = {}
    for _, r in ipairs(L.rooms) do adj[r.id] = adj[r.id] or {} end
    local edges, edge_seen = {}, {}
    for _, r in ipairs(order) do
      for _, ex in ipairs(r.exits) do
        local t = byid[ex.to]
        if ex.dir == 'U' or ex.dir == 'D' then
          if r.level == lname then
            r.stairs[#r.stairs + 1] = { dir = ex.dir, to = 'R' .. ex.to, tolevel = t.level, flags = ex.flags }
          end
        elseif r.level == lname and t.level == lname then
          local key = (r.id < ex.to) and (r.id .. '|' .. ex.to) or (ex.to .. '|' .. r.id)
          local e = edge_seen[key]
          if not e then
            e = { a = r.id, b = ex.to, dir = ex.dir, secret = has(ex.flags, 'secret') }
            edge_seen[key] = e
            edges[#edges + 1] = e
            adj[r.id][#adj[r.id] + 1] = { to = ex.to, dir = ex.dir }
            adj[ex.to][#adj[ex.to] + 1] = { to = r.id, dir = ex.dir and OPP[ex.dir] or nil }
          else
            if has(ex.flags, 'secret') then e.secret = true end
            if not e.dir and ex.dir then e.dir = OPP[ex.dir]; e.a, e.b = e.b, e.a; e.dir = ex.dir; e.a, e.b = r.id, ex.to end
          end
        end
      end
    end

    -- placement
    local pos, occ = {}, {}
    local function free(x, y) return not occ[x .. ',' .. y] end
    local function place(id, x, y) pos[id] = { x = x, y = y }; occ[x .. ',' .. y] = id end
    local function nearest_free(x, y)
      if free(x, y) then return x, y end
      for d = 1, 8 do
        for dx = -d, d do
          for dy = -d, d do
            if math.max(math.abs(dx), math.abs(dy)) == d and free(x + dx, y + dy) then return x + dx, y + dy end
          end
        end
      end
      return x, y
    end
    local maxx = -1
    for _, r in ipairs(L.rooms) do
      if not pos[r.id] then
        local sx = maxx + 2
        if maxx < 0 then sx = 0 end
        local x0, y0 = nearest_free(sx, 0)
        place(r.id, x0, y0)
        local queue, qi = { r.id }, 1
        while qi <= #queue do
          local cur = queue[qi]; qi = qi + 1
          local cp = pos[cur]
          local tries = { 'E', 'S', 'W', 'N' }
          for _, a in ipairs(adj[cur] or {}) do
            if not pos[a.to] then
              local off = a.dir and OFFS[a.dir]
              local tx, ty
              if off then tx, ty = nearest_free(cp.x + off[1], cp.y + off[2])
              else
                for _, d in ipairs(tries) do
                  local o = OFFS[d]
                  if free(cp.x + o[1], cp.y + o[2]) then tx, ty = cp.x + o[1], cp.y + o[2]; break end
                end
                if not tx then tx, ty = nearest_free(cp.x + 1, cp.y) end
              end
              place(a.to, tx, ty)
              queue[#queue + 1] = a.to
            end
          end
        end
        for _, p in pairs(pos) do if p.x > maxx then maxx = p.x end end
      end
    end

    -- hidden rooms keep their place in the layout (so the map does not jump around as rooms are
    -- explored) but are not drawn
    for _, r in ipairs(L.rooms) do
      r.hidden = opts.explored_only and (r.ghost or has(r.status, 'unexplored')) or false
    end
    -- normalise to zero (over the rooms that are drawn)
    local minx, miny, mx, my = 1e9, 1e9, -1e9, -1e9
    for _, r in ipairs(L.rooms) do
      if not r.hidden then
        local p = pos[r.id]
        minx = math.min(minx, p.x); miny = math.min(miny, p.y)
        mx = math.max(mx, p.x); my = math.max(my, p.y)
      end
    end
    if minx > mx then goto next_level end
    for _, p in pairs(pos) do p.x = p.x - minx; p.y = p.y - miny end
    do
    local lvl = { name = lname, rooms = {}, doors = {}, links = {}, stubs = {}, trail = {}, w = (mx - minx) + 1, h = (my - miny) + 1 }
    for _, r in ipairs(L.rooms) do
      local p = pos[r.id]
      r.x, r.y = p.x, p.y
      if not r.hidden then lvl.rooms[#lvl.rooms + 1] = r end
    end
    for _, e in ipairs(edges) do
      local a, b = byid[e.a], byid[e.b]
      local dx, dy = b.x - a.x, b.y - a.y
      local side
      for d, o in pairs(OFFS) do
        if #d == 1 and o[1] == dx and o[2] == dy then side = d end
      end
      local kind = 'door'
      if e.secret then kind = 'secret'
      elseif has(b.status, 'locked') or has(a.status, 'locked') then kind = 'locked'
      elseif has(b.status, 'collapsed') or has(a.status, 'collapsed') then kind = 'collapsed' end
      local unconfirmed = has(a.status, 'unexplored') or has(b.status, 'unexplored')
      if a.hidden and b.hidden then
        -- nothing to draw
      elseif a.hidden or b.hidden then
        local from = a.hidden and b or a
        local dir = side
        if not dir then
          local tx, ty = (a.hidden and a or b).x - from.x, (a.hidden and a or b).y - from.y
          if math.abs(tx) >= math.abs(ty) then dir = tx >= 0 and 'E' or 'W' else dir = ty >= 0 and 'S' or 'N' end
        elseif a.hidden then dir = OPP[side] end
        lvl.stubs[#lvl.stubs + 1] = { room = from, side = dir, kind = kind }
      elseif side then
        lvl.doors[#lvl.doors + 1] = { a = a, b = b, side = side, kind = kind, dashed = unconfirmed }
      else
        lvl.links[#lvl.links + 1] = { a = a, b = b, kind = kind, dashed = true }
      end
    end
    for k = 2, #trail do
      local a, b = trail[k - 1], trail[k]
      if a.level == lname and b.level == lname and not a.hidden and not b.hidden then lvl.trail[#lvl.trail + 1] = { a = a, b = b } end
    end
    out[#out + 1] = lvl
    end
    ::next_level::
  end
  -- a move between levels lights up the stairs it took, at both ends
  for k = 2, #trail do
    local a, b = trail[k - 1], trail[k]
    for _, p in ipairs({ { a, b }, { b, a } }) do
      for _, st in ipairs(p[1].stairs) do if st.to == p[2].label then st.taken = true end end
    end
  end
  return out
end

-- ---------------------------------------------------------------------------
-- SVG
-- ---------------------------------------------------------------------------
local CELL, ROOM, PAD = 112, 72, 18

local function room_xy(r) return PAD + r.x * CELL + (CELL - ROOM) / 2, PAD + r.y * CELL + (CELL - ROOM) / 2 end

local function wrap(text, n, maxlines)
  local lines, cur = {}, ''
  for w in text:gmatch('%S+') do
    if #cur + #w + 1 > n and cur ~= '' then
      lines[#lines + 1] = cur; cur = w
    else
      cur = (cur == '') and w or (cur .. ' ' .. w)
    end
  end
  if cur ~= '' then lines[#lines + 1] = cur end
  if #lines > maxlines then
    lines = { table.unpack(lines, 1, maxlines) }
    lines[maxlines] = lines[maxlines]:sub(1, math.max(1, n - 1)) .. '…'
  end
  return lines
end

function M.svg(level, opts)
  opts = opts or {}
  local W = PAD * 2 + level.w * CELL
  local H = PAD * 2 + level.h * CELL + 6
  local o = {}
  local function add(s) o[#o + 1] = s end
  add(string.format('<svg class="ll-map" viewBox="0 0 %d %d" width="%d" role="img" aria-label="Map of level %s" xmlns="http://www.w3.org/2000/svg">', W, H, W, U.esc(level.name)))
  -- corridors first
  for _, d in ipairs(level.doors) do
    local ax, ay = room_xy(d.a)
    local bx, by = room_xy(d.b)
    local cx1, cy1, cx2, cy2
    if d.side == 'E' then cx1, cy1, cx2, cy2 = ax + ROOM, ay + ROOM / 2, bx, by + ROOM / 2
    elseif d.side == 'W' then cx1, cy1, cx2, cy2 = ax, ay + ROOM / 2, bx + ROOM, by + ROOM / 2
    elseif d.side == 'S' then cx1, cy1, cx2, cy2 = ax + ROOM / 2, ay + ROOM, bx + ROOM / 2, by
    else cx1, cy1, cx2, cy2 = ax + ROOM / 2, ay, bx + ROOM / 2, by + ROOM end
    local dash = d.dashed and ' stroke-dasharray="5 4"' or ''
    local horiz = (d.side == 'E' or d.side == 'W')
    local off = 7
    if horiz then
      add(string.format('<path class="ll-map-wall"%s d="M%g %g H%g M%g %g H%g"/>', dash, cx1, cy1 - off, cx2, cx1, cy1 + off, cx2))
    else
      add(string.format('<path class="ll-map-wall"%s d="M%g %g V%g M%g %g V%g"/>', dash, cx1 - off, cy1, cy2, cx1 + off, cy1, cy2))
    end
  end
  -- exits towards rooms not explored yet: a short dashed passage leaving the wall
  for _, st in ipairs(level.stubs or {}) do
    local x, y = room_xy(st.room)
    local len, off = 16, 7
    local d
    if st.side == 'E' then d = string.format('M%g %g h%d M%g %g h%d', x + ROOM, y + ROOM / 2 - off, len, x + ROOM, y + ROOM / 2 + off, len)
    elseif st.side == 'W' then d = string.format('M%g %g h%d M%g %g h%d', x, y + ROOM / 2 - off, -len, x, y + ROOM / 2 + off, -len)
    elseif st.side == 'S' then d = string.format('M%g %g v%d M%g %g v%d', x + ROOM / 2 - off, y + ROOM, len, x + ROOM / 2 + off, y + ROOM, len)
    else d = string.format('M%g %g v%d M%g %g v%d', x + ROOM / 2 - off, y, -len, x + ROOM / 2 + off, y, -len) end
    add(string.format('<path class="ll-map-wall ll-map-stub" stroke-dasharray="4 3" d="%s"/>', d))
  end
  for _, l in ipairs(level.links) do
    local ax, ay = room_xy(l.a); local bx, by = room_xy(l.b)
    add(string.format('<path class="ll-map-link" d="M%g %gL%g %g"/>', ax + ROOM / 2, ay + ROOM / 2, bx + ROOM / 2, by + ROOM / 2))
  end
  -- rooms
  for _, r in ipairs(level.rooms) do
    local x, y = room_xy(r)
    local dashed = r.ghost or has(r.status, 'unexplored')
    local cls = 'll-map-room'
    if dashed then cls = cls .. ' is-dashed' end
    if has(r.status, 'active') then cls = cls .. ' is-active' end
    if has(r.status, 'cleared') then cls = cls .. ' is-cleared' end
    if has(r.status, 'collapsed') then cls = cls .. ' is-collapsed' end
    local tip = r.label .. (r.name and (' · ' .. r.name) or '') .. (#r.features > 0 and (' · ' .. table.concat(r.features, ', ')) or '')
    -- a drawn room is a handle on its tag: the reader script opens the same popover as a chip
    local data = ''
    if r.key and not r.ghost then
      data = string.format(' data-key="%s"%s tabindex="0" role="button" aria-label="%s"', U.esc(r.key),
        r.sid and string.format(' data-snap="%d"', r.sid) or '', U.esc(tip))
    end
    add(string.format('<g class="%s"%s><title>%s</title><rect x="%g" y="%g" width="%d" height="%d" rx="2"/>', cls, data, U.esc(tip), x, y, ROOM, ROOM))
    local top = #r.stairs > 0 and 22 or 28   -- with stairs, lift the text clear of the stair symbol
    add(string.format('<text class="ll-map-id" x="%g" y="%g" text-anchor="middle">%s</text>', x + ROOM / 2, y + top, U.esc(r.label)))
    if #r.steps > 0 then
      add(string.format('<text class="ll-map-step" x="%g" y="%g" text-anchor="end">%s</text>', x + ROOM - 5, y + 12, table.concat(r.steps, '·')))
    end
    if r.name then
      for i, ln in ipairs(wrap(r.name, 13, #r.stairs > 0 and 2 or 3)) do
        add(string.format('<text class="ll-map-desc" x="%g" y="%g" text-anchor="middle">%s</text>', x + ROOM / 2, y + top + 14 + (i - 1) * 11, U.esc(ln)))
      end
    end
    if has(r.status, 'trapped') then
      add(string.format('<path class="ll-map-trap" d="M%g %g l6 -10 l6 10 z"/>', x + 6, y + 16))
    end
    -- stairs: narrow end points down (Maplog rule 3)
    for i, st in ipairs(r.stairs) do
      local sx = x + ROOM - 8 - (i - 1) * 24
      local sy = y + ROOM - 12
      local taken = st.taken and ' is-taken' or ''
      if st.dir == 'D' then
        add(string.format('<path class="ll-map-stairs%s" d="M%g %g h14 l-3 9 h-8 z M%g %g v5 M%g %g v5"/>', taken, sx - 14, sy - 10, sx - 10, sy - 8, sx - 4, sy - 8))
      else
        add(string.format('<path class="ll-map-stairs%s" d="M%g %g h8 l3 -9 h-14 z"/>', taken, sx - 11, sy))
      end
      add(string.format('<text class="ll-map-dest%s" x="%g" y="%g" text-anchor="end">%s</text>', taken, sx + 4, sy + 10, U.esc((st.tolevel and st.tolevel ~= level.name) and ('L' .. st.tolevel .. ', ' .. st.to:gsub('^R', '')) or st.to)))
    end
    add('</g>')
  end
  -- openings drawn on top of walls
  for _, st in ipairs(level.stubs or {}) do
    local x, y = room_xy(st.room)
    local horiz = (st.side == 'N' or st.side == 'S')
    local px, py
    if st.side == 'E' then px, py = x + ROOM, y + ROOM / 2
    elseif st.side == 'W' then px, py = x, y + ROOM / 2
    elseif st.side == 'S' then px, py = x + ROOM / 2, y + ROOM
    else px, py = x + ROOM / 2, y end
    local w, h = 16, 8
    if not horiz then w, h = 8, 16 end
    local cls = 'll-map-door is-dashed' .. (st.kind == 'locked' and ' is-locked' or '')
    add(string.format('<rect class="%s" x="%g" y="%g" width="%d" height="%d"/>', cls, px - w / 2, py - h / 2, w, h))
    if st.kind == 'secret' then
      add(string.format('<text class="ll-map-s" x="%g" y="%g" text-anchor="middle">S</text>', px, horiz and (py - 8) or (py - 12)))
    end
  end
  for _, d in ipairs(level.doors) do
    local ax, ay = room_xy(d.a)
    local bx, by = room_xy(d.b)
    local function opening(px, py, horiz)
      -- px,py = centre of the opening on a wall; horiz = the wall runs horizontally
      local w, h = 16, 8
      if not horiz then w, h = 8, 16 end
      local cls = 'll-map-door' .. (d.dashed and ' is-dashed' or '')
      if d.kind == 'locked' then cls = cls .. ' is-locked' end
      if d.kind == 'collapsed' then
        local j = horiz and string.format('M%g %g l4 -4 l4 4 l4 -4 l4 4', px - 9, py) or string.format('M%g %g l-4 4 l4 4 l-4 4 l4 4', px, py - 9)
        add(string.format('<path class="ll-map-collapsed" d="%s"/>', j))
      else
        add(string.format('<rect class="%s" x="%g" y="%g" width="%d" height="%d"/>', cls, px - w / 2, py - h / 2, w, h))
      end
      if d.kind == 'secret' then
        add(string.format('<text class="ll-map-s" x="%g" y="%g" text-anchor="middle">S</text>', px, horiz and (py - 8) or (py - 12)))
      end
    end
    if d.side == 'E' then
      opening(ax + ROOM, ay + ROOM / 2, false); opening(bx, by + ROOM / 2, false)
    elseif d.side == 'W' then
      opening(ax, ay + ROOM / 2, false); opening(bx + ROOM, by + ROOM / 2, false)
    elseif d.side == 'S' then
      opening(ax + ROOM / 2, ay + ROOM, true); opening(bx + ROOM / 2, by, true)
    else
      opening(ax + ROOM / 2, ay, true); opening(bx + ROOM / 2, by + ROOM, true)
    end
  end
  -- the route: an arrow across each passage taken, kept to the right of the direction of travel
  -- so that going and coming back stay apart
  for _, t in ipairs(level.trail) do
    local ax, ay = room_xy(t.a); local bx, by = room_xy(t.b)
    local dx, dy = bx - ax, by - ay
    local f, len = (ROOM / 2) / math.max(math.abs(dx), math.abs(dy)), math.sqrt(dx * dx + dy * dy)
    local ux, uy = dx / len, dy / len
    local sx, sy = ax + ROOM / 2 + dx * f + ux * 6 - uy * 3, ay + ROOM / 2 + dy * f + uy * 6 + ux * 3   -- clear of the doors
    local ex, ey = bx + ROOM / 2 - dx * f - ux * 6 - uy * 3, by + ROOM / 2 - dy * f - uy * 6 + ux * 3
    add(string.format('<path class="ll-map-trail" d="M%.1f %.1fL%.1f %.1f"/><path class="ll-map-arrow" d="M%.1f %.1fl%.1f %.1fl%.1f %.1fz"/>',
      sx, sy, ex - ux * 5, ey - uy * 5, ex, ey, -ux * 6 - uy * 3.5, -uy * 6 + ux * 3.5, uy * 7, -ux * 7))
  end
  add(string.format('<text class="ll-map-level" x="%d" y="%d">L%s</text>', 6, 14, U.esc(level.name)))
  add('</svg>')
  return table.concat(o)
end

-- Rooms drawn on the maps that have features: { {label, name, features}, ... }
function M.key(levels)
  local out = {}
  for _, lv in ipairs(levels) do
    for _, r in ipairs(lv.rooms) do
      if #r.features > 0 then out[#out + 1] = { label = r.label, name = r.name, features = r.features } end
    end
  end
  return out
end

-- Standalone SVG for Typst: the CSS classes are resolved to fixed colours (resvg understands <style>).
function M.svg_static(level, pal)
  local svg = M.svg(level)
  local W = tonumber(svg:match('viewBox="0 0 (%d+) '))
  local ink, paper, accent = '#' .. pal.ink, '#' .. pal.paper, '#' .. pal.accent
  local css = table.concat({
    '.ll-map{font-family:Helvetica,Arial,"Liberation Sans","DejaVu Sans",sans-serif}',
    '.ll-map-room rect{fill:' .. paper .. ';stroke:' .. ink .. ';stroke-width:3.2}',
    '.ll-map-room.is-dashed rect{stroke-dasharray:7 5;stroke-width:2.4;stroke-opacity:.7}',
    '.ll-map-room.is-active rect{fill:' .. accent .. ';fill-opacity:.16;stroke:' .. accent .. '}',
    '.ll-map-room.is-cleared rect{fill:' .. ink .. ';fill-opacity:.07}',
    '.ll-map-wall{stroke:' .. ink .. ';stroke-width:3;fill:none}',
    '.ll-map-link{stroke:' .. ink .. ';stroke-width:1.4;stroke-dasharray:2 6;fill:none;opacity:.6}',
    '.ll-map-id{font-weight:800;font-size:15px;fill:' .. ink .. '}',
    '.ll-map-desc{font-size:8.6px;fill:' .. ink .. ';opacity:.7}',
    '.ll-map-door{fill:' .. paper .. ';stroke:' .. ink .. ';stroke-width:1.8}',
    '.ll-map-door.is-locked{fill:' .. ink .. '}',
    '.ll-map-door.is-dashed{stroke-dasharray:3 2}',
    '.ll-map-collapsed{stroke:' .. ink .. ';stroke-width:1.8;fill:none}',
    '.ll-map-s{font-size:10px;font-weight:800;fill:' .. ink .. ';stroke:' .. paper .. ';stroke-width:3.5;paint-order:stroke}',
    '.ll-map-trap{fill:' .. ink .. ';opacity:.85}',
    '.ll-map-stairs{fill:none;stroke:' .. ink .. ';stroke-width:1.3}',
    '.ll-map-stairs.is-taken{stroke:' .. accent .. ';stroke-width:1.8}',
    '.ll-map-dest.is-taken{fill:' .. accent .. ';opacity:1;font-weight:800}',
    '.ll-map-dest{font-size:7.5px;fill:' .. ink .. ';opacity:.75}',
    '.ll-map-step{font-size:9px;font-weight:800;fill:' .. accent .. '}',
    '.ll-map-trail{stroke:' .. accent .. ';stroke-width:1.6;fill:none}',
    '.ll-map-arrow{fill:' .. accent .. '}',
    '.ll-map-level{font-size:11px;font-weight:800;fill:' .. ink .. ';opacity:.5}',
  })
  svg = svg:gsub('(<svg[^>]*>)', '%1<style>' .. css:gsub('%%', '%%%%') .. '</style>', 1)
  return svg, W or 400
end

return M
