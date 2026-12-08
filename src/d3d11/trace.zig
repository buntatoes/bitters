// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Opt-in diagnostic tracing for Bitters D3D11 (enabled only when BITTERS_TRACE=1).

const std = @import("std");
const builtin = @import("builtin");

const win_cc: std.builtin.CallingConvention = if (builtin.cpu.arch == .x86_64)
    .{ .x86_64_win = .{} }
else if (builtin.cpu.arch == .x86)
    .{ .x86_stdcall = .{} }
else
    .c;

const k32 = if (builtin.os.tag == .windows) struct {
    extern "kernel32" fn GetEnvironmentVariableA(name: [*:0]const u8, buf: ?[*]u8, size: u32) callconv(win_cc) u32;
    extern "kernel32" fn GetStdHandle(nStdHandle: i32) callconv(win_cc) ?*anyopaque;
    extern "kernel32" fn WriteFile(hFile: ?*anyopaque, lpBuffer: [*]const u8, nNumberOfBytesToWrite: u32, lpNumberOfBytesWritten: ?*u32, lpOverlapped: ?*anyopaque) callconv(win_cc) i32;
    extern "kernel32" fn CreateFileA(lpFileName: [*:0]const u8, dwDesiredAccess: u32, dwShareMode: u32, lpSecurityAttributes: ?*anyopaque, dwCreationDisposition: u32, dwFlagsAndAttributes: u32, hTemplateFile: ?*anyopaque) callconv(win_cc) ?*anyopaque;
    extern "kernel32" fn CloseHandle(hObject: ?*anyopaque) callconv(win_cc) i32;
    extern "kernel32" fn QueryPerformanceCounter(lpPerformanceCount: *i64) callconv(win_cc) i32;
    extern "kernel32" fn QueryPerformanceFrequency(lpFrequency: *i64) callconv(win_cc) i32;
} else struct {};

var g_checked: bool = false;
var g_enabled: bool = false;
var g_probe_checked: bool = false;
var g_probe_enabled: bool = false;
var g_profile_checked: bool = false;
var g_profile_enabled: bool = false;
var g_qpf: i64 = 0;
var g_ppm_checked: bool = false;
var g_ppm_path: [256]u8 = @splat(0);
var g_ppm_len: usize = 0;
var g_spv_dir_checked: bool = false;
var g_spv_dir: [256]u8 = @splat(0);
var g_spv_dir_len: usize = 0;

pub fn profileEnabled() bool {
    if (builtin.os.tag != .windows) return false;
    if (!g_profile_checked) {
        g_profile_checked = true;
        var buf: [16]u8 = @splat(0);
        const n = k32.GetEnvironmentVariableA("BITTERS_PROFILE", &buf, buf.len);
        g_profile_enabled = n > 0 and buf[0] != '0';
        if (g_profile_enabled) {
            _ = k32.QueryPerformanceFrequency(&g_qpf);
            if (g_qpf <= 0) g_qpf = 10_000_000;
        }
    }
    return g_profile_enabled;
}

pub inline fn nowTicks() i64 {
    if (builtin.os.tag != .windows) return 0;
    var t: i64 = 0;
    _ = k32.QueryPerformanceCounter(&t);
    return t;
}

pub fn ticksToUs(ticks: i64) u64 {
    if (ticks <= 0 or g_qpf <= 0) return 0;
    return @intCast(@divTrunc(@as(i128, ticks) * 1_000_000, @as(i128, g_qpf)));
}

pub fn enabled() bool {
    if (builtin.os.tag != .windows) return false;
    if (!g_checked) {
        g_checked = true;
        var buf: [16]u8 = @splat(0);
        const n = k32.GetEnvironmentVariableA("BITTERS_TRACE", &buf, buf.len);
        g_enabled = n > 0 and buf[0] != '0';
    }
    return g_enabled;
}

pub fn regressProbeEnabled() bool {
    if (builtin.os.tag != .windows) return false;
    if (!g_probe_checked) {
        g_probe_checked = true;
        var buf: [16]u8 = @splat(0);
        const n = k32.GetEnvironmentVariableA("BITTERS_REGRESS_PROBE", &buf, buf.len);
        g_probe_enabled = n > 0 and buf[0] != '0';
    }
    return g_probe_enabled;
}

pub fn dumpPpmPath() ?[:0]const u8 {
    if (builtin.os.tag != .windows) return null;
    if (!g_ppm_checked) {
        g_ppm_checked = true;
        const n = k32.GetEnvironmentVariableA("BITTERS_DUMP_PPM", &g_ppm_path, g_ppm_path.len - 1);
        if (n > 0 and n < g_ppm_path.len) {
            g_ppm_path[n] = 0;
            g_ppm_len = n;
        }
    }
    if (g_ppm_len == 0) return null;
    return g_ppm_path[0..g_ppm_len :0];
}

pub fn dumpSpvDir() ?[]const u8 {
    if (builtin.os.tag != .windows) return null;
    if (!g_spv_dir_checked) {
        g_spv_dir_checked = true;
        const n = k32.GetEnvironmentVariableA("BITTERS_DUMP_SPV_DIR", &g_spv_dir, g_spv_dir.len - 1);
        if (n > 0 and n < g_spv_dir.len) {
            g_spv_dir[n] = 0;
            g_spv_dir_len = n;
        }
    }
    if (g_spv_dir_len == 0) return null;
    return g_spv_dir[0..g_spv_dir_len];
}

pub fn logAlways(comptime fmt: []const u8, args: anytype) void {
    if (builtin.os.tag == .windows) {
        var buf: [512]u8 = undefined;
        const s = std.fmt.bufPrint(&buf, fmt, args) catch return;
        const h = k32.GetStdHandle(-12) orelse return; // STD_ERROR_HANDLE
        var written: u32 = 0;
        _ = k32.WriteFile(h, s.ptr, @intCast(s.len), &written, null);
    }
}

pub fn writeFileBytes(path_z: [*:0]const u8, header: []const u8, body: []const u8) void {
    if (builtin.os.tag != .windows) return;
    const GENERIC_WRITE: u32 = 0x4000_0000;
    const CREATE_ALWAYS: u32 = 2;
    const FILE_ATTRIBUTE_NORMAL: u32 = 0x80;
    const INVALID_HANDLE: usize = @bitCast(@as(isize, -1));
    const h = k32.CreateFileA(path_z, GENERIC_WRITE, 0, null, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, null) orelse return;
    if (@intFromPtr(h) == INVALID_HANDLE) return;
    defer _ = k32.CloseHandle(h);
    var written: u32 = 0;
    if (header.len > 0) _ = k32.WriteFile(h, header.ptr, @intCast(header.len), &written, null);
    var off: usize = 0;
    while (off < body.len) {
        const chunk: u32 = @intCast(@min(body.len - off, 1024 * 1024));
        if (k32.WriteFile(h, body.ptr + off, chunk, &written, null) == 0 or written == 0) break;
        off += written;
    }
}

pub fn log(comptime fmt: []const u8, args: anytype) void {
    if (!enabled()) return;
    logAlways(fmt, args);
}
