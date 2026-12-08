// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Direct3D 8 COM implementation (IDirect3D8, IDirect3DDevice8, and resource
// wrappers) layered cleanly over Bitters' Direct3D 9 / Vulkan 1.3/1.4 frontend.

const std = @import("std");
const abi = @import("../com/abi.zig");
const dxgi = @import("../dxgi/types.zig");
const d3d9 = @import("../d3d9/types.zig");
const d3d9_dev = @import("../d3d9/device.zig");
const d3d8 = @import("types.zig");

const win_cc = abi.win_cc;
const HResult = abi.HResult;

// ============================================================================
// Exact Windows D3D8 COM Vtable Definitions & Slot Assertions
// ============================================================================

/// Exact 16-slot Windows IDirect3D8 COM vtable (slots 0..15).
pub const IDirect3D8Vtbl = extern struct {
    // IUnknown (0..2)
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    // IDirect3D8 (3..15)
    RegisterSoftwareDevice: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    GetAdapterCount: *const fn (*anyopaque) callconv(win_cc) u32,
    GetAdapterIdentifier: *const fn (*anyopaque, u32, u32, *d3d8.D3DADAPTER_IDENTIFIER8) callconv(win_cc) i32,
    GetAdapterModeCount: *const fn (*anyopaque, u32) callconv(win_cc) u32,
    EnumAdapterModes: *const fn (*anyopaque, u32, u32, *d3d8.D3DDISPLAYMODE8) callconv(win_cc) i32,
    GetAdapterDisplayMode: *const fn (*anyopaque, u32, *d3d8.D3DDISPLAYMODE8) callconv(win_cc) i32,
    CheckDeviceType: *const fn (*anyopaque, u32, d3d9.D3DDEVTYPE, d3d9.D3DFORMAT, d3d9.D3DFORMAT, i32) callconv(win_cc) i32,
    CheckDeviceFormat: *const fn (*anyopaque, u32, d3d9.D3DDEVTYPE, d3d9.D3DFORMAT, u32, d3d9.D3DRESOURCETYPE, d3d9.D3DFORMAT) callconv(win_cc) i32,
    CheckDeviceMultiSampleType: *const fn (*anyopaque, u32, d3d9.D3DDEVTYPE, d3d9.D3DFORMAT, i32, d3d9.D3DMULTISAMPLE_TYPE) callconv(win_cc) i32,
    CheckDepthStencilMatch: *const fn (*anyopaque, u32, d3d9.D3DDEVTYPE, d3d9.D3DFORMAT, d3d9.D3DFORMAT, d3d9.D3DFORMAT) callconv(win_cc) i32,
    GetDeviceCaps: *const fn (*anyopaque, u32, d3d9.D3DDEVTYPE, *d3d8.D3DCAPS8) callconv(win_cc) i32,
    GetAdapterMonitor: *const fn (*anyopaque, u32) callconv(win_cc) ?*anyopaque,
    CreateDevice: *const fn (*anyopaque, u32, d3d9.D3DDEVTYPE, ?*anyopaque, u32, *d3d8.D3DPRESENT_PARAMETERS8, *?*anyopaque) callconv(win_cc) i32,
};

/// Exact 97-slot Windows IDirect3DDevice8 COM vtable (slots 0..96, DeletePatch at slot 96).
pub const IDirect3DDevice8Vtbl = extern struct {
    // IUnknown (0..2)
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    // IDirect3DDevice8 (3..96)
    TestCooperativeLevel: *const fn (*anyopaque) callconv(win_cc) i32,
    GetAvailableTextureMem: *const fn (*anyopaque) callconv(win_cc) u32,
    ResourceManagerDiscardBytes: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    GetDirect3D: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    GetDeviceCaps: *const fn (*anyopaque, *d3d8.D3DCAPS8) callconv(win_cc) i32,
    GetDisplayMode: *const fn (*anyopaque, *d3d8.D3DDISPLAYMODE8) callconv(win_cc) i32,
    GetCreationParameters: *const fn (*anyopaque, *d3d9.D3DDEVICE_CREATION_PARAMETERS) callconv(win_cc) i32,
    SetCursorProperties: *const fn (*anyopaque, u32, u32, ?*anyopaque) callconv(win_cc) i32,
    SetCursorPosition: *const fn (*anyopaque, i32, i32, u32) callconv(win_cc) void,
    ShowCursor: *const fn (*anyopaque, i32) callconv(win_cc) i32,
    CreateAdditionalSwapChain: *const fn (*anyopaque, *d3d8.D3DPRESENT_PARAMETERS8, *?*anyopaque) callconv(win_cc) i32,
    Reset: *const fn (*anyopaque, *d3d8.D3DPRESENT_PARAMETERS8) callconv(win_cc) i32,
    Present: *const fn (*anyopaque, ?*const dxgi.RECT, ?*const dxgi.RECT, ?*anyopaque, ?*const anyopaque) callconv(win_cc) i32,
    GetBackBuffer: *const fn (*anyopaque, u32, u32, *?*anyopaque) callconv(win_cc) i32,
    GetRasterStatus: *const fn (*anyopaque, *d3d9.D3DRASTER_STATUS) callconv(win_cc) i32,
    SetGammaRamp: *const fn (*anyopaque, u32, *const d3d9.D3DGAMMARAMP) callconv(win_cc) void,
    GetGammaRamp: *const fn (*anyopaque, *d3d9.D3DGAMMARAMP) callconv(win_cc) void,
    CreateTexture: *const fn (*anyopaque, u32, u32, u32, u32, d3d9.D3DFORMAT, d3d9.D3DPOOL, *?*anyopaque) callconv(win_cc) i32,
    CreateVolumeTexture: *const fn (*anyopaque, u32, u32, u32, u32, u32, d3d9.D3DFORMAT, d3d9.D3DPOOL, *?*anyopaque) callconv(win_cc) i32,
    CreateCubeTexture: *const fn (*anyopaque, u32, u32, u32, d3d9.D3DFORMAT, d3d9.D3DPOOL, *?*anyopaque) callconv(win_cc) i32,
    CreateVertexBuffer: *const fn (*anyopaque, u32, u32, u32, d3d9.D3DPOOL, *?*anyopaque) callconv(win_cc) i32,
    CreateIndexBuffer: *const fn (*anyopaque, u32, u32, d3d9.D3DFORMAT, d3d9.D3DPOOL, *?*anyopaque) callconv(win_cc) i32,
    CreateRenderTarget: *const fn (*anyopaque, u32, u32, d3d9.D3DFORMAT, d3d9.D3DMULTISAMPLE_TYPE, i32, *?*anyopaque) callconv(win_cc) i32,
    CreateDepthStencilSurface: *const fn (*anyopaque, u32, u32, d3d9.D3DFORMAT, d3d9.D3DMULTISAMPLE_TYPE, *?*anyopaque) callconv(win_cc) i32,
    CreateImageSurface: *const fn (*anyopaque, u32, u32, d3d9.D3DFORMAT, *?*anyopaque) callconv(win_cc) i32,
    CopyRects: *const fn (*anyopaque, ?*anyopaque, ?[*]const dxgi.RECT, u32, ?*anyopaque, ?*const anyopaque) callconv(win_cc) i32,
    UpdateTexture: *const fn (*anyopaque, ?*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    GetFrontBuffer: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    SetRenderTarget: *const fn (*anyopaque, ?*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    GetRenderTarget: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    GetDepthStencilSurface: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    BeginScene: *const fn (*anyopaque) callconv(win_cc) i32,
    EndScene: *const fn (*anyopaque) callconv(win_cc) i32,
    Clear: *const fn (*anyopaque, u32, ?[*]const d3d9.D3DRECT, u32, u32, f32, u32) callconv(win_cc) i32,
    SetTransform: *const fn (*anyopaque, d3d9.D3DTRANSFORMSTATETYPE, *const d3d9.D3DMATRIX) callconv(win_cc) i32,
    GetTransform: *const fn (*anyopaque, d3d9.D3DTRANSFORMSTATETYPE, *d3d9.D3DMATRIX) callconv(win_cc) i32,
    MultiplyTransform: *const fn (*anyopaque, d3d9.D3DTRANSFORMSTATETYPE, *const d3d9.D3DMATRIX) callconv(win_cc) i32,
    SetViewport: *const fn (*anyopaque, *const d3d8.D3DVIEWPORT8) callconv(win_cc) i32,
    GetViewport: *const fn (*anyopaque, *d3d8.D3DVIEWPORT8) callconv(win_cc) i32,
    SetMaterial: *const fn (*anyopaque, *const d3d8.D3DMATERIAL8) callconv(win_cc) i32,
    GetMaterial: *const fn (*anyopaque, *d3d8.D3DMATERIAL8) callconv(win_cc) i32,
    SetLight: *const fn (*anyopaque, u32, *const d3d8.D3DLIGHT8) callconv(win_cc) i32,
    GetLight: *const fn (*anyopaque, u32, *d3d8.D3DLIGHT8) callconv(win_cc) i32,
    LightEnable: *const fn (*anyopaque, u32, i32) callconv(win_cc) i32,
    GetLightEnable: *const fn (*anyopaque, u32, *i32) callconv(win_cc) i32,
    SetClipPlane: *const fn (*anyopaque, u32, *const [4]f32) callconv(win_cc) i32,
    GetClipPlane: *const fn (*anyopaque, u32, *[4]f32) callconv(win_cc) i32,
    SetRenderState: *const fn (*anyopaque, d3d9.D3DRENDERSTATETYPE, u32) callconv(win_cc) i32,
    GetRenderState: *const fn (*anyopaque, d3d9.D3DRENDERSTATETYPE, *u32) callconv(win_cc) i32,
    BeginStateBlock: *const fn (*anyopaque) callconv(win_cc) i32,
    EndStateBlock: *const fn (*anyopaque, *u32) callconv(win_cc) i32,
    ApplyStateBlock: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    CaptureStateBlock: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    DeleteStateBlock: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    CreateStateBlock: *const fn (*anyopaque, u32, *u32) callconv(win_cc) i32,
    SetClipStatus: *const fn (*anyopaque, *const d3d8.D3DCLIPSTATUS8) callconv(win_cc) i32,
    GetClipStatus: *const fn (*anyopaque, *d3d8.D3DCLIPSTATUS8) callconv(win_cc) i32,
    GetTexture: *const fn (*anyopaque, u32, *?*anyopaque) callconv(win_cc) i32,
    SetTexture: *const fn (*anyopaque, u32, ?*anyopaque) callconv(win_cc) i32,
    GetTextureStageState: *const fn (*anyopaque, u32, u32, *u32) callconv(win_cc) i32,
    SetTextureStageState: *const fn (*anyopaque, u32, u32, u32) callconv(win_cc) i32,
    ValidateDevice: *const fn (*anyopaque, *u32) callconv(win_cc) i32,
    GetInfo: *const fn (*anyopaque, u32, ?*anyopaque, u32) callconv(win_cc) i32,
    SetPaletteEntries: *const fn (*anyopaque, u32, ?*const anyopaque) callconv(win_cc) i32,
    GetPaletteEntries: *const fn (*anyopaque, u32, ?*anyopaque) callconv(win_cc) i32,
    SetCurrentTexturePalette: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    GetCurrentTexturePalette: *const fn (*anyopaque, *u32) callconv(win_cc) i32,
    DrawPrimitive: *const fn (*anyopaque, d3d9.D3DPRIMITIVETYPE, u32, u32) callconv(win_cc) i32,
    DrawIndexedPrimitive: *const fn (*anyopaque, d3d9.D3DPRIMITIVETYPE, u32, u32, u32, u32) callconv(win_cc) i32,
    DrawPrimitiveUP: *const fn (*anyopaque, d3d9.D3DPRIMITIVETYPE, u32, ?*const anyopaque, u32) callconv(win_cc) i32,
    DrawIndexedPrimitiveUP: *const fn (*anyopaque, d3d9.D3DPRIMITIVETYPE, u32, u32, u32, ?*const anyopaque, d3d9.D3DFORMAT, ?*const anyopaque, u32) callconv(win_cc) i32,
    ProcessVertices: *const fn (*anyopaque, u32, u32, u32, ?*anyopaque, u32) callconv(win_cc) i32,
    CreateVertexShader: *const fn (*anyopaque, ?[*]const u32, ?[*]const u32, *u32, u32) callconv(win_cc) i32,
    SetVertexShader: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    GetVertexShader: *const fn (*anyopaque, *u32) callconv(win_cc) i32,
    DeleteVertexShader: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    SetVertexShaderConstant: *const fn (*anyopaque, u32, ?*const anyopaque, u32) callconv(win_cc) i32,
    GetVertexShaderConstant: *const fn (*anyopaque, u32, ?*anyopaque, u32) callconv(win_cc) i32,
    GetVertexShaderDeclaration: *const fn (*anyopaque, u32, ?*anyopaque, *u32) callconv(win_cc) i32,
    GetVertexShaderFunction: *const fn (*anyopaque, u32, ?*anyopaque, *u32) callconv(win_cc) i32,
    SetStreamSource: *const fn (*anyopaque, u32, ?*anyopaque, u32) callconv(win_cc) i32,
    GetStreamSource: *const fn (*anyopaque, u32, *?*anyopaque, *u32) callconv(win_cc) i32,
    SetIndices: *const fn (*anyopaque, ?*anyopaque, u32) callconv(win_cc) i32,
    GetIndices: *const fn (*anyopaque, *?*anyopaque, *u32) callconv(win_cc) i32,
    CreatePixelShader: *const fn (*anyopaque, ?[*]const u32, *u32) callconv(win_cc) i32,
    SetPixelShader: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    GetPixelShader: *const fn (*anyopaque, *u32) callconv(win_cc) i32,
    DeletePixelShader: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    SetPixelShaderConstant: *const fn (*anyopaque, u32, ?*const anyopaque, u32) callconv(win_cc) i32,
    GetPixelShaderConstant: *const fn (*anyopaque, u32, ?*anyopaque, u32) callconv(win_cc) i32,
    GetPixelShaderFunction: *const fn (*anyopaque, u32, ?*anyopaque, *u32) callconv(win_cc) i32,
    DrawRectPatch: *const fn (*anyopaque, u32, ?*const f32, ?*const anyopaque) callconv(win_cc) i32,
    DrawTriPatch: *const fn (*anyopaque, u32, ?*const f32, ?*const anyopaque) callconv(win_cc) i32,
    DeletePatch: *const fn (*anyopaque, u32) callconv(win_cc) i32,
};

pub const IDirect3DVertexBuffer8Vtbl = extern struct {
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
    GetDesc: *const fn (*anyopaque, *d3d8.D3DVERTEXBUFFER_DESC8) callconv(win_cc) i32,
};

pub const IDirect3DIndexBuffer8Vtbl = extern struct {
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
    GetDesc: *const fn (*anyopaque, *d3d8.D3DINDEXBUFFER_DESC8) callconv(win_cc) i32,
};

pub const IDirect3DSurface8Vtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetDevice: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    SetPrivateData: *const fn (*anyopaque, *const abi.Guid, ?*const anyopaque, u32, u32) callconv(win_cc) i32,
    GetPrivateData: *const fn (*anyopaque, *const abi.Guid, ?*anyopaque, *u32) callconv(win_cc) i32,
    FreePrivateData: *const fn (*anyopaque, *const abi.Guid) callconv(win_cc) i32,
    GetContainer: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    GetDesc: *const fn (*anyopaque, *d3d8.D3DSURFACE_DESC8) callconv(win_cc) i32,
    LockRect: *const fn (*anyopaque, *d3d8.D3DLOCKED_RECT, ?*const dxgi.RECT, u32) callconv(win_cc) i32,
    UnlockRect: *const fn (*anyopaque) callconv(win_cc) i32,
};

pub const IDirect3DTexture8Vtbl = extern struct {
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
    SetLOD: *const fn (*anyopaque, u32) callconv(win_cc) u32,
    GetLOD: *const fn (*anyopaque) callconv(win_cc) u32,
    GetLevelCount: *const fn (*anyopaque) callconv(win_cc) u32,
    GetLevelDesc: *const fn (*anyopaque, u32, *d3d8.D3DSURFACE_DESC8) callconv(win_cc) i32,
    GetSurfaceLevel: *const fn (*anyopaque, u32, *?*anyopaque) callconv(win_cc) i32,
    LockRect: *const fn (*anyopaque, u32, *d3d8.D3DLOCKED_RECT, ?*const dxgi.RECT, u32) callconv(win_cc) i32,
    UnlockRect: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    AddDirtyRect: *const fn (*anyopaque, ?*const dxgi.RECT) callconv(win_cc) i32,
};

pub const IDirect3DSwapChain8Vtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    Present: *const fn (*anyopaque, ?*const dxgi.RECT, ?*const dxgi.RECT, ?*anyopaque, ?*const anyopaque) callconv(win_cc) i32,
    GetBackBuffer: *const fn (*anyopaque, u32, u32, *?*anyopaque) callconv(win_cc) i32,
};

