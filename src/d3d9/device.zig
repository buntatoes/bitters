// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Direct3D 9 / 9Ex COM implementation (IDirect3D9/Ex, IDirect3DDevice9/Ex,
// resources, shaders, vertex declarations, swapchain) backed by Bitters'
// DXSO -> SPIR-V 1.6 compiler, DXGI swapchain, and Vulkan 1.3/1.4 executor.

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("../com/abi.zig");
const simd_hash = @import("../simd/hash.zig");
const dxso = @import("../shader/dxso.zig");
const dxgi = @import("../dxgi/types.zig");
const dxgi_adapter = @import("../dxgi/adapter.zig");
const dxgi_factory = @import("../dxgi/factory.zig");
const dxgi_swapchain = @import("../dxgi/swapchain.zig");
const d3d11_types = @import("../d3d11/types.zig");
const res = @import("../d3d11/resources.zig");
const executor = @import("../d3d11/executor.zig");
const d3d9 = @import("types.zig");
const fixed_func = @import("fixed_func.zig");

const win_cc = abi.win_cc;
const HResult = abi.HResult;

// ============================================================================
// D3DPERF Profiler Markers (shared with dllmain.zig exports)
// ============================================================================

// Direct3D 9 refuses to die like a goddamn raccoon living in a nuclear bunker, so here we are lowering fixed-function state from 2002 onto Vulkan 1.3.
var g_perf_options: u32 = 0;
var g_perf_depth: i32 = 0;

pub fn perfBeginEvent(_: u32, _: ?[*:0]const u16) i32 {
    const prev = @atomicRmw(i32, &g_perf_depth, .Add, 1, .monotonic);
    return prev;
}

pub fn perfEndEvent() i32 {
    const prev = @atomicRmw(i32, &g_perf_depth, .Sub, 1, .monotonic);
    return if (prev > 0) prev - 1 else 0;
}

pub fn perfSetMarker(_: u32, _: ?[*:0]const u16) void {}
pub fn perfSetRegion(_: u32, _: ?[*:0]const u16) void {}
pub fn perfQueryRepeatFrame() i32 {
    return 0;
}
pub fn perfSetOptions(options: u32) void {
    @atomicStore(u32, &g_perf_options, options, .monotonic);
}
pub fn perfGetStatus() u32 {
    return 0;
}

// ============================================================================
// Exact Windows COM Vtable Definitions & Slot Assertions
// ============================================================================

pub const IDirect3D9Vtbl = extern struct {
    // IUnknown (0..2)
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    // IDirect3D9 (3..16)
    RegisterSoftwareDevice: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    GetAdapterCount: *const fn (*anyopaque) callconv(win_cc) u32,
    GetAdapterIdentifier: *const fn (*anyopaque, u32, u32, *d3d9.D3DADAPTER_IDENTIFIER9) callconv(win_cc) i32,
    GetAdapterModeCount: *const fn (*anyopaque, u32, d3d9.D3DFORMAT) callconv(win_cc) u32,
    EnumAdapterModes: *const fn (*anyopaque, u32, d3d9.D3DFORMAT, u32, *d3d9.D3DDISPLAYMODE) callconv(win_cc) i32,
    GetAdapterDisplayMode: *const fn (*anyopaque, u32, *d3d9.D3DDISPLAYMODE) callconv(win_cc) i32,
    CheckDeviceType: *const fn (*anyopaque, u32, d3d9.D3DDEVTYPE, d3d9.D3DFORMAT, d3d9.D3DFORMAT, i32) callconv(win_cc) i32,
    CheckDeviceFormat: *const fn (*anyopaque, u32, d3d9.D3DDEVTYPE, d3d9.D3DFORMAT, u32, d3d9.D3DRESOURCETYPE, d3d9.D3DFORMAT) callconv(win_cc) i32,
    CheckDeviceMultiSampleType: *const fn (*anyopaque, u32, d3d9.D3DDEVTYPE, d3d9.D3DFORMAT, i32, d3d9.D3DMULTISAMPLE_TYPE, ?*u32) callconv(win_cc) i32,
    CheckDepthStencilMatch: *const fn (*anyopaque, u32, d3d9.D3DDEVTYPE, d3d9.D3DFORMAT, d3d9.D3DFORMAT, d3d9.D3DFORMAT) callconv(win_cc) i32,
    CheckDeviceFormatConversion: *const fn (*anyopaque, u32, d3d9.D3DDEVTYPE, d3d9.D3DFORMAT, d3d9.D3DFORMAT) callconv(win_cc) i32,
    GetDeviceCaps: *const fn (*anyopaque, u32, d3d9.D3DDEVTYPE, *d3d9.D3DCAPS9) callconv(win_cc) i32,
    GetAdapterMonitor: *const fn (*anyopaque, u32) callconv(win_cc) ?*anyopaque,
    CreateDevice: *const fn (*anyopaque, u32, d3d9.D3DDEVTYPE, ?*anyopaque, u32, *d3d9.D3DPRESENT_PARAMETERS, *?*anyopaque) callconv(win_cc) i32,
};

pub const IDirect3D9ExVtbl = extern struct {
    // IUnknown (0..2)
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    // IDirect3D9 (3..16)
    RegisterSoftwareDevice: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    GetAdapterCount: *const fn (*anyopaque) callconv(win_cc) u32,
    GetAdapterIdentifier: *const fn (*anyopaque, u32, u32, *d3d9.D3DADAPTER_IDENTIFIER9) callconv(win_cc) i32,
    GetAdapterModeCount: *const fn (*anyopaque, u32, d3d9.D3DFORMAT) callconv(win_cc) u32,
    EnumAdapterModes: *const fn (*anyopaque, u32, d3d9.D3DFORMAT, u32, *d3d9.D3DDISPLAYMODE) callconv(win_cc) i32,
    GetAdapterDisplayMode: *const fn (*anyopaque, u32, *d3d9.D3DDISPLAYMODE) callconv(win_cc) i32,
    CheckDeviceType: *const fn (*anyopaque, u32, d3d9.D3DDEVTYPE, d3d9.D3DFORMAT, d3d9.D3DFORMAT, i32) callconv(win_cc) i32,
    CheckDeviceFormat: *const fn (*anyopaque, u32, d3d9.D3DDEVTYPE, d3d9.D3DFORMAT, u32, d3d9.D3DRESOURCETYPE, d3d9.D3DFORMAT) callconv(win_cc) i32,
    CheckDeviceMultiSampleType: *const fn (*anyopaque, u32, d3d9.D3DDEVTYPE, d3d9.D3DFORMAT, i32, d3d9.D3DMULTISAMPLE_TYPE, ?*u32) callconv(win_cc) i32,
    CheckDepthStencilMatch: *const fn (*anyopaque, u32, d3d9.D3DDEVTYPE, d3d9.D3DFORMAT, d3d9.D3DFORMAT, d3d9.D3DFORMAT) callconv(win_cc) i32,
    CheckDeviceFormatConversion: *const fn (*anyopaque, u32, d3d9.D3DDEVTYPE, d3d9.D3DFORMAT, d3d9.D3DFORMAT) callconv(win_cc) i32,
    GetDeviceCaps: *const fn (*anyopaque, u32, d3d9.D3DDEVTYPE, *d3d9.D3DCAPS9) callconv(win_cc) i32,
    GetAdapterMonitor: *const fn (*anyopaque, u32) callconv(win_cc) ?*anyopaque,
    CreateDevice: *const fn (*anyopaque, u32, d3d9.D3DDEVTYPE, ?*anyopaque, u32, *d3d9.D3DPRESENT_PARAMETERS, *?*anyopaque) callconv(win_cc) i32,
    // IDirect3D9Ex (17..21)
    GetAdapterModeCountEx: *const fn (*anyopaque, u32, *const d3d9.D3DDISPLAYMODEFILTER) callconv(win_cc) u32,
    EnumAdapterModesEx: *const fn (*anyopaque, u32, *const d3d9.D3DDISPLAYMODEFILTER, u32, *d3d9.D3DDISPLAYMODEEX) callconv(win_cc) i32,
    GetAdapterDisplayModeEx: *const fn (*anyopaque, u32, *d3d9.D3DDISPLAYMODEEX, ?*u32) callconv(win_cc) i32,
    CreateDeviceEx: *const fn (*anyopaque, u32, d3d9.D3DDEVTYPE, ?*anyopaque, u32, *d3d9.D3DPRESENT_PARAMETERS, ?*d3d9.D3DDISPLAYMODEEX, *?*anyopaque) callconv(win_cc) i32,
    GetAdapterLUID: *const fn (*anyopaque, u32, *dxgi.LUID) callconv(win_cc) i32,
};

