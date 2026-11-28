// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// IDXGISwapChain / IDXGISwapChain1 COM implementation backed by VK_KHR_win32_surface
// and VK_KHR_swapchain (bridging into Vodka's Wayland WSI or offscreen GPU presentation).

const std = @import("std");
const abi = @import("../com/abi.zig");
const vk = @import("../vk/types.zig");
const vk_loader = @import("../vk/loader.zig");
const dxgi = @import("types.zig");
const adapter_mod = @import("adapter.zig");

const win_cc = abi.win_cc;
const HResult = abi.HResult;

pub const IDXGISwapChain1Vtbl = extern struct {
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
};

comptime {
    abi.assertVtableCount(IDXGISwapChain1Vtbl, 29);
    abi.assertVtableSlot(IDXGISwapChain1Vtbl, "GetDevice", 7);
    abi.assertVtableSlot(IDXGISwapChain1Vtbl, "Present", 8);
    abi.assertVtableSlot(IDXGISwapChain1Vtbl, "GetBuffer", 9);
    abi.assertVtableSlot(IDXGISwapChain1Vtbl, "GetDesc", 12);
    abi.assertVtableSlot(IDXGISwapChain1Vtbl, "ResizeBuffers", 13);
    abi.assertVtableSlot(IDXGISwapChain1Vtbl, "GetDesc1", 18);
    abi.assertVtableSlot(IDXGISwapChain1Vtbl, "Present1", 22);
    abi.assertVtableSlot(IDXGISwapChain1Vtbl, "GetRotation", 28);
}

