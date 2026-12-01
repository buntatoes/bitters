// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Persistent Vulkan 1.3 / 1.4 GPU device and frame-batched Direct3D 11 draw executor
// with persistent GPU buffers/images, shader module & pipeline hash caching,
// descriptor pooling, and on-demand CPU readback.

const std = @import("std");
const builtin = @import("builtin");
const vk = @import("../vk/types.zig");
const vk_loader = @import("../vk/loader.zig");
const vk_vendor = @import("../vk/vendor.zig");
const vk_alloc = @import("../vk/allocator.zig");
const barriers = @import("../vk/barriers.zig");
const dxgi = @import("../dxgi/types.zig");
const ir = @import("../shader/ir.zig");
const shader_compiler = @import("../shader/root.zig");
const spirv = @import("../shader/spirv.zig");
const d3d = @import("types.zig");
const res = @import("resources.zig");
const trace = @import("trace.zig");
const game_fixes = @import("../game_fixes.zig");

pub const MAX_BOUND_VBS = 16;
pub const MAX_BOUND_CBS = 14;
pub const MAX_BOUND_SRVS = 16;
pub const MAX_BOUND_RTVS = 8;
const FRAMES_IN_FLIGHT: usize = 2;
const MAX_DRAWS_PER_BATCH: u32 = 65536;
const DESCRIPTOR_POOL_MAX_SETS: u32 = 32768;
const MAX_DESCS: usize = MAX_BOUND_CBS * 2 + MAX_BOUND_SRVS * 4;
const DYNAMIC_RING_SIZE: u64 = 64 * 1024 * 1024;
const DYNAMIC_RING_FALLBACK_SIZE: u64 = 16 * 1024 * 1024;
const DYNAMIC_RING_ALIGN: u64 = 256;
const DYNAMIC_RING_HEADROOM: u64 = 1 * 1024 * 1024;

pub const DrawState = struct {
    indexed: bool = false,
    count: u32 = 0,
    instance_count: u32 = 1,
    start: u32 = 0,
    base_vertex: i32 = 0,
    first_instance: u32 = 0,
    topology: d3d.D3D_PRIMITIVE_TOPOLOGY = .TRIANGLELIST,
    vs: *res.Shader,
    ps: ?*res.Shader = null,
    il: ?*const res.StateObject = null,
    vbs: [MAX_BOUND_VBS]?*res.Buffer = @splat(null),
    vb_strides: [MAX_BOUND_VBS]u32 = @splat(0),
    vb_offsets: [MAX_BOUND_VBS]u32 = @splat(0),
    ib: ?*res.Buffer = null,
    ib_format: dxgi.DXGI_FORMAT = .R16_UINT,
    ib_offset: u32 = 0,
    vs_cbs: [MAX_BOUND_CBS]?*res.Buffer = @splat(null),
    vs_cb_offsets: [MAX_BOUND_CBS]u32 = @splat(0),
    vs_cb_ranges: [MAX_BOUND_CBS]u32 = @splat(0),
    ps_cbs: [MAX_BOUND_CBS]?*res.Buffer = @splat(null),
    ps_cb_offsets: [MAX_BOUND_CBS]u32 = @splat(0),
    ps_cb_ranges: [MAX_BOUND_CBS]u32 = @splat(0),
    vs_srvs: [MAX_BOUND_SRVS]?*res.View = @splat(null),
    vs_samplers: [MAX_BOUND_SRVS]?*res.StateObject = @splat(null),
    ps_srvs: [MAX_BOUND_SRVS]?*res.View = @splat(null),
    ps_samplers: [MAX_BOUND_SRVS]?*res.StateObject = @splat(null),
    rtv_count: u32 = 0,
    rtv_texs: [MAX_BOUND_RTVS]?*res.Texture2D = @splat(null),
    rtv_views: [MAX_BOUND_RTVS]?*res.View = @splat(null),
    dsv_tex: ?*res.Texture2D = null,
    rasterizer: ?*const res.StateObject = null,
    depth_stencil: ?*const res.StateObject = null,
    stencil_ref: u32 = 0,
    blend: ?*const res.StateObject = null,
    blend_factor: [4]f32 = .{ 1, 1, 1, 1 },
    viewport: ?d3d.D3D11_VIEWPORT = null,
    scissor: ?d3d.D3D11_RECT = null,
};

pub fn d3dTopologyToVk(topo: d3d.D3D_PRIMITIVE_TOPOLOGY) u32 {
    return switch (topo) {
        .POINTLIST => 0,
        .LINELIST => 1,
        .LINESTRIP => 2,
        .TRIANGLELIST => 3,
        .TRIANGLESTRIP => 4,
        else => 3,
    };
}

pub fn d3dCullModeToVk(cull: u32) u32 {
    return switch (cull) {
        1 => 0, // NONE
        2 => 1, // FRONT
        3 => 2, // BACK
        else => 0,
    };
}

pub fn d3dCompareFuncToVk(func: u32) u32 {
    return switch (func) {
        1 => 0, // NEVER
        2 => 1, // LESS
        3 => 2, // EQUAL
        4 => 3, // LESS_EQUAL
        5 => 4, // GREATER
        6 => 5, // NOT_EQUAL
        7 => 6, // GREATER_EQUAL
        8 => 7, // ALWAYS
        else => 1,
    };
}

pub fn d3dBlendFactorToVk(factor: u32) u32 {
    return switch (factor) {
        1 => 0, // ZERO
        2 => 1, // ONE
        3 => 2, // SRC_COLOR
        4 => 3, // INV_SRC_COLOR
        5 => 6, // SRC_ALPHA
        6 => 7, // INV_SRC_ALPHA
        7 => 8, // DEST_ALPHA
        8 => 9, // INV_DEST_ALPHA
        9 => 4, // DEST_COLOR
        10 => 5, // INV_DEST_COLOR
        11 => 14, // SRC_ALPHA_SAT
        14 => 10, // BLEND_FACTOR -> CONSTANT_COLOR
        15 => 11, // INV_BLEND_FACTOR -> ONE_MINUS_CONSTANT_COLOR
        else => 1,
    };
}

pub fn d3dBlendOpToVk(op: u32) u32 {
    return switch (op) {
        1 => 0, // ADD
        2 => 1, // SUBTRACT
        3 => 2, // REV_SUBTRACT
        4 => 3, // MIN
        5 => 4, // MAX
        else => 0,
    };
}

pub fn d3dAddressModeToVk(mode: u32) u32 {
    return switch (mode) {
        1 => 0, // WRAP -> REPEAT
        2 => 1, // MIRROR -> MIRRORED_REPEAT
        3 => 2, // CLAMP -> CLAMP_TO_EDGE
        4 => 3, // BORDER -> CLAMP_TO_BORDER
        else => 2,
    };
}

pub const VkFilterSpec = struct {
    min: u32 = 1,
    mag: u32 = 1,
    mip: u32 = 1,
};

pub fn d3dFilterToVk(filter: u32) VkFilterSpec {
    return .{
        .min = if ((filter & 0x10) != 0) 1 else 0,
        .mag = if ((filter & 0x04) != 0) 1 else 0,
        .mip = if ((filter & 0x01) != 0) 1 else 0,
    };
}

pub const NegotiatedDeviceFeatures = struct {
    core_features: vk.PhysicalDeviceFeatures = .{},
    vk12_features: vk.PhysicalDeviceVulkan12Features = .{},
    vk13_features: vk.PhysicalDeviceVulkan13Features = .{
        .synchronization2 = vk.TRUE,
        .dynamicRendering = vk.TRUE,
    },
    shader_demote_to_helper_invocation: bool = false,
    depth_bias_clamp: bool = false,
    texture_compression_bc: bool = false,
    sampler_anisotropy: bool = false,
    independent_blend: bool = false,
    depth_clamp: bool = false,
    fill_mode_non_solid: bool = false,
    dual_src_blend: bool = false,
    shader_clip_distance: bool = false,
    image_cube_array: bool = false,
    fragment_stores_and_atomics: bool = false,
    vertex_pipeline_stores_and_atomics: bool = false,
    robust_buffer_access: bool = false,
    graphics_pipeline_library: bool = false,
    memory_budget: bool = false,
    robustness2: bool = false,
    custom_border_color: bool = false,
    depth_clip_enable: bool = false,
    max_sampler_anisotropy: f32 = 1.0,
    dynamic_ring_align: u64 = DYNAMIC_RING_ALIGN,
    buffer_image_granularity: u64 = 1,
    non_coherent_atom_size: u64 = 1,
};

fn hasExtInList(ext_names: []const []const u8, needle: []const u8) bool {
    for (ext_names) |name| {
        if (std.mem.eql(u8, name, needle)) return true;
    }
    return false;
}

/// Strictly intersects Bitters' required/optional Vulkan 1.0/1.2/1.3 features and device
/// extensions with what the physical device actually advertises.
pub fn negotiateDeviceFeatures(
    supported_f10: vk.PhysicalDeviceFeatures,
    supported_f12: vk.PhysicalDeviceVulkan12Features,
    supported_f13: vk.PhysicalDeviceVulkan13Features,
    available_exts: []const []const u8,
    limits: vk.PhysicalDeviceLimits,
) NegotiatedDeviceFeatures {
    // RADV lets half of this slide like a chill bartender who forgot his glasses, while NVIDIA and Intel ANV will slap you with VK_ERROR_DEVICE_LOST and throw a haunted Victorian chair through your drywall the second you touch an unenabled feature bit—so beg for every damn feature up front.
    var out = NegotiatedDeviceFeatures{};
    out.core_features = .{
        .robustBufferAccess = if (supported_f10.robustBufferAccess != 0) vk.TRUE else vk.FALSE,
        .fullDrawIndexUint32 = if (supported_f10.fullDrawIndexUint32 != 0) vk.TRUE else vk.FALSE,
        .imageCubeArray = if (supported_f10.imageCubeArray != 0) vk.TRUE else vk.FALSE,
        .independentBlend = if (supported_f10.independentBlend != 0) vk.TRUE else vk.FALSE,
        .geometryShader = if (supported_f10.geometryShader != 0) vk.TRUE else vk.FALSE,
        .tessellationShader = if (supported_f10.tessellationShader != 0) vk.TRUE else vk.FALSE,
        .dualSrcBlend = if (supported_f10.dualSrcBlend != 0) vk.TRUE else vk.FALSE,
        .multiDrawIndirect = if (supported_f10.multiDrawIndirect != 0) vk.TRUE else vk.FALSE,
        .depthClamp = if (supported_f10.depthClamp != 0) vk.TRUE else vk.FALSE,
        .depthBiasClamp = if (supported_f10.depthBiasClamp != 0) vk.TRUE else vk.FALSE,
        .fillModeNonSolid = if (supported_f10.fillModeNonSolid != 0) vk.TRUE else vk.FALSE,
        .samplerAnisotropy = if (supported_f10.samplerAnisotropy != 0) vk.TRUE else vk.FALSE,
        .textureCompressionBC = if (supported_f10.textureCompressionBC != 0) vk.TRUE else vk.FALSE,
        .vertexPipelineStoresAndAtomics = if (supported_f10.vertexPipelineStoresAndAtomics != 0) vk.TRUE else vk.FALSE,
        .fragmentStoresAndAtomics = if (supported_f10.fragmentStoresAndAtomics != 0) vk.TRUE else vk.FALSE,
        .shaderClipDistance = if (supported_f10.shaderClipDistance != 0) vk.TRUE else vk.FALSE,
        .shaderInt64 = if (supported_f10.shaderInt64 != 0) vk.TRUE else vk.FALSE,
    };
    out.vk12_features = .{
        .timelineSemaphore = if (supported_f12.timelineSemaphore != 0) vk.TRUE else vk.FALSE,
        .separateDepthStencilLayouts = if (supported_f12.separateDepthStencilLayouts != 0) vk.TRUE else vk.FALSE,
        .hostQueryReset = if (supported_f12.hostQueryReset != 0) vk.TRUE else vk.FALSE,
    };
    out.vk13_features = .{
        .synchronization2 = if (supported_f13.synchronization2 != 0) vk.TRUE else vk.FALSE,
        .dynamicRendering = if (supported_f13.dynamicRendering != 0) vk.TRUE else vk.FALSE,
        .shaderDemoteToHelperInvocation = if (supported_f13.shaderDemoteToHelperInvocation != 0) vk.TRUE else vk.FALSE,
        .maintenance4 = if (supported_f13.maintenance4 != 0) vk.TRUE else vk.FALSE,
        .pipelineCreationCacheControl = if (supported_f13.pipelineCreationCacheControl != 0) vk.TRUE else vk.FALSE,
    };

    out.shader_demote_to_helper_invocation = out.vk13_features.shaderDemoteToHelperInvocation != 0;
    out.depth_bias_clamp = out.core_features.depthBiasClamp != 0;
    out.texture_compression_bc = out.core_features.textureCompressionBC != 0;
    out.sampler_anisotropy = out.core_features.samplerAnisotropy != 0;
    out.independent_blend = out.core_features.independentBlend != 0;
    out.depth_clamp = out.core_features.depthClamp != 0;
    out.fill_mode_non_solid = out.core_features.fillModeNonSolid != 0;
    out.dual_src_blend = out.core_features.dualSrcBlend != 0;
    out.shader_clip_distance = out.core_features.shaderClipDistance != 0;
    out.image_cube_array = out.core_features.imageCubeArray != 0;
    out.fragment_stores_and_atomics = out.core_features.fragmentStoresAndAtomics != 0;
    out.vertex_pipeline_stores_and_atomics = out.core_features.vertexPipelineStoresAndAtomics != 0;
    out.robust_buffer_access = out.core_features.robustBufferAccess != 0;

    out.graphics_pipeline_library = hasExtInList(available_exts, "VK_EXT_graphics_pipeline_library");
    out.memory_budget = hasExtInList(available_exts, "VK_EXT_memory_budget");
    out.robustness2 = hasExtInList(available_exts, "VK_EXT_robustness2");
    out.custom_border_color = hasExtInList(available_exts, "VK_EXT_custom_border_color");
    out.depth_clip_enable = hasExtInList(available_exts, "VK_EXT_depth_clip_enable");

    out.max_sampler_anisotropy = if (out.sampler_anisotropy and limits.maxSamplerAnisotropy >= 1.0)
        limits.maxSamplerAnisotropy
    else
        1.0;

    const ubo_a = @max(limits.minUniformBufferOffsetAlignment, 1);
    const ssbo_a = @max(limits.minStorageBufferOffsetAlignment, 1);
    const copy_a = @max(limits.optimalBufferCopyOffsetAlignment, 1);
    out.dynamic_ring_align = @max(DYNAMIC_RING_ALIGN, @max(ubo_a, @max(ssbo_a, copy_a)));
    out.buffer_image_granularity = @max(limits.bufferImageGranularity, 1);
    out.non_coherent_atom_size = @max(limits.nonCoherentAtomSize, 1);
    return out;
}

/// Resolves a depth/stencil Vulkan format against queried VkFormatProperties optimalTilingFeatures,
/// mapping D24_UNORM_S8_UINT -> D32_SFLOAT_S8_UINT on GPUs (such as AMD RADV) that lack D24S8 support.
pub fn resolveDepthFormat(
    requested: vk.Format,
    d24s8_optimal_features: u32,
    d32s8_optimal_features: u32,
    want_stencil: bool,
) vk.Format {
    const DS = vk.FormatFeatureFlags.DEPTH_STENCIL_ATTACHMENT;
    if (want_stencil) {
        if (requested == .d24_unorm_s8_uint and (d24s8_optimal_features & DS) != 0) {
            return .d24_unorm_s8_uint;
        }
        if ((d32s8_optimal_features & DS) != 0) return .d32_sfloat_s8_uint;
        if ((d24s8_optimal_features & DS) != 0) return .d24_unorm_s8_uint;
        return .d32_sfloat_s8_uint;
    }
    return if (requested == .d16_unorm) .d16_unorm else .d32_sfloat;
}

fn readEnvVar(name: [*:0]const u8, buf: []u8) ?[]const u8 {
    if (builtin.os.tag == .windows) {
        const K32 = struct {
            extern "kernel32" fn GetEnvironmentVariableA([*:0]const u8, [*]u8, u32) callconv(.winapi) u32;
        };
        const n = K32.GetEnvironmentVariableA(name, buf.ptr, @intCast(buf.len));
        if (n == 0 or n >= buf.len) return null;
        return buf[0..n];
    } else if (builtin.os.tag == .linux) {
        const fd_raw = std.os.linux.open("/proc/self/environ", .{ .ACCMODE = .RDONLY }, 0);
        if (@as(isize, @bitCast(fd_raw)) < 0) return null;
        const fd: i32 = @intCast(fd_raw);
        defer _ = std.os.linux.close(fd);

        const name_slice = std.mem.span(name);
        var chunk: [4096]u8 = undefined;
        var entry: [1024]u8 = undefined;
        var entry_len: usize = 0;
        var overflow = false;

        while (true) {
            const r_raw = std.os.linux.read(fd, &chunk, chunk.len);
            const r: isize = @bitCast(r_raw);
            if (r <= 0) break;
            for (chunk[0..@intCast(r)]) |b| {
                if (b == 0) {
                    if (!overflow and entry_len > name_slice.len + 1 and
                        std.mem.startsWith(u8, entry[0..entry_len], name_slice) and
                        entry[name_slice.len] == '=')
                    {
                        const val = entry[name_slice.len + 1 .. entry_len];
                        const copy_n = @min(val.len, buf.len);
                        @memcpy(buf[0..copy_n], val[0..copy_n]);
                        return buf[0..copy_n];
                    }
                    entry_len = 0;
                    overflow = false;
                } else if (entry_len < entry.len) {
                    entry[entry_len] = b;
                    entry_len += 1;
                } else {
                    overflow = true;
                }
            }
        }
        return null;
    }
    return null;
}

pub fn buildPipelineCacheFilePath(
    cache_dir: []const u8,
    vendor_id: u32,
    device_id: u32,
    uuid: [vk.UUID_SIZE]u8,
    out_buf: []u8,
) ?[:0]const u8 {
    const trimmed = std.mem.trimEnd(u8, cache_dir, "/\\");
    if (trimmed.len == 0) return null;
    const hex_chars = "0123456789abcdef";
    var uuid_hex: [32]u8 = undefined;
    for (uuid, 0..) |b, i| {
        uuid_hex[i * 2 + 0] = hex_chars[b >> 4];
        uuid_hex[i * 2 + 1] = hex_chars[b & 0x0F];
    }
    if (out_buf.len < 2) return null;
    const sep: u8 = if (builtin.os.tag == .windows) '\\' else '/';
    const written = std.fmt.bufPrint(out_buf[0 .. out_buf.len - 1], "{s}{c}{x:0>4}_{x:0>4}_{s}.bin", .{
        trimmed, sep, vendor_id, device_id, uuid_hex,
    }) catch return null;
    out_buf[written.len] = 0;
    return out_buf[0..written.len :0];
}

pub fn loadDiskPipelineCache(
    allocator: std.mem.Allocator,
    vendor_id: u32,
    device_id: u32,
    uuid: [vk.UUID_SIZE]u8,
) ?[]u8 {
    var env_buf: [512]u8 = undefined;
    const dir = readEnvVar("BITTERS_SHADER_CACHE_PATH", &env_buf) orelse return null;
    var path_buf: [768]u8 = undefined;
    const path_z = buildPipelineCacheFilePath(dir, vendor_id, device_id, uuid, &path_buf) orelse return null;
    const max_bytes: usize = 32 * 1024 * 1024;

    if (builtin.os.tag == .windows) {
        const K32 = struct {
            extern "kernel32" fn CreateFileA([*:0]const u8, u32, u32, ?*anyopaque, u32, u32, ?*anyopaque) callconv(.winapi) isize;
            extern "kernel32" fn GetFileSize(isize, ?*u32) callconv(.winapi) u32;
            extern "kernel32" fn ReadFile(isize, [*]u8, u32, *u32, ?*anyopaque) callconv(.winapi) i32;
            extern "kernel32" fn CloseHandle(isize) callconv(.winapi) i32;
        };
        const h = K32.CreateFileA(path_z.ptr, 0x8000_0000, 1, null, 3, 0x80, null);
        if (h == -1) return null;
        defer _ = K32.CloseHandle(h);
        const sz = K32.GetFileSize(h, null);
        if (sz == 0 or sz == 0xFFFF_FFFF or sz > max_bytes) return null;
        const data = allocator.alloc(u8, sz) catch return null;
        var read_n: u32 = 0;
        if (K32.ReadFile(h, data.ptr, sz, &read_n, null) == 0 or read_n == 0) {
            allocator.free(data);
            return null;
        }
        return data[0..read_n];
    } else if (builtin.os.tag == .linux) {
        const fd_raw = std.os.linux.open(path_z.ptr, .{ .ACCMODE = .RDONLY }, 0);
        if (@as(isize, @bitCast(fd_raw)) < 0) return null;
        const fd: i32 = @intCast(fd_raw);
        defer _ = std.os.linux.close(fd);
        var list: std.ArrayListUnmanaged(u8) = .empty;
        errdefer list.deinit(allocator);
        var tmp: [4096]u8 = undefined;
        while (list.items.len < max_bytes) {
            const r_raw = std.os.linux.read(fd, &tmp, tmp.len);
            const r: isize = @bitCast(r_raw);
            if (r <= 0) break;
            list.appendSlice(allocator, tmp[0..@intCast(r)]) catch return null;
        }
        if (list.items.len == 0) {
            list.deinit(allocator);
            return null;
        }
        return list.toOwnedSlice(allocator) catch null;
    }
    return null;
}

