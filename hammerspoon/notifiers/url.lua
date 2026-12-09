-- Lets a script raise a notification:
--
--   open -g 'hammerspoon://notify?title=Build&text=Finished'
--
-- Values must be URL-encoded.

-- Anything on the machine, a web page included, can open a hammerspoon://
-- URL, so the parameters are untrusted. They are only ever displayed, never
-- run, and are cut short so a caller cannot fill the screen.
local MAX_TITLE = 80
local MAX_TEXT = 300

local M = {}

function M.start()
  hs.urlevent.bind("notify", function(_, params)
    local title = params.title or ""
    local text = params.text or ""
    if title == "" and text == "" then
      return
    end

    hs.notify.new({
      title = title:sub(1, MAX_TITLE),
      informativeText = text:sub(1, MAX_TEXT),
    }):send()
  end)
end

return M
