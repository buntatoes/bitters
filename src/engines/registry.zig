// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Tier 2 Engine Module Registry for Bitters.

const types = @import("../games/types.zig");
const unity = @import("unity.zig");
const ue4 = @import("ue4.zig");
const ue5 = @import("ue5.zig");
const sdl_love = @import("sdl_love.zig");

pub fn resolve(kind: types.EngineKind) types.EngineProfile {
    return switch (kind) {
        .unity => unity.profile,
        .ue4 => ue4.profile,
        .ue5 => ue5.profile,
        .sdl_love => sdl_love.profile,
        .generic, .source, .custom => .{},
    };
}