pub fn saveDiskPipelineCache(
    vendor_id: u32,
    device_id: u32,
    uuid: [vk.UUID_SIZE]u8,
    bytes: []const u8,
) void {
    if (bytes.len == 0) return;
    var env_buf: [512]u8 = undefined;
    const dir = readEnvVar("BITTERS_SHADER_CACHE_PATH", &env_buf) orelse return;
    var path_buf: [768]u8 = undefined;
    const path_z = buildPipelineCacheFilePath(dir, vendor_id, device_id, uuid, &path_buf) orelse return;

    if (builtin.os.tag == .windows) {
        const K32 = struct {
            extern "kernel32" fn CreateDirectoryA([*:0]const u8, ?*anyopaque) callconv(.winapi) i32;
            extern "kernel32" fn CreateFileA([*:0]const u8, u32, u32, ?*anyopaque, u32, u32, ?*anyopaque) callconv(.winapi) isize;
            extern "kernel32" fn WriteFile(isize, [*]const u8, u32, *u32, ?*anyopaque) callconv(.winapi) i32;
            extern "kernel32" fn CloseHandle(isize) callconv(.winapi) i32;
        };
        var dir_z: [513]u8 = @splat(0);
        const dn = @min(dir.len, 512);
        @memcpy(dir_z[0..dn], dir[0..dn]);
        _ = K32.CreateDirectoryA(@ptrCast(&dir_z), null);
        const h = K32.CreateFileA(path_z.ptr, 0x4000_0000, 0, null, 2, 0x80, null);
        if (h == -1) return;
        defer _ = K32.CloseHandle(h);
        var written: u32 = 0;
        _ = K32.WriteFile(h, bytes.ptr, @intCast(@min(bytes.len, std.math.maxInt(u32))), &written, null);
    } else if (builtin.os.tag == .linux) {
        var dir_z: [513]u8 = @splat(0);
        const dn = @min(dir.len, 512);
        @memcpy(dir_z[0..dn], dir[0..dn]);
        _ = std.os.linux.mkdir(@ptrCast(&dir_z), 0o755);
        const fd_raw = std.os.linux.open(path_z.ptr, .{ .ACCMODE = .WRONLY, .CREAT = true, .TRUNC = true }, 0o644);
        if (@as(isize, @bitCast(fd_raw)) < 0) return;
        const fd: i32 = @intCast(fd_raw);
        defer _ = std.os.linux.close(fd);
        var off: usize = 0;
        while (off < bytes.len) {
            const w_raw = std.os.linux.write(fd, bytes[off..].ptr, bytes.len - off);
            const w: isize = @bitCast(w_raw);
            if (w <= 0) break;
            off += @intCast(w);
        }
    }
}

fn findMemoryType(props: *const vk.PhysicalDeviceMemoryProperties, type_bits: u32, required: u32) ?u32 {
    const count = @min(props.memoryTypeCount, vk.MAX_MEMORY_TYPES);
    for (0..count) |i| {
        const bit = @as(u32, 1) << @intCast(i);
        if ((type_bits & bit) != 0 and (props.memoryTypes[i].propertyFlags & required) == required) {
            return @intCast(i);
        }
    }
    return null;
}

const TempBuffer = struct {
    buf: vk.Buffer = vk.NULL_HANDLE,
    mem: vk.DeviceMemory = vk.NULL_HANDLE,
    mapped: ?[*]u8 = null,
    size: u64 = 0,
    sub_alloc: vk_alloc.Allocation = .{},
};

const RetiredBuffer = struct {
    buf: vk.Buffer = vk.NULL_HANDLE,
    mem: vk.DeviceMemory = vk.NULL_HANDLE,
    was_mapped: bool = false,
    last_use_epoch: u64 = 0,
    sub_alloc: vk_alloc.Allocation = .{},
};

const FrameSlot = struct {
    cmd: vk.CommandBuffer = null,
    fence: vk.Fence = vk.NULL_HANDLE,
    desc_pool: vk.DescriptorPool = vk.NULL_HANDLE,
    desc_sets_used: u32 = 0,
    ring_buf: vk.Buffer = vk.NULL_HANDLE,
    ring_mem: vk.DeviceMemory = vk.NULL_HANDLE,
    ring_sub_alloc: vk_alloc.Allocation = .{},
    ring_mapped: ?[*]u8 = null,
    ring_size: u64 = 0,
    ring_offset: u64 = 0,
    submitted: bool = false,
    has_recorded: bool = false,
    epoch: u64 = 0,
    deferred_staging: std.ArrayListUnmanaged(TempBuffer) = .empty,
};

const DescBindingSig = struct {
    binding: u32 = 0,
    dtype: vk.DescriptorType = .uniform_buffer,
    h0: u64 = 0,
    v1: u64 = 0,
    v2: u64 = 0,
};

const PassBoundState = struct {
    valid_vp: bool = false,
    vp: vk.Viewport = .{},
    valid_sc: bool = false,
    sc: vk.Rect2D = .{},
    valid_blend: bool = false,
    blend_factor: [4]f32 = .{ 0, 0, 0, 0 },
    valid_stencil: bool = false,
    stencil_ref: u32 = 0,
    vb_bufs: [MAX_BOUND_VBS]vk.Buffer = @splat(vk.NULL_HANDLE),
    vb_offs: [MAX_BOUND_VBS]u64 = @splat(0),
    valid_ib: bool = false,
    ib_buf: vk.Buffer = vk.NULL_HANDLE,
    ib_off: u64 = 0,
    ib_type: vk.IndexType = .uint16,
    dset_layout: vk.PipelineLayout = vk.NULL_HANDLE,
    dset_handle: vk.DescriptorSet = vk.NULL_HANDLE,
    dset_count: u32 = 0,
    dset_sigs: [MAX_DESCS]DescBindingSig = @splat(.{}),

    fn reset(self: *PassBoundState) void {
        self.valid_vp = false;
        self.valid_sc = false;
        self.valid_blend = false;
        self.valid_stencil = false;
        self.vb_bufs = @splat(vk.NULL_HANDLE);
        self.vb_offs = @splat(0);
        self.valid_ib = false;
        self.ib_buf = vk.NULL_HANDLE;
        self.dset_layout = vk.NULL_HANDLE;
        self.dset_handle = vk.NULL_HANDLE;
        self.dset_count = 0;
    }
};

const MAX_GPU_DEVICES: usize = 16;
const GpuDeviceEntry = struct {
    id: u32 = 0,
    dev: ?*GpuDevice = null,
};
var g_gpu_reg_lock: std.atomic.Value(u8) = std.atomic.Value(u8).init(0);
var g_gpu_devices: [MAX_GPU_DEVICES]GpuDeviceEntry = @splat(.{});
var g_next_gpu_id: u32 = 1;

fn lockGpuReg() void {
    while (g_gpu_reg_lock.cmpxchgWeak(0, 1, .acquire, .monotonic) != null) {
        std.atomic.spinLoopHint();
    }
}
fn unlockGpuReg() void {
    g_gpu_reg_lock.store(0, .release);
}

fn registerGpuDevice(gpu: *GpuDevice) u32 {
    lockGpuReg();
    defer unlockGpuReg();
    const id = g_next_gpu_id;
    g_next_gpu_id +%= 1;
    if (g_next_gpu_id == 0) g_next_gpu_id = 1;
    for (&g_gpu_devices) |*entry| {
        if (entry.dev == null) {
            entry.* = .{ .id = id, .dev = gpu };
            break;
        }
    }
    return id;
}

fn unregisterGpuDevice(id: u32) void {
    if (id == 0) return;
    lockGpuReg();
    defer unlockGpuReg();
    for (&g_gpu_devices) |*entry| {
        if (entry.id == id) {
            entry.* = .{};
            break;
        }
    }
}

fn onBufferReleased(buf: *res.Buffer) void {
    const owner_id = buf.owner_gpu_id;
    if (owner_id == 0) return;
    lockGpuReg();
    defer unlockGpuReg();
    for (g_gpu_devices) |entry| {
        if (entry.id == owner_id) {
            if (entry.dev) |gpu| {
                gpu.enqueueRetiredBuffer(buf);
            }
            return;
        }
    }
}

const CachedPipeline = struct {
    dsl: vk.DescriptorSetLayout = vk.NULL_HANDLE,
    layout: vk.PipelineLayout = vk.NULL_HANDLE,
    pipeline: vk.Pipeline = vk.NULL_HANDLE,
};

inline fn mixHash(h: u64, v: u64) u64 {
    var x = h ^ v;
    x *%= 0x9E37_79B9_7F4A_7C15;
    return x ^ (x >> 32);
}

pub fn d3dStencilOpToVk(op: u32) u32 {
    return switch (op) {
        1 => 0, // KEEP
        2 => 1, // ZERO
        3 => 2, // REPLACE
        4 => 3, // INCR_SAT -> INCREMENT_AND_CLAMP
        5 => 4, // DECR_SAT -> DECREMENT_AND_CLAMP
        6 => 5, // INVERT
        7 => 6, // INCR -> INCREMENT_AND_WRAP
        8 => 7, // DECR -> DECREMENT_AND_WRAP
        else => 0,
    };
}

pub fn isStencilFormat(fmt: dxgi.DXGI_FORMAT) bool {
    return switch (fmt) {
        .D24_UNORM_S8_UINT,
        .R24G8_TYPELESS,
        .R24_UNORM_X8_TYPELESS,
        .X24_TYPELESS_G8_UINT,
        .D32_FLOAT_S8X24_UINT,
        .R32G8X24_TYPELESS,
        .R32_FLOAT_X8X24_TYPELESS,
        .X32_TYPELESS_G8X24_UINT,
        => true,
        else => false,
    };
}

pub fn computePipelineKey(
    state: *const DrawState,
    rt_fmts: []const vk.Format,
    depth_fmt: vk.Format,
    has_stencil: bool,
    cb_mask: u32,
    srv_mask: u32,
    ssbo_mask: u32,
    samp_mask: u32,
    static_stencil_ref: ?u32,
) u64 {
    var h: u64 = 0xCBF2_9CE4_8422_2325;
    h = mixHash(h, std.mem.readInt(u64, state.vs.blake3_key[0..8], .little));
    h = mixHash(h, if (state.ps) |ps| std.mem.readInt(u64, ps.blake3_key[0..8], .little) else 0x5555_AAAA);
    h = mixHash(h, if (state.il) |il| il.state_hash else 0);
    h = mixHash(h, if (state.rasterizer) |r| r.state_hash else 0x1111);
    h = mixHash(h, if (state.depth_stencil) |d| d.state_hash else 0x2222);
    h = mixHash(h, if (state.blend) |b| b.state_hash else 0x3333);
    h = mixHash(h, @intFromEnum(state.topology));
    h = mixHash(h, rt_fmts.len);
    for (rt_fmts) |rf| h = mixHash(h, @intFromEnum(rf));
    h = mixHash(h, @intFromEnum(depth_fmt));
    h = mixHash(h, if (has_stencil) 1 else 0);
    h = mixHash(h, cb_mask);
    h = mixHash(h, (@as(u64, srv_mask) << 32) | samp_mask);
    h = mixHash(h, ssbo_mask);
    if (static_stencil_ref) |sr| h = mixHash(h, sr);
    if (state.il) |il| {
        const n = @min(il.element_count, 16);
        for (0..n) |i| {
            const slot = @min(il.input_elements[i].input_slot, MAX_BOUND_VBS - 1);
            h = mixHash(h, (@as(u64, slot) << 32) | state.vb_strides[slot]);
        }
    }
    return h;
}

