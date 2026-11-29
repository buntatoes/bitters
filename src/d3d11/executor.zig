// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Persistent Vulkan 1.3 / 1.4 GPU device and frame-batched Direct3D 11 draw executor
// with persistent GPU buffers/images, shader module & pipeline hash caching,
// descriptor pooling, and on-demand CPU readback.

const std = @import("std");
const vk = @import("../vk/types.zig");
const vk_loader = @import("../vk/loader.zig");
const vk_vendor = @import("../vk/vendor.zig");
const barriers = @import("../vk/barriers.zig");
const dxgi = @import("../dxgi/types.zig");
const ir = @import("../shader/ir.zig");
const d3d = @import("types.zig");
const res = @import("resources.zig");
const trace = @import("trace.zig");

pub const MAX_BOUND_VBS = 16;
pub const MAX_BOUND_CBS = 14;
pub const MAX_BOUND_SRVS = 16;
const MAX_DRAWS_PER_BATCH: u32 = 4096;
const DESCRIPTOR_POOL_MAX_SETS: u32 = 8192;
const DYNAMIC_RING_SIZE: u64 = 32 * 1024 * 1024;
const DYNAMIC_RING_FALLBACK_SIZE: u64 = 8 * 1024 * 1024;
const DYNAMIC_RING_ALIGN: u64 = 256;
const DYNAMIC_RING_HEADROOM: u64 = 2 * 1024 * 1024;

