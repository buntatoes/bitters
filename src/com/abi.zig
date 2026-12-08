// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Windows COM ABI foundations, exact 16-byte GUID definitions, lock-free atomic
// reference counting, and comptime vtable slot-offset verification helpers.

const std = @import("std");
const builtin = @import("builtin");

pub const win_cc: std.builtin.CallingConvention = if (builtin.os.tag == .windows) .winapi else .c;
pub const DllBool = if (builtin.os.tag == .windows) std.os.windows.BOOL else i32;
pub const DLL_TRUE: DllBool = if (builtin.os.tag == .windows) .TRUE else 1;
pub const DLL_FALSE: DllBool = if (builtin.os.tag == .windows) .FALSE else 0;

/// Standard Windows COM HRESULT status codes used across DXGI and Direct3D.
pub const HResult = struct {
    pub const S_OK: i32 = 0;
    pub const S_FALSE: i32 = 1;
    pub const E_NOTIMPL: i32 = @bitCast(@as(u32, 0x8000_4001));
    pub const E_NOINTERFACE: i32 = @bitCast(@as(u32, 0x8000_4002));
    pub const E_POINTER: i32 = @bitCast(@as(u32, 0x8000_4003));
    pub const E_ABORT: i32 = @bitCast(@as(u32, 0x8000_4004));
    pub const E_FAIL: i32 = @bitCast(@as(u32, 0x8000_4005));
    pub const E_UNEXPECTED: i32 = @bitCast(@as(u32, 0x8000_FFFF));
    pub const E_ACCESSDENIED: i32 = @bitCast(@as(u32, 0x8007_0005));
    pub const E_HANDLE: i32 = @bitCast(@as(u32, 0x8007_0006));
    pub const E_OUTOFMEMORY: i32 = @bitCast(@as(u32, 0x8007_000E));
    pub const E_INVALIDARG: i32 = @bitCast(@as(u32, 0x8007_0057));

    pub const DXGI_STATUS_OCCLUDED: i32 = 0x087A_0001;
    pub const DXGI_ERROR_INVALID_CALL: i32 = @bitCast(@as(u32, 0x887A_0001));
    pub const DXGI_ERROR_NOT_FOUND: i32 = @bitCast(@as(u32, 0x887A_0002));
    pub const DXGI_ERROR_MORE_DATA: i32 = @bitCast(@as(u32, 0x887A_0003));
    pub const DXGI_ERROR_UNSUPPORTED: i32 = @bitCast(@as(u32, 0x887A_0004));
    pub const DXGI_ERROR_DEVICE_REMOVED: i32 = @bitCast(@as(u32, 0x887A_0005));
    pub const DXGI_ERROR_DEVICE_HUNG: i32 = @bitCast(@as(u32, 0x887A_0006));
    pub const DXGI_ERROR_DEVICE_RESET: i32 = @bitCast(@as(u32, 0x887A_0007));
    pub const DXGI_ERROR_WAS_STILL_DRAWING: i32 = @bitCast(@as(u32, 0x887A_000A));
    pub const DXGI_ERROR_NOT_CURRENTLY_AVAILABLE: i32 = @bitCast(@as(u32, 0x887A_0022));

    pub inline fn succeeded(hr: i32) bool {
        return hr >= 0;
    }

    pub inline fn failed(hr: i32) bool {
        return hr < 0;
    }
};

/// Standard 16-byte Windows COM GUID layout.
pub const Guid = extern struct {
    data1: u32,
    data2: u16,
    data3: u16,
    data4: [8]u8,

    pub inline fn eql(a: Guid, b: Guid) bool {
        return std.mem.eql(u8, std.mem.asBytes(&a), std.mem.asBytes(&b));
    }

    pub fn from(
        d1: u32,
        d2: u16,
        d3: u16,
        b0: u8,
        b1: u8,
        b2: u8,
        b3: u8,
        b4: u8,
        b5: u8,
        b6: u8,
        b7: u8,
    ) Guid {
        return .{
            .data1 = d1,
            .data2 = d2,
            .data3 = d3,
            .data4 = .{ b0, b1, b2, b3, b4, b5, b6, b7 },
        };
    }
};

