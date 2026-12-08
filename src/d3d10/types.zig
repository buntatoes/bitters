// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Windows Direct3D 10 / 10.1 ABI types, enums, descriptor structures, and COM IIDs.

const std = @import("std");
const abi = @import("../com/abi.zig");
const dxgi = @import("../dxgi/types.zig");

pub const D3D10_SDK_VERSION: u32 = 29;
pub const D3D10_1_SDK_VERSION: u32 = 0x20;
pub const D3D10_APPEND_ALIGNED_ELEMENT: u32 = 0xFFFF_FFFF;

pub const D3D10_DRIVER_TYPE = enum(u32) {
    HARDWARE = 0,
    REFERENCE = 1,
    NULL = 2,
    SOFTWARE = 3,
    WARP = 5,
    _,
};

pub const D3D10_FEATURE_LEVEL1 = enum(u32) {
    FL_10_0 = 0xA000,
    FL_10_1 = 0xA100,
    FL_9_1 = 0x9100,
    FL_9_2 = 0x9200,
    FL_9_3 = 0x9300,
    _,
};

pub const D3D10_PRIMITIVE_TOPOLOGY = enum(u32) {
    UNDEFINED = 0,
    POINTLIST = 1,
    LINELIST = 2,
    LINESTRIP = 3,
    TRIANGLELIST = 4,
    TRIANGLESTRIP = 5,
    LINELIST_ADJ = 10,
    LINESTRIP_ADJ = 11,
    TRIANGLELIST_ADJ = 12,
    TRIANGLESTRIP_ADJ = 13,
    _,
};

pub const D3D10_USAGE = enum(u32) {
    DEFAULT = 0,
    IMMUTABLE = 1,
    DYNAMIC = 2,
    STAGING = 3,
};

pub const D3D10_BIND_FLAG = struct {
    pub const VERTEX_BUFFER: u32 = 0x1;
    pub const INDEX_BUFFER: u32 = 0x2;
    pub const CONSTANT_BUFFER: u32 = 0x4;
    pub const SHADER_RESOURCE: u32 = 0x8;
    pub const STREAM_OUTPUT: u32 = 0x10;
    pub const RENDER_TARGET: u32 = 0x20;
    pub const DEPTH_STENCIL: u32 = 0x40;
};

pub const D3D10_CPU_ACCESS_FLAG = struct {
    pub const WRITE: u32 = 0x10000;
    pub const READ: u32 = 0x20000;
};

pub const D3D10_MAP = enum(u32) {
    READ = 1,
    WRITE = 2,
    READ_WRITE = 3,
    WRITE_DISCARD = 4,
    WRITE_NO_OVERWRITE = 5,
};

pub const D3D10_RESOURCE_DIMENSION = enum(u32) {
    UNKNOWN = 0,
    BUFFER = 1,
    TEXTURE1D = 2,
    TEXTURE2D = 3,
    TEXTURE3D = 4,
};

pub const D3D10_CLEAR_FLAG = struct {
    pub const DEPTH: u32 = 0x1;
    pub const STENCIL: u32 = 0x2;
};

pub const D3D10_VIEWPORT = extern struct {
    TopLeftX: i32 = 0,
    TopLeftY: i32 = 0,
    Width: u32 = 0,
    Height: u32 = 0,
    MinDepth: f32 = 0,
    MaxDepth: f32 = 1,
};

pub const D3D10_RECT = extern struct {
    left: i32 = 0,
    top: i32 = 0,
    right: i32 = 0,
    bottom: i32 = 0,
};

pub const D3D10_BOX = extern struct {
    left: u32 = 0,
    top: u32 = 0,
    front: u32 = 0,
    right: u32 = 0,
    bottom: u32 = 0,
    back: u32 = 1,
};

pub const D3D10_SUBRESOURCE_DATA = extern struct {
    pSysMem: ?*const anyopaque = null,
    SysMemPitch: u32 = 0,
    SysMemSlicePitch: u32 = 0,
};

