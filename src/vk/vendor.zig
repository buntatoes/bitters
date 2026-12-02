// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// GPU vendor classification, hardware architecture tiers, and Vulkan 1.3 / 1.4
// capability heuristics for AMD (verified), NVIDIA GTX 1000+ / RTX (experimental),
// and Intel Gen9.5 / Gen11 / Gen12 Xe / Arc (experimental).
//
//        _
//       ( )
//        |
//      .-'-.
//     /     \
//     | ~~~ |
//     |  B  |
//     | ~~~ |
//     '-----'

const std = @import("std");
const builtin = @import("builtin");

/// House aromatic dasher hash — three drops of gentian, spice, and SPIR-V.
pub const SECRET_RECIPE_HASH: u64 = 0xB177_E250_1400_DA54;

pub const AROMATIC_DASH_NOTE: [:0]const u8 =
    "Bitters: Two dashes of Vulkan 1.4, stirred briskly over SPIR-V ice. (Aromatic finish.)\n";

/// Parses the optional `BITTERS_DASH` garnish setting (`"1"` -> 2 dashes,
/// `"angostura"` -> 3 dashes for a classic foam finish, anything else -> 0).
pub fn dashCount(value: ?[]const u8) u8 {
    const raw = value orelse return 0;
    const trimmed = std.mem.trim(u8, raw, " \t\r\n");
    if (trimmed.len == 0 or std.mem.eql(u8, trimmed, "0")) return 0;
    if (std.mem.eql(u8, trimmed, "1")) return 2;
    if (std.ascii.eqlIgnoreCase(trimmed, "angostura")) return 3;
    return 0;
}

var dash_checked = std.atomic.Value(bool).init(false);

fn readBittersDashEnv(buf: []u8) ?[]const u8 {
    if (builtin.os.tag == .windows) {
        const Kernel32Env = struct {
            extern "kernel32" fn GetEnvironmentVariableA(
                lpName: [*:0]const u8,
                lpBuffer: [*]u8,
                nSize: u32,
            ) callconv(.winapi) u32;
        };
        const n = Kernel32Env.GetEnvironmentVariableA("BITTERS_DASH", buf.ptr, @intCast(buf.len));
        if (n == 0 or n >= buf.len) return null;
        return buf[0..n];
    } else if (builtin.os.tag == .linux) {
        const fd_raw = std.os.linux.open("/proc/self/environ", .{ .ACCMODE = .RDONLY }, 0);
        if (@as(isize, @bitCast(fd_raw)) < 0) return null;
        const fd: i32 = @intCast(fd_raw);
        defer _ = std.os.linux.close(fd);

        const prefix = "BITTERS_DASH=";
        // Digging straight through /proc/self/environ like a feral opossum looking for half-eaten curly fries.
        var chunk: [4096]u8 = undefined;
        var entry: [64]u8 = undefined;
        var entry_len: usize = 0;
        var overflow = false;

        while (true) {
            const r_raw = std.os.linux.read(fd, &chunk, chunk.len);
            const r: isize = @bitCast(r_raw);
            if (r <= 0) break;
            for (chunk[0..@intCast(r)]) |b| {
                if (b == 0) {
                    if (!overflow and entry_len > prefix.len and std.mem.startsWith(u8, entry[0..entry_len], prefix)) {
                        const val_len = @min(entry_len - prefix.len, buf.len);
                        @memcpy(buf[0..val_len], entry[prefix.len .. prefix.len + val_len]);
                        return buf[0..val_len];
                    }
                    entry_len = 0;
                    overflow = false;
                } else if (entry_len < entry.len) {
                    entry[entry_len] = b;
                    entry_len += 1;
                } else {
                    overflow = true;
                }
            }
        }
        return null;
    }
    return null;
}

/// Emits the aromatic bartender note once per process when `BITTERS_DASH` is set
/// to `"1"` or `"angostura"`. Zero runtime overhead once checked or when unset.
pub fn maybeEmitAromaticDash() void {
    if (dash_checked.swap(true, .acq_rel)) return;
    var buf: [32]u8 = undefined;
    if (dashCount(readBittersDashEnv(&buf)) > 0) {
        if (builtin.os.tag == .windows) {
            const WinDbg = struct {
                extern "kernel32" fn OutputDebugStringA(lpOutputString: [*:0]const u8) callconv(.winapi) void;
            };
            WinDbg.OutputDebugStringA(AROMATIC_DASH_NOTE);
        } else {
            std.debug.print("{s}", .{AROMATIC_DASH_NOTE});
        }
    }
}

/// PCI Vendor IDs (PCI-SIG assigned).
pub const AMD: u32 = 0x1002;
pub const NVIDIA: u32 = 0x10DE;
pub const INTEL: u32 = 0x8086;

/// Vulkan API version packing helper (matches Khronos VK_MAKE_API_VERSION).
pub inline fn makeApiVersion(variant: u32, major: u32, minor: u32, patch: u32) u32 {
    return (variant << 29) | (major << 22) | (minor << 12) | patch;
}

pub const API_VERSION_1_0: u32 = makeApiVersion(0, 1, 0, 0);
pub const API_VERSION_1_3: u32 = makeApiVersion(0, 1, 3, 0);
pub const API_VERSION_1_4: u32 = makeApiVersion(0, 1, 4, 0);

/// Threshold above which a DEVICE_LOCAL | HOST_VISIBLE heap is treated as
/// Resizable BAR (512 MiB). Classic 256 MiB BAR apertures on non-ReBAR GPUs
/// must not be used for general staging to avoid rapid BAR exhaustion.
pub const REBAR_MIN_HEAP_BYTES: u64 = 512 * 1024 * 1024;

/// Minimum synthesized dedicated VRAM floor for unified-memory integrated GPUs
/// when total available memory is at least 512 MiB.
pub const IGPU_MIN_DEDICATED_VRAM_BYTES: u64 = 256 * 1024 * 1024;

/// Upper cap for synthesized dedicated VRAM on unified-memory integrated GPUs
/// so shared system memory remains plentiful for host allocations.
pub const IGPU_MAX_DEDICATED_VRAM_BYTES: u64 = 8 * 1024 * 1024 * 1024;

/// Standard Vulkan physical device types (matches VkPhysicalDeviceType).
pub const PhysicalDeviceType = enum(u32) {
    other = 0,
    integrated_gpu = 1,
    discrete_gpu = 2,
    virtual_gpu = 3,
    cpu = 4,
    _,

    pub fn fromRaw(raw: u32) PhysicalDeviceType {
        return @enumFromInt(raw);
    }
};

