--!nonstrict
-- Bar widget: shows the battery of the first connected controller and opens
-- the control panel on click.

local ps4 = require("./lib/ps4.luau")

local hideWhenDisconnected = noctalia.getConfig("hide_when_disconnected") ~= false
local controllers = {}

local function statusText(status)
  if status == "Charging" then
    return noctalia.tr("status.charging")
  elseif status == "Full" then
    return noctalia.tr("status.full")
  elseif status == "Discharging" then
    return noctalia.tr("status.discharging")
  elseif status == "Not charging" then
    return noctalia.tr("status.not_charging")
  end
  return status or noctalia.tr("status.unknown")
end

local function render()
  if #controllers == 0 then
    if hideWhenDisconnected then
      barWidget.setVisible(false)
    else
      barWidget.setVisible(true)
      barWidget.setGlyph("device-gamepad-2")
      barWidget.setText("—")
      barWidget.setColor("on_surface")
      barWidget.setTooltip(noctalia.tr("widget.disconnected"))
    end
    return
  end

  local controller = controllers[1]
  barWidget.setVisible(true)
  barWidget.setGlyph("device-gamepad-2")
  barWidget.setText(
    controller.capacity ~= nil
      and (tostring(math.floor(controller.capacity)) .. "%")
      or "—"
  )
  if controller.capacity ~= nil and controller.capacity <= 15 then
    barWidget.setColor("error")
  else
    barWidget.setColor("on_surface")
  end

  local rows = {}
  for _, item in ipairs(controllers) do
    local value = "—"
    if item.capacity ~= nil then
      value = tostring(math.floor(item.capacity)) .. "% · " .. statusText(item.status)
    else
      value = statusText(item.status)
    end
    rows[#rows + 1] = { key = item.name, value = value }
  end
  rows[#rows + 1] = { key = "", value = noctalia.tr("widget.click_hint") }
  barWidget.setTooltip(rows)
end

function update()
  noctalia.setUpdateInterval(5000)
  controllers = ps4.scanControllers()
  render()
end

function onClick()
  noctalia.togglePanel("enkiros/ps4-controller:control")
end

update()
