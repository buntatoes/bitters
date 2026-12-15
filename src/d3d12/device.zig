// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// From-scratch Direct3D 12 COM runtime (`ID3D12Device`..`10`, `ID3D12CommandQueue`,
// `ID3D12CommandAllocator`, `ID3D12GraphicsCommandList`..`7`, `ID3D12Resource`,
// `ID3D12DescriptorHeap`, `ID3D12Fence`, `ID3D12PipelineState`, `ID3D12RootSignature`,
// `ID3D12Heap`, `ID3D12QueryHeap`, `ID3D12Debug`, `ID3D12SDKConfiguration`) backed by
// Vulkan 1.3 Dynamic Rendering, Synchronization2, and Timeline Semaphores.

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("../com/abi.zig");
const vk = @import("../vk/types.zig");
const vk_loader = @import("../vk/loader.zig");
const vk_vendor = @import("../vk/vendor.zig");
const vk_alloc = @import("../vk/allocator.zig");
const d3d11_exec = @import("../d3d11/executor.zig");
const trace = @import("../d3d11/trace.zig");
const dxgi = @import("../dxgi/types.zig");
const dxbc = @import("../shader/dxbc.zig");
const dxil = @import("../shader/dxil.zig");
const ir = @import("../shader/ir.zig");
const spirv = @import("../shader/spirv.zig");
const d3d = @import("types.zig");
const root_sig = @import("root_sig.zig");
const d3d12_h = @import("d3d12_core_h");

const HResult = abi.HResult;
const win_cc = abi.win_cc;
const vk_cc = vk.vk_cc;

// ============================================================================
// Extra Vulkan 1.3 D3D12 Procs & Structs (loaded via vkGetDeviceProcAddr)
// ============================================================================

const VkComputePipelineCreateInfo = extern struct {
    sType: u32 = 29, // VK_STRUCTURE_TYPE_COMPUTE_PIPELINE_CREATE_INFO
    pNext: ?*const anyopaque = null,
    flags: u32 = 0,
    stage: vk.PipelineShaderStageCreateInfo = .{},
    layout: vk.PipelineLayout = vk.NULL_HANDLE,
    basePipelineHandle: vk.Pipeline = vk.NULL_HANDLE,
    basePipelineIndex: i32 = -1,
};

const VkBufferCopy = extern struct {
    srcOffset: u64 = 0,
    dstOffset: u64 = 0,
    size: u64 = 0,
};

const VkImageCopy = extern struct {
    srcSubresource: vk.ImageSubresourceLayers = .{},
    srcOffset: vk.Offset3D = .{},
    dstSubresource: vk.ImageSubresourceLayers = .{},
    dstOffset: vk.Offset3D = .{},
    extent: vk.Extent3D = .{},
};

const VkSemaphoreTypeCreateInfo = extern struct {
    sType: vk.StructureType = .semaphore_type_create_info,
    pNext: ?*const anyopaque = null,
    semaphoreType: u32 = 1, // VK_SEMAPHORE_TYPE_TIMELINE
    initialValue: u64 = 0,
};

const VkSemaphoreSignalInfo = extern struct {
    sType: vk.StructureType = .semaphore_signal_info,
    pNext: ?*const anyopaque = null,
    semaphore: vk.Semaphore = vk.NULL_HANDLE,
    value: u64 = 0,
};

const VkSemaphoreWaitInfo = extern struct {
    sType: vk.StructureType = .semaphore_wait_info,
    pNext: ?*const anyopaque = null,
    flags: u32 = 0,
    semaphoreCount: u32 = 1,
    pSemaphores: [*]const vk.Semaphore,
    pValues: [*]const u64,
};

const VkTimelineSemaphoreSubmitInfo = extern struct {
    sType: vk.StructureType = .timeline_semaphore_submit_info,
    pNext: ?*const anyopaque = null,
    waitSemaphoreValueCount: u32 = 0,
    pWaitSemaphoreValues: ?[*]const u64 = null,
    signalSemaphoreValueCount: u32 = 0,
    pSignalSemaphoreValues: ?[*]const u64 = null,
};

const VkQueryPoolCreateInfo = extern struct {
    sType: u32 = 11, // VK_STRUCTURE_TYPE_QUERY_POOL_CREATE_INFO
    pNext: ?*const anyopaque = null,
    flags: u32 = 0,
    queryType: u32 = 0, // 0=OCCLUSION, 1=PIPELINE_STATISTICS, 2=TIMESTAMP
    queryCount: u32 = 0,
    pipelineStatistics: u32 = 0,
};

const VkClearDepthStencilValue = extern struct {
    depth: f32 = 1.0,
    stencil: u32 = 0,
};

const PfnCreateComputePipelines = *const fn (vk.Device, vk.PipelineCache, u32, [*]const VkComputePipelineCreateInfo, ?*const anyopaque, [*]vk.Pipeline) callconv(vk_cc) vk.Result;
const PfnCmdDispatch = *const fn (vk.CommandBuffer, u32, u32, u32) callconv(vk_cc) void;
const PfnCmdCopyBuffer = *const fn (vk.CommandBuffer, vk.Buffer, vk.Buffer, u32, [*]const VkBufferCopy) callconv(vk_cc) void;
const PfnCmdCopyImage = *const fn (vk.CommandBuffer, vk.Image, vk.ImageLayout, vk.Image, vk.ImageLayout, u32, [*]const VkImageCopy) callconv(vk_cc) void;
const PfnCmdPushConstants = *const fn (vk.CommandBuffer, vk.PipelineLayout, u32, u32, u32, *const anyopaque) callconv(vk_cc) void;
const PfnCmdClearColorImage = *const fn (vk.CommandBuffer, vk.Image, vk.ImageLayout, *const [4]f32, u32, [*]const vk.ImageSubresourceRange) callconv(vk_cc) void;
const PfnCmdClearDepthStencilImage = *const fn (vk.CommandBuffer, vk.Image, vk.ImageLayout, *const VkClearDepthStencilValue, u32, [*]const vk.ImageSubresourceRange) callconv(vk_cc) void;
const PfnResetCommandPool = *const fn (vk.Device, vk.CommandPool, u32) callconv(vk_cc) vk.Result;
const PfnSignalSemaphore = *const fn (vk.Device, *const VkSemaphoreSignalInfo) callconv(vk_cc) vk.Result;
const PfnWaitSemaphores = *const fn (vk.Device, *const VkSemaphoreWaitInfo, u64) callconv(vk_cc) vk.Result;
const PfnGetSemaphoreCounterValue = *const fn (vk.Device, vk.Semaphore, *u64) callconv(vk_cc) vk.Result;
const PfnCreateQueryPool = *const fn (vk.Device, *const VkQueryPoolCreateInfo, ?*const anyopaque, *u64) callconv(vk_cc) vk.Result;
const PfnDestroyQueryPool = *const fn (vk.Device, u64, ?*const anyopaque) callconv(vk_cc) void;
const PfnCmdBeginQuery = *const fn (vk.CommandBuffer, u64, u32, u32) callconv(vk_cc) void;
const PfnCmdEndQuery = *const fn (vk.CommandBuffer, u64, u32) callconv(vk_cc) void;
const PfnCmdCopyQueryPoolResults = *const fn (vk.CommandBuffer, u64, u32, u32, vk.Buffer, u64, u64, u32) callconv(vk_cc) void;

const ExtraVkProcs = struct {
    vkCreateComputePipelines: ?PfnCreateComputePipelines = null,
    vkCmdDispatch: ?PfnCmdDispatch = null,
    vkCmdCopyBuffer: ?PfnCmdCopyBuffer = null,
    vkCmdCopyImage: ?PfnCmdCopyImage = null,
    vkCmdPushConstants: ?PfnCmdPushConstants = null,
    vkCmdClearColorImage: ?PfnCmdClearColorImage = null,
    vkCmdClearDepthStencilImage: ?PfnCmdClearDepthStencilImage = null,
    vkResetCommandPool: ?PfnResetCommandPool = null,
    vkSignalSemaphore: ?PfnSignalSemaphore = null,
    vkWaitSemaphores: ?PfnWaitSemaphores = null,
    vkGetSemaphoreCounterValue: ?PfnGetSemaphoreCounterValue = null,
    vkCreateQueryPool: ?PfnCreateQueryPool = null,
    vkDestroyQueryPool: ?PfnDestroyQueryPool = null,
    vkCmdBeginQuery: ?PfnCmdBeginQuery = null,
    vkCmdEndQuery: ?PfnCmdEndQuery = null,
    vkCmdCopyQueryPoolResults: ?PfnCmdCopyQueryPoolResults = null,

    fn load(loader: *const vk_loader.Loader, instance: vk.Instance) ExtraVkProcs {
        var self = ExtraVkProcs{};
        const gipa = loader.vkGetInstanceProcAddr orelse return self;
        self.vkCreateComputePipelines = castProc(PfnCreateComputePipelines, gipa(instance, "vkCreateComputePipelines"));
        self.vkCmdDispatch = castProc(PfnCmdDispatch, gipa(instance, "vkCmdDispatch"));
        self.vkCmdCopyBuffer = castProc(PfnCmdCopyBuffer, gipa(instance, "vkCmdCopyBuffer"));
        self.vkCmdCopyImage = castProc(PfnCmdCopyImage, gipa(instance, "vkCmdCopyImage"));
        self.vkCmdPushConstants = castProc(PfnCmdPushConstants, gipa(instance, "vkCmdPushConstants"));
        self.vkCmdClearColorImage = castProc(PfnCmdClearColorImage, gipa(instance, "vkCmdClearColorImage"));
        self.vkCmdClearDepthStencilImage = castProc(PfnCmdClearDepthStencilImage, gipa(instance, "vkCmdClearDepthStencilImage"));
        self.vkResetCommandPool = castProc(PfnResetCommandPool, gipa(instance, "vkResetCommandPool"));
        self.vkSignalSemaphore = castProc(PfnSignalSemaphore, gipa(instance, "vkSignalSemaphore"));
        self.vkWaitSemaphores = castProc(PfnWaitSemaphores, gipa(instance, "vkWaitSemaphores"));
        self.vkGetSemaphoreCounterValue = castProc(PfnGetSemaphoreCounterValue, gipa(instance, "vkGetSemaphoreCounterValue"));
        self.vkCreateQueryPool = castProc(PfnCreateQueryPool, gipa(instance, "vkCreateQueryPool"));
        self.vkDestroyQueryPool = castProc(PfnDestroyQueryPool, gipa(instance, "vkDestroyQueryPool"));
        self.vkCmdBeginQuery = castProc(PfnCmdBeginQuery, gipa(instance, "vkCmdBeginQuery"));
        self.vkCmdEndQuery = castProc(PfnCmdEndQuery, gipa(instance, "vkCmdEndQuery"));
        self.vkCmdCopyQueryPoolResults = castProc(PfnCmdCopyQueryPoolResults, gipa(instance, "vkCmdCopyQueryPoolResults"));
        return self;
    }

    fn castProc(comptime Fn: type, proc: ?vk_loader.PfnVoidFunction) ?Fn {
        const p = proc orelse return null;
        return @ptrCast(p);
    }
};

const Win32Sync = if (builtin.os.tag == .windows) struct {
    extern "kernel32" fn SetEvent(hEvent: ?*anyopaque) callconv(.winapi) i32;
} else struct {
    fn SetEvent(_: ?*anyopaque) i32 {
        return 1;
    }
};

// ============================================================================
// D3D12 State / Layout / Shader Conversion Helpers
// ============================================================================

fn d3d12StateToVkLayout(state: u32) vk.ImageLayout {
    return @enumFromInt(d3d12_h.d3d12_core_h__d3d12_state_to_vk_layout(state));
}

fn d3d12StateToVkStage(state: u32) u64 {
    return d3d12_h.d3d12_core_h__d3d12_state_to_vk_stage(state);
}

fn d3d12StateToVkAccess(state: u32) u64 {
    return d3d12_h.d3d12_core_h__d3d12_state_to_vk_access(state);
}

/// Compiles either DXIL (SM 6.0+) or DXBC (SM 5.0/5.1) shader bytecode to SPIR-V 1.6 words.
pub fn compileD3D12ShaderToSpirv(allocator: std.mem.Allocator, bc: d3d.D3D12_SHADER_BYTECODE) !?[]u32 {
    return compileD3D12ShaderToSpirvWithOptions(allocator, bc, .{});
}

/// Compiles either DXIL or DXBC shader bytecode to SPIR-V 1.6 words with explicit emission options.
pub fn compileD3D12ShaderToSpirvWithOptions(allocator: std.mem.Allocator, bc: d3d.D3D12_SHADER_BYTECODE, options: spirv.EmitOptions) !?[]u32 {
    const ptr = bc.pShaderBytecode orelse return null;
    if (bc.BytecodeLength < 32) return null;
    const raw: [*]const u8 = @ptrCast(ptr);
    const bytes = raw[0..bc.BytecodeLength];

    if (dxil.isDxilContainer(bytes)) {
        return try dxil.dxilToSpirv(allocator, bytes);
    }
    var decoded = dxbc.decodeModule(allocator, bytes) catch return null;
    defer decoded.deinit(allocator);
    var ir_mod = ir.lowerDxbcToIr(allocator, &decoded) catch return null;
    defer ir_mod.deinit(allocator);
    _ = ir.optimize(allocator, &ir_mod) catch {};
    return try spirv.emitSpirvWithOptions(allocator, &ir_mod, options);
}

// ============================================================================
// Descriptor Storage Model
// ============================================================================

pub const DescriptorKindTag = enum(u8) {
    empty = 0,
    cbv = 1,
    srv = 2,
    uav = 3,
    rtv = 4,
    dsv = 5,
    sampler = 6,
};

pub const DescriptorSlot = struct {
    kind: DescriptorKindTag = .empty,
    resource: ?*Resource12 = null,
    gpu_va: u64 = 0,
    size_bytes: u32 = 0,
    format: dxgi.DXGI_FORMAT = .UNKNOWN,
    vk_sampler: vk.Sampler = vk.NULL_HANDLE,
};

pub const DESCRIPTOR_HANDLE_STRIDE: usize = @sizeOf(DescriptorSlot);

// ============================================================================
// Shared Vulkan Runtime State owned by Device12
// ============================================================================

const VulkanContext = struct {
    available: bool = false,
    loader: vk_loader.Loader = .{},
    extra: ExtraVkProcs = .{},
    instance: vk.Instance = null,
    phys_dev: vk.PhysicalDevice = null,
    device: vk.Device = null,
    queue: vk.Queue = null,
    queue_family: u32 = 0,
    mem_props: vk.PhysicalDeviceMemoryProperties = .{},
    phys_props: vk.PhysicalDeviceProperties = .{},
    vendor_profile: ?vk_vendor.VendorProfile = null,
    features: d3d11_exec.NegotiatedDeviceFeatures = .{},
    supports_d24_s8: bool = false,
    supports_d32_s8: bool = true,
    sub_allocator: ?vk_alloc.SubAllocator = null,
    vk_pipeline_cache: vk.PipelineCache = vk.NULL_HANDLE,
    gpl_fast_link_enabled: bool = false,
    vendor_id: u32 = 0,
    device_id: u32 = 0,
    adapter_luid: dxgi.LUID = .{ .LowPart = 0xB177_D312, .HighPart = 0 },

    fn init() VulkanContext {
        var ctx = VulkanContext{};
        var ldr = vk_loader.Loader.loadSystem() orelse return ctx;
        const create_inst = ldr.vkCreateInstance orelse return ctx;
        const enum_pd = ldr.vkEnumeratePhysicalDevices orelse return ctx;
        const create_dev = ldr.vkCreateDevice orelse return ctx;
        const get_q = ldr.vkGetDeviceQueue orelse return ctx;

        const app_info = vk.ApplicationInfo{
            .pApplicationName = "Bitters D3D12",
            .pEngineName = "Bitters",
            .apiVersion = vk.API_VERSION_1_3,
        };
        const inst_ci = vk.InstanceCreateInfo{ .pApplicationInfo = &app_info };
        if (create_inst(&inst_ci, null, &ctx.instance) != .success or ctx.instance == null) return ctx;
        ldr.loadInstanceFns(ctx.instance);

        var pd_count: u32 = 0;
        if (enum_pd(ctx.instance, &pd_count, null) != .success or pd_count == 0) return ctx;
        var pds: [16]vk.PhysicalDevice = @splat(null);
        var cap: u32 = @min(pd_count, @as(u32, pds.len));
        const pd_rc = enum_pd(ctx.instance, &cap, &pds);
        if ((pd_rc != .success and pd_rc != .incomplete) or cap == 0) return ctx;

        var best_pd: vk.PhysicalDevice = pds[0];
        var best_score: u32 = 0;
        var best_props = vk.PhysicalDeviceProperties{};
        if (ldr.vkGetPhysicalDeviceProperties) |f| {
            for (0..cap) |di| {
                const cand = pds[di] orelse continue;
                var props = vk.PhysicalDeviceProperties{};
                f(cand, &props);
                const score = vk_vendor.scorePhysicalDevice(
                    props.vendorID,
                    props.deviceID,
                    props.apiVersion,
                    @enumFromInt(@intFromEnum(props.deviceType)),
                );
                if (best_pd == null or score > best_score) {
                    best_pd = cand;
                    best_score = score;
                    best_props = props;
                }
            }
        }
        ctx.phys_dev = best_pd;
        if (ctx.phys_dev == null) return ctx;

        var driver_props = vk.PhysicalDeviceDriverProperties{};
        if (ldr.vkGetPhysicalDeviceProperties2) |get_p2| {
            var p2 = vk.PhysicalDeviceProperties2{ .pNext = &driver_props };
            get_p2(ctx.phys_dev, &p2);
            best_props = p2.properties;
        }
        ctx.phys_props = best_props;
        ctx.vendor_id = best_props.vendorID;
        ctx.device_id = best_props.deviceID;

        if (ldr.vkGetPhysicalDeviceMemoryProperties) |f| {
            f(ctx.phys_dev, &ctx.mem_props);
        }
        {
            var vp = vk_vendor.computeProfile(
                best_props.vendorID,
                best_props.deviceID,
                if (best_props.apiVersion != 0) best_props.apiVersion else vk.API_VERSION_1_3,
                @enumFromInt(@intFromEnum(best_props.deviceType)),
                ctx.mem_props,
            );
            const dlen = std.mem.indexOfScalar(u8, &driver_props.driverName, 0) orelse driver_props.driverName.len;
            if (driver_props.driverID != 0 or dlen > 0) {
                vp = vp.withDriverProperties(driver_props.driverID, driver_props.driverName[0..dlen]);
            }
            ctx.vendor_profile = vp;
        }

        if (ldr.vkGetPhysicalDeviceFormatProperties) |get_fp| {
            var fp24 = vk.FormatProperties{};
            var fp32 = vk.FormatProperties{};
            get_fp(ctx.phys_dev, .d24_unorm_s8_uint, &fp24);
            get_fp(ctx.phys_dev, .d32_sfloat_s8_uint, &fp32);
            ctx.supports_d24_s8 = (fp24.optimalTilingFeatures & vk.FormatFeatureFlags.DEPTH_STENCIL_ATTACHMENT) != 0;
            ctx.supports_d32_s8 = (fp32.optimalTilingFeatures & vk.FormatFeatureFlags.DEPTH_STENCIL_ATTACHMENT) != 0;
        }

        var avail_ext_props: [256]vk.ExtensionProperties = @splat(.{});
        var avail_ext_slices: [256][]const u8 = undefined;
        var avail_ext_count: usize = 0;
        if (ldr.vkEnumerateDeviceExtensionProperties) |enum_exts| {
            var cnt: u32 = 0;
            if (enum_exts(ctx.phys_dev, null, &cnt, null) == .success and cnt > 0) {
                var ecap: u32 = @min(cnt, @as(u32, avail_ext_props.len));
                const rc = enum_exts(ctx.phys_dev, null, &ecap, &avail_ext_props);
                if (rc == .success or rc == .incomplete) {
                    for (0..ecap) |ei| {
                        const nlen = std.mem.indexOfScalar(u8, &avail_ext_props[ei].extensionName, 0) orelse avail_ext_props[ei].extensionName.len;
                        avail_ext_slices[avail_ext_count] = avail_ext_props[ei].extensionName[0..nlen];
                        avail_ext_count += 1;
                    }
                }
            }
        }

        var sup_f13 = vk.PhysicalDeviceVulkan13Features{ .synchronization2 = vk.FALSE, .dynamicRendering = vk.FALSE };
        var sup_f12 = vk.PhysicalDeviceVulkan12Features{ .pNext = &sup_f13 };
        var sup_f2 = vk.PhysicalDeviceFeatures2{ .pNext = &sup_f12 };
        if (ldr.vkGetPhysicalDeviceFeatures2) |get_f2| {
            get_f2(ctx.phys_dev, &sup_f2);
        } else {
            sup_f12.timelineSemaphore = vk.TRUE;
            sup_f13.synchronization2 = vk.TRUE;
            sup_f13.dynamicRendering = vk.TRUE;
        }
        ctx.features = d3d11_exec.negotiateDeviceFeatures(
            sup_f2.features,
            sup_f12,
            sup_f13,
            avail_ext_slices[0..avail_ext_count],
            best_props.limits,
        );

        if (ldr.vkGetPhysicalDeviceQueueFamilyProperties) |f| {
            var qf_count: u32 = 0;
            f(ctx.phys_dev, &qf_count, null);
            var qfs: [16]vk.QueueFamilyProperties = @splat(.{});
            var qcap: u32 = @min(qf_count, 16);
            f(ctx.phys_dev, &qcap, &qfs);
            for (0..qcap) |qi| {
                if ((qfs[qi].queueFlags & (vk.QueueFlags.GRAPHICS | vk.QueueFlags.COMPUTE)) != 0) {
                    ctx.queue_family = @intCast(qi);
                    break;
                }
            }
        }

        const prio: [1]f32 = .{1.0};
        const qci = vk.DeviceQueueCreateInfo{
            .queueFamilyIndex = ctx.queue_family,
            .queueCount = 1,
            .pQueuePriorities = &prio,
        };
        var f13 = ctx.features.vk13_features;
        f13.synchronization2 = vk.TRUE;
        f13.dynamicRendering = vk.TRUE;
        var f12 = ctx.features.vk12_features;
        f12.pNext = &f13;
        f12.timelineSemaphore = vk.TRUE;
        var f2 = vk.PhysicalDeviceFeatures2{
            .pNext = &f12,
            .features = ctx.features.core_features,
        };

        var enabled_exts: [8][*:0]const u8 = undefined;
        var enabled_ext_count: u32 = 0;
        if (ctx.features.memory_budget) {
            enabled_exts[enabled_ext_count] = "VK_EXT_memory_budget";
            enabled_ext_count += 1;
        }
        if (ctx.features.robustness2) {
            enabled_exts[enabled_ext_count] = "VK_EXT_robustness2";
            enabled_ext_count += 1;
        }
        if (ctx.features.custom_border_color) {
            enabled_exts[enabled_ext_count] = "VK_EXT_custom_border_color";
            enabled_ext_count += 1;
        }
        if (ctx.features.depth_clip_enable) {
            enabled_exts[enabled_ext_count] = "VK_EXT_depth_clip_enable";
            enabled_ext_count += 1;
        }

        const dci = vk.DeviceCreateInfo{
            .pNext = &f2,
            .queueCreateInfoCount = 1,
            .pQueueCreateInfos = @ptrCast(&qci),
            .enabledExtensionCount = enabled_ext_count,
            .ppEnabledExtensionNames = if (enabled_ext_count > 0) &enabled_exts else null,
        };
        if (create_dev(ctx.phys_dev, &dci, null, &ctx.device) != .success or ctx.device == null) {
            // Fallback without optional extensions
            ctx.features.memory_budget = false;
            const dci_min = vk.DeviceCreateInfo{
                .pNext = &f12,
                .queueCreateInfoCount = 1,
                .pQueueCreateInfos = @ptrCast(&qci),
            };
            if (create_dev(ctx.phys_dev, &dci_min, null, &ctx.device) != .success or ctx.device == null) return ctx;
        }
        get_q(ctx.device, ctx.queue_family, 0, &ctx.queue);

        ctx.loader = ldr;
        ctx.extra = ExtraVkProcs.load(&ldr, ctx.instance);
        ctx.gpl_fast_link_enabled = ctx.features.graphics_pipeline_library and
            (if (ctx.vendor_profile) |vp| vp.prefer_gpl_fast_link else false);

        if (ctx.loader.vkCreatePipelineCache) |create_pc| {
            const disk_bytes = d3d11_exec.loadDiskPipelineCache(
                std.heap.page_allocator,
                ctx.phys_props.vendorID,
                ctx.phys_props.deviceID,
                ctx.phys_props.pipelineCacheUUID,
            );
            defer if (disk_bytes) |b| std.heap.page_allocator.free(b);
            const pcci = vk.PipelineCacheCreateInfo{
                .initialDataSize = if (disk_bytes) |b| b.len else 0,
                .pInitialData = if (disk_bytes) |b| b.ptr else null,
            };
            _ = create_pc(ctx.device, &pcci, null, &ctx.vk_pipeline_cache);
        }

        ctx.available = true;
        return ctx;
    }

    /// Initializes the live SubAllocator in-place after `VulkanContext` resides at its stable Device12 address.
    fn initSubAllocatorInPlace(self: *VulkanContext) void {
        if (!self.available or self.sub_allocator != null) return;
        if (self.vendor_profile) |vp| {
            self.sub_allocator = vk_alloc.SubAllocator.initVulkan(
                std.heap.page_allocator,
                64 * 1024 * 1024,
                &self.loader,
                self.phys_dev,
                self.device,
                self.mem_props,
                vp,
                self.features.buffer_image_granularity,
                self.features.non_coherent_atom_size,
                self.features.memory_budget,
            );
        }
    }

    fn findMemoryType(self: *const VulkanContext, type_bits: u32, desired_flags: u32) u32 {
        for (0..self.mem_props.memoryTypeCount) |i| {
            const bit = @as(u32, 1) << @intCast(i);
            if ((type_bits & bit) != 0 and (self.mem_props.memoryTypes[i].propertyFlags & desired_flags) == desired_flags) {
                return @intCast(i);
            }
        }
        return 0;
    }

    fn deinit(self: *VulkanContext) void {
        if (!self.available) return;
        if (self.loader.vkDeviceWaitIdle) |f| _ = f(self.device);
        if (self.vk_pipeline_cache != vk.NULL_HANDLE) {
            if (self.loader.vkGetPipelineCacheData) |get_pcd| {
                var sz: usize = 0;
                if (get_pcd(self.device, self.vk_pipeline_cache, &sz, null) == .success and sz > 0 and sz <= 32 * 1024 * 1024) {
                    if (std.heap.page_allocator.alloc(u8, sz)) |buf| {
                        defer std.heap.page_allocator.free(buf);
                        var out_sz = sz;
                        if (get_pcd(self.device, self.vk_pipeline_cache, &out_sz, buf.ptr) == .success and out_sz > 0) {
                            d3d11_exec.saveDiskPipelineCache(
                                self.phys_props.vendorID,
                                self.phys_props.deviceID,
                                self.phys_props.pipelineCacheUUID,
                                buf[0..out_sz],
                            );
                        }
                    } else |_| {}
                }
            }
            if (self.loader.vkDestroyPipelineCache) |dpc| dpc(self.device, self.vk_pipeline_cache, null);
            self.vk_pipeline_cache = vk.NULL_HANDLE;
        }
        if (self.sub_allocator) |*sa| {
            sa.deinit();
            self.sub_allocator = null;
        }
        if (self.loader.vkDestroyDevice) |f| f(self.device, null);
        if (self.loader.vkDestroyInstance) |f| f(self.instance, null);
        self.available = false;
    }
};

// ============================================================================
// COM VTable Declarations with Comptime Slot Assertions
// ============================================================================

pub const ID3D12RootSignatureVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetPrivateData: *const fn (*anyopaque, *const abi.Guid, *u32, ?*anyopaque) callconv(win_cc) i32,
    SetPrivateData: *const fn (*anyopaque, *const abi.Guid, u32, ?*const anyopaque) callconv(win_cc) i32,
    SetPrivateDataInterface: *const fn (*anyopaque, *const abi.Guid, ?*const anyopaque) callconv(win_cc) i32,
    SetName: *const fn (*anyopaque, ?[*:0]const u16) callconv(win_cc) i32,
    GetDevice: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
};

pub const ID3D12CommandSignatureVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetPrivateData: *const fn (*anyopaque, *const abi.Guid, *u32, ?*anyopaque) callconv(win_cc) i32,
    SetPrivateData: *const fn (*anyopaque, *const abi.Guid, u32, ?*const anyopaque) callconv(win_cc) i32,
    SetPrivateDataInterface: *const fn (*anyopaque, *const abi.Guid, ?*const anyopaque) callconv(win_cc) i32,
    SetName: *const fn (*anyopaque, ?[*:0]const u16) callconv(win_cc) i32,
    GetDevice: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
};

pub const ID3D12PipelineStateVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetPrivateData: *const fn (*anyopaque, *const abi.Guid, *u32, ?*anyopaque) callconv(win_cc) i32,
    SetPrivateData: *const fn (*anyopaque, *const abi.Guid, u32, ?*const anyopaque) callconv(win_cc) i32,
    SetPrivateDataInterface: *const fn (*anyopaque, *const abi.Guid, ?*const anyopaque) callconv(win_cc) i32,
    SetName: *const fn (*anyopaque, ?[*:0]const u16) callconv(win_cc) i32,
    GetDevice: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    GetCachedBlob: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
};

pub const ID3D12HeapVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetPrivateData: *const fn (*anyopaque, *const abi.Guid, *u32, ?*anyopaque) callconv(win_cc) i32,
    SetPrivateData: *const fn (*anyopaque, *const abi.Guid, u32, ?*const anyopaque) callconv(win_cc) i32,
    SetPrivateDataInterface: *const fn (*anyopaque, *const abi.Guid, ?*const anyopaque) callconv(win_cc) i32,
    SetName: *const fn (*anyopaque, ?[*:0]const u16) callconv(win_cc) i32,
    GetDevice: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    GetDesc: *const fn (*anyopaque, *d3d.D3D12_HEAP_DESC) callconv(win_cc) *d3d.D3D12_HEAP_DESC,
};

pub const ID3D12ResourceVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetPrivateData: *const fn (*anyopaque, *const abi.Guid, *u32, ?*anyopaque) callconv(win_cc) i32,
    SetPrivateData: *const fn (*anyopaque, *const abi.Guid, u32, ?*const anyopaque) callconv(win_cc) i32,
    SetPrivateDataInterface: *const fn (*anyopaque, *const abi.Guid, ?*const anyopaque) callconv(win_cc) i32,
    SetName: *const fn (*anyopaque, ?[*:0]const u16) callconv(win_cc) i32,
    GetDevice: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    Map: *const fn (*anyopaque, u32, ?*const d3d.D3D12_RANGE, ?*?*anyopaque) callconv(win_cc) i32,
    Unmap: *const fn (*anyopaque, u32, ?*const d3d.D3D12_RANGE) callconv(win_cc) void,
    GetDesc: *const fn (*anyopaque, *d3d.D3D12_RESOURCE_DESC) callconv(win_cc) *d3d.D3D12_RESOURCE_DESC,
    GetGPUVirtualAddress: *const fn (*anyopaque) callconv(win_cc) d3d.D3D12_GPU_VIRTUAL_ADDRESS,
    WriteToSubresource: *const fn (*anyopaque, u32, ?*const d3d.D3D12_BOX, *const anyopaque, u32, u32) callconv(win_cc) i32,
    ReadFromSubresource: *const fn (*anyopaque, *anyopaque, u32, u32, u32, ?*const d3d.D3D12_BOX) callconv(win_cc) i32,
    GetHeapProperties: *const fn (*anyopaque, ?*d3d.D3D12_HEAP_PROPERTIES, ?*u32) callconv(win_cc) i32,
    // ID3D12Resource1 (15)
    GetProtectedResourceSession: *const fn (*anyopaque, *const abi.Guid, ?*?*anyopaque) callconv(win_cc) i32,
    // ID3D12Resource2 (16)
    GetDesc1: *const fn (*anyopaque, *d3d.D3D12_RESOURCE_DESC1) callconv(win_cc) *d3d.D3D12_RESOURCE_DESC1,
};

pub const ID3D12DescriptorHeapVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetPrivateData: *const fn (*anyopaque, *const abi.Guid, *u32, ?*anyopaque) callconv(win_cc) i32,
    SetPrivateData: *const fn (*anyopaque, *const abi.Guid, u32, ?*const anyopaque) callconv(win_cc) i32,
    SetPrivateDataInterface: *const fn (*anyopaque, *const abi.Guid, ?*const anyopaque) callconv(win_cc) i32,
    SetName: *const fn (*anyopaque, ?[*:0]const u16) callconv(win_cc) i32,
    GetDevice: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    GetDesc: *const fn (*anyopaque, *d3d.D3D12_DESCRIPTOR_HEAP_DESC) callconv(win_cc) *d3d.D3D12_DESCRIPTOR_HEAP_DESC,
    GetCPUDescriptorHandleForHeapStart: *const fn (*anyopaque, *d3d.D3D12_CPU_DESCRIPTOR_HANDLE) callconv(win_cc) *d3d.D3D12_CPU_DESCRIPTOR_HANDLE,
    GetGPUDescriptorHandleForHeapStart: *const fn (*anyopaque, *d3d.D3D12_GPU_DESCRIPTOR_HANDLE) callconv(win_cc) *d3d.D3D12_GPU_DESCRIPTOR_HANDLE,
};

