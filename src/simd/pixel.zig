// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Portable @Vector SIMD pixel format conversion and 2x2 mipmap downsampling kernels.

const std = @import("std");
const builtin = @import("builtin");
const simd_root = @import("root.zig");

const Vec16u8 = @Vector(16, u8);
const Vec16u16 = @Vector(16, u16);
const Vec8u16 = @Vector(8, u16);

const swizzle_bgra_mask = @Vector(16, i32){
    2, 1, 0, 3,
    6, 5, 4, 7,
    10, 9, 8, 11,
    14, 13, 12, 15,
};

const alpha_ff_mask = Vec16u8{
    0, 0, 0, 0xFF,
    0, 0, 0, 0xFF,
    0, 0, 0, 0xFF,
    0, 0, 0, 0xFF,
};

const avx2_bgra_shuffle_mask align(32) = [32]u8{
    2, 1, 0, 3, 6, 5, 4, 7, 10, 9, 8, 11, 14, 13, 12, 15,
    2, 1, 0, 3, 6, 5, 4, 7, 10, 9, 8, 11, 14, 13, 12, 15,
};

const avx2_alpha_ff_mask align(32) = [32]u8{
    0, 0, 0, 0xFF, 0, 0, 0, 0xFF, 0, 0, 0, 0xFF, 0, 0, 0, 0xFF,
    0, 0, 0, 0xFF, 0, 0, 0, 0xFF, 0, 0, 0, 0xFF, 0, 0, 0, 0xFF,
};

const use_llvm_avx2_asm = (builtin.cpu.arch == .x86_64 and builtin.zig_backend == .stage2_llvm);

fn swizzleBgraRgbaAvx2Chunks(dst: [*]u8, src: [*]const u8, chunk_count: usize, force_alpha: bool) void {
    if (comptime !use_llvm_avx2_asm) return;
    if (chunk_count == 0) return;
    const shuf_ptr: [*]const u8 = &avx2_bgra_shuffle_mask;
    const alpha_ptr: [*]const u8 = &avx2_alpha_ff_mask;
    if (force_alpha) {
        var d = dst;
        var s = src;
        var n = chunk_count;
        asm volatile (
            \\vmovdqa (%%r8), %%ymm1
            \\vmovdqa (%%r9), %%ymm2
            \\1:
            \\vmovdqu (%%rsi), %%ymm0
            \\vpshufb %%ymm1, %%ymm0, %%ymm0
            \\vpor %%ymm2, %%ymm0, %%ymm0
            \\vmovdqu %%ymm0, (%%rdi)
            \\addq $32, %%rsi
            \\addq $32, %%rdi
            \\decq %%rcx
            \\jnz 1b
            \\vzeroupper
            : [d] "+{rdi}" (d),
              [s] "+{rsi}" (s),
              [n] "+{rcx}" (n),
            : [shuf] "{r8}" (shuf_ptr),
              [alpha] "{r9}" (alpha_ptr),
            : .{ .ymm0 = true, .ymm1 = true, .ymm2 = true, .cc = true, .memory = true }
        );
    } else {
        var d = dst;
        var s = src;
        var n = chunk_count;
        asm volatile (
            \\vmovdqa (%%r8), %%ymm1
            \\1:
            \\vmovdqu (%%rsi), %%ymm0
            \\vpshufb %%ymm1, %%ymm0, %%ymm0
            \\vmovdqu %%ymm0, (%%rdi)
            \\addq $32, %%rsi
            \\addq $32, %%rdi
            \\decq %%rcx
            \\jnz 1b
            \\vzeroupper
            : [d] "+{rdi}" (d),
              [s] "+{rsi}" (s),
              [n] "+{rcx}" (n),
            : [shuf] "{r8}" (shuf_ptr),
            : .{ .ymm0 = true, .ymm1 = true, .cc = true, .memory = true }
        );
    }
}

