// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Tier 3 Isolated Bitters Graphics Profile: Balatro (Steam AppID 2379780).
// Inherits shared SDL2/LOVE2D policy from `engines/sdl_love.zig`; keep any
// Balatro-only overrides or hooks strictly here.

const types = @import("types.zig");

pub const profile = types.GameProfile{
    .appid = "2379780",
    .name = "Balatro",
    .engine = .sdl_love,
    .status = .playable,
    .executables = &.{"Balatro.exe"},
    .overrides = .{},
    .hooks = .{},
};
