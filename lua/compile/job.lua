--- Small async job wrapper used by compile.nvim.
---
--- `on_output(stream, lines)` is called from a fast event context, so it must
--- only do cheap work (queueing, `vim.schedule`, ...).
--- `on_exit(code, cancelled)` is called on the main loop.
local Job = {}
Job.__index = Job

---@param opts { cmd: string|string[], cwd: string, on_output: fun(stream: string, lines: string[]), on_exit: fun(code: integer, cancelled: boolean) }
---@return table
function Job.new(opts)
  return setmetatable({
    cmd = opts.cmd,
    cwd = opts.cwd,
    on_output = opts.on_output or function() end,
    on_exit = opts.on_exit or function() end,
    partial = { stdout = "", stderr = "" },
    id = nil,
    cancelled = false,
  }, Job)
end

--- Drop trailing CRs, honor in-place `\r` rewrites and strip ANSI escapes.
local function clean(line)
  line = line:gsub("\27%[[%d;?]*%a", "")
  line = line:gsub("\r$", "")
  line = line:gsub("^.*\r", "")
  return line
end

function Job:_handle(stream, data)
  if not data or #data == 0 then
    return
  end
  local lines = {}
  local partial = self.partial[stream]
  for i, chunk in ipairs(data) do
    if i == 1 and partial ~= "" then
      chunk = partial .. chunk
    end
    lines[#lines + 1] = chunk
  end
  self.partial[stream] = table.remove(lines) or ""
  for i = 1, #lines do
    lines[i] = clean(lines[i])
  end
  if #lines > 0 then
    self.on_output(stream, lines)
  end
end

--- Start the job.
---@return integer|nil job id, or nil (with the raw jobstart result) on failure
function Job:start()
  if self.id then
    return self.id
  end
  local id = vim.fn.jobstart(self.cmd, {
    cwd = self.cwd,
    stdout_buffered = false,
    stderr_buffered = false,
    on_stdout = function(_, data)
      self:_handle("stdout", data)
    end,
    on_stderr = function(_, data)
      self:_handle("stderr", data)
    end,
    on_exit = function(_, code)
      for _, stream in ipairs({ "stdout", "stderr" }) do
        local rest = self.partial[stream]
        self.partial[stream] = ""
        if rest ~= "" then
          self.on_output(stream, { clean(rest) })
        end
      end
      local cancelled = self.cancelled
      vim.schedule(function()
        self.id = nil
        self.on_exit(code, cancelled)
      end)
    end,
  })
  if not id or id <= 0 then
    return nil
  end
  self.id = id
  return id
end

--- Stop the job. Its `on_exit` still runs, with `cancelled == true`.
---@return boolean stopped
function Job:stop()
  if not self.id then
    return false
  end
  self.cancelled = true
  pcall(vim.fn.jobstop, self.id)
  return true
end

function Job:is_running()
  return self.id ~= nil
end

return { new = Job.new }
