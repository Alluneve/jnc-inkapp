local State = require("modules.state")
local C = State.modules.config.C
local ApiClient = State.modules.ApiClient
local Config = State.modules.config
local Downloader = State.modules.Downloader
local Input = State.modules.Input
local Text = State.modules.Text

------------------------------------------------------------------ network

ApiClient.pending = nil

function ApiClient.body_snippet(body)
  if type(body) ~= 'string' then return '' end
  local s = body:gsub('<[^>]*>', ' '):gsub('%s+', ' ')
  return Text.short(s, 90)
end

-- opts: {url, method, body, auth(bool), on_supersede(fn),
-- background(bool)}; on_done(resp_table) or
-- on_done(nil, err_text, status).
-- A new FOREGROUND request SUPERSEDES any in-flight one: the old
-- firmware job is cancelled (ctx.net:request returns a job with
-- cancel) and its late reply, if one still arrives, is ignored
-- by job identity. on_supersede lets the old caller clean up its
-- loading flags so the work can resume cleanly when the user
-- comes back. The one exception is an EPUB download: taps are
-- blocked while it runs (see tap), so nothing ever supersedes
-- its requests.
-- BACKGROUND requests (availability counting, description
-- prefetches) yield instead: they never start while a
-- foreground request is pending (their on_supersede runs so
-- they can resume later), and any foreground request supersedes
-- them -- counting must never collide with navigation.
-- Cancelling is asynchronous in the firmware: a request issued
-- right after a cancel can be refused outright as "busy"
-- (on-device: "Parts failed: could not ask: busy" after opening
-- a volume while counts were running). That refusal is retried
-- after a short delay instead of surfacing as an error; the
-- busy/loading popup stays up meanwhile. No user-facing error
-- ever says "busy".
function ApiClient.request(opts, label, on_done)
  if opts.background and ApiClient.pending and not ApiClient.pending.background then
    if opts.on_supersede then pcall(opts.on_supersede) end
    return
  end
  if ApiClient.pending then
    local old = ApiClient.pending
    ApiClient.pending, State.busy = nil, nil
    if old.handle then
      pcall(function() old.handle:cancel() end)
    end
    if old.on_supersede then pcall(old.on_supersede) end
  end
  pcall(function() ctx.net:keep_wifi(5 * 60 * 1000) end)
  local headers = { ['Accept'] = 'application/json', ['User-Agent'] = Config.UA }
  if opts.auth and State.token then headers['Authorization'] = 'Bearer ' .. State.token end
  local ropts = { url = opts.url, method = opts.method or 'GET', headers = headers,
                  timeout_ms = opts.timeout or 45000 }
  if opts.body then
    headers['Content-Type'] = 'application/json'
    headers['Content-Length'] = tostring(#opts.body)
    ropts.body = opts.body
  end
  State.busy = label
  local job = { on_supersede = opts.on_supersede,
    background = opts.background or nil, tries = 0 }
  ApiClient.pending = job
  Input.refresh()
  local attempt
  local function fail(msg)
    if ApiClient.pending == job then ApiClient.pending, State.busy = nil, nil end
    local okd, e = pcall(on_done, nil, msg)
    if not okd then
      if Downloader.reset_flags then Downloader.reset_flags() end
      State.status = 'Error: ' .. Text.short(e, 60)
    end
    Input.refresh()
  end
  local function retry_or_fail(msg)
    -- refused as busy: the cancelled predecessor is still
    -- winding down in the firmware. Wait a beat and ask again;
    -- superseded meanwhile (pending ~= job) means just stop.
    job.tries = job.tries + 1
    if job.tries <= C.BUSY_RETRIES and ctx.after then
      local ok = pcall(function()
        ctx:after(C.BUSY_RETRY_MS, function()
          if ApiClient.pending == job then attempt() end
        end)
      end)
      if ok then return end
    end
    fail(msg)
  end
  attempt = function()
    local ok, handle, herr = pcall(function()
      return ctx.net:request(ropts, function(c, resp)
        if ApiClient.pending ~= job then return end
        if type(resp) == 'table' and resp.error
            and tostring(resp.error):lower():find('busy', 1, true)
            and (type(resp.body) ~= 'string' or resp.body == '') then
          retry_or_fail('network was occupied; tap again')
          return
        end
        ApiClient.pending, State.busy = nil, nil
        local okh, e = pcall(function()
          if type(resp) ~= 'table' then on_done(nil, 'no answer from network'); return end
          local code = tonumber(resp.status) or tonumber(resp.code)
          local body = type(resp.body) == 'string' and resp.body or ''
          if resp.error and body == '' then on_done(nil, tostring(resp.error), code); return end
          if code and code >= 400 then
            local msg
            if (code == 401 or code == 403) and opts.auth then
              msg = 'HTTP ' .. code .. ': login expired or rejected. Log in again (Settings).'
            elseif code == 503 and body:lower():find('cloudflare', 1, true) then
              msg = 'HTTP 503: Cloudflare blocked the request. Try again on home Wi-Fi.'
            else
              msg = 'HTTP ' .. code .. ': ' .. ApiClient.body_snippet(body)
            end
            on_done(nil, msg, code)
            return
          end
          on_done({ status = code, body = body, bytes = tonumber(resp.bytes),
            rerr = resp.error or resp.err })
        end)
        if not okh then
          -- a handler that dies (e.g. out of memory parsing) must
          -- not leave loading/download flags stuck: reset them all
          -- so navigation always works again
          if Downloader.reset_flags then Downloader.reset_flags() end
          State.status = 'Error: ' .. Text.short(e, 60)
          State.gc()
        end
        Input.refresh()
      end)
    end)
    if ok and handle then job.handle = handle; return end
    if not ok or (not handle and herr) then
      -- firmware refused the request outright: the callback will
      -- never fire. "busy" (a just-cancelled job still winding
      -- down) retries; anything else fails now, not hangs.
      local why = tostring(ok and herr or handle)
      if why:lower():find('busy', 1, true) then
        retry_or_fail('network was occupied; tap again')
      else
        fail('could not ask: ' .. Text.short(why, 60))
      end
    end
  end
  attempt()
end

-- Abandon any in-flight request without starting a new one (tab
-- switch to Settings, Back out of a loading screen, log out).
ApiClient.cancel_pending = function()
  if not ApiClient.pending then return end
  local old = ApiClient.pending
  ApiClient.pending, State.busy = nil, nil
  if old.handle then pcall(function() old.handle:cancel() end) end
  if old.on_supersede then pcall(old.on_supersede) end
end

-- Salvage complete event objects from a truncated {"events":[...]} body.
-- The firmware caps a response at ~128 KB; a long events list arrives cut
-- off mid-object and plain JSON decoding fails, even though most events
-- are intact. Scan the array respecting strings/escapes, brace-match each
-- top-level object, and decode the ones that are whole.
function ApiClient.salvage_events(body)
  if type(body) ~= 'string' then return nil end
  local arr = body:find('"events"', 1, true)
  if not arr then return nil end
  local i = body:find('[', arr, true)
  if not i then return nil end
  i = i + 1
  local events = {}
  while i <= #body do
    local c = body:sub(i, i)
    if c == ']' then break
    elseif c == '{' then
      local depth, in_str, esc, j = 0, false, false, i
      while j <= #body do
        local ch = body:sub(j, j)
        if in_str then
          if esc then esc = false
          elseif ch == '\\' then esc = true
          elseif ch == '"' then in_str = false end
        elseif ch == '"' then in_str = true
        elseif ch == '{' then depth = depth + 1
        elseif ch == '}' then
          depth = depth - 1
          if depth == 0 then break end
        end
        j = j + 1
      end
      if depth ~= 0 then break end  -- truncated tail object: stop here
      local okj, ev = pcall(function()
        return ctx.json:decode(body:sub(i, j)) end)
      if okj and type(ev) == 'table' then events[#events + 1] = ev end
      i = j + 1
    else
      i = i + 1
    end
  end
  if #events == 0 then return nil end
  return { events = events, salvaged = true }
end

-- GET JSON from the API; on_done(data_table) or on_done(nil, err, status).
-- opts.salvage_events: fall back to salvage_events() on a decode failure.
-- Decode a JSON reply body. An empty body, a bare [] / {} or null
-- is a valid EMPTY result (a search with no matches can come back
-- exactly like that), never an "unexpected reply" error. Only a
-- body that is present but unparseable is an error.
function ApiClient.decode_reply(body)
  local trimmed = type(body) == 'string'
    and body:gsub('^%s+', ''):gsub('%s+$', '') or ''
  if trimmed == '' or trimmed == 'null' then return {} end
  local okj, data = pcall(function() return ctx.json:decode(body) end)
  if okj and type(data) == 'table' then return data end
  if okj and data == nil then return {} end  -- decoded null
  return nil
end

function ApiClient.api_get(path, label, on_done, opts)
  local sep = path:find('?', 1, true) and '&' or '?'
  ApiClient.request({ url = Config.API .. path .. sep .. 'format=json', auth = true,
    background = opts and opts.background,
    on_supersede = opts and opts.on_supersede }, label,
    function(resp, err, code)
    if not resp then on_done(nil, err, code); return end
    local data = ApiClient.decode_reply(resp.body)
    if not data then
      if opts and opts.salvage_events then
        data = ApiClient.salvage_events(resp.body)
        if data then on_done(data); return end
      end
      on_done(nil, 'unexpected reply (HTTP ' .. tostring(resp.status) .. ')')
      return
    end
    on_done(data)
  end)
end

function ApiClient.api_post(path, body_table, label, on_done, opts)
  local okj, body = pcall(function() return ctx.json:encode(body_table) end)
  if not okj or type(body) ~= 'string' then on_done(nil, 'could not encode request'); return end
  local sep = path:find('?', 1, true) and '&' or '?'
  ApiClient.request({ url = Config.API .. path .. sep .. 'format=json', method = 'POST',
      body = body, auth = true,
      background = opts and opts.background,
      on_supersede = opts and opts.on_supersede },
    label, function(resp, err, code)
      if not resp then on_done(nil, err, code); return end
      local data = ApiClient.decode_reply(resp.body)
      if not data then
        on_done(nil, 'unexpected reply (HTTP ' .. tostring(resp.status) .. ')')
        return
      end
      on_done(data)
    end)
end

return ApiClient
