-- Generate bat's theme from Neovim's live highlight groups, so `bat` colors code the way Neovim does.
-- TextMate scopes (what bat's syntaxes emit) are mapped onto the Tree-sitter groups Neovim uses:
-- broad hand-written rules below, plus rules learned from a corpus in config/bat_scopes.lua.
local M = {}

M.path = (vim.env.XDG_CONFIG_HOME or vim.fn.expand("~/.config")) .. "/bat/themes/nvim.tmTheme"

-- { TextMate scope selector, Neovim highlight group }
local scopes = {
  { "comment, punctuation.definition.comment", "@comment" },
  { "comment.block.documentation", "@comment.documentation" },
  { "string, punctuation.definition.string", "@string" },
  { "constant.character.escape", "@string.escape" },
  { "string.regexp", "@string.regexp" },
  { "constant.other.symbol", "@string.special.symbol" },
  { "constant.numeric", "@number" },
  { "constant.language.boolean", "@boolean" },
  { "constant, variable.other.constant", "@constant" },
  { "constant.language, support.constant", "@constant.builtin" },
  { "keyword, storage, storage.type, storage.modifier", "@keyword" },
  { "storage.type.function, keyword.declaration.function", "@keyword.function" },
  { "keyword.control.conditional, keyword.control.if, keyword.control.else", "@keyword.conditional" },
  { "keyword.control.loop, keyword.control.for, keyword.control.while", "@keyword.repeat" },
  { "keyword.control.flow, keyword.control.return", "@keyword.return" },
  { "keyword.control.import, keyword.control.export, keyword.control.from", "@keyword.import" },
  { "keyword.control.exception, keyword.control.trycatch", "@keyword.exception" },
  { "keyword.operator", "@operator" },
  { "keyword.operator.word, keyword.operator.logical.python, keyword.operator.new", "@keyword.operator" },
  { "entity.name.function, support.function, meta.function-call variable.function", "@function" },
  { "meta.function-call entity.name.function, variable.function", "@function.call" },
  { "support.function.builtin, support.function.builtin.shell", "@function.builtin" },
  { "entity.name.function.method, meta.method-call entity.name.function", "@function.method" },
  { "entity.name.function.decorator, meta.decorator, punctuation.decorator", "@attribute" },
  { "entity.name.type, entity.name.class, entity.other.inherited-class, support.class, support.type", "@type" },
  { "support.type.builtin, storage.type.primitive, support.type.primitive", "@type.builtin" },
  { "entity.name.namespace, entity.name.module, support.module", "@module" },
  { "variable", "@variable" },
  { "variable.parameter", "@variable.parameter" },
  { "variable.language", "@variable.builtin" },
  { "variable.other.member, variable.other.property, meta.property", "@variable.member" },
  { "support.type.property-name, meta.mapping.key string, entity.name.tag.yaml", "@property" },
  { "entity.name.tag", "@tag" },
  { "entity.other.attribute-name", "@tag.attribute" },
  { "punctuation", "@punctuation.delimiter" },
  { "punctuation.section, punctuation.bracket, meta.brace", "@punctuation.bracket" },
  { "punctuation.definition.template-expression, punctuation.section.embedded", "@punctuation.special" },
  { "punctuation.definition.variable", "@punctuation.special" },
  { "markup.heading, entity.name.section", "@markup.heading" },
  { "markup.bold", "@markup.strong" },
  { "markup.italic", "@markup.italic" },
  { "markup.strikethrough", "@markup.strikethrough" },
  { "markup.underline.link, markup.link, string.other.link", "@markup.link.url" },
  { "markup.raw, markup.inline.raw", "@markup.raw" },
  { "markup.quote", "@markup.quote" },
  { "markup.list punctuation.definition.list", "@markup.list" },
  { "markup.inserted", "Added" },
  { "markup.deleted", "Removed" },
  { "markup.changed", "Changed" },
  { "meta.diff.header, meta.diff.range", "diffFile" },
  { "invalid", "Error" },
}

-- Resolve a group the way the Tree-sitter highlighter does: @a.b.c falls back to @a.b, then @a
local function hl(name)
  local h = {}
  while name do
    h = vim.api.nvim_get_hl(0, { name = name, link = false })
    if h.fg or h.bg or h.italic or h.bold then
      break
    end
    name = name:match("^(.*)%.[^.]+$")
  end
  local function hex(v)
    return v and string.format("#%06x", v) or nil
  end
  return { fg = hex(h.fg), bg = hex(h.bg), italic = h.italic, bold = h.bold, underline = h.underline }
end

local function esc(s)
  return (s:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"))
end

local function dict(tbl, indent)
  local out = {}
  local keys = vim.tbl_keys(tbl)
  table.sort(keys)
  for _, k in ipairs(keys) do
    out[#out + 1] = string.format("%s<key>%s</key><string>%s</string>", indent, k, esc(tbl[k]))
  end
  return table.concat(out, "\n")
end

function M.generate()
  local normal, cursorline, visual, linenr = hl("Normal"), hl("CursorLine"), hl("Visual"), hl("LineNr")
  -- Normal has no bg when the background is transparent; fall back to the palette's bg
  local bg = normal.bg or require("tokyonight.colors").setup().bg

  local globals = {
    foreground = normal.fg,
    background = bg,
    caret = hl("Cursor").bg or normal.fg,
    lineHighlight = cursorline.bg,
    selection = visual.bg,
    gutterForeground = linenr.fg,
    findHighlight = hl("Search").bg,
  }

  -- Hand-written mappings are broad fallbacks; learned rules replace any with the same selector
  -- (bat keeps the first of two equally specific rules, so duplicates must not survive)
  local learned, all = {}, {}
  for _, entry in ipairs(require("config.bat_scopes")) do
    learned[entry[1]] = true
  end
  for _, entry in ipairs(scopes) do
    if not learned[entry[1]] then
      all[#all + 1] = entry
    end
  end
  vim.list_extend(all, require("config.bat_scopes"))
  local rules = {}
  for _, entry in ipairs(all) do
    local h = hl(entry[2])
    local settings = { foreground = h.fg }
    local style = {}
    for _, attr in ipairs({ "bold", "italic", "underline" }) do
      if h[attr] then
        style[#style + 1] = attr
      end
    end
    settings.fontStyle = table.concat(style, " ")
    if settings.foreground or settings.fontStyle ~= "" then
      rules[#rules + 1] = string.format(
        "\t\t<dict>\n\t\t\t<key>name</key><string>%s</string>\n\t\t\t<key>scope</key><string>%s</string>\n\t\t\t<key>settings</key>\n\t\t\t<dict>\n%s\n\t\t\t</dict>\n\t\t</dict>",
        esc(entry[2]),
        esc(entry[1]),
        dict(settings, "\t\t\t\t")
      )
    end
  end

  return table.concat({
    '<?xml version="1.0" encoding="UTF-8"?>',
    '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">',
    '<plist version="1.0">',
    "<dict>",
    "\t<!-- Generated by nvim/lua/config/bat_theme.lua from " .. (vim.g.colors_name or "?") .. "; do not edit -->",
    "\t<key>name</key><string>nvim</string>",
    "\t<key>settings</key>",
    "\t<array>",
    "\t\t<dict>",
    "\t\t\t<key>settings</key>",
    "\t\t\t<dict>",
    dict(globals, "\t\t\t\t"),
    "\t\t\t</dict>",
    "\t\t</dict>",
    table.concat(rules, "\n"),
    "\t</array>",
    "</dict>",
    "</plist>",
    "",
  }, "\n")
end

-- Write the theme if it changed and rebuild bat's cache. Returns true when the file was rewritten.
function M.write(opts)
  opts = opts or {}
  local content = M.generate()
  local f = io.open(M.path, "r")
  local current = f and f:read("*a")
  if f then
    f:close()
  end
  if current == content and not opts.force then
    return false
  end

  vim.fn.mkdir(vim.fn.fnamemodify(M.path, ":h"), "p")
  f = assert(io.open(M.path, "w"))
  f:write(content)
  f:close()

  if vim.fn.executable("bat") == 1 then
    local cmd = { "bat", "cache", "--build" }
    if opts.sync then
      vim.system(cmd):wait()
    else
      vim.system(cmd)
    end
  end
  return true
end

return M
