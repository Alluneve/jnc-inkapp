-- Module implementations are loaded before firmware lifecycle callbacks.
local State = require("modules.state")
local Storage = require("modules.storage")
local Text = require("modules.utils.text")
local Recent = require("modules.catalog.recent")
local Components = require("modules.ui.components")
local Input = require("modules.ui.input")
require("modules.api.client")
require("modules.api.parser")
require("modules.authentication")
require("modules.catalog.browse")
require("modules.catalog.follows")
require("modules.catalog.search")
require("modules.catalog.series")
require("modules.catalog.volume")
require("modules.epub.builder")
require("modules.epub.downloader")
require("modules.epub.xhtml")
require("modules.epub.zip")
require("modules.navigation")
require("modules.reader.preview")
require("modules.screens.browse")
require("modules.screens.home")
require("modules.screens.login")
require("modules.screens.preview")
require("modules.screens.search")
require("modules.screens.series")
require("modules.screens.settings")
require("modules.screens.volume")
require("modules.ui.layout")
require("modules.utils.datetime")

function on_draw(c, gg)
  return Components.on_draw(c, gg)
end

function on_input(c, ev)
  return Input.on_input(c, ev)
end

function on_load(c)
  local ok, e = pcall(function()
    Storage.load_config()
    Storage.load_download_history()
    if State.token then
      State.screen = 'home'
      Recent.load_home()
    else
      State.screen = 'login'
    end
  end)
  if not ok then State.status = 'Error: ' .. Text.short(e, 60) end
end

function on_leave()
  pcall(function() ctx.net:keep_wifi(1) end)
end