/// Exact public Windows COM IIDs for IUnknown, DXGI, Direct3D 11, and private Bitters bridge.
pub const IID = struct {
    // Core COM
    pub const IUnknown = Guid.from(0x00000000, 0x0000, 0x0000, 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46);

    // DXGI hierarchy
    pub const IDXGIObject = Guid.from(0xAEC22FB8, 0x76F3, 0x4639, 0x9B, 0xE0, 0x28, 0xEB, 0x43, 0xA6, 0x7A, 0x2E);
    pub const IDXGIDeviceSubObject = Guid.from(0x3D3E0379, 0xF9DE, 0x4D58, 0xBB, 0x6C, 0x18, 0xD6, 0x29, 0x92, 0xF1, 0xA6);
    pub const IDXGIResource = Guid.from(0x035F3AB4, 0x482E, 0x4E50, 0xB4, 0x1F, 0x8A, 0x7F, 0x8B, 0xD8, 0x96, 0x0B);
    pub const IDXGISurface = Guid.from(0xCAFCB56C, 0x6AC3, 0x4889, 0xBF, 0x47, 0x9E, 0x23, 0xBB, 0xD2, 0x60, 0xEC);
    pub const IDXGIOutput = Guid.from(0xAE02EEDB, 0xC735, 0x4690, 0x8D, 0x52, 0x5A, 0x8D, 0xC2, 0x02, 0x13, 0xAA);
    pub const IDXGIAdapter = Guid.from(0x2411E7E1, 0x12AC, 0x4CCF, 0xBD, 0x14, 0x97, 0x98, 0xE8, 0x53, 0x4D, 0xC0);
    pub const IDXGIAdapter1 = Guid.from(0x29038F61, 0x3839, 0x4626, 0x91, 0xFD, 0x08, 0x68, 0x79, 0x01, 0x1A, 0x05);
    pub const IDXGIAdapter2 = Guid.from(0x0AA1AE0A, 0xFA0E, 0x4B84, 0x86, 0x44, 0xE0, 0x5F, 0xF8, 0xE5, 0xAC, 0xB5);
    pub const IDXGIAdapter3 = Guid.from(0x645967A4, 0x1392, 0x4310, 0xA7, 0x98, 0x80, 0x53, 0xCE, 0x3E, 0x93, 0xFD);
    pub const IDXGIAdapter4 = Guid.from(0x3C8D99D1, 0x4FBF, 0x4181, 0xA8, 0x2C, 0xAF, 0x66, 0xBF, 0x7B, 0xD2, 0x4E);
    pub const IDXGISwapChain = Guid.from(0x310D36A0, 0xD2E7, 0x4C0A, 0xAA, 0x04, 0x6A, 0x9D, 0x23, 0xB8, 0x88, 0x6A);
    pub const IDXGISwapChain1 = Guid.from(0x790A45F7, 0x0D42, 0x4876, 0x98, 0x3A, 0x0A, 0x55, 0xCF, 0xE6, 0xF4, 0xAA);
    pub const IDXGISwapChain2 = Guid.from(0xA8BE2AC4, 0x199F, 0x4946, 0xB3, 0x31, 0x79, 0x59, 0x9F, 0xB9, 0x8D, 0xE7);
    pub const IDXGISwapChain3 = Guid.from(0x94D99BDB, 0xF1F8, 0x4AB0, 0xB2, 0x36, 0x7D, 0xA0, 0x17, 0x0E, 0xDA, 0xB1);
    pub const IDXGIFactory = Guid.from(0x7B7166EC, 0x21C7, 0x44AE, 0xB2, 0x1A, 0xC9, 0xAE, 0x32, 0x1A, 0xE3, 0x69);
    pub const IDXGIFactory1 = Guid.from(0x770AAE78, 0xF26F, 0x4DBA, 0xA8, 0x29, 0x25, 0x3C, 0x83, 0xD1, 0xB3, 0x87);
    pub const IDXGIFactory2 = Guid.from(0x50C83A1C, 0xE072, 0x4C48, 0x87, 0xB0, 0x36, 0x30, 0xFA, 0x36, 0xA6, 0xD0);
    pub const IDXGIFactory3 = Guid.from(0x25483823, 0xCD46, 0x4C7D, 0x86, 0xCA, 0x47, 0xAA, 0x95, 0xB8, 0x37, 0xBD);
    pub const IDXGIFactory4 = Guid.from(0x1BC6EA02, 0xEF36, 0x464F, 0xBF, 0x0C, 0x21, 0xCA, 0x39, 0xE5, 0x16, 0x8A);
    pub const IDXGIFactory5 = Guid.from(0x7632E1F5, 0xEE65, 0x4DCA, 0x87, 0xFD, 0x84, 0xCD, 0x75, 0xF8, 0x83, 0x8D);
    pub const IDXGIFactory6 = Guid.from(0xC1B6694F, 0xFF09, 0x44A9, 0xB0, 0x3C, 0x77, 0x90, 0x0A, 0x0A, 0x1D, 0x17);
    pub const IDXGIDevice = Guid.from(0x54EC77FA, 0x1377, 0x44E6, 0x8C, 0x32, 0x88, 0xFD, 0x5F, 0x44, 0xC8, 0x4C);
    pub const IDXGIDevice1 = Guid.from(0x77DB970F, 0x6276, 0x48BA, 0xBA, 0x28, 0x07, 0x01, 0x43, 0xB4, 0x39, 0x2C);
    pub const IDXGIDevice2 = Guid.from(0x05008617, 0xFBFD, 0x4051, 0xA7, 0x90, 0x14, 0x48, 0x84, 0xB4, 0xF6, 0xA9);
    pub const IDXGIDevice3 = Guid.from(0x6007896C, 0x3244, 0x4AFD, 0xBF, 0x18, 0xA6, 0xD3, 0xBE, 0xDA, 0x50, 0x23);

    // Direct3D 11 core interfaces
    pub const ID3D11Device = Guid.from(0xDB6F6DDB, 0xAC77, 0x4E88, 0x82, 0x53, 0x81, 0x9D, 0xF9, 0xBB, 0xF1, 0x40);
    pub const ID3D11Device1 = Guid.from(0xA04BFB29, 0x08EF, 0x43D6, 0xA4, 0x9C, 0xA9, 0xBD, 0xBD, 0xCB, 0xE6, 0x86);
    pub const ID3D11DeviceContext = Guid.from(0xC0BFA96C, 0xE089, 0x44FB, 0x8E, 0xAF, 0x26, 0xF8, 0x79, 0x61, 0x90, 0xDA);
    pub const ID3D11DeviceContext1 = Guid.from(0xBB2C6FAA, 0xB5FB, 0x4082, 0x8E, 0x6B, 0x38, 0x8B, 0x8C, 0xFA, 0x90, 0xE1);
    pub const ID3D11Resource = Guid.from(0xDC8E63F3, 0xD12B, 0x4952, 0xB4, 0x7B, 0x5E, 0x45, 0x02, 0x6A, 0x86, 0x2D);
    pub const ID3D11Buffer = Guid.from(0x48570B85, 0xD1EE, 0x4FCD, 0xA2, 0x50, 0xEB, 0x35, 0x07, 0x22, 0xB0, 0x37);
    pub const ID3D11Texture1D = Guid.from(0xF8FB5C27, 0xC6B3, 0x4F75, 0xA4, 0xC8, 0x43, 0x9A, 0xF2, 0xEF, 0x56, 0x4C);
    pub const ID3D11Texture2D = Guid.from(0x6F15AAF2, 0xD208, 0x4E89, 0x9A, 0xB4, 0x48, 0x95, 0x35, 0xD3, 0x4F, 0x9C);
    pub const ID3D11Texture3D = Guid.from(0x037E866E, 0xF56D, 0x4357, 0xA8, 0xAF, 0x9D, 0xAB, 0xBE, 0x6E, 0x25, 0x0E);
    pub const ID3D11RenderTargetView = Guid.from(0xDFDBA067, 0x0B8D, 0x4865, 0x87, 0x5B, 0xD7, 0xB4, 0x51, 0x6C, 0xC1, 0x64);
    pub const ID3D11DepthStencilView = Guid.from(0x9FDAC92A, 0x1876, 0x48C3, 0xAF, 0xAD, 0x25, 0xB9, 0x4F, 0x84, 0xA9, 0xB6);
    pub const ID3D11ShaderResourceView = Guid.from(0xB0E06FE0, 0x8192, 0x4E1A, 0xB1, 0xCA, 0x36, 0xD7, 0x41, 0x47, 0x10, 0xB2);
    pub const ID3D11UnorderedAccessView = Guid.from(0x28ACF509, 0x7F5C, 0x48F6, 0x86, 0x11, 0xF3, 0x16, 0x01, 0x0A, 0x63, 0x80);
    pub const ID3D11SamplerState = Guid.from(0xDA6FEA51, 0x564C, 0x4487, 0x98, 0x10, 0xF0, 0xD0, 0xF9, 0xB4, 0xE3, 0xA5);
    pub const ID3D11InputLayout = Guid.from(0xE4819DDC, 0x4CF0, 0x4025, 0xBD, 0x26, 0x5D, 0xE8, 0x2A, 0x3E, 0x07, 0xB7);
    pub const ID3D11VertexShader = Guid.from(0x3B301D64, 0xD678, 0x4289, 0x88, 0x97, 0x22, 0xF8, 0x92, 0x8B, 0x72, 0xF3);
    pub const ID3D11PixelShader = Guid.from(0xEA82E40D, 0x51DC, 0x4F33, 0x93, 0xD4, 0xDB, 0x7C, 0x91, 0x25, 0xAE, 0x8C);
    pub const ID3D11GeometryShader = Guid.from(0x38325B96, 0xEFFB, 0x4022, 0xBA, 0x02, 0x2E, 0x79, 0x5B, 0x70, 0x27, 0x5C);
    pub const ID3D11ComputeShader = Guid.from(0x4F5B196E, 0xC2BD, 0x495E, 0xBD, 0x01, 0x1F, 0xDE, 0xD3, 0x8E, 0x49, 0x69);
    pub const ID3D11BlendState = Guid.from(0x75B68FAA, 0x347D, 0x4159, 0x8F, 0x45, 0xA0, 0x64, 0x0F, 0x01, 0xCD, 0x9A);
    pub const ID3D11DepthStencilState = Guid.from(0x03823EFB, 0x8D8F, 0x4E1C, 0x9A, 0xA2, 0xF6, 0x4B, 0xB2, 0xCB, 0xFD, 0xF1);
    pub const ID3D11RasterizerState = Guid.from(0x9BB4AB81, 0xAB1A, 0x4D8F, 0xB5, 0x06, 0xFC, 0x04, 0x20, 0x0B, 0x6E, 0xE7);

    // Private Bitters internal cross-DLL Vulkan bridge interface GUID
    pub const IBittersVulkanBridge = Guid.from(0xB177E250, 0x2026, 0x4B17, 0x9A, 0x14, 0x56, 0x4B, 0x42, 0x52, 0x49, 0x44);
};

