// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Core Direct3D 11 ID3D11Device and ID3D11DeviceContext COM implementations
// matching exact Windows COM vtable slot ordering.

const std = @import("std");
const abi = @import("../com/abi.zig");
const simd_hash = @import("../simd/hash.zig");
const dxgi = @import("../dxgi/types.zig");
const dxgi_factory = @import("../dxgi/factory.zig");
const dxgi_swapchain = @import("../dxgi/swapchain.zig");
const d3d = @import("types.zig");
const res = @import("resources.zig");
const executor = @import("executor.zig");

const win_cc = abi.win_cc;
const HResult = abi.HResult;

/// Exact Windows ID3D11Device COM vtable (43 slots: 0..42).
pub const ID3D11DeviceVtbl = extern struct {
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
};

comptime {
    abi.assertVtableCount(ID3D11DeviceVtbl, 43);
    abi.assertVtableSlot(ID3D11DeviceVtbl, "CreateBuffer", 3);
    abi.assertVtableSlot(ID3D11DeviceVtbl, "CreateTexture2D", 5);
    abi.assertVtableSlot(ID3D11DeviceVtbl, "CreateRenderTargetView", 9);
    abi.assertVtableSlot(ID3D11DeviceVtbl, "CreateVertexShader", 12);
    abi.assertVtableSlot(ID3D11DeviceVtbl, "CreatePixelShader", 15);
    abi.assertVtableSlot(ID3D11DeviceVtbl, "CreateComputeShader", 18);
    abi.assertVtableSlot(ID3D11DeviceVtbl, "CreateBlendState", 20);
    abi.assertVtableSlot(ID3D11DeviceVtbl, "CreateSamplerState", 23);
    abi.assertVtableSlot(ID3D11DeviceVtbl, "GetFeatureLevel", 37);
    abi.assertVtableSlot(ID3D11DeviceVtbl, "GetImmediateContext", 40);
    abi.assertVtableSlot(ID3D11DeviceVtbl, "GetExceptionMode", 42);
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
    bound_ps: ?*res.Shader = null,
    bound_cs: ?*res.Shader = null,
    bound_il: ?*res.StateObject = null,
    bound_blend: ?*res.StateObject = null,
    bound_ds: ?*res.StateObject = null,
    bound_rs: ?*res.StateObject = null,
    bound_vbs: [executor.MAX_BOUND_VBS]?*res.Buffer = @splat(null),
    vb_strides: [executor.MAX_BOUND_VBS]u32 = @splat(0),
    vb_offsets: [executor.MAX_BOUND_VBS]u32 = @splat(0),
    bound_ib: ?*res.Buffer = null,
    ib_format: dxgi.DXGI_FORMAT = .R16_UINT,
    ib_offset: u32 = 0,
    bound_vs_cbs: [executor.MAX_BOUND_CBS]?*res.Buffer = @splat(null),
    bound_ps_cbs: [executor.MAX_BOUND_CBS]?*res.Buffer = @splat(null),
    bound_ps_srvs: [executor.MAX_BOUND_SRVS]?*res.View = @splat(null),
    bound_ps_samplers: [executor.MAX_BOUND_SRVS]?*res.StateObject = @splat(null),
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
        if (riid.eql(abi.IID.IUnknown) or riid.eql(abi.IID.ID3D11DeviceContext)) {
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

    fn vsSetConstantBuffers(self_raw: *anyopaque, start_slot: u32, num_buffers: u32, buffers: ?[*]const ?*anyopaque) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        for (0..num_buffers) |i| {
            const slot = start_slot + i;
            if (slot >= executor.MAX_BOUND_CBS) break;
            self.bound_vs_cbs[slot] = if (buffers) |arr| (if (arr[i]) |p| @ptrCast(@alignCast(p)) else null) else null;
        }
    }
    fn psSetShaderResources(self_raw: *anyopaque, start_slot: u32, num_views: u32, views: ?[*]const ?*anyopaque) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        for (0..num_views) |i| {
            const slot = start_slot + i;
            if (slot >= executor.MAX_BOUND_SRVS) break;
            self.bound_ps_srvs[slot] = if (views) |arr| (if (arr[i]) |p| @ptrCast(@alignCast(p)) else null) else null;
        }
    }
    fn psSetShader(self_raw: *anyopaque, ps: ?*anyopaque, _: ?*const anyopaque, _: u32) callconv(win_cc) void {
        fromOpaque(self_raw).bound_ps = if (ps) |p| @ptrCast(@alignCast(p)) else null;
    }
    fn psSetSamplers(self_raw: *anyopaque, start_slot: u32, num_samplers: u32, samplers: ?[*]const ?*anyopaque) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        for (0..num_samplers) |i| {
            const slot = start_slot + i;
            if (slot >= executor.MAX_BOUND_SRVS) break;
            self.bound_ps_samplers[slot] = if (samplers) |arr| (if (arr[i]) |p| @ptrCast(@alignCast(p)) else null) else null;
        }
    }
    fn vsSetShader(self_raw: *anyopaque, vs: ?*anyopaque, _: ?*const anyopaque, _: u32) callconv(win_cc) void {
        fromOpaque(self_raw).bound_vs = if (vs) |p| @ptrCast(@alignCast(p)) else null;
    }

    fn executeDrawCommon(self: *Context, indexed: bool, count: u32, start: u32, base_vertex: i32) void {
        self.draw_calls += 1;
        const vs = self.bound_vs orelse return;
        const ps = self.bound_ps orelse return;
        if (vs.spirvWords().len == 0 or ps.spirvWords().len == 0) return;

        const rtv = self.bound_rtvs[0] orelse return;
        const rtv_res = rtv.resource orelse return;
        const Header = extern struct { lpVtbl: usize, tag: res.ResourceTag };
        const rhdr: *const Header = @ptrCast(@alignCast(rtv_res));
        if (rhdr.tag != .texture2d) return;
        const rtv_tex: *res.Texture2D = @ptrCast(@alignCast(rtv_res));

        var dsv_tex: ?*res.Texture2D = null;
        if (self.bound_dsv) |dsv| {
            if (dsv.resource) |dres| {
                const dhdr: *const Header = @ptrCast(@alignCast(dres));
                if (dhdr.tag == .texture2d) dsv_tex = @ptrCast(@alignCast(dres));
            }
        }

        const dev = self.parent_device orelse return;
        const gpu = dev.ensureGpuDevice() orelse return;

        const draw_state = executor.DrawState{
            .indexed = indexed,
            .count = count,
            .start = start,
            .base_vertex = base_vertex,
            .topology = self.topology,
            .vs = vs,
            .ps = ps,
            .il = self.bound_il,
            .vbs = self.bound_vbs,
            .vb_strides = self.vb_strides,
            .vb_offsets = self.vb_offsets,
            .ib = self.bound_ib,
            .ib_format = self.ib_format,
            .ib_offset = self.ib_offset,
            .vs_cbs = self.bound_vs_cbs,
            .ps_cbs = self.bound_ps_cbs,
            .ps_srvs = self.bound_ps_srvs,
            .ps_samplers = self.bound_ps_samplers,
            .rtv_tex = rtv_tex,
            .dsv_tex = dsv_tex,
            .rasterizer = self.bound_rs,
            .depth_stencil = self.bound_ds,
            .blend = self.bound_blend,
            .viewport = if (self.viewport_count > 0) self.viewports[0] else null,
            .scissor = if (self.scissor_count > 0) self.scissors[0] else null,
        };
        if (gpu.executeDraw(&draw_state)) {
            self.gpu_draws_executed += 1;
        } else |_| {}
    }

    fn drawIndexed(self_raw: *anyopaque, index_count: u32, start_index: u32, base_vertex: i32) callconv(win_cc) void {
        fromOpaque(self_raw).executeDrawCommon(true, index_count, start_index, base_vertex);
    }
    fn draw(self_raw: *anyopaque, vertex_count: u32, start_vertex: u32) callconv(win_cc) void {
        fromOpaque(self_raw).executeDrawCommon(false, vertex_count, start_vertex, 0);
    }
    fn map(_: *anyopaque, resource_raw: ?*anyopaque, _: u32, _: d3d.D3D11_MAP, _: u32, mapped: ?*d3d.D3D11_MAPPED_SUBRESOURCE) callconv(win_cc) i32 {
        const r = resource_raw orelse return HResult.E_INVALIDARG;
        const out = mapped orelse return HResult.E_POINTER;
        // Both Buffer and Texture2D store ResourceTag right after lpVtbl.
        const Header = extern struct { lpVtbl: usize, tag: res.ResourceTag };
        const hdr: *const Header = @ptrCast(@alignCast(r));
        switch (hdr.tag) {
            .buffer => {
                const b: *res.Buffer = @ptrCast(@alignCast(r));
                out.* = .{ .pData = b.data_ptr, .RowPitch = b.desc.ByteWidth, .DepthPitch = b.desc.ByteWidth };
                return HResult.S_OK;
            },
            .texture2d => {
                const t: *res.Texture2D = @ptrCast(@alignCast(r));
                out.* = .{ .pData = t.data_ptr, .RowPitch = t.row_pitch, .DepthPitch = @intCast(t.data_len) };
                return HResult.S_OK;
            },
        }
    }
    fn unmap(_: *anyopaque, resource_raw: ?*anyopaque, _: u32) callconv(win_cc) void {
        const r = resource_raw orelse return;
        const Header = extern struct { lpVtbl: usize, tag: res.ResourceTag };
        const hdr: *const Header = @ptrCast(@alignCast(r));
        if (hdr.tag == .texture2d) {
            const t: *res.Texture2D = @ptrCast(@alignCast(r));
            t.has_contents = true;
        }
    }
    fn psSetConstantBuffers(self_raw: *anyopaque, start_slot: u32, num_buffers: u32, buffers: ?[*]const ?*anyopaque) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        for (0..num_buffers) |i| {
            const slot = start_slot + i;
            if (slot >= executor.MAX_BOUND_CBS) break;
            self.bound_ps_cbs[slot] = if (buffers) |arr| (if (arr[i]) |p| @ptrCast(@alignCast(p)) else null) else null;
        }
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
    fn omSetRenderTargets(self_raw: *anyopaque, num: u32, rtvs: ?[*]const ?*anyopaque, dsv: ?*anyopaque) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        self.bound_rtvs = @splat(null);
        const count = @min(num, 8);
        if (rtvs) |arr| {
            for (0..count) |i| {
                self.bound_rtvs[i] = if (arr[i]) |p| @ptrCast(@alignCast(p)) else null;
            }
        }
        self.bound_dsv = if (dsv) |p| @ptrCast(@alignCast(p)) else null;
    }
    fn omSetBlendState(self_raw: *anyopaque, state_raw: ?*anyopaque, _: ?*const [4]f32, _: u32) callconv(win_cc) void {
        fromOpaque(self_raw).bound_blend = if (state_raw) |p| @ptrCast(@alignCast(p)) else null;
    }
    fn omSetDepthStencilState(self_raw: *anyopaque, state_raw: ?*anyopaque, _: u32) callconv(win_cc) void {
        fromOpaque(self_raw).bound_ds = if (state_raw) |p| @ptrCast(@alignCast(p)) else null;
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
            tex.pending_clear = true;
            tex.clear_color = color.*;
            tex.has_contents = true;
            if (tex.desc.Format == .R8G8B8A8_UNORM or tex.desc.Format == .B8G8R8A8_UNORM) {
                const r: u8 = @intFromFloat(std.math.clamp(color[0], 0.0, 1.0) * 255.0);
                const g: u8 = @intFromFloat(std.math.clamp(color[1], 0.0, 1.0) * 255.0);
                const b: u8 = @intFromFloat(std.math.clamp(color[2], 0.0, 1.0) * 255.0);
                const a: u8 = @intFromFloat(std.math.clamp(color[3], 0.0, 1.0) * 255.0);
                const px: [4]u8 = if (tex.desc.Format == .B8G8R8A8_UNORM) .{ b, g, r, a } else .{ r, g, b, a };
                const buf = tex.slice();
                var i: usize = 0;
                while (i + 4 <= buf.len) : (i += 4) {
                    buf[i..][0..4].* = px;
                }
            }
        }
    }
    fn clearDepthStencilView(self_raw: *anyopaque, dsv_raw: ?*anyopaque, _: u32, depth: f32, _: u8) callconv(win_cc) void {
        fromOpaque(self_raw).clear_calls += 1;
        const dsv_p = dsv_raw orelse return;
        const view: *res.View = @ptrCast(@alignCast(dsv_p));
        const res_unk = view.resource orelse return;
        const Header = extern struct { lpVtbl: usize, tag: res.ResourceTag };
        const hdr: *const Header = @ptrCast(@alignCast(res_unk));
        if (hdr.tag == .texture2d) {
            const tex: *res.Texture2D = @ptrCast(@alignCast(res_unk));
            tex.pending_clear = true;
            tex.clear_depth = depth;
            tex.has_contents = true;
        }
    }
    fn dispatch(self_raw: *anyopaque, _: u32, _: u32, _: u32) callconv(win_cc) void {
        fromOpaque(self_raw).dispatch_calls += 1;
    }
    fn updateSubresource(_: *anyopaque, dst_raw: ?*anyopaque, _: u32, _: ?*const d3d.D3D11_BOX, src_data: ?*const anyopaque, src_row_pitch: u32, _: u32) callconv(win_cc) void {
        const d = dst_raw orelse return;
        const s = src_data orelse return;
        const Header = extern struct { lpVtbl: usize, tag: res.ResourceTag };
        const hdr: *const Header = @ptrCast(@alignCast(d));
        if (hdr.tag == .buffer) {
            const b: *res.Buffer = @ptrCast(@alignCast(d));
            const src: [*]const u8 = @ptrCast(s);
            @memcpy(b.slice()[0..b.desc.ByteWidth], src[0..b.desc.ByteWidth]);
        } else if (hdr.tag == .texture2d) {
            const t: *res.Texture2D = @ptrCast(@alignCast(d));
            const src: [*]const u8 = @ptrCast(s);
            const dst = t.slice();
            const pitch: usize = t.row_pitch;
            const sp: usize = if (src_row_pitch > 0) src_row_pitch else pitch;
            const copy_w = @min(pitch, sp);
            for (0..t.desc.Height) |y| {
                @memcpy(dst[y * pitch ..][0..copy_w], src[y * sp ..][0..copy_w]);
            }
            t.has_contents = true;
        }
    }
    fn copyResource(_: *anyopaque, dst_raw: ?*anyopaque, src_raw: ?*anyopaque) callconv(win_cc) void {
        const d = dst_raw orelse return;
        const s = src_raw orelse return;
        const Header = extern struct { lpVtbl: usize, tag: res.ResourceTag };
        const dh: *const Header = @ptrCast(@alignCast(d));
        const sh: *const Header = @ptrCast(@alignCast(s));
        if (dh.tag == .buffer and sh.tag == .buffer) {
            const db: *res.Buffer = @ptrCast(@alignCast(d));
            const sb: *res.Buffer = @ptrCast(@alignCast(s));
            const n = @min(db.slice().len, sb.slice().len);
            @memcpy(db.slice()[0..n], sb.slice()[0..n]);
        } else if (dh.tag == .texture2d and sh.tag == .texture2d) {
            const dt: *res.Texture2D = @ptrCast(@alignCast(d));
            const st: *res.Texture2D = @ptrCast(@alignCast(s));
            const n = @min(dt.slice().len, st.slice().len);
            @memcpy(dt.slice()[0..n], st.slice()[0..n]);
        }
    }
    fn csSetShader(self_raw: *anyopaque, cs: ?*anyopaque, _: ?*const anyopaque, _: u32) callconv(win_cc) void {
        fromOpaque(self_raw).bound_cs = if (cs) |p| @ptrCast(@alignCast(p)) else null;
    }
    fn flush(_: *anyopaque) callconv(win_cc) void {}
    fn noopVoid(_: *anyopaque) callconv(win_cc) void {}
    fn noopArgs1(_: *anyopaque, _: usize) callconv(win_cc) void {}
    fn noopArgs2(_: *anyopaque, _: usize, _: usize) callconv(win_cc) void {}
    fn noopArgs3(_: *anyopaque, _: usize, _: usize, _: usize) callconv(win_cc) void {}
    fn noopArgs4(_: *anyopaque, _: usize, _: usize, _: usize, _: usize) callconv(win_cc) void {}
    fn noopArgs5(_: *anyopaque, _: usize, _: usize, _: usize, _: usize, _: usize) callconv(win_cc) void {}
    fn noopArgs8(_: *anyopaque, _: usize, _: usize, _: usize, _: usize, _: usize, _: usize, _: usize, _: usize) callconv(win_cc) void {}
    fn noopGetData(_: *anyopaque, _: ?*anyopaque, _: ?*anyopaque, _: u32, _: u32) callconv(win_cc) i32 {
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
};

