#!/usr/bin/env python3
"""Downloads FreeBSD packages, with what they depend on, for the sysroot.

usage: packages.py <packagesite.yaml> <repository url> <download directory> <package>...

Prints the paths of the package files. Each file is checked against the sum in
the catalogue.
"""
import hashlib
import json
import pathlib
import sys
import urllib.request

# Dependencies that are only needed when programs run, not for compiling against
# the libraries. Named on the command line, they are downloaded.
SKIP = ("llvm", "perl5", "python3", "py3", "spirv-", "mesa-dri", "hwdata")

ALPHABET = "ybndrfg8ejkmcpqxot1uwisza345h769"


def pkg_sum(data):
    """The sum as pkg(8) writes it: BLAKE2b in its own base 32."""
    number = int.from_bytes(hashlib.blake2b(data).digest(), "little")
    return "2$" + "".join(ALPHABET[number >> i & 31] for i in range(0, 512, 5))


def main():
    catalogue, url, directory, *todo = sys.argv[1:]
    packages = {}
    with open(catalogue, encoding="utf-8") as lines:
        for line in lines:
            package = json.loads(line)
            packages[package["name"]] = package

    chosen, named = set(), set(todo)
    while todo:
        name = todo.pop()
        if name in chosen or (name.startswith(SKIP) and name not in named):
            continue
        if name not in packages:
            sys.exit(f"error: FreeBSD has no package {name}")
        chosen.add(name)
        todo.extend(packages[name].get("deps", {}))

    for name in sorted(chosen):
        package = packages[name]
        file = pathlib.Path(directory, f"{name}-{package['version']}.pkg")
        if not file.exists() or pkg_sum(file.read_bytes()) != package["sum"]:
            print(f"==> {name} {package['version']}", file=sys.stderr)
            with urllib.request.urlopen(f"{url}/{package['repopath']}") as reply:
                data = reply.read()
            if pkg_sum(data) != package["sum"]:
                sys.exit(f"error: {name} does not match its sum in the catalogue")
            file.write_bytes(data)
        print(file)


main()
