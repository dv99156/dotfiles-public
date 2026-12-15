return {
  "folke/persistence.nvim",
  event = "BufReadPre",
  init = function()
    -- Set early so any plugin inspecting sessionoptions during startup sees the full list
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
  end,
  opts = {
    dir = vim.fn.stdpath("state") .. "/sessions/",
    need = 1, -- minimum number of file buffers that need to be open to save
    branch = true, -- use git branch to save session
    options = {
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
    },
  },
  config = function(_, opts)
    local persistence = require("persistence")
    persistence.setup(opts)

    -- Guard session saves during project switching so old project buffers don't overwrite the target project
    local group = vim.api.nvim_create_augroup("UserPersistenceProjectGuard", { clear = true })
    vim.api.nvim_create_autocmd("User", {
      group = group,
      pattern = "PersistenceSavePre",
      callback = function()
        if vim.g.switching_project then
          return
        end
        -- Close invalid or unloaded buffers before saving the session
        for _, buf in ipairs(vim.api.nvim_list_bufs()) do
          if vim.api.nvim_buf_is_valid(buf) and vim.bo[buf].buftype == "" and vim.api.nvim_buf_get_name(buf) == "" then
            pcall(vim.api.nvim_buf_delete, buf, { force = true })
          end
        end
      end,
    })
  end,
  keys = {
    {
      "<leader>qs",
      function()
        require("persistence").load()
      end,
      desc = "Restore Session",
    },
    {
      "<leader>qS",
      function()
        require("persistence").select()
      end,
      desc = "Select Session",
    },
    {
      "<leader>ql",
      function()
        require("persistence").load({ last = true })
      end,
      desc = "Restore Last Session",
    },
    {
      "<leader>qd",
      function()
        require("persistence").stop()
      end,
      desc = "Don't Save Current Session",
    },
    {
      "<leader>qr",
      function()
        require("persistence").save()
        vim.cmd("wall")
        vim.cmd("cq 42")
      end,
      desc = "Save & Restart Neovim (Exit 42)",
    },
  },
}
