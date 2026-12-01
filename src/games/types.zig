// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Shared types for Bitters' 3-tier graphics compatibility architecture:
//   Tier 1: Universal Core (DXGI/D3D/SPIR-V/Vulkan)
//   Tier 2: Engine Modules (`engines/*.zig`)
//   Tier 3: Per-Game Modules (`games/g<appid>_<slug>.zig`) wired directly to Core via `GameHooks`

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

/// Direct Core Hook VTable bound exclusively for the active game/engine at DllMain attach.
/// Every hook defaults to `null` (zero overhead, zero cross-game interference).
pub const GameHooks = struct {
    /// Called once when the active profile is bound during DllMain attach.
    on_init: ?*const fn (exe_basename: []const u8) void = null,
    /// Called right before creating/recreating the Vulkan swapchain.
    on_swapchain_create: ?*const fn (info: *SwapChainCreateHookInfo) void = null,
    /// Called at the start of IDXGISwapChain::Present (can adjust sync_interval or flags).
    on_present: ?*const fn (info: *PresentHookInfo) void = null,
    /// Called when creating a D3D shader (stage: 0=VS,1=PS,2=CS,3=GS,4=HS,5=DS).
    on_create_shader: ?*const fn (stage: u8, bytecode_len: usize) void = null,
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
    /// Map D3D11_USAGE_DYNAMIC buffers directly into persistently-mapped Vulkan backings.
    direct_dynamic_map: bool = true,
    /// Deduplicate dynamic-rendering pipeline/viewport/scissor/VB/IB/descriptor state across consecutive draws.
    dedup_pass_state: bool = true,
    /// Number of overlapped CPU/GPU frame submission slots (1 = strict serial, 2 = double-buffered).
    frames_in_flight: u8 = 2,
};

pub const EngineProfile = struct {
    kind: EngineKind = .generic,
    name: []const u8 = "Generic",
    hooks: GameHooks = .{},
};

pub const GameProfile = struct {
    appid: []const u8 = "",
    name: []const u8 = "",
    engine: EngineKind = .generic,
    status: GameStatus = .in_progress,
    executables: []const []const u8 = &.{},
    flags: GameFixFlags = .{},
    hooks: GameHooks = .{},
};
