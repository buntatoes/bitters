// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Zig ABI bridge over the pure-H 3-tier layered compatibility router
// (`src/game_fixes.hln`, `src/engines/*.hln`, `src/games/*.hln`).

const std = @import("std");
const builtin = @import("builtin");
const gfh = @import("game_fixes_h");
const root_self = @This();

pub const GameStatus = enum(u8) {
    playable = 0,
    conditions = 1,
    in_progress = 2,
    planned = 3,
    broken = 4,
};

pub const EngineKind = enum(u8) {
    generic = 0,
    unity = 1,
    ue4 = 2,
    ue5 = 3,
    sdl_love = 4,
    source = 5,
    custom = 6,
};

pub const SwapChainCreateHookInfo = struct {
    width: u32,
    height: u32,
    sync_interval: u32,
    allow_tearing: bool,
    scale_to_surface_extent: bool,
};

pub const PresentHookInfo = struct {
    sync_interval: u32,
    flags: u32,
    backbuffer_w: u32,
    backbuffer_h: u32,
    surface_w: u32,
    surface_h: u32,
};

pub const PresentFrameHookInfo = struct {
    present_index: u64 = 0,
    frame_draws: u64 = 0,
    gpu_opaque: ?*anyopaque = null,
    backbuffer_opaque: ?*anyopaque = null,
};

pub const DrawHookInfo = struct {
    indexed: bool = false,
    count: u32 = 0,
    instance_count: u32 = 1,
    start: u32 = 0,
    base_vertex: i32 = 0,
    rtv_count: u32 = 0,
    has_dsv: bool = false,
    has_ps: bool = false,
    has_gs: bool = false,
    is_indirect: bool = false,
    om_uav_mask: u8 = 0,
    ps_srv_mask: u32 = 0,
    rt0_width: u32 = 0,
    rt0_height: u32 = 0,
    rt0_depth: u32 = 1,
    rt0_format: u32 = 0,
    rt0_mip: u32 = 0,
    rt0_is_3d: bool = false,
    dsv_width: u32 = 0,
    dsv_height: u32 = 0,
    dsv_format: u32 = 0,
    skip_draw: bool = false,
    ctx_opaque: ?*anyopaque = null,
    rtv_texs_opaque: ?*const anyopaque = null,
    rtv_tex3ds_opaque: ?*const anyopaque = null,
    dsv_tex_opaque: ?*anyopaque = null,
    vs_opaque: ?*anyopaque = null,
    ps_opaque: ?*anyopaque = null,
    draw_state_opaque: ?*const anyopaque = null,
};

pub const ClearHookInfo = struct {
    is_depth: bool = false,
    width: u32 = 0,
    height: u32 = 0,
    format: u32 = 0,
    flags: u32 = 0,
    rgba: [4]f32 = .{ 0, 0, 0, 0 },
    depth: f32 = 1.0,
    stencil: u8 = 0,
};

pub const DispatchHookInfo = struct {
    x: u32 = 1,
    y: u32 = 1,
    z: u32 = 1,
    is_indirect: bool = false,
    srv_mask: u32 = 0,
    uav_mask: u8 = 0,
    cs_bytecode_len: usize = 0,
    uavs_opaque: ?*const anyopaque = null,
};

pub const GameHooks = struct {
    on_init: ?*const fn (exe_basename: []const u8) void = null,
    on_swapchain_create: ?*const fn (info: *SwapChainCreateHookInfo) void = null,
    on_present: ?*const fn (info: *PresentHookInfo) void = null,
    on_present_frame: ?*const fn (info: *PresentFrameHookInfo) void = null,
    on_create_shader: ?*const fn (stage: u8, bytecode_len: usize) void = null,
    on_draw: ?*const fn (info: *DrawHookInfo) void = null,
    on_clear: ?*const fn (info: *ClearHookInfo) void = null,
    on_dispatch: ?*const fn (info: *DispatchHookInfo) void = null,
};

