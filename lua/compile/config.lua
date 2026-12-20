--- Default options for compile.nvim.
local M = {}

M.defaults = {
  win = {
    anchor = "SE", -- bottom-right corner
    width = 0.5, -- fraction of columns when <= 1, otherwise absolute
    height = 12,
    border = "single",
    title = " Run ",
    title_pos = "right",
    focus = false, -- do not steal focus when the window opens
    zindex = 60,
  },
  auto_scroll = true,
  close_on_success = false,
  notify = false,
  qflist = true,
  inputCallback = nil,
  keymaps = {
    compile = nil,
    recompile = nil,
    close = nil,
    cancel = nil,
  },
  -- Checked in order, first match wins. `cmd` may be a string or a function
  -- receiving (root, bufnr) and returning a string or nil.
  project_commands = {
    { marker = "build.jai", cmd = "jai build.jai" },
    { marker = "first.jai", cmd = "jai first.jai" },
    { marker = "ols.json", cmd = "odin run ." },
    { marker = "Makefile", cmd = "make" },
    {
      marker = "CMakeLists.txt",
      cmd = function(root)
        if vim.fn.isdirectory(root .. "/build") == 1 then
          return "cmake --build build"
        end
        return "cmake -S . -B build && cmake --build build"
      end,
    },
    { marker = "Cargo.toml", cmd = "cargo build" },
    { marker = "go.mod", cmd = "go build ./..." },
    { marker = "build.zig", cmd = "zig build" },
    { marker = "meson.build", cmd = "meson compile -C build" },
    {
      marker = "package.json",
      cmd = function(root)
        local ok, data = pcall(function()
          return vim.json.decode(table.concat(vim.fn.readfile(root .. "/package.json"), "\n"))
        end)
        if not ok or type(data) ~= "table" or type(data.scripts) ~= "table" then
          return nil
        end
        if data.scripts.build then
          return "npm run build"
        end
        if data.scripts.test then
          return "npm test"
        end
        return nil
      end,
    },
    { marker = "SConstruct", cmd = "scons" },
    { marker = "Justfile", cmd = "just" },
    { marker = "justfile", cmd = "just" },
  },
  -- Fallbacks for single-file projects.
  -- Each value may be a string or a function receiving a context table:
  -- { buf, file, stem, dir, ft }.
  filetype_commands = {
    c = function(ctx)
      return ("cc -o %s %s"):format(vim.fn.shellescape(ctx.stem), vim.fn.shellescape(ctx.file))
    end,
    cpp = function(ctx)
      return ("c++ -o %s %s"):format(vim.fn.shellescape(ctx.stem), vim.fn.shellescape(ctx.file))
    end,
    jai = function(ctx)
      return "jai " .. vim.fn.shellescape(ctx.file)
    end,
    odin = "odin run .",
  },
}

--- Merge user options over the defaults.
--- `win` and `keymaps` are merged key by key, everything else replaces
--- the corresponding default (so a custom `project_commands` list is used
--- as-is instead of being mixed with the built-in one).
---@param opts table|nil
---@return table
function M.merge(opts)
  local cfg = vim.tbl_deep_extend("force", {}, M.defaults)
  for key, value in pairs(opts or {}) do
    if key == "win" or key == "keymaps" then
      cfg[key] = vim.tbl_deep_extend("force", cfg[key], value)
    else
      cfg[key] = value
    end
  end
  return cfg
end

return M
