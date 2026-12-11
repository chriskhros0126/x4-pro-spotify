-- Shared playlist-style list card UI, pagination footer, and thumbnail loader.
local C_CFG = require('config')
local S = require('state')
local U = require('util')
local I = require('icons')
local SP = require('spotify')
local CACHE = require('cache')

local M = {}

M.CARD_H = 164

function M.draw_card(g, W, C, ry, card_h, row_stride, spec)
  local lw = C_CFG.ICON_LW
  local fm = U.get_font('medium')
  local fs = U.get_font('small')
  local s_lh = U.line_h(fs, 20)

  local ch = card_h or M.CARD_H
  local stride = row_stride or 178
  local active = (spec.active == true)
  local thumb_size = 124
  local tx = 36
  local ty = ry + math.floor((ch - thumb_size) / 2)
  local text_x = 174
  local text_w_max = W - 208
  local has_q = (type(spec.on_queue) == 'function')
  local meta_w_max = has_q and (text_w_max - 64) or text_w_max

  if active then
    g:rect(20, ry, W - 40, ch, { line_width = 3, radius = 12, color = C.fg })
    g:rect(24, ry + 4, W - 48, ch - 8, { line_width = 1, radius = 9, color = C.fg })
    g:rect(22, ry + 6, 6, ch - 12, { fill = true, radius = 3, color = C.fg })
  end

  local turl = spec.thumb_url or ''
  local thumb = (turl ~= '') and S.thumbs[turl] or nil
  if thumb then
    local ok_img = I.draw_eink_image(g, thumb, tx, ty, thumb_size, thumb_size)
    if ok_img then
      g:rect(tx - 1, ty - 1, thumb_size + 2, thumb_size + 2, { line_width = active and 3 or 1, color = C.fg })
    else
      I.draw_pl_placeholder(g, tx, ty, thumb_size, C)
    end
  else
    I.draw_pl_placeholder(g, tx, ty, thumb_size, C)
  end

  local title = tostring(spec.title or '')
  local sub = tostring(spec.sub or '')
  local meta = tostring(spec.meta or '')

  if active then
    local badge = tostring(spec.badge or 'PLAYING')
    local bw_pill = U.text_w(fs, badge) + 16
    g:rect(text_x, ry + 20, bw_pill, 24, { line_width = lw, radius = 6, color = C.fg })
    U.draw_text(g, text_x + 8, ry + 22, badge, fs, C.fg, true)

    U.draw_text(g, text_x, ry + 52, U.fit_single_line(fm, title, text_w_max), fm, C.fg, true)
    if sub ~= '' then
      U.draw_text(g, text_x, ry + 86, U.fit_single_line(fs, sub, text_w_max), fs, C.fg, false)
    end
    if meta ~= '' then
      U.draw_text(g, text_x, ry + 118, U.fit_single_line(fs, meta, meta_w_max), fs, C.fg, true)
    end
  else
    U.draw_text(g, text_x, ry + 26, U.fit_single_line(fm, title, text_w_max), fm, C.fg, true)
    if sub ~= '' then
      local dlines = U.wrap_lines(sub, fs, text_w_max, 2)
      for li, ln in ipairs(dlines) do
        U.draw_text(g, text_x, ry + 62 + (li - 1) * (s_lh + 2), ln, fs, C.fg, false)
      end
    end
    if meta ~= '' then
      U.draw_text(g, text_x, ry + 118, U.fit_single_line(fs, meta, meta_w_max), fs, C.fg, false)
    end
  end

  if has_q then
    local qx, qy, qw, qh = W - 88, ry + 112, 54, 36
    g:rect(qx, qy, qw, qh, { line_width = lw, radius = 8, color = C.fg })
    U.draw_text(g, qx + math.floor((qw - U.text_w(fs, '+Q')) / 2), qy + math.floor((qh - s_lh) / 2), '+Q', fs, C.fg, true)
    -- Register +Q before the card tap target so first-match hit testing wins
    S.add_button(qx - 6, qy - 6, qw + 12, qh + 12, spec.on_queue)
  end

  if type(spec.on_thumb) == 'function' then
    S.add_button(20, ry, 148, ch, spec.on_thumb)
    if type(spec.on_tap) == 'function' then
      S.add_button(168, ry, W - 188, ch, spec.on_tap)
    end
  elseif type(spec.on_tap) == 'function' then
    S.add_button(20, ry, W - 40, ch, spec.on_tap)
  end

  if spec.has_next and not active and not spec.next_active then
    local dy = ry + ch + math.floor((stride - ch) / 2)
    g:line(24, dy, W - 24, dy, { line_width = 1, color = C.fg })
  end
end

local function is_search_item_active(it)
  if not it then return false end
  if it.kind == 'track' then
    return (it.uri or '') ~= '' and S.track.uri == it.uri
  elseif it.kind == 'album' then
    return (S.track.album_id ~= '' and it.id == S.track.album_id)
      or (S.track.context_uri ~= '' and it.uri == S.track.context_uri)
  elseif it.kind == 'artist' then
    return (it.id or '') ~= '' and S.track.artist_id == it.id
  elseif it.kind == 'playlist' then
    return (S.track.context_uri or '') ~= '' and it.uri == S.track.context_uri
  end
  return false
