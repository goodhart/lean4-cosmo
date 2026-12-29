#!/bin/sh
# mkstub.sh <host.elf> <nm> <elf|macho>: assembly that exports the program's symbols as absolute addresses
sh "$2" -g --defined-only -P "$1" | awk -v u="$([ "$3" = macho ] && echo _)" '$1 ~ /^host_/ && $2 ~ /[TDBR]/ {printf "\t.globl %s%s\n\t.set %s%s, 0x%s\n", u, $1, u, $1, $3}'