pub const D3D10_MAPPED_TEXTURE2D = extern struct {
    pData: ?*anyopaque = null,
    RowPitch: u32 = 0,
};

pub const D3D10_BUFFER_DESC = extern struct {
    ByteWidth: u32 = 0,
    Usage: D3D10_USAGE = .DEFAULT,
    BindFlags: u32 = 0,
    CPUAccessFlags: u32 = 0,
    MiscFlags: u32 = 0,
};

pub const D3D10_TEXTURE2D_DESC = extern struct {
    Width: u32 = 0,
    Height: u32 = 0,
    MipLevels: u32 = 1,
    ArraySize: u32 = 1,
    Format: dxgi.DXGI_FORMAT = .R8G8B8A8_UNORM,
    SampleDesc: dxgi.DXGI_SAMPLE_DESC = .{},
    Usage: D3D10_USAGE = .DEFAULT,
    BindFlags: u32 = 0,
    CPUAccessFlags: u32 = 0,
    MiscFlags: u32 = 0,
};

pub const D3D10_INPUT_ELEMENT_DESC = extern struct {
    SemanticName: ?[*:0]const u8 = null,
    SemanticIndex: u32 = 0,
    Format: dxgi.DXGI_FORMAT = .UNKNOWN,
    InputSlot: u32 = 0,
    AlignedByteOffset: u32 = 0,
    InputSlotClass: u32 = 0,
    InstanceDataStepRate: u32 = 0,
};