/// Exact 119-slot Windows IDirect3DDevice9 COM vtable (slots 0..118).
pub const IDirect3DDevice9Vtbl = extern struct {
    // IUnknown (0..2)
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    // IDirect3DDevice9 (3..118)
    TestCooperativeLevel: *const fn (*anyopaque) callconv(win_cc) i32,
    GetAvailableTextureMem: *const fn (*anyopaque) callconv(win_cc) u32,
    EvictManagedResources: *const fn (*anyopaque) callconv(win_cc) i32,
    GetDirect3D: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    GetDeviceCaps: *const fn (*anyopaque, *d3d9.D3DCAPS9) callconv(win_cc) i32,
    GetDisplayMode: *const fn (*anyopaque, u32, *d3d9.D3DDISPLAYMODE) callconv(win_cc) i32,
    GetCreationParameters: *const fn (*anyopaque, *d3d9.D3DDEVICE_CREATION_PARAMETERS) callconv(win_cc) i32,
    SetCursorProperties: *const fn (*anyopaque, u32, u32, ?*anyopaque) callconv(win_cc) i32,
    SetCursorPosition: *const fn (*anyopaque, i32, i32, u32) callconv(win_cc) void,
    ShowCursor: *const fn (*anyopaque, i32) callconv(win_cc) i32,
    CreateAdditionalSwapChain: *const fn (*anyopaque, *d3d9.D3DPRESENT_PARAMETERS, *?*anyopaque) callconv(win_cc) i32,
    GetSwapChain: *const fn (*anyopaque, u32, *?*anyopaque) callconv(win_cc) i32,
    GetNumberOfSwapChains: *const fn (*anyopaque) callconv(win_cc) u32,
    Reset: *const fn (*anyopaque, *d3d9.D3DPRESENT_PARAMETERS) callconv(win_cc) i32,
    Present: *const fn (*anyopaque, ?*const dxgi.RECT, ?*const dxgi.RECT, ?*anyopaque, ?*const anyopaque) callconv(win_cc) i32,
    GetBackBuffer: *const fn (*anyopaque, u32, u32, u32, *?*anyopaque) callconv(win_cc) i32,
    GetRasterStatus: *const fn (*anyopaque, u32, *d3d9.D3DRASTER_STATUS) callconv(win_cc) i32,
    SetDialogBoxMode: *const fn (*anyopaque, i32) callconv(win_cc) i32,
    SetGammaRamp: *const fn (*anyopaque, u32, u32, *const d3d9.D3DGAMMARAMP) callconv(win_cc) void,
    GetGammaRamp: *const fn (*anyopaque, u32, *d3d9.D3DGAMMARAMP) callconv(win_cc) void,
    CreateTexture: *const fn (*anyopaque, u32, u32, u32, u32, d3d9.D3DFORMAT, d3d9.D3DPOOL, *?*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CreateVolumeTexture: *const fn (*anyopaque, u32, u32, u32, u32, u32, d3d9.D3DFORMAT, d3d9.D3DPOOL, *?*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CreateCubeTexture: *const fn (*anyopaque, u32, u32, u32, d3d9.D3DFORMAT, d3d9.D3DPOOL, *?*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CreateVertexBuffer: *const fn (*anyopaque, u32, u32, u32, d3d9.D3DPOOL, *?*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CreateIndexBuffer: *const fn (*anyopaque, u32, u32, d3d9.D3DFORMAT, d3d9.D3DPOOL, *?*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CreateRenderTarget: *const fn (*anyopaque, u32, u32, d3d9.D3DFORMAT, d3d9.D3DMULTISAMPLE_TYPE, u32, i32, *?*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CreateDepthStencilSurface: *const fn (*anyopaque, u32, u32, d3d9.D3DFORMAT, d3d9.D3DMULTISAMPLE_TYPE, u32, i32, *?*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    UpdateSurface: *const fn (*anyopaque, ?*anyopaque, ?*const dxgi.RECT, ?*anyopaque, ?*const anyopaque) callconv(win_cc) i32,
    UpdateTexture: *const fn (*anyopaque, ?*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    GetRenderTargetData: *const fn (*anyopaque, ?*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    GetFrontBufferData: *const fn (*anyopaque, u32, ?*anyopaque) callconv(win_cc) i32,
    StretchRect: *const fn (*anyopaque, ?*anyopaque, ?*const dxgi.RECT, ?*anyopaque, ?*const dxgi.RECT, u32) callconv(win_cc) i32,
    ColorFill: *const fn (*anyopaque, ?*anyopaque, ?*const dxgi.RECT, u32) callconv(win_cc) i32,
    CreateOffscreenPlainSurface: *const fn (*anyopaque, u32, u32, d3d9.D3DFORMAT, d3d9.D3DPOOL, *?*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    SetRenderTarget: *const fn (*anyopaque, u32, ?*anyopaque) callconv(win_cc) i32,
    GetRenderTarget: *const fn (*anyopaque, u32, *?*anyopaque) callconv(win_cc) i32,
    SetDepthStencilSurface: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    GetDepthStencilSurface: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    BeginScene: *const fn (*anyopaque) callconv(win_cc) i32,
    EndScene: *const fn (*anyopaque) callconv(win_cc) i32,
    Clear: *const fn (*anyopaque, u32, ?[*]const d3d9.D3DRECT, u32, u32, f32, u32) callconv(win_cc) i32,
    SetTransform: *const fn (*anyopaque, d3d9.D3DTRANSFORMSTATETYPE, *const d3d9.D3DMATRIX) callconv(win_cc) i32,
    GetTransform: *const fn (*anyopaque, d3d9.D3DTRANSFORMSTATETYPE, *d3d9.D3DMATRIX) callconv(win_cc) i32,
    MultiplyTransform: *const fn (*anyopaque, d3d9.D3DTRANSFORMSTATETYPE, *const d3d9.D3DMATRIX) callconv(win_cc) i32,
    SetViewport: *const fn (*anyopaque, *const d3d9.D3DVIEWPORT9) callconv(win_cc) i32,
    GetViewport: *const fn (*anyopaque, *d3d9.D3DVIEWPORT9) callconv(win_cc) i32,
    SetMaterial: *const fn (*anyopaque, *const d3d9.D3DMATERIAL9) callconv(win_cc) i32,
    GetMaterial: *const fn (*anyopaque, *d3d9.D3DMATERIAL9) callconv(win_cc) i32,
    SetLight: *const fn (*anyopaque, u32, *const d3d9.D3DLIGHT9) callconv(win_cc) i32,
    GetLight: *const fn (*anyopaque, u32, *d3d9.D3DLIGHT9) callconv(win_cc) i32,
    LightEnable: *const fn (*anyopaque, u32, i32) callconv(win_cc) i32,
    GetLightEnable: *const fn (*anyopaque, u32, *i32) callconv(win_cc) i32,
    SetClipPlane: *const fn (*anyopaque, u32, *const [4]f32) callconv(win_cc) i32,
    GetClipPlane: *const fn (*anyopaque, u32, *[4]f32) callconv(win_cc) i32,
    SetRenderState: *const fn (*anyopaque, d3d9.D3DRENDERSTATETYPE, u32) callconv(win_cc) i32,
    GetRenderState: *const fn (*anyopaque, d3d9.D3DRENDERSTATETYPE, *u32) callconv(win_cc) i32,
    CreateStateBlock: *const fn (*anyopaque, u32, *?*anyopaque) callconv(win_cc) i32,
    BeginStateBlock: *const fn (*anyopaque) callconv(win_cc) i32,
    EndStateBlock: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    SetClipStatus: *const fn (*anyopaque, *const d3d9.D3DCLIPSTATUS9) callconv(win_cc) i32,
    GetClipStatus: *const fn (*anyopaque, *d3d9.D3DCLIPSTATUS9) callconv(win_cc) i32,
    GetTexture: *const fn (*anyopaque, u32, *?*anyopaque) callconv(win_cc) i32,
    SetTexture: *const fn (*anyopaque, u32, ?*anyopaque) callconv(win_cc) i32,
    GetTextureStageState: *const fn (*anyopaque, u32, d3d9.D3DTEXTURESTAGESTATETYPE, *u32) callconv(win_cc) i32,
    SetTextureStageState: *const fn (*anyopaque, u32, d3d9.D3DTEXTURESTAGESTATETYPE, u32) callconv(win_cc) i32,
    GetSamplerState: *const fn (*anyopaque, u32, d3d9.D3DSAMPLERSTATETYPE, *u32) callconv(win_cc) i32,
    SetSamplerState: *const fn (*anyopaque, u32, d3d9.D3DSAMPLERSTATETYPE, u32) callconv(win_cc) i32,
    ValidateDevice: *const fn (*anyopaque, *u32) callconv(win_cc) i32,
    SetPaletteEntries: *const fn (*anyopaque, u32, ?*const anyopaque) callconv(win_cc) i32,
    GetPaletteEntries: *const fn (*anyopaque, u32, ?*anyopaque) callconv(win_cc) i32,
    SetCurrentTexturePalette: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    GetCurrentTexturePalette: *const fn (*anyopaque, *u32) callconv(win_cc) i32,
    SetScissorRect: *const fn (*anyopaque, *const dxgi.RECT) callconv(win_cc) i32,
    GetScissorRect: *const fn (*anyopaque, *dxgi.RECT) callconv(win_cc) i32,
    SetSoftwareVertexProcessing: *const fn (*anyopaque, i32) callconv(win_cc) i32,
    GetSoftwareVertexProcessing: *const fn (*anyopaque) callconv(win_cc) i32,
    SetNPatchMode: *const fn (*anyopaque, f32) callconv(win_cc) i32,
    GetNPatchMode: *const fn (*anyopaque) callconv(win_cc) f32,
    DrawPrimitive: *const fn (*anyopaque, d3d9.D3DPRIMITIVETYPE, u32, u32) callconv(win_cc) i32,
    DrawIndexedPrimitive: *const fn (*anyopaque, d3d9.D3DPRIMITIVETYPE, i32, u32, u32, u32, u32) callconv(win_cc) i32,
    DrawPrimitiveUP: *const fn (*anyopaque, d3d9.D3DPRIMITIVETYPE, u32, ?*const anyopaque, u32) callconv(win_cc) i32,
    DrawIndexedPrimitiveUP: *const fn (*anyopaque, d3d9.D3DPRIMITIVETYPE, u32, u32, u32, ?*const anyopaque, d3d9.D3DFORMAT, ?*const anyopaque, u32) callconv(win_cc) i32,
    ProcessVertices: *const fn (*anyopaque, u32, u32, u32, ?*anyopaque, ?*anyopaque, u32) callconv(win_cc) i32,
    CreateVertexDeclaration: *const fn (*anyopaque, [*]const d3d9.D3DVERTEXELEMENT9, *?*anyopaque) callconv(win_cc) i32,
    SetVertexDeclaration: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    GetVertexDeclaration: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    SetFVF: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    GetFVF: *const fn (*anyopaque, *u32) callconv(win_cc) i32,
    CreateVertexShader: *const fn (*anyopaque, [*]const u32, *?*anyopaque) callconv(win_cc) i32,
    SetVertexShader: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    GetVertexShader: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    SetVertexShaderConstantF: *const fn (*anyopaque, u32, [*]const f32, u32) callconv(win_cc) i32,
    GetVertexShaderConstantF: *const fn (*anyopaque, u32, [*]f32, u32) callconv(win_cc) i32,
    SetVertexShaderConstantI: *const fn (*anyopaque, u32, [*]const i32, u32) callconv(win_cc) i32,
    GetVertexShaderConstantI: *const fn (*anyopaque, u32, [*]i32, u32) callconv(win_cc) i32,
    SetVertexShaderConstantB: *const fn (*anyopaque, u32, [*]const i32, u32) callconv(win_cc) i32,
    GetVertexShaderConstantB: *const fn (*anyopaque, u32, [*]i32, u32) callconv(win_cc) i32,
    SetStreamSource: *const fn (*anyopaque, u32, ?*anyopaque, u32, u32) callconv(win_cc) i32,
    GetStreamSource: *const fn (*anyopaque, u32, *?*anyopaque, *u32, *u32) callconv(win_cc) i32,
    SetStreamSourceFreq: *const fn (*anyopaque, u32, u32) callconv(win_cc) i32,
    GetStreamSourceFreq: *const fn (*anyopaque, u32, *u32) callconv(win_cc) i32,
    SetIndices: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    GetIndices: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    CreatePixelShader: *const fn (*anyopaque, [*]const u32, *?*anyopaque) callconv(win_cc) i32,
    SetPixelShader: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    GetPixelShader: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    SetPixelShaderConstantF: *const fn (*anyopaque, u32, [*]const f32, u32) callconv(win_cc) i32,
    GetPixelShaderConstantF: *const fn (*anyopaque, u32, [*]f32, u32) callconv(win_cc) i32,
    SetPixelShaderConstantI: *const fn (*anyopaque, u32, [*]const i32, u32) callconv(win_cc) i32,
    GetPixelShaderConstantI: *const fn (*anyopaque, u32, [*]i32, u32) callconv(win_cc) i32,
    SetPixelShaderConstantB: *const fn (*anyopaque, u32, [*]const i32, u32) callconv(win_cc) i32,
    GetPixelShaderConstantB: *const fn (*anyopaque, u32, [*]i32, u32) callconv(win_cc) i32,
    DrawRectPatch: *const fn (*anyopaque, u32, ?*const f32, ?*const anyopaque) callconv(win_cc) i32,
    DrawTriPatch: *const fn (*anyopaque, u32, ?*const f32, ?*const anyopaque) callconv(win_cc) i32,
    DeletePatch: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    CreateQuery: *const fn (*anyopaque, u32, ?*?*anyopaque) callconv(win_cc) i32,
};

pub const IDirect3DVertexBuffer9Vtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetDevice: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    SetPrivateData: *const fn (*anyopaque, *const abi.Guid, ?*const anyopaque, u32, u32) callconv(win_cc) i32,
    GetPrivateData: *const fn (*anyopaque, *const abi.Guid, ?*anyopaque, *u32) callconv(win_cc) i32,
    FreePrivateData: *const fn (*anyopaque, *const abi.Guid) callconv(win_cc) i32,
    SetPriority: *const fn (*anyopaque, u32) callconv(win_cc) u32,
    GetPriority: *const fn (*anyopaque) callconv(win_cc) u32,
    PreLoad: *const fn (*anyopaque) callconv(win_cc) void,
    GetType: *const fn (*anyopaque) callconv(win_cc) d3d9.D3DRESOURCETYPE,
    Lock: *const fn (*anyopaque, u32, u32, *?*anyopaque, u32) callconv(win_cc) i32,
    Unlock: *const fn (*anyopaque) callconv(win_cc) i32,
    GetDesc: *const fn (*anyopaque, *d3d9.D3DVERTEXBUFFER_DESC) callconv(win_cc) i32,
};

pub const IDirect3DIndexBuffer9Vtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetDevice: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    SetPrivateData: *const fn (*anyopaque, *const abi.Guid, ?*const anyopaque, u32, u32) callconv(win_cc) i32,
    GetPrivateData: *const fn (*anyopaque, *const abi.Guid, ?*anyopaque, *u32) callconv(win_cc) i32,
    FreePrivateData: *const fn (*anyopaque, *const abi.Guid) callconv(win_cc) i32,
    SetPriority: *const fn (*anyopaque, u32) callconv(win_cc) u32,
    GetPriority: *const fn (*anyopaque) callconv(win_cc) u32,
    PreLoad: *const fn (*anyopaque) callconv(win_cc) void,
    GetType: *const fn (*anyopaque) callconv(win_cc) d3d9.D3DRESOURCETYPE,
    Lock: *const fn (*anyopaque, u32, u32, *?*anyopaque, u32) callconv(win_cc) i32,
    Unlock: *const fn (*anyopaque) callconv(win_cc) i32,
    GetDesc: *const fn (*anyopaque, *d3d9.D3DINDEXBUFFER_DESC) callconv(win_cc) i32,
};

pub const IDirect3DSurface9Vtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetDevice: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    SetPrivateData: *const fn (*anyopaque, *const abi.Guid, ?*const anyopaque, u32, u32) callconv(win_cc) i32,
    GetPrivateData: *const fn (*anyopaque, *const abi.Guid, ?*anyopaque, *u32) callconv(win_cc) i32,
    FreePrivateData: *const fn (*anyopaque, *const abi.Guid) callconv(win_cc) i32,
    SetPriority: *const fn (*anyopaque, u32) callconv(win_cc) u32,
    GetPriority: *const fn (*anyopaque) callconv(win_cc) u32,
    PreLoad: *const fn (*anyopaque) callconv(win_cc) void,
    GetType: *const fn (*anyopaque) callconv(win_cc) d3d9.D3DRESOURCETYPE,
    GetContainer: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    GetDesc: *const fn (*anyopaque, *d3d9.D3DSURFACE_DESC) callconv(win_cc) i32,
    LockRect: *const fn (*anyopaque, *d3d9.D3DLOCKED_RECT, ?*const dxgi.RECT, u32) callconv(win_cc) i32,
    UnlockRect: *const fn (*anyopaque) callconv(win_cc) i32,
    GetDC: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    ReleaseDC: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
};

pub const IDirect3DTexture9Vtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetDevice: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    SetPrivateData: *const fn (*anyopaque, *const abi.Guid, ?*const anyopaque, u32, u32) callconv(win_cc) i32,
    GetPrivateData: *const fn (*anyopaque, *const abi.Guid, ?*anyopaque, *u32) callconv(win_cc) i32,
    FreePrivateData: *const fn (*anyopaque, *const abi.Guid) callconv(win_cc) i32,
    SetPriority: *const fn (*anyopaque, u32) callconv(win_cc) u32,
    GetPriority: *const fn (*anyopaque) callconv(win_cc) u32,
    PreLoad: *const fn (*anyopaque) callconv(win_cc) void,
    GetType: *const fn (*anyopaque) callconv(win_cc) d3d9.D3DRESOURCETYPE,
    // IDirect3DBaseTexture9 (11..16)
    SetLOD: *const fn (*anyopaque, u32) callconv(win_cc) u32,
    GetLOD: *const fn (*anyopaque) callconv(win_cc) u32,
    GetLevelCount: *const fn (*anyopaque) callconv(win_cc) u32,
    SetAutoGenFilterType: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    GetAutoGenFilterType: *const fn (*anyopaque) callconv(win_cc) u32,
    GenerateMipSubLevels: *const fn (*anyopaque) callconv(win_cc) void,
    // IDirect3DTexture9 (17..21)
    GetLevelDesc: *const fn (*anyopaque, u32, *d3d9.D3DSURFACE_DESC) callconv(win_cc) i32,
    GetSurfaceLevel: *const fn (*anyopaque, u32, *?*anyopaque) callconv(win_cc) i32,
    LockRect: *const fn (*anyopaque, u32, *d3d9.D3DLOCKED_RECT, ?*const dxgi.RECT, u32) callconv(win_cc) i32,
    UnlockRect: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    AddDirtyRect: *const fn (*anyopaque, ?*const dxgi.RECT) callconv(win_cc) i32,
};

pub const IDirect3DVertexDeclaration9Vtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetDevice: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    GetDeclaration: *const fn (*anyopaque, ?[*]d3d9.D3DVERTEXELEMENT9, *u32) callconv(win_cc) i32,
};

pub const IDirect3DShader9Vtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetDevice: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    GetFunction: *const fn (*anyopaque, ?*anyopaque, *u32) callconv(win_cc) i32,
};

pub const IDirect3DSwapChain9Vtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    Present: *const fn (*anyopaque, ?*const dxgi.RECT, ?*const dxgi.RECT, ?*anyopaque, ?*const anyopaque, u32) callconv(win_cc) i32,
    GetFrontBufferData: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    GetBackBuffer: *const fn (*anyopaque, u32, u32, *?*anyopaque) callconv(win_cc) i32,
    GetRasterStatus: *const fn (*anyopaque, *d3d9.D3DRASTER_STATUS) callconv(win_cc) i32,
    GetDisplayMode: *const fn (*anyopaque, *d3d9.D3DDISPLAYMODE) callconv(win_cc) i32,
    GetDevice: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    GetPresentParameters: *const fn (*anyopaque, *d3d9.D3DPRESENT_PARAMETERS) callconv(win_cc) i32,
};

pub const IDirect3DStateBlock9Vtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetDevice: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    Capture: *const fn (*anyopaque) callconv(win_cc) i32,
    Apply: *const fn (*anyopaque) callconv(win_cc) i32,
};

pub const IDirect3DQuery9Vtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetDevice: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    GetType: *const fn (*anyopaque) callconv(win_cc) u32,
    GetDataSize: *const fn (*anyopaque) callconv(win_cc) u32,
    Issue: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    GetData: *const fn (*anyopaque, ?*anyopaque, u32, u32) callconv(win_cc) i32,
};

comptime {
    abi.assertVtableCount(IDirect3D9Vtbl, 17);
    abi.assertVtableSlot(IDirect3D9Vtbl, "GetAdapterCount", 4);
    abi.assertVtableSlot(IDirect3D9Vtbl, "GetAdapterIdentifier", 5);
    abi.assertVtableSlot(IDirect3D9Vtbl, "GetDeviceCaps", 14);
    abi.assertVtableSlot(IDirect3D9Vtbl, "CreateDevice", 16);

    abi.assertVtableCount(IDirect3D9ExVtbl, 22);
    abi.assertVtableSlot(IDirect3D9ExVtbl, "CreateDevice", 16);
    abi.assertVtableSlot(IDirect3D9ExVtbl, "CreateDeviceEx", 20);
    abi.assertVtableSlot(IDirect3D9ExVtbl, "GetAdapterLUID", 21);

    abi.assertVtableCount(IDirect3DDevice9Vtbl, 119);
    abi.assertVtableSlot(IDirect3DDevice9Vtbl, "Reset", 16);
    abi.assertVtableSlot(IDirect3DDevice9Vtbl, "Present", 17);
    abi.assertVtableSlot(IDirect3DDevice9Vtbl, "GetBackBuffer", 18);
    abi.assertVtableSlot(IDirect3DDevice9Vtbl, "CreateTexture", 23);
    abi.assertVtableSlot(IDirect3DDevice9Vtbl, "CreateVertexBuffer", 26);
    abi.assertVtableSlot(IDirect3DDevice9Vtbl, "CreateIndexBuffer", 27);
    abi.assertVtableSlot(IDirect3DDevice9Vtbl, "SetRenderTarget", 37);
    abi.assertVtableSlot(IDirect3DDevice9Vtbl, "BeginScene", 41);
    abi.assertVtableSlot(IDirect3DDevice9Vtbl, "EndScene", 42);
    abi.assertVtableSlot(IDirect3DDevice9Vtbl, "Clear", 43);
    abi.assertVtableSlot(IDirect3DDevice9Vtbl, "SetTransform", 44);
    abi.assertVtableSlot(IDirect3DDevice9Vtbl, "SetViewport", 47);
    abi.assertVtableSlot(IDirect3DDevice9Vtbl, "SetRenderState", 57);
    abi.assertVtableSlot(IDirect3DDevice9Vtbl, "SetTexture", 65);
    abi.assertVtableSlot(IDirect3DDevice9Vtbl, "SetSamplerState", 69);
    abi.assertVtableSlot(IDirect3DDevice9Vtbl, "DrawPrimitive", 81);
    abi.assertVtableSlot(IDirect3DDevice9Vtbl, "DrawIndexedPrimitive", 82);
    abi.assertVtableSlot(IDirect3DDevice9Vtbl, "DrawPrimitiveUP", 83);
    abi.assertVtableSlot(IDirect3DDevice9Vtbl, "DrawIndexedPrimitiveUP", 84);
    abi.assertVtableSlot(IDirect3DDevice9Vtbl, "CreateVertexDeclaration", 86);
    abi.assertVtableSlot(IDirect3DDevice9Vtbl, "SetFVF", 89);
    abi.assertVtableSlot(IDirect3DDevice9Vtbl, "CreateVertexShader", 91);
    abi.assertVtableSlot(IDirect3DDevice9Vtbl, "SetVertexShaderConstantF", 94);
    abi.assertVtableSlot(IDirect3DDevice9Vtbl, "SetStreamSource", 100);
    abi.assertVtableSlot(IDirect3DDevice9Vtbl, "SetIndices", 104);
    abi.assertVtableSlot(IDirect3DDevice9Vtbl, "CreatePixelShader", 106);
    abi.assertVtableSlot(IDirect3DDevice9Vtbl, "SetPixelShaderConstantF", 109);
    abi.assertVtableSlot(IDirect3DDevice9Vtbl, "CreateQuery", 118);

    abi.assertVtableCount(IDirect3DVertexBuffer9Vtbl, 14);
    abi.assertVtableCount(IDirect3DIndexBuffer9Vtbl, 14);
    abi.assertVtableCount(IDirect3DSurface9Vtbl, 17);
    abi.assertVtableCount(IDirect3DTexture9Vtbl, 22);
    abi.assertVtableCount(IDirect3DVertexDeclaration9Vtbl, 5);
    abi.assertVtableCount(IDirect3DShader9Vtbl, 5);
    abi.assertVtableCount(IDirect3DSwapChain9Vtbl, 10);
    abi.assertVtableCount(IDirect3DStateBlock9Vtbl, 6);
    abi.assertVtableCount(IDirect3DQuery9Vtbl, 8);
}

// ============================================================================
// Resource COM Objects Backed by Bitters Core Resources
// ============================================================================

pub const VertexBuffer9 = extern struct {
    lpVtbl: *const IDirect3DVertexBuffer9Vtbl = &vb9_vtbl,
    refs: abi.ComRefCount = .{},
    parent: ?*Device9 = null,
    buf: *res.Buffer,
    desc: d3d9.D3DVERTEXBUFFER_DESC = .{},
    priority: u32 = 0,

    pub fn create(parent: ?*Device9, length: u32, usage: u32, fvf: u32, pool: d3d9.D3DPOOL) ?*VertexBuffer9 {
        const b = res.Buffer.create(.{
            .ByteWidth = @max(length, 1),
            .Usage = if ((usage & d3d9.D3DUSAGE.DYNAMIC) != 0) .DYNAMIC else .DEFAULT,
            .BindFlags = d3d11_types.D3D11_BIND_FLAG.VERTEX_BUFFER,
            .CPUAccessFlags = d3d11_types.D3D11_CPU_ACCESS_FLAG.WRITE,
        }, null) orelse return null;
        const self = std.heap.page_allocator.create(VertexBuffer9) catch {
            _ = res.Buffer.release(b);
            return null;
        };
        self.* = .{
            .parent = parent,
            .buf = b,
            .desc = .{
                .Format = .VERTEXDATA,
                .Type = .VERTEXBUFFER,
                .Usage = usage,
                .Pool = pool,
                .Size = length,
                .FVF = fvf,
            },
        };
        return self;
    }

    fn fromOpaque(p: *anyopaque) *VertexBuffer9 {
        return @ptrCast(@alignCast(p));
    }
    fn qi(self_raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (riid.eql(abi.IID.IUnknown) or riid.eql(d3d9.IID.IDirect3DResource9) or riid.eql(d3d9.IID.IDirect3DVertexBuffer9)) {
            _ = self.refs.addRef();
            ppv.* = self;
            return d3d9.D3D_OK;
        }
        ppv.* = null;
        return HResult.E_NOINTERFACE;
    }
    fn addRef(self_raw: *anyopaque) callconv(win_cc) u32 {
        return fromOpaque(self_raw).refs.addRef();
    }
    pub fn release(self_raw: *anyopaque) callconv(win_cc) u32 {
        const self = fromOpaque(self_raw);
        const rem = self.refs.release();
        if (rem == 0) {
            _ = res.Buffer.release(self.buf);
            std.heap.page_allocator.destroy(self);
        }
        return rem;
    }
    fn getDevice(self_raw: *anyopaque, out: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (self.parent) |p| {
            _ = p.refs.addRef();
            out.* = p;
            return d3d9.D3D_OK;
        }
        out.* = null;
        return d3d9.D3DERR_INVALIDCALL;
    }
    fn setPriv(_: *anyopaque, _: *const abi.Guid, _: ?*const anyopaque, _: u32, _: u32) callconv(win_cc) i32 {
        return d3d9.D3D_OK;
    }
    fn getPriv(_: *anyopaque, _: *const abi.Guid, _: ?*anyopaque, _: *u32) callconv(win_cc) i32 {
        return d3d9.D3DERR_NOTFOUND;
    }
    fn freePriv(_: *anyopaque, _: *const abi.Guid) callconv(win_cc) i32 {
        return d3d9.D3D_OK;
    }
    fn setPrio(self_raw: *anyopaque, p: u32) callconv(win_cc) u32 {
        const self = fromOpaque(self_raw);
        const old = self.priority;
        self.priority = p;
        return old;
    }
    fn getPrio(self_raw: *anyopaque) callconv(win_cc) u32 {
        return fromOpaque(self_raw).priority;
    }
    fn preLoad(_: *anyopaque) callconv(win_cc) void {}
    fn getType(_: *anyopaque) callconv(win_cc) d3d9.D3DRESOURCETYPE {
        return .VERTEXBUFFER;
    }
    fn lock(self_raw: *anyopaque, offset: u32, _: u32, ppb_data: *?*anyopaque, _: u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        const s = self.buf.slice();
        if (offset > s.len) return d3d9.D3DERR_INVALIDCALL;
        ppb_data.* = if (s.len > 0) @ptrCast(s.ptr + offset) else null;
        return d3d9.D3D_OK;
    }
    fn unlock(self_raw: *anyopaque) callconv(win_cc) i32 {
        fromOpaque(self_raw).buf.gpu_dirty = true;
        return d3d9.D3D_OK;
    }
    fn getDesc(self_raw: *anyopaque, out: *d3d9.D3DVERTEXBUFFER_DESC) callconv(win_cc) i32 {
        out.* = fromOpaque(self_raw).desc;
        return d3d9.D3D_OK;
    }
};

const vb9_vtbl = IDirect3DVertexBuffer9Vtbl{
    .QueryInterface = VertexBuffer9.qi,
    .AddRef = VertexBuffer9.addRef,
    .Release = VertexBuffer9.release,
    .GetDevice = VertexBuffer9.getDevice,
    .SetPrivateData = VertexBuffer9.setPriv,
    .GetPrivateData = VertexBuffer9.getPriv,
    .FreePrivateData = VertexBuffer9.freePriv,
    .SetPriority = VertexBuffer9.setPrio,
    .GetPriority = VertexBuffer9.getPrio,
    .PreLoad = VertexBuffer9.preLoad,
    .GetType = VertexBuffer9.getType,
    .Lock = VertexBuffer9.lock,
    .Unlock = VertexBuffer9.unlock,
    .GetDesc = VertexBuffer9.getDesc,
};

pub const IndexBuffer9 = extern struct {
    lpVtbl: *const IDirect3DIndexBuffer9Vtbl = &ib9_vtbl,
    refs: abi.ComRefCount = .{},
    parent: ?*Device9 = null,
    buf: *res.Buffer,
    desc: d3d9.D3DINDEXBUFFER_DESC = .{},
    priority: u32 = 0,

    pub fn create(parent: ?*Device9, length: u32, usage: u32, fmt: d3d9.D3DFORMAT, pool: d3d9.D3DPOOL) ?*IndexBuffer9 {
        const b = res.Buffer.create(.{
            .ByteWidth = @max(length, 2),
            .Usage = if ((usage & d3d9.D3DUSAGE.DYNAMIC) != 0) .DYNAMIC else .DEFAULT,
            .BindFlags = d3d11_types.D3D11_BIND_FLAG.INDEX_BUFFER,
            .CPUAccessFlags = d3d11_types.D3D11_CPU_ACCESS_FLAG.WRITE,
        }, null) orelse return null;
        const self = std.heap.page_allocator.create(IndexBuffer9) catch {
            _ = res.Buffer.release(b);
            return null;
        };
        self.* = .{
            .parent = parent,
            .buf = b,
            .desc = .{
                .Format = fmt,
                .Type = .INDEXBUFFER,
                .Usage = usage,
                .Pool = pool,
                .Size = length,
            },
        };
        return self;
    }

    fn fromOpaque(p: *anyopaque) *IndexBuffer9 {
        return @ptrCast(@alignCast(p));
    }
    fn qi(self_raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (riid.eql(abi.IID.IUnknown) or riid.eql(d3d9.IID.IDirect3DResource9) or riid.eql(d3d9.IID.IDirect3DIndexBuffer9)) {
            _ = self.refs.addRef();
            ppv.* = self;
            return d3d9.D3D_OK;
        }
        ppv.* = null;
        return HResult.E_NOINTERFACE;
    }
    fn addRef(self_raw: *anyopaque) callconv(win_cc) u32 {
        return fromOpaque(self_raw).refs.addRef();
    }
    pub fn release(self_raw: *anyopaque) callconv(win_cc) u32 {
        const self = fromOpaque(self_raw);
        const rem = self.refs.release();
        if (rem == 0) {
            _ = res.Buffer.release(self.buf);
            std.heap.page_allocator.destroy(self);
        }
        return rem;
    }
    fn getDevice(self_raw: *anyopaque, out: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (self.parent) |p| {
            _ = p.refs.addRef();
            out.* = p;
            return d3d9.D3D_OK;
        }
        out.* = null;
        return d3d9.D3DERR_INVALIDCALL;
    }
    fn setPriv(_: *anyopaque, _: *const abi.Guid, _: ?*const anyopaque, _: u32, _: u32) callconv(win_cc) i32 {
        return d3d9.D3D_OK;
    }
    fn getPriv(_: *anyopaque, _: *const abi.Guid, _: ?*anyopaque, _: *u32) callconv(win_cc) i32 {
        return d3d9.D3DERR_NOTFOUND;
    }
    fn freePriv(_: *anyopaque, _: *const abi.Guid) callconv(win_cc) i32 {
        return d3d9.D3D_OK;
    }
    fn setPrio(self_raw: *anyopaque, p: u32) callconv(win_cc) u32 {
        const self = fromOpaque(self_raw);
        const old = self.priority;
        self.priority = p;
        return old;
    }
    fn getPrio(self_raw: *anyopaque) callconv(win_cc) u32 {
        return fromOpaque(self_raw).priority;
    }
    fn preLoad(_: *anyopaque) callconv(win_cc) void {}
    fn getType(_: *anyopaque) callconv(win_cc) d3d9.D3DRESOURCETYPE {
        return .INDEXBUFFER;
    }
    fn lock(self_raw: *anyopaque, offset: u32, _: u32, ppb_data: *?*anyopaque, _: u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        const s = self.buf.slice();
        if (offset > s.len) return d3d9.D3DERR_INVALIDCALL;
        ppb_data.* = if (s.len > 0) @ptrCast(s.ptr + offset) else null;
        return d3d9.D3D_OK;
    }
    fn unlock(self_raw: *anyopaque) callconv(win_cc) i32 {
        fromOpaque(self_raw).buf.gpu_dirty = true;
        return d3d9.D3D_OK;
    }
    fn getDesc(self_raw: *anyopaque, out: *d3d9.D3DINDEXBUFFER_DESC) callconv(win_cc) i32 {
        out.* = fromOpaque(self_raw).desc;
        return d3d9.D3D_OK;
    }
};

const ib9_vtbl = IDirect3DIndexBuffer9Vtbl{
    .QueryInterface = IndexBuffer9.qi,
    .AddRef = IndexBuffer9.addRef,
    .Release = IndexBuffer9.release,
    .GetDevice = IndexBuffer9.getDevice,
    .SetPrivateData = IndexBuffer9.setPriv,
    .GetPrivateData = IndexBuffer9.getPriv,
    .FreePrivateData = IndexBuffer9.freePriv,
    .SetPriority = IndexBuffer9.setPrio,
    .GetPriority = IndexBuffer9.getPrio,
    .PreLoad = IndexBuffer9.preLoad,
    .GetType = IndexBuffer9.getType,
    .Lock = IndexBuffer9.lock,
    .Unlock = IndexBuffer9.unlock,
    .GetDesc = IndexBuffer9.getDesc,
};

pub const Surface9 = extern struct {
    lpVtbl: *const IDirect3DSurface9Vtbl = &surf9_vtbl,
    refs: abi.ComRefCount = .{},
    parent: ?*Device9 = null,
    tex: *res.Texture2D,
    desc: d3d9.D3DSURFACE_DESC = .{},
    priority: u32 = 0,

    pub fn create(
        parent: ?*Device9,
        width: u32,
        height: u32,
        fmt: d3d9.D3DFORMAT,
        usage: u32,
        pool: d3d9.D3DPOOL,
        ms_type: d3d9.D3DMULTISAMPLE_TYPE,
        ms_qual: u32,
    ) ?*Surface9 {
        const dxgi_fmt_raw = d3d9.toDxgiFormat(fmt);
        const dxgi_fmt: dxgi.DXGI_FORMAT = if (dxgi_fmt_raw == .UNKNOWN) .B8G8R8A8_UNORM else dxgi_fmt_raw;
        var bind_flags: u32 = d3d11_types.D3D11_BIND_FLAG.SHADER_RESOURCE;
        if ((usage & d3d9.D3DUSAGE.RENDERTARGET) != 0) bind_flags |= d3d11_types.D3D11_BIND_FLAG.RENDER_TARGET;
        if ((usage & d3d9.D3DUSAGE.DEPTHSTENCIL) != 0 or d3d9.isDepthFormat(fmt)) bind_flags = d3d11_types.D3D11_BIND_FLAG.DEPTH_STENCIL;

        const t = res.Texture2D.create(.{
            .Width = @max(width, 1),
            .Height = @max(height, 1),
            .MipLevels = 1,
            .ArraySize = 1,
            .Format = dxgi_fmt,
            .SampleDesc = .{ .Count = 1, .Quality = 0 },
            .Usage = .DEFAULT,
            .BindFlags = bind_flags,
        }, null) orelse return null;

        return wrapTexture(parent, t, fmt, usage, pool, ms_type, ms_qual, false);
    }

    pub fn wrapTexture(
        parent: ?*Device9,
        tex: *res.Texture2D,
        fmt: d3d9.D3DFORMAT,
        usage: u32,
        pool: d3d9.D3DPOOL,
        ms_type: d3d9.D3DMULTISAMPLE_TYPE,
        ms_qual: u32,
        add_tex_ref: bool,
    ) ?*Surface9 {
        const self = std.heap.page_allocator.create(Surface9) catch {
            if (!add_tex_ref) _ = res.Texture2D.release(tex);
            return null;
        };
        if (add_tex_ref) _ = tex.refs.addRef();
        self.* = .{
            .parent = parent,
            .tex = tex,
            .desc = .{
                .Format = fmt,
                .Type = .SURFACE,
                .Usage = usage,
                .Pool = pool,
                .MultiSampleType = ms_type,
                .MultiSampleQuality = ms_qual,
                .Width = tex.desc.Width,
                .Height = tex.desc.Height,
            },
        };
        return self;
    }

    fn fromOpaque(p: *anyopaque) *Surface9 {
        return @ptrCast(@alignCast(p));
    }
    fn qi(self_raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (riid.eql(abi.IID.IUnknown) or riid.eql(d3d9.IID.IDirect3DResource9) or riid.eql(d3d9.IID.IDirect3DSurface9)) {
            _ = self.refs.addRef();
            ppv.* = self;
            return d3d9.D3D_OK;
        }
        ppv.* = null;
        return HResult.E_NOINTERFACE;
    }
    fn addRef(self_raw: *anyopaque) callconv(win_cc) u32 {
        return fromOpaque(self_raw).refs.addRef();
    }
    pub fn release(self_raw: *anyopaque) callconv(win_cc) u32 {
        const self = fromOpaque(self_raw);
        const rem = self.refs.release();
        if (rem == 0) {
            _ = res.Texture2D.release(self.tex);
            std.heap.page_allocator.destroy(self);
        }
        return rem;
    }
    fn getDevice(self_raw: *anyopaque, out: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (self.parent) |p| {
            _ = p.refs.addRef();
            out.* = p;
            return d3d9.D3D_OK;
        }
        out.* = null;
        return d3d9.D3DERR_INVALIDCALL;
    }
    fn setPriv(_: *anyopaque, _: *const abi.Guid, _: ?*const anyopaque, _: u32, _: u32) callconv(win_cc) i32 {
        return d3d9.D3D_OK;
    }
    fn getPriv(_: *anyopaque, _: *const abi.Guid, _: ?*anyopaque, _: *u32) callconv(win_cc) i32 {
        return d3d9.D3DERR_NOTFOUND;
    }
    fn freePriv(_: *anyopaque, _: *const abi.Guid) callconv(win_cc) i32 {
        return d3d9.D3D_OK;
    }
    fn setPrio(self_raw: *anyopaque, p: u32) callconv(win_cc) u32 {
        const self = fromOpaque(self_raw);
        const old = self.priority;
        self.priority = p;
        return old;
    }
    fn getPrio(self_raw: *anyopaque) callconv(win_cc) u32 {
        return fromOpaque(self_raw).priority;
    }
    fn preLoad(_: *anyopaque) callconv(win_cc) void {}
    fn getType(_: *anyopaque) callconv(win_cc) d3d9.D3DRESOURCETYPE {
        return .SURFACE;
    }
    fn getContainer(_: *anyopaque, _: *const abi.Guid, out: *?*anyopaque) callconv(win_cc) i32 {
        out.* = null;
        return HResult.E_NOINTERFACE;
    }
    fn getDesc(self_raw: *anyopaque, out: *d3d9.D3DSURFACE_DESC) callconv(win_cc) i32 {
        out.* = fromOpaque(self_raw).desc;
        return d3d9.D3D_OK;
    }
    fn lockRect(self_raw: *anyopaque, locked: *d3d9.D3DLOCKED_RECT, rect: ?*const dxgi.RECT, _: u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (self.tex.cpu_stale) {
            if (self.parent) |dev| {
                if (dev.gpuDev()) |gpu| gpu.readbackTextureToCpu(self.tex);
            }
        }
        const pitch = self.tex.row_pitch;
        const bpp = d3d11_types.formatBytesPerPixel(self.tex.desc.Format);
        var byte_off: usize = 0;
        if (rect) |r| {
            const x: usize = @intCast(@max(r.left, 0));
            const y: usize = @intCast(@max(r.top, 0));
            byte_off = y * pitch + x * bpp;
        }
        const buf = self.tex.slice();
        if (byte_off > buf.len) return d3d9.D3DERR_INVALIDCALL;
        locked.Pitch = @intCast(pitch);
        locked.pBits = if (buf.len > 0) @ptrCast(buf.ptr + byte_off) else null;
        return d3d9.D3D_OK;
    }
    fn unlockRect(self_raw: *anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        self.tex.gpu_dirty = true;
        self.tex.has_contents = true;
        self.tex.cpu_stale = false;
        return d3d9.D3D_OK;
    }
    fn getDC(_: *anyopaque, out: *?*anyopaque) callconv(win_cc) i32 {
        out.* = null;
        return d3d9.D3DERR_INVALIDCALL;
    }
    fn releaseDC(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
        return d3d9.D3D_OK;
    }
};

const surf9_vtbl = IDirect3DSurface9Vtbl{
    .QueryInterface = Surface9.qi,
    .AddRef = Surface9.addRef,
    .Release = Surface9.release,
    .GetDevice = Surface9.getDevice,
    .SetPrivateData = Surface9.setPriv,
    .GetPrivateData = Surface9.getPriv,
    .FreePrivateData = Surface9.freePriv,
    .SetPriority = Surface9.setPrio,
    .GetPriority = Surface9.getPrio,
    .PreLoad = Surface9.preLoad,
    .GetType = Surface9.getType,
    .GetContainer = Surface9.getContainer,
    .GetDesc = Surface9.getDesc,
    .LockRect = Surface9.lockRect,
    .UnlockRect = Surface9.unlockRect,
    .GetDC = Surface9.getDC,
    .ReleaseDC = Surface9.releaseDC,
};

pub const Texture9 = extern struct {
    lpVtbl: *const IDirect3DTexture9Vtbl = &tex9_vtbl,
    refs: abi.ComRefCount = .{},
    parent: ?*Device9 = null,
    surface0: *Surface9,
    srv: *res.View,
    levels: u32 = 1,
    lod: u32 = 0,
    autogen_filter: u32 = 2,
    priority: u32 = 0,

    pub fn create(
        parent: ?*Device9,
        width: u32,
        height: u32,
        levels: u32,
        usage: u32,
        fmt: d3d9.D3DFORMAT,
        pool: d3d9.D3DPOOL,
    ) ?*Texture9 {
        const s0 = Surface9.create(parent, width, height, fmt, usage, pool, .NONE, 0) orelse return null;
        const srv = res.View.create(.srv, s0.tex) orelse {
            _ = Surface9.release(s0);
            return null;
        };
        const self = std.heap.page_allocator.create(Texture9) catch {
            _ = res.View.release(srv);
            _ = Surface9.release(s0);
            return null;
        };
        self.* = .{
            .parent = parent,
            .surface0 = s0,
            .srv = srv,
            .levels = if (levels == 0) 1 else levels,
        };
        return self;
    }

    fn fromOpaque(p: *anyopaque) *Texture9 {
        return @ptrCast(@alignCast(p));
    }
    fn qi(self_raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (riid.eql(abi.IID.IUnknown) or
            riid.eql(d3d9.IID.IDirect3DResource9) or
            riid.eql(d3d9.IID.IDirect3DBaseTexture9) or
            riid.eql(d3d9.IID.IDirect3DTexture9))
        {
            _ = self.refs.addRef();
            ppv.* = self;
            return d3d9.D3D_OK;
        }
        ppv.* = null;
        return HResult.E_NOINTERFACE;
    }
    fn addRef(self_raw: *anyopaque) callconv(win_cc) u32 {
        return fromOpaque(self_raw).refs.addRef();
    }
    pub fn release(self_raw: *anyopaque) callconv(win_cc) u32 {
        const self = fromOpaque(self_raw);
        const rem = self.refs.release();
        if (rem == 0) {
            _ = res.View.release(self.srv);
            _ = Surface9.release(self.surface0);
            std.heap.page_allocator.destroy(self);
        }
        return rem;
    }
    fn getDevice(self_raw: *anyopaque, out: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (self.parent) |p| {
            _ = p.refs.addRef();
            out.* = p;
            return d3d9.D3D_OK;
        }
        out.* = null;
        return d3d9.D3DERR_INVALIDCALL;
    }
    fn setPriv(_: *anyopaque, _: *const abi.Guid, _: ?*const anyopaque, _: u32, _: u32) callconv(win_cc) i32 {
        return d3d9.D3D_OK;
    }
    fn getPriv(_: *anyopaque, _: *const abi.Guid, _: ?*anyopaque, _: *u32) callconv(win_cc) i32 {
        return d3d9.D3DERR_NOTFOUND;
    }
    fn freePriv(_: *anyopaque, _: *const abi.Guid) callconv(win_cc) i32 {
        return d3d9.D3D_OK;
    }
    fn setPrio(self_raw: *anyopaque, p: u32) callconv(win_cc) u32 {
        const self = fromOpaque(self_raw);
        const old = self.priority;
        self.priority = p;
        return old;
    }
    fn getPrio(self_raw: *anyopaque) callconv(win_cc) u32 {
        return fromOpaque(self_raw).priority;
    }
    fn preLoad(_: *anyopaque) callconv(win_cc) void {}
    fn getType(_: *anyopaque) callconv(win_cc) d3d9.D3DRESOURCETYPE {
        return .TEXTURE;
    }
    fn setLod(self_raw: *anyopaque, l: u32) callconv(win_cc) u32 {
        const self = fromOpaque(self_raw);
        const old = self.lod;
        self.lod = l;
        return old;
    }
    fn getLod(self_raw: *anyopaque) callconv(win_cc) u32 {
        return fromOpaque(self_raw).lod;
    }
    fn getLevelCount(self_raw: *anyopaque) callconv(win_cc) u32 {
        return fromOpaque(self_raw).levels;
    }
    fn setAutoGen(self_raw: *anyopaque, f: u32) callconv(win_cc) i32 {
        fromOpaque(self_raw).autogen_filter = f;
        return d3d9.D3D_OK;
    }
    fn getAutoGen(self_raw: *anyopaque) callconv(win_cc) u32 {
        return fromOpaque(self_raw).autogen_filter;
    }
    fn genMips(_: *anyopaque) callconv(win_cc) void {}
    fn getLevelDesc(self_raw: *anyopaque, level: u32, desc: *d3d9.D3DSURFACE_DESC) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (level >= self.levels) return d3d9.D3DERR_INVALIDCALL;
        var d = self.surface0.desc;
        if (level > 0) {
            const sh: u5 = @intCast(@min(level, 31));
            d.Width = @max(d.Width >> sh, 1);
            d.Height = @max(d.Height >> sh, 1);
        }
        desc.* = d;
        return d3d9.D3D_OK;
    }
    fn getSurfaceLevel(self_raw: *anyopaque, level: u32, out: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (level >= self.levels) {
            out.* = null;
            return d3d9.D3DERR_INVALIDCALL;
        }
        _ = self.surface0.refs.addRef();
        out.* = self.surface0;
        return d3d9.D3D_OK;
    }
    fn lockRect(self_raw: *anyopaque, level: u32, locked: *d3d9.D3DLOCKED_RECT, rect: ?*const dxgi.RECT, flags: u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (level >= self.levels) return d3d9.D3DERR_INVALIDCALL;
        return Surface9.lockRect(self.surface0, locked, rect, flags);
    }
    fn unlockRect(self_raw: *anyopaque, level: u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (level >= self.levels) return d3d9.D3DERR_INVALIDCALL;
        return Surface9.unlockRect(self.surface0);
    }
    fn addDirtyRect(_: *anyopaque, _: ?*const dxgi.RECT) callconv(win_cc) i32 {
        return d3d9.D3D_OK;
    }
};

