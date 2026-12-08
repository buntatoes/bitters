// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Bitters DXGI module root.

pub const types = @import("types.zig");
pub const adapter = @import("adapter.zig");
pub const swapchain = @import("swapchain.zig");
pub const factory = @import("factory.zig");

test {
    _ = types;
    _ = adapter;
    _ = swapchain;
    _ = factory;
}
