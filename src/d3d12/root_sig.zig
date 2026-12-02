// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// From-scratch DXBC `RTS0` Root Signature v1.0/v1.1 serializer, deserializer,
// ID3DBlob COM wrapper, and Vulkan VkPipelineLayout / VkDescriptorSetLayout mapper.

const std = @import("std");
const abi = @import("../com/abi.zig");
const vk = @import("../vk/types.zig");
const dxbc = @import("../shader/dxbc.zig");
const ir = @import("../shader/ir.zig");
const d3d = @import("types.zig");

const HResult = abi.HResult;
const win_cc = abi.win_cc;

pub const RTS0_FOURCC: [4]u8 = .{ 'R', 'T', 'S', '0' };

// ============================================================================
// ID3DBlob COM Object
// ============================================================================

pub const ID3DBlobVtbl = extern struct {
    QueryInterface: *const fn (self: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (self: *anyopaque) callconv(win_cc) u32,
    Release: *const fn (self: *anyopaque) callconv(win_cc) u32,
    GetBufferPointer: *const fn (self: *anyopaque) callconv(win_cc) ?*anyopaque,
    GetBufferSize: *const fn (self: *anyopaque) callconv(win_cc) usize,
};

comptime {
    abi.assertVtableCount(ID3DBlobVtbl, 5);
    abi.assertVtableSlot(ID3DBlobVtbl, "GetBufferPointer", 3);
    abi.assertVtableSlot(ID3DBlobVtbl, "GetBufferSize", 4);
}

pub const D3DBlob = extern struct {
    lpVtbl: *const ID3DBlobVtbl = &vtbl,
    ref_count: abi.ComRefCount = .{},
    data_ptr: ?[*]u8 = null,
    data_len: usize = 0,

    pub fn createOwned(bytes: []const u8) !*D3DBlob {
        const alloc = std.heap.page_allocator;
        const self = try alloc.create(D3DBlob);
        errdefer alloc.destroy(self);
        const copy = try alloc.dupe(u8, bytes);
        self.* = .{
            .lpVtbl = &vtbl,
            .ref_count = .{},
            .data_ptr = copy.ptr,
            .data_len = copy.len,
        };
        return self;
    }

    // Yes, this entire COM object exists solely to wrap a glorified byte slice in three layers of bureaucratic bullshit.
    pub fn slice(self: *const D3DBlob) []const u8 {
        if (self.data_ptr) |p| return p[0..self.data_len];
        return &.{};
    }

    fn qi(raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        if (riid.eql(abi.IID.IUnknown) or riid.eql(d3d.IID.ID3DBlob)) {
            const self: *D3DBlob = @ptrCast(@alignCast(raw));
            _ = self.ref_count.addRef();
            ppv.* = raw;
            return HResult.S_OK;
        }
        ppv.* = null;
        return HResult.E_NOINTERFACE;
    }

    fn addRef(raw: *anyopaque) callconv(win_cc) u32 {
        const self: *D3DBlob = @ptrCast(@alignCast(raw));
        return self.ref_count.addRef();
    }

    fn release(raw: *anyopaque) callconv(win_cc) u32 {
        const self: *D3DBlob = @ptrCast(@alignCast(raw));
        const rem = self.ref_count.release();
        if (rem == 0) {
            const alloc = std.heap.page_allocator;
            if (self.data_ptr) |p| alloc.free(p[0..self.data_len]);
            alloc.destroy(self);
        }
        return rem;
    }

    fn getBufferPointer(raw: *anyopaque) callconv(win_cc) ?*anyopaque {
        const self: *D3DBlob = @ptrCast(@alignCast(raw));
        return @ptrCast(self.data_ptr);
    }

    fn getBufferSize(raw: *anyopaque) callconv(win_cc) usize {
        const self: *D3DBlob = @ptrCast(@alignCast(raw));
        return self.data_len;
    }

    const vtbl = ID3DBlobVtbl{
        .QueryInterface = qi,
        .AddRef = addRef,
        .Release = release,
        .GetBufferPointer = getBufferPointer,
        .GetBufferSize = getBufferSize,
    };
};

// ============================================================================
// Binary RTS0 Root Signature Codec (v1.0 & v1.1)
// ============================================================================

fn appendU32(buf: *std.ArrayList(u8), allocator: std.mem.Allocator, v: u32) !void {
    try buf.appendSlice(allocator, &std.mem.toBytes(std.mem.nativeToLittle(u32, v)));
}

fn appendF32(buf: *std.ArrayList(u8), allocator: std.mem.Allocator, v: f32) !void {
    try appendU32(buf, allocator, @bitCast(v));
}

fn readU32(data: []const u8, off: usize) !u32 {
    if (off + 4 > data.len) return error.InvalidRootSignature;
    return std.mem.readInt(u32, data[off..][0..4], .little);
}

fn readF32(data: []const u8, off: usize) !f32 {
    return @bitCast(try readU32(data, off));
}

/// Wraps an `RTS0` payload inside a valid DXBC container.
fn wrapRts0InDxbc(allocator: std.mem.Allocator, rts0: []const u8) ![]u8 {
    const chunk_off: u32 = 36;
    const total_size: u32 = chunk_off + 8 + @as(u32, @intCast(rts0.len));
    var out = try allocator.alloc(u8, total_size);
    @memset(out, 0);
    @memcpy(out[0..4], &dxbc.DXBC_MAGIC);
    std.mem.writeInt(u32, out[20..24], 1, .little);
    std.mem.writeInt(u32, out[24..28], total_size, .little);
    std.mem.writeInt(u32, out[28..32], 1, .little);
    std.mem.writeInt(u32, out[32..36], chunk_off, .little);
    @memcpy(out[chunk_off .. chunk_off + 4], &RTS0_FOURCC);
    std.mem.writeInt(u32, out[chunk_off + 4 ..][0..4], @intCast(rts0.len), .little);
    @memcpy(out[chunk_off + 8 ..][0..rts0.len], rts0);
    return out;
}

/// Serializes a v1.0 or v1.1 versioned root signature description into a DXBC `RTS0` blob.
pub fn serializeVersionedDescToBytes(
    allocator: std.mem.Allocator,
    desc: *const d3d.D3D12_VERSIONED_ROOT_SIGNATURE_DESC,
) ![]u8 {
    const is_v1_1 = desc.Version == .v1_1;
    const num_params: u32 = if (is_v1_1) desc.u.Desc_1_1.NumParameters else desc.u.Desc_1_0.NumParameters;
    const num_samplers: u32 = if (is_v1_1) desc.u.Desc_1_1.NumStaticSamplers else desc.u.Desc_1_0.NumStaticSamplers;
    const flags: u32 = if (is_v1_1) desc.u.Desc_1_1.Flags else desc.u.Desc_1_0.Flags;

    var rts0: std.ArrayList(u8) = .empty;
    defer rts0.deinit(allocator);

    // 24-byte RTS0 header
    const params_off: u32 = 24;
    try appendU32(&rts0, allocator, @intFromEnum(desc.Version));
    try appendU32(&rts0, allocator, num_params);
    try appendU32(&rts0, allocator, params_off);
    try appendU32(&rts0, allocator, num_samplers);
    try appendU32(&rts0, allocator, 0); // placeholder: static_samplers_offset
    try appendU32(&rts0, allocator, flags);

    // Reserve 12 bytes per parameter entry
    const param_table_start = rts0.items.len;
    try rts0.appendNTimes(allocator, 0, @as(usize, num_params) * 12);

    // Write parameter payloads
    for (0..num_params) |i| {
        const entry_off = param_table_start + i * 12;
        const payload_off: u32 = @intCast(rts0.items.len);
        const ptype: d3d.D3D12_ROOT_PARAMETER_TYPE = if (is_v1_1)
            desc.u.Desc_1_1.pParameters.?[i].ParameterType
        else
            desc.u.Desc_1_0.pParameters.?[i].ParameterType;
        const vis: d3d.D3D12_SHADER_VISIBILITY = if (is_v1_1)
            desc.u.Desc_1_1.pParameters.?[i].ShaderVisibility
        else
            desc.u.Desc_1_0.pParameters.?[i].ShaderVisibility;

        std.mem.writeInt(u32, rts0.items[entry_off + 0 ..][0..4], @intFromEnum(ptype), .little);
        std.mem.writeInt(u32, rts0.items[entry_off + 4 ..][0..4], @intFromEnum(vis), .little);
        std.mem.writeInt(u32, rts0.items[entry_off + 8 ..][0..4], payload_off, .little);

        switch (ptype) {
            .DESCRIPTOR_TABLE => {
                if (is_v1_1) {
                    const tbl = desc.u.Desc_1_1.pParameters.?[i].u.DescriptorTable;
                    const ranges_off: u32 = @intCast(rts0.items.len + 8);
                    try appendU32(&rts0, allocator, tbl.NumDescriptorRanges);
                    try appendU32(&rts0, allocator, ranges_off);
                    for (0..tbl.NumDescriptorRanges) |ri| {
                        const r = tbl.pDescriptorRanges.?[ri];
                        try appendU32(&rts0, allocator, @intFromEnum(r.RangeType));
                        try appendU32(&rts0, allocator, r.NumDescriptors);
                        try appendU32(&rts0, allocator, r.BaseShaderRegister);
                        try appendU32(&rts0, allocator, r.RegisterSpace);
                        try appendU32(&rts0, allocator, r.Flags);
                        try appendU32(&rts0, allocator, r.OffsetInDescriptorsFromTableStart);
                    }
                } else {
                    const tbl = desc.u.Desc_1_0.pParameters.?[i].u.DescriptorTable;
                    const ranges_off: u32 = @intCast(rts0.items.len + 8);
                    try appendU32(&rts0, allocator, tbl.NumDescriptorRanges);
                    try appendU32(&rts0, allocator, ranges_off);
                    for (0..tbl.NumDescriptorRanges) |ri| {
                        const r = tbl.pDescriptorRanges.?[ri];
                        try appendU32(&rts0, allocator, @intFromEnum(r.RangeType));
                        try appendU32(&rts0, allocator, r.NumDescriptors);
                        try appendU32(&rts0, allocator, r.BaseShaderRegister);
                        try appendU32(&rts0, allocator, r.RegisterSpace);
                        try appendU32(&rts0, allocator, r.OffsetInDescriptorsFromTableStart);
                    }
                }
            },
            .CONSTANTS_32BIT => {
                const c = if (is_v1_1)
                    desc.u.Desc_1_1.pParameters.?[i].u.Constants
                else
                    desc.u.Desc_1_0.pParameters.?[i].u.Constants;
                try appendU32(&rts0, allocator, c.ShaderRegister);
                try appendU32(&rts0, allocator, c.RegisterSpace);
                try appendU32(&rts0, allocator, c.Num32BitValues);
            },
            .CBV, .SRV, .UAV => {
                if (is_v1_1) {
                    const d = desc.u.Desc_1_1.pParameters.?[i].u.Descriptor;
                    try appendU32(&rts0, allocator, d.ShaderRegister);
                    try appendU32(&rts0, allocator, d.RegisterSpace);
                    try appendU32(&rts0, allocator, d.Flags);
                } else {
                    const d = desc.u.Desc_1_0.pParameters.?[i].u.Descriptor;
                    try appendU32(&rts0, allocator, d.ShaderRegister);
                    try appendU32(&rts0, allocator, d.RegisterSpace);
                }
            },
            _ => return error.InvalidRootSignature,
        }
    }

    // Write static samplers
    const samplers_off: u32 = @intCast(rts0.items.len);
    std.mem.writeInt(u32, rts0.items[16..20], samplers_off, .little);
    const samplers_ptr = if (is_v1_1) desc.u.Desc_1_1.pStaticSamplers else desc.u.Desc_1_0.pStaticSamplers;
    for (0..num_samplers) |si| {
        const s = samplers_ptr.?[si];
        try appendU32(&rts0, allocator, s.Filter);
        try appendU32(&rts0, allocator, s.AddressU);
        try appendU32(&rts0, allocator, s.AddressV);
        try appendU32(&rts0, allocator, s.AddressW);
        try appendF32(&rts0, allocator, s.MipLODBias);
        try appendU32(&rts0, allocator, s.MaxAnisotropy);
        try appendU32(&rts0, allocator, s.ComparisonFunc);
        try appendU32(&rts0, allocator, s.BorderColor);
        try appendF32(&rts0, allocator, s.MinLOD);
        try appendF32(&rts0, allocator, s.MaxLOD);
        try appendU32(&rts0, allocator, s.ShaderRegister);
        try appendU32(&rts0, allocator, s.RegisterSpace);
        try appendU32(&rts0, allocator, @intFromEnum(s.ShaderVisibility));
    }

    return wrapRts0InDxbc(allocator, rts0.items);
}

/// Owned parsed root signature representation supporting both v1.0 and v1.1 views.
pub const ParsedRootSignature = struct {
    allocator: std.mem.Allocator,
    version: d3d.D3D_ROOT_SIGNATURE_VERSION = .v1_0,
    flags: u32 = 0,
    params_1_0: []d3d.D3D12_ROOT_PARAMETER = &.{},
    params_1_1: []d3d.D3D12_ROOT_PARAMETER1 = &.{},
    ranges_1_0_owned: std.ArrayList([]d3d.D3D12_DESCRIPTOR_RANGE) = .empty,
    ranges_1_1_owned: std.ArrayList([]d3d.D3D12_DESCRIPTOR_RANGE1) = .empty,
    static_samplers: []d3d.D3D12_STATIC_SAMPLER_DESC = &.{},
    desc_1_0: d3d.D3D12_ROOT_SIGNATURE_DESC = .{},
    desc_1_1: d3d.D3D12_ROOT_SIGNATURE_DESC1 = .{},
    versioned_desc: d3d.D3D12_VERSIONED_ROOT_SIGNATURE_DESC = .{},

    pub fn deinit(self: *ParsedRootSignature) void {
        for (self.ranges_1_0_owned.items) |r| self.allocator.free(r);
        self.ranges_1_0_owned.deinit(self.allocator);
        for (self.ranges_1_1_owned.items) |r| self.allocator.free(r);
        self.ranges_1_1_owned.deinit(self.allocator);
        if (self.params_1_0.len > 0) self.allocator.free(self.params_1_0);
        if (self.params_1_1.len > 0) self.allocator.free(self.params_1_1);
        if (self.static_samplers.len > 0) self.allocator.free(self.static_samplers);
    }
};

/// Extracts the `RTS0` payload from either a DXBC container or a raw `RTS0` blob.
pub fn extractRts0Payload(blob: []const u8) ![]const u8 {
    if (blob.len >= 32 and std.mem.eql(u8, blob[0..4], &dxbc.DXBC_MAGIC)) {
        const container = dxbc.DxbcContainer.parse(blob) catch return error.InvalidRootSignature;
        const chunk = container.findChunk(RTS0_FOURCC) orelse return error.InvalidRootSignature;
        return chunk.data;
    }
    if (blob.len >= 24) return blob;
    return error.InvalidRootSignature;
}

/// Parses an `RTS0` (or DXBC-wrapped `RTS0`) root signature blob into owned v1.0 & v1.1 structs.
pub fn parseRootSignatureBlob(allocator: std.mem.Allocator, blob: []const u8) !ParsedRootSignature {
    const rts0 = try extractRts0Payload(blob);
    if (rts0.len < 24) return error.InvalidRootSignature;

    const ver_raw = try readU32(rts0, 0);
    if (ver_raw != 1 and ver_raw != 2) return error.InvalidRootSignature;
    const ver: d3d.D3D_ROOT_SIGNATURE_VERSION = @enumFromInt(ver_raw);
    const is_v1_1 = (ver == .v1_1);
    const num_params = try readU32(rts0, 4);
    const params_off = try readU32(rts0, 8);
    const num_samplers = try readU32(rts0, 12);
    const samplers_off = try readU32(rts0, 16);
    const flags = try readU32(rts0, 20);

    var out = ParsedRootSignature{
        .allocator = allocator,
        .version = ver,
        .flags = flags,
    };
    errdefer out.deinit();

    if (num_params > 0) {
        out.params_1_0 = try allocator.alloc(d3d.D3D12_ROOT_PARAMETER, num_params);
        out.params_1_1 = try allocator.alloc(d3d.D3D12_ROOT_PARAMETER1, num_params);
    }
    if (num_samplers > 0) {
        out.static_samplers = try allocator.alloc(d3d.D3D12_STATIC_SAMPLER_DESC, num_samplers);
    }

    for (0..num_params) |i| {
        const entry_off = @as(usize, params_off) + i * 12;
        const ptype: d3d.D3D12_ROOT_PARAMETER_TYPE = @enumFromInt(try readU32(rts0, entry_off));
        const vis: d3d.D3D12_SHADER_VISIBILITY = @enumFromInt(try readU32(rts0, entry_off + 4));
        const payload_off: usize = try readU32(rts0, entry_off + 8);

        out.params_1_0[i] = .{ .ParameterType = ptype, .ShaderVisibility = vis };
        out.params_1_1[i] = .{ .ParameterType = ptype, .ShaderVisibility = vis };

        switch (ptype) {
            .DESCRIPTOR_TABLE => {
                const n_ranges = try readU32(rts0, payload_off);
                const ranges_off: usize = try readU32(rts0, payload_off + 4);
                const r10 = try allocator.alloc(d3d.D3D12_DESCRIPTOR_RANGE, n_ranges);
                try out.ranges_1_0_owned.append(allocator, r10);
                const r11 = try allocator.alloc(d3d.D3D12_DESCRIPTOR_RANGE1, n_ranges);
                try out.ranges_1_1_owned.append(allocator, r11);

                const stride: usize = if (is_v1_1) 24 else 20;
                for (0..n_ranges) |ri| {
                    const ro = ranges_off + ri * stride;
                    const rtype: d3d.D3D12_DESCRIPTOR_RANGE_TYPE = @enumFromInt(try readU32(rts0, ro));
                    const num_desc = try readU32(rts0, ro + 4);
                    const base_reg = try readU32(rts0, ro + 8);
                    const space = try readU32(rts0, ro + 12);
                    const rflags: u32 = if (is_v1_1) try readU32(rts0, ro + 16) else 0;
                    const off_start = try readU32(rts0, ro + (if (is_v1_1) @as(usize, 20) else 16));
                    r10[ri] = .{
                        .RangeType = rtype,
                        .NumDescriptors = num_desc,
                        .BaseShaderRegister = base_reg,
                        .RegisterSpace = space,
                        .OffsetInDescriptorsFromTableStart = off_start,
                    };
                    r11[ri] = .{
                        .RangeType = rtype,
                        .NumDescriptors = num_desc,
                        .BaseShaderRegister = base_reg,
                        .RegisterSpace = space,
                        .Flags = rflags,
                        .OffsetInDescriptorsFromTableStart = off_start,
                    };
                }
                out.params_1_0[i].u = .{ .DescriptorTable = .{
                    .NumDescriptorRanges = n_ranges,
                    .pDescriptorRanges = if (n_ranges > 0) r10.ptr else null,
                } };
                out.params_1_1[i].u = .{ .DescriptorTable = .{
                    .NumDescriptorRanges = n_ranges,
                    .pDescriptorRanges = if (n_ranges > 0) r11.ptr else null,
                } };
            },
            .CONSTANTS_32BIT => {
                const c = d3d.D3D12_ROOT_CONSTANTS{
                    .ShaderRegister = try readU32(rts0, payload_off),
                    .RegisterSpace = try readU32(rts0, payload_off + 4),
                    .Num32BitValues = try readU32(rts0, payload_off + 8),
                };
                out.params_1_0[i].u = .{ .Constants = c };
                out.params_1_1[i].u = .{ .Constants = c };
            },
            .CBV, .SRV, .UAV => {
                const reg = try readU32(rts0, payload_off);
                const space = try readU32(rts0, payload_off + 4);
                const dflags: u32 = if (is_v1_1) try readU32(rts0, payload_off + 8) else 0;
                out.params_1_0[i].u = .{ .Descriptor = .{ .ShaderRegister = reg, .RegisterSpace = space } };
                out.params_1_1[i].u = .{ .Descriptor = .{ .ShaderRegister = reg, .RegisterSpace = space, .Flags = dflags } };
            },
            _ => return error.InvalidRootSignature,
        }
    }

    for (0..num_samplers) |si| {
        const so = @as(usize, samplers_off) + si * 52;
        out.static_samplers[si] = .{
            .Filter = try readU32(rts0, so + 0),
            .AddressU = try readU32(rts0, so + 4),
            .AddressV = try readU32(rts0, so + 8),
            .AddressW = try readU32(rts0, so + 12),
            .MipLODBias = try readF32(rts0, so + 16),
            .MaxAnisotropy = try readU32(rts0, so + 20),
            .ComparisonFunc = try readU32(rts0, so + 24),
            .BorderColor = try readU32(rts0, so + 28),
            .MinLOD = try readF32(rts0, so + 32),
            .MaxLOD = try readF32(rts0, so + 36),
            .ShaderRegister = try readU32(rts0, so + 40),
            .RegisterSpace = try readU32(rts0, so + 44),
            .ShaderVisibility = @enumFromInt(try readU32(rts0, so + 48)),
        };
    }

    out.desc_1_0 = .{
        .NumParameters = num_params,
        .pParameters = if (num_params > 0) out.params_1_0.ptr else null,
        .NumStaticSamplers = num_samplers,
        .pStaticSamplers = if (num_samplers > 0) out.static_samplers.ptr else null,
        .Flags = flags,
    };
    out.desc_1_1 = .{
        .NumParameters = num_params,
        .pParameters = if (num_params > 0) out.params_1_1.ptr else null,
        .NumStaticSamplers = num_samplers,
        .pStaticSamplers = if (num_samplers > 0) out.static_samplers.ptr else null,
        .Flags = flags,
    };
    out.versioned_desc = if (is_v1_1)
        .{ .Version = .v1_1, .u = .{ .Desc_1_1 = out.desc_1_1 } }
    else
        .{ .Version = .v1_0, .u = .{ .Desc_1_0 = out.desc_1_0 } };

    return out;
}

// ============================================================================
// COM Root Signature Deserializer Objects
// ============================================================================

pub const ID3D12RootSignatureDeserializerVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetRootSignatureDesc: *const fn (*anyopaque) callconv(win_cc) *const d3d.D3D12_ROOT_SIGNATURE_DESC,
};

pub const ID3D12VersionedRootSignatureDeserializerVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetRootSignatureDescAtVersion: *const fn (*anyopaque, d3d.D3D_ROOT_SIGNATURE_VERSION, *?*const d3d.D3D12_VERSIONED_ROOT_SIGNATURE_DESC) callconv(win_cc) i32,
    GetUnconvertedRootSignatureDesc: *const fn (*anyopaque) callconv(win_cc) *const d3d.D3D12_VERSIONED_ROOT_SIGNATURE_DESC,
};

comptime {
    abi.assertVtableCount(ID3D12RootSignatureDeserializerVtbl, 4);
    abi.assertVtableSlot(ID3D12RootSignatureDeserializerVtbl, "GetRootSignatureDesc", 3);
    abi.assertVtableCount(ID3D12VersionedRootSignatureDeserializerVtbl, 5);
    abi.assertVtableSlot(ID3D12VersionedRootSignatureDeserializerVtbl, "GetRootSignatureDescAtVersion", 3);
    abi.assertVtableSlot(ID3D12VersionedRootSignatureDeserializerVtbl, "GetUnconvertedRootSignatureDesc", 4);
}

pub const RootSignatureDeserializer = struct {
    lpVtbl: *const ID3D12RootSignatureDeserializerVtbl = &vtbl_v10,
    ref_count: abi.ComRefCount = .{},
    parsed: ParsedRootSignature,

    fn qi(raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        if (riid.eql(abi.IID.IUnknown) or riid.eql(d3d.IID.ID3D12RootSignatureDeserializer)) {
            const self: *RootSignatureDeserializer = @ptrCast(@alignCast(raw));
            _ = self.ref_count.addRef();
            ppv.* = raw;
            return HResult.S_OK;
        }
        ppv.* = null;
        return HResult.E_NOINTERFACE;
    }

    fn addRef(raw: *anyopaque) callconv(win_cc) u32 {
        const self: *RootSignatureDeserializer = @ptrCast(@alignCast(raw));
        return self.ref_count.addRef();
    }

    fn release(raw: *anyopaque) callconv(win_cc) u32 {
        const self: *RootSignatureDeserializer = @ptrCast(@alignCast(raw));
        const rem = self.ref_count.release();
        if (rem == 0) {
            self.parsed.deinit();
            std.heap.page_allocator.destroy(self);
        }
        return rem;
    }

    fn getDesc(raw: *anyopaque) callconv(win_cc) *const d3d.D3D12_ROOT_SIGNATURE_DESC {
        const self: *RootSignatureDeserializer = @ptrCast(@alignCast(raw));
        return &self.parsed.desc_1_0;
    }

    const vtbl_v10 = ID3D12RootSignatureDeserializerVtbl{
        .QueryInterface = qi,
        .AddRef = addRef,
        .Release = release,
        .GetRootSignatureDesc = getDesc,
    };
};