/// Portable 128-bit @Vector (x86_64_v2 / NEON) BGRA8 <-> RGBA8 swizzle.
pub fn swizzleBgraRgbaPortable(dst: []u8, src: []const u8) void {
    std.debug.assert(dst.len >= src.len);
    const pixel_bytes = src.len & ~@as(usize, 3);
    var i: usize = 0;

    while (i + 16 <= pixel_bytes) : (i += 16) {
        const chunk: Vec16u8 = src[i..][0..16].*;
        const swapped = @shuffle(u8, chunk, undefined, swizzle_bgra_mask);
        dst[i..][0..16].* = swapped;
    }

    while (i < pixel_bytes) : (i += 4) {
        const b = src[i + 0];
        const g = src[i + 1];
        const r = src[i + 2];
        const a = src[i + 3];
        dst[i + 0] = r;
        dst[i + 1] = g;
        dst[i + 2] = b;
        dst[i + 3] = a;
    }
}

/// Swizzles BGRA8 <-> RGBA8 pixels (4 bytes per pixel), dispatching to a runtime-verified
/// 256-bit AVX2 kernel when CPUID + XGETBV(0) confirm OS AVX2 support and falling back
/// safely to 128-bit x86_64_v2 @Vector shuffles otherwise.
/// Supports both in-place (dst.ptr == src.ptr) and out-of-place buffers.
pub fn swizzleBgraRgba(dst: []u8, src: []const u8) void {
    std.debug.assert(dst.len >= src.len);
    const pixel_bytes = src.len & ~@as(usize, 3);
    var i: usize = 0;

    if (comptime use_llvm_avx2_asm) {
        if (pixel_bytes >= 32 and simd_root.hasAvx2()) {
            const chunks = pixel_bytes / 32;
            swizzleBgraRgbaAvx2Chunks(dst.ptr, src.ptr, chunks, false);
            i = chunks * 32;
        }
    }

    if (i < pixel_bytes) {
        swizzleBgraRgbaPortable(dst[i..pixel_bytes], src[i..pixel_bytes]);
    }
}

/// Portable 128-bit @Vector BGRX8 -> RGBA8 opaque swizzle.
pub fn swizzleBgrxToRgbaOpaquePortable(dst: []u8, src: []const u8) void {
    std.debug.assert(dst.len >= src.len);
    const pixel_bytes = src.len & ~@as(usize, 3);
    var i: usize = 0;

    while (i + 16 <= pixel_bytes) : (i += 16) {
        const chunk: Vec16u8 = src[i..][0..16].*;
        const swapped = @shuffle(u8, chunk, undefined, swizzle_bgra_mask) | alpha_ff_mask;
        dst[i..][0..16].* = swapped;
    }

    while (i < pixel_bytes) : (i += 4) {
        const b = src[i + 0];
        const g = src[i + 1];
        const r = src[i + 2];
        dst[i + 0] = r;
        dst[i + 1] = g;
        dst[i + 2] = b;
        dst[i + 3] = 0xFF;
    }
}

/// Converts BGRX8 -> RGBA8 while forcing the alpha channel to 0xFF, with runtime AVX2 dispatch.
pub fn swizzleBgrxToRgbaOpaque(dst: []u8, src: []const u8) void {
    std.debug.assert(dst.len >= src.len);
    const pixel_bytes = src.len & ~@as(usize, 3);
    var i: usize = 0;

    if (comptime use_llvm_avx2_asm) {
        if (pixel_bytes >= 32 and simd_root.hasAvx2()) {
            const chunks = pixel_bytes / 32;
            swizzleBgraRgbaAvx2Chunks(dst.ptr, src.ptr, chunks, true);
            i = chunks * 32;
        }
    }

    if (i < pixel_bytes) {
        swizzleBgrxToRgbaOpaquePortable(dst[i..pixel_bytes], src[i..pixel_bytes]);
    }
}

/// Expands packed 24-bit B8G8R8 (D3D9 X8R8G8B8/R8G8B8 uploads) into 32-bit R8G8B8A8.
pub fn expandBgr24ToRgba32(dst: []u8, src: []const u8) void {
    const count = src.len / 3;
    std.debug.assert(dst.len >= count * 4);
    var p: usize = 0;
    while (p < count) : (p += 1) {
        const si = p * 3;
        const di = p * 4;
        dst[di + 0] = src[si + 2];
        dst[di + 1] = src[si + 1];
        dst[di + 2] = src[si + 0];
        dst[di + 3] = 0xFF;
    }
}

