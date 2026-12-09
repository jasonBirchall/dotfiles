-- Warns once when the battery drops to THRESHOLD while discharging.

local THRESHOLD = 20

local M = {}

function M.start()
  -- The watcher fires on every battery change, so remember that the warning
  -- has gone out and re-arm only once the charger is plugged in.
  local warned = false

  return hs.battery.watcher.new(function()
    if hs.battery.isCharging() or hs.battery.isCharged() then
      warned = false
      return
    end

    local percentage = hs.battery.percentage()
    if not warned and percentage and percentage <= THRESHOLD then
      warned = true
      hs.notify.new({
        title = "Battery low",
        informativeText = string.format("%d%% left: plug in.", percentage),
        withdrawAfter = 0, -- stay in Notification Centre until dismissed
      }):send()
    end
  end):start()
end

return M
