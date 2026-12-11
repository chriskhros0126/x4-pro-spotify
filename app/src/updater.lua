-- In-app Wi-Fi updater: checks GitHub Releases and downloads .xtapp in 64 KB Range chunks.
local C_CFG = require('config')
local S = require('state')
local U = require('util')
local SP = require('spotify')
local CACHE = require('cache')

local M = {}

local CHUNK_SIZE = 65536
local REPO_DL_PREFIX = 'https://github.com/chriskhros0126/x4-pro-spotify/releases/download/'

function M.is_allowed_update_url(url, require_repo_origin)
  if not U.is_safe_https_url(url) then return false end
  if require_repo_origin then
    return url:sub(1, #REPO_DL_PREFIX) == REPO_DL_PREFIX
  end
  local host = url:match('^https://([^/:?#]+)')
  if not host then return false end
  host = host:lower()
  if host == 'github.com' or host == 'objects.githubusercontent.com' or host == 'release-assets.githubusercontent.com' then
    return true
  end
  return host:match('^[a-z0-9%-]+%.githubusercontent%.com$') ~= nil
end

function M.sanitize_asset_name(name)
  local base = tostring(name or ''):match('([^/\\]+)$') or ''
  if base:find('..', 1, true) or not base:match('^[A-Za-z0-9._-]+%.xtapp$') then
    return C_CFG.UPDATE_ASSET_NAME
  end
  return base
end

local function header_val(hdrs, target_key)
  if type(hdrs) ~= 'table' then return nil end
  local lk = target_key:lower()
  for k, v in pairs(hdrs) do
    if tostring(k):lower() == lk then
      return tostring(v)
    end
  end
  return nil
end

local function parse_content_range_total(hdrs)
  local cr = header_val(hdrs, 'content-range')
  if not cr then return nil end
  local tot = cr:match('/(%d+)%s*$')
  return tot and tonumber(tot) or nil
end

function M.xtap_total_size(blob)
  if type(blob) ~= 'string' or #blob < 16 or blob:sub(1, 4) ~= 'XTAP' then
    return nil
  end
  local b1, b2, b3, b4 = blob:byte(9, 12)
  if not b1 then return nil end
  return b1 + b2 * 256 + b3 * 65536 + b4 * 16777216
end

function M.verify_saved_file(fname, full_body)
  if not (ctx.files and type(ctx.files.read) == 'function') then return false end
  local n = #full_body
  if n < 16 then return false end
  local ok_h, head = pcall(function() return ctx.files:read(fname, 0, 4) end)
  if not ok_h or head ~= 'XTAP' then return false end
  local ok_t, tail = pcall(function() return ctx.files:read(fname, n - 8, 8) end)
  return ok_t and tail == full_body:sub(n - 7, n)
end

local function write_verified_file(fname, full_body)
  if not (ctx.files and type(ctx.files.write) == 'function') then
    return false, 'Files API unavailable.'
  end
  pcall(function() ctx.files:remove(fname) end)
  local ok_wr, wr_res = pcall(function() return ctx.files:write(fname, full_body) end)
  if ok_wr and wr_res ~= false and M.verify_saved_file(fname, full_body) then
    return true, nil
  end
  if type(ctx.files.append) == 'function' then
    pcall(function() ctx.files:remove(fname) end)
    local ok1, r1 = pcall(function() return ctx.files:write(fname, full_body:sub(1, CHUNK_SIZE)) end)
    if ok1 and r1 ~= false then
      local pos = CHUNK_SIZE + 1
      local app_ok = true
      while pos <= #full_body do
        local fin = math.min(#full_body, pos + CHUNK_SIZE - 1)
        local slice = full_body:sub(pos, fin)
        local ok_a, ra = pcall(function() return ctx.files:append(fname, slice) end)
        if not ok_a or ra == false then
          app_ok = false
          break
        end
        pos = fin + 1
      end
      if app_ok and M.verify_saved_file(fname, full_body) then
        return true, nil
      end
    end
  end
  pcall(function() ctx.files:remove(fname) end)
  return false, 'Write truncated on SD card.'
end

function M.parse_version(str)
  local clean = tostring(str or ''):gsub('^[vV]', '')
  local a, b, c = clean:match('(%d+)%.(%d+)%.(%d+)')
  if a then
    return tonumber(a) or 0, tonumber(b) or 0, tonumber(c) or 0
  end
  local x, y = clean:match('(%d+)%.(%d+)')
  if x then
    return tonumber(x) or 0, tonumber(y) or 0, 0
  end
  return tonumber(clean:match('(%d+)')) or 0, 0, 0
end

function M.compare_versions(a, b)
  local a1, a2, a3 = M.parse_version(a)
  local b1, b2, b3 = M.parse_version(b)
  if a1 ~= b1 then return a1 > b1 and 1 or -1 end
  if a2 ~= b2 then return a2 > b2 and 1 or -1 end
  if a3 ~= b3 then return a3 > b3 and 1 or -1 end
  return 0
end

function M.try_open_downloaded()
  local p = S.update.saved_path
  if p == '' then return end
  local opened = false
  if ctx.system and type(ctx.system.open) == 'function' then
    local ok1, r1 = pcall(function() return ctx.system:open('/' .. p) end)
    if ok1 and r1 ~= false and r1 ~= nil then
      opened = true
    else
      local ok2, r2 = pcall(function() return ctx.system:open(p) end)
      if ok2 and r2 ~= false and r2 ~= nil then
        opened = true
      end
    end
  end
  if opened then
    S.settings_msg = 'Opened installer for ' .. p
  else
    S.settings_msg = 'Saved to ' .. p .. '. Open All Files (filter: All) to install.'
  end
  U.refresh_ui()
end

function M.check_update()
  if (S.busy and not S.busy_silent) or S.update.checking or S.update.downloading then return end
  S.req_seq = S.req_seq + 1
  local seq = S.req_seq
  S.update.checking = true
  S.update.available = false
  S.update.saved_path = ''
  S.settings_msg = 'Checking GitHub Releases...'
  S.busy = true
  S.busy_silent = true
  U.keep_wifi(C_CFG.WIFI_KEEP_MS)
  U.refresh_ui()

  SP.net_send(seq, {
    url = C_CFG.UPDATE_API_URL,
    method = 'GET',
    headers = {
      ['Accept'] = 'application/vnd.github+json',
      ['User-Agent'] = C_CFG.LRCLIB_UA,
    },
  }, function(resp)
    S.update.checking = false
    if not resp or not resp.ok then
      local e = resp and resp.err or 'no answer'
      S.settings_msg = (e == 'no_network') and 'No Wi-Fi connection.' or ('Update check failed: ' .. tostring(e))
      SP.finish_busy(nil, S.screen == 'settings')
      return
    end
    local st = tonumber(resp.status) or 0
    if st == 404 then
      S.settings_msg = 'No GitHub release published yet.'
      SP.finish_busy(nil, S.screen == 'settings')
      return
    end
    if st ~= 200 then
      S.settings_msg = 'GitHub returned HTTP ' .. tostring(st)
      SP.finish_busy(nil, S.screen == 'settings')
      return
    end
    local d = U.json_decode(resp.body)
    if type(d) ~= 'table' or type(d.tag_name) ~= 'string' then
      S.settings_msg = 'Could not read release info.'
      SP.finish_busy(nil, S.screen == 'settings')
      return
    end

    local raw_tag = d.tag_name:gsub('^[vV]', '')
    local dl_url, asset_name, asset_size = '', C_CFG.UPDATE_ASSET_NAME, 0
    if type(d.assets) == 'table' then
      for _k, asset in ipairs(d.assets) do
        if type(asset) == 'table' and type(asset.name) == 'string' and type(asset.browser_download_url) == 'string' then
          local cand_url = asset.browser_download_url
          if M.is_allowed_update_url(cand_url, true) then
            if asset.name == C_CFG.UPDATE_ASSET_NAME then
              dl_url = cand_url
              asset_name = M.sanitize_asset_name(asset.name)
              asset_size = tonumber(asset.size) or 0
              break
            elseif dl_url == '' and asset.name:lower():match('%.xtapp$') then
              dl_url = cand_url
              asset_name = M.sanitize_asset_name(asset.name)
              asset_size = tonumber(asset.size) or 0
            end
          end
        end
      end
    end

    S.update.latest_ver = raw_tag
    if M.compare_versions(raw_tag, C_CFG.VERSION) > 0 then
      if asset_size > C_CFG.MAX_UPDATE_BYTES then
        S.update.available = false
        S.settings_msg = 'Update file exceeds maximum allowed size.'
      elseif dl_url ~= '' then
        S.update.available = true
        S.update.download_url = dl_url
        S.update.asset_name = asset_name
        S.update.asset_size = asset_size
        local kb = asset_size > 0 and (' (' .. tostring(math.floor((asset_size + 1023) / 1024)) .. ' KB)') or ''
        S.settings_msg = 'Update v' .. raw_tag .. ' available' .. kb .. '. Tap Download.'
      else
        S.update.available = false
        S.settings_msg = 'v' .. raw_tag .. ' found, but no .xtapp file attached.'
      end
    else
      S.update.available = false
      S.settings_msg = 'Up to date (v' .. C_CFG.VERSION .. ', latest: v' .. raw_tag .. ').'
    end
    SP.finish_busy(nil, S.screen == 'settings')
  end)
end

local function fail_download(msg, chunks)
  chunks = nil
  S.update.downloading = false
  S.settings_msg = msg
  pcall(function()
    if ctx.gc and ctx.gc.collect then ctx.gc:collect() end
  end)
  SP.finish_busy(nil, S.screen == 'settings')
end

local function finalize_download(chunks, total_size)
  local full_body = table.concat(chunks)
  chunks = nil
  local hdr_total = M.xtap_total_size(full_body)
  if not hdr_total or hdr_total ~= #full_body or #full_body > C_CFG.MAX_UPDATE_BYTES or (total_size > 0 and #full_body ~= total_size) then
    fail_download('Download incomplete (' .. tostring(math.floor(#full_body / 1024)) .. ' KB). Use USB to update.', nil)
    return
  end

  local fname = M.sanitize_asset_name(S.update.asset_name)
  local ok_wr, wr_err = write_verified_file(fname, full_body)
  full_body = nil
  pcall(function()
    if ctx.gc and ctx.gc.collect then ctx.gc:collect() end
  end)
  S.update.downloading = false
  if not ok_wr then
    S.settings_msg = wr_err or ('Could not save ' .. fname .. ' to AppFiles.')
    SP.finish_busy(nil, S.screen == 'settings')
    return
  end
  S.update.saved_path = U.files_dir() .. '/' .. fname
  SP.finish_busy(nil, false)
  M.try_open_downloaded()
end

local function fetch_chunk(seq, url, offset, total_size, chunks, redirects)
  local end_b = (total_size > 0) and math.min(total_size - 1, offset + CHUNK_SIZE - 1) or (offset + CHUNK_SIZE - 1)
  local pct = (total_size > 0) and math.min(99, math.floor((offset * 100) / total_size)) or 0
  S.settings_msg = 'Downloading v' .. S.update.latest_ver .. ' (' .. tostring(pct) .. '%)...'
  U.refresh_ui()

  SP.net_send(seq, {
    url = url,
    method = 'GET',
    timeout_ms = 30000,
    headers = {
      ['Range'] = 'bytes=' .. tostring(offset) .. '-' .. tostring(end_b),
      ['Accept'] = 'application/octet-stream',
      ['User-Agent'] = C_CFG.LRCLIB_UA,
    },
  }, function(resp)
    if not resp or not resp.ok then
      local e = resp and resp.err or 'no answer'
      fail_download((e == 'no_network') and 'No Wi-Fi connection.' or ('Download failed: ' .. tostring(e)), chunks)
      return
    end
    local st = tonumber(resp.status) or 0
    if st == 301 or st == 302 or st == 303 or st == 307 or st == 308 then
      local loc = header_val(resp.headers, 'location')
      if loc and loc ~= '' and (redirects or 0) < 4 then
        if not M.is_allowed_update_url(loc, false) then
          fail_download('Blocked untrusted update redirect.', chunks)
          return
        end
        fetch_chunk(seq, loc, offset, total_size, chunks, (redirects or 0) + 1)
        return
      end
      fail_download('Download redirect failed.', chunks)
      return
    end

    if type(resp.url) == 'string' and resp.url ~= '' and not M.is_allowed_update_url(resp.url, false) then
      fail_download('Blocked untrusted update host.', chunks)
      return
    end

    local body = resp.body
    if st == 206 and type(body) == 'string' and #body > 0 then
      local cr_total = parse_content_range_total(resp.headers)
      local next_total = (total_size > 0) and total_size or (cr_total or 0)
      local next_off = offset + #body
      if next_total > C_CFG.MAX_UPDATE_BYTES or next_off > C_CFG.MAX_UPDATE_BYTES then
        fail_download('Update exceeds maximum size limit.', chunks)
        return
      end
      local final_url = (type(resp.url) == 'string' and resp.url ~= '') and resp.url or url
      local expected_len = end_b - offset + 1
      chunks[#chunks + 1] = body
      if (next_total > 0 and next_off >= next_total) or (next_total <= 0 and #body < expected_len) then
        finalize_download(chunks, next_total)
      else
        fetch_chunk(seq, final_url, next_off, next_total, chunks, redirects)
      end
      return
    end

    if st == 200 and type(body) == 'string' and offset == 0 then
      if #body > C_CFG.MAX_UPDATE_BYTES then
        fail_download('Update exceeds maximum size limit.', chunks)
        return
      end
      local hdr_len = M.xtap_total_size(body)
      if hdr_len and hdr_len == #body and (total_size <= 0 or #body == total_size) then
        finalize_download({ body }, total_size)
        return
      end
      local redir_url = (type(resp.url) == 'string' and resp.url ~= '' and resp.url ~= url) and resp.url or nil
      if redir_url and (redirects or 0) < 4 then
        fetch_chunk(seq, redir_url, 0, total_size, {}, (redirects or 0) + 1)
        return
      end
      fail_download('Download capped at ' .. tostring(math.floor(#body / 1024)) .. ' KB (use USB to update).', chunks)
      return
    end

    fail_download('Invalid update chunk (HTTP ' .. tostring(st) .. ').', chunks)
  end)
end

function M.download_update()
  if not S.update.available or S.update.download_url == '' then return end
  if not M.is_allowed_update_url(S.update.download_url, true) then
    S.settings_msg = 'Blocked untrusted update URL.'
    U.refresh_ui()
    return
  end
  if (S.busy and not S.busy_silent) or S.update.downloading or S.update.checking then return end

  -- Free cached cover bitmaps before buffering update chunks in RAM
  U.release_cover()
  U.release_thumbs(nil)
  CACHE.clear_mem()
  pcall(function()
    if ctx.gc and ctx.gc.collect then ctx.gc:collect() end
  end)

  S.req_seq = S.req_seq + 1
  local seq = S.req_seq
  S.update.downloading = true
  S.update.saved_path = ''
  S.busy = true
  S.busy_silent = true
  U.keep_wifi(C_CFG.WIFI_KEEP_MS)

  local total = tonumber(S.update.asset_size) or 0
  fetch_chunk(seq, S.update.download_url, 0, total, {}, 0)
end

return M
