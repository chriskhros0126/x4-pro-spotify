-- Main Now Playing screen: top bar, hero cover, clickable title/artist/seek, Lyrics & More triggers.
local C_CFG = require('config')
local S = require('state')
local U = require('util')
local I = require('icons')
local A = require('actions')
local BR = require('browse')
local LY = require('lyrics')

local M = {}

function M.draw(g, W, H, C)
  S.clear_buttons()
  local lw = C_CFG.ICON_LW
  local fl = U.get_font('large')
  local fs = U.get_font('small')
  local s_lh = U.line_h(fs, 20)

  -- Group 1: Balanced Top Bar (Home + Settings on left, Device pill centered, Refresh + Playlists on right)
  local top_cy = 40
  I.draw_home_icon(g, 40, top_cy, C)
  S.add_button(12, 12, 54, 56, A.do_exit)

  I.draw_gear_icon(g, 92, top_cy, C)
  S.add_button(66, 12, 52, 56, A.open_settings)

  I.draw_refresh_icon(g, W - 92, top_cy, C)
  S.add_button(W - 118, 12, 52, 56, A.do_refresh)

  I.draw_playlist_icon(g, W - 40, top_cy, C)
  S.add_button(W - 66, 12, 54, 56, A.open_playlists)

  -- Center: strictly screen-centered Device Selector pill (or toast/status/error note)
  local center_max = W - 252
  local top_note = (S.toast_msg ~= '' and S.toast_msg)
    or (S.err_msg ~= '' and S.err_msg)
    or (not S.busy_silent and S.busy_label ~= '' and S.busy_label)
    or ''
  if top_note ~= '' then
    local fit_note = U.fit_single_line(fs, top_note, center_max)
    local nw = U.text_w(fs, fit_note)
    U.draw_text(g, math.floor((W - nw) / 2), 30, fit_note, fs, C.fg, false)
  else
    local dev_txt = (S.track.device ~= '' and S.track.device or 'Devices') .. ' v'
    local pill_lbl = U.fit_single_line(fs, dev_txt, center_max - 20)
    local pw = math.min(center_max, math.max(96, U.text_w(fs, pill_lbl) + 24))
    local px = math.floor((W - pw) / 2)
    g:rect(px, 22, pw, 36, { line_width = lw, radius = 10, color = C.fg })
    U.draw_text(g, px + math.floor((pw - U.text_w(fs, pill_lbl)) / 2), 30, pill_lbl, fs, C.fg, false)
  end
  S.add_button(120, 12, W - 240, 56, A.open_devices)

  -- Group 2: Now Playing (Hero Cover + Title/Artist + Lyrics/More + Seekable Progress Bar)
  local art_size = U.cover_box_size()
  local art_x = math.floor((W - art_size) / 2)
  local art_y = 82
  local cur_cover = U.active_cover_img()
  if cur_cover then
    local ok_img = I.draw_eink_image(g, cur_cover, art_x, art_y, art_size, art_size)
    if ok_img then
      g:rect(art_x - 1, art_y - 1, art_size + 2, art_size + 2, { line_width = lw, color = C.fg })
    else
      I.draw_waveform_card(g, art_x, art_y, art_size, C)
    end
  else
    I.draw_waveform_card(g, art_x, art_y, art_size, C)
  end
  S.add_button(art_x, art_y, art_size, art_size, A.do_refresh)

  local tx = 36
  local max_tw = W - 168
  local title_txt = U.fit_single_line(fl, S.track.title ~= '' and S.track.title or 'Tap Refresh', max_tw)
  U.draw_text(g, tx, 472, title_txt, fl, C.fg, true)
  if (S.track.album_id or '') ~= '' then
    S.add_button(tx, 466, max_tw, 38, function()
      BR.open_album_tracks(S.track.album_id, S.track.album_name, 'player')
    end)
  end

  local artist_raw = S.track.artist ~= '' and S.track.artist or ' '
  local artist_txt = U.fit_single_line(fs, artist_raw, max_tw)
  U.draw_text(g, tx, 510, artist_txt, fs, C.fg, false)
  if (S.track.artist_id or '') ~= '' or (S.track.artist_name or '') ~= '' then
    S.add_button(tx, 504, max_tw, 32, function()
      BR.open_artist(S.track.artist_id, S.track.artist_name, 'player')
    end)
  end

  I.draw_lyrics_icon(g, W - 96, 498, C)
  S.add_button(W - 122, 468, 52, 64, LY.open_lyrics)

  I.draw_more_icon(g, W - 44, 498, C)
  S.add_button(W - 70, 468, 54, 64, A.open_hub)

  -- Tappable seek progress bar + timestamps
  local bar_x = 36
  local bar_w = W - 72
  local bar_y = 552
  local dur = tonumber(S.track.duration_ms) or 0
  local prog = tonumber(S.track.progress_ms) or 0
  local ratio = 0
  if dur > 0 then
    ratio = math.max(0, math.min(1, prog / dur))
  end
  local thumb_x = bar_x + math.floor(bar_w * ratio)
  g:line(bar_x, bar_y, bar_x + bar_w, bar_y, { line_width = lw, color = C.fg })
  if thumb_x > bar_x then
    g:line(bar_x, bar_y, thumb_x, bar_y, { line_width = 4, color = C.fg })
  end
  g:circle(thumb_x, bar_y, 6, { fill = true, color = C.fg })
  if dur > 0 then
    local t_left = U.format_ms(prog)
    local t_right = U.format_ms(dur)
    U.draw_text(g, bar_x, 564, t_left, fs, C.fg, false)
    U.draw_text(g, bar_x + bar_w - U.text_w(fs, t_right), 564, t_right, fs, C.fg, false)
    S.add_button(bar_x - 8, bar_y - 18, bar_w + 16, 42, function(tap_x)
      local frac = math.max(0, math.min(1, (tap_x - bar_x) / bar_w))
      A.do_seek(math.floor(dur * frac))
    end)
  end

  -- Group 3: Playback Transport (Shuffle, Prev, Play/Pause, Next, Repeat)
  local cy = 634
  I.draw_shuffle_icon(g, 58, cy, S.track.shuffle_state == true, C)
  S.add_button(24, 594, 68, 80, A.do_shuffle)

  I.draw_prev_double(g, 148, cy, C)
  S.add_button(104, 594, 80, 80, function() A.do_skip('prev') end)

  local pcx = math.floor(W / 2)
  I.draw_play_circle(g, pcx, cy, S.track.is_playing == true, C)
  S.add_button(pcx - 42, cy - 40, 84, 80, A.do_play_pause)

  I.draw_next_double(g, W - 148, cy, C)
  S.add_button(W - 184, 594, 80, 80, function() A.do_skip('next') end)

  I.draw_repeat_icon(g, W - 58, cy, S.track.repeat_state or 'off', C)
  S.add_button(W - 92, 594, 68, 80, A.do_repeat)

  -- Group 4: Volume Controls (Circular Mute + Enlarged 54x54 '-' / '+' + 10-Box Segmented Meter)
  local vol = tonumber(S.track.volume)
  local vcy = 748
  local btn_sz = 54
  local mute_cx = 49

  g:circle(mute_cx, vcy, 27, { line_width = lw, color = C.fg })
  I.draw_speaker_icon(g, mute_cx, vcy, vol == 0, C)
  S.add_button(mute_cx - 30, vcy - 30, 60, 60, A.toggle_mute)

  local minus_x = 90
  local plus_x = W - 22 - btn_sz
  g:rect(minus_x, vcy - 27, btn_sz, btn_sz, { line_width = lw, radius = 10, color = C.fg })
  g:line(minus_x + 17, vcy, minus_x + btn_sz - 17, vcy, { line_width = lw, color = C.fg })
  S.add_button(minus_x - 4, vcy - 30, btn_sz + 8, btn_sz + 6, function() A.step_volume(-C_CFG.VOL_STEP) end)

  local bw = 18
  local bgap = 5
  local boxes_w = 10 * bw + 9 * bgap
  local span_x = minus_x + btn_sz
  local sx = span_x + math.floor(((plus_x - span_x) - boxes_w) / 2)
  local bh = 30
  local by = vcy - 14
  local filled_cnt = (vol and vol > 0) and math.max(1, math.min(10, math.ceil(vol / C_CFG.VOL_STEP))) or 0

  for i = 1, 10 do
    local bx = sx + (i - 1) * (bw + bgap)
    if i <= filled_cnt then
      g:rect(bx, by, bw, bh, { fill = true, color = C.fg })
    else
      g:rect(bx, by, bw, bh, { line_width = 1, color = C.fg })
    end
  end

  local lbl_y = by - s_lh - 4
  if vol ~= nil then
    local vlbl = tostring(vol)
    local vlw = U.text_w(fs, vlbl)
    local target_box = (filled_cnt > 0) and filled_cnt or 1
    local anchor_cx = sx + (target_box - 1) * (bw + bgap) + math.floor(bw / 2)
    local vx = math.max(sx, math.min(sx + boxes_w - vlw, anchor_cx - math.floor(vlw / 2)))
    U.draw_text(g, vx, lbl_y, vlbl, fs, C.fg, false)
  else
    local dash_lbl = '--'
    U.draw_text(g, sx + math.floor((boxes_w - U.text_w(fs, dash_lbl)) / 2), lbl_y, dash_lbl, fs, C.fg, false)
  end

  S.add_button(sx - 6, vcy - 28, boxes_w + 12, 58, function(tap_x)
    local idx = math.max(1, math.min(10, math.floor((tap_x - sx) / (bw + bgap)) + 1))
    A.adjust_volume_to(idx * C_CFG.VOL_STEP)
  end)

  g:rect(plus_x, vcy - 27, btn_sz, btn_sz, { line_width = lw, radius = 10, color = C.fg })
  g:line(plus_x + 17, vcy, plus_x + btn_sz - 17, vcy, { line_width = lw, color = C.fg })
  g:line(plus_x + math.floor(btn_sz / 2), vcy - 10, plus_x + math.floor(btn_sz / 2), vcy + 10, { line_width = lw, color = C.fg })
  S.add_button(plus_x - 4, vcy - 30, btn_sz + 8, btn_sz + 6, function() A.step_volume(C_CFG.VOL_STEP) end)
end

return M
