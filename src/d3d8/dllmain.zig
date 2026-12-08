// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Windows PE d3d8.dll entry points (x86_64-windows, i386-windows, aarch64-windows).

const std = @import("std");
const builtin = @import("builtin");
const core = @import("bitters_core");
const abi = core.com;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;

const has_d3d8 = @hasDecl(core, "d3d8");
const d3d8_dev = if (has_d3d8)
    (if (@hasDecl(core.d3d8, "device")) core.d3d8.device else core.d3d8)
else
    struct {};

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) abi.DllBool {
    return abi.DLL_TRUE;
}

pub export fn Direct3DCreate8(sdk_version: u32) callconv(win_cc) ?*anyopaque {
    if (comptime has_d3d8) {
        return d3d8_dev.createDirect3D8(sdk_version);
    }
    return null;
}
