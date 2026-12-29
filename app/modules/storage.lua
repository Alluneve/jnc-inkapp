local State = require("modules.state")
local C = State.modules.config.C
local UI = State.UI
local Storage = State.modules.Storage
local DateTime = State.modules.DateTime

------------------------------------------------------------------ storage

function Storage.store_read(name)
  local ok, s = pcall(function() return ctx.storage:read(name) end)
  if ok and type(s) == 'string' and s ~= '' then return s end
  return nil
end

function Storage.store_write(name, s)
  local ok, result, err = pcall(function() return ctx.storage:write(name, s) end)
  return ok and result ~= false and (result ~= nil or err == nil)
end

function Storage.store_remove(name)
  pcall(function() ctx.storage:remove(name) end)
end

Storage.valid_folder = function(name)
  for _, f in ipairs(C.FOLDERS) do
    if f == name then return true end
  end
  return false
end

function Storage.save_config()
  -- token, display name, chosen folder; never the password
  Storage.store_write('config.txt', 'token=' .. (State.token or '') .. '\nusername='
    .. (State.username or '') .. '\nfolder=' .. (UI.folder or 'Downloads')
    .. '\nbrowse_sort=' .. (UI.browse_sort or 'AZ') .. '\n')
end

function Storage.load_config()
  local raw = Storage.store_read('config.txt')
  if not raw then return end
  for line in raw:gmatch('[^\n]+') do
    local k, v = line:match('^([^=]+)=(.*)$')
    if k == 'token' and v ~= '' then State.token = v
    elseif k == 'username' and v ~= '' then State.username = v
    elseif k == 'folder' and Storage.valid_folder(v) then UI.folder = v
    elseif k == 'browse_sort' and (v == 'AZ' or v == 'NEWEST') then
      UI.browse_sort = v
    end  -- a stale folder=Books line is ignored (unwritable)
  end
end

-- Local download history (volume id + included part ids + date), kept in
-- app storage across restarts AND logouts: it is device history, not
-- account state. One line per volume: volume_id \t series_id \t date
-- \t part_id,part_id,...
Storage.load_download_history = function()
  UI.downloads, UI.downloaded_parts = {}, {}
  UI.downloads_loaded = true
  local raw = Storage.store_read('downloads.txt')
  if not raw then return end
  for line in raw:gmatch('[^\n]+') do
    local vid, sid, date, parts =
      line:match('^([^\t]+)\t([^\t]*)\t([^\t]*)\t(.*)$')
    if vid then
      local entry = { series_id = sid, date = date, parts = {} }
      for pid in (parts or ''):gmatch('[^,]+') do
        entry.parts[pid] = true
        UI.downloaded_parts[pid] = true
      end
      UI.downloads[vid] = entry
    end
  end
end

Storage.ensure_download_history = function()
  if not UI.downloads_loaded then Storage.load_download_history() end
end

Storage.record_download = function(volume_id, series_id, part_ids)
  Storage.ensure_download_history()
  if not volume_id then return end
  local entry = UI.downloads[tostring(volume_id)]
    or { series_id = tostring(series_id or ''), parts = {} }
  entry.series_id = tostring(series_id or entry.series_id or '')
  entry.date = DateTime.iso_date(DateTime.now_sec())
  for _, pid in ipairs(part_ids or {}) do
    entry.parts[tostring(pid)] = true
    UI.downloaded_parts[tostring(pid)] = true
  end
  UI.downloads[tostring(volume_id)] = entry
  local lines = {}
  for vid, e in pairs(UI.downloads) do
    local pids = {}
    for pid in pairs(e.parts) do pids[#pids + 1] = pid end
    table.sort(pids)
    lines[#lines + 1] = vid .. '\t' .. (e.series_id or '') .. '\t'
      .. (e.date or '') .. '\t' .. table.concat(pids, ',')
  end
  table.sort(lines)
  Storage.store_write('downloads.txt', table.concat(lines, '\n') .. '\n')
end

Storage.volume_downloaded = function(vrow)
  Storage.ensure_download_history()
  if vrow.volume_id and UI.downloads[tostring(vrow.volume_id)] then
    return true
  end
  for _, r in ipairs(vrow.parts_rows or {}) do
    if UI.downloaded_parts[tostring(r.part_id)] then return true end
  end
  return false
end

Storage.part_downloaded = function(r)
  Storage.ensure_download_history()
  return r.part_id ~= nil and UI.downloaded_parts[tostring(r.part_id)] == true
end

return Storage
