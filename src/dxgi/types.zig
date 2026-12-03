// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Windows DXGI ABI types, enums, descriptors, and DXGI_FORMAT <-> VkFormat mapping.

const std = @import("std");
const vk = @import("../vk/types.zig");

pub const LUID = extern struct {
    LowPart: u32 = 0,
    HighPart: i32 = 0,
};

pub const RECT = extern struct {
    left: i32 = 0,
    top: i32 = 0,
    right: i32 = 0,
    bottom: i32 = 0,
};

pub const DXGI_RATIONAL = extern struct {
    Numerator: u32 = 0,
    Denominator: u32 = 1,
};

pub const DXGI_SAMPLE_DESC = extern struct {
    Count: u32 = 1,
    Quality: u32 = 0,
};

pub const DXGI_RGBA = extern struct {
    r: f32 = 0,
    g: f32 = 0,
    b: f32 = 0,
    a: f32 = 1,
};

pub const DXGI_FORMAT = enum(u32) {
    UNKNOWN = 0,
    R32G32B32A32_TYPELESS = 1,
    R32G32B32A32_FLOAT = 2,
    R32G32B32A32_UINT = 3,
    R32G32B32A32_SINT = 4,
    R32G32B32_TYPELESS = 5,
    R32G32B32_FLOAT = 6,
    R32G32B32_UINT = 7,
    R32G32B32_SINT = 8,
    R16G16B16A16_TYPELESS = 9,
    R16G16B16A16_FLOAT = 10,
    R16G16B16A16_UNORM = 11,
    R16G16B16A16_UINT = 12,
    R16G16B16A16_SNORM = 13,
    R16G16B16A16_SINT = 14,
    R32G32_TYPELESS = 15,
    R32G32_FLOAT = 16,
    R32G32_UINT = 17,
    R32G32_SINT = 18,
    R32G8X24_TYPELESS = 19,
    D32_FLOAT_S8X24_UINT = 20,
    R32_FLOAT_X8X24_TYPELESS = 21,
    X32_TYPELESS_G8X24_UINT = 22,
    R10G10B10A2_TYPELESS = 23,
    R10G10B10A2_UNORM = 24,
    R10G10B10A2_UINT = 25,
    R11G11B10_FLOAT = 26,
    R8G8B8A8_TYPELESS = 27,
    R8G8B8A8_UNORM = 28,
    R8G8B8A8_UNORM_SRGB = 29,
    R8G8B8A8_UINT = 30,
    R8G8B8A8_SNORM = 31,
    R8G8B8A8_SINT = 32,
    R16G16_TYPELESS = 33,
    R16G16_FLOAT = 34,
    R16G16_UNORM = 35,
    R16G16_UINT = 36,
    R16G16_SNORM = 37,
    R16G16_SINT = 38,
    R32_TYPELESS = 39,
    D32_FLOAT = 40,
    R32_FLOAT = 41,
    R32_UINT = 42,
    R32_SINT = 43,
    R24G8_TYPELESS = 44,
    D24_UNORM_S8_UINT = 45,
    R24_UNORM_X8_TYPELESS = 46,
    X24_TYPELESS_G8_UINT = 47,
    R8G8_TYPELESS = 48,
    R8G8_UNORM = 49,
    R8G8_UINT = 50,
    R8G8_SNORM = 51,
    R8G8_SINT = 52,
    R16_TYPELESS = 53,
    R16_FLOAT = 54,
    D16_UNORM = 55,
    R16_UNORM = 56,
    R16_UINT = 57,
    R16_SNORM = 58,
    R16_SINT = 59,
    R8_TYPELESS = 60,
    R8_UNORM = 61,
    R8_UINT = 62,
    R8_SNORM = 63,
    R8_SINT = 64,
    A8_UNORM = 65,
    R9G9B9E5_SHAREDEXP = 67,
    BC1_TYPELESS = 70,
    BC1_UNORM = 71,
    BC1_UNORM_SRGB = 72,
    BC2_TYPELESS = 73,
    BC2_UNORM = 74,
    BC2_UNORM_SRGB = 75,
    BC3_TYPELESS = 76,
    BC3_UNORM = 77,
    BC3_UNORM_SRGB = 78,
    BC4_TYPELESS = 79,
    BC4_UNORM = 80,
    BC4_SNORM = 81,
    BC5_TYPELESS = 82,
    BC5_UNORM = 83,
    BC5_SNORM = 84,
    B5G6R5_UNORM = 85,
    B5G5R5A1_UNORM = 86,
    B8G8R8A8_UNORM = 87,
    B8G8R8X8_UNORM = 88,
    B8G8R8A8_TYPELESS = 90,
    B8G8R8A8_UNORM_SRGB = 91,
    BC6H_TYPELESS = 94,
    BC6H_UF16 = 95,
    BC6H_SF16 = 96,
    BC7_TYPELESS = 97,
    BC7_UNORM = 98,
    BC7_UNORM_SRGB = 99,
    _,
};

