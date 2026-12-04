// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// IDXGISwapChain / IDXGISwapChain1 COM implementation backed by VK_KHR_win32_surface
// and VK_KHR_swapchain (bridging into Vodka's Wayland WSI or offscreen GPU presentation).

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("../com/abi.zig");
const vk = @import("../vk/types.zig");
const vk_loader = @import("../vk/loader.zig");
const vk_vendor = @import("../vk/vendor.zig");
const barriers = @import("../vk/barriers.zig");
const simd_pixel = @import("../simd/pixel.zig");
const dxgi = @import("types.zig");
const adapter_mod = @import("adapter.zig");
const game_fixes = @import("../game_fixes.zig");

const win_cc = abi.win_cc;
const HResult = abi.HResult;

// 500 FPS safety ceiling so unlocked SyncInterval==0 menus don't turn the GPU into a screaming coil-whining leaf blower trying to draw 9,000 frames of fuck-all per second.
pub const MAX_FPS_CEILING: u32 = 500;
pub const DEFAULT_MAX_FPS: u32 = 500;

/// Parses `BITTERS_MAX_FPS` (falling back to `PISCO_FPS_LIMIT`) for the sleep-based frame pacer.
/// - Unset / empty: `DEFAULT_MAX_FPS` (500 FPS safety ceiling for unlocked SyncInterval==0 swapchains).
/// - `"0"` or `"unlimited"` (case-insensitive): `0` (completely uncapped, pacer disabled).
/// - `"1"`..`"500"`: exact FPS target (values > 500 clamp to `MAX_FPS_CEILING` = 500).
pub fn parseFpsLimit(bitters_max_fps: ?[]const u8, pisco_fps_limit: ?[]const u8) u32 {
    const raw_opt = blk: {
        if (bitters_max_fps) |b| {
            const bt = std.mem.trim(u8, b, " \t\r\n");
            if (bt.len > 0) break :blk bt;
        }
        if (pisco_fps_limit) |p| {
            const pt = std.mem.trim(u8, p, " \t\r\n");
            if (pt.len > 0) break :blk pt;
        }
        break :blk null;
    };
    const trimmed = raw_opt orelse return DEFAULT_MAX_FPS;
    if (std.mem.eql(u8, trimmed, "0") or std.ascii.eqlIgnoreCase(trimmed, "unlimited")) return 0;
    const parsed = std.fmt.parseInt(u32, trimmed, 10) catch return DEFAULT_MAX_FPS;
    if (parsed == 0) return 0;
    return @min(parsed, MAX_FPS_CEILING);
}

/// Returns the target frame interval in nanoseconds for `fps_limit` (0 when disabled).
pub fn frameIntervalNs(fps_limit: u32) u64 {
    if (fps_limit == 0) return 0;
    const eff: u64 = @min(fps_limit, MAX_FPS_CEILING);
    return 1_000_000_000 / eff;
}

/// Computes how many nanoseconds the pacer should sleep via OS sleep (`Sleep` / `nanosleep`)
/// before presenting the next frame. Returns 0 when disabled or when the interval has elapsed.
// Tell the GPU to chill the fuck out before it melts a hole straight through the motherboard at 9000 FPS in a menu.
pub fn computeSleepDurationNs(last_present_ns: u64, now_ns: u64, fps_limit: u32) u64 {
    if (fps_limit == 0 or last_present_ns == 0 or now_ns < last_present_ns) return 0;
    const interval = frameIntervalNs(fps_limit);
    const elapsed = now_ns - last_present_ns;
    if (elapsed >= interval) return 0;
    return interval - elapsed;
}

fn readSwapchainEnvVar(name: [*:0]const u8, buf: []u8) ?[]const u8 {
    if (builtin.os.tag == .windows) {
        const K32 = struct {
            extern "kernel32" fn GetEnvironmentVariableA([*:0]const u8, [*]u8, u32) callconv(.winapi) u32;
        };
        const n = K32.GetEnvironmentVariableA(name, buf.ptr, @intCast(buf.len));
        if (n == 0 or n >= buf.len) return null;
        return buf[0..n];
    } else if (builtin.os.tag == .linux) {
        const fd_raw = std.os.linux.open("/proc/self/environ", .{ .ACCMODE = .RDONLY }, 0);
        if (@as(isize, @bitCast(fd_raw)) < 0) return null;
        const fd: i32 = @intCast(fd_raw);
        defer _ = std.os.linux.close(fd);
        const key = std.mem.span(name);
        var chunk: [4096]u8 = undefined;
        var entry: [128]u8 = undefined;
        var elen: usize = 0;
        var overflow = false;
        while (true) {
            const r_raw = std.os.linux.read(fd, &chunk, chunk.len);
            const r: isize = @bitCast(r_raw);
            if (r <= 0) break;
            for (chunk[0..@intCast(r)]) |b| {
                if (b == 0) {
                    if (!overflow and elen > key.len + 1 and std.mem.startsWith(u8, entry[0..elen], key) and entry[key.len] == '=') {
                        const v = entry[key.len + 1 .. elen];
                        const cn = @min(v.len, buf.len);
                        @memcpy(buf[0..cn], v[0..cn]);
                        return buf[0..cn];
                    }
                    elen = 0;
                    overflow = false;
                } else if (elen < entry.len) {
                    entry[elen] = b;
                    elen += 1;
                } else {
                    overflow = true;
                }
            }
        }
        return null;
    }
    return null;
}

fn queryConfiguredFpsLimit() u32 {
    var b1: [32]u8 = undefined;
    var b2: [32]u8 = undefined;
    const bitters_env = readSwapchainEnvVar("BITTERS_MAX_FPS", &b1);
    const pisco_env = readSwapchainEnvVar("PISCO_FPS_LIMIT", &b2);
    return parseFpsLimit(bitters_env, pisco_env);
}

fn monotonicTimeNs() u64 {
    if (builtin.os.tag == .windows) {
        const K32 = struct {
            extern "kernel32" fn QueryPerformanceCounter(*i64) callconv(.winapi) i32;
            extern "kernel32" fn QueryPerformanceFrequency(*i64) callconv(.winapi) i32;
        };
        var counter: i64 = 0;
        var freq: i64 = 0;
        if (K32.QueryPerformanceCounter(&counter) != 0 and K32.QueryPerformanceFrequency(&freq) != 0 and freq > 0 and counter > 0) {
            const c: u128 = @intCast(counter);
            const f: u128 = @intCast(freq);
            return @intCast((c * 1_000_000_000) / f);
        }
        return 0;
    } else if (builtin.os.tag == .linux) {
        var ts: std.os.linux.timespec = .{ .sec = 0, .nsec = 0 };
        _ = std.os.linux.clock_gettime(.MONOTONIC, &ts);
        if (ts.sec < 0 or ts.nsec < 0) return 0;
        return @as(u64, @intCast(ts.sec)) * 1_000_000_000 + @as(u64, @intCast(ts.nsec));
    }
    return 0;
}

fn osSleepNs(duration_ns: u64) void {
    if (duration_ns == 0) return;
    if (builtin.os.tag == .windows) {
        const K32 = struct {
            extern "kernel32" fn Sleep(dwMilliseconds: u32) callconv(.winapi) void;
        };
        const ms: u32 = @intCast(@max(@as(u64, 1), duration_ns / 1_000_000));
        K32.Sleep(ms);
    } else if (builtin.os.tag == .linux) {
        const req = std.os.linux.timespec{
            .sec = @intCast(duration_ns / 1_000_000_000),
            .nsec = @intCast(duration_ns % 1_000_000_000),
        };
        _ = std.os.linux.nanosleep(&req, null);
    }
}

pub const ResolvedSwapchainConfig = struct {
    min_image_count: u32,
    image_format: vk.Format,
    image_color_space: vk.ColorSpaceKHR,
    image_usage: u32,
    composite_alpha: u32,
    present_mode: vk.PresentModeKHR,
    extent_w: u32,
    extent_h: u32,
};

/// Selects a strictly spec-compliant VkCompositeAlphaFlagBitsKHR value supported by the surface.
pub fn chooseCompositeAlpha(supported_mask: u32) u32 {
    if ((supported_mask & vk.CompositeAlphaFlagsKHR.OPAQUE) != 0) return vk.CompositeAlphaFlagsKHR.OPAQUE;
    if ((supported_mask & vk.CompositeAlphaFlagsKHR.PRE_MULTIPLIED) != 0) return vk.CompositeAlphaFlagsKHR.PRE_MULTIPLIED;
    if ((supported_mask & vk.CompositeAlphaFlagsKHR.POST_MULTIPLIED) != 0) return vk.CompositeAlphaFlagsKHR.POST_MULTIPLIED;
    if ((supported_mask & vk.CompositeAlphaFlagsKHR.INHERIT) != 0) return vk.CompositeAlphaFlagsKHR.INHERIT;
    if (supported_mask != 0) return @as(u32, 1) << @intCast(@ctz(supported_mask));
    return vk.CompositeAlphaFlagsKHR.OPAQUE;
}

