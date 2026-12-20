-- For each file in $LIST: write <out>/<n>.nvim with "line col group" per non-space char (first 300 lines)
local files = vim.fn.readfile(vim.env.LIST)
local outdir = vim.env.OUTDIR
local function resolve_has_fg(name)
  while name do
    local h = vim.api.nvim_get_hl(0, { name = name, link = false })
    if h.fg then return true end
    name = name:match("^(.*)%.[^.]+$")
  end
  return false
end
for n, path in ipairs(files) do
  local ok, err = pcall(function()
    vim.cmd("silent! edit " .. vim.fn.fnameescape(path))
    local buf = vim.api.nvim_get_current_buf()
    local lang = vim.treesitter.language.get_lang(vim.bo[buf].filetype) or vim.bo[buf].filetype
    vim.treesitter.start(buf, lang)
    local parser = vim.treesitter.get_parser(buf)
    parser:parse(true)
    local out = {}
    local last = math.min(vim.api.nvim_buf_line_count(buf), 300)
    for l = 0, last - 1 do
      local line = vim.api.nvim_buf_get_lines(buf, l, l + 1, false)[1]
      if #line <= 200 then
        for c = 0, #line - 1 do
          local b = line:byte(c + 1)
          if b > 32 and b < 127 then
            local group = "Normal"
            local pos = vim.inspect_pos(buf, l, c, { semantic_tokens = false, extmarks = false, syntax = false })
            for _, t in ipairs(pos.treesitter) do
              local g = "@" .. t.capture
              if not t.capture:match("^_") and t.capture ~= "spell" and t.capture ~= "nospell" and resolve_has_fg(g) then group = g end
            end
            out[#out + 1] = string.format("%d %d %s", l + 1, c, group)
          end
        end
      end
    end
    vim.fn.writefile(out, outdir .. "/" .. n .. ".nvim")
  end)
  if not ok then io.stderr:write("ERR " .. path .. " " .. tostring(err) .. "\n") end
  vim.cmd("silent! bwipeout!")
end
