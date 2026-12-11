-- App-wide constants and tuning parameters for Spotify Remote.
local M = {
  VERSION = '3.3.0',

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
  DEV_PER_PAGE = 5,
  LIST_PER_PAGE = 3,
  SEARCH_PER_PAGE = 3,
  TOP_PER_PAGE = 3,
  ARTIST_PER_PAGE = 3,
  LYRICS_MIN_STEP_MS = 350,
  LYRICS_CACHE_MAX = 6,
  LYRICS_MANUAL_SYNCED_PER_PAGE = 8,
  LYRICS_PLAIN_PER_PAGE = 14,

  CACHE_MEM_MAX_ITEMS = 10,
  CACHE_MEM_MAX_BYTES = 49152,
  CACHE_DISK_MAX_ITEMS = 24,
  CACHE_DISK_MAX_BYTES = 262144,
  CACHE_SINGLE_MAX_BYTES = 49152,
  MAX_UPDATE_BYTES = 1048576,

  ACCOUNTS_URL = 'https://accounts.spotify.com/api/token',
  API_BASE = 'https://api.spotify.com',
  LRCLIB_BASE = 'https://lrclib.net',
  LRCLIB_UA = 'XteinkSpotifyRemote/3.3.0 (https://github.com/chriskhros0126/x4-pro-spotify)',
  UPDATE_API_URL = 'https://api.github.com/repos/chriskhros0126/x4-pro-spotify/releases/latest',
  UPDATE_ASSET_NAME = 'spotifyremote.xtapp',

  TTF_PX = { small = 18, medium = 22, large = 28 },
}

return M
