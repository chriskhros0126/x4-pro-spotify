-- Top Charts screen: Personal Top Tracks & Top Artists across 4 Weeks / 6 Months / All Time.
local C_CFG = require('config')
local S = require('state')
local U = require('util')
local I = require('icons')
local BR = require('browse')
local CARDS = require('cards')

local M = {}

local RANGES = {
  { 'short_term', '4 Weeks' },
  { 'medium_term', '6 Months' },
  { 'long_term', 'All Time' },
}

local function is_top_active(it, is_tracks)
  if not it then return false end
  if is_tracks then
    return (it.uri or '') ~= '' and S.track.uri == it.uri
  end
  return (it.id or '') ~= '' and S.track.artist_id == it.id
end

function M.draw(g, W, H, C)
  S.clear_buttons()
  local fm = U.get_font('medium')
  local fs = U.get_font('small')
  local s_lh = U.line_h(fs, 20)

  I.draw_back_chevron(g, 40, 34, C)
  S.add_button(14, 8, 68, 52, BR.close_top)

  local title = S.toast_msg ~= '' and U.fit_single_line(fs, S.toast_msg, W - 160) or 'Top Charts'
  local tfont = S.toast_msg ~= '' and fs or fm
  U.draw_text(g, math.floor((W - U.text_w(tfont, title)) / 2), 22, title, tfont, C.fg, S.toast_msg == '')

  I.draw_refresh_icon(g, W - 40, 34, C)
  S.add_button(W - 76, 8, 64, 56, BR.fetch_top)

  -- Kind toggle
  local pad, gap = 20, 10
  local w2 = math.floor((W - pad * 2 - gap) / 2)
  I.draw_opt_btn(g, pad, 66, w2, 40, 'Top Tracks', S.top.kind == 'tracks', C, function() BR.set_top_kind('tracks') end)
  I.draw_opt_btn(g, pad + w2 + gap, 66, w2, 40, 'Top Artists', S.top.kind == 'artists', C, function() BR.set_top_kind('artists') end)

  -- Range toggle
  local w3 = math.floor((W - pad * 2 - gap * 2) / 3)
  for i, rg in ipairs(RANGES) do
    local rx = pad + (i - 1) * (w3 + gap)
    I.draw_opt_btn(g, rx, 114, w3, 38, rg[2], S.top.range == rg[1], C, function() BR.set_top_range(rg[1]) end)
  end

  -- Rich cards (3 per page)
  local list_y = 168
  local card_h = CARDS.CARD_H
  local row_stride = 176
  local items = S.top.items
  if S.top.loading then
    local msg = 'Loading top charts...'
    U.draw_text(g, math.floor((W - U.text_w(fm, msg)) / 2), 380, msg, fm, C.fg, false)
  elseif S.top.err ~= '' then
    local elines = U.wrap_lines(S.top.err, fs, W - 64, 4)
    local ey = 340
    for _k, ln in ipairs(elines) do
      U.draw_text(g, 32, ey, ln, fs, C.fg, false)
      ey = ey + s_lh + 6
    end
  elseif #items == 0 then
    local msg = 'No items returned.'
    U.draw_text(g, math.floor((W - U.text_w(fm, msg)) / 2), 380, msg, fm, C.fg, false)
  else
    local start_idx = (S.top.page - 1) * C_CFG.TOP_PER_PAGE + 1
    local is_tracks = (S.top.kind == 'tracks')

    for slot = 0, C_CFG.TOP_PER_PAGE - 1 do
      local idx = start_idx + slot
      local it = items[idx]
      if not it then break end
      local ry = list_y + slot * row_stride
      local next_it = (slot < C_CFG.TOP_PER_PAGE - 1) and items[idx + 1] or nil
      local active = is_top_active(it, is_tracks)
      local next_active = is_top_active(next_it, is_tracks)

      local title_str = '#' .. tostring(idx) .. '  ' .. (it.name or '')
      if is_tracks then
        local sub = (it.album_name and it.album_name ~= '') and ((it.artist or '') .. '  -  ' .. it.album_name) or (it.artist or '')
        local meta = (it.duration_ms or 0) > 0 and U.format_ms(it.duration_ms) or 'Top track'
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
        local sub = (it.genre and it.genre ~= '') and it.genre or 'Artist'
        CARDS.draw_card(g, W, C, ry, card_h, row_stride, {
          title = title_str,
          sub = sub,
          meta = 'Top 10 Songs & Albums',
          thumb_url = it.thumb_url,
          active = active,
          next_active = next_active,
          has_next = (next_it ~= nil),
          badge = 'PLAYING',
          on_tap = function() BR.open_artist(it.id, it.name, 'top') end,
        })
      end
    end
  end

  CARDS.draw_footer(g, W, H, C, S.top.page, BR.top_total_pages(), function() BR.step_top_page(-1) end, function() BR.step_top_page(1) end)
end

return M
