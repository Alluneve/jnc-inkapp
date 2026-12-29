local State = require("modules.state")
local Text = State.modules.Text

------------------------------------------------------------------ small helpers

function Text.short(s, n)
  s = tostring(s or ''):gsub('%s+', ' ')
  if #s > n then return s:sub(1, math.max(1, n - 1)) .. '~' end
  return s
end

function Text.url_encode(s)
  return (tostring(s):gsub('[^A-Za-z0-9%-%._~]', function(c)
    return string.format('%%%02X', c:byte())
  end))
end

function Text.font(name)
  local F = ctx.fonts
  return F and F[name] or nil
end

local measure_cache, measure_cache_n = {}, 0
Text.clear_measure_cache = function()
  measure_cache, measure_cache_n = {}, 0
end
function Text.measure(name, s)
  -- capped: fit() measures every substring it tries, and an
  -- unbounded cache of title/description strings was a memory sink
  if #s > 90 then
    local f = Text.font(name)
    local ok, m = false, nil
    if f then ok, m = pcall(function() return f:measure(s) end) end
    return (ok and type(m) == 'number') and m
      or (#s * (name == 'small' and 9 or 11))
  end
  local key = name .. '\1' .. s
  local w = measure_cache[key]
  if w then return w end
  local f = Text.font(name)
  local ok, m = false, nil
  if f then ok, m = pcall(function() return f:measure(s) end) end
  w = (ok and type(m) == 'number') and m or (#s * (name == 'small' and 9 or 11))
  if measure_cache_n >= 400 then Text.clear_measure_cache() end
  measure_cache[key] = w
  measure_cache_n = measure_cache_n + 1
  return w
end

-- drop the last character (a whole UTF-8 sequence)
function Text.drop_last(s)
  return (s:gsub('[%z\1-\127\192-\255][\128-\191]*$', ''))
end

-- s cut to fit maxw pixels in font `name`, whole UTF-8 characters, "~" where
-- cut. Character-count truncation is not enough: 40 medium-font characters
-- are wider than the 480px screen, which clipped long titles on-device.
function Text.fit(s, name, maxw)
  s = tostring(s or ''):gsub('%s+', ' ')
  if Text.measure(name, s) <= maxw then return s end
  while s ~= '' and Text.measure(name, s .. '~') > maxw do s = Text.drop_last(s) end
  return s .. '~'
end

function Text.line_height(name)
  local f = Text.font(name)
  local ok, lh = false, nil
  if f then ok, lh = pcall(function() return f.line_height end) end
  if ok and tonumber(lh) then return tonumber(lh) end
  return name == 'large' and 38 or name == 'small' and 22 or 28
end

-- wrap a paragraph into lines of at most width px; appends strings to out
function Text.wrap_into(out, para, name, width)
  local line = ''
  for word in para:gmatch('%S+') do
    if Text.measure(name, word) > width then
      if line ~= '' then out[#out + 1] = line; line = '' end
      local piece = ''
      for ch in word:gmatch('[%z\1-\127\194-\244][\128-\191]*') do
        if piece ~= '' and Text.measure(name, piece .. ch) > width then
          out[#out + 1] = piece; piece = ch
        else
          piece = piece .. ch
        end
      end
      line = piece
    elseif line == '' then
      line = word
    elseif Text.measure(name, line .. ' ' .. word) <= width then
      line = line .. ' ' .. word
    else
      out[#out + 1] = line; line = word
    end
  end
  if line ~= '' then out[#out + 1] = line end
end

return Text
