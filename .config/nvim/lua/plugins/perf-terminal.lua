return {
  -- Throttle lualine refresh intervals (default is 100ms in newer versions, or event-driven)
  {
    "nvim-lualine/lualine.nvim",
    opts = function(_, opts)
      opts.options = opts.options or {}
      opts.options.refresh = {
        statusline = 500,
        tabline = 1000,
        winbar = 1000,
      }
      -- Disable lualine entirely inside terminal buffers
      opts.options.disabled_filetypes = opts.options.disabled_filetypes or {}
      opts.options.disabled_filetypes.statusline = opts.options.disabled_filetypes.statusline or {}
      table.insert(opts.options.disabled_filetypes.statusline, "terminal")
    end,
  },

  -- Prevent snacks.nvim or indent-blankline guides from scanning terminal buffers
  {
    "folke/snacks.nvim",
    opts = {
      indent = {
        filter = function(buf)
          return vim.bo[buf].buftype ~= "terminal"
        end,
      },
      scope = {
        filter = function(buf)
          return vim.bo[buf].buftype ~= "terminal"
        end,
      },
    },
  },
}
