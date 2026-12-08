// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Pixel format conversion and 2x2 mipmap downsampling kernels backed by
// native H (`simd_core.hln`) with runtime-gated AVX2 assembly fast-path on x86_64.

const std = @import("std");
const builtin = @import("builtin");
const simd_root = @import("root.zig");
const simd_h = @import("simd_core_h");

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

/// Portable BGRA8 <-> RGBA8 swizzle backed by native H (`simd_core.hln`).
pub fn swizzleBgraRgbaPortable(dst: []u8, src: []const u8) void {
    std.debug.assert(dst.len >= src.len);
    if (src.len < 4) return;
    simd_h.simd_core_h__swizzle_bgra_rgba_bytes(dst.ptr, @constCast(src.ptr), src.len);
}

/// Swizzles BGRA8 <-> RGBA8 pixels (4 bytes per pixel), dispatching to a runtime-verified
/// 256-bit AVX2 kernel when CPUID + XGETBV(0) confirm OS AVX2 support and falling back
/// safely to native H otherwise.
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

/// Portable BGRX8 -> RGBA8 opaque swizzle backed by native H (`simd_core.hln`).
pub fn swizzleBgrxToRgbaOpaquePortable(dst: []u8, src: []const u8) void {
    std.debug.assert(dst.len >= src.len);
    if (src.len < 4) return;
    simd_h.simd_core_h__swizzle_bgrx_to_rgba_opaque_bytes(dst.ptr, @constCast(src.ptr), src.len);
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

/// Expands packed 24-bit B8G8R8 into 32-bit R8G8B8A8 via native H.
pub fn expandBgr24ToRgba32(dst: []u8, src: []const u8) void {
    const count = src.len / 3;
    std.debug.assert(dst.len >= count * 4);
    if (count == 0) return;
    simd_h.simd_core_h__expand_bgr24_to_rgba32_bytes(dst.ptr, @constCast(src.ptr), src.len);
}

/// Expands 16-bit R5G6B5 pixels into 32-bit R8G8B8A8 via native H.
pub fn expandRgb565ToRgba32(dst: []u8, src: []const u16) void {
    std.debug.assert(dst.len >= src.len * 4);
    if (src.len == 0) return;
    simd_h.simd_core_h__expand_rgb565_to_rgba32_u16(dst.ptr, @constCast(src.ptr), src.len);
}

/// Expands 16-bit A1R5G5B5 pixels into 32-bit R8G8B8A8 via native H.
pub fn expandArgb1555ToRgba32(dst: []u8, src: []const u16) void {
    std.debug.assert(dst.len >= src.len * 4);
    if (src.len == 0) return;
    simd_h.simd_core_h__expand_argb1555_to_rgba32_u16(dst.ptr, @constCast(src.ptr), src.len);
}

/// 2x2 box-filter mipmap downsampler for RGBA8 images via native H.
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
    if (src_width == 0 or src_height == 0) return;
    simd_h.simd_core_h__downsample_box_2x2_rgba8_bytes(dst.ptr, @constCast(src.ptr), src_width, src_height);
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
