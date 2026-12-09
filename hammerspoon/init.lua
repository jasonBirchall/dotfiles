-- Loads every module in notifiers/. Each module is one notification rule: a
-- file returning { start = function() ... end }, where start() sets up
-- whatever triggers the notification and returns the watcher it created.
-- Adding a rule is adding a file; removing one is deleting it.

-- Global on purpose: Hammerspoon watchers stop firing once Lua garbage
-- collects them, so something has to hold a reference for the life of the
-- config.
Notifiers = {}

local dir = hs.configdir .. "/notifiers"
local failed = {}

for file in hs.fs.dir(dir) do
  local name = file:match("^(.+)%.lua$")
  if name then
    -- One broken rule must not take the others down with it.
    local ok, result = pcall(function()
      return require("notifiers." .. name).start()
    end)
    if ok then
      Notifiers[name] = result
    else
      failed[#failed + 1] = name
      print("notifiers/" .. file .. " failed to load: " .. tostring(result))
    end
  end
end

if #failed > 0 then
  hs.notify.show("Hammerspoon", "Notifier failed to load",
    table.concat(failed, ", ") .. " (details in the Hammerspoon console)")
end

-- Reload on save, so editing a rule needs no trip to the menu bar.
Notifiers._reload = hs.pathwatcher.new(hs.configdir, function(paths)
  for _, path in ipairs(paths) do
    if path:match("%.lua$") then
      hs.reload()
      return
    end
  end
end):start()
