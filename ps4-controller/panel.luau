--!nonstrict
-- Control panel: battery readout for every connected controller plus lightbar
-- color/intensity controls. Light changes are written to the kernel LED class
-- immediately and persisted as JSON in the plugin data directory.

local ps4 = require("./lib/ps4.luau")

local controllers = {}
local light = ps4.loadLight()
local lastError = nil
local setupPending = false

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

local function signature(list)
  local parts = {}
  for _, controller in ipairs(list) do
    parts[#parts + 1] = table.concat({
      controller.id,
      tostring(controller.capacity),
      controller.status,
      tostring(controller.led),
    }, ":")
  end
  return table.concat(parts, "|")
end

local lastSignature = ""

local function applyAll()
  local failure = nil
  for _, controller in ipairs(controllers) do
    if controller.led ~= nil then
      local ok, err = ps4.applyLight(
        controller,
        light.color,
        light.intensity,
        light.enabled
      )
      if not ok then
        failure = tostring(err)
      end
    end
  end
  lastError = failure
end

local function probePermissions()
  lastError = nil
  for _, controller in ipairs(controllers) do
    if controller.led ~= nil then
      local ok, err = ps4.canWriteLight(controller)
      if not ok then
        lastError = tostring(err)
        return
      end
    end
  end
end

local function batteryCard(controller)
  local color = ps4.batteryColor(controller.capacity)
  local items = {
    ui.row({ align = "center", gap = 8 }, {
      ui.glyph({
        name = controller.status == "Charging"
            and "battery-charging"
          or ps4.batteryGlyph(controller.capacity),
        size = 18,
        color = color,
      }),
      ui.label({ text = controller.name, fontWeight = "medium", flexGrow = 1 }),
      ui.label({
        text = controller.capacity ~= nil
            and (tostring(math.floor(controller.capacity)) .. "%")
          or "—",
        color = color,
        fontWeight = "bold",
      }),
    }),
    ui.progress({
      progress = (controller.capacity or 0) / 100,
      fill = color,
      height = 6,
      radius = 3,
    }),
    ui.row({ align = "center", gap = 8 }, {
      ui.label({
        text = statusText(controller.status),
        color = "on_surface_variant",
        fontSize = 12,
        flexGrow = 1,
      }),
      ui.label({
        text = controller.mac,
        color = "on_surface_variant",
        fontSize = 11,
      }),
    }),
  }

  if controller.led == nil then
    table.insert(items, 3, ui.label({
      text = noctalia.tr("panel.no_lightbar"),
      color = "on_surface_variant",
      fontSize = 11,
    }))
  end

  return ui.column({
    gap = 6,
    fill = "surface_container/0.5",
    radius = 10,
    paddingH = 12,
    paddingV = 10,
  }, items)
end

local function lightSection()
  local children = {
    ui.row({ align = "center", gap = 8 }, {
      ui.glyph({ name = "bulb", size = 18, color = "primary" }),
      ui.label({ text = noctalia.tr("panel.lightbar"), fontWeight = "bold", flexGrow = 1 }),
      ui.label({
        text = light.enabled and noctalia.tr("panel.on") or noctalia.tr("panel.off"),
        color = "on_surface_variant",
        fontSize = 12,
      }),
      ui.toggle({ checked = light.enabled, onChange = "onEnabledChanged" }),
    }),
    ui.colorPicker({
      value = light.color,
      inputs = "hex",
      swatches = {
        "#FF3B30",
        "#FF9500",
        "#FFCC00",
        "#34C759",
        "#00C7BE",
        "#007AFF",
        "#5856D6",
        "#AF52DE",
        "#FF2D55",
        "#FFFFFF",
      },
      onChange = "onColorChanged",
      onChangeEnd = "onColorCommitted",
    }),
    ui.column({ gap = 4 }, {
      ui.row({ justify = "space_between" }, {
        ui.label({ text = noctalia.tr("panel.intensity") }),
        ui.label({
          text = tostring(math.floor(light.intensity)) .. "%",
          color = "primary",
          fontWeight = "medium",
        }),
      }),
      ui.slider({
        min = 0,
        max = 100,
        step = 1,
        value = light.intensity,
        onChange = "onIntensityChanged",
        onDragEnd = "onIntensityCommitted",
      }),
    }),
  }

  if lastError ~= nil then
    table.insert(children, 2, ui.column({
      gap = 8,
      fill = "error_container/0.35",
      radius = 10,
      padding = 12,
    }, {
      ui.row({ align = "start", gap = 8 }, {
        ui.glyph({ name = "alert-triangle", size = 16, color = "error" }),
        ui.label({
          text = noctalia.tr("panel.permission"),
          color = "on_surface",
          fontSize = 12,
          maxLines = 4,
          flexGrow = 1,
        }),
      }),
      ui.row({ gap = 8 }, {
        ui.button({
          text = setupPending
              and noctalia.tr("panel.setting_up")
            or noctalia.tr("panel.setup"),
          variant = "primary",
          enabled = not setupPending,
          onClick = "onSetupPermissions",
        }),
        ui.button({
          text = noctalia.tr("panel.retry"),
          variant = "secondary",
          onClick = "onRetry",
        }),
      }),
    }))
  end

  return ui.column({ gap = 10 }, children)
