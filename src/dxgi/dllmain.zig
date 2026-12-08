// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Windows PE dxgi.dll entry points (x86_64-windows, i386-windows, aarch64-windows).

const std = @import("std");
const builtin = @import("builtin");
const core = @import("bitters_core");
const abi = core.com;
const factory = core.dxgi.factory;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;
const HResult = abi.HResult;

pub export fn DllMain(_: ?*anyopaque, reason: u32, _: ?*anyopaque) callconv(win_cc) abi.DllBool {
    if (reason == 1) core.game_fixes.initFromProcess(); // DLL_PROCESS_ATTACH
    return abi.DLL_TRUE;
}

pub export fn CreateDXGIFactory(riid: ?*const abi.Guid, pp_factory: ?*?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse return HResult.E_POINTER;
    const out = pp_factory orelse return HResult.E_POINTER;
    return factory.createFactoryCommon(id, out);
}

pub export fn CreateDXGIFactory1(riid: ?*const abi.Guid, pp_factory: ?*?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse return HResult.E_POINTER;
    const out = pp_factory orelse return HResult.E_POINTER;
    return factory.createFactoryCommon(id, out);
}

pub export fn CreateDXGIFactory2(_: u32, riid: ?*const abi.Guid, pp_factory: ?*?*anyopaque) callconv(win_cc) i32 {
    const id = riid orelse return HResult.E_POINTER;
    const out = pp_factory orelse return HResult.E_POINTER;
    return factory.createFactoryCommon(id, out);
}

/// Direct Bitters entrypoint allowing explicit verification alongside runtime-provided DXGI thunks.
pub export fn BittersCreateDXGIFactory1(riid: ?*const abi.Guid, pp_factory: ?*?*anyopaque) callconv(win_cc) i32 {
    return CreateDXGIFactory1(riid, pp_factory);
}

pub export fn DXGIGetDebugInterface1(_: u32, _: ?*const abi.Guid, pp_debug: ?*?*anyopaque) callconv(win_cc) i32 {
    if (pp_debug) |p| p.* = null;
    return HResult.E_NOINTERFACE;
}
