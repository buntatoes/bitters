// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Soju (Inlined in Bitters): Authoritative Vulkan 1.4 & SPIR-V 1.6 specification
// bindings, constants, and ABI definitions replacing `Vulkan-Headers` and `SPIRV-Headers`.
//
// Trademark notice: Compatible with the Khronos Vulkan and SPIR-V specifications
// (Apache-2.0 spec/registry). Vulkan and SPIR-V are registered trademarks of
// The Khronos Group Inc.

const std = @import("std");

pub const vk = @import("../vk/types.zig");
pub const vk_loader = @import("../vk/loader.zig");
pub const spirv = @import("../shader/spirv.zig");

/// Vulkan specification header version exported by Soju.
pub const VK_HEADER_VERSION: u32 = 304;
pub const VK_API_VERSION_1_0: u32 = vk.makeApiVersion(0, 1, 0, 0);
pub const VK_API_VERSION_1_1: u32 = vk.makeApiVersion(0, 1, 1, 0);
pub const VK_API_VERSION_1_2: u32 = vk.makeApiVersion(0, 1, 2, 0);
pub const VK_API_VERSION_1_3: u32 = vk.makeApiVersion(0, 1, 3, 0);
pub const VK_API_VERSION_1_4: u32 = vk.makeApiVersion(0, 1, 4, 0);

/// SPIR-V specification constants exported by Soju.
pub const SPV_MAGIC_NUMBER: u32 = spirv.SPIRV_MAGIC;
pub const SPV_VERSION_1_6: u32 = spirv.SPIRV_VERSION_1_6;

test "soju exports authoritative Vulkan 1.4 and SPIR-V 1.6 specification constants" {
    try std.testing.expectEqual(@as(u32, 0x0723_0203), SPV_MAGIC_NUMBER);
    try std.testing.expectEqual(@as(u32, 0x0001_0600), SPV_VERSION_1_6);
    try std.testing.expectEqual(@as(u32, 304), VK_HEADER_VERSION);
    try std.testing.expect(VK_API_VERSION_1_4 > VK_API_VERSION_1_3);
    try std.testing.expect(VK_API_VERSION_1_3 > VK_API_VERSION_1_2);
    try std.testing.expect(VK_API_VERSION_1_2 > VK_API_VERSION_1_1);
    try std.testing.expect(VK_API_VERSION_1_1 > VK_API_VERSION_1_0);
    try std.testing.expectEqual(@as(usize, 8), @sizeOf(vk.Image));
    try std.testing.expectEqual(@as(usize, 8), @sizeOf(vk.Buffer));
    try std.testing.expectEqual(@as(usize, 20), @sizeOf(vk.ImageSubresourceRange));
    try std.testing.expectEqual(@as(usize, 504), @sizeOf(vk.PhysicalDeviceLimits));
    try std.testing.expectEqual(@as(usize, 824), @sizeOf(vk.PhysicalDeviceProperties));
}