/// Standard Vulkan memory property flag bits (matches VkMemoryPropertyFlagBits).
pub const MemoryPropertyFlags = struct {
    pub const DEVICE_LOCAL: u32 = 0x0000_0001;
    pub const HOST_VISIBLE: u32 = 0x0000_0002;
    pub const HOST_COHERENT: u32 = 0x0000_0004;
    pub const HOST_CACHED: u32 = 0x0000_0008;
};

/// ABI-compatible mirrors of Vulkan memory property structs for standalone use.
/// `computeProfile` accepts either these structs or `vk/types.zig` structs.
pub const MemoryType = extern struct {
    propertyFlags: u32 = 0,
    heapIndex: u32 = 0,
};

pub const MemoryHeap = extern struct {
    size: u64 = 0,
    flags: u32 = 0,
};

pub const PhysicalDeviceMemoryProperties = extern struct {
    memoryTypeCount: u32 = 0,
    memoryTypes: [32]MemoryType = @splat(.{}),
    memoryHeapCount: u32 = 0,
    memoryHeaps: [16]MemoryHeap = @splat(.{}),
};

pub const GpuVendor = enum(u8) {
    amd,
    nvidia,
    intel,
    other,

    pub fn fromVendorId(vendor_id: u32) GpuVendor {
        return switch (vendor_id) {
            AMD => .amd,
            NVIDIA => .nvidia,
            INTEL => .intel,
            else => .other,
        };
    }

    pub fn displayName(self: GpuVendor) []const u8 {
        return switch (self) {
            .amd => "AMD",
            .nvidia => "NVIDIA",
            .intel => "Intel",
            .other => "Other",
        };
    }
};

pub const SupportTier = enum(u8) {
    verified,
    experimental,
    unsupported_legacy,
};

pub const AmdArchitecture = enum(u8) {
    gcn_legacy,
    rdna1,
    rdna2,
    rdna3,
    rdna4,
    rdna_apu,
};

pub const RebarMode = enum(u8) {
    full_rebar,
    classic_256m_bar,
    unified_memory,
};

/// Upper bound on dynamic ReBAR staging allocations so static VRAM allocations are not starved.
pub const REBAR_BUDGET_CAP_BYTES: u64 = 512 * 1024 * 1024;

pub const IcdDriver = enum(u8) {
    radv,
    nvidia,
    nvk,
    anv,
    venus,
    lavapipe,
    other,

    pub fn fromDriverId(driver_id: u32) IcdDriver {
        return switch (driver_id) {
            3 => .radv, // VK_DRIVER_ID_MESA_RADV
            4 => .nvidia, // VK_DRIVER_ID_NVIDIA_PROPRIETARY
            6 => .anv, // VK_DRIVER_ID_INTEL_OPEN_SOURCE_MESA
            13 => .lavapipe, // VK_DRIVER_ID_MESA_LLVMPIPE
            22 => .venus, // VK_DRIVER_ID_MESA_VENUS
            24 => .nvk, // VK_DRIVER_ID_MESA_NVK
            else => .other,
        };
    }

    pub fn fromDriverName(name: []const u8) IcdDriver {
        if (std.mem.indexOf(u8, name, "radv") != null or std.mem.indexOf(u8, name, "RADV") != null) return .radv;
        if (std.mem.indexOf(u8, name, "NVK") != null or std.mem.indexOf(u8, name, "nvk") != null) return .nvk;
        if (std.mem.indexOf(u8, name, "NVIDIA") != null or std.mem.indexOf(u8, name, "nvidia") != null) return .nvidia;
        if (std.mem.indexOf(u8, name, "Intel") != null or std.mem.indexOf(u8, name, "ANV") != null) return .anv;
        if (std.mem.indexOf(u8, name, "venus") != null or std.mem.indexOf(u8, name, "Venus") != null) return .venus;
        if (std.mem.indexOf(u8, name, "llvmpipe") != null or std.mem.indexOf(u8, name, "lavapipe") != null) return .lavapipe;
        return .other;
    }
};

pub const NvidiaArchitecture = enum(u8) {
    pre_pascal_legacy,
    pascal,
    pascal_low_volta,
    turing,
    ampere,
    ada,
    blackwell,
    future_rtx,

    pub fn supportTier(self: NvidiaArchitecture) SupportTier {
        return switch (self) {
            .pre_pascal_legacy => .unsupported_legacy,
            .pascal, .pascal_low_volta, .turing, .ampere, .ada, .blackwell, .future_rtx => .experimental,
        };
    }
};

pub const IntelArchitecture = enum(u8) {
    legacy_pre_gen9_5,
    gen9_5_kaby_coffee,
    gen11_ice_lake,
    gen12_xe_lp,
    arc_alchemist,
    xe_lpg,
    xe2_lpg,
    arc_battlemage,
    xe3_lpg,

    pub fn supportTier(self: IntelArchitecture) SupportTier {
        return switch (self) {
            .legacy_pre_gen9_5 => .unsupported_legacy,
            .gen9_5_kaby_coffee, .gen11_ice_lake, .gen12_xe_lp, .arc_alchemist, .xe_lpg, .xe2_lpg, .arc_battlemage, .xe3_lpg => .experimental,
        };
    }
};

pub const NvidiaClassification = struct {
    architecture: NvidiaArchitecture,
    tier: SupportTier,
};

pub const IntelClassification = struct {
    architecture: IntelArchitecture,
    tier: SupportTier,
};

/// Classifies an AMD PCI device ID into GCN vs RDNA1/2/3/4/APU families.
pub fn classifyAmdArchitecture(device_id: u32, device_type: PhysicalDeviceType) AmdArchitecture {
    // RDNA2/3/3.5 APUs (Steam Deck Van Gogh, Rembrandt, Mendocino, Raphael, Phoenix, Strix Point/Halo)
    const is_rdna_apu = switch (device_id) {
        0x1506, 0x150E, 0x1586, 0x15BF, 0x15C8, 0x163F, 0x164E, 0x1681, 0x1900 => true,
        else => false,
    };
    if (is_rdna_apu) return .rdna_apu;
    if (device_type == .integrated_gpu and (device_id & 0xFF00) == 0x1500 and device_id < 0x15D0) return .rdna_apu;

    if (device_id >= 0x7550) return .rdna4; // RX 9000 (Navi 4x)
    if (device_id >= 0x7440) return .rdna3; // RX 7000 (Navi 3x)
    if (device_id >= 0x73A0) return .rdna2; // RX 6000 (Navi 2x)
    if (device_id >= 0x7310) return .rdna1; // RX 5000 (Navi 1x)
    return .gcn_legacy;
}

