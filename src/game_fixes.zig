// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Bitters 3-Tier Layered Graphics Router (`Game -> Engine -> Core`).
//
// Architecture:
// - Tier 1 (Universal Core): Standard DXGI/D3D/SPIR-V/Vulkan implementations with
//   concrete `CorePolicy` defaults and zero game-specific branches.
// - Tier 2 (Engine Modules): Shared engine policies & hooks under `engines/*.zig`
//   (Unity, UE4, UE5, SDL2/LOVE2D, Generic) composed over Core via `PolicyOverrides`.
// - Tier 3 (Per-Game Modules): Isolated files under `games/g<appid>_<slug>.zig`
//   composed over their Engine module via `PolicyOverrides` and routed `GameHooks`.
//   Only the active title's chain is bound at DllMain attach, guaranteeing zero
//   cross-game interference or regressions.

const std = @import("std");
const builtin = @import("builtin");
pub const games = @import("games/registry.zig");
pub const engines = @import("engines/registry.zig");
pub const GameStatus = games.types.GameStatus;
pub const EngineKind = games.types.EngineKind;
pub const SwapChainCreateHookInfo = games.types.SwapChainCreateHookInfo;
pub const PresentHookInfo = games.types.PresentHookInfo;
pub const PresentFrameHookInfo = games.types.PresentFrameHookInfo;
pub const DrawHookInfo = games.types.DrawHookInfo;
pub const ClearHookInfo = games.types.ClearHookInfo;
pub const DispatchHookInfo = games.types.DispatchHookInfo;
pub const GameHooks = games.types.GameHooks;
pub const CorePolicy = games.types.CorePolicy;
pub const PolicyOverrides = games.types.PolicyOverrides;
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
var g_resolved_policy: CorePolicy = .{};
var g_active_hooks: GameHooks = .{};

fn composeHooks(engine_hooks: GameHooks, game_hooks: GameHooks) GameHooks {
    return .{
        .on_init = game_hooks.on_init orelse engine_hooks.on_init,
        .on_swapchain_create = game_hooks.on_swapchain_create orelse engine_hooks.on_swapchain_create,
        .on_present = game_hooks.on_present orelse engine_hooks.on_present,
        .on_present_frame = game_hooks.on_present_frame orelse engine_hooks.on_present_frame,
        .on_create_shader = game_hooks.on_create_shader orelse engine_hooks.on_create_shader,
        .on_draw = game_hooks.on_draw orelse engine_hooks.on_draw,
        .on_clear = game_hooks.on_clear orelse engine_hooks.on_clear,
        .on_dispatch = game_hooks.on_dispatch orelse engine_hooks.on_dispatch,
    };
}

/// Resolves effective graphics policy strictly bottom-up:
///   CorePolicy.defaults |> EngineProfile.overrides |> GameProfile.overrides
pub fn resolvePolicy(engine_prof: EngineProfile, game_prof: GameProfile) CorePolicy {
    const base = CorePolicy{};
    return base.apply(engine_prof.overrides).apply(game_prof.overrides);
}

pub fn initFromProcess() void {
    if (builtin.os.tag != .windows or g_initialized) return;
    g_initialized = true;

    var app_buf: [64]u8 = @splat(0);
    var app_len: usize = 0;
    const app_vars = [_][*:0]const u8{ "SHOCHU_APPID", "STEAM_COMPAT_APP_ID", "SteamAppId" };
    for (app_vars) |vname| {
        const n = k32.GetEnvironmentVariableA(vname, &app_buf, app_buf.len);
        if (n > 0 and n < app_buf.len) {
            app_len = n;
            break;
        }
    }

    var eng_buf: [64]u8 = @splat(0);
    const eng_n = k32.GetEnvironmentVariableA("SHOCHU_ENGINE", &eng_buf, eng_buf.len);
    const eng_slice: []const u8 = if (eng_n > 0 and eng_n < eng_buf.len) eng_buf[0..eng_n] else "";

    var exe_buf: [512]u8 = @splat(0);
    const exe_n = k32.GetModuleFileNameA(null, &exe_buf, exe_buf.len);
    const exe_slice: []const u8 = if (exe_n > 0 and exe_n < exe_buf.len) exe_buf[0..exe_n] else "";

    setActiveProcessWithEngine(app_buf[0..app_len], exe_slice, eng_slice);
}

pub fn bindProfile(profile: GameProfile, exe_basename: []const u8) void {
    g_active_profile = profile;
    g_active_engine = engines.resolve(profile.engine);
    g_resolved_policy = resolvePolicy(g_active_engine, profile);
    g_active_hooks = composeHooks(g_active_engine.hooks, profile.hooks);
    if (g_active_engine.hooks.on_init) |eng_init| eng_init(exe_basename);
    if (profile.hooks.on_init) |game_init| game_init(exe_basename);
}

