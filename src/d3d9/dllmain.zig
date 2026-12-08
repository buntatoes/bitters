// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Windows PE d3d9.dll entry points (x86_64-windows, i386-windows, aarch64-windows).

const std = @import("std");
const builtin = @import("builtin");
const core = @import("bitters_core");
const abi = core.com;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;
const HResult = abi.HResult;

const has_d3d9 = @hasDecl(core, "d3d9");
const d3d9_dev = if (has_d3d9)
    (if (@hasDecl(core.d3d9, "device")) core.d3d9.device else core.d3d9)
else
    struct {};

var g_perf_options: u32 = 0;
var g_perf_depth: i32 = 0;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) abi.DllBool {
    return abi.DLL_TRUE;
}

pub export fn Direct3DCreate9(sdk_version: u32) callconv(win_cc) ?*anyopaque {
    if (comptime has_d3d9) {
        return d3d9_dev.createDirect3D9(sdk_version);
    }
    return null;
}

pub export fn Direct3DCreate9Ex(sdk_version: u32, pp_d3d: ?*?*anyopaque) callconv(win_cc) i32 {
    if (comptime has_d3d9) {
        return d3d9_dev.createDirect3D9Ex(sdk_version, pp_d3d);
    }
    if (pp_d3d) |p| p.* = null;
    return HResult.E_NOTIMPL;
}

pub export fn D3DPERF_BeginEvent(col: u32, wsz_name: ?[*:0]const u16) callconv(win_cc) i32 {
    if (comptime has_d3d9) {
        return d3d9_dev.perfBeginEvent(col, wsz_name);
    }
    return @atomicRmw(i32, &g_perf_depth, .Add, 1, .monotonic);
}

pub export fn D3DPERF_EndEvent() callconv(win_cc) i32 {
    if (comptime has_d3d9) {
        return d3d9_dev.perfEndEvent();
    }
    const prev = @atomicRmw(i32, &g_perf_depth, .Sub, 1, .monotonic);
    return if (prev > 0) prev - 1 else 0;
}

pub export fn D3DPERF_SetMarker(col: u32, wsz_name: ?[*:0]const u16) callconv(win_cc) void {
    if (comptime has_d3d9) {
        d3d9_dev.perfSetMarker(col, wsz_name);
    }
}

pub export fn D3DPERF_SetRegion(col: u32, wsz_name: ?[*:0]const u16) callconv(win_cc) void {
    if (comptime has_d3d9) {
        d3d9_dev.perfSetRegion(col, wsz_name);
    }
}

pub export fn D3DPERF_QueryRepeatFrame() callconv(win_cc) i32 {
    if (comptime has_d3d9) {
        return d3d9_dev.perfQueryRepeatFrame();
    }
    return 0;
}

pub export fn D3DPERF_SetOptions(options: u32) callconv(win_cc) void {
    if (comptime has_d3d9) {
        d3d9_dev.perfSetOptions(options);
        return;
    }
    @atomicStore(u32, &g_perf_options, options, .monotonic);
}

pub export fn D3DPERF_GetStatus() callconv(win_cc) u32 {
    if (comptime has_d3d9) {
        return d3d9_dev.perfGetStatus();
    }
    return 0;
}
