-- Global Spotify Search screen: Tracks, Albums, Artists, Playlists (limit=10 per query).
local C_CFG = require('config')
local S = require('state')
local U = require('util')
local I = require('icons')
local BR = require('browse')
local CARDS = require('cards')

local M = {}

local TABS = {
  { 'track', 'Tracks' },
  { 'album', 'Albums' },
  { 'artist', 'Artists' },
  { 'playlist', 'Playlists' },
}

function M.draw(g, W, H, C)
  S.clear_buttons()
  local lw = C_CFG.ICON_LW
  local fm = U.get_font('medium')
  local fs = U.get_font('small')
  local s_lh = U.line_h(fs, 20)

  I.draw_back_chevron(g, 40, 34, C)
  S.add_button(14, 8, 68, 52, BR.close_search)

  local title = S.toast_msg ~= '' and U.fit_single_line(fs, S.toast_msg, W - 160) or 'Search Spotify'
  local tfont = S.toast_msg ~= '' and fs or fm
  U.draw_text(g, math.floor((W - U.text_w(tfont, title)) / 2), 22, title, tfont, C.fg, S.toast_msg == '')

  -- Search Input Bar + 'X' clear
  local sb_x, sb_y, sb_w, sb_h = 20, 64, W - 40, 44
  g:rect(sb_x, sb_y, sb_w, sb_h, { line_width = lw, radius = 10, color = C.fg })
  I.draw_search_icon(g, sb_x + 22, sb_y + 22, C)
  local sb_txt = S.search.query ~= '' and S.search.query or 'Tap to search Spotify...'
  U.draw_text(g, sb_x + 44, sb_y + math.floor((sb_h - s_lh) / 2), U.fit_single_line(fs, sb_txt, sb_w - 100), fs, C.fg, false)

  local sep_x = sb_x + sb_w - 46
  g:line(sep_x, sb_y + 10, sep_x, sb_y + sb_h - 10, { line_width = 1, color = C.fg })
  local clr_cx, clr_cy = sb_x + sb_w - 23, sb_y + 22
  local clr_lw = (S.search.query ~= '') and lw or 1
  g:line(clr_cx - 6, clr_cy - 6, clr_cx + 6, clr_cy + 6, { line_width = clr_lw, color = C.fg })
  g:line(clr_cx + 6, clr_cy - 6, clr_cx - 6, clr_cy + 6, { line_width = clr_lw, color = C.fg })
  S.add_button(sep_x, sb_y, sb_w - (sep_x - sb_x), sb_h, BR.clear_search)
  S.add_button(sb_x, sb_y, sep_x - sb_x, sb_h, BR.prompt_search)

  -- 4 Filter Tabs
  local pad, gap = 20, 8
  local tw = math.floor((W - pad * 2 - gap * (#TABS - 1)) / #TABS)
  for i, tb in ipairs(TABS) do
    local tx = pad + (i - 1) * (tw + gap)
    I.draw_opt_btn(g, tx, 118, tw, 38, tb[2], S.search.tab == tb[1], C, function() BR.set_search_tab(tb[1]) end)
  end

  -- Rich cards (3 per page)
  local list_y = 168
  local card_h = CARDS.CARD_H
  local row_stride = 176
  local items = S.search.items
  if S.search.loading then
    local msg = 'Searching...'
    U.draw_text(g, math.floor((W - U.text_w(fm, msg)) / 2), 380, msg, fm, C.fg, false)
  elseif S.search.err ~= '' then
    local elines = U.wrap_lines(S.search.err, fs, W - 64, 4)
    local ey = 340
    for _k, ln in ipairs(elines) do
      U.draw_text(g, 32, ey, ln, fs, C.fg, false)
      ey = ey + s_lh + 6
    end
  elseif S.search.query == '' then
    local msg = 'Tap the search bar above.'
    U.draw_text(g, math.floor((W - U.text_w(fm, msg)) / 2), 380, msg, fm, C.fg, false)
  elseif #items == 0 then
    local msg = 'No results found.'
    U.draw_text(g, math.floor((W - U.text_w(fm, msg)) / 2), 380, msg, fm, C.fg, false)
  else
    local start_idx = (S.search.page - 1) * C_CFG.SEARCH_PER_PAGE + 1
    for slot = 0, C_CFG.SEARCH_PER_PAGE - 1 do
      local idx = start_idx + slot
      local it = items[idx]
      if not it then break end
      local ry = list_y + slot * row_stride
      local next_it = (slot < C_CFG.SEARCH_PER_PAGE - 1) and items[idx + 1] or nil
      CARDS.draw_card(g, W, C, ry, card_h, row_stride, CARDS.search_card_spec(it, next_it, 'search', BR))
    end
  end

  CARDS.draw_footer(g, W, H, C, S.search.page, BR.search_total_pages(), function() BR.step_search_page(-1) end, function() BR.step_search_page(1) end)
end

return M
