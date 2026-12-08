local M = {}
local api = vim.api
local highlights = api.nvim_create_namespace("GitChanges")
local panels = {}
local writing = {}

local function git(panel, args, options, callback)
  local command = { "git", "--literal-pathspecs", "-C", panel.root }
  vim.list_extend(command, args)
  local done = vim.schedule_wrap(callback)
  local ok, err = pcall(vim.system, command, options, done)
  if not ok then
    done({ code = -1, stderr = tostring(err) })
  end
end

local function report(result)
  local message = vim.trim(result.stderr or "")
  vim.notify(
    message ~= "" and message or ("Git завершился с кодом " .. result.code),
    vim.log.levels.ERROR
  )
end

local function read_status(output)
  local staged, unstaged = {}, {}
  local records = vim.split(output, "\0", { plain = true, trimempty = true })
  local index = 1
  while index <= #records do
    local record = records[index]
    local x, y, path = record:sub(1, 1), record:sub(2, 2), record:sub(4)
    local original
    if x == "R" or x == "C" or y == "R" or y == "C" then
      index = index + 1
      original = records[index]
    end
    if x == "?" or x == "U" or y == "U" or x == y and (x == "A" or x == "D") then
      unstaged[#unstaged + 1] = {
        path = path,
        status = x == "?" and "?" or "U",
        has_ours = x ~= "D" and not (x == "U" and y == "A"),
      }
    else
      if x ~= " " then
        staged[#staged + 1] = { path = path, status = x, original = original, staged = true }
      end
      if y ~= " " then
        unstaged[#unstaged + 1] = {
          path = path,
          status = y,
          original = (y == "R" or y == "C") and original or nil,
        }
      end
    end
    index = index + 1
  end
  return staged, unstaged
end

local function visible(panel)
  return api.nvim_win_is_valid(panel.win) and api.nvim_win_get_buf(panel.win) == panel.buf
end

local function draft(panel, message)
  local drafts = vim.t[panel.tab].git_changes_drafts or {}
  if message ~= nil then
    drafts[panel.root] = message ~= "" and message or nil
    vim.t[panel.tab].git_changes_drafts = drafts
  end
  return drafts[panel.root] or ""
end

local function can_commit(panel, message)
  return not writing[panel.root] and #panel.staged > 0 and vim.trim(message) ~= ""
end

local function render(panel)
  if not visible(panel) then
    return
  end
  local message = draft(panel)
  local first_line = message:match("^[^\n]*")
  local field = message == "" and "Сообщение коммита" or vim.fn.strtrans(first_line)
  local lines, rows, headings = { " " .. field, "[ Коммит ]", "" }, {}, {}
  local function section(name, entries)
    lines[#lines + 1] = ("%s (%d)"):format(name, #entries)
    headings[#headings + 1] = #lines - 1
    for _, entry in ipairs(entries) do
      local directory, name = entry.path:match("^(.+)/([^/]+)$")
      local label = directory and (name .. "  " .. directory) or entry.path
      lines[#lines + 1] = ("  %s  %s"):format(entry.status, vim.fn.strtrans(label))
      rows[#lines] = entry
    end
  end
  section("Staged", panel.staged)
  lines[#lines + 1] = ""
  section("Unstaged", panel.unstaged)

  local cursor = api.nvim_win_get_cursor(panel.win)
  local previous = panel.rows[cursor[1]]
  if previous then
    for row, entry in pairs(rows) do
      if previous.path == entry.path and previous.staged == entry.staged then
        cursor[1] = row
        break
      end
    end
  end
  panel.rows = rows
  if not vim.deep_equal(lines, api.nvim_buf_get_lines(panel.buf, 0, -1, false)) then
    vim.bo[panel.buf].modifiable = true
    api.nvim_buf_set_lines(panel.buf, 0, -1, false, lines)
    vim.bo[panel.buf].modifiable = false
    cursor[1] = math.min(cursor[1], #lines)
    api.nvim_win_set_cursor(panel.win, cursor)
  end
  api.nvim_buf_clear_namespace(panel.buf, highlights, 0, -1)
  api.nvim_buf_set_extmark(panel.buf, highlights, 0, 0, {
    line_hl_group = message == "" and "Comment" or "Pmenu",
  })
  api.nvim_buf_set_extmark(panel.buf, highlights, 1, 0, {
    end_col = #lines[2],
    hl_group = can_commit(panel, message) and "TabLineSel" or "Comment",
  })
  for _, row in ipairs(headings) do
    api.nvim_buf_set_extmark(panel.buf, highlights, row, 0, { line_hl_group = "Title" })
  end
end

local function refresh(panel)
  panel.request = panel.request + 1
  local request = panel.request
  local args = { "--no-optional-locks", "status", "--porcelain=v1", "-z", "--untracked-files=all" }
  git(panel, args, {}, function(result)
    if request ~= panel.request or not visible(panel) then
      return
    end
    if result.code == 0 then
      panel.staged, panel.unstaged = read_status(result.stdout)
      render(panel)
    else
      report(result)
    end
  end)
end

local function finish_write(panel, result)
  writing[panel.root] = nil
  if result.code ~= 0 then
    report(result)
  end
  for _, open_panel in pairs(panels) do
    if open_panel.root == panel.root then
      refresh(open_panel)
    end
  end
end

local function commit(panel)
  local message = draft(panel)
  if not can_commit(panel, message) then
    return
  end
  writing[panel.root] = true
  render(panel)
  git(panel, { "commit", "-F", "-" }, { stdin = message .. "\n", text = true }, function(result)
    if result.code == 0 and api.nvim_tabpage_is_valid(panel.tab) then
      draft(panel, "")
    end
    finish_write(panel, result)
  end)
end

local function edit_message(panel)
  if writing[panel.root] then
    return
  end
  api.nvim_set_current_win(panel.win)
  api.nvim_win_set_cursor(panel.win, { 1, 0 })
  local buf = api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "wipe"
  api.nvim_buf_set_lines(buf, 0, -1, false, vim.split(draft(panel), "\n", { plain = true }))
  local win = api.nvim_open_win(buf, true, {
    relative = "win",
    win = panel.win,
    bufpos = { 0, 0 },
    row = 0,
    col = 0,
    width = api.nvim_win_get_width(panel.win),
    height = 1,
    style = "minimal",
  })
  vim.wo[win].wrap = false
  vim.wo[win].winhighlight = "Normal:Pmenu,NormalFloat:Pmenu"
  api.nvim_create_autocmd("WinLeave", {
    buffer = buf,
    once = true,
    callback = function()
      draft(panel, table.concat(api.nvim_buf_get_lines(buf, 0, -1, false), "\n"))
      vim.schedule(function()
        if api.nvim_win_is_valid(win) then
          api.nvim_win_close(win, true)
        end
        render(panel)
      end)
    end,
  })
  vim.keymap.set({ "n", "i" }, "<CR>", function()
    vim.cmd.stopinsert()
    api.nvim_set_current_win(panel.win)
  end, { buffer = buf, desc = "Сохранить черновик сообщения" })
  vim.cmd.startinsert({ bang = true })
end

local function paths(entry)
  if entry.status == "R" then
    return { entry.original, entry.path }
  end
  return { entry.path }
end

local function change_index(panel, staged)
  local entry = panel.rows[api.nvim_win_get_cursor(panel.win)[1]]
  if not entry or (entry.staged == true) ~= staged or writing[panel.root] then
    return
  end
  writing[panel.root] = true
  local function run(args)
    vim.list_extend(args, paths(entry))
    git(panel, args, {}, function(result)
      finish_write(panel, result)
    end)
  end
  if staged then
    git(panel, { "rev-parse", "--verify", "--quiet", "HEAD" }, {}, function(result)
      if result.code == 0 then
        run({ "restore", "--staged", "--" })
      elseif result.code == 1 then
        -- An unborn branch has no HEAD to restore from.
        run({ "rm", "--cached", "--force", "--" })
      else
        finish_write(panel, result)
      end
    end)
  else
    run({ "add", "--" })
  end
end

local function read_ref(panel, ref, done)
  if not ref then
    done("")
    return
  end
  git(panel, { "cat-file", "blob", ref }, {}, function(result)
    if result.code == 0 then
      done(result.stdout)
      return
    end
    -- Gitlinks store a commit ID in the tree or index, even when that commit
    -- is only available in the submodule's object database.
    git(panel, { "rev-parse", "--verify", ref }, {}, function(object)
      if object.code == 0 then
        done("Subproject commit " .. object.stdout)
      else
        done(nil, result)
      end
    end)
  end)
end

local function read_worktree(panel, entry, done)
  local path = vim.fs.joinpath(panel.root, entry.path)
  local stat, err, code = vim.uv.fs_lstat(path)
  if not stat and code == "ENOENT" then
    done("")
    return
  end
  if stat and stat.type == "directory" then
    git({ root = path }, { "rev-parse", "--verify", "HEAD" }, {}, function(result)
      if result.code == 0 then
        done("Subproject commit " .. result.stdout)
      else
        done(nil, result)
      end
    end)
    return
  end
  local content
  if stat and stat.type == "link" then
    content, err = vim.uv.fs_readlink(path)
  elseif stat and stat.type == "file" then
    local file
    file, err = io.open(path, "rb")
    if file then
      content, err = file:read("*a")
      file:close()
    end
  end
  done(
    content,
    { code = -1, stderr = err or ("Не удалось прочитать " .. entry.path) }
  )
end

local function show_diff(panel, entry, toggle)
  local workspace = require("workspace")
  local staged = entry.staged == true
  local pending = panel.pending_diff
  panel.diff_request = panel.diff_request + 1
  local request = panel.diff_request
  panel.pending_diff = nil
  if toggle then
    if workspace.close_matching_diff(panel.tab, panel.root, entry.path, staged) then
      return
    end
    if pending and pending.path == entry.path and pending.staged == entry.staged then
      return
    end
  end
  panel.pending_diff = entry

  local contents = {}
  local function receive(side, text, failure)
    if request ~= panel.diff_request then
      return
    end
    if not visible(panel) or panel.tab ~= api.nvim_get_current_tabpage() then
      panel.pending_diff = nil
      return
    end
    if text == nil then
      panel.pending_diff = nil
      panel.diff_request = panel.diff_request + 1
      report(failure)
      return
    end
    contents[side] = text
    if contents.old and contents.new then
      panel.pending_diff = nil
      workspace.open_diff(panel.tab, panel.root, entry.path, staged, contents)
    end
  end
  local old_path = entry.original or entry.path
  local old_ref
  if staged and entry.status ~= "A" then
    old_ref = "HEAD:" .. old_path
  elseif entry.status == "U" then
    old_ref = entry.has_ours and ":2:" .. old_path or nil
  elseif not staged and entry.status ~= "?" and entry.status ~= "A" then
    old_ref = ":0:" .. old_path
  end
  read_ref(panel, old_ref, function(text, failure)
    receive("old", text, failure)
  end)
  local function receive_new(text, failure)
    receive("new", text, failure)
  end
  if entry.status == "D" then
    receive_new("")
  elseif staged then
    read_ref(panel, ":0:" .. entry.path, receive_new)
  else
    read_worktree(panel, entry, receive_new)
  end
end

local function activate(panel, row, toggle)
  if row == 1 then
    edit_message(panel)
  elseif row == 2 then
    commit(panel)
  elseif panel.rows[row] then
    show_diff(panel, panel.rows[row], toggle)
  end
end

function M.setup()
  vim.keymap.set({ "n", "i" }, "<LeftMouse>", function()
    local mouse = vim.fn.getmousepos()
    local panel = panels[mouse.winid]
    if panel and mouse.line > 0 then
      vim.schedule(function()
        if visible(panel) and panel.tab == api.nvim_get_current_tabpage() then
          activate(panel, mouse.line)
        end
      end)
    end
    return "<LeftMouse>"
  end, { expr = true, desc = "Открыть действие Git-панели по клику" })
end

function M.root(cwd)
  local result = vim.system({ "git", "-C", cwd, "rev-parse", "--show-toplevel" }):wait()
  if result.code == 0 then
    return (result.stdout:gsub("\n$", ""))
  end
end

function M.open(win, root)
  local buf = api.nvim_win_get_buf(win)
  local panel = {
    win = win,
    buf = buf,
    root = root,
    tab = api.nvim_win_get_tabpage(win),
    staged = {},
    unstaged = {},
    rows = {},
    request = 0,
    diff_request = 0,
  }
  panels[win] = panel
  vim.bo[buf].filetype = "git-changes"
  vim.wo[win].number = false
  vim.wo[win].relativenumber = false
  vim.wo[win].signcolumn = "no"
  vim.wo[win].wrap = false
  local group = api.nvim_create_augroup("GitChanges" .. buf, {})
  api.nvim_create_autocmd({ "WinEnter", "FocusGained" }, {
    group = group,
    buffer = buf,
    callback = function()
      refresh(panel)
    end,
  })
  api.nvim_create_autocmd("BufWritePost", {
    group = group,
    callback = function(event)
      if visible(panel) and vim.startswith(api.nvim_buf_get_name(event.buf), root .. "/") then
        refresh(panel)
      end
    end,
  })
  api.nvim_create_autocmd("BufWipeout", {
    group = group,
    buffer = buf,
    once = true,
    callback = function()
      panels[win] = nil
      api.nvim_del_augroup_by_id(group)
    end,
  })
  vim.keymap.set("n", "s", function()
    change_index(panel, false)
  end, { buffer = buf, desc = "Добавить файл в индекс" })
  vim.keymap.set("n", "u", function()
    change_index(panel, true)
  end, { buffer = buf, desc = "Убрать файл из индекса" })
  vim.keymap.set("n", "<CR>", function()
    activate(panel, api.nvim_win_get_cursor(win)[1], true)
  end, { buffer = buf, desc = "Открыть действие Git-панели" })
  render(panel)
  refresh(panel)
end

return M
