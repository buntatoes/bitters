// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Bitters @Vector SIMD hot-path kernel module with runtime CPUID + XGETBV(0)
// AVX2/FMA capability detection for portable x86_64_v2 release binaries.

const std = @import("std");
const builtin = @import("builtin");

pub const pixel = @import("pixel.zig");
pub const vertex = @import("vertex.zig");
pub const hash = @import("hash.zig");

/// Runtime-probed host SIMD feature flags validated against OS XCR0 state.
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
    portable_v2,
    avx2_fma,
};

/// Pure CPUID + XCR0 bit decoder used by runtime detection and unit tests.
/// - `max_leaf`: CPUID leaf 0 EAX
/// - `leaf1_ecx`: CPUID leaf 1 ECX (SSE4.2=20, POPCNT=23, OSXSAVE=27, AVX=28, FMA=12)
/// - `leaf7_ebx`: CPUID leaf 7 subleaf 0 EBX (AVX2=5, AVX512F=16)
/// - `xcr0`: XGETBV(0) value (must be 0 when OSXSAVE is not set)
pub fn decodeCpuSimdCaps(max_leaf: u32, leaf1_ecx: u32, leaf7_ebx: u32, xcr0: u64) CpuSimdCaps {
    if (max_leaf < 1) return .{};

    const sse4_2 = (leaf1_ecx & (1 << 20)) != 0;
    const popcnt = (leaf1_ecx & (1 << 23)) != 0;
    const osxsave = (leaf1_ecx & (1 << 27)) != 0;
    const cpu_avx = (leaf1_ecx & (1 << 28)) != 0;
    const cpu_fma = (leaf1_ecx & (1 << 12)) != 0;

    // OS must enable both XMM (bit 1) and YMM (bit 2) state saving in XCR0 before any AVX/AVX2/FMA instruction.
    const os_avx_ok = osxsave and ((xcr0 & 0x6) == 0x6);
    const avx = cpu_avx and os_avx_ok;
    const fma = cpu_fma and avx;

    var avx2 = false;
    var avx512f = false;
    if (max_leaf >= 7 and os_avx_ok) {
        avx2 = (leaf7_ebx & (1 << 5)) != 0;
        // AVX-512 additionally requires opmask (bit 5), ZMM_Hi256 (bit 6), and Hi16_ZMM (bit 7) in XCR0.
        const os_avx512_ok = (xcr0 & 0xE6) == 0xE6;
        avx512f = os_avx512_ok and ((leaf7_ebx & (1 << 16)) != 0);
    }

    return .{
        .sse4_2 = sse4_2,
        .popcnt = popcnt,
        .osxsave = osxsave,
        .avx = avx,
        .fma = fma,
        .avx2 = avx2,
        .avx512f = avx512f,
    };
}

const CpuidRegs = struct {
    eax: u32 = 0,
    ebx: u32 = 0,
    ecx: u32 = 0,
    edx: u32 = 0,
};

fn cpuid(leaf: u32, subleaf: u32) CpuidRegs {
    if (comptime builtin.cpu.arch != .x86_64) return .{};
    var eax: u32 = undefined;
    var ebx: u32 = undefined;
    var ecx: u32 = undefined;
    var edx: u32 = undefined;
    asm volatile ("cpuid"
        : [eax] "={eax}" (eax),
          [ebx] "={ebx}" (ebx),
          [ecx] "={ecx}" (ecx),
          [edx] "={edx}" (edx),
        : [in_eax] "{eax}" (leaf),
          [in_ecx] "{ecx}" (subleaf),
    );
    return .{ .eax = eax, .ebx = ebx, .ecx = ecx, .edx = edx };
}

fn readXcr0() u64 {
    if (comptime builtin.cpu.arch != .x86_64) return 0;
    var lo: u32 = 0;
    var hi: u32 = 0;
    asm volatile ("xgetbv"
        : [lo] "={eax}" (lo),
          [hi] "={edx}" (hi),
        : [idx] "{ecx}" (@as(u32, 0)),
    );
    return (@as(u64, hi) << 32) | @as(u64, lo);
}

fn probeHostCpuSimdCaps() CpuSimdCaps {
    if (comptime builtin.cpu.arch != .x86_64) return .{};
    const l0 = cpuid(0, 0);
    if (l0.eax < 1) return .{};
    const l1 = cpuid(1, 0);
    const osxsave = (l1.ecx & (1 << 27)) != 0;
    const xcr0: u64 = if (osxsave) readXcr0() else 0;
    const l7_ebx: u32 = if (l0.eax >= 7) cpuid(7, 0).ebx else 0;
    return decodeCpuSimdCaps(l0.eax, l1.ecx, l7_ebx, xcr0);
}

// Cached bitmask: bit 0 = initialized, bit 1 = sse4_2, bit 2 = popcnt, bit 3 = osxsave,
// bit 4 = avx, bit 5 = fma, bit 6 = avx2, bit 7 = avx512f.
var g_cached_caps: std.atomic.Value(u32) = std.atomic.Value(u32).init(0);