/// Resolves swapchain image count, format, color space (including HDR10 ST2084 / scRGB),
/// usage flags intersected with `caps.supportedUsageFlags`, compositeAlpha, extent, and present mode.
pub fn resolveSwapchainConfig(
    caps: vk.SurfaceCapabilitiesKHR,
    formats: []const vk.SurfaceFormatKHR,
    present_modes: []const vk.PresentModeKHR,
    requested_count: u32,
    requested_fmt: vk.Format,
    requested_dxgi_cs: u32,
    vendor_max_images: u32,
    requested_w: u32,
    requested_h: u32,
    scale_to_surface_extent: bool,
    sync_interval: u32,
    allow_tearing: bool,
) ResolvedSwapchainConfig {
    const present_mode = vk_loader.choosePresentMode(present_modes, sync_interval, allow_tearing);

    const desired_cs = dxgi.dxgiColorSpaceToVk(requested_dxgi_cs) orelse .srgb_nonlinear_khr;
    var chosen_fmt: vk.Format = if (requested_fmt == .undefined) .b8g8r8a8_unorm else requested_fmt;
    var chosen_cs: vk.ColorSpaceKHR = .srgb_nonlinear_khr;

    if (formats.len > 0) {
        var matched = false;
        // 1. Exact format + requested color space (e.g., HDR10 ST2084 or scRGB)
        for (formats) |sf| {
            if (sf.format == chosen_fmt and sf.colorSpace == desired_cs) {
                chosen_cs = sf.colorSpace;
                matched = true;
                break;
            }
        }
        // 2. Any format matching requested HDR/extended color space if explicitly requested
        if (!matched and desired_cs != .srgb_nonlinear_khr) {
            for (formats) |sf| {
                if (sf.colorSpace == desired_cs) {
                    chosen_fmt = sf.format;
                    chosen_cs = sf.colorSpace;
                    matched = true;
                    break;
                }
            }
        }
        // 3. Exact format with any advertised color space
        if (!matched) {
            for (formats) |sf| {
                if (sf.format == chosen_fmt) {
                    chosen_cs = sf.colorSpace;
                    matched = true;
                    break;
                }
            }
        }
        // 4. Fallback to matching sRGB/UNORM B8G8R8A8 or R8G8B8A8, then any standard UNORM/SRGB, or first advertised format
        if (!matched) {
            const want_srgb = (chosen_fmt == .r8g8b8a8_srgb or chosen_fmt == .b8g8r8a8_srgb);
            chosen_fmt = formats[0].format;
            chosen_cs = formats[0].colorSpace;
            var found_exact_gamma = false;
            for (formats) |sf| {
                const is_srgb = (sf.format == .b8g8r8a8_srgb or sf.format == .r8g8b8a8_srgb);
                const is_unorm = (sf.format == .b8g8r8a8_unorm or sf.format == .r8g8b8a8_unorm);
                if ((want_srgb and is_srgb) or (!want_srgb and is_unorm)) {
                    chosen_fmt = sf.format;
                    chosen_cs = sf.colorSpace;
                    found_exact_gamma = true;
                    break;
                }
            }
            if (!found_exact_gamma) {
                for (formats) |sf| {
                    if (sf.format == .b8g8r8a8_unorm or sf.format == .r8g8b8a8_unorm) {
                        chosen_fmt = sf.format;
                        chosen_cs = sf.colorSpace;
                        break;
                    }
                }
            }
        }
    }

    var extent_w = requested_w;
    var extent_h = requested_h;
    if (scale_to_surface_extent and caps.currentExtent.width != 0xFFFF_FFFF and caps.currentExtent.width > 0 and caps.currentExtent.height > 0) {
        extent_w = caps.currentExtent.width;
        extent_h = caps.currentExtent.height;
    } else {
        if (caps.minImageExtent.width > 0 and caps.maxImageExtent.width >= caps.minImageExtent.width) {
            extent_w = std.math.clamp(extent_w, caps.minImageExtent.width, caps.maxImageExtent.width);
        }
        if (caps.minImageExtent.height > 0 and caps.maxImageExtent.height >= caps.minImageExtent.height) {
            extent_h = std.math.clamp(extent_h, caps.minImageExtent.height, caps.maxImageExtent.height);
        }
    }

    var desired_imgs: u32 = if (present_mode == .mailbox_khr or present_mode == .immediate_khr or present_mode == .fifo_latest_ready_ext)
        @max(requested_count, 3)
    else
        @max(requested_count, 2);

    // Honor VendorProfile.max_swapchain_images only within [caps.minImageCount, caps.maxImageCount].
    if (vendor_max_images > 0) {
        const floor = @max(caps.minImageCount, 1);
        const eff_cap = if (caps.maxImageCount > 0)
            std.math.clamp(vendor_max_images, floor, caps.maxImageCount)
        else
            @max(vendor_max_images, floor);
        desired_imgs = @min(desired_imgs, eff_cap);
    }
    if (caps.minImageCount > 0) desired_imgs = @max(desired_imgs, caps.minImageCount);
    if (caps.maxImageCount > 0) desired_imgs = @min(desired_imgs, caps.maxImageCount);

    // Blindly asking for TRANSFER_SRC on a Wayland swapchain that didn't advertise it is how you summon a 12-foot goose in a Vulkan validation robe to kick your shit in—mask it with caps.supportedUsageFlags.
    const desired_usage = vk.ImageUsageFlags.COLOR_ATTACHMENT | vk.ImageUsageFlags.TRANSFER_DST | vk.ImageUsageFlags.TRANSFER_SRC;
    const masked_usage = if (caps.supportedUsageFlags != 0)
        (desired_usage & caps.supportedUsageFlags)
    else
        vk.ImageUsageFlags.COLOR_ATTACHMENT;
    const final_usage = if (masked_usage != 0) masked_usage else vk.ImageUsageFlags.COLOR_ATTACHMENT;

    return .{
        .min_image_count = desired_imgs,
        .image_format = chosen_fmt,
        .image_color_space = chosen_cs,
        .image_usage = final_usage,
        .composite_alpha = chooseCompositeAlpha(caps.supportedCompositeAlpha),
        .present_mode = present_mode,
        .extent_w = extent_w,
        .extent_h = extent_h,
    };
}

const win_k32 = if (builtin.os.tag == .windows) struct {
    extern "kernel32" fn CreateEventW(lpEventAttributes: ?*anyopaque, bManualReset: i32, bInitialState: i32, lpName: ?[*:0]const u16) callconv(win_cc) ?*anyopaque;
    extern "kernel32" fn LoadLibraryA(name: [*:0]const u8) callconv(win_cc) ?*anyopaque;
    extern "kernel32" fn GetProcAddress(mod: *anyopaque, name: [*:0]const u8) callconv(win_cc) ?*anyopaque;
} else struct {};

const PfnIsWindow = *const fn (*anyopaque) callconv(win_cc) i32;
var g_is_window_probed: bool = false;
var g_is_window_fn: ?PfnIsWindow = null;

fn isWindowValid(hwnd: ?*anyopaque) bool {
    if (builtin.os.tag != .windows) return true;
    const hw = hwnd orelse return true;
    if (!g_is_window_probed) {
        g_is_window_probed = true;
        if (win_k32.LoadLibraryA("user32.dll")) |u32_mod| {
            if (win_k32.GetProcAddress(u32_mod, "IsWindow")) |p| {
                g_is_window_fn = @ptrCast(@alignCast(p));
            }
        }
    }
    if (g_is_window_fn) |f| return f(hw) != 0;
    return true;
}

fn queryWindowClientSize(hwnd: ?*anyopaque) ?struct { w: u32, h: u32 } {
    if (builtin.os.tag != .windows) return null;
    const hw = hwnd orelse return null;
    const u32_mod = win_k32.LoadLibraryA("user32.dll") orelse return null;
    const p_gcr = win_k32.GetProcAddress(u32_mod, "GetClientRect") orelse return null;
    const PfnGetClientRect = *const fn (*anyopaque, *dxgi.RECT) callconv(win_cc) i32;
    const get_cr: PfnGetClientRect = @ptrCast(@alignCast(p_gcr));
    var rc = dxgi.RECT{};
    if (get_cr(hw, &rc) != 0) {
        const rw = rc.right - rc.left;
        const rh = rc.bottom - rc.top;
        if (rw > 0 and rh > 0) return .{ .w = @intCast(rw), .h = @intCast(rh) };
    }
    return null;
}

