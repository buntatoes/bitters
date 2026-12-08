// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Tier 3 Isolated Bitters Graphics Profile: Phasmophobia (Steam AppID 739630).
// Inherits shared Unity graphics policy from `engines/unity.zig`; keep any
// Phasmophobia-only graphics overrides or hooks strictly here.

const types = @import("types.zig");

pub const profile = types.GameProfile{
    .appid = "739630",
    .name = "Phasmophobia",
    .engine = .unity,
    .status = .in_progress,
    .executables = &.{"Phasmophobia.exe"},
    .overrides = .{},
    .hooks = .{},
};