fn packCaps(c: CpuSimdCaps) u32 {
    var mask: u32 = 1;
    if (c.sse4_2) mask |= 1 << 1;
    if (c.popcnt) mask |= 1 << 2;
    if (c.osxsave) mask |= 1 << 3;
    if (c.avx) mask |= 1 << 4;
    if (c.fma) mask |= 1 << 5;
    if (c.avx2) mask |= 1 << 6;
    if (c.avx512f) mask |= 1 << 7;
    return mask;
}

fn unpackCaps(mask: u32) CpuSimdCaps {
    return .{
        .sse4_2 = (mask & (1 << 1)) != 0,
        .popcnt = (mask & (1 << 2)) != 0,
        .osxsave = (mask & (1 << 3)) != 0,
        .avx = (mask & (1 << 4)) != 0,
        .fma = (mask & (1 << 5)) != 0,
        .avx2 = (mask & (1 << 6)) != 0,
        .avx512f = (mask & (1 << 7)) != 0,
    };
}

/// Returns cached host SIMD capabilities probed via CPUID + XGETBV(0).
pub fn detectCpuSimdCaps() CpuSimdCaps {
    const cached = g_cached_caps.load(.acquire);
    if (cached != 0) return unpackCaps(cached);
    const probed = probeHostCpuSimdCaps();
    g_cached_caps.store(packCaps(probed), .release);
    return probed;
}

/// True iff the host x86_64 CPU and OS XCR0 both support AVX2 safely.
pub inline fn hasAvx2() bool {
    if (comptime builtin.cpu.arch != .x86_64) return false;
    return detectCpuSimdCaps().avx2;
}

/// True iff the host x86_64 CPU and OS XCR0 both support AVX2 + FMA safely.
pub inline fn hasAvx2Fma() bool {
    if (comptime builtin.cpu.arch != .x86_64) return false;
    const c = detectCpuSimdCaps();
    return c.avx2 and c.fma;
}

/// Returns the active runtime SIMD dispatch tier for hot-path kernels.
pub inline fn activeDispatchLevel() SimdDispatchLevel {
    return if (hasAvx2Fma()) .avx2_fma else .portable_v2;
}

test "SIMD CPUID + XGETBV(0) decoder gates AVX2/FMA/AVX-512 strictly on OS XCR0" {
    // 1. Intel 7000+ Core / AMD Ryzen with full OS XSAVE support
    const core_l1: u32 = (1 << 20) | (1 << 23) | (1 << 27) | (1 << 28) | (1 << 12);
    const core_l7: u32 = (1 << 5);
    const core = decodeCpuSimdCaps(7, core_l1, core_l7, 0x7);
    try std.testing.expect(core.sse4_2);
    try std.testing.expect(core.popcnt);
    try std.testing.expect(core.avx);
    try std.testing.expect(core.fma);
    try std.testing.expect(core.avx2);
    try std.testing.expect(!core.avx512f);

    // 2. Intel 7000-series Pentium / Celeron (SSE4.2 + POPCNT, no AVX/AVX2)
    const pentium_l1: u32 = (1 << 20) | (1 << 23) | (1 << 27);
    const pentium = decodeCpuSimdCaps(7, pentium_l1, 0, 0x1);
    try std.testing.expect(pentium.sse4_2);
    try std.testing.expect(pentium.popcnt);
    try std.testing.expect(!pentium.avx);
    try std.testing.expect(!pentium.avx2);
    try std.testing.expect(!pentium.fma);

    // 3. VM masking OS XCR0 YMM state while CPUID still advertises AVX2 -> MUST disable AVX/AVX2/FMA
    const vm_masked = decodeCpuSimdCaps(7, core_l1, core_l7 | (1 << 16), 0x3);
    try std.testing.expect(!vm_masked.avx);
    try std.testing.expect(!vm_masked.avx2);
    try std.testing.expect(!vm_masked.fma);
    try std.testing.expect(!vm_masked.avx512f);

    // 4. CPU without OSXSAVE bit -> MUST disable AVX/AVX2/AVX-512 even if bits are set
    const no_osxsave = decodeCpuSimdCaps(7, core_l1 & ~@as(u32, 1 << 27), core_l7, 0xFF);
    try std.testing.expect(!no_osxsave.avx);
    try std.testing.expect(!no_osxsave.avx2);

    // 5. AVX-512 enabled only when XCR0 has 0xE6 (XMM + YMM + opmask + ZMM_Hi256 + Hi16_ZMM)
    const avx512 = decodeCpuSimdCaps(7, core_l1, core_l7 | (1 << 16), 0xE7);
    try std.testing.expect(avx512.avx2);
    try std.testing.expect(avx512.avx512f);

    // Live host probe must be deterministic and never fault
    const host1 = detectCpuSimdCaps();
    const host2 = detectCpuSimdCaps();
    try std.testing.expectEqual(host1, host2);
}

test {
    _ = pixel;
    _ = vertex;
    _ = hash;
}
