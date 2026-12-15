mkdir -p ~/.local/bin ~/.local/opt/nvim-glibc/lib /tmp/nvim-bundle
cd /tmp/nvim-bundle

curl -LO https://github.com/NixOS/patchelf/releases/download/0.18.0/patchelf-0.18.0-x86_64.tar.gz
tar -xzf patchelf-0.18.0-x86_64.tar.gz ./bin/patchelf
mv ./bin/patchelf ~/.local/bin/patchelf
chmod +x ~/.local/bin/patchelf

Verification: Run ~/.local/bin/patchelf --version and confirm it outputs patchelf 0.18.0.

curl -LO https://repo.almalinux.org/almalinux/9/BaseOS/x86_64/os/Packages/glibc-2.34-125.el9_5.1.x86_64.rpm
rpm2cpio glibc-*.rpm | cpio -idmv
cp -a ./lib64/* ~/.local/opt/nvim-glibc/lib/

curl -LO https://github.com/neovim/neovim/releases/download/nightly/nvim-linux-x86_64.tar.gz
rm -rf ~/.local/opt/nvim-glibc/nvim
tar -C ~/.local/opt/nvim-glibc -xzf nvim-linux-x86_64.tar.gz
mv ~/.local/opt/nvim-glibc/nvim-linux-x86_64 ~/.local/opt/nvim-glibc/nvim

~/.local/bin/patchelf \
  --set-interpreter "$HOME/.local/opt/nvim-glibc/lib/ld-linux-x86-64.so.2" \
  --set-rpath "$HOME/.local/opt/nvim-glibc/lib" \
  ~/.local/opt/nvim-glibc/nvim/bin/nvim

ln -sf ~/.local/opt/nvim-glibc/nvim/bin/nvim ~/.local/bin/nvim
rm -rf /tmp/nvim-bundle

BLINK_SO=$(find ~/.local/share/nvim -name "libblink_cmp_fuzzy.so" 2>/dev/null | head -n 1)
~/.local/bin/patchelf --force-rpath --set-rpath "$HOME/.local/opt/nvim-glibc/lib" "$BLINK_SO"

{
  "copyOnSelect": false,
  "actions": [
    { "command": "paste", "keys": "ctrl+shift+v" }
  ]
}