comptime {
    abi.assertVtableCount(IDirect3D8Vtbl, 16);
    abi.assertVtableSlot(IDirect3D8Vtbl, "GetAdapterCount", 4);
    abi.assertVtableSlot(IDirect3D8Vtbl, "GetAdapterIdentifier", 5);
    abi.assertVtableSlot(IDirect3D8Vtbl, "GetDeviceCaps", 13);
    abi.assertVtableSlot(IDirect3D8Vtbl, "CreateDevice", 15);

    abi.assertVtableCount(IDirect3DDevice8Vtbl, 97);
    abi.assertVtableSlot(IDirect3DDevice8Vtbl, "Reset", 14);
    abi.assertVtableSlot(IDirect3DDevice8Vtbl, "Present", 15);
    abi.assertVtableSlot(IDirect3DDevice8Vtbl, "GetBackBuffer", 16);
    abi.assertVtableSlot(IDirect3DDevice8Vtbl, "CreateTexture", 20);
    abi.assertVtableSlot(IDirect3DDevice8Vtbl, "CreateVertexBuffer", 23);
    abi.assertVtableSlot(IDirect3DDevice8Vtbl, "CreateIndexBuffer", 24);
    abi.assertVtableSlot(IDirect3DDevice8Vtbl, "SetRenderTarget", 31);
    abi.assertVtableSlot(IDirect3DDevice8Vtbl, "BeginScene", 34);
    abi.assertVtableSlot(IDirect3DDevice8Vtbl, "EndScene", 35);
    abi.assertVtableSlot(IDirect3DDevice8Vtbl, "Clear", 36);
    abi.assertVtableSlot(IDirect3DDevice8Vtbl, "SetTransform", 37);
    abi.assertVtableSlot(IDirect3DDevice8Vtbl, "SetViewport", 40);
    abi.assertVtableSlot(IDirect3DDevice8Vtbl, "SetRenderState", 50);
    abi.assertVtableSlot(IDirect3DDevice8Vtbl, "SetTexture", 61);
    abi.assertVtableSlot(IDirect3DDevice8Vtbl, "DrawPrimitive", 70);
    abi.assertVtableSlot(IDirect3DDevice8Vtbl, "DrawIndexedPrimitive", 71);
    abi.assertVtableSlot(IDirect3DDevice8Vtbl, "DrawPrimitiveUP", 72);
    abi.assertVtableSlot(IDirect3DDevice8Vtbl, "DrawIndexedPrimitiveUP", 73);
    abi.assertVtableSlot(IDirect3DDevice8Vtbl, "CreateVertexShader", 75);
    abi.assertVtableSlot(IDirect3DDevice8Vtbl, "SetVertexShader", 76);
    abi.assertVtableSlot(IDirect3DDevice8Vtbl, "SetStreamSource", 83);
    abi.assertVtableSlot(IDirect3DDevice8Vtbl, "SetIndices", 85);
    abi.assertVtableSlot(IDirect3DDevice8Vtbl, "CreatePixelShader", 87);
    abi.assertVtableSlot(IDirect3DDevice8Vtbl, "DeletePatch", 96);

    abi.assertVtableCount(IDirect3DVertexBuffer8Vtbl, 14);
    abi.assertVtableCount(IDirect3DIndexBuffer8Vtbl, 14);
    abi.assertVtableCount(IDirect3DSurface8Vtbl, 11);
    abi.assertVtableCount(IDirect3DTexture8Vtbl, 19);
    abi.assertVtableCount(IDirect3DSwapChain8Vtbl, 5);
}

// ============================================================================
// D3D8 COM Resource Wrappers over D3D9 Objects
// ============================================================================

pub const VertexBuffer8 = extern struct {
    lpVtbl: *const IDirect3DVertexBuffer8Vtbl = &vb8_vtbl,
    refs: abi.ComRefCount = .{},
    parent: ?*Device8 = null,
    inner: *d3d9_dev.VertexBuffer9,

    pub fn wrap(parent: ?*Device8, vb9: *d3d9_dev.VertexBuffer9) ?*VertexBuffer8 {
        const self = std.heap.page_allocator.create(VertexBuffer8) catch return null;
        self.* = .{ .parent = parent, .inner = vb9 };
        return self;
    }
    fn fromOpaque(p: *anyopaque) *VertexBuffer8 {
        return @ptrCast(@alignCast(p));
    }
    fn qi(self_raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (riid.eql(abi.IID.IUnknown) or riid.eql(d3d8.IID.IDirect3DResource8) or riid.eql(d3d8.IID.IDirect3DVertexBuffer8)) {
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
            _ = d3d9_dev.VertexBuffer9.release(self.inner);
            std.heap.page_allocator.destroy(self);
        }
        return rem;
    }
    fn getDevice(self_raw: *anyopaque, out: *?*anyopaque) callconv(win_cc) i32 {
        if (fromOpaque(self_raw).parent) |p| {
            _ = p.refs.addRef();
            out.* = p;
            return d3d9.D3D_OK;
        }
        out.* = null;
        return d3d9.D3DERR_INVALIDCALL;
    }
    fn setPriv(self_raw: *anyopaque, g: *const abi.Guid, d: ?*const anyopaque, s: u32, f: u32) callconv(win_cc) i32 {
        const b = fromOpaque(self_raw).inner;
        return b.lpVtbl.SetPrivateData(b, g, d, s, f);
    }
    fn getPriv(self_raw: *anyopaque, g: *const abi.Guid, d: ?*anyopaque, s: *u32) callconv(win_cc) i32 {
        const b = fromOpaque(self_raw).inner;
        return b.lpVtbl.GetPrivateData(b, g, d, s);
    }
    fn freePriv(self_raw: *anyopaque, g: *const abi.Guid) callconv(win_cc) i32 {
        const b = fromOpaque(self_raw).inner;
        return b.lpVtbl.FreePrivateData(b, g);
    }
    fn setPrio(self_raw: *anyopaque, p: u32) callconv(win_cc) u32 {
        const b = fromOpaque(self_raw).inner;
        return b.lpVtbl.SetPriority(b, p);
    }
    fn getPrio(self_raw: *anyopaque) callconv(win_cc) u32 {
        const b = fromOpaque(self_raw).inner;
        return b.lpVtbl.GetPriority(b);
    }
    fn preLoad(self_raw: *anyopaque) callconv(win_cc) void {
        const b = fromOpaque(self_raw).inner;
        b.lpVtbl.PreLoad(b);
    }
    fn getType(_: *anyopaque) callconv(win_cc) d3d9.D3DRESOURCETYPE {
        return .VERTEXBUFFER;
    }
    fn lock(self_raw: *anyopaque, off: u32, size: u32, ppb: *?*anyopaque, flags: u32) callconv(win_cc) i32 {
        const b = fromOpaque(self_raw).inner;
        return b.lpVtbl.Lock(b, off, size, ppb, flags);
    }
    fn unlock(self_raw: *anyopaque) callconv(win_cc) i32 {
        const b = fromOpaque(self_raw).inner;
        return b.lpVtbl.Unlock(b);
    }
    fn getDesc(self_raw: *anyopaque, out: *d3d8.D3DVERTEXBUFFER_DESC8) callconv(win_cc) i32 {
        const b = fromOpaque(self_raw).inner;
        return b.lpVtbl.GetDesc(b, out);
    }
};

const vb8_vtbl = IDirect3DVertexBuffer8Vtbl{
    .QueryInterface = VertexBuffer8.qi,
    .AddRef = VertexBuffer8.addRef,
    .Release = VertexBuffer8.release,
    .GetDevice = VertexBuffer8.getDevice,
    .SetPrivateData = VertexBuffer8.setPriv,
    .GetPrivateData = VertexBuffer8.getPriv,
    .FreePrivateData = VertexBuffer8.freePriv,
    .SetPriority = VertexBuffer8.setPrio,
    .GetPriority = VertexBuffer8.getPrio,
    .PreLoad = VertexBuffer8.preLoad,
    .GetType = VertexBuffer8.getType,
    .Lock = VertexBuffer8.lock,
    .Unlock = VertexBuffer8.unlock,
    .GetDesc = VertexBuffer8.getDesc,
};

