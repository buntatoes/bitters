// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Windows Direct3D 9 / 9Ex ABI types, COM IIDs, enums, format mappings,
// matrix helpers, and descriptor structures.

const std = @import("std");
const abi = @import("../com/abi.zig");
const dxgi = @import("../dxgi/types.zig");
const vk = @import("../vk/types.zig");

pub const D3D_SDK_VERSION: u32 = 32;
pub const D3D9b_SDK_VERSION: u32 = 31;
pub const D3DADAPTER_DEFAULT: u32 = 0;

pub const D3D_OK: i32 = 0;
pub const D3DERR_OUTOFVIDEOMEMORY: i32 = @bitCast(@as(u32, 0x8876_017C));
pub const D3DERR_NOTFOUND: i32 = @bitCast(@as(u32, 0x8876_0866));
pub const D3DERR_MOREDATA: i32 = @bitCast(@as(u32, 0x8876_0867));
pub const D3DERR_DEVICELOST: i32 = @bitCast(@as(u32, 0x8876_0868));
pub const D3DERR_DEVICENOTRESET: i32 = @bitCast(@as(u32, 0x8876_0869));
pub const D3DERR_NOTAVAILABLE: i32 = @bitCast(@as(u32, 0x8876_086A));
pub const D3DERR_INVALIDCALL: i32 = @bitCast(@as(u32, 0x8876_086C));
pub const D3DERR_DRIVERINTERNALERROR: i32 = @bitCast(@as(u32, 0x8876_0827));

pub const IID = struct {
    pub const IDirect3D9 = abi.Guid.from(0x81BDCBCA, 0x64D4, 0x426D, 0xAE, 0x8D, 0xAD, 0x01, 0x47, 0xF4, 0x27, 0x5C);
    pub const IDirect3D9Ex = abi.Guid.from(0x02177241, 0x69FC, 0x400C, 0x8F, 0xF1, 0x93, 0xA4, 0x4D, 0xF6, 0x86, 0x1D);
    pub const IDirect3DDevice9 = abi.Guid.from(0xD0223B96, 0xBF7A, 0x43FD, 0x92, 0xBD, 0xA4, 0x3B, 0x0D, 0x82, 0xB9, 0xEB);
    pub const IDirect3DDevice9Ex = abi.Guid.from(0xB18B10CE, 0x2649, 0x405A, 0x87, 0x0F, 0x95, 0xF7, 0x77, 0xD4, 0x31, 0x3A);
    pub const IDirect3DResource9 = abi.Guid.from(0x05EEC05D, 0x8F7D, 0x4362, 0xB9, 0x99, 0xD1, 0xBA, 0xF3, 0x57, 0xC7, 0x04);
    pub const IDirect3DBaseTexture9 = abi.Guid.from(0x580CA87E, 0x1D3C, 0x4D54, 0x99, 0x1D, 0xB7, 0xD3, 0xE3, 0xC2, 0x98, 0xCE);
    pub const IDirect3DTexture9 = abi.Guid.from(0x85C31227, 0x3DE5, 0x4F00, 0x9B, 0x3A, 0xF1, 0x1A, 0xC3, 0x8C, 0x18, 0xB5);
    pub const IDirect3DSurface9 = abi.Guid.from(0x0CFBAF3A, 0x9FF6, 0x429A, 0x99, 0xB3, 0xA2, 0x79, 0x6A, 0xF8, 0xB8, 0x9B);
    pub const IDirect3DVertexBuffer9 = abi.Guid.from(0xB64BB1B5, 0xFD70, 0x4DF6, 0xBF, 0x91, 0x19, 0xD0, 0xA1, 0x24, 0x55, 0xE3);
    pub const IDirect3DIndexBuffer9 = abi.Guid.from(0x7C9DD65E, 0xD3F7, 0x4529, 0xAC, 0xEE, 0x78, 0x58, 0x30, 0xAC, 0xDE, 0x35);
    pub const IDirect3DVertexDeclaration9 = abi.Guid.from(0xDD13C59C, 0x36FA, 0x4098, 0xA8, 0xFB, 0xC7, 0xED, 0x39, 0xDC, 0x85, 0x46);
    pub const IDirect3DVertexShader9 = abi.Guid.from(0xEFC5557E, 0x6265, 0x4613, 0x8A, 0x94, 0x43, 0x85, 0x78, 0x89, 0xEB, 0x36);
    pub const IDirect3DPixelShader9 = abi.Guid.from(0x6D3BDBDC, 0x5B02, 0x4415, 0xB8, 0x52, 0xCE, 0x5E, 0x8B, 0xCC, 0xB2, 0x89);
    pub const IDirect3DSwapChain9 = abi.Guid.from(0x794950F2, 0xADFC, 0x458A, 0x90, 0x5E, 0x10, 0xA1, 0x0B, 0x0B, 0x50, 0x3B);
    pub const IDirect3DStateBlock9 = abi.Guid.from(0xB07C4FE5, 0x310D, 0x4BA8, 0xA2, 0x3C, 0x4F, 0x0F, 0x20, 0x6F, 0x21, 0x8B);
    pub const IDirect3DQuery9 = abi.Guid.from(0xD9771460, 0xA695, 0x4F26, 0xBB, 0xD3, 0x27, 0xB8, 0x40, 0xB5, 0x41, 0xCC);
};

