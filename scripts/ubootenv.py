#!/usr/bin/env python3
"""Read/modify a U-Boot environment file (CRC32 + NUL separated vars).

  ubootenv.py FILE get VAR
  ubootenv.py FILE set VAR=VALUE [VAR=VALUE ...]
Format = non-redundant env as written by U-Boot (CONFIG_ENV_IS_IN_FAT) and
libubootenv. File size is preserved.
"""
import struct
import sys
import zlib


def load(path):
    data = open(path, "rb").read()
    crc, = struct.unpack("<I", data[:4])
    body = data[4:]
    if zlib.crc32(body) & 0xFFFFFFFF != crc:
        sys.exit("%s: bad CRC, not a U-Boot environment" % path)
    env = {}
    for item in body.split(b"\0"):
        if not item:
            break
        k, _, v = item.partition(b"=")
        env[k.decode()] = v.decode()
    return env, len(data)


def save(path, env, size):
    body = b"".join(("%s=%s" % kv).encode() + b"\0" for kv in env.items()) + b"\0"
    if len(body) > size - 4:
        sys.exit("environment too large")
    body = body.ljust(size - 4, b"\0")
    with open(path, "wb") as f:
        f.write(struct.pack("<I", zlib.crc32(body) & 0xFFFFFFFF) + body)


def main(argv):
    if len(argv) < 4:
        sys.exit(__doc__)
    path, cmd, args = argv[1], argv[2], argv[3:]
    env, size = load(path)
    if cmd == "get":
        if args[0] not in env:
            sys.exit(1)
        print(env[args[0]])
    elif cmd == "set":
        for a in args:
            k, sep, v = a.partition("=")
            if not sep:
                sys.exit("expected VAR=VALUE: " + a)
            env[k] = v
        save(path, env, size)
    else:
        sys.exit(__doc__)


main(sys.argv)
