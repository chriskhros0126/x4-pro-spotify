-- Shared Tracklist screen for Up Next Queue, Playlist Tracks, Album Tracks, and Recently Played.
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

  -- Header
  I.draw_back_chevron(g, 40, 32, C)
  S.add_button(14, 6, 68, 52, BR.close_tracklist)

  local title = U.fit_single_line(fm, S.list.title ~= '' and S.list.title or 'Tracks', W - 180)
  U.draw_text(g, math.floor((W - U.text_w(fm, title)) / 2), 20, title, fm, C.fg, true)

  I.draw_refresh_icon(g, W - 40, 32, C)
  S.add_button(W - 76, 6, 64, 52, BR.reload_tracklist)

  g:line(20, 62, W - 20, 62, { line_width = 1, color = C.fg })

  -- Subheader strip
  local sub_y = 70
  local sub_txt = ''
  if S.toast_msg ~= '' then
    sub_txt = S.toast_msg
  elseif S.list.mode == 'queue' then
    sub_txt = S.track.title ~= '' and ('Now Playing: ' .. S.track.title) or 'Active playback queue'
  elseif S.list.mode == 'recent' then
    sub_txt = 'Last ' .. tostring(#S.list.items) .. ' played tracks'
  else
    sub_txt = tostring(S.list.total > 0 and S.list.total or #S.list.items) .. ' tracks'
  end

  local show_play_all = (S.list.mode == 'playlist' or S.list.mode == 'album') and (S.list.context_uri or '') ~= ''
  local sub_max = show_play_all and (W - 148) or (W - 44)
  U.draw_text(g, 24, sub_y + 8, U.fit_single_line(fs, sub_txt, sub_max), fs, C.fg, false)
  if show_play_all then
    local pw, ph = 98, 34
    local px = W - 20 - pw
    g:rect(px, sub_y + 2, pw, ph, { line_width = lw, radius = 8, color = C.fg })
    U.draw_text(g, px + math.floor((pw - U.text_w(fs, 'Play All')) / 2), sub_y + 9, 'Play All', fs, C.fg, true)
    S.add_button(px, sub_y, pw, ph + 4, BR.play_list_context)
  end

  -- Track rows (6 per page)
  local list_y = 114
  local row_h = 98
  local items = S.list.items
  if S.list.loading and #items == 0 then
    local msg = 'Loading tracks...'
    U.draw_text(g, math.floor((W - U.text_w(fm, msg)) / 2), 360, msg, fm, C.fg, false)
  elseif S.list.err ~= '' then
    local elines = U.wrap_lines(S.list.err, fs, W - 64, 4)
    local ey = 320
    for _k, ln in ipairs(elines) do
      U.draw_text(g, 32, ey, ln, fs, C.fg, false)
      ey = ey + s_lh + 6
    end
  elseif #items == 0 then
    local msg = (S.list.mode == 'queue') and 'Queue is empty.' or 'No tracks found.'
    U.draw_text(g, math.floor((W - U.text_w(fm, msg)) / 2), 360, msg, fm, C.fg, false)
  else
    local start_idx = (S.list.page - 1) * C_CFG.LIST_PER_PAGE + 1
    local show_q = (S.list.mode ~= 'queue')
    local text_w_max = show_q and (W - 114) or (W - 48)

    for slot = 0, C_CFG.LIST_PER_PAGE - 1 do
      local idx = start_idx + slot
      local tr = items[idx]
      if not tr then break end
      local ry = list_y + slot * row_h

      local num_str = tostring(idx) .. '. '
      local name_fit = U.fit_single_line(fm, num_str .. (tr.name or ''), text_w_max)
      U.draw_text(g, 24, ry + 14, name_fit, fm, C.fg, true)

      local meta = tr.artist or ''
      if tr.played_at and tr.played_at ~= '' then
        meta = meta .. '  |  ' .. tr.played_at
      elseif (tr.duration_ms or 0) > 0 then
        meta = meta .. '  |  ' .. U.format_ms(tr.duration_ms)
      end
      local meta_fit = U.fit_single_line(fs, meta, text_w_max)
      U.draw_text(g, 24, ry + 52, meta_fit, fs, C.fg, false)

      if show_q and (tr.uri or '') ~= '' then
        local qx, qy, qw, qh = W - 76, ry + 24, 54, 46
        g:rect(qx, qy, qw, qh, { line_width = lw, radius = 8, color = C.fg })
        U.draw_text(g, qx + math.floor((qw - U.text_w(fs, '+Q')) / 2), qy + math.floor((qh - s_lh) / 2), '+Q', fs, C.fg, true)
        S.add_button(qx - 4, ry + 8, qw + 8, row_h - 16, function() BR.add_to_queue(tr.uri, tr.name) end)
        S.add_button(20, ry, W - 102, row_h, function() BR.play_list_item(tr) end)
      else
        S.add_button(20, ry, W - 40, row_h, function() BR.play_list_item(tr) end)
      end

      if slot < C_CFG.LIST_PER_PAGE - 1 and items[idx + 1] then
        g:line(24, ry + row_h, W - 24, ry + row_h, { line_width = 1, color = C.fg })
      end
    end
  end

  -- Footer Pagination
  local fy = H - 82
  local btn_w = 132
  local btn_h = 60
  local total_p = BR.list_total_pages()
  local has_prev = (S.list.page > 1)
  local has_next = (S.list.page < total_p)

  if has_prev then
    g:rect(20, fy, btn_w, btn_h, { line_width = lw, radius = 10, color = C.fg })
  else
    I.draw_dashed_rect(g, 20, fy, btn_w, btn_h, lw, 7, 5, C.fg)
  end
  U.draw_text(g, 20 + math.floor((btn_w - U.text_w(fs, 'Prev')) / 2), fy + math.floor((btn_h - s_lh) / 2), 'Prev', fs, C.fg, has_prev)
  S.add_button(20, fy, btn_w, btn_h, function() BR.step_list_page(-1) end)

  local pg_lbl = tostring(S.list.page) .. ' / ' .. tostring(total_p)
  U.draw_text(g, math.floor((W - U.text_w(fm, pg_lbl)) / 2), fy + math.floor((btn_h - U.line_h(fm, 24)) / 2), pg_lbl, fm, C.fg, true)

  local nx = W - 20 - btn_w
  if has_next then
    g:rect(nx, fy, btn_w, btn_h, { line_width = lw, radius = 10, color = C.fg })
  else
    I.draw_dashed_rect(g, nx, fy, btn_w, btn_h, lw, 7, 5, C.fg)
  end
  U.draw_text(g, nx + math.floor((btn_w - U.text_w(fs, 'Next')) / 2), fy + math.floor((btn_h - s_lh) / 2), 'Next', fs, C.fg, has_next)
  S.add_button(nx, fy, btn_w, btn_h, function() BR.step_list_page(1) end)
end

return M
