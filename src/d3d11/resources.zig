// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Direct3D 11 COM resource, view, shader, input-layout, and state objects.

const std = @import("std");
const abi = @import("../com/abi.zig");
const simd_hash = @import("../simd/hash.zig");
const shader_compiler = @import("../shader/root.zig");
const vk = @import("../vk/types.zig");
const d3d = @import("types.zig");
const trace = @import("trace.zig");

const win_cc = abi.win_cc;
const HResult = abi.HResult;

pub const ID3D11BufferVtbl = extern struct {
    // IUnknown (0..2)
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    // ID3D11DeviceChild (3..6)
    GetDevice: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) void,
    GetPrivateData: *const fn (*anyopaque, *const abi.Guid, *u32, ?*anyopaque) callconv(win_cc) i32,
    SetPrivateData: *const fn (*anyopaque, *const abi.Guid, u32, ?*const anyopaque) callconv(win_cc) i32,
    SetPrivateDataInterface: *const fn (*anyopaque, *const abi.Guid, ?*const anyopaque) callconv(win_cc) i32,
    // ID3D11Resource (7..9)
    GetType: *const fn (*anyopaque, *d3d.D3D11_RESOURCE_DIMENSION) callconv(win_cc) void,
    SetEvictionPriority: *const fn (*anyopaque, u32) callconv(win_cc) void,
    GetEvictionPriority: *const fn (*anyopaque) callconv(win_cc) u32,
    // ID3D11Buffer (10)
    GetDesc: *const fn (*anyopaque, *d3d.D3D11_BUFFER_DESC) callconv(win_cc) void,
};

pub const ID3D11Texture2DVtbl = extern struct {
    // IUnknown (0..2)
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    // ID3D11DeviceChild (3..6)
    GetDevice: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) void,
    GetPrivateData: *const fn (*anyopaque, *const abi.Guid, *u32, ?*anyopaque) callconv(win_cc) i32,
    SetPrivateData: *const fn (*anyopaque, *const abi.Guid, u32, ?*const anyopaque) callconv(win_cc) i32,
    SetPrivateDataInterface: *const fn (*anyopaque, *const abi.Guid, ?*const anyopaque) callconv(win_cc) i32,
    // ID3D11Resource (7..9)
    GetType: *const fn (*anyopaque, *d3d.D3D11_RESOURCE_DIMENSION) callconv(win_cc) void,
    SetEvictionPriority: *const fn (*anyopaque, u32) callconv(win_cc) void,
    GetEvictionPriority: *const fn (*anyopaque) callconv(win_cc) u32,
    // ID3D11Texture2D (10)
    GetDesc: *const fn (*anyopaque, *d3d.D3D11_TEXTURE2D_DESC) callconv(win_cc) void,
};

pub const ID3D11Texture3DVtbl = extern struct {
    // IUnknown (0..2)
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    // ID3D11DeviceChild (3..6)
    GetDevice: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) void,
    GetPrivateData: *const fn (*anyopaque, *const abi.Guid, *u32, ?*anyopaque) callconv(win_cc) i32,
    SetPrivateData: *const fn (*anyopaque, *const abi.Guid, u32, ?*const anyopaque) callconv(win_cc) i32,
    SetPrivateDataInterface: *const fn (*anyopaque, *const abi.Guid, ?*const anyopaque) callconv(win_cc) i32,
    // ID3D11Resource (7..9)
    GetType: *const fn (*anyopaque, *d3d.D3D11_RESOURCE_DIMENSION) callconv(win_cc) void,
    SetEvictionPriority: *const fn (*anyopaque, u32) callconv(win_cc) void,
    GetEvictionPriority: *const fn (*anyopaque) callconv(win_cc) u32,
    // ID3D11Texture3D (10)
    GetDesc: *const fn (*anyopaque, *d3d.D3D11_TEXTURE3D_DESC) callconv(win_cc) void,
};

pub const ID3D11ViewVtbl = extern struct {
    // IUnknown (0..2)
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    // ID3D11DeviceChild (3..6)
    GetDevice: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) void,
    GetPrivateData: *const fn (*anyopaque, *const abi.Guid, *u32, ?*anyopaque) callconv(win_cc) i32,
    SetPrivateData: *const fn (*anyopaque, *const abi.Guid, u32, ?*const anyopaque) callconv(win_cc) i32,
    SetPrivateDataInterface: *const fn (*anyopaque, *const abi.Guid, ?*const anyopaque) callconv(win_cc) i32,
    // ID3D11View (7)
    GetResource: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) void,
    // ID3D11RenderTargetView / DepthStencilView / ShaderResourceView / UnorderedAccessView (8)
    GetDesc: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) void,
};

pub const ID3D11StateObjectVtbl = extern struct {
    // IUnknown (0..2)
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    // ID3D11DeviceChild (3..6)
    GetDevice: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) void,
    GetPrivateData: *const fn (*anyopaque, *const abi.Guid, *u32, ?*anyopaque) callconv(win_cc) i32,
    SetPrivateData: *const fn (*anyopaque, *const abi.Guid, u32, ?*const anyopaque) callconv(win_cc) i32,
    SetPrivateDataInterface: *const fn (*anyopaque, *const abi.Guid, ?*const anyopaque) callconv(win_cc) i32,
    // ID3D11BlendState / DepthStencilState / RasterizerState / SamplerState (7)
    GetDesc: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) void,
};

