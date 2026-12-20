--- Floating output window for compile.nvim.
local Job = require("compile.job")

local M = {}

local HL = {
  cmd = "CompileCmd",
  info = "CompileInfo",
  warn = "CompileWarn",
  error = "CompileError",
  ok = "CompileSuccess",
  border = "CompileBorder",
  border_ok = "CompileBorderOk",
  border_err = "CompileBorderErr",
}

local state = {
  cfg = nil,
  buf = nil,
  win = nil,
  job = nil,
  run_id = 0,
  source_buf = nil,
  last_cmd = nil,
  last_cwd = nil,
  ns = vim.api.nvim_create_namespace("compile.nvim"),
  pending = {},
  flush_scheduled = false,
  raw = {},
  line_count = 1,
  started = false,
  follow = true,
  start_time = 0,
}

local function win_valid()
  return state.win ~= nil and vim.api.nvim_win_is_valid(state.win)
end

local function buf_valid()
  return state.buf ~= nil and vim.api.nvim_buf_is_valid(state.buf)
end

local function define_highlights()
  local groups = {
    CompileCmd = { link = "Title" },
    CompileInfo = { link = "DiagnosticInfo" },
    CompileWarn = { link = "DiagnosticWarn" },
    CompileError = { link = "DiagnosticError" },
    CompileSuccess = { link = "DiagnosticOk" },
    CompileBorder = { link = "FloatBorder" },
    CompileBorderOk = { link = "DiagnosticOk" },
    CompileBorderErr = { link = "DiagnosticError" },
    CompileTitle = { link = "Title" },
  }
  for name, opts in pairs(groups) do
    opts.default = true
    vim.api.nvim_set_hl(0, name, opts)
  end
end

local function geometry()
  local cfg = state.cfg.win
  local columns, lines = vim.o.columns, vim.o.lines
  local width = cfg.width
  if width <= 1 then
    width = math.floor(columns * width)
  end
  width = math.max(20, math.min(width, columns))
  local height = math.max(3, math.min(cfg.height, lines - vim.o.cmdheight - 2))
  local row = lines - vim.o.cmdheight - 1
  if vim.o.laststatus ~= 0 then
    row = row - 1 -- leave the statusline visible
  end
  local col = 0
  if cfg.anchor:find("N") then
    row = 0
  end
  if cfg.anchor:find("E") then
    col = columns - 1
  end
  return { width = width, height = height, row = row, col = col }
end

local function set_border(group)
  if not win_valid() then
    return
  end
  vim.api.nvim_set_option_value(
    "winhl",
    "FloatBorder:" .. group .. ",FloatTitle:CompileTitle",
    { win = state.win }
  )
end

local function set_title(title)
  if not win_valid() then
    return
  end
  vim.api.nvim_win_set_config(state.win, { title = title })
end

local function classify(text, kind)
  if kind == "cmd" then
    return HL.cmd
  end
  if kind == "ok" then
    return HL.ok
  end
  if kind == "error" then
    return HL.error
  end
  if kind == "warn" then
    return HL.warn
  end
  local lower = text:lower()
  if lower:find("%[info%]") or lower:match("^%s*info:") then
    return HL.info
  end
  if lower:find("warning") then
    return HL.warn
  end
  if lower:find("error") or lower:find("fatal") then
    return HL.error
  end
  return nil
end

local flush

