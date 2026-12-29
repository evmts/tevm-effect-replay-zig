#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
node tests/schedule.mjs | cmp - src/base.zig
node tests/compare.mjs
zig test --dep tevm_replay -Mroot=tests/reference.zig -Mtevm_replay=src/root.zig
