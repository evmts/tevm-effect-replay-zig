# Tevm replay rules in Zig

Choose the same replay rules as your caller. Two builds of `@tevm/effect`
report version 2.0.1 but produce different answers for the same input.
This library compares those answers offline. It has no runtime dependencies
or network access. It does not execute transactions.

## Compare a block timestamp

Use Git, Zig 0.17.1 and Python 3 on Linux x86-64. In a new directory,
run these commands in Bash.

```sh
git clone https://github.com/evmts/tevm-effect-replay-zig.git
cd tevm-effect-replay-zig
zig build
zig build test --summary all
for profile in npm_2_0_1 c757110; do
  zig-out/bin/tevm-replay-rules "$profile" 84532 1793901600 |
    python3 -c 'import json,sys
r = json.load(sys.stdin)
print(r["chainId"], r["opFork"], r["evmFork"], r["b20Version"])'
done
```

Expect 13 passing tests and these two lines on standard output.

```text
84532 isthmus prague 0
84532 denim osaka 3
```

The first row follows the [published npm package](https://www.npmjs.com/package/@tevm/effect/v/2.0.1).
The second follows the [source build at c757110](https://github.com/evmts/tevm-effect/blob/c757110600595f831e5c92c09d6a1925bc4051f8/src/replay/op-stack.vibe).
The package version alone cannot select between them. Try it.

```sh
zig-out/bin/tevm-replay-rules 2.0.1 84532 1793901600
```

Expect exit code 2, empty standard output and this line on standard error.

```text
usage: tevm-replay-rules (npm_2_0_1|c757110) CHAIN_ID UNIX_SECONDS
```

Restore `npm_2_0_1` and the first result returns. The CLI reads unsigned
decimal integers up to 18446744073709551615. It prints one JSON object.
`chainId` is a decimal string to retain all 64 bits in JavaScript. A missing
`opFork` is JSON null. The library uses a `u64` identifier and an optional enum.

## Write several replay records to one file

Run the commands in order when they share an output file. A grouped
redirect opens the file once. Each command starts at the position left
by the preceding command. Use `>>` to append from a later shell command.

After `zig build`, run `sh tests/redirection.sh` from the repository root.
It compares a group of two commands and an append with the same three
results saved independently. Success is silent. The check uses a temporary
directory and removes it on exit. Repeat it after upgrading before using
grouped output. To roll back, restore the old revision and build again.
With the older executable, save each result separately and concatenate
the files in order.

## Select the right source

| Input | `npm_2_0_1` | `c757110` |
| --- | --- | --- |
| Ethereum, ID 1 | Always Osaka | Istanbul through Osaka by timestamp |
| Base, ID 8453 | Regolith through Denim | Same |
| Base Sepolia, ID 84532 | Regolith through Isthmus | Regolith through Denim |
| Other IDs | Osaka, no OP fork | Same |

The two profiles mirror `replayRulesAt(chainConfigForId(id), timestamp)`.
Both use Regolith at zero. They do not check block validity, genesis or
chain membership. The [Guillotine schedule](https://github.com/evmts/guillotine/blob/47e4c41cefc4c249247d7b17662e2a44979d107f/src/layer2/base/hardforks.zig)
provides the 24 later Base activation times. Its own lookup rejects times
before genesis and serves a different purpose. The comparison against
each actual Tevm build protects the profile boundaries.

## Call from Zig

Create an empty directory next to `tevm-effect-replay-zig` and run
`zig init` inside it. Add this entry under `.dependencies` in `build.zig.zon`.

```zig
.tevm_replay = .{ .path = "../tevm-effect-replay-zig" },
```

In `build.zig`, insert these lines just after creating `exe`.

```zig
const dep = b.dependency("tevm_replay", .{ .target = target, .optimize = optimize });
exe.root_module.addImport("tevm_replay", dep.module("tevm_replay"));
```

Replace `src/main.zig` with this program.

```zig
const std = @import("std");
const replay = @import("tevm_replay");

pub fn main() void {
    const rules = replay.rulesAt(.npm_2_0_1, 1, 1711000000);
    std.debug.print("{s}\n", .{@tagName(rules.evmFork)});
}
```

Run `zig build run` and expect `osaka` on standard error. Change the profile
to `.c757110` and repeat. Expect `cancun`. Restore `.npm_2_0_1` and confirm
`osaka` again. No state needs migration. When updating the dependency,
pin the revision, run both comparisons on your fixtures and restore the
prior revision and profile together if you need to roll back.

## Other helpers

- `effectiveGasPrice` uses optional unsigned 256-bit values. A present cap
  wins over a legacy price. A cap below base yields base in this helper.
- `intrinsicGas` takes bytes, explicit creation and Shanghai flags, and
  unsigned 32-bit counts. It returns a `u128` without allocating.
- `isB20Address` and `isGuardedPrecompile` take a normalized 160-bit value
  in conventional big-endian numeric order. Parse and validate text in the
  caller. Use the rule's `b20Version` for address classification.
- Only the source build provides `c757110.calldataFloorGas` and
  `c757110.transactionGasUsed`. Use the EVM fork from that profile.

These functions reproduce bounded helper results. Keep custom schedules,
negative and larger integers, RPC, state, execution, cryptographic operations
and transaction validation in the host.

## Verify both builds

From a clean library checkout use Linux, Zig 0.17.1, Node 24.22.2 or
26.15.1, npm, Bash, curl, tar, OpenSSL and GNU coreutils. The first fetch
needs GitHub and npm. It verifies the published archive and the source
build inputs, installs the frozen lockfile with lifecycle scripts disabled,
runs the VibeLang build and checks both reference outputs. All reference
code is test-only.

```sh
zig build
zig build test -Doptimize=ReleaseSafe --summary all
bash tests/fetch.sh
bash tests/compare.sh
```

Expect 13 passing native tests, 234 rule lookups with 37 different pairs,
11 invalid commands and recovery. The final Zig comparison must pass
1,080 price cases, 132 payload cases, 68 address cases and 440 receipt cases.
Repeat `bash tests/compare.sh` without fetching again. The fetch refuses
to overwrite `tests/.ref`. To refresh from the same pins, use a new clone.
To check the generated table directly, run
`node tests/schedule.mjs | cmp - src/base.zig` after fetching.

To clean up the walkthrough, remove the two scratch directories you
created. The library and reference materials carry the [project](LICENSE),
[Tevm](LICENSE.tevm-effect) and [Guillotine](LICENSE.guillotine) MIT notices.
