// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Core Direct3D 11 ID3D11Device and ID3D11DeviceContext COM implementations
// matching exact Windows COM vtable slot ordering.

const std = @import("std");
const abi = @import("../com/abi.zig");
const simd_hash = @import("../simd/hash.zig");
const dxgi = @import("../dxgi/types.zig");
const dxgi_adapter = @import("../dxgi/adapter.zig");
const dxgi_factory = @import("../dxgi/factory.zig");
const dxgi_swapchain = @import("../dxgi/swapchain.zig");
const d3d = @import("types.zig");
const res = @import("resources.zig");
const executor = @import("executor.zig");
const trace = @import("trace.zig");
const game_fixes = @import("../game_fixes.zig");

const win_cc = abi.win_cc;
const HResult = abi.HResult;
var g_query_ts_counter = std.atomic.Value(u32).init(1000);

/// Exact Windows ID3D11Device / ID3D11Device1 COM vtable (50 slots: 0..49).
pub const ID3D11Device1Vtbl = extern struct {
    // IUnknown (0..2)
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    // ID3D11Device (3..42)
    CreateBuffer: *const fn (*anyopaque, *const d3d.D3D11_BUFFER_DESC, ?*const d3d.D3D11_SUBRESOURCE_DATA, ?*?*anyopaque) callconv(win_cc) i32,
    CreateTexture1D: *const fn (*anyopaque, *const anyopaque, ?*const anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CreateTexture2D: *const fn (*anyopaque, *const d3d.D3D11_TEXTURE2D_DESC, ?*const d3d.D3D11_SUBRESOURCE_DATA, ?*?*anyopaque) callconv(win_cc) i32,
    CreateTexture3D: *const fn (*anyopaque, *const anyopaque, ?*const anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CreateShaderResourceView: *const fn (*anyopaque, ?*anyopaque, ?*const d3d.D3D11_SHADER_RESOURCE_VIEW_DESC, ?*?*anyopaque) callconv(win_cc) i32,
    CreateUnorderedAccessView: *const fn (*anyopaque, ?*anyopaque, ?*const d3d.D3D11_UNORDERED_ACCESS_VIEW_DESC, ?*?*anyopaque) callconv(win_cc) i32,
    CreateRenderTargetView: *const fn (*anyopaque, ?*anyopaque, ?*const d3d.D3D11_RENDER_TARGET_VIEW_DESC, ?*?*anyopaque) callconv(win_cc) i32,
    CreateDepthStencilView: *const fn (*anyopaque, ?*anyopaque, ?*const d3d.D3D11_DEPTH_STENCIL_VIEW_DESC, ?*?*anyopaque) callconv(win_cc) i32,
    CreateInputLayout: *const fn (*anyopaque, ?[*]const d3d.D3D11_INPUT_ELEMENT_DESC, u32, ?*const anyopaque, usize, ?*?*anyopaque) callconv(win_cc) i32,
    CreateVertexShader: *const fn (*anyopaque, ?*const anyopaque, usize, ?*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CreateGeometryShader: *const fn (*anyopaque, ?*const anyopaque, usize, ?*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CreateGeometryShaderWithStreamOutput: *const fn (*anyopaque, ?*const anyopaque, usize, ?*const anyopaque, u32, ?*const u32, u32, u32, ?*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CreatePixelShader: *const fn (*anyopaque, ?*const anyopaque, usize, ?*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CreateHullShader: *const fn (*anyopaque, ?*const anyopaque, usize, ?*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CreateDomainShader: *const fn (*anyopaque, ?*const anyopaque, usize, ?*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CreateComputeShader: *const fn (*anyopaque, ?*const anyopaque, usize, ?*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CreateClassLinkage: *const fn (*anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CreateBlendState: *const fn (*anyopaque, *const d3d.D3D11_BLEND_DESC, ?*?*anyopaque) callconv(win_cc) i32,
    CreateDepthStencilState: *const fn (*anyopaque, *const d3d.D3D11_DEPTH_STENCIL_DESC, ?*?*anyopaque) callconv(win_cc) i32,
    CreateRasterizerState: *const fn (*anyopaque, *const d3d.D3D11_RASTERIZER_DESC, ?*?*anyopaque) callconv(win_cc) i32,
    CreateSamplerState: *const fn (*anyopaque, *const d3d.D3D11_SAMPLER_DESC, ?*?*anyopaque) callconv(win_cc) i32,
    CreateQuery: *const fn (*anyopaque, ?*const anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CreatePredicate: *const fn (*anyopaque, ?*const anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CreateCounter: *const fn (*anyopaque, ?*const anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CreateDeferredContext: *const fn (*anyopaque, u32, ?*?*anyopaque) callconv(win_cc) i32,
    OpenSharedResource: *const fn (*anyopaque, ?*anyopaque, *const abi.Guid, ?*?*anyopaque) callconv(win_cc) i32,
    CheckFormatSupport: *const fn (*anyopaque, dxgi.DXGI_FORMAT, *u32) callconv(win_cc) i32,
    CheckMultisampleQualityLevels: *const fn (*anyopaque, dxgi.DXGI_FORMAT, u32, *u32) callconv(win_cc) i32,
    CheckCounterInfo: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) void,
    CheckCounter: *const fn (*anyopaque, ?*const anyopaque, ?*anyopaque, ?*anyopaque, ?*anyopaque, ?*u32, ?*anyopaque, ?*u32, ?*anyopaque, ?*u32) callconv(win_cc) i32,
    CheckFeatureSupport: *const fn (*anyopaque, u32, ?*anyopaque, u32) callconv(win_cc) i32,
    GetPrivateData: *const fn (*anyopaque, *const abi.Guid, *u32, ?*anyopaque) callconv(win_cc) i32,
    SetPrivateData: *const fn (*anyopaque, *const abi.Guid, u32, ?*const anyopaque) callconv(win_cc) i32,
    SetPrivateDataInterface: *const fn (*anyopaque, *const abi.Guid, ?*const anyopaque) callconv(win_cc) i32,
    GetFeatureLevel: *const fn (*anyopaque) callconv(win_cc) u32,
    GetCreationFlags: *const fn (*anyopaque) callconv(win_cc) u32,
    GetDeviceRemovedReason: *const fn (*anyopaque) callconv(win_cc) i32,
    GetImmediateContext: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) void,
    SetExceptionMode: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    GetExceptionMode: *const fn (*anyopaque) callconv(win_cc) u32,
    // ID3D11Device1 (43..49)
    GetImmediateContext1: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) void,
    CreateDeferredContext1: *const fn (*anyopaque, u32, ?*?*anyopaque) callconv(win_cc) i32,
    CreateBlendState1: *const fn (*anyopaque, *const d3d.D3D11_BLEND_DESC1, ?*?*anyopaque) callconv(win_cc) i32,
    CreateRasterizerState1: *const fn (*anyopaque, *const d3d.D3D11_RASTERIZER_DESC1, ?*?*anyopaque) callconv(win_cc) i32,
    CreateDeviceContextState: *const fn (*anyopaque, u32, ?[*]const u32, u32, u32, *const abi.Guid, ?*u32, ?*?*anyopaque) callconv(win_cc) i32,
    OpenSharedResource1: *const fn (*anyopaque, ?*anyopaque, *const abi.Guid, ?*?*anyopaque) callconv(win_cc) i32,
    OpenSharedResourceByName: *const fn (*anyopaque, ?*const u16, u32, *const abi.Guid, ?*?*anyopaque) callconv(win_cc) i32,
};

pub const ID3D11DeviceVtbl = ID3D11Device1Vtbl;

/// Exact Windows IDXGIDevice / IDXGIDevice1 / IDXGIDevice2 / IDXGIDevice3 COM vtable (18 slots: 0..17).
pub const IDXGIDevice3Vtbl = extern struct {
    // IUnknown (0..2)
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    // IDXGIObject (3..6)
    SetPrivateData: *const fn (*anyopaque, *const abi.Guid, u32, ?*const anyopaque) callconv(win_cc) i32,
    SetPrivateDataInterface: *const fn (*anyopaque, *const abi.Guid, ?*const anyopaque) callconv(win_cc) i32,
    GetPrivateData: *const fn (*anyopaque, *const abi.Guid, *u32, ?*anyopaque) callconv(win_cc) i32,
    GetParent: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    // IDXGIDevice (7..11)
    GetAdapter: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    CreateSurface: *const fn (*anyopaque, ?*const anyopaque, u32, u32, ?*const anyopaque, *?*anyopaque) callconv(win_cc) i32,
    QueryResourceResidency: *const fn (*anyopaque, ?[*]const ?*anyopaque, ?[*]u32, u32) callconv(win_cc) i32,
    SetGPUThreadPriority: *const fn (*anyopaque, i32) callconv(win_cc) i32,
    GetGPUThreadPriority: *const fn (*anyopaque, *i32) callconv(win_cc) i32,
    // IDXGIDevice1 (12..13)
    SetMaximumFrameLatency: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    GetMaximumFrameLatency: *const fn (*anyopaque, *u32) callconv(win_cc) i32,
    // IDXGIDevice2 (14..16)
    OfferResources: *const fn (*anyopaque, u32, ?[*]const ?*anyopaque, u32) callconv(win_cc) i32,
    ReclaimResources: *const fn (*anyopaque, u32, ?[*]const ?*anyopaque, ?*i32) callconv(win_cc) i32,
    EnqueueSetEvent: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    // IDXGIDevice3 (17)
    Trim: *const fn (*anyopaque) callconv(win_cc) void,
};

comptime {
    abi.assertVtableCount(ID3D11Device1Vtbl, 50);
    abi.assertVtableSlot(ID3D11Device1Vtbl, "CreateBuffer", 3);
    abi.assertVtableSlot(ID3D11Device1Vtbl, "CreateTexture2D", 5);
    abi.assertVtableSlot(ID3D11Device1Vtbl, "CreateRenderTargetView", 9);
    abi.assertVtableSlot(ID3D11Device1Vtbl, "CreateVertexShader", 12);
    abi.assertVtableSlot(ID3D11Device1Vtbl, "CreatePixelShader", 15);
    abi.assertVtableSlot(ID3D11Device1Vtbl, "CreateComputeShader", 18);
    abi.assertVtableSlot(ID3D11Device1Vtbl, "CreateBlendState", 20);
    abi.assertVtableSlot(ID3D11Device1Vtbl, "CreateSamplerState", 23);
    abi.assertVtableSlot(ID3D11Device1Vtbl, "GetFeatureLevel", 37);
    abi.assertVtableSlot(ID3D11Device1Vtbl, "GetImmediateContext", 40);
    abi.assertVtableSlot(ID3D11Device1Vtbl, "GetExceptionMode", 42);
    abi.assertVtableSlot(ID3D11Device1Vtbl, "GetImmediateContext1", 43);
    abi.assertVtableSlot(ID3D11Device1Vtbl, "CreateDeferredContext1", 44);
    abi.assertVtableSlot(ID3D11Device1Vtbl, "CreateBlendState1", 45);
    abi.assertVtableSlot(ID3D11Device1Vtbl, "CreateRasterizerState1", 46);
    abi.assertVtableSlot(ID3D11Device1Vtbl, "OpenSharedResourceByName", 49);

    abi.assertVtableCount(IDXGIDevice3Vtbl, 18);
    abi.assertVtableSlot(IDXGIDevice3Vtbl, "GetParent", 6);
    abi.assertVtableSlot(IDXGIDevice3Vtbl, "GetAdapter", 7);
    abi.assertVtableSlot(IDXGIDevice3Vtbl, "SetGPUThreadPriority", 10);
    abi.assertVtableSlot(IDXGIDevice3Vtbl, "GetGPUThreadPriority", 11);
    abi.assertVtableSlot(IDXGIDevice3Vtbl, "SetMaximumFrameLatency", 12);
    abi.assertVtableSlot(IDXGIDevice3Vtbl, "GetMaximumFrameLatency", 13);
    abi.assertVtableSlot(IDXGIDevice3Vtbl, "OfferResources", 14);
    abi.assertVtableSlot(IDXGIDevice3Vtbl, "ReclaimResources", 15);
    abi.assertVtableSlot(IDXGIDevice3Vtbl, "EnqueueSetEvent", 16);
    abi.assertVtableSlot(IDXGIDevice3Vtbl, "Trim", 17);
}

/// Immediate/deferred D3D11 device context (exact COM slot ordering for core pipeline commands).
pub const Context = extern struct {
    lpVtbl: *const ContextVtbl = &context_vtbl,
    refs: abi.ComRefCount = .{},
    parent_device: ?*Device = null,
    topology: d3d.D3D_PRIMITIVE_TOPOLOGY = .TRIANGLELIST,
    viewport_count: u32 = 0,
    viewports: [16]d3d.D3D11_VIEWPORT = @splat(.{}),
    scissor_count: u32 = 0,
    scissors: [16]d3d.D3D11_RECT = @splat(.{}),
    bound_rtvs: [8]?*res.View = @splat(null),
    bound_dsv: ?*res.View = null,
    bound_vs: ?*res.Shader = null,
    bound_gs: ?*res.Shader = null,
    bound_ps: ?*res.Shader = null,
    bound_cs: ?*res.Shader = null,
    bound_il: ?*res.StateObject = null,
    bound_blend: ?*res.StateObject = null,
    blend_factor: [4]f32 = .{ 1, 1, 1, 1 },
    sample_mask: u32 = 0xFFFF_FFFF,
    bound_ds: ?*res.StateObject = null,
    stencil_ref: u32 = 0,
    bound_rs: ?*res.StateObject = null,
    bound_vbs: [executor.MAX_BOUND_VBS]?*res.Buffer = @splat(null),
    vb_strides: [executor.MAX_BOUND_VBS]u32 = @splat(0),
    vb_offsets: [executor.MAX_BOUND_VBS]u32 = @splat(0),
    bound_ib: ?*res.Buffer = null,
    ib_format: dxgi.DXGI_FORMAT = .R16_UINT,
    ib_offset: u32 = 0,
    bound_vs_cbs: [executor.MAX_BOUND_CBS]?*res.Buffer = @splat(null),
    bound_vs_cb_offsets: [executor.MAX_BOUND_CBS]u32 = @splat(0),
    bound_vs_cb_ranges: [executor.MAX_BOUND_CBS]u32 = @splat(0),
    bound_gs_cbs: [executor.MAX_BOUND_CBS]?*res.Buffer = @splat(null),
    bound_gs_cb_offsets: [executor.MAX_BOUND_CBS]u32 = @splat(0),
    bound_gs_cb_ranges: [executor.MAX_BOUND_CBS]u32 = @splat(0),
    bound_ps_cbs: [executor.MAX_BOUND_CBS]?*res.Buffer = @splat(null),
    bound_ps_cb_offsets: [executor.MAX_BOUND_CBS]u32 = @splat(0),
    bound_ps_cb_ranges: [executor.MAX_BOUND_CBS]u32 = @splat(0),
    bound_cs_cbs: [executor.MAX_BOUND_CBS]?*res.Buffer = @splat(null),
    bound_cs_cb_offsets: [executor.MAX_BOUND_CBS]u32 = @splat(0),
    bound_cs_cb_ranges: [executor.MAX_BOUND_CBS]u32 = @splat(0),
    bound_vs_srvs: [executor.MAX_BOUND_SRVS]?*res.View = @splat(null),
    bound_vs_samplers: [executor.MAX_BOUND_SAMPLERS]?*res.StateObject = @splat(null),
    bound_gs_srvs: [executor.MAX_BOUND_SRVS]?*res.View = @splat(null),
    bound_gs_samplers: [executor.MAX_BOUND_SAMPLERS]?*res.StateObject = @splat(null),
    bound_ps_srvs: [executor.MAX_BOUND_SRVS]?*res.View = @splat(null),
    bound_ps_samplers: [executor.MAX_BOUND_SAMPLERS]?*res.StateObject = @splat(null),
    bound_cs_srvs: [executor.MAX_BOUND_SRVS]?*res.View = @splat(null),
    bound_cs_samplers: [executor.MAX_BOUND_SAMPLERS]?*res.StateObject = @splat(null),
    bound_cs_uavs: [executor.MAX_BOUND_UAVS]?*res.View = @splat(null),
    bound_om_uavs: [executor.MAX_BOUND_UAVS]?*res.View = @splat(null),
    vs_cb_mask: u16 = 0,
    gs_cb_mask: u16 = 0,
    ps_cb_mask: u16 = 0,
    cs_cb_mask: u16 = 0,
    vs_srv_mask: u32 = 0,
    gs_srv_mask: u32 = 0,
    ps_srv_mask: u32 = 0,
    cs_srv_mask: u32 = 0,
    vs_samp_mask: u16 = 0,
    gs_samp_mask: u16 = 0,
    ps_samp_mask: u16 = 0,
    cs_samp_mask: u16 = 0,
    cs_uav_mask: u8 = 0,
    om_uav_mask: u8 = 0,
    draw_calls: u64 = 0,
    gpu_draws_executed: u64 = 0,
    dispatch_calls: u64 = 0,
    clear_calls: u64 = 0,

    pub fn create(parent: *Device) ?*Context {
        const self = std.heap.page_allocator.create(Context) catch return null;
        self.* = .{ .parent_device = parent };
        return self;
    }

    fn fromOpaque(p: *anyopaque) *Context {
        return @ptrCast(@alignCast(p));
    }

    fn qi(self_raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (riid.eql(abi.IID.IUnknown) or
            riid.eql(abi.IID.ID3D11DeviceContext) or
            riid.eql(abi.IID.ID3D11DeviceContext1))
        {
            _ = self.refs.addRef();
            ppv.* = self;
            return HResult.S_OK;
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
    fn getDevice(self_raw: *anyopaque, out: *?*anyopaque) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        if (self.parent_device) |d| {
            _ = d.refs.addRef();
            out.* = d;
        } else {
            out.* = null;
        }
    }
    fn getPriv(_: *anyopaque, _: *const abi.Guid, _: *u32, _: ?*anyopaque) callconv(win_cc) i32 {
        return HResult.DXGI_ERROR_NOT_FOUND;
    }
    fn setPriv(_: *anyopaque, _: *const abi.Guid, _: u32, _: ?*const anyopaque) callconv(win_cc) i32 {
        return HResult.S_OK;
    }
    fn setPrivIface(_: *anyopaque, _: *const abi.Guid, _: ?*const anyopaque) callconv(win_cc) i32 {
        return HResult.S_OK;
    }

    fn setConstantBuffersCommon(
        cbs: *[executor.MAX_BOUND_CBS]?*res.Buffer,
        offsets: *[executor.MAX_BOUND_CBS]u32,
        ranges: *[executor.MAX_BOUND_CBS]u32,
        mask: *u16,
        start_slot: u32,
        num_buffers: u32,
        buffers: ?[*]const ?*anyopaque,
        first_constants: ?[*]const u32,
        num_constants: ?[*]const u32,
    ) void {
        for (0..num_buffers) |i| {
            const slot = start_slot + i;
            if (slot >= executor.MAX_BOUND_CBS) break;
            const buf: ?*res.Buffer = if (buffers) |arr| (if (arr[i]) |p| @ptrCast(@alignCast(p)) else null) else null;
            cbs[slot] = buf;
            offsets[slot] = if (first_constants) |fc| fc[i] *| 16 else 0;
            ranges[slot] = if (num_constants) |nc| nc[i] *| 16 else 0;
            const bit: u16 = @as(u16, 1) << @intCast(slot);
            if (buf != null) mask.* |= bit else mask.* &= ~bit;
        }
    }

    fn setSlotArrayCommon(
        comptime T: type,
        comptime max_slots: usize,
        comptime MaskT: type,
        dst: *[max_slots]?*T,
        mask: *MaskT,
        start_slot: u32,
        count: u32,
        ptrs: ?[*]const ?*anyopaque,
    ) void {
        for (0..count) |i| {
            const slot = start_slot + i;
            if (slot >= max_slots) break;
            const obj: ?*T = if (ptrs) |arr| (if (arr[i]) |p| @ptrCast(@alignCast(p)) else null) else null;
            dst[slot] = obj;
            const bit: MaskT = @as(MaskT, 1) << @intCast(slot);
            if (obj != null) mask.* |= bit else mask.* &= ~bit;
        }
    }

    fn vsSetConstantBuffers(self_raw: *anyopaque, start_slot: u32, num_buffers: u32, buffers: ?[*]const ?*anyopaque) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        setConstantBuffersCommon(&self.bound_vs_cbs, &self.bound_vs_cb_offsets, &self.bound_vs_cb_ranges, &self.vs_cb_mask, start_slot, num_buffers, buffers, null, null);
    }
    fn vsSetShaderResources(self_raw: *anyopaque, start_slot: u32, num_views: u32, views: ?[*]const ?*anyopaque) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        setSlotArrayCommon(res.View, executor.MAX_BOUND_SRVS, u32, &self.bound_vs_srvs, &self.vs_srv_mask, start_slot, num_views, views);
    }
    fn vsSetSamplers(self_raw: *anyopaque, start_slot: u32, num_samplers: u32, samplers: ?[*]const ?*anyopaque) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        setSlotArrayCommon(res.StateObject, executor.MAX_BOUND_SAMPLERS, u16, &self.bound_vs_samplers, &self.vs_samp_mask, start_slot, num_samplers, samplers);
    }
    fn gsSetConstantBuffers(self_raw: *anyopaque, start_slot: u32, num_buffers: u32, buffers: ?[*]const ?*anyopaque) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        setConstantBuffersCommon(&self.bound_gs_cbs, &self.bound_gs_cb_offsets, &self.bound_gs_cb_ranges, &self.gs_cb_mask, start_slot, num_buffers, buffers, null, null);
    }
    fn gsSetConstantBuffers1(self_raw: *anyopaque, start_slot: u32, num_buffers: u32, buffers: ?[*]const ?*anyopaque, first_c: ?[*]const u32, num_c: ?[*]const u32) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        setConstantBuffersCommon(&self.bound_gs_cbs, &self.bound_gs_cb_offsets, &self.bound_gs_cb_ranges, &self.gs_cb_mask, start_slot, num_buffers, buffers, first_c, num_c);
    }
    fn gsSetShader(self_raw: *anyopaque, gs: ?*anyopaque, _: ?*const anyopaque, _: u32) callconv(win_cc) void {
        fromOpaque(self_raw).bound_gs = if (gs) |p| @ptrCast(@alignCast(p)) else null;
    }
    fn gsSetShaderResources(self_raw: *anyopaque, start_slot: u32, num_views: u32, views: ?[*]const ?*anyopaque) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        setSlotArrayCommon(res.View, executor.MAX_BOUND_SRVS, u32, &self.bound_gs_srvs, &self.gs_srv_mask, start_slot, num_views, views);
    }
    fn gsSetSamplers(self_raw: *anyopaque, start_slot: u32, num_samplers: u32, samplers: ?[*]const ?*anyopaque) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        setSlotArrayCommon(res.StateObject, executor.MAX_BOUND_SAMPLERS, u16, &self.bound_gs_samplers, &self.gs_samp_mask, start_slot, num_samplers, samplers);
    }
    fn psSetShaderResources(self_raw: *anyopaque, start_slot: u32, num_views: u32, views: ?[*]const ?*anyopaque) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        setSlotArrayCommon(res.View, executor.MAX_BOUND_SRVS, u32, &self.bound_ps_srvs, &self.ps_srv_mask, start_slot, num_views, views);
    }
    fn psSetShader(self_raw: *anyopaque, ps: ?*anyopaque, _: ?*const anyopaque, _: u32) callconv(win_cc) void {
        fromOpaque(self_raw).bound_ps = if (ps) |p| @ptrCast(@alignCast(p)) else null;
    }
    fn psSetSamplers(self_raw: *anyopaque, start_slot: u32, num_samplers: u32, samplers: ?[*]const ?*anyopaque) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        setSlotArrayCommon(res.StateObject, executor.MAX_BOUND_SAMPLERS, u16, &self.bound_ps_samplers, &self.ps_samp_mask, start_slot, num_samplers, samplers);
    }
    fn vsSetShader(self_raw: *anyopaque, vs: ?*anyopaque, _: ?*const anyopaque, _: u32) callconv(win_cc) void {
        fromOpaque(self_raw).bound_vs = if (vs) |p| @ptrCast(@alignCast(p)) else null;
    }

    fn executeDrawCommon(
        self: *Context,
        indexed: bool,
        count: u32,
        instance_count: u32,
        start: u32,
        base_vertex: i32,
        first_instance: u32,
        indirect_buf: ?*res.Buffer,
        indirect_offset: u32,
    ) void {
        const prof_on = trace.profileEnabled();
        const t_ctx0 = if (prof_on) trace.nowTicks() else 0;
        self.draw_calls += 1;
        const vs = self.bound_vs orelse return;
        const ps = self.bound_ps;
        if (vs.spirvWords().len == 0) {
            if (self.draw_calls <= 20) {
                trace.log("bitters-draw: skipped #{d} empty vs spirv\n", .{self.draw_calls});
            }
            return;
        }
        if (ps) |p| {
            if (p.spirvWords().len == 0) {
                if (self.draw_calls <= 20) {
                    trace.log("bitters-draw: skipped #{d} empty ps spirv\n", .{self.draw_calls});
                }
                return;
            }
        }

        const Header = extern struct { lpVtbl: usize, tag: res.ResourceTag };
        var rtv_texs: [executor.MAX_BOUND_RTVS]?*res.Texture2D = @splat(null);
        var rtv_tex3ds: [executor.MAX_BOUND_RTVS]?*res.Texture3D = @splat(null);
        var rtv_views: [executor.MAX_BOUND_RTVS]?*res.View = @splat(null);
        var rtv_count: u32 = 0;
        for (0..executor.MAX_BOUND_RTVS) |i| {
            if (self.bound_rtvs[i]) |rtv| {
                if (rtv.resource) |rtv_res| {
                    const rhdr: *const Header = @ptrCast(@alignCast(rtv_res));
                    if (rhdr.tag == .texture2d) {
                        rtv_texs[i] = @ptrCast(@alignCast(rtv_res));
                        rtv_views[i] = rtv;
                        rtv_count = @intCast(i + 1);
                    } else if (rhdr.tag == .texture3d) {
                        rtv_tex3ds[i] = @ptrCast(@alignCast(rtv_res));
                        rtv_views[i] = rtv;
                        rtv_count = @intCast(i + 1);
                    }
                }
            }
        }

        var dsv_tex: ?*res.Texture2D = null;
        if (self.bound_dsv) |dsv| {
            if (dsv.resource) |dres| {
                const dhdr: *const Header = @ptrCast(@alignCast(dres));
                if (dhdr.tag == .texture2d) dsv_tex = @ptrCast(@alignCast(dres));
            }
        }
        if (rtv_count == 0 and dsv_tex == null and self.om_uav_mask == 0) {
            return;
        }
        const policy = game_fixes.activePolicy();
        if (ps == null) {
            if (dsv_tex == null or !policy.enable_depth_only_null_ps) {
                return;
            }
            // Depth-only pass with null PS: suppress color attachments so depth/stencil writes still execute.
            rtv_count = 0;
            rtv_texs = @splat(null);
            rtv_tex3ds = @splat(null);
            rtv_views = @splat(null);
        }

        const dev = self.parent_device orelse return;
        const gpu = dev.ensureGpuDevice() orelse return;

        const draw_state = executor.DrawStateRef{
            .indexed = indexed,
            .count = count,
            .instance_count = @max(instance_count, 1),
            .start = start,
            .base_vertex = base_vertex,
            .first_instance = first_instance,
            .topology = self.topology,
            .vs = vs,
            .gs = if (policy.enable_geometry_shaders) self.bound_gs else null,
            .ps = ps,
            .il = self.bound_il,
            .vbs = &self.bound_vbs,
            .vb_strides = &self.vb_strides,
            .vb_offsets = &self.vb_offsets,
            .ib = self.bound_ib,
            .ib_format = self.ib_format,
            .ib_offset = self.ib_offset,
            .vs_cbs = &self.bound_vs_cbs,
            .vs_cb_offsets = &self.bound_vs_cb_offsets,
            .vs_cb_ranges = &self.bound_vs_cb_ranges,
            .gs_cbs = &self.bound_gs_cbs,
            .gs_cb_offsets = &self.bound_gs_cb_offsets,
            .gs_cb_ranges = &self.bound_gs_cb_ranges,
            .ps_cbs = &self.bound_ps_cbs,
            .ps_cb_offsets = &self.bound_ps_cb_offsets,
            .ps_cb_ranges = &self.bound_ps_cb_ranges,
            .vs_srvs = &self.bound_vs_srvs,
            .vs_samplers = &self.bound_vs_samplers,
            .gs_srvs = &self.bound_gs_srvs,
            .gs_samplers = &self.bound_gs_samplers,
            .ps_srvs = &self.bound_ps_srvs,
            .ps_samplers = &self.bound_ps_samplers,
            .om_uavs = &self.bound_om_uavs,
            .vs_cb_mask = self.vs_cb_mask,
            .gs_cb_mask = self.gs_cb_mask,
            .ps_cb_mask = self.ps_cb_mask,
            .vs_srv_mask = self.vs_srv_mask,
            .gs_srv_mask = self.gs_srv_mask,
            .ps_srv_mask = self.ps_srv_mask,
            .vs_samp_mask = self.vs_samp_mask,
            .gs_samp_mask = self.gs_samp_mask,
            .ps_samp_mask = self.ps_samp_mask,
            .om_uav_mask = self.om_uav_mask,
            .has_slot_masks = true,
            .rtv_count = rtv_count,
            .rtv_texs = &rtv_texs,
            .rtv_tex3ds = &rtv_tex3ds,
            .rtv_views = &rtv_views,
            .dsv_tex = dsv_tex,
            .dsv_view = self.bound_dsv,
            .indirect_buf = indirect_buf,
            .indirect_offset = indirect_offset,
            .rasterizer = self.bound_rs,
            .depth_stencil = self.bound_ds,
            .stencil_ref = self.stencil_ref,
            .blend = self.bound_blend,
            .blend_factor = self.blend_factor,
            .viewport = if (self.viewport_count > 0) self.viewports[0] else null,
            .scissor = if (self.scissor_count > 0) self.scissors[0] else null,
        };
        if (game_fixes.activeHooks().on_draw != null) {
            var draw_hook = game_fixes.DrawHookInfo{
                .indexed = indexed,
                .count = count,
                .instance_count = @max(instance_count, 1),
                .start = start,
                .base_vertex = base_vertex,
                .rtv_count = rtv_count,
                .has_dsv = dsv_tex != null,
                .has_ps = ps != null,
                .has_gs = draw_state.gs != null,
                .is_indirect = indirect_buf != null,
                .om_uav_mask = self.om_uav_mask,
                .ps_srv_mask = self.ps_srv_mask,
                .rt0_width = if (rtv_texs[0]) |t| t.desc.Width else if (rtv_tex3ds[0]) |t3| t3.desc.Width else 0,
                .rt0_height = if (rtv_texs[0]) |t| t.desc.Height else if (rtv_tex3ds[0]) |t3| t3.desc.Height else 0,
                .rt0_depth = if (rtv_tex3ds[0]) |t3| t3.desc.Depth else 1,
                .rt0_format = if (rtv_texs[0]) |t| @intFromEnum(t.desc.Format) else if (rtv_tex3ds[0]) |t3| @intFromEnum(t3.desc.Format) else 0,
                .rt0_mip = if (rtv_views[0]) |v| v.rtv_desc.u0 else 0,
                .rt0_is_3d = rtv_tex3ds[0] != null,
                .dsv_width = if (dsv_tex) |d| d.desc.Width else 0,
                .dsv_height = if (dsv_tex) |d| d.desc.Height else 0,
                .dsv_format = if (dsv_tex) |d| @intFromEnum(d.desc.Format) else 0,
                .ctx_opaque = @ptrCast(self),
                .rtv_texs_opaque = @ptrCast(&rtv_texs),
                .rtv_tex3ds_opaque = @ptrCast(&rtv_tex3ds),
                .dsv_tex_opaque = if (dsv_tex) |d| @ptrCast(d) else null,
                .vs_opaque = @ptrCast(vs),
                .ps_opaque = if (ps) |p| @ptrCast(p) else null,
                .draw_state_opaque = @ptrCast(&draw_state),
            };
            game_fixes.onDraw(&draw_hook);
            if (draw_hook.skip_draw) return;
        }
        if (gpu.recordDrawRef(&draw_state)) {
            self.gpu_draws_executed += 1;
        } else |err| {
            if (self.draw_calls <= 30 or (self.draw_calls % 200) == 0) {
                const w: u32 = if (rtv_texs[0]) |t| t.desc.Width else if (rtv_tex3ds[0]) |t3| t3.desc.Width else if (dsv_tex) |d| d.desc.Width else 0;
                const h: u32 = if (rtv_texs[0]) |t| t.desc.Height else if (rtv_tex3ds[0]) |t3| t3.desc.Height else if (dsv_tex) |d| d.desc.Height else 0;
                const f: u32 = if (rtv_texs[0]) |t| @intFromEnum(t.desc.Format) else if (rtv_tex3ds[0]) |t3| @intFromEnum(t3.desc.Format) else if (dsv_tex) |d| @intFromEnum(d.desc.Format) else 0;
                trace.log("bitters-draw: recordDraw #{d} FAILED err={s} rt={d}x{d} fmt={d} cnt={d} idx={d}\n", .{
                    self.draw_calls, @errorName(err), w, h, f, count, @as(u32, if (indexed) 1 else 0),
                });
            }
        }
        if (prof_on) gpu.prof_ctx_draw_ticks += trace.nowTicks() - t_ctx0;
    }

    fn drawIndexed(self_raw: *anyopaque, index_count: u32, start_index: u32, base_vertex: i32) callconv(win_cc) void {
        fromOpaque(self_raw).executeDrawCommon(true, index_count, 1, start_index, base_vertex, 0, null, 0);
    }
    fn draw(self_raw: *anyopaque, vertex_count: u32, start_vertex: u32) callconv(win_cc) void {
        fromOpaque(self_raw).executeDrawCommon(false, vertex_count, 1, start_vertex, 0, 0, null, 0);
    }
    fn drawIndexedInstanced(self_raw: *anyopaque, index_count: u32, instance_count: u32, start_index: u32, base_vertex: i32, first_instance: u32) callconv(win_cc) void {
        fromOpaque(self_raw).executeDrawCommon(true, index_count, instance_count, start_index, base_vertex, first_instance, null, 0);
    }
    fn drawInstanced(self_raw: *anyopaque, vertex_count: u32, instance_count: u32, start_vertex: u32, first_instance: u32) callconv(win_cc) void {
        fromOpaque(self_raw).executeDrawCommon(false, vertex_count, instance_count, start_vertex, 0, first_instance, null, 0);
    }
    fn drawIndexedInstancedIndirect(self_raw: *anyopaque, buf_raw: ?*anyopaque, offset: u32) callconv(win_cc) void {
        const b = buf_raw orelse return;
        const ib: *res.Buffer = @ptrCast(@alignCast(b));
        fromOpaque(self_raw).executeDrawCommon(true, 0, 1, 0, 0, 0, ib, offset);
    }
    fn drawInstancedIndirect(self_raw: *anyopaque, buf_raw: ?*anyopaque, offset: u32) callconv(win_cc) void {
        const b = buf_raw orelse return;
        const ib: *res.Buffer = @ptrCast(@alignCast(b));
        fromOpaque(self_raw).executeDrawCommon(false, 0, 1, 0, 0, 0, ib, offset);
    }
    fn generateMips(self_raw: *anyopaque, srv_raw: ?*anyopaque) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        const v_p = srv_raw orelse return;
        const view: *res.View = @ptrCast(@alignCast(v_p));
        const res_unk = view.resource orelse return;
        const Header = extern struct { lpVtbl: usize, tag: res.ResourceTag };
        const hdr: *const Header = @ptrCast(@alignCast(res_unk));
        if (hdr.tag != .texture2d) return;
        const tex: *res.Texture2D = @ptrCast(@alignCast(res_unk));
        const dev = self.parent_device orelse return;
        const gpu = dev.ensureGpuDevice() orelse return;
        gpu.recordGenerateMips(tex) catch {};
    }
    fn map(self_raw: *anyopaque, resource_raw: ?*anyopaque, subresource: u32, map_type: d3d.D3D11_MAP, map_flags: u32, mapped: ?*d3d.D3D11_MAPPED_SUBRESOURCE) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        const prof_on = trace.profileEnabled();
        const t_map0 = if (prof_on) trace.nowTicks() else 0;
        defer if (prof_on) {
            if (self.parent_device) |dev| {
                if (dev.gpu_dev) |gp| {
                    const gpu: *executor.GpuDevice = @ptrCast(@alignCast(gp));
                    gpu.prof_map_ticks += trace.nowTicks() - t_map0;
                    gpu.prof_map_calls += 1;
                }
            }
        };
        const r = resource_raw orelse return HResult.E_INVALIDARG;
        const out = mapped orelse return HResult.E_POINTER;
        // Both Buffer and Texture2D store ResourceTag right after lpVtbl.
        const Header = extern struct { lpVtbl: usize, tag: res.ResourceTag };
        const hdr: *const Header = @ptrCast(@alignCast(r));
        switch (hdr.tag) {
            .buffer => {
                const b: *res.Buffer = @ptrCast(@alignCast(r));
                if (b.rb_pending) {
                    if (self.parent_device) |dev| {
                        if (dev.gpu_dev) |gp| {
                            const gpu: *executor.GpuDevice = @ptrCast(@alignCast(gp));
                            const do_not_wait = (map_flags & 0x100000) != 0;
                            if (!gpu.finishBufferStagingReadback(b, do_not_wait)) {
                                return HResult.DXGI_ERROR_WAS_STILL_DRAWING;
                            }
                        }
                    }
                }
                if (map_type == .WRITE_DISCARD or map_type == .WRITE_NO_OVERWRITE) {
                    if (self.parent_device) |dev| {
                        if (dev.gpu_dev) |gp| {
                            const gpu: *executor.GpuDevice = @ptrCast(@alignCast(gp));
                            if (gpu.mapBufferForCpu(b, map_type)) |mapped_ptr| {
                                out.* = .{ .pData = mapped_ptr, .RowPitch = b.desc.ByteWidth, .DepthPitch = b.desc.ByteWidth };
                                return HResult.S_OK;
                            }
                        }
                    }
                }
                if (map_type == .READ) {
                    const src = b.cpuReadableSlice();
                    out.* = .{ .pData = src.ptr, .RowPitch = b.desc.ByteWidth, .DepthPitch = b.desc.ByteWidth };
                    return HResult.S_OK;
                }
                if (b.direct_mapped) {
                    const src = b.cpuReadableSlice();
                    const dst = b.slice();
                    const n = @min(dst.len, src.len);
                    if (n > 0 and dst.ptr != src.ptr) @memcpy(dst[0..n], src[0..n]);
                    b.direct_mapped = false;
                    b.active_is_ring = false;
                }
                b.gpu_dirty = true;
                b.vk_stale = true;
                out.* = .{ .pData = b.data_ptr, .RowPitch = b.desc.ByteWidth, .DepthPitch = b.desc.ByteWidth };
                return HResult.S_OK;
            },
            .texture2d => {
                const t: *res.Texture2D = @ptrCast(@alignCast(r));
                if (t.rb_pending) {
                    if (self.parent_device) |dev| {
                        if (dev.gpu_dev) |gp| {
                            const gpu: *executor.GpuDevice = @ptrCast(@alignCast(gp));
                            const do_not_wait = (map_flags & 0x100000) != 0;
                            if (!gpu.finishStagingReadback(t, do_not_wait)) {
                                return HResult.DXGI_ERROR_WAS_STILL_DRAWING;
                            }
                        }
                    }
                }
                if (t.cpu_stale) {
                    if (self.parent_device) |dev| {
                        if (dev.gpu_dev) |gp| {
                            const gpu: *executor.GpuDevice = @ptrCast(@alignCast(gp));
                            gpu.readbackTextureToCpu(t);
                        }
                    }
                }
                if (subresource > 0) {
                    _ = t.ensureSubresourceBacking();
                    if (t.subresourceInfo(subresource)) |si| {
                        if (t.data_ptr) |base_p| {
                            out.* = .{
                                .pData = base_p + si.offset,
                                .RowPitch = si.row_pitch,
                                .DepthPitch = @intCast(si.byte_len),
                            };
                            return HResult.S_OK;
                        }
                    }
                    return HResult.E_INVALIDARG;
                }
                out.* = .{ .pData = t.data_ptr, .RowPitch = t.row_pitch, .DepthPitch = @intCast(t.data_len) };
                return HResult.S_OK;
            },
            .texture3d => {
                const t3: *res.Texture3D = @ptrCast(@alignCast(r));
                if (map_type == .WRITE_DISCARD) {
                    if (t3.slice().len > 0) @memset(t3.slice(), 0);
                    t3.cpu_stale = false;
                } else if (t3.cpu_stale or (t3.vk_image != 0 and t3.has_contents and !t3.gpu_dirty)) {
                    if (self.parent_device) |dev| {
                        if (dev.gpu_dev) |gp| {
                            const gpu: *executor.GpuDevice = @ptrCast(@alignCast(gp));
                            const mip = @min(subresource, @max(t3.vk_mip_levels, 1) - 1);
                            const mw = res.mipDim(t3.desc.Width, mip);
                            const mh = res.mipDim(t3.desc.Height, mip);
                            const md = res.mipDim(t3.desc.Depth, mip);
                            if (subresource == 0) {
                                _ = gpu.readbackTexture3DSubresourceToCpu(t3, 0, 0, 0, t3, mip, 0, 0, 0, mw, mh, md);
                            }
                        }
                    }
                }
                out.* = .{ .pData = t3.data_ptr, .RowPitch = t3.row_pitch, .DepthPitch = t3.depth_pitch };
                return HResult.S_OK;
            },
        }
    }
    fn unmap(self_raw: *anyopaque, resource_raw: ?*anyopaque, subresource: u32) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        const r = resource_raw orelse return;
        const Header = extern struct { lpVtbl: usize, tag: res.ResourceTag };
        const hdr: *const Header = @ptrCast(@alignCast(r));
        switch (hdr.tag) {
            .buffer => {
                const b: *res.Buffer = @ptrCast(@alignCast(r));
                if (b.direct_mapped) {
                    if (self.parent_device) |dev| {
                        if (dev.gpu_dev) |gp| {
                            const gpu: *executor.GpuDevice = @ptrCast(@alignCast(gp));
                            gpu.unmapBufferForCpu(b);
                            return;
                        }
                    }
                }
                b.gpu_dirty = true;
                b.vk_stale = true;
            },
            .texture2d => {
                const t: *res.Texture2D = @ptrCast(@alignCast(r));
                if (t.desc.Usage != .STAGING and (subresource > 0 or t.desc.MipLevels > 1 or t.desc.ArraySize > 1)) {
                    const mips = @max(t.desc.MipLevels, 1);
                    const mip = subresource % mips;
                    const slice_idx = subresource / mips;
                    if (self.parent_device) |dev| {
                        if (dev.gpu_dev) |gp| {
                            const gpu: *executor.GpuDevice = @ptrCast(@alignCast(gp));
                            if (t.subresourceInfo(subresource)) |si| {
                                if (t.data_ptr) |base_p| {
                                    if (gpu.uploadTexture2DSubresource(t, mip, slice_idx, null, base_p + si.offset, si.row_pitch)) |_| {
                                        return;
                                    } else |_| {}
                                }
                            }
                        }
                    }
                }
                t.has_contents = true;
                t.gpu_dirty = true;
                t.cpu_stale = false;
            },
            .texture3d => {
                const t3: *res.Texture3D = @ptrCast(@alignCast(r));
                // Leave a GPU-authored volume alone when Map could not refresh the CPU mirror.
                if (t3.cpu_stale) return;
                t3.has_contents = true;
                t3.gpu_dirty = true;
            },
        }
    }
    fn psSetConstantBuffers(self_raw: *anyopaque, start_slot: u32, num_buffers: u32, buffers: ?[*]const ?*anyopaque) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        setConstantBuffersCommon(&self.bound_ps_cbs, &self.bound_ps_cb_offsets, &self.bound_ps_cb_ranges, &self.ps_cb_mask, start_slot, num_buffers, buffers, null, null);
    }
    fn iaSetInputLayout(self_raw: *anyopaque, il: ?*anyopaque) callconv(win_cc) void {
        fromOpaque(self_raw).bound_il = if (il) |p| @ptrCast(@alignCast(p)) else null;
    }
    fn iaSetVertexBuffers(self_raw: *anyopaque, start_slot: u32, num_buffers: u32, buffers: ?[*]const ?*anyopaque, strides: ?[*]const u32, offsets: ?[*]const u32) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        for (0..num_buffers) |i| {
            const slot = start_slot + i;
            if (slot >= executor.MAX_BOUND_VBS) break;
            self.bound_vbs[slot] = if (buffers) |arr| (if (arr[i]) |p| @ptrCast(@alignCast(p)) else null) else null;
            self.vb_strides[slot] = if (strides) |s| s[i] else 0;
            self.vb_offsets[slot] = if (offsets) |o| o[i] else 0;
        }
    }
    fn iaSetIndexBuffer(self_raw: *anyopaque, buffer: ?*anyopaque, format: dxgi.DXGI_FORMAT, offset: u32) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        self.bound_ib = if (buffer) |p| @ptrCast(@alignCast(p)) else null;
        self.ib_format = format;
        self.ib_offset = offset;
    }
    fn iaSetPrimitiveTopology(self_raw: *anyopaque, topo: d3d.D3D_PRIMITIVE_TOPOLOGY) callconv(win_cc) void {
        fromOpaque(self_raw).topology = topo;
    }
    fn setRenderTargetsOnly(self: *Context, num: u32, rtvs: ?[*]const ?*anyopaque, dsv: ?*anyopaque) void {
        self.bound_rtvs = @splat(null);
        const count = @min(num, 8);
        if (rtvs) |arr| {
            for (0..count) |i| {
                self.bound_rtvs[i] = if (arr[i]) |p| @ptrCast(@alignCast(p)) else null;
            }
        }
        self.bound_dsv = if (dsv) |p| @ptrCast(@alignCast(p)) else null;
    }
    fn omSetRenderTargets(self_raw: *anyopaque, num: u32, rtvs: ?[*]const ?*anyopaque, dsv: ?*anyopaque) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        setRenderTargetsOnly(self, num, rtvs, dsv);
        self.bound_om_uavs = @splat(null);
        self.om_uav_mask = 0;
    }
    fn applyUavInitialCounts(self: *Context, num_uavs: u32, uavs: ?[*]const ?*anyopaque, init_counts: ?[*]const u32) void {
        const ic = init_counts orelse return;
        const ua = uavs orelse return;
        const count = @min(num_uavs, executor.MAX_BOUND_UAVS);
        for (0..count) |i| {
            const val = ic[i];
            if (val == 0xFFFF_FFFF) continue;
            const vp = ua[i] orelse continue;
            const v: *res.View = @ptrCast(@alignCast(vp));
            const cb = v.ensureCounterBuffer() orelse continue;
            std.mem.writeInt(u32, cb.slice()[0..4], val, .little);
            if (self.parent_device) |dev| {
                if (dev.ensureGpuDevice()) |gpu| {
                    if (gpu.recordFillBufferUav(cb, val)) |_| continue else |_| {}
                }
            }
            cb.gpu_dirty = true;
            cb.vk_stale = true;
        }
    }
    fn omSetRenderTargetsAndUavs(
        self_raw: *anyopaque,
        num_rtvs: u32,
        rtvs: ?[*]const ?*anyopaque,
        dsv: ?*anyopaque,
        uav_start_slot: u32,
        num_uavs: u32,
        uavs: ?[*]const ?*anyopaque,
        init_counts: ?*const u32,
    ) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        if (num_rtvs != 0xFFFF_FFFF) { // D3D11_KEEP_RENDER_TARGETS_AND_DEPTH_STENCIL
            setRenderTargetsOnly(self, num_rtvs, rtvs, dsv);
        }
        if (uav_start_slot != 0xFFFF_FFFF) { // D3D11_KEEP_UNORDERED_ACCESS_VIEWS
            self.bound_om_uavs = @splat(null);
            self.om_uav_mask = 0;
            if (num_uavs != 0xFFFF_FFFF and uav_start_slot < executor.MAX_BOUND_UAVS) {
                setSlotArrayCommon(res.View, executor.MAX_BOUND_UAVS, u8, &self.bound_om_uavs, &self.om_uav_mask, uav_start_slot, num_uavs, uavs);
                if (init_counts) |ic| applyUavInitialCounts(self, num_uavs, uavs, @ptrCast(ic));
            }
        }
    }
    fn resolveSubresource(
        self_raw: *anyopaque,
        dst_raw: ?*anyopaque,
        dst_sub: u32,
        src_raw: ?*anyopaque,
        src_sub: u32,
        _: u32,
    ) callconv(win_cc) void {
        copySubresourceRegion(self_raw, dst_raw, dst_sub, 0, 0, 0, src_raw, src_sub, null);
    }
    fn omSetBlendState(self_raw: *anyopaque, state_raw: ?*anyopaque, blend_factor: ?*const [4]f32, sample_mask: u32) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        self.bound_blend = if (state_raw) |p| @ptrCast(@alignCast(p)) else null;
        self.blend_factor = if (blend_factor) |bf| bf.* else .{ 1, 1, 1, 1 };
        self.sample_mask = sample_mask;
    }
    fn omSetDepthStencilState(self_raw: *anyopaque, state_raw: ?*anyopaque, stencil_ref: u32) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        self.bound_ds = if (state_raw) |p| @ptrCast(@alignCast(p)) else null;
        self.stencil_ref = stencil_ref;
    }
    fn rsSetState(self_raw: *anyopaque, state_raw: ?*anyopaque) callconv(win_cc) void {
        fromOpaque(self_raw).bound_rs = if (state_raw) |p| @ptrCast(@alignCast(p)) else null;
    }
    fn rsSetViewports(self_raw: *anyopaque, num: u32, vps: ?[*]const d3d.D3D11_VIEWPORT) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        const count = @min(num, 16);
        self.viewport_count = count;
        if (vps) |arr| {
            for (0..count) |i| self.viewports[i] = arr[i];
        }
    }
    fn rsSetScissorRects(self_raw: *anyopaque, num: u32, rects: ?[*]const d3d.D3D11_RECT) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        const count = @min(num, 16);
        self.scissor_count = count;
        if (rects) |arr| {
            for (0..count) |i| self.scissors[i] = arr[i];
        }
    }
    fn clearRenderTargetView(self_raw: *anyopaque, rtv_raw: ?*anyopaque, color: *const [4]f32) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        self.clear_calls += 1;
        const rtv_p = rtv_raw orelse return;
        const view: *res.View = @ptrCast(@alignCast(rtv_p));
        const res_unk = view.resource orelse return;
        const Header = extern struct { lpVtbl: usize, tag: res.ResourceTag };
        const hdr: *const Header = @ptrCast(@alignCast(res_unk));
        if (hdr.tag == .texture2d) {
            const tex: *res.Texture2D = @ptrCast(@alignCast(res_unk));
            const is_sub_view = (view.rtv_desc.ViewDimension == 3 or view.rtv_desc.ViewDimension == 5 or view.rtv_desc.ViewDimension == 7) or
                (view.rtv_desc.u0 > 0) or (tex.desc.MipLevels > 1) or (tex.desc.ArraySize > 1);
            if (is_sub_view) {
                if (game_fixes.activeHooks().on_clear != null) {
                    var clr_hook = game_fixes.ClearHookInfo{
                        .is_depth = false,
                        .width = tex.desc.Width,
                        .height = tex.desc.Height,
                        .format = @intFromEnum(tex.desc.Format),
                        .flags = 0x100, // sub-view clear
                        .rgba = color.*,
                    };
                    game_fixes.onClear(&clr_hook);
                }
                if (self.parent_device) |dev| {
                    if (dev.ensureGpuDevice()) |gpu| {
                        gpu.recordClearRtvView(view, color.*) catch {};
                        return;
                    }
                }
            }
            const has_gpu = if (self.parent_device) |dev| dev.gpu_dev != null else false;
            tex.pending_clear = true;
            tex.clear_color = color.*;
            tex.has_contents = true;
            tex.cpu_stale = has_gpu;
            tex.gpu_dirty = false;
            if (game_fixes.activeHooks().on_clear != null) {
                var clr_hook = game_fixes.ClearHookInfo{
                    .is_depth = false,
                    .width = tex.desc.Width,
                    .height = tex.desc.Height,
                    .format = @intFromEnum(tex.desc.Format),
                    .rgba = color.*,
                };
                game_fixes.onClear(&clr_hook);
            }
            if ((g_present_trace_n == 0 or g_present_trace_n == 200) and trace.enabled()) {
                trace.log("bitters-f{d}-clear: rt={d}x{d} fmt={d} rgba=({d:.2},{d:.2},{d:.2},{d:.2})\n", .{
                    g_present_trace_n, tex.desc.Width, tex.desc.Height, @intFromEnum(tex.desc.Format), color[0], color[1], color[2], color[3],
                });
            }
            if (!has_gpu and (tex.desc.Format == .R8G8B8A8_UNORM or tex.desc.Format == .R8G8B8A8_UNORM_SRGB or tex.desc.Format == .R8G8B8A8_TYPELESS or
                tex.desc.Format == .B8G8R8A8_UNORM or tex.desc.Format == .B8G8R8A8_UNORM_SRGB or tex.desc.Format == .B8G8R8A8_TYPELESS))
            {
                const r: u8 = @intFromFloat(std.math.clamp(color[0], 0.0, 1.0) * 255.0);
                const g: u8 = @intFromFloat(std.math.clamp(color[1], 0.0, 1.0) * 255.0);
                const b: u8 = @intFromFloat(std.math.clamp(color[2], 0.0, 1.0) * 255.0);
                const a: u8 = @intFromFloat(std.math.clamp(color[3], 0.0, 1.0) * 255.0);
                const is_bgra = tex.desc.Format == .B8G8R8A8_UNORM or tex.desc.Format == .B8G8R8A8_UNORM_SRGB or tex.desc.Format == .B8G8R8A8_TYPELESS;
                const px: [4]u8 = if (is_bgra) .{ b, g, r, a } else .{ r, g, b, a };
                const buf = tex.slice();
                var i: usize = 0;
                while (i + 4 <= buf.len) : (i += 4) {
                    buf[i..][0..4].* = px;
                }
            }
        } else if (hdr.tag == .texture3d) {
            if (self.parent_device) |dev| {
                if (dev.ensureGpuDevice()) |gpu| {
                    gpu.recordClearRtvView(view, color.*) catch {};
                }
            }
        }
    }
    fn clearDepthStencilView(self_raw: *anyopaque, dsv_raw: ?*anyopaque, clear_flags: u32, depth: f32, stencil: u8) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        self.clear_calls += 1;
        const clear_d = (clear_flags & 1) != 0;
        const clear_s = (clear_flags & 2) != 0;
        if (!clear_d and !clear_s) return;
        const dsv_p = dsv_raw orelse return;
        const view: *res.View = @ptrCast(@alignCast(dsv_p));
        const res_unk = view.resource orelse return;
        const Header = extern struct { lpVtbl: usize, tag: res.ResourceTag };
        const hdr: *const Header = @ptrCast(@alignCast(res_unk));
        if (hdr.tag == .texture2d) {
            const tex: *res.Texture2D = @ptrCast(@alignCast(res_unk));
            const is_sub_view = (view.dsv_desc.ViewDimension == 2 or view.dsv_desc.ViewDimension == 4 or view.dsv_desc.ViewDimension == 6) or
                (view.dsv_desc.u0 > 0) or (tex.desc.MipLevels > 1) or (tex.desc.ArraySize > 1);
            if (is_sub_view) {
                if (game_fixes.activeHooks().on_clear != null) {
                    var clr_hook = game_fixes.ClearHookInfo{
                        .is_depth = true,
                        .width = tex.desc.Width,
                        .height = tex.desc.Height,
                        .format = @intFromEnum(tex.desc.Format),
                        .flags = clear_flags | 0x100,
                        .depth = depth,
                        .stencil = stencil,
                    };
                    game_fixes.onClear(&clr_hook);
                }
                if (self.parent_device) |dev| {
                    if (dev.ensureGpuDevice()) |gpu| {
                        gpu.recordClearDsvView(view, clear_flags, depth, stencil) catch {};
                        return;
                    }
                }
            }
            if (clear_d) {
                tex.pending_clear = true;
                tex.clear_depth = depth;
            }
            if (clear_s) {
                tex.pending_stencil_clear = true;
                tex.clear_stencil = stencil;
            }
            tex.has_contents = true;
            if (game_fixes.activeHooks().on_clear != null) {
                var clr_hook = game_fixes.ClearHookInfo{
                    .is_depth = true,
                    .width = tex.desc.Width,
                    .height = tex.desc.Height,
                    .format = @intFromEnum(tex.desc.Format),
                    .flags = clear_flags,
                    .depth = depth,
                    .stencil = stencil,
                };
                game_fixes.onClear(&clr_hook);
            }
        }
    }
    fn dispatch(self_raw: *anyopaque, x: u32, y: u32, z: u32) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        self.dispatch_calls += 1;
        const cs = self.bound_cs orelse return;
        const dev = self.parent_device orelse return;
        const gp = dev.gpu_dev orelse return;
        const gpu: *executor.GpuDevice = @ptrCast(@alignCast(gp));
        var dstate = executor.DispatchState{
            .thread_group_x = x,
            .thread_group_y = y,
            .thread_group_z = z,
            .cs = cs,
            .cbs = self.bound_cs_cbs,
            .cb_offsets = self.bound_cs_cb_offsets,
            .cb_ranges = self.bound_cs_cb_ranges,
            .srvs = self.bound_cs_srvs,
            .samplers = self.bound_cs_samplers,
            .uavs = self.bound_cs_uavs,
            .cb_mask = self.cs_cb_mask,
            .srv_mask = self.cs_srv_mask,
            .samp_mask = self.cs_samp_mask,
            .uav_mask = self.cs_uav_mask,
        };
        if (game_fixes.activeHooks().on_dispatch != null) {
            var dhook = game_fixes.DispatchHookInfo{
                .x = x,
                .y = y,
                .z = z,
                .is_indirect = false,
                .srv_mask = self.cs_srv_mask,
                .uav_mask = self.cs_uav_mask,
                .cs_bytecode_len = cs.bytecode_len,
                .uavs_opaque = @ptrCast(&self.bound_cs_uavs),
            };
            game_fixes.onDispatch(&dhook);
        }
        gpu.recordDispatch(&dstate) catch |err| {
            if (self.dispatch_calls <= 20 or (self.dispatch_calls % 200) == 0) {
                trace.log("bitters-cs: recordDispatch #{d} FAILED err={s} grp=({d},{d},{d})\n", .{
                    self.dispatch_calls, @errorName(err), x, y, z,
                });
            }
        };
    }
    fn dispatchIndirect(self_raw: *anyopaque, buf_raw: ?*anyopaque, offset: u32) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        self.dispatch_calls += 1;
        const cs = self.bound_cs orelse return;
        const b_p = buf_raw orelse return;
        const dev = self.parent_device orelse return;
        const gp = dev.gpu_dev orelse return;
        const gpu: *executor.GpuDevice = @ptrCast(@alignCast(gp));
        const ib: *res.Buffer = @ptrCast(@alignCast(b_p));
        var dstate = executor.DispatchState{
            .cs = cs,
            .cbs = self.bound_cs_cbs,
            .cb_offsets = self.bound_cs_cb_offsets,
            .cb_ranges = self.bound_cs_cb_ranges,
            .srvs = self.bound_cs_srvs,
            .samplers = self.bound_cs_samplers,
            .uavs = self.bound_cs_uavs,
            .cb_mask = self.cs_cb_mask,
            .srv_mask = self.cs_srv_mask,
            .samp_mask = self.cs_samp_mask,
            .uav_mask = self.cs_uav_mask,
            .indirect_buf = ib,
            .indirect_offset = offset,
        };
        if (game_fixes.activeHooks().on_dispatch != null) {
            var dhook = game_fixes.DispatchHookInfo{
                .is_indirect = true,
                .srv_mask = self.cs_srv_mask,
                .uav_mask = self.cs_uav_mask,
                .cs_bytecode_len = cs.bytecode_len,
                .uavs_opaque = @ptrCast(&self.bound_cs_uavs),
            };
            game_fixes.onDispatch(&dhook);
        }
        gpu.recordDispatch(&dstate) catch |err| {
            if (self.dispatch_calls <= 20 or (self.dispatch_calls % 200) == 0) {
                trace.log("bitters-cs: recordDispatchIndirect #{d} FAILED err={s}\n", .{
                    self.dispatch_calls, @errorName(err),
                });
            }
        };
    }
    fn clearUavUint(self_raw: *anyopaque, uav_raw: ?*anyopaque, values: ?*const [4]u32) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        self.clear_calls += 1;
        const v_p = uav_raw orelse return;
        const vals = values orelse return;
        const view: *res.View = @ptrCast(@alignCast(v_p));
        const res_unk = view.resource orelse return;
        const Header = extern struct { lpVtbl: usize, tag: res.ResourceTag };
        const hdr: *const Header = @ptrCast(@alignCast(res_unk));
        if (hdr.tag == .buffer) {
            const b: *res.Buffer = @ptrCast(@alignCast(res_unk));
            if (self.parent_device) |dev| {
                if (dev.ensureGpuDevice()) |gpu| {
                    if (gpu.recordFillBufferUav(b, vals[0])) |_| return else |_| {}
                }
            }
            const dst = b.slice();
            var off: usize = 0;
            while (off + 4 <= dst.len) : (off += 4) {
                std.mem.writeInt(u32, dst[off..][0..4], vals[0], .little);
            }
            b.gpu_dirty = true;
            b.vk_stale = true;
        } else if (hdr.tag == .texture2d) {
            const tex: *res.Texture2D = @ptrCast(@alignCast(res_unk));
            if (self.parent_device) |dev| {
                if (dev.ensureGpuDevice()) |gpu| {
                    gpu.recordClearTextureUav(view, tex, .{ .uint32 = vals.* }) catch {};
                    return;
                }
            }
            if (vals[0] == 0 and vals[1] == 0 and vals[2] == 0 and vals[3] == 0) {
                tex.pending_clear = true;
                tex.clear_color = .{ 0, 0, 0, 0 };
                tex.has_contents = true;
            }
        } else if (hdr.tag == .texture3d) {
            const t3: *res.Texture3D = @ptrCast(@alignCast(res_unk));
            if (self.parent_device) |dev| {
                if (dev.ensureGpuDevice()) |gpu| {
                    gpu.recordClearTexture3DUav(view, t3, .{ .uint32 = vals.* }) catch {};
                }
            }
        }
    }
    fn clearUavFloat(self_raw: *anyopaque, uav_raw: ?*anyopaque, values: ?*const [4]f32) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        self.clear_calls += 1;
        const v_p = uav_raw orelse return;
        const vals = values orelse return;
        const view: *res.View = @ptrCast(@alignCast(v_p));
        const res_unk = view.resource orelse return;
        const Header = extern struct { lpVtbl: usize, tag: res.ResourceTag };
        const hdr: *const Header = @ptrCast(@alignCast(res_unk));
        if (hdr.tag == .buffer) {
            const b: *res.Buffer = @ptrCast(@alignCast(res_unk));
            const bits: u32 = @bitCast(vals[0]);
            if (self.parent_device) |dev| {
                if (dev.ensureGpuDevice()) |gpu| {
                    if (gpu.recordFillBufferUav(b, bits)) |_| return else |_| {}
                }
            }
            const dst = b.slice();
            var off: usize = 0;
            while (off + 4 <= dst.len) : (off += 4) {
                std.mem.writeInt(u32, dst[off..][0..4], bits, .little);
            }
            b.gpu_dirty = true;
            b.vk_stale = true;
        } else if (hdr.tag == .texture2d) {
            const tex: *res.Texture2D = @ptrCast(@alignCast(res_unk));
            if (self.parent_device) |dev| {
                if (dev.ensureGpuDevice()) |gpu| {
                    gpu.recordClearTextureUav(view, tex, .{ .float32 = vals.* }) catch {};
                    return;
                }
            }
            clearRenderTargetView(self_raw, uav_raw, vals);
        } else if (hdr.tag == .texture3d) {
            const t3: *res.Texture3D = @ptrCast(@alignCast(res_unk));
            if (self.parent_device) |dev| {
                if (dev.ensureGpuDevice()) |gpu| {
                    gpu.recordClearTexture3DUav(view, t3, .{ .float32 = vals.* }) catch {};
                }
            }
        }
    }
    fn updateSubresource(self_raw: *anyopaque, dst_raw: ?*anyopaque, dst_sub: u32, dst_box: ?*const d3d.D3D11_BOX, src_data: ?*const anyopaque, src_row_pitch: u32, src_depth_pitch: u32) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        const prof_on = trace.profileEnabled();
        const t_upd0 = if (prof_on) trace.nowTicks() else 0;
        defer if (prof_on) {
            if (self.parent_device) |dev| {
                if (dev.gpu_dev) |gp| {
                    const gpu: *executor.GpuDevice = @ptrCast(@alignCast(gp));
                    gpu.prof_upd_ticks += trace.nowTicks() - t_upd0;
                    gpu.prof_upd_calls += 1;
                }
            }
        };
        const d = dst_raw orelse return;
        const s = src_data orelse return;
        const Header = extern struct { lpVtbl: usize, tag: res.ResourceTag };
        const hdr: *const Header = @ptrCast(@alignCast(d));
        if (hdr.tag == .buffer) {
            const b: *res.Buffer = @ptrCast(@alignCast(d));
            const src: [*]const u8 = @ptrCast(s);
            const dst = b.slice();
            var dst_off: usize = 0;
            var len: usize = @min(dst.len, b.desc.ByteWidth);
            if (dst_box) |box| {
                if (box.right <= box.left or box.left >= dst.len) return;
                dst_off = box.left;
                len = @min(@as(usize, box.right - box.left), dst.len - dst_off);
            }
            if (len == 0) return;
            // Only record an in-stream vkCmdCopyBuffer (which ends the active dynamic render pass)
            // for UAV buffers (coherent with CS/PS storage writes) or partial sub-range updates
            // (`dst_box != null`). Full-buffer updates on non-UAV DEFAULT buffers (such as per-draw
            // D3D11 constant buffers) update the CPU backing and stream zero-barrier through the
            // active frame slot's dynamic upload ring, preserving render pass coalescing.
            const needs_gpu_sub_copy = (b.desc.BindFlags & 0x80) != 0 or
                (dst_box != null and !b.direct_mapped and b.vk_buffer != 0 and b.desc.Usage == .DEFAULT);
            if (needs_gpu_sub_copy) {
                if (self.parent_device) |dev| {
                    if (dev.gpu_dev) |gp| {
                        const gpu: *executor.GpuDevice = @ptrCast(@alignCast(gp));
                        if (gpu.updateBufferRegionGpu(b, dst_off, src[0..len])) {
                            @memcpy(dst[dst_off .. dst_off + len], src[0..len]);
                            return;
                        }
                    }
                }
            }
            if (b.direct_mapped) {
                if (dst_box != null) {
                    const prev = b.cpuReadableSlice();
                    const pn = @min(dst.len, prev.len);
                    if (pn > 0 and dst.ptr != prev.ptr) @memcpy(dst[0..pn], prev[0..pn]);
                }
                b.direct_mapped = false;
                b.active_is_ring = false;
            }
            @memcpy(dst[dst_off .. dst_off + len], src[0..len]);
            b.gpu_dirty = true;
            b.vk_stale = true;
        } else if (hdr.tag == .texture2d) {
            const t: *res.Texture2D = @ptrCast(@alignCast(d));
            const mips = @max(t.desc.MipLevels, 1);
            const mip = dst_sub % mips;
            const slice_idx = dst_sub / mips;
            if (t.desc.Usage != .STAGING) {
                if (self.parent_device) |dev| {
                    if (dev.ensureGpuDevice()) |gpu| {
                        if (gpu.uploadTexture2DSubresource(t, mip, slice_idx, dst_box, @ptrCast(s), src_row_pitch)) |_| {
                            return;
                        } else |_| {}
                    }
                }
            }
            if (dst_sub != 0) return;
            const src: [*]const u8 = @ptrCast(s);
            const dst = t.slice();
            const full_layout = d3d.formatRowPitchAndRows(t.desc.Format, t.desc.Width, t.desc.Height);
            const pitch: usize = t.row_pitch;
            if (pitch == 0 or dst.len == 0) return;
            const bdim: u32 = full_layout.block_dim;
            const x0: u32 = if (dst_box) |box| @min(box.left, t.desc.Width) else 0;
            const y0: u32 = if (dst_box) |box| @min(box.top, t.desc.Height) else 0;
            const x1: u32 = if (dst_box) |box| @min(box.right, t.desc.Width) else t.desc.Width;
            const y1: u32 = if (dst_box) |box| @min(box.bottom, t.desc.Height) else t.desc.Height;
            if (x1 <= x0 or y1 <= y0) return;
            const box_layout = d3d.formatRowPitchAndRows(t.desc.Format, x1 - x0, y1 - y0);
            const x_off_bytes: usize = if (bdim > 1)
                (@as(usize, x0 / bdim)) * d3d.formatBlockBytes(t.desc.Format)
            else
                @as(usize, x0) * d3d.formatBytesPerPixel(t.desc.Format);
            const y_off_rows: usize = y0 / bdim;
            const sp: usize = if (src_row_pitch > 0) src_row_pitch else box_layout.row_pitch;
            if (x_off_bytes >= pitch) return;
            const copy_w = @min(@min(box_layout.row_pitch, sp), pitch - x_off_bytes);
            const max_rows = @min(box_layout.row_count, full_layout.row_count -| y_off_rows);
            for (0..max_rows) |y| {
                const dst_off = (y_off_rows + y) * pitch + x_off_bytes;
                if (dst_off + copy_w <= dst.len) {
                    @memcpy(dst[dst_off .. dst_off + copy_w], src[y * sp ..][0..copy_w]);
                }
            }
            t.has_contents = true;
            t.gpu_dirty = true;
            t.cpu_stale = false;
        } else if (hdr.tag == .texture3d) {
            const t3: *res.Texture3D = @ptrCast(@alignCast(d));
            if (prof_on) {
                if (self.parent_device) |dev| {
                    if (dev.gpu_dev) |gp| {
                        const gpu: *executor.GpuDevice = @ptrCast(@alignCast(gp));
                        gpu.prof_tex3d_upd += 1;
                        if (gpu.prof_tex3d_upd <= 16) {
                            const bx = if (dst_box) |b| b.* else d3d.D3D11_BOX{ .left = 0, .top = 0, .front = 0, .right = t3.desc.Width, .bottom = t3.desc.Height, .back = t3.desc.Depth };
                            trace.logAlways("bitters-tex3d-upd #{d}: sub={d} {d}x{d}x{d} fmt={d} box=({d},{d},{d})-({d},{d},{d}) rp={d} dp={d}\n", .{
                                gpu.prof_tex3d_upd, dst_sub, t3.desc.Width, t3.desc.Height, t3.desc.Depth, @intFromEnum(t3.desc.Format),
                                bx.left, bx.top, bx.front, bx.right, bx.bottom, bx.back, src_row_pitch, src_depth_pitch,
                            });
                        }
                    }
                }
            }
            if (t3.desc.Usage != .STAGING) {
                if (self.parent_device) |dev| {
                    if (dev.ensureGpuDevice()) |gpu| {
                        if (gpu.uploadTexture3DSubresource(t3, dst_sub, dst_box, @ptrCast(s), src_row_pitch, src_depth_pitch)) |_| {
                            return;
                        } else |_| {}
                    }
                }
            }
            if (dst_sub != 0) return;
            const src: [*]const u8 = @ptrCast(s);
            const dst = t3.slice();
            const full_layout = d3d.formatRowPitchAndRows(t3.desc.Format, t3.desc.Width, t3.desc.Height);
            const pitch: usize = t3.row_pitch;
            const slice_bytes: usize = t3.depth_pitch;
            if (pitch == 0 or slice_bytes == 0 or dst.len == 0) return;
            const bdim: u32 = full_layout.block_dim;
            const x0: u32 = if (dst_box) |box| @min(box.left, t3.desc.Width) else 0;
            const y0: u32 = if (dst_box) |box| @min(box.top, t3.desc.Height) else 0;
            const z0: u32 = if (dst_box) |box| @min(box.front, t3.desc.Depth) else 0;
            const x1: u32 = if (dst_box) |box| @min(box.right, t3.desc.Width) else t3.desc.Width;
            const y1: u32 = if (dst_box) |box| @min(box.bottom, t3.desc.Height) else t3.desc.Height;
            const z1: u32 = if (dst_box) |box| @min(box.back, t3.desc.Depth) else t3.desc.Depth;
            if (x1 <= x0 or y1 <= y0 or z1 <= z0) return;
            const box_layout = d3d.formatRowPitchAndRows(t3.desc.Format, x1 - x0, y1 - y0);
            const x_off_bytes: usize = if (bdim > 1)
                (@as(usize, x0 / bdim)) * d3d.formatBlockBytes(t3.desc.Format)
            else
                @as(usize, x0) * d3d.formatBytesPerPixel(t3.desc.Format);
            const y_off_rows: usize = y0 / bdim;
            if (x_off_bytes >= pitch) return;
            const sp: usize = if (src_row_pitch > 0) src_row_pitch else box_layout.row_pitch;
            const sdp: usize = if (src_depth_pitch > 0) src_depth_pitch else sp * box_layout.row_count;
            const copy_w = @min(@min(box_layout.row_pitch, sp), pitch - x_off_bytes);
            const max_rows = @min(box_layout.row_count, full_layout.row_count -| y_off_rows);
            for (0..(z1 - z0)) |dz| {
                for (0..max_rows) |y| {
                    const dst_off = (z0 + dz) * slice_bytes + (y_off_rows + y) * pitch + x_off_bytes;
                    if (dst_off + copy_w <= dst.len) {
                        @memcpy(dst[dst_off .. dst_off + copy_w], src[dz * sdp + y * sp ..][0..copy_w]);
                    }
                }
            }
            t3.has_contents = true;
            t3.gpu_dirty = true;
            t3.cpu_stale = false;
        }
    }
    fn copyResource(self_raw: *anyopaque, dst_raw: ?*anyopaque, src_raw: ?*anyopaque) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        const d = dst_raw orelse return;
        const s = src_raw orelse return;
        const Header = extern struct { lpVtbl: usize, tag: res.ResourceTag };
        const dh: *const Header = @ptrCast(@alignCast(d));
        const sh: *const Header = @ptrCast(@alignCast(s));
        if (dh.tag == .buffer and sh.tag == .buffer) {
            const db: *res.Buffer = @ptrCast(@alignCast(d));
            const sb: *res.Buffer = @ptrCast(@alignCast(s));
            const copy_len = @min(db.desc.ByteWidth, sb.desc.ByteWidth);
            if (self.parent_device) |dev| {
                if (dev.gpu_dev) |gp| {
                    const gpu: *executor.GpuDevice = @ptrCast(@alignCast(gp));
                    if (db.desc.Usage == .STAGING) {
                        if (gpu.recordBufferStagingReadback(db, 0, sb, 0, copy_len)) return;
                    } else if ((sb.desc.BindFlags & 0x80) != 0 or (db.desc.BindFlags & 0x80) != 0 or sb.vk_buffer != 0 or db.vk_buffer != 0) {
                        if (gpu.copyBufferRegionGpu(db, 0, sb, 0, copy_len)) return;
                    }
                }
            }
            const src_bytes = sb.cpuReadableSlice();
            const n = @min(db.slice().len, src_bytes.len);
            @memcpy(db.slice()[0..n], src_bytes[0..n]);
            db.direct_mapped = false;
            db.active_is_ring = false;
            db.gpu_dirty = true;
            db.vk_stale = true;
        } else if (dh.tag == .texture2d and sh.tag == .texture2d) {
            const dt: *res.Texture2D = @ptrCast(@alignCast(d));
            const st: *res.Texture2D = @ptrCast(@alignCast(s));
            const n_slices = @min(@max(dt.desc.ArraySize, 1), @max(st.desc.ArraySize, 1));
            const n_mips = @min(@max(dt.desc.MipLevels, 1), @max(st.desc.MipLevels, 1));
            if (self.parent_device) |dev| {
                if (dev.gpu_dev) |gp| {
                    const gpu: *executor.GpuDevice = @ptrCast(@alignCast(gp));
                    if (dt.desc.Usage != .STAGING and st.desc.Usage != .STAGING) {
                        var all_ok = true;
                        for (0..n_slices) |si| {
                            for (0..n_mips) |mi| {
                                const cw = @min(res.mipDim(dt.desc.Width, @intCast(mi)), res.mipDim(st.desc.Width, @intCast(mi)));
                                const ch = @min(res.mipDim(dt.desc.Height, @intCast(mi)), res.mipDim(st.desc.Height, @intCast(mi)));
                                if (!gpu.copyTextureSubresourceGpu(dt, @intCast(mi), @intCast(si), 0, 0, st, @intCast(mi), @intCast(si), 0, 0, cw, ch)) {
                                    all_ok = false;
                                    break;
                                }
                            }
                            if (!all_ok) break;
                        }
                        if (all_ok) return;
                    } else if (dt.desc.Usage != .STAGING and st.desc.Usage == .STAGING) {
                        var all_ok = true;
                        for (0..n_slices) |si| {
                            for (0..n_mips) |mi| {
                                const sub_idx: u32 = @intCast(si * @max(st.desc.MipLevels, 1) + mi);
                                const sinfo = st.subresourceInfo(sub_idx) orelse {
                                    all_ok = false;
                                    break;
                                };
                                if (st.data_ptr) |sp| {
                                    gpu.uploadTexture2DSubresource(dt, @intCast(mi), @intCast(si), null, sp + sinfo.offset, sinfo.row_pitch) catch {
                                        all_ok = false;
                                        break;
                                    };
                                }
                            }
                            if (!all_ok) break;
                        }
                        if (all_ok) {
                            dt.pending_clear = false;
                            dt.has_contents = true;
                            dt.gpu_dirty = false;
                            dt.cpu_stale = true;
                            return;
                        }
                    } else if (dt.desc.Usage == .STAGING) {
                        const cw = @min(dt.desc.Width, st.desc.Width);
                        const ch = @min(dt.desc.Height, st.desc.Height);
                        if (gpu.recordStagingReadback(dt, st, 0, 0, cw, ch)) return;
                    }
                }
            }
            if (st.cpu_stale) {
                if (self.parent_device) |dev| {
                    if (dev.gpu_dev) |gp| {
                        const gpu: *executor.GpuDevice = @ptrCast(@alignCast(gp));
                        gpu.readbackTextureToCpu(st);
                    }
                }
            }
            const n = @min(dt.slice().len, st.slice().len);
            @memcpy(dt.slice()[0..n], st.slice()[0..n]);
            dt.pending_clear = false;
            dt.has_contents = true;
            dt.gpu_dirty = true;
            dt.cpu_stale = false;
        } else if (dh.tag == .texture3d and sh.tag == .texture3d) {
            const dt: *res.Texture3D = @ptrCast(@alignCast(d));
            const st: *res.Texture3D = @ptrCast(@alignCast(s));
            const n_mips = @min(@max(dt.desc.MipLevels, 1), @max(st.desc.MipLevels, 1));
            if (self.parent_device) |dev| {
                if (dev.gpu_dev) |gp| {
                    const gpu: *executor.GpuDevice = @ptrCast(@alignCast(gp));
                    if (dt.desc.Usage != .STAGING and st.desc.Usage != .STAGING) {
                        var all_ok = true;
                        for (0..n_mips) |mi| {
                            const cw = @min(res.mipDim(dt.desc.Width, @intCast(mi)), res.mipDim(st.desc.Width, @intCast(mi)));
                            const ch = @min(res.mipDim(dt.desc.Height, @intCast(mi)), res.mipDim(st.desc.Height, @intCast(mi)));
                            const cd = @min(res.mipDim(dt.desc.Depth, @intCast(mi)), res.mipDim(st.desc.Depth, @intCast(mi)));
                            if (!gpu.copyTexture3DSubresourceGpu(dt, @intCast(mi), 0, 0, 0, st, @intCast(mi), 0, 0, 0, cw, ch, cd)) {
                                all_ok = false;
                                break;
                            }
                        }
                        if (all_ok) return;
                    } else if (dt.desc.Usage != .STAGING and st.desc.Usage == .STAGING) {
                        if (st.data_ptr) |sp| {
                            const cw = @min(dt.desc.Width, st.desc.Width);
                            const ch = @min(dt.desc.Height, st.desc.Height);
                            const cd = @min(dt.desc.Depth, st.desc.Depth);
                            const dbox = d3d.D3D11_BOX{ .left = 0, .top = 0, .front = 0, .right = cw, .bottom = ch, .back = cd };
                            gpu.uploadTexture3DSubresource(dt, 0, &dbox, sp, st.row_pitch, st.depth_pitch) catch {};
                            return;
                        }
                    } else if (dt.desc.Usage == .STAGING and st.desc.Usage != .STAGING) {
                        const cw = @min(dt.desc.Width, st.desc.Width);
                        const ch = @min(dt.desc.Height, st.desc.Height);
                        const cd = @min(dt.desc.Depth, st.desc.Depth);
                        if (gpu.readbackTexture3DSubresourceToCpu(dt, 0, 0, 0, st, 0, 0, 0, 0, cw, ch, cd)) return;
                    }
                }
            }
            const n = @min(dt.slice().len, st.slice().len);
            if (n > 0) @memcpy(dt.slice()[0..n], st.slice()[0..n]);
            dt.has_contents = true;
            dt.gpu_dirty = true;
            dt.cpu_stale = false;
        }
    }
    fn copySubresourceRegion(
        self_raw: *anyopaque,
        dst_raw: ?*anyopaque,
        dst_sub: u32,
        dst_x: u32,
        dst_y: u32,
        dst_z: u32,
        src_raw: ?*anyopaque,
        src_sub: u32,
        src_box: ?*const d3d.D3D11_BOX,
    ) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        const d = dst_raw orelse return;
        const s = src_raw orelse return;
        const Header = extern struct { lpVtbl: usize, tag: res.ResourceTag };
        const dh: *const Header = @ptrCast(@alignCast(d));
        const sh: *const Header = @ptrCast(@alignCast(s));
        if (dh.tag == .texture2d and sh.tag == .texture2d) {
            const dt: *res.Texture2D = @ptrCast(@alignCast(d));
            const st: *res.Texture2D = @ptrCast(@alignCast(s));
            const d_mips = @max(dt.desc.MipLevels, 1);
            const s_mips = @max(st.desc.MipLevels, 1);
            const dst_mip = dst_sub % d_mips;
            const dst_slice = dst_sub / d_mips;
            const src_mip = src_sub % s_mips;
            const src_slice = src_sub / s_mips;
            if (dst_slice >= @max(dt.desc.ArraySize, 1) or src_slice >= @max(st.desc.ArraySize, 1)) return;
            const dst_mw = res.mipDim(dt.desc.Width, dst_mip);
            const dst_mh = res.mipDim(dt.desc.Height, dst_mip);
            const src_mw = res.mipDim(st.desc.Width, src_mip);
            const src_mh = res.mipDim(st.desc.Height, src_mip);
            const sx: u32 = if (src_box) |b| @min(b.left, src_mw) else 0;
            const sy: u32 = if (src_box) |b| @min(b.top, src_mh) else 0;
            const sw: u32 = if (src_box) |b| (if (b.right > b.left) @min(b.right, src_mw) - sx else 0) else src_mw;
            const sh_h: u32 = if (src_box) |b| (if (b.bottom > b.top) @min(b.bottom, src_mh) - sy else 0) else src_mh;
            const copy_w = @min(sw, if (dst_mw > dst_x) dst_mw - dst_x else 0);
            const copy_h = @min(sh_h, if (dst_mh > dst_y) dst_mh - dst_y else 0);
            if (copy_w == 0 or copy_h == 0) return;
            if (self.parent_device) |dev| {
                if (dev.gpu_dev) |gp| {
                    const gpu: *executor.GpuDevice = @ptrCast(@alignCast(gp));
                    if (gpu.copyTextureSubresourceGpu(dt, dst_mip, dst_slice, dst_x, dst_y, st, src_mip, src_slice, sx, sy, copy_w, copy_h)) return;
                    if (dt.desc.Usage != .STAGING and st.desc.Usage == .STAGING) {
                        if (st.subresourceInfo(src_sub)) |sinfo| {
                            if (st.data_ptr) |sp| {
                                const layout = d3d.formatRowPitchAndRows(st.desc.Format, src_mw, src_mh);
                                const bdim = layout.block_dim;
                                const elem_b: usize = if (bdim > 1) d3d.formatBlockBytes(st.desc.Format) else d3d.formatBytesPerPixel(st.desc.Format);
                                const src_off = sinfo.offset + @as(usize, sy / bdim) * sinfo.row_pitch + @as(usize, sx / bdim) * elem_b;
                                const dbox = d3d.D3D11_BOX{
                                    .left = dst_x,
                                    .top = dst_y,
                                    .front = 0,
                                    .right = dst_x + copy_w,
                                    .bottom = dst_y + copy_h,
                                    .back = 1,
                                };
                                if (src_off < st.data_len) {
                                    gpu.uploadTexture2DSubresource(dt, dst_mip, dst_slice, &dbox, sp + src_off, sinfo.row_pitch) catch {};
                                    dt.pending_clear = false;
                                    dt.has_contents = true;
                                    return;
                                }
                            }
                        }
                    }
                    if (dt.desc.Usage == .STAGING and dst_sub == 0 and dst_x == 0 and dst_y == 0 and gpu.recordStagingReadbackSubresource(dt, st, src_mip, src_slice, sx, sy, copy_w, copy_h)) return;
                }
            }
            if (st.cpu_stale and src_sub == 0) {
                if (self.parent_device) |dev| {
                    if (dev.gpu_dev) |gp| {
                        const gpu: *executor.GpuDevice = @ptrCast(@alignCast(gp));
                        gpu.readbackTextureToCpu(st);
                    }
                }
            }
            if (dst_sub > 0) _ = dt.ensureSubresourceBacking();
            const dinfo = dt.subresourceInfo(dst_sub) orelse return;
            const sinfo = st.subresourceInfo(src_sub) orelse return;
            const layout = d3d.formatRowPitchAndRows(dt.desc.Format, dst_mw, dst_mh);
            const bdim: u32 = layout.block_dim;
            const elem_bytes: usize = if (bdim > 1) d3d.formatBlockBytes(dt.desc.Format) else d3d.formatBytesPerPixel(dt.desc.Format);
            const copy_layout = d3d.formatRowPitchAndRows(dt.desc.Format, copy_w, copy_h);
            const row_bytes = copy_layout.row_pitch;
            const sx_off = @as(usize, sx / bdim) * elem_bytes;
            const dx_off = @as(usize, dst_x / bdim) * elem_bytes;
            const sy_row = sy / bdim;
            const dy_row = dst_y / bdim;
            for (0..copy_layout.row_count) |y| {
                const s_off = sinfo.offset + (@as(usize, sy_row) + y) * sinfo.row_pitch + sx_off;
                const d_off = dinfo.offset + (@as(usize, dy_row) + y) * dinfo.row_pitch + dx_off;
                if (s_off + row_bytes <= st.slice().len and d_off + row_bytes <= dt.slice().len) {
                    @memcpy(dt.slice()[d_off..][0..row_bytes], st.slice()[s_off..][0..row_bytes]);
                }
            }
            dt.pending_clear = false;
            dt.has_contents = true;
            dt.gpu_dirty = true;
            dt.cpu_stale = false;
        } else if (dh.tag == .texture3d and sh.tag == .texture3d) {
            const dt: *res.Texture3D = @ptrCast(@alignCast(d));
            const st: *res.Texture3D = @ptrCast(@alignCast(s));
            const d_mips = @max(dt.desc.MipLevels, 1);
            const s_mips = @max(st.desc.MipLevels, 1);
            if (dst_sub >= d_mips or src_sub >= s_mips) return;
            const dst_mw = res.mipDim(dt.desc.Width, dst_sub);
            const dst_mh = res.mipDim(dt.desc.Height, dst_sub);
            const dst_md = res.mipDim(dt.desc.Depth, dst_sub);
            const src_mw = res.mipDim(st.desc.Width, src_sub);
            const src_mh = res.mipDim(st.desc.Height, src_sub);
            const src_md = res.mipDim(st.desc.Depth, src_sub);
            const sx: u32 = if (src_box) |b| @min(b.left, src_mw) else 0;
            const sy: u32 = if (src_box) |b| @min(b.top, src_mh) else 0;
            const sz: u32 = if (src_box) |b| @min(b.front, src_md) else 0;
            const sw: u32 = if (src_box) |b| (if (b.right > b.left) @min(b.right, src_mw) - sx else 0) else src_mw;
            const sh_h: u32 = if (src_box) |b| (if (b.bottom > b.top) @min(b.bottom, src_mh) - sy else 0) else src_mh;
            const sd_d: u32 = if (src_box) |b| (if (b.back > b.front) @min(b.back, src_md) - sz else 0) else src_md;
            const copy_w = @min(sw, if (dst_mw > dst_x) dst_mw - dst_x else 0);
            const copy_h = @min(sh_h, if (dst_mh > dst_y) dst_mh - dst_y else 0);
            const copy_d = @min(sd_d, if (dst_md > dst_z) dst_md - dst_z else 0);
            if (copy_w == 0 or copy_h == 0 or copy_d == 0) return;

            if (self.parent_device) |dev| {
                if (dev.gpu_dev) |gp| {
                    const gpu: *executor.GpuDevice = @ptrCast(@alignCast(gp));
                    if (gpu.copyTexture3DSubresourceGpu(dt, dst_sub, dst_x, dst_y, dst_z, st, src_sub, sx, sy, sz, copy_w, copy_h, copy_d)) return;
                    if (dt.desc.Usage != .STAGING and st.desc.Usage == .STAGING and src_sub == 0) {
                        if (st.data_ptr) |sp| {
                            const layout = d3d.formatRowPitchAndRows(st.desc.Format, src_mw, src_mh);
                            const bdim = layout.block_dim;
                            const elem_b: usize = if (bdim > 1) d3d.formatBlockBytes(st.desc.Format) else d3d.formatBytesPerPixel(st.desc.Format);
                            const src_off = @as(usize, sz) * st.depth_pitch + @as(usize, sy / bdim) * st.row_pitch + @as(usize, sx / bdim) * elem_b;
                            const dbox = d3d.D3D11_BOX{
                                .left = dst_x,
                                .top = dst_y,
                                .front = dst_z,
                                .right = dst_x + copy_w,
                                .bottom = dst_y + copy_h,
                                .back = dst_z + copy_d,
                            };
                            if (src_off < st.data_len) {
                                gpu.uploadTexture3DSubresource(dt, dst_sub, &dbox, sp + src_off, st.row_pitch, st.depth_pitch) catch {};
                                return;
                            }
                        }
                    }
                    if (dt.desc.Usage == .STAGING and st.desc.Usage != .STAGING and dst_sub == 0) {
                        if (gpu.readbackTexture3DSubresourceToCpu(dt, dst_x, dst_y, dst_z, st, src_sub, sx, sy, sz, copy_w, copy_h, copy_d)) return;
                    }
                }
            }
            if (dst_sub == 0 and src_sub == 0) {
                const layout = d3d.formatRowPitchAndRows(dt.desc.Format, dst_mw, dst_mh);
                const bdim: u32 = layout.block_dim;
                const elem_bytes: usize = if (bdim > 1) d3d.formatBlockBytes(dt.desc.Format) else d3d.formatBytesPerPixel(dt.desc.Format);
                const copy_layout = d3d.formatRowPitchAndRows(dt.desc.Format, copy_w, copy_h);
                const row_bytes = copy_layout.row_pitch;
                const sx_off = @as(usize, sx / bdim) * elem_bytes;
                const dx_off = @as(usize, dst_x / bdim) * elem_bytes;
                const sy_row = sy / bdim;
                const dy_row = dst_y / bdim;
                for (0..copy_d) |dz| {
                    for (0..copy_layout.row_count) |y| {
                        const s_off = (sz + dz) * st.depth_pitch + (@as(usize, sy_row) + y) * st.row_pitch + sx_off;
                        const d_off = (dst_z + dz) * dt.depth_pitch + (@as(usize, dy_row) + y) * dt.row_pitch + dx_off;
                        if (s_off + row_bytes <= st.slice().len and d_off + row_bytes <= dt.slice().len) {
                            @memcpy(dt.slice()[d_off..][0..row_bytes], st.slice()[s_off..][0..row_bytes]);
                        }
                    }
                }
                dt.has_contents = true;
                dt.gpu_dirty = true;
                dt.cpu_stale = false;
            }
        } else if (dh.tag == .buffer and sh.tag == .buffer) {
            const db: *res.Buffer = @ptrCast(@alignCast(d));
            const sb: *res.Buffer = @ptrCast(@alignCast(s));
            const sb_len: usize = sb.desc.ByteWidth;
            const db_len: usize = db.desc.ByteWidth;
            const sx: usize = if (src_box) |b| b.left else 0;
            const sr: usize = if (src_box) |b| b.right else sb_len;
            if (sr <= sx or sx >= sb_len or dst_x >= db_len) return;
            const n = @min(@min(sr - sx, sb_len - sx), db_len - dst_x);
            if (self.parent_device) |dev| {
                if (dev.gpu_dev) |gp| {
                    const gpu: *executor.GpuDevice = @ptrCast(@alignCast(gp));
                    if (db.desc.Usage == .STAGING) {
                        if (gpu.recordBufferStagingReadback(db, dst_x, sb, sx, n)) return;
                    } else if ((sb.desc.BindFlags & 0x80) != 0 or (db.desc.BindFlags & 0x80) != 0 or sb.vk_buffer != 0 or db.vk_buffer != 0) {
                        if (gpu.copyBufferRegionGpu(db, dst_x, sb, sx, n)) return;
                    }
                }
            }
            const src_bytes = sb.cpuReadableSlice();
            const dst_bytes = db.slice();
            if (sx >= src_bytes.len or dst_x >= dst_bytes.len) return;
            const cn = @min(@min(n, src_bytes.len - sx), dst_bytes.len - dst_x);
            if (db.direct_mapped) {
                const prev = db.cpuReadableSlice();
                const pn = @min(dst_bytes.len, prev.len);
                if (pn > 0 and dst_bytes.ptr != prev.ptr) @memcpy(dst_bytes[0..pn], prev[0..pn]);
                db.direct_mapped = false;
                db.active_is_ring = false;
            }
            @memcpy(dst_bytes[dst_x .. dst_x + cn], src_bytes[sx .. sx + cn]);
            db.gpu_dirty = true;
            db.vk_stale = true;
        }
    }
    fn copyStructureCount(self_raw: *anyopaque, dst_buf_raw: ?*anyopaque, dst_aligned_byte_offset: u32, src_view_raw: ?*anyopaque) callconv(win_cc) void {
        const d = dst_buf_raw orelse return;
        const sv = src_view_raw orelse return;
        const Header = extern struct { lpVtbl: usize, tag: res.ResourceTag };
        const dh: *const Header = @ptrCast(@alignCast(d));
        if (dh.tag != .buffer) return;
        const view: *res.View = @ptrCast(@alignCast(sv));
        const cb = view.ensureCounterBuffer() orelse return;
        const box = d3d.D3D11_BOX{ .left = 0, .top = 0, .front = 0, .right = 4, .bottom = 1, .back = 1 };
        copySubresourceRegion(self_raw, d, 0, dst_aligned_byte_offset, 0, 0, cb, 0, &box);
    }
    fn csSetShader(self_raw: *anyopaque, cs: ?*anyopaque, _: ?*const anyopaque, _: u32) callconv(win_cc) void {
        fromOpaque(self_raw).bound_cs = if (cs) |p| @ptrCast(@alignCast(p)) else null;
    }
    fn csSetShaderResources(self_raw: *anyopaque, start_slot: u32, num_views: u32, views: ?[*]const ?*anyopaque) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        setSlotArrayCommon(res.View, executor.MAX_BOUND_SRVS, u32, &self.bound_cs_srvs, &self.cs_srv_mask, start_slot, num_views, views);
    }
    fn csSetUnorderedAccessViews(self_raw: *anyopaque, start_slot: u32, num_uavs: u32, uavs: ?[*]const ?*anyopaque, init_counts: ?*const u32) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        setSlotArrayCommon(res.View, executor.MAX_BOUND_UAVS, u8, &self.bound_cs_uavs, &self.cs_uav_mask, start_slot, num_uavs, uavs);
        if (init_counts) |ic| applyUavInitialCounts(self, num_uavs, uavs, @ptrCast(ic));
    }
    fn csSetSamplers(self_raw: *anyopaque, start_slot: u32, num_samplers: u32, samplers: ?[*]const ?*anyopaque) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        setSlotArrayCommon(res.StateObject, executor.MAX_BOUND_SAMPLERS, u16, &self.bound_cs_samplers, &self.cs_samp_mask, start_slot, num_samplers, samplers);
    }
    fn csSetConstantBuffers(self_raw: *anyopaque, start_slot: u32, num_buffers: u32, buffers: ?[*]const ?*anyopaque) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        setConstantBuffersCommon(&self.bound_cs_cbs, &self.bound_cs_cb_offsets, &self.bound_cs_cb_ranges, &self.cs_cb_mask, start_slot, num_buffers, buffers, null, null);
    }
    fn omGetRenderTargets(self_raw: *anyopaque, num_views: u32, pp_rtvs: ?[*]?*anyopaque, pp_dsv: ?*?*anyopaque) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        if (pp_rtvs) |out| {
            for (0..num_views) |i| {
                if (i < self.bound_rtvs.len) {
                    if (self.bound_rtvs[i]) |v| {
                        _ = v.refs.addRef();
                        out[i] = v;
                    } else {
                        out[i] = null;
                    }
                } else {
                    out[i] = null;
                }
            }
        }
        if (pp_dsv) |out_dsv| {
            if (self.bound_dsv) |v| {
                _ = v.refs.addRef();
                out_dsv.* = v;
            } else {
                out_dsv.* = null;
            }
        }
    }
    fn omGetRenderTargetsAndUavs(
        self_raw: *anyopaque,
        num_rtvs: u32,
        pp_rtvs: ?[*]?*anyopaque,
        pp_dsv: ?*?*anyopaque,
        uav_start_slot: u32,
        num_uavs: u32,
        pp_uavs: ?[*]?*anyopaque,
    ) callconv(win_cc) void {
        omGetRenderTargets(self_raw, num_rtvs, pp_rtvs, pp_dsv);
        const self = fromOpaque(self_raw);
        if (pp_uavs) |out_u| {
            for (0..num_uavs) |i| {
                const slot = uav_start_slot + i;
                if (slot < self.bound_om_uavs.len) {
                    if (self.bound_om_uavs[slot]) |v| {
                        _ = v.refs.addRef();
                        out_u[i] = v;
                    } else {
                        out_u[i] = null;
                    }
                } else {
                    out_u[i] = null;
                }
            }
        }
    }
    fn omGetBlendState(self_raw: *anyopaque, pp_blend: ?*?*anyopaque, blend_factor: ?*[4]f32, p_sample_mask: ?*u32) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        if (pp_blend) |out| {
            if (self.bound_blend) |b| {
                _ = b.refs.addRef();
                out.* = b;
            } else {
                out.* = null;
            }
        }
        if (blend_factor) |bf| bf.* = self.blend_factor;
        if (p_sample_mask) |sm| sm.* = self.sample_mask;
    }
    fn omGetDepthStencilState(self_raw: *anyopaque, pp_ds: ?*?*anyopaque, p_stencil_ref: ?*u32) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        if (pp_ds) |out| {
            if (self.bound_ds) |d| {
                _ = d.refs.addRef();
                out.* = d;
            } else {
                out.* = null;
            }
        }
        if (p_stencil_ref) |sr| sr.* = self.stencil_ref;
    }
    fn rsGetState(self_raw: *anyopaque, pp_rs: ?*?*anyopaque) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        if (pp_rs) |out| {
            if (self.bound_rs) |r| {
                _ = r.refs.addRef();
                out.* = r;
            } else {
                out.* = null;
            }
        }
    }
    fn rsGetViewports(self_raw: *anyopaque, p_num: ?*u32, p_vps: ?[*]d3d.D3D11_VIEWPORT) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        const num_ptr = p_num orelse return;
        if (p_vps == null) {
            num_ptr.* = self.viewport_count;
            return;
        }
        const out = p_vps.?;
        const req = num_ptr.*;
        const n = @min(req, self.viewport_count);
        for (0..n) |i| out[i] = self.viewports[i];
        for (n..req) |i| out[i] = .{};
        num_ptr.* = n;
    }
    fn rsGetScissorRects(self_raw: *anyopaque, p_num: ?*u32, p_rects: ?[*]d3d.D3D11_RECT) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        const num_ptr = p_num orelse return;
        if (p_rects == null) {
            num_ptr.* = self.scissor_count;
            return;
        }
        const out = p_rects.?;
        const req = num_ptr.*;
        const n = @min(req, self.scissor_count);
        for (0..n) |i| out[i] = self.scissors[i];
        for (n..req) |i| out[i] = .{};
        num_ptr.* = n;
    }
    fn iaGetInputLayout(self_raw: *anyopaque, pp_il: ?*?*anyopaque) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        if (pp_il) |out| {
            if (self.bound_il) |il| {
                _ = il.refs.addRef();
                out.* = il;
            } else {
                out.* = null;
            }
        }
    }
    fn iaGetPrimitiveTopology(self_raw: *anyopaque, p_topo: ?*d3d.D3D_PRIMITIVE_TOPOLOGY) callconv(win_cc) void {
        if (p_topo) |t| t.* = fromOpaque(self_raw).topology;
    }
    fn iaGetVertexBuffers(
        self_raw: *anyopaque,
        start_slot: u32,
        num_buffers: u32,
        pp_vbs: ?[*]?*anyopaque,
        p_strides: ?[*]u32,
        p_offsets: ?[*]u32,
    ) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        for (0..num_buffers) |i| {
            const slot = start_slot + i;
            if (slot < self.bound_vbs.len) {
                if (pp_vbs) |out| {
                    if (self.bound_vbs[slot]) |b| {
                        _ = b.refs.addRef();
                        out[i] = b;
                    } else {
                        out[i] = null;
                    }
                }
                if (p_strides) |s| s[i] = self.vb_strides[slot];
                if (p_offsets) |o| o[i] = self.vb_offsets[slot];
            } else {
                if (pp_vbs) |out| out[i] = null;
                if (p_strides) |s| s[i] = 0;
                if (p_offsets) |o| o[i] = 0;
            }
        }
    }
    fn iaGetIndexBuffer(self_raw: *anyopaque, pp_ib: ?*?*anyopaque, p_fmt: ?*dxgi.DXGI_FORMAT, p_off: ?*u32) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        if (pp_ib) |out| {
            if (self.bound_ib) |b| {
                _ = b.refs.addRef();
                out.* = b;
            } else {
                out.* = null;
            }
        }
        if (p_fmt) |f| f.* = self.ib_format;
        if (p_off) |o| o.* = self.ib_offset;
    }
    fn getShaderCommon(bound: ?*res.Shader, pp_shader: ?*?*anyopaque, _: ?[*]?*anyopaque, p_num_ci: ?*u32) void {
        if (pp_shader) |out| {
            if (bound) |s| {
                _ = s.refs.addRef();
                out.* = s;
            } else {
                out.* = null;
            }
        }
        if (p_num_ci) |n| n.* = 0;
    }
    fn vsGetShader(self_raw: *anyopaque, pp_s: ?*?*anyopaque, pp_ci: ?[*]?*anyopaque, p_num: ?*u32) callconv(win_cc) void {
        getShaderCommon(fromOpaque(self_raw).bound_vs, pp_s, pp_ci, p_num);
    }
    fn psGetShader(self_raw: *anyopaque, pp_s: ?*?*anyopaque, pp_ci: ?[*]?*anyopaque, p_num: ?*u32) callconv(win_cc) void {
        getShaderCommon(fromOpaque(self_raw).bound_ps, pp_s, pp_ci, p_num);
    }
    fn gsGetShader(self_raw: *anyopaque, pp_s: ?*?*anyopaque, pp_ci: ?[*]?*anyopaque, p_num: ?*u32) callconv(win_cc) void {
        getShaderCommon(fromOpaque(self_raw).bound_gs, pp_s, pp_ci, p_num);
    }
    fn csGetShader(self_raw: *anyopaque, pp_s: ?*?*anyopaque, pp_ci: ?[*]?*anyopaque, p_num: ?*u32) callconv(win_cc) void {
        getShaderCommon(fromOpaque(self_raw).bound_cs, pp_s, pp_ci, p_num);
    }
    fn clearState(self_raw: *anyopaque) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        self.bound_vs = null;
        self.bound_gs = null;
        self.bound_ps = null;
        self.bound_cs = null;
        self.bound_il = null;
        self.bound_rs = null;
        self.bound_ds = null;
        self.stencil_ref = 0;
        self.bound_blend = null;
        self.blend_factor = .{ 1, 1, 1, 1 };
        self.bound_rtvs = @splat(null);
        self.bound_dsv = null;
        self.viewport_count = 0;
        self.scissor_count = 0;
        self.topology = .TRIANGLELIST;
        self.bound_vbs = @splat(null);
        self.vb_strides = @splat(0);
        self.vb_offsets = @splat(0);
        self.bound_ib = null;
        self.ib_format = .R16_UINT;
        self.ib_offset = 0;
        self.bound_vs_cbs = @splat(null);
        self.bound_vs_cb_offsets = @splat(0);
        self.bound_vs_cb_ranges = @splat(0);
        self.bound_ps_cbs = @splat(null);
        self.bound_ps_cb_offsets = @splat(0);
        self.bound_ps_cb_ranges = @splat(0);
        self.bound_cs_cbs = @splat(null);
        self.bound_cs_cb_offsets = @splat(0);
        self.bound_cs_cb_ranges = @splat(0);
        self.bound_vs_srvs = @splat(null);
        self.bound_vs_samplers = @splat(null);
        self.bound_ps_srvs = @splat(null);
        self.bound_ps_samplers = @splat(null);
        self.bound_cs_srvs = @splat(null);
        self.bound_cs_samplers = @splat(null);
        self.bound_cs_uavs = @splat(null);
        self.bound_om_uavs = @splat(null);
        self.vs_cb_mask = 0;
        self.ps_cb_mask = 0;
        self.cs_cb_mask = 0;
        self.vs_srv_mask = 0;
        self.ps_srv_mask = 0;
        self.cs_srv_mask = 0;
        self.vs_samp_mask = 0;
        self.ps_samp_mask = 0;
        self.cs_samp_mask = 0;
        self.cs_uav_mask = 0;
        self.om_uav_mask = 0;
    }
    fn flush(_: *anyopaque) callconv(win_cc) void {
        // D3D11 ID3D11DeviceContext::Flush is an asynchronous submission hint, not a CPU-GPU fence stall.
        // Batched commands are submitted asynchronously on Present (or on-demand before CPU readback).
    }
    fn noopVoid(_: *anyopaque) callconv(win_cc) void {}
    fn noopArgs1(_: *anyopaque, _: usize) callconv(win_cc) void {}
    fn noopArgs2(_: *anyopaque, _: usize, _: usize) callconv(win_cc) void {}
    fn noopArgs3(_: *anyopaque, _: usize, _: usize, _: usize) callconv(win_cc) void {}
    fn noopArgs4(_: *anyopaque, _: usize, _: usize, _: usize, _: usize) callconv(win_cc) void {}
    fn noopArgs5(_: *anyopaque, _: usize, _: usize, _: usize, _: usize, _: usize) callconv(win_cc) void {}
    fn noopArgs8(_: *anyopaque, _: usize, _: usize, _: usize, _: usize, _: usize, _: usize, _: usize, _: usize) callconv(win_cc) void {}
    fn beginQuery(self_raw: *anyopaque, async_raw: usize) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        if (async_raw == 0) return;
        const q = res.QueryObject.fromOpaque(@ptrFromInt(async_raw));
        if (q.desc.Query == 1 or q.desc.Query == 5) { // D3D11_QUERY_OCCLUSION / D3D11_QUERY_OCCLUSION_PREDICATE
            if (self.parent_device) |dev| {
                if (dev.gpu_dev) |gp| {
                    const gpu: *executor.GpuDevice = @ptrCast(@alignCast(gp));
                    gpu.beginOcclusionQuery(q);
                }
            }
        }
    }
    fn endQuery(self_raw: *anyopaque, async_raw: usize) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        if (async_raw == 0) return;
        const q = res.QueryObject.fromOpaque(@ptrFromInt(async_raw));
        if (q.desc.Query == 1 or q.desc.Query == 5) {
            if (self.parent_device) |dev| {
                if (dev.gpu_dev) |gp| {
                    const gpu: *executor.GpuDevice = @ptrCast(@alignCast(gp));
                    gpu.endOcclusionQuery(q);
                }
            }
        }
    }
    fn getData(self_raw: *anyopaque, async_raw: ?*anyopaque, data_raw: ?*anyopaque, data_size: u32, flags: u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        const prof_on = trace.profileEnabled();
        const t_q0 = if (prof_on) trace.nowTicks() else 0;
        defer if (prof_on) {
            if (self.parent_device) |dev| {
                if (dev.gpu_dev) |gp| {
                    const gpu: *executor.GpuDevice = @ptrCast(@alignCast(gp));
                    gpu.prof_getdata_ticks += trace.nowTicks() - t_q0;
                    gpu.prof_getdata_calls += 1;
                }
            }
        };
        const dst_ptr = data_raw orelse return HResult.S_OK;
        if (data_size == 0) return HResult.S_OK;
        const dst: [*]u8 = @ptrCast(dst_ptr);
        @memset(dst[0..data_size], 0);
        const q_opt: ?*res.QueryObject = if (async_raw) |a| res.QueryObject.fromOpaque(a) else null;
        const query_type: u32 = if (q_opt) |q| q.desc.Query else 0;
        switch (query_type) {
            0 => { // D3D11_QUERY_EVENT -> TRUE
                if (data_size >= 4) std.mem.writeInt(u32, dst[0..4], 1, .little);
            },
            1, 5 => { // D3D11_QUERY_OCCLUSION / D3D11_QUERY_OCCLUSION_PREDICATE
                var samples: u64 = 1;
                if (q_opt) |q| {
                    if (self.parent_device) |dev| {
                        if (dev.gpu_dev) |gp| {
                            const gpu: *executor.GpuDevice = @ptrCast(@alignCast(gp));
                            const do_not_flush = (flags & 1) != 0; // D3D11_ASYNC_GETDATA_DONOTFLUSH
                            if (gpu.getOcclusionQueryData(q, do_not_flush)) |val| {
                                samples = val;
                            } else {
                                return HResult.S_FALSE;
                            }
                        }
                    }
                }
                if (query_type == 1) {
                    if (data_size >= 8) std.mem.writeInt(u64, dst[0..8], samples, .little);
                } else {
                    if (data_size >= 4) std.mem.writeInt(u32, dst[0..4], if (samples > 0) 1 else 0, .little);
                }
            },
            2 => { // D3D11_QUERY_TIMESTAMP -> monotonic tick counter
                const ts: u64 = @as(u64, g_query_ts_counter.fetchAdd(1, .monotonic)) * 1000;
                if (data_size >= 8) std.mem.writeInt(u64, dst[0..8], ts, .little);
            },
            3 => { // D3D11_QUERY_TIMESTAMP_DISJOINT -> 1 GHz frequency, Disjoint = FALSE
                if (data_size >= 8) std.mem.writeInt(u64, dst[0..8], 1_000_000_000, .little);
                if (data_size >= 12) std.mem.writeInt(u32, dst[8..12], 0, .little);
            },
            else => {},
        }
        return HResult.S_OK;
    }
    fn noopFinishCmdList(_: *anyopaque, _: i32, out: ?*?*anyopaque) callconv(win_cc) i32 {
        if (out) |o| o.* = null;
        return HResult.E_NOTIMPL;
    }
    fn getContextType(_: *anyopaque) callconv(win_cc) u32 {
        return 0; // IMMEDIATE
    }
    fn getContextFlags(_: *anyopaque) callconv(win_cc) u32 {
        return 0;
    }
    // ID3D11DeviceContext1 (115..133)
    fn copySubresourceRegion1(
        self_raw: *anyopaque,
        dst_raw: ?*anyopaque,
        dst_sub: u32,
        dst_x: u32,
        dst_y: u32,
        dst_z: u32,
        src_raw: ?*anyopaque,
        src_sub: u32,
        src_box: ?*const d3d.D3D11_BOX,
        _: u32,
    ) callconv(win_cc) void {
        copySubresourceRegion(self_raw, dst_raw, dst_sub, dst_x, dst_y, dst_z, src_raw, src_sub, src_box);
    }
    fn updateSubresource1(
        self_raw: *anyopaque,
        dst_raw: ?*anyopaque,
        dst_sub: u32,
        dst_box: ?*const d3d.D3D11_BOX,
        src_data: ?*const anyopaque,
        src_row_pitch: u32,
        src_depth_pitch: u32,
        _: u32,
    ) callconv(win_cc) void {
        updateSubresource(self_raw, dst_raw, dst_sub, dst_box, src_data, src_row_pitch, src_depth_pitch);
    }
    fn vsSetConstantBuffers1(
        self_raw: *anyopaque,
        start_slot: u32,
        num_buffers: u32,
        buffers: ?[*]const ?*anyopaque,
        first_constants: ?[*]const u32,
        num_constants: ?[*]const u32,
    ) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        setConstantBuffersCommon(&self.bound_vs_cbs, &self.bound_vs_cb_offsets, &self.bound_vs_cb_ranges, &self.vs_cb_mask, start_slot, num_buffers, buffers, first_constants, num_constants);
    }
    fn psSetConstantBuffers1(
        self_raw: *anyopaque,
        start_slot: u32,
        num_buffers: u32,
        buffers: ?[*]const ?*anyopaque,
        first_constants: ?[*]const u32,
        num_constants: ?[*]const u32,
    ) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        setConstantBuffersCommon(&self.bound_ps_cbs, &self.bound_ps_cb_offsets, &self.bound_ps_cb_ranges, &self.ps_cb_mask, start_slot, num_buffers, buffers, first_constants, num_constants);
    }
    fn csSetConstantBuffers1(
        self_raw: *anyopaque,
        start_slot: u32,
        num_buffers: u32,
        buffers: ?[*]const ?*anyopaque,
        first_constants: ?[*]const u32,
        num_constants: ?[*]const u32,
    ) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        setConstantBuffersCommon(&self.bound_cs_cbs, &self.bound_cs_cb_offsets, &self.bound_cs_cb_ranges, &self.cs_cb_mask, start_slot, num_buffers, buffers, first_constants, num_constants);
    }
    fn noopSetConstantBuffers1(
        _: *anyopaque,
        _: u32,
        _: u32,
        _: ?[*]const ?*anyopaque,
        _: ?[*]const u32,
        _: ?[*]const u32,
    ) callconv(win_cc) void {}
    fn noopGetConstantBuffers1(
        _: *anyopaque,
        _: u32,
        _: u32,
        _: ?[*]?*anyopaque,
        _: ?[*]u32,
        _: ?[*]u32,
    ) callconv(win_cc) void {}
    fn swapDeviceContextState(_: *anyopaque, _: ?*anyopaque, pp_prev: ?*?*anyopaque) callconv(win_cc) void {
        if (pp_prev) |p| p.* = null;
    }
    fn clearView(self_raw: *anyopaque, view_raw: ?*anyopaque, color: *const [4]f32, rects_raw: ?[*]const d3d.D3D11_RECT, num_rects: u32) callconv(win_cc) void {
        const vp = view_raw orelse return;
        const view: *res.View = @ptrCast(@alignCast(vp));
        const res_unk = view.resource orelse return;
        const Header = extern struct { lpVtbl: usize, tag: res.ResourceTag };
        const hdr: *const Header = @ptrCast(@alignCast(res_unk));

        var covers_full = (num_rects == 0);
        if (!covers_full and num_rects == 1 and hdr.tag == .texture2d) {
            if (rects_raw) |rr| {
                const tex: *res.Texture2D = @ptrCast(@alignCast(res_unk));
                const r0 = rr[0];
                if (r0.left <= 0 and r0.top <= 0 and
                    r0.right >= @as(i32, @intCast(tex.desc.Width)) and
                    r0.bottom >= @as(i32, @intCast(tex.desc.Height)))
                {
                    covers_full = true;
                }
            }
        }

        if (covers_full) {
            switch (view.kind) {
                .rtv => clearRenderTargetView(self_raw, view_raw, color),
                .dsv => clearDepthStencilView(self_raw, view_raw, 1, color[0], 0), // D3D11.1: ClearView clears depth only
                .uav => clearUavFloat(self_raw, view_raw, color),
                else => {},
            }
            return;
        }

        const self = fromOpaque(self_raw);
        self.clear_calls += 1;
        if (rects_raw) |rr| {
            const rects = rr[0..num_rects];
            if (hdr.tag == .texture2d and (view.kind == .rtv or view.kind == .dsv)) {
                const tex: *res.Texture2D = @ptrCast(@alignCast(res_unk));
                if (game_fixes.activeHooks().on_clear != null) {
                    var clr_hook = game_fixes.ClearHookInfo{
                        .is_depth = (view.kind == .dsv),
                        .width = tex.desc.Width,
                        .height = tex.desc.Height,
                        .format = @intFromEnum(tex.desc.Format),
                        .flags = 0x200 | num_rects,
                        .rgba = color.*,
                        .depth = color[0],
                    };
                    game_fixes.onClear(&clr_hook);
                }
                if (self.parent_device) |dev| {
                    if (dev.ensureGpuDevice()) |gpu| {
                        gpu.recordClearViewRects(view, color.*, rects) catch {};
                        return;
                    }
                }
            } else if (view.kind == .uav) {
                clearUavFloat(self_raw, view_raw, color);
            }
        }
    }
    fn discardView1(_: *anyopaque, _: ?*anyopaque, _: ?[*]const d3d.D3D11_RECT, _: u32) callconv(win_cc) void {}
    fn setResourceMinLod(_: *anyopaque, res_raw: ?*anyopaque, min_lod: f32) callconv(win_cc) void {
        const r = res_raw orelse return;
        const Header = extern struct { lpVtbl: usize, tag: res.ResourceTag };
        const hdr: *const Header = @ptrCast(@alignCast(r));
        const clamped: f32 = if (std.math.isNan(min_lod) or min_lod < 0.0) 0.0 else min_lod;
        if (hdr.tag == .texture2d) {
            const t: *res.Texture2D = @ptrCast(@alignCast(r));
            if ((t.desc.MiscFlags & 0x80) == 0) return; // D3D11_RESOURCE_MISC_RESOURCE_CLAMP
            if (t.min_lod != clamped) {
                t.min_lod = clamped;
                t.min_lod_gen +%= 1;
            }
        } else if (hdr.tag == .texture3d) {
            const t3: *res.Texture3D = @ptrCast(@alignCast(r));
            if ((t3.desc.MiscFlags & 0x80) == 0) return; // D3D11_RESOURCE_MISC_RESOURCE_CLAMP
            if (t3.min_lod != clamped) {
                t3.min_lod = clamped;
                t3.min_lod_gen +%= 1;
            }
        }
    }
    fn getResourceMinLod(_: *anyopaque, res_raw: ?*anyopaque) callconv(win_cc) f32 {
        const r = res_raw orelse return 0.0;
        const Header = extern struct { lpVtbl: usize, tag: res.ResourceTag };
        const hdr: *const Header = @ptrCast(@alignCast(r));
        if (hdr.tag == .texture2d) {
            const t: *res.Texture2D = @ptrCast(@alignCast(r));
            if ((t.desc.MiscFlags & 0x80) == 0) return 0.0;
            return t.min_lod;
        } else if (hdr.tag == .texture3d) {
            const t3: *res.Texture3D = @ptrCast(@alignCast(r));
            if ((t3.desc.MiscFlags & 0x80) == 0) return 0.0;
            return t3.min_lod;
        }
        return 0.0;
    }
};

