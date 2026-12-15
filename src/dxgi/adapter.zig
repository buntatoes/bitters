// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// IDXGIAdapter / IDXGIAdapter1 and IDXGIOutput COM implementations backed by Vulkan physical devices.

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("../com/abi.zig");
const vk = @import("../vk/types.zig");
const vk_loader = @import("../vk/loader.zig");
const vk_vendor = @import("../vk/vendor.zig");
const dxgi = @import("types.zig");
const trace = @import("../d3d11/trace.zig");
const adapter_h = @import("adapter_core_h");

const win_cc = abi.win_cc;
const HResult = abi.HResult;

pub const IDXGIOutputVtbl = extern struct {
    // IUnknown (0..2)
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    // IDXGIObject (3..6)
    SetPrivateData: *const fn (*anyopaque, *const abi.Guid, u32, ?*const anyopaque) callconv(win_cc) i32,
    SetPrivateDataInterface: *const fn (*anyopaque, *const abi.Guid, ?*const anyopaque) callconv(win_cc) i32,
    GetPrivateData: *const fn (*anyopaque, *const abi.Guid, *u32, ?*anyopaque) callconv(win_cc) i32,
    GetParent: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    // IDXGIOutput (7..18)
    GetDesc: *const fn (*anyopaque, *dxgi.DXGI_OUTPUT_DESC) callconv(win_cc) i32,
    GetDisplayModeList: *const fn (*anyopaque, dxgi.DXGI_FORMAT, u32, *u32, ?[*]dxgi.DXGI_MODE_DESC) callconv(win_cc) i32,
    FindClosestMatchingMode: *const fn (*anyopaque, *const dxgi.DXGI_MODE_DESC, *dxgi.DXGI_MODE_DESC, ?*anyopaque) callconv(win_cc) i32,
    WaitForVBlank: *const fn (*anyopaque) callconv(win_cc) i32,
    TakeOwnership: *const fn (*anyopaque, ?*anyopaque, i32) callconv(win_cc) i32,
    ReleaseOwnership: *const fn (*anyopaque) callconv(win_cc) void,
    GetGammaControlCapabilities: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    SetGammaControl: *const fn (*anyopaque, ?*const anyopaque) callconv(win_cc) i32,
    GetGammaControl: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    SetDisplaySurface: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    GetDisplaySurfaceData: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) i32,
    GetFrameStatistics: *const fn (*anyopaque, *dxgi.DXGI_FRAME_STATISTICS) callconv(win_cc) i32,
};

pub const IDXGIAdapter4Vtbl = extern struct {
    // IUnknown (0..2)
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    // IDXGIObject (3..6)
    SetPrivateData: *const fn (*anyopaque, *const abi.Guid, u32, ?*const anyopaque) callconv(win_cc) i32,
    SetPrivateDataInterface: *const fn (*anyopaque, *const abi.Guid, ?*const anyopaque) callconv(win_cc) i32,
    GetPrivateData: *const fn (*anyopaque, *const abi.Guid, *u32, ?*anyopaque) callconv(win_cc) i32,
    GetParent: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    // IDXGIAdapter (7..9)
    EnumOutputs: *const fn (*anyopaque, u32, *?*anyopaque) callconv(win_cc) i32,
    GetDesc: *const fn (*anyopaque, *dxgi.DXGI_ADAPTER_DESC) callconv(win_cc) i32,
    CheckInterfaceSupport: *const fn (*anyopaque, *const abi.Guid, ?*i64) callconv(win_cc) i32,
    // IDXGIAdapter1 (10)
    GetDesc1: *const fn (*anyopaque, *dxgi.DXGI_ADAPTER_DESC1) callconv(win_cc) i32,
    // IDXGIAdapter2 (11)
    GetDesc2: *const fn (*anyopaque, *dxgi.DXGI_ADAPTER_DESC2) callconv(win_cc) i32,
    // IDXGIAdapter3 (12..17)
    RegisterHardwareContentProtectionTeardownStatusEvent: *const fn (*anyopaque, ?*anyopaque, *u32) callconv(win_cc) i32,
    UnregisterHardwareContentProtectionTeardownStatus: *const fn (*anyopaque, u32) callconv(win_cc) void,
    QueryVideoMemoryInfo: *const fn (*anyopaque, u32, u32, *dxgi.DXGI_QUERY_VIDEO_MEMORY_INFO) callconv(win_cc) i32,
    SetVideoMemoryReservation: *const fn (*anyopaque, u32, u32, u64) callconv(win_cc) i32,
    RegisterVideoMemoryBudgetChangeNotificationEvent: *const fn (*anyopaque, ?*anyopaque, *u32) callconv(win_cc) i32,
    UnregisterVideoMemoryBudgetChangeNotification: *const fn (*anyopaque, u32) callconv(win_cc) void,
    // IDXGIAdapter4 (18)
    GetDesc3: *const fn (*anyopaque, *dxgi.DXGI_ADAPTER_DESC3) callconv(win_cc) i32,
};

