// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Windows PE d3d11.dll entry points (x86_64-windows, i386-windows, aarch64-windows).

const std = @import("std");
const builtin = @import("builtin");
const core = @import("bitters_core");
const abi = core.com;
const dxgi = core.dxgi.types;
const d3d_dev = core.d3d11.device;
const gpu_pipe = core.d3d11.gpu_pipeline;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;

pub export fn DllMain(_: ?*anyopaque, reason: u32, _: ?*anyopaque) callconv(win_cc) abi.DllBool {
    if (reason == 1) core.game_fixes.initFromProcess(); // DLL_PROCESS_ATTACH
    return abi.DLL_TRUE;
}

pub export fn D3D11CreateDevice(
    p_adapter: ?*anyopaque,
    _: u32,
    _: ?*anyopaque,
    flags: u32,
    feature_levels: ?[*]const u32,
    feature_level_count: u32,
    _: u32,
    pp_device: ?*?*anyopaque,
    p_feature_level: ?*u32,
    pp_context: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return d3d_dev.createDeviceWithAdapter(p_adapter, flags, feature_levels, feature_level_count, pp_device, p_feature_level, pp_context);
}

pub export fn D3D11CreateDeviceAndSwapChain(
    p_adapter: ?*anyopaque,
    _: u32,
    _: ?*anyopaque,
    flags: u32,
    feature_levels: ?[*]const u32,
    feature_level_count: u32,
    _: u32,
    swapchain_desc: ?*const dxgi.DXGI_SWAP_CHAIN_DESC,
    pp_swapchain: ?*?*anyopaque,
    pp_device: ?*?*anyopaque,
    p_feature_level: ?*u32,
    pp_context: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return d3d_dev.createDeviceAndSwapChainWithAdapter(
        p_adapter,
        flags,
        feature_levels,
        feature_level_count,
        swapchain_desc,
        pp_swapchain,
        pp_device,
        p_feature_level,
        pp_context,
    );
}

pub export fn D3D11On12CreateDevice(
    p_device: ?*anyopaque,
    flags: u32,
    feature_levels: ?[*]const u32,
    feature_level_count: u32,
    pp_command_queues: ?[*]const ?*anyopaque,
    num_queues: u32,
    node_mask: u32,
    pp_device: ?*?*anyopaque,
    pp_immediate_context: ?*?*anyopaque,
    p_chosen_feature_level: ?*u32,
) callconv(win_cc) i32 {
    return d3d_dev.createDeviceOn12Common(
        p_device,
        flags,
        feature_levels,
        feature_level_count,
        pp_command_queues,
        num_queues,
        node_mask,
        pp_device,
        pp_immediate_context,
        p_chosen_feature_level,
    );
}

/// Direct Bitters entrypoint for explicit verification alongside runtime-provided D3D11 thunks.
pub export fn BittersD3D11CreateDevice(
    adapter: ?*anyopaque,
    driver_type: u32,
    software: ?*anyopaque,
    flags: u32,
    feature_levels: ?[*]const u32,
    feature_level_count: u32,
    sdk_version: u32,
    pp_device: ?*?*anyopaque,
    p_feature_level: ?*u32,
    pp_context: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return D3D11CreateDevice(adapter, driver_type, software, flags, feature_levels, feature_level_count, sdk_version, pp_device, p_feature_level, pp_context);
}

pub const BittersCubeReport = extern struct {
    width: u32 = 0,
    height: u32 = 0,
    center_rgba: [4]u8 = .{ 0, 0, 0, 0 },
    corner_rgba: [4]u8 = .{ 0, 0, 0, 0 },
    lit_pixels: u32 = 0,
    vs_spirv_words: u32 = 0,
    ps_spirv_words: u32 = 0,
};

/// Live Vulkan 1.3/1.4 Dynamic Rendering 3D cube verification entrypoint (DXBC -> SPIR-V 1.6 -> host GPU).
pub export fn BittersRenderLive3DCube(width: u32, height: u32, out_report: ?*BittersCubeReport) callconv(win_cc) i32 {
    const rep = out_report orelse return abi.HResult.E_POINTER;
    const res = gpu_pipe.renderLive3DCube(std.heap.page_allocator, width, height) catch return abi.HResult.E_FAIL;
    rep.* = .{
        .width = res.width,
        .height = res.height,
        .center_rgba = res.center_rgba,
        .corner_rgba = res.corner_rgba,
        .lit_pixels = res.lit_pixels,
        .vs_spirv_words = res.vs_spirv_words,
        .ps_spirv_words = res.ps_spirv_words,
    };
    return abi.HResult.S_OK;
}
