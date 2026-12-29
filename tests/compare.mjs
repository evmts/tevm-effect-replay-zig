import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { writeFileSync } from "node:fs";
import * as npm from "./.ref/release.js";
import * as src from "./.ref/op-stack.js";

const cli = "./zig-out/bin/tevm-replay-rules";
const run = (...args) => spawnSync(cli, args.map(String), { encoding: "utf8" });
const profiles = { npm_2_0_1: npm, c757110: src };
const last = (1n << 64n) - 1n;

function check(profile, id, at) {
  const api = profiles[profile];
  const rules = api.replayRulesAt(api.chainConfigForId(id), at);
  const expected = { ...rules, chainId: String(id), opFork: rules.opFork ?? null };
  const result = run(profile, id, at);
  assert.equal(result.status, 0, result.stderr);
  assert.equal(result.stderr, "");
  assert.deepEqual(JSON.parse(result.stdout), expected, [profile, id, at].join(" "));
  return expected;
}

let ruleCases = 0;
let differences = 0;
for (const id of [0n, 1n, 8453n, 84532n, 999n, last]) {
  const times = new Set([0n, 1n, last, 1711000000n]);
  for (const api of Object.values(profiles)) {
    const chain = api.chainConfigForId(id);
    for (const at of Object.values({ ...chain.evmForks, ...chain.opForks })) {
      if (at > 0n) times.add(at - 1n);
      times.add(at);
      times.add(at + 1n);
    }
  }
  for (const at of times) {
    const a = check("npm_2_0_1", id, at);
    const b = check("c757110", id, at);
    ruleCases += 2;
    const diverge = (id === 1n && at < 1764798551n) || (id === 84532n && at >= 1763568001n);
    if (diverge) {
      assert.notDeepEqual(a, b);
      differences++;
    } else {
      assert.deepEqual(a, b);
    }
  }
}
console.log(
  "PASS",
  ruleCases,
  "rule lookups including",
  differences,
  "deliberately different profile pairs",
);

const usage = "usage: tevm-replay-rules (npm_2_0_1|c757110) CHAIN_ID UNIX_SECONDS\n";
const invalid = [
  [],
  ["2.0.1", 1, 0],
  ["c757110", 1],
  ["c757110", 1, 2, 3],
  ["c757110", -1, 0],
  ["npm_2_0_1", "0x1", 0],
  ["c757110", "1_0", 0],
  ["c757110", 1, "+1"],
  ["npm_2_0_1", 1, ""],
  ["c757110", 1, last + 1n],
  ["c757110", last + 1n, 0],
];
for (const args of invalid) {
  const result = run(...args);
  assert.equal(result.status, 2);
  assert.equal(result.stdout, "");
  assert.equal(result.stderr, usage);
}
check("npm_2_0_1", 1n, 0n);
console.log("PASS", invalid.length, "rejections and recovery");

const prices = [];
const inputs = [];
const addresses = [];
const receipts = [];
const top = (1n << 256n) - 1n;
const optional = [undefined, 0n, 1n, 10n, top - 1n, top];
const dec = (x) => (x === undefined ? null : x.toString());
for (const base of optional.slice(1)) {
  for (const price of optional) {
    for (const cap of optional) {
      for (const tip of optional) {
        const expected = npm.effectiveGasPrice(base, price, cap, tip);
        assert.equal(src.effectiveGasPrice(base, price, cap, tip), expected);
        prices.push({
          base: dec(base),
          price: dec(price),
          cap: dec(cap),
          tip: dec(tip),
          expected: dec(expected),
        });
      }
    }
  }
}

for (const n of [0, 1, 2, 31, 32, 33, 63, 64, 65, 257, 1024]) {
  const data = Buffer.from(Array.from({ length: n }, (_, i) => (i % 4 ? (i * 97) % 256 : 0)));
  const bytes = data.toString("hex");
  const floor = Number(src.calldataFloorGas(data));
  for (const create of [false, true]) {
    for (const shanghai of [false, true]) {
      for (const [count, slots, auth] of [
        [0, 0, 0],
        [1, 2, 3],
        [4294967295, 4294967295, 4294967295],
      ]) {
        const args = [data, create, shanghai, count, slots, auth];
        const expected = npm.intrinsicGas(...args);
        assert.equal(src.intrinsicGas(...args), expected);
        assert(Number.isSafeInteger(Number(expected)));
        inputs.push({
          bytes,
          create,
          shanghai,
          addresses: count,
          slots,
          auth,
          expected: Number(expected),
          floor,
        });
      }
    }
  }
  for (const at of [0n, ...Object.values(src.ETH_MAINNET_REPLAY.evmForks)]) {
    const rules = src.replayRulesAt(src.ETH_MAINNET_REPLAY, at);
    for (const [spent, refund] of [
      [0n, 0n],
      [101n, 99n],
      [25000n, 100n],
      [25000n, 7000n],
      [top, top],
    ]) {
      const expected = src.transactionGasUsed(rules, data, spent, refund);
      receipts.push({
        bytes,
        fork: rules.evmFork,
        spent: dec(spent),
        refund: dec(refund),
        expected: dec(expected),
      });
    }
  }
}
assert.equal(npm.calldataFloorGas, undefined);
assert.equal(npm.transactionGasUsed, undefined);

const specials = [
  0xb20f000000000000000000000000000000000000n,
  0x8453000000000000000000000000000000000001n,
  0x8453000000000000000000000000000000000002n,
  0xb200000000000000000000000000000000000000n,
  0xb2000000000000000000ffffffffffffffffffffn,
  0x813000000000000000000000000000000000aa01n,
  0x813000000000000000000000000000000000aa02n,
];
for (const value of new Set(specials.flatMap((x) => [x - 1n, x, x + 1n]))) {
  const hex = value.toString(16).padStart(40, "0");
  const address = "0x" + hex;
  for (const version of [0, 1, 2, 3]) {
    const token = src.isB20Address(address);
    const guarded = src.isGuardedPrecompile(address, version);
    assert.equal(npm.isB20Address(address), token);
    assert.equal(npm.isGuardedPrecompile(address, version), guarded);
    addresses.push({ hex, version, token, guarded });
  }
}
const cases = { prices, inputs, addresses, receipts };
writeFileSync("tests/.ref/cases.json", JSON.stringify(cases));
console.log("Compare", prices.length, "price cases");
console.log("Compare", inputs.length, "payload cases");
console.log("Compare", addresses.length, "address cases");
console.log("Compare", receipts.length, "receipt cases");
