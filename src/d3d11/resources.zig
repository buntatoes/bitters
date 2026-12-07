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

// Every COM vtable slot here must match Microsoft's sacred byte order down to the fucking molecule, or the first QueryInterface call jumps straight into a woodchipper.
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

pub const ID3D11Texture1DVtbl = extern struct {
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
    // ID3D11Texture1D (10)
    GetDesc: *const fn (*anyopaque, *d3d.D3D11_TEXTURE1D_DESC) callconv(win_cc) void,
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

    abi.assertVtableCount(ID3D11Texture1DVtbl, 11);
    abi.assertVtableSlot(ID3D11Texture1DVtbl, "GetType", 7);
    abi.assertVtableSlot(ID3D11Texture1DVtbl, "GetDesc", 10);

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
pub var g_tex_release_hook: ?*const fn (*Texture2D) void = null;
pub var g_tex3d_release_hook: ?*const fn (*Texture3D) void = null;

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
    rb_epoch: u64 = 0,
    rb_pending: bool = false,
    data_ptr: ?[*]u8 = null,
    data_len: usize = 0,

    pub fn create(desc: d3d.D3D11_BUFFER_DESC, init_data: ?*const d3d.D3D11_SUBRESOURCE_DATA) ?*Buffer {
        const self = abi.heapAllocator().create(Buffer) catch return null;
        const size: usize = @max(desc.ByteWidth, 1);
        const mem = abi.heapAllocator().alloc(u8, size) catch {
            abi.heapAllocator().destroy(self);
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
            if (self.data_ptr) |p| abi.heapAllocator().free(p[0..self.data_len]);
            abi.heapAllocator().destroy(self);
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

pub fn computeFullMipLevels(w: u32, h: u32, d: u32) u32 {
    var dim: u32 = @max(@max(w, h), d);
    if (dim <= 1) return 1;
    var mips: u32 = 1;
    while (dim > 1) : (dim >>= 1) {
        mips += 1;
    }
    return mips;
}

pub fn mipDim(dim: u32, mip: u32) u32 {
    if (mip >= 32) return 1;
    return @max(dim >> @intCast(mip), 1);
}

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
    vk_usage: u32 = 0,
    vk_layout: vk.ImageLayout = .undefined,
    vk_mip_levels: u32 = 1,
    vk_array_layers: u32 = 1,
    data_ptr: ?[*]u8 = null,
    data_len: usize = 0,
    pending_clear: bool = false,
    pending_stencil_clear: bool = false,
    clear_color: [4]f32 = .{ 0, 0, 0, 1 },
    clear_depth: f32 = 1.0,
    clear_stencil: u8 = 0,
    has_stencil: bool = false,
    has_contents: bool = false,
    has_all_subresources: bool = false,
    gpu_dirty: bool = false,
    cpu_stale: bool = false,
    owner_gpu_id: u32 = 0,
    rb_buf: vk.Buffer = vk.NULL_HANDLE,
    rb_mem: vk.DeviceMemory = vk.NULL_HANDLE,
    rb_mapped: ?*anyopaque = null,
    rb_bytes: u64 = 0,
    rb_chunk_id: u32 = 0,
    rb_alloc_offset: u64 = 0,
    rb_alloc_size: u64 = 0,
    rb_copy_pitch: u32 = 0,
    rb_copy_rows: u32 = 0,
    rb_epoch: u64 = 0,
    rb_pending: bool = false,
    is_1d: bool = false,
    min_lod: f32 = 0.0,
    min_lod_gen: u32 = 0,

    pub fn create1D(desc1d: d3d.D3D11_TEXTURE1D_DESC, init_data: ?*const d3d.D3D11_SUBRESOURCE_DATA) ?*Texture2D {
        const desc2d = d3d.D3D11_TEXTURE2D_DESC{
            .Width = desc1d.Width,
            .Height = 1,
            .MipLevels = desc1d.MipLevels,
            .ArraySize = desc1d.ArraySize,
            .Format = desc1d.Format,
            .SampleDesc = .{ .Count = 1, .Quality = 0 },
            .Usage = desc1d.Usage,
            .BindFlags = desc1d.BindFlags,
            .CPUAccessFlags = desc1d.CPUAccessFlags,
            .MiscFlags = desc1d.MiscFlags,
        };
        const self = create(desc2d, init_data) orelse return null;
        self.lpVtbl = @ptrCast(&tex1d_vtbl);
        self.is_1d = true;
        return self;
    }

    pub fn create(desc_in: d3d.D3D11_TEXTURE2D_DESC, init_data: ?*const d3d.D3D11_SUBRESOURCE_DATA) ?*Texture2D {
        const self = abi.heapAllocator().create(Texture2D) catch return null;
        var desc = desc_in;
        if (desc.Width == 0) desc.Width = 1;
        if (desc.Height == 0) desc.Height = 1;
        if (desc.ArraySize == 0) desc.ArraySize = 1;
        const max_mips = if (desc.SampleDesc.Count > 1) 1 else computeFullMipLevels(desc.Width, desc.Height, 1);
        if (desc.MipLevels == 0) {
            desc.MipLevels = max_mips;
        } else if (desc.MipLevels > max_mips) {
            desc.MipLevels = max_mips;
        }

        const layout0 = d3d.formatRowPitchAndRows(desc.Format, desc.Width, desc.Height);
        const pitch0: usize = layout0.row_pitch;
        const rows0: usize = layout0.row_count;
        const size0: usize = @max(pitch0 * rows0, 1);

        var total_size: usize = size0;
        var pack_all = false;
        if (init_data != null and (desc.MipLevels > 1 or desc.ArraySize > 1)) {
            var acc: usize = 0;
            var overflow = false;
            for (0..desc.ArraySize) |_| {
                for (0..desc.MipLevels) |m| {
                    const mw = mipDim(desc.Width, @intCast(m));
                    const mh = mipDim(desc.Height, @intCast(m));
                    const ml = d3d.formatRowPitchAndRows(desc.Format, mw, mh);
                    const sub_bytes = @max(ml.row_pitch * ml.row_count, 1);
                    const aligned_off = std.mem.alignForward(usize, acc, 16);
                    if (aligned_off + sub_bytes > 128 * 1024 * 1024) {
                        overflow = true;
                        break;
                    }
                    acc = aligned_off + sub_bytes;
                }
                if (overflow) break;
            }
            if (!overflow and acc > 0) {
                total_size = acc;
                pack_all = true;
            }
        }

        const mem = abi.heapAllocator().alloc(u8, total_size) catch {
            abi.heapAllocator().destroy(self);
            return null;
        };
        @memset(mem, 0);

        if (init_data) |id_first| {
            if (pack_all) {
                const init_arr: [*]const d3d.D3D11_SUBRESOURCE_DATA = @ptrCast(id_first);
                var acc: usize = 0;
                for (0..desc.ArraySize) |slice_i| {
                    for (0..desc.MipLevels) |mip_i| {
                        const mw = mipDim(desc.Width, @intCast(mip_i));
                        const mh = mipDim(desc.Height, @intCast(mip_i));
                        const ml = d3d.formatRowPitchAndRows(desc.Format, mw, mh);
                        const sub_bytes = @max(ml.row_pitch * ml.row_count, 1);
                        const off = std.mem.alignForward(usize, acc, 16);
                        const sub_idx = slice_i * desc.MipLevels + mip_i;
                        const sd = init_arr[sub_idx];
                        if (sd.pSysMem) |src_ptr| {
                            const src: [*]const u8 = @ptrCast(src_ptr);
                            const src_pitch: usize = if (sd.SysMemPitch > 0) sd.SysMemPitch else ml.row_pitch;
                            const copy_w = @min(ml.row_pitch, src_pitch);
                            for (0..ml.row_count) |y| {
                                @memcpy(mem[off + y * ml.row_pitch ..][0..copy_w], src[y * src_pitch ..][0..copy_w]);
                            }
                        }
                        acc = off + sub_bytes;
                    }
                }
            } else if (id_first.pSysMem) |src_ptr| {
                const src: [*]const u8 = @ptrCast(src_ptr);
                const src_pitch: usize = if (id_first.SysMemPitch > 0) id_first.SysMemPitch else pitch0;
                const copy_w = @min(pitch0, src_pitch);
                for (0..rows0) |y| {
                    @memcpy(mem[y * pitch0 ..][0..copy_w], src[y * src_pitch ..][0..copy_w]);
                }
            }
        }

        self.* = .{
            .desc = desc,
            .row_pitch = @intCast(pitch0),
            .data_ptr = mem.ptr,
            .data_len = mem.len,
            .has_contents = init_data != null,
            .has_all_subresources = pack_all,
            .gpu_dirty = init_data != null,
            .vk_mip_levels = desc.MipLevels,
            .vk_array_layers = desc.ArraySize,
        };
        return self;
    }

    pub fn slice(self: *Texture2D) []u8 {
        if (self.data_ptr) |p| return p[0..self.data_len];
        return &.{};
    }

    pub const SubresourceInfo = struct {
        offset: usize,
        row_pitch: u32,
        row_count: u32,
        byte_len: usize,
        width: u32,
        height: u32,
        mip: u32,
        array_slice: u32,
    };

    /// Ensures packed CPU backing storage exists for every (array_slice, mip) subresource.
    pub fn ensureSubresourceBacking(self: *Texture2D) bool {
        if (self.has_all_subresources) return true;
        const mips = @max(self.desc.MipLevels, 1);
        const slices = @max(self.desc.ArraySize, 1);
        if (mips == 1 and slices == 1) return true;
        var acc: usize = 0;
        for (0..slices) |_| {
            for (0..mips) |m| {
                const mw = mipDim(self.desc.Width, @intCast(m));
                const mh = mipDim(self.desc.Height, @intCast(m));
                const ml = d3d.formatRowPitchAndRows(self.desc.Format, mw, mh);
                const sub_bytes = @max(ml.row_pitch * ml.row_count, 1);
                const aligned_off = std.mem.alignForward(usize, acc, 16);
                if (aligned_off + sub_bytes > 256 * 1024 * 1024) return false;
                acc = aligned_off + sub_bytes;
            }
        }
        if (acc == 0) return false;
        const new_mem = abi.heapAllocator().alloc(u8, acc) catch return false;
        @memset(new_mem, 0);
        if (self.data_ptr) |old_p| {
            const copy_n = @min(self.data_len, new_mem.len);
            if (copy_n > 0) @memcpy(new_mem[0..copy_n], old_p[0..copy_n]);
            abi.heapAllocator().free(old_p[0..self.data_len]);
        }
        self.data_ptr = new_mem.ptr;
        self.data_len = new_mem.len;
        self.has_all_subresources = true;
        return true;
    }

    /// Computes byte offset and surface layout for D3D11 subresource index `sub = array_slice * MipLevels + mip`.
    pub fn subresourceInfo(self: *const Texture2D, sub: u32) ?SubresourceInfo {
        const mips = @max(self.desc.MipLevels, 1);
        const slices = @max(self.desc.ArraySize, 1);
        const mip = sub % mips;
        const slice_i = sub / mips;
        if (slice_i >= slices) return null;
        if (sub == 0) {
            const l0 = d3d.formatRowPitchAndRows(self.desc.Format, self.desc.Width, self.desc.Height);
            const sz = @max(l0.row_pitch * l0.row_count, 1);
            return .{
                .offset = 0,
                .row_pitch = @intCast(l0.row_pitch),
                .row_count = @intCast(l0.row_count),
                .byte_len = sz,
                .width = self.desc.Width,
                .height = self.desc.Height,
                .mip = 0,
                .array_slice = 0,
            };
        }
        if (!self.has_all_subresources) return null;
        var acc: usize = 0;
        for (0..slices) |si| {
            for (0..mips) |mi| {
                const mw = mipDim(self.desc.Width, @intCast(mi));
                const mh = mipDim(self.desc.Height, @intCast(mi));
                const ml = d3d.formatRowPitchAndRows(self.desc.Format, mw, mh);
                const sub_bytes = @max(ml.row_pitch * ml.row_count, 1);
                const off = std.mem.alignForward(usize, acc, 16);
                if (si == slice_i and mi == mip) {
                    if (off + sub_bytes > self.data_len) return null;
                    return .{
                        .offset = off,
                        .row_pitch = @intCast(ml.row_pitch),
                        .row_count = @intCast(ml.row_count),
                        .byte_len = sub_bytes,
                        .width = mw,
                        .height = mh,
                        .mip = @intCast(mi),
                        .array_slice = @intCast(si),
                    };
                }
                acc = off + sub_bytes;
            }
        }
        return null;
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
            if (g_tex_release_hook) |hook| hook(self);
            if (self.data_ptr) |p| abi.heapAllocator().free(p[0..self.data_len]);
            abi.heapAllocator().destroy(self);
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

    fn qi1d(self_raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (riid.eql(abi.IID.IUnknown) or riid.eql(abi.IID.ID3D11Resource) or riid.eql(abi.IID.ID3D11Texture1D)) {
            _ = self.refs.addRef();
            ppv.* = self;
            return HResult.S_OK;
        }
        ppv.* = null;
        return HResult.E_NOINTERFACE;
    }
    fn getType1d(_: *anyopaque, out: *d3d.D3D11_RESOURCE_DIMENSION) callconv(win_cc) void {
        out.* = .TEXTURE1D;
    }
    fn getDesc1d(self_raw: *anyopaque, out: *d3d.D3D11_TEXTURE1D_DESC) callconv(win_cc) void {
        const d = fromOpaque(self_raw).desc;
        out.* = .{
            .Width = d.Width,
            .MipLevels = d.MipLevels,
            .ArraySize = d.ArraySize,
            .Format = d.Format,
            .Usage = d.Usage,
            .BindFlags = d.BindFlags,
            .CPUAccessFlags = d.CPUAccessFlags,
            .MiscFlags = d.MiscFlags,
        };
    }
};

const tex1d_vtbl = ID3D11Texture1DVtbl{
    .QueryInterface = Texture2D.qi1d,
    .AddRef = Texture2D.addRef,
    .Release = Texture2D.release,
    .GetDevice = Texture2D.getDevice,
    .GetPrivateData = Texture2D.getPriv,
    .SetPrivateData = Texture2D.setPriv,
    .SetPrivateDataInterface = Texture2D.setPrivIface,
    .GetType = Texture2D.getType1d,
    .SetEvictionPriority = Texture2D.setEvict,
    .GetEvictionPriority = Texture2D.getEvict,
    .GetDesc = Texture2D.getDesc1d,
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
    vk_image: vk.Image = vk.NULL_HANDLE,
    vk_mem: vk.DeviceMemory = vk.NULL_HANDLE,
    vk_chunk_id: u32 = 0,
    vk_alloc_offset: u64 = 0,
    vk_alloc_size: u64 = 0,
    owner_gpu_id: u32 = 0,
    vk_view: vk.ImageView = vk.NULL_HANDLE,
    vk_fmt: vk.Format = .undefined,
    vk_usage: u32 = 0,
    vk_layout: vk.ImageLayout = .undefined,
    vk_mip_levels: u32 = 1,
    has_contents: bool = false,
    gpu_dirty: bool = false,
    cpu_stale: bool = false,
    min_lod: f32 = 0.0,
    min_lod_gen: u32 = 0,
    data_ptr: ?[*]u8 = null,
    data_len: usize = 0,

    pub fn create(desc_in: d3d.D3D11_TEXTURE3D_DESC, init_data: ?*const d3d.D3D11_SUBRESOURCE_DATA) ?*Texture3D {
        const self = abi.heapAllocator().create(Texture3D) catch return null;
        var desc = desc_in;
        if (desc.Width == 0) desc.Width = 1;
        if (desc.Height == 0) desc.Height = 1;
        if (desc.Depth == 0) desc.Depth = 1;
        const max_mips = computeFullMipLevels(desc.Width, desc.Height, desc.Depth);
        if (desc.MipLevels == 0) {
            desc.MipLevels = max_mips;
        } else if (desc.MipLevels > max_mips) {
            desc.MipLevels = max_mips;
        }

        const layout = d3d.formatRowPitchAndRows(desc.Format, desc.Width, desc.Height);
        const pitch: usize = layout.row_pitch;
        const rows: usize = layout.row_count;
        const slice_bytes: usize = pitch * rows;
        const total_size: usize = @max(slice_bytes * desc.Depth, 1);
        const mem = abi.heapAllocator().alloc(u8, total_size) catch {
            abi.heapAllocator().destroy(self);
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
            .has_contents = init_data != null,
            .gpu_dirty = init_data != null,
            .vk_mip_levels = desc.MipLevels,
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
            if (g_tex3d_release_hook) |hook| hook(self);
            if (self.data_ptr) |p| abi.heapAllocator().free(p[0..self.data_len]);
            abi.heapAllocator().destroy(self);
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
    vk_view_min_lod_gen: u32 = 0,
    vk_view_alt: vk.ImageView = vk.NULL_HANDLE,
    vk_view_alt_type: u32 = 0,
    vk_view_alt_fmt: vk.Format = .undefined,
    vk_view_alt_min_lod_gen: u32 = 0,
    vk_buf_view: vk.BufferView = vk.NULL_HANDLE,
    vk_buf_view_buf: vk.Buffer = vk.NULL_HANDLE,
    vk_buf_view_off: u64 = 0,
    vk_buf_view_range: u64 = 0,
    vk_buf_view_fmt: vk.Format = .undefined,
    counter_buf: ?*Buffer = null,

    pub fn ensureCounterBuffer(self: *View) ?*Buffer {
        if (self.counter_buf) |cb| return cb;
        const b = Buffer.create(.{
            .ByteWidth = 16,
            .Usage = .DEFAULT,
            .BindFlags = d3d.D3D11_BIND_FLAG.UNORDERED_ACCESS | d3d.D3D11_BIND_FLAG.SHADER_RESOURCE,
            .StructureByteStride = 4,
        }, null) orelse return null;
        self.counter_buf = b;
        return b;
    }

    pub fn create(kind: ViewKind, resource_raw: ?*anyopaque) ?*View {
        const self = abi.heapAllocator().create(View) catch return null;
        const res: ?*abi.IUnknown = if (resource_raw) |r| @ptrCast(@alignCast(r)) else null;
        if (res) |u| _ = u.lpVtbl.AddRef(u);
        self.* = .{ .kind = kind, .resource = res };
        // Populate sensible defaults from underlying resource when caller passes pDesc == null.
        if (resource_raw) |r| {
            const Header = extern struct { lpVtbl: usize, tag: ResourceTag };
            const hdr: *const Header = @ptrCast(@alignCast(r));
            if (hdr.tag == .texture2d) {
                const t: *const Texture2D = @ptrCast(@alignCast(r));
                const is_array = t.desc.ArraySize > 1;
                if (t.is_1d) {
                    self.rtv_desc = if (is_array)
                        .{ .Format = t.desc.Format, .ViewDimension = 3, .u0 = 0, .u1 = 0, .u2 = t.desc.ArraySize }
                    else
                        .{ .Format = t.desc.Format, .ViewDimension = 2, .u0 = 0 };
                    self.dsv_desc = if (is_array)
                        .{ .Format = t.desc.Format, .ViewDimension = 2, .u0 = 0, .u1 = 0, .u2 = t.desc.ArraySize }
                    else
                        .{ .Format = t.desc.Format, .ViewDimension = 1, .u0 = 0 };
                    self.srv_desc = if (is_array)
                        .{ .Format = t.desc.Format, .ViewDimension = 3, .u0 = 0, .u1 = t.desc.MipLevels, .u2 = 0, .u3 = t.desc.ArraySize }
                    else
                        .{ .Format = t.desc.Format, .ViewDimension = 2, .u0 = 0, .u1 = t.desc.MipLevels };
                    self.uav_desc = if (is_array)
                        .{ .Format = t.desc.Format, .ViewDimension = 3, .u0 = 0, .u1 = 0, .u2 = t.desc.ArraySize }
                    else
                        .{ .Format = t.desc.Format, .ViewDimension = 2, .u0 = 0 };
                } else {
                    const is_cube = (t.desc.MiscFlags & 0x4) != 0 and t.desc.ArraySize >= 6;
                    self.rtv_desc = if (is_array)
                        .{ .Format = t.desc.Format, .ViewDimension = 5, .u0 = 0, .u1 = 0, .u2 = t.desc.ArraySize }
                    else
                        .{ .Format = t.desc.Format, .ViewDimension = 4, .u0 = 0 };
                    self.dsv_desc = if (is_array)
                        .{ .Format = t.desc.Format, .ViewDimension = 4, .u0 = 0, .u1 = 0, .u2 = t.desc.ArraySize }
                    else
                        .{ .Format = t.desc.Format, .ViewDimension = 3, .u0 = 0 };
                    self.srv_desc = if (is_cube and t.desc.ArraySize > 6)
                        .{ .Format = t.desc.Format, .ViewDimension = 10, .u0 = 0, .u1 = t.desc.MipLevels, .u2 = 0, .u3 = t.desc.ArraySize / 6 }
                    else if (is_cube)
                        .{ .Format = t.desc.Format, .ViewDimension = 9, .u0 = 0, .u1 = t.desc.MipLevels }
                    else if (is_array)
                        .{ .Format = t.desc.Format, .ViewDimension = 5, .u0 = 0, .u1 = t.desc.MipLevels, .u2 = 0, .u3 = t.desc.ArraySize }
                    else
                        .{ .Format = t.desc.Format, .ViewDimension = 4, .u0 = 0, .u1 = t.desc.MipLevels };
                    self.uav_desc = if (is_array)
                        .{ .Format = t.desc.Format, .ViewDimension = 5, .u0 = 0, .u1 = 0, .u2 = t.desc.ArraySize }
                    else
                        .{ .Format = t.desc.Format, .ViewDimension = 4, .u0 = 0 };
                }
            } else if (hdr.tag == .texture3d) {
                const t3: *const Texture3D = @ptrCast(@alignCast(r));
                self.rtv_desc = .{ .Format = t3.desc.Format, .ViewDimension = 8, .u0 = 0, .u1 = 0, .u2 = t3.desc.Depth };
                self.srv_desc = .{ .Format = t3.desc.Format, .ViewDimension = 8, .u0 = 0, .u1 = t3.desc.MipLevels };
                self.uav_desc = .{ .Format = t3.desc.Format, .ViewDimension = 8, .u0 = 0, .u1 = 0, .u2 = t3.desc.Depth };
            } else if (hdr.tag == .buffer) {
                self.srv_desc = .{ .Format = .UNKNOWN, .ViewDimension = 1 }; // BUFFER
                self.uav_desc = .{ .Format = .UNKNOWN, .ViewDimension = 1 };
            }
        }
        return self;
    }

    /// Resolves `DXGI_FORMAT_UNKNOWN` and `-1` (`0xFFFF_FFFF`) mip/slice counts against
    /// the underlying resource per Microsoft Direct3D 11 view creation rules so `GetDesc`
    /// returns concrete resolved values.
    pub fn normalizeDesc(self: *View) void {
        const res_unk = self.resource orelse return;
        const Header = extern struct { lpVtbl: usize, tag: ResourceTag };
        const hdr: *const Header = @ptrCast(@alignCast(res_unk));
        if (hdr.tag != .texture2d and hdr.tag != .texture3d) return;

        var res_fmt = self.srv_desc.Format;
        var res_mips: u32 = 1;
        var res_slices: u32 = 1;
        var res_depth: u32 = 1;
        if (hdr.tag == .texture2d) {
            const t: *const Texture2D = @ptrCast(@alignCast(res_unk));
            res_fmt = t.desc.Format;
            res_mips = @max(t.desc.MipLevels, 1);
            res_slices = @max(t.desc.ArraySize, 1);
        } else {
            const t3: *const Texture3D = @ptrCast(@alignCast(res_unk));
            res_fmt = t3.desc.Format;
            res_mips = @max(t3.desc.MipLevels, 1);
            res_depth = @max(t3.desc.Depth, 1);
        }

        switch (self.kind) {
            .srv => {
                if (self.srv_desc.Format == .UNKNOWN) self.srv_desc.Format = res_fmt;
                switch (self.srv_desc.ViewDimension) {
                    2, 4, 8, 9 => { // TEXTURE1D, TEXTURE2D, TEXTURE3D, TEXTURECUBE
                        if (self.srv_desc.u1 == 0xFFFF_FFFF) {
                            self.srv_desc.u1 = @max(res_mips -| self.srv_desc.u0, 1);
                        }
                    },
                    3, 5 => { // TEXTURE1DARRAY, TEXTURE2DARRAY
                        if (self.srv_desc.u1 == 0xFFFF_FFFF) {
                            self.srv_desc.u1 = @max(res_mips -| self.srv_desc.u0, 1);
                        }
                        if (self.srv_desc.u3 == 0xFFFF_FFFF) {
                            self.srv_desc.u3 = @max(res_slices -| self.srv_desc.u2, 1);
                        }
                    },
                    7 => { // TEXTURE2DMSARRAY
                        if (self.srv_desc.u1 == 0xFFFF_FFFF) {
                            self.srv_desc.u1 = @max(res_slices -| self.srv_desc.u0, 1);
                        }
                    },
                    10 => { // TEXTURECUBEARRAY
                        if (self.srv_desc.u1 == 0xFFFF_FFFF) {
                            self.srv_desc.u1 = @max(res_mips -| self.srv_desc.u0, 1);
                        }
                        if (self.srv_desc.u3 == 0xFFFF_FFFF) {
                            self.srv_desc.u3 = @max((res_slices -| self.srv_desc.u2) / 6, 1);
                        }
                    },
                    else => {},
                }
            },
            .rtv => {
                if (self.rtv_desc.Format == .UNKNOWN) self.rtv_desc.Format = res_fmt;
                switch (self.rtv_desc.ViewDimension) {
                    3, 5 => { // TEXTURE1DARRAY, TEXTURE2DARRAY
                        if (self.rtv_desc.u2 == 0xFFFF_FFFF) {
                            self.rtv_desc.u2 = @max(res_slices -| self.rtv_desc.u1, 1);
                        }
                    },
                    7 => { // TEXTURE2DMSARRAY
                        if (self.rtv_desc.u1 == 0xFFFF_FFFF) {
                            self.rtv_desc.u1 = @max(res_slices -| self.rtv_desc.u0, 1);
                        }
                    },
                    8 => { // TEXTURE3D
                        if (self.rtv_desc.u2 == 0xFFFF_FFFF) {
                            self.rtv_desc.u2 = @max(mipDim(res_depth, self.rtv_desc.u0) -| self.rtv_desc.u1, 1);
                        }
                    },
                    else => {},
                }
            },
            .uav => {
                if (self.uav_desc.Format == .UNKNOWN) self.uav_desc.Format = res_fmt;
                switch (self.uav_desc.ViewDimension) {
                    3, 5 => { // TEXTURE1DARRAY, TEXTURE2DARRAY
                        if (self.uav_desc.u2 == 0xFFFF_FFFF) {
                            self.uav_desc.u2 = @max(res_slices -| self.uav_desc.u1, 1);
                        }
                    },
                    8 => { // TEXTURE3D
                        if (self.uav_desc.u2 == 0xFFFF_FFFF) {
                            self.uav_desc.u2 = @max(mipDim(res_depth, self.uav_desc.u0) -| self.uav_desc.u1, 1);
                        }
                    },
                    else => {},
                }
            },
            .dsv => {
                if (self.dsv_desc.Format == .UNKNOWN) self.dsv_desc.Format = res_fmt;
                switch (self.dsv_desc.ViewDimension) {
                    2, 4 => { // TEXTURE1DARRAY, TEXTURE2DARRAY
                        if (self.dsv_desc.u2 == 0xFFFF_FFFF) {
                            self.dsv_desc.u2 = @max(res_slices -| self.dsv_desc.u1, 1);
                        }
                    },
                    6 => { // TEXTURE2DMSARRAY
                        if (self.dsv_desc.u1 == 0xFFFF_FFFF) {
                            self.dsv_desc.u1 = @max(res_slices -| self.dsv_desc.u0, 1);
                        }
                    },
                    else => {},
                }
            },
        }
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
            if (self.counter_buf) |cb| _ = Buffer.release(cb);
            if (self.resource) |u| _ = u.lpVtbl.Release(u);
            abi.heapAllocator().destroy(self);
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

var g_spv_dump_seq: std.atomic.Value(u32) = std.atomic.Value(u32).init(0);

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
    bindings_ptr: ?[*]shader_compiler.BindingReflection = null,
    bindings_len: usize = 0,
    vk_module: vk.ShaderModule = vk.NULL_HANDLE,

    const ShaderCacheKey = struct {
        kind: ShaderKind,
        blake3: [32]u8,
    };
    const CachedSpirv = struct {
        words: []u32,
        bindings: []shader_compiler.BindingReflection,
    };
    const MAX_SHADER_CACHE_ENTRIES: usize = 4096;
    var g_shader_cache_lock = std.atomic.Value(u8).init(0);
    var g_shader_cache: std.AutoHashMapUnmanaged(ShaderCacheKey, CachedSpirv) = .{};
    var g_shader_cache_hits = std.atomic.Value(u32).init(0);

    pub fn shaderCacheHits() u32 {
        return g_shader_cache_hits.load(.monotonic);
    }

    fn lockShaderCache() void {
        while (g_shader_cache_lock.cmpxchgWeak(0, 1, .acquire, .monotonic) != null) {
            std.atomic.spinLoopHint();
        }
    }

    fn unlockShaderCache() void {
        g_shader_cache_lock.store(0, .release);
    }

    pub fn create(kind: ShaderKind, bytecode: []const u8) ?*Shader {
        const self = abi.heapAllocator().create(Shader) catch return null;
        const copy = abi.heapAllocator().alloc(u8, bytecode.len) catch {
            abi.heapAllocator().destroy(self);
            return null;
        };
        @memcpy(copy, bytecode);

        const blake3_key = simd_hash.hashBytecodeBlake3(bytecode);

        // Compile DXBC -> SSA IR -> SPIR-V 1.6 when valid DXBC container bytecode is supplied
        // for vertex, pixel, compute, and geometry stages. Reuse cached SPIR-V by BLAKE3 digest.
        var spv_ptr: ?[*]u32 = null;
        var spv_len: usize = 0;
        var refl_ptr: ?[*]shader_compiler.BindingReflection = null;
        var refl_len: usize = 0;
        const compilable_stage = (kind == .vertex or kind == .pixel or kind == .compute or kind == .geometry);
        if (compilable_stage and bytecode.len >= 32 and std.mem.eql(u8, bytecode[0..4], "DXBC")) {
            const cache_key = ShaderCacheKey{ .kind = kind, .blake3 = blake3_key };
            var cache_hit = false;
            lockShaderCache();
            if (g_shader_cache.get(cache_key)) |hit| {
                if (abi.heapAllocator().dupe(u32, hit.words)) |dup_words| {
                    if (hit.bindings.len > 0) {
                        if (abi.heapAllocator().dupe(shader_compiler.BindingReflection, hit.bindings)) |dup_b| {
                            spv_ptr = dup_words.ptr;
                            spv_len = dup_words.len;
                            refl_ptr = dup_b.ptr;
                            refl_len = dup_b.len;
                            cache_hit = true;
                        } else |_| {
                            abi.heapAllocator().free(dup_words);
                        }
                    } else {
                        spv_ptr = dup_words.ptr;
                        spv_len = dup_words.len;
                        cache_hit = true;
                    }
                } else |_| {}
            }
            unlockShaderCache();

            if (cache_hit) {
                _ = g_shader_cache_hits.fetchAdd(1, .monotonic);
            } else if (shader_compiler.compileDxbcWithReflection(abi.heapAllocator(), bytecode, .{})) |compiled| {
                spv_ptr = compiled.words.ptr;
                spv_len = compiled.words.len;
                refl_ptr = if (compiled.bindings.len > 0) compiled.bindings.ptr else null;
                refl_len = compiled.bindings.len;
                lockShaderCache();
                if (g_shader_cache.count() < MAX_SHADER_CACHE_ENTRIES and !g_shader_cache.contains(cache_key)) {
                    if (abi.heapAllocator().dupe(u32, compiled.words)) |cw| {
                        const cb: []shader_compiler.BindingReflection = if (compiled.bindings.len > 0)
                            abi.heapAllocator().dupe(shader_compiler.BindingReflection, compiled.bindings) catch &.{}
                        else
                            &.{};
                        if (compiled.bindings.len == 0 or cb.len == compiled.bindings.len) {
                            g_shader_cache.put(abi.heapAllocator(), cache_key, .{ .words = cw, .bindings = cb }) catch {
                                abi.heapAllocator().free(cw);
                                if (cb.len > 0) abi.heapAllocator().free(cb);
                            };
                        } else {
                            abi.heapAllocator().free(cw);
                        }
                    } else |_| {}
                }
                unlockShaderCache();
                if (trace.dumpSpvDir()) |dir| {
                    const seq = g_spv_dump_seq.fetchAdd(1, .monotonic);
                    var spv_path: [320]u8 = undefined;
                    if (std.fmt.bufPrint(spv_path[0 .. spv_path.len - 1], "{s}/{d:0>4}_{s}.spv", .{ dir, seq, @tagName(kind) })) |s| {
                        spv_path[s.len] = 0;
                        trace.writeFileBytes(@ptrCast(&spv_path), &.{}, std.mem.sliceAsBytes(compiled.words));
                    } else |_| {}
                    var dxbc_path: [320]u8 = undefined;
                    if (std.fmt.bufPrint(dxbc_path[0 .. dxbc_path.len - 1], "{s}/{d:0>4}_{s}.dxbc", .{ dir, seq, @tagName(kind) })) |s| {
                        dxbc_path[s.len] = 0;
                        trace.writeFileBytes(@ptrCast(&dxbc_path), &.{}, bytecode);
                    } else |_| {}
                }
                trace.log("bitters-shader: ok kind={s} len={d} spv_words={d}\n", .{ @tagName(kind), bytecode.len, compiled.words.len });
            } else |err| {
                if (trace.enabled()) {
                    var stage_name: []const u8 = "dxbc";
                    if (shader_compiler.dxbc.decodeModule(abi.heapAllocator(), bytecode)) |decoded_val| {
                        var decoded = decoded_val;
                        defer decoded.deinit(abi.heapAllocator());
                        stage_name = "ir";
                        if (shader_compiler.ir.lowerDxbcToIr(abi.heapAllocator(), &decoded)) |ir_val| {
                            var ir_mod = ir_val;
                            defer ir_mod.deinit(abi.heapAllocator());
                            stage_name = "opt/spirv";
                        } else |_| {}
                    } else |_| {}
                    const diag = shader_compiler.dxbc.last_diag;
                    trace.log("bitters-shader: compileDxbcToSpirv failed ({s}) stage={s} kind={s} len={d} op={d} optype={d} repr={d} nc={d}\n", .{
                        @errorName(err), stage_name, @tagName(kind), bytecode.len, diag.opcode, diag.operand_type, diag.index_repr, diag.num_components,
                    });
                }
            }
        }

        self.* = .{
            .kind = kind,
            .blake3_key = blake3_key,
            .bytecode_ptr = copy.ptr,
            .bytecode_len = copy.len,
            .spirv_ptr = spv_ptr,
            .spirv_word_count = spv_len,
            .bindings_ptr = refl_ptr,
            .bindings_len = refl_len,
        };
        return self;
    }

    pub fn bindings(self: *const Shader) []const shader_compiler.BindingReflection {
        if (self.bindings_ptr) |p| return p[0..self.bindings_len];
        return &.{};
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
            .geometry => riid.eql(abi.IID.ID3D11GeometryShader),
            .hull, .domain => false,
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
            if (self.spirv_ptr) |p| abi.heapAllocator().free(p[0..self.spirv_word_count]);
            if (self.bindings_ptr) |p| abi.heapAllocator().free(p[0..self.bindings_len]);
            if (self.bytecode_ptr) |p| abi.heapAllocator().free(p[0..self.bytecode_len]);
            abi.heapAllocator().destroy(self);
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
    step_rate: u32 = 0,
};

/// Immutable D3D11 pipeline state object with precomputed @Vector state-key hash and full descriptor payload.
pub const StateObject = extern struct {
    lpVtbl: *const ID3D11StateObjectVtbl = &state_vtbl,
    refs: abi.ComRefCount = .{},
    kind: StateKind = .rasterizer,
    state_hash: u64 = 0,
    element_count: u32 = 0,
    input_elements: [32]ResolvedInputElement = @splat(.{}),
    blend_desc: d3d.D3D11_BLEND_DESC = .{},
    depth_stencil_desc: d3d.D3D11_DEPTH_STENCIL_DESC = .{},
    rasterizer_desc: d3d.D3D11_RASTERIZER_DESC = .{},
    sampler_desc: d3d.D3D11_SAMPLER_DESC = .{},
    vk_sampler: vk.Sampler = vk.NULL_HANDLE,

    pub fn create(kind: StateKind, state_hash: u64, element_count: u32) ?*StateObject {
        const self = abi.heapAllocator().create(StateObject) catch return null;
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
        defer if (parsed_sigs) |s| abi.heapAllocator().free(s);
        if (sig_bytecode) |bc| {
            if (bc.len >= 32 and std.mem.eql(u8, bc[0..4], "DXBC")) {
                if (shader_compiler.dxbc.DxbcContainer.parse(bc)) |cont| {
                    if (cont.inputSignatureChunk()) |isgn| {
                        if (shader_compiler.dxbc.parseSignatureChunk(abi.heapAllocator(), isgn)) |sigs| {
                            parsed_sigs = sigs;
                        } else |_| {}
                    }
                } else |_| {}
            }
        }

        var out_count: u32 = 0;
        if (elems) |arr| {
            const n = @min(count, 32);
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
                if (!matched or out_count >= 32) continue;
                self.input_elements[out_count] = .{
                    .location = loc,
                    .input_slot = slot,
                    .format = e.Format,
                    .byte_offset = off,
                    .instance_step = e.InputSlotClass,
                    .step_rate = e.InstanceDataStepRate,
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
        if (rem == 0) abi.heapAllocator().destroy(self);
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
    occ_epoch: u64 = 0,
    occ_result: u64 = 1,
    occ_pool_idx: u32 = 0,
    occ_poll_count: u16 = 0,
    occ_slot_idx: u8 = 0,
    occ_has_result: bool = false,
    occ_started: bool = false,
    occ_overflow: bool = false,

    pub fn create(desc: D3D11_QUERY_DESC, device_raw: ?*anyopaque) ?*QueryObject {
        const self = abi.heapAllocator().create(QueryObject) catch return null;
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
        if (rem == 0) abi.heapAllocator().destroy(self);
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
