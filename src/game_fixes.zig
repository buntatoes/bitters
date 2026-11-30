// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Bitters 3-Tier Per-Game & Engine Graphics Hook Registry (game_fixes.zig).
//
// Architecture:
// - Tier 1 (Universal Core): Standard DXGI/D3D/SPIR-V/Vulkan implementations
//   with zero game-specific branches.
// - Tier 2 (Engine Modules): Reusable engine hook bundles under `engines/*.zig`
//   (Unity, UE4, UE5) composed beneath per-game profiles.
// - Tier 3 (Per-Game Modules): Isolated files under `games/g<appid>_<slug>.zig`
//   wired directly into Core via optional `GameHooks` function pointers.
//   Only the single active game's hooks are bound at DllMain attach, so titles
//   cannot interfere with or regress each other.

const std = @import("std");
const builtin = @import("builtin");
pub const games = @import("games/registry.zig");
pub const engines = @import("engines/registry.zig");
pub const GameStatus = games.types.GameStatus;
pub const EngineKind = games.types.EngineKind;
pub const SwapChainCreateHookInfo = games.types.SwapChainCreateHookInfo;
pub const PresentHookInfo = games.types.PresentHookInfo;
pub const GameHooks = games.types.GameHooks;
pub const EngineProfile = games.types.EngineProfile;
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
var g_active_engine: EngineProfile = .{};
var g_active_hooks: GameHooks = .{};

fn composeHooks(engine_hooks: GameHooks, game_hooks: GameHooks) GameHooks {
    return .{
        .on_init = game_hooks.on_init orelse engine_hooks.on_init,
        .on_swapchain_create = game_hooks.on_swapchain_create orelse engine_hooks.on_swapchain_create,
        .on_present = game_hooks.on_present orelse engine_hooks.on_present,
        .on_create_shader = game_hooks.on_create_shader orelse engine_hooks.on_create_shader,
    };
}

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

pub fn bindProfile(profile: GameProfile, exe_basename: []const u8) void {
    g_active_profile = profile;
    g_active_engine = engines.resolve(profile.engine);
    g_active_hooks = composeHooks(g_active_engine.hooks, profile.hooks);
    if (g_active_hooks.on_init) |init_fn| {
        init_fn(exe_basename);
    }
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

    bindProfile(games.resolve(g_active_appid_buf[0..an], g_active_exe_buf[0..n]), g_active_exe_buf[0..n]);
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

pub fn activeEngine() EngineProfile {
    return g_active_engine;
}

pub fn activeFlags() GameFixFlags {
    return g_active_profile.flags;
}

pub fn activeHooks() GameHooks {
    return g_active_hooks;
}

pub fn onSwapChainCreate(info: *SwapChainCreateHookInfo) void {
    if (g_active_engine.hooks.on_swapchain_create) |eng_fn| eng_fn(info);
    if (g_active_profile.hooks.on_swapchain_create) |game_fn| game_fn(info);
}

pub fn onPresent(info: *PresentHookInfo) void {
    if (g_active_engine.hooks.on_present) |eng_fn| eng_fn(info);
    if (g_active_profile.hooks.on_present) |game_fn| game_fn(info);
}

pub fn onCreateShader(stage: u8, bytecode_len: usize) void {
    if (g_active_engine.hooks.on_create_shader) |eng_fn| eng_fn(stage, bytecode_len);
    if (g_active_profile.hooks.on_create_shader) |game_fn| game_fn(stage, bytecode_len);
}

pub fn resolveFixesForExecutable(exe_basename: []const u8) GameFixFlags {
    return games.resolve("", exe_basename).flags;
}

fn testForceUnlockedPresent(info: *PresentHookInfo) void {
    info.sync_interval = 0;
}

test "bitters game_fixes isolates profiles, engines, and direct core hooks with zero bleed" {
    setActiveExecutable("C:\\Games\\9 Kings\\9Kings.exe");
    try std.testing.expectEqualStrings("9Kings.exe", activeExecutable());
    try std.testing.expectEqualStrings("9 Kings", activeProfile().name);
    try std.testing.expectEqual(EngineKind.unity, activeProfile().engine);
    try std.testing.expectEqualStrings("Unity", activeEngine().name);
    try std.testing.expectEqual(GameStatus.playable, activeProfile().status);
    try std.testing.expect(activeFlags().scale_to_surface_extent);

    setActiveProcess("548430", "C:\\Games\\DRG\\FSD.exe");
    try std.testing.expectEqualStrings("Deep Rock Galactic", activeProfile().name);
    try std.testing.expectEqual(EngineKind.ue4, activeProfile().engine);

    // Bind synthetic profile with a direct core hook and verify zero cross-game bleed
    bindProfile(.{
        .appid = "9999998",
        .name = "SyntheticHookTitle",
        .engine = .ue4,
        .hooks = .{ .on_present = testForceUnlockedPresent },
    }, "Synthetic.exe");
    var pinfo = PresentHookInfo{ .sync_interval = 1, .flags = 0, .backbuffer_w = 1920, .backbuffer_h = 1080, .surface_w = 1920, .surface_h = 1080 };
    onPresent(&pinfo);
    try std.testing.expectEqual(@as(u32, 0), pinfo.sync_interval);

    setActiveExecutable("9Kings.exe");
    pinfo.sync_interval = 1;
    onPresent(&pinfo);
    try std.testing.expectEqual(@as(u32, 1), pinfo.sync_interval);

    const other = games.resolve("9999999", "OtherTitle.exe");
    try std.testing.expectEqualStrings("", other.name);
    try std.testing.expectEqual(EngineKind.generic, other.engine);
}