/// Exact 134-slot Windows ID3D11DeviceContext / ID3D11DeviceContext1 COM vtable (slots 0..133).
pub const ContextVtbl = extern struct {
    // 0..2 IUnknown
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    // 3..6 ID3D11DeviceChild
    GetDevice: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) void,
    GetPrivateData: *const fn (*anyopaque, *const abi.Guid, *u32, ?*anyopaque) callconv(win_cc) i32,
    SetPrivateData: *const fn (*anyopaque, *const abi.Guid, u32, ?*const anyopaque) callconv(win_cc) i32,
    SetPrivateDataInterface: *const fn (*anyopaque, *const abi.Guid, ?*const anyopaque) callconv(win_cc) i32,
    // 7..19
    VSSetConstantBuffers: *const fn (*anyopaque, u32, u32, ?[*]const ?*anyopaque) callconv(win_cc) void,
    PSSetShaderResources: *const fn (*anyopaque, u32, u32, ?[*]const ?*anyopaque) callconv(win_cc) void,
    PSSetShader: *const fn (*anyopaque, ?*anyopaque, ?*const anyopaque, u32) callconv(win_cc) void,
    PSSetSamplers: *const fn (*anyopaque, u32, u32, ?[*]const ?*anyopaque) callconv(win_cc) void,
    VSSetShader: *const fn (*anyopaque, ?*anyopaque, ?*const anyopaque, u32) callconv(win_cc) void,
    DrawIndexed: *const fn (*anyopaque, u32, u32, i32) callconv(win_cc) void,
    Draw: *const fn (*anyopaque, u32, u32) callconv(win_cc) void,
    Map: *const fn (*anyopaque, ?*anyopaque, u32, d3d.D3D11_MAP, u32, ?*d3d.D3D11_MAPPED_SUBRESOURCE) callconv(win_cc) i32,
    Unmap: *const fn (*anyopaque, ?*anyopaque, u32) callconv(win_cc) void,
    PSSetConstantBuffers: *const fn (*anyopaque, u32, u32, ?[*]const ?*anyopaque) callconv(win_cc) void,
    IASetInputLayout: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) void,
    IASetVertexBuffers: *const fn (*anyopaque, u32, u32, ?[*]const ?*anyopaque, ?[*]const u32, ?[*]const u32) callconv(win_cc) void,
    IASetIndexBuffer: *const fn (*anyopaque, ?*anyopaque, dxgi.DXGI_FORMAT, u32) callconv(win_cc) void,
    // 20..40
    DrawIndexedInstanced: *const fn (*anyopaque, u32, u32, u32, i32, u32) callconv(win_cc) void,
    DrawInstanced: *const fn (*anyopaque, u32, u32, u32, u32) callconv(win_cc) void,
    GSSetConstantBuffers: *const fn (*anyopaque, u32, u32, ?[*]const ?*anyopaque) callconv(win_cc) void,
    GSSetShader: *const fn (*anyopaque, ?*anyopaque, ?*const anyopaque, u32) callconv(win_cc) void,
    IASetPrimitiveTopology: *const fn (*anyopaque, d3d.D3D_PRIMITIVE_TOPOLOGY) callconv(win_cc) void,
    VSSetShaderResources: *const fn (*anyopaque, u32, u32, ?[*]const ?*anyopaque) callconv(win_cc) void,
    VSSetSamplers: *const fn (*anyopaque, u32, u32, ?[*]const ?*anyopaque) callconv(win_cc) void,
    Begin: *const fn (*anyopaque, usize) callconv(win_cc) void,
    End: *const fn (*anyopaque, usize) callconv(win_cc) void,
    GetData: *const fn (*anyopaque, ?*anyopaque, ?*anyopaque, u32, u32) callconv(win_cc) i32,
    SetPredication: *const fn (*anyopaque, usize, usize) callconv(win_cc) void,
    GSSetShaderResources: *const fn (*anyopaque, u32, u32, ?[*]const ?*anyopaque) callconv(win_cc) void,
    GSSetSamplers: *const fn (*anyopaque, u32, u32, ?[*]const ?*anyopaque) callconv(win_cc) void,
    OMSetRenderTargets: *const fn (*anyopaque, u32, ?[*]const ?*anyopaque, ?*anyopaque) callconv(win_cc) void,
    OMSetRenderTargetsAndUnorderedAccessViews: *const fn (*anyopaque, u32, ?[*]const ?*anyopaque, ?*anyopaque, u32, u32, ?[*]const ?*anyopaque, ?*const u32) callconv(win_cc) void,
    OMSetBlendState: *const fn (*anyopaque, ?*anyopaque, ?*const [4]f32, u32) callconv(win_cc) void,
    OMSetDepthStencilState: *const fn (*anyopaque, ?*anyopaque, u32) callconv(win_cc) void,
    SOSetTargets: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    DrawAuto: *const fn (*anyopaque) callconv(win_cc) void,
    DrawIndexedInstancedIndirect: *const fn (*anyopaque, ?*anyopaque, u32) callconv(win_cc) void,
    DrawInstancedIndirect: *const fn (*anyopaque, ?*anyopaque, u32) callconv(win_cc) void,
    // 41..55
    Dispatch: *const fn (*anyopaque, u32, u32, u32) callconv(win_cc) void,
    DispatchIndirect: *const fn (*anyopaque, ?*anyopaque, u32) callconv(win_cc) void,
    RSSetState: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) void,
    RSSetViewports: *const fn (*anyopaque, u32, ?[*]const d3d.D3D11_VIEWPORT) callconv(win_cc) void,
    RSSetScissorRects: *const fn (*anyopaque, u32, ?[*]const d3d.D3D11_RECT) callconv(win_cc) void,
    CopySubresourceRegion: *const fn (*anyopaque, ?*anyopaque, u32, u32, u32, u32, ?*anyopaque, u32, ?*const d3d.D3D11_BOX) callconv(win_cc) void,
    CopyResource: *const fn (*anyopaque, ?*anyopaque, ?*anyopaque) callconv(win_cc) void,
    UpdateSubresource: *const fn (*anyopaque, ?*anyopaque, u32, ?*const d3d.D3D11_BOX, ?*const anyopaque, u32, u32) callconv(win_cc) void,
    CopyStructureCount: *const fn (*anyopaque, ?*anyopaque, u32, ?*anyopaque) callconv(win_cc) void,
    ClearRenderTargetView: *const fn (*anyopaque, ?*anyopaque, *const [4]f32) callconv(win_cc) void,
    ClearUnorderedAccessViewUint: *const fn (*anyopaque, ?*anyopaque, ?*const [4]u32) callconv(win_cc) void,
    ClearUnorderedAccessViewFloat: *const fn (*anyopaque, ?*anyopaque, ?*const [4]f32) callconv(win_cc) void,
    ClearDepthStencilView: *const fn (*anyopaque, ?*anyopaque, u32, f32, u8) callconv(win_cc) void,
    GenerateMips: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) void,
    SetResourceMinLOD: *const fn (*anyopaque, ?*anyopaque, f32) callconv(win_cc) void,
    // 56..71
    GetResourceMinLOD: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) f32,
    ResolveSubresource: *const fn (*anyopaque, ?*anyopaque, u32, ?*anyopaque, u32, u32) callconv(win_cc) void,
    ExecuteCommandList: *const fn (*anyopaque, usize, usize) callconv(win_cc) void,
    HSSetShaderResources: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    HSSetShader: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    HSSetSamplers: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    HSSetConstantBuffers: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    DSSetShaderResources: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    DSSetShader: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    DSSetSamplers: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    DSSetConstantBuffers: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    CSSetShaderResources: *const fn (*anyopaque, u32, u32, ?[*]const ?*anyopaque) callconv(win_cc) void,
    CSSetUnorderedAccessViews: *const fn (*anyopaque, u32, u32, ?[*]const ?*anyopaque, ?*const u32) callconv(win_cc) void,
    CSSetShader: *const fn (*anyopaque, ?*anyopaque, ?*const anyopaque, u32) callconv(win_cc) void,
    CSSetSamplers: *const fn (*anyopaque, u32, u32, ?[*]const ?*anyopaque) callconv(win_cc) void,
    CSSetConstantBuffers: *const fn (*anyopaque, u32, u32, ?[*]const ?*anyopaque) callconv(win_cc) void,
    // 72..114 (Getters, ClearState, Flush, GetType, GetContextFlags, FinishCommandList)
    VSGetConstantBuffers: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    PSGetShaderResources: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    PSGetShader: *const fn (*anyopaque, ?*?*anyopaque, ?[*]?*anyopaque, ?*u32) callconv(win_cc) void,
    PSGetSamplers: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    VSGetShader: *const fn (*anyopaque, ?*?*anyopaque, ?[*]?*anyopaque, ?*u32) callconv(win_cc) void,
    PSGetConstantBuffers: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    IAGetInputLayout: *const fn (*anyopaque, ?*?*anyopaque) callconv(win_cc) void,
    IAGetVertexBuffers: *const fn (*anyopaque, u32, u32, ?[*]?*anyopaque, ?[*]u32, ?[*]u32) callconv(win_cc) void,
    IAGetIndexBuffer: *const fn (*anyopaque, ?*?*anyopaque, ?*dxgi.DXGI_FORMAT, ?*u32) callconv(win_cc) void,
    GSGetConstantBuffers: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    GSGetShader: *const fn (*anyopaque, ?*?*anyopaque, ?[*]?*anyopaque, ?*u32) callconv(win_cc) void,
    IAGetPrimitiveTopology: *const fn (*anyopaque, ?*d3d.D3D_PRIMITIVE_TOPOLOGY) callconv(win_cc) void,
    VSGetShaderResources: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    VSGetSamplers: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    GetPredication: *const fn (*anyopaque, usize, usize) callconv(win_cc) void,
    GSGetShaderResources: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    GSGetSamplers: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    OMGetRenderTargets: *const fn (*anyopaque, u32, ?[*]?*anyopaque, ?*?*anyopaque) callconv(win_cc) void,
    OMGetRenderTargetsAndUnorderedAccessViews: *const fn (*anyopaque, u32, ?[*]?*anyopaque, ?*?*anyopaque, u32, u32, ?[*]?*anyopaque) callconv(win_cc) void,
    OMGetBlendState: *const fn (*anyopaque, ?*?*anyopaque, ?*[4]f32, ?*u32) callconv(win_cc) void,
    OMGetDepthStencilState: *const fn (*anyopaque, ?*?*anyopaque, ?*u32) callconv(win_cc) void,
    SOGetTargets: *const fn (*anyopaque, usize, usize) callconv(win_cc) void,
    RSGetState: *const fn (*anyopaque, ?*?*anyopaque) callconv(win_cc) void,
    RSGetViewports: *const fn (*anyopaque, ?*u32, ?[*]d3d.D3D11_VIEWPORT) callconv(win_cc) void,
    RSGetScissorRects: *const fn (*anyopaque, ?*u32, ?[*]d3d.D3D11_RECT) callconv(win_cc) void,
    HSGetShaderResources: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    HSGetShader: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    HSGetSamplers: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    HSGetConstantBuffers: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    DSGetShaderResources: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    DSGetShader: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    DSGetSamplers: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    DSGetConstantBuffers: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    CSGetShaderResources: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    CSGetUnorderedAccessViews: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    CSGetShader: *const fn (*anyopaque, ?*?*anyopaque, ?[*]?*anyopaque, ?*u32) callconv(win_cc) void,
    CSGetSamplers: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    CSGetConstantBuffers: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    ClearState: *const fn (*anyopaque) callconv(win_cc) void,
    Flush: *const fn (*anyopaque) callconv(win_cc) void,
    GetType: *const fn (*anyopaque) callconv(win_cc) u32,
    GetContextFlags: *const fn (*anyopaque) callconv(win_cc) u32,
    FinishCommandList: *const fn (*anyopaque, i32, ?*?*anyopaque) callconv(win_cc) i32,
    // 115..133 ID3D11DeviceContext1
    CopySubresourceRegion1: *const fn (*anyopaque, ?*anyopaque, u32, u32, u32, u32, ?*anyopaque, u32, ?*const d3d.D3D11_BOX, u32) callconv(win_cc) void,
    UpdateSubresource1: *const fn (*anyopaque, ?*anyopaque, u32, ?*const d3d.D3D11_BOX, ?*const anyopaque, u32, u32, u32) callconv(win_cc) void,
    DiscardResource: *const fn (*anyopaque, usize) callconv(win_cc) void,
    DiscardView: *const fn (*anyopaque, usize) callconv(win_cc) void,
    VSSetConstantBuffers1: *const fn (*anyopaque, u32, u32, ?[*]const ?*anyopaque, ?[*]const u32, ?[*]const u32) callconv(win_cc) void,
    HSSetConstantBuffers1: *const fn (*anyopaque, u32, u32, ?[*]const ?*anyopaque, ?[*]const u32, ?[*]const u32) callconv(win_cc) void,
    DSSetConstantBuffers1: *const fn (*anyopaque, u32, u32, ?[*]const ?*anyopaque, ?[*]const u32, ?[*]const u32) callconv(win_cc) void,
    GSSetConstantBuffers1: *const fn (*anyopaque, u32, u32, ?[*]const ?*anyopaque, ?[*]const u32, ?[*]const u32) callconv(win_cc) void,
    PSSetConstantBuffers1: *const fn (*anyopaque, u32, u32, ?[*]const ?*anyopaque, ?[*]const u32, ?[*]const u32) callconv(win_cc) void,
    CSSetConstantBuffers1: *const fn (*anyopaque, u32, u32, ?[*]const ?*anyopaque, ?[*]const u32, ?[*]const u32) callconv(win_cc) void,
    VSGetConstantBuffers1: *const fn (*anyopaque, u32, u32, ?[*]?*anyopaque, ?[*]u32, ?[*]u32) callconv(win_cc) void,
    HSGetConstantBuffers1: *const fn (*anyopaque, u32, u32, ?[*]?*anyopaque, ?[*]u32, ?[*]u32) callconv(win_cc) void,
    DSGetConstantBuffers1: *const fn (*anyopaque, u32, u32, ?[*]?*anyopaque, ?[*]u32, ?[*]u32) callconv(win_cc) void,
    GSGetConstantBuffers1: *const fn (*anyopaque, u32, u32, ?[*]?*anyopaque, ?[*]u32, ?[*]u32) callconv(win_cc) void,
    PSGetConstantBuffers1: *const fn (*anyopaque, u32, u32, ?[*]?*anyopaque, ?[*]u32, ?[*]u32) callconv(win_cc) void,
    CSGetConstantBuffers1: *const fn (*anyopaque, u32, u32, ?[*]?*anyopaque, ?[*]u32, ?[*]u32) callconv(win_cc) void,
    SwapDeviceContextState: *const fn (*anyopaque, ?*anyopaque, ?*?*anyopaque) callconv(win_cc) void,
    ClearView: *const fn (*anyopaque, ?*anyopaque, *const [4]f32, ?[*]const d3d.D3D11_RECT, u32) callconv(win_cc) void,
    DiscardView1: *const fn (*anyopaque, ?*anyopaque, ?[*]const d3d.D3D11_RECT, u32) callconv(win_cc) void,
};