pub const VersionedRootSignatureDeserializer = struct {
    lpVtbl: *const ID3D12VersionedRootSignatureDeserializerVtbl = &vtbl_ver,
    ref_count: abi.ComRefCount = .{},
    parsed: ParsedRootSignature,
    converted_1_0: d3d.D3D12_VERSIONED_ROOT_SIGNATURE_DESC = .{},
    converted_1_1: d3d.D3D12_VERSIONED_ROOT_SIGNATURE_DESC = .{},

    fn qi(raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        if (riid.eql(abi.IID.IUnknown) or riid.eql(d3d.IID.ID3D12VersionedRootSignatureDeserializer)) {
            const self: *VersionedRootSignatureDeserializer = @ptrCast(@alignCast(raw));
            _ = self.ref_count.addRef();
            ppv.* = raw;
            return HResult.S_OK;
        }
        ppv.* = null;
        return HResult.E_NOINTERFACE;
    }

    fn addRef(raw: *anyopaque) callconv(win_cc) u32 {
        const self: *VersionedRootSignatureDeserializer = @ptrCast(@alignCast(raw));
        return self.ref_count.addRef();
    }

    fn release(raw: *anyopaque) callconv(win_cc) u32 {
        const self: *VersionedRootSignatureDeserializer = @ptrCast(@alignCast(raw));
        const rem = self.ref_count.release();
        if (rem == 0) {
            self.parsed.deinit();
            std.heap.page_allocator.destroy(self);
        }
        return rem;
    }

    fn getAtVersion(
        raw: *anyopaque,
        ver: d3d.D3D_ROOT_SIGNATURE_VERSION,
        pp_desc: *?*const d3d.D3D12_VERSIONED_ROOT_SIGNATURE_DESC,
    ) callconv(win_cc) i32 {
        const self: *VersionedRootSignatureDeserializer = @ptrCast(@alignCast(raw));
        switch (ver) {
            .v1_0 => {
                pp_desc.* = &self.converted_1_0;
                return HResult.S_OK;
            },
            .v1_1 => {
                pp_desc.* = &self.converted_1_1;
                return HResult.S_OK;
            },
            _ => {
                pp_desc.* = null;
                return HResult.E_INVALIDARG;
            },
        }
    }

    fn getUnconverted(raw: *anyopaque) callconv(win_cc) *const d3d.D3D12_VERSIONED_ROOT_SIGNATURE_DESC {
        const self: *VersionedRootSignatureDeserializer = @ptrCast(@alignCast(raw));
        return &self.parsed.versioned_desc;
    }

    const vtbl_ver = ID3D12VersionedRootSignatureDeserializerVtbl{
        .QueryInterface = qi,
        .AddRef = addRef,
        .Release = release,
        .GetRootSignatureDescAtVersion = getAtVersion,
        .GetUnconvertedRootSignatureDesc = getUnconverted,
    };
};

