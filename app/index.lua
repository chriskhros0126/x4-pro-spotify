-- AUTO-GENERATED FILE: do not edit app/index.lua directly.
-- Edit the modular Lua files under app/src/ and run:
--   python tools/bundle.py app/src -o app/index.lua
-- (or run tools/pack.py, which bundles app/src/ automatically).

local __mods = {}
local __cache = {}
local function require(name)
  local c = __cache[name]
  if c ~= nil then return c end
  local fn = __mods[name]
  if not fn then error('module not found: ' .. tostring(name)) end
  __mods[name] = nil
  local res = fn()
  if res == nil then res = true end
  __cache[name] = res
  return res
end
__mods['actions'] = function()
-- >>> src/actions.lua
-- User interaction handlers, playlists, devices, playback controls, and settings actions.
local C_CFG = require('config')
local S = require('state')
local U = require('util')
local ST = require('storage')
local SP = require('spotify')

local M = {}

function M.filtered_playlists()
  if S.pl_query == '' then return S.playlists end
  local q = S.pl_query:lower()
  local out = {}
  for _k, pl in ipairs(S.playlists) do
    if pl.name:lower():find(q, 1, true)
      or (pl.desc and pl.desc:lower():find(q, 1, true))
      or (pl.owner and pl.owner:lower():find(q, 1, true)) then
      out[#out + 1] = pl
    end
  end
  return out
end

function M.pump_thumb_queue(tseq, any_loaded)
  if S.leaving or S.screen ~= 'playlists' or tseq ~= S.pl_thumb_seq then
    if S.busy and S.busy_silent then SP.finish_busy(nil, false) end
    return
  end
  local it = table.remove(S.pl_thumb_queue, 1)
  if not it then
    if S.busy and S.busy_silent then
      SP.finish_busy(nil, any_loaded)
    elseif any_loaded then
      U.refresh_ui()
    end
    return
  end
  S.req_seq = S.req_seq + 1
  local seq = S.req_seq
  S.busy = true
  S.busy_silent = true
  S.busy_label = ''
  U.keep_wifi(C_CFG.WIFI_KEEP_MS)
  SP.net_send(seq, {
    url = SP.cover_request_url(it.thumb_url, 124),
    method = 'GET',
    headers = { ['Accept'] = 'image/jpeg', ['User-Agent'] = 'Mozilla/5.0 (Xteink Spotify Remote)' },
  }, function(resp)
    if S.leaving or S.screen ~= 'playlists' or tseq ~= S.pl_thumb_seq then return end
    if resp and resp.ok and tonumber(resp.status) == 200 and type(resp.body) == 'string' and #resp.body > 0 then
      local img = U.decode_image(resp.body, 256)
      if img then
        if S.pl_thumbs[it.uri] then
          local old = S.pl_thumbs[it.uri]
          S.pl_thumbs[it.uri] = nil
          pcall(function() old:release() end)
        end
        S.pl_thumbs[it.uri] = img
        any_loaded = true
      end
    end
    M.pump_thumb_queue(tseq, any_loaded)
  end)
end

function M.load_visible_thumbs()
  S.pl_thumb_seq = S.pl_thumb_seq + 1
  local tseq = S.pl_thumb_seq
  S.pl_thumb_queue = {}
  if S.prefs.show_cover == false then
    U.release_pl_thumbs(nil)
    return
  end
  local cur_inv = U.should_invert_cover()
  if S.pl_thumbs_inv ~= nil and S.pl_thumbs_inv ~= cur_inv then
    U.release_pl_thumbs(nil)
  end
  S.pl_thumbs_inv = cur_inv
  if S.leaving or S.screen ~= 'playlists' or (S.busy and not S.busy_silent) then return end

  local list = M.filtered_playlists()
  local start_idx = (S.pl_page - 1) * C_CFG.PL_PER_PAGE + 1
  local keep = {}
  for slot = 0, C_CFG.PL_PER_PAGE - 1 do
    local pl = list[start_idx + slot]
    if not pl then break end
    keep[pl.uri] = true
    if pl.thumb_url ~= '' and not S.pl_thumbs[pl.uri] then
      S.pl_thumb_queue[#S.pl_thumb_queue + 1] = pl
    end
  end
  U.release_pl_thumbs(keep)
  if #S.pl_thumb_queue > 0 then
    M.pump_thumb_queue(tseq, false)
  elseif S.busy and S.busy_silent then
    U.cancel_active_job()
    SP.finish_busy(nil, false)
  end
end

function M.fetch_playlists(offset, append)
  if not ST.has_creds() then
    S.pl_err = 'Set up spotify.txt first.'
    U.refresh_ui()
    return
  end
  S.pl_thumb_seq = S.pl_thumb_seq + 1
  S.pl_thumb_queue = {}
  S.req_seq = S.req_seq + 1
  local seq = S.req_seq
  S.pl_loading = true
  S.pl_err = ''
  S.busy = true
  S.busy_silent = false
  S.busy_label = 'Loading playlists...'
  U.keep_wifi(C_CFG.WIFI_KEEP_MS)
  U.refresh_ui()

  local path = '/v1/me/playlists?limit=' .. tostring(C_CFG.PL_BATCH) .. '&offset=' .. tostring(offset or 0)
  SP.spotify_call(seq, 'GET', path, nil, false, function(resp, st)
    S.pl_loading = false
    if st ~= 200 then
      S.pl_err = SP.parse_spotify_error(resp, 'playlists')
      SP.finish_busy(nil, true)
      return
    end
    local d = U.json_decode(resp.body)
    if type(d) ~= 'table' or type(d.items) ~= 'table' then
      S.pl_err = 'Could not read playlists.'
      SP.finish_busy(nil, true)
      return
    end
    if not append then
      U.release_pl_thumbs(nil)
      S.playlists = {}
    end
    for _k, pl in ipairs(d.items) do
      if type(pl) == 'table' and type(pl.uri) == 'string' and type(pl.name) == 'string' then
        local total = 0
        if type(pl.tracks) == 'table' and tonumber(pl.tracks.total) then
          total = math.floor(tonumber(pl.tracks.total))
        elseif type(pl.items) == 'table' and tonumber(pl.items.total) then
          total = math.floor(tonumber(pl.items.total))
        end
        local owner = (type(pl.owner) == 'table' and type(pl.owner.display_name) == 'string') and pl.owner.display_name or ''
        S.playlists[#S.playlists + 1] = {
          id = tostring(pl.id or ''),
          name = pl.name,
          uri = pl.uri,
          total = total,
          desc = U.clean_html(pl.description or ''),
          owner = owner,
          thumb_url = SP.pick_thumb_url(pl.images),
        }
      end
    end
    S.pl_total = math.floor(tonumber(d.total) or #S.playlists)
    if S.pl_total > C_CFG.PL_MAX_CACHE and #S.playlists >= C_CFG.PL_MAX_CACHE then
      S.pl_total = #S.playlists
    end
    SP.finish_busy(nil, true)
    M.load_visible_thumbs()
  end)
end

function M.close_playlists()
  S.pl_thumb_seq = S.pl_thumb_seq + 1
  S.pl_thumb_queue = {}
  U.release_pl_thumbs(nil)
  S.screen = 'player'
  U.refresh_ui()
end

function M.open_playlists()
  if not ST.has_creds() then
    S.err_msg = 'Put spotify.txt in ' .. U.files_dir() .. ' first.'
    U.refresh_ui()
    return
  end
  S.screen = 'playlists'
  if #S.playlists == 0 then
    S.pl_page = 1
    M.fetch_playlists(0, false)
  else
    U.refresh_ui()
    M.load_visible_thumbs()
  end
end

function M.open_playlist_search()
  if not (ctx.input and ctx.input.text) then return end
  pcall(function()
    ctx.input:text({ title = 'Search playlists', text = S.pl_query, max_bytes = 64 }, function(_c, s)
      pcall(function()
        if type(s) == 'string' then
          S.pl_query = U.trim_val(s)
          S.pl_page = 1
          U.refresh_ui()
          M.load_visible_thumbs()
        end
      end)
    end)
  end)
end

function M.play_playlist(pl)
  if S.busy and not S.busy_silent then return end
  S.pl_thumb_seq = S.pl_thumb_seq + 1
  S.pl_thumb_queue = {}
  U.release_pl_thumbs(nil)
  S.screen = 'player'
  S.req_seq = S.req_seq + 1
  local seq = S.req_seq
  S.busy = true
  S.busy_silent = true
  S.busy_label = ''
  S.err_msg = ''
  S.track.context_uri = pl.uri
  U.keep_wifi(C_CFG.WIFI_KEEP_MS)
  U.refresh_ui()

  local payload = U.json_encode({ context_uri = pl.uri }) or ('{"context_uri":"' .. pl.uri .. '"}')
  SP.spotify_call(seq, 'PUT', '/v1/me/player/play', payload, false, function(resp, st)
    if st >= 200 and st < 300 then
      S.track.is_playing = true
      ST.save_track()
      SP.schedule_follow_up(seq, 700, nil, true)
    else
      SP.finish_busy(SP.parse_spotify_error(resp), true)
    end
  end)
end

function M.playlist_total_pages()
  local list = M.filtered_playlists()
  local count = (S.pl_query ~= '') and #list or math.max(#S.playlists, S.pl_total)
  return math.max(1, math.ceil(count / C_CFG.PL_PER_PAGE))
end

function M.step_playlist_page(delta)
  if S.pl_loading then return end
  local target = S.pl_page + delta
  local maxp = M.playlist_total_pages()
  if target < 1 or target > maxp then return end
  S.pl_page = target
  local needed_last = S.pl_page * C_CFG.PL_PER_PAGE
  if S.pl_query == '' and needed_last > #S.playlists and #S.playlists < S.pl_total then
    M.fetch_playlists(#S.playlists, true)
  else
    U.refresh_ui()
    M.load_visible_thumbs()
  end
end

function M.device_total_pages()
  return math.max(1, math.ceil(#S.devices / C_CFG.DEV_PER_PAGE))
end

function M.step_device_page(delta)
  if S.dev_loading then return end
  local target = S.dev_page + delta
  local maxp = M.device_total_pages()
  if target < 1 or target > maxp then return end
  S.dev_page = target
  U.refresh_ui()
end

function M.fetch_devices()
  if S.busy and not S.busy_silent then return end
  if not ST.has_creds() then
    S.dev_err = 'Set up spotify.txt first.'
    U.refresh_ui()
    return
  end
  S.req_seq = S.req_seq + 1
  local seq = S.req_seq
  S.dev_loading = true
  S.dev_err = ''
  S.busy = true
  S.busy_silent = false
  S.busy_label = 'Loading devices...'
  U.keep_wifi(C_CFG.WIFI_KEEP_MS)
  U.refresh_ui()

  SP.spotify_call(seq, 'GET', '/v1/me/player/devices', nil, false, function(resp, st)
    S.dev_loading = false
    if st ~= 200 then
      S.dev_err = SP.parse_spotify_error(resp)
      SP.finish_busy(nil, true)
      return
    end
    local d = U.json_decode(resp.body)
    if type(d) ~= 'table' or type(d.devices) ~= 'table' then
      S.dev_err = 'Could not read devices.'
      SP.finish_busy(nil, true)
      return
    end
    S.devices = {}
    for _k, dv in ipairs(d.devices) do
      if type(dv) == 'table' and type(dv.name) == 'string' then
        S.devices[#S.devices + 1] = {
          id = tostring(dv.id or ''),
          name = dv.name,
          type = tostring(dv.type or 'Device'),
          is_active = (dv.is_active == true),
          is_restricted = (dv.is_restricted == true),
          volume = tonumber(dv.volume_percent) and math.max(0, math.min(100, math.floor(tonumber(dv.volume_percent)))) or nil,
        }
      end
    end
    S.dev_page = 1
    SP.finish_busy(nil, true)
  end)
end

function M.open_devices()
  if not ST.has_creds() then
    S.err_msg = 'Put spotify.txt in ' .. U.files_dir() .. ' first.'
    U.refresh_ui()
    return
  end
  S.screen = 'devices'
  S.dev_page = 1
  M.fetch_devices()
end

function M.close_devices()
  S.screen = 'player'
  U.refresh_ui()
end

function M.transfer_device(dev)
  if S.busy and not S.busy_silent then return end
  if dev.is_restricted then
    S.dev_err = 'This device cannot be controlled remotely.'
    U.refresh_ui()
    return
  end
  if dev.id == '' then
    S.dev_err = 'Device has no selectable ID.'
    U.refresh_ui()
    return
  end
  S.screen = 'player'
  S.req_seq = S.req_seq + 1
  local seq = S.req_seq
  S.busy = true
  S.busy_silent = true
  S.busy_label = ''
  S.err_msg = ''
  S.track.device = dev.name
  S.track.device_id = dev.id
  if dev.volume ~= nil then
    S.track.volume = dev.volume
    if dev.volume > 0 then S.last_nonzero_vol = dev.volume end
  end
  U.keep_wifi(C_CFG.WIFI_KEEP_MS)
  U.refresh_ui()

  local payload = U.json_encode({ device_ids = { dev.id }, play = (S.track.is_playing == true) })
    or ('{"device_ids":["' .. dev.id .. '"],"play":' .. tostring(S.track.is_playing == true) .. '}')
  SP.spotify_call(seq, 'PUT', '/v1/me/player', payload, false, function(resp, st)
    if st >= 200 and st < 300 then
      ST.save_track()
      SP.schedule_follow_up(seq, 700, nil, true)
    else
      SP.finish_busy(SP.parse_spotify_error(resp), true)
    end
  end)
end

function M.do_refresh()
  if S.busy and not S.busy_silent then return end
  local imported, problem = ST.import_creds_file()
  if problem then
    S.err_msg = problem
    U.refresh_ui()
    return
  end
  if not ST.has_creds() then
    S.err_msg = 'Put spotify.txt in ' .. U.files_dir() .. ' first.'
    U.refresh_ui()
    return
  end
  if imported then
    S.err_msg = ''
  end
  S.cover_fail_key = ''
  S.cover_fail_ms = nil
  SP.fetch_state('Refreshing...', nil, false)
end

function M.do_play_pause()
  if S.busy and not S.busy_silent then return end
  if not ST.has_creds() then return end
  local want_pause = (S.track.is_playing == true)
  local path = want_pause and '/v1/me/player/pause' or '/v1/me/player/play'
  S.req_seq = S.req_seq + 1
  local seq = S.req_seq
  S.busy = true
  S.busy_silent = true
  S.busy_label = ''
  S.err_msg = ''
  U.keep_wifi(C_CFG.WIFI_KEEP_MS)

  SP.spotify_call(seq, 'PUT', path, nil, false, function(resp, st)
    if st >= 200 and st < 300 then
      S.track.is_playing = not want_pause
      ST.save_track()
      U.refresh_ui()
      SP.schedule_follow_up(seq, 600, nil, true)
    else
      SP.finish_busy(SP.parse_spotify_error(resp), true)
    end
  end)
end

function M.do_skip(dir)
  if S.busy and not S.busy_silent then return end
  if not ST.has_creds() then return end
  local is_next = (dir == 'next')
  local path = is_next and '/v1/me/player/next' or '/v1/me/player/previous'
  S.req_seq = S.req_seq + 1
  local seq = S.req_seq
  S.busy = true
  S.busy_silent = true
  S.busy_label = ''
  S.err_msg = ''
  U.keep_wifi(C_CFG.WIFI_KEEP_MS)

  SP.spotify_call(seq, 'POST', path, nil, false, function(resp, st)
    if st >= 200 and st < 300 then
      SP.schedule_follow_up(seq, 550, nil, true)
    else
      SP.finish_busy(SP.parse_spotify_error(resp), true)
    end
  end)
end

function M.do_shuffle()
  if S.busy and not S.busy_silent then return end
  if not ST.has_creds() then return end
  local nxt = not (S.track.shuffle_state == true)
  S.req_seq = S.req_seq + 1
  local seq = S.req_seq
  S.busy = true
  S.busy_silent = true
  S.busy_label = ''
  S.err_msg = ''
  U.keep_wifi(C_CFG.WIFI_KEEP_MS)

  SP.spotify_call(seq, 'PUT', '/v1/me/player/shuffle?state=' .. tostring(nxt), nil, false, function(resp, st)
    if st >= 200 and st < 300 then
      S.track.shuffle_state = nxt
      ST.save_track()
      U.refresh_ui()
      SP.schedule_follow_up(seq, 600, nil, true)
    else
      SP.finish_busy(SP.parse_spotify_error(resp), true)
    end
  end)
end

function M.do_repeat()
  if S.busy and not S.busy_silent then return end
  if not ST.has_creds() then return end
  local cur = S.track.repeat_state or 'off'
  local nxt = (cur == 'off' and 'context') or (cur == 'context' and 'track') or 'off'
  S.req_seq = S.req_seq + 1
  local seq = S.req_seq
  S.busy = true
  S.busy_silent = true
  S.busy_label = ''
  S.err_msg = ''
  U.keep_wifi(C_CFG.WIFI_KEEP_MS)

  SP.spotify_call(seq, 'PUT', '/v1/me/player/repeat?state=' .. nxt, nil, false, function(resp, st)
    if st >= 200 and st < 300 then
      S.track.repeat_state = nxt
      ST.save_track()
      U.refresh_ui()
      SP.schedule_follow_up(seq, 600, nil, true)
    else
      SP.finish_busy(SP.parse_spotify_error(resp), true)
    end
  end)
end

function M.send_volume(target, my_vseq)
  if S.leaving or not ST.has_creds() then return end
  if S.busy and not S.busy_silent then
    local ok, t = pcall(function()
      return ctx:after(300, function()
        pcall(function()
          if not S.leaving and S.vol_seq == my_vseq then M.send_volume(target, my_vseq) end
        end)
      end)
    end)
    if ok and t then S.vol_timer = t end
    return
  end
  S.req_seq = S.req_seq + 1
  local seq = S.req_seq
  S.busy = true
  S.busy_silent = true
  S.busy_label = ''
  U.keep_wifi(C_CFG.WIFI_KEEP_MS)

  SP.spotify_call(seq, 'PUT', '/v1/me/player/volume?volume_percent=' .. tostring(target), nil, false, function(resp, st)
    if st >= 200 and st < 300 then
      S.err_msg = ''
      ST.save_track()
      SP.finish_busy(nil, false)
    else
      SP.finish_busy(SP.parse_spotify_error(resp), true)
    end
  end)
end

function M.adjust_volume_to(target)
  if not ST.has_creds() then return end
  local v = math.max(0, math.min(100, math.floor(tonumber(target) or 50)))
  S.track.volume = v
  if v > 0 then S.last_nonzero_vol = v end
  S.err_msg = ''
  U.refresh_ui()

  U.cancel_vol_timer()
  S.vol_seq = S.vol_seq + 1
  local my_vseq = S.vol_seq
  local ok, t = pcall(function()
    return ctx:after(C_CFG.VOL_DEBOUNCE_MS, function()
      pcall(function()
        S.vol_timer = nil
        if not S.leaving and S.vol_seq == my_vseq then
          M.send_volume(v, my_vseq)
        end
      end)
    end)
  end)
  if ok and t then
    S.vol_timer = t
  else
    M.send_volume(v, my_vseq)
  end
end

function M.step_volume(delta)
  local base = tonumber(S.track.volume) or 50
  local boxes = (base > 0) and math.max(1, math.min(10, math.ceil(base / C_CFG.VOL_STEP))) or 0
  M.adjust_volume_to(boxes * C_CFG.VOL_STEP + delta)
end

function M.toggle_mute()
  local cur = tonumber(S.track.volume)
  if cur == nil or cur > 0 then
    if cur and cur > 0 then S.last_nonzero_vol = cur end
    M.adjust_volume_to(0)
  else
    M.adjust_volume_to(S.last_nonzero_vol > 0 and S.last_nonzero_vol or 50)
  end
end

function M.set_font(mode)
  if mode ~= 'ttf' and mode ~= 'sys' then return end
  S.prefs.font = mode
  S.font_cache = {}
  ST.save_prefs()
  U.refresh_ui()
end

function M.set_poll_sec(sec)
  local n = tonumber(sec)
  if n ~= 0 and n ~= 5 and n ~= 10 and n ~= 15 and n ~= 30 then return end
  S.prefs.poll_sec = n
  ST.save_prefs()
  SP.schedule_poll()
  U.refresh_ui()
end

function M.set_show_cover(on)
  S.prefs.show_cover = (on == true)
  ST.save_prefs()
  if not S.prefs.show_cover then
    U.release_cover()
    S.pl_thumb_seq = S.pl_thumb_seq + 1
    S.pl_thumb_queue = {}
    U.release_pl_thumbs(nil)
  end
  U.refresh_ui()
end

function M.set_cover_mode(mode)
  if mode ~= 'gray' and mode ~= 'bw' then return end
  if S.prefs.cover_mode == mode then return end
  S.prefs.cover_mode = mode
  ST.save_prefs()
  U.release_cover()
  U.release_pl_thumbs(nil)
  U.refresh_ui()
end

function M.reload_login_from_settings()
  local imported, problem = ST.import_creds_file()
  if imported then
    S.settings_msg = 'Credentials updated from spotify.txt!'
  elseif problem then
    S.settings_msg = problem
  else
    S.settings_msg = 'No spotify.txt found in ' .. U.files_dir()
  end
  U.refresh_ui()
end

function M.open_settings()
  S.settings_msg = ''
  S.screen = 'settings'
  U.refresh_ui()
end

function M.close_settings()
  S.screen = 'player'
  U.refresh_ui()
  if not S.initial_sync_done and ST.has_creds() and not S.busy then
    SP.fetch_state(nil, nil, true)
  end
end

function M.schedule_theme_cover_sync()
  if S.leaving or not S.initial_sync_done or S.prefs.show_cover == false or not ST.has_creds() then return end
  local cur_inv = U.should_invert_cover()
  local need_pl = (S.pl_thumbs_inv ~= nil and S.pl_thumbs_inv ~= cur_inv)
  if need_pl then
    S.pl_thumb_seq = S.pl_thumb_seq + 1
    S.pl_thumb_queue = {}
    U.release_pl_thumbs(nil)
    S.pl_thumbs_inv = cur_inv
  end
  local want_key = (S.track.cover_url or '') .. '|' .. tostring(cur_inv)
  local need_cover = (S.screen == 'player' and S.track.cover_url ~= '' and U.active_cover_img() == nil and not U.cover_in_cooldown(want_key))
  if need_cover and S.cover_img ~= nil and S.cover_inv ~= cur_inv then
    U.release_cover()
  end
  if not need_cover and not (need_pl and S.screen == 'playlists') then return end
  if S.theme_sync_timer or S.busy then return end
  local ok, tm = pcall(function()
    return ctx:after(40, function()
      pcall(function()
        S.theme_sync_timer = nil
        if S.leaving or S.busy or S.prefs.show_cover == false or not ST.has_creds() then return end
        local now_inv = U.should_invert_cover()
        if S.screen == 'playlists' then
          M.load_visible_thumbs()
        elseif S.screen == 'player' and S.track.cover_url ~= '' and U.active_cover_img() == nil then
          local wk = S.track.cover_url .. '|' .. tostring(now_inv)
          if U.cover_in_cooldown(wk) then return end
          S.req_seq = S.req_seq + 1
          local seq = S.req_seq
          local prev_snap = SP.track_snapshot()
          S.busy = true
          S.busy_silent = true
          S.busy_label = ''
          U.keep_wifi(C_CFG.WIFI_KEEP_MS)
          SP.fetch_cover(seq, S.track.cover_url, prev_snap, false, now_inv, 0)
        end
      end)
    end)
  end)
  if ok and tm then S.theme_sync_timer = tm end
end

S.hooks.on_theme_sync = M.schedule_theme_cover_sync

function M.cleanup_resources()
  S.leaving = true
  S.req_seq = S.req_seq + 1
  S.vol_seq = S.vol_seq + 1
  S.pl_thumb_seq = S.pl_thumb_seq + 1
  S.pl_thumb_queue = {}
  S.busy = false
  S.busy_silent = false
  U.cancel_poll()
  U.cancel_vol_timer()
  U.cancel_theme_sync()
  U.cancel_active_job()
  U.release_cover()
  U.release_pl_thumbs(nil)
  U.keep_wifi(1)
end

function M.do_exit()
  M.cleanup_resources()
  pcall(function() ctx:quit() end)
end

return M
-- <<< src/actions.lua
end

__mods['config'] = function()
-- >>> src/config.lua
-- App-wide constants and tuning parameters for Spotify Remote.
local M = {
  VERSION = '2.11.0',

  WIFI_KEEP_MS = 300000,
  REQ_TIMEOUT_MS = 20000,
  POLL_INTERVAL_MS = 15000,
  POLL_CHOICES = { 0, 5, 10, 15, 30 },
  VOL_STEP = 10,
  VOL_DEBOUNCE_MS = 250,
  COVER_RETRY_MS = 3000,
  KEY_GAP_MS = 250,

  ICON_LW = 2,
  PL_BATCH = 21,
  PL_PER_PAGE = 3,
  PL_MAX_CACHE = 100,
  DEV_PER_PAGE = 7,

  ACCOUNTS_URL = 'https://accounts.spotify.com/api/token',
  API_BASE = 'https://api.spotify.com',

  TTF_PX = { small = 18, medium = 22, large = 28 },
}

return M
-- <<< src/config.lua
end

__mods['icons'] = function()
-- >>> src/icons.lua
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

function M.draw_search_icon(g, cx, cy, C)
  local lw = C_CFG.ICON_LW
  g:circle(cx - 2, cy - 2, 7, { line_width = lw, color = C.fg })
  g:line(cx + 3, cy + 3, cx + 9, cy + 9, { line_width = lw, color = C.fg })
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

return M
-- <<< src/icons.lua
end

__mods['screens.devices'] = function()
-- >>> src/screens/devices.lua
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
-- <<< src/screens/devices.lua
end

__mods['screens.player'] = function()
-- >>> src/screens/player.lua
-- Main Now Playing screen: top bar, hero album cover, transport, and 10-box volume meter.
local C_CFG = require('config')
local S = require('state')
local U = require('util')
local I = require('icons')
local A = require('actions')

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

  -- Center: strictly screen-centered Device Selector pill (or status/error note)
  local center_max = W - 252
  local top_note = (S.err_msg ~= '' and S.err_msg) or (not S.busy_silent and S.busy_label ~= '' and S.busy_label) or ''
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

  -- Group 2: Now Playing (Hero Cover + Full-Width Title/Artist + Progress Bar)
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
  local max_tw = W - 72
  local title_txt = U.fit_single_line(fl, S.track.title ~= '' and S.track.title or 'Tap Refresh', max_tw)
  U.draw_text(g, tx, 472, title_txt, fl, C.fg, true)

  local artist_raw = S.track.artist ~= '' and S.track.artist or ' '
  local artist_txt = U.fit_single_line(fs, artist_raw, max_tw)
  U.draw_text(g, tx, 510, artist_txt, fs, C.fg, false)

  -- Progress bar + timestamps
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
-- <<< src/screens/player.lua
end

__mods['screens.playlists'] = function()
-- >>> src/screens/playlists.lua
-- Saved Playlists screen: header Reload, Search + X clear, 3 spacious cards, centered pagination.
local C_CFG = require('config')
local S = require('state')
local U = require('util')
local I = require('icons')
local A = require('actions')

local M = {}

function M.draw(g, W, H, C)
  S.clear_buttons()
  local lw = C_CFG.ICON_LW
  local fm = U.get_font('medium')
  local fs = U.get_font('small')
  local s_lh = U.line_h(fs, 20)

  -- Header: Back chevron on left, Title centered, Reload icon on top-right
  I.draw_back_chevron(g, 40, 34, C)
  S.add_button(14, 8, 68, 52, A.close_playlists)

  local title = S.pl_total > 0 and ('Playlists (' .. tostring(S.pl_total) .. ')') or 'Playlists'
  U.draw_text(g, math.floor((W - U.text_w(fm, title)) / 2), 22, title, fm, C.fg, true)

  I.draw_refresh_icon(g, W - 40, 34, C)
  S.add_button(W - 76, 8, 64, 56, function()
    S.pl_page = 1
    A.fetch_playlists(0, false)
  end)

  -- Search Bar with always-visible 'X' clear zone on right
  local sb_x, sb_y, sb_w, sb_h = 20, 68, W - 40, 44
  g:rect(sb_x, sb_y, sb_w, sb_h, { line_width = lw, radius = 10, color = C.fg })
  I.draw_search_icon(g, sb_x + 22, sb_y + 22, C)
  local sb_txt = S.pl_query ~= '' and S.pl_query or 'Search playlists...'
  local sb_fit = U.fit_single_line(fs, sb_txt, sb_w - 100)
  U.draw_text(g, sb_x + 44, sb_y + math.floor((sb_h - s_lh) / 2), sb_fit, fs, C.fg, false)

  local sep_x = sb_x + sb_w - 46
  g:line(sep_x, sb_y + 10, sep_x, sb_y + sb_h - 10, { line_width = 1, color = C.fg })
  local clr_cx, clr_cy = sb_x + sb_w - 23, sb_y + 22
  local clr_lw = (S.pl_query ~= '') and lw or 1
  g:line(clr_cx - 6, clr_cy - 6, clr_cx + 6, clr_cy + 6, { line_width = clr_lw, color = C.fg })
  g:line(clr_cx + 6, clr_cy - 6, clr_cx - 6, clr_cy + 6, { line_width = clr_lw, color = C.fg })
  S.add_button(sep_x, sb_y, sb_w - (sep_x - sb_x), sb_h, function()
    if S.pl_query ~= '' then
      S.pl_query = ''
      S.pl_page = 1
      U.refresh_ui()
      A.load_visible_thumbs()
    end
  end)
  S.add_button(sb_x, sb_y, sep_x - sb_x, sb_h, A.open_playlist_search)

  -- Rich playlist cards (3 per page; no top or bottom horizontal edge lines)
  local list = A.filtered_playlists()
  local list_y = 130
  local card_h = 164
  local row_stride = 178
  if S.pl_loading and #S.playlists == 0 then
    local msg = 'Loading your playlists...'
    U.draw_text(g, math.floor((W - U.text_w(fm, msg)) / 2), 360, msg, fm, C.fg, false)
  elseif S.pl_err ~= '' then
    local elines = U.wrap_lines(S.pl_err, fs, W - 64, 4)
    local ey = 320
    for _k, ln in ipairs(elines) do
      U.draw_text(g, 32, ey, ln, fs, C.fg, false)
      ey = ey + s_lh + 6
    end
  elseif #list == 0 then
    local msg = S.pl_query ~= '' and ('No playlists matching "' .. S.pl_query .. '"') or 'No playlists found.'
    local msg_fit = U.fit_single_line(fm, msg, W - 48)
    U.draw_text(g, math.floor((W - U.text_w(fm, msg_fit)) / 2), 360, msg_fit, fm, C.fg, false)
  else
    local start_idx = (S.pl_page - 1) * C_CFG.PL_PER_PAGE + 1
    local thumb_size = 124
    local text_x = 174
    local text_w_max = W - 208
    for slot = 0, C_CFG.PL_PER_PAGE - 1 do
      local idx = start_idx + slot
      local pl = list[idx]
      if not pl then break end
      local ry = list_y + slot * row_stride
      local active = (S.track.context_uri ~= '' and pl.uri == S.track.context_uri)
      local next_pl = (slot < C_CFG.PL_PER_PAGE - 1) and list[idx + 1] or nil

      if active then
        g:rect(20, ry, W - 40, card_h, { line_width = 3, radius = 12, color = C.fg })
        g:rect(24, ry + 4, W - 48, card_h - 8, { line_width = 1, radius = 9, color = C.fg })
        g:rect(22, ry + 6, 6, card_h - 12, { fill = true, radius = 3, color = C.fg })
      end

      local tx, ty = 36, ry + 20
      local thumb = S.pl_thumbs[pl.uri]
      if thumb then
        local ok_img = I.draw_eink_image(g, thumb, tx, ty, thumb_size, thumb_size)
        if ok_img then
          g:rect(tx - 1, ty - 1, thumb_size + 2, thumb_size + 2, { line_width = active and 3 or 1, color = C.fg })
        else
          I.draw_pl_placeholder(g, tx, ty, thumb_size, C)
        end
      else
        I.draw_pl_placeholder(g, tx, ty, thumb_size, C)
      end

      local desc_raw = (pl.desc and pl.desc ~= '') and pl.desc or (pl.owner ~= '' and ('By ' .. pl.owner) or 'Saved playlist')
      local dur_txt = U.format_est_duration(pl.total)
      local meta = tostring(pl.total or 0) .. ' tracks'
      if dur_txt ~= '' then meta = meta .. '  |  ' .. dur_txt end

      if active then
        local badge = 'PLAYING'
        local bw_pill = U.text_w(fs, badge) + 16
        g:rect(text_x, ry + 20, bw_pill, 24, { line_width = lw, radius = 6, color = C.fg })
        U.draw_text(g, text_x + 8, ry + 22, badge, fs, C.fg, true)

        local name_fit = U.fit_single_line(fm, pl.name, text_w_max)
        U.draw_text(g, text_x, ry + 52, name_fit, fm, C.fg, true)

        local desc_fit = U.fit_single_line(fs, desc_raw, text_w_max)
        U.draw_text(g, text_x, ry + 86, desc_fit, fs, C.fg, false)

        local meta_fit = U.fit_single_line(fs, meta, text_w_max)
        U.draw_text(g, text_x, ry + 118, meta_fit, fs, C.fg, true)
      else
        local name_fit = U.fit_single_line(fm, pl.name, text_w_max)
        U.draw_text(g, text_x, ry + 26, name_fit, fm, C.fg, true)

        local dlines = U.wrap_lines(desc_raw, fs, text_w_max, 2)
        for li, ln in ipairs(dlines) do
          U.draw_text(g, text_x, ry + 62 + (li - 1) * (s_lh + 2), ln, fs, C.fg, false)
        end

        local meta_fit = U.fit_single_line(fs, meta, text_w_max)
        U.draw_text(g, text_x, ry + 118, meta_fit, fs, C.fg, false)
      end

      -- Draw divider only between adjacent inactive cards (never above first or below last)
      local next_active = (next_pl ~= nil and S.track.context_uri ~= '' and next_pl.uri == S.track.context_uri)
      if next_pl and not active and not next_active then
        local dy = ry + card_h + math.floor((row_stride - card_h) / 2)
        g:line(24, dy, W - 24, dy, { line_width = 1, color = C.fg })
      end

      S.add_button(20, ry, W - 40, card_h, function() A.play_playlist(pl) end)
    end
  end

  -- Footer: Enlarged Prev (left), Centered Page x / y, Enlarged Next (right)
  local fy = H - 82
  local btn_w = 132
  local btn_h = 60
  local total_p = A.playlist_total_pages()
  local has_prev = (S.pl_page > 1)
  local has_next = (S.pl_page < total_p)

  if has_prev then
    g:rect(20, fy, btn_w, btn_h, { line_width = lw, radius = 10, color = C.fg })
  else
    I.draw_dashed_rect(g, 20, fy, btn_w, btn_h, lw, 7, 5, C.fg)
  end
  U.draw_text(g, 20 + math.floor((btn_w - U.text_w(fs, 'Prev')) / 2), fy + math.floor((btn_h - s_lh) / 2), 'Prev', fs, C.fg, has_prev)
  S.add_button(20, fy, btn_w, btn_h, function() A.step_playlist_page(-1) end)

  local pg_lbl = tostring(S.pl_page) .. ' / ' .. tostring(total_p)
  U.draw_text(g, math.floor((W - U.text_w(fm, pg_lbl)) / 2), fy + math.floor((btn_h - U.line_h(fm, 24)) / 2), pg_lbl, fm, C.fg, true)

  local nx = W - 20 - btn_w
  if has_next then
    g:rect(nx, fy, btn_w, btn_h, { line_width = lw, radius = 10, color = C.fg })
  else
    I.draw_dashed_rect(g, nx, fy, btn_w, btn_h, lw, 7, 5, C.fg)
  end
  U.draw_text(g, nx + math.floor((btn_w - U.text_w(fs, 'Next')) / 2), fy + math.floor((btn_h - s_lh) / 2), 'Next', fs, C.fg, has_next)
  S.add_button(nx, fy, btn_w, btn_h, function() A.step_playlist_page(1) end)
end

return M
-- <<< src/screens/playlists.lua
end

__mods['screens.settings'] = function()
-- >>> src/screens/settings.lua
-- Settings screen: Font, Auto-Refresh, Album Covers, Cover Quality, and Tools.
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

  -- 5. Footer Tools (564..616) & status
  I.draw_opt_btn(g, pad, 564, w2, 52, 'Clear Ghosting', false, C, function()
    S.settings_msg = 'Screen refreshed.'
    U.refresh_ui('full')
  end)
  I.draw_opt_btn(g, pad + w2 + gap, 564, w2, 52, 'Reload Login', false, C, A.reload_login_from_settings)

  local info = S.settings_msg ~= '' and S.settings_msg or ('Spotify Remote v' .. C_CFG.VERSION)
  local info_fit = U.fit_single_line(fs, info, W - 40)
  U.draw_text(g, math.floor((W - U.text_w(fs, info_fit)) / 2), 750, info_fit, fs, C.fg, false)
end

return M
-- <<< src/screens/settings.lua
end

__mods['screens.setup'] = function()
-- >>> src/screens/setup.lua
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
-- <<< src/screens/setup.lua
end

__mods['spotify'] = function()
-- >>> src/spotify.lua
-- Spotify Web API client, OAuth refresh, album art fetch, and quiet polling.
local C_CFG = require('config')
local S = require('state')
local U = require('util')
local ST = require('storage')

local M = {}

function M.track_snapshot()
  return table.concat({
    S.track.title or '',
    S.track.artist or '',
    S.track.device or '',
    tostring(S.track.is_playing),
    tostring(S.track.shuffle_state),
    S.track.repeat_state or 'off',
    tostring(S.track.volume or ''),
    S.track.context_uri or '',
    tostring(math.floor((S.track.progress_ms or 0) / 30000)),
    tostring(math.floor((S.track.duration_ms or 0) / 1000)),
    (S.cover_base_url or '') .. ':' .. tostring(S.cover_inv) .. ':' .. tostring(U.active_cover_img() ~= nil),
    S.err_msg or '',
  }, '|')
end

function M.finish_busy(new_err, should_redraw, redraw_mode)
  S.busy = false
  S.busy_silent = false
  S.busy_label = ''
  S.active_job = nil
  if new_err ~= nil then S.err_msg = new_err end
  if should_redraw ~= false then
    U.refresh_ui(redraw_mode)
  end
  M.schedule_poll()
  if not S.leaving and S.hooks.on_theme_sync then
    S.hooks.on_theme_sync()
  end
end

function M.net_send(seq, spec, on_done, busy_retries)
  U.cancel_active_job()
  spec.timeout_ms = spec.timeout_ms or C_CFG.REQ_TIMEOUT_MS
  local ok, job, werr = pcall(function()
    return ctx.net:request(spec, function(_c, resp)
      local ok_cb, cb_err = pcall(function()
        U.extend_budget()
        if S.leaving or seq ~= S.req_seq then return end
        S.active_job = nil
        on_done(resp)
      end)
      if not ok_cb and not S.leaving and seq == S.req_seq then
        M.finish_busy('Callback error: ' .. tostring(cb_err), true)
      end
    end)
  end)
  if not ok or not job then
    if ok and werr == 'busy' and (busy_retries or 0) < 3 then
      pcall(function()
        ctx:after(450, function()
          pcall(function()
            if S.leaving or seq ~= S.req_seq then return end
            M.net_send(seq, spec, on_done, (busy_retries or 0) + 1)
          end)
        end)
      end)
      return
    end
    M.finish_busy('Request failed: ' .. tostring(ok and werr or job), true)
    return
  end
  S.active_job = job
end

function M.parse_spotify_error(resp, context)
  local st = tonumber(resp and resp.status) or 0
  local d = U.json_decode(resp and resp.body)
  local msg = nil
  local reason = nil
  if type(d) == 'table' then
    if type(d.error) == 'table' then
      msg = d.error.message
      reason = d.error.reason
    elseif type(d.error_description) == 'string' then
      msg = d.error_description
    elseif type(d.error) == 'string' then
      msg = d.error
    end
  end
  if st == 403 then
    if reason == 'VOLUME_CONTROL_DISALLOWED' then
      return "Device doesn't allow remote volume."
    end
    if reason == 'PREMIUM_REQUIRED' then
      return 'Spotify Premium required.'
    end
    if context == 'playlists' then
      return 'Playlist permission needed: re-run get_spotify_token.py'
    end
  end
  if st == 404 or reason == 'NO_ACTIVE_DEVICE' then
    return 'No active Spotify device.'
  end
  if st == 429 then
    return 'Rate limited by Spotify. Wait a moment.'
  end
  if type(msg) == 'string' and msg ~= '' then
    return 'Spotify (' .. tostring(st) .. '): ' .. msg
  end
  return 'Spotify error (HTTP ' .. tostring(st) .. ')'
end

function M.ensure_token(seq, force_refresh, on_ok)
  if not ST.has_creds() then
    M.finish_busy('Add spotify.txt to ' .. U.files_dir(), true)
    return
  end
  local now = U.now_sec()
  if not force_refresh and S.creds.access_token ~= '' and S.creds.expires_at > 0 and now > 0 and now < S.creds.expires_at - 60 then
    on_ok(S.creds.access_token)
    return
  end

  local ok_b64, basic = pcall(function()
    return ctx.base64:encode(S.creds.client_id .. ':' .. S.creds.client_secret)
  end)
  if not ok_b64 or type(basic) ~= 'string' or basic == '' then
    M.finish_busy('Base64 encode failed', true)
    return
  end

  local body = 'grant_type=refresh_token&refresh_token=' .. U.urlenc(S.creds.refresh_token)
  M.net_send(seq, {
    url = C_CFG.ACCOUNTS_URL,
    method = 'POST',
    headers = {
      ['Authorization'] = 'Basic ' .. basic,
      ['Content-Type'] = 'application/x-www-form-urlencoded',
      ['Accept'] = 'application/json',
    },
    body = body,
  }, function(resp)
    if not resp or not resp.ok then
      local e = resp and resp.err or 'no answer'
      M.finish_busy(e == 'no_network' and 'No Wi-Fi connection.' or ('Network: ' .. tostring(e)), true)
      return
    end
    local d = U.json_decode(resp.body)
    if tonumber(resp.status) ~= 200 or type(d) ~= 'table' or type(d.access_token) ~= 'string' then
      local err_code = type(d) == 'table' and tostring(d.error or '') or ''
      if err_code == 'invalid_grant' then
        M.finish_busy('Login expired. Put new spotify.txt in ' .. U.files_dir(), true)
      else
        M.finish_busy('Auth failed: ' .. M.parse_spotify_error(resp), true)
      end
      return
    end
    S.creds.access_token = d.access_token
    local exp = tonumber(d.expires_in) or 3600
    local cur_now = U.now_sec()
    S.creds.expires_at = (cur_now > 0 and cur_now or 1) + exp
    if type(d.refresh_token) == 'string' and d.refresh_token ~= '' then
      S.creds.refresh_token = d.refresh_token
    end
    ST.save_creds()
    on_ok(S.creds.access_token)
  end)
end

function M.spotify_call(seq, method, path, body_str, retried, on_success)
  M.ensure_token(seq, retried == true, function(token)
    local hdrs = {
      ['Authorization'] = 'Bearer ' .. token,
      ['Accept'] = 'application/json',
    }
    local spec = {
      url = C_CFG.API_BASE .. path,
      method = method,
      headers = hdrs,
    }
    if method == 'PUT' or method == 'POST' then
      if type(body_str) == 'string' and body_str ~= '' then
        hdrs['Content-Type'] = 'application/json'
        hdrs['Content-Length'] = tostring(#body_str)
        spec.body = body_str
      else
        hdrs['Content-Length'] = '0'
        spec.body = ''
      end
    end
    M.net_send(seq, spec, function(resp)
      if not resp or not resp.ok then
        local e = resp and resp.err or 'no answer'
        M.finish_busy(e == 'no_network' and 'No Wi-Fi connection.' or ('Network: ' .. tostring(e)), true)
        return
      end
      local st = tonumber(resp.status) or 0
      if st == 401 and not retried then
        S.creds.access_token = ''
        S.creds.expires_at = 0
        M.spotify_call(seq, method, path, body_str, true, on_success)
        return
      end
      on_success(resp, st)
    end)
  end)
end

function M.pick_cover_url(images, min_w, max_w)
  if type(images) ~= 'table' or #images == 0 then return '' end
  local lo, hi = min_w or 372, max_w or 1000
  local best_mid, best_mid_w = nil, 999999
  local best_small, best_small_w = nil, 0
  for _k, im in ipairs(images) do
    if type(im) == 'table' and type(im.url) == 'string' and im.url ~= '' then
      local w = tonumber(im.width) or 0
      if w >= lo and w <= hi and w < best_mid_w then
        best_mid = im.url
        best_mid_w = w
      elseif w > 0 and w < lo and w > best_small_w then
        best_small = im.url
        best_small_w = w
      end
    end
  end
  if best_mid then return best_mid end
  if best_small then return best_small end
  local last = images[#images]
  return (type(last) == 'table' and type(last.url) == 'string') and last.url or ''
end

function M.pick_thumb_url(images)
  return M.pick_cover_url(images, 88, 320)
end

function M.cover_request_url(orig_url, size_px, inv_override)
  if type(orig_url) ~= 'string' or orig_url == '' then return '' end
  local inv = inv_override
  if inv == nil then inv = U.should_invert_cover() end
  local sz = math.floor(tonumber(size_px) or U.cover_box_size())
  local is_bw = (S.prefs.cover_mode == 'bw')
  local con = is_bw and '25' or '15'
  local sharp = is_bw and '1.5' or '1.2'
  local base = 'https://images.weserv.nl/?url=' .. U.urlenc(orig_url)
    .. '&w=' .. tostring(sz) .. '&h=' .. tostring(sz)
    .. '&fit=cover&output=jpg&q=90&gam=1.25&con=' .. con .. '&sharp=' .. sharp
  if inv then
    return base .. '&sat=0&filt=negate'
  end
  return base .. '&filt=greyscale'
end

function M.fetch_cover(seq, url, prev_snap, fallback_direct, inv_target, weserv_retry)
  if url == '' or S.prefs.show_cover == false then
    local had_cover = (S.cover_img ~= nil)
    U.release_cover()
    M.finish_busy(nil, (not S.busy_silent) or had_cover or prev_snap ~= M.track_snapshot())
    return
  end
  local want_inv = inv_target
  if want_inv == nil then want_inv = U.should_invert_cover() end
  local want_key = url .. '|' .. tostring(want_inv)
  if S.cover_img ~= nil and S.cover_base_url == url and S.cover_inv == want_inv then
    S.cover_fail_key = ''
    S.cover_fail_ms = nil
    M.finish_busy(nil, (not S.busy_silent) or prev_snap ~= M.track_snapshot())
    return
  end
  -- Release any previous cover bitmap before TLS + decode to free ESP32-S3 heap
  if S.cover_img ~= nil then
    U.release_cover()
  end
  S.cover_base_url = url
  local req_url = fallback_direct and url or M.cover_request_url(url, U.cover_box_size(), want_inv)
  M.net_send(seq, {
    url = req_url,
    method = 'GET',
    headers = { ['Accept'] = 'image/jpeg', ['User-Agent'] = 'Mozilla/5.0 (Xteink Spotify Remote)' },
  }, function(resp)
    local decoded = false
    if resp and resp.ok and tonumber(resp.status) == 200 and type(resp.body) == 'string' and #resp.body > 0 then
      local img = U.decode_image(resp.body, 512)
      if img then
        if S.cover_img then
          local old = S.cover_img
          S.cover_img = nil
          pcall(function() old:release() end)
        end
        S.cover_img = img
        S.cover_base_url = url
        S.cover_inv = want_inv
        S.cover_fail_key = ''
        S.cover_fail_ms = nil
        decoded = true
      end
    end
    if not decoded and req_url ~= url and not fallback_direct then
      if (weserv_retry or 0) < 1 then
        local ok_r = pcall(function()
          ctx:after(500, function()
            pcall(function()
              if S.leaving or seq ~= S.req_seq then return end
              M.fetch_cover(seq, url, prev_snap, false, want_inv, (weserv_retry or 0) + 1)
            end)
          end)
        end)
        if ok_r then return end
      end
      M.fetch_cover(seq, url, prev_snap, true, want_inv, 1)
      return
    end
    if not decoded then
      S.cover_fail_key = want_key
      S.cover_fail_ms = U.now_ms()
    end
    M.finish_busy(nil, (not S.busy_silent) or decoded or prev_snap ~= M.track_snapshot())
  end)
end

function M.fetch_state(label, seq_override, silent)
  if not ST.has_creds() then return end
  local seq = seq_override
  if not seq then
    S.req_seq = S.req_seq + 1
    seq = S.req_seq
  end
  local prev_snap = M.track_snapshot()
  S.busy = true
  S.busy_silent = (silent == true)
  S.busy_label = silent and '' or (label or 'Syncing...')
  if not silent then S.err_msg = '' end
  U.keep_wifi(C_CFG.WIFI_KEEP_MS)
  if not silent then U.refresh_ui() end

  M.spotify_call(seq, 'GET', '/v1/me/player?additional_types=track,episode', nil, false, function(resp, st)
    S.initial_sync_done = true
    if st == 204 then
      S.track.title = 'Nothing Playing'
      S.track.artist = 'Open Spotify on a device'
      S.track.device = ''
      S.track.device_id = ''
      S.track.is_playing = false
      S.track.cover_url = ''
      S.track.progress_ms = 0
      S.track.duration_ms = 0
      S.track.context_uri = ''
      S.track.updated_at = U.clock_label()
      U.release_cover()
      ST.save_track()
      S.err_msg = ''
      M.finish_busy(nil, (not silent) or prev_snap ~= M.track_snapshot())
      return
    end
    if st ~= 200 then
      local msg = M.parse_spotify_error(resp)
      M.finish_busy(msg, (not silent) or prev_snap ~= M.track_snapshot())
      return
    end
    local d = U.json_decode(resp.body)
    if type(d) ~= 'table' then
      M.finish_busy('Could not read Spotify response.', true)
      return
    end

    local item = d.item
    local title, artist, img_url, dur = 'Nothing Playing', '', '', 0
    if type(item) == 'table' then
      title = tostring(item.name or 'Unknown Title')
      dur = math.floor(tonumber(item.duration_ms) or 0)
      if type(item.artists) == 'table' and #item.artists > 0 then
        local names = {}
        for _k, a in ipairs(item.artists) do
          if type(a) == 'table' and type(a.name) == 'string' and a.name ~= '' then
            names[#names + 1] = a.name
          end
        end
        artist = table.concat(names, ', ')
        if type(item.album) == 'table' then
          img_url = M.pick_cover_url(item.album.images)
        end
      elseif type(item.show) == 'table' then
        artist = tostring(item.show.name or 'Podcast')
        img_url = M.pick_cover_url(item.images)
      end
      if artist == '' then artist = 'Unknown Artist' end
    else
      artist = 'Start playback on a Spotify device'
    end

    S.track.title = title
    S.track.artist = artist
    S.track.device = (type(d.device) == 'table' and type(d.device.name) == 'string') and d.device.name or ''
    S.track.device_id = (type(d.device) == 'table' and type(d.device.id) == 'string') and d.device.id or ''
    S.track.is_playing = (d.is_playing == true)
    S.track.cover_url = img_url
    S.track.progress_ms = math.floor(tonumber(d.progress_ms) or 0)
    S.track.duration_ms = dur
    S.track.shuffle_state = (d.shuffle_state == true)
    if d.repeat_state == 'off' or d.repeat_state == 'context' or d.repeat_state == 'track' then
      S.track.repeat_state = d.repeat_state
    end
    if type(d.device) == 'table' and tonumber(d.device.volume_percent) then
      -- Do not overwrite optimistic local volume while a volume tap is debouncing
      if not S.vol_timer then
        local v = math.max(0, math.min(100, math.floor(tonumber(d.device.volume_percent))))
        S.track.volume = v
        if v > 0 then S.last_nonzero_vol = v end
      end
    end
    if type(d.context) == 'table' and type(d.context.uri) == 'string' then
      S.track.context_uri = d.context.uri
    else
      S.track.context_uri = ''
    end
    S.track.updated_at = U.clock_label()
    S.err_msg = ''
    ST.save_track()

    M.fetch_cover(seq, img_url, prev_snap)
  end)
end

function M.schedule_poll()
  U.cancel_poll()
  if S.leaving or not ST.has_creds() then return end
  local ps = tonumber(S.prefs.poll_sec)
  if ps == nil then ps = math.floor(C_CFG.POLL_INTERVAL_MS / 1000) end
  if ps <= 0 then return end
  local ok, tm = pcall(function()
    return ctx:after(ps * 1000, function()
      pcall(function()
        S.poll_timer = nil
        if not S.leaving and S.screen == 'player' and not S.busy and not S.vol_timer and ST.has_creds() then
          M.fetch_state(nil, nil, true)
        else
          M.schedule_poll()
        end
      end)
    end)
  end)
  if ok and tm then
    S.poll_timer = tm
  end
end

function M.schedule_follow_up(seq, delay_ms, label, silent)
  local ok = pcall(function()
    ctx:after(delay_ms, function()
      pcall(function()
        if S.leaving or seq ~= S.req_seq then return end
        M.fetch_state(label, seq, silent == true)
      end)
    end)
  end)
  if not ok then
    M.finish_busy(nil, true)
  end
end

return M
-- <<< src/spotify.lua
end

__mods['state'] = function()
-- >>> src/state.lua
-- Shared mutable runtime state across all modules and UI screens.
local M = {
  creds = nil,
  prefs = {
    font = 'ttf',
    poll_sec = 15,
    show_cover = true,
    cover_mode = 'gray', -- 'gray' | 'bw'
  },
  font_cache = {},

  track = {
    title = 'Tap Refresh',
    artist = 'To load current playback',
    device = '',
    device_id = '',
    is_playing = false,
    cover_url = '',
    progress_ms = 0,
    duration_ms = 0,
    shuffle_state = false,
    repeat_state = 'off',
    volume = nil,
    context_uri = '',
    updated_at = '',
  },
  last_nonzero_vol = 50,

  cover_base_url = '',
  cover_img = nil,
  cover_inv = nil,
  cover_fail_key = '',
  cover_fail_ms = nil,
  pl_thumbs_inv = nil,
  theme_sync_timer = nil,

  screen = 'player', -- 'player' | 'playlists' | 'devices' | 'settings'
  settings_msg = '',

  playlists = {},
  pl_total = 0,
  pl_page = 1,
  pl_loading = false,
  pl_err = '',
  pl_query = '',
  pl_thumbs = {},
  pl_thumb_seq = 0,
  pl_thumb_queue = {},

  devices = {},
  dev_page = 1,
  dev_loading = false,
  dev_err = '',

  busy = false,
  busy_silent = false,
  busy_label = '',
  err_msg = '',
  leaving = false,
  initial_sync_done = false,

  active_job = nil,
  poll_timer = nil,
  vol_timer = nil,
  req_seq = 0,
  vol_seq = 0,
  last_key = nil,
  last_key_ms = nil,

  buttons = {},
  hooks = {},
}

function M.clear_buttons()
  M.buttons = {}
end

function M.add_button(x, y, w, h, fn)
  M.buttons[#M.buttons + 1] = { x = x, y = y, w = w, h = h, fn = fn }
end

return M
-- <<< src/state.lua
end

__mods['storage'] = function()
-- >>> src/storage.lua
-- Credentials, preferences, and playback snapshot persistence.
local S = require('state')
local U = require('util')

local M = {}

function M.save_creds()
  if not S.creds then return end
  local s = U.json_encode({
    client_id = S.creds.client_id or '',
    client_secret = S.creds.client_secret or '',
    refresh_token = S.creds.refresh_token or '',
    access_token = S.creds.access_token or '',
    expires_at = S.creds.expires_at or 0,
  })
  if s then U.storage_write('creds.json', s) end
end

function M.save_prefs()
  local ps = tonumber(S.prefs.poll_sec)
  if ps == nil then ps = 15 end
  local s = U.json_encode({
    font = S.prefs.font or 'ttf',
    poll_sec = ps,
    show_cover = (S.prefs.show_cover ~= false),
    cover_mode = S.prefs.cover_mode or 'gray',
  })
  if s then U.storage_write('prefs.json', s) end
end

function M.save_track()
  local s = U.json_encode(S.track)
  if s then U.storage_write('track.json', s) end
end

function M.has_creds()
  return type(S.creds) == 'table'
    and type(S.creds.client_id) == 'string' and S.creds.client_id ~= ''
    and type(S.creds.client_secret) == 'string' and S.creds.client_secret ~= ''
    and type(S.creds.refresh_token) == 'string' and S.creds.refresh_token ~= ''
end

function M.apply_creds_table(kv, source_name)
  local cid = kv.client_id or ''
  local csec = kv.client_secret or ''
  local rtok = kv.refresh_token or ''
  if cid == '' or csec == '' or rtok == '' then
    return false, source_name .. ' is missing client_id, client_secret, or refresh_token.'
  end
  S.creds = {
    client_id = cid,
    client_secret = csec,
    refresh_token = rtok,
    access_token = '',
    expires_at = 0,
  }
  M.save_creds()
  return true, nil
end

function M.import_creds_file()
  local imported, problem = false, nil

  if ctx.files then
    local candidate = nil
    local ok_list, list = pcall(function() return ctx.files:list() end)
    if ok_list and type(list) == 'table' then
      for _k, f in ipairs(list) do
        if type(f) == 'table' and type(f.name) == 'string' and f.name:lower() == 'spotify.txt' then
          candidate = f.name
          break
        end
      end
    end
    if not candidate then
      local ok_ex, ex = pcall(function() return ctx.files:exists('spotify.txt') end)
      if ok_ex and ex then candidate = 'spotify.txt' end
    end
    if candidate then
      local ok_rd, raw = pcall(function() return ctx.files:read(candidate, 0, 8192) end)
      if ok_rd and type(raw) == 'string' and raw ~= '' then
        local ok_apply, msg = M.apply_creds_table(U.parse_kv(raw), candidate)
        if ok_apply then
          pcall(function() ctx.files:remove(candidate) end)
          imported = true
        else
          problem = msg
        end
      end
    end
  end

  if not imported then
    local raw = U.storage_read('spotify.txt')
    if type(raw) == 'string' and raw ~= '' then
      local ok_apply, msg = M.apply_creds_table(U.parse_kv(raw), 'spotify.txt')
      if ok_apply then
        pcall(function() ctx.storage:remove('spotify.txt') end)
        imported = true
      elseif not problem then
        problem = msg
      end
    end
  end

  if imported then
    S.err_msg = ''
    return true, nil
  end
  return false, problem
end

function M.load_saved()
  local p = U.json_decode(U.storage_read('prefs.json'))
  if type(p) == 'table' then
    if p.font == 'ttf' or p.font == 'sys' then
      S.prefs.font = p.font
    end
    local ps = tonumber(p.poll_sec)
    if ps == 0 or ps == 5 or ps == 10 or ps == 15 or ps == 30 then
      S.prefs.poll_sec = ps
    end
    if type(p.show_cover) == 'boolean' then
      S.prefs.show_cover = p.show_cover
    end
    if p.cover_mode == 'gray' or p.cover_mode == 'bw' then
      S.prefs.cover_mode = p.cover_mode
    end
  end

  local c = U.json_decode(U.storage_read('creds.json'))
  if type(c) == 'table' and type(c.refresh_token) == 'string' and c.refresh_token ~= '' then
    S.creds = {
      client_id = tostring(c.client_id or ''),
      client_secret = tostring(c.client_secret or ''),
      refresh_token = tostring(c.refresh_token or ''),
      access_token = tostring(c.access_token or ''),
      expires_at = tonumber(c.expires_at) or 0,
    }
  end

  local t = U.json_decode(U.storage_read('track.json'))
  if type(t) == 'table' then
    if type(t.title) == 'string' and t.title ~= '' then S.track.title = t.title end
    if type(t.artist) == 'string' then S.track.artist = t.artist end
    if type(t.device) == 'string' then S.track.device = t.device end
    if type(t.device_id) == 'string' then S.track.device_id = t.device_id end
    if type(t.is_playing) == 'boolean' then S.track.is_playing = t.is_playing end
    if type(t.cover_url) == 'string' then S.track.cover_url = t.cover_url end
    if tonumber(t.progress_ms) then S.track.progress_ms = math.floor(tonumber(t.progress_ms)) end
    if tonumber(t.duration_ms) then S.track.duration_ms = math.floor(tonumber(t.duration_ms)) end
    if type(t.shuffle_state) == 'boolean' then S.track.shuffle_state = t.shuffle_state end
    if t.repeat_state == 'off' or t.repeat_state == 'context' or t.repeat_state == 'track' then
      S.track.repeat_state = t.repeat_state
    end
    if tonumber(t.volume) then
      S.track.volume = math.max(0, math.min(100, math.floor(tonumber(t.volume))))
      if S.track.volume > 0 then S.last_nonzero_vol = S.track.volume end
    end
    if type(t.context_uri) == 'string' then S.track.context_uri = t.context_uri end
    if type(t.updated_at) == 'string' then S.track.updated_at = t.updated_at end
  end

  local _ok, problem = M.import_creds_file()
  if problem then
    S.err_msg = problem
  end
end

return M
-- <<< src/storage.lua
end

__mods['util'] = function()
-- >>> src/util.lua
-- Screen, theme, typography, text wrapping, resource cancellation, and parsing helpers.
local C_CFG = require('config')
local S = require('state')

local M = {}

local DARK_BOOL_KEYS = {
  'dark_mode', 'is_dark', 'dark', 'night_mode', 'is_night', 'night',
  'inverted', 'invert', 'inverse', 'negative', 'reverse',
  'dark_theme', 'system_dark', 'global_dark', 'invert_colors', 'color_invert', 'eink_invert',
}
local DARK_ENUM_KEYS = {
  'theme', 'color_mode', 'colour_mode', 'color_scheme', 'colour_scheme',
  'appearance', 'scheme', 'mode', 'style',
}

function M.screen_size()
  local w, h = 480, 800
  pcall(function()
    if ctx.screen then
      local sw = tonumber(ctx.screen.width)
      local sh = tonumber(ctx.screen.height)
      if sw and sw >= 200 then w = math.floor(sw) end
      if sh and sh >= 200 then h = math.floor(sh) end
    end
  end)
  return w, h
end

function M.cover_box_size()
  local W = M.screen_size()
  return math.min(372, W - 108)
end

function M.supports_4gray()
  local ok, gs = pcall(function() return ctx.screen and tonumber(ctx.screen.gray_still) end)
  return ok and gs == 4
end

function M.want_gray_cover()
  return S.prefs.cover_mode ~= 'bw' and M.supports_4gray()
end

function M.decode_image(bytes, max_px)
  local sz = max_px or 512
  if M.want_gray_cover() then
    local ok, img = pcall(function()
      return ctx.image:decode(bytes, { max_w = sz, max_h = sz, gray = true })
    end)
    if ok and img then return img end
  end
  local ok, img = pcall(function()
    return ctx.image:decode(bytes, { max_w = sz, max_h = sz })
  end)
  if ok and img then return img end
  return nil
end

function M.is_dark_string(v)
  if type(v) ~= 'string' then return nil end
  local lo = v:lower()
  if lo == 'dark' or lo == 'night' or lo == 'inverted' or lo == 'inverse' or lo == 'negative' or lo == 'black' then
    return true
  end
  if lo == 'light' or lo == 'day' or lo == 'normal' or lo == 'default' or lo == 'white' or lo == 'off' then
    return false
  end
  if lo:find('dark', 1, true) or lo:find('night', 1, true) or lo:find('invert', 1, true) then
    return true
  end
  return nil
end

function M.is_dark_value(v)
  if type(v) == 'boolean' then return v end
  if type(v) == 'string' then return M.is_dark_string(v) == true end
  return false
end

function M.table_dark_flag(t)
  if type(t) ~= 'table' and type(t) ~= 'userdata' then return nil end
  local saw_false = false
  for _k, key in ipairs(DARK_BOOL_KEYS) do
    local ok, v = pcall(function() return t[key] end)
    if ok and v ~= nil and type(v) ~= 'function' then
      if v == true or v == 1 or M.is_dark_string(v) == true then return true end
      if v == false or v == 0 or M.is_dark_string(v) == false then saw_false = true end
    end
  end
  for _k, key in ipairs(DARK_ENUM_KEYS) do
    local ok, v = pcall(function() return t[key] end)
    if ok and type(v) == 'string' then
      local ds = M.is_dark_string(v)
      if ds == true then return true end
      if ds == false then saw_false = true end
    end
  end
  if saw_false then return false end
  if type(t) == 'table' then
    local fuzzy = nil
    pcall(function()
      for k, v in pairs(t) do
        if type(v) ~= 'function' then
          local kl = tostring(k):lower()
          local is_aux = kl:find('sleep', 1, true) or kl:find('lock', 1, true) or kl:find('cap', 1, true)
          if not is_aux and (kl:find('dark', 1, true) or kl:find('night', 1, true) or kl:find('invert', 1, true) or kl:find('negat', 1, true)) then
            if v == true or v == 1 or M.is_dark_string(v) == true then
              fuzzy = true
              return
            elseif v == false or v == 0 or M.is_dark_string(v) == false then
              fuzzy = false
            end
          end
        end
      end
    end)
    if fuzzy ~= nil then return fuzzy end
  end
  return nil
end

function M.check_dark_obj(obj)
  if type(obj) ~= 'table' and type(obj) ~= 'userdata' then return nil end
  local tf = M.table_dark_flag(obj)
  if tf ~= nil then return tf end
  for _k, mname in ipairs({ 'display', 'get_theme', 'status' }) do
    local ok_fn, fn = pcall(function() return obj[mname] end)
    if ok_fn and type(fn) == 'function' then
      local ok2, r = pcall(function() return fn(obj) end)
      if ok2 and r ~= nil then
        if type(r) == 'boolean' or type(r) == 'string' then
          local ds = (type(r) == 'boolean') and r or M.is_dark_string(r)
          if ds ~= nil then return ds end
        elseif type(r) == 'table' or type(r) == 'userdata' then
          local rf = M.table_dark_flag(r)
          if rf ~= nil then return rf end
        end
      end
    end
  end
  return nil
end

function M.sys_dark_mode()
  local sys_dark = false
  pcall(function()
    if ctx.device and type(ctx.device.display) == 'function' then
      local ok_d, disp = pcall(function() return ctx.device:display() end)
      if ok_d and disp ~= nil then
        if type(disp) == 'boolean' or type(disp) == 'string' then
          if M.is_dark_value(disp) then sys_dark = true; return end
        else
          local df = M.table_dark_flag(disp)
          if df ~= nil then sys_dark = df; return end
        end
      end
    end
    if M.is_dark_value(ctx.theme) or M.is_dark_value(ctx.dark_mode) then
      sys_dark = true
      return
    end
    for _k, mod_name in ipairs({ 'screen', 'display', 'device', 'system', 'ui', 'frontlight' }) do
      local mod = ctx[mod_name]
      if mod then
        local r = M.check_dark_obj(mod)
        if r ~= nil then
          sys_dark = r
          return
        end
      end
    end
  end)
  return sys_dark
end

function M.should_invert_cover()
  return M.sys_dark_mode()
end

function M.theme_palette()
  return { dark = false, bg = 0, fg = 15, inv_bg = 15, inv_fg = 0 }
end

function M.extend_budget()
  pcall(function()
    if ctx.budget and ctx.budget.extend then ctx.budget:extend() end
  end)
end

function M.get_font(name)
  if S.prefs.font == 'ttf' and C_CFG.TTF_PX[name] then
    if S.font_cache[name] then return S.font_cache[name] end
    M.extend_budget()
    local ok, tf = pcall(function() return ctx.fonts and ctx.fonts:size(C_CFG.TTF_PX[name]) end)
    if ok and tf then
      S.font_cache[name] = tf
      return tf
    end
  end
  local f = nil
  pcall(function()
    if ctx.fonts then f = ctx.fonts[name] end
  end)
  return f
end

function M.text_w(f, s)
  if not f or type(s) ~= 'string' or s == '' then return 0 end
  local ok, w = pcall(function() return f:measure(s) end)
  if ok and type(w) == 'number' then return w end
  return #s * 11
end

function M.line_h(f, fallback)
  if f then
    local ok, h = pcall(function() return tonumber(f.line_height) end)
    if ok and h and h > 0 then return h end
  end
  return fallback or 24
end

function M.drop_last_utf8(s)
  return (s:gsub('[%z\1-\127\192-\255][\128-\191]*$', ''))
end

function M.fit_single_line(f, s, maxw)
  local txt = tostring(s or '')
  if txt == '' or M.text_w(f, txt) <= maxw then return txt end
  local ellipsis = '...'
  while #txt > 1 and M.text_w(f, txt .. ellipsis) > maxw do
    local shorter = M.drop_last_utf8(txt)
    if shorter == txt or shorter == '' then break end
    txt = shorter
  end
  return txt .. ellipsis
end

function M.draw_text(g, x, y, s, f, col, heavy)
  local opts = { font = f, color = col, bold = true }
  g:text(x, y, s, opts)
  g:text(x + 1, y, s, opts)
  if heavy then
    g:text(x, y + 1, s, opts)
  end
end

-- Word-wrap on ASCII spaces/tabs only (%s matches bytes inside some UTF-8 chars)
function M.wrap_lines(s, f, maxw, max_lines)
  local out = {}
  local raw = tostring(s or '')
  for para in (raw .. '\n'):gmatch('([^\n]*)\n') do
    local line = ''
    for word in para:gmatch('[^ \t]+') do
      local cand = line == '' and word or (line .. ' ' .. word)
      if line ~= '' and M.text_w(f, cand) > maxw then
        out[#out + 1] = line
        line = word
      else
        line = cand
      end
    end
    if line ~= '' or #out == 0 then
      out[#out + 1] = line
    end
  end
  if max_lines and #out > max_lines then
    local trimmed = {}
    for i = 1, max_lines do
      trimmed[i] = out[i]
    end
    trimmed[max_lines] = M.fit_single_line(f, trimmed[max_lines] .. '...', maxw)
    return trimmed
  end
  for i = 1, #out do
    out[i] = M.fit_single_line(f, out[i], maxw)
  end
  return out
end

function M.format_ms(ms)
  local n = tonumber(ms) or 0
  if n < 0 then n = 0 end
  local total_sec = math.floor(n / 1000)
  local mins = math.floor(total_sec / 60)
  local secs = total_sec % 60
  return string.format('%d:%02d', mins, secs)
end

function M.urlenc(s)
  return (tostring(s or ''):gsub('[^A-Za-z0-9%-%._~]', function(c)
    return string.format('%%%02X', c:byte())
  end))
end

function M.now_sec()
  local ok, t = pcall(function() return ctx.clock:now() end)
  if ok and type(t) == 'table' and tonumber(t.epoch_sec) then
    return math.floor(tonumber(t.epoch_sec)), t
  end
  return 0, nil
end

function M.now_ms()
  local ok, t = pcall(function() return ctx.clock:millis() end)
  return ok and tonumber(t) or nil
end

function M.clock_label()
  local _s, t = M.now_sec()
  if t and tonumber(t.hour) then
    return string.format('%02d:%02d', tonumber(t.hour), tonumber(t.minute) or 0)
  end
  return ''
end

function M.files_dir()
  local ok, p = pcall(function() return ctx.files and ctx.files.path end)
  if ok and type(p) == 'string' and p ~= '' then
    return (p:gsub('^/', ''))
  end
  return 'AppFiles/spotifyremote'
end

function M.refresh_ui(mode)
  if mode == 'full' then
    local ok = pcall(function() ctx:invalidate('full') end)
    if ok then return end
  end
  pcall(function() ctx:invalidate() end)
end

function M.keep_wifi(ms)
  pcall(function()
    if ctx.net then ctx.net:keep_wifi(ms) end
  end)
end

function M.json_decode(s)
  if type(s) ~= 'string' or s == '' then return nil end
  local ok, v = pcall(function() return ctx.json:decode(s) end)
  if ok and type(v) == 'table' then return v end
  return nil
end

function M.json_encode(v)
  local ok, s = pcall(function() return ctx.json:encode(v) end)
  if ok and type(s) == 'string' then return s end
  return nil
end

function M.storage_read(name)
  local ok, data = pcall(function() return ctx.storage:read(name) end)
  if ok and type(data) == 'string' then return data end
  return nil
end

function M.storage_write(name, data)
  pcall(function() ctx.storage:write(name, data) end)
end

function M.active_cover_img()
  if S.prefs.show_cover == false or S.cover_img == nil or S.cover_base_url == '' then return nil end
  if S.cover_inv ~= M.should_invert_cover() then return nil end
  return S.cover_img
end

function M.release_cover()
  if S.cover_img then
    local old = S.cover_img
    S.cover_img = nil
    pcall(function() old:release() end)
  end
  S.cover_base_url = ''
  S.cover_inv = nil
  S.cover_fail_key = ''
  S.cover_fail_ms = nil
  pcall(function()
    if ctx.gc and ctx.gc.collect then ctx.gc:collect() end
  end)
end

function M.cover_in_cooldown(want_key)
  if S.cover_fail_key ~= want_key or not S.cover_fail_ms then return false end
  local t = M.now_ms()
  if not t then return false end
  return (t >= S.cover_fail_ms) and ((t - S.cover_fail_ms) < C_CFG.COVER_RETRY_MS)
end

function M.cancel_active_job()
  if S.active_job then
    local j = S.active_job
    S.active_job = nil
    pcall(function() j:cancel() end)
  end
end

function M.cancel_poll()
  if S.poll_timer then
    local t = S.poll_timer
    S.poll_timer = nil
    pcall(function() t:cancel() end)
  end
end

function M.cancel_vol_timer()
  if S.vol_timer then
    local t = S.vol_timer
    S.vol_timer = nil
    pcall(function() t:cancel() end)
  end
end

function M.cancel_theme_sync()
  if S.theme_sync_timer then
    local t = S.theme_sync_timer
    S.theme_sync_timer = nil
    pcall(function() t:cancel() end)
  end
end

function M.key_accepted(ev)
  local ph = ev.phase or ev.action or ev.state
  if ph == 'up' or ph == 'release' or ph == 'released' or ev.pressed == false or ev.down == false then
    return false
  end
  local t = tonumber(ev.time_ms) or M.now_ms()
  if t and S.last_key == ev.key and S.last_key_ms and t - S.last_key_ms >= 0 and t - S.last_key_ms < C_CFG.KEY_GAP_MS then
    return false
  end
  S.last_key, S.last_key_ms = ev.key, t
  return true
end

function M.side_key_dir(k)
  local d = 0
  if k == 'left' or k == 'up' or k == 'page_up' or k == 'prev' or k == 'vol_down' or k == 'volume_down' then
    d = -1
  elseif k == 'right' or k == 'down' or k == 'page_down' or k == 'next' or k == 'vol_up' or k == 'volume_up' then
    d = 1
  end
  return d
end

function M.trim_val(v)
  local s = tostring(v or ''):gsub('\r', ''):match('^%s*(.-)%s*$')
  if #s >= 2 then
    local first, last = s:sub(1, 1), s:sub(-1)
    if (first == '"' and last == '"') or (first == "'" and last == "'") then
      s = s:sub(2, -2)
    end
  end
  return s
end

function M.clean_html(s)
  local txt = tostring(s or '')
  txt = txt:gsub('<[^>]+>', ' ')
  txt = txt:gsub('&amp;', '&'):gsub('&quot;', '"'):gsub('&#x27;', "'"):gsub('&#39;', "'")
  txt = txt:gsub('&lt;', '<'):gsub('&gt;', '>'):gsub('&nbsp;', ' ')
  txt = txt:gsub('[\r\n\t]+', ' '):gsub('%s+', ' ')
  return (txt:match('^%s*(.-)%s*$') or '')
end

function M.format_est_duration(total_tracks)
  local n = tonumber(total_tracks) or 0
  if n <= 0 then return '' end
  local mins = math.floor(n * 3.5 + 0.5)
  if mins < 60 then
    return '~' .. tostring(mins) .. 'm'
  end
  local h = math.floor(mins / 60)
  local m = mins % 60
  return '~' .. tostring(h) .. 'h ' .. tostring(m) .. 'm'
end

function M.release_pl_thumbs(keep_uris)
  local to_del = {}
  for k_uri, v_img in pairs(S.pl_thumbs) do
    if not keep_uris or not keep_uris[k_uri] then
      to_del[#to_del + 1] = { uri = k_uri, img = v_img }
    end
  end
  for _k, entry in ipairs(to_del) do
    S.pl_thumbs[entry.uri] = nil
    if entry.img then
      pcall(function() entry.img:release() end)
    end
  end
end

function M.parse_kv(raw)
  local t = {}
  for line in (tostring(raw or '') .. '\n'):gmatch('([^\n]*)\n') do
    local clean = line:gsub('\r', ''):match('^%s*(.-)%s*$')
    if clean ~= '' and clean:sub(1, 1) ~= '#' and clean:sub(1, 1) ~= ';' then
      local k, v = clean:match('^([%w_]+)%s*[=:]%s*(.-)%s*$')
      if k and v then
        t[k:lower()] = M.trim_val(v)
      end
    end
  end
  return t
end

return M
-- <<< src/util.lua
end

-- >>> src/main.lua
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
-- <<< src/main.lua