/// Base COM IUnknown vtable layout (slots 0..2).
pub const IUnknownVtbl = extern struct {
    QueryInterface: *const fn (self: *anyopaque, riid: *const Guid, ppv: *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (self: *anyopaque) callconv(win_cc) u32,
    Release: *const fn (self: *anyopaque) callconv(win_cc) u32,
};

pub const IUnknown = extern struct {
    lpVtbl: *const IUnknownVtbl,
};

/// Descriptor returned by IBittersVulkanBridge::CreateBackbufferTexture across DLL boundaries.
pub const BittersBackbufferInfo = extern struct {
    texture_unk: ?*IUnknown = null,
    pixels_ptr: ?[*]const u8 = null,
    pixels_len: usize = 0,
    row_pitch: u32 = 0,
    is_rgba: u32 = 0,
};

/// Shared Vulkan handles exported by IBittersVulkanBridge::GetVulkanDevice so dxgi.dll
/// can share the D3D11/D3D10 logical VkDevice and present via direct GPU-to-GPU blit.
pub const BittersVulkanDeviceInfo = extern struct {
    vk_instance: ?*anyopaque = null,
    vk_phys_dev: ?*anyopaque = null,
    vk_device: ?*anyopaque = null,
    vk_queue: ?*anyopaque = null,
    queue_family_index: u32 = 0,
    _pad: u32 = 0,
};

/// Internal cross-DLL COM interface implemented by Bitters D3D11 Device so dxgi.dll
/// SwapChain instances can allocate backbuffer textures, share the Vulkan device,
/// and present directly via GPU-to-GPU blit (or fall back to CPU flush/readback).
pub const IBittersVulkanBridgeVtbl = extern struct {
    // IUnknown (0..2)
    QueryInterface: *const fn (self: *anyopaque, riid: *const Guid, ppv: *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (self: *anyopaque) callconv(win_cc) u32,
    Release: *const fn (self: *anyopaque) callconv(win_cc) u32,
    // IBittersVulkanBridge (3..6)
    CreateBackbufferTexture: *const fn (
        self: *anyopaque,
        width: u32,
        height: u32,
        dxgi_format: u32,
        sample_count: u32,
        sample_quality: u32,
        out_info: *BittersBackbufferInfo,
    ) callconv(win_cc) i32,
    FlushForPresent: *const fn (self: *anyopaque, backbuffer_unk: ?*anyopaque) callconv(win_cc) void,
    GetVulkanDevice: *const fn (self: *anyopaque, out_info: *BittersVulkanDeviceInfo) callconv(win_cc) i32,
    PresentToSwapchainImage: *const fn (
        self: *anyopaque,
        backbuffer_unk: ?*anyopaque,
        dst_vk_image: u64,
        dst_width: u32,
        dst_height: u32,
        wait_sem: u64,
        signal_sem: u64,
    ) callconv(win_cc) i32,
};

pub const IBittersVulkanBridge = extern struct {
    lpVtbl: *const IBittersVulkanBridgeVtbl,
};

/// Lock-free atomic COM reference counter mixin (extern-layout safe for COM structs).
pub const ComRefCount = extern struct {
    raw: u32 = 1,

    pub inline fn addRef(self: *ComRefCount) u32 {
        return @atomicRmw(u32, &self.raw, .Add, 1, .monotonic) + 1;
    }

    /// Decrements reference count with release/acquire ordering and returns the new count.
    /// Caller destroys the object when the returned count is 0.
    pub inline fn release(self: *ComRefCount) u32 {
        const prev = @atomicRmw(u32, &self.raw, .Sub, 1, .release);
        if (prev == 1) {
            _ = @atomicLoad(u32, &self.raw, .acquire);
            return 0;
        }
        return prev - 1;
    }

    pub inline fn load(self: *const ComRefCount) u32 {
        return @atomicLoad(u32, &self.raw, .monotonic);
    }
};

/// Comptime assertion verifying that a vtable field lives at the exact Windows COM slot index.
pub fn assertVtableSlot(comptime Vtbl: type, comptime field_name: []const u8, comptime expected_slot: usize) void {
    comptime {
        const expected_offset = expected_slot * @sizeOf(usize);
        const actual_offset = @offsetOf(Vtbl, field_name);
        if (actual_offset != expected_offset) {
            @compileError(std.fmt.comptimePrint(
                "COM vtable slot mismatch for {s}.{s}: expected slot {} (offset {}), got offset {}",
                .{ @typeName(Vtbl), field_name, expected_slot, expected_offset, actual_offset },
            ));
        }
    }
}

/// Comptime assertion verifying total slot count of an extern COM vtable struct.
pub fn assertVtableCount(comptime Vtbl: type, comptime expected_slots: usize) void {
    comptime {
        const expected_size = expected_slots * @sizeOf(usize);
        if (@sizeOf(Vtbl) != expected_size) {
            @compileError(std.fmt.comptimePrint(
                "COM vtable size mismatch for {s}: expected {} slots ({} bytes), got {} bytes",
                .{ @typeName(Vtbl), expected_slots, expected_size, @sizeOf(Vtbl) },
            ));
        }
    }
}

/// Fast sub-page allocator backed by Win32 ProcessHeap (`HeapAlloc`/`HeapFree`) on Windows
/// targets so small COM objects and D3D11 descriptors avoid `VirtualAlloc`/`VirtualFree`
/// page-table churn and cross-core TLB shootdowns. Falls back to `page_allocator` on non-Windows
/// targets or for allocations larger than 64 KiB / over-aligned beyond 16 bytes.
pub fn heapAllocator() std.mem.Allocator {
    if (builtin.os.tag != .windows) return std.heap.page_allocator;
    const WinHeap = struct {
        extern "kernel32" fn GetProcessHeap() callconv(.winapi) ?*anyopaque;
        extern "kernel32" fn HeapAlloc(heap: ?*anyopaque, flags: u32, bytes: usize) callconv(.winapi) ?*anyopaque;
        extern "kernel32" fn HeapFree(heap: ?*anyopaque, flags: u32, ptr: ?*anyopaque) callconv(.winapi) i32;

        const max_heap_bytes: usize = 64 * 1024;
        const max_heap_align: usize = if (@sizeOf(usize) == 8) 16 else 8;

        fn useWinHeap(len: usize, alignment: std.mem.Alignment) bool {
            return len <= max_heap_bytes and alignment.toByteUnits() <= max_heap_align;
        }

        fn alloc(_: *anyopaque, len: usize, alignment: std.mem.Alignment, ret_addr: usize) ?[*]u8 {
            if (!useWinHeap(len, alignment)) {
                return std.heap.page_allocator.rawAlloc(len, alignment, ret_addr);
            }
            const h = GetProcessHeap() orelse return std.heap.page_allocator.rawAlloc(len, alignment, ret_addr);
            const p = HeapAlloc(h, 0, @max(len, 1)) orelse return null;
            return @ptrCast(p);
        }

        fn resize(_: *anyopaque, memory: []u8, alignment: std.mem.Alignment, new_len: usize, ret_addr: usize) bool {
            if (!useWinHeap(memory.len, alignment)) {
                if (useWinHeap(new_len, alignment)) return false;
                return std.heap.page_allocator.rawResize(memory, alignment, new_len, ret_addr);
            }
            return false;
        }

        fn remap(_: *anyopaque, memory: []u8, alignment: std.mem.Alignment, new_len: usize, ret_addr: usize) ?[*]u8 {
            if (!useWinHeap(memory.len, alignment) and !useWinHeap(new_len, alignment)) {
                return std.heap.page_allocator.rawRemap(memory, alignment, new_len, ret_addr);
            }
            return null;
        }

        fn free(_: *anyopaque, memory: []u8, alignment: std.mem.Alignment, ret_addr: usize) void {
            if (!useWinHeap(memory.len, alignment)) {
                std.heap.page_allocator.rawFree(memory, alignment, ret_addr);
                return;
            }
            const h = GetProcessHeap() orelse return;
            _ = HeapFree(h, 0, memory.ptr);
        }

        const vtable = std.mem.Allocator.VTable{
            .alloc = alloc,
            .resize = resize,
            .remap = remap,
            .free = free,
        };
    };
    return .{ .ptr = undefined, .vtable = &WinHeap.vtable };
}

test "COM Guid layout, IID uniqueness, and ComRefCount lifecycle" {
    try std.testing.expectEqual(@as(usize, 16), @sizeOf(Guid));
    try std.testing.expect(IID.IUnknown.eql(IID.IUnknown));
    try std.testing.expect(!IID.IDXGIFactory1.eql(IID.IDXGIFactory2));
    try std.testing.expect(!IID.IDXGISwapChain.eql(IID.IDXGISwapChain1));
    try std.testing.expect(!IID.ID3D11Device.eql(IID.ID3D11DeviceContext));

    assertVtableCount(IUnknownVtbl, 3);
    assertVtableSlot(IUnknownVtbl, "QueryInterface", 0);
    assertVtableSlot(IUnknownVtbl, "AddRef", 1);
    assertVtableSlot(IUnknownVtbl, "Release", 2);

    assertVtableCount(IBittersVulkanBridgeVtbl, 7);
    assertVtableSlot(IBittersVulkanBridgeVtbl, "CreateBackbufferTexture", 3);
    assertVtableSlot(IBittersVulkanBridgeVtbl, "FlushForPresent", 4);
    assertVtableSlot(IBittersVulkanBridgeVtbl, "GetVulkanDevice", 5);
    assertVtableSlot(IBittersVulkanBridgeVtbl, "PresentToSwapchainImage", 6);

    var rc = ComRefCount{};
    try std.testing.expectEqual(@as(u32, 1), rc.load());
    try std.testing.expectEqual(@as(u32, 2), rc.addRef());
    try std.testing.expectEqual(@as(u32, 1), rc.release());
    try std.testing.expectEqual(@as(u32, 0), rc.release());

    try std.testing.expect(HResult.succeeded(HResult.S_OK));
    try std.testing.expect(HResult.succeeded(HResult.S_FALSE));
    try std.testing.expect(HResult.failed(HResult.E_NOINTERFACE));
    try std.testing.expect(HResult.failed(HResult.DXGI_ERROR_NOT_FOUND));
}
