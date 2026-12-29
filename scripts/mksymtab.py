#!/usr/bin/env python3
"""mksymtab.py <nm> <out.S> <libc.a> <libm-ish names file> -- core objs @file -- lake objs @file
Writes sorted name->address tables as assembly for cosmo_dl.cpp."""
import subprocess, sys

nm, out, libcosmo, extra, core_list, lake_list = sys.argv[1:7]

tls = set()
def find_tls(files):
    # `nm` does not mark thread-locals; `readelf` does. Only the C++ and libuv objects have any.
    readelf = nm.replace('aarch64-linux-cosmo-nm', 'x86_64-linux-cosmo-readelf')
    import shutil
    if not __import__('os').path.exists(readelf): readelf = shutil.which('readelf')
    p = subprocess.run(['sh', readelf, '-sW'] + files if 'cosmo' in readelf else [readelf, '-sW'] + files, capture_output=True, text=True)
    for l in p.stdout.splitlines():
        w = l.split()
        if len(w) >= 8 and w[3] == 'TLS': tls.add(w[7])

def globals_of(files):
    names = set()
    files = [f for f in files if f]
    for i in range(0, len(files), 400):
        p = subprocess.run(['sh', nm, '-g', '--defined-only', '-P', '-A'] + files[i:i+400], capture_output=True, text=True)
        for line in p.stdout.splitlines():
            # file[member]: name type value size
            rest = line.split(': ', 1)[1].split()
            # plugins use the C API: no C++ names, and thread-locals have no fixed address
            if rest[1] in 'TDBRVWuG' and not rest[0].startswith('_Z') and rest[0] not in tls:
                names.add(rest[0])
    return names

find_tls([f for f in open(core_list).read().split('\n') if '/build/cpp/' in f or '/build/uv/' in f])
print('tls', sorted(tls))
core = globals_of(open(core_list).read().split('\n'))
lake = globals_of(open(lake_list).read().split('\n')) - core
have = globals_of([libcosmo])
want = set(open(extra).read().split())
missing = sorted(want - have - core)
core |= want & have
if missing:
    print('not in libcosmo:', ' '.join(missing))

def key(s): return s.encode()
def table(f, label, names):
    names = sorted(names, key=key)
    f.write(f'\t.section .data.rel.ro.{label},"aw"\n\t.balign 8\n\t.globl {label}\n{label}:\n')
    for i, n in enumerate(names):
        f.write(f'\t.quad .L{label}{i},{n}\n')
    f.write(f'\t.section .rodata.{label}_size,"a"\n\t.balign 8\n\t.globl {label}_size\n{label}_size:\t.quad {len(names)}\n')
    f.write(f'\t.section .rodata.{label}_str,"a"\n')
    for i, n in enumerate(names):
        f.write(f'.L{label}{i}:\t.asciz "{n}"\n')
    print(label, len(names))

with open(out, 'w') as f:
    table(f, 'lean_cosmo_symtab', core)
    table(f, 'lean_cosmo_symtab_lake', lake)
