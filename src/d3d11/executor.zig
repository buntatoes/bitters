// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Persistent Vulkan 1.3 / 1.4 GPU device and frame-batched Direct3D 11 draw executor
// with persistent GPU buffers/images, shader module & pipeline hash caching,
// descriptor pooling, and on-demand CPU readback.

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("../com/abi.zig");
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
pub const MAX_BOUND_SRVS = 32;
pub const MAX_BOUND_SAMPLERS = 16;
pub const MAX_BOUND_RTVS = 8;
pub const MAX_BOUND_UAVS = 8;
const FRAMES_IN_FLIGHT: usize = 3;
const MAX_DRAWS_PER_BATCH: u32 = 65536;
const DESCRIPTOR_POOL_MAX_SETS: u32 = 32768;
const OCCLUSION_POOL_SIZE: u32 = 4096;
const MAX_DESCS: usize = 192;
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
    gs: ?*res.Shader = null,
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
    gs_cbs: [MAX_BOUND_CBS]?*res.Buffer = @splat(null),
    gs_cb_offsets: [MAX_BOUND_CBS]u32 = @splat(0),
    gs_cb_ranges: [MAX_BOUND_CBS]u32 = @splat(0),
    ps_cbs: [MAX_BOUND_CBS]?*res.Buffer = @splat(null),
    ps_cb_offsets: [MAX_BOUND_CBS]u32 = @splat(0),
    ps_cb_ranges: [MAX_BOUND_CBS]u32 = @splat(0),
    vs_srvs: [MAX_BOUND_SRVS]?*res.View = @splat(null),
    vs_samplers: [MAX_BOUND_SAMPLERS]?*res.StateObject = @splat(null),
    gs_srvs: [MAX_BOUND_SRVS]?*res.View = @splat(null),
    gs_samplers: [MAX_BOUND_SAMPLERS]?*res.StateObject = @splat(null),
    ps_srvs: [MAX_BOUND_SRVS]?*res.View = @splat(null),
    ps_samplers: [MAX_BOUND_SAMPLERS]?*res.StateObject = @splat(null),
    om_uavs: [MAX_BOUND_UAVS]?*res.View = @splat(null),
    vs_cb_mask: u16 = 0,
    gs_cb_mask: u16 = 0,
    ps_cb_mask: u16 = 0,
    vs_srv_mask: u32 = 0,
    gs_srv_mask: u32 = 0,
    ps_srv_mask: u32 = 0,
    vs_samp_mask: u16 = 0,
    gs_samp_mask: u16 = 0,
    ps_samp_mask: u16 = 0,
    om_uav_mask: u8 = 0,
    has_slot_masks: bool = false,
    rtv_count: u32 = 0,
    rtv_texs: [MAX_BOUND_RTVS]?*res.Texture2D = @splat(null),
    rtv_tex3ds: [MAX_BOUND_RTVS]?*res.Texture3D = @splat(null),
    rtv_views: [MAX_BOUND_RTVS]?*res.View = @splat(null),
    dsv_tex: ?*res.Texture2D = null,
    dsv_view: ?*res.View = null,
    indirect_buf: ?*res.Buffer = null,
    indirect_offset: u32 = 0,
    rasterizer: ?*const res.StateObject = null,
    depth_stencil: ?*const res.StateObject = null,
    stencil_ref: u32 = 0,
    blend: ?*const res.StateObject = null,
    blend_factor: [4]f32 = .{ 1, 1, 1, 1 },
    viewport: ?d3d.D3D11_VIEWPORT = null,
    scissor: ?d3d.D3D11_RECT = null,
};

/// Lightweight pointer-backed draw state passed by D3D11 `Context.executeDrawCommon` to avoid
/// copying ~2.5 KiB of stage binding arrays onto the stack on every draw call.
pub const DrawStateRef = struct {
    indexed: bool = false,
    count: u32 = 0,
    instance_count: u32 = 1,
    start: u32 = 0,
    base_vertex: i32 = 0,
    first_instance: u32 = 0,
    topology: d3d.D3D_PRIMITIVE_TOPOLOGY = .TRIANGLELIST,
    vs: *res.Shader,
    gs: ?*res.Shader = null,
    ps: ?*res.Shader = null,
    il: ?*const res.StateObject = null,
    vbs: *const [MAX_BOUND_VBS]?*res.Buffer,
    vb_strides: *const [MAX_BOUND_VBS]u32,
    vb_offsets: *const [MAX_BOUND_VBS]u32,
    ib: ?*res.Buffer = null,
    ib_format: dxgi.DXGI_FORMAT = .R16_UINT,
    ib_offset: u32 = 0,
    vs_cbs: *const [MAX_BOUND_CBS]?*res.Buffer,
    vs_cb_offsets: *const [MAX_BOUND_CBS]u32,
    vs_cb_ranges: *const [MAX_BOUND_CBS]u32,
    gs_cbs: *const [MAX_BOUND_CBS]?*res.Buffer,
    gs_cb_offsets: *const [MAX_BOUND_CBS]u32,
    gs_cb_ranges: *const [MAX_BOUND_CBS]u32,
    ps_cbs: *const [MAX_BOUND_CBS]?*res.Buffer,
    ps_cb_offsets: *const [MAX_BOUND_CBS]u32,
    ps_cb_ranges: *const [MAX_BOUND_CBS]u32,
    vs_srvs: *const [MAX_BOUND_SRVS]?*res.View,
    vs_samplers: *const [MAX_BOUND_SAMPLERS]?*res.StateObject,
    gs_srvs: *const [MAX_BOUND_SRVS]?*res.View,
    gs_samplers: *const [MAX_BOUND_SAMPLERS]?*res.StateObject,
    ps_srvs: *const [MAX_BOUND_SRVS]?*res.View,
    ps_samplers: *const [MAX_BOUND_SAMPLERS]?*res.StateObject,
    om_uavs: *const [MAX_BOUND_UAVS]?*res.View,
    vs_cb_mask: u16 = 0,
    gs_cb_mask: u16 = 0,
    ps_cb_mask: u16 = 0,
    vs_srv_mask: u32 = 0,
    gs_srv_mask: u32 = 0,
    ps_srv_mask: u32 = 0,
    vs_samp_mask: u16 = 0,
    gs_samp_mask: u16 = 0,
    ps_samp_mask: u16 = 0,
    om_uav_mask: u8 = 0,
    has_slot_masks: bool = false,
    rtv_count: u32 = 0,
    rtv_texs: *const [MAX_BOUND_RTVS]?*res.Texture2D,
    rtv_tex3ds: *const [MAX_BOUND_RTVS]?*res.Texture3D,
    rtv_views: *const [MAX_BOUND_RTVS]?*res.View,
    dsv_tex: ?*res.Texture2D = null,
    dsv_view: ?*res.View = null,
    indirect_buf: ?*res.Buffer = null,
    indirect_offset: u32 = 0,
    rasterizer: ?*const res.StateObject = null,
    depth_stencil: ?*const res.StateObject = null,
    stencil_ref: u32 = 0,
    blend: ?*const res.StateObject = null,
    blend_factor: [4]f32 = .{ 1, 1, 1, 1 },
    viewport: ?d3d.D3D11_VIEWPORT = null,
    scissor: ?d3d.D3D11_RECT = null,
};

// If you forget to pass sub_alloc when retiring a staging buffer, the GPU driver happily unmaps your neighbor's pants mid-memcpy.
pub const DispatchState = struct {
    thread_group_x: u32 = 1,
    thread_group_y: u32 = 1,
    thread_group_z: u32 = 1,
    cs: *res.Shader,
    cbs: [MAX_BOUND_CBS]?*res.Buffer = @splat(null),
    cb_offsets: [MAX_BOUND_CBS]u32 = @splat(0),
    cb_ranges: [MAX_BOUND_CBS]u32 = @splat(0),
    srvs: [MAX_BOUND_SRVS]?*res.View = @splat(null),
    samplers: [MAX_BOUND_SAMPLERS]?*res.StateObject = @splat(null),
    uavs: [MAX_BOUND_UAVS]?*res.View = @splat(null),
    cb_mask: u16 = 0,
    srv_mask: u32 = 0,
    samp_mask: u16 = 0,
    uav_mask: u8 = 0,
    indirect_buf: ?*res.Buffer = null,
    indirect_offset: u32 = 0,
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
        16 => 15, // SRC1_COLOR
        17 => 16, // INV_SRC1_COLOR
        18 => 17, // SRC1_ALPHA
        19 => 18, // INV_SRC1_ALPHA
        else => 1,
    };
}

pub fn isSrgbVkFormat(fmt: vk.Format) bool {
    return switch (fmt) {
        .r8g8b8a8_srgb,
        .b8g8r8a8_srgb,
        .bc1_rgba_srgb_block,
        .bc2_srgb_block,
        .bc3_srgb_block,
        .bc7_srgb_block,
        => true,
        else => false,
    };
}

/// Normalizes sRGB/signed-block format variants into their canonical copy-compatible Vulkan format.
pub fn canonicalCopyVkFormat(fmt: vk.Format) vk.Format {
    return switch (fmt) {
        .r8g8b8a8_srgb => .r8g8b8a8_unorm,
        .b8g8r8a8_srgb => .b8g8r8a8_unorm,
        .bc1_rgba_srgb_block => .bc1_rgba_unorm_block,
        .bc2_srgb_block => .bc2_unorm_block,
        .bc3_srgb_block => .bc3_unorm_block,
        .bc4_snorm_block => .bc4_unorm_block,
        .bc5_snorm_block => .bc5_unorm_block,
        .bc6h_sfloat_block => .bc6h_ufloat_block,
        .bc7_srgb_block => .bc7_unorm_block,
        else => fmt,
    };
}

