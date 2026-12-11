-- Lyrics screen: live LRC synchronized viewport + plain/manual paged fallback via LRCLIB.
local C_CFG = require('config')
local S = require('state')
local U = require('util')
local I = require('icons')
local LY = require('lyrics')

local M = {}

local PLAIN_PER_PAGE = 14

function M.draw(g, W, H, C)
  S.clear_buttons()
  local lw = C_CFG.ICON_LW
  local fm = U.get_font('medium')
  local fs = U.get_font('small')
  local s_lh = U.line_h(fs, 20)
  local m_lh = U.line_h(fm, 24)

  -- Header
  I.draw_back_chevron(g, 40, 32, C)
  S.add_button(14, 6, 68, 52, LY.close_lyrics)

  local raw_title = (S.lyrics.title ~= '' and S.lyrics.title) or (S.track.title ~= '' and S.track.title) or 'Lyrics'
  local title = U.fit_single_line(fm, raw_title, W - 180)
  U.draw_text(g, math.floor((W - U.text_w(fm, title)) / 2), 20, title, fm, C.fg, true)

  I.draw_refresh_icon(g, W - 40, 32, C)
  S.add_button(W - 76, 6, 64, 52, function() LY.fetch_lyrics(true) end)

  -- Artist + sync status & elapsed strip
  local artist_str = (S.lyrics.artist ~= '' and S.lyrics.artist) or (S.track.artist or '')
  local est = LY.estimated_progress_ms()
  local dur = tonumber(S.track.duration_ms) or 0
  local mode_lbl = S.lyrics.loading and 'LOADING'
    or (S.lyrics.instrumental and 'INSTRUMENTAL')
    or (S.lyrics.synced and (S.lyrics.manual and 'MANUAL' or 'SYNCED') or 'PLAIN')
  local right_info = mode_lbl .. (dur > 0 and ('  ' .. U.format_ms(est) .. '/' .. U.format_ms(dur)) or '')
  local rw = U.text_w(fs, right_info)
  U.draw_text(g, 24, 68, U.fit_single_line(fs, artist_str, math.max(80, W - rw - 58)), fs, C.fg, false)
  U.draw_text(g, W - 24 - rw, 68, right_info, fs, C.fg, true)

  g:line(20, 102, W - 20, 102, { line_width = 1, color = C.fg })

  -- Body
  if S.lyrics.loading then
    local msg = 'Fetching lyrics from LRCLIB...'
    U.draw_text(g, math.floor((W - U.text_w(fm, msg)) / 2), 360, msg, fm, C.fg, false)
  elseif S.lyrics.err ~= '' then
    local elines = U.wrap_lines(S.lyrics.err, fs, W - 64, 4)
    local ey = 330
    for _k, ln in ipairs(elines) do
      U.draw_text(g, math.floor((W - U.text_w(fs, ln)) / 2), ey, ln, fs, C.fg, false)
      ey = ey + s_lh + 6
    end
  elseif S.lyrics.instrumental then
    local msg = 'Instrumental Track'
    U.draw_text(g, math.floor((W - U.text_w(fm, msg)) / 2), 360, msg, fm, C.fg, true)
  elseif S.lyrics.synced and not S.lyrics.manual then
    local lines = S.lyrics.lines
    local cur = math.max(0, math.min(#lines, S.lyrics.cur_idx))
    local box_y = 330
    local cur_txt = (cur >= 1 and lines[cur]) and lines[cur].text or '...'
    local cur_wrapped = U.wrap_lines(cur_txt, fm, W - 76, 3)
    local box_h = math.max(58, #cur_wrapped * (m_lh + 4) + 24)
    box_y = 360 - math.floor(box_h / 2)

    -- Context lines above (up to 4)
    local y_up = box_y - 14
    for d = 1, 4 do
      local idx = cur - d
      if idx < 1 or y_up - s_lh < 114 then break end
      local wrapped = U.wrap_lines(lines[idx].text, fs, W - 64, 2)
      for wi = #wrapped, 1, -1 do
        y_up = y_up - (s_lh + 6)
        if y_up < 114 then break end
        local ln = wrapped[wi]
        U.draw_text(g, math.floor((W - U.text_w(fs, ln)) / 2), y_up, ln, fs, C.fg, false)
      end
      y_up = y_up - 8
    end

    -- Highlighted current lyric box (black outline + bold text)
    g:rect(22, box_y, W - 44, box_h, { line_width = lw, radius = 12, color = C.fg })
    local cy = box_y + math.floor((box_h - (#cur_wrapped * (m_lh + 4) - 4)) / 2)
    for _k, ln in ipairs(cur_wrapped) do
      U.draw_text(g, math.floor((W - U.text_w(fm, ln)) / 2), cy, ln, fm, C.fg, true)
      cy = cy + m_lh + 4
    end

    -- Upcoming lines below
    local y_dn = box_y + box_h + 18
    for idx = cur + 1, #lines do
      if y_dn + s_lh > 692 then break end
      local wrapped = U.wrap_lines(lines[idx].text, fs, W - 64, 2)
      for _k, ln in ipairs(wrapped) do
        if y_dn + s_lh > 692 then break end
        U.draw_text(g, math.floor((W - U.text_w(fs, ln)) / 2), y_dn, ln, fs, C.fg, false)
        y_dn = y_dn + s_lh + 6
      end
      y_dn = y_dn + 8
    end
  else
    -- Plain or Manual paged view
    local plines = S.lyrics.plain_lines
    if #plines == 0 then
      local msg = 'No lyrics available.'
      U.draw_text(g, math.floor((W - U.text_w(fm, msg)) / 2), 360, msg, fm, C.fg, false)
    else
      local start_i = (S.lyrics.page - 1) * PLAIN_PER_PAGE + 1
      local y = 122
      local step = math.floor((694 - 122) / PLAIN_PER_PAGE)
      for slot = 0, PLAIN_PER_PAGE - 1 do
        local ln = plines[start_i + slot]
        if not ln then break end
        U.draw_text(g, 24, y + slot * step, ln, fs, C.fg, false)
      end
    end
  end

  -- Footer: Prev | Follow/Sync/Reload | Next
  local fy = H - 82
  local btn_h = 60
  local tp = LY.plain_total_pages()
  local is_paged = (S.lyrics.manual or not S.lyrics.synced)
  local has_prev = (not is_paged) or (S.lyrics.page > 1)
  local has_next = (not is_paged) or (S.lyrics.page < tp)

  local bw = 114
  if has_prev then
    g:rect(20, fy, bw, btn_h, { line_width = lw, radius = 10, color = C.fg })
  else
    I.draw_dashed_rect(g, 20, fy, bw, btn_h, lw, 7, 5, C.fg)
  end
  U.draw_text(g, 20 + math.floor((bw - U.text_w(fs, 'Prev')) / 2), fy + math.floor((btn_h - s_lh) / 2), 'Prev', fs, C.fg, has_prev)
  S.add_button(20, fy, bw, btn_h, function() LY.step_lyrics_page(-1) end)

  local mw = W - 20 * 2 - bw * 2 - 24
  local mx = math.floor((W - mw) / 2)
  local mid_lbl = 'Reload'
  if S.lyrics.synced then
    mid_lbl = S.lyrics.manual and 'Sync Now' or 'Following'
  end
  g:rect(mx, fy, mw, btn_h, { line_width = lw, radius = 10, color = C.fg })
  U.draw_text(g, mx + math.floor((mw - U.text_w(fs, mid_lbl)) / 2), fy + math.floor((btn_h - s_lh) / 2), mid_lbl, fs, C.fg, true)
  S.add_button(mx, fy, mw, btn_h, LY.toggle_follow)

  local nx = W - 20 - bw
  if has_next then
    g:rect(nx, fy, bw, btn_h, { line_width = lw, radius = 10, color = C.fg })
  else
    I.draw_dashed_rect(g, nx, fy, bw, btn_h, lw, 7, 5, C.fg)
  end
  U.draw_text(g, nx + math.floor((bw - U.text_w(fs, 'Next')) / 2), fy + math.floor((btn_h - s_lh) / 2), 'Next', fs, C.fg, has_next)
  S.add_button(nx, fy, bw, btn_h, function() LY.step_lyrics_page(1) end)
end

return M