pub fn makeFourCC(a: u8, b: u8, c: u8, d: u8) u32 {
    return @as(u32, a) | (@as(u32, b) << 8) | (@as(u32, c) << 16) | (@as(u32, d) << 24);
}

pub const D3DFORMAT = enum(u32) {
    UNKNOWN = 0,
    R8G8B8 = 20,
    A8R8G8B8 = 21,
    X8R8G8B8 = 22,
    R5G6B5 = 23,
    X1R5G5B5 = 24,
    A1R5G5B5 = 25,
    A4R4G4B4 = 26,
    R3G3B2 = 27,
    A8 = 28,
    A8R3G3B2 = 29,
    X4R4G4B4 = 30,
    A2B10G10R10 = 31,
    A8B8G8R8 = 32,
    X8B8G8R8 = 33,
    G16R16 = 34,
    A2R10G10B10 = 35,
    A16B16G16R16 = 36,
    L8 = 50,
    A8L8 = 51,
    V8U8 = 60,
    Q8W8V8U8 = 63,
    V16U16 = 64,
    D16_LOCKABLE = 70,
    D32 = 71,
    D15S1 = 73,
    D24S8 = 75,
    D24X8 = 77,
    D24X4S4 = 79,
    D16 = 80,
    L16 = 81,
    D32F_LOCKABLE = 82,
    D24FS8 = 83,
    VERTEXDATA = 100,
    INDEX16 = 101,
    INDEX32 = 102,
    R16F = 111,
    G16R16F = 112,
    A16B16G16R16F = 113,
    R32F = 114,
    G32R32F = 115,
    A32B32G32A32F = 116,
    DXT1 = makeFourCC('D', 'X', 'T', '1'),
    DXT2 = makeFourCC('D', 'X', 'T', '2'),
    DXT3 = makeFourCC('D', 'X', 'T', '3'),
    DXT4 = makeFourCC('D', 'X', 'T', '4'),
    DXT5 = makeFourCC('D', 'X', 'T', '5'),
    ATI1 = makeFourCC('A', 'T', 'I', '1'),
    ATI2 = makeFourCC('A', 'T', 'I', '2'),
    INTZ = makeFourCC('I', 'N', 'T', 'Z'),
    NULL = makeFourCC('N', 'U', 'L', 'L'),
    _,
};

