// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Tier 2 Engine Module: Unity (Bitters DXGI/D3D/Vulkan).
// Shared Unity graphics policy inherited by 9 Kings, Phasmophobia, and all Unity titles.

const types = @import("../games/types.zig");

pub const profile = types.EngineProfile{
    .kind = .unity,
    .name = "Unity",
    .overrides = .{
        .enable_d3d11_queries = true,
        .scale_to_surface_extent = true,
        .direct_dynamic_map = true,
        .dedup_pass_state = true,
    },
    .hooks = .{},
};
