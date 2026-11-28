// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Bitters — Clean-room Direct3D 8/9/10/11 & DXGI to Vulkan 1.4 translation layer.

const std = @import("std");

pub const VERSION = "0.1.0-dev";

/// SPIR-V 1.6 binary header constants (Khronos SPIR-V Specification).
pub const SPIRV_MAGIC: u32 = 0x0723_0203;
pub const SPIRV_VERSION_1_6: u32 = 0x0001_0600;

/// Direct3D bytecode (DXBC) FourCC container magic ("DXBC").
pub const DXBC_MAGIC: [4]u8 = .{ 'D', 'X', 'B', 'C' };

/// Standard COM HRESULT status codes used across DXGI and Direct3D.
pub const HResult = struct {
    pub const S_OK: i32 = 0;
    pub const S_FALSE: i32 = 1;
    pub const E_NOTIMPL: i32 = @bitCast(@as(u32, 0x8000_4001));
    pub const E_NOINTERFACE: i32 = @bitCast(@as(u32, 0x8000_4002));
    pub const E_POINTER: i32 = @bitCast(@as(u32, 0x8000_4003));
    pub const E_FAIL: i32 = @bitCast(@as(u32, 0x8000_4005));
    pub const E_INVALIDARG: i32 = @bitCast(@as(u32, 0x8007_0057));
    pub const E_OUTOFMEMORY: i32 = @bitCast(@as(u32, 0x8007_000E));
    pub const DXGI_ERROR_NOT_FOUND: i32 = @bitCast(@as(u32, 0x887A_0002));
    pub const DXGI_ERROR_UNSUPPORTED: i32 = @bitCast(@as(u32, 0x887A_0004));
};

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

/// Standard 16-byte Windows COM GUID layout.
pub const Guid = extern struct {
    data1: u32,
    data2: u16,
    data3: u16,
    data4: [8]u8,

    pub fn eql(a: Guid, b: Guid) bool {
        return std.mem.eql(u8, std.mem.asBytes(&a), std.mem.asBytes(&b));
    }
};

/// Validates a DXBC container header prefix (magic + minimum 32-byte header).
pub fn isValidDxbcPrefix(bytes: []const u8) bool {
    return bytes.len >= 32 and std.mem.eql(u8, bytes[0..4], &DXBC_MAGIC);
}

test "Bitters core ABI constants, GUID equality, and DXBC header check" {
    try std.testing.expectEqual(@as(usize, 16), @sizeOf(Guid));
    try std.testing.expectEqual(@as(u32, 0x0723_0203), SPIRV_MAGIC);
    try std.testing.expectEqual(@as(u32, 0xB100), @intFromEnum(FeatureLevel.fl_11_1));

    const g1 = Guid{ .data1 = 0x12345678, .data2 = 0x9abc, .data3 = 0xdef0, .data4 = .{ 1, 2, 3, 4, 5, 6, 7, 8 } };
    const g2 = g1;
    try std.testing.expect(g1.eql(g2));

    var dxbc: [32]u8 = @splat(0);
    @memcpy(dxbc[0..4], "DXBC");
    try std.testing.expect(isValidDxbcPrefix(&dxbc));
    try std.testing.expect(!isValidDxbcPrefix("NOPE"));
}
