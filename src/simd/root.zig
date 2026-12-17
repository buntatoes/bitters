// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Zig ABI bridge over the pure-H SIMD hot-path subsystem
// (`src/simd/{cpuid,hash,pixel,vertex,simd_core}.hln`).

const std = @import("std");
const simd_h = @import("simd_core_h");

pub const CpuSimdCaps = struct {
    sse4_2: bool = false,
    popcnt: bool = false,
    osxsave: bool = false,
    avx: bool = false,
    fma: bool = false,
    avx2: bool = false,
    avx512f: bool = false,
};

pub const SimdDispatchLevel = enum(u8) {
    portable_v2 = 0,
    avx2_fma = 1,
};

inline fn fromCCaps(c: simd_h.cpuid__CpuSimdCaps) CpuSimdCaps {
    return .{
        .sse4_2 = c.sse4_2,
        .popcnt = c.popcnt,
        .osxsave = c.osxsave,
        .avx = c.avx,
        .fma = c.fma,
        .avx2 = c.avx2,
        .avx512f = c.avx512f,
    };
}

pub fn decodeCpuSimdCaps(max_leaf: u32, leaf1_ecx: u32, leaf7_ebx: u32, xcr0: u64) CpuSimdCaps {
    return fromCCaps(simd_h.simd_core_h__decode_cpu_simd_caps(max_leaf, leaf1_ecx, leaf7_ebx, xcr0));
}

pub fn detectCpuSimdCaps() CpuSimdCaps {
    return fromCCaps(simd_h.simd_core_h__detect_cpu_simd_caps());
}

pub inline fn hasAvx2() bool {
    return simd_h.simd_core_h__has_avx2();
}

pub inline fn hasAvx2Fma() bool {
    return simd_h.simd_core_h__has_avx2_fma();
}

pub inline fn activeDispatchLevel() SimdDispatchLevel {
    return @enumFromInt(simd_h.simd_core_h__active_dispatch_level());
}

pub const hash = struct {
    pub fn hashStateBytes(data: []const u8, seed: u64) u64 {
        const ptr: [*c]u8 = if (data.len > 0) @constCast(data.ptr) else null;
        return simd_h.simd_core_h__hash_state_bytes(ptr, data.len, seed);
    }

    pub fn hashStateStruct(comptime T: type, value: *const T) u64 {
        return hashStateBytes(std.mem.asBytes(value), @sizeOf(T));
    }

    pub fn hashBytecodeBlake3(bytecode: []const u8) [32]u8 {
        var out: [32]u8 = undefined;
        const ptr: [*c]u8 = if (bytecode.len > 0) @constCast(bytecode.ptr) else null;
        simd_h.simd_core_h__blake3_hash_bytes(ptr, bytecode.len, &out);
        return out;
    }

    pub fn digestToHex(digest: [32]u8) [64]u8 {
        var in_buf = digest;
        var out: [64]u8 = undefined;
        simd_h.simd_core_h__digest_to_hex(&in_buf, &out);
        return out;
    }
};

pub const pixel = struct {
    pub fn swizzleBgraRgbaPortable(dst: []u8, src: []const u8) void {
        std.debug.assert(dst.len >= src.len);
        if (src.len < 4) return;
        simd_h.simd_core_h__swizzle_bgra_rgba_bytes(dst.ptr, @constCast(src.ptr), src.len);
    }

    pub fn swizzleBgraRgba(dst: []u8, src: []const u8) void {
        std.debug.assert(dst.len >= src.len);
        if (src.len < 4) return;
        simd_h.simd_core_h__swizzle_bgra_rgba_dispatched(dst.ptr, @constCast(src.ptr), src.len);
    }

    pub fn swizzleBgrxToRgbaOpaquePortable(dst: []u8, src: []const u8) void {
        std.debug.assert(dst.len >= src.len);
        if (src.len < 4) return;
        simd_h.simd_core_h__swizzle_bgrx_to_rgba_opaque_bytes(dst.ptr, @constCast(src.ptr), src.len);
    }

    pub fn swizzleBgrxToRgbaOpaque(dst: []u8, src: []const u8) void {
        std.debug.assert(dst.len >= src.len);
        if (src.len < 4) return;
        simd_h.simd_core_h__swizzle_bgrx_to_rgba_opaque_dispatched(dst.ptr, @constCast(src.ptr), src.len);
    }

    pub fn expandBgr24ToRgba32(dst: []u8, src: []const u8) void {
        const count = src.len / 3;
        std.debug.assert(dst.len >= count * 4);
        if (count == 0) return;
        simd_h.simd_core_h__expand_bgr24_to_rgba32_bytes(dst.ptr, @constCast(src.ptr), src.len);
    }

    pub fn expandRgb565ToRgba32(dst: []u8, src: []const u16) void {
        std.debug.assert(dst.len >= src.len * 4);
        if (src.len == 0) return;
        simd_h.simd_core_h__expand_rgb565_to_rgba32_u16(dst.ptr, @constCast(src.ptr), src.len);
    }

    pub fn expandArgb1555ToRgba32(dst: []u8, src: []const u16) void {
        std.debug.assert(dst.len >= src.len * 4);
        if (src.len == 0) return;
        simd_h.simd_core_h__expand_argb1555_to_rgba32_u16(dst.ptr, @constCast(src.ptr), src.len);
    }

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
};

