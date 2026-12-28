-- Card Notation add-on: playing cards, tarot, jokers.
--   Qs  10d  Jkr  RJkr  R/B        standard deck
--   M16r  KnCu  7Wa  5Swr          tarot (Major = M#, Minor = rank+suit, r = reversed)
local C = {}

local MAJOR = {
  [0] = 'The Fool', 'The Magician', 'The High Priestess', 'The Empress', 'The Emperor',
  'The Hierophant', 'The Lovers', 'The Chariot', 'Strength', 'The Hermit',
  'Wheel of Fortune', 'Justice', 'The Hanged Man', 'Death', 'Temperance',
  'The Devil', 'The Tower', 'The Star', 'The Moon', 'The Sun', 'Judgement', 'The World',
}
local ROMAN = {
  [0] = '0', 'I', 'II', 'III', 'IV', 'V', 'VI', 'VII', 'VIII', 'IX', 'X', 'XI', 'XII',
  'XIII', 'XIV', 'XV', 'XVI', 'XVII', 'XVIII', 'XIX', 'XX', 'XXI',
}
local STD_RANK = { A = 'Ace', J = 'Jack', Q = 'Queen', K = 'King' }
local STD_SUIT = { h = 'Hearts', d = 'Diamonds', c = 'Clubs', s = 'Spades' }
local SUIT_GLYPH = { h = '♥', d = '♦', c = '♣', s = '♠' }
local TAROT_SUIT = { Wa = 'Wands', Cu = 'Cups', Sw = 'Swords', Pe = 'Pentacles' }
local TAROT_RANK = { A = 'Ace', Pg = 'Page', Kn = 'Knight', Q = 'Queen', K = 'King' }
local NUMWORD = { nil, 'Two', 'Three', 'Four', 'Five', 'Six', 'Seven', 'Eight', 'Nine', 'Ten' }
local JOKERS = { Jkr = 'Joker', RJkr = 'Red Joker', BJkr = 'Black Joker' }

local function rank_name(r, map) return map[r] or NUMWORD[tonumber(r)] or r end

-- Parse one token; returns a card table or nil.
function C.parse(tok)
  local t = (tok or ''):match('^%s*(.-)%s*$')
  if JOKERS[t] then return { kind = 'joker', name = JOKERS[t], rank = '★', color = t == 'RJkr' and 'red' or 'black', tok = t } end
  if t == 'R' or t == 'B' then
    local red = t == 'R'
    return { kind = 'color', name = red and 'Red' or 'Black', color = red and 'red' or 'black', rank = t, tok = t }
  end
  local n, rev = t:match('^M(%d+)(r?)$')
  n = tonumber(n)
  if n and n <= 21 then
    return { kind = 'major', n = n, rank = ROMAN[n], name = MAJOR[n], rev = rev == 'r', color = 'ink', tok = t }
  end
  local function numrank(r) r = tonumber(r) return r and r >= 2 and r <= 10 end
  local rk, st, rv = t:match('^(%d%d?)(%u%l)(r?)$')
  if not rk then rk, st, rv = t:match('^(%u%l?)(%u%l)(r?)$') end
  if rk and TAROT_SUIT[st] and (TAROT_RANK[rk] or numrank(rk)) then
    return { kind = 'minor', rank = rk, suit = st, rev = rv == 'r', color = 'ink', tok = t,
      name = rank_name(rk, TAROT_RANK) .. ' of ' .. TAROT_SUIT[st] }
  end
  local r2, s2 = t:match('^(%w%w?)([hdcs])$')
  if r2 and (STD_RANK[r2] or numrank(r2)) then
    return { kind = 'std', rank = r2, suit = s2, glyph = SUIT_GLYPH[s2], tok = t,
      color = (s2 == 'h' or s2 == 'd') and 'red' or 'black', name = rank_name(r2, STD_RANK) .. ' of ' .. STD_SUIT[s2] }
  end
end

return C
