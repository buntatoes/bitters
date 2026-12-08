// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Shared types for Bitters' 3-tier graphics compatibility architecture:
//   Tier 1: Universal Core (DXGI/D3D/SPIR-V/Vulkan)
//   Tier 2: Engine Modules (`engines/*.zig`)
//   Tier 3: Per-Game Modules (`games/g<appid>_<slug>.zig`) wired through the layered router

pub const GameStatus = enum {
    playable,
    conditions,
    in_progress,
    planned,
    broken,
};

pub const EngineKind = enum {
    generic,
    unity,
    ue4,
    ue5,
    sdl_love,
    source,
    custom,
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

/// Direct Core Hook VTable routed exclusively for the active game/engine at DllMain attach.
/// Every hook defaults to `null` (zero overhead, zero cross-game interference).
pub const GameHooks = struct {
    /// Called once when the active profile is bound during DllMain attach.
    on_init: ?*const fn (exe_basename: []const u8) void = null,
    /// Called right before creating/recreating the Vulkan swapchain.
    on_swapchain_create: ?*const fn (info: *SwapChainCreateHookInfo) void = null,
    /// Called at the start of IDXGISwapChain::Present (can adjust sync_interval or flags).
    on_present: ?*const fn (info: *PresentHookInfo) void = null,
    /// Called right before GPU swapchain presentation with active GPU/backbuffer handles.
    on_present_frame: ?*const fn (info: *PresentFrameHookInfo) void = null,
    /// Called when creating a D3D shader (stage: 0=VS,1=PS,2=CS,3=GS,4=HS,5=DS).
    on_create_shader: ?*const fn (stage: u8, bytecode_len: usize) void = null,
    /// Called before recording a D3D11 draw into Vulkan.
    on_draw: ?*const fn (info: *DrawHookInfo) void = null,
    /// Called when clearing an RTV or DSV.
    on_clear: ?*const fn (info: *ClearHookInfo) void = null,
    /// Called before recording a D3D11 compute dispatch.
    on_dispatch: ?*const fn (info: *DispatchHookInfo) void = null,
};

/// Optional per-layer overrides (`null` inherits from the layer below: Game -> Engine -> Core).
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

/// Concrete Tier 1 universal graphics defaults resolved via CorePolicy |> Engine.overrides |> Game.overrides.
pub const CorePolicy = struct {
    /// Force strict single-threaded submission synchronization if a title has a driver race.
    force_strict_sync: bool = false,
    /// Prefer immediate/mailbox swapchain presentation when a title stalls on FIFO.
    prefer_mailbox_present: bool = false,
    /// Enable ID3D11Query/Predicate objects (universal default true; can be gated per engine/title).
    enable_d3d11_queries: bool = true,
    /// Scale present blit to the host Vulkan surface extent (fullscreen scaling on X11/XWayland).
    scale_to_surface_extent: bool = true,
    /// Map D3D11_USAGE_DYNAMIC buffers directly into persistently-mapped Vulkan backings.
    direct_dynamic_map: bool = true,
    /// Deduplicate dynamic-rendering pipeline/viewport/scissor/VB/IB/descriptor state across consecutive draws.
    dedup_pass_state: bool = true,
    /// Number of overlapped CPU/GPU frame submission slots (1 = strict serial, 2 = double-buffered).
    frames_in_flight: u8 = 2,
    /// Enable DXBC Geometry Shader compilation and Vulkan GS pipeline stage binding.
    enable_geometry_shaders: bool = true,
    /// Enable shader-driven descriptor binding reflection with zeroed dummy fallbacks.
    enable_reflected_descriptors: bool = true,
    /// Allow depth-only draws when pixel shader is null and a DSV is bound.
    enable_depth_only_null_ps: bool = true,
    /// Allow per-game opt-in steady-state frame trace dumps (when BITTERS_DUMP_FRAME=1 is set).
    enable_trace_frame_dump: bool = false,

    pub fn apply(self: CorePolicy, ov: PolicyOverrides) CorePolicy {
        return .{
            .force_strict_sync = ov.force_strict_sync orelse self.force_strict_sync,
            .prefer_mailbox_present = ov.prefer_mailbox_present orelse self.prefer_mailbox_present,
            .enable_d3d11_queries = ov.enable_d3d11_queries orelse self.enable_d3d11_queries,
            .scale_to_surface_extent = ov.scale_to_surface_extent orelse self.scale_to_surface_extent,
            .direct_dynamic_map = ov.direct_dynamic_map orelse self.direct_dynamic_map,
            .dedup_pass_state = ov.dedup_pass_state orelse self.dedup_pass_state,
            .frames_in_flight = ov.frames_in_flight orelse self.frames_in_flight,
            .enable_geometry_shaders = ov.enable_geometry_shaders orelse self.enable_geometry_shaders,
            .enable_reflected_descriptors = ov.enable_reflected_descriptors orelse self.enable_reflected_descriptors,
            .enable_depth_only_null_ps = ov.enable_depth_only_null_ps orelse self.enable_depth_only_null_ps,
            .enable_trace_frame_dump = ov.enable_trace_frame_dump orelse self.enable_trace_frame_dump,
        };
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