// ============================================================================
// Public D3D12 DLL Root Signature Entrypoints
// ============================================================================

pub fn serializeRootSignature(
    p_root_signature: ?*const d3d.D3D12_ROOT_SIGNATURE_DESC,
    version: d3d.D3D_ROOT_SIGNATURE_VERSION,
    pp_blob: ?*?*anyopaque,
    pp_error_blob: ?*?*anyopaque,
) i32 {
    if (pp_error_blob) |eb| eb.* = null;
    const rs = p_root_signature orelse return HResult.E_INVALIDARG;
    const out_blob = pp_blob orelse return HResult.E_POINTER;
    out_blob.* = null;
    if (version != .v1_0 and version != .v1_1) return HResult.E_INVALIDARG;

    const ver_desc = d3d.D3D12_VERSIONED_ROOT_SIGNATURE_DESC{
        .Version = .v1_0,
        .u = .{ .Desc_1_0 = rs.* },
    };
    const bytes = serializeVersionedDescToBytes(std.heap.page_allocator, &ver_desc) catch return HResult.E_FAIL;
    defer std.heap.page_allocator.free(bytes);
    const blob = D3DBlob.createOwned(bytes) catch return HResult.E_OUTOFMEMORY;
    out_blob.* = @ptrCast(blob);
    return HResult.S_OK;
}

