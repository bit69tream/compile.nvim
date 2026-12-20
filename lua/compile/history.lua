--- Per-project memory of the last compile command.
---
--- Stored in `stdpath("state")/compile.nvim/history.json` so the suggestion
--- survives Neovim restarts.
local M = {}

local cache = nil

local function file()
  return vim.fs.joinpath(vim.fn.stdpath("state"), "compile.nvim", "history.json")
end

local function load()
  if cache then
    return cache
  end
  cache = {}
  local path = file()
  if vim.fn.filereadable(path) == 1 then
    local ok, data = pcall(function()
      return vim.json.decode(table.concat(vim.fn.readfile(path), "\n"))
    end)
    if ok and type(data) == "table" then
      cache = data
    end
  end
  return cache
end

---@param key string Project root.
---@return string|nil
function M.get(key)
  local value = load()[key]
  if type(value) == "string" and value ~= "" then
    return value
  end
  return nil
end

---@param key string Project root.
---@param command string
function M.set(key, command)
  if type(key) ~= "string" or key == "" or type(command) ~= "string" or command == "" then
    return
  end
  local data = load()
  data[key] = command
  local path = file()
  vim.fn.mkdir(vim.fn.fnamemodify(path, ":h"), "p")
  local ok, encoded = pcall(vim.json.encode, data)
  if ok then
    pcall(vim.fn.writefile, { encoded }, path)
  end
end

return M
