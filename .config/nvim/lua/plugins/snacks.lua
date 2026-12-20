return {
  "folke/snacks.nvim",
  init = function()
    vim.api.nvim_create_autocmd("User", {
      pattern = "VeryLazy",
      once = true,
      callback = function()
        local orig_blend = Snacks.util.blend
        Snacks.util.blend = function(fg, bg, alpha)
          fg = fg or Snacks.util.color("Normal", "fg") or "#c0caf5"
          bg = bg or Snacks.util.color("Normal", "bg") or "#1a1b26"
          return orig_blend(fg, bg, alpha)
        end
      end,
    })
  end,
  opts = {
    -- Keep indent guides and scope scanning out of terminal buffers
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
    picker = {
      enabled = true,
      sources = {
        projects = {
          dev = { "~/projects", "~/code", "~/work", "~/dotfiles-public" },
          patterns = { ".git", "go.mod", "Cargo.toml", "pyproject.toml", "package.json", "Makefile" },
          recent = true,
          confirm = function(picker, item)
            picker:close()
            if not item or not item.file then
              return
            end

            local persistence = require("persistence")
            local new_cwd = vim.fn.isdirectory(item.file) == 1 and vim.fn.fnamemodify(item.file, ":p"):gsub("/$", "")
              or vim.fn.fnamemodify(item.file, ":p:h")

            -- 1. Write modified files and save the outgoing project's session
            vim.cmd("silent! wall")
            local listed = vim.fn.getbufinfo({ buflisted = 1 })
            if #listed > 0 and not (#listed == 1 and listed[1].name == "") then
              persistence.save()
            end

            -- 2. Close normal file buffers from the old project (keeps running terminals alive)
            vim.cmd("tabonly")
            for _, buf in ipairs(vim.api.nvim_list_bufs()) do
              if vim.api.nvim_buf_is_valid(buf) and vim.bo[buf].buflisted and vim.bo[buf].buftype == "" then
                vim.api.nvim_buf_delete(buf, { force = false })
              end
            end

            -- 3. Switch to the target project directory and restore its saved session
            vim.cmd("cd " .. vim.fn.fnameescape(new_cwd))
            persistence.load()
          end,
        },
        explorer = {
          hidden = true,
          ignored = true,
          follow_file = true,
        },
      },
    },
  },
}