pub const PolicyOverrides = struct {
    force_strict_sync: ?bool = null,
    prefer_mailbox_present: ?bool = null,
    enable_d3d11_queries: ?bool = null,
    scale_to_surface_extent: ?bool = null,
    direct_dynamic_map: ?bool = null,
    dedup_pass_state: ?bool = null,
    frames_in_flight: ?u8 = null,
    enable_geometry_shaders: ?bool = null,
    enable_reflected_descriptors: ?bool = null,
    enable_depth_only_null_ps: ?bool = null,
    enable_trace_frame_dump: ?bool = null,
};

pub const CorePolicy = struct {
    force_strict_sync: bool = false,
    prefer_mailbox_present: bool = false,
    enable_d3d11_queries: bool = true,
    scale_to_surface_extent: bool = true,
    direct_dynamic_map: bool = true,
    dedup_pass_state: bool = true,
    frames_in_flight: u8 = 2,
    enable_geometry_shaders: bool = true,
    enable_reflected_descriptors: bool = true,
    enable_depth_only_null_ps: bool = true,
    enable_trace_frame_dump: bool = false,

    pub fn apply(self: CorePolicy, ov: PolicyOverrides) CorePolicy {
        return fromCCorePolicy(gfh.game_fixes_h__types__core_policy_apply(toCCorePolicy(self), toCOverrides(ov)));
    }
};

pub const GameFixFlags = CorePolicy;

pub const EngineProfile = struct {
    kind: EngineKind = .generic,
    name: []const u8 = "Generic",
    overrides: PolicyOverrides = .{},
    hooks: GameHooks = .{},
};

pub const GameProfile = struct {
    appid: []const u8 = "",
    name: []const u8 = "",
    engine: EngineKind = .generic,
    status: GameStatus = .in_progress,
    executables: []const []const u8 = &.{},
    overrides: PolicyOverrides = .{},
    hooks: GameHooks = .{},
};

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

var g_zig_hooks: GameHooks = .{};

inline fn slicePtr(s: []const u8) [*c]u8 {
    return if (s.len == 0) null else @constCast(s.ptr);
}

inline fn cSlice(ptr: [*c]u8, len: usize) []const u8 {
    if (len == 0) return "";
    const opt: ?[*]const u8 = ptr;
    if (opt) |p| return p[0..len];
    return "";
}

inline fn boolOvToC(v: ?bool) u8 {
    if (v) |b| return if (b) gfh.G_types__ov_true else gfh.G_types__ov_false;
    return gfh.G_types__ov_inherit;
}

inline fn boolOvFromC(v: u8) ?bool {
    if (v == gfh.G_types__ov_false) return false;
    if (v == gfh.G_types__ov_true) return true;
    return null;
}

inline fn toCOverrides(ov: PolicyOverrides) gfh.types__PolicyOverrides {
    return .{
        .force_strict_sync = boolOvToC(ov.force_strict_sync),
        .prefer_mailbox_present = boolOvToC(ov.prefer_mailbox_present),
        .enable_d3d11_queries = boolOvToC(ov.enable_d3d11_queries),
        .scale_to_surface_extent = boolOvToC(ov.scale_to_surface_extent),
        .direct_dynamic_map = boolOvToC(ov.direct_dynamic_map),
        .dedup_pass_state = boolOvToC(ov.dedup_pass_state),
        .frames_in_flight = ov.frames_in_flight orelse gfh.G_types__ov_u8_inherit,
        .enable_geometry_shaders = boolOvToC(ov.enable_geometry_shaders),
        .enable_reflected_descriptors = boolOvToC(ov.enable_reflected_descriptors),
        .enable_depth_only_null_ps = boolOvToC(ov.enable_depth_only_null_ps),
        .enable_trace_frame_dump = boolOvToC(ov.enable_trace_frame_dump),
    };
}

