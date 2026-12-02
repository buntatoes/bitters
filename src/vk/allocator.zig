// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Segregated GPU memory sub-allocator (64 MiB - 256 MiB pools across 3 domains)
// supporting both live Vulkan vkAllocateMemory / persistent vkMapMemory chunks and
// deterministic mock mode for unit tests, with ReBAR budget + spill routing,
// strict 256 MiB classic BAR protection, unified iGPU HOST_CACHED readbacks,
// bufferImageGranularity / nonCoherentAtomSize alignment, and timeline reclamation.

const std = @import("std");
const vk = @import("types.zig");
const vk_loader = @import("loader.zig");
const vk_vendor = @import("vendor.zig");

pub const Domain = enum(u8) {
    device_local = 0,
    host_visible_rebar = 1,
    host_cached_readback = 2,
};

pub const MemorySelection = struct {
    memory_type_index: u32,
    property_flags: u32,
    heap_index: u32,
    is_rebar_heap: bool,
    spilled_to_system_ram: bool,
};

pub const Allocation = struct {
    chunk_id: u32 = 0,
    memory: vk.DeviceMemory = vk.NULL_HANDLE,
    offset: u64 = 0,
    size: u64 = 0,
    domain: Domain = .device_local,
    memory_type_index: u32 = 0,
    mapped_ptr: ?[*]u8 = null,
    is_rebar: bool = false,
    spilled_to_system_ram: bool = false,
};

const FreeRange = struct {
    offset: u64,
    size: u64,
};

// Finding a Vulkan memory type that satisfies every bitmask without eating the 256 MiB BAR is like herding coked-up raccoons through a mail slot.
fn findMatchingType(
    mem_props: *const vk.PhysicalDeviceMemoryProperties,
    type_bits: u32,
    required: u32,
    forbidden: u32,
    min_heap_bytes: u64,
) ?MemorySelection {
    const count = @min(@as(usize, mem_props.memoryTypeCount), vk.MAX_MEMORY_TYPES);
    const heap_count = @min(@as(usize, mem_props.memoryHeapCount), vk.MAX_MEMORY_HEAPS);
    for (0..count) |i| {
        const bit = @as(u32, 1) << @intCast(i);
        if ((type_bits & bit) == 0) continue;
        const mt = mem_props.memoryTypes[i];
        if ((mt.propertyFlags & required) != required) continue;
        if ((mt.propertyFlags & forbidden) != 0) continue;
        const hidx: usize = @intCast(mt.heapIndex);
        if (hidx >= heap_count) continue;
        if (mem_props.memoryHeaps[hidx].size < min_heap_bytes) continue;
        return .{
            .memory_type_index = @intCast(i),
            .property_flags = mt.propertyFlags,
            .heap_index = mt.heapIndex,
            .is_rebar_heap = ((mt.propertyFlags & vk.MemoryPropertyFlags.DEVICE_LOCAL) != 0 and
                (mt.propertyFlags & vk.MemoryPropertyFlags.HOST_VISIBLE) != 0 and
                mem_props.memoryHeaps[hidx].size >= vk_vendor.REBAR_MIN_HEAP_BYTES),
            .spilled_to_system_ram = false,
        };
    }
    return null;
}