comptime {
    abi.assertVtableCount(ContextVtbl, 134);
    abi.assertVtableSlot(ContextVtbl, "DrawIndexed", 12);
    abi.assertVtableSlot(ContextVtbl, "Draw", 13);
    abi.assertVtableSlot(ContextVtbl, "Map", 14);
    abi.assertVtableSlot(ContextVtbl, "IASetPrimitiveTopology", 24);
    abi.assertVtableSlot(ContextVtbl, "OMSetRenderTargets", 33);
    abi.assertVtableSlot(ContextVtbl, "Dispatch", 41);
    abi.assertVtableSlot(ContextVtbl, "RSSetViewports", 44);
    abi.assertVtableSlot(ContextVtbl, "CopyResource", 47);
    abi.assertVtableSlot(ContextVtbl, "UpdateSubresource", 48);
    abi.assertVtableSlot(ContextVtbl, "ClearRenderTargetView", 50);
    abi.assertVtableSlot(ContextVtbl, "ClearDepthStencilView", 53);
    abi.assertVtableSlot(ContextVtbl, "CSSetShader", 69);
    abi.assertVtableSlot(ContextVtbl, "Flush", 111);
    abi.assertVtableSlot(ContextVtbl, "FinishCommandList", 114);
    abi.assertVtableSlot(ContextVtbl, "CopySubresourceRegion1", 115);
    abi.assertVtableSlot(ContextVtbl, "UpdateSubresource1", 116);
    abi.assertVtableSlot(ContextVtbl, "VSSetConstantBuffers1", 119);
    abi.assertVtableSlot(ContextVtbl, "PSSetConstantBuffers1", 123);
    abi.assertVtableSlot(ContextVtbl, "ClearView", 132);
    abi.assertVtableSlot(ContextVtbl, "DiscardView1", 133);
}

