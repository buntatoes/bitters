// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Bitters Direct3D 11 module root.

pub const types = @import("types.zig");
pub const resources = @import("resources.zig");
pub const executor = @import("executor.zig");
pub const device = @import("device.zig");
pub const gpu_pipeline = @import("gpu_pipeline.zig");

test {
    _ = types;
    _ = resources;
    _ = executor;
    _ = device;
    _ = gpu_pipeline;
}
