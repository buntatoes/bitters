// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Bitters Per-Game Compatibility Fix Registry (game_fixes.zig).
//
// Architecture rule:
// - Universal DXGI / D3D8 / D3D9 / D3D10 / D3D11 / SPIR-V / Vulkan ABI fixes
//   belong in their respective core subsystems so every title benefits.
// - Game-specific quirks or workarounds MUST be isolated in this file under a
//   clearly labeled `// Game specific fixes for <Game Name>` section and gated
//   strictly by executable basename so they never regress other titles.

const std = @import("std");

pub const GameFixFlags = struct {
    /// Force strict single-threaded submission synchronization if a title has a driver race.
    force_strict_sync: bool = false,
    /// Prefer immediate/mailbox swapchain presentation when a title stalls on FIFO.
    prefer_mailbox_present: bool = false,
};

var g_active_exe_buf: [256]u8 = @splat(0);
var g_active_exe_len: usize = 0;
var g_active_flags: GameFixFlags = .{};

pub fn setActiveExecutable(path_or_name: []const u8) void {
    const base = if (std.mem.lastIndexOfAny(u8, path_or_name, "/\\")) |sep|
        path_or_name[sep + 1 ..]
    else
        path_or_name;
    const n = @min(base.len, g_active_exe_buf.len - 1);
    @memcpy(g_active_exe_buf[0..n], base[0..n]);
    g_active_exe_buf[n] = 0;
    g_active_exe_len = n;
    g_active_flags = resolveFixesForExecutable(g_active_exe_buf[0..n]);
}

pub fn activeExecutable() []const u8 {
    return g_active_exe_buf[0..g_active_exe_len];
}

pub fn activeFlags() GameFixFlags {
    return g_active_flags;
}

/// Resolves per-game graphics workaround flags strictly for the matched executable basename.
/// Keep each title's workarounds in its own labeled section below.
pub fn resolveFixesForExecutable(exe_basename: []const u8) GameFixFlags {
    var flags = GameFixFlags{};

    // =========================================================================
    // Game specific fixes for 9 Kings
    // =========================================================================
    // Currently 0 game-specific workarounds required: all 9 Kings bring-up fixes
    // (DXGI_FORMAT_D32_FLOAT_S8X24_UINT / R32G8X24_TYPELESS / R24G8_TYPELESS,
    // BC1-BC7 4x4 block-compressed pitch & row counts, ID3D11Texture3D,
    // ID3D11View::GetDesc & state object GetDesc vtable slots, and full
    // CheckFormatSupport flags) are universal Direct3D 11 / DXGI ABI fixes.
    if (std.ascii.eqlIgnoreCase(exe_basename, "9Kings.exe")) {
        _ = &flags;
    }

    return flags;
}

test "bitters game_fixes isolates flags by executable basename" {
    setActiveExecutable("C:\\Games\\9 Kings\\9Kings.exe");
    try std.testing.expectEqualStrings("9Kings.exe", activeExecutable());
    const f = activeFlags();
    try std.testing.expect(!f.force_strict_sync);
    try std.testing.expect(!f.prefer_mailbox_present);

    const other = resolveFixesForExecutable("OtherTitle.exe");
    try std.testing.expect(!other.force_strict_sync);
}
