-- Search & Browse Hub screen: underlined Search bar + playing now :, playlist, top favourite.
local C_CFG = require('config')
local S = require('state')
local U = require('util')
local I = require('icons')
local A = require('actions')
local BR = require('browse')

local M = {}

local TABS = {
  { 'track', 'Songs' },
  { 'artist', 'Artists' },
  { 'album', 'Albums' },
  { 'playlist', 'Playlists' },
}

local function draw_search_results(g, W, H, C, fm, fs, s_lh, lw)
  local pad, gap = 20, 8
  local tw = math.floor((W - pad * 2 - gap * (#TABS - 1)) / #TABS)
  for i, tb in ipairs(TABS) do
    local tx = pad + (i - 1) * (tw + gap)
    I.draw_opt_btn(g, tx, 74, tw, 40, tb[2], S.search.tab == tb[1], C, function() BR.set_search_tab(tb[1]) end)
  end

  local list_y = 128
  local row_h = 110
  local items = S.search.items
  if S.search.loading then
    local msg = 'Searching...'
    U.draw_text(g, math.floor((W - U.text_w(fm, msg)) / 2), 360, msg, fm, C.fg, false)
  elseif S.search.err ~= '' then
    local elines = U.wrap_lines(S.search.err, fs, W - 64, 4)
    local ey = 320
    for _k, ln in ipairs(elines) do
      U.draw_text(g, 32, ey, ln, fs, C.fg, false)
      ey = ey + s_lh + 6
    end
  elseif #items == 0 then
    local msg = 'No results found.'
    U.draw_text(g, math.floor((W - U.text_w(fm, msg)) / 2), 360, msg, fm, C.fg, false)
  else
    local start_idx = (S.search.page - 1) * C_CFG.SEARCH_PER_PAGE + 1
    for slot = 0, C_CFG.SEARCH_PER_PAGE - 1 do
      local idx = start_idx + slot
      local it = items[idx]
      if not it then break end
      local ry = list_y + slot * row_h
      local is_track = (it.kind == 'track')
      local text_w_max = is_track and (W - 114) or (W - 48)

      U.draw_text(g, 24, ry + 18, U.fit_single_line(fm, it.name or '', text_w_max), fm, C.fg, true)
      local sub = ''
      if it.kind == 'track' then
        sub = (it.artist or '') .. ((it.duration_ms or 0) > 0 and ('  |  ' .. U.format_ms(it.duration_ms)) or '')
      elseif it.kind == 'album' then
        sub = (it.artist or '') .. '  |  ' .. tostring(it.total or 0) .. ' tracks'
      elseif it.kind == 'artist' then
        sub = 'Artist  (tap for Top 10 songs)'
      elseif it.kind == 'playlist' then
        sub = ((it.owner or '') ~= '' and ('By ' .. it.owner .. '  |  ') or '') .. tostring(it.total or 0) .. ' tracks'
      end
      U.draw_text(g, 24, ry + 58, U.fit_single_line(fs, sub, text_w_max), fs, C.fg, false)

      if is_track and (it.uri or '') ~= '' then
        local qx, qy, qw, qh = W - 76, ry + 30, 54, 46
        g:rect(qx, qy, qw, qh, { line_width = lw, radius = 8, color = C.fg })
        U.draw_text(g, qx + math.floor((qw - U.text_w(fs, '+Q')) / 2), qy + math.floor((qh - s_lh) / 2), '+Q', fs, C.fg, true)
        S.add_button(qx - 4, ry + 8, qw + 8, row_h - 16, function() BR.add_to_queue(it.uri, it.name) end)
        S.add_button(20, ry, W - 102, row_h, function() BR.play_uri(it.uri, it.name, nil, true) end)
      else
        S.add_button(20, ry, W - 40, row_h, function()
          if it.kind == 'album' then
            BR.open_album_tracks(it.id, it.name, 'hub')
          elseif it.kind == 'artist' then
            BR.open_artist(it.id, it.name, 'hub')
          elseif it.kind == 'playlist' then
            BR.open_playlist_tracks(it, 'hub')
          end
        end)
      end

      if slot < C_CFG.SEARCH_PER_PAGE - 1 and items[idx + 1] then
        g:line(24, ry + row_h, W - 24, ry + row_h, { line_width = 1, color = C.fg })
      end
    end
  end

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

function M.draw(g, W, H, C)
  S.clear_buttons()
  local lw = C_CFG.ICON_LW
  local fm = U.get_font('medium')
  local fs = U.get_font('small')
  local s_lh = U.line_h(fs, 20)

  -- Top bar matching sketch: Back chevron | Magnifying glass | underlined Search... | X clear
  I.draw_back_chevron(g, 28, 36, C)
  S.add_button(8, 8, 46, 54, function()
    if S.search.query ~= '' then
      S.search.query = ''
      S.search.items = {}
      S.search.err = ''
      U.refresh_ui()
    else
      A.close_hub()
    end
  end)

  I.draw_search_icon(g, 74, 36, C, 9)
  local sb_txt = S.search.query ~= '' and S.search.query or 'Search...'
  U.draw_text(g, 98, 25, U.fit_single_line(fm, sb_txt, W - 156), fm, C.fg, false)
  g:line(62, 58, W - 22, 58, { line_width = lw, color = C.fg })

  local clr_cx, clr_cy = W - 34, 36
  local clr_lw = (S.search.query ~= '') and lw or 1
  g:line(clr_cx - 6, clr_cy - 6, clr_cx + 6, clr_cy + 6, { line_width = clr_lw, color = C.fg })
  g:line(clr_cx + 6, clr_cy - 6, clr_cx - 6, clr_cy + 6, { line_width = clr_lw, color = C.fg })
  S.add_button(W - 58, 12, 46, 48, function()
    if S.search.query ~= '' then
      S.search.query = ''
      S.search.items = {}
      S.search.err = ''
      U.refresh_ui()
    end
  end)
  S.add_button(56, 12, W - 114, 48, BR.prompt_search)

  if S.search.query ~= '' then
    draw_search_results(g, W, H, C, fm, fs, s_lh, lw)
    return
  end

  -- 1. playing now :
  U.draw_text(g, 24, 78, 'playing now :', fm, C.fg, true)
  local card_x, card_w = 24, W - 48
  g:rect(card_x, 114, card_w, 86, { line_width = lw, radius = 10, color = C.fg })
  local cur_title = (S.track.title ~= '' and S.track.title ~= 'Tap Refresh') and S.track.title or 'Nothing Playing'
  local cur_sub = (S.track.artist ~= '' and S.track.artist) or 'Tap to view playback queue'
  U.draw_text(g, card_x + 14, 126, U.fit_single_line(fm, cur_title, card_w - 28), fm, C.fg, true)
  U.draw_text(g, card_x + 14, 162, U.fit_single_line(fs, cur_sub, card_w - 28), fs, C.fg, false)
  S.add_button(card_x, 114, card_w, 86, function() BR.open_queue('hub') end)

  local qgap = 8
  local qw = math.floor((card_w - qgap * 3) / 4)
  local qactions = {
    { 'Up Next', function() BR.open_queue('hub') end },
    { '+ Playlist', BR.open_add_to_playlist },
    { 'Album', function() BR.open_album_tracks(S.track.album_id, S.track.album_name, 'hub') end },
    { 'Artist', function() BR.open_artist(S.track.artist_id, S.track.artist_name, 'hub') end },
  }
  for i, qa in ipairs(qactions) do
    local bx = card_x + (i - 1) * (qw + qgap)
    I.draw_opt_btn(g, bx, 212, qw, 44, qa[1], false, C, qa[2])
  end

  -- 2. playlist
  U.draw_text(g, 24, 278, 'playlist', fm, C.fg, true)
  local view_lbl = 'All >'
  U.draw_text(g, W - 24 - U.text_w(fs, view_lbl), 280, view_lbl, fs, C.fg, false)
  S.add_button(W - 110, 270, 90, 40, function() A.open_playlists('hub') end)

  if #S.playlists > 0 then
    local shown = math.min(3, #S.playlists)
    for i = 1, shown do
      local pl = S.playlists[i]
      local ry = 316 + (i - 1) * 58
      g:rect(card_x, ry, card_w, 50, { line_width = 1, radius = 8, color = C.fg })
      local pmeta = tostring(pl.total or 0) .. ' tracks'
      local mw = U.text_w(fs, pmeta)
      U.draw_text(g, card_x + 14, ry + 13, U.fit_single_line(fm, pl.name, card_w - mw - 38), fm, C.fg, true)
      U.draw_text(g, card_x + card_w - 14 - mw, ry + 15, pmeta, fs, C.fg, false)
      S.add_button(card_x, ry, card_w, 50, function() BR.open_playlist_tracks(pl, 'hub') end)
    end
  else
    g:rect(card_x, 320, card_w, 72, { line_width = lw, radius = 10, color = C.fg })
    local msg = 'Browse Saved Playlists  >'
    U.draw_text(g, card_x + 14, 344, msg, fm, C.fg, true)
    S.add_button(card_x, 320, card_w, 72, function() A.open_playlists('hub') end)
  end

  -- 3. top favourite
  U.draw_text(g, 24, 514, 'top favourite', fm, C.fg, true)
  local fav_rows = {
    { 'Top Tracks', 'Your most played songs', function() BR.open_top('tracks') end },
    { 'Top Artists', 'Your favorite artists', function() BR.open_top('artists') end },
    { 'Recently Played', 'Last 25 played tracks', function() BR.open_recent('hub') end },
  }
  for i, row in ipairs(fav_rows) do
    local ry = 550 + (i - 1) * 66
    g:rect(card_x, ry, card_w, 56, { line_width = lw, radius = 10, color = C.fg })
    local rw = U.text_w(fs, row[2])
    U.draw_text(g, card_x + 14, ry + 16, row[1], fm, C.fg, true)
    U.draw_text(g, card_x + card_w - 14 - rw, ry + 18, row[2], fs, C.fg, false)
    S.add_button(card_x, ry, card_w, 56, row[3])
  end

  if S.toast_msg ~= '' then
    local tfit = U.fit_single_line(fs, S.toast_msg, W - 40)
    U.draw_text(g, math.floor((W - U.text_w(fs, tfit)) / 2), H - 36, tfit, fs, C.fg, false)
  end
end

return M