pub const IndexBuffer8 = extern struct {
    lpVtbl: *const IDirect3DIndexBuffer8Vtbl = &ib8_vtbl,
    refs: abi.ComRefCount = .{},
    parent: ?*Device8 = null,
    inner: *d3d9_dev.IndexBuffer9,

    pub fn wrap(parent: ?*Device8, ib9: *d3d9_dev.IndexBuffer9) ?*IndexBuffer8 {
        const self = std.heap.page_allocator.create(IndexBuffer8) catch return null;
        self.* = .{ .parent = parent, .inner = ib9 };
        return self;
    }
    fn fromOpaque(p: *anyopaque) *IndexBuffer8 {
        return @ptrCast(@alignCast(p));
    }
    fn qi(self_raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (riid.eql(abi.IID.IUnknown) or riid.eql(d3d8.IID.IDirect3DResource8) or riid.eql(d3d8.IID.IDirect3DIndexBuffer8)) {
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
            _ = d3d9_dev.IndexBuffer9.release(self.inner);
            std.heap.page_allocator.destroy(self);
        }
        return rem;
    }
    fn getDevice(self_raw: *anyopaque, out: *?*anyopaque) callconv(win_cc) i32 {
        if (fromOpaque(self_raw).parent) |p| {
            _ = p.refs.addRef();
            out.* = p;
            return d3d9.D3D_OK;
        }
        out.* = null;
        return d3d9.D3DERR_INVALIDCALL;
    }
    fn setPriv(self_raw: *anyopaque, g: *const abi.Guid, d: ?*const anyopaque, s: u32, f: u32) callconv(win_cc) i32 {
        const b = fromOpaque(self_raw).inner;
        return b.lpVtbl.SetPrivateData(b, g, d, s, f);
    }
    fn getPriv(self_raw: *anyopaque, g: *const abi.Guid, d: ?*anyopaque, s: *u32) callconv(win_cc) i32 {
        const b = fromOpaque(self_raw).inner;
        return b.lpVtbl.GetPrivateData(b, g, d, s);
    }
    fn freePriv(self_raw: *anyopaque, g: *const abi.Guid) callconv(win_cc) i32 {
        const b = fromOpaque(self_raw).inner;
        return b.lpVtbl.FreePrivateData(b, g);
    }
    fn setPrio(self_raw: *anyopaque, p: u32) callconv(win_cc) u32 {
        const b = fromOpaque(self_raw).inner;
        return b.lpVtbl.SetPriority(b, p);
    }
    fn getPrio(self_raw: *anyopaque) callconv(win_cc) u32 {
        const b = fromOpaque(self_raw).inner;
        return b.lpVtbl.GetPriority(b);
    }
    fn preLoad(self_raw: *anyopaque) callconv(win_cc) void {
        const b = fromOpaque(self_raw).inner;
        b.lpVtbl.PreLoad(b);
    }
    fn getType(_: *anyopaque) callconv(win_cc) d3d9.D3DRESOURCETYPE {
        return .INDEXBUFFER;
    }
    fn lock(self_raw: *anyopaque, off: u32, size: u32, ppb: *?*anyopaque, flags: u32) callconv(win_cc) i32 {
        const b = fromOpaque(self_raw).inner;
        return b.lpVtbl.Lock(b, off, size, ppb, flags);
    }
    fn unlock(self_raw: *anyopaque) callconv(win_cc) i32 {
        const b = fromOpaque(self_raw).inner;
        return b.lpVtbl.Unlock(b);
    }
    fn getDesc(self_raw: *anyopaque, out: *d3d8.D3DINDEXBUFFER_DESC8) callconv(win_cc) i32 {
        const b = fromOpaque(self_raw).inner;
        return b.lpVtbl.GetDesc(b, out);
    }
};

const ib8_vtbl = IDirect3DIndexBuffer8Vtbl{
    .QueryInterface = IndexBuffer8.qi,
    .AddRef = IndexBuffer8.addRef,
    .Release = IndexBuffer8.release,
    .GetDevice = IndexBuffer8.getDevice,
    .SetPrivateData = IndexBuffer8.setPriv,
    .GetPrivateData = IndexBuffer8.getPriv,
    .FreePrivateData = IndexBuffer8.freePriv,
    .SetPriority = IndexBuffer8.setPrio,
    .GetPriority = IndexBuffer8.getPrio,
    .PreLoad = IndexBuffer8.preLoad,
    .GetType = IndexBuffer8.getType,
    .Lock = IndexBuffer8.lock,
    .Unlock = IndexBuffer8.unlock,
    .GetDesc = IndexBuffer8.getDesc,
};

pub const Surface8 = extern struct {
    lpVtbl: *const IDirect3DSurface8Vtbl = &surf8_vtbl,
    refs: abi.ComRefCount = .{},
    parent: ?*Device8 = null,
    inner: *d3d9_dev.Surface9,

    pub fn wrap(parent: ?*Device8, s9: *d3d9_dev.Surface9) ?*Surface8 {
        const self = std.heap.page_allocator.create(Surface8) catch return null;
        self.* = .{ .parent = parent, .inner = s9 };
        return self;
    }
    fn fromOpaque(p: *anyopaque) *Surface8 {
        return @ptrCast(@alignCast(p));
    }
    fn qi(self_raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (riid.eql(abi.IID.IUnknown) or riid.eql(d3d8.IID.IDirect3DSurface8)) {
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
            _ = d3d9_dev.Surface9.release(self.inner);
            std.heap.page_allocator.destroy(self);
        }
        return rem;
    }
    fn getDevice(self_raw: *anyopaque, out: *?*anyopaque) callconv(win_cc) i32 {
        if (fromOpaque(self_raw).parent) |p| {
            _ = p.refs.addRef();
            out.* = p;
            return d3d9.D3D_OK;
        }
        out.* = null;
        return d3d9.D3DERR_INVALIDCALL;
    }
    fn setPriv(self_raw: *anyopaque, g: *const abi.Guid, d: ?*const anyopaque, s: u32, f: u32) callconv(win_cc) i32 {
        const surf = fromOpaque(self_raw).inner;
        return surf.lpVtbl.SetPrivateData(surf, g, d, s, f);
    }
    fn getPriv(self_raw: *anyopaque, g: *const abi.Guid, d: ?*anyopaque, s: *u32) callconv(win_cc) i32 {
        const surf = fromOpaque(self_raw).inner;
        return surf.lpVtbl.GetPrivateData(surf, g, d, s);
    }
    fn freePriv(self_raw: *anyopaque, g: *const abi.Guid) callconv(win_cc) i32 {
        const surf = fromOpaque(self_raw).inner;
        return surf.lpVtbl.FreePrivateData(surf, g);
    }
    fn getContainer(_: *anyopaque, _: *const abi.Guid, out: *?*anyopaque) callconv(win_cc) i32 {
        out.* = null;
        return HResult.E_NOINTERFACE;
    }
    fn getDesc(self_raw: *anyopaque, out: *d3d8.D3DSURFACE_DESC8) callconv(win_cc) i32 {
        const surf = fromOpaque(self_raw).inner;
        var d9 = d3d9.D3DSURFACE_DESC{};
        const hr = surf.lpVtbl.GetDesc(surf, &d9);
        out.* = d3d8.D3DSURFACE_DESC8.fromD3D9(d9);
        return hr;
    }
    fn lockRect(self_raw: *anyopaque, lrect: *d3d8.D3DLOCKED_RECT, rect: ?*const dxgi.RECT, flags: u32) callconv(win_cc) i32 {
        const surf = fromOpaque(self_raw).inner;
        return surf.lpVtbl.LockRect(surf, lrect, rect, flags);
    }
    fn unlockRect(self_raw: *anyopaque) callconv(win_cc) i32 {
        const surf = fromOpaque(self_raw).inner;
        return surf.lpVtbl.UnlockRect(surf);
    }
};

const surf8_vtbl = IDirect3DSurface8Vtbl{
    .QueryInterface = Surface8.qi,
    .AddRef = Surface8.addRef,
    .Release = Surface8.release,
    .GetDevice = Surface8.getDevice,
    .SetPrivateData = Surface8.setPriv,
    .GetPrivateData = Surface8.getPriv,
    .FreePrivateData = Surface8.freePriv,
    .GetContainer = Surface8.getContainer,
    .GetDesc = Surface8.getDesc,
    .LockRect = Surface8.lockRect,
    .UnlockRect = Surface8.unlockRect,
};

pub const Texture8 = extern struct {
    lpVtbl: *const IDirect3DTexture8Vtbl = &tex8_vtbl,
    refs: abi.ComRefCount = .{},
    parent: ?*Device8 = null,
    inner: *d3d9_dev.Texture9,

    pub fn wrap(parent: ?*Device8, t9: *d3d9_dev.Texture9) ?*Texture8 {
        const self = std.heap.page_allocator.create(Texture8) catch return null;
        self.* = .{ .parent = parent, .inner = t9 };
        return self;
    }
    fn fromOpaque(p: *anyopaque) *Texture8 {
        return @ptrCast(@alignCast(p));
    }
    fn qi(self_raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (riid.eql(abi.IID.IUnknown) or
            riid.eql(d3d8.IID.IDirect3DResource8) or
            riid.eql(d3d8.IID.IDirect3DBaseTexture8) or
            riid.eql(d3d8.IID.IDirect3DTexture8))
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
            _ = d3d9_dev.Texture9.release(self.inner);
            std.heap.page_allocator.destroy(self);
        }
        return rem;
    }
    fn getDevice(self_raw: *anyopaque, out: *?*anyopaque) callconv(win_cc) i32 {
        if (fromOpaque(self_raw).parent) |p| {
            _ = p.refs.addRef();
            out.* = p;
            return d3d9.D3D_OK;
        }
        out.* = null;
        return d3d9.D3DERR_INVALIDCALL;
    }
    fn setPriv(self_raw: *anyopaque, g: *const abi.Guid, d: ?*const anyopaque, s: u32, f: u32) callconv(win_cc) i32 {
        const t = fromOpaque(self_raw).inner;
        return t.lpVtbl.SetPrivateData(t, g, d, s, f);
    }
    fn getPriv(self_raw: *anyopaque, g: *const abi.Guid, d: ?*anyopaque, s: *u32) callconv(win_cc) i32 {
        const t = fromOpaque(self_raw).inner;
        return t.lpVtbl.GetPrivateData(t, g, d, s);
    }
    fn freePriv(self_raw: *anyopaque, g: *const abi.Guid) callconv(win_cc) i32 {
        const t = fromOpaque(self_raw).inner;
        return t.lpVtbl.FreePrivateData(t, g);
    }
    fn setPrio(self_raw: *anyopaque, p: u32) callconv(win_cc) u32 {
        const t = fromOpaque(self_raw).inner;
        return t.lpVtbl.SetPriority(t, p);
    }
    fn getPrio(self_raw: *anyopaque) callconv(win_cc) u32 {
        const t = fromOpaque(self_raw).inner;
        return t.lpVtbl.GetPriority(t);
    }
    fn preLoad(self_raw: *anyopaque) callconv(win_cc) void {
        const t = fromOpaque(self_raw).inner;
        t.lpVtbl.PreLoad(t);
    }
    fn getType(_: *anyopaque) callconv(win_cc) d3d9.D3DRESOURCETYPE {
        return .TEXTURE;
    }
    fn setLod(self_raw: *anyopaque, l: u32) callconv(win_cc) u32 {
        const t = fromOpaque(self_raw).inner;
        return t.lpVtbl.SetLOD(t, l);
    }
    fn getLod(self_raw: *anyopaque) callconv(win_cc) u32 {
        const t = fromOpaque(self_raw).inner;
        return t.lpVtbl.GetLOD(t);
    }
    fn getLevelCount(self_raw: *anyopaque) callconv(win_cc) u32 {
        const t = fromOpaque(self_raw).inner;
        return t.lpVtbl.GetLevelCount(t);
    }
    fn getLevelDesc(self_raw: *anyopaque, level: u32, out: *d3d8.D3DSURFACE_DESC8) callconv(win_cc) i32 {
        const t = fromOpaque(self_raw).inner;
        var d9 = d3d9.D3DSURFACE_DESC{};
        const hr = t.lpVtbl.GetLevelDesc(t, level, &d9);
        out.* = d3d8.D3DSURFACE_DESC8.fromD3D9(d9);
        return hr;
    }
    fn getSurfaceLevel(self_raw: *anyopaque, level: u32, out: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        var s9_raw: ?*anyopaque = null;
        const hr = self.inner.lpVtbl.GetSurfaceLevel(self.inner, level, &s9_raw);
        if (HResult.failed(hr) or s9_raw == null) {
            out.* = null;
            return hr;
        }
        const s9: *d3d9_dev.Surface9 = @ptrCast(@alignCast(s9_raw.?));
        const s8 = Surface8.wrap(self.parent, s9) orelse {
            _ = d3d9_dev.Surface9.release(s9);
            out.* = null;
            return HResult.E_OUTOFMEMORY;
        };
        out.* = s8;
        return d3d9.D3D_OK;
    }
    fn lockRect(self_raw: *anyopaque, level: u32, lrect: *d3d8.D3DLOCKED_RECT, rect: ?*const dxgi.RECT, flags: u32) callconv(win_cc) i32 {
        const t = fromOpaque(self_raw).inner;
        return t.lpVtbl.LockRect(t, level, lrect, rect, flags);
    }
    fn unlockRect(self_raw: *anyopaque, level: u32) callconv(win_cc) i32 {
        const t = fromOpaque(self_raw).inner;
        return t.lpVtbl.UnlockRect(t, level);
    }
    fn addDirtyRect(self_raw: *anyopaque, r: ?*const dxgi.RECT) callconv(win_cc) i32 {
        const t = fromOpaque(self_raw).inner;
        return t.lpVtbl.AddDirtyRect(t, r);
    }
};

