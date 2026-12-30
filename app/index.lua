-- XTOS Licorice / Gancao lifecycle entrypoints (native multi-file XTApp).
local S = require('state')
local U = require('util')
local ST = require('storage')
local SP = require('spotify')
local A = require('actions')
local BR = require('browse')
local LY = require('lyrics')

local screen_setup = require('screens.setup')
local screen_player = require('screens.player')
local screen_playlists = require('screens.playlists')
local screen_devices = require('screens.devices')
local screen_settings = require('screens.settings')
local screen_hub = require('screens.hub')
local screen_tracklist = require('screens.tracklist')
local screen_search = require('screens.search')
local screen_top = require('screens.top')
local screen_artist = require('screens.artist')
local screen_lyrics = require('screens.lyrics')

function on_load(_c)
  pcall(function()
    S.leaving = false
    S.initial_sync_done = false
    S.first_draw_done = false
    ST.load_saved()
    if ST.has_creds() then
      local ok = pcall(function()
        ctx:after(120, function()
          pcall(function()
            if not S.leaving and ST.has_creds() then
              SP.fetch_state(nil, nil, true)
            end
          end)
        end)
      end)
      if not ok then SP.schedule_poll() end
    end
  end)
end

function on_draw(_c, g)
  if not g then return end
  local ok, e = pcall(function()
    if not S.first_draw_done then
      S.first_draw_done = true
      U.extend_budget()
    end
    local W, H = U.screen_size()
    local C = U.theme_palette()
    g:clear(0)

    if not ST.has_creds() then
      screen_setup.draw(g, W, H, C)
    elseif S.screen == 'playlists' then
      screen_playlists.draw(g, W, H, C)
    elseif S.screen == 'devices' then
      screen_devices.draw(g, W, H, C)
    elseif S.screen == 'settings' then
      screen_settings.draw(g, W, H, C)
    elseif S.screen == 'hub' then
      screen_hub.draw(g, W, H, C)
    elseif S.screen == 'tracklist' then
      screen_tracklist.draw(g, W, H, C)
    elseif S.screen == 'search' then
      screen_search.draw(g, W, H, C)
    elseif S.screen == 'top' then
      screen_top.draw(g, W, H, C)
    elseif S.screen == 'artist' then
      screen_artist.draw(g, W, H, C)
    elseif S.screen == 'lyrics' then
      screen_lyrics.draw(g, W, H, C)
    else
      screen_player.draw(g, W, H, C)
    end
    A.schedule_theme_cover_sync()
  end)
  if not ok then
    pcall(function()
      g:clear(0)
      g:text(20, 40, 'Draw error: ' .. tostring(e))
    end)
  end
end

local function step_active_list(d)
  if S.screen == 'playlists' then
    A.step_playlist_page(d)
  elseif S.screen == 'devices' then
    A.step_device_page(d)
  elseif S.screen == 'tracklist' then
    BR.step_list_page(d)
  elseif S.screen == 'search' or (S.screen == 'hub' and S.search.query ~= '') then
    BR.step_search_page(d)
  elseif S.screen == 'top' then
    BR.step_top_page(d)
  elseif S.screen == 'artist' then
    BR.step_artist_page(d)
  elseif S.screen == 'lyrics' then
    LY.step_lyrics_page(d)
  end
end

function on_input(_c, ev)
  local handled = true
  local ok, e = pcall(function()
    if type(ev) ~= 'table' then return end
    if ev.type == 'pointer' and ev.phase == 'up' then
      if S.screen ~= 'player' and S.screen ~= 'settings'
        and (S.screen ~= 'hub' or S.search.query ~= '')
        and (ev.gesture == 'swipe_left' or ev.gesture == 'swipe_right') then
        local d = (ev.gesture == 'swipe_left') and 1 or -1
        step_active_list(d)
        return
      end
      local x = tonumber(ev.x) or -1
      local y = tonumber(ev.y) or -1
      for _k, b in ipairs(S.buttons) do
        if x >= b.x and x < b.x + b.w and y >= b.y and y < b.y + b.h then
          b.fn(x, y)
          return
        end
      end
    elseif ev.type == 'key' then
      if ev.key == 'back' then
        if ev.phase == 'up' or ev.phase == nil then
          if S.screen == 'playlists' then
            A.close_playlists()
          elseif S.screen == 'devices' then
            A.close_devices()
          elseif S.screen == 'settings' then
            A.close_settings()
          elseif S.screen == 'hub' then
            if S.search.query ~= '' then
              BR.clear_search()
            else
              A.close_hub()
            end
          elseif S.screen == 'tracklist' then
            BR.close_tracklist()
          elseif S.screen == 'search' then
            BR.close_search()
          elseif S.screen == 'top' then
            BR.close_top()
          elseif S.screen == 'artist' then
            BR.close_artist()
          elseif S.screen == 'lyrics' then
            LY.close_lyrics()
          else
            A.cleanup_resources()
            handled = false
          end
        end
      elseif U.key_accepted(ev) then
        local d = U.side_key_dir(ev.key)
        if d ~= 0 then
          if S.screen == 'player' then
            A.do_skip(d < 0 and 'prev' or 'next')
          else
            step_active_list(d)
          end
        end
      end
    end
  end)
  if not ok then
    S.err_msg = 'Input error: ' .. tostring(e)
    U.refresh_ui()
  end
  return handled
end

function on_leave()
  pcall(A.cleanup_resources)
end