pub const GpuDevice = struct {
    loader: vk_loader.Loader,
    instance: vk.Instance = null,
    phys_dev: vk.PhysicalDevice = null,
    mem_props: vk.PhysicalDeviceMemoryProperties = .{},
    dev: vk.Device = null,
    queue: vk.Queue = null,
    queue_family: u32 = 0,
    wsi_enabled: bool = false,
    gpu_id: u32 = 0,
    cmd_pool: vk.CommandPool = vk.NULL_HANDLE,
    frame_cmd: vk.CommandBuffer = null,
    default_sampler: vk.Sampler = vk.NULL_HANDLE,
    vendor_profile: ?vk_vendor.VendorProfile = null,
    phys_props: vk.PhysicalDeviceProperties = .{},
    features: NegotiatedDeviceFeatures = .{},
    dynamic_ring_align: u64 = DYNAMIC_RING_ALIGN,
    supports_d24_s8: bool = false,
    supports_d32_s8: bool = true,
    sub_allocator: ?vk_alloc.SubAllocator = null,
    vk_pipeline_cache: vk.PipelineCache = vk.NULL_HANDLE,
    gpl_fast_link_enabled: bool = false,

    // Double-buffered frame submission slots (each owns cmd, fence, descriptor pool, dynamic ring, staging)
    slots: [FRAMES_IN_FLIGHT]FrameSlot = @splat(.{}),
    cur_slot: usize = 0,

    // Frame batching state
    frame_active: bool = false,
    submit_epoch: u64 = 1,
    pending_draws: u32 = 0,
    frame_tracker: barriers.BarrierTracker,

    // Deferred destruction queue for released D3D11 Buffer Vulkan backings
    retired_lock: std.atomic.Value(u8) = std.atomic.Value(u8).init(0),
    retired_buffers: std.ArrayListUnmanaged(RetiredBuffer) = .empty,

    // Active Dynamic Rendering pass coalescing state (keeps vkCmdBeginRendering open across draws sharing RTV/DSV)
    rendering_active: bool = false,
    active_rtv_count: u32 = 0,
    active_rtv_views: [MAX_BOUND_RTVS]vk.ImageView = @splat(vk.NULL_HANDLE),
    active_rtv_images: [MAX_BOUND_RTVS]vk.Image = @splat(vk.NULL_HANDLE),
    active_dsv_view: vk.ImageView = vk.NULL_HANDLE,
    active_dsv_image: vk.Image = vk.NULL_HANDLE,
    active_has_stencil: bool = false,
    active_render_w: u32 = 0,
    active_render_h: u32 = 0,
    active_pipeline: vk.Pipeline = vk.NULL_HANDLE,
    pass_state: PassBoundState = .{},

    // Pipeline cache keyed by combined shader + state + binding-mask hash
    pipeline_cache: std.AutoHashMapUnmanaged(u64, CachedPipeline) = .{},

    // Counters
    total_draws: u64 = 0,
    total_flushes: u64 = 0,
    pipeline_cache_hits: u64 = 0,
    pipeline_cache_misses: u64 = 0,
    desc_dedup_hits: u64 = 0,

    pub fn create() ?*GpuDevice {
        var ldr = vk_loader.Loader.loadSystem() orelse return null;
        const create_inst = ldr.vkCreateInstance orelse return null;
        const enum_devs = ldr.vkEnumeratePhysicalDevices orelse return null;
        const get_mem_props = ldr.vkGetPhysicalDeviceMemoryProperties orelse return null;
        const create_dev = ldr.vkCreateDevice orelse return null;
        const get_q = ldr.vkGetDeviceQueue orelse return null;
        const create_cp = ldr.vkCreateCommandPool orelse return null;
        const alloc_cb = ldr.vkAllocateCommandBuffers orelse return null;
        const create_fence = ldr.vkCreateFence orelse return null;

        const self = std.heap.page_allocator.create(GpuDevice) catch return null;
        self.* = .{
            .loader = ldr,
            .frame_tracker = barriers.BarrierTracker.init(std.heap.page_allocator),
        };

        const app_info = vk.ApplicationInfo{
            .pApplicationName = "Bitters D3D11",
            .pEngineName = "Bitters",
            .apiVersion = vk.API_VERSION_1_3,
        };
        const inst_exts = [_][*:0]const u8{ "VK_KHR_surface", "VK_KHR_win32_surface" };
        var has_surface_ext = true;
        const ici_wsi = vk.InstanceCreateInfo{
            .pApplicationInfo = &app_info,
            .enabledExtensionCount = inst_exts.len,
            .ppEnabledExtensionNames = &inst_exts,
        };
        if (create_inst(&ici_wsi, null, &self.instance) != .success or self.instance == null) {
            has_surface_ext = false;
            const ici = vk.InstanceCreateInfo{ .pApplicationInfo = &app_info };
            if (create_inst(&ici, null, &self.instance) != .success or self.instance == null) {
                self.frame_tracker.deinit();
                std.heap.page_allocator.destroy(self);
                return null;
            }
        }
        ldr.loadInstanceFns(self.instance);
        self.loader = ldr;

        var dev_count: u32 = 0;
        if (enum_devs(self.instance, &dev_count, null) != .success or dev_count == 0) {
            self.destroy();
            return null;
        }
        var phys_devs: [16]vk.PhysicalDevice = @splat(null);
        var cap: u32 = @min(dev_count, @as(u32, phys_devs.len));
        const enum_rc = enum_devs(self.instance, &cap, &phys_devs);
        if ((enum_rc != .success and enum_rc != .incomplete) or cap == 0) {
            self.destroy();
            return null;
        }

        // Select the highest-scoring physical device across hybrid/multi-GPU hosts
        // (discrete AMD/NVIDIA/Intel > integrated AMD/Intel > virtual > CPU llvmpipe).
        var best_dev: vk.PhysicalDevice = phys_devs[0];
        var best_score: u32 = 0;
        var best_props = vk.PhysicalDeviceProperties{};
        if (ldr.vkGetPhysicalDeviceProperties) |get_props| {
            for (0..cap) |di| {
                const cand = phys_devs[di] orelse continue;
                var props = vk.PhysicalDeviceProperties{};
                get_props(cand, &props);
                const score = vk_vendor.scorePhysicalDevice(
                    props.vendorID,
                    props.deviceID,
                    props.apiVersion,
                    @enumFromInt(@intFromEnum(props.deviceType)),
                );
                if (best_dev == null or score > best_score) {
                    best_dev = cand;
                    best_score = score;
                    best_props = props;
                }
            }
        }
        self.phys_dev = best_dev;
        if (self.phys_dev == null) {
            self.destroy();
            return null;
        }
        get_mem_props(self.phys_dev, &self.mem_props);

        // Query VkPhysicalDeviceProperties2 + VkPhysicalDeviceDriverProperties when available
        // so VendorProfile gets real limits, pipelineCacheUUID, and ICD driver identity.
        var driver_props = vk.PhysicalDeviceDriverProperties{};
        if (ldr.vkGetPhysicalDeviceProperties2) |get_props2| {
            var props2 = vk.PhysicalDeviceProperties2{ .pNext = &driver_props };
            get_props2(self.phys_dev, &props2);
            best_props = props2.properties;
        } else if (ldr.vkGetPhysicalDeviceProperties) |get_props| {
            get_props(self.phys_dev, &best_props);
        }
        self.phys_props = best_props;

        {
            var vp = vk_vendor.computeProfile(
                best_props.vendorID,
                best_props.deviceID,
                if (best_props.apiVersion != 0) best_props.apiVersion else vk.API_VERSION_1_3,
                @enumFromInt(@intFromEnum(best_props.deviceType)),
                self.mem_props,
            );
            const drv_name_len = std.mem.indexOfScalar(u8, &driver_props.driverName, 0) orelse driver_props.driverName.len;
            if (driver_props.driverID != 0 or drv_name_len > 0) {
                vp = vp.withDriverProperties(driver_props.driverID, driver_props.driverName[0..drv_name_len]);
            }
            self.vendor_profile = vp;
        }

        // Query VkPhysicalDeviceFormatProperties for depth/stencil fallback (D24S8 -> D32S8).
        if (ldr.vkGetPhysicalDeviceFormatProperties) |get_fp| {
            var fp24 = vk.FormatProperties{};
            var fp32 = vk.FormatProperties{};
            get_fp(self.phys_dev, .d24_unorm_s8_uint, &fp24);
            get_fp(self.phys_dev, .d32_sfloat_s8_uint, &fp32);
            self.supports_d24_s8 = (fp24.optimalTilingFeatures & vk.FormatFeatureFlags.DEPTH_STENCIL_ATTACHMENT) != 0;
            self.supports_d32_s8 = (fp32.optimalTilingFeatures & vk.FormatFeatureFlags.DEPTH_STENCIL_ATTACHMENT) != 0;
        }

        // Query supported device extensions and VkPhysicalDeviceFeatures2 (1.0 + 1.2 + 1.3).
        var avail_ext_props: [256]vk.ExtensionProperties = @splat(.{});
        var avail_ext_slices: [256][]const u8 = undefined;
        var avail_ext_count: usize = 0;
        if (ldr.vkEnumerateDeviceExtensionProperties) |enum_dev_exts| {
            var cnt: u32 = 0;
            if (enum_dev_exts(self.phys_dev, null, &cnt, null) == .success and cnt > 0) {
                var ecap: u32 = @min(cnt, @as(u32, avail_ext_props.len));
                const rc = enum_dev_exts(self.phys_dev, null, &ecap, &avail_ext_props);
                if (rc == .success or rc == .incomplete) {
                    for (0..ecap) |ei| {
                        const nlen = std.mem.indexOfScalar(u8, &avail_ext_props[ei].extensionName, 0) orelse avail_ext_props[ei].extensionName.len;
                        avail_ext_slices[avail_ext_count] = avail_ext_props[ei].extensionName[0..nlen];
                        avail_ext_count += 1;
                    }
                }
            }
        }

        var sup_vk13 = vk.PhysicalDeviceVulkan13Features{
            .synchronization2 = vk.FALSE,
            .dynamicRendering = vk.FALSE,
        };
        var sup_vk12 = vk.PhysicalDeviceVulkan12Features{ .pNext = &sup_vk13 };
        var sup_feats2 = vk.PhysicalDeviceFeatures2{ .pNext = &sup_vk12 };
        if (ldr.vkGetPhysicalDeviceFeatures2) |get_f2| {
            get_f2(self.phys_dev, &sup_feats2);
        } else if (ldr.vkGetPhysicalDeviceFeatures) |get_f| {
            get_f(self.phys_dev, &sup_feats2.features);
            sup_vk13.synchronization2 = vk.TRUE;
            sup_vk13.dynamicRendering = vk.TRUE;
        } else {
            sup_vk13.synchronization2 = vk.TRUE;
            sup_vk13.dynamicRendering = vk.TRUE;
        }

        self.features = negotiateDeviceFeatures(
            sup_feats2.features,
            sup_vk12,
            sup_vk13,
            avail_ext_slices[0..avail_ext_count],
            best_props.limits,
        );
        self.dynamic_ring_align = self.features.dynamic_ring_align;

        var gfx_qfamily: u32 = 0;
        if (ldr.vkGetPhysicalDeviceQueueFamilyProperties) |get_qfp| {
            var qf_count: u32 = 0;
            get_qfp(self.phys_dev, &qf_count, null);
            if (qf_count > 0) {
                var qfs: [16]vk.QueueFamilyProperties = @splat(.{});
                var qcap: u32 = @min(qf_count, @as(u32, qfs.len));
                get_qfp(self.phys_dev, &qcap, &qfs);
                for (0..qcap) |qi| {
                    if ((qfs[qi].queueFlags & vk.QueueFlags.GRAPHICS) != 0) {
                        gfx_qfamily = @intCast(qi);
                        break;
                    }
                }
            }
        }
        self.queue_family = gfx_qfamily;

        const prio = [_]f32{1.0};
        const qci = [_]vk.DeviceQueueCreateInfo{.{
            .queueFamilyIndex = gfx_qfamily,
            .queueCount = 1,
            .pQueuePriorities = &prio,
        }};

        var en_gpl = vk.PhysicalDeviceGraphicsPipelineLibraryFeaturesEXT{
            .graphicsPipelineLibrary = vk.TRUE,
        };
        var en_vk13 = self.features.vk13_features;
        en_vk13.synchronization2 = vk.TRUE;
        en_vk13.dynamicRendering = vk.TRUE;
        if (self.features.graphics_pipeline_library) {
            en_vk13.pNext = &en_gpl;
        }
        var en_vk12 = self.features.vk12_features;
        en_vk12.pNext = &en_vk13;
        var en_feats2 = vk.PhysicalDeviceFeatures2{
            .pNext = &en_vk12,
            .features = self.features.core_features,
        };

        // Build validated list of device extensions supported by this physical device.
        var enabled_exts: [12][*:0]const u8 = undefined;
        var enabled_ext_count: u32 = 0;
        const want_swapchain = has_surface_ext and (avail_ext_count == 0 or hasExtInList(avail_ext_slices[0..avail_ext_count], "VK_KHR_swapchain"));
        if (want_swapchain) {
            enabled_exts[enabled_ext_count] = "VK_KHR_swapchain";
            enabled_ext_count += 1;
        }
        if (self.features.memory_budget) {
            enabled_exts[enabled_ext_count] = "VK_EXT_memory_budget";
            enabled_ext_count += 1;
        }
        if (self.features.graphics_pipeline_library and
            hasExtInList(avail_ext_slices[0..avail_ext_count], "VK_KHR_pipeline_library"))
        {
            enabled_exts[enabled_ext_count] = "VK_KHR_pipeline_library";
            enabled_ext_count += 1;
            enabled_exts[enabled_ext_count] = "VK_EXT_graphics_pipeline_library";
            enabled_ext_count += 1;
        } else {
            self.features.graphics_pipeline_library = false;
            en_vk13.pNext = null;
        }
        if (self.features.robustness2) {
            enabled_exts[enabled_ext_count] = "VK_EXT_robustness2";
            enabled_ext_count += 1;
        }
        if (self.features.custom_border_color) {
            enabled_exts[enabled_ext_count] = "VK_EXT_custom_border_color";
            enabled_ext_count += 1;
        }
        if (self.features.depth_clip_enable) {
            enabled_exts[enabled_ext_count] = "VK_EXT_depth_clip_enable";
            enabled_ext_count += 1;
        }

        var dev_ok = false;
        if (enabled_ext_count > 0) {
            const dci_full = vk.DeviceCreateInfo{
                .pNext = &en_feats2,
                .queueCreateInfoCount = 1,
                .pQueueCreateInfos = &qci,
                .enabledExtensionCount = enabled_ext_count,
                .ppEnabledExtensionNames = &enabled_exts,
            };
            if (create_dev(self.phys_dev, &dci_full, null, &self.dev) == .success and self.dev != null) {
                self.wsi_enabled = want_swapchain;
                dev_ok = true;
            }
        }
        if (!dev_ok) {
            // Minimal fallback: core Vulkan 1.3 + swapchain (if WSI) without optional extensions.
            en_vk13.pNext = null;
            self.features.graphics_pipeline_library = false;
            self.features.memory_budget = false;
            const sw_exts = [_][*:0]const u8{"VK_KHR_swapchain"};
            const dci_min = vk.DeviceCreateInfo{
                .pNext = &en_feats2,
                .queueCreateInfoCount = 1,
                .pQueueCreateInfos = &qci,
                .enabledExtensionCount = if (has_surface_ext) sw_exts.len else 0,
                .ppEnabledExtensionNames = if (has_surface_ext) &sw_exts else null,
            };
            if (create_dev(self.phys_dev, &dci_min, null, &self.dev) == .success and self.dev != null) {
                self.wsi_enabled = has_surface_ext;
                dev_ok = true;
            } else {
                const dci_headless = vk.DeviceCreateInfo{
                    .pNext = &en_vk13,
                    .queueCreateInfoCount = 1,
                    .pQueueCreateInfos = &qci,
                };
                if (create_dev(self.phys_dev, &dci_headless, null, &self.dev) != .success or self.dev == null) {
                    self.destroy();
                    return null;
                }
            }
        }
        get_q(self.dev, gfx_qfamily, 0, &self.queue);

        self.gpl_fast_link_enabled = self.features.graphics_pipeline_library and
            (if (self.vendor_profile) |vp| vp.prefer_gpl_fast_link else false);

        // Initialize SubAllocator backed by live Vulkan chunks and VendorProfile ReBAR routing.
        if (self.vendor_profile) |vp| {
            self.sub_allocator = vk_alloc.SubAllocator.initVulkan(
                std.heap.page_allocator,
                64 * 1024 * 1024,
                &self.loader,
                self.phys_dev,
                self.dev,
                self.mem_props,
                vp,
                self.features.buffer_image_granularity,
                self.features.non_coherent_atom_size,
                self.features.memory_budget,
            );
        }

        // Load persistent disk VkPipelineCache (BITTERS_SHADER_CACHE_PATH) when configured.
        if (self.loader.vkCreatePipelineCache) |create_pc| {
            const disk_bytes = loadDiskPipelineCache(
                std.heap.page_allocator,
                self.phys_props.vendorID,
                self.phys_props.deviceID,
                self.phys_props.pipelineCacheUUID,
            );
            defer if (disk_bytes) |b| std.heap.page_allocator.free(b);
            const pcci = vk.PipelineCacheCreateInfo{
                .initialDataSize = if (disk_bytes) |b| b.len else 0,
                .pInitialData = if (disk_bytes) |b| b.ptr else null,
            };
            _ = create_pc(self.dev, &pcci, null, &self.vk_pipeline_cache);
        }

        const cpci = vk.CommandPoolCreateInfo{
            .flags = 2, // RESET_COMMAND_BUFFER_BIT
            .queueFamilyIndex = gfx_qfamily,
        };
        if (create_cp(self.dev, &cpci, null, &self.cmd_pool) != .success) {
            self.destroy();
            return null;
        }

        for (0..FRAMES_IN_FLIGHT) |si| {
            const cbai = vk.CommandBufferAllocateInfo{ .commandPool = self.cmd_pool, .commandBufferCount = 1 };
            if (alloc_cb(self.dev, &cbai, @ptrCast(&self.slots[si].cmd)) != .success or self.slots[si].cmd == null) {
                self.destroy();
                return null;
            }
            const fci = vk.FenceCreateInfo{};
            if (create_fence(self.dev, &fci, null, &self.slots[si].fence) != .success) {
                self.destroy();
                return null;
            }
            if (!self.createDescriptorPoolForSlot(si)) {
                self.destroy();
                return null;
            }
            self.initDynamicRingForSlot(si);
        }
        self.cur_slot = 0;
        self.frame_cmd = self.slots[0].cmd;

        if (self.loader.vkCreateSampler) |cs| {
            const sci = vk.SamplerCreateInfo{};
            _ = cs(self.dev, &sci, null, &self.default_sampler);
        }

        self.gpu_id = registerGpuDevice(self);
        res.g_buffer_release_hook = &onBufferReleased;

        return self;
    }

    fn activeSlotCount(self: *const GpuDevice) usize {
        _ = self;
        const flags = game_fixes.activeFlags();
        if (flags.force_strict_sync or flags.frames_in_flight <= 1) return 1;
        return FRAMES_IN_FLIGHT;
    }

    fn enqueueRetiredBuffer(self: *GpuDevice, buf: *res.Buffer) void {
        while (self.retired_lock.cmpxchgWeak(0, 1, .acquire, .monotonic) != null) {
            std.atomic.spinLoopHint();
        }
        defer self.retired_lock.store(0, .release);

        if (buf.vk_buffer != vk.NULL_HANDLE or buf.vk_mem != vk.NULL_HANDLE) {
            self.retired_buffers.append(std.heap.page_allocator, .{
                .buf = buf.vk_buffer,
                .mem = buf.vk_mem,
                .was_mapped = (buf.vk_mapped != null and buf.vk_chunk_id == 0),
                .last_use_epoch = buf.last_use_epoch,
                .sub_alloc = .{
                    .chunk_id = buf.vk_chunk_id,
                    .memory = buf.vk_mem,
                    .offset = buf.vk_alloc_offset,
                    .size = buf.vk_alloc_size,
                    .domain = .host_visible_rebar,
                },
            }) catch {};
            buf.vk_buffer = vk.NULL_HANDLE;
            buf.vk_mem = vk.NULL_HANDLE;
            buf.vk_mapped = null;
            buf.vk_chunk_id = 0;
            buf.vk_alloc_offset = 0;
            buf.vk_alloc_size = 0;
        }
        const n = @min(@as(usize, buf.backing_count), res.MAX_BUFFER_BACKINGS);
        for (0..n) |i| {
            const b = &buf.backings[i];
            if (b.vk_buffer != vk.NULL_HANDLE or b.vk_mem != vk.NULL_HANDLE) {
                self.retired_buffers.append(std.heap.page_allocator, .{
                    .buf = b.vk_buffer,
                    .mem = b.vk_mem,
                    .was_mapped = (b.vk_mapped != null and b.vk_chunk_id == 0),
                    .last_use_epoch = b.last_use_epoch,
                    .sub_alloc = .{
                        .chunk_id = b.vk_chunk_id,
                        .memory = b.vk_mem,
                        .offset = b.vk_alloc_offset,
                        .size = b.vk_alloc_size,
                        .domain = .host_visible_rebar,
                    },
                }) catch {};
                b.* = .{};
            }
        }
        buf.backing_count = 0;
        buf.owner_gpu_id = 0;
    }

    fn drainRetiredBuffers(self: *GpuDevice, force_all: bool) void {
        const dev = self.dev orelse return;
        while (self.retired_lock.cmpxchgWeak(0, 1, .acquire, .monotonic) != null) {
            std.atomic.spinLoopHint();
        }
        defer self.retired_lock.store(0, .release);
        if (self.retired_buffers.items.len == 0) return;

        const oldest = self.oldestActiveEpoch();
        var i: usize = 0;
        while (i < self.retired_buffers.items.len) {
            const item = self.retired_buffers.items[i];
            if (force_all or item.last_use_epoch < oldest) {
                if (item.buf != vk.NULL_HANDLE) {
                    if (self.loader.vkDestroyBuffer) |db| db(dev, item.buf, null);
                }
                if (item.sub_alloc.chunk_id != 0) {
                    if (self.sub_allocator) |*sa| sa.freeImmediate(item.sub_alloc);
                } else {
                    if (item.was_mapped and item.mem != vk.NULL_HANDLE) {
                        if (self.loader.vkUnmapMemory) |um| um(dev, item.mem);
                    }
                    if (item.mem != vk.NULL_HANDLE) {
                        if (self.loader.vkFreeMemory) |fm| fm(dev, item.mem, null);
                    }
                }
                _ = self.retired_buffers.swapRemove(i);
            } else {
                i += 1;
            }
        }
    }

    fn initDynamicRingForSlot(self: *GpuDevice, slot_idx: usize) void {
        const slot = &self.slots[slot_idx];
        const create_buf = self.loader.vkCreateBuffer orelse return;
        const get_req = self.loader.vkGetBufferMemoryRequirements orelse return;
        const bind_buf = self.loader.vkBindBufferMemory orelse return;

        const usage = vk.BufferUsageFlags.VERTEX_BUFFER |
            vk.BufferUsageFlags.INDEX_BUFFER |
            vk.BufferUsageFlags.UNIFORM_BUFFER |
            vk.BufferUsageFlags.STORAGE_BUFFER |
            vk.BufferUsageFlags.TRANSFER_SRC;
        const host_flags = vk.MemoryPropertyFlags.HOST_VISIBLE | vk.MemoryPropertyFlags.HOST_COHERENT;

        const sizes = [_]u64{ DYNAMIC_RING_SIZE, DYNAMIC_RING_FALLBACK_SIZE };
        for (sizes) |try_sz| {
            var buf: vk.Buffer = vk.NULL_HANDLE;
            const bci = vk.BufferCreateInfo{ .size = try_sz, .usage = usage };
            if (create_buf(self.dev, &bci, null, &buf) != .success or buf == vk.NULL_HANDLE) continue;

            var req = vk.MemoryRequirements{};
            get_req(self.dev, buf, &req);

            if (self.sub_allocator) |*sa| {
                if (sa.allocateForRequirements(.host_visible_rebar, req, false)) |sub_a| {
                    if (sub_a.mapped_ptr != null and bind_buf(self.dev, buf, sub_a.memory, sub_a.offset) == .success) {
                        slot.ring_buf = buf;
                        slot.ring_mem = sub_a.memory;
                        slot.ring_sub_alloc = sub_a;
                        slot.ring_mapped = sub_a.mapped_ptr;
                        slot.ring_size = try_sz;
                        slot.ring_offset = 0;
                        return;
                    }
                    sa.freeImmediate(sub_a);
                } else |_| {}
            }

            const alloc_mem = self.loader.vkAllocateMemory orelse {
                if (self.loader.vkDestroyBuffer) |db| db(self.dev, buf, null);
                continue;
            };
            const map_mem = self.loader.vkMapMemory orelse {
                if (self.loader.vkDestroyBuffer) |db| db(self.dev, buf, null);
                continue;
            };
            const mt = findMemoryType(&self.mem_props, req.memoryTypeBits, host_flags) orelse {
                if (self.loader.vkDestroyBuffer) |db| db(self.dev, buf, null);
                continue;
            };
            var mem: vk.DeviceMemory = vk.NULL_HANDLE;
            const mai = vk.MemoryAllocateInfo{ .allocationSize = req.size, .memoryTypeIndex = mt };
            if (alloc_mem(self.dev, &mai, null, &mem) != .success or mem == vk.NULL_HANDLE) {
                if (self.loader.vkDestroyBuffer) |db| db(self.dev, buf, null);
                continue;
            }
            if (bind_buf(self.dev, buf, mem, 0) != .success) {
                if (self.loader.vkDestroyBuffer) |db| db(self.dev, buf, null);
                if (self.loader.vkFreeMemory) |fm| fm(self.dev, mem, null);
                continue;
            }
            var mapped: ?*anyopaque = null;
            if (map_mem(self.dev, mem, 0, try_sz, 0, &mapped) != .success or mapped == null) {
                if (self.loader.vkDestroyBuffer) |db| db(self.dev, buf, null);
                if (self.loader.vkFreeMemory) |fm| fm(self.dev, mem, null);
                continue;
            }
            slot.ring_buf = buf;
            slot.ring_mem = mem;
            slot.ring_sub_alloc = .{};
            slot.ring_mapped = @ptrCast(mapped.?);
            slot.ring_size = try_sz;
            slot.ring_offset = 0;
            return;
        }
    }

    fn createDescriptorPoolForSlot(self: *GpuDevice, slot_idx: usize) bool {
        const slot = &self.slots[slot_idx];
        const create_dp = self.loader.vkCreateDescriptorPool orelse return false;
        const pool_sizes = [_]vk.DescriptorPoolSize{
            .{ .type = .uniform_buffer, .descriptorCount = DESCRIPTOR_POOL_MAX_SETS * 16 },
            .{ .type = .storage_buffer, .descriptorCount = DESCRIPTOR_POOL_MAX_SETS * 16 },
            .{ .type = .sampled_image, .descriptorCount = DESCRIPTOR_POOL_MAX_SETS * 16 },
            .{ .type = .sampler, .descriptorCount = DESCRIPTOR_POOL_MAX_SETS * 16 },
        };
        const dpci = vk.DescriptorPoolCreateInfo{
            .maxSets = DESCRIPTOR_POOL_MAX_SETS,
            .poolSizeCount = pool_sizes.len,
            .pPoolSizes = &pool_sizes,
        };
        if (create_dp(self.dev, &dpci, null, &slot.desc_pool) != .success) return false;
        slot.desc_sets_used = 0;
        return true;
    }

    pub fn destroy(self: *GpuDevice) void {
        unregisterGpuDevice(self.gpu_id);
        self.gpu_id = 0;
        if (self.frame_active) self.flushFrame();
        self.waitAllSubmittedFrames();
        if (self.dev) |dev| {
            if (self.loader.vkDeviceWaitIdle) |wait| _ = wait(dev);
            self.drainRetiredBuffers(true);
            for (0..FRAMES_IN_FLIGHT) |si| {
                self.reclaimDeferredStagingForSlot(si);
                const slot = &self.slots[si];
                if (slot.ring_buf != vk.NULL_HANDLE) {
                    if (self.loader.vkDestroyBuffer) |d| d(dev, slot.ring_buf, null);
                    slot.ring_buf = vk.NULL_HANDLE;
                }
                if (slot.ring_sub_alloc.chunk_id != 0) {
                    if (self.sub_allocator) |*sa| sa.freeImmediate(slot.ring_sub_alloc);
                    slot.ring_sub_alloc = .{};
                    slot.ring_mapped = null;
                    slot.ring_mem = vk.NULL_HANDLE;
                } else {
                    if (slot.ring_mapped != null and slot.ring_mem != vk.NULL_HANDLE) {
                        if (self.loader.vkUnmapMemory) |um| um(dev, slot.ring_mem);
                        slot.ring_mapped = null;
                    }
                    if (slot.ring_mem != vk.NULL_HANDLE) {
                        if (self.loader.vkFreeMemory) |f| f(dev, slot.ring_mem, null);
                        slot.ring_mem = vk.NULL_HANDLE;
                    }
                }
                if (slot.desc_pool != vk.NULL_HANDLE) {
                    if (self.loader.vkDestroyDescriptorPool) |d| d(dev, slot.desc_pool, null);
                    slot.desc_pool = vk.NULL_HANDLE;
                }
                if (slot.fence != vk.NULL_HANDLE) {
                    if (self.loader.vkDestroyFence) |d| d(dev, slot.fence, null);
                    slot.fence = vk.NULL_HANDLE;
                }
                slot.deferred_staging.deinit(std.heap.page_allocator);
            }

            // Persist VkPipelineCache back to disk before destroying the device.
            if (self.vk_pipeline_cache != vk.NULL_HANDLE) {
                if (self.loader.vkGetPipelineCacheData) |get_pcd| {
                    var sz: usize = 0;
                    if (get_pcd(dev, self.vk_pipeline_cache, &sz, null) == .success and sz > 0 and sz <= 32 * 1024 * 1024) {
                        if (std.heap.page_allocator.alloc(u8, sz)) |buf| {
                            defer std.heap.page_allocator.free(buf);
                            var out_sz = sz;
                            if (get_pcd(dev, self.vk_pipeline_cache, &out_sz, buf.ptr) == .success and out_sz > 0) {
                                saveDiskPipelineCache(
                                    self.phys_props.vendorID,
                                    self.phys_props.deviceID,
                                    self.phys_props.pipelineCacheUUID,
                                    buf[0..out_sz],
                                );
                            }
                        } else |_| {}
                    }
                }
                if (self.loader.vkDestroyPipelineCache) |dpc| dpc(dev, self.vk_pipeline_cache, null);
                self.vk_pipeline_cache = vk.NULL_HANDLE;
            }

            var it = self.pipeline_cache.valueIterator();
            while (it.next()) |cp| {
                if (cp.pipeline != vk.NULL_HANDLE) {
                    if (self.loader.vkDestroyPipeline) |d| d(dev, cp.pipeline, null);
                }
                if (cp.layout != vk.NULL_HANDLE) {
                    if (self.loader.vkDestroyPipelineLayout) |d| d(dev, cp.layout, null);
                }
                if (cp.dsl != vk.NULL_HANDLE) {
                    if (self.loader.vkDestroyDescriptorSetLayout) |d| d(dev, cp.dsl, null);
                }
            }
            self.pipeline_cache.deinit(std.heap.page_allocator);

            if (self.default_sampler != vk.NULL_HANDLE) {
                if (self.loader.vkDestroySampler) |d| d(dev, self.default_sampler, null);
            }
            if (self.cmd_pool != vk.NULL_HANDLE) {
                if (self.loader.vkDestroyCommandPool) |d| d(dev, self.cmd_pool, null);
            }
            if (self.sub_allocator) |*sa| {
                sa.deinit();
                self.sub_allocator = null;
            }
            if (self.loader.vkDestroyDevice) |d| d(dev, null);
        } else {
            for (0..FRAMES_IN_FLIGHT) |si| {
                self.slots[si].deferred_staging.deinit(std.heap.page_allocator);
            }
        }
        if (self.instance) |inst| {
            if (self.loader.vkDestroyInstance) |d| d(inst, null);
        }
        self.retired_buffers.deinit(std.heap.page_allocator);
        self.frame_tracker.deinit();
        std.heap.page_allocator.destroy(self);
    }

    fn reclaimDeferredStagingForSlot(self: *GpuDevice, slot_idx: usize) void {
        const slot = &self.slots[slot_idx];
        for (slot.deferred_staging.items) |*tb| {
            self.destroyTempBuffer(tb);
        }
        slot.deferred_staging.clearRetainingCapacity();
    }

    fn createHostBuffer(self: *GpuDevice, usage: u32, data: ?[]const u8, min_size: u64) !TempBuffer {
        return self.createHostBufferInDomain(.host_visible_rebar, usage, data, min_size);
    }

    fn createHostBufferInDomain(self: *GpuDevice, domain: vk_alloc.Domain, usage: u32, data: ?[]const u8, min_size: u64) !TempBuffer {
        const create_buf = self.loader.vkCreateBuffer orelse return error.MissingVulkanFn;
        const get_req = self.loader.vkGetBufferMemoryRequirements orelse return error.MissingVulkanFn;
        const bind_buf = self.loader.vkBindBufferMemory orelse return error.MissingVulkanFn;

        const data_len: u64 = if (data) |d| d.len else 0;
        const size: u64 = @max(@max(data_len, min_size), 16);
        var tb = TempBuffer{ .size = size };

        const bci = vk.BufferCreateInfo{ .size = size, .usage = usage };
        if (create_buf(self.dev, &bci, null, &tb.buf) != .success) return error.VkBufferFailed;
        errdefer self.destroyTempBuffer(&tb);

        var req = vk.MemoryRequirements{};
        get_req(self.dev, tb.buf, &req);

        if (self.sub_allocator) |*sa| {
            if (sa.allocateForRequirements(domain, req, false)) |sub_a| {
                tb.sub_alloc = sub_a;
                tb.mem = sub_a.memory;
                tb.mapped = sub_a.mapped_ptr;
                if (bind_buf(self.dev, tb.buf, sub_a.memory, sub_a.offset) != .success) return error.VkBindFailed;
                if (data) |src| {
                    const dst = tb.mapped orelse return error.VkMapFailed;
                    @memset(dst[0..@intCast(size)], 0);
                    if (src.len > 0) @memcpy(dst[0..src.len], src);
                }
                return tb;
            } else |_| {}
        }

        const alloc_mem = self.loader.vkAllocateMemory orelse return error.MissingVulkanFn;
        const map_mem = self.loader.vkMapMemory orelse return error.MissingVulkanFn;
        const unmap_mem = self.loader.vkUnmapMemory orelse return error.MissingVulkanFn;
        const host_flags = vk.MemoryPropertyFlags.HOST_VISIBLE | vk.MemoryPropertyFlags.HOST_COHERENT;
        const mt = findMemoryType(&self.mem_props, req.memoryTypeBits, host_flags) orelse return error.NoHostMemory;
        const mai = vk.MemoryAllocateInfo{ .allocationSize = req.size, .memoryTypeIndex = mt };
        if (alloc_mem(self.dev, &mai, null, &tb.mem) != .success) return error.VkAllocFailed;
        if (bind_buf(self.dev, tb.buf, tb.mem, 0) != .success) return error.VkBindFailed;

        if (data) |src| {
            var mapped: ?*anyopaque = null;
            if (map_mem(self.dev, tb.mem, 0, size, 0, &mapped) != .success or mapped == null) return error.VkMapFailed;
            const dst: [*]u8 = @ptrCast(mapped.?);
            @memset(dst[0..@intCast(size)], 0);
            if (src.len > 0) @memcpy(dst[0..src.len], src);
            unmap_mem(self.dev, tb.mem);
        }
        return tb;
    }

    fn destroyTempBuffer(self: *GpuDevice, tb: *TempBuffer) void {
        if (tb.buf != vk.NULL_HANDLE) {
            if (self.loader.vkDestroyBuffer) |d| d(self.dev, tb.buf, null);
            tb.buf = vk.NULL_HANDLE;
        }
        if (tb.sub_alloc.chunk_id != 0) {
            if (self.sub_allocator) |*sa| sa.freeImmediate(tb.sub_alloc);
            tb.sub_alloc = .{};
            tb.mapped = null;
            tb.mem = vk.NULL_HANDLE;
            return;
        }
        if (tb.mapped != null and tb.mem != vk.NULL_HANDLE) {
            if (self.loader.vkUnmapMemory) |um| um(self.dev, tb.mem);
            tb.mapped = null;
        }
        if (tb.mem != vk.NULL_HANDLE) {
            if (self.loader.vkFreeMemory) |f| f(self.dev, tb.mem, null);
            tb.mem = vk.NULL_HANDLE;
        }
    }

    fn allocPersistentBacking(self: *GpuDevice, size: u64) !res.BufferBacking {
        const create_buf = self.loader.vkCreateBuffer orelse return error.MissingVulkanFn;
        const get_req = self.loader.vkGetBufferMemoryRequirements orelse return error.MissingVulkanFn;
        const bind_buf = self.loader.vkBindBufferMemory orelse return error.MissingVulkanFn;

        const all_usage = vk.BufferUsageFlags.VERTEX_BUFFER |
            vk.BufferUsageFlags.INDEX_BUFFER |
            vk.BufferUsageFlags.UNIFORM_BUFFER |
            vk.BufferUsageFlags.STORAGE_BUFFER |
            vk.BufferUsageFlags.TRANSFER_SRC |
            vk.BufferUsageFlags.TRANSFER_DST;

        var vk_buf: vk.Buffer = vk.NULL_HANDLE;
        const bci = vk.BufferCreateInfo{ .size = size, .usage = all_usage };
        if (create_buf(self.dev, &bci, null, &vk_buf) != .success) return error.VkBufferFailed;
        errdefer if (self.loader.vkDestroyBuffer) |db| db(self.dev, vk_buf, null);

        var req = vk.MemoryRequirements{};
        get_req(self.dev, vk_buf, &req);

        if (self.sub_allocator) |*sa| {
            if (sa.allocateForRequirements(.host_visible_rebar, req, false)) |sub_a| {
                if (sub_a.mapped_ptr != null and bind_buf(self.dev, vk_buf, sub_a.memory, sub_a.offset) == .success) {
                    return .{
                        .vk_buffer = vk_buf,
                        .vk_mem = sub_a.memory,
                        .vk_mapped = sub_a.mapped_ptr,
                        .vk_capacity = size,
                        .vk_chunk_id = sub_a.chunk_id,
                        .vk_alloc_offset = sub_a.offset,
                        .vk_alloc_size = sub_a.size,
                        .last_use_epoch = 0,
                    };
                }
                sa.freeImmediate(sub_a);
            } else |_| {}
        }

        const alloc_mem = self.loader.vkAllocateMemory orelse return error.MissingVulkanFn;
        const map_mem = self.loader.vkMapMemory orelse return error.MissingVulkanFn;
        const host_flags = vk.MemoryPropertyFlags.HOST_VISIBLE | vk.MemoryPropertyFlags.HOST_COHERENT;
        const mt = findMemoryType(&self.mem_props, req.memoryTypeBits, host_flags) orelse return error.NoHostMemory;
        var vk_mem: vk.DeviceMemory = vk.NULL_HANDLE;
        const mai = vk.MemoryAllocateInfo{ .allocationSize = req.size, .memoryTypeIndex = mt };
        if (alloc_mem(self.dev, &mai, null, &vk_mem) != .success) return error.VkAllocFailed;
        errdefer if (self.loader.vkFreeMemory) |fm| fm(self.dev, vk_mem, null);

        if (bind_buf(self.dev, vk_buf, vk_mem, 0) != .success) return error.VkBindFailed;
        var mapped: ?*anyopaque = null;
        if (map_mem(self.dev, vk_mem, 0, size, 0, &mapped) != .success or mapped == null) return error.VkMapFailed;

        return .{
            .vk_buffer = vk_buf,
            .vk_mem = vk_mem,
            .vk_mapped = @ptrCast(mapped.?),
            .vk_capacity = size,
            .last_use_epoch = 0,
        };
    }

    /// Directly maps a D3D11_USAGE_DYNAMIC buffer into a persistently-mapped host-coherent
    /// Vulkan backing, eliminating full-buffer copies on WRITE_NO_OVERWRITE and mid-frame
    /// fence stalls on WRITE_DISCARD. Returns null when all persistent backings are still
    /// referenced by in-flight GPU work so the caller falls back safely to the CPU backing
    /// and draw-time ring upload path.
    pub fn mapBufferForCpu(self: *GpuDevice, buf: *res.Buffer, map_type: d3d.D3D11_MAP) ?[*]u8 {
        if (!game_fixes.activeFlags().direct_dynamic_map) return null;
        if (map_type != .WRITE_DISCARD and map_type != .WRITE_NO_OVERWRITE) return null;
        const needed: u64 = @max(@as(u64, buf.desc.ByteWidth), 16);

        if (map_type == .WRITE_NO_OVERWRITE) {
            if (buf.direct_mapped and !buf.active_is_ring and buf.active_vk_mapped != null and buf.active_vk_cap >= needed) {
                buf.last_map_type = map_type;
                buf.gpu_dirty = false;
                buf.vk_stale = false;
                return buf.active_vk_mapped;
            }
            // First map or promotion after a CPU-backed write: select an idle persistent backing
            // (never overwriting a backing still referenced by in-flight GPU work) and seed it
            // once with the buffer's current contents.
            self.pollCompletedSlots();
            const oldest_active = self.oldestActiveEpoch();
            const prev_bytes = buf.cpuReadableSlice();
            const cnt = @min(@as(usize, buf.backing_count), res.MAX_BUFFER_BACKINGS);
            var chosen_idx: ?usize = null;
            for (0..cnt) |i| {
                const cand = &buf.backings[i];
                if (cand.vk_buffer != vk.NULL_HANDLE and cand.vk_mapped != null and cand.vk_capacity >= needed and cand.last_use_epoch < oldest_active) {
                    chosen_idx = i;
                    break;
                }
            }
            const bidx: usize = chosen_idx orelse blk: {
                if (buf.backing_count >= res.MAX_BUFFER_BACKINGS) {
                    return null;
                }
                const nb = self.allocPersistentBacking(needed) catch return null;
                const idx: usize = buf.backing_count;
                buf.backings[idx] = nb;
                buf.backing_count += 1;
                buf.owner_gpu_id = self.gpu_id;
                break :blk idx;
            };
            const bk = &buf.backings[bidx];
            if (bk.vk_mapped) |dst| {
                const copy_n = @min(prev_bytes.len, @as(usize, @intCast(bk.vk_capacity)));
                if (copy_n > 0) @memcpy(dst[0..copy_n], prev_bytes[0..copy_n]);
                if (copy_n < bk.vk_capacity) @memset(dst[copy_n..@intCast(bk.vk_capacity)], 0);
            }
            buf.active_vk_buf = bk.vk_buffer;
            buf.active_vk_offset = 0;
            buf.active_vk_mapped = bk.vk_mapped;
            buf.active_vk_cap = bk.vk_capacity;
            buf.active_backing_idx = @intCast(bidx);
            buf.active_is_ring = false;
            buf.direct_mapped = true;
            buf.last_map_type = map_type;
            buf.gpu_dirty = false;
            buf.vk_stale = false;
            return bk.vk_mapped;
        }

        // D3D11_MAP_WRITE_DISCARD: poll completed GPU fences non-blockingly and reuse any
        // backing whose last_use_epoch is strictly older than all in-flight submissions.
        self.pollCompletedSlots();
        const oldest_active = self.oldestActiveEpoch();
        const cnt = @min(@as(usize, buf.backing_count), res.MAX_BUFFER_BACKINGS);
        for (0..cnt) |i| {
            const bk = &buf.backings[i];
            if (bk.vk_buffer != vk.NULL_HANDLE and bk.vk_mapped != null and bk.vk_capacity >= needed and bk.last_use_epoch < oldest_active) {
                buf.active_vk_buf = bk.vk_buffer;
                buf.active_vk_offset = 0;
                buf.active_vk_mapped = bk.vk_mapped;
                buf.active_vk_cap = bk.vk_capacity;
                buf.active_backing_idx = @intCast(i);
                buf.active_is_ring = false;
                buf.direct_mapped = true;
                buf.last_map_type = map_type;
                buf.gpu_dirty = false;
                buf.vk_stale = false;
                return bk.vk_mapped;
            }
        }

        if (buf.backing_count < res.MAX_BUFFER_BACKINGS) {
            const nb = self.allocPersistentBacking(needed) catch null;
            if (nb) |bk_val| {
                const idx: usize = buf.backing_count;
                buf.backings[idx] = bk_val;
                buf.backing_count += 1;
                buf.owner_gpu_id = self.gpu_id;
                buf.active_vk_buf = bk_val.vk_buffer;
                buf.active_vk_offset = 0;
                buf.active_vk_mapped = bk_val.vk_mapped;
                buf.active_vk_cap = bk_val.vk_capacity;
                buf.active_backing_idx = @intCast(idx);
                buf.active_is_ring = false;
                buf.direct_mapped = true;
                buf.last_map_type = map_type;
                buf.gpu_dirty = false;
                buf.vk_stale = false;
                return bk_val.vk_mapped;
            }
        }

        // All persistent backings are referenced in active epochs: demote cleanly to the CPU
        // backing buffer so draw-time resolution uploads via the active frame slot's ring
        // after any mid-frame flush without losing contents across epochs.
        buf.direct_mapped = false;
        buf.active_is_ring = false;
        return null;
    }

    pub fn unmapBufferForCpu(_: *GpuDevice, buf: *res.Buffer) void {
        if (!buf.direct_mapped) {
            buf.gpu_dirty = true;
            buf.vk_stale = true;
            return;
        }
        buf.gpu_dirty = false;
        buf.vk_stale = false;
    }

    fn enqueueRetiredBufferBacking(self: *GpuDevice, bk: *res.BufferBacking) void {
        while (self.retired_lock.cmpxchgWeak(0, 1, .acquire, .monotonic) != null) {
            std.atomic.spinLoopHint();
        }
        defer self.retired_lock.store(0, .release);
        self.retired_buffers.append(std.heap.page_allocator, .{
            .buf = bk.vk_buffer,
            .mem = bk.vk_mem,
            .was_mapped = (bk.vk_mapped != null and bk.vk_chunk_id == 0),
            .last_use_epoch = bk.last_use_epoch,
            .sub_alloc = .{
                .chunk_id = bk.vk_chunk_id,
                .memory = bk.vk_mem,
                .offset = bk.vk_alloc_offset,
                .size = bk.vk_alloc_size,
                .domain = .host_visible_rebar,
            },
        }) catch {};
        bk.* = .{};
    }

    /// Ensures a persistent, persistently-mapped host-coherent VkBuffer exists on a D3D11 Buffer.
    fn syncPersistentBuffer(self: *GpuDevice, buf: *res.Buffer) !vk.Buffer {
        const needed: u64 = @max(@as(u64, buf.desc.ByteWidth), 16);
        if (buf.vk_buffer == vk.NULL_HANDLE or buf.vk_capacity < needed) {
            if (buf.vk_buffer != vk.NULL_HANDLE or buf.vk_mem != vk.NULL_HANDLE) {
                var old = res.BufferBacking{
                    .vk_buffer = buf.vk_buffer,
                    .vk_mem = buf.vk_mem,
                    .vk_mapped = buf.vk_mapped,
                    .vk_capacity = buf.vk_capacity,
                    .vk_chunk_id = buf.vk_chunk_id,
                    .vk_alloc_offset = buf.vk_alloc_offset,
                    .vk_alloc_size = buf.vk_alloc_size,
                    .last_use_epoch = buf.last_use_epoch,
                };
                self.enqueueRetiredBufferBacking(&old);
            }
            const bk = try self.allocPersistentBacking(needed);
            buf.vk_buffer = bk.vk_buffer;
            buf.vk_mem = bk.vk_mem;
            buf.vk_mapped = bk.vk_mapped;
            buf.vk_capacity = bk.vk_capacity;
            buf.vk_chunk_id = bk.vk_chunk_id;
            buf.vk_alloc_offset = bk.vk_alloc_offset;
            buf.vk_alloc_size = bk.vk_alloc_size;
            buf.owner_gpu_id = self.gpu_id;
            buf.gpu_dirty = true;
            buf.vk_stale = true;
        }

        if (buf.gpu_dirty or buf.vk_stale) {
            if (buf.vk_mapped) |dst| {
                const src = buf.slice();
                const copy_n = @min(src.len, @as(usize, @intCast(buf.vk_capacity)));
                if (copy_n > 0) @memcpy(dst[0..copy_n], src[0..copy_n]);
                if (copy_n < buf.vk_capacity) {
                    @memset(dst[copy_n..@intCast(buf.vk_capacity)], 0);
                }
            }
            buf.gpu_dirty = false;
            buf.vk_stale = false;
        }
        buf.last_use_epoch = self.submit_epoch;
        return buf.vk_buffer;
    }

    const RingSlice = struct {
        buf: vk.Buffer,
        offset: u64,
        size: u64,
        mapped: [*]u8,
    };

    fn allocRingSliceRaw(self: *GpuDevice, min_size: u64) ?RingSlice {
        const slot = &self.slots[self.cur_slot];
        const mapped = slot.ring_mapped orelse return null;
        if (slot.ring_buf == vk.NULL_HANDLE or slot.ring_size == 0) return null;
        const size: u64 = @max(min_size, 16);
        const align_val = @max(self.dynamic_ring_align, DYNAMIC_RING_ALIGN);
        const aligned_off = std.mem.alignForward(u64, slot.ring_offset, align_val);
        if (aligned_off + size > slot.ring_size) return null;
        slot.ring_offset = aligned_off + size;
        return .{ .buf = slot.ring_buf, .offset = aligned_off, .size = size, .mapped = mapped + @as(usize, @intCast(aligned_off)) };
    }

    fn allocRingSlice(self: *GpuDevice, data: []const u8, min_size: u64) ?RingSlice {
        const size: u64 = @max(@max(@as(u64, data.len), min_size), 16);
        const sl = self.allocRingSliceRaw(size) orelse return null;
        const copy_n = @min(data.len, @as(usize, @intCast(size)));
        if (copy_n > 0) @memcpy(sl.mapped[0..copy_n], data[0..copy_n]);
        if (copy_n < size) @memset(sl.mapped[copy_n..@intCast(size)], 0);
        return sl;
    }

    const ResolvedBuffer = struct {
        buffer: vk.Buffer,
        base_offset: u64,
        capacity: u64,
    };

    /// Resolves a D3D11 Buffer for a draw call in the active command buffer without causing mid-frame GPU stalls.
    /// Direct-mapped dynamic buffers bind their active persistent backing or frame ring slice directly;
    /// static/clean buffers bind their persistent VkBuffer; other updated buffers sub-allocate from the slot ring.
    fn resolveBufferForDraw(self: *GpuDevice, buf: *res.Buffer) !ResolvedBuffer {
        const epoch = self.submit_epoch;
        const needed: u64 = @max(@as(u64, buf.desc.ByteWidth), 16);

        if (buf.direct_mapped and buf.active_vk_buf != vk.NULL_HANDLE and buf.active_vk_cap >= needed) {
            if (!buf.active_is_ring) {
                if (buf.active_backing_idx >= 0 and @as(usize, @intCast(buf.active_backing_idx)) < res.MAX_BUFFER_BACKINGS) {
                    buf.backings[@intCast(buf.active_backing_idx)].last_use_epoch = epoch;
                }
                buf.last_use_epoch = epoch;
                return .{ .buffer = buf.active_vk_buf, .base_offset = buf.active_vk_offset, .capacity = buf.active_vk_cap };
            } else if (buf.active_ring_epoch == epoch) {
                buf.last_use_epoch = epoch;
                return .{ .buffer = buf.active_vk_buf, .base_offset = buf.active_vk_offset, .capacity = buf.active_vk_cap };
            } else {
                buf.direct_mapped = false;
                buf.active_is_ring = false;
                buf.gpu_dirty = true;
                buf.vk_stale = true;
            }
        }

        const slot = &self.slots[self.cur_slot];
        const oldest_active = self.oldestActiveEpoch();
        const in_flight = (buf.last_use_epoch >= oldest_active) or (buf.ring_epoch >= oldest_active);
        if (!buf.gpu_dirty) {
            if (buf.ring_epoch == epoch and slot.ring_buf != vk.NULL_HANDLE) {
                return .{ .buffer = slot.ring_buf, .base_offset = buf.ring_offset, .capacity = buf.ring_len };
            }
            if (!buf.vk_stale and buf.vk_buffer != vk.NULL_HANDLE and buf.vk_capacity >= needed) {
                buf.last_use_epoch = epoch;
                return .{ .buffer = buf.vk_buffer, .base_offset = 0, .capacity = buf.vk_capacity };
            }
            if (!in_flight) {
                const vk_b = try self.syncPersistentBuffer(buf);
                return .{ .buffer = vk_b, .base_offset = 0, .capacity = buf.vk_capacity };
            }
        }

        const prefer_ring = in_flight or buf.desc.Usage == .DYNAMIC or (buf.desc.BindFlags & 0x04) != 0;
        if (prefer_ring) {
            if (self.allocRingSlice(buf.slice(), needed)) |sl| {
                buf.last_use_epoch = epoch;
                buf.ring_epoch = epoch;
                buf.ring_offset = sl.offset;
                buf.ring_len = sl.size;
                buf.gpu_dirty = false;
                buf.vk_stale = true;
                return .{ .buffer = sl.buf, .base_offset = sl.offset, .capacity = sl.size };
            }
            if (in_flight) {
                // Buffer already referenced in an active epoch and exceeds remaining ring capacity:
                // allocate a one-shot host buffer reclaimed after this frame slot finishes.
                const all_usage = vk.BufferUsageFlags.VERTEX_BUFFER |
                    vk.BufferUsageFlags.INDEX_BUFFER |
                    vk.BufferUsageFlags.UNIFORM_BUFFER |
                    vk.BufferUsageFlags.STORAGE_BUFFER |
                    vk.BufferUsageFlags.TRANSFER_SRC;
                const tb = try self.createHostBuffer(all_usage, buf.slice(), needed);
                try slot.deferred_staging.append(std.heap.page_allocator, tb);
                return .{ .buffer = tb.buf, .base_offset = 0, .capacity = tb.size };
            }
        }

        const vk_b = try self.syncPersistentBuffer(buf);
        return .{ .buffer = vk_b, .base_offset = 0, .capacity = buf.vk_capacity };
    }

    fn ensurePersistentImage(self: *GpuDevice, tex: *res.Texture2D, is_depth: bool, is_rt_target: bool) !void {
        if (tex.vk_image != vk.NULL_HANDLE) return;

        const create_img = self.loader.vkCreateImage orelse return error.MissingVulkanFn;
        const get_req = self.loader.vkGetImageMemoryRequirements orelse return error.MissingVulkanFn;
        const bind_img = self.loader.vkBindImageMemory orelse return error.MissingVulkanFn;
        const create_iv = self.loader.vkCreateImageView orelse return error.MissingVulkanFn;

        const raw_fmt = dxgi.toVkFormat(tex.desc.Format);
        const want_stencil = is_depth and isStencilFormat(tex.desc.Format);
        var fmt: vk.Format = if (is_depth)
            resolveDepthFormat(
                raw_fmt,
                if (self.supports_d24_s8) vk.FormatFeatureFlags.DEPTH_STENCIL_ATTACHMENT else 0,
                if (self.supports_d32_s8) vk.FormatFeatureFlags.DEPTH_STENCIL_ATTACHMENT else 0,
                want_stencil,
            )
        else if (raw_fmt == .undefined)
            .r8g8b8a8_unorm
        else
            raw_fmt;

        // Validate non-depth color attachment support via vkGetPhysicalDeviceFormatProperties when available.
        const is_rt = is_rt_target or (tex.desc.BindFlags & 0x20) != 0;
        if (!is_depth and is_rt) {
            if (self.loader.vkGetPhysicalDeviceFormatProperties) |get_fp| {
                var fp = vk.FormatProperties{};
                get_fp(self.phys_dev, fmt, &fp);
                if ((fp.optimalTilingFeatures & vk.FormatFeatureFlags.COLOR_ATTACHMENT) == 0) {
                    fmt = .r8g8b8a8_unorm;
                }
            }
        }

        const aspect: u32 = if (want_stencil)
            (vk.ImageAspectFlags.DEPTH | vk.ImageAspectFlags.STENCIL)
        else if (is_depth)
            vk.ImageAspectFlags.DEPTH
        else
            vk.ImageAspectFlags.COLOR;
        const usage: u32 = if (is_depth)
            vk.ImageUsageFlags.DEPTH_STENCIL_ATTACHMENT | vk.ImageUsageFlags.SAMPLED
        else if (is_rt)
            vk.ImageUsageFlags.COLOR_ATTACHMENT | vk.ImageUsageFlags.SAMPLED | vk.ImageUsageFlags.TRANSFER_SRC | vk.ImageUsageFlags.TRANSFER_DST
        else
            vk.ImageUsageFlags.SAMPLED | vk.ImageUsageFlags.TRANSFER_SRC | vk.ImageUsageFlags.TRANSFER_DST;

        const ici = vk.ImageCreateInfo{
            // VK_IMAGE_CREATE_MUTABLE_FORMAT_BIT (0x8) enables sRGB/UNORM view reinterpretation on typeless resources.
            .flags = if (!is_depth) 0x0000_0008 else 0,
            .format = fmt,
            .extent = .{ .width = tex.desc.Width, .height = tex.desc.Height, .depth = 1 },
            .usage = usage,
        };
        var img: vk.Image = vk.NULL_HANDLE;
        if (create_img(self.dev, &ici, null, &img) != .success) return error.VkImageFailed;

        var req = vk.MemoryRequirements{};
        get_req(self.dev, img, &req);

        var mem: vk.DeviceMemory = vk.NULL_HANDLE;
        var bind_offset: u64 = 0;
        var chunk_id: u32 = 0;
        var alloc_size: u64 = 0;
        if (self.sub_allocator) |*sa| {
            if (sa.allocateForRequirements(.device_local, req, true)) |sub_a| {
                mem = sub_a.memory;
                bind_offset = sub_a.offset;
                chunk_id = sub_a.chunk_id;
                alloc_size = sub_a.size;
            } else |_| {}
        }
        if (mem == vk.NULL_HANDLE) {
            const alloc_mem = self.loader.vkAllocateMemory orelse return error.MissingVulkanFn;
            const mt = findMemoryType(&self.mem_props, req.memoryTypeBits, vk.MemoryPropertyFlags.DEVICE_LOCAL) orelse
                findMemoryType(&self.mem_props, req.memoryTypeBits, 0) orelse return error.NoDeviceMemory;
            const mai = vk.MemoryAllocateInfo{ .allocationSize = req.size, .memoryTypeIndex = mt };
            if (alloc_mem(self.dev, &mai, null, &mem) != .success) return error.VkAllocFailed;
        }
        if (bind_img(self.dev, img, mem, bind_offset) != .success) return error.VkBindFailed;

        const comps: vk.ComponentMapping = if (tex.desc.Format == .A8_UNORM)
            .{ .r = 1, .g = 1, .b = 1, .a = 3 } // ZERO, ZERO, ZERO, R
        else
            .{};
        const ivci = vk.ImageViewCreateInfo{
            .image = img,
            .format = fmt,
            .components = comps,
            .subresourceRange = .{ .aspectMask = aspect, .levelCount = 1, .layerCount = 1 },
        };
        var view: vk.ImageView = vk.NULL_HANDLE;
        if (create_iv(self.dev, &ivci, null, &view) != .success) return error.VkImageViewFailed;

        tex.vk_image = img;
        tex.vk_mem = mem;
        tex.vk_chunk_id = chunk_id;
        tex.vk_alloc_offset = bind_offset;
        tex.vk_alloc_size = alloc_size;
        tex.vk_view = view;
        tex.vk_fmt = fmt;
        tex.has_stencil = want_stencil;
        tex.vk_layout = .undefined;
        // Ensure non-RT sampled textures upload their initialized CPU contents instead of sampling uninitialized VRAM.
        if (!is_depth and !is_rt) {
            tex.gpu_dirty = true;
        }
    }

    fn ensureViewImageView(
        self: *GpuDevice,
        view_opt: ?*res.View,
        tex: *res.Texture2D,
        is_depth: bool,
    ) struct { view: vk.ImageView, fmt: vk.Format } {
        const base_fmt: vk.Format = if (tex.vk_fmt != .undefined) tex.vk_fmt else .r8g8b8a8_unorm;
        const v = view_opt orelse return .{ .view = tex.vk_view, .fmt = base_fmt };
        if (is_depth) return .{ .view = tex.vk_view, .fmt = base_fmt };
        const is_depth_tex = (base_fmt == .d32_sfloat or base_fmt == .d32_sfloat_s8_uint or base_fmt == .d24_unorm_s8_uint or base_fmt == .d16_unorm);
        if (is_depth_tex and v.kind == .srv) {
            if (v.vk_view != vk.NULL_HANDLE and v.vk_view_fmt == base_fmt) {
                return .{ .view = v.vk_view, .fmt = base_fmt };
            }
            const create_iv = self.loader.vkCreateImageView orelse return .{ .view = tex.vk_view, .fmt = base_fmt };
            const srv_aspect: u32 = if (v.srv_desc.Format == .X24_TYPELESS_G8_UINT or v.srv_desc.Format == .X32_TYPELESS_G8X24_UINT)
                vk.ImageAspectFlags.STENCIL
            else
                vk.ImageAspectFlags.DEPTH;
            const ivci = vk.ImageViewCreateInfo{
                .image = tex.vk_image,
                .format = base_fmt,
                .subresourceRange = .{ .aspectMask = srv_aspect, .levelCount = 1, .layerCount = 1 },
            };
            var iv: vk.ImageView = vk.NULL_HANDLE;
            if (create_iv(self.dev, &ivci, null, &iv) == .success and iv != vk.NULL_HANDLE) {
                v.vk_view = iv;
                v.vk_view_fmt = base_fmt;
                return .{ .view = iv, .fmt = base_fmt };
            }
            return .{ .view = tex.vk_view, .fmt = base_fmt };
        }
        const view_dxgi = switch (v.kind) {
            .rtv => v.rtv_desc.Format,
            .srv => v.srv_desc.Format,
            .uav => v.uav_desc.Format,
            .dsv => v.dsv_desc.Format,
        };
        const desired_raw = dxgi.toVkFormat(view_dxgi);
        const desired: vk.Format = if (desired_raw == .undefined) base_fmt else desired_raw;
        if (desired == base_fmt) return .{ .view = tex.vk_view, .fmt = base_fmt };
        if (v.vk_view != vk.NULL_HANDLE and v.vk_view_fmt == desired) {
            return .{ .view = v.vk_view, .fmt = desired };
        }
        const create_iv = self.loader.vkCreateImageView orelse return .{ .view = tex.vk_view, .fmt = base_fmt };
        const comps: vk.ComponentMapping = if (view_dxgi == .A8_UNORM or tex.desc.Format == .A8_UNORM)
            .{ .r = 1, .g = 1, .b = 1, .a = 3 }
        else
            .{};
        const ivci = vk.ImageViewCreateInfo{
            .image = tex.vk_image,
            .format = desired,
            .components = comps,
            .subresourceRange = .{ .aspectMask = vk.ImageAspectFlags.COLOR, .levelCount = 1, .layerCount = 1 },
        };
        var iv: vk.ImageView = vk.NULL_HANDLE;
        if (create_iv(self.dev, &ivci, null, &iv) == .success and iv != vk.NULL_HANDLE) {
            v.vk_view = iv;
            v.vk_view_fmt = desired;
            return .{ .view = iv, .fmt = desired };
        }
        return .{ .view = tex.vk_view, .fmt = base_fmt };
    }

    fn ensureShaderModule(self: *GpuDevice, sh: *res.Shader) !vk.ShaderModule {
        if (sh.vk_module != vk.NULL_HANDLE) return sh.vk_module;
        var words = sh.spirvWords();
        if (words.len == 0) return error.NoSpirv;

        // If the physical device lacks shaderDemoteToHelperInvocation and this shader uses
        // Capability DemoteToHelperInvocation, re-emit with the OpKill fallback.
        var fallback_words: ?[]u32 = null;
        defer if (fallback_words) |fw| std.heap.page_allocator.free(fw);
        if (!self.features.shader_demote_to_helper_invocation and spirv.spirvUsesDemoteCapability(words)) {
            const bc = sh.bytecodeSlice();
            if (bc.len >= 32 and std.mem.eql(u8, bc[0..4], "DXBC")) {
                if (shader_compiler.compileDxbcToSpirvWithOptions(std.heap.page_allocator, bc, .{
                    .supports_demote_to_helper_invocation = false,
                })) |fw| {
                    fallback_words = fw;
                    words = fw;
                } else |_| {}
            }
        }

        const create_sh = self.loader.vkCreateShaderModule orelse return error.MissingVulkanFn;
        const smci = vk.ShaderModuleCreateInfo{ .codeSize = words.len * 4, .pCode = words.ptr };
        var mod: vk.ShaderModule = vk.NULL_HANDLE;
        const sh_res = create_sh(self.dev, &smci, null, &mod);
        if (sh_res != .success) {
            trace.log("bitters-vk: vkCreateShaderModule failed res={d} kind={s} words={d}\n", .{ @intFromEnum(sh_res), @tagName(sh.kind), words.len });
            return error.VkShaderFailed;
        }
        sh.vk_module = mod;
        return mod;
    }

    fn ensureSampler(self: *GpuDevice, so_opt: ?*res.StateObject) vk.Sampler {
        const so = so_opt orelse return self.default_sampler;
        if (so.vk_sampler != vk.NULL_HANDLE) return so.vk_sampler;
        const cs = self.loader.vkCreateSampler orelse return self.default_sampler;
        const sd = so.sampler_desc;
        const flt = d3dFilterToVk(sd.Filter);
        const is_cmp = (sd.Filter & 0x80) != 0;
        const want_aniso = (sd.Filter & 0x40) != 0 or sd.MaxAnisotropy > 1;
        const enable_aniso = self.features.sampler_anisotropy and want_aniso;
        const max_aniso: f32 = if (enable_aniso)
            std.math.clamp(@as(f32, @floatFromInt(@max(sd.MaxAnisotropy, 1))), 1.0, self.features.max_sampler_anisotropy)
        else
            1.0;
        const sci = vk.SamplerCreateInfo{
            .magFilter = flt.mag,
            .minFilter = flt.min,
            .mipmapMode = flt.mip,
            .addressModeU = d3dAddressModeToVk(sd.AddressU),
            .addressModeV = d3dAddressModeToVk(sd.AddressV),
            .addressModeW = d3dAddressModeToVk(sd.AddressW),
            .mipLodBias = sd.MipLODBias,
            .anisotropyEnable = if (enable_aniso) vk.TRUE else vk.FALSE,
            .maxAnisotropy = max_aniso,
            .compareEnable = if (is_cmp) vk.TRUE else vk.FALSE,
            .compareOp = if (is_cmp) d3dCompareFuncToVk(sd.ComparisonFunc) else 0,
        };
        var s: vk.Sampler = vk.NULL_HANDLE;
        if (cs(self.dev, &sci, null, &s) == .success and s != vk.NULL_HANDLE) {
            so.vk_sampler = s;
            return s;
        }
        return self.default_sampler;
    }

    fn resetDescriptorPoolForSlot(self: *GpuDevice, slot_idx: usize) void {
        const slot = &self.slots[slot_idx];
        if (slot.desc_sets_used == 0 or slot.desc_pool == vk.NULL_HANDLE) return;
        if (self.loader.vkResetDescriptorPool) |rdp| {
            if (rdp(self.dev, slot.desc_pool, 0) == .success) {
                slot.desc_sets_used = 0;
                return;
            }
        }
        if (self.loader.vkDestroyDescriptorPool) |ddp| ddp(self.dev, slot.desc_pool, null);
        slot.desc_pool = vk.NULL_HANDLE;
        _ = self.createDescriptorPoolForSlot(slot_idx);
    }

    fn oldestActiveEpoch(self: *const GpuDevice) u64 {
        var oldest = self.submit_epoch;
        for (self.slots) |slot| {
            if (slot.submitted and slot.epoch < oldest) oldest = slot.epoch;
        }
        return oldest;
    }

    fn hasAnySubmittedSlot(self: *const GpuDevice) bool {
        for (self.slots) |slot| {
            if (slot.submitted) return true;
        }
        return false;
    }

    fn pollCompletedSlots(self: *GpuDevice) void {
        const wait_fences = self.loader.vkWaitForFences orelse return;
        var freed_any = false;
        for (0..FRAMES_IN_FLIGHT) |si| {
            const slot = &self.slots[si];
            if (!slot.submitted) continue;
            if (wait_fences(self.dev, 1, @ptrCast(&slot.fence), vk.TRUE, 0) == .success) {
                slot.submitted = false;
                slot.ring_offset = 0;
                self.reclaimDeferredStagingForSlot(si);
                self.resetDescriptorPoolForSlot(si);
                freed_any = true;
            }
        }
        if (freed_any) self.drainRetiredBuffers(false);
    }

    fn waitSlot(self: *GpuDevice, slot_idx: usize) void {
        const slot = &self.slots[slot_idx];
        if (!slot.submitted) return;
        if (self.loader.vkWaitForFences) |wait_fences| {
            _ = wait_fences(self.dev, 1, @ptrCast(&slot.fence), vk.TRUE, std.math.maxInt(u64));
        }
        slot.submitted = false;
        slot.ring_offset = 0;
        self.reclaimDeferredStagingForSlot(slot_idx);
        self.resetDescriptorPoolForSlot(slot_idx);
        self.drainRetiredBuffers(false);
    }

    fn waitAllSubmittedFrames(self: *GpuDevice) void {
        for (0..FRAMES_IN_FLIGHT) |si| {
            self.waitSlot(si);
        }
    }

    /// Waits for the current frame slot if still in flight and recycles its
    /// staging buffers, dynamic upload ring, and descriptor pool before recording new commands.
    pub fn waitSubmittedFrame(self: *GpuDevice) void {
        self.waitSlot(self.cur_slot);
    }

    fn ensureFrameActive(self: *GpuDevice) !void {
        self.pollCompletedSlots();
        self.waitSlot(self.cur_slot);
        const slot = &self.slots[self.cur_slot];
        self.frame_cmd = slot.cmd;
        if (self.frame_active) return;
        const begin_cb = self.loader.vkBeginCommandBuffer orelse return error.MissingVulkanFn;
        if (slot.has_recorded) {
            if (self.loader.vkResetCommandBuffer) |rcb| {
                _ = rcb(slot.cmd, 0);
            }
        }
        const cbbi = vk.CommandBufferBeginInfo{ .flags = 0 };
        if (begin_cb(slot.cmd, &cbbi) != .success) return error.VkBeginCmdFailed;
        slot.has_recorded = true;
        self.frame_active = true;
        self.pending_draws = 0;
        self.pass_state.reset();
    }

    fn endActiveRendering(self: *GpuDevice) void {
        if (!self.rendering_active) return;
        if (self.loader.vkCmdEndRendering) |end_rend| {
            end_rend(self.frame_cmd);
        }
        self.rendering_active = false;
        self.active_rtv_count = 0;
        self.active_rtv_views = @splat(vk.NULL_HANDLE);
        self.active_rtv_images = @splat(vk.NULL_HANDLE);
        self.active_dsv_view = vk.NULL_HANDLE;
        self.active_dsv_image = vk.NULL_HANDLE;
        self.active_has_stencil = false;
        self.active_render_w = 0;
        self.active_render_h = 0;
        self.active_pipeline = vk.NULL_HANDLE;
        self.pass_state.reset();
    }

    fn isImageActiveAttachment(self: *const GpuDevice, img: vk.Image) bool {
        if (!self.rendering_active or img == vk.NULL_HANDLE) return false;
        if (self.active_dsv_image == img) return true;
        for (0..self.active_rtv_count) |i| {
            if (self.active_rtv_images[i] == img) return true;
        }
        return false;
    }

    /// Submits the currently batched command buffer to the GPU and waits for completion.
    pub fn flushFrame(self: *GpuDevice) void {
        if (!self.frame_active) {
            self.waitAllSubmittedFrames();
            return;
        }
        self.endActiveRendering();
        const end_cb = self.loader.vkEndCommandBuffer orelse return;
        const q_submit = self.loader.vkQueueSubmit orelse return;
        const wait_fences = self.loader.vkWaitForFences orelse return;
        const slot = &self.slots[self.cur_slot];

        _ = end_cb(slot.cmd);
        if (self.loader.vkResetFences) |rf| _ = rf(self.dev, 1, @ptrCast(&slot.fence));
        const submit = [_]vk.SubmitInfo{.{ .commandBufferCount = 1, .pCommandBuffers = @ptrCast(&slot.cmd) }};
        if (q_submit(self.queue, 1, &submit, slot.fence) == .success) {
            _ = wait_fences(self.dev, 1, @ptrCast(&slot.fence), vk.TRUE, std.math.maxInt(u64));
        }

        self.frame_active = false;
        slot.submitted = false;
        self.pending_draws = 0;
        self.total_flushes += 1;
        self.submit_epoch += 1;
        slot.ring_offset = 0;
        self.reclaimDeferredStagingForSlot(self.cur_slot);
        self.resetDescriptorPoolForSlot(self.cur_slot);
        self.waitAllSubmittedFrames();
        self.drainRetiredBuffers(false);
    }

    fn uploadTextureData(self: *GpuDevice, tex: *res.Texture2D) !void {
        self.endActiveRendering();
        const cmd_copy_b2i = self.loader.vkCmdCopyBufferToImage orelse return error.MissingVulkanFn;
        const cmd_barrier2 = self.loader.vkCmdPipelineBarrier2 orelse return error.MissingVulkanFn;
        const data = tex.slice();
        if (data.len == 0) {
            tex.gpu_dirty = false;
            return;
        }

        var src_buf: vk.Buffer = vk.NULL_HANDLE;
        var src_off: u64 = 0;
        if (data.len <= 4 * 1024 * 1024) {
            if (self.allocRingSlice(data, data.len)) |sl| {
                src_buf = sl.buf;
                src_off = sl.offset;
            }
        }
        if (src_buf == vk.NULL_HANDLE) {
            const stg = try self.createHostBuffer(vk.BufferUsageFlags.TRANSFER_SRC, data, data.len);
            try self.slots[self.cur_slot].deferred_staging.append(std.heap.page_allocator, stg);
            src_buf = stg.buf;
            src_off = 0;
        }

        _ = try self.frame_tracker.transitionImage(tex.vk_image, vk.ImageAspectFlags.COLOR, .{
            .layout = .transfer_dst_optimal,
            .stage = vk.PipelineStageFlags2.COPY,
            .access = vk.AccessFlags2.TRANSFER_WRITE,
            .is_write = true,
        });
        self.frame_tracker.flush(self.frame_cmd, cmd_barrier2);
        const region = [_]vk.BufferImageCopy{.{
            .bufferOffset = src_off,
            .imageExtent = .{ .width = tex.desc.Width, .height = tex.desc.Height, .depth = 1 },
        }};
        cmd_copy_b2i(self.frame_cmd, src_buf, tex.vk_image, .transfer_dst_optimal, 1, &region);
        tex.gpu_dirty = false;
        tex.vk_layout = .transfer_dst_optimal;
    }

    fn clearTextureIfPending(self: *GpuDevice, tex: *res.Texture2D) !void {
        if (!tex.pending_clear) return;
        self.endActiveRendering();
        const cmd_begin_rend = self.loader.vkCmdBeginRendering orelse return error.MissingVulkanFn;
        const cmd_end_rend = self.loader.vkCmdEndRendering orelse return error.MissingVulkanFn;
        const cmd_barrier2 = self.loader.vkCmdPipelineBarrier2 orelse return error.MissingVulkanFn;

        try self.ensurePersistentImage(tex, false, true);
        _ = try self.frame_tracker.transitionImage(tex.vk_image, vk.ImageAspectFlags.COLOR, .{
            .layout = .color_attachment_optimal,
            .stage = vk.PipelineStageFlags2.COLOR_ATTACHMENT_OUTPUT,
            .access = vk.AccessFlags2.COLOR_ATTACHMENT_WRITE,
            .is_write = true,
        });
        self.frame_tracker.flush(self.frame_cmd, cmd_barrier2);

        const color_att = [_]vk.RenderingAttachmentInfo{.{
            .imageView = tex.vk_view,
            .imageLayout = .color_attachment_optimal,
            .loadOp = .clear,
            .storeOp = .store,
            .clearValue = .{ .color = tex.clear_color },
        }};
        const rend_info = vk.RenderingInfo{
            .renderArea = .{ .offset = .{ .x = 0, .y = 0 }, .extent = .{ .width = tex.desc.Width, .height = tex.desc.Height } },
            .layerCount = 1,
            .colorAttachmentCount = 1,
            .pColorAttachments = &color_att,
            .pDepthAttachment = null,
        };
        cmd_begin_rend(self.frame_cmd, &rend_info);
        cmd_end_rend(self.frame_cmd);

        tex.vk_layout = .color_attachment_optimal;
        tex.pending_clear = false;
        tex.has_contents = true;
        tex.cpu_stale = true;
        tex.gpu_dirty = false;
    }

    /// Direct GPU-to-GPU blit from a D3D11 backbuffer Texture2D into a Vulkan swapchain image,
    /// submitting the entire frame + blit in a single async queue submit with zero CPU readback.
    pub fn presentBackbufferToImage(
        self: *GpuDevice,
        bb: *res.Texture2D,
        dst_img: vk.Image,
        dst_w: u32,
        dst_h: u32,
        wait_sem: vk.Semaphore,
        signal_sem: vk.Semaphore,
    ) bool {
        if (!self.wsi_enabled or dst_img == vk.NULL_HANDLE or dst_w == 0 or dst_h == 0) return false;
        if (bb.desc.Width == 0 or bb.desc.Height == 0) return false;
        const cmd_blit = self.loader.vkCmdBlitImage orelse return false;
        const cmd_barrier2 = self.loader.vkCmdPipelineBarrier2 orelse return false;
        const end_cb = self.loader.vkEndCommandBuffer orelse return false;
        const q_submit = self.loader.vkQueueSubmit orelse return false;

        self.ensureFrameActive() catch return false;
        self.endActiveRendering();
        self.ensurePersistentImage(bb, false, true) catch return false;

        if (bb.pending_clear) {
            self.clearTextureIfPending(bb) catch return false;
        } else if (bb.gpu_dirty and bb.has_contents) {
            self.uploadTextureData(bb) catch return false;
        } else if (bb.vk_layout == .undefined) {
            bb.pending_clear = true;
            bb.clear_color = .{ 0, 0, 0, 1 };
            self.clearTextureIfPending(bb) catch return false;
        }

        _ = self.frame_tracker.transitionImage(bb.vk_image, vk.ImageAspectFlags.COLOR, .{
            .layout = .transfer_src_optimal,
            .stage = vk.PipelineStageFlags2.BLIT,
            .access = vk.AccessFlags2.TRANSFER_READ,
            .is_write = false,
        }) catch return false;
        self.frame_tracker.flush(self.frame_cmd, cmd_barrier2);

        const dst_pre = [_]vk.ImageMemoryBarrier2{.{
            .srcStageMask = vk.PipelineStageFlags2.TOP_OF_PIPE,
            .srcAccessMask = vk.AccessFlags2.NONE,
            .dstStageMask = vk.PipelineStageFlags2.BLIT,
            .dstAccessMask = vk.AccessFlags2.TRANSFER_WRITE,
            .oldLayout = .undefined,
            .newLayout = .transfer_dst_optimal,
            .image = dst_img,
            .subresourceRange = .{ .aspectMask = vk.ImageAspectFlags.COLOR },
        }};
        const dep_pre = vk.DependencyInfo{
            .imageMemoryBarrierCount = 1,
            .pImageMemoryBarriers = &dst_pre,
        };
        cmd_barrier2(self.frame_cmd, &dep_pre);

        const blit_region = [_]vk.ImageBlit{.{
            .srcSubresource = .{ .aspectMask = vk.ImageAspectFlags.COLOR, .mipLevel = 0, .baseArrayLayer = 0, .layerCount = 1 },
            .srcOffsets = .{
                .{ .x = 0, .y = 0, .z = 0 },
                .{ .x = @intCast(bb.desc.Width), .y = @intCast(bb.desc.Height), .z = 1 },
            },
            .dstSubresource = .{ .aspectMask = vk.ImageAspectFlags.COLOR, .mipLevel = 0, .baseArrayLayer = 0, .layerCount = 1 },
            .dstOffsets = .{
                .{ .x = 0, .y = 0, .z = 0 },
                .{ .x = @intCast(dst_w), .y = @intCast(dst_h), .z = 1 },
            },
        }};
        const filter: u32 = if (bb.desc.Width == dst_w and bb.desc.Height == dst_h) 0 else 1;
        cmd_blit(self.frame_cmd, bb.vk_image, .transfer_src_optimal, dst_img, .transfer_dst_optimal, 1, &blit_region, filter);
        bb.vk_layout = .transfer_src_optimal;

        const dst_post = [_]vk.ImageMemoryBarrier2{.{
            .srcStageMask = vk.PipelineStageFlags2.BLIT,
            .srcAccessMask = vk.AccessFlags2.TRANSFER_WRITE,
            .dstStageMask = vk.PipelineStageFlags2.BOTTOM_OF_PIPE,
            .dstAccessMask = vk.AccessFlags2.NONE,
            .oldLayout = .transfer_dst_optimal,
            .newLayout = .present_src_khr,
            .image = dst_img,
            .subresourceRange = .{ .aspectMask = vk.ImageAspectFlags.COLOR },
        }};
        const dep_post = vk.DependencyInfo{
            .imageMemoryBarrierCount = 1,
            .pImageMemoryBarriers = &dst_post,
        };
        cmd_barrier2(self.frame_cmd, &dep_post);

        const slot = &self.slots[self.cur_slot];
        _ = end_cb(slot.cmd);
        if (self.loader.vkResetFences) |rf| _ = rf(self.dev, 1, @ptrCast(&slot.fence));

        const wait_stage = [_]u32{0x0000_1000}; // VK_PIPELINE_STAGE_TRANSFER_BIT
        const submit = [_]vk.SubmitInfo{.{
            .waitSemaphoreCount = if (wait_sem != vk.NULL_HANDLE) 1 else 0,
            .pWaitSemaphores = if (wait_sem != vk.NULL_HANDLE) @ptrCast(&wait_sem) else null,
            .pWaitDstStageMask = if (wait_sem != vk.NULL_HANDLE) &wait_stage else null,
            .commandBufferCount = 1,
            .pCommandBuffers = @ptrCast(&slot.cmd),
            .signalSemaphoreCount = if (signal_sem != vk.NULL_HANDLE) 1 else 0,
            .pSignalSemaphores = if (signal_sem != vk.NULL_HANDLE) @ptrCast(&signal_sem) else null,
        }};
        if (q_submit(self.queue, 1, &submit, slot.fence) != .success) {
            self.frame_active = false;
            slot.submitted = false;
            return false;
        }

        self.frame_active = false;
        slot.submitted = true;
        slot.epoch = self.submit_epoch;
        self.pending_draws = 0;
        self.total_flushes += 1;
        self.submit_epoch += 1;
        self.cur_slot = (self.cur_slot + 1) % self.activeSlotCount();
        self.frame_cmd = self.slots[self.cur_slot].cmd;
        return true;
    }

    /// Records a GPU-to-GPU blit copy between two uncompressed color Texture2D resources
    /// without stalling or reading back to CPU memory.
    pub fn copyTextureGpu(
        self: *GpuDevice,
        dst: *res.Texture2D,
        src: *res.Texture2D,
        dst_x: u32,
        dst_y: u32,
        src_x: u32,
        src_y: u32,
        copy_w: u32,
        copy_h: u32,
    ) bool {
        if (copy_w == 0 or copy_h == 0) return false;
        if (dst.desc.Usage == .STAGING or src.desc.Usage == .STAGING) return false;
        const src_layout = d3d.formatRowPitchAndRows(src.desc.Format, src.desc.Width, src.desc.Height);
        const dst_layout = d3d.formatRowPitchAndRows(dst.desc.Format, dst.desc.Width, dst.desc.Height);
        if (src_layout.block_dim != 1 or dst_layout.block_dim != 1) return false;
        if ((src.desc.BindFlags & 0x40) != 0 or (dst.desc.BindFlags & 0x40) != 0) return false; // skip DSV
        const cmd_blit = self.loader.vkCmdBlitImage orelse return false;
        const cmd_barrier2 = self.loader.vkCmdPipelineBarrier2 orelse return false;

        self.ensureFrameActive() catch return false;
        self.endActiveRendering();
        self.ensurePersistentImage(src, false, (src.desc.BindFlags & 0x20) != 0) catch return false;
        self.ensurePersistentImage(dst, false, (dst.desc.BindFlags & 0x20) != 0) catch return false;

        if (src.pending_clear) {
            self.clearTextureIfPending(src) catch return false;
        } else if (src.gpu_dirty and src.has_contents) {
            self.uploadTextureData(src) catch return false;
        }

        const full_dst = (dst_x == 0 and dst_y == 0 and copy_w == dst.desc.Width and copy_h == dst.desc.Height);
        if (!full_dst) {
            if (dst.pending_clear) {
                self.clearTextureIfPending(dst) catch return false;
            } else if (dst.gpu_dirty and dst.has_contents) {
                self.uploadTextureData(dst) catch return false;
            }
        }

        _ = self.frame_tracker.transitionImage(src.vk_image, vk.ImageAspectFlags.COLOR, .{
            .layout = .transfer_src_optimal,
            .stage = vk.PipelineStageFlags2.BLIT,
            .access = vk.AccessFlags2.TRANSFER_READ,
            .is_write = false,
        }) catch return false;
        _ = self.frame_tracker.transitionImage(dst.vk_image, vk.ImageAspectFlags.COLOR, .{
            .layout = .transfer_dst_optimal,
            .stage = vk.PipelineStageFlags2.BLIT,
            .access = vk.AccessFlags2.TRANSFER_WRITE,
            .is_write = true,
        }) catch return false;
        self.frame_tracker.flush(self.frame_cmd, cmd_barrier2);

        const region = [_]vk.ImageBlit{.{
            .srcSubresource = .{ .aspectMask = vk.ImageAspectFlags.COLOR, .mipLevel = 0, .baseArrayLayer = 0, .layerCount = 1 },
            .srcOffsets = .{
                .{ .x = @intCast(src_x), .y = @intCast(src_y), .z = 0 },
                .{ .x = @intCast(src_x + copy_w), .y = @intCast(src_y + copy_h), .z = 1 },
            },
            .dstSubresource = .{ .aspectMask = vk.ImageAspectFlags.COLOR, .mipLevel = 0, .baseArrayLayer = 0, .layerCount = 1 },
            .dstOffsets = .{
                .{ .x = @intCast(dst_x), .y = @intCast(dst_y), .z = 0 },
                .{ .x = @intCast(dst_x + copy_w), .y = @intCast(dst_y + copy_h), .z = 1 },
            },
        }};
        cmd_blit(self.frame_cmd, src.vk_image, .transfer_src_optimal, dst.vk_image, .transfer_dst_optimal, 1, &region, 0);
        src.vk_layout = .transfer_src_optimal;
        dst.vk_layout = .transfer_dst_optimal;
        dst.pending_clear = false;
        dst.has_contents = true;
        dst.gpu_dirty = false;
        dst.cpu_stale = true;
        return true;
    }

    /// Ensures any batched GPU draws to `tex` are flushed and copies its VRAM contents into `tex.slice()`.
    pub fn readbackTextureToCpu(self: *GpuDevice, tex: *res.Texture2D) void {
        if (!tex.cpu_stale and !self.frame_active and !self.hasAnySubmittedSlot()) return;
        if (tex.pending_clear) {
            if (tex.desc.Format == .R8G8B8A8_UNORM or tex.desc.Format == .R8G8B8A8_UNORM_SRGB or tex.desc.Format == .R8G8B8A8_TYPELESS or
                tex.desc.Format == .B8G8R8A8_UNORM or tex.desc.Format == .B8G8R8A8_UNORM_SRGB or tex.desc.Format == .B8G8R8A8_TYPELESS)
            {
                const r: u8 = @intFromFloat(std.math.clamp(tex.clear_color[0], 0.0, 1.0) * 255.0);
                const g: u8 = @intFromFloat(std.math.clamp(tex.clear_color[1], 0.0, 1.0) * 255.0);
                const b: u8 = @intFromFloat(std.math.clamp(tex.clear_color[2], 0.0, 1.0) * 255.0);
                const a: u8 = @intFromFloat(std.math.clamp(tex.clear_color[3], 0.0, 1.0) * 255.0);
                const is_bgra = tex.desc.Format == .B8G8R8A8_UNORM or tex.desc.Format == .B8G8R8A8_UNORM_SRGB or tex.desc.Format == .B8G8R8A8_TYPELESS;
                const px: [4]u8 = if (is_bgra) .{ b, g, r, a } else .{ r, g, b, a };
                const buf = tex.slice();
                var i: usize = 0;
                while (i + 4 <= buf.len) : (i += 4) {
                    buf[i..][0..4].* = px;
                }
            }
            tex.cpu_stale = false;
            return;
        }
        if (tex.vk_image == vk.NULL_HANDLE) {
            self.flushFrame();
            return;
        }

        const cmd_copy_i2b = self.loader.vkCmdCopyImageToBuffer orelse {
            self.flushFrame();
            return;
        };
        const cmd_barrier2 = self.loader.vkCmdPipelineBarrier2 orelse {
            self.flushFrame();
            return;
        };
        const map_mem = self.loader.vkMapMemory orelse {
            self.flushFrame();
            return;
        };
        const unmap_mem = self.loader.vkUnmapMemory orelse {
            self.flushFrame();
            return;
        };

        const fb_bytes: u64 = @as(u64, tex.row_pitch) * tex.desc.Height;
        if (fb_bytes == 0) {
            self.flushFrame();
            return;
        }

        self.ensureFrameActive() catch return;
        self.endActiveRendering();

        var rb_buf = self.createHostBufferInDomain(.host_cached_readback, vk.BufferUsageFlags.TRANSFER_DST, null, fb_bytes) catch {
            self.flushFrame();
            return;
        };
        defer self.destroyTempBuffer(&rb_buf);

        // Transition image from current tracked layout to TRANSFER_SRC_OPTIMAL and copy to staging.
        _ = self.frame_tracker.transitionImage(tex.vk_image, vk.ImageAspectFlags.COLOR, .{
            .layout = .transfer_src_optimal,
            .stage = vk.PipelineStageFlags2.COPY,
            .access = vk.AccessFlags2.TRANSFER_READ,
            .is_write = false,
        }) catch {};
        self.frame_tracker.flush(self.frame_cmd, cmd_barrier2);

        const copy_region = [_]vk.BufferImageCopy{.{
            .imageExtent = .{ .width = tex.desc.Width, .height = tex.desc.Height, .depth = 1 },
        }};
        cmd_copy_i2b(self.frame_cmd, tex.vk_image, .transfer_src_optimal, rb_buf.buf, 1, &copy_region);
        tex.vk_layout = .transfer_src_optimal;

        // Flush the whole frame + readback copy in a single submission!
        self.flushFrame();

        if (rb_buf.mapped) |src| {
            const dst = tex.slice();
            const n = @min(dst.len, @as(usize, @intCast(fb_bytes)));
            @memcpy(dst[0..n], src[0..n]);
        } else {
            var mapped: ?*anyopaque = null;
            if (map_mem(self.dev, rb_buf.mem, 0, fb_bytes, 0, &mapped) == .success and mapped != null) {
                const src: [*]const u8 = @ptrCast(mapped.?);
                const dst = tex.slice();
                const n = @min(dst.len, @as(usize, @intCast(fb_bytes)));
                @memcpy(dst[0..n], src[0..n]);
                unmap_mem(self.dev, rb_buf.mem);
            }
        }
        tex.cpu_stale = false;
        tex.gpu_dirty = false;
        tex.has_contents = true;
    }

    /// Records a draw call into the active frame command buffer using cached pipelines & persistent GPU resources.
    pub fn recordDraw(self: *GpuDevice, state: *const DrawState) !void {
        if (state.count == 0 or state.instance_count == 0) return;
        const ref_tex = (if (state.rtv_count > 0) state.rtv_texs[0] else null) orelse state.dsv_tex orelse return;
        const width = ref_tex.desc.Width;
        const height = ref_tex.desc.Height;
        if (width == 0 or height == 0) return;

        const cur_s = &self.slots[self.cur_slot];
        if (self.pending_draws >= MAX_DRAWS_PER_BATCH or
            cur_s.desc_sets_used >= DESCRIPTOR_POOL_MAX_SETS - 16 or
            (cur_s.ring_size > DYNAMIC_RING_HEADROOM and cur_s.ring_size - cur_s.ring_offset < DYNAMIC_RING_HEADROOM))
        {
            self.flushFrame();
        }

        const create_dsl = self.loader.vkCreateDescriptorSetLayout orelse return error.MissingVulkanFn;
        const alloc_ds = self.loader.vkAllocateDescriptorSets orelse return error.MissingVulkanFn;
        const update_ds = self.loader.vkUpdateDescriptorSets orelse return error.MissingVulkanFn;
        const create_pl = self.loader.vkCreatePipelineLayout orelse return error.MissingVulkanFn;
        const create_gp = self.loader.vkCreateGraphicsPipelines orelse return error.MissingVulkanFn;
        const cmd_begin_rend = self.loader.vkCmdBeginRendering orelse return error.MissingVulkanFn;
        if (self.loader.vkCmdEndRendering == null) return error.MissingVulkanFn;
        const cmd_bind_pipe = self.loader.vkCmdBindPipeline orelse return error.MissingVulkanFn;
        const cmd_bind_ds = self.loader.vkCmdBindDescriptorSets orelse return error.MissingVulkanFn;
        const cmd_vp = self.loader.vkCmdSetViewport orelse return error.MissingVulkanFn;
        const cmd_sc = self.loader.vkCmdSetScissor orelse return error.MissingVulkanFn;
        const cmd_vb = self.loader.vkCmdBindVertexBuffers orelse return error.MissingVulkanFn;
        const cmd_ib = self.loader.vkCmdBindIndexBuffer orelse return error.MissingVulkanFn;
        const cmd_draw = self.loader.vkCmdDraw orelse return error.MissingVulkanFn;
        const cmd_draw_idx = self.loader.vkCmdDrawIndexed orelse return error.MissingVulkanFn;
        const cmd_barrier2 = self.loader.vkCmdPipelineBarrier2 orelse return error.MissingVulkanFn;

        const vs_mod = try self.ensureShaderModule(state.vs);
        const ps_mod: vk.ShaderModule = if (state.ps) |ps| try self.ensureShaderModule(ps) else vk.NULL_HANDLE;

        try self.ensureFrameActive();

        // 1. Sync persistent or dynamic ring vertex & index buffers.
        var bound_vb_handles: [MAX_BOUND_VBS]vk.Buffer = @splat(vk.NULL_HANDLE);
        var bound_vb_offs: [MAX_BOUND_VBS]u64 = @splat(0);
        var max_vb_slot: u32 = 0;
        for (0..MAX_BOUND_VBS) |s| {
            if (state.vbs[s]) |vb| {
                const resolved = try self.resolveBufferForDraw(vb);
                bound_vb_handles[s] = resolved.buffer;
                bound_vb_offs[s] = resolved.base_offset + state.vb_offsets[s];
                max_vb_slot = @intCast(s + 1);
            }
        }
        var vk_ib: vk.Buffer = vk.NULL_HANDLE;
        var vk_ib_offset: u64 = 0;
        if (state.indexed) {
            const ib = state.ib orelse return error.MissingIndexBuffer;
            const resolved = try self.resolveBufferForDraw(ib);
            vk_ib = resolved.buffer;
            vk_ib_offset = resolved.base_offset + state.ib_offset;
        }

        // 2. Sync persistent VS + PS CBs, SRV textures, SRV storage buffers, and samplers with stage-separated bindings.
        const max_descs = MAX_BOUND_CBS * 2 + MAX_BOUND_SRVS * 4;
        var dsl_bindings: [max_descs]vk.DescriptorSetLayoutBinding = undefined;
        var dsl_count: u32 = 0;
        var writes: [max_descs]vk.WriteDescriptorSet = undefined;
        var write_count: u32 = 0;

        var vs_cb_infos: [MAX_BOUND_CBS]vk.DescriptorBufferInfo = @splat(.{});
        var ps_cb_infos: [MAX_BOUND_CBS]vk.DescriptorBufferInfo = @splat(.{});
        var vs_srv_infos: [MAX_BOUND_SRVS]vk.DescriptorImageInfo = @splat(.{});
        var vs_ssbo_infos: [MAX_BOUND_SRVS]vk.DescriptorBufferInfo = @splat(.{});
        var vs_samp_infos: [MAX_BOUND_SRVS]vk.DescriptorImageInfo = @splat(.{});
        var ps_srv_infos: [MAX_BOUND_SRVS]vk.DescriptorImageInfo = @splat(.{});
        var ps_ssbo_infos: [MAX_BOUND_SRVS]vk.DescriptorBufferInfo = @splat(.{});
        var ps_samp_infos: [MAX_BOUND_SRVS]vk.DescriptorImageInfo = @splat(.{});

        var cb_mask: u32 = 0;
        var srv_mask: u32 = 0;
        var ssbo_mask: u32 = 0;
        var samp_mask: u32 = 0;

        const ps_off = ir.BindingBase.fragment_offset;

        // Vertex Shader CBs (bindings 0..13)
        for (0..MAX_BOUND_CBS) |slot| {
            if (state.vs_cbs[slot]) |cb| {
                const resolved = try self.resolveBufferForDraw(cb);
                cb_mask |= (@as(u32, 1) << @intCast(slot));
                const off: u64 = @min(@as(u64, state.vs_cb_offsets[slot]), if (resolved.capacity > 16) resolved.capacity - 16 else 0);
                const rem: u64 = resolved.capacity - off;
                const rng: u64 = if (state.vs_cb_ranges[slot] > 0) @min(@as(u64, state.vs_cb_ranges[slot]), rem) else rem;
                vs_cb_infos[slot] = .{ .buffer = resolved.buffer, .offset = resolved.base_offset + off, .range = @max(rng, 16) };
                const b = ir.BindingBase.cbuffer + @as(u32, @intCast(slot));
                dsl_bindings[dsl_count] = .{
                    .binding = b,
                    .descriptorType = .uniform_buffer,
                    .descriptorCount = 1,
                    .stageFlags = vk.ShaderStageFlags.VERTEX,
                };
                dsl_count += 1;
                writes[write_count] = .{
                    .dstBinding = b,
                    .descriptorCount = 1,
                    .descriptorType = .uniform_buffer,
                    .pBufferInfo = @ptrCast(&vs_cb_infos[slot]),
                };
                write_count += 1;
            }
            // Pixel Shader CBs (bindings 256..269)
            if (state.ps != null) {
                if (state.ps_cbs[slot]) |cb| {
                    const resolved = try self.resolveBufferForDraw(cb);
                    cb_mask |= (@as(u32, 1) << @intCast(slot + 16));
                    const off: u64 = @min(@as(u64, state.ps_cb_offsets[slot]), if (resolved.capacity > 16) resolved.capacity - 16 else 0);
                    const rem: u64 = resolved.capacity - off;
                    const rng: u64 = if (state.ps_cb_ranges[slot] > 0) @min(@as(u64, state.ps_cb_ranges[slot]), rem) else rem;
                    ps_cb_infos[slot] = .{ .buffer = resolved.buffer, .offset = resolved.base_offset + off, .range = @max(rng, 16) };
                    const b = ps_off + ir.BindingBase.cbuffer + @as(u32, @intCast(slot));
                    dsl_bindings[dsl_count] = .{
                        .binding = b,
                        .descriptorType = .uniform_buffer,
                        .descriptorCount = 1,
                        .stageFlags = vk.ShaderStageFlags.FRAGMENT,
                    };
                    dsl_count += 1;
                    writes[write_count] = .{
                        .dstBinding = b,
                        .descriptorCount = 1,
                        .descriptorType = .uniform_buffer,
                        .pBufferInfo = @ptrCast(&ps_cb_infos[slot]),
                    };
                    write_count += 1;
                }
            }
        }

        const Header = extern struct { lpVtbl: usize, tag: res.ResourceTag };
        // Vertex Shader SRVs (textures & storage buffers) & Samplers (bindings 16..31 / 144..159)
        var vs_srv_textures: [MAX_BOUND_SRVS]?*res.Texture2D = @splat(null);
        for (0..MAX_BOUND_SRVS) |slot| {
            if (state.vs_srvs[slot]) |srv| {
                if (srv.resource) |r_unk| {
                    const hdr: *const Header = @ptrCast(@alignCast(r_unk));
                    if (hdr.tag == .texture2d) {
                        const tex: *res.Texture2D = @ptrCast(@alignCast(r_unk));
                        const is_d = (tex.desc.BindFlags & 0x40) != 0 or isStencilFormat(tex.desc.Format) or tex.desc.Format == .D32_FLOAT or tex.desc.Format == .D16_UNORM;
                        const needs_prep = (tex.vk_image == vk.NULL_HANDLE) or
                            (!is_d and (tex.pending_clear or tex.gpu_dirty)) or
                            (tex.vk_layout != .shader_read_only_optimal) or
                            self.isImageActiveAttachment(tex.vk_image);
                        if (needs_prep) self.endActiveRendering();
                        try self.ensurePersistentImage(tex, is_d, false);
                        vs_srv_textures[slot] = tex;
                        srv_mask |= (@as(u32, 1) << @intCast(slot + 16));

                        if (!is_d) {
                            if (tex.pending_clear) {
                                try self.clearTextureIfPending(tex);
                            } else if (tex.gpu_dirty) {
                                try self.uploadTextureData(tex);
                            }
                        }
                        if (needs_prep or tex.vk_layout != .shader_read_only_optimal) {
                            const tex_aspect: u32 = if (tex.has_stencil)
                                (vk.ImageAspectFlags.DEPTH | vk.ImageAspectFlags.STENCIL)
                            else if (is_d)
                                vk.ImageAspectFlags.DEPTH
                            else
                                vk.ImageAspectFlags.COLOR;
                            _ = try self.frame_tracker.transitionImage(tex.vk_image, tex_aspect, .{
                                .layout = .shader_read_only_optimal,
                                .stage = vk.PipelineStageFlags2.VERTEX_SHADER | vk.PipelineStageFlags2.FRAGMENT_SHADER,
                                .access = vk.AccessFlags2.SHADER_SAMPLED_READ,
                                .is_write = false,
                            });
                            tex.vk_layout = .shader_read_only_optimal;
                        }

                        const vs_iv = self.ensureViewImageView(srv, tex, false);
                        vs_srv_infos[slot] = .{ .imageView = vs_iv.view, .imageLayout = .shader_read_only_optimal };
                        const b = ir.BindingBase.srv + @as(u32, @intCast(slot));
                        dsl_bindings[dsl_count] = .{ .binding = b, .descriptorType = .sampled_image, .descriptorCount = 1, .stageFlags = vk.ShaderStageFlags.VERTEX };
                        dsl_count += 1;
                        writes[write_count] = .{ .dstBinding = b, .descriptorCount = 1, .descriptorType = .sampled_image, .pImageInfo = @ptrCast(&vs_srv_infos[slot]) };
                        write_count += 1;
                    } else if (hdr.tag == .buffer) {
                        const buf: *res.Buffer = @ptrCast(@alignCast(r_unk));
                        const resolved = try self.resolveBufferForDraw(buf);
                        const elem_stride: u64 = if (buf.desc.StructureByteStride > 0)
                            buf.desc.StructureByteStride
                        else if (srv.srv_desc.Format != .UNKNOWN and srv.srv_desc.Format != .R32_TYPELESS)
                            @max(d3d.formatBytesPerPixel(srv.srv_desc.Format), 4)
                        else
                            4;
                        const raw_off: u64 = @as(u64, srv.srv_desc.u0) * elem_stride;
                        const off: u64 = if (raw_off < resolved.capacity) raw_off else 0;
                        const rem: u64 = resolved.capacity - off;
                        const req_rng: u64 = if (srv.srv_desc.u1 > 0) @as(u64, srv.srv_desc.u1) * elem_stride else rem;
                        const rng: u64 = @max(@min(req_rng, rem), 4);
                        ssbo_mask |= (@as(u32, 1) << @intCast(slot + 16));
                        vs_ssbo_infos[slot] = .{ .buffer = resolved.buffer, .offset = resolved.base_offset + off, .range = rng };
                        const b = ir.BindingBase.srv + @as(u32, @intCast(slot));
                        dsl_bindings[dsl_count] = .{ .binding = b, .descriptorType = .storage_buffer, .descriptorCount = 1, .stageFlags = vk.ShaderStageFlags.VERTEX };
                        dsl_count += 1;
                        writes[write_count] = .{ .dstBinding = b, .descriptorCount = 1, .descriptorType = .storage_buffer, .pBufferInfo = @ptrCast(&vs_ssbo_infos[slot]) };
                        write_count += 1;
                    }
                }
            }
            if (state.vs_samplers[slot] != null or vs_srv_textures[slot] != null) {
                const vk_s = self.ensureSampler(state.vs_samplers[slot]);
                if (vk_s != vk.NULL_HANDLE) {
                    samp_mask |= (@as(u32, 1) << @intCast(slot + 16));
                    vs_samp_infos[slot] = .{ .sampler = vk_s };
                    const b = ir.BindingBase.sampler + @as(u32, @intCast(slot));
                    dsl_bindings[dsl_count] = .{ .binding = b, .descriptorType = .sampler, .descriptorCount = 1, .stageFlags = vk.ShaderStageFlags.VERTEX };
                    dsl_count += 1;
                    writes[write_count] = .{ .dstBinding = b, .descriptorCount = 1, .descriptorType = .sampler, .pImageInfo = @ptrCast(&vs_samp_infos[slot]) };
                    write_count += 1;
                }
            }
        }

        // Pixel Shader SRVs (textures & storage buffers) & Samplers (bindings 272..287 / 400..415)
        var srv_textures: [MAX_BOUND_SRVS]?*res.Texture2D = @splat(null);
        if (state.ps != null) {
            for (0..MAX_BOUND_SRVS) |slot| {
                if (state.ps_srvs[slot]) |srv| {
                    if (srv.resource) |r_unk| {
                        const hdr: *const Header = @ptrCast(@alignCast(r_unk));
                        if (hdr.tag == .texture2d) {
                            const tex: *res.Texture2D = @ptrCast(@alignCast(r_unk));
                            const is_d = (tex.desc.BindFlags & 0x40) != 0 or isStencilFormat(tex.desc.Format) or tex.desc.Format == .D32_FLOAT or tex.desc.Format == .D16_UNORM;
                            const needs_prep = (tex.vk_image == vk.NULL_HANDLE) or
                                (!is_d and (tex.pending_clear or tex.gpu_dirty)) or
                                (tex.vk_layout != .shader_read_only_optimal) or
                                self.isImageActiveAttachment(tex.vk_image);
                            if (needs_prep) self.endActiveRendering();
                            try self.ensurePersistentImage(tex, is_d, false);
                            srv_textures[slot] = tex;
                            srv_mask |= (@as(u32, 1) << @intCast(slot));

                            if (!is_d) {
                                if (tex.pending_clear) {
                                    try self.clearTextureIfPending(tex);
                                } else if (tex.gpu_dirty) {
                                    try self.uploadTextureData(tex);
                                }
                            }
                            if (needs_prep or tex.vk_layout != .shader_read_only_optimal) {
                                const tex_aspect: u32 = if (tex.has_stencil)
                                    (vk.ImageAspectFlags.DEPTH | vk.ImageAspectFlags.STENCIL)
                                else if (is_d)
                                    vk.ImageAspectFlags.DEPTH
                                else
                                    vk.ImageAspectFlags.COLOR;
                                _ = try self.frame_tracker.transitionImage(tex.vk_image, tex_aspect, .{
                                    .layout = .shader_read_only_optimal,
                                    .stage = vk.PipelineStageFlags2.VERTEX_SHADER | vk.PipelineStageFlags2.FRAGMENT_SHADER,
                                    .access = vk.AccessFlags2.SHADER_SAMPLED_READ,
                                    .is_write = false,
                                });
                                tex.vk_layout = .shader_read_only_optimal;
                            }

                            const ps_iv = self.ensureViewImageView(srv, tex, false);
                            ps_srv_infos[slot] = .{
                                .imageView = ps_iv.view,
                                .imageLayout = .shader_read_only_optimal,
                            };
                            const b = ps_off + ir.BindingBase.srv + @as(u32, @intCast(slot));
                            dsl_bindings[dsl_count] = .{
                                .binding = b,
                                .descriptorType = .sampled_image,
                                .descriptorCount = 1,
                                .stageFlags = vk.ShaderStageFlags.FRAGMENT,
                            };
                            dsl_count += 1;
                            writes[write_count] = .{
                                .dstBinding = b,
                                .descriptorCount = 1,
                                .descriptorType = .sampled_image,
                                .pImageInfo = @ptrCast(&ps_srv_infos[slot]),
                            };
                            write_count += 1;
                        } else if (hdr.tag == .buffer) {
                            const buf: *res.Buffer = @ptrCast(@alignCast(r_unk));
                            const resolved = try self.resolveBufferForDraw(buf);
                            const elem_stride: u64 = if (buf.desc.StructureByteStride > 0)
                                buf.desc.StructureByteStride
                            else if (srv.srv_desc.Format != .UNKNOWN and srv.srv_desc.Format != .R32_TYPELESS)
                                @max(d3d.formatBytesPerPixel(srv.srv_desc.Format), 4)
                            else
                                4;
                            const raw_off: u64 = @as(u64, srv.srv_desc.u0) * elem_stride;
                            const off: u64 = if (raw_off < resolved.capacity) raw_off else 0;
                            const rem: u64 = resolved.capacity - off;
                            const req_rng: u64 = if (srv.srv_desc.u1 > 0) @as(u64, srv.srv_desc.u1) * elem_stride else rem;
                            const rng: u64 = @max(@min(req_rng, rem), 4);
                            ssbo_mask |= (@as(u32, 1) << @intCast(slot));
                            ps_ssbo_infos[slot] = .{ .buffer = resolved.buffer, .offset = resolved.base_offset + off, .range = rng };
                            const b = ps_off + ir.BindingBase.srv + @as(u32, @intCast(slot));
                            dsl_bindings[dsl_count] = .{
                                .binding = b,
                                .descriptorType = .storage_buffer,
                                .descriptorCount = 1,
                                .stageFlags = vk.ShaderStageFlags.FRAGMENT,
                            };
                            dsl_count += 1;
                            writes[write_count] = .{
                                .dstBinding = b,
                                .descriptorCount = 1,
                                .descriptorType = .storage_buffer,
                                .pBufferInfo = @ptrCast(&ps_ssbo_infos[slot]),
                            };
                            write_count += 1;
                        }
                    }
                }

                if (state.ps_samplers[slot] != null or srv_textures[slot] != null) {
                    const vk_s = self.ensureSampler(state.ps_samplers[slot]);
                    if (vk_s != vk.NULL_HANDLE) {
                        samp_mask |= (@as(u32, 1) << @intCast(slot));
                        ps_samp_infos[slot] = .{ .sampler = vk_s };
                        const b = ps_off + ir.BindingBase.sampler + @as(u32, @intCast(slot));
                        dsl_bindings[dsl_count] = .{
                            .binding = b,
                            .descriptorType = .sampler,
                            .descriptorCount = 1,
                            .stageFlags = vk.ShaderStageFlags.FRAGMENT,
                        };
                        dsl_count += 1;
                        writes[write_count] = .{
                            .dstBinding = b,
                            .descriptorCount = 1,
                            .descriptorType = .sampler,
                            .pImageInfo = @ptrCast(&ps_samp_infos[slot]),
                        };
                        write_count += 1;
                    }
                }
            }
        }

        // 3. Ensure persistent RTV color images (+ optional DSV depth/stencil image) exist in VRAM
        //    and determine whether the active dynamic rendering pass can be coalesced across draws.
        const rtv_count: u32 = @min(state.rtv_count, MAX_BOUND_RTVS);
        var color_fmts: [MAX_BOUND_RTVS]vk.Format = @splat(.undefined);
        var color_views: [MAX_BOUND_RTVS]vk.ImageView = @splat(vk.NULL_HANDLE);
        var color_images: [MAX_BOUND_RTVS]vk.Image = @splat(vk.NULL_HANDLE);
        for (0..rtv_count) |i| {
            if (state.rtv_texs[i]) |rt_tex| {
                try self.ensurePersistentImage(rt_tex, false, true);
                const rt_iv = self.ensureViewImageView(state.rtv_views[i], rt_tex, false);
                color_fmts[i] = rt_iv.fmt;
                color_views[i] = rt_iv.view;
                color_images[i] = rt_tex.vk_image;
            }
        }

        const has_depth = state.dsv_tex != null;
        var has_stencil = false;
        var depth_fmt: vk.Format = .undefined;
        var dsv_view: vk.ImageView = vk.NULL_HANDLE;
        var dsv_image: vk.Image = vk.NULL_HANDLE;
        if (state.dsv_tex) |dtex| {
            try self.ensurePersistentImage(dtex, true, false);
            has_stencil = dtex.has_stencil;
            depth_fmt = dtex.vk_fmt;
            dsv_view = dtex.vk_view;
            dsv_image = dtex.vk_image;
        }

        var can_reuse_pass = self.rendering_active and
            !self.frame_tracker.hasPending() and
            self.active_rtv_count == rtv_count and
            self.active_render_w == width and
            self.active_render_h == height and
            self.active_has_stencil == has_stencil and
            self.active_dsv_view == dsv_view;
        if (can_reuse_pass) {
            for (0..rtv_count) |i| {
                if (self.active_rtv_views[i] != color_views[i]) {
                    can_reuse_pass = false;
                    break;
                }
                if (state.rtv_texs[i]) |rt_tex| {
                    if (rt_tex.pending_clear or
                        (rt_tex.gpu_dirty and rt_tex.has_contents) or
                        rt_tex.vk_layout != .color_attachment_optimal)
                    {
                        can_reuse_pass = false;
                        break;
                    }
                }
            }
        }
        if (can_reuse_pass) {
            if (state.dsv_tex) |dtex| {
                if (dtex.pending_clear or dtex.pending_stencil_clear or dtex.vk_layout != .depth_stencil_attachment_optimal) {
                    can_reuse_pass = false;
                }
            }
        }

        if (!can_reuse_pass) {
            self.endActiveRendering();
            for (0..rtv_count) |i| {
                if (state.rtv_texs[i]) |rt_tex| {
                    if (!rt_tex.pending_clear and rt_tex.gpu_dirty and rt_tex.has_contents) {
                        try self.uploadTextureData(rt_tex);
                    }
                    _ = try self.frame_tracker.transitionImage(rt_tex.vk_image, vk.ImageAspectFlags.COLOR, .{
                        .layout = .color_attachment_optimal,
                        .stage = vk.PipelineStageFlags2.COLOR_ATTACHMENT_OUTPUT,
                        .access = vk.AccessFlags2.COLOR_ATTACHMENT_WRITE | vk.AccessFlags2.COLOR_ATTACHMENT_READ,
                        .is_write = true,
                    });
                }
            }
            if (state.dsv_tex) |dtex| {
                const d_aspect: u32 = if (has_stencil)
                    (vk.ImageAspectFlags.DEPTH | vk.ImageAspectFlags.STENCIL)
                else
                    vk.ImageAspectFlags.DEPTH;
                _ = try self.frame_tracker.transitionImage(dtex.vk_image, d_aspect, .{
                    .layout = .depth_stencil_attachment_optimal,
                    .stage = vk.PipelineStageFlags2.EARLY_FRAGMENT_TESTS | vk.PipelineStageFlags2.LATE_FRAGMENT_TESTS,
                    .access = vk.AccessFlags2.DEPTH_STENCIL_ATTACHMENT_WRITE | vk.AccessFlags2.DEPTH_STENCIL_ATTACHMENT_READ,
                    .is_write = true,
                });
            }
            self.frame_tracker.flush(self.frame_cmd, cmd_barrier2);
        }

        const use_dyn_blend = self.loader.vkCmdSetBlendConstants != null;
        const use_dyn_stencil = self.loader.vkCmdSetStencilReference != null;
        const static_stencil_ref: ?u32 = if (!use_dyn_stencil and has_stencil) state.stencil_ref else null;

        // 4. Lookup or build cached VkPipeline + VkPipelineLayout + VkDescriptorSetLayout!
        const pkey = computePipelineKey(state, color_fmts[0..rtv_count], depth_fmt, has_stencil, cb_mask, srv_mask, ssbo_mask, samp_mask, static_stencil_ref);
        const cached: CachedPipeline = if (self.pipeline_cache.get(pkey)) |hit| blk: {
            self.pipeline_cache_hits += 1;
            break :blk hit;
        } else blk: {
            self.pipeline_cache_misses += 1;

            var dsl: vk.DescriptorSetLayout = vk.NULL_HANDLE;
            if (dsl_count > 0) {
                const dsl_ci = vk.DescriptorSetLayoutCreateInfo{
                    .bindingCount = dsl_count,
                    .pBindings = &dsl_bindings,
                };
                if (create_dsl(self.dev, &dsl_ci, null, &dsl) != .success) return error.VkDslFailed;
            }

            const plci = vk.PipelineLayoutCreateInfo{
                .setLayoutCount = if (dsl != vk.NULL_HANDLE) 1 else 0,
                .pSetLayouts = if (dsl != vk.NULL_HANDLE) @ptrCast(&dsl) else null,
            };
            var pipe_layout: vk.PipelineLayout = vk.NULL_HANDLE;
            if (create_pl(self.dev, &plci, null, &pipe_layout) != .success) return error.VkPipeLayoutFailed;

            var v_bindings: [MAX_BOUND_VBS]vk.VertexInputBindingDescription = undefined;
            var v_bind_count: u32 = 0;
            var slot_used: [MAX_BOUND_VBS]bool = @splat(false);
            var v_attrs: [16]vk.VertexInputAttributeDescription = undefined;
            var v_attr_count: u32 = 0;

            if (state.il) |il| {
                const n = @min(il.element_count, 16);
                for (0..n) |i| {
                    const elem = il.input_elements[i];
                    const slot = @min(elem.input_slot, MAX_BOUND_VBS - 1);
                    const vk_afmt = dxgi.toVkFormat(elem.format);
                    v_attrs[v_attr_count] = .{
                        .location = elem.location,
                        .binding = slot,
                        .format = if (vk_afmt == .undefined) .r32g32b32a32_sfloat else vk_afmt,
                        .offset = elem.byte_offset,
                    };
                    v_attr_count += 1;
                    if (!slot_used[slot]) {
                        slot_used[slot] = true;
                        v_bindings[v_bind_count] = .{
                            .binding = slot,
                            // Preserve stride == 0 (D3D11/Vulkan constant per-vertex attribute buffer).
                            .stride = state.vb_strides[slot],
                            .inputRate = elem.instance_step,
                        };
                        v_bind_count += 1;
                    }
                }
            }

            var stages: [2]vk.PipelineShaderStageCreateInfo = undefined;
            var stage_count: u32 = 1;
            stages[0] = .{ .stage = vk.ShaderStageFlags.VERTEX, .module = vs_mod, .pName = "main" };
            if (ps_mod != vk.NULL_HANDLE) {
                stages[1] = .{ .stage = vk.ShaderStageFlags.FRAGMENT, .module = ps_mod, .pName = "main" };
                stage_count = 2;
            }
            const vi = vk.PipelineVertexInputStateCreateInfo{
                .vertexBindingDescriptionCount = v_bind_count,
                .pVertexBindingDescriptions = if (v_bind_count > 0) &v_bindings else null,
                .vertexAttributeDescriptionCount = v_attr_count,
                .pVertexAttributeDescriptions = if (v_attr_count > 0) &v_attrs else null,
            };
            const ia = vk.PipelineInputAssemblyStateCreateInfo{ .topology = d3dTopologyToVk(state.topology) };
            const vp_state = vk.PipelineViewportStateCreateInfo{ .viewportCount = 1, .scissorCount = 1 };

            const rs_desc: d3d.D3D11_RASTERIZER_DESC = if (state.rasterizer) |r| r.rasterizer_desc else .{ .CullMode = 1 };
            const has_depth_bias = (rs_desc.DepthBias != 0) or (rs_desc.SlopeScaledDepthBias != 0.0);
            const rs = vk.PipelineRasterizationStateCreateInfo{
                .depthClampEnable = if (self.features.depth_clamp and rs_desc.DepthClipEnable == 0) vk.TRUE else vk.FALSE,
                .polygonMode = if (rs_desc.FillMode == 2 and self.features.fill_mode_non_solid) 1 else 0,
                .cullMode = d3dCullModeToVk(rs_desc.CullMode),
                // Negative viewport height preserves D3D11 screen-space winding:
                // VK_FRONT_FACE_COUNTER_CLOCKWISE = 0, VK_FRONT_FACE_CLOCKWISE = 1.
                .frontFace = if (rs_desc.FrontCounterClockwise != 0) 0 else 1,
                .depthBiasEnable = if (has_depth_bias) vk.TRUE else vk.FALSE,
                .depthBiasConstantFactor = @floatFromInt(rs_desc.DepthBias),
                .depthBiasClamp = if (self.features.depth_bias_clamp) rs_desc.DepthBiasClamp else 0.0,
                .depthBiasSlopeFactor = rs_desc.SlopeScaledDepthBias,
            };
            const ms = vk.PipelineMultisampleStateCreateInfo{
                .alphaToCoverageEnable = if (state.blend) |b| (if (b.blend_desc.AlphaToCoverageEnable != 0) vk.TRUE else vk.FALSE) else vk.FALSE,
            };

            const ds_desc: d3d.D3D11_DEPTH_STENCIL_DESC = if (state.depth_stencil) |d| d.depth_stencil_desc else .{
                .DepthEnable = if (has_depth) 1 else 0,
                .DepthWriteMask = if (has_depth) 1 else 0,
                .DepthFunc = 2,
            };
            const stencil_on = has_stencil and ds_desc.StencilEnable != 0;
            const front_op = vk.StencilOpState{
                .failOp = d3dStencilOpToVk(ds_desc.FrontFace.StencilFailOp),
                .passOp = d3dStencilOpToVk(ds_desc.FrontFace.StencilPassOp),
                .depthFailOp = d3dStencilOpToVk(ds_desc.FrontFace.StencilDepthFailOp),
                .compareOp = d3dCompareFuncToVk(ds_desc.FrontFace.StencilFunc),
                .compareMask = ds_desc.StencilReadMask,
                .writeMask = ds_desc.StencilWriteMask,
                .reference = state.stencil_ref,
            };
            const back_op = vk.StencilOpState{
                .failOp = d3dStencilOpToVk(ds_desc.BackFace.StencilFailOp),
                .passOp = d3dStencilOpToVk(ds_desc.BackFace.StencilPassOp),
                .depthFailOp = d3dStencilOpToVk(ds_desc.BackFace.StencilDepthFailOp),
                .compareOp = d3dCompareFuncToVk(ds_desc.BackFace.StencilFunc),
                .compareMask = ds_desc.StencilReadMask,
                .writeMask = ds_desc.StencilWriteMask,
                .reference = state.stencil_ref,
            };
            const ds = vk.PipelineDepthStencilStateCreateInfo{
                .depthTestEnable = if (has_depth and ds_desc.DepthEnable != 0) vk.TRUE else vk.FALSE,
                .depthWriteEnable = if (has_depth and ds_desc.DepthWriteMask != 0) vk.TRUE else vk.FALSE,
                .depthCompareOp = d3dCompareFuncToVk(ds_desc.DepthFunc),
                .stencilTestEnable = if (stencil_on) vk.TRUE else vk.FALSE,
                .front = front_op,
                .back = back_op,
            };

            var cb_atts: [MAX_BOUND_RTVS]vk.PipelineColorBlendAttachmentState = undefined;
            const indep_blend = if (state.blend) |b| b.blend_desc.IndependentBlendEnable != 0 else false;
            for (0..rtv_count) |i| {
                const rt_idx: usize = if (indep_blend) i else 0;
                const rt_blend = if (state.blend) |b| b.blend_desc.RenderTarget[rt_idx] else d3d.D3D11_RENDER_TARGET_BLEND_DESC{};
                cb_atts[i] = .{
                    .blendEnable = if (rt_blend.BlendEnable != 0) vk.TRUE else vk.FALSE,
                    .srcColorBlendFactor = d3dBlendFactorToVk(rt_blend.SrcBlend),
                    .dstColorBlendFactor = d3dBlendFactorToVk(rt_blend.DestBlend),
                    .colorBlendOp = d3dBlendOpToVk(rt_blend.BlendOp),
                    .srcAlphaBlendFactor = d3dBlendFactorToVk(rt_blend.SrcBlendAlpha),
                    .dstAlphaBlendFactor = d3dBlendFactorToVk(rt_blend.DestBlendAlpha),
                    .alphaBlendOp = d3dBlendOpToVk(rt_blend.BlendOpAlpha),
                    .colorWriteMask = rt_blend.RenderTargetWriteMask,
                };
            }
            const cb_state = vk.PipelineColorBlendStateCreateInfo{
                .attachmentCount = rtv_count,
                .pAttachments = if (rtv_count > 0) &cb_atts else null,
                .blendConstants = state.blend_factor,
            };
            var dyn_states: [4]vk.DynamicState = undefined;
            var dyn_count: u32 = 0;
            dyn_states[dyn_count] = .viewport;
            dyn_count += 1;
            dyn_states[dyn_count] = .scissor;
            dyn_count += 1;
            if (use_dyn_blend) {
                dyn_states[dyn_count] = .blend_constants;
                dyn_count += 1;
            }
            if (use_dyn_stencil) {
                dyn_states[dyn_count] = .stencil_reference;
                dyn_count += 1;
            }
            const dyn = vk.PipelineDynamicStateCreateInfo{ .dynamicStateCount = dyn_count, .pDynamicStates = &dyn_states };

            const pipe_rend = vk.PipelineRenderingCreateInfo{
                .colorAttachmentCount = rtv_count,
                .pColorAttachmentFormats = if (rtv_count > 0) &color_fmts else null,
                .depthAttachmentFormat = if (has_depth) depth_fmt else .undefined,
                .stencilAttachmentFormat = if (has_stencil) depth_fmt else .undefined,
            };
            const gpci = [_]vk.GraphicsPipelineCreateInfo{.{
                .pNext = &pipe_rend,
                .stageCount = stage_count,
                .pStages = &stages,
                .pVertexInputState = &vi,
                .pInputAssemblyState = &ia,
                .pViewportState = &vp_state,
                .pRasterizationState = &rs,
                .pMultisampleState = &ms,
                .pDepthStencilState = &ds,
                .pColorBlendState = &cb_state,
                .pDynamicState = &dyn,
                .layout = pipe_layout,
            }};
            var pipeline: vk.Pipeline = vk.NULL_HANDLE;
            const gp_res = create_gp(self.dev, self.vk_pipeline_cache, 1, &gpci, null, @ptrCast(&pipeline));
            if (gp_res != .success) {
                const ps_len = if (state.ps) |p| p.bytecode_len else 0;
                trace.log("bitters-vk: vkCreateGraphicsPipelines failed res={d} vs_len={d} ps_len={d}\n", .{ @intFromEnum(gp_res), state.vs.bytecode_len, ps_len });
                return error.VkPipelineFailed;
            }

            const entry = CachedPipeline{ .dsl = dsl, .layout = pipe_layout, .pipeline = pipeline };
            try self.pipeline_cache.put(std.heap.page_allocator, pkey, entry);
            break :blk entry;
        };

        // 5. Deduplicate or allocate & update descriptor set from the active frame slot's pool.
        const dedup_on = game_fixes.activeFlags().dedup_pass_state;
        var cur_sigs: [MAX_DESCS]DescBindingSig = undefined;
        if (write_count > 0) {
            for (0..write_count) |i| {
                const w = writes[i];
                if (w.pBufferInfo) |bi| {
                    cur_sigs[i] = .{
                        .binding = w.dstBinding,
                        .dtype = w.descriptorType,
                        .h0 = bi[0].buffer,
                        .v1 = bi[0].offset,
                        .v2 = bi[0].range,
                    };
                } else if (w.pImageInfo) |ii| {
                    cur_sigs[i] = .{
                        .binding = w.dstBinding,
                        .dtype = w.descriptorType,
                        .h0 = ii[0].imageView,
                        .v1 = ii[0].sampler,
                        .v2 = @intCast(@intFromEnum(ii[0].imageLayout)),
                    };
                } else {
                    cur_sigs[i] = .{ .binding = w.dstBinding, .dtype = w.descriptorType };
                }
            }
        }

        var dset: vk.DescriptorSet = vk.NULL_HANDLE;
        var reuse_bound_dset = false;
        if (cached.dsl != vk.NULL_HANDLE and write_count > 0) {
            if (can_reuse_pass and dedup_on and
                self.pass_state.dset_handle != vk.NULL_HANDLE and
                self.pass_state.dset_layout == cached.layout and
                self.pass_state.dset_count == write_count)
            {
                var same = true;
                for (0..write_count) |i| {
                    const a = cur_sigs[i];
                    const b = self.pass_state.dset_sigs[i];
                    if (a.binding != b.binding or a.dtype != b.dtype or a.h0 != b.h0 or a.v1 != b.v1 or a.v2 != b.v2) {
                        same = false;
                        break;
                    }
                }
                if (same) {
                    reuse_bound_dset = true;
                    self.desc_dedup_hits += 1;
                }
            }
            if (!reuse_bound_dset) {
                const slot = &self.slots[self.cur_slot];
                const dsai = vk.DescriptorSetAllocateInfo{
                    .descriptorPool = slot.desc_pool,
                    .descriptorSetCount = 1,
                    .pSetLayouts = @ptrCast(&cached.dsl),
                };
                if (alloc_ds(self.dev, &dsai, @ptrCast(&dset)) != .success) return error.VkAllocDsFailed;
                slot.desc_sets_used += 1;
                for (0..write_count) |i| writes[i].dstSet = dset;
                update_ds(self.dev, write_count, &writes, 0, null);
            }
        }

        // 6. Record Dynamic Rendering draw into active frame command buffer, coalescing
        //    consecutive draws that share the same render targets and depth/stencil attachment.
        if (!can_reuse_pass) {
            var color_atts: [MAX_BOUND_RTVS]vk.RenderingAttachmentInfo = undefined;
            for (0..rtv_count) |i| {
                if (state.rtv_texs[i]) |rt_tex| {
                    const color_load: vk.AttachmentLoadOp = if (rt_tex.pending_clear or rt_tex.vk_layout == .undefined)
                        .clear
                    else
                        .load;
                    const clear_rgba: [4]f32 = if (rt_tex.pending_clear) rt_tex.clear_color else .{ 0, 0, 0, 1 };
                    color_atts[i] = .{
                        .imageView = color_views[i],
                        .imageLayout = .color_attachment_optimal,
                        .loadOp = color_load,
                        .storeOp = .store,
                        .clearValue = .{ .color = clear_rgba },
                    };
                } else {
                    color_atts[i] = .{
                        .imageView = vk.NULL_HANDLE,
                        .imageLayout = .color_attachment_optimal,
                        .loadOp = .dont_care,
                        .storeOp = .dont_care,
                    };
                }
            }

            var depth_att = vk.RenderingAttachmentInfo{
                .imageView = dsv_view,
                .imageLayout = .depth_stencil_attachment_optimal,
                .loadOp = if (state.dsv_tex) |dt| (if (dt.pending_clear or dt.vk_layout == .undefined) .clear else .load) else .clear,
                .storeOp = .store,
                .clearValue = .{ .depthStencil = .{
                    .depth = if (state.dsv_tex) |dt| dt.clear_depth else 1.0,
                    .stencil = if (state.dsv_tex) |dt| dt.clear_stencil else 0,
                } },
            };
            var stencil_att = vk.RenderingAttachmentInfo{
                .imageView = dsv_view,
                .imageLayout = .depth_stencil_attachment_optimal,
                .loadOp = if (state.dsv_tex) |dt| (if (dt.pending_stencil_clear or dt.vk_layout == .undefined) .clear else .load) else .clear,
                .storeOp = .store,
                .clearValue = .{ .depthStencil = .{
                    .depth = if (state.dsv_tex) |dt| dt.clear_depth else 1.0,
                    .stencil = if (state.dsv_tex) |dt| dt.clear_stencil else 0,
                } },
            };

            const rend_info = vk.RenderingInfo{
                .renderArea = .{ .offset = .{ .x = 0, .y = 0 }, .extent = .{ .width = width, .height = height } },
                .layerCount = 1,
                .colorAttachmentCount = rtv_count,
                .pColorAttachments = if (rtv_count > 0) &color_atts else null,
                .pDepthAttachment = if (has_depth) &depth_att else null,
                .pStencilAttachment = if (has_stencil) &stencil_att else null,
            };
            cmd_begin_rend(self.frame_cmd, &rend_info);
            self.rendering_active = true;
            self.active_rtv_count = rtv_count;
            self.active_rtv_views = color_views;
            self.active_rtv_images = color_images;
            self.active_dsv_view = dsv_view;
            self.active_dsv_image = dsv_image;
            self.active_has_stencil = has_stencil;
            self.active_render_w = width;
            self.active_render_h = height;
            self.active_pipeline = vk.NULL_HANDLE;
            self.pass_state.reset();
        }
        if (cached.pipeline != self.active_pipeline) {
            cmd_bind_pipe(self.frame_cmd, 0, cached.pipeline);
            self.active_pipeline = cached.pipeline;
            // Binding a pipeline with static blend/stencil state disturbs dynamic state
            // for subsequent dynamic-state pipelines, and an incompatible layout disturbs
            // bound descriptor sets even when the new draw binds zero descriptors.
            self.pass_state.valid_blend = false;
            self.pass_state.valid_stencil = false;
            if (cached.layout != self.pass_state.dset_layout) {
                self.pass_state.dset_layout = vk.NULL_HANDLE;
                self.pass_state.dset_handle = vk.NULL_HANDLE;
                self.pass_state.dset_count = 0;
            }
        }

        const d3d_vp = state.viewport orelse d3d.D3D11_VIEWPORT{
            .TopLeftX = 0,
            .TopLeftY = 0,
            .Width = @floatFromInt(width),
            .Height = @floatFromInt(height),
            .MinDepth = 0.0,
            .MaxDepth = 1.0,
        };
        const vp_val = vk.Viewport{
            .x = d3d_vp.TopLeftX,
            .y = d3d_vp.TopLeftY + d3d_vp.Height,
            .width = d3d_vp.Width,
            .height = -d3d_vp.Height,
            .minDepth = d3d_vp.MinDepth,
            .maxDepth = d3d_vp.MaxDepth,
        };
        const vp = [_]vk.Viewport{vp_val};
        const scissor_enabled = if (state.rasterizer) |r| r.rasterizer_desc.ScissorEnable != 0 else false;
        const sc_val: vk.Rect2D = if (scissor_enabled) (if (state.scissor) |r| .{
            .offset = .{ .x = @max(r.left, 0), .y = @max(r.top, 0) },
            .extent = .{
                .width = @intCast(@max(r.right - r.left, 1)),
                .height = @intCast(@max(r.bottom - r.top, 1)),
            },
        } else .{ .extent = .{ .width = width, .height = height } }) else .{ .extent = .{ .width = width, .height = height } };
        const sc = [_]vk.Rect2D{sc_val};

        const vp_same = dedup_on and self.pass_state.valid_vp and
            self.pass_state.vp.x == vp_val.x and self.pass_state.vp.y == vp_val.y and
            self.pass_state.vp.width == vp_val.width and self.pass_state.vp.height == vp_val.height and
            self.pass_state.vp.minDepth == vp_val.minDepth and self.pass_state.vp.maxDepth == vp_val.maxDepth;
        if (!vp_same) {
            cmd_vp(self.frame_cmd, 0, 1, &vp);
            self.pass_state.vp = vp_val;
            self.pass_state.valid_vp = true;
        }
        const sc_same = dedup_on and self.pass_state.valid_sc and
            self.pass_state.sc.offset.x == sc_val.offset.x and self.pass_state.sc.offset.y == sc_val.offset.y and
            self.pass_state.sc.extent.width == sc_val.extent.width and self.pass_state.sc.extent.height == sc_val.extent.height;
        if (!sc_same) {
            cmd_sc(self.frame_cmd, 0, 1, &sc);
            self.pass_state.sc = sc_val;
            self.pass_state.valid_sc = true;
        }
        if (self.loader.vkCmdSetBlendConstants) |cmd_bc| {
            const bc_same = dedup_on and self.pass_state.valid_blend and
                self.pass_state.blend_factor[0] == state.blend_factor[0] and
                self.pass_state.blend_factor[1] == state.blend_factor[1] and
                self.pass_state.blend_factor[2] == state.blend_factor[2] and
                self.pass_state.blend_factor[3] == state.blend_factor[3];
            if (!bc_same) {
                cmd_bc(self.frame_cmd, &state.blend_factor);
                self.pass_state.blend_factor = state.blend_factor;
                self.pass_state.valid_blend = true;
            }
        }
        if (self.loader.vkCmdSetStencilReference) |cmd_sr| {
            if (!dedup_on or !self.pass_state.valid_stencil or self.pass_state.stencil_ref != state.stencil_ref) {
                // VK_STENCIL_FACE_FRONT_AND_BACK = 3
                cmd_sr(self.frame_cmd, 3, state.stencil_ref);
                self.pass_state.stencil_ref = state.stencil_ref;
                self.pass_state.valid_stencil = true;
            }
        }

        if (dset != vk.NULL_HANDLE and !reuse_bound_dset) {
            cmd_bind_ds(self.frame_cmd, 0, cached.layout, 0, 1, @ptrCast(&dset), 0, null);
            self.pass_state.dset_layout = cached.layout;
            self.pass_state.dset_handle = dset;
            self.pass_state.dset_count = write_count;
            for (0..write_count) |i| self.pass_state.dset_sigs[i] = cur_sigs[i];
        }
        if (max_vb_slot > 0) {
            for (0..max_vb_slot) |s| {
                if (bound_vb_handles[s] != vk.NULL_HANDLE) {
                    if (!dedup_on or self.pass_state.vb_bufs[s] != bound_vb_handles[s] or self.pass_state.vb_offs[s] != bound_vb_offs[s]) {
                        cmd_vb(self.frame_cmd, @intCast(s), 1, @ptrCast(&bound_vb_handles[s]), @ptrCast(&bound_vb_offs[s]));
                        self.pass_state.vb_bufs[s] = bound_vb_handles[s];
                        self.pass_state.vb_offs[s] = bound_vb_offs[s];
                    }
                }
            }
        }
        if (state.indexed) {
            const idx_ty: vk.IndexType = if (state.ib_format == .R32_UINT) .uint32 else .uint16;
            if (!dedup_on or !self.pass_state.valid_ib or self.pass_state.ib_buf != vk_ib or self.pass_state.ib_off != vk_ib_offset or self.pass_state.ib_type != idx_ty) {
                cmd_ib(self.frame_cmd, vk_ib, vk_ib_offset, idx_ty);
                self.pass_state.ib_buf = vk_ib;
                self.pass_state.ib_off = vk_ib_offset;
                self.pass_state.ib_type = idx_ty;
                self.pass_state.valid_ib = true;
            }
            cmd_draw_idx(self.frame_cmd, state.count, state.instance_count, state.start, state.base_vertex, state.first_instance);
        } else {
            cmd_draw(self.frame_cmd, state.count, state.instance_count, state.start, state.first_instance);
        }

        for (0..rtv_count) |i| {
            if (state.rtv_texs[i]) |rt_tex| {
                rt_tex.vk_layout = .color_attachment_optimal;
                rt_tex.pending_clear = false;
                rt_tex.has_contents = true;
                rt_tex.cpu_stale = true;
                rt_tex.gpu_dirty = false;
            }
        }

        if (state.dsv_tex) |dtex| {
            dtex.vk_layout = .depth_stencil_attachment_optimal;
            dtex.pending_clear = false;
            dtex.pending_stencil_clear = false;
            dtex.has_contents = true;
        }

        self.pending_draws += 1;
        self.total_draws += 1;
    }
};

