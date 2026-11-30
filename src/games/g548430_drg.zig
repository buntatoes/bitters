// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Tier 3 Isolated Bitters Graphics Profile: Deep Rock Galactic (Steam AppID 548430).
// Keep any DRG-specific graphics overrides or direct core hooks strictly here so they never
// affect verified Playable titles.

const types = @import("types.zig");

pub const profile = types.GameProfile{
    .appid = "548430",
    .name = "Deep Rock Galactic",
    .engine = .ue4,
    .status = .in_progress,
    .executables = &.{ "FSD.exe", "FSD-Win64-Shipping.exe" },
    .flags = .{
        .enable_d3d11_queries = true,
        .scale_to_surface_extent = true,
    },
    .hooks = .{},
};
