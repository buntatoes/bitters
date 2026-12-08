// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Tier 2 Engine Module: Unreal Engine 4 (Bitters DXGI/D3D/Vulkan).
// Shared UE4 deferred-rendering graphics policy inherited by all UE4 titles.

const types = @import("../games/types.zig");

pub const profile = types.EngineProfile{
    .kind = .ue4,
    .name = "Unreal Engine 4",
    .overrides = .{
        .enable_d3d11_queries = true,
        .scale_to_surface_extent = true,
        .enable_geometry_shaders = true,
        .enable_reflected_descriptors = true,
        .enable_depth_only_null_ps = true,
    },
    .hooks = .{},
};