const tex9_vtbl = IDirect3DTexture9Vtbl{
    .QueryInterface = Texture9.qi,
    .AddRef = Texture9.addRef,
    .Release = Texture9.release,
    .GetDevice = Texture9.getDevice,
    .SetPrivateData = Texture9.setPriv,
    .GetPrivateData = Texture9.getPriv,
    .FreePrivateData = Texture9.freePriv,
    .SetPriority = Texture9.setPrio,
    .GetPriority = Texture9.getPrio,
    .PreLoad = Texture9.preLoad,
    .GetType = Texture9.getType,
    .SetLOD = Texture9.setLod,
    .GetLOD = Texture9.getLod,
    .GetLevelCount = Texture9.getLevelCount,
    .SetAutoGenFilterType = Texture9.setAutoGen,
    .GetAutoGenFilterType = Texture9.getAutoGen,
    .GenerateMipSubLevels = Texture9.genMips,
    .GetLevelDesc = Texture9.getLevelDesc,
    .GetSurfaceLevel = Texture9.getSurfaceLevel,
    .LockRect = Texture9.lockRect,
    .UnlockRect = Texture9.unlockRect,
    .AddDirtyRect = Texture9.addDirtyRect,
};

pub const VertexDeclaration9 = extern struct {
    lpVtbl: *const IDirect3DVertexDeclaration9Vtbl = &vdecl9_vtbl,
    refs: abi.ComRefCount = .{},
    parent: ?*Device9 = null,
    elem_count: u32 = 0,
    elems: [17]d3d9.D3DVERTEXELEMENT9 = @splat(d3d9.D3DVERTEXELEMENT9.END),
    input_layout: *res.StateObject,

    pub fn create(parent: ?*Device9, raw_elems: [*]const d3d9.D3DVERTEXELEMENT9) ?*VertexDeclaration9 {
        var elems: [17]d3d9.D3DVERTEXELEMENT9 = @splat(d3d9.D3DVERTEXELEMENT9.END);
        var n: u32 = 0;
        while (n < 16) : (n += 1) {
            elems[n] = raw_elems[n];
            if (elems[n].isEnd()) break;
        }
        elems[n] = d3d9.D3DVERTEXELEMENT9.END;
        const il = fixed_func.buildInputLayoutFromDecl(elems[0..n]) orelse return null;
        const self = std.heap.page_allocator.create(VertexDeclaration9) catch {
            _ = res.StateObject.release(il);
            return null;
        };
        self.* = .{
            .parent = parent,
            .elem_count = n + 1,
            .elems = elems,
            .input_layout = il,
        };
        return self;
    }

    fn fromOpaque(p: *anyopaque) *VertexDeclaration9 {
        return @ptrCast(@alignCast(p));
    }
    fn qi(self_raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (riid.eql(abi.IID.IUnknown) or riid.eql(d3d9.IID.IDirect3DVertexDeclaration9)) {
            _ = self.refs.addRef();
            ppv.* = self;
            return d3d9.D3D_OK;
        }
        ppv.* = null;
        return HResult.E_NOINTERFACE;
    }
    fn addRef(self_raw: *anyopaque) callconv(win_cc) u32 {
        return fromOpaque(self_raw).refs.addRef();
    }
    pub fn release(self_raw: *anyopaque) callconv(win_cc) u32 {
        const self = fromOpaque(self_raw);
        const rem = self.refs.release();
        if (rem == 0) {
            _ = res.StateObject.release(self.input_layout);
            std.heap.page_allocator.destroy(self);
        }
        return rem;
    }
    fn getDevice(self_raw: *anyopaque, out: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (self.parent) |p| {
            _ = p.refs.addRef();
            out.* = p;
            return d3d9.D3D_OK;
        }
        out.* = null;
        return d3d9.D3DERR_INVALIDCALL;
    }
    fn getDecl(self_raw: *anyopaque, out_elems: ?[*]d3d9.D3DVERTEXELEMENT9, num_elems: *u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        num_elems.* = self.elem_count;
        if (out_elems) |dst| {
            for (0..self.elem_count) |i| dst[i] = self.elems[i];
        }
        return d3d9.D3D_OK;
    }
};

const vdecl9_vtbl = IDirect3DVertexDeclaration9Vtbl{
    .QueryInterface = VertexDeclaration9.qi,
    .AddRef = VertexDeclaration9.addRef,
    .Release = VertexDeclaration9.release,
    .GetDevice = VertexDeclaration9.getDevice,
    .GetDeclaration = VertexDeclaration9.getDecl,
};

fn scanDxsoWordCount(func_ptr: [*]const u32) usize {
    var i: usize = 1;
    const max_words: usize = 65536;
    while (i < max_words) : (i += 1) {
        const w = func_ptr[i];
        const op: u16 = @truncate(w & 0xFFFF);
        if (op == 0xFFFF) return i + 1;
        if (op == dxso.COMMENT_OPCODE) {
            const skip: usize = @intCast((w >> 16) & 0x7FFF);
            i += skip;
        }
    }
    return 0;
}

pub const Shader9 = extern struct {
    lpVtbl: *const IDirect3DShader9Vtbl = &shader9_vtbl,
    refs: abi.ComRefCount = .{},
    parent: ?*Device9 = null,
    kind: res.ShaderKind = .vertex,
    core_shader: *res.Shader,
    tokens_ptr: ?[*]u32 = null,
    tokens_len: usize = 0,

    pub fn create(parent: ?*Device9, kind: res.ShaderKind, func_ptr: [*]const u32) ?*Shader9 {
        const word_count = scanDxsoWordCount(func_ptr);
        if (word_count < 2) return null;
        const tok_copy = std.heap.page_allocator.alloc(u32, word_count) catch return null;
        @memcpy(tok_copy, func_ptr[0..word_count]);

        const spv_words = dxso.compileDxsoWordsToSpirv(std.heap.page_allocator, tok_copy) catch {
            std.heap.page_allocator.free(tok_copy);
            return null;
        };
        const core_sh = fixed_func.createShaderFromSpirv(kind, spv_words) orelse {
            std.heap.page_allocator.free(spv_words);
            std.heap.page_allocator.free(tok_copy);
            return null;
        };
        const self = std.heap.page_allocator.create(Shader9) catch {
            _ = res.Shader.release(core_sh);
            std.heap.page_allocator.free(tok_copy);
            return null;
        };
        self.* = .{
            .parent = parent,
            .kind = kind,
            .core_shader = core_sh,
            .tokens_ptr = tok_copy.ptr,
            .tokens_len = tok_copy.len,
        };
        return self;
    }

    fn fromOpaque(p: *anyopaque) *Shader9 {
        return @ptrCast(@alignCast(p));
    }
    fn qi(self_raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        const match = riid.eql(abi.IID.IUnknown) or switch (self.kind) {
            .vertex => riid.eql(d3d9.IID.IDirect3DVertexShader9),
            .pixel => riid.eql(d3d9.IID.IDirect3DPixelShader9),
            else => false,
        };
        if (match) {
            _ = self.refs.addRef();
            ppv.* = self;
            return d3d9.D3D_OK;
        }
        ppv.* = null;
        return HResult.E_NOINTERFACE;
    }
    fn addRef(self_raw: *anyopaque) callconv(win_cc) u32 {
        return fromOpaque(self_raw).refs.addRef();
    }
    pub fn release(self_raw: *anyopaque) callconv(win_cc) u32 {
        const self = fromOpaque(self_raw);
        const rem = self.refs.release();
        if (rem == 0) {
            _ = res.Shader.release(self.core_shader);
            if (self.tokens_ptr) |p| std.heap.page_allocator.free(p[0..self.tokens_len]);
            std.heap.page_allocator.destroy(self);
        }
        return rem;
    }
    fn getDevice(self_raw: *anyopaque, out: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (self.parent) |p| {
            _ = p.refs.addRef();
            out.* = p;
            return d3d9.D3D_OK;
        }
        out.* = null;
        return d3d9.D3DERR_INVALIDCALL;
    }
    fn getFunction(self_raw: *anyopaque, out_data: ?*anyopaque, p_size: *u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        const byte_len: u32 = @intCast(self.tokens_len * 4);
        if (out_data == null) {
            p_size.* = byte_len;
            return d3d9.D3D_OK;
        }
        if (p_size.* < byte_len) {
            p_size.* = byte_len;
            return d3d9.D3DERR_MOREDATA;
        }
        if (self.tokens_ptr) |tp| {
            const dst: [*]u8 = @ptrCast(out_data.?);
            @memcpy(dst[0..byte_len], std.mem.sliceAsBytes(tp[0..self.tokens_len]));
        }
        p_size.* = byte_len;
        return d3d9.D3D_OK;
    }
};

const shader9_vtbl = IDirect3DShader9Vtbl{
    .QueryInterface = Shader9.qi,
    .AddRef = Shader9.addRef,
    .Release = Shader9.release,
    .GetDevice = Shader9.getDevice,
    .GetFunction = Shader9.getFunction,
};