const context_vtbl = ContextVtbl{
    .QueryInterface = Context.qi,
    .AddRef = Context.addRef,
    .Release = Context.release,
    .GetDevice = Context.getDevice,
    .GetPrivateData = Context.getPriv,
    .SetPrivateData = Context.setPriv,
    .SetPrivateDataInterface = Context.setPrivIface,
    .VSSetConstantBuffers = Context.vsSetConstantBuffers,
    .PSSetShaderResources = Context.psSetShaderResources,
    .PSSetShader = Context.psSetShader,
    .PSSetSamplers = Context.psSetSamplers,
    .VSSetShader = Context.vsSetShader,
    .DrawIndexed = Context.drawIndexed,
    .Draw = Context.draw,
    .Map = Context.map,
    .Unmap = Context.unmap,
    .PSSetConstantBuffers = Context.psSetConstantBuffers,
    .IASetInputLayout = Context.iaSetInputLayout,
    .IASetVertexBuffers = Context.iaSetVertexBuffers,
    .IASetIndexBuffer = Context.iaSetIndexBuffer,
    .DrawIndexedInstanced = Context.drawIndexedInstanced,
    .DrawInstanced = Context.drawInstanced,
    .GSSetConstantBuffers = Context.gsSetConstantBuffers,
    .GSSetShader = Context.gsSetShader,
    .IASetPrimitiveTopology = Context.iaSetPrimitiveTopology,
    .VSSetShaderResources = Context.vsSetShaderResources,
    .VSSetSamplers = Context.vsSetSamplers,
    .Begin = Context.beginQuery,
    .End = Context.endQuery,
    .GetData = Context.getData,
    .SetPredication = Context.noopArgs2,
    .GSSetShaderResources = Context.gsSetShaderResources,
    .GSSetSamplers = Context.gsSetSamplers,
    .OMSetRenderTargets = Context.omSetRenderTargets,
    .OMSetRenderTargetsAndUnorderedAccessViews = Context.omSetRenderTargetsAndUavs,
    .OMSetBlendState = Context.omSetBlendState,
    .OMSetDepthStencilState = Context.omSetDepthStencilState,
    .SOSetTargets = Context.noopArgs3,
    .DrawAuto = Context.noopVoid,
    .DrawIndexedInstancedIndirect = Context.drawIndexedInstancedIndirect,
    .DrawInstancedIndirect = Context.drawInstancedIndirect,
    .Dispatch = Context.dispatch,
    .DispatchIndirect = Context.dispatchIndirect,
    .RSSetState = Context.rsSetState,
    .RSSetViewports = Context.rsSetViewports,
    .RSSetScissorRects = Context.rsSetScissorRects,
    .CopySubresourceRegion = Context.copySubresourceRegion,
    .CopyResource = Context.copyResource,
    .UpdateSubresource = Context.updateSubresource,
    .CopyStructureCount = Context.copyStructureCount,
    .ClearRenderTargetView = Context.clearRenderTargetView,
    .ClearUnorderedAccessViewUint = Context.clearUavUint,
    .ClearUnorderedAccessViewFloat = Context.clearUavFloat,
    .ClearDepthStencilView = Context.clearDepthStencilView,
    .GenerateMips = Context.generateMips,
    .SetResourceMinLOD = Context.setResourceMinLod,
    .GetResourceMinLOD = Context.getResourceMinLod,
    .ResolveSubresource = Context.resolveSubresource,
    .ExecuteCommandList = Context.noopArgs2,
    .HSSetShaderResources = Context.noopArgs3,
    .HSSetShader = Context.noopArgs3,
    .HSSetSamplers = Context.noopArgs3,
    .HSSetConstantBuffers = Context.noopArgs3,
    .DSSetShaderResources = Context.noopArgs3,
    .DSSetShader = Context.noopArgs3,
    .DSSetSamplers = Context.noopArgs3,
    .DSSetConstantBuffers = Context.noopArgs3,
    .CSSetShaderResources = Context.csSetShaderResources,
    .CSSetUnorderedAccessViews = Context.csSetUnorderedAccessViews,
    .CSSetShader = Context.csSetShader,
    .CSSetSamplers = Context.csSetSamplers,
    .CSSetConstantBuffers = Context.csSetConstantBuffers,
    .VSGetConstantBuffers = Context.noopArgs3,
    .PSGetShaderResources = Context.noopArgs3,
    .PSGetShader = Context.psGetShader,
    .PSGetSamplers = Context.noopArgs3,
    .VSGetShader = Context.vsGetShader,
    .PSGetConstantBuffers = Context.noopArgs3,
    .IAGetInputLayout = Context.iaGetInputLayout,
    .IAGetVertexBuffers = Context.iaGetVertexBuffers,
    .IAGetIndexBuffer = Context.iaGetIndexBuffer,
    .GSGetConstantBuffers = Context.noopArgs3,
    .GSGetShader = Context.gsGetShader,
    .IAGetPrimitiveTopology = Context.iaGetPrimitiveTopology,
    .VSGetShaderResources = Context.noopArgs3,
    .VSGetSamplers = Context.noopArgs3,
    .GetPredication = Context.noopArgs2,
    .GSGetShaderResources = Context.noopArgs3,
    .GSGetSamplers = Context.noopArgs3,
    .OMGetRenderTargets = Context.omGetRenderTargets,
    .OMGetRenderTargetsAndUnorderedAccessViews = Context.omGetRenderTargetsAndUavs,
    .OMGetBlendState = Context.omGetBlendState,
    .OMGetDepthStencilState = Context.omGetDepthStencilState,
    .SOGetTargets = Context.noopArgs2,
    .RSGetState = Context.rsGetState,
    .RSGetViewports = Context.rsGetViewports,
    .RSGetScissorRects = Context.rsGetScissorRects,
    .HSGetShaderResources = Context.noopArgs3,
    .HSGetShader = Context.noopArgs3,
    .HSGetSamplers = Context.noopArgs3,
    .HSGetConstantBuffers = Context.noopArgs3,
    .DSGetShaderResources = Context.noopArgs3,
    .DSGetShader = Context.noopArgs3,
    .DSGetSamplers = Context.noopArgs3,
    .DSGetConstantBuffers = Context.noopArgs3,
    .CSGetShaderResources = Context.noopArgs3,
    .CSGetUnorderedAccessViews = Context.noopArgs3,
    .CSGetShader = Context.csGetShader,
    .CSGetSamplers = Context.noopArgs3,
    .CSGetConstantBuffers = Context.noopArgs3,
    .ClearState = Context.clearState,
    .Flush = Context.flush,
    .GetType = Context.getContextType,
    .GetContextFlags = Context.getContextFlags,
    .FinishCommandList = Context.noopFinishCmdList,
    .CopySubresourceRegion1 = Context.copySubresourceRegion1,
    .UpdateSubresource1 = Context.updateSubresource1,
    .DiscardResource = Context.noopArgs1,
    .DiscardView = Context.noopArgs1,
    .VSSetConstantBuffers1 = Context.vsSetConstantBuffers1,
    .HSSetConstantBuffers1 = Context.noopSetConstantBuffers1,
    .DSSetConstantBuffers1 = Context.noopSetConstantBuffers1,
    .GSSetConstantBuffers1 = Context.gsSetConstantBuffers1,
    .PSSetConstantBuffers1 = Context.psSetConstantBuffers1,
    .CSSetConstantBuffers1 = Context.csSetConstantBuffers1,
    .VSGetConstantBuffers1 = Context.noopGetConstantBuffers1,
    .HSGetConstantBuffers1 = Context.noopGetConstantBuffers1,
    .DSGetConstantBuffers1 = Context.noopGetConstantBuffers1,
    .GSGetConstantBuffers1 = Context.noopGetConstantBuffers1,
    .PSGetConstantBuffers1 = Context.noopGetConstantBuffers1,
    .CSGetConstantBuffers1 = Context.noopGetConstantBuffers1,
    .SwapDeviceContextState = Context.swapDeviceContextState,
    .ClearView = Context.clearView,
    .DiscardView1 = Context.discardView1,
};

