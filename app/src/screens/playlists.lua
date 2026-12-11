-- Saved Playlists screen: tap cover thumbnail to play playlist, or tap body to browse tracks.
local C_CFG = require('config')
local S = require('state')
local U = require('util')
local I = require('icons')
local A = require('actions')
local BR = require('browse')
local CARDS = require('cards')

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

  local title = S.pl_total > 0 and ('Playlists (' .. tostring(S.pl_total) .. ')') or 'Playlists'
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
  local sb_txt = S.pl_query ~= '' and S.pl_query or 'Search playlists...'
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
  local card_h = CARDS.CARD_H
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
    for slot = 0, C_CFG.PL_PER_PAGE - 1 do
      local idx = start_idx + slot
      local pl = list[idx]
      if not pl then break end
      local ry = list_y + slot * row_stride
      local active = (S.track.context_uri ~= '' and pl.uri == S.track.context_uri)
      local next_pl = (slot < C_CFG.PL_PER_PAGE - 1) and list[idx + 1] or nil
      local next_active = (next_pl ~= nil and S.track.context_uri ~= '' and next_pl.uri == S.track.context_uri)

      local desc_raw = (pl.desc and pl.desc ~= '') and pl.desc or (pl.owner ~= '' and ('By ' .. pl.owner) or 'Saved playlist')
      local dur_txt = U.format_est_duration(pl.total)
      local meta = tostring(pl.total or 0) .. ' tracks'
      if dur_txt ~= '' then meta = meta .. '  |  ' .. dur_txt end

      CARDS.draw_card(g, W, C, ry, card_h, row_stride, {
        title = pl.name,
        sub = desc_raw,
        meta = meta,
        thumb_url = pl.thumb_url,
        active = active,
        next_active = next_active,
        has_next = (next_pl ~= nil),
        badge = 'PLAYING',
        on_thumb = function() A.play_playlist(pl) end,
        on_tap = function() BR.open_playlist_tracks(pl, 'playlists') end,
      })
    end
  end

  CARDS.draw_footer(g, W, H, C, S.pl_page, A.playlist_total_pages(), function() A.step_playlist_page(-1) end, function() A.step_playlist_page(1) end)
end

return M
