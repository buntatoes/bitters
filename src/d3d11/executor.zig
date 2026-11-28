// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Persistent Vulkan 1.3 / 1.4 GPU device and general-purpose Direct3D 11
// draw executor (arbitrary DXBC->SPIR-V 1.6 shaders, input layouts, vertex/index/
// constant buffers, 2D textures + samplers, depth testing, and readback).

const std = @import("std");
const vk = @import("../vk/types.zig");
const vk_loader = @import("../vk/loader.zig");
const vk_vendor = @import("../vk/vendor.zig");
const barriers = @import("../vk/barriers.zig");
const dxgi = @import("../dxgi/types.zig");
const ir = @import("../shader/ir.zig");
const d3d = @import("types.zig");
const res = @import("resources.zig");

pub const MAX_BOUND_VBS = 16;
pub const MAX_BOUND_CBS = 14;
pub const MAX_BOUND_SRVS = 8;

pub const DrawState = struct {
    indexed: bool = false,
    count: u32 = 0,
    start: u32 = 0,
    base_vertex: i32 = 0,
    topology: d3d.D3D_PRIMITIVE_TOPOLOGY = .TRIANGLELIST,
    vs: *const res.Shader,
    ps: *const res.Shader,
    il: ?*const res.StateObject = null,
    vbs: [MAX_BOUND_VBS]?*res.Buffer = @splat(null),
    vb_strides: [MAX_BOUND_VBS]u32 = @splat(0),
    vb_offsets: [MAX_BOUND_VBS]u32 = @splat(0),
    ib: ?*res.Buffer = null,
    ib_format: dxgi.DXGI_FORMAT = .R16_UINT,
    ib_offset: u32 = 0,
    vs_cbs: [MAX_BOUND_CBS]?*res.Buffer = @splat(null),
    ps_cbs: [MAX_BOUND_CBS]?*res.Buffer = @splat(null),
    ps_srvs: [MAX_BOUND_SRVS]?*res.View = @splat(null),
    ps_samplers: [MAX_BOUND_SRVS]?*res.StateObject = @splat(null),
    rtv_tex: *res.Texture2D,
    dsv_tex: ?*res.Texture2D = null,
    rasterizer: ?*const res.StateObject = null,
    depth_stencil: ?*const res.StateObject = null,
    blend: ?*const res.StateObject = null,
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
        else => 1,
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
    size: u64 = 0,
};

const TempImage = struct {
    img: vk.Image = vk.NULL_HANDLE,
    mem: vk.DeviceMemory = vk.NULL_HANDLE,
    view: vk.ImageView = vk.NULL_HANDLE,
    staging: TempBuffer = .{},
    width: u32 = 0,
    height: u32 = 0,
};

