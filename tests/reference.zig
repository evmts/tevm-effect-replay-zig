//! Compare with the original JavaScript functions, including full-width prices.
const std = @import("std");
const t = std.testing;
const r = @import("tevm_replay");

const Text = []const u8;
const Cases = struct {
    prices: []const struct { base: Text, price: ?Text, cap: ?Text, tip: ?Text, expected: Text },
    inputs: []const struct { bytes: Text, create: bool, shanghai: bool, addresses: u32, slots: u32, auth: u32, expected: u128, floor: u128 },
    addresses: []const struct { hex: Text, version: u2, token: bool, guarded: bool },
    receipts: []const struct { bytes: Text, fork: r.EvmFork, spent: Text, refund: Text, expected: Text },
};

fn number(s: Text) !u256 {
    return std.fmt.parseInt(u256, s, 10);
}

fn optional(s: ?Text) !?u256 {
    return if (s) |value| try number(value) else null;
}

test "replay locked reference cases" {
    const parsed = try std.json.parseFromSlice(Cases, t.allocator, @embedFile(".ref/cases.json"), .{});
    defer parsed.deinit();
    const cases = parsed.value;
    var buf: [1024]u8 = undefined;
    for (cases.prices, 0..) |item, index| {
        errdefer std.debug.print("fee case {d}\n", .{index});
        const actual = r.effectiveGasPrice(.{
            .base_fee = try number(item.base),
            .gas_price = try optional(item.price),
            .max_fee = try optional(item.cap),
            .priority_fee = try optional(item.tip),
        });
        try t.expectEqual(try number(item.expected), actual);
    }
    for (cases.inputs, 0..) |item, index| {
        errdefer std.debug.print("intrinsic case {d}\n", .{index});
        const data = try std.fmt.hexToBytes(&buf, item.bytes);
        const cost = r.intrinsicGas(.{
            .input = data,
            .create = item.create,
            .shanghai = item.shanghai,
            .addresses = item.addresses,
            .slots = item.slots,
            .authorizations = item.auth,
        });
        try t.expectEqual(item.expected, cost);
        try t.expectEqual(item.floor, r.c757110.calldataFloorGas(data));
    }
    for (cases.addresses, 0..) |item, index| {
        errdefer std.debug.print("address case {d}\n", .{index});
        const address = try std.fmt.parseInt(u160, item.hex, 16);
        try t.expectEqual(item.token, r.isB20Address(address));
        try t.expectEqual(item.guarded, r.isGuardedPrecompile(address, item.version));
    }
    for (cases.receipts, 0..) |item, index| {
        errdefer std.debug.print("receipt case {d}\n", .{index});
        const data = try std.fmt.hexToBytes(&buf, item.bytes);
        const actual = r.c757110.transactionGasUsed(item.fork, data, try number(item.spent), try number(item.refund));
        try t.expectEqual(try number(item.expected), actual);
    }
}