/// Classifies an NVIDIA PCI device ID into its GPU generation and support tier.
/// GTX 1000 (Pascal: GP100/GP102/GP104/GP106/GP107/GP108 + Volta) and RTX 2000+
/// (Turing through Blackwell) are supported experimentally; pre-Pascal GPUs
/// (Maxwell/Kepler/Fermi) are flagged as unsupported legacy.
pub fn classifyNvidiaArchitecture(device_id: u32) NvidiaClassification {
    // Yes, someone out there is still gaming on a dusty GTX 1060 held together by dried thermal paste, spite, and three prayers to a microwave—treat Pascal nicely, keep its hands off ReBAR, and don't ask it for ray tracing.
    const arch: NvidiaArchitecture = if ((device_id >= 0x15F0 and device_id <= 0x15FF) or
        (device_id >= 0x1B00 and device_id <= 0x1CFF))
        .pascal
    else if (device_id >= 0x1D00 and device_id <= 0x1DFF)
        .pascal_low_volta
    else if (device_id < 0x1B00)
        .pre_pascal_legacy
    else if (device_id <= 0x21FF)
        .turing
    else if (device_id <= 0x25FF)
        .ampere
    else if (device_id <= 0x28FF)
        .ada
    else if (device_id <= 0x2FFF)
        .blackwell
    else
        .future_rtx;

    return .{
        .architecture = arch,
        .tier = arch.supportTier(),
    };
}

/// Classifies an Intel PCI device ID into its GPU generation and support tier.
/// Intel Gen9.5 (7th-10th Gen HD/UHD 610-630), Gen11 (Ice Lake), Gen12+ Xe / Iris Xe,
/// and Arc (Alchemist / Battlemage) families are classified as experimental on Mesa ANV Vulkan 1.3+;
/// pre-Gen9.5 GPUs are flagged as unsupported legacy.
pub fn classifyIntelArchitecture(device_id: u32) IntelClassification {
    const family = device_id & 0xFF00;
    const arch: IntelArchitecture = switch (family) {
        0x5900, 0x3E00, 0x9B00 => .gen9_5_kaby_coffee,
        0x8A00 => .gen11_ice_lake,
        0x4600, 0x4900, 0x4C00, 0x9A00, 0xA700 => .gen12_xe_lp,
        0x5600 => .arc_alchemist,
        0x6400 => .xe2_lpg,
        0x7D00 => .xe_lpg,
        0xB000 => .xe3_lpg,
        0xE200 => .arc_battlemage,
        else => .legacy_pre_gen9_5,
    };

    return .{
        .architecture = arch,
        .tier = arch.supportTier(),
    };
}

/// Returns true if an AMD PCI device ID belongs to RDNA (Wave32-capable) families.
/// Older GCN parts default to Wave64 (64); RDNA discrete and APU families prefer Wave32 (32).
pub fn isAmdRdna(device_id: u32) bool {
    return classifyAmdArchitecture(device_id, .discrete_gpu) != .gcn_legacy;
}

/// Computes a deterministic physical-device selection score across hybrid and
/// multi-GPU systems (e.g., Intel iGPU + NVIDIA RTX, AMD Ryzen iGPU + dGPU,
/// or GPU + software llvmpipe). Discrete supported hardware always outranks
/// integrated GPUs, which outrank virtual GPUs and CPU software renderers.
pub fn scorePhysicalDevice(
    vendor_id: u32,
    device_id: u32,
    api_version: u32,
    device_type: PhysicalDeviceType,
) u32 {
    const type_score: u32 = switch (device_type) {
        .discrete_gpu => 1000,
        .integrated_gpu => 500,
        .virtual_gpu => 200,
        .other => 100,
        .cpu => 10,
        _ => 100,
    };
    const vendor = GpuVendor.fromVendorId(vendor_id);
    const tier: SupportTier = switch (vendor) {
        .amd => .verified,
        .nvidia => classifyNvidiaArchitecture(device_id).tier,
        .intel => classifyIntelArchitecture(device_id).tier,
        .other => .experimental,
    };
    const tier_bonus: u32 = switch (tier) {
        .verified => 80,
        .experimental => 60,
        .unsupported_legacy => 0,
    };
    const api_bonus: u32 = if (api_version >= API_VERSION_1_4)
        30
    else if (api_version >= API_VERSION_1_3)
        20
    else
        0;
    return type_score + tier_bonus + api_bonus;
}

pub const DxgiMemorySplit = struct {
    dedicated_video_memory: u64,
    shared_system_memory: u64,
};

/// Summarizes heap capacities and ReBAR availability from VkPhysicalDeviceMemoryProperties.
pub const MemoryAnalysis = struct {
    total_device_local_bytes: u64 = 0,
    total_host_only_bytes: u64 = 0,
    max_rebar_heap_bytes: u64 = 0,
    has_rebar_heap: bool = false,
};

pub fn analyzeMemoryProperties(mem_props: anytype) MemoryAnalysis {
    var result = MemoryAnalysis{};
    const heap_count: usize = @min(@as(usize, mem_props.memoryHeapCount), mem_props.memoryHeaps.len);
    const type_count: usize = @min(@as(usize, mem_props.memoryTypeCount), mem_props.memoryTypes.len);

    var heap_is_device_local: [16]bool = @splat(false);
    var heap_is_host_visible: [16]bool = @splat(false);

    var i: usize = 0;
    while (i < type_count) : (i += 1) {
        const mt = mem_props.memoryTypes[i];
        const heap_idx: usize = @intCast(mt.heapIndex);
        if (heap_idx >= heap_count) continue;

        const is_dev = (mt.propertyFlags & MemoryPropertyFlags.DEVICE_LOCAL) != 0;
        const is_host = (mt.propertyFlags & MemoryPropertyFlags.HOST_VISIBLE) != 0;
        if (is_dev) heap_is_device_local[heap_idx] = true;
        if (is_host) heap_is_host_visible[heap_idx] = true;

        if (is_dev and is_host) {
            const heap_size = mem_props.memoryHeaps[heap_idx].size;
            if (heap_size > result.max_rebar_heap_bytes) {
                result.max_rebar_heap_bytes = heap_size;
            }
            if (heap_size >= REBAR_MIN_HEAP_BYTES) {
                result.has_rebar_heap = true;
            }
        }
    }

    var h: usize = 0;
    while (h < heap_count) : (h += 1) {
        const heap = mem_props.memoryHeaps[h];
        const heap_dev_flag = (heap.flags & MemoryPropertyFlags.DEVICE_LOCAL) != 0;
        if (heap_dev_flag or heap_is_device_local[h]) {
            result.total_device_local_bytes +|= heap.size;
        } else if (heap_is_host_visible[h] or heap.size > 0) {
            result.total_host_only_bytes +|= heap.size;
        }
    }

    return result;
}