pub fn serializeVersionedRootSignature(
    p_root_signature: ?*const d3d.D3D12_VERSIONED_ROOT_SIGNATURE_DESC,
    pp_blob: ?*?*anyopaque,
    pp_error_blob: ?*?*anyopaque,
) i32 {
    if (pp_error_blob) |eb| eb.* = null;
    const rs = p_root_signature orelse return HResult.E_INVALIDARG;
    const out_blob = pp_blob orelse return HResult.E_POINTER;
    out_blob.* = null;

    const bytes = serializeVersionedDescToBytes(std.heap.page_allocator, rs) catch return HResult.E_FAIL;
    defer std.heap.page_allocator.free(bytes);
    const blob = D3DBlob.createOwned(bytes) catch return HResult.E_OUTOFMEMORY;
    out_blob.* = @ptrCast(blob);
    return HResult.S_OK;
}

pub fn createRootSignatureDeserializer(
    p_src_data: ?*const anyopaque,
    src_data_size: usize,
    p_interface: ?*const abi.Guid,
    pp_deserializer: ?*?*anyopaque,
) i32 {
    const out = pp_deserializer orelse return HResult.E_POINTER;
    out.* = null;
    const raw_ptr = p_src_data orelse return HResult.E_INVALIDARG;
    const riid = p_interface orelse return HResult.E_INVALIDARG;
    if (!riid.eql(d3d.IID.ID3D12RootSignatureDeserializer) and !riid.eql(abi.IID.IUnknown)) {
        return HResult.E_NOINTERFACE;
    }

    const slice: [*]const u8 = @ptrCast(raw_ptr);
    const parsed = parseRootSignatureBlob(std.heap.page_allocator, slice[0..src_data_size]) catch return HResult.E_INVALIDARG;
    const obj = std.heap.page_allocator.create(RootSignatureDeserializer) catch return HResult.E_OUTOFMEMORY;
    obj.* = .{ .parsed = parsed };
    out.* = @ptrCast(obj);
    return HResult.S_OK;
}