/// Selects the spec-compliant Vulkan memory type index for a resource domain given
/// physical device memory properties, VendorProfile ReBAR policy, and current ReBAR usage.
pub fn selectMemoryType(
    mem_props: *const vk.PhysicalDeviceMemoryProperties,
    profile: *const vk_vendor.VendorProfile,
    domain: Domain,
    memory_type_bits: u32,
    rebar_used_bytes: u64,
    vram_pressure: bool,
) ?MemorySelection {
    const DEV = vk.MemoryPropertyFlags.DEVICE_LOCAL;
    const HOST = vk.MemoryPropertyFlags.HOST_VISIBLE;
    const COH = vk.MemoryPropertyFlags.HOST_COHERENT;
    const CACHED = vk.MemoryPropertyFlags.HOST_CACHED;

    switch (domain) {
        .device_local => {
            if (!profile.unified_memory_igpu) {
                // Prefer pure DEVICE_LOCAL VRAM on discrete GPUs to preserve the host-visible BAR aperture.
                if (findMatchingType(mem_props, memory_type_bits, DEV, HOST, 0)) |sel| return sel;
            }
            if (findMatchingType(mem_props, memory_type_bits, DEV, 0, 0)) |sel| return sel;
            return findMatchingType(mem_props, memory_type_bits, 0, 0, 0);
        },
        .host_visible_rebar => {
            switch (profile.rebar_mode) {
                .full_rebar => {
                    const within_budget = !vram_pressure and
                        profile.rebar_budget_bytes > 0 and
                        rebar_used_bytes < profile.rebar_budget_bytes;
                    if (within_budget) {
                        if (findMatchingType(mem_props, memory_type_bits, DEV | HOST | COH, 0, vk_vendor.REBAR_MIN_HEAP_BYTES)) |sel| {
                            var out = sel;
                            out.is_rebar_heap = true;
                            out.spilled_to_system_ram = false;
                            return out;
                        }
                    }
                    // Budget reached or VRAM budget pressure active: spill cleanly to system RAM.
                    if (findMatchingType(mem_props, memory_type_bits, HOST | COH, DEV, 0)) |sel| {
                        var out = sel;
                        out.is_rebar_heap = false;
                        out.spilled_to_system_ram = true;
                        return out;
                    }
                    if (findMatchingType(mem_props, memory_type_bits, HOST | COH, 0, 0)) |sel| {
                        var out = sel;
                        out.spilled_to_system_ram = true;
                        return out;
                    }
                    return findMatchingType(mem_props, memory_type_bits, HOST, 0, 0);
                },
                .classic_256m_bar => {
                    // If ReBAR is off we only get a measly 256 MiB PCIe BAR peephole—shove dynamic staging in there and the GPU will shit the bed, file for divorce, and flee to Paraguay before the title screen finishes loading.
                    if (findMatchingType(mem_props, memory_type_bits, HOST | COH, DEV, 0)) |sel| {
                        var out = sel;
                        out.is_rebar_heap = false;
                        out.spilled_to_system_ram = false;
                        return out;
                    }
                    if (findMatchingType(mem_props, memory_type_bits, HOST, DEV, 0)) |sel| {
                        var out = sel;
                        out.is_rebar_heap = false;
                        out.spilled_to_system_ram = false;
                        return out;
                    }
                    return findMatchingType(mem_props, memory_type_bits, HOST | COH, 0, 0) orelse
                        findMatchingType(mem_props, memory_type_bits, HOST, 0, 0);
                },
                .unified_memory => {
                    if (findMatchingType(mem_props, memory_type_bits, DEV | HOST | COH, 0, 0)) |sel| return sel;
                    if (findMatchingType(mem_props, memory_type_bits, HOST | COH, 0, 0)) |sel| return sel;
                    return findMatchingType(mem_props, memory_type_bits, HOST, 0, 0);
                },
            }
        },
        .host_cached_readback => {
            if (profile.rebar_mode == .classic_256m_bar) {
                if (findMatchingType(mem_props, memory_type_bits, HOST | CACHED | COH, DEV, 0)) |sel| return sel;
                if (findMatchingType(mem_props, memory_type_bits, HOST | CACHED, DEV, 0)) |sel| return sel;
                if (findMatchingType(mem_props, memory_type_bits, HOST | COH, DEV, 0)) |sel| return sel;
            }
            if (findMatchingType(mem_props, memory_type_bits, HOST | CACHED | COH, 0, 0)) |sel| return sel;
            if (findMatchingType(mem_props, memory_type_bits, HOST | CACHED, 0, 0)) |sel| return sel;
            if (findMatchingType(mem_props, memory_type_bits, HOST | COH, 0, 0)) |sel| return sel;
            return findMatchingType(mem_props, memory_type_bits, HOST, 0, 0);
        },
    }
}

