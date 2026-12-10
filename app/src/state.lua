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
