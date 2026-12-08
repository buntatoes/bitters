// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Tier 2 Engine Module: SDL2 / LOVE2D (Bitters DXGI/D3D/Vulkan).
// Shared SDL2/LOVE2D policy inherited by Balatro and other SDL2/LOVE2D titles.

const types = @import("../games/types.zig");

pub const profile = types.EngineProfile{
    .kind = .sdl_love,
    .name = "SDL2 / LOVE2D",
    .overrides = .{
        .enable_d3d11_queries = true,
        .scale_to_surface_extent = true,
    },
    .hooks = .{},
};