pub fn createVersionedRootSignatureDeserializer(
    p_src_data: ?*const anyopaque,
    src_data_size: usize,
    p_interface: ?*const abi.Guid,
    pp_deserializer: ?*?*anyopaque,
) i32 {
    const out = pp_deserializer orelse return HResult.E_POINTER;
    out.* = null;
    const raw_ptr = p_src_data orelse return HResult.E_INVALIDARG;
    const riid = p_interface orelse return HResult.E_INVALIDARG;
    if (!riid.eql(d3d.IID.ID3D12VersionedRootSignatureDeserializer) and !riid.eql(abi.IID.IUnknown)) {
        return HResult.E_NOINTERFACE;
    }

    const slice: [*]const u8 = @ptrCast(raw_ptr);
    const parsed = parseRootSignatureBlob(std.heap.page_allocator, slice[0..src_data_size]) catch return HResult.E_INVALIDARG;
    const obj = std.heap.page_allocator.create(VersionedRootSignatureDeserializer) catch return HResult.E_OUTOFMEMORY;
    obj.* = .{
        .parsed = parsed,
        .converted_1_0 = .{ .Version = .v1_0, .u = .{ .Desc_1_0 = parsed.desc_1_0 } },
        .converted_1_1 = .{ .Version = .v1_1, .u = .{ .Desc_1_1 = parsed.desc_1_1 } },
    };
    out.* = @ptrCast(obj);
    return HResult.S_OK;
}

// ============================================================================
// Vulkan VkPipelineLayout / VkDescriptorSetLayout / PushConstant Mapping
// ============================================================================

pub const VkPushConstantRange = extern struct {
    stageFlags: u32 = vk.ShaderStageFlags.ALL_GRAPHICS | vk.ShaderStageFlags.COMPUTE,
    offset: u32 = 0,
    size: u32 = 0,
};

pub const RootParamMapping = struct {
    param_index: u32,
    param_type: d3d.D3D12_ROOT_PARAMETER_TYPE,
    vk_stage_flags: u32,
    push_constant_offset: u32 = 0,
    push_constant_size: u32 = 0,
    vk_binding: u32 = 0,
    descriptor_count: u32 = 0,
};

