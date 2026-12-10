# Spotify Remote for Xteink X4 Pro (XTOS Licorice)

A personal, e-ink friendly **Spotify Remote** mini-app (`.xtapp`) for the **Xteink X4 Pro** running stock **XTOS Licorice** firmware (tested target: build **26120701**, API **2.33**).

## What it does (v2.11.0)

- **Quiet Refresh Pipeline**:
  - Eliminates cold-start double/triple screen flashes and redundant per-tap redraws: startup sync and follow-up track checks run silently and only redraw when playback state or album art actually changes, while background playback progress only triggers a screen update across 30-second boundaries.
- **Balanced Main Player UI**:
  - **Top bar**: **Home** + **Settings (`⚙`)** on the left, a centered **Device pill** (`<Device> v` or `Devices v`) in the middle, and **Refresh (`↻`)** + **Playlists (`♬▶`)** on the right — all with unified `2px` icon stroke weight.
  - Large centered album cover (`372×372` exact-size e-ink tuned JPEG rendered in native 4-level grayscale `gray = true` on `gray_still = 4`, with automatic Dark Mode detection via `ctx.device:display()`; tapping the cover also refreshes).
  - Full-width bold song title and artist name above the playback progress bar and `m:ss` timestamps.
  - Transport controls: **Shuffle**, **Previous**, **Play / Pause** circle, **Next**, and **Repeat** (`off` / `context` / `track`).
  - **Volume Group**: **Circular Mute** speaker button on the left, enlarged **`54×54`** **`-`** / **`+`** step buttons (`10%` fixed increments), and a **10-box segmented volume meter** showing the current numeric volume above the last filled box.
- **Settings (`⚙`)**:
  - **Font**: Switch between **Custom TTF** (uses your installed `.ttf` font for Japanese/CJK text, enabled by default) and the fast built-in **System** font.
  - **Auto-Refresh**: Choose **`Off`**, **`5s`**, **`10s`**, **`15s`** (default), or **`30s`**.
  - **Album Covers (`Show` / `Hide`)**: Hide covers and playlist thumbnails to save Wi-Fi data and speed up e-ink updates.
  - **Cover Quality (`4-Gray HQ` / `1-Bit Fast`)**: Default **4-Gray HQ** renders covers in native 4-level grayscale (`gray = true`) from Spotify's `640×640` art, resized 1:1 with e-ink tuning (`images.weserv.nl`); switch to **1-Bit Fast** for fast binary rendering.
  - **Clear Ghosting & Reload Login**: Trigger a full e-ink refresh to clear ghosting, or import a fresh `spotify.txt` without restarting the app.
- **Device Selector (top-center pill)**: View all available Spotify Connect devices (Computer, Smartphone, Speaker) with their current volume and active status, and tap any device to transfer playback to it immediately.
- **Saved Playlists Menu (top-right Playlists icon)**:
  - **Top header**: Back chevron on left, playlist count centered, and **Reload (`↻`)** icon on top-right.
  - **Search bar**: Tap left side to filter playlists by name, description, or owner, with an always-visible **`×`** clear zone on the right.
  - **3 playlist cards per page**: Large `124×124` cover thumbnails, bold **Title**, wrapped **Description**, and **track count + estimated duration**, without outer top/bottom border lines. The currently playing playlist stands out with double rounded frames, a solid left accent bar, and an outlined **`PLAYING`** badge.
  - **Footer pagination**: Centered `x / y` page readout flanked by larger **`132×60` `Prev` / `Next`** buttons featuring crisp dashed outlines when on the first or last page.
- **Physical Side Keys**: Tapping the up/left side key skips to the **Previous** track; tapping the down/right side key skips to the **Next** track.

> **Note:** Spotify's Web API requires a **Spotify Premium** account for playback control (Play/Pause, Next/Previous, Shuffle, Repeat, Volume, and starting a playlist).

---

## Step 1: Get your Spotify credentials (`spotify.txt`)

> **Upgrading from v1.0?** Because v2.0 reads your saved playlists, please re-run `python get_spotify_token.py` once to grant the new `playlist-read-private` and `playlist-read-collaborative` scopes and copy the updated `spotify.txt` to your X4 Pro.

