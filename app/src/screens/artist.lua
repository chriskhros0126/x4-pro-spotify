-- Artist screen: Top 10 Songs (/search artist filter) + Albums (/artists/{id}/albums).
local C_CFG = require('config')
local S = require('state')
local U = require('util')
local I = require('icons')
local BR = require('browse')

local M = {}

function M.draw(g, W, H, C)
  S.clear_buttons()
  local lw = C_CFG.ICON_LW
  local fm = U.get_font('medium')
  local fs = U.get_font('small')
  local s_lh = U.line_h(fs, 20)

  I.draw_back_chevron(g, 40, 32, C)
  S.add_button(14, 6, 68, 52, BR.close_artist)

  local title = S.toast_msg ~= '' and U.fit_single_line(fs, S.toast_msg, W - 180) or U.fit_single_line(fm, S.artist.name or 'Artist', W - 180)
  local tfont = S.toast_msg ~= '' and fs or fm
  U.draw_text(g, math.floor((W - U.text_w(tfont, title)) / 2), 20, title, tfont, C.fg, S.toast_msg == '')

  I.draw_refresh_icon(g, W - 40, 32, C)
  S.add_button(W - 76, 6, 64, 52, function() BR.fetch_artist(false) end)

  -- Tabs: Top 10 Songs on left (default), Albums on right
  local pad, gap = 20, 10
  local w2 = math.floor((W - pad * 2 - gap) / 2)
  I.draw_opt_btn(g, pad, 66, w2, 42, 'Top 10 Songs', S.artist.tab == 'tracks', C, function() BR.set_artist_tab('tracks') end)
  I.draw_opt_btn(g, pad + w2 + gap, 66, w2, 42, 'Albums', S.artist.tab == 'albums', C, function() BR.set_artist_tab('albums') end)

  -- 5 Rows
  local list_y = 126
  local row_h = 112
  local items = S.artist.items
  if S.artist.loading then
    local msg = 'Loading artist...'
    U.draw_text(g, math.floor((W - U.text_w(fm, msg)) / 2), 360, msg, fm, C.fg, false)
  elseif S.artist.err ~= '' then
    local elines = U.wrap_lines(S.artist.err, fs, W - 64, 4)
    local ey = 320
    for _k, ln in ipairs(elines) do
      U.draw_text(g, 32, ey, ln, fs, C.fg, false)
      ey = ey + s_lh + 6
    end
  elseif #items == 0 then
    local msg = 'No items found.'
    U.draw_text(g, math.floor((W - U.text_w(fm, msg)) / 2), 360, msg, fm, C.fg, false)
  else
    local start_idx = (S.artist.page - 1) * C_CFG.ARTIST_PER_PAGE + 1
    local is_tracks = (S.artist.tab == 'tracks')
    local text_w_max = is_tracks and (W - 114) or (W - 48)

    for slot = 0, C_CFG.ARTIST_PER_PAGE - 1 do
      local idx = start_idx + slot
      local it = items[idx]
      if not it then break end
      local ry = list_y + slot * row_h

      local head = is_tracks and (tostring(idx) .. '. ' .. (it.name or '')) or (it.name or '')
      U.draw_text(g, 24, ry + 18, U.fit_single_line(fm, head, text_w_max), fm, C.fg, true)
      local sub = ''
      if is_tracks then
        sub = (it.album_name ~= '' and it.album_name or it.artist or '') .. ((it.duration_ms or 0) > 0 and ('  |  ' .. U.format_ms(it.duration_ms)) or '')
      else
        local yr = (it.year and it.year ~= '') and (it.year .. '  |  ') or ''
        sub = yr .. (it.album_type or 'album') .. '  |  ' .. tostring(it.total or 0) .. ' tracks'
      end
      U.draw_text(g, 24, ry + 58, U.fit_single_line(fs, sub, text_w_max), fs, C.fg, false)

      if is_tracks and (it.uri or '') ~= '' then
        local qx, qy, qw, qh = W - 76, ry + 32, 54, 46
        g:rect(qx, qy, qw, qh, { line_width = lw, radius = 8, color = C.fg })
        U.draw_text(g, qx + math.floor((qw - U.text_w(fs, '+Q')) / 2), qy + math.floor((qh - s_lh) / 2), '+Q', fs, C.fg, true)
        S.add_button(qx - 4, ry + 8, qw + 8, row_h - 16, function() BR.add_to_queue(it.uri, it.name) end)
        S.add_button(20, ry, W - 102, row_h, function() BR.play_uri(it.uri, it.name, nil, true) end)
      else
        S.add_button(20, ry, W - 40, row_h, function() BR.open_album_tracks(it.id, it.name, 'artist') end)
      end

      if slot < C_CFG.ARTIST_PER_PAGE - 1 and items[idx + 1] then
        g:line(24, ry + row_h, W - 24, ry + row_h, { line_width = 1, color = C.fg })
      end
    end
  end

  -- Footer Pagination
  local fy = H - 82
  local btn_w, btn_h = 132, 60
  local total_p = BR.artist_total_pages()
  local has_prev = (S.artist.page > 1)
  local has_next = (S.artist.page < total_p)

  if has_prev then
    g:rect(20, fy, btn_w, btn_h, { line_width = lw, radius = 10, color = C.fg })
  else
    I.draw_dashed_rect(g, 20, fy, btn_w, btn_h, lw, 7, 5, C.fg)
  end
  U.draw_text(g, 20 + math.floor((btn_w - U.text_w(fs, 'Prev')) / 2), fy + math.floor((btn_h - s_lh) / 2), 'Prev', fs, C.fg, has_prev)
  S.add_button(20, fy, btn_w, btn_h, function() BR.step_artist_page(-1) end)

  local pg_lbl = tostring(S.artist.page) .. ' / ' .. tostring(total_p)
  U.draw_text(g, math.floor((W - U.text_w(fm, pg_lbl)) / 2), fy + math.floor((btn_h - U.line_h(fm, 24)) / 2), pg_lbl, fm, C.fg, true)

  local nx = W - 20 - btn_w
  if has_next then
    g:rect(nx, fy, btn_w, btn_h, { line_width = lw, radius = 10, color = C.fg })
  else
    I.draw_dashed_rect(g, nx, fy, btn_w, btn_h, lw, 7, 5, C.fg)
  end
  U.draw_text(g, nx + math.floor((btn_w - U.text_w(fs, 'Next')) / 2), fy + math.floor((btn_h - s_lh) / 2), 'Next', fs, C.fg, has_next)
  S.add_button(nx, fy, btn_w, btn_h, function() BR.step_artist_page(1) end)
end

return M
