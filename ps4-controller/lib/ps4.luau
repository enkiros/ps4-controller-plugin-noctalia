--!nonstrict
-- Shared helpers for the PS4 controller plugin.
--
-- Battery data comes from the kernel power_supply class:
--   /sys/class/power_supply/ps-controller-battery-<MAC>/
-- The lightbar is the LED class instance created by hid-playstation:
--   /sys/class/leds/inputN:{red,green,blue}/brightness
--
-- The LED nodes are root-owned by default. The bundled udev rule chmods the
-- brightness attributes when the kernel creates them, so no root access is
-- needed after the one-time install.

local M = {}

local LED_CHANNELS = { "red", "green", "blue" }

local PRODUCT_NAMES = {
  ["05c4"] = "DualShock 4",
  ["09cc"] = "DualShock 4 v2",
  ["0ce6"] = "DualSense",
}

local function trim(value)
  if value == nil then
    return nil
  end
  return (string.gsub(value, "^%s*(.-)%s*$", "%1"))
end

local function readValue(path)
  return trim(noctalia.readFile(path))
end

local function readNumber(path)
  return tonumber(readValue(path) or "")
end

local function lowerMac(value)
  if value == nil then
    return nil
  end
  return string.lower(value)
end

local function formatMac(mac)
  local parts = {}
  for part in string.gmatch(mac, "[^:]+") do
    parts[#parts + 1] = string.upper(part)
  end
  return table.concat(parts, ":")
end

local function hidInfo(ledBase)
  local uevent = readValue(ledBase .. ":red/device/uevent")
  if uevent == nil then
    return nil
  end

  local mac = uevent:match("HID_UNIQ=([^\r\n]+)")
  local hidId = uevent:match("HID_ID=([^\r\n]+)")
  local name = uevent:match("HID_NAME=([^\r\n]+)")
  local product = hidId and string.lower(hidId:sub(-4)) or nil

  return {
    mac = lowerMac(trim(mac)),
    product = product,
    name = trim(name),
  }
end

local function discoverLeds()
  local leds = {}
  for _, entry in ipairs(noctalia.listDir("/sys/class/leds") or {}) do
    local baseName = entry:match("^(input%d+):red$")
    if baseName then
      local base = "/sys/class/leds/" .. baseName
      if
        noctalia.fileExists(base .. ":green/brightness")
        and noctalia.fileExists(base .. ":blue/brightness")
      then
        local info = hidInfo(base) or {}
        leds[#leds + 1] = {
          base = base,
          mac = info.mac,
          product = info.product,
          hidName = info.name,
        }
      end
    end
  end
  return leds
end

function M.scanControllers()
  local leds = discoverLeds()
  local used = {}
  local controllers = {}

  for _, entry in ipairs(noctalia.listDir("/sys/class/power_supply") or {}) do
    local mac = entry:match("^ps%-controller%-battery%-(.+)$")
      or entry:match("^sony_controller_battery_(.+)$")

    if mac then
      local dir = "/sys/class/power_supply/" .. entry
      local present = readValue(dir .. "/present")

      if present ~= "0" then
        local key = lowerMac(mac)
        local led = nil

        for _, candidate in ipairs(leds) do
          if not used[candidate.base] and candidate.mac == key then
            led = candidate
            used[candidate.base] = true
            break
          end
        end

        controllers[#controllers + 1] = {
          id = key,
          mac = formatMac(mac),
          name = (led and PRODUCT_NAMES[led.product or ""])
            or (led and led.hidName)
            or "PlayStation controller",
          capacity = readNumber(dir .. "/capacity"),
          status = readValue(dir .. "/status") or "Unknown",
          led = led and led.base or nil,
        }
      end
    end
  end

  -- Some kernels do not expose HID_UNIQ. If exactly one controller and one
  -- lightbar are left, pair them up.
  local unmatchedControllers = {}
  for _, controller in ipairs(controllers) do
    if controller.led == nil then
      unmatchedControllers[#unmatchedControllers + 1] = controller
    end
  end

  local freeLeds = {}
  for _, led in ipairs(leds) do
    if not used[led.base] then
      freeLeds[#freeLeds + 1] = led
    end
  end

  if #unmatchedControllers == 1 and #freeLeds == 1 then
    local controller = unmatchedControllers[1]
    local led = freeLeds[1]
    controller.led = led.base
    controller.name = PRODUCT_NAMES[led.product or ""] or led.hidName or controller.name
  end

  table.sort(controllers, function(a, b)
    return a.id < b.id
  end)

  return controllers
end

function M.normalizeColor(color)
  if type(color) ~= "string" then
    return nil
  end

  local value = string.upper(color):gsub("^#", "")
  if #value == 6 and value:match("^%x+$") then
    return "#" .. value
  end
  if #value == 3 and value:match("^%x+$") then
    return "#"
      .. value:sub(1, 1):rep(2)
      .. value:sub(2, 2):rep(2)
      .. value:sub(3, 3):rep(2)
  end
  return nil
end

local function channel(color, offset)
  return tonumber(color:sub(offset, offset + 1), 16) or 0
end

-- Reading and writing the current value back is a harmless way to check that
-- the brightness attributes are writable before the user tries to use them.
function M.canWriteLight(controller)
  if controller == nil or controller.led == nil then
    return true
  end

  for _, name in ipairs(LED_CHANNELS) do
    local path = controller.led .. ":" .. name .. "/brightness"
    local value = readValue(path) or "0"
    local ok, err = noctalia.writeFile(path, value)
    if not ok then
      return false, tostring(err or ("could not write " .. name))
    end
  end
  return true
end

function M.applyLight(controller, color, intensity, enabled)
  if controller == nil or controller.led == nil then
    return false, "no lightbar"
  end

  local hex = M.normalizeColor(color) or "#0055FF"
  local level = enabled and math.clamp(tonumber(intensity) or 0, 0, 100) / 100 or 0
  local values = {
    red = channel(hex, 2),
    green = channel(hex, 4),
    blue = channel(hex, 6),
  }

  local failures = {}
  for _, name in ipairs(LED_CHANNELS) do
    local value = math.floor(values[name] * level + 0.5)
    local ok, err = noctalia.writeFile(
      controller.led .. ":" .. name .. "/brightness",
      tostring(value)
    )
    if not ok then
      failures[#failures + 1] = tostring(err or ("could not write " .. name))
    end
  end

  if #failures > 0 then
    return false, failures[1]
  end
  return true
end

local function defaults()
  local color = M.normalizeColor(noctalia.getConfig("default_color")) or "#0055FF"
  local intensity = tonumber(noctalia.getConfig("default_intensity")) or 60
  return {
    color = color,
    intensity = math.clamp(intensity, 0, 100),
    enabled = true,
  }
end

local function lightPath()
  local dir = noctalia.pluginDataDir()
  if dir == nil then
    return nil
  end
  return dir .. "/lightbar.json"
end

function M.loadLight()
  local light = defaults()
  local path = lightPath()
  if path == nil then
    return light
  end

  local raw = noctalia.readFile(path)
  if raw == nil or raw == "" then
    return light
  end

  local ok, decoded = pcall(noctalia.json.decode, raw)
  if not ok or type(decoded) ~= "table" then
    return light
  end

  local color = M.normalizeColor(decoded.color)
  if color ~= nil then
    light.color = color
  end
  local intensity = tonumber(decoded.intensity)
  if intensity ~= nil then
    light.intensity = math.clamp(intensity, 0, 100)
  end
  if type(decoded.enabled) == "boolean" then
    light.enabled = decoded.enabled
  end

  return light
end

function M.saveLight(light)
  local path = lightPath()
  if path == nil then
    return false, "no plugin data directory"
  end

  local ok, encoded = pcall(noctalia.json.encode, {
    color = M.normalizeColor(light.color) or "#0055FF",
    intensity = math.clamp(tonumber(light.intensity) or 0, 0, 100),
    enabled = light.enabled ~= false,
  })
  if not ok then
    return false, tostring(encoded)
  end

  return noctalia.writeFile(path, encoded)
end

function M.batteryGlyph(capacity)
  if capacity == nil then
    return "battery"
  end
  if capacity >= 90 then
    return "battery-4"
  elseif capacity >= 65 then
    return "battery-3"
  elseif capacity >= 40 then
    return "battery-2"
  elseif capacity >= 15 then
    return "battery-1"
  end
  return "battery-0"
end

function M.batteryColor(capacity)
  if capacity ~= nil and capacity <= 15 then
    return "error"
  end
  return "primary"
end

function M.rulePath()
  local dir = noctalia.pluginDir()
  if dir == nil then
    return nil
  end
  return dir .. "/90-ps4-controller-leds.rules"
end

function M.manualSetupCommand()
  local rule = M.rulePath() or "$PLUGIN_DIR/90-ps4-controller-leds.rules"
  return "sudo install -m 0644 '"
    .. rule
    .. "' /etc/udev/rules.d/90-ps4-controller-leds.rules && "
    .. "sudo udevadm control --reload-rules && "
    .. "sudo udevadm trigger --subsystem-match=leds"
end

return M