const tex8_vtbl = IDirect3DTexture8Vtbl{
    .QueryInterface = Texture8.qi,
    .AddRef = Texture8.addRef,
    .Release = Texture8.release,
    .GetDevice = Texture8.getDevice,
    .SetPrivateData = Texture8.setPriv,
    .GetPrivateData = Texture8.getPriv,
    .FreePrivateData = Texture8.freePriv,
    .SetPriority = Texture8.setPrio,
    .GetPriority = Texture8.getPrio,
    .PreLoad = Texture8.preLoad,
    .GetType = Texture8.getType,
    .SetLOD = Texture8.setLod,
    .GetLOD = Texture8.getLod,
    .GetLevelCount = Texture8.getLevelCount,
    .GetLevelDesc = Texture8.getLevelDesc,
    .GetSurfaceLevel = Texture8.getSurfaceLevel,
    .LockRect = Texture8.lockRect,
    .UnlockRect = Texture8.unlockRect,
    .AddDirtyRect = Texture8.addDirtyRect,
};

pub const SwapChain8 = extern struct {
    lpVtbl: *const IDirect3DSwapChain8Vtbl = &sc8_vtbl,
    refs: abi.ComRefCount = .{},
    parent: ?*Device8 = null,
    inner: *d3d9_dev.SwapChain9,

    pub fn wrap(parent: ?*Device8, sc9: *d3d9_dev.SwapChain9) ?*SwapChain8 {
        const self = std.heap.page_allocator.create(SwapChain8) catch return null;
        self.* = .{ .parent = parent, .inner = sc9 };
        return self;
    }
    fn fromOpaque(p: *anyopaque) *SwapChain8 {
        return @ptrCast(@alignCast(p));
    }
    fn qi(self_raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (riid.eql(abi.IID.IUnknown) or riid.eql(d3d8.IID.IDirect3DSwapChain8)) {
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
            _ = d3d9_dev.SwapChain9.release(self.inner);
            std.heap.page_allocator.destroy(self);
        }
        return rem;
    }
    fn present(self_raw: *anyopaque, s: ?*const dxgi.RECT, d: ?*const dxgi.RECT, w: ?*anyopaque, r: ?*const anyopaque) callconv(win_cc) i32 {
        const sc = fromOpaque(self_raw).inner;
        return sc.lpVtbl.Present(sc, s, d, w, r, 0);
    }
    fn getBackBuffer(self_raw: *anyopaque, idx: u32, bb_type: u32, out: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        var s9_raw: ?*anyopaque = null;
        const hr = self.inner.lpVtbl.GetBackBuffer(self.inner, idx, bb_type, &s9_raw);
        if (HResult.failed(hr) or s9_raw == null) {
            out.* = null;
            return hr;
        }
        const s9: *d3d9_dev.Surface9 = @ptrCast(@alignCast(s9_raw.?));
        const s8 = Surface8.wrap(self.parent, s9) orelse {
            _ = d3d9_dev.Surface9.release(s9);
            out.* = null;
            return HResult.E_OUTOFMEMORY;
        };
        out.* = s8;
        return d3d9.D3D_OK;
    }
};

const sc8_vtbl = IDirect3DSwapChain8Vtbl{
    .QueryInterface = SwapChain8.qi,
    .AddRef = SwapChain8.addRef,
    .Release = SwapChain8.release,
    .Present = SwapChain8.present,
    .GetBackBuffer = SwapChain8.getBackBuffer,
};

// ============================================================================
// Device8 (IDirect3DDevice8) delegating to Bitters' d3d9.Device9
// ============================================================================

const SHADER_HANDLE_BASE: u32 = 0x8000_0001;
const MAX_SHADERS: usize = 64;