pub const IDXGIAdapter1Vtbl = IDXGIAdapter4Vtbl;

comptime {
    abi.assertVtableCount(IDXGIOutputVtbl, 19);
    abi.assertVtableSlot(IDXGIOutputVtbl, "GetDesc", 7);
    abi.assertVtableSlot(IDXGIOutputVtbl, "GetDisplayModeList", 8);
    abi.assertVtableSlot(IDXGIOutputVtbl, "WaitForVBlank", 10);
    abi.assertVtableSlot(IDXGIOutputVtbl, "GetFrameStatistics", 18);

    abi.assertVtableCount(IDXGIAdapter4Vtbl, 19);
    abi.assertVtableSlot(IDXGIAdapter4Vtbl, "EnumOutputs", 7);
    abi.assertVtableSlot(IDXGIAdapter4Vtbl, "GetDesc", 8);
    abi.assertVtableSlot(IDXGIAdapter4Vtbl, "CheckInterfaceSupport", 9);
    abi.assertVtableSlot(IDXGIAdapter4Vtbl, "GetDesc1", 10);
    abi.assertVtableSlot(IDXGIAdapter4Vtbl, "GetDesc2", 11);
    abi.assertVtableSlot(IDXGIAdapter4Vtbl, "QueryVideoMemoryInfo", 14);
    abi.assertVtableSlot(IDXGIAdapter4Vtbl, "GetDesc3", 18);
}

pub const HostDisplayInfo = struct {
    width: u32 = 1920,
    height: u32 = 1080,
    refresh_hz: u32 = 60,
};

pub fn queryHostDisplayInfo() HostDisplayInfo {
    if (builtin.os.tag != .windows) return .{};
    const k32 = struct {
        extern "kernel32" fn LoadLibraryA(name: [*:0]const u8) callconv(win_cc) ?*anyopaque;
        extern "kernel32" fn GetProcAddress(mod: *anyopaque, name: [*:0]const u8) callconv(win_cc) ?*anyopaque;
    };
    const PfnGetDC = *const fn (?*anyopaque) callconv(win_cc) ?*anyopaque;
    const PfnReleaseDC = *const fn (?*anyopaque, ?*anyopaque) callconv(win_cc) i32;
    const PfnGetSystemMetrics = *const fn (i32) callconv(win_cc) i32;
    const PfnGetDeviceCaps = *const fn (?*anyopaque, i32) callconv(win_cc) i32;

    var info = HostDisplayInfo{};
    if (k32.LoadLibraryA("user32.dll")) |u32_mod| {
        if (k32.GetProcAddress(u32_mod, "GetSystemMetrics")) |p| {
            const get_sm: PfnGetSystemMetrics = @ptrCast(@alignCast(p));
            const w = get_sm(0);
            const h = get_sm(1);
            if (w >= 640 and h >= 480) {
                info.width = @intCast(w);
                info.height = @intCast(h);
            }
        }
        if (k32.LoadLibraryA("gdi32.dll")) |g32_mod| {
            if (k32.GetProcAddress(u32_mod, "GetDC")) |p_getdc| {
                if (k32.GetProcAddress(g32_mod, "GetDeviceCaps")) |p_caps| {
                    const get_dc: PfnGetDC = @ptrCast(@alignCast(p_getdc));
                    const get_caps: PfnGetDeviceCaps = @ptrCast(@alignCast(p_caps));
                    const hdc = get_dc(null);
                    const hz = get_caps(hdc, 116); // VREFRESH
                    if (hz >= 24) {
                        info.refresh_hz = @intCast(hz);
                    }
                    if (k32.GetProcAddress(u32_mod, "ReleaseDC")) |p_rel| {
                        const rel_dc: PfnReleaseDC = @ptrCast(@alignCast(p_rel));
                        _ = rel_dc(null, hdc);
                    }
                }
            }
        }
    }
    return info;
}