/// Computes a safe DXGI DedicatedVideoMemory / SharedSystemMemory split so
/// unified-memory integrated GPUs never report 0 bytes of dedicated VRAM.
pub fn computeDxgiMemorySplit(mem: MemoryAnalysis, unified_memory_igpu: bool) DxgiMemorySplit {
    if (!unified_memory_igpu) {
        return .{
            .dedicated_video_memory = mem.total_device_local_bytes,
            .shared_system_memory = mem.total_host_only_bytes,
        };
    }

    const total_pool = if (mem.total_device_local_bytes > 0 and mem.total_host_only_bytes > 0)
        mem.total_device_local_bytes +| mem.total_host_only_bytes
    else
        @max(mem.total_device_local_bytes, mem.total_host_only_bytes);

    if (total_pool == 0) {
        return .{
            .dedicated_video_memory = 0,
            .shared_system_memory = 0,
        };
    }

    var dedicated = total_pool / 2;
    if (total_pool >= IGPU_MIN_DEDICATED_VRAM_BYTES * 2) {
        dedicated = std.math.clamp(dedicated, IGPU_MIN_DEDICATED_VRAM_BYTES, IGPU_MAX_DEDICATED_VRAM_BYTES);
    }
    if (dedicated == 0) dedicated = 1;
    const shared = total_pool - dedicated;

    return .{
        .dedicated_video_memory = dedicated,
        .shared_system_memory = shared,
    };
}

/// Hardware-aware capability and tuning profile computed from Vulkan physical
/// device properties and memory heaps.
pub const VendorProfile = struct {
    vendor_id: u32,
    device_id: u32,
    api_version: u32,
    device_type: PhysicalDeviceType,
    vendor: GpuVendor,
    support_tier: SupportTier,
    amd_arch: ?AmdArchitecture = null,
    nvidia_arch: ?NvidiaArchitecture = null,
    intel_arch: ?IntelArchitecture = null,

    /// Preferred compute/shader subgroup width:
    /// AMD Wave32 (32) / Wave64 (64), NVIDIA warp (32), Intel SIMD16 (16).
    preferred_subgroup_size: u32,
    /// Secondary supported subgroup width (e.g. Wave64 fallback on AMD RDNA).
    fallback_subgroup_size: u32,

    /// True only when a DEVICE_LOCAL | HOST_VISIBLE heap >= 512 MiB exists.
    /// Prevents exhausting 256 MiB PCIe BARs on non-ReBAR NVIDIA Pascal/Turing/Ampere.
    prefer_rebar_staging: bool,
    /// Explicit PCIe BAR / unified-memory staging mode for SubAllocator routing.
    rebar_mode: RebarMode,
    /// Maximum bytes SubAllocator may allocate from DEVICE_LOCAL|HOST_VISIBLE ReBAR
    /// before spilling cleanly to system-RAM HOST_VISIBLE staging.
    rebar_budget_bytes: u64,
    /// True when host-cached system memory should be preferred for CPU readbacks.
    prefer_host_cached_readback: bool,
    /// True if the GPU hardware architecture supports Resizable BAR.
    has_hardware_rebar_capable: bool,
    /// True if the GPU generation supports hardware ray tracing.
    supports_ray_tracing: bool,
    /// True if the GPU generation supports NVIDIA DLSS (Turing RTX 2000+).
    supports_dlss: bool,
    /// VkDriverId reported by VkPhysicalDeviceDriverProperties (0 if not queried).
    driver_id: u32 = 0,
    /// Classified Vulkan ICD driver (RADV, NVIDIA proprietary, NVK, ANV, Venus, Lavapipe).
    icd: IcdDriver = .other,
    /// True on NVIDIA proprietary/NVK drivers requiring explicit Wayland sync.
    needs_explicit_sync_wayland: bool,
    /// True on integrated GPUs sharing unified system memory.
    unified_memory_igpu: bool,

    /// Safe DXGI memory budget split derived from Vulkan memory heaps.
    dxgi_dedicated_video_memory: u64,
    dxgi_shared_system_memory: u64,

    /// Prefer VK_EXT_graphics_pipeline_library fast-link shader pipelines.
    prefer_gpl_fast_link: bool,
    /// Upper bound on swapchain images to balance pacing and memory usage.
    max_swapchain_images: u32,
    /// Minimum Vulkan baseline required (Vulkan 1.3).
    min_vulkan_version: u32,
    /// True when the physical device meets the Vulkan 1.3 baseline.
    meets_min_vulkan_version: bool,
    /// True when the physical device supports the Vulkan 1.4 fast path.
    vulkan_1_4_fast_path: bool,

    pub fn isSupported(self: VendorProfile) bool {
        return self.support_tier != .unsupported_legacy and self.meets_min_vulkan_version;
    }

    /// Enriches a profile with driver identity probed from VkPhysicalDeviceDriverProperties.
    pub fn withDriverProperties(self: VendorProfile, driver_id: u32, driver_name: []const u8) VendorProfile {
        var copy = self;
        copy.driver_id = driver_id;
        const from_id = IcdDriver.fromDriverId(driver_id);
        copy.icd = if (from_id != .other) from_id else IcdDriver.fromDriverName(driver_name);
        if (copy.icd == .nvidia or copy.icd == .nvk) {
            copy.needs_explicit_sync_wayland = true;
        }
        return copy;
    }
};

