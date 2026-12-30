-- Synced & plain song lyrics via LRCLIB (lrclib.net) with LRU caching and tap-to-seek.
local C_CFG = require('config')
local S = require('state')
local U = require('util')
local SP = require('spotify')

local M = {}

local PLAIN_PER_PAGE = C_CFG.LYRICS_PLAIN_PER_PAGE or 14

local function build_plain_lines(raw_text, lrc_lines)
  local txt = tostring(raw_text or '')
  if txt == '' and type(lrc_lines) == 'table' and #lrc_lines > 0 then
    local buf = {}
    for _k, ln in ipairs(lrc_lines) do
      buf[#buf + 1] = ln.text
    end
    txt = table.concat(buf, '\n')
  end
  if txt == '' then return {} end
  local W = U.screen_size()
  local fs = U.get_font('small')
  return U.wrap_lines(txt, fs, W - 48)
end

local function current_track_key()
  local title = S.track.title or ''
  local artist = (S.track.artist_name ~= '' and S.track.artist_name) or (S.track.artist or '')
  local dur = math.floor((tonumber(S.track.duration_ms) or 0) / 1000)
  return title .. '|' .. artist .. '|' .. tostring(dur)
end

local function clean_search_title(title)
  local s = tostring(title or '')
  s = s:gsub('%s*%([^)]*[Rr]emaster[^)]*%)', '')
  s = s:gsub('%s*%[[^%]]*[Rr]emaster[^%]]*%]', '')
  s = s:gsub('%s*%([^)]*[Ff]eat%.?[^)]*%)', '')
  s = s:gsub('%s*%([^)]*[Ff]t%.?[^)]*%)', '')
  s = s:gsub('%s*%[[^%]]*[Dd]eluxe[^%]]*%]', '')
  s = s:gsub('%s*%-%s*[Rr]emaster.*$', '')
  return U.trim_val(s)
end

local function lyrics_cache_get(want_key)
  for i = 1, #S.lyrics_cache do
    local c = S.lyrics_cache[i]
    if c.track_key == want_key then
      if i < #S.lyrics_cache then
        table.remove(S.lyrics_cache, i)
        S.lyrics_cache[#S.lyrics_cache + 1] = c
      end
      return c
    end
  end
  return nil
end

local function lyrics_cache_put(entry)
  if not entry or entry.track_key == '' then return end
  for i = 1, #S.lyrics_cache do
    if S.lyrics_cache[i].track_key == entry.track_key then
      table.remove(S.lyrics_cache, i)
      break
    end
  end
  S.lyrics_cache[#S.lyrics_cache + 1] = entry
  while #S.lyrics_cache > (C_CFG.LYRICS_CACHE_MAX or 6) do
    table.remove(S.lyrics_cache, 1)
  end
end

function M.estimated_progress_ms()
  local base = tonumber(S.track.progress_ms) or 0
  if S.track.is_playing and S.track_sync_ms then
    local now = U.now_ms()
    if now and now >= S.track_sync_ms then
      base = base + (now - S.track_sync_ms)
    end
  end
  local dur = tonumber(S.track.duration_ms) or 0
  if dur > 0 and base > dur then base = dur end
  return math.max(0, base)
end

function M.find_active_index(lines, pos_ms)
  if type(lines) ~= 'table' or #lines == 0 then return 0 end
  local target = (tonumber(pos_ms) or 0) + 250
  local lo, hi, idx = 1, #lines, 0
  while lo <= hi do
    local mid = math.floor((lo + hi) / 2)
    if lines[mid].ms <= target then
      idx = mid
      lo = mid + 1
    else
      hi = mid - 1
    end
  end
  return idx
end

function M.plain_total_pages()
  local n = #S.lyrics.plain_lines
  return math.max(1, math.ceil(n / PLAIN_PER_PAGE))
end

function M.total_pages()
  if S.lyrics.synced then
    local per = C_CFG.LYRICS_MANUAL_SYNCED_PER_PAGE or 8
    return math.max(1, math.ceil(#S.lyrics.lines / per))
  end
  return M.plain_total_pages()
end

function M.page_for_line(idx)
  local per = C_CFG.LYRICS_MANUAL_SYNCED_PER_PAGE or 8
  local tp = M.total_pages()
  return math.max(1, math.min(tp, math.ceil(math.max(1, idx or 1) / per)))
end

function M.schedule_lyrics_tick()
  U.cancel_lyrics_timer()
  if S.leaving or S.screen ~= 'lyrics' or not S.lyrics.synced or S.lyrics.manual then
    return
  end
  local lines = S.lyrics.lines
  if #lines == 0 then return end
  local est = M.estimated_progress_ms()
  S.lyrics.cur_idx = M.find_active_index(lines, est)
  if not S.track.is_playing then return end

  local delay = nil
  local is_end = false
  local next_line = lines[S.lyrics.cur_idx + 1]
  if next_line then
    delay = math.max(C_CFG.LYRICS_MIN_STEP_MS, math.min(15000, next_line.ms - est + 50))
  else
    local dur = tonumber(S.track.duration_ms) or 0
    if dur > 0 and est < dur + 1500 then
      delay = math.max(400, dur - est + 350)
      is_end = true
    end
  end
  if not delay then return end

  local ok, tm = pcall(function()
    return ctx:after(delay, function()
      pcall(function()
        S.lyrics_timer = nil
        if S.leaving or S.screen ~= 'lyrics' or S.lyrics.manual then return end
        if is_end then
          if not S.busy then SP.fetch_state(nil, nil, true) end
          return
        end
        S.lyrics.cur_idx = M.find_active_index(S.lyrics.lines, M.estimated_progress_ms())
        U.refresh_ui()
        M.schedule_lyrics_tick()
      end)
    end)
  end)
  if ok and tm then S.lyrics_timer = tm end
end

local function activate_cached_entry(c, cur_title, cur_artist)
  local synced = (c.synced == true)
  local cur_idx = synced and M.find_active_index(c.lines, M.estimated_progress_ms()) or 0
  S.lyrics = {
    track_key = c.track_key,
    title = (cur_title and cur_title ~= '') and cur_title or c.title,
    artist = (cur_artist and cur_artist ~= '') and cur_artist or c.artist,
    synced = synced,
    instrumental = (c.instrumental == true),
    lines = c.lines,
    plain_lines = c.plain_lines,
    page = 1,
    cur_idx = cur_idx,
    manual = false,
    loading = false,
    err = '',
  }
  if synced then
    S.lyrics.page = M.page_for_line(cur_idx)
  end
end

local function apply_lrclib_entry(d, want_key, title, artist)
  local inst = (type(d) == 'table' and d.instrumental == true)
  local synced_raw = (type(d) == 'table' and type(d.syncedLyrics) == 'string') and d.syncedLyrics or ''
  local plain_raw = (type(d) == 'table' and type(d.plainLyrics) == 'string') and d.plainLyrics or ''
  local lrc = (synced_raw ~= '') and U.parse_lrc(synced_raw) or {}
  local plain = build_plain_lines(plain_raw, lrc)
  if not inst and #lrc == 0 and #plain == 0 then
    return false
  end
  local entry = {
    track_key = want_key,
    title = title,
    artist = artist,
    synced = (#lrc > 0),
    instrumental = (inst and #lrc == 0 and #plain == 0),
    lines = lrc,
    plain_lines = plain,
  }
  lyrics_cache_put(entry)
  activate_cached_entry(entry, title, artist)
  return true
end

local function fetch_lyrics_search(seq, want_key, title, artist)
  local qtitle = clean_search_title(title)
  if qtitle == '' then qtitle = title end
  local url = C_CFG.LRCLIB_BASE .. '/api/search?track_name=' .. U.urlenc(qtitle)
    .. '&artist_name=' .. U.urlenc(artist)
  SP.net_send(seq, {
    url = url,
    method = 'GET',
    headers = { ['User-Agent'] = C_CFG.LRCLIB_UA, ['Accept'] = 'application/json' },
  }, function(resp)
    S.lyrics.loading = false
    if not resp or not resp.ok then
      local e = resp and resp.err or 'no answer'
      S.lyrics.err = (e == 'no_network') and 'No Wi-Fi connection.' or ('Lyrics error: ' .. tostring(e))
      SP.finish_busy(nil, S.screen == 'lyrics')
      return
    end
    local d = U.json_decode(resp.body)
    local best_synced, best_diff = nil, 999999
    local target_dur = math.floor((tonumber(S.track.duration_ms) or 0) / 1000)
    local first_plain = nil
    if type(d) == 'table' then
      for _k, entry in ipairs(d) do
        if type(entry) == 'table' then
          if type(entry.syncedLyrics) == 'string' and entry.syncedLyrics ~= '' then
            local edur = tonumber(entry.duration)
            if target_dur > 0 and edur then
              local diff = math.abs(edur - target_dur)
              if not best_synced or diff < best_diff then
                best_synced = entry
                best_diff = diff
              end
            elseif not best_synced then
              best_synced = entry
            end
          elseif not first_plain and ((type(entry.plainLyrics) == 'string' and entry.plainLyrics ~= '') or entry.instrumental == true) then
            first_plain = entry
          end
        end
      end
    end
    local best = best_synced or first_plain
    if best and apply_lrclib_entry(best, want_key, title, S.lyrics.artist) then
      SP.finish_busy(nil, S.screen == 'lyrics')
      M.schedule_lyrics_tick()
    else
      S.lyrics.track_key = want_key
      S.lyrics.synced = false
      S.lyrics.lines = {}
      S.lyrics.plain_lines = {}
      S.lyrics.err = 'No lyrics found for this track.'
      SP.finish_busy(nil, S.screen == 'lyrics')
    end
  end)
end

function M.fetch_lyrics(force)
  local title = S.track.title or ''
  local artist = (S.track.artist_name ~= '' and S.track.artist_name) or (S.track.artist or '')
  if title == '' or title == 'Tap Refresh' or title == 'Nothing Playing' then
    S.lyrics.loading = false
    S.lyrics.err = 'No track playing.'
    U.refresh_ui()
    return
  end
  local want_key = current_track_key()
  if not force then
    if S.lyrics.track_key == want_key and (#S.lyrics.lines > 0 or #S.lyrics.plain_lines > 0 or S.lyrics.instrumental) then
      S.lyrics.err = ''
      S.lyrics.cur_idx = S.lyrics.synced and M.find_active_index(S.lyrics.lines, M.estimated_progress_ms()) or 0
      U.refresh_ui()
      M.schedule_lyrics_tick()
      return
    end
    local cached = lyrics_cache_get(want_key)
    if cached then
      activate_cached_entry(cached, title, S.track.artist or artist)
      U.refresh_ui()
      M.schedule_lyrics_tick()
      return
    end
  end

  U.cancel_lyrics_timer()
  S.req_seq = S.req_seq + 1
  local seq = S.req_seq
  S.lyrics = {
    track_key = '',
    title = title,
    artist = S.track.artist or artist,
    synced = false,
    instrumental = false,
    lines = {},
    plain_lines = {},
    page = 1,
    cur_idx = 0,
    manual = false,
    loading = true,
    err = '',
  }
  S.busy = true
  S.busy_silent = true
  S.busy_label = ''
  U.keep_wifi(C_CFG.WIFI_KEEP_MS)
  U.refresh_ui()

  local dur = math.floor((tonumber(S.track.duration_ms) or 0) / 1000)
  local url = C_CFG.LRCLIB_BASE .. '/api/get?track_name=' .. U.urlenc(title)
    .. '&artist_name=' .. U.urlenc(artist)
  if (S.track.album_name or '') ~= '' then
    url = url .. '&album_name=' .. U.urlenc(S.track.album_name)
  end
  if dur >= 1 and dur <= 3600 then
    url = url .. '&duration=' .. tostring(dur)
  end

  SP.net_send(seq, {
    url = url,
    method = 'GET',
    headers = { ['User-Agent'] = C_CFG.LRCLIB_UA, ['Accept'] = 'application/json' },
  }, function(resp)
    if not resp or not resp.ok then
      S.lyrics.loading = false
      local e = resp and resp.err or 'no answer'
      S.lyrics.err = (e == 'no_network') and 'No Wi-Fi connection.' or ('Lyrics error: ' .. tostring(e))
      SP.finish_busy(nil, S.screen == 'lyrics')
      return
    end
    local st = tonumber(resp.status) or 0
    local d = (st == 200) and U.json_decode(resp.body) or nil
    if d and apply_lrclib_entry(d, want_key, title, S.lyrics.artist) then
      SP.finish_busy(nil, S.screen == 'lyrics')
      M.schedule_lyrics_tick()
    else
      fetch_lyrics_search(seq, want_key, title, artist)
    end
  end)
end

function M.open_lyrics()
  S.screen = 'lyrics'
  S.lyrics.manual = false
  M.fetch_lyrics(false)
end

function M.close_lyrics()
  U.cancel_lyrics_timer()
  S.screen = 'player'
  U.refresh_ui()
end

function M.resync_lyrics()
  if not S.lyrics.synced then
    M.fetch_lyrics(true)
    return
  end
  S.lyrics.manual = false
  S.lyrics.cur_idx = M.find_active_index(S.lyrics.lines, M.estimated_progress_ms())
  S.lyrics.page = M.page_for_line(S.lyrics.cur_idx)
  U.refresh_ui()
  M.schedule_lyrics_tick()
end

function M.step_lyrics_page(delta)
  if S.lyrics.loading then return end
  if S.lyrics.synced and not S.lyrics.manual then
    local tp = M.total_pages()
    local cur_page = M.page_for_line(S.lyrics.cur_idx)
    S.lyrics.manual = true
    S.lyrics.page = math.max(1, math.min(tp, cur_page + delta))
    U.cancel_lyrics_timer()
    U.refresh_ui()
    return
  end
  local tp = M.total_pages()
  local target = S.lyrics.page + delta
  if target < 1 or target > tp then return end
  S.lyrics.page = target
  U.refresh_ui()
end

function M.toggle_follow()
  if not S.lyrics.synced then
    M.fetch_lyrics(true)
    return
  end
  if S.lyrics.manual then
    M.resync_lyrics()
  else
    S.lyrics.manual = true
    S.lyrics.page = M.page_for_line(S.lyrics.cur_idx)
    U.cancel_lyrics_timer()
    U.refresh_ui()
  end
end

function M.seek_to_line(idx)
  if S.lyrics.loading or not S.lyrics.synced then return end
  local line = S.lyrics.lines[idx]
  if not line then return end
  local target_ms = math.max(0, math.floor(tonumber(line.ms) or 0))
  local prev_progress = S.track.progress_ms
  local prev_sync = S.track_sync_ms
  local prev_idx = S.lyrics.cur_idx
  local prev_manual = S.lyrics.manual
  local prev_page = S.lyrics.page

  S.track.progress_ms = target_ms
  S.track_sync_ms = U.now_ms()
  S.lyrics.cur_idx = idx
  S.lyrics.manual = false
  S.lyrics.page = M.page_for_line(idx)
  U.cancel_lyrics_timer()
  U.refresh_ui()

  local sent = SP.seek_ms(target_ms, function(ok, err_msg)
    if not ok then
      S.track.progress_ms = prev_progress
      S.track_sync_ms = prev_sync
      S.lyrics.cur_idx = prev_idx
      S.lyrics.manual = prev_manual
      S.lyrics.page = prev_page
      if err_msg and err_msg ~= '' then
        U.show_toast(err_msg)
      else
        U.refresh_ui()
      end
      if not S.lyrics.manual then M.schedule_lyrics_tick() end
      return
    end
    if S.screen == 'lyrics' then
      S.lyrics.cur_idx = M.find_active_index(S.lyrics.lines, M.estimated_progress_ms())
      U.refresh_ui()
      M.schedule_lyrics_tick()
    end
  end)
  if not sent then
    S.track.progress_ms = prev_progress
    S.track_sync_ms = prev_sync
    S.lyrics.cur_idx = prev_idx
    S.lyrics.manual = prev_manual
    S.lyrics.page = prev_page
    U.refresh_ui()
    if not S.lyrics.manual then M.schedule_lyrics_tick() end
  end
end

S.hooks.on_track_changed = function()
  if S.screen == 'lyrics' then
    M.fetch_lyrics(false)
  end
end

S.hooks.on_lyrics_sync = function()
  if S.screen == 'lyrics' and S.lyrics.synced and not S.lyrics.manual then
    S.lyrics.cur_idx = M.find_active_index(S.lyrics.lines, M.estimated_progress_ms())
    M.schedule_lyrics_tick()
  end
end

return M