pub const ID3D12CommandAllocatorVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetPrivateData: *const fn (*anyopaque, *const abi.Guid, *u32, ?*anyopaque) callconv(win_cc) i32,
    SetPrivateData: *const fn (*anyopaque, *const abi.Guid, u32, ?*const anyopaque) callconv(win_cc) i32,
    SetPrivateDataInterface: *const fn (*anyopaque, *const abi.Guid, ?*const anyopaque) callconv(win_cc) i32,
    SetName: *const fn (*anyopaque, ?[*:0]const u16) callconv(win_cc) i32,
    GetDevice: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    Reset: *const fn (*anyopaque) callconv(win_cc) i32,
};

pub const ID3D12Fence1Vtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetPrivateData: *const fn (*anyopaque, *const abi.Guid, *u32, ?*anyopaque) callconv(win_cc) i32,
    SetPrivateData: *const fn (*anyopaque, *const abi.Guid, u32, ?*const anyopaque) callconv(win_cc) i32,
    SetPrivateDataInterface: *const fn (*anyopaque, *const abi.Guid, ?*const anyopaque) callconv(win_cc) i32,
    SetName: *const fn (*anyopaque, ?[*:0]const u16) callconv(win_cc) i32,
    GetDevice: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    GetCompletedValue: *const fn (*anyopaque) callconv(win_cc) u64,
    SetEventOnCompletion: *const fn (*anyopaque, u64, ?*anyopaque) callconv(win_cc) i32,
    Signal: *const fn (*anyopaque, u64) callconv(win_cc) i32,
    GetCreationFlags: *const fn (*anyopaque) callconv(win_cc) u32,
};

pub const ID3D12QueryHeapVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetPrivateData: *const fn (*anyopaque, *const abi.Guid, *u32, ?*anyopaque) callconv(win_cc) i32,
    SetPrivateData: *const fn (*anyopaque, *const abi.Guid, u32, ?*const anyopaque) callconv(win_cc) i32,
    SetPrivateDataInterface: *const fn (*anyopaque, *const abi.Guid, ?*const anyopaque) callconv(win_cc) i32,
    SetName: *const fn (*anyopaque, ?[*:0]const u16) callconv(win_cc) i32,
    GetDevice: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
};

pub const ID3D12CommandQueueVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetPrivateData: *const fn (*anyopaque, *const abi.Guid, *u32, ?*anyopaque) callconv(win_cc) i32,
    SetPrivateData: *const fn (*anyopaque, *const abi.Guid, u32, ?*const anyopaque) callconv(win_cc) i32,
    SetPrivateDataInterface: *const fn (*anyopaque, *const abi.Guid, ?*const anyopaque) callconv(win_cc) i32,
    SetName: *const fn (*anyopaque, ?[*:0]const u16) callconv(win_cc) i32,
    GetDevice: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    UpdateTileMappings: *const fn (*anyopaque, ?*anyopaque, u32, ?*const anyopaque, ?*const anyopaque, ?*anyopaque, u32, ?*const anyopaque, ?*const anyopaque, ?*const anyopaque, u32) callconv(win_cc) void,
    CopyTileMappings: *const fn (*anyopaque, ?*anyopaque, ?*const anyopaque, ?*anyopaque, ?*const anyopaque, ?*const anyopaque, u32) callconv(win_cc) void,
    ExecuteCommandLists: *const fn (*anyopaque, u32, ?[*]const ?*anyopaque) callconv(win_cc) void,
    SetMarker: *const fn (*anyopaque, u32, ?*const anyopaque, u32) callconv(win_cc) void,
    BeginEvent: *const fn (*anyopaque, u32, ?*const anyopaque, u32) callconv(win_cc) void,
    EndEvent: *const fn (*anyopaque) callconv(win_cc) void,
    Signal: *const fn (*anyopaque, ?*anyopaque, u64) callconv(win_cc) i32,
    Wait: *const fn (*anyopaque, ?*anyopaque, u64) callconv(win_cc) i32,
    GetTimestampFrequency: *const fn (*anyopaque, ?*u64) callconv(win_cc) i32,
    GetClockCalibration: *const fn (*anyopaque, ?*u64, ?*u64) callconv(win_cc) i32,
    GetDesc: *const fn (*anyopaque, *d3d.D3D12_COMMAND_QUEUE_DESC) callconv(win_cc) *d3d.D3D12_COMMAND_QUEUE_DESC,
};

pub const ID3D12GraphicsCommandList7Vtbl = extern struct {
    // ID3D12CommandList (0..8)
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetPrivateData: *const fn (*anyopaque, *const abi.Guid, *u32, ?*anyopaque) callconv(win_cc) i32,
    SetPrivateData: *const fn (*anyopaque, *const abi.Guid, u32, ?*const anyopaque) callconv(win_cc) i32,
    SetPrivateDataInterface: *const fn (*anyopaque, *const abi.Guid, ?*const anyopaque) callconv(win_cc) i32,
    SetName: *const fn (*anyopaque, ?[*:0]const u16) callconv(win_cc) i32,
    GetDevice: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    GetType: *const fn (*anyopaque) callconv(win_cc) d3d.D3D12_COMMAND_LIST_TYPE,
    // ID3D12GraphicsCommandList (9..59)
    Close: *const fn (*anyopaque) callconv(win_cc) i32,
    Reset: *const fn (*anyopaque, ?*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    ClearState: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) void,
    DrawInstanced: *const fn (*anyopaque, u32, u32, u32, u32) callconv(win_cc) void,
    DrawIndexedInstanced: *const fn (*anyopaque, u32, u32, u32, i32, u32) callconv(win_cc) void,
    Dispatch: *const fn (*anyopaque, u32, u32, u32) callconv(win_cc) void,
    CopyBufferRegion: *const fn (*anyopaque, ?*anyopaque, u64, ?*anyopaque, u64, u64) callconv(win_cc) void,
    CopyTextureRegion: *const fn (*anyopaque, ?*const d3d.D3D12_TEXTURE_COPY_LOCATION, u32, u32, u32, ?*const d3d.D3D12_TEXTURE_COPY_LOCATION, ?*const d3d.D3D12_BOX) callconv(win_cc) void,
    CopyResource: *const fn (*anyopaque, ?*anyopaque, ?*anyopaque) callconv(win_cc) void,
    CopyTiles: *const fn (*anyopaque, ?*anyopaque, ?*const anyopaque, ?*const anyopaque, ?*anyopaque, u64, u32) callconv(win_cc) void,
    ResolveSubresource: *const fn (*anyopaque, ?*anyopaque, u32, ?*anyopaque, u32, dxgi.DXGI_FORMAT) callconv(win_cc) void,
    IASetPrimitiveTopology: *const fn (*anyopaque, d3d.D3D_PRIMITIVE_TOPOLOGY) callconv(win_cc) void,
    RSSetViewports: *const fn (*anyopaque, u32, ?[*]const d3d.D3D12_VIEWPORT) callconv(win_cc) void,
    RSSetScissorRects: *const fn (*anyopaque, u32, ?[*]const d3d.D3D12_RECT) callconv(win_cc) void,
    OMSetBlendFactor: *const fn (*anyopaque, ?*const [4]f32) callconv(win_cc) void,
    OMSetStencilRef: *const fn (*anyopaque, u32) callconv(win_cc) void,
    SetPipelineState: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) void,
    ResourceBarrier: *const fn (*anyopaque, u32, ?[*]const d3d.D3D12_RESOURCE_BARRIER) callconv(win_cc) void,
    ExecuteBundle: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) void,
    SetDescriptorHeaps: *const fn (*anyopaque, u32, ?[*]const ?*anyopaque) callconv(win_cc) void,
    SetComputeRootSignature: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) void,
    SetGraphicsRootSignature: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) void,
    SetComputeRootDescriptorTable: *const fn (*anyopaque, u32, d3d.D3D12_GPU_DESCRIPTOR_HANDLE) callconv(win_cc) void,
    SetGraphicsRootDescriptorTable: *const fn (*anyopaque, u32, d3d.D3D12_GPU_DESCRIPTOR_HANDLE) callconv(win_cc) void,
    SetComputeRoot32BitConstant: *const fn (*anyopaque, u32, u32, u32) callconv(win_cc) void,
    SetGraphicsRoot32BitConstant: *const fn (*anyopaque, u32, u32, u32) callconv(win_cc) void,
    SetComputeRoot32BitConstants: *const fn (*anyopaque, u32, u32, ?*const anyopaque, u32) callconv(win_cc) void,
    SetGraphicsRoot32BitConstants: *const fn (*anyopaque, u32, u32, ?*const anyopaque, u32) callconv(win_cc) void,
    SetComputeRootConstantBufferView: *const fn (*anyopaque, u32, d3d.D3D12_GPU_VIRTUAL_ADDRESS) callconv(win_cc) void,
    SetGraphicsRootConstantBufferView: *const fn (*anyopaque, u32, d3d.D3D12_GPU_VIRTUAL_ADDRESS) callconv(win_cc) void,
    SetComputeRootShaderResourceView: *const fn (*anyopaque, u32, d3d.D3D12_GPU_VIRTUAL_ADDRESS) callconv(win_cc) void,
    SetGraphicsRootShaderResourceView: *const fn (*anyopaque, u32, d3d.D3D12_GPU_VIRTUAL_ADDRESS) callconv(win_cc) void,
    SetComputeRootUnorderedAccessView: *const fn (*anyopaque, u32, d3d.D3D12_GPU_VIRTUAL_ADDRESS) callconv(win_cc) void,
    SetGraphicsRootUnorderedAccessView: *const fn (*anyopaque, u32, d3d.D3D12_GPU_VIRTUAL_ADDRESS) callconv(win_cc) void,
    IASetIndexBuffer: *const fn (*anyopaque, ?*const d3d.D3D12_INDEX_BUFFER_VIEW) callconv(win_cc) void,
    IASetVertexBuffers: *const fn (*anyopaque, u32, u32, ?[*]const d3d.D3D12_VERTEX_BUFFER_VIEW) callconv(win_cc) void,
    SOSetTargets: *const fn (*anyopaque, u32, u32, ?*const anyopaque) callconv(win_cc) void,
    OMSetRenderTargets: *const fn (*anyopaque, u32, ?[*]const d3d.D3D12_CPU_DESCRIPTOR_HANDLE, i32, ?*const d3d.D3D12_CPU_DESCRIPTOR_HANDLE) callconv(win_cc) void,
    ClearDepthStencilView: *const fn (*anyopaque, d3d.D3D12_CPU_DESCRIPTOR_HANDLE, u32, f32, u8, u32, ?[*]const d3d.D3D12_RECT) callconv(win_cc) void,
    ClearRenderTargetView: *const fn (*anyopaque, d3d.D3D12_CPU_DESCRIPTOR_HANDLE, *const [4]f32, u32, ?[*]const d3d.D3D12_RECT) callconv(win_cc) void,
    ClearUnorderedAccessViewUint: *const fn (*anyopaque, d3d.D3D12_GPU_DESCRIPTOR_HANDLE, d3d.D3D12_CPU_DESCRIPTOR_HANDLE, ?*anyopaque, *const [4]u32, u32, ?[*]const d3d.D3D12_RECT) callconv(win_cc) void,
    ClearUnorderedAccessViewFloat: *const fn (*anyopaque, d3d.D3D12_GPU_DESCRIPTOR_HANDLE, d3d.D3D12_CPU_DESCRIPTOR_HANDLE, ?*anyopaque, *const [4]f32, u32, ?[*]const d3d.D3D12_RECT) callconv(win_cc) void,
    DiscardResource: *const fn (*anyopaque, ?*anyopaque, ?*const anyopaque) callconv(win_cc) void,
    BeginQuery: *const fn (*anyopaque, ?*anyopaque, u32, u32) callconv(win_cc) void,
    EndQuery: *const fn (*anyopaque, ?*anyopaque, u32, u32) callconv(win_cc) void,
    ResolveQueryData: *const fn (*anyopaque, ?*anyopaque, u32, u32, u32, ?*anyopaque, u64) callconv(win_cc) void,
    SetPredication: *const fn (*anyopaque, ?*anyopaque, u64, u32) callconv(win_cc) void,
    SetMarker: *const fn (*anyopaque, u32, ?*const anyopaque, u32) callconv(win_cc) void,
    BeginEvent: *const fn (*anyopaque, u32, ?*const anyopaque, u32) callconv(win_cc) void,
    EndEvent: *const fn (*anyopaque) callconv(win_cc) void,
    ExecuteIndirect: *const fn (*anyopaque, ?*anyopaque, u32, ?*anyopaque, u64, ?*anyopaque, u64) callconv(win_cc) void,
    // ID3D12GraphicsCommandList1..7 (60..80)
    AtomicCopyBufferUINT: *const fn (*anyopaque, ?*anyopaque, u64, ?*anyopaque, u64, u32, ?*const anyopaque, ?*const anyopaque) callconv(win_cc) void,
    AtomicCopyBufferUINT64: *const fn (*anyopaque, ?*anyopaque, u64, ?*anyopaque, u64, u32, ?*const anyopaque, ?*const anyopaque) callconv(win_cc) void,
    OMSetDepthBounds: *const fn (*anyopaque, f32, f32) callconv(win_cc) void,
    SetSamplePositions: *const fn (*anyopaque, u32, u32, ?*const anyopaque) callconv(win_cc) void,
    ResolveSubresourceRegion: *const fn (*anyopaque, ?*anyopaque, u32, u32, u32, ?*anyopaque, u32, ?*const d3d.D3D12_RECT, dxgi.DXGI_FORMAT, u32) callconv(win_cc) void,
    SetViewInstanceMask: *const fn (*anyopaque, u32) callconv(win_cc) void,
    WriteBufferImmediate: *const fn (*anyopaque, u32, ?*const anyopaque, ?*const anyopaque) callconv(win_cc) void,
    SetProtectedResourceSession: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) void,
    BeginRenderPass: *const fn (*anyopaque, u32, ?*const anyopaque, ?*const anyopaque, u32) callconv(win_cc) void,
    EndRenderPass: *const fn (*anyopaque) callconv(win_cc) void,
    InitializeMetaCommand: *const fn (*anyopaque, ?*anyopaque, ?*const anyopaque, usize) callconv(win_cc) void,
    ExecuteMetaCommand: *const fn (*anyopaque, ?*anyopaque, ?*const anyopaque, usize) callconv(win_cc) void,
    BuildRaytracingAccelerationStructure: *const fn (*anyopaque, ?*const anyopaque, u32, ?*const anyopaque) callconv(win_cc) void,
    EmitRaytracingAccelerationStructurePostbuildInfo: *const fn (*anyopaque, ?*const anyopaque, u32, ?*const anyopaque) callconv(win_cc) void,
    CopyRaytracingAccelerationStructure: *const fn (*anyopaque, u64, u64, u32) callconv(win_cc) void,
    SetPipelineState1: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) void,
    DispatchRays: *const fn (*anyopaque, ?*const anyopaque) callconv(win_cc) void,
    RSSetShadingRate: *const fn (*anyopaque, u32, ?*const anyopaque) callconv(win_cc) void,
    RSSetShadingRateImage: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) void,
    DispatchMesh: *const fn (*anyopaque, u32, u32, u32) callconv(win_cc) void,
    Barrier: *const fn (*anyopaque, u32, ?*const anyopaque) callconv(win_cc) void,
};

