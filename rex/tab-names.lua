-- tab-names.lua: keep every Rex tab named "<position>.<directory>".
--
-- Run with `rex do tab-names.lua --all`; it stays running and renames tabs as
-- they are created, closed, reordered, or change directory. init.lua cannot
-- do this itself: the configuration file is never sent events.
--
-- The directory is that of the foreground program in the tab's focused pane,
-- written as tmux's window list was (automatic-rename-format in tmux.conf):
-- ~ for the home directory, and a trailing .nosync dropped.
--
-- A tab you name yourself is left alone. Only tabs still carrying Rex's
-- generated label ("Window 89abcdef") or one of ours ("3.dotfiles") are
-- renamed. To hand a tab back, rename it to something starting "<n>.".

local TERMINAL = "com.superlogical.terminal"
local HOME = os.getenv("HOME")

local function dir_name(dir)
  if dir == nil then return nil end
  if dir == HOME then return "~" end
  local name = dir:match("([^/]+)/*$") or dir
  return (name:gsub("%.nosync$", ""))
end

local function block_dir(session_id, block_id)
  local p = rex.block.call(TERMINAL, "process",
    { session_id = session_id, block_id = block_id })
  if p == nil then return nil end
  return (p.foreground and p.foreground.cwd) or (p.child and p.child.cwd)
end

local function ours(label)
  return label == nil
    or label:match("^Window %x+$") ~= nil
    or label:match("^%d+%.") ~= nil
end

local function rename(session_id)
  local view = rex.session.view{ session_id = session_id }
  if view == nil then return end
  for i, w in ipairs(view.windows or {}) do
    if ours(w.label) and w.focused_block_id then
      local name = dir_name(block_dir(session_id, w.focused_block_id))
      if name then
        local label = i .. "." .. name
        if label ~= w.label then
          rex.session.set_window_label{
            session_id = session_id, window_id = w.window_id, label = label }
        end
      end
    end
  end
end

-- Events come in bursts (one layout change is several), so rename once,
-- shortly after the last of them, per session.
local pending = {}
local function schedule(ctx)
  local sid = ctx.session_id
  if sid == nil then return end
  if pending[sid] then pending[sid]:cancel() end
  pending[sid] = rex.after(0.3, function()
    pending[sid] = nil
    rename(sid)
  end)
end

rex.on("session_view_changed", schedule)      -- tabs opened, closed, moved; focus
rex.on("terminal.pwd_changed", schedule)      -- shells that report their directory
rex.on("terminal.process_changed", schedule)  -- and those that don't: after a command

-- Name what is already open in the session the script was started in.
if rex.session_id then rename(rex.session_id) end
