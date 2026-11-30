// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Bitters Per-Game Compatibility Fix Registry (game_fixes.zig).
//
// Architecture rule:
// - Universal DXGI / D3D8 / D3D9 / D3D10 / D3D11 / SPIR-V / Vulkan ABI fixes
//   belong in their respective core subsystems so every title benefits.
// - Per-game graphics profiles live in isolated files under `games/g<appid>_<slug>.zig`
//   and are registered in `games/registry.zig`, matched by `PISCO_APPID` / `SteamAppId`
//   first and executable basename second, initialized automatically on DllMain attach.

const std = @import("std");
const builtin = @import("builtin");
pub const games = @import("games/registry.zig");
pub const GameStatus = games.types.GameStatus;
pub const GameFixFlags = games.types.GameFixFlags;
pub const GameProfile = games.types.GameProfile;

const win_cc: std.builtin.CallingConvention = if (builtin.cpu.arch == .x86_64)
    .{ .x86_64_win = .{} }
else if (builtin.cpu.arch == .x86)
    .{ .x86_stdcall = .{} }
else
    .c;

const k32 = if (builtin.os.tag == .windows) struct {
    extern "kernel32" fn GetEnvironmentVariableA(name: [*:0]const u8, buf: ?[*]u8, size: u32) callconv(win_cc) u32;
    extern "kernel32" fn GetModuleFileNameA(hModule: ?*anyopaque, lpFilename: [*]u8, nSize: u32) callconv(win_cc) u32;
} else struct {};

var g_initialized: bool = false;
var g_active_exe_buf: [256]u8 = @splat(0);
var g_active_exe_len: usize = 0;
var g_active_appid_buf: [64]u8 = @splat(0);
var g_active_appid_len: usize = 0;
var g_active_profile: GameProfile = .{};

pub fn initFromProcess() void {
    if (builtin.os.tag != .windows or g_initialized) return;
    g_initialized = true;

    var app_buf: [64]u8 = @splat(0);
    var app_len: usize = 0;
    const app_vars = [_][*:0]const u8{ "PISCO_APPID", "STEAM_COMPAT_APP_ID", "SteamAppId" };
    for (app_vars) |vname| {
        const n = k32.GetEnvironmentVariableA(vname, &app_buf, app_buf.len);
        if (n > 0 and n < app_buf.len) {
            app_len = n;
            break;
        }
    }

    var exe_buf: [512]u8 = @splat(0);
    const exe_n = k32.GetModuleFileNameA(null, &exe_buf, exe_buf.len);
    const exe_slice: []const u8 = if (exe_n > 0 and exe_n < exe_buf.len) exe_buf[0..exe_n] else "";

    setActiveProcess(app_buf[0..app_len], exe_slice);
}

pub fn setActiveProcess(appid: []const u8, path_or_name: []const u8) void {
    const base = if (std.mem.lastIndexOfAny(u8, path_or_name, "/\\")) |sep|
        path_or_name[sep + 1 ..]
    else
        path_or_name;
    const n = @min(base.len, g_active_exe_buf.len - 1);
    if (n > 0) @memcpy(g_active_exe_buf[0..n], base[0..n]);
    g_active_exe_buf[n] = 0;
    g_active_exe_len = n;

    const an = @min(appid.len, g_active_appid_buf.len - 1);
    if (an > 0) @memcpy(g_active_appid_buf[0..an], appid[0..an]);
    g_active_appid_buf[an] = 0;
    g_active_appid_len = an;

    g_active_profile = games.resolve(g_active_appid_buf[0..an], g_active_exe_buf[0..n]);
}

pub fn setActiveExecutable(path_or_name: []const u8) void {
    setActiveProcess("", path_or_name);
}

pub fn activeExecutable() []const u8 {
    return g_active_exe_buf[0..g_active_exe_len];
}

pub fn activeAppId() []const u8 {
    return g_active_appid_buf[0..g_active_appid_len];
}

pub fn activeProfile() GameProfile {
    return g_active_profile;
}

pub fn activeFlags() GameFixFlags {
    return g_active_profile.flags;
}

pub fn resolveFixesForExecutable(exe_basename: []const u8) GameFixFlags {
    return games.resolve("", exe_basename).flags;
}

test "bitters game_fixes isolates profiles by AppID and executable basename" {
    setActiveExecutable("C:\\Games\\9 Kings\\9Kings.exe");
    try std.testing.expectEqualStrings("9Kings.exe", activeExecutable());
    try std.testing.expectEqualStrings("9 Kings", activeProfile().name);
    try std.testing.expectEqual(GameStatus.playable, activeProfile().status);
    try std.testing.expect(!activeFlags().force_strict_sync);
    try std.testing.expect(!activeFlags().prefer_mailbox_present);
    try std.testing.expect(activeFlags().scale_to_surface_extent);

    setActiveProcess("548430", "C:\\Games\\DRG\\FSD.exe");
    try std.testing.expectEqualStrings("Deep Rock Galactic", activeProfile().name);

    const other = games.resolve("9999999", "OtherTitle.exe");
    try std.testing.expectEqualStrings("", other.name);
    try std.testing.expect(!other.flags.force_strict_sync);
}
