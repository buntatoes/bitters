// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// State-key hashing for hot-path pipeline/sampler caches and BLAKE3 cryptographic
// digests for persistent disk shader & pipeline caches, backed by native H (`simd_core.hln`).

const std = @import("std");
const simd_root = @import("root.zig");
const simd_h = @import("simd_core_h");

/// Fast, deterministic 64-bit state-key hash processing 32 bytes per iteration via native H.
/// Safe across portable x86_64_v2 (SSE4.2), AVX2/FMA, and ARM64 with identical bit output.
pub fn hashStateBytes(data: []const u8, seed: u64) u64 {
    _ = simd_root.activeDispatchLevel();
    const ptr: [*c]u8 = if (data.len > 0) @constCast(data.ptr) else null;
    return simd_h.simd_core_h__hash_state_bytes(ptr, data.len, seed);
}

/// Convenience helper hashing any extern/packed state descriptor struct.
pub fn hashStateStruct(comptime T: type, value: *const T) u64 {
    return hashStateBytes(std.mem.asBytes(value), @sizeOf(T));
}

/// Computes a 256-bit BLAKE3 digest for shader bytecode & persistent disk cache keys via native H.
pub fn hashBytecodeBlake3(bytecode: []const u8) [32]u8 {
    var out: [32]u8 = undefined;
    const ptr: [*c]u8 = if (bytecode.len > 0) @constCast(bytecode.ptr) else null;
    simd_h.simd_core_h__blake3_hash_bytes(ptr, bytecode.len, &out);
    return out;
}

/// Formats a 32-byte BLAKE3 digest as lowercase 64-character hex via native H.
pub fn digestToHex(digest: [32]u8) [64]u8 {
    var in_buf = digest;
    var out: [64]u8 = undefined;
    simd_h.simd_core_h__digest_to_hex(&in_buf, &out);
    return out;
}

test "SIMD state-key hash determinism, avalanche, and BLAKE3 shader key" {
    var buf_a: [77]u8 = undefined;
    for (&buf_a, 0..) |*b, i| b.* = @truncate(i * 7 + 1);
    var buf_b = buf_a;
    buf_b[76] ^= 0x01; // flip 1 bit in scalar tail
    var buf_c = buf_a;
    buf_c[19] ^= 0x80; // flip 1 bit in 32-byte body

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

    // Verify exact BLAKE3 reference parity on both single-chunk and multi-chunk inputs
    var ref_short: [32]u8 = undefined;
    std.crypto.hash.Blake3.hash("DXBC_SHADER_TEST", &ref_short, .{});
    try std.testing.expectEqualSlices(u8, &ref_short, &d1);

    var multi: [3500]u8 = undefined;
    for (&multi, 0..) |*b, i| b.* = @truncate((i * 31 + 17) & 0xFF);
    var ref_multi: [32]u8 = undefined;
    std.crypto.hash.Blake3.hash(&multi, &ref_multi, .{});
    const h_multi = hashBytecodeBlake3(&multi);
    try std.testing.expectEqualSlices(u8, &ref_multi, &h_multi);

    const hex = digestToHex(d1);
    try std.testing.expectEqual(@as(usize, 64), hex.len);
}