/// Expands 16-bit R5G6B5 pixels into 32-bit R8G8B8A8 using 8-wide @Vector(8, u16) arithmetic.
pub fn expandRgb565ToRgba32(dst: []u8, src: []const u16) void {
    std.debug.assert(dst.len >= src.len * 4);
    var i: usize = 0;

    while (i + 8 <= src.len) : (i += 8) {
        const v: Vec8u16 = src[i..][0..8].*;
        const r5 = (v >> @splat(11)) & @as(Vec8u16, @splat(0x1F));
        const g6 = (v >> @splat(5)) & @as(Vec8u16, @splat(0x3F));
        const b5 = v & @as(Vec8u16, @splat(0x1F));

        const r8 = (r5 << @splat(3)) | (r5 >> @splat(2));
        const g8 = (g6 << @splat(2)) | (g6 >> @splat(4));
        const b8 = (b5 << @splat(3)) | (b5 >> @splat(2));

        const r_arr: [8]u16 = r8;
        const g_arr: [8]u16 = g8;
        const b_arr: [8]u16 = b8;

        inline for (0..8) |lane| {
            const di = (i + lane) * 4;
            dst[di + 0] = @truncate(r_arr[lane]);
            dst[di + 1] = @truncate(g_arr[lane]);
            dst[di + 2] = @truncate(b_arr[lane]);
            dst[di + 3] = 0xFF;
        }
    }

    while (i < src.len) : (i += 1) {
        const v = src[i];
        const r5: u8 = @truncate((v >> 11) & 0x1F);
        const g6: u8 = @truncate((v >> 5) & 0x3F);
        const b5: u8 = @truncate(v & 0x1F);
        const di = i * 4;
        dst[di + 0] = (r5 << 3) | (r5 >> 2);
        dst[di + 1] = (g6 << 2) | (g6 >> 4);
        dst[di + 2] = (b5 << 3) | (b5 >> 2);
        dst[di + 3] = 0xFF;
    }
}

/// Expands 16-bit A1R5G5B5 pixels into 32-bit R8G8B8A8 using 8-wide @Vector(8, u16) arithmetic.
pub fn expandArgb1555ToRgba32(dst: []u8, src: []const u16) void {
    std.debug.assert(dst.len >= src.len * 4);
    var i: usize = 0;

    while (i + 8 <= src.len) : (i += 8) {
        const v: Vec8u16 = src[i..][0..8].*;
        const a1 = (v >> @splat(15)) & @as(Vec8u16, @splat(1));
        const r5 = (v >> @splat(10)) & @as(Vec8u16, @splat(0x1F));
        const g5 = (v >> @splat(5)) & @as(Vec8u16, @splat(0x1F));
        const b5 = v & @as(Vec8u16, @splat(0x1F));

        const r8 = (r5 << @splat(3)) | (r5 >> @splat(2));
        const g8 = (g5 << @splat(3)) | (g5 >> @splat(2));
        const b8 = (b5 << @splat(3)) | (b5 >> @splat(2));
        const a8 = a1 * @as(Vec8u16, @splat(0xFF));

        const r_arr: [8]u16 = r8;
        const g_arr: [8]u16 = g8;
        const b_arr: [8]u16 = b8;
        const a_arr: [8]u16 = a8;

        inline for (0..8) |lane| {
            const di = (i + lane) * 4;
            dst[di + 0] = @truncate(r_arr[lane]);
            dst[di + 1] = @truncate(g_arr[lane]);
            dst[di + 2] = @truncate(b_arr[lane]);
            dst[di + 3] = @truncate(a_arr[lane]);
        }
    }

    while (i < src.len) : (i += 1) {
        const v = src[i];
        const a8: u8 = if ((v & 0x8000) != 0) 0xFF else 0x00;
        const r5: u8 = @truncate((v >> 10) & 0x1F);
        const g5: u8 = @truncate((v >> 5) & 0x1F);
        const b5: u8 = @truncate(v & 0x1F);
        const di = i * 4;
        dst[di + 0] = (r5 << 3) | (r5 >> 2);
        dst[di + 1] = (g5 << 3) | (g5 >> 2);
        dst[di + 2] = (b5 << 3) | (b5 >> 2);
        dst[di + 3] = a8;
    }
}