/// Exact 115-slot Windows ID3D11DeviceContext COM vtable (slots 0..114).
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
    DrawIndexedInstanced: *const fn (*anyopaque, usize, usize, usize, usize, usize) callconv(win_cc) void,
    DrawInstanced: *const fn (*anyopaque, usize, usize, usize, usize) callconv(win_cc) void,
    GSSetConstantBuffers: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    GSSetShader: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    IASetPrimitiveTopology: *const fn (*anyopaque, d3d.D3D_PRIMITIVE_TOPOLOGY) callconv(win_cc) void,
    VSSetShaderResources: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    VSSetSamplers: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    Begin: *const fn (*anyopaque, usize) callconv(win_cc) void,
    End: *const fn (*anyopaque, usize) callconv(win_cc) void,
    GetData: *const fn (*anyopaque, ?*anyopaque, ?*anyopaque, u32, u32) callconv(win_cc) i32,
    SetPredication: *const fn (*anyopaque, usize, usize) callconv(win_cc) void,
    GSSetShaderResources: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    GSSetSamplers: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    OMSetRenderTargets: *const fn (*anyopaque, u32, ?[*]const ?*anyopaque, ?*anyopaque) callconv(win_cc) void,
    OMSetRenderTargetsAndUnorderedAccessViews: *const fn (*anyopaque, usize, usize, usize, usize, usize, usize, usize, usize) callconv(win_cc) void,
    OMSetBlendState: *const fn (*anyopaque, ?*anyopaque, ?*const [4]f32, u32) callconv(win_cc) void,
    OMSetDepthStencilState: *const fn (*anyopaque, ?*anyopaque, u32) callconv(win_cc) void,
    SOSetTargets: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    DrawAuto: *const fn (*anyopaque) callconv(win_cc) void,
    DrawIndexedInstancedIndirect: *const fn (*anyopaque, usize, usize) callconv(win_cc) void,
    DrawInstancedIndirect: *const fn (*anyopaque, usize, usize) callconv(win_cc) void,
    // 41..55
    Dispatch: *const fn (*anyopaque, u32, u32, u32) callconv(win_cc) void,
    DispatchIndirect: *const fn (*anyopaque, usize, usize) callconv(win_cc) void,
    RSSetState: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) void,
    RSSetViewports: *const fn (*anyopaque, u32, ?[*]const d3d.D3D11_VIEWPORT) callconv(win_cc) void,
    RSSetScissorRects: *const fn (*anyopaque, u32, ?[*]const d3d.D3D11_RECT) callconv(win_cc) void,
    CopySubresourceRegion: *const fn (*anyopaque, usize, usize, usize, usize, usize, usize, usize, usize) callconv(win_cc) void,
    CopyResource: *const fn (*anyopaque, ?*anyopaque, ?*anyopaque) callconv(win_cc) void,
    UpdateSubresource: *const fn (*anyopaque, ?*anyopaque, u32, ?*const d3d.D3D11_BOX, ?*const anyopaque, u32, u32) callconv(win_cc) void,
    CopyStructureCount: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    ClearRenderTargetView: *const fn (*anyopaque, ?*anyopaque, *const [4]f32) callconv(win_cc) void,
    ClearUnorderedAccessViewUint: *const fn (*anyopaque, usize, usize) callconv(win_cc) void,
    ClearUnorderedAccessViewFloat: *const fn (*anyopaque, usize, usize) callconv(win_cc) void,
    ClearDepthStencilView: *const fn (*anyopaque, ?*anyopaque, u32, f32, u8) callconv(win_cc) void,
    GenerateMips: *const fn (*anyopaque, usize) callconv(win_cc) void,
    SetResourceMinLOD: *const fn (*anyopaque, usize, usize) callconv(win_cc) void,
    // 56..71
    GetResourceMinLOD: *const fn (*anyopaque, usize) callconv(win_cc) void,
    ResolveSubresource: *const fn (*anyopaque, usize, usize, usize, usize, usize) callconv(win_cc) void,
    ExecuteCommandList: *const fn (*anyopaque, usize, usize) callconv(win_cc) void,
    HSSetShaderResources: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    HSSetShader: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    HSSetSamplers: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    HSSetConstantBuffers: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    DSSetShaderResources: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    DSSetShader: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    DSSetSamplers: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    DSSetConstantBuffers: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    CSSetShaderResources: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    CSSetUnorderedAccessViews: *const fn (*anyopaque, usize, usize, usize, usize) callconv(win_cc) void,
    CSSetShader: *const fn (*anyopaque, ?*anyopaque, ?*const anyopaque, u32) callconv(win_cc) void,
    CSSetSamplers: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    CSSetConstantBuffers: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    // 72..114 (Getters, ClearState, Flush, GetType, GetContextFlags, FinishCommandList)
    VSGetConstantBuffers: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    PSGetShaderResources: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    PSGetShader: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    PSGetSamplers: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    VSGetShader: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    PSGetConstantBuffers: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    IAGetInputLayout: *const fn (*anyopaque, usize) callconv(win_cc) void,
    IAGetVertexBuffers: *const fn (*anyopaque, usize, usize, usize, usize, usize) callconv(win_cc) void,
    IAGetIndexBuffer: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    GSGetConstantBuffers: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    GSGetShader: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    IAGetPrimitiveTopology: *const fn (*anyopaque, usize) callconv(win_cc) void,
    VSGetShaderResources: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    VSGetSamplers: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    GetPredication: *const fn (*anyopaque, usize, usize) callconv(win_cc) void,
    GSGetShaderResources: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    GSGetSamplers: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    OMGetRenderTargets: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    OMGetRenderTargetsAndUnorderedAccessViews: *const fn (*anyopaque, usize, usize, usize, usize, usize) callconv(win_cc) void,
    OMGetBlendState: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    OMGetDepthStencilState: *const fn (*anyopaque, usize, usize) callconv(win_cc) void,
    SOGetTargets: *const fn (*anyopaque, usize, usize) callconv(win_cc) void,
    RSGetState: *const fn (*anyopaque, usize) callconv(win_cc) void,
    RSGetViewports: *const fn (*anyopaque, usize, usize) callconv(win_cc) void,
    RSGetScissorRects: *const fn (*anyopaque, usize, usize) callconv(win_cc) void,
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
    CSGetShader: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    CSGetSamplers: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    CSGetConstantBuffers: *const fn (*anyopaque, usize, usize, usize) callconv(win_cc) void,
    ClearState: *const fn (*anyopaque) callconv(win_cc) void,
    Flush: *const fn (*anyopaque) callconv(win_cc) void,
    GetType: *const fn (*anyopaque) callconv(win_cc) u32,
    GetContextFlags: *const fn (*anyopaque) callconv(win_cc) u32,
    FinishCommandList: *const fn (*anyopaque, i32, ?*?*anyopaque) callconv(win_cc) i32,
};

