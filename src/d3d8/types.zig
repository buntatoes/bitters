// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Windows Direct3D 8 ABI types, COM IIDs, and descriptor structures
// mapped cleanly onto Bitters' D3D9 types.

const std = @import("std");
const abi = @import("../com/abi.zig");
const d3d9 = @import("../d3d9/types.zig");
const d3d9_h = @import("d3d9_core_h");

pub const D3D8_SDK_VERSION: u32 = 220;

pub const IID = struct {
    pub const IDirect3D8 = abi.Guid.from(0x1DD9E8DA, 0x1C77, 0x4D40, 0xB0, 0xCF, 0x98, 0xFE, 0xFD, 0xFF, 0x95, 0x12);
    pub const IDirect3DDevice8 = abi.Guid.from(0x7385E5DF, 0x8FE8, 0x41D5, 0x86, 0xB6, 0xD7, 0xB4, 0x85, 0x47, 0xB6, 0xCF);
    pub const IDirect3DResource8 = abi.Guid.from(0x1B36BB7B, 0x09B7, 0x410A, 0xB4, 0x45, 0x7D, 0x14, 0x30, 0xD7, 0xB3, 0x3F);
    pub const IDirect3DBaseTexture8 = abi.Guid.from(0xB4211CFA, 0x51B9, 0x4A9F, 0xAB, 0x78, 0xDB, 0x99, 0xB2, 0xBB, 0x67, 0x8E);
    pub const IDirect3DTexture8 = abi.Guid.from(0xE4CDD575, 0x2866, 0x4F01, 0xB1, 0x2E, 0x7E, 0xEC, 0xE1, 0xEC, 0x93, 0x58);
    pub const IDirect3DSurface8 = abi.Guid.from(0xB96EEBCA, 0xB326, 0x4EA5, 0x88, 0x2F, 0x2F, 0xF5, 0xBA, 0xE0, 0x21, 0xDD);
    pub const IDirect3DVertexBuffer8 = abi.Guid.from(0x8AEEEAC7, 0x05F9, 0x44D4, 0xB5, 0x91, 0x00, 0x0B, 0x0D, 0xF1, 0xCB, 0x95);
    pub const IDirect3DIndexBuffer8 = abi.Guid.from(0x0E689C9A, 0x053D, 0x44A0, 0x9D, 0x92, 0xDB, 0x0E, 0x3D, 0x75, 0x0F, 0x86);
    pub const IDirect3DSwapChain8 = abi.Guid.from(0x928C088B, 0x76B9, 0x4C6B, 0xA5, 0x36, 0xA5, 0x90, 0x85, 0x38, 0x76, 0xCD);
};

pub const D3DLOCKED_RECT = d3d9.D3DLOCKED_RECT;
pub const D3DVIEWPORT8 = d3d9.D3DVIEWPORT9;
pub const D3DDISPLAYMODE8 = d3d9.D3DDISPLAYMODE;
pub const D3DMATRIX8 = d3d9.D3DMATRIX;
pub const D3DMATERIAL8 = d3d9.D3DMATERIAL9;
pub const D3DLIGHT8 = d3d9.D3DLIGHT9;
pub const D3DCLIPSTATUS8 = d3d9.D3DCLIPSTATUS9;
pub const D3DVERTEXBUFFER_DESC8 = d3d9.D3DVERTEXBUFFER_DESC;
pub const D3DINDEXBUFFER_DESC8 = d3d9.D3DINDEXBUFFER_DESC;