/// Single contiguous VkDeviceMemory pool chunk with sorted coalescing free-list.
pub const MemoryChunk = struct {
    id: u32,
    domain: Domain,
    memory: vk.DeviceMemory,
    capacity: u64,
    used: u64 = 0,
    memory_type_index: u32 = 0,
    property_flags: u32 = 0,
    is_rebar: bool = false,
    is_image_chunk: bool = false,
    spilled_to_system_ram: bool = false,
    mapped_base: ?[*]u8 = null,
    is_live_vk: bool = false,
    free_ranges: std.ArrayListUnmanaged(FreeRange) = .empty,

    pub fn init(gpa: std.mem.Allocator, id: u32, domain: Domain, memory: vk.DeviceMemory, capacity: u64) !MemoryChunk {
        var chunk = MemoryChunk{
            .id = id,
            .domain = domain,
            .memory = memory,
            .capacity = capacity,
        };
        try chunk.free_ranges.append(gpa, .{ .offset = 0, .size = capacity });
        return chunk;
    }

    pub fn deinit(self: *MemoryChunk, gpa: std.mem.Allocator) void {
        self.free_ranges.deinit(gpa);
    }

    pub fn alloc(self: *MemoryChunk, gpa: std.mem.Allocator, size: u64, alignment: u64) !?Allocation {
        if (size == 0) return null;
        const align_val = @max(@as(u64, 1), alignment);

        for (self.free_ranges.items, 0..) |range, idx| {
            const aligned_start = std.mem.alignForward(u64, range.offset, align_val);
            const padding = aligned_start - range.offset;
            if (padding + size > range.size) continue;

            const alloc_end = aligned_start + size;
            const range_end = range.offset + range.size;

            if (padding == 0 and alloc_end == range_end) {
                _ = self.free_ranges.orderedRemove(idx);
            } else if (padding == 0) {
                self.free_ranges.items[idx] = .{
                    .offset = alloc_end,
                    .size = range_end - alloc_end,
                };
            } else if (alloc_end == range_end) {
                self.free_ranges.items[idx] = .{
                    .offset = range.offset,
                    .size = padding,
                };
            } else {
                self.free_ranges.items[idx] = .{
                    .offset = range.offset,
                    .size = padding,
                };
                try self.free_ranges.insert(gpa, idx + 1, .{
                    .offset = alloc_end,
                    .size = range_end - alloc_end,
                });
            }

            self.used += size;
            return Allocation{
                .chunk_id = self.id,
                .memory = self.memory,
                .offset = aligned_start,
                .size = size,
                .domain = self.domain,
                .memory_type_index = self.memory_type_index,
                .mapped_ptr = if (self.mapped_base) |base| base + @as(usize, @intCast(aligned_start)) else null,
                .is_rebar = self.is_rebar,
                .spilled_to_system_ram = self.spilled_to_system_ram,
            };
        }

        return null;
    }

    pub fn free(self: *MemoryChunk, gpa: std.mem.Allocator, offset: u64, size: u64) !void {
        if (size == 0) return;
        std.debug.assert(offset + size <= self.capacity);
        self.used -= size;

        // Insert in ascending offset order.
        var insert_idx: usize = self.free_ranges.items.len;
        for (self.free_ranges.items, 0..) |r, idx| {
            if (offset < r.offset) {
                insert_idx = idx;
                break;
            }
        }
        try self.free_ranges.insert(gpa, insert_idx, .{ .offset = offset, .size = size });

        // Coalesce with next neighbor.
        if (insert_idx + 1 < self.free_ranges.items.len) {
            const curr = self.free_ranges.items[insert_idx];
            const next = self.free_ranges.items[insert_idx + 1];
            if (curr.offset + curr.size == next.offset) {
                self.free_ranges.items[insert_idx].size += next.size;
                _ = self.free_ranges.orderedRemove(insert_idx + 1);
            }
        }

        // Coalesce with previous neighbor.
        if (insert_idx > 0) {
            const prev = self.free_ranges.items[insert_idx - 1];
            const curr = self.free_ranges.items[insert_idx];
            if (prev.offset + prev.size == curr.offset) {
                self.free_ranges.items[insert_idx - 1].size += curr.size;
                _ = self.free_ranges.orderedRemove(insert_idx);
            }
        }
    }
};

pub const RetiredAllocation = struct {
    retirement_value: u64,
    alloc: Allocation,
};