const standard_resolutions = [_][2]u32{
    .{ 1280, 720 },
    .{ 1280, 800 },
    .{ 1600, 900 },
    .{ 1920, 1080 },
    .{ 1920, 1200 },
    .{ 2560, 1080 },
    .{ 2560, 1440 },
    .{ 2560, 1600 },
    .{ 3440, 1440 },
    .{ 3840, 2160 },
    .{ 5120, 1440 },
    .{ 5120, 2160 },
};

pub const standard_refresh_rates = [_]u32{ 30, 60, 75, 90, 120, 144, 165, 240, 300, 360, 480 };

pub const Output = extern struct {
    lpVtbl: *const IDXGIOutputVtbl = &output_vtbl,
    refs: abi.ComRefCount = .{},
    parent_adapter: ?*Adapter = null,
    allocator_tag: u8 = 0,
    width: u32 = 1920,
    height: u32 = 1080,
    refresh_hz: u32 = 60,

    pub fn create(parent: ?*Adapter) ?*Output {
        const ptr = std.heap.page_allocator.create(Output) catch return null;
        const host = queryHostDisplayInfo();
        ptr.* = .{
            .parent_adapter = parent,
            .width = host.width,
            .height = host.height,
            .refresh_hz = host.refresh_hz,
        };
        if (parent) |p| _ = p.refs.addRef();
        return ptr;
    }

    fn fromOpaque(p: *anyopaque) *Output {
        return @ptrCast(@alignCast(p));
    }

    fn queryInterface(self_raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (riid.eql(abi.IID.IUnknown) or riid.eql(abi.IID.IDXGIObject) or riid.eql(abi.IID.IDXGIOutput)) {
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
            if (self.parent_adapter) |p| _ = Adapter.release(p);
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
        const parent = self.parent_adapter orelse {
            ppv.* = null;
            return HResult.E_NOINTERFACE;
        };
        return parent.lpVtbl.QueryInterface(parent, riid, ppv);
    }

    fn getDesc(self_raw: *anyopaque, desc: *dxgi.DXGI_OUTPUT_DESC) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        desc.* = .{
            .DesktopCoordinates = .{ .left = 0, .top = 0, .right = @intCast(self.width), .bottom = @intCast(self.height) },
            .AttachedToDesktop = 1,
            .Rotation = .IDENTITY,
            .Monitor = @ptrFromInt(0x10001),
        };
        dxgi.copyAsciiToUtf16(32, &desc.DeviceName, "\\\\.\\DISPLAY1");
        return HResult.S_OK;
    }

    fn getDisplayModeList(self_raw: *anyopaque, fmt: dxgi.DXGI_FORMAT, _: u32, num_modes: *u32, desc: ?[*]dxgi.DXGI_MODE_DESC) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        const out_ptr: [*c]adapter_h.DxgiModeDescRaw = if (desc) |arr| @ptrCast(arr) else null;
        const cap: u32 = if (desc != null) num_modes.* else 0;
        num_modes.* = adapter_h.adapter_core_h__dxgi_generate_display_modes(
            self.width,
            self.height,
            self.refresh_hz,
            @intFromEnum(fmt),
            out_ptr,
            desc != null,
            cap,
        );
        return HResult.S_OK;
    }

    fn findClosestMatchingMode(self_raw: *anyopaque, to_match: *const dxgi.DXGI_MODE_DESC, closest: *dxgi.DXGI_MODE_DESC, _: ?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        const req = adapter_h.DxgiModeDescRaw{
            .width = to_match.Width,
            .height = to_match.Height,
            .refresh_num = to_match.RefreshRate.Numerator,
            .refresh_den = to_match.RefreshRate.Denominator,
            .format = @intFromEnum(to_match.Format),
            .scanline_ordering = @intFromEnum(to_match.ScanlineOrdering),
            .scaling = @intFromEnum(to_match.Scaling),
        };
        const r = adapter_h.adapter_core_h__dxgi_find_closest_mode(req, self.width, self.height, self.refresh_hz);
        closest.* = .{
            .Width = r.width,
            .Height = r.height,
            .RefreshRate = .{ .Numerator = r.refresh_num, .Denominator = r.refresh_den },
            .Format = @enumFromInt(r.format),
            .ScanlineOrdering = @enumFromInt(r.scanline_ordering),
            .Scaling = @enumFromInt(r.scaling),
        };
        return HResult.S_OK;
    }

    fn waitForVBlank(_: *anyopaque) callconv(win_cc) i32 {
        return HResult.S_OK;
    }
    fn takeOwnership(_: *anyopaque, _: ?*anyopaque, _: i32) callconv(win_cc) i32 {
        return HResult.S_OK;
    }
    fn releaseOwnership(_: *anyopaque) callconv(win_cc) void {}
    fn getGammaControlCapabilities(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
        return HResult.E_NOTIMPL;
    }
    fn setGammaControl(_: *anyopaque, _: ?*const anyopaque) callconv(win_cc) i32 {
        return HResult.S_OK;
    }
    fn getGammaControl(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
        return HResult.E_NOTIMPL;
    }
    fn setDisplaySurface(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
        return HResult.E_NOTIMPL;
    }
    fn getDisplaySurfaceData(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) i32 {
        return HResult.E_NOTIMPL;
    }
    fn getFrameStatistics(_: *anyopaque, stats: *dxgi.DXGI_FRAME_STATISTICS) callconv(win_cc) i32 {
        stats.* = .{};
        return HResult.S_OK;
    }
};

