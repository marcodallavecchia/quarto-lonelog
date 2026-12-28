-- Small shared helpers (no pandoc dependency, so the parser stays testable).
local U = {}

function U.trim(s) return (s:gsub('^%s+', ''):gsub('%s+$', '')) end
function U.cap(s) return (s:gsub('^%l', string.upper)) end
function U.copy(t) local c = {} for k, v in pairs(t) do c[k] = v end return c end

function U.split_lines(text)
  local out = {}
  for line in (text:gsub('\r\n?', '\n') .. '\n'):gmatch('(.-)\n') do out[#out + 1] = line end
  if out[#out] == '' then out[#out] = nil end
  return out
end

-- Split on a single-character separator, ignoring separators inside [] ().
function U.split_top(s, sep)
  local parts, depth, start = {}, 0, 1
  for i = 1, #s do
    local c = s:sub(i, i)
    if c == '[' or c == '(' then depth = depth + 1
    elseif c == ']' or c == ')' then depth = math.max(0, depth - 1)
    elseif c == sep and depth == 0 then parts[#parts + 1] = s:sub(start, i - 1); start = i + 1 end
  end
  parts[#parts + 1] = s:sub(start)
  return parts
end

local HTML_ESC = { ['&'] = '&amp;', ['<'] = '&lt;', ['>'] = '&gt;', ['"'] = '&quot;', ["'"] = '&#39;' }
function U.esc(s) return (tostring(s or ''):gsub('[&<>"\']', HTML_ESC)) end

-- Deterministic JSON encoder for the in-page data blob. U.array() marks an empty table as [].
function U.array() return { __array = true } end
local function is_array(t)
  if t.__array then return true end
  local n = 0
  for k in pairs(t) do if type(k) ~= 'number' then return false end n = n + 1 end
  return n == #t and n > 0
end
local JSON_ESC = { ['"'] = '\\"', ['\\'] = '\\\\', ['\n'] = '\\n', ['\r'] = '\\r', ['\t'] = '\\t' }
local function jstr(s)
  s = tostring(s):gsub('[%c"\\]', function(c) return JSON_ESC[c] or string.format('\\u%04x', c:byte()) end)
  return '"' .. s:gsub('<', '\\u003c') .. '"'   -- keep "</script>" from ending the blob
end
function U.json(v)
  local t = type(v)
  if t == 'boolean' then return tostring(v)
  elseif t == 'number' then
    if v ~= v or v == math.huge or v == -math.huge then return 'null' end
    return v == math.floor(v) and string.format('%d', v) or tostring(v)
  elseif t == 'string' then return jstr(v)
  elseif t == 'table' then
    local out = {}
    if is_array(v) then
      for i = 1, #v do out[i] = U.json(v[i]) end
      return '[' .. table.concat(out, ',') .. ']'
    end
    local keys = {}
    for k in pairs(v) do if k ~= '__array' then keys[#keys + 1] = k end end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    for _, k in ipairs(keys) do out[#out + 1] = jstr(k) .. ':' .. U.json(v[k]) end
    return '{' .. table.concat(out, ',') .. '}'
  end
  return 'null'
end

-- Typst markup escape: every character that can start markup is backslash-escaped.
function U.typ(s)
  return (tostring(s or ''):gsub('[\\/%[%]{}#*_`$<>@~%-+=]', '\\%0'):gsub('^(%d+)%.', '%1\\.'))
end

-- Typst string literal (also used to inline SVG maps as bytes)
local TYPSTR_ESC = { ['\\'] = '\\\\', ['"'] = '\\"', ['\n'] = '\\n', ['\r'] = '\\r', ['\t'] = '\\t' }
function U.typstr(s) return '"' .. (tostring(s):gsub('[\\"\n\r\t]', TYPSTR_ESC)) .. '"' end

-- "+3" / "−2" (typographic minus)
function U.signed(n) return n >= 0 and ('+' .. n) or (tostring(n):gsub('^%-', '−')) end

return U