pub const D3DPRESENT_PARAMETERS8 = extern struct {
    BackBufferWidth: u32 = 0,
    BackBufferHeight: u32 = 0,
    BackBufferFormat: d3d9.D3DFORMAT = .X8R8G8B8,
    BackBufferCount: u32 = 1,
    MultiSampleType: d3d9.D3DMULTISAMPLE_TYPE = .NONE,
    SwapEffect: d3d9.D3DSWAPEFFECT = .DISCARD,
    hDeviceWindow: ?*anyopaque = null,
    Windowed: i32 = 1,
    EnableAutoDepthStencil: i32 = 0,
    AutoDepthStencilFormat: d3d9.D3DFORMAT = .UNKNOWN,
    Flags: u32 = 0,
    FullScreen_RefreshRateInHz: u32 = 0,
    FullScreen_PresentationInterval: u32 = 0,

    pub fn toD3D9(self: D3DPRESENT_PARAMETERS8) d3d9.D3DPRESENT_PARAMETERS {
        return .{
            .BackBufferWidth = self.BackBufferWidth,
            .BackBufferHeight = self.BackBufferHeight,
            .BackBufferFormat = self.BackBufferFormat,
            .BackBufferCount = self.BackBufferCount,
            .MultiSampleType = self.MultiSampleType,
            .MultiSampleQuality = 0,
            .SwapEffect = self.SwapEffect,
            .hDeviceWindow = self.hDeviceWindow,
            .Windowed = self.Windowed,
            .EnableAutoDepthStencil = self.EnableAutoDepthStencil,
            .AutoDepthStencilFormat = self.AutoDepthStencilFormat,
            .Flags = self.Flags,
            .FullScreen_RefreshRateInHz = self.FullScreen_RefreshRateInHz,
            .PresentationInterval = self.FullScreen_PresentationInterval,
        };
    }
};

pub const D3DADAPTER_IDENTIFIER8 = extern struct {
    Driver: [512]u8 = @splat(0),
    Description: [512]u8 = @splat(0),
    DriverVersion: i64 = 0,
    VendorId: u32 = 0,
    DeviceId: u32 = 0,
    SubSysId: u32 = 0,
    Revision: u32 = 0,
    DeviceIdentifier: abi.Guid = abi.Guid.from(0xB177E208, 0x2026, 0x4D38, 0x80, 0x01, 0x42, 0x49, 0x54, 0x54, 0x45, 0x52),
    WHQLLevel: u32 = 0,

    pub fn fromD3D9(src: d3d9.D3DADAPTER_IDENTIFIER9) D3DADAPTER_IDENTIFIER8 {
        return .{
            .Driver = src.Driver,
            .Description = src.Description,
            .DriverVersion = src.DriverVersion,
            .VendorId = src.VendorId,
            .DeviceId = src.DeviceId,
            .SubSysId = src.SubSysId,
            .Revision = src.Revision,
            .DeviceIdentifier = src.DeviceIdentifier,
            .WHQLLevel = src.WHQLLevel,
        };
    }
};

pub const D3DSURFACE_DESC8 = extern struct {
    Format: d3d9.D3DFORMAT = .UNKNOWN,
    Type: d3d9.D3DRESOURCETYPE = .SURFACE,
    Usage: u32 = 0,
    Pool: d3d9.D3DPOOL = .DEFAULT,
    Size: u32 = 0,
    MultiSampleType: d3d9.D3DMULTISAMPLE_TYPE = .NONE,
    Width: u32 = 0,
    Height: u32 = 0,

    pub fn fromD3D9(src: d3d9.D3DSURFACE_DESC) D3DSURFACE_DESC8 {
        return .{
            .Format = src.Format,
            .Type = src.Type,
            .Usage = src.Usage,
            .Pool = src.Pool,
            .Size = d3d9_h.d3d9_core_h__d3d8_surface_byte_size(src.Width, src.Height, @intFromEnum(src.Format)),
            .MultiSampleType = src.MultiSampleType,
            .Width = src.Width,
            .Height = src.Height,
        };
    }
};

