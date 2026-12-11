# Spotify Remote for Xteink X4 Pro

An e-ink friendly **Spotify Remote** app for the **Xteink X4 Pro**. Control your Spotify playback over Wi-Fi right from your reader.

---

## Prerequisites

- **Xteink X4 Pro** running **stock XTOS Licorice firmware only** *(not compatible with custom firmwares)*.
- **Spotify Premium** account *(required by Spotify's Web API for playback control: Play/Pause, Skip, Shuffle, Repeat, Volume, switching devices, and starting playlists)*.
- **Wi-Fi** connection on your X4 Pro.

---

## Features

- **Now Playing & Album Art**: Shows the current track title, artist, album cover (automatically adapting to Light and Dark mode), and a **seekable progress bar** — tap anywhere along the bar to jump to that timestamp, tap the title to open its album, or tap the artist to browse their releases and songs.
- **Synced Lyrics (`lrclib.net`)**: Tap the Lyrics icon next to the title to view live timestamped lyrics that advance automatically, with manual page scrolling and plain-text fallback.
- **Playback Controls & Volume**: Shuffle, Previous, Play / Pause, Next, Repeat, Mute, `-` / `+` buttons (`10%` steps), and a tappable 10-step volume bar.
- **Explore Menu (`•••`)**:
  - **Up Next (Queue)**: View what is queued next on Spotify and add songs from any list with **`+Q`**.
  - **Search Spotify**: Search Tracks, Albums, Artists, or Playlists directly on your reader.
  - **Add Track to Playlist**: Save the currently playing song to any of your playlists.
  - **Recently Played**: Browse and replay your last 25 played tracks.
  - **Top Charts**: Browse and play your Top Tracks and Top Artists (`4 Weeks`, `6 Months`, `All Time`).
  - **Album & Artist Views**: Jump straight to the active track's album tracklist or artist page.
- **Saved Playlists**: Tap a playlist cover to start playing it immediately, or tap its title/details to browse individual songs inside it.
- **Device Selector**: Tap the top-center device pill to view your available Spotify Connect devices and transfer playback.
- **Physical Side Keys**: Skip Previous / Next on the player screen, or turn pages in Playlists, Devices, Tracklists, Search, Top Charts, Artist pages, and Lyrics.
- **Settings (`⚙`)**: Switch between **Custom TTF** (supports Japanese/CJK text) and **System** font, adjust auto-refresh (`Off`, `5s`–`30s`), show/hide covers, change cover quality (`4-Gray HQ` / `1-Bit Fast`), clear ghosting, reload login, or **Check for Update** over Wi-Fi to download new `.xtapp` releases from GitHub directly to your reader (`AppFiles/spotifyremote/`).

---

## Download

Grab the latest release files from the [**Releases**](https://github.com/chriskhros0126/x4-pro-spotify/releases) page:
- **`spotifyremote.xtapp`** — the app installer for your X4 Pro.
- **`SpotifyLogin.exe`** — Windows login helper to generate your `spotify.txt` credentials (or run `python get_spotify_token.py` directly on Windows/macOS/Linux).

---

## Setup Guide

### Step 1: Create `spotify.txt`

> *(Upgrading from v2.x? Re-run `SpotifyLogin.exe` or `get_spotify_token.py` once so your `spotify.txt` includes permissions for Recently Played, Top Charts, and Adding Tracks to Playlists.)*

1. Go to the [Spotify Developer Dashboard](https://developer.spotify.com/dashboard) and sign in with your Spotify account.
2. Click **Create app** (or open an existing app):
   - **Redirect URI**:
     ```
     http://127.0.0.1:8888/callback
     ```
     *(Important: Spotify blocks `localhost` here — use `127.0.0.1`.)*
   - Under **Which API/SDKs are you planning to use?**, check **Web API** and save.
3. Open your app's **Settings** and copy the **Client ID** and **Client Secret**.
4. Double-click **`SpotifyLogin.exe`** from the Releases page (or run `python get_spotify_token.py`, or `python get_spotify_token.py --cli` for terminal mode).
5. Paste your **Client ID** and **Client Secret**, click **Sign in with Spotify**, and approve access in your browser. It saves `spotify.txt` in the same folder.

#### Manual `spotify.txt` format (optional)

Copy `spotify.txt.example` to `spotify.txt` and fill in your values:

```ini
client_id = YOUR_SPOTIFY_CLIENT_ID
client_secret = YOUR_SPOTIFY_CLIENT_SECRET
refresh_token = YOUR_SPOTIFY_REFRESH_TOKEN
```

*(Spotify refresh tokens expire after **6 months**. If the app says `Login expired`, run `SpotifyLogin.exe` or `get_spotify_token.py` again — it automatically pre-fills your Client ID and Secret — and copy the new `spotify.txt` to your reader.)*

### Step 2: Install on your Xteink X4 Pro

#### A. Install the app
1. Connect your X4 Pro to your computer in **USB mode**.
2. Copy `spotifyremote.xtapp` to the **root** of your X4 Pro's MicroSD card.
3. Safely eject and disconnect USB.
4. On the X4 Pro, open **All Files** and switch the file filter to **All** *(Books, Images, and Other hide `.xtapp` files)*.
5. Tap `spotifyremote.xtapp` and choose **Install**.
6. If **Ink App** is not visible in the side drawer (`≡`) yet, go to **Settings → About** and tap **Model** **10 times** quickly (under 2 seconds between taps) to unlock it.

#### B. Add your `spotify.txt` credentials
1. Reconnect your X4 Pro in **USB mode**.
2. Copy `spotify.txt` into:
   ```
   AppFiles/spotifyremote/spotify.txt
   ```
   *(Create the `AppFiles` and `spotifyremote` folders if they do not exist yet.)*
3. Safely eject/disconnect USB and connect your X4 Pro to **Wi-Fi**.
4. Open the side drawer (`≡`) → **Ink App** → **Spotify Remote**, then tap **Refresh**.
   - The app imports your credentials securely and deletes `AppFiles/spotifyremote/spotify.txt` automatically.

---

## Building from Source (Optional)

```powershell
# Requires Python 3 with cryptography and pillow:
pip install cryptography pillow
python tools/pack.py app -o dist/spotifyremote.xtapp
```
