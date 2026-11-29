-- Tests for lua/review_notes.lua. No plugins, no framework:
--
--   nvim --headless -u NONE -l nvim/tests/review_notes_test.lua
--
-- tmux is never really called: the module's `run` and `env` are swapped for
-- fakes, so the tests say which tmux commands were asked for and decide what
-- each one answers.

local here = debug.getinfo(1, "S").source:sub(2):match("(.*)/tests/")
package.path = here .. "/lua/?.lua;" .. package.path

local failures = 0
local function test(name, fn)
  package.loaded["review_notes"] = nil
  local ok, err = pcall(fn, require("review_notes"))
  if ok then
    print("ok   " .. name)
  else
    failures = failures + 1
    print("FAIL: " .. name .. "\n      " .. tostring(err))
  end
end

local function eq(got, want)
  if not vim.deep_equal(got, want) then
    error(("got %s, want %s"):format(vim.inspect(got), vim.inspect(want)), 2)
  end
end

-- A fake tmux. `answers` maps the tmux subcommand to { code, stdout }; every
-- call is recorded with its arguments and stdin.
local function fake_tmux(M, answers)
  local calls = {}
  M.env = function(name)
    return ({ TMUX = "/tmp/sock,1,0", TMUX_PANE = "%1" })[name]
  end
  M.run = function(cmd, stdin)
    table.insert(calls, { cmd = cmd, stdin = stdin })
    local a = answers[cmd[2]] or { 0, "" }
    if type(a) == "function" then
      a = a(cmd)
    end
    return a[1], a[2]
  end
  return calls
end

local function called(calls, sub)
  for _, c in ipairs(calls) do
    if c.cmd[2] == sub then
      return c
    end
  end
end

test("a single line is written as one number, several as a range", function(M)
  eq(M.range(32, 32), "32")
  eq(M.range(32, 40), "32-40")
  eq(M.range(40, 32), "32-40")
end)

test("notes are numbered, with path, lines and comment", function(M)
  M.add("use the current branch", 32, 33, { path = "ranger/rc.conf", side = "new" })
  M.add("why was this dropped?", 10, 10, { path = "modules/x.nix", side = "old" })
  eq(
    M.format(),
    table.concat({
      "Review notes (2):",
      "",
      "1. ranger/rc.conf:32-33: use the current branch",
      "2. modules/x.nix:10 (old side, before the change): why was this dropped?",
    }, "\n")
  )
end)

test("an empty comment adds nothing, and comments are trimmed", function(M)
  eq(M.add("   ", 1, 1, { path = "a", side = "new" }), nil)
  eq(M.add(nil, 1, 1, { path = "a", side = "new" }), nil)
  M.add("  fix this \n", 1, 1, { path = "a", side = "new" })
  eq(#M.notes, 1)
  eq(M.notes[1].text, "fix this")
end)

test("a plain buffer is located by its path from the top of its git repo", function(M)
  local repo = vim.fn.tempname()
  vim.fn.mkdir(repo .. "/sub", "p")
  vim.fn.system({ "git", "-C", repo, "init", "-q" })
  vim.fn.writefile({ "one", "two" }, repo .. "/sub/a.txt")
  vim.cmd.edit(repo .. "/sub/a.txt")
  eq(M.location(), { path = "sub/a.txt", side = "new" })
  vim.cmd("bwipeout!")
  vim.fn.delete(repo, "rf")
end)

test("the pane lazygit was opened over is the target", function(M)
  fake_tmux(M, { ["show-options"] = { 0, "%7\n" }, ["display-message"] = { 0, "%7\n" } })
  eq(M.target(), "%7")
end)

test("if that pane has gone, the only other pane in the window is used", function(M)
  fake_tmux(M, {
    ["show-options"] = { 0, "%7\n" },
    ["display-message"] = { 1, "" },
    ["list-panes"] = { 0, "%1\n%4\n" },
  })
  eq(M.target(), "%4")
end)

test("with no recorded pane and several others, there is no target", function(M)
  fake_tmux(M, { ["show-options"] = { 0, "\n" }, ["list-panes"] = { 0, "%1\n%4\n%5\n" } })
  eq(M.target(), nil)
end)

test("outside tmux there is no target and tmux is never called", function(M)
  local calls = fake_tmux(M, {})
  M.env = function() end
  eq(M.target(), nil)
  eq(#calls, 0)
end)

test("send pastes the notes into the target, bracketed, without pressing Enter", function(M)
  local calls = fake_tmux(M, { ["show-options"] = { 0, "%7\n" }, ["display-message"] = { 0, "%7\n" } })
  M.add("use the current branch", 32, 33, { path = "ranger/rc.conf", side = "new" })
  local text = M.format()

  eq({ M.send() }, { true, "%7" })

  -- A newline on the end, so a second batch sent before the first has been
  -- submitted starts on a line of its own instead of running on from it.
  eq(called(calls, "load-buffer").stdin, text .. "\n")
  local paste = called(calls, "paste-buffer")
  assert(vim.tbl_contains(paste.cmd, "-p"), "paste is not bracketed")
  eq(paste.cmd[#paste.cmd], "%7")
  eq(called(calls, "send-keys"), nil)
  eq(#M.notes, 0)
end)

test("with nowhere to send, the notes are kept", function(M)
  fake_tmux(M, { ["show-options"] = { 0, "" }, ["list-panes"] = { 0, "%1\n" } })
  M.add("fix", 1, 1, { path = "a", side = "new" })
  local ok = M.send()
  eq(ok, false)
  eq(#M.notes, 1)
end)

test("if tmux refuses the paste, the notes are kept", function(M)
  fake_tmux(M, {
    ["show-options"] = { 0, "%7\n" },
    ["display-message"] = { 0, "%7\n" },
    ["paste-buffer"] = { 1, "" },
  })
  M.add("fix", 1, 1, { path = "a", side = "new" })
  local ok = M.send()
  eq(ok, false)
  eq(#M.notes, 1)
end)

test("sending with no notes does nothing", function(M)
  local calls = fake_tmux(M, {})
  eq(M.send(), false)
  eq(#calls, 0)
end)

if failures > 0 then
  os.exit(1)
end
