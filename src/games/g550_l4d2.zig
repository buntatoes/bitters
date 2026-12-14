// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Tier 3 Isolated Bitters Graphics Profile: Left 4 Dead 2 (Steam AppID 550).

const types = @import("types.zig");

pub const profile = types.GameProfile{
    .appid = "550",
    .name = "Left 4 Dead 2",
    .engine = .source,
    .status = .playable,
    .executables = &.{ "left4dead2.exe", "hl2_linux" },
    .overrides = .{},
    .hooks = .{},
};