/// 2x2 box-filter mipmap downsampler for RGBA8 images using @Vector(16, u16) widening arithmetic.
pub fn downsampleBox2x2Rgba8(
    dst: []u8,
    src: []const u8,
    src_width: usize,
    src_height: usize,
) void {
    const dst_w = @max(@as(usize, 1), src_width / 2);
    const dst_h = @max(@as(usize, 1), src_height / 2);
    std.debug.assert(src.len >= src_width * src_height * 4);
    std.debug.assert(dst.len >= dst_w * dst_h * 4);

    const row_bytes = src_width * 4;

    for (0..dst_h) |y| {
        const sy0 = y * 2;
        const sy1 = @min(sy0 + 1, src_height - 1);
        const row0 = src[sy0 * row_bytes ..][0..row_bytes];
        const row1 = src[sy1 * row_bytes ..][0..row_bytes];
        const dst_row = dst[y * dst_w * 4 ..][0 .. dst_w * 4];

        var x: usize = 0;
        // Vectorized path: process 4 output pixels (8 source pixels = 32 bytes per row) at a time.
        while (x + 4 <= dst_w and (x * 2 + 8) <= src_width) : (x += 4) {
            const sx = x * 2 * 4;
            const r0_a: Vec16u8 = row0[sx..][0..16].*;
            const r0_b: Vec16u8 = row0[sx + 16 ..][0..16].*;
            const r1_a: Vec16u8 = row1[sx..][0..16].*;
            const r1_b: Vec16u8 = row1[sx + 16 ..][0..16].*;

            // Deinterleave even/odd pixels from each pair of 4-pixel vectors.
            const even_mask = @Vector(16, i32){
                0, 1, 2, 3,
                8, 9, 10, 11,
                -1, -2, -3, -4,
                -9, -10, -11, -12,
            };
            const odd_mask = @Vector(16, i32){
                4, 5, 6, 7,
                12, 13, 14, 15,
                -5, -6, -7, -8,
                -13, -14, -15, -16,
            };

            const r0_even: Vec16u16 = @shuffle(u8, r0_a, r0_b, even_mask);
            const r0_odd: Vec16u16 = @shuffle(u8, r0_a, r0_b, odd_mask);
            const r1_even: Vec16u16 = @shuffle(u8, r1_a, r1_b, even_mask);
            const r1_odd: Vec16u16 = @shuffle(u8, r1_a, r1_b, odd_mask);

            const sum = r0_even + r0_odd + r1_even + r1_odd + @as(Vec16u16, @splat(2));
            const avg: Vec16u8 = @truncate(sum >> @splat(2));
            dst_row[x * 4 ..][0..16].* = avg;
        }

        // Scalar tail for odd widths or remaining pixels.
        while (x < dst_w) : (x += 1) {
            const sx0 = x * 2;
            const sx1 = @min(sx0 + 1, src_width - 1);
            const p00 = row0[sx0 * 4 ..][0..4];
            const p01 = row0[sx1 * 4 ..][0..4];
            const p10 = row1[sx0 * 4 ..][0..4];
            const p11 = row1[sx1 * 4 ..][0..4];
            inline for (0..4) |c| {
                const s: u16 = @as(u16, p00[c]) + @as(u16, p01[c]) + @as(u16, p10[c]) + @as(u16, p11[c]) + 2;
                dst_row[x * 4 + c] = @truncate(s >> 2);
            }
        }
    }
}

