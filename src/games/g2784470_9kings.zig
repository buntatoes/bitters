// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Tier 3 Isolated Bitters Graphics Profile: 9 Kings (Steam AppID 2784470).
// Inherits shared Unity graphics policy from `engines/unity.zig`; keep any
// 9 Kings-only graphics overrides or hooks strictly here.

const types = @import("types.zig");

pub const profile = types.GameProfile{
    .appid = "2784470",
    .name = "9 Kings",
    .engine = .unity,
    .status = .playable,
    .executables = &.{"9Kings.exe"},
    .overrides = .{},
    .hooks = .{},
};