pub const DXGI_MODE_SCANLINE_ORDER = enum(u32) {
    UNSPECIFIED = 0,
    PROGRESSIVE = 1,
    UPPER_FIELD_FIRST = 2,
    LOWER_FIELD_FIRST = 3,
};

pub const DXGI_MODE_SCALING = enum(u32) {
    UNSPECIFIED = 0,
    CENTERED = 1,
    STRETCHED = 2,
};

pub const DXGI_MODE_ROTATION = enum(u32) {
    UNSPECIFIED = 0,
    IDENTITY = 1,
    ROTATE90 = 2,
    ROTATE180 = 3,
    ROTATE270 = 4,
};

pub const DXGI_SWAP_EFFECT = enum(u32) {
    DISCARD = 0,
    SEQUENTIAL = 1,
    FLIP_SEQUENTIAL = 3,
    FLIP_DISCARD = 4,
    _,
};

pub const DXGI_SCALING = enum(u32) {
    STRETCH = 0,
    NONE = 1,
    ASPECT_RATIO_STRETCH = 2,
};

pub const DXGI_ALPHA_MODE = enum(u32) {
    UNSPECIFIED = 0,
    PREMULTIPLIED = 1,
    STRAIGHT = 2,
    IGNORE = 3,
};

pub const DXGI_PRESENT_ALLOW_TEARING: u32 = 0x0000_0200;
pub const DXGI_SWAP_CHAIN_FLAG_FRAME_LATENCY_WAITABLE_OBJECT: u32 = 0x0000_0040;
pub const DXGI_SWAP_CHAIN_FLAG_ALLOW_TEARING: u32 = 0x0000_0800;
pub const DXGI_SWAP_CHAIN_COLOR_SPACE_SUPPORT_FLAG_PRESENT: u32 = 0x0000_0001;

pub const DXGI_COLOR_SPACE_RGB_FULL_G22_NONE_P709: u32 = 0;
pub const DXGI_COLOR_SPACE_RGB_FULL_G10_NONE_P709: u32 = 1;
pub const DXGI_COLOR_SPACE_RGB_FULL_G2084_NONE_P2020: u32 = 12;

/// Maps DXGI_COLOR_SPACE_TYPE to the corresponding Vulkan VkColorSpaceKHR.
pub fn dxgiColorSpaceToVk(cs: u32) ?vk.ColorSpaceKHR {
    return switch (cs) {
        DXGI_COLOR_SPACE_RGB_FULL_G22_NONE_P709 => .srgb_nonlinear_khr,
        DXGI_COLOR_SPACE_RGB_FULL_G10_NONE_P709 => .extended_srgb_linear_ext,
        DXGI_COLOR_SPACE_RGB_FULL_G2084_NONE_P2020 => .hdr10_st2084_ext,
        else => null,
    };
}

pub const DXGI_MATRIX_3X2_F = extern struct {
    _11: f32 = 1.0,
    _12: f32 = 0.0,
    _21: f32 = 0.0,
    _22: f32 = 1.0,
    _31: f32 = 0.0,
    _32: f32 = 0.0,
};

pub const DXGI_MODE_DESC = extern struct {
    Width: u32 = 0,
    Height: u32 = 0,
    RefreshRate: DXGI_RATIONAL = .{},
    Format: DXGI_FORMAT = .UNKNOWN,
    ScanlineOrdering: DXGI_MODE_SCANLINE_ORDER = .UNSPECIFIED,
    Scaling: DXGI_MODE_SCALING = .UNSPECIFIED,
};