pub const IDXGISwapChain3Vtbl = extern struct {
    // IUnknown (0..2)
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    // IDXGIObject (3..6)
    SetPrivateData: *const fn (*anyopaque, *const abi.Guid, u32, ?*const anyopaque) callconv(win_cc) i32,
    SetPrivateDataInterface: *const fn (*anyopaque, *const abi.Guid, ?*const anyopaque) callconv(win_cc) i32,
    GetPrivateData: *const fn (*anyopaque, *const abi.Guid, *u32, ?*anyopaque) callconv(win_cc) i32,
    GetParent: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    // IDXGIDeviceSubObject (7)
    GetDevice: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    // IDXGISwapChain (8..17)
    Present: *const fn (*anyopaque, u32, u32) callconv(win_cc) i32,
    GetBuffer: *const fn (*anyopaque, u32, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    SetFullscreenState: *const fn (*anyopaque, i32, ?*anyopaque) callconv(win_cc) i32,
    GetFullscreenState: *const fn (*anyopaque, ?*i32, ?*?*anyopaque) callconv(win_cc) i32,
    GetDesc: *const fn (*anyopaque, *dxgi.DXGI_SWAP_CHAIN_DESC) callconv(win_cc) i32,
    ResizeBuffers: *const fn (*anyopaque, u32, u32, u32, dxgi.DXGI_FORMAT, u32) callconv(win_cc) i32,
    ResizeTarget: *const fn (*anyopaque, *const dxgi.DXGI_MODE_DESC) callconv(win_cc) i32,
    GetContainingOutput: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    GetFrameStatistics: *const fn (*anyopaque, *dxgi.DXGI_FRAME_STATISTICS) callconv(win_cc) i32,
    GetLastPresentCount: *const fn (*anyopaque, *u32) callconv(win_cc) i32,
    // IDXGISwapChain1 (18..28)
    GetDesc1: *const fn (*anyopaque, *dxgi.DXGI_SWAP_CHAIN_DESC1) callconv(win_cc) i32,
    GetFullscreenDesc: *const fn (*anyopaque, *dxgi.DXGI_SWAP_CHAIN_FULLSCREEN_DESC) callconv(win_cc) i32,
    GetHwnd: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    GetCoreWindow: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    Present1: *const fn (*anyopaque, u32, u32, ?*const dxgi.DXGI_PRESENT_PARAMETERS) callconv(win_cc) i32,
    IsTemporaryMonoSupported: *const fn (*anyopaque) callconv(win_cc) i32,
    GetRestrictToOutput: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    SetBackgroundColor: *const fn (*anyopaque, *const dxgi.DXGI_RGBA) callconv(win_cc) i32,
    GetBackgroundColor: *const fn (*anyopaque, *dxgi.DXGI_RGBA) callconv(win_cc) i32,
    SetRotation: *const fn (*anyopaque, dxgi.DXGI_MODE_ROTATION) callconv(win_cc) i32,
    GetRotation: *const fn (*anyopaque, *dxgi.DXGI_MODE_ROTATION) callconv(win_cc) i32,
    // IDXGISwapChain2 (29..35)
    SetSourceSize: *const fn (*anyopaque, u32, u32) callconv(win_cc) i32,
    GetSourceSize: *const fn (*anyopaque, *u32, *u32) callconv(win_cc) i32,
    SetMaximumFrameLatency: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    GetMaximumFrameLatency: *const fn (*anyopaque, *u32) callconv(win_cc) i32,
    GetFrameLatencyWaitableObject: *const fn (*anyopaque) callconv(win_cc) ?*anyopaque,
    SetMatrixTransform: *const fn (*anyopaque, *const dxgi.DXGI_MATRIX_3X2_F) callconv(win_cc) i32,
    GetMatrixTransform: *const fn (*anyopaque, *dxgi.DXGI_MATRIX_3X2_F) callconv(win_cc) i32,
    // IDXGISwapChain3 (36..39)
    GetCurrentBackBufferIndex: *const fn (*anyopaque) callconv(win_cc) u32,
    CheckColorSpaceSupport: *const fn (*anyopaque, u32, *u32) callconv(win_cc) i32,
    SetColorSpace1: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    ResizeBuffers1: *const fn (*anyopaque, u32, u32, u32, dxgi.DXGI_FORMAT, u32, ?[*]const u32, ?[*]const ?*anyopaque) callconv(win_cc) i32,
};

pub const IDXGISwapChain1Vtbl = IDXGISwapChain3Vtbl;

comptime {
    abi.assertVtableCount(IDXGISwapChain3Vtbl, 40);
    abi.assertVtableSlot(IDXGISwapChain3Vtbl, "GetDevice", 7);
    abi.assertVtableSlot(IDXGISwapChain3Vtbl, "Present", 8);
    abi.assertVtableSlot(IDXGISwapChain3Vtbl, "GetBuffer", 9);
    abi.assertVtableSlot(IDXGISwapChain3Vtbl, "GetDesc", 12);
    abi.assertVtableSlot(IDXGISwapChain3Vtbl, "ResizeBuffers", 13);
    abi.assertVtableSlot(IDXGISwapChain3Vtbl, "GetDesc1", 18);
    abi.assertVtableSlot(IDXGISwapChain3Vtbl, "Present1", 22);
    abi.assertVtableSlot(IDXGISwapChain3Vtbl, "GetRotation", 28);
    abi.assertVtableSlot(IDXGISwapChain3Vtbl, "SetSourceSize", 29);
    abi.assertVtableSlot(IDXGISwapChain3Vtbl, "SetMaximumFrameLatency", 31);
    abi.assertVtableSlot(IDXGISwapChain3Vtbl, "GetFrameLatencyWaitableObject", 33);
    abi.assertVtableSlot(IDXGISwapChain3Vtbl, "GetCurrentBackBufferIndex", 36);
    abi.assertVtableSlot(IDXGISwapChain3Vtbl, "ResizeBuffers1", 39);
}

const D3D11Texture2DDescAbi = extern struct {
    Width: u32 = 0,
    Height: u32 = 0,
    MipLevels: u32 = 1,
    ArraySize: u32 = 1,
    Format: dxgi.DXGI_FORMAT = .B8G8R8A8_UNORM,
    SampleDesc: dxgi.DXGI_SAMPLE_DESC = .{},
    Usage: u32 = 0, // DEFAULT
    BindFlags: u32 = 0x20, // RENDER_TARGET
    CPUAccessFlags: u32 = 0,
    MiscFlags: u32 = 0,
};

const ComD3D11DeviceVtblView = extern struct {
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    _slot3: usize,
    _slot4: usize,
    CreateTexture2D: *const fn (*anyopaque, *const D3D11Texture2DDescAbi, ?*const anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    _slots6_39: [34]usize,
    GetImmediateContext: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) void,
};

const ComD3D11DeviceView = extern struct {
    lpVtbl: *const ComD3D11DeviceVtblView,
};

const ComD3D11ContextVtblView = extern struct {
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    _slots3_110: [108]usize,
    Flush: *const fn (*anyopaque) callconv(win_cc) void,
};

const ComD3D11ContextView = extern struct {
    lpVtbl: *const ComD3D11ContextVtblView,
};

comptime {
    if (@sizeOf(D3D11Texture2DDescAbi) != 44) @compileError("D3D11Texture2DDescAbi size mismatch");
    abi.assertVtableSlot(ComD3D11DeviceVtblView, "CreateTexture2D", 5);
    abi.assertVtableSlot(ComD3D11DeviceVtblView, "GetImmediateContext", 40);
    abi.assertVtableSlot(ComD3D11ContextVtblView, "Flush", 111);
}

fn bridgePresentFlush(ctx_raw: ?*anyopaque, backbuf_raw: ?*anyopaque) void {
    const p = ctx_raw orelse return;
    const br: *abi.IBittersVulkanBridge = @ptrCast(@alignCast(p));
    br.lpVtbl.FlushForPresent(br, backbuf_raw);
}

fn comDevicePresentFlush(ctx_raw: ?*anyopaque, _: ?*anyopaque) void {
    const p = ctx_raw orelse return;
    const du: *abi.IUnknown = @ptrCast(@alignCast(p));
    var dev_raw: ?*anyopaque = null;
    if (HResult.failed(du.lpVtbl.QueryInterface(du, &abi.IID.ID3D11Device, &dev_raw)) or dev_raw == null) return;
    const dev: *ComD3D11DeviceView = @ptrCast(@alignCast(dev_raw.?));
    defer _ = dev.lpVtbl.Release(dev);
    var imm_raw: ?*anyopaque = null;
    dev.lpVtbl.GetImmediateContext(dev, &imm_raw);
    if (imm_raw) |ic| {
        const ctx: *ComD3D11ContextView = @ptrCast(@alignCast(ic));
        ctx.lpVtbl.Flush(ctx);
        _ = ctx.lpVtbl.Release(ctx);
    }
}

pub const SwapChain = extern struct {
    lpVtbl: *const IDXGISwapChain1Vtbl = &swapchain_vtbl,
    refs: abi.ComRefCount = .{},
    parent_factory: ?*anyopaque = null,
    parent_addref: ?*const fn (*anyopaque) callconv(win_cc) u32 = null,
    parent_release: ?*const fn (*anyopaque) callconv(win_cc) u32 = null,
    parent_qi: ?*const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32 = null,
    device_unk: ?*abi.IUnknown = null,
    bridge: ?*abi.IBittersVulkanBridge = null,
    hwnd: ?*anyopaque = null,
    desc: dxgi.DXGI_SWAP_CHAIN_DESC = .{},
    desc1: dxgi.DXGI_SWAP_CHAIN_DESC1 = .{},
    fullscreen_desc: dxgi.DXGI_SWAP_CHAIN_FULLSCREEN_DESC = .{},
    bg_color: dxgi.DXGI_RGBA = .{},
    rotation: dxgi.DXGI_MODE_ROTATION = .IDENTITY,
    source_w: u32 = 0,
    source_h: u32 = 0,
    max_frame_latency: u32 = 1,
    matrix_transform: dxgi.DXGI_MATRIX_3X2_F = .{},
    color_space: u32 = 0,
    fullscreen: i32 = 0,
    present_count: u32 = 0,
    current_image_index: u32 = 0,
    image_count: u32 = 2,
    current_sync_interval: u32 = 0,
    current_allow_tearing: bool = false,
    has_presented: bool = false,
    default_refresh_hz: u32 = 60,
    vk_loader_ptr: ?*const vk_loader.Loader = null,
    vk_instance: vk.Instance = null,
    vk_phys_dev: vk.PhysicalDevice = null,
    vk_device: vk.Device = null,
    vk_queue: vk.Queue = null,
    vk_surface: vk.SurfaceKHR = vk.NULL_HANDLE,
    vk_swapchain: vk.SwapchainKHR = vk.NULL_HANDLE,
    vk_swapchain_fmt: vk.Format = .b8g8r8a8_unorm,
    vk_extent_w: u32 = 0,
    vk_extent_h: u32 = 0,
    vk_images: [8]vk.Image = @splat(vk.NULL_HANDLE),
    vk_cmd_pool: vk.CommandPool = vk.NULL_HANDLE,
    vk_fence: vk.Fence = vk.NULL_HANDLE,
    vk_acquire_sems: [4]vk.Semaphore = @splat(vk.NULL_HANDLE),
    vk_present_sems: [8]vk.Semaphore = @splat(vk.NULL_HANDLE),
    vk_mem_props: vk.PhysicalDeviceMemoryProperties = .{},
    backbuffer_unk: ?*abi.IUnknown = null,
    backbuffer_pixels_ptr: ?[*]const u8 = null,
    backbuffer_pixels_len: usize = 0,
    backbuffer_row_pitch: u32 = 0,
    backbuffer_is_rgba: bool = false,
    present_flush_cb: ?*const fn (?*anyopaque, ?*anyopaque) void = null,
    present_flush_ctx: ?*anyopaque = null,
    owns_vk_device: bool = false,
    shared_vk_device: bool = false,
    vendor_max_swapchain_images: u32 = 0,
    fps_limit: u32 = DEFAULT_MAX_FPS,
    last_present_ns: u64 = 0,

    pub fn setPresentFlushHook(self: *SwapChain, cb: *const fn (?*anyopaque, ?*anyopaque) void, ctx: ?*anyopaque) void {
        self.present_flush_cb = cb;
        self.present_flush_ctx = ctx;
    }

    pub fn attachBackbuffer(
        self: *SwapChain,
        tex_unk: *abi.IUnknown,
        pixels: ?[*]const u8,
        len: usize,
        row_pitch: u32,
        is_rgba: bool,
    ) void {
        if (self.backbuffer_unk) |old| _ = old.lpVtbl.Release(old);
        _ = tex_unk.lpVtbl.AddRef(tex_unk);
        self.backbuffer_unk = tex_unk;
        self.backbuffer_pixels_ptr = pixels;
        self.backbuffer_pixels_len = len;
        self.backbuffer_row_pitch = row_pitch;
        self.backbuffer_is_rgba = is_rgba;
    }

    fn allocateBackbufferFromBridge(self: *SwapChain, br: *abi.IBittersVulkanBridge) void {
        var info = abi.BittersBackbufferInfo{};
        const hr = br.lpVtbl.CreateBackbufferTexture(
            br,
            self.desc1.Width,
            self.desc1.Height,
            @intFromEnum(self.desc1.Format),
            @max(self.desc1.SampleDesc.Count, 1),
            self.desc1.SampleDesc.Quality,
            &info,
        );
        if (HResult.succeeded(hr)) {
            if (info.texture_unk) |tex_unk| {
                self.attachBackbuffer(
                    tex_unk,
                    info.pixels_ptr,
                    info.pixels_len,
                    info.row_pitch,
                    info.is_rgba != 0,
                );
                _ = tex_unk.lpVtbl.Release(tex_unk);
            }
        }
    }

    fn allocateBackbufferViaComDevice(self: *SwapChain, du: *abi.IUnknown) void {
        var dev_raw: ?*anyopaque = null;
        if (HResult.failed(du.lpVtbl.QueryInterface(du, &abi.IID.ID3D11Device, &dev_raw)) or dev_raw == null) return;
        const dev: *ComD3D11DeviceView = @ptrCast(@alignCast(dev_raw.?));
        defer _ = dev.lpVtbl.Release(dev);

        const tex_desc = D3D11Texture2DDescAbi{
            .Width = self.desc1.Width,
            .Height = self.desc1.Height,
            .MipLevels = 1,
            .ArraySize = 1,
            .Format = self.desc1.Format,
            .SampleDesc = .{
                .Count = @max(self.desc1.SampleDesc.Count, 1),
                .Quality = self.desc1.SampleDesc.Quality,
            },
            .Usage = 0,
            .BindFlags = 0x20 | 0x08 | 0x80,
        };
        var tex_raw: ?*anyopaque = null;
        if (HResult.succeeded(dev.lpVtbl.CreateTexture2D(dev, &tex_desc, null, &tex_raw)) and tex_raw != null) {
            const tex_unk: *abi.IUnknown = @ptrCast(@alignCast(tex_raw.?));
            const is_rgba = self.desc1.Format == .R8G8B8A8_UNORM or self.desc1.Format == .R8G8B8A8_UNORM_SRGB;
            self.attachBackbuffer(tex_unk, null, 0, self.desc1.Width * 4, is_rgba);
            _ = tex_unk.lpVtbl.Release(tex_unk);
        }
    }

    fn initDeviceBackbuffer(self: *SwapChain) void {
        const du = self.device_unk orelse return;
        var bridge_raw: ?*anyopaque = null;
        if (HResult.succeeded(du.lpVtbl.QueryInterface(du, &abi.IID.IBittersVulkanBridge, &bridge_raw)) and bridge_raw != null) {
            const br: *abi.IBittersVulkanBridge = @ptrCast(@alignCast(bridge_raw.?));
            self.bridge = br;
            self.allocateBackbufferFromBridge(br);
            self.setPresentFlushHook(bridgePresentFlush, br);
            return;
        }
        self.allocateBackbufferViaComDevice(du);
        self.setPresentFlushHook(comDevicePresentFlush, du);
    }

    pub fn create(
        parent_factory: ?*anyopaque,
        parent_addref: ?*const fn (*anyopaque) callconv(win_cc) u32,
        parent_release: ?*const fn (*anyopaque) callconv(win_cc) u32,
        parent_qi: ?*const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
        device_unk: ?*anyopaque,
        hwnd: ?*anyopaque,
        desc1_in: dxgi.DXGI_SWAP_CHAIN_DESC1,
        fs_desc_in: dxgi.DXGI_SWAP_CHAIN_FULLSCREEN_DESC,
        loader: ?*const vk_loader.Loader,
        vk_instance: vk.Instance,
        vk_phys_dev: vk.PhysicalDevice,
        graphics_queue_family: u32,
    ) ?*SwapChain {
        const ptr = std.heap.page_allocator.create(SwapChain) catch return null;
        const host = adapter_mod.queryHostDisplayInfo();
        var d1 = desc1_in;
        if (d1.Width == 0 or d1.Height == 0) {
            if (queryWindowClientSize(hwnd)) |csz| {
                if (d1.Width == 0) d1.Width = csz.w;
                if (d1.Height == 0) d1.Height = csz.h;
            }
        }
        if (d1.Width == 0) d1.Width = if (host.width > 0) host.width else 1280;
        if (d1.Height == 0) d1.Height = if (host.height > 0) host.height else 720;
        if (d1.BufferCount < 2) d1.BufferCount = 2;
        if (d1.Format == .UNKNOWN) d1.Format = .B8G8R8A8_UNORM;

        ptr.* = .{
            .parent_factory = parent_factory,
            .parent_addref = parent_addref,
            .parent_release = parent_release,
            .parent_qi = parent_qi,
            .device_unk = if (device_unk) |du| @ptrCast(@alignCast(du)) else null,
            .hwnd = hwnd,
            .desc1 = d1,
            .source_w = d1.Width,
            .source_h = d1.Height,
            .fullscreen_desc = fs_desc_in,
            .fullscreen = if (fs_desc_in.Windowed == 0) 1 else 0,
            .default_refresh_hz = host.refresh_hz,
            .vk_loader_ptr = loader,
            .vk_instance = vk_instance,
            .vk_phys_dev = vk_phys_dev,
            .fps_limit = queryConfiguredFpsLimit(),
        };
        ptr.syncLegacyDesc();

        if (parent_factory) |pf| {
            if (parent_addref) |ar| _ = ar(pf);
        }
        if (ptr.device_unk) |du| {
            _ = du.lpVtbl.AddRef(du);
        }

        ptr.initDeviceBackbuffer();
        ptr.initVulkanWsi(graphics_queue_family);
        return ptr;
    }

    fn syncLegacyDesc(self: *SwapChain) void {
        self.desc = .{
            .BufferDesc = .{
                .Width = self.desc1.Width,
                .Height = self.desc1.Height,
                .RefreshRate = if (self.fullscreen_desc.RefreshRate.Numerator != 0)
                    self.fullscreen_desc.RefreshRate
                else
                    .{ .Numerator = self.default_refresh_hz, .Denominator = 1 },
                .Format = self.desc1.Format,
                .ScanlineOrdering = self.fullscreen_desc.ScanlineOrdering,
                .Scaling = self.fullscreen_desc.Scaling,
            },
            .SampleDesc = self.desc1.SampleDesc,
            .BufferUsage = self.desc1.BufferUsage,
            .BufferCount = self.desc1.BufferCount,
            .OutputWindow = self.hwnd,
            .Windowed = if (self.fullscreen != 0) 0 else 1,
            .SwapEffect = self.desc1.SwapEffect,
            .Flags = self.desc1.Flags,
        };
    }

    fn initVulkanWsi(self: *SwapChain, queue_family: u32) void {
        const loader = self.vk_loader_ptr orelse return;
        var eff_queue_family = queue_family;

        // 0. Prefer sharing the D3D11/D3D10 GpuDevice's VkInstance/VkDevice/VkQueue so Present
        //    can execute a zero-copy GPU-to-GPU vkCmdBlitImage directly onto the swapchain image.
        if (self.vk_device == null) {
            if (self.bridge) |br| {
                var dev_info = abi.BittersVulkanDeviceInfo{};
                if (HResult.succeeded(br.lpVtbl.GetVulkanDevice(br, &dev_info)) and
                    dev_info.vk_instance != null and dev_info.vk_phys_dev != null and
                    dev_info.vk_device != null and dev_info.vk_queue != null)
                {
                    self.vk_instance = dev_info.vk_instance;
                    self.vk_phys_dev = dev_info.vk_phys_dev;
                    self.vk_device = dev_info.vk_device;
                    self.vk_queue = dev_info.vk_queue;
                    self.owns_vk_device = false;
                    self.shared_vk_device = true;
                    eff_queue_family = dev_info.queue_family_index;
                }
            }
        }

        const inst = self.vk_instance orelse return;
        const phys = self.vk_phys_dev orelse return;

        if (loader.vkGetPhysicalDeviceMemoryProperties) |get_mp| {
            get_mp(phys, &self.vk_mem_props);
        }
        if (loader.vkGetPhysicalDeviceProperties) |get_props| {
            var pd_props = vk.PhysicalDeviceProperties{};
            get_props(phys, &pd_props);
            const vp = vk_vendor.computeProfile(
                pd_props.vendorID,
                pd_props.deviceID,
                if (pd_props.apiVersion != 0) pd_props.apiVersion else vk.API_VERSION_1_3,
                @enumFromInt(@intFromEnum(pd_props.deviceType)),
                self.vk_mem_props,
            );
            self.vendor_max_swapchain_images = vp.max_swapchain_images;
        }

        // 1. Create logical VkDevice + graphics queue if we don't already share one from D3D11.
        if (self.vk_device == null) {
            if (loader.vkCreateDevice) |create_dev| {
                const prio = [_]f32{1.0};
                const qci = [_]vk.DeviceQueueCreateInfo{.{
                    .queueFamilyIndex = eff_queue_family,
                    .queueCount = 1,
                    .pQueuePriorities = &prio,
                }};
                const exts = [_][*:0]const u8{"VK_KHR_swapchain"};
                var vk13 = vk.PhysicalDeviceVulkan13Features{
                    .synchronization2 = vk.TRUE,
                    .dynamicRendering = vk.TRUE,
                };
                const dci = vk.DeviceCreateInfo{
                    .pNext = &vk13,
                    .queueCreateInfoCount = 1,
                    .pQueueCreateInfos = &qci,
                    .enabledExtensionCount = exts.len,
                    .ppEnabledExtensionNames = &exts,
                };
                var dev: vk.Device = null;
                if (create_dev(phys, &dci, null, &dev) == .success and dev != null) {
                    self.vk_device = dev;
                    self.owns_vk_device = true;
                    if (loader.vkGetDeviceQueue) |get_q| {
                        var q: vk.Queue = null;
                        get_q(dev, eff_queue_family, 0, &q);
                        self.vk_queue = q;
                    }
                }
            }
        }

        if (self.vk_device) |dev| {
            if (self.vk_cmd_pool == vk.NULL_HANDLE) {
                if (loader.vkCreateCommandPool) |ccp| {
                    const cpci = vk.CommandPoolCreateInfo{ .flags = 2, .queueFamilyIndex = eff_queue_family };
                    _ = ccp(dev, &cpci, null, &self.vk_cmd_pool);
                }
            }
            if (self.vk_fence == vk.NULL_HANDLE) {
                if (loader.vkCreateFence) |cf| {
                    const fci = vk.FenceCreateInfo{};
                    _ = cf(dev, &fci, null, &self.vk_fence);
                }
            }
            if (loader.vkCreateSemaphore) |cs| {
                const sci = vk.SemaphoreCreateInfo{};
                for (&self.vk_acquire_sems) |*sem| {
                    if (sem.* == vk.NULL_HANDLE) _ = cs(dev, &sci, null, sem);
                }
                for (&self.vk_present_sems) |*sem| {
                    if (sem.* == vk.NULL_HANDLE) _ = cs(dev, &sci, null, sem);
                }
            }
        }

        // 2. Create VK_KHR_win32_surface (mapped to Vodka Wayland WSI under Vodka).
        if (self.vk_surface == vk.NULL_HANDLE and self.hwnd != null) {
            if (loader.vkCreateWin32SurfaceKHR) |create_surf| {
                const sci = vk.Win32SurfaceCreateInfoKHR{
                    .hinstance = null,
                    .hwnd = self.hwnd,
                };
                var surf: vk.SurfaceKHR = vk.NULL_HANDLE;
                if (create_surf(inst, &sci, null, &surf) == .success) {
                    self.vk_surface = surf;
                }
            }
        }

        self.recreateVkSwapchain(0, (self.desc1.Flags & dxgi.DXGI_SWAP_CHAIN_FLAG_ALLOW_TEARING) != 0);
    }

    fn recreateVkSwapchain(self: *SwapChain, sync_interval: u32, allow_tearing_flag: bool) void {
        const loader = self.vk_loader_ptr orelse return;
        const dev = self.vk_device orelse return;
        const create_sc = loader.vkCreateSwapchainKHR orelse return;
        if (self.vk_surface == vk.NULL_HANDLE) return;

        var available_modes: [8]vk.PresentModeKHR = @splat(.fifo_khr);
        var mode_count: u32 = 0;
        if (self.vk_phys_dev) |phys| {
            if (loader.vkGetPhysicalDeviceSurfacePresentModesKHR) |get_modes| {
                if (get_modes(phys, self.vk_surface, &mode_count, null) == .success and mode_count > 0) {
                    var cap: u32 = @min(mode_count, 8);
                    _ = get_modes(phys, self.vk_surface, &cap, &available_modes);
                    mode_count = cap;
                }
            }
        }

        var sc_hook = game_fixes.SwapChainCreateHookInfo{
            .width = self.desc1.Width,
            .height = self.desc1.Height,
            .sync_interval = sync_interval,
            .allow_tearing = allow_tearing_flag or ((self.desc1.Flags & dxgi.DXGI_SWAP_CHAIN_FLAG_ALLOW_TEARING) != 0),
            .scale_to_surface_extent = game_fixes.activeFlags().scale_to_surface_extent,
        };
        game_fixes.onSwapChainCreate(&sc_hook);

        const allow_tearing = sc_hook.allow_tearing;
        const eff_sync = sc_hook.sync_interval;
        self.current_sync_interval = eff_sync;
        self.current_allow_tearing = allow_tearing;

        var surf_fmts: [32]vk.SurfaceFormatKHR = undefined;
        var fmt_count: u32 = 0;
        if (self.vk_phys_dev) |phys| {
            if (loader.vkGetPhysicalDeviceSurfaceFormatsKHR) |get_fmts| {
                if (get_fmts(phys, self.vk_surface, &fmt_count, null) == .success and fmt_count > 0) {
                    var cap: u32 = @min(fmt_count, @as(u32, surf_fmts.len));
                    if (get_fmts(phys, self.vk_surface, &cap, &surf_fmts) == .success) {
                        fmt_count = cap;
                    } else {
                        fmt_count = 0;
                    }
                }
            }
        }

        var caps = vk.SurfaceCapabilitiesKHR{};
        if (self.vk_phys_dev) |pd| {
            if (loader.vkGetPhysicalDeviceSurfaceCapabilitiesKHR) |get_caps| {
                _ = get_caps(pd, self.vk_surface, &caps);
            }
        }

        const cfg = resolveSwapchainConfig(
            caps,
            surf_fmts[0..fmt_count],
            available_modes[0..mode_count],
            self.desc1.BufferCount,
            dxgi.toVkFormat(self.desc1.Format),
            self.color_space,
            self.vendor_max_swapchain_images,
            sc_hook.width,
            sc_hook.height,
            sc_hook.scale_to_surface_extent,
            eff_sync,
            allow_tearing,
        );

        self.vk_swapchain_fmt = cfg.image_format;
        self.vk_extent_w = cfg.extent_w;
        self.vk_extent_h = cfg.extent_h;
        const sci = vk.SwapchainCreateInfoKHR{
            .surface = self.vk_surface,
            .minImageCount = cfg.min_image_count,
            .imageFormat = cfg.image_format,
            .imageColorSpace = cfg.image_color_space,
            .imageExtent = .{ .width = cfg.extent_w, .height = cfg.extent_h },
            .imageArrayLayers = 1,
            .imageUsage = cfg.image_usage,
            .compositeAlpha = cfg.composite_alpha,
            .presentMode = cfg.present_mode,
            .oldSwapchain = self.vk_swapchain,
        };

        if (self.vk_swapchain != vk.NULL_HANDLE) {
            if (loader.vkDeviceWaitIdle) |wait| _ = wait(dev);
        }
        var new_sc: vk.SwapchainKHR = vk.NULL_HANDLE;
        if (create_sc(dev, &sci, null, &new_sc) == .success and new_sc != vk.NULL_HANDLE) {
            if (self.vk_swapchain != vk.NULL_HANDLE) {
                if (loader.vkDestroySwapchainKHR) |destroy_sc| destroy_sc(dev, self.vk_swapchain, null);
            }
            self.vk_swapchain = new_sc;

            if (loader.vkGetSwapchainImagesKHR) |get_imgs| {
                var img_cnt: u32 = 0;
                if (get_imgs(dev, new_sc, &img_cnt, null) == .success and img_cnt > 0) {
                    var cap: u32 = @min(img_cnt, 8);
                    if (get_imgs(dev, new_sc, &cap, &self.vk_images) == .success) {
                        self.image_count = cap;
                    }
                }
            }
        }
    }

    fn fromOpaque(p: *anyopaque) *SwapChain {
        return @ptrCast(@alignCast(p));
    }

    fn queryInterface(self_raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (riid.eql(abi.IID.IUnknown) or
            riid.eql(abi.IID.IDXGIObject) or
            riid.eql(abi.IID.IDXGIDeviceSubObject) or
            riid.eql(abi.IID.IDXGISwapChain) or
            riid.eql(abi.IID.IDXGISwapChain1) or
            riid.eql(abi.IID.IDXGISwapChain2) or
            riid.eql(abi.IID.IDXGISwapChain3))
        {
            _ = self.refs.addRef();
            ppv.* = self;
            return HResult.S_OK;
        }
        ppv.* = null;
        return HResult.E_NOINTERFACE;
    }

    fn addRef(self_raw: *anyopaque) callconv(win_cc) u32 {
        return fromOpaque(self_raw).refs.addRef();
    }

    fn release(self_raw: *anyopaque) callconv(win_cc) u32 {
        const self = fromOpaque(self_raw);
        const remaining = self.refs.release();
        if (remaining == 0) {
            if (self.vk_loader_ptr) |loader| {
                if (self.vk_device) |dev| {
                    if (loader.vkDeviceWaitIdle) |wait| _ = wait(dev);
                    if (self.vk_swapchain != vk.NULL_HANDLE) {
                        if (loader.vkDestroySwapchainKHR) |d| d(dev, self.vk_swapchain, null);
                    }
                    if (loader.vkDestroySemaphore) |d| {
                        for (self.vk_acquire_sems) |sem| {
                            if (sem != vk.NULL_HANDLE) d(dev, sem, null);
                        }
                        for (self.vk_present_sems) |sem| {
                            if (sem != vk.NULL_HANDLE) d(dev, sem, null);
                        }
                    }
                    if (self.vk_fence != vk.NULL_HANDLE) {
                        if (loader.vkDestroyFence) |d| d(dev, self.vk_fence, null);
                    }
                    if (self.vk_cmd_pool != vk.NULL_HANDLE) {
                        if (loader.vkDestroyCommandPool) |d| d(dev, self.vk_cmd_pool, null);
                    }
                    if (self.owns_vk_device) {
                        if (loader.vkDestroyDevice) |d| d(dev, null);
                    }
                }
                if (self.vk_surface != vk.NULL_HANDLE and self.vk_instance != null) {
                    if (loader.vkDestroySurfaceKHR) |d| d(self.vk_instance, self.vk_surface, null);
                }
            }
            if (self.backbuffer_unk) |bb| _ = bb.lpVtbl.Release(bb);
            if (self.bridge) |br| _ = br.lpVtbl.Release(br);
            if (self.device_unk) |du| _ = du.lpVtbl.Release(du);
            if (self.parent_factory) |pf| {
                if (self.parent_release) |rel| _ = rel(pf);
            }
            std.heap.page_allocator.destroy(self);
        }
        return remaining;
    }

    fn setPrivateData(_: *anyopaque, _: *const abi.Guid, _: u32, _: ?*const anyopaque) callconv(win_cc) i32 {
        return HResult.S_OK;
    }
    fn setPrivateDataInterface(_: *anyopaque, _: *const abi.Guid, _: ?*const anyopaque) callconv(win_cc) i32 {
        return HResult.S_OK;
    }
    fn getPrivateData(_: *anyopaque, _: *const abi.Guid, _: *u32, _: ?*anyopaque) callconv(win_cc) i32 {
        return HResult.DXGI_ERROR_NOT_FOUND;
    }

    fn getParent(self_raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (self.parent_factory) |pf| {
            if (self.parent_qi) |qi| return qi(pf, riid, ppv);
        }
        ppv.* = null;
        return HResult.E_NOINTERFACE;
    }

    fn getDevice(self_raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (self.device_unk) |du| {
            return du.lpVtbl.QueryInterface(du, riid, ppv);
        }
        ppv.* = null;
        return HResult.E_NOINTERFACE;
    }

    fn findHostMemType(props: *const vk.PhysicalDeviceMemoryProperties, type_bits: u32) ?u32 {
        const req = vk.MemoryPropertyFlags.HOST_VISIBLE | vk.MemoryPropertyFlags.HOST_COHERENT;
        const count = @min(props.memoryTypeCount, vk.MAX_MEMORY_TYPES);
        for (0..count) |i| {
            const bit = @as(u32, 1) << @intCast(i);
            if ((type_bits & bit) != 0 and (props.memoryTypes[i].propertyFlags & req) == req) {
                return @intCast(i);
            }
        }
        return null;
    }

    fn uploadBackbufferToSwapchainImage(
        self: *SwapChain,
        loader: *const vk_loader.Loader,
        img: vk.Image,
        acq_sem: vk.Semaphore,
        pres_sem: vk.Semaphore,
    ) bool {
        const dev = self.vk_device orelse return false;
        const queue = self.vk_queue orelse return false;
        const px_ptr = self.backbuffer_pixels_ptr orelse return false;
        if (self.backbuffer_pixels_len == 0 or self.vk_cmd_pool == vk.NULL_HANDLE or self.vk_fence == vk.NULL_HANDLE) return false;

        const create_buf = loader.vkCreateBuffer orelse return false;
        const destroy_buf = loader.vkDestroyBuffer orelse return false;
        const get_req = loader.vkGetBufferMemoryRequirements orelse return false;
        const alloc_mem = loader.vkAllocateMemory orelse return false;
        const free_mem = loader.vkFreeMemory orelse return false;
        const bind_buf = loader.vkBindBufferMemory orelse return false;
        const map_mem = loader.vkMapMemory orelse return false;
        const unmap_mem = loader.vkUnmapMemory orelse return false;
        const alloc_cb = loader.vkAllocateCommandBuffers orelse return false;
        const begin_cb = loader.vkBeginCommandBuffer orelse return false;
        const end_cb = loader.vkEndCommandBuffer orelse return false;
        const cmd_b2i = loader.vkCmdCopyBufferToImage orelse return false;
        const cmd_bar = loader.vkCmdPipelineBarrier2 orelse return false;
        const q_submit = loader.vkQueueSubmit orelse return false;
        const wait_fences = loader.vkWaitForFences orelse return false;

        const fb_bytes: u64 = @as(u64, self.desc1.Width) * self.desc1.Height * 4;
        if (fb_bytes == 0 or fb_bytes > self.backbuffer_pixels_len) return false;

        var stg_buf: vk.Buffer = vk.NULL_HANDLE;
        const bci = vk.BufferCreateInfo{ .size = fb_bytes, .usage = vk.BufferUsageFlags.TRANSFER_SRC };
        if (create_buf(dev, &bci, null, &stg_buf) != .success) return false;
        defer destroy_buf(dev, stg_buf, null);

        var req = vk.MemoryRequirements{};
        get_req(dev, stg_buf, &req);
        const mt = findHostMemType(&self.vk_mem_props, req.memoryTypeBits) orelse return false;
        var stg_mem: vk.DeviceMemory = vk.NULL_HANDLE;
        const mai = vk.MemoryAllocateInfo{ .allocationSize = req.size, .memoryTypeIndex = mt };
        if (alloc_mem(dev, &mai, null, &stg_mem) != .success) return false;
        defer free_mem(dev, stg_mem, null);
        if (bind_buf(dev, stg_buf, stg_mem, 0) != .success) return false;

        var mapped: ?*anyopaque = null;
        if (map_mem(dev, stg_mem, 0, fb_bytes, 0, &mapped) != .success or mapped == null) return false;
        const dst_slice = @as([*]u8, @ptrCast(mapped.?))[0..@intCast(fb_bytes)];
        const src_slice = px_ptr[0..@intCast(fb_bytes)];
        const sc_is_rgba = (self.vk_swapchain_fmt == .r8g8b8a8_unorm or self.vk_swapchain_fmt == .r8g8b8a8_srgb);
        if (self.backbuffer_is_rgba != sc_is_rgba) {
            simd_pixel.swizzleBgraRgba(dst_slice, src_slice);
        } else {
            @memcpy(dst_slice, src_slice);
        }
        unmap_mem(dev, stg_mem);

        const cbai = vk.CommandBufferAllocateInfo{ .commandPool = self.vk_cmd_pool, .commandBufferCount = 1 };
        var cmd_buf: vk.CommandBuffer = null;
        if (alloc_cb(dev, &cbai, @ptrCast(&cmd_buf)) != .success or cmd_buf == null) return false;
        defer if (loader.vkFreeCommandBuffers) |free_cb| free_cb(dev, self.vk_cmd_pool, 1, @ptrCast(&cmd_buf));

        const cbbi = vk.CommandBufferBeginInfo{};
        if (begin_cb(cmd_buf, &cbbi) != .success) return false;

        var tracker = barriers.BarrierTracker.init(std.heap.page_allocator);
        defer tracker.deinit();
        _ = tracker.transitionImage(img, vk.ImageAspectFlags.COLOR, .{
            .layout = .transfer_dst_optimal,
            .stage = vk.PipelineStageFlags2.COPY,
            .access = vk.AccessFlags2.TRANSFER_WRITE,
            .is_write = true,
        }) catch return false;
        tracker.flush(cmd_buf, cmd_bar);

        const region = [_]vk.BufferImageCopy{.{
            .imageExtent = .{ .width = self.desc1.Width, .height = self.desc1.Height, .depth = 1 },
        }};
        cmd_b2i(cmd_buf, stg_buf, img, .transfer_dst_optimal, 1, &region);

        _ = tracker.transitionImage(img, vk.ImageAspectFlags.COLOR, .{
            .layout = .present_src_khr,
            .stage = vk.PipelineStageFlags2.BOTTOM_OF_PIPE,
            .access = vk.AccessFlags2.NONE,
            .is_write = false,
        }) catch return false;
        tracker.flush(cmd_buf, cmd_bar);
        _ = end_cb(cmd_buf);

        if (loader.vkResetFences) |rf| _ = rf(dev, 1, @ptrCast(&self.vk_fence));
        const wait_stage = [_]u32{0x0000_1000}; // TRANSFER
        const submit = [_]vk.SubmitInfo{.{
            .waitSemaphoreCount = if (acq_sem != vk.NULL_HANDLE) 1 else 0,
            .pWaitSemaphores = if (acq_sem != vk.NULL_HANDLE) @ptrCast(&acq_sem) else null,
            .pWaitDstStageMask = if (acq_sem != vk.NULL_HANDLE) &wait_stage else null,
            .commandBufferCount = 1,
            .pCommandBuffers = @ptrCast(&cmd_buf),
            .signalSemaphoreCount = if (pres_sem != vk.NULL_HANDLE) 1 else 0,
            .pSignalSemaphores = if (pres_sem != vk.NULL_HANDLE) @ptrCast(&pres_sem) else null,
        }};
        if (q_submit(queue, 1, &submit, self.vk_fence) != .success) return false;
        _ = wait_fences(dev, 1, @ptrCast(&self.vk_fence), vk.TRUE, std.math.maxInt(u64));
        return true;
    }

    fn present(self_raw: *anyopaque, sync_interval_in: u32, flags_in: u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        var present_hook = game_fixes.PresentHookInfo{
            .sync_interval = sync_interval_in,
            .flags = flags_in,
            .backbuffer_w = self.desc1.Width,
            .backbuffer_h = self.desc1.Height,
            .surface_w = self.vk_extent_w,
            .surface_h = self.vk_extent_h,
        };
        game_fixes.onPresent(&present_hook);
        const sync_interval = present_hook.sync_interval;
        const flags = present_hook.flags;
        const want_tearing = ((flags & dxgi.DXGI_PRESENT_ALLOW_TEARING) != 0) or ((self.desc1.Flags & dxgi.DXGI_SWAP_CHAIN_FLAG_ALLOW_TEARING) != 0);

        if (self.hwnd != null and !isWindowValid(self.hwnd)) {
            self.current_image_index = (self.current_image_index + 1) % @max(self.desc1.BufferCount, 1);
            self.present_count +%= 1;
            return HResult.S_OK;
        }

        if (self.vk_loader_ptr) |loader| {
            if (self.vk_device != null and self.vk_queue != null and self.vk_swapchain != vk.NULL_HANDLE) {
                const sync_changed = (sync_interval == 0) != (self.current_sync_interval == 0);
                const tearing_changed = (sync_interval == 0) and (want_tearing != self.current_allow_tearing);
                var extent_changed = false;
                if (self.present_count <= 10 or (self.present_count % 30) == 0) {
                    if (self.vk_phys_dev) |pd| {
                        if (loader.vkGetPhysicalDeviceSurfaceCapabilitiesKHR) |get_caps| {
                            var caps = vk.SurfaceCapabilitiesKHR{};
                            if (get_caps(pd, self.vk_surface, &caps) == .success) {
                                if (caps.currentExtent.width != 0xFFFF_FFFF and caps.currentExtent.width > 0 and caps.currentExtent.height > 0) {
                                    if (caps.currentExtent.width != self.vk_extent_w or caps.currentExtent.height != self.vk_extent_h) {
                                        extent_changed = true;
                                    }
                                }
                            }
                        }
                    }
                }
                if ((!self.has_presented and sync_changed) or (self.has_presented and (sync_changed or tearing_changed)) or extent_changed) {
                    self.recreateVkSwapchain(sync_interval, want_tearing);
                }
                self.has_presented = true;

                const acq_sem = self.vk_acquire_sems[self.present_count % self.vk_acquire_sems.len];
                var img_idx: u32 = self.current_image_index;
                var acq_suboptimal = false;
                if (loader.vkAcquireNextImageKHR) |acq| {
                    // Use a bounded 100ms timeout so unmapped/closing Wayland/XWayland surfaces
                    // never deadlock render threads during application shutdown.
                    const acq_res = acq(self.vk_device, self.vk_swapchain, 100_000_000, acq_sem, vk.NULL_HANDLE, &img_idx);
                    if (acq_res == .error_out_of_date_khr) {
                        self.recreateVkSwapchain(sync_interval, want_tearing);
                        self.present_count +%= 1;
                        return HResult.S_OK;
                    }
                    if (acq_res == .timeout or acq_res == .not_ready or acq_res == .error_surface_lost_khr) {
                        self.current_image_index = (self.current_image_index + 1) % @max(self.image_count, 1);
                        self.present_count +%= 1;
                        return HResult.S_OK;
                    }
                    if (acq_res == .suboptimal_khr) acq_suboptimal = true;
                }
                const pres_sem = self.vk_present_sems[img_idx % self.vk_present_sems.len];
                var uploaded = false;
                if (img_idx < self.vk_images.len and self.vk_images[img_idx] != vk.NULL_HANDLE) {
                    const dst_img = self.vk_images[img_idx];
                    const dst_w: u32 = if (self.vk_extent_w > 0) self.vk_extent_w else self.desc1.Width;
                    const dst_h: u32 = if (self.vk_extent_h > 0) self.vk_extent_h else self.desc1.Height;
                    // Fast path: direct GPU-to-GPU blit on shared VkDevice (zero CPU readback / re-upload).
                    if (self.shared_vk_device and self.bridge != null and self.backbuffer_unk != null) {
                        const br = self.bridge.?;
                        const hr = br.lpVtbl.PresentToSwapchainImage(
                            br,
                            self.backbuffer_unk,
                            dst_img,
                            dst_w,
                            dst_h,
                            acq_sem,
                            pres_sem,
                        );
                        if (HResult.succeeded(hr)) {
                            uploaded = true;
                        }
                    }
                    // Fallback path: flush/readback to CPU and re-upload via staging buffer.
                    if (!uploaded) {
                        if (self.present_flush_cb) |cb| {
                            cb(self.present_flush_ctx, self.backbuffer_unk);
                        }
                        uploaded = self.uploadBackbufferToSwapchainImage(loader, dst_img, acq_sem, pres_sem);
                    }
                } else if (self.present_flush_cb) |cb| {
                    cb(self.present_flush_ctx, self.backbuffer_unk);
                }
                if (loader.vkQueuePresentKHR) |qp| {
                    const scs = [_]vk.SwapchainKHR{self.vk_swapchain};
                    const idxs = [_]u32{img_idx};
                    const pi = vk.PresentInfoKHR{
                        .waitSemaphoreCount = if (uploaded and pres_sem != vk.NULL_HANDLE) 1 else 0,
                        .pWaitSemaphores = if (uploaded and pres_sem != vk.NULL_HANDLE) @ptrCast(&pres_sem) else null,
                        .swapchainCount = 1,
                        .pSwapchains = &scs,
                        .pImageIndices = &idxs,
                    };
                    const res = qp(self.vk_queue, &pi);
                    if (res == .error_out_of_date_khr or res == .suboptimal_khr or acq_suboptimal) {
                        self.recreateVkSwapchain(sync_interval, want_tearing);
                    }
                }
                self.current_image_index = (img_idx + 1) % @max(self.image_count, 1);
                self.present_count +%= 1;
                if (sync_interval == 0 and self.fps_limit > 0) {
                    const now_ns = monotonicTimeNs();
                    const sleep_ns = computeSleepDurationNs(self.last_present_ns, now_ns, self.fps_limit);
                    if (sleep_ns > 0) {
                        osSleepNs(sleep_ns);
                        self.last_present_ns = monotonicTimeNs();
                    } else {
                        self.last_present_ns = now_ns;
                    }
                } else {
                    self.last_present_ns = 0;
                }
                return HResult.S_OK;
            }
        }

        if (self.present_flush_cb) |cb| {
            cb(self.present_flush_ctx, self.backbuffer_unk);
        }
        self.current_image_index = (self.current_image_index + 1) % @max(self.desc1.BufferCount, 1);
        self.present_count +%= 1;
        return HResult.S_OK;
    }

    fn getBuffer(self_raw: *anyopaque, buffer_idx: u32, riid: *const abi.Guid, pp_surface: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (buffer_idx >= self.desc1.BufferCount) {
            pp_surface.* = null;
            return HResult.DXGI_ERROR_INVALID_CALL;
        }
        if (self.backbuffer_unk) |bb| {
            return bb.lpVtbl.QueryInterface(bb, riid, pp_surface);
        }
        pp_surface.* = null;
        return HResult.E_NOINTERFACE;
    }

    fn setFullscreenState(self_raw: *anyopaque, fullscreen: i32, _: ?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        self.fullscreen = if (fullscreen != 0) 1 else 0;
        self.fullscreen_desc.Windowed = if (self.fullscreen != 0) 0 else 1;
        self.syncLegacyDesc();
        return HResult.S_OK;
    }

    fn getFullscreenState(self_raw: *anyopaque, p_fs: ?*i32, pp_target: ?*?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (p_fs) |fs| fs.* = self.fullscreen;
        if (pp_target) |t| t.* = null;
        return HResult.S_OK;
    }

    fn getDesc(self_raw: *anyopaque, desc: *dxgi.DXGI_SWAP_CHAIN_DESC) callconv(win_cc) i32 {
        desc.* = fromOpaque(self_raw).desc;
        return HResult.S_OK;
    }

    fn resizeBuffers(self_raw: *anyopaque, buffer_count: u32, width: u32, height: u32, new_format: dxgi.DXGI_FORMAT, flags: u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (buffer_count > 0) self.desc1.BufferCount = @max(buffer_count, 2);
        var eff_w = width;
        var eff_h = height;
        if (eff_w == 0 or eff_h == 0) {
            if (queryWindowClientSize(self.hwnd)) |csz| {
                if (eff_w == 0) eff_w = csz.w;
                if (eff_h == 0) eff_h = csz.h;
            }
        }
        if (eff_w > 0) self.desc1.Width = eff_w;
        if (eff_h > 0) self.desc1.Height = eff_h;
        self.source_w = self.desc1.Width;
        self.source_h = self.desc1.Height;
        if (new_format != .UNKNOWN) self.desc1.Format = new_format;
        self.desc1.Flags = flags;
        self.syncLegacyDesc();
        if (self.bridge) |br| {
            self.allocateBackbufferFromBridge(br);
        } else if (self.device_unk) |du| {
            if (self.backbuffer_unk != null) self.allocateBackbufferViaComDevice(du);
        }
        self.recreateVkSwapchain(self.current_sync_interval, self.current_allow_tearing);
        return HResult.S_OK;
    }

    fn resizeTarget(self_raw: *anyopaque, target_params: *const dxgi.DXGI_MODE_DESC) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (target_params.Width > 0) self.desc1.Width = target_params.Width;
        if (target_params.Height > 0) self.desc1.Height = target_params.Height;
        if (target_params.Format != .UNKNOWN) self.desc1.Format = target_params.Format;
        self.syncLegacyDesc();
        return HResult.S_OK;
    }

    fn getContainingOutput(_: *anyopaque, pp_output: *?*anyopaque) callconv(win_cc) i32 {
        const out = adapter_mod.Output.create(null) orelse {
            pp_output.* = null;
            return HResult.E_OUTOFMEMORY;
        };
        pp_output.* = out;
        return HResult.S_OK;
    }

    fn getFrameStatistics(self_raw: *anyopaque, stats: *dxgi.DXGI_FRAME_STATISTICS) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        stats.* = .{
            .PresentCount = self.present_count,
            .PresentRefreshCount = self.present_count,
            .SyncRefreshCount = self.present_count,
        };
        return HResult.S_OK;
    }

    fn getLastPresentCount(self_raw: *anyopaque, count: *u32) callconv(win_cc) i32 {
        count.* = fromOpaque(self_raw).present_count;
        return HResult.S_OK;
    }

    fn getDesc1(self_raw: *anyopaque, desc: *dxgi.DXGI_SWAP_CHAIN_DESC1) callconv(win_cc) i32 {
        desc.* = fromOpaque(self_raw).desc1;
        return HResult.S_OK;
    }

    fn getFullscreenDesc(self_raw: *anyopaque, desc: *dxgi.DXGI_SWAP_CHAIN_FULLSCREEN_DESC) callconv(win_cc) i32 {
        desc.* = fromOpaque(self_raw).fullscreen_desc;
        return HResult.S_OK;
    }

    fn getHwnd(self_raw: *anyopaque, out_hwnd: *?*anyopaque) callconv(win_cc) i32 {
        out_hwnd.* = fromOpaque(self_raw).hwnd;
        return HResult.S_OK;
    }

    fn getCoreWindow(_: *anyopaque, _: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        ppv.* = null;
        return HResult.E_NOINTERFACE;
    }

    fn present1(self_raw: *anyopaque, sync_interval: u32, flags: u32, _: ?*const dxgi.DXGI_PRESENT_PARAMETERS) callconv(win_cc) i32 {
        return present(self_raw, sync_interval, flags);
    }

    fn isTemporaryMonoSupported(_: *anyopaque) callconv(win_cc) i32 {
        return 0;
    }

    fn getRestrictToOutput(_: *anyopaque, pp_output: *?*anyopaque) callconv(win_cc) i32 {
        pp_output.* = null;
        return HResult.DXGI_ERROR_NOT_FOUND;
    }

    fn setBackgroundColor(self_raw: *anyopaque, color: *const dxgi.DXGI_RGBA) callconv(win_cc) i32 {
        fromOpaque(self_raw).bg_color = color.*;
        return HResult.S_OK;
    }

    fn getBackgroundColor(self_raw: *anyopaque, color: *dxgi.DXGI_RGBA) callconv(win_cc) i32 {
        color.* = fromOpaque(self_raw).bg_color;
        return HResult.S_OK;
    }

    fn setRotation(self_raw: *anyopaque, rot: dxgi.DXGI_MODE_ROTATION) callconv(win_cc) i32 {
        fromOpaque(self_raw).rotation = rot;
        return HResult.S_OK;
    }

    fn getRotation(self_raw: *anyopaque, rot: *dxgi.DXGI_MODE_ROTATION) callconv(win_cc) i32 {
        rot.* = fromOpaque(self_raw).rotation;
        return HResult.S_OK;
    }

    // IDXGISwapChain2 (slots 29..35)
    fn setSourceSize(self_raw: *anyopaque, width: u32, height: u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (width == 0 or height == 0 or width > self.desc1.Width or height > self.desc1.Height) {
            return HResult.E_INVALIDARG;
        }
        self.source_w = width;
        self.source_h = height;
        return HResult.S_OK;
    }

    fn getSourceSize(self_raw: *anyopaque, p_width: *u32, p_height: *u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        p_width.* = if (self.source_w > 0) self.source_w else self.desc1.Width;
        p_height.* = if (self.source_h > 0) self.source_h else self.desc1.Height;
        return HResult.S_OK;
    }

    fn setMaximumFrameLatency(self_raw: *anyopaque, max_latency: u32) callconv(win_cc) i32 {
        if (max_latency == 0 or max_latency > 16) return HResult.E_INVALIDARG;
        fromOpaque(self_raw).max_frame_latency = max_latency;
        return HResult.S_OK;
    }

    fn getMaximumFrameLatency(self_raw: *anyopaque, p_max_latency: *u32) callconv(win_cc) i32 {
        p_max_latency.* = fromOpaque(self_raw).max_frame_latency;
        return HResult.S_OK;
    }

    fn getFrameLatencyWaitableObject(_: *anyopaque) callconv(win_cc) ?*anyopaque {
        if (builtin.os.tag == .windows) {
            // Return an initially signaled manual-reset Win32 Event handle owned by the caller
            // (matching DXGI spec: caller closes with CloseHandle; WaitForSingleObjectEx succeeds immediately).
            return win_k32.CreateEventW(null, 1, 1, null);
        }
        return @ptrFromInt(0x7001);
    }

    fn setMatrixTransform(self_raw: *anyopaque, p_matrix: *const dxgi.DXGI_MATRIX_3X2_F) callconv(win_cc) i32 {
        fromOpaque(self_raw).matrix_transform = p_matrix.*;
        return HResult.S_OK;
    }

    fn getMatrixTransform(self_raw: *anyopaque, p_matrix: *dxgi.DXGI_MATRIX_3X2_F) callconv(win_cc) i32 {
        p_matrix.* = fromOpaque(self_raw).matrix_transform;
        return HResult.S_OK;
    }

    // IDXGISwapChain3 (slots 36..39)
    fn getCurrentBackBufferIndex(self_raw: *anyopaque) callconv(win_cc) u32 {
        const self = fromOpaque(self_raw);
        return self.current_image_index % @max(self.desc1.BufferCount, 1);
    }

    fn checkColorSpaceSupport(self_raw: *anyopaque, color_space: u32, p_support: *u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        const want_vk_cs = dxgi.dxgiColorSpaceToVk(color_space) orelse {
            p_support.* = 0;
            return HResult.S_OK;
        };

        // Query real Vulkan surface formats when a live surface is attached (requires VK_EXT_swapchain_colorspace for HDR10).
        if (self.vk_loader_ptr) |loader| {
            if (self.vk_phys_dev) |phys| {
                if (self.vk_surface != vk.NULL_HANDLE) {
                    if (loader.vkGetPhysicalDeviceSurfaceFormatsKHR) |get_fmts| {
                        var fmt_count: u32 = 0;
                        if (get_fmts(phys, self.vk_surface, &fmt_count, null) == .success and fmt_count > 0) {
                            var surf_fmts: [32]vk.SurfaceFormatKHR = undefined;
                            var cap: u32 = @min(fmt_count, @as(u32, surf_fmts.len));
                            if (get_fmts(phys, self.vk_surface, &cap, &surf_fmts) == .success) {
                                for (surf_fmts[0..cap]) |sf| {
                                    if (sf.colorSpace == want_vk_cs) {
                                        p_support.* = dxgi.DXGI_SWAP_CHAIN_COLOR_SPACE_SUPPORT_FLAG_PRESENT;
                                        return HResult.S_OK;
                                    }
                                }
                                p_support.* = 0;
                                return HResult.S_OK;
                            }
                        }
                    }
                }
            }
        }

        // Headless fallback: sRGB (0) and HDR10 ST2084 (12) / scRGB (1) advertise standard presentation support.
        p_support.* = if (color_space == dxgi.DXGI_COLOR_SPACE_RGB_FULL_G22_NONE_P709 or
            color_space == dxgi.DXGI_COLOR_SPACE_RGB_FULL_G10_NONE_P709 or
            color_space == dxgi.DXGI_COLOR_SPACE_RGB_FULL_G2084_NONE_P2020)
            dxgi.DXGI_SWAP_CHAIN_COLOR_SPACE_SUPPORT_FLAG_PRESENT
        else
            0;
        return HResult.S_OK;
    }

    fn setColorSpace1(self_raw: *anyopaque, color_space: u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (dxgi.dxgiColorSpaceToVk(color_space) == null) {
            return HResult.E_INVALIDARG;
        }
        const changed = (self.color_space != color_space);
        self.color_space = color_space;
        if (changed and self.vk_surface != vk.NULL_HANDLE and self.vk_device != null) {
            self.recreateVkSwapchain(self.current_sync_interval, self.current_allow_tearing);
        }
        return HResult.S_OK;
    }

    fn resizeBuffers1(
        self_raw: *anyopaque,
        buffer_count: u32,
        width: u32,
        height: u32,
        new_format: dxgi.DXGI_FORMAT,
        flags: u32,
        _: ?[*]const u32,
        _: ?[*]const ?*anyopaque,
    ) callconv(win_cc) i32 {
        return resizeBuffers(self_raw, buffer_count, width, height, new_format, flags);
    }
};