pub const DrawState = struct {
    indexed: bool = false,
    count: u32 = 0,
    instance_count: u32 = 1,
    start: u32 = 0,
    base_vertex: i32 = 0,
    first_instance: u32 = 0,
    topology: d3d.D3D_PRIMITIVE_TOPOLOGY = .TRIANGLELIST,
    vs: *res.Shader,
    ps: *res.Shader,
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
    rtv_tex: *res.Texture2D,
    rtv_view: ?*res.View = null,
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

pub fn computePipelineKey(
    state: *const DrawState,
    rt_fmt: vk.Format,
    has_depth: bool,
    cb_mask: u32,
    srv_mask: u32,
    samp_mask: u32,
) u64 {
    var h: u64 = 0xCBF2_9CE4_8422_2325;
    h = mixHash(h, std.mem.readInt(u64, state.vs.blake3_key[0..8], .little));
    h = mixHash(h, std.mem.readInt(u64, state.ps.blake3_key[0..8], .little));
    h = mixHash(h, if (state.il) |il| il.state_hash else 0);
    h = mixHash(h, if (state.rasterizer) |r| r.state_hash else 0x1111);
    h = mixHash(h, if (state.depth_stencil) |d| d.state_hash else 0x2222);
    h = mixHash(h, if (state.blend) |b| b.state_hash else 0x3333);
    h = mixHash(h, @intFromEnum(state.topology));
    h = mixHash(h, @intFromEnum(rt_fmt));
    h = mixHash(h, if (has_depth) 1 else 0);
    h = mixHash(h, cb_mask);
    h = mixHash(h, (@as(u64, srv_mask) << 32) | samp_mask);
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
    cmd_pool: vk.CommandPool = vk.NULL_HANDLE,
    frame_cmd: vk.CommandBuffer = null,
    fence: vk.Fence = vk.NULL_HANDLE,
    desc_pool: vk.DescriptorPool = vk.NULL_HANDLE,
    desc_sets_used: u32 = 0,
    default_sampler: vk.Sampler = vk.NULL_HANDLE,
    vendor_profile: ?vk_vendor.VendorProfile = null,

    // Persistent dynamic upload ring buffer (eliminates mid-frame GPU stalls on Map/UpdateSubresource)
    ring_buf: vk.Buffer = vk.NULL_HANDLE,
    ring_mem: vk.DeviceMemory = vk.NULL_HANDLE,
    ring_mapped: ?[*]u8 = null,
    ring_size: u64 = 0,
    ring_offset: u64 = 0,

    // Frame batching state
    frame_active: bool = false,
    frame_submitted: bool = false,
    submit_epoch: u64 = 1,
    pending_draws: u32 = 0,
    frame_tracker: barriers.BarrierTracker,
    deferred_staging: std.ArrayListUnmanaged(TempBuffer) = .empty,

    // Pipeline cache keyed by combined shader + state + binding-mask hash
    pipeline_cache: std.AutoHashMapUnmanaged(u64, CachedPipeline) = .{},

    // Counters
    total_draws: u64 = 0,
    total_flushes: u64 = 0,
    pipeline_cache_hits: u64 = 0,
    pipeline_cache_misses: u64 = 0,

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
        const dev_exts = [_][*:0]const u8{"VK_KHR_swapchain"};
        var dev_ok = false;
        if (has_surface_ext) {
            const dci_wsi = vk.DeviceCreateInfo{
                .pNext = &vk13,
                .queueCreateInfoCount = 1,
                .pQueueCreateInfos = &qci,
                .enabledExtensionCount = dev_exts.len,
                .ppEnabledExtensionNames = &dev_exts,
            };
            if (create_dev(self.phys_dev, &dci_wsi, null, &self.dev) == .success and self.dev != null) {
                self.wsi_enabled = true;
                dev_ok = true;
            }
        }
        if (!dev_ok) {
            const dci = vk.DeviceCreateInfo{
                .pNext = &vk13,
                .queueCreateInfoCount = 1,
                .pQueueCreateInfos = &qci,
            };
            if (create_dev(self.phys_dev, &dci, null, &self.dev) != .success or self.dev == null) {
                self.destroy();
                return null;
            }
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

        const cbai = vk.CommandBufferAllocateInfo{ .commandPool = self.cmd_pool, .commandBufferCount = 1 };
        if (alloc_cb(self.dev, &cbai, @ptrCast(&self.frame_cmd)) != .success or self.frame_cmd == null) {
            self.destroy();
            return null;
        }

        const fci = vk.FenceCreateInfo{};
        if (create_fence(self.dev, &fci, null, &self.fence) != .success) {
            self.destroy();
            return null;
        }

        if (!self.createDescriptorPool()) {
            self.destroy();
            return null;
        }

        if (self.loader.vkCreateSampler) |cs| {
            const sci = vk.SamplerCreateInfo{};
            _ = cs(self.dev, &sci, null, &self.default_sampler);
        }

        self.initDynamicRing();

        return self;
    }

    fn initDynamicRing(self: *GpuDevice) void {
        const create_buf = self.loader.vkCreateBuffer orelse return;
        const get_req = self.loader.vkGetBufferMemoryRequirements orelse return;
        const alloc_mem = self.loader.vkAllocateMemory orelse return;
        const bind_buf = self.loader.vkBindBufferMemory orelse return;
        const map_mem = self.loader.vkMapMemory orelse return;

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
            self.ring_buf = buf;
            self.ring_mem = mem;
            self.ring_mapped = @ptrCast(mapped.?);
            self.ring_size = try_sz;
            self.ring_offset = 0;
            return;
        }
    }

    fn createDescriptorPool(self: *GpuDevice) bool {
        const create_dp = self.loader.vkCreateDescriptorPool orelse return false;
        const pool_sizes = [_]vk.DescriptorPoolSize{
            .{ .type = .uniform_buffer, .descriptorCount = DESCRIPTOR_POOL_MAX_SETS * 16 },
            .{ .type = .sampled_image, .descriptorCount = DESCRIPTOR_POOL_MAX_SETS * 16 },
            .{ .type = .sampler, .descriptorCount = DESCRIPTOR_POOL_MAX_SETS * 16 },
        };
        const dpci = vk.DescriptorPoolCreateInfo{
            .maxSets = DESCRIPTOR_POOL_MAX_SETS,
            .poolSizeCount = pool_sizes.len,
            .pPoolSizes = &pool_sizes,
        };
        if (create_dp(self.dev, &dpci, null, &self.desc_pool) != .success) return false;
        self.desc_sets_used = 0;
        return true;
    }

    pub fn destroy(self: *GpuDevice) void {
        if (self.frame_active) self.flushFrame();
        self.waitSubmittedFrame();
        if (self.dev) |dev| {
            if (self.loader.vkDeviceWaitIdle) |wait| _ = wait(dev);
            self.reclaimDeferredStaging();
            if (self.ring_mapped != null and self.ring_mem != vk.NULL_HANDLE) {
                if (self.loader.vkUnmapMemory) |um| um(dev, self.ring_mem);
                self.ring_mapped = null;
            }
            if (self.ring_buf != vk.NULL_HANDLE) {
                if (self.loader.vkDestroyBuffer) |d| d(dev, self.ring_buf, null);
                self.ring_buf = vk.NULL_HANDLE;
            }
            if (self.ring_mem != vk.NULL_HANDLE) {
                if (self.loader.vkFreeMemory) |f| f(dev, self.ring_mem, null);
                self.ring_mem = vk.NULL_HANDLE;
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
            if (self.desc_pool != vk.NULL_HANDLE) {
                if (self.loader.vkDestroyDescriptorPool) |d| d(dev, self.desc_pool, null);
            }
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
        self.deferred_staging.deinit(std.heap.page_allocator);
        self.frame_tracker.deinit();
        std.heap.page_allocator.destroy(self);
    }

    fn reclaimDeferredStaging(self: *GpuDevice) void {
        for (self.deferred_staging.items) |*tb| {
            self.destroyTempBuffer(tb);
        }
        self.deferred_staging.clearRetainingCapacity();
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

    /// Ensures a persistent, persistently-mapped host-coherent VkBuffer exists on a D3D11 Buffer.
    fn syncPersistentBuffer(self: *GpuDevice, buf: *res.Buffer) !vk.Buffer {
        const needed: u64 = @max(@as(u64, buf.desc.ByteWidth), 16);
        if (buf.vk_buffer == vk.NULL_HANDLE or buf.vk_capacity < needed) {
            const create_buf = self.loader.vkCreateBuffer orelse return error.MissingVulkanFn;
            const get_req = self.loader.vkGetBufferMemoryRequirements orelse return error.MissingVulkanFn;
            const alloc_mem = self.loader.vkAllocateMemory orelse return error.MissingVulkanFn;
            const bind_buf = self.loader.vkBindBufferMemory orelse return error.MissingVulkanFn;
            const map_mem = self.loader.vkMapMemory orelse return error.MissingVulkanFn;

            const all_usage = vk.BufferUsageFlags.VERTEX_BUFFER |
                vk.BufferUsageFlags.INDEX_BUFFER |
                vk.BufferUsageFlags.UNIFORM_BUFFER |
                vk.BufferUsageFlags.STORAGE_BUFFER |
                vk.BufferUsageFlags.TRANSFER_SRC |
                vk.BufferUsageFlags.TRANSFER_DST;

            var vk_buf: vk.Buffer = vk.NULL_HANDLE;
            const bci = vk.BufferCreateInfo{ .size = needed, .usage = all_usage };
            if (create_buf(self.dev, &bci, null, &vk_buf) != .success) return error.VkBufferFailed;

            var req = vk.MemoryRequirements{};
            get_req(self.dev, vk_buf, &req);
            const host_flags = vk.MemoryPropertyFlags.HOST_VISIBLE | vk.MemoryPropertyFlags.HOST_COHERENT;
            const mt = findMemoryType(&self.mem_props, req.memoryTypeBits, host_flags) orelse return error.NoHostMemory;
            var vk_mem: vk.DeviceMemory = vk.NULL_HANDLE;
            const mai = vk.MemoryAllocateInfo{ .allocationSize = req.size, .memoryTypeIndex = mt };
            if (alloc_mem(self.dev, &mai, null, &vk_mem) != .success) return error.VkAllocFailed;
            if (bind_buf(self.dev, vk_buf, vk_mem, 0) != .success) return error.VkBindFailed;

            var mapped: ?*anyopaque = null;
            if (map_mem(self.dev, vk_mem, 0, needed, 0, &mapped) != .success or mapped == null) return error.VkMapFailed;

            buf.vk_buffer = vk_buf;
            buf.vk_mem = vk_mem;
            buf.vk_mapped = @ptrCast(mapped.?);
            buf.vk_capacity = needed;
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
    };

    fn allocRingSlice(self: *GpuDevice, data: []const u8, min_size: u64) ?RingSlice {
        const mapped = self.ring_mapped orelse return null;
        if (self.ring_buf == vk.NULL_HANDLE or self.ring_size == 0) return null;
        const size: u64 = @max(@max(@as(u64, data.len), min_size), 16);
        const aligned_off = (self.ring_offset + (DYNAMIC_RING_ALIGN - 1)) & ~(DYNAMIC_RING_ALIGN - 1);
        if (aligned_off + size > self.ring_size) return null;
        const copy_n = @min(data.len, @as(usize, @intCast(size)));
        if (copy_n > 0) @memcpy(mapped[@intCast(aligned_off)..][0..copy_n], data[0..copy_n]);
        if (copy_n < size) @memset(mapped[@intCast(aligned_off + copy_n)..][0..@intCast(size - copy_n)], 0);
        self.ring_offset = aligned_off + size;
        return .{ .buf = self.ring_buf, .offset = aligned_off, .size = size };
    }

    const ResolvedBuffer = struct {
        buffer: vk.Buffer,
        base_offset: u64,
        capacity: u64,
    };

    /// Resolves a D3D11 Buffer for a draw call in the active command buffer without causing mid-frame GPU stalls.
    /// Static/clean buffers bind their persistent VkBuffer directly; dynamic or mid-frame updated buffers
    /// sub-allocate a non-overlapping slice from the persistent frame ring buffer.
    fn resolveBufferForDraw(self: *GpuDevice, buf: *res.Buffer) !ResolvedBuffer {
        const epoch = self.submit_epoch;
        const needed: u64 = @max(@as(u64, buf.desc.ByteWidth), 16);

        if (!buf.gpu_dirty) {
            if (buf.ring_epoch == epoch and self.ring_buf != vk.NULL_HANDLE) {
                return .{ .buffer = self.ring_buf, .base_offset = buf.ring_offset, .capacity = buf.ring_len };
            }
            if (!buf.vk_stale and buf.vk_buffer != vk.NULL_HANDLE and buf.vk_capacity >= needed) {
                buf.last_use_epoch = epoch;
                return .{ .buffer = buf.vk_buffer, .base_offset = 0, .capacity = buf.vk_capacity };
            }
            const vk_b = try self.syncPersistentBuffer(buf);
            return .{ .buffer = vk_b, .base_offset = 0, .capacity = buf.vk_capacity };
        }

        const in_flight = (buf.last_use_epoch == epoch);
        const prefer_ring = in_flight or buf.desc.Usage == .DYNAMIC or (buf.desc.BindFlags & 0x04) != 0;
        if (prefer_ring) {
            if (self.allocRingSlice(buf.slice(), needed)) |sl| {
                buf.ring_epoch = epoch;
                buf.ring_offset = sl.offset;
                buf.ring_len = sl.size;
                buf.gpu_dirty = false;
                buf.vk_stale = true;
                return .{ .buffer = sl.buf, .base_offset = sl.offset, .capacity = sl.size };
            }
            if (in_flight) {
                // Buffer already referenced this epoch and exceeds remaining ring capacity:
                // allocate a one-shot host buffer reclaimed after frame submission.
                const all_usage = vk.BufferUsageFlags.VERTEX_BUFFER |
                    vk.BufferUsageFlags.INDEX_BUFFER |
                    vk.BufferUsageFlags.UNIFORM_BUFFER |
                    vk.BufferUsageFlags.STORAGE_BUFFER |
                    vk.BufferUsageFlags.TRANSFER_SRC;
                const tb = try self.createHostBuffer(all_usage, buf.slice(), needed);
                try self.deferred_staging.append(std.heap.page_allocator, tb);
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
        const alloc_mem = self.loader.vkAllocateMemory orelse return error.MissingVulkanFn;
        const bind_img = self.loader.vkBindImageMemory orelse return error.MissingVulkanFn;
        const create_iv = self.loader.vkCreateImageView orelse return error.MissingVulkanFn;

        const raw_fmt = dxgi.toVkFormat(tex.desc.Format);
        const fmt: vk.Format = if (is_depth)
            .d32_sfloat
        else if (raw_fmt == .undefined)
            .r8g8b8a8_unorm
        else
            raw_fmt;

        const aspect: u32 = if (is_depth) vk.ImageAspectFlags.DEPTH else vk.ImageAspectFlags.COLOR;
        const is_rt = is_rt_target or (tex.desc.BindFlags & 0x20) != 0;
        const usage: u32 = if (is_depth)
            vk.ImageUsageFlags.DEPTH_STENCIL_ATTACHMENT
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
        const mt = findMemoryType(&self.mem_props, req.memoryTypeBits, vk.MemoryPropertyFlags.DEVICE_LOCAL) orelse
            findMemoryType(&self.mem_props, req.memoryTypeBits, 0) orelse return error.NoDeviceMemory;
        var mem: vk.DeviceMemory = vk.NULL_HANDLE;
        const mai = vk.MemoryAllocateInfo{ .allocationSize = req.size, .memoryTypeIndex = mt };
        if (alloc_mem(self.dev, &mai, null, &mem) != .success) return error.VkAllocFailed;
        if (bind_img(self.dev, img, mem, 0) != .success) return error.VkBindFailed;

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
        tex.vk_view = view;
        tex.vk_fmt = fmt;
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
        const words = sh.spirvWords();
        if (words.len == 0) return error.NoSpirv;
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
        const sci = vk.SamplerCreateInfo{
            .magFilter = flt.mag,
            .minFilter = flt.min,
            .mipmapMode = flt.mip,
            .addressModeU = d3dAddressModeToVk(sd.AddressU),
            .addressModeV = d3dAddressModeToVk(sd.AddressV),
            .addressModeW = d3dAddressModeToVk(sd.AddressW),
            .mipLodBias = sd.MipLODBias,
        };
        var s: vk.Sampler = vk.NULL_HANDLE;
        if (cs(self.dev, &sci, null, &s) == .success and s != vk.NULL_HANDLE) {
            so.vk_sampler = s;
            return s;
        }
        return self.default_sampler;
    }

    fn resetDescriptorPool(self: *GpuDevice) void {
        if (self.desc_sets_used == 0 or self.desc_pool == vk.NULL_HANDLE) return;
        if (self.loader.vkResetDescriptorPool) |rdp| {
            if (rdp(self.dev, self.desc_pool, 0) == .success) {
                self.desc_sets_used = 0;
                return;
            }
        }
        if (self.loader.vkDestroyDescriptorPool) |ddp| ddp(self.dev, self.desc_pool, null);
        self.desc_pool = vk.NULL_HANDLE;
        _ = self.createDescriptorPool();
    }

    /// Waits for an asynchronously submitted frame (e.g. from GPU-to-GPU Present) and recycles its
    /// staging buffers, dynamic upload ring, and descriptor pool before recording new commands.
    pub fn waitSubmittedFrame(self: *GpuDevice) void {
        if (!self.frame_submitted) return;
        if (self.loader.vkWaitForFences) |wait_fences| {
            _ = wait_fences(self.dev, 1, @ptrCast(&self.fence), vk.TRUE, std.math.maxInt(u64));
        }
        self.frame_submitted = false;
        self.ring_offset = 0;
        self.reclaimDeferredStaging();
        self.resetDescriptorPool();
    }

    fn ensureFrameActive(self: *GpuDevice) !void {
        self.waitSubmittedFrame();
        if (self.frame_active) return;
        const begin_cb = self.loader.vkBeginCommandBuffer orelse return error.MissingVulkanFn;
        if (self.total_flushes > 0) {
            if (self.loader.vkResetCommandBuffer) |rcb| {
                _ = rcb(self.frame_cmd, 0);
            }
        }
        const cbbi = vk.CommandBufferBeginInfo{ .flags = 0 };
        if (begin_cb(self.frame_cmd, &cbbi) != .success) return error.VkBeginCmdFailed;
        self.frame_active = true;
        self.pending_draws = 0;
    }

    /// Submits the currently batched command buffer to the GPU and waits for completion.
    pub fn flushFrame(self: *GpuDevice) void {
        if (!self.frame_active) {
            self.waitSubmittedFrame();
            return;
        }
        const end_cb = self.loader.vkEndCommandBuffer orelse return;
        const q_submit = self.loader.vkQueueSubmit orelse return;
        const wait_fences = self.loader.vkWaitForFences orelse return;

        _ = end_cb(self.frame_cmd);
        if (self.loader.vkResetFences) |rf| _ = rf(self.dev, 1, @ptrCast(&self.fence));
        const submit = [_]vk.SubmitInfo{.{ .commandBufferCount = 1, .pCommandBuffers = @ptrCast(&self.frame_cmd) }};
        if (q_submit(self.queue, 1, &submit, self.fence) == .success) {
            _ = wait_fences(self.dev, 1, @ptrCast(&self.fence), vk.TRUE, std.math.maxInt(u64));
        }

        self.frame_active = false;
        self.frame_submitted = false;
        self.pending_draws = 0;
        self.total_flushes += 1;
        self.submit_epoch += 1;
        self.ring_offset = 0;
        self.reclaimDeferredStaging();
        self.resetDescriptorPool();
    }

    fn uploadTextureData(self: *GpuDevice, tex: *res.Texture2D) !void {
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
            try self.deferred_staging.append(std.heap.page_allocator, stg);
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

        _ = end_cb(self.frame_cmd);
        if (self.loader.vkResetFences) |rf| _ = rf(self.dev, 1, @ptrCast(&self.fence));

        const wait_stage = [_]u32{0x0000_1000}; // VK_PIPELINE_STAGE_TRANSFER_BIT
        const submit = [_]vk.SubmitInfo{.{
            .waitSemaphoreCount = if (wait_sem != vk.NULL_HANDLE) 1 else 0,
            .pWaitSemaphores = if (wait_sem != vk.NULL_HANDLE) @ptrCast(&wait_sem) else null,
            .pWaitDstStageMask = if (wait_sem != vk.NULL_HANDLE) &wait_stage else null,
            .commandBufferCount = 1,
            .pCommandBuffers = @ptrCast(&self.frame_cmd),
            .signalSemaphoreCount = if (signal_sem != vk.NULL_HANDLE) 1 else 0,
            .pSignalSemaphores = if (signal_sem != vk.NULL_HANDLE) @ptrCast(&signal_sem) else null,
        }};
        if (q_submit(self.queue, 1, &submit, self.fence) != .success) {
            self.frame_active = false;
            self.frame_submitted = false;
            return false;
        }

        self.frame_active = false;
        self.frame_submitted = true;
        self.pending_draws = 0;
        self.total_flushes += 1;
        self.submit_epoch += 1;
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
        if (!tex.cpu_stale and !self.frame_active and !self.frame_submitted) return;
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

        var rb_buf = self.createHostBuffer(vk.BufferUsageFlags.TRANSFER_DST, null, fb_bytes) catch {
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

        var mapped: ?*anyopaque = null;
        if (map_mem(self.dev, rb_buf.mem, 0, fb_bytes, 0, &mapped) == .success and mapped != null) {
            const src: [*]const u8 = @ptrCast(mapped.?);
            const dst = tex.slice();
            const n = @min(dst.len, @as(usize, @intCast(fb_bytes)));
            @memcpy(dst[0..n], src[0..n]);
            unmap_mem(self.dev, rb_buf.mem);
        }
        tex.cpu_stale = false;
        tex.gpu_dirty = false;
        tex.has_contents = true;
    }

    /// Records a draw call into the active frame command buffer using cached pipelines & persistent GPU resources.
    pub fn recordDraw(self: *GpuDevice, state: *const DrawState) !void {
        if (state.count == 0 or state.instance_count == 0) return;
        const width = state.rtv_tex.desc.Width;
        const height = state.rtv_tex.desc.Height;
        if (width == 0 or height == 0) return;

        if (self.pending_draws >= MAX_DRAWS_PER_BATCH or
            self.desc_sets_used >= DESCRIPTOR_POOL_MAX_SETS - 16 or
            (self.ring_size > DYNAMIC_RING_HEADROOM and self.ring_size - self.ring_offset < DYNAMIC_RING_HEADROOM))
        {
            self.flushFrame();
        }

        const create_dsl = self.loader.vkCreateDescriptorSetLayout orelse return error.MissingVulkanFn;
        const alloc_ds = self.loader.vkAllocateDescriptorSets orelse return error.MissingVulkanFn;
        const update_ds = self.loader.vkUpdateDescriptorSets orelse return error.MissingVulkanFn;
        const create_pl = self.loader.vkCreatePipelineLayout orelse return error.MissingVulkanFn;
        const create_gp = self.loader.vkCreateGraphicsPipelines orelse return error.MissingVulkanFn;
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
        const cmd_barrier2 = self.loader.vkCmdPipelineBarrier2 orelse return error.MissingVulkanFn;

        const vs_mod = try self.ensureShaderModule(state.vs);
        const ps_mod = try self.ensureShaderModule(state.ps);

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

        // 2. Sync persistent VS + PS CBs, SRV textures, and samplers with stage-separated bindings.
        const max_descs = MAX_BOUND_CBS * 2 + MAX_BOUND_SRVS * 4;
        var dsl_bindings: [max_descs]vk.DescriptorSetLayoutBinding = undefined;
        var dsl_count: u32 = 0;
        var writes: [max_descs]vk.WriteDescriptorSet = undefined;
        var write_count: u32 = 0;

        var vs_cb_infos: [MAX_BOUND_CBS]vk.DescriptorBufferInfo = @splat(.{});
        var ps_cb_infos: [MAX_BOUND_CBS]vk.DescriptorBufferInfo = @splat(.{});
        var vs_srv_infos: [MAX_BOUND_SRVS]vk.DescriptorImageInfo = @splat(.{});
        var vs_samp_infos: [MAX_BOUND_SRVS]vk.DescriptorImageInfo = @splat(.{});
        var ps_srv_infos: [MAX_BOUND_SRVS]vk.DescriptorImageInfo = @splat(.{});
        var ps_samp_infos: [MAX_BOUND_SRVS]vk.DescriptorImageInfo = @splat(.{});

        var cb_mask: u32 = 0;
        var srv_mask: u32 = 0;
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

        const Header = extern struct { lpVtbl: usize, tag: res.ResourceTag };
        // Vertex Shader SRVs & Samplers (bindings 16..31 / 144..159)
        var vs_srv_textures: [MAX_BOUND_SRVS]?*res.Texture2D = @splat(null);
        for (0..MAX_BOUND_SRVS) |slot| {
            if (state.vs_srvs[slot]) |srv| {
                if (srv.resource) |r_unk| {
                    const hdr: *const Header = @ptrCast(@alignCast(r_unk));
                    if (hdr.tag == .texture2d) {
                        const tex: *res.Texture2D = @ptrCast(@alignCast(r_unk));
                        try self.ensurePersistentImage(tex, false, false);
                        vs_srv_textures[slot] = tex;
                        srv_mask |= (@as(u32, 1) << @intCast(slot + 16));

                        if (tex.pending_clear) {
                            try self.clearTextureIfPending(tex);
                        } else if (tex.gpu_dirty) {
                            try self.uploadTextureData(tex);
                        }
                        _ = try self.frame_tracker.transitionImage(tex.vk_image, vk.ImageAspectFlags.COLOR, .{
                            .layout = .shader_read_only_optimal,
                            .stage = vk.PipelineStageFlags2.VERTEX_SHADER,
                            .access = vk.AccessFlags2.SHADER_SAMPLED_READ,
                            .is_write = false,
                        });
                        tex.vk_layout = .shader_read_only_optimal;

                        const vs_iv = self.ensureViewImageView(srv, tex, false);
                        vs_srv_infos[slot] = .{ .imageView = vs_iv.view, .imageLayout = .shader_read_only_optimal };
                        const b = ir.BindingBase.srv + @as(u32, @intCast(slot));
                        dsl_bindings[dsl_count] = .{ .binding = b, .descriptorType = .sampled_image, .descriptorCount = 1, .stageFlags = vk.ShaderStageFlags.VERTEX };
                        dsl_count += 1;
                        writes[write_count] = .{ .dstBinding = b, .descriptorCount = 1, .descriptorType = .sampled_image, .pImageInfo = @ptrCast(&vs_srv_infos[slot]) };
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

        // Pixel Shader SRVs & Samplers (bindings 272..287 / 400..415)
        var srv_textures: [MAX_BOUND_SRVS]?*res.Texture2D = @splat(null);
        for (0..MAX_BOUND_SRVS) |slot| {
            if (state.ps_srvs[slot]) |srv| {
                if (srv.resource) |r_unk| {
                    const hdr: *const Header = @ptrCast(@alignCast(r_unk));
                    if (hdr.tag == .texture2d) {
                        const tex: *res.Texture2D = @ptrCast(@alignCast(r_unk));
                        try self.ensurePersistentImage(tex, false, false);
                        srv_textures[slot] = tex;
                        srv_mask |= (@as(u32, 1) << @intCast(slot));

                        if (tex.pending_clear) {
                            try self.clearTextureIfPending(tex);
                        } else if (tex.gpu_dirty) {
                            try self.uploadTextureData(tex);
                        }
                        _ = try self.frame_tracker.transitionImage(tex.vk_image, vk.ImageAspectFlags.COLOR, .{
                            .layout = .shader_read_only_optimal,
                            .stage = vk.PipelineStageFlags2.FRAGMENT_SHADER,
                            .access = vk.AccessFlags2.SHADER_SAMPLED_READ,
                            .is_write = false,
                        });
                        tex.vk_layout = .shader_read_only_optimal;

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

        // 3. Ensure persistent RTV color image (+ optional DSV depth image) exist in VRAM.
        try self.ensurePersistentImage(state.rtv_tex, false, true);
        const rt_iv = self.ensureViewImageView(state.rtv_view, state.rtv_tex, false);
        const rt_fmt: vk.Format = rt_iv.fmt;

        if (!state.rtv_tex.pending_clear and state.rtv_tex.gpu_dirty and state.rtv_tex.has_contents) {
            try self.uploadTextureData(state.rtv_tex);
        }

        const has_depth = state.dsv_tex != null;
        if (state.dsv_tex) |dtex| {
            try self.ensurePersistentImage(dtex, true, false);
            _ = try self.frame_tracker.transitionImage(dtex.vk_image, vk.ImageAspectFlags.DEPTH, .{
                .layout = .depth_stencil_attachment_optimal,
                .stage = vk.PipelineStageFlags2.EARLY_FRAGMENT_TESTS | vk.PipelineStageFlags2.LATE_FRAGMENT_TESTS,
                .access = vk.AccessFlags2.DEPTH_STENCIL_ATTACHMENT_WRITE | vk.AccessFlags2.DEPTH_STENCIL_ATTACHMENT_READ,
                .is_write = true,
            });
        }

        _ = try self.frame_tracker.transitionImage(state.rtv_tex.vk_image, vk.ImageAspectFlags.COLOR, .{
            .layout = .color_attachment_optimal,
            .stage = vk.PipelineStageFlags2.COLOR_ATTACHMENT_OUTPUT,
            .access = vk.AccessFlags2.COLOR_ATTACHMENT_WRITE | vk.AccessFlags2.COLOR_ATTACHMENT_READ,
            .is_write = true,
        });
        self.frame_tracker.flush(self.frame_cmd, cmd_barrier2);

        // 4. Lookup or build cached VkPipeline + VkPipelineLayout + VkDescriptorSetLayout!
        const pkey = computePipelineKey(state, rt_fmt, has_depth, cb_mask, srv_mask, samp_mask);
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
            const ia = vk.PipelineInputAssemblyStateCreateInfo{ .topology = d3dTopologyToVk(state.topology) };
            const vp_state = vk.PipelineViewportStateCreateInfo{ .viewportCount = 1, .scissorCount = 1 };

            const rs_desc: d3d.D3D11_RASTERIZER_DESC = if (state.rasterizer) |r| r.rasterizer_desc else .{ .CullMode = 1 };
            const rs = vk.PipelineRasterizationStateCreateInfo{
                .polygonMode = if (rs_desc.FillMode == 2) 1 else 0,
                .cullMode = d3dCullModeToVk(rs_desc.CullMode),
                // Negative viewport height preserves D3D11 screen-space winding:
                // VK_FRONT_FACE_COUNTER_CLOCKWISE = 0, VK_FRONT_FACE_CLOCKWISE = 1.
                .frontFace = if (rs_desc.FrontCounterClockwise != 0) 0 else 1,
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
                .colorBlendOp = d3dBlendOpToVk(rt_blend.BlendOp),
                .srcAlphaBlendFactor = d3dBlendFactorToVk(rt_blend.SrcBlendAlpha),
                .dstAlphaBlendFactor = d3dBlendFactorToVk(rt_blend.DestBlendAlpha),
                .alphaBlendOp = d3dBlendOpToVk(rt_blend.BlendOpAlpha),
                .colorWriteMask = rt_blend.RenderTargetWriteMask,
            }};
            const cb_state = vk.PipelineColorBlendStateCreateInfo{ .attachmentCount = 1, .pAttachments = &cb_att };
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
            const gp_res = create_gp(self.dev, vk.NULL_HANDLE, 1, &gpci, null, @ptrCast(&pipeline));
            if (gp_res != .success) {
                trace.log("bitters-vk: vkCreateGraphicsPipelines failed res={d} vs_len={d} ps_len={d}\n", .{ @intFromEnum(gp_res), state.vs.bytecode_len, state.ps.bytecode_len });
                return error.VkPipelineFailed;
            }

            const entry = CachedPipeline{ .dsl = dsl, .layout = pipe_layout, .pipeline = pipeline };
            try self.pipeline_cache.put(std.heap.page_allocator, pkey, entry);
            break :blk entry;
        };

        // 5. Allocate & update descriptor set from persistent frame pool.
        var dset: vk.DescriptorSet = vk.NULL_HANDLE;
        if (cached.dsl != vk.NULL_HANDLE and write_count > 0) {
            const dsai = vk.DescriptorSetAllocateInfo{
                .descriptorPool = self.desc_pool,
                .descriptorSetCount = 1,
                .pSetLayouts = @ptrCast(&cached.dsl),
            };
            if (alloc_ds(self.dev, &dsai, @ptrCast(&dset)) != .success) return error.VkAllocDsFailed;
            self.desc_sets_used += 1;
            for (0..write_count) |i| writes[i].dstSet = dset;
            update_ds(self.dev, write_count, &writes, 0, null);
        }

        // 6. Record Dynamic Rendering draw into active frame command buffer (NO submit/stall!).
        const color_load: vk.AttachmentLoadOp = if (state.rtv_tex.pending_clear or state.rtv_tex.vk_layout == .undefined)
            .clear
        else
            .load;
        const clear_rgba: [4]f32 = if (state.rtv_tex.pending_clear) state.rtv_tex.clear_color else .{ 0, 0, 0, 1 };
        const color_att = [_]vk.RenderingAttachmentInfo{.{
            .imageView = rt_iv.view,
            .imageLayout = .color_attachment_optimal,
            .loadOp = color_load,
            .storeOp = .store,
            .clearValue = .{ .color = clear_rgba },
        }};

        var depth_att = vk.RenderingAttachmentInfo{
            .imageView = if (state.dsv_tex) |dt| dt.vk_view else vk.NULL_HANDLE,
            .imageLayout = .depth_stencil_attachment_optimal,
            .loadOp = if (state.dsv_tex) |dt| (if (dt.pending_clear or dt.vk_layout == .undefined) .clear else .load) else .clear,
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
        cmd_begin_rend(self.frame_cmd, &rend_info);
        cmd_bind_pipe(self.frame_cmd, 0, cached.pipeline);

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
        const scissor_enabled = if (state.rasterizer) |r| r.rasterizer_desc.ScissorEnable != 0 else false;
        const sc = [_]vk.Rect2D{if (scissor_enabled) (if (state.scissor) |r| .{
            .offset = .{ .x = @max(r.left, 0), .y = @max(r.top, 0) },
            .extent = .{
                .width = @intCast(@max(r.right - r.left, 1)),
                .height = @intCast(@max(r.bottom - r.top, 1)),
            },
        } else .{ .extent = .{ .width = width, .height = height } }) else .{ .extent = .{ .width = width, .height = height } }};
        cmd_vp(self.frame_cmd, 0, 1, &vp);
        cmd_sc(self.frame_cmd, 0, 1, &sc);

        if (dset != vk.NULL_HANDLE) {
            cmd_bind_ds(self.frame_cmd, 0, cached.layout, 0, 1, @ptrCast(&dset), 0, null);
        }
        if (max_vb_slot > 0) {
            for (0..max_vb_slot) |s| {
                if (bound_vb_handles[s] != vk.NULL_HANDLE) {
                    cmd_vb(self.frame_cmd, @intCast(s), 1, @ptrCast(&bound_vb_handles[s]), @ptrCast(&bound_vb_offs[s]));
                }
            }
        }
        if (state.indexed) {
            const idx_ty: vk.IndexType = if (state.ib_format == .R32_UINT) .uint32 else .uint16;
            cmd_ib(self.frame_cmd, vk_ib, vk_ib_offset, idx_ty);
            cmd_draw_idx(self.frame_cmd, state.count, state.instance_count, state.start, state.base_vertex, state.first_instance);
        } else {
            cmd_draw(self.frame_cmd, state.count, state.instance_count, state.start, state.first_instance);
        }
        cmd_end_rend(self.frame_cmd);

        state.rtv_tex.vk_layout = .color_attachment_optimal;
        state.rtv_tex.pending_clear = false;
        state.rtv_tex.has_contents = true;
        state.rtv_tex.cpu_stale = true;
        state.rtv_tex.gpu_dirty = false;

        if (state.dsv_tex) |dtex| {
            dtex.vk_layout = .depth_stencil_attachment_optimal;
            dtex.pending_clear = false;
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
    const flt = d3dFilterToVk(0x15);
    try std.testing.expectEqual(@as(u32, 1), flt.min);
    try std.testing.expectEqual(@as(u32, 1), flt.mag);
    try std.testing.expectEqual(@as(u32, 1), flt.mip);

    var vs = res.Shader{ .kind = .vertex };
    var ps = res.Shader{ .kind = .pixel };
    var rt = res.Texture2D{};
    const s1 = DrawState{ .vs = &vs, .ps = &ps, .rtv_tex = &rt };
    const k1 = computePipelineKey(&s1, .r8g8b8a8_unorm, true, 1, 1, 1);
    const k2 = computePipelineKey(&s1, .r8g8b8a8_unorm, true, 1, 1, 1);
    const k3 = computePipelineKey(&s1, .b8g8r8a8_unorm, true, 1, 1, 1);
    try std.testing.expectEqual(k1, k2);
    try std.testing.expect(k1 != k3);
}
