-- Shared Tracklist screen for Up Next Queue, Playlist Tracks, Album Tracks, and Recently Played.
local C_CFG = require('config')
local S = require('state')
local U = require('util')
local I = require('icons')
local BR = require('browse')
local CARDS = require('cards')

local M = {}

local function is_track_active(tr)
  return tr ~= nil and S.list.mode ~= 'queue' and S.track.uri ~= '' and (tr.uri or '') == S.track.uri
end

function M.draw(g, W, H, C)
  S.clear_buttons()
  local lw = C_CFG.ICON_LW
  local fm = U.get_font('medium')
  local fs = U.get_font('small')
  local s_lh = U.line_h(fs, 20)

  -- Header
  I.draw_back_chevron(g, 40, 34, C)
  S.add_button(14, 8, 68, 52, BR.close_tracklist)

  local title = U.fit_single_line(fm, S.list.title ~= '' and S.list.title or 'Tracks', W - 180)
  U.draw_text(g, math.floor((W - U.text_w(fm, title)) / 2), 22, title, fm, C.fg, true)

  I.draw_refresh_icon(g, W - 40, 34, C)
  S.add_button(W - 76, 8, 64, 56, BR.reload_tracklist)

  -- Subheader strip (no horizontal divider line below header)
  local sub_y = 68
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
  U.draw_text(g, 24, sub_y + 10, U.fit_single_line(fs, sub_txt, sub_max), fs, C.fg, false)
  if show_play_all then
    local pw, ph = 98, 36
    local px = W - 20 - pw
    g:rect(px, sub_y + 4, pw, ph, { line_width = lw, radius = 8, color = C.fg })
    U.draw_text(g, px + math.floor((pw - U.text_w(fs, 'Play All')) / 2), sub_y + 4 + math.floor((ph - s_lh) / 2), 'Play All', fs, C.fg, true)
    S.add_button(px, sub_y, pw, 44, BR.play_list_context)
  end

  -- Rich track cards (3 per page)
  local list_y = 130
  local card_h = CARDS.CARD_H
  local row_stride = 178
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

    for slot = 0, C_CFG.LIST_PER_PAGE - 1 do
      local idx = start_idx + slot
      local tr = items[idx]
      if not tr then break end
      local ry = list_y + slot * row_stride
      local next_tr = (slot < C_CFG.LIST_PER_PAGE - 1) and items[idx + 1] or nil

      local sub = (tr.album_name and tr.album_name ~= '' and S.list.mode ~= 'album')
        and ((tr.artist or '') .. '  -  ' .. tr.album_name)
        or (tr.artist or '')

      local meta = ''
      if tr.played_at and tr.played_at ~= '' then
        meta = tr.played_at .. ((tr.duration_ms or 0) > 0 and ('  |  ' .. U.format_ms(tr.duration_ms)) or '')
      elseif (tr.duration_ms or 0) > 0 then
        meta = U.format_ms(tr.duration_ms)
      else
        meta = (S.list.mode == 'queue') and 'Up next' or 'Track'
      end

      local on_q = (show_q and (tr.uri or '') ~= '') and function() BR.add_to_queue(tr.uri, tr.name) end or nil

      CARDS.draw_card(g, W, C, ry, card_h, row_stride, {
        title = tostring(idx) .. '. ' .. (tr.name or ''),
        sub = sub,
        meta = meta,
        thumb_url = tr.thumb_url,
        active = is_track_active(tr),
        next_active = is_track_active(next_tr),
        has_next = (next_tr ~= nil),
        badge = 'PLAYING',
        on_tap = function() BR.play_list_item(tr) end,
        on_queue = on_q,
      })
    end
  end

  CARDS.draw_footer(g, W, H, C, S.list.page, BR.list_total_pages(), function() BR.step_list_page(-1) end, function() BR.step_list_page(1) end)
end

return M
