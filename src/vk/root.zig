// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Bitters Vulkan 1.3 / 1.4 backend core module.

pub const types = @import("types.zig");
pub const loader = @import("loader.zig");
pub const allocator = @import("allocator.zig");
pub const barriers = @import("barriers.zig");
pub const vendor = @import("vendor.zig");

test {
    _ = types;
    _ = loader;
    _ = allocator;
    _ = barriers;
    _ = vendor;
}
