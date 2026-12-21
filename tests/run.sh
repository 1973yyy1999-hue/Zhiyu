#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
export ZHIYU_TEST_ROOT="$PWD/window-test-${1:-local}"
mkdir -p "$ZHIYU_TEST_ROOT"
./build.sh "$PWD/QATest.app" -D VERIFY tests/Verify.swift
./QATest.app/Contents/MacOS/Zhiyu
cat "$ZHIYU_TEST_ROOT/result.txt"