pub const ID3D11DeviceChildVtbl = extern struct {
    // IUnknown (0..2)
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    // ID3D11DeviceChild (3..6)
    GetDevice: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) void,
    GetPrivateData: *const fn (*anyopaque, *const abi.Guid, *u32, ?*anyopaque) callconv(win_cc) i32,
    SetPrivateData: *const fn (*anyopaque, *const abi.Guid, u32, ?*const anyopaque) callconv(win_cc) i32,
    SetPrivateDataInterface: *const fn (*anyopaque, *const abi.Guid, ?*const anyopaque) callconv(win_cc) i32,
};

comptime {
    abi.assertVtableCount(ID3D11BufferVtbl, 11);
    abi.assertVtableSlot(ID3D11BufferVtbl, "GetType", 7);
    abi.assertVtableSlot(ID3D11BufferVtbl, "GetDesc", 10);

    abi.assertVtableCount(ID3D11Texture2DVtbl, 11);
    abi.assertVtableSlot(ID3D11Texture2DVtbl, "GetDesc", 10);

    abi.assertVtableCount(ID3D11Texture3DVtbl, 11);
    abi.assertVtableSlot(ID3D11Texture3DVtbl, "GetDesc", 10);

    abi.assertVtableCount(ID3D11ViewVtbl, 9);
    abi.assertVtableSlot(ID3D11ViewVtbl, "GetResource", 7);
    abi.assertVtableSlot(ID3D11ViewVtbl, "GetDesc", 8);

    abi.assertVtableCount(ID3D11StateObjectVtbl, 8);
    abi.assertVtableSlot(ID3D11StateObjectVtbl, "GetDesc", 7);
}

pub const ResourceTag = enum(u32) {
    buffer = 1,
    texture2d = 2,
    texture3d = 3,
};

pub const MAX_BUFFER_BACKINGS: usize = 16;

pub const BufferBacking = extern struct {
    vk_buffer: vk.Buffer = vk.NULL_HANDLE,
    vk_mem: vk.DeviceMemory = vk.NULL_HANDLE,
    vk_mapped: ?[*]u8 = null,
    vk_capacity: u64 = 0,
    vk_chunk_id: u32 = 0,
    vk_alloc_offset: u64 = 0,
    vk_alloc_size: u64 = 0,
    last_use_epoch: u64 = 0,
};

pub var g_buffer_release_hook: ?*const fn (*Buffer) void = null;

