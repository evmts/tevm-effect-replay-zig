//! Print one line of replay metadata. All integers are unsigned decimal.
const std = @import("std");
const replay = @import("tevm_replay");

fn decimal(s: []const u8) ?u64 {
    if (s.len == 0) return null;
    for (s) |c| if (!std.ascii.isDigit(c)) return null;
    return std.fmt.parseInt(u64, s, 10) catch null;
}

fn usage() u8 {
    std.debug.print("usage: tevm-replay-rules (npm_2_0_1|c757110) CHAIN_ID UNIX_SECONDS\n", .{});
    return 2;
}

pub fn main(init: std.process.Init) !u8 {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len != 4) return usage();
    const profile = std.meta.stringToEnum(replay.Profile, args[1]) orelse return usage();
    const chain = decimal(args[2]) orelse return usage();
    const time = decimal(args[3]) orelse return usage();
    const rules = replay.rulesAt(profile, chain, time);
    var buffer: [1024]u8 = undefined;
    var out = std.Io.File.stdout().writerStreaming(init.io, &buffer);
    // A JSON number would lose precision in JavaScript above 2^53 - 1.
    var id: [20]u8 = undefined;
    try std.json.Stringify.value(.{
        .chainId = try std.fmt.bufPrint(&id, "{d}", .{chain}),
        .isOpStack = rules.isOpStack,
        .opFork = rules.opFork,
        .evmFork = rules.evmFork,
        .p256Verify = rules.p256Verify,
        .b20 = rules.b20,
        .b20Version = rules.b20Version,
        .isOsaka = rules.isOsaka,
        .isPrague = rules.isPrague,
        .isCancun = rules.isCancun,
        .isShanghai = rules.isShanghai,
    }, .{}, &out.interface);
    try out.interface.writeByte('\n');
    try out.interface.flush();
    return 0;
}