comptime {
    abi.assertVtableCount(ContextVtbl, 115);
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
    .DrawIndexedInstanced = Context.noopArgs5,
    .DrawInstanced = Context.noopArgs4,
    .GSSetConstantBuffers = Context.noopArgs3,
    .GSSetShader = Context.noopArgs3,
    .IASetPrimitiveTopology = Context.iaSetPrimitiveTopology,
    .VSSetShaderResources = Context.noopArgs3,
    .VSSetSamplers = Context.noopArgs3,
    .Begin = Context.noopArgs1,
    .End = Context.noopArgs1,
    .GetData = Context.noopGetData,
    .SetPredication = Context.noopArgs2,
    .GSSetShaderResources = Context.noopArgs3,
    .GSSetSamplers = Context.noopArgs3,
    .OMSetRenderTargets = Context.omSetRenderTargets,
    .OMSetRenderTargetsAndUnorderedAccessViews = Context.noopArgs8,
    .OMSetBlendState = Context.omSetBlendState,
    .OMSetDepthStencilState = Context.omSetDepthStencilState,
    .SOSetTargets = Context.noopArgs3,
    .DrawAuto = Context.noopVoid,
    .DrawIndexedInstancedIndirect = Context.noopArgs2,
    .DrawInstancedIndirect = Context.noopArgs2,
    .Dispatch = Context.dispatch,
    .DispatchIndirect = Context.noopArgs2,
    .RSSetState = Context.rsSetState,
    .RSSetViewports = Context.rsSetViewports,
    .RSSetScissorRects = Context.rsSetScissorRects,
    .CopySubresourceRegion = Context.noopArgs8,
    .CopyResource = Context.copyResource,
    .UpdateSubresource = Context.updateSubresource,
    .CopyStructureCount = Context.noopArgs3,
    .ClearRenderTargetView = Context.clearRenderTargetView,
    .ClearUnorderedAccessViewUint = Context.noopArgs2,
    .ClearUnorderedAccessViewFloat = Context.noopArgs2,
    .ClearDepthStencilView = Context.clearDepthStencilView,
    .GenerateMips = Context.noopArgs1,
    .SetResourceMinLOD = Context.noopArgs2,
    .GetResourceMinLOD = Context.noopArgs1,
    .ResolveSubresource = Context.noopArgs5,
    .ExecuteCommandList = Context.noopArgs2,
    .HSSetShaderResources = Context.noopArgs3,
    .HSSetShader = Context.noopArgs3,
    .HSSetSamplers = Context.noopArgs3,
    .HSSetConstantBuffers = Context.noopArgs3,
    .DSSetShaderResources = Context.noopArgs3,
    .DSSetShader = Context.noopArgs3,
    .DSSetSamplers = Context.noopArgs3,
    .DSSetConstantBuffers = Context.noopArgs3,
    .CSSetShaderResources = Context.noopArgs3,
    .CSSetUnorderedAccessViews = Context.noopArgs4,
    .CSSetShader = Context.csSetShader,
    .CSSetSamplers = Context.noopArgs3,
    .CSSetConstantBuffers = Context.noopArgs3,
    .VSGetConstantBuffers = Context.noopArgs3,
    .PSGetShaderResources = Context.noopArgs3,
    .PSGetShader = Context.noopArgs3,
    .PSGetSamplers = Context.noopArgs3,
    .VSGetShader = Context.noopArgs3,
    .PSGetConstantBuffers = Context.noopArgs3,
    .IAGetInputLayout = Context.noopArgs1,
    .IAGetVertexBuffers = Context.noopArgs5,
    .IAGetIndexBuffer = Context.noopArgs3,
    .GSGetConstantBuffers = Context.noopArgs3,
    .GSGetShader = Context.noopArgs3,
    .IAGetPrimitiveTopology = Context.noopArgs1,
    .VSGetShaderResources = Context.noopArgs3,
    .VSGetSamplers = Context.noopArgs3,
    .GetPredication = Context.noopArgs2,
    .GSGetShaderResources = Context.noopArgs3,
    .GSGetSamplers = Context.noopArgs3,
    .OMGetRenderTargets = Context.noopArgs3,
    .OMGetRenderTargetsAndUnorderedAccessViews = Context.noopArgs5,
    .OMGetBlendState = Context.noopArgs3,
    .OMGetDepthStencilState = Context.noopArgs2,
    .SOGetTargets = Context.noopArgs2,
    .RSGetState = Context.noopArgs1,
    .RSGetViewports = Context.noopArgs2,
    .RSGetScissorRects = Context.noopArgs2,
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
    .CSGetShader = Context.noopArgs3,
    .CSGetSamplers = Context.noopArgs3,
    .CSGetConstantBuffers = Context.noopArgs3,
    .ClearState = Context.noopVoid,
    .Flush = Context.flush,
    .GetType = Context.getContextType,
    .GetContextFlags = Context.getContextFlags,
    .FinishCommandList = Context.noopFinishCmdList,
};

