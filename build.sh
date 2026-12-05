#!/usr/bin/env bash
# Shortcut: ./build.sh [debug|release] is plumetool build.
# Every other step: ./build/plumetool <command> (help lists them).
cd "$(dirname "$0")" && mkdir -p build && formula build --emit-obj --collection trame=ext/gui_toolkit/src --collection vendor=ext/gui_toolkit/vendor tools/plumetool -o build/plumetool.o && cc -no-pie build/plumetool.o -lm -ldl -lpthread -o build/plumetool && rm -f build/plumetool.o && exec ./build/plumetool build "$@"
