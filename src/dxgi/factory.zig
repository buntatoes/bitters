// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// IDXGIFactory through IDXGIFactory6 COM implementation backed by Vulkan 1.3/1.4.

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("../com/abi.zig");
const vk = @import("../vk/types.zig");
const vk_loader = @import("../vk/loader.zig");
const vk_vendor = @import("../vk/vendor.zig");
const dxgi = @import("types.zig");
const adapter_mod = @import("adapter.zig");
const swapchain_mod = @import("swapchain.zig");

const win_cc = abi.win_cc;
const HResult = abi.HResult;

pub const IDXGIFactory6Vtbl = extern struct {
    // IUnknown (0..2)
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    // IDXGIObject (3..6)
    SetPrivateData: *const fn (*anyopaque, *const abi.Guid, u32, ?*const anyopaque) callconv(win_cc) i32,
    SetPrivateDataInterface: *const fn (*anyopaque, *const abi.Guid, ?*const anyopaque) callconv(win_cc) i32,
    GetPrivateData: *const fn (*anyopaque, *const abi.Guid, *u32, ?*anyopaque) callconv(win_cc) i32,
    GetParent: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    // IDXGIFactory (7..11)
    EnumAdapters: *const fn (*anyopaque, u32, *?*anyopaque) callconv(win_cc) i32,
    MakeWindowAssociation: *const fn (*anyopaque, ?*anyopaque, u32) callconv(win_cc) i32,
    GetWindowAssociation: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    CreateSwapChain: *const fn (*anyopaque, ?*anyopaque, *dxgi.DXGI_SWAP_CHAIN_DESC, *?*anyopaque) callconv(win_cc) i32,
    CreateSoftwareAdapter: *const fn (*anyopaque, ?*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    // IDXGIFactory1 (12..13)
    EnumAdapters1: *const fn (*anyopaque, u32, *?*anyopaque) callconv(win_cc) i32,
    IsCurrent: *const fn (*anyopaque) callconv(win_cc) i32,
    // IDXGIFactory2 (14..24)
    IsWindowedStereoEnabled: *const fn (*anyopaque) callconv(win_cc) i32,
    CreateSwapChainForHwnd: *const fn (*anyopaque, ?*anyopaque, ?*anyopaque, *const dxgi.DXGI_SWAP_CHAIN_DESC1, ?*const dxgi.DXGI_SWAP_CHAIN_FULLSCREEN_DESC, ?*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    CreateSwapChainForCoreWindow: *const fn (*anyopaque, ?*anyopaque, ?*anyopaque, *const dxgi.DXGI_SWAP_CHAIN_DESC1, ?*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    GetSharedResourceAdapterLuid: *const fn (*anyopaque, ?*anyopaque, *dxgi.LUID) callconv(win_cc) i32,
    RegisterStereoStatusWindow: *const fn (*anyopaque, ?*anyopaque, u32, *u32) callconv(win_cc) i32,
    RegisterStereoStatusEvent: *const fn (*anyopaque, ?*anyopaque, *u32) callconv(win_cc) i32,
    UnregisterStereoStatus: *const fn (*anyopaque, u32) callconv(win_cc) void,
    RegisterOcclusionStatusWindow: *const fn (*anyopaque, ?*anyopaque, u32, *u32) callconv(win_cc) i32,
    RegisterOcclusionStatusEvent: *const fn (*anyopaque, ?*anyopaque, *u32) callconv(win_cc) i32,
    UnregisterOcclusionStatus: *const fn (*anyopaque, u32) callconv(win_cc) void,
    CreateSwapChainForComposition: *const fn (*anyopaque, ?*anyopaque, *const dxgi.DXGI_SWAP_CHAIN_DESC1, ?*anyopaque, *?*anyopaque) callconv(win_cc) i32,
    // IDXGIFactory3 (25)
    GetCreationFlags: *const fn (*anyopaque) callconv(win_cc) u32,
    // IDXGIFactory4 (26..27)
    EnumAdapterByLuid: *const fn (*anyopaque, dxgi.LUID, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    EnumWarpAdapter: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    // IDXGIFactory5 (28)
    CheckFeatureSupport: *const fn (*anyopaque, u32, ?*anyopaque, u32) callconv(win_cc) i32,
    // IDXGIFactory6 (29)
    EnumAdapterByGpuPreference: *const fn (*anyopaque, u32, u32, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
};

pub const IDXGIFactory2Vtbl = IDXGIFactory6Vtbl;

comptime {
    abi.assertVtableCount(IDXGIFactory6Vtbl, 30);
    abi.assertVtableSlot(IDXGIFactory6Vtbl, "EnumAdapters", 7);
    abi.assertVtableSlot(IDXGIFactory6Vtbl, "MakeWindowAssociation", 8);
    abi.assertVtableSlot(IDXGIFactory6Vtbl, "CreateSwapChain", 10);
    abi.assertVtableSlot(IDXGIFactory6Vtbl, "EnumAdapters1", 12);
    abi.assertVtableSlot(IDXGIFactory6Vtbl, "IsCurrent", 13);
    abi.assertVtableSlot(IDXGIFactory6Vtbl, "CreateSwapChainForHwnd", 15);
    abi.assertVtableSlot(IDXGIFactory6Vtbl, "CreateSwapChainForComposition", 24);
    abi.assertVtableSlot(IDXGIFactory6Vtbl, "GetCreationFlags", 25);
    abi.assertVtableSlot(IDXGIFactory6Vtbl, "EnumAdapterByLuid", 26);
    abi.assertVtableSlot(IDXGIFactory6Vtbl, "EnumWarpAdapter", 27);
    abi.assertVtableSlot(IDXGIFactory6Vtbl, "CheckFeatureSupport", 28);
    abi.assertVtableSlot(IDXGIFactory6Vtbl, "EnumAdapterByGpuPreference", 29);
}

pub const MAX_ADAPTERS: usize = 8;

fn isEnvFlagEnabled(name: [*:0]const u8) bool {
    var buf: [32]u8 = undefined;
    var val_opt: ?[]const u8 = null;
    if (builtin.os.tag == .windows) {
        const K32 = struct {
            extern "kernel32" fn GetEnvironmentVariableA([*:0]const u8, [*]u8, u32) callconv(.winapi) u32;
        };
        const n = K32.GetEnvironmentVariableA(name, &buf, buf.len);
        if (n > 0 and n < buf.len) val_opt = buf[0..n];
    } else if (builtin.os.tag == .linux) {
        const fd_raw = std.os.linux.open("/proc/self/environ", .{ .ACCMODE = .RDONLY }, 0);
        if (@as(isize, @bitCast(fd_raw)) >= 0) {
            const fd: i32 = @intCast(fd_raw);
            defer _ = std.os.linux.close(fd);
            const key = std.mem.span(name);
            var chunk: [4096]u8 = undefined;
            var entry: [128]u8 = undefined;
            var elen: usize = 0;
            var overflow = false;
            outer: while (true) {
                const r_raw = std.os.linux.read(fd, &chunk, chunk.len);
                const r: isize = @bitCast(r_raw);
                if (r <= 0) break;
                for (chunk[0..@intCast(r)]) |b| {
                    if (b == 0) {
                        if (!overflow and elen > key.len + 1 and std.mem.startsWith(u8, entry[0..elen], key) and entry[key.len] == '=') {
                            const v = entry[key.len + 1 .. elen];
                            const cn = @min(v.len, buf.len);
                            @memcpy(buf[0..cn], v[0..cn]);
                            val_opt = buf[0..cn];
                            break :outer;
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
        }
    }
    const raw = val_opt orelse return false;
    const trimmed = std.mem.trim(u8, raw, " \t\r\n");
    return trimmed.len > 0 and !std.mem.eql(u8, trimmed, "0") and !std.ascii.eqlIgnoreCase(trimmed, "false");
}

/// Returns true if an adapter with `vendor_id` should be hidden by VODKA_HIDE_NVIDIA_GPU / VODKA_HIDE_AMD_GPU.
pub fn shouldHideAdapterVendor(vendor_id: u32, hide_nvidia: bool, hide_amd: bool) bool {
    if (hide_nvidia and vendor_id == vk_vendor.NVIDIA) return true;
    if (hide_amd and vendor_id == vk_vendor.AMD) return true;
    return false;
}

pub const FactoryState = struct {
    has_vk: bool = false,
    loader: vk_loader.Loader = .{},
    profile: vk_loader.FeatureProfile = .{},
    vk_instance: vk.Instance = null,
    adapter_count: u32 = 0,
    adapters: [MAX_ADAPTERS]adapter_mod.AdapterInfo = @splat(.{}),
};

pub const Factory = extern struct {
    lpVtbl: *const IDXGIFactory2Vtbl = &factory_vtbl,
    refs: abi.ComRefCount = .{},
    assoc_hwnd: ?*anyopaque = null,
    assoc_flags: u32 = 0,
    state: *FactoryState,

    pub fn create(loader_opt: ?vk_loader.Loader) ?*Factory {
        const st = std.heap.page_allocator.create(FactoryState) catch return null;
        st.* = .{};
        const ptr = std.heap.page_allocator.create(Factory) catch {
            std.heap.page_allocator.destroy(st);
            return null;
        };
        ptr.* = .{ .state = st };
        if (loader_opt) |ldr| {
            st.loader = ldr;
            st.has_vk = true;
            ptr.initVulkan();
        }
        if (st.adapter_count == 0) {
            // Ensure at least one adapter descriptor exists even in headless host unit tests.
            var fallback = adapter_mod.AdapterInfo{};
            const name = "Bitters Vulkan 1.4 Adapter";
            @memcpy(fallback.name[0..name.len], name);
            st.adapters[0] = fallback;
            st.adapter_count = 1;
        }
        return ptr;
    }

    fn initVulkan(self: *Factory) void {
        const st = self.state;
        const create_inst = st.loader.vkCreateInstance orelse return;
        const api_ver = st.loader.queryInstanceVersion();
        const target_ver = if (api_ver >= vk.API_VERSION_1_4) vk.API_VERSION_1_4 else vk.API_VERSION_1_3;
        st.profile = vk_loader.FeatureProfile.fromApiVersion(target_ver);

        const app_info = vk.ApplicationInfo{
            .pApplicationName = "Bitters DXGI",
            .applicationVersion = 1,
            .pEngineName = "Bitters",
            .engineVersion = 1,
            .apiVersion = target_ver,
        };

        const wsi_hdr_exts = [_][*:0]const u8{
            "VK_KHR_surface",
            "VK_KHR_win32_surface",
            "VK_EXT_swapchain_colorspace",
        };
        const wsi_exts = [_][*:0]const u8{
            "VK_KHR_surface",
            "VK_KHR_win32_surface",
        };

        var ici = vk.InstanceCreateInfo{
            .pApplicationInfo = &app_info,
            .enabledExtensionCount = wsi_hdr_exts.len,
            .ppEnabledExtensionNames = &wsi_hdr_exts,
        };

        var inst: vk.Instance = null;
        var res = create_inst(&ici, null, &inst);
        if (res != .success or inst == null) {
            ici.enabledExtensionCount = wsi_exts.len;
            ici.ppEnabledExtensionNames = &wsi_exts;
            res = create_inst(&ici, null, &inst);
        }
        if (res != .success or inst == null) {
            // Fallback without WSI extensions (e.g. minimal headless Vulkan driver).
            ici.enabledExtensionCount = 0;
            ici.ppEnabledExtensionNames = null;
            res = create_inst(&ici, null, &inst);
            if (res != .success or inst == null) return;
        } else {
            st.profile.win32_surface = true;
            st.profile.swapchain = true;
        }

        st.vk_instance = inst;
        st.loader.loadInstanceFns(inst);

        const hide_nvidia = isEnvFlagEnabled("VODKA_HIDE_NVIDIA_GPU");
        const hide_amd = isEnvFlagEnabled("VODKA_HIDE_AMD_GPU");

        if (st.loader.vkEnumeratePhysicalDevices) |enum_devs| {
            var count: u32 = 0;
            if (enum_devs(inst, &count, null) == .success and count > 0) {
                var devs: [MAX_ADAPTERS]vk.PhysicalDevice = @splat(null);
                var cap: u32 = @min(count, MAX_ADAPTERS);
                const enum_rc = enum_devs(inst, &cap, &devs);
                if ((enum_rc == .success or enum_rc == .incomplete) and cap > 0) {
                    var all_infos: [MAX_ADAPTERS]adapter_mod.AdapterInfo = @splat(.{});
                    var scores: [MAX_ADAPTERS]u32 = @splat(0);
                    var kept: u32 = 0;
                    for (0..cap) |i| {
                        const info = adapter_mod.Adapter.queryPhysicalDeviceInfo(&st.loader, devs[i], @intCast(i));
                        all_infos[i] = info;
                        if (shouldHideAdapterVendor(info.vendor_id, hide_nvidia, hide_amd)) continue;
                        st.adapters[kept] = info;
                        scores[kept] = vk_vendor.scorePhysicalDevice(
                            info.vendor_id,
                            info.device_id,
                            info.api_version,
                            info.device_type,
                        );
                        kept += 1;
                    }
                    // If hide flags would filter out every GPU on a single-GPU box, keep the enumerated list.
                    if (kept == 0) {
                        for (0..cap) |i| {
                            st.adapters[i] = all_infos[i];
                            scores[i] = vk_vendor.scorePhysicalDevice(
                                all_infos[i].vendor_id,
                                all_infos[i].device_id,
                                all_infos[i].api_version,
                                all_infos[i].device_type,
                            );
                        }
                        kept = cap;
                    }
                    // Sort adapters descending by hardware priority so Adapter 0 is always
                    // the highest-performance discrete GPU ahead of iGPUs and software renderers.
                    var i: usize = 1;
                    while (i < kept) : (i += 1) {
                        const key_info = st.adapters[i];
                        const key_score = scores[i];
                        var j: usize = i;
                        while (j > 0 and scores[j - 1] < key_score) : (j -= 1) {
                            st.adapters[j] = st.adapters[j - 1];
                            scores[j] = scores[j - 1];
                        }
                        st.adapters[j] = key_info;
                        scores[j] = key_score;
                    }
                    st.adapter_count = kept;
                }
            }
        }
    }

    fn fromOpaque(p: *anyopaque) *Factory {
        return @ptrCast(@alignCast(p));
    }

    pub fn queryInterface(self_raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (riid.eql(abi.IID.IUnknown) or
            riid.eql(abi.IID.IDXGIObject) or
            riid.eql(abi.IID.IDXGIFactory) or
            riid.eql(abi.IID.IDXGIFactory1) or
            riid.eql(abi.IID.IDXGIFactory2) or
            riid.eql(abi.IID.IDXGIFactory3) or
            riid.eql(abi.IID.IDXGIFactory4) or
            riid.eql(abi.IID.IDXGIFactory5) or
            riid.eql(abi.IID.IDXGIFactory6))
        {
            _ = self.refs.addRef();
            ppv.* = self;
            return HResult.S_OK;
        }
        ppv.* = null;
        return HResult.E_NOINTERFACE;
    }

    pub fn addRef(self_raw: *anyopaque) callconv(win_cc) u32 {
        return fromOpaque(self_raw).refs.addRef();
    }

    pub fn release(self_raw: *anyopaque) callconv(win_cc) u32 {
        const self = fromOpaque(self_raw);
        const remaining = self.refs.release();
        if (remaining == 0) {
            if (self.state.vk_instance) |inst| {
                if (self.state.loader.vkDestroyInstance) |destroy_inst| destroy_inst(inst, null);
            }
            std.heap.page_allocator.destroy(self.state);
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
    fn getParent(_: *anyopaque, _: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        ppv.* = null;
        return HResult.E_NOINTERFACE;
    }

    fn enumAdaptersCommon(self: *Factory, index: u32, pp_adapter: *?*anyopaque) i32 {
        if (index >= self.state.adapter_count) {
            pp_adapter.* = null;
            return HResult.DXGI_ERROR_NOT_FOUND;
        }
        const ad = adapter_mod.Adapter.create(
            self,
            Factory.addRef,
            Factory.release,
            Factory.queryInterface,
            self.state.adapters[index],
        ) orelse {
            pp_adapter.* = null;
            return HResult.E_OUTOFMEMORY;
        };
        pp_adapter.* = ad;
        return HResult.S_OK;
    }

    fn enumAdapters(self_raw: *anyopaque, index: u32, pp_adapter: *?*anyopaque) callconv(win_cc) i32 {
        return enumAdaptersCommon(fromOpaque(self_raw), index, pp_adapter);
    }

    fn enumAdapters1(self_raw: *anyopaque, index: u32, pp_adapter: *?*anyopaque) callconv(win_cc) i32 {
        return enumAdaptersCommon(fromOpaque(self_raw), index, pp_adapter);
    }

    fn makeWindowAssociation(self_raw: *anyopaque, hwnd: ?*anyopaque, flags: u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        self.assoc_hwnd = hwnd;
        self.assoc_flags = flags;
        return HResult.S_OK;
    }

    fn getWindowAssociation(self_raw: *anyopaque, out_hwnd: *?*anyopaque) callconv(win_cc) i32 {
        out_hwnd.* = fromOpaque(self_raw).assoc_hwnd;
        return HResult.S_OK;
    }

    fn createSwapChain(self_raw: *anyopaque, device: ?*anyopaque, desc: *dxgi.DXGI_SWAP_CHAIN_DESC, pp_swapchain: *?*anyopaque) callconv(win_cc) i32 {
        const d1 = dxgi.DXGI_SWAP_CHAIN_DESC1{
            .Width = desc.BufferDesc.Width,
            .Height = desc.BufferDesc.Height,
            .Format = desc.BufferDesc.Format,
            .SampleDesc = desc.SampleDesc,
            .BufferUsage = desc.BufferUsage,
            .BufferCount = desc.BufferCount,
            .SwapEffect = desc.SwapEffect,
            .Flags = desc.Flags,
        };
        const fs = dxgi.DXGI_SWAP_CHAIN_FULLSCREEN_DESC{
            .RefreshRate = desc.BufferDesc.RefreshRate,
            .ScanlineOrdering = desc.BufferDesc.ScanlineOrdering,
            .Scaling = desc.BufferDesc.Scaling,
            .Windowed = desc.Windowed,
        };
        return createSwapChainForHwnd(self_raw, device, desc.OutputWindow, &d1, &fs, null, pp_swapchain);
    }

    fn createSoftwareAdapter(_: *anyopaque, _: ?*anyopaque, pp_adapter: *?*anyopaque) callconv(win_cc) i32 {
        pp_adapter.* = null;
        return HResult.E_NOTIMPL;
    }

    fn isCurrent(_: *anyopaque) callconv(win_cc) i32 {
        return 1;
    }

    fn isWindowedStereoEnabled(_: *anyopaque) callconv(win_cc) i32 {
        return 0;
    }

    fn createSwapChainForHwnd(
        self_raw: *anyopaque,
        device: ?*anyopaque,
        hwnd: ?*anyopaque,
        desc: *const dxgi.DXGI_SWAP_CHAIN_DESC1,
        fs_desc: ?*const dxgi.DXGI_SWAP_CHAIN_FULLSCREEN_DESC,
        _: ?*anyopaque,
        pp_swapchain: *?*anyopaque,
    ) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        const st = self.state;
        const fs = if (fs_desc) |f| f.* else dxgi.DXGI_SWAP_CHAIN_FULLSCREEN_DESC{};
        const phys = if (st.adapter_count > 0) st.adapters[0].phys_dev else null;
        const qfam = if (st.adapter_count > 0) st.adapters[0].graphics_queue_family else 0;

        const sc = swapchain_mod.SwapChain.create(
            self,
            Factory.addRef,
            Factory.release,
            Factory.queryInterface,
            device,
            hwnd,
            desc.*,
            fs,
            if (st.has_vk) &st.loader else null,
            st.vk_instance,
            phys,
            qfam,
        ) orelse {
            pp_swapchain.* = null;
            return HResult.E_OUTOFMEMORY;
        };
        pp_swapchain.* = sc;
        return HResult.S_OK;
    }

    fn createSwapChainForCoreWindow(_: *anyopaque, _: ?*anyopaque, _: ?*anyopaque, _: *const dxgi.DXGI_SWAP_CHAIN_DESC1, _: ?*anyopaque, pp: *?*anyopaque) callconv(win_cc) i32 {
        pp.* = null;
        return HResult.E_NOTIMPL;
    }
    fn getSharedResourceAdapterLuid(_: *anyopaque, _: ?*anyopaque, luid: *dxgi.LUID) callconv(win_cc) i32 {
        luid.* = .{ .LowPart = 1, .HighPart = 0 };
        return HResult.S_OK;
    }
    fn registerStereoStatusWindow(_: *anyopaque, _: ?*anyopaque, _: u32, cookie: *u32) callconv(win_cc) i32 {
        cookie.* = 1;
        return HResult.S_OK;
    }
    fn registerStereoStatusEvent(_: *anyopaque, _: ?*anyopaque, cookie: *u32) callconv(win_cc) i32 {
        cookie.* = 1;
        return HResult.S_OK;
    }
    fn unregisterStereoStatus(_: *anyopaque, _: u32) callconv(win_cc) void {}
    fn registerOcclusionStatusWindow(_: *anyopaque, _: ?*anyopaque, _: u32, cookie: *u32) callconv(win_cc) i32 {
        cookie.* = 1;
        return HResult.S_OK;
    }
    fn registerOcclusionStatusEvent(_: *anyopaque, _: ?*anyopaque, cookie: *u32) callconv(win_cc) i32 {
        cookie.* = 1;
        return HResult.S_OK;
    }
    fn unregisterOcclusionStatus(_: *anyopaque, _: u32) callconv(win_cc) void {}
    fn createSwapChainForComposition(_: *anyopaque, _: ?*anyopaque, _: *const dxgi.DXGI_SWAP_CHAIN_DESC1, _: ?*anyopaque, pp: *?*anyopaque) callconv(win_cc) i32 {
        pp.* = null;
        return HResult.E_NOTIMPL;
    }

    fn getCreationFlags(_: *anyopaque) callconv(win_cc) u32 {
        return 0;
    }

    fn enumAdapterByLuid(self_raw: *anyopaque, luid: dxgi.LUID, riid: *const abi.Guid, pp_adapter: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        var match_idx: u32 = 0;
        for (0..self.state.adapter_count) |i| {
            if (self.state.adapters[i].luid_low == luid.LowPart and luid.HighPart == 0) {
                match_idx = @intCast(i);
                break;
            }
        }
        var ad_raw: ?*anyopaque = null;
        const hr = self.enumAdaptersCommon(match_idx, &ad_raw);
        if (HResult.failed(hr) or ad_raw == null) {
            pp_adapter.* = null;
            return hr;
        }
        const ad: *adapter_mod.Adapter = @ptrCast(@alignCast(ad_raw.?));
        const qhr = ad.lpVtbl.QueryInterface(ad, riid, pp_adapter);
        _ = ad.lpVtbl.Release(ad);
        return qhr;
    }

    fn enumWarpAdapter(self_raw: *anyopaque, riid: *const abi.Guid, pp_adapter: *?*anyopaque) callconv(win_cc) i32 {
        return enumAdapterByGpuPreference(self_raw, 0, 0, riid, pp_adapter);
    }

    fn checkFeatureSupport(_: *anyopaque, feature: u32, support_data: ?*anyopaque, support_data_size: u32) callconv(win_cc) i32 {
        // DXGI_FEATURE_PRESENT_ALLOW_TEARING (0)
        if (feature == 0 and support_data != null and support_data_size >= @sizeOf(i32)) {
            const out: *i32 = @ptrCast(@alignCast(support_data.?));
            out.* = 0;
            return HResult.S_OK;
        }
        return HResult.E_INVALIDARG;
    }

    fn enumAdapterByGpuPreference(self_raw: *anyopaque, adapter_idx: u32, _: u32, riid: *const abi.Guid, pp_adapter: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        var ad_raw: ?*anyopaque = null;
        const hr = self.enumAdaptersCommon(adapter_idx, &ad_raw);
        if (HResult.failed(hr) or ad_raw == null) {
            pp_adapter.* = null;
            return hr;
        }
        const ad: *adapter_mod.Adapter = @ptrCast(@alignCast(ad_raw.?));
        const qhr = ad.lpVtbl.QueryInterface(ad, riid, pp_adapter);
        _ = ad.lpVtbl.Release(ad);
        return qhr;
    }
};

const factory_vtbl = IDXGIFactory6Vtbl{
    .QueryInterface = Factory.queryInterface,
    .AddRef = Factory.addRef,
    .Release = Factory.release,
    .SetPrivateData = Factory.setPrivateData,
    .SetPrivateDataInterface = Factory.setPrivateDataInterface,
    .GetPrivateData = Factory.getPrivateData,
    .GetParent = Factory.getParent,
    .EnumAdapters = Factory.enumAdapters,
    .MakeWindowAssociation = Factory.makeWindowAssociation,
    .GetWindowAssociation = Factory.getWindowAssociation,
    .CreateSwapChain = Factory.createSwapChain,
    .CreateSoftwareAdapter = Factory.createSoftwareAdapter,
    .EnumAdapters1 = Factory.enumAdapters1,
    .IsCurrent = Factory.isCurrent,
    .IsWindowedStereoEnabled = Factory.isWindowedStereoEnabled,
    .CreateSwapChainForHwnd = Factory.createSwapChainForHwnd,
    .CreateSwapChainForCoreWindow = Factory.createSwapChainForCoreWindow,
    .GetSharedResourceAdapterLuid = Factory.getSharedResourceAdapterLuid,
    .RegisterStereoStatusWindow = Factory.registerStereoStatusWindow,
    .RegisterStereoStatusEvent = Factory.registerStereoStatusEvent,
    .UnregisterStereoStatus = Factory.unregisterStereoStatus,
    .RegisterOcclusionStatusWindow = Factory.registerOcclusionStatusWindow,
    .RegisterOcclusionStatusEvent = Factory.registerOcclusionStatusEvent,
    .UnregisterOcclusionStatus = Factory.unregisterOcclusionStatus,
    .CreateSwapChainForComposition = Factory.createSwapChainForComposition,
    .GetCreationFlags = Factory.getCreationFlags,
    .EnumAdapterByLuid = Factory.enumAdapterByLuid,
    .EnumWarpAdapter = Factory.enumWarpAdapter,
    .CheckFeatureSupport = Factory.checkFeatureSupport,
    .EnumAdapterByGpuPreference = Factory.enumAdapterByGpuPreference,
};

pub fn createFactoryCommon(riid: *const abi.Guid, pp_factory: *?*anyopaque) i32 {
    const loader = vk_loader.Loader.loadSystem();
    const factory = Factory.create(loader) orelse {
        pp_factory.* = null;
        return HResult.E_OUTOFMEMORY;
    };
    const hr = factory.lpVtbl.QueryInterface(factory, riid, pp_factory);
    _ = factory.lpVtbl.Release(factory);
    return hr;
}

test "DXGI Factory2 -> Adapter1 -> Output -> SwapChain1 COM lifecycle and Present" {
    var factory_raw: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, createFactoryCommon(&abi.IID.IDXGIFactory2, &factory_raw));
    const fac: *Factory = @ptrCast(@alignCast(factory_raw.?));
    defer _ = fac.lpVtbl.Release(fac);

    // Enumerate adapter 0 & query desc1.
    var ad_raw: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, fac.lpVtbl.EnumAdapters1(fac, 0, &ad_raw));
    const ad: *adapter_mod.Adapter = @ptrCast(@alignCast(ad_raw.?));
    defer _ = ad.lpVtbl.Release(ad);

    var desc1 = dxgi.DXGI_ADAPTER_DESC1{};
    try std.testing.expectEqual(HResult.S_OK, ad.lpVtbl.GetDesc1(ad, &desc1));
    try std.testing.expect(desc1.Description[0] != 0);
    try std.testing.expect(desc1.DedicatedVideoMemory > 0);

    // Out-of-range adapter returns DXGI_ERROR_NOT_FOUND.
    var missing: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.DXGI_ERROR_NOT_FOUND, fac.lpVtbl.EnumAdapters1(fac, 99, &missing));

    // Enumerate output 0.
    var out_raw: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, ad.lpVtbl.EnumOutputs(ad, 0, &out_raw));
    const out: *adapter_mod.Output = @ptrCast(@alignCast(out_raw.?));
    defer _ = out.lpVtbl.Release(out);

    var out_desc = dxgi.DXGI_OUTPUT_DESC{};
    try std.testing.expectEqual(HResult.S_OK, out.lpVtbl.GetDesc(out, &out_desc));
    try std.testing.expectEqual(@as(i32, 1), out_desc.AttachedToDesktop);

    // Create swapchain, resize, and present.
    var sc_desc = dxgi.DXGI_SWAP_CHAIN_DESC{
        .BufferDesc = .{ .Width = 800, .Height = 600, .Format = .B8G8R8A8_UNORM },
        .BufferCount = 2,
        .Windowed = 1,
    };
    var sc_raw: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, fac.lpVtbl.CreateSwapChain(fac, null, &sc_desc, &sc_raw));
    const sc: *swapchain_mod.SwapChain = @ptrCast(@alignCast(sc_raw.?));
    defer _ = sc.lpVtbl.Release(sc);

    try std.testing.expectEqual(HResult.S_OK, sc.lpVtbl.Present(sc, 1, 0));
    try std.testing.expectEqual(HResult.S_OK, sc.lpVtbl.Present1(sc, 0, 0, null));
    var count: u32 = 0;
    try std.testing.expectEqual(HResult.S_OK, sc.lpVtbl.GetLastPresentCount(sc, &count));
    try std.testing.expectEqual(@as(u32, 2), count);

    try std.testing.expectEqual(HResult.S_OK, sc.lpVtbl.ResizeBuffers(sc, 3, 1920, 1080, .R8G8B8A8_UNORM, 0));
    var sc_desc1 = dxgi.DXGI_SWAP_CHAIN_DESC1{};
    try std.testing.expectEqual(HResult.S_OK, sc.lpVtbl.GetDesc1(sc, &sc_desc1));
    try std.testing.expectEqual(@as(u32, 1920), sc_desc1.Width);
    try std.testing.expectEqual(@as(u32, 1080), sc_desc1.Height);
    try std.testing.expectEqual(@as(u32, 3), sc_desc1.BufferCount);
    try std.testing.expectEqual(dxgi.DXGI_FORMAT.R8G8B8A8_UNORM, sc_desc1.Format);
}
