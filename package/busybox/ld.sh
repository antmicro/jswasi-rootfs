#!/bin/bash
# The makefile of BusyBox adds -nostdlib, wasm-ld does not know it
args=()
for arg in "$@"; do [ "$arg" = -nostdlib ] || args+=("$arg"); done
exec "$(dirname "$CLANG")/wasm-ld" "${args[@]}"