pub const Device8 = extern struct {
    lpVtbl: *const IDirect3DDevice8Vtbl = &device8_vtbl,
    refs: abi.ComRefCount = .{},
    parent_d3d8: ?*Direct3D8 = null,
    inner: *d3d9_dev.Device9,
    base_vertex_index: u32 = 0,
    current_vs_handle: u32 = d3d9.D3DFVF.XYZ | d3d9.D3DFVF.DIFFUSE,
    current_ps_handle: u32 = 0,
    next_stateblock_token: u32 = 1,
    bound_streams: [16]?*VertexBuffer8 = @splat(null),
    bound_strides: [16]u32 = @splat(0),
    bound_ib: ?*IndexBuffer8 = null,
    bound_textures: [8]?*Texture8 = @splat(null),
    vs_table: [MAX_SHADERS]?*d3d9_dev.Shader9 = @splat(null),
    ps_table: [MAX_SHADERS]?*d3d9_dev.Shader9 = @splat(null),

    pub fn create(parent: ?*Direct3D8, dev9: *d3d9_dev.Device9) ?*Device8 {
        const self = std.heap.page_allocator.create(Device8) catch return null;
        self.* = .{
            .parent_d3d8 = parent,
            .inner = dev9,
        };
        if (parent) |p| _ = p.refs.addRef();
        return self;
    }

    fn fromOpaque(p: *anyopaque) *Device8 {
        return @ptrCast(@alignCast(p));
    }

    fn qi(self_raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (riid.eql(abi.IID.IUnknown) or riid.eql(d3d8.IID.IDirect3DDevice8)) {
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
            for (&self.bound_streams) |*s| {
                if (s.*) |vb| _ = VertexBuffer8.release(vb);
                s.* = null;
            }
            if (self.bound_ib) |ib| _ = IndexBuffer8.release(ib);
            for (&self.bound_textures) |*t| {
                if (t.*) |tx| _ = Texture8.release(tx);
                t.* = null;
            }
            for (&self.vs_table) |*s| {
                if (s.*) |sh| _ = d3d9_dev.Shader9.release(sh);
                s.* = null;
            }
            for (&self.ps_table) |*s| {
                if (s.*) |sh| _ = d3d9_dev.Shader9.release(sh);
                s.* = null;
            }
            _ = d3d9_dev.Device9.release(self.inner);
            if (self.parent_d3d8) |p| _ = Direct3D8.release(p);
            std.heap.page_allocator.destroy(self);
        }
        return rem;
    }

    fn testCooperativeLevel(self_raw: *anyopaque) callconv(win_cc) i32 {
        const d9 = fromOpaque(self_raw).inner;
        return d9.lpVtbl.TestCooperativeLevel(d9);
    }
    fn getAvailableTextureMem(self_raw: *anyopaque) callconv(win_cc) u32 {
        const d9 = fromOpaque(self_raw).inner;
        return d9.lpVtbl.GetAvailableTextureMem(d9);
    }
    fn resourceManagerDiscardBytes(self_raw: *anyopaque, _: u32) callconv(win_cc) i32 {
        const d9 = fromOpaque(self_raw).inner;
        return d9.lpVtbl.EvictManagedResources(d9);
    }
    fn getDirect3D(self_raw: *anyopaque, out: *?*anyopaque) callconv(win_cc) i32 {
        if (fromOpaque(self_raw).parent_d3d8) |p| {
            _ = p.refs.addRef();
            out.* = p;
            return d3d9.D3D_OK;
        }
        out.* = null;
        return d3d9.D3DERR_INVALIDCALL;
    }
    fn getDeviceCaps(self_raw: *anyopaque, caps: *d3d8.D3DCAPS8) callconv(win_cc) i32 {
        const d9 = fromOpaque(self_raw).inner;
        var c9 = d3d9.D3DCAPS9{};
        const hr = d9.lpVtbl.GetDeviceCaps(d9, &c9);
        caps.* = d3d8.D3DCAPS8.fromD3D9(c9);
        return hr;
    }
    fn getDisplayMode(self_raw: *anyopaque, mode: *d3d8.D3DDISPLAYMODE8) callconv(win_cc) i32 {
        const d9 = fromOpaque(self_raw).inner;
        return d9.lpVtbl.GetDisplayMode(d9, 0, mode);
    }
    fn getCreationParameters(self_raw: *anyopaque, out: *d3d9.D3DDEVICE_CREATION_PARAMETERS) callconv(win_cc) i32 {
        const d9 = fromOpaque(self_raw).inner;
        return d9.lpVtbl.GetCreationParameters(d9, out);
    }
    fn setCursorProperties(self_raw: *anyopaque, x: u32, y: u32, surf_raw: ?*anyopaque) callconv(win_cc) i32 {
        const d9 = fromOpaque(self_raw).inner;
        const s9: ?*anyopaque = if (surf_raw) |p| @as(*Surface8, @ptrCast(@alignCast(p))).inner else null;
        return d9.lpVtbl.SetCursorProperties(d9, x, y, s9);
    }
    fn setCursorPosition(self_raw: *anyopaque, x: i32, y: i32, flags: u32) callconv(win_cc) void {
        const d9 = fromOpaque(self_raw).inner;
        d9.lpVtbl.SetCursorPosition(d9, x, y, flags);
    }
    fn showCursor(self_raw: *anyopaque, show: i32) callconv(win_cc) i32 {
        const d9 = fromOpaque(self_raw).inner;
        return d9.lpVtbl.ShowCursor(d9, show);
    }
    fn createAdditionalSwapChain(self_raw: *anyopaque, pp8: *d3d8.D3DPRESENT_PARAMETERS8, out: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        var pp9 = pp8.toD3D9();
        var sc9_raw: ?*anyopaque = null;
        const hr = self.inner.lpVtbl.CreateAdditionalSwapChain(self.inner, &pp9, &sc9_raw);
        if (HResult.failed(hr) or sc9_raw == null) {
            out.* = null;
            return hr;
        }
        const sc9: *d3d9_dev.SwapChain9 = @ptrCast(@alignCast(sc9_raw.?));
        const sc8 = SwapChain8.wrap(self, sc9) orelse {
            _ = d3d9_dev.SwapChain9.release(sc9);
            out.* = null;
            return HResult.E_OUTOFMEMORY;
        };
        out.* = sc8;
        return d3d9.D3D_OK;
    }
    fn reset(self_raw: *anyopaque, pp8: *d3d8.D3DPRESENT_PARAMETERS8) callconv(win_cc) i32 {
        const d9 = fromOpaque(self_raw).inner;
        var pp9 = pp8.toD3D9();
        return d9.lpVtbl.Reset(d9, &pp9);
    }
    fn present(self_raw: *anyopaque, s: ?*const dxgi.RECT, d: ?*const dxgi.RECT, w: ?*anyopaque, r: ?*const anyopaque) callconv(win_cc) i32 {
        const d9 = fromOpaque(self_raw).inner;
        return d9.lpVtbl.Present(d9, s, d, w, r);
    }
    fn getBackBuffer(self_raw: *anyopaque, idx: u32, bb_type: u32, out: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        var s9_raw: ?*anyopaque = null;
        const hr = self.inner.lpVtbl.GetBackBuffer(self.inner, 0, idx, bb_type, &s9_raw);
        if (HResult.failed(hr) or s9_raw == null) {
            out.* = null;
            return hr;
        }
        const s9: *d3d9_dev.Surface9 = @ptrCast(@alignCast(s9_raw.?));
        const s8 = Surface8.wrap(self, s9) orelse {
            _ = d3d9_dev.Surface9.release(s9);
            out.* = null;
            return HResult.E_OUTOFMEMORY;
        };
        out.* = s8;
        return d3d9.D3D_OK;
    }
    fn getRasterStatus(self_raw: *anyopaque, out: *d3d9.D3DRASTER_STATUS) callconv(win_cc) i32 {
        const d9 = fromOpaque(self_raw).inner;
        return d9.lpVtbl.GetRasterStatus(d9, 0, out);
    }
    fn setGammaRamp(self_raw: *anyopaque, flags: u32, ramp: *const d3d9.D3DGAMMARAMP) callconv(win_cc) void {
        const d9 = fromOpaque(self_raw).inner;
        d9.lpVtbl.SetGammaRamp(d9, 0, flags, ramp);
    }
    fn getGammaRamp(self_raw: *anyopaque, ramp: *d3d9.D3DGAMMARAMP) callconv(win_cc) void {
        const d9 = fromOpaque(self_raw).inner;
        d9.lpVtbl.GetGammaRamp(d9, 0, ramp);
    }
    fn createTexture(self_raw: *anyopaque, w: u32, h: u32, levels: u32, usage: u32, fmt: d3d9.D3DFORMAT, pool: d3d9.D3DPOOL, out: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        var t9_raw: ?*anyopaque = null;
        const hr = self.inner.lpVtbl.CreateTexture(self.inner, w, h, levels, usage, fmt, pool, &t9_raw, null);
        if (HResult.failed(hr) or t9_raw == null) {
            out.* = null;
            return hr;
        }
        const t9: *d3d9_dev.Texture9 = @ptrCast(@alignCast(t9_raw.?));
        const t8 = Texture8.wrap(self, t9) orelse {
            _ = d3d9_dev.Texture9.release(t9);
            out.* = null;
            return HResult.E_OUTOFMEMORY;
        };
        out.* = t8;
        return d3d9.D3D_OK;
    }
    fn createVolumeTexture(_: *anyopaque, _: u32, _: u32, _: u32, _: u32, _: u32, _: d3d9.D3DFORMAT, _: d3d9.D3DPOOL, out: *?*anyopaque) callconv(win_cc) i32 {
        out.* = null;
        return HResult.E_NOTIMPL;
    }
    fn createCubeTexture(self_raw: *anyopaque, edge: u32, levels: u32, usage: u32, fmt: d3d9.D3DFORMAT, pool: d3d9.D3DPOOL, out: *?*anyopaque) callconv(win_cc) i32 {
        return createTexture(self_raw, edge, edge, levels, usage, fmt, pool, out);
    }
    fn createVertexBuffer(self_raw: *anyopaque, len: u32, usage: u32, fvf: u32, pool: d3d9.D3DPOOL, out: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        var vb9_raw: ?*anyopaque = null;
        const hr = self.inner.lpVtbl.CreateVertexBuffer(self.inner, len, usage, fvf, pool, &vb9_raw, null);
        if (HResult.failed(hr) or vb9_raw == null) {
            out.* = null;
            return hr;
        }
        const vb9: *d3d9_dev.VertexBuffer9 = @ptrCast(@alignCast(vb9_raw.?));
        const vb8 = VertexBuffer8.wrap(self, vb9) orelse {
            _ = d3d9_dev.VertexBuffer9.release(vb9);
            out.* = null;
            return HResult.E_OUTOFMEMORY;
        };
        out.* = vb8;
        return d3d9.D3D_OK;
    }
    fn createIndexBuffer(self_raw: *anyopaque, len: u32, usage: u32, fmt: d3d9.D3DFORMAT, pool: d3d9.D3DPOOL, out: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        var ib9_raw: ?*anyopaque = null;
        const hr = self.inner.lpVtbl.CreateIndexBuffer(self.inner, len, usage, fmt, pool, &ib9_raw, null);
        if (HResult.failed(hr) or ib9_raw == null) {
            out.* = null;
            return hr;
        }
        const ib9: *d3d9_dev.IndexBuffer9 = @ptrCast(@alignCast(ib9_raw.?));
        const ib8 = IndexBuffer8.wrap(self, ib9) orelse {
            _ = d3d9_dev.IndexBuffer9.release(ib9);
            out.* = null;
            return HResult.E_OUTOFMEMORY;
        };
        out.* = ib8;
        return d3d9.D3D_OK;
    }
    fn createRenderTarget(self_raw: *anyopaque, w: u32, h: u32, fmt: d3d9.D3DFORMAT, ms: d3d9.D3DMULTISAMPLE_TYPE, lockable: i32, out: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        var s9_raw: ?*anyopaque = null;
        const hr = self.inner.lpVtbl.CreateRenderTarget(self.inner, w, h, fmt, ms, 0, lockable, &s9_raw, null);
        if (HResult.failed(hr) or s9_raw == null) {
            out.* = null;
            return hr;
        }
        const s9: *d3d9_dev.Surface9 = @ptrCast(@alignCast(s9_raw.?));
        const s8 = Surface8.wrap(self, s9) orelse {
            _ = d3d9_dev.Surface9.release(s9);
            out.* = null;
            return HResult.E_OUTOFMEMORY;
        };
        out.* = s8;
        return d3d9.D3D_OK;
    }
    fn createDepthStencilSurface(self_raw: *anyopaque, w: u32, h: u32, fmt: d3d9.D3DFORMAT, ms: d3d9.D3DMULTISAMPLE_TYPE, out: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        var s9_raw: ?*anyopaque = null;
        const hr = self.inner.lpVtbl.CreateDepthStencilSurface(self.inner, w, h, fmt, ms, 0, 1, &s9_raw, null);
        if (HResult.failed(hr) or s9_raw == null) {
            out.* = null;
            return hr;
        }
        const s9: *d3d9_dev.Surface9 = @ptrCast(@alignCast(s9_raw.?));
        const s8 = Surface8.wrap(self, s9) orelse {
            _ = d3d9_dev.Surface9.release(s9);
            out.* = null;
            return HResult.E_OUTOFMEMORY;
        };
        out.* = s8;
        return d3d9.D3D_OK;
    }
    fn createImageSurface(self_raw: *anyopaque, w: u32, h: u32, fmt: d3d9.D3DFORMAT, out: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        var s9_raw: ?*anyopaque = null;
        const hr = self.inner.lpVtbl.CreateOffscreenPlainSurface(self.inner, w, h, fmt, .SYSTEMMEM, &s9_raw, null);
        if (HResult.failed(hr) or s9_raw == null) {
            out.* = null;
            return hr;
        }
        const s9: *d3d9_dev.Surface9 = @ptrCast(@alignCast(s9_raw.?));
        const s8 = Surface8.wrap(self, s9) orelse {
            _ = d3d9_dev.Surface9.release(s9);
            out.* = null;
            return HResult.E_OUTOFMEMORY;
        };
        out.* = s8;
        return d3d9.D3D_OK;
    }
    fn copyRects(self_raw: *anyopaque, src_raw: ?*anyopaque, _: ?[*]const dxgi.RECT, _: u32, dst_raw: ?*anyopaque, _: ?*const anyopaque) callconv(win_cc) i32 {
        const d9 = fromOpaque(self_raw).inner;
        const sp = src_raw orelse return d3d9.D3DERR_INVALIDCALL;
        const dp = dst_raw orelse return d3d9.D3DERR_INVALIDCALL;
        const s8: *Surface8 = @ptrCast(@alignCast(sp));
        const d8: *Surface8 = @ptrCast(@alignCast(dp));
        return d9.lpVtbl.UpdateSurface(d9, s8.inner, null, d8.inner, null);
    }
    fn updateTexture(self_raw: *anyopaque, src_raw: ?*anyopaque, dst_raw: ?*anyopaque) callconv(win_cc) i32 {
        const d9 = fromOpaque(self_raw).inner;
        const sp = src_raw orelse return d3d9.D3DERR_INVALIDCALL;
        const dp = dst_raw orelse return d3d9.D3DERR_INVALIDCALL;
        const s8: *Texture8 = @ptrCast(@alignCast(sp));
        const d8: *Texture8 = @ptrCast(@alignCast(dp));
        return d9.lpVtbl.UpdateTexture(d9, s8.inner, d8.inner);
    }
    fn getFrontBuffer(self_raw: *anyopaque, dst_raw: ?*anyopaque) callconv(win_cc) i32 {
        const d9 = fromOpaque(self_raw).inner;
        const dp = dst_raw orelse return d3d9.D3DERR_INVALIDCALL;
        const d8: *Surface8 = @ptrCast(@alignCast(dp));
        return d9.lpVtbl.GetFrontBufferData(d9, 0, d8.inner);
    }
    fn setRenderTarget(self_raw: *anyopaque, rt_raw: ?*anyopaque, ds_raw: ?*anyopaque) callconv(win_cc) i32 {
        const d9 = fromOpaque(self_raw).inner;
        if (rt_raw) |rp| {
            const s8: *Surface8 = @ptrCast(@alignCast(rp));
            const hr = d9.lpVtbl.SetRenderTarget(d9, 0, s8.inner);
            if (HResult.failed(hr)) return hr;
        }
        const ds9: ?*anyopaque = if (ds_raw) |dp| @as(*Surface8, @ptrCast(@alignCast(dp))).inner else null;
        return d9.lpVtbl.SetDepthStencilSurface(d9, ds9);
    }
    fn getRenderTarget(self_raw: *anyopaque, out: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        var s9_raw: ?*anyopaque = null;
        const hr = self.inner.lpVtbl.GetRenderTarget(self.inner, 0, &s9_raw);
        if (HResult.failed(hr) or s9_raw == null) {
            out.* = null;
            return hr;
        }
        const s9: *d3d9_dev.Surface9 = @ptrCast(@alignCast(s9_raw.?));
        const s8 = Surface8.wrap(self, s9) orelse {
            _ = d3d9_dev.Surface9.release(s9);
            out.* = null;
            return HResult.E_OUTOFMEMORY;
        };
        out.* = s8;
        return d3d9.D3D_OK;
    }
    fn getDepthStencilSurface(self_raw: *anyopaque, out: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        var s9_raw: ?*anyopaque = null;
        const hr = self.inner.lpVtbl.GetDepthStencilSurface(self.inner, &s9_raw);
        if (HResult.failed(hr) or s9_raw == null) {
            out.* = null;
            return hr;
        }
        const s9: *d3d9_dev.Surface9 = @ptrCast(@alignCast(s9_raw.?));
        const s8 = Surface8.wrap(self, s9) orelse {
            _ = d3d9_dev.Surface9.release(s9);
            out.* = null;
            return HResult.E_OUTOFMEMORY;
        };
        out.* = s8;
        return d3d9.D3D_OK;
    }
    fn beginScene(self_raw: *anyopaque) callconv(win_cc) i32 {
        const d9 = fromOpaque(self_raw).inner;
        return d9.lpVtbl.BeginScene(d9);
    }
    fn endScene(self_raw: *anyopaque) callconv(win_cc) i32 {
        const d9 = fromOpaque(self_raw).inner;
        return d9.lpVtbl.EndScene(d9);
    }
    fn clear(self_raw: *anyopaque, count: u32, rects: ?[*]const d3d9.D3DRECT, flags: u32, color: u32, z: f32, stencil: u32) callconv(win_cc) i32 {
        const d9 = fromOpaque(self_raw).inner;
        return d9.lpVtbl.Clear(d9, count, rects, flags, color, z, stencil);
    }
    fn setTransform(self_raw: *anyopaque, state: d3d9.D3DTRANSFORMSTATETYPE, mat: *const d3d9.D3DMATRIX) callconv(win_cc) i32 {
        const d9 = fromOpaque(self_raw).inner;
        return d9.lpVtbl.SetTransform(d9, state, mat);
    }
    fn getTransform(self_raw: *anyopaque, state: d3d9.D3DTRANSFORMSTATETYPE, mat: *d3d9.D3DMATRIX) callconv(win_cc) i32 {
        const d9 = fromOpaque(self_raw).inner;
        return d9.lpVtbl.GetTransform(d9, state, mat);
    }
    fn multiplyTransform(self_raw: *anyopaque, state: d3d9.D3DTRANSFORMSTATETYPE, mat: *const d3d9.D3DMATRIX) callconv(win_cc) i32 {
        const d9 = fromOpaque(self_raw).inner;
        return d9.lpVtbl.MultiplyTransform(d9, state, mat);
    }
    fn setViewport(self_raw: *anyopaque, vp: *const d3d8.D3DVIEWPORT8) callconv(win_cc) i32 {
        const d9 = fromOpaque(self_raw).inner;
        return d9.lpVtbl.SetViewport(d9, vp);
    }
    fn getViewport(self_raw: *anyopaque, vp: *d3d8.D3DVIEWPORT8) callconv(win_cc) i32 {
        const d9 = fromOpaque(self_raw).inner;
        return d9.lpVtbl.GetViewport(d9, vp);
    }
    fn setMaterial(self_raw: *anyopaque, m: *const d3d8.D3DMATERIAL8) callconv(win_cc) i32 {
        const d9 = fromOpaque(self_raw).inner;
        return d9.lpVtbl.SetMaterial(d9, m);
    }
    fn getMaterial(self_raw: *anyopaque, m: *d3d8.D3DMATERIAL8) callconv(win_cc) i32 {
        const d9 = fromOpaque(self_raw).inner;
        return d9.lpVtbl.GetMaterial(d9, m);
    }
    fn setLight(self_raw: *anyopaque, idx: u32, l: *const d3d8.D3DLIGHT8) callconv(win_cc) i32 {
        const d9 = fromOpaque(self_raw).inner;
        return d9.lpVtbl.SetLight(d9, idx, l);
    }
    fn getLight(self_raw: *anyopaque, idx: u32, l: *d3d8.D3DLIGHT8) callconv(win_cc) i32 {
        const d9 = fromOpaque(self_raw).inner;
        return d9.lpVtbl.GetLight(d9, idx, l);
    }
    fn lightEnable(self_raw: *anyopaque, idx: u32, en: i32) callconv(win_cc) i32 {
        const d9 = fromOpaque(self_raw).inner;
        return d9.lpVtbl.LightEnable(d9, idx, en);
    }
    fn getLightEnable(self_raw: *anyopaque, idx: u32, out: *i32) callconv(win_cc) i32 {
        const d9 = fromOpaque(self_raw).inner;
        return d9.lpVtbl.GetLightEnable(d9, idx, out);
    }
    fn setClipPlane(self_raw: *anyopaque, idx: u32, plane: *const [4]f32) callconv(win_cc) i32 {
        const d9 = fromOpaque(self_raw).inner;
        return d9.lpVtbl.SetClipPlane(d9, idx, plane);
    }
    fn getClipPlane(self_raw: *anyopaque, idx: u32, plane: *[4]f32) callconv(win_cc) i32 {
        const d9 = fromOpaque(self_raw).inner;
        return d9.lpVtbl.GetClipPlane(d9, idx, plane);
    }
    fn setRenderState(self_raw: *anyopaque, st: d3d9.D3DRENDERSTATETYPE, val: u32) callconv(win_cc) i32 {
        const d9 = fromOpaque(self_raw).inner;
        return d9.lpVtbl.SetRenderState(d9, st, val);
    }
    fn getRenderState(self_raw: *anyopaque, st: d3d9.D3DRENDERSTATETYPE, out: *u32) callconv(win_cc) i32 {
        const d9 = fromOpaque(self_raw).inner;
        return d9.lpVtbl.GetRenderState(d9, st, out);
    }
    fn beginStateBlock(_: *anyopaque) callconv(win_cc) i32 {
        return d3d9.D3D_OK;
    }
    fn endStateBlock(self_raw: *anyopaque, token: *u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        token.* = self.next_stateblock_token;
        self.next_stateblock_token += 1;
        return d3d9.D3D_OK;
    }
    fn applyStateBlock(_: *anyopaque, _: u32) callconv(win_cc) i32 {
        return d3d9.D3D_OK;
    }
    fn captureStateBlock(_: *anyopaque, _: u32) callconv(win_cc) i32 {
        return d3d9.D3D_OK;
    }
    fn deleteStateBlock(_: *anyopaque, _: u32) callconv(win_cc) i32 {
        return d3d9.D3D_OK;
    }
    fn createStateBlock(self_raw: *anyopaque, _: u32, token: *u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        token.* = self.next_stateblock_token;
        self.next_stateblock_token += 1;
        return d3d9.D3D_OK;
    }
    fn setClipStatus(self_raw: *anyopaque, cs: *const d3d8.D3DCLIPSTATUS8) callconv(win_cc) i32 {
        const d9 = fromOpaque(self_raw).inner;
        return d9.lpVtbl.SetClipStatus(d9, cs);
    }
    fn getClipStatus(self_raw: *anyopaque, cs: *d3d8.D3DCLIPSTATUS8) callconv(win_cc) i32 {
        const d9 = fromOpaque(self_raw).inner;
        return d9.lpVtbl.GetClipStatus(d9, cs);
    }
    fn getTexture(self_raw: *anyopaque, stage: u32, out: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (stage >= self.bound_textures.len) {
            out.* = null;
            return d3d9.D3DERR_INVALIDCALL;
        }
        if (self.bound_textures[stage]) |t| {
            _ = t.refs.addRef();
            out.* = t;
        } else {
            out.* = null;
        }
        return d3d9.D3D_OK;
    }
    fn setTexture(self_raw: *anyopaque, stage: u32, tex_raw: ?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (stage >= self.bound_textures.len) return d3d9.D3D_OK;
        if (self.bound_textures[stage]) |old| _ = Texture8.release(old);
        if (tex_raw) |p| {
            const t8: *Texture8 = @ptrCast(@alignCast(p));
            _ = t8.refs.addRef();
            self.bound_textures[stage] = t8;
            return self.inner.lpVtbl.SetTexture(self.inner, stage, t8.inner);
        } else {
            self.bound_textures[stage] = null;
            return self.inner.lpVtbl.SetTexture(self.inner, stage, null);
        }
    }
    fn mapD3D8TssToSampler(tss_type: u32) ?d3d9.D3DSAMPLERSTATETYPE {
        return switch (tss_type) {
            13 => .ADDRESSU,
            14 => .ADDRESSV,
            15 => .BORDERCOLOR,
            16 => .MAGFILTER,
            17 => .MINFILTER,
            18 => .MIPFILTER,
            19 => .MIPMAPLODBIAS,
            20 => .MAXMIPLEVEL,
            21 => .MAXANISOTROPY,
            25 => .ADDRESSW,
            else => null,
        };
    }
    fn getTextureStageState(self_raw: *anyopaque, stage: u32, ttype: u32, out: *u32) callconv(win_cc) i32 {
        const d9 = fromOpaque(self_raw).inner;
        if (mapD3D8TssToSampler(ttype)) |ss| {
            return d9.lpVtbl.GetSamplerState(d9, stage, ss, out);
        }
        return d9.lpVtbl.GetTextureStageState(d9, stage, @enumFromInt(ttype), out);
    }
    fn setTextureStageState(self_raw: *anyopaque, stage: u32, ttype: u32, val: u32) callconv(win_cc) i32 {
        const d9 = fromOpaque(self_raw).inner;
        if (mapD3D8TssToSampler(ttype)) |ss| {
            return d9.lpVtbl.SetSamplerState(d9, stage, ss, val);
        }
        return d9.lpVtbl.SetTextureStageState(d9, stage, @enumFromInt(ttype), val);
    }
    fn validateDevice(self_raw: *anyopaque, passes: *u32) callconv(win_cc) i32 {
        const d9 = fromOpaque(self_raw).inner;
        return d9.lpVtbl.ValidateDevice(d9, passes);
    }
    fn getInfo(_: *anyopaque, _: u32, _: ?*anyopaque, _: u32) callconv(win_cc) i32 {
        return d3d9.D3D_OK;
    }
    fn setPaletteEntries(self_raw: *anyopaque, p: u32, e: ?*const anyopaque) callconv(win_cc) i32 {
        const d9 = fromOpaque(self_raw).inner;
        return d9.lpVtbl.SetPaletteEntries(d9, p, e);
    }
    fn getPaletteEntries(self_raw: *anyopaque, p: u32, e: ?*anyopaque) callconv(win_cc) i32 {
        const d9 = fromOpaque(self_raw).inner;
        return d9.lpVtbl.GetPaletteEntries(d9, p, e);
    }
    fn setCurrentTexturePalette(self_raw: *anyopaque, p: u32) callconv(win_cc) i32 {
        const d9 = fromOpaque(self_raw).inner;
        return d9.lpVtbl.SetCurrentTexturePalette(d9, p);
    }
    fn getCurrentTexturePalette(self_raw: *anyopaque, p: *u32) callconv(win_cc) i32 {
        const d9 = fromOpaque(self_raw).inner;
        return d9.lpVtbl.GetCurrentTexturePalette(d9, p);
    }
    fn drawPrimitive(self_raw: *anyopaque, prim: d3d9.D3DPRIMITIVETYPE, start_v: u32, prim_count: u32) callconv(win_cc) i32 {
        const d9 = fromOpaque(self_raw).inner;
        return d9.lpVtbl.DrawPrimitive(d9, prim, start_v, prim_count);
    }
    fn drawIndexedPrimitive(self_raw: *anyopaque, prim: d3d9.D3DPRIMITIVETYPE, min_idx: u32, num_v: u32, start_idx: u32, prim_count: u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        return self.inner.lpVtbl.DrawIndexedPrimitive(self.inner, prim, @intCast(self.base_vertex_index), min_idx, num_v, start_idx, prim_count);
    }
    fn drawPrimitiveUP(self_raw: *anyopaque, prim: d3d9.D3DPRIMITIVETYPE, prim_count: u32, vdata: ?*const anyopaque, stride: u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (self.bound_streams[0]) |old| _ = VertexBuffer8.release(old);
        self.bound_streams[0] = null;
        return self.inner.lpVtbl.DrawPrimitiveUP(self.inner, prim, prim_count, vdata, stride);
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
        if (self.bound_streams[0]) |old| _ = VertexBuffer8.release(old);
        self.bound_streams[0] = null;
        if (self.bound_ib) |old| _ = IndexBuffer8.release(old);
        self.bound_ib = null;
        return self.inner.lpVtbl.DrawIndexedPrimitiveUP(self.inner, prim, min_v, num_v, prim_count, idata, ifmt, vdata, stride);
    }
    fn processVertices(_: *anyopaque, _: u32, _: u32, _: u32, _: ?*anyopaque, _: u32) callconv(win_cc) i32 {
        return d3d9.D3D_OK;
    }
    fn createVertexShader(self_raw: *anyopaque, _: ?[*]const u32, func: ?[*]const u32, out_handle: *u32, _: u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        for (&self.vs_table, 0..) |*slot, i| {
            if (slot.* == null) {
                if (func) |fp| {
                    var sh_raw: ?*anyopaque = null;
                    const hr = self.inner.lpVtbl.CreateVertexShader(self.inner, fp, &sh_raw);
                    if (HResult.failed(hr) or sh_raw == null) return hr;
                    slot.* = @ptrCast(@alignCast(sh_raw.?));
                }
                out_handle.* = SHADER_HANDLE_BASE + @as(u32, @intCast(i));
                return d3d9.D3D_OK;
            }
        }
        return HResult.E_OUTOFMEMORY;
    }
    fn setVertexShader(self_raw: *anyopaque, handle: u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        self.current_vs_handle = handle;
        if (handle >= SHADER_HANDLE_BASE) {
            const idx = handle - SHADER_HANDLE_BASE;
            if (idx < MAX_SHADERS) {
                if (self.vs_table[idx]) |sh| {
                    return self.inner.lpVtbl.SetVertexShader(self.inner, sh);
                }
            }
            return d3d9.D3DERR_INVALIDCALL;
        }
        _ = self.inner.lpVtbl.SetVertexShader(self.inner, null);
        return self.inner.lpVtbl.SetFVF(self.inner, handle);
    }
    fn getVertexShader(self_raw: *anyopaque, out: *u32) callconv(win_cc) i32 {
        out.* = fromOpaque(self_raw).current_vs_handle;
        return d3d9.D3D_OK;
    }
    fn deleteVertexShader(self_raw: *anyopaque, handle: u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (handle >= SHADER_HANDLE_BASE) {
            const idx = handle - SHADER_HANDLE_BASE;
            if (idx < MAX_SHADERS) {
                if (self.vs_table[idx]) |sh| {
                    _ = d3d9_dev.Shader9.release(sh);
                    self.vs_table[idx] = null;
                }
            }
        }
        return d3d9.D3D_OK;
    }
    fn setVertexShaderConstant(self_raw: *anyopaque, reg: u32, data: ?*const anyopaque, count: u32) callconv(win_cc) i32 {
        const d9 = fromOpaque(self_raw).inner;
        const p = data orelse return d3d9.D3DERR_INVALIDCALL;
        return d9.lpVtbl.SetVertexShaderConstantF(d9, reg, @ptrCast(@alignCast(p)), count);
    }
    fn getVertexShaderConstant(self_raw: *anyopaque, reg: u32, data: ?*anyopaque, count: u32) callconv(win_cc) i32 {
        const d9 = fromOpaque(self_raw).inner;
        const p = data orelse return d3d9.D3DERR_INVALIDCALL;
        return d9.lpVtbl.GetVertexShaderConstantF(d9, reg, @ptrCast(@alignCast(p)), count);
    }
    fn getVertexShaderDeclaration(_: *anyopaque, _: u32, _: ?*anyopaque, size: *u32) callconv(win_cc) i32 {
        size.* = 0;
        return d3d9.D3D_OK;
    }
    fn getVertexShaderFunction(self_raw: *anyopaque, handle: u32, out: ?*anyopaque, size: *u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (handle >= SHADER_HANDLE_BASE) {
            const idx = handle - SHADER_HANDLE_BASE;
            if (idx < MAX_SHADERS) {
                if (self.vs_table[idx]) |sh| return sh.lpVtbl.GetFunction(sh, out, size);
            }
        }
        size.* = 0;
        return d3d9.D3D_OK;
    }
    fn setStreamSource(self_raw: *anyopaque, stream: u32, vb_raw: ?*anyopaque, stride: u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (stream >= self.bound_streams.len) return d3d9.D3DERR_INVALIDCALL;
        if (self.bound_streams[stream]) |old| _ = VertexBuffer8.release(old);
        if (vb_raw) |p| {
            const vb8: *VertexBuffer8 = @ptrCast(@alignCast(p));
            _ = vb8.refs.addRef();
            self.bound_streams[stream] = vb8;
            self.bound_strides[stream] = stride;
            return self.inner.lpVtbl.SetStreamSource(self.inner, stream, vb8.inner, 0, stride);
        } else {
            self.bound_streams[stream] = null;
            self.bound_strides[stream] = 0;
            return self.inner.lpVtbl.SetStreamSource(self.inner, stream, null, 0, 0);
        }
    }
    fn getStreamSource(self_raw: *anyopaque, stream: u32, out_vb: *?*anyopaque, out_stride: *u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (stream >= self.bound_streams.len) return d3d9.D3DERR_INVALIDCALL;
        if (self.bound_streams[stream]) |vb| {
            _ = vb.refs.addRef();
            out_vb.* = vb;
        } else {
            out_vb.* = null;
        }
        out_stride.* = self.bound_strides[stream];
        return d3d9.D3D_OK;
    }
    fn setIndices(self_raw: *anyopaque, ib_raw: ?*anyopaque, base_v: u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        self.base_vertex_index = base_v;
        if (self.bound_ib) |old| _ = IndexBuffer8.release(old);
        if (ib_raw) |p| {
            const ib8: *IndexBuffer8 = @ptrCast(@alignCast(p));
            _ = ib8.refs.addRef();
            self.bound_ib = ib8;
            return self.inner.lpVtbl.SetIndices(self.inner, ib8.inner);
        } else {
            self.bound_ib = null;
            return self.inner.lpVtbl.SetIndices(self.inner, null);
        }
    }
    fn getIndices(self_raw: *anyopaque, out_ib: *?*anyopaque, out_base: *u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (self.bound_ib) |ib| {
            _ = ib.refs.addRef();
            out_ib.* = ib;
        } else {
            out_ib.* = null;
        }
        out_base.* = self.base_vertex_index;
        return d3d9.D3D_OK;
    }
    fn createPixelShader(self_raw: *anyopaque, func: ?[*]const u32, out_handle: *u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        const fp = func orelse return d3d9.D3DERR_INVALIDCALL;
        for (&self.ps_table, 0..) |*slot, i| {
            if (slot.* == null) {
                var sh_raw: ?*anyopaque = null;
                const hr = self.inner.lpVtbl.CreatePixelShader(self.inner, fp, &sh_raw);
                if (HResult.failed(hr) or sh_raw == null) return hr;
                slot.* = @ptrCast(@alignCast(sh_raw.?));
                out_handle.* = SHADER_HANDLE_BASE + @as(u32, @intCast(i));
                return d3d9.D3D_OK;
            }
        }
        return HResult.E_OUTOFMEMORY;
    }
    fn setPixelShader(self_raw: *anyopaque, handle: u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        self.current_ps_handle = handle;
        if (handle == 0) {
            return self.inner.lpVtbl.SetPixelShader(self.inner, null);
        }
        if (handle >= SHADER_HANDLE_BASE) {
            const idx = handle - SHADER_HANDLE_BASE;
            if (idx < MAX_SHADERS) {
                if (self.ps_table[idx]) |sh| {
                    return self.inner.lpVtbl.SetPixelShader(self.inner, sh);
                }
            }
        }
        return d3d9.D3DERR_INVALIDCALL;
    }
    fn getPixelShader(self_raw: *anyopaque, out: *u32) callconv(win_cc) i32 {
        out.* = fromOpaque(self_raw).current_ps_handle;
        return d3d9.D3D_OK;
    }
    fn deletePixelShader(self_raw: *anyopaque, handle: u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (handle >= SHADER_HANDLE_BASE) {
            const idx = handle - SHADER_HANDLE_BASE;
            if (idx < MAX_SHADERS) {
                if (self.ps_table[idx]) |sh| {
                    _ = d3d9_dev.Shader9.release(sh);
                    self.ps_table[idx] = null;
                }
            }
        }
        return d3d9.D3D_OK;
    }
    fn setPixelShaderConstant(self_raw: *anyopaque, reg: u32, data: ?*const anyopaque, count: u32) callconv(win_cc) i32 {
        const d9 = fromOpaque(self_raw).inner;
        const p = data orelse return d3d9.D3DERR_INVALIDCALL;
        return d9.lpVtbl.SetPixelShaderConstantF(d9, reg, @ptrCast(@alignCast(p)), count);
    }
    fn getPixelShaderConstant(self_raw: *anyopaque, reg: u32, data: ?*anyopaque, count: u32) callconv(win_cc) i32 {
        const d9 = fromOpaque(self_raw).inner;
        const p = data orelse return d3d9.D3DERR_INVALIDCALL;
        return d9.lpVtbl.GetPixelShaderConstantF(d9, reg, @ptrCast(@alignCast(p)), count);
    }
    fn getPixelShaderFunction(self_raw: *anyopaque, handle: u32, out: ?*anyopaque, size: *u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (handle >= SHADER_HANDLE_BASE) {
            const idx = handle - SHADER_HANDLE_BASE;
            if (idx < MAX_SHADERS) {
                if (self.ps_table[idx]) |sh| return sh.lpVtbl.GetFunction(sh, out, size);
            }
        }
        size.* = 0;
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
};

const device8_vtbl = IDirect3DDevice8Vtbl{
    .QueryInterface = Device8.qi,
    .AddRef = Device8.addRef,
    .Release = Device8.release,
    .TestCooperativeLevel = Device8.testCooperativeLevel,
    .GetAvailableTextureMem = Device8.getAvailableTextureMem,
    .ResourceManagerDiscardBytes = Device8.resourceManagerDiscardBytes,
    .GetDirect3D = Device8.getDirect3D,
    .GetDeviceCaps = Device8.getDeviceCaps,
    .GetDisplayMode = Device8.getDisplayMode,
    .GetCreationParameters = Device8.getCreationParameters,
    .SetCursorProperties = Device8.setCursorProperties,
    .SetCursorPosition = Device8.setCursorPosition,
    .ShowCursor = Device8.showCursor,
    .CreateAdditionalSwapChain = Device8.createAdditionalSwapChain,
    .Reset = Device8.reset,
    .Present = Device8.present,
    .GetBackBuffer = Device8.getBackBuffer,
    .GetRasterStatus = Device8.getRasterStatus,
    .SetGammaRamp = Device8.setGammaRamp,
    .GetGammaRamp = Device8.getGammaRamp,
    .CreateTexture = Device8.createTexture,
    .CreateVolumeTexture = Device8.createVolumeTexture,
    .CreateCubeTexture = Device8.createCubeTexture,
    .CreateVertexBuffer = Device8.createVertexBuffer,
    .CreateIndexBuffer = Device8.createIndexBuffer,
    .CreateRenderTarget = Device8.createRenderTarget,
    .CreateDepthStencilSurface = Device8.createDepthStencilSurface,
    .CreateImageSurface = Device8.createImageSurface,
    .CopyRects = Device8.copyRects,
    .UpdateTexture = Device8.updateTexture,
    .GetFrontBuffer = Device8.getFrontBuffer,
    .SetRenderTarget = Device8.setRenderTarget,
    .GetRenderTarget = Device8.getRenderTarget,
    .GetDepthStencilSurface = Device8.getDepthStencilSurface,
    .BeginScene = Device8.beginScene,
    .EndScene = Device8.endScene,
    .Clear = Device8.clear,
    .SetTransform = Device8.setTransform,
    .GetTransform = Device8.getTransform,
    .MultiplyTransform = Device8.multiplyTransform,
    .SetViewport = Device8.setViewport,
    .GetViewport = Device8.getViewport,
    .SetMaterial = Device8.setMaterial,
    .GetMaterial = Device8.getMaterial,
    .SetLight = Device8.setLight,
    .GetLight = Device8.getLight,
    .LightEnable = Device8.lightEnable,
    .GetLightEnable = Device8.getLightEnable,
    .SetClipPlane = Device8.setClipPlane,
    .GetClipPlane = Device8.getClipPlane,
    .SetRenderState = Device8.setRenderState,
    .GetRenderState = Device8.getRenderState,
    .BeginStateBlock = Device8.beginStateBlock,
    .EndStateBlock = Device8.endStateBlock,
    .ApplyStateBlock = Device8.applyStateBlock,
    .CaptureStateBlock = Device8.captureStateBlock,
    .DeleteStateBlock = Device8.deleteStateBlock,
    .CreateStateBlock = Device8.createStateBlock,
    .SetClipStatus = Device8.setClipStatus,
    .GetClipStatus = Device8.getClipStatus,
    .GetTexture = Device8.getTexture,
    .SetTexture = Device8.setTexture,
    .GetTextureStageState = Device8.getTextureStageState,
    .SetTextureStageState = Device8.setTextureStageState,
    .ValidateDevice = Device8.validateDevice,
    .GetInfo = Device8.getInfo,
    .SetPaletteEntries = Device8.setPaletteEntries,
    .GetPaletteEntries = Device8.getPaletteEntries,
    .SetCurrentTexturePalette = Device8.setCurrentTexturePalette,
    .GetCurrentTexturePalette = Device8.getCurrentTexturePalette,
    .DrawPrimitive = Device8.drawPrimitive,
    .DrawIndexedPrimitive = Device8.drawIndexedPrimitive,
    .DrawPrimitiveUP = Device8.drawPrimitiveUP,
    .DrawIndexedPrimitiveUP = Device8.drawIndexedPrimitiveUP,
    .ProcessVertices = Device8.processVertices,
    .CreateVertexShader = Device8.createVertexShader,
    .SetVertexShader = Device8.setVertexShader,
    .GetVertexShader = Device8.getVertexShader,
    .DeleteVertexShader = Device8.deleteVertexShader,
    .SetVertexShaderConstant = Device8.setVertexShaderConstant,
    .GetVertexShaderConstant = Device8.getVertexShaderConstant,
    .GetVertexShaderDeclaration = Device8.getVertexShaderDeclaration,
    .GetVertexShaderFunction = Device8.getVertexShaderFunction,
    .SetStreamSource = Device8.setStreamSource,
    .GetStreamSource = Device8.getStreamSource,
    .SetIndices = Device8.setIndices,
    .GetIndices = Device8.getIndices,
    .CreatePixelShader = Device8.createPixelShader,
    .SetPixelShader = Device8.setPixelShader,
    .GetPixelShader = Device8.getPixelShader,
    .DeletePixelShader = Device8.deletePixelShader,
    .SetPixelShaderConstant = Device8.setPixelShaderConstant,
    .GetPixelShaderConstant = Device8.getPixelShaderConstant,
    .GetPixelShaderFunction = Device8.getPixelShaderFunction,
    .DrawRectPatch = Device8.drawRectPatch,
    .DrawTriPatch = Device8.drawTriPatch,
    .DeletePatch = Device8.deletePatch,
};

// ============================================================================
// Direct3D8 Factory COM Object wrapping Bitters' d3d9.Direct3D9
// ============================================================================

pub const Direct3D8 = extern struct {
    lpVtbl: *const IDirect3D8Vtbl = &d3d8_vtbl,
    refs: abi.ComRefCount = .{},
    inner: *d3d9_dev.Direct3D9,

    pub fn create() ?*Direct3D8 {
        const inner = d3d9_dev.Direct3D9.create(false) orelse return null;
        const self = std.heap.page_allocator.create(Direct3D8) catch {
            _ = d3d9_dev.Direct3D9.release(inner);
            return null;
        };
        self.* = .{ .inner = inner };
        return self;
    }

    fn fromOpaque(p: *anyopaque) *Direct3D8 {
        return @ptrCast(@alignCast(p));
    }

    fn qi(self_raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (riid.eql(abi.IID.IUnknown) or riid.eql(d3d8.IID.IDirect3D8)) {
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
            _ = d3d9_dev.Direct3D9.release(self.inner);
            std.heap.page_allocator.destroy(self);
        }
        return rem;
    }
    fn registerSoftwareDevice(self_raw: *anyopaque, init_fn: ?*anyopaque) callconv(win_cc) i32 {
        const d = fromOpaque(self_raw).inner;
        return d.lpVtbl.RegisterSoftwareDevice(d, init_fn);
    }
    fn getAdapterCount(self_raw: *anyopaque) callconv(win_cc) u32 {
        const d = fromOpaque(self_raw).inner;
        return d.lpVtbl.GetAdapterCount(d);
    }
    fn getAdapterIdentifier(self_raw: *anyopaque, adapter: u32, flags: u32, ident8: *d3d8.D3DADAPTER_IDENTIFIER8) callconv(win_cc) i32 {
        const d = fromOpaque(self_raw).inner;
        var ident9 = d3d9.D3DADAPTER_IDENTIFIER9{};
        const hr = d.lpVtbl.GetAdapterIdentifier(d, adapter, flags, &ident9);
        ident8.* = d3d8.D3DADAPTER_IDENTIFIER8.fromD3D9(ident9);
        return hr;
    }
    fn getAdapterModeCount(self_raw: *anyopaque, adapter: u32) callconv(win_cc) u32 {
        const d = fromOpaque(self_raw).inner;
        return d.lpVtbl.GetAdapterModeCount(d, adapter, .X8R8G8B8);
    }
    fn enumAdapterModes(self_raw: *anyopaque, adapter: u32, mode_idx: u32, out: *d3d8.D3DDISPLAYMODE8) callconv(win_cc) i32 {
        const d = fromOpaque(self_raw).inner;
        return d.lpVtbl.EnumAdapterModes(d, adapter, .X8R8G8B8, mode_idx, out);
    }
    fn getAdapterDisplayMode(self_raw: *anyopaque, adapter: u32, out: *d3d8.D3DDISPLAYMODE8) callconv(win_cc) i32 {
        const d = fromOpaque(self_raw).inner;
        return d.lpVtbl.GetAdapterDisplayMode(d, adapter, out);
    }
    fn checkDeviceType(self_raw: *anyopaque, adapter: u32, dev_type: d3d9.D3DDEVTYPE, disp_fmt: d3d9.D3DFORMAT, bb_fmt: d3d9.D3DFORMAT, windowed: i32) callconv(win_cc) i32 {
        const d = fromOpaque(self_raw).inner;
        return d.lpVtbl.CheckDeviceType(d, adapter, dev_type, disp_fmt, bb_fmt, windowed);
    }
    fn checkDeviceFormat(self_raw: *anyopaque, adapter: u32, dev_type: d3d9.D3DDEVTYPE, adap_fmt: d3d9.D3DFORMAT, usage: u32, rtype: d3d9.D3DRESOURCETYPE, check_fmt: d3d9.D3DFORMAT) callconv(win_cc) i32 {
        const d = fromOpaque(self_raw).inner;
        return d.lpVtbl.CheckDeviceFormat(d, adapter, dev_type, adap_fmt, usage, rtype, check_fmt);
    }
    fn checkDeviceMultiSampleType(self_raw: *anyopaque, adapter: u32, dev_type: d3d9.D3DDEVTYPE, fmt: d3d9.D3DFORMAT, windowed: i32, ms: d3d9.D3DMULTISAMPLE_TYPE) callconv(win_cc) i32 {
        const d = fromOpaque(self_raw).inner;
        return d.lpVtbl.CheckDeviceMultiSampleType(d, adapter, dev_type, fmt, windowed, ms, null);
    }
    fn checkDepthStencilMatch(self_raw: *anyopaque, adapter: u32, dev_type: d3d9.D3DDEVTYPE, adap_fmt: d3d9.D3DFORMAT, rt_fmt: d3d9.D3DFORMAT, ds_fmt: d3d9.D3DFORMAT) callconv(win_cc) i32 {
        const d = fromOpaque(self_raw).inner;
        return d.lpVtbl.CheckDepthStencilMatch(d, adapter, dev_type, adap_fmt, rt_fmt, ds_fmt);
    }
    fn getDeviceCaps(self_raw: *anyopaque, adapter: u32, dev_type: d3d9.D3DDEVTYPE, caps8: *d3d8.D3DCAPS8) callconv(win_cc) i32 {
        const d = fromOpaque(self_raw).inner;
        var caps9 = d3d9.D3DCAPS9{};
        const hr = d.lpVtbl.GetDeviceCaps(d, adapter, dev_type, &caps9);
        caps8.* = d3d8.D3DCAPS8.fromD3D9(caps9);
        return hr;
    }
    fn getAdapterMonitor(self_raw: *anyopaque, adapter: u32) callconv(win_cc) ?*anyopaque {
        const d = fromOpaque(self_raw).inner;
        return d.lpVtbl.GetAdapterMonitor(d, adapter);
    }
    fn createDevice(
        self_raw: *anyopaque,
        adapter: u32,
        dev_type: d3d9.D3DDEVTYPE,
        focus_hwnd: ?*anyopaque,
        behavior_flags: u32,
        pp8: *d3d8.D3DPRESENT_PARAMETERS8,
        out_dev: *?*anyopaque,
    ) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        var pp9 = pp8.toD3D9();
        var dev9_raw: ?*anyopaque = null;
        const hr = self.inner.lpVtbl.CreateDevice(self.inner, adapter, dev_type, focus_hwnd, behavior_flags, &pp9, &dev9_raw);
        if (HResult.failed(hr) or dev9_raw == null) {
            out_dev.* = null;
            return hr;
        }
        const dev9: *d3d9_dev.Device9 = @ptrCast(@alignCast(dev9_raw.?));
        const dev8 = Device8.create(self, dev9) orelse {
            _ = d3d9_dev.Device9.release(dev9);
            out_dev.* = null;
            return HResult.E_OUTOFMEMORY;
        };
        pp8.BackBufferWidth = pp9.BackBufferWidth;
        pp8.BackBufferHeight = pp9.BackBufferHeight;
        pp8.BackBufferFormat = pp9.BackBufferFormat;
        out_dev.* = dev8;
        return d3d9.D3D_OK;
    }
};

