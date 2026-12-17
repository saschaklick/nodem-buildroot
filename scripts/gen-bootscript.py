#!/usr/bin/env python3
"""Generate a board's U-Boot boot script from board/common/boot.cmd.in and board/<board>/boot.vars.

    gen-bootscript.py <board> > output/<board>/boot.cmd

boot.vars has one NAME=value per line (# comments). Required: BOOT_DEV, ROOT_DISK, CONSOLE, KERNEL_PATH,
KERNEL_BOOT_CMD. Optional: LOGO (1 = draw the logo, needs U-Boot video; default 0), BOOTARGS_EXTRA
(extra kernel arguments, with a trailing space).
"""
import os, re, sys

REQUIRED = ["BOOT_DEV", "ROOT_DISK", "CONSOLE", "KERNEL_PATH", "KERNEL_BOOT_CMD"]
OPTIONAL = {"LOGO": "0", "BOOTARGS_EXTRA": ""}

def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    board = sys.argv[1]
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    vars_path = f"{root}/board/{board}/boot.vars"
    v = dict(OPTIONAL)
    for n, line in enumerate(open(vars_path), 1):
        line = line.rstrip("\n")
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        m = re.match(r'^([A-Z_]+)=(.*)$', line)
        if not m:
            sys.exit(f"{vars_path}:{n}: expected NAME=value")
        val = m.group(2)
        if len(val) >= 2 and val[0] == val[-1] and val[0] in "\"'":
            val = val[1:-1]
        v[m.group(1)] = val
    missing = [k for k in REQUIRED if not v.get(k)]
    if missing:
        sys.exit(f"{vars_path}: missing {', '.join(missing)}")
    unknown = [k for k in v if k not in REQUIRED and k not in OPTIONAL]
    if unknown:
        sys.exit(f"{vars_path}: unknown {', '.join(unknown)}")
    out, keep = [], [True]
    for line in open(f"{root}/board/common/boot.cmd.in"):
        m = re.match(r'^#if (\w+)$', line.strip())
        if m:
            keep.append(keep[-1] and v.get(m.group(1)) == "1")
            continue
        if line.strip() == "#endif":
            keep.pop()
            continue
        if keep[-1]:
            out.append(re.sub(r'@(\w+)@', lambda mm: v[mm.group(1)], line))
    sys.stdout.write("".join(out))

main()
