-- In-app Wi-Fi updater: checks GitHub Releases and downloads .xtapp to AppFiles/spotifyremote/.
local C_CFG = require('config')
local S = require('state')
local U = require('util')
local SP = require('spotify')

local M = {}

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
          if asset.name == C_CFG.UPDATE_ASSET_NAME then
            dl_url = asset.browser_download_url
            asset_name = asset.name
            asset_size = tonumber(asset.size) or 0
            break
          elseif dl_url == '' and asset.name:lower():match('%.xtapp$') then
            dl_url = asset.browser_download_url
            asset_name = asset.name
            asset_size = tonumber(asset.size) or 0
          end
        end
      end
    end

    S.update.latest_ver = raw_tag
    if M.compare_versions(raw_tag, C_CFG.VERSION) > 0 then
      if dl_url ~= '' then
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

local function fetch_binary(seq, url, redirects)
  SP.net_send(seq, {
    url = url,
    method = 'GET',
    timeout_ms = 45000,
    headers = {
      ['Accept'] = 'application/octet-stream',
      ['User-Agent'] = C_CFG.LRCLIB_UA,
    },
  }, function(resp)
    if not resp or not resp.ok then
      S.update.downloading = false
      local e = resp and resp.err or 'no answer'
      S.settings_msg = (e == 'no_network') and 'No Wi-Fi connection.' or ('Download failed: ' .. tostring(e))
      SP.finish_busy(nil, S.screen == 'settings')
      return
    end
    local st = tonumber(resp.status) or 0
    if st == 301 or st == 302 or st == 303 or st == 307 or st == 308 then
      local loc = header_val(resp.headers, 'location')
      if loc and loc ~= '' and (redirects or 0) < 4 then
        fetch_binary(seq, loc, (redirects or 0) + 1)
        return
      end
      S.update.downloading = false
      S.settings_msg = 'Download redirect failed.'
      SP.finish_busy(nil, S.screen == 'settings')
      return
    end
    if st ~= 200 or type(resp.body) ~= 'string' or #resp.body < 128 or resp.body:sub(1, 4) ~= 'XTAP' then
      S.update.downloading = false
      S.settings_msg = 'Invalid update file (HTTP ' .. tostring(st) .. ').'
      SP.finish_busy(nil, S.screen == 'settings')
      return
    end

    local fname = S.update.asset_name ~= '' and S.update.asset_name or C_CFG.UPDATE_ASSET_NAME
    local ok_wr, wr_res = false, nil
    if ctx.files and type(ctx.files.write) == 'function' then
      ok_wr, wr_res = pcall(function() return ctx.files:write(fname, resp.body) end)
    end
    S.update.downloading = false
    if not ok_wr or wr_res == false then
      S.settings_msg = 'Could not save ' .. fname .. ' to AppFiles.'
      SP.finish_busy(nil, S.screen == 'settings')
      return
    end
    S.update.saved_path = U.files_dir() .. '/' .. fname
    SP.finish_busy(nil, false)
    M.try_open_downloaded()
  end)
end

function M.download_update()
  if not S.update.available or S.update.download_url == '' then return end
  if (S.busy and not S.busy_silent) or S.update.downloading or S.update.checking then return end

  -- Free cached cover bitmaps before buffering the ~175 KB .xtapp in RAM
  U.release_cover()
  U.release_pl_thumbs(nil)
  pcall(function()
    if ctx.gc and ctx.gc.collect then ctx.gc:collect() end
  end)

  S.req_seq = S.req_seq + 1
  local seq = S.req_seq
  S.update.downloading = true
  S.update.saved_path = ''
  S.settings_msg = 'Downloading v' .. S.update.latest_ver .. '...'
  S.busy = true
  S.busy_silent = true
  U.keep_wifi(C_CFG.WIFI_KEEP_MS)
  U.refresh_ui()

  fetch_binary(seq, S.update.download_url, 0)
end

return M