pub const SwapChain9 = extern struct {
    lpVtbl: *const IDirect3DSwapChain9Vtbl = &sc9_vtbl,
    refs: abi.ComRefCount = .{},
    parent: ?*Device9 = null,
    pp: d3d9.D3DPRESENT_PARAMETERS = .{},
    backbuffer: *Surface9,
    dxgi_sc: ?*dxgi_swapchain.SwapChain = null,
    present_count: u32 = 0,

    pub fn create(parent: *Device9, pp_in: d3d9.D3DPRESENT_PARAMETERS) ?*SwapChain9 {
        var pp = pp_in;
        if (pp.BackBufferWidth == 0) pp.BackBufferWidth = 640;
        if (pp.BackBufferHeight == 0) pp.BackBufferHeight = 480;
        if (pp.BackBufferFormat == .UNKNOWN) pp.BackBufferFormat = .A8R8G8B8;
        if (pp.BackBufferCount == 0) pp.BackBufferCount = 1;

        const bb = Surface9.create(
            parent,
            pp.BackBufferWidth,
            pp.BackBufferHeight,
            pp.BackBufferFormat,
            d3d9.D3DUSAGE.RENDERTARGET,
            .DEFAULT,
            pp.MultiSampleType,
            pp.MultiSampleQuality,
        ) orelse return null;

        const self = std.heap.page_allocator.create(SwapChain9) catch {
            _ = Surface9.release(bb);
            return null;
        };

        // Wire Bitters DXGI swapchain for real Vulkan WSI presentation when an HWND is provided.
        var dxgi_sc: ?*dxgi_swapchain.SwapChain = null;
        if (!builtin.is_test) {
            const dxgi_fmt = d3d9.toDxgiFormat(pp.BackBufferFormat);
            const desc1 = dxgi.DXGI_SWAP_CHAIN_DESC1{
                .Width = pp.BackBufferWidth,
                .Height = pp.BackBufferHeight,
                .Format = if (dxgi_fmt == .UNKNOWN) .B8G8R8A8_UNORM else dxgi_fmt,
                .BufferCount = @max(pp.BackBufferCount + 1, 2),
                .SwapEffect = .FLIP_DISCARD,
            };
            const fs_desc = dxgi.DXGI_SWAP_CHAIN_FULLSCREEN_DESC{ .Windowed = pp.Windowed };
            if (dxgi_swapchain.SwapChain.create(null, null, null, null, null, pp.hDeviceWindow, desc1, fs_desc, null, null, null, 0)) |sc| {
                const is_rgba = bb.tex.desc.Format == .R8G8B8A8_UNORM;
                sc.attachBackbuffer(@ptrCast(bb.tex), bb.tex.slice().ptr, bb.tex.slice().len, bb.tex.row_pitch, is_rgba);
                dxgi_sc = sc;
            }
        }

        self.* = .{
            .parent = parent,
            .pp = pp,
            .backbuffer = bb,
            .dxgi_sc = dxgi_sc,
        };
        return self;
    }

    fn fromOpaque(p: *anyopaque) *SwapChain9 {
        return @ptrCast(@alignCast(p));
    }
    fn qi(self_raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (riid.eql(abi.IID.IUnknown) or riid.eql(d3d9.IID.IDirect3DSwapChain9)) {
            _ = self.refs.addRef();
            ppv.* = self;
            return d3d9.D3D_OK;
        }
        ppv.* = null;
        return HResult.E_NOINTERFACE;
    }
    fn addRef(self_raw: *anyopaque) callconv(win_cc) u32 {
        return fromOpaque(self_raw).refs.addRef();
    }
    pub fn release(self_raw: *anyopaque) callconv(win_cc) u32 {
        const self = fromOpaque(self_raw);
        const rem = self.refs.release();
        if (rem == 0) {
            if (self.dxgi_sc) |sc| _ = sc.lpVtbl.Release(sc);
            _ = Surface9.release(self.backbuffer);
            std.heap.page_allocator.destroy(self);
        }
        return rem;
    }
    pub fn present(self_raw: *anyopaque, _: ?*const dxgi.RECT, _: ?*const dxgi.RECT, _: ?*anyopaque, _: ?*const anyopaque, _: u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (self.parent) |dev| {
            if (dev.gpuDev()) |gpu| {
                if (self.backbuffer.tex.cpu_stale) {
                    gpu.readbackTextureToCpu(self.backbuffer.tex);
                } else if (gpu.frame_active) {
                    gpu.flushFrame();
                }
            }
        }
        if (self.dxgi_sc) |sc| {
            _ = sc.lpVtbl.Present(sc, 0, 0);
        }
        self.present_count +%= 1;
        return d3d9.D3D_OK;
    }
    fn getFrontBufferData(self_raw: *anyopaque, dst_raw: ?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        const dst_p = dst_raw orelse return d3d9.D3DERR_INVALIDCALL;
        const dst: *Surface9 = @ptrCast(@alignCast(dst_p));
        const n = @min(dst.tex.slice().len, self.backbuffer.tex.slice().len);
        @memcpy(dst.tex.slice()[0..n], self.backbuffer.tex.slice()[0..n]);
        return d3d9.D3D_OK;
    }
    fn getBackBuffer(self_raw: *anyopaque, idx: u32, _: u32, out: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (idx >= @max(self.pp.BackBufferCount, 1)) {
            out.* = null;
            return d3d9.D3DERR_INVALIDCALL;
        }
        _ = self.backbuffer.refs.addRef();
        out.* = self.backbuffer;
        return d3d9.D3D_OK;
    }
    fn getRasterStatus(_: *anyopaque, out: *d3d9.D3DRASTER_STATUS) callconv(win_cc) i32 {
        out.* = .{ .InVBlank = 1, .ScanLine = 0 };
        return d3d9.D3D_OK;
    }
    fn getDisplayMode(self_raw: *anyopaque, out: *d3d9.D3DDISPLAYMODE) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        const host = dxgi_adapter.queryHostDisplayInfo();
        out.* = .{
            .Width = self.pp.BackBufferWidth,
            .Height = self.pp.BackBufferHeight,
            .RefreshRate = if (self.pp.FullScreen_RefreshRateInHz != 0) self.pp.FullScreen_RefreshRateInHz else host.refresh_hz,
            .Format = self.pp.BackBufferFormat,
        };
        return d3d9.D3D_OK;
    }
    fn getDevice(self_raw: *anyopaque, out: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (self.parent) |p| {
            _ = p.refs.addRef();
            out.* = p;
            return d3d9.D3D_OK;
        }
        out.* = null;
        return d3d9.D3DERR_INVALIDCALL;
    }
    fn getPresentParameters(self_raw: *anyopaque, out: *d3d9.D3DPRESENT_PARAMETERS) callconv(win_cc) i32 {
        out.* = fromOpaque(self_raw).pp;
        return d3d9.D3D_OK;
    }
};

const sc9_vtbl = IDirect3DSwapChain9Vtbl{
    .QueryInterface = SwapChain9.qi,
    .AddRef = SwapChain9.addRef,
    .Release = SwapChain9.release,
    .Present = SwapChain9.present,
    .GetFrontBufferData = SwapChain9.getFrontBufferData,
    .GetBackBuffer = SwapChain9.getBackBuffer,
    .GetRasterStatus = SwapChain9.getRasterStatus,
    .GetDisplayMode = SwapChain9.getDisplayMode,
    .GetDevice = SwapChain9.getDevice,
    .GetPresentParameters = SwapChain9.getPresentParameters,
};

pub const StateBlock9 = extern struct {
    lpVtbl: *const IDirect3DStateBlock9Vtbl = &sb9_vtbl,
    refs: abi.ComRefCount = .{},
    parent: ?*Device9 = null,

    pub fn create(parent: ?*Device9) ?*StateBlock9 {
        const self = std.heap.page_allocator.create(StateBlock9) catch return null;
        self.* = .{ .parent = parent };
        return self;
    }
    fn fromOpaque(p: *anyopaque) *StateBlock9 {
        return @ptrCast(@alignCast(p));
    }
    fn qi(self_raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (riid.eql(abi.IID.IUnknown) or riid.eql(d3d9.IID.IDirect3DStateBlock9)) {
            _ = self.refs.addRef();
            ppv.* = self;
            return d3d9.D3D_OK;
        }
        ppv.* = null;
        return HResult.E_NOINTERFACE;
    }
    fn addRef(self_raw: *anyopaque) callconv(win_cc) u32 {
        return fromOpaque(self_raw).refs.addRef();
    }
    fn release(self_raw: *anyopaque) callconv(win_cc) u32 {
        const self = fromOpaque(self_raw);
        const rem = self.refs.release();
        if (rem == 0) std.heap.page_allocator.destroy(self);
        return rem;
    }
    fn getDevice(self_raw: *anyopaque, out: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (self.parent) |p| {
            _ = p.refs.addRef();
            out.* = p;
            return d3d9.D3D_OK;
        }
        out.* = null;
        return d3d9.D3DERR_INVALIDCALL;
    }
    fn capture(_: *anyopaque) callconv(win_cc) i32 {
        return d3d9.D3D_OK;
    }
    fn apply(_: *anyopaque) callconv(win_cc) i32 {
        return d3d9.D3D_OK;
    }
};

const sb9_vtbl = IDirect3DStateBlock9Vtbl{
    .QueryInterface = StateBlock9.qi,
    .AddRef = StateBlock9.addRef,
    .Release = StateBlock9.release,
    .GetDevice = StateBlock9.getDevice,
    .Capture = StateBlock9.capture,
    .Apply = StateBlock9.apply,
};

pub const Query9 = extern struct {
    lpVtbl: *const IDirect3DQuery9Vtbl = &query9_vtbl,
    refs: abi.ComRefCount = .{},
    parent: ?*Device9 = null,
    query_type: u32 = 8, // D3DQUERYTYPE_EVENT

    pub fn create(parent: ?*Device9, qtype: u32) ?*Query9 {
        const self = std.heap.page_allocator.create(Query9) catch return null;
        self.* = .{ .parent = parent, .query_type = qtype };
        return self;
    }
    fn fromOpaque(p: *anyopaque) *Query9 {
        return @ptrCast(@alignCast(p));
    }
    fn qi(self_raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (riid.eql(abi.IID.IUnknown) or riid.eql(d3d9.IID.IDirect3DQuery9)) {
            _ = self.refs.addRef();
            ppv.* = self;
            return d3d9.D3D_OK;
        }
        ppv.* = null;
        return HResult.E_NOINTERFACE;
    }
    fn addRef(self_raw: *anyopaque) callconv(win_cc) u32 {
        return fromOpaque(self_raw).refs.addRef();
    }
    fn release(self_raw: *anyopaque) callconv(win_cc) u32 {
        const self = fromOpaque(self_raw);
        const rem = self.refs.release();
        if (rem == 0) std.heap.page_allocator.destroy(self);
        return rem;
    }
    fn getDevice(self_raw: *anyopaque, out: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (self.parent) |p| {
            _ = p.refs.addRef();
            out.* = p;
            return d3d9.D3D_OK;
        }
        out.* = null;
        return d3d9.D3DERR_INVALIDCALL;
    }
    fn getType(self_raw: *anyopaque) callconv(win_cc) u32 {
        return fromOpaque(self_raw).query_type;
    }
    fn getDataSize(_: *anyopaque) callconv(win_cc) u32 {
        return 4;
    }
    fn issue(_: *anyopaque, _: u32) callconv(win_cc) i32 {
        return d3d9.D3D_OK;
    }
    fn getData(_: *anyopaque, data: ?*anyopaque, size: u32, _: u32) callconv(win_cc) i32 {
        if (data != null and size >= 4) {
            const p: *u32 = @ptrCast(@alignCast(data.?));
            p.* = 1;
        }
        return d3d9.D3D_OK;
    }
};

const query9_vtbl = IDirect3DQuery9Vtbl{
    .QueryInterface = Query9.qi,
    .AddRef = Query9.addRef,
    .Release = Query9.release,
    .GetDevice = Query9.getDevice,
    .GetType = Query9.getType,
    .GetDataSize = Query9.getDataSize,
    .Issue = Query9.issue,
    .GetData = Query9.getData,
};

// ============================================================================
// Device9 (IDirect3DDevice9) backed by Bitters Vulkan 1.3/1.4 Executor
// ============================================================================

const StreamBinding = extern struct {
    vb: ?*VertexBuffer9 = null,
    offset: u32 = 0,
    stride: u32 = 0,
    freq: u32 = 1,
};

fn primCountToVertexCount(prim: d3d9.D3DPRIMITIVETYPE, prim_count: u32) u32 {
    return switch (prim) {
        .POINTLIST => prim_count,
        .LINELIST => prim_count * 2,
        .LINESTRIP => prim_count + 1,
        .TRIANGLELIST => prim_count * 3,
        .TRIANGLESTRIP, .TRIANGLEFAN => prim_count + 2,
        else => prim_count * 3,
    };
}

fn d3d9TopologyToD3D11(prim: d3d9.D3DPRIMITIVETYPE) d3d11_types.D3D_PRIMITIVE_TOPOLOGY {
    return switch (prim) {
        .POINTLIST => .POINTLIST,
        .LINELIST => .LINELIST,
        .LINESTRIP => .LINESTRIP,
        .TRIANGLELIST, .TRIANGLEFAN => .TRIANGLELIST,
        .TRIANGLESTRIP => .TRIANGLESTRIP,
        else => .TRIANGLELIST,
    };
}

fn d3d9BlendToD3D11(b: u32) u32 {
    return switch (b) {
        1 => 1, // ZERO
        2 => 2, // ONE
        3 => 3, // SRCCOLOR
        4 => 4, // INVSRCCOLOR
        5 => 5, // SRCALPHA
        6 => 6, // INVSRCALPHA
        7 => 7, // DESTALPHA
        8 => 8, // INVDESTALPHA
        9 => 9, // DESTCOLOR
        10 => 10, // INVDESTCOLOR
        else => 2,
    };
}

fn d3d9CullToD3D11(c: u32) u32 {
    return switch (c) {
        1 => 1, // NONE
        2 => 2, // CW -> FRONT
        3 => 3, // CCW -> BACK
        else => 1,
    };
}

fn d3d9AddrToD3D11(a: u32) u32 {
    return switch (a) {
        1 => 1, // WRAP
        2 => 2, // MIRROR
        3 => 3, // CLAMP
        4 => 4, // BORDER
        else => 1,
    };
}