test "D3D11 to Vulkan pipeline state conversions and cache key determinism" {
    try std.testing.expectEqual(@as(u32, 3), d3dTopologyToVk(.TRIANGLELIST));
    try std.testing.expectEqual(@as(u32, 4), d3dTopologyToVk(.TRIANGLESTRIP));
    try std.testing.expectEqual(@as(u32, 2), d3dCullModeToVk(3));
    try std.testing.expectEqual(@as(u32, 1), d3dCompareFuncToVk(2));
    try std.testing.expectEqual(@as(u32, 6), d3dBlendFactorToVk(5));
    try std.testing.expectEqual(@as(u32, 0), d3dAddressModeToVk(1));
    try std.testing.expectEqual(@as(u32, 2), d3dStencilOpToVk(3));
    try std.testing.expect(isStencilFormat(.D24_UNORM_S8_UINT));
    try std.testing.expect(!isStencilFormat(.D32_FLOAT));
    const flt = d3dFilterToVk(0x15);
    try std.testing.expectEqual(@as(u32, 1), flt.min);
    try std.testing.expectEqual(@as(u32, 1), flt.mag);
    try std.testing.expectEqual(@as(u32, 1), flt.mip);

    var vs = res.Shader{ .kind = .vertex };
    var ps = res.Shader{ .kind = .pixel };
    var rt = res.Texture2D{};
    var rts: [MAX_BOUND_RTVS]?*res.Texture2D = @splat(null);
    rts[0] = &rt;
    const s1 = DrawState{ .vs = &vs, .ps = &ps, .rtv_count = 1, .rtv_texs = rts };
    const fmts1 = [_]vk.Format{.r8g8b8a8_unorm};
    const fmts2 = [_]vk.Format{.b8g8r8a8_unorm};
    const k1 = computePipelineKey(&s1, &fmts1, .d32_sfloat, false, 1, 1, 0, 1, null);
    const k2 = computePipelineKey(&s1, &fmts1, .d32_sfloat, false, 1, 1, 0, 1, null);
    const k3 = computePipelineKey(&s1, &fmts2, .d32_sfloat, false, 1, 1, 0, 1, null);
    const k4 = computePipelineKey(&s1, &fmts1, .d32_sfloat, false, 1, 0, 1, 1, null);
    try std.testing.expectEqual(k1, k2);
    try std.testing.expect(k1 != k3);
    try std.testing.expect(k1 != k4);
}