pub const SwapChain = extern struct {
    lpVtbl: *const IDXGISwapChain1Vtbl = &swapchain_vtbl,
    refs: abi.ComRefCount = .{},
    parent_factory: ?*anyopaque = null,
    parent_addref: ?*const fn (*anyopaque) callconv(win_cc) u32 = null,
    parent_release: ?*const fn (*anyopaque) callconv(win_cc) u32 = null,
    parent_qi: ?*const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32 = null,
    device_unk: ?*abi.IUnknown = null,
    hwnd: ?*anyopaque = null,
    desc: dxgi.DXGI_SWAP_CHAIN_DESC = .{},
    desc1: dxgi.DXGI_SWAP_CHAIN_DESC1 = .{},
    fullscreen_desc: dxgi.DXGI_SWAP_CHAIN_FULLSCREEN_DESC = .{},
    bg_color: dxgi.DXGI_RGBA = .{},
    rotation: dxgi.DXGI_MODE_ROTATION = .IDENTITY,
    fullscreen: i32 = 0,
    present_count: u32 = 0,
    current_image_index: u32 = 0,
    image_count: u32 = 2,
    vk_loader_ptr: ?*const vk_loader.Loader = null,
    vk_instance: vk.Instance = null,
    vk_phys_dev: vk.PhysicalDevice = null,
    vk_device: vk.Device = null,
    vk_queue: vk.Queue = null,
    vk_surface: vk.SurfaceKHR = vk.NULL_HANDLE,
    vk_swapchain: vk.SwapchainKHR = vk.NULL_HANDLE,
    vk_images: [8]vk.Image = @splat(vk.NULL_HANDLE),
    owns_vk_device: bool = false,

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
        var d1 = desc1_in;
        if (d1.Width == 0) d1.Width = 1280;
        if (d1.Height == 0) d1.Height = 720;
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
            .fullscreen_desc = fs_desc_in,
            .fullscreen = if (fs_desc_in.Windowed == 0) 1 else 0,
            .vk_loader_ptr = loader,
            .vk_instance = vk_instance,
            .vk_phys_dev = vk_phys_dev,
        };
        ptr.syncLegacyDesc();

        if (parent_factory) |pf| {
            if (parent_addref) |ar| _ = ar(pf);
        }
        if (ptr.device_unk) |du| {
            _ = du.lpVtbl.AddRef(du);
        }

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
                    .{ .Numerator = 60, .Denominator = 1 },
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
        const inst = self.vk_instance orelse return;
        const phys = self.vk_phys_dev orelse return;

        // 1. Create logical VkDevice + graphics queue if we don't already share one from D3D11.
        if (self.vk_device == null) {
            if (loader.vkCreateDevice) |create_dev| {
                const prio = [_]f32{1.0};
                const qci = [_]vk.DeviceQueueCreateInfo{.{
                    .queueFamilyIndex = queue_family,
                    .queueCount = 1,
                    .pQueuePriorities = &prio,
                }};
                const exts = [_][*:0]const u8{"VK_KHR_swapchain"};
                const dci = vk.DeviceCreateInfo{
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
                        get_q(dev, queue_family, 0, &q);
                        self.vk_queue = q;
                    }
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

        self.recreateVkSwapchain(0);
    }

    fn recreateVkSwapchain(self: *SwapChain, sync_interval: u32) void {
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

        const allow_tearing = (self.desc1.Flags & dxgi.DXGI_SWAP_CHAIN_FLAG_ALLOW_TEARING) != 0;
        const present_mode = vk_loader.choosePresentMode(available_modes[0..mode_count], sync_interval, allow_tearing);

        const vk_fmt = dxgi.toVkFormat(self.desc1.Format);
        const sci = vk.SwapchainCreateInfoKHR{
            .surface = self.vk_surface,
            .minImageCount = @max(self.desc1.BufferCount, 2),
            .imageFormat = if (vk_fmt == .undefined) .b8g8r8a8_unorm else vk_fmt,
            .imageColorSpace = .srgb_nonlinear_khr,
            .imageExtent = .{ .width = self.desc1.Width, .height = self.desc1.Height },
            .imageArrayLayers = 1,
            .imageUsage = vk.ImageUsageFlags.COLOR_ATTACHMENT | vk.ImageUsageFlags.TRANSFER_DST | vk.ImageUsageFlags.TRANSFER_SRC,
            .presentMode = present_mode,
            .oldSwapchain = self.vk_swapchain,
        };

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
            riid.eql(abi.IID.IDXGISwapChain1))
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
                    if (self.owns_vk_device) {
                        if (loader.vkDestroyDevice) |d| d(dev, null);
                    }
                }
                if (self.vk_surface != vk.NULL_HANDLE and self.vk_instance != null) {
                    if (loader.vkDestroySurfaceKHR) |d| d(self.vk_instance, self.vk_surface, null);
                }
            }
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

    fn present(self_raw: *anyopaque, sync_interval: u32, flags: u32) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        _ = flags;

        if (self.vk_loader_ptr) |loader| {
            if (self.vk_device != null and self.vk_queue != null and self.vk_swapchain != vk.NULL_HANDLE) {
                var img_idx: u32 = self.current_image_index;
                if (loader.vkAcquireNextImageKHR) |acq| {
                    _ = acq(self.vk_device, self.vk_swapchain, std.math.maxInt(u64), vk.NULL_HANDLE, vk.NULL_HANDLE, &img_idx);
                }
                if (loader.vkQueuePresentKHR) |qp| {
                    const scs = [_]vk.SwapchainKHR{self.vk_swapchain};
                    const idxs = [_]u32{img_idx};
                    const pi = vk.PresentInfoKHR{
                        .swapchainCount = 1,
                        .pSwapchains = &scs,
                        .pImageIndices = &idxs,
                    };
                    const res = qp(self.vk_queue, &pi);
                    if (res == .error_out_of_date_khr) {
                        self.recreateVkSwapchain(sync_interval);
                    }
                }
                self.current_image_index = (img_idx + 1) % @max(self.image_count, 1);
            }
        }

        self.present_count +%= 1;
        return HResult.S_OK;
    }

    fn getBuffer(self_raw: *anyopaque, buffer_idx: u32, _: *const abi.Guid, pp_surface: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (buffer_idx >= self.desc1.BufferCount) {
            pp_surface.* = null;
            return HResult.DXGI_ERROR_INVALID_CALL;
        }
        // Phase 2 wires ID3D11Texture2D backbuffer wrapper via IID_IBittersVulkanBridge.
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
        if (width > 0) self.desc1.Width = width;
        if (height > 0) self.desc1.Height = height;
        if (new_format != .UNKNOWN) self.desc1.Format = new_format;
        self.desc1.Flags = flags;
        self.syncLegacyDesc();
        self.recreateVkSwapchain(1);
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
};

const swapchain_vtbl = IDXGISwapChain1Vtbl{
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
};
