-- Explore / More Hub screen: 2x4 grid linking Queue, Search, Add to Playlist, Recent, Top, Album, Artist, Lyrics.
local C_CFG = require('config')
local S = require('state')
local U = require('util')
local I = require('icons')
local A = require('actions')
local BR = require('browse')
local LY = require('lyrics')

local M = {}

local function draw_card(g, x, y, w, h, title, sub, icon_fn, C, fm, fs, fn)
  g:rect(x, y, w, h, { line_width = C_CFG.ICON_LW, radius = 12, color = C.fg })
  icon_fn(g, x + math.floor(w / 2), y + 40, C)
  local tfit = U.fit_single_line(fm, title, w - 20)
  U.draw_text(g, x + math.floor((w - U.text_w(fm, tfit)) / 2), y + 72, tfit, fm, C.fg, true)
  if sub and sub ~= '' then
    local sfit = U.fit_single_line(fs, sub, w - 20)
    U.draw_text(g, x + math.floor((w - U.text_w(fs, sfit)) / 2), y + 106, sfit, fs, C.fg, false)
  end
  S.add_button(x, y, w, h, fn)
end

function M.draw(g, W, H, C)
  S.clear_buttons()
  local fm = U.get_font('medium')
  local fs = U.get_font('small')

  I.draw_back_chevron(g, 40, 32, C)
  S.add_button(14, 6, 72, 52, A.close_hub)

  local title = 'Explore'
  U.draw_text(g, math.floor((W - U.text_w(fm, title)) / 2), 20, title, fm, C.fg, true)
  g:line(20, 62, W - 20, 62, { line_width = 1, color = C.fg })

  local cards = {
    { 'Up Next', 'Playback queue', I.draw_queue_icon, function() BR.open_queue('hub') end },
    { 'Search', 'Tracks, artists...', I.draw_search_icon, BR.open_search },
    { 'Add Track', 'Save to playlist', I.draw_plus_icon, BR.open_add_to_playlist },
    { 'Recent', 'Last 25 tracks', I.draw_clock_icon, function() BR.open_recent('hub') end },
    { 'Top Charts', 'Your favorites', I.draw_star_icon, BR.open_top },
    { 'Album', (S.track.album_name ~= '' and S.track.album_name or 'Current album'), I.draw_album_icon, function()
      BR.open_album_tracks(S.track.album_id, S.track.album_name, 'hub')
    end },
    { 'Artist', (S.track.artist_name ~= '' and S.track.artist_name or 'Current artist'), I.draw_artist_icon, function()
      BR.open_artist(S.track.artist_id, S.track.artist_name, 'hub')
    end },
    { 'Lyrics', 'Synced lyrics', I.draw_lyrics_icon, LY.open_lyrics },
  }

  local pad = 20
  local gap = 14
  local cw = math.floor((W - pad * 2 - gap) / 2)
  local ch = 146
  local y0 = 80
  for i, c in ipairs(cards) do
    local row = math.floor((i - 1) / 2)
    local col = (i - 1) % 2
    local cx = pad + col * (cw + gap)
    local cy = y0 + row * (ch + gap)
    draw_card(g, cx, cy, cw, ch, c[1], c[2], c[3], C, fm, fs, c[4])
  end

  local note = (S.toast_msg ~= '' and S.toast_msg) or (S.track.title ~= '' and ('Now: ' .. S.track.title) or '')
  if note ~= '' then
    local nfit = U.fit_single_line(fs, note, W - 40)
    U.draw_text(g, math.floor((W - U.text_w(fs, nfit)) / 2), H - 44, nfit, fs, C.fg, false)
  end
end

return M
