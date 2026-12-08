// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Tier 2 Engine Module: Generic (Bitters DXGI/D3D/Vulkan).

const types = @import("../games/types.zig");

pub const profile = types.EngineProfile{
    .kind = .generic,
    .name = "Generic",
    .overrides = .{},
    .hooks = .{},
};
