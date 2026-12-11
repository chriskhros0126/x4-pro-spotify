-- Vector icons, image drawing helper, and shared UI primitives.
local C_CFG = require('config')
local S = require('state')
local U = require('util')

local M = {}

function M.draw_home_icon(g, cx, cy, C)
  local lw = C_CFG.ICON_LW
  g:polyline({ cx - 13, cy - 1, cx, cy - 13, cx + 13, cy - 1 }, { line_width = lw, color = C.fg })
  g:polyline({ cx - 9, cy - 1, cx - 9, cy + 11, cx + 9, cy + 11, cx + 9, cy - 1 }, { line_width = lw, color = C.fg })
  g:polyline({ cx - 3, cy + 11, cx - 3, cy + 3, cx + 3, cy + 3, cx + 3, cy + 11 }, { line_width = lw, color = C.fg })
end

function M.draw_back_chevron(g, cx, cy, C)
  g:polyline({ cx + 6, cy - 11, cx - 6, cy, cx + 6, cy + 11 }, { line_width = C_CFG.ICON_LW, color = C.fg })
end

function M.draw_playlist_icon(g, cx, cy, C)
  local lw = C_CFG.ICON_LW
  g:line(cx - 13, cy - 8, cx + 12, cy - 8, { line_width = lw, color = C.fg })
  g:line(cx - 13, cy, cx + 12, cy, { line_width = lw, color = C.fg })
  g:line(cx - 13, cy + 8, cx - 2, cy + 8, { line_width = lw, color = C.fg })
  g:polyline({ cx + 3, cy + 3, cx + 13, cy + 8, cx + 3, cy + 13, cx + 3, cy + 3 }, { line_width = lw, color = C.fg })
end

