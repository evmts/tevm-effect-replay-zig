const std = @import("std");
const t = std.testing;
const r = @import("root.zig");
const base = @import("base.zig");

test "the same published version has two observable schedules" {
    const release = r.rulesAt(.npm_2_0_1, 84532, 1793901600);
    const source = r.rulesAt(.c757110, 84532, 1793901600);
    try t.expectEqual(r.OpFork.isthmus, release.opFork.?);
    try t.expectEqual(r.EvmFork.prague, release.evmFork);
    try t.expect(!release.b20 and release.b20Version == 0);
    try t.expectEqual(r.OpFork.denim, source.opFork.?);
    try t.expectEqual(r.EvmFork.osaka, source.evmFork);
    try t.expect(source.b20 and source.b20Version == 3);
}

test "all Base transitions have inclusive activation seconds" {
    for ([_]u64{ 8453, 84532 }, [_][12]u64{ base.mainnet, base.sepolia }) |id, times| {
        for (times, 0..) |at, i| {
            const prev = r.rulesAt(.c757110, id, at - 1);
            const now = r.rulesAt(.c757110, id, at);
            try t.expectEqual(i, @backingInt(prev.opFork.?));
            try t.expectEqual(i + 1, @backingInt(now.opFork.?));
            try t.expect(now.isOpStack and now.chainId == id);
            if (id == 8453) try t.expectEqualDeep(now, r.rulesAt(.npm_2_0_1, id, at));
        }
    }
}

test "at zero, the second of two active OP upgrades wins" {
    const rules = r.rulesAt(.c757110, 8453, 0);
    try t.expectEqual(r.OpFork.regolith, rules.opFork.?);
    try t.expectEqual(r.EvmFork.merge, rules.evmFork);
    try t.expect(!rules.isShanghai and !rules.p256Verify);
}

test "feature boundaries inside a single EVM fork" {
    const old = r.rulesAt(.npm_2_0_1, 8453, 1720627200);
    const now = r.rulesAt(.npm_2_0_1, 8453, 1720627201);
    try t.expect(old.isCancun and now.isCancun and !now.isPrague);
    try t.expect(!old.p256Verify and now.p256Verify);
    try t.expectEqual(1, r.rulesAt(.c757110, 8453, 1782410400).b20Version);
    try t.expectEqual(2, r.rulesAt(.c757110, 8453, 1790791200).b20Version);
}

test "Ethereum uses the selected artifact even before Berlin" {
    try t.expectEqual(r.EvmFork.osaka, r.rulesAt(.npm_2_0_1, 1, 0).evmFork);
    const early = r.rulesAt(.c757110, 1, 1618481222);
    try t.expectEqual(r.EvmFork.istanbul, early.evmFork);
    try t.expect(early.opFork == null and !early.isOpStack);
    try t.expectEqual(r.EvmFork.berlin, r.rulesAt(.c757110, 1, 1618481223).evmFork);
    const prague = r.rulesAt(.c757110, 1, 1764798550);
    try t.expect(prague.isPrague and !prague.isOsaka and !prague.p256Verify);
    try t.expect(r.rulesAt(.c757110, 1, 1764798551).p256Verify);
}

test "unknown chains preserve the full identifier" {
    const id = std.math.maxInt(u64);
    const last = r.rulesAt(.c757110, id, id);
    try t.expectEqual(id, last.chainId);
    try t.expect(last.isOsaka and last.isPrague and last.isCancun and last.isShanghai);
    try t.expect(last.opFork == null and !last.b20);
}

test "a present cap wins over a legacy price even when zero" {
    try t.expectEqual(20, r.effectiveGasPrice(.{ .base_fee = 20 }));
    try t.expectEqual(0, r.effectiveGasPrice(.{ .base_fee = 20, .gas_price = 0 }));
    try t.expectEqual(20, r.effectiveGasPrice(.{ .base_fee = 20, .gas_price = 4, .max_fee = 0, .priority_fee = 9 }));
    try t.expectEqual(20, r.effectiveGasPrice(.{ .base_fee = 20, .max_fee = 50 }));
}

test "tip is capped before addition near the unsigned limit" {
    const top = std.math.maxInt(u256);
    try t.expectEqual(top, r.effectiveGasPrice(.{ .base_fee = top - 1, .max_fee = top, .priority_fee = top }));
    try t.expectEqual(7, r.effectiveGasPrice(.{ .base_fee = 4, .max_fee = 8, .priority_fee = 3 }));
}

test "initcode is charged in whole words only after Shanghai for creation" {
    const b: [33]u8 = @splat(0);
    var action = r.Intrinsic{ .input = &b, .create = true, .shanghai = true };
    try t.expectEqual(53136, r.intrinsicGas(action));
    action.input = b[0..32];
    try t.expectEqual(53130, r.intrinsicGas(action));
    action.shanghai = false;
    try t.expectEqual(53128, r.intrinsicGas(action));
    action.create = false;
    action.shanghai = true;
    try t.expectEqual(21128, r.intrinsicGas(action));
}

test "count arithmetic widens before multiplication" {
    const max = std.math.maxInt(u32);
    const amount = r.intrinsicGas(.{ .input = &.{ 0, 1 }, .create = false, .shanghai = false, .addresses = max, .slots = max, .authorizations = max });
    try t.expectEqual(21020 + 29300 * max, amount);
}

test "address metadata uses the full prefix and version" {
    const address = 0xb2000000000000000000ffffffffffffffffffff;
    try t.expect(r.isB20Address(address));
    try t.expect(!r.isB20Address(address + 1));
    try t.expect(r.isB20Address(0xb20f000000000000000000000000000000000000));
    try t.expect(!r.isGuardedPrecompile(address, 0));
    try t.expect(r.isGuardedPrecompile(address, 1));
    const manager = 0x813000000000000000000000000000000000aa01;
    try t.expect(!r.isGuardedPrecompile(manager, 1));
    try t.expect(r.isGuardedPrecompile(manager, 2));
    try t.expect(r.isGuardedPrecompile(manager + 1, 3));
    try t.expect(!r.isGuardedPrecompile(manager + 2, 3));
}

test "refund rounds down, then the Prague floor applies" {
    const input = [_]u8{ 0, 1 };
    try t.expectEqual(51, r.c757110.transactionGasUsed(.berlin, &input, 101, 90));
    try t.expectEqual(81, r.c757110.transactionGasUsed(.london, &input, 101, 90));
    try t.expectEqual(21050, r.c757110.transactionGasUsed(.prague, &input, 22_000, 4000));
    try t.expectEqual(21900, r.c757110.transactionGasUsed(.osaka, &input, 22_000, 100));
}