inline fn fromCOverrides(ov: gfh.types__PolicyOverrides) PolicyOverrides {
    return .{
        .force_strict_sync = boolOvFromC(ov.force_strict_sync),
        .prefer_mailbox_present = boolOvFromC(ov.prefer_mailbox_present),
        .enable_d3d11_queries = boolOvFromC(ov.enable_d3d11_queries),
        .scale_to_surface_extent = boolOvFromC(ov.scale_to_surface_extent),
        .direct_dynamic_map = boolOvFromC(ov.direct_dynamic_map),
        .dedup_pass_state = boolOvFromC(ov.dedup_pass_state),
        .frames_in_flight = if (ov.frames_in_flight != gfh.G_types__ov_u8_inherit) ov.frames_in_flight else null,
        .enable_geometry_shaders = boolOvFromC(ov.enable_geometry_shaders),
        .enable_reflected_descriptors = boolOvFromC(ov.enable_reflected_descriptors),
        .enable_depth_only_null_ps = boolOvFromC(ov.enable_depth_only_null_ps),
        .enable_trace_frame_dump = boolOvFromC(ov.enable_trace_frame_dump),
    };
}

inline fn toCCorePolicy(p: CorePolicy) gfh.types__CorePolicy {
    return .{
        .force_strict_sync = p.force_strict_sync,
        .prefer_mailbox_present = p.prefer_mailbox_present,
        .enable_d3d11_queries = p.enable_d3d11_queries,
        .scale_to_surface_extent = p.scale_to_surface_extent,
        .direct_dynamic_map = p.direct_dynamic_map,
        .dedup_pass_state = p.dedup_pass_state,
        .frames_in_flight = p.frames_in_flight,
        .enable_geometry_shaders = p.enable_geometry_shaders,
        .enable_reflected_descriptors = p.enable_reflected_descriptors,
        .enable_depth_only_null_ps = p.enable_depth_only_null_ps,
        .enable_trace_frame_dump = p.enable_trace_frame_dump,
    };
}

inline fn fromCCorePolicy(p: gfh.types__CorePolicy) CorePolicy {
    return .{
        .force_strict_sync = p.force_strict_sync,
        .prefer_mailbox_present = p.prefer_mailbox_present,
        .enable_d3d11_queries = p.enable_d3d11_queries,
        .scale_to_surface_extent = p.scale_to_surface_extent,
        .direct_dynamic_map = p.direct_dynamic_map,
        .dedup_pass_state = p.dedup_pass_state,
        .frames_in_flight = p.frames_in_flight,
        .enable_geometry_shaders = p.enable_geometry_shaders,
        .enable_reflected_descriptors = p.enable_reflected_descriptors,
        .enable_depth_only_null_ps = p.enable_depth_only_null_ps,
        .enable_trace_frame_dump = p.enable_trace_frame_dump,
    };
}

inline fn toCEngineProfile(e: EngineProfile) gfh.types__EngineProfile {
    return .{
        .kind = @intFromEnum(e.kind),
        .name_ptr = slicePtr(e.name),
        .name_len = e.name.len,
        .overrides = toCOverrides(e.overrides),
        .hooks = gfh.game_fixes_h__types__empty_hooks(),
    };
}

inline fn fromCEngineProfile(e: gfh.types__EngineProfile) EngineProfile {
    return .{
        .kind = @enumFromInt(e.kind),
        .name = cSlice(e.name_ptr, e.name_len),
        .overrides = fromCOverrides(e.overrides),
        .hooks = .{},
    };
}

inline fn toCGameProfile(p: GameProfile) gfh.types__GameProfile {
    return .{
        .appid_ptr = slicePtr(p.appid),
        .appid_len = p.appid.len,
        .name_ptr = slicePtr(p.name),
        .name_len = p.name.len,
        .engine = @intFromEnum(p.engine),
        .status = @intFromEnum(p.status),
        .exe0_ptr = if (p.executables.len > 0) slicePtr(p.executables[0]) else null,
        .exe0_len = if (p.executables.len > 0) p.executables[0].len else 0,
        .exe1_ptr = if (p.executables.len > 1) slicePtr(p.executables[1]) else null,
        .exe1_len = if (p.executables.len > 1) p.executables[1].len else 0,
        .exe2_ptr = if (p.executables.len > 2) slicePtr(p.executables[2]) else null,
        .exe2_len = if (p.executables.len > 2) p.executables[2].len else 0,
        .exe3_ptr = if (p.executables.len > 3) slicePtr(p.executables[3]) else null,
        .exe3_len = if (p.executables.len > 3) p.executables[3].len else 0,
        .exe_count = @intCast(@min(p.executables.len, 4)),
        .overrides = toCOverrides(p.overrides),
        .hooks = gfh.game_fixes_h__types__empty_hooks(),
    };
}

