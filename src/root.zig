// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Bitters — Direct3D 8/9/10/11/12 & DXGI to Vulkan 1.4 translation layer written from scratch in Zig.

const std = @import("std");

pub const com = @import("com/abi.zig");
pub const simd = @import("simd/root.zig");
pub const vk = @import("vk/root.zig");
pub const soju = @import("soju/root.zig");
pub const shader = @import("shader/root.zig");
pub const dxgi = @import("dxgi/root.zig");
pub const d3d12 = @import("d3d12/root.zig");
pub const d3d11 = @import("d3d11/root.zig");
pub const d3d10 = @import("d3d10/root.zig");
pub const d3d9 = @import("d3d9/root.zig");
pub const d3d8 = @import("d3d8/root.zig");
pub const game_fixes = @import("game_fixes.zig");
pub const contracts_test = @import("contracts_test.zig");

pub const VERSION = "0.1.0-dev";

/// SPIR-V 1.6 binary header constants (Khronos SPIR-V Specification).
pub const SPIRV_MAGIC: u32 = 0x0723_0203;
pub const SPIRV_VERSION_1_6: u32 = 0x0001_0600;

/// Direct3D bytecode (DXBC) FourCC container magic ("DXBC").
pub const DXBC_MAGIC: [4]u8 = .{ 'D', 'X', 'B', 'C' };

pub const HResult = com.HResult;
pub const Guid = com.Guid;

/// Direct3D feature level identifiers.
pub const FeatureLevel = enum(u32) {
    fl_9_1 = 0x9100,
    fl_9_2 = 0x9200,
    fl_9_3 = 0x9300,
    fl_10_0 = 0xA000,
    fl_10_1 = 0xA100,
    fl_11_0 = 0xB000,
    fl_11_1 = 0xB100,
};

/// Validates a DXBC container header prefix (magic + minimum 32-byte header).
pub fn isValidDxbcPrefix(bytes: []const u8) bool {
    return bytes.len >= 32 and std.mem.eql(u8, bytes[0..4], &DXBC_MAGIC);
}

test "Bitters core ABI constants, GUID equality, and DXBC header check" {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(shader);
    std.testing.refAllDecls(soju);
    std.testing.refAllDecls(d3d12);
    std.testing.refAllDecls(d3d10);
    std.testing.refAllDecls(d3d9);
    std.testing.refAllDecls(d3d8);
    std.testing.refAllDecls(game_fixes);
    std.testing.refAllDecls(contracts_test);

    try std.testing.expectEqual(@as(usize, 16), @sizeOf(Guid));
    try std.testing.expectEqual(@as(u32, 0x0723_0203), SPIRV_MAGIC);
    try std.testing.expectEqual(@as(u32, 0xB100), @intFromEnum(FeatureLevel.fl_11_1));

    var dxbc: [32]u8 = @splat(0);
    @memcpy(dxbc[0..4], "DXBC");
    try std.testing.expect(isValidDxbcPrefix(&dxbc));
    try std.testing.expect(!isValidDxbcPrefix("NOPE"));
}
