// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Automatic Synchronization2 (VkImageMemoryBarrier2 / VkBufferMemoryBarrier2) layout
// and hazard tracker with barrier batching and redundant-transition elision.

const std = @import("std");
const vk = @import("types.zig");
const barriers_h = @import("barriers_core_h");

pub const ImageAccess = struct {
    layout: vk.ImageLayout = .undefined,
    stage: u64 = vk.PipelineStageFlags2.NONE,
    access: u64 = vk.AccessFlags2.NONE,
    is_write: bool = false,
};

pub const BufferAccess = struct {
    stage: u64 = vk.PipelineStageFlags2.NONE,
    access: u64 = vk.AccessFlags2.NONE,
    is_write: bool = false,
};

const TrackedImageState = struct {
    layout: vk.ImageLayout = .undefined,
    stage: u64 = vk.PipelineStageFlags2.NONE,
    access: u64 = vk.AccessFlags2.NONE,
    is_write: bool = false,
    write_stage: u64 = vk.PipelineStageFlags2.NONE,
    write_access: u64 = vk.AccessFlags2.NONE,
    vis_stage: u64 = vk.PipelineStageFlags2.NONE,
    vis_access: u64 = vk.AccessFlags2.NONE,
};

const TrackedBufferState = struct {
    stage: u64 = vk.PipelineStageFlags2.NONE,
    access: u64 = vk.AccessFlags2.NONE,
    is_write: bool = false,
    write_stage: u64 = vk.PipelineStageFlags2.NONE,
    write_access: u64 = vk.AccessFlags2.NONE,
    vis_stage: u64 = vk.PipelineStageFlags2.NONE,
    vis_access: u64 = vk.AccessFlags2.NONE,
};

