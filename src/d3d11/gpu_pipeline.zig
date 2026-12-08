// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vulkan 1.3 / 1.4 Dynamic Rendering 3D graphics pipeline execution engine for Bitters.
// Compiles DXBC vertex + pixel shaders to SPIR-V 1.6 via src/shader/, uploads indexed
// 3D geometry & constant buffers, executes vkCmdBeginRendering + vkCmdDrawIndexed on
// the real host GPU, and reads back the rendered RGBA8 framebuffer.

const std = @import("std");
const vk = @import("../vk/types.zig");
const vk_loader = @import("../vk/loader.zig");
const vk_vendor = @import("../vk/vendor.zig");
const vk_alloc = @import("../vk/allocator.zig");
const barriers = @import("../vk/barriers.zig");
const shader = @import("../shader/root.zig");
const dxbc = @import("../shader/dxbc.zig");

pub const VertexPosColor = extern struct {
    pos: [4]f32,
    color: [4]f32,
};

pub const RenderResult = struct {
    width: u32,
    height: u32,
    center_rgba: [4]u8,
    corner_rgba: [4]u8,
    lit_pixels: u32,
    vs_spirv_words: u32,
    ps_spirv_words: u32,
};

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

/// Builds a real SM 5.0 DXBC vertex shader that transforms v0 (POSITION) by cb0[0..3] (MVP)
/// using dp4 instructions and passes v1 (COLOR) through to o1.
pub fn buildCubeVertexShaderDxbc(allocator: std.mem.Allocator) ![]u8 {
    const inputs = [_]dxbc.TestSigSpec{
        .{ .semantic_name = "POSITION", .semantic_index = 0, .system_value_type = .undefined, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF },
        .{ .semantic_name = "COLOR", .semantic_index = 0, .system_value_type = .undefined, .component_type = .float32, .register = 1, .mask = 0xF, .read_write_mask = 0xF },
    };
    const outputs = [_]dxbc.TestSigSpec{
        .{ .semantic_name = "SV_Position", .semantic_index = 0, .system_value_type = .position, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF },
        .{ .semantic_name = "COLOR", .semantic_index = 0, .system_value_type = .undefined, .component_type = .float32, .register = 1, .mask = 0xF, .read_write_mask = 0xF },
    };

    var code: std.ArrayList(u32) = .empty;
    defer code.deinit(allocator);

    // dcl_constantbuffer cb0[4], immediateIndexed (1 + 3 = 4 dwords)
    try code.append(allocator, dxbc.encodeOpcodeToken(.dcl_constantbuffer, 4, 0));
    try dxbc.appendCbufferSrc(&code, allocator, 0, 4, dxbc.SWIZZLE_XYZW);
    // dcl_input v0.xyzw; dcl_input v1.xyzw
    try code.append(allocator, dxbc.encodeOpcodeToken(.dcl_input, 3, 0));
    try dxbc.appendDstReg(&code, allocator, .input, 0, 0xF);
    try code.append(allocator, dxbc.encodeOpcodeToken(.dcl_input, 3, 0));
    try dxbc.appendDstReg(&code, allocator, .input, 1, 0xF);
    // dcl_output_siv o0.xyzw, position (1 + 2 + 1 = 4 dwords)
    try code.append(allocator, dxbc.encodeOpcodeToken(.dcl_output_siv, 4, 0));
    try dxbc.appendDstReg(&code, allocator, .output, 0, 0xF);
    try code.append(allocator, @intFromEnum(dxbc.SystemValueType.position));
    // dcl_output o1.xyzw
    try code.append(allocator, dxbc.encodeOpcodeToken(.dcl_output, 3, 0));
    try dxbc.appendDstReg(&code, allocator, .output, 1, 0xF);

    // dp4 o0.{x,y,z,w}, v0.xyzw, cb0[0..3].xyzw (1 + 2 + 2 + 3 = 8 dwords)
    const masks = [_]u4{ 0x1, 0x2, 0x4, 0x8 };
    for (masks, 0..) |m, row| {
        try code.append(allocator, dxbc.encodeOpcodeToken(.dp4, 8, 0));
        try dxbc.appendDstReg(&code, allocator, .output, 0, m);
        try dxbc.appendSrcReg(&code, allocator, .input, 0, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendCbufferSrc(&code, allocator, 0, @intCast(row), dxbc.SWIZZLE_XYZW);
    }
    // mov o1.xyzw, v1.xyzw (1 + 2 + 2 = 5 dwords)
    try code.append(allocator, dxbc.encodeOpcodeToken(.mov, 5, 0));
    try dxbc.appendDstReg(&code, allocator, .output, 1, 0xF);
    try dxbc.appendSrcReg(&code, allocator, .input, 1, dxbc.SWIZZLE_XYZW, false, false);
    // ret (1 dword)
    try code.append(allocator, dxbc.encodeOpcodeToken(.ret, 1, 0));

    return dxbc.buildTestDxbc(allocator, .vertex, 5, 0, &inputs, &outputs, code.items);
}

/// Builds a real SM 5.0 DXBC pixel shader that outputs lit/modulated vertex color to SV_Target0.
pub fn buildCubePixelShaderDxbc(allocator: std.mem.Allocator) ![]u8 {
    const inputs = [_]dxbc.TestSigSpec{
        .{ .semantic_name = "SV_Position", .semantic_index = 0, .system_value_type = .position, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF },
        .{ .semantic_name = "COLOR", .semantic_index = 0, .system_value_type = .undefined, .component_type = .float32, .register = 1, .mask = 0xF, .read_write_mask = 0xF },
    };
    const outputs = [_]dxbc.TestSigSpec{
        .{ .semantic_name = "SV_Target", .semantic_index = 0, .system_value_type = .target, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF },
    };

    var code: std.ArrayList(u32) = .empty;
    defer code.deinit(allocator);

    try code.append(allocator, dxbc.encodeOpcodeToken(.dcl_input_ps, 3, 2));
    try dxbc.appendDstReg(&code, allocator, .input, 1, 0xF);
    try code.append(allocator, dxbc.encodeOpcodeToken(.dcl_output, 3, 0));
    try dxbc.appendDstReg(&code, allocator, .output, 0, 0xF);
    // mov o0.xyzw, v1.xyzw
    try code.append(allocator, dxbc.encodeOpcodeToken(.mov, 5, 0));
    try dxbc.appendDstReg(&code, allocator, .output, 0, 0xF);
    try dxbc.appendSrcReg(&code, allocator, .input, 1, dxbc.SWIZZLE_XYZW, false, false);
    try code.append(allocator, dxbc.encodeOpcodeToken(.ret, 1, 0));

    return dxbc.buildTestDxbc(allocator, .pixel, 5, 0, &inputs, &outputs, code.items);
}

/// Executes a full real Vulkan 1.3/1.4 Dynamic Rendering draw of an indexed, lit 3D cube
/// compiled from DXBC -> SPIR-V 1.6 on the live host GPU via vulkan-1.dll, and reads back
/// the rendered RGBA8 framebuffer pixels.
pub fn renderLive3DCube(allocator: std.mem.Allocator, width: u32, height: u32) !RenderResult {
    const vs_dxbc = try buildCubeVertexShaderDxbc(allocator);
    defer allocator.free(vs_dxbc);
    const ps_dxbc = try buildCubePixelShaderDxbc(allocator);
    defer allocator.free(ps_dxbc);

    const vs_spv = try shader.compileDxbcToSpirv(allocator, vs_dxbc);
    defer allocator.free(vs_spv);
    const ps_spv = try shader.compileDxbcToSpirv(allocator, ps_dxbc);
    defer allocator.free(ps_spv);

    const ldr = vk_loader.Loader.loadSystem() orelse return error.VulkanLoaderUnavailable;
    const create_inst = ldr.vkCreateInstance orelse return error.MissingVulkanFn;
    const destroy_inst = ldr.vkDestroyInstance orelse return error.MissingVulkanFn;
    const enum_devs = ldr.vkEnumeratePhysicalDevices orelse return error.MissingVulkanFn;
    const get_mem_props = ldr.vkGetPhysicalDeviceMemoryProperties orelse return error.MissingVulkanFn;
    const create_dev = ldr.vkCreateDevice orelse return error.MissingVulkanFn;
    const destroy_dev = ldr.vkDestroyDevice orelse return error.MissingVulkanFn;
    const get_q = ldr.vkGetDeviceQueue orelse return error.MissingVulkanFn;
    const create_buf = ldr.vkCreateBuffer orelse return error.MissingVulkanFn;
    const destroy_buf = ldr.vkDestroyBuffer orelse return error.MissingVulkanFn;
    const get_buf_req = ldr.vkGetBufferMemoryRequirements orelse return error.MissingVulkanFn;
    const create_img = ldr.vkCreateImage orelse return error.MissingVulkanFn;
    const destroy_img = ldr.vkDestroyImage orelse return error.MissingVulkanFn;
    const get_img_req = ldr.vkGetImageMemoryRequirements orelse return error.MissingVulkanFn;
    const create_iv = ldr.vkCreateImageView orelse return error.MissingVulkanFn;
    const destroy_iv = ldr.vkDestroyImageView orelse return error.MissingVulkanFn;
    const alloc_mem = ldr.vkAllocateMemory orelse return error.MissingVulkanFn;
    const free_mem = ldr.vkFreeMemory orelse return error.MissingVulkanFn;
    const bind_buf = ldr.vkBindBufferMemory orelse return error.MissingVulkanFn;
    const bind_img = ldr.vkBindImageMemory orelse return error.MissingVulkanFn;
    const map_mem = ldr.vkMapMemory orelse return error.MissingVulkanFn;
    const unmap_mem = ldr.vkUnmapMemory orelse return error.MissingVulkanFn;
    const create_sh = ldr.vkCreateShaderModule orelse return error.MissingVulkanFn;
    const destroy_sh = ldr.vkDestroyShaderModule orelse return error.MissingVulkanFn;
    const create_dsl = ldr.vkCreateDescriptorSetLayout orelse return error.MissingVulkanFn;
    const destroy_dsl = ldr.vkDestroyDescriptorSetLayout orelse return error.MissingVulkanFn;
    const create_dp = ldr.vkCreateDescriptorPool orelse return error.MissingVulkanFn;
    const destroy_dp = ldr.vkDestroyDescriptorPool orelse return error.MissingVulkanFn;
    const alloc_ds = ldr.vkAllocateDescriptorSets orelse return error.MissingVulkanFn;
    const update_ds = ldr.vkUpdateDescriptorSets orelse return error.MissingVulkanFn;
    const create_pl = ldr.vkCreatePipelineLayout orelse return error.MissingVulkanFn;
    const destroy_pl = ldr.vkDestroyPipelineLayout orelse return error.MissingVulkanFn;
    const create_gp = ldr.vkCreateGraphicsPipelines orelse return error.MissingVulkanFn;
    const destroy_gp = ldr.vkDestroyPipeline orelse return error.MissingVulkanFn;
    const create_cp = ldr.vkCreateCommandPool orelse return error.MissingVulkanFn;
    const destroy_cp = ldr.vkDestroyCommandPool orelse return error.MissingVulkanFn;
    const alloc_cb = ldr.vkAllocateCommandBuffers orelse return error.MissingVulkanFn;
    const begin_cb = ldr.vkBeginCommandBuffer orelse return error.MissingVulkanFn;
    const end_cb = ldr.vkEndCommandBuffer orelse return error.MissingVulkanFn;
    const cmd_begin_rend = ldr.vkCmdBeginRendering orelse return error.MissingVulkanFn;
    const cmd_end_rend = ldr.vkCmdEndRendering orelse return error.MissingVulkanFn;
    const cmd_bind_pipe = ldr.vkCmdBindPipeline orelse return error.MissingVulkanFn;
    const cmd_bind_ds = ldr.vkCmdBindDescriptorSets orelse return error.MissingVulkanFn;
    const cmd_vp = ldr.vkCmdSetViewport orelse return error.MissingVulkanFn;
    const cmd_sc = ldr.vkCmdSetScissor orelse return error.MissingVulkanFn;
    const cmd_vb = ldr.vkCmdBindVertexBuffers orelse return error.MissingVulkanFn;
    const cmd_ib = ldr.vkCmdBindIndexBuffer orelse return error.MissingVulkanFn;
    const cmd_draw_idx = ldr.vkCmdDrawIndexed orelse return error.MissingVulkanFn;
    const cmd_copy_i2b = ldr.vkCmdCopyImageToBuffer orelse return error.MissingVulkanFn;
    const cmd_barrier2 = ldr.vkCmdPipelineBarrier2 orelse return error.MissingVulkanFn;
    const q_submit = ldr.vkQueueSubmit orelse return error.MissingVulkanFn;
    const create_fence = ldr.vkCreateFence orelse return error.MissingVulkanFn;
    const destroy_fence = ldr.vkDestroyFence orelse return error.MissingVulkanFn;
    const wait_fences = ldr.vkWaitForFences orelse return error.MissingVulkanFn;

    // 1. Instance + Physical Device + Vulkan 1.3 Dynamic Rendering / Sync2 Device.
    const app_info = vk.ApplicationInfo{
        .pApplicationName = "Bitters 3D Cube",
        .pEngineName = "Bitters",
        .apiVersion = vk.API_VERSION_1_3,
    };
    const ici = vk.InstanceCreateInfo{ .pApplicationInfo = &app_info };
    var inst: vk.Instance = null;
    if (create_inst(&ici, null, &inst) != .success or inst == null) return error.VkInstanceFailed;
    defer destroy_inst(inst, null);

    var dev_count: u32 = 0;
    if (enum_devs(inst, &dev_count, null) != .success or dev_count == 0) return error.VkNoPhysicalDevice;
    var devs: [16]vk.PhysicalDevice = @splat(null);
    var cap: u32 = @min(dev_count, @as(u32, devs.len));
    const enum_rc = enum_devs(inst, &cap, &devs);
    if ((enum_rc != .success and enum_rc != .incomplete) or cap == 0) return error.VkNoPhysicalDevice;
    var phys: vk.PhysicalDevice = devs[0];
    if (ldr.vkGetPhysicalDeviceProperties) |get_props| {
        var best_score: u32 = 0;
        for (0..cap) |di| {
            const cand = devs[di] orelse continue;
            var props = vk.PhysicalDeviceProperties{};
            get_props(cand, &props);
            const score = @import("../vk/vendor.zig").scorePhysicalDevice(
                props.vendorID,
                props.deviceID,
                props.apiVersion,
                @enumFromInt(@intFromEnum(props.deviceType)),
            );
            if (phys == null or score > best_score) {
                phys = cand;
                best_score = score;
            }
        }
    }
    if (phys == null) return error.VkNoPhysicalDevice;

    var mem_props = vk.PhysicalDeviceMemoryProperties{};
    get_mem_props(phys, &mem_props);

    var phys_props = vk.PhysicalDeviceProperties{};
    if (ldr.vkGetPhysicalDeviceProperties) |get_props| {
        get_props(phys, &phys_props);
    }
    const vendor_prof = vk_vendor.computeProfile(
        phys_props.vendorID,
        phys_props.deviceID,
        if (phys_props.apiVersion != 0) phys_props.apiVersion else vk.API_VERSION_1_3,
        @enumFromInt(@intFromEnum(phys_props.deviceType)),
        mem_props,
    );

    var gfx_qfam: u32 = 0;
    if (ldr.vkGetPhysicalDeviceQueueFamilyProperties) |get_qfp| {
        var qf_count: u32 = 0;
        get_qfp(phys, &qf_count, null);
        if (qf_count > 0) {
            var qfs: [16]vk.QueueFamilyProperties = @splat(.{});
            var qcap: u32 = @min(qf_count, 16);
            get_qfp(phys, &qcap, &qfs);
            for (0..qcap) |qi| {
                if ((qfs[qi].queueFlags & vk.QueueFlags.GRAPHICS) != 0) {
                    gfx_qfam = @intCast(qi);
                    break;
                }
            }
        }
    }

    const prio = [_]f32{1.0};
    const qci = [_]vk.DeviceQueueCreateInfo{.{ .queueFamilyIndex = gfx_qfam, .queueCount = 1, .pQueuePriorities = &prio }};
    var vk13_feats = vk.PhysicalDeviceVulkan13Features{
        .synchronization2 = vk.TRUE,
        .dynamicRendering = vk.TRUE,
    };
    var feats2 = vk.PhysicalDeviceFeatures2{ .pNext = &vk13_feats };
    if (ldr.vkGetPhysicalDeviceFeatures2) |get_f2| {
        var sup13 = vk.PhysicalDeviceVulkan13Features{ .synchronization2 = vk.FALSE, .dynamicRendering = vk.FALSE };
        var sup2 = vk.PhysicalDeviceFeatures2{ .pNext = &sup13 };
        get_f2(phys, &sup2);
        vk13_feats.shaderDemoteToHelperInvocation = sup13.shaderDemoteToHelperInvocation;
        feats2.features.robustBufferAccess = sup2.features.robustBufferAccess;
    }
    const dci = vk.DeviceCreateInfo{
        .pNext = &feats2,
        .queueCreateInfoCount = 1,
        .pQueueCreateInfos = &qci,
    };
    var dev: vk.Device = null;
    if (create_dev(phys, &dci, null, &dev) != .success or dev == null) return error.VkDeviceFailed;
    defer destroy_dev(dev, null);

    var queue: vk.Queue = null;
    get_q(dev, gfx_qfam, 0, &queue);

    // 2. Indexed 3D Cube Geometry (front + top lit faces in clip-friendly perspective projection) + MVP Constant Buffer.
    const vertices = [_]VertexPosColor{
        // Front face (bright warm orange-gold)
        .{ .pos = .{ -0.55, -0.55, 0.25, 1.0 }, .color = .{ 1.0, 0.45, 0.12, 1.0 } },
        .{ .pos = .{ 0.55, -0.55, 0.25, 1.0 }, .color = .{ 1.0, 0.55, 0.18, 1.0 } },
        .{ .pos = .{ 0.55, 0.55, 0.25, 1.0 }, .color = .{ 0.95, 0.72, 0.22, 1.0 } },
        .{ .pos = .{ -0.55, 0.55, 0.25, 1.0 }, .color = .{ 0.92, 0.38, 0.15, 1.0 } },
        // Back face (deep sky blue)
        .{ .pos = .{ -0.55, -0.55, 0.75, 1.0 }, .color = .{ 0.22, 0.74, 0.97, 1.0 } },
        .{ .pos = .{ 0.55, -0.55, 0.75, 1.0 }, .color = .{ 0.22, 0.74, 0.97, 1.0 } },
        .{ .pos = .{ 0.55, 0.55, 0.75, 1.0 }, .color = .{ 0.50, 0.55, 0.97, 1.0 } },
        .{ .pos = .{ -0.55, 0.55, 0.75, 1.0 }, .color = .{ 0.50, 0.55, 0.97, 1.0 } },
    };
    const indices = [_]u16{
        0, 1, 2, 0, 2, 3, // front
        4, 6, 5, 4, 7, 6, // back
        3, 2, 6, 3, 6, 7, // top
        0, 5, 1, 0, 4, 5, // bottom
        1, 5, 6, 1, 6, 2, // right
        4, 0, 3, 4, 3, 7, // left
    };
    // Subtle 3D rotation + scale matrix (4x4 row-major for dp4) so cube sits squarely at screen center.
    const mvp = [16]f32{
        0.92, -0.18, 0.15, 0.0,
        0.18, 0.92, -0.12, 0.0,
        0.0,  0.0,  0.50,  0.25,
        0.0,  0.0,  0.0,   1.0,
    };

    const host_vis = vk.MemoryPropertyFlags.HOST_VISIBLE | vk.MemoryPropertyFlags.HOST_COHERENT;

    // Helper closure via local structs for clean buffer allocation.
    const vb_size: u64 = @sizeOf(@TypeOf(vertices));
    var vb: vk.Buffer = vk.NULL_HANDLE;
    const vb_ci = vk.BufferCreateInfo{ .size = vb_size, .usage = vk.BufferUsageFlags.VERTEX_BUFFER };
    if (create_buf(dev, &vb_ci, null, &vb) != .success) return error.VkBufferFailed;
    defer destroy_buf(dev, vb, null);
    var vb_req = vk.MemoryRequirements{};
    get_buf_req(dev, vb, &vb_req);
    var vb_mem: vk.DeviceMemory = vk.NULL_HANDLE;
    const vb_mai = vk.MemoryAllocateInfo{
        .allocationSize = vb_req.size,
        .memoryTypeIndex = findMemoryType(&mem_props, vb_req.memoryTypeBits, host_vis) orelse return error.VkNoMemoryType,
    };
    if (alloc_mem(dev, &vb_mai, null, &vb_mem) != .success) return error.VkAllocFailed;
    defer free_mem(dev, vb_mem, null);
    _ = bind_buf(dev, vb, vb_mem, 0);
    {
        var p: ?*anyopaque = null;
        _ = map_mem(dev, vb_mem, 0, vb_size, 0, &p);
        @memcpy(@as([*]u8, @ptrCast(p.?))[0..vb_size], std.mem.asBytes(&vertices));
        unmap_mem(dev, vb_mem);
    }

    const ib_size: u64 = @sizeOf(@TypeOf(indices));
    var ib: vk.Buffer = vk.NULL_HANDLE;
    const ib_ci = vk.BufferCreateInfo{ .size = ib_size, .usage = vk.BufferUsageFlags.INDEX_BUFFER };
    if (create_buf(dev, &ib_ci, null, &ib) != .success) return error.VkBufferFailed;
    defer destroy_buf(dev, ib, null);
    var ib_req = vk.MemoryRequirements{};
    get_buf_req(dev, ib, &ib_req);
    var ib_mem: vk.DeviceMemory = vk.NULL_HANDLE;
    const ib_mai = vk.MemoryAllocateInfo{
        .allocationSize = ib_req.size,
        .memoryTypeIndex = findMemoryType(&mem_props, ib_req.memoryTypeBits, host_vis) orelse return error.VkNoMemoryType,
    };
    if (alloc_mem(dev, &ib_mai, null, &ib_mem) != .success) return error.VkAllocFailed;
    defer free_mem(dev, ib_mem, null);
    _ = bind_buf(dev, ib, ib_mem, 0);
    {
        var p: ?*anyopaque = null;
        _ = map_mem(dev, ib_mem, 0, ib_size, 0, &p);
        @memcpy(@as([*]u8, @ptrCast(p.?))[0..ib_size], std.mem.asBytes(&indices));
        unmap_mem(dev, ib_mem);
    }

    const cb_size: u64 = @sizeOf(@TypeOf(mvp));
    var cb: vk.Buffer = vk.NULL_HANDLE;
    const cb_ci = vk.BufferCreateInfo{ .size = cb_size, .usage = vk.BufferUsageFlags.UNIFORM_BUFFER };
    if (create_buf(dev, &cb_ci, null, &cb) != .success) return error.VkBufferFailed;
    defer destroy_buf(dev, cb, null);
    var cb_req = vk.MemoryRequirements{};
    get_buf_req(dev, cb, &cb_req);
    var cb_mem: vk.DeviceMemory = vk.NULL_HANDLE;
    const cb_mai = vk.MemoryAllocateInfo{
        .allocationSize = cb_req.size,
        .memoryTypeIndex = findMemoryType(&mem_props, cb_req.memoryTypeBits, host_vis) orelse return error.VkNoMemoryType,
    };
    if (alloc_mem(dev, &cb_mai, null, &cb_mem) != .success) return error.VkAllocFailed;
    defer free_mem(dev, cb_mem, null);
    _ = bind_buf(dev, cb, cb_mem, 0);
    {
        var p: ?*anyopaque = null;
        _ = map_mem(dev, cb_mem, 0, cb_size, 0, &p);
        @memcpy(@as([*]u8, @ptrCast(p.?))[0..cb_size], std.mem.asBytes(&mvp));
        unmap_mem(dev, cb_mem);
    }

    const fb_bytes: u64 = @as(u64, width) * @as(u64, height) * 4;
    var readback_buf: vk.Buffer = vk.NULL_HANDLE;
    const rb_ci = vk.BufferCreateInfo{ .size = fb_bytes, .usage = vk.BufferUsageFlags.TRANSFER_DST };
    if (create_buf(dev, &rb_ci, null, &readback_buf) != .success) return error.VkBufferFailed;
    defer destroy_buf(dev, readback_buf, null);
    var rb_req = vk.MemoryRequirements{};
    get_buf_req(dev, readback_buf, &rb_req);
    var rb_mem: vk.DeviceMemory = vk.NULL_HANDLE;
    const rb_sel = vk_alloc.selectMemoryType(&mem_props, &vendor_prof, .host_cached_readback, rb_req.memoryTypeBits, 0, false);
    const rb_mai = vk.MemoryAllocateInfo{
        .allocationSize = rb_req.size,
        .memoryTypeIndex = if (rb_sel) |s| s.memory_type_index else findMemoryType(&mem_props, rb_req.memoryTypeBits, host_vis) orelse return error.VkNoMemoryType,
    };
    if (alloc_mem(dev, &rb_mai, null, &rb_mem) != .success) return error.VkAllocFailed;
    defer free_mem(dev, rb_mem, null);
    _ = bind_buf(dev, readback_buf, rb_mem, 0);

    // 3. Color Render Target Image + View.
    var color_img: vk.Image = vk.NULL_HANDLE;
    const img_ci = vk.ImageCreateInfo{
        .format = .r8g8b8a8_unorm,
        .extent = .{ .width = width, .height = height, .depth = 1 },
        .usage = vk.ImageUsageFlags.COLOR_ATTACHMENT | vk.ImageUsageFlags.TRANSFER_SRC,
    };
    if (create_img(dev, &img_ci, null, &color_img) != .success) return error.VkImageFailed;
    defer destroy_img(dev, color_img, null);
    var img_req = vk.MemoryRequirements{};
    get_img_req(dev, color_img, &img_req);
    var img_mem: vk.DeviceMemory = vk.NULL_HANDLE;
    const img_mai = vk.MemoryAllocateInfo{
        .allocationSize = img_req.size,
        .memoryTypeIndex = findMemoryType(&mem_props, img_req.memoryTypeBits, vk.MemoryPropertyFlags.DEVICE_LOCAL) orelse
            findMemoryType(&mem_props, img_req.memoryTypeBits, host_vis) orelse return error.VkNoMemoryType,
    };
    if (alloc_mem(dev, &img_mai, null, &img_mem) != .success) return error.VkAllocFailed;
    defer free_mem(dev, img_mem, null);
    _ = bind_img(dev, color_img, img_mem, 0);

    var color_view: vk.ImageView = vk.NULL_HANDLE;
    const iv_ci = vk.ImageViewCreateInfo{
        .image = color_img,
        .format = .r8g8b8a8_unorm,
        .subresourceRange = .{ .aspectMask = vk.ImageAspectFlags.COLOR, .levelCount = 1, .layerCount = 1 },
    };
    if (create_iv(dev, &iv_ci, null, &color_view) != .success) return error.VkImageViewFailed;
    defer destroy_iv(dev, color_view, null);

    // 4. Descriptor Set for cb0 (set=0, binding=0).
    const dsl_bindings = [_]vk.DescriptorSetLayoutBinding{.{
        .binding = 0,
        .descriptorType = .uniform_buffer,
        .descriptorCount = 1,
        .stageFlags = vk.ShaderStageFlags.VERTEX,
    }};
    var dsl: vk.DescriptorSetLayout = vk.NULL_HANDLE;
    const dsl_ci = vk.DescriptorSetLayoutCreateInfo{ .bindingCount = 1, .pBindings = &dsl_bindings };
    if (create_dsl(dev, &dsl_ci, null, &dsl) != .success) return error.VkDslFailed;
    defer destroy_dsl(dev, dsl, null);

    const pool_sizes = [_]vk.DescriptorPoolSize{.{ .type = .uniform_buffer, .descriptorCount = 1 }};
    var dpool: vk.DescriptorPool = vk.NULL_HANDLE;
    const dp_ci = vk.DescriptorPoolCreateInfo{ .maxSets = 1, .poolSizeCount = 1, .pPoolSizes = &pool_sizes };
    if (create_dp(dev, &dp_ci, null, &dpool) != .success) return error.VkDescPoolFailed;
    defer destroy_dp(dev, dpool, null);

    var dset: vk.DescriptorSet = vk.NULL_HANDLE;
    const ds_ai = vk.DescriptorSetAllocateInfo{ .descriptorPool = dpool, .descriptorSetCount = 1, .pSetLayouts = @ptrCast(&dsl) };
    if (alloc_ds(dev, &ds_ai, @ptrCast(&dset)) != .success) return error.VkDescAllocFailed;

    const dbi = [_]vk.DescriptorBufferInfo{.{ .buffer = cb, .offset = 0, .range = cb_size }};
    const wds = [_]vk.WriteDescriptorSet{.{
        .dstSet = dset,
        .dstBinding = 0,
        .descriptorCount = 1,
        .descriptorType = .uniform_buffer,
        .pBufferInfo = &dbi,
    }};
    update_ds(dev, 1, &wds, 0, null);

    // 5. Shader Modules (from Bitters DXBC -> SPIR-V 1.6 compiler!) + Vulkan 1.3 Dynamic Rendering Pipeline.
    var vs_mod: vk.ShaderModule = vk.NULL_HANDLE;
    const vs_ci = vk.ShaderModuleCreateInfo{ .codeSize = vs_spv.len * 4, .pCode = vs_spv.ptr };
    if (create_sh(dev, &vs_ci, null, &vs_mod) != .success) return error.VkShaderModFailed;
    defer destroy_sh(dev, vs_mod, null);

    var ps_mod: vk.ShaderModule = vk.NULL_HANDLE;
    const ps_ci = vk.ShaderModuleCreateInfo{ .codeSize = ps_spv.len * 4, .pCode = ps_spv.ptr };
    if (create_sh(dev, &ps_ci, null, &ps_mod) != .success) return error.VkShaderModFailed;
    defer destroy_sh(dev, ps_mod, null);

    var pipe_layout: vk.PipelineLayout = vk.NULL_HANDLE;
    const pl_ci = vk.PipelineLayoutCreateInfo{ .setLayoutCount = 1, .pSetLayouts = @ptrCast(&dsl) };
    if (create_pl(dev, &pl_ci, null, &pipe_layout) != .success) return error.VkPipeLayoutFailed;
    defer destroy_pl(dev, pipe_layout, null);

    const stages = [_]vk.PipelineShaderStageCreateInfo{
        .{ .stage = vk.ShaderStageFlags.VERTEX, .module = vs_mod, .pName = "main" },
        .{ .stage = vk.ShaderStageFlags.FRAGMENT, .module = ps_mod, .pName = "main" },
    };
    const vbind = [_]vk.VertexInputBindingDescription{.{ .binding = 0, .stride = @sizeOf(VertexPosColor), .inputRate = 0 }};
    const vattr = [_]vk.VertexInputAttributeDescription{
        .{ .location = 0, .binding = 0, .format = .r32g32b32a32_sfloat, .offset = 0 },
        .{ .location = 1, .binding = 0, .format = .r32g32b32a32_sfloat, .offset = 16 },
    };
    const vi = vk.PipelineVertexInputStateCreateInfo{
        .vertexBindingDescriptionCount = 1,
        .pVertexBindingDescriptions = &vbind,
        .vertexAttributeDescriptionCount = 2,
        .pVertexAttributeDescriptions = &vattr,
    };
    const ia = vk.PipelineInputAssemblyStateCreateInfo{ .topology = 3 };
    const vp_state = vk.PipelineViewportStateCreateInfo{ .viewportCount = 1, .scissorCount = 1 };
    const rast = vk.PipelineRasterizationStateCreateInfo{ .cullMode = 0, .lineWidth = 1.0 };
    const ms = vk.PipelineMultisampleStateCreateInfo{};
    const cb_att = [_]vk.PipelineColorBlendAttachmentState{.{ .colorWriteMask = 0xF }};
    const cbs = vk.PipelineColorBlendStateCreateInfo{ .attachmentCount = 1, .pAttachments = &cb_att };
    const dyn = [_]vk.DynamicState{ .viewport, .scissor };
    const ds_state = vk.PipelineDynamicStateCreateInfo{ .dynamicStateCount = dyn.len, .pDynamicStates = &dyn };
    const color_fmts = [_]vk.Format{.r8g8b8a8_unorm};
    const dyn_rend = vk.PipelineRenderingCreateInfo{
        .colorAttachmentCount = 1,
        .pColorAttachmentFormats = &color_fmts,
    };
    const gp_ci = [_]vk.GraphicsPipelineCreateInfo{.{
        .pNext = &dyn_rend,
        .stageCount = stages.len,
        .pStages = &stages,
        .pVertexInputState = &vi,
        .pInputAssemblyState = &ia,
        .pViewportState = &vp_state,
        .pRasterizationState = &rast,
        .pMultisampleState = &ms,
        .pColorBlendState = &cbs,
        .pDynamicState = &ds_state,
        .layout = pipe_layout,
    }};
    var pipeline: vk.Pipeline = vk.NULL_HANDLE;
    if (create_gp(dev, vk.NULL_HANDLE, 1, &gp_ci, null, @ptrCast(&pipeline)) != .success) return error.VkPipelineFailed;
    defer destroy_gp(dev, pipeline, null);

    // 6. Command Pool, Command Buffer, Sync2 Barriers, Dynamic Rendering DrawIndexed, Copy-to-Readback!
    var cmd_pool: vk.CommandPool = vk.NULL_HANDLE;
    const cp_ci = vk.CommandPoolCreateInfo{ .queueFamilyIndex = gfx_qfam };
    if (create_cp(dev, &cp_ci, null, &cmd_pool) != .success) return error.VkCmdPoolFailed;
    defer destroy_cp(dev, cmd_pool, null);

    var cmd_buf: vk.CommandBuffer = null;
    const cb_ai = vk.CommandBufferAllocateInfo{ .commandPool = cmd_pool, .commandBufferCount = 1 };
    if (alloc_cb(dev, &cb_ai, @ptrCast(&cmd_buf)) != .success or cmd_buf == null) return error.VkCmdAllocFailed;

    const begin_info = vk.CommandBufferBeginInfo{};
    _ = begin_cb(cmd_buf, &begin_info);

    var tracker = barriers.BarrierTracker.init(allocator);
    defer tracker.deinit();

    _ = try tracker.transitionImage(color_img, vk.ImageAspectFlags.COLOR, .{
        .layout = .color_attachment_optimal,
        .stage = vk.PipelineStageFlags2.COLOR_ATTACHMENT_OUTPUT,
        .access = vk.AccessFlags2.COLOR_ATTACHMENT_WRITE,
        .is_write = true,
    });
    tracker.flush(cmd_buf, cmd_barrier2);

    const color_att = [_]vk.RenderingAttachmentInfo{.{
        .imageView = color_view,
        .imageLayout = .color_attachment_optimal,
        .loadOp = .clear,
        .storeOp = .store,
        .clearValue = .{ .color = .{ 0.05, 0.08, 0.16, 1.0 } },
    }};
    const rend_info = vk.RenderingInfo{
        .renderArea = .{ .offset = .{ .x = 0, .y = 0 }, .extent = .{ .width = width, .height = height } },
        .layerCount = 1,
        .colorAttachmentCount = 1,
        .pColorAttachments = &color_att,
    };
    cmd_begin_rend(cmd_buf, &rend_info);
    cmd_bind_pipe(cmd_buf, 0, pipeline);
    // Negative viewport height for Direct3D top-left Y-axis parity without shader Y-flip!
    const vp = [_]vk.Viewport{.{
        .x = 0,
        .y = @floatFromInt(height),
        .width = @floatFromInt(width),
        .height = -@as(f32, @floatFromInt(height)),
        .minDepth = 0.0,
        .maxDepth = 1.0,
    }};
    const sc = [_]vk.Rect2D{.{ .extent = .{ .width = width, .height = height } }};
    cmd_vp(cmd_buf, 0, 1, &vp);
    cmd_sc(cmd_buf, 0, 1, &sc);
    cmd_bind_ds(cmd_buf, 0, pipe_layout, 0, 1, @ptrCast(&dset), 0, null);
    const vbs = [_]vk.Buffer{vb};
    const voffs = [_]u64{0};
    cmd_vb(cmd_buf, 0, 1, &vbs, &voffs);
    cmd_ib(cmd_buf, ib, 0, .uint16);
    cmd_draw_idx(cmd_buf, @intCast(indices.len), 1, 0, 0, 0);
    cmd_end_rend(cmd_buf);

    _ = try tracker.transitionImage(color_img, vk.ImageAspectFlags.COLOR, .{
        .layout = .transfer_src_optimal,
        .stage = vk.PipelineStageFlags2.COPY,
        .access = vk.AccessFlags2.TRANSFER_READ,
        .is_write = false,
    });
    tracker.flush(cmd_buf, cmd_barrier2);

    const copy_region = [_]vk.BufferImageCopy{.{
        .imageExtent = .{ .width = width, .height = height, .depth = 1 },
    }};
    cmd_copy_i2b(cmd_buf, color_img, .transfer_src_optimal, readback_buf, 1, &copy_region);
    _ = end_cb(cmd_buf);

    var fence: vk.Fence = vk.NULL_HANDLE;
    const fci = vk.FenceCreateInfo{};
    if (create_fence(dev, &fci, null, &fence) != .success) return error.VkFenceFailed;
    defer destroy_fence(dev, fence, null);

    const submit = [_]vk.SubmitInfo{.{ .commandBufferCount = 1, .pCommandBuffers = @ptrCast(&cmd_buf) }};
    if (q_submit(queue, 1, &submit, fence) != .success) return error.VkSubmitFailed;
    _ = wait_fences(dev, 1, @ptrCast(&fence), vk.TRUE, std.math.maxInt(u64));

    // 7. Read back GPU-rendered framebuffer pixels!
    var mapped: ?*anyopaque = null;
    if (map_mem(dev, rb_mem, 0, fb_bytes, 0, &mapped) != .success or mapped == null) return error.VkMapFailed;
    defer unmap_mem(dev, rb_mem);

    const pixels: [*]const u8 = @ptrCast(mapped.?);
    const corner_rgba = [4]u8{ pixels[0], pixels[1], pixels[2], pixels[3] };
    const cx = width / 2;
    const cy = height / 2;
    const center_off = (@as(usize, cy) * @as(usize, width) + @as(usize, cx)) * 4;
    const center_rgba = [4]u8{
        pixels[center_off + 0],
        pixels[center_off + 1],
        pixels[center_off + 2],
        pixels[center_off + 3],
    };

    var lit_pixels: u32 = 0;
    const total_px = @as(usize, width) * @as(usize, height);
    for (0..total_px) |i| {
        const off = i * 4;
        if (pixels[off + 0] != corner_rgba[0] or pixels[off + 1] != corner_rgba[1] or pixels[off + 2] != corner_rgba[2]) {
            lit_pixels += 1;
        }
    }

    return .{
        .width = width,
        .height = height,
        .center_rgba = center_rgba,
        .corner_rgba = corner_rgba,
        .lit_pixels = lit_pixels,
        .vs_spirv_words = @intCast(vs_spv.len),
        .ps_spirv_words = @intCast(ps_spv.len),
    };
}

test "Bitters 3D cube DXBC shaders compile cleanly to validated SPIR-V 1.6" {
    const vs_dxbc = try buildCubeVertexShaderDxbc(std.testing.allocator);
    defer std.testing.allocator.free(vs_dxbc);
    const ps_dxbc = try buildCubePixelShaderDxbc(std.testing.allocator);
    defer std.testing.allocator.free(ps_dxbc);

    const vs_spv = try shader.compileDxbcToSpirv(std.testing.allocator, vs_dxbc);
    defer std.testing.allocator.free(vs_spv);
    const ps_spv = try shader.compileDxbcToSpirv(std.testing.allocator, ps_dxbc);
    defer std.testing.allocator.free(ps_spv);

    try std.testing.expectEqual(@as(u32, 0x0723_0203), vs_spv[0]);
    try std.testing.expectEqual(@as(u32, 0x0001_0600), vs_spv[1]);
    try std.testing.expectEqual(@as(u32, 0x0723_0203), ps_spv[0]);
    try std.testing.expectEqual(@as(u32, 0x0001_0600), ps_spv[1]);

    try shader.spirv.validateWithSpirvVal(std.testing.allocator, vs_spv, "cube_vs");
    try shader.spirv.validateWithSpirvVal(std.testing.allocator, ps_spv, "cube_ps");
}
