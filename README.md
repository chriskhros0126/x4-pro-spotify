# Spotify Remote for Xteink X4 Pro

An e-ink friendly **Spotify Remote** app for the **Xteink X4 Pro**. Control your Spotify playback over Wi-Fi right from your reader.

---

## Prerequisites

- **Xteink X4 Pro** running **stock XTOS Licorice firmware only** *(not compatible with custom firmwares)*.
- **Spotify Premium** account *(required by Spotify's Web API for playback control: Play/Pause, Skip, Shuffle, Repeat, Volume, switching devices, and starting playlists)*.
- **Wi-Fi** connection on your X4 Pro.

---

## Features

- **Now Playing & Album Art**: Shows the current track title, artist, album cover (automatically adapting to Light and Dark mode), and a **seekable progress bar** — tap anywhere along the bar to jump to that timestamp, tap the title to open its album, or tap the artist to see their Top 10 songs and albums.
- **Synced Lyrics (`lrclib.net`)**: Tap the Microphone icon next to the title to view live timestamped lyrics that advance automatically — tap any line to jump playback to that timestamp, switch to timestamped manual sections (`Prev` / `Next`), or browse plain-text lyrics.
- **Playback Controls & Volume**: Shuffle, Previous, Play / Pause, Next, Repeat, Mute, `-` / `+` buttons (`10%` steps), and a tappable 10-step volume bar.
- **Search & Browse Hub (top-right Search icon)**: Unified cover-card layout across lists, albums, artists, and search results:
  - **Search Spotify**: Search Songs, Artists (opens Top 10 Songs & Albums), Albums, or Playlists, tap any song to play it right away, or tap **`+Q`** to queue it.
  - **Playing Now**: See what's playing, view **Up Next** queue, or jump to its **Album** / **Artist**.
  - **Playlist**: Quick access to your saved playlists (tap a cover to start playing or tap the card to browse songs inside).
  - **Top Favourite**: Browse **Top Tracks**, **Top Artists** (`4 Weeks`, `6 Months`, `All Time`), and **Recently Played**.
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

### Option 1: Online Token Generator (Recommended — No Downloads Needed)

Generate your `spotify.txt` directly in your browser on Windows, macOS, Linux, iOS, or Android:
👉 **[https://chriskhros0126.github.io/x4-pro-spotify/](https://chriskhros0126.github.io/x4-pro-spotify/)**

1. Open the [Spotify Developer Dashboard](https://developer.spotify.com/dashboard), click **Create app**, and set:
   - **Redirect URI**:
     ```
     https://chriskhros0126.github.io/x4-pro-spotify/
     ```
   - Check **Web API** and click **Save**.
2. Copy your app's **Client ID** *(no Client Secret needed — uses OAuth 2.0 PKCE directly in your browser)*.
3. Paste your **Client ID** on the [Token Generator website](https://chriskhros0126.github.io/x4-pro-spotify/), click **Sign in with Spotify**, and click **Download `spotify.txt`**.
4. Copy `spotify.txt` to your X4 Pro at:
   ```
   AppFiles/spotifyremote/spotify.txt
   ```
   *(via USB mode or phone/Wi-Fi file transfer; create the `AppFiles` and `spotifyremote` folders if they do not exist yet)*.
5. Connect your X4 Pro to **Wi-Fi**, open **Spotify Remote**, and tap **Refresh**.
   - The app imports your credentials securely into private storage and deletes `AppFiles/spotifyremote/spotify.txt` automatically.

### Option 2: Offline Windows / Python Helper (`SpotifyLogin.exe`)

If you prefer generating `spotify.txt` locally:
1. Add `http://127.0.0.1:8888/callback` as a Redirect URI in your Spotify Developer App *(Spotify blocks `localhost`; `127.0.0.1` is required)*.
2. Double-click **`SpotifyLogin.exe`** from [Releases](https://github.com/chriskhros0126/x4-pro-spotify/releases) (or run `python get_spotify_token.py`, or `python get_spotify_token.py --cli`).
3. Paste your **Client ID** and **Client Secret**, sign in, and copy the generated `spotify.txt` to `AppFiles/spotifyremote/spotify.txt`.

### Installing the App on your Xteink X4 Pro

- **From Xteink Ink App Store**: Install **Spotify Remote** directly from the store.
- **Manual `.xtapp` install**: Download `spotifyremote.xtapp` from [Releases](https://github.com/chriskhros0126/x4-pro-spotify/releases), copy it to the root of your X4 Pro SD card, open **All Files** (switch filter to **All**), and tap `spotifyremote.xtapp` → **Install**. *(If **Ink App** is hidden in the side drawer `≡`, go to **Settings → About** and tap **Model** 10 times quickly.)*

---

## Building from Source (Optional)

```powershell
# Requires Python 3 with cryptography and pillow:
pip install cryptography pillow
python tools/pack.py app -o dist/spotifyremote.xtapp
```
