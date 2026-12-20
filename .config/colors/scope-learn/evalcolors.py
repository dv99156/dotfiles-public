import os, re, subprocess, sys
C, theme = sys.argv[1], sys.argv[2]
gc = dict(l.split() for l in open(f"{C}/groupcolors.txt"))
files = open(f"{C}/test.txt").read().splitlines()
ANSI = re.compile(r"\x1b\[([0-9;]*)m|([^\x1b])")
tot = same = 0
per = {}
for n, path in enumerate(files, 1):
    nf = f"{C}/test/{n}.nvim"
    if not os.path.exists(nf): continue
    want = {}
    for l in open(nf):
        a, b, g = l.split(); want[(int(a), int(b))] = gc[g]
    out = subprocess.run(["bat", "--theme", theme, "--plain", "--color=always", "--tabs=0", "--wrap=never", "--line-range", ":300", path], capture_output=True, text=True, errors="replace").stdout
    ext = path.rsplit(".", 1)[-1]
    for ln, line in enumerate(out.split("\n"), 1):
        col, fg = 0, None
        for m in ANSI.finditer(line):
            if m.group(1) is not None:
                p = m.group(1).split(";")
                if "38" in p:
                    i = p.index("38"); fg = "#%02x%02x%02x" % tuple(int(x) for x in p[i+2:i+5])
            else:
                ch = m.group(2)
                k = (ln, len(line[:0]) + col)
                if (ln, col) in want:
                    ok = want[(ln, col)] == fg
                    tot += 1; same += ok
                    t = per.setdefault(ext, [0, 0]); t[0] += 1; t[1] += ok
                col += len(ch.encode())
print(f"{theme}: {same}/{tot} = {100*same/tot:.1f}%   " + "  ".join(f"{e}:{100*s/t:.0f}%" for e, (t, s) in sorted(per.items())))
