// Reproduce the checked-in data from Guillotine without importing its EVM.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const source = readFileSync("tests/.ref/hardforks.zig", "utf8");
const keys = [
  "canyon",
  "delta",
  "ecotone",
  "fjord",
  "granite",
  "holocene",
  "isthmus",
  "jovian",
  "azul",
  "beryl",
  "cobalt",
  "denim",
];
const lines = [
  "//! Generated from evmts/guillotine at 47e4c41cefc4c249247d7b17662e2a44979d107f.",
  "//! See tests/schedule.mjs for regeneration and LICENSE.guillotine for attribution.",
];
for (const network of ["MAINNET", "SEPOLIA"]) {
  const parts = source.split("pub const " + network + " = Schedule{");
  assert.equal(parts.length, 2);
  const body = parts[1].split("};")[0];
  const entries = [...body.matchAll(/\.(\w+) = ([0-9_]+),/g)];
  lines.push("", "pub const " + network.toLowerCase() + " = [_]u64{");
  let prior = 0;
  for (const key of keys) {
    const matches = entries.filter(([, name]) => name === key);
    assert.equal(matches.length, 1, network + " " + key);
    const value = matches[0][2];
    const at = Number(value.replaceAll("_", ""));
    assert(Number.isSafeInteger(at) && at > prior);
    prior = at;
    lines.push("    " + value + ", // " + key);
  }
  lines.push("};");
}
process.stdout.write(lines.join("\n") + "\n");