pub const VulkanRootSigLayout = struct {
    bindings: std.ArrayList(vk.DescriptorSetLayoutBinding) = .empty,
    push_constants: std.ArrayList(VkPushConstantRange) = .empty,
    param_mappings: std.ArrayList(RootParamMapping) = .empty,
    total_push_constant_bytes: u32 = 0,

    pub fn deinit(self: *VulkanRootSigLayout, allocator: std.mem.Allocator) void {
        self.bindings.deinit(allocator);
        self.push_constants.deinit(allocator);
        self.param_mappings.deinit(allocator);
    }

    fn visibilityToVkStages(vis: d3d.D3D12_SHADER_VISIBILITY) u32 {
        return switch (vis) {
            .VERTEX => vk.ShaderStageFlags.VERTEX,
            .PIXEL => vk.ShaderStageFlags.FRAGMENT,
            else => vk.ShaderStageFlags.ALL_GRAPHICS | vk.ShaderStageFlags.COMPUTE,
        };
    }

    fn bindingBaseFor(vis: d3d.D3D12_SHADER_VISIBILITY, kind: d3d.D3D12_DESCRIPTOR_RANGE_TYPE, reg: u32) u32 {
        const stage_off: u32 = if (vis == .PIXEL) ir.BindingBase.fragment_offset else 0;
        const base: u32 = switch (kind) {
            .CBV => ir.BindingBase.cbuffer,
            .SRV => ir.BindingBase.srv,
            .SAMPLER => ir.BindingBase.sampler,
            .UAV => ir.BindingBase.uav,
            _ => 0,
        };
        return stage_off + base + reg;
    }

    fn addBindingUnique(
        self: *VulkanRootSigLayout,
        allocator: std.mem.Allocator,
        binding: u32,
        desc_type: vk.DescriptorType,
        count: u32,
        stages: u32,
    ) !void {
        for (self.bindings.items) |*b| {
            if (b.binding == binding) {
                b.stageFlags |= stages;
                if (count > b.descriptorCount) b.descriptorCount = count;
                return;
            }
        }
        try self.bindings.append(allocator, .{
            .binding = binding,
            .descriptorType = desc_type,
            .descriptorCount = @max(count, 1),
            .stageFlags = stages,
        });
    }

    /// Builds Vulkan descriptor set layout bindings and push constant ranges from a parsed root signature.
    pub fn build(allocator: std.mem.Allocator, parsed: *const ParsedRootSignature) !VulkanRootSigLayout {
        var layout = VulkanRootSigLayout{};
        errdefer layout.deinit(allocator);

        var pc_offset: u32 = 0;

        for (parsed.params_1_1, 0..) |p, pi| {
            const stages = visibilityToVkStages(p.ShaderVisibility);
            switch (p.ParameterType) {
                .CONSTANTS_32BIT => {
                    const bytes = p.u.Constants.Num32BitValues * 4;
                    if (bytes > 0) {
                        try layout.push_constants.append(allocator, .{
                            .stageFlags = stages,
                            .offset = pc_offset,
                            .size = bytes,
                        });
                    }
                    try layout.param_mappings.append(allocator, .{
                        .param_index = @intCast(pi),
                        .param_type = .CONSTANTS_32BIT,
                        .vk_stage_flags = stages,
                        .push_constant_offset = pc_offset,
                        .push_constant_size = bytes,
                        .vk_binding = bindingBaseFor(p.ShaderVisibility, .CBV, p.u.Constants.ShaderRegister),
                    });
                    pc_offset += bytes;
                },
                .CBV => {
                    const b = bindingBaseFor(p.ShaderVisibility, .CBV, p.u.Descriptor.ShaderRegister);
                    try layout.addBindingUnique(allocator, b, .uniform_buffer, 1, stages);
                    try layout.param_mappings.append(allocator, .{
                        .param_index = @intCast(pi),
                        .param_type = .CBV,
                        .vk_stage_flags = stages,
                        .vk_binding = b,
                        .descriptor_count = 1,
                    });
                },
                .SRV => {
                    const b = bindingBaseFor(p.ShaderVisibility, .SRV, p.u.Descriptor.ShaderRegister);
                    try layout.addBindingUnique(allocator, b, .storage_buffer, 1, stages);
                    try layout.param_mappings.append(allocator, .{
                        .param_index = @intCast(pi),
                        .param_type = .SRV,
                        .vk_stage_flags = stages,
                        .vk_binding = b,
                        .descriptor_count = 1,
                    });
                },
                .UAV => {
                    const b = bindingBaseFor(p.ShaderVisibility, .UAV, p.u.Descriptor.ShaderRegister);
                    try layout.addBindingUnique(allocator, b, .storage_buffer, 1, stages);
                    try layout.param_mappings.append(allocator, .{
                        .param_index = @intCast(pi),
                        .param_type = .UAV,
                        .vk_stage_flags = stages,
                        .vk_binding = b,
                        .descriptor_count = 1,
                    });
                },
                .DESCRIPTOR_TABLE => {
                    const tbl = p.u.DescriptorTable;
                    var first_b: u32 = 0;
                    var total_descs: u32 = 0;
                    for (0..tbl.NumDescriptorRanges) |ri| {
                        const r = tbl.pDescriptorRanges.?[ri];
                        const count = if (r.NumDescriptors == 0xFFFF_FFFF) @as(u32, 16) else @min(r.NumDescriptors, 64);
                        const desc_ty: vk.DescriptorType = switch (r.RangeType) {
                            .CBV => .uniform_buffer,
                            .SRV => .sampled_image,
                            .SAMPLER => .sampler,
                            .UAV => .storage_buffer,
                            _ => .uniform_buffer,
                        };
                        for (0..count) |di| {
                            const b = bindingBaseFor(p.ShaderVisibility, r.RangeType, r.BaseShaderRegister + @as(u32, @intCast(di)));
                            if (ri == 0 and di == 0) first_b = b;
                            try layout.addBindingUnique(allocator, b, desc_ty, 1, stages);
                        }
                        total_descs += count;
                    }
                    try layout.param_mappings.append(allocator, .{
                        .param_index = @intCast(pi),
                        .param_type = .DESCRIPTOR_TABLE,
                        .vk_stage_flags = stages,
                        .vk_binding = first_b,
                        .descriptor_count = total_descs,
                    });
                },
                _ => {},
            }
        }

        for (parsed.static_samplers) |ss| {
            const stages = visibilityToVkStages(ss.ShaderVisibility);
            const b = bindingBaseFor(ss.ShaderVisibility, .SAMPLER, ss.ShaderRegister);
            try layout.addBindingUnique(allocator, b, .sampler, 1, stages);
        }

        layout.total_push_constant_bytes = pc_offset;
        return layout;
    }
};

