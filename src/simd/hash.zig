// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vectorized state-key hashing (@Vector(4, u64)) for hot-path pipeline/sampler caches
// and BLAKE3 cryptographic digests for persistent disk shader & pipeline caches.

const std = @import("std");
const simd_root = @import("root.zig");

const Vec4u64 = @Vector(4, u64);

// Four SIMD lanes of prime-number violence: we beat pipeline state bytes with these golden constants until collisions cry uncle and piss themselves.
const lane_primes = Vec4u64{
    0x9E37_79B1_85EB_CA87,
    0xC2B2_AE3D_27D4_EB4F,
    0x1656_67B1_9E37_79F9,
    0x85EB_CA77_C2B2_AE63,
};

const lane_rot_mul = Vec4u64{
    0xBF58_476D_1CE4_E5B9,
    0x94D0_49BB_1331_11EB,
    0xD6E8_FEB8_6659_FD93,
    0xA5A3_564E_27F8_862D,
};

inline fn avalanche64(x_in: u64) u64 {
    var x = x_in;
    x ^= x >> 33;
    x *%= 0xFF51_AFD7_ED55_8CCD;
    x ^= x >> 33;
    x *%= 0xC4CE_B9FE_1A85_EC53;
    x ^= x >> 33;
    return x;
}

/// Fast, deterministic 64-bit state-key hash processing 32 bytes per iteration via @Vector(4, u64).
/// Safe across portable x86_64_v2 (SSE4.2), AVX2/FMA, and ARM64 with identical bit output.
pub fn hashStateBytes(data: []const u8, seed: u64) u64 {
    // Keep runtime CPUID/XGETBV capability probe visible to callers inspecting dispatch tier
    // while maintaining bit-exact deterministic state hashes across all x86_64_v2 / AVX2 CPUs.
    _ = simd_root.activeDispatchLevel();
    var acc = Vec4u64{
        seed ^ 0x243F_6A88_85A3_08D3,
        seed ^ 0x1319_8A2E_0370_7344,
        seed ^ 0xA409_3822_299F_31D0,
        seed ^ 0x082E_FA98_EC4E_6C89,
    };

    var i: usize = 0;
    while (i + 32 <= data.len) : (i += 32) {
        const chunk = Vec4u64{
            std.mem.readInt(u64, data[i + 0 ..][0..8], .little),
            std.mem.readInt(u64, data[i + 8 ..][0..8], .little),
            std.mem.readInt(u64, data[i + 16 ..][0..8], .little),
            std.mem.readInt(u64, data[i + 24 ..][0..8], .little),
        };
        acc ^= chunk *% lane_primes;
        acc = (acc ^ (acc >> @splat(27))) *% lane_rot_mul;
    }

    const lanes: [4]u64 = acc;
    var h: u64 = avalanche64(lanes[0] ^ std.math.rotl(u64, lanes[1], 13) ^ std.math.rotl(u64, lanes[2], 29) ^ std.math.rotl(u64, lanes[3], 47));
    h ^= @as(u64, data.len) *% 0x9E37_79B9_7F4A_7C15;

    while (i + 8 <= data.len) : (i += 8) {
        const v = std.mem.readInt(u64, data[i..][0..8], .little);
        h = avalanche64(h ^ (v *% 0x9E37_79B1_85EB_CA87));
    }

    var tail: u64 = 0;
    var shift: u6 = 0;
    while (i < data.len) : (i += 1) {
        tail |= @as(u64, data[i]) << shift;
        shift +%= 8;
    }
    if (shift > 0) {
        h = avalanche64(h ^ (tail *% 0xC2B2_AE3D_27D4_EB4F));
    }

    return avalanche64(h);
}

/// Convenience helper hashing any extern/packed state descriptor struct.
pub fn hashStateStruct(comptime T: type, value: *const T) u64 {
    return hashStateBytes(std.mem.asBytes(value), @sizeOf(T));
}

/// Computes a 256-bit BLAKE3 digest for shader bytecode & persistent disk cache keys.
pub fn hashBytecodeBlake3(bytecode: []const u8) [32]u8 {
    var out: [32]u8 = undefined;
    std.crypto.hash.Blake3.hash(bytecode, &out, .{});
    return out;
}

/// Formats a 32-byte BLAKE3 digest as lowercase 64-character hex.
pub fn digestToHex(digest: [32]u8) [64]u8 {
    const alphabet = "0123456789abcdef";
    var out: [64]u8 = undefined;
    for (digest, 0..) |byte, idx| {
        out[idx * 2 + 0] = alphabet[byte >> 4];
        out[idx * 2 + 1] = alphabet[byte & 0x0F];
    }
    return out;
}

test "SIMD state-key hash determinism, avalanche, and BLAKE3 shader key" {
    var buf_a: [77]u8 = undefined;
    for (&buf_a, 0..) |*b, i| b.* = @truncate(i * 7 + 1);
    var buf_b = buf_a;
    buf_b[76] ^= 0x01; // flip 1 bit in scalar tail
    var buf_c = buf_a;
    buf_c[19] ^= 0x80; // flip 1 bit in SIMD body

    const ha1 = hashStateBytes(&buf_a, 0);
    const ha2 = hashStateBytes(&buf_a, 0);
    const hb = hashStateBytes(&buf_b, 0);
    const hc = hashStateBytes(&buf_c, 0);

    try std.testing.expectEqual(ha1, ha2);
    try std.testing.expect(ha1 != hb);
    try std.testing.expect(ha1 != hc);
    try std.testing.expect(hb != hc);

    const d1 = hashBytecodeBlake3("DXBC_SHADER_TEST");
    const d2 = hashBytecodeBlake3("DXBC_SHADER_TEST");
    const d3 = hashBytecodeBlake3("DXBC_SHADER_DIFF");
    try std.testing.expectEqualSlices(u8, &d1, &d2);
    try std.testing.expect(!std.mem.eql(u8, &d1, &d3));
    const hex = digestToHex(d1);
    try std.testing.expectEqual(@as(usize, 64), hex.len);
}