pub const DXGI_ADAPTER_DESC = extern struct {
    Description: [128]u16 = @splat(0),
    VendorId: u32 = 0,
    DeviceId: u32 = 0,
    SubSysId: u32 = 0,
    Revision: u32 = 0,
    DedicatedVideoMemory: usize = 0,
    DedicatedSystemMemory: usize = 0,
    SharedSystemMemory: usize = 0,
    AdapterLuid: LUID = .{},
};

pub const DXGI_ADAPTER_DESC1 = extern struct {
    Description: [128]u16 = @splat(0),
    VendorId: u32 = 0,
    DeviceId: u32 = 0,
    SubSysId: u32 = 0,
    Revision: u32 = 0,
    DedicatedVideoMemory: usize = 0,
    DedicatedSystemMemory: usize = 0,
    SharedSystemMemory: usize = 0,
    AdapterLuid: LUID = .{},
    Flags: u32 = 0,
};

pub const DXGI_OUTPUT_DESC = extern struct {
    DeviceName: [32]u16 = @splat(0),
    DesktopCoordinates: RECT = .{},
    AttachedToDesktop: i32 = 1,
    Rotation: DXGI_MODE_ROTATION = .IDENTITY,
    Monitor: ?*anyopaque = null,
};

pub const DXGI_SWAP_CHAIN_DESC = extern struct {
    BufferDesc: DXGI_MODE_DESC = .{},
    SampleDesc: DXGI_SAMPLE_DESC = .{},
    BufferUsage: u32 = 0,
    BufferCount: u32 = 2,
    OutputWindow: ?*anyopaque = null,
    Windowed: i32 = 1,
    SwapEffect: DXGI_SWAP_EFFECT = .FLIP_DISCARD,
    Flags: u32 = 0,
};

pub const DXGI_SWAP_CHAIN_DESC1 = extern struct {
    Width: u32 = 0,
    Height: u32 = 0,
    Format: DXGI_FORMAT = .B8G8R8A8_UNORM,
    Stereo: i32 = 0,
    SampleDesc: DXGI_SAMPLE_DESC = .{},
    BufferUsage: u32 = 0,
    BufferCount: u32 = 2,
    Scaling: DXGI_SCALING = .STRETCH,
    SwapEffect: DXGI_SWAP_EFFECT = .FLIP_DISCARD,
    AlphaMode: DXGI_ALPHA_MODE = .UNSPECIFIED,
    Flags: u32 = 0,
};

pub const DXGI_SWAP_CHAIN_FULLSCREEN_DESC = extern struct {
    RefreshRate: DXGI_RATIONAL = .{},
    ScanlineOrdering: DXGI_MODE_SCANLINE_ORDER = .UNSPECIFIED,
    Scaling: DXGI_MODE_SCALING = .UNSPECIFIED,
    Windowed: i32 = 1,
};

pub const DXGI_FRAME_STATISTICS = extern struct {
    PresentCount: u32 = 0,
    PresentRefreshCount: u32 = 0,
    SyncRefreshCount: u32 = 0,
    SyncQPCTime: i64 = 0,
    SyncGPUTime: i64 = 0,
};

pub const DXGI_PRESENT_PARAMETERS = extern struct {
    DirtyRectsCount: u32 = 0,
    pDirtyRects: ?*RECT = null,
    pScrollRect: ?*RECT = null,
    pScrollOffset: ?*anyopaque = null,
};

