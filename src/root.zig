//! Deterministic replay metadata for two explicitly selected @tevm/effect builds.
//! No state, storage, validation of transactions or network access.
const std = @import("std");
const base = @import("base.zig");

/// Both artifacts identify themselves as 2.0.1. Never infer this from a version.
pub const Profile = enum { npm_2_0_1, c757110 };
pub const OpFork = enum { regolith, canyon, delta, ecotone, fjord, granite, holocene, isthmus, jovian, azul, beryl, cobalt, denim };
pub const EvmFork = enum { istanbul, berlin, london, merge, shanghai, cancun, prague, osaka };

/// Matches the replay API. The booleans are metadata only.
pub const Rules = struct {
    chainId: u64,
    isOpStack: bool,
    opFork: ?OpFork,
    evmFork: EvmFork,
    p256Verify: bool,
    b20: bool,
    b20Version: u2,
    isOsaka: bool,
    isPrague: bool,
    isCancun: bool,
    isShanghai: bool,
};

/// Equivalent to replayRulesAt(chainConfigForId(chain_id), timestamp).
/// The two built-in Base schedules use Regolith from zero. Unknown chains
/// use Osaka, even at timestamp zero. The npm artifact also selects Osaka
/// for Ethereum at every timestamp. Neither fallback validates the chain.
pub fn rulesAt(profile: Profile, chain_id: u64, timestamp: u64) Rules {
    const op = switch (chain_id) {
        8453 => baseFork(&base.mainnet, timestamp),
        84532 => baseFork(if (profile == .npm_2_0_1) base.sepolia[0..@backingInt(OpFork.isthmus)] else &base.sepolia, timestamp),
        else => null,
    };
    const evm: EvmFork = if (op) |f| switch (f) {
        .regolith => .merge,
        .canyon, .delta => .shanghai,
        .ecotone, .fjord, .granite, .holocene => .cancun,
        .isthmus, .jovian => .prague,
        .azul, .beryl, .cobalt, .denim => .osaka,
    } else if (chain_id == 1 and profile == .c757110) ethereumFork(timestamp) else .osaka;
    const version: u2 = if (op) |f| switch (f) {
        .beryl => 1,
        .cobalt => 2,
        .denim => 3,
        else => 0,
    } else 0;
    return .{
        .chainId = chain_id,
        .isOpStack = op != null,
        .opFork = op,
        .evmFork = evm,
        .p256Verify = evm == .osaka or (op != null and @backingInt(op.?) >= @backingInt(OpFork.fjord)),
        .b20 = version != 0,
        .b20Version = version,
        .isOsaka = evm == .osaka,
        .isPrague = @backingInt(evm) >= @backingInt(EvmFork.prague),
        .isCancun = @backingInt(evm) >= @backingInt(EvmFork.cancun),
        .isShanghai = @backingInt(evm) >= @backingInt(EvmFork.shanghai),
    };
}

fn baseFork(schedule: []const u64, timestamp: u64) OpFork {
    var active: OpFork = .regolith;
    for (schedule, 1..) |at, index| {
        if (timestamp < at) break;
        active = @fromBackingInt(@intCast(index));
    }
    return active;
}

fn ethereumFork(timestamp: u64) EvmFork {
    const starts = [_]u64{ 1618481223, 1628166822, 1663224179, 1681338455, 1710338135, 1746612311, 1764798551 };
    var active: EvmFork = .istanbul;
    for (starts, 1..) |at, index| {
        if (timestamp < at) break;
        active = @fromBackingInt(@intCast(index));
    }
    return active;
}

/// A present zero is different from an absent field.
pub const Fees = struct {
    base_fee: u256,
    gas_price: ?u256 = null,
    max_fee: ?u256 = null,
    priority_fee: ?u256 = null,
};

/// Match the replay helper, including its behavior when the cap is below base.
/// This does not decide whether a transaction is valid.
pub fn effectiveGasPrice(fees: Fees) u256 {
    const cap = fees.max_fee orelse return fees.gas_price orelse fees.base_fee;
    const room = cap -| fees.base_fee;
    return fees.base_fee + @min(fees.priority_fee orelse 0, room);
}

pub const Intrinsic = struct {
    input: []const u8,
    create: bool,
    shanghai: bool,
    addresses: u32 = 0,
    slots: u32 = 0,
    authorizations: u32 = 0,
};

/// Compute the upstream helper's intrinsic cost from raw bytes and counts.
/// Even on a 64-bit target the largest terms fit comfortably in u128.
pub fn intrinsicGas(context: Intrinsic) u128 {
    var amount: u128 = if (context.create) 53_000 else 21_000;
    for (context.input) |byte| amount += @as(u128, if (byte == 0) 4 else 16);
    if (context.create and context.shanghai) {
        const words = (@as(u128, context.input.len) + 31) / 32;
        amount += 2 * words;
    }
    return amount + 2400 * @as(u128, context.addresses) + 1900 * @as(u128, context.slots) +
        25_000 * @as(u128, context.authorizations);
}

/// Test whether a normalized, big-endian 20-byte address belongs to the
/// B20 range or to one of the three special addresses in the replay module.
pub fn isB20Address(address: u160) bool {
    return switch (address) {
        0xb20f000000000000000000000000000000000000,
        0x8453000000000000000000000000000000000001,
        0x8453000000000000000000000000000000000002,
        => true,
        else => address >> 80 == 0xb2000000000000000000,
    };
}

/// Classify an address for the replay metadata version returned by rulesAt.
pub fn isGuardedPrecompile(address: u160, version: u2) bool {
    if (version == 0) return false;
    if (isB20Address(address)) return true;
    return version >= 2 and (address == 0x813000000000000000000000000000000000aa01 or
        address == 0x813000000000000000000000000000000000aa02);
}

/// These helpers were introduced after the npm 2.0.1 artifact.
pub const c757110 = struct {
    pub fn calldataFloorGas(input: []const u8) u128 {
        var gas: u128 = 21_000;
        for (input) |byte| gas += @as(u128, if (byte == 0) 10 else 40);
        return gas;
    }

    /// Apply the refund cap first. Apply the calldata floor from Prague.
    pub fn transactionGasUsed(fork: EvmFork, input: []const u8, spent: u256, refund: u256) u256 {
        const london = @backingInt(fork) >= @backingInt(EvmFork.london);
        const cap = spent / @as(u256, if (london) 5 else 2);
        const used = spent - @min(refund, cap);
        if (@backingInt(fork) < @backingInt(EvmFork.prague)) return used;
        return @max(used, calldataFloorGas(input));
    }
};

test {
    _ = @import("tests.zig");
}
