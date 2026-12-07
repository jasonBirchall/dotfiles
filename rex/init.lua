-- Rex configuration, migrated from tmux and iTerm2.

-- tmux (~/.config/tmux/tmux.conf), prefix ctrl+a ---------------------------

-- ctrl+a starts every sequence below, so pass it through on a double press.
rex.bind("ctrl+a>ctrl+a", "pane.send_key", { key = "ctrl+a" })

rex.bind("ctrl+a>r", "client.config.reload")

-- tmux's built-in defaults, not lines in tmux.conf.
rex.bind("ctrl+a>z", "pane.zoom")
rex.bind("ctrl+a>[", "pane.copy_mode.enter")
for i = 1, 9 do
  rex.bind("ctrl+a>" .. i, "client.tab.goto", { index = i })
end

rex.bind("ctrl+a>v", "pane.split", { direction = "right" })
rex.bind("ctrl+a>s", "pane.split", { direction = "down" })

rex.bind("ctrl+a>h", "pane.focus", { direction = "left" })
rex.bind("ctrl+a>j", "pane.focus", { direction = "down" })
rex.bind("ctrl+a>k", "pane.focus", { direction = "up" })
rex.bind("ctrl+a>l", "pane.focus", { direction = "right" })

rex.bind("alt+h", "pane.focus", { direction = "left" })
rex.bind("alt+j", "pane.focus", { direction = "down" })
rex.bind("alt+k", "pane.focus", { direction = "up" })
rex.bind("alt+l", "pane.focus", { direction = "right" })

rex.bind("shift+left", "client.tab.previous")
rex.bind("shift+right", "client.tab.next")

rex.bind("ctrl+a>shift+j", "pane.resize", { amount = 20, direction = "down" })
rex.bind("ctrl+a>shift+k", "pane.resize", { amount = 20, direction = "up" })
rex.bind("ctrl+a>shift+h", "pane.resize", { amount = 5, direction = "left" })
rex.bind("ctrl+a>shift+l", "pane.resize", { amount = 5, direction = "right" })

rex.bind("ctrl+a>alt+j", "pane.resize", { direction = "down" })
rex.bind("ctrl+a>alt+k", "pane.resize", { direction = "up" })
rex.bind("ctrl+a>alt+h", "pane.resize", { direction = "left" })
rex.bind("ctrl+a>alt+l", "pane.resize", { direction = "right" })

-- tmux `bind -r`: Rex has no repeat timer, so ctrl+a ctrl+r enters a mode
-- where the resize keys repeat; enter or escape leaves it.
rex.mode("repeat", { exclusive = true })
rex.bind("ctrl+a>ctrl+r", "client.mode.enter", { name = "repeat" })
rex.bind("repeat/enter", "client.mode.exit")
rex.bind("repeat/escape", "client.mode.exit")

rex.bind("repeat/shift+j", "pane.resize", { amount = 20, direction = "down" })
rex.bind("repeat/shift+k", "pane.resize", { amount = 20, direction = "up" })
rex.bind("repeat/shift+h", "pane.resize", { amount = 5, direction = "left" })
rex.bind("repeat/shift+l", "pane.resize", { amount = 5, direction = "right" })

rex.bind("repeat/alt+j", "pane.resize", { direction = "down" })
rex.bind("repeat/alt+k", "pane.resize", { direction = "up" })
rex.bind("repeat/alt+h", "pane.resize", { direction = "left" })
rex.bind("repeat/alt+l", "pane.resize", { direction = "right" })

-- iTerm2 (GlobalKeyMap) ----------------------------------------------------

rex.bind("cmd+right", "pane.focus_next")
rex.bind("cmd+left", "pane.focus_previous")
rex.bind("shift+cmd+left", "client.tab.move", { direction = "backward" })
rex.bind("shift+cmd+right", "client.tab.move", { direction = "forward" })

-- Custom actions, rebuilt from tmux.conf -----------------------------------

local TERMINAL = "com.superlogical.terminal"
local REX_CLI = "/Applications/Rex.app/Contents/Helpers/Rex Server.rex/Contents/MacOS/rex"

-- The directory of the program in the foreground of a pane, as tmux's
-- #{pane_current_path} was.
local function pane_dir(block_id)
  local p = rex.block.call(TERMINAL, "process", { block_id = block_id })
  if p == nil then return nil end
  return (p.foreground and p.foreground.cwd) or (p.child and p.child.cwd)
end

-- The window that holds a block, from session.view.
local function window_of(view, block_id)
  for _, w in ipairs(view.windows or {}) do
    for _, layer in ipairs(w.layers or {}) do
      for _, b in ipairs(layer.blocks or {}) do
        if b.block_id == block_id then return w, layer end
      end
    end
  end