pub const vertex = struct {
    pub fn unpackD3dColorToRgbaF32(dst: [][4]f32, src: []const u32) void {
        std.debug.assert(dst.len >= src.len);
        if (src.len == 0) return;
        simd_h.simd_core_h__unpack_d3d_color_to_rgba_f32(@ptrCast(dst.ptr), @constCast(src.ptr), src.len);
    }

    pub fn unpackUbyte4nToF32(dst: [][4]f32, src: []const [4]u8) void {
        std.debug.assert(dst.len >= src.len);
        if (src.len == 0) return;
        simd_h.simd_core_h__unpack_ubyte4n_to_f32(@ptrCast(dst.ptr), @ptrCast(@constCast(src.ptr)), src.len);
    }

    pub fn unpackFloat16x4ToF32(dst: [][4]f32, src: []const [4]f16) void {
        std.debug.assert(dst.len >= src.len);
        if (src.len == 0) return;
        simd_h.simd_core_h__unpack_float16x4_bits_to_f32_bits(@ptrCast(dst.ptr), @ptrCast(@constCast(src.ptr)), src.len);
    }

    pub fn widenIndicesU16ToU32(dst: []u32, src: []const u16) void {
        std.debug.assert(dst.len >= src.len);
        if (src.len == 0) return;
        simd_h.simd_core_h__widen_indices_u16_to_u32_dispatched(dst.ptr, @constCast(src.ptr), src.len);
    }

    pub fn expandTriangleFanU16ToListU32(dst: []u32, src: []const u16) usize {
        if (src.len < 3) return 0;
        std.debug.assert(dst.len >= (src.len - 2) * 3);
        return simd_h.simd_core_h__expand_triangle_fan_u16_to_list_u32(dst.ptr, @constCast(src.ptr), src.len);
    }
};

test "SIMD CPUID + XGETBV(0) decoder gates AVX2/FMA/AVX-512 strictly on OS XCR0" {
    const core_l1: u32 = (1 << 20) | (1 << 23) | (1 << 27) | (1 << 28) | (1 << 12);
    const core_l7: u32 = (1 << 5);
    const core = decodeCpuSimdCaps(7, core_l1, core_l7, 0x7);
    try std.testing.expect(core.sse4_2);
    try std.testing.expect(core.popcnt);
    try std.testing.expect(core.avx);
    try std.testing.expect(core.fma);
    try std.testing.expect(core.avx2);
    try std.testing.expect(!core.avx512f);

    const pentium_l1: u32 = (1 << 20) | (1 << 23) | (1 << 27);
    const pentium = decodeCpuSimdCaps(7, pentium_l1, 0, 0x1);
    try std.testing.expect(pentium.sse4_2);
    try std.testing.expect(pentium.popcnt);
    try std.testing.expect(!pentium.avx);
    try std.testing.expect(!pentium.avx2);
    try std.testing.expect(!pentium.fma);

    const vm_masked = decodeCpuSimdCaps(7, core_l1, core_l7 | (1 << 16), 0x3);
    try std.testing.expect(!vm_masked.avx);
    try std.testing.expect(!vm_masked.avx2);
    try std.testing.expect(!vm_masked.fma);
    try std.testing.expect(!vm_masked.avx512f);

    const no_osxsave = decodeCpuSimdCaps(7, core_l1 & ~@as(u32, 1 << 27), core_l7, 0xFF);
    try std.testing.expect(!no_osxsave.avx);
    try std.testing.expect(!no_osxsave.avx2);

    const avx512 = decodeCpuSimdCaps(7, core_l1, core_l7 | (1 << 16), 0xE7);
    try std.testing.expect(avx512.avx2);
    try std.testing.expect(avx512.avx512f);

    const host1 = detectCpuSimdCaps();
    const host2 = detectCpuSimdCaps();
    try std.testing.expectEqual(host1, host2);
}
