-- Setup prompt screen shown before spotify.txt credentials are loaded.
local S = require('state')
local U = require('util')
local I = require('icons')
local A = require('actions')

local M = {}

function M.draw(g, W, H, C)
  S.clear_buttons()
  I.draw_home_icon(g, 44, 42, C)
  S.add_button(16, 12, 72, 60, A.do_exit)

  local fs = U.get_font('small')

  local card_x, card_y = 24, 86
  local card_w, card_h = W - 48, H - 230
  g:rect(card_x, card_y, card_w, card_h, { line_width = 2, radius = 16, color = C.fg })

  local fm = U.get_font('medium')
  local m_lh = U.line_h(fm, 24)
  local s_lh = U.line_h(fs, 20)
  local y = card_y + 24
  local inner_w = card_w - 40

  U.draw_text(g, card_x + 20, y, 'Spotify Setup Needed', fm, C.fg, true)
  y = y + m_lh + 16

  local steps = {
    '1. Run get_spotify_token.py on your computer to sign in and create spotify.txt.',
    '2. Connect this X4 Pro in USB mode and copy spotify.txt into:',
    '   ' .. U.files_dir() .. '/spotify.txt',
    '3. Disconnect USB, turn Wi-Fi on, and tap Refresh below.',
  }
  for _k, st in ipairs(steps) do
    local lines = U.wrap_lines(st, fs, inner_w)
    for _j, ln in ipairs(lines) do
      if y + s_lh < card_y + card_h - 48 then
        U.draw_text(g, card_x + 20, y, ln, fs, C.fg, false)
        y = y + s_lh + 4
      end
    end
    y = y + 8
  end

  if S.err_msg ~= '' then
    local elines = U.wrap_lines('Note: ' .. S.err_msg, fs, inner_w, 3)
    local ey = card_y + card_h - (#elines * (s_lh + 2)) - 14
    for _j, ln in ipairs(elines) do
      U.draw_text(g, card_x + 20, ey, ln, fs, C.fg, false)
      ey = ey + s_lh + 2
    end
  end

  local uy = H - 118
  local uw = math.floor((W - 60) / 2)
  g:rect(24, uy, uw, 80, { line_width = 3, radius = 14, color = C.fg })
  U.draw_text(g, 24 + math.floor((uw - U.text_w(fm, 'Refresh')) / 2), uy + 28, 'Refresh', fm, C.fg, true)
  S.add_button(24, uy, uw, 80, A.do_refresh)

  local ex = 24 + uw + 12
  g:rect(ex, uy, uw, 80, { line_width = 2, radius = 14, color = C.fg })
  U.draw_text(g, ex + math.floor((uw - U.text_w(fm, 'Exit')) / 2), uy + 28, 'Exit', fm, C.fg, false)
  S.add_button(ex, uy, uw, 80, A.do_exit)
end

return M