inline fn fromCGameProfile(p: gfh.types__GameProfile) GameProfile {
    return .{
        .appid = cSlice(p.appid_ptr, p.appid_len),
        .name = cSlice(p.name_ptr, p.name_len),
        .engine = @enumFromInt(p.engine),
        .status = @enumFromInt(p.status),
        .executables = &.{},
        .overrides = fromCOverrides(p.overrides),
        .hooks = .{},
    };
}

fn hHookSwapChainCreateBridge(info: *SwapChainCreateHookInfo) void {
    onSwapChainCreate(info);
}

fn hHookPresentBridge(info: *PresentHookInfo) void {
    onPresent(info);
}

fn hHookPresentFrameBridge(info: *PresentFrameHookInfo) void {
    onPresentFrame(info);
}

fn hHookCreateShaderBridge(stage: u8, bytecode_len: usize) void {
    onCreateShader(stage, bytecode_len);
}

fn hHookDrawBridge(info: *DrawHookInfo) void {
    onDraw(info);
}

fn hHookClearBridge(info: *ClearHookInfo) void {
    onClear(info);
}

fn hHookDispatchBridge(info: *DispatchHookInfo) void {
    onDispatch(info);
}

pub const games = struct {
    pub const types = struct {
        pub const GameStatus = root_self.GameStatus;
        pub const EngineKind = root_self.EngineKind;
        pub const SwapChainCreateHookInfo = root_self.SwapChainCreateHookInfo;
        pub const PresentHookInfo = root_self.PresentHookInfo;
        pub const PresentFrameHookInfo = root_self.PresentFrameHookInfo;
        pub const DrawHookInfo = root_self.DrawHookInfo;
        pub const ClearHookInfo = root_self.ClearHookInfo;
        pub const DispatchHookInfo = root_self.DispatchHookInfo;
        pub const GameHooks = root_self.GameHooks;
        pub const CorePolicy = root_self.CorePolicy;
        pub const PolicyOverrides = root_self.PolicyOverrides;
        pub const EngineProfile = root_self.EngineProfile;
        pub const GameFixFlags = root_self.GameFixFlags;
        pub const GameProfile = root_self.GameProfile;
    };

    pub fn resolve(appid: []const u8, exe_basename: []const u8) GameProfile {
        return fromCGameProfile(gfh.game_fixes_h__resolve_game_profile(
            slicePtr(appid),
            appid.len,
            slicePtr(exe_basename),
            exe_basename.len,
        ));
    }
};

pub const engines = struct {
    pub fn resolve(kind: EngineKind) EngineProfile {
        return fromCEngineProfile(gfh.game_fixes_h__resolve_engine_profile(@intFromEnum(kind)));
    }

    pub fn parseSlug(slug: []const u8) EngineKind {
        return @enumFromInt(gfh.game_fixes_h__parse_engine_slug(slicePtr(slug), slug.len));
    }
};

pub fn resolvePolicy(engine_prof: EngineProfile, game_prof: GameProfile) CorePolicy {
    return fromCCorePolicy(gfh.game_fixes_h__resolve_policy(
        toCEngineProfile(engine_prof),
        toCGameProfile(game_prof),
    ));
}

pub fn initFromProcess() void {
    if (builtin.os.tag != .windows or gfh.game_fixes_h__is_initialized()) return;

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

    g_zig_hooks = .{};
    gfh.game_fixes_h__init_once_with_env(
        slicePtr(app_buf[0..app_len]),
        app_len,
        slicePtr(exe_slice),
        exe_slice.len,
        slicePtr(eng_slice),
        eng_slice.len,
    );
}

pub fn bindProfile(profile: GameProfile, exe_basename: []const u8) void {
    g_zig_hooks = profile.hooks;
    gfh.game_fixes_h__bind_profile(toCGameProfile(profile), slicePtr(exe_basename), exe_basename.len);
    if (profile.hooks.on_init) |game_init| game_init(exe_basename);
}