/// Multi-domain GPU sub-allocator with live Vulkan chunk management, ReBAR budget
/// tracking, classic 256 MiB BAR protection, and timeline-semaphore deferred reclamation.
pub const SubAllocator = struct {
    gpa: std.mem.Allocator,
    default_chunk_size: u64 = 64 * 1024 * 1024,
    next_chunk_id: u32 = 1,
    next_mock_mem: u64 = 0x1000,
    chunks: std.ArrayListUnmanaged(MemoryChunk) = .empty,
    retired: std.ArrayListUnmanaged(RetiredAllocation) = .empty,

    // Optional live Vulkan backend & hardware policy
    loader: ?*const vk_loader.Loader = null,
    phys_dev: vk.PhysicalDevice = null,
    vk_device: vk.Device = null,
    has_profile: bool = false,
    mem_props: vk.PhysicalDeviceMemoryProperties = .{},
    vendor_profile: vk_vendor.VendorProfile = undefined,
    buffer_image_granularity: u64 = 1,
    non_coherent_atom_size: u64 = 1,
    has_memory_budget_ext: bool = false,
    simulated_vram_pressure: bool = false,

    // Accounting metrics
    rebar_used_bytes: u64 = 0,
    rebar_spill_count: u64 = 0,
    live_vk_allocations: u32 = 0,

    pub fn init(gpa: std.mem.Allocator, default_chunk_size: u64) SubAllocator {
        return .{
            .gpa = gpa,
            .default_chunk_size = default_chunk_size,
        };
    }

    pub fn initWithProfile(
        gpa: std.mem.Allocator,
        default_chunk_size: u64,
        mem_props: vk.PhysicalDeviceMemoryProperties,
        profile: vk_vendor.VendorProfile,
        buffer_image_granularity: u64,
        non_coherent_atom_size: u64,
    ) SubAllocator {
        return .{
            .gpa = gpa,
            .default_chunk_size = default_chunk_size,
            .has_profile = true,
            .mem_props = mem_props,
            .vendor_profile = profile,
            .buffer_image_granularity = @max(@as(u64, 1), buffer_image_granularity),
            .non_coherent_atom_size = @max(@as(u64, 1), non_coherent_atom_size),
        };
    }

    pub fn initVulkan(
        gpa: std.mem.Allocator,
        default_chunk_size: u64,
        loader: *const vk_loader.Loader,
        phys_dev: vk.PhysicalDevice,
        vk_device: vk.Device,
        mem_props: vk.PhysicalDeviceMemoryProperties,
        profile: vk_vendor.VendorProfile,
        buffer_image_granularity: u64,
        non_coherent_atom_size: u64,
        has_memory_budget_ext: bool,
    ) SubAllocator {
        return .{
            .gpa = gpa,
            .default_chunk_size = default_chunk_size,
            .loader = loader,
            .phys_dev = phys_dev,
            .vk_device = vk_device,
            .has_profile = true,
            .mem_props = mem_props,
            .vendor_profile = profile,
            .buffer_image_granularity = @max(@as(u64, 1), buffer_image_granularity),
            .non_coherent_atom_size = @max(@as(u64, 1), non_coherent_atom_size),
            .has_memory_budget_ext = has_memory_budget_ext,
        };
    }

    pub fn deinit(self: *SubAllocator) void {
        for (self.chunks.items) |*c| {
            if (c.is_live_vk) {
                if (self.loader) |ldr| {
                    if (self.vk_device) |dev| {
                        if (c.mapped_base != null and c.memory != vk.NULL_HANDLE) {
                            if (ldr.vkUnmapMemory) |um| um(dev, c.memory);
                            c.mapped_base = null;
                        }
                        if (c.memory != vk.NULL_HANDLE) {
                            if (ldr.vkFreeMemory) |fm| fm(dev, c.memory, null);
                            c.memory = vk.NULL_HANDLE;
                            if (self.live_vk_allocations > 0) self.live_vk_allocations -= 1;
                        }
                    }
                }
            }
            c.deinit(self.gpa);
        }
        self.chunks.deinit(self.gpa);
        self.retired.deinit(self.gpa);
    }

    /// Queries VK_EXT_memory_budget (when enabled) to detect when DEVICE_LOCAL VRAM
    /// usage exceeds 85% of the OS-reported heap budget so ReBAR staging spills cleanly.
    pub fn isVramUnderPressure(self: *const SubAllocator) bool {
        if (self.simulated_vram_pressure) return true;
        if (!self.has_memory_budget_ext) return false;
        const ldr = self.loader orelse return false;
        const get_mp2 = ldr.vkGetPhysicalDeviceMemoryProperties2 orelse return false;
        const phys = self.phys_dev orelse return false;

        var budget = vk.PhysicalDeviceMemoryBudgetPropertiesEXT{};
        var mp2 = vk.PhysicalDeviceMemoryProperties2{ .pNext = &budget };
        get_mp2(phys, &mp2);

        const heap_count = @min(@as(usize, mp2.memoryProperties.memoryHeapCount), vk.MAX_MEMORY_HEAPS);
        for (0..heap_count) |h| {
            if ((mp2.memoryProperties.memoryHeaps[h].flags & vk.MemoryPropertyFlags.DEVICE_LOCAL) == 0) continue;
            const b = budget.heapBudget[h];
            const u = budget.heapUsage[h];
            if (b > 0 and u * 100 >= b * 85) {
                return true;
            }
        }
        return false;
    }

    pub fn allocate(self: *SubAllocator, domain: Domain, size: u64, alignment: u64) !Allocation {
        return self.allocateForRequirements(domain, .{
            .size = size,
            .alignment = @max(@as(u64, 1), alignment),
            .memoryTypeBits = 0xFFFF_FFFF,
        }, false);
    }

    pub fn allocateForRequirements(
        self: *SubAllocator,
        domain: Domain,
        req: vk.MemoryRequirements,
        is_image: bool,
    ) !Allocation {
        const base_align = @max(@as(u64, 1), req.alignment);
        var eff_align = base_align;
        var eff_size = req.size;
        if (domain != .device_local and self.non_coherent_atom_size > 1) {
            eff_align = @max(eff_align, self.non_coherent_atom_size);
            eff_size = std.mem.alignForward(u64, eff_size, self.non_coherent_atom_size);
        }
        if (is_image and self.buffer_image_granularity > 1) {
            eff_align = @max(eff_align, self.buffer_image_granularity);
        }

        const selection: ?MemorySelection = if (self.has_profile)
            selectMemoryType(
                &self.mem_props,
                &self.vendor_profile,
                domain,
                req.memoryTypeBits,
                self.rebar_used_bytes,
                self.isVramUnderPressure(),
            ) orelse return error.NoSuitableMemoryType
        else
            null;

        const want_type_idx: u32 = if (selection) |s| s.memory_type_index else 0;
        const want_rebar: bool = if (selection) |s| s.is_rebar_heap else false;
        const want_spilled: bool = if (selection) |s| s.spilled_to_system_ram else false;

        // 1. Try existing matching chunks (segregated by domain, memoryTypeIndex, and image/linear class
        //    so optimal images and linear buffers never alias inside a bufferImageGranularity page).
        for (self.chunks.items) |*chunk| {
            if (chunk.domain != domain) continue;
            if (chunk.is_image_chunk != is_image) continue;
            if (self.has_profile and chunk.memory_type_index != want_type_idx) continue;
            if (want_rebar and self.has_profile and self.vendor_profile.rebar_budget_bytes > 0 and
                self.rebar_used_bytes + eff_size > self.vendor_profile.rebar_budget_bytes)
            {
                continue;
            }
            if (try chunk.alloc(self.gpa, eff_size, eff_align)) |a| {
                if (chunk.is_rebar) self.rebar_used_bytes += a.size;
                if (want_spilled) self.rebar_spill_count += 1;
                return a;
            }
        }

        // If ReBAR budget would be exceeded by this allocation on a full-ReBAR GPU, spill to system RAM.
        var final_sel = selection;
        if (self.has_profile and domain == .host_visible_rebar and want_rebar and
            self.vendor_profile.rebar_budget_bytes > 0 and
            self.rebar_used_bytes + eff_size > self.vendor_profile.rebar_budget_bytes)
        {
            final_sel = selectMemoryType(
                &self.mem_props,
                &self.vendor_profile,
                domain,
                req.memoryTypeBits,
                self.vendor_profile.rebar_budget_bytes,
                true,
            ) orelse return error.NoSuitableMemoryType;
        }

        const sel_type_idx: u32 = if (final_sel) |s| s.memory_type_index else 0;
        const sel_flags: u32 = if (final_sel) |s| s.property_flags else 0;
        const sel_rebar: bool = if (final_sel) |s| s.is_rebar_heap else false;
        const sel_spilled: bool = if (final_sel) |s| s.spilled_to_system_ram else false;

        // Check existing spilled chunks if we just spilled above
        if (sel_spilled and !want_spilled) {
            for (self.chunks.items) |*chunk| {
                if (chunk.domain != domain or chunk.is_image_chunk != is_image) continue;
                if (chunk.memory_type_index != sel_type_idx) continue;
                if (try chunk.alloc(self.gpa, eff_size, eff_align)) |a| {
                    self.rebar_spill_count += 1;
                    return a;
                }
            }
        }

        var chunk_cap = @max(self.default_chunk_size, std.mem.alignForward(u64, eff_size + eff_align, 65536));
        if (sel_rebar and self.has_profile and self.vendor_profile.rebar_budget_bytes > 0) {
            const remaining = self.vendor_profile.rebar_budget_bytes -| self.rebar_used_bytes;
            if (remaining >= eff_size) {
                chunk_cap = @min(chunk_cap, @max(remaining, std.mem.alignForward(u64, eff_size + eff_align, 65536)));
            }
        }
        if (self.non_coherent_atom_size > 1) {
            chunk_cap = std.mem.alignForward(u64, chunk_cap, self.non_coherent_atom_size);
        }

        var mem_handle: vk.DeviceMemory = vk.NULL_HANDLE;
        var mapped_base: ?[*]u8 = null;
        var is_live_vk = false;

        if (self.loader != null and self.vk_device != null) {
            const ldr = self.loader.?;
            const dev = self.vk_device.?;
            const alloc_mem = ldr.vkAllocateMemory orelse return error.MissingVulkanFn;

            const mai = vk.MemoryAllocateInfo{
                .allocationSize = chunk_cap,
                .memoryTypeIndex = sel_type_idx,
            };
            var rc = alloc_mem(dev, &mai, null, &mem_handle);
            if (rc != .success or mem_handle == vk.NULL_HANDLE) {
                // Retry with tight chunk size if a large 64 MiB pool chunk failed OOM.
                const tight_cap = std.mem.alignForward(u64, eff_size + eff_align, @max(@as(u64, 65536), self.non_coherent_atom_size));
                if (tight_cap < chunk_cap) {
                    chunk_cap = tight_cap;
                    const tight_mai = vk.MemoryAllocateInfo{
                        .allocationSize = chunk_cap,
                        .memoryTypeIndex = sel_type_idx,
                    };
                    rc = alloc_mem(dev, &tight_mai, null, &mem_handle);
                }
                if (rc != .success or mem_handle == vk.NULL_HANDLE) return error.VkAllocFailed;
            }
            errdefer if (ldr.vkFreeMemory) |fm| fm(dev, mem_handle, null);

            if ((sel_flags & vk.MemoryPropertyFlags.HOST_VISIBLE) != 0 and domain != .device_local) {
                if (ldr.vkMapMemory) |map_mem| {
                    var p: ?*anyopaque = null;
                    if (map_mem(dev, mem_handle, 0, chunk_cap, 0, &p) == .success and p != null) {
                        mapped_base = @ptrCast(p.?);
                    }
                }
            }
            is_live_vk = true;
            self.live_vk_allocations += 1;
        } else {
            mem_handle = self.next_mock_mem;
            self.next_mock_mem += 1;
        }

        const id = self.next_chunk_id;
        self.next_chunk_id += 1;

        var new_chunk = try MemoryChunk.init(self.gpa, id, domain, mem_handle, chunk_cap);
        new_chunk.memory_type_index = sel_type_idx;
        new_chunk.property_flags = sel_flags;
        new_chunk.is_rebar = sel_rebar;
        new_chunk.is_image_chunk = is_image;
        new_chunk.spilled_to_system_ram = sel_spilled;
        new_chunk.mapped_base = mapped_base;
        new_chunk.is_live_vk = is_live_vk;
        errdefer new_chunk.deinit(self.gpa);

        const a = (try new_chunk.alloc(self.gpa, eff_size, eff_align)) orelse return error.OutOfMemory;
        try self.chunks.append(self.gpa, new_chunk);
        if (sel_rebar) self.rebar_used_bytes += a.size;
        if (sel_spilled) self.rebar_spill_count += 1;
        return a;
    }

    /// Immediately frees an allocation back to its owning chunk (caller guarantees GPU is idle on it).
    pub fn freeImmediate(self: *SubAllocator, a: Allocation) void {
        if (a.chunk_id == 0 or a.size == 0) return;
        for (self.chunks.items) |*chunk| {
            if (chunk.id == a.chunk_id) {
                chunk.free(self.gpa, a.offset, a.size) catch {};
                if (chunk.is_rebar) self.rebar_used_bytes -|= a.size;
                return;
            }
        }
    }

    /// Defers freeing an allocation until the GPU timeline semaphore reaches `retirement_value`.
    pub fn retire(self: *SubAllocator, a: Allocation, retirement_value: u64) !void {
        try self.retired.append(self.gpa, .{
            .retirement_value = retirement_value,
            .alloc = a,
        });
    }

    /// Reclaims all retired allocations whose timeline value <= `completed_timeline`.
    pub fn collect(self: *SubAllocator, completed_timeline: u64) !usize {
        var reclaimed: usize = 0;
        var i: usize = 0;
        while (i < self.retired.items.len) {
            const entry = self.retired.items[i];
            if (entry.retirement_value <= completed_timeline) {
                for (self.chunks.items) |*chunk| {
                    if (chunk.id == entry.alloc.chunk_id) {
                        try chunk.free(self.gpa, entry.alloc.offset, entry.alloc.size);
                        if (chunk.is_rebar) self.rebar_used_bytes -|= entry.alloc.size;
                        break;
                    }
                }
                _ = self.retired.swapRemove(i);
                reclaimed += 1;
            } else {
                i += 1;
            }
        }
        return reclaimed;
    }

    pub fn totalUsed(self: *const SubAllocator, domain: Domain) u64 {
        var total: u64 = 0;
        for (self.chunks.items) |c| {
            if (c.domain == domain) total += c.used;
        }
        return total;
    }
};

