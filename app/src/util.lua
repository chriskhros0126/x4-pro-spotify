-- Screen, theme, typography, text wrapping, resource cancellation, and parsing helpers.
local C_CFG = require('config')
local S = require('state')

local M = {}

local DARK_BOOL_KEYS = {
  'dark_mode', 'is_dark', 'dark', 'night_mode', 'is_night', 'night',
  'inverted', 'invert', 'inverse', 'negative', 'reverse',
  'dark_theme', 'system_dark', 'global_dark', 'invert_colors', 'color_invert', 'eink_invert',
}
local DARK_ENUM_KEYS = {
  'theme', 'color_mode', 'colour_mode', 'color_scheme', 'colour_scheme',
  'appearance', 'scheme', 'mode', 'style',
}

function M.screen_size()
  local w, h = 480, 800
  pcall(function()
    if ctx.screen then
      local sw = tonumber(ctx.screen.width)
      local sh = tonumber(ctx.screen.height)
      if sw and sw >= 200 then w = math.floor(sw) end
      if sh and sh >= 200 then h = math.floor(sh) end
    end
  end)
  return w, h
end

function M.cover_box_size()
  local W = M.screen_size()
  return math.min(372, W - 108)
end

function M.supports_4gray()
  local ok, gs = pcall(function() return ctx.screen and tonumber(ctx.screen.gray_still) end)
  return ok and gs == 4
end

function M.want_gray_cover()
  return S.prefs.cover_mode ~= 'bw' and M.supports_4gray()
end

function M.decode_image(bytes, max_px)
  local sz = max_px or 512
  if M.want_gray_cover() then
    local ok, img = pcall(function()
      return ctx.image:decode(bytes, { max_w = sz, max_h = sz, gray = true })
    end)
    if ok and img then return img end
  end
  local ok, img = pcall(function()
    return ctx.image:decode(bytes, { max_w = sz, max_h = sz })
  end)
  if ok and img then return img end
  return nil
end

function M.is_dark_string(v)
  if type(v) ~= 'string' then return nil end
  local lo = v:lower()
  if lo == 'dark' or lo == 'night' or lo == 'inverted' or lo == 'inverse' or lo == 'negative' or lo == 'black' then
    return true
  end
  if lo == 'light' or lo == 'day' or lo == 'normal' or lo == 'default' or lo == 'white' or lo == 'off' then
    return false
  end
  if lo:find('dark', 1, true) or lo:find('night', 1, true) or lo:find('invert', 1, true) then
    return true
  end
  return nil
end

function M.is_dark_value(v)
  if type(v) == 'boolean' then return v end
  if type(v) == 'string' then return M.is_dark_string(v) == true end
  return false
end

function M.table_dark_flag(t)
  if type(t) ~= 'table' and type(t) ~= 'userdata' then return nil end
  local saw_false = false
  for _k, key in ipairs(DARK_BOOL_KEYS) do
    local ok, v = pcall(function() return t[key] end)
    if ok and v ~= nil and type(v) ~= 'function' then
      if v == true or v == 1 or M.is_dark_string(v) == true then return true end
      if v == false or v == 0 or M.is_dark_string(v) == false then saw_false = true end
    end
  end
  for _k, key in ipairs(DARK_ENUM_KEYS) do
    local ok, v = pcall(function() return t[key] end)
    if ok and type(v) == 'string' then
      local ds = M.is_dark_string(v)
      if ds == true then return true end
      if ds == false then saw_false = true end
    end
  end
  if saw_false then return false end
  if type(t) == 'table' then
    local fuzzy = nil
    pcall(function()
      for k, v in pairs(t) do
        if type(v) ~= 'function' then
          local kl = tostring(k):lower()
          local is_aux = kl:find('sleep', 1, true) or kl:find('lock', 1, true) or kl:find('cap', 1, true)
          if not is_aux and (kl:find('dark', 1, true) or kl:find('night', 1, true) or kl:find('invert', 1, true) or kl:find('negat', 1, true)) then
            if v == true or v == 1 or M.is_dark_string(v) == true then
              fuzzy = true
              return
            elseif v == false or v == 0 or M.is_dark_string(v) == false then
              fuzzy = false
            end
          end
        end
      end
    end)
    if fuzzy ~= nil then return fuzzy end
  end
  return nil
