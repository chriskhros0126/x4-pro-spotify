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
    id = '',
    uri = '',
    title = 'Tap Refresh',
    artist = 'To load current playback',
    artist_id = '',
    artist_name = '',
    album_id = '',
    album_name = '',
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
  track_sync_ms = nil,
  last_nonzero_vol = 50,

  cover_base_url = '',
  cover_img = nil,
  cover_inv = nil,
  cover_fail_key = '',
  cover_fail_ms = nil,
  thumbs_inv = nil,
  dark_cache_val = nil,
  dark_cache_ms = nil,
  theme_sync_timer = nil,

  screen = 'player', -- 'player' | 'playlists' | 'devices' | 'settings' | 'hub' | 'tracklist' | 'search' | 'top' | 'artist' | 'lyrics'
  settings_msg = '',
  toast_msg = '',
  toast_timer = nil,
  lyrics_timer = nil,
  pl_return_screen = 'player',

  update = {
    checking = false,
    downloading = false,
    available = false,
    latest_ver = '',
    download_url = '',
    asset_name = 'spotifyremote.xtapp',
    asset_size = 0,
    saved_path = '',
  },

  list = {
    mode = '',
    title = '',
    context_uri = '',
    playlist_id = '',
    album_id = '',
    album_thumb_url = '',
    items = {},
    total = 0,
    page = 1,
    loading = false,
    err = '',
    return_screen = 'player',
  },
  search = {
    query = '',
    tab = 'track',
    items = {},
    page = 1,
    loading = false,
    err = '',
  },
  lyrics_cache = {},
  top = {
    kind = 'tracks',
    range = 'short_term',
    items = {},
    page = 1,
    loading = false,
    err = '',
  },
  lyrics_cache = {},
  artist = {
    id = '',
    name = '',
    tab = 'albums',
    items = {},
    page = 1,
    loading = false,
    err = '',
    return_screen = 'player',
  },
  lyrics = {
    track_key = '',
    title = '',
    artist = '',
    synced = false,
    instrumental = false,
    lines = {},
    plain_lines = {},
    page = 1,
    cur_idx = 0,
    manual = false,
    loading = false,
    err = '',
  },
  lyrics_cache = {},

  playlists = {},
  pl_total = 0,
  pl_page = 1,
  pl_loading = false,
  pl_err = '',
  pl_query = '',
  thumbs = {},
  thumb_seq = 0,
  thumb_queue = {},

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
  first_draw_done = false,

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