test "RTS0 Root Signature v1.0 & v1.1 round-trip serialization, COM deserializer, and Vulkan layout mapping" {
    const allocator = std.testing.allocator;

    const ranges = [_]d3d.D3D12_DESCRIPTOR_RANGE1{
        .{ .RangeType = .SRV, .NumDescriptors = 2, .BaseShaderRegister = 0, .RegisterSpace = 0, .Flags = 0, .OffsetInDescriptorsFromTableStart = 0 },
        .{ .RangeType = .SAMPLER, .NumDescriptors = 1, .BaseShaderRegister = 0, .RegisterSpace = 0, .Flags = 0, .OffsetInDescriptorsFromTableStart = 2 },
    };
    const params = [_]d3d.D3D12_ROOT_PARAMETER1{
        .{
            .ParameterType = .CONSTANTS_32BIT,
            .u = .{ .Constants = .{ .ShaderRegister = 0, .RegisterSpace = 0, .Num32BitValues = 16 } },
            .ShaderVisibility = .VERTEX,
        },
        .{
            .ParameterType = .CBV,
            .u = .{ .Descriptor = .{ .ShaderRegister = 1, .RegisterSpace = 0, .Flags = 0 } },
            .ShaderVisibility = .ALL,
        },
        .{
            .ParameterType = .DESCRIPTOR_TABLE,
            .u = .{ .DescriptorTable = .{ .NumDescriptorRanges = ranges.len, .pDescriptorRanges = &ranges } },
            .ShaderVisibility = .PIXEL,
        },
    };
    const static_samplers = [_]d3d.D3D12_STATIC_SAMPLER_DESC{
        .{ .ShaderRegister = 1, .RegisterSpace = 0, .ShaderVisibility = .PIXEL },
    };
    const ver_desc = d3d.D3D12_VERSIONED_ROOT_SIGNATURE_DESC{
        .Version = .v1_1,
        .u = .{ .Desc_1_1 = .{
            .NumParameters = params.len,
            .pParameters = &params,
            .NumStaticSamplers = static_samplers.len,
            .pStaticSamplers = &static_samplers,
            .Flags = 0x1, // ALLOW_INPUT_ASSEMBLER_INPUT_LAYOUT
        } },
    };

    var blob_raw: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, serializeVersionedRootSignature(&ver_desc, &blob_raw, null));
    try std.testing.expect(blob_raw != null);
    const blob: *D3DBlob = @ptrCast(@alignCast(blob_raw.?));
    defer _ = blob.lpVtbl.Release(blob);

    const bytes = blob.slice();
    try std.testing.expect(std.mem.eql(u8, bytes[0..4], "DXBC"));

    // Test COM Versioned Deserializer
    var deser_raw: ?*anyopaque = null;
    try std.testing.expectEqual(
        HResult.S_OK,
        createVersionedRootSignatureDeserializer(bytes.ptr, bytes.len, &d3d.IID.ID3D12VersionedRootSignatureDeserializer, &deser_raw),
    );
    const deser: *VersionedRootSignatureDeserializer = @ptrCast(@alignCast(deser_raw.?));
    defer _ = deser.lpVtbl.Release(deser);

    const unconv = deser.lpVtbl.GetUnconvertedRootSignatureDesc(deser);
    try std.testing.expectEqual(d3d.D3D_ROOT_SIGNATURE_VERSION.v1_1, unconv.Version);
    try std.testing.expectEqual(@as(u32, 3), unconv.u.Desc_1_1.NumParameters);
    try std.testing.expectEqual(@as(u32, 1), unconv.u.Desc_1_1.NumStaticSamplers);
    try std.testing.expectEqual(@as(u32, 16), unconv.u.Desc_1_1.pParameters.?[0].u.Constants.Num32BitValues);

    // Test down-conversion to v1.0
    var v10_ptr: ?*const d3d.D3D12_VERSIONED_ROOT_SIGNATURE_DESC = null;
    try std.testing.expectEqual(HResult.S_OK, deser.lpVtbl.GetRootSignatureDescAtVersion(deser, .v1_0, &v10_ptr));
    try std.testing.expectEqual(d3d.D3D_ROOT_SIGNATURE_VERSION.v1_0, v10_ptr.?.Version);
    try std.testing.expectEqual(@as(u32, 3), v10_ptr.?.u.Desc_1_0.NumParameters);

    // Test Vulkan layout builder
    var vk_layout = try VulkanRootSigLayout.build(allocator, &deser.parsed);
    defer vk_layout.deinit(allocator);
    try std.testing.expectEqual(@as(u32, 64), vk_layout.total_push_constant_bytes);
    try std.testing.expectEqual(@as(usize, 1), vk_layout.push_constants.items.len);
    // Bindings: CBV b1(1), PS SRV t0(256+16), PS SRV t1(256+17), PS Sampler s0(256+144), PS StaticSampler s1(256+145) = 5 bindings
    try std.testing.expectEqual(@as(usize, 5), vk_layout.bindings.items.len);
}