end

local function is_lazygit(layer)
  if layer.kind == "tiled" then return false end
  for _, b in ipairs(layer.blocks or {}) do
    if type(b.label) == "string" and b.label:sub(1, 9) == "lazygit: " then
      return true
    end
  end
  return false
end

-- tmux.conf:211, prefix + g. lazygit in a floating pane over the tab, in the
-- focused pane's directory. The same key hides it and lazygit keeps its place;
-- pressed again it comes back. One per directory per tab. q in lazygit ends it.
rex.action{
  name  = "lazygit_toggle",
  title = "Toggle lazygit",
  description = "Show or hide lazygit in a floating pane for the focused pane's directory.",
  run   = function(ctx, args)
    if ctx.block_id == nil then error("no focused pane", 0) end
    local view, err = rex.session.view{}
    if view == nil then error(err, 0) end
    local window, layer = window_of(view, ctx.block_id)
    if window == nil then error("the focused pane is not in a tab", 0) end

    -- Pressed inside lazygit: hide it.
    if is_lazygit(layer) then
      local _, e = rex.session.set_layer_state{ layer_id = layer.layer_id, state = "minimized" }
      if e ~= nil then error(e, 0) end
      return
    end

    local dir = pane_dir(ctx.block_id)
    if dir == nil then error("cannot tell the pane's directory", 0) end
    local label = "lazygit: " .. dir

    -- Already running for this directory in this tab: show it.
    for _, l in ipairs(window.layers or {}) do
      if l.kind ~= "tiled" then
        for _, b in ipairs(l.blocks or {}) do
          if b.label == label then
            local _, e = rex.session.set_layer_state{
              layer_id = l.layer_id, state = "normal", focus = true }
            if e ~= nil then error(e, 0) end
            return
          end
        end
      end
    end

    local _, e = rex.session.new_layer{
      window_id = window.window_id,
      bounds    = { 0.05, 0.05, 0.9, 0.9 },
      focus     = true,
      layout    = { block = {
        flavor  = "com.superlogical.terminal.shell",
        label   = label,
        options = { command = { "lazygit" }, cwd = dir },
      } },
    }
    if e ~= nil then error(e, 0) end
  end,
}

-- tmux.conf:322, prefix + e. The pane's whole scrollback in nvim, in a new
-- tab, cursor at the end, wrapped lines rejoined. :q closes the tab and
-- removes the temp file.
rex.action{
  name  = "scrollback_in_nvim",
  title = "Open Scrollback in nvim",
  description = "Open the focused pane's scrollback in nvim in a new tab.",
  run   = function(ctx, args)
    if ctx.block_id == nil then error("no focused pane", 0) end
    local script = [[
rex="$1"; [ -x "$rex" ] || rex=rex
f=$(mktemp "${TMPDIR:-/tmp}/rex-scrollback.XXXXXX") || exit
"$rex" capture -b "$2" --trim --unwrap > "$f" && nvim + "$f"
rm -f "$f"
]]
    local _, e = rex.session.new_window{
      window_label = "scrollback",
      layout = { block = {
        flavor  = "com.superlogical.terminal.shell",
        options = { command = { "sh", "-c", script, "sh", REX_CLI, ctx.block_id } },
      } },
    }
    if e ~= nil then error(e, 0) end
  end,
}

-- A new tab in ~/Documents/workarea, named "<position>.<directory>",
-- as tmux's window list read: ~ for the home directory, and a trailing
-- .nosync dropped (automatic-rename-format in tmux.conf). The name is set
-- once, on creation; it does not follow later cd's or reordering.
rex.action{
  name  = "new_numbered_tab",
  title = "New Numbered Tab",
  description = "Open a tab in the workarea directory, named by its position and directory.",
  run   = function(ctx, args)
    local home = os.getenv("HOME")
    local dir = home .. "/Documents/workarea"
    local probe = io.open(dir .. "/.")
    if probe then probe:close() else dir = home end

    local name
    if dir == home then
      name = "~"
    else
      name = dir:match("([^/]+)/*$") or dir
      name = name:gsub("%.nosync$", "")
    end

    local w, e = rex.session.new_window{
      layout = { block = {
        flavor  = "com.superlogical.terminal.shell",
        options = { cwd = dir },
      } },
    }
    if w == nil then error(e, 0) end

    local view, verr = rex.session.view{}
    if view == nil then error(verr, 0) end
    local index = #view.windows
    for i, win in ipairs(view.windows) do
      if win.window_id == w.window_id then index = i end
    end
    local _, lerr = rex.session.set_window_label{
      window_id = w.window_id, label = index .. "." .. name }
    if lerr ~= nil then error(lerr, 0) end

    -- Show it. new_window makes the tab the session's active one, but the
    -- app that pressed the key does not switch to it by itself. Without a
    -- client (run from the CLI) there is nobody to ask, which is fine.
    -- By id, not by position: the app may not have heard of the new tab yet
    -- when it gets to this, and "go to tab 4" of three does nothing.
    pcall(rex.client.queue, "session.select",
      { session_id = ctx.session_id, window_id = w.window_id })
  end,
}

