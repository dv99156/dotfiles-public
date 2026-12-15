-- Options are automatically loaded before lazy.nvim startup
-- Default options that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/options.lua
-- Add any additional options here

-- Session options for persistence.nvim (excludes invalid "resize" and "sesdir", and avoids "options" clobbering live settings)
vim.opt.sessionoptions = {
  "buffers",
  "curdir",
  "folds",
  "globals",
  "help",
  "skiprtp",
  "tabpages",
  "terminal",
  "winpos",
  "winsize",
}

-- Sync unnamed register with + and * so y/p talk to the active clipboard provider
vim.opt.clipboard = "unnamedplus"

local function normalize_lines(lines)
  local out = {}
  for i, line in ipairs(lines) do
    out[i] = (line:gsub("\r$", ""))
  end
  return out
end

local state_dir = vim.fn.expand("~/.local/state/winclip")
local req_fifo = state_dir .. "/req.fifo"
local res_fifo = state_dir .. "/res.fifo"

if vim.fn.has("wsl") == 1 then
  -- 1. WSL Ubuntu: bridge directly to Windows clipboard via clip.exe and PowerShell
  vim.g.clipboard = {
    name = "WslClipboard",
    copy = {
      ["+"] = "clip.exe",
      ["*"] = "clip.exe",
    },
    paste = {
      ["+"] = 'powershell.exe -NoProfile -c [Console]::Out.Write($(Get-Clipboard -Raw).tostring().replace("`r", ""))',
      ["*"] = 'powershell.exe -NoProfile -c [Console]::Out.Write($(Get-Clipboard -Raw).tostring().replace("`r", ""))',
    },
    cache_enabled = 0,
  }
elseif vim.env.SSH_CONNECTION ~= nil or vim.fn.getftype(req_fifo) == "fifo" then
  -- 2. Remote RHEL / SSH session: OSC 52 copy + rssh_async.py FIFO paste
  local osc52 = require("vim.ui.clipboard.osc52")

  local function paste_from_fifo()
    if vim.fn.getftype(req_fifo) ~= "fifo" or vim.fn.getftype(res_fifo) ~= "fifo" then
      local fallback = normalize_lines(vim.fn.split(vim.fn.getreg(""), "\n", true))
      return { fallback, vim.fn.getregtype("") }
    end

    local cmd = string.format("timeout 0.5 sh -c 'printf \"1\\n\" > %q && cat %q'", req_fifo, res_fifo)
    local raw = vim.fn.system(cmd)
    if vim.v.shell_error == 0 then
      local normalized = raw:gsub("\r\n", "\n"):gsub("\r", "\n")
      local lines = vim.split(normalized, "\n", { plain = true })
      return { lines, "c" }
    end

    local fallback = normalize_lines(vim.fn.split(vim.fn.getreg(""), "\n", true))
    return { fallback, vim.fn.getregtype("") }
  end

  vim.g.clipboard = {
    name = "OSC52-Copy-FIFO-Paste",
    copy = {
      ["+"] = osc52.copy("+"),
      ["*"] = osc52.copy("*"),
    },
    paste = {
      ["+"] = paste_from_fifo,
      ["*"] = paste_from_fifo,
    },
    cache_enabled = 0,
  }
end
-- 3. macOS / native Linux: leave vim.g.clipboard unset so Neovim auto-detects pbcopy/wl-copy/xclip