pub const Device9 = extern struct {
    lpVtbl: *const IDirect3DDevice9Vtbl = &device9_vtbl,
    refs: abi.ComRefCount = .{},
    parent_d3d: ?*Direct3D9 = null,
    creation_params: d3d9.D3DDEVICE_CREATION_PARAMETERS = .{},
    swapchain: *SwapChain9,
    render_targets: [4]?*Surface9 = @splat(null),
    depth_stencil: ?*Surface9 = null,

    // Pipeline & fixed-function state
    viewport: d3d9.D3DVIEWPORT9 = .{},
    scissor: dxgi.RECT = .{},
    in_scene: bool = false,
    sw_vp: i32 = 0,
    npatch_mode: f32 = 0.0,
    cur_palette: u32 = 0,
    fvf: u32 = d3d9.D3DFVF.XYZ | d3d9.D3DFVF.DIFFUSE,
    vdecl: ?*VertexDeclaration9 = null,
    vs: ?*Shader9 = null,
    ps: ?*Shader9 = null,
    ib: ?*IndexBuffer9 = null,
    streams: [16]StreamBinding = @splat(.{}),
    textures: [8]?*Texture9 = @splat(null),

    render_states: [256]u32 = @splat(0),
    tss: [8][32]u32 = @splat(@splat(0)),
    sampler_states: [8][16]u32 = @splat(@splat(0)),

    world_mat: d3d9.D3DMATRIX = .{},
    view_mat: d3d9.D3DMATRIX = .{},
    proj_mat: d3d9.D3DMATRIX = .{},
    tex_mats: [4]d3d9.D3DMATRIX = @splat(.{}),
    material: d3d9.D3DMATERIAL9 = .{},
    lights: [8]d3d9.D3DLIGHT9 = @splat(.{}),
    light_enabled: [8]i32 = @splat(0),
    clip_planes: [6][4]f32 = @splat(.{ 0, 0, 0, 0 }),
    clip_status: d3d9.D3DCLIPSTATUS9 = .{},
    gamma_ramp: d3d9.D3DGAMMARAMP = .{},

    // Shader constant registers (c0..c255 -> 256 * 4 floats = 4096 bytes)
    vs_const_f: [256 * 4]f32 = @splat(0),
    ps_const_f: [256 * 4]f32 = @splat(0),
    vs_const_i: [16 * 4]i32 = @splat(0),
    ps_const_i: [16 * 4]i32 = @splat(0),
    vs_const_b: [16]i32 = @splat(0),
    ps_const_b: [16]i32 = @splat(0),
    vs_cb0: *res.Buffer,
    ps_cb0: *res.Buffer,
    ff_cb0: *res.Buffer,
    up_vb: *res.Buffer,
    up_ib: *res.Buffer,

    // Cached Bitters pipeline state objects & fixed-function shader cache
    ff_cache_raw: *anyopaque,
    fvf_il_cache: ?*res.StateObject = null,
    fvf_il_cached_key: u32 = 0xFFFF_FFFF,
    rs_state: *res.StateObject,
    ds_state: *res.StateObject,
    blend_state: *res.StateObject,
    sampler_objs: [8]?*res.StateObject = @splat(null),

    // Live Vulkan 1.3/1.4 executor (lazily created at runtime)
    gpu_dev_raw: ?*anyopaque = null,
    gpu_init_attempted: bool = false,

    // Telemetry counters
    draw_calls: u64 = 0,
    clear_calls: u64 = 0,
    present_calls: u64 = 0,

    pub fn create(
        parent: ?*Direct3D9,
        adapter: u32,
        dev_type: d3d9.D3DDEVTYPE,
        focus_hwnd: ?*anyopaque,
        behavior_flags: u32,
        pp: d3d9.D3DPRESENT_PARAMETERS,
    ) ?*Device9 {
        const self = std.heap.page_allocator.create(Device9) catch return null;
        const vs_cb0 = res.Buffer.create(.{ .ByteWidth = 256 * 16, .Usage = .DYNAMIC, .BindFlags = d3d11_types.D3D11_BIND_FLAG.CONSTANT_BUFFER }, null) orelse {
            std.heap.page_allocator.destroy(self);
            return null;
        };
        const ps_cb0 = res.Buffer.create(.{ .ByteWidth = 256 * 16, .Usage = .DYNAMIC, .BindFlags = d3d11_types.D3D11_BIND_FLAG.CONSTANT_BUFFER }, null) orelse {
            _ = res.Buffer.release(vs_cb0);
            std.heap.page_allocator.destroy(self);
            return null;
        };
        const ff_cb0 = res.Buffer.create(.{ .ByteWidth = 16 * 16, .Usage = .DYNAMIC, .BindFlags = d3d11_types.D3D11_BIND_FLAG.CONSTANT_BUFFER }, null) orelse {
            _ = res.Buffer.release(ps_cb0);
            _ = res.Buffer.release(vs_cb0);
            std.heap.page_allocator.destroy(self);
            return null;
        };
        const up_vb = res.Buffer.create(.{ .ByteWidth = 65536, .Usage = .DYNAMIC, .BindFlags = d3d11_types.D3D11_BIND_FLAG.VERTEX_BUFFER }, null) orelse {
            _ = res.Buffer.release(ff_cb0);
            _ = res.Buffer.release(ps_cb0);
            _ = res.Buffer.release(vs_cb0);
            std.heap.page_allocator.destroy(self);
            return null;
        };
        const up_ib = res.Buffer.create(.{ .ByteWidth = 65536, .Usage = .DYNAMIC, .BindFlags = d3d11_types.D3D11_BIND_FLAG.INDEX_BUFFER }, null) orelse {
            _ = res.Buffer.release(up_vb);
            _ = res.Buffer.release(ff_cb0);
            _ = res.Buffer.release(ps_cb0);
            _ = res.Buffer.release(vs_cb0);
            std.heap.page_allocator.destroy(self);
            return null;
        };
        const ff_cache = std.heap.page_allocator.create(fixed_func.FixedFuncCache) catch {
            _ = res.Buffer.release(up_ib);
            _ = res.Buffer.release(up_vb);
            _ = res.Buffer.release(ff_cb0);
            _ = res.Buffer.release(ps_cb0);
            _ = res.Buffer.release(vs_cb0);
            std.heap.page_allocator.destroy(self);
            return null;
        };
        ff_cache.* = .{};

        const rs_st = res.StateObject.create(.rasterizer, 1, 0) orelse return null;
        const ds_st = res.StateObject.create(.depth_stencil, 2, 0) orelse return null;
        const bl_st = res.StateObject.create(.blend, 3, 0) orelse return null;

        self.* = .{
            .parent_d3d = parent,
            .creation_params = .{
                .AdapterOrdinal = adapter,
                .DeviceType = dev_type,
                .hFocusWindow = focus_hwnd,
                .BehaviorFlags = behavior_flags,
            },
            .swapchain = undefined,
            .vs_cb0 = vs_cb0,
            .ps_cb0 = ps_cb0,
            .ff_cb0 = ff_cb0,
            .up_vb = up_vb,
            .up_ib = up_ib,
            .ff_cache_raw = ff_cache,
            .rs_state = rs_st,
            .ds_state = ds_st,
            .blend_state = bl_st,
        };

        const sc = SwapChain9.create(self, pp) orelse {
            self.cleanupAllocated();
            std.heap.page_allocator.destroy(self);
            return null;
        };
        self.swapchain = sc;
        _ = sc.backbuffer.refs.addRef();
        self.render_targets[0] = sc.backbuffer;

        if (pp.EnableAutoDepthStencil != 0) {
            const ds_fmt: d3d9.D3DFORMAT = if (pp.AutoDepthStencilFormat == .UNKNOWN) .D24S8 else pp.AutoDepthStencilFormat;
            self.depth_stencil = Surface9.create(
                self,
                sc.pp.BackBufferWidth,
                sc.pp.BackBufferHeight,
                ds_fmt,
                d3d9.D3DUSAGE.DEPTHSTENCIL,
                .DEFAULT,
                pp.MultiSampleType,
                pp.MultiSampleQuality,
            );
        }

        if (parent) |p| _ = p.refs.addRef();
        self.initDefaultStates();
        return self;
    }

    fn initDefaultStates(self: *Device9) void {
        self.viewport = .{
            .X = 0,
            .Y = 0,
            .Width = self.swapchain.pp.BackBufferWidth,
            .Height = self.swapchain.pp.BackBufferHeight,
            .MinZ = 0.0,
            .MaxZ = 1.0,
        };
        self.scissor = .{
            .left = 0,
            .top = 0,
            .right = @intCast(self.swapchain.pp.BackBufferWidth),
            .bottom = @intCast(self.swapchain.pp.BackBufferHeight),
        };
        self.render_states[@intFromEnum(d3d9.D3DRENDERSTATETYPE.ZENABLE)] = if (self.depth_stencil != null) 1 else 0;
        self.render_states[@intFromEnum(d3d9.D3DRENDERSTATETYPE.FILLMODE)] = 3; // SOLID
        self.render_states[@intFromEnum(d3d9.D3DRENDERSTATETYPE.ZWRITEENABLE)] = 1;
        self.render_states[@intFromEnum(d3d9.D3DRENDERSTATETYPE.SRCBLEND)] = 2; // ONE
        self.render_states[@intFromEnum(d3d9.D3DRENDERSTATETYPE.DESTBLEND)] = 1; // ZERO
        self.render_states[@intFromEnum(d3d9.D3DRENDERSTATETYPE.CULLMODE)] = 3; // CCW
        self.render_states[@intFromEnum(d3d9.D3DRENDERSTATETYPE.ZFUNC)] = 4; // LESSEQUAL
        self.render_states[@intFromEnum(d3d9.D3DRENDERSTATETYPE.ALPHABLENDENABLE)] = 0;
        self.render_states[@intFromEnum(d3d9.D3DRENDERSTATETYPE.COLORWRITEENABLE)] = 0x0F;
        self.render_states[@intFromEnum(d3d9.D3DRENDERSTATETYPE.SCISSORTESTENABLE)] = 0;

        for (0..8) |s| {
            self.sampler_states[s][@intFromEnum(d3d9.D3DSAMPLERSTATETYPE.ADDRESSU)] = 1; // WRAP
            self.sampler_states[s][@intFromEnum(d3d9.D3DSAMPLERSTATETYPE.ADDRESSV)] = 1;
            self.sampler_states[s][@intFromEnum(d3d9.D3DSAMPLERSTATETYPE.ADDRESSW)] = 1;
            self.sampler_states[s][@intFromEnum(d3d9.D3DSAMPLERSTATETYPE.MAGFILTER)] = 2; // LINEAR
            self.sampler_states[s][@intFromEnum(d3d9.D3DSAMPLERSTATETYPE.MINFILTER)] = 2;
            self.sampler_states[s][@intFromEnum(d3d9.D3DSAMPLERSTATETYPE.MIPFILTER)] = 2;
        }
        self.syncPipelineStates();
    }

    fn syncPipelineStates(self: *Device9) void {
        self.rs_state.rasterizer_desc = .{
            .FillMode = self.render_states[@intFromEnum(d3d9.D3DRENDERSTATETYPE.FILLMODE)],
            .CullMode = d3d9CullToD3D11(self.render_states[@intFromEnum(d3d9.D3DRENDERSTATETYPE.CULLMODE)]),
            .FrontCounterClockwise = 0,
            .ScissorEnable = @intCast(self.render_states[@intFromEnum(d3d9.D3DRENDERSTATETYPE.SCISSORTESTENABLE)]),
        };
        self.rs_state.state_hash = simd_hash.hashStateStruct(d3d11_types.D3D11_RASTERIZER_DESC, &self.rs_state.rasterizer_desc);

        self.ds_state.depth_stencil_desc = .{
            .DepthEnable = if (self.render_states[@intFromEnum(d3d9.D3DRENDERSTATETYPE.ZENABLE)] != 0) 1 else 0,
            .DepthWriteMask = if (self.render_states[@intFromEnum(d3d9.D3DRENDERSTATETYPE.ZWRITEENABLE)] != 0) 1 else 0,
            .DepthFunc = self.render_states[@intFromEnum(d3d9.D3DRENDERSTATETYPE.ZFUNC)],
        };
        self.ds_state.state_hash = simd_hash.hashStateStruct(d3d11_types.D3D11_DEPTH_STENCIL_DESC, &self.ds_state.depth_stencil_desc);

        const sep = self.render_states[@intFromEnum(d3d9.D3DRENDERSTATETYPE.SEPARATEALPHABLENDENABLE)] != 0;
        const src_b = d3d9BlendToD3D11(self.render_states[@intFromEnum(d3d9.D3DRENDERSTATETYPE.SRCBLEND)]);
        const dst_b = d3d9BlendToD3D11(self.render_states[@intFromEnum(d3d9.D3DRENDERSTATETYPE.DESTBLEND)]);
        self.blend_state.blend_desc.RenderTarget[0] = .{
            .BlendEnable = if (self.render_states[@intFromEnum(d3d9.D3DRENDERSTATETYPE.ALPHABLENDENABLE)] != 0) 1 else 0,
            .SrcBlend = src_b,
            .DestBlend = dst_b,
            .SrcBlendAlpha = if (sep) d3d9BlendToD3D11(self.render_states[@intFromEnum(d3d9.D3DRENDERSTATETYPE.SRCBLENDALPHA)]) else src_b,
            .DestBlendAlpha = if (sep) d3d9BlendToD3D11(self.render_states[@intFromEnum(d3d9.D3DRENDERSTATETYPE.DESTBLENDALPHA)]) else dst_b,
            .RenderTargetWriteMask = @truncate(self.render_states[@intFromEnum(d3d9.D3DRENDERSTATETYPE.COLORWRITEENABLE)] & 0x0F),
        };
        self.blend_state.state_hash = simd_hash.hashStateStruct(d3d11_types.D3D11_BLEND_DESC, &self.blend_state.blend_desc);
    }

    fn ensureSamplerObj(self: *Device9, stage: usize) ?*res.StateObject {
        if (stage >= 8) return null;
        const addr_u = d3d9AddrToD3D11(self.sampler_states[stage][@intFromEnum(d3d9.D3DSAMPLERSTATETYPE.ADDRESSU)]);
        const addr_v = d3d9AddrToD3D11(self.sampler_states[stage][@intFromEnum(d3d9.D3DSAMPLERSTATETYPE.ADDRESSV)]);
        const addr_w = d3d9AddrToD3D11(self.sampler_states[stage][@intFromEnum(d3d9.D3DSAMPLERSTATETYPE.ADDRESSW)]);
        const min_lin: u32 = if (self.sampler_states[stage][@intFromEnum(d3d9.D3DSAMPLERSTATETYPE.MINFILTER)] >= 2) 0x10 else 0;
        const mag_lin: u32 = if (self.sampler_states[stage][@intFromEnum(d3d9.D3DSAMPLERSTATETYPE.MAGFILTER)] >= 2) 0x04 else 0;
        const mip_lin: u32 = if (self.sampler_states[stage][@intFromEnum(d3d9.D3DSAMPLERSTATETYPE.MIPFILTER)] >= 2) 0x01 else 0;
        const desc = d3d11_types.D3D11_SAMPLER_DESC{
            .Filter = min_lin | mag_lin | mip_lin,
            .AddressU = addr_u,
            .AddressV = addr_v,
            .AddressW = addr_w,
        };
        const h = simd_hash.hashStateStruct(d3d11_types.D3D11_SAMPLER_DESC, &desc);
        if (self.sampler_objs[stage]) |existing| {
            if (existing.state_hash == h) return existing;
            _ = res.StateObject.release(existing);
            self.sampler_objs[stage] = null;
        }
        const so = res.StateObject.create(.sampler, h, 0) orelse return null;
        so.sampler_desc = desc;
        self.sampler_objs[stage] = so;
        return so;
    }

    pub fn ffCache(self: *Device9) *fixed_func.FixedFuncCache {
        return @ptrCast(@alignCast(self.ff_cache_raw));
    }

    pub fn gpuDev(self: *Device9) ?*executor.GpuDevice {
        const p = self.gpu_dev_raw orelse return null;
        return @ptrCast(@alignCast(p));
    }

    fn ensureGpuDevice(self: *Device9) ?*executor.GpuDevice {
        if (builtin.is_test) return null;
        if (self.gpuDev()) |g| return g;
        if (self.gpu_init_attempted) return null;
        self.gpu_init_attempted = true;
        if (executor.GpuDevice.create()) |g| {
            self.gpu_dev_raw = g;
            return g;
        }
        return null;
    }

    fn cleanupAllocated(self: *Device9) void {
        if (self.gpuDev()) |g| g.destroy();
        if (self.fvf_il_cache) |il| _ = res.StateObject.release(il);
        for (&self.sampler_objs) |*so| {
            if (so.*) |s| _ = res.StateObject.release(s);
            so.* = null;
        }
        const fc = self.ffCache();
        fc.deinit();
        std.heap.page_allocator.destroy(fc);
        _ = res.StateObject.release(self.rs_state);
        _ = res.StateObject.release(self.ds_state);
        _ = res.StateObject.release(self.blend_state);
        _ = res.Buffer.release(self.vs_cb0);
        _ = res.Buffer.release(self.ps_cb0);
        _ = res.Buffer.release(self.ff_cb0);
        _ = res.Buffer.release(self.up_vb);
        _ = res.Buffer.release(self.up_ib);
    }

    fn fromOpaque(p: *anyopaque) *Device9 {
        return @ptrCast(@alignCast(p));
    }

    fn qi(self_raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (riid.eql(abi.IID.IUnknown) or riid.eql(d3d9.IID.IDirect3DDevice9) or riid.eql(d3d9.IID.IDirect3DDevice9Ex)) {
            _ = self.refs.addRef();
            ppv.* = self;
            return d3d9.D3D_OK;
        }
        ppv.* = null;
        return HResult.E_NOINTERFACE;
    }
    fn addRef(self_raw: *anyopaque) callconv(win_cc) u32 {
        return fromOpaque(self_raw).refs.addRef();
    }
    pub fn release(self_raw: *anyopaque) callconv(win_cc) u32 {
        const self = fromOpaque(self_raw);
        const rem = self.refs.release();
        if (rem == 0) {
            for (&self.render_targets) |*rt| {
                if (rt.*) |s| _ = Surface9.release(s);
                rt.* = null;
            }
            if (self.depth_stencil) |ds| _ = Surface9.release(ds);
            if (self.vdecl) |vd| _ = VertexDeclaration9.release(vd);
            if (self.vs) |s| _ = Shader9.release(s);
            if (self.ps) |s| _ = Shader9.release(s);
            if (self.ib) |ib| _ = IndexBuffer9.release(ib);
            for (&self.streams) |*st| {
                if (st.vb) |vb| _ = VertexBuffer9.release(vb);
                st.vb = null;
            }
            for (&self.textures) |*t| {
                if (t.*) |tx| _ = Texture9.release(tx);
                t.* = null;
            }
            _ = SwapChain9.release(self.swapchain);
            if (self.parent_d3d) |p| _ = Direct3D9.release(p);
            self.cleanupAllocated();
            std.heap.page_allocator.destroy(self);
        }
        return rem;
    }

    fn testCooperativeLevel(_: *anyopaque) callconv(win_cc) i32 {
        return d3d9.D3D_OK;
    }
    fn getAvailableTextureMem(_: *anyopaque) callconv(win_cc) u32 {
        return 2 * 1024 * 1024 * 1024;
    }
    fn evictManagedResources(_: *anyopaque) callconv(win_cc) i32 {
        return d3d9.D3D_OK;
    }
    fn getDirect3D(self_raw: *anyopaque, out: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (self.parent_d3d) |p| {
            _ = p.refs.addRef();
            out.* = p;
            return d3d9.D3D_OK;
        }
        out.* = null;
        return d3d9.D3DERR_INVALIDCALL;
    }
    fn getDeviceCaps(self_raw: *anyopaque, caps: *d3d9.D3DCAPS9) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        caps.* = .{
            .DeviceType = self.creation_params.DeviceType,
            .AdapterOrdinal = self.creation_params.AdapterOrdinal,
        };
        return d3d9.D3D_OK;
    }
    fn getDisplayMode(self_raw: *anyopaque, _: u32, mode: *d3d9.D3DDISPLAYMODE) callconv(win_cc) i32 {
        return SwapChain9.getDisplayMode(fromOpaque(self_raw).swapchain, mode);
    }
    fn getCreationParameters(self_raw: *anyopaque, out: *d3d9.D3DDEVICE_CREATION_PARAMETERS) callconv(win_cc) i32 {
        out.* = fromOpaque(self_raw).creation_params;
        return d3d9.D3D_OK;
    }
    fn setCursorProperties(_: *anyopaque, _: u32, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
        return d3d9.D3D_OK;
    }
    fn setCursorPosition(_: *anyopaque, _: i32, _: i32, _: u32) callconv(win_cc) void {}
    fn showCursor(_: *anyopaque, show: i32) callconv(win_cc) i32 {
        return show;
    }
    fn createAdditionalSwapChain(self_raw: *anyopaque, pp: *d3d9.D3DPRESENT_PARAMETERS, out: *?*anyopaque) callconv(win_cc) i32 {
        const sc = SwapChain9.create(fromOpaque(self_raw), pp.*) orelse {
            out.* = null;
            return HResult.E_OUTOFMEMORY;
        };
        out.* = sc;
        return d3d9.D3D_OK;
    }
    fn getSwapChain(self_raw: *anyopaque, idx: u32, out: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (idx != 0) {
            out.* = null;
            return d3d9.D3DERR_INVALIDCALL;
        }
        _ = self.swapchain.refs.addRef();
        out.* = self.swapchain;
        return d3d9.D3D_OK;
    }
    fn getNumberOfSwapChains(_: *anyopaque) callconv(win_cc) u32 {
        return 1;
    }
    fn reset(self_raw: *anyopaque, pp: *d3d9.D3DPRESENT_PARAMETERS) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (self.gpuDev()) |gpu| {
            if (gpu.frame_active) gpu.flushFrame();
        }
        const new_sc = SwapChain9.create(self, pp.*) orelse return HResult.E_OUTOFMEMORY;
        if (self.render_targets[0]) |old_rt| _ = Surface9.release(old_rt);
        _ = SwapChain9.release(self.swapchain);
        self.swapchain = new_sc;
        _ = new_sc.backbuffer.refs.addRef();
        self.render_targets[0] = new_sc.backbuffer;

        if (self.depth_stencil) |old_ds| _ = Surface9.release(old_ds);
        self.depth_stencil = null;
        if (pp.EnableAutoDepthStencil != 0) {
            const ds_fmt: d3d9.D3DFORMAT = if (pp.AutoDepthStencilFormat == .UNKNOWN) .D24S8 else pp.AutoDepthStencilFormat;
            self.depth_stencil = Surface9.create(
                self,
                new_sc.pp.BackBufferWidth,
                new_sc.pp.BackBufferHeight,
                ds_fmt,
                d3d9.D3DUSAGE.DEPTHSTENCIL,
                .DEFAULT,
                pp.MultiSampleType,
                pp.MultiSampleQuality,
            );
        }
        self.initDefaultStates();
        return d3d9.D3D_OK;
    }
    fn present(self_raw: *anyopaque, src_r: ?*const dxgi.RECT, dst_r: ?*const dxgi.RECT, dst_wnd: ?*anyopaque, dirty: ?*const anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        self.present_calls += 1;
        return SwapChain9.present(self.swapchain, src_r, dst_r, dst_wnd, dirty, 0);
    }
    fn getBackBuffer(self_raw: *anyopaque, sc_idx: u32, bb_idx: u32, bb_type: u32, out: *?*anyopaque) callconv(win_cc) i32 {
        if (sc_idx != 0) {
            out.* = null;
            return d3d9.D3DERR_INVALIDCALL;
        }
        return SwapChain9.getBackBuffer(fromOpaque(self_raw).swapchain, bb_idx, bb_type, out);
    }
    fn getRasterStatus(self_raw: *anyopaque, _: u32, out: *d3d9.D3DRASTER_STATUS) callconv(win_cc) i32 {
        return SwapChain9.getRasterStatus(fromOpaque(self_raw).swapchain, out);
    }
    fn setDialogBoxMode(_: *anyopaque, _: i32) callconv(win_cc) i32 {
        return d3d9.D3D_OK;
    }
    fn setGammaRamp(self_raw: *anyopaque, _: u32, _: u32, ramp: *const d3d9.D3DGAMMARAMP) callconv(win_cc) void {
        fromOpaque(self_raw).gamma_ramp = ramp.*;
    }
    fn getGammaRamp(self_raw: *anyopaque, _: u32, ramp: *d3d9.D3DGAMMARAMP) callconv(win_cc) void {
        ramp.* = fromOpaque(self_raw).gamma_ramp;
    }
    fn createTexture(self_raw: *anyopaque, w: u32, h: u32, levels: u32, usage: u32, fmt: d3d9.D3DFORMAT, pool: d3d9.D3DPOOL, out: *?*anyopaque, _: ?*?*anyopaque) callconv(win_cc) i32 {
        const tex = Texture9.create(fromOpaque(self_raw), w, h, levels, usage, fmt, pool) orelse {
            out.* = null;
            return HResult.E_OUTOFMEMORY;
        };
        out.* = tex;
        return d3d9.D3D_OK;
    }
    fn createVolumeTexture(_: *anyopaque, _: u32, _: u32, _: u32, _: u32, _: u32, _: d3d9.D3DFORMAT, _: d3d9.D3DPOOL, out: *?*anyopaque, _: ?*?*anyopaque) callconv(win_cc) i32 {
        out.* = null;
        return HResult.E_NOTIMPL;
    }
    fn createCubeTexture(self_raw: *anyopaque, edge: u32, levels: u32, usage: u32, fmt: d3d9.D3DFORMAT, pool: d3d9.D3DPOOL, out: *?*anyopaque, _: ?*?*anyopaque) callconv(win_cc) i32 {
        return createTexture(self_raw, edge, edge, levels, usage, fmt, pool, out, null);
    }
    fn createVertexBuffer(self_raw: *anyopaque, len: u32, usage: u32, fvf: u32, pool: d3d9.D3DPOOL, out: *?*anyopaque, _: ?*?*anyopaque) callconv(win_cc) i32 {
        const vb = VertexBuffer9.create(fromOpaque(self_raw), len, usage, fvf, pool) orelse {
            out.* = null;
            return HResult.E_OUTOFMEMORY;
        };
        out.* = vb;
        return d3d9.D3D_OK;
    }
    fn createIndexBuffer(self_raw: *anyopaque, len: u32, usage: u32, fmt: d3d9.D3DFORMAT, pool: d3d9.D3DPOOL, out: *?*anyopaque, _: ?*?*anyopaque) callconv(win_cc) i32 {
        const ib = IndexBuffer9.create(fromOpaque(self_raw), len, usage, fmt, pool) orelse {
            out.* = null;
            return HResult.E_OUTOFMEMORY;
        };
        out.* = ib;
        return d3d9.D3D_OK;
    }
    fn createRenderTarget(self_raw: *anyopaque, w: u32, h: u32, fmt: d3d9.D3DFORMAT, ms: d3d9.D3DMULTISAMPLE_TYPE, msq: u32, _: i32, out: *?*anyopaque, _: ?*?*anyopaque) callconv(win_cc) i32 {
        const s = Surface9.create(fromOpaque(self_raw), w, h, fmt, d3d9.D3DUSAGE.RENDERTARGET, .DEFAULT, ms, msq) orelse {
            out.* = null;
            return HResult.E_OUTOFMEMORY;
        };
        out.* = s;
        return d3d9.D3D_OK;
    }
    fn createDepthStencilSurface(self_raw: *anyopaque, w: u32, h: u32, fmt: d3d9.D3DFORMAT, ms: d3d9.D3DMULTISAMPLE_TYPE, msq: u32, _: i32, out: *?*anyopaque, _: ?*?*anyopaque) callconv(win_cc) i32 {
        const s = Surface9.create(fromOpaque(self_raw), w, h, fmt, d3d9.D3DUSAGE.DEPTHSTENCIL, .DEFAULT, ms, msq) orelse {
            out.* = null;
            return HResult.E_OUTOFMEMORY;
        };
        out.* = s;
        return d3d9.D3D_OK;
    }
    fn copySurfacePixels(src: *Surface9, dst: *Surface9) void {
        const n = @min(src.tex.slice().len, dst.tex.slice().len);
        if (n > 0) @memcpy(dst.tex.slice()[0..n], src.tex.slice()[0..n]);
        dst.tex.gpu_dirty = true;
        dst.tex.has_contents = true;
        dst.tex.cpu_stale = false;
    }
    fn updateSurface(_: *anyopaque, src_raw: ?*anyopaque, _: ?*const dxgi.RECT, dst_raw: ?*anyopaque, _: ?*const anyopaque) callconv(win_cc) i32 {
        const sp = src_raw orelse return d3d9.D3DERR_INVALIDCALL;
        const dp = dst_raw orelse return d3d9.D3DERR_INVALIDCALL;
        copySurfacePixels(@ptrCast(@alignCast(sp)), @ptrCast(@alignCast(dp)));
        return d3d9.D3D_OK;
    }
    fn updateTexture(_: *anyopaque, src_raw: ?*anyopaque, dst_raw: ?*anyopaque) callconv(win_cc) i32 {
        const sp = src_raw orelse return d3d9.D3DERR_INVALIDCALL;
        const dp = dst_raw orelse return d3d9.D3DERR_INVALIDCALL;
        const st: *Texture9 = @ptrCast(@alignCast(sp));
        const dt: *Texture9 = @ptrCast(@alignCast(dp));
        copySurfacePixels(st.surface0, dt.surface0);
        return d3d9.D3D_OK;
    }
    fn getRenderTargetData(self_raw: *anyopaque, rt_raw: ?*anyopaque, dst_raw: ?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        const rp = rt_raw orelse return d3d9.D3DERR_INVALIDCALL;
        const dp = dst_raw orelse return d3d9.D3DERR_INVALIDCALL;
        const rt: *Surface9 = @ptrCast(@alignCast(rp));
        const dst: *Surface9 = @ptrCast(@alignCast(dp));
        if (rt.tex.cpu_stale) {
            if (self.gpuDev()) |gpu| gpu.readbackTextureToCpu(rt.tex);
        }
        copySurfacePixels(rt, dst);
        return d3d9.D3D_OK;
    }
    fn getFrontBufferData(self_raw: *anyopaque, _: u32, dst_raw: ?*anyopaque) callconv(win_cc) i32 {
        return SwapChain9.getFrontBufferData(fromOpaque(self_raw).swapchain, dst_raw);
    }
    fn stretchRect(self_raw: *anyopaque, src_raw: ?*anyopaque, _: ?*const dxgi.RECT, dst_raw: ?*anyopaque, _: ?*const dxgi.RECT, _: u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        const sp = src_raw orelse return d3d9.D3DERR_INVALIDCALL;
        const dp = dst_raw orelse return d3d9.D3DERR_INVALIDCALL;
        const src: *Surface9 = @ptrCast(@alignCast(sp));
        const dst: *Surface9 = @ptrCast(@alignCast(dp));
        if (src.tex.cpu_stale) {
            if (self.gpuDev()) |gpu| gpu.readbackTextureToCpu(src.tex);
        }
        copySurfacePixels(src, dst);
        return d3d9.D3D_OK;
    }
    fn colorFill(_: *anyopaque, surf_raw: ?*anyopaque, _: ?*const dxgi.RECT, color: u32) callconv(win_cc) i32 {
        const sp = surf_raw orelse return d3d9.D3DERR_INVALIDCALL;
        const surf: *Surface9 = @ptrCast(@alignCast(sp));
        fillTextureArgb(surf.tex, color);
        return d3d9.D3D_OK;
    }
    fn createOffscreenPlainSurface(self_raw: *anyopaque, w: u32, h: u32, fmt: d3d9.D3DFORMAT, pool: d3d9.D3DPOOL, out: *?*anyopaque, _: ?*?*anyopaque) callconv(win_cc) i32 {
        const s = Surface9.create(fromOpaque(self_raw), w, h, fmt, 0, pool, .NONE, 0) orelse {
            out.* = null;
            return HResult.E_OUTOFMEMORY;
        };
        out.* = s;
        return d3d9.D3D_OK;
    }
    fn setRenderTarget(self_raw: *anyopaque, idx: u32, rt_raw: ?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (idx >= 4) return d3d9.D3DERR_INVALIDCALL;
        if (self.render_targets[idx]) |old| _ = Surface9.release(old);
        if (rt_raw) |p| {
            const s: *Surface9 = @ptrCast(@alignCast(p));
            _ = s.refs.addRef();
            self.render_targets[idx] = s;
            if (idx == 0) {
                self.viewport = .{ .X = 0, .Y = 0, .Width = s.desc.Width, .Height = s.desc.Height, .MinZ = 0, .MaxZ = 1 };
            }
        } else {
            self.render_targets[idx] = null;
        }
        return d3d9.D3D_OK;
    }
    fn getRenderTarget(self_raw: *anyopaque, idx: u32, out: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (idx >= 4) {
            out.* = null;
            return d3d9.D3DERR_INVALIDCALL;
        }
        if (self.render_targets[idx]) |rt| {
            _ = rt.refs.addRef();
            out.* = rt;
            return d3d9.D3D_OK;
        }
        out.* = null;
        return d3d9.D3DERR_NOTFOUND;
    }
    fn setDepthStencilSurface(self_raw: *anyopaque, ds_raw: ?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (self.depth_stencil) |old| _ = Surface9.release(old);
        if (ds_raw) |p| {
            const s: *Surface9 = @ptrCast(@alignCast(p));
            _ = s.refs.addRef();
            self.depth_stencil = s;
        } else {
            self.depth_stencil = null;
        }
        return d3d9.D3D_OK;
    }
    fn getDepthStencilSurface(self_raw: *anyopaque, out: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (self.depth_stencil) |ds| {
            _ = ds.refs.addRef();
            out.* = ds;
            return d3d9.D3D_OK;
        }
        out.* = null;
        return d3d9.D3DERR_NOTFOUND;
    }
    fn beginScene(self_raw: *anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (self.in_scene) return d3d9.D3DERR_INVALIDCALL;
        self.in_scene = true;
        return d3d9.D3D_OK;
    }
    fn endScene(self_raw: *anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (!self.in_scene) return d3d9.D3DERR_INVALIDCALL;
        self.in_scene = false;
        return d3d9.D3D_OK;
    }
    fn fillTextureArgb(tex: *res.Texture2D, color: u32) void {
        const c = d3d9.argbToFloat4(color);
        tex.pending_clear = true;
        tex.clear_color = c;
        tex.has_contents = true;
        tex.cpu_stale = false;
        const a: u8 = @truncate((color >> 24) & 0xFF);
        const r: u8 = @truncate((color >> 16) & 0xFF);
        const g: u8 = @truncate((color >> 8) & 0xFF);
        const b: u8 = @truncate(color & 0xFF);
        const px: [4]u8 = if (tex.desc.Format == .R8G8B8A8_UNORM) .{ r, g, b, a } else .{ b, g, r, a };
        const buf = tex.slice();
        var i: usize = 0;
        while (i + 4 <= buf.len) : (i += 4) {
            buf[i..][0..4].* = px;
        }
    }
    fn clear(self_raw: *anyopaque, _: u32, _: ?[*]const d3d9.D3DRECT, flags: u32, color: u32, z: f32, _: u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        self.clear_calls += 1;
        if ((flags & d3d9.D3DCLEAR.TARGET) != 0) {
            if (self.render_targets[0]) |rt| {
                fillTextureArgb(rt.tex, color);
            }
        }
        if ((flags & (d3d9.D3DCLEAR.ZBUFFER | d3d9.D3DCLEAR.STENCIL)) != 0) {
            if (self.depth_stencil) |ds| {
                ds.tex.pending_clear = true;
                ds.tex.clear_depth = z;
                ds.tex.has_contents = true;
            }
        }
        return d3d9.D3D_OK;
    }
    fn setTransform(self_raw: *anyopaque, state: d3d9.D3DTRANSFORMSTATETYPE, mat: *const d3d9.D3DMATRIX) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        switch (state) {
            .WORLD => self.world_mat = mat.*,
            .VIEW => self.view_mat = mat.*,
            .PROJECTION => self.proj_mat = mat.*,
            .TEXTURE0 => self.tex_mats[0] = mat.*,
            .TEXTURE1 => self.tex_mats[1] = mat.*,
            .TEXTURE2 => self.tex_mats[2] = mat.*,
            .TEXTURE3 => self.tex_mats[3] = mat.*,
            else => {},
        }
        return d3d9.D3D_OK;
    }
    fn getTransform(self_raw: *anyopaque, state: d3d9.D3DTRANSFORMSTATETYPE, mat: *d3d9.D3DMATRIX) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        mat.* = switch (state) {
            .WORLD => self.world_mat,
            .VIEW => self.view_mat,
            .PROJECTION => self.proj_mat,
            .TEXTURE0 => self.tex_mats[0],
            .TEXTURE1 => self.tex_mats[1],
            .TEXTURE2 => self.tex_mats[2],
            .TEXTURE3 => self.tex_mats[3],
            else => d3d9.D3DMATRIX.identity(),
        };
        return d3d9.D3D_OK;
    }
    fn multiplyTransform(self_raw: *anyopaque, state: d3d9.D3DTRANSFORMSTATETYPE, mat: *const d3d9.D3DMATRIX) callconv(win_cc) i32 {
        var cur = d3d9.D3DMATRIX.identity();
        _ = getTransform(self_raw, state, &cur);
        const prod = mat.mul(cur);
        return setTransform(self_raw, state, &prod);
    }
    fn setViewport(self_raw: *anyopaque, vp: *const d3d9.D3DVIEWPORT9) callconv(win_cc) i32 {
        fromOpaque(self_raw).viewport = vp.*;
        return d3d9.D3D_OK;
    }
    fn getViewport(self_raw: *anyopaque, vp: *d3d9.D3DVIEWPORT9) callconv(win_cc) i32 {
        vp.* = fromOpaque(self_raw).viewport;
        return d3d9.D3D_OK;
    }
    fn setMaterial(self_raw: *anyopaque, m: *const d3d9.D3DMATERIAL9) callconv(win_cc) i32 {
        fromOpaque(self_raw).material = m.*;
        return d3d9.D3D_OK;
    }
    fn getMaterial(self_raw: *anyopaque, m: *d3d9.D3DMATERIAL9) callconv(win_cc) i32 {
        m.* = fromOpaque(self_raw).material;
        return d3d9.D3D_OK;
    }
    fn setLight(self_raw: *anyopaque, idx: u32, l: *const d3d9.D3DLIGHT9) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (idx < self.lights.len) self.lights[idx] = l.*;
        return d3d9.D3D_OK;
    }
    fn getLight(self_raw: *anyopaque, idx: u32, l: *d3d9.D3DLIGHT9) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (idx >= self.lights.len) return d3d9.D3DERR_INVALIDCALL;
        l.* = self.lights[idx];
        return d3d9.D3D_OK;
    }
    fn lightEnable(self_raw: *anyopaque, idx: u32, enable: i32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (idx < self.light_enabled.len) self.light_enabled[idx] = if (enable != 0) 1 else 0;
        return d3d9.D3D_OK;
    }
    fn getLightEnable(self_raw: *anyopaque, idx: u32, out: *i32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (idx >= self.light_enabled.len) return d3d9.D3DERR_INVALIDCALL;
        out.* = self.light_enabled[idx];
        return d3d9.D3D_OK;
    }
    fn setClipPlane(self_raw: *anyopaque, idx: u32, plane: *const [4]f32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (idx < self.clip_planes.len) self.clip_planes[idx] = plane.*;
        return d3d9.D3D_OK;
    }
    fn getClipPlane(self_raw: *anyopaque, idx: u32, plane: *[4]f32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (idx >= self.clip_planes.len) return d3d9.D3DERR_INVALIDCALL;
        plane.* = self.clip_planes[idx];
        return d3d9.D3D_OK;
    }
    fn setRenderState(self_raw: *anyopaque, state: d3d9.D3DRENDERSTATETYPE, val: u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        const idx = @intFromEnum(state);
        if (idx < self.render_states.len) {
            self.render_states[idx] = val;
            self.syncPipelineStates();
        }
        return d3d9.D3D_OK;
    }
    fn getRenderState(self_raw: *anyopaque, state: d3d9.D3DRENDERSTATETYPE, out: *u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        const idx = @intFromEnum(state);
        out.* = if (idx < self.render_states.len) self.render_states[idx] else 0;
        return d3d9.D3D_OK;
    }
    fn createStateBlock(self_raw: *anyopaque, _: u32, out: *?*anyopaque) callconv(win_cc) i32 {
        out.* = StateBlock9.create(fromOpaque(self_raw)) orelse return HResult.E_OUTOFMEMORY;
        return d3d9.D3D_OK;
    }
    fn beginStateBlock(_: *anyopaque) callconv(win_cc) i32 {
        return d3d9.D3D_OK;
    }
    fn endStateBlock(self_raw: *anyopaque, out: *?*anyopaque) callconv(win_cc) i32 {
        out.* = StateBlock9.create(fromOpaque(self_raw)) orelse return HResult.E_OUTOFMEMORY;
        return d3d9.D3D_OK;
    }
    fn setClipStatus(self_raw: *anyopaque, cs: *const d3d9.D3DCLIPSTATUS9) callconv(win_cc) i32 {
        fromOpaque(self_raw).clip_status = cs.*;
        return d3d9.D3D_OK;
    }
    fn getClipStatus(self_raw: *anyopaque, cs: *d3d9.D3DCLIPSTATUS9) callconv(win_cc) i32 {
        cs.* = fromOpaque(self_raw).clip_status;
        return d3d9.D3D_OK;
    }
    fn getTexture(self_raw: *anyopaque, stage: u32, out: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (stage >= self.textures.len) {
            out.* = null;
            return d3d9.D3DERR_INVALIDCALL;
        }
        if (self.textures[stage]) |t| {
            _ = t.refs.addRef();
            out.* = t;
        } else {
            out.* = null;
        }
        return d3d9.D3D_OK;
    }
    fn setTexture(self_raw: *anyopaque, stage: u32, tex_raw: ?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (stage >= self.textures.len) return d3d9.D3D_OK;
        if (self.textures[stage]) |old| _ = Texture9.release(old);
        if (tex_raw) |p| {
            const t: *Texture9 = @ptrCast(@alignCast(p));
            _ = t.refs.addRef();
            self.textures[stage] = t;
        } else {
            self.textures[stage] = null;
        }
        return d3d9.D3D_OK;
    }
    fn getTextureStageState(self_raw: *anyopaque, stage: u32, ttype: d3d9.D3DTEXTURESTAGESTATETYPE, out: *u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        const ti = @intFromEnum(ttype);
        out.* = if (stage < 8 and ti < 32) self.tss[stage][ti] else 0;
        return d3d9.D3D_OK;
    }
    fn setTextureStageState(self_raw: *anyopaque, stage: u32, ttype: d3d9.D3DTEXTURESTAGESTATETYPE, val: u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        const ti = @intFromEnum(ttype);
        if (stage < 8 and ti < 32) self.tss[stage][ti] = val;
        return d3d9.D3D_OK;
    }
    fn getSamplerState(self_raw: *anyopaque, sampler: u32, stype: d3d9.D3DSAMPLERSTATETYPE, out: *u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        const si = @intFromEnum(stype);
        out.* = if (sampler < 8 and si < 16) self.sampler_states[sampler][si] else 0;
        return d3d9.D3D_OK;
    }
    fn setSamplerState(self_raw: *anyopaque, sampler: u32, stype: d3d9.D3DSAMPLERSTATETYPE, val: u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        const si = @intFromEnum(stype);
        if (sampler < 8 and si < 16) self.sampler_states[sampler][si] = val;
        return d3d9.D3D_OK;
    }
    fn validateDevice(_: *anyopaque, passes: *u32) callconv(win_cc) i32 {
        passes.* = 1;
        return d3d9.D3D_OK;
    }
    fn setPaletteEntries(_: *anyopaque, _: u32, _: ?*const anyopaque) callconv(win_cc) i32 {
        return d3d9.D3D_OK;
    }
    fn getPaletteEntries(_: *anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) i32 {
        return d3d9.D3D_OK;
    }
    fn setCurrentTexturePalette(self_raw: *anyopaque, p: u32) callconv(win_cc) i32 {
        fromOpaque(self_raw).cur_palette = p;
        return d3d9.D3D_OK;
    }
    fn getCurrentTexturePalette(self_raw: *anyopaque, p: *u32) callconv(win_cc) i32 {
        p.* = fromOpaque(self_raw).cur_palette;
        return d3d9.D3D_OK;
    }
    fn setScissorRect(self_raw: *anyopaque, r: *const dxgi.RECT) callconv(win_cc) i32 {
        fromOpaque(self_raw).scissor = r.*;
        return d3d9.D3D_OK;
    }
    fn getScissorRect(self_raw: *anyopaque, r: *dxgi.RECT) callconv(win_cc) i32 {
        r.* = fromOpaque(self_raw).scissor;
        return d3d9.D3D_OK;
    }
    fn setSoftwareVertexProcessing(self_raw: *anyopaque, b: i32) callconv(win_cc) i32 {
        fromOpaque(self_raw).sw_vp = b;
        return d3d9.D3D_OK;
    }
    fn getSoftwareVertexProcessing(self_raw: *anyopaque) callconv(win_cc) i32 {
        return fromOpaque(self_raw).sw_vp;
    }
    fn setNPatchMode(self_raw: *anyopaque, segs: f32) callconv(win_cc) i32 {
        fromOpaque(self_raw).npatch_mode = segs;
        return d3d9.D3D_OK;
    }
    fn getNPatchMode(self_raw: *anyopaque) callconv(win_cc) f32 {
        return fromOpaque(self_raw).npatch_mode;
    }

    fn syncFixedFuncConstants(self: *Device9) void {
        const wv = self.world_mat.mul(self.view_mat);
        const wvp = wv.mul(self.proj_mat);
        const wvp_t = wvp.transpose();

        const vp_w: f32 = @floatFromInt(@max(self.viewport.Width, 1));
        const vp_h: f32 = @floatFromInt(@max(self.viewport.Height, 1));
        const vp_x: f32 = @floatFromInt(self.viewport.X);
        const vp_y: f32 = @floatFromInt(self.viewport.Y);

        var packed_cb: [5][4]f32 = .{
            wvp_t.m[0],
            wvp_t.m[1],
            wvp_t.m[2],
            wvp_t.m[3],
            .{ 2.0 / vp_w, -2.0 / vp_h, vp_x, vp_y },
        };
        const bytes = std.mem.sliceAsBytes(&packed_cb);
        @memcpy(self.ff_cb0.slice()[0..bytes.len], bytes);
        self.ff_cb0.gpu_dirty = true;
    }

    fn resolveInputLayout(self: *Device9) ?*const res.StateObject {
        if (self.vdecl) |vd| return vd.input_layout;
        if (self.fvf_il_cache == null or self.fvf_il_cached_key != self.fvf) {
            if (self.fvf_il_cache) |old| _ = res.StateObject.release(old);
            self.fvf_il_cache = fixed_func.buildInputLayoutFromFvf(self.fvf);
            self.fvf_il_cached_key = self.fvf;
        }
        return self.fvf_il_cache;
    }

    fn executeDraw(
        self: *Device9,
        prim_type: d3d9.D3DPRIMITIVETYPE,
        indexed: bool,
        count: u32,
        start: u32,
        base_vertex: i32,
        override_vb0: ?*res.Buffer,
        override_stride0: u32,
        override_ib: ?*res.Buffer,
        override_ib_fmt: dxgi.DXGI_FORMAT,
    ) i32 {
        if (count == 0) return d3d9.D3D_OK;
        const rt = self.render_targets[0] orelse return d3d9.D3D_OK;
        self.draw_calls += 1;

        // Resolve VS and PS (user DXSO shaders or fixed-function FVF pipeline).
        const use_ff = (self.vs == null or self.ps == null);
        const ff_key = fixed_func.FvfKey.fromFvf(self.fvf, self.textures[0] != null);
        const ff_pair = if (use_ff) self.ffCache().getOrCreate(ff_key) else null;

        const vs_sh: *res.Shader = if (self.vs) |v| v.core_shader else if (ff_pair) |p| p.vs else return d3d9.D3D_OK;
        const ps_sh: *res.Shader = if (self.ps) |p| p.core_shader else if (ff_pair) |p| p.ps else return d3d9.D3D_OK;

        if (self.vs == null) {
            self.syncFixedFuncConstants();
        } else {
            const bytes = std.mem.sliceAsBytes(&self.vs_const_f);
            @memcpy(self.vs_cb0.slice()[0..bytes.len], bytes);
            self.vs_cb0.gpu_dirty = true;
        }
        if (self.ps != null) {
            const bytes = std.mem.sliceAsBytes(&self.ps_const_f);
            @memcpy(self.ps_cb0.slice()[0..bytes.len], bytes);
            self.ps_cb0.gpu_dirty = true;
        }

        var rtv_texs: [executor.MAX_BOUND_RTVS]?*res.Texture2D = @splat(null);
        rtv_texs[0] = rt.tex;
        var state = executor.DrawState{
            .indexed = indexed,
            .count = count,
            .instance_count = 1,
            .start = start,
            .base_vertex = base_vertex,
            .topology = d3d9TopologyToD3D11(prim_type),
            .vs = vs_sh,
            .ps = ps_sh,
            .il = self.resolveInputLayout(),
            .rtv_count = 1,
            .rtv_texs = rtv_texs,
            .dsv_tex = if (self.depth_stencil) |ds| ds.tex else null,
            .rasterizer = self.rs_state,
            .depth_stencil = self.ds_state,
            .blend = self.blend_state,
            .viewport = .{
                .TopLeftX = @floatFromInt(self.viewport.X),
                .TopLeftY = @floatFromInt(self.viewport.Y),
                .Width = @floatFromInt(@max(self.viewport.Width, 1)),
                .Height = @floatFromInt(@max(self.viewport.Height, 1)),
                .MinDepth = self.viewport.MinZ,
                .MaxDepth = self.viewport.MaxZ,
            },
            .scissor = if (self.render_states[@intFromEnum(d3d9.D3DRENDERSTATETYPE.SCISSORTESTENABLE)] != 0)
                .{ .left = self.scissor.left, .top = self.scissor.top, .right = self.scissor.right, .bottom = self.scissor.bottom }
            else
                null,
        };

        for (0..executor.MAX_BOUND_VBS) |s| {
            if (self.streams[s].vb) |vb| {
                state.vbs[s] = vb.buf;
                state.vb_offsets[s] = self.streams[s].offset;
                state.vb_strides[s] = self.streams[s].stride;
            }
        }
        if (override_vb0) |vb0| {
            state.vbs[0] = vb0;
            state.vb_offsets[0] = 0;
            state.vb_strides[0] = override_stride0;
        }

        if (indexed) {
            if (override_ib) |ib0| {
                state.ib = ib0;
                state.ib_format = override_ib_fmt;
            } else if (self.ib) |ib| {
                state.ib = ib.buf;
                state.ib_format = if (ib.desc.Format == .INDEX32) .R32_UINT else .R16_UINT;
            } else {
                return d3d9.D3DERR_INVALIDCALL;
            }
        }

        state.vs_cbs[0] = if (self.vs != null) self.vs_cb0 else self.ff_cb0;
        state.ps_cbs[0] = if (self.ps != null) self.ps_cb0 else null;

        for (0..@min(self.textures.len, executor.MAX_BOUND_SRVS)) |slot| {
            if (self.textures[slot]) |tex| {
                state.ps_srvs[slot] = tex.srv;
                state.ps_samplers[slot] = self.ensureSamplerObj(slot);
            }
        }

        if (self.ensureGpuDevice()) |gpu| {
            gpu.recordDraw(&state) catch {};
        }
        return d3d9.D3D_OK;
    }

    fn drawPrimitive(self_raw: *anyopaque, prim: d3d9.D3DPRIMITIVETYPE, start_vertex: u32, prim_count: u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (prim_count == 0) return d3d9.D3D_OK;
        if (prim == .TRIANGLEFAN) {
            const idx_count = prim_count * 3;
            const bytes_needed = idx_count * 4;
            if (bytes_needed <= self.up_ib.slice().len) {
                const dst: [*]u32 = @ptrCast(@alignCast(self.up_ib.slice().ptr));
                for (0..prim_count) |i| {
                    dst[i * 3 + 0] = start_vertex;
                    dst[i * 3 + 1] = start_vertex + @as(u32, @intCast(i)) + 1;
                    dst[i * 3 + 2] = start_vertex + @as(u32, @intCast(i)) + 2;
                }
                self.up_ib.gpu_dirty = true;
                return self.executeDraw(.TRIANGLELIST, true, idx_count, 0, 0, null, 0, self.up_ib, .R32_UINT);
            }
        }
        return self.executeDraw(prim, false, primCountToVertexCount(prim, prim_count), start_vertex, 0, null, 0, null, .R16_UINT);
    }

    fn drawIndexedPrimitive(self_raw: *anyopaque, prim: d3d9.D3DPRIMITIVETYPE, base_vertex: i32, _: u32, _: u32, start_index: u32, prim_count: u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (prim_count == 0) return d3d9.D3D_OK;
        return self.executeDraw(prim, true, primCountToVertexCount(prim, prim_count), start_index, base_vertex, null, 0, null, .R16_UINT);
    }

    fn ensureScratchCapacity(buf_ptr: **res.Buffer, needed: usize, bind_flag: u32) bool {
        if (buf_ptr.*.slice().len >= needed) return true;
        const new_buf = res.Buffer.create(.{
            .ByteWidth = @intCast(@max(needed, 65536)),
            .Usage = .DYNAMIC,
            .BindFlags = bind_flag,
        }, null) orelse return false;
        _ = res.Buffer.release(buf_ptr.*);
        buf_ptr.* = new_buf;
        return true;
    }

    fn drawPrimitiveUP(self_raw: *anyopaque, prim: d3d9.D3DPRIMITIVETYPE, prim_count: u32, vdata: ?*const anyopaque, stride: u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (prim_count == 0 or vdata == null or stride == 0) return d3d9.D3D_OK;
        const vcount = primCountToVertexCount(prim, prim_count);
        const bytes = @as(usize, vcount) * stride;
        if (!ensureScratchCapacity(&self.up_vb, bytes, d3d11_types.D3D11_BIND_FLAG.VERTEX_BUFFER)) return HResult.E_OUTOFMEMORY;
        const src: [*]const u8 = @ptrCast(vdata.?);
        @memcpy(self.up_vb.slice()[0..bytes], src[0..bytes]);
        self.up_vb.gpu_dirty = true;

        var hr: i32 = d3d9.D3D_OK;
        if (prim == .TRIANGLEFAN) {
            const idx_count = prim_count * 3;
            if (!ensureScratchCapacity(&self.up_ib, idx_count * 4, d3d11_types.D3D11_BIND_FLAG.INDEX_BUFFER)) return HResult.E_OUTOFMEMORY;
            const dst: [*]u32 = @ptrCast(@alignCast(self.up_ib.slice().ptr));
            for (0..prim_count) |i| {
                dst[i * 3 + 0] = 0;
                dst[i * 3 + 1] = @as(u32, @intCast(i)) + 1;
                dst[i * 3 + 2] = @as(u32, @intCast(i)) + 2;
            }
            self.up_ib.gpu_dirty = true;
            hr = self.executeDraw(.TRIANGLELIST, true, idx_count, 0, 0, self.up_vb, stride, self.up_ib, .R32_UINT);
        } else {
            hr = self.executeDraw(prim, false, vcount, 0, 0, self.up_vb, stride, null, .R16_UINT);
        }
        // D3D9 spec: DrawPrimitiveUP clears stream 0 binding.
        if (self.streams[0].vb) |old| _ = VertexBuffer9.release(old);
        self.streams[0] = .{};
        return hr;
    }

    fn drawIndexedPrimitiveUP(
        self_raw: *anyopaque,
        prim: d3d9.D3DPRIMITIVETYPE,
        min_v: u32,
        num_v: u32,
        prim_count: u32,
        idata: ?*const anyopaque,
        ifmt: d3d9.D3DFORMAT,
        vdata: ?*const anyopaque,
        stride: u32,
    ) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (prim_count == 0 or idata == null or vdata == null or stride == 0) return d3d9.D3D_OK;
        const icount = primCountToVertexCount(prim, prim_count);
        const elem_sz: usize = if (ifmt == .INDEX32) 4 else 2;
        const ibytes = @as(usize, icount) * elem_sz;
        const vbytes = @as(usize, min_v + num_v) * stride;
        if (!ensureScratchCapacity(&self.up_vb, @max(vbytes, stride), d3d11_types.D3D11_BIND_FLAG.VERTEX_BUFFER)) return HResult.E_OUTOFMEMORY;
        if (!ensureScratchCapacity(&self.up_ib, ibytes, d3d11_types.D3D11_BIND_FLAG.INDEX_BUFFER)) return HResult.E_OUTOFMEMORY;

        if (vbytes > 0) {
            const vsrc: [*]const u8 = @ptrCast(vdata.?);
            @memcpy(self.up_vb.slice()[0..vbytes], vsrc[0..vbytes]);
            self.up_vb.gpu_dirty = true;
        }
        const isrc: [*]const u8 = @ptrCast(idata.?);
        @memcpy(self.up_ib.slice()[0..ibytes], isrc[0..ibytes]);
        self.up_ib.gpu_dirty = true;

        const dxgi_ifmt: dxgi.DXGI_FORMAT = if (ifmt == .INDEX32) .R32_UINT else .R16_UINT;
        const hr = self.executeDraw(prim, true, icount, 0, 0, self.up_vb, stride, self.up_ib, dxgi_ifmt);
        if (self.streams[0].vb) |old| _ = VertexBuffer9.release(old);
        self.streams[0] = .{};
        if (self.ib) |old_ib| _ = IndexBuffer9.release(old_ib);
        self.ib = null;
        return hr;
    }

    fn processVertices(_: *anyopaque, _: u32, _: u32, _: u32, _: ?*anyopaque, _: ?*anyopaque, _: u32) callconv(win_cc) i32 {
        return d3d9.D3D_OK;
    }
    fn createVertexDeclaration(self_raw: *anyopaque, elems: [*]const d3d9.D3DVERTEXELEMENT9, out: *?*anyopaque) callconv(win_cc) i32 {
        const vd = VertexDeclaration9.create(fromOpaque(self_raw), elems) orelse {
            out.* = null;
            return d3d9.D3DERR_INVALIDCALL;
        };
        out.* = vd;
        return d3d9.D3D_OK;
    }
    fn setVertexDeclaration(self_raw: *anyopaque, decl_raw: ?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (self.vdecl) |old| _ = VertexDeclaration9.release(old);
        if (decl_raw) |p| {
            const vd: *VertexDeclaration9 = @ptrCast(@alignCast(p));
            _ = vd.refs.addRef();
            self.vdecl = vd;
        } else {
            self.vdecl = null;
        }
        return d3d9.D3D_OK;
    }
    fn getVertexDeclaration(self_raw: *anyopaque, out: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (self.vdecl) |vd| {
            _ = vd.refs.addRef();
            out.* = vd;
        } else {
            out.* = null;
        }
        return d3d9.D3D_OK;
    }
    fn setFVF(self_raw: *anyopaque, fvf: u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        self.fvf = fvf;
        if (self.vdecl) |old| _ = VertexDeclaration9.release(old);
        self.vdecl = null;
        return d3d9.D3D_OK;
    }
    fn getFVF(self_raw: *anyopaque, out: *u32) callconv(win_cc) i32 {
        out.* = fromOpaque(self_raw).fvf;
        return d3d9.D3D_OK;
    }
    fn createVertexShader(self_raw: *anyopaque, func: [*]const u32, out: *?*anyopaque) callconv(win_cc) i32 {
        const sh = Shader9.create(fromOpaque(self_raw), .vertex, func) orelse {
            out.* = null;
            return d3d9.D3DERR_INVALIDCALL;
        };
        out.* = sh;
        return d3d9.D3D_OK;
    }
    fn setVertexShader(self_raw: *anyopaque, sh_raw: ?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (self.vs) |old| _ = Shader9.release(old);
        if (sh_raw) |p| {
            const sh: *Shader9 = @ptrCast(@alignCast(p));
            _ = sh.refs.addRef();
            self.vs = sh;
        } else {
            self.vs = null;
        }
        return d3d9.D3D_OK;
    }
    fn getVertexShader(self_raw: *anyopaque, out: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (self.vs) |s| {
            _ = s.refs.addRef();
            out.* = s;
        } else {
            out.* = null;
        }
        return d3d9.D3D_OK;
    }
    fn setVertexShaderConstantF(self_raw: *anyopaque, start_reg: u32, data: [*]const f32, vec4_count: u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (start_reg >= 256) return d3d9.D3DERR_INVALIDCALL;
        const n = @min(vec4_count, 256 - start_reg) * 4;
        @memcpy(self.vs_const_f[start_reg * 4 ..][0..n], data[0..n]);
        return d3d9.D3D_OK;
    }
    fn getVertexShaderConstantF(self_raw: *anyopaque, start_reg: u32, data: [*]f32, vec4_count: u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (start_reg >= 256) return d3d9.D3DERR_INVALIDCALL;
        const n = @min(vec4_count, 256 - start_reg) * 4;
        @memcpy(data[0..n], self.vs_const_f[start_reg * 4 ..][0..n]);
        return d3d9.D3D_OK;
    }
    fn setVertexShaderConstantI(self_raw: *anyopaque, start_reg: u32, data: [*]const i32, count: u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (start_reg >= 16) return d3d9.D3DERR_INVALIDCALL;
        const n = @min(count, 16 - start_reg) * 4;
        @memcpy(self.vs_const_i[start_reg * 4 ..][0..n], data[0..n]);
        return d3d9.D3D_OK;
    }
    fn getVertexShaderConstantI(self_raw: *anyopaque, start_reg: u32, data: [*]i32, count: u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (start_reg >= 16) return d3d9.D3DERR_INVALIDCALL;
        const n = @min(count, 16 - start_reg) * 4;
        @memcpy(data[0..n], self.vs_const_i[start_reg * 4 ..][0..n]);
        return d3d9.D3D_OK;
    }
    fn setVertexShaderConstantB(self_raw: *anyopaque, start_reg: u32, data: [*]const i32, count: u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (start_reg >= 16) return d3d9.D3DERR_INVALIDCALL;
        const n = @min(count, 16 - start_reg);
        @memcpy(self.vs_const_b[start_reg..][0..n], data[0..n]);
        return d3d9.D3D_OK;
    }
    fn getVertexShaderConstantB(self_raw: *anyopaque, start_reg: u32, data: [*]i32, count: u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (start_reg >= 16) return d3d9.D3DERR_INVALIDCALL;
        const n = @min(count, 16 - start_reg);
        @memcpy(data[0..n], self.vs_const_b[start_reg..][0..n]);
        return d3d9.D3D_OK;
    }
    fn setStreamSource(self_raw: *anyopaque, stream: u32, vb_raw: ?*anyopaque, offset: u32, stride: u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (stream >= self.streams.len) return d3d9.D3DERR_INVALIDCALL;
        if (self.streams[stream].vb) |old| _ = VertexBuffer9.release(old);
        if (vb_raw) |p| {
            const vb: *VertexBuffer9 = @ptrCast(@alignCast(p));
            _ = vb.refs.addRef();
            self.streams[stream].vb = vb;
            self.streams[stream].offset = offset;
            self.streams[stream].stride = stride;
        } else {
            self.streams[stream].vb = null;
            self.streams[stream].offset = 0;
            self.streams[stream].stride = 0;
        }
        return d3d9.D3D_OK;
    }
    fn getStreamSource(self_raw: *anyopaque, stream: u32, out_vb: *?*anyopaque, out_off: *u32, out_stride: *u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (stream >= self.streams.len) return d3d9.D3DERR_INVALIDCALL;
        if (self.streams[stream].vb) |vb| {
            _ = vb.refs.addRef();
            out_vb.* = vb;
        } else {
            out_vb.* = null;
        }
        out_off.* = self.streams[stream].offset;
        out_stride.* = self.streams[stream].stride;
        return d3d9.D3D_OK;
    }
    fn setStreamSourceFreq(self_raw: *anyopaque, stream: u32, freq: u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (stream >= self.streams.len) return d3d9.D3DERR_INVALIDCALL;
        self.streams[stream].freq = freq;
        return d3d9.D3D_OK;
    }
    fn getStreamSourceFreq(self_raw: *anyopaque, stream: u32, out_freq: *u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (stream >= self.streams.len) return d3d9.D3DERR_INVALIDCALL;
        out_freq.* = self.streams[stream].freq;
        return d3d9.D3D_OK;
    }
    fn setIndices(self_raw: *anyopaque, ib_raw: ?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (self.ib) |old| _ = IndexBuffer9.release(old);
        if (ib_raw) |p| {
            const ib: *IndexBuffer9 = @ptrCast(@alignCast(p));
            _ = ib.refs.addRef();
            self.ib = ib;
        } else {
            self.ib = null;
        }
        return d3d9.D3D_OK;
    }
    fn getIndices(self_raw: *anyopaque, out_ib: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (self.ib) |ib| {
            _ = ib.refs.addRef();
            out_ib.* = ib;
        } else {
            out_ib.* = null;
        }
        return d3d9.D3D_OK;
    }
    fn createPixelShader(self_raw: *anyopaque, func: [*]const u32, out: *?*anyopaque) callconv(win_cc) i32 {
        const sh = Shader9.create(fromOpaque(self_raw), .pixel, func) orelse {
            out.* = null;
            return d3d9.D3DERR_INVALIDCALL;
        };
        out.* = sh;
        return d3d9.D3D_OK;
    }
    fn setPixelShader(self_raw: *anyopaque, sh_raw: ?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (self.ps) |old| _ = Shader9.release(old);
        if (sh_raw) |p| {
            const sh: *Shader9 = @ptrCast(@alignCast(p));
            _ = sh.refs.addRef();
            self.ps = sh;
        } else {
            self.ps = null;
        }
        return d3d9.D3D_OK;
    }
    fn getPixelShader(self_raw: *anyopaque, out: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (self.ps) |s| {
            _ = s.refs.addRef();
            out.* = s;
        } else {
            out.* = null;
        }
        return d3d9.D3D_OK;
    }
    fn setPixelShaderConstantF(self_raw: *anyopaque, start_reg: u32, data: [*]const f32, vec4_count: u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (start_reg >= 256) return d3d9.D3DERR_INVALIDCALL;
        const n = @min(vec4_count, 256 - start_reg) * 4;
        @memcpy(self.ps_const_f[start_reg * 4 ..][0..n], data[0..n]);
        return d3d9.D3D_OK;
    }
    fn getPixelShaderConstantF(self_raw: *anyopaque, start_reg: u32, data: [*]f32, vec4_count: u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (start_reg >= 256) return d3d9.D3DERR_INVALIDCALL;
        const n = @min(vec4_count, 256 - start_reg) * 4;
        @memcpy(data[0..n], self.ps_const_f[start_reg * 4 ..][0..n]);
        return d3d9.D3D_OK;
    }
    fn setPixelShaderConstantI(self_raw: *anyopaque, start_reg: u32, data: [*]const i32, count: u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (start_reg >= 16) return d3d9.D3DERR_INVALIDCALL;
        const n = @min(count, 16 - start_reg) * 4;
        @memcpy(self.ps_const_i[start_reg * 4 ..][0..n], data[0..n]);
        return d3d9.D3D_OK;
    }
    fn getPixelShaderConstantI(self_raw: *anyopaque, start_reg: u32, data: [*]i32, count: u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (start_reg >= 16) return d3d9.D3DERR_INVALIDCALL;
        const n = @min(count, 16 - start_reg) * 4;
        @memcpy(data[0..n], self.ps_const_i[start_reg * 4 ..][0..n]);
        return d3d9.D3D_OK;
    }
    fn setPixelShaderConstantB(self_raw: *anyopaque, start_reg: u32, data: [*]const i32, count: u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (start_reg >= 16) return d3d9.D3DERR_INVALIDCALL;
        const n = @min(count, 16 - start_reg);
        @memcpy(self.ps_const_b[start_reg..][0..n], data[0..n]);
        return d3d9.D3D_OK;
    }
    fn getPixelShaderConstantB(self_raw: *anyopaque, start_reg: u32, data: [*]i32, count: u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (start_reg >= 16) return d3d9.D3DERR_INVALIDCALL;
        const n = @min(count, 16 - start_reg);
        @memcpy(data[0..n], self.ps_const_b[start_reg..][0..n]);
        return d3d9.D3D_OK;
    }
    fn drawRectPatch(_: *anyopaque, _: u32, _: ?*const f32, _: ?*const anyopaque) callconv(win_cc) i32 {
        return d3d9.D3D_OK;
    }
    fn drawTriPatch(_: *anyopaque, _: u32, _: ?*const f32, _: ?*const anyopaque) callconv(win_cc) i32 {
        return d3d9.D3D_OK;
    }
    fn deletePatch(_: *anyopaque, _: u32) callconv(win_cc) i32 {
        return d3d9.D3D_OK;
    }
    fn createQuery(self_raw: *anyopaque, qtype: u32, out: ?*?*anyopaque) callconv(win_cc) i32 {
        if (out == null) return d3d9.D3D_OK;
        out.?.* = Query9.create(fromOpaque(self_raw), qtype) orelse return HResult.E_OUTOFMEMORY;
        return d3d9.D3D_OK;
    }
};