pub fn setActiveProcessWithEngine(appid: []const u8, path_or_name: []const u8, engine_hint: []const u8) void {
    g_zig_hooks = .{};
    gfh.game_fixes_h__set_active_process_with_engine(
        slicePtr(appid),
        appid.len,
        slicePtr(path_or_name),
        path_or_name.len,
        slicePtr(engine_hint),
        engine_hint.len,
    );
}

pub fn setActiveProcess(appid: []const u8, path_or_name: []const u8) void {
    setActiveProcessWithEngine(appid, path_or_name, "");
}

pub fn setActiveExecutable(path_or_name: []const u8) void {
    setActiveProcess("", path_or_name);
}

pub fn activeExecutable() []const u8 {
    return cSlice(gfh.game_fixes_h__active_executable_ptr(), gfh.game_fixes_h__active_executable_len());
}

pub fn activeAppId() []const u8 {
    return cSlice(gfh.game_fixes_h__active_appid_ptr(), gfh.game_fixes_h__active_appid_len());
}

pub fn activeProfile() GameProfile {
    var prof = fromCGameProfile(gfh.game_fixes_h__active_profile());
    prof.hooks = g_zig_hooks;
    return prof;
}

pub fn activeEngine() EngineProfile {
    return fromCEngineProfile(gfh.game_fixes_h__active_engine());
}

pub fn activePolicy() CorePolicy {
    return fromCCorePolicy(gfh.game_fixes_h__active_policy());
}

pub fn activeFlags() CorePolicy {
    return activePolicy();
}

pub fn activeHooks() GameHooks {
    const h = gfh.game_fixes_h__active_hooks();
    return .{
        .on_init = g_zig_hooks.on_init,
        .on_swapchain_create = g_zig_hooks.on_swapchain_create orelse if (h.on_swapchain_create != null) hHookSwapChainCreateBridge else null,
        .on_present = g_zig_hooks.on_present orelse if (h.on_present != null) hHookPresentBridge else null,
        .on_present_frame = g_zig_hooks.on_present_frame orelse if (h.on_present_frame != null) hHookPresentFrameBridge else null,
        .on_create_shader = g_zig_hooks.on_create_shader orelse if (h.on_create_shader != null) hHookCreateShaderBridge else null,
        .on_draw = g_zig_hooks.on_draw orelse if (h.on_draw != null) hHookDrawBridge else null,
        .on_clear = g_zig_hooks.on_clear orelse if (h.on_clear != null) hHookClearBridge else null,
        .on_dispatch = g_zig_hooks.on_dispatch orelse if (h.on_dispatch != null) hHookDispatchBridge else null,
    };
}

pub fn onSwapChainCreate(info: *SwapChainCreateHookInfo) void {
    var c_info = gfh.types__SwapChainCreateHookInfo{
        .width = info.width,
        .height = info.height,
        .sync_interval = info.sync_interval,
        .allow_tearing = info.allow_tearing,
        .scale_to_surface_extent = info.scale_to_surface_extent,
    };
    gfh.game_fixes_h__on_swapchain_create(&c_info);
    info.width = c_info.width;
    info.height = c_info.height;
    info.sync_interval = c_info.sync_interval;
    info.allow_tearing = c_info.allow_tearing;
    info.scale_to_surface_extent = c_info.scale_to_surface_extent;
    if (g_zig_hooks.on_swapchain_create) |game_fn| game_fn(info);
}

pub fn onPresent(info: *PresentHookInfo) void {
    var c_info = gfh.types__PresentHookInfo{
        .sync_interval = info.sync_interval,
        .flags = info.flags,
        .backbuffer_w = info.backbuffer_w,
        .backbuffer_h = info.backbuffer_h,
        .surface_w = info.surface_w,
        .surface_h = info.surface_h,
    };
    gfh.game_fixes_h__on_present(&c_info);
    info.sync_interval = c_info.sync_interval;
    info.flags = c_info.flags;
    info.backbuffer_w = c_info.backbuffer_w;
    info.backbuffer_h = c_info.backbuffer_h;
    info.surface_w = c_info.surface_w;
    info.surface_h = c_info.surface_h;
    if (g_zig_hooks.on_present) |game_fn| game_fn(info);
}

