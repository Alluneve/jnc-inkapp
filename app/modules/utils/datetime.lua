local State = require("modules.state")
local DateTime = State.modules.DateTime

function DateTime.now_sec()
  local ok, t = pcall(function() return ctx.clock:now() end)
  if ok and type(t) == 'table' and tonumber(t.epoch_sec) then
    return math.floor(tonumber(t.epoch_sec))
  end
  return 0
end

-- epoch seconds -> ISO date (UTC), civil-from-days algorithm, no os.date
function DateTime.iso_date(epoch)
  local days = math.floor(epoch / 86400)
  local z = days + 719468
  local era = math.floor(z / 146097)
  local doe = z - era * 146097
  local yoe = math.floor((doe - math.floor(doe / 1460) + math.floor(doe / 36524)
    - math.floor(doe / 146096)) / 365)
  local y = yoe + era * 400
  local doy = doe - (365 * yoe + math.floor(yoe / 4) - math.floor(yoe / 100))
  local mp = math.floor((5 * doy + 2) / 153)
  local d = doy - math.floor((153 * mp + 2) / 5) + 1
  local m = mp + (mp < 10 and 3 or -9)
  if m <= 2 then y = y + 1 end
  return string.format('%04d-%02d-%02d', y, m, d)
end

function DateTime.parse_time(s)
  if type(s) == 'number' then return s end
  if type(s) ~= 'string' then return nil end
  local y, mo, d, h, mi, sec = s:match('^(%d+)-(%d+)-(%d+)[T ](%d+):(%d+):(%d+)')
  if not y then
    y, mo, d = s:match('^(%d+)-(%d+)-(%d+)')
    h, mi, sec = 0, 0, 0
  end
  if not y then return nil end
  y, mo, d = tonumber(y), tonumber(mo), tonumber(d)
  -- days from civil (Howard Hinnant's algorithm)
  local yy = mo <= 2 and y - 1 or y
  local era = math.floor(yy / 400)
  local yoe = yy - era * 400
  local mp = mo > 2 and mo - 3 or mo + 9
  local doy = math.floor((153 * mp + 2) / 5) + d - 1
  local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
  local days = era * 146097 + doe - 719468
  return days * 86400 + (tonumber(h) or 0) * 3600 + (tonumber(mi) or 0) * 60 + (tonumber(sec) or 0)
end

function DateTime.date_label(s)
  local t = DateTime.parse_time(s)
  if not t then return '' end
  local today = DateTime.iso_date(DateTime.now_sec())
  local d = DateTime.iso_date(t)
  if d == today then return 'today' end
  if d == DateTime.iso_date(DateTime.now_sec() + 86400) then return 'tomorrow' end
  if d == DateTime.iso_date(DateTime.now_sec() - 86400) then return 'yesterday' end
  return d:sub(6)  -- MM-DD
end

return DateTime