const device9_vtbl = IDirect3DDevice9Vtbl{
    .QueryInterface = Device9.qi,
    .AddRef = Device9.addRef,
    .Release = Device9.release,
    .TestCooperativeLevel = Device9.testCooperativeLevel,
    .GetAvailableTextureMem = Device9.getAvailableTextureMem,
    .EvictManagedResources = Device9.evictManagedResources,
    .GetDirect3D = Device9.getDirect3D,
    .GetDeviceCaps = Device9.getDeviceCaps,
    .GetDisplayMode = Device9.getDisplayMode,
    .GetCreationParameters = Device9.getCreationParameters,
    .SetCursorProperties = Device9.setCursorProperties,
    .SetCursorPosition = Device9.setCursorPosition,
    .ShowCursor = Device9.showCursor,
    .CreateAdditionalSwapChain = Device9.createAdditionalSwapChain,
    .GetSwapChain = Device9.getSwapChain,
    .GetNumberOfSwapChains = Device9.getNumberOfSwapChains,
    .Reset = Device9.reset,
    .Present = Device9.present,
    .GetBackBuffer = Device9.getBackBuffer,
    .GetRasterStatus = Device9.getRasterStatus,
    .SetDialogBoxMode = Device9.setDialogBoxMode,
    .SetGammaRamp = Device9.setGammaRamp,
    .GetGammaRamp = Device9.getGammaRamp,
    .CreateTexture = Device9.createTexture,
    .CreateVolumeTexture = Device9.createVolumeTexture,
    .CreateCubeTexture = Device9.createCubeTexture,
    .CreateVertexBuffer = Device9.createVertexBuffer,
    .CreateIndexBuffer = Device9.createIndexBuffer,
    .CreateRenderTarget = Device9.createRenderTarget,
    .CreateDepthStencilSurface = Device9.createDepthStencilSurface,
    .UpdateSurface = Device9.updateSurface,
    .UpdateTexture = Device9.updateTexture,
    .GetRenderTargetData = Device9.getRenderTargetData,
    .GetFrontBufferData = Device9.getFrontBufferData,
    .StretchRect = Device9.stretchRect,
    .ColorFill = Device9.colorFill,
    .CreateOffscreenPlainSurface = Device9.createOffscreenPlainSurface,
    .SetRenderTarget = Device9.setRenderTarget,
    .GetRenderTarget = Device9.getRenderTarget,
    .SetDepthStencilSurface = Device9.setDepthStencilSurface,
    .GetDepthStencilSurface = Device9.getDepthStencilSurface,
    .BeginScene = Device9.beginScene,
    .EndScene = Device9.endScene,
    .Clear = Device9.clear,
    .SetTransform = Device9.setTransform,
    .GetTransform = Device9.getTransform,
    .MultiplyTransform = Device9.multiplyTransform,
    .SetViewport = Device9.setViewport,
    .GetViewport = Device9.getViewport,
    .SetMaterial = Device9.setMaterial,
    .GetMaterial = Device9.getMaterial,
    .SetLight = Device9.setLight,
    .GetLight = Device9.getLight,
    .LightEnable = Device9.lightEnable,
    .GetLightEnable = Device9.getLightEnable,
    .SetClipPlane = Device9.setClipPlane,
    .GetClipPlane = Device9.getClipPlane,
    .SetRenderState = Device9.setRenderState,
    .GetRenderState = Device9.getRenderState,
    .CreateStateBlock = Device9.createStateBlock,
    .BeginStateBlock = Device9.beginStateBlock,
    .EndStateBlock = Device9.endStateBlock,
    .SetClipStatus = Device9.setClipStatus,
    .GetClipStatus = Device9.getClipStatus,
    .GetTexture = Device9.getTexture,
    .SetTexture = Device9.setTexture,
    .GetTextureStageState = Device9.getTextureStageState,
    .SetTextureStageState = Device9.setTextureStageState,
    .GetSamplerState = Device9.getSamplerState,
    .SetSamplerState = Device9.setSamplerState,
    .ValidateDevice = Device9.validateDevice,
    .SetPaletteEntries = Device9.setPaletteEntries,
    .GetPaletteEntries = Device9.getPaletteEntries,
    .SetCurrentTexturePalette = Device9.setCurrentTexturePalette,
    .GetCurrentTexturePalette = Device9.getCurrentTexturePalette,
    .SetScissorRect = Device9.setScissorRect,
    .GetScissorRect = Device9.getScissorRect,
    .SetSoftwareVertexProcessing = Device9.setSoftwareVertexProcessing,
    .GetSoftwareVertexProcessing = Device9.getSoftwareVertexProcessing,
    .SetNPatchMode = Device9.setNPatchMode,
    .GetNPatchMode = Device9.getNPatchMode,
    .DrawPrimitive = Device9.drawPrimitive,
    .DrawIndexedPrimitive = Device9.drawIndexedPrimitive,
    .DrawPrimitiveUP = Device9.drawPrimitiveUP,
    .DrawIndexedPrimitiveUP = Device9.drawIndexedPrimitiveUP,
    .ProcessVertices = Device9.processVertices,
    .CreateVertexDeclaration = Device9.createVertexDeclaration,
    .SetVertexDeclaration = Device9.setVertexDeclaration,
    .GetVertexDeclaration = Device9.getVertexDeclaration,
    .SetFVF = Device9.setFVF,
    .GetFVF = Device9.getFVF,
    .CreateVertexShader = Device9.createVertexShader,
    .SetVertexShader = Device9.setVertexShader,
    .GetVertexShader = Device9.getVertexShader,
    .SetVertexShaderConstantF = Device9.setVertexShaderConstantF,
    .GetVertexShaderConstantF = Device9.getVertexShaderConstantF,
    .SetVertexShaderConstantI = Device9.setVertexShaderConstantI,
    .GetVertexShaderConstantI = Device9.getVertexShaderConstantI,
    .SetVertexShaderConstantB = Device9.setVertexShaderConstantB,
    .GetVertexShaderConstantB = Device9.getVertexShaderConstantB,
    .SetStreamSource = Device9.setStreamSource,
    .GetStreamSource = Device9.getStreamSource,
    .SetStreamSourceFreq = Device9.setStreamSourceFreq,
    .GetStreamSourceFreq = Device9.getStreamSourceFreq,
    .SetIndices = Device9.setIndices,
    .GetIndices = Device9.getIndices,
    .CreatePixelShader = Device9.createPixelShader,
    .SetPixelShader = Device9.setPixelShader,
    .GetPixelShader = Device9.getPixelShader,
    .SetPixelShaderConstantF = Device9.setPixelShaderConstantF,
    .GetPixelShaderConstantF = Device9.getPixelShaderConstantF,
    .SetPixelShaderConstantI = Device9.setPixelShaderConstantI,
    .GetPixelShaderConstantI = Device9.getPixelShaderConstantI,
    .SetPixelShaderConstantB = Device9.setPixelShaderConstantB,
    .GetPixelShaderConstantB = Device9.getPixelShaderConstantB,
    .DrawRectPatch = Device9.drawRectPatch,
    .DrawTriPatch = Device9.drawTriPatch,
    .DeletePatch = Device9.deletePatch,
    .CreateQuery = Device9.createQuery,
};