/// Lock-free single-frame bump staging ring for D3D11_MAP_WRITE_DISCARD / UpdateSubresource uploads.
pub const StagingRing = struct {
    capacity: u64,
    head: std.atomic.Value(u64) = std.atomic.Value(u64).init(0),

    pub const Slice = struct {
        offset: u64,
        size: u64,
    };

    pub fn init(capacity: u64) StagingRing {
        return .{ .capacity = capacity };
    }

    pub fn alloc(self: *StagingRing, size: u64, alignment: u64) ?Slice {
        if (size == 0) return null;
        const align_val = @max(@as(u64, 1), alignment);

        while (true) {
            const cur = self.head.load(.monotonic);
            const aligned = std.mem.alignForward(u64, cur, align_val);
            const next = aligned + size;
            if (next > self.capacity) return null;
            if (self.head.cmpxchgWeak(cur, next, .acq_rel, .monotonic) == null) {
                return .{ .offset = aligned, .size = size };
            }
        }
    }

    pub fn reset(self: *StagingRing) void {
        self.head.store(0, .release);
    }
};

fn makeSyntheticDiscreteMem(vram_bytes: u64, bar_bytes: u64, sys_bytes: u64) vk.PhysicalDeviceMemoryProperties {
    var props = vk.PhysicalDeviceMemoryProperties{};
    props.memoryHeapCount = 3;
    props.memoryHeaps[0] = .{ .size = vram_bytes, .flags = vk.MemoryPropertyFlags.DEVICE_LOCAL };
    props.memoryHeaps[1] = .{ .size = sys_bytes, .flags = 0 };
    props.memoryHeaps[2] = .{ .size = bar_bytes, .flags = vk.MemoryPropertyFlags.DEVICE_LOCAL };

    props.memoryTypeCount = 4;
    // Type 0: pure DEVICE_LOCAL VRAM
    props.memoryTypes[0] = .{ .propertyFlags = vk.MemoryPropertyFlags.DEVICE_LOCAL, .heapIndex = 0 };
    // Type 1: system RAM HOST_VISIBLE | HOST_COHERENT
    props.memoryTypes[1] = .{ .propertyFlags = vk.MemoryPropertyFlags.HOST_VISIBLE | vk.MemoryPropertyFlags.HOST_COHERENT, .heapIndex = 1 };
    // Type 2: system RAM HOST_VISIBLE | HOST_COHERENT | HOST_CACHED (readback)
    props.memoryTypes[2] = .{ .propertyFlags = vk.MemoryPropertyFlags.HOST_VISIBLE | vk.MemoryPropertyFlags.HOST_COHERENT | vk.MemoryPropertyFlags.HOST_CACHED, .heapIndex = 1 };
    // Type 3: PCIe BAR / ReBAR DEVICE_LOCAL | HOST_VISIBLE | HOST_COHERENT
    props.memoryTypes[3] = .{ .propertyFlags = vk.MemoryPropertyFlags.DEVICE_LOCAL | vk.MemoryPropertyFlags.HOST_VISIBLE | vk.MemoryPropertyFlags.HOST_COHERENT, .heapIndex = 2 };
    return props;
}

