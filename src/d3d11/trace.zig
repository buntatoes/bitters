// SPDX-License-Identifier: Apache-2.0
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
} else struct {};

var g_checked: bool = false;
var g_enabled: bool = false;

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

pub fn log(comptime fmt: []const u8, args: anytype) void {
    if (!enabled()) return;
    if (builtin.os.tag == .windows) {
        var buf: [512]u8 = undefined;
        const s = std.fmt.bufPrint(&buf, fmt, args) catch return;
        const h = k32.GetStdHandle(-12) orelse return; // STD_ERROR_HANDLE
        var written: u32 = 0;
        _ = k32.WriteFile(h, s.ptr, @intCast(s.len), &written, null);
    }
}
