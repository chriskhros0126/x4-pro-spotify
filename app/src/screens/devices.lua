-- Spotify Connect Device Selector screen.
local C_CFG = require('config')
local S = require('state')
local U = require('util')
local I = require('icons')
local A = require('actions')

local M = {}

function M.draw(g, W, H, C)
  S.clear_buttons()
  local fm = U.get_font('medium')
  local fs = U.get_font('small')
  local s_lh = U.line_h(fs, 20)

  -- Header: Back chevron, Title, Refresh icon
  I.draw_back_chevron(g, 42, 34, C)
  S.add_button(14, 8, 72, 52, A.close_devices)

  local title = 'Devices'
  U.draw_text(g, math.floor((W - U.text_w(fm, title)) / 2), 22, title, fm, C.fg, true)

  I.draw_refresh_icon(g, W - 44, 34, C)
  S.add_button(W - 82, 8, 66, 52, A.fetch_devices)

  g:line(20, 66, W - 20, 66, { line_width = 1, color = C.fg })

  local list_y = 76
  local row_h = 88
  if S.dev_loading and #S.devices == 0 then
    local msg = 'Looking for Spotify devices...'
    U.draw_text(g, math.floor((W - U.text_w(fm, msg)) / 2), 340, msg, fm, C.fg, false)
  elseif S.dev_err ~= '' then
    local elines = U.wrap_lines(S.dev_err, fs, W - 64, 4)
    local ey = 300
    for _k, ln in ipairs(elines) do
      U.draw_text(g, 32, ey, ln, fs, C.fg, false)
      ey = ey + s_lh + 6
    end
  elseif #S.devices == 0 then
    local msg = 'No Spotify devices found.'
    U.draw_text(g, math.floor((W - U.text_w(fm, msg)) / 2), 310, msg, fm, C.fg, true)
    local hint_lines = U.wrap_lines('Open Spotify on a phone, PC, or speaker, then tap Reload.', fs, W - 64, 3)
    local hy = 352
    for _k, ln in ipairs(hint_lines) do
      U.draw_text(g, math.floor((W - U.text_w(fs, ln)) / 2), hy, ln, fs, C.fg, false)
      hy = hy + s_lh + 4
    end
  else
    local start_idx = (S.dev_page - 1) * C_CFG.DEV_PER_PAGE + 1
    local text_x = 86
    local text_w_max = W - 114
    for slot = 0, C_CFG.DEV_PER_PAGE - 1 do
      local idx = start_idx + slot
      local dev = S.devices[idx]
      if not dev then break end
      local ry = list_y + slot * row_h
      local active = (dev.is_active == true)
      if active then
        g:rect(20, ry + 6, W - 40, row_h - 12, { line_width = 2, radius = 10, color = C.fg })
      end

      I.draw_device_type_icon(g, 52, ry + math.floor(row_h / 2), dev.type, C)

      local name_str = (active and '> ' or '') .. dev.name
      local name_fit = U.fit_single_line(fm, name_str, text_w_max)
      U.draw_text(g, text_x, ry + 16, name_fit, fm, C.fg, true)

      local meta = dev.type
      if dev.volume ~= nil then
        meta = meta .. '  |  ' .. tostring(dev.volume) .. '%'
      end
      if active then
        meta = meta .. '  |  Active'
      elseif dev.is_restricted then
        meta = meta .. '  |  Restricted'
      end
      local meta_fit = U.fit_single_line(fs, meta, text_w_max)
      U.draw_text(g, text_x, ry + 48, meta_fit, fs, C.fg, false)

      if not active and slot < C_CFG.DEV_PER_PAGE - 1 and S.devices[idx + 1] then
        g:line(24, ry + row_h, W - 24, ry + row_h, { line_width = 1, color = C.fg })
      end
      S.add_button(20, ry, W - 40, row_h, function() A.transfer_device(dev) end)
    end
  end

  -- Footer
  local fy = H - 74
  local btn_h = 52
  local total_p = A.device_total_pages()
  if total_p <= 1 then
    local bw = W - 220
    local bx = math.floor((W - bw) / 2)
    g:rect(bx, fy, bw, btn_h, { line_width = 2, radius = 10, color = C.fg })
    U.draw_text(g, bx + math.floor((bw - U.text_w(fs, 'Reload Devices')) / 2), fy + 16, 'Reload Devices', fs, C.fg, false)
    S.add_button(bx, fy, bw, btn_h, A.fetch_devices)
  else
    g:rect(20, fy, 96, btn_h, { line_width = S.dev_page > 1 and 2 or 1, radius = 10, color = C.fg })
    U.draw_text(g, 20 + math.floor((96 - U.text_w(fs, 'Prev')) / 2), fy + 16, 'Prev', fs, C.fg, false)
    S.add_button(20, fy, 96, btn_h, function() A.step_device_page(-1) end)

    local pg_lbl = tostring(S.dev_page) .. ' / ' .. tostring(total_p)
    U.draw_text(g, 124 + math.floor((112 - U.text_w(fs, pg_lbl)) / 2), fy + 16, pg_lbl, fs, C.fg, false)

    g:rect(244, fy, 108, btn_h, { line_width = 2, radius = 10, color = C.fg })
    U.draw_text(g, 244 + math.floor((108 - U.text_w(fs, 'Reload')) / 2), fy + 16, 'Reload', fs, C.fg, false)
    S.add_button(244, fy, 108, btn_h, A.fetch_devices)

    g:rect(W - 116, fy, 96, btn_h, { line_width = S.dev_page < total_p and 2 or 1, radius = 10, color = C.fg })
    U.draw_text(g, W - 116 + math.floor((96 - U.text_w(fs, 'Next')) / 2), fy + 16, 'Next', fs, C.fg, false)
    S.add_button(W - 116, fy, 96, btn_h, function() A.step_device_page(1) end)
  end
end

return M
