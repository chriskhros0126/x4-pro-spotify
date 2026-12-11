-- Spotify Web API client, OAuth refresh, album art fetch, and quiet polling.
local C_CFG = require('config')
local S = require('state')
local U = require('util')
local ST = require('storage')
local CACHE = require('cache')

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
    if context == 'playlists' or context == 'recent' or context == 'top' then
      return 'Permission needed: re-run SpotifyLogin.exe'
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

M.pick_cover_url = U.pick_cover_url
M.pick_thumb_url = U.pick_thumb_url

function M.cover_request_url(orig_url, size_px, inv_override)
  if not U.is_safe_https_url(orig_url) then return '' end
  local inv = inv_override
  if inv == nil then inv = U.should_invert_cover() end
  local sz = math.floor(tonumber(size_px) or U.cover_box_size())
  local is_bw = (S.prefs.cover_mode == 'bw')
  local con = is_bw and '25' or '15'
  local sharp = is_bw and '1.5' or '1.2'
  local q = (sz <= 160) and '82' or '88'
  local base = 'https://images.weserv.nl/?url=' .. U.urlenc(orig_url)
    .. '&w=' .. tostring(sz) .. '&h=' .. tostring(sz)
    .. '&fit=cover&output=jpg&q=' .. q .. '&gam=1.25&con=' .. con .. '&sharp=' .. sharp
  if inv then
    return base .. '&sat=0&filt=negate'
  end
  return base .. '&filt=greyscale'
end

function M.fetch_cover(seq, url, prev_snap, fallback_direct, inv_target, weserv_retry)
  if url == '' or S.prefs.show_cover == false or not U.is_safe_https_url(url) then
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
  -- Release any previous cover bitmap before decode or TLS to free ESP32-S3 heap
  if S.cover_img ~= nil then
    U.release_cover()
  end
  local sz = U.cover_box_size()
  local ckey = CACHE.make_key(url, sz, want_inv, S.prefs.cover_mode)
  if not fallback_direct then
    local cached = CACHE.get(ckey, false)
    if cached then
      local cimg = U.decode_image(cached, 512)
      if cimg then
        S.cover_img = cimg
        S.cover_base_url = url
        S.cover_inv = want_inv
        S.cover_fail_key = ''
        S.cover_fail_ms = nil
        M.finish_busy(nil, (not S.busy_silent) or prev_snap ~= M.track_snapshot())
        return
      else
        CACHE.evict(ckey)
      end
    end
  end
  S.cover_base_url = url
  local req_url = fallback_direct and url or M.cover_request_url(url, sz, want_inv)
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
        if not fallback_direct then
          CACHE.put(ckey, resp.body, false)
        end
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

function M.seek_ms(pos_ms, on_done)
  if (S.busy and not S.busy_silent) or not ST.has_creds() then return false end
  local dur = tonumber(S.track.duration_ms) or 0
  if dur <= 0 then return false end
  local target = math.max(0, math.min(dur, math.floor(tonumber(pos_ms) or 0)))
  S.req_seq = S.req_seq + 1
  local seq = S.req_seq
  S.busy = true
  S.busy_silent = true
  S.busy_label = ''
  S.err_msg = ''
  U.keep_wifi(C_CFG.WIFI_KEEP_MS)

  M.spotify_call(seq, 'PUT', '/v1/me/player/seek?position_ms=' .. tostring(target), nil, false, function(resp, st)
    if st >= 200 and st < 300 then
      S.track.progress_ms = target
      S.track_sync_ms = U.now_ms()
      ST.save_track()
      if type(on_done) == 'function' then
        M.finish_busy(nil, false)
        on_done(true, nil)
      else
        U.refresh_ui()
        M.schedule_follow_up(seq, 600, nil, true)
      end
    else
      local msg = M.parse_spotify_error(resp)
      if type(on_done) == 'function' then
        M.finish_busy(msg, false)
        on_done(false, msg)
      else
        M.finish_busy(msg, true)
      end
    end
  end)
  return true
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
      S.track.id = ''
      S.track.uri = ''
      S.track.title = 'Nothing Playing'
      S.track.artist = 'Open Spotify on a device'
      S.track.artist_id = ''
      S.track.artist_name = ''
      S.track.album_id = ''
      S.track.album_name = ''
      S.track.device = ''
      S.track.device_id = ''
      S.track.is_playing = false
      S.track.cover_url = ''
      S.track.progress_ms = 0
      S.track.duration_ms = 0
      S.track.context_uri = ''
      S.track.updated_at = U.clock_label()
      S.track_sync_ms = U.now_ms()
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

    local prev_uri = S.track.uri or ''
    local item = d.item
    local title, artist, img_url, dur = 'Nothing Playing', '', '', 0
    local tid, turi, aid, aname, alid, alname = '', '', '', '', '', ''
    if type(item) == 'table' then
      title = tostring(item.name or 'Unknown Title')
      tid = type(item.id) == 'string' and item.id or ''
      turi = type(item.uri) == 'string' and item.uri or ''
      dur = math.floor(tonumber(item.duration_ms) or 0)
      if type(item.artists) == 'table' and #item.artists > 0 then
        local names = {}
        for _k, a in ipairs(item.artists) do
          if type(a) == 'table' and type(a.name) == 'string' and a.name ~= '' then
            names[#names + 1] = a.name
            if aname == '' then
              aname = a.name
              aid = type(a.id) == 'string' and a.id or ''
            end
          end
        end
        artist = table.concat(names, ', ')
        if type(item.album) == 'table' then
          img_url = M.pick_cover_url(item.album.images)
          alid = type(item.album.id) == 'string' and item.album.id or ''
          alname = type(item.album.name) == 'string' and item.album.name or ''
        end
      elseif type(item.show) == 'table' then
        artist = tostring(item.show.name or 'Podcast')
        aname = artist
        img_url = M.pick_cover_url(item.images)
      end
      if artist == '' then artist = 'Unknown Artist' end
    else
      artist = 'Start playback on a Spotify device'
    end

    S.track.id = tid
    S.track.uri = turi
    S.track.title = title
    S.track.artist = artist
    S.track.artist_id = aid
    S.track.artist_name = aname
    S.track.album_id = alid
    S.track.album_name = alname
    S.track.device = (type(d.device) == 'table' and type(d.device.name) == 'string') and d.device.name or ''
    S.track.device_id = (type(d.device) == 'table' and type(d.device.id) == 'string') and d.device.id or ''
    S.track.is_playing = (d.is_playing == true)
    S.track.cover_url = img_url
    S.track.progress_ms = math.floor(tonumber(d.progress_ms) or 0)
    S.track.duration_ms = dur
    S.track_sync_ms = U.now_ms()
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

    local track_changed = (S.track.uri ~= '' and S.track.uri ~= prev_uri)
    if S.screen ~= 'player' then
      -- Skip off-screen cover TLS download so foreground actions (e.g. lyrics fetch) start immediately
      if S.cover_base_url ~= img_url then
        U.release_cover()
      end
      M.finish_busy(nil, (not silent) or prev_snap ~= M.track_snapshot())
      if track_changed and S.hooks.on_track_changed then
        S.hooks.on_track_changed()
      elseif S.hooks.on_lyrics_sync then
        S.hooks.on_lyrics_sync()
      end
      return
    end

    if track_changed and S.hooks.on_track_changed then
      S.hooks.on_track_changed()
    elseif S.hooks.on_lyrics_sync then
      S.hooks.on_lyrics_sync()
    end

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
        if not S.leaving and (S.screen == 'player' or S.screen == 'lyrics') and not S.busy and not S.vol_timer and ST.has_creds() then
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