// ============================================================================
// Direct3D9 / Direct3D9Ex Factory COM Object
// ============================================================================

const standard_d3d9_resolutions = [_][2]u32{
    .{ 640, 480 },
    .{ 800, 600 },
    .{ 1024, 768 },
    .{ 1280, 720 },
    .{ 1920, 1080 },
    .{ 2560, 1440 },
    .{ 3840, 2160 },
};

fn copyAsciiZ(comptime N: usize, dst: *[N]u8, src: []const u8) void {
    @memset(dst, 0);
    const n = @min(src.len, N - 1);
    for (0..n) |i| {
        if (src[i] == 0) break;
        dst[i] = src[i];
    }
}

pub const Direct3D9 = extern struct {
    lpVtbl: *const IDirect3D9ExVtbl = &d3d9ex_vtbl,
    refs: abi.ComRefCount = .{},
    is_ex: bool = false,
    vendor_id: u32 = 0,
    device_id: u32 = 0,
    luid: dxgi.LUID = .{ .LowPart = 1, .HighPart = 0 },
    adapter_name: [128]u8 = @splat(0),

    pub fn create(is_ex: bool) ?*Direct3D9 {
        const self = std.heap.page_allocator.create(Direct3D9) catch return null;
        self.* = .{ .is_ex = is_ex };
        copyAsciiZ(128, &self.adapter_name, "Bitters Vulkan 1.4 Adapter");

        // Stop gaslighting Direct3D 9 games into thinking every RTX 4090 and Intel Arc on Earth is secretly a Radeon RX 7900 XT wearing a fake mustache—report the actual Vulkan vendor and device ID.
        var fac_raw: ?*anyopaque = null;
        if (HResult.succeeded(dxgi_factory.createFactoryCommon(&abi.IID.IDXGIFactory1, &fac_raw)) and fac_raw != null) {
            const fac: *dxgi_factory.Factory = @ptrCast(@alignCast(fac_raw.?));
            defer _ = fac.lpVtbl.Release(fac);
            if (fac.state.adapter_count > 0) {
                const info = fac.state.adapters[0];
                self.vendor_id = info.vendor_id;
                self.device_id = info.device_id;
                self.luid = .{ .LowPart = info.luid_low, .HighPart = 0 };
                if (info.name[0] != 0) {
                    copyAsciiZ(128, &self.adapter_name, &info.name);
                }
            }
        }
        return self;
    }

    fn fromOpaque(p: *anyopaque) *Direct3D9 {
        return @ptrCast(@alignCast(p));
    }

    fn qi(self_raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (riid.eql(abi.IID.IUnknown) or riid.eql(d3d9.IID.IDirect3D9) or (self.is_ex and riid.eql(d3d9.IID.IDirect3D9Ex))) {
            _ = self.refs.addRef();
            ppv.* = self;
            return d3d9.D3D_OK;
        }
        ppv.* = null;
        return HResult.E_NOINTERFACE;
    }
    fn addRef(self_raw: *anyopaque) callconv(win_cc) u32 {
        return fromOpaque(self_raw).refs.addRef();
    }
    pub fn release(self_raw: *anyopaque) callconv(win_cc) u32 {
        const self = fromOpaque(self_raw);
        const rem = self.refs.release();
        if (rem == 0) std.heap.page_allocator.destroy(self);
        return rem;
    }
    fn registerSoftwareDevice(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
        return d3d9.D3D_OK;
    }
    fn getAdapterCount(_: *anyopaque) callconv(win_cc) u32 {
        return 1;
    }
    fn getAdapterIdentifier(self_raw: *anyopaque, adapter: u32, _: u32, ident: *d3d9.D3DADAPTER_IDENTIFIER9) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (adapter != 0) return d3d9.D3DERR_INVALIDCALL;
        ident.* = .{
            .DriverVersion = (@as(i64, 31) << 48) | (@as(i64, 0) << 32) | (@as(i64, 1) << 16) | 0,
            .VendorId = self.vendor_id,
            .DeviceId = self.device_id,
        };
        copyAsciiZ(512, &ident.Driver, "bitters_d3d9.dll");
        copyAsciiZ(512, &ident.Description, &self.adapter_name);
        copyAsciiZ(32, &ident.DeviceName, "\\\\.\\DISPLAY1");
        return d3d9.D3D_OK;
    }
    fn getAdapterModeCount(_: *anyopaque, adapter: u32, fmt: d3d9.D3DFORMAT) callconv(win_cc) u32 {
        if (adapter != 0) return 0;
        if (d3d9.toDxgiFormat(fmt) == .UNKNOWN) return 0;
        return standard_d3d9_resolutions.len * dxgi_adapter.standard_refresh_rates.len;
    }
    fn enumAdapterModes(_: *anyopaque, adapter: u32, fmt: d3d9.D3DFORMAT, mode_idx: u32, out: *d3d9.D3DDISPLAYMODE) callconv(win_cc) i32 {
        const total = standard_d3d9_resolutions.len * dxgi_adapter.standard_refresh_rates.len;
        if (adapter != 0 or mode_idx >= total or d3d9.toDxgiFormat(fmt) == .UNKNOWN) {
            return d3d9.D3DERR_INVALIDCALL;
        }
        const rate_idx = mode_idx / standard_d3d9_resolutions.len;
        const res_idx = mode_idx % standard_d3d9_resolutions.len;
        const r = standard_d3d9_resolutions[res_idx];
        out.* = .{
            .Width = r[0],
            .Height = r[1],
            .RefreshRate = dxgi_adapter.standard_refresh_rates[rate_idx],
            .Format = fmt,
        };
        return d3d9.D3D_OK;
    }
    fn getAdapterDisplayMode(_: *anyopaque, adapter: u32, out: *d3d9.D3DDISPLAYMODE) callconv(win_cc) i32 {
        if (adapter != 0) return d3d9.D3DERR_INVALIDCALL;
        const host = dxgi_adapter.queryHostDisplayInfo();
        out.* = .{ .Width = host.width, .Height = host.height, .RefreshRate = host.refresh_hz, .Format = .X8R8G8B8 };
        return d3d9.D3D_OK;
    }
    fn checkDeviceType(_: *anyopaque, adapter: u32, _: d3d9.D3DDEVTYPE, display_fmt: d3d9.D3DFORMAT, bb_fmt: d3d9.D3DFORMAT, _: i32) callconv(win_cc) i32 {
        if (adapter != 0) return d3d9.D3DERR_INVALIDCALL;
        if (d3d9.toDxgiFormat(display_fmt) == .UNKNOWN or d3d9.toDxgiFormat(bb_fmt) == .UNKNOWN) return d3d9.D3DERR_NOTAVAILABLE;
        return d3d9.D3D_OK;
    }
    fn checkDeviceFormat(_: *anyopaque, adapter: u32, _: d3d9.D3DDEVTYPE, _: d3d9.D3DFORMAT, _: u32, _: d3d9.D3DRESOURCETYPE, check_fmt: d3d9.D3DFORMAT) callconv(win_cc) i32 {
        if (adapter != 0) return d3d9.D3DERR_INVALIDCALL;
        if (d3d9.toDxgiFormat(check_fmt) == .UNKNOWN) return d3d9.D3DERR_NOTAVAILABLE;
        return d3d9.D3D_OK;
    }
    fn checkDeviceMultiSampleType(_: *anyopaque, adapter: u32, _: d3d9.D3DDEVTYPE, fmt: d3d9.D3DFORMAT, _: i32, ms: d3d9.D3DMULTISAMPLE_TYPE, qual: ?*u32) callconv(win_cc) i32 {
        if (adapter != 0 or d3d9.toDxgiFormat(fmt) == .UNKNOWN) return d3d9.D3DERR_NOTAVAILABLE;
        const ok = (ms == .NONE or ms == .NONMASKABLE or ms == .SAMPLES_2 or ms == .SAMPLES_4);
        if (!ok) return d3d9.D3DERR_NOTAVAILABLE;
        if (qual) |q| q.* = 1;
        return d3d9.D3D_OK;
    }
    fn checkDepthStencilMatch(_: *anyopaque, adapter: u32, _: d3d9.D3DDEVTYPE, _: d3d9.D3DFORMAT, rt_fmt: d3d9.D3DFORMAT, ds_fmt: d3d9.D3DFORMAT) callconv(win_cc) i32 {
        if (adapter != 0) return d3d9.D3DERR_INVALIDCALL;
        if (d3d9.toDxgiFormat(rt_fmt) == .UNKNOWN or !d3d9.isDepthFormat(ds_fmt)) return d3d9.D3DERR_NOTAVAILABLE;
        return d3d9.D3D_OK;
    }
    fn checkDeviceFormatConversion(_: *anyopaque, adapter: u32, _: d3d9.D3DDEVTYPE, src_fmt: d3d9.D3DFORMAT, dst_fmt: d3d9.D3DFORMAT) callconv(win_cc) i32 {
        if (adapter != 0) return d3d9.D3DERR_INVALIDCALL;
        if (d3d9.toDxgiFormat(src_fmt) == .UNKNOWN or d3d9.toDxgiFormat(dst_fmt) == .UNKNOWN) return d3d9.D3DERR_NOTAVAILABLE;
        return d3d9.D3D_OK;
    }
    fn getDeviceCaps(_: *anyopaque, adapter: u32, dev_type: d3d9.D3DDEVTYPE, caps: *d3d9.D3DCAPS9) callconv(win_cc) i32 {
        if (adapter != 0) return d3d9.D3DERR_INVALIDCALL;
        caps.* = .{ .DeviceType = dev_type, .AdapterOrdinal = adapter };
        return d3d9.D3D_OK;
    }
    fn getAdapterMonitor(_: *anyopaque, adapter: u32) callconv(win_cc) ?*anyopaque {
        return if (adapter == 0) @ptrFromInt(0x10001) else null;
    }
    fn createDevice(
        self_raw: *anyopaque,
        adapter: u32,
        dev_type: d3d9.D3DDEVTYPE,
        focus_hwnd: ?*anyopaque,
        behavior_flags: u32,
        pp: *d3d9.D3DPRESENT_PARAMETERS,
        out_dev: *?*anyopaque,
    ) callconv(win_cc) i32 {
        if (adapter != 0) {
            out_dev.* = null;
            return d3d9.D3DERR_INVALIDCALL;
        }
        const dev = Device9.create(fromOpaque(self_raw), adapter, dev_type, focus_hwnd, behavior_flags, pp.*) orelse {
            out_dev.* = null;
            return HResult.E_OUTOFMEMORY;
        };
        pp.* = dev.swapchain.pp;
        out_dev.* = dev;
        return d3d9.D3D_OK;
    }
    fn getAdapterModeCountEx(self_raw: *anyopaque, adapter: u32, filter: *const d3d9.D3DDISPLAYMODEFILTER) callconv(win_cc) u32 {
        return getAdapterModeCount(self_raw, adapter, filter.Format);
    }
    fn enumAdapterModesEx(self_raw: *anyopaque, adapter: u32, filter: *const d3d9.D3DDISPLAYMODEFILTER, idx: u32, out: *d3d9.D3DDISPLAYMODEEX) callconv(win_cc) i32 {
        var m = d3d9.D3DDISPLAYMODE{};
        const hr = enumAdapterModes(self_raw, adapter, filter.Format, idx, &m);
        if (HResult.failed(hr)) return hr;
        out.* = .{
            .Size = @sizeOf(d3d9.D3DDISPLAYMODEEX),
            .Width = m.Width,
            .Height = m.Height,
            .RefreshRate = m.RefreshRate,
            .Format = m.Format,
            .ScanLineOrdering = 1,
        };
        return d3d9.D3D_OK;
    }
    fn getAdapterDisplayModeEx(_: *anyopaque, adapter: u32, out: *d3d9.D3DDISPLAYMODEEX, rot: ?*u32) callconv(win_cc) i32 {
        if (adapter != 0) return d3d9.D3DERR_INVALIDCALL;
        const host = dxgi_adapter.queryHostDisplayInfo();
        out.* = .{
            .Size = @sizeOf(d3d9.D3DDISPLAYMODEEX),
            .Width = host.width,
            .Height = host.height,
            .RefreshRate = host.refresh_hz,
            .Format = .X8R8G8B8,
            .ScanLineOrdering = 1,
        };
        if (rot) |r| r.* = 1; // D3DDISPLAYROTATION_IDENTITY
        return d3d9.D3D_OK;
    }
    fn createDeviceEx(
        self_raw: *anyopaque,
        adapter: u32,
        dev_type: d3d9.D3DDEVTYPE,
        focus_hwnd: ?*anyopaque,
        behavior_flags: u32,
        pp: *d3d9.D3DPRESENT_PARAMETERS,
        _: ?*d3d9.D3DDISPLAYMODEEX,
        out_dev: *?*anyopaque,
    ) callconv(win_cc) i32 {
        return createDevice(self_raw, adapter, dev_type, focus_hwnd, behavior_flags, pp, out_dev);
    }
    fn getAdapterLuid(self_raw: *anyopaque, adapter: u32, out: *dxgi.LUID) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (adapter != 0) return d3d9.D3DERR_INVALIDCALL;
        out.* = self.luid;
        return d3d9.D3D_OK;
    }
};

