#!/usr/bin/env python3
"""Build and verification tests for the Spotify Remote XTOS Licorice mini-app."""
import json
import os
import py_compile
import re
import struct
import sys
import tempfile
import unittest
import urllib.parse

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, 'tools'))
sys.path.insert(0, ROOT)

import bundle
import get_spotify_token
import lualint55
import pack


def strip_lua_strings_and_comments(src):
    """Strip Lua comments and quoted strings so keyword/call checks do not hit string literals."""
    out = []
    i = 0
    n = len(src)
    while i < n:
        if src[i:i + 2] == '--':
            while i < n and src[i] != '\n':
                i += 1
            continue
        if src[i] in ("'", '"'):
            q = src[i]
            i += 1
            while i < n:
                if src[i] == '\\':
                    i += 2
                    continue
                if src[i] == q:
                    i += 1
                    break
                i += 1
            out.append('""')
            continue
        out.append(src[i])
        i += 1
    return ''.join(out)


class SpotifyRemoteTests(unittest.TestCase):
    def test_python_scripts_compile(self):
        scripts = [
            os.path.join(ROOT, 'tools', 'bundle.py'),
            os.path.join(ROOT, 'tools', 'pack.py'),
            os.path.join(ROOT, 'tools', 'make_icon.py'),
            os.path.join(ROOT, 'tools', 'lualint55.py'),
            os.path.join(ROOT, 'get_spotify_token.py'),
        ]
        for s in scripts:
            py_compile.compile(s, doraise=True)

    def test_lualint55(self):
        paths = lualint55.expand_paths([
            os.path.join(ROOT, 'app', 'src'),
            os.path.join(ROOT, 'app', 'index.lua'),
        ])
        self.assertGreaterEqual(len(paths), 14)
        for lua_path in paths:
            self.assertEqual(lualint55.check(lua_path), [], lua_path)
            self.assertEqual(lualint55.compile55(lua_path), [], lua_path)

    def test_bundle_matches_generated_index_and_modules_resolve(self):
        src_dir = os.path.join(ROOT, 'app', 'src')
        index_path = os.path.join(ROOT, 'app', 'index.lua')
        mods = [m[0] for m in bundle.discover_modules(src_dir)]
        self.assertEqual(mods, [
            'actions',
            'config',
            'icons',
            'screens.devices',
            'screens.player',
            'screens.playlists',
            'screens.settings',
            'screens.setup',
            'spotify',
            'state',
            'storage',
            'util',
        ])
        bundled = bundle.bundle_src(src_dir)
        with open(index_path, 'r', encoding='utf-8') as f:
            self.assertEqual(bundled, f.read())

        with tempfile.TemporaryDirectory() as tmp:
            with open(os.path.join(tmp, 'main.lua'), 'w', encoding='utf-8') as f:
                f.write("local x = require('nonexistent_mod')\n")
            with self.assertRaises(ValueError):
                bundle.bundle_src(tmp)

    def test_lua_static_rules(self):
        src_dir = os.path.join(ROOT, 'app', 'src')
        lua_path = os.path.join(ROOT, 'app', 'index.lua')
        all_lua = lualint55.expand_paths([src_dir, lua_path])
        method_mods = ('storage', 'files', 'net', 'json', 'base64', 'image', 'clock', 'input')

        for path in all_lua:
            with open(path, encoding='utf-8') as f:
                fsrc = f.read()
            code = strip_lua_strings_and_comments(fsrc)

            # Balanced blocks in every module and generated bundle
            opens = len(re.findall(r'\b(?:function|do|then|repeat)\b', code))
            closes = len(re.findall(r'\b(?:end|until)\b', code))
            elseifs = len(re.findall(r'\belseif\b', code))
            self.assertEqual(opens - elseifs, closes, f'{path}: unbalanced blocks opens={opens} elseifs={elseifs} closes={closes}')

            # No forbidden ESP32/Licorice globals or tick polling
            for forbidden in (r'\bprint\s*\(', r'\bio\.', r'\bos\.', r'\bcollectgarbage\b', r'set_tick'):
                self.assertIsNone(re.search(forbidden, code), f'{path}: forbidden pattern found: {forbidden}')

            # All ctx.<mod>:<method> calls must use colon syntax (never dot call)
            for mod in method_mods:
                for m in re.finditer(rf'\bctx\.{mod}\.(\w+)\s*\(', code):
                    self.fail(f'{path}: dot-style call on ctx.{mod}.{m.group(1)}(); expected colon call')

        with open(lua_path, encoding='utf-8') as f:
            raw = f.read()

        # Ensure PUT/POST requests set Content-Length for both JSON and empty bodies
        self.assertIn("hdrs['Content-Length'] = '0'", raw)
        self.assertIn("hdrs['Content-Length'] = tostring(#body_str)", raw)
        self.assertIn("spec.body = ''", raw)

        # Verify v2 features are present
        self.assertIn('POLL_INTERVAL_MS = 15000', raw)
        self.assertIn('PL_PER_PAGE = 3', raw)
        self.assertIn('VOL_STEP = 10', raw)
        self.assertIn('ICON_LW = 2', raw)
        self.assertIn('initial_sync_done', raw)
        self.assertIn('draw_dashed_rect', raw)
        self.assertIn('draw_refresh_icon', raw)
        self.assertIn('draw_playlist_icon', raw)
        self.assertNotIn('draw_hamburger', raw)
        refresh_fn = re.search(r'function M\.draw_refresh_icon\(.*?\nend', raw, re.S)
        self.assertIsNotNone(refresh_fn)
        self.assertNotIn('g:arc', refresh_fn.group(0))
        self.assertIn('g:polyline', refresh_fn.group(0))
        self.assertIn('ex - 6, ey', refresh_fn.group(0))
        self.assertIn('/v1/me/playlists', raw)
        self.assertIn('/v1/me/player/devices', raw)
        self.assertIn('transfer_device', raw)
        self.assertIn('open_devices', raw)
        self.assertIn('screens/devices.lua', raw)
        self.assertIn('device_ids', raw)
        self.assertIn('context_uri', raw)
        self.assertIn('/v1/me/player/volume?volume_percent=', raw)
        self.assertIn("k == 'left'", raw)
        self.assertIn("k == 'right'", raw)
        self.assertIn("k == 'up'", raw)
        self.assertIn("k == 'down'", raw)
        self.assertNotIn('KEY_LONG_MS', raw)
        self.assertNotIn('handle_player_side_key', raw)
        self.assertNotIn('cancel_key_hold', raw)
        self.assertNotIn('side_keys_swap', raw)
        self.assertIn('side_key_dir', raw)
        self.assertIn("do_skip(d < 0 and 'prev' or 'next')", raw)
        self.assertNotIn('open_diag', raw)
        self.assertNotIn('draw_diag', raw)
        self.assertNotIn('diag_last.txt', raw)
        self.assertNotIn('Show Firmware Info', raw)
        self.assertIn('ctx.device:display()', raw)
        self.assertIn('table_dark_flag', raw)
        self.assertIn('active_cover_img', raw)
        self.assertIn('schedule_theme_cover_sync', raw)
        self.assertIn('supports_4gray', raw)
        self.assertIn('want_gray_cover', raw)
        self.assertIn('decode_image', raw)
        self.assertIn('draw_eink_image', raw)
        self.assertIn('set_cover_mode', raw)
        self.assertIn('Cover Quality', raw)
        self.assertIn('4-Gray HQ', raw)
        self.assertIn('sat=0&filt=negate', raw)
        self.assertIn('&filt=greyscale', raw)
        self.assertIn('cover_box_size', raw)
        self.assertIn('COVER_RETRY_MS', raw)
        self.assertIn('cover_in_cooldown', raw)
        self.assertIn('cover_inv', raw)
        self.assertNotIn('(inv_override ~= nil) and inv_override', raw)
        self.assertNotIn('(inv_target ~= nil) and inv_target', raw)
        self.assertNotIn('cover_light_img', raw)
        self.assertNotIn('cover_dark_img', raw)
        self.assertIn('POLL_CHOICES = { 0, 5, 10, 15, 30 }', raw)
        self.assertNotIn('VOL_STEP_CHOICES', raw)
        self.assertIn('draw_gear_icon', raw)
        self.assertIn('screens/settings.lua', raw)
        self.assertIn('open_settings', raw)
        self.assertIn('set_font', raw)
        self.assertIn('set_poll_sec', raw)
        self.assertNotIn('set_cover_fix', raw)
        self.assertNotIn('Dark Mode Cover Fix', raw)
        self.assertNotIn('COVER_FIX_CHOICES', raw)
        self.assertIn('should_invert_cover', raw)
        self.assertIn('cover_request_url', raw)
        self.assertIn('images.weserv.nl', raw)
        self.assertIn('filt=negate', raw)
        self.assertIn('set_show_cover', raw)
        self.assertNotIn('set_vol_step', raw)
        self.assertNotIn('set_side_keys_swap', raw)
        self.assertIn('reload_login_from_settings', raw)
        self.assertIn('Clear Ghosting', raw)
        self.assertIn('g:clear(0)', raw)
        self.assertNotIn('g:clear(C.bg)', raw)
        self.assertNotIn('g:clear(15)', raw)
        self.assertNotIn('set_theme', raw)
        self.assertNotIn('toggle_font', raw)
        self.assertNotIn('toggle_theme', raw)
        with open(os.path.join(src_dir, 'screens', 'playlists.lua'), encoding='utf-8') as f:
            pl_src = f.read()
        self.assertNotIn('draw_gear_icon', pl_src)
        self.assertNotIn('open_settings', pl_src)
        self.assertIn('draw_refresh_icon', pl_src)
        self.assertIn('draw_dashed_rect', pl_src)
        self.assertIn("'PLAYING'", pl_src)
        self.assertNotIn('Font: TTF', pl_src)
        with open(os.path.join(src_dir, 'screens', 'player.lua'), encoding='utf-8') as f:
            player_src = f.read()
        self.assertNotIn('g:line(36, 690', player_src)
        self.assertIn('draw_home_icon', raw)
        self.assertNotIn('draw_exit_chevron', raw)
        self.assertIn('function M.draw_text(', raw)

    def test_manifest_valid(self):
        mpath = os.path.join(ROOT, 'app', 'manifest.json')
        with open(mpath, 'rb') as f:
            man = json.loads(f.read().decode('utf-8'))
        pack.validate_manifest(man, mpath)
        self.assertEqual(man['app_id'], 'spotifyremote')
        self.assertEqual(man['version'], '2.11.0')
        self.assertEqual(man['api'], '2.33')
        self.assertEqual(man['permissions'], ['net'])

    def test_pack_and_roundtrip_decrypt(self):
        app_dir = os.path.join(ROOT, 'app')
        dist_out = os.path.join(ROOT, 'dist', 'spotifyremote.xtapp')
        with tempfile.TemporaryDirectory() as tmp:
            tmp_out = os.path.join(tmp, 'spotifyremote.xtapp')
            built_path, dek = pack.pack(app_dir, out=tmp_out)
            man = pack.verify_container(built_path)

            with open(built_path, 'rb') as f:
                pkg = f.read()
            code_off, code_len = struct.unpack_from('<II', pkg, 0x18)
            cipher = pkg[code_off:code_off + code_len]
            expected_hmac = pack.licorice_section_hmac(dek, cipher).hex()
            self.assertEqual(man['hmac_code'], expected_hmac)

            iv = bytes.fromhex(man['iv_code'])
            plain = pack.licorice_ctr(dek, iv, cipher)
            files = pack.read_xtco(plain)
            self.assertEqual(len(files), 1)
            self.assertEqual(files[0][0], 'index.lua')
            with open(os.path.join(app_dir, 'index.lua'), 'rb') as f:
                self.assertEqual(files[0][1], f.read())

        self.assertTrue(os.path.isfile(dist_out), 'dist/spotifyremote.xtapp missing')
        pack.verify_container(dist_out)

    def test_oauth_helper_uses_loopback_ip_and_playlist_scopes(self):
        url = get_spotify_token.build_auth_url('cid_123', 'st_abc')
        parsed = urllib.parse.urlparse(url)
        qs = urllib.parse.parse_qs(parsed.query)
        self.assertEqual(parsed.netloc, 'accounts.spotify.com')
        self.assertEqual(qs['redirect_uri'], ['http://127.0.0.1:8888/callback'])
        self.assertNotIn('localhost', qs['redirect_uri'][0])
        for scope in (
            'user-read-playback-state',
            'user-modify-playback-state',
            'user-read-currently-playing',
            'playlist-read-private',
            'playlist-read-collaborative',
        ):
            self.assertIn(scope, qs['scope'][0])

    def test_login_exe_and_app_dir(self):
        self.assertEqual(get_spotify_token.get_app_dir(), ROOT)
        exe_path = os.path.join(ROOT, 'dist', 'SpotifyLogin.exe')
        self.assertTrue(os.path.isfile(exe_path), 'dist/SpotifyLogin.exe missing')
        self.assertGreater(os.path.getsize(exe_path), 1000000)


if __name__ == '__main__':
    unittest.main(verbosity=2)