const output_vtbl = IDXGIOutputVtbl{
    .QueryInterface = Output.queryInterface,
    .AddRef = Output.addRef,
    .Release = Output.release,
    .SetPrivateData = Output.setPrivateData,
    .SetPrivateDataInterface = Output.setPrivateDataInterface,
    .GetPrivateData = Output.getPrivateData,
    .GetParent = Output.getParent,
    .GetDesc = Output.getDesc,
    .GetDisplayModeList = Output.getDisplayModeList,
    .FindClosestMatchingMode = Output.findClosestMatchingMode,
    .WaitForVBlank = Output.waitForVBlank,
    .TakeOwnership = Output.takeOwnership,
    .ReleaseOwnership = Output.releaseOwnership,
    .GetGammaControlCapabilities = Output.getGammaControlCapabilities,
    .SetGammaControl = Output.setGammaControl,
    .GetGammaControl = Output.getGammaControl,
    .SetDisplaySurface = Output.setDisplaySurface,
    .GetDisplaySurfaceData = Output.getDisplaySurfaceData,
    .GetFrameStatistics = Output.getFrameStatistics,
};

pub const AdapterInfo = struct {
    name: [128]u8 = @splat(0),
    vendor_id: u32 = 0,
    device_id: u32 = 0,
    dedicated_vram: u64 = 4 * 1024 * 1024 * 1024,
    shared_mem: u64 = 4 * 1024 * 1024 * 1024,
    luid_low: u32 = 1,
    phys_dev: vk.PhysicalDevice = null,
    graphics_queue_family: u32 = 0,
    api_version: u32 = vk.API_VERSION_1_3,
    device_type: vk_vendor.PhysicalDeviceType = .discrete_gpu,
    max_swapchain_images: u32 = 3,
};

