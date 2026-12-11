-- Synced & plain song lyrics via LRCLIB (lrclib.net) with drift-free local timing.
local C_CFG = require('config')
local S = require('state')
local U = require('util')
local SP = require('spotify')

local M = {}

local PLAIN_PER_PAGE = 14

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
  local idx = 0
  for i = 1, #lines do
    if lines[i].ms <= target then
      idx = i
    else
      break
    end
  end
  return idx
end

function M.plain_total_pages()
  local n = #S.lyrics.plain_lines
  return math.max(1, math.ceil(n / PLAIN_PER_PAGE))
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
      delay = math.max(1200, dur - est + 1200)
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

local function apply_lrclib_entry(d, want_key, title, artist)
  local inst = (type(d) == 'table' and d.instrumental == true)
  local synced_raw = (type(d) == 'table' and type(d.syncedLyrics) == 'string') and d.syncedLyrics or ''
  local plain_raw = (type(d) == 'table' and type(d.plainLyrics) == 'string') and d.plainLyrics or ''
  local lrc = (synced_raw ~= '') and U.parse_lrc(synced_raw) or {}
  local plain = build_plain_lines(plain_raw, lrc)
  if not inst and #lrc == 0 and #plain == 0 then
    return false
  end
  S.lyrics = {
    track_key = want_key,
    title = title,
    artist = artist,
    synced = (#lrc > 0),
    instrumental = inst and #lrc == 0 and #plain == 0,
    lines = lrc,
    plain_lines = plain,
    page = 1,
    cur_idx = (#lrc > 0) and M.find_active_index(lrc, M.estimated_progress_ms()) or 0,
    manual = false,
    loading = false,
    err = '',
  }
  return true
end

local function fetch_lyrics_search(seq, want_key, title, artist)
  local url = C_CFG.LRCLIB_BASE .. '/api/search?track_name=' .. U.urlenc(title)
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
    local best = nil
    if type(d) == 'table' then
      for _k, entry in ipairs(d) do
        if type(entry) == 'table' and type(entry.syncedLyrics) == 'string' and entry.syncedLyrics ~= '' then
          best = entry
          break
        end
      end
      if not best then
        for _k, entry in ipairs(d) do
          if type(entry) == 'table' and ((type(entry.plainLyrics) == 'string' and entry.plainLyrics ~= '') or entry.instrumental == true) then
            best = entry
            break
          end
        end
      end
    end
    if best and apply_lrclib_entry(best, want_key, title, artist) then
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
  if not force and S.lyrics.track_key == want_key and (#S.lyrics.lines > 0 or #S.lyrics.plain_lines > 0 or S.lyrics.instrumental) then
    S.lyrics.err = ''
    S.lyrics.cur_idx = S.lyrics.synced and M.find_active_index(S.lyrics.lines, M.estimated_progress_ms()) or 0
    U.refresh_ui()
    M.schedule_lyrics_tick()
    return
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
  U.refresh_ui()
  M.schedule_lyrics_tick()
end

function M.step_lyrics_page(delta)
  if S.lyrics.loading then return end
  if S.lyrics.synced and not S.lyrics.manual then
    local max_i = #S.lyrics.lines
    local cur = math.max(1, math.min(max_i, S.lyrics.cur_idx))
    local target_line = math.max(1, math.min(max_i, cur))
    S.lyrics.manual = true
    local tp = M.plain_total_pages()
    local approx = math.max(1, math.min(tp, math.ceil((target_line / math.max(1, max_i)) * tp)))
    S.lyrics.page = math.max(1, math.min(tp, approx + delta))
    U.cancel_lyrics_timer()
    U.refresh_ui()
    return
  end
  local tp = M.plain_total_pages()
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
    U.cancel_lyrics_timer()
    U.refresh_ui()
  end
end

S.hooks.on_track_changed = function()
  if S.screen == 'lyrics' then
    M.fetch_lyrics(true)
  end
end

S.hooks.on_lyrics_sync = function()
  if S.screen == 'lyrics' and S.lyrics.synced and not S.lyrics.manual then
    S.lyrics.cur_idx = M.find_active_index(S.lyrics.lines, M.estimated_progress_ms())
    M.schedule_lyrics_tick()
  end
end

return M
