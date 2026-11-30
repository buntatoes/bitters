// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Tier 3 Isolated Bitters Graphics Profile: Phasmophobia (Steam AppID 739630).
// Keep any Phasmophobia-specific graphics overrides or direct core hooks strictly here
// so they never affect verified Playable titles.

const types = @import("types.zig");

pub const profile = types.GameProfile{
    .appid = "739630",
    .name = "Phasmophobia",
    .engine = .unity,
    .status = .in_progress,
    .executables = &.{"Phasmophobia.exe"},
    .flags = .{
        .enable_d3d11_queries = true,
        .scale_to_surface_extent = true,
    },
    .hooks = .{},
};
