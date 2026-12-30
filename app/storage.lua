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
    and type(S.creds.refresh_token) == 'string' and S.creds.refresh_token ~= ''
end

function M.apply_creds_table(kv, source_name)
  local cid = U.sanitize_cred_val(kv.client_id or '')
  local raw_csec = kv.client_secret or ''
  local csec = (U.trim_val(raw_csec) ~= '') and U.sanitize_cred_val(raw_csec) or ''
  local rtok = U.sanitize_cred_val(kv.refresh_token or '')
  if cid == '' or rtok == '' or (U.trim_val(raw_csec) ~= '' and csec == '') then
    return false, source_name .. ' has invalid or missing client_id or refresh_token.'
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
    if type(t.id) == 'string' then S.track.id = t.id end
    if type(t.uri) == 'string' then S.track.uri = t.uri end
    if type(t.title) == 'string' and t.title ~= '' then S.track.title = t.title end
    if type(t.artist) == 'string' then S.track.artist = t.artist end
    if type(t.artist_id) == 'string' then S.track.artist_id = t.artist_id end
    if type(t.artist_name) == 'string' then S.track.artist_name = t.artist_name end
    if type(t.album_id) == 'string' then S.track.album_id = t.album_id end
    if type(t.album_name) == 'string' then S.track.album_name = t.album_name end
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

  -- Remove any leftover v3.3.0 image cache files if present
  local legacy_idx = U.storage_read('img_cache_idx.json')
  if type(legacy_idx) == 'string' and legacy_idx ~= '' then
    local entries = U.json_decode(legacy_idx)
    if type(entries) == 'table' then
      for _k, entry in ipairs(entries) do
        if type(entry) == 'table' and type(entry.k) == 'string' and entry.k ~= '' then
          pcall(function() ctx.storage:remove(entry.k) end)
        end
      end
    end
    pcall(function() ctx.storage:remove('img_cache_idx.json') end)
  end

  local _ok, problem = M.import_creds_file()
  if problem then
    S.err_msg = problem
  end
end

return M
