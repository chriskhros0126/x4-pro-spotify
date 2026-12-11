-- Browsing screens & actions: Queue, Playlist/Album Tracks, Search, Recent, Top Charts, Artist.
local C_CFG = require('config')
local S = require('state')
local U = require('util')
local ST = require('storage')
local SP = require('spotify')
local A = require('actions')
local CARDS = require('cards')

local M = {}

local VALID_SEARCH_TABS = { track = true, album = true, artist = true, playlist = true }
local VALID_TOP_KINDS = { tracks = true, artists = true }
local VALID_TOP_RANGES = { short_term = true, medium_term = true, long_term = true }

local function play_body_for_uri(uri, ctx_uri)
  if ctx_uri and ctx_uri ~= '' and uri ~= '' then
    return U.json_encode({ context_uri = ctx_uri, offset = { uri = uri } })
  elseif uri:find(':track:', 1, true) or uri:find(':episode:', 1, true) then
    return U.json_encode({ uris = { uri } })
  elseif uri ~= '' then
    return U.json_encode({ context_uri = uri })
  end
  return nil
end

function M.play_uri(uri, label, ctx_uri, return_to_player)
  if (S.busy and not S.busy_silent) or not ST.has_creds() then return end
  if type(uri) ~= 'string' or uri == '' then return end
  local payload = play_body_for_uri(uri, ctx_uri)
  if not payload then return end
  S.req_seq = S.req_seq + 1
  local seq = S.req_seq
  S.busy = true
  S.busy_silent = true
  S.busy_label = ''
  S.err_msg = ''
  if return_to_player then
    CARDS.cancel_thumbs(true)
    S.screen = 'player'
  end
  U.keep_wifi(C_CFG.WIFI_KEEP_MS)
  if return_to_player then U.refresh_ui() end

  SP.spotify_call(seq, 'PUT', '/v1/me/player/play', payload, false, function(resp, st)
    if st >= 200 and st < 300 then
      S.track.is_playing = true
      if ctx_uri and ctx_uri ~= '' then
        S.track.context_uri = ctx_uri
      end
      ST.save_track()
      if not return_to_player and label and label ~= '' then
        U.show_toast('Playing: ' .. label)
      end
      SP.schedule_follow_up(seq, 700, nil, true)
    else
      SP.finish_busy(SP.parse_spotify_error(resp), true)
    end
  end)
end

function M.add_to_queue(uri, label)
  if (S.busy and not S.busy_silent) or not ST.has_creds() then return end
  if type(uri) ~= 'string' or uri == '' then return end
  S.req_seq = S.req_seq + 1
  local seq = S.req_seq
  S.busy = true
  S.busy_silent = true
  S.busy_label = ''
  U.keep_wifi(C_CFG.WIFI_KEEP_MS)

  SP.spotify_call(seq, 'POST', '/v1/me/player/queue?uri=' .. U.urlenc(uri), nil, false, function(resp, st)
    if st >= 200 and st < 300 then
      SP.finish_busy(nil, false)
      U.show_toast('Queued: ' .. (label and label ~= '' and label or 'Track'))
    else
      SP.finish_busy(SP.parse_spotify_error(resp), false)
      U.show_toast(S.err_msg ~= '' and S.err_msg or 'Queue failed.')
    end
  end)
end

