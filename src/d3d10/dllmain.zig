// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Windows PE d3d10core.dll entry points (x86_64-windows, i386-windows, aarch64-windows).

const std = @import("std");
const builtin = @import("builtin");
const core = @import("bitters_core");
const abi = core.com;
const dxgi = core.dxgi.types;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;
const HResult = abi.HResult;
const has_d3d10 = @hasDecl(core, "d3d10");

const D3D10_FL_10_0: u32 = 0xA000;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) abi.DllBool {
    return abi.DLL_TRUE;
}

pub export fn D3D10CoreCreateDevice(
    p_factory: ?*anyopaque,
    p_adapter: ?*anyopaque,
    flags: u32,
    feature_level: u32,
    pp_device: ?*?*anyopaque,
) callconv(win_cc) i32 {
    if (comptime has_d3d10) {
        return core.d3d10.device.createCoreDeviceCommon(p_factory, p_adapter, flags, feature_level, pp_device);
    }
    if (pp_device) |d| d.* = null;
    return HResult.E_NOTIMPL;
}

pub export fn D3D10CoreGetSupportedVersions(
    p_adapter: ?*anyopaque,
    p_entries: ?*u32,
    p_versions: ?[*]u64,
) callconv(win_cc) i32 {
    if (comptime has_d3d10) {
        return core.d3d10.device.getSupportedVersionsCommon(p_adapter, p_entries, p_versions);
    }
    if (p_entries) |e| e.* = 0;
    return HResult.E_NOTIMPL;
}

pub export fn D3D10CoreRegisterLayers(
    layers: ?*const anyopaque,
    layer_count: u32,
) callconv(win_cc) i32 {
    if (comptime has_d3d10) {
        return core.d3d10.device.registerLayersCommon(layers, layer_count);
    }
    return HResult.S_OK;
}

pub export fn D3D10CreateDevice(
    p_adapter: ?*anyopaque,
    driver_type: u32,
    software: ?*anyopaque,
    flags: u32,
    sdk_version: u32,
    pp_device: ?*?*anyopaque,
) callconv(win_cc) i32 {
    if (comptime has_d3d10) {
        return core.d3d10.device.createDeviceCommon(
            p_adapter,
            driver_type,
            software,
            flags,
            D3D10_FL_10_0,
            sdk_version,
            pp_device,
        );
    }
    if (pp_device) |d| d.* = null;
    return HResult.E_NOTIMPL;
}

pub export fn D3D10CreateDevice1(
    p_adapter: ?*anyopaque,
    driver_type: u32,
    software: ?*anyopaque,
    flags: u32,
    hardware_level: u32,
    sdk_version: u32,
    pp_device: ?*?*anyopaque,
) callconv(win_cc) i32 {
    if (comptime has_d3d10) {
        return core.d3d10.device.createDeviceCommon(
            p_adapter,
            driver_type,
            software,
            flags,
            hardware_level,
            sdk_version,
            pp_device,
        );
    }
    if (pp_device) |d| d.* = null;
    return HResult.E_NOTIMPL;
}

pub export fn D3D10CreateDeviceAndSwapChain(
    p_adapter: ?*anyopaque,
    driver_type: u32,
    software: ?*anyopaque,
    flags: u32,
    sdk_version: u32,
    swapchain_desc: ?*const dxgi.DXGI_SWAP_CHAIN_DESC,
    pp_swapchain: ?*?*anyopaque,
    pp_device: ?*?*anyopaque,
) callconv(win_cc) i32 {
    if (comptime has_d3d10) {
        return core.d3d10.device.createDeviceAndSwapChainCommon(
            p_adapter,
            driver_type,
            software,
            flags,
            D3D10_FL_10_0,
            sdk_version,
            swapchain_desc,
            pp_swapchain,
            pp_device,
        );
    }
    if (pp_swapchain) |s| s.* = null;
    if (pp_device) |d| d.* = null;
    return HResult.E_NOTIMPL;
}

pub export fn D3D10CreateDeviceAndSwapChain1(
    p_adapter: ?*anyopaque,
    driver_type: u32,
    software: ?*anyopaque,
    flags: u32,
    hardware_level: u32,
    sdk_version: u32,
    swapchain_desc: ?*const dxgi.DXGI_SWAP_CHAIN_DESC,
    pp_swapchain: ?*?*anyopaque,
    pp_device: ?*?*anyopaque,
) callconv(win_cc) i32 {
    if (comptime has_d3d10) {
        return core.d3d10.device.createDeviceAndSwapChainCommon(
            p_adapter,
            driver_type,
            software,
            flags,
            hardware_level,
            sdk_version,
            swapchain_desc,
            pp_swapchain,
            pp_device,
        );
    }
    if (pp_swapchain) |s| s.* = null;
    if (pp_device) |d| d.* = null;
    return HResult.E_NOTIMPL;
}

test "d3d10core DLL exports create devices and report supported versions" {
    if (comptime !has_d3d10) return;

    var dev_raw: ?*anyopaque = null;
    try std.testing.expectEqual(
        HResult.S_OK,
        D3D10CreateDevice1(
            null,
            @intFromEnum(core.d3d10.types.D3D10_DRIVER_TYPE.HARDWARE),
            null,
            0,
            @intFromEnum(core.d3d10.types.D3D10_FEATURE_LEVEL1.FL_10_1),
            core.d3d10.types.D3D10_1_SDK_VERSION,
            &dev_raw,
        ),
    );
    const dev: *core.d3d10.device.Device = @ptrCast(@alignCast(dev_raw.?));
    defer _ = dev.lpVtbl.Release(dev);
    try std.testing.expectEqual(@as(u32, 0xA100), dev.lpVtbl.GetFeatureLevel(dev));

    var count: u32 = 0;
    try std.testing.expectEqual(HResult.S_OK, D3D10CoreGetSupportedVersions(null, &count, null));
    try std.testing.expectEqual(@as(u32, 2), count);
    try std.testing.expectEqual(HResult.S_OK, D3D10CoreRegisterLayers(null, 0));
}
