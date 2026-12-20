--- compile.nvim: a non-intrusive compile window for Neovim.
local config = require("compile.config")
local detect = require("compile.detect")
local history = require("compile.history")
local ui = require("compile.ui")

local M = {}

--- Latest merged configuration.
M.config = nil

local function source_buffer()
  local current = vim.api.nvim_get_current_buf()
  if ui.is_output(current) then
    return ui.source_buffer() or current
  end
  return current
end

--- Prompt for a command and run it.
---
--- The prompt is pre-filled with the last command used for this project, or
--- with the detected one if there is no history yet.
function M.compile()
  if not M.config then
    vim.notify("compile.nvim: setup() must be called first", vim.log.levels.ERROR)
    return
  end
  local buf = source_buffer()
  local detected = detect.detect(buf, M.config)
  local default = history.get(detected.root) or detected.cmd
  local inputCallback = vim.ui.input

  if M.config.inputCallback then
    inputCallback = M.config.inputCallback
  end

  inputCallback({ prompt = "Compile command: ", default = default }, function(input)
    if input == nil then
      return
    end
    input = vim.trim(input)
    if input == "" then
      return
    end
    history.set(detected.root, input)
    ui.run(input, { cwd = detected.cwd })
  end)
end

--- Run the last command for this project without prompting.
function M.recompile()
  if not M.config then
    vim.notify("compile.nvim: setup() must be called first", vim.log.levels.ERROR)
    return
  end
  local buf = source_buffer()
  local detected = detect.detect(buf, M.config)
  local command = history.get(detected.root)
  if not command then
    vim.notify("compile.nvim: no previous command for " .. detected.root, vim.log.levels.WARN)
    return
  end
  ui.run(command, { cwd = detected.cwd })
end

--- Rerun the last command without prompting.
function M.rerun()
  ui.rerun()
end

--- Cancel the running compile.
function M.cancel()
  ui.cancel()
end

--- Close the compile output window.
function M.close()
  ui.close()
end

---@param opts table|nil
function M.setup(opts)
  M.config = config.merge(opts)
  ui.setup(M.config)

  vim.api.nvim_create_user_command("Compile", function()
    M.compile()
  end, { desc = "Compile (prompts for the command)" })
  vim.api.nvim_create_user_command("Recompile", function()
    M.recompile()
  end, { desc = "Rerun the last compile command" })
  vim.api.nvim_create_user_command("CompileCancel", function()
    M.cancel()
  end, { desc = "Cancel the running compile" })
  vim.api.nvim_create_user_command("CompileClose", function()
    M.close()
  end, { desc = "Close the compile output window" })

  local keymaps = M.config.keymaps or {}
  if keymaps.compile then
    vim.keymap.set("n", keymaps.compile, M.compile, { desc = "Compile" })
  end
  if keymaps.recompile then
    vim.keymap.set("n", keymaps.recompile, M.recompile, { desc = "Rerun the last compile command" })
  end
  if keymaps.close then
    vim.keymap.set("n", keymaps.close, M.close, { desc = "Close compile output" })
  end
  if keymaps.cancel then
    vim.keymap.set("n", keymaps.cancel, M.cancel, { desc = "Cancel compile" })
  end
end

return M