-- Tracklist pagination & actions (Queue / Playlist Tracks / Album Tracks / Recently Played)
function M.list_total_pages()
  local count = math.max(#S.list.items, S.list.total or 0)
  if S.list.mode == 'queue' or S.list.mode == 'recent' then
    count = #S.list.items
  end
  return math.max(1, math.ceil(count / C_CFG.LIST_PER_PAGE))
end

function M.close_tracklist()
  local ret = S.list.return_screen or 'player'
  S.screen = ret
  U.refresh_ui()
  if CARDS.is_thumb_screen() then
    CARDS.load_active_thumbs()
  else
    CARDS.cancel_thumbs(true)
  end
end

function M.play_list_item(item)
  if not item or item.uri == '' then return end
  local ctx_uri = (S.list.mode == 'playlist' or S.list.mode == 'album') and S.list.context_uri or nil
  M.play_uri(item.uri, item.name, ctx_uri, true)
end

function M.play_list_context()
  if S.list.context_uri == '' then return end
  M.play_uri(S.list.context_uri, S.list.title, nil, true)
end

function M.fetch_queue()
  if S.busy and not S.busy_silent then return end
  if not ST.has_creds() then return end
  CARDS.cancel_thumbs(true)
  S.req_seq = S.req_seq + 1
  local seq = S.req_seq
  S.list.loading = true
  S.list.err = ''
  S.busy = true
  S.busy_silent = true
  U.keep_wifi(C_CFG.WIFI_KEEP_MS)
  U.refresh_ui()

  SP.spotify_call(seq, 'GET', '/v1/me/player/queue', nil, false, function(resp, st)
    S.list.loading = false
    if st ~= 200 then
      S.list.err = SP.parse_spotify_error(resp)
      SP.finish_busy(nil, S.screen == 'tracklist')
      return
    end
    local d = U.json_decode(resp.body)
    if type(d) ~= 'table' then
      S.list.err = 'Could not read queue.'
      SP.finish_busy(nil, S.screen == 'tracklist')
      return
    end
    local out = {}
    if type(d.queue) == 'table' then
      for _k, raw in ipairs(d.queue) do
        local tr = U.extract_track_item(raw)
        if tr then out[#out + 1] = tr end
      end
    end
    S.list.items = out
    S.list.total = #out
    SP.finish_busy(nil, S.screen == 'tracklist')
    CARDS.load_active_thumbs()
  end)
end

function M.open_queue(return_screen)
  S.list = {
    mode = 'queue',
    title = 'Up Next',
    context_uri = '',
    playlist_id = '',
    album_id = '',
    album_thumb_url = '',
    items = {},
    total = 0,
    page = 1,
    loading = true,
    err = '',
    return_screen = return_screen or 'player',
  }
  S.screen = 'tracklist'
  M.fetch_queue()
end

function M.fetch_playlist_tracks(pl_id, offset, append, use_legacy_tracks)
  if S.busy and not S.busy_silent then return end
  if not ST.has_creds() or pl_id == '' then return end
  CARDS.cancel_thumbs(not append)
  S.req_seq = S.req_seq + 1
  local seq = S.req_seq
  S.list.loading = true
  S.list.err = ''
  S.busy = true
  S.busy_silent = true
  U.keep_wifi(C_CFG.WIFI_KEEP_MS)
  if not append then U.refresh_ui() end

  local sub = use_legacy_tracks and 'tracks' or 'items'
  local path = '/v1/playlists/' .. U.urlenc(pl_id) .. '/' .. sub .. '?limit=24&offset=' .. tostring(offset or 0)
  SP.spotify_call(seq, 'GET', path, nil, false, function(resp, st)
    if (st == 404 or st == 405) and not use_legacy_tracks then
      S.busy = false
      M.fetch_playlist_tracks(pl_id, offset, append, true)
      return
    end
    S.list.loading = false
    if st ~= 200 then
      S.list.err = SP.parse_spotify_error(resp, 'playlists')
      SP.finish_busy(nil, S.screen == 'tracklist')
      return
    end
    local d = U.json_decode(resp.body)
    if type(d) ~= 'table' or type(d.items) ~= 'table' then
      S.list.err = 'Could not read playlist tracks.'
      SP.finish_busy(nil, S.screen == 'tracklist')
      return
    end
    if not append then S.list.items = {} end
    for _k, entry in ipairs(d.items) do
      if type(entry) == 'table' then
        local raw = entry.item or entry.track or entry
        local tr = U.extract_track_item(raw)
        if tr then
          S.list.items[#S.list.items + 1] = tr
        end
      end
    end
    S.list.total = math.floor(tonumber(d.total) or #S.list.items)
    SP.finish_busy(nil, S.screen == 'tracklist')
    CARDS.load_active_thumbs()
  end)
end

function M.open_playlist_tracks(pl, return_screen)
  if not pl then return end
  S.list = {
    mode = 'playlist',
    title = pl.name or 'Playlist',
    context_uri = pl.uri or '',
    playlist_id = pl.id or '',
    album_id = '',
    album_thumb_url = '',
    items = {},
    total = tonumber(pl.total) or 0,
    page = 1,
    loading = true,
    err = '',
    return_screen = return_screen or 'playlists',
  }
  S.screen = 'tracklist'
  M.fetch_playlist_tracks(pl.id or '', 0, false, false)
end

function M.fetch_album_tracks(album_id)
  if S.busy and not S.busy_silent then return end
  if not ST.has_creds() or album_id == '' then return end
  CARDS.cancel_thumbs(true)
  S.req_seq = S.req_seq + 1
  local seq = S.req_seq
  S.list.loading = true
  S.list.err = ''
  S.busy = true
  S.busy_silent = true
  U.keep_wifi(C_CFG.WIFI_KEEP_MS)
  U.refresh_ui()

  local path = '/v1/albums/' .. U.urlenc(album_id) .. '/tracks?limit=30'
  SP.spotify_call(seq, 'GET', path, nil, false, function(resp, st)
    S.list.loading = false
    if st ~= 200 then
      S.list.err = SP.parse_spotify_error(resp)
      SP.finish_busy(nil, S.screen == 'tracklist')
      return
    end
    local d = U.json_decode(resp.body)
    if type(d) ~= 'table' or type(d.items) ~= 'table' then
      S.list.err = 'Could not read album tracks.'
      SP.finish_busy(nil, S.screen == 'tracklist')
      return
    end
    local out = {}
    for _k, raw in ipairs(d.items) do
      local tr = U.extract_track_item(raw)
      if tr then
        tr.album_id = album_id
        tr.album_name = S.list.title
        tr.thumb_url = (tr.thumb_url and tr.thumb_url ~= '') and tr.thumb_url or (S.list.album_thumb_url or '')
        out[#out + 1] = tr
      end
    end
    S.list.items = out
    S.list.total = math.floor(tonumber(d.total) or #out)
    SP.finish_busy(nil, S.screen == 'tracklist')
    CARDS.load_active_thumbs()
  end)
end

function M.open_album_tracks(album_id, album_name, return_screen, album_thumb_url)
  if not album_id or album_id == '' then
    U.show_toast('No album info for this item.')
    return
  end
  S.list = {
    mode = 'album',
    title = (album_name and album_name ~= '') and album_name or 'Album',
    context_uri = 'spotify:album:' .. album_id,
    playlist_id = '',
    album_id = album_id,
    album_thumb_url = album_thumb_url or '',
    items = {},
    total = 0,
    page = 1,
    loading = true,
    err = '',
    return_screen = return_screen or 'player',
  }
  S.screen = 'tracklist'
  M.fetch_album_tracks(album_id)
end

function M.fetch_recent()
  if S.busy and not S.busy_silent then return end
  if not ST.has_creds() then return end
  CARDS.cancel_thumbs(true)
  S.req_seq = S.req_seq + 1
  local seq = S.req_seq
  S.list.loading = true
  S.list.err = ''
  S.busy = true
  S.busy_silent = true
  U.keep_wifi(C_CFG.WIFI_KEEP_MS)
  U.refresh_ui()

  SP.spotify_call(seq, 'GET', '/v1/me/player/recently-played?limit=25', nil, false, function(resp, st)
    S.list.loading = false
    if st ~= 200 then
      S.list.err = SP.parse_spotify_error(resp, 'recent')
      SP.finish_busy(nil, S.screen == 'tracklist')
      return
    end
    local d = U.json_decode(resp.body)
    if type(d) ~= 'table' or type(d.items) ~= 'table' then
      S.list.err = 'Could not read history.'
      SP.finish_busy(nil, S.screen == 'tracklist')
      return
    end
    local out = {}
    for _k, entry in ipairs(d.items) do
      if type(entry) == 'table' then
        local tr = U.extract_track_item(entry.track or entry)
        if tr then
          tr.played_at = U.format_played_at(entry.played_at)
          out[#out + 1] = tr
        end
      end
    end
    S.list.items = out
    S.list.total = #out
    SP.finish_busy(nil, S.screen == 'tracklist')
    CARDS.load_active_thumbs()
  end)
end

function M.open_recent(return_screen)
  S.list = {
    mode = 'recent',
    title = 'Recently Played',
    context_uri = '',
    playlist_id = '',
    album_id = '',
    album_thumb_url = '',
    items = {},
    total = 0,
    page = 1,
    loading = true,
    err = '',
    return_screen = return_screen or 'hub',
  }
  S.screen = 'tracklist'
  M.fetch_recent()
end

function M.step_list_page(delta)
  if S.list.loading then return end
  local tp = M.list_total_pages()
  local target = S.list.page + delta
  if target < 1 or target > tp then return end
  S.list.page = target
  local needed_last = target * C_CFG.LIST_PER_PAGE
  if S.list.mode == 'playlist' and needed_last > #S.list.items and #S.list.items < S.list.total then
    M.fetch_playlist_tracks(S.list.playlist_id, #S.list.items, true, false)
  else
    U.refresh_ui()
    CARDS.load_active_thumbs()
  end
end

function M.reload_tracklist()
  S.list.page = 1
  if S.list.mode == 'queue' then
    M.fetch_queue()
  elseif S.list.mode == 'playlist' then
    M.fetch_playlist_tracks(S.list.playlist_id, 0, false, false)
  elseif S.list.mode == 'album' then
    M.fetch_album_tracks(S.list.album_id)
  elseif S.list.mode == 'recent' then
    M.fetch_recent()
  end
end

-- Global Search (Track / Album / Artist / Playlist, limit=10 per Feb 2026 rules)
function M.open_search()
  if not ST.has_creds() then return end
  S.screen = 'search'
  U.refresh_ui()
  if S.search.query ~= '' and #S.search.items > 0 then
    CARDS.load_active_thumbs()
  end
end

function M.close_search()
  CARDS.cancel_thumbs(true)
  S.screen = 'hub'
  U.refresh_ui()
end

function M.clear_search()
  if S.search.query == '' and #S.search.items == 0 and S.search.err == '' then return end
  S.search.query = ''
  S.search.items = {}
  S.search.err = ''
  S.search.page = 1
  CARDS.cancel_thumbs(true)
  U.refresh_ui()
end

function M.search_total_pages()
  return math.max(1, math.ceil(#S.search.items / C_CFG.SEARCH_PER_PAGE))
end

function M.step_search_page(delta)
  if S.search.loading then return end
  local tp = M.search_total_pages()
  local target = S.search.page + delta
  if target < 1 or target > tp then return end
  S.search.page = target
  U.refresh_ui()
  CARDS.load_active_thumbs()
end

function M.run_search()
  if S.search.query == '' or not ST.has_creds() then
    S.search.items = {}
    S.search.err = ''
    CARDS.cancel_thumbs(true)
    U.refresh_ui()
    return
  end
  if S.busy and not S.busy_silent then return end
  CARDS.cancel_thumbs(true)
  S.req_seq = S.req_seq + 1
  local seq = S.req_seq
  S.search.loading = true
  S.search.err = ''
  S.search.page = 1
  S.busy = true
  S.busy_silent = true
  U.keep_wifi(C_CFG.WIFI_KEEP_MS)
  U.refresh_ui()

  local tab = VALID_SEARCH_TABS[S.search.tab] and S.search.tab or 'track'
  S.search.tab = tab
  local path = '/v1/search?q=' .. U.urlenc(S.search.query) .. '&type=' .. U.urlenc(tab) .. '&limit=10'
  SP.spotify_call(seq, 'GET', path, nil, false, function(resp, st)
    S.search.loading = false
    if st ~= 200 then
      S.search.err = SP.parse_spotify_error(resp)
      SP.finish_busy(nil, S.screen == 'hub' or S.screen == 'search')
      return
    end
    local d = U.json_decode(resp.body)
    local out = {}
    if type(d) == 'table' then
      local bucket = nil
      if S.search.tab == 'track' and type(d.tracks) == 'table' then bucket = d.tracks.items
      elseif S.search.tab == 'album' and type(d.albums) == 'table' then bucket = d.albums.items
      elseif S.search.tab == 'artist' and type(d.artists) == 'table' then bucket = d.artists.items
      elseif S.search.tab == 'playlist' and type(d.playlists) == 'table' then bucket = d.playlists.items end
      if type(bucket) == 'table' then
        for _k, it in ipairs(bucket) do
          if type(it) == 'table' then
            if S.search.tab == 'track' then
              local tr = U.extract_track_item(it)
              if tr then
                tr.kind = 'track'
                out[#out + 1] = tr
              end
            elseif S.search.tab == 'album' then
              local aname = ''
              if type(it.artists) == 'table' and type(it.artists[1]) == 'table' then
                aname = tostring(it.artists[1].name or '')
              end
              out[#out + 1] = {
                kind = 'album',
                id = tostring(it.id or ''),
                uri = tostring(it.uri or ''),
                name = tostring(it.name or 'Album'),
                artist = aname,
                year = tostring(it.release_date or ''):sub(1, 4),
                album_type = tostring(it.album_type or 'album'),
                total = tonumber(it.total_tracks) or 0,
                thumb_url = U.pick_thumb_url(it.images),
              }
            elseif S.search.tab == 'artist' then
              local genres = (type(it.genres) == 'table' and #it.genres > 0) and tostring(it.genres[1] or '') or ''
              out[#out + 1] = {
                kind = 'artist',
                id = tostring(it.id or ''),
                uri = tostring(it.uri or ''),
                name = tostring(it.name or 'Artist'),
                genre = genres,
                thumb_url = U.pick_thumb_url(it.images),
              }
            elseif S.search.tab == 'playlist' then
              local owner = (type(it.owner) == 'table' and type(it.owner.display_name) == 'string') and it.owner.display_name or ''
              local total = (type(it.tracks) == 'table' and tonumber(it.tracks.total)) or (type(it.items) == 'table' and tonumber(it.items.total)) or 0
              out[#out + 1] = {
                kind = 'playlist',
                id = tostring(it.id or ''),
                uri = tostring(it.uri or ''),
                name = tostring(it.name or 'Playlist'),
                owner = owner,
                desc = U.clean_html(it.description or ''),
                total = math.floor(total),
                thumb_url = U.pick_thumb_url(it.images),
              }
            end
          end
        end
      end
    end
    S.search.items = out
    SP.finish_busy(nil, S.screen == 'hub' or S.screen == 'search')
    CARDS.load_active_thumbs()
  end)
end

function M.set_search_tab(tab)
  if not VALID_SEARCH_TABS[tab] or S.search.tab == tab then return end
  S.search.tab = tab
  S.search.items = {}
  S.search.page = 1
  if S.search.query ~= '' then
    M.run_search()
  else
    U.refresh_ui()
  end
end

function M.prompt_search()
  if not (ctx.input and ctx.input.text) then return end
  pcall(function()
    ctx.input:text({ title = 'Search Spotify', text = S.search.query, max_bytes = 64 }, function(_c, s)
      pcall(function()
        if type(s) == 'string' then
          S.search.query = U.trim_val(s)
          M.run_search()
        end
      end)
    end)
  end)
end

-- Personal Top Tracks & Top Artists
function M.fetch_top()
  if S.busy and not S.busy_silent then return end
  if not ST.has_creds() then return end
  CARDS.cancel_thumbs(true)
  S.req_seq = S.req_seq + 1
  local seq = S.req_seq
  S.top.loading = true
  S.top.err = ''
  S.top.page = 1
  S.busy = true
  S.busy_silent = true
  U.keep_wifi(C_CFG.WIFI_KEEP_MS)
  U.refresh_ui()

  local kind = VALID_TOP_KINDS[S.top.kind] and S.top.kind or 'tracks'
  local range = VALID_TOP_RANGES[S.top.range] and S.top.range or 'short_term'
  S.top.kind = kind
  S.top.range = range
  local path = '/v1/me/top/' .. kind .. '?time_range=' .. range .. '&limit=20'
  SP.spotify_call(seq, 'GET', path, nil, false, function(resp, st)
    S.top.loading = false
    if st ~= 200 then
      S.top.err = SP.parse_spotify_error(resp, 'top')
      SP.finish_busy(nil, S.screen == 'top')
      return
    end
    local d = U.json_decode(resp.body)
    if type(d) ~= 'table' or type(d.items) ~= 'table' then
      S.top.err = 'Could not read top items.'
      SP.finish_busy(nil, S.screen == 'top')
      return
    end
    local out = {}
    for _k, it in ipairs(d.items) do
      if type(it) == 'table' then
        if S.top.kind == 'tracks' then
          local tr = U.extract_track_item(it)
          if tr then out[#out + 1] = tr end
        else
          local genres = ''
          if type(it.genres) == 'table' and #it.genres > 0 then
            genres = tostring(it.genres[1] or '')
          end
          out[#out + 1] = {
            id = tostring(it.id or ''),
            uri = tostring(it.uri or ''),
            name = tostring(it.name or 'Artist'),
            genre = genres,
            thumb_url = U.pick_thumb_url(it.images),
          }
        end
      end
    end
    S.top.items = out
    SP.finish_busy(nil, S.screen == 'top')
    CARDS.load_active_thumbs()
  end)
end

function M.open_top(initial_kind)
  local changed = (initial_kind ~= nil and S.top.kind ~= initial_kind)
  if changed then
    S.top.kind = initial_kind
    S.top.items = {}
  end
  S.screen = 'top'
  if #S.top.items == 0 then
    M.fetch_top()
  else
    U.refresh_ui()
    CARDS.load_active_thumbs()
  end
end

function M.close_top()
  CARDS.cancel_thumbs(true)
  S.screen = 'hub'
  U.refresh_ui()
end

function M.set_top_kind(kind)
  if not VALID_TOP_KINDS[kind] or S.top.kind == kind then return end
  S.top.kind = kind
  S.top.items = {}
  M.fetch_top()
end

function M.set_top_range(range)
  if not VALID_TOP_RANGES[range] or S.top.range == range then return end
  S.top.range = range
  S.top.items = {}
  M.fetch_top()
end

function M.top_total_pages()
  return math.max(1, math.ceil(#S.top.items / C_CFG.TOP_PER_PAGE))
end

function M.step_top_page(delta)
  if S.top.loading then return end
  local tp = M.top_total_pages()
  local target = S.top.page + delta
  if target < 1 or target > tp then return end
  S.top.page = target
  U.refresh_ui()
  CARDS.load_active_thumbs()
end

-- Artist View (Top 10 Songs via /search artist filter + Albums via /artists/{id}/albums)
function M.fetch_artist(use_plain_query)
  if S.busy and not S.busy_silent then return end
  if not ST.has_creds() then return end
  if not use_plain_query then CARDS.cancel_thumbs(true) end
  S.req_seq = S.req_seq + 1
  local seq = S.req_seq
  S.artist.loading = true
  S.artist.err = ''
  S.artist.page = 1
  S.busy = true
  S.busy_silent = true
  U.keep_wifi(C_CFG.WIFI_KEEP_MS)
  U.refresh_ui()

  local path = nil
  if S.artist.tab == 'albums' and S.artist.id ~= '' then
    path = '/v1/artists/' .. U.urlenc(S.artist.id) .. '/albums?include_groups=album,single&limit=10'
  elseif use_plain_query then
    path = '/v1/search?q=' .. U.urlenc(S.artist.name or '') .. '&type=track&limit=10'
  else
    path = '/v1/search?q=' .. U.urlenc('artist:"' .. (S.artist.name or '') .. '"') .. '&type=track&limit=10'
  end

  SP.spotify_call(seq, 'GET', path, nil, false, function(resp, st)
    if st ~= 200 then
      S.artist.loading = false
      S.artist.err = SP.parse_spotify_error(resp)
      SP.finish_busy(nil, S.screen == 'artist')
      return
    end
    local d = U.json_decode(resp.body)
    local out = {}
    if type(d) == 'table' then
      if S.artist.tab == 'albums' and type(d.items) == 'table' then
        for _k, it in ipairs(d.items) do
          if type(it) == 'table' then
            out[#out + 1] = {
              kind = 'album',
              id = tostring(it.id or ''),
              uri = tostring(it.uri or ''),
              name = tostring(it.name or 'Album'),
              year = tostring(it.release_date or ''):sub(1, 4),
              album_type = tostring(it.album_type or 'album'),
              total = tonumber(it.total_tracks) or 0,
              thumb_url = U.pick_thumb_url(it.images),
            }
          end
        end
      elseif type(d.tracks) == 'table' and type(d.tracks.items) == 'table' then
        for _k, it in ipairs(d.tracks.items) do
          local tr = U.extract_track_item(it)
          if tr then
            tr.kind = 'track'
            out[#out + 1] = tr
          end
        end
      end
    end
    if S.artist.tab == 'tracks' and #out == 0 and not use_plain_query and (S.artist.name or '') ~= '' then
      S.busy = false
      M.fetch_artist(true)
      return
    end
    S.artist.loading = false
    S.artist.items = out
    SP.finish_busy(nil, S.screen == 'artist')
    CARDS.load_active_thumbs()
  end)
end

function M.open_artist(artist_id, artist_name, return_screen)
  if (not artist_id or artist_id == '') and (not artist_name or artist_name == '') then
    U.show_toast('No artist info for this item.')
    return
  end
  S.artist = {
    id = artist_id or '',
    name = (artist_name and artist_name ~= '') and artist_name or 'Artist',
    tab = 'tracks',
    items = {},
    page = 1,
    loading = true,
    err = '',
    return_screen = return_screen or 'player',
  }
  S.screen = 'artist'
  M.fetch_artist(false)
end

function M.close_artist()
  S.screen = S.artist.return_screen or 'player'
  U.refresh_ui()
  if CARDS.is_thumb_screen() then
    CARDS.load_active_thumbs()
  else
    CARDS.cancel_thumbs(true)
  end
end

function M.set_artist_tab(tab)
  if S.artist.tab == tab then return end
  S.artist.tab = tab
  S.artist.items = {}
  M.fetch_artist()
end

function M.artist_total_pages()
  return math.max(1, math.ceil(#S.artist.items / C_CFG.ARTIST_PER_PAGE))
end

function M.step_artist_page(delta)
  if S.artist.loading then return end
  local tp = M.artist_total_pages()
  local target = S.artist.page + delta
  if target < 1 or target > tp then return end
  S.artist.page = target
  U.refresh_ui()
  CARDS.load_active_thumbs()
end

return M
