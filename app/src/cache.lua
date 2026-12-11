-- Bounded two-tier compressed JPEG cache: small in-RAM L1 for thumbnails + persistent L2 via ctx.storage.
local C_CFG = require('config')
local U = require('util')

local M = {}

local INDEX_FILE = 'img_cache_idx.json'
local mem = {}
local mem_bytes = 0
local disk_idx = nil
local disk_bytes = 0
local disk_ok = nil

local function is_valid_jpeg(bytes)
  if type(bytes) ~= 'string' or #bytes < 12 or #bytes > C_CFG.CACHE_SINGLE_MAX_BYTES then
    return false
  end
  local b1, b2 = bytes:byte(1, 2)
  return b1 == 0xFF and b2 == 0xD8
end

local function mem_remove(key)
  for i = 1, #mem do
    if mem[i].key == key then
      mem_bytes = math.max(0, mem_bytes - mem[i].size)
      table.remove(mem, i)
      return true
    end
  end
  return false
end

local function mem_get(key)
  for i = 1, #mem do
    if mem[i].key == key then
      local entry = mem[i]
      if i < #mem then
        table.remove(mem, i)
        mem[#mem + 1] = entry
      end
      return entry.data
    end
  end
  return nil
end

local function mem_put(key, bytes)
  if #bytes > C_CFG.CACHE_MEM_MAX_BYTES then return end
  mem_remove(key)
  mem[#mem + 1] = { key = key, data = bytes, size = #bytes }
  mem_bytes = mem_bytes + #bytes
  while (#mem > C_CFG.CACHE_MEM_MAX_ITEMS or mem_bytes > C_CFG.CACHE_MEM_MAX_BYTES) and #mem > 0 do
    local old = table.remove(mem, 1)
    mem_bytes = math.max(0, mem_bytes - old.size)
  end
end

local function load_disk_idx()
  if disk_idx ~= nil then return end
  disk_idx = {}
  disk_bytes = 0
  local d = U.json_decode(U.storage_read(INDEX_FILE))
  if type(d) ~= 'table' then return end
  for _k, entry in ipairs(d) do
    if type(entry) == 'table' and type(entry.k) == 'string' and entry.k ~= '' then
      local sz = math.max(0, math.floor(tonumber(entry.sz) or 0))
      disk_idx[#disk_idx + 1] = { k = entry.k, sz = sz }
      disk_bytes = disk_bytes + sz
    end
  end
end

local function save_disk_idx()
  if disk_idx == nil or disk_ok == false then return end
  local encoded = U.json_encode(disk_idx)
  if encoded then
    U.storage_write(INDEX_FILE, encoded)
  end
end

local function disk_remove_idx(key)
  if not disk_idx then return false end
  for i = 1, #disk_idx do
    if disk_idx[i].k == key then
      disk_bytes = math.max(0, disk_bytes - disk_idx[i].sz)
      table.remove(disk_idx, i)
      return true
    end
  end
  return false
end

local function disk_put(key, bytes)
  if disk_ok == false or not ctx.storage then return end
  if #bytes > C_CFG.CACHE_SINGLE_MAX_BYTES then return end
  load_disk_idx()

  U.storage_write(key, bytes)
  if disk_ok == nil then
    local chk = U.storage_read(key)
    if type(chk) == 'string' and #chk == #bytes and is_valid_jpeg(chk) then
      disk_ok = true
    else
      disk_ok = false
      pcall(function() ctx.storage:remove(key) end)
      return
    end
  end

  disk_remove_idx(key)
  disk_idx[#disk_idx + 1] = { k = key, sz = #bytes }
  disk_bytes = disk_bytes + #bytes
  while (#disk_idx > C_CFG.CACHE_DISK_MAX_ITEMS or disk_bytes > C_CFG.CACHE_DISK_MAX_BYTES) and #disk_idx > 1 do
    local old = table.remove(disk_idx, 1)
    disk_bytes = math.max(0, disk_bytes - old.sz)
    pcall(function() ctx.storage:remove(old.k) end)
  end
  save_disk_idx()
end

function M.make_key(orig_url, size_px, inv, cover_mode)
  local raw = tostring(orig_url or '') .. '|' .. tostring(size_px or '') .. '|' .. tostring(inv == true) .. '|' .. tostring(cover_mode or 'gray')
  return 'c_' .. U.hash_hex(raw) .. '.jpg'
end

function M.get(key, promote_mem)
  if type(key) ~= 'string' or key == '' then return nil end
  local m = mem_get(key)
  if m then return m end
  if disk_ok == false or not ctx.storage then return nil end

  load_disk_idx()
  local found_pos = nil
  for i = 1, #disk_idx do
    if disk_idx[i].k == key then
      found_pos = i
      break
    end
  end
  if not found_pos then return nil end

  local raw = U.storage_read(key)
  if not is_valid_jpeg(raw) then
    M.evict(key)
    return nil
  end
  if found_pos < #disk_idx then
    local entry = table.remove(disk_idx, found_pos)
    disk_idx[#disk_idx + 1] = entry
    save_disk_idx()
  end
  if promote_mem then
    mem_put(key, raw)
  end
  return raw
end

function M.put(key, bytes, is_thumb)
  if type(key) ~= 'string' or key == '' or not is_valid_jpeg(bytes) then
    return false
  end
  if is_thumb then
    mem_put(key, bytes)
  end
  disk_put(key, bytes)
  return true
end

function M.evict(key)
  if type(key) ~= 'string' or key == '' then return end
  mem_remove(key)
  load_disk_idx()
  if disk_remove_idx(key) then
    save_disk_idx()
  end
  pcall(function()
    if ctx.storage then ctx.storage:remove(key) end
  end)
end

function M.clear_mem()
  mem = {}
  mem_bytes = 0
end

function M.clear_all()
  M.clear_mem()
  if ctx.storage then
    load_disk_idx()
    for _i, entry in ipairs(disk_idx) do
      pcall(function() ctx.storage:remove(entry.k) end)
    end
    pcall(function() ctx.storage:remove(INDEX_FILE) end)
  end
  disk_idx = {}
  disk_bytes = 0
end

return M