end

function M.check_dark_obj(obj)
  if type(obj) ~= 'table' and type(obj) ~= 'userdata' then return nil end
  local tf = M.table_dark_flag(obj)
  if tf ~= nil then return tf end
  for _k, mname in ipairs({ 'display', 'get_theme', 'status' }) do
    local ok_fn, fn = pcall(function() return obj[mname] end)
    if ok_fn and type(fn) == 'function' then
      local ok2, r = pcall(function() return fn(obj) end)
      if ok2 and r ~= nil then
        if type(r) == 'boolean' or type(r) == 'string' then
          local ds = (type(r) == 'boolean') and r or M.is_dark_string(r)
          if ds ~= nil then return ds end
        elseif type(r) == 'table' or type(r) == 'userdata' then
          local rf = M.table_dark_flag(r)
          if rf ~= nil then return rf end
        end
      end
    end
  end
  return nil
end

function M.sys_dark_mode()
  local now = M.now_ms()
  if now and S.dark_cache_ms and S.dark_cache_val ~= nil and now >= S.dark_cache_ms and (now - S.dark_cache_ms) < 300 then
    return S.dark_cache_val
  end
  local sys_dark = false
  pcall(function()
    if ctx.device and type(ctx.device.display) == 'function' then
      local ok_d, disp = pcall(function() return ctx.device:display() end)
      if ok_d and disp ~= nil then
        if type(disp) == 'boolean' or type(disp) == 'string' then
          if M.is_dark_value(disp) then sys_dark = true; return end
        else
          local df = M.table_dark_flag(disp)
          if df ~= nil then sys_dark = df; return end
        end
      end
    end
    if M.is_dark_value(ctx.theme) or M.is_dark_value(ctx.dark_mode) then
      sys_dark = true
      return
    end
    for _k, mod_name in ipairs({ 'screen', 'display', 'device', 'system', 'ui', 'frontlight' }) do
      local mod = ctx[mod_name]
      if mod then
        local r = M.check_dark_obj(mod)
        if r ~= nil then
          sys_dark = r
          return
        end
      end
    end
  end)
  S.dark_cache_val = sys_dark
  S.dark_cache_ms = now or 0
  return sys_dark
end

function M.should_invert_cover()
  return M.sys_dark_mode()
end

function M.theme_palette()
  return { dark = false, bg = 0, fg = 15, inv_bg = 15, inv_fg = 0 }
end

function M.extend_budget()
  pcall(function()
    if ctx.budget and ctx.budget.extend then ctx.budget:extend() end
  end)
end

function M.get_font(name)
  if S.prefs.font == 'ttf' and C_CFG.TTF_PX[name] then
    if S.font_cache[name] then return S.font_cache[name] end
    M.extend_budget()
    local ok, tf = pcall(function() return ctx.fonts and ctx.fonts:size(C_CFG.TTF_PX[name]) end)
    if ok and tf then
      S.font_cache[name] = tf
      return tf
    end
  end
  local f = nil
  pcall(function()
    if ctx.fonts then f = ctx.fonts[name] end
  end)
  return f
end

function M.text_w(f, s)
  if not f or type(s) ~= 'string' or s == '' then return 0 end
  local ok, w = pcall(function() return f:measure(s) end)
  if ok and type(w) == 'number' then return w end
  return #s * 11
end

function M.line_h(f, fallback)
  if f then
    local ok, h = pcall(function() return tonumber(f.line_height) end)
    if ok and h and h > 0 then return h end
  end
  return fallback or 24
end

function M.drop_last_utf8(s)
  return (s:gsub('[%z\1-\127\192-\255][\128-\191]*$', ''))
end