/// Embedded IDXGIDevice / IDXGIDevice1 / IDXGIDevice2 / IDXGIDevice3 COM interface on Device.
pub const DxgiDeviceSub = extern struct {
    lpVtbl: *const IDXGIDevice3Vtbl = &dxgi_device_vtbl,

    fn owner(self_raw: *anyopaque) *Device {
        const sub: *DxgiDeviceSub = @ptrCast(@alignCast(self_raw));
        return @fieldParentPtr("dxgi_iface", sub);
    }

    fn qi(self_raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        return Device.qi(owner(self_raw), riid, ppv);
    }
    fn addRef(self_raw: *anyopaque) callconv(win_cc) u32 {
        return Device.addRef(owner(self_raw));
    }
    fn release(self_raw: *anyopaque) callconv(win_cc) u32 {
        return Device.release(owner(self_raw));
    }
    fn setPrivateData(_: *anyopaque, _: *const abi.Guid, _: u32, _: ?*const anyopaque) callconv(win_cc) i32 {
        return HResult.S_OK;
    }
    fn setPrivateDataInterface(_: *anyopaque, _: *const abi.Guid, _: ?*const anyopaque) callconv(win_cc) i32 {
        return HResult.S_OK;
    }
    fn getPrivateData(_: *anyopaque, _: *const abi.Guid, _: *u32, _: ?*anyopaque) callconv(win_cc) i32 {
        return HResult.DXGI_ERROR_NOT_FOUND;
    }
    fn getParent(self_raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const dev = owner(self_raw);
        const ad = dev.ensureDxgiAdapter() orelse {
            ppv.* = null;
            return HResult.E_NOINTERFACE;
        };
        return ad.lpVtbl.QueryInterface(ad, riid, ppv);
    }
    fn getAdapter(self_raw: *anyopaque, pp_adapter: *?*anyopaque) callconv(win_cc) i32 {
        const dev = owner(self_raw);
        const ad = dev.ensureDxgiAdapter() orelse {
            pp_adapter.* = null;
            return HResult.E_FAIL;
        };
        return ad.lpVtbl.QueryInterface(ad, &abi.IID.IDXGIAdapter, pp_adapter);
    }
    fn createSurface(_: *anyopaque, _: ?*const anyopaque, _: u32, _: u32, _: ?*const anyopaque, pp_surface: *?*anyopaque) callconv(win_cc) i32 {
        pp_surface.* = null;
        return HResult.E_NOTIMPL;
    }
    fn queryResourceResidency(_: *anyopaque, _: ?[*]const ?*anyopaque, residency_status: ?[*]u32, num_resources: u32) callconv(win_cc) i32 {
        if (residency_status) |arr| {
            for (0..num_resources) |i| {
                arr[i] = 1; // DXGI_RESIDENCY_FULLY_RESIDENT
            }
        }
        return HResult.S_OK;
    }
    fn setGpuThreadPriority(self_raw: *anyopaque, priority: i32) callconv(win_cc) i32 {
        if (priority < -7 or priority > 7) return HResult.E_INVALIDARG;
        owner(self_raw).gpu_thread_priority = priority;
        return HResult.S_OK;
    }
    fn getGpuThreadPriority(self_raw: *anyopaque, out_priority: *i32) callconv(win_cc) i32 {
        out_priority.* = owner(self_raw).gpu_thread_priority;
        return HResult.S_OK;
    }
    fn setMaximumFrameLatency(self_raw: *anyopaque, max_latency: u32) callconv(win_cc) i32 {
        if (max_latency > 16) return HResult.DXGI_ERROR_INVALID_CALL;
        owner(self_raw).max_frame_latency = if (max_latency == 0) 3 else max_latency;
        return HResult.S_OK;
    }
    fn getMaximumFrameLatency(self_raw: *anyopaque, out_latency: *u32) callconv(win_cc) i32 {
        out_latency.* = owner(self_raw).max_frame_latency;
        return HResult.S_OK;
    }
    fn offerResources(_: *anyopaque, _: u32, _: ?[*]const ?*anyopaque, _: u32) callconv(win_cc) i32 {
        return HResult.S_OK;
    }
    fn reclaimResources(_: *anyopaque, _: u32, _: ?[*]const ?*anyopaque, discarded: ?*i32) callconv(win_cc) i32 {
        if (discarded) |d| d.* = 0;
        return HResult.S_OK;
    }
    fn enqueueSetEvent(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
        return HResult.S_OK;
    }
    fn trim(_: *anyopaque) callconv(win_cc) void {}
};