pub fn onPresentFrame(info: *PresentFrameHookInfo) void {
    var c_info = gfh.types__PresentFrameHookInfo{
        .present_index = info.present_index,
        .frame_draws = info.frame_draws,
        .gpu_opaque = info.gpu_opaque,
        .backbuffer_opaque = info.backbuffer_opaque,
    };
    gfh.game_fixes_h__on_present_frame(&c_info);
    if (g_zig_hooks.on_present_frame) |game_fn| game_fn(info);
}

pub fn onCreateShader(stage: u8, bytecode_len: usize) void {
    gfh.game_fixes_h__on_create_shader(stage, bytecode_len);
    if (g_zig_hooks.on_create_shader) |game_fn| game_fn(stage, bytecode_len);
}

pub fn onDraw(info: *DrawHookInfo) void {
    var c_info = gfh.types__DrawHookInfo{
        .indexed = info.indexed,
        .count = info.count,
        .instance_count = info.instance_count,
        .start = info.start,
        .base_vertex = info.base_vertex,
        .rtv_count = info.rtv_count,
        .has_dsv = info.has_dsv,
        .has_ps = info.has_ps,
        .has_gs = info.has_gs,
        .is_indirect = info.is_indirect,
        .om_uav_mask = info.om_uav_mask,
        .ps_srv_mask = info.ps_srv_mask,
        .rt0_width = info.rt0_width,
        .rt0_height = info.rt0_height,
        .rt0_depth = info.rt0_depth,
        .rt0_format = info.rt0_format,
        .rt0_mip = info.rt0_mip,
        .rt0_is_3d = info.rt0_is_3d,
        .dsv_width = info.dsv_width,
        .dsv_height = info.dsv_height,
        .dsv_format = info.dsv_format,
        .skip_draw = info.skip_draw,
        .ctx_opaque = info.ctx_opaque,
        .rtv_texs_opaque = if (info.rtv_texs_opaque) |p| @constCast(p) else null,
        .rtv_tex3ds_opaque = if (info.rtv_tex3ds_opaque) |p| @constCast(p) else null,
        .dsv_tex_opaque = info.dsv_tex_opaque,
        .vs_opaque = info.vs_opaque,
        .ps_opaque = info.ps_opaque,
        .draw_state_opaque = if (info.draw_state_opaque) |p| @constCast(p) else null,
    };
    gfh.game_fixes_h__on_draw(&c_info);
    info.skip_draw = c_info.skip_draw;
    if (g_zig_hooks.on_draw) |game_fn| game_fn(info);
}

pub fn onClear(info: *ClearHookInfo) void {
    var c_info = gfh.types__ClearHookInfo{
        .is_depth = info.is_depth,
        .width = info.width,
        .height = info.height,
        .format = info.format,
        .flags = info.flags,
        .rgba = info.rgba,
        .depth = info.depth,
        .stencil = info.stencil,
    };
    gfh.game_fixes_h__on_clear(&c_info);
    if (g_zig_hooks.on_clear) |game_fn| game_fn(info);
}

pub fn onDispatch(info: *DispatchHookInfo) void {
    var c_info = gfh.types__DispatchHookInfo{
        .x = info.x,
        .y = info.y,
        .z = info.z,
        .is_indirect = info.is_indirect,
        .srv_mask = info.srv_mask,
        .uav_mask = info.uav_mask,
        .cs_bytecode_len = info.cs_bytecode_len,
        .uavs_opaque = if (info.uavs_opaque) |p| @constCast(p) else null,
    };
    gfh.game_fixes_h__on_dispatch(&c_info);
    if (g_zig_hooks.on_dispatch) |game_fn| game_fn(info);
}

pub fn resolveFixesForExecutable(exe_basename: []const u8) CorePolicy {
    return fromCCorePolicy(gfh.game_fixes_h__resolve_fixes_for_executable(
        slicePtr(exe_basename),
        exe_basename.len,
    ));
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

    setActiveProcessWithEngine("1304930", "TOTClient-Win64-Shipping.exe", "ue4");
    try std.testing.expectEqual(EngineKind.ue4, activeEngine().kind);
    try std.testing.expectEqualStrings("Unreal Engine 4", activeEngine().name);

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