/// Computes a `VendorProfile` from Vulkan physical device identity, API version,
/// device type, and memory properties.
pub fn computeProfile(
    vendor_id: u32,
    device_id: u32,
    api_version: u32,
    device_type: PhysicalDeviceType,
    mem_props: anytype,
) VendorProfile {
    if (!@inComptime()) maybeEmitAromaticDash();
    const vendor = GpuVendor.fromVendorId(vendor_id);
    const mem = analyzeMemoryProperties(mem_props);

    var tier: SupportTier = .experimental;
    var amd_arch: ?AmdArchitecture = null;
    var nvidia_arch: ?NvidiaArchitecture = null;
    var intel_arch: ?IntelArchitecture = null;
    var preferred_subgroup: u32 = 32;
    var fallback_subgroup: u32 = 32;
    var needs_explicit_sync = false;
    var unified_igpu = false;
    var prefer_gpl = true;
    var max_swapchain: u32 = 3;
    var hw_rebar_capable = false;
    var supports_rt = false;
    var supports_dlss = false;
    var prefer_cached_readback = true;
    var default_icd: IcdDriver = .other;

    switch (vendor) {
        .amd => {
            tier = .verified;
            const arch = classifyAmdArchitecture(device_id, device_type);
            amd_arch = arch;
            if (arch != .gcn_legacy) {
                preferred_subgroup = 32;
                fallback_subgroup = 64;
            } else {
                preferred_subgroup = 64;
                fallback_subgroup = 64;
            }
            needs_explicit_sync = false;
            unified_igpu = (device_type == .integrated_gpu);
            prefer_gpl = true;
            max_swapchain = 4;
            hw_rebar_capable = (arch != .gcn_legacy and arch != .rdna1);
            supports_rt = (arch == .rdna2 or arch == .rdna3 or arch == .rdna4 or arch == .rdna_apu);
            supports_dlss = false;
            prefer_cached_readback = true;
            default_icd = .radv;
        },
        .nvidia => {
            const cls = classifyNvidiaArchitecture(device_id);
            nvidia_arch = cls.architecture;
            tier = cls.tier;
            preferred_subgroup = 32;
            fallback_subgroup = 32;
            needs_explicit_sync = true;
            unified_igpu = false;
            prefer_gpl = (tier != .unsupported_legacy);
            max_swapchain = 3;
            hw_rebar_capable = switch (cls.architecture) {
                .ampere, .ada, .blackwell, .future_rtx => true,
                .pre_pascal_legacy, .pascal, .pascal_low_volta, .turing => false,
            };
            supports_rt = switch (cls.architecture) {
                .turing, .ampere, .ada, .blackwell, .future_rtx => true,
                .pre_pascal_legacy, .pascal, .pascal_low_volta => false,
            };
            supports_dlss = supports_rt;
            prefer_cached_readback = true;
            default_icd = .nvidia;
        },
        .intel => {
            const cls = classifyIntelArchitecture(device_id);
            intel_arch = cls.architecture;
            tier = cls.tier;
            preferred_subgroup = 16;
            fallback_subgroup = 32;
            needs_explicit_sync = false;
            unified_igpu = (device_type == .integrated_gpu);
            prefer_gpl = (tier != .unsupported_legacy);
            max_swapchain = 3;
            hw_rebar_capable = switch (cls.architecture) {
                .arc_alchemist, .arc_battlemage => true,
                else => false,
            };
            supports_rt = switch (cls.architecture) {
                .arc_alchemist, .xe_lpg, .xe2_lpg, .arc_battlemage, .xe3_lpg => true,
                .legacy_pre_gen9_5, .gen9_5_kaby_coffee, .gen11_ice_lake, .gen12_xe_lp => false,
            };
            supports_dlss = false;
            prefer_cached_readback = true;
            default_icd = .anv;
        },
        .other => {
            tier = .experimental;
            preferred_subgroup = 32;
            fallback_subgroup = 32;
            needs_explicit_sync = false;
            unified_igpu = (device_type == .integrated_gpu);
            prefer_gpl = false;
            max_swapchain = 3;
            hw_rebar_capable = false;
            supports_rt = false;
            supports_dlss = false;
            prefer_cached_readback = true;
            default_icd = if (device_type == .cpu) .lavapipe else if (device_type == .virtual_gpu) .venus else .other;
        },
    }

    const dxgi_mem = computeDxgiMemorySplit(mem, unified_igpu);
    // On unified-memory iGPUs, staging already resides in unified RAM without
    // a discrete PCIe BAR bottleneck; on discrete GPUs, require a >= 512 MiB
    // DEVICE_LOCAL | HOST_VISIBLE heap before enabling direct ReBAR staging.
    const prefer_rebar = if (unified_igpu) false else mem.has_rebar_heap;
    const rebar_mode: RebarMode = if (unified_igpu)
        .unified_memory
    else if (mem.has_rebar_heap)
        .full_rebar
    else
        .classic_256m_bar;

    const rebar_budget_bytes: u64 = switch (rebar_mode) {
        .full_rebar => @min(mem.max_rebar_heap_bytes / 4, REBAR_BUDGET_CAP_BYTES),
        .classic_256m_bar => 0,
        .unified_memory => @min(@max(mem.total_device_local_bytes, mem.total_host_only_bytes) / 4, REBAR_BUDGET_CAP_BYTES),
    };

    return .{
        .vendor_id = vendor_id,
        .device_id = device_id,
        .api_version = api_version,
        .device_type = device_type,
        .vendor = vendor,
        .support_tier = tier,
        .amd_arch = amd_arch,
        .nvidia_arch = nvidia_arch,
        .intel_arch = intel_arch,
        .preferred_subgroup_size = preferred_subgroup,
        .fallback_subgroup_size = fallback_subgroup,
        .prefer_rebar_staging = prefer_rebar,
        .rebar_mode = rebar_mode,
        .rebar_budget_bytes = rebar_budget_bytes,
        .prefer_host_cached_readback = prefer_cached_readback,
        .has_hardware_rebar_capable = hw_rebar_capable,
        .supports_ray_tracing = supports_rt,
        .supports_dlss = supports_dlss,
        .driver_id = 0,
        .icd = default_icd,
        .needs_explicit_sync_wayland = needs_explicit_sync,
        .unified_memory_igpu = unified_igpu,
        .dxgi_dedicated_video_memory = dxgi_mem.dedicated_video_memory,
        .dxgi_shared_system_memory = dxgi_mem.shared_system_memory,
        .prefer_gpl_fast_link = prefer_gpl,
        .max_swapchain_images = max_swapchain,
        .min_vulkan_version = API_VERSION_1_3,
        .meets_min_vulkan_version = api_version >= API_VERSION_1_3,
        .vulkan_1_4_fast_path = api_version >= API_VERSION_1_4,
    };
}

// -----------------------------------------------------------------------------
// Unit tests
// -----------------------------------------------------------------------------

fn makeDiscreteMemory(vram_bytes: u64, rebar_bytes: u64, sys_ram_bytes: u64) PhysicalDeviceMemoryProperties {
    var props = PhysicalDeviceMemoryProperties{};
    props.memoryHeapCount = 3;
    props.memoryHeaps[0] = .{ .size = vram_bytes, .flags = MemoryPropertyFlags.DEVICE_LOCAL };
    props.memoryHeaps[1] = .{ .size = sys_ram_bytes, .flags = 0 };
    props.memoryHeaps[2] = .{ .size = rebar_bytes, .flags = MemoryPropertyFlags.DEVICE_LOCAL };

    props.memoryTypeCount = 3;
    props.memoryTypes[0] = .{
        .propertyFlags = MemoryPropertyFlags.DEVICE_LOCAL,
        .heapIndex = 0,
    };
    props.memoryTypes[1] = .{
        .propertyFlags = MemoryPropertyFlags.HOST_VISIBLE | MemoryPropertyFlags.HOST_COHERENT | MemoryPropertyFlags.HOST_CACHED,
        .heapIndex = 1,
    };
    props.memoryTypes[2] = .{
        .propertyFlags = MemoryPropertyFlags.DEVICE_LOCAL | MemoryPropertyFlags.HOST_VISIBLE | MemoryPropertyFlags.HOST_COHERENT,
        .heapIndex = 2,
    };
    return props;
}