pub fn toDxgiFormat(fmt: D3DFORMAT) dxgi.DXGI_FORMAT {
    return switch (fmt) {
        .A8R8G8B8 => .B8G8R8A8_UNORM,
        .X8R8G8B8, .R8G8B8 => .B8G8R8X8_UNORM,
        .A8B8G8R8, .X8B8G8R8 => .R8G8B8A8_UNORM,
        .R5G6B5 => .B5G6R5_UNORM,
        .A1R5G5B5, .X1R5G5B5 => .B5G5R5A1_UNORM,
        .A8, .L8 => .R8_UNORM,
        .A8L8 => .R8G8_UNORM,
        .V8U8 => .R8G8_SNORM,
        .Q8W8V8U8 => .R8G8B8A8_SNORM,
        .A2B10G10R10, .A2R10G10B10 => .R10G10B10A2_UNORM,
        .G16R16 => .R16G16_UNORM,
        .V16U16 => .R16G16_SNORM,
        .A16B16G16R16 => .R16G16B16A16_UNORM,
        .L16 => .R16_UNORM,
        .R16F => .R16_FLOAT,
        .G16R16F => .R16G16_FLOAT,
        .A16B16G16R16F => .R16G16B16A16_FLOAT,
        .R32F => .R32_FLOAT,
        .G32R32F => .R32G32_FLOAT,
        .A32B32G32A32F => .R32G32B32A32_FLOAT,
        .D16, .D16_LOCKABLE => .D16_UNORM,
        .D24S8, .D24X8, .D24X4S4, .D24FS8, .INTZ => .D24_UNORM_S8_UINT,
        .D32, .D32F_LOCKABLE => .D32_FLOAT,
        .INDEX16 => .R16_UINT,
        .INDEX32 => .R32_UINT,
        .DXT1 => .BC1_UNORM,
        .DXT2, .DXT3 => .BC2_UNORM,
        .DXT4, .DXT5 => .BC3_UNORM,
        .ATI1 => .BC4_UNORM,
        .ATI2 => .BC5_UNORM,
        else => .UNKNOWN,
    };
}

pub fn toVkFormat(fmt: D3DFORMAT) vk.Format {
    return dxgi.toVkFormat(toDxgiFormat(fmt));
}

pub fn formatBytesPerPixel(fmt: D3DFORMAT) u32 {
    return switch (fmt) {
        .A32B32G32A32F => 16,
        .A16B16G16R16F, .A16B16G16R16, .G32R32F => 8,
        .R5G6B5, .A1R5G5B5, .X1R5G5B5, .A4R4G4B4, .X4R4G4B4, .A8L8, .V8U8, .R16F, .L16, .D16, .D16_LOCKABLE, .INDEX16 => 2,
        .A8, .L8, .R3G3B2 => 1,
        else => 4,
    };
}

pub fn isDepthFormat(fmt: D3DFORMAT) bool {
    return switch (fmt) {
        .D16, .D16_LOCKABLE, .D15S1, .D24S8, .D24X8, .D24X4S4, .D24FS8, .D32, .D32F_LOCKABLE, .INTZ => true,
        else => false,
    };
}

pub const D3DPOOL = enum(u32) {
    DEFAULT = 0,
    MANAGED = 1,
    SYSTEMMEM = 2,
    SCRATCH = 3,
    _,
};

pub const D3DDEVTYPE = enum(u32) {
    HAL = 1,
    REF = 2,
    SW = 3,
    NULLREF = 4,
    _,
};

pub const D3DRESOURCETYPE = enum(u32) {
    SURFACE = 1,
    VOLUME = 2,
    TEXTURE = 3,
    VOLUMETEXTURE = 4,
    CUBETEXTURE = 5,
    VERTEXBUFFER = 6,
    INDEXBUFFER = 7,
    _,
};

pub const D3DSWAPEFFECT = enum(u32) {
    DISCARD = 1,
    FLIP = 2,
    COPY = 3,
    OVERLAY = 4,
    FLIPEX = 5,
    _,
};

pub const D3DMULTISAMPLE_TYPE = enum(u32) {
    NONE = 0,
    NONMASKABLE = 1,
    SAMPLES_2 = 2,
    SAMPLES_4 = 4,
    SAMPLES_8 = 8,
    _,
};

pub const D3DPRIMITIVETYPE = enum(u32) {
    POINTLIST = 1,
    LINELIST = 2,
    LINESTRIP = 3,
    TRIANGLELIST = 4,
    TRIANGLESTRIP = 5,
    TRIANGLEFAN = 6,
    _,
};

