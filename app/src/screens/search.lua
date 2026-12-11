-- Global Spotify Search screen: Tracks, Albums, Artists, Playlists (limit=10 per query).
local C_CFG = require('config')
local S = require('state')
local U = require('util')
local I = require('icons')
local BR = require('browse')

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

  I.draw_back_chevron(g, 40, 32, C)
  S.add_button(14, 6, 68, 52, BR.close_search)

  local title = S.toast_msg ~= '' and U.fit_single_line(fs, S.toast_msg, W - 160) or 'Search Spotify'
  local tfont = S.toast_msg ~= '' and fs or fm
  U.draw_text(g, math.floor((W - U.text_w(tfont, title)) / 2), 20, title, tfont, C.fg, S.toast_msg == '')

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
  S.add_button(sep_x, sb_y, sb_w - (sep_x - sb_x), sb_h, function()
    if S.search.query ~= '' then
      S.search.query = ''
      S.search.items = {}
      S.search.err = ''
      U.refresh_ui()
    end
  end)
  S.add_button(sb_x, sb_y, sep_x - sb_x, sb_h, BR.prompt_search)

  -- 4 Filter Tabs
  local pad, gap = 20, 8
  local tw = math.floor((W - pad * 2 - gap * (#TABS - 1)) / #TABS)
  for i, tb in ipairs(TABS) do
    local tx = pad + (i - 1) * (tw + gap)
    I.draw_opt_btn(g, tx, 120, tw, 40, tb[2], S.search.tab == tb[1], C, function() BR.set_search_tab(tb[1]) end)
  end

  -- Results (5 per page)
  local list_y = 174
  local row_h = 104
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
      local ry = list_y + slot * row_h
      local is_track = (it.kind == 'track')
      local text_w_max = is_track and (W - 114) or (W - 48)

      U.draw_text(g, 24, ry + 16, U.fit_single_line(fm, it.name or '', text_w_max), fm, C.fg, true)
      local sub = ''
      if it.kind == 'track' then
        sub = (it.artist or '') .. ((it.duration_ms or 0) > 0 and ('  |  ' .. U.format_ms(it.duration_ms)) or '')
      elseif it.kind == 'album' then
        sub = (it.artist or '') .. '  |  ' .. tostring(it.total or 0) .. ' tracks'
      elseif it.kind == 'artist' then
        sub = 'Artist  (tap to view albums & tracks)'
      elseif it.kind == 'playlist' then
        sub = ((it.owner or '') ~= '' and ('By ' .. it.owner .. '  |  ') or '') .. tostring(it.total or 0) .. ' tracks'
      end
      U.draw_text(g, 24, ry + 56, U.fit_single_line(fs, sub, text_w_max), fs, C.fg, false)

      if is_track and (it.uri or '') ~= '' then
        local qx, qy, qw, qh = W - 76, ry + 28, 54, 46
        g:rect(qx, qy, qw, qh, { line_width = lw, radius = 8, color = C.fg })
        U.draw_text(g, qx + math.floor((qw - U.text_w(fs, '+Q')) / 2), qy + math.floor((qh - s_lh) / 2), '+Q', fs, C.fg, true)
        S.add_button(qx - 4, ry + 8, qw + 8, row_h - 16, function() BR.add_to_queue(it.uri, it.name) end)
        S.add_button(20, ry, W - 102, row_h, function() BR.play_uri(it.uri, it.name, nil, true) end)
      else
        S.add_button(20, ry, W - 40, row_h, function()
          if it.kind == 'album' then
            BR.open_album_tracks(it.id, it.name, 'search')
          elseif it.kind == 'artist' then
            BR.open_artist(it.id, it.name, 'search')
          elseif it.kind == 'playlist' then
            BR.open_playlist_tracks(it, 'search')
          end
        end)
      end

      if slot < C_CFG.SEARCH_PER_PAGE - 1 and items[idx + 1] then
        g:line(24, ry + row_h, W - 24, ry + row_h, { line_width = 1, color = C.fg })
      end
    end
  end

  -- Footer Pagination
  local fy = H - 82
  local btn_w, btn_h = 132, 60
  local total_p = BR.search_total_pages()
  local has_prev = (S.search.page > 1)
  local has_next = (S.search.page < total_p)

  if has_prev then
    g:rect(20, fy, btn_w, btn_h, { line_width = lw, radius = 10, color = C.fg })
  else
    I.draw_dashed_rect(g, 20, fy, btn_w, btn_h, lw, 7, 5, C.fg)
  end
  U.draw_text(g, 20 + math.floor((btn_w - U.text_w(fs, 'Prev')) / 2), fy + math.floor((btn_h - s_lh) / 2), 'Prev', fs, C.fg, has_prev)
  S.add_button(20, fy, btn_w, btn_h, function() BR.step_search_page(-1) end)

  local pg_lbl = tostring(S.search.page) .. ' / ' .. tostring(total_p)
  U.draw_text(g, math.floor((W - U.text_w(fm, pg_lbl)) / 2), fy + math.floor((btn_h - U.line_h(fm, 24)) / 2), pg_lbl, fm, C.fg, true)

  local nx = W - 20 - btn_w
  if has_next then
    g:rect(nx, fy, btn_w, btn_h, { line_width = lw, radius = 10, color = C.fg })
  else
    I.draw_dashed_rect(g, nx, fy, btn_w, btn_h, lw, 7, 5, C.fg)
  end
  U.draw_text(g, nx + math.floor((btn_w - U.text_w(fs, 'Next')) / 2), fy + math.floor((btn_h - s_lh) / 2), 'Next', fs, C.fg, has_next)
  S.add_button(nx, fy, btn_w, btn_h, function() BR.step_search_page(1) end)
end

return M
