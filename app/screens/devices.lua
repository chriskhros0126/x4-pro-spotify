-- Spotify Connect Device Selector screen.
local C_CFG = require('config')
local S = require('state')
local U = require('util')
local I = require('icons')
local A = require('actions')
local CARDS = require('cards')

local M = {}

function M.draw(g, W, H, C)
  S.clear_buttons()
  local lw = C_CFG.ICON_LW
  local fm = U.get_font('medium')
  local fs = U.get_font('small')
  local s_lh = U.line_h(fs, 20)

  -- Header: Back chevron, Title, Refresh icon
  I.draw_back_chevron(g, 40, 34, C)
  S.add_button(14, 8, 68, 52, A.close_devices)

  local title = 'Devices'
  U.draw_text(g, math.floor((W - U.text_w(fm, title)) / 2), 22, title, fm, C.fg, true)

  I.draw_refresh_icon(g, W - 40, 34, C)
  S.add_button(W - 76, 8, 64, 56, A.fetch_devices)

  local list_y = 78
  local card_h = 114
  local row_stride = 124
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
    local text_w_max = W - 118
    for slot = 0, C_CFG.DEV_PER_PAGE - 1 do
      local idx = start_idx + slot
      local dev = S.devices[idx]
      if not dev then break end
      local ry = list_y + slot * row_stride
      local active = (dev.is_active == true)
      local next_dev = (slot < C_CFG.DEV_PER_PAGE - 1) and S.devices[idx + 1] or nil
      local next_active = (next_dev ~= nil and next_dev.is_active == true)

      if active then
        g:rect(20, ry, W - 40, card_h, { line_width = 3, radius = 12, color = C.fg })
        g:rect(24, ry + 4, W - 48, card_h - 8, { line_width = 1, radius = 9, color = C.fg })
        g:rect(22, ry + 6, 6, card_h - 12, { fill = true, radius = 3, color = C.fg })
      end

      I.draw_device_type_icon(g, 54, ry + math.floor(card_h / 2), dev.type, C)

      local meta = dev.type
      if dev.volume ~= nil then
        meta = meta .. '  |  ' .. tostring(dev.volume) .. '%'
      end
      if active then
        meta = meta .. '  |  Active'
      elseif dev.is_restricted then
        meta = meta .. '  |  Restricted'
      end

      if active then
        local badge = 'ACTIVE'
        local bw_pill = U.text_w(fs, badge) + 16
        g:rect(text_x, ry + 14, bw_pill, 24, { line_width = lw, radius = 6, color = C.fg })
        U.draw_text(g, text_x + 8, ry + 16, badge, fs, C.fg, true)

        U.draw_text(g, text_x, ry + 44, U.fit_single_line(fm, dev.name, text_w_max), fm, C.fg, true)
        U.draw_text(g, text_x, ry + 78, U.fit_single_line(fs, meta, text_w_max), fs, C.fg, true)
      else
        U.draw_text(g, text_x, ry + 26, U.fit_single_line(fm, dev.name, text_w_max), fm, C.fg, true)
        U.draw_text(g, text_x, ry + 66, U.fit_single_line(fs, meta, text_w_max), fs, C.fg, false)
      end

      if next_dev and not active and not next_active then
        local dy = ry + card_h + math.floor((row_stride - card_h) / 2)
        g:line(24, dy, W - 24, dy, { line_width = 1, color = C.fg })
      end
      S.add_button(20, ry, W - 40, card_h, function() A.transfer_device(dev) end)
    end
  end

  CARDS.draw_footer(g, W, H, C, S.dev_page, A.device_total_pages(), function() A.step_device_page(-1) end, function() A.step_device_page(1) end)
end

return M
