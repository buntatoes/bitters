// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Tier 2 Engine Module: Unreal Engine 5 (Bitters DXGI/D3D/Vulkan).
// Shared UE5 rendering graphics policy inherited by all UE5 titles.

const types = @import("../games/types.zig");

pub const profile = types.EngineProfile{
    .kind = .ue5,
    .name = "Unreal Engine 5",
    .overrides = .{
        .enable_d3d11_queries = true,
        .scale_to_surface_extent = true,
        .enable_geometry_shaders = true,
        .enable_reflected_descriptors = true,
        .enable_depth_only_null_ps = true,
    },
    .hooks = .{},
};
