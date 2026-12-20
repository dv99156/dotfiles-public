-- Colors come from ~/.config/colors/palette.json, shared with bat (see config/bat_theme.lua)
local function read_palette()
  local path = (vim.env.XDG_CONFIG_HOME or vim.fn.expand("~/.config")) .. "/colors/palette.json"
  local ok, palette = pcall(function()
    return vim.json.decode(table.concat(vim.fn.readfile(path), "\n"))
  end)
  return ok and palette or {}
end

local palette = read_palette()

return {
  {
    "folke/tokyonight.nvim",
    lazy = false,
    priority = 1000,
    opts = {
      style = palette.style or "night",
      transparent = false,
      terminal_colors = true,
      on_colors = function(colors)
        for name, value in pairs(palette.colors or {}) do
          colors[name] = value
        end
      end,
    },
  },
  {
    "LazyVim/LazyVim",
    opts = {
      colorscheme = "tokyonight-" .. (palette.style or "night"),
    },
  },
}
