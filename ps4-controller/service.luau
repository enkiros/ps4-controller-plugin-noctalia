--!nonstrict
-- Background service: when a controller appears (or the plugin starts with a
-- controller already connected), restore the saved lightbar color. The panel
-- writes changes directly, so this only handles fresh connections.

local ps4 = require("./lib/ps4.luau")

local autoApply = noctalia.getConfig("auto_apply") ~= false
local seen = {}
local warned = false

local function refresh()
  local controllers = ps4.scanControllers()
  local stillConnected = {}
  local light = nil

  for _, controller in ipairs(controllers) do
    stillConnected[controller.id] = true

    if autoApply and not seen[controller.id] then
      if controller.led == nil then
        -- Remember controllers without a lightbar so we do not retry forever.
        seen[controller.id] = true
      else
        light = light or ps4.loadLight()
        local ok, err = ps4.applyLight(
          controller,
          light.color,
          light.intensity,
          light.enabled
        )
        if ok then
          seen[controller.id] = true
          warned = false
        elseif not warned then
          warned = true
          noctalia.log("ps4-controller: cannot write the lightbar: " .. tostring(err))
        end
      end
    end
  end

  for id in pairs(seen) do
    if not stillConnected[id] then
      seen[id] = nil
    end
  end
end

function update()
  noctalia.setUpdateInterval(3000)
  refresh()
end

function onConfigChanged()
  autoApply = noctalia.getConfig("auto_apply") ~= false
end

refresh()