const d3d8_vtbl = IDirect3D8Vtbl{
    .QueryInterface = Direct3D8.qi,
    .AddRef = Direct3D8.addRef,
    .Release = Direct3D8.release,
    .RegisterSoftwareDevice = Direct3D8.registerSoftwareDevice,
    .GetAdapterCount = Direct3D8.getAdapterCount,
    .GetAdapterIdentifier = Direct3D8.getAdapterIdentifier,
    .GetAdapterModeCount = Direct3D8.getAdapterModeCount,
    .EnumAdapterModes = Direct3D8.enumAdapterModes,
    .GetAdapterDisplayMode = Direct3D8.getAdapterDisplayMode,
    .CheckDeviceType = Direct3D8.checkDeviceType,
    .CheckDeviceFormat = Direct3D8.checkDeviceFormat,
    .CheckDeviceMultiSampleType = Direct3D8.checkDeviceMultiSampleType,
    .CheckDepthStencilMatch = Direct3D8.checkDepthStencilMatch,
    .GetDeviceCaps = Direct3D8.getDeviceCaps,
    .GetAdapterMonitor = Direct3D8.getAdapterMonitor,
    .CreateDevice = Direct3D8.createDevice,
};

pub fn createDirect3D8(_: u32) ?*anyopaque {
    return Direct3D8.create();
}