pub fn setActiveProcessWithEngine(appid: []const u8, path_or_name: []const u8, engine_hint: []const u8) void {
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

    var prof = games.resolve(g_active_appid_buf[0..an], g_active_exe_buf[0..n]);
    if (prof.name.len == 0 and engine_hint.len > 0) {
        prof.engine = engines.parseSlug(engine_hint);
    }
    bindProfile(prof, g_active_exe_buf[0..n]);
}

pub fn setActiveProcess(appid: []const u8, path_or_name: []const u8) void {
    setActiveProcessWithEngine(appid, path_or_name, "");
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

pub fn activePolicy() CorePolicy {
    return g_resolved_policy;
}

pub fn activeFlags() CorePolicy {
    return g_resolved_policy;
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

pub fn onPresentFrame(info: *PresentFrameHookInfo) void {
    if (g_active_engine.hooks.on_present_frame) |eng_fn| eng_fn(info);
    if (g_active_profile.hooks.on_present_frame) |game_fn| game_fn(info);
}

pub fn onCreateShader(stage: u8, bytecode_len: usize) void {
    if (g_active_engine.hooks.on_create_shader) |eng_fn| eng_fn(stage, bytecode_len);
    if (g_active_profile.hooks.on_create_shader) |game_fn| game_fn(stage, bytecode_len);
}

pub fn onDraw(info: *DrawHookInfo) void {
    if (g_active_engine.hooks.on_draw) |eng_fn| eng_fn(info);
    if (g_active_profile.hooks.on_draw) |game_fn| game_fn(info);
}

pub fn onClear(info: *ClearHookInfo) void {
    if (g_active_engine.hooks.on_clear) |eng_fn| eng_fn(info);
    if (g_active_profile.hooks.on_clear) |game_fn| game_fn(info);
}

pub fn onDispatch(info: *DispatchHookInfo) void {
    if (g_active_engine.hooks.on_dispatch) |eng_fn| eng_fn(info);
    if (g_active_profile.hooks.on_dispatch) |game_fn| game_fn(info);
}

pub fn resolveFixesForExecutable(exe_basename: []const u8) CorePolicy {
    const prof = games.resolve("", exe_basename);
    return resolvePolicy(engines.resolve(prof.engine), prof);
}

fn testForceUnlockedPresent(info: *PresentHookInfo) void {
    info.sync_interval = 0;
}

test "bitters game_fixes enforces Core -> Engine -> Game policy inheritance and zero bleed" {
    setActiveExecutable("C:\\Games\\9 Kings\\9Kings.exe");
    try std.testing.expectEqualStrings("9Kings.exe", activeExecutable());
    try std.testing.expectEqualStrings("9 Kings", activeProfile().name);
    try std.testing.expectEqual(EngineKind.unity, activeProfile().engine);
    try std.testing.expectEqualStrings("Unity", activeEngine().name);
    try std.testing.expectEqual(GameStatus.playable, activeProfile().status);
    try std.testing.expect(activePolicy().scale_to_surface_extent);

    setActiveProcess("548430", "C:\\Games\\DRG\\FSD.exe");
    try std.testing.expectEqualStrings("Deep Rock Galactic", activeProfile().name);
    try std.testing.expectEqual(EngineKind.ue4, activeProfile().engine);
    try std.testing.expect(activePolicy().enable_geometry_shaders);

    // Unregistered title with SHOCHU_ENGINE=ue4 inherits Tier 2 UE4 engine policy cleanly
    setActiveProcessWithEngine("1304930", "TOTClient-Win64-Shipping.exe", "ue4");
    try std.testing.expectEqual(EngineKind.ue4, activeEngine().kind);
    try std.testing.expectEqualStrings("Unreal Engine 4", activeEngine().name);

    // Explicit Tier 3 override beats Tier 2 Engine without leaking into other games
    bindProfile(.{
        .appid = "9999998",
        .name = "SyntheticHookTitle",
        .engine = .ue4,
        .overrides = .{ .frames_in_flight = 1, .enable_geometry_shaders = false },
        .hooks = .{ .on_present = testForceUnlockedPresent },
    }, "Synthetic.exe");
    try std.testing.expectEqual(@as(u8, 1), activePolicy().frames_in_flight);
    try std.testing.expect(!activePolicy().enable_geometry_shaders);
    var pinfo = PresentHookInfo{ .sync_interval = 1, .flags = 0, .backbuffer_w = 1920, .backbuffer_h = 1080, .surface_w = 1920, .surface_h = 1080 };
    onPresent(&pinfo);
    try std.testing.expectEqual(@as(u32, 0), pinfo.sync_interval);

    setActiveExecutable("9Kings.exe");
    try std.testing.expectEqual(@as(u8, 2), activePolicy().frames_in_flight);
    try std.testing.expect(activePolicy().enable_geometry_shaders);
    pinfo.sync_interval = 1;
    onPresent(&pinfo);
    try std.testing.expectEqual(@as(u32, 1), pinfo.sync_interval);

    const other = games.resolve("9999999", "OtherTitle.exe");
    try std.testing.expectEqualStrings("", other.name);
    try std.testing.expectEqual(EngineKind.generic, other.engine);
}
