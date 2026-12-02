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
-- call is recorded with its arguments and stdin. Asking a pane whether it has
-- bracketed paste on is answered by `answers.bracket`, and is "yes" unless a
-- test says otherwise. The clipboard and the unsent-notes file are faked too,
-- so a test run never touches the real ones.
local function fake_tmux(M, answers)
  local calls = {}
  M.unsent_file = vim.fn.tempname()
  M.copied = nil
  M.copy = function(text)
    M.copied = text
    return true
  end
  M.env = function(name)
    return ({ TMUX = "/tmp/sock,1,0", TMUX_PANE = "%1" })[name]
  end
  M.run = function(cmd, stdin)
    table.insert(calls, { cmd = cmd, stdin = stdin })
    local a = answers[cmd[2]] or { 0, "" }
    if cmd[2] == "display-message" and cmd[#cmd]:find("bracket_paste_flag", 1, true) then
      a = answers.bracket or { 0, "1\n" }
    end
    if type(a) == "function" then
      a = a(cmd)
    end
    return a[1], a[2]
  end
  return calls
end

local function read(path)
  local f = io.open(path)
  if not f then
    return nil
  end
  local text = f:read("*a")
  f:close()
  return text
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

-- Without bracketed paste tmux turns every newline into Enter: in a shell,
-- or at a prompt left behind by an agent that has exited, each line of the
-- notes would be run.
test("a pane without bracketed paste is never pasted into", function(M)
  local calls = fake_tmux(M, {
    ["show-options"] = { 0, "%7\n" },
    ["display-message"] = { 0, "%7\n" },
    bracket = { 0, "0\n" },
  })
  M.add("fix", 1, 1, { path = "a", side = "new" })
  local text = M.format()
  local ok = M.send()
  eq(ok, false)
  eq(called(calls, "load-buffer"), nil)
  eq(called(calls, "paste-buffer"), nil)
  eq(#M.notes, 1)
  eq(read(M.unsent_file), text .. "\n")
end)

test("with nowhere to send, the notes are kept, saved to a file and copied", function(M)
  fake_tmux(M, { ["show-options"] = { 0, "" }, ["list-panes"] = { 0, "%1\n" } })
  M.add("fix", 1, 1, { path = "a", side = "new" })
  local text = M.format()
  local ok, why = M.send()
  eq(ok, false)
  eq(#M.notes, 1)
  eq(read(M.unsent_file), text .. "\n")
  eq(M.copied, text)
  assert(why:find(M.unsent_file, 1, true), "the message does not say where the notes are")
  assert(why:find("clipboard", 1, true), "the message does not mention the clipboard")
end)

test("the clipboard is only mentioned when the copy worked", function(M)
  fake_tmux(M, { ["show-options"] = { 0, "" }, ["list-panes"] = { 0, "%1\n" } })
  M.copy = function()
    return false
  end
  M.add("fix", 1, 1, { path = "a", side = "new" })
  local _, why = M.send()
  assert(not why:find("clipboard", 1, true), "claims a copy that did not happen: " .. why)
  assert(why:find(M.unsent_file, 1, true), "the message does not say where the notes are")
end)

test("if tmux refuses the paste, the notes are kept and saved, and the buffer removed", function(M)
  local calls = fake_tmux(M, {
    ["show-options"] = { 0, "%7\n" },
    ["display-message"] = { 0, "%7\n" },
    ["paste-buffer"] = { 1, "" },
  })
  M.add("fix", 1, 1, { path = "a", side = "new" })
  local text = M.format()
  local ok = M.send()
  eq(ok, false)
  eq(#M.notes, 1)
  eq(read(M.unsent_file), text .. "\n")
  local loaded, deleted = called(calls, "load-buffer"), called(calls, "delete-buffer")
  assert(deleted, "the paste buffer was left behind")
  eq(deleted.cmd[4], loaded.cmd[4])
end)

test("each send uses a paste buffer of its own", function(M)
  local calls = fake_tmux(M, { ["show-options"] = { 0, "%7\n" }, ["display-message"] = { 0, "%7\n" } })
  M.add("one", 1, 1, { path = "a", side = "new" })
  M.send()
  M.add("two", 2, 2, { path = "a", side = "new" })
  M.send()
  local names = {}
  for _, c in ipairs(calls) do
    if c.cmd[2] == "load-buffer" or c.cmd[2] == "paste-buffer" then
      table.insert(names, c.cmd[2] .. " " .. c.cmd[vim.fn.index(c.cmd, "-b") + 2])
    end
  end
  eq(#names, 4)
  eq(names[1]:gsub("^load%-buffer ", ""), names[2]:gsub("^paste%-buffer ", ""))
  eq(names[3]:gsub("^load%-buffer ", ""), names[4]:gsub("^paste%-buffer ", ""))
  assert(names[1] ~= names[3], "both sends used the buffer " .. names[1])
end)

test("a send that works removes this nvim's own saved copy", function(M)
  local answers = {
    ["show-options"] = { 0, "%7\n" },
    ["display-message"] = { 0, "%7\n" },
    bracket = { 0, "0\n" },
  }
  fake_tmux(M, answers)
  M.add("fix", 1, 1, { path = "a", side = "new" })
  eq(M.send(), false)
  assert(read(M.unsent_file), "the failed send saved nothing")
  answers.bracket = { 0, "1\n" }
  eq(M.send(), true)
  eq(read(M.unsent_file), nil)
end)

-- Another nvim's saved notes may be the only copy left of a review whose
-- editor has closed. Nothing this one does may remove them.
test("a send that works leaves other saved notes alone", function(M)
  fake_tmux(M, { ["show-options"] = { 0, "%7\n" }, ["display-message"] = { 0, "%7\n" } })
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, "p")
  M.unsent_file = dir .. "/mine.md"
  vim.fn.writefile({ "someone else's notes" }, dir .. "/theirs.md")
  M.add("fix", 1, 1, { path = "a", side = "new" })
  eq(M.send(), true)
  eq(read(dir .. "/theirs.md"), "someone else's notes\n")
end)

test("the saved copy has a name of this nvim's own, in a directory that is made on demand", function(M)
  assert(M.unsent_file:find(tostring(vim.fn.getpid()), 1, true), "no pid in " .. M.unsent_file)
  fake_tmux(M, { ["show-options"] = { 0, "" }, ["list-panes"] = { 0, "%1\n" } })
  M.unsent_file = vim.fn.tempname() .. "/not/made/yet/notes.md"
  M.add("fix", 1, 1, { path = "a", side = "new" })
  M.send()
  assert(read(M.unsent_file), "nothing was saved")
end)

-- Sending code and diagnostics: the same paste as the notes, but nothing is
-- collected first and nothing needs keeping if it fails.

test("a selection is its place, then the lines in a fenced block", function(M)
  eq(
    M.selection_text({ path = "nvim/lua/x.lua", side = "new" }, 4, 5, { "local a = 1", "return a" }, "lua"),
    table.concat({ "nvim/lua/x.lua:4-5:", "", "```lua", "local a = 1", "return a", "```" }, "\n")
  )
end)

test("a selection from the old side of a diff says so", function(M)
  local text = M.selection_text({ path = "a.sh", side = "old" }, 2, 2, { "x=1" }, "sh")
  assert(text:find("a.sh:2 (old side, before the change):", 1, true), text)
end)

-- A line holding ``` would end a three-backtick fence early, and the rest
-- of the selection would read as prose.
test("the fence is longer than any run of backticks in the selection", function(M)
  local text = M.selection_text({ path = "a.md", side = "new" }, 1, 1, { "```sh" }, "markdown")
  eq(vim.split(text, "\n")[3], "````markdown")
end)

test("diagnostics are listed with place, severity, message and source", function(M)
  local diags = {
    { lnum = 11, col = 4, severity = 1, message = "undefined global `foo`", source = "lua_ls" },
    { lnum = 11, col = 0, severity = 2, message = "unused\nvariable" },
  }
  eq(
    M.diagnostics_text({ path = "nvim/lua/x.lua", side = "new" }, diags, "  foo()", "lua"),
    table.concat({
      "Diagnostics at nvim/lua/x.lua:12:",
      "",
      "- 12:5 error: undefined global `foo` (lua_ls)",
      "- 12:1 warn: unused variable",
      "",
      "```lua",
      "  foo()",
      "```",
    }, "\n")
  )
end)

test("paste puts any text into the target, bracketed, without pressing Enter", function(M)
  local calls = fake_tmux(M, { ["show-options"] = { 0, "%7\n" }, ["display-message"] = { 0, "%7\n" } })
  eq({ M.paste("some code") }, { true, "%7" })
  eq(called(calls, "load-buffer").stdin, "some code\n")
  assert(vim.tbl_contains(called(calls, "paste-buffer").cmd, "-p"), "paste is not bracketed")
  eq(called(calls, "send-keys"), nil)
end)

-- Code can be selected again; only review notes are worth a file.
test("a paste that fails says why, types nothing and saves nothing", function(M)
  local calls = fake_tmux(M, {
    ["show-options"] = { 0, "%7\n" },
    ["display-message"] = { 0, "%7\n" },
    bracket = { 0, "0\n" },
  })
  local ok, why = M.paste("rm -rf x")
  eq(ok, false)
  assert(why:find("bracketed paste", 1, true), why)
  eq(called(calls, "paste-buffer"), nil)
  eq(read(M.unsent_file), nil)
  eq(M.copied, nil)
end)

test("sending with no notes does nothing", function(M)
  local calls = fake_tmux(M, {})
  eq(M.send(), false)
  eq(#calls, 0)
end)

if failures > 0 then
  os.exit(1)
end
