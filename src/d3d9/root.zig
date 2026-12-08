// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Bitters Direct3D 9 / 9Ex module root.

pub const types = @import("types.zig");
pub const fixed_func = @import("fixed_func.zig");
pub const device = @import("device.zig");

test {
    _ = types;
    _ = fixed_func;
    _ = device;
}