pub const D3DRENDERSTATETYPE = enum(u32) {
    ZENABLE = 7,
    FILLMODE = 8,
    SHADEMODE = 9,
    ZWRITEENABLE = 14,
    ALPHATESTENABLE = 15,
    LASTPIXEL = 16,
    SRCBLEND = 19,
    DESTBLEND = 20,
    CULLMODE = 22,
    ZFUNC = 23,
    ALPHAREF = 24,
    ALPHAFUNC = 25,
    DITHERENABLE = 26,
    ALPHABLENDENABLE = 27,
    FOGENABLE = 28,
    SPECULARENABLE = 29,
    FOGCOLOR = 34,
    STENCILENABLE = 52,
    STENCILFAIL = 53,
    STENCILZFAIL = 54,
    STENCILPASS = 55,
    STENCILFUNC = 56,
    STENCILREF = 57,
    STENCILMASK = 58,
    STENCILWRITEMASK = 59,
    TEXTUREFACTOR = 60,
    CLIPPING = 136,
    LIGHTING = 137,
    AMBIENT = 139,
    COLORVERTEX = 141,
    COLORWRITEENABLE = 168,
    BLENDOP = 171,
    SCISSORTESTENABLE = 174,
    SRGBWRITEENABLE = 194,
    SEPARATEALPHABLENDENABLE = 206,
    SRCBLENDALPHA = 207,
    DESTBLENDALPHA = 208,
    BLENDOPALPHA = 209,
    _,
};

pub const D3DTRANSFORMSTATETYPE = enum(u32) {
    VIEW = 2,
    PROJECTION = 3,
    TEXTURE0 = 16,
    TEXTURE1 = 17,
    TEXTURE2 = 18,
    TEXTURE3 = 19,
    WORLD = 256,
    WORLD1 = 257,
    _,
};

pub const D3DSAMPLERSTATETYPE = enum(u32) {
    ADDRESSU = 1,
    ADDRESSV = 2,
    ADDRESSW = 3,
    BORDERCOLOR = 4,
    MAGFILTER = 5,
    MINFILTER = 6,
    MIPFILTER = 7,
    MIPMAPLODBIAS = 8,
    MAXMIPLEVEL = 9,
    MAXANISOTROPY = 10,
    SRGBTEXTURE = 11,
    _,
};

pub const D3DTEXTURESTAGESTATETYPE = enum(u32) {
    COLOROP = 1,
    COLORARG1 = 2,
    COLORARG2 = 3,
    ALPHAOP = 4,
    ALPHAARG1 = 5,
    ALPHAARG2 = 6,
    TEXCOORDINDEX = 11,
    TEXTURETRANSFORMFLAGS = 24,
    _,
};

pub const D3DUSAGE = struct {
    pub const RENDERTARGET: u32 = 0x0000_0001;
    pub const DEPTHSTENCIL: u32 = 0x0000_0002;
    pub const WRITEONLY: u32 = 0x0000_0008;
    pub const SOFTWAREPROCESSING: u32 = 0x0000_0010;
    pub const DYNAMIC: u32 = 0x0000_0200;
    pub const AUTOGENMIPMAP: u32 = 0x0000_0400;
};

pub const D3DCLEAR = struct {
    pub const TARGET: u32 = 0x0000_0001;
    pub const ZBUFFER: u32 = 0x0000_0002;
    pub const STENCIL: u32 = 0x0000_0004;
};

pub const D3DLOCK = struct {
    pub const READONLY: u32 = 0x0000_0010;
    pub const NOSYSLOCK: u32 = 0x0000_0800;
    pub const NOOVERWRITE: u32 = 0x0000_1000;
    pub const DISCARD: u32 = 0x0000_2000;
};

pub const D3DCREATE = struct {
    pub const FPU_PRESERVE: u32 = 0x0000_0002;
    pub const MULTITHREADED: u32 = 0x0000_0004;
    pub const PUREDEVICE: u32 = 0x0000_0010;
    pub const SOFTWARE_VERTEXPROCESSING: u32 = 0x0000_0020;
    pub const HARDWARE_VERTEXPROCESSING: u32 = 0x0000_0040;
    pub const MIXED_VERTEXPROCESSING: u32 = 0x0000_0080;
};

pub const D3DFVF = struct {
    pub const POSITION_MASK: u32 = 0x400E;
    pub const XYZ: u32 = 0x0002;
    pub const XYZRHW: u32 = 0x0004;
    pub const XYZB1: u32 = 0x0006;
    pub const NORMAL: u32 = 0x0010;
    pub const PSIZE: u32 = 0x0020;
    pub const DIFFUSE: u32 = 0x0040;
    pub const SPECULAR: u32 = 0x0080;
    pub const TEXCOUNT_MASK: u32 = 0x0F00;
    pub const TEXCOUNT_SHIFT: u5 = 8;
    pub const TEX0: u32 = 0x0000;
    pub const TEX1: u32 = 0x0100;
    pub const TEX2: u32 = 0x0200;
    pub const TEX3: u32 = 0x0300;
    pub const TEX4: u32 = 0x0400;
    pub const XYZW: u32 = 0x4002;
};

