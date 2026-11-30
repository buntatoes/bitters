// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Shared types for Bitters' modular per-game graphics compatibility profiles (`games/`).

pub const GameStatus = enum {
    playable,
    launches,
    in_progress,
};

pub const GameFixFlags = struct {
    /// Force strict single-threaded submission synchronization if a title has a driver race.
    force_strict_sync: bool = false,
    /// Prefer immediate/mailbox swapchain presentation when a title stalls on FIFO.
    prefer_mailbox_present: bool = false,
    /// Enable ID3D11Query/Predicate objects (universal default true; can be gated per title).
    enable_d3d11_queries: bool = true,
    /// Scale present blit to the host Vulkan surface extent (fullscreen scaling on X11/XWayland).
    scale_to_surface_extent: bool = true,
};

pub const GameProfile = struct {
    appid: []const u8 = "",
    name: []const u8 = "",
    status: GameStatus = .in_progress,
    executables: []const []const u8 = &.{},
    flags: GameFixFlags = .{},
};
