-- Top Charts screen: Personal Top Tracks & Top Artists across 4 Weeks / 6 Months / All Time.
local C_CFG = require('config')
local S = require('state')
local U = require('util')
local I = require('icons')
local BR = require('browse')

local M = {}

local RANGES = {
  { 'short_term', '4 Weeks' },
  { 'medium_term', '6 Months' },
  { 'long_term', 'All Time' },
}

function M.draw(g, W, H, C)
  S.clear_buttons()
  local lw = C_CFG.ICON_LW
  local fm = U.get_font('medium')
  local fs = U.get_font('small')
  local s_lh = U.line_h(fs, 20)

  I.draw_back_chevron(g, 40, 32, C)
  S.add_button(14, 6, 68, 52, BR.close_top)

  local title = S.toast_msg ~= '' and U.fit_single_line(fs, S.toast_msg, W - 160) or 'Top Charts'
  local tfont = S.toast_msg ~= '' and fs or fm
  U.draw_text(g, math.floor((W - U.text_w(tfont, title)) / 2), 20, title, tfont, C.fg, S.toast_msg == '')

  I.draw_refresh_icon(g, W - 40, 32, C)
  S.add_button(W - 76, 6, 64, 52, BR.fetch_top)

  -- Kind toggle
  local pad, gap = 20, 10
  local w2 = math.floor((W - pad * 2 - gap) / 2)
  I.draw_opt_btn(g, pad, 66, w2, 42, 'Top Tracks', S.top.kind == 'tracks', C, function() BR.set_top_kind('tracks') end)
  I.draw_opt_btn(g, pad + w2 + gap, 66, w2, 42, 'Top Artists', S.top.kind == 'artists', C, function() BR.set_top_kind('artists') end)

  -- Range toggle
  local w3 = math.floor((W - pad * 2 - gap * 2) / 3)
  for i, rg in ipairs(RANGES) do
    local rx = pad + (i - 1) * (w3 + gap)
    I.draw_opt_btn(g, rx, 118, w3, 40, rg[2], S.top.range == rg[1], C, function() BR.set_top_range(rg[1]) end)
  end

  -- 5 Ranked Rows
  local list_y = 174
  local row_h = 104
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
    local text_w_max = is_tracks and (W - 114) or (W - 48)

    for slot = 0, C_CFG.TOP_PER_PAGE - 1 do
      local idx = start_idx + slot
      local it = items[idx]
      if not it then break end
      local ry = list_y + slot * row_h

      local head = '#' .. tostring(idx) .. '  ' .. (it.name or '')
      U.draw_text(g, 24, ry + 16, U.fit_single_line(fm, head, text_w_max), fm, C.fg, true)
      local sub = is_tracks
        and ((it.artist or '') .. ((it.duration_ms or 0) > 0 and ('  |  ' .. U.format_ms(it.duration_ms)) or ''))
        or ((it.genre and it.genre ~= '') and it.genre or 'Tap to view albums & tracks')
      U.draw_text(g, 24, ry + 56, U.fit_single_line(fs, sub, text_w_max), fs, C.fg, false)

      if is_tracks and (it.uri or '') ~= '' then
        local qx, qy, qw, qh = W - 76, ry + 28, 54, 46
        g:rect(qx, qy, qw, qh, { line_width = lw, radius = 8, color = C.fg })
        U.draw_text(g, qx + math.floor((qw - U.text_w(fs, '+Q')) / 2), qy + math.floor((qh - s_lh) / 2), '+Q', fs, C.fg, true)
        S.add_button(qx - 4, ry + 8, qw + 8, row_h - 16, function() BR.add_to_queue(it.uri, it.name) end)
        S.add_button(20, ry, W - 102, row_h, function() BR.play_uri(it.uri, it.name, nil, true) end)
      else
        S.add_button(20, ry, W - 40, row_h, function() BR.open_artist(it.id, it.name, 'top') end)
      end

      if slot < C_CFG.TOP_PER_PAGE - 1 and items[idx + 1] then
        g:line(24, ry + row_h, W - 24, ry + row_h, { line_width = 1, color = C.fg })
      end
    end
  end

  -- Footer Pagination
  local fy = H - 82
  local btn_w, btn_h = 132, 60
  local total_p = BR.top_total_pages()
  local has_prev = (S.top.page > 1)
  local has_next = (S.top.page < total_p)

  if has_prev then
    g:rect(20, fy, btn_w, btn_h, { line_width = lw, radius = 10, color = C.fg })
  else
    I.draw_dashed_rect(g, 20, fy, btn_w, btn_h, lw, 7, 5, C.fg)
  end
  U.draw_text(g, 20 + math.floor((btn_w - U.text_w(fs, 'Prev')) / 2), fy + math.floor((btn_h - s_lh) / 2), 'Prev', fs, C.fg, has_prev)
  S.add_button(20, fy, btn_w, btn_h, function() BR.step_top_page(-1) end)

  local pg_lbl = tostring(S.top.page) .. ' / ' .. tostring(total_p)
  U.draw_text(g, math.floor((W - U.text_w(fm, pg_lbl)) / 2), fy + math.floor((btn_h - U.line_h(fm, 24)) / 2), pg_lbl, fm, C.fg, true)

  local nx = W - 20 - btn_w
  if has_next then
    g:rect(nx, fy, btn_w, btn_h, { line_width = lw, radius = 10, color = C.fg })
  else
    I.draw_dashed_rect(g, nx, fy, btn_w, btn_h, lw, 7, 5, C.fg)
  end
  U.draw_text(g, nx + math.floor((btn_w - U.text_w(fs, 'Next')) / 2), fy + math.floor((btn_h - s_lh) / 2), 'Next', fs, C.fg, has_next)
  S.add_button(nx, fy, btn_w, btn_h, function() BR.step_top_page(1) end)
end

return M
