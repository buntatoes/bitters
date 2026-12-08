// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Bitters Direct3D 12 module root.

const std = @import("std");

pub const types = @import("types.zig");
pub const root_sig = @import("root_sig.zig");
pub const device = @import("device.zig");

test {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(types);
    std.testing.refAllDecls(root_sig);
    std.testing.refAllDecls(device);
}
