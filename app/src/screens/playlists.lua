-- Saved Playlists screen: browse playlists (tap cover to play, text to view tracks) or pick_add mode.
local C_CFG = require('config')
local S = require('state')
local U = require('util')
local I = require('icons')
local A = require('actions')
local BR = require('browse')

local M = {}

function M.draw(g, W, H, C)
  S.clear_buttons()
  local lw = C_CFG.ICON_LW
  local fm = U.get_font('medium')
  local fs = U.get_font('small')
  local s_lh = U.line_h(fs, 20)

  -- Header: Back chevron on left, Title centered, Reload icon on top-right
  I.draw_back_chevron(g, 40, 34, C)
  S.add_button(14, 8, 68, 52, A.close_playlists)

  local is_pick = (S.pl_mode == 'pick_add')
  local title = is_pick and 'Add to Playlist' or (S.pl_total > 0 and ('Playlists (' .. tostring(S.pl_total) .. ')') or 'Playlists')
  U.draw_text(g, math.floor((W - U.text_w(fm, title)) / 2), 22, title, fm, C.fg, true)

  I.draw_refresh_icon(g, W - 40, 34, C)
  S.add_button(W - 76, 8, 64, 56, function()
    S.pl_page = 1
    A.fetch_playlists(0, false)
  end)

  -- Search Bar with always-visible 'X' clear zone on right
  local sb_x, sb_y, sb_w, sb_h = 20, 68, W - 40, 44
  g:rect(sb_x, sb_y, sb_w, sb_h, { line_width = lw, radius = 10, color = C.fg })
  I.draw_search_icon(g, sb_x + 22, sb_y + 22, C)
  local sb_txt = S.pl_query ~= '' and S.pl_query or (is_pick and 'Filter playlists to add...' or 'Search playlists...')
  local sb_fit = U.fit_single_line(fs, sb_txt, sb_w - 100)
  U.draw_text(g, sb_x + 44, sb_y + math.floor((sb_h - s_lh) / 2), sb_fit, fs, C.fg, false)

  local sep_x = sb_x + sb_w - 46
  g:line(sep_x, sb_y + 10, sep_x, sb_y + sb_h - 10, { line_width = 1, color = C.fg })
  local clr_cx, clr_cy = sb_x + sb_w - 23, sb_y + 22
  local clr_lw = (S.pl_query ~= '') and lw or 1
  g:line(clr_cx - 6, clr_cy - 6, clr_cx + 6, clr_cy + 6, { line_width = clr_lw, color = C.fg })
  g:line(clr_cx + 6, clr_cy - 6, clr_cx - 6, clr_cy + 6, { line_width = clr_lw, color = C.fg })
  S.add_button(sep_x, sb_y, sb_w - (sep_x - sb_x), sb_h, function()
    if S.pl_query ~= '' then
      S.pl_query = ''
      S.pl_page = 1
      U.refresh_ui()
      A.load_visible_thumbs()
    end
  end)
  S.add_button(sb_x, sb_y, sep_x - sb_x, sb_h, A.open_playlist_search)

  -- Rich playlist cards (3 per page; no top or bottom horizontal edge lines)
  local list = A.filtered_playlists()
  local list_y = 130
  local card_h = 164
  local row_stride = 178
  if S.pl_loading and #S.playlists == 0 then
    local msg = 'Loading your playlists...'
    U.draw_text(g, math.floor((W - U.text_w(fm, msg)) / 2), 360, msg, fm, C.fg, false)
  elseif S.pl_err ~= '' then
    local elines = U.wrap_lines(S.pl_err, fs, W - 64, 4)
    local ey = 320
    for _k, ln in ipairs(elines) do
      U.draw_text(g, 32, ey, ln, fs, C.fg, false)
      ey = ey + s_lh + 6
    end
  elseif #list == 0 then
    local msg = S.pl_query ~= '' and ('No playlists matching "' .. S.pl_query .. '"') or 'No playlists found.'
    local msg_fit = U.fit_single_line(fm, msg, W - 48)
    U.draw_text(g, math.floor((W - U.text_w(fm, msg_fit)) / 2), 360, msg_fit, fm, C.fg, false)
  else
    local start_idx = (S.pl_page - 1) * C_CFG.PL_PER_PAGE + 1
    local thumb_size = 124
    local text_x = 174
    local text_w_max = W - 208
    for slot = 0, C_CFG.PL_PER_PAGE - 1 do
      local idx = start_idx + slot
      local pl = list[idx]
      if not pl then break end
      local ry = list_y + slot * row_stride
      local active = (S.track.context_uri ~= '' and pl.uri == S.track.context_uri)
      local next_pl = (slot < C_CFG.PL_PER_PAGE - 1) and list[idx + 1] or nil

      if active then
        g:rect(20, ry, W - 40, card_h, { line_width = 3, radius = 12, color = C.fg })
        g:rect(24, ry + 4, W - 48, card_h - 8, { line_width = 1, radius = 9, color = C.fg })
        g:rect(22, ry + 6, 6, card_h - 12, { fill = true, radius = 3, color = C.fg })
      end

      local tx, ty = 36, ry + 20
      local thumb = S.pl_thumbs[pl.uri]
      if thumb then
        local ok_img = I.draw_eink_image(g, thumb, tx, ty, thumb_size, thumb_size)
        if ok_img then
          g:rect(tx - 1, ty - 1, thumb_size + 2, thumb_size + 2, { line_width = active and 3 or 1, color = C.fg })
        else
          I.draw_pl_placeholder(g, tx, ty, thumb_size, C)
        end
      else
        I.draw_pl_placeholder(g, tx, ty, thumb_size, C)
      end

      local desc_raw = (pl.desc and pl.desc ~= '') and pl.desc or (pl.owner ~= '' and ('By ' .. pl.owner) or 'Saved playlist')
      local dur_txt = U.format_est_duration(pl.total)
      local meta = tostring(pl.total or 0) .. ' tracks'
      if dur_txt ~= '' then meta = meta .. '  |  ' .. dur_txt end

      if active then
        local badge = is_pick and 'ADD HERE' or 'PLAYING'
        local bw_pill = U.text_w(fs, badge) + 16
        g:rect(text_x, ry + 20, bw_pill, 24, { line_width = lw, radius = 6, color = C.fg })
        U.draw_text(g, text_x + 8, ry + 22, badge, fs, C.fg, true)

        local name_fit = U.fit_single_line(fm, pl.name, text_w_max)
        U.draw_text(g, text_x, ry + 52, name_fit, fm, C.fg, true)

        local desc_fit = U.fit_single_line(fs, desc_raw, text_w_max)
        U.draw_text(g, text_x, ry + 86, desc_fit, fs, C.fg, false)

        local meta_fit = U.fit_single_line(fs, meta, text_w_max)
        U.draw_text(g, text_x, ry + 118, meta_fit, fs, C.fg, true)
      else
        local name_fit = U.fit_single_line(fm, pl.name, text_w_max)
        U.draw_text(g, text_x, ry + 26, name_fit, fm, C.fg, true)

        local dlines = U.wrap_lines(desc_raw, fs, text_w_max, 2)
        for li, ln in ipairs(dlines) do
          U.draw_text(g, text_x, ry + 62 + (li - 1) * (s_lh + 2), ln, fs, C.fg, false)
        end

        local meta_fit = U.fit_single_line(fs, meta, text_w_max)
        U.draw_text(g, text_x, ry + 118, meta_fit, fs, C.fg, false)
      end

      -- Draw divider only between adjacent inactive cards (never above first or below last)
      local next_active = (next_pl ~= nil and S.track.context_uri ~= '' and next_pl.uri == S.track.context_uri)
      if next_pl and not active and not next_active then
        local dy = ry + card_h + math.floor((row_stride - card_h) / 2)
        g:line(24, dy, W - 24, dy, { line_width = 1, color = C.fg })
      end

      if is_pick then
        S.add_button(20, ry, W - 40, card_h, function() BR.add_current_track_to_playlist(pl, false) end)
      else
        S.add_button(20, ry, 148, card_h, function() A.play_playlist(pl) end)
        S.add_button(168, ry, W - 188, card_h, function() BR.open_playlist_tracks(pl, 'playlists') end)
      end
    end
  end

  -- Footer: Enlarged Prev (left), Centered Page x / y, Enlarged Next (right)
  local fy = H - 82
  local btn_w = 132
  local btn_h = 60
  local total_p = A.playlist_total_pages()
  local has_prev = (S.pl_page > 1)
  local has_next = (S.pl_page < total_p)

  if has_prev then
    g:rect(20, fy, btn_w, btn_h, { line_width = lw, radius = 10, color = C.fg })
  else
    I.draw_dashed_rect(g, 20, fy, btn_w, btn_h, lw, 7, 5, C.fg)
  end
  U.draw_text(g, 20 + math.floor((btn_w - U.text_w(fs, 'Prev')) / 2), fy + math.floor((btn_h - s_lh) / 2), 'Prev', fs, C.fg, has_prev)
  S.add_button(20, fy, btn_w, btn_h, function() A.step_playlist_page(-1) end)

  local pg_lbl = tostring(S.pl_page) .. ' / ' .. tostring(total_p)
  U.draw_text(g, math.floor((W - U.text_w(fm, pg_lbl)) / 2), fy + math.floor((btn_h - U.line_h(fm, 24)) / 2), pg_lbl, fm, C.fg, true)

  local nx = W - 20 - btn_w
  if has_next then
    g:rect(nx, fy, btn_w, btn_h, { line_width = lw, radius = 10, color = C.fg })
  else
    I.draw_dashed_rect(g, nx, fy, btn_w, btn_h, lw, 7, 5, C.fg)
  end
  U.draw_text(g, nx + math.floor((btn_w - U.text_w(fs, 'Next')) / 2), fy + math.floor((btn_h - s_lh) / 2), 'Next', fs, C.fg, has_next)
  S.add_button(nx, fy, btn_w, btn_h, function() A.step_playlist_page(1) end)
end

return M
