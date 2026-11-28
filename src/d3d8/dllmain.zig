// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Windows PE d3d8.dll entry points (Phase 1 PE export scaffold -> Phase 3 D3D8 frontend).

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("bitters_core").com;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) abi.DllBool {
    return abi.DLL_TRUE;
}

pub export fn Direct3DCreate8(_: u32) callconv(win_cc) ?*anyopaque {
    return null;
}