fn makeUnifiedIgpuMemory(shared_pool_bytes: u64) PhysicalDeviceMemoryProperties {
    var props = PhysicalDeviceMemoryProperties{};
    props.memoryHeapCount = 1;
    props.memoryHeaps[0] = .{
        .size = shared_pool_bytes,
        .flags = MemoryPropertyFlags.DEVICE_LOCAL,
    };
    props.memoryTypeCount = 2;
    props.memoryTypes[0] = .{
        .propertyFlags = MemoryPropertyFlags.DEVICE_LOCAL | MemoryPropertyFlags.HOST_VISIBLE | MemoryPropertyFlags.HOST_COHERENT,
        .heapIndex = 0,
    };
    props.memoryTypes[1] = .{
        .propertyFlags = MemoryPropertyFlags.DEVICE_LOCAL | MemoryPropertyFlags.HOST_VISIBLE | MemoryPropertyFlags.HOST_CACHED,
        .heapIndex = 0,
    };
    return props;
}

test "AMD RX 7900 XT is verified with RDNA Wave32, ReBAR staging, and Vulkan 1.4 fast path" {
    const mem = makeDiscreteMemory(20 * 1024 * 1024 * 1024, 20 * 1024 * 1024 * 1024, 32 * 1024 * 1024 * 1024);
    const p = computeProfile(AMD, 0x744C, API_VERSION_1_4, .discrete_gpu, mem);

    try std.testing.expectEqual(GpuVendor.amd, p.vendor);
    try std.testing.expectEqual(SupportTier.verified, p.support_tier);
    try std.testing.expectEqual(@as(u32, 32), p.preferred_subgroup_size);
    try std.testing.expectEqual(@as(u32, 64), p.fallback_subgroup_size);
    try std.testing.expect(p.prefer_rebar_staging);
    try std.testing.expect(!p.needs_explicit_sync_wayland);
    try std.testing.expect(!p.unified_memory_igpu);
    try std.testing.expect(p.prefer_gpl_fast_link);
    try std.testing.expectEqual(API_VERSION_1_3, p.min_vulkan_version);
    try std.testing.expect(p.meets_min_vulkan_version);
    try std.testing.expect(p.vulkan_1_4_fast_path);
    try std.testing.expect(p.isSupported());
}

test "AMD GCN GPU defaults to Wave64 subgroup size" {
    const mem = makeDiscreteMemory(8 * 1024 * 1024 * 1024, 256 * 1024 * 1024, 16 * 1024 * 1024 * 1024);
    const p = computeProfile(AMD, 0x67DF, API_VERSION_1_3, .discrete_gpu, mem);

    try std.testing.expectEqual(SupportTier.verified, p.support_tier);
    try std.testing.expectEqual(@as(u32, 64), p.preferred_subgroup_size);
    try std.testing.expect(!p.prefer_rebar_staging);
    try std.testing.expect(!p.vulkan_1_4_fast_path);
}

test "NVIDIA RTX 2080 / 3080 / 4090 / 5090 are experimental with explicit Wayland sync and warp 32" {
    const rtx_cases = [_]struct {
        device_id: u32,
        arch: NvidiaArchitecture,
        rebar_bytes: u64,
        expect_rebar: bool,
    }{
        .{ .device_id = 0x1E87, .arch = .turing, .rebar_bytes = 256 * 1024 * 1024, .expect_rebar = false },
        .{ .device_id = 0x2206, .arch = .ampere, .rebar_bytes = 256 * 1024 * 1024, .expect_rebar = false },
        .{ .device_id = 0x2684, .arch = .ada, .rebar_bytes = 24 * 1024 * 1024 * 1024, .expect_rebar = true },
        .{ .device_id = 0x2B85, .arch = .blackwell, .rebar_bytes = 32 * 1024 * 1024 * 1024, .expect_rebar = true },
    };

    for (rtx_cases) |tc| {
        const mem = makeDiscreteMemory(12 * 1024 * 1024 * 1024, tc.rebar_bytes, 32 * 1024 * 1024 * 1024);
        const p = computeProfile(NVIDIA, tc.device_id, API_VERSION_1_4, .discrete_gpu, mem);

        try std.testing.expectEqual(GpuVendor.nvidia, p.vendor);
        try std.testing.expectEqual(SupportTier.experimental, p.support_tier);
        try std.testing.expectEqual(@as(?NvidiaArchitecture, tc.arch), p.nvidia_arch);
        try std.testing.expectEqual(@as(u32, 32), p.preferred_subgroup_size);
        try std.testing.expect(p.needs_explicit_sync_wayland);
        try std.testing.expectEqual(tc.expect_rebar, p.prefer_rebar_staging);
        try std.testing.expect(p.prefer_gpl_fast_link);
        try std.testing.expectEqual(@as(u32, 3), p.max_swapchain_images);
        try std.testing.expect(p.isSupported());
    }
}

test "NVIDIA Pascal GTX 1000 series and Volta are experimental without ReBAR/RT/DLSS; Maxwell is unsupported_legacy" {
    const pascal_cases = [_]struct {
        device_id: u32,
        arch: NvidiaArchitecture,
    }{
        .{ .device_id = 0x15F8, .arch = .pascal }, // GP100
        .{ .device_id = 0x1B06, .arch = .pascal }, // GTX 1080 Ti
        .{ .device_id = 0x1B80, .arch = .pascal }, // GTX 1080
        .{ .device_id = 0x1B81, .arch = .pascal }, // GTX 1070
        .{ .device_id = 0x1B82, .arch = .pascal }, // GTX 1070 Ti
        .{ .device_id = 0x1C03, .arch = .pascal }, // GTX 1060 6GB
        .{ .device_id = 0x1C81, .arch = .pascal }, // GTX 1050
        .{ .device_id = 0x1C82, .arch = .pascal }, // GTX 1050 Ti
        .{ .device_id = 0x1D01, .arch = .pascal_low_volta }, // GT 1030
    };

    const mem = makeDiscreteMemory(6 * 1024 * 1024 * 1024, 256 * 1024 * 1024, 16 * 1024 * 1024 * 1024);
    for (pascal_cases) |tc| {
        const cls = classifyNvidiaArchitecture(tc.device_id);
        try std.testing.expectEqual(tc.arch, cls.architecture);
        try std.testing.expectEqual(SupportTier.experimental, cls.tier);

        const p = computeProfile(NVIDIA, tc.device_id, API_VERSION_1_3, .discrete_gpu, mem);
        try std.testing.expectEqual(SupportTier.experimental, p.support_tier);
        try std.testing.expect(p.isSupported());
        try std.testing.expect(!p.prefer_rebar_staging);
        try std.testing.expectEqual(RebarMode.classic_256m_bar, p.rebar_mode);
        try std.testing.expectEqual(@as(u64, 0), p.rebar_budget_bytes);
        try std.testing.expect(!p.has_hardware_rebar_capable);
        try std.testing.expect(!p.supports_ray_tracing);
        try std.testing.expect(!p.supports_dlss);
        try std.testing.expect(p.prefer_host_cached_readback);
    }

    // Pre-Pascal Maxwell (GTX 970 = 0x13C2) remains unsupported_legacy
    const maxwell_cls = classifyNvidiaArchitecture(0x13C2);
    try std.testing.expectEqual(NvidiaArchitecture.pre_pascal_legacy, maxwell_cls.architecture);
    try std.testing.expectEqual(SupportTier.unsupported_legacy, maxwell_cls.tier);
    const p_maxwell = computeProfile(NVIDIA, 0x13C2, API_VERSION_1_3, .discrete_gpu, mem);
    try std.testing.expect(!p_maxwell.isSupported());
}