// ============================================================================
// Unit Tests
// ============================================================================

test "D3D8 Direct3DCreate8 -> CreateDevice -> VB/Texture/Clear/Draw/Present over Bitters D3D9" {
    const raw = createDirect3D8(d3d8.D3D8_SDK_VERSION) orelse return error.OutOfMemory;
    const d3d: *Direct3D8 = @ptrCast(@alignCast(raw));
    defer _ = d3d.lpVtbl.Release(d3d);

    try std.testing.expectEqual(@as(u32, 1), d3d.lpVtbl.GetAdapterCount(d3d));
    var ident = d3d8.D3DADAPTER_IDENTIFIER8{};
    try std.testing.expectEqual(d3d9.D3D_OK, d3d.lpVtbl.GetAdapterIdentifier(d3d, 0, 0, &ident));
    try std.testing.expect(ident.Description[0] != 0);

    var caps = d3d8.D3DCAPS8{};
    try std.testing.expectEqual(d3d9.D3D_OK, d3d.lpVtbl.GetDeviceCaps(d3d, 0, .HAL, &caps));
    try std.testing.expectEqual(@as(u32, 0xFFFE_0101), caps.VertexShaderVersion);
    try std.testing.expectEqual(@as(u32, 0xFFFF_0104), caps.PixelShaderVersion);

    var pp8 = d3d8.D3DPRESENT_PARAMETERS8{
        .BackBufferWidth = 640,
        .BackBufferHeight = 480,
        .BackBufferFormat = .X8R8G8B8,
        .BackBufferCount = 1,
        .Windowed = 1,
        .EnableAutoDepthStencil = 1,
        .AutoDepthStencilFormat = .D16,
    };
    var dev_raw: ?*anyopaque = null;
    try std.testing.expectEqual(d3d9.D3D_OK, d3d.lpVtbl.CreateDevice(d3d, 0, .HAL, null, d3d9.D3DCREATE.HARDWARE_VERTEXPROCESSING, &pp8, &dev_raw));
    const dev: *Device8 = @ptrCast(@alignCast(dev_raw.?));
    defer _ = dev.lpVtbl.Release(dev);

    // Create VB + Texture, lock/unlock, bind FVF via SetVertexShader, Clear, Draw, Present
    const fvf = d3d9.D3DFVF.XYZRHW | d3d9.D3DFVF.DIFFUSE | d3d9.D3DFVF.TEX1;
    var vb_raw: ?*anyopaque = null;
    try std.testing.expectEqual(d3d9.D3D_OK, dev.lpVtbl.CreateVertexBuffer(dev, 112, 0, fvf, .DEFAULT, &vb_raw));
    const vb: *VertexBuffer8 = @ptrCast(@alignCast(vb_raw.?));
    defer _ = vb.lpVtbl.Release(vb);
    var vb_bits: ?*anyopaque = null;
    try std.testing.expectEqual(d3d9.D3D_OK, vb.lpVtbl.Lock(vb, 0, 112, &vb_bits, 0));
    try std.testing.expect(vb_bits != null);
    try std.testing.expectEqual(d3d9.D3D_OK, vb.lpVtbl.Unlock(vb));

    var tex_raw: ?*anyopaque = null;
    try std.testing.expectEqual(d3d9.D3D_OK, dev.lpVtbl.CreateTexture(dev, 8, 8, 1, 0, .A8R8G8B8, .MANAGED, &tex_raw));
    const tex: *Texture8 = @ptrCast(@alignCast(tex_raw.?));
    defer _ = tex.lpVtbl.Release(tex);
    var lrect = d3d8.D3DLOCKED_RECT{};
    try std.testing.expectEqual(d3d9.D3D_OK, tex.lpVtbl.LockRect(tex, 0, &lrect, null, 0));
    try std.testing.expectEqual(@as(i32, 32), lrect.Pitch);
    try std.testing.expectEqual(d3d9.D3D_OK, tex.lpVtbl.UnlockRect(tex, 0));

    try std.testing.expectEqual(d3d9.D3D_OK, dev.lpVtbl.BeginScene(dev));
    try std.testing.expectEqual(d3d9.D3D_OK, dev.lpVtbl.Clear(dev, 0, null, d3d9.D3DCLEAR.TARGET | d3d9.D3DCLEAR.ZBUFFER, 0xFF445566, 1.0, 0));
    try std.testing.expectEqual(d3d9.D3D_OK, dev.lpVtbl.SetVertexShader(dev, fvf));
    try std.testing.expectEqual(d3d9.D3D_OK, dev.lpVtbl.SetTexture(dev, 0, tex));
    try std.testing.expectEqual(d3d9.D3D_OK, dev.lpVtbl.SetTextureStageState(dev, 0, 16, 2)); // MAGFILTER=LINEAR -> SamplerState
    try std.testing.expectEqual(d3d9.D3D_OK, dev.lpVtbl.SetStreamSource(dev, 0, vb, 28));
    try std.testing.expectEqual(d3d9.D3D_OK, dev.lpVtbl.DrawPrimitive(dev, .TRIANGLEFAN, 0, 2));
    try std.testing.expectEqual(d3d9.D3D_OK, dev.lpVtbl.EndScene(dev));
    try std.testing.expectEqual(d3d9.D3D_OK, dev.lpVtbl.Present(dev, null, null, null, null));

    try std.testing.expectEqual(@as(u64, 1), dev.inner.clear_calls);
    try std.testing.expectEqual(@as(u64, 1), dev.inner.draw_calls);
    try std.testing.expectEqual(@as(u64, 1), dev.inner.present_calls);

    // Verify backbuffer cleared pixel (0xFF445566 -> BGRA: 0x66, 0x55, 0x44, 0xFF)
    const bb_px = dev.inner.swapchain.backbuffer.tex.slice();
    try std.testing.expectEqualSlices(u8, &.{ 0x66, 0x55, 0x44, 0xFF }, bb_px[0..4]);
}
