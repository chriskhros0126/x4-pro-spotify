-- Artist screen: Top 10 Songs (/search artist filter) + Albums (/artists/{id}/albums).
local C_CFG = require('config')
local S = require('state')
local U = require('util')
local I = require('icons')
local BR = require('browse')
local CARDS = require('cards')

local M = {}

local function is_item_active(it, is_tracks)
  if not it then return false end
  if is_tracks then
    return (it.uri or '') ~= '' and S.track.uri == it.uri
  end
  return (S.track.album_id ~= '' and it.id == S.track.album_id)
    or (S.track.context_uri ~= '' and it.uri == S.track.context_uri)
end

function M.draw(g, W, H, C)
  S.clear_buttons()
  local fm = U.get_font('medium')
  local fs = U.get_font('small')
  local s_lh = U.line_h(fs, 20)

  I.draw_back_chevron(g, 40, 34, C)
  S.add_button(14, 8, 68, 52, BR.close_artist)

  local title = S.toast_msg ~= '' and U.fit_single_line(fs, S.toast_msg, W - 180) or U.fit_single_line(fm, S.artist.name or 'Artist', W - 180)
  local tfont = S.toast_msg ~= '' and fs or fm
  U.draw_text(g, math.floor((W - U.text_w(tfont, title)) / 2), 22, title, tfont, C.fg, S.toast_msg == '')

  I.draw_refresh_icon(g, W - 40, 34, C)
  S.add_button(W - 76, 8, 64, 56, function() BR.fetch_artist(false) end)

  -- Tabs: Top 10 Songs on left (default), Albums on right
  local pad, gap = 20, 10
  local w2 = math.floor((W - pad * 2 - gap) / 2)
  I.draw_opt_btn(g, pad, 68, w2, 44, 'Top 10 Songs', S.artist.tab == 'tracks', C, function() BR.set_artist_tab('tracks') end)
  I.draw_opt_btn(g, pad + w2 + gap, 68, w2, 44, 'Albums', S.artist.tab == 'albums', C, function() BR.set_artist_tab('albums') end)

  -- Rich playlist-style cards (3 per page)
  local list_y = 130
  local card_h = CARDS.CARD_H
  local row_stride = 178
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

    for slot = 0, C_CFG.ARTIST_PER_PAGE - 1 do
      local idx = start_idx + slot
      local it = items[idx]
      if not it then break end
      local ry = list_y + slot * row_stride
      local next_it = (slot < C_CFG.ARTIST_PER_PAGE - 1) and items[idx + 1] or nil
      local active = is_item_active(it, is_tracks)
      local next_active = is_item_active(next_it, is_tracks)

      if is_tracks then
        local title_str = tostring(idx) .. '. ' .. (it.name or '')
        local sub = (it.album_name and it.album_name ~= '') and it.album_name or (it.artist or '')
        local meta = (it.duration_ms or 0) > 0 and U.format_ms(it.duration_ms) or 'Song'
        local on_q = ((it.uri or '') ~= '') and function() BR.add_to_queue(it.uri, it.name) end or nil

        CARDS.draw_card(g, W, C, ry, card_h, row_stride, {
          title = title_str,
          sub = sub,
          meta = meta,
          thumb_url = it.thumb_url,
          active = active,
          next_active = next_active,
          has_next = (next_it ~= nil),
          badge = 'PLAYING',
          on_tap = function() BR.play_uri(it.uri, it.name, nil, true) end,
          on_queue = on_q,
        })
      else
        local yr = (it.year and it.year ~= '') and ('  |  ' .. it.year) or ''
        local sub = (it.album_type == 'single' and 'Single' or 'Album') .. yr
        local dur_txt = U.format_est_duration(it.total)
        local meta = tostring(it.total or 0) .. ' tracks' .. (dur_txt ~= '' and ('  |  ' .. dur_txt) or '')
        local on_thumb = ((it.uri or '') ~= '') and function() BR.play_uri(it.uri, it.name, nil, true) end or nil

        CARDS.draw_card(g, W, C, ry, card_h, row_stride, {
          title = it.name or '',
          sub = sub,
          meta = meta,
          thumb_url = it.thumb_url,
          active = active,
          next_active = next_active,
          has_next = (next_it ~= nil),
          badge = 'PLAYING',
          on_thumb = on_thumb,
          on_tap = function() BR.open_album_tracks(it.id, it.name, 'artist', it.thumb_url) end,
        })
      end
    end
  end

  CARDS.draw_footer(g, W, H, C, S.artist.page, BR.artist_total_pages(), function() BR.step_artist_page(-1) end, function() BR.step_artist_page(1) end)
end

return M