const dxgi_device_vtbl = IDXGIDevice3Vtbl{
    .QueryInterface = DxgiDeviceSub.qi,
    .AddRef = DxgiDeviceSub.addRef,
    .Release = DxgiDeviceSub.release,
    .SetPrivateData = DxgiDeviceSub.setPrivateData,
    .SetPrivateDataInterface = DxgiDeviceSub.setPrivateDataInterface,
    .GetPrivateData = DxgiDeviceSub.getPrivateData,
    .GetParent = DxgiDeviceSub.getParent,
    .GetAdapter = DxgiDeviceSub.getAdapter,
    .CreateSurface = DxgiDeviceSub.createSurface,
    .QueryResourceResidency = DxgiDeviceSub.queryResourceResidency,
    .SetGPUThreadPriority = DxgiDeviceSub.setGpuThreadPriority,
    .GetGPUThreadPriority = DxgiDeviceSub.getGpuThreadPriority,
    .SetMaximumFrameLatency = DxgiDeviceSub.setMaximumFrameLatency,
    .GetMaximumFrameLatency = DxgiDeviceSub.getMaximumFrameLatency,
    .OfferResources = DxgiDeviceSub.offerResources,
    .ReclaimResources = DxgiDeviceSub.reclaimResources,
    .EnqueueSetEvent = DxgiDeviceSub.enqueueSetEvent,
    .Trim = DxgiDeviceSub.trim,
};

/// Embedded cross-DLL IBittersVulkanBridge COM interface on Device.
pub const VulkanBridgeSub = extern struct {
    lpVtbl: *const abi.IBittersVulkanBridgeVtbl = &vulkan_bridge_vtbl,

    fn owner(self_raw: *anyopaque) *Device {
        const sub: *VulkanBridgeSub = @ptrCast(@alignCast(self_raw));
        return @fieldParentPtr("bridge_iface", sub);
    }

    fn qi(self_raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        return Device.qi(owner(self_raw), riid, ppv);
    }
    fn addRef(self_raw: *anyopaque) callconv(win_cc) u32 {
        return Device.addRef(owner(self_raw));
    }
    fn release(self_raw: *anyopaque) callconv(win_cc) u32 {
        return Device.release(owner(self_raw));
    }
    fn createBackbufferTexture(
        _: *anyopaque,
        width: u32,
        height: u32,
        dxgi_format: u32,
        sample_count: u32,
        sample_quality: u32,
        out_info: *abi.BittersBackbufferInfo,
    ) callconv(win_cc) i32 {
        const fmt: dxgi.DXGI_FORMAT = @enumFromInt(dxgi_format);
        const bb_desc = d3d.D3D11_TEXTURE2D_DESC{
            .Width = @max(width, 1),
            .Height = @max(height, 1),
            .MipLevels = 1,
            .ArraySize = 1,
            .Format = if (fmt == .UNKNOWN) .B8G8R8A8_UNORM else fmt,
            .SampleDesc = .{ .Count = @max(sample_count, 1), .Quality = sample_quality },
            .Usage = .DEFAULT,
            .BindFlags = d3d.D3D11_BIND_FLAG.RENDER_TARGET | d3d.D3D11_BIND_FLAG.SHADER_RESOURCE | d3d.D3D11_BIND_FLAG.UNORDERED_ACCESS,
        };
        const bb = res.Texture2D.create(bb_desc, null) orelse {
            out_info.* = .{};
            return HResult.E_OUTOFMEMORY;
        };
        const is_rgba = bb.desc.Format == .R8G8B8A8_UNORM or bb.desc.Format == .R8G8B8A8_UNORM_SRGB or bb.desc.Format == .R8G8B8A8_TYPELESS;
        out_info.* = .{
            .texture_unk = @ptrCast(bb),
            .pixels_ptr = bb.slice().ptr,
            .pixels_len = bb.slice().len,
            .row_pitch = bb.row_pitch,
            .is_rgba = if (is_rgba) 1 else 0,
        };
        return HResult.S_OK;
    }
    fn flushForPresent(self_raw: *anyopaque, backbuffer_unk: ?*anyopaque) callconv(win_cc) void {
        onSwapChainBeforePresent(owner(self_raw), backbuffer_unk);
    }
    fn getVulkanDevice(self_raw: *anyopaque, out_info: *abi.BittersVulkanDeviceInfo) callconv(win_cc) i32 {
        const dev = owner(self_raw);
        const gpu = dev.ensureGpuDevice() orelse {
            out_info.* = .{};
            return HResult.E_NOTIMPL;
        };
        if (!gpu.wsi_enabled or gpu.dev == null or gpu.queue == null) {
            out_info.* = .{};
            return HResult.E_NOTIMPL;
        }
        out_info.* = .{
            .vk_instance = gpu.instance,
            .vk_phys_dev = gpu.phys_dev,
            .vk_device = gpu.dev,
            .vk_queue = gpu.queue,
            .queue_family_index = gpu.queue_family,
        };
        return HResult.S_OK;
    }
    fn presentToSwapchainImage(
        self_raw: *anyopaque,
        backbuffer_unk: ?*anyopaque,
        dst_vk_image: u64,
        dst_width: u32,
        dst_height: u32,
        wait_sem: u64,
        signal_sem: u64,
    ) callconv(win_cc) i32 {
        const dev = owner(self_raw);
        const gpu = dev.ensureGpuDevice() orelse return HResult.E_NOTIMPL;
        const bb_raw = backbuffer_unk orelse return HResult.E_INVALIDARG;
        const bb: *res.Texture2D = @ptrCast(@alignCast(bb_raw));
        g_present_trace_n += 1;
        const dc_now: u64 = if (dev.immediate_ctx) |c| c.draw_calls else 0;
        const frame_draws = dc_now -| g_prev_present_draws;
        g_prev_present_draws = dc_now;
        if (game_fixes.activeHooks().on_present_frame != null) {
            var pf_hook = game_fixes.PresentFrameHookInfo{
                .present_index = g_present_trace_n,
                .frame_draws = frame_draws,
                .gpu_opaque = @ptrCast(gpu),
                .backbuffer_opaque = @ptrCast(bb),
            };
            game_fixes.onPresentFrame(&pf_hook);
        }
        const regress_sample = g_present_trace_n == 30 or g_present_trace_n == 90 or (g_present_trace_n > 0 and (g_present_trace_n % 120) == 0);
        if ((trace.regressProbeEnabled() or trace.dumpPpmPath() != null) and regress_sample) {
            gpu.probeBackbufferStats(bb, g_present_trace_n, frame_draws);
        }
        if (gpu.presentBackbufferToImage(bb, dst_vk_image, dst_width, dst_height, wait_sem, signal_sem)) {
            const trace_sample = g_present_trace_n <= 5 or (g_present_trace_n > 0 and (g_present_trace_n % 120) == 0);
            if ((trace.regressProbeEnabled() and regress_sample) or (trace.enabled() and trace_sample)) {
                const dc: u64 = if (dev.immediate_ctx) |c| c.draw_calls else 0;
                const gdc: u64 = if (dev.immediate_ctx) |c| c.gpu_draws_executed else 0;
                trace.logAlways("bitters-present-gpu #{d}: {d}x{d}->{d}x{d} draws={d} gpu={d} flushes={d}\n", .{
                    g_present_trace_n, bb.desc.Width, bb.desc.Height, dst_width, dst_height, dc, gdc, gpu.total_flushes,
                });
            }
            return HResult.S_OK;
        }
        return HResult.E_FAIL;
    }
};

const vulkan_bridge_vtbl = abi.IBittersVulkanBridgeVtbl{
    .QueryInterface = VulkanBridgeSub.qi,
    .AddRef = VulkanBridgeSub.addRef,
    .Release = VulkanBridgeSub.release,
    .CreateBackbufferTexture = VulkanBridgeSub.createBackbufferTexture,
    .FlushForPresent = VulkanBridgeSub.flushForPresent,
    .GetVulkanDevice = VulkanBridgeSub.getVulkanDevice,
    .PresentToSwapchainImage = VulkanBridgeSub.presentToSwapchainImage,
};

