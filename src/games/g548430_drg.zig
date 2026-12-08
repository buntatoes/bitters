// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Tier 3 Isolated Bitters Graphics Profile: Deep Rock Galactic (Steam AppID 548430).
// Inherits shared UE4 graphics policy from `engines/ue4.zig`; keep any
// DRG-specific graphics overrides or hooks strictly here.

const types = @import("types.zig");

pub const profile = types.GameProfile{
    .appid = "548430",
    .name = "Deep Rock Galactic",
    .engine = .ue4,
    .status = .in_progress,
    .executables = &.{ "FSD.exe", "FSD-Win64-Shipping.exe" },
    .overrides = .{},
    .hooks = .{},
};