-- Close the tab and return to the one used before it, as tmux does when a
-- window is killed, where Rex's own Close Tab moves to a neighbour. The tab
-- is closed here, by id; then the app is asked to Navigate Back, which goes
-- to the pane used before this one and so to its tab.
rex.action{
  name  = "close_tab_back",
  title = "Close Tab and Go Back",
  description = "Close the tab and return to the tab used before it.",
  run   = function(ctx, args)
    if ctx.block_id == nil then error("no focused pane", 0) end
    local view, err = rex.session.view{}
    if view == nil then error(err, 0) end
    local window = window_of(view, ctx.block_id)
    if window == nil then error("the focused pane is not in a tab", 0) end

    local _, cerr = rex.session.close_window{ window_id = window.window_id }
    if cerr ~= nil then error(cerr, 0) end

    -- Not when that was the last tab: there is nowhere in this session to go
    -- back to. Without a client (run from the CLI) there is nobody to ask.
    if #view.windows > 1 then
      pcall(rex.client.queue, "client.navigate.back")
    end
  end,
}

-- ctrl+a i: what tmux's status-right used to show, on demand. Rex has no
-- status bar to put it in, so it opens in a small floating pane.
local STATUS_LABEL = "status"
local STATUS_SCRIPT = [=[
row() { printf '  \033[2m%-9s\033[0m %s\n' "$1" "$2"; }
uv="$HOME/.nix-profile/bin/uv"
printf '\n'
row Date "$(date '+%a %d %b %H:%M')"
row Battery "$(pmset -g batt 2>/dev/null | awk -F'\t' 'NR == 2 { sub(/ present:.*/, "", $2); print $2 }')"
ctx=$(kubectl config current-context 2>/dev/null) || ctx=
row Kube "${ctx:-none}"
# cd first: both scripts are run from ~/bin, as tmux.conf ran them.
row Wakatime "$(cd "$HOME/bin" && "$uv" run view.py today 2>/dev/null || echo unavailable)"
printf '\n'
(cd "$HOME/bin" && "$uv" run connection-checker.py 2>/dev/null) | sed 's/^/  /'
printf '\n  \033[2mpress any key to close\033[0m'
old=$(stty -g); stty -icanon -echo
dd bs=1 count=1 >/dev/null 2>&1
stty "$old"
]=]

rex.action{
  name  = "status_popup",
  title = "Show Status",
  description = "Show date, battery, kube context, Wakatime and connection in a floating pane.",
  run   = function(ctx, args)
    if ctx.block_id == nil then error("no focused pane", 0) end
    local view, err = rex.session.view{}
    if view == nil then error(err, 0) end
    local window = window_of(view, ctx.block_id)
    if window == nil then error("the focused pane is not in a tab", 0) end

    -- Already open in this tab: focus it, don't stack a second one.
    for _, l in ipairs(window.layers or {}) do
      if l.kind ~= "tiled" then
        for _, b in ipairs(l.blocks or {}) do
          if b.label == STATUS_LABEL then
            local _, e = rex.session.set_layer_state{
              layer_id = l.layer_id, state = "normal", focus = true }
            if e ~= nil then error(e, 0) end
            return
          end
        end
      end
    end

    local _, e = rex.session.new_layer{
      window_id = window.window_id,
      bounds    = { 0.3, 0.25, 0.4, 0.5 },
      focus     = true,
      layout    = { block = {
        flavor  = "com.superlogical.terminal.shell",
        label   = STATUS_LABEL,
        options = { command = { "sh", "-c", STATUS_SCRIPT } },
      } },
    }
    if e ~= nil then error(e, 0) end
  end,
}

rex.bind("ctrl+a>c", "new_numbered_tab")
rex.bind("alt+cmd+w", "close_tab_back")
rex.bind("ctrl+a>shift+7", "close_tab_back")
rex.bind("cmd+t", "new_numbered_tab")
rex.bind("ctrl+a>g", "lazygit_toggle")
rex.bind("ctrl+a>e", "scrollback_in_nvim")
rex.bind("ctrl+a>i", "status_popup")