function M.draw_refresh_icon(g, cx, cy, C)
  local r = 11
  local pts = {}
  local steps = 20
  local start_deg, end_deg = 30, 330
  for i = 0, steps do
    local rad = math.rad(start_deg + (end_deg - start_deg) * (i / steps))
    pts[#pts + 1] = math.floor(cx + r * math.cos(rad) + 0.5)
    pts[#pts + 1] = math.floor(cy + r * math.sin(rad) + 0.5)
  end
  g:polyline(pts, { line_width = C_CFG.ICON_LW, color = C.fg })
  local ex, ey = pts[#pts - 1], pts[#pts]
  g:polyline({ ex, ey - 6, ex, ey, ex - 6, ey }, { line_width = C_CFG.ICON_LW, color = C.fg })
end

function M.draw_eink_image(g, img, x, y, w, h)
  local use_gray = U.want_gray_cover()
  return pcall(function()
    local r, rerr = g:image(img, x, y, { w = w, h = h, gray = use_gray or nil })
    if r == nil and rerr and use_gray then
      g:image(img, x, y, { w = w, h = h })
    end
  end)
end

function M.draw_waveform_card(g, x, y, size, C)
  local inv = U.should_invert_cover()
  if inv then
    -- Under system Dark Mode, white outline + white bars invert cleanly to dark card + white bars
    g:rect(x, y, size, size, { line_width = 2, radius = 24, color = C.fg })
  else
    g:rect(x, y, size, size, { fill = true, radius = 24, color = C.fg })
  end
  local bars = { 26, 54, 42, 74, 34, 62, 86, 48, 28, 66, 94, 52, 36, 76, 44, 88, 58, 32, 70, 42, 60, 34, 22 }
  local count = #bars
  local span = math.floor(size * 0.72)
  local step = math.floor(span / (count - 1))
  local start_x = x + math.floor((size - step * (count - 1)) / 2)
  local mid_y = y + math.floor(size / 2)
  local bar_col = inv and C.fg or C.inv_fg
  for i = 1, count do
    local bx = start_x + (i - 1) * step
    local bh = bars[i]
    g:line(bx, mid_y - bh, bx, mid_y + bh, { line_width = 3, color = bar_col })
  end
end

function M.draw_shuffle_icon(g, cx, cy, active, C)
  local lw = C_CFG.ICON_LW
  g:polyline({ cx - 14, cy - 7, cx - 4, cy - 7, cx + 6, cy + 7, cx + 14, cy + 7 }, { line_width = lw, color = C.fg })
  g:polyline({ cx - 14, cy + 7, cx - 4, cy + 7, cx + 6, cy - 7, cx + 14, cy - 7 }, { line_width = lw, color = C.fg })
  g:polyline({ cx + 10, cy - 11, cx + 15, cy - 7, cx + 10, cy - 3 }, { line_width = lw, color = C.fg })
  g:polyline({ cx + 10, cy + 3, cx + 15, cy + 7, cx + 10, cy + 11 }, { line_width = lw, color = C.fg })
  if active then
    g:circle(cx, cy + 18, 3, { fill = true, color = C.fg })
  end
end

function M.draw_repeat_icon(g, cx, cy, state, C)
  local lw = C_CFG.ICON_LW
  g:polyline({ cx - 12, cy - 2, cx - 12, cy - 7, cx + 12, cy - 7 }, { line_width = lw, color = C.fg })
  g:polyline({ cx + 8, cy - 11, cx + 13, cy - 7, cx + 8, cy - 3 }, { line_width = lw, color = C.fg })
  g:polyline({ cx + 12, cy + 2, cx + 12, cy + 7, cx - 12, cy + 7 }, { line_width = lw, color = C.fg })
  g:polyline({ cx - 8, cy + 3, cx - 13, cy + 7, cx - 8, cy + 11 }, { line_width = lw, color = C.fg })
  if state == 'context' then
    g:circle(cx, cy + 18, 3, { fill = true, color = C.fg })
  elseif state == 'track' then
    local fs = U.get_font('small')
    U.draw_text(g, cx - 4, cy + 10, '1', fs, C.fg, false)
  end
end

function M.draw_prev_double(g, cx, cy, C)
  g:polygon({ cx - 17, cy, cx - 2, cy - 10, cx - 2, cy + 10 }, { fill = true, color = C.fg })
  g:polygon({ cx, cy, cx + 15, cy - 10, cx + 15, cy + 10 }, { fill = true, color = C.fg })
end

function M.draw_next_double(g, cx, cy, C)
  g:polygon({ cx - 15, cy - 10, cx, cy, cx - 15, cy + 10 }, { fill = true, color = C.fg })
  g:polygon({ cx + 2, cy - 10, cx + 17, cy, cx + 2, cy + 10 }, { fill = true, color = C.fg })
end

function M.draw_play_circle(g, cx, cy, playing, C)
  g:circle(cx, cy, 38, { fill = true, color = C.inv_bg })
  if playing then
    g:rect(cx - 10, cy - 12, 6, 24, { fill = true, color = C.inv_fg })
    g:rect(cx + 4, cy - 12, 6, 24, { fill = true, color = C.inv_fg })
  else
    g:polygon({ cx - 7, cy - 13, cx + 14, cy, cx - 7, cy + 13 }, { fill = true, color = C.inv_fg })
  end
end

function M.draw_speaker_icon(g, cx, cy, muted, C)
  local lw = C_CFG.ICON_LW
  g:polyline({
    cx - 10, cy - 4,
    cx - 5, cy - 4,
    cx + 1, cy - 10,
    cx + 1, cy + 10,
    cx - 5, cy + 4,
    cx - 10, cy + 4,
    cx - 10, cy - 4,
  }, { line_width = lw, color = C.fg })
  if muted then
    g:line(cx + 5, cy - 5, cx + 13, cy + 5, { line_width = lw, color = C.fg })
    g:line(cx + 13, cy - 5, cx + 5, cy + 5, { line_width = lw, color = C.fg })
  else
    g:arc(cx + 2, cy, 6, -42, 42, { line_width = lw, color = C.fg })
    g:arc(cx + 2, cy, 10, -45, 45, { line_width = lw, color = C.fg })
  end
end

function M.draw_search_icon(g, cx, cy, C, r)
  local lw = C_CFG.ICON_LW
  local rad = r or 7
  local k = math.floor(rad * 0.55)
  g:circle(cx - 2, cy - 2, rad, { line_width = lw, color = C.fg })
  g:line(cx + k, cy + k, cx + rad + 3, cy + rad + 3, { line_width = lw, color = C.fg })
end

function M.draw_pl_placeholder(g, x, y, size, C)
  local lw = C_CFG.ICON_LW
  g:rect(x, y, size, size, { line_width = lw, radius = 8, color = C.fg })
  local bx = x + math.floor(size * 0.24)
  local bw = math.floor(size * 0.50)
  local top_y = y + math.floor(size * 0.28)
  local bot_y = y + math.floor(size * 0.74)
  g:polyline({ bx, bot_y, bx + math.floor(bw * 0.45), top_y, bx + bw, bot_y, bx, bot_y }, { line_width = lw, color = C.fg })
  g:circle(x + math.floor(size * 0.74), y + math.floor(size * 0.28), 4, { line_width = lw, color = C.fg })
end

function M.draw_device_type_icon(g, cx, cy, dev_type, C)
  local lw = C_CFG.ICON_LW
  local t = tostring(dev_type or ''):lower()
  if t == 'computer' or t == 'tablet' or t == 'tv' then
    g:rect(cx - 15, cy - 12, 30, 20, { line_width = lw, radius = 3, color = C.fg })
    g:line(cx, cy + 8, cx, cy + 14, { line_width = lw, color = C.fg })
    g:line(cx - 9, cy + 14, cx + 9, cy + 14, { line_width = lw, color = C.fg })
  elseif t == 'smartphone' then
    g:rect(cx - 10, cy - 15, 20, 30, { line_width = lw, radius = 3, color = C.fg })
    g:circle(cx, cy + 10, 2, { fill = true, color = C.fg })
  else
    g:rect(cx - 11, cy - 15, 22, 30, { line_width = lw, radius = 4, color = C.fg })
    g:circle(cx, cy - 6, 3, { line_width = lw, color = C.fg })
    g:circle(cx, cy + 5, 6, { line_width = lw, color = C.fg })
  end
end

function M.draw_gear_icon(g, cx, cy, C)
  local lw = C_CFG.ICON_LW
  g:circle(cx, cy, 5, { line_width = lw, color = C.fg })
  g:circle(cx, cy, 10, { line_width = lw, color = C.fg })
  for i = 0, 7 do
    local rad = math.rad(i * 45)
    local x1 = math.floor(cx + 10 * math.cos(rad) + 0.5)
    local y1 = math.floor(cy + 10 * math.sin(rad) + 0.5)
    local x2 = math.floor(cx + 13 * math.cos(rad) + 0.5)
    local y2 = math.floor(cy + 13 * math.sin(rad) + 0.5)
    g:line(x1, y1, x2, y2, { line_width = lw, color = C.fg })
  end
end

function M.draw_dashed_rect(g, x, y, w, h, lw, dash, gap, col)
  local step = (dash or 7) + (gap or 5)
  local d = dash or 7
  local x2 = x + w
  local y2 = y + h
  local cx = x + 3
  while cx < x2 - 3 do
    local ex = math.min(cx + d, x2 - 3)
    g:line(cx, y, ex, y, { line_width = lw or 2, color = col })
    g:line(cx, y2, ex, y2, { line_width = lw or 2, color = col })
    cx = cx + step
  end
  local cy = y + 3
  while cy < y2 - 3 do
    local ey = math.min(cy + d, y2 - 3)
    g:line(x, cy, x, ey, { line_width = lw or 2, color = col })
    g:line(x2, cy, x2, ey, { line_width = lw or 2, color = col })
    cy = cy + step
  end
end

function M.draw_opt_btn(g, x, y, w, h, label, selected, C, fn)
  g:rect(x, y, w, h, { line_width = selected and 3 or 1, radius = 10, color = C.fg })
  if selected then
    g:rect(x + 4, y + 4, w - 8, h - 8, { line_width = 1, radius = 7, color = C.fg })
  end
  local fs = U.get_font('small')
  local sh = U.line_h(fs, 20)
  U.draw_text(g, x + math.floor((w - U.text_w(fs, label)) / 2), y + math.floor((h - sh) / 2), label, fs, C.fg, selected)
  S.add_button(x, y, w, h, fn)
end

function M.draw_lyrics_icon(g, cx, cy, C)
  local lw = C_CFG.ICON_LW
  g:circle(cx + 6, cy - 7, 6, { fill = true, color = C.fg })
  g:polygon({ cx - 2, cy - 3, cx + 3, cy + 2, cx - 5, cy + 8, cx - 8, cy + 5 }, { fill = true, color = C.fg })
  g:circle(cx - 6, cy + 6, 2, { fill = true, color = C.fg })
  g:polyline({
    cx - 7, cy + 7,
    cx - 10, cy + 10,
    cx - 8, cy + 13,
    cx - 5, cy + 11,
    cx - 2, cy + 10,
    cx - 1, cy + 13,
    cx - 4, cy + 15,
  }, { line_width = lw, color = C.fg })
end

function M.draw_more_icon(g, cx, cy, C)
  g:circle(cx - 9, cy, 2, { fill = true, color = C.fg })
  g:circle(cx, cy, 2, { fill = true, color = C.fg })
  g:circle(cx + 9, cy, 2, { fill = true, color = C.fg })
end

function M.draw_queue_icon(g, cx, cy, C)
  local lw = C_CFG.ICON_LW
  g:line(cx - 12, cy - 7, cx + 12, cy - 7, { line_width = lw, color = C.fg })
  g:line(cx - 12, cy, cx + 12, cy, { line_width = lw, color = C.fg })
  g:line(cx - 12, cy + 7, cx + 2, cy + 7, { line_width = lw, color = C.fg })
  g:line(cx + 6, cy + 7, cx + 12, cy + 7, { line_width = lw, color = C.fg })
  g:line(cx + 9, cy + 4, cx + 9, cy + 10, { line_width = lw, color = C.fg })
end

function M.draw_plus_icon(g, cx, cy, C)
  local lw = C_CFG.ICON_LW
  g:circle(cx, cy, 12, { line_width = lw, color = C.fg })
  g:line(cx - 6, cy, cx + 6, cy, { line_width = lw, color = C.fg })
  g:line(cx, cy - 6, cx, cy + 6, { line_width = lw, color = C.fg })
end

function M.draw_clock_icon(g, cx, cy, C)
  local lw = C_CFG.ICON_LW
  g:circle(cx, cy, 12, { line_width = lw, color = C.fg })
  g:polyline({ cx, cy - 7, cx, cy, cx + 5, cy + 3 }, { line_width = lw, color = C.fg })
end

function M.draw_star_icon(g, cx, cy, C)
  local lw = C_CFG.ICON_LW
  g:polyline({
    cx, cy - 12,
    cx + 4, cy - 4,
    cx + 12, cy - 3,
    cx + 6, cy + 3,
    cx + 7, cy + 11,
    cx, cy + 7,
    cx - 7, cy + 11,
    cx - 6, cy + 3,
    cx - 12, cy - 3,
    cx - 4, cy - 4,
    cx, cy - 12,
  }, { line_width = lw, color = C.fg })
end

function M.draw_album_icon(g, cx, cy, C)
  local lw = C_CFG.ICON_LW
  g:circle(cx, cy, 12, { line_width = lw, color = C.fg })
  g:circle(cx, cy, 4, { line_width = lw, color = C.fg })
end

function M.draw_artist_icon(g, cx, cy, C)
  local lw = C_CFG.ICON_LW
  g:circle(cx, cy - 5, 5, { line_width = lw, color = C.fg })
  g:arc(cx, cy + 11, 10, 200, 340, { line_width = lw, color = C.fg })
end

return M