function M.fit_single_line(f, s, maxw)
  local txt = tostring(s or '')
  if txt == '' or M.text_w(f, txt) <= maxw then return txt end
  local ellipsis = '...'
  if #txt > 8 then
    local ends = {}
    local i, n = 1, #txt
    while i <= n do
      local b = txt:byte(i)
      local len = 1
      if b >= 0xF0 then len = 4
      elseif b >= 0xE0 then len = 3
      elseif b >= 0xC2 then len = 2
      end
      local e = math.min(n, i + len - 1)
      ends[#ends + 1] = e
      i = e + 1
    end
    if #ends > 1 then
      local lo, hi, best = 1, #ends - 1, 1
      while lo <= hi do
        local mid = math.floor((lo + hi) / 2)
        if M.text_w(f, txt:sub(1, ends[mid]) .. ellipsis) <= maxw then
          best = mid
          lo = mid + 1
        else
          hi = mid - 1
        end
      end
      return txt:sub(1, ends[best]) .. ellipsis
    end
  end
  while #txt > 1 and M.text_w(f, txt .. ellipsis) > maxw do
    local shorter = M.drop_last_utf8(txt)
    if shorter == txt or shorter == '' then break end
    txt = shorter
  end
  return txt .. ellipsis
end

function M.draw_text(g, x, y, s, f, col, heavy)
  if S.prefs.font == 'sys' then
    g:text(x, y, s, { font = f, color = col, bold = (heavy == true) })
    return
  end
  local opts = { font = f, color = col, bold = true }
  g:text(x, y, s, opts)
  g:text(x + 1, y, s, opts)
  if heavy then
    g:text(x, y + 1, s, opts)
  end
end

function M.draw_text_light(g, x, y, s, f, col)
  g:text(x, y, s, { font = f, color = col, bold = false })
end

-- Word-wrap on ASCII spaces/tabs only (%s matches bytes inside some UTF-8 chars)
function M.wrap_lines(s, f, maxw, max_lines)
  local out = {}
  local raw = tostring(s or '')
  for para in (raw .. '\n'):gmatch('([^\n]*)\n') do
    local line = ''
    for word in para:gmatch('[^ \t]+') do
      local cand = line == '' and word or (line .. ' ' .. word)
      if line ~= '' and M.text_w(f, cand) > maxw then
        out[#out + 1] = line
        line = word
      else
        line = cand
      end
    end
    if line ~= '' or #out == 0 then
      out[#out + 1] = line
    end
  end
  if max_lines and #out > max_lines then
    local trimmed = {}
    for i = 1, max_lines do
      trimmed[i] = out[i]
    end
    trimmed[max_lines] = M.fit_single_line(f, trimmed[max_lines] .. '...', maxw)
    return trimmed
  end
  for i = 1, #out do
    out[i] = M.fit_single_line(f, out[i], maxw)
  end
  return out
end

function M.format_ms(ms)
  local n = tonumber(ms) or 0
  if n < 0 then n = 0 end
  local total_sec = math.floor(n / 1000)
  local mins = math.floor(total_sec / 60)
  local secs = total_sec % 60
  return string.format('%d:%02d', mins, secs)
end

function M.urlenc(s)
  return (tostring(s or ''):gsub('[^A-Za-z0-9%-%._~]', function(c)
    return string.format('%%%02X', c:byte())
  end))
end

function M.now_sec()
  local ok, t = pcall(function() return ctx.clock:now() end)
  if ok and type(t) == 'table' and tonumber(t.epoch_sec) then
    return math.floor(tonumber(t.epoch_sec)), t
  end
  return 0, nil
end

function M.now_ms()
  local ok, t = pcall(function() return ctx.clock:millis() end)
  return ok and tonumber(t) or nil
end

function M.clock_label()
  local _s, t = M.now_sec()
  if t and tonumber(t.hour) then
    return string.format('%02d:%02d', tonumber(t.hour), tonumber(t.minute) or 0)
  end
  return ''
end

function M.files_dir()
  local ok, p = pcall(function() return ctx.files and ctx.files.path end)
  if ok and type(p) == 'string' and p ~= '' then
    return (p:gsub('^/', ''))
  end
  return 'AppFiles/spotifyremote'
end

function M.refresh_ui(mode)
  if mode == 'full' then
    local ok = pcall(function() ctx:invalidate('full') end)
    if ok then return end
  end
  pcall(function() ctx:invalidate() end)
end

function M.keep_wifi(ms)
  pcall(function()
    if ctx.net then ctx.net:keep_wifi(ms) end
  end)
end

function M.json_decode(s)
  if type(s) ~= 'string' or s == '' then return nil end
  local ok, v = pcall(function() return ctx.json:decode(s) end)
  if ok and type(v) == 'table' then return v end
  return nil
end

function M.json_encode(v)
  local ok, s = pcall(function() return ctx.json:encode(v) end)
  if ok and type(s) == 'string' then return s end
  return nil
end

function M.storage_read(name)
  local ok, data = pcall(function() return ctx.storage:read(name) end)
  if ok and type(data) == 'string' then return data end
  return nil
end

function M.storage_write(name, data)
  pcall(function() ctx.storage:write(name, data) end)
end

function M.active_cover_img()
  if S.prefs.show_cover == false or S.cover_img == nil or S.cover_base_url == '' then return nil end
  if S.cover_inv ~= M.should_invert_cover() then return nil end
  return S.cover_img
end

function M.release_cover()
  if S.cover_img then
    local old = S.cover_img
    S.cover_img = nil
    pcall(function() old:release() end)
  end
  S.cover_base_url = ''
  S.cover_inv = nil
  S.cover_fail_key = ''
  S.cover_fail_ms = nil
  pcall(function()
    if ctx.gc and ctx.gc.collect then ctx.gc:collect() end
  end)
end

function M.cover_in_cooldown(want_key)
  if S.cover_fail_key ~= want_key or not S.cover_fail_ms then return false end
  local t = M.now_ms()
  if not t then return false end
  return (t >= S.cover_fail_ms) and ((t - S.cover_fail_ms) < C_CFG.COVER_RETRY_MS)
end

function M.cancel_active_job()
  if S.active_job then
    local j = S.active_job
    S.active_job = nil
    pcall(function() j:cancel() end)
  end
end

function M.cancel_poll()
  if S.poll_timer then
    local t = S.poll_timer
    S.poll_timer = nil
    pcall(function() t:cancel() end)
  end
end

function M.cancel_vol_timer()
  if S.vol_timer then
    local t = S.vol_timer
    S.vol_timer = nil
    pcall(function() t:cancel() end)
  end
end

function M.cancel_theme_sync()
  if S.theme_sync_timer then
    local t = S.theme_sync_timer
    S.theme_sync_timer = nil
    pcall(function() t:cancel() end)
  end
end

function M.cancel_lyrics_timer()
  if S.lyrics_timer then
    local t = S.lyrics_timer
    S.lyrics_timer = nil
    pcall(function() t:cancel() end)
  end
end

function M.cancel_toast_timer()
  if S.toast_timer then
    local t = S.toast_timer
    S.toast_timer = nil
    pcall(function() t:cancel() end)
  end
end

function M.show_toast(msg, duration_ms)
  M.cancel_toast_timer()
  S.toast_msg = tostring(msg or '')
  M.refresh_ui()
  if S.toast_msg == '' then return end
  local ok, t = pcall(function()
    return ctx:after(duration_ms or 2200, function()
      pcall(function()
        S.toast_timer = nil
        if not S.leaving and S.toast_msg ~= '' then
          S.toast_msg = ''
          M.refresh_ui()
        end
      end)
    end)
  end)
  if ok and t then S.toast_timer = t end
end

function M.format_played_at(iso)
  local s = tostring(iso or '')
  local md, hm = s:match('^%d%d%d%d%-(%d%d%-%d%d)T(%d%d:%d%d)')
  if md and hm then
    return md .. ' ' .. hm
  end
  return ''
end

function M.parse_lrc(raw)
  local out = {}
  local src = tostring(raw or ''):gsub('\r\n', '\n'):gsub('\r', '\n')
  for line in (src .. '\n'):gmatch('([^\n]*)\n') do
    local tags = {}
    local pos = 1
    while true do
      local s_idx, e_idx, m_str, sec_str, frac_str = line:find('^%s*%[(%d+):(%d%d)%.?(%d*)%]', pos)
      if not s_idx then break end
      local mins = tonumber(m_str) or 0
      local secs = tonumber(sec_str) or 0
      local fms = 0
      if frac_str and #frac_str > 0 then
        local flen = #frac_str
        if flen == 1 then
          fms = (tonumber(frac_str) or 0) * 100
        elseif flen == 2 then
          fms = (tonumber(frac_str) or 0) * 10
        else
          fms = tonumber(frac_str:sub(1, 3)) or 0
        end
      end
      tags[#tags + 1] = mins * 60000 + secs * 1000 + fms
      pos = e_idx + 1
    end
    if #tags > 0 then
      local txt = M.trim_val(line:sub(pos))
      if txt ~= '' then
        for _k, t_ms in ipairs(tags) do
          out[#out + 1] = { ms = t_ms, text = txt }
        end
      end
    end
  end
  table.sort(out, function(a, b) return a.ms < b.ms end)
  return out
end

function M.pick_cover_url(images, min_w, max_w)
  if type(images) ~= 'table' or #images == 0 then return '' end
  local lo, hi = min_w or 372, max_w or 1000
  local best_mid, best_mid_w = nil, 999999
  local best_small, best_small_w = nil, 0
  for _k, im in ipairs(images) do
    if type(im) == 'table' and type(im.url) == 'string' and im.url ~= '' then
      local w = tonumber(im.width) or 0
      if w >= lo and w <= hi and w < best_mid_w then
        best_mid = im.url
        best_mid_w = w
      elseif w > 0 and w < lo and w > best_small_w then
        best_small = im.url
        best_small_w = w
      end
    end
  end
  if best_mid then return best_mid end
  if best_small then return best_small end
  local last = images[#images]
  return (type(last) == 'table' and type(last.url) == 'string') and last.url or ''
end

function M.pick_thumb_url(images)
  return M.pick_cover_url(images, 88, 320)
end

function M.extract_track_item(item)
  if type(item) ~= 'table' then return nil end
  local uri = type(item.uri) == 'string' and item.uri or ''
  local name = type(item.name) == 'string' and item.name or ''
  if uri == '' and name == '' then return nil end
  local artist_str = ''
  local first_aid = ''
  local first_aname = ''
  if type(item.artists) == 'table' and #item.artists > 0 then
    local names = {}
    for _k, a in ipairs(item.artists) do
      if type(a) == 'table' and type(a.name) == 'string' and a.name ~= '' then
        names[#names + 1] = a.name
        if first_aname == '' then
          first_aname = a.name
          first_aid = type(a.id) == 'string' and a.id or ''
        end
      end
    end
    artist_str = table.concat(names, ', ')
  elseif type(item.show) == 'table' and type(item.show.name) == 'string' then
    artist_str = item.show.name
    first_aname = artist_str
  end
  if artist_str == '' then artist_str = 'Unknown Artist' end
  local album_id = (type(item.album) == 'table' and type(item.album.id) == 'string') and item.album.id or ''
  local album_name = (type(item.album) == 'table' and type(item.album.name) == 'string') and item.album.name or ''
  local imgs = nil
  if type(item.album) == 'table' and type(item.album.images) == 'table' then
    imgs = item.album.images
  elseif type(item.images) == 'table' then
    imgs = item.images
  elseif type(item.show) == 'table' and type(item.show.images) == 'table' then
    imgs = item.show.images
  end
  return {
    id = type(item.id) == 'string' and item.id or '',
    uri = uri,
    name = name ~= '' and name or 'Unknown Title',
    artist = artist_str,
    artist_id = first_aid,
    artist_name = first_aname,
    album_id = album_id,
    album_name = album_name,
    thumb_url = imgs and M.pick_thumb_url(imgs) or '',
    duration_ms = math.floor(tonumber(item.duration_ms) or 0),
  }
end

function M.key_accepted(ev)
  local ph = ev.phase or ev.action or ev.state
  if ph == 'up' or ph == 'release' or ph == 'released' or ev.pressed == false or ev.down == false then
    return false
  end
  local t = tonumber(ev.time_ms) or M.now_ms()
  if t and S.last_key == ev.key and S.last_key_ms and t - S.last_key_ms >= 0 and t - S.last_key_ms < C_CFG.KEY_GAP_MS then
    return false
  end
  S.last_key, S.last_key_ms = ev.key, t
  return true
end

function M.side_key_dir(k)
  local d = 0
  if k == 'left' or k == 'up' or k == 'page_up' or k == 'prev' or k == 'vol_down' or k == 'volume_down' then
    d = -1
  elseif k == 'right' or k == 'down' or k == 'page_down' or k == 'next' or k == 'vol_up' or k == 'volume_up' then
    d = 1
  end
  return d
end

function M.trim_val(v)
  local s = tostring(v or ''):gsub('\r', ''):match('^%s*(.-)%s*$')
  if #s >= 2 then
    local first, last = s:sub(1, 1), s:sub(-1)
    if (first == '"' and last == '"') or (first == "'" and last == "'") then
      s = s:sub(2, -2)
    end
  end
  return s
end

function M.clean_html(s)
  local txt = tostring(s or '')
  txt = txt:gsub('<[^>]+>', ' ')
  txt = txt:gsub('&amp;', '&'):gsub('&quot;', '"'):gsub('&#x27;', "'"):gsub('&#39;', "'")
  txt = txt:gsub('&lt;', '<'):gsub('&gt;', '>'):gsub('&nbsp;', ' ')
  txt = txt:gsub('[\r\n\t]+', ' '):gsub('%s+', ' ')
  return (txt:match('^%s*(.-)%s*$') or '')
end

function M.format_est_duration(total_tracks)
  local n = tonumber(total_tracks) or 0
  if n <= 0 then return '' end
  local mins = math.floor(n * 3.5 + 0.5)
  if mins < 60 then
    return '~' .. tostring(mins) .. 'm'
  end
  local h = math.floor(mins / 60)
  local m = mins % 60
  return '~' .. tostring(h) .. 'h ' .. tostring(m) .. 'm'
end

function M.filtered_playlists()
  if S.pl_query == '' then return S.playlists end
  local q = S.pl_query:lower()
  local out = {}
  for _k, pl in ipairs(S.playlists) do
    if pl.name:lower():find(q, 1, true)
      or (pl.desc and pl.desc:lower():find(q, 1, true))
      or (pl.owner and pl.owner:lower():find(q, 1, true)) then
      out[#out + 1] = pl
    end
  end
  return out
end

function M.release_thumbs(keep_urls)
  local to_del = {}
  for k_url, v_img in pairs(S.thumbs) do
    if not keep_urls or not keep_urls[k_url] then
      to_del[#to_del + 1] = { url = k_url, img = v_img }
    end
  end
  for _k, entry in ipairs(to_del) do
    S.thumbs[entry.url] = nil
    if entry.img then
      pcall(function() entry.img:release() end)
    end
  end
  if #to_del > 0 then
    pcall(function()
      if ctx.gc and ctx.gc.collect then ctx.gc:collect() end
    end)
  end
end

function M.is_safe_https_url(url)
  if type(url) ~= 'string' or #url < 9 or #url > 2048 then return false end
  if url:sub(1, 8):lower() ~= 'https://' then return false end
  if url:find('[%z\1-\31\127]') or url:find('%s') then return false end
  return true
end

function M.sanitize_cred_val(v)
  local s = M.trim_val(v)
  if s == '' or s:find('[%z\1-\32\127]') then return '' end
  return s
end

function M.hash_hex(s)
  local txt = tostring(s or '')
  local h1, h2 = 2166136261, 3339675911
  for i = 1, #txt do
    local b = txt:byte(i)
    h1 = (h1 * 16777619 + b + i) % 4294967296
    h2 = (h2 * 65599 + b * 31 + #txt) % 4294967296
  end
  return string.format('%08x%08x', h1, h2)
end

function M.parse_kv(raw)
  local t = {}
  for line in (tostring(raw or '') .. '\n'):gmatch('([^\n]*)\n') do
    local clean = line:gsub('\r', ''):match('^%s*(.-)%s*$')
    if clean ~= '' and clean:sub(1, 1) ~= '#' and clean:sub(1, 1) ~= ';' then
      local k, v = clean:match('^([%w_]+)%s*[=:]%s*(.-)%s*$')
      if k and v then
        t[k:lower()] = M.trim_val(v)
      end
    end
  end
  return t
end

return M