/// Tracks per-image and per-buffer Sync2 state and batches pending barriers before draw/dispatch/transfer.
pub const BarrierTracker = struct {
    gpa: std.mem.Allocator,
    image_states: std.AutoHashMapUnmanaged(vk.Image, TrackedImageState) = .{},
    buffer_states: std.AutoHashMapUnmanaged(vk.Buffer, TrackedBufferState) = .{},
    pending_images: std.ArrayListUnmanaged(vk.ImageMemoryBarrier2) = .empty,
    pending_buffers: std.ArrayListUnmanaged(vk.BufferMemoryBarrier2) = .empty,

    pub fn init(gpa: std.mem.Allocator) BarrierTracker {
        return .{ .gpa = gpa };
    }

    pub fn deinit(self: *BarrierTracker) void {
        self.image_states.deinit(self.gpa);
        self.buffer_states.deinit(self.gpa);
        self.pending_images.deinit(self.gpa);
        self.pending_buffers.deinit(self.gpa);
    }

    pub fn resetPending(self: *BarrierTracker) void {
        self.pending_images.clearRetainingCapacity();
        self.pending_buffers.clearRetainingCapacity();
    }

    /// Removes a destroyed or newly created image handle from tracked layout/hazard state
    /// so driver handle recycling never reuses stale layouts or elides UNDEFINED transitions.
    pub fn forgetImage(self: *BarrierTracker, image: vk.Image) void {
        if (image == vk.NULL_HANDLE) return;
        _ = self.image_states.remove(image);
    }

    /// Removes a destroyed or newly created buffer handle from tracked hazard state.
    pub fn forgetBuffer(self: *BarrierTracker, buffer: vk.Buffer) void {
        if (buffer == vk.NULL_HANDLE) return;
        _ = self.buffer_states.remove(buffer);
    }

    /// Transitions an image to the desired layout/stage/access, queueing a VkImageMemoryBarrier2
    /// only when a layout change or write hazard requires synchronization (evaluated in native H).
    pub fn transitionImage(
        self: *BarrierTracker,
        image: vk.Image,
        aspect_mask: u32,
        next: ImageAccess,
    ) !bool {
        const gop = try self.image_states.getOrPut(self.gpa, image);
        const prev: TrackedImageState = if (gop.found_existing) gop.value_ptr.* else .{};

        const ev = barriers_h.barriers_core_h__eval_image_transition(
            @intFromEnum(prev.layout),
            prev.stage,
            prev.access,
            prev.is_write,
            prev.write_stage,
            prev.write_access,
            prev.vis_stage,
            prev.vis_access,
            @intFromEnum(next.layout),
            next.stage,
            next.access,
            next.is_write,
        );
        gop.value_ptr.* = .{
            .layout = @enumFromInt(ev.new_layout),
            .stage = ev.new_stage,
            .access = ev.new_access,
            .is_write = ev.new_is_write,
            .write_stage = ev.new_write_stage,
            .write_access = ev.new_write_access,
            .vis_stage = ev.new_vis_stage,
            .vis_access = ev.new_vis_access,
        };
        if (!ev.emit_barrier) return false;

        try self.pending_images.append(self.gpa, .{
            .srcStageMask = ev.barrier_src_stage,
            .srcAccessMask = ev.barrier_src_access,
            .dstStageMask = next.stage,
            .dstAccessMask = next.access,
            .oldLayout = @enumFromInt(ev.barrier_old_layout),
            .newLayout = next.layout,
            .image = image,
            .subresourceRange = .{ .aspectMask = aspect_mask },
        });
        return true;
    }

    /// Records a buffer usage and queues a VkBufferMemoryBarrier2 on RAW / WAR / WAW hazards (evaluated in native H).
    pub fn accessBuffer(
        self: *BarrierTracker,
        buffer: vk.Buffer,
        next: BufferAccess,
    ) !bool {
        const gop = try self.buffer_states.getOrPut(self.gpa, buffer);
        const prev: TrackedBufferState = if (gop.found_existing) gop.value_ptr.* else .{};

        const ev = barriers_h.barriers_core_h__eval_buffer_access(
            prev.stage,
            prev.access,
            prev.is_write,
            prev.write_stage,
            prev.write_access,
            prev.vis_stage,
            prev.vis_access,
            next.stage,
            next.access,
            next.is_write,
        );
        gop.value_ptr.* = .{
            .stage = ev.new_stage,
            .access = ev.new_access,
            .is_write = ev.new_is_write,
            .write_stage = ev.new_write_stage,
            .write_access = ev.new_write_access,
            .vis_stage = ev.new_vis_stage,
            .vis_access = ev.new_vis_access,
        };
        if (!ev.emit_barrier) return false;

        try self.pending_buffers.append(self.gpa, .{
            .srcStageMask = ev.barrier_src_stage,
            .srcAccessMask = ev.barrier_src_access,
            .dstStageMask = next.stage,
            .dstAccessMask = next.access,
            .buffer = buffer,
        });
        return true;
    }

    pub fn hasPending(self: *const BarrierTracker) bool {
        return self.pending_images.items.len > 0 or self.pending_buffers.items.len > 0;
    }

    /// Builds a VkDependencyInfo referencing the batched barriers.
    pub fn buildDependencyInfo(self: *const BarrierTracker) vk.DependencyInfo {
        return .{
            .bufferMemoryBarrierCount = @intCast(self.pending_buffers.items.len),
            .pBufferMemoryBarriers = if (self.pending_buffers.items.len > 0) self.pending_buffers.items.ptr else null,
            .imageMemoryBarrierCount = @intCast(self.pending_images.items.len),
            .pImageMemoryBarriers = if (self.pending_images.items.len > 0) self.pending_images.items.ptr else null,
        };
    }

    /// Flushes batched barriers onto a Vulkan command buffer via vkCmdPipelineBarrier2.
    pub fn flush(self: *BarrierTracker, cmd: vk.CommandBuffer, cmd_barrier2: ?*const fn (vk.CommandBuffer, *const vk.DependencyInfo) callconv(vk.vk_cc) void) void {
        if (!self.hasPending()) return;
        if (cmd_barrier2) |f| {
            const dep = self.buildDependencyInfo();
            f(cmd, &dep);
        }
        self.resetPending();
    }
};