pub const Device = extern struct {
    lpVtbl: *const ID3D11DeviceVtbl = &device_vtbl,
    refs: abi.ComRefCount = .{},
    feature_level: u32 = 0xB000,
    creation_flags: u32 = 0,
    exception_mode: u32 = 0,
    immediate_ctx: ?*Context = null,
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

    pub fn create(feature_level: u32, creation_flags: u32) ?*Device {
        const self = std.heap.page_allocator.create(Device) catch return null;
        self.* = .{
            .feature_level = feature_level,
            .creation_flags = creation_flags,
        };
        self.immediate_ctx = Context.create(self) orelse {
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
        if (riid.eql(abi.IID.IUnknown) or riid.eql(abi.IID.ID3D11Device)) {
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
        if (rem == 0) {
            if (self.gpu_dev) |gp| {
                const gpu: *executor.GpuDevice = @ptrCast(@alignCast(gp));
                gpu.destroy();
            }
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
    fn createTexture1D(_: *anyopaque, _: *const anyopaque, _: ?*const anyopaque, out: ?*?*anyopaque) callconv(win_cc) i32 {
        if (out) |o| o.* = null;
        return HResult.E_NOTIMPL;
    }
    fn createTexture2D(_: *anyopaque, desc: *const d3d.D3D11_TEXTURE2D_DESC, init_data: ?*const d3d.D3D11_SUBRESOURCE_DATA, out: ?*?*anyopaque) callconv(win_cc) i32 {
        if (out == null) return HResult.S_FALSE;
        const t = res.Texture2D.create(desc.*, init_data) orelse return HResult.E_OUTOFMEMORY;
        out.?.* = t;
        return HResult.S_OK;
    }
    fn createTexture3D(_: *anyopaque, _: *const anyopaque, _: ?*const anyopaque, out: ?*?*anyopaque) callconv(win_cc) i32 {
        if (out) |o| o.* = null;
        return HResult.E_NOTIMPL;
    }
    fn createSrv(_: *anyopaque, r: ?*anyopaque, _: ?*const d3d.D3D11_SHADER_RESOURCE_VIEW_DESC, out: ?*?*anyopaque) callconv(win_cc) i32 {
        if (out == null) return HResult.S_FALSE;
        const v = res.View.create(.srv, r) orelse return HResult.E_OUTOFMEMORY;
        out.?.* = v;
        return HResult.S_OK;
    }
    fn createUav(_: *anyopaque, r: ?*anyopaque, _: ?*const d3d.D3D11_UNORDERED_ACCESS_VIEW_DESC, out: ?*?*anyopaque) callconv(win_cc) i32 {
        if (out == null) return HResult.S_FALSE;
        const v = res.View.create(.uav, r) orelse return HResult.E_OUTOFMEMORY;
        out.?.* = v;
        return HResult.S_OK;
    }
    fn createRtv(_: *anyopaque, r: ?*anyopaque, _: ?*const d3d.D3D11_RENDER_TARGET_VIEW_DESC, out: ?*?*anyopaque) callconv(win_cc) i32 {
        if (out == null) return HResult.S_FALSE;
        const v = res.View.create(.rtv, r) orelse return HResult.E_OUTOFMEMORY;
        out.?.* = v;
        return HResult.S_OK;
    }
    fn createDsv(_: *anyopaque, r: ?*anyopaque, _: ?*const d3d.D3D11_DEPTH_STENCIL_VIEW_DESC, out: ?*?*anyopaque) callconv(win_cc) i32 {
        if (out == null) return HResult.S_FALSE;
        const v = res.View.create(.dsv, r) orelse return HResult.E_OUTOFMEMORY;
        out.?.* = v;
        return HResult.S_OK;
    }
    fn createInputLayout(_: *anyopaque, elems: ?[*]const d3d.D3D11_INPUT_ELEMENT_DESC, count: u32, _: ?*const anyopaque, _: usize, out: ?*?*anyopaque) callconv(win_cc) i32 {
        if (out == null) return HResult.S_FALSE;
        var h: u64 = count;
        if (elems) |arr| {
            for (0..count) |i| {
                h ^= simd_hash.hashStateStruct(d3d.D3D11_INPUT_ELEMENT_DESC, &arr[i]);
            }
        }
        const il = res.StateObject.createInputLayout(h, elems, count) orelse return HResult.E_OUTOFMEMORY;
        out.?.* = il;
        return HResult.S_OK;
    }
    fn createShaderCommon(kind: res.ShaderKind, bytecode_raw: ?*const anyopaque, len: usize, out: ?*?*anyopaque) i32 {
        if (out == null) return HResult.S_FALSE;
        const p = bytecode_raw orelse return HResult.E_INVALIDARG;
        if (len == 0) return HResult.E_INVALIDARG;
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
    fn createShaderNotImpl(_: *anyopaque, _: ?*const anyopaque, _: usize, _: ?*anyopaque, out: ?*?*anyopaque) callconv(win_cc) i32 {
        if (out) |o| o.* = null;
        return HResult.E_NOTIMPL;
    }
    fn createGsSo(_: *anyopaque, _: ?*const anyopaque, _: usize, _: ?*const anyopaque, _: u32, _: ?*const u32, _: u32, _: u32, _: ?*anyopaque, out: ?*?*anyopaque) callconv(win_cc) i32 {
        if (out) |o| o.* = null;
        return HResult.E_NOTIMPL;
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
    fn checkFormatSupport(_: *anyopaque, fmt: dxgi.DXGI_FORMAT, out: *u32) callconv(win_cc) i32 {
        out.* = if (dxgi.toVkFormat(fmt) != .undefined) 0x0000_7FFF else 0;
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
    fn checkFeatureSupport(_: *anyopaque, _: u32, _: ?*anyopaque, _: u32) callconv(win_cc) i32 {
        return HResult.S_OK;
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
};

const device_vtbl = ID3D11DeviceVtbl{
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
    .CreateGeometryShader = Device.createShaderNotImpl,
    .CreateGeometryShaderWithStreamOutput = Device.createGsSo,
    .CreatePixelShader = Device.createPixelShader,
    .CreateHullShader = Device.createShaderNotImpl,
    .CreateDomainShader = Device.createShaderNotImpl,
    .CreateComputeShader = Device.createComputeShader,
    .CreateClassLinkage = Device.createClassLinkage,
    .CreateBlendState = Device.createBlendState,
    .CreateDepthStencilState = Device.createDepthStencilState,
    .CreateRasterizerState = Device.createRasterizerState,
    .CreateSamplerState = Device.createSamplerState,
    .CreateQuery = Device.createQueryNotImpl,
    .CreatePredicate = Device.createQueryNotImpl,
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
};

pub fn createDeviceCommon(
    flags: u32,
    feature_levels: ?[*]const u32,
    feature_level_count: u32,
    pp_device: ?*?*anyopaque,
    p_feature_level: ?*u32,
    pp_context: ?*?*anyopaque,
) i32 {
    const selected_fl: u32 = if (feature_levels != null and feature_level_count > 0) feature_levels.?[0] else 0xB000;
    const dev = Device.create(selected_fl, flags) orelse return HResult.E_OUTOFMEMORY;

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
    var dev_raw: ?*anyopaque = null;
    const hr = createDeviceCommon(flags, feature_levels, feature_level_count, &dev_raw, p_feature_level, pp_context);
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
                        _ = res.Texture2D.release(bb);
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
