--!nonstrict
-- Control-center shortcut: a compact controller tile that opens the plugin
-- panel. The label tracks the connected controller's battery.

local ps4 = require("./lib/ps4.luau")

local function render()
  local controllers = ps4.scanControllers()
  local controller = controllers[1]

  shortcut.setIcon("device-gamepad-2")
  shortcut.setActive(#controllers > 0)
  shortcut.setEnabled(true)

  if controller ~= nil and controller.capacity ~= nil then
    shortcut.setLabel("PS4 " .. tostring(math.floor(controller.capacity)) .. "%")
  elseif controller ~= nil then
    shortcut.setLabel("PS4")
  else
    shortcut.setLabel("PS4 —")
  end
end

function update()
  noctalia.setUpdateInterval(5000)
  render()
end

function onClick()
  noctalia.togglePanel("enkiros/ps4-controller:control")
end

render()