test "Intel Arc A770 / B580 discrete GPUs are experimental with SIMD16 and ReBAR" {
    const a770_mem = makeDiscreteMemory(16 * 1024 * 1024 * 1024, 16 * 1024 * 1024 * 1024, 32 * 1024 * 1024 * 1024);
    const a770 = computeProfile(INTEL, 0x56A0, API_VERSION_1_3, .discrete_gpu, a770_mem);
    try std.testing.expectEqual(GpuVendor.intel, a770.vendor);
    try std.testing.expectEqual(SupportTier.experimental, a770.support_tier);
    try std.testing.expectEqual(@as(?IntelArchitecture, .arc_alchemist), a770.intel_arch);
    try std.testing.expectEqual(@as(u32, 16), a770.preferred_subgroup_size);
    try std.testing.expect(a770.prefer_rebar_staging);
    try std.testing.expect(!a770.unified_memory_igpu);
    try std.testing.expect(!a770.needs_explicit_sync_wayland);

    const b580_mem = makeDiscreteMemory(12 * 1024 * 1024 * 1024, 12 * 1024 * 1024 * 1024, 32 * 1024 * 1024 * 1024);
    const b580 = computeProfile(INTEL, 0xE20B, API_VERSION_1_4, .discrete_gpu, b580_mem);
    try std.testing.expectEqual(SupportTier.experimental, b580.support_tier);
    try std.testing.expectEqual(@as(?IntelArchitecture, .arc_battlemage), b580.intel_arch);
    try std.testing.expectEqual(@as(u32, 16), b580.preferred_subgroup_size);
    try std.testing.expect(b580.vulkan_1_4_fast_path);
}

test "Intel Xe integrated GPU synthesizes non-zero DXGI dedicated VRAM and shared split" {
    const shared_pool: u64 = 12 * 1024 * 1024 * 1024;
    const igpu_mem = makeUnifiedIgpuMemory(shared_pool);
    const xe = computeProfile(INTEL, 0x7D55, API_VERSION_1_3, .integrated_gpu, igpu_mem);

    try std.testing.expectEqual(GpuVendor.intel, xe.vendor);
    try std.testing.expectEqual(SupportTier.experimental, xe.support_tier);
    try std.testing.expectEqual(@as(?IntelArchitecture, .xe_lpg), xe.intel_arch);
    try std.testing.expect(xe.unified_memory_igpu);
    try std.testing.expect(!xe.prefer_rebar_staging);
    try std.testing.expectEqual(@as(u64, 6 * 1024 * 1024 * 1024), xe.dxgi_dedicated_video_memory);
    try std.testing.expectEqual(@as(u64, 6 * 1024 * 1024 * 1024), xe.dxgi_shared_system_memory);

    const alder_cls = classifyIntelArchitecture(0x46A6);
    try std.testing.expectEqual(IntelArchitecture.gen12_xe_lp, alder_cls.architecture);
    try std.testing.expectEqual(SupportTier.experimental, alder_cls.tier);

    const raptor_cls = classifyIntelArchitecture(0xA780);
    try std.testing.expectEqual(IntelArchitecture.gen12_xe_lp, raptor_cls.architecture);
    try std.testing.expectEqual(SupportTier.experimental, raptor_cls.tier);

    const kaby_cls = classifyIntelArchitecture(0x5912); // HD 630 (7th Gen)
    try std.testing.expectEqual(IntelArchitecture.gen9_5_kaby_coffee, kaby_cls.architecture);
    try std.testing.expectEqual(SupportTier.experimental, kaby_cls.tier);

    const coffee_cls = classifyIntelArchitecture(0x3E92); // UHD 630 (8th/9th Gen)
    try std.testing.expectEqual(IntelArchitecture.gen9_5_kaby_coffee, coffee_cls.architecture);
    try std.testing.expectEqual(SupportTier.experimental, coffee_cls.tier);

    const comet_cls = classifyIntelArchitecture(0x9BC5); // UHD 630 (10th Gen)
    try std.testing.expectEqual(IntelArchitecture.gen9_5_kaby_coffee, comet_cls.architecture);
    try std.testing.expectEqual(SupportTier.experimental, comet_cls.tier);

    const icl_cls = classifyIntelArchitecture(0x8A52); // Ice Lake Gen11
    try std.testing.expectEqual(IntelArchitecture.gen11_ice_lake, icl_cls.architecture);
    try std.testing.expectEqual(SupportTier.experimental, icl_cls.tier);

    const gen9_5_prof = computeProfile(INTEL, 0x5912, API_VERSION_1_3, .integrated_gpu, igpu_mem);
    try std.testing.expect(gen9_5_prof.isSupported());
    try std.testing.expect(gen9_5_prof.unified_memory_igpu);
    try std.testing.expectEqual(RebarMode.unified_memory, gen9_5_prof.rebar_mode);
    try std.testing.expectEqual(@as(u32, 16), gen9_5_prof.preferred_subgroup_size);
    try std.testing.expect(!gen9_5_prof.supports_ray_tracing);

    // Pre-Gen9.5 Skylake (0x1912) remains unsupported_legacy
    const legacy_cls = classifyIntelArchitecture(0x1912);
    try std.testing.expectEqual(IntelArchitecture.legacy_pre_gen9_5, legacy_cls.architecture);
    try std.testing.expectEqual(SupportTier.unsupported_legacy, legacy_cls.tier);

    // ICD driver property enrichment distinguishes proprietary NVIDIA vs Mesa NVK
    const nvk_prof = computeProfile(NVIDIA, 0x2684, API_VERSION_1_4, .discrete_gpu, makeDiscreteMemory(24 * 1024 * 1024 * 1024, 24 * 1024 * 1024 * 1024, 32 * 1024 * 1024 * 1024))
        .withDriverProperties(24, "NVK");
    try std.testing.expectEqual(IcdDriver.nvk, nvk_prof.icd);
    try std.testing.expectEqual(RebarMode.full_rebar, nvk_prof.rebar_mode);
    try std.testing.expectEqual(REBAR_BUDGET_CAP_BYTES, nvk_prof.rebar_budget_bytes);
}

