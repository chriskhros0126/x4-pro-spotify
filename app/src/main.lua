-- XTOS Licorice lifecycle entrypoints (bundled into app/index.lua).
local S = require('state')
local U = require('util')
local ST = require('storage')
local SP = require('spotify')
local A = require('actions')

local screen_setup = require('screens.setup')
local screen_player = require('screens.player')
local screen_playlists = require('screens.playlists')
local screen_devices = require('screens.devices')
local screen_settings = require('screens.settings')

function on_load(_c)
  pcall(function()
    S.leaving = false
    S.initial_sync_done = false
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

function on_input(_c, ev)
  local handled = true
  local ok, e = pcall(function()
    if type(ev) ~= 'table' then return end
    if ev.type == 'pointer' and ev.phase == 'up' then
      if (S.screen == 'playlists' or S.screen == 'devices') and (ev.gesture == 'swipe_left' or ev.gesture == 'swipe_right') then
        local d = (ev.gesture == 'swipe_left') and 1 or -1
        if S.screen == 'playlists' then A.step_playlist_page(d) else A.step_device_page(d) end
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
          elseif S.screen == 'playlists' then
            A.step_playlist_page(d)
          elseif S.screen == 'devices' then
            A.step_device_page(d)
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