pub const Adapter = extern struct {
    lpVtbl: *const IDXGIAdapter1Vtbl = &adapter_vtbl,
    refs: abi.ComRefCount = .{},
    parent_factory: ?*anyopaque = null,
    parent_addref: ?*const fn (*anyopaque) callconv(win_cc) u32 = null,
    parent_release: ?*const fn (*anyopaque) callconv(win_cc) u32 = null,
    parent_qi: ?*const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32 = null,
    phys_dev: vk.PhysicalDevice = null,
    graphics_queue_family: u32 = 0,
    vendor_id: u32 = 0,
    device_id: u32 = 0,
    dedicated_vram: u64 = 4 * 1024 * 1024 * 1024,
    shared_mem: u64 = 4 * 1024 * 1024 * 1024,
    luid_low: u32 = 1,
    name: [128]u8 = @splat(0),

    pub fn create(
        parent_factory: ?*anyopaque,
        parent_addref: ?*const fn (*anyopaque) callconv(win_cc) u32,
        parent_release: ?*const fn (*anyopaque) callconv(win_cc) u32,
        parent_qi: ?*const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
        info: AdapterInfo,
    ) ?*Adapter {
        const ptr = std.heap.page_allocator.create(Adapter) catch return null;
        ptr.* = .{
            .parent_factory = parent_factory,
            .parent_addref = parent_addref,
            .parent_release = parent_release,
            .parent_qi = parent_qi,
            .phys_dev = info.phys_dev,
            .graphics_queue_family = info.graphics_queue_family,
            .vendor_id = info.vendor_id,
            .device_id = info.device_id,
            .dedicated_vram = info.dedicated_vram,
            .shared_mem = info.shared_mem,
            .luid_low = info.luid_low,
            .name = info.name,
        };
        if (parent_factory) |pf| {
            if (parent_addref) |ar| _ = ar(pf);
        }
        return ptr;
    }

    pub fn queryPhysicalDeviceInfo(loader: *const vk_loader.Loader, phys: vk.PhysicalDevice, index: u32) AdapterInfo {
        var info = AdapterInfo{
            .phys_dev = phys,
            .luid_low = index + 1,
        };
        const fallback = "Bitters Vulkan 1.4 Adapter";
        @memcpy(info.name[0..fallback.len], fallback);

        var props = vk.PhysicalDeviceProperties{};
        if (loader.vkGetPhysicalDeviceProperties) |get_props| {
            get_props(phys, &props);
            if (props.vendorID != 0) info.vendor_id = props.vendorID;
            if (props.deviceID != 0) info.device_id = props.deviceID;
            if (props.apiVersion != 0) info.api_version = props.apiVersion;
            info.device_type = @enumFromInt(@intFromEnum(props.deviceType));
            if (props.deviceName[0] != 0) {
                @memset(&info.name, 0);
                const len = std.mem.indexOfScalar(u8, &props.deviceName, 0) orelse 127;
                const copy_len = @min(len, 127);
                @memcpy(info.name[0..copy_len], props.deviceName[0..copy_len]);
            }
        }

        if (loader.vkGetPhysicalDeviceMemoryProperties) |get_mem| {
            var mem = vk.PhysicalDeviceMemoryProperties{};
            get_mem(phys, &mem);
            const vprof = vk_vendor.computeProfile(
                info.vendor_id,
                info.device_id,
                if (props.apiVersion != 0) props.apiVersion else vk.API_VERSION_1_3,
                @enumFromInt(@intFromEnum(props.deviceType)),
                mem,
            );
            if (vprof.dxgi_dedicated_video_memory > 0) {
                info.dedicated_vram = vprof.dxgi_dedicated_video_memory;
            }
            if (vprof.dxgi_shared_system_memory > 0) {
                info.shared_mem = vprof.dxgi_shared_system_memory;
            }
            info.max_swapchain_images = vprof.max_swapchain_images;
        }

        if (loader.vkGetPhysicalDeviceQueueFamilyProperties) |get_q| {
            var qcount: u32 = 0;
            get_q(phys, &qcount, null);
            if (qcount > 0) {
                var qbuf: [16]vk.QueueFamilyProperties = @splat(.{});
                var cap: u32 = @min(qcount, 16);
                get_q(phys, &cap, &qbuf);
                for (0..cap) |qi| {
                    if ((qbuf[qi].queueFlags & vk.QueueFlags.GRAPHICS) != 0) {
                        info.graphics_queue_family = @intCast(qi);
                        break;
                    }
                }
            }
        }

        return info;
    }

    fn fromOpaque(p: *anyopaque) *Adapter {
        return @ptrCast(@alignCast(p));
    }

    pub fn queryInterface(self_raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (riid.eql(abi.IID.IUnknown) or
            riid.eql(abi.IID.IDXGIObject) or
            riid.eql(abi.IID.IDXGIAdapter) or
            riid.eql(abi.IID.IDXGIAdapter1) or
            riid.eql(abi.IID.IDXGIAdapter2) or
            riid.eql(abi.IID.IDXGIAdapter3) or
            riid.eql(abi.IID.IDXGIAdapter4))
        {
            _ = self.refs.addRef();
            ppv.* = self;
            return HResult.S_OK;
        }
        trace.log("bitters-dxgi: Adapter.QI E_NOINTERFACE {{{x:0>8}-{x:0>4}-{x:0>4}-{x:0>2}{x:0>2}-{x:0>2}{x:0>2}{x:0>2}{x:0>2}{x:0>2}{x:0>2}}}\n", .{
            riid.data1, riid.data2, riid.data3,
            riid.data4[0], riid.data4[1], riid.data4[2], riid.data4[3],
            riid.data4[4], riid.data4[5], riid.data4[6], riid.data4[7],
        });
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

    fn enumOutputs(self_raw: *anyopaque, output_idx: u32, pp_output: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (output_idx != 0) {
            pp_output.* = null;
            return HResult.DXGI_ERROR_NOT_FOUND;
        }
        const out = Output.create(self) orelse {
            pp_output.* = null;
            return HResult.E_OUTOFMEMORY;
        };
        pp_output.* = out;
        return HResult.S_OK;
    }

    fn getDesc(self_raw: *anyopaque, desc: *dxgi.DXGI_ADAPTER_DESC) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        desc.* = .{
            .VendorId = self.vendor_id,
            .DeviceId = self.device_id,
            .DedicatedVideoMemory = @intCast(@min(self.dedicated_vram, std.math.maxInt(usize))),
            .DedicatedSystemMemory = 0,
            .SharedSystemMemory = @intCast(@min(self.shared_mem, std.math.maxInt(usize))),
            .AdapterLuid = .{ .LowPart = self.luid_low, .HighPart = 0 },
        };
        dxgi.copyAsciiToUtf16(128, &desc.Description, &self.name);
        return HResult.S_OK;
    }

    fn checkInterfaceSupport(_: *anyopaque, _: *const abi.Guid, umd_version: ?*i64) callconv(win_cc) i32 {
        if (umd_version) |v| v.* = (@as(i64, 31) << 48) | (@as(i64, 0) << 32) | (@as(i64, 1) << 16) | 0;
        return HResult.S_OK;
    }

    fn getDesc1(self_raw: *anyopaque, desc: *dxgi.DXGI_ADAPTER_DESC1) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        desc.* = .{
            .VendorId = self.vendor_id,
            .DeviceId = self.device_id,
            .DedicatedVideoMemory = @intCast(@min(self.dedicated_vram, std.math.maxInt(usize))),
            .DedicatedSystemMemory = 0,
            .SharedSystemMemory = @intCast(@min(self.shared_mem, std.math.maxInt(usize))),
            .AdapterLuid = .{ .LowPart = self.luid_low, .HighPart = 0 },
            .Flags = 0,
        };
        dxgi.copyAsciiToUtf16(128, &desc.Description, &self.name);
        return HResult.S_OK;
    }

    fn getDesc2(self_raw: *anyopaque, desc: *dxgi.DXGI_ADAPTER_DESC2) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        desc.* = .{
            .VendorId = self.vendor_id,
            .DeviceId = self.device_id,
            .DedicatedVideoMemory = @intCast(@min(self.dedicated_vram, std.math.maxInt(usize))),
            .DedicatedSystemMemory = 0,
            .SharedSystemMemory = @intCast(@min(self.shared_mem, std.math.maxInt(usize))),
            .AdapterLuid = .{ .LowPart = self.luid_low, .HighPart = 0 },
            .Flags = 0,
            .GraphicsPreemptionGranularity = 0,
            .ComputePreemptionGranularity = 0,
        };
        dxgi.copyAsciiToUtf16(128, &desc.Description, &self.name);
        return HResult.S_OK;
    }

    fn registerTeardownEvent(_: *anyopaque, _: ?*anyopaque, cookie: *u32) callconv(win_cc) i32 {
        cookie.* = 1;
        return HResult.S_OK;
    }

    fn unregisterTeardownEvent(_: *anyopaque, _: u32) callconv(win_cc) void {}

    fn queryVideoMemoryInfo(
        self_raw: *anyopaque,
        _: u32,
        segment_group: u32,
        info: *dxgi.DXGI_QUERY_VIDEO_MEMORY_INFO,
    ) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        const total = if (segment_group == 0) self.dedicated_vram else self.shared_mem;
        const budget = if (total > 0) (total * 9) / 10 else @as(u64, 4) * 1024 * 1024 * 1024;
        info.* = .{
            .Budget = budget,
            .CurrentUsage = 0,
            .AvailableForReservation = budget / 2,
            .CurrentReservation = 0,
        };
        return HResult.S_OK;
    }

    fn setVideoMemoryReservation(_: *anyopaque, _: u32, _: u32, _: u64) callconv(win_cc) i32 {
        return HResult.S_OK;
    }

    fn registerBudgetEvent(_: *anyopaque, _: ?*anyopaque, cookie: *u32) callconv(win_cc) i32 {
        cookie.* = 2;
        return HResult.S_OK;
    }

    fn unregisterBudgetEvent(_: *anyopaque, _: u32) callconv(win_cc) void {}

    fn getDesc3(self_raw: *anyopaque, desc: *dxgi.DXGI_ADAPTER_DESC3) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        desc.* = .{
            .VendorId = self.vendor_id,
            .DeviceId = self.device_id,
            .DedicatedVideoMemory = @intCast(@min(self.dedicated_vram, std.math.maxInt(usize))),
            .DedicatedSystemMemory = 0,
            .SharedSystemMemory = @intCast(@min(self.shared_mem, std.math.maxInt(usize))),
            .AdapterLuid = .{ .LowPart = self.luid_low, .HighPart = 0 },
            .Flags = 0,
            .GraphicsPreemptionGranularity = 0,
            .ComputePreemptionGranularity = 0,
        };
        dxgi.copyAsciiToUtf16(128, &desc.Description, &self.name);
        return HResult.S_OK;
    }
};

