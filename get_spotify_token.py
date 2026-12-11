#!/usr/bin/env python3
"""One-time Spotify OAuth helper for the Xteink X4 Pro Spotify Remote mini-app.

Generates `spotify.txt` containing:
  client_id = ...
  client_secret = ...
  refresh_token = ...

Requirements: Python 3 standard library only (no pip installs needed).
Runs as a desktop GUI by default (double-clickable via dist/SpotifyLogin.exe),
or pass `--cli` for terminal prompts.
Important: In the Spotify Developer Dashboard, set your Redirect URI to:
  http://127.0.0.1:8888/callback
(Spotify blocks "localhost" redirect URIs; 127.0.0.1 is required.)
"""
import base64
import html
import http.server
import json
import os
import secrets
import subprocess
import sys
import threading
import urllib.error
import urllib.parse
import urllib.request
import webbrowser

HOST = '127.0.0.1'
PORT = 8888
REDIRECT_URI = f'http://{HOST}:{PORT}/callback'
SCOPES = (
    'user-read-playback-state '
    'user-modify-playback-state '
    'user-read-currently-playing '
    'playlist-read-private '
    'playlist-read-collaborative '
    'user-read-recently-played '
    'user-top-read'
)
AUTH_URL = 'https://accounts.spotify.com/authorize'
TOKEN_URL = 'https://accounts.spotify.com/api/token'


def get_app_dir():
    if getattr(sys, 'frozen', False):
        return os.path.dirname(os.path.abspath(sys.executable))
    return os.path.dirname(os.path.abspath(__file__))


OUT_FILE = os.path.join(get_app_dir(), 'spotify.txt')


def load_existing_credentials(path=None):
    target = path or OUT_FILE
    vals = {}
    if not os.path.isfile(target):
        return vals
    try:
        with open(target, 'r', encoding='utf-8') as f:
            for line in f:
                s = line.strip()
                if not s or s.startswith('#') or '=' not in s:
                    continue
                k, v = s.split('=', 1)
                vals[k.strip().lower()] = v.strip().strip('"').strip("'")
    except OSError:
        pass
    return vals


def build_auth_url(client_id, state):
    params = urllib.parse.urlencode({
        'client_id': client_id,
        'response_type': 'code',
        'redirect_uri': REDIRECT_URI,
        'scope': SCOPES,
        'state': state,
        'show_dialog': 'true',
    })
    return f'{AUTH_URL}?{params}'


def exchange_code(client_id, client_secret, code):
    basic = base64.b64encode(f'{client_id}:{client_secret}'.encode('utf-8')).decode('ascii')
    body = urllib.parse.urlencode({
        'grant_type': 'authorization_code',
        'code': code,
        'redirect_uri': REDIRECT_URI,
    }).encode('utf-8')
    req = urllib.request.Request(
        TOKEN_URL,
        data=body,
        method='POST',
        headers={
            'Authorization': f'Basic {basic}',
            'Content-Type': 'application/x-www-form-urlencoded',
            'Accept': 'application/json',
        },
    )
    try:
        with urllib.request.urlopen(req, timeout=20) as resp:
            return json.loads(resp.read().decode('utf-8'))
    except urllib.error.HTTPError as exc:
        err_body = exc.read().decode('utf-8', errors='replace')
        raise RuntimeError(f'Spotify returned HTTP {exc.code}: {err_body}') from exc


def wait_for_callback(expected_state, stop_event=None, server_holder=None):
    result = {'code': None, 'error': None}

    class Handler(http.server.BaseHTTPRequestHandler):
        def do_GET(self):
            parsed = urllib.parse.urlparse(self.path)
            if parsed.path != '/callback':
                self.send_response(404)
                self.end_headers()
                return
            qs = urllib.parse.parse_qs(parsed.query)
            state = (qs.get('state') or [''])[0]
            status_code = 200
            if not secrets.compare_digest(state, expected_state):
                status_code = 400
                result['error'] = 'State mismatch in OAuth callback.'
                msg = 'Authorization failed: state mismatch. You may close this tab.'
            elif 'error' in qs:
                status_code = 400
                result['error'] = qs['error'][0]
                msg = f'Spotify denied authorization: {html.escape(result["error"])}. You may close this tab.'
            elif 'code' in qs:
                result['code'] = qs['code'][0]
                msg = 'Spotify authorization successful! You can close this tab and return to the app.'
            else:
                status_code = 400
                result['error'] = 'Missing authorization code.'
                msg = 'Authorization failed: missing code. You may close this tab.'

            page = (
                '<!doctype html><html><body style="font-family:sans-serif;padding:2rem;">'
                f'<h2>{msg}</h2></body></html>'
            ).encode('utf-8')
            self.send_response(status_code)
            self.send_header('Content-Type', 'text/html; charset=utf-8')
            self.send_header('Content-Length', str(len(page)))
            self.send_header('Cache-Control', 'no-store')
            self.send_header('X-Content-Type-Options', 'nosniff')
            self.send_header('Referrer-Policy', 'no-referrer')
            self.end_headers()
            self.wfile.write(page)

        def log_message(self, format, *args):
            return

    server = http.server.HTTPServer((HOST, PORT), Handler)
    server.timeout = 0.5
    if server_holder is not None:
        server_holder['server'] = server
    try:
        while result['code'] is None and result['error'] is None:
            if stop_event is not None and stop_event.is_set():
                raise RuntimeError('Sign-in cancelled.')
            server.handle_request()
    finally:
        if server_holder is not None:
            server_holder['server'] = None
        server.server_close()

    if result['error']:
        raise RuntimeError(result['error'])
    return result['code']