pub fn fvfVertexSize(fvf: u32) u32 {
    var sz: u32 = 0;
    const pos = fvf & D3DFVF.POSITION_MASK;
    if (pos == D3DFVF.XYZ) {
        sz += 12;
    } else if (pos == D3DFVF.XYZRHW or pos == D3DFVF.XYZW) {
        sz += 16;
    } else if (pos == D3DFVF.XYZB1) {
        sz += 16;
    }
    if ((fvf & D3DFVF.NORMAL) != 0) sz += 12;
    if ((fvf & D3DFVF.PSIZE) != 0) sz += 4;
    if ((fvf & D3DFVF.DIFFUSE) != 0) sz += 4;
    if ((fvf & D3DFVF.SPECULAR) != 0) sz += 4;
    const tex_count = (fvf & D3DFVF.TEXCOUNT_MASK) >> D3DFVF.TEXCOUNT_SHIFT;
    for (0..@min(tex_count, 8)) |i| {
        const fmt_bits = (fvf >> @intCast(16 + i * 2)) & 0x3;
        sz += switch (fmt_bits) {
            0 => 8, // 2 floats (default)
            1 => 12, // 3 floats
            2 => 16, // 4 floats
            3 => 4, // 1 float
            else => 8,
        };
    }
    return sz;
}

pub const D3DDECLTYPE = enum(u8) {
    FLOAT1 = 0,
    FLOAT2 = 1,
    FLOAT3 = 2,
    FLOAT4 = 3,
    D3DCOLOR = 4,
    UBYTE4 = 5,
    SHORT2 = 6,
    SHORT4 = 7,
    UBYTE4N = 8,
    SHORT2N = 9,
    SHORT4N = 10,
    USHORT2N = 11,
    USHORT4N = 12,
    UDEC3 = 13,
    DEC3N = 14,
    FLOAT16_2 = 15,
    FLOAT16_4 = 16,
    UNUSED = 17,
    _,
};

pub fn declTypeToDxgiFormat(dt: D3DDECLTYPE) dxgi.DXGI_FORMAT {
    return switch (dt) {
        .FLOAT1 => .R32_FLOAT,
        .FLOAT2 => .R32G32_FLOAT,
        .FLOAT3 => .R32G32B32_FLOAT,
        .FLOAT4 => .R32G32B32A32_FLOAT,
        .D3DCOLOR => .B8G8R8A8_UNORM,
        .UBYTE4 => .R8G8B8A8_UINT,
        .UBYTE4N => .R8G8B8A8_UNORM,
        .SHORT2 => .R16G16_SINT,
        .SHORT4 => .R16G16B16A16_SINT,
        .SHORT2N => .R16G16_SNORM,
        .SHORT4N => .R16G16B16A16_SNORM,
        .USHORT2N => .R16G16_UNORM,
        .USHORT4N => .R16G16B16A16_UNORM,
        .FLOAT16_2 => .R16G16_FLOAT,
        .FLOAT16_4 => .R16G16B16A16_FLOAT,
        else => .R32G32B32A32_FLOAT,
    };
}

pub const D3DMATRIX = extern struct {
    m: [4][4]f32 = .{
        .{ 1, 0, 0, 0 },
        .{ 0, 1, 0, 0 },
        .{ 0, 0, 1, 0 },
        .{ 0, 0, 0, 1 },
    },

    pub fn identity() D3DMATRIX {
        return .{};
    }

    /// Standard row-major D3D matrix multiplication `a * b`.
    pub fn mul(a: D3DMATRIX, b: D3DMATRIX) D3DMATRIX {
        var out: D3DMATRIX = undefined;
        for (0..4) |r| {
            for (0..4) |c| {
                out.m[r][c] =
                    a.m[r][0] * b.m[0][c] +
                    a.m[r][1] * b.m[1][c] +
                    a.m[r][2] * b.m[2][c] +
                    a.m[r][3] * b.m[3][c];
            }
        }
        return out;
    }

    pub fn transpose(a: D3DMATRIX) D3DMATRIX {
        var out: D3DMATRIX = undefined;
        for (0..4) |r| {
            for (0..4) |c| {
                out.m[r][c] = a.m[c][r];
            }
        }
        return out;
    }
};

