// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Tier 2 Engine Module: Unreal Engine 4 (Bitters DXGI/D3D/Vulkan).

const types = @import("../games/types.zig");

pub const profile = types.EngineProfile{
    .kind = .ue4,
    .name = "Unreal Engine 4",
    .hooks = .{},
};