pub const GpuDevice = struct {
    loader: vk_loader.Loader,
    instance: vk.Instance = null,
    phys_dev: vk.PhysicalDevice = null,
    mem_props: vk.PhysicalDeviceMemoryProperties = .{},
    dev: vk.Device = null,
    queue: vk.Queue = null,
    queue_family: u32 = 0,
    cmd_pool: vk.CommandPool = vk.NULL_HANDLE,
    fence: vk.Fence = vk.NULL_HANDLE,
    vendor_profile: ?vk_vendor.VendorProfile = null,

    pub fn create() ?*GpuDevice {
        var ldr = vk_loader.Loader.loadSystem() orelse return null;
        const create_inst = ldr.vkCreateInstance orelse return null;
        const enum_devs = ldr.vkEnumeratePhysicalDevices orelse return null;
        const get_mem_props = ldr.vkGetPhysicalDeviceMemoryProperties orelse return null;
        const create_dev = ldr.vkCreateDevice orelse return null;
        const get_q = ldr.vkGetDeviceQueue orelse return null;
        const create_cp = ldr.vkCreateCommandPool orelse return null;
        const create_fence = ldr.vkCreateFence orelse return null;

        const self = std.heap.page_allocator.create(GpuDevice) catch return null;
        self.* = .{ .loader = ldr };

        const app_info = vk.ApplicationInfo{
            .pApplicationName = "Bitters D3D11",
            .pEngineName = "Bitters",
            .apiVersion = vk.API_VERSION_1_3,
        };
        const ici = vk.InstanceCreateInfo{ .pApplicationInfo = &app_info };
        if (create_inst(&ici, null, &self.instance) != .success or self.instance == null) {
            std.heap.page_allocator.destroy(self);
            return null;
        }
        ldr.loadInstanceFns(self.instance);
        self.loader = ldr;

        var dev_count: u32 = 1;
        if (enum_devs(self.instance, &dev_count, @ptrCast(&self.phys_dev)) != .success or self.phys_dev == null) {
            self.destroy();
            return null;
        }
        get_mem_props(self.phys_dev, &self.mem_props);

        if (ldr.vkGetPhysicalDeviceProperties) |get_props| {
            var props = vk.PhysicalDeviceProperties{};
            get_props(self.phys_dev, &props);
            self.vendor_profile = vk_vendor.computeProfile(
                props.vendorID,
                props.deviceID,
                props.apiVersion,
                @enumFromInt(@intFromEnum(props.deviceType)),
                self.mem_props,
            );
        }

        const prio = [_]f32{1.0};
        const qci = [_]vk.DeviceQueueCreateInfo{.{
            .queueFamilyIndex = 0,
            .queueCount = 1,
            .pQueuePriorities = &prio,
        }};
        var vk13 = vk.PhysicalDeviceVulkan13Features{
            .synchronization2 = vk.TRUE,
            .dynamicRendering = vk.TRUE,
        };
        const dci = vk.DeviceCreateInfo{
            .pNext = &vk13,
            .queueCreateInfoCount = 1,
            .pQueueCreateInfos = &qci,
        };
        if (create_dev(self.phys_dev, &dci, null, &self.dev) != .success or self.dev == null) {
            self.destroy();
            return null;
        }
        get_q(self.dev, 0, 0, &self.queue);

        const cpci = vk.CommandPoolCreateInfo{
            .flags = 2, // RESET_COMMAND_BUFFER_BIT
            .queueFamilyIndex = 0,
        };
        if (create_cp(self.dev, &cpci, null, &self.cmd_pool) != .success) {
            self.destroy();
            return null;
        }

        const fci = vk.FenceCreateInfo{};
        if (create_fence(self.dev, &fci, null, &self.fence) != .success) {
            self.destroy();
            return null;
        }

        return self;
    }

    pub fn destroy(self: *GpuDevice) void {
        if (self.dev) |dev| {
            if (self.loader.vkDeviceWaitIdle) |wait| _ = wait(dev);
            if (self.fence != vk.NULL_HANDLE) {
                if (self.loader.vkDestroyFence) |d| d(dev, self.fence, null);
            }
            if (self.cmd_pool != vk.NULL_HANDLE) {
                if (self.loader.vkDestroyCommandPool) |d| d(dev, self.cmd_pool, null);
            }
            if (self.loader.vkDestroyDevice) |d| d(dev, null);
        }
        if (self.instance) |inst| {
            if (self.loader.vkDestroyInstance) |d| d(inst, null);
        }
        std.heap.page_allocator.destroy(self);
    }

    fn createHostBuffer(self: *GpuDevice, usage: u32, data: ?[]const u8, min_size: u64) !TempBuffer {
        const create_buf = self.loader.vkCreateBuffer orelse return error.MissingVulkanFn;
        const get_req = self.loader.vkGetBufferMemoryRequirements orelse return error.MissingVulkanFn;
        const alloc_mem = self.loader.vkAllocateMemory orelse return error.MissingVulkanFn;
        const bind_buf = self.loader.vkBindBufferMemory orelse return error.MissingVulkanFn;
        const map_mem = self.loader.vkMapMemory orelse return error.MissingVulkanFn;
        const unmap_mem = self.loader.vkUnmapMemory orelse return error.MissingVulkanFn;

        const data_len: u64 = if (data) |d| d.len else 0;
        const size: u64 = @max(@max(data_len, min_size), 16);
        var tb = TempBuffer{ .size = size };

        const bci = vk.BufferCreateInfo{ .size = size, .usage = usage };
        if (create_buf(self.dev, &bci, null, &tb.buf) != .success) return error.VkBufferFailed;
        errdefer self.destroyTempBuffer(&tb);

        var req = vk.MemoryRequirements{};
        get_req(self.dev, tb.buf, &req);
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
        if (tb.mem != vk.NULL_HANDLE) {
            if (self.loader.vkFreeMemory) |f| f(self.dev, tb.mem, null);
            tb.mem = vk.NULL_HANDLE;
        }
    }

    fn createImage2D(self: *GpuDevice, width: u32, height: u32, fmt: vk.Format, usage: u32, aspect: u32) !TempImage {
        const create_img = self.loader.vkCreateImage orelse return error.MissingVulkanFn;
        const get_req = self.loader.vkGetImageMemoryRequirements orelse return error.MissingVulkanFn;
        const alloc_mem = self.loader.vkAllocateMemory orelse return error.MissingVulkanFn;
        const bind_img = self.loader.vkBindImageMemory orelse return error.MissingVulkanFn;
        const create_iv = self.loader.vkCreateImageView orelse return error.MissingVulkanFn;

        var ti = TempImage{ .width = width, .height = height };
        const ici = vk.ImageCreateInfo{
            .format = fmt,
            .extent = .{ .width = width, .height = height, .depth = 1 },
            .usage = usage,
        };
        if (create_img(self.dev, &ici, null, &ti.img) != .success) return error.VkImageFailed;
        errdefer self.destroyTempImage(&ti);

        var req = vk.MemoryRequirements{};
        get_req(self.dev, ti.img, &req);
        const mt = findMemoryType(&self.mem_props, req.memoryTypeBits, vk.MemoryPropertyFlags.DEVICE_LOCAL) orelse
            findMemoryType(&self.mem_props, req.memoryTypeBits, 0) orelse return error.NoDeviceMemory;
        const mai = vk.MemoryAllocateInfo{ .allocationSize = req.size, .memoryTypeIndex = mt };
        if (alloc_mem(self.dev, &mai, null, &ti.mem) != .success) return error.VkAllocFailed;
        if (bind_img(self.dev, ti.img, ti.mem, 0) != .success) return error.VkBindFailed;

        const ivci = vk.ImageViewCreateInfo{
            .image = ti.img,
            .format = fmt,
            .subresourceRange = .{ .aspectMask = aspect, .levelCount = 1, .layerCount = 1 },
        };
        if (create_iv(self.dev, &ivci, null, &ti.view) != .success) return error.VkImageViewFailed;
        return ti;
    }

    fn destroyTempImage(self: *GpuDevice, ti: *TempImage) void {
        if (ti.view != vk.NULL_HANDLE) {
            if (self.loader.vkDestroyImageView) |d| d(self.dev, ti.view, null);
            ti.view = vk.NULL_HANDLE;
        }
        if (ti.img != vk.NULL_HANDLE) {
            if (self.loader.vkDestroyImage) |d| d(self.dev, ti.img, null);
            ti.img = vk.NULL_HANDLE;
        }
        if (ti.mem != vk.NULL_HANDLE) {
            if (self.loader.vkFreeMemory) |f| f(self.dev, ti.mem, null);
            ti.mem = vk.NULL_HANDLE;
        }
        self.destroyTempBuffer(&ti.staging);
    }

    pub fn executeDraw(self: *GpuDevice, state: *const DrawState) !void {
        const vs_spv = state.vs.spirvWords();
        const ps_spv = state.ps.spirvWords();
        if (vs_spv.len == 0 or ps_spv.len == 0) return error.NoSpirv;
        if (state.count == 0) return;

        const width = state.rtv_tex.desc.Width;
        const height = state.rtv_tex.desc.Height;
        if (width == 0 or height == 0) return;

        const create_sh = self.loader.vkCreateShaderModule orelse return error.MissingVulkanFn;
        const destroy_sh = self.loader.vkDestroyShaderModule orelse return error.MissingVulkanFn;
        const create_dsl = self.loader.vkCreateDescriptorSetLayout orelse return error.MissingVulkanFn;
        const destroy_dsl = self.loader.vkDestroyDescriptorSetLayout orelse return error.MissingVulkanFn;
        const create_dp = self.loader.vkCreateDescriptorPool orelse return error.MissingVulkanFn;
        const destroy_dp = self.loader.vkDestroyDescriptorPool orelse return error.MissingVulkanFn;
        const alloc_ds = self.loader.vkAllocateDescriptorSets orelse return error.MissingVulkanFn;
        const update_ds = self.loader.vkUpdateDescriptorSets orelse return error.MissingVulkanFn;
        const create_pl = self.loader.vkCreatePipelineLayout orelse return error.MissingVulkanFn;
        const destroy_pl = self.loader.vkDestroyPipelineLayout orelse return error.MissingVulkanFn;
        const create_gp = self.loader.vkCreateGraphicsPipelines orelse return error.MissingVulkanFn;
        const destroy_gp = self.loader.vkDestroyPipeline orelse return error.MissingVulkanFn;
        const alloc_cb = self.loader.vkAllocateCommandBuffers orelse return error.MissingVulkanFn;
        const begin_cb = self.loader.vkBeginCommandBuffer orelse return error.MissingVulkanFn;
        const end_cb = self.loader.vkEndCommandBuffer orelse return error.MissingVulkanFn;
        const cmd_begin_rend = self.loader.vkCmdBeginRendering orelse return error.MissingVulkanFn;
        const cmd_end_rend = self.loader.vkCmdEndRendering orelse return error.MissingVulkanFn;
        const cmd_bind_pipe = self.loader.vkCmdBindPipeline orelse return error.MissingVulkanFn;
        const cmd_bind_ds = self.loader.vkCmdBindDescriptorSets orelse return error.MissingVulkanFn;
        const cmd_vp = self.loader.vkCmdSetViewport orelse return error.MissingVulkanFn;
        const cmd_sc = self.loader.vkCmdSetScissor orelse return error.MissingVulkanFn;
        const cmd_vb = self.loader.vkCmdBindVertexBuffers orelse return error.MissingVulkanFn;
        const cmd_ib = self.loader.vkCmdBindIndexBuffer orelse return error.MissingVulkanFn;
        const cmd_draw = self.loader.vkCmdDraw orelse return error.MissingVulkanFn;
        const cmd_draw_idx = self.loader.vkCmdDrawIndexed orelse return error.MissingVulkanFn;
        const cmd_copy_i2b = self.loader.vkCmdCopyImageToBuffer orelse return error.MissingVulkanFn;
        const cmd_copy_b2i = self.loader.vkCmdCopyBufferToImage orelse return error.MissingVulkanFn;
        const cmd_barrier2 = self.loader.vkCmdPipelineBarrier2 orelse return error.MissingVulkanFn;
        const q_submit = self.loader.vkQueueSubmit orelse return error.MissingVulkanFn;
        const wait_fences = self.loader.vkWaitForFences orelse return error.MissingVulkanFn;
        const map_mem = self.loader.vkMapMemory orelse return error.MissingVulkanFn;
        const unmap_mem = self.loader.vkUnmapMemory orelse return error.MissingVulkanFn;

        // 1. Shader modules from already-compiled DXBC -> SPIR-V 1.6 words.
        var vs_mod: vk.ShaderModule = vk.NULL_HANDLE;
        var ps_mod: vk.ShaderModule = vk.NULL_HANDLE;
        const vs_smci = vk.ShaderModuleCreateInfo{ .codeSize = vs_spv.len * 4, .pCode = vs_spv.ptr };
        const ps_smci = vk.ShaderModuleCreateInfo{ .codeSize = ps_spv.len * 4, .pCode = ps_spv.ptr };
        if (create_sh(self.dev, &vs_smci, null, &vs_mod) != .success) return error.VkShaderFailed;
        defer destroy_sh(self.dev, vs_mod, null);
        if (create_sh(self.dev, &ps_smci, null, &ps_mod) != .success) return error.VkShaderFailed;
        defer destroy_sh(self.dev, ps_mod, null);

        // 2. Upload vertex buffers & index buffer.
        var vk_vbs: [MAX_BOUND_VBS]TempBuffer = @splat(.{});
        defer for (&vk_vbs) |*b| self.destroyTempBuffer(b);
        var bound_vb_handles: [MAX_BOUND_VBS]vk.Buffer = @splat(vk.NULL_HANDLE);
        var bound_vb_offs: [MAX_BOUND_VBS]u64 = @splat(0);
        var max_vb_slot: u32 = 0;

        for (0..MAX_BOUND_VBS) |s| {
            if (state.vbs[s]) |vb| {
                vk_vbs[s] = try self.createHostBuffer(vk.BufferUsageFlags.VERTEX_BUFFER, vb.slice(), vb.desc.ByteWidth);
                bound_vb_handles[s] = vk_vbs[s].buf;
                bound_vb_offs[s] = state.vb_offsets[s];
                max_vb_slot = @intCast(s + 1);
            }
        }

        var vk_ib = TempBuffer{};
        defer self.destroyTempBuffer(&vk_ib);
        if (state.indexed) {
            const ib = state.ib orelse return error.MissingIndexBuffer;
            vk_ib = try self.createHostBuffer(vk.BufferUsageFlags.INDEX_BUFFER, ib.slice(), ib.desc.ByteWidth);
        }

        // 3. Upload constant buffers (b0..b13), sampled textures (t0..t7), and samplers (s0..s7).
        var dsl_bindings: [MAX_BOUND_CBS + MAX_BOUND_SRVS * 2]vk.DescriptorSetLayoutBinding = undefined;
        var dsl_count: u32 = 0;

        var vk_cbs: [MAX_BOUND_CBS]TempBuffer = @splat(.{});
        defer for (&vk_cbs) |*b| self.destroyTempBuffer(b);
        var cb_infos: [MAX_BOUND_CBS]vk.DescriptorBufferInfo = @splat(.{});

        var vk_srvs: [MAX_BOUND_SRVS]TempImage = @splat(.{});
        defer for (&vk_srvs) |*im| self.destroyTempImage(im);
        var srv_infos: [MAX_BOUND_SRVS]vk.DescriptorImageInfo = @splat(.{});

        var vk_samps: [MAX_BOUND_SRVS]vk.Sampler = @splat(vk.NULL_HANDLE);
        defer for (vk_samps) |s| {
            if (s != vk.NULL_HANDLE) {
                if (self.loader.vkDestroySampler) |d| d(self.dev, s, null);
            }
        };
        var samp_infos: [MAX_BOUND_SRVS]vk.DescriptorImageInfo = @splat(.{});

        var writes: [MAX_BOUND_CBS + MAX_BOUND_SRVS * 2]vk.WriteDescriptorSet = undefined;
        var write_count: u32 = 0;
        var ubo_count: u32 = 0;
        var img_count: u32 = 0;
        var samp_count: u32 = 0;

        for (0..MAX_BOUND_CBS) |slot| {
            const cb = state.vs_cbs[slot] orelse state.ps_cbs[slot] orelse continue;
            vk_cbs[slot] = try self.createHostBuffer(vk.BufferUsageFlags.UNIFORM_BUFFER, cb.slice(), cb.desc.ByteWidth);
            cb_infos[slot] = .{ .buffer = vk_cbs[slot].buf, .offset = 0, .range = vk_cbs[slot].size };
            dsl_bindings[dsl_count] = .{
                .binding = ir.BindingBase.cbuffer + @as(u32, @intCast(slot)),
                .descriptorType = .uniform_buffer,
                .descriptorCount = 1,
                .stageFlags = vk.ShaderStageFlags.VERTEX | vk.ShaderStageFlags.FRAGMENT,
            };
            dsl_count += 1;
            writes[write_count] = .{
                .dstBinding = ir.BindingBase.cbuffer + @as(u32, @intCast(slot)),
                .descriptorCount = 1,
                .descriptorType = .uniform_buffer,
                .pBufferInfo = @ptrCast(&cb_infos[slot]),
            };
            write_count += 1;
            ubo_count += 1;
        }

        const Header = extern struct { lpVtbl: usize, tag: res.ResourceTag };
        for (0..MAX_BOUND_SRVS) |slot| {
            if (state.ps_srvs[slot]) |srv| {
                if (srv.resource) |r_unk| {
                    const hdr: *const Header = @ptrCast(@alignCast(r_unk));
                    if (hdr.tag == .texture2d) {
                        const tex: *res.Texture2D = @ptrCast(@alignCast(r_unk));
                        const vk_fmt = dxgi.toVkFormat(tex.desc.Format);
                        const use_fmt: vk.Format = if (vk_fmt == .undefined) .r8g8b8a8_unorm else vk_fmt;
                        vk_srvs[slot] = try self.createImage2D(
                            tex.desc.Width,
                            tex.desc.Height,
                            use_fmt,
                            vk.ImageUsageFlags.SAMPLED | vk.ImageUsageFlags.TRANSFER_DST,
                            vk.ImageAspectFlags.COLOR,
                        );
                        vk_srvs[slot].staging = try self.createHostBuffer(vk.BufferUsageFlags.TRANSFER_SRC, tex.slice(), tex.slice().len);
                        srv_infos[slot] = .{
                            .imageView = vk_srvs[slot].view,
                            .imageLayout = .shader_read_only_optimal,
                        };
                        dsl_bindings[dsl_count] = .{
                            .binding = ir.BindingBase.srv + @as(u32, @intCast(slot)),
                            .descriptorType = .sampled_image,
                            .descriptorCount = 1,
                            .stageFlags = vk.ShaderStageFlags.FRAGMENT | vk.ShaderStageFlags.VERTEX,
                        };
                        dsl_count += 1;
                        writes[write_count] = .{
                            .dstBinding = ir.BindingBase.srv + @as(u32, @intCast(slot)),
                            .descriptorCount = 1,
                            .descriptorType = .sampled_image,
                            .pImageInfo = @ptrCast(&srv_infos[slot]),
                        };
                        write_count += 1;
                        img_count += 1;
                    }
                }
            }

            const want_sampler = state.ps_samplers[slot] != null or vk_srvs[slot].img != vk.NULL_HANDLE;
            if (want_sampler) {
                if (self.loader.vkCreateSampler) |create_samp| {
                    const sd: d3d.D3D11_SAMPLER_DESC = if (state.ps_samplers[slot]) |so| so.sampler_desc else .{};
                    const flt = d3dFilterToVk(sd.Filter);
                    const sci = vk.SamplerCreateInfo{
                        .magFilter = flt.mag,
                        .minFilter = flt.min,
                        .mipmapMode = flt.mip,
                        .addressModeU = d3dAddressModeToVk(sd.AddressU),
                        .addressModeV = d3dAddressModeToVk(sd.AddressV),
                        .addressModeW = d3dAddressModeToVk(sd.AddressW),
                        .mipLodBias = sd.MipLODBias,
                    };
                    if (create_samp(self.dev, &sci, null, &vk_samps[slot]) == .success) {
                        samp_infos[slot] = .{ .sampler = vk_samps[slot] };
                        dsl_bindings[dsl_count] = .{
                            .binding = ir.BindingBase.sampler + @as(u32, @intCast(slot)),
                            .descriptorType = .sampler,
                            .descriptorCount = 1,
                            .stageFlags = vk.ShaderStageFlags.FRAGMENT | vk.ShaderStageFlags.VERTEX,
                        };
                        dsl_count += 1;
                        writes[write_count] = .{
                            .dstBinding = ir.BindingBase.sampler + @as(u32, @intCast(slot)),
                            .descriptorCount = 1,
                            .descriptorType = .sampler,
                            .pImageInfo = @ptrCast(&samp_infos[slot]),
                        };
                        write_count += 1;
                        samp_count += 1;
                    }
                }
            }
        }

        // 4. Descriptor set layout, pool, set, and pipeline layout.
        var dsl: vk.DescriptorSetLayout = vk.NULL_HANDLE;
        var dpool: vk.DescriptorPool = vk.NULL_HANDLE;
        var dset: vk.DescriptorSet = vk.NULL_HANDLE;

        if (dsl_count > 0) {
            const dsl_ci = vk.DescriptorSetLayoutCreateInfo{
                .bindingCount = dsl_count,
                .pBindings = &dsl_bindings,
            };
            if (create_dsl(self.dev, &dsl_ci, null, &dsl) != .success) return error.VkDslFailed;
        }
        defer if (dsl != vk.NULL_HANDLE) destroy_dsl(self.dev, dsl, null);

        if (dsl_count > 0) {
            var pool_sizes: [3]vk.DescriptorPoolSize = undefined;
            var ps_count: u32 = 0;
            if (ubo_count > 0) {
                pool_sizes[ps_count] = .{ .type = .uniform_buffer, .descriptorCount = ubo_count };
                ps_count += 1;
            }
            if (img_count > 0) {
                pool_sizes[ps_count] = .{ .type = .sampled_image, .descriptorCount = img_count };
                ps_count += 1;
            }
            if (samp_count > 0) {
                pool_sizes[ps_count] = .{ .type = .sampler, .descriptorCount = samp_count };
                ps_count += 1;
            }
            const dpci = vk.DescriptorPoolCreateInfo{
                .maxSets = 1,
                .poolSizeCount = ps_count,
                .pPoolSizes = &pool_sizes,
            };
            if (create_dp(self.dev, &dpci, null, &dpool) != .success) return error.VkDpoolFailed;
        }
        defer if (dpool != vk.NULL_HANDLE) destroy_dp(self.dev, dpool, null);

        if (dsl_count > 0) {
            const dsai = vk.DescriptorSetAllocateInfo{
                .descriptorPool = dpool,
                .descriptorSetCount = 1,
                .pSetLayouts = @ptrCast(&dsl),
            };
            if (alloc_ds(self.dev, &dsai, @ptrCast(&dset)) != .success) return error.VkAllocDsFailed;
            for (0..write_count) |i| writes[i].dstSet = dset;
            update_ds(self.dev, write_count, &writes, 0, null);
        }

        const plci = vk.PipelineLayoutCreateInfo{
            .setLayoutCount = if (dsl != vk.NULL_HANDLE) 1 else 0,
            .pSetLayouts = if (dsl != vk.NULL_HANDLE) @ptrCast(&dsl) else null,
        };
        var pipe_layout: vk.PipelineLayout = vk.NULL_HANDLE;
        if (create_pl(self.dev, &plci, null, &pipe_layout) != .success) return error.VkPipeLayoutFailed;
        defer destroy_pl(self.dev, pipe_layout, null);

        // 5. Render target color image (+ optional depth image) and staging buffers.
        const raw_rt_fmt = dxgi.toVkFormat(state.rtv_tex.desc.Format);
        const rt_fmt: vk.Format = if (raw_rt_fmt == .undefined) .r8g8b8a8_unorm else raw_rt_fmt;
        var color_img = try self.createImage2D(
            width,
            height,
            rt_fmt,
            vk.ImageUsageFlags.COLOR_ATTACHMENT | vk.ImageUsageFlags.TRANSFER_SRC | vk.ImageUsageFlags.TRANSFER_DST,
            vk.ImageAspectFlags.COLOR,
        );
        defer self.destroyTempImage(&color_img);

        const fb_bytes: u64 = @as(u64, state.rtv_tex.row_pitch) * height;
        var readback_buf = try self.createHostBuffer(vk.BufferUsageFlags.TRANSFER_DST, null, fb_bytes);
        defer self.destroyTempBuffer(&readback_buf);

        const need_color_upload = !state.rtv_tex.pending_clear and state.rtv_tex.has_contents;
        if (need_color_upload) {
            color_img.staging = try self.createHostBuffer(vk.BufferUsageFlags.TRANSFER_SRC, state.rtv_tex.slice(), fb_bytes);
        }

        var has_depth = false;
        var depth_vk_img: vk.Image = vk.NULL_HANDLE;
        var depth_vk_view: vk.ImageView = vk.NULL_HANDLE;
        var depth_prev_layout: vk.ImageLayout = .undefined;
        var depth_load_op: vk.AttachmentLoadOp = .clear;
        if (state.dsv_tex) |dtex| {
            has_depth = true;
            if (dtex.vk_image == vk.NULL_HANDLE) {
                const ti = try self.createImage2D(
                    width,
                    height,
                    .d32_sfloat,
                    vk.ImageUsageFlags.DEPTH_STENCIL_ATTACHMENT,
                    vk.ImageAspectFlags.DEPTH,
                );
                dtex.vk_image = ti.img;
                dtex.vk_mem = ti.mem;
                dtex.vk_view = ti.view;
                dtex.vk_layout = .undefined;
            }
            depth_vk_img = dtex.vk_image;
            depth_vk_view = dtex.vk_view;
            depth_prev_layout = dtex.vk_layout;
            depth_load_op = if (!dtex.pending_clear and dtex.has_contents and dtex.vk_layout != .undefined) .load else .clear;
        }

        // 6. Vertex input layout from ID3D11InputLayout + bound VB strides.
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
                        .stride = if (state.vb_strides[slot] > 0) state.vb_strides[slot] else 32,
                        .inputRate = elem.instance_step,
                    };
                    v_bind_count += 1;
                }
            }
        }

        const stages = [_]vk.PipelineShaderStageCreateInfo{
            .{ .stage = vk.ShaderStageFlags.VERTEX, .module = vs_mod, .pName = "main" },
            .{ .stage = vk.ShaderStageFlags.FRAGMENT, .module = ps_mod, .pName = "main" },
        };
        const vi = vk.PipelineVertexInputStateCreateInfo{
            .vertexBindingDescriptionCount = v_bind_count,
            .pVertexBindingDescriptions = if (v_bind_count > 0) &v_bindings else null,
            .vertexAttributeDescriptionCount = v_attr_count,
            .pVertexAttributeDescriptions = if (v_attr_count > 0) &v_attrs else null,
        };
        const ia = vk.PipelineInputAssemblyStateCreateInfo{
            .topology = d3dTopologyToVk(state.topology),
        };
        const vp_state = vk.PipelineViewportStateCreateInfo{ .viewportCount = 1, .scissorCount = 1 };

        const rs_desc: d3d.D3D11_RASTERIZER_DESC = if (state.rasterizer) |r| r.rasterizer_desc else .{ .CullMode = 1 };
        const rs = vk.PipelineRasterizationStateCreateInfo{
            .polygonMode = if (rs_desc.FillMode == 2) 1 else 0,
            .cullMode = d3dCullModeToVk(rs_desc.CullMode),
            // Negative viewport height flips clip Y, so D3D CW front maps to Vulkan CCW.
            .frontFace = if (rs_desc.FrontCounterClockwise != 0) 1 else 0,
        };
        const ms = vk.PipelineMultisampleStateCreateInfo{};

        const ds_desc: d3d.D3D11_DEPTH_STENCIL_DESC = if (state.depth_stencil) |d| d.depth_stencil_desc else .{
            .DepthEnable = if (has_depth) 1 else 0,
            .DepthWriteMask = if (has_depth) 1 else 0,
            .DepthFunc = 2,
        };
        const ds = vk.PipelineDepthStencilStateCreateInfo{
            .depthTestEnable = if (has_depth and ds_desc.DepthEnable != 0) vk.TRUE else vk.FALSE,
            .depthWriteEnable = if (has_depth and ds_desc.DepthWriteMask != 0) vk.TRUE else vk.FALSE,
            .depthCompareOp = d3dCompareFuncToVk(ds_desc.DepthFunc),
        };

        const rt_blend = if (state.blend) |b| b.blend_desc.RenderTarget[0] else d3d.D3D11_RENDER_TARGET_BLEND_DESC{};
        const cb_att = [_]vk.PipelineColorBlendAttachmentState{.{
            .blendEnable = if (rt_blend.BlendEnable != 0) vk.TRUE else vk.FALSE,
            .srcColorBlendFactor = d3dBlendFactorToVk(rt_blend.SrcBlend),
            .dstColorBlendFactor = d3dBlendFactorToVk(rt_blend.DestBlend),
            .srcAlphaBlendFactor = d3dBlendFactorToVk(rt_blend.SrcBlendAlpha),
            .dstAlphaBlendFactor = d3dBlendFactorToVk(rt_blend.DestBlendAlpha),
            .colorWriteMask = rt_blend.RenderTargetWriteMask,
        }};
        const cb_state = vk.PipelineColorBlendStateCreateInfo{
            .attachmentCount = 1,
            .pAttachments = &cb_att,
        };
        const dyn_states = [_]vk.DynamicState{ .viewport, .scissor };
        const dyn = vk.PipelineDynamicStateCreateInfo{ .dynamicStateCount = 2, .pDynamicStates = &dyn_states };

        const color_fmts = [_]vk.Format{rt_fmt};
        const pipe_rend = vk.PipelineRenderingCreateInfo{
            .colorAttachmentCount = 1,
            .pColorAttachmentFormats = &color_fmts,
            .depthAttachmentFormat = if (has_depth) .d32_sfloat else .undefined,
        };
        const gpci = [_]vk.GraphicsPipelineCreateInfo{.{
            .pNext = &pipe_rend,
            .stageCount = 2,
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
        if (create_gp(self.dev, vk.NULL_HANDLE, 1, &gpci, null, @ptrCast(&pipeline)) != .success) return error.VkPipelineFailed;
        defer destroy_gp(self.dev, pipeline, null);

        // 7. Record Vulkan 1.3 Dynamic Rendering + Sync2 command buffer.
        const cbai = vk.CommandBufferAllocateInfo{ .commandPool = self.cmd_pool, .commandBufferCount = 1 };
        var cmd_buf: vk.CommandBuffer = null;
        if (alloc_cb(self.dev, &cbai, @ptrCast(&cmd_buf)) != .success or cmd_buf == null) return error.VkCmdBufFailed;
        defer if (self.loader.vkFreeCommandBuffers) |free_cb| free_cb(self.dev, self.cmd_pool, 1, @ptrCast(&cmd_buf));

        const cbbi = vk.CommandBufferBeginInfo{};
        if (begin_cb(cmd_buf, &cbbi) != .success) return error.VkBeginCmdFailed;

        var tracker = barriers.BarrierTracker.init(std.heap.page_allocator);
        defer tracker.deinit();

        // Upload bound SRV textures to GPU images.
        for (0..MAX_BOUND_SRVS) |slot| {
            if (vk_srvs[slot].img != vk.NULL_HANDLE) {
                _ = try tracker.transitionImage(vk_srvs[slot].img, vk.ImageAspectFlags.COLOR, .{
                    .layout = .transfer_dst_optimal,
                    .stage = vk.PipelineStageFlags2.COPY,
                    .access = vk.AccessFlags2.TRANSFER_WRITE,
                    .is_write = true,
                });
            }
        }
        if (need_color_upload) {
            _ = try tracker.transitionImage(color_img.img, vk.ImageAspectFlags.COLOR, .{
                .layout = .transfer_dst_optimal,
                .stage = vk.PipelineStageFlags2.COPY,
                .access = vk.AccessFlags2.TRANSFER_WRITE,
                .is_write = true,
            });
        }
        tracker.flush(cmd_buf, cmd_barrier2);

        for (0..MAX_BOUND_SRVS) |slot| {
            if (vk_srvs[slot].img != vk.NULL_HANDLE) {
                const region = [_]vk.BufferImageCopy{.{
                    .imageExtent = .{ .width = vk_srvs[slot].width, .height = vk_srvs[slot].height, .depth = 1 },
                }};
                cmd_copy_b2i(cmd_buf, vk_srvs[slot].staging.buf, vk_srvs[slot].img, .transfer_dst_optimal, 1, &region);
                _ = try tracker.transitionImage(vk_srvs[slot].img, vk.ImageAspectFlags.COLOR, .{
                    .layout = .shader_read_only_optimal,
                    .stage = vk.PipelineStageFlags2.FRAGMENT_SHADER,
                    .access = vk.AccessFlags2.SHADER_SAMPLED_READ,
                    .is_write = false,
                });
            }
        }
        if (need_color_upload) {
            const region = [_]vk.BufferImageCopy{.{
                .imageExtent = .{ .width = width, .height = height, .depth = 1 },
            }};
            cmd_copy_b2i(cmd_buf, color_img.staging.buf, color_img.img, .transfer_dst_optimal, 1, &region);
        }

        _ = try tracker.transitionImage(color_img.img, vk.ImageAspectFlags.COLOR, .{
            .layout = .color_attachment_optimal,
            .stage = vk.PipelineStageFlags2.COLOR_ATTACHMENT_OUTPUT,
            .access = vk.AccessFlags2.COLOR_ATTACHMENT_WRITE | vk.AccessFlags2.COLOR_ATTACHMENT_READ,
            .is_write = true,
        });
        if (has_depth and depth_prev_layout != .depth_stencil_attachment_optimal) {
            _ = try tracker.transitionImage(depth_vk_img, vk.ImageAspectFlags.DEPTH, .{
                .layout = .depth_stencil_attachment_optimal,
                .stage = vk.PipelineStageFlags2.EARLY_FRAGMENT_TESTS | vk.PipelineStageFlags2.LATE_FRAGMENT_TESTS,
                .access = vk.AccessFlags2.DEPTH_STENCIL_ATTACHMENT_WRITE | vk.AccessFlags2.DEPTH_STENCIL_ATTACHMENT_READ,
                .is_write = true,
            });
        }
        tracker.flush(cmd_buf, cmd_barrier2);

        const color_load: vk.AttachmentLoadOp = if (need_color_upload) .load else .clear;
        const clear_rgba: [4]f32 = if (state.rtv_tex.pending_clear) state.rtv_tex.clear_color else .{ 0, 0, 0, 1 };
        const color_att = [_]vk.RenderingAttachmentInfo{.{
            .imageView = color_img.view,
            .imageLayout = .color_attachment_optimal,
            .loadOp = color_load,
            .storeOp = .store,
            .clearValue = .{ .color = clear_rgba },
        }};

        var depth_att = vk.RenderingAttachmentInfo{
            .imageView = depth_vk_view,
            .imageLayout = .depth_stencil_attachment_optimal,
            .loadOp = depth_load_op,
            .storeOp = .store,
            .clearValue = .{ .depthStencil = .{
                .depth = if (state.dsv_tex) |dt| dt.clear_depth else 1.0,
                .stencil = 0,
            } },
        };

        const rend_info = vk.RenderingInfo{
            .renderArea = .{ .offset = .{ .x = 0, .y = 0 }, .extent = .{ .width = width, .height = height } },
            .layerCount = 1,
            .colorAttachmentCount = 1,
            .pColorAttachments = &color_att,
            .pDepthAttachment = if (has_depth) &depth_att else null,
        };
        cmd_begin_rend(cmd_buf, &rend_info);
        cmd_bind_pipe(cmd_buf, 0, pipeline);

        const d3d_vp = state.viewport orelse d3d.D3D11_VIEWPORT{
            .TopLeftX = 0,
            .TopLeftY = 0,
            .Width = @floatFromInt(width),
            .Height = @floatFromInt(height),
            .MinDepth = 0.0,
            .MaxDepth = 1.0,
        };
        const vp = [_]vk.Viewport{.{
            .x = d3d_vp.TopLeftX,
            .y = d3d_vp.TopLeftY + d3d_vp.Height,
            .width = d3d_vp.Width,
            .height = -d3d_vp.Height,
            .minDepth = d3d_vp.MinDepth,
            .maxDepth = d3d_vp.MaxDepth,
        }};
        const sc = [_]vk.Rect2D{if (state.scissor) |r| .{
            .offset = .{ .x = @max(r.left, 0), .y = @max(r.top, 0) },
            .extent = .{
                .width = @intCast(@max(r.right - r.left, 1)),
                .height = @intCast(@max(r.bottom - r.top, 1)),
            },
        } else .{ .extent = .{ .width = width, .height = height } }};
        cmd_vp(cmd_buf, 0, 1, &vp);
        cmd_sc(cmd_buf, 0, 1, &sc);

        if (dset != vk.NULL_HANDLE) {
            cmd_bind_ds(cmd_buf, 0, pipe_layout, 0, 1, @ptrCast(&dset), 0, null);
        }
        if (max_vb_slot > 0) {
            for (0..max_vb_slot) |s| {
                if (bound_vb_handles[s] != vk.NULL_HANDLE) {
                    cmd_vb(cmd_buf, @intCast(s), 1, @ptrCast(&bound_vb_handles[s]), @ptrCast(&bound_vb_offs[s]));
                }
            }
        }
        if (state.indexed) {
            const idx_ty: vk.IndexType = if (state.ib_format == .R32_UINT) .uint32 else .uint16;
            cmd_ib(cmd_buf, vk_ib.buf, state.ib_offset, idx_ty);
            cmd_draw_idx(cmd_buf, state.count, 1, state.start, state.base_vertex, 0);
        } else {
            cmd_draw(cmd_buf, state.count, 1, state.start, 0);
        }
        cmd_end_rend(cmd_buf);

        // Read back color framebuffer to host-visible staging buffer.
        _ = try tracker.transitionImage(color_img.img, vk.ImageAspectFlags.COLOR, .{
            .layout = .transfer_src_optimal,
            .stage = vk.PipelineStageFlags2.COPY,
            .access = vk.AccessFlags2.TRANSFER_READ,
            .is_write = false,
        });
        tracker.flush(cmd_buf, cmd_barrier2);

        const copy_color = [_]vk.BufferImageCopy{.{
            .imageExtent = .{ .width = width, .height = height, .depth = 1 },
        }};
        cmd_copy_i2b(cmd_buf, color_img.img, .transfer_src_optimal, readback_buf.buf, 1, &copy_color);
        _ = end_cb(cmd_buf);

        if (self.loader.vkResetFences) |rf| _ = rf(self.dev, 1, @ptrCast(&self.fence));
        const submit = [_]vk.SubmitInfo{.{ .commandBufferCount = 1, .pCommandBuffers = @ptrCast(&cmd_buf) }};
        if (q_submit(self.queue, 1, &submit, self.fence) != .success) return error.VkSubmitFailed;
        _ = wait_fences(self.dev, 1, @ptrCast(&self.fence), vk.TRUE, std.math.maxInt(u64));

        // Copy rendered framebuffer back to D3D11 Texture2D backing memory.
        var mapped: ?*anyopaque = null;
        if (map_mem(self.dev, readback_buf.mem, 0, fb_bytes, 0, &mapped) == .success and mapped != null) {
            const src: [*]const u8 = @ptrCast(mapped.?);
            const dst = state.rtv_tex.slice();
            const n = @min(dst.len, @as(usize, @intCast(fb_bytes)));
            @memcpy(dst[0..n], src[0..n]);
            unmap_mem(self.dev, readback_buf.mem);
        }
        state.rtv_tex.pending_clear = false;
        state.rtv_tex.has_contents = true;

        if (state.dsv_tex) |dtex| {
            dtex.vk_layout = .depth_stencil_attachment_optimal;
            dtex.pending_clear = false;
            dtex.has_contents = true;
        }
    }
};

test "D3D11 to Vulkan pipeline state conversions" {
    try std.testing.expectEqual(@as(u32, 3), d3dTopologyToVk(.TRIANGLELIST));
    try std.testing.expectEqual(@as(u32, 4), d3dTopologyToVk(.TRIANGLESTRIP));
    try std.testing.expectEqual(@as(u32, 2), d3dCullModeToVk(3));
    try std.testing.expectEqual(@as(u32, 1), d3dCompareFuncToVk(2));
    try std.testing.expectEqual(@as(u32, 6), d3dBlendFactorToVk(5));
    try std.testing.expectEqual(@as(u32, 0), d3dAddressModeToVk(1));
    const flt = d3dFilterToVk(0x15);
    try std.testing.expectEqual(@as(u32, 1), flt.min);
    try std.testing.expectEqual(@as(u32, 1), flt.mag);
    try std.testing.expectEqual(@as(u32, 1), flt.mip);
}