pub const D3DCAPS8 = extern struct {
    DeviceType: d3d9.D3DDEVTYPE = .HAL,
    AdapterOrdinal: u32 = 0,
    Caps: u32 = 0x0002_0000,
    Caps2: u32 = 0xE002_0000,
    Caps3: u32 = 0x0000_03A0,
    PresentationIntervals: u32 = 0x8000_000F,
    CursorCaps: u32 = 1,
    DevCaps: u32 = 0x001B_BFE0,
    PrimitiveMiscCaps: u32 = 0x000F_CCF2,
    RasterCaps: u32 = 0x0773_6191,
    ZCmpCaps: u32 = 0x0000_00FF,
    SrcBlendCaps: u32 = 0x0000_3FFF,
    DestBlendCaps: u32 = 0x0000_3FFF,
    AlphaCmpCaps: u32 = 0x0000_00FF,
    ShadeCaps: u32 = 0x0008_4208,
    TextureCaps: u32 = 0x0001_ECD5,
    TextureFilterCaps: u32 = 0x0303_0700,
    CubeTextureFilterCaps: u32 = 0x0303_0700,
    VolumeTextureFilterCaps: u32 = 0x0303_0700,
    TextureAddressCaps: u32 = 0x0000_003F,
    VolumeTextureAddressCaps: u32 = 0x0000_003F,
    LineCaps: u32 = 0x0000_001F,
    MaxTextureWidth: u32 = 4096,
    MaxTextureHeight: u32 = 4096,
    MaxVolumeExtent: u32 = 512,
    MaxTextureRepeat: u32 = 8192,
    MaxTextureAspectRatio: u32 = 4096,
    MaxAnisotropy: u32 = 16,
    MaxVertexW: f32 = 1.0e10,
    GuardBandLeft: f32 = -16384.0,
    GuardBandTop: f32 = -16384.0,
    GuardBandRight: f32 = 16384.0,
    GuardBandBottom: f32 = 16384.0,
    ExtentsAdjust: f32 = 0.0,
    StencilCaps: u32 = 0x0000_01FF,
    FVFCaps: u32 = 0x0010_0008,
    TextureOpCaps: u32 = 0x03FF_FFFF,
    MaxTextureBlendStages: u32 = 8,
    MaxSimultaneousTextures: u32 = 8,
    VertexProcessingCaps: u32 = 0x0000_017B,
    MaxActiveLights: u32 = 8,
    MaxUserClipPlanes: u32 = 6,
    MaxVertexBlendMatrices: u32 = 4,
    MaxVertexBlendMatrixIndex: u32 = 0,
    MaxPointSize: f32 = 256.0,
    MaxPrimitiveCount: u32 = 0x00FF_FFFF,
    MaxVertexIndex: u32 = 0x00FF_FFFF,
    MaxStreams: u32 = 16,
    MaxStreamStride: u32 = 508,
    VertexShaderVersion: u32 = 0xFFFE_0101, // vs_1_1
    MaxVertexShaderConst: u32 = 96,
    PixelShaderVersion: u32 = 0xFFFF_0104, // ps_1_4
    MaxPixelShaderValue: f32 = 1.0,

    pub fn fromD3D9(src: d3d9.D3DCAPS9) D3DCAPS8 {
        return .{
            .DeviceType = src.DeviceType,
            .AdapterOrdinal = src.AdapterOrdinal,
            .MaxTextureWidth = d3d9_h.d3d9_core_h__d3d8_clamp_max_tex_dim(src.MaxTextureWidth),
            .MaxTextureHeight = d3d9_h.d3d9_core_h__d3d8_clamp_max_tex_dim(src.MaxTextureHeight),
            .MaxAnisotropy = src.MaxAnisotropy,
            .MaxStreams = src.MaxStreams,
        };
    }
};

test "D3D8 ABI struct sizes and D3D9 conversions" {
    try std.testing.expectEqual(@as(usize, 212), @sizeOf(D3DCAPS8));
    try std.testing.expectEqual(@as(usize, 32), @sizeOf(D3DSURFACE_DESC8));
    const pp8 = D3DPRESENT_PARAMETERS8{
        .BackBufferWidth = 800,
        .BackBufferHeight = 600,
        .BackBufferFormat = .X8R8G8B8,
        .Windowed = 1,
    };
    const pp9 = pp8.toD3D9();
    try std.testing.expectEqual(@as(u32, 800), pp9.BackBufferWidth);
    try std.testing.expectEqual(@as(u32, 600), pp9.BackBufferHeight);
    try std.testing.expectEqual(d3d9.D3DFORMAT.X8R8G8B8, pp9.BackBufferFormat);
}
