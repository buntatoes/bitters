// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Tier 3 Isolated Bitters Graphics Profile: Balatro (Steam AppID 2379780).

const types = @import("types.zig");

pub const profile = types.GameProfile{
    .appid = "2379780",
    .name = "Balatro",
    .engine = .sdl_love,
    .status = .in_progress,
    .executables = &.{"Balatro.exe"},
    .flags = .{
        .enable_d3d11_queries = true,
        .scale_to_surface_extent = true,
    },
    .hooks = .{},
};
