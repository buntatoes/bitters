// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Segregated GPU memory sub-allocator (64 MiB - 256 MiB pools across 3 domains),
// alignment-aware free-list coalescing, per-frame linear staging ring buffer, and
// timeline-semaphore deferred resource retirement queue.

const std = @import("std");
const vk = @import("types.zig");

pub const Domain = enum(u8) {
    device_local = 0,
    host_visible_rebar = 1,
    host_cached_readback = 2,
};

pub const Allocation = struct {
    chunk_id: u32,
    memory: vk.DeviceMemory,
    offset: u64,
    size: u64,
    domain: Domain,
};

const FreeRange = struct {
    offset: u64,
    size: u64,
};

/// Single contiguous VkDeviceMemory pool chunk with sorted coalescing free-list.
pub const MemoryChunk = struct {
    id: u32,
    domain: Domain,
    memory: vk.DeviceMemory,
    capacity: u64,
    used: u64 = 0,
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

/// Multi-domain GPU sub-allocator with timeline-semaphore deferred reclamation.
pub const SubAllocator = struct {
    gpa: std.mem.Allocator,
    default_chunk_size: u64 = 64 * 1024 * 1024,
    next_chunk_id: u32 = 1,
    next_mock_mem: u64 = 0x1000,
    chunks: std.ArrayListUnmanaged(MemoryChunk) = .empty,
    retired: std.ArrayListUnmanaged(RetiredAllocation) = .empty,

    pub fn init(gpa: std.mem.Allocator, default_chunk_size: u64) SubAllocator {
        return .{
            .gpa = gpa,
            .default_chunk_size = default_chunk_size,
        };
    }

    pub fn deinit(self: *SubAllocator) void {
        for (self.chunks.items) |*c| c.deinit(self.gpa);
        self.chunks.deinit(self.gpa);
        self.retired.deinit(self.gpa);
    }

    pub fn allocate(self: *SubAllocator, domain: Domain, size: u64, alignment: u64) !Allocation {
        for (self.chunks.items) |*chunk| {
            if (chunk.domain != domain) continue;
            if (try chunk.alloc(self.gpa, size, alignment)) |a| return a;
        }

        const chunk_cap = @max(self.default_chunk_size, std.mem.alignForward(u64, size + alignment, 65536));
        const mem_handle = self.next_mock_mem;
        self.next_mock_mem += 1;
        const id = self.next_chunk_id;
        self.next_chunk_id += 1;

        var new_chunk = try MemoryChunk.init(self.gpa, id, domain, mem_handle, chunk_cap);
        errdefer new_chunk.deinit(self.gpa);
        const a = (try new_chunk.alloc(self.gpa, size, alignment)).?;
        try self.chunks.append(self.gpa, new_chunk);
        return a;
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