fn makeSyntheticUnifiedMem(pool_bytes: u64) vk.PhysicalDeviceMemoryProperties {
    var props = vk.PhysicalDeviceMemoryProperties{};
    props.memoryHeapCount = 1;
    props.memoryHeaps[0] = .{ .size = pool_bytes, .flags = vk.MemoryPropertyFlags.DEVICE_LOCAL };
    props.memoryTypeCount = 2;
    props.memoryTypes[0] = .{ .propertyFlags = vk.MemoryPropertyFlags.DEVICE_LOCAL | vk.MemoryPropertyFlags.HOST_VISIBLE | vk.MemoryPropertyFlags.HOST_COHERENT, .heapIndex = 0 };
    props.memoryTypes[1] = .{ .propertyFlags = vk.MemoryPropertyFlags.DEVICE_LOCAL | vk.MemoryPropertyFlags.HOST_VISIBLE | vk.MemoryPropertyFlags.HOST_COHERENT | vk.MemoryPropertyFlags.HOST_CACHED, .heapIndex = 0 };
    return props;
}

test "SubAllocator alignment, coalescing free, and timeline-semaphore retirement" {
    var alloc = SubAllocator.init(std.testing.allocator, 1024 * 1024);
    defer alloc.deinit();

    const a = try alloc.allocate(.device_local, 4096, 256);
    const b = try alloc.allocate(.device_local, 500, 16);
    const c = try alloc.allocate(.device_local, 8192, 4096);

    try std.testing.expectEqual(@as(u64, 0), a.offset % 256);
    try std.testing.expectEqual(@as(u64, 0), b.offset % 16);
    try std.testing.expectEqual(@as(u64, 0), c.offset % 4096);
    try std.testing.expectEqual(a.chunk_id, c.chunk_id);

    try alloc.retire(b, 5);
    try alloc.retire(a, 10);
    try alloc.retire(c, 10);

    try std.testing.expectEqual(@as(usize, 0), try alloc.collect(4));
    try std.testing.expectEqual(@as(usize, 1), try alloc.collect(5));
    try std.testing.expectEqual(@as(usize, 2), try alloc.collect(10));
    try std.testing.expectEqual(@as(u64, 0), alloc.totalUsed(.device_local));

    // After freeing all three, free-list must coalesce back into a single full-capacity range.
    try std.testing.expectEqual(@as(usize, 1), alloc.chunks.items[0].free_ranges.items.len);
    try std.testing.expectEqual(@as(u64, 0), alloc.chunks.items[0].free_ranges.items[0].offset);
    try std.testing.expectEqual(@as(u64, 1024 * 1024), alloc.chunks.items[0].free_ranges.items[0].size);
}