pub const D3DVIEWPORT9 = extern struct {
    X: u32 = 0,
    Y: u32 = 0,
    Width: u32 = 0,
    Height: u32 = 0,
    MinZ: f32 = 0.0,
    MaxZ: f32 = 1.0,
};

pub const D3DRECT = extern struct {
    x1: i32 = 0,
    y1: i32 = 0,
    x2: i32 = 0,
    y2: i32 = 0,
};

pub const D3DLOCKED_RECT = extern struct {
    Pitch: i32 = 0,
    pBits: ?*anyopaque = null,
};

pub const D3DDISPLAYMODE = extern struct {
    Width: u32 = 0,
    Height: u32 = 0,
    RefreshRate: u32 = 60,
    Format: D3DFORMAT = .X8R8G8B8,
};

pub const D3DDISPLAYMODEEX = extern struct {
    Size: u32 = @sizeOf(D3DDISPLAYMODEEX),
    Width: u32 = 0,
    Height: u32 = 0,
    RefreshRate: u32 = 60,
    Format: D3DFORMAT = .X8R8G8B8,
    ScanLineOrdering: u32 = 1, // PROGRESSIVE
};

pub const D3DDISPLAYMODEFILTER = extern struct {
    Size: u32 = @sizeOf(D3DDISPLAYMODEFILTER),
    Format: D3DFORMAT = .X8R8G8B8,
    ScanLineOrdering: u32 = 1,
};

pub const D3DPRESENT_PARAMETERS = extern struct {
    BackBufferWidth: u32 = 0,
    BackBufferHeight: u32 = 0,
    BackBufferFormat: D3DFORMAT = .X8R8G8B8,
    BackBufferCount: u32 = 1,
    MultiSampleType: D3DMULTISAMPLE_TYPE = .NONE,
    MultiSampleQuality: u32 = 0,
    SwapEffect: D3DSWAPEFFECT = .DISCARD,
    hDeviceWindow: ?*anyopaque = null,
    Windowed: i32 = 1,
    EnableAutoDepthStencil: i32 = 0,
    AutoDepthStencilFormat: D3DFORMAT = .UNKNOWN,
    Flags: u32 = 0,
    FullScreen_RefreshRateInHz: u32 = 0,
    PresentationInterval: u32 = 0,
};

pub const D3DADAPTER_IDENTIFIER9 = extern struct {
    Driver: [512]u8 = @splat(0),
    Description: [512]u8 = @splat(0),
    DeviceName: [32]u8 = @splat(0),
    DriverVersion: i64 = 0,
    VendorId: u32 = 0,
    DeviceId: u32 = 0,
    SubSysId: u32 = 0,
    Revision: u32 = 0,
    DeviceIdentifier: abi.Guid = abi.Guid.from(0xB177E209, 0x2026, 0x4D39, 0x80, 0x01, 0x42, 0x49, 0x54, 0x54, 0x45, 0x52),
    WHQLLevel: u32 = 0,
};

pub const D3DVERTEXELEMENT9 = extern struct {
    Stream: u16 = 0,
    Offset: u16 = 0,
    Type: u8 = @intFromEnum(D3DDECLTYPE.FLOAT3),
    Method: u8 = 0,
    Usage: u8 = 0,
    UsageIndex: u8 = 0,

    pub const END = D3DVERTEXELEMENT9{
        .Stream = 0xFF,
        .Offset = 0,
        .Type = @intFromEnum(D3DDECLTYPE.UNUSED),
        .Method = 0,
        .Usage = 0,
        .UsageIndex = 0,
    };

    pub fn isEnd(self: D3DVERTEXELEMENT9) bool {
        return self.Stream == 0xFF or self.Type == @intFromEnum(D3DDECLTYPE.UNUSED);
    }
};

