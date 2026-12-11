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
  local was_pick = (S.pl_mode == 'pick_add')
  S.pl_mode = 'browse'
  S.screen = was_pick and 'hub' or (S.pl_return_screen or 'player')
  S.pl_return_screen = 'player'
  U.refresh_ui()
end

function M.open_playlists(return_screen)
  if not ST.has_creds() then
    S.err_msg = 'Put spotify.txt in ' .. U.files_dir() .. ' first.'
    U.refresh_ui()
    return
  end
  S.pl_mode = 'browse'
  S.pl_return_screen = return_screen or 'player'
  S.screen = 'playlists'
  if #S.playlists == 0 then
    S.pl_page = 1
    M.fetch_playlists(0, false)
  else
    U.refresh_ui()
    M.load_visible_thumbs()
  end
end

function M.open_hub()
  if not ST.has_creds() then
    S.err_msg = 'Put spotify.txt in ' .. U.files_dir() .. ' first.'
    U.refresh_ui()
    return
  end
  S.screen = 'hub'
  U.refresh_ui()
end

function M.close_hub()
  S.screen = 'player'
  U.refresh_ui()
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

function M.do_seek(pos_ms)
  if S.busy and not S.busy_silent then return end
  if not ST.has_creds() then return end
  local dur = tonumber(S.track.duration_ms) or 0
  if dur <= 0 then return end
  local target = math.max(0, math.min(dur, math.floor(tonumber(pos_ms) or 0)))
  S.req_seq = S.req_seq + 1
  local seq = S.req_seq
  S.busy = true
  S.busy_silent = true
  S.busy_label = ''
  S.err_msg = ''
  U.keep_wifi(C_CFG.WIFI_KEEP_MS)

  SP.spotify_call(seq, 'PUT', '/v1/me/player/seek?position_ms=' .. tostring(target), nil, false, function(resp, st)
    if st >= 200 and st < 300 then
      S.track.progress_ms = target
      S.track_sync_ms = U.now_ms()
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
  U.cancel_lyrics_timer()
  U.cancel_toast_timer()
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
