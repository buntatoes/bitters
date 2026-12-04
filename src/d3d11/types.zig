// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Windows Direct3D 11 ABI types, enums, and descriptor structures.

const std = @import("std");
const dxgi = @import("../dxgi/types.zig");

pub const D3D11_SDK_VERSION: u32 = 7;

pub const D3D_DRIVER_TYPE = enum(u32) {
    UNKNOWN = 0,
    HARDWARE = 1,
    REFERENCE = 2,
    NULL = 3,
    SOFTWARE = 4,
    WARP = 5,
};

pub const D3D_PRIMITIVE_TOPOLOGY = enum(u32) {
    UNDEFINED = 0,
    POINTLIST = 1,
    LINELIST = 2,
    LINESTRIP = 3,
    TRIANGLELIST = 4,
    TRIANGLESTRIP = 5,
    _,
};

pub const D3D11_USAGE = enum(u32) {
    DEFAULT = 0,
    IMMUTABLE = 1,
    DYNAMIC = 2,
    STAGING = 3,
};

pub const D3D11_BIND_FLAG = struct {
    pub const VERTEX_BUFFER: u32 = 0x1;
    pub const INDEX_BUFFER: u32 = 0x2;
    pub const CONSTANT_BUFFER: u32 = 0x4;
    pub const SHADER_RESOURCE: u32 = 0x8;
    pub const STREAM_OUTPUT: u32 = 0x10;
    pub const RENDER_TARGET: u32 = 0x20;
    pub const DEPTH_STENCIL: u32 = 0x40;
    pub const UNORDERED_ACCESS: u32 = 0x80;
};

pub const D3D11_CPU_ACCESS_FLAG = struct {
    pub const WRITE: u32 = 0x10000;
    pub const READ: u32 = 0x20000;
};

pub const D3D11_MAP = enum(u32) {
    READ = 1,
    WRITE = 2,
    READ_WRITE = 3,
    WRITE_DISCARD = 4,
    WRITE_NO_OVERWRITE = 5,
};

pub const D3D11_RESOURCE_DIMENSION = enum(u32) {
    UNKNOWN = 0,
    BUFFER = 1,
    TEXTURE1D = 2,
    TEXTURE2D = 3,
    TEXTURE3D = 4,
};

pub const D3D11_CLEAR_FLAG = struct {
    pub const DEPTH: u32 = 0x1;
    pub const STENCIL: u32 = 0x2;
};

pub const D3D11_VIEWPORT = extern struct {
    TopLeftX: f32 = 0,
    TopLeftY: f32 = 0,
    Width: f32 = 0,
    Height: f32 = 0,
    MinDepth: f32 = 0,
    MaxDepth: f32 = 1,
};

pub const D3D11_RECT = extern struct {
    left: i32 = 0,
    top: i32 = 0,
    right: i32 = 0,
    bottom: i32 = 0,
};

pub const D3D11_APPEND_ALIGNED_ELEMENT: u32 = 0xFFFF_FFFF;

pub const D3D11_BOX = extern struct {
    left: u32 = 0,
    top: u32 = 0,
    front: u32 = 0,
    right: u32 = 0,
    bottom: u32 = 0,
    back: u32 = 1,
};

pub const D3D11_SUBRESOURCE_DATA = extern struct {
    pSysMem: ?*const anyopaque = null,
    SysMemPitch: u32 = 0,
    SysMemSlicePitch: u32 = 0,
};

pub const D3D11_MAPPED_SUBRESOURCE = extern struct {
    pData: ?*anyopaque = null,
    RowPitch: u32 = 0,
    DepthPitch: u32 = 0,
};

pub const D3D11_BUFFER_DESC = extern struct {
    ByteWidth: u32 = 0,
    Usage: D3D11_USAGE = .DEFAULT,
    BindFlags: u32 = 0,
    CPUAccessFlags: u32 = 0,
    MiscFlags: u32 = 0,
    StructureByteStride: u32 = 0,
};

