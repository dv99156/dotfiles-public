s = 'nvim --clean --headless -c "help terminal" -c "w! /tmp/termhelp.txt" -c "q"       '
ps = "".join([s for x in range(10)])
#
print(f'"{ps}"')
