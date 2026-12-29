local State = require("modules.state")
local C = State.modules.config.C
local UI = State.UI
local Authentication = State.modules.Authentication
local Config = State.modules.config
local SettingsScreen = State.modules.SettingsScreen
local Storage = State.modules.Storage
local Layout = State.modules.Layout
local Text = State.modules.Text

-- Settings body: the bookshelf line, the download-folder
-- radio choice, centered Log out above the navigation bar,
-- and an About footer under Log out / above the nav. One
-- layout function feeds both drawing and tap hit-testing.
function SettingsScreen.settings_layout()
  local width = State.W - 2 * Config.SIDE
  local lh = Text.line_height('small')
  local folder = Storage.valid_folder(UI.folder) and UI.folder
    or 'Downloads'
  local facts = {
    'Open downloaded books from the Xteink Bookshelf.',
  }
  local lines = {}
  local y = Layout.header_bottom() + 40
  local note_y = y
  for _, fact in ipairs(facts) do
    local wrapped = {}
    Text.wrap_into(wrapped, fact, 'small', width)
    for _, l in ipairs(wrapped) do
      lines[#lines + 1] = { text = l, x = Config.SIDE, y = y }
      y = y + lh + 8
    end
    y = y + 20
  end
  y = y + 28  -- clear space after the text, before the controls
  -- download-folder choice: radio rows (circle + label, filled
  -- dot on the selected one), Downloads / Documents / Public
  -- (Books confirmed unwritable on-device, never offered),
  -- persisted, default Downloads.
  lines[#lines + 1] = { text = 'Save EPUBs to:', x = Config.SIDE, y = y }
  y = y + lh + 20
  local folder_buttons = {}
  for _, name in ipairs(C.FOLDERS) do
    -- tighter still (v0.4.7); 42px rows keep a usable target
    folder_buttons[#folder_buttons + 1] = {
      name = name, selected = name == folder,
      x = Config.SIDE, y = y, w = width, h = 42,
      cx = Config.SIDE + 18, cy = y + 21, r = 12,
      label_x = Config.SIDE + 48,
    }
    y = y + 44
  end
  y = y - 2
  local logout = State.token and {
      x = math.floor((State.W - 220) / 2), y = y + 32, w = 220, h = 64 }
    or nil
  -- About footer, anchored above the nav bar
  local footer_texts = {
    'Version ' .. C.VERSION,
    'Developed by jpazer, Alluneve'
  }
  local footer = {}
  local fy = State.BTN_Y - 18 - #footer_texts * (lh + 6)
  for _, t in ipairs(footer_texts) do
    local line = { text = t, x = Config.SIDE, y = fy, footer = true }
    footer[#footer + 1] = line
    lines[#lines + 1] = line
    fy = fy + lh + 6
  end
  return {
    note_y = note_y,
    lines = lines,
    footer = footer,
    logout = logout,
    folder = folder,
    folder_buttons = folder_buttons,
  }
end

function SettingsScreen.draw(gg)
  local L = SettingsScreen.settings_layout()
  for _, l in ipairs(L.lines) do
    gg:text(l.x, l.y, l.text, { font = Text.font('small') })
  end
  for _, b in ipairs(L.folder_buttons) do
    -- radio: circle outline, filled dot when selected, label
    gg:circle(b.cx, b.cy, b.r,
      { line_width = b.selected and C.HEAD_LW or C.RULE_LW })
    if b.selected then
      gg:circle(b.cx, b.cy, 5, { fill = true })
    end
    gg:text(b.label_x,
      b.cy - math.floor(Text.line_height('medium') / 2),
      b.name, { font = Text.font('medium') })
  end
  if L.logout then
    local b = L.logout
    gg:rect(b.x, b.y, b.w, b.h, { line_width = C.RULE_LW })
    local tw = Text.measure('medium', 'Log out')
    gg:text(b.x + math.floor((b.w - tw) / 2),
      b.y + math.floor((b.h - Text.line_height('medium')) / 2), 'Log out',
      { font = Text.font('medium') })
  end
end

function SettingsScreen.tap(x, y)
  local L = SettingsScreen.settings_layout()
  for _, fb in ipairs(L.folder_buttons) do
    if x >= fb.x and x < fb.x + fb.w
        and y >= fb.y and y < fb.y + fb.h then
      UI.folder = fb.name
      Storage.save_config()  -- persisted across restarts
      State.status = nil
      return
    end
  end
  local b = L.logout
  if b and x >= b.x and x < b.x + b.w and y >= b.y and y < b.y + b.h then
    State.status = nil
    Authentication.log_out()
    return
  end
end

return SettingsScreen