local function append(entry)
  state.pending[#state.pending + 1] = entry
  if not state.flush_scheduled then
    state.flush_scheduled = true
    vim.schedule(flush)
  end
end

flush = function()
  state.flush_scheduled = false
  local pending = state.pending
  state.pending = {}
  if #pending == 0 or not buf_valid() then
    return
  end

  local buf = state.buf
  local texts, groups = {}, {}
  for i, entry in ipairs(pending) do
    texts[i] = entry.text
    groups[i] = classify(entry.text, entry.kind)
    state.raw[#state.raw + 1] = entry
  end

  vim.api.nvim_set_option_value("modifiable", true, { buf = buf })
  local base
  if not state.started then
    state.started = true
    base = 0
    vim.api.nvim_buf_set_lines(buf, 0, 1, false, texts)
  else
    base = state.line_count
    vim.api.nvim_buf_set_lines(buf, base, base, false, texts)
  end
  state.line_count = base + #texts
  for i, group in ipairs(groups) do
    if group then
      vim.api.nvim_buf_set_extmark(buf, state.ns, base + i - 1, 0, { line_hl_group = group })
    end
  end
  vim.api.nvim_set_option_value("modifiable", false, { buf = buf })
  vim.api.nvim_set_option_value("modified", false, { buf = buf })

  if state.cfg.auto_scroll and state.follow and win_valid() then
    vim.api.nvim_win_set_cursor(state.win, { state.line_count, 0 })
  end
end

local function clear()
  if not buf_valid() then
    return
  end
  local buf = state.buf
  vim.api.nvim_set_option_value("modifiable", true, { buf = buf })
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, {})
  vim.api.nvim_set_option_value("modifiable", false, { buf = buf })
  vim.api.nvim_buf_clear_namespace(buf, state.ns, 0, -1)
  state.line_count = 1
  state.started = false
  state.raw = {}
  state.pending = {}
  state.follow = true
end

local function parse_error(line)
  local file, lnum, col, text
  -- file:line:col: message
  file, lnum, col, text = line:match("^(.-):(%d+):(%d+):%s*(.*)$")
  if not file then
    -- file:line,col: message (Jai)
    file, lnum, col, text = line:match("^(.-):(%d+),(%d+):%s*(.*)$")
  end
  if not file then
    -- file(line:col): message (Odin, ...) or file(line:col) message
    file, lnum, col, text = line:match("^(.-)%((%d+):(%d+)%):?%s*(.*)$")
  end
  if not file then
    -- file:line: message
    file, lnum, text = line:match("^(.-):(%d+):%s*(.*)$")
    col = 0
  end
  if not file then
    -- file(line): message or file(line) message
    file, lnum, text = line:match("^(.-)%((%d+)%):?%s*(.*)$")
    col = 0
  end
  if not file or file == "" then
    return nil
  end
  local severity = "E"
  if (text or ""):lower():find("warning", 1, true) then
    severity = "W"
  end
  return file, tonumber(lnum), tonumber(col) or 0, text or "", severity
end

local function resolve_file(file)
  if file:sub(1, 1) == "/" then
    return file
  end
  local candidate = vim.fs.normalize((state.last_cwd or vim.fn.getcwd()) .. "/" .. file)
  if vim.fn.filereadable(candidate) == 1 then
    return candidate
  end
  return file
end

local function fill_qflist()
  local items = {}
  for _, entry in ipairs(state.raw) do
    if entry.kind == "stdout" or entry.kind == "stderr" then
      local file, lnum, col, text, severity = parse_error(entry.text)
      if file then
        file = resolve_file(file)
        if vim.fn.filereadable(file) == 1 then
          items[#items + 1] = { filename = file, lnum = lnum, col = col, text = text, type = severity }
        end
      end
    end
  end
  vim.fn.setqflist({}, "r", { title = "Compile", items = items })
end

local function find_target_window()
  local tab = vim.api.nvim_get_current_tabpage()
  local windows = vim.api.nvim_tabpage_list_wins(tab)
  if state.source_buf and vim.api.nvim_buf_is_valid(state.source_buf) then
    for _, win in ipairs(windows) do
      if vim.api.nvim_win_get_buf(win) == state.source_buf and vim.api.nvim_win_get_config(win).relative == "" then
        return win
      end
    end
  end
  for _, win in ipairs(windows) do
    if vim.api.nvim_win_get_config(win).relative == "" and win ~= state.win then
      return win
    end
  end
  return nil
end

local function set_buffer_keymaps(buf)
  vim.keymap.set("n", "q", function() M.close() end, { buffer = buf, nowait = true, desc = "Close compile output" })
  vim.keymap.set("n", "r", function() M.rerun() end, { buffer = buf, nowait = true, desc = "Rerun compile command" })
  vim.keymap.set("n", "<C-c>", function() M.cancel() end, { buffer = buf, nowait = true, desc = "Cancel compile" })
  vim.keymap.set("n", "<CR>", function() M.goto_error() end, { buffer = buf, nowait = true, desc = "Jump to error" })

  vim.api.nvim_create_autocmd("CursorMoved", {
    buffer = buf,
    callback = function()
      if not win_valid() or vim.api.nvim_win_get_buf(state.win) ~= buf then
        return
      end
      local row = vim.api.nvim_win_get_cursor(state.win)[1]
      state.follow = row >= vim.api.nvim_buf_line_count(buf)
    end,
  })
end

local function ensure_window()
  if not buf_valid() then
    local buf = vim.api.nvim_create_buf(false, true)
    state.buf = buf
    vim.api.nvim_set_option_value("buftype", "nofile", { buf = buf })
    vim.api.nvim_set_option_value("bufhidden", "hide", { buf = buf })
    vim.api.nvim_set_option_value("swapfile", false, { buf = buf })
    vim.api.nvim_set_option_value("modifiable", false, { buf = buf })
    vim.api.nvim_set_option_value("filetype", "compile", { buf = buf })
    pcall(vim.api.nvim_buf_set_name, buf, "compile://output")
    set_buffer_keymaps(buf)
    state.line_count = 1
    state.started = false
  end

  local current_tab = vim.api.nvim_get_current_tabpage()
  if win_valid() and vim.api.nvim_win_get_tabpage(state.win) == current_tab then
    return
  end
  if win_valid() then
    vim.api.nvim_win_close(state.win, true)
    state.win = nil
  end

  local g = geometry()
  local cfg = state.cfg.win
  state.win = vim.api.nvim_open_win(state.buf, cfg.focus == true, {
    relative = "editor",
    anchor = cfg.anchor,
    row = g.row,
    col = g.col,
    width = g.width,
    height = g.height,
    style = "minimal",
    border = cfg.border,
    title = cfg.title,
    title_pos = cfg.title_pos,
    zindex = cfg.zindex,
  })
  vim.api.nvim_set_option_value("wrap", false, { win = state.win })
  vim.api.nvim_set_option_value("scrolloff", 0, { win = state.win })
  set_border(HL.border)
end

--- Run `cmd` in the output window.
---@param cmd string|string[]
---@param opts { cwd?: string }|nil
function M.run(cmd, opts)
  if not state.cfg then
    error("compile.nvim: setup() must be called first")
  end
  opts = opts or {}

  local current = vim.api.nvim_get_current_buf()
  if current ~= state.buf then
    state.source_buf = current
  end

  ensure_window()
  if state.job then
    state.job:stop()
  end
  state.run_id = state.run_id + 1
  local run_id = state.run_id

  clear()
  state.last_cmd = cmd
  state.last_cwd = opts.cwd or vim.fn.getcwd()
  state.start_time = vim.uv.hrtime()

  local display = type(cmd) == "table" and table.concat(cmd, " ") or cmd
  append({ text = "CMD: " .. display, kind = "cmd" })
  set_title(state.cfg.win.title)
  set_border(HL.border)

  local job = Job.new({
    cmd = cmd,
    cwd = state.last_cwd,
    on_output = function(stream, lines)
      for _, line in ipairs(lines) do
        append({ text = line, kind = stream })
      end
    end,
    on_exit = function(code, cancelled)
      if run_id ~= state.run_id then
        return
      end
      state.job = nil
      local elapsed = (vim.uv.hrtime() - state.start_time) / 1e9
      local summary
      if cancelled then
        summary = ("[cancelled after %.2fs]"):format(elapsed)
        append({ text = summary, kind = "warn" })
        set_title(state.cfg.win.title)
        set_border(HL.border)
      elseif code == 0 then
        summary = ("[exit 0 in %.2fs]"):format(elapsed)
        append({ text = summary, kind = "ok" })
        set_title(" Run ✓ ")
        set_border(HL.border_ok)
      else
        summary = ("[exit %d in %.2fs]"):format(code, elapsed)
        append({ text = summary, kind = "error" })
        set_title(" Run ✗ ")
        set_border(HL.border_err)
      end
      if state.cfg.qflist then
        fill_qflist()
      end
      if state.cfg.notify then
        vim.notify("compile: " .. summary, (code == 0 and not cancelled) and vim.log.levels.INFO or vim.log.levels.ERROR)
      end
      if code == 0 and not cancelled and state.cfg.close_on_success then
        M.close()
      end
    end,
  })
  state.job = job
  local id = job:start()
  if type(id) ~= "number" or id <= 0 then
    state.job = nil
    append({ text = "[failed to start command]", kind = "error" })
    set_title(" Run ✗ ")
    set_border(HL.border_err)
  end
end

--- Rerun the last command, without prompting.
function M.rerun()
  if not state.last_cmd then
    vim.notify("compile.nvim: nothing to rerun", vim.log.levels.WARN)
    return
  end
  M.run(state.last_cmd, { cwd = state.last_cwd })
end

--- Stop the running job, if any.
function M.cancel()
  if state.job and state.job:is_running() then
    state.job:stop()
    set_title(state.cfg.win.title)
    set_border(HL.border)
  end
end

--- Close the output window (and stop a running job).
function M.close()
  state.run_id = state.run_id + 1
  if state.job then
    state.job:stop()
    state.job = nil
  end
  if win_valid() then
    vim.api.nvim_win_close(state.win, true)
  end
  state.win = nil
  if buf_valid() then
    pcall(vim.api.nvim_buf_delete, state.buf, { force = true })
  end
  state.buf = nil
  state.line_count = 1
  state.started = false
  state.raw = {}
  state.pending = {}
end

--- Jump to the file:line under the cursor in the output window.
function M.goto_error()
  if not win_valid() or not buf_valid() then
    return
  end
  local row = vim.api.nvim_win_get_cursor(state.win)[1]
  local line = vim.api.nvim_buf_get_lines(state.buf, row - 1, row, false)[1] or ""
  local file, lnum, col = parse_error(line)
  if not file then
    vim.notify("compile.nvim: no error on this line", vim.log.levels.WARN)
    return
  end
  file = resolve_file(file)
  if vim.fn.filereadable(file) ~= 1 then
    vim.notify("compile.nvim: cannot read " .. file, vim.log.levels.WARN)
    return
  end
  local target = find_target_window()
  if not target then
    return
  end
  vim.api.nvim_set_current_win(target)
  vim.cmd.edit(vim.fn.fnameescape(file))
  local last = vim.api.nvim_buf_line_count(0)
  vim.api.nvim_win_set_cursor(0, { math.min(lnum or 1, last), math.max((col or 1) - 1, 0) })
end

--- Keep the window glued to its corner after a resize.
function M.resize()
  if not win_valid() then
    return
  end
  local g = geometry()
  vim.api.nvim_win_set_config(state.win, {
    relative = "editor",
    anchor = state.cfg.win.anchor,
    row = g.row,
    col = g.col,
    width = g.width,
    height = g.height,
  })
end

---@param cfg table
function M.setup(cfg)
  state.cfg = cfg
  define_highlights()
  local group = vim.api.nvim_create_augroup("CompileNvim", { clear = true })
  vim.api.nvim_create_autocmd("VimResized", {
    group = group,
    callback = function()
      M.resize()
    end,
  })
  vim.api.nvim_create_autocmd("OptionSet", {
    group = group,
    pattern = { "cmdheight", "columns", "lines" },
    callback = function()
      M.resize()
    end,
  })
  vim.api.nvim_create_autocmd("ColorScheme", {
    group = group,
    callback = define_highlights,
  })
end

---@param buf integer
---@return boolean
function M.is_output(buf)
  return state.buf ~= nil and buf == state.buf
end

--- The buffer that was focused when the output window was opened.
---@return integer|nil
function M.source_buffer()
  if state.source_buf and vim.api.nvim_buf_is_valid(state.source_buf) then
    return state.source_buf
  end
  return nil
end

--- The output buffer, mainly useful for tests.
---@return integer|nil
function M.buffer()
  return state.buf
end

return M