test "SubAllocator strictly protects 256 MiB classic BAR on NVIDIA Pascal and spills full ReBAR cleanly" {
    // 1. NVIDIA GTX 1060 (Pascal, 256 MiB classic BAR): staging MUST NOT touch DEVICE_LOCAL type 3!
    const pascal_mem = makeSyntheticDiscreteMem(6 * 1024 * 1024 * 1024, 256 * 1024 * 1024, 16 * 1024 * 1024 * 1024);
    const pascal_prof = vk_vendor.computeProfile(vk_vendor.NVIDIA, 0x1C03, vk_vendor.API_VERSION_1_3, .discrete_gpu, pascal_mem);
    var pascal_alloc = SubAllocator.initWithProfile(std.testing.allocator, 4 * 1024 * 1024, pascal_mem, pascal_prof, 4096, 64);
    defer pascal_alloc.deinit();

    const stg = try pascal_alloc.allocateForRequirements(.host_visible_rebar, .{ .size = 64 * 1024, .alignment = 256, .memoryTypeBits = 0xF }, false);
    try std.testing.expectEqual(@as(u32, 1), stg.memory_type_index); // system RAM HOST_VISIBLE|COHERENT, NOT type 3 BAR
    try std.testing.expect(!stg.is_rebar);

    const vram = try pascal_alloc.allocateForRequirements(.device_local, .{ .size = 1024 * 1024, .alignment = 4096, .memoryTypeBits = 0xF }, true);
    try std.testing.expectEqual(@as(u32, 0), vram.memory_type_index); // pure VRAM type 0

    const rb = try pascal_alloc.allocateForRequirements(.host_cached_readback, .{ .size = 4096, .alignment = 64, .memoryTypeBits = 0xF }, false);
    try std.testing.expectEqual(@as(u32, 2), rb.memory_type_index); // HOST_CACHED system RAM

    // 2. Full-ReBAR RTX 4090 / Arc A770: uses type 3 up to rebar_budget_bytes then spills cleanly to type 1!
    const rebar_mem = makeSyntheticDiscreteMem(16 * 1024 * 1024 * 1024, 16 * 1024 * 1024 * 1024, 32 * 1024 * 1024 * 1024);
    var rebar_prof = vk_vendor.computeProfile(vk_vendor.INTEL, 0x56A0, vk_vendor.API_VERSION_1_3, .discrete_gpu, rebar_mem);
    rebar_prof.rebar_budget_bytes = 2 * 1024 * 1024; // 2 MiB budget for test
    var rebar_alloc = SubAllocator.initWithProfile(std.testing.allocator, 1 * 1024 * 1024, rebar_mem, rebar_prof, 4096, 64);
    defer rebar_alloc.deinit();

    const r1 = try rebar_alloc.allocateForRequirements(.host_visible_rebar, .{ .size = 1024 * 1024, .alignment = 256, .memoryTypeBits = 0xF }, false);
    try std.testing.expectEqual(@as(u32, 3), r1.memory_type_index);
    try std.testing.expect(r1.is_rebar);
    try std.testing.expect(!r1.spilled_to_system_ram);

    const r2 = try rebar_alloc.allocateForRequirements(.host_visible_rebar, .{ .size = 1536 * 1024, .alignment = 256, .memoryTypeBits = 0xF }, false);
    try std.testing.expectEqual(@as(u32, 1), r2.memory_type_index);
    try std.testing.expect(!r2.is_rebar);
    try std.testing.expect(r2.spilled_to_system_ram);
    try std.testing.expect(rebar_alloc.rebar_spill_count >= 1);

    // 3. Unified-memory Intel Gen9.5 iGPU: HOST_CACHED readbacks hit type 1 (HOST_CACHED)
    const igpu_mem = makeSyntheticUnifiedMem(12 * 1024 * 1024 * 1024);
    const igpu_prof = vk_vendor.computeProfile(vk_vendor.INTEL, 0x5912, vk_vendor.API_VERSION_1_3, .integrated_gpu, igpu_mem);
    var igpu_alloc = SubAllocator.initWithProfile(std.testing.allocator, 1024 * 1024, igpu_mem, igpu_prof, 4096, 64);
    defer igpu_alloc.deinit();

    const igpu_rb = try igpu_alloc.allocateForRequirements(.host_cached_readback, .{ .size = 4096, .alignment = 64, .memoryTypeBits = 0x3 }, false);
    try std.testing.expectEqual(@as(u32, 1), igpu_rb.memory_type_index);

    // Buffer vs image chunks stay segregated for bufferImageGranularity compliance
    const img_a = try igpu_alloc.allocateForRequirements(.device_local, .{ .size = 8192, .alignment = 256, .memoryTypeBits = 0x3 }, true);
    const buf_a = try igpu_alloc.allocateForRequirements(.device_local, .{ .size = 4096, .alignment = 256, .memoryTypeBits = 0x3 }, false);
    try std.testing.expect(img_a.chunk_id != buf_a.chunk_id);
    try std.testing.expectEqual(@as(u64, 0), img_a.offset % 4096);
}

test "StagingRing lock-free aligned bump allocation and frame reset" {
    var ring = StagingRing.init(4096);
    const s1 = ring.alloc(300, 256).?;
    const s2 = ring.alloc(100, 256).?;
    try std.testing.expectEqual(@as(u64, 0), s1.offset);
    try std.testing.expectEqual(@as(u64, 512), s2.offset);
    try std.testing.expect(ring.alloc(4096, 256) == null);

    ring.reset();
    const s3 = ring.alloc(1024, 64).?;
    try std.testing.expectEqual(@as(u64, 0), s3.offset);
}
