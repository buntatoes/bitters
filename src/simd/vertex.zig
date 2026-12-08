// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Vertex attribute conversion and index buffer expansion kernels backed by
// native H (`simd_core.hln`) with runtime-gated AVX2 assembly fast-path on x86_64.

const std = @import("std");
const builtin = @import("builtin");
const simd_root = @import("root.zig");
const simd_h = @import("simd_core_h");

/// Converts legacy D3D9 packed D3DCOLOR (0xAARRGGBB / BGRA bytes in memory)
/// into normalized RGBA f32 [r, g, b, a] in [0.0, 1.0].
pub fn unpackD3dColorToRgbaF32(dst: [][4]f32, src: []const u32) void {
    std.debug.assert(dst.len >= src.len);
    if (src.len == 0) return;
    simd_h.simd_core_h__unpack_d3d_color_to_rgba_f32(@ptrCast(dst.ptr), @constCast(src.ptr), src.len);
}

/// Converts normalized UBYTE4N vertex attributes into 4x f32 [0.0, 1.0].
pub fn unpackUbyte4nToF32(dst: [][4]f32, src: []const [4]u8) void {
    std.debug.assert(dst.len >= src.len);
    if (src.len == 0) return;
    simd_h.simd_core_h__unpack_ubyte4n_to_f32(@ptrCast(dst.ptr), @ptrCast(@constCast(src.ptr)), src.len);
}

/// Widens FLOAT16x4 vertex attributes into FLOAT32x4 via native H IEEE-754 half decoder.
pub fn unpackFloat16x4ToF32(dst: [][4]f32, src: []const [4]f16) void {
    std.debug.assert(dst.len >= src.len);
    if (src.len == 0) return;
    simd_h.simd_core_h__unpack_float16x4_bits_to_f32_bits(@ptrCast(dst.ptr), @ptrCast(@constCast(src.ptr)), src.len);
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
/// on capable x86_64 CPUs and native H elsewhere.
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

    if (i < src.len) {
        simd_h.simd_core_h__widen_indices_u16_to_u32(dst.ptr + i, @constCast(src.ptr + i), src.len - i);
    }
}

/// Expands a legacy D3D8/D3D9 triangle-fan u16 index stream into a Vulkan triangle-list u32 stream.
/// Returns the number of u32 indices written (3 * (src.len - 2) for src.len >= 3).
pub fn expandTriangleFanU16ToListU32(dst: []u32, src: []const u16) usize {
    if (src.len < 3) return 0;
    std.debug.assert(dst.len >= (src.len - 2) * 3);
    return simd_h.simd_core_h__expand_triangle_fan_u16_to_list_u32(dst.ptr, @constCast(src.ptr), src.len);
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