pub const D3D11_TEXTURE1D_DESC = extern struct {
    Width: u32 = 0,
    MipLevels: u32 = 1,
    ArraySize: u32 = 1,
    Format: dxgi.DXGI_FORMAT = .R8G8B8A8_UNORM,
    Usage: D3D11_USAGE = .DEFAULT,
    BindFlags: u32 = 0,
    CPUAccessFlags: u32 = 0,
    MiscFlags: u32 = 0,
};

pub const D3D11_TEXTURE2D_DESC = extern struct {
    Width: u32 = 0,
    Height: u32 = 0,
    MipLevels: u32 = 1,
    ArraySize: u32 = 1,
    Format: dxgi.DXGI_FORMAT = .R8G8B8A8_UNORM,
    SampleDesc: dxgi.DXGI_SAMPLE_DESC = .{},
    Usage: D3D11_USAGE = .DEFAULT,
    BindFlags: u32 = 0,
    CPUAccessFlags: u32 = 0,
    MiscFlags: u32 = 0,
};

pub const D3D11_INPUT_ELEMENT_DESC = extern struct {
    SemanticName: ?[*:0]const u8 = null,
    SemanticIndex: u32 = 0,
    Format: dxgi.DXGI_FORMAT = .UNKNOWN,
    InputSlot: u32 = 0,
    AlignedByteOffset: u32 = 0,
    InputSlotClass: u32 = 0,
    InstanceDataStepRate: u32 = 0,
};

pub const D3D11_RASTERIZER_DESC = extern struct {
    FillMode: u32 = 3, // SOLID
    CullMode: u32 = 3, // BACK
    FrontCounterClockwise: i32 = 0,
    DepthBias: i32 = 0,
    DepthBiasClamp: f32 = 0,
    SlopeScaledDepthBias: f32 = 0,
    DepthClipEnable: i32 = 1,
    ScissorEnable: i32 = 0,
    MultisampleEnable: i32 = 0,
    AntialiasedLineEnable: i32 = 0,
};

pub const D3D11_RASTERIZER_DESC1 = extern struct {
    FillMode: u32 = 3, // SOLID
    CullMode: u32 = 3, // BACK
    FrontCounterClockwise: i32 = 0,
    DepthBias: i32 = 0,
    DepthBiasClamp: f32 = 0,
    SlopeScaledDepthBias: f32 = 0,
    DepthClipEnable: i32 = 1,
    ScissorEnable: i32 = 0,
    MultisampleEnable: i32 = 0,
    AntialiasedLineEnable: i32 = 0,
    ForcedSampleCount: u32 = 0,
};

pub const D3D11_RENDER_TARGET_BLEND_DESC = extern struct {
    BlendEnable: i32 = 0,
    SrcBlend: u32 = 2,
    DestBlend: u32 = 1,
    BlendOp: u32 = 1,
    SrcBlendAlpha: u32 = 2,
    DestBlendAlpha: u32 = 1,
    BlendOpAlpha: u32 = 1,
    RenderTargetWriteMask: u8 = 0x0F,
};

pub const D3D11_RENDER_TARGET_BLEND_DESC1 = extern struct {
    BlendEnable: i32 = 0,
    LogicOpEnable: i32 = 0,
    SrcBlend: u32 = 2,
    DestBlend: u32 = 1,
    BlendOp: u32 = 1,
    SrcBlendAlpha: u32 = 2,
    DestBlendAlpha: u32 = 1,
    BlendOpAlpha: u32 = 1,
    LogicOp: u32 = 4, // NOOP
    RenderTargetWriteMask: u8 = 0x0F,
};

pub const D3D11_BLEND_DESC = extern struct {
    AlphaToCoverageEnable: i32 = 0,
    IndependentBlendEnable: i32 = 0,
    RenderTarget: [8]D3D11_RENDER_TARGET_BLEND_DESC = @splat(.{}),
};

pub const D3D11_BLEND_DESC1 = extern struct {
    AlphaToCoverageEnable: i32 = 0,
    IndependentBlendEnable: i32 = 0,
    RenderTarget: [8]D3D11_RENDER_TARGET_BLEND_DESC1 = @splat(.{}),
};