end

local function render()
  local body = {}

  if #controllers == 0 then
    body[#body + 1] = ui.column({
      gap = 6,
      align = "center",
      fill = "surface_container/0.5",
      radius = 10,
      padding = 16,
    }, {
      ui.glyph({ name = "device-gamepad-2", size = 28, color = "on_surface_variant" }),
      ui.label({ text = noctalia.tr("panel.no_controller"), fontWeight = "medium" }),
      ui.label({
        text = noctalia.tr("panel.no_controller_hint"),
        color = "on_surface_variant",
        fontSize = 12,
        textAlign = "center",
        maxLines = 3,
      }),
    })
  else
    for _, controller in ipairs(controllers) do
      body[#body + 1] = batteryCard(controller)
    end
  end

  body[#body + 1] = ui.separator({})
  body[#body + 1] = lightSection()

  panel.render(ui.column({ flexGrow = 1, gap = 14 }, {
    ui.row({ align = "center", gap = 8 }, {
      ui.glyph({ name = "device-gamepad-2", size = 20, color = "primary" }),
      ui.label({
        text = noctalia.tr("panel.title"),
        fontSize = 16,
        fontWeight = "bold",
        flexGrow = 1,
      }),
      ui.button({
        glyph = "refresh",
        variant = "ghost",
        tooltip = noctalia.tr("panel.refresh"),
        onClick = "onRefresh",
      }),
      ui.button({
        glyph = "close",
        variant = "ghost",
        tooltip = noctalia.tr("panel.close"),
        onClick = "onCloseClicked",
      }),
    }),
    ui.scroll({ flexGrow = 1, gap = 14 }, body),
  }))
end

function onOpen(_context)
  controllers = ps4.scanControllers()
  lastSignature = signature(controllers)
  light = ps4.loadLight()
  probePermissions()
  render()
end

function update()
  noctalia.setUpdateInterval(2000)
  local nextControllers = ps4.scanControllers()
  local nextSignature = signature(nextControllers)
  if nextSignature ~= lastSignature then
    lastSignature = nextSignature
    controllers = nextControllers
    probePermissions()
    render()
  end
end

function onRefresh()
  controllers = ps4.scanControllers()
  lastSignature = signature(controllers)
  light = ps4.loadLight()
  probePermissions()
  render()
end

function onColorChanged(value)
  local color = ps4.normalizeColor(value)
  if color ~= nil then
    light.color = color
  end
  applyAll()
end

function onColorCommitted(value)
  onColorChanged(value)
  ps4.saveLight(light)
  render()
end

function onIntensityChanged(value)
  light.intensity = math.clamp(tonumber(value) or 0, 0, 100)
  applyAll()
  render()
end

function onIntensityCommitted(_value)
  ps4.saveLight(light)
end

function onEnabledChanged(value)
  light.enabled = value == "true"
  applyAll()
  ps4.saveLight(light)
  render()
end

function onRetry()
  applyAll()
  render()
end

function onSetupPermissions()
  if setupPending then
    return
  end

  local rule = ps4.rulePath()
  if rule == nil or not noctalia.fileExists(rule) then
    noctalia.notifyError(noctalia.tr("panel.title"), noctalia.tr("panel.setup_missing"))
    return
  end

  if not noctalia.commandExists("pkexec") then
    noctalia.copyToClipboard(ps4.manualSetupCommand(), "text/plain")
    noctalia.notify(noctalia.tr("panel.manual_title"), noctalia.tr("panel.manual_body"))
    return
  end

  setupPending = true
  render()

  local script = 'install -m 0644 "$1" /etc/udev/rules.d/90-ps4-controller-leds.rules'
    .. " && udevadm control --reload-rules"
    .. " && udevadm trigger --subsystem-match=leds"

  noctalia.runAsync({ "pkexec", "sh", "-c", script, "sh", rule }, function(result)
    setupPending = false
    if result.exitCode == 0 then
      noctalia.notify(noctalia.tr("panel.title"), noctalia.tr("panel.setup_done"))
      applyAll()
    else
      local detail = result.stderr ~= "" and result.stderr or nil
      noctalia.notifyError(noctalia.tr("panel.setup_failed"), detail)
    end
    render()
  end)
end

function onCloseClicked()
  panel.close()
end
