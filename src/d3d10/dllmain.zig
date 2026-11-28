// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Windows PE d3d10core.dll entry points (Phase 1 PE export scaffold -> Phase 3 D3D10 frontend).

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("bitters_core").com;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;
const HResult = abi.HResult;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) abi.DllBool {
    return abi.DLL_TRUE;
}

pub export fn D3D10CoreCreateDevice(
    _: ?*anyopaque,
    _: ?*anyopaque,
    _: u32,
    _: u32,
    pp_device: ?*?*anyopaque,
) callconv(win_cc) i32 {
    if (pp_device) |d| d.* = null;
    return HResult.E_NOTIMPL;
}