pub const D3D11_DEPTH_STENCILOP_DESC = extern struct {
    StencilFailOp: u32 = 1,
    StencilDepthFailOp: u32 = 1,
    StencilPassOp: u32 = 1,
    StencilFunc: u32 = 8,
};

pub const D3D11_DEPTH_STENCIL_DESC = extern struct {
    DepthEnable: i32 = 1,
    DepthWriteMask: u32 = 1,
    DepthFunc: u32 = 2, // LESS
    StencilEnable: i32 = 0,
    StencilReadMask: u8 = 0xFF,
    StencilWriteMask: u8 = 0xFF,
    FrontFace: D3D11_DEPTH_STENCILOP_DESC = .{},
    BackFace: D3D11_DEPTH_STENCILOP_DESC = .{},
};

pub const D3D11_SAMPLER_DESC = extern struct {
    Filter: u32 = 0x15, // MIN_MAG_MIP_LINEAR
    AddressU: u32 = 3, // CLAMP
    AddressV: u32 = 3,
    AddressW: u32 = 3,
    MipLODBias: f32 = 0,
    MaxAnisotropy: u32 = 1,
    ComparisonFunc: u32 = 1,
    BorderColor: [4]f32 = .{ 0, 0, 0, 0 },
    MinLOD: f32 = -3.402823466e+38,
    MaxLOD: f32 = 3.402823466e+38,
};

pub const D3D11_RENDER_TARGET_VIEW_DESC = extern struct {
    Format: dxgi.DXGI_FORMAT = .UNKNOWN,
    ViewDimension: u32 = 0,
    u0: u32 = 0,
    u1: u32 = 0,
    u2: u32 = 0,
};

pub const D3D11_DEPTH_STENCIL_VIEW_DESC = extern struct {
    Format: dxgi.DXGI_FORMAT = .UNKNOWN,
    ViewDimension: u32 = 0,
    Flags: u32 = 0,
    u0: u32 = 0,
    u1: u32 = 0,
    u2: u32 = 0,
};

pub const D3D11_SHADER_RESOURCE_VIEW_DESC = extern struct {
    Format: dxgi.DXGI_FORMAT = .UNKNOWN,
    ViewDimension: u32 = 0,
    u0: u32 = 0,
    u1: u32 = 0,
    u2: u32 = 0,
    u3: u32 = 0,
};

pub const D3D11_UNORDERED_ACCESS_VIEW_DESC = extern struct {
    Format: dxgi.DXGI_FORMAT = .UNKNOWN,
    ViewDimension: u32 = 0,
    u0: u32 = 0,
    u1: u32 = 0,
    u2: u32 = 0,
};

pub const D3D11_TEXTURE3D_DESC = extern struct {
    Width: u32 = 1,
    Height: u32 = 1,
    Depth: u32 = 1,
    MipLevels: u32 = 1,
    Format: dxgi.DXGI_FORMAT = .R8G8B8A8_UNORM,
    Usage: D3D11_USAGE = .DEFAULT,
    BindFlags: u32 = 0,
    CPUAccessFlags: u32 = 0,
    MiscFlags: u32 = 0,
};

pub const SurfaceLayout = struct {
    row_pitch: usize,
    row_count: usize,
    block_dim: u32,
};

/// Returns block byte size (8 or 16) for 4x4 BC1-BC7 block-compressed DXGI formats, or 0 for uncompressed.
pub fn formatBlockBytes(fmt: dxgi.DXGI_FORMAT) u32 {
    return switch (@intFromEnum(fmt)) {
        70, 71, 72 => 8, // BC1_TYPELESS/UNORM/UNORM_SRGB
        73, 74, 75 => 16, // BC2_TYPELESS/UNORM/UNORM_SRGB
        76, 77, 78 => 16, // BC3_TYPELESS/UNORM/UNORM_SRGB
        79, 80, 81 => 8, // BC4_TYPELESS/UNORM/SNORM
        82, 83, 84 => 16, // BC5_TYPELESS/UNORM/SNORM
        94, 95, 96 => 16, // BC6H_TYPELESS/UF16/SF16
        97, 98, 99 => 16, // BC7_TYPELESS/UNORM/UNORM_SRGB
        else => 0,
    };
}