/// Returns true when `vkCmdCopyImage` can copy texels/blocks directly between `a` and `b`
/// without channel swizzling (identical formats, typeless/typed views, or sRGB/linear pairs).
pub fn vkFormatsCopyCompatible(a: vk.Format, b: vk.Format) bool {
    if (a == .undefined or b == .undefined) return false;
    return canonicalCopyVkFormat(a) == canonicalCopyVkFormat(b);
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

/// Maps a D3D11 RGBA float sampler border color to the closest standard Vulkan VkBorderColor.
pub fn d3dBorderColorToVk(color: [4]f32) u32 {
    // VK_BORDER_COLOR_FLOAT_TRANSPARENT_BLACK = 0
    // VK_BORDER_COLOR_FLOAT_OPAQUE_BLACK = 2
    // VK_BORDER_COLOR_FLOAT_OPAQUE_WHITE = 4
    if (color[0] >= 0.5 or color[1] >= 0.5 or color[2] >= 0.5) return 4;
    if (color[3] >= 0.5) return 2;
    return 0;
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
    image_view_min_lod: bool = false,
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
        .sampleRateShading = if (supported_f10.sampleRateShading != 0) vk.TRUE else vk.FALSE,
        .dualSrcBlend = if (supported_f10.dualSrcBlend != 0) vk.TRUE else vk.FALSE,
        .multiDrawIndirect = if (supported_f10.multiDrawIndirect != 0) vk.TRUE else vk.FALSE,
        .depthClamp = if (supported_f10.depthClamp != 0) vk.TRUE else vk.FALSE,
        .depthBiasClamp = if (supported_f10.depthBiasClamp != 0) vk.TRUE else vk.FALSE,
        .fillModeNonSolid = if (supported_f10.fillModeNonSolid != 0) vk.TRUE else vk.FALSE,
        .samplerAnisotropy = if (supported_f10.samplerAnisotropy != 0) vk.TRUE else vk.FALSE,
        .textureCompressionBC = if (supported_f10.textureCompressionBC != 0) vk.TRUE else vk.FALSE,
        .vertexPipelineStoresAndAtomics = if (supported_f10.vertexPipelineStoresAndAtomics != 0) vk.TRUE else vk.FALSE,
        .fragmentStoresAndAtomics = if (supported_f10.fragmentStoresAndAtomics != 0) vk.TRUE else vk.FALSE,
        .shaderImageGatherExtended = if (supported_f10.shaderImageGatherExtended != 0) vk.TRUE else vk.FALSE,
        .shaderStorageImageExtendedFormats = if (supported_f10.shaderStorageImageExtendedFormats != 0) vk.TRUE else vk.FALSE,
        .shaderStorageImageReadWithoutFormat = if (supported_f10.shaderStorageImageReadWithoutFormat != 0) vk.TRUE else vk.FALSE,
        .shaderStorageImageWriteWithoutFormat = if (supported_f10.shaderStorageImageWriteWithoutFormat != 0) vk.TRUE else vk.FALSE,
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
    out.image_view_min_lod = hasExtInList(available_exts, "VK_EXT_image_view_min_lod");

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
    if (requested == .d16_unorm or requested == .r16_unorm or requested == .r16_sfloat) {
        return .d16_unorm;
    }
    return .d32_sfloat;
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

const DESC_CACHE_SLOTS: usize = 64;
const DESC_CACHE_MAX_WRITES: usize = 32;

const DescCacheEntry = struct {
    gen: u32 = 0,
    dsl: vk.DescriptorSetLayout = vk.NULL_HANDLE,
    dset: vk.DescriptorSet = vk.NULL_HANDLE,
    count: u32 = 0,
    sig_hash: u64 = 0,
    sigs: [DESC_CACHE_MAX_WRITES]DescBindingSig = @splat(.{}),
};

const FrameSlot = struct {
    cmd: vk.CommandBuffer = null,
    fence: vk.Fence = vk.NULL_HANDLE,
    desc_pool: vk.DescriptorPool = vk.NULL_HANDLE,
    desc_sets_used: u32 = 0,
    desc_cache_gen: u32 = 1,
    desc_cache: ?*[DESC_CACHE_SLOTS]DescCacheEntry = null,
    ring_buf: vk.Buffer = vk.NULL_HANDLE,
    ring_mem: vk.DeviceMemory = vk.NULL_HANDLE,
    ring_sub_alloc: vk_alloc.Allocation = .{},
    ring_mapped: ?[*]u8 = null,
    ring_size: u64 = 0,
    ring_offset: u64 = 0,
    submitted: bool = false,
    has_recorded: bool = false,
    submit_ticks: i64 = 0,
    epoch: u64 = 0,
    occ_pool: vk.QueryPool = vk.NULL_HANDLE,
    occ_used: u32 = 0,
    occ_owners: ?[]?*res.QueryObject = null,
    occ_results: ?[]u64 = null,
    deferred_staging: std.ArrayListUnmanaged(TempBuffer) = .empty,
    deferred_buf_views: std.ArrayListUnmanaged(vk.BufferView) = .empty,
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

fn onTextureReleased(tex: *res.Texture2D) void {
    const owner_id = tex.owner_gpu_id;
    if (owner_id == 0) return;
    lockGpuReg();
    defer unlockGpuReg();
    for (g_gpu_devices) |entry| {
        if (entry.id == owner_id) {
            if (entry.dev) |gpu| {
                gpu.enqueueRetiredTexture(tex);
            }
            return;
        }
    }
}

fn onTexture3DReleased(tex: *res.Texture3D) void {
    const owner_id = tex.owner_gpu_id;
    if (owner_id == 0) return;
    lockGpuReg();
    defer unlockGpuReg();
    for (g_gpu_devices) |entry| {
        if (entry.id == owner_id) {
            if (entry.dev) |gpu| {
                gpu.enqueueRetiredTexture3D(tex);
            }
            return;
        }
    }
}

const RetiredImage = struct {
    img: vk.Image = vk.NULL_HANDLE,
    view: vk.ImageView = vk.NULL_HANDLE,
    mem: vk.DeviceMemory = vk.NULL_HANDLE,
    sub_alloc: vk_alloc.Allocation = .{},
    last_use_epoch: u64 = 0,
};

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
    state: anytype,
    rt_fmts: []const vk.Format,
    depth_fmt: vk.Format,
    has_stencil: bool,
    cb_mask: u32,
    srv_mask: u32,
    ssbo_mask: u32,
    samp_mask: u32,
    static_stencil_ref: ?u32,
    uav_mask: u32,
) u64 {
    var h: u64 = 0xCBF2_9CE4_8422_2325;
    h = mixHash(h, std.mem.readInt(u64, state.vs.blake3_key[0..8], .little));
    h = mixHash(h, if (state.gs) |gs| std.mem.readInt(u64, gs.blake3_key[0..8], .little) else 0x3333_CCCC);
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
    h = mixHash(h, (@as(u64, ssbo_mask) << 32) | uav_mask);
    if (static_stencil_ref) |sr| h = mixHash(h, sr);
    if (state.il) |il| {
        const n = @min(il.element_count, 32);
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
    dummy_ready: bool = false,
    dummy_buf: vk.Buffer = vk.NULL_HANDLE,
    dummy_buf_mem: vk.DeviceMemory = vk.NULL_HANDLE,
    dummy_buf_view_f32: vk.BufferView = vk.NULL_HANDLE,
    dummy_buf_view_u32: vk.BufferView = vk.NULL_HANDLE,
    dummy_buf_view_i32: vk.BufferView = vk.NULL_HANDLE,
    dummy_img_2d: vk.Image = vk.NULL_HANDLE,
    dummy_img_2d_mem: vk.DeviceMemory = vk.NULL_HANDLE,
    dummy_view_2d: vk.ImageView = vk.NULL_HANDLE,
    dummy_view_2d_array: vk.ImageView = vk.NULL_HANDLE,
    dummy_view_cube: vk.ImageView = vk.NULL_HANDLE,
    dummy_view_cube_array: vk.ImageView = vk.NULL_HANDLE,
    dummy_img_3d: vk.Image = vk.NULL_HANDLE,
    dummy_img_3d_mem: vk.DeviceMemory = vk.NULL_HANDLE,
    dummy_view_3d: vk.ImageView = vk.NULL_HANDLE,
    dummy_depth_img: vk.Image = vk.NULL_HANDLE,
    dummy_depth_mem: vk.DeviceMemory = vk.NULL_HANDLE,
    dummy_depth_view_2d: vk.ImageView = vk.NULL_HANDLE,
    dummy_depth_view_2d_array: vk.ImageView = vk.NULL_HANDLE,
    dummy_depth_view_cube: vk.ImageView = vk.NULL_HANDLE,
    dummy_depth_view_cube_array: vk.ImageView = vk.NULL_HANDLE,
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

    // Deferred destruction queue for released D3D11 Buffer/Texture Vulkan backings
    retired_lock: std.atomic.Value(u8) = std.atomic.Value(u8).init(0),
    retired_buffers: std.ArrayListUnmanaged(RetiredBuffer) = .empty,
    retired_images: std.ArrayListUnmanaged(RetiredImage) = .empty,

    // Active Dynamic Rendering pass coalescing state (keeps vkCmdBeginRendering open across draws sharing RTV/DSV)
    rendering_active: bool = false,
    active_occ_query: ?*res.QueryObject = null,
    active_rtv_count: u32 = 0,
    active_rtv_views: [MAX_BOUND_RTVS]vk.ImageView = @splat(vk.NULL_HANDLE),
    active_rtv_images: [MAX_BOUND_RTVS]vk.Image = @splat(vk.NULL_HANDLE),
    active_dsv_view: vk.ImageView = vk.NULL_HANDLE,
    active_dsv_image: vk.Image = vk.NULL_HANDLE,
    active_has_stencil: bool = false,
    active_dsv_is_write: bool = false,
    active_render_w: u32 = 0,
    active_render_h: u32 = 0,
    active_render_layers: u32 = 1,
    active_pipeline: vk.Pipeline = vk.NULL_HANDLE,
    active_compute_pipeline: vk.Pipeline = vk.NULL_HANDLE,
    pass_state: PassBoundState = .{},

    // Pipeline cache keyed by combined shader + state + binding-mask hash
    pipeline_cache: std.AutoHashMapUnmanaged(u64, CachedPipeline) = .{},
    compute_pipeline_cache: std.AutoHashMapUnmanaged(u64, CachedPipeline) = .{},

    // Counters
    total_draws: u64 = 0,
    total_flushes: u64 = 0,
    pipeline_cache_hits: u64 = 0,
    pipeline_cache_misses: u64 = 0,
    desc_dedup_hits: u64 = 0,
    render_pass_begins: u64 = 0,
    render_pass_reuses: u64 = 0,

    // Opt-in BITTERS_PROFILE=1 timing accumulators (zero cost when unset)
    prof_frames: u64 = 0,
    prof_draw_ticks: i64 = 0,
    prof_bind_ticks: i64 = 0,
    prof_desc_ticks: i64 = 0,
    prof_disp_ticks: i64 = 0,
    prof_wait_ticks: i64 = 0,
    prof_present_ticks: i64 = 0,
    prof_map_ticks: i64 = 0,
    prof_upd_ticks: i64 = 0,
    prof_getdata_ticks: i64 = 0,
    prof_ctx_draw_ticks: i64 = 0,
    prof_gpu_ticks: i64 = 0,
    prof_gpu_slots: u64 = 0,
    prof_q_begins: u64 = 0,
    prof_q_ok: u64 = 0,
    prof_q_spin_sub: u64 = 0,
    prof_q_spin_cur: u64 = 0,
    prof_tex3d_upd: u64 = 0,
    prof_map_calls: u64 = 0,
    prof_upd_calls: u64 = 0,
    prof_getdata_calls: u64 = 0,
    prof_desc_allocs: u64 = 0,
    prof_dummy_srvs: u64 = 0,
    prof_dummy_logged: u32 = 0,

    // Persistent scratch buffers for recordDraw so ReleaseSafe does not poison ~34KB of stack per draw.
    draw_dsl_bindings: [MAX_DESCS]vk.DescriptorSetLayoutBinding = @splat(.{}),
    draw_writes: [MAX_DESCS]vk.WriteDescriptorSet = @splat(.{}),
    draw_buf_infos: [MAX_DESCS]vk.DescriptorBufferInfo = @splat(.{}),
    draw_img_infos: [MAX_DESCS]vk.DescriptorImageInfo = @splat(.{}),
    draw_texel_views: [MAX_DESCS]vk.BufferView = @splat(vk.NULL_HANDLE),
    draw_cur_sigs: [MAX_DESCS]DescBindingSig = @splat(.{}),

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

        var sup_min_lod = vk.PhysicalDeviceImageViewMinLodFeaturesEXT{};
        var sup_vk13 = vk.PhysicalDeviceVulkan13Features{
            .pNext = if (hasExtInList(avail_ext_slices[0..avail_ext_count], "VK_EXT_image_view_min_lod")) &sup_min_lod else null,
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
        if (self.features.image_view_min_lod and sup_min_lod.minLod == 0) {
            self.features.image_view_min_lod = false;
        }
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
        var en_min_lod = vk.PhysicalDeviceImageViewMinLodFeaturesEXT{
            .minLod = vk.TRUE,
        };
        var en_vk13 = self.features.vk13_features;
        en_vk13.synchronization2 = vk.TRUE;
        en_vk13.dynamicRendering = vk.TRUE;
        var ext_feat_chain: ?*anyopaque = null;
        if (self.features.image_view_min_lod) {
            en_min_lod.pNext = ext_feat_chain;
            ext_feat_chain = &en_min_lod;
        }
        const enable_gpl = self.features.graphics_pipeline_library and
            hasExtInList(avail_ext_slices[0..avail_ext_count], "VK_KHR_pipeline_library");
        if (enable_gpl) {
            en_gpl.pNext = ext_feat_chain;
            ext_feat_chain = &en_gpl;
        } else {
            self.features.graphics_pipeline_library = false;
        }
        en_vk13.pNext = ext_feat_chain;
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
        if (enable_gpl) {
            enabled_exts[enabled_ext_count] = "VK_KHR_pipeline_library";
            enabled_ext_count += 1;
            enabled_exts[enabled_ext_count] = "VK_EXT_graphics_pipeline_library";
            enabled_ext_count += 1;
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
        if (self.features.image_view_min_lod) {
            enabled_exts[enabled_ext_count] = "VK_EXT_image_view_min_lod";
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
            self.features.image_view_min_lod = false;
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
            self.initOcclusionPoolForSlot(si);
        }
        self.cur_slot = 0;
        self.frame_cmd = self.slots[0].cmd;

        if (self.loader.vkCreateSampler) |cs| {
            const sci = vk.SamplerCreateInfo{};
            _ = cs(self.dev, &sci, null, &self.default_sampler);
        }

        self.gpu_id = registerGpuDevice(self);
        res.g_buffer_release_hook = &onBufferReleased;
        res.g_tex_release_hook = &onTextureReleased;
        res.g_tex3d_release_hook = &onTexture3DReleased;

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
        if (self.retired_buffers.items.len == 0 and self.retired_images.items.len == 0) return;

        const oldest = self.oldestActiveEpoch();
        var i: usize = 0;
        while (i < self.retired_buffers.items.len) {
            const item = self.retired_buffers.items[i];
            if (force_all or item.last_use_epoch < oldest) {
                if (item.buf != vk.NULL_HANDLE) {
                    self.frame_tracker.forgetBuffer(item.buf);
                    if (self.loader.vkDestroyBuffer) |db| db(dev, item.buf, null);
                }
                if (item.sub_alloc.size != 0) {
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
        self.drainRetiredImagesLocked(force_all, oldest);
    }

    fn enqueueRetiredTexture(self: *GpuDevice, tex: *res.Texture2D) void {
        while (self.retired_lock.cmpxchgWeak(0, 1, .acquire, .monotonic) != null) {
            std.atomic.spinLoopHint();
        }
        defer self.retired_lock.store(0, .release);

        if (tex.rb_buf != vk.NULL_HANDLE or tex.rb_mem != vk.NULL_HANDLE) {
            self.retired_buffers.append(std.heap.page_allocator, .{
                .buf = tex.rb_buf,
                .mem = tex.rb_mem,
                .was_mapped = (tex.rb_mapped != null and tex.rb_chunk_id == 0),
                .last_use_epoch = tex.rb_epoch,
                .sub_alloc = .{
                    .chunk_id = tex.rb_chunk_id,
                    .memory = tex.rb_mem,
                    .offset = tex.rb_alloc_offset,
                    .size = tex.rb_alloc_size,
                    .domain = .host_cached_readback,
                },
            }) catch {};
            tex.rb_buf = vk.NULL_HANDLE;
            tex.rb_mem = vk.NULL_HANDLE;
            tex.rb_mapped = null;
            tex.rb_chunk_id = 0;
            tex.rb_alloc_offset = 0;
            tex.rb_alloc_size = 0;
        }
        if (tex.vk_image != vk.NULL_HANDLE or tex.vk_view != vk.NULL_HANDLE or tex.vk_mem != vk.NULL_HANDLE) {
            self.retired_images.append(std.heap.page_allocator, .{
                .img = tex.vk_image,
                .view = tex.vk_view,
                .mem = tex.vk_mem,
                .last_use_epoch = self.submit_epoch,
                .sub_alloc = .{
                    .chunk_id = tex.vk_chunk_id,
                    .memory = tex.vk_mem,
                    .offset = tex.vk_alloc_offset,
                    .size = tex.vk_alloc_size,
                    .domain = .device_local,
                },
            }) catch {};
            tex.vk_image = vk.NULL_HANDLE;
            tex.vk_view = vk.NULL_HANDLE;
            tex.vk_mem = vk.NULL_HANDLE;
            tex.vk_chunk_id = 0;
        }
        tex.owner_gpu_id = 0;
    }

    fn enqueueRetiredTexture3D(self: *GpuDevice, tex: *res.Texture3D) void {
        while (self.retired_lock.cmpxchgWeak(0, 1, .acquire, .monotonic) != null) {
            std.atomic.spinLoopHint();
        }
        defer self.retired_lock.store(0, .release);

        if (tex.vk_image != vk.NULL_HANDLE or tex.vk_view != vk.NULL_HANDLE or tex.vk_mem != vk.NULL_HANDLE) {
            self.retired_images.append(std.heap.page_allocator, .{
                .img = tex.vk_image,
                .view = tex.vk_view,
                .mem = tex.vk_mem,
                .last_use_epoch = self.submit_epoch,
                .sub_alloc = .{
                    .chunk_id = tex.vk_chunk_id,
                    .memory = tex.vk_mem,
                    .offset = tex.vk_alloc_offset,
                    .size = tex.vk_alloc_size,
                    .domain = .device_local,
                },
            }) catch {};
            tex.vk_image = vk.NULL_HANDLE;
            tex.vk_view = vk.NULL_HANDLE;
            tex.vk_mem = vk.NULL_HANDLE;
            tex.vk_chunk_id = 0;
            tex.vk_alloc_offset = 0;
            tex.vk_alloc_size = 0;
        }
        tex.owner_gpu_id = 0;
    }

    fn enqueueRetiredImageView(self: *GpuDevice, view: vk.ImageView) void {
        if (view == vk.NULL_HANDLE) return;
        while (self.retired_lock.cmpxchgWeak(0, 1, .acquire, .monotonic) != null) {
            std.atomic.spinLoopHint();
        }
        defer self.retired_lock.store(0, .release);
        self.retired_images.append(std.heap.page_allocator, .{
            .view = view,
            .last_use_epoch = self.submit_epoch,
        }) catch {};
    }

    fn drainRetiredImagesLocked(self: *GpuDevice, force_all: bool, oldest: u64) void {
        const dev = self.dev orelse return;
        var i: usize = 0;
        while (i < self.retired_images.items.len) {
            const item = self.retired_images.items[i];
            if (force_all or item.last_use_epoch < oldest) {
                if (item.view != vk.NULL_HANDLE) {
                    if (self.loader.vkDestroyImageView) |dv| dv(dev, item.view, null);
                }
                if (item.img != vk.NULL_HANDLE) {
                    self.frame_tracker.forgetImage(item.img);
                    if (self.loader.vkDestroyImage) |di| di(dev, item.img, null);
                }
                if (item.sub_alloc.size != 0) {
                    if (self.sub_allocator) |*sa| sa.freeImmediate(item.sub_alloc);
                } else if (item.mem != vk.NULL_HANDLE) {
                    if (self.loader.vkFreeMemory) |fm| fm(dev, item.mem, null);
                }
                _ = self.retired_images.swapRemove(i);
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
            vk.BufferUsageFlags.UNIFORM_TEXEL_BUFFER |
            vk.BufferUsageFlags.STORAGE_TEXEL_BUFFER |
            vk.BufferUsageFlags.UNIFORM_BUFFER |
            vk.BufferUsageFlags.STORAGE_BUFFER |
            vk.BufferUsageFlags.INDIRECT_BUFFER |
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
            .{ .type = .uniform_texel_buffer, .descriptorCount = DESCRIPTOR_POOL_MAX_SETS * 16 },
            .{ .type = .storage_texel_buffer, .descriptorCount = DESCRIPTOR_POOL_MAX_SETS * 16 },
            .{ .type = .sampled_image, .descriptorCount = DESCRIPTOR_POOL_MAX_SETS * 16 },
            .{ .type = .storage_image, .descriptorCount = DESCRIPTOR_POOL_MAX_SETS * 8 },
            .{ .type = .sampler, .descriptorCount = DESCRIPTOR_POOL_MAX_SETS * 16 },
        };
        const dpci = vk.DescriptorPoolCreateInfo{
            .maxSets = DESCRIPTOR_POOL_MAX_SETS,
            .poolSizeCount = pool_sizes.len,
            .pPoolSizes = &pool_sizes,
        };
        if (create_dp(self.dev, &dpci, null, &slot.desc_pool) != .success) return false;
        slot.desc_sets_used = 0;
        invalidateSlotDescCache(slot);
        return true;
    }

    fn initOcclusionPoolForSlot(self: *GpuDevice, slot_idx: usize) void {
        const create_qp = self.loader.vkCreateQueryPool orelse return;
        const slot = &self.slots[slot_idx];
        const qpci = vk.QueryPoolCreateInfo{
            .queryType = 0, // VK_QUERY_TYPE_OCCLUSION
            .queryCount = OCCLUSION_POOL_SIZE,
        };
        var qp: vk.QueryPool = vk.NULL_HANDLE;
        if (create_qp(self.dev, &qpci, null, &qp) != .success or qp == vk.NULL_HANDLE) return;
        const owners = std.heap.page_allocator.alloc(?*res.QueryObject, OCCLUSION_POOL_SIZE) catch {
            if (self.loader.vkDestroyQueryPool) |d| d(self.dev, qp, null);
            return;
        };
        @memset(owners, null);
        const results = std.heap.page_allocator.alloc(u64, OCCLUSION_POOL_SIZE) catch {
            std.heap.page_allocator.free(owners);
            if (self.loader.vkDestroyQueryPool) |d| d(self.dev, qp, null);
            return;
        };
        @memset(results, 0);
        slot.occ_pool = qp;
        slot.occ_used = 0;
        slot.occ_owners = owners;
        slot.occ_results = results;
    }

    fn resolveOcclusionQueriesForSlot(self: *GpuDevice, slot_idx: usize) void {
        const slot = &self.slots[slot_idx];
        const used = slot.occ_used;
        if (used == 0) return;
        const owners = slot.occ_owners orelse {
            slot.occ_used = 0;
            return;
        };
        const results = slot.occ_results orelse {
            slot.occ_used = 0;
            return;
        };
        var read_ok = false;
        if (slot.occ_pool != vk.NULL_HANDLE) {
            if (self.loader.vkGetQueryPoolResults) |get_res| {
                // VK_QUERY_RESULT_64_BIT (1) | VK_QUERY_RESULT_WAIT_BIT (2)
                const rc = get_res(
                    self.dev,
                    slot.occ_pool,
                    0,
                    used,
                    @as(usize, used) * @sizeOf(u64),
                    @ptrCast(results.ptr),
                    @sizeOf(u64),
                    3,
                );
                read_ok = (rc == .success);
            }
        }
        for (0..used) |i| {
            if (owners[i]) |q| {
                if (q.occ_epoch == slot.epoch and !q.occ_overflow and !q.occ_has_result) {
                    q.occ_result = if (read_ok) results[i] else 1;
                    q.occ_has_result = true;
                }
                _ = res.QueryObject.release(@ptrCast(q));
                owners[i] = null;
            }
        }
        slot.occ_used = 0;
    }

    pub fn beginOcclusionQuery(self: *GpuDevice, q: *res.QueryObject) void {
        if (self.active_occ_query) |prev| {
            self.endOcclusionQuery(prev);
        }
        q.occ_epoch = 0;
        q.occ_result = 0;
        q.occ_poll_count = 0;
        q.occ_has_result = false;
        q.occ_started = false;
        q.occ_overflow = false;
        if (trace.profileEnabled()) self.prof_q_begins += 1;
        _ = q.refs.addRef();
        self.active_occ_query = q;
    }

    pub fn endOcclusionQuery(self: *GpuDevice, q: *res.QueryObject) void {
        if (self.active_occ_query != q) return;
        if (q.occ_started) {
            const slot = &self.slots[self.cur_slot];
            if (slot.occ_pool != vk.NULL_HANDLE) {
                if (self.loader.vkCmdEndQuery) |end_q| {
                    end_q(self.frame_cmd, slot.occ_pool, q.occ_pool_idx);
                }
            }
            q.occ_started = false;
        }
        if (q.occ_epoch == 0 and !q.occ_overflow) {
            // No draw occurred while query was active: 0 samples passed.
            q.occ_result = 0;
            q.occ_has_result = true;
        }
        self.active_occ_query = null;
        _ = res.QueryObject.release(@ptrCast(q));
    }

    pub fn getOcclusionQueryData(self: *GpuDevice, q: *res.QueryObject, do_not_flush: bool) ?u64 {
        const prof_on = trace.profileEnabled();
        if (q.occ_overflow) {
            if (prof_on) self.prof_q_ok += 1;
            return 1;
        }
        if (q.occ_has_result) {
            if (prof_on) self.prof_q_ok += 1;
            return q.occ_result;
        }
        if (q.occ_epoch == 0) {
            if (prof_on) self.prof_q_ok += 1;
            return 0;
        }

        // Per D3D11 spec, ID3D11DeviceContext::GetData is always non-blocking and returns S_FALSE
        // until the GPU finishes the query. Only submit asynchronously when the query is still in
        // the unsubmitted command buffer and D3D11_ASYNC_GETDATA_DONOTFLUSH is not set.
        if (q.occ_epoch < self.submit_epoch) {
            // Fast path: non-blocking availability read directly from the submitted slot's VkQueryPool
            // (VK_QUERY_RESULT_64_BIT | VK_QUERY_RESULT_WITH_AVAILABILITY_BIT = 5). On modern drivers
            // (e.g. RADV) this is a pure user-space memory read and resolves queries as soon as the
            // occlusion pass finishes mid-frame without waiting for the entire frame's VkFence.
            const sidx: usize = q.occ_slot_idx;
            if (sidx < FRAMES_IN_FLIGHT) {
                const slot = &self.slots[sidx];
                if (slot.submitted and slot.epoch == q.occ_epoch and slot.occ_pool != vk.NULL_HANDLE and q.occ_pool_idx < slot.occ_used) {
                    if (self.loader.vkGetQueryPoolResults) |get_res| {
                        var pair = [2]u64{ 0, 0 };
                        const rc = get_res(
                            self.dev,
                            slot.occ_pool,
                            q.occ_pool_idx,
                            1,
                            @sizeOf([2]u64),
                            @ptrCast(&pair),
                            @sizeOf([2]u64),
                            5, // VK_QUERY_RESULT_64_BIT (1) | VK_QUERY_RESULT_WITH_AVAILABILITY_BIT (4)
                        );
                        if (rc == .success and pair[1] != 0) {
                            q.occ_result = pair[0];
                            q.occ_has_result = true;
                            if (prof_on) self.prof_q_ok += 1;
                            return q.occ_result;
                        }
                    }
                    // Rate-limit fence polling ioctls while GPU is still executing the occlusion pass.
                    q.occ_poll_count +|= 1;
                    if ((q.occ_poll_count & 63) == 0) {
                        self.pollCompletedSlots();
                        if (q.occ_has_result) {
                            if (prof_on) self.prof_q_ok += 1;
                            return q.occ_result;
                        }
                    }
                    if (prof_on) self.prof_q_spin_sub += 1;
                    return null;
                }
            }
            self.pollCompletedSlots();
            if (q.occ_has_result) {
                if (prof_on) self.prof_q_ok += 1;
                return q.occ_result;
            }
            if (prof_on) self.prof_q_spin_sub += 1;
            return null;
        }

        // Query recorded in the current unsubmitted frame. Do not split the frame on the first
        // poll (engines like UE4 check each query once per frame and defer on S_FALSE); only flush
        // asynchronously if the caller repeatedly spin-waits on the same query in-frame.
        if (!do_not_flush) {
            q.occ_poll_count +|= 1;
            if (q.occ_poll_count >= 4) {
                self.submitFrameAsync();
                self.pollCompletedSlots();
                if (q.occ_has_result) {
                    if (prof_on) self.prof_q_ok += 1;
                    return q.occ_result;
                }
            }
        }
        if (prof_on) self.prof_q_spin_cur += 1;
        return null;
    }

    pub fn destroy(self: *GpuDevice) void {
        unregisterGpuDevice(self.gpu_id);
        self.gpu_id = 0;
        if (self.active_occ_query) |q| {
            self.endOcclusionQuery(q);
        }
        if (self.frame_active) self.flushFrame();
        self.waitAllSubmittedFrames();
        if (self.dev) |dev| {
            if (self.loader.vkDeviceWaitIdle) |wait| _ = wait(dev);
            self.drainRetiredBuffers(true);
            for (0..FRAMES_IN_FLIGHT) |si| {
                self.resolveOcclusionQueriesForSlot(si);
                self.reclaimDeferredStagingForSlot(si);
                const slot = &self.slots[si];
                if (slot.occ_pool != vk.NULL_HANDLE) {
                    if (self.loader.vkDestroyQueryPool) |d| d(dev, slot.occ_pool, null);
                    slot.occ_pool = vk.NULL_HANDLE;
                }
                if (slot.occ_owners) |owners| {
                    std.heap.page_allocator.free(owners);
                    slot.occ_owners = null;
                }
                if (slot.occ_results) |results| {
                    std.heap.page_allocator.free(results);
                    slot.occ_results = null;
                }
                if (slot.ring_buf != vk.NULL_HANDLE) {
                    if (self.loader.vkDestroyBuffer) |d| d(dev, slot.ring_buf, null);
                    slot.ring_buf = vk.NULL_HANDLE;
                }
                if (slot.ring_sub_alloc.size != 0) {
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
                if (slot.desc_cache) |dc| {
                    std.heap.page_allocator.destroy(dc);
                    slot.desc_cache = null;
                }
                if (slot.fence != vk.NULL_HANDLE) {
                    if (self.loader.vkDestroyFence) |d| d(dev, slot.fence, null);
                    slot.fence = vk.NULL_HANDLE;
                }
                slot.deferred_staging.deinit(std.heap.page_allocator);
                slot.deferred_buf_views.deinit(std.heap.page_allocator);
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

            const destroy_pipe_map = struct {
                fn clean(loader: *const vk_loader.Loader, d: vk.Device, map: *std.AutoHashMapUnmanaged(u64, CachedPipeline)) void {
                    var pit = map.valueIterator();
                    while (pit.next()) |cp| {
                        if (cp.pipeline != vk.NULL_HANDLE) {
                            if (loader.vkDestroyPipeline) |f| f(d, cp.pipeline, null);
                        }
                        if (cp.layout != vk.NULL_HANDLE) {
                            if (loader.vkDestroyPipelineLayout) |f| f(d, cp.layout, null);
                        }
                        if (cp.dsl != vk.NULL_HANDLE) {
                            if (loader.vkDestroyDescriptorSetLayout) |f| f(d, cp.dsl, null);
                        }
                    }
                    map.deinit(std.heap.page_allocator);
                }
            }.clean;
            destroy_pipe_map(&self.loader, dev, &self.pipeline_cache);
            destroy_pipe_map(&self.loader, dev, &self.compute_pipeline_cache);

            if (self.default_sampler != vk.NULL_HANDLE) {
                if (self.loader.vkDestroySampler) |d| d(dev, self.default_sampler, null);
            }
            if (self.loader.vkDestroyImageView) |div| {
                if (self.dummy_view_2d != vk.NULL_HANDLE) div(dev, self.dummy_view_2d, null);
                if (self.dummy_view_2d_array != vk.NULL_HANDLE) div(dev, self.dummy_view_2d_array, null);
                if (self.dummy_view_cube != vk.NULL_HANDLE) div(dev, self.dummy_view_cube, null);
                if (self.dummy_view_cube_array != vk.NULL_HANDLE and self.dummy_view_cube_array != self.dummy_view_cube) div(dev, self.dummy_view_cube_array, null);
                if (self.dummy_view_3d != vk.NULL_HANDLE) div(dev, self.dummy_view_3d, null);
                if (self.dummy_depth_view_2d != vk.NULL_HANDLE) div(dev, self.dummy_depth_view_2d, null);
                if (self.dummy_depth_view_2d_array != vk.NULL_HANDLE) div(dev, self.dummy_depth_view_2d_array, null);
                if (self.dummy_depth_view_cube != vk.NULL_HANDLE) div(dev, self.dummy_depth_view_cube, null);
                if (self.dummy_depth_view_cube_array != vk.NULL_HANDLE and self.dummy_depth_view_cube_array != self.dummy_depth_view_cube) div(dev, self.dummy_depth_view_cube_array, null);
            }
            if (self.loader.vkDestroyImage) |di| {
                if (self.dummy_img_2d != vk.NULL_HANDLE) di(dev, self.dummy_img_2d, null);
                if (self.dummy_img_3d != vk.NULL_HANDLE) di(dev, self.dummy_img_3d, null);
                if (self.dummy_depth_img != vk.NULL_HANDLE) di(dev, self.dummy_depth_img, null);
            }
            if (self.loader.vkDestroyBufferView) |dbv| {
                if (self.dummy_buf_view_f32 != vk.NULL_HANDLE) dbv(dev, self.dummy_buf_view_f32, null);
                if (self.dummy_buf_view_u32 != vk.NULL_HANDLE) dbv(dev, self.dummy_buf_view_u32, null);
                if (self.dummy_buf_view_i32 != vk.NULL_HANDLE) dbv(dev, self.dummy_buf_view_i32, null);
            }
            if (self.loader.vkDestroyBuffer) |db| {
                if (self.dummy_buf != vk.NULL_HANDLE) db(dev, self.dummy_buf, null);
            }
            if (self.loader.vkFreeMemory) |fm| {
                if (self.dummy_buf_mem != vk.NULL_HANDLE) fm(dev, self.dummy_buf_mem, null);
                if (self.dummy_img_2d_mem != vk.NULL_HANDLE) fm(dev, self.dummy_img_2d_mem, null);
                if (self.dummy_img_3d_mem != vk.NULL_HANDLE) fm(dev, self.dummy_img_3d_mem, null);
                if (self.dummy_depth_mem != vk.NULL_HANDLE) fm(dev, self.dummy_depth_mem, null);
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
                self.slots[si].deferred_buf_views.deinit(std.heap.page_allocator);
            }
        }
        if (self.instance) |inst| {
            if (self.loader.vkDestroyInstance) |d| d(inst, null);
        }
        self.retired_buffers.deinit(std.heap.page_allocator);
        self.retired_images.deinit(std.heap.page_allocator);
        self.frame_tracker.deinit();
        std.heap.page_allocator.destroy(self);
    }

    fn reclaimDeferredStagingForSlot(self: *GpuDevice, slot_idx: usize) void {
        const slot = &self.slots[slot_idx];
        for (slot.deferred_buf_views.items) |bv| {
            if (bv != vk.NULL_HANDLE) {
                if (self.loader.vkDestroyBufferView) |dbv| dbv(self.dev, bv, null);
            }
        }
        slot.deferred_buf_views.clearRetainingCapacity();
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
        self.frame_tracker.forgetBuffer(tb.buf);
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
            self.frame_tracker.forgetBuffer(tb.buf);
            if (self.loader.vkDestroyBuffer) |d| d(self.dev, tb.buf, null);
            tb.buf = vk.NULL_HANDLE;
        }
        if (tb.sub_alloc.size != 0) {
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
            vk.BufferUsageFlags.UNIFORM_TEXEL_BUFFER |
            vk.BufferUsageFlags.STORAGE_TEXEL_BUFFER |
            vk.BufferUsageFlags.UNIFORM_BUFFER |
            vk.BufferUsageFlags.STORAGE_BUFFER |
            vk.BufferUsageFlags.INDIRECT_BUFFER |
            vk.BufferUsageFlags.TRANSFER_SRC |
            vk.BufferUsageFlags.TRANSFER_DST;

        var vk_buf: vk.Buffer = vk.NULL_HANDLE;
        const bci = vk.BufferCreateInfo{ .size = size, .usage = all_usage };
        if (create_buf(self.dev, &bci, null, &vk_buf) != .success) return error.VkBufferFailed;
        self.frame_tracker.forgetBuffer(vk_buf);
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

        // D3D11_MAP_WRITE_DISCARD: reuse any persistent host-coherent backing whose
        // last_use_epoch is strictly older than all in-flight submissions so contents
        // always survive across Present() and mid-frame flushes. Only poll GPU fences
        // when a backing from a previous submitted epoch might actually become idle
        // (skipping vkWaitForFences entirely when all backings belong to the current epoch).
        var oldest_active = self.oldestActiveEpoch();
        const cnt = @min(@as(usize, buf.backing_count), res.MAX_BUFFER_BACKINGS);
        var polled = false;
        for (0..2) |_| {
            var has_prev_epoch_inflight = false;
            for (0..cnt) |i| {
                const bk = &buf.backings[i];
                if (bk.vk_buffer != vk.NULL_HANDLE and bk.vk_mapped != null and bk.vk_capacity >= needed) {
                    if (bk.last_use_epoch < oldest_active) {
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
                    if (bk.last_use_epoch < self.submit_epoch) {
                        has_prev_epoch_inflight = true;
                    }
                }
            }
            if (polled or !has_prev_epoch_inflight or !self.hasAnySubmittedSlot()) break;
            self.pollCompletedSlots();
            oldest_active = self.oldestActiveEpoch();
            polled = true;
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
            buf.last_use_epoch = 0;
            buf.gpu_dirty = true;
            buf.vk_stale = true;
        }

        if (buf.gpu_dirty or buf.vk_stale) {
            const src = buf.slice();
            const copy_n = @min(src.len, @as(usize, @intCast(buf.vk_capacity)));
            const in_flight = (buf.last_use_epoch >= self.oldestActiveEpoch());
            if (in_flight and copy_n > 0) {
                var staged_ok = false;
                if (self.frame_active) {
                    if (self.loader.vkCmdCopyBuffer) |cmd_copy| {
                        if (self.loader.vkCmdPipelineBarrier2) |cmd_barrier2| {
                            self.endActiveRendering();
                            var stg_buf: vk.Buffer = vk.NULL_HANDLE;
                            var stg_off: u64 = 0;
                            if (copy_n <= 4 * 1024 * 1024) {
                                if (self.allocRingSlice(src[0..copy_n], copy_n)) |sl| {
                                    stg_buf = sl.buf;
                                    stg_off = sl.offset;
                                }
                            }
                            if (stg_buf == vk.NULL_HANDLE) {
                                if (self.createHostBuffer(vk.BufferUsageFlags.TRANSFER_SRC, src[0..copy_n], copy_n)) |tb| {
                                    if (self.slots[self.cur_slot].deferred_staging.append(std.heap.page_allocator, tb)) |_| {
                                        stg_buf = tb.buf;
                                        stg_off = 0;
                                    } else |_| {
                                        var tmp = tb;
                                        self.destroyTempBuffer(&tmp);
                                    }
                                } else |_| {}
                            }
                            if (stg_buf != vk.NULL_HANDLE) {
                                _ = try self.frame_tracker.accessBuffer(buf.vk_buffer, .{
                                    .stage = vk.PipelineStageFlags2.COPY,
                                    .access = vk.AccessFlags2.TRANSFER_WRITE,
                                    .is_write = true,
                                });
                                self.frame_tracker.flush(self.frame_cmd, cmd_barrier2);
                                const region = [_]vk.BufferCopy{.{
                                    .srcOffset = stg_off,
                                    .dstOffset = 0,
                                    .size = copy_n,
                                }};
                                cmd_copy(self.frame_cmd, stg_buf, buf.vk_buffer, 1, &region);
                                staged_ok = true;
                            }
                        }
                    }
                }
                if (!staged_ok) {
                    self.waitAllSubmittedFrames();
                    if (buf.vk_mapped) |dst| {
                        @memcpy(dst[0..copy_n], src[0..copy_n]);
                        if (copy_n < buf.vk_capacity) {
                            @memset(dst[copy_n..@intCast(buf.vk_capacity)], 0);
                        }
                    }
                }
            } else if (buf.vk_mapped) |dst| {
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

        // UAV-capable buffers (D3D11_BIND_UNORDERED_ACCESS = 0x80) must always resolve to
        // their single persistent VkBuffer so CS/PS UAV writes and subsequent SRV/Indirect
        // reads stay coherent on the same device buffer rather than aliasing transient ring slices.
        if ((buf.desc.BindFlags & 0x80) != 0) {
            const vk_b = try self.syncPersistentBuffer(buf);
            return .{ .buffer = vk_b, .base_offset = 0, .capacity = buf.vk_capacity };
        }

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
                    vk.BufferUsageFlags.UNIFORM_TEXEL_BUFFER |
                    vk.BufferUsageFlags.STORAGE_TEXEL_BUFFER |
                    vk.BufferUsageFlags.UNIFORM_BUFFER |
                    vk.BufferUsageFlags.STORAGE_BUFFER |
                    vk.BufferUsageFlags.INDIRECT_BUFFER |
                    vk.BufferUsageFlags.TRANSFER_SRC;
                const tb = try self.createHostBuffer(all_usage, buf.slice(), needed);
                try slot.deferred_staging.append(std.heap.page_allocator, tb);
                return .{ .buffer = tb.buf, .base_offset = 0, .capacity = tb.size };
            }
        }

        const vk_b = try self.syncPersistentBuffer(buf);
        return .{ .buffer = vk_b, .base_offset = 0, .capacity = buf.vk_capacity };
    }

    pub fn ensurePersistentImage(self: *GpuDevice, tex: *res.Texture2D, is_depth_arg: bool, is_rt_target: bool) !void {
        if (tex.vk_image != vk.NULL_HANDLE) return;

        const create_img = self.loader.vkCreateImage orelse return error.MissingVulkanFn;
        const get_req = self.loader.vkGetImageMemoryRequirements orelse return error.MissingVulkanFn;
        const bind_img = self.loader.vkBindImageMemory orelse return error.MissingVulkanFn;
        const create_iv = self.loader.vkCreateImageView orelse return error.MissingVulkanFn;

        const is_depth = is_depth_arg or (tex.desc.BindFlags & 0x40) != 0 or isStencilFormat(tex.desc.Format) or
            tex.desc.Format == .D32_FLOAT or tex.desc.Format == .D16_UNORM;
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
        var want_storage = !is_depth and (tex.desc.BindFlags & 0x80) != 0;
        if (!is_depth and (is_rt or want_storage)) {
            if (self.loader.vkGetPhysicalDeviceFormatProperties) |get_fp| {
                var fp = vk.FormatProperties{};
                get_fp(self.phys_dev, fmt, &fp);
                if (is_rt and (fp.optimalTilingFeatures & vk.FormatFeatureFlags.COLOR_ATTACHMENT) == 0) {
                    fmt = .r8g8b8a8_unorm;
                    get_fp(self.phys_dev, fmt, &fp);
                }
                if (want_storage and (fp.optimalTilingFeatures & vk.FormatFeatureFlags.STORAGE_IMAGE) == 0) {
                    want_storage = false;
                }
            }
        }

        const aspect: u32 = if (want_stencil)
            (vk.ImageAspectFlags.DEPTH | vk.ImageAspectFlags.STENCIL)
        else if (is_depth)
            vk.ImageAspectFlags.DEPTH
        else
            vk.ImageAspectFlags.COLOR;
        var usage: u32 = if (is_depth)
            vk.ImageUsageFlags.DEPTH_STENCIL_ATTACHMENT | vk.ImageUsageFlags.SAMPLED | vk.ImageUsageFlags.TRANSFER_SRC | vk.ImageUsageFlags.TRANSFER_DST
        else if (is_rt)
            vk.ImageUsageFlags.COLOR_ATTACHMENT | vk.ImageUsageFlags.SAMPLED | vk.ImageUsageFlags.TRANSFER_SRC | vk.ImageUsageFlags.TRANSFER_DST
        else
            vk.ImageUsageFlags.SAMPLED | vk.ImageUsageFlags.TRANSFER_SRC | vk.ImageUsageFlags.TRANSFER_DST;
        if (want_storage) usage |= vk.ImageUsageFlags.STORAGE;

        const max_mips = res.computeFullMipLevels(tex.desc.Width, tex.desc.Height, 1);
        const mip_levels: u32 = if (tex.desc.SampleDesc.Count > 1)
            1
        else if (tex.desc.MipLevels == 0)
            max_mips
        else
            @min(tex.desc.MipLevels, max_mips);
        const array_layers: u32 = @max(tex.desc.ArraySize, 1);
        const is_cube_compat = (tex.desc.MiscFlags & 0x4) != 0 and array_layers >= 6 and tex.desc.Width == tex.desc.Height;
        // VK_IMAGE_CREATE_MUTABLE_FORMAT_BIT (0x8) | VK_IMAGE_CREATE_EXTENDED_USAGE_BIT (0x100)
        // allows creating _SRGB RTV/SRV views (via VkImageViewUsageCreateInfo without STORAGE)
        // on TYPELESS/UNORM images that also declare VK_IMAGE_USAGE_STORAGE_BIT.
        var img_flags: u32 = if (!is_depth) (0x0000_0008 | 0x0000_0100) else 0;
        if (is_cube_compat) img_flags |= 0x0000_0010; // VK_IMAGE_CREATE_CUBE_COMPATIBLE_BIT

        const ici = vk.ImageCreateInfo{
            .flags = img_flags,
            .format = fmt,
            .extent = .{ .width = tex.desc.Width, .height = tex.desc.Height, .depth = 1 },
            .mipLevels = mip_levels,
            .arrayLayers = array_layers,
            .usage = usage,
        };
        var img: vk.Image = vk.NULL_HANDLE;
        if (create_img(self.dev, &ici, null, &img) != .success) return error.VkImageFailed;
        self.frame_tracker.forgetImage(img);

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
            .subresourceRange = .{ .aspectMask = aspect, .baseMipLevel = 0, .levelCount = 1, .baseArrayLayer = 0, .layerCount = 1 },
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
        tex.vk_usage = usage;
        tex.vk_mip_levels = mip_levels;
        tex.vk_array_layers = array_layers;
        tex.has_stencil = want_stencil;
        tex.vk_layout = .undefined;
        tex.owner_gpu_id = self.gpu_id;
        // Ensure non-RT sampled textures upload their initialized CPU contents instead of sampling uninitialized VRAM.
        if (!is_depth and !is_rt) {
            tex.gpu_dirty = true;
        }
    }

    pub fn ensurePersistentTexture3D(self: *GpuDevice, tex: *res.Texture3D) !void {
        if (tex.vk_image != vk.NULL_HANDLE) return;
        const create_img = self.loader.vkCreateImage orelse return error.MissingVulkanFn;
        const get_req = self.loader.vkGetImageMemoryRequirements orelse return error.MissingVulkanFn;
        const bind_img = self.loader.vkBindImageMemory orelse return error.MissingVulkanFn;
        const create_iv = self.loader.vkCreateImageView orelse return error.MissingVulkanFn;

        const raw_fmt = dxgi.toVkFormat(tex.desc.Format);
        var fmt: vk.Format = if (raw_fmt == .undefined) .r8g8b8a8_unorm else raw_fmt;
        const is_rt = (tex.desc.BindFlags & 0x20) != 0;
        var want_storage = (tex.desc.BindFlags & 0x80) != 0;
        if (is_rt or want_storage) {
            if (self.loader.vkGetPhysicalDeviceFormatProperties) |get_fp| {
                var fp = vk.FormatProperties{};
                get_fp(self.phys_dev, fmt, &fp);
                if (is_rt and (fp.optimalTilingFeatures & vk.FormatFeatureFlags.COLOR_ATTACHMENT) == 0) {
                    fmt = .r8g8b8a8_unorm;
                    get_fp(self.phys_dev, fmt, &fp);
                }
                if (want_storage and (fp.optimalTilingFeatures & vk.FormatFeatureFlags.STORAGE_IMAGE) == 0) {
                    want_storage = false;
                }
            }
        }
        var usage: u32 = vk.ImageUsageFlags.SAMPLED | vk.ImageUsageFlags.TRANSFER_SRC | vk.ImageUsageFlags.TRANSFER_DST;
        if (is_rt) usage |= vk.ImageUsageFlags.COLOR_ATTACHMENT;
        if (want_storage) usage |= vk.ImageUsageFlags.STORAGE;

        const max_mips = res.computeFullMipLevels(tex.desc.Width, tex.desc.Height, tex.desc.Depth);
        const mip_levels: u32 = if (tex.desc.MipLevels == 0) max_mips else @min(tex.desc.MipLevels, max_mips);

        // VK_IMAGE_CREATE_MUTABLE_FORMAT_BIT (0x8) | VK_IMAGE_CREATE_2D_ARRAY_COMPATIBLE_BIT (0x20) |
        // VK_IMAGE_CREATE_EXTENDED_USAGE_BIT (0x100) enables 2D/2D_ARRAY/SRGB views on Texture3D.
        const ici = vk.ImageCreateInfo{
            .flags = 0x0000_0128,
            .imageType = 2, // VK_IMAGE_TYPE_3D
            .format = fmt,
            .extent = .{ .width = tex.desc.Width, .height = tex.desc.Height, .depth = tex.desc.Depth },
            .mipLevels = mip_levels,
            .usage = usage,
        };
        var img: vk.Image = vk.NULL_HANDLE;
        if (create_img(self.dev, &ici, null, &img) != .success) return error.VkImageFailed;
        self.frame_tracker.forgetImage(img);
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

        const ivci = vk.ImageViewCreateInfo{
            .image = img,
            .viewType = 2, // VK_IMAGE_VIEW_TYPE_3D
            .format = fmt,
            .subresourceRange = .{ .aspectMask = vk.ImageAspectFlags.COLOR, .baseMipLevel = 0, .levelCount = mip_levels, .baseArrayLayer = 0, .layerCount = 1 },
        };
        var view: vk.ImageView = vk.NULL_HANDLE;
        if (create_iv(self.dev, &ivci, null, &view) != .success) return error.VkImageViewFailed;
        tex.vk_image = img;
        tex.vk_mem = mem;
        tex.vk_chunk_id = chunk_id;
        tex.vk_alloc_offset = bind_offset;
        tex.vk_alloc_size = alloc_size;
        tex.owner_gpu_id = self.gpu_id;
        tex.vk_view = view;
        tex.vk_fmt = fmt;
        tex.vk_usage = usage;
        tex.vk_mip_levels = mip_levels;
        tex.vk_layout = .undefined;
        tex.gpu_dirty = tex.has_contents;
    }

    fn uploadTexture3DData(self: *GpuDevice, tex: *res.Texture3D) !void {
        self.endActiveRendering();
        const cmd_copy_b2i = self.loader.vkCmdCopyBufferToImage orelse return error.MissingVulkanFn;
        const cmd_barrier2 = self.loader.vkCmdPipelineBarrier2 orelse return error.MissingVulkanFn;
        // A stale CPU mirror must not replace a GPU-filled volume.
        if (tex.cpu_stale) {
            tex.gpu_dirty = false;
            return;
        }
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
            .imageExtent = .{ .width = tex.desc.Width, .height = tex.desc.Height, .depth = tex.desc.Depth },
        }};
        cmd_copy_b2i(self.frame_cmd, src_buf, tex.vk_image, .transfer_dst_optimal, 1, &region);
        tex.gpu_dirty = false;
        tex.vk_layout = .transfer_dst_optimal;
    }

    pub const ViewImageParams = struct {
        view_type: u32 = 1, // VK_IMAGE_VIEW_TYPE_2D
        base_mip: u32 = 0,
        level_count: u32 = 1,
        base_layer: u32 = 0,
        layer_count: u32 = 1,
        aspect_mask: u32 = vk.ImageAspectFlags.COLOR,
        format: vk.Format = .r8g8b8a8_unorm,
        is_a8: bool = false,
        min_lod_clamp: f32 = 0.0,
    };

    pub fn resolveTexture2DViewParams(
        v: *const res.View,
        tex: *const res.Texture2D,
        base_fmt: vk.Format,
        allow_cube_array: bool,
    ) ViewImageParams {
        const tex_mips: u32 = @max(tex.vk_mip_levels, 1);
        const tex_layers: u32 = @max(tex.vk_array_layers, 1);
        const is_cube_img = (tex.desc.MiscFlags & 0x4) != 0 and tex_layers >= 6 and tex.desc.Width == tex.desc.Height;
        const is_depth_tex = (base_fmt == .d32_sfloat or base_fmt == .d32_sfloat_s8_uint or base_fmt == .d24_unorm_s8_uint or base_fmt == .d16_unorm);

        var out = ViewImageParams{ .format = base_fmt };
        var view_dxgi: dxgi.DXGI_FORMAT = .UNKNOWN;

        switch (v.kind) {
            .srv => {
                view_dxgi = v.srv_desc.Format;
                const dim = v.srv_desc.ViewDimension;
                const req_base = @min(v.srv_desc.u0, tex_mips - 1);
                const rem_mips = tex_mips - req_base;
                const req_levels = if (v.srv_desc.u1 == 0 or v.srv_desc.u1 == 0xFFFF_FFFF) rem_mips else @min(v.srv_desc.u1, rem_mips);
                out.base_mip = req_base;
                out.level_count = @max(req_levels, 1);
                if (tex.min_lod > 0.0 and out.level_count > 1) {
                    const max_rel: f32 = @floatFromInt(out.level_count - 1);
                    out.min_lod_clamp = std.math.clamp(tex.min_lod - @as(f32, @floatFromInt(out.base_mip)), 0.0, max_rel);
                }

                switch (dim) {
                    0 => { // UNKNOWN (default SRV created with pDesc == NULL): infer from resource desc
                        if (is_cube_img and tex_layers > 6 and allow_cube_array) {
                            out.view_type = 6; // CUBE_ARRAY
                            out.base_layer = 0;
                            out.layer_count = (tex_layers / 6) * 6;
                        } else if (is_cube_img) {
                            out.view_type = 3; // CUBE
                            out.base_layer = 0;
                            out.layer_count = 6;
                        } else if (tex_layers > 1) {
                            out.view_type = 5; // 2D_ARRAY
                            out.base_layer = 0;
                            out.layer_count = tex_layers;
                        } else {
                            out.view_type = 1;
                            out.base_layer = 0;
                            out.layer_count = 1;
                        }
                    },
                    3, 5 => { // TEXTURE1DARRAY / TEXTURE2DARRAY
                        out.view_type = 5;
                        out.base_layer = @min(v.srv_desc.u2, tex_layers - 1);
                        const rem = tex_layers - out.base_layer;
                        out.layer_count = if (v.srv_desc.u3 == 0 or v.srv_desc.u3 == 0xFFFF_FFFF) rem else @max(@min(v.srv_desc.u3, rem), 1);
                    },
                    7 => { // TEXTURE2DMSARRAY
                        out.view_type = 5;
                        out.base_mip = 0;
                        out.level_count = 1;
                        out.base_layer = @min(v.srv_desc.u0, tex_layers - 1);
                        const rem = tex_layers - out.base_layer;
                        out.layer_count = if (v.srv_desc.u1 == 0 or v.srv_desc.u1 == 0xFFFF_FFFF) rem else @max(@min(v.srv_desc.u1, rem), 1);
                    },
                    9 => { // TEXTURECUBE
                        if (is_cube_img) {
                            out.view_type = 3; // CUBE
                            out.base_layer = 0;
                            out.layer_count = 6;
                        } else {
                            out.view_type = 1;
                            out.base_layer = 0;
                            out.layer_count = 1;
                        }
                    },
                    10 => { // TEXTURECUBEARRAY
                        if (is_cube_img and allow_cube_array) {
                            out.view_type = 6; // CUBE_ARRAY
                            out.base_layer = @min(v.srv_desc.u2, tex_layers - 6);
                            const rem = tex_layers - out.base_layer;
                            const req_faces = if (v.srv_desc.u3 == 0 or v.srv_desc.u3 == 0xFFFF_FFFF)
                                (rem / 6) * 6
                            else
                                @min(v.srv_desc.u3 *| 6, (rem / 6) * 6);
                            out.layer_count = @max(req_faces, 6);
                        } else if (is_cube_img) {
                            out.view_type = 3;
                            out.base_layer = 0;
                            out.layer_count = 6;
                        } else {
                            out.view_type = 1;
                            out.base_layer = 0;
                            out.layer_count = 1;
                        }
                    },
                    else => { // TEXTURE2D / TEXTURE2DMS / UNKNOWN
                        out.view_type = 1;
                        out.base_layer = 0;
                        out.layer_count = 1;
                    },
                }

                if (is_depth_tex) {
                    out.format = base_fmt;
                    out.aspect_mask = if (view_dxgi == .X24_TYPELESS_G8_UINT or view_dxgi == .X32_TYPELESS_G8X24_UINT)
                        vk.ImageAspectFlags.STENCIL
                    else
                        vk.ImageAspectFlags.DEPTH;
                    return out;
                }
            },
            .rtv => {
                view_dxgi = v.rtv_desc.Format;
                const dim = v.rtv_desc.ViewDimension;
                out.base_mip = @min(v.rtv_desc.u0, tex_mips - 1);
                out.level_count = 1;
                if (dim == 3 or dim == 5) { // TEXTURE1DARRAY / TEXTURE2DARRAY
                    out.base_layer = @min(v.rtv_desc.u1, tex_layers - 1);
                    const rem = tex_layers - out.base_layer;
                    out.layer_count = if (v.rtv_desc.u2 == 0 or v.rtv_desc.u2 == 0xFFFF_FFFF) rem else @max(@min(v.rtv_desc.u2, rem), 1);
                    out.view_type = if (out.layer_count > 1 or out.base_layer > 0) 5 else 1;
                } else if (dim == 7) { // TEXTURE2DMSARRAY
                    out.base_mip = 0;
                    out.base_layer = @min(v.rtv_desc.u0, tex_layers - 1);
                    const rem = tex_layers - out.base_layer;
                    out.layer_count = if (v.rtv_desc.u1 == 0 or v.rtv_desc.u1 == 0xFFFF_FFFF) rem else @max(@min(v.rtv_desc.u1, rem), 1);
                    out.view_type = if (out.layer_count > 1 or out.base_layer > 0) 5 else 1;
                } else {
                    out.view_type = 1;
                    out.base_layer = 0;
                    out.layer_count = 1;
                }
            },
            .uav => {
                view_dxgi = v.uav_desc.Format;
                const dim = v.uav_desc.ViewDimension;
                out.base_mip = @min(v.uav_desc.u0, tex_mips - 1);
                out.level_count = 1;
                if (dim == 3 or dim == 5) { // TEXTURE1DARRAY / TEXTURE2DARRAY
                    out.view_type = 5;
                    out.base_layer = @min(v.uav_desc.u1, tex_layers - 1);
                    const rem = tex_layers - out.base_layer;
                    out.layer_count = if (v.uav_desc.u2 == 0 or v.uav_desc.u2 == 0xFFFF_FFFF) rem else @max(@min(v.uav_desc.u2, rem), 1);
                } else {
                    out.view_type = 1;
                    out.base_layer = 0;
                    out.layer_count = 1;
                }
            },
            .dsv => {
                view_dxgi = v.dsv_desc.Format;
                const dim = v.dsv_desc.ViewDimension;
                out.base_mip = @min(v.dsv_desc.u0, tex_mips - 1);
                out.level_count = 1;
                if (dim == 2 or dim == 4) { // TEXTURE1DARRAY / TEXTURE2DARRAY
                    out.base_layer = @min(v.dsv_desc.u1, tex_layers - 1);
                    const rem = tex_layers - out.base_layer;
                    out.layer_count = if (v.dsv_desc.u2 == 0 or v.dsv_desc.u2 == 0xFFFF_FFFF) rem else @max(@min(v.dsv_desc.u2, rem), 1);
                    out.view_type = if (out.layer_count > 1 or out.base_layer > 0) 5 else 1;
                } else if (dim == 6) { // TEXTURE2DMSARRAY
                    out.base_mip = 0;
                    out.base_layer = @min(v.dsv_desc.u0, tex_layers - 1);
                    const rem = tex_layers - out.base_layer;
                    out.layer_count = if (v.dsv_desc.u1 == 0 or v.dsv_desc.u1 == 0xFFFF_FFFF) rem else @max(@min(v.dsv_desc.u1, rem), 1);
                    out.view_type = if (out.layer_count > 1 or out.base_layer > 0) 5 else 1;
                } else {
                    out.view_type = 1;
                    out.base_layer = 0;
                    out.layer_count = 1;
                }
                out.format = base_fmt;
                out.aspect_mask = if (tex.has_stencil) (vk.ImageAspectFlags.DEPTH | vk.ImageAspectFlags.STENCIL) else vk.ImageAspectFlags.DEPTH;
                return out;
            },
        }

        const desired_raw = dxgi.toVkFormat(view_dxgi);
        out.format = if (desired_raw == .undefined) base_fmt else desired_raw;
        out.aspect_mask = vk.ImageAspectFlags.COLOR;
        out.is_a8 = (view_dxgi == .A8_UNORM or tex.desc.Format == .A8_UNORM);
        return out;
    }

    fn ensureViewImageView(
        self: *GpuDevice,
        view_opt: ?*res.View,
        tex: *res.Texture2D,
        is_depth: bool,
    ) struct { view: vk.ImageView, fmt: vk.Format, base_mip: u32, layer_count: u32, view_type: u32 } {
        const base_fmt: vk.Format = if (tex.vk_fmt != .undefined) tex.vk_fmt else .r8g8b8a8_unorm;
        const v = view_opt orelse return .{ .view = tex.vk_view, .fmt = base_fmt, .base_mip = 0, .layer_count = 1, .view_type = 1 };

        const params = resolveTexture2DViewParams(v, tex, base_fmt, self.features.image_cube_array);
        const is_depth_tex = (base_fmt == .d32_sfloat or base_fmt == .d32_sfloat_s8_uint or base_fmt == .d24_unorm_s8_uint or base_fmt == .d16_unorm);
        // `tex.vk_view` is created with baseMipLevel=0, levelCount=1, layerCount=1 (safe for single-mip RTVs/DSVs).
        // Multi-mip SRVs (`level_count > 1`) must allocate their own view covering all requested mip levels.
        const matches_default = !is_depth_tex and !is_depth and
            params.view_type == 1 and
            params.base_mip == 0 and params.level_count == 1 and
            params.base_layer == 0 and params.layer_count == 1 and
            params.format == base_fmt and
            (v.kind != .srv or params.min_lod_clamp == 0.0);
        const matches_default_dsv = is_depth and
            params.view_type == 1 and
            params.base_mip == 0 and params.level_count == 1 and
            params.base_layer == 0 and params.layer_count == 1;
        if (matches_default or matches_default_dsv) {
            return .{ .view = tex.vk_view, .fmt = base_fmt, .base_mip = 0, .layer_count = 1, .view_type = 1 };
        }
        const lod_gen_ok = (v.kind != .srv) or (v.vk_view_min_lod_gen == tex.min_lod_gen);
        if (v.vk_view != vk.NULL_HANDLE and v.vk_view_fmt == params.format and lod_gen_ok) {
            return .{ .view = v.vk_view, .fmt = params.format, .base_mip = params.base_mip, .layer_count = params.layer_count, .view_type = params.view_type };
        }

        const create_iv = self.loader.vkCreateImageView orelse return .{ .view = tex.vk_view, .fmt = base_fmt, .base_mip = params.base_mip, .layer_count = params.layer_count, .view_type = 1 };
        const comps: vk.ComponentMapping = if (params.is_a8)
            .{ .r = 1, .g = 1, .b = 1, .a = 3 }
        else
            .{};
        // Strip VK_IMAGE_USAGE_STORAGE_BIT for sRGB views on STORAGE-capable images
        // (Vulkan VUID-VkImageViewCreateInfo-image-01762) so sRGB RTV/SRV creation succeeds.
        const need_usage_override = isSrgbVkFormat(params.format) and (tex.vk_usage & vk.ImageUsageFlags.STORAGE) != 0;
        var next_ptr: ?*const anyopaque = null;
        var view_usage_ci = vk.ImageViewUsageCreateInfo{
            .usage = tex.vk_usage & ~vk.ImageUsageFlags.STORAGE,
        };
        if (need_usage_override) {
            view_usage_ci.pNext = next_ptr;
            next_ptr = &view_usage_ci;
        }
        var eff_base_mip = params.base_mip;
        var eff_level_count = params.level_count;
        var min_lod_ci = vk.ImageViewMinLodCreateInfoEXT{
            .minLod = params.min_lod_clamp,
        };
        if (v.kind == .srv and params.min_lod_clamp > 0.0) {
            if (self.features.image_view_min_lod) {
                min_lod_ci.pNext = next_ptr;
                next_ptr = &min_lod_ci;
            } else {
                const shift: u32 = @min(@as(u32, @intFromFloat(@floor(params.min_lod_clamp))), eff_level_count - 1);
                eff_base_mip += shift;
                eff_level_count -= shift;
            }
        }
        const ivci = vk.ImageViewCreateInfo{
            .pNext = next_ptr,
            .image = tex.vk_image,
            .viewType = params.view_type,
            .format = params.format,
            .components = comps,
            .subresourceRange = .{
                .aspectMask = params.aspect_mask,
                .baseMipLevel = eff_base_mip,
                .levelCount = eff_level_count,
                .baseArrayLayer = params.base_layer,
                .layerCount = params.layer_count,
            },
        };
        var iv: vk.ImageView = vk.NULL_HANDLE;
        if (create_iv(self.dev, &ivci, null, &iv) != .success or iv == vk.NULL_HANDLE) {
            // A rejected min-lod view must not collapse the chain onto the single-mip default view.
            if (!(v.kind == .srv and params.min_lod_clamp > 0.0)) {
                return .{ .view = tex.vk_view, .fmt = base_fmt, .base_mip = params.base_mip, .layer_count = 1, .view_type = 1 };
            }
            const shift: u32 = @min(@as(u32, @intFromFloat(@floor(params.min_lod_clamp))), params.level_count - 1);
            const fallback_next: ?*const anyopaque = if (need_usage_override) &view_usage_ci else null;
            const ivci_fb = vk.ImageViewCreateInfo{
                .pNext = fallback_next,
                .image = tex.vk_image,
                .viewType = params.view_type,
                .format = params.format,
                .components = comps,
                .subresourceRange = .{
                    .aspectMask = params.aspect_mask,
                    .baseMipLevel = params.base_mip + shift,
                    .levelCount = params.level_count - shift,
                    .baseArrayLayer = params.base_layer,
                    .layerCount = params.layer_count,
                },
            };
            iv = vk.NULL_HANDLE;
            if (create_iv(self.dev, &ivci_fb, null, &iv) != .success or iv == vk.NULL_HANDLE) {
                return .{ .view = tex.vk_view, .fmt = base_fmt, .base_mip = params.base_mip, .layer_count = 1, .view_type = 1 };
            }
            eff_base_mip = params.base_mip + shift;
        }
        if (v.vk_view != vk.NULL_HANDLE) self.enqueueRetiredImageView(v.vk_view);
        v.vk_view = iv;
        v.vk_view_fmt = params.format;
        v.vk_view_min_lod_gen = tex.min_lod_gen;
        return .{ .view = iv, .fmt = params.format, .base_mip = eff_base_mip, .layer_count = params.layer_count, .view_type = params.view_type };
    }

    /// Creates or retrieves an alternate VkImageView when a shader expects a compatible
    /// arrayed/cube view type (e.g. TextureCube -> TextureCubeArray or Texture2D -> Texture2DArray).
    fn ensureCompatibleSrvView(
        self: *GpuDevice,
        v: *res.View,
        tex: *res.Texture2D,
        want_vt: u32,
    ) ?vk.ImageView {
        const base_fmt: vk.Format = if (tex.vk_fmt != .undefined) tex.vk_fmt else .r8g8b8a8_unorm;
        const params = resolveTexture2DViewParams(v, tex, base_fmt, self.features.image_cube_array);
        const tex_layers: u32 = @max(tex.vk_array_layers, 1);
        const is_cube_img = (tex.desc.MiscFlags & 0x4) != 0 and tex_layers >= 6 and tex.desc.Width == tex.desc.Height;

        var alt_layers = params.layer_count;
        var alt_base_layer = params.base_layer;
        if (want_vt == 6) { // CUBE_ARRAY
            if (!is_cube_img or !self.features.image_cube_array) return null;
            alt_base_layer = 0;
            alt_layers = (tex_layers / 6) * 6;
            if (alt_layers < 6) return null;
        } else if (want_vt == 3) { // CUBE
            if (!is_cube_img) return null;
            alt_base_layer = 0;
            alt_layers = 6;
        } else if (want_vt == 5) { // 2D_ARRAY
            if (alt_base_layer >= tex_layers) alt_base_layer = 0;
            alt_layers = @max(@min(alt_layers, tex_layers - alt_base_layer), 1);
        } else if (want_vt == 1) { // 2D
            if (alt_base_layer >= tex_layers) alt_base_layer = 0;
            alt_layers = 1;
        } else {
            return null;
        }

        const alt_lod_ok = (v.kind != .srv) or (v.vk_view_alt_min_lod_gen == tex.min_lod_gen);
        if (v.vk_view_alt != vk.NULL_HANDLE and v.vk_view_alt_type == want_vt and v.vk_view_alt_fmt == params.format and alt_lod_ok) {
            return v.vk_view_alt;
        }
        const create_iv = self.loader.vkCreateImageView orelse return null;
        const comps: vk.ComponentMapping = if (params.is_a8) .{ .r = 1, .g = 1, .b = 1, .a = 3 } else .{};
        const need_usage_override = isSrgbVkFormat(params.format) and (tex.vk_usage & vk.ImageUsageFlags.STORAGE) != 0;
        var next_ptr: ?*const anyopaque = null;
        var view_usage_ci = vk.ImageViewUsageCreateInfo{
            .usage = tex.vk_usage & ~vk.ImageUsageFlags.STORAGE,
        };
        if (need_usage_override) {
            view_usage_ci.pNext = next_ptr;
            next_ptr = &view_usage_ci;
        }
        var eff_base_mip = params.base_mip;
        var eff_level_count = params.level_count;
        var min_lod_ci = vk.ImageViewMinLodCreateInfoEXT{
            .minLod = params.min_lod_clamp,
        };
        if (v.kind == .srv and params.min_lod_clamp > 0.0) {
            if (self.features.image_view_min_lod) {
                min_lod_ci.pNext = next_ptr;
                next_ptr = &min_lod_ci;
            } else {
                const shift: u32 = @min(@as(u32, @intFromFloat(@floor(params.min_lod_clamp))), eff_level_count - 1);
                eff_base_mip += shift;
                eff_level_count -= shift;
            }
        }
        const ivci = vk.ImageViewCreateInfo{
            .pNext = next_ptr,
            .image = tex.vk_image,
            .viewType = want_vt,
            .format = params.format,
            .components = comps,
            .subresourceRange = .{
                .aspectMask = params.aspect_mask,
                .baseMipLevel = eff_base_mip,
                .levelCount = eff_level_count,
                .baseArrayLayer = alt_base_layer,
                .layerCount = alt_layers,
            },
        };
        var iv: vk.ImageView = vk.NULL_HANDLE;
        if (create_iv(self.dev, &ivci, null, &iv) == .success and iv != vk.NULL_HANDLE) {
            if (v.vk_view_alt != vk.NULL_HANDLE) self.enqueueRetiredImageView(v.vk_view_alt);
            v.vk_view_alt = iv;
            v.vk_view_alt_type = want_vt;
            v.vk_view_alt_fmt = params.format;
            v.vk_view_alt_min_lod_gen = tex.min_lod_gen;
            return iv;
        }
        return null;
    }

    fn ensureDummyResources(self: *GpuDevice) !void {
        if (self.dummy_ready) return;
        const create_img = self.loader.vkCreateImage orelse return;
        const get_img_req = self.loader.vkGetImageMemoryRequirements orelse return;
        const bind_img = self.loader.vkBindImageMemory orelse return;
        const create_iv = self.loader.vkCreateImageView orelse return;
        const alloc_mem = self.loader.vkAllocateMemory orelse return;

        // 1. 256-byte zeroed dummy buffer (UBO / SSBO / UAV / TexelBuffer fallback)
        const zero_bytes: [256]u8 = @splat(0);
        const tb = try self.createHostBuffer(
            vk.BufferUsageFlags.UNIFORM_BUFFER | vk.BufferUsageFlags.STORAGE_BUFFER | vk.BufferUsageFlags.UNIFORM_TEXEL_BUFFER | vk.BufferUsageFlags.STORAGE_TEXEL_BUFFER | vk.BufferUsageFlags.TRANSFER_DST,
            &zero_bytes,
            zero_bytes.len,
        );
        self.dummy_buf = tb.buf;
        self.dummy_buf_mem = if (tb.sub_alloc.size == 0) tb.mem else vk.NULL_HANDLE;
        if (self.loader.vkCreateBufferView) |cbv| {
            const bvf = vk.BufferViewCreateInfo{ .buffer = self.dummy_buf, .format = .r32g32b32a32_sfloat, .offset = 0, .range = 256 };
            _ = cbv(self.dev, &bvf, null, &self.dummy_buf_view_f32);
            const bvu = vk.BufferViewCreateInfo{ .buffer = self.dummy_buf, .format = .r32g32b32a32_uint, .offset = 0, .range = 256 };
            _ = cbv(self.dev, &bvu, null, &self.dummy_buf_view_u32);
            const bvi = vk.BufferViewCreateInfo{ .buffer = self.dummy_buf, .format = .r32g32b32a32_sint, .offset = 0, .range = 256 };
            _ = cbv(self.dev, &bvi, null, &self.dummy_buf_view_i32);
        }

        // 2. 1x1x6 cube-compatible dummy 2D image (2D / 2D_ARRAY / CUBE / CUBE_ARRAY views)
        const ici2 = vk.ImageCreateInfo{
            .flags = 0x0000_0010, // VK_IMAGE_CREATE_CUBE_COMPATIBLE_BIT
            .format = .r8g8b8a8_unorm,
            .extent = .{ .width = 1, .height = 1, .depth = 1 },
            .mipLevels = 1,
            .arrayLayers = 6,
            .usage = vk.ImageUsageFlags.SAMPLED | vk.ImageUsageFlags.STORAGE | vk.ImageUsageFlags.TRANSFER_DST,
        };
        if (create_img(self.dev, &ici2, null, &self.dummy_img_2d) == .success) {
            var req = vk.MemoryRequirements{};
            get_img_req(self.dev, self.dummy_img_2d, &req);
            if (findMemoryType(&self.mem_props, req.memoryTypeBits, vk.MemoryPropertyFlags.DEVICE_LOCAL) orelse
                findMemoryType(&self.mem_props, req.memoryTypeBits, 0)) |mt|
            {
                const mai = vk.MemoryAllocateInfo{ .allocationSize = req.size, .memoryTypeIndex = mt };
                if (alloc_mem(self.dev, &mai, null, &self.dummy_img_2d_mem) == .success and
                    bind_img(self.dev, self.dummy_img_2d, self.dummy_img_2d_mem, 0) == .success)
                {
                    const v2d = vk.ImageViewCreateInfo{
                        .image = self.dummy_img_2d,
                        .viewType = 1,
                        .format = .r8g8b8a8_unorm,
                        .subresourceRange = .{ .aspectMask = vk.ImageAspectFlags.COLOR, .baseMipLevel = 0, .levelCount = 1, .baseArrayLayer = 0, .layerCount = 1 },
                    };
                    _ = create_iv(self.dev, &v2d, null, &self.dummy_view_2d);
                    const v2da = vk.ImageViewCreateInfo{
                        .image = self.dummy_img_2d,
                        .viewType = 5,
                        .format = .r8g8b8a8_unorm,
                        .subresourceRange = .{ .aspectMask = vk.ImageAspectFlags.COLOR, .baseMipLevel = 0, .levelCount = 1, .baseArrayLayer = 0, .layerCount = 1 },
                    };
                    _ = create_iv(self.dev, &v2da, null, &self.dummy_view_2d_array);
                    const vcube = vk.ImageViewCreateInfo{
                        .image = self.dummy_img_2d,
                        .viewType = 3,
                        .format = .r8g8b8a8_unorm,
                        .subresourceRange = .{ .aspectMask = vk.ImageAspectFlags.COLOR, .baseMipLevel = 0, .levelCount = 1, .baseArrayLayer = 0, .layerCount = 6 },
                    };
                    _ = create_iv(self.dev, &vcube, null, &self.dummy_view_cube);
                    if (self.features.image_cube_array) {
                        const vca = vk.ImageViewCreateInfo{
                            .image = self.dummy_img_2d,
                            .viewType = 6,
                            .format = .r8g8b8a8_unorm,
                            .subresourceRange = .{ .aspectMask = vk.ImageAspectFlags.COLOR, .baseMipLevel = 0, .levelCount = 1, .baseArrayLayer = 0, .layerCount = 6 },
                        };
                        _ = create_iv(self.dev, &vca, null, &self.dummy_view_cube_array);
                    } else {
                        self.dummy_view_cube_array = self.dummy_view_cube;
                    }
                }
            }
        }

        // 3. 1x1x1 dummy 3D image
        const ici3 = vk.ImageCreateInfo{
            .imageType = 2,
            .format = .r8g8b8a8_unorm,
            .extent = .{ .width = 1, .height = 1, .depth = 1 },
            .mipLevels = 1,
            .arrayLayers = 1,
            .usage = vk.ImageUsageFlags.SAMPLED | vk.ImageUsageFlags.STORAGE | vk.ImageUsageFlags.TRANSFER_DST,
        };
        if (create_img(self.dev, &ici3, null, &self.dummy_img_3d) == .success) {
            var req = vk.MemoryRequirements{};
            get_img_req(self.dev, self.dummy_img_3d, &req);
            if (findMemoryType(&self.mem_props, req.memoryTypeBits, vk.MemoryPropertyFlags.DEVICE_LOCAL) orelse
                findMemoryType(&self.mem_props, req.memoryTypeBits, 0)) |mt|
            {
                const mai = vk.MemoryAllocateInfo{ .allocationSize = req.size, .memoryTypeIndex = mt };
                if (alloc_mem(self.dev, &mai, null, &self.dummy_img_3d_mem) == .success and
                    bind_img(self.dev, self.dummy_img_3d, self.dummy_img_3d_mem, 0) == .success)
                {
                    const v3d = vk.ImageViewCreateInfo{
                        .image = self.dummy_img_3d,
                        .viewType = 2,
                        .format = .r8g8b8a8_unorm,
                        .subresourceRange = .{ .aspectMask = vk.ImageAspectFlags.COLOR, .baseMipLevel = 0, .levelCount = 1, .baseArrayLayer = 0, .layerCount = 1 },
                    };
                    _ = create_iv(self.dev, &v3d, null, &self.dummy_view_3d);
                }
            }
        }

        // 4. 1x1 6-layer dummy depth image (D16_UNORM) for depth-comparison samplers
        const icid = vk.ImageCreateInfo{
            .flags = 0x10, // VK_IMAGE_CREATE_CUBE_COMPATIBLE_BIT
            .imageType = 1,
            .format = .d16_unorm,
            .extent = .{ .width = 1, .height = 1, .depth = 1 },
            .mipLevels = 1,
            .arrayLayers = 6,
            .usage = vk.ImageUsageFlags.SAMPLED | vk.ImageUsageFlags.DEPTH_STENCIL_ATTACHMENT,
        };
        if (create_img(self.dev, &icid, null, &self.dummy_depth_img) == .success) {
            var req = vk.MemoryRequirements{};
            get_img_req(self.dev, self.dummy_depth_img, &req);
            if (findMemoryType(&self.mem_props, req.memoryTypeBits, vk.MemoryPropertyFlags.DEVICE_LOCAL) orelse
                findMemoryType(&self.mem_props, req.memoryTypeBits, 0)) |mt|
            {
                const mai = vk.MemoryAllocateInfo{ .allocationSize = req.size, .memoryTypeIndex = mt };
                if (alloc_mem(self.dev, &mai, null, &self.dummy_depth_mem) == .success and
                    bind_img(self.dev, self.dummy_depth_img, self.dummy_depth_mem, 0) == .success)
                {
                    const d2d = vk.ImageViewCreateInfo{
                        .image = self.dummy_depth_img,
                        .viewType = 1,
                        .format = .d16_unorm,
                        .subresourceRange = .{ .aspectMask = vk.ImageAspectFlags.DEPTH, .baseMipLevel = 0, .levelCount = 1, .baseArrayLayer = 0, .layerCount = 1 },
                    };
                    _ = create_iv(self.dev, &d2d, null, &self.dummy_depth_view_2d);
                    const d2da = vk.ImageViewCreateInfo{
                        .image = self.dummy_depth_img,
                        .viewType = 5,
                        .format = .d16_unorm,
                        .subresourceRange = .{ .aspectMask = vk.ImageAspectFlags.DEPTH, .baseMipLevel = 0, .levelCount = 1, .baseArrayLayer = 0, .layerCount = 6 },
                    };
                    _ = create_iv(self.dev, &d2da, null, &self.dummy_depth_view_2d_array);
                    const dcube = vk.ImageViewCreateInfo{
                        .image = self.dummy_depth_img,
                        .viewType = 3,
                        .format = .d16_unorm,
                        .subresourceRange = .{ .aspectMask = vk.ImageAspectFlags.DEPTH, .baseMipLevel = 0, .levelCount = 1, .baseArrayLayer = 0, .layerCount = 6 },
                    };
                    _ = create_iv(self.dev, &dcube, null, &self.dummy_depth_view_cube);
                    if (self.features.image_cube_array) {
                        const dca = vk.ImageViewCreateInfo{
                            .image = self.dummy_depth_img,
                            .viewType = 6,
                            .format = .d16_unorm,
                            .subresourceRange = .{ .aspectMask = vk.ImageAspectFlags.DEPTH, .baseMipLevel = 0, .levelCount = 1, .baseArrayLayer = 0, .layerCount = 6 },
                        };
                        _ = create_iv(self.dev, &dca, null, &self.dummy_depth_view_cube_array);
                    } else {
                        self.dummy_depth_view_cube_array = self.dummy_depth_view_cube;
                    }
                }
            }
        }

        // Clear dummy images to zero and transition them permanently to GENERAL layout.
        if (self.loader.vkCmdPipelineBarrier2) |cmd_barrier2| {
            self.endActiveRendering();
            const zclr = vk.ClearColorValue{ .float32 = .{ 0, 0, 0, 0 } };
            if (self.dummy_img_2d != vk.NULL_HANDLE) {
                _ = try self.frame_tracker.transitionImage(self.dummy_img_2d, vk.ImageAspectFlags.COLOR, .{
                    .layout = .general,
                    .stage = vk.PipelineStageFlags2.CLEAR,
                    .access = vk.AccessFlags2.TRANSFER_WRITE,
                    .is_write = true,
                });
            }
            if (self.dummy_img_3d != vk.NULL_HANDLE) {
                _ = try self.frame_tracker.transitionImage(self.dummy_img_3d, vk.ImageAspectFlags.COLOR, .{
                    .layout = .general,
                    .stage = vk.PipelineStageFlags2.CLEAR,
                    .access = vk.AccessFlags2.TRANSFER_WRITE,
                    .is_write = true,
                });
            }
            self.frame_tracker.flush(self.frame_cmd, cmd_barrier2);
            if (self.loader.vkCmdClearColorImage) |cmd_clr| {
                if (self.dummy_img_2d != vk.NULL_HANDLE) {
                    const r2 = [_]vk.ImageSubresourceRange{.{ .aspectMask = vk.ImageAspectFlags.COLOR, .baseMipLevel = 0, .levelCount = 1, .baseArrayLayer = 0, .layerCount = 6 }};
                    cmd_clr(self.frame_cmd, self.dummy_img_2d, .general, &zclr, 1, &r2);
                }
                if (self.dummy_img_3d != vk.NULL_HANDLE) {
                    const r3 = [_]vk.ImageSubresourceRange{.{ .aspectMask = vk.ImageAspectFlags.COLOR, .baseMipLevel = 0, .levelCount = 1, .baseArrayLayer = 0, .layerCount = 1 }};
                    cmd_clr(self.frame_cmd, self.dummy_img_3d, .general, &zclr, 1, &r3);
                }
            }
            if (self.dummy_img_2d != vk.NULL_HANDLE) {
                _ = try self.frame_tracker.transitionImage(self.dummy_img_2d, vk.ImageAspectFlags.COLOR, .{
                    .layout = .general,
                    .stage = vk.PipelineStageFlags2.ALL_COMMANDS,
                    .access = vk.AccessFlags2.SHADER_SAMPLED_READ | vk.AccessFlags2.SHADER_STORAGE_READ | vk.AccessFlags2.SHADER_STORAGE_WRITE,
                    .is_write = false,
                });
            }
            if (self.dummy_img_3d != vk.NULL_HANDLE) {
                _ = try self.frame_tracker.transitionImage(self.dummy_img_3d, vk.ImageAspectFlags.COLOR, .{
                    .layout = .general,
                    .stage = vk.PipelineStageFlags2.ALL_COMMANDS,
                    .access = vk.AccessFlags2.SHADER_SAMPLED_READ | vk.AccessFlags2.SHADER_STORAGE_READ | vk.AccessFlags2.SHADER_STORAGE_WRITE,
                    .is_write = false,
                });
            }
            if (self.dummy_depth_img != vk.NULL_HANDLE and self.dummy_depth_view_2d_array != vk.NULL_HANDLE) {
                _ = try self.frame_tracker.transitionImage(self.dummy_depth_img, vk.ImageAspectFlags.DEPTH, .{
                    .layout = .depth_stencil_attachment_optimal,
                    .stage = vk.PipelineStageFlags2.EARLY_FRAGMENT_TESTS | vk.PipelineStageFlags2.LATE_FRAGMENT_TESTS,
                    .access = vk.AccessFlags2.DEPTH_STENCIL_ATTACHMENT_WRITE,
                    .is_write = true,
                });
                self.frame_tracker.flush(self.frame_cmd, cmd_barrier2);
                if (self.loader.vkCmdBeginRendering) |cmd_br| {
                    if (self.loader.vkCmdEndRendering) |cmd_er| {
                        var depth_att = vk.RenderingAttachmentInfo{
                            .imageView = self.dummy_depth_view_2d_array,
                            .imageLayout = .depth_stencil_attachment_optimal,
                            .loadOp = .clear,
                            .storeOp = .store,
                            .clearValue = .{ .depthStencil = .{ .depth = 1.0, .stencil = 0 } },
                        };
                        const ri = vk.RenderingInfo{
                            .renderArea = .{ .offset = .{ .x = 0, .y = 0 }, .extent = .{ .width = 1, .height = 1 } },
                            .layerCount = 6,
                            .colorAttachmentCount = 0,
                            .pDepthAttachment = &depth_att,
                        };
                        cmd_br(self.frame_cmd, &ri);
                        cmd_er(self.frame_cmd);
                    }
                }
                _ = try self.frame_tracker.transitionImage(self.dummy_depth_img, vk.ImageAspectFlags.DEPTH, .{
                    .layout = .general,
                    .stage = vk.PipelineStageFlags2.ALL_COMMANDS,
                    .access = vk.AccessFlags2.SHADER_SAMPLED_READ,
                    .is_write = false,
                });
            }
        }
        self.dummy_ready = true;
    }

    const StageDescOut = struct {
        dsl_bindings: *[MAX_DESCS]vk.DescriptorSetLayoutBinding,
        dsl_count: *u32,
        writes: *[MAX_DESCS]vk.WriteDescriptorSet,
        write_count: *u32,
        buf_infos: *[MAX_DESCS]vk.DescriptorBufferInfo,
        buf_count: *u32,
        img_infos: *[MAX_DESCS]vk.DescriptorImageInfo,
        img_count: *u32,
        texel_views: *[MAX_DESCS]vk.BufferView,
        texel_count: *u32,
        desc_hash: *u64,
    };

    fn bindReflectedStage(
        self: *GpuDevice,
        shader: *const res.Shader,
        stage_flag: u32,
        stage2: u64,
        cbs: *const [MAX_BOUND_CBS]?*res.Buffer,
        cb_offsets: *const [MAX_BOUND_CBS]u32,
        cb_ranges: *const [MAX_BOUND_CBS]u32,
        srvs: *const [MAX_BOUND_SRVS]?*res.View,
        samplers: *const [MAX_BOUND_SAMPLERS]?*res.StateObject,
        uavs_opt: ?*const [MAX_BOUND_UAVS]?*res.View,
        rtv_count: u32,
        rtv_texs: ?*const [MAX_BOUND_RTVS]?*res.Texture2D,
        dsv_tex: ?*res.Texture2D,
        rtv_is_srv: ?*[MAX_BOUND_RTVS]bool,
        dsv_is_srv: ?*bool,
        out: StageDescOut,
    ) !void {
        const Header = extern struct { lpVtbl: usize, tag: res.ResourceTag };
        const refls = shader.bindings();
        if (refls.len == 0) return;

        // Pre-scan bound UAV resource pointers so simultaneous SRV+UAV in compute/pixel stays in GENERAL layout.
        var uav_res_ptrs: [MAX_BOUND_UAVS]?*anyopaque = @splat(null);
        if (uavs_opt) |uavs| {
            for (0..MAX_BOUND_UAVS) |ui| {
                if (uavs[ui]) |uv| uav_res_ptrs[ui] = uv.resource;
            }
        }

        for (refls) |r| {
            if (out.dsl_count.* >= MAX_DESCS or out.write_count.* >= MAX_DESCS) break;
            const kind: ir.DescriptorKind = @enumFromInt(r.kind);
            const slot: usize = r.d3d_slot;
            const b: u32 = r.binding;

            switch (kind) {
                .uniform_buffer => {
                    if (out.buf_count.* >= MAX_DESCS) break;
                    const bi = out.buf_count.*;
                    out.buf_count.* += 1;
                    if (slot < MAX_BOUND_CBS and cbs[slot] != null) {
                        const cb = cbs[slot].?;
                        const resolved = try self.resolveBufferForDraw(cb);
                        if (try self.frame_tracker.accessBuffer(resolved.buffer, .{
                            .stage = stage2,
                            .access = vk.AccessFlags2.UNIFORM_READ,
                            .is_write = false,
                        })) {
                            self.endActiveRendering();
                        }
                        const off: u64 = @min(@as(u64, cb_offsets[slot]), if (resolved.capacity > 16) resolved.capacity - 16 else 0);
                        const rem: u64 = resolved.capacity - off;
                        const rng: u64 = if (cb_ranges[slot] > 0) @min(@as(u64, cb_ranges[slot]), rem) else rem;
                        out.buf_infos[bi] = .{ .buffer = resolved.buffer, .offset = resolved.base_offset + off, .range = @max(rng, 16) };
                    } else {
                        out.buf_infos[bi] = .{ .buffer = self.dummy_buf, .offset = 0, .range = 256 };
                    }
                    out.dsl_bindings[out.dsl_count.*] = .{ .binding = b, .descriptorType = .uniform_buffer, .descriptorCount = 1, .stageFlags = stage_flag };
                    out.dsl_count.* += 1;
                    out.writes[out.write_count.*] = .{ .dstBinding = b, .descriptorCount = 1, .descriptorType = .uniform_buffer, .pBufferInfo = @ptrCast(&out.buf_infos[bi]) };
                    out.write_count.* += 1;
                    out.desc_hash.* = mixHash(out.desc_hash.*, (@as(u64, b) << 16) | (@as(u64, stage_flag) << 8) | 1);
                },
                .sampled_image_2d, .sampled_image_2d_array, .sampled_image_cube, .sampled_image_cube_array => {
                    if (out.img_count.* >= MAX_DESCS) break;
                    const ii = out.img_count.*;
                    out.img_count.* += 1;
                    const is_dref = (r.ret_type & shader_compiler.RET_TYPE_DEPTH_COMPARE) != 0;
                    const want_vt: u32 = switch (kind) {
                        .sampled_image_2d => 1,
                        .sampled_image_2d_array => 5,
                        .sampled_image_cube => 3,
                        .sampled_image_cube_array => if (self.features.image_cube_array) 6 else 3,
                        else => 1,
                    };
                    const color_fallback: vk.ImageView = switch (kind) {
                        .sampled_image_2d => self.dummy_view_2d,
                        .sampled_image_2d_array => self.dummy_view_2d_array,
                        .sampled_image_cube => self.dummy_view_cube,
                        .sampled_image_cube_array => self.dummy_view_cube_array,
                        else => self.dummy_view_2d,
                    };
                    const depth_fallback: vk.ImageView = switch (kind) {
                        .sampled_image_2d => self.dummy_depth_view_2d,
                        .sampled_image_2d_array => self.dummy_depth_view_2d_array,
                        .sampled_image_cube => self.dummy_depth_view_cube,
                        .sampled_image_cube_array => self.dummy_depth_view_cube_array,
                        else => self.dummy_depth_view_2d,
                    };
                    const fallback_view: vk.ImageView = if (is_dref and depth_fallback != vk.NULL_HANDLE) depth_fallback else color_fallback;
                    var bound_view: vk.ImageView = fallback_view;
                    var bound_layout: vk.ImageLayout = .general;

                    if (slot < MAX_BOUND_SRVS and srvs[slot] != null) {
                        const srv = srvs[slot].?;
                        if (srv.resource) |r_unk| {
                            const hdr: *const Header = @ptrCast(@alignCast(r_unk));
                            if (hdr.tag == .texture2d) {
                                const tex: *res.Texture2D = @ptrCast(@alignCast(r_unk));
                                var shared_rtv = false;
                                var shared_dsv = false;
                                var shared_uav = false;
                                if (rtv_texs) |rts| {
                                    for (0..rtv_count) |ri| {
                                        if (rts[ri] == tex) {
                                            if (rtv_is_srv) |flags| flags[ri] = true;
                                            shared_rtv = true;
                                        }
                                    }
                                }
                                if (dsv_tex != null and dsv_tex.? == tex) {
                                    if (dsv_is_srv) |df| df.* = true;
                                    shared_dsv = true;
                                }
                                for (uav_res_ptrs) |up| {
                                    if (up != null and up.? == @as(*anyopaque, @ptrCast(r_unk))) {
                                        shared_uav = true;
                                        break;
                                    }
                                }
                                const shared = shared_rtv or shared_dsv or shared_uav;
                                const desired_layout: vk.ImageLayout = if (shared) .general else .shader_read_only_optimal;
                                const promote_r16_depth = is_dref and tex.vk_image == vk.NULL_HANDLE and
                                    (tex.desc.Format == .R16_UNORM or tex.desc.Format == .R16_TYPELESS) and
                                    (tex.desc.BindFlags & (0x20 | 0x80)) == 0;
                                const is_d = promote_r16_depth or (tex.desc.BindFlags & 0x40) != 0 or isStencilFormat(tex.desc.Format) or tex.desc.Format == .D32_FLOAT or tex.desc.Format == .D16_UNORM;
                                const needs_prep = (tex.vk_image == vk.NULL_HANDLE) or
                                    (if (is_d) (tex.pending_clear or tex.pending_stencil_clear) else (tex.pending_clear or tex.gpu_dirty)) or
                                    (tex.vk_layout != desired_layout) or
                                    (!shared and self.isImageActiveAttachment(tex.vk_image));
                                if (needs_prep) self.endActiveRendering();
                                try self.ensurePersistentImage(tex, is_d, false);
                                if (is_d) {
                                    if (tex.pending_clear or tex.pending_stencil_clear) {
                                        try self.clearDepthTextureIfPending(tex);
                                    }
                                } else {
                                    if (tex.pending_clear) {
                                        try self.clearTextureIfPending(tex);
                                    } else if (tex.gpu_dirty) {
                                        try self.uploadTextureData(tex);
                                    }
                                }
                                const aspect: u32 = if (tex.has_stencil)
                                    (vk.ImageAspectFlags.DEPTH | vk.ImageAspectFlags.STENCIL)
                                else if (is_d)
                                    vk.ImageAspectFlags.DEPTH
                                else
                                    vk.ImageAspectFlags.COLOR;
                                var dst_stage = stage2;
                                var dst_access = vk.AccessFlags2.SHADER_SAMPLED_READ;
                                if (shared_dsv) {
                                    dst_stage |= vk.PipelineStageFlags2.EARLY_FRAGMENT_TESTS | vk.PipelineStageFlags2.LATE_FRAGMENT_TESTS;
                                    dst_access |= vk.AccessFlags2.DEPTH_STENCIL_ATTACHMENT_READ;
                                }
                                if (shared_rtv) {
                                    dst_stage |= vk.PipelineStageFlags2.COLOR_ATTACHMENT_OUTPUT;
                                    dst_access |= vk.AccessFlags2.COLOR_ATTACHMENT_READ | vk.AccessFlags2.COLOR_ATTACHMENT_WRITE;
                                }
                                if (try self.frame_tracker.transitionImage(tex.vk_image, aspect, .{
                                    .layout = desired_layout,
                                    .stage = dst_stage,
                                    .access = dst_access,
                                    .is_write = false,
                                })) {
                                    self.endActiveRendering();
                                }
                                tex.vk_layout = desired_layout;
                                const iv = self.ensureViewImageView(srv, tex, false);
                                const dref_ok = !is_dref or
                                    iv.fmt == .d16_unorm or iv.fmt == .d32_sfloat or
                                    iv.fmt == .d24_unorm_s8_uint or iv.fmt == .d32_sfloat_s8_uint;
                                if (dref_ok) {
                                    if (iv.view != vk.NULL_HANDLE and iv.view_type == want_vt) {
                                        bound_view = iv.view;
                                        bound_layout = desired_layout;
                                    } else if (self.ensureCompatibleSrvView(srv, tex, want_vt)) |compat_view| {
                                        bound_view = compat_view;
                                        bound_layout = desired_layout;
                                    } else if (trace.profileEnabled()) {
                                        self.prof_dummy_srvs += 1;
                                        if (self.prof_dummy_logged < 24) {
                                            self.prof_dummy_logged += 1;
                                            trace.logAlways("bitters-dummy-srv: slot={d} want_vt={d} srv_dim={d} srv_fmt={d} tex_fmt={d} {d}x{d}x{d} iv_vt={d} iv_fmt={d} dref={d}\n", .{
                                                slot, want_vt, srv.srv_desc.ViewDimension, @intFromEnum(srv.srv_desc.Format), @intFromEnum(tex.desc.Format),
                                                tex.desc.Width, tex.desc.Height, tex.desc.ArraySize, iv.view_type, @intFromEnum(iv.fmt), @as(u32, if (is_dref) 1 else 0),
                                            });
                                        }
                                    }
                                } else if (trace.profileEnabled()) {
                                    self.prof_dummy_srvs += 1;
                                    if (self.prof_dummy_logged < 24) {
                                        self.prof_dummy_logged += 1;
                                        trace.logAlways("bitters-dummy-srv-dref: slot={d} want_vt={d} srv_fmt={d} tex_fmt={d} {d}x{d} iv_fmt={d}\n", .{
                                            slot, want_vt, @intFromEnum(srv.srv_desc.Format), @intFromEnum(tex.desc.Format),
                                            tex.desc.Width, tex.desc.Height, @intFromEnum(iv.fmt),
                                        });
                                    }
                                }
                            }
                        }
                    }

                    out.img_infos[ii] = .{ .imageView = bound_view, .imageLayout = bound_layout };
                    out.dsl_bindings[out.dsl_count.*] = .{ .binding = b, .descriptorType = .sampled_image, .descriptorCount = 1, .stageFlags = stage_flag };
                    out.dsl_count.* += 1;
                    out.writes[out.write_count.*] = .{ .dstBinding = b, .descriptorCount = 1, .descriptorType = .sampled_image, .pImageInfo = @ptrCast(&out.img_infos[ii]) };
                    out.write_count.* += 1;
                    out.desc_hash.* = mixHash(out.desc_hash.*, (@as(u64, b) << 16) | (@as(u64, stage_flag) << 8) | 2);
                },
                .sampled_image_3d => {
                    if (out.img_count.* >= MAX_DESCS) break;
                    const ii = out.img_count.*;
                    out.img_count.* += 1;
                    var bound_view: vk.ImageView = self.dummy_view_3d;
                    var bound_layout: vk.ImageLayout = .general;
                    if (slot < MAX_BOUND_SRVS and srvs[slot] != null) {
                        const srv = srvs[slot].?;
                        if (srv.resource) |r_unk| {
                            const hdr: *const Header = @ptrCast(@alignCast(r_unk));
                            if (hdr.tag == .texture3d) {
                                const t3: *res.Texture3D = @ptrCast(@alignCast(r_unk));
                                var shared = false;
                                for (uav_res_ptrs) |up| {
                                    if (up != null and up.? == @as(*anyopaque, @ptrCast(r_unk))) {
                                        shared = true;
                                        break;
                                    }
                                }
                                const desired_layout: vk.ImageLayout = if (shared) .general else .shader_read_only_optimal;
                                if (t3.vk_image == vk.NULL_HANDLE or t3.gpu_dirty or t3.vk_layout != desired_layout or (!shared and self.isImageActiveAttachment(t3.vk_image))) {
                                    self.endActiveRendering();
                                }
                                try self.ensurePersistentTexture3D(t3);
                                if (t3.gpu_dirty) try self.uploadTexture3DData(t3);
                                if (try self.frame_tracker.transitionImage(t3.vk_image, vk.ImageAspectFlags.COLOR, .{
                                    .layout = desired_layout,
                                    .stage = stage2,
                                    .access = vk.AccessFlags2.SHADER_SAMPLED_READ,
                                    .is_write = false,
                                })) {
                                    self.endActiveRendering();
                                }
                                t3.vk_layout = desired_layout;
                                const t3_iv = self.ensureViewImageView3D(srv, t3);
                                if (t3_iv.view != vk.NULL_HANDLE) {
                                    bound_view = t3_iv.view;
                                    bound_layout = desired_layout;
                                }
                            }
                        }
                    }
                    out.img_infos[ii] = .{ .imageView = bound_view, .imageLayout = bound_layout };
                    out.dsl_bindings[out.dsl_count.*] = .{ .binding = b, .descriptorType = .sampled_image, .descriptorCount = 1, .stageFlags = stage_flag };
                    out.dsl_count.* += 1;
                    out.writes[out.write_count.*] = .{ .dstBinding = b, .descriptorCount = 1, .descriptorType = .sampled_image, .pImageInfo = @ptrCast(&out.img_infos[ii]) };
                    out.write_count.* += 1;
                    out.desc_hash.* = mixHash(out.desc_hash.*, (@as(u64, b) << 16) | (@as(u64, stage_flag) << 8) | 3);
                },
                .uniform_texel_buffer => {
                    if (out.texel_count.* >= MAX_DESCS) break;
                    const ti = out.texel_count.*;
                    out.texel_count.* += 1;
                    const ret_ty: ir.ResourceReturnType = @enumFromInt(r.ret_type & shader_compiler.RET_TYPE_MASK);
                    var bound_bv: vk.BufferView = switch (ret_ty) {
                        .uint => self.dummy_buf_view_u32,
                        .sint => self.dummy_buf_view_i32,
                        .float => self.dummy_buf_view_f32,
                    };
                    if (slot < MAX_BOUND_SRVS and srvs[slot] != null) {
                        const srv = srvs[slot].?;
                        if (srv.resource) |r_unk| {
                            const hdr: *const Header = @ptrCast(@alignCast(r_unk));
                            if (hdr.tag == .buffer) {
                                const buf: *res.Buffer = @ptrCast(@alignCast(r_unk));
                                const resolved = try self.resolveBufferForDraw(buf);
                                if (try self.frame_tracker.accessBuffer(resolved.buffer, .{
                                    .stage = stage2,
                                    .access = vk.AccessFlags2.SHADER_SAMPLED_READ,
                                    .is_write = false,
                                })) {
                                    self.endActiveRendering();
                                }
                                const srv_fmt = srv.srv_desc.Format;
                                var vk_fmt = dxgi.toVkFormat(srv_fmt);
                                if (vk_fmt == .undefined or srv_fmt == .UNKNOWN or srv_fmt == .R32_TYPELESS) {
                                    vk_fmt = switch (ret_ty) {
                                        .uint => .r32_uint,
                                        .sint => .r32_sint,
                                        .float => .r32g32b32a32_sfloat,
                                    };
                                }
                                const elem_b: u64 = if (srv_fmt != .UNKNOWN)
                                    @max(d3d.formatBytesPerPixel(srv_fmt), 1)
                                else
                                    16;
                                const raw_off: u64 = @as(u64, srv.srv_desc.u0) * elem_b;
                                const align_req: u64 = @max(self.phys_props.limits.minTexelBufferOffsetAlignment, 1);
                                const safe_off: u64 = if (raw_off < resolved.capacity and ((resolved.base_offset + raw_off) % align_req) == 0)
                                    raw_off
                                else
                                    0;
                                const view_off: u64 = resolved.base_offset + safe_off;
                                const rem: u64 = resolved.capacity - safe_off;
                                const req_rng: u64 = if (srv.srv_desc.u1 > 0)
                                    @min(@as(u64, srv.srv_desc.u1) * elem_b, rem)
                                else
                                    rem;
                                const view_range: u64 = @max(std.mem.alignBackward(u64, req_rng, elem_b), elem_b);
                                if (view_off + view_range <= resolved.base_offset + resolved.capacity) {
                                    if (srv.vk_buf_view != vk.NULL_HANDLE and
                                        srv.vk_buf_view_buf == resolved.buffer and
                                        srv.vk_buf_view_off == view_off and
                                        srv.vk_buf_view_range == view_range and
                                        srv.vk_buf_view_fmt == vk_fmt)
                                    {
                                        bound_bv = srv.vk_buf_view;
                                    } else if (self.loader.vkCreateBufferView) |cbv| {
                                        const bvci = vk.BufferViewCreateInfo{
                                            .buffer = resolved.buffer,
                                            .format = vk_fmt,
                                            .offset = view_off,
                                            .range = view_range,
                                        };
                                        var new_bv: vk.BufferView = vk.NULL_HANDLE;
                                        if (cbv(self.dev, &bvci, null, &new_bv) == .success and new_bv != vk.NULL_HANDLE) {
                                            if (srv.vk_buf_view != vk.NULL_HANDLE) {
                                                self.slots[self.cur_slot].deferred_buf_views.append(std.heap.page_allocator, srv.vk_buf_view) catch {};
                                            }
                                            srv.vk_buf_view = new_bv;
                                            srv.vk_buf_view_buf = resolved.buffer;
                                            srv.vk_buf_view_off = view_off;
                                            srv.vk_buf_view_range = view_range;
                                            srv.vk_buf_view_fmt = vk_fmt;
                                            bound_bv = new_bv;
                                        }
                                    }
                                }
                            }
                        }
                    }
                    out.texel_views[ti] = bound_bv;
                    out.dsl_bindings[out.dsl_count.*] = .{ .binding = b, .descriptorType = .uniform_texel_buffer, .descriptorCount = 1, .stageFlags = stage_flag };
                    out.dsl_count.* += 1;
                    out.writes[out.write_count.*] = .{ .dstBinding = b, .descriptorCount = 1, .descriptorType = .uniform_texel_buffer, .pTexelBufferView = @ptrCast(&out.texel_views[ti]) };
                    out.write_count.* += 1;
                    out.desc_hash.* = mixHash(out.desc_hash.*, (@as(u64, b) << 16) | (@as(u64, stage_flag) << 8) | 8);
                },
                .storage_texel_buffer => {
                    if (out.texel_count.* >= MAX_DESCS) break;
                    const ti = out.texel_count.*;
                    out.texel_count.* += 1;
                    const ret_ty: ir.ResourceReturnType = @enumFromInt(r.ret_type & shader_compiler.RET_TYPE_MASK);
                    var bound_bv: vk.BufferView = switch (ret_ty) {
                        .uint => self.dummy_buf_view_u32,
                        .sint => self.dummy_buf_view_i32,
                        .float => self.dummy_buf_view_f32,
                    };
                    if (uavs_opt) |uavs| {
                        if (slot < MAX_BOUND_UAVS and uavs[slot] != null) {
                            const uav = uavs[slot].?;
                            if (uav.resource) |r_unk| {
                                const hdr: *const Header = @ptrCast(@alignCast(r_unk));
                                if (hdr.tag == .buffer) {
                                    const buf: *res.Buffer = @ptrCast(@alignCast(r_unk));
                                    const resolved = try self.resolveBufferForDraw(buf);
                                    if (try self.frame_tracker.accessBuffer(resolved.buffer, .{
                                        .stage = stage2,
                                        .access = vk.AccessFlags2.SHADER_STORAGE_READ | vk.AccessFlags2.SHADER_STORAGE_WRITE,
                                        .is_write = true,
                                    })) {
                                        self.endActiveRendering();
                                    }
                                    const uav_fmt = uav.uav_desc.Format;
                                    var vk_fmt = dxgi.toVkFormat(uav_fmt);
                                    if (vk_fmt == .undefined or uav_fmt == .UNKNOWN or uav_fmt == .R32_TYPELESS) {
                                        vk_fmt = switch (ret_ty) {
                                            .uint => .r32_uint,
                                            .sint => .r32_sint,
                                            .float => .r32g32b32a32_sfloat,
                                        };
                                    }
                                    const elem_b: u64 = if (uav_fmt != .UNKNOWN)
                                        @max(d3d.formatBytesPerPixel(uav_fmt), 1)
                                    else
                                        16;
                                    const raw_off: u64 = @as(u64, uav.uav_desc.u0) * elem_b;
                                    const align_req: u64 = @max(self.phys_props.limits.minTexelBufferOffsetAlignment, 1);
                                    const safe_off: u64 = if (raw_off < resolved.capacity and ((resolved.base_offset + raw_off) % align_req) == 0)
                                        raw_off
                                    else
                                        0;
                                    const view_off: u64 = resolved.base_offset + safe_off;
                                    const rem: u64 = resolved.capacity - safe_off;
                                    const req_rng: u64 = if (uav.uav_desc.u1 > 0)
                                        @min(@as(u64, uav.uav_desc.u1) * elem_b, rem)
                                    else
                                        rem;
                                    const view_range: u64 = @max(std.mem.alignBackward(u64, req_rng, elem_b), elem_b);
                                    if (view_off + view_range <= resolved.base_offset + resolved.capacity) {
                                        if (uav.vk_buf_view != vk.NULL_HANDLE and
                                            uav.vk_buf_view_buf == resolved.buffer and
                                            uav.vk_buf_view_off == view_off and
                                            uav.vk_buf_view_range == view_range and
                                            uav.vk_buf_view_fmt == vk_fmt)
                                        {
                                            bound_bv = uav.vk_buf_view;
                                        } else if (self.loader.vkCreateBufferView) |cbv| {
                                            const bvci = vk.BufferViewCreateInfo{
                                                .buffer = resolved.buffer,
                                                .format = vk_fmt,
                                                .offset = view_off,
                                                .range = view_range,
                                            };
                                            var new_bv: vk.BufferView = vk.NULL_HANDLE;
                                            if (cbv(self.dev, &bvci, null, &new_bv) == .success and new_bv != vk.NULL_HANDLE) {
                                                if (uav.vk_buf_view != vk.NULL_HANDLE) {
                                                    self.slots[self.cur_slot].deferred_buf_views.append(std.heap.page_allocator, uav.vk_buf_view) catch {};
                                                }
                                                uav.vk_buf_view = new_bv;
                                                uav.vk_buf_view_buf = resolved.buffer;
                                                uav.vk_buf_view_off = view_off;
                                                uav.vk_buf_view_range = view_range;
                                                uav.vk_buf_view_fmt = vk_fmt;
                                                bound_bv = new_bv;
                                            }
                                        }
                                    }
                                    buf.gpu_dirty = false;
                                }
                            }
                        }
                    }
                    out.texel_views[ti] = bound_bv;
                    out.dsl_bindings[out.dsl_count.*] = .{ .binding = b, .descriptorType = .storage_texel_buffer, .descriptorCount = 1, .stageFlags = stage_flag };
                    out.dsl_count.* += 1;
                    out.writes[out.write_count.*] = .{ .dstBinding = b, .descriptorCount = 1, .descriptorType = .storage_texel_buffer, .pTexelBufferView = @ptrCast(&out.texel_views[ti]) };
                    out.write_count.* += 1;
                    out.desc_hash.* = mixHash(out.desc_hash.*, (@as(u64, b) << 16) | (@as(u64, stage_flag) << 8) | 9);
                },
                .storage_buffer_ro => {
                    if (out.buf_count.* >= MAX_DESCS) break;
                    const bi = out.buf_count.*;
                    out.buf_count.* += 1;
                    out.buf_infos[bi] = .{ .buffer = self.dummy_buf, .offset = 0, .range = 256 };
                    if (slot < MAX_BOUND_SRVS and srvs[slot] != null) {
                        const srv = srvs[slot].?;
                        if (srv.resource) |r_unk| {
                            const hdr: *const Header = @ptrCast(@alignCast(r_unk));
                            if (hdr.tag == .buffer) {
                                const buf: *res.Buffer = @ptrCast(@alignCast(r_unk));
                                const resolved = try self.resolveBufferForDraw(buf);
                                if (try self.frame_tracker.accessBuffer(resolved.buffer, .{
                                    .stage = stage2,
                                    .access = vk.AccessFlags2.SHADER_STORAGE_READ,
                                    .is_write = false,
                                })) {
                                    self.endActiveRendering();
                                }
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
                                out.buf_infos[bi] = .{ .buffer = resolved.buffer, .offset = resolved.base_offset + off, .range = @max(@min(req_rng, rem), 4) };
                            }
                        }
                    }
                    out.dsl_bindings[out.dsl_count.*] = .{ .binding = b, .descriptorType = .storage_buffer, .descriptorCount = 1, .stageFlags = stage_flag };
                    out.dsl_count.* += 1;
                    out.writes[out.write_count.*] = .{ .dstBinding = b, .descriptorCount = 1, .descriptorType = .storage_buffer, .pBufferInfo = @ptrCast(&out.buf_infos[bi]) };
                    out.write_count.* += 1;
                    out.desc_hash.* = mixHash(out.desc_hash.*, (@as(u64, b) << 16) | (@as(u64, stage_flag) << 8) | 4);
                },
                .sampler => {
                    if (out.img_count.* >= MAX_DESCS) break;
                    const ii = out.img_count.*;
                    out.img_count.* += 1;
                    const samp_obj: ?*res.StateObject = if (slot < MAX_BOUND_SAMPLERS) samplers[slot] else null;
                    const vk_s = self.ensureSampler(samp_obj);
                    out.img_infos[ii] = .{ .sampler = vk_s };
                    out.dsl_bindings[out.dsl_count.*] = .{ .binding = b, .descriptorType = .sampler, .descriptorCount = 1, .stageFlags = stage_flag };
                    out.dsl_count.* += 1;
                    out.writes[out.write_count.*] = .{ .dstBinding = b, .descriptorCount = 1, .descriptorType = .sampler, .pImageInfo = @ptrCast(&out.img_infos[ii]) };
                    out.write_count.* += 1;
                    out.desc_hash.* = mixHash(out.desc_hash.*, (@as(u64, b) << 16) | (@as(u64, stage_flag) << 8) | 5);
                },
                .storage_buffer_rw => {
                    if (out.buf_count.* >= MAX_DESCS) break;
                    const bi = out.buf_count.*;
                    out.buf_count.* += 1;
                    out.buf_infos[bi] = .{ .buffer = self.dummy_buf, .offset = 0, .range = 256 };
                    if (uavs_opt) |uavs| {
                        if (slot < MAX_BOUND_UAVS and uavs[slot] != null) {
                            const uav = uavs[slot].?;
                            if (uav.resource) |r_unk| {
                                const hdr: *const Header = @ptrCast(@alignCast(r_unk));
                                if (hdr.tag == .buffer) {
                                    const buf: *res.Buffer = @ptrCast(@alignCast(r_unk));
                                    const resolved = try self.resolveBufferForDraw(buf);
                                    if (try self.frame_tracker.accessBuffer(resolved.buffer, .{
                                        .stage = stage2,
                                        .access = vk.AccessFlags2.SHADER_STORAGE_READ | vk.AccessFlags2.SHADER_STORAGE_WRITE,
                                        .is_write = true,
                                    })) {
                                        self.endActiveRendering();
                                    }
                                    const elem_stride: u64 = if (buf.desc.StructureByteStride > 0)
                                        buf.desc.StructureByteStride
                                    else if (uav.uav_desc.Format != .UNKNOWN and uav.uav_desc.Format != .R32_TYPELESS)
                                        @max(d3d.formatBytesPerPixel(uav.uav_desc.Format), 4)
                                    else
                                        4;
                                    const raw_off: u64 = @as(u64, uav.uav_desc.u0) * elem_stride;
                                    const off: u64 = if (raw_off < resolved.capacity) raw_off else 0;
                                    const rem: u64 = resolved.capacity - off;
                                    const req_rng: u64 = if (uav.uav_desc.u1 > 0) @as(u64, uav.uav_desc.u1) * elem_stride else rem;
                                    out.buf_infos[bi] = .{ .buffer = resolved.buffer, .offset = resolved.base_offset + off, .range = @max(@min(req_rng, rem), 4) };
                                }
                            }
                        }
                    }
                    out.dsl_bindings[out.dsl_count.*] = .{ .binding = b, .descriptorType = .storage_buffer, .descriptorCount = 1, .stageFlags = stage_flag };
                    out.dsl_count.* += 1;
                    out.writes[out.write_count.*] = .{ .dstBinding = b, .descriptorCount = 1, .descriptorType = .storage_buffer, .pBufferInfo = @ptrCast(&out.buf_infos[bi]) };
                    out.write_count.* += 1;
                    out.desc_hash.* = mixHash(out.desc_hash.*, (@as(u64, b) << 16) | (@as(u64, stage_flag) << 8) | 6);
                },
                .uav_counter => {
                    if (out.buf_count.* >= MAX_DESCS) break;
                    const bi = out.buf_count.*;
                    out.buf_count.* += 1;
                    out.buf_infos[bi] = .{ .buffer = self.dummy_buf, .offset = 0, .range = 16 };
                    if (uavs_opt) |uavs| {
                        if (slot < MAX_BOUND_UAVS and uavs[slot] != null) {
                            const uav = uavs[slot].?;
                            if (uav.ensureCounterBuffer()) |cbuf| {
                                const resolved = try self.resolveBufferForDraw(cbuf);
                                if (try self.frame_tracker.accessBuffer(resolved.buffer, .{
                                    .stage = stage2,
                                    .access = vk.AccessFlags2.SHADER_STORAGE_READ | vk.AccessFlags2.SHADER_STORAGE_WRITE,
                                    .is_write = true,
                                })) {
                                    self.endActiveRendering();
                                }
                                out.buf_infos[bi] = .{
                                    .buffer = resolved.buffer,
                                    .offset = resolved.base_offset,
                                    .range = @max(@min(resolved.capacity, 16), 4),
                                };
                            }
                        }
                    }
                    out.dsl_bindings[out.dsl_count.*] = .{ .binding = b, .descriptorType = .storage_buffer, .descriptorCount = 1, .stageFlags = stage_flag };
                    out.dsl_count.* += 1;
                    out.writes[out.write_count.*] = .{ .dstBinding = b, .descriptorCount = 1, .descriptorType = .storage_buffer, .pBufferInfo = @ptrCast(&out.buf_infos[bi]) };
                    out.write_count.* += 1;
                    out.desc_hash.* = mixHash(out.desc_hash.*, (@as(u64, b) << 16) | (@as(u64, stage_flag) << 8) | 12);
                },
                .storage_image_2d, .storage_image_2d_array => {
                    if (out.img_count.* >= MAX_DESCS) break;
                    const ii = out.img_count.*;
                    out.img_count.* += 1;
                    const want_vt: u32 = if (kind == .storage_image_2d_array) 5 else 1;
                    var bound_view: vk.ImageView = if (kind == .storage_image_2d_array) self.dummy_view_2d_array else self.dummy_view_2d;
                    if (uavs_opt) |uavs| {
                        if (slot < MAX_BOUND_UAVS and uavs[slot] != null) {
                            const uav = uavs[slot].?;
                            if (uav.resource) |r_unk| {
                                const hdr: *const Header = @ptrCast(@alignCast(r_unk));
                                if (hdr.tag == .texture2d) {
                                    const tex: *res.Texture2D = @ptrCast(@alignCast(r_unk));
                                    if (tex.vk_image == vk.NULL_HANDLE or tex.pending_clear or tex.gpu_dirty or tex.vk_layout != .general or self.isImageActiveAttachment(tex.vk_image)) {
                                        self.endActiveRendering();
                                    }
                                    try self.ensurePersistentImage(tex, false, false);
                                    if (tex.pending_clear) {
                                        try self.clearTextureIfPending(tex);
                                    } else if (tex.gpu_dirty and tex.has_contents) {
                                        try self.uploadTextureData(tex);
                                    }
                                    _ = try self.frame_tracker.transitionImage(tex.vk_image, vk.ImageAspectFlags.COLOR, .{
                                        .layout = .general,
                                        .stage = stage2,
                                        .access = vk.AccessFlags2.SHADER_STORAGE_READ | vk.AccessFlags2.SHADER_STORAGE_WRITE,
                                        .is_write = true,
                                    });
                                    tex.vk_layout = .general;
                                    tex.cpu_stale = true;
                                    tex.has_contents = true;
                                    tex.gpu_dirty = false;
                                    const uav_iv = self.ensureViewImageView(uav, tex, false);
                                    if (uav_iv.view != vk.NULL_HANDLE and uav_iv.view_type == want_vt) {
                                        bound_view = uav_iv.view;
                                    } else if (self.ensureCompatibleSrvView(uav, tex, want_vt)) |compat_view| {
                                        bound_view = compat_view;
                                    }
                                }
                            }
                        }
                    }
                    out.img_infos[ii] = .{ .imageView = bound_view, .imageLayout = .general };
                    out.dsl_bindings[out.dsl_count.*] = .{ .binding = b, .descriptorType = .storage_image, .descriptorCount = 1, .stageFlags = stage_flag };
                    out.dsl_count.* += 1;
                    out.writes[out.write_count.*] = .{ .dstBinding = b, .descriptorCount = 1, .descriptorType = .storage_image, .pImageInfo = @ptrCast(&out.img_infos[ii]) };
                    out.write_count.* += 1;
                    out.desc_hash.* = mixHash(out.desc_hash.*, (@as(u64, b) << 16) | (@as(u64, stage_flag) << 8) | @as(u64, if (kind == .storage_image_2d_array) 13 else 7));
                },
                .storage_image_3d => {
                    if (out.img_count.* >= MAX_DESCS) break;
                    const ii = out.img_count.*;
                    out.img_count.* += 1;
                    var bound_view: vk.ImageView = self.dummy_view_3d;
                    if (uavs_opt) |uavs| {
                        if (slot < MAX_BOUND_UAVS and uavs[slot] != null) {
                            const uav = uavs[slot].?;
                            if (uav.resource) |r_unk| {
                                const hdr: *const Header = @ptrCast(@alignCast(r_unk));
                                if (hdr.tag == .texture3d) {
                                    const t3: *res.Texture3D = @ptrCast(@alignCast(r_unk));
                                    if (t3.vk_image == vk.NULL_HANDLE or t3.gpu_dirty or t3.vk_layout != .general or self.isImageActiveAttachment(t3.vk_image)) {
                                        self.endActiveRendering();
                                    }
                                    try self.ensurePersistentTexture3D(t3);
                                    if (t3.gpu_dirty and t3.has_contents) try self.uploadTexture3DData(t3);
                                    _ = try self.frame_tracker.transitionImage(t3.vk_image, vk.ImageAspectFlags.COLOR, .{
                                        .layout = .general,
                                        .stage = stage2,
                                        .access = vk.AccessFlags2.SHADER_STORAGE_READ | vk.AccessFlags2.SHADER_STORAGE_WRITE,
                                        .is_write = true,
                                    });
                                    t3.vk_layout = .general;
                                    t3.cpu_stale = true;
                                    t3.has_contents = true;
                                    t3.gpu_dirty = false;
                                    const t3_uav_iv = self.ensureViewImageView3D(uav, t3);
                                    if (t3_uav_iv.view != vk.NULL_HANDLE) bound_view = t3_uav_iv.view;
                                }
                            }
                        }
                    }
                    out.img_infos[ii] = .{ .imageView = bound_view, .imageLayout = .general };
                    out.dsl_bindings[out.dsl_count.*] = .{ .binding = b, .descriptorType = .storage_image, .descriptorCount = 1, .stageFlags = stage_flag };
                    out.dsl_count.* += 1;
                    out.writes[out.write_count.*] = .{ .dstBinding = b, .descriptorCount = 1, .descriptorType = .storage_image, .pImageInfo = @ptrCast(&out.img_infos[ii]) };
                    out.write_count.* += 1;
                    out.desc_hash.* = mixHash(out.desc_hash.*, (@as(u64, b) << 16) | (@as(u64, stage_flag) << 8) | 8);
                },
            }
        }
    }

    fn ensureViewImageView3D(
        self: *GpuDevice,
        view_opt: ?*res.View,
        tex: *res.Texture3D,
    ) struct { view: vk.ImageView, fmt: vk.Format, base_mip: u32, layer_count: u32 } {
        const base_fmt: vk.Format = if (tex.vk_fmt != .undefined) tex.vk_fmt else .r8g8b8a8_unorm;
        const v = view_opt orelse return .{ .view = tex.vk_view, .fmt = base_fmt, .base_mip = 0, .layer_count = 1 };
        const tex_mips: u32 = @max(tex.vk_mip_levels, 1);

        const view_dxgi = switch (v.kind) {
            .rtv => v.rtv_desc.Format,
            .srv => v.srv_desc.Format,
            .uav => v.uav_desc.Format,
            .dsv => v.dsv_desc.Format,
        };
        const desired_raw = dxgi.toVkFormat(view_dxgi);
        const desired: vk.Format = if (desired_raw == .undefined) base_fmt else desired_raw;

        var view_type: u32 = 2; // VK_IMAGE_VIEW_TYPE_3D
        var base_mip: u32 = 0;
        var level_count: u32 = tex_mips;
        var base_layer: u32 = 0;
        var layer_count: u32 = 1;

        var min_lod_clamp: f32 = 0.0;
        if (v.kind == .rtv) {
            // 3D RTV binds slices as a 2D_ARRAY view on the VK_IMAGE_CREATE_2D_ARRAY_COMPATIBLE_BIT 3D image.
            view_type = 5; // VK_IMAGE_VIEW_TYPE_2D_ARRAY
            base_mip = @min(v.rtv_desc.u0, tex_mips - 1);
            level_count = 1;
            const mip_depth = res.mipDim(tex.desc.Depth, base_mip);
            base_layer = @min(v.rtv_desc.u1, mip_depth - 1);
            const rem_d = mip_depth - base_layer;
            layer_count = if (v.rtv_desc.u2 == 0 or v.rtv_desc.u2 == 0xFFFF_FFFF) rem_d else @max(@min(v.rtv_desc.u2, rem_d), 1);
        } else if (v.kind == .srv) {
            base_mip = @min(v.srv_desc.u0, tex_mips - 1);
            const rem_m = tex_mips - base_mip;
            level_count = if (v.srv_desc.u1 == 0 or v.srv_desc.u1 == 0xFFFF_FFFF) rem_m else @max(@min(v.srv_desc.u1, rem_m), 1);
            if (tex.min_lod > 0.0 and level_count > 1) {
                const max_rel: f32 = @floatFromInt(level_count - 1);
                min_lod_clamp = std.math.clamp(tex.min_lod - @as(f32, @floatFromInt(base_mip)), 0.0, max_rel);
            }
            if (desired == base_fmt and base_mip == 0 and level_count == tex_mips and min_lod_clamp == 0.0) {
                return .{ .view = tex.vk_view, .fmt = base_fmt, .base_mip = 0, .layer_count = 1 };
            }
        } else if (v.kind == .uav) {
            base_mip = @min(v.uav_desc.u0, tex_mips - 1);
            level_count = 1;
            if (desired == base_fmt and base_mip == 0 and tex_mips == 1) {
                return .{ .view = tex.vk_view, .fmt = base_fmt, .base_mip = 0, .layer_count = 1 };
            }
        }

        const lod_gen_ok = (v.kind != .srv) or (v.vk_view_min_lod_gen == tex.min_lod_gen);
        if (v.vk_view != vk.NULL_HANDLE and v.vk_view_fmt == desired and lod_gen_ok) {
            return .{ .view = v.vk_view, .fmt = desired, .base_mip = base_mip, .layer_count = layer_count };
        }
        const create_iv = self.loader.vkCreateImageView orelse return .{ .view = tex.vk_view, .fmt = base_fmt, .base_mip = base_mip, .layer_count = layer_count };
        const need_usage_override = isSrgbVkFormat(desired) and (tex.vk_usage & vk.ImageUsageFlags.STORAGE) != 0;
        var next_ptr: ?*const anyopaque = null;
        var view_usage_ci = vk.ImageViewUsageCreateInfo{
            .usage = tex.vk_usage & ~vk.ImageUsageFlags.STORAGE,
        };
        if (need_usage_override) {
            view_usage_ci.pNext = next_ptr;
            next_ptr = &view_usage_ci;
        }
        var eff_base_mip = base_mip;
        var eff_level_count = level_count;
        var min_lod_ci = vk.ImageViewMinLodCreateInfoEXT{
            .minLod = min_lod_clamp,
        };
        if (v.kind == .srv and min_lod_clamp > 0.0) {
            if (self.features.image_view_min_lod) {
                min_lod_ci.pNext = next_ptr;
                next_ptr = &min_lod_ci;
            } else {
                const shift: u32 = @min(@as(u32, @intFromFloat(@floor(min_lod_clamp))), eff_level_count - 1);
                eff_base_mip += shift;
                eff_level_count -= shift;
            }
        }
        const ivci = vk.ImageViewCreateInfo{
            .pNext = next_ptr,
            .image = tex.vk_image,
            .viewType = view_type,
            .format = desired,
            .subresourceRange = .{
                .aspectMask = vk.ImageAspectFlags.COLOR,
                .baseMipLevel = eff_base_mip,
                .levelCount = eff_level_count,
                .baseArrayLayer = base_layer,
                .layerCount = layer_count,
            },
        };
        var iv: vk.ImageView = vk.NULL_HANDLE;
        if (create_iv(self.dev, &ivci, null, &iv) != .success or iv == vk.NULL_HANDLE) {
            if (!(v.kind == .srv and min_lod_clamp > 0.0)) {
                return .{ .view = tex.vk_view, .fmt = base_fmt, .base_mip = base_mip, .layer_count = layer_count };
            }
            const shift: u32 = @min(@as(u32, @intFromFloat(@floor(min_lod_clamp))), level_count - 1);
            const fallback_next: ?*const anyopaque = if (need_usage_override) &view_usage_ci else null;
            const ivci_fb = vk.ImageViewCreateInfo{
                .pNext = fallback_next,
                .image = tex.vk_image,
                .viewType = view_type,
                .format = desired,
                .subresourceRange = .{
                    .aspectMask = vk.ImageAspectFlags.COLOR,
                    .baseMipLevel = base_mip + shift,
                    .levelCount = level_count - shift,
                    .baseArrayLayer = base_layer,
                    .layerCount = layer_count,
                },
            };
            iv = vk.NULL_HANDLE;
            if (create_iv(self.dev, &ivci_fb, null, &iv) != .success or iv == vk.NULL_HANDLE) {
                return .{ .view = tex.vk_view, .fmt = base_fmt, .base_mip = base_mip, .layer_count = layer_count };
            }
            eff_base_mip = base_mip + shift;
        }
        if (v.vk_view != vk.NULL_HANDLE) self.enqueueRetiredImageView(v.vk_view);
        v.vk_view = iv;
        v.vk_view_fmt = desired;
        v.vk_view_min_lod_gen = tex.min_lod_gen;
        return .{ .view = iv, .fmt = desired, .base_mip = eff_base_mip, .layer_count = layer_count };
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
        // Per D3D11 spec, MaxAnisotropy applies only to ANISOTROPIC / COMPARISON_ANISOTROPIC filters (bit 0x40).
        const want_aniso = (sd.Filter & 0x40) != 0;
        const enable_aniso = self.features.sampler_anisotropy and want_aniso;
        const max_aniso: f32 = if (enable_aniso)
            std.math.clamp(@as(f32, @floatFromInt(@max(sd.MaxAnisotropy, 1))), 1.0, self.features.max_sampler_anisotropy)
        else
            1.0;
        const mip_lod_bias: f32 = if (std.math.isNan(sd.MipLODBias)) 0.0 else std.math.clamp(sd.MipLODBias, -15.0, 15.0);
        const min_lod: f32 = if (std.math.isNan(sd.MinLOD)) 0.0 else std.math.clamp(sd.MinLOD, 0.0, 1000.0);
        const max_lod: f32 = if (std.math.isNan(sd.MaxLOD)) 1000.0 else std.math.clamp(sd.MaxLOD, min_lod, 1000.0);
        const sci = vk.SamplerCreateInfo{
            .magFilter = flt.mag,
            .minFilter = flt.min,
            .mipmapMode = flt.mip,
            .addressModeU = d3dAddressModeToVk(sd.AddressU),
            .addressModeV = d3dAddressModeToVk(sd.AddressV),
            .addressModeW = d3dAddressModeToVk(sd.AddressW),
            .mipLodBias = mip_lod_bias,
            .anisotropyEnable = if (enable_aniso) vk.TRUE else vk.FALSE,
            .maxAnisotropy = max_aniso,
            .compareEnable = if (is_cmp) vk.TRUE else vk.FALSE,
            .compareOp = if (is_cmp) d3dCompareFuncToVk(sd.ComparisonFunc) else 0,
            .minLod = min_lod,
            .maxLod = max_lod,
            .borderColor = d3dBorderColorToVk(sd.BorderColor),
        };
        var s: vk.Sampler = vk.NULL_HANDLE;
        if (cs(self.dev, &sci, null, &s) == .success and s != vk.NULL_HANDLE) {
            so.vk_sampler = s;
            return s;
        }
        return self.default_sampler;
    }

    fn invalidateSlotDescCache(slot: *FrameSlot) void {
        slot.desc_cache_gen +%= 1;
        if (slot.desc_cache_gen == 0) {
            slot.desc_cache_gen = 1;
            if (slot.desc_cache) |dc| {
                for (dc) |*e| e.gen = 0;
            }
        }
    }

    fn buildDescSigs(writes: []const vk.WriteDescriptorSet, out_sigs: []DescBindingSig) u64 {
        var h: u64 = 0x9E37_79B9_7F4A_7C15;
        for (writes, 0..) |w, i| {
            var sig = DescBindingSig{ .binding = w.dstBinding, .dtype = w.descriptorType };
            if (w.pBufferInfo) |bi| {
                sig.h0 = bi[0].buffer;
                sig.v1 = bi[0].offset;
                sig.v2 = bi[0].range;
            } else if (w.pImageInfo) |ii| {
                sig.h0 = ii[0].imageView;
                sig.v1 = ii[0].sampler;
                sig.v2 = @intCast(@intFromEnum(ii[0].imageLayout));
            } else if (w.pTexelBufferView) |tvp| {
                const bv: *const vk.BufferView = @ptrCast(@alignCast(tvp));
                sig.h0 = bv.*;
            }
            out_sigs[i] = sig;
            h = mixHash(h, (@as(u64, sig.binding) << 32) | @as(u64, @intFromEnum(sig.dtype)));
            h = mixHash(h, sig.h0);
            h = mixHash(h, sig.v1);
            h = mixHash(h, sig.v2);
        }
        return h;
    }

    fn lookupOrAllocDescSet(
        self: *GpuDevice,
        dsl: vk.DescriptorSetLayout,
        writes: []vk.WriteDescriptorSet,
        cur_sigs: []const DescBindingSig,
        sig_hash: u64,
        dedup_on: bool,
    ) !vk.DescriptorSet {
        const alloc_ds = self.loader.vkAllocateDescriptorSets orelse return error.MissingVulkanFn;
        const update_ds = self.loader.vkUpdateDescriptorSets orelse return error.MissingVulkanFn;
        const slot = &self.slots[self.cur_slot];
        const can_cache = dedup_on and writes.len <= DESC_CACHE_MAX_WRITES;
        const cache_hash = mixHash(sig_hash, dsl);
        const cache_idx: usize = @intCast(cache_hash & (DESC_CACHE_SLOTS - 1));

        if (can_cache) {
            if (slot.desc_cache) |dc| {
                const e = &dc[cache_idx];
                if (e.gen == slot.desc_cache_gen and e.dsl == dsl and e.count == writes.len and e.sig_hash == cache_hash) {
                    var same = true;
                    for (0..writes.len) |i| {
                        const a = cur_sigs[i];
                        const b = e.sigs[i];
                        if (a.binding != b.binding or a.dtype != b.dtype or a.h0 != b.h0 or a.v1 != b.v1 or a.v2 != b.v2) {
                            same = false;
                            break;
                        }
                    }
                    if (same and e.dset != vk.NULL_HANDLE) {
                        self.desc_dedup_hits += 1;
                        return e.dset;
                    }
                }
            }
        }

        const prof_on = trace.profileEnabled();
        const t_desc0 = if (prof_on) trace.nowTicks() else 0;
        var dset: vk.DescriptorSet = vk.NULL_HANDLE;
        const dsai = vk.DescriptorSetAllocateInfo{
            .descriptorPool = slot.desc_pool,
            .descriptorSetCount = 1,
            .pSetLayouts = @ptrCast(&dsl),
        };
        if (alloc_ds(self.dev, &dsai, @ptrCast(&dset)) != .success) return error.VkAllocDsFailed;
        slot.desc_sets_used += 1;
        for (writes) |*w| w.dstSet = dset;
        update_ds(self.dev, @intCast(writes.len), writes.ptr, 0, null);
        if (prof_on) {
            self.prof_desc_ticks += trace.nowTicks() - t_desc0;
            self.prof_desc_allocs += 1;
        }

        if (can_cache) {
            if (slot.desc_cache == null) {
                if (std.heap.page_allocator.create([DESC_CACHE_SLOTS]DescCacheEntry)) |dc| {
                    dc.* = @splat(.{});
                    slot.desc_cache = dc;
                } else |_| {}
            }
            if (slot.desc_cache) |dc| {
                var e = &dc[cache_idx];
                e.gen = slot.desc_cache_gen;
                e.dsl = dsl;
                e.dset = dset;
                e.count = @intCast(writes.len);
                e.sig_hash = cache_hash;
                for (0..writes.len) |i| e.sigs[i] = cur_sigs[i];
            }
        }
        return dset;
    }

    fn resetDescriptorPoolForSlot(self: *GpuDevice, slot_idx: usize) void {
        const slot = &self.slots[slot_idx];
        if (slot.desc_sets_used == 0 or slot.desc_pool == vk.NULL_HANDLE) return;
        invalidateSlotDescCache(slot);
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
                if (trace.profileEnabled() and slot.submit_ticks != 0) {
                    self.prof_gpu_ticks += trace.nowTicks() - slot.submit_ticks;
                    self.prof_gpu_slots += 1;
                    slot.submit_ticks = 0;
                }
                slot.submitted = false;
                slot.ring_offset = 0;
                self.resolveOcclusionQueriesForSlot(si);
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
        const t0 = if (trace.profileEnabled()) trace.nowTicks() else 0;
        if (self.loader.vkWaitForFences) |wait_fences| {
            _ = wait_fences(self.dev, 1, @ptrCast(&slot.fence), vk.TRUE, std.math.maxInt(u64));
        }
        if (trace.profileEnabled()) self.prof_wait_ticks += trace.nowTicks() - t0;
        slot.submitted = false;
        slot.ring_offset = 0;
        self.resolveOcclusionQueriesForSlot(slot_idx);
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
        if (self.frame_active) return;
        self.pollCompletedSlots();
        self.waitSlot(self.cur_slot);
        const slot = &self.slots[self.cur_slot];
        self.frame_cmd = slot.cmd;
        const begin_cb = self.loader.vkBeginCommandBuffer orelse return error.MissingVulkanFn;
        if (slot.has_recorded) {
            if (self.loader.vkResetCommandBuffer) |rcb| {
                _ = rcb(slot.cmd, 0);
            }
        }
        const cbbi = vk.CommandBufferBeginInfo{ .flags = 0 };
        if (begin_cb(slot.cmd, &cbbi) != .success) return error.VkBeginCmdFailed;
        if (slot.occ_pool != vk.NULL_HANDLE) {
            if (self.loader.vkCmdResetQueryPool) |reset_qp| {
                reset_qp(slot.cmd, slot.occ_pool, 0, OCCLUSION_POOL_SIZE);
            }
        }
        slot.has_recorded = true;
        self.frame_active = true;
        self.pending_draws = 0;
        self.active_pipeline = vk.NULL_HANDLE;
        self.active_compute_pipeline = vk.NULL_HANDLE;
        self.pass_state.reset();
    }

    fn endActiveRendering(self: *GpuDevice) void {
        if (!self.rendering_active) return;
        if (self.active_occ_query) |q| {
            if (q.occ_started) {
                const slot = &self.slots[self.cur_slot];
                if (slot.occ_pool != vk.NULL_HANDLE) {
                    if (self.loader.vkCmdEndQuery) |end_q| {
                        end_q(self.frame_cmd, slot.occ_pool, q.occ_pool_idx);
                    }
                }
                q.occ_started = false;
            }
        }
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
        self.active_render_layers = 1;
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
        slot.epoch = self.submit_epoch;
        self.pending_draws = 0;
        self.total_flushes += 1;
        self.submit_epoch += 1;
        slot.ring_offset = 0;
        self.resolveOcclusionQueriesForSlot(self.cur_slot);
        self.reclaimDeferredStagingForSlot(self.cur_slot);
        self.resetDescriptorPoolForSlot(self.cur_slot);
        self.waitAllSubmittedFrames();
        self.drainRetiredBuffers(false);
    }

    /// Submits the currently batched command buffer asynchronously without waiting on its fence,
    /// advancing to the next frame-in-flight slot so non-blocking GPU readback polling makes progress.
    pub fn submitFrameAsync(self: *GpuDevice) void {
        if (!self.frame_active) return;
        self.endActiveRendering();
        const end_cb = self.loader.vkEndCommandBuffer orelse return;
        const q_submit = self.loader.vkQueueSubmit orelse return;
        const slot = &self.slots[self.cur_slot];

        _ = end_cb(slot.cmd);
        if (self.loader.vkResetFences) |rf| _ = rf(self.dev, 1, @ptrCast(&slot.fence));
        const submit = [_]vk.SubmitInfo{.{ .commandBufferCount = 1, .pCommandBuffers = @ptrCast(&slot.cmd) }};
        if (q_submit(self.queue, 1, &submit, slot.fence) != .success) {
            self.frame_active = false;
            slot.submitted = false;
            return;
        }

        self.frame_active = false;
        slot.submitted = true;
        slot.submit_ticks = if (trace.profileEnabled()) trace.nowTicks() else 0;
        slot.epoch = self.submit_epoch;
        self.pending_draws = 0;
        self.total_flushes += 1;
        self.submit_epoch += 1;
        self.cur_slot = (self.cur_slot + 1) % self.activeSlotCount();
        self.frame_cmd = self.slots[self.cur_slot].cmd;
    }

    fn uploadTextureData(self: *GpuDevice, tex: *res.Texture2D) !void {
        self.endActiveRendering();
        const cmd_copy_b2i = self.loader.vkCmdCopyBufferToImage orelse return error.MissingVulkanFn;
        const cmd_barrier2 = self.loader.vkCmdPipelineBarrier2 orelse return error.MissingVulkanFn;
        // A stale CPU mirror must not replace GPU-resident mips.
        if (tex.cpu_stale) {
            tex.gpu_dirty = false;
            return;
        }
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
        if (tex.has_all_subresources and (tex.vk_mip_levels > 1 or tex.vk_array_layers > 1)) {
            var regions: [256]vk.BufferImageCopy = undefined;
            var rcount: u32 = 0;
            var acc: usize = 0;
            const n_slices = @min(tex.desc.ArraySize, tex.vk_array_layers);
            const n_mips = @min(tex.desc.MipLevels, tex.vk_mip_levels);
            for (0..n_slices) |slice_i| {
                for (0..n_mips) |mip_i| {
                    const mw = res.mipDim(tex.desc.Width, @intCast(mip_i));
                    const mh = res.mipDim(tex.desc.Height, @intCast(mip_i));
                    const ml = d3d.formatRowPitchAndRows(tex.desc.Format, mw, mh);
                    const sub_bytes = @max(ml.row_pitch * ml.row_count, 1);
                    const off = std.mem.alignForward(usize, acc, 16);
                    if (off + sub_bytes > data.len) break;
                    regions[rcount] = .{
                        .bufferOffset = src_off + off,
                        .imageSubresource = .{
                            .aspectMask = vk.ImageAspectFlags.COLOR,
                            .mipLevel = @intCast(mip_i),
                            .baseArrayLayer = @intCast(slice_i),
                            .layerCount = 1,
                        },
                        .imageExtent = .{ .width = mw, .height = mh, .depth = 1 },
                    };
                    rcount += 1;
                    if (rcount == regions.len) {
                        cmd_copy_b2i(self.frame_cmd, src_buf, tex.vk_image, .transfer_dst_optimal, rcount, &regions);
                        rcount = 0;
                    }
                    acc = off + sub_bytes;
                }
            }
            if (rcount > 0) {
                cmd_copy_b2i(self.frame_cmd, src_buf, tex.vk_image, .transfer_dst_optimal, rcount, &regions);
            }
        } else {
            const region = [_]vk.BufferImageCopy{.{
                .bufferOffset = src_off,
                .imageExtent = .{ .width = tex.desc.Width, .height = tex.desc.Height, .depth = 1 },
            }};
            cmd_copy_b2i(self.frame_cmd, src_buf, tex.vk_image, .transfer_dst_optimal, 1, &region);
        }
        tex.gpu_dirty = false;
        tex.vk_layout = .transfer_dst_optimal;
    }

    /// Uploads a specific mip level and array slice subresource directly to VRAM via the active command buffer.
    pub fn uploadTexture2DSubresource(
        self: *GpuDevice,
        tex: *res.Texture2D,
        mip: u32,
        array_slice: u32,
        dst_box: ?*const d3d.D3D11_BOX,
        src_data: [*]const u8,
        src_row_pitch: u32,
    ) !void {
        const cmd_copy_b2i = self.loader.vkCmdCopyBufferToImage orelse return error.MissingVulkanFn;
        const cmd_barrier2 = self.loader.vkCmdPipelineBarrier2 orelse return error.MissingVulkanFn;

        try self.ensureFrameActive();
        self.endActiveRendering();
        try self.ensurePersistentImage(tex, false, false);
        if (mip >= tex.vk_mip_levels or array_slice >= tex.vk_array_layers) return;

        const full_single_overwrite = (dst_box == null and mip == 0 and array_slice == 0 and
            tex.vk_mip_levels == 1 and tex.vk_array_layers == 1);
        if (tex.pending_clear) {
            if (full_single_overwrite) {
                tex.pending_clear = false;
                tex.gpu_dirty = false;
            } else {
                try self.clearTextureIfPending(tex);
            }
        } else if (tex.gpu_dirty) {
            if (full_single_overwrite) {
                tex.gpu_dirty = false;
            } else {
                try self.uploadTextureData(tex);
            }
        }

        const mw = res.mipDim(tex.desc.Width, mip);
        const mh = res.mipDim(tex.desc.Height, mip);
        const x0: u32 = if (dst_box) |b| @min(b.left, mw) else 0;
        const y0: u32 = if (dst_box) |b| @min(b.top, mh) else 0;
        const x1: u32 = if (dst_box) |b| @min(b.right, mw) else mw;
        const y1: u32 = if (dst_box) |b| @min(b.bottom, mh) else mh;
        if (x1 <= x0 or y1 <= y0) return;

        const box_w = x1 - x0;
        const box_h = y1 - y0;
        const box_layout = d3d.formatRowPitchAndRows(tex.desc.Format, box_w, box_h);
        const row_bytes = box_layout.row_pitch;
        const row_count = box_layout.row_count;
        const total_bytes = row_bytes * row_count;
        if (total_bytes == 0) return;
        const sp: usize = if (src_row_pitch > 0) src_row_pitch else row_bytes;
        const copy_w = @min(row_bytes, sp);

        // Zero-copy direct-to-staging upload: write rows directly into the active frame ring
        // buffer (or a mapped one-shot staging buffer) without an intermediate CPU heap allocation.
        var src_buf: vk.Buffer = vk.NULL_HANDLE;
        var src_off: u64 = 0;
        if (total_bytes <= 4 * 1024 * 1024) {
            if (self.allocRingSliceRaw(total_bytes)) |sl| {
                if (sp == row_bytes) {
                    @memcpy(sl.mapped[0..total_bytes], src_data[0..total_bytes]);
                } else {
                    for (0..row_count) |y| {
                        const dst_row = sl.mapped[y * row_bytes ..][0..row_bytes];
                        @memcpy(dst_row[0..copy_w], src_data[y * sp ..][0..copy_w]);
                        if (copy_w < row_bytes) @memset(dst_row[copy_w..], 0);
                    }
                }
                src_buf = sl.buf;
                src_off = sl.offset;
            }
        }
        if (src_buf == vk.NULL_HANDLE) {
            var stg = try self.createHostBuffer(vk.BufferUsageFlags.TRANSFER_SRC, null, total_bytes);
            errdefer self.destroyTempBuffer(&stg);
            var unmap_after = false;
            const dst: [*]u8 = if (stg.mapped) |m| m else blk: {
                const map_mem = self.loader.vkMapMemory orelse return error.MissingVulkanFn;
                var mapped: ?*anyopaque = null;
                if (map_mem(self.dev, stg.mem, 0, total_bytes, 0, &mapped) != .success or mapped == null) {
                    return error.VkMapFailed;
                }
                unmap_after = true;
                break :blk @ptrCast(mapped.?);
            };
            if (sp == row_bytes) {
                @memcpy(dst[0..total_bytes], src_data[0..total_bytes]);
            } else {
                for (0..row_count) |y| {
                    const dst_row = dst[y * row_bytes ..][0..row_bytes];
                    @memcpy(dst_row[0..copy_w], src_data[y * sp ..][0..copy_w]);
                    if (copy_w < row_bytes) @memset(dst_row[copy_w..], 0);
                }
            }
            if (unmap_after) {
                if (self.loader.vkUnmapMemory) |um| um(self.dev, stg.mem);
            }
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
            .imageSubresource = .{
                .aspectMask = vk.ImageAspectFlags.COLOR,
                .mipLevel = mip,
                .baseArrayLayer = array_slice,
                .layerCount = 1,
            },
            .imageOffset = .{ .x = @intCast(x0), .y = @intCast(y0), .z = 0 },
            .imageExtent = .{ .width = box_w, .height = box_h, .depth = 1 },
        }};
        cmd_copy_b2i(self.frame_cmd, src_buf, tex.vk_image, .transfer_dst_optimal, 1, &region);
        tex.vk_layout = .transfer_dst_optimal;
        tex.has_contents = true;
        tex.cpu_stale = true;
    }

    /// Uploads a specific mip level (and optional 3D box) of a Texture3D directly to VRAM
    /// via the active command buffer, preserving existing GPU-written regions outside `dst_box`.
    pub fn uploadTexture3DSubresource(
        self: *GpuDevice,
        tex: *res.Texture3D,
        mip: u32,
        dst_box: ?*const d3d.D3D11_BOX,
        src_data: [*]const u8,
        src_row_pitch: u32,
        src_depth_pitch: u32,
    ) !void {
        const cmd_copy_b2i = self.loader.vkCmdCopyBufferToImage orelse return error.MissingVulkanFn;
        const cmd_barrier2 = self.loader.vkCmdPipelineBarrier2 orelse return error.MissingVulkanFn;

        try self.ensureFrameActive();
        self.endActiveRendering();
        try self.ensurePersistentTexture3D(tex);
        if (mip >= tex.vk_mip_levels) return;

        const full_single_overwrite = (dst_box == null and mip == 0 and tex.vk_mip_levels == 1);
        if (tex.gpu_dirty) {
            if (full_single_overwrite) {
                tex.gpu_dirty = false;
            } else {
                try self.uploadTexture3DData(tex);
            }
        }

        const mw = res.mipDim(tex.desc.Width, mip);
        const mh = res.mipDim(tex.desc.Height, mip);
        const md = res.mipDim(tex.desc.Depth, mip);
        const x0: u32 = if (dst_box) |b| @min(b.left, mw) else 0;
        const y0: u32 = if (dst_box) |b| @min(b.top, mh) else 0;
        const z0: u32 = if (dst_box) |b| @min(b.front, md) else 0;
        const x1: u32 = if (dst_box) |b| @min(b.right, mw) else mw;
        const y1: u32 = if (dst_box) |b| @min(b.bottom, mh) else mh;
        const z1: u32 = if (dst_box) |b| @min(b.back, md) else md;
        if (x1 <= x0 or y1 <= y0 or z1 <= z0) return;

        const box_w = x1 - x0;
        const box_h = y1 - y0;
        const box_d = z1 - z0;
        const box_layout = d3d.formatRowPitchAndRows(tex.desc.Format, box_w, box_h);
        const row_bytes = box_layout.row_pitch;
        const row_count = box_layout.row_count;
        const slice_bytes = row_bytes * row_count;
        const total_bytes = slice_bytes * box_d;
        if (total_bytes == 0) return;
        const sp: usize = if (src_row_pitch > 0) src_row_pitch else row_bytes;
        const sdp: usize = if (src_depth_pitch > 0) src_depth_pitch else sp * row_count;
        const copy_w = @min(row_bytes, sp);

        var src_buf: vk.Buffer = vk.NULL_HANDLE;
        var src_off: u64 = 0;
        if (total_bytes <= 4 * 1024 * 1024) {
            if (self.allocRingSliceRaw(total_bytes)) |sl| {
                if (sp == row_bytes and sdp == slice_bytes) {
                    @memcpy(sl.mapped[0..total_bytes], src_data[0..total_bytes]);
                } else {
                    for (0..box_d) |dz| {
                        for (0..row_count) |y| {
                            const dst_row = sl.mapped[dz * slice_bytes + y * row_bytes ..][0..row_bytes];
                            @memcpy(dst_row[0..copy_w], src_data[dz * sdp + y * sp ..][0..copy_w]);
                            if (copy_w < row_bytes) @memset(dst_row[copy_w..], 0);
                        }
                    }
                }
                src_buf = sl.buf;
                src_off = sl.offset;
            }
        }
        if (src_buf == vk.NULL_HANDLE) {
            var stg = try self.createHostBuffer(vk.BufferUsageFlags.TRANSFER_SRC, null, total_bytes);
            errdefer self.destroyTempBuffer(&stg);
            var unmap_after = false;
            const dst: [*]u8 = if (stg.mapped) |m| m else blk: {
                const map_mem = self.loader.vkMapMemory orelse return error.MissingVulkanFn;
                var mapped: ?*anyopaque = null;
                if (map_mem(self.dev, stg.mem, 0, total_bytes, 0, &mapped) != .success or mapped == null) {
                    return error.VkMapFailed;
                }
                unmap_after = true;
                break :blk @ptrCast(mapped.?);
            };
            if (sp == row_bytes and sdp == slice_bytes) {
                @memcpy(dst[0..total_bytes], src_data[0..total_bytes]);
            } else {
                for (0..box_d) |dz| {
                    for (0..row_count) |y| {
                        const dst_row = dst[dz * slice_bytes + y * row_bytes ..][0..row_bytes];
                        @memcpy(dst_row[0..copy_w], src_data[dz * sdp + y * sp ..][0..copy_w]);
                        if (copy_w < row_bytes) @memset(dst_row[copy_w..], 0);
                    }
                }
            }
            if (unmap_after) {
                if (self.loader.vkUnmapMemory) |um| um(self.dev, stg.mem);
            }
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
            .imageSubresource = .{
                .aspectMask = vk.ImageAspectFlags.COLOR,
                .mipLevel = mip,
                .baseArrayLayer = 0,
                .layerCount = 1,
            },
            .imageOffset = .{ .x = @intCast(x0), .y = @intCast(y0), .z = @intCast(z0) },
            .imageExtent = .{ .width = box_w, .height = box_h, .depth = box_d },
        }};
        cmd_copy_b2i(self.frame_cmd, src_buf, tex.vk_image, .transfer_dst_optimal, 1, &region);
        tex.vk_layout = .transfer_dst_optimal;
        tex.has_contents = true;
        tex.cpu_stale = true;
        self.pending_draws += 1;
    }

    /// GPU-ordered 3D image subresource copy (`vkCmdCopyImage`) preserving VRAM contents
    /// across Texture3D resizes, brick-pool defragmentation, and volume copies.
    pub fn copyTexture3DSubresourceGpu(
        self: *GpuDevice,
        dst: *res.Texture3D,
        dst_mip: u32,
        dst_x: u32,
        dst_y: u32,
        dst_z: u32,
        src: *res.Texture3D,
        src_mip: u32,
        src_x: u32,
        src_y: u32,
        src_z: u32,
        copy_w: u32,
        copy_h: u32,
        copy_d: u32,
    ) bool {
        if (copy_w == 0 or copy_h == 0 or copy_d == 0) return false;
        if (dst.desc.Usage == .STAGING or src.desc.Usage == .STAGING) return false;
        const cmd_copy_img = self.loader.vkCmdCopyImage orelse return false;
        const cmd_barrier2 = self.loader.vkCmdPipelineBarrier2 orelse return false;

        self.ensureFrameActive() catch return false;
        self.endActiveRendering();
        self.ensurePersistentTexture3D(src) catch return false;
        self.ensurePersistentTexture3D(dst) catch return false;
        if (!vkFormatsCopyCompatible(src.vk_fmt, dst.vk_fmt)) return false;
        if (src_mip >= src.vk_mip_levels or dst_mip >= dst.vk_mip_levels) return false;

        if (src.gpu_dirty and src.has_contents) {
            self.uploadTexture3DData(src) catch return false;
        }
        if (dst.gpu_dirty and dst.has_contents) {
            self.uploadTexture3DData(dst) catch return false;
        }

        const is_self_copy = (src.vk_image == dst.vk_image);
        const src_copy_layout: vk.ImageLayout = if (is_self_copy) .general else .transfer_src_optimal;
        const dst_copy_layout: vk.ImageLayout = if (is_self_copy) .general else .transfer_dst_optimal;
        if (is_self_copy) {
            _ = self.frame_tracker.transitionImage(src.vk_image, vk.ImageAspectFlags.COLOR, .{
                .layout = .general,
                .stage = vk.PipelineStageFlags2.COPY,
                .access = vk.AccessFlags2.TRANSFER_READ | vk.AccessFlags2.TRANSFER_WRITE,
                .is_write = true,
            }) catch return false;
        } else {
            _ = self.frame_tracker.transitionImage(src.vk_image, vk.ImageAspectFlags.COLOR, .{
                .layout = .transfer_src_optimal,
                .stage = vk.PipelineStageFlags2.COPY,
                .access = vk.AccessFlags2.TRANSFER_READ,
                .is_write = false,
            }) catch return false;
            _ = self.frame_tracker.transitionImage(dst.vk_image, vk.ImageAspectFlags.COLOR, .{
                .layout = .transfer_dst_optimal,
                .stage = vk.PipelineStageFlags2.COPY,
                .access = vk.AccessFlags2.TRANSFER_WRITE,
                .is_write = true,
            }) catch return false;
        }
        self.frame_tracker.flush(self.frame_cmd, cmd_barrier2);

        const region = [_]vk.ImageCopy{.{
            .srcSubresource = .{ .aspectMask = vk.ImageAspectFlags.COLOR, .mipLevel = src_mip, .baseArrayLayer = 0, .layerCount = 1 },
            .srcOffset = .{ .x = @intCast(src_x), .y = @intCast(src_y), .z = @intCast(src_z) },
            .dstSubresource = .{ .aspectMask = vk.ImageAspectFlags.COLOR, .mipLevel = dst_mip, .baseArrayLayer = 0, .layerCount = 1 },
            .dstOffset = .{ .x = @intCast(dst_x), .y = @intCast(dst_y), .z = @intCast(dst_z) },
            .extent = .{ .width = copy_w, .height = copy_h, .depth = copy_d },
        }};
        cmd_copy_img(self.frame_cmd, src.vk_image, src_copy_layout, dst.vk_image, dst_copy_layout, 1, &region);
        src.vk_layout = src_copy_layout;
        dst.vk_layout = dst_copy_layout;
        dst.has_contents = true;
        dst.gpu_dirty = false;
        dst.cpu_stale = true;
        self.pending_draws += 1;
        return true;
    }

    /// Synchronizes pending GPU work and reads a Texture3D subresource region into a CPU staging Texture3D.
    pub fn readbackTexture3DSubresourceToCpu(
        self: *GpuDevice,
        dst: *res.Texture3D,
        dst_x: u32,
        dst_y: u32,
        dst_z: u32,
        src: *res.Texture3D,
        src_mip: u32,
        src_x: u32,
        src_y: u32,
        src_z: u32,
        copy_w: u32,
        copy_h: u32,
        copy_d: u32,
    ) bool {
        if (copy_w == 0 or copy_h == 0 or copy_d == 0) return false;
        const cmd_copy_i2b = self.loader.vkCmdCopyImageToBuffer orelse return false;
        const cmd_barrier2 = self.loader.vkCmdPipelineBarrier2 orelse return false;
        if (src.vk_image == vk.NULL_HANDLE) return false;
        if (src_mip >= src.vk_mip_levels) return false;

        const copy_layout = d3d.formatRowPitchAndRows(src.desc.Format, copy_w, copy_h);
        const row_bytes = copy_layout.row_pitch;
        const row_count = copy_layout.row_count;
        const slice_bytes = row_bytes * row_count;
        const total_bytes = slice_bytes * copy_d;
        if (total_bytes == 0) return false;

        self.ensureFrameActive() catch return false;
        self.endActiveRendering();
        if (src.gpu_dirty and src.has_contents) {
            self.uploadTexture3DData(src) catch return false;
        }

        var stg = self.createHostBuffer(vk.BufferUsageFlags.TRANSFER_DST, null, total_bytes) catch return false;
        defer self.destroyTempBuffer(&stg);

        _ = self.frame_tracker.transitionImage(src.vk_image, vk.ImageAspectFlags.COLOR, .{
            .layout = .transfer_src_optimal,
            .stage = vk.PipelineStageFlags2.COPY,
            .access = vk.AccessFlags2.TRANSFER_READ,
            .is_write = false,
        }) catch return false;
        self.frame_tracker.flush(self.frame_cmd, cmd_barrier2);

        const region = [_]vk.BufferImageCopy{.{
            .bufferOffset = 0,
            .imageSubresource = .{ .aspectMask = vk.ImageAspectFlags.COLOR, .mipLevel = src_mip, .baseArrayLayer = 0, .layerCount = 1 },
            .imageOffset = .{ .x = @intCast(src_x), .y = @intCast(src_y), .z = @intCast(src_z) },
            .imageExtent = .{ .width = copy_w, .height = copy_h, .depth = copy_d },
        }};
        cmd_copy_i2b(self.frame_cmd, src.vk_image, .transfer_src_optimal, stg.buf, 1, &region);
        src.vk_layout = .transfer_src_optimal;
        self.flushFrame();

        var unmap_after = false;
        const src_ptr: [*]const u8 = if (stg.mapped) |m| m else blk: {
            const map_mem = self.loader.vkMapMemory orelse return false;
            var mapped: ?*anyopaque = null;
            if (map_mem(self.dev, stg.mem, 0, total_bytes, 0, &mapped) != .success or mapped == null) return false;
            unmap_after = true;
            break :blk @ptrCast(mapped.?);
        };
        defer if (unmap_after) {
            if (self.loader.vkUnmapMemory) |um| um(self.dev, stg.mem);
        };

        const dst_slice = dst.slice();
        const dst_layout = d3d.formatRowPitchAndRows(dst.desc.Format, dst.desc.Width, dst.desc.Height);
        const bdim: u32 = dst_layout.block_dim;
        const elem_bytes: usize = if (bdim > 1) d3d.formatBlockBytes(dst.desc.Format) else d3d.formatBytesPerPixel(dst.desc.Format);
        const dx_off = @as(usize, dst_x / bdim) * elem_bytes;
        const dy_row = dst_y / bdim;
        const dst_pitch: usize = dst.row_pitch;
        const dst_dpitch: usize = dst.depth_pitch;
        if (dst_pitch == 0 or dst_dpitch == 0) return false;
        for (0..copy_d) |dz| {
            for (0..row_count) |y| {
                const s_off = dz * slice_bytes + y * row_bytes;
                const d_off = (dst_z + dz) * dst_dpitch + (dy_row + y) * dst_pitch + dx_off;
                if (d_off + row_bytes <= dst_slice.len) {
                    @memcpy(dst_slice[d_off..][0..row_bytes], src_ptr[s_off..][0..row_bytes]);
                }
            }
        }
        dst.has_contents = true;
        dst.gpu_dirty = false;
        dst.cpu_stale = false;
        return true;
    }

    /// GPU-ordered UAV buffer fill (`vkCmdFillBuffer`) matching ClearUnorderedAccessViewUint/Float.
    pub fn recordFillBufferUav(self: *GpuDevice, buf: *res.Buffer, fill_val: u32) !void {
        const cmd_fill = self.loader.vkCmdFillBuffer orelse return error.MissingVulkanFn;
        const cmd_barrier2 = self.loader.vkCmdPipelineBarrier2 orelse return error.MissingVulkanFn;

        try self.ensureFrameActive();
        self.endActiveRendering();

        const resolved = try self.resolveBufferForDraw(buf);
        _ = try self.frame_tracker.accessBuffer(resolved.buffer, .{
            .stage = vk.PipelineStageFlags2.CLEAR,
            .access = vk.AccessFlags2.TRANSFER_WRITE,
            .is_write = true,
        });
        self.frame_tracker.flush(self.frame_cmd, cmd_barrier2);

        const fill_size = std.mem.alignBackward(u64, resolved.capacity, 4);
        if (fill_size >= 4) {
            cmd_fill(self.frame_cmd, resolved.buffer, resolved.base_offset, fill_size, fill_val);
        }
        buf.gpu_dirty = false;
        buf.vk_stale = false;
        buf.ring_epoch = 0;
        self.pending_draws += 1;
    }

    /// GPU-ordered buffer-to-buffer copy (`vkCmdCopyBuffer`) preserving UAV/CS/GPU writes
    /// on resource resize (`CopyResource`) and sub-region copies (`CopySubresourceRegion`).
    pub fn copyBufferRegionGpu(
        self: *GpuDevice,
        dst: *res.Buffer,
        dst_offset: u64,
        src: *res.Buffer,
        src_offset: u64,
        copy_size: u64,
    ) bool {
        const cmd_copy = self.loader.vkCmdCopyBuffer orelse return false;
        const cmd_barrier2 = self.loader.vkCmdPipelineBarrier2 orelse return false;
        if (copy_size == 0) return true;

        self.ensureFrameActive() catch return false;
        self.endActiveRendering();

        if (dst.direct_mapped) {
            const prev = dst.cpuReadableSlice();
            const dst_cpu = dst.slice();
            const pn = @min(dst_cpu.len, prev.len);
            if (pn > 0 and dst_cpu.ptr != prev.ptr) @memcpy(dst_cpu[0..pn], prev[0..pn]);
            dst.direct_mapped = false;
            dst.active_is_ring = false;
            dst.gpu_dirty = true;
            dst.vk_stale = true;
        }

        const src_resolved = self.resolveBufferForDraw(src) catch return false;
        const dst_vk = self.syncPersistentBuffer(dst) catch return false;
        if (src_offset >= src_resolved.capacity or dst_offset >= dst.vk_capacity) return true;
        const max_src = src_resolved.capacity - src_offset;
        const max_dst = dst.vk_capacity - dst_offset;
        const clamped_size = @min(copy_size, @min(max_src, max_dst));
        if (clamped_size == 0) return true;

        _ = self.frame_tracker.accessBuffer(src_resolved.buffer, .{
            .stage = vk.PipelineStageFlags2.COPY,
            .access = vk.AccessFlags2.TRANSFER_READ,
            .is_write = false,
        }) catch return false;
        _ = self.frame_tracker.accessBuffer(dst_vk, .{
            .stage = vk.PipelineStageFlags2.COPY,
            .access = vk.AccessFlags2.TRANSFER_WRITE,
            .is_write = true,
        }) catch return false;
        self.frame_tracker.flush(self.frame_cmd, cmd_barrier2);

        const region = [_]vk.BufferCopy{.{
            .srcOffset = src_resolved.base_offset + src_offset,
            .dstOffset = dst_offset,
            .size = clamped_size,
        }};
        cmd_copy(self.frame_cmd, src_resolved.buffer, dst_vk, 1, &region);
        dst.gpu_dirty = false;
        dst.vk_stale = false;
        dst.ring_epoch = 0;
        dst.last_use_epoch = self.submit_epoch;
        self.pending_draws += 1;
        return true;
    }

    /// GPU-ordered partial or full buffer upload (`vkCmdCopyBuffer` from ring/staging)
    /// used by `UpdateSubresource` on GPU-persistent / UAV buffers so prior GPU writes
    /// outside the updated byte range remain intact and strictly ordered in the stream.
    pub fn updateBufferRegionGpu(
        self: *GpuDevice,
        dst: *res.Buffer,
        dst_offset: u64,
        data: []const u8,
    ) bool {
        const cmd_copy = self.loader.vkCmdCopyBuffer orelse return false;
        const cmd_barrier2 = self.loader.vkCmdPipelineBarrier2 orelse return false;
        if (data.len == 0) return true;

        self.ensureFrameActive() catch return false;
        self.endActiveRendering();

        const dst_vk = self.syncPersistentBuffer(dst) catch return false;
        if (dst_offset >= dst.vk_capacity) return true;
        const clamped_len: usize = @intCast(@min(@as(u64, data.len), dst.vk_capacity - dst_offset));
        if (clamped_len == 0) return true;

        var stg_buf: vk.Buffer = vk.NULL_HANDLE;
        var stg_off: u64 = 0;
        if (clamped_len <= 4 * 1024 * 1024) {
            if (self.allocRingSlice(data[0..clamped_len], clamped_len)) |sl| {
                stg_buf = sl.buf;
                stg_off = sl.offset;
            }
        }
        if (stg_buf == vk.NULL_HANDLE) {
            const tb = self.createHostBuffer(vk.BufferUsageFlags.TRANSFER_SRC, data[0..clamped_len], clamped_len) catch return false;
            self.slots[self.cur_slot].deferred_staging.append(std.heap.page_allocator, tb) catch {
                var tmp = tb;
                self.destroyTempBuffer(&tmp);
                return false;
            };
            stg_buf = tb.buf;
            stg_off = 0;
        }

        _ = self.frame_tracker.accessBuffer(dst_vk, .{
            .stage = vk.PipelineStageFlags2.COPY,
            .access = vk.AccessFlags2.TRANSFER_WRITE,
            .is_write = true,
        }) catch return false;
        self.frame_tracker.flush(self.frame_cmd, cmd_barrier2);

        const region = [_]vk.BufferCopy{.{
            .srcOffset = stg_off,
            .dstOffset = dst_offset,
            .size = clamped_len,
        }};
        cmd_copy(self.frame_cmd, stg_buf, dst_vk, 1, &region);
        dst.gpu_dirty = false;
        dst.vk_stale = false;
        dst.ring_epoch = 0;
        dst.last_use_epoch = self.submit_epoch;
        self.pending_draws += 1;
        return true;
    }

    /// Records an asynchronous GPU-to-staging buffer copy into the active command buffer
    /// without calling `flushFrame()` mid-frame. Completion is synchronized lazily on `Map()`.
    pub fn recordBufferStagingReadback(
        self: *GpuDevice,
        dst: *res.Buffer,
        dst_offset: usize,
        src: *res.Buffer,
        src_offset: usize,
        copy_len: usize,
    ) bool {
        if (copy_len == 0) return true;
        if (src.vk_buffer == vk.NULL_HANDLE and src.ring_epoch == 0) return false;
        if (!self.copyBufferRegionGpu(dst, dst_offset, src, src_offset, copy_len)) return false;
        dst.rb_pending = true;
        dst.rb_epoch = self.submit_epoch;
        return true;
    }

    /// Completes a queued asynchronous staging buffer readback; returns false only when
    /// `do_not_wait` (`D3D11_MAP_FLAG_DO_NOT_WAIT`) is set and the copy epoch has not yet retired.
    pub fn finishBufferStagingReadback(self: *GpuDevice, buf: *res.Buffer, do_not_wait: bool) bool {
        if (!buf.rb_pending) return true;
        self.pollCompletedSlots();

        if (buf.rb_epoch == self.submit_epoch) {
            if (do_not_wait) {
                self.submitFrameAsync();
                self.pollCompletedSlots();
                if (buf.rb_epoch >= self.oldestActiveEpoch()) return false;
            } else {
                self.flushFrame();
            }
        } else if (buf.rb_epoch >= self.oldestActiveEpoch()) {
            if (do_not_wait) return false;
            for (0..FRAMES_IN_FLIGHT) |si| {
                const slot = &self.slots[si];
                if (slot.submitted and slot.epoch == buf.rb_epoch) {
                    self.waitSlot(si);
                    break;
                }
            }
            if (buf.rb_epoch >= self.oldestActiveEpoch()) {
                self.waitAllSubmittedFrames();
            }
        }

        if (buf.vk_mapped) |mapped_ptr| {
            const dst_slice = buf.slice();
            const n = @min(dst_slice.len, @as(usize, @intCast(buf.vk_capacity)));
            if (n > 0) @memcpy(dst_slice[0..n], mapped_ptr[0..n]);
        }
        buf.rb_pending = false;
        return true;
    }

    /// Synchronizes pending GPU writes and copies a GPU-resident buffer region into a CPU staging buffer.
    pub fn readbackBufferRegionToCpu(
        self: *GpuDevice,
        dst: *res.Buffer,
        dst_offset: usize,
        src: *res.Buffer,
        src_offset: usize,
        copy_len: usize,
    ) bool {
        if (!self.recordBufferStagingReadback(dst, dst_offset, src, src_offset, copy_len)) return false;
        return self.finishBufferStagingReadback(dst, false);
    }

    /// GPU-ordered Texture2D UAV clear via `vkCmdClearColorImage` (or render-pass clear fallback).
    pub fn recordClearTextureUav(self: *GpuDevice, view: *res.View, tex: *res.Texture2D, clear_val: vk.ClearColorValue) !void {
        const cmd_barrier2 = self.loader.vkCmdPipelineBarrier2 orelse return error.MissingVulkanFn;

        try self.ensureFrameActive();
        self.endActiveRendering();
        try self.ensurePersistentImage(tex, false, false);

        const base_fmt: vk.Format = if (tex.vk_fmt != .undefined) tex.vk_fmt else .r8g8b8a8_unorm;
        const params = resolveTexture2DViewParams(view, tex, base_fmt, self.features.image_cube_array);

        if (self.loader.vkCmdClearColorImage) |cmd_clear| {
            _ = try self.frame_tracker.transitionImage(tex.vk_image, vk.ImageAspectFlags.COLOR, .{
                .layout = .transfer_dst_optimal,
                .stage = vk.PipelineStageFlags2.CLEAR,
                .access = vk.AccessFlags2.TRANSFER_WRITE,
                .is_write = true,
            });
            self.frame_tracker.flush(self.frame_cmd, cmd_barrier2);

            const ranges = [_]vk.ImageSubresourceRange{.{
                .aspectMask = vk.ImageAspectFlags.COLOR,
                .baseMipLevel = params.base_mip,
                .levelCount = params.level_count,
                .baseArrayLayer = params.base_layer,
                .layerCount = params.layer_count,
            }};
            cmd_clear(self.frame_cmd, tex.vk_image, .transfer_dst_optimal, &clear_val, 1, &ranges);
            tex.vk_layout = .transfer_dst_optimal;
            tex.pending_clear = false;
            tex.has_contents = true;
            tex.cpu_stale = true;
            tex.gpu_dirty = false;
            self.pending_draws += 1;
            return;
        }
        try self.recordClearRtvView(view, clear_val.float32);
    }

    /// GPU-ordered Texture3D UAV clear via `vkCmdClearColorImage`.
    pub fn recordClearTexture3DUav(self: *GpuDevice, view: *res.View, tex: *res.Texture3D, clear_val: vk.ClearColorValue) !void {
        const cmd_clear = self.loader.vkCmdClearColorImage orelse return error.MissingVulkanFn;
        const cmd_barrier2 = self.loader.vkCmdPipelineBarrier2 orelse return error.MissingVulkanFn;

        try self.ensureFrameActive();
        self.endActiveRendering();
        try self.ensurePersistentTexture3D(tex);

        _ = try self.frame_tracker.transitionImage(tex.vk_image, vk.ImageAspectFlags.COLOR, .{
            .layout = .transfer_dst_optimal,
            .stage = vk.PipelineStageFlags2.CLEAR,
            .access = vk.AccessFlags2.TRANSFER_WRITE,
            .is_write = true,
        });
        self.frame_tracker.flush(self.frame_cmd, cmd_barrier2);

        const base_mip = @min(view.uav_desc.u0, @max(tex.vk_mip_levels, 1) - 1);
        const ranges = [_]vk.ImageSubresourceRange{.{
            .aspectMask = vk.ImageAspectFlags.COLOR,
            .baseMipLevel = base_mip,
            .levelCount = 1,
            .baseArrayLayer = 0,
            .layerCount = 1,
        }};
        cmd_clear(self.frame_cmd, tex.vk_image, .transfer_dst_optimal, &clear_val, 1, &ranges);
        tex.vk_layout = .transfer_dst_optimal;
        tex.has_contents = true;
        tex.cpu_stale = true;
        tex.gpu_dirty = false;
        self.pending_draws += 1;
    }

    /// GPU-ordered clear of an arbitrary RTV view (mip > 0, array slice, or Texture3D slice).
    pub fn recordClearRtvView(self: *GpuDevice, view: *res.View, color: [4]f32) !void {
        const cmd_begin_rend = self.loader.vkCmdBeginRendering orelse return error.MissingVulkanFn;
        const cmd_end_rend = self.loader.vkCmdEndRendering orelse return error.MissingVulkanFn;
        const cmd_barrier2 = self.loader.vkCmdPipelineBarrier2 orelse return error.MissingVulkanFn;
        const res_unk = view.resource orelse return;
        const Header = extern struct { lpVtbl: usize, tag: res.ResourceTag };
        const hdr: *const Header = @ptrCast(@alignCast(res_unk));

        try self.ensureFrameActive();
        self.endActiveRendering();

        if (hdr.tag == .texture2d) {
            const tex: *res.Texture2D = @ptrCast(@alignCast(res_unk));
            try self.ensurePersistentImage(tex, false, true);
            const iv = self.ensureViewImageView(view, tex, false);
            _ = try self.frame_tracker.transitionImage(tex.vk_image, vk.ImageAspectFlags.COLOR, .{
                .layout = .color_attachment_optimal,
                .stage = vk.PipelineStageFlags2.COLOR_ATTACHMENT_OUTPUT,
                .access = vk.AccessFlags2.COLOR_ATTACHMENT_WRITE,
                .is_write = true,
            });
            self.frame_tracker.flush(self.frame_cmd, cmd_barrier2);

            const color_att = [_]vk.RenderingAttachmentInfo{.{
                .imageView = iv.view,
                .imageLayout = .color_attachment_optimal,
                .loadOp = .clear,
                .storeOp = .store,
                .clearValue = .{ .color = color },
            }};
            const rend_info = vk.RenderingInfo{
                .renderArea = .{
                    .offset = .{ .x = 0, .y = 0 },
                    .extent = .{ .width = res.mipDim(tex.desc.Width, iv.base_mip), .height = res.mipDim(tex.desc.Height, iv.base_mip) },
                },
                .layerCount = @max(iv.layer_count, 1),
                .colorAttachmentCount = 1,
                .pColorAttachments = &color_att,
            };
            cmd_begin_rend(self.frame_cmd, &rend_info);
            cmd_end_rend(self.frame_cmd);

            tex.vk_layout = .color_attachment_optimal;
            tex.pending_clear = false;
            tex.has_contents = true;
            tex.cpu_stale = true;
            tex.gpu_dirty = false;
            self.pending_draws += 1;
        } else if (hdr.tag == .texture3d) {
            const t3: *res.Texture3D = @ptrCast(@alignCast(res_unk));
            try self.ensurePersistentTexture3D(t3);
            const iv = self.ensureViewImageView3D(view, t3);
            _ = try self.frame_tracker.transitionImage(t3.vk_image, vk.ImageAspectFlags.COLOR, .{
                .layout = .color_attachment_optimal,
                .stage = vk.PipelineStageFlags2.COLOR_ATTACHMENT_OUTPUT,
                .access = vk.AccessFlags2.COLOR_ATTACHMENT_WRITE,
                .is_write = true,
            });
            self.frame_tracker.flush(self.frame_cmd, cmd_barrier2);

            const color_att = [_]vk.RenderingAttachmentInfo{.{
                .imageView = iv.view,
                .imageLayout = .color_attachment_optimal,
                .loadOp = .clear,
                .storeOp = .store,
                .clearValue = .{ .color = color },
            }};
            const rend_info = vk.RenderingInfo{
                .renderArea = .{
                    .offset = .{ .x = 0, .y = 0 },
                    .extent = .{ .width = res.mipDim(t3.desc.Width, iv.base_mip), .height = res.mipDim(t3.desc.Height, iv.base_mip) },
                },
                .layerCount = @max(iv.layer_count, 1),
                .colorAttachmentCount = 1,
                .pColorAttachments = &color_att,
            };
            cmd_begin_rend(self.frame_cmd, &rend_info);
            cmd_end_rend(self.frame_cmd);

            t3.vk_layout = .color_attachment_optimal;
            t3.has_contents = true;
            t3.cpu_stale = true;
            t3.gpu_dirty = false;
            self.pending_draws += 1;
        }
    }

    /// Executes `ID3D11DeviceContext1::ClearView` over one or more sub-rectangles on a 2D RTV or DSV.
    /// Per D3D11.1 spec, DSV `ClearView` clears depth only to `color[0]` and preserves stencil.
    pub fn recordClearViewRects(self: *GpuDevice, view: *res.View, color: [4]f32, rects: []const d3d.D3D11_RECT) !void {
        if (rects.len == 0) return;
        const cmd_begin_rend = self.loader.vkCmdBeginRendering orelse return error.MissingVulkanFn;
        const cmd_end_rend = self.loader.vkCmdEndRendering orelse return error.MissingVulkanFn;
        const cmd_barrier2 = self.loader.vkCmdPipelineBarrier2 orelse return error.MissingVulkanFn;
        const res_unk = view.resource orelse return;
        const Header = extern struct { lpVtbl: usize, tag: res.ResourceTag };
        const hdr: *const Header = @ptrCast(@alignCast(res_unk));
        if (hdr.tag != .texture2d) return;
        const tex: *res.Texture2D = @ptrCast(@alignCast(res_unk));

        try self.ensureFrameActive();
        self.endActiveRendering();

        const is_dsv = view.kind == .dsv;
        try self.ensurePersistentImage(tex, is_dsv, !is_dsv);
        const iv = self.ensureViewImageView(view, tex, is_dsv);
        const mip_w = res.mipDim(tex.desc.Width, iv.base_mip);
        const mip_h = res.mipDim(tex.desc.Height, iv.base_mip);

        if (is_dsv) {
            const aspect: u32 = if (tex.has_stencil) (vk.ImageAspectFlags.DEPTH | vk.ImageAspectFlags.STENCIL) else vk.ImageAspectFlags.DEPTH;
            _ = try self.frame_tracker.transitionImage(tex.vk_image, aspect, .{
                .layout = .depth_stencil_attachment_optimal,
                .stage = vk.PipelineStageFlags2.EARLY_FRAGMENT_TESTS | vk.PipelineStageFlags2.LATE_FRAGMENT_TESTS,
                .access = vk.AccessFlags2.DEPTH_STENCIL_ATTACHMENT_READ | vk.AccessFlags2.DEPTH_STENCIL_ATTACHMENT_WRITE,
                .is_write = true,
            });
            self.frame_tracker.flush(self.frame_cmd, cmd_barrier2);

            const depth_att = vk.RenderingAttachmentInfo{
                .imageView = iv.view,
                .imageLayout = .depth_stencil_attachment_optimal,
                .loadOp = .clear,
                .storeOp = .store,
                .clearValue = .{ .depthStencil = .{ .depth = color[0], .stencil = tex.clear_stencil } },
            };
            const stencil_att = vk.RenderingAttachmentInfo{
                .imageView = iv.view,
                .imageLayout = .depth_stencil_attachment_optimal,
                .loadOp = if (tex.vk_layout == .undefined) .clear else .load,
                .storeOp = .store,
                .clearValue = .{ .depthStencil = .{ .depth = color[0], .stencil = tex.clear_stencil } },
            };
            for (rects) |r| {
                const x0: i32 = @max(r.left, 0);
                const y0: i32 = @max(r.top, 0);
                const x1: i32 = @min(r.right, @as(i32, @intCast(mip_w)));
                const y1: i32 = @min(r.bottom, @as(i32, @intCast(mip_h)));
                if (x1 <= x0 or y1 <= y0) continue;
                const rend_info = vk.RenderingInfo{
                    .renderArea = .{
                        .offset = .{ .x = x0, .y = y0 },
                        .extent = .{ .width = @intCast(x1 - x0), .height = @intCast(y1 - y0) },
                    },
                    .layerCount = @max(iv.layer_count, 1),
                    .colorAttachmentCount = 0,
                    .pColorAttachments = null,
                    .pDepthAttachment = &depth_att,
                    .pStencilAttachment = if (tex.has_stencil) &stencil_att else null,
                };
                cmd_begin_rend(self.frame_cmd, &rend_info);
                cmd_end_rend(self.frame_cmd);
            }
            tex.vk_layout = .depth_stencil_attachment_optimal;
            tex.clear_depth = color[0];
            tex.pending_clear = false;
            tex.has_contents = true;
            tex.cpu_stale = true;
            tex.gpu_dirty = false;
            self.pending_draws += 1;
        } else {
            _ = try self.frame_tracker.transitionImage(tex.vk_image, vk.ImageAspectFlags.COLOR, .{
                .layout = .color_attachment_optimal,
                .stage = vk.PipelineStageFlags2.COLOR_ATTACHMENT_OUTPUT,
                .access = vk.AccessFlags2.COLOR_ATTACHMENT_WRITE,
                .is_write = true,
            });
            self.frame_tracker.flush(self.frame_cmd, cmd_barrier2);

            const color_att = [_]vk.RenderingAttachmentInfo{.{
                .imageView = iv.view,
                .imageLayout = .color_attachment_optimal,
                .loadOp = .clear,
                .storeOp = .store,
                .clearValue = .{ .color = color },
            }};
            for (rects) |r| {
                const x0: i32 = @max(r.left, 0);
                const y0: i32 = @max(r.top, 0);
                const x1: i32 = @min(r.right, @as(i32, @intCast(mip_w)));
                const y1: i32 = @min(r.bottom, @as(i32, @intCast(mip_h)));
                if (x1 <= x0 or y1 <= y0) continue;
                const rend_info = vk.RenderingInfo{
                    .renderArea = .{
                        .offset = .{ .x = x0, .y = y0 },
                        .extent = .{ .width = @intCast(x1 - x0), .height = @intCast(y1 - y0) },
                    },
                    .layerCount = @max(iv.layer_count, 1),
                    .colorAttachmentCount = 1,
                    .pColorAttachments = &color_att,
                };
                cmd_begin_rend(self.frame_cmd, &rend_info);
                cmd_end_rend(self.frame_cmd);
            }
            tex.vk_layout = .color_attachment_optimal;
            tex.pending_clear = false;
            tex.has_contents = true;
            tex.cpu_stale = true;
            tex.gpu_dirty = false;
            self.pending_draws += 1;
        }
    }

    /// Generates mipmaps down the mip chain (0 -> 1 -> ... -> mip_levels - 1) using `vkCmdBlitImage`.
    pub fn recordGenerateMips(self: *GpuDevice, tex: *res.Texture2D) !void {
        const cmd_blit = self.loader.vkCmdBlitImage orelse return error.MissingVulkanFn;
        const cmd_barrier2 = self.loader.vkCmdPipelineBarrier2 orelse return error.MissingVulkanFn;

        try self.ensureFrameActive();
        self.endActiveRendering();
        try self.ensurePersistentImage(tex, false, false);
        if (tex.vk_mip_levels <= 1) return;

        if (tex.pending_clear) {
            try self.clearTextureIfPending(tex);
        } else if (tex.gpu_dirty) {
            try self.uploadTextureData(tex);
        }

        // Transition all mips/layers into GENERAL so per-mip blit transitions stay valid with the whole-image tracker.
        _ = try self.frame_tracker.transitionImage(tex.vk_image, vk.ImageAspectFlags.COLOR, .{
            .layout = .general,
            .stage = vk.PipelineStageFlags2.BLIT,
            .access = vk.AccessFlags2.TRANSFER_READ | vk.AccessFlags2.TRANSFER_WRITE,
            .is_write = true,
        });
        self.frame_tracker.flush(self.frame_cmd, cmd_barrier2);

        const layers = @max(tex.vk_array_layers, 1);
        var mip: u32 = 1;
        while (mip < tex.vk_mip_levels) : (mip += 1) {
            const src_w: i32 = @intCast(res.mipDim(tex.desc.Width, mip - 1));
            const src_h: i32 = @intCast(res.mipDim(tex.desc.Height, mip - 1));
            const dst_w: i32 = @intCast(res.mipDim(tex.desc.Width, mip));
            const dst_h: i32 = @intCast(res.mipDim(tex.desc.Height, mip));
            const blit = [_]vk.ImageBlit{.{
                .srcSubresource = .{ .aspectMask = vk.ImageAspectFlags.COLOR, .mipLevel = mip - 1, .baseArrayLayer = 0, .layerCount = layers },
                .srcOffsets = .{ .{ .x = 0, .y = 0, .z = 0 }, .{ .x = src_w, .y = src_h, .z = 1 } },
                .dstSubresource = .{ .aspectMask = vk.ImageAspectFlags.COLOR, .mipLevel = mip, .baseArrayLayer = 0, .layerCount = layers },
                .dstOffsets = .{ .{ .x = 0, .y = 0, .z = 0 }, .{ .x = dst_w, .y = dst_h, .z = 1 } },
            }};
            cmd_blit(self.frame_cmd, tex.vk_image, .general, tex.vk_image, .general, 1, &blit, 1); // VK_FILTER_LINEAR

            const mip_bar = [_]vk.ImageMemoryBarrier2{.{
                .srcStageMask = vk.PipelineStageFlags2.BLIT,
                .srcAccessMask = vk.AccessFlags2.TRANSFER_WRITE,
                .dstStageMask = vk.PipelineStageFlags2.BLIT,
                .dstAccessMask = vk.AccessFlags2.TRANSFER_READ,
                .oldLayout = .general,
                .newLayout = .general,
                .image = tex.vk_image,
                .subresourceRange = .{
                    .aspectMask = vk.ImageAspectFlags.COLOR,
                    .baseMipLevel = mip,
                    .levelCount = 1,
                    .baseArrayLayer = 0,
                    .layerCount = layers,
                },
            }};
            const dep = vk.DependencyInfo{ .imageMemoryBarrierCount = 1, .pImageMemoryBarriers = &mip_bar };
            cmd_barrier2(self.frame_cmd, &dep);
        }

        tex.vk_layout = .general;
        tex.has_contents = true;
        tex.cpu_stale = true;
        self.pending_draws += 1;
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

    /// GPU-ordered clear of a specific DSV view (array slice, cubemap face, or mip > 0).
    pub fn recordClearDsvView(self: *GpuDevice, view: *res.View, clear_flags: u32, depth: f32, stencil: u8) !void {
        const clear_d = (clear_flags & 1) != 0;
        const clear_s = (clear_flags & 2) != 0;
        if (!clear_d and !clear_s) return;
        const cmd_begin_rend = self.loader.vkCmdBeginRendering orelse return error.MissingVulkanFn;
        const cmd_end_rend = self.loader.vkCmdEndRendering orelse return error.MissingVulkanFn;
        const cmd_barrier2 = self.loader.vkCmdPipelineBarrier2 orelse return error.MissingVulkanFn;
        const res_unk = view.resource orelse return;
        const Header = extern struct { lpVtbl: usize, tag: res.ResourceTag };
        const hdr: *const Header = @ptrCast(@alignCast(res_unk));
        if (hdr.tag != .texture2d) return;
        const tex: *res.Texture2D = @ptrCast(@alignCast(res_unk));

        try self.ensureFrameActive();
        self.endActiveRendering();
        try self.ensurePersistentImage(tex, true, false);
        const iv = self.ensureViewImageView(view, tex, true);

        const aspect: u32 = if (tex.has_stencil) (vk.ImageAspectFlags.DEPTH | vk.ImageAspectFlags.STENCIL) else vk.ImageAspectFlags.DEPTH;
        _ = try self.frame_tracker.transitionImage(tex.vk_image, aspect, .{
            .layout = .depth_stencil_attachment_optimal,
            .stage = vk.PipelineStageFlags2.EARLY_FRAGMENT_TESTS | vk.PipelineStageFlags2.LATE_FRAGMENT_TESTS,
            .access = vk.AccessFlags2.DEPTH_STENCIL_ATTACHMENT_READ | vk.AccessFlags2.DEPTH_STENCIL_ATTACHMENT_WRITE,
            .is_write = true,
        });
        self.frame_tracker.flush(self.frame_cmd, cmd_barrier2);

        const depth_att = vk.RenderingAttachmentInfo{
            .imageView = iv.view,
            .imageLayout = .depth_stencil_attachment_optimal,
            .loadOp = if (clear_d or tex.vk_layout == .undefined) .clear else .load,
            .storeOp = .store,
            .clearValue = .{ .depthStencil = .{ .depth = if (clear_d) depth else tex.clear_depth, .stencil = if (clear_s) stencil else tex.clear_stencil } },
        };
        const stencil_att = vk.RenderingAttachmentInfo{
            .imageView = iv.view,
            .imageLayout = .depth_stencil_attachment_optimal,
            .loadOp = if (clear_s or tex.vk_layout == .undefined) .clear else .load,
            .storeOp = .store,
            .clearValue = .{ .depthStencil = .{ .depth = if (clear_d) depth else tex.clear_depth, .stencil = if (clear_s) stencil else tex.clear_stencil } },
        };
        const rend_info = vk.RenderingInfo{
            .renderArea = .{
                .offset = .{ .x = 0, .y = 0 },
                .extent = .{ .width = res.mipDim(tex.desc.Width, iv.base_mip), .height = res.mipDim(tex.desc.Height, iv.base_mip) },
            },
            .layerCount = @max(iv.layer_count, 1),
            .colorAttachmentCount = 0,
            .pColorAttachments = null,
            .pDepthAttachment = &depth_att,
            .pStencilAttachment = if (tex.has_stencil) &stencil_att else null,
        };
        cmd_begin_rend(self.frame_cmd, &rend_info);
        cmd_end_rend(self.frame_cmd);

        tex.vk_layout = .depth_stencil_attachment_optimal;
        if (clear_d) {
            tex.clear_depth = depth;
            tex.pending_clear = false;
        }
        if (clear_s) {
            tex.clear_stencil = stencil;
            tex.pending_stencil_clear = false;
        }
        tex.has_contents = true;
        tex.cpu_stale = true;
        tex.gpu_dirty = false;
        self.pending_draws += 1;
    }

    /// Executes a deferred depth/stencil clear before a depth texture is sampled as SRV or copied
    /// without an intervening draw pass (e.g., shadow cascades with zero casters).
    fn clearDepthTextureIfPending(self: *GpuDevice, tex: *res.Texture2D) !void {
        if (!tex.pending_clear and !tex.pending_stencil_clear) return;
        self.endActiveRendering();
        const cmd_begin_rend = self.loader.vkCmdBeginRendering orelse return error.MissingVulkanFn;
        const cmd_end_rend = self.loader.vkCmdEndRendering orelse return error.MissingVulkanFn;
        const cmd_barrier2 = self.loader.vkCmdPipelineBarrier2 orelse return error.MissingVulkanFn;

        try self.ensurePersistentImage(tex, true, false);
        const aspect: u32 = if (tex.has_stencil) (vk.ImageAspectFlags.DEPTH | vk.ImageAspectFlags.STENCIL) else vk.ImageAspectFlags.DEPTH;
        _ = try self.frame_tracker.transitionImage(tex.vk_image, aspect, .{
            .layout = .depth_stencil_attachment_optimal,
            .stage = vk.PipelineStageFlags2.EARLY_FRAGMENT_TESTS | vk.PipelineStageFlags2.LATE_FRAGMENT_TESTS,
            .access = vk.AccessFlags2.DEPTH_STENCIL_ATTACHMENT_READ | vk.AccessFlags2.DEPTH_STENCIL_ATTACHMENT_WRITE,
            .is_write = true,
        });
        self.frame_tracker.flush(self.frame_cmd, cmd_barrier2);

        const depth_att = vk.RenderingAttachmentInfo{
            .imageView = tex.vk_view,
            .imageLayout = .depth_stencil_attachment_optimal,
            .loadOp = if (tex.pending_clear or tex.vk_layout == .undefined) .clear else .load,
            .storeOp = .store,
            .clearValue = .{ .depthStencil = .{ .depth = tex.clear_depth, .stencil = tex.clear_stencil } },
        };
        const stencil_att = vk.RenderingAttachmentInfo{
            .imageView = tex.vk_view,
            .imageLayout = .depth_stencil_attachment_optimal,
            .loadOp = if (tex.pending_stencil_clear or tex.vk_layout == .undefined) .clear else .load,
            .storeOp = .store,
            .clearValue = .{ .depthStencil = .{ .depth = tex.clear_depth, .stencil = tex.clear_stencil } },
        };
        const rend_info = vk.RenderingInfo{
            .renderArea = .{ .offset = .{ .x = 0, .y = 0 }, .extent = .{ .width = tex.desc.Width, .height = tex.desc.Height } },
            .layerCount = 1,
            .colorAttachmentCount = 0,
            .pColorAttachments = null,
            .pDepthAttachment = &depth_att,
            .pStencilAttachment = if (tex.has_stencil) &stencil_att else null,
        };
        cmd_begin_rend(self.frame_cmd, &rend_info);
        cmd_end_rend(self.frame_cmd);

        tex.vk_layout = .depth_stencil_attachment_optimal;
        tex.pending_clear = false;
        tex.pending_stencil_clear = false;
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
        const t_pres0 = if (trace.profileEnabled()) trace.nowTicks() else 0;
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
            .srcStageMask = vk.PipelineStageFlags2.BLIT,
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
        slot.submit_ticks = if (trace.profileEnabled()) trace.nowTicks() else 0;
        slot.epoch = self.submit_epoch;
        self.pending_draws = 0;
        self.total_flushes += 1;
        self.submit_epoch += 1;
        self.cur_slot = (self.cur_slot + 1) % self.activeSlotCount();
        self.frame_cmd = self.slots[self.cur_slot].cmd;
        if (trace.profileEnabled()) {
            self.prof_present_ticks += trace.nowTicks() - t_pres0;
            self.prof_frames += 1;
            if ((self.prof_frames % 120) == 0) {
                trace.logAlways(
                    "bitters-profile #{d}: draw={d}ms ctx={d}ms map={d}ms upd={d}ms q={d}ms(beg={d} ok={d} ssub={d} scur={d}) gpu={d}ms({d}) t3upd={d} pres={d}ms wait={d}ms flushes={d}\n",
                    .{
                        self.prof_frames,
                        trace.ticksToUs(self.prof_draw_ticks) / 1000,
                        trace.ticksToUs(self.prof_ctx_draw_ticks) / 1000,
                        trace.ticksToUs(self.prof_map_ticks) / 1000,
                        trace.ticksToUs(self.prof_upd_ticks) / 1000,
                        trace.ticksToUs(self.prof_getdata_ticks) / 1000,
                        self.prof_q_begins,
                        self.prof_q_ok,
                        self.prof_q_spin_sub,
                        self.prof_q_spin_cur,
                        trace.ticksToUs(self.prof_gpu_ticks) / 1000,
                        self.prof_gpu_slots,
                        self.prof_tex3d_upd,
                        trace.ticksToUs(self.prof_present_ticks) / 1000,
                        trace.ticksToUs(self.prof_wait_ticks) / 1000,
                        self.total_flushes,
                    },
                );
                self.prof_draw_ticks = 0;
                self.prof_ctx_draw_ticks = 0;
                self.prof_bind_ticks = 0;
                self.prof_desc_ticks = 0;
                self.prof_disp_ticks = 0;
                self.prof_map_ticks = 0;
                self.prof_map_calls = 0;
                self.prof_upd_ticks = 0;
                self.prof_upd_calls = 0;
                self.prof_getdata_ticks = 0;
                self.prof_getdata_calls = 0;
                self.prof_q_begins = 0;
                self.prof_q_ok = 0;
                self.prof_q_spin_sub = 0;
                self.prof_q_spin_cur = 0;
                self.prof_gpu_ticks = 0;
                self.prof_gpu_slots = 0;
                self.prof_present_ticks = 0;
                self.prof_wait_ticks = 0;
                self.prof_desc_allocs = 0;
            }
        }
        return true;
    }

    /// Records a GPU-to-GPU copy between two Texture2D subresources (supporting mips, array slices,
    /// block-compressed formats, depth textures, and format-converting blits) without CPU readback.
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
        return self.copyTextureSubresourceGpu(dst, 0, 0, dst_x, dst_y, src, 0, 0, src_x, src_y, copy_w, copy_h);
    }

    pub fn copyTextureSubresourceGpu(
        self: *GpuDevice,
        dst: *res.Texture2D,
        dst_mip: u32,
        dst_slice: u32,
        dst_x: u32,
        dst_y: u32,
        src: *res.Texture2D,
        src_mip: u32,
        src_slice: u32,
        src_x: u32,
        src_y: u32,
        copy_w: u32,
        copy_h: u32,
    ) bool {
        if (copy_w == 0 or copy_h == 0) return false;
        if (dst.desc.Usage == .STAGING or src.desc.Usage == .STAGING) return false;
        const src_layout = d3d.formatRowPitchAndRows(src.desc.Format, src.desc.Width, src.desc.Height);
        const dst_layout = d3d.formatRowPitchAndRows(dst.desc.Format, dst.desc.Width, dst.desc.Height);
        const is_d = (src.desc.BindFlags & 0x40) != 0 or (dst.desc.BindFlags & 0x40) != 0 or
            isStencilFormat(src.desc.Format) or src.desc.Format == .D32_FLOAT or src.desc.Format == .D16_UNORM;
        const src_vk_guess = if (src.vk_fmt != .undefined) src.vk_fmt else dxgi.toVkFormat(src.desc.Format);
        const dst_vk_guess = if (dst.vk_fmt != .undefined) dst.vk_fmt else dxgi.toVkFormat(dst.desc.Format);
        const copy_compat = (src.desc.Format == dst.desc.Format) or vkFormatsCopyCompatible(src_vk_guess, dst_vk_guess);
        if (src_layout.block_dim != 1 or dst_layout.block_dim != 1 or is_d or copy_compat) {
            if (!copy_compat) return false;
            const cmd_copy_img = self.loader.vkCmdCopyImage orelse return false;
            const cmd_barrier2 = self.loader.vkCmdPipelineBarrier2 orelse return false;
            self.ensureFrameActive() catch return false;
            self.endActiveRendering();
            self.ensurePersistentImage(src, is_d, !is_d and (src.desc.BindFlags & 0x20) != 0) catch return false;
            self.ensurePersistentImage(dst, is_d, !is_d and (dst.desc.BindFlags & 0x20) != 0) catch return false;
            if (!vkFormatsCopyCompatible(src.vk_fmt, dst.vk_fmt)) return false;
            if (src_mip >= src.vk_mip_levels or src_slice >= src.vk_array_layers) return false;
            if (dst_mip >= dst.vk_mip_levels or dst_slice >= dst.vk_array_layers) return false;
            if (is_d) {
                if (src.pending_clear or src.pending_stencil_clear) {
                    self.clearDepthTextureIfPending(src) catch return false;
                }
                if (dst.pending_clear or dst.pending_stencil_clear) {
                    self.clearDepthTextureIfPending(dst) catch return false;
                }
            } else {
                if (src.pending_clear) {
                    self.clearTextureIfPending(src) catch return false;
                } else if (src.gpu_dirty and src.has_contents) {
                    self.uploadTextureData(src) catch return false;
                }
                if (dst.pending_clear) {
                    self.clearTextureIfPending(dst) catch return false;
                } else if (dst.gpu_dirty and dst.has_contents) {
                    self.uploadTextureData(dst) catch return false;
                }
            }
            const aspect: u32 = if (src.has_stencil)
                (vk.ImageAspectFlags.DEPTH | vk.ImageAspectFlags.STENCIL)
            else if (is_d)
                vk.ImageAspectFlags.DEPTH
            else
                vk.ImageAspectFlags.COLOR;
            const is_self_copy = (src.vk_image == dst.vk_image);
            const src_copy_layout: vk.ImageLayout = if (is_self_copy) .general else .transfer_src_optimal;
            const dst_copy_layout: vk.ImageLayout = if (is_self_copy) .general else .transfer_dst_optimal;
            if (is_self_copy) {
                _ = self.frame_tracker.transitionImage(src.vk_image, aspect, .{
                    .layout = .general,
                    .stage = vk.PipelineStageFlags2.COPY,
                    .access = vk.AccessFlags2.TRANSFER_READ | vk.AccessFlags2.TRANSFER_WRITE,
                    .is_write = true,
                }) catch return false;
            } else {
                _ = self.frame_tracker.transitionImage(src.vk_image, aspect, .{
                    .layout = .transfer_src_optimal,
                    .stage = vk.PipelineStageFlags2.COPY,
                    .access = vk.AccessFlags2.TRANSFER_READ,
                    .is_write = false,
                }) catch return false;
                _ = self.frame_tracker.transitionImage(dst.vk_image, aspect, .{
                    .layout = .transfer_dst_optimal,
                    .stage = vk.PipelineStageFlags2.COPY,
                    .access = vk.AccessFlags2.TRANSFER_WRITE,
                    .is_write = true,
                }) catch return false;
            }
            self.frame_tracker.flush(self.frame_cmd, cmd_barrier2);
            const region = [_]vk.ImageCopy{.{
                .srcSubresource = .{ .aspectMask = aspect, .mipLevel = src_mip, .baseArrayLayer = src_slice, .layerCount = 1 },
                .srcOffset = .{ .x = @intCast(src_x), .y = @intCast(src_y), .z = 0 },
                .dstSubresource = .{ .aspectMask = aspect, .mipLevel = dst_mip, .baseArrayLayer = dst_slice, .layerCount = 1 },
                .dstOffset = .{ .x = @intCast(dst_x), .y = @intCast(dst_y), .z = 0 },
                .extent = .{ .width = copy_w, .height = copy_h, .depth = 1 },
            }};
            cmd_copy_img(self.frame_cmd, src.vk_image, src_copy_layout, dst.vk_image, dst_copy_layout, 1, &region);
            src.vk_layout = src_copy_layout;
            dst.vk_layout = dst_copy_layout;
            dst.pending_clear = false;
            dst.pending_stencil_clear = false;
            dst.has_contents = true;
            dst.gpu_dirty = false;
            dst.cpu_stale = true;
            return true;
        }
        const cmd_blit = self.loader.vkCmdBlitImage orelse return false;
        const cmd_barrier2 = self.loader.vkCmdPipelineBarrier2 orelse return false;

        self.ensureFrameActive() catch return false;
        self.endActiveRendering();
        self.ensurePersistentImage(src, false, (src.desc.BindFlags & 0x20) != 0) catch return false;
        self.ensurePersistentImage(dst, false, (dst.desc.BindFlags & 0x20) != 0) catch return false;
        if (src_mip >= src.vk_mip_levels or src_slice >= src.vk_array_layers) return false;
        if (dst_mip >= dst.vk_mip_levels or dst_slice >= dst.vk_array_layers) return false;

        if (src.pending_clear) {
            self.clearTextureIfPending(src) catch return false;
        } else if (src.gpu_dirty and src.has_contents) {
            self.uploadTextureData(src) catch return false;
        }

        const dst_mw = res.mipDim(dst.desc.Width, dst_mip);
        const dst_mh = res.mipDim(dst.desc.Height, dst_mip);
        const full_dst = (dst_x == 0 and dst_y == 0 and copy_w == dst_mw and copy_h == dst_mh and dst_mip == 0 and dst_slice == 0);
        if (!full_dst) {
            if (dst.pending_clear) {
                self.clearTextureIfPending(dst) catch return false;
            } else if (dst.gpu_dirty and dst.has_contents) {
                self.uploadTextureData(dst) catch return false;
            }
        }

        const is_self_blit = (src.vk_image == dst.vk_image);
        const src_blit_layout: vk.ImageLayout = if (is_self_blit) .general else .transfer_src_optimal;
        const dst_blit_layout: vk.ImageLayout = if (is_self_blit) .general else .transfer_dst_optimal;
        if (is_self_blit) {
            _ = self.frame_tracker.transitionImage(src.vk_image, vk.ImageAspectFlags.COLOR, .{
                .layout = .general,
                .stage = vk.PipelineStageFlags2.BLIT,
                .access = vk.AccessFlags2.TRANSFER_READ | vk.AccessFlags2.TRANSFER_WRITE,
                .is_write = true,
            }) catch return false;
        } else {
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
        }
        self.frame_tracker.flush(self.frame_cmd, cmd_barrier2);

        const region = [_]vk.ImageBlit{.{
            .srcSubresource = .{ .aspectMask = vk.ImageAspectFlags.COLOR, .mipLevel = src_mip, .baseArrayLayer = src_slice, .layerCount = 1 },
            .srcOffsets = .{
                .{ .x = @intCast(src_x), .y = @intCast(src_y), .z = 0 },
                .{ .x = @intCast(src_x + copy_w), .y = @intCast(src_y + copy_h), .z = 1 },
            },
            .dstSubresource = .{ .aspectMask = vk.ImageAspectFlags.COLOR, .mipLevel = dst_mip, .baseArrayLayer = dst_slice, .layerCount = 1 },
            .dstOffsets = .{
                .{ .x = @intCast(dst_x), .y = @intCast(dst_y), .z = 0 },
                .{ .x = @intCast(dst_x + copy_w), .y = @intCast(dst_y + copy_h), .z = 1 },
            },
        }};
        cmd_blit(self.frame_cmd, src.vk_image, src_blit_layout, dst.vk_image, dst_blit_layout, 1, &region, 0);
        src.vk_layout = src_blit_layout;
        dst.vk_layout = dst_blit_layout;
        dst.pending_clear = false;
        dst.has_contents = true;
        dst.gpu_dirty = false;
        dst.cpu_stale = true;
        return true;
    }

    pub const BackbufferProbeStats = struct {
        width: u32 = 0,
        height: u32 = 0,
        sampled_pixels: u32 = 0,
        mean_luma: u32 = 0,
        nonblack_pct: u32 = 0,
        bright_pct: u32 = 0,
        color_buckets: u32 = 0,
    };

    pub const PixelFormatClass = enum {
        rgba8,
        bgra8,
        r10g10b10a2,
    };

    inline fn decodePixelRgb8(data: []const u8, off: usize, fmt_class: PixelFormatClass) [3]u8 {
        return switch (fmt_class) {
            .rgba8 => .{ data[off + 0], data[off + 1], data[off + 2] },
            .bgra8 => .{ data[off + 2], data[off + 1], data[off + 0] },
            .r10g10b10a2 => blk: {
                const w = std.mem.readInt(u32, data[off..][0..4], .little);
                const r10: u32 = w & 0x3FF;
                const g10: u32 = (w >> 10) & 0x3FF;
                const b10: u32 = (w >> 20) & 0x3FF;
                break :blk .{ @intCast(r10 >> 2), @intCast(g10 >> 2), @intCast(b10 >> 2) };
            },
        };
    }

    pub fn classifyBackbufferFormat(fmt: dxgi.DXGI_FORMAT) PixelFormatClass {
        return switch (fmt) {
            .B8G8R8A8_UNORM, .B8G8R8A8_UNORM_SRGB, .B8G8R8A8_TYPELESS => .bgra8,
            .R10G10B10A2_UNORM, .R10G10B10A2_TYPELESS => .r10g10b10a2,
            else => .rgba8,
        };
    }

    /// Computes luminance, non-black coverage, and quantized RGB bucket diversity from an RGBA8/BGRA8/R10G10B10A2 buffer.
    pub fn analyzeBackbufferPixels(
        data: []const u8,
        width: u32,
        height: u32,
        row_pitch: usize,
        fmt_class: PixelFormatClass,
    ) BackbufferProbeStats {
        var st = BackbufferProbeStats{ .width = width, .height = height };
        if (width == 0 or height == 0 or row_pitch < @as(usize, width) * 4 or data.len < row_pitch * height) return st;
        const step_x: u32 = @max(width / 160, 1);
        const step_y: u32 = @max(height / 90, 1);
        var sum_luma: u64 = 0;
        var nonblack: u32 = 0;
        var bright: u32 = 0;
        var buckets: [512]u8 = @splat(0);
        var unique_buckets: u32 = 0;
        var y: u32 = 0;
        while (y < height) : (y += step_y) {
            const row = @as(usize, y) * row_pitch;
            var x: u32 = 0;
            while (x < width) : (x += step_x) {
                const off = row + @as(usize, x) * 4;
                const rgb = decodePixelRgb8(data, off, fmt_class);
                const r: u32 = rgb[0];
                const g: u32 = rgb[1];
                const b: u32 = rgb[2];
                const luma: u32 = (r * 77 + g * 150 + b * 29) >> 8;
                sum_luma += luma;
                if (r > 8 or g > 8 or b > 8) nonblack += 1;
                if (luma >= 40) bright += 1;
                const bidx: usize = ((r >> 5) << 6) | ((g >> 5) << 3) | (b >> 5);
                if (buckets[bidx] == 0) {
                    buckets[bidx] = 1;
                    unique_buckets += 1;
                }
                st.sampled_pixels += 1;
            }
        }
        if (st.sampled_pixels > 0) {
            st.mean_luma = @intCast(sum_luma / st.sampled_pixels);
            st.nonblack_pct = (nonblack * 100) / st.sampled_pixels;
            st.bright_pct = (bright * 100) / st.sampled_pixels;
            st.color_buckets = unique_buckets;
        }
        return st;
    }

    /// Opt-in Tier-1 frame regression probe (only invoked when BITTERS_REGRESS_PROBE=1 or BITTERS_DUMP_PPM is set).
    pub fn probeBackbufferStats(self: *GpuDevice, bb: *res.Texture2D, frame_num: u64, frame_draws: u64) void {
        self.readbackTextureToCpu(bb);
        const fmt_class = classifyBackbufferFormat(bb.desc.Format);
        const st = analyzeBackbufferPixels(bb.slice(), bb.desc.Width, bb.desc.Height, bb.row_pitch, fmt_class);
        trace.logAlways(
            "bitters-frame-probe #{d}: {d}x{d} fmt={d} mean_luma={d} nonblack_pct={d} bright_pct={d} buckets={d} frame_draws={d} pass_begins={d} pass_reuses={d}\n",
            .{
                frame_num,
                bb.desc.Width,
                bb.desc.Height,
                @intFromEnum(bb.desc.Format),
                st.mean_luma,
                st.nonblack_pct,
                st.bright_pct,
                st.color_buckets,
                frame_draws,
                self.render_pass_begins,
                self.render_pass_reuses,
            },
        );
        if (trace.dumpPpmPath()) |ppm_path| {
            const w = bb.desc.Width;
            const h = bb.desc.Height;
            if (w > 0 and h > 0 and bb.row_pitch >= @as(usize, w) * 4 and bb.slice().len >= bb.row_pitch * h) {
                const dw: u32 = @max(w / 2, 1);
                const dh: u32 = @max(h / 2, 1);
                const rgb_len: usize = @as(usize, dw) * @as(usize, dh) * 3;
                const rgb = std.heap.page_allocator.alloc(u8, rgb_len) catch return;
                defer std.heap.page_allocator.free(rgb);
                const src = bb.slice();
                var out_i: usize = 0;
                for (0..dh) |dy| {
                    const sy = @min(dy * 2, h - 1);
                    const row = sy * bb.row_pitch;
                    for (0..dw) |dx| {
                        const sx = @min(dx * 2, w - 1);
                        const off = row + sx * 4;
                        const px = decodePixelRgb8(src, off, fmt_class);
                        rgb[out_i + 0] = px[0];
                        rgb[out_i + 1] = px[1];
                        rgb[out_i + 2] = px[2];
                        out_i += 3;
                    }
                }
                var hdr_buf: [64]u8 = undefined;
                const hdr = std.fmt.bufPrint(&hdr_buf, "P6\n{d} {d}\n255\n", .{ dw, dh }) catch return;
                trace.writeFileBytes(ppm_path.ptr, hdr, rgb);
            }
        }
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

        const is_d = (tex.desc.BindFlags & 0x40) != 0 or isStencilFormat(tex.desc.Format) or
            tex.desc.Format == .D32_FLOAT or tex.desc.Format == .D16_UNORM;
        const fb_bytes: u64 = if (is_d)
            @as(u64, tex.desc.Width) * tex.desc.Height * 4
        else
            @as(u64, tex.row_pitch) * tex.desc.Height;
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
        const trans_aspect: u32 = if (tex.has_stencil)
            (vk.ImageAspectFlags.DEPTH | vk.ImageAspectFlags.STENCIL)
        else if (is_d)
            vk.ImageAspectFlags.DEPTH
        else
            vk.ImageAspectFlags.COLOR;
        const copy_aspect: u32 = if (is_d) vk.ImageAspectFlags.DEPTH else vk.ImageAspectFlags.COLOR;
        _ = self.frame_tracker.transitionImage(tex.vk_image, trans_aspect, .{
            .layout = .transfer_src_optimal,
            .stage = vk.PipelineStageFlags2.COPY,
            .access = vk.AccessFlags2.TRANSFER_READ,
            .is_write = false,
        }) catch {};
        self.frame_tracker.flush(self.frame_cmd, cmd_barrier2);

        const copy_region = [_]vk.BufferImageCopy{.{
            .imageSubresource = .{ .aspectMask = copy_aspect, .mipLevel = 0, .baseArrayLayer = 0, .layerCount = 1 },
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

    pub fn readbackTexture3DToCpu(self: *GpuDevice, tex: *res.Texture3D) void {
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
        const fb_bytes: u64 = @as(u64, tex.depth_pitch) * tex.desc.Depth;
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

        _ = self.frame_tracker.transitionImage(tex.vk_image, vk.ImageAspectFlags.COLOR, .{
            .layout = .transfer_src_optimal,
            .stage = vk.PipelineStageFlags2.COPY,
            .access = vk.AccessFlags2.TRANSFER_READ,
            .is_write = false,
        }) catch {};
        self.frame_tracker.flush(self.frame_cmd, cmd_barrier2);

        const copy_region = [_]vk.BufferImageCopy{.{
            .imageSubresource = .{ .aspectMask = vk.ImageAspectFlags.COLOR, .mipLevel = 0, .baseArrayLayer = 0, .layerCount = 1 },
            .imageExtent = .{ .width = tex.desc.Width, .height = tex.desc.Height, .depth = tex.desc.Depth },
        }};
        cmd_copy_i2b(self.frame_cmd, tex.vk_image, .transfer_src_optimal, rb_buf.buf, 1, &copy_region);
        tex.vk_layout = .transfer_src_optimal;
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

    /// Records an asynchronous GPU->host-cached staging copy into the active command buffer
    /// without calling flushFrame() mid-frame.
    pub fn recordStagingReadback(
        self: *GpuDevice,
        dst_staging: *res.Texture2D,
        src: *res.Texture2D,
        src_x: u32,
        src_y: u32,
        copy_w: u32,
        copy_h: u32,
    ) bool {
        return self.recordStagingReadbackSubresource(dst_staging, src, 0, 0, src_x, src_y, copy_w, copy_h);
    }

    pub fn recordStagingReadbackSubresource(
        self: *GpuDevice,
        dst_staging: *res.Texture2D,
        src: *res.Texture2D,
        src_mip: u32,
        src_slice: u32,
        src_x: u32,
        src_y: u32,
        copy_w: u32,
        copy_h: u32,
    ) bool {
        if (copy_w == 0 or copy_h == 0) return false;
        const cmd_copy_i2b = self.loader.vkCmdCopyImageToBuffer orelse return false;
        const cmd_barrier2 = self.loader.vkCmdPipelineBarrier2 orelse return false;
        if (src.pending_clear) {
            if (src.desc.Format == .R8G8B8A8_UNORM or src.desc.Format == .R8G8B8A8_UNORM_SRGB or src.desc.Format == .R8G8B8A8_TYPELESS or
                src.desc.Format == .B8G8R8A8_UNORM or src.desc.Format == .B8G8R8A8_UNORM_SRGB or src.desc.Format == .B8G8R8A8_TYPELESS)
            {
                const r: u8 = @intFromFloat(std.math.clamp(src.clear_color[0], 0.0, 1.0) * 255.0);
                const g: u8 = @intFromFloat(std.math.clamp(src.clear_color[1], 0.0, 1.0) * 255.0);
                const b: u8 = @intFromFloat(std.math.clamp(src.clear_color[2], 0.0, 1.0) * 255.0);
                const a: u8 = @intFromFloat(std.math.clamp(src.clear_color[3], 0.0, 1.0) * 255.0);
                const is_bgra = src.desc.Format == .B8G8R8A8_UNORM or src.desc.Format == .B8G8R8A8_UNORM_SRGB or src.desc.Format == .B8G8R8A8_TYPELESS;
                const px: [4]u8 = if (is_bgra) .{ b, g, r, a } else .{ r, g, b, a };
                const buf = dst_staging.slice();
                var i: usize = 0;
                while (i + 4 <= buf.len) : (i += 4) buf[i..][0..4].* = px;
            }
            dst_staging.rb_pending = false;
            dst_staging.cpu_stale = false;
            dst_staging.has_contents = true;
            return true;
        }
        if (src.vk_image == vk.NULL_HANDLE) return false;

        const layout = d3d.formatRowPitchAndRows(dst_staging.desc.Format, copy_w, copy_h);
        const fb_bytes: u64 = @max(@as(u64, layout.row_pitch) * layout.row_count, 4);
        if (dst_staging.rb_buf == vk.NULL_HANDLE or dst_staging.rb_bytes < fb_bytes) {
            if (dst_staging.rb_buf != vk.NULL_HANDLE) {
                while (self.retired_lock.cmpxchgWeak(0, 1, .acquire, .monotonic) != null) std.atomic.spinLoopHint();
                self.retired_buffers.append(std.heap.page_allocator, .{
                    .buf = dst_staging.rb_buf,
                    .mem = dst_staging.rb_mem,
                    .was_mapped = (dst_staging.rb_mapped != null and dst_staging.rb_chunk_id == 0),
                    .last_use_epoch = dst_staging.rb_epoch,
                    .sub_alloc = .{
                        .chunk_id = dst_staging.rb_chunk_id,
                        .memory = dst_staging.rb_mem,
                        .offset = dst_staging.rb_alloc_offset,
                        .size = dst_staging.rb_alloc_size,
                        .domain = .host_cached_readback,
                    },
                }) catch {};
                self.retired_lock.store(0, .release);
                dst_staging.rb_buf = vk.NULL_HANDLE;
                dst_staging.rb_mem = vk.NULL_HANDLE;
                dst_staging.rb_mapped = null;
                dst_staging.rb_chunk_id = 0;
                dst_staging.rb_alloc_offset = 0;
                dst_staging.rb_alloc_size = 0;
            }
            const rb_buf = self.createHostBufferInDomain(.host_cached_readback, vk.BufferUsageFlags.TRANSFER_DST, null, fb_bytes) catch return false;
            dst_staging.rb_buf = rb_buf.buf;
            dst_staging.rb_mem = rb_buf.mem;
            dst_staging.rb_mapped = rb_buf.mapped;
            dst_staging.rb_bytes = fb_bytes;
            dst_staging.rb_chunk_id = rb_buf.sub_alloc.chunk_id;
            dst_staging.rb_alloc_offset = rb_buf.sub_alloc.offset;
            dst_staging.rb_alloc_size = rb_buf.sub_alloc.size;
            dst_staging.owner_gpu_id = self.gpu_id;
        }

        self.ensureFrameActive() catch return false;
        self.endActiveRendering();

        const is_d = (src.desc.BindFlags & 0x40) != 0 or isStencilFormat(src.desc.Format) or
            src.desc.Format == .D32_FLOAT or src.desc.Format == .D16_UNORM;
        const aspect: u32 = if (is_d) vk.ImageAspectFlags.DEPTH else vk.ImageAspectFlags.COLOR;
        _ = self.frame_tracker.transitionImage(src.vk_image, aspect, .{
            .layout = .transfer_src_optimal,
            .stage = vk.PipelineStageFlags2.COPY,
            .access = vk.AccessFlags2.TRANSFER_READ,
            .is_write = false,
        }) catch return false;
        _ = self.frame_tracker.accessBuffer(dst_staging.rb_buf, .{
            .stage = vk.PipelineStageFlags2.COPY,
            .access = vk.AccessFlags2.TRANSFER_WRITE,
            .is_write = true,
        }) catch return false;
        self.frame_tracker.flush(self.frame_cmd, cmd_barrier2);

        const copy_region = [_]vk.BufferImageCopy{.{
            .imageSubresource = .{ .aspectMask = aspect, .mipLevel = src_mip, .baseArrayLayer = src_slice, .layerCount = 1 },
            .imageOffset = .{ .x = @intCast(src_x), .y = @intCast(src_y), .z = 0 },
            .imageExtent = .{ .width = copy_w, .height = copy_h, .depth = 1 },
        }};
        cmd_copy_i2b(self.frame_cmd, src.vk_image, .transfer_src_optimal, dst_staging.rb_buf, 1, &copy_region);
        src.vk_layout = .transfer_src_optimal;
        dst_staging.rb_pending = true;
        dst_staging.rb_epoch = self.submit_epoch;
        dst_staging.rb_copy_pitch = @intCast(layout.row_pitch);
        dst_staging.rb_copy_rows = @intCast(layout.row_count);
        dst_staging.cpu_stale = false;
        dst_staging.has_contents = true;
        return true;
    }

    /// Completes a queued async staging readback; returns false only when `do_not_wait` is set
    /// and the GPU copy epoch has not yet retired.
    pub fn finishStagingReadback(self: *GpuDevice, tex: *res.Texture2D, do_not_wait: bool) bool {
        if (!tex.rb_pending) return true;
        self.pollCompletedSlots();

        if (tex.rb_epoch == self.submit_epoch) {
            if (do_not_wait) {
                // Submit the active batch asynchronously so polling Map(DO_NOT_WAIT) loops
                // before Present() make forward progress instead of livelocking forever.
                self.submitFrameAsync();
                self.pollCompletedSlots();
                if (tex.rb_epoch >= self.oldestActiveEpoch()) return false;
            } else {
                self.flushFrame();
            }
        } else if (tex.rb_epoch >= self.oldestActiveEpoch()) {
            if (do_not_wait) return false;
            for (0..FRAMES_IN_FLIGHT) |si| {
                const slot = &self.slots[si];
                if (slot.submitted and slot.epoch == tex.rb_epoch) {
                    self.waitSlot(si);
                    break;
                }
            }
            if (tex.rb_epoch >= self.oldestActiveEpoch()) {
                self.waitAllSubmittedFrames();
            }
        }

        const dst = tex.slice();
        const src_pitch: usize = if (tex.rb_copy_pitch > 0) tex.rb_copy_pitch else tex.row_pitch;
        const src_rows: usize = if (tex.rb_copy_rows > 0) tex.rb_copy_rows else (if (tex.row_pitch > 0) dst.len / tex.row_pitch else 0);
        const total_src_bytes = @min(@as(usize, @intCast(tex.rb_bytes)), src_pitch * src_rows);
        if (total_src_bytes > 0 and tex.rb_buf != vk.NULL_HANDLE) {
            if (tex.rb_mapped) |mapped_ptr| {
                const src: [*]const u8 = @ptrCast(mapped_ptr);
                copyReadbackRows(dst, tex.row_pitch, src, src_pitch, src_rows, total_src_bytes);
            } else if (self.loader.vkMapMemory) |map_mem| {
                var mapped: ?*anyopaque = null;
                if (map_mem(self.dev, tex.rb_mem, 0, tex.rb_bytes, 0, &mapped) == .success and mapped != null) {
                    const src: [*]const u8 = @ptrCast(mapped.?);
                    copyReadbackRows(dst, tex.row_pitch, src, src_pitch, src_rows, total_src_bytes);
                    if (self.loader.vkUnmapMemory) |um| um(self.dev, tex.rb_mem);
                }
            }
        }
        tex.rb_pending = false;
        tex.cpu_stale = false;
        return true;
    }

    fn copyReadbackRows(dst: []u8, dst_pitch: usize, src: [*]const u8, src_pitch: usize, rows: usize, total_src_bytes: usize) void {
        if (dst_pitch == src_pitch or dst_pitch == 0 or src_pitch == 0) {
            const n = @min(dst.len, total_src_bytes);
            if (n > 0) @memcpy(dst[0..n], src[0..n]);
            return;
        }
        const row_bytes = @min(dst_pitch, src_pitch);
        for (0..rows) |y| {
            const s_off = y * src_pitch;
            const d_off = y * dst_pitch;
            if (s_off + row_bytes > total_src_bytes or d_off + row_bytes > dst.len) break;
            @memcpy(dst[d_off..][0..row_bytes], src[s_off..][0..row_bytes]);
        }
    }

    /// Records a draw call into the active frame command buffer using cached pipelines & persistent GPU resources.
    pub fn recordDraw(self: *GpuDevice, state: *const DrawState) !void {
        const ref = DrawStateRef{
            .indexed = state.indexed,
            .count = state.count,
            .instance_count = state.instance_count,
            .start = state.start,
            .base_vertex = state.base_vertex,
            .first_instance = state.first_instance,
            .topology = state.topology,
            .vs = state.vs,
            .gs = state.gs,
            .ps = state.ps,
            .il = state.il,
            .vbs = &state.vbs,
            .vb_strides = &state.vb_strides,
            .vb_offsets = &state.vb_offsets,
            .ib = state.ib,
            .ib_format = state.ib_format,
            .ib_offset = state.ib_offset,
            .vs_cbs = &state.vs_cbs,
            .vs_cb_offsets = &state.vs_cb_offsets,
            .vs_cb_ranges = &state.vs_cb_ranges,
            .gs_cbs = &state.gs_cbs,
            .gs_cb_offsets = &state.gs_cb_offsets,
            .gs_cb_ranges = &state.gs_cb_ranges,
            .ps_cbs = &state.ps_cbs,
            .ps_cb_offsets = &state.ps_cb_offsets,
            .ps_cb_ranges = &state.ps_cb_ranges,
            .vs_srvs = &state.vs_srvs,
            .vs_samplers = &state.vs_samplers,
            .gs_srvs = &state.gs_srvs,
            .gs_samplers = &state.gs_samplers,
            .ps_srvs = &state.ps_srvs,
            .ps_samplers = &state.ps_samplers,
            .om_uavs = &state.om_uavs,
            .vs_cb_mask = state.vs_cb_mask,
            .gs_cb_mask = state.gs_cb_mask,
            .ps_cb_mask = state.ps_cb_mask,
            .vs_srv_mask = state.vs_srv_mask,
            .gs_srv_mask = state.gs_srv_mask,
            .ps_srv_mask = state.ps_srv_mask,
            .vs_samp_mask = state.vs_samp_mask,
            .gs_samp_mask = state.gs_samp_mask,
            .ps_samp_mask = state.ps_samp_mask,
            .om_uav_mask = state.om_uav_mask,
            .has_slot_masks = state.has_slot_masks,
            .rtv_count = state.rtv_count,
            .rtv_texs = &state.rtv_texs,
            .rtv_tex3ds = &state.rtv_tex3ds,
            .rtv_views = &state.rtv_views,
            .dsv_tex = state.dsv_tex,
            .dsv_view = state.dsv_view,
            .indirect_buf = state.indirect_buf,
            .indirect_offset = state.indirect_offset,
            .rasterizer = state.rasterizer,
            .depth_stencil = state.depth_stencil,
            .stencil_ref = state.stencil_ref,
            .blend = state.blend,
            .blend_factor = state.blend_factor,
            .viewport = state.viewport,
            .scissor = state.scissor,
        };
        return self.recordDrawRef(&ref);
    }

    pub fn recordDrawRef(self: *GpuDevice, state: *const DrawStateRef) !void {
        if (state.indirect_buf == null and (state.count == 0 or state.instance_count == 0)) return;
        const rtv_count: u32 = @min(state.rtv_count, MAX_BOUND_RTVS);
        var width: u32 = 0;
        var height: u32 = 0;
        var render_layers: u32 = 1;
        for (0..rtv_count) |i| {
            if (state.rtv_texs[i]) |rt2| {
                const base_mip: u32 = if (state.rtv_views[i]) |v| @min(v.rtv_desc.u0, @max(rt2.desc.MipLevels, 1) - 1) else 0;
                width = res.mipDim(rt2.desc.Width, base_mip);
                height = res.mipDim(rt2.desc.Height, base_mip);
                if (state.rtv_views[i]) |v| {
                    if (v.rtv_desc.ViewDimension == 5) {
                        const rem = @max(rt2.desc.ArraySize, 1) -| v.rtv_desc.u1;
                        render_layers = if (v.rtv_desc.u2 == 0 or v.rtv_desc.u2 == 0xFFFF_FFFF) @max(rem, 1) else @max(@min(v.rtv_desc.u2, rem), 1);
                    }
                }
                break;
            } else if (state.rtv_tex3ds[i]) |rt3| {
                const base_mip: u32 = if (state.rtv_views[i]) |v| @min(v.rtv_desc.u0, @max(rt3.desc.MipLevels, 1) - 1) else 0;
                width = res.mipDim(rt3.desc.Width, base_mip);
                height = res.mipDim(rt3.desc.Height, base_mip);
                const mip_depth = res.mipDim(rt3.desc.Depth, base_mip);
                if (state.rtv_views[i]) |v| {
                    const first_w = @min(v.rtv_desc.u1, mip_depth - 1);
                    const rem = mip_depth - first_w;
                    render_layers = if (v.rtv_desc.u2 == 0 or v.rtv_desc.u2 == 0xFFFF_FFFF) @max(rem, 1) else @max(@min(v.rtv_desc.u2, rem), 1);
                } else {
                    render_layers = @max(mip_depth, 1);
                }
                break;
            }
        }
        if (width == 0 or height == 0) {
            if (state.dsv_tex) |dt| {
                const base_mip: u32 = if (state.dsv_view) |v| @min(v.dsv_desc.u0, @max(dt.desc.MipLevels, 1) - 1) else 0;
                width = res.mipDim(dt.desc.Width, base_mip);
                height = res.mipDim(dt.desc.Height, base_mip);
                if (state.dsv_view) |v| {
                    if (v.dsv_desc.ViewDimension == 4) { // D3D11_DSV_DIMENSION_TEXTURE2DARRAY (e.g. cubemap shadows)
                        const rem = @max(dt.desc.ArraySize, 1) -| v.dsv_desc.u1;
                        render_layers = if (v.dsv_desc.u2 == 0 or v.dsv_desc.u2 == 0xFFFF_FFFF) @max(rem, 1) else @max(@min(v.dsv_desc.u2, rem), 1);
                    } else if (v.dsv_desc.ViewDimension == 6) { // D3D11_DSV_DIMENSION_TEXTURE2DMSARRAY
                        const rem = @max(dt.desc.ArraySize, 1) -| v.dsv_desc.u0;
                        render_layers = if (v.dsv_desc.u1 == 0 or v.dsv_desc.u1 == 0xFFFF_FFFF) @max(rem, 1) else @max(@min(v.dsv_desc.u1, rem), 1);
                    }
                }
            } else if (state.om_uav_mask != 0) {
                if (state.viewport) |vp| {
                    width = @max(@as(u32, @intFromFloat(@max(vp.Width, 1.0))), 1);
                    height = @max(@as(u32, @intFromFloat(@max(vp.Height, 1.0))), 1);
                } else {
                    width = 1;
                    height = 1;
                }
            }
        }
        if (width == 0 or height == 0) return;

        const cur_s = &self.slots[self.cur_slot];
        if (self.pending_draws >= MAX_DRAWS_PER_BATCH or
            cur_s.desc_sets_used >= DESCRIPTOR_POOL_MAX_SETS - 16 or
            (cur_s.ring_size > DYNAMIC_RING_HEADROOM and cur_s.ring_size - cur_s.ring_offset < DYNAMIC_RING_HEADROOM))
        {
            self.submitFrameAsync();
        }

        const create_dsl = self.loader.vkCreateDescriptorSetLayout orelse return error.MissingVulkanFn;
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
        const gs_mod: vk.ShaderModule = if (state.gs) |gs| (if (gs.spirvWords().len > 0) try self.ensureShaderModule(gs) else vk.NULL_HANDLE) else vk.NULL_HANDLE;
        const ps_mod: vk.ShaderModule = if (state.ps) |ps| try self.ensureShaderModule(ps) else vk.NULL_HANDLE;

        const prof_on = trace.profileEnabled();
        const t_draw0 = if (prof_on) trace.nowTicks() else 0;
        defer if (prof_on) {
            self.prof_draw_ticks += trace.nowTicks() - t_draw0;
        };

        try self.ensureFrameActive();
        try self.ensureDummyResources();

        // 1. Sync persistent or dynamic ring vertex & index buffers.
        var bound_vb_handles: [MAX_BOUND_VBS]vk.Buffer = @splat(vk.NULL_HANDLE);
        var bound_vb_offs: [MAX_BOUND_VBS]u64 = @splat(0);
        var max_vb_slot: u32 = 0;
        for (0..MAX_BOUND_VBS) |s| {
            if (state.vbs[s]) |vb| {
                const resolved = try self.resolveBufferForDraw(vb);
                if (try self.frame_tracker.accessBuffer(resolved.buffer, .{
                    .stage = vk.PipelineStageFlags2.VERTEX_INPUT,
                    .access = vk.AccessFlags2.VERTEX_ATTRIBUTE_READ,
                    .is_write = false,
                })) {
                    self.endActiveRendering();
                }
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
            if (try self.frame_tracker.accessBuffer(resolved.buffer, .{
                .stage = vk.PipelineStageFlags2.VERTEX_INPUT,
                .access = vk.AccessFlags2.INDEX_READ,
                .is_write = false,
            })) {
                self.endActiveRendering();
            }
            vk_ib = resolved.buffer;
            vk_ib_offset = resolved.base_offset + state.ib_offset;
        }

        var resolved_indirect: ?ResolvedBuffer = null;
        if (state.indirect_buf) |ind_buf| {
            const resolved = try self.resolveBufferForDraw(ind_buf);
            if (try self.frame_tracker.accessBuffer(resolved.buffer, .{
                .stage = vk.PipelineStageFlags2.DRAW_INDIRECT,
                .access = vk.AccessFlags2.INDIRECT_COMMAND_READ,
                .is_write = false,
            })) {
                self.endActiveRendering();
            }
            resolved_indirect = resolved;
        }

        // 2. Sync VS, optional GS, and PS descriptors strictly from compiled shader reflection
        //    so every declared SPIR-V binding is guaranteed present with matching type/view and
        //    unbound or mismatched D3D11 slots cleanly fall back to zeroed dummy resources.
        var dsl_count: u32 = 0;
        var write_count: u32 = 0;
        var buf_count: u32 = 0;
        var img_count: u32 = 0;
        var texel_count: u32 = 0;
        var desc_hash: u64 = 0x9E37_79B9_7F4A_7C15;
        var rtv_is_srv: [MAX_BOUND_RTVS]bool = @splat(false);
        var dsv_is_srv: bool = false;

        const desc_out = StageDescOut{
            .dsl_bindings = &self.draw_dsl_bindings,
            .dsl_count = &dsl_count,
            .writes = &self.draw_writes,
            .write_count = &write_count,
            .buf_infos = &self.draw_buf_infos,
            .buf_count = &buf_count,
            .img_infos = &self.draw_img_infos,
            .img_count = &img_count,
            .texel_views = &self.draw_texel_views,
            .texel_count = &texel_count,
            .desc_hash = &desc_hash,
        };
        const t_bind0 = if (prof_on) trace.nowTicks() else 0;
        try self.bindReflectedStage(
            state.vs,
            vk.ShaderStageFlags.VERTEX,
            vk.PipelineStageFlags2.VERTEX_SHADER,
            state.vs_cbs,
            state.vs_cb_offsets,
            state.vs_cb_ranges,
            state.vs_srvs,
            state.vs_samplers,
            null,
            rtv_count,
            state.rtv_texs,
            state.dsv_tex,
            &rtv_is_srv,
            &dsv_is_srv,
            desc_out,
        );
        if (state.gs) |gs| {
            if (gs_mod != vk.NULL_HANDLE) {
                try self.bindReflectedStage(
                    gs,
                    vk.ShaderStageFlags.GEOMETRY,
                    vk.PipelineStageFlags2.GEOMETRY_SHADER,
                    state.gs_cbs,
                    state.gs_cb_offsets,
                    state.gs_cb_ranges,
                    state.gs_srvs,
                    state.gs_samplers,
                    null,
                    rtv_count,
                    state.rtv_texs,
                    state.dsv_tex,
                    &rtv_is_srv,
                    &dsv_is_srv,
                    desc_out,
                );
            }
        }
        if (state.ps) |ps| {
            try self.bindReflectedStage(
                ps,
                vk.ShaderStageFlags.FRAGMENT,
                vk.PipelineStageFlags2.FRAGMENT_SHADER,
                state.ps_cbs,
                state.ps_cb_offsets,
                state.ps_cb_ranges,
                state.ps_srvs,
                state.ps_samplers,
                state.om_uavs,
                rtv_count,
                state.rtv_texs,
                state.dsv_tex,
                &rtv_is_srv,
                &dsv_is_srv,
                desc_out,
            );
        }
        if (prof_on) self.prof_bind_ticks += trace.nowTicks() - t_bind0;

        // 3. Ensure persistent RTV color images (+ optional DSV depth/stencil image) exist in VRAM
        //    and determine whether the active dynamic rendering pass can be coalesced across draws.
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
            } else if (state.rtv_tex3ds[i]) |rt3| {
                try self.ensurePersistentTexture3D(rt3);
                const rt3_iv = self.ensureViewImageView3D(state.rtv_views[i], rt3);
                color_fmts[i] = rt3_iv.fmt;
                color_views[i] = rt3_iv.view;
                color_images[i] = rt3.vk_image;
            }
        }

        const has_depth = state.dsv_tex != null;
        var has_stencil = false;
        var depth_fmt: vk.Format = .undefined;
        var dsv_view: vk.ImageView = vk.NULL_HANDLE;
        var dsv_image: vk.Image = vk.NULL_HANDLE;
        if (state.dsv_tex) |dtex| {
            try self.ensurePersistentImage(dtex, true, false);
            const dv = self.ensureViewImageView(state.dsv_view, dtex, true);
            has_stencil = dtex.has_stencil;
            depth_fmt = dtex.vk_fmt;
            dsv_view = dv.view;
            dsv_image = dtex.vk_image;
        }

        var can_reuse_pass = self.rendering_active and
            !self.frame_tracker.hasPending() and
            self.active_rtv_count == rtv_count and
            self.active_render_w == width and
            self.active_render_h == height and
            self.active_render_layers == render_layers and
            self.active_has_stencil == has_stencil and
            self.active_dsv_view == dsv_view;
        if (can_reuse_pass) {
            for (0..rtv_count) |i| {
                if (self.active_rtv_views[i] != color_views[i]) {
                    can_reuse_pass = false;
                    break;
                }
                const want_rt_layout: vk.ImageLayout = if (rtv_is_srv[i]) .general else .color_attachment_optimal;
                if (state.rtv_texs[i]) |rt_tex| {
                    if (rt_tex.pending_clear or
                        (rt_tex.gpu_dirty and rt_tex.has_contents) or
                        rt_tex.vk_layout != want_rt_layout)
                    {
                        can_reuse_pass = false;
                        break;
                    }
                } else if (state.rtv_tex3ds[i]) |rt3| {
                    if ((rt3.gpu_dirty and rt3.has_contents) or rt3.vk_layout != want_rt_layout) {
                        can_reuse_pass = false;
                        break;
                    }
                }
            }
        }
        const dsv_ro_stencil = if (state.dsv_view) |dv| (dv.dsv_desc.Flags & 2) != 0 else false;
        const ds_writes_stencil = has_stencil and !dsv_ro_stencil and
            (if (state.depth_stencil) |d| (d.depth_stencil_desc.StencilEnable != 0 and d.depth_stencil_desc.StencilWriteMask != 0) else false);
        const cur_dsv_is_write = has_depth and (!dsv_is_srv or ds_writes_stencil);
        if (can_reuse_pass) {
            if (state.dsv_tex) |dtex| {
                const want_d_layout: vk.ImageLayout = if (dsv_is_srv) .general else .depth_stencil_attachment_optimal;
                if (dtex.pending_clear or dtex.pending_stencil_clear or dtex.vk_layout != want_d_layout or (cur_dsv_is_write and !self.active_dsv_is_write)) {
                    can_reuse_pass = false;
                }
            }
        }

        if (!can_reuse_pass) {
            self.endActiveRendering();
            for (0..rtv_count) |i| {
                const rt_layout: vk.ImageLayout = if (rtv_is_srv[i]) .general else .color_attachment_optimal;
                if (state.rtv_texs[i]) |rt_tex| {
                    if (!rt_tex.pending_clear and rt_tex.gpu_dirty and rt_tex.has_contents) {
                        try self.uploadTextureData(rt_tex);
                    }
                    _ = try self.frame_tracker.transitionImage(rt_tex.vk_image, vk.ImageAspectFlags.COLOR, .{
                        .layout = rt_layout,
                        .stage = vk.PipelineStageFlags2.COLOR_ATTACHMENT_OUTPUT | (if (rtv_is_srv[i]) vk.PipelineStageFlags2.FRAGMENT_SHADER else 0),
                        .access = vk.AccessFlags2.COLOR_ATTACHMENT_WRITE | vk.AccessFlags2.COLOR_ATTACHMENT_READ | (if (rtv_is_srv[i]) vk.AccessFlags2.SHADER_SAMPLED_READ else 0),
                        .is_write = true,
                    });
                } else if (state.rtv_tex3ds[i]) |rt3| {
                    if (rt3.gpu_dirty and rt3.has_contents) {
                        try self.uploadTexture3DData(rt3);
                    }
                    _ = try self.frame_tracker.transitionImage(rt3.vk_image, vk.ImageAspectFlags.COLOR, .{
                        .layout = rt_layout,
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
                const d_layout: vk.ImageLayout = if (dsv_is_srv) .general else .depth_stencil_attachment_optimal;
                _ = try self.frame_tracker.transitionImage(dtex.vk_image, d_aspect, .{
                    .layout = d_layout,
                    .stage = vk.PipelineStageFlags2.EARLY_FRAGMENT_TESTS | vk.PipelineStageFlags2.LATE_FRAGMENT_TESTS | (if (dsv_is_srv) vk.PipelineStageFlags2.FRAGMENT_SHADER else 0),
                    .access = (if (cur_dsv_is_write) vk.AccessFlags2.DEPTH_STENCIL_ATTACHMENT_WRITE else 0) | vk.AccessFlags2.DEPTH_STENCIL_ATTACHMENT_READ | (if (dsv_is_srv) vk.AccessFlags2.SHADER_SAMPLED_READ else 0),
                    .is_write = cur_dsv_is_write,
                });
            }
            self.frame_tracker.flush(self.frame_cmd, cmd_barrier2);
        }

        const use_dyn_blend = self.loader.vkCmdSetBlendConstants != null;
        const use_dyn_stencil = self.loader.vkCmdSetStencilReference != null;
        const static_stencil_ref: ?u32 = if (!use_dyn_stencil and has_stencil) state.stencil_ref else null;

        // 4. Lookup or build cached VkPipeline + VkPipelineLayout + VkDescriptorSetLayout!
        const pkey = computePipelineKey(state, color_fmts[0..rtv_count], depth_fmt, has_stencil, @truncate(desc_hash), @truncate(desc_hash >> 32), dsl_count, 0, static_stencil_ref, 0);
        const cached: CachedPipeline = if (self.pipeline_cache.get(pkey)) |hit| blk: {
            self.pipeline_cache_hits += 1;
            break :blk hit;
        } else blk: {
            self.pipeline_cache_misses += 1;

            var dsl: vk.DescriptorSetLayout = vk.NULL_HANDLE;
            if (dsl_count > 0) {
                const dsl_ci = vk.DescriptorSetLayoutCreateInfo{
                    .bindingCount = dsl_count,
                    .pBindings = &self.draw_dsl_bindings,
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
            var v_attrs: [32]vk.VertexInputAttributeDescription = undefined;
            var v_attr_count: u32 = 0;

            if (state.il) |il| {
                const n = @min(il.element_count, 32);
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
                        const eff_stride: u32 = if (elem.instance_step == 1 and elem.step_rate == 0) 0 else state.vb_strides[slot];
                        v_bindings[v_bind_count] = .{
                            .binding = slot,
                            // Preserve stride == 0 (D3D11/Vulkan constant per-vertex or step_rate==0 per-instance buffer).
                            .stride = eff_stride,
                            .inputRate = elem.instance_step,
                        };
                        v_bind_count += 1;
                    }
                }
            }

            var stages: [3]vk.PipelineShaderStageCreateInfo = undefined;
            var stage_count: u32 = 1;
            stages[0] = .{ .stage = vk.ShaderStageFlags.VERTEX, .module = vs_mod, .pName = "main" };
            if (gs_mod != vk.NULL_HANDLE) {
                stages[stage_count] = .{ .stage = vk.ShaderStageFlags.GEOMETRY, .module = gs_mod, .pName = "main" };
                stage_count += 1;
            }
            if (ps_mod != vk.NULL_HANDLE) {
                stages[stage_count] = .{ .stage = vk.ShaderStageFlags.FRAGMENT, .module = ps_mod, .pName = "main" };
                stage_count += 1;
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
        const writes = &self.draw_writes;
        const cur_sigs = &self.draw_cur_sigs;
        const sig_hash: u64 = if (write_count > 0)
            buildDescSigs(writes[0..write_count], cur_sigs[0..write_count])
        else
            0;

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
                dset = try self.lookupOrAllocDescSet(
                    cached.dsl,
                    writes[0..write_count],
                    cur_sigs[0..write_count],
                    sig_hash,
                    dedup_on,
                );
            }
        }

        // 6. Record Dynamic Rendering draw into active frame command buffer, coalescing
        //    consecutive draws that share the same render targets and depth/stencil attachment.
        if (!can_reuse_pass) {
            var color_atts: [MAX_BOUND_RTVS]vk.RenderingAttachmentInfo = undefined;
            for (0..rtv_count) |i| {
                const rt_layout: vk.ImageLayout = if (rtv_is_srv[i]) .general else .color_attachment_optimal;
                if (state.rtv_texs[i]) |rt_tex| {
                    const color_load: vk.AttachmentLoadOp = if (rt_tex.pending_clear or rt_tex.vk_layout == .undefined)
                        .clear
                    else
                        .load;
                    const clear_rgba: [4]f32 = if (rt_tex.pending_clear) rt_tex.clear_color else .{ 0, 0, 0, 1 };
                    color_atts[i] = .{
                        .imageView = color_views[i],
                        .imageLayout = rt_layout,
                        .loadOp = color_load,
                        .storeOp = .store,
                        .clearValue = .{ .color = clear_rgba },
                    };
                } else if (state.rtv_tex3ds[i]) |rt3| {
                    const color_load: vk.AttachmentLoadOp = if (rt3.vk_layout == .undefined) .clear else .load;
                    color_atts[i] = .{
                        .imageView = color_views[i],
                        .imageLayout = rt_layout,
                        .loadOp = color_load,
                        .storeOp = .store,
                        .clearValue = .{ .color = .{ 0, 0, 0, 1 } },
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

            const d_att_layout: vk.ImageLayout = if (dsv_is_srv) .general else .depth_stencil_attachment_optimal;
            var depth_att = vk.RenderingAttachmentInfo{
                .imageView = dsv_view,
                .imageLayout = d_att_layout,
                .loadOp = if (state.dsv_tex) |dt| (if (dt.pending_clear or dt.vk_layout == .undefined) .clear else .load) else .clear,
                .storeOp = .store,
                .clearValue = .{ .depthStencil = .{
                    .depth = if (state.dsv_tex) |dt| dt.clear_depth else 1.0,
                    .stencil = if (state.dsv_tex) |dt| dt.clear_stencil else 0,
                } },
            };
            var stencil_att = vk.RenderingAttachmentInfo{
                .imageView = dsv_view,
                .imageLayout = d_att_layout,
                .loadOp = if (state.dsv_tex) |dt| (if (dt.pending_stencil_clear or dt.vk_layout == .undefined) .clear else .load) else .clear,
                .storeOp = .store,
                .clearValue = .{ .depthStencil = .{
                    .depth = if (state.dsv_tex) |dt| dt.clear_depth else 1.0,
                    .stencil = if (state.dsv_tex) |dt| dt.clear_stencil else 0,
                } },
            };

            const rend_info = vk.RenderingInfo{
                .renderArea = .{ .offset = .{ .x = 0, .y = 0 }, .extent = .{ .width = width, .height = height } },
                .layerCount = @max(render_layers, 1),
                .colorAttachmentCount = rtv_count,
                .pColorAttachments = if (rtv_count > 0) &color_atts else null,
                .pDepthAttachment = if (has_depth) &depth_att else null,
                .pStencilAttachment = if (has_stencil) &stencil_att else null,
            };
            cmd_begin_rend(self.frame_cmd, &rend_info);
            self.render_pass_begins += 1;
            self.rendering_active = true;
            self.active_rtv_count = rtv_count;
            self.active_rtv_views = color_views;
            self.active_rtv_images = color_images;
            self.active_dsv_view = dsv_view;
            self.active_dsv_image = dsv_image;
            self.active_has_stencil = has_stencil;
            self.active_dsv_is_write = cur_dsv_is_write;
            self.active_render_w = width;
            self.active_render_h = height;
            self.active_render_layers = @max(render_layers, 1);
            self.active_pipeline = vk.NULL_HANDLE;
            self.pass_state.reset();
        } else {
            self.render_pass_reuses += 1;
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
        if (self.active_occ_query) |q| {
            if (!q.occ_started and !q.occ_overflow) {
                const slot = &self.slots[self.cur_slot];
                if (q.occ_epoch != 0) {
                    // Spanned multiple render passes: fall back conservatively to visible.
                    q.occ_overflow = true;
                    q.occ_result = 1;
                    q.occ_has_result = true;
                } else if (slot.occ_pool != vk.NULL_HANDLE and slot.occ_owners != null and slot.occ_used < OCCLUSION_POOL_SIZE) {
                    if (self.loader.vkCmdBeginQuery) |begin_q| {
                        const q_idx = slot.occ_used;
                        slot.occ_used += 1;
                        q.occ_pool_idx = q_idx;
                        q.occ_slot_idx = @intCast(self.cur_slot);
                        q.occ_epoch = self.submit_epoch;
                        q.occ_started = true;
                        _ = q.refs.addRef();
                        slot.occ_owners.?[q_idx] = q;
                        begin_q(self.frame_cmd, slot.occ_pool, q_idx, 0);
                    }
                } else {
                    q.occ_overflow = true;
                    q.occ_result = 1;
                    q.occ_has_result = true;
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
            if (resolved_indirect) |ind| {
                if (self.loader.vkCmdDrawIndexedIndirect) |cmd_dii| {
                    cmd_dii(self.frame_cmd, ind.buffer, ind.base_offset + state.indirect_offset, 1, 20);
                }
            } else {
                cmd_draw_idx(self.frame_cmd, state.count, state.instance_count, state.start, state.base_vertex, state.first_instance);
            }
        } else {
            if (resolved_indirect) |ind| {
                if (self.loader.vkCmdDrawIndirect) |cmd_di| {
                    cmd_di(self.frame_cmd, ind.buffer, ind.base_offset + state.indirect_offset, 1, 16);
                }
            } else {
                cmd_draw(self.frame_cmd, state.count, state.instance_count, state.start, state.first_instance);
            }
        }

        for (0..rtv_count) |i| {
            const rt_layout: vk.ImageLayout = if (rtv_is_srv[i]) .general else .color_attachment_optimal;
            if (state.rtv_texs[i]) |rt_tex| {
                rt_tex.vk_layout = rt_layout;
                rt_tex.pending_clear = false;
                rt_tex.has_contents = true;
                rt_tex.cpu_stale = true;
                rt_tex.gpu_dirty = false;
            } else if (state.rtv_tex3ds[i]) |rt3| {
                rt3.vk_layout = rt_layout;
                rt3.has_contents = true;
                rt3.cpu_stale = true;
                rt3.gpu_dirty = false;
            }
        }

        if (state.dsv_tex) |dtex| {
            dtex.vk_layout = if (dsv_is_srv) .general else .depth_stencil_attachment_optimal;
            dtex.pending_clear = false;
            dtex.pending_stencil_clear = false;
            dtex.has_contents = true;
        }

        self.pending_draws += 1;
        self.total_draws += 1;
    }

    /// Executes a D3D11 Compute Shader dispatch (direct or indirect) on the Vulkan compute queue.
    pub fn recordDispatch(self: *GpuDevice, state: *const DispatchState) !void {
        if (state.cs.spirvWords().len == 0) return;
        const cur_s = &self.slots[self.cur_slot];
        if (self.pending_draws >= MAX_DRAWS_PER_BATCH or
            cur_s.desc_sets_used >= DESCRIPTOR_POOL_MAX_SETS - 16 or
            (cur_s.ring_size > DYNAMIC_RING_HEADROOM and cur_s.ring_size - cur_s.ring_offset < DYNAMIC_RING_HEADROOM))
        {
            self.submitFrameAsync();
        }

        const create_dsl = self.loader.vkCreateDescriptorSetLayout orelse return error.MissingVulkanFn;
        const create_pl = self.loader.vkCreatePipelineLayout orelse return error.MissingVulkanFn;
        const create_cp = self.loader.vkCreateComputePipelines orelse return error.MissingVulkanFn;
        const cmd_barrier2 = self.loader.vkCmdPipelineBarrier2 orelse return error.MissingVulkanFn;
        const cmd_bind_pipe = self.loader.vkCmdBindPipeline orelse return error.MissingVulkanFn;
        const cmd_bind_ds = self.loader.vkCmdBindDescriptorSets orelse return error.MissingVulkanFn;
        const cmd_dispatch = self.loader.vkCmdDispatch orelse return error.MissingVulkanFn;

        const prof_on = trace.profileEnabled();
        const t_disp0 = if (prof_on) trace.nowTicks() else 0;
        defer if (prof_on) {
            self.prof_disp_ticks += trace.nowTicks() - t_disp0;
        };

        const cs_mod = try self.ensureShaderModule(state.cs);
        try self.ensureFrameActive();
        self.endActiveRendering();
        try self.ensureDummyResources();

        var dsl_bindings: [MAX_DESCS]vk.DescriptorSetLayoutBinding = undefined;
        var dsl_count: u32 = 0;
        var writes: [MAX_DESCS]vk.WriteDescriptorSet = undefined;
        var write_count: u32 = 0;
        var buf_infos: [MAX_DESCS]vk.DescriptorBufferInfo = undefined;
        var buf_count: u32 = 0;
        var img_infos: [MAX_DESCS]vk.DescriptorImageInfo = undefined;
        var img_count: u32 = 0;
        var texel_views: [MAX_DESCS]vk.BufferView = undefined;
        var texel_count: u32 = 0;
        var desc_hash: u64 = 0x517C_C1B7_2722_0A95;
        const cs_stage = vk.ShaderStageFlags.COMPUTE;

        try self.bindReflectedStage(
            state.cs,
            cs_stage,
            vk.PipelineStageFlags2.COMPUTE_SHADER,
            &state.cbs,
            &state.cb_offsets,
            &state.cb_ranges,
            &state.srvs,
            &state.samplers,
            &state.uavs,
            0,
            null,
            null,
            null,
            null,
            .{
                .dsl_bindings = &dsl_bindings,
                .dsl_count = &dsl_count,
                .writes = &writes,
                .write_count = &write_count,
                .buf_infos = &buf_infos,
                .buf_count = &buf_count,
                .img_infos = &img_infos,
                .img_count = &img_count,
                .texel_views = &texel_views,
                .texel_count = &texel_count,
                .desc_hash = &desc_hash,
            },
        );

        var resolved_indirect: ?ResolvedBuffer = null;
        if (state.indirect_buf) |ib| {
            const resolved = try self.resolveBufferForDraw(ib);
            _ = try self.frame_tracker.accessBuffer(resolved.buffer, .{
                .stage = vk.PipelineStageFlags2.DRAW_INDIRECT,
                .access = vk.AccessFlags2.INDIRECT_COMMAND_READ,
                .is_write = false,
            });
            resolved_indirect = resolved;
        }

        self.frame_tracker.flush(self.frame_cmd, cmd_barrier2);

        var ckey: u64 = 0x517cc1b727220a95;
        ckey = mixHash(ckey, std.mem.readInt(u64, state.cs.blake3_key[0..8], .little));
        ckey = mixHash(ckey, desc_hash);
        ckey = mixHash(ckey, dsl_count);

        const cached: CachedPipeline = if (self.compute_pipeline_cache.get(ckey)) |hit| blk: {
            self.pipeline_cache_hits += 1;
            break :blk hit;
        } else blk: {
            self.pipeline_cache_misses += 1;
            var dsl: vk.DescriptorSetLayout = vk.NULL_HANDLE;
            if (dsl_count > 0) {
                const dsl_ci = vk.DescriptorSetLayoutCreateInfo{ .bindingCount = dsl_count, .pBindings = &dsl_bindings };
                if (create_dsl(self.dev, &dsl_ci, null, &dsl) != .success) return error.VkDslFailed;
            }
            const plci = vk.PipelineLayoutCreateInfo{
                .setLayoutCount = if (dsl != vk.NULL_HANDLE) 1 else 0,
                .pSetLayouts = if (dsl != vk.NULL_HANDLE) @ptrCast(&dsl) else null,
            };
            var pipe_layout: vk.PipelineLayout = vk.NULL_HANDLE;
            if (create_pl(self.dev, &plci, null, &pipe_layout) != .success) return error.VkPipeLayoutFailed;

            const cpci = [_]vk.ComputePipelineCreateInfo{.{
                .stage = .{ .stage = cs_stage, .module = cs_mod, .pName = "main" },
                .layout = pipe_layout,
            }};
            var pipeline: vk.Pipeline = vk.NULL_HANDLE;
            if (create_cp(self.dev, self.vk_pipeline_cache, 1, &cpci, null, @ptrCast(&pipeline)) != .success) {
                return error.VkPipelineFailed;
            }
            const entry = CachedPipeline{ .dsl = dsl, .layout = pipe_layout, .pipeline = pipeline };
            try self.compute_pipeline_cache.put(std.heap.page_allocator, ckey, entry);
            break :blk entry;
        };

        var dset: vk.DescriptorSet = vk.NULL_HANDLE;
        if (cached.dsl != vk.NULL_HANDLE and write_count > 0) {
            const dedup_on = game_fixes.activeFlags().dedup_pass_state;
            const cur_sigs = &self.draw_cur_sigs;
            const sig_hash = buildDescSigs(writes[0..write_count], cur_sigs[0..write_count]);
            dset = try self.lookupOrAllocDescSet(
                cached.dsl,
                writes[0..write_count],
                cur_sigs[0..write_count],
                sig_hash,
                dedup_on,
            );
        }

        if (cached.pipeline != self.active_compute_pipeline) {
            cmd_bind_pipe(self.frame_cmd, 1, cached.pipeline); // VK_PIPELINE_BIND_POINT_COMPUTE = 1
            self.active_compute_pipeline = cached.pipeline;
        }
        if (dset != vk.NULL_HANDLE) {
            cmd_bind_ds(self.frame_cmd, 1, cached.layout, 0, 1, @ptrCast(&dset), 0, null);
        }
        if (resolved_indirect) |resolved| {
            if (self.loader.vkCmdDispatchIndirect) |di| {
                di(self.frame_cmd, resolved.buffer, resolved.base_offset + state.indirect_offset);
            }
        } else {
            cmd_dispatch(self.frame_cmd, @max(state.thread_group_x, 1), @max(state.thread_group_y, 1), @max(state.thread_group_z, 1));
        }
        self.pending_draws += 1;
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
    const k1 = computePipelineKey(&s1, &fmts1, .d32_sfloat, false, 1, 1, 0, 1, null, 0);
    const k2 = computePipelineKey(&s1, &fmts1, .d32_sfloat, false, 1, 1, 0, 1, null, 0);
    const k3 = computePipelineKey(&s1, &fmts2, .d32_sfloat, false, 1, 1, 0, 1, null, 0);
    const k4 = computePipelineKey(&s1, &fmts1, .d32_sfloat, false, 1, 0, 1, 1, null, 0);
    try std.testing.expectEqual(k1, k2);
    try std.testing.expect(k1 != k3);
    try std.testing.expect(k1 != k4);
}
