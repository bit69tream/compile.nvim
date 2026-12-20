--- Find the build command for a buffer.
local M = {}

local function buffer_dir(buf)
  local name = vim.api.nvim_buf_get_name(buf)
  if name == "" then
    return vim.fn.getcwd()
  end
  if vim.fn.isdirectory(name) == 1 then
    return name
  end
  return vim.fn.fnamemodify(name, ":p:h")
end

local function marker_names(cfg)
  local markers = { ".git", ".compile.json" }
  for _, entry in ipairs(cfg.project_commands) do
    markers[#markers + 1] = entry.marker
  end
  return markers
end

---@param root string
---@return { cmd: string, cwd: string, source: string }|nil
local function read_override(root)
  local path = root .. "/.compile.json"
  if vim.fn.filereadable(path) ~= 1 then
    return nil
  end
  local ok, data = pcall(function()
    return vim.json.decode(table.concat(vim.fn.readfile(path), "\n"))
  end)
  if not ok or type(data) ~= "table" then
    vim.notify("compile.nvim: invalid " .. path, vim.log.levels.WARN)
    return nil
  end
  local cmd = data.cmd
  if type(cmd) == "table" then
    cmd = table.concat(cmd, " ")
  end
  if type(cmd) ~= "string" or cmd == "" then
    return nil
  end
  local cwd = root
  if type(data.cwd) == "string" and data.cwd ~= "" then
    cwd = vim.fs.normalize(root .. "/" .. data.cwd)
  end
  return { cmd = cmd, cwd = cwd, source = "override" }
end

local function filetype_command(cfg, buf, dir)
  local ft = vim.bo[buf].filetype
  local template = cfg.filetype_commands[ft]
  if not template then
    return nil
  end
  local file = vim.api.nvim_buf_get_name(buf)
  if file == "" then
    return nil
  end
  local ctx = {
    buf = buf,
    file = file,
    stem = vim.fn.fnamemodify(file, ":t:r"),
    dir = dir,
    ft = ft,
  }
  local cmd = type(template) == "function" and template(ctx) or template
  if type(cmd) ~= "string" or cmd == "" then
    return nil
  end
  return { cmd = cmd, cwd = dir, source = "filetype" }
end

--- Detect the command for `buf`.
---@param buf integer
---@param cfg table
---@return { cmd: string, cwd: string, root: string, source: string }
function M.detect(buf, cfg)
  local dir = buffer_dir(buf)
  local root = vim.fs.root(dir, marker_names(cfg)) or dir

  local override = read_override(root)
  if override then
    override.root = root
    return override
  end

  local buffer_override = vim.b[buf].compile_cmd
  if type(buffer_override) == "string" and buffer_override ~= "" then
    return { cmd = buffer_override, cwd = root, root = root, source = "buffer" }
  end

  for _, entry in ipairs(cfg.project_commands) do
    local path = root .. "/" .. entry.marker
    if vim.fn.filereadable(path) == 1 or vim.fn.isdirectory(path) == 1 then
      local cmd = type(entry.cmd) == "function" and entry.cmd(root, buf) or entry.cmd
      if type(cmd) == "string" and cmd ~= "" then
        return { cmd = cmd, cwd = root, root = root, source = "project" }
      end
    end
  end

  local by_ft = filetype_command(cfg, buf, dir)
  if by_ft then
    by_ft.root = root
    return by_ft
  end

  return { cmd = "", cwd = root, root = root, source = "none" }
end

return M
