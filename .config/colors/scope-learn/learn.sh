#!/usr/bin/env bash
# Re-learn bat scope -> Neovim highlight group rules (nvim/lua/config/bat_scopes.lua).
# Run after updating bat, tokyonight or Tree-sitter parsers. Needs cargo, python3, bat, nvim.
#   usage: learn.sh [source dirs...]   (default: /usr/lib /usr/share /usr/include ~/.local/share/nvim)
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
cfg=${XDG_CONFIG_HOME:-$HOME/.config}
work=$(mktemp -d "${TMPDIR:-/tmp}/scope-learn.XXXXXX")
dirs=("$@"); [[ ${#dirs[@]} -gt 0 ]] || dirs=(/usr/lib /usr/share /usr/include "$HOME/.local/share/nvim")

echo "building scope dumper"; cargo build --release -q --manifest-path "$here/Cargo.toml"
dump=$here/target/release/scopedump
bat cache --build >/dev/null

echo "sampling corpus"
find "${dirs[@]}" -type f -size +2k -size -40k 2>/dev/null | grep -v -e '\.min\.' -e '/test' > "$work/all.txt" || true
for spec in py:60 lua:60 js:40 ts:30 tsx:10 h:25 c:25 md:25 json:15 toml:15 yaml:8 yml:10 html:15 sh:30; do
  grep "\.${spec%:*}$" "$work/all.txt" | shuf -n "${spec#*:}" --random-source=<(yes 42) || true
done > "$work/sample.txt"
awk 'NR%4==0' "$work/sample.txt" > "$work/test.txt"; awk 'NR%4!=0' "$work/sample.txt" > "$work/train.txt"

for set in train test; do
  mkdir -p "$work/$set"
  echo "dumping $set ($(wc -l < "$work/$set.txt") files)"
  LIST=$work/$set.txt OUTDIR=$work/$set nvim --headless -c "luafile $here/nvimdump.lua" -c 'qa!' >/dev/null 2>&1 || true
  n=0; while IFS= read -r f; do n=$((n + 1)); timeout 20 "$dump" ~/.cache/bat/syntaxes.bin "$f" 2>/dev/null | awk '$1<=300' > "$work/$set/$n.bat" || true; done < "$work/$set.txt"
done

python3 -I "$here/learn.py" "$work/train" "$cfg/nvim/lua/config/bat_scopes.lua"
nvim --headless -c 'lua require("config.bat_theme").write({ force = true, sync = true })' -c 'qa!' >/dev/null 2>&1

# Score on held-out files: share of characters bat colors exactly like Neovim
cat "$work"/{train,test}/*.nvim | awk '{print $3}' | sort -u > "$work/groups.txt"
GL=$work/groups.txt OUT=$work/groupcolors.txt nvim --headless -c 'lua local out={} local norm=vim.api.nvim_get_hl(0,{name="Normal",link=false}).fg for _,g in ipairs(vim.fn.readfile(vim.env.GL)) do local n=g local fg repeat local h=vim.api.nvim_get_hl(0,{name=n,link=false}) fg=h.fg n=n:match("^(.*)%.[^.]+$") until fg or not n out[#out+1]=g.." "..string.format("#%06x", fg or norm) end vim.fn.writefile(out, vim.env.OUT)' -c 'qa!' >/dev/null 2>&1
python3 -I "$here/evalcolors.py" "$work" nvim
rm -rf "$work"