end

function M.search_card_spec(it, next_it, return_screen, handlers)
  local active = is_search_item_active(it)
  local next_active = is_search_item_active(next_it)
  local title = it.name or ''
  local sub, meta = '', ''
  local on_thumb, on_tap, on_queue = nil, nil, nil

  if it.kind == 'track' then
    sub = (it.album_name and it.album_name ~= '') and ((it.artist or '') .. '  -  ' .. it.album_name) or (it.artist or '')
    meta = (it.duration_ms or 0) > 0 and U.format_ms(it.duration_ms) or 'Song'
    on_tap = function() handlers.play_uri(it.uri, it.name, nil, true) end
    if (it.uri or '') ~= '' then
      on_queue = function() handlers.add_to_queue(it.uri, it.name) end
    end
  elseif it.kind == 'album' then
    local yr = (it.year and it.year ~= '') and ('  |  ' .. it.year) or ''
    sub = (it.artist or '') .. yr
    local dur_txt = U.format_est_duration(it.total)
    meta = tostring(it.total or 0) .. ' tracks' .. (dur_txt ~= '' and ('  |  ' .. dur_txt) or '')
    if (it.uri or '') ~= '' then
      on_thumb = function() handlers.play_uri(it.uri, it.name, nil, true) end
    end
    on_tap = function() handlers.open_album_tracks(it.id, it.name, return_screen, it.thumb_url) end
  elseif it.kind == 'artist' then
    sub = (it.genre and it.genre ~= '') and it.genre or 'Artist'
    meta = 'Top 10 Songs & Albums'
    on_tap = function() handlers.open_artist(it.id, it.name, return_screen) end
  elseif it.kind == 'playlist' then
    sub = (it.desc and it.desc ~= '') and it.desc
      or ((it.owner or '') ~= '' and ('By ' .. it.owner) or 'Playlist')
    local dur_txt = U.format_est_duration(it.total)
    meta = tostring(it.total or 0) .. ' tracks' .. (dur_txt ~= '' and ('  |  ' .. dur_txt) or '')
    if (it.uri or '') ~= '' then
      on_thumb = function() handlers.play_uri(it.uri, it.name, nil, true) end
    end
    on_tap = function() handlers.open_playlist_tracks(it, return_screen) end
  end

  return {
    title = title,
    sub = sub,
    meta = meta,
    thumb_url = it.thumb_url,
    active = active,
    next_active = next_active,
    has_next = (next_it ~= nil),
    badge = 'PLAYING',
    on_thumb = on_thumb,
    on_tap = on_tap,
    on_queue = on_queue,
  }
end

function M.draw_footer(g, W, H, C, page, total_p, on_prev, on_next)
  local lw = C_CFG.ICON_LW
  local fm = U.get_font('medium')
  local fs = U.get_font('small')
  local s_lh = U.line_h(fs, 20)

  local fy = H - 82
  local btn_w = 132
  local btn_h = 60
  local has_prev = (page > 1)
  local has_next = (page < total_p)

  if has_prev then
    g:rect(20, fy, btn_w, btn_h, { line_width = lw, radius = 10, color = C.fg })
  else
    I.draw_dashed_rect(g, 20, fy, btn_w, btn_h, lw, 7, 5, C.fg)
  end
  U.draw_text(g, 20 + math.floor((btn_w - U.text_w(fs, 'Prev')) / 2), fy + math.floor((btn_h - s_lh) / 2), 'Prev', fs, C.fg, has_prev)
  S.add_button(20, fy, btn_w, btn_h, on_prev)

  local pg_lbl = tostring(page) .. ' / ' .. tostring(total_p)
  U.draw_text(g, math.floor((W - U.text_w(fm, pg_lbl)) / 2), fy + math.floor((btn_h - U.line_h(fm, 24)) / 2), pg_lbl, fm, C.fg, true)

  local nx = W - 20 - btn_w
  if has_next then
    g:rect(nx, fy, btn_w, btn_h, { line_width = lw, radius = 10, color = C.fg })
  else
    I.draw_dashed_rect(g, nx, fy, btn_w, btn_h, lw, 7, 5, C.fg)
  end
  U.draw_text(g, nx + math.floor((btn_w - U.text_w(fs, 'Next')) / 2), fy + math.floor((btn_h - s_lh) / 2), 'Next', fs, C.fg, has_next)
  S.add_button(nx, fy, btn_w, btn_h, on_next)
end

function M.cancel_thumbs(release_all)
  S.thumb_seq = S.thumb_seq + 1
  S.thumb_queue = {}
  if release_all then
    U.release_thumbs(nil)
  end
end

function M.is_thumb_screen()
  if S.screen == 'playlists' or S.screen == 'tracklist' or S.screen == 'artist' or S.screen == 'top' or S.screen == 'search' then
    return true
  end
  if S.screen == 'hub' and S.search.query ~= '' then
    return true
  end
  return false
