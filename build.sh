#!/usr/bin/env bash
# Shortcut: ./build.sh [release] is plumetool build.
# Every other step: odin run tools/plumetool -collection:gt=ext/gui_toolkit/src -out:build/plumetool -- <command> (help lists them).
cd "$(dirname "$0")" && mkdir -p build && exec odin run tools/plumetool -collection:gt=ext/gui_toolkit/src -out:build/plumetool -keep-executable -- build "$@"