/// Maps DXGI_FORMAT to the corresponding Vulkan VkFormat.
pub fn toVkFormat(fmt: DXGI_FORMAT) vk.Format {
    return switch (fmt) {
        .R32G32B32A32_FLOAT, .R32G32B32A32_TYPELESS => .r32g32b32a32_sfloat,
        .R32G32B32A32_UINT => .r32g32b32a32_uint,
        .R32G32B32A32_SINT => .r32g32b32a32_sint,
        .R32G32B32_FLOAT, .R32G32B32_TYPELESS => .r32g32b32_sfloat,
        .R32G32B32_UINT => .r32g32b32_uint,
        .R32G32B32_SINT => .r32g32b32_sint,
        .R16G16B16A16_FLOAT, .R16G16B16A16_TYPELESS => .r16g16b16a16_sfloat,
        .R16G16B16A16_UNORM => .r16g16b16a16_unorm,
        .R16G16B16A16_UINT => .r16g16b16a16_uint,
        .R16G16B16A16_SNORM => .r16g16b16a16_snorm,
        .R16G16B16A16_SINT => .r16g16b16a16_sint,
        .R32G32_FLOAT, .R32G32_TYPELESS => .r32g32_sfloat,
        .R32G32_UINT => .r32g32_uint,
        .R32G32_SINT => .r32g32_sint,
        .R10G10B10A2_UNORM, .R10G10B10A2_TYPELESS => .a2b10g10r10_unorm_pack32,
        .R10G10B10A2_UINT => .a2b10g10r10_uint_pack32,
        .R11G11B10_FLOAT => .b10g11r11_ufloat_pack32,
        .R8G8B8A8_UNORM, .R8G8B8A8_TYPELESS => .r8g8b8a8_unorm,
        .R8G8B8A8_UNORM_SRGB => .r8g8b8a8_srgb,
        .R8G8B8A8_UINT => .r8g8b8a8_uint,
        .R8G8B8A8_SNORM => .r8g8b8a8_snorm,
        .R8G8B8A8_SINT => .r8g8b8a8_sint,
        .B8G8R8A8_UNORM, .B8G8R8X8_UNORM, .B8G8R8A8_TYPELESS => .b8g8r8a8_unorm,
        .B8G8R8A8_UNORM_SRGB => .b8g8r8a8_srgb,
        .R16G16_FLOAT, .R16G16_TYPELESS => .r16g16_sfloat,
        .R16G16_UNORM => .r16g16_unorm,
        .R16G16_UINT => .r16g16_uint,
        .R16G16_SNORM => .r16g16_snorm,
        .R16G16_SINT => .r16g16_sint,
        .D32_FLOAT => .d32_sfloat,
        .D32_FLOAT_S8X24_UINT, .R32G8X24_TYPELESS, .R32_FLOAT_X8X24_TYPELESS, .X32_TYPELESS_G8X24_UINT => .d32_sfloat_s8_uint,
        .R32_FLOAT, .R32_TYPELESS => .r32_sfloat,
        .R32_UINT => .r32_uint,
        .R32_SINT => .r32_sint,
        .D24_UNORM_S8_UINT, .R24G8_TYPELESS, .R24_UNORM_X8_TYPELESS, .X24_TYPELESS_G8_UINT => .d24_unorm_s8_uint,
        .R8G8_UNORM, .R8G8_TYPELESS => .r8g8_unorm,
        .R8G8_UINT => .r8g8_uint,
        .R8G8_SNORM => .r8g8_snorm,
        .R8G8_SINT => .r8g8_sint,
        .R16_FLOAT, .R16_TYPELESS => .r16_sfloat,
        .D16_UNORM => .d16_unorm,
        .R16_UNORM => .r16_unorm,
        .R16_UINT => .r16_uint,
        .R16_SNORM => .r16_snorm,
        .R16_SINT => .r16_sint,
        .R8_UNORM, .R8_TYPELESS, .A8_UNORM => .r8_unorm,
        .R8_UINT => .r8_uint,
        .R8_SNORM => .r8_snorm,
        .R8_SINT => .r8_sint,
        .R9G9B9E5_SHAREDEXP => .e5b9g9r9_ufloat_pack32,
        .BC1_UNORM, .BC1_TYPELESS => .bc1_rgba_unorm_block,
        .BC1_UNORM_SRGB => .bc1_rgba_srgb_block,
        .BC2_UNORM, .BC2_TYPELESS => .bc2_unorm_block,
        .BC2_UNORM_SRGB => .bc2_srgb_block,
        .BC3_UNORM, .BC3_TYPELESS => .bc3_unorm_block,
        .BC3_UNORM_SRGB => .bc3_srgb_block,
        .BC4_UNORM, .BC4_TYPELESS => .bc4_unorm_block,
        .BC4_SNORM => .bc4_snorm_block,
        .BC5_UNORM, .BC5_TYPELESS => .bc5_unorm_block,
        .BC5_SNORM => .bc5_snorm_block,
        .B5G6R5_UNORM => .r5g6b5_unorm_pack16,
        .B5G5R5A1_UNORM => .a1r5g5b5_unorm_pack16,
        .BC6H_UF16, .BC6H_TYPELESS => .bc6h_ufloat_block,
        .BC6H_SF16 => .bc6h_sfloat_block,
        .BC7_UNORM, .BC7_TYPELESS => .bc7_unorm_block,
        .BC7_UNORM_SRGB => .bc7_srgb_block,
        else => .undefined,
    };
}

