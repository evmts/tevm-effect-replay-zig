#!/bin/sh
# Three commands inherit a file position instead of three fresh pipes.
set -eu
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT

render() {
    case "$1" in
        first) profile=npm_2_0_1 ;;
        second) profile=c757110 ;;
    esac
    ./zig-out/bin/tevm-replay-rules "$profile" 84532 1793901600
}

render first >"$dir/first"
render second >"$dir/second"
test -s "$dir/first"
test -s "$dir/second"
if cmp -s "$dir/first" "$dir/second"; then
    echo "Expected distinct command outputs" >&2
    exit 1
fi
cat "$dir/first" "$dir/second" "$dir/first" >"$dir/expected"
{
    render first
    render second
} >"$dir/actual"
render first >>"$dir/actual"
cmp "$dir/expected" "$dir/actual"
