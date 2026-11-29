-- Review notes: comments on a diff, collected while reading it and sent to
-- the agent that wrote it in one go, like submitting a pull-request review.
--
--   <leader>gn   note on this line, or on the selected lines
--   <leader>gN   show the notes so far
--   <leader>gm   send them now
--
-- Leaving nvim with notes unsent sends them too, so the usual round trip is:
-- X in lazygit, note as you read, q.
--
-- "Sent" means pasted into the agent's prompt in its tmux pane, as one
-- bracketed paste and without pressing Enter: the notes sit there to be read
-- over, added to, and submitted by hand.
--
-- Which pane: the one lazygit's popup was opened over. nvim started from
-- lazygit runs in the popup's own tmux session, with no agent beside it, so
-- prefix + g records the pane underneath as @review_origin on that session
-- (tmux/tmux.conf). Run in an ordinary split, with nothing recorded, the
-- target is the other pane in the window when there is exactly one. Failing
-- both, the notes go to the clipboard and stay in the list.
--
-- Tests: nvim --headless -u NONE -l nvim/tests/review_notes_test.lua

local M = {}

M.notes = {}

-- The two ways out of nvim, swapped for fakes by the tests.
M.run = function(cmd, stdin)
  local ok, res = pcall(function()
    return vim.system(cmd, { stdin = stdin, text = true }):wait()
  end)
  if not ok then
    return 1, ""
  end
  return res.code, res.stdout or ""
end
M.env = function(name)
  return vim.env[name]
end

function M.range(first, last)
  if first > last then
    first, last = last, first
  end
  return first == last and tostring(first) or (first .. "-" .. last)
end

-- Where the cursor's window is: the file's path from the top of its repo,
-- and which side of the diff. In Diffview the left-hand window shows the file
-- as it was, and line numbers there mean nothing in the file as it is now, so
-- the side travels with the note.
function M.location()
  local win = vim.api.nvim_get_current_win()

  local ok, lib = pcall(require, "diffview.lib")
  local view = ok and lib.get_current_view() or nil
  local layout = view and view.cur_layout or nil
  if layout then
    for _, symbol in ipairs({ "a", "b", "c", "d" }) do
      local w = layout[symbol]
      if type(w) == "table" and w.id == win and w.file and w.file.path then
        return { path = w.file.path, side = symbol == "a" and "old" or "new" }
      end
    end
  end

  local file = vim.api.nvim_buf_get_name(0)
  if file == "" then
    return { path = "[no name]", side = "new" }
  end
  local dir = vim.fs.dirname(file)
  local out = vim.fn.systemlist({ "git", "-C", dir, "rev-parse", "--show-toplevel" })
  if vim.v.shell_error == 0 and out[1] then
    -- Both resolved, or a symlinked temp or home directory makes the file
    -- look as if it were outside its own repo.
    local top = vim.uv.fs_realpath(out[1]) or out[1]
    local real = vim.uv.fs_realpath(file) or file
    if real:sub(1, #top + 1) == top .. "/" then
      return { path = real:sub(#top + 2), side = "new" }
    end
  end
  return { path = vim.fn.fnamemodify(file, ":~:."), side = "new" }
end

function M.add(text, first, last, loc)
  text = vim.trim(text or "")
  if text == "" then
    return nil
  end
  local note = { path = loc.path, side = loc.side, lines = M.range(first, last), text = text }
  table.insert(M.notes, note)
  return note
end

function M.format()
  local out = { ("Review notes (%d):"):format(#M.notes), "" }
  for i, n in ipairs(M.notes) do
    local side = n.side == "old" and " (old side, before the change)" or ""
    table.insert(out, ("%d. %s:%s%s: %s"):format(i, n.path, n.lines, side, n.text))
  end
  return table.concat(out, "\n")
end

local function lines_of(s)
  return vim.split(vim.trim(s), "\n", { trimempty = true })
end

function M.target()
  if (M.env("TMUX") or "") == "" then
    return nil
  end

  local code, out = M.run({ "tmux", "show-options", "-qv", "@review_origin" })
  local origin = code == 0 and vim.trim(out) or ""
  if origin ~= "" then
    -- The pane may have been closed since the popup was opened.
    local alive = M.run({ "tmux", "display-message", "-p", "-t", origin, "#{pane_id}" })
    if alive == 0 then
      return origin
    end
  end

  local me = M.env("TMUX_PANE")
  code, out = M.run({ "tmux", "list-panes", "-F", "#{pane_id}" })
  if code ~= 0 then
    return nil
  end
  local others = vim.tbl_filter(function(p)
    return p ~= me
  end, lines_of(out))
  return #others == 1 and others[1] or nil
end

-- Returns true and the pane, or false and why not. Notes are only dropped
-- once tmux has taken them.
function M.send()
  if #M.notes == 0 then
    return false, "no notes"
  end
  local text = M.format()
  local pane = M.target()
  if not pane then
    pcall(vim.fn.setreg, "+", text)
    return false, "no agent pane found; notes copied to the clipboard"
  end
  -- A named buffer, deleted by the paste (-d): the notes never show up in
  -- the paste-buffer history.
  -- The newline on the end keeps a second batch, sent before the first has
  -- been submitted, from running on from the first one's last line. Inside a
  -- bracketed paste it is only a line break, not Enter.
  if M.run({ "tmux", "load-buffer", "-b", "review-notes", "-" }, text .. "\n") ~= 0 then
    return false, "tmux would not take the notes"
  end
  if M.run({ "tmux", "paste-buffer", "-d", "-p", "-b", "review-notes", "-t", pane }) ~= 0 then
    return false, "tmux could not paste into " .. pane
  end
  M.notes = {}
  return true, pane
end

local function notify(msg, level)
  vim.notify(msg, level or vim.log.levels.INFO, { title = "Review notes" })
end

function M.note_here(first, last)
  local loc = M.location()
  local where = loc.path .. ":" .. M.range(first, last)
  vim.ui.input({ prompt = "Note on " .. where .. ": " }, function(text)
    if M.add(text, first, last, loc) then
      notify(("Noted (%d so far). <leader>gm sends them."):format(#M.notes))
    end
  end)
end

function M.show()
  notify(#M.notes == 0 and "No notes yet." or M.format())
end

function M.send_and_report()
  local ok, detail = M.send()
  if ok then
    notify("Sent to pane " .. detail .. ". Press Enter there to submit.")
  else
    notify(detail, vim.log.levels.WARN)
  end
end

function M.setup()
  local map = vim.keymap.set
  map("n", "<leader>gn", function()
    local l = vim.fn.line(".")
    M.note_here(l, l)
  end, { desc = "Review note on this line" })
  map("x", "<leader>gn", function()
    -- line("v") is the other end of a selection still in progress; the '<
    -- and '> marks are not set until visual mode has been left.
    local first, last = vim.fn.line("v"), vim.fn.line(".")
    vim.api.nvim_feedkeys(vim.keycode("<Esc>"), "nx", false)
    M.note_here(first, last)
  end, { desc = "Review note on these lines" })
  map("n", "<leader>gN", M.show, { desc = "Show review notes" })
  map("n", "<leader>gm", M.send_and_report, { desc = "Send review notes to the agent" })

  -- Notes still unsent when nvim goes are sent on the way out. Nothing can
  -- be shown at that point, which is why a failed send also leaves the notes
  -- on the clipboard.
  vim.api.nvim_create_autocmd("VimLeavePre", {
    group = vim.api.nvim_create_augroup("review_notes", { clear = true }),
    callback = function()
      M.send()
    end,
  })
end

return M