pub const D3DSURFACE_DESC = extern struct {
    Format: D3DFORMAT = .UNKNOWN,
    Type: D3DRESOURCETYPE = .SURFACE,
    Usage: u32 = 0,
    Pool: D3DPOOL = .DEFAULT,
    MultiSampleType: D3DMULTISAMPLE_TYPE = .NONE,
    MultiSampleQuality: u32 = 0,
    Width: u32 = 0,
    Height: u32 = 0,
};

pub const D3DVERTEXBUFFER_DESC = extern struct {
    Format: D3DFORMAT = .VERTEXDATA,
    Type: D3DRESOURCETYPE = .VERTEXBUFFER,
    Usage: u32 = 0,
    Pool: D3DPOOL = .DEFAULT,
    Size: u32 = 0,
    FVF: u32 = 0,
};

pub const D3DINDEXBUFFER_DESC = extern struct {
    Format: D3DFORMAT = .INDEX16,
    Type: D3DRESOURCETYPE = .INDEXBUFFER,
    Usage: u32 = 0,
    Pool: D3DPOOL = .DEFAULT,
    Size: u32 = 0,
};

pub const D3DDEVICE_CREATION_PARAMETERS = extern struct {
    AdapterOrdinal: u32 = 0,
    DeviceType: D3DDEVTYPE = .HAL,
    hFocusWindow: ?*anyopaque = null,
    BehaviorFlags: u32 = D3DCREATE.HARDWARE_VERTEXPROCESSING,
};

pub const D3DRASTER_STATUS = extern struct {
    InVBlank: i32 = 1,
    ScanLine: u32 = 0,
};

pub const D3DGAMMARAMP = extern struct {
    red: [256]u16 = @splat(0),
    green: [256]u16 = @splat(0),
    blue: [256]u16 = @splat(0),
};

pub const D3DCOLORVALUE = extern struct {
    r: f32 = 0,
    g: f32 = 0,
    b: f32 = 0,
    a: f32 = 1,
};

pub const D3DVECTOR = extern struct {
    x: f32 = 0,
    y: f32 = 0,
    z: f32 = 0,
};

pub const D3DMATERIAL9 = extern struct {
    Diffuse: D3DCOLORVALUE = .{ .r = 1, .g = 1, .b = 1, .a = 1 },
    Ambient: D3DCOLORVALUE = .{},
    Specular: D3DCOLORVALUE = .{},
    Emissive: D3DCOLORVALUE = .{},
    Power: f32 = 0,
};

pub const D3DLIGHT9 = extern struct {
    Type: u32 = 0,
    Diffuse: D3DCOLORVALUE = .{},
    Specular: D3DCOLORVALUE = .{},
    Ambient: D3DCOLORVALUE = .{},
    Position: D3DVECTOR = .{},
    Direction: D3DVECTOR = .{},
    Range: f32 = 0,
    Falloff: f32 = 0,
    Attenuation0: f32 = 0,
    Attenuation1: f32 = 0,
    Attenuation2: f32 = 0,
    Theta: f32 = 0,
    Phi: f32 = 0,
};

pub const D3DCLIPSTATUS9 = extern struct {
    ClipUnion: u32 = 0,
    ClipIntersection: u32 = 0,
};

pub const D3DVSHADERCAPS2_0 = extern struct {
    Caps: u32 = 0x0000_0001,
    DynamicFlowControlDepth: i32 = 24,
    NumTemps: i32 = 32,
    StaticFlowControlDepth: i32 = 4,
};

pub const D3DPSHADERCAPS2_0 = extern struct {
    Caps: u32 = 0x0000_001F,
    DynamicFlowControlDepth: i32 = 24,
    NumTemps: i32 = 32,
    StaticFlowControlDepth: i32 = 4,
    NumInstructionSlots: i32 = 512,
};