pub const Device = extern struct {
    lpVtbl: *const ID3D11Device1Vtbl = &device_vtbl,
    dxgi_iface: DxgiDeviceSub = .{},
    bridge_iface: VulkanBridgeSub = .{},
    refs: abi.ComRefCount = .{},
    feature_level: u32 = 0xB000,
    creation_flags: u32 = 0,
    exception_mode: u32 = 0,
    max_frame_latency: u32 = 3,
    gpu_thread_priority: i32 = 0,
    immediate_ctx: ?*Context = null,
    dxgi_adapter: ?*abi.IUnknown = null,
    gpu_dev: ?*anyopaque = null,
    gpu_init_attempted: bool = false,

    pub fn ensureGpuDevice(self: *Device) ?*executor.GpuDevice {
        if (self.gpu_dev) |p| return @ptrCast(@alignCast(p));
        if (self.gpu_init_attempted) return null;
        self.gpu_init_attempted = true;
        if (executor.GpuDevice.create()) |gpu| {
            self.gpu_dev = gpu;
            return gpu;
        }
        return null;
    }

    pub fn ensureDxgiAdapter(self: *Device) ?*abi.IUnknown {
        if (@atomicLoad(?*abi.IUnknown, &self.dxgi_adapter, .acquire)) |ad| return ad;
        var fac_raw: ?*anyopaque = null;
        if (HResult.failed(dxgi_factory.createFactoryCommon(&abi.IID.IDXGIFactory2, &fac_raw)) or fac_raw == null) {
            return null;
        }
        const fac: *dxgi_factory.Factory = @ptrCast(@alignCast(fac_raw.?));
        defer _ = fac.lpVtbl.Release(fac);
        var ad_raw: ?*anyopaque = null;
        if (HResult.failed(fac.lpVtbl.EnumAdapters1(fac, 0, &ad_raw)) or ad_raw == null) {
            return null;
        }
        const ad_unk: *abi.IUnknown = @ptrCast(@alignCast(ad_raw.?));
        if (@cmpxchgStrong(?*abi.IUnknown, &self.dxgi_adapter, null, ad_unk, .acq_rel, .acquire)) |existing| {
            _ = ad_unk.lpVtbl.Release(ad_unk);
            return existing;
        }
        return ad_unk;
    }

    pub fn create(feature_level: u32, creation_flags: u32) ?*Device {
        return createWithAdapter(null, feature_level, creation_flags);
    }

    pub fn createWithAdapter(adapter_raw: ?*anyopaque, feature_level: u32, creation_flags: u32) ?*Device {
        const self = std.heap.page_allocator.create(Device) catch return null;
        self.* = .{
            .feature_level = feature_level,
            .creation_flags = creation_flags,
        };
        if (adapter_raw) |ap| {
            const ad_unk: *abi.IUnknown = @ptrCast(@alignCast(ap));
            _ = ad_unk.lpVtbl.AddRef(ad_unk);
            self.dxgi_adapter = ad_unk;
        }
        self.immediate_ctx = Context.create(self) orelse {
            if (self.dxgi_adapter) |ad| _ = ad.lpVtbl.Release(ad);
            std.heap.page_allocator.destroy(self);
            return null;
        };
        return self;
    }

    fn fromOpaque(p: *anyopaque) *Device {
        return @ptrCast(@alignCast(p));
    }

    fn qi(self_raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (riid.eql(abi.IID.IUnknown) or
            riid.eql(abi.IID.ID3D11Device) or
            riid.eql(abi.IID.ID3D11Device1))
        {
            _ = self.refs.addRef();
            ppv.* = self;
            return HResult.S_OK;
        }
        if (riid.eql(abi.IID.IDXGIObject) or
            riid.eql(abi.IID.IDXGIDevice) or
            riid.eql(abi.IID.IDXGIDevice1) or
            riid.eql(abi.IID.IDXGIDevice2) or
            riid.eql(abi.IID.IDXGIDevice3))
        {
            _ = self.refs.addRef();
            ppv.* = &self.dxgi_iface;
            return HResult.S_OK;
        }
        if (riid.eql(abi.IID.IBittersVulkanBridge)) {
            _ = self.refs.addRef();
            ppv.* = &self.bridge_iface;
            return HResult.S_OK;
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
            if (self.gpu_dev) |gp| {
                const gpu: *executor.GpuDevice = @ptrCast(@alignCast(gp));
                gpu.destroy();
            }
            if (self.dxgi_adapter) |ad| _ = ad.lpVtbl.Release(ad);
            if (self.immediate_ctx) |c| _ = Context.release(c);
            std.heap.page_allocator.destroy(self);
        }
        return rem;
    }

    fn createBuffer(_: *anyopaque, desc: *const d3d.D3D11_BUFFER_DESC, init_data: ?*const d3d.D3D11_SUBRESOURCE_DATA, out: ?*?*anyopaque) callconv(win_cc) i32 {
        if (out == null) return HResult.S_FALSE;
        const b = res.Buffer.create(desc.*, init_data) orelse return HResult.E_OUTOFMEMORY;
        out.?.* = b;
        return HResult.S_OK;
    }
    fn createTexture1D(_: *anyopaque, desc_raw: *const anyopaque, init_raw: ?*const anyopaque, out: ?*?*anyopaque) callconv(win_cc) i32 {
        if (out == null) return HResult.S_FALSE;
        const desc: *const d3d.D3D11_TEXTURE1D_DESC = @ptrCast(@alignCast(desc_raw));
        const init_data: ?*const d3d.D3D11_SUBRESOURCE_DATA = if (init_raw) |p| @ptrCast(@alignCast(p)) else null;
        const t = res.Texture2D.create1D(desc.*, init_data) orelse return HResult.E_OUTOFMEMORY;
        out.?.* = t;
        return HResult.S_OK;
    }
    fn createTexture2D(_: *anyopaque, desc: *const d3d.D3D11_TEXTURE2D_DESC, init_data: ?*const d3d.D3D11_SUBRESOURCE_DATA, out: ?*?*anyopaque) callconv(win_cc) i32 {
        if (out == null) return HResult.S_FALSE;
        const t = res.Texture2D.create(desc.*, init_data) orelse return HResult.E_OUTOFMEMORY;
        out.?.* = t;
        return HResult.S_OK;
    }
    fn createTexture3D(_: *anyopaque, desc_raw: *const anyopaque, init_raw: ?*const anyopaque, out: ?*?*anyopaque) callconv(win_cc) i32 {
        if (out == null) return HResult.S_FALSE;
        const desc: *const d3d.D3D11_TEXTURE3D_DESC = @ptrCast(@alignCast(desc_raw));
        const init_data: ?*const d3d.D3D11_SUBRESOURCE_DATA = if (init_raw) |p| @ptrCast(@alignCast(p)) else null;
        const t = res.Texture3D.create(desc.*, init_data) orelse return HResult.E_OUTOFMEMORY;
        out.?.* = t;
        return HResult.S_OK;
    }
    fn createSrv(_: *anyopaque, r: ?*anyopaque, desc_opt: ?*const d3d.D3D11_SHADER_RESOURCE_VIEW_DESC, out: ?*?*anyopaque) callconv(win_cc) i32 {
        if (out == null) return HResult.S_FALSE;
        const v = res.View.create(.srv, r) orelse return HResult.E_OUTOFMEMORY;
        if (desc_opt) |d| {
            v.srv_desc = d.*;
            v.normalizeDesc();
        }
        out.?.* = v;
        return HResult.S_OK;
    }
    fn createUav(_: *anyopaque, r: ?*anyopaque, desc_opt: ?*const d3d.D3D11_UNORDERED_ACCESS_VIEW_DESC, out: ?*?*anyopaque) callconv(win_cc) i32 {
        if (out == null) return HResult.S_FALSE;
        const v = res.View.create(.uav, r) orelse return HResult.E_OUTOFMEMORY;
        if (desc_opt) |d| {
            v.uav_desc = d.*;
            v.normalizeDesc();
        }
        out.?.* = v;
        return HResult.S_OK;
    }
    fn createRtv(_: *anyopaque, r: ?*anyopaque, desc_opt: ?*const d3d.D3D11_RENDER_TARGET_VIEW_DESC, out: ?*?*anyopaque) callconv(win_cc) i32 {
        if (out == null) return HResult.S_FALSE;
        const v = res.View.create(.rtv, r) orelse return HResult.E_OUTOFMEMORY;
        if (desc_opt) |d| {
            v.rtv_desc = d.*;
            v.normalizeDesc();
        }
        out.?.* = v;
        return HResult.S_OK;
    }
    fn createDsv(_: *anyopaque, r: ?*anyopaque, desc_opt: ?*const d3d.D3D11_DEPTH_STENCIL_VIEW_DESC, out: ?*?*anyopaque) callconv(win_cc) i32 {
        if (out == null) return HResult.S_FALSE;
        const v = res.View.create(.dsv, r) orelse return HResult.E_OUTOFMEMORY;
        if (desc_opt) |d| {
            v.dsv_desc = d.*;
            v.normalizeDesc();
        }
        out.?.* = v;
        return HResult.S_OK;
    }
    fn createInputLayout(_: *anyopaque, elems: ?[*]const d3d.D3D11_INPUT_ELEMENT_DESC, count: u32, sig_ptr: ?*const anyopaque, sig_len: usize, out: ?*?*anyopaque) callconv(win_cc) i32 {
        if (out == null) return HResult.S_FALSE;
        var h: u64 = count;
        if (elems) |arr| {
            for (0..count) |i| {
                h ^= simd_hash.hashStateStruct(d3d.D3D11_INPUT_ELEMENT_DESC, &arr[i]);
            }
        }
        const sig_slice: ?[]const u8 = if (sig_ptr) |p|
            (if (sig_len > 0) @as([*]const u8, @ptrCast(p))[0..sig_len] else null)
        else
            null;
        if (sig_slice) |sb| {
            const key = simd_hash.hashBytecodeBlake3(sb);
            h ^= std.mem.readInt(u64, key[0..8], .little);
        }
        const il = res.StateObject.createInputLayout(h, elems, count, sig_slice) orelse return HResult.E_OUTOFMEMORY;
        out.?.* = il;
        return HResult.S_OK;
    }
    fn createShaderCommon(kind: res.ShaderKind, bytecode_raw: ?*const anyopaque, len: usize, out: ?*?*anyopaque) i32 {
        if (out == null) return HResult.S_FALSE;
        const p = bytecode_raw orelse return HResult.E_INVALIDARG;
        if (len == 0) return HResult.E_INVALIDARG;
        game_fixes.onCreateShader(@intFromEnum(kind), len);
        const bytes: [*]const u8 = @ptrCast(p);
        const sh = res.Shader.create(kind, bytes[0..len]) orelse return HResult.E_OUTOFMEMORY;
        out.?.* = sh;
        return HResult.S_OK;
    }
    fn createVertexShader(_: *anyopaque, bc: ?*const anyopaque, len: usize, _: ?*anyopaque, out: ?*?*anyopaque) callconv(win_cc) i32 {
        return createShaderCommon(.vertex, bc, len, out);
    }
    fn createPixelShader(_: *anyopaque, bc: ?*const anyopaque, len: usize, _: ?*anyopaque, out: ?*?*anyopaque) callconv(win_cc) i32 {
        return createShaderCommon(.pixel, bc, len, out);
    }
    fn createComputeShader(_: *anyopaque, bc: ?*const anyopaque, len: usize, _: ?*anyopaque, out: ?*?*anyopaque) callconv(win_cc) i32 {
        return createShaderCommon(.compute, bc, len, out);
    }
    fn createGeometryShader(_: *anyopaque, bc: ?*const anyopaque, len: usize, _: ?*anyopaque, out: ?*?*anyopaque) callconv(win_cc) i32 {
        return createShaderCommon(.geometry, bc, len, out);
    }
    fn createHullShader(_: *anyopaque, bc: ?*const anyopaque, len: usize, _: ?*anyopaque, out: ?*?*anyopaque) callconv(win_cc) i32 {
        return createShaderCommon(.hull, bc, len, out);
    }
    fn createDomainShader(_: *anyopaque, bc: ?*const anyopaque, len: usize, _: ?*anyopaque, out: ?*?*anyopaque) callconv(win_cc) i32 {
        return createShaderCommon(.domain, bc, len, out);
    }
    fn createGsSo(_: *anyopaque, bc: ?*const anyopaque, len: usize, _: ?*const anyopaque, _: u32, _: ?*const u32, _: u32, _: u32, _: ?*anyopaque, out: ?*?*anyopaque) callconv(win_cc) i32 {
        return createShaderCommon(.geometry, bc, len, out);
    }
    fn createClassLinkage(_: *anyopaque, out: ?*?*anyopaque) callconv(win_cc) i32 {
        if (out) |o| o.* = null;
        return HResult.E_NOTIMPL;
    }
    fn createBlendState(_: *anyopaque, desc: *const d3d.D3D11_BLEND_DESC, out: ?*?*anyopaque) callconv(win_cc) i32 {
        if (out == null) return HResult.S_FALSE;
        const s = res.StateObject.create(.blend, simd_hash.hashStateStruct(d3d.D3D11_BLEND_DESC, desc), 0) orelse return HResult.E_OUTOFMEMORY;
        s.blend_desc = desc.*;
        out.?.* = s;
        return HResult.S_OK;
    }
    fn createDepthStencilState(_: *anyopaque, desc: *const d3d.D3D11_DEPTH_STENCIL_DESC, out: ?*?*anyopaque) callconv(win_cc) i32 {
        if (out == null) return HResult.S_FALSE;
        const s = res.StateObject.create(.depth_stencil, simd_hash.hashStateStruct(d3d.D3D11_DEPTH_STENCIL_DESC, desc), 0) orelse return HResult.E_OUTOFMEMORY;
        s.depth_stencil_desc = desc.*;
        out.?.* = s;
        return HResult.S_OK;
    }
    fn createRasterizerState(_: *anyopaque, desc: *const d3d.D3D11_RASTERIZER_DESC, out: ?*?*anyopaque) callconv(win_cc) i32 {
        if (out == null) return HResult.S_FALSE;
        const s = res.StateObject.create(.rasterizer, simd_hash.hashStateStruct(d3d.D3D11_RASTERIZER_DESC, desc), 0) orelse return HResult.E_OUTOFMEMORY;
        s.rasterizer_desc = desc.*;
        out.?.* = s;
        return HResult.S_OK;
    }
    fn createSamplerState(_: *anyopaque, desc: *const d3d.D3D11_SAMPLER_DESC, out: ?*?*anyopaque) callconv(win_cc) i32 {
        if (out == null) return HResult.S_FALSE;
        const s = res.StateObject.create(.sampler, simd_hash.hashStateStruct(d3d.D3D11_SAMPLER_DESC, desc), 0) orelse return HResult.E_OUTOFMEMORY;
        s.sampler_desc = desc.*;
        out.?.* = s;
        return HResult.S_OK;
    }
    fn createQuery(self_raw: *anyopaque, desc_raw: ?*const anyopaque, out: ?*?*anyopaque) callconv(win_cc) i32 {
        if (!game_fixes.activeFlags().enable_d3d11_queries) {
            if (out) |o| o.* = null;
            return HResult.E_NOTIMPL;
        }
        const desc_ptr = desc_raw orelse return HResult.E_INVALIDARG;
        const desc: *const res.D3D11_QUERY_DESC = @ptrCast(@alignCast(desc_ptr));
        if (out == null) return HResult.S_FALSE;
        const q = res.QueryObject.create(desc.*, self_raw) orelse return HResult.E_OUTOFMEMORY;
        out.?.* = q;
        return HResult.S_OK;
    }
    fn createQueryNotImpl(_: *anyopaque, _: ?*const anyopaque, out: ?*?*anyopaque) callconv(win_cc) i32 {
        if (out) |o| o.* = null;
        return HResult.E_NOTIMPL;
    }
    fn createDeferredContext(self_raw: *anyopaque, _: u32, out: ?*?*anyopaque) callconv(win_cc) i32 {
        if (out == null) return HResult.S_FALSE;
        const ctx = Context.create(fromOpaque(self_raw)) orelse return HResult.E_OUTOFMEMORY;
        out.?.* = ctx;
        return HResult.S_OK;
    }
    fn openShared(_: *anyopaque, _: ?*anyopaque, _: *const abi.Guid, out: ?*?*anyopaque) callconv(win_cc) i32 {
        if (out) |o| o.* = null;
        return HResult.E_NOTIMPL;
    }
    fn formatSupportMask(fmt: dxgi.DXGI_FORMAT) u32 {
        if (dxgi.toVkFormat(fmt) == .undefined) return 0;
        // Base D3D11_FORMAT_SUPPORT bits 0..24 (including BACK_BUFFER_CAST) plus SHADER_GATHER_COMPARISON (bit 26).
        // Add TYPED_UNORDERED_ACCESS_VIEW (bit 25 = 0x0200_0000) only for D3D11 UAV-capable formats.
        var mask: u32 = 0x05FF_FFFF;
        if (dxgi.supportsTypedUav(fmt)) {
            mask |= 0x0200_0000;
        }
        return mask;
    }
    fn formatSupport2Mask(fmt: dxgi.DXGI_FORMAT) u32 {
        if (dxgi.toVkFormat(fmt) == .undefined) return 0;
        // D3D11_FORMAT_SUPPORT2: UAV atomic + typed load/store bits (0..7) apply only to UAV-capable formats.
        return if (dxgi.supportsTypedUav(fmt)) 0x0000_07FF else 0x0000_0700;
    }
    fn checkFormatSupport(_: *anyopaque, fmt: dxgi.DXGI_FORMAT, out: *u32) callconv(win_cc) i32 {
        out.* = formatSupportMask(fmt);
        return HResult.S_OK;
    }
    fn checkMsaa(_: *anyopaque, _: dxgi.DXGI_FORMAT, sample_count: u32, out: *u32) callconv(win_cc) i32 {
        out.* = if (sample_count == 1 or sample_count == 2 or sample_count == 4) 1 else 0;
        return HResult.S_OK;
    }
    fn checkCounterInfo(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) void {}
    fn checkCounter(_: *anyopaque, _: ?*const anyopaque, _: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque, _: ?*u32, _: ?*anyopaque, _: ?*u32, _: ?*anyopaque, _: ?*u32) callconv(win_cc) i32 {
        return HResult.E_NOTIMPL;
    }
    fn checkFeatureSupport(_: *anyopaque, feature: u32, data_raw: ?*anyopaque, data_size: u32) callconv(win_cc) i32 {
        const ptr = data_raw orelse return HResult.E_INVALIDARG;
        if (data_size == 0) return HResult.E_INVALIDARG;
        const buf: [*]u8 = @ptrCast(ptr);

        switch (feature) {
            0 => { // D3D11_FEATURE_THREADING
                if (data_size < 8) return HResult.E_INVALIDARG;
                @memset(buf[0..data_size], 0);
                std.mem.writeInt(u32, buf[0..4], 1, .little); // DriverConcurrentCreates = TRUE
                std.mem.writeInt(u32, buf[4..8], 0, .little); // DriverCommandLists = FALSE
                return HResult.S_OK;
            },
            2 => { // D3D11_FEATURE_FORMAT_SUPPORT (InFormat at 0, OutFormatSupport at 4)
                if (data_size < 8) return HResult.E_INVALIDARG;
                const in_fmt_raw = std.mem.readInt(u32, buf[0..4], .little);
                const in_fmt: dxgi.DXGI_FORMAT = @enumFromInt(in_fmt_raw);
                const sup: u32 = formatSupportMask(in_fmt);
                std.mem.writeInt(u32, buf[4..8], sup, .little);
                return HResult.S_OK;
            },
            3 => { // D3D11_FEATURE_FORMAT_SUPPORT2 (InFormat at 0, OutFormatSupport2 at 4)
                if (data_size < 8) return HResult.E_INVALIDARG;
                const in_fmt_raw = std.mem.readInt(u32, buf[0..4], .little);
                const in_fmt: dxgi.DXGI_FORMAT = @enumFromInt(in_fmt_raw);
                const sup2: u32 = formatSupport2Mask(in_fmt);
                std.mem.writeInt(u32, buf[4..8], sup2, .little);
                return HResult.S_OK;
            },
            4 => { // D3D11_FEATURE_D3D10_X_HARDWARE_OPTIONS
                if (data_size < 4) return HResult.E_INVALIDARG;
                @memset(buf[0..data_size], 0);
                std.mem.writeInt(u32, buf[0..4], 1, .little); // ComputeShaders_Plus_RawAndStructuredBuffers_Via_Shader_4_x
                return HResult.S_OK;
            },
            5 => { // D3D11_FEATURE_D3D11_OPTIONS (14 BOOLs = 56 bytes)
                if (data_size < 56) return HResult.E_INVALIDARG;
                @memset(buf[0..data_size], 0);
                std.mem.writeInt(u32, buf[8..12], 1, .little); // DiscardAPIsSeenByDriver
                std.mem.writeInt(u32, buf[12..16], 1, .little); // FlagsForUpdateAndCopySeenByDriver
                std.mem.writeInt(u32, buf[16..20], 1, .little); // ClearView
                std.mem.writeInt(u32, buf[20..24], 1, .little); // CopyWithOverlap
                std.mem.writeInt(u32, buf[24..28], 1, .little); // ConstantBufferPartialUpdate
                std.mem.writeInt(u32, buf[28..32], 1, .little); // ConstantBufferOffsetting
                std.mem.writeInt(u32, buf[32..36], 1, .little); // MapNoOverwriteOnDynamicConstantBuffer
                std.mem.writeInt(u32, buf[36..40], 1, .little); // MapNoOverwriteOnDynamicBufferSRV
                return HResult.S_OK;
            },
            9 => { // D3D11_FEATURE_D3D9_SHADOW_SUPPORT
                if (data_size < 4) return HResult.E_INVALIDARG;
                @memset(buf[0..data_size], 0);
                std.mem.writeInt(u32, buf[0..4], 1, .little);
                return HResult.S_OK;
            },
            11 => { // D3D11_FEATURE_D3D9_SIMPLE_INSTANCING_SUPPORT
                if (data_size < 4) return HResult.E_INVALIDARG;
                @memset(buf[0..data_size], 0);
                std.mem.writeInt(u32, buf[0..4], 1, .little);
                return HResult.S_OK;
            },
            1, 6, 7, 8, 10, 12, 13, 14, 15, 16, 17, 18, 19 => {
                @memset(buf[0..data_size], 0);
                return HResult.S_OK;
            },
            else => {
                @memset(buf[0..data_size], 0);
                return HResult.E_INVALIDARG;
            },
        }
    }
    fn getPriv(_: *anyopaque, _: *const abi.Guid, _: *u32, _: ?*anyopaque) callconv(win_cc) i32 {
        return HResult.DXGI_ERROR_NOT_FOUND;
    }
    fn setPriv(_: *anyopaque, _: *const abi.Guid, _: u32, _: ?*const anyopaque) callconv(win_cc) i32 {
        return HResult.S_OK;
    }
    fn setPrivIface(_: *anyopaque, _: *const abi.Guid, _: ?*const anyopaque) callconv(win_cc) i32 {
        return HResult.S_OK;
    }
    fn getFeatureLevel(self_raw: *anyopaque) callconv(win_cc) u32 {
        return fromOpaque(self_raw).feature_level;
    }
    fn getCreationFlags(self_raw: *anyopaque) callconv(win_cc) u32 {
        return fromOpaque(self_raw).creation_flags;
    }
    fn getDeviceRemovedReason(_: *anyopaque) callconv(win_cc) i32 {
        return HResult.S_OK;
    }
    fn getImmediateContext(self_raw: *anyopaque, out: *?*anyopaque) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        if (self.immediate_ctx) |c| {
            _ = c.refs.addRef();
            out.* = c;
        } else {
            out.* = null;
        }
    }
    fn setExceptionMode(self_raw: *anyopaque, mode: u32) callconv(win_cc) i32 {
        fromOpaque(self_raw).exception_mode = mode;
        return HResult.S_OK;
    }
    fn getExceptionMode(self_raw: *anyopaque) callconv(win_cc) u32 {
        return fromOpaque(self_raw).exception_mode;
    }
    // ID3D11Device1 (43..49)
    fn getImmediateContext1(self_raw: *anyopaque, out: *?*anyopaque) callconv(win_cc) void {
        getImmediateContext(self_raw, out);
    }
    fn createDeferredContext1(self_raw: *anyopaque, flags: u32, out: ?*?*anyopaque) callconv(win_cc) i32 {
        return createDeferredContext(self_raw, flags, out);
    }
    fn createBlendState1(self_raw: *anyopaque, desc1: *const d3d.D3D11_BLEND_DESC1, out: ?*?*anyopaque) callconv(win_cc) i32 {
        var desc = d3d.D3D11_BLEND_DESC{
            .AlphaToCoverageEnable = desc1.AlphaToCoverageEnable,
            .IndependentBlendEnable = desc1.IndependentBlendEnable,
        };
        for (0..8) |i| {
            const rt = desc1.RenderTarget[i];
            desc.RenderTarget[i] = .{
                .BlendEnable = rt.BlendEnable,
                .SrcBlend = rt.SrcBlend,
                .DestBlend = rt.DestBlend,
                .BlendOp = rt.BlendOp,
                .SrcBlendAlpha = rt.SrcBlendAlpha,
                .DestBlendAlpha = rt.DestBlendAlpha,
                .BlendOpAlpha = rt.BlendOpAlpha,
                .RenderTargetWriteMask = rt.RenderTargetWriteMask,
            };
        }
        return createBlendState(self_raw, &desc, out);
    }
    fn createRasterizerState1(self_raw: *anyopaque, desc1: *const d3d.D3D11_RASTERIZER_DESC1, out: ?*?*anyopaque) callconv(win_cc) i32 {
        const desc = d3d.D3D11_RASTERIZER_DESC{
            .FillMode = desc1.FillMode,
            .CullMode = desc1.CullMode,
            .FrontCounterClockwise = desc1.FrontCounterClockwise,
            .DepthBias = desc1.DepthBias,
            .DepthBiasClamp = desc1.DepthBiasClamp,
            .SlopeScaledDepthBias = desc1.SlopeScaledDepthBias,
            .DepthClipEnable = desc1.DepthClipEnable,
            .ScissorEnable = desc1.ScissorEnable,
            .MultisampleEnable = desc1.MultisampleEnable,
            .AntialiasedLineEnable = desc1.AntialiasedLineEnable,
        };
        return createRasterizerState(self_raw, &desc, out);
    }
    fn createDeviceContextState(
        _: *anyopaque,
        _: u32,
        _: ?[*]const u32,
        _: u32,
        _: u32,
        _: *const abi.Guid,
        _: ?*u32,
        out: ?*?*anyopaque,
    ) callconv(win_cc) i32 {
        if (out) |o| o.* = null;
        return HResult.E_NOTIMPL;
    }
    fn openSharedResource1(_: *anyopaque, _: ?*anyopaque, _: *const abi.Guid, out: ?*?*anyopaque) callconv(win_cc) i32 {
        if (out) |o| o.* = null;
        return HResult.E_NOTIMPL;
    }
    fn openSharedResourceByName(_: *anyopaque, _: ?*const u16, _: u32, _: *const abi.Guid, out: ?*?*anyopaque) callconv(win_cc) i32 {
        if (out) |o| o.* = null;
        return HResult.E_NOTIMPL;
    }
};

const device_vtbl = ID3D11Device1Vtbl{
    .QueryInterface = Device.qi,
    .AddRef = Device.addRef,
    .Release = Device.release,
    .CreateBuffer = Device.createBuffer,
    .CreateTexture1D = Device.createTexture1D,
    .CreateTexture2D = Device.createTexture2D,
    .CreateTexture3D = Device.createTexture3D,
    .CreateShaderResourceView = Device.createSrv,
    .CreateUnorderedAccessView = Device.createUav,
    .CreateRenderTargetView = Device.createRtv,
    .CreateDepthStencilView = Device.createDsv,
    .CreateInputLayout = Device.createInputLayout,
    .CreateVertexShader = Device.createVertexShader,
    .CreateGeometryShader = Device.createGeometryShader,
    .CreateGeometryShaderWithStreamOutput = Device.createGsSo,
    .CreatePixelShader = Device.createPixelShader,
    .CreateHullShader = Device.createHullShader,
    .CreateDomainShader = Device.createDomainShader,
    .CreateComputeShader = Device.createComputeShader,
    .CreateClassLinkage = Device.createClassLinkage,
    .CreateBlendState = Device.createBlendState,
    .CreateDepthStencilState = Device.createDepthStencilState,
    .CreateRasterizerState = Device.createRasterizerState,
    .CreateSamplerState = Device.createSamplerState,
    .CreateQuery = Device.createQuery,
    .CreatePredicate = Device.createQuery,
    .CreateCounter = Device.createQueryNotImpl,
    .CreateDeferredContext = Device.createDeferredContext,
    .OpenSharedResource = Device.openShared,
    .CheckFormatSupport = Device.checkFormatSupport,
    .CheckMultisampleQualityLevels = Device.checkMsaa,
    .CheckCounterInfo = Device.checkCounterInfo,
    .CheckCounter = Device.checkCounter,
    .CheckFeatureSupport = Device.checkFeatureSupport,
    .GetPrivateData = Device.getPriv,
    .SetPrivateData = Device.setPriv,
    .SetPrivateDataInterface = Device.setPrivIface,
    .GetFeatureLevel = Device.getFeatureLevel,
    .GetCreationFlags = Device.getCreationFlags,
    .GetDeviceRemovedReason = Device.getDeviceRemovedReason,
    .GetImmediateContext = Device.getImmediateContext,
    .SetExceptionMode = Device.setExceptionMode,
    .GetExceptionMode = Device.getExceptionMode,
    .GetImmediateContext1 = Device.getImmediateContext1,
    .CreateDeferredContext1 = Device.createDeferredContext1,
    .CreateBlendState1 = Device.createBlendState1,
    .CreateRasterizerState1 = Device.createRasterizerState1,
    .CreateDeviceContextState = Device.createDeviceContextState,
    .OpenSharedResource1 = Device.openSharedResource1,
    .OpenSharedResourceByName = Device.openSharedResourceByName,
};