pub fn formatRowPitchAndRows(fmt: dxgi.DXGI_FORMAT, width: u32, height: u32) SurfaceLayout {
    const w: u32 = @max(width, 1);
    const h: u32 = @max(height, 1);
    const blk = formatBlockBytes(fmt);
    if (blk > 0) {
        const bw: usize = @max((w + 3) / 4, 1);
        const bh: usize = @max((h + 3) / 4, 1);
        return .{ .row_pitch = bw * blk, .row_count = bh, .block_dim = 4 };
    }
    const bpp: usize = formatBytesPerPixel(fmt);
    return .{ .row_pitch = @as(usize, w) * bpp, .row_count = h, .block_dim = 1 };
}

pub fn formatBytesPerPixel(fmt: dxgi.DXGI_FORMAT) u32 {
    return switch (fmt) {
        .R32G32B32A32_FLOAT, .R32G32B32A32_UINT, .R32G32B32A32_SINT, .R32G32B32A32_TYPELESS => 16,
        .R32G32B32_FLOAT, .R32G32B32_UINT, .R32G32B32_SINT, .R32G32B32_TYPELESS => 12,
        .R16G16B16A16_TYPELESS, .R16G16B16A16_FLOAT, .R16G16B16A16_UNORM, .R16G16B16A16_UINT, .R16G16B16A16_SNORM, .R16G16B16A16_SINT, .R32G32_TYPELESS, .R32G32_FLOAT, .R32G32_UINT, .R32G32_SINT, .D32_FLOAT_S8X24_UINT, .R32G8X24_TYPELESS, .R32_FLOAT_X8X24_TYPELESS, .X32_TYPELESS_G8X24_UINT => 8,
        .R16_TYPELESS, .R16_FLOAT, .R16_UNORM, .R16_UINT, .R16_SNORM, .R16_SINT, .D16_UNORM, .R8G8_TYPELESS, .R8G8_UNORM, .R8G8_UINT, .R8G8_SNORM, .R8G8_SINT, .B5G6R5_UNORM, .B5G5R5A1_UNORM => 2,
        .R8_UNORM, .R8_TYPELESS, .R8_UINT, .R8_SNORM, .R8_SINT, .A8_UNORM => 1,
        else => 4,
    };
}

test "D3D11 ABI struct sizes and format BPP" {
    try std.testing.expectEqual(@as(usize, 24), @sizeOf(D3D11_VIEWPORT));
    try std.testing.expectEqual(@as(usize, 24), @sizeOf(D3D11_BUFFER_DESC));
    try std.testing.expectEqual(@as(usize, 32), @sizeOf(D3D11_TEXTURE1D_DESC));
    try std.testing.expectEqual(@as(u32, 4), formatBytesPerPixel(.R8G8B8A8_UNORM));
    try std.testing.expectEqual(@as(u32, 16), formatBytesPerPixel(.R32G32B32A32_FLOAT));
    // Typeless and 16-bit/64-bit formats used by UE4 cubemaps, shadow maps, and LUTs
    try std.testing.expectEqual(@as(u32, 8), formatBytesPerPixel(.R16G16B16A16_TYPELESS));
    try std.testing.expectEqual(@as(u32, 8), formatBytesPerPixel(.R32G32_TYPELESS));
    try std.testing.expectEqual(@as(u32, 8), formatBytesPerPixel(.R32_FLOAT_X8X24_TYPELESS));
    try std.testing.expectEqual(@as(u32, 8), formatBytesPerPixel(.X32_TYPELESS_G8X24_UINT));
    try std.testing.expectEqual(@as(u32, 2), formatBytesPerPixel(.R16_TYPELESS));
    try std.testing.expectEqual(@as(u32, 2), formatBytesPerPixel(.R8G8_TYPELESS));
    try std.testing.expectEqual(@as(u32, 2), formatBytesPerPixel(.R8G8_SNORM));
    try std.testing.expectEqual(@as(u32, 2), formatBytesPerPixel(.R8G8_UINT));
    try std.testing.expectEqual(@as(u32, 2), formatBytesPerPixel(.R8G8_SINT));
}
