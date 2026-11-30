// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Tier 2 Engine Module: Unity (Bitters DXGI/D3D/Vulkan).

const types = @import("../games/types.zig");

pub const profile = types.EngineProfile{
    .kind = .unity,
    .name = "Unity",
    .hooks = .{},
};
