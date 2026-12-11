-- Settings screen: Font, Auto-Refresh, Album Covers, Cover Quality, Tools, and Wi-Fi Updater.
local C_CFG = require('config')
local S = require('state')
local U = require('util')
local I = require('icons')
local A = require('actions')
local UPD = require('updater')

local M = {}

function M.draw(g, W, H, C)
  S.clear_buttons()
  local fm = U.get_font('medium')
  local fs = U.get_font('small')
  local s_lh = U.line_h(fs, 20)

  -- Header (0..62)
  I.draw_back_chevron(g, 42, 32, C)
  S.add_button(14, 6, 72, 52, A.close_settings)

  local title = 'Settings'
  U.draw_text(g, math.floor((W - U.text_w(fm, title)) / 2), 20, title, fm, C.fg, true)
  g:line(20, 62, W - 20, 62, { line_width = 1, color = C.fg })

  local pad = 24
  local gap = 10
  local w2 = math.floor((W - pad * 2 - gap) / 2)

  -- 1. Font (80..180)
  U.draw_text(g, pad, 80, 'Font', fm, C.fg, true)
  I.draw_opt_btn(g, pad, 112, w2, 50, 'Custom TTF', S.prefs.font == 'ttf', C, function() A.set_font('ttf') end)
  I.draw_opt_btn(g, pad + w2 + gap, 112, w2, 50, 'System', S.prefs.font == 'sys', C, function() A.set_font('sys') end)
  g:line(pad, 180, W - pad, 180, { line_width = 1, color = C.fg })

  -- 2. Auto-Refresh (196..296)
  U.draw_text(g, pad, 196, 'Auto-Refresh', fm, C.fg, true)
  local cur_poll = tonumber(S.prefs.poll_sec)
  if cur_poll == nil then cur_poll = 15 end
  local n_polls = #C_CFG.POLL_CHOICES
  local pw = math.floor((W - pad * 2 - gap * (n_polls - 1)) / n_polls)
  for i = 1, n_polls do
    local sec = C_CFG.POLL_CHOICES[i]
    local lbl = (sec == 0) and 'Off' or (tostring(sec) .. 's')
    local bx = pad + (i - 1) * (pw + gap)
    I.draw_opt_btn(g, bx, 228, pw, 50, lbl, cur_poll == sec, C, function() A.set_poll_sec(sec) end)
  end
  g:line(pad, 296, W - pad, 296, { line_width = 1, color = C.fg })

  -- 3. Album Covers (312..412)
  U.draw_text(g, pad, 312, 'Album Covers', fm, C.fg, true)
  local show_c = (S.prefs.show_cover ~= false)
  I.draw_opt_btn(g, pad, 344, w2, 50, 'Show', show_c, C, function() A.set_show_cover(true) end)
  I.draw_opt_btn(g, pad + w2 + gap, 344, w2, 50, 'Hide', not show_c, C, function() A.set_show_cover(false) end)
  g:line(pad, 412, W - pad, 412, { line_width = 1, color = C.fg })

  -- 4. Cover Quality (428..528)
  U.draw_text(g, pad, 428, 'Cover Quality', fm, C.fg, true)
  local is_gray = (S.prefs.cover_mode ~= 'bw')
  I.draw_opt_btn(g, pad, 460, w2, 50, '4-Gray HQ', is_gray, C, function() A.set_cover_mode('gray') end)
  I.draw_opt_btn(g, pad + w2 + gap, 460, w2, 50, '1-Bit Fast', not is_gray, C, function() A.set_cover_mode('bw') end)
  g:line(pad, 528, W - pad, 528, { line_width = 1, color = C.fg })

  -- 5. Footer Tools (544..594)
  I.draw_opt_btn(g, pad, 544, w2, 50, 'Clear Ghosting', false, C, function()
    S.settings_msg = 'Screen refreshed.'
    U.refresh_ui('full')
  end)
  I.draw_opt_btn(g, pad + w2 + gap, 544, w2, 50, 'Reload Login', false, C, A.reload_login_from_settings)

  -- 6. Wi-Fi Updater (606..658)
  local upd = S.update
  local upd_lbl, upd_sel, upd_fn = 'Check for Update', false, UPD.check_update
  if upd.downloading then
    upd_lbl = 'Downloading v' .. upd.latest_ver .. '...'
    upd_fn = function() end
  elseif upd.checking then
    upd_lbl = 'Checking GitHub Releases...'
    upd_fn = function() end
  elseif upd.saved_path ~= '' then
    upd_lbl = 'Open / Install Update'
    upd_sel = true
    upd_fn = UPD.try_open_downloaded
  elseif upd.available then
    upd_lbl = 'Download Update v' .. upd.latest_ver
    upd_sel = true
    upd_fn = UPD.download_update
  end
  I.draw_opt_btn(g, pad, 606, W - pad * 2, 52, upd_lbl, upd_sel, C, upd_fn)

  -- Status feedback & version footer
  if S.settings_msg ~= '' then
    local lines = U.wrap_lines(S.settings_msg, fs, W - 44, 3)
    local sy = 670
    for _k, ln in ipairs(lines) do
      U.draw_text(g, math.floor((W - U.text_w(fs, ln)) / 2), sy, ln, fs, C.fg, false)
      sy = sy + s_lh + 4
    end
  end

  local ver = 'Spotify Remote v' .. C_CFG.VERSION
  U.draw_text(g, math.floor((W - U.text_w(fs, ver)) / 2), 758, ver, fs, C.fg, false)
end

return M