const d3d9ex_vtbl = IDirect3D9ExVtbl{
    .QueryInterface = Direct3D9.qi,
    .AddRef = Direct3D9.addRef,
    .Release = Direct3D9.release,
    .RegisterSoftwareDevice = Direct3D9.registerSoftwareDevice,
    .GetAdapterCount = Direct3D9.getAdapterCount,
    .GetAdapterIdentifier = Direct3D9.getAdapterIdentifier,
    .GetAdapterModeCount = Direct3D9.getAdapterModeCount,
    .EnumAdapterModes = Direct3D9.enumAdapterModes,
    .GetAdapterDisplayMode = Direct3D9.getAdapterDisplayMode,
    .CheckDeviceType = Direct3D9.checkDeviceType,
    .CheckDeviceFormat = Direct3D9.checkDeviceFormat,
    .CheckDeviceMultiSampleType = Direct3D9.checkDeviceMultiSampleType,
    .CheckDepthStencilMatch = Direct3D9.checkDepthStencilMatch,
    .CheckDeviceFormatConversion = Direct3D9.checkDeviceFormatConversion,
    .GetDeviceCaps = Direct3D9.getDeviceCaps,
    .GetAdapterMonitor = Direct3D9.getAdapterMonitor,
    .CreateDevice = Direct3D9.createDevice,
    .GetAdapterModeCountEx = Direct3D9.getAdapterModeCountEx,
    .EnumAdapterModesEx = Direct3D9.enumAdapterModesEx,
    .GetAdapterDisplayModeEx = Direct3D9.getAdapterDisplayModeEx,
    .CreateDeviceEx = Direct3D9.createDeviceEx,
    .GetAdapterLUID = Direct3D9.getAdapterLuid,
};

pub fn createDirect3D9(_: u32) ?*anyopaque {
    return Direct3D9.create(false);
}

pub fn createDirect3D9Ex(_: u32, pp_d3d: ?*?*anyopaque) i32 {
    const out = pp_d3d orelse return HResult.E_POINTER;
    const obj = Direct3D9.create(true) orelse {
        out.* = null;
        return HResult.E_OUTOFMEMORY;
    };
    out.* = obj;
    return d3d9.D3D_OK;
}

// ============================================================================
// Unit Tests
// ============================================================================

test "D3D9 device lifecycle, VB/IB/Texture Lock/Unlock, DXSO shaders, fixed-function FVF, Clear, Draw, Present, D3DPERF" {
    // 1. Direct3D9Ex creation, adapter query, caps, and device creation
    var d3d_raw: ?*anyopaque = null;
    try std.testing.expectEqual(d3d9.D3D_OK, createDirect3D9Ex(d3d9.D3D_SDK_VERSION, &d3d_raw));
    try std.testing.expect(d3d_raw != null);
    const d3d: *Direct3D9 = @ptrCast(@alignCast(d3d_raw.?));
    defer _ = d3d.lpVtbl.Release(d3d);

    try std.testing.expectEqual(@as(u32, 1), d3d.lpVtbl.GetAdapterCount(d3d));
    var ident = d3d9.D3DADAPTER_IDENTIFIER9{};
    try std.testing.expectEqual(d3d9.D3D_OK, d3d.lpVtbl.GetAdapterIdentifier(d3d, 0, 0, &ident));
    try std.testing.expect(ident.Description[0] != 0);

    var caps = d3d9.D3DCAPS9{};
    try std.testing.expectEqual(d3d9.D3D_OK, d3d.lpVtbl.GetDeviceCaps(d3d, 0, .HAL, &caps));
    try std.testing.expectEqual(@as(u32, 0xFFFE_0300), caps.VertexShaderVersion);
    try std.testing.expectEqual(@as(u32, 0xFFFF_0300), caps.PixelShaderVersion);
    try std.testing.expect(d3d.lpVtbl.GetAdapterModeCount(d3d, 0, .X8R8G8B8) >= 4);

    var pp = d3d9.D3DPRESENT_PARAMETERS{
        .BackBufferWidth = 320,
        .BackBufferHeight = 240,
        .BackBufferFormat = .A8R8G8B8,
        .BackBufferCount = 1,
        .Windowed = 1,
        .EnableAutoDepthStencil = 1,
        .AutoDepthStencilFormat = .D24S8,
    };
    var dev_raw: ?*anyopaque = null;
    try std.testing.expectEqual(d3d9.D3D_OK, d3d.lpVtbl.CreateDevice(d3d, 0, .HAL, null, d3d9.D3DCREATE.HARDWARE_VERTEXPROCESSING, &pp, &dev_raw));
    const dev: *Device9 = @ptrCast(@alignCast(dev_raw.?));
    defer _ = dev.lpVtbl.Release(dev);

    // 2. Create VB, IB, Texture and exercise Lock / Unlock
    var vb_raw: ?*anyopaque = null;
    try std.testing.expectEqual(d3d9.D3D_OK, dev.lpVtbl.CreateVertexBuffer(dev, 128, 0, d3d9.D3DFVF.XYZ | d3d9.D3DFVF.DIFFUSE | d3d9.D3DFVF.TEX1, .DEFAULT, &vb_raw, null));
    const vb: *VertexBuffer9 = @ptrCast(@alignCast(vb_raw.?));
    defer _ = vb.lpVtbl.Release(vb);
    var vb_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(d3d9.D3D_OK, vb.lpVtbl.Lock(vb, 0, 128, &vb_ptr, 0));
    try std.testing.expect(vb_ptr != null);
    try std.testing.expectEqual(d3d9.D3D_OK, vb.lpVtbl.Unlock(vb));

    var ib_raw: ?*anyopaque = null;
    try std.testing.expectEqual(d3d9.D3D_OK, dev.lpVtbl.CreateIndexBuffer(dev, 12, 0, .INDEX16, .DEFAULT, &ib_raw, null));
    const ib: *IndexBuffer9 = @ptrCast(@alignCast(ib_raw.?));
    defer _ = ib.lpVtbl.Release(ib);
    var ib_ptr: ?*anyopaque = null;
    try std.testing.expectEqual(d3d9.D3D_OK, ib.lpVtbl.Lock(ib, 0, 12, &ib_ptr, 0));
    const idxs: [*]u16 = @ptrCast(@alignCast(ib_ptr.?));
    idxs[0] = 0;
    idxs[1] = 1;
    idxs[2] = 2;
    try std.testing.expectEqual(d3d9.D3D_OK, ib.lpVtbl.Unlock(ib));

    var tex_raw: ?*anyopaque = null;
    try std.testing.expectEqual(d3d9.D3D_OK, dev.lpVtbl.CreateTexture(dev, 16, 16, 1, 0, .A8R8G8B8, .MANAGED, &tex_raw, null));
    const tex: *Texture9 = @ptrCast(@alignCast(tex_raw.?));
    defer _ = tex.lpVtbl.Release(tex);
    var lrect = d3d9.D3DLOCKED_RECT{};
    try std.testing.expectEqual(d3d9.D3D_OK, tex.lpVtbl.LockRect(tex, 0, &lrect, null, 0));
    try std.testing.expectEqual(@as(i32, 64), lrect.Pitch);
    try std.testing.expect(lrect.pBits != null);
    try std.testing.expectEqual(d3d9.D3D_OK, tex.lpVtbl.UnlockRect(tex, 0));

    // 3. Clear + Fixed-Function FVF DrawIndexedPrimitive
    try std.testing.expectEqual(d3d9.D3D_OK, dev.lpVtbl.BeginScene(dev));
    try std.testing.expectEqual(d3d9.D3D_OK, dev.lpVtbl.Clear(dev, 0, null, d3d9.D3DCLEAR.TARGET | d3d9.D3DCLEAR.ZBUFFER, 0xFF112233, 1.0, 0));
    try std.testing.expectEqual(d3d9.D3D_OK, dev.lpVtbl.SetFVF(dev, d3d9.D3DFVF.XYZ | d3d9.D3DFVF.DIFFUSE | d3d9.D3DFVF.TEX1));
    try std.testing.expectEqual(d3d9.D3D_OK, dev.lpVtbl.SetTexture(dev, 0, tex));
    try std.testing.expectEqual(d3d9.D3D_OK, dev.lpVtbl.SetStreamSource(dev, 0, vb, 0, 24));
    try std.testing.expectEqual(d3d9.D3D_OK, dev.lpVtbl.SetIndices(dev, ib));
    try std.testing.expectEqual(d3d9.D3D_OK, dev.lpVtbl.DrawIndexedPrimitive(dev, .TRIANGLELIST, 0, 0, 3, 0, 1));

    // 4. Create & bind DXSO SM 2.0 VS + PS shaders and draw
    const vs_toks = [_]u32{
        dxso.encodeVersionToken(.vertex, 2, 0),
        dxso.encodeInstToken(.dcl, 2, 0),
        dxso.encodeDclUsageToken(.position, 0),
        dxso.encodeDstToken(.input, 0, 0xF, false),
        dxso.encodeInstToken(.mov, 2, 0),
        dxso.encodeDstToken(.rast_out, 0, 0xF, false),
        dxso.encodeSrcToken(.input, 0, dxso.SWIZZLE_XYZW, .none),
        dxso.END_TOKEN,
    };
    const ps_toks = [_]u32{
        dxso.encodeVersionToken(.pixel, 2, 0),
        dxso.encodeInstToken(.mov, 2, 0),
        dxso.encodeDstToken(.color_out, 0, 0xF, false),
        dxso.encodeSrcToken(.const_f, 0, dxso.SWIZZLE_XYZW, .none),
        dxso.END_TOKEN,
    };
    var vs_raw: ?*anyopaque = null;
    var ps_raw: ?*anyopaque = null;
    try std.testing.expectEqual(d3d9.D3D_OK, dev.lpVtbl.CreateVertexShader(dev, &vs_toks, &vs_raw));
    try std.testing.expectEqual(d3d9.D3D_OK, dev.lpVtbl.CreatePixelShader(dev, &ps_toks, &ps_raw));
    const vs: *Shader9 = @ptrCast(@alignCast(vs_raw.?));
    const ps: *Shader9 = @ptrCast(@alignCast(ps_raw.?));
    defer _ = vs.lpVtbl.Release(vs);
    defer _ = ps.lpVtbl.Release(ps);

    try std.testing.expect(vs.core_shader.spirvWords().len > 10);
    try std.testing.expect(ps.core_shader.spirvWords().len > 10);
    try std.testing.expectEqual(d3d9.D3D_OK, dev.lpVtbl.SetVertexShader(dev, vs));
    try std.testing.expectEqual(d3d9.D3D_OK, dev.lpVtbl.SetPixelShader(dev, ps));
    const color_c0 = [_]f32{ 1.0, 0.5, 0.25, 1.0 };
    try std.testing.expectEqual(d3d9.D3D_OK, dev.lpVtbl.SetPixelShaderConstantF(dev, 0, &color_c0, 1));
    try std.testing.expectEqual(d3d9.D3D_OK, dev.lpVtbl.DrawIndexedPrimitive(dev, .TRIANGLELIST, 0, 0, 3, 0, 1));
    try std.testing.expectEqual(d3d9.D3D_OK, dev.lpVtbl.EndScene(dev));
    try std.testing.expectEqual(d3d9.D3D_OK, dev.lpVtbl.Present(dev, null, null, null, null));

    try std.testing.expectEqual(@as(u64, 2), dev.draw_calls);
    try std.testing.expectEqual(@as(u64, 1), dev.clear_calls);
    try std.testing.expectEqual(@as(u64, 1), dev.present_calls);

    // Verify backbuffer cleared pixel (0xFF112233 -> BGRA: 0x33, 0x22, 0x11, 0xFF)
    const bb_px = dev.swapchain.backbuffer.tex.slice();
    try std.testing.expectEqualSlices(u8, &.{ 0x33, 0x22, 0x11, 0xFF }, bb_px[0..4]);

    // 5. D3DPERF markers
    try std.testing.expectEqual(@as(i32, 0), perfBeginEvent(0xFFFF0000, null));
    try std.testing.expectEqual(@as(i32, 0), perfEndEvent());
    perfSetOptions(1);
    try std.testing.expectEqual(@as(u32, 0), perfGetStatus());
    try std.testing.expectEqual(@as(i32, 0), perfQueryRepeatFrame());
}