const adapter_vtbl = IDXGIAdapter4Vtbl{
    .QueryInterface = Adapter.queryInterface,
    .AddRef = Adapter.addRef,
    .Release = Adapter.release,
    .SetPrivateData = Adapter.setPrivateData,
    .SetPrivateDataInterface = Adapter.setPrivateDataInterface,
    .GetPrivateData = Adapter.getPrivateData,
    .GetParent = Adapter.getParent,
    .EnumOutputs = Adapter.enumOutputs,
    .GetDesc = Adapter.getDesc,
    .CheckInterfaceSupport = Adapter.checkInterfaceSupport,
    .GetDesc1 = Adapter.getDesc1,
    .GetDesc2 = Adapter.getDesc2,
    .RegisterHardwareContentProtectionTeardownStatusEvent = Adapter.registerTeardownEvent,
    .UnregisterHardwareContentProtectionTeardownStatus = Adapter.unregisterTeardownEvent,
    .QueryVideoMemoryInfo = Adapter.queryVideoMemoryInfo,
    .SetVideoMemoryReservation = Adapter.setVideoMemoryReservation,
    .RegisterVideoMemoryBudgetChangeNotificationEvent = Adapter.registerBudgetEvent,
    .UnregisterVideoMemoryBudgetChangeNotification = Adapter.unregisterBudgetEvent,
    .GetDesc3 = Adapter.getDesc3,
};