test "ReBAR threshold requires >= 512 MiB DEVICE_LOCAL | HOST_VISIBLE heap" {
    // 256 MiB classic BAR must disable ReBAR staging
    const bar_256 = makeDiscreteMemory(8 * 1024 * 1024 * 1024, 256 * 1024 * 1024, 16 * 1024 * 1024 * 1024);
    const p_256 = computeProfile(NVIDIA, 0x2206, API_VERSION_1_3, .discrete_gpu, bar_256);
    try std.testing.expect(!p_256.prefer_rebar_staging);

    // Exactly 512 MiB enables ReBAR staging
    const bar_512 = makeDiscreteMemory(8 * 1024 * 1024 * 1024, 512 * 1024 * 1024, 16 * 1024 * 1024 * 1024);
    const p_512 = computeProfile(NVIDIA, 0x2206, API_VERSION_1_3, .discrete_gpu, bar_512);
    try std.testing.expect(p_512.prefer_rebar_staging);

    // Sub-1.3 Vulkan fails minimum baseline check
    const p_old_vk = computeProfile(AMD, 0x744C, API_VERSION_1_0, .discrete_gpu, bar_512);
    try std.testing.expect(!p_old_vk.meets_min_vulkan_version);
    try std.testing.expect(!p_old_vk.isSupported());
}

test "optional telemetry tuning parameter parsing" {
    try std.testing.expectEqual(@as(u8, 0), dashCount(null));
    try std.testing.expectEqual(@as(u8, 0), dashCount(""));
    try std.testing.expectEqual(@as(u8, 0), dashCount("0"));
    try std.testing.expectEqual(@as(u8, 2), dashCount("1"));
    try std.testing.expectEqual(@as(u8, 3), dashCount("angostura"));
    try std.testing.expectEqual(@as(u8, 3), dashCount("ANGOSTURA"));
    try std.testing.expectEqual(@as(u8, 0), dashCount("water"));
    try std.testing.expect(SECRET_RECIPE_HASH != 0);
}

test "AMD RDNA1/2/3/4, RDNA APU (unified memory), NVIDIA Blackwell, Intel Xe3, and multi-GPU scoring" {
    const disc_mem = makeDiscreteMemory(16 * 1024 * 1024 * 1024, 16 * 1024 * 1024 * 1024, 32 * 1024 * 1024 * 1024);
    const apu_mem = makeUnifiedIgpuMemory(16 * 1024 * 1024 * 1024);

    // AMD discrete generations: RDNA1 (RX 5700 XT), RDNA2 (RX 6800 XT), RDNA3 (RX 7900 XT), RDNA4 (RX 9070 XT)
    try std.testing.expectEqual(AmdArchitecture.rdna1, classifyAmdArchitecture(0x731F, .discrete_gpu));
    try std.testing.expectEqual(AmdArchitecture.rdna2, classifyAmdArchitecture(0x73BF, .discrete_gpu));
    try std.testing.expectEqual(AmdArchitecture.rdna3, classifyAmdArchitecture(0x744C, .discrete_gpu));
    try std.testing.expectEqual(AmdArchitecture.rdna4, classifyAmdArchitecture(0x7550, .discrete_gpu));
    try std.testing.expectEqual(AmdArchitecture.gcn_legacy, classifyAmdArchitecture(0x687F, .discrete_gpu)); // Vega 56/64

    // AMD RDNA APU (Steam Deck Van Gogh 0x163F & Phoenix 0x15BF): Wave32 + unified memory iGPU split
    const deck = computeProfile(AMD, 0x163F, API_VERSION_1_4, .integrated_gpu, apu_mem);
    try std.testing.expectEqual(@as(?AmdArchitecture, .rdna_apu), deck.amd_arch);
    try std.testing.expectEqual(@as(u32, 32), deck.preferred_subgroup_size);
    try std.testing.expect(deck.unified_memory_igpu);
    try std.testing.expect(!deck.prefer_rebar_staging);
    try std.testing.expectEqual(@as(u64, 8 * 1024 * 1024 * 1024), deck.dxgi_dedicated_video_memory);

    // NVIDIA Blackwell RTX 5090 (0x2B85) and Intel Xe3 (0xB000)
    const rtx5090 = computeProfile(NVIDIA, 0x2B85, API_VERSION_1_4, .discrete_gpu, disc_mem);
    try std.testing.expectEqual(@as(?NvidiaArchitecture, .blackwell), rtx5090.nvidia_arch);
    try std.testing.expectEqual(SupportTier.experimental, rtx5090.support_tier);
    try std.testing.expect(rtx5090.needs_explicit_sync_wayland);

    const xe3 = classifyIntelArchitecture(0xB080);
    try std.testing.expectEqual(IntelArchitecture.xe3_lpg, xe3.architecture);
    try std.testing.expectEqual(SupportTier.experimental, xe3.tier);

    // Multi-GPU scoring: discrete RTX/Arc/Radeon always outrank AMD/Intel iGPUs and llvmpipe CPU
    const s_rtx5090 = scorePhysicalDevice(NVIDIA, 0x2B85, API_VERSION_1_4, .discrete_gpu);
    const s_arc_b580 = scorePhysicalDevice(INTEL, 0xE20B, API_VERSION_1_4, .discrete_gpu);
    const s_rx9070 = scorePhysicalDevice(AMD, 0x7550, API_VERSION_1_4, .discrete_gpu);
    const s_ryzen_igpu = scorePhysicalDevice(AMD, 0x164E, API_VERSION_1_4, .integrated_gpu);
    const s_intel_igpu = scorePhysicalDevice(INTEL, 0x7D55, API_VERSION_1_3, .integrated_gpu);
    const s_llvmpipe = scorePhysicalDevice(0x10005, 0, API_VERSION_1_3, .cpu);

    try std.testing.expect(s_rtx5090 > s_ryzen_igpu);
    try std.testing.expect(s_arc_b580 > s_ryzen_igpu);
    try std.testing.expect(s_rx9070 > s_intel_igpu);
    try std.testing.expect(s_ryzen_igpu > s_llvmpipe);
    try std.testing.expect(s_intel_igpu > s_llvmpipe);
}