/// Returns true when the DXGI format supports typed Unordered Access Views (D3D11_FORMAT_SUPPORT_TYPED_UNORDERED_ACCESS_VIEW).
pub fn supportsTypedUav(fmt: DXGI_FORMAT) bool {
    return switch (fmt) {
        .R32G32B32A32_FLOAT,
        .R32G32B32A32_UINT,
        .R32G32B32A32_SINT,
        .R32G32B32A32_TYPELESS,
        .R16G16B16A16_FLOAT,
        .R16G16B16A16_UNORM,
        .R16G16B16A16_UINT,
        .R16G16B16A16_SNORM,
        .R16G16B16A16_SINT,
        .R16G16B16A16_TYPELESS,
        .R32G32_FLOAT,
        .R32G32_UINT,
        .R32G32_SINT,
        .R32G32_TYPELESS,
        .R10G10B10A2_UNORM,
        .R10G10B10A2_UINT,
        .R10G10B10A2_TYPELESS,
        .R11G11B10_FLOAT,
        .R8G8B8A8_UNORM,
        .R8G8B8A8_UINT,
        .R8G8B8A8_SNORM,
        .R8G8B8A8_SINT,
        .R8G8B8A8_TYPELESS,
        .B8G8R8A8_UNORM,
        .B8G8R8A8_TYPELESS,
        .R16G16_FLOAT,
        .R16G16_UNORM,
        .R16G16_UINT,
        .R16G16_SNORM,
        .R16G16_SINT,
        .R16G16_TYPELESS,
        .R32_FLOAT,
        .R32_UINT,
        .R32_SINT,
        .R32_TYPELESS,
        .R8G8_UNORM,
        .R8G8_UINT,
        .R8G8_SNORM,
        .R8G8_SINT,
        .R8G8_TYPELESS,
        .R16_FLOAT,
        .R16_UNORM,
        .R16_UINT,
        .R16_SNORM,
        .R16_SINT,
        .R16_TYPELESS,
        .R8_UNORM,
        .R8_UINT,
        .R8_SNORM,
        .R8_SINT,
        .R8_TYPELESS,
        .A8_UNORM,
        => true,
        else => false,
    };
}

/// Copies an ASCII/UTF-8 string into a UTF-16LE fixed Windows descriptor buffer.
pub fn copyAsciiToUtf16(comptime N: usize, dst: *[N]u16, src: []const u8) void {
    @memset(dst, 0);
    const len = @min(src.len, N - 1);
    for (0..len) |i| {
        if (src[i] == 0) break;
        dst[i] = src[i];
    }
}

test "DXGI format mapping and UTF-16 descriptor helper" {
    try std.testing.expectEqual(vk.Format.b8g8r8a8_unorm, toVkFormat(.B8G8R8A8_UNORM));
    try std.testing.expectEqual(vk.Format.r8g8b8a8_srgb, toVkFormat(.R8G8B8A8_UNORM_SRGB));
    try std.testing.expectEqual(vk.Format.d32_sfloat, toVkFormat(.D32_FLOAT));
    try std.testing.expectEqual(vk.Format.bc7_unorm_block, toVkFormat(.BC7_UNORM));

    var desc: [32]u16 = undefined;
    copyAsciiToUtf16(32, &desc, "Bitters GPU");
    try std.testing.expectEqual(@as(u16, 'B'), desc[0]);
    try std.testing.expectEqual(@as(u16, 'U'), desc[10]);
    try std.testing.expectEqual(@as(u16, 0), desc[11]);
}