pub const ID3D12Device10Vtbl = extern struct {
    // ID3D12Object (0..6)
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetPrivateData: *const fn (*anyopaque, *const abi.Guid, *u32, ?*anyopaque) callconv(win_cc) i32,
    SetPrivateData: *const fn (*anyopaque, *const abi.Guid, u32, ?*const anyopaque) callconv(win_cc) i32,
    SetPrivateDataInterface: *const fn (*anyopaque, *const abi.Guid, ?*const anyopaque) callconv(win_cc) i32,
    SetName: *const fn (*anyopaque, ?[*:0]const u16) callconv(win_cc) i32,
    // ID3D12Device (7..43)
    GetNodeCount: *const fn (*anyopaque) callconv(win_cc) u32,
    CreateCommandQueue: *const fn (*anyopaque, *const d3d.D3D12_COMMAND_QUEUE_DESC, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    CreateCommandAllocator: *const fn (*anyopaque, d3d.D3D12_COMMAND_LIST_TYPE, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    CreateGraphicsPipelineState: *const fn (*anyopaque, *const d3d.D3D12_GRAPHICS_PIPELINE_STATE_DESC, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    CreateComputePipelineState: *const fn (*anyopaque, *const d3d.D3D12_COMPUTE_PIPELINE_STATE_DESC, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    CreateCommandList: *const fn (*anyopaque, u32, d3d.D3D12_COMMAND_LIST_TYPE, ?*anyopaque, ?*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    CheckFeatureSupport: *const fn (*anyopaque, d3d.D3D12_FEATURE, ?*anyopaque, u32) callconv(win_cc) i32,
    CreateDescriptorHeap: *const fn (*anyopaque, *const d3d.D3D12_DESCRIPTOR_HEAP_DESC, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    GetDescriptorHandleIncrementSize: *const fn (*anyopaque, d3d.D3D12_DESCRIPTOR_HEAP_TYPE) callconv(win_cc) u32,
    CreateRootSignature: *const fn (*anyopaque, u32, ?*const anyopaque, usize, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    CreateConstantBufferView: *const fn (*anyopaque, ?*const d3d.D3D12_CONSTANT_BUFFER_VIEW_DESC, d3d.D3D12_CPU_DESCRIPTOR_HANDLE) callconv(win_cc) void,
    CreateShaderResourceView: *const fn (*anyopaque, ?*anyopaque, ?*const d3d.D3D12_SHADER_RESOURCE_VIEW_DESC, d3d.D3D12_CPU_DESCRIPTOR_HANDLE) callconv(win_cc) void,
    CreateUnorderedAccessView: *const fn (*anyopaque, ?*anyopaque, ?*anyopaque, ?*const d3d.D3D12_UNORDERED_ACCESS_VIEW_DESC, d3d.D3D12_CPU_DESCRIPTOR_HANDLE) callconv(win_cc) void,
    CreateRenderTargetView: *const fn (*anyopaque, ?*anyopaque, ?*const d3d.D3D12_RENDER_TARGET_VIEW_DESC, d3d.D3D12_CPU_DESCRIPTOR_HANDLE) callconv(win_cc) void,
    CreateDepthStencilView: *const fn (*anyopaque, ?*anyopaque, ?*const d3d.D3D12_DEPTH_STENCIL_VIEW_DESC, d3d.D3D12_CPU_DESCRIPTOR_HANDLE) callconv(win_cc) void,
    CreateSampler: *const fn (*anyopaque, *const d3d.D3D12_SAMPLER_DESC, d3d.D3D12_CPU_DESCRIPTOR_HANDLE) callconv(win_cc) void,
    CopyDescriptors: *const fn (*anyopaque, u32, ?[*]const d3d.D3D12_CPU_DESCRIPTOR_HANDLE, ?[*]const u32, u32, ?[*]const d3d.D3D12_CPU_DESCRIPTOR_HANDLE, ?[*]const u32, d3d.D3D12_DESCRIPTOR_HEAP_TYPE) callconv(win_cc) void,
    CopyDescriptorsSimple: *const fn (*anyopaque, u32, d3d.D3D12_CPU_DESCRIPTOR_HANDLE, d3d.D3D12_CPU_DESCRIPTOR_HANDLE, d3d.D3D12_DESCRIPTOR_HEAP_TYPE) callconv(win_cc) void,
    GetResourceAllocationInfo: *const fn (*anyopaque, *d3d.D3D12_RESOURCE_ALLOCATION_INFO, u32, u32, ?[*]const d3d.D3D12_RESOURCE_DESC) callconv(win_cc) *d3d.D3D12_RESOURCE_ALLOCATION_INFO,
    GetCustomHeapProperties: *const fn (*anyopaque, *d3d.D3D12_HEAP_PROPERTIES, u32, d3d.D3D12_HEAP_TYPE) callconv(win_cc) *d3d.D3D12_HEAP_PROPERTIES,
    CreateCommittedResource: *const fn (*anyopaque, *const d3d.D3D12_HEAP_PROPERTIES, u32, *const d3d.D3D12_RESOURCE_DESC, u32, ?*const d3d.D3D12_CLEAR_VALUE, *const abi.Guid, ?*?*anyopaque) callconv(win_cc) i32,
    CreateHeap: *const fn (*anyopaque, *const d3d.D3D12_HEAP_DESC, *const abi.Guid, ?*?*anyopaque) callconv(win_cc) i32,
    CreatePlacedResource: *const fn (*anyopaque, ?*anyopaque, u64, *const d3d.D3D12_RESOURCE_DESC, u32, ?*const d3d.D3D12_CLEAR_VALUE, *const abi.Guid, ?*?*anyopaque) callconv(win_cc) i32,
    CreateReservedResource: *const fn (*anyopaque, *const d3d.D3D12_RESOURCE_DESC, u32, ?*const d3d.D3D12_CLEAR_VALUE, *const abi.Guid, ?*?*anyopaque) callconv(win_cc) i32,
    CreateSharedHandle: *const fn (*anyopaque, ?*anyopaque, ?*const anyopaque, u32, ?[*:0]const u16, ?*?*anyopaque) callconv(win_cc) i32,
    OpenSharedHandle: *const fn (*anyopaque, ?*anyopaque, *const abi.Guid, ?*?*anyopaque) callconv(win_cc) i32,
    OpenSharedHandleByName: *const fn (*anyopaque, ?[*:0]const u16, u32, ?*?*anyopaque) callconv(win_cc) i32,
    MakeResident: *const fn (*anyopaque, u32, ?[*]const ?*anyopaque) callconv(win_cc) i32,
    Evict: *const fn (*anyopaque, u32, ?[*]const ?*anyopaque) callconv(win_cc) i32,
    CreateFence: *const fn (*anyopaque, u64, u32, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    GetDeviceRemovedReason: *const fn (*anyopaque) callconv(win_cc) i32,
    GetCopyableFootprints: *const fn (*anyopaque, *const d3d.D3D12_RESOURCE_DESC, u32, u32, u64, ?[*]d3d.D3D12_PLACED_SUBRESOURCE_FOOTPRINT, ?[*]u32, ?[*]u64, ?*u64) callconv(win_cc) void,
    CreateQueryHeap: *const fn (*anyopaque, *const d3d.D3D12_QUERY_HEAP_DESC, *const abi.Guid, ?*?*anyopaque) callconv(win_cc) i32,
    SetStablePowerState: *const fn (*anyopaque, i32) callconv(win_cc) i32,
    CreateCommandSignature: *const fn (*anyopaque, ?*const anyopaque, ?*anyopaque, *const abi.Guid, ?*?*anyopaque) callconv(win_cc) i32,
    GetResourceTiling: *const fn (*anyopaque, ?*anyopaque, ?*u32, ?*anyopaque, ?*anyopaque, ?*u32, u32, ?*anyopaque) callconv(win_cc) void,
    GetAdapterLuid: *const fn (*anyopaque, *dxgi.LUID) callconv(win_cc) *dxgi.LUID,
    // ID3D12Device1..4 (44..56)
    CreatePipelineLibrary: *const fn (*anyopaque, ?*const anyopaque, usize, *const abi.Guid, ?*?*anyopaque) callconv(win_cc) i32,
    SetEventOnMultipleFenceCompletion: *const fn (*anyopaque, ?[*]const ?*anyopaque, ?[*]const u64, u32, u32, ?*anyopaque) callconv(win_cc) i32,
    SetResidencyPriority: *const fn (*anyopaque, u32, ?[*]const ?*anyopaque, ?[*]const u32) callconv(win_cc) i32,
    CreatePipelineState: *const fn (*anyopaque, ?*const anyopaque, *const abi.Guid, ?*?*anyopaque) callconv(win_cc) i32,
    OpenExistingHeapFromAddress: *const fn (*anyopaque, ?*const anyopaque, *const abi.Guid, ?*?*anyopaque) callconv(win_cc) i32,
    OpenExistingHeapFromFileMapping: *const fn (*anyopaque, ?*anyopaque, *const abi.Guid, ?*?*anyopaque) callconv(win_cc) i32,
    EnqueueMakeResident: *const fn (*anyopaque, u32, u32, ?[*]const ?*anyopaque, ?*anyopaque, u64) callconv(win_cc) i32,
    CreateCommandList1: *const fn (*anyopaque, u32, d3d.D3D12_COMMAND_LIST_TYPE, u32, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    CreateProtectedResourceSession: *const fn (*anyopaque, ?*const anyopaque, *const abi.Guid, ?*?*anyopaque) callconv(win_cc) i32,
    CreateCommittedResource1: *const fn (*anyopaque, *const d3d.D3D12_HEAP_PROPERTIES, u32, *const d3d.D3D12_RESOURCE_DESC, u32, ?*const d3d.D3D12_CLEAR_VALUE, ?*anyopaque, *const abi.Guid, ?*?*anyopaque) callconv(win_cc) i32,
    CreateHeap1: *const fn (*anyopaque, *const d3d.D3D12_HEAP_DESC, ?*anyopaque, *const abi.Guid, ?*?*anyopaque) callconv(win_cc) i32,
    CreateReservedResource1: *const fn (*anyopaque, *const d3d.D3D12_RESOURCE_DESC, u32, ?*const d3d.D3D12_CLEAR_VALUE, ?*anyopaque, *const abi.Guid, ?*?*anyopaque) callconv(win_cc) i32,
    GetResourceAllocationInfo1: *const fn (*anyopaque, *d3d.D3D12_RESOURCE_ALLOCATION_INFO, u32, u32, ?[*]const d3d.D3D12_RESOURCE_DESC, ?*anyopaque) callconv(win_cc) *d3d.D3D12_RESOURCE_ALLOCATION_INFO,
    // ID3D12Device5 (57..64)
    CreateLifetimeTracker: *const fn (*anyopaque, ?*anyopaque, *const abi.Guid, ?*?*anyopaque) callconv(win_cc) i32,
    RemoveDevice: *const fn (*anyopaque) callconv(win_cc) void,
    EnumerateMetaCommands: *const fn (*anyopaque, *u32, ?*anyopaque) callconv(win_cc) i32,
    EnumerateMetaCommandParameters: *const fn (*anyopaque, *const abi.Guid, u32, ?*usize, ?*u32, ?*anyopaque) callconv(win_cc) i32,
    CreateMetaCommand: *const fn (*anyopaque, *const abi.Guid, u32, ?*const anyopaque, usize, *const abi.Guid, ?*?*anyopaque) callconv(win_cc) i32,
    CreateStateObject: *const fn (*anyopaque, ?*const anyopaque, *const abi.Guid, ?*?*anyopaque) callconv(win_cc) i32,
    GetRaytracingAccelerationStructurePrebuildInfo: *const fn (*anyopaque, ?*const anyopaque, ?*anyopaque) callconv(win_cc) void,
    CheckDriverMatchingIdentifier: *const fn (*anyopaque, u32, ?*const anyopaque) callconv(win_cc) u32,
    // ID3D12Device6 (65)
    SetBackgroundProcessingMode: *const fn (*anyopaque, u32, u32, ?*anyopaque, ?*i32) callconv(win_cc) i32,
    // ID3D12Device7 (66..67)
    AddToStateObject: *const fn (*anyopaque, ?*const anyopaque, ?*anyopaque, *const abi.Guid, ?*?*anyopaque) callconv(win_cc) i32,
    CreateProtectedResourceSession1: *const fn (*anyopaque, ?*const anyopaque, *const abi.Guid, ?*?*anyopaque) callconv(win_cc) i32,
    // ID3D12Device8 (68..72)
    GetResourceAllocationInfo2: *const fn (*anyopaque, *d3d.D3D12_RESOURCE_ALLOCATION_INFO, u32, u32, ?[*]const d3d.D3D12_RESOURCE_DESC1, ?*anyopaque) callconv(win_cc) *d3d.D3D12_RESOURCE_ALLOCATION_INFO,
    CreateCommittedResource2: *const fn (*anyopaque, *const d3d.D3D12_HEAP_PROPERTIES, u32, *const d3d.D3D12_RESOURCE_DESC1, u32, ?*const d3d.D3D12_CLEAR_VALUE, ?*anyopaque, *const abi.Guid, ?*?*anyopaque) callconv(win_cc) i32,
    CreatePlacedResource1: *const fn (*anyopaque, ?*anyopaque, u64, *const d3d.D3D12_RESOURCE_DESC1, u32, ?*const d3d.D3D12_CLEAR_VALUE, *const abi.Guid, ?*?*anyopaque) callconv(win_cc) i32,
    CreateSamplerFeedbackUnorderedAccessView: *const fn (*anyopaque, ?*anyopaque, ?*anyopaque, d3d.D3D12_CPU_DESCRIPTOR_HANDLE) callconv(win_cc) void,
    GetCopyableFootprints1: *const fn (*anyopaque, *const d3d.D3D12_RESOURCE_DESC1, u32, u32, u64, ?[*]d3d.D3D12_PLACED_SUBRESOURCE_FOOTPRINT, ?[*]u32, ?[*]u64, ?*u64) callconv(win_cc) void,
    // ID3D12Device9 (73..75)
    CreateShaderCacheSession: *const fn (*anyopaque, ?*const anyopaque, *const abi.Guid, ?*?*anyopaque) callconv(win_cc) i32,
    ShaderCacheControl: *const fn (*anyopaque, u32, u32) callconv(win_cc) i32,
    CreateCommandQueue1: *const fn (*anyopaque, *const d3d.D3D12_COMMAND_QUEUE_DESC, *const abi.Guid, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    // ID3D12Device10 (76..78)
    CreateCommittedResource3: *const fn (*anyopaque, *const d3d.D3D12_HEAP_PROPERTIES, u32, *const d3d.D3D12_RESOURCE_DESC1, u32, ?*const d3d.D3D12_CLEAR_VALUE, ?*anyopaque, u32, ?[*]const dxgi.DXGI_FORMAT, *const abi.Guid, ?*?*anyopaque) callconv(win_cc) i32,
    CreatePlacedResource2: *const fn (*anyopaque, ?*anyopaque, u64, *const d3d.D3D12_RESOURCE_DESC1, u32, ?*const d3d.D3D12_CLEAR_VALUE, u32, ?[*]const dxgi.DXGI_FORMAT, *const abi.Guid, ?*?*anyopaque) callconv(win_cc) i32,
    CreateReservedResource2: *const fn (*anyopaque, *const d3d.D3D12_RESOURCE_DESC, u32, ?*const d3d.D3D12_CLEAR_VALUE, ?*anyopaque, u32, ?[*]const dxgi.DXGI_FORMAT, *const abi.Guid, ?*?*anyopaque) callconv(win_cc) i32,
};

pub const ID3D12Debug1Vtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    EnableDebugLayer: *const fn (*anyopaque) callconv(win_cc) void,
    SetEnableGPUBasedValidation: *const fn (*anyopaque, i32) callconv(win_cc) void,
    SetEnableSynchronizedCommandQueueValidation: *const fn (*anyopaque, i32) callconv(win_cc) void,
};

pub const ID3D12SDKConfigurationVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    SetSDKVersion: *const fn (*anyopaque, u32, ?[*:0]const u8) callconv(win_cc) i32,
};

comptime {
    abi.assertVtableCount(ID3D12RootSignatureVtbl, 8);
    abi.assertVtableCount(ID3D12CommandSignatureVtbl, 8);
    abi.assertVtableCount(ID3D12PipelineStateVtbl, 9);
    abi.assertVtableCount(ID3D12HeapVtbl, 9);
    abi.assertVtableCount(ID3D12ResourceVtbl, 17);
    abi.assertVtableSlot(ID3D12ResourceVtbl, "Map", 8);
    abi.assertVtableSlot(ID3D12ResourceVtbl, "GetGPUVirtualAddress", 11);
    abi.assertVtableSlot(ID3D12ResourceVtbl, "GetHeapProperties", 14);
    abi.assertVtableSlot(ID3D12ResourceVtbl, "GetDesc1", 16);
    abi.assertVtableCount(ID3D12DescriptorHeapVtbl, 11);
    abi.assertVtableSlot(ID3D12DescriptorHeapVtbl, "GetCPUDescriptorHandleForHeapStart", 9);
    abi.assertVtableSlot(ID3D12DescriptorHeapVtbl, "GetGPUDescriptorHandleForHeapStart", 10);
    abi.assertVtableCount(ID3D12CommandAllocatorVtbl, 9);
    abi.assertVtableSlot(ID3D12CommandAllocatorVtbl, "Reset", 8);
    abi.assertVtableCount(ID3D12Fence1Vtbl, 12);
    abi.assertVtableSlot(ID3D12Fence1Vtbl, "GetCompletedValue", 8);
    abi.assertVtableSlot(ID3D12Fence1Vtbl, "SetEventOnCompletion", 9);
    abi.assertVtableSlot(ID3D12Fence1Vtbl, "Signal", 10);
    abi.assertVtableCount(ID3D12CommandQueueVtbl, 19);
    abi.assertVtableSlot(ID3D12CommandQueueVtbl, "ExecuteCommandLists", 10);
    abi.assertVtableSlot(ID3D12CommandQueueVtbl, "Signal", 14);
    abi.assertVtableSlot(ID3D12CommandQueueVtbl, "Wait", 15);
    abi.assertVtableSlot(ID3D12CommandQueueVtbl, "GetDesc", 18);
    abi.assertVtableCount(ID3D12GraphicsCommandList7Vtbl, 81);
    abi.assertVtableSlot(ID3D12GraphicsCommandList7Vtbl, "GetType", 8);
    abi.assertVtableSlot(ID3D12GraphicsCommandList7Vtbl, "Close", 9);
    abi.assertVtableSlot(ID3D12GraphicsCommandList7Vtbl, "DrawInstanced", 12);
    abi.assertVtableSlot(ID3D12GraphicsCommandList7Vtbl, "Dispatch", 14);
    abi.assertVtableSlot(ID3D12GraphicsCommandList7Vtbl, "ResourceBarrier", 26);
    abi.assertVtableSlot(ID3D12GraphicsCommandList7Vtbl, "OMSetRenderTargets", 46);
    abi.assertVtableSlot(ID3D12GraphicsCommandList7Vtbl, "ClearRenderTargetView", 48);
    abi.assertVtableSlot(ID3D12GraphicsCommandList7Vtbl, "ExecuteIndirect", 59);
    abi.assertVtableCount(ID3D12Device10Vtbl, 79);
    abi.assertVtableSlot(ID3D12Device10Vtbl, "CreateCommandQueue", 8);
    abi.assertVtableSlot(ID3D12Device10Vtbl, "CheckFeatureSupport", 13);
    abi.assertVtableSlot(ID3D12Device10Vtbl, "CreateCommittedResource", 27);
    abi.assertVtableSlot(ID3D12Device10Vtbl, "CreateFence", 36);
    abi.assertVtableSlot(ID3D12Device10Vtbl, "GetAdapterLuid", 43);
    abi.assertVtableSlot(ID3D12Device10Vtbl, "CreateCommandList1", 51);
    abi.assertVtableSlot(ID3D12Device10Vtbl, "CreateCommittedResource2", 69);
    abi.assertVtableSlot(ID3D12Device10Vtbl, "CreateCommittedResource3", 76);
}

// ============================================================================
// Common Object Helpers
// ============================================================================

fn logNoInterface(comptime name: []const u8, riid: *const abi.Guid) void {
    trace.log("bitters-d3d12: " ++ name ++ ".QI E_NOINTERFACE {{{x:0>8}-{x:0>4}-{x:0>4}-{x:0>2}{x:0>2}-{x:0>2}{x:0>2}{x:0>2}{x:0>2}{x:0>2}{x:0>2}}}\n", .{
        riid.data1, riid.data2, riid.data3,
        riid.data4[0], riid.data4[1], riid.data4[2], riid.data4[3],
        riid.data4[4], riid.data4[5], riid.data4[6], riid.data4[7],
    });
}

fn stubGetPrivateData(_: *anyopaque, _: *const abi.Guid, _: *u32, _: ?*anyopaque) callconv(win_cc) i32 {
    return HResult.DXGI_ERROR_NOT_FOUND;
}
fn stubSetPrivateData(_: *anyopaque, _: *const abi.Guid, _: u32, _: ?*const anyopaque) callconv(win_cc) i32 {
    return HResult.S_OK;
}
fn stubSetPrivateDataInterface(_: *anyopaque, _: *const abi.Guid, _: ?*const anyopaque) callconv(win_cc) i32 {
    return HResult.S_OK;
}
fn stubSetName(_: *anyopaque, _: ?[*:0]const u16) callconv(win_cc) i32 {
    return HResult.S_OK;
}

// ============================================================================
// ID3D12RootSignature Object
// ============================================================================

pub const RootSignature12 = struct {
    lpVtbl: *const ID3D12RootSignatureVtbl = &vtbl,
    ref_count: abi.ComRefCount = .{},
    device: *Device12,
    parsed: root_sig.ParsedRootSignature,
    vk_layout: root_sig.VulkanRootSigLayout,
    vk_set_layout: vk.DescriptorSetLayout = vk.NULL_HANDLE,
    vk_pipeline_layout: vk.PipelineLayout = vk.NULL_HANDLE,

    fn create(device: *Device12, blob: []const u8) !*RootSignature12 {
        const alloc = std.heap.page_allocator;
        var parsed = try root_sig.parseRootSignatureBlob(alloc, blob);
        errdefer parsed.deinit();
        var vk_layout = try root_sig.VulkanRootSigLayout.build(alloc, &parsed);
        errdefer vk_layout.deinit(alloc);

        const self = try alloc.create(RootSignature12);
        errdefer alloc.destroy(self);
        self.* = .{
            .device = device,
            .parsed = parsed,
            .vk_layout = vk_layout,
        };
        _ = device.ref_count.addRef();

        if (device.vk_ctx.available) {
            if (device.vk_ctx.loader.vkCreateDescriptorSetLayout) |create_dsl| {
                const dsl_ci = vk.DescriptorSetLayoutCreateInfo{
                    .bindingCount = @intCast(self.vk_layout.bindings.items.len),
                    .pBindings = if (self.vk_layout.bindings.items.len > 0) self.vk_layout.bindings.items.ptr else null,
                };
                _ = create_dsl(device.vk_ctx.device, &dsl_ci, null, &self.vk_set_layout);
            }
            if (device.vk_ctx.loader.vkCreatePipelineLayout) |create_pl| {
                const set_layouts = [_]vk.DescriptorSetLayout{self.vk_set_layout};
                const pl_ci = vk.PipelineLayoutCreateInfo{
                    .setLayoutCount = if (self.vk_set_layout != vk.NULL_HANDLE) 1 else 0,
                    .pSetLayouts = if (self.vk_set_layout != vk.NULL_HANDLE) &set_layouts else null,
                    .pushConstantRangeCount = @intCast(self.vk_layout.push_constants.items.len),
                    .pPushConstantRanges = if (self.vk_layout.push_constants.items.len > 0) @ptrCast(self.vk_layout.push_constants.items.ptr) else null,
                };
                _ = create_pl(device.vk_ctx.device, &pl_ci, null, &self.vk_pipeline_layout);
            }
        }
        return self;
    }

    fn qi(raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        if (riid.eql(abi.IID.IUnknown) or riid.eql(d3d.IID.ID3D12Object) or
            riid.eql(d3d.IID.ID3D12DeviceChild) or riid.eql(d3d.IID.ID3D12RootSignature))
        {
            const self: *RootSignature12 = @ptrCast(@alignCast(raw));
            _ = self.ref_count.addRef();
            ppv.* = raw;
            return HResult.S_OK;
        }
        logNoInterface("RootSignature12", riid);
        ppv.* = null;
        return HResult.E_NOINTERFACE;
    }

    fn addRef(raw: *anyopaque) callconv(win_cc) u32 {
        const self: *RootSignature12 = @ptrCast(@alignCast(raw));
        return self.ref_count.addRef();
    }

    fn release(raw: *anyopaque) callconv(win_cc) u32 {
        const self: *RootSignature12 = @ptrCast(@alignCast(raw));
        const rem = self.ref_count.release();
        if (rem == 0) {
            if (self.device.vk_ctx.available) {
                if (self.vk_pipeline_layout != vk.NULL_HANDLE) {
                    if (self.device.vk_ctx.loader.vkDestroyPipelineLayout) |f| f(self.device.vk_ctx.device, self.vk_pipeline_layout, null);
                }
                if (self.vk_set_layout != vk.NULL_HANDLE) {
                    if (self.device.vk_ctx.loader.vkDestroyDescriptorSetLayout) |f| f(self.device.vk_ctx.device, self.vk_set_layout, null);
                }
            }
            self.vk_layout.deinit(std.heap.page_allocator);
            self.parsed.deinit();
            _ = Device12.release(@ptrCast(self.device));
            std.heap.page_allocator.destroy(self);
        }
        return rem;
    }

    fn getDevice(raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self: *RootSignature12 = @ptrCast(@alignCast(raw));
        return Device12.qi(@ptrCast(self.device), riid, ppv);
    }

    const vtbl = ID3D12RootSignatureVtbl{
        .QueryInterface = qi,
        .AddRef = addRef,
        .Release = release,
        .GetPrivateData = stubGetPrivateData,
        .SetPrivateData = stubSetPrivateData,
        .SetPrivateDataInterface = stubSetPrivateDataInterface,
        .SetName = stubSetName,
        .GetDevice = getDevice,
    };
};

pub const CommandSignature12 = struct {
    lpVtbl: *const ID3D12CommandSignatureVtbl = &vtbl,
    ref_count: abi.ComRefCount = .{},
    device: *Device12,
    byte_stride: u32 = 16,
    exec_type: d3d.D3D12_INDIRECT_ARGUMENT_TYPE = .DRAW,
    exec_offset: u32 = 0,

    fn create(device: *Device12, desc: *const d3d.D3D12_COMMAND_SIGNATURE_DESC) !*CommandSignature12 {
        const self = try std.heap.page_allocator.create(CommandSignature12);
        var exec_type: d3d.D3D12_INDIRECT_ARGUMENT_TYPE = .DRAW;
        var exec_offset: u32 = 0;
        var cur_off: u32 = 0;
        if (desc.pArgumentDescs) |args| {
            for (0..desc.NumArgumentDescs) |i| {
                const a = args[i];
                switch (a.Type) {
                    .DRAW => {
                        exec_type = .DRAW;
                        exec_offset = cur_off;
                        cur_off += 16;
                    },
                    .DRAW_INDEXED => {
                        exec_type = .DRAW_INDEXED;
                        exec_offset = cur_off;
                        cur_off += 20;
                    },
                    .DISPATCH => {
                        exec_type = .DISPATCH;
                        exec_offset = cur_off;
                        cur_off += 12;
                    },
                    .VERTEX_BUFFER_VIEW => cur_off += 16,
                    .INDEX_BUFFER_VIEW => cur_off += 16,
                    .CONSTANT => cur_off += a.u.Constant.Num32BitValuesToSet * 4,
                    .CONSTANT_BUFFER_VIEW, .SHADER_RESOURCE_VIEW, .UNORDERED_ACCESS_VIEW => cur_off += 8,
                    .DISPATCH_RAYS => {
                        exec_type = .DISPATCH_RAYS;
                        exec_offset = cur_off;
                        cur_off += 104;
                    },
                    .DISPATCH_MESH => {
                        exec_type = .DISPATCH_MESH;
                        exec_offset = cur_off;
                        cur_off += 12;
                    },
                    _ => {},
                }
            }
        }
        const stride = if (desc.ByteStride != 0) desc.ByteStride else @max(cur_off, 16);
        self.* = .{
            .device = device,
            .byte_stride = stride,
            .exec_type = exec_type,
            .exec_offset = exec_offset,
        };
        _ = device.ref_count.addRef();
        return self;
    }

    fn qi(raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        if (riid.eql(abi.IID.IUnknown) or riid.eql(d3d.IID.ID3D12Object) or
            riid.eql(d3d.IID.ID3D12DeviceChild) or riid.eql(d3d.IID.ID3D12Pageable) or
            riid.eql(d3d.IID.ID3D12CommandSignature))
        {
            const self: *CommandSignature12 = @ptrCast(@alignCast(raw));
            _ = self.ref_count.addRef();
            ppv.* = raw;
            return HResult.S_OK;
        }
        trace.log("bitters-d3d12: CommandSignature12.QI E_NOINTERFACE {{{x:0>8}-{x:0>4}-{x:0>4}-{x:0>2}{x:0>2}-{x:0>2}{x:0>2}{x:0>2}{x:0>2}{x:0>2}{x:0>2}}}\n", .{
            riid.data1, riid.data2, riid.data3,
            riid.data4[0], riid.data4[1], riid.data4[2], riid.data4[3],
            riid.data4[4], riid.data4[5], riid.data4[6], riid.data4[7],
        });
        ppv.* = null;
        return HResult.E_NOINTERFACE;
    }

    fn addRef(raw: *anyopaque) callconv(win_cc) u32 {
        const self: *CommandSignature12 = @ptrCast(@alignCast(raw));
        return self.ref_count.addRef();
    }

    fn release(raw: *anyopaque) callconv(win_cc) u32 {
        const self: *CommandSignature12 = @ptrCast(@alignCast(raw));
        const rem = self.ref_count.release();
        if (rem == 0) {
            _ = Device12.release(@ptrCast(self.device));
            std.heap.page_allocator.destroy(self);
        }
        return rem;
    }

    fn getDevice(raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self: *CommandSignature12 = @ptrCast(@alignCast(raw));
        return Device12.qi(@ptrCast(self.device), riid, ppv);
    }

    const vtbl = ID3D12CommandSignatureVtbl{
        .QueryInterface = qi,
        .AddRef = addRef,
        .Release = release,
        .GetPrivateData = stubGetPrivateData,
        .SetPrivateData = stubSetPrivateData,
        .SetPrivateDataInterface = stubSetPrivateDataInterface,
        .SetName = stubSetName,
        .GetDevice = getDevice,
    };
};

// ============================================================================
// ID3D12PipelineState Object (Graphics & Compute, DXIL + DXBC -> SPIR-V 1.6)
// ============================================================================

pub const PipelineState12 = struct {
    lpVtbl: *const ID3D12PipelineStateVtbl = &vtbl,
    ref_count: abi.ComRefCount = .{},
    device: *Device12,
    is_compute: bool = false,
    vk_pipeline: vk.Pipeline = vk.NULL_HANDLE,
    vk_layout: vk.PipelineLayout = vk.NULL_HANDLE,
    vs_spirv_words: usize = 0,
    ps_spirv_words: usize = 0,
    cs_spirv_words: usize = 0,

    fn createGraphics(device: *Device12, desc: *const d3d.D3D12_GRAPHICS_PIPELINE_STATE_DESC) !*PipelineState12 {
        const alloc = std.heap.page_allocator;
        const self = try alloc.create(PipelineState12);
        errdefer alloc.destroy(self);
        self.* = .{ .device = device, .is_compute = false };
        _ = device.ref_count.addRef();

        const emit_opts = spirv.EmitOptions{
            .supports_demote_to_helper_invocation = !device.vk_ctx.available or device.vk_ctx.features.shader_demote_to_helper_invocation,
        };
        const vs_spv = compileD3D12ShaderToSpirvWithOptions(alloc, desc.VS, emit_opts) catch null;
        defer if (vs_spv) |s| alloc.free(s);
        const ps_spv = compileD3D12ShaderToSpirvWithOptions(alloc, desc.PS, emit_opts) catch null;
        defer if (ps_spv) |s| alloc.free(s);

        if (vs_spv) |s| self.vs_spirv_words = s.len;
        if (ps_spv) |s| self.ps_spirv_words = s.len;

        if (desc.pRootSignature) |rs_raw| {
            const rs: *RootSignature12 = @ptrCast(@alignCast(rs_raw));
            self.vk_layout = rs.vk_pipeline_layout;
        }

        if (device.vk_ctx.available and vs_spv != null) {
            self.buildVkGraphicsPipeline(desc, vs_spv.?, ps_spv);
        }
        return self;
    }

    fn buildVkGraphicsPipeline(self: *PipelineState12, desc: *const d3d.D3D12_GRAPHICS_PIPELINE_STATE_DESC, vs_spv: []const u32, ps_spv: ?[]const u32) void {
        const ldr = &self.device.vk_ctx.loader;
        const create_sm = ldr.vkCreateShaderModule orelse return;
        const destroy_sm = ldr.vkDestroyShaderModule orelse return;
        const create_gp = ldr.vkCreateGraphicsPipelines orelse return;

        var vs_mod: vk.ShaderModule = vk.NULL_HANDLE;
        const vs_ci = vk.ShaderModuleCreateInfo{ .codeSize = vs_spv.len * 4, .pCode = vs_spv.ptr };
        if (create_sm(self.device.vk_ctx.device, &vs_ci, null, &vs_mod) != .success) return;
        defer destroy_sm(self.device.vk_ctx.device, vs_mod, null);

        var ps_mod: vk.ShaderModule = vk.NULL_HANDLE;
        if (ps_spv) |ps| {
            const ps_ci = vk.ShaderModuleCreateInfo{ .codeSize = ps.len * 4, .pCode = ps.ptr };
            _ = create_sm(self.device.vk_ctx.device, &ps_ci, null, &ps_mod);
        }
        defer if (ps_mod != vk.NULL_HANDLE) destroy_sm(self.device.vk_ctx.device, ps_mod, null);

        var stages: [2]vk.PipelineShaderStageCreateInfo = undefined;
        var stage_count: u32 = 1;
        stages[0] = .{ .stage = vk.ShaderStageFlags.VERTEX, .module = vs_mod, .pName = "main" };
        if (ps_mod != vk.NULL_HANDLE) {
            stages[1] = .{ .stage = vk.ShaderStageFlags.FRAGMENT, .module = ps_mod, .pName = "main" };
            stage_count = 2;
        }

        var color_fmts: [8]vk.Format = @splat(.b8g8r8a8_unorm);
        const rt_count = @min(desc.NumRenderTargets, 8);
        for (0..rt_count) |i| {
            const f = dxgi.toVkFormat(desc.RTVFormats[i]);
            color_fmts[i] = if (f == .undefined) .b8g8r8a8_unorm else f;
        }
        var rend_ci = vk.PipelineRenderingCreateInfo{
            .colorAttachmentCount = rt_count,
            .pColorAttachmentFormats = if (rt_count > 0) &color_fmts else null,
            .depthAttachmentFormat = dxgi.toVkFormat(desc.DSVFormat),
        };
        const vi = vk.PipelineVertexInputStateCreateInfo{};
        const ia = vk.PipelineInputAssemblyStateCreateInfo{
            .topology = switch (desc.PrimitiveTopologyType) {
                .POINT => 0,
                .LINE => 1,
                else => 3,
            },
        };
        const vp = vk.PipelineViewportStateCreateInfo{};
        const feats = self.device.vk_ctx.features;
        const rs = vk.PipelineRasterizationStateCreateInfo{
            .depthClampEnable = if (feats.depth_clamp and desc.RasterizerState.DepthClipEnable == 0) vk.TRUE else vk.FALSE,
            .polygonMode = if (desc.RasterizerState.FillMode == 2 and feats.fill_mode_non_solid) 1 else 0,
            .cullMode = switch (desc.RasterizerState.CullMode) {
                2 => 1,
                3 => 2,
                else => 0,
            },
            .frontFace = if (desc.RasterizerState.FrontCounterClockwise != 0) 0 else 1,
            .depthBiasClamp = if (feats.depth_bias_clamp) desc.RasterizerState.DepthBiasClamp else 0.0,
            .depthBiasSlopeFactor = desc.RasterizerState.SlopeScaledDepthBias,
        };
        const ms = vk.PipelineMultisampleStateCreateInfo{ .rasterizationSamples = @max(desc.SampleDesc.Count, 1) };
        const ds = vk.PipelineDepthStencilStateCreateInfo{
            .depthTestEnable = if (desc.DepthStencilState.DepthEnable != 0) vk.TRUE else vk.FALSE,
            .depthWriteEnable = if (desc.DepthStencilState.DepthWriteMask != 0) vk.TRUE else vk.FALSE,
        };
        var blend_atts: [8]vk.PipelineColorBlendAttachmentState = @splat(.{});
        for (0..rt_count) |i| {
            blend_atts[i].blendEnable = if (desc.BlendState.RenderTarget[i].BlendEnable != 0) vk.TRUE else vk.FALSE;
            blend_atts[i].colorWriteMask = desc.BlendState.RenderTarget[i].RenderTargetWriteMask;
        }
        const cb = vk.PipelineColorBlendStateCreateInfo{
            .attachmentCount = rt_count,
            .pAttachments = if (rt_count > 0) &blend_atts else null,
        };
        const dyn_states = [_]vk.DynamicState{ .viewport, .scissor };
        const dyn = vk.PipelineDynamicStateCreateInfo{
            .dynamicStateCount = dyn_states.len,
            .pDynamicStates = &dyn_states,
        };
        const gp_ci = vk.GraphicsPipelineCreateInfo{
            .pNext = &rend_ci,
            .stageCount = stage_count,
            .pStages = &stages,
            .pVertexInputState = &vi,
            .pInputAssemblyState = &ia,
            .pViewportState = &vp,
            .pRasterizationState = &rs,
            .pMultisampleState = &ms,
            .pDepthStencilState = &ds,
            .pColorBlendState = &cb,
            .pDynamicState = &dyn,
            .layout = self.vk_layout,
        };
        _ = create_gp(self.device.vk_ctx.device, self.device.vk_ctx.vk_pipeline_cache, 1, @ptrCast(&gp_ci), null, @ptrCast(&self.vk_pipeline));
    }

    fn createCompute(device: *Device12, desc: *const d3d.D3D12_COMPUTE_PIPELINE_STATE_DESC) !*PipelineState12 {
        const alloc = std.heap.page_allocator;
        const self = try alloc.create(PipelineState12);
        errdefer alloc.destroy(self);
        self.* = .{ .device = device, .is_compute = true };
        _ = device.ref_count.addRef();

        const cs_spv = compileD3D12ShaderToSpirv(alloc, desc.CS) catch null;
        defer if (cs_spv) |s| alloc.free(s);
        if (cs_spv) |s| self.cs_spirv_words = s.len;

        if (desc.pRootSignature) |rs_raw| {
            const rs: *RootSignature12 = @ptrCast(@alignCast(rs_raw));
            self.vk_layout = rs.vk_pipeline_layout;
        }

        if (device.vk_ctx.available and cs_spv != null) {
            if (device.vk_ctx.loader.vkCreateShaderModule) |create_sm| {
                if (device.vk_ctx.extra.vkCreateComputePipelines) |create_cp| {
                    var cs_mod: vk.ShaderModule = vk.NULL_HANDLE;
                    const ci = vk.ShaderModuleCreateInfo{ .codeSize = cs_spv.?.len * 4, .pCode = cs_spv.?.ptr };
                    if (create_sm(device.vk_ctx.device, &ci, null, &cs_mod) == .success) {
                        defer if (device.vk_ctx.loader.vkDestroyShaderModule) |d| d(device.vk_ctx.device, cs_mod, null);
                        const cp_ci = VkComputePipelineCreateInfo{
                            .stage = .{ .stage = vk.ShaderStageFlags.COMPUTE, .module = cs_mod, .pName = "main" },
                            .layout = self.vk_layout,
                        };
                        _ = create_cp(device.vk_ctx.device, device.vk_ctx.vk_pipeline_cache, 1, @ptrCast(&cp_ci), null, @ptrCast(&self.vk_pipeline));
                    }
                }
            }
        }
        return self;
    }

    fn qi(raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        if (riid.eql(abi.IID.IUnknown) or riid.eql(d3d.IID.ID3D12Object) or
            riid.eql(d3d.IID.ID3D12DeviceChild) or riid.eql(d3d.IID.ID3D12Pageable) or
            riid.eql(d3d.IID.ID3D12PipelineState))
        {
            const self: *PipelineState12 = @ptrCast(@alignCast(raw));
            _ = self.ref_count.addRef();
            ppv.* = raw;
            return HResult.S_OK;
        }
        logNoInterface("PipelineState12", riid);
        ppv.* = null;
        return HResult.E_NOINTERFACE;
    }

    fn addRef(raw: *anyopaque) callconv(win_cc) u32 {
        const self: *PipelineState12 = @ptrCast(@alignCast(raw));
        return self.ref_count.addRef();
    }

    fn release(raw: *anyopaque) callconv(win_cc) u32 {
        const self: *PipelineState12 = @ptrCast(@alignCast(raw));
        const rem = self.ref_count.release();
        if (rem == 0) {
            if (self.device.vk_ctx.available and self.vk_pipeline != vk.NULL_HANDLE) {
                if (self.device.vk_ctx.loader.vkDestroyPipeline) |f| f(self.device.vk_ctx.device, self.vk_pipeline, null);
            }
            _ = Device12.release(@ptrCast(self.device));
            std.heap.page_allocator.destroy(self);
        }
        return rem;
    }

    fn getDevice(raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self: *PipelineState12 = @ptrCast(@alignCast(raw));
        return Device12.qi(@ptrCast(self.device), riid, ppv);
    }

    fn getCachedBlob(_: *anyopaque, pp_blob: *?*anyopaque) callconv(win_cc) i32 {
        const blob = root_sig.D3DBlob.createOwned(&.{}) catch return HResult.E_OUTOFMEMORY;
        pp_blob.* = @ptrCast(blob);
        return HResult.S_OK;
    }

    const vtbl = ID3D12PipelineStateVtbl{
        .QueryInterface = qi,
        .AddRef = addRef,
        .Release = release,
        .GetPrivateData = stubGetPrivateData,
        .SetPrivateData = stubSetPrivateData,
        .SetPrivateDataInterface = stubSetPrivateDataInterface,
        .SetName = stubSetName,
        .GetDevice = getDevice,
        .GetCachedBlob = getCachedBlob,
    };
};

// ============================================================================
// ID3D12Heap & ID3D12Resource Objects
// ============================================================================

pub const Heap12 = struct {
    lpVtbl: *const ID3D12HeapVtbl = &vtbl,
    ref_count: abi.ComRefCount = .{},
    device: *Device12,
    desc: d3d.D3D12_HEAP_DESC,
    cpu_backing: ?[]u8 = null,

    fn create(device: *Device12, desc: *const d3d.D3D12_HEAP_DESC) !*Heap12 {
        const alloc = std.heap.page_allocator;
        const self = try alloc.create(Heap12);
        errdefer alloc.destroy(self);
        const backing: ?[]u8 = if (desc.SizeInBytes > 0 and desc.SizeInBytes <= 256 * 1024 * 1024)
            try alloc.alloc(u8, @intCast(desc.SizeInBytes))
        else
            null;
        if (backing) |b| @memset(b, 0);
        self.* = .{ .device = device, .desc = desc.*, .cpu_backing = backing };
        _ = device.ref_count.addRef();
        return self;
    }

    fn qi(raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        if (riid.eql(abi.IID.IUnknown) or riid.eql(d3d.IID.ID3D12Object) or
            riid.eql(d3d.IID.ID3D12DeviceChild) or riid.eql(d3d.IID.ID3D12Pageable) or
            riid.eql(d3d.IID.ID3D12Heap))
        {
            const self: *Heap12 = @ptrCast(@alignCast(raw));
            _ = self.ref_count.addRef();
            ppv.* = raw;
            return HResult.S_OK;
        }
        logNoInterface("Heap12", riid);
        ppv.* = null;
        return HResult.E_NOINTERFACE;
    }

    fn addRef(raw: *anyopaque) callconv(win_cc) u32 {
        const self: *Heap12 = @ptrCast(@alignCast(raw));
        return self.ref_count.addRef();
    }

    fn release(raw: *anyopaque) callconv(win_cc) u32 {
        const self: *Heap12 = @ptrCast(@alignCast(raw));
        const rem = self.ref_count.release();
        if (rem == 0) {
            if (self.cpu_backing) |b| std.heap.page_allocator.free(b);
            _ = Device12.release(@ptrCast(self.device));
            std.heap.page_allocator.destroy(self);
        }
        return rem;
    }

    fn getDevice(raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self: *Heap12 = @ptrCast(@alignCast(raw));
        return Device12.qi(@ptrCast(self.device), riid, ppv);
    }

    fn getDesc(raw: *anyopaque, out: *d3d.D3D12_HEAP_DESC) callconv(win_cc) *d3d.D3D12_HEAP_DESC {
        const self: *Heap12 = @ptrCast(@alignCast(raw));
        out.* = self.desc;
        return out;
    }

    const vtbl = ID3D12HeapVtbl{
        .QueryInterface = qi,
        .AddRef = addRef,
        .Release = release,
        .GetPrivateData = stubGetPrivateData,
        .SetPrivateData = stubSetPrivateData,
        .SetPrivateDataInterface = stubSetPrivateDataInterface,
        .SetName = stubSetName,
        .GetDevice = getDevice,
        .GetDesc = getDesc,
    };
};

pub const Resource12 = struct {
    lpVtbl: *const ID3D12ResourceVtbl = &vtbl,
    ref_count: abi.ComRefCount = .{},
    device: *Device12,
    desc: d3d.D3D12_RESOURCE_DESC,
    heap_props: d3d.D3D12_HEAP_PROPERTIES,
    heap_flags: u32 = 0,
    gpu_va: u64 = 0,
    byte_size: usize = 0,
    cpu_data: ?[]u8 = null,
    owns_cpu_data: bool = false,
    vk_buffer: vk.Buffer = vk.NULL_HANDLE,
    vk_image: vk.Image = vk.NULL_HANDLE,
    vk_image_view: vk.ImageView = vk.NULL_HANDLE,
    vk_memory: vk.DeviceMemory = vk.NULL_HANDLE,
    vk_sub_alloc: vk_alloc.Allocation = .{},
    vk_mapped_ptr: ?[*]u8 = null,
    vk_layout: vk.ImageLayout = .undefined,

    fn computeByteSize(desc: *const d3d.D3D12_RESOURCE_DESC) usize {
        return d3d12_h.d3d12_core_h__d3d12_resource_byte_size(
            @intFromEnum(desc.Dimension),
            desc.Width,
            desc.Height,
            desc.DepthOrArraySize,
            @intFromEnum(desc.Format),
        );
    }

    fn create(
        device: *Device12,
        heap_props: d3d.D3D12_HEAP_PROPERTIES,
        heap_flags: u32,
        desc: *const d3d.D3D12_RESOURCE_DESC,
        initial_state: u32,
        placed_slice: ?[]u8,
    ) !*Resource12 {
        const alloc = std.heap.page_allocator;
        const self = try alloc.create(Resource12);
        errdefer alloc.destroy(self);

        const byte_size = computeByteSize(desc);
        var cpu_data: ?[]u8 = placed_slice;
        var owns_cpu = false;
        if (cpu_data == null and byte_size <= 256 * 1024 * 1024) {
            const mem = try alloc.alloc(u8, byte_size);
            @memset(mem, 0);
            cpu_data = mem;
            owns_cpu = true;
        }

        const va = device.allocGpuVa(byte_size);
        self.* = .{
            .device = device,
            .desc = desc.*,
            .heap_props = heap_props,
            .heap_flags = heap_flags,
            .gpu_va = va,
            .byte_size = byte_size,
            .cpu_data = cpu_data,
            .owns_cpu_data = owns_cpu,
            .vk_layout = d3d12StateToVkLayout(initial_state),
        };
        _ = device.ref_count.addRef();

        if (device.vk_ctx.available) {
            self.createVulkanBacking();
        }
        device.registerResource(self);
        return self;
    }

    fn createVulkanBacking(self: *Resource12) void {
        const ctx = &self.device.vk_ctx;
        const ldr = &ctx.loader;
        // D3D12 games love treating upload heaps like an all-you-can-eat buffet at a haunted Shoney's—route them through SubAllocator so we don't blow past NVIDIA's 4096 vkAllocateMemory limit and get evicted by the driver.
        const domain: vk_alloc.Domain = switch (self.heap_props.Type) {
            .UPLOAD => .host_visible_rebar,
            .READBACK => .host_cached_readback,
            else => .device_local,
        };
        const host_flags = vk.MemoryPropertyFlags.HOST_VISIBLE | vk.MemoryPropertyFlags.HOST_COHERENT;
        const want_flags = if (self.heap_props.Type == .UPLOAD or self.heap_props.Type == .READBACK)
            host_flags
        else
            vk.MemoryPropertyFlags.DEVICE_LOCAL;

        if (self.desc.Dimension == .BUFFER) {
            const create_buf = ldr.vkCreateBuffer orelse return;
            const get_req = ldr.vkGetBufferMemoryRequirements orelse return;
            const bind_buf = ldr.vkBindBufferMemory orelse return;

            const bci = vk.BufferCreateInfo{
                .size = @max(self.desc.Width, 16),
                .usage = vk.BufferUsageFlags.TRANSFER_SRC | vk.BufferUsageFlags.TRANSFER_DST |
                    vk.BufferUsageFlags.UNIFORM_BUFFER | vk.BufferUsageFlags.STORAGE_BUFFER |
                    vk.BufferUsageFlags.INDEX_BUFFER | vk.BufferUsageFlags.VERTEX_BUFFER |
                    0x00000100, // VK_BUFFER_USAGE_INDIRECT_BUFFER_BIT
            };
            if (create_buf(ctx.device, &bci, null, &self.vk_buffer) != .success) return;
            var req = vk.MemoryRequirements{};
            get_req(ctx.device, self.vk_buffer, &req);

            if (ctx.sub_allocator) |*sa| {
                if (sa.allocateForRequirements(domain, req, false)) |sub_a| {
                    if (bind_buf(ctx.device, self.vk_buffer, sub_a.memory, sub_a.offset) == .success) {
                        self.vk_sub_alloc = sub_a;
                        self.vk_memory = sub_a.memory;
                        self.vk_mapped_ptr = sub_a.mapped_ptr;
                        return;
                    }
                    sa.freeImmediate(sub_a);
                } else |_| {}
            }

            const alloc_mem = ldr.vkAllocateMemory orelse return;
            const mai = vk.MemoryAllocateInfo{
                .allocationSize = req.size,
                .memoryTypeIndex = ctx.findMemoryType(req.memoryTypeBits, want_flags),
            };
            if (alloc_mem(ctx.device, &mai, null, &self.vk_memory) == .success) {
                _ = bind_buf(ctx.device, self.vk_buffer, self.vk_memory, 0);
            }
        } else {
            const create_img = ldr.vkCreateImage orelse return;
            const get_req = ldr.vkGetImageMemoryRequirements orelse return;
            const bind_img = ldr.vkBindImageMemory orelse return;
            const create_iv = ldr.vkCreateImageView orelse return;

            const vk_fmt = dxgi.toVkFormat(self.desc.Format);
            const raw_fmt = if (vk_fmt == .undefined) vk.Format.r8g8b8a8_unorm else vk_fmt;
            const is_depth = (raw_fmt == .d32_sfloat or raw_fmt == .d24_unorm_s8_uint or raw_fmt == .d16_unorm or raw_fmt == .d32_sfloat_s8_uint);
            const want_stencil = (raw_fmt == .d24_unorm_s8_uint or raw_fmt == .d32_sfloat_s8_uint);
            const fmt: vk.Format = if (is_depth)
                d3d11_exec.resolveDepthFormat(
                    raw_fmt,
                    if (ctx.supports_d24_s8) vk.FormatFeatureFlags.DEPTH_STENCIL_ATTACHMENT else 0,
                    if (ctx.supports_d32_s8) vk.FormatFeatureFlags.DEPTH_STENCIL_ATTACHMENT else 0,
                    want_stencil,
                )
            else
                raw_fmt;
            var usage: u32 = vk.ImageUsageFlags.TRANSFER_SRC | vk.ImageUsageFlags.TRANSFER_DST | vk.ImageUsageFlags.SAMPLED;
            if ((self.desc.Flags & d3d.D3D12_RESOURCE_FLAGS.ALLOW_RENDER_TARGET) != 0 and !is_depth) usage |= vk.ImageUsageFlags.COLOR_ATTACHMENT;
            if ((self.desc.Flags & d3d.D3D12_RESOURCE_FLAGS.ALLOW_DEPTH_STENCIL) != 0 or is_depth) usage |= vk.ImageUsageFlags.DEPTH_STENCIL_ATTACHMENT;
            if ((self.desc.Flags & d3d.D3D12_RESOURCE_FLAGS.ALLOW_UNORDERED_ACCESS) != 0) usage |= vk.ImageUsageFlags.STORAGE;

            const ici = vk.ImageCreateInfo{
                .imageType = switch (self.desc.Dimension) {
                    .TEXTURE1D => 0,
                    .TEXTURE3D => 2,
                    else => 1,
                },
                .format = fmt,
                .extent = .{
                    .width = @intCast(@max(self.desc.Width, 1)),
                    .height = @max(self.desc.Height, 1),
                    .depth = if (self.desc.Dimension == .TEXTURE3D) @max(self.desc.DepthOrArraySize, 1) else 1,
                },
                .mipLevels = @max(self.desc.MipLevels, 1),
                .arrayLayers = if (self.desc.Dimension == .TEXTURE3D) 1 else @max(self.desc.DepthOrArraySize, 1),
                .samples = @max(self.desc.SampleDesc.Count, 1),
                .usage = usage,
            };
            if (create_img(ctx.device, &ici, null, &self.vk_image) != .success) return;
            var req = vk.MemoryRequirements{};
            get_req(ctx.device, self.vk_image, &req);

            var bound = false;
            if (ctx.sub_allocator) |*sa| {
                if (sa.allocateForRequirements(.device_local, req, true)) |sub_a| {
                    if (bind_img(ctx.device, self.vk_image, sub_a.memory, sub_a.offset) == .success) {
                        self.vk_sub_alloc = sub_a;
                        self.vk_memory = sub_a.memory;
                        bound = true;
                    } else {
                        sa.freeImmediate(sub_a);
                    }
                } else |_| {}
            }
            if (!bound) {
                const alloc_mem = ldr.vkAllocateMemory orelse return;
                const mai = vk.MemoryAllocateInfo{
                    .allocationSize = req.size,
                    .memoryTypeIndex = ctx.findMemoryType(req.memoryTypeBits, vk.MemoryPropertyFlags.DEVICE_LOCAL),
                };
                if (alloc_mem(ctx.device, &mai, null, &self.vk_memory) == .success) {
                    _ = bind_img(ctx.device, self.vk_image, self.vk_memory, 0);
                    bound = true;
                }
            }
            if (bound) {
                const ivci = vk.ImageViewCreateInfo{
                    .image = self.vk_image,
                    .viewType = if (self.desc.Dimension == .TEXTURE3D) 2 else 1,
                    .format = fmt,
                    .subresourceRange = .{
                        .aspectMask = if (is_depth) vk.ImageAspectFlags.DEPTH else vk.ImageAspectFlags.COLOR,
                    },
                };
                _ = create_iv(ctx.device, &ivci, null, &self.vk_image_view);
            }
        }
    }

    fn qi(raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        if (riid.eql(abi.IID.IUnknown) or riid.eql(d3d.IID.ID3D12Object) or
            riid.eql(d3d.IID.ID3D12DeviceChild) or riid.eql(d3d.IID.ID3D12Pageable) or
            riid.eql(d3d.IID.ID3D12Resource) or riid.eql(d3d.IID.ID3D12Resource1) or
            riid.eql(d3d.IID.ID3D12Resource2))
        {
            const self: *Resource12 = @ptrCast(@alignCast(raw));
            _ = self.ref_count.addRef();
            ppv.* = raw;
            return HResult.S_OK;
        }
        logNoInterface("Resource12", riid);
        ppv.* = null;
        return HResult.E_NOINTERFACE;
    }

    fn addRef(raw: *anyopaque) callconv(win_cc) u32 {
        const self: *Resource12 = @ptrCast(@alignCast(raw));
        return self.ref_count.addRef();
    }

    fn release(raw: *anyopaque) callconv(win_cc) u32 {
        const self: *Resource12 = @ptrCast(@alignCast(raw));
        const rem = self.ref_count.release();
        if (rem == 0) {
            self.device.unregisterResource(self);
            if (self.device.vk_ctx.available) {
                const ldr = &self.device.vk_ctx.loader;
                if (self.vk_image_view != vk.NULL_HANDLE) {
                    if (ldr.vkDestroyImageView) |f| f(self.device.vk_ctx.device, self.vk_image_view, null);
                }
                if (self.vk_image != vk.NULL_HANDLE) {
                    if (ldr.vkDestroyImage) |f| f(self.device.vk_ctx.device, self.vk_image, null);
                }
                if (self.vk_buffer != vk.NULL_HANDLE) {
                    if (ldr.vkDestroyBuffer) |f| f(self.device.vk_ctx.device, self.vk_buffer, null);
                }
                if (self.vk_sub_alloc.chunk_id != 0) {
                    if (self.device.vk_ctx.sub_allocator) |*sa| sa.freeImmediate(self.vk_sub_alloc);
                    self.vk_sub_alloc = .{};
                    self.vk_memory = vk.NULL_HANDLE;
                    self.vk_mapped_ptr = null;
                } else if (self.vk_memory != vk.NULL_HANDLE) {
                    if (ldr.vkFreeMemory) |f| f(self.device.vk_ctx.device, self.vk_memory, null);
                }
            }
            if (self.owns_cpu_data) {
                if (self.cpu_data) |b| std.heap.page_allocator.free(b);
            }
            _ = Device12.release(@ptrCast(self.device));
            std.heap.page_allocator.destroy(self);
        }
        return rem;
    }

    fn getDevice(raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self: *Resource12 = @ptrCast(@alignCast(raw));
        return Device12.qi(@ptrCast(self.device), riid, ppv);
    }

    fn map(raw: *anyopaque, _: u32, _: ?*const d3d.D3D12_RANGE, pp_data: ?*?*anyopaque) callconv(win_cc) i32 {
        const self: *Resource12 = @ptrCast(@alignCast(raw));
        if (self.vk_mapped_ptr) |p| {
            if (pp_data) |out| out.* = @ptrCast(p);
            return HResult.S_OK;
        }
        if (self.device.vk_ctx.available and self.vk_memory != vk.NULL_HANDLE and self.vk_sub_alloc.chunk_id == 0 and
            (self.heap_props.Type == .UPLOAD or self.heap_props.Type == .READBACK))
        {
            if (self.device.vk_ctx.loader.vkMapMemory) |vk_map| {
                var ptr: ?*anyopaque = null;
                if (vk_map(self.device.vk_ctx.device, self.vk_memory, 0, vk.WHOLE_SIZE, 0, &ptr) == .success and ptr != null) {
                    if (pp_data) |out| out.* = ptr;
                    return HResult.S_OK;
                }
            }
        }
        if (pp_data) |out| {
            out.* = if (self.cpu_data) |b| @ptrCast(b.ptr) else null;
        }
        return HResult.S_OK;
    }

    fn unmap(raw: *anyopaque, _: u32, _: ?*const d3d.D3D12_RANGE) callconv(win_cc) void {
        const self: *Resource12 = @ptrCast(@alignCast(raw));
        if (self.vk_sub_alloc.chunk_id != 0) return; // Persistent sub-allocator chunk stays mapped.
        if (self.device.vk_ctx.available and self.vk_memory != vk.NULL_HANDLE and
            (self.heap_props.Type == .UPLOAD or self.heap_props.Type == .READBACK))
        {
            if (self.device.vk_ctx.loader.vkUnmapMemory) |vk_unmap| {
                vk_unmap(self.device.vk_ctx.device, self.vk_memory);
            }
        }
    }

    fn getDesc(raw: *anyopaque, out: *d3d.D3D12_RESOURCE_DESC) callconv(win_cc) *d3d.D3D12_RESOURCE_DESC {
        const self: *Resource12 = @ptrCast(@alignCast(raw));
        out.* = self.desc;
        return out;
    }

    fn getGpuVa(raw: *anyopaque) callconv(win_cc) d3d.D3D12_GPU_VIRTUAL_ADDRESS {
        const self: *Resource12 = @ptrCast(@alignCast(raw));
        return if (self.desc.Dimension == .BUFFER) self.gpu_va else 0;
    }

    fn writeToSubresource(raw: *anyopaque, _: u32, _: ?*const d3d.D3D12_BOX, src: *const anyopaque, src_row_pitch: u32, src_depth_pitch: u32) callconv(win_cc) i32 {
        const self: *Resource12 = @ptrCast(@alignCast(raw));
        const dst = self.cpu_data orelse return HResult.S_OK;
        const copy_len = @min(dst.len, @max(src_depth_pitch, src_row_pitch));
        const src_bytes: [*]const u8 = @ptrCast(src);
        @memcpy(dst[0..copy_len], src_bytes[0..copy_len]);
        return HResult.S_OK;
    }

    fn readFromSubresource(raw: *anyopaque, dst_ptr: *anyopaque, dst_row_pitch: u32, dst_depth_pitch: u32, _: u32, _: ?*const d3d.D3D12_BOX) callconv(win_cc) i32 {
        const self: *Resource12 = @ptrCast(@alignCast(raw));
        const src = self.cpu_data orelse return HResult.S_OK;
        const copy_len = @min(src.len, @max(dst_depth_pitch, dst_row_pitch));
        const dst_bytes: [*]u8 = @ptrCast(dst_ptr);
        @memcpy(dst_bytes[0..copy_len], src[0..copy_len]);
        return HResult.S_OK;
    }

    fn getHeapProperties(raw: *anyopaque, p_props: ?*d3d.D3D12_HEAP_PROPERTIES, p_flags: ?*u32) callconv(win_cc) i32 {
        const self: *Resource12 = @ptrCast(@alignCast(raw));
        if (p_props) |p| p.* = self.heap_props;
        if (p_flags) |f| f.* = self.heap_flags;
        return HResult.S_OK;
    }

    fn getProtectedResourceSession(_: *anyopaque, _: *const abi.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
        if (ppv) |p| p.* = null;
        return HResult.DXGI_ERROR_NOT_FOUND;
    }

    fn getDesc1(raw: *anyopaque, out: *d3d.D3D12_RESOURCE_DESC1) callconv(win_cc) *d3d.D3D12_RESOURCE_DESC1 {
        const self: *Resource12 = @ptrCast(@alignCast(raw));
        out.* = .{
            .Dimension = self.desc.Dimension,
            .Alignment = self.desc.Alignment,
            .Width = self.desc.Width,
            .Height = self.desc.Height,
            .DepthOrArraySize = self.desc.DepthOrArraySize,
            .MipLevels = self.desc.MipLevels,
            .Format = self.desc.Format,
            .SampleDesc = self.desc.SampleDesc,
            .Layout = self.desc.Layout,
            .Flags = self.desc.Flags,
            .SamplerFeedbackMipRegion = .{},
        };
        return out;
    }

    const vtbl = ID3D12ResourceVtbl{
        .QueryInterface = qi,
        .AddRef = addRef,
        .Release = release,
        .GetPrivateData = stubGetPrivateData,
        .SetPrivateData = stubSetPrivateData,
        .SetPrivateDataInterface = stubSetPrivateDataInterface,
        .SetName = stubSetName,
        .GetDevice = getDevice,
        .Map = map,
        .Unmap = unmap,
        .GetDesc = getDesc,
        .GetGPUVirtualAddress = getGpuVa,
        .WriteToSubresource = writeToSubresource,
        .ReadFromSubresource = readFromSubresource,
        .GetHeapProperties = getHeapProperties,
        .GetProtectedResourceSession = getProtectedResourceSession,
        .GetDesc1 = getDesc1,
    };
};

// ============================================================================
// ID3D12DescriptorHeap Object
// ============================================================================

pub const DescriptorHeap12 = struct {
    lpVtbl: *const ID3D12DescriptorHeapVtbl = &vtbl,
    ref_count: abi.ComRefCount = .{},
    device: *Device12,
    desc: d3d.D3D12_DESCRIPTOR_HEAP_DESC,
    slots: []DescriptorSlot,

    fn create(device: *Device12, desc: *const d3d.D3D12_DESCRIPTOR_HEAP_DESC) !*DescriptorHeap12 {
        const alloc = std.heap.page_allocator;
        const self = try alloc.create(DescriptorHeap12);
        errdefer alloc.destroy(self);
        const count = @max(desc.NumDescriptors, 1);
        const slots = try alloc.alloc(DescriptorSlot, count);
        @memset(slots, .{});
        self.* = .{ .device = device, .desc = desc.*, .slots = slots };
        _ = device.ref_count.addRef();
        return self;
    }

    fn qi(raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        if (riid.eql(abi.IID.IUnknown) or riid.eql(d3d.IID.ID3D12Object) or
            riid.eql(d3d.IID.ID3D12DeviceChild) or riid.eql(d3d.IID.ID3D12Pageable) or
            riid.eql(d3d.IID.ID3D12DescriptorHeap))
        {
            const self: *DescriptorHeap12 = @ptrCast(@alignCast(raw));
            _ = self.ref_count.addRef();
            ppv.* = raw;
            return HResult.S_OK;
        }
        logNoInterface("DescriptorHeap12", riid);
        ppv.* = null;
        return HResult.E_NOINTERFACE;
    }

    fn addRef(raw: *anyopaque) callconv(win_cc) u32 {
        const self: *DescriptorHeap12 = @ptrCast(@alignCast(raw));
        return self.ref_count.addRef();
    }

    fn release(raw: *anyopaque) callconv(win_cc) u32 {
        const self: *DescriptorHeap12 = @ptrCast(@alignCast(raw));
        const rem = self.ref_count.release();
        if (rem == 0) {
            std.heap.page_allocator.free(self.slots);
            _ = Device12.release(@ptrCast(self.device));
            std.heap.page_allocator.destroy(self);
        }
        return rem;
    }

    fn getDevice(raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self: *DescriptorHeap12 = @ptrCast(@alignCast(raw));
        return Device12.qi(@ptrCast(self.device), riid, ppv);
    }

    fn getDesc(raw: *anyopaque, out: *d3d.D3D12_DESCRIPTOR_HEAP_DESC) callconv(win_cc) *d3d.D3D12_DESCRIPTOR_HEAP_DESC {
        const self: *DescriptorHeap12 = @ptrCast(@alignCast(raw));
        out.* = self.desc;
        return out;
    }

    fn getCpuStart(raw: *anyopaque, out: *d3d.D3D12_CPU_DESCRIPTOR_HANDLE) callconv(win_cc) *d3d.D3D12_CPU_DESCRIPTOR_HANDLE {
        const self: *DescriptorHeap12 = @ptrCast(@alignCast(raw));
        out.* = .{ .ptr = @intFromPtr(self.slots.ptr) };
        return out;
    }

    fn getGpuStart(raw: *anyopaque, out: *d3d.D3D12_GPU_DESCRIPTOR_HANDLE) callconv(win_cc) *d3d.D3D12_GPU_DESCRIPTOR_HANDLE {
        const self: *DescriptorHeap12 = @ptrCast(@alignCast(raw));
        out.* = .{ .ptr = @intFromPtr(self.slots.ptr) };
        return out;
    }

    const vtbl = ID3D12DescriptorHeapVtbl{
        .QueryInterface = qi,
        .AddRef = addRef,
        .Release = release,
        .GetPrivateData = stubGetPrivateData,
        .SetPrivateData = stubSetPrivateData,
        .SetPrivateDataInterface = stubSetPrivateDataInterface,
        .SetName = stubSetName,
        .GetDevice = getDevice,
        .GetDesc = getDesc,
        .GetCPUDescriptorHandleForHeapStart = getCpuStart,
        .GetGPUDescriptorHandleForHeapStart = getGpuStart,
    };
};

// ============================================================================
// ID3D12Fence (Vulkan Timeline Semaphore + Atomic Value + Win32 SetEvent)
// ============================================================================

/// Cross-architecture (x86_64, i386, aarch64) lock-protected 64-bit atomic counter
/// that avoids 64-bit atomic instructions on baseline 32-bit i386 targets.
const AtomicU64Compat = struct {
    lock: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    value: u64 = 0,

    fn init(v: u64) AtomicU64Compat {
        return .{ .value = v };
    }

    fn acquire(self: *AtomicU64Compat) void {
        while (self.lock.swap(1, .acquire) != 0) {
            std.atomic.spinLoopHint();
        }
    }

    fn release(self: *AtomicU64Compat) void {
        self.lock.store(0, .release);
    }

    fn load(self: *AtomicU64Compat) u64 {
        self.acquire();
        defer self.release();
        return self.value;
    }

    fn store(self: *AtomicU64Compat, v: u64) void {
        self.acquire();
        defer self.release();
        self.value = v;
    }

    fn fetchAdd(self: *AtomicU64Compat, delta: u64) u64 {
        self.acquire();
        defer self.release();
        const prev = self.value;
        self.value = prev + delta;
        return prev;
    }
};

pub const Fence12 = struct {
    lpVtbl: *const ID3D12Fence1Vtbl = &vtbl,
    ref_count: abi.ComRefCount = .{},
    device: *Device12,
    completed: AtomicU64Compat,
    flags: u32 = 0,
    vk_semaphore: vk.Semaphore = vk.NULL_HANDLE,

    fn create(device: *Device12, initial_value: u64, flags: u32) !*Fence12 {
        const self = try std.heap.page_allocator.create(Fence12);
        errdefer std.heap.page_allocator.destroy(self);
        self.* = .{
            .device = device,
            .completed = AtomicU64Compat.init(initial_value),
            .flags = flags,
        };
        _ = device.ref_count.addRef();

        if (device.vk_ctx.available) {
            if (device.vk_ctx.loader.vkCreateSemaphore) |create_sem| {
                const stci = VkSemaphoreTypeCreateInfo{ .initialValue = initial_value };
                const sci = vk.SemaphoreCreateInfo{ .pNext = &stci };
                _ = create_sem(device.vk_ctx.device, &sci, null, &self.vk_semaphore);
            }
        }
        return self;
    }

    fn qi(raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        if (riid.eql(abi.IID.IUnknown) or riid.eql(d3d.IID.ID3D12Object) or
            riid.eql(d3d.IID.ID3D12DeviceChild) or riid.eql(d3d.IID.ID3D12Pageable) or
            riid.eql(d3d.IID.ID3D12Fence) or riid.eql(d3d.IID.ID3D12Fence1))
        {
            const self: *Fence12 = @ptrCast(@alignCast(raw));
            _ = self.ref_count.addRef();
            ppv.* = raw;
            return HResult.S_OK;
        }
        logNoInterface("Fence12", riid);
        ppv.* = null;
        return HResult.E_NOINTERFACE;
    }

    fn addRef(raw: *anyopaque) callconv(win_cc) u32 {
        const self: *Fence12 = @ptrCast(@alignCast(raw));
        return self.ref_count.addRef();
    }

    fn release(raw: *anyopaque) callconv(win_cc) u32 {
        const self: *Fence12 = @ptrCast(@alignCast(raw));
        const rem = self.ref_count.release();
        if (rem == 0) {
            if (self.device.vk_ctx.available and self.vk_semaphore != vk.NULL_HANDLE) {
                if (self.device.vk_ctx.loader.vkDestroySemaphore) |f| f(self.device.vk_ctx.device, self.vk_semaphore, null);
            }
            _ = Device12.release(@ptrCast(self.device));
            std.heap.page_allocator.destroy(self);
        }
        return rem;
    }

    fn getDevice(raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self: *Fence12 = @ptrCast(@alignCast(raw));
        return Device12.qi(@ptrCast(self.device), riid, ppv);
    }

    fn getCompletedValue(raw: *anyopaque) callconv(win_cc) u64 {
        const self: *Fence12 = @ptrCast(@alignCast(raw));
        if (self.device.vk_ctx.available and self.vk_semaphore != vk.NULL_HANDLE) {
            if (self.device.vk_ctx.extra.vkGetSemaphoreCounterValue) |get_val| {
                var v: u64 = 0;
                if (get_val(self.device.vk_ctx.device, self.vk_semaphore, &v) == .success) {
                    const cur = self.completed.load();
                    if (v > cur) self.completed.store(v);
                    return @max(v, cur);
                }
            }
        }
        return self.completed.load();
    }

    fn setEventOnCompletion(raw: *anyopaque, value: u64, h_event: ?*anyopaque) callconv(win_cc) i32 {
        const self: *Fence12 = @ptrCast(@alignCast(raw));
        if (self.device.vk_ctx.available and self.vk_semaphore != vk.NULL_HANDLE and getCompletedValue(raw) < value) {
            if (self.device.vk_ctx.extra.vkWaitSemaphores) |wait_s| {
                const sems = [_]vk.Semaphore{self.vk_semaphore};
                const vals = [_]u64{value};
                const wi = VkSemaphoreWaitInfo{ .pSemaphores = &sems, .pValues = &vals };
                _ = wait_s(self.device.vk_ctx.device, &wi, std.math.maxInt(u64));
            }
        }
        if (h_event) |ev| {
            _ = Win32Sync.SetEvent(ev);
        }
        return HResult.S_OK;
    }

    fn signal(raw: *anyopaque, value: u64) callconv(win_cc) i32 {
        const self: *Fence12 = @ptrCast(@alignCast(raw));
        self.completed.store(value);
        if (self.device.vk_ctx.available and self.vk_semaphore != vk.NULL_HANDLE) {
            if (self.device.vk_ctx.extra.vkSignalSemaphore) |sig_s| {
                const si = VkSemaphoreSignalInfo{ .semaphore = self.vk_semaphore, .value = value };
                _ = sig_s(self.device.vk_ctx.device, &si);
            }
        }
        return HResult.S_OK;
    }

    fn getCreationFlags(raw: *anyopaque) callconv(win_cc) u32 {
        const self: *Fence12 = @ptrCast(@alignCast(raw));
        return self.flags;
    }

    const vtbl = ID3D12Fence1Vtbl{
        .QueryInterface = qi,
        .AddRef = addRef,
        .Release = release,
        .GetPrivateData = stubGetPrivateData,
        .SetPrivateData = stubSetPrivateData,
        .SetPrivateDataInterface = stubSetPrivateDataInterface,
        .SetName = stubSetName,
        .GetDevice = getDevice,
        .GetCompletedValue = getCompletedValue,
        .SetEventOnCompletion = setEventOnCompletion,
        .Signal = signal,
        .GetCreationFlags = getCreationFlags,
    };
};

// ============================================================================
// ID3D12QueryHeap & ID3D12CommandAllocator Objects
// ============================================================================

pub const QueryHeap12 = struct {
    lpVtbl: *const ID3D12QueryHeapVtbl = &vtbl,
    ref_count: abi.ComRefCount = .{},
    device: *Device12,
    desc: d3d.D3D12_QUERY_HEAP_DESC,
    vk_query_pool: u64 = vk.NULL_HANDLE,

    fn create(device: *Device12, desc: *const d3d.D3D12_QUERY_HEAP_DESC) !*QueryHeap12 {
        const self = try std.heap.page_allocator.create(QueryHeap12);
        errdefer std.heap.page_allocator.destroy(self);
        self.* = .{ .device = device, .desc = desc.* };
        _ = device.ref_count.addRef();
        if (device.vk_ctx.available) {
            if (device.vk_ctx.extra.vkCreateQueryPool) |create_qp| {
                const qci = VkQueryPoolCreateInfo{
                    .queryType = switch (desc.Type) {
                        .TIMESTAMP => 2,
                        .PIPELINE_STATISTICS => 1,
                        else => 0,
                    },
                    .queryCount = @max(desc.Count, 1),
                };
                _ = create_qp(device.vk_ctx.device, &qci, null, &self.vk_query_pool);
            }
        }
        return self;
    }

    fn qi(raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        if (riid.eql(abi.IID.IUnknown) or riid.eql(d3d.IID.ID3D12Object) or
            riid.eql(d3d.IID.ID3D12DeviceChild) or riid.eql(d3d.IID.ID3D12Pageable) or
            riid.eql(d3d.IID.ID3D12QueryHeap))
        {
            const self: *QueryHeap12 = @ptrCast(@alignCast(raw));
            _ = self.ref_count.addRef();
            ppv.* = raw;
            return HResult.S_OK;
        }
        logNoInterface("QueryHeap12", riid);
        ppv.* = null;
        return HResult.E_NOINTERFACE;
    }

    fn addRef(raw: *anyopaque) callconv(win_cc) u32 {
        const self: *QueryHeap12 = @ptrCast(@alignCast(raw));
        return self.ref_count.addRef();
    }

    fn release(raw: *anyopaque) callconv(win_cc) u32 {
        const self: *QueryHeap12 = @ptrCast(@alignCast(raw));
        const rem = self.ref_count.release();
        if (rem == 0) {
            if (self.device.vk_ctx.available and self.vk_query_pool != vk.NULL_HANDLE) {
                if (self.device.vk_ctx.extra.vkDestroyQueryPool) |f| f(self.device.vk_ctx.device, self.vk_query_pool, null);
            }
            _ = Device12.release(@ptrCast(self.device));
            std.heap.page_allocator.destroy(self);
        }
        return rem;
    }

    fn getDevice(raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self: *QueryHeap12 = @ptrCast(@alignCast(raw));
        return Device12.qi(@ptrCast(self.device), riid, ppv);
    }

    const vtbl = ID3D12QueryHeapVtbl{
        .QueryInterface = qi,
        .AddRef = addRef,
        .Release = release,
        .GetPrivateData = stubGetPrivateData,
        .SetPrivateData = stubSetPrivateData,
        .SetPrivateDataInterface = stubSetPrivateDataInterface,
        .SetName = stubSetName,
        .GetDevice = getDevice,
    };
};

pub const CommandAllocator12 = struct {
    lpVtbl: *const ID3D12CommandAllocatorVtbl = &vtbl,
    ref_count: abi.ComRefCount = .{},
    device: *Device12,
    list_type: d3d.D3D12_COMMAND_LIST_TYPE,
    vk_pool: vk.CommandPool = vk.NULL_HANDLE,

    fn create(device: *Device12, list_type: d3d.D3D12_COMMAND_LIST_TYPE) !*CommandAllocator12 {
        const self = try std.heap.page_allocator.create(CommandAllocator12);
        errdefer std.heap.page_allocator.destroy(self);
        self.* = .{ .device = device, .list_type = list_type };
        _ = device.ref_count.addRef();

        if (device.vk_ctx.available) {
            if (device.vk_ctx.loader.vkCreateCommandPool) |create_cp| {
                const cpci = vk.CommandPoolCreateInfo{
                    .flags = 0x2, // VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT
                    .queueFamilyIndex = device.vk_ctx.queue_family,
                };
                _ = create_cp(device.vk_ctx.device, &cpci, null, &self.vk_pool);
            }
        }
        return self;
    }

    fn qi(raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        if (riid.eql(abi.IID.IUnknown) or riid.eql(d3d.IID.ID3D12Object) or
            riid.eql(d3d.IID.ID3D12DeviceChild) or riid.eql(d3d.IID.ID3D12Pageable) or
            riid.eql(d3d.IID.ID3D12CommandAllocator))
        {
            const self: *CommandAllocator12 = @ptrCast(@alignCast(raw));
            _ = self.ref_count.addRef();
            ppv.* = raw;
            return HResult.S_OK;
        }
        logNoInterface("CommandAllocator12", riid);
        ppv.* = null;
        return HResult.E_NOINTERFACE;
    }

    fn addRef(raw: *anyopaque) callconv(win_cc) u32 {
        const self: *CommandAllocator12 = @ptrCast(@alignCast(raw));
        return self.ref_count.addRef();
    }

    fn release(raw: *anyopaque) callconv(win_cc) u32 {
        const self: *CommandAllocator12 = @ptrCast(@alignCast(raw));
        const rem = self.ref_count.release();
        if (rem == 0) {
            if (self.device.vk_ctx.available and self.vk_pool != vk.NULL_HANDLE) {
                if (self.device.vk_ctx.loader.vkDestroyCommandPool) |f| f(self.device.vk_ctx.device, self.vk_pool, null);
            }
            _ = Device12.release(@ptrCast(self.device));
            std.heap.page_allocator.destroy(self);
        }
        return rem;
    }

    fn getDevice(raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self: *CommandAllocator12 = @ptrCast(@alignCast(raw));
        return Device12.qi(@ptrCast(self.device), riid, ppv);
    }

    fn reset(raw: *anyopaque) callconv(win_cc) i32 {
        const self: *CommandAllocator12 = @ptrCast(@alignCast(raw));
        if (self.device.vk_ctx.available and self.vk_pool != vk.NULL_HANDLE) {
            if (self.device.vk_ctx.extra.vkResetCommandPool) |f| {
                _ = f(self.device.vk_ctx.device, self.vk_pool, 0);
            }
        }
        return HResult.S_OK;
    }

    const vtbl = ID3D12CommandAllocatorVtbl{
        .QueryInterface = qi,
        .AddRef = addRef,
        .Release = release,
        .GetPrivateData = stubGetPrivateData,
        .SetPrivateData = stubSetPrivateData,
        .SetPrivateDataInterface = stubSetPrivateDataInterface,
        .SetName = stubSetName,
        .GetDevice = getDevice,
        .Reset = reset,
    };
};

// ============================================================================
// ID3D12GraphicsCommandList..7 (Vulkan 1.3 Command Buffer + Dynamic Rendering)
// ============================================================================

pub const GraphicsCommandList12 = struct {
    lpVtbl: *const ID3D12GraphicsCommandList7Vtbl = &vtbl,
    ref_count: abi.ComRefCount = .{},
    device: *Device12,
    list_type: d3d.D3D12_COMMAND_LIST_TYPE,
    allocator_obj: ?*CommandAllocator12 = null,
    vk_cmd: vk.CommandBuffer = null,
    is_recording: bool = false,
    in_rendering: bool = false,

    // Bound state
    cur_pso: ?*PipelineState12 = null,
    cur_gfx_rs: ?*RootSignature12 = null,
    cur_cmp_rs: ?*RootSignature12 = null,
    cur_rtvs: [8]?*Resource12 = @splat(null),
    cur_rtv_count: u32 = 0,
    cur_dsv: ?*Resource12 = null,
    cur_topology: d3d.D3D_PRIMITIVE_TOPOLOGY = .TRIANGLELIST,
    blend_factor: [4]f32 = .{ 1, 1, 1, 1 },
    stencil_ref: u32 = 0,

    // Recorded command counters for verification/telemetry
    draw_count: u32 = 0,
    dispatch_count: u32 = 0,
    barrier_count: u32 = 0,
    copy_count: u32 = 0,
    clear_count: u32 = 0,

    fn create(
        device: *Device12,
        list_type: d3d.D3D12_COMMAND_LIST_TYPE,
        alloc_opt: ?*CommandAllocator12,
        pso_opt: ?*PipelineState12,
    ) !*GraphicsCommandList12 {
        const self = try std.heap.page_allocator.create(GraphicsCommandList12);
        errdefer std.heap.page_allocator.destroy(self);
        self.* = .{
            .device = device,
            .list_type = list_type,
            .allocator_obj = alloc_opt,
            .cur_pso = pso_opt,
        };
        _ = device.ref_count.addRef();
        if (alloc_opt) |ca| {
            _ = self.beginRecording(ca, pso_opt);
        }
        return self;
    }

    fn beginRecording(self: *GraphicsCommandList12, ca: *CommandAllocator12, pso_opt: ?*PipelineState12) i32 {
        self.allocator_obj = ca;
        self.cur_pso = pso_opt;
        self.in_rendering = false;
        self.is_recording = true;
        self.draw_count = 0;
        self.dispatch_count = 0;
        self.barrier_count = 0;
        self.copy_count = 0;
        self.clear_count = 0;

        if (self.device.vk_ctx.available and ca.vk_pool != vk.NULL_HANDLE) {
            const ldr = &self.device.vk_ctx.loader;
            if (self.vk_cmd == null) {
                if (ldr.vkAllocateCommandBuffers) |alloc_cb| {
                    const ai = vk.CommandBufferAllocateInfo{ .commandPool = ca.vk_pool, .commandBufferCount = 1 };
                    _ = alloc_cb(self.device.vk_ctx.device, &ai, @ptrCast(&self.vk_cmd));
                }
            } else if (ldr.vkResetCommandBuffer) |reset_cb| {
                _ = reset_cb(self.vk_cmd, 0);
            }
            if (self.vk_cmd != null) {
                if (ldr.vkBeginCommandBuffer) |begin_cb| {
                    const bi = vk.CommandBufferBeginInfo{};
                    _ = begin_cb(self.vk_cmd, &bi);
                }
                if (pso_opt) |pso| {
                    if (pso.vk_pipeline != vk.NULL_HANDLE) {
                        if (ldr.vkCmdBindPipeline) |bp| bp(self.vk_cmd, if (pso.is_compute) 1 else 0, pso.vk_pipeline);
                    }
                }
            }
        }
        return HResult.S_OK;
    }

    fn ensureRenderingActive(self: *GraphicsCommandList12) void {
        if (self.in_rendering or !self.device.vk_ctx.available or self.vk_cmd == null) return;
        const begin_rend = self.device.vk_ctx.loader.vkCmdBeginRendering orelse return;
        var color_atts: [8]vk.RenderingAttachmentInfo = @splat(.{});
        var count: u32 = 0;
        var width: u32 = 1;
        var height: u32 = 1;
        for (0..self.cur_rtv_count) |i| {
            if (self.cur_rtvs[i]) |res| {
                if (res.vk_image_view != vk.NULL_HANDLE) {
                    color_atts[count] = .{
                        .imageView = res.vk_image_view,
                        .imageLayout = .color_attachment_optimal,
                        .loadOp = .load,
                        .storeOp = .store,
                    };
                    width = @intCast(@max(res.desc.Width, 1));
                    height = @max(res.desc.Height, 1);
                    count += 1;
                }
            }
        }
        if (count == 0 and self.cur_dsv == null) return;
        var depth_att = vk.RenderingAttachmentInfo{
            .imageLayout = .depth_stencil_attachment_optimal,
            .loadOp = .load,
            .storeOp = .store,
        };
        var has_depth = false;
        if (self.cur_dsv) |dres| {
            if (dres.vk_image_view != vk.NULL_HANDLE) {
                depth_att.imageView = dres.vk_image_view;
                has_depth = true;
                if (count == 0) {
                    width = @intCast(@max(dres.desc.Width, 1));
                    height = @max(dres.desc.Height, 1);
                }
            }
        }
        const ri = vk.RenderingInfo{
            .renderArea = .{ .offset = .{ .x = 0, .y = 0 }, .extent = .{ .width = width, .height = height } },
            .colorAttachmentCount = count,
            .pColorAttachments = if (count > 0) &color_atts else null,
            .pDepthAttachment = if (has_depth) &depth_att else null,
        };
        begin_rend(self.vk_cmd, &ri);
        self.in_rendering = true;
    }

    fn endRenderingIfActive(self: *GraphicsCommandList12) void {
        if (!self.in_rendering) return;
        if (self.device.vk_ctx.available and self.vk_cmd != null) {
            if (self.device.vk_ctx.loader.vkCmdEndRendering) |end_rend| {
                end_rend(self.vk_cmd);
            }
        }
        self.in_rendering = false;
    }

    fn qi(raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        if (riid.eql(abi.IID.IUnknown) or riid.eql(d3d.IID.ID3D12Object) or
            riid.eql(d3d.IID.ID3D12DeviceChild) or riid.eql(d3d.IID.ID3D12CommandList) or
            riid.eql(d3d.IID.ID3D12GraphicsCommandList) or riid.eql(d3d.IID.ID3D12GraphicsCommandList1) or
            riid.eql(d3d.IID.ID3D12GraphicsCommandList2) or riid.eql(d3d.IID.ID3D12GraphicsCommandList3) or
            riid.eql(d3d.IID.ID3D12GraphicsCommandList4) or riid.eql(d3d.IID.ID3D12GraphicsCommandList5) or
            riid.eql(d3d.IID.ID3D12GraphicsCommandList6) or riid.eql(d3d.IID.ID3D12GraphicsCommandList7))
        {
            const self: *GraphicsCommandList12 = @ptrCast(@alignCast(raw));
            _ = self.ref_count.addRef();
            ppv.* = raw;
            return HResult.S_OK;
        }
        trace.log("bitters-d3d12: GraphicsCommandList12.QI E_NOINTERFACE {{{x:0>8}-{x:0>4}-{x:0>4}-{x:0>2}{x:0>2}-{x:0>2}{x:0>2}{x:0>2}{x:0>2}{x:0>2}{x:0>2}}}\n", .{
            riid.data1, riid.data2, riid.data3,
            riid.data4[0], riid.data4[1], riid.data4[2], riid.data4[3],
            riid.data4[4], riid.data4[5], riid.data4[6], riid.data4[7],
        });
        ppv.* = null;
        return HResult.E_NOINTERFACE;
    }

    fn addRef(raw: *anyopaque) callconv(win_cc) u32 {
        const self: *GraphicsCommandList12 = @ptrCast(@alignCast(raw));
        return self.ref_count.addRef();
    }

    fn release(raw: *anyopaque) callconv(win_cc) u32 {
        const self: *GraphicsCommandList12 = @ptrCast(@alignCast(raw));
        const rem = self.ref_count.release();
        if (rem == 0) {
            _ = Device12.release(@ptrCast(self.device));
            std.heap.page_allocator.destroy(self);
        }
        return rem;
    }

    fn getDevice(raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self: *GraphicsCommandList12 = @ptrCast(@alignCast(raw));
        return Device12.qi(@ptrCast(self.device), riid, ppv);
    }

    fn getType(raw: *anyopaque) callconv(win_cc) d3d.D3D12_COMMAND_LIST_TYPE {
        const self: *GraphicsCommandList12 = @ptrCast(@alignCast(raw));
        return self.list_type;
    }

    fn close(raw: *anyopaque) callconv(win_cc) i32 {
        const self: *GraphicsCommandList12 = @ptrCast(@alignCast(raw));
        self.endRenderingIfActive();
        if (self.device.vk_ctx.available and self.vk_cmd != null and self.is_recording) {
            if (self.device.vk_ctx.loader.vkEndCommandBuffer) |end_cb| _ = end_cb(self.vk_cmd);
        }
        self.is_recording = false;
        return HResult.S_OK;
    }

    fn reset(raw: *anyopaque, alloc_raw: ?*anyopaque, pso_raw: ?*anyopaque) callconv(win_cc) i32 {
        const self: *GraphicsCommandList12 = @ptrCast(@alignCast(raw));
        const ca: *CommandAllocator12 = @ptrCast(@alignCast(alloc_raw orelse return HResult.E_INVALIDARG));
        const pso: ?*PipelineState12 = if (pso_raw) |p| @ptrCast(@alignCast(p)) else null;
        return self.beginRecording(ca, pso);
    }

    fn clearState(raw: *anyopaque, pso_raw: ?*anyopaque) callconv(win_cc) void {
        const self: *GraphicsCommandList12 = @ptrCast(@alignCast(raw));
        self.endRenderingIfActive();
        self.cur_pso = if (pso_raw) |p| @ptrCast(@alignCast(p)) else null;
        self.cur_gfx_rs = null;
        self.cur_cmp_rs = null;
        self.cur_rtv_count = 0;
        self.cur_dsv = null;
    }

    fn drawInstanced(raw: *anyopaque, vtx_count: u32, inst_count: u32, start_vtx: u32, start_inst: u32) callconv(win_cc) void {
        const self: *GraphicsCommandList12 = @ptrCast(@alignCast(raw));
        self.draw_count += 1;
        self.ensureRenderingActive();
        if (self.device.vk_ctx.available and self.vk_cmd != null) {
            if (self.device.vk_ctx.loader.vkCmdDraw) |f| f(self.vk_cmd, vtx_count, inst_count, start_vtx, start_inst);
        }
    }

    fn drawIndexedInstanced(raw: *anyopaque, idx_count: u32, inst_count: u32, start_idx: u32, base_vtx: i32, start_inst: u32) callconv(win_cc) void {
        const self: *GraphicsCommandList12 = @ptrCast(@alignCast(raw));
        self.draw_count += 1;
        self.ensureRenderingActive();
        if (self.device.vk_ctx.available and self.vk_cmd != null) {
            if (self.device.vk_ctx.loader.vkCmdDrawIndexed) |f| f(self.vk_cmd, idx_count, inst_count, start_idx, base_vtx, start_inst);
        }
    }

    fn dispatch(raw: *anyopaque, x: u32, y: u32, z: u32) callconv(win_cc) void {
        const self: *GraphicsCommandList12 = @ptrCast(@alignCast(raw));
        self.dispatch_count += 1;
        self.endRenderingIfActive();
        if (self.device.vk_ctx.available and self.vk_cmd != null) {
            if (self.device.vk_ctx.extra.vkCmdDispatch) |f| f(self.vk_cmd, x, y, z);
        }
    }

    fn copyBufferRegion(raw: *anyopaque, dst_raw: ?*anyopaque, dst_off: u64, src_raw: ?*anyopaque, src_off: u64, num_bytes: u64) callconv(win_cc) void {
        const self: *GraphicsCommandList12 = @ptrCast(@alignCast(raw));
        self.copy_count += 1;
        self.endRenderingIfActive();
        const dst: *Resource12 = @ptrCast(@alignCast(dst_raw orelse return));
        const src: *Resource12 = @ptrCast(@alignCast(src_raw orelse return));
        if (dst.cpu_data != null and src.cpu_data != null) {
            const d = dst.cpu_data.?;
            const s = src.cpu_data.?;
            const doff: usize = @intCast(@min(dst_off, d.len));
            const soff: usize = @intCast(@min(src_off, s.len));
            const n: usize = @intCast(@min(num_bytes, @min(d.len - doff, s.len - soff)));
            @memcpy(d[doff .. doff + n], s[soff .. soff + n]);
        }
        if (self.device.vk_ctx.available and self.vk_cmd != null and dst.vk_buffer != vk.NULL_HANDLE and src.vk_buffer != vk.NULL_HANDLE) {
            if (self.device.vk_ctx.extra.vkCmdCopyBuffer) |f| {
                const region = VkBufferCopy{ .srcOffset = src_off, .dstOffset = dst_off, .size = num_bytes };
                f(self.vk_cmd, src.vk_buffer, dst.vk_buffer, 1, @ptrCast(&region));
            }
        }
    }

    fn copyTextureRegion(raw: *anyopaque, dst_loc: ?*const d3d.D3D12_TEXTURE_COPY_LOCATION, dst_x: u32, dst_y: u32, dst_z: u32, src_loc: ?*const d3d.D3D12_TEXTURE_COPY_LOCATION, _: ?*const d3d.D3D12_BOX) callconv(win_cc) void {
        const self: *GraphicsCommandList12 = @ptrCast(@alignCast(raw));
        self.copy_count += 1;
        self.endRenderingIfActive();
        const dl = dst_loc orelse return;
        const sl = src_loc orelse return;
        const dst: *Resource12 = @ptrCast(@alignCast(dl.pResource orelse return));
        const src: *Resource12 = @ptrCast(@alignCast(sl.pResource orelse return));
        if (self.device.vk_ctx.available and self.vk_cmd != null) {
            if (sl.Type == .PLACED_FOOTPRINT and dl.Type == .SUBRESOURCE_INDEX and src.vk_buffer != vk.NULL_HANDLE and dst.vk_image != vk.NULL_HANDLE) {
                if (self.device.vk_ctx.loader.vkCmdCopyBufferToImage) |f| {
                    const fp = sl.u.PlacedFootprint;
                    const reg = vk.BufferImageCopy{
                        .bufferOffset = fp.Offset,
                        .imageOffset = .{ .x = @intCast(dst_x), .y = @intCast(dst_y), .z = @intCast(dst_z) },
                        .imageExtent = .{ .width = @max(fp.Footprint.Width, 1), .height = @max(fp.Footprint.Height, 1), .depth = @max(fp.Footprint.Depth, 1) },
                    };
                    f(self.vk_cmd, src.vk_buffer, dst.vk_image, .transfer_dst_optimal, 1, @ptrCast(&reg));
                }
            } else if (sl.Type == .SUBRESOURCE_INDEX and dl.Type == .PLACED_FOOTPRINT and src.vk_image != vk.NULL_HANDLE and dst.vk_buffer != vk.NULL_HANDLE) {
                if (self.device.vk_ctx.loader.vkCmdCopyImageToBuffer) |f| {
                    const fp = dl.u.PlacedFootprint;
                    const reg = vk.BufferImageCopy{
                        .bufferOffset = fp.Offset,
                        .imageExtent = .{ .width = @max(fp.Footprint.Width, 1), .height = @max(fp.Footprint.Height, 1), .depth = @max(fp.Footprint.Depth, 1) },
                    };
                    f(self.vk_cmd, src.vk_image, .transfer_src_optimal, dst.vk_buffer, 1, @ptrCast(&reg));
                }
            }
        }
    }

    fn copyResource(raw: *anyopaque, dst_raw: ?*anyopaque, src_raw: ?*anyopaque) callconv(win_cc) void {
        const self: *GraphicsCommandList12 = @ptrCast(@alignCast(raw));
        self.copy_count += 1;
        self.endRenderingIfActive();
        const dst: *Resource12 = @ptrCast(@alignCast(dst_raw orelse return));
        const src: *Resource12 = @ptrCast(@alignCast(src_raw orelse return));
        if (dst.cpu_data != null and src.cpu_data != null) {
            const n = @min(dst.cpu_data.?.len, src.cpu_data.?.len);
            @memcpy(dst.cpu_data.?[0..n], src.cpu_data.?[0..n]);
        }
        if (self.device.vk_ctx.available and self.vk_cmd != null) {
            if (dst.vk_buffer != vk.NULL_HANDLE and src.vk_buffer != vk.NULL_HANDLE) {
                if (self.device.vk_ctx.extra.vkCmdCopyBuffer) |f| {
                    const region = VkBufferCopy{ .size = @min(dst.byte_size, src.byte_size) };
                    f(self.vk_cmd, src.vk_buffer, dst.vk_buffer, 1, @ptrCast(&region));
                }
            } else if (dst.vk_image != vk.NULL_HANDLE and src.vk_image != vk.NULL_HANDLE) {
                if (self.device.vk_ctx.extra.vkCmdCopyImage) |f| {
                    const region = VkImageCopy{
                        .extent = .{ .width = @intCast(@max(dst.desc.Width, 1)), .height = @max(dst.desc.Height, 1), .depth = 1 },
                    };
                    f(self.vk_cmd, src.vk_image, .transfer_src_optimal, dst.vk_image, .transfer_dst_optimal, 1, @ptrCast(&region));
                }
            }
        }
    }

    fn iaSetPrimitiveTopology(raw: *anyopaque, topo: d3d.D3D_PRIMITIVE_TOPOLOGY) callconv(win_cc) void {
        const self: *GraphicsCommandList12 = @ptrCast(@alignCast(raw));
        self.cur_topology = topo;
    }

    fn rsSetViewports(raw: *anyopaque, num: u32, p_vps: ?[*]const d3d.D3D12_VIEWPORT) callconv(win_cc) void {
        const self: *GraphicsCommandList12 = @ptrCast(@alignCast(raw));
        const vps = p_vps orelse return;
        if (num == 0 or !self.device.vk_ctx.available or self.vk_cmd == null) return;
        const set_vp = self.device.vk_ctx.loader.vkCmdSetViewport orelse return;
        var vk_vps: [16]vk.Viewport = undefined;
        const n = @min(num, 16);
        for (0..n) |i| {
            // Flip Y viewport for Vulkan coordinate space parity with D3D12
            vk_vps[i] = .{
                .x = vps[i].TopLeftX,
                .y = vps[i].TopLeftY + vps[i].Height,
                .width = vps[i].Width,
                .height = -vps[i].Height,
                .minDepth = vps[i].MinDepth,
                .maxDepth = vps[i].MaxDepth,
            };
        }
        set_vp(self.vk_cmd, 0, n, &vk_vps);
    }

    fn rsSetScissorRects(raw: *anyopaque, num: u32, p_rects: ?[*]const d3d.D3D12_RECT) callconv(win_cc) void {
        const self: *GraphicsCommandList12 = @ptrCast(@alignCast(raw));
        const rects = p_rects orelse return;
        if (num == 0 or !self.device.vk_ctx.available or self.vk_cmd == null) return;
        const set_sc = self.device.vk_ctx.loader.vkCmdSetScissor orelse return;
        var vk_rects: [16]vk.Rect2D = undefined;
        const n = @min(num, 16);
        for (0..n) |i| {
            vk_rects[i] = .{
                .offset = .{ .x = rects[i].left, .y = rects[i].top },
                .extent = .{
                    .width = @intCast(@max(rects[i].right - rects[i].left, 0)),
                    .height = @intCast(@max(rects[i].bottom - rects[i].top, 0)),
                },
            };
        }
        set_sc(self.vk_cmd, 0, n, &vk_rects);
    }

    fn omSetBlendFactor(raw: *anyopaque, factor: ?*const [4]f32) callconv(win_cc) void {
        const self: *GraphicsCommandList12 = @ptrCast(@alignCast(raw));
        if (factor) |f| self.blend_factor = f.*;
    }

    fn omSetStencilRef(raw: *anyopaque, ref: u32) callconv(win_cc) void {
        const self: *GraphicsCommandList12 = @ptrCast(@alignCast(raw));
        self.stencil_ref = ref;
    }

    fn setPipelineState(raw: *anyopaque, pso_raw: ?*anyopaque) callconv(win_cc) void {
        const self: *GraphicsCommandList12 = @ptrCast(@alignCast(raw));
        const pso: ?*PipelineState12 = if (pso_raw) |p| @ptrCast(@alignCast(p)) else null;
        self.cur_pso = pso;
        if (pso) |p| {
            if (self.device.vk_ctx.available and self.vk_cmd != null and p.vk_pipeline != vk.NULL_HANDLE) {
                if (self.device.vk_ctx.loader.vkCmdBindPipeline) |bp| {
                    bp(self.vk_cmd, if (p.is_compute) 1 else 0, p.vk_pipeline);
                }
            }
        }
    }

    fn resourceBarrier(raw: *anyopaque, num: u32, p_barriers: ?[*]const d3d.D3D12_RESOURCE_BARRIER) callconv(win_cc) void {
        const self: *GraphicsCommandList12 = @ptrCast(@alignCast(raw));
        const barriers = p_barriers orelse return;
        self.barrier_count += num;
        self.endRenderingIfActive();

        if (!self.device.vk_ctx.available or self.vk_cmd == null) return;
        const cmd_b2 = self.device.vk_ctx.loader.vkCmdPipelineBarrier2 orelse return;

        var img_bars: [32]vk.ImageMemoryBarrier2 = undefined;
        var buf_bars: [32]vk.BufferMemoryBarrier2 = undefined;
        var img_n: u32 = 0;
        var buf_n: u32 = 0;

        for (0..num) |i| {
            const b = barriers[i];
            if (b.Type == .TRANSITION) {
                const res: *Resource12 = @ptrCast(@alignCast(b.u.Transition.pResource orelse continue));
                const src_s = d3d12StateToVkStage(b.u.Transition.StateBefore);
                const dst_s = d3d12StateToVkStage(b.u.Transition.StateAfter);
                const src_a = d3d12StateToVkAccess(b.u.Transition.StateBefore);
                const dst_a = d3d12StateToVkAccess(b.u.Transition.StateAfter);
                if (res.vk_image != vk.NULL_HANDLE and img_n < 32) {
                    const new_l = d3d12StateToVkLayout(b.u.Transition.StateAfter);
                    img_bars[img_n] = .{
                        .srcStageMask = src_s,
                        .srcAccessMask = src_a,
                        .dstStageMask = dst_s,
                        .dstAccessMask = dst_a,
                        .oldLayout = res.vk_layout,
                        .newLayout = new_l,
                        .image = res.vk_image,
                    };
                    res.vk_layout = new_l;
                    img_n += 1;
                } else if (res.vk_buffer != vk.NULL_HANDLE and buf_n < 32) {
                    buf_bars[buf_n] = .{
                        .srcStageMask = src_s,
                        .srcAccessMask = src_a,
                        .dstStageMask = dst_s,
                        .dstAccessMask = dst_a,
                        .buffer = res.vk_buffer,
                    };
                    buf_n += 1;
                }
            }
        }
        if (img_n > 0 or buf_n > 0) {
            const dep = vk.DependencyInfo{
                .bufferMemoryBarrierCount = buf_n,
                .pBufferMemoryBarriers = if (buf_n > 0) &buf_bars else null,
                .imageMemoryBarrierCount = img_n,
                .pImageMemoryBarriers = if (img_n > 0) &img_bars else null,
            };
            cmd_b2(self.vk_cmd, &dep);
        }
    }

    fn setComputeRootSignature(raw: *anyopaque, rs_raw: ?*anyopaque) callconv(win_cc) void {
        const self: *GraphicsCommandList12 = @ptrCast(@alignCast(raw));
        self.cur_cmp_rs = if (rs_raw) |r| @ptrCast(@alignCast(r)) else null;
    }

    fn setGraphicsRootSignature(raw: *anyopaque, rs_raw: ?*anyopaque) callconv(win_cc) void {
        const self: *GraphicsCommandList12 = @ptrCast(@alignCast(raw));
        self.cur_gfx_rs = if (rs_raw) |r| @ptrCast(@alignCast(r)) else null;
    }

    fn pushRootConstants(self: *GraphicsCommandList12, rs_opt: ?*RootSignature12, root_idx: u32, num_vals: u32, data_ptr: *const anyopaque, dest_off_32: u32) void {
        const rs = rs_opt orelse return;
        if (!self.device.vk_ctx.available or self.vk_cmd == null or rs.vk_pipeline_layout == vk.NULL_HANDLE) return;
        const push_fn = self.device.vk_ctx.extra.vkCmdPushConstants orelse return;
        if (root_idx >= rs.vk_layout.param_mappings.items.len) return;
        const pm = rs.vk_layout.param_mappings.items[root_idx];
        push_fn(self.vk_cmd, rs.vk_pipeline_layout, pm.vk_stage_flags, pm.push_constant_offset + dest_off_32 * 4, num_vals * 4, data_ptr);
    }

    fn setComputeRoot32BitConstant(raw: *anyopaque, idx: u32, val: u32, off: u32) callconv(win_cc) void {
        const self: *GraphicsCommandList12 = @ptrCast(@alignCast(raw));
        var v = val;
        self.pushRootConstants(self.cur_cmp_rs, idx, 1, &v, off);
    }

    fn setGraphicsRoot32BitConstant(raw: *anyopaque, idx: u32, val: u32, off: u32) callconv(win_cc) void {
        const self: *GraphicsCommandList12 = @ptrCast(@alignCast(raw));
        var v = val;
        self.pushRootConstants(self.cur_gfx_rs, idx, 1, &v, off);
    }

    fn setComputeRoot32BitConstants(raw: *anyopaque, idx: u32, num: u32, ptr: ?*const anyopaque, off: u32) callconv(win_cc) void {
        const self: *GraphicsCommandList12 = @ptrCast(@alignCast(raw));
        if (ptr) |p| self.pushRootConstants(self.cur_cmp_rs, idx, num, p, off);
    }

    fn setGraphicsRoot32BitConstants(raw: *anyopaque, idx: u32, num: u32, ptr: ?*const anyopaque, off: u32) callconv(win_cc) void {
        const self: *GraphicsCommandList12 = @ptrCast(@alignCast(raw));
        if (ptr) |p| self.pushRootConstants(self.cur_gfx_rs, idx, num, p, off);
    }

    fn iaSetIndexBuffer(raw: *anyopaque, p_view: ?*const d3d.D3D12_INDEX_BUFFER_VIEW) callconv(win_cc) void {
        const self: *GraphicsCommandList12 = @ptrCast(@alignCast(raw));
        const view = p_view orelse return;
        if (!self.device.vk_ctx.available or self.vk_cmd == null) return;
        const bind_ib = self.device.vk_ctx.loader.vkCmdBindIndexBuffer orelse return;
        const resolved = self.device.resolveGpuVa(view.BufferLocation) orelse return;
        if (resolved.res.vk_buffer != vk.NULL_HANDLE) {
            const idx_ty: vk.IndexType = if (view.Format == .R16_UINT) .uint16 else .uint32;
            bind_ib(self.vk_cmd, resolved.res.vk_buffer, resolved.offset, idx_ty);
        }
    }

    fn iaSetVertexBuffers(raw: *anyopaque, start_slot: u32, num_views: u32, p_views: ?[*]const d3d.D3D12_VERTEX_BUFFER_VIEW) callconv(win_cc) void {
        const self: *GraphicsCommandList12 = @ptrCast(@alignCast(raw));
        const views = p_views orelse return;
        if (num_views == 0 or !self.device.vk_ctx.available or self.vk_cmd == null) return;
        const bind_vb = self.device.vk_ctx.loader.vkCmdBindVertexBuffers orelse return;
        var bufs: [16]vk.Buffer = @splat(vk.NULL_HANDLE);
        var offs: [16]u64 = @splat(0);
        const n = @min(num_views, 16);
        var valid: u32 = 0;
        for (0..n) |i| {
            if (self.device.resolveGpuVa(views[i].BufferLocation)) |r| {
                if (r.res.vk_buffer != vk.NULL_HANDLE) {
                    bufs[i] = r.res.vk_buffer;
                    offs[i] = r.offset;
                    valid += 1;
                }
            }
        }
        if (valid == n) {
            bind_vb(self.vk_cmd, start_slot, n, &bufs, &offs);
        }
    }

    fn omSetRenderTargets(raw: *anyopaque, num_rtvs: u32, p_rtvs: ?[*]const d3d.D3D12_CPU_DESCRIPTOR_HANDLE, single_range: i32, p_dsv: ?*const d3d.D3D12_CPU_DESCRIPTOR_HANDLE) callconv(win_cc) void {
        const self: *GraphicsCommandList12 = @ptrCast(@alignCast(raw));
        self.endRenderingIfActive();
        self.cur_rtv_count = @min(num_rtvs, 8);
        @memset(&self.cur_rtvs, null);
        if (p_rtvs) |rtvs| {
            for (0..self.cur_rtv_count) |i| {
                const addr = if (single_range != 0) rtvs[0].ptr + i * DESCRIPTOR_HANDLE_STRIDE else rtvs[i].ptr;
                if (addr != 0) {
                    const slot: *const DescriptorSlot = @ptrFromInt(addr);
                    self.cur_rtvs[i] = slot.resource;
                }
            }
        }
        self.cur_dsv = null;
        if (p_dsv) |dsv| {
            if (dsv.ptr != 0) {
                const slot: *const DescriptorSlot = @ptrFromInt(dsv.ptr);
                self.cur_dsv = slot.resource;
            }
        }
    }

    fn clearRenderTargetView(raw: *anyopaque, rtv: d3d.D3D12_CPU_DESCRIPTOR_HANDLE, color: *const [4]f32, _: u32, _: ?[*]const d3d.D3D12_RECT) callconv(win_cc) void {
        const self: *GraphicsCommandList12 = @ptrCast(@alignCast(raw));
        self.clear_count += 1;
        if (rtv.ptr == 0) return;
        const slot: *const DescriptorSlot = @ptrFromInt(rtv.ptr);
        const res = slot.resource orelse return;
        // Fill CPU backing pixels if present for deterministic readback/testing
        if (res.cpu_data) |buf| {
            if (buf.len >= 4) {
                const r: u8 = @intFromFloat(@round(std.math.clamp(color[0], 0.0, 1.0) * 255.0));
                const g: u8 = @intFromFloat(@round(std.math.clamp(color[1], 0.0, 1.0) * 255.0));
                const b: u8 = @intFromFloat(@round(std.math.clamp(color[2], 0.0, 1.0) * 255.0));
                const a: u8 = @intFromFloat(@round(std.math.clamp(color[3], 0.0, 1.0) * 255.0));
                const is_bgra = (res.desc.Format == .B8G8R8A8_UNORM or res.desc.Format == .B8G8R8A8_UNORM_SRGB);
                var off: usize = 0;
                while (off + 4 <= buf.len) : (off += 4) {
                    buf[off + 0] = if (is_bgra) b else r;
                    buf[off + 1] = g;
                    buf[off + 2] = if (is_bgra) r else b;
                    buf[off + 3] = a;
                }
            }
        }
        if (self.device.vk_ctx.available and self.vk_cmd != null and res.vk_image != vk.NULL_HANDLE) {
            self.endRenderingIfActive();
            if (self.device.vk_ctx.extra.vkCmdClearColorImage) |f| {
                const range = vk.ImageSubresourceRange{ .aspectMask = vk.ImageAspectFlags.COLOR };
                f(self.vk_cmd, res.vk_image, res.vk_layout, color, 1, @ptrCast(&range));
            }
        }
    }

    fn clearDepthStencilView(raw: *anyopaque, dsv: d3d.D3D12_CPU_DESCRIPTOR_HANDLE, _: u32, depth: f32, stencil: u8, _: u32, _: ?[*]const d3d.D3D12_RECT) callconv(win_cc) void {
        const self: *GraphicsCommandList12 = @ptrCast(@alignCast(raw));
        self.clear_count += 1;
        if (dsv.ptr == 0) return;
        const slot: *const DescriptorSlot = @ptrFromInt(dsv.ptr);
        const res = slot.resource orelse return;
        if (self.device.vk_ctx.available and self.vk_cmd != null and res.vk_image != vk.NULL_HANDLE) {
            self.endRenderingIfActive();
            if (self.device.vk_ctx.extra.vkCmdClearDepthStencilImage) |f| {
                const cv = VkClearDepthStencilValue{ .depth = depth, .stencil = stencil };
                const range = vk.ImageSubresourceRange{ .aspectMask = vk.ImageAspectFlags.DEPTH };
                f(self.vk_cmd, res.vk_image, res.vk_layout, &cv, 1, @ptrCast(&range));
            }
        }
    }

    fn beginQuery(raw: *anyopaque, qh_raw: ?*anyopaque, _: u32, idx: u32) callconv(win_cc) void {
        const self: *GraphicsCommandList12 = @ptrCast(@alignCast(raw));
        const qh: *QueryHeap12 = @ptrCast(@alignCast(qh_raw orelse return));
        if (self.device.vk_ctx.available and self.vk_cmd != null and qh.vk_query_pool != vk.NULL_HANDLE) {
            if (self.device.vk_ctx.extra.vkCmdBeginQuery) |f| f(self.vk_cmd, qh.vk_query_pool, idx, 0);
        }
    }

    fn endQuery(raw: *anyopaque, qh_raw: ?*anyopaque, _: u32, idx: u32) callconv(win_cc) void {
        const self: *GraphicsCommandList12 = @ptrCast(@alignCast(raw));
        const qh: *QueryHeap12 = @ptrCast(@alignCast(qh_raw orelse return));
        if (self.device.vk_ctx.available and self.vk_cmd != null and qh.vk_query_pool != vk.NULL_HANDLE) {
            if (self.device.vk_ctx.extra.vkCmdEndQuery) |f| f(self.vk_cmd, qh.vk_query_pool, idx);
        }
    }

    fn resolveQueryData(raw: *anyopaque, qh_raw: ?*anyopaque, _: u32, start: u32, num: u32, dst_raw: ?*anyopaque, dst_off: u64) callconv(win_cc) void {
        const self: *GraphicsCommandList12 = @ptrCast(@alignCast(raw));
        const qh: *QueryHeap12 = @ptrCast(@alignCast(qh_raw orelse return));
        const dst: *Resource12 = @ptrCast(@alignCast(dst_raw orelse return));
        if (self.device.vk_ctx.available and self.vk_cmd != null and qh.vk_query_pool != vk.NULL_HANDLE and dst.vk_buffer != vk.NULL_HANDLE) {
            if (self.device.vk_ctx.extra.vkCmdCopyQueryPoolResults) |f| {
                f(self.vk_cmd, qh.vk_query_pool, start, num, dst.vk_buffer, dst_off, 8, 1);
            }
        }
    }

    fn noop1(_: *anyopaque) callconv(win_cc) void {}
    fn noop2(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) void {}
    fn noopConst2(_: *anyopaque, _: ?*const anyopaque) callconv(win_cc) void {}
    fn noop3(_: *anyopaque, _: u32, _: ?[*]const ?*anyopaque) callconv(win_cc) void {}
    fn noopTable(_: *anyopaque, _: u32, _: d3d.D3D12_GPU_DESCRIPTOR_HANDLE) callconv(win_cc) void {}
    fn noopVa(_: *anyopaque, _: u32, _: d3d.D3D12_GPU_VIRTUAL_ADDRESS) callconv(win_cc) void {}
    fn noopMarker(_: *anyopaque, _: u32, _: ?*const anyopaque, _: u32) callconv(win_cc) void {}
    fn noopClearUavU(_: *anyopaque, _: d3d.D3D12_GPU_DESCRIPTOR_HANDLE, _: d3d.D3D12_CPU_DESCRIPTOR_HANDLE, _: ?*anyopaque, _: *const [4]u32, _: u32, _: ?[*]const d3d.D3D12_RECT) callconv(win_cc) void {}
    fn noopClearUavF(_: *anyopaque, _: d3d.D3D12_GPU_DESCRIPTOR_HANDLE, _: d3d.D3D12_CPU_DESCRIPTOR_HANDLE, _: ?*anyopaque, _: *const [4]f32, _: u32, _: ?[*]const d3d.D3D12_RECT) callconv(win_cc) void {}
    fn noopCopyTiles(_: *anyopaque, _: ?*anyopaque, _: ?*const anyopaque, _: ?*const anyopaque, _: ?*anyopaque, _: u64, _: u32) callconv(win_cc) void {}
    fn noopResolve(_: *anyopaque, _: ?*anyopaque, _: u32, _: ?*anyopaque, _: u32, _: dxgi.DXGI_FORMAT) callconv(win_cc) void {}
    fn noopSo(_: *anyopaque, _: u32, _: u32, _: ?*const anyopaque) callconv(win_cc) void {}
    fn noopDiscard(_: *anyopaque, _: ?*anyopaque, _: ?*const anyopaque) callconv(win_cc) void {}
    fn noopPred(_: *anyopaque, _: ?*anyopaque, _: u64, _: u32) callconv(win_cc) void {}
    fn executeIndirect(
        raw: *anyopaque,
        cmd_sig_raw: ?*anyopaque,
        max_cmd_count: u32,
        arg_buf_raw: ?*anyopaque,
        arg_buf_offset: u64,
        _: ?*anyopaque,
        _: u64,
    ) callconv(win_cc) void {
        const self: *GraphicsCommandList12 = @ptrCast(@alignCast(raw));
        const sig: *CommandSignature12 = @ptrCast(@alignCast(cmd_sig_raw orelse return));
        const arg_res: *Resource12 = @ptrCast(@alignCast(arg_buf_raw orelse return));
        if (max_cmd_count == 0) return;
        const offset = arg_buf_offset + sig.exec_offset;
        switch (sig.exec_type) {
            .DRAW => {
                self.draw_count += 1;
                self.ensureRenderingActive();
                if (self.device.vk_ctx.available and self.vk_cmd != null and arg_res.vk_buffer != vk.NULL_HANDLE) {
                    if (self.device.vk_ctx.loader.vkCmdDrawIndirect) |f| {
                        f(self.vk_cmd, arg_res.vk_buffer, offset, max_cmd_count, sig.byte_stride);
                    }
                }
            },
            .DRAW_INDEXED => {
                self.draw_count += 1;
                self.ensureRenderingActive();
                if (self.device.vk_ctx.available and self.vk_cmd != null and arg_res.vk_buffer != vk.NULL_HANDLE) {
                    if (self.device.vk_ctx.loader.vkCmdDrawIndexedIndirect) |f| {
                        f(self.vk_cmd, arg_res.vk_buffer, offset, max_cmd_count, sig.byte_stride);
                    }
                }
            },
            .DISPATCH => {
                self.dispatch_count += 1;
                self.endRenderingIfActive();
                if (self.device.vk_ctx.available and self.vk_cmd != null and arg_res.vk_buffer != vk.NULL_HANDLE) {
                    if (self.device.vk_ctx.loader.vkCmdDispatchIndirect) |f| {
                        f(self.vk_cmd, arg_res.vk_buffer, offset);
                    }
                }
            },
            else => {},
        }
    }
    fn noopAtomic(_: *anyopaque, _: ?*anyopaque, _: u64, _: ?*anyopaque, _: u64, _: u32, _: ?*const anyopaque, _: ?*const anyopaque) callconv(win_cc) void {}
    fn noopDepthBounds(_: *anyopaque, _: f32, _: f32) callconv(win_cc) void {}
    fn noopResolveReg(_: *anyopaque, _: ?*anyopaque, _: u32, _: u32, _: u32, _: ?*anyopaque, _: u32, _: ?*const d3d.D3D12_RECT, _: dxgi.DXGI_FORMAT, _: u32) callconv(win_cc) void {}
    fn noopU32(_: *anyopaque, _: u32) callconv(win_cc) void {}
    fn noopWriteImm(_: *anyopaque, _: u32, _: ?*const anyopaque, _: ?*const anyopaque) callconv(win_cc) void {}
    fn noopRenderPass(_: *anyopaque, _: u32, _: ?*const anyopaque, _: ?*const anyopaque, _: u32) callconv(win_cc) void {}
    fn noopMeta(_: *anyopaque, _: ?*anyopaque, _: ?*const anyopaque, _: usize) callconv(win_cc) void {}
    fn noopRtBuild(_: *anyopaque, _: ?*const anyopaque, _: u32, _: ?*const anyopaque) callconv(win_cc) void {}
    fn noopRtCopy(_: *anyopaque, _: u64, _: u64, _: u32) callconv(win_cc) void {}
    fn noopShadingRate(_: *anyopaque, _: u32, _: ?*const anyopaque) callconv(win_cc) void {}
    fn noopDispatchMesh(_: *anyopaque, _: u32, _: u32, _: u32) callconv(win_cc) void {}
    fn noopBarrier(_: *anyopaque, _: u32, _: ?*const anyopaque) callconv(win_cc) void {}

    const vtbl = ID3D12GraphicsCommandList7Vtbl{
        .QueryInterface = qi,
        .AddRef = addRef,
        .Release = release,
        .GetPrivateData = stubGetPrivateData,
        .SetPrivateData = stubSetPrivateData,
        .SetPrivateDataInterface = stubSetPrivateDataInterface,
        .SetName = stubSetName,
        .GetDevice = getDevice,
        .GetType = getType,
        .Close = close,
        .Reset = reset,
        .ClearState = clearState,
        .DrawInstanced = drawInstanced,
        .DrawIndexedInstanced = drawIndexedInstanced,
        .Dispatch = dispatch,
        .CopyBufferRegion = copyBufferRegion,
        .CopyTextureRegion = copyTextureRegion,
        .CopyResource = copyResource,
        .CopyTiles = noopCopyTiles,
        .ResolveSubresource = noopResolve,
        .IASetPrimitiveTopology = iaSetPrimitiveTopology,
        .RSSetViewports = rsSetViewports,
        .RSSetScissorRects = rsSetScissorRects,
        .OMSetBlendFactor = omSetBlendFactor,
        .OMSetStencilRef = omSetStencilRef,
        .SetPipelineState = setPipelineState,
        .ResourceBarrier = resourceBarrier,
        .ExecuteBundle = noop2,
        .SetDescriptorHeaps = noop3,
        .SetComputeRootSignature = setComputeRootSignature,
        .SetGraphicsRootSignature = setGraphicsRootSignature,
        .SetComputeRootDescriptorTable = noopTable,
        .SetGraphicsRootDescriptorTable = noopTable,
        .SetComputeRoot32BitConstant = setComputeRoot32BitConstant,
        .SetGraphicsRoot32BitConstant = setGraphicsRoot32BitConstant,
        .SetComputeRoot32BitConstants = setComputeRoot32BitConstants,
        .SetGraphicsRoot32BitConstants = setGraphicsRoot32BitConstants,
        .SetComputeRootConstantBufferView = noopVa,
        .SetGraphicsRootConstantBufferView = noopVa,
        .SetComputeRootShaderResourceView = noopVa,
        .SetGraphicsRootShaderResourceView = noopVa,
        .SetComputeRootUnorderedAccessView = noopVa,
        .SetGraphicsRootUnorderedAccessView = noopVa,
        .IASetIndexBuffer = iaSetIndexBuffer,
        .IASetVertexBuffers = iaSetVertexBuffers,
        .SOSetTargets = noopSo,
        .OMSetRenderTargets = omSetRenderTargets,
        .ClearDepthStencilView = clearDepthStencilView,
        .ClearRenderTargetView = clearRenderTargetView,
        .ClearUnorderedAccessViewUint = noopClearUavU,
        .ClearUnorderedAccessViewFloat = noopClearUavF,
        .DiscardResource = noopDiscard,
        .BeginQuery = beginQuery,
        .EndQuery = endQuery,
        .ResolveQueryData = resolveQueryData,
        .SetPredication = noopPred,
        .SetMarker = noopMarker,
        .BeginEvent = noopMarker,
        .EndEvent = noop1,
        .ExecuteIndirect = executeIndirect,
        .AtomicCopyBufferUINT = noopAtomic,
        .AtomicCopyBufferUINT64 = noopAtomic,
        .OMSetDepthBounds = noopDepthBounds,
        .SetSamplePositions = noopSo,
        .ResolveSubresourceRegion = noopResolveReg,
        .SetViewInstanceMask = noopU32,
        .WriteBufferImmediate = noopWriteImm,
        .SetProtectedResourceSession = noop2,
        .BeginRenderPass = noopRenderPass,
        .EndRenderPass = noop1,
        .InitializeMetaCommand = noopMeta,
        .ExecuteMetaCommand = noopMeta,
        .BuildRaytracingAccelerationStructure = noopRtBuild,
        .EmitRaytracingAccelerationStructurePostbuildInfo = noopRtBuild,
        .CopyRaytracingAccelerationStructure = noopRtCopy,
        .SetPipelineState1 = noop2,
        .DispatchRays = noopConst2,
        .RSSetShadingRate = noopShadingRate,
        .RSSetShadingRateImage = noop2,
        .DispatchMesh = noopDispatchMesh,
        .Barrier = noopBarrier,
    };
};

// ============================================================================
// ID3D12CommandQueue (with IBittersVulkanBridge for DXGI SwapChain interop!)
// ============================================================================

pub const CommandQueue12 = struct {
    lpVtbl: *const ID3D12CommandQueueVtbl = &vtbl,
    bridge_iface: abi.IBittersVulkanBridge = .{ .lpVtbl = &bridge_vtbl },
    ref_count: abi.ComRefCount = .{},
    device: *Device12,
    desc: d3d.D3D12_COMMAND_QUEUE_DESC,
    submitted_lists: u64 = 0,

    fn create(device: *Device12, desc: *const d3d.D3D12_COMMAND_QUEUE_DESC) !*CommandQueue12 {
        const self = try std.heap.page_allocator.create(CommandQueue12);
        errdefer std.heap.page_allocator.destroy(self);
        self.* = .{ .device = device, .desc = desc.* };
        _ = device.ref_count.addRef();
        return self;
    }

    fn fromBridge(raw: *anyopaque) *CommandQueue12 {
        const ptr: *abi.IBittersVulkanBridge = @ptrCast(@alignCast(raw));
        return @alignCast(@fieldParentPtr("bridge_iface", ptr));
    }

    fn qi(raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self: *CommandQueue12 = @ptrCast(@alignCast(raw));
        if (riid.eql(abi.IID.IBittersVulkanBridge)) {
            _ = self.ref_count.addRef();
            ppv.* = @ptrCast(&self.bridge_iface);
            return HResult.S_OK;
        }
        if (riid.eql(abi.IID.IUnknown) or riid.eql(d3d.IID.ID3D12Object) or
            riid.eql(d3d.IID.ID3D12DeviceChild) or riid.eql(d3d.IID.ID3D12Pageable) or
            riid.eql(d3d.IID.ID3D12CommandQueue))
        {
            _ = self.ref_count.addRef();
            ppv.* = raw;
            return HResult.S_OK;
        }
        logNoInterface("CommandQueue12", riid);
        ppv.* = null;
        return HResult.E_NOINTERFACE;
    }

    fn addRef(raw: *anyopaque) callconv(win_cc) u32 {
        const self: *CommandQueue12 = @ptrCast(@alignCast(raw));
        return self.ref_count.addRef();
    }

    fn release(raw: *anyopaque) callconv(win_cc) u32 {
        const self: *CommandQueue12 = @ptrCast(@alignCast(raw));
        const rem = self.ref_count.release();
        if (rem == 0) {
            _ = Device12.release(@ptrCast(self.device));
            std.heap.page_allocator.destroy(self);
        }
        return rem;
    }

    fn getDevice(raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self: *CommandQueue12 = @ptrCast(@alignCast(raw));
        return Device12.qi(@ptrCast(self.device), riid, ppv);
    }

    fn executeCommandLists(raw: *anyopaque, num: u32, p_lists: ?[*]const ?*anyopaque) callconv(win_cc) void {
        const self: *CommandQueue12 = @ptrCast(@alignCast(raw));
        const lists = p_lists orelse return;
        self.submitted_lists += num;
        if (!self.device.vk_ctx.available or num == 0) return;
        const submit = self.device.vk_ctx.loader.vkQueueSubmit orelse return;

        var cbs: [64]vk.CommandBuffer = undefined;
        var count: u32 = 0;
        for (0..@min(num, 64)) |i| {
            const cl_raw = lists[i] orelse continue;
            const cl: *GraphicsCommandList12 = @ptrCast(@alignCast(@constCast(cl_raw)));
            if (cl.vk_cmd != null) {
                cbs[count] = cl.vk_cmd;
                count += 1;
            }
        }
        if (count > 0) {
            const si = vk.SubmitInfo{
                .commandBufferCount = count,
                .pCommandBuffers = &cbs,
            };
            _ = submit(self.device.vk_ctx.queue, 1, @ptrCast(&si), vk.NULL_HANDLE);
        }
    }

    fn signal(raw: *anyopaque, fence_raw: ?*anyopaque, value: u64) callconv(win_cc) i32 {
        const self: *CommandQueue12 = @ptrCast(@alignCast(raw));
        const fence: *Fence12 = @ptrCast(@alignCast(fence_raw orelse return HResult.E_INVALIDARG));
        if (self.device.vk_ctx.available and fence.vk_semaphore != vk.NULL_HANDLE) {
            if (self.device.vk_ctx.loader.vkQueueSubmit) |submit| {
                const sig_vals = [_]u64{value};
                const ts = VkTimelineSemaphoreSubmitInfo{
                    .signalSemaphoreValueCount = 1,
                    .pSignalSemaphoreValues = &sig_vals,
                };
                const sems = [_]vk.Semaphore{fence.vk_semaphore};
                const si = vk.SubmitInfo{
                    .pNext = &ts,
                    .commandBufferCount = 0,
                    .signalSemaphoreCount = 1,
                    .pSignalSemaphores = &sems,
                };
                if (submit(self.device.vk_ctx.queue, 1, @ptrCast(&si), vk.NULL_HANDLE) == .success) {
                    fence.completed.store(value);
                    return HResult.S_OK;
                }
            }
        }
        return Fence12.signal(@ptrCast(fence), value);
    }

    fn wait(raw: *anyopaque, fence_raw: ?*anyopaque, value: u64) callconv(win_cc) i32 {
        const self: *CommandQueue12 = @ptrCast(@alignCast(raw));
        const fence: *Fence12 = @ptrCast(@alignCast(fence_raw orelse return HResult.E_INVALIDARG));
        if (self.device.vk_ctx.available and fence.vk_semaphore != vk.NULL_HANDLE) {
            if (self.device.vk_ctx.loader.vkQueueSubmit) |submit| {
                const wait_vals = [_]u64{value};
                const wait_stages = [_]u32{0x0001_0000}; // ALL_COMMANDS
                const ts = VkTimelineSemaphoreSubmitInfo{
                    .waitSemaphoreValueCount = 1,
                    .pWaitSemaphoreValues = &wait_vals,
                };
                const sems = [_]vk.Semaphore{fence.vk_semaphore};
                const si = vk.SubmitInfo{
                    .pNext = &ts,
                    .waitSemaphoreCount = 1,
                    .pWaitSemaphores = &sems,
                    .pWaitDstStageMask = &wait_stages,
                    .commandBufferCount = 0,
                };
                _ = submit(self.device.vk_ctx.queue, 1, @ptrCast(&si), vk.NULL_HANDLE);
            }
        }
        return HResult.S_OK;
    }

    fn getTimestampFrequency(_: *anyopaque, p_freq: ?*u64) callconv(win_cc) i32 {
        if (p_freq) |p| p.* = 1_000_000_000;
        return HResult.S_OK;
    }

    fn getClockCalibration(_: *anyopaque, p_gpu: ?*u64, p_cpu: ?*u64) callconv(win_cc) i32 {
        if (p_gpu) |g| g.* = 0;
        if (p_cpu) |c| c.* = 0;
        return HResult.S_OK;
    }

    fn getDesc(raw: *anyopaque, out: *d3d.D3D12_COMMAND_QUEUE_DESC) callconv(win_cc) *d3d.D3D12_COMMAND_QUEUE_DESC {
        const self: *CommandQueue12 = @ptrCast(@alignCast(raw));
        out.* = self.desc;
        return out;
    }

    // IBittersVulkanBridge implementation for DXGI SwapChain integration
    fn bridgeQi(raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        return qi(@ptrCast(fromBridge(raw)), riid, ppv);
    }
    fn bridgeAddRef(raw: *anyopaque) callconv(win_cc) u32 {
        return addRef(@ptrCast(fromBridge(raw)));
    }
    fn bridgeRelease(raw: *anyopaque) callconv(win_cc) u32 {
        return release(@ptrCast(fromBridge(raw)));
    }
    fn bridgeCreateBackbuffer(
        raw: *anyopaque,
        width: u32,
        height: u32,
        dxgi_format: u32,
        sample_count: u32,
        sample_quality: u32,
        out_info: *abi.BittersBackbufferInfo,
    ) callconv(win_cc) i32 {
        const self = fromBridge(raw);
        return self.device.createBackbufferForBridge(width, height, dxgi_format, sample_count, sample_quality, out_info);
    }
    fn bridgeFlushForPresent(raw: *anyopaque, _: ?*anyopaque) callconv(win_cc) void {
        const self = fromBridge(raw);
        if (self.device.vk_ctx.available) {
            if (self.device.vk_ctx.loader.vkQueueWaitIdle) |f| _ = f(self.device.vk_ctx.queue);
        }
    }
    fn bridgeGetVulkanDevice(_: *anyopaque, out_info: *abi.BittersVulkanDeviceInfo) callconv(win_cc) i32 {
        out_info.* = .{};
        return HResult.E_NOTIMPL;
    }
    fn bridgePresentToSwapchainImage(_: *anyopaque, _: ?*anyopaque, _: u64, _: u32, _: u32, _: u64, _: u64) callconv(win_cc) i32 {
        return HResult.E_NOTIMPL;
    }

    fn noopUpdateTile(_: *anyopaque, _: ?*anyopaque, _: u32, _: ?*const anyopaque, _: ?*const anyopaque, _: ?*anyopaque, _: u32, _: ?*const anyopaque, _: ?*const anyopaque, _: ?*const anyopaque, _: u32) callconv(win_cc) void {}
    fn noopCopyTile(_: *anyopaque, _: ?*anyopaque, _: ?*const anyopaque, _: ?*anyopaque, _: ?*const anyopaque, _: ?*const anyopaque, _: u32) callconv(win_cc) void {}
    fn noopMarker(_: *anyopaque, _: u32, _: ?*const anyopaque, _: u32) callconv(win_cc) void {}
    fn noopEnd(_: *anyopaque) callconv(win_cc) void {}

    const vtbl = ID3D12CommandQueueVtbl{
        .QueryInterface = qi,
        .AddRef = addRef,
        .Release = release,
        .GetPrivateData = stubGetPrivateData,
        .SetPrivateData = stubSetPrivateData,
        .SetPrivateDataInterface = stubSetPrivateDataInterface,
        .SetName = stubSetName,
        .GetDevice = getDevice,
        .UpdateTileMappings = noopUpdateTile,
        .CopyTileMappings = noopCopyTile,
        .ExecuteCommandLists = executeCommandLists,
        .SetMarker = noopMarker,
        .BeginEvent = noopMarker,
        .EndEvent = noopEnd,
        .Signal = signal,
        .Wait = wait,
        .GetTimestampFrequency = getTimestampFrequency,
        .GetClockCalibration = getClockCalibration,
        .GetDesc = getDesc,
    };

    const bridge_vtbl = abi.IBittersVulkanBridgeVtbl{
        .QueryInterface = bridgeQi,
        .AddRef = bridgeAddRef,
        .Release = bridgeRelease,
        .CreateBackbufferTexture = bridgeCreateBackbuffer,
        .FlushForPresent = bridgeFlushForPresent,
        .GetVulkanDevice = bridgeGetVulkanDevice,
        .PresentToSwapchainImage = bridgePresentToSwapchainImage,
    };
};

// ============================================================================
// ID3D12Device..10 Object
// ============================================================================

pub const Device12 = struct {
    lpVtbl: *const ID3D12Device10Vtbl = &vtbl,
    bridge_iface: abi.IBittersVulkanBridge = .{ .lpVtbl = &bridge_vtbl },
    ref_count: abi.ComRefCount = .{},
    feature_level: d3d.D3D_FEATURE_LEVEL = .fl_12_1,
    vk_ctx: VulkanContext = .{},
    next_gpu_va: AtomicU64Compat = AtomicU64Compat.init(0x0000_0001_0000_0000),
    resources: std.ArrayList(*Resource12) = .empty,

    pub fn create(min_fl: d3d.D3D_FEATURE_LEVEL) !*Device12 {
        const self = try std.heap.page_allocator.create(Device12);
        errdefer std.heap.page_allocator.destroy(self);
        self.* = .{
            .feature_level = min_fl,
            .vk_ctx = VulkanContext.init(),
        };
        self.vk_ctx.initSubAllocatorInPlace();
        return self;
    }

    fn allocGpuVa(self: *Device12, size: usize) u64 {
        const aligned = std.mem.alignForward(u64, @max(@as(u64, size), 256), 65536);
        return self.next_gpu_va.fetchAdd(aligned);
    }

    fn registerResource(self: *Device12, res: *Resource12) void {
        self.resources.append(std.heap.page_allocator, res) catch {};
    }

    fn unregisterResource(self: *Device12, res: *Resource12) void {
        for (self.resources.items, 0..) |r, i| {
            if (r == res) {
                _ = self.resources.swapRemove(i);
                return;
            }
        }
    }

    fn resolveGpuVa(self: *const Device12, va: u64) ?struct { res: *Resource12, offset: u64 } {
        for (self.resources.items) |r| {
            if (va >= r.gpu_va and va < r.gpu_va + r.byte_size) {
                return .{ .res = r, .offset = va - r.gpu_va };
            }
        }
        return null;
    }

    fn createBackbufferForBridge(
        self: *Device12,
        width: u32,
        height: u32,
        dxgi_format: u32,
        sample_count: u32,
        sample_quality: u32,
        out_info: *abi.BittersBackbufferInfo,
    ) i32 {
        const fmt: dxgi.DXGI_FORMAT = @enumFromInt(dxgi_format);
        const desc = d3d.D3D12_RESOURCE_DESC{
            .Dimension = .TEXTURE2D,
            .Width = @max(width, 1),
            .Height = @max(height, 1),
            .DepthOrArraySize = 1,
            .MipLevels = 1,
            .Format = if (fmt == .UNKNOWN) .B8G8R8A8_UNORM else fmt,
            .SampleDesc = .{ .Count = @max(sample_count, 1), .Quality = sample_quality },
            .Flags = d3d.D3D12_RESOURCE_FLAGS.ALLOW_RENDER_TARGET,
        };
        const res = Resource12.create(self, .{ .Type = .DEFAULT }, 0, &desc, d3d.D3D12_RESOURCE_STATES.PRESENT, null) catch return HResult.E_OUTOFMEMORY;
        const is_rgba: u32 = if (desc.Format == .R8G8B8A8_UNORM or desc.Format == .R8G8B8A8_UNORM_SRGB) 1 else 0;
        out_info.* = .{
            .texture_unk = @ptrCast(res),
            .pixels_ptr = if (res.cpu_data) |b| b.ptr else null,
            .pixels_len = if (res.cpu_data) |b| b.len else 0,
            .row_pitch = @max(width, 1) * d3d.bytesPerPixel(desc.Format),
            .is_rgba = is_rgba,
        };
        return HResult.S_OK;
    }

    fn fromBridge(raw: *anyopaque) *Device12 {
        const ptr: *abi.IBittersVulkanBridge = @ptrCast(@alignCast(raw));
        return @alignCast(@fieldParentPtr("bridge_iface", ptr));
    }

    pub fn qi(raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self: *Device12 = @ptrCast(@alignCast(raw));
        if (riid.eql(abi.IID.IBittersVulkanBridge)) {
            _ = self.ref_count.addRef();
            ppv.* = @ptrCast(&self.bridge_iface);
            return HResult.S_OK;
        }
        if (riid.eql(abi.IID.IUnknown) or riid.eql(d3d.IID.ID3D12Object) or
            riid.eql(d3d.IID.ID3D12Device) or riid.eql(d3d.IID.ID3D12Device1) or
            riid.eql(d3d.IID.ID3D12Device2) or riid.eql(d3d.IID.ID3D12Device3) or
            riid.eql(d3d.IID.ID3D12Device4) or riid.eql(d3d.IID.ID3D12Device5) or
            riid.eql(d3d.IID.ID3D12Device6) or riid.eql(d3d.IID.ID3D12Device7) or
            riid.eql(d3d.IID.ID3D12Device8) or riid.eql(d3d.IID.ID3D12Device9) or
            riid.eql(d3d.IID.ID3D12Device10))
        {
            _ = self.ref_count.addRef();
            ppv.* = raw;
            return HResult.S_OK;
        }
        trace.log("bitters-d3d12: Device12.QI E_NOINTERFACE {{{x:0>8}-{x:0>4}-{x:0>4}-{x:0>2}{x:0>2}-{x:0>2}{x:0>2}{x:0>2}{x:0>2}{x:0>2}{x:0>2}}}\n", .{
            riid.data1, riid.data2, riid.data3,
            riid.data4[0], riid.data4[1], riid.data4[2], riid.data4[3],
            riid.data4[4], riid.data4[5], riid.data4[6], riid.data4[7],
        });
        ppv.* = null;
        return HResult.E_NOINTERFACE;
    }

    pub fn addRef(raw: *anyopaque) callconv(win_cc) u32 {
        const self: *Device12 = @ptrCast(@alignCast(raw));
        return self.ref_count.addRef();
    }

    pub fn release(raw: *anyopaque) callconv(win_cc) u32 {
        const self: *Device12 = @ptrCast(@alignCast(raw));
        const rem = self.ref_count.release();
        if (rem == 0) {
            self.resources.deinit(std.heap.page_allocator);
            self.vk_ctx.deinit();
            std.heap.page_allocator.destroy(self);
        }
        return rem;
    }

    fn getNodeCount(_: *anyopaque) callconv(win_cc) u32 {
        return 1;
    }

    fn createCommandQueue(raw: *anyopaque, desc: *const d3d.D3D12_COMMAND_QUEUE_DESC, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self: *Device12 = @ptrCast(@alignCast(raw));
        const q = CommandQueue12.create(self, desc) catch return HResult.E_OUTOFMEMORY;
        const hr = CommandQueue12.qi(@ptrCast(q), riid, ppv);
        _ = CommandQueue12.release(@ptrCast(q));
        trace.log("bitters-d3d12: CreateCommandQueue type={} -> hr=0x{x}\n", .{ @intFromEnum(desc.Type), @as(u32, @bitCast(hr)) });
        return hr;
    }

    fn createCommandAllocator(raw: *anyopaque, list_type: d3d.D3D12_COMMAND_LIST_TYPE, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self: *Device12 = @ptrCast(@alignCast(raw));
        const ca = CommandAllocator12.create(self, list_type) catch return HResult.E_OUTOFMEMORY;
        const hr = CommandAllocator12.qi(@ptrCast(ca), riid, ppv);
        _ = CommandAllocator12.release(@ptrCast(ca));
        trace.log("bitters-d3d12: CreateCommandAllocator type={} -> hr=0x{x}\n", .{ @intFromEnum(list_type), @as(u32, @bitCast(hr)) });
        return hr;
    }

    fn createGraphicsPipelineState(raw: *anyopaque, desc: *const d3d.D3D12_GRAPHICS_PIPELINE_STATE_DESC, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self: *Device12 = @ptrCast(@alignCast(raw));
        const pso = PipelineState12.createGraphics(self, desc) catch return HResult.E_OUTOFMEMORY;
        const hr = PipelineState12.qi(@ptrCast(pso), riid, ppv);
        _ = PipelineState12.release(@ptrCast(pso));
        trace.log("bitters-d3d12: CreateGraphicsPipelineState -> hr=0x{x}\n", .{@as(u32, @bitCast(hr))});
        return hr;
    }

    fn createComputePipelineState(raw: *anyopaque, desc: *const d3d.D3D12_COMPUTE_PIPELINE_STATE_DESC, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self: *Device12 = @ptrCast(@alignCast(raw));
        const pso = PipelineState12.createCompute(self, desc) catch return HResult.E_OUTOFMEMORY;
        const hr = PipelineState12.qi(@ptrCast(pso), riid, ppv);
        _ = PipelineState12.release(@ptrCast(pso));
        trace.log("bitters-d3d12: CreateComputePipelineState -> hr=0x{x}\n", .{@as(u32, @bitCast(hr))});
        return hr;
    }

    fn createCommandList(raw: *anyopaque, _: u32, list_type: d3d.D3D12_COMMAND_LIST_TYPE, alloc_raw: ?*anyopaque, pso_raw: ?*anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self: *Device12 = @ptrCast(@alignCast(raw));
        const ca: ?*CommandAllocator12 = if (alloc_raw) |a| @ptrCast(@alignCast(a)) else null;
        const pso: ?*PipelineState12 = if (pso_raw) |p| @ptrCast(@alignCast(p)) else null;
        const cl = GraphicsCommandList12.create(self, list_type, ca, pso) catch return HResult.E_OUTOFMEMORY;
        const hr = GraphicsCommandList12.qi(@ptrCast(cl), riid, ppv);
        _ = GraphicsCommandList12.release(@ptrCast(cl));
        trace.log("bitters-d3d12: CreateCommandList type={} -> hr=0x{x}\n", .{ @intFromEnum(list_type), @as(u32, @bitCast(hr)) });
        return hr;
    }

    fn createCommandList1(raw: *anyopaque, _: u32, list_type: d3d.D3D12_COMMAND_LIST_TYPE, _: u32, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        return createCommandList(raw, 0, list_type, null, null, riid, ppv);
    }

    fn checkFeatureSupport(_: *anyopaque, feature: d3d.D3D12_FEATURE, data: ?*anyopaque, data_size: u32) callconv(win_cc) i32 {
        const ptr = data orelse return HResult.E_INVALIDARG;
        switch (feature) {
            .D3D12_OPTIONS => {
                if (data_size < @sizeOf(d3d.D3D12_FEATURE_DATA_D3D12_OPTIONS)) return HResult.E_INVALIDARG;
                const p: *d3d.D3D12_FEATURE_DATA_D3D12_OPTIONS = @ptrCast(@alignCast(ptr));
                p.* = .{};
                return HResult.S_OK;
            },
            .FEATURE_LEVELS => {
                if (data_size < @sizeOf(d3d.D3D12_FEATURE_DATA_FEATURE_LEVELS)) return HResult.E_INVALIDARG;
                const p: *d3d.D3D12_FEATURE_DATA_FEATURE_LEVELS = @ptrCast(@alignCast(ptr));
                p.MaxSupportedFeatureLevel = .fl_12_1;
                return HResult.S_OK;
            },
            .SHADER_MODEL => {
                if (data_size < @sizeOf(d3d.D3D12_FEATURE_DATA_SHADER_MODEL)) return HResult.E_INVALIDARG;
                const p: *d3d.D3D12_FEATURE_DATA_SHADER_MODEL = @ptrCast(@alignCast(ptr));
                if (@intFromEnum(p.HighestShaderModel) > @intFromEnum(d3d.D3D_SHADER_MODEL.sm_6_6)) {
                    p.HighestShaderModel = .sm_6_6;
                }
                return HResult.S_OK;
            },
            .ROOT_SIGNATURE => {
                if (data_size < @sizeOf(d3d.D3D12_FEATURE_DATA_ROOT_SIGNATURE)) return HResult.E_INVALIDARG;
                const p: *d3d.D3D12_FEATURE_DATA_ROOT_SIGNATURE = @ptrCast(@alignCast(ptr));
                p.HighestVersion = .v1_1;
                return HResult.S_OK;
            },
            .ARCHITECTURE, .ARCHITECTURE1 => {
                if (data_size < 16) return HResult.E_INVALIDARG;
                const bytes: [*]u8 = @ptrCast(ptr);
                @memset(bytes[4..data_size], 0);
                return HResult.S_OK;
            },
            .FORMAT_SUPPORT => {
                if (data_size < @sizeOf(d3d.D3D12_FEATURE_DATA_FORMAT_SUPPORT)) return HResult.E_INVALIDARG;
                const p: *d3d.D3D12_FEATURE_DATA_FORMAT_SUPPORT = @ptrCast(@alignCast(ptr));
                p.Support1 = 0x0FFF_FFFF;
                p.Support2 = 0x0000_07FF;
                return HResult.S_OK;
            },
            .GPU_VIRTUAL_ADDRESS_SUPPORT => {
                if (data_size < @sizeOf(d3d.D3D12_FEATURE_DATA_GPU_VIRTUAL_ADDRESS_SUPPORT)) return HResult.E_INVALIDARG;
                const p: *d3d.D3D12_FEATURE_DATA_GPU_VIRTUAL_ADDRESS_SUPPORT = @ptrCast(@alignCast(ptr));
                p.* = .{};
                return HResult.S_OK;
            },
            .D3D12_OPTIONS1 => {
                if (data_size < @sizeOf(d3d.D3D12_FEATURE_DATA_D3D12_OPTIONS1)) return HResult.E_INVALIDARG;
                const p: *d3d.D3D12_FEATURE_DATA_D3D12_OPTIONS1 = @ptrCast(@alignCast(ptr));
                p.* = .{};
                return HResult.S_OK;
            },
            else => {
                const bytes: [*]u8 = @ptrCast(ptr);
                @memset(bytes[0..data_size], 0);
                return HResult.S_OK;
            },
        }
    }

    fn createDescriptorHeap(raw: *anyopaque, desc: *const d3d.D3D12_DESCRIPTOR_HEAP_DESC, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self: *Device12 = @ptrCast(@alignCast(raw));
        const heap = DescriptorHeap12.create(self, desc) catch return HResult.E_OUTOFMEMORY;
        const hr = DescriptorHeap12.qi(@ptrCast(heap), riid, ppv);
        _ = DescriptorHeap12.release(@ptrCast(heap));
        return hr;
    }

    fn getDescriptorHandleIncrementSize(_: *anyopaque, _: d3d.D3D12_DESCRIPTOR_HEAP_TYPE) callconv(win_cc) u32 {
        return @intCast(DESCRIPTOR_HANDLE_STRIDE);
    }

    fn createRootSignature(raw: *anyopaque, _: u32, blob_ptr: ?*const anyopaque, blob_len: usize, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self: *Device12 = @ptrCast(@alignCast(raw));
        const bp = blob_ptr orelse return HResult.E_INVALIDARG;
        const slice: [*]const u8 = @ptrCast(bp);
        const rs = RootSignature12.create(self, slice[0..blob_len]) catch return HResult.E_INVALIDARG;
        const hr = RootSignature12.qi(@ptrCast(rs), riid, ppv);
        _ = RootSignature12.release(@ptrCast(rs));
        return hr;
    }

    fn createCbv(_: *anyopaque, p_desc: ?*const d3d.D3D12_CONSTANT_BUFFER_VIEW_DESC, dst: d3d.D3D12_CPU_DESCRIPTOR_HANDLE) callconv(win_cc) void {
        if (dst.ptr == 0) return;
        const slot: *DescriptorSlot = @ptrFromInt(dst.ptr);
        slot.* = .{
            .kind = .cbv,
            .gpu_va = if (p_desc) |d| d.BufferLocation else 0,
            .size_bytes = if (p_desc) |d| d.SizeInBytes else 0,
        };
    }

    fn createSrv(_: *anyopaque, res_raw: ?*anyopaque, p_desc: ?*const d3d.D3D12_SHADER_RESOURCE_VIEW_DESC, dst: d3d.D3D12_CPU_DESCRIPTOR_HANDLE) callconv(win_cc) void {
        if (dst.ptr == 0) return;
        const slot: *DescriptorSlot = @ptrFromInt(dst.ptr);
        const res: ?*Resource12 = if (res_raw) |r| @ptrCast(@alignCast(r)) else null;
        slot.* = .{
            .kind = .srv,
            .resource = res,
            .format = if (p_desc) |d| d.Format else if (res) |r| r.desc.Format else .UNKNOWN,
        };
    }

    fn createUav(_: *anyopaque, res_raw: ?*anyopaque, _: ?*anyopaque, p_desc: ?*const d3d.D3D12_UNORDERED_ACCESS_VIEW_DESC, dst: d3d.D3D12_CPU_DESCRIPTOR_HANDLE) callconv(win_cc) void {
        if (dst.ptr == 0) return;
        const slot: *DescriptorSlot = @ptrFromInt(dst.ptr);
        const res: ?*Resource12 = if (res_raw) |r| @ptrCast(@alignCast(r)) else null;
        slot.* = .{
            .kind = .uav,
            .resource = res,
            .format = if (p_desc) |d| d.Format else if (res) |r| r.desc.Format else .UNKNOWN,
        };
    }

    fn createRtv(_: *anyopaque, res_raw: ?*anyopaque, p_desc: ?*const d3d.D3D12_RENDER_TARGET_VIEW_DESC, dst: d3d.D3D12_CPU_DESCRIPTOR_HANDLE) callconv(win_cc) void {
        if (dst.ptr == 0) return;
        const slot: *DescriptorSlot = @ptrFromInt(dst.ptr);
        const res: ?*Resource12 = if (res_raw) |r| @ptrCast(@alignCast(r)) else null;
        slot.* = .{
            .kind = .rtv,
            .resource = res,
            .format = if (p_desc) |d| d.Format else if (res) |r| r.desc.Format else .UNKNOWN,
        };
    }

    fn createDsv(_: *anyopaque, res_raw: ?*anyopaque, p_desc: ?*const d3d.D3D12_DEPTH_STENCIL_VIEW_DESC, dst: d3d.D3D12_CPU_DESCRIPTOR_HANDLE) callconv(win_cc) void {
        if (dst.ptr == 0) return;
        const slot: *DescriptorSlot = @ptrFromInt(dst.ptr);
        const res: ?*Resource12 = if (res_raw) |r| @ptrCast(@alignCast(r)) else null;
        slot.* = .{
            .kind = .dsv,
            .resource = res,
            .format = if (p_desc) |d| d.Format else if (res) |r| r.desc.Format else .UNKNOWN,
        };
    }

    fn createSampler(raw: *anyopaque, p_desc: *const d3d.D3D12_SAMPLER_DESC, dst: d3d.D3D12_CPU_DESCRIPTOR_HANDLE) callconv(win_cc) void {
        if (dst.ptr == 0) return;
        const self: *Device12 = @ptrCast(@alignCast(raw));
        var vk_samp: vk.Sampler = vk.NULL_HANDLE;
        if (self.vk_ctx.available) {
            if (self.vk_ctx.loader.vkCreateSampler) |cs| {
                const enable_aniso = self.vk_ctx.features.sampler_anisotropy and p_desc.MaxAnisotropy > 1;
                const max_aniso: f32 = if (enable_aniso)
                    std.math.clamp(@as(f32, @floatFromInt(@max(p_desc.MaxAnisotropy, 1))), 1.0, self.vk_ctx.features.max_sampler_anisotropy)
                else
                    1.0;
                const sci = vk.SamplerCreateInfo{
                    .mipLodBias = p_desc.MipLODBias,
                    .anisotropyEnable = if (enable_aniso) vk.TRUE else vk.FALSE,
                    .maxAnisotropy = max_aniso,
                    .minLod = p_desc.MinLOD,
                    .maxLod = p_desc.MaxLOD,
                };
                _ = cs(self.vk_ctx.device, &sci, null, &vk_samp);
            }
        }
        const slot: *DescriptorSlot = @ptrFromInt(dst.ptr);
        slot.* = .{ .kind = .sampler, .vk_sampler = vk_samp };
    }

    fn copyDescriptorsSimple(_: *anyopaque, num: u32, dst: d3d.D3D12_CPU_DESCRIPTOR_HANDLE, src: d3d.D3D12_CPU_DESCRIPTOR_HANDLE, _: d3d.D3D12_DESCRIPTOR_HEAP_TYPE) callconv(win_cc) void {
        if (num == 0 or dst.ptr == 0 or src.ptr == 0) return;
        const dst_slots: [*]DescriptorSlot = @ptrFromInt(dst.ptr);
        const src_slots: [*]const DescriptorSlot = @ptrFromInt(src.ptr);
        @memcpy(dst_slots[0..num], src_slots[0..num]);
    }

    fn copyDescriptors(
        _: *anyopaque,
        num_dst_ranges: u32,
        dst_starts: ?[*]const d3d.D3D12_CPU_DESCRIPTOR_HANDLE,
        dst_sizes: ?[*]const u32,
        num_src_ranges: u32,
        src_starts: ?[*]const d3d.D3D12_CPU_DESCRIPTOR_HANDLE,
        src_sizes: ?[*]const u32,
        _: d3d.D3D12_DESCRIPTOR_HEAP_TYPE,
    ) callconv(win_cc) void {
        const ds = dst_starts orelse return;
        const ss = src_starts orelse return;
        var di: u32 = 0;
        var doff: u32 = 0;
        var si: u32 = 0;
        var soff: u32 = 0;
        while (di < num_dst_ranges and si < num_src_ranges) {
            const dlen: u32 = if (dst_sizes) |sz| sz[di] else 1;
            const slen: u32 = if (src_sizes) |sz| sz[si] else 1;
            const drem = dlen - doff;
            const srem = slen - soff;
            const take = @min(drem, srem);
            if (take > 0 and ds[di].ptr != 0 and ss[si].ptr != 0) {
                const dptr: [*]DescriptorSlot = @ptrFromInt(ds[di].ptr);
                const sptr: [*]const DescriptorSlot = @ptrFromInt(ss[si].ptr);
                @memcpy(dptr[doff .. doff + take], sptr[soff .. soff + take]);
            }
            doff += take;
            soff += take;
            if (doff >= dlen) {
                di += 1;
                doff = 0;
            }
            if (soff >= slen) {
                si += 1;
                soff = 0;
            }
        }
    }

    fn getResourceAllocationInfo(_: *anyopaque, out: *d3d.D3D12_RESOURCE_ALLOCATION_INFO, _: u32, num: u32, descs: ?[*]const d3d.D3D12_RESOURCE_DESC) callconv(win_cc) *d3d.D3D12_RESOURCE_ALLOCATION_INFO {
        var total: u64 = 0;
        if (descs) |ds| {
            for (0..num) |i| {
                const sz: u64 = Resource12.computeByteSize(&ds[i]);
                total += d3d12_h.d3d12_core_h__d3d12_align_up_u64(sz, 65536);
            }
        }
        out.* = .{ .SizeInBytes = @max(total, 65536), .Alignment = 65536 };
        return out;
    }

    fn getResourceAllocationInfo1(raw: *anyopaque, out: *d3d.D3D12_RESOURCE_ALLOCATION_INFO, mask: u32, num: u32, descs: ?[*]const d3d.D3D12_RESOURCE_DESC, _: ?*anyopaque) callconv(win_cc) *d3d.D3D12_RESOURCE_ALLOCATION_INFO {
        return getResourceAllocationInfo(raw, out, mask, num, descs);
    }

    fn getCustomHeapProperties(_: *anyopaque, out: *d3d.D3D12_HEAP_PROPERTIES, _: u32, heap_type: d3d.D3D12_HEAP_TYPE) callconv(win_cc) *d3d.D3D12_HEAP_PROPERTIES {
        const p = d3d12_h.d3d12_core_h__d3d12_custom_heap_properties(@intFromEnum(heap_type));
        out.* = .{
            .Type = @enumFromInt(p.heap_type),
            .CPUPageProperty = @enumFromInt(p.cpu_page_property),
            .MemoryPoolPreference = @enumFromInt(p.memory_pool),
            .CreationNodeMask = p.creation_node_mask,
            .VisibleNodeMask = p.visible_node_mask,
        };
        return out;
    }

    fn createCommittedResource(
        raw: *anyopaque,
        heap_props: *const d3d.D3D12_HEAP_PROPERTIES,
        heap_flags: u32,
        desc: *const d3d.D3D12_RESOURCE_DESC,
        initial_state: u32,
        _: ?*const d3d.D3D12_CLEAR_VALUE,
        riid: *const abi.Guid,
        ppv: ?*?*anyopaque,
    ) callconv(win_cc) i32 {
        const self: *Device12 = @ptrCast(@alignCast(raw));
        const res = Resource12.create(self, heap_props.*, heap_flags, desc, initial_state, null) catch return HResult.E_OUTOFMEMORY;
        if (ppv) |out| {
            const hr = Resource12.qi(@ptrCast(res), riid, out);
            _ = Resource12.release(@ptrCast(res));
            return hr;
        }
        _ = Resource12.release(@ptrCast(res));
        return HResult.S_OK;
    }

    fn createCommittedResource1(
        raw: *anyopaque,
        heap_props: *const d3d.D3D12_HEAP_PROPERTIES,
        heap_flags: u32,
        desc: *const d3d.D3D12_RESOURCE_DESC,
        initial_state: u32,
        clear_val: ?*const d3d.D3D12_CLEAR_VALUE,
        _: ?*anyopaque,
        riid: *const abi.Guid,
        ppv: ?*?*anyopaque,
    ) callconv(win_cc) i32 {
        return createCommittedResource(raw, heap_props, heap_flags, desc, initial_state, clear_val, riid, ppv);
    }

    fn createHeap(raw: *anyopaque, desc: *const d3d.D3D12_HEAP_DESC, riid: *const abi.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
        const self: *Device12 = @ptrCast(@alignCast(raw));
        const h = Heap12.create(self, desc) catch return HResult.E_OUTOFMEMORY;
        if (ppv) |out| {
            const hr = Heap12.qi(@ptrCast(h), riid, out);
            _ = Heap12.release(@ptrCast(h));
            return hr;
        }
        _ = Heap12.release(@ptrCast(h));
        return HResult.S_OK;
    }

    fn createHeap1(raw: *anyopaque, desc: *const d3d.D3D12_HEAP_DESC, _: ?*anyopaque, riid: *const abi.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
        return createHeap(raw, desc, riid, ppv);
    }

    fn createPlacedResource(
        raw: *anyopaque,
        heap_raw: ?*anyopaque,
        heap_offset: u64,
        desc: *const d3d.D3D12_RESOURCE_DESC,
        initial_state: u32,
        _: ?*const d3d.D3D12_CLEAR_VALUE,
        riid: *const abi.Guid,
        ppv: ?*?*anyopaque,
    ) callconv(win_cc) i32 {
        const self: *Device12 = @ptrCast(@alignCast(raw));
        const heap: *Heap12 = @ptrCast(@alignCast(heap_raw orelse return HResult.E_INVALIDARG));
        var slice: ?[]u8 = null;
        if (heap.cpu_backing) |b| {
            const off: usize = @intCast(@min(heap_offset, b.len));
            const sz = @min(Resource12.computeByteSize(desc), b.len - off);
            if (sz > 0) slice = b[off .. off + sz];
        }
        const res = Resource12.create(self, heap.desc.Properties, heap.desc.Flags, desc, initial_state, slice) catch return HResult.E_OUTOFMEMORY;
        if (ppv) |out| {
            const hr = Resource12.qi(@ptrCast(res), riid, out);
            _ = Resource12.release(@ptrCast(res));
            return hr;
        }
        _ = Resource12.release(@ptrCast(res));
        return HResult.S_OK;
    }

    fn createReservedResource(raw: *anyopaque, desc: *const d3d.D3D12_RESOURCE_DESC, initial_state: u32, cv: ?*const d3d.D3D12_CLEAR_VALUE, riid: *const abi.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
        const hp = d3d.D3D12_HEAP_PROPERTIES{ .Type = .DEFAULT };
        return createCommittedResource(raw, &hp, 0, desc, initial_state, cv, riid, ppv);
    }

    fn createReservedResource1(raw: *anyopaque, desc: *const d3d.D3D12_RESOURCE_DESC, initial_state: u32, cv: ?*const d3d.D3D12_CLEAR_VALUE, _: ?*anyopaque, riid: *const abi.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
        return createReservedResource(raw, desc, initial_state, cv, riid, ppv);
    }

    fn createFence(raw: *anyopaque, init_val: u64, flags: u32, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self: *Device12 = @ptrCast(@alignCast(raw));
        const f = Fence12.create(self, init_val, flags) catch return HResult.E_OUTOFMEMORY;
        const hr = Fence12.qi(@ptrCast(f), riid, ppv);
        _ = Fence12.release(@ptrCast(f));
        return hr;
    }

    fn getDeviceRemovedReason(_: *anyopaque) callconv(win_cc) i32 {
        return HResult.S_OK;
    }

    fn getCopyableFootprints(
        _: *anyopaque,
        desc: *const d3d.D3D12_RESOURCE_DESC,
        first_sub: u32,
        num_subs: u32,
        base_offset: u64,
        p_layouts: ?[*]d3d.D3D12_PLACED_SUBRESOURCE_FOOTPRINT,
        p_num_rows: ?[*]u32,
        p_row_sizes: ?[*]u64,
        p_total_bytes: ?*u64,
    ) callconv(win_cc) void {
        var cur_off: u64 = base_offset;

        for (0..num_subs) |i| {
            const sub = first_sub + @as(u32, @intCast(i));
            const st = d3d12_h.d3d12_core_h__d3d12_copyable_footprint_step(
                @intFromEnum(desc.Dimension),
                desc.Width,
                desc.Height,
                desc.DepthOrArraySize,
                desc.MipLevels,
                @intFromEnum(desc.Format),
                sub,
                cur_off,
            );
            if (p_layouts) |ls| {
                ls[i] = .{
                    .Offset = st.offset,
                    .Footprint = .{
                        .Format = desc.Format,
                        .Width = st.width,
                        .Height = st.height,
                        .Depth = st.depth,
                        .RowPitch = st.row_pitch,
                    },
                };
            }
            if (p_num_rows) |nr| nr[i] = st.num_rows;
            if (p_row_sizes) |rs| rs[i] = st.row_size_bytes;
            cur_off = st.next_offset;
        }
        if (p_total_bytes) |tb| tb.* = cur_off - base_offset;
    }

    fn createQueryHeap(raw: *anyopaque, desc: *const d3d.D3D12_QUERY_HEAP_DESC, riid: *const abi.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
        const self: *Device12 = @ptrCast(@alignCast(raw));
        const qh = QueryHeap12.create(self, desc) catch return HResult.E_OUTOFMEMORY;
        if (ppv) |out| {
            const hr = QueryHeap12.qi(@ptrCast(qh), riid, out);
            _ = QueryHeap12.release(@ptrCast(qh));
            return hr;
        }
        _ = QueryHeap12.release(@ptrCast(qh));
        return HResult.S_OK;
    }

    fn getAdapterLuid(raw: *anyopaque, out: *dxgi.LUID) callconv(win_cc) *dxgi.LUID {
        const self: *Device12 = @ptrCast(@alignCast(raw));
        out.* = self.vk_ctx.adapter_luid;
        return out;
    }

    fn okResidency(_: *anyopaque, _: u32, _: ?[*]const ?*anyopaque) callconv(win_cc) i32 {
        return HResult.S_OK;
    }
    fn okStable(_: *anyopaque, _: i32) callconv(win_cc) i32 {
        return HResult.S_OK;
    }
    fn stubNotImplShared1(_: *anyopaque, _: ?*anyopaque, _: ?*const anyopaque, _: u32, _: ?[*:0]const u16, _: ?*?*anyopaque) callconv(win_cc) i32 {
        return HResult.E_NOTIMPL;
    }
    fn stubNotImplShared2(_: *anyopaque, _: ?*anyopaque, _: *const abi.Guid, _: ?*?*anyopaque) callconv(win_cc) i32 {
        return HResult.E_NOTIMPL;
    }
    fn stubNotImplShared3(_: *anyopaque, _: ?[*:0]const u16, _: u32, _: ?*?*anyopaque) callconv(win_cc) i32 {
        return HResult.E_NOTIMPL;
    }
    fn createCommandSignature(
        raw: *anyopaque,
        desc_raw: ?*const anyopaque,
        _: ?*anyopaque,
        riid: *const abi.Guid,
        ppv: ?*?*anyopaque,
    ) callconv(win_cc) i32 {
        const self: *Device12 = @ptrCast(@alignCast(raw));
        const desc: *const d3d.D3D12_COMMAND_SIGNATURE_DESC = @ptrCast(@alignCast(desc_raw orelse return HResult.E_INVALIDARG));
        const sig = CommandSignature12.create(self, desc) catch return HResult.E_OUTOFMEMORY;
        if (ppv) |out| {
            const hr = CommandSignature12.qi(@ptrCast(sig), riid, out);
            _ = CommandSignature12.release(@ptrCast(sig));
            trace.log("bitters-d3d12: CreateCommandSignature stride={} nargs={} -> hr=0x{x}\n", .{ desc.ByteStride, desc.NumArgumentDescs, @as(u32, @bitCast(hr)) });
            return hr;
        }
        _ = CommandSignature12.release(@ptrCast(sig));
        trace.log("bitters-d3d12: CreateCommandSignature (null ppv) -> S_OK\n", .{});
        return HResult.S_OK;
    }
    fn stubTiling(_: *anyopaque, _: ?*anyopaque, _: ?*u32, _: ?*anyopaque, _: ?*anyopaque, _: ?*u32, _: u32, _: ?*anyopaque) callconv(win_cc) void {}
    fn stubPipeLib(_: *anyopaque, _: ?*const anyopaque, _: usize, _: *const abi.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
        trace.log("bitters-d3d12: CreatePipelineLibrary -> DXGI_ERROR_UNSUPPORTED\n", .{});
        if (ppv) |p| p.* = null;
        return @bitCast(@as(u32, 0x887A0004)); // DXGI_ERROR_UNSUPPORTED
    }
    fn stubMultiFence(_: *anyopaque, _: ?[*]const ?*anyopaque, _: ?[*]const u64, _: u32, _: u32, h_ev: ?*anyopaque) callconv(win_cc) i32 {
        if (h_ev) |ev| _ = Win32Sync.SetEvent(ev);
        return HResult.S_OK;
    }
    fn stubResPrio(_: *anyopaque, _: u32, _: ?[*]const ?*anyopaque, _: ?[*]const u32) callconv(win_cc) i32 {
        return HResult.S_OK;
    }
    fn createPipelineStateStream(
        raw: *anyopaque,
        stream_desc_raw: ?*const anyopaque,
        riid: *const abi.Guid,
        ppv: ?*?*anyopaque,
    ) callconv(win_cc) i32 {
        const self: *Device12 = @ptrCast(@alignCast(raw));
        const out_ppv = ppv orelse return HResult.E_INVALIDARG;
        const sdesc: *const d3d.D3D12_PIPELINE_STATE_STREAM_DESC = @ptrCast(@alignCast(stream_desc_raw orelse {
            out_ppv.* = null;
            return HResult.E_INVALIDARG;
        }));
        const base_ptr = sdesc.pPipelineStateSubobjectStream orelse {
            out_ppv.* = null;
            return HResult.E_INVALIDARG;
        };
        const bytes: [*]const u8 = @ptrCast(base_ptr);
        const total = sdesc.SizeInBytes;

        var gdesc = d3d.D3D12_GRAPHICS_PIPELINE_STATE_DESC{};
        var cdesc = d3d.D3D12_COMPUTE_PIPELINE_STATE_DESC{};
        var has_cs = false;

        var off: usize = 0;
        while (off + 4 <= total) {
            const stype = std.mem.readInt(u32, bytes[off..][0..4], .little);
            off += 4;
            switch (stype) {
                0 => { // ROOT_SIGNATURE (*anyopaque)
                    off = std.mem.alignForward(usize, off, @alignOf(usize));
                    if (off + @sizeOf(?*anyopaque) > total) break;
                    const rs: ?*anyopaque = @ptrFromInt(std.mem.readInt(usize, bytes[off..][0..@sizeOf(usize)], .little));
                    gdesc.pRootSignature = rs;
                    cdesc.pRootSignature = rs;
                    off += @sizeOf(?*anyopaque);
                },
                1, 2, 3, 4, 5, 6, 24, 25 => { // VS, PS, DS, HS, GS, CS, AS, MS (D3D12_SHADER_BYTECODE)
                    off = std.mem.alignForward(usize, off, @alignOf(d3d.D3D12_SHADER_BYTECODE));
                    if (off + @sizeOf(d3d.D3D12_SHADER_BYTECODE) > total) break;
                    var bc = d3d.D3D12_SHADER_BYTECODE{};
                    @memcpy(std.mem.asBytes(&bc), bytes[off..][0..@sizeOf(d3d.D3D12_SHADER_BYTECODE)]);
                    switch (stype) {
                        1 => gdesc.VS = bc,
                        2 => gdesc.PS = bc,
                        3 => gdesc.DS = bc,
                        4 => gdesc.HS = bc,
                        5 => gdesc.GS = bc,
                        6 => {
                            cdesc.CS = bc;
                            has_cs = true;
                        },
                        else => {},
                    }
                    off += @sizeOf(d3d.D3D12_SHADER_BYTECODE);
                },
                7 => { // STREAM_OUTPUT
                    off = std.mem.alignForward(usize, off, @alignOf(d3d.D3D12_STREAM_OUTPUT_DESC));
                    if (off + @sizeOf(d3d.D3D12_STREAM_OUTPUT_DESC) > total) break;
                    @memcpy(std.mem.asBytes(&gdesc.StreamOutput), bytes[off..][0..@sizeOf(d3d.D3D12_STREAM_OUTPUT_DESC)]);
                    off += @sizeOf(d3d.D3D12_STREAM_OUTPUT_DESC);
                },
                8 => { // BLEND
                    off = std.mem.alignForward(usize, off, @alignOf(d3d.D3D12_BLEND_DESC));
                    if (off + @sizeOf(d3d.D3D12_BLEND_DESC) > total) break;
                    @memcpy(std.mem.asBytes(&gdesc.BlendState), bytes[off..][0..@sizeOf(d3d.D3D12_BLEND_DESC)]);
                    off += @sizeOf(d3d.D3D12_BLEND_DESC);
                },
                9 => { // SAMPLE_MASK
                    if (off + 4 > total) break;
                    gdesc.SampleMask = std.mem.readInt(u32, bytes[off..][0..4], .little);
                    off += 4;
                },
                10 => { // RASTERIZER
                    off = std.mem.alignForward(usize, off, @alignOf(d3d.D3D12_RASTERIZER_DESC));
                    if (off + @sizeOf(d3d.D3D12_RASTERIZER_DESC) > total) break;
                    @memcpy(std.mem.asBytes(&gdesc.RasterizerState), bytes[off..][0..@sizeOf(d3d.D3D12_RASTERIZER_DESC)]);
                    off += @sizeOf(d3d.D3D12_RASTERIZER_DESC);
                },
                11 => { // DEPTH_STENCIL
                    off = std.mem.alignForward(usize, off, @alignOf(d3d.D3D12_DEPTH_STENCIL_DESC));
                    if (off + @sizeOf(d3d.D3D12_DEPTH_STENCIL_DESC) > total) break;
                    @memcpy(std.mem.asBytes(&gdesc.DepthStencilState), bytes[off..][0..@sizeOf(d3d.D3D12_DEPTH_STENCIL_DESC)]);
                    off += @sizeOf(d3d.D3D12_DEPTH_STENCIL_DESC);
                },
                12 => { // INPUT_LAYOUT
                    off = std.mem.alignForward(usize, off, @alignOf(d3d.D3D12_INPUT_LAYOUT_DESC));
                    if (off + @sizeOf(d3d.D3D12_INPUT_LAYOUT_DESC) > total) break;
                    @memcpy(std.mem.asBytes(&gdesc.InputLayout), bytes[off..][0..@sizeOf(d3d.D3D12_INPUT_LAYOUT_DESC)]);
                    off += @sizeOf(d3d.D3D12_INPUT_LAYOUT_DESC);
                },
                13 => { // IB_STRIP_CUT_VALUE
                    if (off + 4 > total) break;
                    gdesc.IBStripCutValue = std.mem.readInt(u32, bytes[off..][0..4], .little);
                    off += 4;
                },
                14 => { // PRIMITIVE_TOPOLOGY
                    if (off + 4 > total) break;
                    gdesc.PrimitiveTopologyType = @enumFromInt(std.mem.readInt(u32, bytes[off..][0..4], .little));
                    off += 4;
                },
                15 => { // RENDER_TARGET_FORMATS
                    off = std.mem.alignForward(usize, off, @alignOf(d3d.D3D12_RT_FORMAT_ARRAY));
                    if (off + @sizeOf(d3d.D3D12_RT_FORMAT_ARRAY) > total) break;
                    var rt_arr = d3d.D3D12_RT_FORMAT_ARRAY{};
                    @memcpy(std.mem.asBytes(&rt_arr), bytes[off..][0..@sizeOf(d3d.D3D12_RT_FORMAT_ARRAY)]);
                    gdesc.RTVFormats = rt_arr.RTFormats;
                    gdesc.NumRenderTargets = @min(rt_arr.NumRenderTargets, 8);
                    off += @sizeOf(d3d.D3D12_RT_FORMAT_ARRAY);
                },
                16 => { // DEPTH_STENCIL_FORMAT
                    if (off + 4 > total) break;
                    gdesc.DSVFormat = @enumFromInt(std.mem.readInt(u32, bytes[off..][0..4], .little));
                    off += 4;
                },
                17 => { // SAMPLE_DESC
                    off = std.mem.alignForward(usize, off, @alignOf(dxgi.DXGI_SAMPLE_DESC));
                    if (off + @sizeOf(dxgi.DXGI_SAMPLE_DESC) > total) break;
                    @memcpy(std.mem.asBytes(&gdesc.SampleDesc), bytes[off..][0..@sizeOf(dxgi.DXGI_SAMPLE_DESC)]);
                    off += @sizeOf(dxgi.DXGI_SAMPLE_DESC);
                },
                18 => { // NODE_MASK
                    if (off + 4 > total) break;
                    const nm = std.mem.readInt(u32, bytes[off..][0..4], .little);
                    gdesc.NodeMask = nm;
                    cdesc.NodeMask = nm;
                    off += 4;
                },
                19 => { // CACHED_PSO
                    off = std.mem.alignForward(usize, off, @alignOf(d3d.D3D12_CACHED_PIPELINE_STATE));
                    if (off + @sizeOf(d3d.D3D12_CACHED_PIPELINE_STATE) > total) break;
                    off += @sizeOf(d3d.D3D12_CACHED_PIPELINE_STATE);
                },
                20 => { // FLAGS
                    if (off + 4 > total) break;
                    const fl = std.mem.readInt(u32, bytes[off..][0..4], .little);
                    gdesc.Flags = fl;
                    cdesc.Flags = fl;
                    off += 4;
                },
                21 => { // DEPTH_STENCIL1 (D3D12_DEPTH_STENCIL_DESC + i32 DepthBoundsTestEnable)
                    off = std.mem.alignForward(usize, off, @alignOf(d3d.D3D12_DEPTH_STENCIL_DESC));
                    const sz = @sizeOf(d3d.D3D12_DEPTH_STENCIL_DESC) + 4;
                    if (off + sz > total) break;
                    @memcpy(std.mem.asBytes(&gdesc.DepthStencilState), bytes[off..][0..@sizeOf(d3d.D3D12_DEPTH_STENCIL_DESC)]);
                    off += sz;
                },
                22 => { // VIEW_INSTANCING (u32 + ptr + u32 = 24 bytes on Win64)
                    off = std.mem.alignForward(usize, off, @alignOf(usize));
                    const sz: usize = @sizeOf(usize) * 3;
                    if (off + sz > total) break;
                    off += sz;
                },
                26 => { // DEPTH_STENCIL2 (60 bytes)
                    if (off + 60 > total) break;
                    off += 60;
                },
                27, 28 => { // RASTERIZER1 / RASTERIZER2 (40 bytes)
                    if (off + 40 > total) break;
                    off += 40;
                },
                else => break,
            }
            off = std.mem.alignForward(usize, off, @alignOf(usize));
        }

        const pso = if (has_cs)
            (PipelineState12.createCompute(self, &cdesc) catch return HResult.E_OUTOFMEMORY)
        else
            (PipelineState12.createGraphics(self, &gdesc) catch return HResult.E_OUTOFMEMORY);
        const hr = PipelineState12.qi(@ptrCast(pso), riid, out_ppv);
        _ = PipelineState12.release(@ptrCast(pso));
        return hr;
    }
    fn stubProtectedSession(_: *anyopaque, _: ?*const anyopaque, _: *const abi.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
        if (ppv) |p| p.* = null;
        return HResult.E_NOTIMPL;
    }

    // ID3D12Device5..10 implementations
    fn createLifetimeTracker(_: *anyopaque, _: ?*anyopaque, _: *const abi.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
        if (ppv) |p| p.* = null;
        return HResult.E_NOTIMPL;
    }
    fn removeDevice(_: *anyopaque) callconv(win_cc) void {}
    fn enumerateMetaCommands(_: *anyopaque, num: *u32, _: ?*anyopaque) callconv(win_cc) i32 {
        num.* = 0;
        return HResult.S_OK;
    }
    fn enumerateMetaCommandParams(_: *anyopaque, _: *const abi.Guid, _: u32, total: ?*usize, count: ?*u32, _: ?*anyopaque) callconv(win_cc) i32 {
        if (total) |t| t.* = 0;
        if (count) |c| c.* = 0;
        return HResult.E_NOTIMPL;
    }
    fn createMetaCommand(_: *anyopaque, _: *const abi.Guid, _: u32, _: ?*const anyopaque, _: usize, _: *const abi.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
        if (ppv) |p| p.* = null;
        return HResult.E_NOTIMPL;
    }
    fn createStateObject(_: *anyopaque, _: ?*const anyopaque, _: *const abi.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
        if (ppv) |p| p.* = null;
        return HResult.E_NOTIMPL;
    }
    fn getRtPrebuildInfo(_: *anyopaque, _: ?*const anyopaque, info_raw: ?*anyopaque) callconv(win_cc) void {
        if (info_raw) |p| {
            const out: *[3]u64 = @ptrCast(@alignCast(p));
            out.* = .{ 256, 256, 256 };
        }
    }
    fn checkDriverMatchingId(_: *anyopaque, _: u32, _: ?*const anyopaque) callconv(win_cc) u32 {
        return 0; // D3D12_DRIVER_MATCHING_IDENTIFIER_COMPATIBLE_WITH_DEVICE
    }
    fn setBackgroundProcMode(_: *anyopaque, _: u32, _: u32, _: ?*anyopaque, further: ?*i32) callconv(win_cc) i32 {
        if (further) |f| f.* = 0;
        return HResult.S_OK;
    }
    fn addToStateObject(_: *anyopaque, _: ?*const anyopaque, _: ?*anyopaque, _: *const abi.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
        if (ppv) |p| p.* = null;
        return HResult.E_NOTIMPL;
    }
    fn desc1ToDesc(d1: *const d3d.D3D12_RESOURCE_DESC1) d3d.D3D12_RESOURCE_DESC {
        return .{
            .Dimension = d1.Dimension,
            .Alignment = d1.Alignment,
            .Width = d1.Width,
            .Height = d1.Height,
            .DepthOrArraySize = d1.DepthOrArraySize,
            .MipLevels = d1.MipLevels,
            .Format = d1.Format,
            .SampleDesc = d1.SampleDesc,
            .Layout = d1.Layout,
            .Flags = d1.Flags,
        };
    }
    fn getResourceAllocationInfo2(
        raw: *anyopaque,
        out: *d3d.D3D12_RESOURCE_ALLOCATION_INFO,
        visible_mask: u32,
        num: u32,
        descs_opt: ?[*]const d3d.D3D12_RESOURCE_DESC1,
        info1_opt: ?*anyopaque,
    ) callconv(win_cc) *d3d.D3D12_RESOURCE_ALLOCATION_INFO {
        _ = raw;
        _ = visible_mask;
        var total: u64 = 0;
        if (descs_opt) |descs| {
            const info1_slice: ?[*]d3d.D3D12_RESOURCE_ALLOCATION_INFO = if (info1_opt) |p| @ptrCast(@alignCast(p)) else null;
            for (0..num) |i| {
                const d = desc1ToDesc(&descs[i]);
                const sz: u64 = @intCast(d3d12_h.d3d12_core_h__d3d12_resource_byte_size(
                    @intFromEnum(d.Dimension),
                    d.Width,
                    d.Height,
                    d.DepthOrArraySize,
                    @intFromEnum(d.Format),
                ));
                const aligned = d3d12_h.d3d12_core_h__d3d12_align_up_u64(@max(sz, 65536), 65536);
                if (info1_slice) |arr| {
                    // D3D12_RESOURCE_ALLOCATION_INFO1 is { Offset, Alignment, SizeInBytes } (24 bytes)
                    const p24: [*]u64 = @ptrCast(arr);
                    p24[i * 3 + 0] = total;
                    p24[i * 3 + 1] = 65536;
                    p24[i * 3 + 2] = aligned;
                }
                total += aligned;
            }
        }
        out.* = .{ .SizeInBytes = total, .Alignment = 65536 };
        return out;
    }
    fn createCommittedResource2(
        raw: *anyopaque,
        hp: *const d3d.D3D12_HEAP_PROPERTIES,
        flags: u32,
        d1: *const d3d.D3D12_RESOURCE_DESC1,
        state: u32,
        clear_val: ?*const d3d.D3D12_CLEAR_VALUE,
        _: ?*anyopaque,
        riid: *const abi.Guid,
        ppv: ?*?*anyopaque,
    ) callconv(win_cc) i32 {
        const d = desc1ToDesc(d1);
        return createCommittedResource(raw, hp, flags, &d, state, clear_val, riid, ppv);
    }
    fn createPlacedResource1(
        raw: *anyopaque,
        heap: ?*anyopaque,
        off: u64,
        d1: *const d3d.D3D12_RESOURCE_DESC1,
        state: u32,
        clear_val: ?*const d3d.D3D12_CLEAR_VALUE,
        riid: *const abi.Guid,
        ppv: ?*?*anyopaque,
    ) callconv(win_cc) i32 {
        const d = desc1ToDesc(d1);
        return createPlacedResource(raw, heap, off, &d, state, clear_val, riid, ppv);
    }
    fn createSamplerFeedbackUav(_: *anyopaque, _: ?*anyopaque, _: ?*anyopaque, _: d3d.D3D12_CPU_DESCRIPTOR_HANDLE) callconv(win_cc) void {}
    fn getCopyableFootprints1(
        raw: *anyopaque,
        d1: *const d3d.D3D12_RESOURCE_DESC1,
        first_sub: u32,
        num_subs: u32,
        base_off: u64,
        layouts: ?[*]d3d.D3D12_PLACED_SUBRESOURCE_FOOTPRINT,
        num_rows: ?[*]u32,
        row_sizes: ?[*]u64,
        total_bytes: ?*u64,
    ) callconv(win_cc) void {
        const d = desc1ToDesc(d1);
        getCopyableFootprints(raw, &d, first_sub, num_subs, base_off, layouts, num_rows, row_sizes, total_bytes);
    }
    fn createShaderCacheSession(_: *anyopaque, _: ?*const anyopaque, _: *const abi.Guid, ppv: ?*?*anyopaque) callconv(win_cc) i32 {
        if (ppv) |p| p.* = null;
        return @bitCast(@as(u32, 0x887A0004)); // DXGI_ERROR_UNSUPPORTED
    }
    fn shaderCacheControl(_: *anyopaque, _: u32, _: u32) callconv(win_cc) i32 {
        return HResult.S_OK;
    }
    fn createCommandQueue1(
        raw: *anyopaque,
        desc: *const d3d.D3D12_COMMAND_QUEUE_DESC,
        _: *const abi.Guid,
        riid: *const abi.Guid,
        ppv: *?*anyopaque,
    ) callconv(win_cc) i32 {
        return createCommandQueue(raw, desc, riid, ppv);
    }
    fn createCommittedResource3(
        raw: *anyopaque,
        hp: *const d3d.D3D12_HEAP_PROPERTIES,
        flags: u32,
        d1: *const d3d.D3D12_RESOURCE_DESC1,
        layout: u32,
        clear_val: ?*const d3d.D3D12_CLEAR_VALUE,
        _: ?*anyopaque,
        _: u32,
        _: ?[*]const dxgi.DXGI_FORMAT,
        riid: *const abi.Guid,
        ppv: ?*?*anyopaque,
    ) callconv(win_cc) i32 {
        const d = desc1ToDesc(d1);
        return createCommittedResource(raw, hp, flags, &d, layout, clear_val, riid, ppv);
    }
    fn createPlacedResource2(
        raw: *anyopaque,
        heap: ?*anyopaque,
        off: u64,
        d1: *const d3d.D3D12_RESOURCE_DESC1,
        layout: u32,
        clear_val: ?*const d3d.D3D12_CLEAR_VALUE,
        _: u32,
        _: ?[*]const dxgi.DXGI_FORMAT,
        riid: *const abi.Guid,
        ppv: ?*?*anyopaque,
    ) callconv(win_cc) i32 {
        const d = desc1ToDesc(d1);
        return createPlacedResource(raw, heap, off, &d, layout, clear_val, riid, ppv);
    }
    fn createReservedResource2(
        raw: *anyopaque,
        d: *const d3d.D3D12_RESOURCE_DESC,
        layout: u32,
        clear_val: ?*const d3d.D3D12_CLEAR_VALUE,
        _: ?*anyopaque,
        _: u32,
        _: ?[*]const dxgi.DXGI_FORMAT,
        riid: *const abi.Guid,
        ppv: ?*?*anyopaque,
    ) callconv(win_cc) i32 {
        return createReservedResource(raw, d, layout, clear_val, riid, ppv);
    }
    fn stubOpenHeapAddr(_: *anyopaque, _: ?*const anyopaque, _: *const abi.Guid, _: ?*?*anyopaque) callconv(win_cc) i32 {
        return HResult.E_NOTIMPL;
    }
    fn stubEnqueueRes(_: *anyopaque, _: u32, _: u32, _: ?[*]const ?*anyopaque, f_raw: ?*anyopaque, val: u64) callconv(win_cc) i32 {
        if (f_raw) |f| _ = Fence12.signal(f, val);
        return HResult.S_OK;
    }

    // Bridge thunks
    fn bridgeQi(raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        return qi(@ptrCast(fromBridge(raw)), riid, ppv);
    }
    fn bridgeAddRef(raw: *anyopaque) callconv(win_cc) u32 {
        return addRef(@ptrCast(fromBridge(raw)));
    }
    fn bridgeRelease(raw: *anyopaque) callconv(win_cc) u32 {
        return release(@ptrCast(fromBridge(raw)));
    }
    fn bridgeCreateBackbuffer(raw: *anyopaque, w: u32, h: u32, fmt: u32, sc: u32, sq: u32, out: *abi.BittersBackbufferInfo) callconv(win_cc) i32 {
        return fromBridge(raw).createBackbufferForBridge(w, h, fmt, sc, sq, out);
    }
    fn bridgeFlushForPresent(raw: *anyopaque, _: ?*anyopaque) callconv(win_cc) void {
        const self = fromBridge(raw);
        if (self.vk_ctx.available) {
            if (self.vk_ctx.loader.vkDeviceWaitIdle) |f| _ = f(self.vk_ctx.device);
        }
    }
    fn bridgeGetVulkanDevice(_: *anyopaque, out_info: *abi.BittersVulkanDeviceInfo) callconv(win_cc) i32 {
        out_info.* = .{};
        return HResult.E_NOTIMPL;
    }
    fn bridgePresentToSwapchainImage(_: *anyopaque, _: ?*anyopaque, _: u64, _: u32, _: u32, _: u64, _: u64) callconv(win_cc) i32 {
        return HResult.E_NOTIMPL;
    }

    const vtbl = ID3D12Device10Vtbl{
        .QueryInterface = qi,
        .AddRef = addRef,
        .Release = release,
        .GetPrivateData = stubGetPrivateData,
        .SetPrivateData = stubSetPrivateData,
        .SetPrivateDataInterface = stubSetPrivateDataInterface,
        .SetName = stubSetName,
        .GetNodeCount = getNodeCount,
        .CreateCommandQueue = createCommandQueue,
        .CreateCommandAllocator = createCommandAllocator,
        .CreateGraphicsPipelineState = createGraphicsPipelineState,
        .CreateComputePipelineState = createComputePipelineState,
        .CreateCommandList = createCommandList,
        .CheckFeatureSupport = checkFeatureSupport,
        .CreateDescriptorHeap = createDescriptorHeap,
        .GetDescriptorHandleIncrementSize = getDescriptorHandleIncrementSize,
        .CreateRootSignature = createRootSignature,
        .CreateConstantBufferView = createCbv,
        .CreateShaderResourceView = createSrv,
        .CreateUnorderedAccessView = createUav,
        .CreateRenderTargetView = createRtv,
        .CreateDepthStencilView = createDsv,
        .CreateSampler = createSampler,
        .CopyDescriptors = copyDescriptors,
        .CopyDescriptorsSimple = copyDescriptorsSimple,
        .GetResourceAllocationInfo = getResourceAllocationInfo,
        .GetCustomHeapProperties = getCustomHeapProperties,
        .CreateCommittedResource = createCommittedResource,
        .CreateHeap = createHeap,
        .CreatePlacedResource = createPlacedResource,
        .CreateReservedResource = createReservedResource,
        .CreateSharedHandle = stubNotImplShared1,
        .OpenSharedHandle = stubNotImplShared2,
        .OpenSharedHandleByName = stubNotImplShared3,
        .MakeResident = okResidency,
        .Evict = okResidency,
        .CreateFence = createFence,
        .GetDeviceRemovedReason = getDeviceRemovedReason,
        .GetCopyableFootprints = getCopyableFootprints,
        .CreateQueryHeap = createQueryHeap,
        .SetStablePowerState = okStable,
        .CreateCommandSignature = createCommandSignature,
        .GetResourceTiling = stubTiling,
        .GetAdapterLuid = getAdapterLuid,
        .CreatePipelineLibrary = stubPipeLib,
        .SetEventOnMultipleFenceCompletion = stubMultiFence,
        .SetResidencyPriority = stubResPrio,
        .CreatePipelineState = createPipelineStateStream,
        .OpenExistingHeapFromAddress = stubOpenHeapAddr,
        .OpenExistingHeapFromFileMapping = stubNotImplShared2,
        .EnqueueMakeResident = stubEnqueueRes,
        .CreateCommandList1 = createCommandList1,
        .CreateProtectedResourceSession = stubProtectedSession,
        .CreateCommittedResource1 = createCommittedResource1,
        .CreateHeap1 = createHeap1,
        .CreateReservedResource1 = createReservedResource1,
        .GetResourceAllocationInfo1 = getResourceAllocationInfo1,
        .CreateLifetimeTracker = createLifetimeTracker,
        .RemoveDevice = removeDevice,
        .EnumerateMetaCommands = enumerateMetaCommands,
        .EnumerateMetaCommandParameters = enumerateMetaCommandParams,
        .CreateMetaCommand = createMetaCommand,
        .CreateStateObject = createStateObject,
        .GetRaytracingAccelerationStructurePrebuildInfo = getRtPrebuildInfo,
        .CheckDriverMatchingIdentifier = checkDriverMatchingId,
        .SetBackgroundProcessingMode = setBackgroundProcMode,
        .AddToStateObject = addToStateObject,
        .CreateProtectedResourceSession1 = stubProtectedSession,
        .GetResourceAllocationInfo2 = getResourceAllocationInfo2,
        .CreateCommittedResource2 = createCommittedResource2,
        .CreatePlacedResource1 = createPlacedResource1,
        .CreateSamplerFeedbackUnorderedAccessView = createSamplerFeedbackUav,
        .GetCopyableFootprints1 = getCopyableFootprints1,
        .CreateShaderCacheSession = createShaderCacheSession,
        .ShaderCacheControl = shaderCacheControl,
        .CreateCommandQueue1 = createCommandQueue1,
        .CreateCommittedResource3 = createCommittedResource3,
        .CreatePlacedResource2 = createPlacedResource2,
        .CreateReservedResource2 = createReservedResource2,
    };

    const bridge_vtbl = abi.IBittersVulkanBridgeVtbl{
        .QueryInterface = bridgeQi,
        .AddRef = bridgeAddRef,
        .Release = bridgeRelease,
        .CreateBackbufferTexture = bridgeCreateBackbuffer,
        .FlushForPresent = bridgeFlushForPresent,
        .GetVulkanDevice = bridgeGetVulkanDevice,
        .PresentToSwapchainImage = bridgePresentToSwapchainImage,
    };
};

// ============================================================================
// ID3D12Debug & ID3D12SDKConfiguration Singletons
// ============================================================================

pub const Debug12 = struct {
    lpVtbl: *const ID3D12Debug1Vtbl = &vtbl,
    ref_count: abi.ComRefCount = .{},
    enabled: bool = false,

    fn create() !*Debug12 {
        const self = try std.heap.page_allocator.create(Debug12);
        self.* = .{};
        return self;
    }

    fn qi(raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        if (riid.eql(abi.IID.IUnknown) or riid.eql(d3d.IID.ID3D12Debug) or
            riid.eql(d3d.IID.ID3D12Debug1) or riid.eql(d3d.IID.ID3D12Debug3))
        {
            const self: *Debug12 = @ptrCast(@alignCast(raw));
            _ = self.ref_count.addRef();
            ppv.* = raw;
            return HResult.S_OK;
        }
        ppv.* = null;
        return HResult.E_NOINTERFACE;
    }

    fn addRef(raw: *anyopaque) callconv(win_cc) u32 {
        const self: *Debug12 = @ptrCast(@alignCast(raw));
        return self.ref_count.addRef();
    }

    fn release(raw: *anyopaque) callconv(win_cc) u32 {
        const self: *Debug12 = @ptrCast(@alignCast(raw));
        const rem = self.ref_count.release();
        if (rem == 0) std.heap.page_allocator.destroy(self);
        return rem;
    }

    fn enableDebugLayer(raw: *anyopaque) callconv(win_cc) void {
        const self: *Debug12 = @ptrCast(@alignCast(raw));
        self.enabled = true;
    }

    fn noopBool(_: *anyopaque, _: i32) callconv(win_cc) void {}

    const vtbl = ID3D12Debug1Vtbl{
        .QueryInterface = qi,
        .AddRef = addRef,
        .Release = release,
        .EnableDebugLayer = enableDebugLayer,
        .SetEnableGPUBasedValidation = noopBool,
        .SetEnableSynchronizedCommandQueueValidation = noopBool,
    };
};

pub const SdkConfiguration12 = struct {
    lpVtbl: *const ID3D12SDKConfigurationVtbl = &vtbl,
    ref_count: abi.ComRefCount = .{},
    sdk_version: u32 = d3d.D3D12_SDK_VERSION,

    fn create() !*SdkConfiguration12 {
        const self = try std.heap.page_allocator.create(SdkConfiguration12);
        self.* = .{};
        return self;
    }

    fn qi(raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        if (riid.eql(abi.IID.IUnknown) or riid.eql(d3d.IID.ID3D12SDKConfiguration)) {
            const self: *SdkConfiguration12 = @ptrCast(@alignCast(raw));
            _ = self.ref_count.addRef();
            ppv.* = raw;
            return HResult.S_OK;
        }
        ppv.* = null;
        return HResult.E_NOINTERFACE;
    }

    fn addRef(raw: *anyopaque) callconv(win_cc) u32 {
        const self: *SdkConfiguration12 = @ptrCast(@alignCast(raw));
        return self.ref_count.addRef();
    }

    fn release(raw: *anyopaque) callconv(win_cc) u32 {
        const self: *SdkConfiguration12 = @ptrCast(@alignCast(raw));
        const rem = self.ref_count.release();
        if (rem == 0) std.heap.page_allocator.destroy(self);
        return rem;
    }

    fn setSdkVersion(raw: *anyopaque, ver: u32, _: ?[*:0]const u8) callconv(win_cc) i32 {
        const self: *SdkConfiguration12 = @ptrCast(@alignCast(raw));
        self.sdk_version = ver;
        return HResult.S_OK;
    }

    const vtbl = ID3D12SDKConfigurationVtbl{
        .QueryInterface = qi,
        .AddRef = addRef,
        .Release = release,
        .SetSDKVersion = setSdkVersion,
    };
};

// ============================================================================
// Public D3D12 DLL Entry Functions
// ============================================================================

pub fn d3d12CreateDevice(
    _: ?*anyopaque,
    minimum_feature_level: d3d.D3D_FEATURE_LEVEL,
    riid: ?*const abi.Guid,
    pp_device: ?*?*anyopaque,
) i32 {
    const id = riid orelse return HResult.E_INVALIDARG;
    const fl_u = @intFromEnum(minimum_feature_level);
    if (fl_u != 0 and fl_u > @intFromEnum(d3d.D3D_FEATURE_LEVEL.fl_12_2)) {
        return HResult.E_INVALIDARG;
    }
    // Per D3D12 spec, pp_device == null probes capability and returns S_FALSE if supported.
    if (pp_device == null) return HResult.S_FALSE;

    const dev = Device12.create(minimum_feature_level) catch return HResult.E_OUTOFMEMORY;
    const hr = Device12.qi(@ptrCast(dev), id, pp_device.?);
    _ = Device12.release(@ptrCast(dev));
    trace.log("bitters-d3d12: D3D12CreateDevice fl=0x{x} -> hr=0x{x}\n", .{ @intFromEnum(minimum_feature_level), @as(u32, @bitCast(hr)) });
    return hr;
}

pub fn d3d12GetDebugInterface(riid: ?*const abi.Guid, ppv: ?*?*anyopaque) i32 {
    const id = riid orelse return HResult.E_INVALIDARG;
    if (ppv == null) return HResult.S_FALSE;
    const dbg = Debug12.create() catch return HResult.E_OUTOFMEMORY;
    const hr = Debug12.qi(@ptrCast(dbg), id, ppv.?);
    _ = Debug12.release(@ptrCast(dbg));
    return hr;
}

pub fn d3d12GetInterface(rclsid: ?*const abi.Guid, riid: ?*const abi.Guid, ppv: ?*?*anyopaque) i32 {
    const clsid = rclsid orelse return HResult.E_INVALIDARG;
    const id = riid orelse return HResult.E_INVALIDARG;
    if (ppv == null) return HResult.S_FALSE;
    if (clsid.eql(d3d.IID.CLSID_D3D12Debug)) {
        return d3d12GetDebugInterface(id, ppv);
    }
    if (clsid.eql(d3d.IID.CLSID_D3D12SDKConfiguration)) {
        const cfg = SdkConfiguration12.create() catch return HResult.E_OUTOFMEMORY;
        const hr = SdkConfiguration12.qi(@ptrCast(cfg), id, ppv.?);
        _ = SdkConfiguration12.release(@ptrCast(cfg));
        return hr;
    }
    trace.log("bitters-d3d12: d3d12GetInterface E_NOINTERFACE clsid={{{x:0>8}-{x:0>4}-{x:0>4}}} riid={{{x:0>8}-{x:0>4}-{x:0>4}}}\n", .{
        clsid.data1, clsid.data2, clsid.data3, id.data1, id.data2, id.data3,
    });
    ppv.?.* = null;
    return HResult.E_NOINTERFACE;
}

pub fn d3d12EnableExperimentalFeatures(_: u32, _: ?*const anyopaque, _: ?*anyopaque, _: ?*const u32) i32 {
    return HResult.S_OK;
}

// ============================================================================
// End-to-End D3D12 + DXIL Unit Tests
// ============================================================================

test "D3D12 full lifecycle: Device -> Queue -> RootSig -> DXIL PSO -> Resource -> CmdList -> Fence -> Bridge" {
    const allocator = std.testing.allocator;

    // 1. Probe + create ID3D12Device
    try std.testing.expectEqual(HResult.S_FALSE, d3d12CreateDevice(null, .fl_12_0, &d3d.IID.ID3D12Device, null));

    var dev_raw: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, d3d12CreateDevice(null, .fl_12_0, &d3d.IID.ID3D12Device, &dev_raw));
    const dev: *Device12 = @ptrCast(@alignCast(dev_raw.?));
    defer _ = dev.lpVtbl.Release(dev);

    // CheckFeatureSupport (Shader Model & Root Signature)
    var sm = d3d.D3D12_FEATURE_DATA_SHADER_MODEL{ .HighestShaderModel = .sm_6_7 };
    try std.testing.expectEqual(HResult.S_OK, dev.lpVtbl.CheckFeatureSupport(dev, .SHADER_MODEL, &sm, @sizeOf(@TypeOf(sm))));
    try std.testing.expectEqual(d3d.D3D_SHADER_MODEL.sm_6_6, sm.HighestShaderModel);

    var rs_feat = d3d.D3D12_FEATURE_DATA_ROOT_SIGNATURE{ .HighestVersion = .v1_1 };
    try std.testing.expectEqual(HResult.S_OK, dev.lpVtbl.CheckFeatureSupport(dev, .ROOT_SIGNATURE, &rs_feat, @sizeOf(@TypeOf(rs_feat))));
    try std.testing.expectEqual(d3d.D3D_ROOT_SIGNATURE_VERSION.v1_1, rs_feat.HighestVersion);

    // 2. CommandQueue + CommandAllocator
    const qdesc = d3d.D3D12_COMMAND_QUEUE_DESC{ .Type = .DIRECT };
    var queue_raw: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, dev.lpVtbl.CreateCommandQueue(dev, &qdesc, &d3d.IID.ID3D12CommandQueue, &queue_raw));
    const queue: *CommandQueue12 = @ptrCast(@alignCast(queue_raw.?));
    defer _ = queue.lpVtbl.Release(queue);

    var ca_raw: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, dev.lpVtbl.CreateCommandAllocator(dev, .DIRECT, &d3d.IID.ID3D12CommandAllocator, &ca_raw));
    const ca: *CommandAllocator12 = @ptrCast(@alignCast(ca_raw.?));
    defer _ = ca.lpVtbl.Release(ca);

    // 3. Serialize & Create RootSignature
    const rs_desc = d3d.D3D12_ROOT_SIGNATURE_DESC{ .NumParameters = 0, .Flags = 1 };
    var rs_blob_raw: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, root_sig.serializeRootSignature(&rs_desc, .v1_0, &rs_blob_raw, null));
    const rs_blob: *root_sig.D3DBlob = @ptrCast(@alignCast(rs_blob_raw.?));
    defer _ = rs_blob.lpVtbl.Release(rs_blob);

    var rs_raw: ?*anyopaque = null;
    try std.testing.expectEqual(
        HResult.S_OK,
        dev.lpVtbl.CreateRootSignature(dev, 0, rs_blob.lpVtbl.GetBufferPointer(rs_blob), rs_blob.lpVtbl.GetBufferSize(rs_blob), &d3d.IID.ID3D12RootSignature, &rs_raw),
    );
    const rs_obj: *RootSignature12 = @ptrCast(@alignCast(rs_raw.?));
    defer _ = rs_obj.lpVtbl.Release(rs_obj);

    // 4. Build minimal DXIL SM 6.0 VS & PS and create Graphics PSO
    var bw = dxil.BitWriter{};
    defer bw.deinit(allocator);
    try bw.bytes.appendSlice(allocator, &dxil.LLVM_IR_MAGIC);
    const mod_len = try bw.enterSubblock(allocator, 2, dxil.BlockId.MODULE, 3);
    const ty_len = try bw.enterSubblock(allocator, 3, dxil.BlockId.TYPE_NEW, 4);
    try bw.writeUnabbrevRecord(allocator, 4, dxil.TypeCode.VOID, &.{});
    try bw.writeUnabbrevRecord(allocator, 4, dxil.TypeCode.FUNCTION, &.{ 0, 0 });
    try bw.endSubblock(allocator, 4, ty_len);
    try bw.writeUnabbrevRecord(allocator, 3, dxil.ModuleCode.FUNCTION, &.{ 1, 0, 0, 0 });
    const fn_len = try bw.enterSubblock(allocator, 3, dxil.BlockId.FUNCTION, 4);
    try bw.writeUnabbrevRecord(allocator, 4, dxil.FuncCode.DECLAREBLOCKS, &.{1});
    try bw.writeUnabbrevRecord(allocator, 4, dxil.FuncCode.INST_RET, &.{});
    try bw.endSubblock(allocator, 4, fn_len);
    try bw.endSubblock(allocator, 3, mod_len);

    const vs_dxil = try dxil.buildTestDxilContainer(allocator, .vertex, 6, 0, &.{}, &.{}, bw.bytes.items);
    defer allocator.free(vs_dxil);
    const ps_dxil = try dxil.buildTestDxilContainer(allocator, .pixel, 6, 0, &.{}, &.{}, bw.bytes.items);
    defer allocator.free(ps_dxil);
    const cs_dxil = try dxil.buildTestDxilContainer(allocator, .compute, 6, 0, &.{}, &.{}, bw.bytes.items);
    defer allocator.free(cs_dxil);

    const pso_desc = d3d.D3D12_GRAPHICS_PIPELINE_STATE_DESC{
        .pRootSignature = rs_raw,
        .VS = .{ .pShaderBytecode = vs_dxil.ptr, .BytecodeLength = vs_dxil.len },
        .PS = .{ .pShaderBytecode = ps_dxil.ptr, .BytecodeLength = ps_dxil.len },
        .NumRenderTargets = 1,
        .RTVFormats = .{ .R8G8B8A8_UNORM, .UNKNOWN, .UNKNOWN, .UNKNOWN, .UNKNOWN, .UNKNOWN, .UNKNOWN, .UNKNOWN },
    };
    var pso_raw: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, dev.lpVtbl.CreateGraphicsPipelineState(dev, &pso_desc, &d3d.IID.ID3D12PipelineState, &pso_raw));
    const pso: *PipelineState12 = @ptrCast(@alignCast(pso_raw.?));
    defer _ = pso.lpVtbl.Release(pso);
    try std.testing.expect(pso.vs_spirv_words > 5);
    try std.testing.expect(pso.ps_spirv_words > 5);

    const cpso_desc = d3d.D3D12_COMPUTE_PIPELINE_STATE_DESC{
        .pRootSignature = rs_raw,
        .CS = .{ .pShaderBytecode = cs_dxil.ptr, .BytecodeLength = cs_dxil.len },
    };
    var cpso_raw: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, dev.lpVtbl.CreateComputePipelineState(dev, &cpso_desc, &d3d.IID.ID3D12PipelineState, &cpso_raw));
    const cpso: *PipelineState12 = @ptrCast(@alignCast(cpso_raw.?));
    defer _ = cpso.lpVtbl.Release(cpso);
    try std.testing.expect(cpso.cs_spirv_words > 5);

    // 5. Committed Buffer (Upload + Map/Unmap + GPU VA) & RenderTarget Texture + DescriptorHeap
    const hp_up = d3d.D3D12_HEAP_PROPERTIES{ .Type = .UPLOAD };
    const buf_desc = d3d.D3D12_RESOURCE_DESC{ .Dimension = .BUFFER, .Width = 256, .Height = 1, .Layout = .ROW_MAJOR };
    var vbuf_raw: ?*anyopaque = null;
    try std.testing.expectEqual(
        HResult.S_OK,
        dev.lpVtbl.CreateCommittedResource(dev, &hp_up, 0, &buf_desc, d3d.D3D12_RESOURCE_STATES.GENERIC_READ, null, &d3d.IID.ID3D12Resource, &vbuf_raw),
    );
    const vbuf: *Resource12 = @ptrCast(@alignCast(vbuf_raw.?));
    defer _ = vbuf.lpVtbl.Release(vbuf);
    try std.testing.expect(vbuf.lpVtbl.GetGPUVirtualAddress(vbuf) != 0);

    var mapped: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, vbuf.lpVtbl.Map(vbuf, 0, null, &mapped));
    try std.testing.expect(mapped != null);
    vbuf.lpVtbl.Unmap(vbuf, 0, null);

    const hp_def = d3d.D3D12_HEAP_PROPERTIES{ .Type = .DEFAULT };
    const rt_desc = d3d.D3D12_RESOURCE_DESC{
        .Dimension = .TEXTURE2D,
        .Width = 4,
        .Height = 4,
        .Format = .R8G8B8A8_UNORM,
        .Flags = d3d.D3D12_RESOURCE_FLAGS.ALLOW_RENDER_TARGET,
    };
    var rt_raw: ?*anyopaque = null;
    try std.testing.expectEqual(
        HResult.S_OK,
        dev.lpVtbl.CreateCommittedResource(dev, &hp_def, 0, &rt_desc, d3d.D3D12_RESOURCE_STATES.RENDER_TARGET, null, &d3d.IID.ID3D12Resource, &rt_raw),
    );
    const rt: *Resource12 = @ptrCast(@alignCast(rt_raw.?));
    defer _ = rt.lpVtbl.Release(rt);

    const rtv_heap_desc = d3d.D3D12_DESCRIPTOR_HEAP_DESC{ .Type = .RTV, .NumDescriptors = 4 };
    var rtv_heap_raw: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, dev.lpVtbl.CreateDescriptorHeap(dev, &rtv_heap_desc, &d3d.IID.ID3D12DescriptorHeap, &rtv_heap_raw));
    const rtv_heap: *DescriptorHeap12 = @ptrCast(@alignCast(rtv_heap_raw.?));
    defer _ = rtv_heap.lpVtbl.Release(rtv_heap);

    var rtv_handle = d3d.D3D12_CPU_DESCRIPTOR_HANDLE{};
    _ = rtv_heap.lpVtbl.GetCPUDescriptorHandleForHeapStart(rtv_heap, &rtv_handle);
    dev.lpVtbl.CreateRenderTargetView(dev, rt, null, rtv_handle);

    // 6. CommandList recording: Barrier -> OMSetRenderTargets -> ClearRTV -> Draw -> Dispatch -> Close -> Execute
    var cl_raw: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, dev.lpVtbl.CreateCommandList(dev, 0, .DIRECT, ca, pso, &d3d.IID.ID3D12GraphicsCommandList, &cl_raw));
    const cl: *GraphicsCommandList12 = @ptrCast(@alignCast(cl_raw.?));
    defer _ = cl.lpVtbl.Release(cl);

    const bar = [_]d3d.D3D12_RESOURCE_BARRIER{.{
        .Type = .TRANSITION,
        .u = .{ .Transition = .{ .pResource = rt, .StateBefore = d3d.D3D12_RESOURCE_STATES.PRESENT, .StateAfter = d3d.D3D12_RESOURCE_STATES.RENDER_TARGET } },
    }};
    cl.lpVtbl.ResourceBarrier(cl, 1, &bar);
    const rtvs = [_]d3d.D3D12_CPU_DESCRIPTOR_HANDLE{rtv_handle};
    cl.lpVtbl.OMSetRenderTargets(cl, 1, &rtvs, 0, null);
    const clear_rgba = [4]f32{ 1.0, 0.5, 0.25, 1.0 };
    cl.lpVtbl.ClearRenderTargetView(cl, rtv_handle, &clear_rgba, 0, null);
    cl.lpVtbl.SetGraphicsRootSignature(cl, rs_obj);
    cl.lpVtbl.IASetPrimitiveTopology(cl, .TRIANGLELIST);
    cl.lpVtbl.DrawInstanced(cl, 3, 1, 0, 0);
    cl.lpVtbl.SetPipelineState(cl, cpso);
    cl.lpVtbl.Dispatch(cl, 1, 1, 1);
    try std.testing.expectEqual(HResult.S_OK, cl.lpVtbl.Close(cl));

    try std.testing.expectEqual(@as(u32, 1), cl.barrier_count);
    try std.testing.expectEqual(@as(u32, 1), cl.clear_count);
    try std.testing.expectEqual(@as(u32, 1), cl.draw_count);
    try std.testing.expectEqual(@as(u32, 1), cl.dispatch_count);
    // Verify ClearRenderTargetView wrote expected RGBA pixel values to backing buffer
    try std.testing.expectEqual(@as(u8, 255), rt.cpu_data.?[0]);
    try std.testing.expectEqual(@as(u8, 128), rt.cpu_data.?[1]);
    try std.testing.expectEqual(@as(u8, 64), rt.cpu_data.?[2]);
    try std.testing.expectEqual(@as(u8, 255), rt.cpu_data.?[3]);

    const lists = [_]?*anyopaque{cl};
    queue.lpVtbl.ExecuteCommandLists(queue, 1, &lists);
    try std.testing.expectEqual(@as(u64, 1), queue.submitted_lists);

    // 7. Fence creation, Queue Signal, and completion verification
    var fence_raw: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, dev.lpVtbl.CreateFence(dev, 0, 0, &d3d.IID.ID3D12Fence, &fence_raw));
    const fence: *Fence12 = @ptrCast(@alignCast(fence_raw.?));
    defer _ = fence.lpVtbl.Release(fence);

    try std.testing.expectEqual(@as(u64, 0), fence.lpVtbl.GetCompletedValue(fence));
    try std.testing.expectEqual(HResult.S_OK, queue.lpVtbl.Signal(queue, fence, 42));
    try std.testing.expectEqual(@as(u64, 42), fence.lpVtbl.GetCompletedValue(fence));
    try std.testing.expectEqual(HResult.S_OK, fence.lpVtbl.SetEventOnCompletion(fence, 42, null));

    // 8. IBittersVulkanBridge on CommandQueue for DXGI SwapChain backbuffer allocation
    var bridge_raw: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, queue.lpVtbl.QueryInterface(queue, &abi.IID.IBittersVulkanBridge, &bridge_raw));
    const br: *abi.IBittersVulkanBridge = @ptrCast(@alignCast(bridge_raw.?));
    defer _ = br.lpVtbl.Release(br);

    var bb_info = abi.BittersBackbufferInfo{};
    try std.testing.expectEqual(HResult.S_OK, br.lpVtbl.CreateBackbufferTexture(br, 64, 64, @intFromEnum(dxgi.DXGI_FORMAT.R8G8B8A8_UNORM), 1, 0, &bb_info));
    try std.testing.expect(bb_info.texture_unk != null);
    try std.testing.expectEqual(@as(u32, 256), bb_info.row_pitch);
    try std.testing.expectEqual(@as(u32, 1), bb_info.is_rgba);
    _ = bb_info.texture_unk.?.lpVtbl.Release(bb_info.texture_unk.?);

    // 9. GetInterface (ID3D12Debug + ID3D12SDKConfiguration)
    var dbg_raw: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, d3d12GetDebugInterface(&d3d.IID.ID3D12Debug, &dbg_raw));
    const dbg: *Debug12 = @ptrCast(@alignCast(dbg_raw.?));
    defer _ = dbg.lpVtbl.Release(dbg);
    dbg.lpVtbl.EnableDebugLayer(dbg);
    try std.testing.expect(dbg.enabled);

    var sdk_raw: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, d3d12GetInterface(&d3d.IID.CLSID_D3D12SDKConfiguration, &d3d.IID.ID3D12SDKConfiguration, &sdk_raw));
    const sdk: *SdkConfiguration12 = @ptrCast(@alignCast(sdk_raw.?));
    defer _ = sdk.lpVtbl.Release(sdk);
    try std.testing.expectEqual(HResult.S_OK, sdk.lpVtbl.SetSDKVersion(sdk, 614, ".\\D3D12\\"));
}
