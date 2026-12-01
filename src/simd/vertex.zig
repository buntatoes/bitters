// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Portable @Vector SIMD vertex attribute conversion and index buffer expansion kernels.

const std = @import("std");
const builtin = @import("builtin");
const simd_root = @import("root.zig");

const Vec4f32 = @Vector(4, f32);
const Vec4u8 = @Vector(4, u8);
const Vec4f16 = @Vector(4, f16);
const Vec8u16 = @Vector(8, u16);
const Vec8u32 = @Vector(8, u32);

const inv_255: Vec4f32 = @splat(1.0 / 255.0);

/// Converts legacy D3D9 packed D3DCOLOR (0xAARRGGBB / BGRA bytes in memory)
/// into normalized RGBA f32 [r, g, b, a] in [0.0, 1.0].
pub fn unpackD3dColorToRgbaF32(dst: [][4]f32, src: []const u32) void {
    std.debug.assert(dst.len >= src.len);
    for (src, 0..) |packed_bgra, i| {
        const bytes: [4]u8 = @bitCast(packed_bgra);
        const rgba = Vec4u8{ bytes[2], bytes[1], bytes[0], bytes[3] };
        const f: Vec4f32 = @floatFromInt(rgba);
        dst[i] = f * inv_255;
    }
}

/// Converts normalized UBYTE4N vertex attributes into 4x f32 [0.0, 1.0].
pub fn unpackUbyte4nToF32(dst: [][4]f32, src: []const [4]u8) void {
    std.debug.assert(dst.len >= src.len);
    for (src, 0..) |v, i| {
        const vec: Vec4u8 = v;
        const f: Vec4f32 = @floatFromInt(vec);
        dst[i] = f * inv_255;
    }
}

/// Widens FLOAT16x4 vertex attributes into FLOAT32x4 using vector float casts.
pub fn unpackFloat16x4ToF32(dst: [][4]f32, src: []const [4]f16) void {
    std.debug.assert(dst.len >= src.len);
    for (src, 0..) |v, i| {
        const h: Vec4f16 = v;
        const f: Vec4f32 = @floatCast(h);
        dst[i] = f;
    }
}

const use_llvm_avx2_asm = (builtin.cpu.arch == .x86_64 and builtin.zig_backend == .stage2_llvm);

fn widenIndicesU16ToU32Avx2Chunks(dst: [*]u32, src: [*]const u16, chunks8: usize) void {
    if (comptime !use_llvm_avx2_asm) return;
    if (chunks8 == 0) return;
    var d = dst;
    var s = src;
    var n = chunks8;
    asm volatile (
        \\1:
        \\vpmovzxwd (%%rsi), %%ymm0
        \\vmovdqu %%ymm0, (%%rdi)
        \\addq $16, %%rsi
        \\addq $32, %%rdi
        \\decq %%rcx
        \\jnz 1b
        \\vzeroupper
        : [d] "+{rdi}" (d),
          [s] "+{rsi}" (s),
          [n] "+{rcx}" (n),
        :
        : .{ .ymm0 = true, .cc = true, .memory = true }
    );
}

/// Widens a 16-bit index buffer into 32-bit indices, using runtime-gated AVX2 `vpmovzxwd`
/// on capable x86_64 CPUs and portable `@Vector(8, u16) -> @Vector(8, u32)` elsewhere.
pub fn widenIndicesU16ToU32(dst: []u32, src: []const u16) void {
    std.debug.assert(dst.len >= src.len);
    var i: usize = 0;

    if (comptime use_llvm_avx2_asm) {
        if (src.len >= 8 and simd_root.hasAvx2()) {
            const chunks = src.len / 8;
            widenIndicesU16ToU32Avx2Chunks(dst.ptr, src.ptr, chunks);
            i = chunks * 8;
        }
    }

    while (i + 8 <= src.len) : (i += 8) {
        const v16: Vec8u16 = src[i..][0..8].*;
        const v32: Vec8u32 = v16;
        dst[i..][0..8].* = v32;
    }

    while (i < src.len) : (i += 1) {
        dst[i] = src[i];
    }
}

/// Expands a legacy D3D8/D3D9 triangle-fan u16 index stream into a Vulkan triangle-list u32 stream.
/// Returns the number of u32 indices written (3 * (src.len - 2) for src.len >= 3).
pub fn expandTriangleFanU16ToListU32(dst: []u32, src: []const u16) usize {
    if (src.len < 3) return 0;
    const tri_count = src.len - 2;
    std.debug.assert(dst.len >= tri_count * 3);

    const anchor: u32 = src[0];
    var out: usize = 0;
    for (0..tri_count) |t| {
        dst[out + 0] = anchor;
        dst[out + 1] = src[t + 1];
        dst[out + 2] = src[t + 2];
        out += 3;
    }
    return out;
}

test "SIMD D3DCOLOR, UBYTE4N, and FLOAT16x4 vertex unpack kernels" {
    const colors = [_]u32{ 0xFF_FF_80_00, 0x80_00_FF_FF };
    var out_c: [2][4]f32 = undefined;
    unpackD3dColorToRgbaF32(&out_c, &colors);
    try std.testing.expectApproxEqAbs(@as(f32, 1.0), out_c[0][0], 1e-5);
    try std.testing.expectApproxEqAbs(@as(f32, 128.0 / 255.0), out_c[0][1], 1e-5);
    try std.testing.expectApproxEqAbs(@as(f32, 0.0), out_c[0][2], 1e-5);
    try std.testing.expectApproxEqAbs(@as(f32, 1.0), out_c[0][3], 1e-5);

    const halfs = [_][4]f16{.{ 1.0, -2.5, 0.5, 4.0 }};
    var out_h: [1][4]f32 = undefined;
    unpackFloat16x4ToF32(&out_h, &halfs);
    try std.testing.expectApproxEqAbs(@as(f32, 1.0), out_h[0][0], 1e-3);
    try std.testing.expectApproxEqAbs(@as(f32, -2.5), out_h[0][1], 1e-3);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), out_h[0][2], 1e-3);
    try std.testing.expectApproxEqAbs(@as(f32, 4.0), out_h[0][3], 1e-3);
}

test "SIMD u16 -> u32 index widening and triangle-fan expansion" {
    const src = [_]u16{ 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 65535 };
    var dst: [src.len]u32 = undefined;
    widenIndicesU16ToU32(&dst, &src);
    for (src, 0..) |v, idx| {
        try std.testing.expectEqual(@as(u32, v), dst[idx]);
    }

    const fan = [_]u16{ 10, 11, 12, 13, 14 };
    var list: [9]u32 = undefined;
    const written = expandTriangleFanU16ToListU32(&list, &fan);
    try std.testing.expectEqual(@as(usize, 9), written);
    try std.testing.expectEqualSlices(u32, &.{ 10, 11, 12, 10, 12, 13, 10, 13, 14 }, &list);
}