test "SIMD pixel swizzle BGRA <-> RGBA matches scalar reference on odd counts" {
    var src: [28]u8 = undefined; // 7 pixels (4 SIMD + 3 scalar tail)
    for (&src, 0..) |*b, idx| b.* = @truncate(idx * 17 + 3);

    var dst: [28]u8 = undefined;
    swizzleBgraRgba(&dst, &src);

    for (0..7) |p| {
        try std.testing.expectEqual(src[p * 4 + 2], dst[p * 4 + 0]);
        try std.testing.expectEqual(src[p * 4 + 1], dst[p * 4 + 1]);
        try std.testing.expectEqual(src[p * 4 + 0], dst[p * 4 + 2]);
        try std.testing.expectEqual(src[p * 4 + 3], dst[p * 4 + 3]);
    }

    // In-place round-trip restores original.
    swizzleBgraRgba(&dst, &dst);
    try std.testing.expectEqualSlices(u8, &src, &dst);

    // BGRX forces alpha = 0xFF.
    swizzleBgrxToRgbaOpaque(&dst, &src);
    for (0..7) |p| {
        try std.testing.expectEqual(@as(u8, 0xFF), dst[p * 4 + 3]);
    }

    // Large buffer (19 pixels = 76 bytes) exercises runtime AVX2 32-byte chunks + 12-byte tail
    // and must match portable x86_64_v2 output byte-for-byte.
    var big_src: [76]u8 = undefined;
    for (&big_src, 0..) |*b, idx| b.* = @truncate(idx * 29 + 7);
    var big_dispatched: [76]u8 = undefined;
    var big_portable: [76]u8 = undefined;
    swizzleBgraRgba(&big_dispatched, &big_src);
    swizzleBgraRgbaPortable(&big_portable, &big_src);
    try std.testing.expectEqualSlices(u8, &big_portable, &big_dispatched);

    swizzleBgrxToRgbaOpaque(&big_dispatched, &big_src);
    swizzleBgrxToRgbaOpaquePortable(&big_portable, &big_src);
    try std.testing.expectEqualSlices(u8, &big_portable, &big_dispatched);
}

test "SIMD RGB565 and ARGB1555 expansion matches scalar reference" {
    const src565 = [_]u16{ 0xF800, 0x07E0, 0x001F, 0xFFFF, 0x0000, 0x1234, 0xABCD, 0x5555, 0x7BEF };
    var out565: [src565.len * 4]u8 = undefined;
    expandRgb565ToRgba32(&out565, &src565);

    // Pure red, pure green, pure blue, white, black.
    try std.testing.expectEqualSlices(u8, &.{ 255, 0, 0, 255 }, out565[0..4]);
    try std.testing.expectEqualSlices(u8, &.{ 0, 255, 0, 255 }, out565[4..8]);
    try std.testing.expectEqualSlices(u8, &.{ 0, 0, 255, 255 }, out565[8..12]);
    try std.testing.expectEqualSlices(u8, &.{ 255, 255, 255, 255 }, out565[12..16]);
    try std.testing.expectEqualSlices(u8, &.{ 0, 0, 0, 255 }, out565[16..20]);

    const src1555 = [_]u16{ 0x8000, 0x7C00, 0xFC00, 0x83E0, 0x801F, 0xFFFF, 0x0000, 0x9249, 0x1249 };
    var out1555: [src1555.len * 4]u8 = undefined;
    expandArgb1555ToRgba32(&out1555, &src1555);
    try std.testing.expectEqualSlices(u8, &.{ 0, 0, 0, 255 }, out1555[0..4]);
    try std.testing.expectEqualSlices(u8, &.{ 255, 0, 0, 0 }, out1555[4..8]);
    try std.testing.expectEqualSlices(u8, &.{ 255, 0, 0, 255 }, out1555[8..12]);
}

test "SIMD 2x2 box mipmap downsampler matches exact scalar average" {
    const w: usize = 10; // exercises 4-pixel SIMD loop + 1-pixel tail
    const h: usize = 4;
    var src: [w * h * 4]u8 = undefined;
    for (&src, 0..) |*b, idx| b.* = @truncate((idx * 31 + 11) & 0xFF);

    var dst: [(w / 2) * (h / 2) * 4]u8 = undefined;
    downsampleBox2x2Rgba8(&dst, &src, w, h);

    for (0..(h / 2)) |y| {
        for (0..(w / 2)) |x| {
            for (0..4) |c| {
                const a = @as(u16, src[((y * 2) * w + (x * 2)) * 4 + c]);
                const b = @as(u16, src[((y * 2) * w + (x * 2 + 1)) * 4 + c]);
                const c0 = @as(u16, src[((y * 2 + 1) * w + (x * 2)) * 4 + c]);
                const d = @as(u16, src[((y * 2 + 1) * w + (x * 2 + 1)) * 4 + c]);
                const expected: u8 = @truncate((a + b + c0 + d + 2) >> 2);
                try std.testing.expectEqual(expected, dst[(y * (w / 2) + x) * 4 + c]);
            }
        }
    }
}
