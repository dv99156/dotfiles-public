-- bootstrap lazy.nvim, LazyVim and your plugins
require("config.lazy")
-- In init.lua
vim.opt.termguicolors = true
local function set_transparent_bg()
  local groups = { "Normal", "NormalNC", "NormalFloat", "SignColumn", "EndOfBuffer" }
  for _, group in ipairs(groups) do
    vim.api.nvim_set_hl(0, group, { bg = "none", ctermbg = "none" })
  end
end

set_transparent_bg()
vim.api.nvim_create_autocmd("ColorScheme", {
  callback = set_transparent_bg,
})
vim.keymap.set("n", "<C-w>J", function()
  if vim.fn.tabpagenr("$") == 1 then
    return
  end
  local buf = vim.api.nvim_get_current_buf()
  vim.cmd("tabclose | vsplit | buffer " .. buf)
end, { desc = "Move current tab into split on previous tab" })

vim.api.nvim_create_autocmd("TermOpen", {
  callback = function()
    vim.opt_local.scrollback = 100000
  end,
})
local zoomed = false
local restore_cmd = nil

vim.keymap.set({ "n", "t" }, "<C-w>z", function()
  if vim.bo.buftype == "terminal" then
    vim.cmd("stopinsert")
  end
  if zoomed then
    if restore_cmd then
      vim.cmd(restore_cmd)
    end
    zoomed = false
  else
    restore_cmd = vim.fn.winrestcmd()
    vim.cmd("wincmd _ | wincmd |")
    zoomed = true
  end
end, { desc = "Toggle pane zoom" })
if vim.loader then
  vim.loader.enable(false)
end