pub const D3DCAPS9 = extern struct {
    DeviceType: D3DDEVTYPE = .HAL,
    AdapterOrdinal: u32 = 0,
    Caps: u32 = 0x0002_0000,
    Caps2: u32 = 0xE002_0000,
    Caps3: u32 = 0x0000_03A0,
    PresentationIntervals: u32 = 0x8000_000F,
    CursorCaps: u32 = 1,
    DevCaps: u32 = 0x001B_BFE0,
    PrimitiveMiscCaps: u32 = 0x002F_CCF2,
    RasterCaps: u32 = 0x0F73_6191,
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
    MaxTextureWidth: u32 = 16384,
    MaxTextureHeight: u32 = 16384,
    MaxVolumeExtent: u32 = 2048,
    MaxTextureRepeat: u32 = 8192,
    MaxTextureAspectRatio: u32 = 16384,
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
    VertexShaderVersion: u32 = 0xFFFE_0300, // vs_3_0
    MaxVertexShaderConst: u32 = 256,
    PixelShaderVersion: u32 = 0xFFFF_0300, // ps_3_0
    PixelShader1xMaxValue: f32 = 65504.0,
    DevCaps2: u32 = 0x0000_0051,
    MaxNpatchTessellationLevel: f32 = 0.0,
    Reserved5: u32 = 0,
    MasterAdapterOrdinal: u32 = 0,
    AdapterOrdinalInGroup: u32 = 0,
    NumberOfAdaptersInGroup: u32 = 1,
    DeclTypes: u32 = 0x0000_03FF,
    NumSimultaneousRTs: u32 = 4,
    StretchRectFilterCaps: u32 = 0x0300_0300,
    VS20Caps: D3DVSHADERCAPS2_0 = .{},
    PS20Caps: D3DPSHADERCAPS2_0 = .{},
    VertexTextureFilterCaps: u32 = 0x0303_0700,
    MaxVShaderInstructionsExecuted: u32 = 65535,
    MaxPShaderInstructionsExecuted: u32 = 65535,
    MaxVertexShader30InstructionSlots: u32 = 4096,
    MaxPixelShader30InstructionSlots: u32 = 4096,
};

pub fn argbToFloat4(color: u32) [4]f32 {
    const a: f32 = @as(f32, @floatFromInt((color >> 24) & 0xFF)) / 255.0;
    const r: f32 = @as(f32, @floatFromInt((color >> 16) & 0xFF)) / 255.0;
    const g: f32 = @as(f32, @floatFromInt((color >> 8) & 0xFF)) / 255.0;
    const b: f32 = @as(f32, @floatFromInt(color & 0xFF)) / 255.0;
    return .{ r, g, b, a };
}

test "D3D9 ABI struct layouts, format mappings, and FVF size calculation" {
    try std.testing.expectEqual(@as(usize, 64), @sizeOf(D3DMATRIX));
    try std.testing.expectEqual(@as(usize, 24), @sizeOf(D3DVIEWPORT9));
    try std.testing.expectEqual(@as(usize, 8), @sizeOf(D3DVERTEXELEMENT9));
    try std.testing.expectEqual(@as(usize, 304), @sizeOf(D3DCAPS9));

    try std.testing.expectEqual(dxgi.DXGI_FORMAT.B8G8R8A8_UNORM, toDxgiFormat(.A8R8G8B8));
    try std.testing.expectEqual(vk.Format.b8g8r8a8_unorm, toVkFormat(.X8R8G8B8));
    try std.testing.expectEqual(vk.Format.d24_unorm_s8_uint, toVkFormat(.D24S8));
    try std.testing.expectEqual(vk.Format.d32_sfloat, toVkFormat(.D32F_LOCKABLE));
    try std.testing.expectEqual(vk.Format.bc1_rgba_unorm_block, toVkFormat(.DXT1));
    try std.testing.expectEqual(vk.Format.bc3_unorm_block, toVkFormat(.DXT5));
    try std.testing.expectEqual(vk.Format.r16g16b16a16_sfloat, toVkFormat(.A16B16G16R16F));
    try std.testing.expectEqual(vk.Format.r32g32b32a32_sfloat, toVkFormat(.A32B32G32A32F));

    try std.testing.expectEqual(@as(u32, 16), fvfVertexSize(D3DFVF.XYZ | D3DFVF.DIFFUSE));
    try std.testing.expectEqual(@as(u32, 28), fvfVertexSize(D3DFVF.XYZRHW | D3DFVF.DIFFUSE | D3DFVF.TEX1));
    try std.testing.expectEqual(@as(u32, 36), fvfVertexSize(D3DFVF.XYZ | D3DFVF.NORMAL | D3DFVF.DIFFUSE | D3DFVF.TEX1));
}
