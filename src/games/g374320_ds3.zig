// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Tier 3 Isolated Bitters Graphics Profile: DARK SOULS III (Steam AppID 374320).
// Inherits shared graphics policy from `engines/generic.zig`; keep any
// DS3-specific graphics overrides or hooks strictly here.

const types = @import("types.zig");

pub const profile = types.GameProfile{
    .appid = "374320",
    .name = "DARK SOULS III",
    .engine = .generic,
    .status = .in_progress,
    .executables = &.{"DarkSoulsIII.exe"},
    .overrides = .{},
    .hooks = .{},
};
