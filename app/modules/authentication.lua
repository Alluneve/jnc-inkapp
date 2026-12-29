local State = require("modules.state")
local UI = State.UI
local ApiClient = State.modules.ApiClient
local ApiParser = State.modules.ApiParser
local Authentication = State.modules.Authentication
local Browse = State.modules.Browse
local Recent = State.modules.Recent
local Config = State.modules.config
local Downloader = State.modules.Downloader
local Navigation = State.modules.Navigation
local Storage = State.modules.Storage

------------------------------------------------------------------ login

function Authentication.do_login(login, password)
  local gen = Navigation.bump_gen()
  local body
  local okj, enc = pcall(function()
    return ctx.json:encode({ login = login, password = password, slim = true })
  end)
  if okj and type(enc) == 'string' then
    body = enc
  else
    local function esc(s)
      return '"' .. tostring(s):gsub('[\\"]', '\\%0'):gsub('\n', '\\n') .. '"'
    end
    body = '{"login":' .. esc(login) .. ',"password":' .. esc(password) .. ',"slim":true}'
  end
  ApiClient.request({ url = Config.API .. '/auth/login?format=json', method = 'POST', body = body },
    'Logging in...', function(resp, err, code)
      if not Navigation.gen_current(gen) then return end
      if not resp then
        State.status = 'Login failed: ' .. tostring(err)
        State.screen = 'login'
        return
      end
      local okd, data = pcall(function() return ctx.json:decode(resp.body) end)
      local tok = nil
      if okd and type(data) == 'table' then
        tok = ApiParser.field(data, { 'id', 'token', 'accessToken', 'access_token' })
        if not tok and type(data.user) == 'table' then
          tok = ApiParser.field(data.user, { 'id', 'token', 'accessToken' })
        end
        local un = ApiParser.field(data, { 'username' })
          or (type(data.user) == 'table' and ApiParser.field(data.user, { 'username', 'email' }))
        if un then State.username = tostring(un) end
      end
      if not tok then
        State.status = 'Login: no token in reply: ' .. ApiClient.body_snippet(resp.body)
        State.screen = 'login'
        return
      end
      State.token = tostring(tok)
      Storage.save_config()
      State.status = 'Logged in.'
      State.screen = 'home'
      ApiClient.api_get('/me', 'Checking account...', function(me)
        if not Navigation.gen_current(gen) then return end
        if me then
          local un = ApiParser.field(me, { 'username', 'email' })
          if un then State.username = tostring(un); Storage.save_config() end
          local level = ApiParser.field(me, { 'level' })
          if level and tostring(level):upper() == 'USER' then
            State.status = 'Logged in, but this account shows no subscription (level USER): prepubs may not open.'
          end
        end
        Recent.load_home()
      end)
    end)
end

function Authentication.log_out()
  Navigation.bump_gen()
  ApiClient.cancel_pending()
  State.token, State.username = nil, nil
  Storage.save_config()
  State.home_items, State.search_items, State.series_rows = {}, {}, {}
  State.preview_pages, State.desc_pages = {}, {}
  State.series_desc, State.series_creator, State.series_slug_current = nil, nil, nil
  State.current_vol, State.menu_part, State.menu_vol = nil, nil, nil
  Browse.free_browse()
  if Downloader.reset_flags then Downloader.reset_flags() end
  State.followed_keys, State.followed_state = {}, 'unknown'
  UI.loading, UI.search_term, UI.recent_offset = nil, nil, nil
  UI.show_password = nil
  UI.series_desc_tried, UI.series_desc_loading = nil, nil
  UI.avail_cache, UI.avail_counting, UI.desc_prefetching = {}, nil, nil
  UI.follows_cache_epoch = nil
  -- account caches go with the account (titles, stars, counts
  -- can all differ per user); download history stays: it is
  -- device history, kept across logout
  Storage.store_remove('follows-cache.txt')
  Storage.store_remove('recent-cache.txt')
  Storage.store_remove('avail-cache.txt')
  State.screen = 'login'
  State.status = 'Logged out.'
end

return Authentication
