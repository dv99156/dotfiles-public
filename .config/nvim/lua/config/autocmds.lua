-- Autocmds are automatically loaded on the VeryLazy event
-- Default autocmds that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/autocmds.lua
--
-- Add any additional autocmds here
-- with `vim.api.nvim_create_autocmd`
--
-- Or remove existing autocmds by their group name (which is prefixed with `lazyvim_` for the defaults)
-- e.g. vim.api.nvim_del_augroup_by_name("lazyvim_wrap_spell")
local interactive_shell = vim.env.SHELL or "/usr/bin/zsh"
-- Or use your portable Zsh wrapper if preferred:
-- local interactive_shell = vim.fn.expand("~/zsh-portable/bin/zsh-env")

vim.api.nvim_create_autocmd("TermOpen", {
  group = vim.api.nvim_create_augroup("force_default_shell_term", { clear = true }),
  pattern = "term://*//bin/sh",
  callback = function(ev)
    -- Only replace bare :terminal / nvim +terminal buffers (not :! or plugin jobs)
    local bufname = vim.api.nvim_buf_get_name(ev.buf)
    if bufname:match(":/bin/sh$") then
      vim.schedule(function()
        if vim.api.nvim_buf_is_valid(ev.buf) then
          vim.cmd("enew | bwipeout! " .. ev.buf)
          vim.fn.termopen(interactive_shell)
          vim.cmd("startinsert")
        end
      end)
    end
  end,
})