end

local function screen_matches(screen_name)
  if S.leaving or S.screen ~= screen_name then return false end
  if screen_name == 'hub' and S.search.query == '' then return false end
  return true
end

local function pump_thumb_queue(screen_name, tseq, any_loaded)
  if not screen_matches(screen_name) or tseq ~= S.thumb_seq then
    if S.busy and S.busy_silent then SP.finish_busy(nil, false) end
    return
  end
  local turl = table.remove(S.thumb_queue, 1)
  if not turl then
    if S.busy and S.busy_silent then
      SP.finish_busy(nil, any_loaded)
    elseif any_loaded then
      U.refresh_ui()
    end
    return
  end
  local req_url = SP.cover_request_url(turl, 124)
  if req_url == '' then
    pump_thumb_queue(screen_name, tseq, any_loaded)
    return
  end
  S.req_seq = S.req_seq + 1
  local seq = S.req_seq
  S.busy = true
  S.busy_silent = true
  S.busy_label = ''
  U.keep_wifi(C_CFG.WIFI_KEEP_MS)
  SP.net_send(seq, {
    url = req_url,
    method = 'GET',
    headers = { ['Accept'] = 'image/jpeg', ['User-Agent'] = 'Mozilla/5.0 (Xteink Spotify Remote)' },
  }, function(resp)
    if not screen_matches(screen_name) or tseq ~= S.thumb_seq then return end
    if resp and resp.ok and tonumber(resp.status) == 200 and type(resp.body) == 'string' and #resp.body > 0 then
      local img = U.decode_image(resp.body, 256)
      if img then
        if S.thumbs[turl] then
          local old = S.thumbs[turl]
          S.thumbs[turl] = nil
          pcall(function() old:release() end)
        end
        S.thumbs[turl] = img
        CACHE.put(CACHE.make_key(turl, 124, S.thumbs_inv == true, S.prefs.cover_mode), resp.body, true)
        any_loaded = true
      end
    end
    pump_thumb_queue(screen_name, tseq, any_loaded)
  end)
end

function M.load_thumbs(screen_name, items, page, per_page)
  S.thumb_seq = S.thumb_seq + 1
  local tseq = S.thumb_seq
  S.thumb_queue = {}
  if S.prefs.show_cover == false then
    U.release_thumbs(nil)
    return
  end
  local cur_inv = U.should_invert_cover()
  if S.thumbs_inv ~= nil and S.thumbs_inv ~= cur_inv then
    U.release_thumbs(nil)
  end
  S.thumbs_inv = cur_inv
  if not screen_matches(screen_name) or (S.busy and not S.busy_silent) then return end

  local start_idx = ((page or 1) - 1) * per_page + 1
  local keep = {}
  local queued = {}
  local any_cached = false
  for slot = 0, per_page - 1 do
    local it = items and items[start_idx + slot] or nil
    if not it then break end
    local turl = it.thumb_url or ''
    if turl ~= '' and U.is_safe_https_url(turl) then
      keep[turl] = true
      if not S.thumbs[turl] and not queued[turl] then
        local ckey = CACHE.make_key(turl, 124, cur_inv, S.prefs.cover_mode)
        local cached = CACHE.get(ckey, true)
        if cached then
          U.extend_budget()
          local img = U.decode_image(cached, 256)
          if img then
            S.thumbs[turl] = img
            any_cached = true
          else
            CACHE.evict(ckey)
            queued[turl] = true
            S.thumb_queue[#S.thumb_queue + 1] = turl
          end
        else
          queued[turl] = true
          S.thumb_queue[#S.thumb_queue + 1] = turl
        end
      end
    end
  end
  U.release_thumbs(keep)
  if #S.thumb_queue > 0 then
    pump_thumb_queue(screen_name, tseq, any_cached)
  elseif S.busy and S.busy_silent then
    U.cancel_active_job()
    SP.finish_busy(nil, any_cached)
  elseif any_cached then
    U.refresh_ui()
  end
end

function M.load_active_thumbs()
  if S.screen == 'playlists' then
    M.load_thumbs('playlists', U.filtered_playlists(), S.pl_page, C_CFG.PL_PER_PAGE)
  elseif S.screen == 'tracklist' then
    M.load_thumbs('tracklist', S.list.items, S.list.page, C_CFG.LIST_PER_PAGE)
  elseif S.screen == 'artist' then
    M.load_thumbs('artist', S.artist.items, S.artist.page, C_CFG.ARTIST_PER_PAGE)
  elseif S.screen == 'top' then
    M.load_thumbs('top', S.top.items, S.top.page, C_CFG.TOP_PER_PAGE)
  elseif S.screen == 'search' then
    M.load_thumbs('search', S.search.items, S.search.page, C_CFG.SEARCH_PER_PAGE)
  elseif S.screen == 'hub' and S.search.query ~= '' then
    M.load_thumbs('hub', S.search.items, S.search.page, C_CFG.SEARCH_PER_PAGE)
  else
    M.cancel_thumbs(true)
  end
end

return M
