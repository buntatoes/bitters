// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Isolated Bitters graphics profile for 9 Kings (Steam AppID 2784470).
// Verified Playable: keep any 9 Kings-only graphics overrides strictly inside this file.

const types = @import("types.zig");

pub const profile = types.GameProfile{
    .appid = "2784470",
    .name = "9 Kings",
    .status = .playable,
    .executables = &.{"9Kings.exe"},
    .flags = .{
        .force_strict_sync = false,
        .prefer_mailbox_present = false,
        .enable_d3d11_queries = true,
        .scale_to_surface_extent = true,
    },
};
