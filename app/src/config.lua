-- App-wide constants and tuning parameters for Spotify Remote.
local M = {
  VERSION = '3.1.2',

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
  LIST_PER_PAGE = 6,
  SEARCH_PER_PAGE = 5,
  TOP_PER_PAGE = 5,
  ARTIST_PER_PAGE = 5,
  LYRICS_MIN_STEP_MS = 350,

  ACCOUNTS_URL = 'https://accounts.spotify.com/api/token',
  API_BASE = 'https://api.spotify.com',
  LRCLIB_BASE = 'https://lrclib.net',
  LRCLIB_UA = 'XteinkSpotifyRemote/3.1.2 (https://github.com/chriskhros0126/x4-pro-spotify)',
  UPDATE_API_URL = 'https://api.github.com/repos/chriskhros0126/x4-pro-spotify/releases/latest',
  UPDATE_ASSET_NAME = 'spotifyremote.xtapp',

  TTF_PX = { small = 18, medium = 22, large = 28 },
}

return M