def write_credentials(path, client_id, client_secret, refresh_token):
    cid = str(client_id).replace('\r', '').replace('\n', '').strip()
    csec = str(client_secret).replace('\r', '').replace('\n', '').strip()
    rtok = str(refresh_token).replace('\r', '').replace('\n', '').strip()
    content = (
        f'client_id = {cid}\n'
        f'client_secret = {csec}\n'
        f'refresh_token = {rtok}\n'
    )
    with open(path, 'w', encoding='utf-8', newline='\n') as f:
        f.write(content)
    if os.name != 'nt':
        os.chmod(path, 0o600)


def run_cli():
    print('=== Spotify Remote OAuth Helper for Xteink X4 Pro ===\n')
    print('Before continuing, make sure your Spotify Developer App has this Redirect URI:')
    print(f'  {REDIRECT_URI}\n')

    existing = load_existing_credentials()
    default_id = existing.get('client_id', '')
    default_secret = existing.get('client_secret', '')

    prompt_id = f'Spotify Client ID [{default_id}]: ' if default_id else 'Spotify Client ID: '
    client_id = input(prompt_id).strip() or default_id

    prompt_sec = 'Spotify Client Secret [press Enter to reuse saved]: ' if default_secret else 'Spotify Client Secret: '
    client_secret = input(prompt_sec).strip() or default_secret

    if not client_id or not client_secret:
        print('Error: Client ID and Client Secret are required.', file=sys.stderr)
        sys.exit(1)

    state = secrets.token_urlsafe(24)
    url = build_auth_url(client_id, state)

    print('\nOpening Spotify sign-in in your browser...')
    print('If the browser does not open automatically, copy and open this URL:\n')
    print(f'  {url}\n')
    try:
        webbrowser.open(url)
    except Exception:
        pass

    print(f'Waiting for Spotify callback on {REDIRECT_URI} ...')
    try:
        code = wait_for_callback(state)
        tokens = exchange_code(client_id, client_secret, code)
    except Exception as exc:
        print(f'\nError: {exc}', file=sys.stderr)
        sys.exit(1)

    refresh_token = tokens.get('refresh_token')
    if not refresh_token:
        print('\nError: Spotify did not return a refresh_token.', file=sys.stderr)
        sys.exit(1)

    out_path = os.path.join(get_app_dir(), 'spotify.txt')
    write_credentials(out_path, client_id, client_secret, refresh_token)
    print(f'\nSuccess! Saved credentials to:\n  {out_path}\n')
    print('Next steps on your Xteink X4 Pro:')
    print('  1. Connect the X4 Pro in USB mode.')
    print('  2. Copy spotify.txt to AppFiles/spotifyremote/spotify.txt on the SD card')
    print('     (create the spotifyremote folder inside AppFiles if it does not exist yet).')
    print('  3. Disconnect USB, ensure Wi-Fi is connected, open Ink App -> Spotify Remote,')
    print('     and tap Refresh.')


def open_output_folder(folder):
    if sys.platform.startswith('win'):
        os.startfile(folder)
    elif sys.platform == 'darwin':
        subprocess.Popen(['open', folder])
    else:
        subprocess.Popen(['xdg-open', folder])