pub const D3D10_RASTERIZER_DESC = extern struct {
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

pub const D3D10_DEPTH_STENCILOP_DESC = extern struct {
    StencilFailOp: u32 = 1,
    StencilDepthFailOp: u32 = 1,
    StencilPassOp: u32 = 1,
    StencilFunc: u32 = 8,
};

pub const D3D10_DEPTH_STENCIL_DESC = extern struct {
    DepthEnable: i32 = 1,
    DepthWriteMask: u32 = 1,
    DepthFunc: u32 = 2, // LESS
    StencilEnable: i32 = 0,
    StencilReadMask: u8 = 0xFF,
    StencilWriteMask: u8 = 0xFF,
    FrontFace: D3D10_DEPTH_STENCILOP_DESC = .{},
    BackFace: D3D10_DEPTH_STENCILOP_DESC = .{},
};

pub const D3D10_BLEND_DESC = extern struct {
    AlphaToCoverageEnable: i32 = 0,
    BlendEnable: [8]i32 = @splat(0),
    SrcBlend: u32 = 2, // ONE
    DestBlend: u32 = 1, // ZERO
    BlendOp: u32 = 1, // ADD
    SrcBlendAlpha: u32 = 2, // ONE
    DestBlendAlpha: u32 = 1, // ZERO
    BlendOpAlpha: u32 = 1, // ADD
    RenderTargetWriteMask: [8]u8 = @splat(0x0F),
};

pub const D3D10_RENDER_TARGET_BLEND_DESC1 = extern struct {
    BlendEnable: i32 = 0,
    SrcBlend: u32 = 2,
    DestBlend: u32 = 1,
    BlendOp: u32 = 1,
    SrcBlendAlpha: u32 = 2,
    DestBlendAlpha: u32 = 1,
    BlendOpAlpha: u32 = 1,
    RenderTargetWriteMask: u8 = 0x0F,
};

pub const D3D10_BLEND_DESC1 = extern struct {
    AlphaToCoverageEnable: i32 = 0,
    IndependentBlendEnable: i32 = 0,
    RenderTarget: [8]D3D10_RENDER_TARGET_BLEND_DESC1 = @splat(.{}),
};

pub const D3D10_SAMPLER_DESC = extern struct {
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

pub const D3D10_RENDER_TARGET_VIEW_DESC = extern struct {
    Format: dxgi.DXGI_FORMAT = .UNKNOWN,
    ViewDimension: u32 = 0,
    u0: u32 = 0,
    u1: u32 = 0,
    u2: u32 = 0,
};

pub const D3D10_DEPTH_STENCIL_VIEW_DESC = extern struct {
    Format: dxgi.DXGI_FORMAT = .UNKNOWN,
    ViewDimension: u32 = 0,
    u0: u32 = 0,
    u1: u32 = 0,
    u2: u32 = 0,
};

pub const D3D10_SHADER_RESOURCE_VIEW_DESC = extern struct {
    Format: dxgi.DXGI_FORMAT = .UNKNOWN,
    ViewDimension: u32 = 0,
    u0: u32 = 0,
    u1: u32 = 0,
    u2: u32 = 0,
    u3: u32 = 0,
};

pub const D3D10_SHADER_RESOURCE_VIEW_DESC1 = D3D10_SHADER_RESOURCE_VIEW_DESC;

// Exact public Windows COM IIDs for Direct3D 10 / 10.1 interfaces.
pub const IID_ID3D10DeviceChild = abi.Guid.from(0x9B7E4C00, 0x342C, 0x4106, 0xA1, 0x9F, 0x4F, 0x27, 0x04, 0xF6, 0x89, 0xF0);
pub const IID_ID3D10Resource = abi.Guid.from(0x9B7E4C01, 0x342C, 0x4106, 0xA1, 0x9F, 0x4F, 0x27, 0x04, 0xF6, 0x89, 0xF0);
pub const IID_ID3D10Buffer = abi.Guid.from(0x9B7E4C02, 0x342C, 0x4106, 0xA1, 0x9F, 0x4F, 0x27, 0x04, 0xF6, 0x89, 0xF0);
pub const IID_ID3D10Texture1D = abi.Guid.from(0x9B7E4C03, 0x342C, 0x4106, 0xA1, 0x9F, 0x4F, 0x27, 0x04, 0xF6, 0x89, 0xF0);
pub const IID_ID3D10Texture2D = abi.Guid.from(0x9B7E4C04, 0x342C, 0x4106, 0xA1, 0x9F, 0x4F, 0x27, 0x04, 0xF6, 0x89, 0xF0);
pub const IID_ID3D10Texture3D = abi.Guid.from(0x9B7E4C05, 0x342C, 0x4106, 0xA1, 0x9F, 0x4F, 0x27, 0x04, 0xF6, 0x89, 0xF0);
pub const IID_ID3D10View = abi.Guid.from(0xC902B03F, 0x60A7, 0x49BA, 0x99, 0x36, 0x2A, 0x3A, 0xB3, 0x7A, 0x7E, 0x33);
pub const IID_ID3D10ShaderResourceView = abi.Guid.from(0x9B7E4C07, 0x342C, 0x4106, 0xA1, 0x9F, 0x4F, 0x27, 0x04, 0xF6, 0x89, 0xF0);
pub const IID_ID3D10ShaderResourceView1 = abi.Guid.from(0x9B7E4C87, 0x342C, 0x4106, 0xA1, 0x9F, 0x4F, 0x27, 0x04, 0xF6, 0x89, 0xF0);
pub const IID_ID3D10RenderTargetView = abi.Guid.from(0x9B7E4C08, 0x342C, 0x4106, 0xA1, 0x9F, 0x4F, 0x27, 0x04, 0xF6, 0x89, 0xF0);
pub const IID_ID3D10DepthStencilView = abi.Guid.from(0x9B7E4C09, 0x342C, 0x4106, 0xA1, 0x9F, 0x4F, 0x27, 0x04, 0xF6, 0x89, 0xF0);
pub const IID_ID3D10VertexShader = abi.Guid.from(0x9B7E4C0A, 0x342C, 0x4106, 0xA1, 0x9F, 0x4F, 0x27, 0x04, 0xF6, 0x89, 0xF0);
pub const IID_ID3D10GeometryShader = abi.Guid.from(0x6316BE88, 0x54CD, 0x4040, 0xAB, 0x44, 0x20, 0x46, 0x1B, 0xC8, 0x1F, 0x68);
pub const IID_ID3D10PixelShader = abi.Guid.from(0x4968B601, 0x9D00, 0x4CDE, 0x83, 0x46, 0x8E, 0x7F, 0x67, 0x58, 0x19, 0xB6);
pub const IID_ID3D10InputLayout = abi.Guid.from(0x9B7E4C0B, 0x342C, 0x4106, 0xA1, 0x9F, 0x4F, 0x27, 0x04, 0xF6, 0x89, 0xF0);
pub const IID_ID3D10SamplerState = abi.Guid.from(0x9B7E4C0C, 0x342C, 0x4106, 0xA1, 0x9F, 0x4F, 0x27, 0x04, 0xF6, 0x89, 0xF0);
pub const IID_ID3D10DepthStencilState = abi.Guid.from(0x2B4B1CC8, 0xA4AD, 0x41F8, 0x83, 0x22, 0xCA, 0x86, 0xFC, 0x3E, 0xC6, 0x75);
pub const IID_ID3D10BlendState = abi.Guid.from(0xEDAD8D19, 0x8A35, 0x4D6D, 0x85, 0x66, 0x2E, 0xA2, 0x76, 0xCD, 0xE1, 0x61);
pub const IID_ID3D10BlendState1 = abi.Guid.from(0xEDAD8D99, 0x8A35, 0x4D6D, 0x85, 0x66, 0x2E, 0xA2, 0x76, 0xCD, 0xE1, 0x61);
pub const IID_ID3D10RasterizerState = abi.Guid.from(0xA2A07292, 0x89AF, 0x4345, 0xBE, 0x2E, 0xC5, 0x3D, 0x9F, 0xBB, 0x6E, 0x9F);
pub const IID_ID3D10Device = abi.Guid.from(0x9B7E4C0F, 0x342C, 0x4106, 0xA1, 0x9F, 0x4F, 0x27, 0x04, 0xF6, 0x89, 0xF0);
pub const IID_ID3D10Device1 = abi.Guid.from(0x9B7E4C8F, 0x342C, 0x4106, 0xA1, 0x9F, 0x4F, 0x27, 0x04, 0xF6, 0x89, 0xF0);

test "D3D10 / 10.1 ABI struct sizes and IID uniqueness" {
    try std.testing.expectEqual(@as(usize, 20), @sizeOf(D3D10_BUFFER_DESC));
    try std.testing.expectEqual(@as(usize, 44), @sizeOf(D3D10_TEXTURE2D_DESC));
    try std.testing.expectEqual(@as(usize, 24), @sizeOf(D3D10_VIEWPORT));
    try std.testing.expectEqual(@as(usize, 16), @sizeOf(D3D10_RECT));
    try std.testing.expectEqual(@as(usize, 24), @sizeOf(D3D10_BOX));
    try std.testing.expectEqual(@as(usize, 40), @sizeOf(D3D10_RASTERIZER_DESC));
    try std.testing.expectEqual(@as(usize, 52), @sizeOf(D3D10_DEPTH_STENCIL_DESC));
    try std.testing.expectEqual(@as(usize, 68), @sizeOf(D3D10_BLEND_DESC));
    try std.testing.expectEqual(@as(usize, 264), @sizeOf(D3D10_BLEND_DESC1));
    try std.testing.expectEqual(@as(usize, 52), @sizeOf(D3D10_SAMPLER_DESC));
    try std.testing.expectEqual(@as(usize, 20), @sizeOf(D3D10_RENDER_TARGET_VIEW_DESC));
    try std.testing.expectEqual(@as(usize, 20), @sizeOf(D3D10_DEPTH_STENCIL_VIEW_DESC));
    try std.testing.expectEqual(@as(usize, 24), @sizeOf(D3D10_SHADER_RESOURCE_VIEW_DESC));
    try std.testing.expect(!IID_ID3D10Device.eql(IID_ID3D10Device1));
    try std.testing.expect(!IID_ID3D10Buffer.eql(IID_ID3D10Texture2D));
    try std.testing.expect(!IID_ID3D10VertexShader.eql(IID_ID3D10PixelShader));
    try std.testing.expectEqual(@as(u32, 0xA100), @intFromEnum(D3D10_FEATURE_LEVEL1.FL_10_1));
}