1. Go to the [Spotify Developer Dashboard](https://developer.spotify.com/dashboard) and log in with your Spotify account.
2. Click **Create app** (or open your existing app):
   - **Redirect URI**:
     ```
     http://127.0.0.1:8888/callback
     ```
     *(Important: Spotify blocks `localhost` redirect URIs — you must use `127.0.0.1`.)*
   - Under **Which API/SDKs are you planning to use?**, check **Web API**, then save.
3. Open your app's **Settings** and copy the **Client ID** and **Client Secret**.
4. Double-click **`dist/SpotifyLogin.exe`** (no Python required — or run `python get_spotify_token.py`, or `python get_spotify_token.py --cli` for terminal mode).
5. Paste your **Client ID** and **Client Secret**, click **Sign in with Spotify**, and approve access in the browser window that opens. It saves `spotify.txt` right next to the app/script (if an older `spotify.txt` already exists there, your Client ID and Secret are pre-filled automatically for easy 6-month renewal).

### Manual `spotify.txt` format (optional)

Copy `spotify.txt.example` to `spotify.txt` and fill in the three values:

```ini
client_id = YOUR_SPOTIFY_CLIENT_ID
client_secret = YOUR_SPOTIFY_CLIENT_SECRET
refresh_token = YOUR_SPOTIFY_REFRESH_TOKEN
```

*(Note: Spotify OAuth refresh tokens expire after **6 months**. If the reader ever says `Login expired`, run `python get_spotify_token.py` again and copy the new `spotify.txt` to your X4 Pro.)*

---

## Step 2: Install onto your Xteink X4 Pro

### A. Install `spotifyremote.xtapp`

1. Connect your X4 Pro to your computer in **USB mode**.
2. Copy `dist/spotifyremote.xtapp` to the **root** of your X4 Pro's MicroSD card.
3. Safely eject/disconnect USB.
4. On the X4 Pro, open **All Files**, switch the file filter to **All** *(Books, Images, and Other hide `.xtapp` files)*.
5. Tap `spotifyremote.xtapp` and choose **Install** (expect the **Installed** toast).
6. If **Ink App** is not visible in the side drawer (`≡`) yet, unlock it once: go to **Settings → About** and tap **Model** **10 times** quickly (under 2 seconds between taps).

### B. Add your `spotify.txt` credentials

1. Reconnect your X4 Pro to your computer in **USB mode**.
2. Open the MicroSD card and copy your `spotify.txt` into:
   ```
   AppFiles/spotifyremote/spotify.txt
   ```
   *(Create the `AppFiles` or `spotifyremote` folder if it does not exist yet.)*
3. Safely eject/disconnect USB and make sure **Wi-Fi** is connected on your X4 Pro.
4. Open the side drawer (`≡`) → **Ink App** → **Spotify Remote**, then tap **Refresh**.
   - The app imports your credentials into private storage and automatically deletes `AppFiles/spotifyremote/spotify.txt`.

---

## Project Structure

The app source is split into focused Lua modules under `app/src/`:

```text
app/src/
  config.lua            Constants, API endpoints, layout tuning
  state.lua             Shared mutable app state & button registry
  util.lua              Screen, dark-mode detection, fonts, text wrapping, timers
  storage.lua           spotify.txt import and prefs/creds/track persistence
  spotify.lua           Spotify OAuth refresh, Web API requests, album art, polling
  actions.lua           Playlist/device/playback/volume/settings action handlers
  icons.lua             Vector icons and shared UI primitives
  screens/
    setup.lua           Setup instructions screen
    player.lua          Main Now Playing player screen
    playlists.lua       Saved Playlists screen
    devices.lua         Spotify Connect Device Selector screen
    settings.lua        Settings screen
  main.lua              Host lifecycle callbacks (on_load, on_draw, on_input, on_leave)
```

`tools/pack.py` automatically runs `tools/bundle.py` to bundle `app/src/` into `app/index.lua` (which is packed as a single self-contained file inside `dist/spotifyremote.xtapp`).

## Rebuilding from source (optional)

```powershell
# Requires: pip install cryptography pillow
python tools/make_icon.py
python tools/bundle.py app/src -o app/index.lua
python tools/lualint55.py app/src app/index.lua
python tools/pack.py app -o dist/spotifyremote.xtapp
python tests/test_pack_and_app.py
```
