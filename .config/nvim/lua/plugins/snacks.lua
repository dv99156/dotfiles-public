-- ~/.config/nvim/lua/plugins/snacks.lua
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
    picker = {
      sources = {
        projects = {
          dev = { "~/projects", "~/repos", "~/src" },
          recent = true,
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