pub const Buffer = extern struct {
    lpVtbl: *const ID3D11BufferVtbl = &buffer_vtbl,
    tag: ResourceTag = .buffer,
    refs: abi.ComRefCount = .{},
    desc: d3d.D3D11_BUFFER_DESC = .{},
    eviction_priority: u32 = 0,
    owner_gpu_id: u32 = 0,
    vk_buffer: vk.Buffer = vk.NULL_HANDLE,
    vk_mem: vk.DeviceMemory = vk.NULL_HANDLE,
    vk_mapped: ?[*]u8 = null,
    vk_capacity: u64 = 0,
    vk_chunk_id: u32 = 0,
    vk_alloc_offset: u64 = 0,
    vk_alloc_size: u64 = 0,
    last_use_epoch: u64 = 0,
    ring_epoch: u64 = 0,
    ring_offset: u64 = 0,
    ring_len: u64 = 0,
    active_vk_buf: vk.Buffer = vk.NULL_HANDLE,
    active_vk_offset: u64 = 0,
    active_vk_mapped: ?[*]u8 = null,
    active_vk_cap: u64 = 0,
    active_ring_epoch: u64 = 0,
    backings: [MAX_BUFFER_BACKINGS]BufferBacking = @splat(.{}),
    backing_count: u8 = 0,
    active_backing_idx: i8 = -1,
    active_is_ring: bool = false,
    direct_mapped: bool = false,
    last_map_type: d3d.D3D11_MAP = .WRITE_DISCARD,
    gpu_dirty: bool = true,
    vk_stale: bool = true,
    data_ptr: ?[*]u8 = null,
    data_len: usize = 0,

    pub fn create(desc: d3d.D3D11_BUFFER_DESC, init_data: ?*const d3d.D3D11_SUBRESOURCE_DATA) ?*Buffer {
        const self = std.heap.page_allocator.create(Buffer) catch return null;
        const size: usize = @max(desc.ByteWidth, 1);
        const mem = std.heap.page_allocator.alloc(u8, size) catch {
            std.heap.page_allocator.destroy(self);
            return null;
        };
        @memset(mem, 0);
        if (init_data) |id| {
            if (id.pSysMem) |src_ptr| {
                const src: [*]const u8 = @ptrCast(src_ptr);
                @memcpy(mem[0..desc.ByteWidth], src[0..desc.ByteWidth]);
            }
        }
        self.* = .{
            .desc = desc,
            .data_ptr = mem.ptr,
            .data_len = mem.len,
        };
        return self;
    }

    pub fn slice(self: *Buffer) []u8 {
        if (self.data_ptr) |p| return p[0..self.data_len];
        return &.{};
    }

    pub fn cpuReadableSlice(self: *Buffer) []u8 {
        if (self.direct_mapped) {
            if (self.active_vk_mapped) |m| {
                const len = @min(self.data_len, @as(usize, @intCast(self.active_vk_cap)));
                return m[0..len];
            }
        }
        return self.slice();
    }

    fn fromOpaque(p: *anyopaque) *Buffer {
        return @ptrCast(@alignCast(p));
    }

    fn qi(self_raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (riid.eql(abi.IID.IUnknown) or riid.eql(abi.IID.ID3D11Resource) or riid.eql(abi.IID.ID3D11Buffer)) {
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
            if (g_buffer_release_hook) |hook| hook(self);
            if (self.data_ptr) |p| std.heap.page_allocator.free(p[0..self.data_len]);
            std.heap.page_allocator.destroy(self);
        }
        return rem;
    }
    fn getDevice(_: *anyopaque, out: *?*anyopaque) callconv(win_cc) void {
        out.* = null;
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
    fn getType(_: *anyopaque, out: *d3d.D3D11_RESOURCE_DIMENSION) callconv(win_cc) void {
        out.* = .BUFFER;
    }
    fn setEvict(self_raw: *anyopaque, prio: u32) callconv(win_cc) void {
        fromOpaque(self_raw).eviction_priority = prio;
    }
    fn getEvict(self_raw: *anyopaque) callconv(win_cc) u32 {
        return fromOpaque(self_raw).eviction_priority;
    }
    fn getDesc(self_raw: *anyopaque, out: *d3d.D3D11_BUFFER_DESC) callconv(win_cc) void {
        out.* = fromOpaque(self_raw).desc;
    }
};

const buffer_vtbl = ID3D11BufferVtbl{
    .QueryInterface = Buffer.qi,
    .AddRef = Buffer.addRef,
    .Release = Buffer.release,
    .GetDevice = Buffer.getDevice,
    .GetPrivateData = Buffer.getPriv,
    .SetPrivateData = Buffer.setPriv,
    .SetPrivateDataInterface = Buffer.setPrivIface,
    .GetType = Buffer.getType,
    .SetEvictionPriority = Buffer.setEvict,
    .GetEvictionPriority = Buffer.getEvict,
    .GetDesc = Buffer.getDesc,
};

pub const Texture2D = extern struct {
    lpVtbl: *const ID3D11Texture2DVtbl = &tex2d_vtbl,
    tag: ResourceTag = .texture2d,
    refs: abi.ComRefCount = .{},
    desc: d3d.D3D11_TEXTURE2D_DESC = .{},
    eviction_priority: u32 = 0,
    row_pitch: u32 = 0,
    vk_image: vk.Image = vk.NULL_HANDLE,
    vk_mem: vk.DeviceMemory = vk.NULL_HANDLE,
    vk_chunk_id: u32 = 0,
    vk_alloc_offset: u64 = 0,
    vk_alloc_size: u64 = 0,
    vk_view: vk.ImageView = vk.NULL_HANDLE,
    vk_fmt: vk.Format = .undefined,
    vk_layout: vk.ImageLayout = .undefined,
    data_ptr: ?[*]u8 = null,
    data_len: usize = 0,
    pending_clear: bool = false,
    pending_stencil_clear: bool = false,
    clear_color: [4]f32 = .{ 0, 0, 0, 1 },
    clear_depth: f32 = 1.0,
    clear_stencil: u8 = 0,
    has_stencil: bool = false,
    has_contents: bool = false,
    gpu_dirty: bool = false,
    cpu_stale: bool = false,

    pub fn create(desc_in: d3d.D3D11_TEXTURE2D_DESC, init_data: ?*const d3d.D3D11_SUBRESOURCE_DATA) ?*Texture2D {
        const self = std.heap.page_allocator.create(Texture2D) catch return null;
        var desc = desc_in;
        if (desc.Width == 0) desc.Width = 1;
        if (desc.Height == 0) desc.Height = 1;
        if (desc.MipLevels == 0) desc.MipLevels = 1;
        if (desc.ArraySize == 0) desc.ArraySize = 1;

        const layout = d3d.formatRowPitchAndRows(desc.Format, desc.Width, desc.Height);
        const pitch: usize = layout.row_pitch;
        const rows: usize = layout.row_count;
        const size: usize = @max(pitch * rows, 1);
        const mem = std.heap.page_allocator.alloc(u8, size) catch {
            std.heap.page_allocator.destroy(self);
            return null;
        };
        @memset(mem, 0);

        if (init_data) |id| {
            if (id.pSysMem) |src_ptr| {
                const src: [*]const u8 = @ptrCast(src_ptr);
                const src_pitch: usize = if (id.SysMemPitch > 0) id.SysMemPitch else pitch;
                const copy_w = @min(pitch, src_pitch);
                for (0..rows) |y| {
                    @memcpy(mem[y * pitch ..][0..copy_w], src[y * src_pitch ..][0..copy_w]);
                }
            }
        }

        self.* = .{
            .desc = desc,
            .row_pitch = @intCast(pitch),
            .data_ptr = mem.ptr,
            .data_len = mem.len,
            .has_contents = init_data != null,
            .gpu_dirty = init_data != null,
        };
        return self;
    }

    pub fn slice(self: *Texture2D) []u8 {
        if (self.data_ptr) |p| return p[0..self.data_len];
        return &.{};
    }

    fn fromOpaque(p: *anyopaque) *Texture2D {
        return @ptrCast(@alignCast(p));
    }

    fn qi(self_raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (riid.eql(abi.IID.IUnknown) or riid.eql(abi.IID.ID3D11Resource) or riid.eql(abi.IID.ID3D11Texture2D)) {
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
            if (self.data_ptr) |p| std.heap.page_allocator.free(p[0..self.data_len]);
            std.heap.page_allocator.destroy(self);
        }
        return rem;
    }
    fn getDevice(_: *anyopaque, out: *?*anyopaque) callconv(win_cc) void {
        out.* = null;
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
    fn getType(_: *anyopaque, out: *d3d.D3D11_RESOURCE_DIMENSION) callconv(win_cc) void {
        out.* = .TEXTURE2D;
    }
    fn setEvict(self_raw: *anyopaque, prio: u32) callconv(win_cc) void {
        fromOpaque(self_raw).eviction_priority = prio;
    }
    fn getEvict(self_raw: *anyopaque) callconv(win_cc) u32 {
        return fromOpaque(self_raw).eviction_priority;
    }
    fn getDesc(self_raw: *anyopaque, out: *d3d.D3D11_TEXTURE2D_DESC) callconv(win_cc) void {
        out.* = fromOpaque(self_raw).desc;
    }
};

const tex2d_vtbl = ID3D11Texture2DVtbl{
    .QueryInterface = Texture2D.qi,
    .AddRef = Texture2D.addRef,
    .Release = Texture2D.release,
    .GetDevice = Texture2D.getDevice,
    .GetPrivateData = Texture2D.getPriv,
    .SetPrivateData = Texture2D.setPriv,
    .SetPrivateDataInterface = Texture2D.setPrivIface,
    .GetType = Texture2D.getType,
    .SetEvictionPriority = Texture2D.setEvict,
    .GetEvictionPriority = Texture2D.getEvict,
    .GetDesc = Texture2D.getDesc,
};

pub const Texture3D = extern struct {
    lpVtbl: *const ID3D11Texture3DVtbl = &tex3d_vtbl,
    tag: ResourceTag = .texture3d,
    refs: abi.ComRefCount = .{},
    desc: d3d.D3D11_TEXTURE3D_DESC = .{},
    eviction_priority: u32 = 0,
    row_pitch: u32 = 0,
    depth_pitch: u32 = 0,
    data_ptr: ?[*]u8 = null,
    data_len: usize = 0,

    pub fn create(desc_in: d3d.D3D11_TEXTURE3D_DESC, init_data: ?*const d3d.D3D11_SUBRESOURCE_DATA) ?*Texture3D {
        const self = std.heap.page_allocator.create(Texture3D) catch return null;
        var desc = desc_in;
        if (desc.Width == 0) desc.Width = 1;
        if (desc.Height == 0) desc.Height = 1;
        if (desc.Depth == 0) desc.Depth = 1;
        if (desc.MipLevels == 0) desc.MipLevels = 1;

        const layout = d3d.formatRowPitchAndRows(desc.Format, desc.Width, desc.Height);
        const pitch: usize = layout.row_pitch;
        const rows: usize = layout.row_count;
        const slice_bytes: usize = pitch * rows;
        const total_size: usize = @max(slice_bytes * desc.Depth, 1);
        const mem = std.heap.page_allocator.alloc(u8, total_size) catch {
            std.heap.page_allocator.destroy(self);
            return null;
        };
        @memset(mem, 0);

        if (init_data) |id| {
            if (id.pSysMem) |src_ptr| {
                const src: [*]const u8 = @ptrCast(src_ptr);
                const src_pitch: usize = if (id.SysMemPitch > 0) id.SysMemPitch else pitch;
                const src_slice: usize = if (id.SysMemSlicePitch > 0) id.SysMemSlicePitch else src_pitch * rows;
                const copy_w = @min(pitch, src_pitch);
                for (0..desc.Depth) |z| {
                    for (0..rows) |y| {
                        @memcpy(
                            mem[z * slice_bytes + y * pitch ..][0..copy_w],
                            src[z * src_slice + y * src_pitch ..][0..copy_w],
                        );
                    }
                }
            }
        }

        self.* = .{
            .desc = desc,
            .row_pitch = @intCast(pitch),
            .depth_pitch = @intCast(slice_bytes),
            .data_ptr = mem.ptr,
            .data_len = mem.len,
        };
        return self;
    }

    pub fn slice(self: *Texture3D) []u8 {
        if (self.data_ptr) |p| return p[0..self.data_len];
        return &.{};
    }

    fn fromOpaque(p: *anyopaque) *Texture3D {
        return @ptrCast(@alignCast(p));
    }
    fn qi(self_raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (riid.eql(abi.IID.IUnknown) or riid.eql(abi.IID.ID3D11Resource) or riid.eql(abi.IID.ID3D11Texture3D)) {
            _ = self.refs.addRef();
            ppv.* = self_raw;
            return HResult.S_OK;
        }
        ppv.* = null;
        return HResult.E_NOINTERFACE;
    }
    fn addRef(self_raw: *anyopaque) callconv(win_cc) u32 {
        return fromOpaque(self_raw).refs.addRef();
    }
    fn release(self_raw: *anyopaque) callconv(win_cc) u32 {
        const self = fromOpaque(self_raw);
        const n = self.refs.release();
        if (n == 0) {
            if (self.data_ptr) |p| std.heap.page_allocator.free(p[0..self.data_len]);
            std.heap.page_allocator.destroy(self);
        }
        return n;
    }
    fn getDevice(_: *anyopaque, out: *?*anyopaque) callconv(win_cc) void {
        out.* = null;
    }
    fn getPriv(_: *anyopaque, _: *const abi.Guid, sz: *u32, _: ?*anyopaque) callconv(win_cc) i32 {
        sz.* = 0;
        return HResult.DXGI_ERROR_NOT_FOUND;
    }
    fn setPriv(_: *anyopaque, _: *const abi.Guid, _: u32, _: ?*const anyopaque) callconv(win_cc) i32 {
        return HResult.S_OK;
    }
    fn setPrivIface(_: *anyopaque, _: *const abi.Guid, _: ?*const anyopaque) callconv(win_cc) i32 {
        return HResult.S_OK;
    }
    fn getType(_: *anyopaque, out: *d3d.D3D11_RESOURCE_DIMENSION) callconv(win_cc) void {
        out.* = .TEXTURE3D;
    }
    fn setEvict(self_raw: *anyopaque, prio: u32) callconv(win_cc) void {
        fromOpaque(self_raw).eviction_priority = prio;
    }
    fn getEvict(self_raw: *anyopaque) callconv(win_cc) u32 {
        return fromOpaque(self_raw).eviction_priority;
    }
    fn getDesc(self_raw: *anyopaque, out: *d3d.D3D11_TEXTURE3D_DESC) callconv(win_cc) void {
        out.* = fromOpaque(self_raw).desc;
    }
};

const tex3d_vtbl = ID3D11Texture3DVtbl{
    .QueryInterface = Texture3D.qi,
    .AddRef = Texture3D.addRef,
    .Release = Texture3D.release,
    .GetDevice = Texture3D.getDevice,
    .GetPrivateData = Texture3D.getPriv,
    .SetPrivateData = Texture3D.setPriv,
    .SetPrivateDataInterface = Texture3D.setPrivIface,
    .GetType = Texture3D.getType,
    .SetEvictionPriority = Texture3D.setEvict,
    .GetEvictionPriority = Texture3D.getEvict,
    .GetDesc = Texture3D.getDesc,
};

pub const ViewKind = enum(u8) { rtv, dsv, srv, uav };

pub const View = extern struct {
    lpVtbl: *const ID3D11ViewVtbl = &view_vtbl,
    refs: abi.ComRefCount = .{},
    kind: ViewKind = .rtv,
    resource: ?*abi.IUnknown = null,
    rtv_desc: d3d.D3D11_RENDER_TARGET_VIEW_DESC = .{},
    dsv_desc: d3d.D3D11_DEPTH_STENCIL_VIEW_DESC = .{},
    srv_desc: d3d.D3D11_SHADER_RESOURCE_VIEW_DESC = .{},
    uav_desc: d3d.D3D11_UNORDERED_ACCESS_VIEW_DESC = .{},
    vk_view: vk.ImageView = vk.NULL_HANDLE,
    vk_view_fmt: vk.Format = .undefined,

    pub fn create(kind: ViewKind, resource_raw: ?*anyopaque) ?*View {
        const self = std.heap.page_allocator.create(View) catch return null;
        const res: ?*abi.IUnknown = if (resource_raw) |r| @ptrCast(@alignCast(r)) else null;
        if (res) |u| _ = u.lpVtbl.AddRef(u);
        self.* = .{ .kind = kind, .resource = res };
        // Populate sensible defaults from underlying resource when caller passes pDesc == null.
        if (resource_raw) |r| {
            const Header = extern struct { lpVtbl: usize, tag: ResourceTag };
            const hdr: *const Header = @ptrCast(@alignCast(r));
            if (hdr.tag == .texture2d) {
                const t: *const Texture2D = @ptrCast(@alignCast(r));
                self.rtv_desc = .{ .Format = t.desc.Format, .ViewDimension = 4 }; // TEXTURE2D
                self.dsv_desc = .{ .Format = t.desc.Format, .ViewDimension = 3 }; // TEXTURE2D
                self.srv_desc = .{ .Format = t.desc.Format, .ViewDimension = 4, .u0 = 0, .u1 = t.desc.MipLevels };
                self.uav_desc = .{ .Format = t.desc.Format, .ViewDimension = 4 };
            } else if (hdr.tag == .texture3d) {
                const t3: *const Texture3D = @ptrCast(@alignCast(r));
                self.rtv_desc = .{ .Format = t3.desc.Format, .ViewDimension = 8 }; // TEXTURE3D
                self.srv_desc = .{ .Format = t3.desc.Format, .ViewDimension = 8, .u0 = 0, .u1 = t3.desc.MipLevels };
                self.uav_desc = .{ .Format = t3.desc.Format, .ViewDimension = 8 };
            } else if (hdr.tag == .buffer) {
                self.srv_desc = .{ .Format = .UNKNOWN, .ViewDimension = 1 }; // BUFFER
                self.uav_desc = .{ .Format = .UNKNOWN, .ViewDimension = 1 };
            }
        }
        return self;
    }

    fn fromOpaque(p: *anyopaque) *View {
        return @ptrCast(@alignCast(p));
    }

    fn qi(self_raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        const match = riid.eql(abi.IID.IUnknown) or switch (self.kind) {
            .rtv => riid.eql(abi.IID.ID3D11RenderTargetView),
            .dsv => riid.eql(abi.IID.ID3D11DepthStencilView),
            .srv => riid.eql(abi.IID.ID3D11ShaderResourceView),
            .uav => riid.eql(abi.IID.ID3D11UnorderedAccessView),
        };
        if (match) {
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
            if (self.resource) |u| _ = u.lpVtbl.Release(u);
            std.heap.page_allocator.destroy(self);
        }
        return rem;
    }
    fn getDevice(_: *anyopaque, out: *?*anyopaque) callconv(win_cc) void {
        out.* = null;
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
    fn getResource(self_raw: *anyopaque, out: *?*anyopaque) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        if (self.resource) |u| {
            _ = u.lpVtbl.AddRef(u);
            out.* = u;
        } else {
            out.* = null;
        }
    }
    fn getDesc(self_raw: *anyopaque, out_raw: ?*anyopaque) callconv(win_cc) void {
        const out = out_raw orelse return;
        const self = fromOpaque(self_raw);
        switch (self.kind) {
            .rtv => @as(*d3d.D3D11_RENDER_TARGET_VIEW_DESC, @ptrCast(@alignCast(out))).* = self.rtv_desc,
            .dsv => @as(*d3d.D3D11_DEPTH_STENCIL_VIEW_DESC, @ptrCast(@alignCast(out))).* = self.dsv_desc,
            .srv => @as(*d3d.D3D11_SHADER_RESOURCE_VIEW_DESC, @ptrCast(@alignCast(out))).* = self.srv_desc,
            .uav => @as(*d3d.D3D11_UNORDERED_ACCESS_VIEW_DESC, @ptrCast(@alignCast(out))).* = self.uav_desc,
        }
    }
};

const view_vtbl = ID3D11ViewVtbl{
    .QueryInterface = View.qi,
    .AddRef = View.addRef,
    .Release = View.release,
    .GetDevice = View.getDevice,
    .GetPrivateData = View.getPriv,
    .SetPrivateData = View.setPriv,
    .SetPrivateDataInterface = View.setPrivIface,
    .GetResource = View.getResource,
    .GetDesc = View.getDesc,
};

pub const ShaderKind = enum(u8) { vertex, pixel, compute, geometry, hull, domain };

/// Compiled shader object storing the original DXBC bytecode, BLAKE3 key, compiled SPIR-V 1.6 words, and Vulkan handle.
pub const Shader = extern struct {
    lpVtbl: *const ID3D11DeviceChildVtbl = &shader_vtbl,
    refs: abi.ComRefCount = .{},
    kind: ShaderKind = .vertex,
    blake3_key: [32]u8 = @splat(0),
    bytecode_ptr: ?[*]u8 = null,
    bytecode_len: usize = 0,
    spirv_ptr: ?[*]u32 = null,
    spirv_word_count: usize = 0,
    vk_module: vk.ShaderModule = vk.NULL_HANDLE,

    pub fn create(kind: ShaderKind, bytecode: []const u8) ?*Shader {
        const self = std.heap.page_allocator.create(Shader) catch return null;
        const copy = std.heap.page_allocator.alloc(u8, bytecode.len) catch {
            std.heap.page_allocator.destroy(self);
            return null;
        };
        @memcpy(copy, bytecode);

        // Compile DXBC -> SSA IR -> SPIR-V 1.6 when valid DXBC container bytecode is supplied
        // for vertex, pixel, and compute stages.
        var spv_ptr: ?[*]u32 = null;
        var spv_len: usize = 0;
        const compilable_stage = (kind == .vertex or kind == .pixel or kind == .compute);
        if (compilable_stage and bytecode.len >= 32 and std.mem.eql(u8, bytecode[0..4], "DXBC")) {
            if (shader_compiler.compileDxbcToSpirv(std.heap.page_allocator, bytecode)) |words| {
                spv_ptr = words.ptr;
                spv_len = words.len;
                trace.log("bitters-shader: ok kind={s} len={d} spv_words={d}\n", .{ @tagName(kind), bytecode.len, words.len });
            } else |err| {
                if (trace.enabled()) {
                    var stage_name: []const u8 = "dxbc";
                    if (shader_compiler.dxbc.decodeModule(std.heap.page_allocator, bytecode)) |decoded_val| {
                        var decoded = decoded_val;
                        defer decoded.deinit(std.heap.page_allocator);
                        stage_name = "ir";
                        if (shader_compiler.ir.lowerDxbcToIr(std.heap.page_allocator, &decoded)) |ir_val| {
                            var ir_mod = ir_val;
                            defer ir_mod.deinit(std.heap.page_allocator);
                            stage_name = "opt/spirv";
                        } else |_| {}
                    } else |_| {}
                    trace.log("bitters-shader: compileDxbcToSpirv failed ({s}) stage={s} kind={s} len={d}\n", .{ @errorName(err), stage_name, @tagName(kind), bytecode.len });
                }
            }
        }

        self.* = .{
            .kind = kind,
            .blake3_key = simd_hash.hashBytecodeBlake3(bytecode),
            .bytecode_ptr = copy.ptr,
            .bytecode_len = copy.len,
            .spirv_ptr = spv_ptr,
            .spirv_word_count = spv_len,
        };
        return self;
    }

    pub fn spirvWords(self: *const Shader) []const u32 {
        if (self.spirv_ptr) |p| return p[0..self.spirv_word_count];
        return &.{};
    }

    pub fn bytecodeSlice(self: *const Shader) []const u8 {
        if (self.bytecode_ptr) |p| return p[0..self.bytecode_len];
        return &.{};
    }

    fn fromOpaque(p: *anyopaque) *Shader {
        return @ptrCast(@alignCast(p));
    }
    fn qi(self_raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        const match = riid.eql(abi.IID.IUnknown) or switch (self.kind) {
            .vertex => riid.eql(abi.IID.ID3D11VertexShader),
            .pixel => riid.eql(abi.IID.ID3D11PixelShader),
            .compute => riid.eql(abi.IID.ID3D11ComputeShader),
            .geometry, .hull, .domain => false,
        };
        if (match) {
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
            if (self.spirv_ptr) |p| std.heap.page_allocator.free(p[0..self.spirv_word_count]);
            if (self.bytecode_ptr) |p| std.heap.page_allocator.free(p[0..self.bytecode_len]);
            std.heap.page_allocator.destroy(self);
        }
        return rem;
    }
    fn getDevice(_: *anyopaque, out: *?*anyopaque) callconv(win_cc) void {
        out.* = null;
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
};

const shader_vtbl = ID3D11DeviceChildVtbl{
    .QueryInterface = Shader.qi,
    .AddRef = Shader.addRef,
    .Release = Shader.release,
    .GetDevice = Shader.getDevice,
    .GetPrivateData = Shader.getPriv,
    .SetPrivateData = Shader.setPriv,
    .SetPrivateDataInterface = Shader.setPrivIface,
};

pub const StateKind = enum(u8) { blend, depth_stencil, rasterizer, sampler, input_layout };

pub const ResolvedInputElement = extern struct {
    location: u32 = 0,
    input_slot: u32 = 0,
    format: @import("../dxgi/types.zig").DXGI_FORMAT = .R32G32B32A32_FLOAT,
    byte_offset: u32 = 0,
    instance_step: u32 = 0,
};

/// Immutable D3D11 pipeline state object with precomputed @Vector state-key hash and full descriptor payload.
pub const StateObject = extern struct {
    lpVtbl: *const ID3D11StateObjectVtbl = &state_vtbl,
    refs: abi.ComRefCount = .{},
    kind: StateKind = .rasterizer,
    state_hash: u64 = 0,
    element_count: u32 = 0,
    input_elements: [16]ResolvedInputElement = @splat(.{}),
    blend_desc: d3d.D3D11_BLEND_DESC = .{},
    depth_stencil_desc: d3d.D3D11_DEPTH_STENCIL_DESC = .{},
    rasterizer_desc: d3d.D3D11_RASTERIZER_DESC = .{},
    sampler_desc: d3d.D3D11_SAMPLER_DESC = .{},
    vk_sampler: vk.Sampler = vk.NULL_HANDLE,

    pub fn create(kind: StateKind, state_hash: u64, element_count: u32) ?*StateObject {
        const self = std.heap.page_allocator.create(StateObject) catch return null;
        self.* = .{
            .kind = kind,
            .state_hash = state_hash,
            .element_count = element_count,
        };
        return self;
    }

    pub fn createInputLayout(
        state_hash: u64,
        elems: ?[*]const d3d.D3D11_INPUT_ELEMENT_DESC,
        count: u32,
        sig_bytecode: ?[]const u8,
    ) ?*StateObject {
        const self = create(.input_layout, state_hash, 0) orelse return null;
        var slot_offsets: [16]u32 = @splat(0);

        // Parse ISGN from shader bytecode when supplied so every (SemanticName, SemanticIndex)
        // maps to its exact DXBC input register (`v#` -> Vulkan `location`).
        var parsed_sigs: ?[]shader_compiler.dxbc.SignatureElement = null;
        defer if (parsed_sigs) |s| std.heap.page_allocator.free(s);
        if (sig_bytecode) |bc| {
            if (bc.len >= 32 and std.mem.eql(u8, bc[0..4], "DXBC")) {
                if (shader_compiler.dxbc.DxbcContainer.parse(bc)) |cont| {
                    if (cont.inputSignatureChunk()) |isgn| {
                        if (shader_compiler.dxbc.parseSignatureChunk(std.heap.page_allocator, isgn)) |sigs| {
                            parsed_sigs = sigs;
                        } else |_| {}
                    }
                } else |_| {}
            }
        }

        var out_count: u32 = 0;
        if (elems) |arr| {
            const n = @min(count, 16);
            for (0..n) |i| {
                const e = arr[i];
                const slot = @min(e.InputSlot, 15);
                const off: u32 = if (e.AlignedByteOffset == d3d.D3D11_APPEND_ALIGNED_ELEMENT)
                    slot_offsets[slot]
                else
                    e.AlignedByteOffset;
                const elem_size = d3d.formatBytesPerPixel(e.Format);
                slot_offsets[slot] = off + elem_size;

                var loc: u32 = @intCast(i);
                var matched = true;
                if (parsed_sigs) |sigs| {
                    matched = false;
                    if (e.SemanticName) |sem_c| {
                        const sem_s = std.mem.span(sem_c);
                        for (sigs) |sig| {
                            if (sig.system_value_type != .undefined) continue;
                            if (sig.semantic_index == e.SemanticIndex and std.ascii.eqlIgnoreCase(sig.semantic_name, sem_s)) {
                                loc = sig.register;
                                matched = true;
                                break;
                            }
                        }
                    }
                }
                if (!matched) continue;
                self.input_elements[out_count] = .{
                    .location = loc,
                    .input_slot = slot,
                    .format = e.Format,
                    .byte_offset = off,
                    .instance_step = e.InputSlotClass,
                };
                out_count += 1;
            }
        }
        self.element_count = out_count;
        return self;
    }

    fn fromOpaque(p: *anyopaque) *StateObject {
        return @ptrCast(@alignCast(p));
    }
    fn qi(self_raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        const match = riid.eql(abi.IID.IUnknown) or switch (self.kind) {
            .blend => riid.eql(abi.IID.ID3D11BlendState),
            .depth_stencil => riid.eql(abi.IID.ID3D11DepthStencilState),
            .rasterizer => riid.eql(abi.IID.ID3D11RasterizerState),
            .sampler => riid.eql(abi.IID.ID3D11SamplerState),
            .input_layout => riid.eql(abi.IID.ID3D11InputLayout),
        };
        if (match) {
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
    fn getDevice(_: *anyopaque, out: *?*anyopaque) callconv(win_cc) void {
        out.* = null;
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
    fn getDesc(self_raw: *anyopaque, out_raw: ?*anyopaque) callconv(win_cc) void {
        const out = out_raw orelse return;
        const self = fromOpaque(self_raw);
        switch (self.kind) {
            .blend => @as(*d3d.D3D11_BLEND_DESC, @ptrCast(@alignCast(out))).* = self.blend_desc,
            .depth_stencil => @as(*d3d.D3D11_DEPTH_STENCIL_DESC, @ptrCast(@alignCast(out))).* = self.depth_stencil_desc,
            .rasterizer => @as(*d3d.D3D11_RASTERIZER_DESC, @ptrCast(@alignCast(out))).* = self.rasterizer_desc,
            .sampler => @as(*d3d.D3D11_SAMPLER_DESC, @ptrCast(@alignCast(out))).* = self.sampler_desc,
            .input_layout => {},
        }
    }
};

const state_vtbl = ID3D11StateObjectVtbl{
    .QueryInterface = StateObject.qi,
    .AddRef = StateObject.addRef,
    .Release = StateObject.release,
    .GetDevice = StateObject.getDevice,
    .GetPrivateData = StateObject.getPriv,
    .SetPrivateData = StateObject.setPriv,
    .SetPrivateDataInterface = StateObject.setPrivIface,
    .GetDesc = StateObject.getDesc,
};

pub const D3D11_QUERY_DESC = extern struct {
    Query: u32 = 0, // 0=EVENT, 1=OCCLUSION, 2=TIMESTAMP, 3=TIMESTAMP_DISJOINT, 4=PIPELINE_STATISTICS, 5=OCCLUSION_PREDICATE
    MiscFlags: u32 = 0,
};

pub const ID3D11QueryVtbl = extern struct {
    // IUnknown (0..2)
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    // ID3D11DeviceChild (3..6)
    GetDevice: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) void,
    GetPrivateData: *const fn (*anyopaque, *const abi.Guid, *u32, ?*anyopaque) callconv(win_cc) i32,
    SetPrivateData: *const fn (*anyopaque, *const abi.Guid, u32, ?*const anyopaque) callconv(win_cc) i32,
    SetPrivateDataInterface: *const fn (*anyopaque, *const abi.Guid, ?*const anyopaque) callconv(win_cc) i32,
    // ID3D11Asynchronous (7)
    GetDataSize: *const fn (*anyopaque) callconv(win_cc) u32,
    // ID3D11Query / ID3D11Predicate (8)
    GetDesc: *const fn (*anyopaque, ?*D3D11_QUERY_DESC) callconv(win_cc) void,
};

pub const QueryObject = extern struct {
    vtbl: *const ID3D11QueryVtbl = &query_vtbl,
    refs: abi.ComRefCount = .{},
    desc: D3D11_QUERY_DESC = .{},
    device_raw: ?*anyopaque = null,

    pub fn create(desc: D3D11_QUERY_DESC, device_raw: ?*anyopaque) ?*QueryObject {
        const self = std.heap.page_allocator.create(QueryObject) catch return null;
        self.* = .{
            .desc = desc,
            .device_raw = device_raw,
        };
        return self;
    }

    pub fn fromOpaque(p: *anyopaque) *QueryObject {
        return @ptrCast(@alignCast(p));
    }

    pub fn dataSizeForQuery(query_type: u32) u32 {
        return switch (query_type) {
            0 => 4, // D3D11_QUERY_EVENT (BOOL)
            1 => 8, // D3D11_QUERY_OCCLUSION (UINT64)
            2 => 8, // D3D11_QUERY_TIMESTAMP (UINT64)
            3 => 16, // D3D11_QUERY_TIMESTAMP_DISJOINT (UINT64 Frequency + BOOL Disjoint + pad)
            4 => 88, // D3D11_QUERY_PIPELINE_STATISTICS (11 * UINT64)
            5 => 4, // D3D11_QUERY_OCCLUSION_PREDICATE (BOOL)
            6, 7, 8, 9, 10 => 16, // D3D11_QUERY_SO_STATISTICS* (2 * UINT64)
            11, 12, 13, 14, 15 => 4, // D3D11_QUERY_SO_OVERFLOW_PREDICATE* (BOOL)
            else => 8,
        };
    }

    fn qi(self_raw: *anyopaque, _: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        _ = self.refs.addRef();
        ppv.* = self;
        return HResult.S_OK;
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
        out.* = fromOpaque(self_raw).device_raw;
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
    fn getDataSize(self_raw: *anyopaque) callconv(win_cc) u32 {
        return dataSizeForQuery(fromOpaque(self_raw).desc.Query);
    }
    fn getDesc(self_raw: *anyopaque, out: ?*D3D11_QUERY_DESC) callconv(win_cc) void {
        if (out) |o| o.* = fromOpaque(self_raw).desc;
    }
};

const query_vtbl = ID3D11QueryVtbl{
    .QueryInterface = QueryObject.qi,
    .AddRef = QueryObject.addRef,
    .Release = QueryObject.release,
    .GetDevice = QueryObject.getDevice,
    .GetPrivateData = QueryObject.getPriv,
    .SetPrivateData = QueryObject.setPriv,
    .SetPrivateDataInterface = QueryObject.setPrivIface,
    .GetDataSize = QueryObject.getDataSize,
    .GetDesc = QueryObject.getDesc,
};
