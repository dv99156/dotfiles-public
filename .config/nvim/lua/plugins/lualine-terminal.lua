return {
  {
    "nvim-lualine/lualine.nvim",
    opts = function(_, opts)
      opts.options = opts.options or {}

      -- 1. Ensure "terminal" is NOT disabled in lualine
      if opts.options.disabled_filetypes and opts.options.disabled_filetypes.statusline then
        opts.options.disabled_filetypes.statusline = vim.tbl_filter(function(ft)
          return ft ~= "terminal"
        end, opts.options.disabled_filetypes.statusline)
      end

      -- 2. Throttle statusline redraws so fast terminal output doesn't spike CPU
      opts.options.refresh = {
        statusline = 500,
        tabline = 1000,
        winbar = 1000,
      }

      -- 3. Show formatted working directory in lualine_c for terminal buffers
      opts.sections = opts.sections or {}
      opts.sections.lualine_c = {
        {
          function()
            if vim.bo.buftype == "terminal" then
              local cwd = vim.b.osc7_dir or vim.fn.getcwd(0)
              return " " .. vim.fn.fnamemodify(cwd, ":~")
            end
            local path = vim.fn.expand("%:.")
            return path == "" and "[No Name]" or path
          end,
        },
      }
    end,
  },
}
