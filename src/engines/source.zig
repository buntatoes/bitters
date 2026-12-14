// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Tier 2 Engine Module: Valve Source Engine.

const types = @import("../games/types.zig");

pub const profile = types.EngineProfile{
    .kind = .source,
    .name = "Source Engine",
    .overrides = .{},
    .hooks = .{},
};