def run_gui():
    import tkinter as tk
    from tkinter import ttk

    app_dir = get_app_dir()
    out_path = os.path.join(app_dir, 'spotify.txt')
    existing = load_existing_credentials(out_path)

    root = tk.Tk()
    root.title('Spotify Login Helper - Xteink X4 Pro')
    root.resizable(False, False)

    frame = ttk.Frame(root, padding=18)
    frame.grid(row=0, column=0, sticky='nsew')

    ttk.Label(
        frame,
        text='Generate spotify.txt for Xteink X4 Pro',
        font=('Segoe UI', 12, 'bold'),
    ).grid(row=0, column=0, columnspan=2, sticky='w', pady=(0, 8))

    ttk.Label(
        frame,
        text='1. In your Spotify Developer App, add this exact Redirect URI:',
    ).grid(row=1, column=0, columnspan=2, sticky='w')

    uri_row = ttk.Frame(frame)
    uri_row.grid(row=2, column=0, columnspan=2, sticky='ew', pady=(4, 12))
    uri_entry = ttk.Entry(uri_row, width=40)
    uri_entry.insert(0, REDIRECT_URI)
    uri_entry.configure(state='readonly')
    uri_entry.grid(row=0, column=0, sticky='ew', padx=(0, 8))

    def copy_uri():
        root.clipboard_clear()
        root.clipboard_append(REDIRECT_URI)
        status_var.set('Copied Redirect URI to clipboard.')

    ttk.Button(uri_row, text='Copy Redirect URI', command=copy_uri).grid(row=0, column=1)

    ttk.Label(frame, text='2. Enter your Spotify App credentials:').grid(
        row=3, column=0, columnspan=2, sticky='w', pady=(0, 6)
    )

    ttk.Label(frame, text='Client ID:').grid(row=4, column=0, sticky='w', pady=4)
    cid_var = tk.StringVar(value=existing.get('client_id', ''))
    cid_entry = ttk.Entry(frame, textvariable=cid_var, width=44)
    cid_entry.grid(row=4, column=1, sticky='ew', pady=4, padx=(8, 0))

    ttk.Label(frame, text='Client Secret:').grid(row=5, column=0, sticky='w', pady=4)
    csec_var = tk.StringVar(value=existing.get('client_secret', ''))
    csec_entry = ttk.Entry(frame, textvariable=csec_var, width=44, show='*')
    csec_entry.grid(row=5, column=1, sticky='ew', pady=4, padx=(8, 0))

    show_secret_var = tk.BooleanVar(value=False)

    def toggle_secret():
        csec_entry.configure(show='' if show_secret_var.get() else '*')

    ttk.Checkbutton(
        frame,
        text='Show Client Secret',
        variable=show_secret_var,
        command=toggle_secret,
    ).grid(row=6, column=1, sticky='w', padx=(8, 0), pady=(0, 8))

    status_var = tk.StringVar(
        value='Ready. Click "Sign in with Spotify" to generate spotify.txt.'
    )
    status_lbl = ttk.Label(
        frame,
        textvariable=status_var,
        wraplength=430,
        justify='left',
    )
    status_lbl.grid(row=8, column=0, columnspan=2, sticky='w', pady=(12, 6))

    btn_row = ttk.Frame(frame)
    btn_row.grid(row=7, column=0, columnspan=2, sticky='ew', pady=(4, 0))

    stop_event = threading.Event()
    server_holder = {'server': None}

    open_btn = ttk.Button(
        btn_row,
        text='Open Folder',
        command=lambda: open_output_folder(app_dir),
        state='normal' if os.path.isfile(out_path) else 'disabled',
    )
    open_btn.grid(row=0, column=1, padx=(8, 0))

    def set_busy(is_busy):
        sign_btn.configure(state='disabled' if is_busy else 'normal')
        cid_entry.configure(state='disabled' if is_busy else 'normal')
        csec_entry.configure(state='disabled' if is_busy else 'normal')

    def start_oauth():
        client_id = cid_var.get().strip()
        client_secret = csec_var.get().strip()
        if not client_id or not client_secret:
            status_var.set('Please enter both Client ID and Client Secret.')
            return

        stop_event.clear()
        set_busy(True)
        status_var.set('Opening browser... Approve access on Spotify to finish.')

        state = secrets.token_urlsafe(24)
        url = build_auth_url(client_id, state)

        def worker():
            try:
                try:
                    webbrowser.open(url)
                except Exception:
                    pass
                code = wait_for_callback(state, stop_event=stop_event, server_holder=server_holder)
                root.after(0, lambda: status_var.set('Exchanging code for refresh token...'))
                tokens = exchange_code(client_id, client_secret, code)
                refresh_token = tokens.get('refresh_token')
                if not refresh_token:
                    raise RuntimeError('Spotify did not return a refresh_token.')
                write_credentials(out_path, client_id, client_secret, refresh_token)

                def on_success():
                    set_busy(False)
                    open_btn.configure(state='normal')
                    status_var.set(
                        f'Success! Saved:\n{out_path}\n\n'
                        'Copy spotify.txt to AppFiles/spotifyremote/spotify.txt on your X4 Pro SD card, '
                        'then tap Refresh in Spotify Remote.'
                    )

                root.after(0, on_success)
            except Exception as exc:
                err_txt = str(exc)

                def on_fail():
                    set_busy(False)
                    status_var.set(f'Error: {err_txt}')

                root.after(0, on_fail)

        threading.Thread(target=worker, daemon=True).start()

    sign_btn = ttk.Button(btn_row, text='Sign in with Spotify', command=start_oauth)
    sign_btn.grid(row=0, column=0)

    def on_close():
        stop_event.set()
        srv = server_holder.get('server')
        if srv is not None:
            try:
                srv.server_close()
            except Exception:
                pass
        root.destroy()

    root.protocol('WM_DELETE_WINDOW', on_close)
    root.mainloop()


def main():
    if '--cli' in sys.argv:
        run_cli()
        return
    try:
        import tkinter  # noqa: F401
    except ImportError:
        run_cli()
        return
    run_gui()


if __name__ == '__main__':
    main()
