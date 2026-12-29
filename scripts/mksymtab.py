#!/usr/bin/env python3
"""Generate the symbol tables for src/library/cosmo_dl.cpp.

  mksymtab.py table <nm> <readelf> <out dir> <core objects> <lake objects>
      Write <out dir>/symtab.S: sorted name -> address tables to link into the executable. The object lists are files
      with one path per line. Also writes the names to core.names and lake.names.
  mksymtab.py stub <nm> <executable> <names> <table symbol> <library name> <elf|macho>
      Print assembly for a library without code that defines the names as absolute symbols at their addresses in the
      executable, plus `<library name>_symtab`, which cosmo_dl.cpp uses to check that the two belong together."""
import subprocess, sys

def lines(path):
    return [l for l in open(path).read().split('\n') if l]

def run(tool, args):
    # `sh`: the tools are Actually Portable Executables
    return subprocess.run(['sh', tool] + args, stdout=subprocess.PIPE, check=True, text=True).stdout.splitlines()

def thread_locals(readelf, files):
    # they have no fixed address, and `nm` does not mark them
    return {w[7] for w in (l.split() for l in run(readelf, ['-sW'] + files)) if len(w) >= 8 and w[3] == 'TLS'}

def global_names(nm, files, skip):
    names = set()
    for i in range(0, len(files), 400):
        for line in run(nm, ['-g', '--defined-only', '-P', '-A'] + files[i:i + 400]):
            name, kind = line.split(': ', 1)[1].split()[:2]  # file[member]: name type value size
            if kind in 'TDBRVWuG' and not name.startswith('_Z') and name not in skip:
                names.add(name)
    return names

def table(f, label, names):
    f.write(f'\t.section .data.rel.ro.{label},"aw"\n\t.balign 8\n\t.globl {label}\n{label}:\n')
    f.writelines(f'\t.quad .L{label}{i},{n}\n' for i, n in enumerate(names))
    f.write(f'\t.section .rodata.{label}_size,"a"\n\t.balign 8\n\t.globl {label}_size\n{label}_size:\t.quad {len(names)}\n')
    f.write(f'\t.section .rodata.{label}_str,"a"\n')
    f.writelines(f'.L{label}{i}:\t.asciz "{n}"\n' for i, n in enumerate(names))
    print(label, len(names))

def main_table(nm, readelf, out, core_list, lake_list):
    core_files, lake_files = lines(core_list), lines(lake_list)
    skip = thread_locals(readelf, [f for f in core_files if '/build/c/' not in f]) | {'main'}
    core = global_names(nm, core_files, skip)
    lake = global_names(nm, lake_files, skip) - core
    with open(f'{out}/symtab.S', 'w') as f:
        for label, file, names in (('lean_cosmo_symtab', 'core', core), ('lean_cosmo_symtab_lake', 'lake', lake)):
            names = sorted(names, key=str.encode)
            table(f, label, names)
            open(f'{out}/{file}.names', 'w').writelines(n + '\n' for n in names)

def main_stub(nm, exe, names, anchor, lib, fmt):
    addr = {}
    for line in run(nm, ['-g', '--defined-only', '-P', exe]):
        w = line.split()
        addr[w[0]] = w[2]
    prefix = '_' if fmt == 'macho' else ''
    for name, a in [(lib + '_symtab', addr[anchor])] + [(n, addr[n]) for n in lines(names)]:
        print(f'\t.globl {prefix}{name}\n\t.set {prefix}{name}, 0x{a}')

{'table': main_table, 'stub': main_stub}[sys.argv[1]](*sys.argv[2:])