test "BarrierTracker elides redundant read-after-read and emits exact Sync2 layout/RAW hazards" {
    var tracker = BarrierTracker.init(std.testing.allocator);
    defer tracker.deinit();

    const tex: vk.Image = 0xAA01;
    const buf: vk.Buffer = 0xBB01;

    // 1. UNDEFINED -> COLOR_ATTACHMENT_OPTIMAL (write): must emit barrier.
    try std.testing.expect(try tracker.transitionImage(tex, vk.ImageAspectFlags.COLOR, .{
        .layout = .color_attachment_optimal,
        .stage = vk.PipelineStageFlags2.COLOR_ATTACHMENT_OUTPUT,
        .access = vk.AccessFlags2.COLOR_ATTACHMENT_WRITE,
        .is_write = true,
    }));

    // 2. COLOR_ATTACHMENT_OPTIMAL -> SHADER_READ_ONLY_OPTIMAL (read after write): must emit barrier.
    try std.testing.expect(try tracker.transitionImage(tex, vk.ImageAspectFlags.COLOR, .{
        .layout = .shader_read_only_optimal,
        .stage = vk.PipelineStageFlags2.FRAGMENT_SHADER,
        .access = vk.AccessFlags2.SHADER_SAMPLED_READ,
        .is_write = false,
    }));

    // 3. Consecutive SHADER_READ_ONLY_OPTIMAL read: must be elided!
    try std.testing.expect(!try tracker.transitionImage(tex, vk.ImageAspectFlags.COLOR, .{
        .layout = .shader_read_only_optimal,
        .stage = vk.PipelineStageFlags2.FRAGMENT_SHADER,
        .access = vk.AccessFlags2.SHADER_SAMPLED_READ,
        .is_write = false,
    }));

    // 4. Buffer write (transfer) -> read (vertex input): first write needs no prior barrier; read needs RAW barrier.
    try std.testing.expect(!try tracker.accessBuffer(buf, .{
        .stage = vk.PipelineStageFlags2.COPY,
        .access = vk.AccessFlags2.TRANSFER_WRITE,
        .is_write = true,
    }));
    try std.testing.expect(try tracker.accessBuffer(buf, .{
        .stage = vk.PipelineStageFlags2.VERTEX_INPUT,
        .access = vk.AccessFlags2.VERTEX_ATTRIBUTE_READ,
        .is_write = false,
    }));

    const dep = tracker.buildDependencyInfo();
    try std.testing.expectEqual(@as(u32, 2), dep.imageMemoryBarrierCount);
    try std.testing.expectEqual(@as(u32, 1), dep.bufferMemoryBarrierCount);
    try std.testing.expectEqual(vk.ImageLayout.undefined, tracker.pending_images.items[0].oldLayout);
    try std.testing.expectEqual(vk.ImageLayout.color_attachment_optimal, tracker.pending_images.items[0].newLayout);
    try std.testing.expectEqual(vk.ImageLayout.shader_read_only_optimal, tracker.pending_images.items[1].newLayout);

    tracker.resetPending();
    try std.testing.expect(!tracker.hasPending());
}

test "BarrierTracker accumulates concurrent read stages and clears recycled handles on forget" {
    var tracker = BarrierTracker.init(std.testing.allocator);
    defer tracker.deinit();

    const tex: vk.Image = 0xCC01;
    // Initial transition to SHADER_READ_ONLY_OPTIMAL in FRAGMENT_SHADER
    try std.testing.expect(try tracker.transitionImage(tex, vk.ImageAspectFlags.COLOR, .{
        .layout = .shader_read_only_optimal,
        .stage = vk.PipelineStageFlags2.FRAGMENT_SHADER,
        .access = vk.AccessFlags2.SHADER_SAMPLED_READ,
        .is_write = false,
    }));
    tracker.resetPending();

    // Subsequent read in VERTEX_SHADER is elided, but FRAGMENT_SHADER must remain tracked.
    try std.testing.expect(!try tracker.transitionImage(tex, vk.ImageAspectFlags.COLOR, .{
        .layout = .shader_read_only_optimal,
        .stage = vk.PipelineStageFlags2.VERTEX_SHADER,
        .access = vk.AccessFlags2.SHADER_SAMPLED_READ,
        .is_write = false,
    }));

    // Subsequent write must wait on BOTH FRAGMENT_SHADER and VERTEX_SHADER.
    try std.testing.expect(try tracker.transitionImage(tex, vk.ImageAspectFlags.COLOR, .{
        .layout = .transfer_dst_optimal,
        .stage = vk.PipelineStageFlags2.COPY,
        .access = vk.AccessFlags2.TRANSFER_WRITE,
        .is_write = true,
    }));
    try std.testing.expectEqual(
        vk.PipelineStageFlags2.FRAGMENT_SHADER | vk.PipelineStageFlags2.VERTEX_SHADER,
        tracker.pending_images.items[0].srcStageMask,
    );
    tracker.resetPending();

    // After forgetting a destroyed handle, reusing the exact same handle must transition from UNDEFINED.
    tracker.forgetImage(tex);
    try std.testing.expect(try tracker.transitionImage(tex, vk.ImageAspectFlags.COLOR, .{
        .layout = .transfer_dst_optimal,
        .stage = vk.PipelineStageFlags2.COPY,
        .access = vk.AccessFlags2.TRANSFER_WRITE,
        .is_write = true,
    }));
    try std.testing.expectEqual(vk.ImageLayout.undefined, tracker.pending_images.items[0].oldLayout);
}