const swapchain_vtbl = IDXGISwapChain3Vtbl{
    .QueryInterface = SwapChain.queryInterface,
    .AddRef = SwapChain.addRef,
    .Release = SwapChain.release,
    .SetPrivateData = SwapChain.setPrivateData,
    .SetPrivateDataInterface = SwapChain.setPrivateDataInterface,
    .GetPrivateData = SwapChain.getPrivateData,
    .GetParent = SwapChain.getParent,
    .GetDevice = SwapChain.getDevice,
    .Present = SwapChain.present,
    .GetBuffer = SwapChain.getBuffer,
    .SetFullscreenState = SwapChain.setFullscreenState,
    .GetFullscreenState = SwapChain.getFullscreenState,
    .GetDesc = SwapChain.getDesc,
    .ResizeBuffers = SwapChain.resizeBuffers,
    .ResizeTarget = SwapChain.resizeTarget,
    .GetContainingOutput = SwapChain.getContainingOutput,
    .GetFrameStatistics = SwapChain.getFrameStatistics,
    .GetLastPresentCount = SwapChain.getLastPresentCount,
    .GetDesc1 = SwapChain.getDesc1,
    .GetFullscreenDesc = SwapChain.getFullscreenDesc,
    .GetHwnd = SwapChain.getHwnd,
    .GetCoreWindow = SwapChain.getCoreWindow,
    .Present1 = SwapChain.present1,
    .IsTemporaryMonoSupported = SwapChain.isTemporaryMonoSupported,
    .GetRestrictToOutput = SwapChain.getRestrictToOutput,
    .SetBackgroundColor = SwapChain.setBackgroundColor,
    .GetBackgroundColor = SwapChain.getBackgroundColor,
    .SetRotation = SwapChain.setRotation,
    .GetRotation = SwapChain.getRotation,
    .SetSourceSize = SwapChain.setSourceSize,
    .GetSourceSize = SwapChain.getSourceSize,
    .SetMaximumFrameLatency = SwapChain.setMaximumFrameLatency,
    .GetMaximumFrameLatency = SwapChain.getMaximumFrameLatency,
    .GetFrameLatencyWaitableObject = SwapChain.getFrameLatencyWaitableObject,
    .SetMatrixTransform = SwapChain.setMatrixTransform,
    .GetMatrixTransform = SwapChain.getMatrixTransform,
    .GetCurrentBackBufferIndex = SwapChain.getCurrentBackBufferIndex,
    .CheckColorSpaceSupport = SwapChain.checkColorSpaceSupport,
    .SetColorSpace1 = SwapChain.setColorSpace1,
    .ResizeBuffers1 = SwapChain.resizeBuffers1,
};