pub fn createDeviceWithAdapter(
    adapter_raw: ?*anyopaque,
    flags: u32,
    feature_levels: ?[*]const u32,
    feature_level_count: u32,
    pp_device: ?*?*anyopaque,
    p_feature_level: ?*u32,
    pp_context: ?*?*anyopaque,
) i32 {
    const selected_fl: u32 = if (feature_levels != null and feature_level_count > 0) feature_levels.?[0] else 0xB000;
    const dev = Device.createWithAdapter(adapter_raw, selected_fl, flags) orelse return HResult.E_OUTOFMEMORY;

    if (p_feature_level) |fl| fl.* = selected_fl;
    if (pp_context) |ctx_out| {
        dev.lpVtbl.GetImmediateContext(dev, ctx_out);
    }
    if (pp_device) |dev_out| {
        dev_out.* = dev;
    } else {
        _ = dev.lpVtbl.Release(dev);
    }
    return HResult.S_OK;
}

pub fn createDeviceCommon(
    flags: u32,
    feature_levels: ?[*]const u32,
    feature_level_count: u32,
    pp_device: ?*?*anyopaque,
    p_feature_level: ?*u32,
    pp_context: ?*?*anyopaque,
) i32 {
    return createDeviceWithAdapter(null, flags, feature_levels, feature_level_count, pp_device, p_feature_level, pp_context);
}

pub fn createDeviceOn12Common(
    _: ?*anyopaque,
    _: u32,
    _: ?[*]const u32,
    _: u32,
    _: ?[*]const ?*anyopaque,
    _: u32,
    _: u32,
    pp_device: ?*?*anyopaque,
    pp_immediate_context: ?*?*anyopaque,
    p_chosen_feature_level: ?*u32,
) i32 {
    if (pp_device) |p| p.* = null;
    if (pp_immediate_context) |p| p.* = null;
    if (p_chosen_feature_level) |p| p.* = 0;
    return HResult.E_NOINTERFACE;
}

var g_present_trace_n: u64 = 0;
var g_prev_present_draws: u64 = 0;

fn onSwapChainBeforePresent(dev_raw: ?*anyopaque, backbuf_raw: ?*anyopaque) void {
    const dp = dev_raw orelse return;
    const dev: *Device = @ptrCast(@alignCast(dp));
    const gp = dev.gpu_dev orelse return;
    const gpu: *executor.GpuDevice = @ptrCast(@alignCast(gp));
    g_present_trace_n += 1;
    const dc: u64 = if (dev.immediate_ctx) |c| c.draw_calls else 0;
    const gdc: u64 = if (dev.immediate_ctx) |c| c.gpu_draws_executed else 0;
    const cc: u64 = if (dev.immediate_ctx) |c| c.clear_calls else 0;
    if (backbuf_raw) |bb_p| {
        const bb: *res.Texture2D = @ptrCast(@alignCast(bb_p));
        if (bb.cpu_stale) {
            gpu.readbackTextureToCpu(bb);
            if (trace.enabled() and (g_present_trace_n <= 5 or g_present_trace_n == 200 or g_present_trace_n == 240 or (g_present_trace_n % 60) == 0)) {
                const s = bb.slice();
                const w = bb.desc.Width;
                const h = bb.desc.Height;
                const p0: [4]u8 = if (s.len >= 4) s[0..4].* else .{ 0, 0, 0, 0 };
                const mid = (@as(usize, h / 2) * bb.row_pitch) + @as(usize, w / 2) * 4;
                const pm: [4]u8 = if (mid + 4 <= s.len) s[mid..][0..4].* else .{ 0, 0, 0, 0 };
                var max_r: u8 = 0;
                var max_g: u8 = 0;
                var max_b: u8 = 0;
                var lit_px: u32 = 0;
                var off: usize = 0;
                while (off + 4 <= s.len) : (off += 16) {
                    const r = s[off];
                    const g = s[off + 1];
                    const b = s[off + 2];
                    if (r > max_r) max_r = r;
                    if (g > max_g) max_g = g;
                    if (b > max_b) max_b = b;
                    if (r > 16 or g > 16 or b > 16) lit_px += 1;
                }
                trace.log("bitters-present #{d}: fmt={d} draws={d} gpu={d} tl=({d},{d},{d},{d}) mid=({d},{d},{d},{d}) max=({d},{d},{d}) lit={d}\n", .{
                    g_present_trace_n, @intFromEnum(bb.desc.Format), dc, gdc, p0[0], p0[1], p0[2], p0[3], pm[0], pm[1], pm[2], pm[3], max_r, max_g, max_b, lit_px,
                });
            }
            return;
        }
        if (g_present_trace_n <= 5 or (g_present_trace_n % 60) == 0) {
            const s = bb.slice();
            const mid = (s.len / 8) * 4;
            const px: [4]u8 = if (mid + 4 <= s.len) s[mid..][0..4].* else .{ 0, 0, 0, 0 };
            trace.log("bitters-present #{d}: NO_STALE draws={d} gpu_draws={d} clears={d} mid_px=({d},{d},{d},{d})\n", .{
                g_present_trace_n, dc, gdc, cc, px[0], px[1], px[2], px[3],
            });
        }
    }
    if (gpu.frame_active) gpu.flushFrame();
}

pub fn createDeviceAndSwapChainWithAdapter(
    adapter_raw: ?*anyopaque,
    flags: u32,
    feature_levels: ?[*]const u32,
    feature_level_count: u32,
    swapchain_desc: ?*const dxgi.DXGI_SWAP_CHAIN_DESC,
    pp_swapchain: ?*?*anyopaque,
    pp_device: ?*?*anyopaque,
    p_feature_level: ?*u32,
    pp_context: ?*?*anyopaque,
) i32 {
    var dev_raw: ?*anyopaque = null;
    const hr = createDeviceWithAdapter(adapter_raw, flags, feature_levels, feature_level_count, &dev_raw, p_feature_level, pp_context);
    if (HResult.failed(hr)) return hr;

    if (pp_swapchain) |sc_out| {
        if (swapchain_desc) |scd| {
            var fac_raw: ?*anyopaque = null;
            const fhr = dxgi_factory.createFactoryCommon(&abi.IID.IDXGIFactory1, &fac_raw);
            if (HResult.succeeded(fhr) and fac_raw != null) {
                const fac: *dxgi_factory.Factory = @ptrCast(@alignCast(fac_raw.?));
                var desc_copy = scd.*;
                var sc_raw: ?*anyopaque = null;
                const schr = fac.lpVtbl.CreateSwapChain(fac, dev_raw, &desc_copy, &sc_raw);
                if (HResult.succeeded(schr) and sc_raw != null) {
                    const sc: *dxgi_swapchain.SwapChain = @ptrCast(@alignCast(sc_raw.?));
                    if (sc.backbuffer_unk == null) {
                        const bb_desc = d3d.D3D11_TEXTURE2D_DESC{
                            .Width = sc.desc1.Width,
                            .Height = sc.desc1.Height,
                            .MipLevels = 1,
                            .ArraySize = 1,
                            .Format = sc.desc1.Format,
                            .SampleDesc = sc.desc1.SampleDesc,
                            .Usage = .DEFAULT,
                            .BindFlags = d3d.D3D11_BIND_FLAG.RENDER_TARGET,
                        };
                        if (res.Texture2D.create(bb_desc, null)) |bb| {
                            sc.attachBackbuffer(
                                @ptrCast(bb),
                                bb.slice().ptr,
                                bb.slice().len,
                                bb.row_pitch,
                                bb.desc.Format == .R8G8B8A8_UNORM or bb.desc.Format == .R8G8B8A8_UNORM_SRGB,
                            );
                            sc.setPresentFlushHook(onSwapChainBeforePresent, dev_raw);
                            _ = res.Texture2D.release(bb);
                        }
                    }
                    sc_out.* = sc_raw;
                } else {
                    sc_out.* = null;
                }
                _ = fac.lpVtbl.Release(fac);
            } else {
                sc_out.* = null;
            }
        } else {
            sc_out.* = null;
        }
    }

    if (pp_device) |dev_out| {
        dev_out.* = dev_raw;
    } else if (dev_raw) |d| {
        _ = Device.release(d);
    }
    return HResult.S_OK;
}

pub fn createDeviceAndSwapChainCommon(
    flags: u32,
    feature_levels: ?[*]const u32,
    feature_level_count: u32,
    swapchain_desc: ?*const dxgi.DXGI_SWAP_CHAIN_DESC,
    pp_swapchain: ?*?*anyopaque,
    pp_device: ?*?*anyopaque,
    p_feature_level: ?*u32,
    pp_context: ?*?*anyopaque,
) i32 {
    return createDeviceAndSwapChainWithAdapter(
        null,
        flags,
        feature_levels,
        feature_level_count,
        swapchain_desc,
        pp_swapchain,
        pp_device,
        p_feature_level,
        pp_context,
    );
}

test "D3D11 Device + Context resource creation, Map/Unmap, ClearRTV, DrawIndexed, Dispatch" {
    var dev_raw: ?*anyopaque = null;
    var ctx_raw: ?*anyopaque = null;
    var fl: u32 = 0;
    try std.testing.expectEqual(HResult.S_OK, createDeviceCommon(0, null, 0, &dev_raw, &fl, &ctx_raw));
    try std.testing.expectEqual(@as(u32, 0xB000), fl);

    const dev: *Device = @ptrCast(@alignCast(dev_raw.?));
    const ctx: *Context = @ptrCast(@alignCast(ctx_raw.?));
    defer _ = dev.lpVtbl.Release(dev);
    defer _ = ctx.lpVtbl.Release(ctx);

    // Create Buffer with initial vertex data and verify Map readback.
    const verts = [_]f32{ -0.5, -0.5, 0.0, 0.5, -0.5, 0.0, 0.0, 0.5, 0.0 };
    const bdesc = d3d.D3D11_BUFFER_DESC{
        .ByteWidth = @sizeOf(@TypeOf(verts)),
        .Usage = .DYNAMIC,
        .BindFlags = d3d.D3D11_BIND_FLAG.VERTEX_BUFFER,
        .CPUAccessFlags = d3d.D3D11_CPU_ACCESS_FLAG.WRITE,
    };
    const binit = d3d.D3D11_SUBRESOURCE_DATA{ .pSysMem = &verts };
    var vb_raw: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, dev.lpVtbl.CreateBuffer(dev, &bdesc, &binit, &vb_raw));
    const vb: *res.Buffer = @ptrCast(@alignCast(vb_raw.?));
    defer _ = vb.lpVtbl.Release(vb);

    var mapped = d3d.D3D11_MAPPED_SUBRESOURCE{};
    try std.testing.expectEqual(HResult.S_OK, ctx.lpVtbl.Map(ctx, vb, 0, .READ, 0, &mapped));
    const read_verts: [*]const f32 = @ptrCast(@alignCast(mapped.pData.?));
    try std.testing.expectApproxEqAbs(@as(f32, -0.5), read_verts[0], 1e-6);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), read_verts[7], 1e-6);
    ctx.lpVtbl.Unmap(ctx, vb, 0);

    // Create 4x4 RGBA8 Texture2D + RTV, clear to cornflower blue, verify pixel bytes!
    const tdesc = d3d.D3D11_TEXTURE2D_DESC{
        .Width = 4,
        .Height = 4,
        .Format = .R8G8B8A8_UNORM,
        .BindFlags = d3d.D3D11_BIND_FLAG.RENDER_TARGET,
    };
    var tex_raw: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, dev.lpVtbl.CreateTexture2D(dev, &tdesc, null, &tex_raw));
    const tex: *res.Texture2D = @ptrCast(@alignCast(tex_raw.?));
    defer _ = tex.lpVtbl.Release(tex);

    var rtv_raw: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, dev.lpVtbl.CreateRenderTargetView(dev, tex, null, &rtv_raw));
    const rtv: *res.View = @ptrCast(@alignCast(rtv_raw.?));
    defer _ = rtv.lpVtbl.Release(rtv);

    const clear_col = [4]f32{ 0.0, 0.5, 1.0, 1.0 };
    ctx.lpVtbl.ClearRenderTargetView(ctx, rtv, &clear_col);
    try std.testing.expectEqual(@as(u8, 0), tex.slice()[0]);
    try std.testing.expectEqual(@as(u8, 127), tex.slice()[1]);
    try std.testing.expectEqual(@as(u8, 255), tex.slice()[2]);
    try std.testing.expectEqual(@as(u8, 255), tex.slice()[3]);

    // DrawIndexed + Dispatch tracking.
    ctx.lpVtbl.DrawIndexed(ctx, 36, 0, 0);
    ctx.lpVtbl.Dispatch(ctx, 8, 8, 1);
    try std.testing.expectEqual(@as(u64, 1), ctx.draw_calls);
    try std.testing.expectEqual(@as(u64, 1), ctx.dispatch_calls);
    try std.testing.expectEqual(@as(u64, 1), ctx.clear_calls);
}

test "IDXGIDevice QI -> GetAdapter -> GetParent(IDXGIFactory2/4/6) -> CreateSwapChainForHwnd -> GetBuffer" {
    var dev_raw: ?*anyopaque = null;
    var ctx_raw: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, createDeviceCommon(0, null, 0, &dev_raw, null, &ctx_raw));
    const dev: *Device = @ptrCast(@alignCast(dev_raw.?));
    const ctx: *Context = @ptrCast(@alignCast(ctx_raw.?));
    defer _ = dev.lpVtbl.Release(dev);
    defer _ = ctx.lpVtbl.Release(ctx);

    // QI for IDXGIDevice, IDXGIDevice1, IDXGIDevice2, IDXGIDevice3.
    const dxgi_iids = [_]abi.Guid{
        abi.IID.IDXGIDevice,
        abi.IID.IDXGIDevice1,
        abi.IID.IDXGIDevice2,
        abi.IID.IDXGIDevice3,
    };
    var dxgi_dev_raw: ?*anyopaque = null;
    for (dxgi_iids) |iid| {
        var tmp: ?*anyopaque = null;
        try std.testing.expectEqual(HResult.S_OK, dev.lpVtbl.QueryInterface(dev, &iid, &tmp));
        try std.testing.expect(tmp != null);
        if (dxgi_dev_raw == null) {
            dxgi_dev_raw = tmp;
        } else {
            const sub: *DxgiDeviceSub = @ptrCast(@alignCast(tmp.?));
            _ = sub.lpVtbl.Release(sub);
        }
    }
    const dxgi_dev: *DxgiDeviceSub = @ptrCast(@alignCast(dxgi_dev_raw.?));
    defer _ = dxgi_dev.lpVtbl.Release(dxgi_dev);

    // Round-trip QI from IDXGIDevice back to IUnknown, ID3D11Device, and ID3D11Device1 (COM identity).
    var unk_from_dev: ?*anyopaque = null;
    var unk_from_dxgi: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, dev.lpVtbl.QueryInterface(dev, &abi.IID.IUnknown, &unk_from_dev));
    try std.testing.expectEqual(HResult.S_OK, dxgi_dev.lpVtbl.QueryInterface(dxgi_dev, &abi.IID.IUnknown, &unk_from_dxgi));
    try std.testing.expectEqual(unk_from_dev, unk_from_dxgi);
    _ = dev.lpVtbl.Release(unk_from_dev.?);
    _ = dev.lpVtbl.Release(unk_from_dxgi.?);

    var d11_back: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, dxgi_dev.lpVtbl.QueryInterface(dxgi_dev, &abi.IID.ID3D11Device1, &d11_back));
    try std.testing.expectEqual(@as(?*anyopaque, dev), d11_back);
    _ = dev.lpVtbl.Release(d11_back.?);

    // Latency & GPU thread priority getters/setters.
    var latency: u32 = 0;
    try std.testing.expectEqual(HResult.S_OK, dxgi_dev.lpVtbl.GetMaximumFrameLatency(dxgi_dev, &latency));
    try std.testing.expectEqual(@as(u32, 3), latency);
    try std.testing.expectEqual(HResult.S_OK, dxgi_dev.lpVtbl.SetMaximumFrameLatency(dxgi_dev, 2));
    try std.testing.expectEqual(HResult.S_OK, dxgi_dev.lpVtbl.GetMaximumFrameLatency(dxgi_dev, &latency));
    try std.testing.expectEqual(@as(u32, 2), latency);
    try std.testing.expectEqual(HResult.DXGI_ERROR_INVALID_CALL, dxgi_dev.lpVtbl.SetMaximumFrameLatency(dxgi_dev, 17));

    var prio: i32 = 99;
    try std.testing.expectEqual(HResult.S_OK, dxgi_dev.lpVtbl.GetGPUThreadPriority(dxgi_dev, &prio));
    try std.testing.expectEqual(@as(i32, 0), prio);
    try std.testing.expectEqual(HResult.S_OK, dxgi_dev.lpVtbl.SetGPUThreadPriority(dxgi_dev, 5));
    try std.testing.expectEqual(HResult.S_OK, dxgi_dev.lpVtbl.GetGPUThreadPriority(dxgi_dev, &prio));
    try std.testing.expectEqual(@as(i32, 5), prio);
    try std.testing.expectEqual(HResult.E_INVALIDARG, dxgi_dev.lpVtbl.SetGPUThreadPriority(dxgi_dev, 8));
    dxgi_dev.lpVtbl.Trim(dxgi_dev);

    // GetAdapter + GetParent on IDXGIDevice.
    var ad_raw: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, dxgi_dev.lpVtbl.GetAdapter(dxgi_dev, &ad_raw));
    const ad: *dxgi_adapter.Adapter = @ptrCast(@alignCast(ad_raw.?));
    defer _ = ad.lpVtbl.Release(ad);

    var ad1_raw: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, dxgi_dev.lpVtbl.GetParent(dxgi_dev, &abi.IID.IDXGIAdapter1, &ad1_raw));
    const ad1: *dxgi_adapter.Adapter = @ptrCast(@alignCast(ad1_raw.?));
    defer _ = ad1.lpVtbl.Release(ad1);

    // Adapter::GetParent for IDXGIFactory, IDXGIFactory1, IDXGIFactory2, IDXGIFactory4, IDXGIFactory6.
    const fac_iids = [_]abi.Guid{
        abi.IID.IDXGIFactory,
        abi.IID.IDXGIFactory1,
        abi.IID.IDXGIFactory2,
        abi.IID.IDXGIFactory4,
        abi.IID.IDXGIFactory6,
    };
    var fac2_raw: ?*anyopaque = null;
    for (fac_iids) |fiid| {
        var ftmp: ?*anyopaque = null;
        try std.testing.expectEqual(HResult.S_OK, ad.lpVtbl.GetParent(ad, &fiid, &ftmp));
        try std.testing.expect(ftmp != null);
        if (fiid.eql(abi.IID.IDXGIFactory2)) {
            fac2_raw = ftmp;
        } else {
            const f: *dxgi_factory.Factory = @ptrCast(@alignCast(ftmp.?));
            _ = f.lpVtbl.Release(f);
        }
    }
    const fac: *dxgi_factory.Factory = @ptrCast(@alignCast(fac2_raw.?));
    defer _ = fac.lpVtbl.Release(fac);

    // CreateSwapChainForHwnd with D3D11 device -> GetBuffer(0, ID3D11Texture2D) + flush hook.
    const sc_desc1 = dxgi.DXGI_SWAP_CHAIN_DESC1{
        .Width = 640,
        .Height = 360,
        .Format = .R8G8B8A8_UNORM,
        .SampleDesc = .{ .Count = 1, .Quality = 0 },
        .BufferUsage = 0x20,
        .BufferCount = 2,
        .SwapEffect = .FLIP_DISCARD,
    };
    var sc_raw: ?*anyopaque = null;
    try std.testing.expectEqual(
        HResult.S_OK,
        fac.lpVtbl.CreateSwapChainForHwnd(fac, dev, null, &sc_desc1, null, null, &sc_raw),
    );
    const sc: *dxgi_swapchain.SwapChain = @ptrCast(@alignCast(sc_raw.?));
    defer _ = sc.lpVtbl.Release(sc);

    try std.testing.expect(sc.present_flush_cb != null);

    var bb_raw: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, sc.lpVtbl.GetBuffer(sc, 0, &abi.IID.ID3D11Texture2D, &bb_raw));
    const bb: *res.Texture2D = @ptrCast(@alignCast(bb_raw.?));
    defer _ = bb.lpVtbl.Release(bb);

    var bb_desc = d3d.D3D11_TEXTURE2D_DESC{};
    bb.lpVtbl.GetDesc(bb, &bb_desc);
    try std.testing.expectEqual(@as(u32, 640), bb_desc.Width);
    try std.testing.expectEqual(@as(u32, 360), bb_desc.Height);
    try std.testing.expectEqual(dxgi.DXGI_FORMAT.R8G8B8A8_UNORM, bb_desc.Format);

    // Create RTV on swapchain backbuffer, clear it, and present.
    var rtv_raw: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, dev.lpVtbl.CreateRenderTargetView(dev, bb, null, &rtv_raw));
    const rtv: *res.View = @ptrCast(@alignCast(rtv_raw.?));
    defer _ = rtv.lpVtbl.Release(rtv);

    const col = [4]f32{ 1.0, 0.0, 0.5, 1.0 };
    ctx.lpVtbl.ClearRenderTargetView(ctx, rtv, &col);
    try std.testing.expectEqual(@as(u8, 255), bb.slice()[0]);
    try std.testing.expectEqual(HResult.S_OK, sc.lpVtbl.Present(sc, 1, 0));

    // ResizeBuffers updates the attached D3D11 backbuffer texture too.
    try std.testing.expectEqual(HResult.S_OK, sc.lpVtbl.ResizeBuffers(sc, 2, 1280, 720, .B8G8R8A8_UNORM, 0));
    var bb2_raw: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, sc.lpVtbl.GetBuffer(sc, 0, &abi.IID.ID3D11Texture2D, &bb2_raw));
    const bb2: *res.Texture2D = @ptrCast(@alignCast(bb2_raw.?));
    defer _ = bb2.lpVtbl.Release(bb2);
    var bb2_desc = d3d.D3D11_TEXTURE2D_DESC{};
    bb2.lpVtbl.GetDesc(bb2, &bb2_desc);
    try std.testing.expectEqual(@as(u32, 1280), bb2_desc.Width);
    try std.testing.expectEqual(@as(u32, 720), bb2_desc.Height);
    try std.testing.expectEqual(dxgi.DXGI_FORMAT.B8G8R8A8_UNORM, bb2_desc.Format);

    // Legacy CreateSwapChain with IDXGIDevice* as pDevice also attaches backbuffer cleanly.
    var legacy_desc = dxgi.DXGI_SWAP_CHAIN_DESC{
        .BufferDesc = .{ .Width = 320, .Height = 240, .Format = .B8G8R8A8_UNORM },
        .BufferCount = 2,
        .Windowed = 1,
    };
    var sc2_raw: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, fac.lpVtbl.CreateSwapChain(fac, dxgi_dev, &legacy_desc, &sc2_raw));
    const sc2: *dxgi_swapchain.SwapChain = @ptrCast(@alignCast(sc2_raw.?));
    defer _ = sc2.lpVtbl.Release(sc2);
    var sc2_bb_raw: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, sc2.lpVtbl.GetBuffer(sc2, 0, &abi.IID.ID3D11Texture2D, &sc2_bb_raw));
    const sc2_bb: *res.Texture2D = @ptrCast(@alignCast(sc2_bb_raw.?));
    defer _ = sc2_bb.lpVtbl.Release(sc2_bb);
    try std.testing.expectEqual(@as(u32, 320), sc2_bb.desc.Width);
}

test "ID3D11Device1 / ID3D11DeviceContext1 QI and D3D11On12CreateDevice" {
    var dev_raw: ?*anyopaque = null;
    var ctx_raw: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, createDeviceCommon(0, null, 0, &dev_raw, null, &ctx_raw));
    const dev: *Device = @ptrCast(@alignCast(dev_raw.?));
    const ctx: *Context = @ptrCast(@alignCast(ctx_raw.?));
    defer _ = dev.lpVtbl.Release(dev);
    defer _ = ctx.lpVtbl.Release(ctx);

    var dev1_raw: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, dev.lpVtbl.QueryInterface(dev, &abi.IID.ID3D11Device1, &dev1_raw));
    const dev1: *Device = @ptrCast(@alignCast(dev1_raw.?));
    defer _ = dev1.lpVtbl.Release(dev1);

    var ctx1_raw: ?*anyopaque = null;
    dev1.lpVtbl.GetImmediateContext1(dev1, &ctx1_raw);
    try std.testing.expect(ctx1_raw != null);
    const ctx1: *Context = @ptrCast(@alignCast(ctx1_raw.?));
    defer _ = ctx1.lpVtbl.Release(ctx1);

    var ctx1_qi: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, ctx.lpVtbl.QueryInterface(ctx, &abi.IID.ID3D11DeviceContext1, &ctx1_qi));
    try std.testing.expectEqual(@as(?*anyopaque, ctx), ctx1_qi);
    _ = ctx.lpVtbl.Release(ctx1_qi.?);

    const bdesc1 = d3d.D3D11_BLEND_DESC1{};
    var bs1_raw: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, dev1.lpVtbl.CreateBlendState1(dev1, &bdesc1, &bs1_raw));
    const bs1: *res.StateObject = @ptrCast(@alignCast(bs1_raw.?));
    defer _ = bs1.lpVtbl.Release(bs1);

    const rdesc1 = d3d.D3D11_RASTERIZER_DESC1{};
    var rs1_raw: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, dev1.lpVtbl.CreateRasterizerState1(dev1, &rdesc1, &rs1_raw));
    const rs1: *res.StateObject = @ptrCast(@alignCast(rs1_raw.?));
    defer _ = rs1.lpVtbl.Release(rs1);

    // D3D11On12CreateDevice cleanly returns E_NOINTERFACE (-2147467262) and nulls out-pointers.
    var out_d: ?*anyopaque = dev_raw;
    var out_c: ?*anyopaque = ctx_raw;
    var out_fl: u32 = 0xB000;
    const hr12 = createDeviceOn12Common(null, 0, null, 0, null, 0, 0, &out_d, &out_c, &out_fl);
    try std.testing.expectEqual(@as(i32, -2147467262), hr12);
    try std.testing.expectEqual(HResult.E_NOINTERFACE, hr12);
    try std.testing.expectEqual(@as(?*anyopaque, null), out_d);
    try std.testing.expectEqual(@as(?*anyopaque, null), out_c);
    try std.testing.expectEqual(@as(u32, 0), out_fl);
}
