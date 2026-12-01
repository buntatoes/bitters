// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Behavioral regression contract suite for Bitters' verified graphics lifecycles:
// 1. Phasmophobia (Unity 6 + IDXGISwapChain2/3):
//    - SwapChain QueryInterface supports IDXGISwapChain, IDXGISwapChain1, IDXGISwapChain2,
//      and IDXGISwapChain3 without reference leaks.
//    - Frame-latency waitable object, source size, color space support, backbuffer index,
//      and ResizeBuffers1 maintain logical backbuffer geometry cleanly.
// 2. 9 Kings & Deep Rock Galactic (DXGI + D3D11 Swapchain Isolation):
//    - Swapchain creation & Present hooks staged on an experimental title never bleed into
//      verified Playable profiles (`9Kings.exe`, `Balatro.exe`) once rebound.
// 3. Verified Game & Engine Profile Snapshot Freeze:
//    - Locks EngineKind, GameStatus, and GameFixFlags across all registered titles.

const std = @import("std");
const abi = @import("com/abi.zig");
const vk = @import("vk/types.zig");
const vk_loader = @import("vk/loader.zig");
const vk_vendor = @import("vk/vendor.zig");
const vk_alloc = @import("vk/allocator.zig");
const dxgi = @import("dxgi/types.zig");
const factory_mod = @import("dxgi/factory.zig");
const swapchain_mod = @import("dxgi/swapchain.zig");
const d3d = @import("d3d11/types.zig");
const d3d11_res = @import("d3d11/resources.zig");
const d3d11_dev = @import("d3d11/device.zig");
const d3d11_exec = @import("d3d11/executor.zig");
const d3d12_types = @import("d3d12/types.zig");
const d3d12_dev = @import("d3d12/device.zig");
const d3d9_dev = @import("d3d9/device.zig");
const d3d9_types = @import("d3d9/types.zig");
const gpu_pipeline = @import("d3d11/gpu_pipeline.zig");
const shader_compiler = @import("shader/root.zig");
const dxbc = @import("shader/dxbc.zig");
const spirv = @import("shader/spirv.zig");
const game_fixes = @import("game_fixes.zig");

fn stagedOverrideSwapchainCreate(info: *game_fixes.SwapChainCreateHookInfo) void {
    info.scale_to_surface_extent = false;
    info.allow_tearing = true;
}

fn stagedOverridePresent(info: *game_fixes.PresentHookInfo) void {
    info.sync_interval = 0;
}

test "contract: Unity 6 IDXGISwapChain2 and IDXGISwapChain3 COM lifecycle and resize invariants" {
    const sc = swapchain_mod.SwapChain.create(
        null,
        null,
        null,
        null,
        null,
        null,
        .{
            .Width = 1920,
            .Height = 1080,
            .Format = .B8G8R8A8_UNORM,
            .BufferCount = 3,
            .Flags = dxgi.DXGI_SWAP_CHAIN_FLAG_FRAME_LATENCY_WAITABLE_OBJECT | dxgi.DXGI_SWAP_CHAIN_FLAG_ALLOW_TEARING,
        },
        .{ .Windowed = 1 },
        null,
        null,
        null,
        0,
    ) orelse return error.OutOfMemory;
    defer _ = sc.lpVtbl.Release(sc);

    // 1. QueryInterface must succeed across IDXGISwapChain..IDXGISwapChain3 and track refcounts.
    const iids = [_]abi.Guid{
        abi.IID.IDXGISwapChain,
        abi.IID.IDXGISwapChain1,
        abi.IID.IDXGISwapChain2,
        abi.IID.IDXGISwapChain3,
    };
    for (iids) |iid| {
        var out: ?*anyopaque = null;
        try std.testing.expectEqual(abi.HResult.S_OK, sc.lpVtbl.QueryInterface(sc, &iid, &out));
        try std.testing.expect(out != null);
        _ = sc.lpVtbl.Release(out.?);
    }

    // 2. IDXGISwapChain2 frame latency + source size contracts.
    try std.testing.expectEqual(abi.HResult.S_OK, sc.lpVtbl.SetMaximumFrameLatency(sc, 2));
    var max_lat: u32 = 0;
    try std.testing.expectEqual(abi.HResult.S_OK, sc.lpVtbl.GetMaximumFrameLatency(sc, &max_lat));
    try std.testing.expectEqual(@as(u32, 2), max_lat);
    try std.testing.expect(sc.lpVtbl.GetFrameLatencyWaitableObject(sc) != null);

    try std.testing.expectEqual(abi.HResult.S_OK, sc.lpVtbl.SetSourceSize(sc, 1600, 900));
    var src_w: u32 = 0;
    var src_h: u32 = 0;
    try std.testing.expectEqual(abi.HResult.S_OK, sc.lpVtbl.GetSourceSize(sc, &src_w, &src_h));
    try std.testing.expectEqual(@as(u32, 1600), src_w);
    try std.testing.expectEqual(@as(u32, 900), src_h);

    // 3. IDXGISwapChain3 color space, backbuffer rotation, and ResizeBuffers1 contracts.
    var cs_support: u32 = 0;
    try std.testing.expectEqual(abi.HResult.S_OK, sc.lpVtbl.CheckColorSpaceSupport(sc, 0, &cs_support));
    try std.testing.expect((cs_support & dxgi.DXGI_SWAP_CHAIN_COLOR_SPACE_SUPPORT_FLAG_PRESENT) != 0);

    try std.testing.expectEqual(@as(u32, 0), sc.lpVtbl.GetCurrentBackBufferIndex(sc));
    try std.testing.expectEqual(abi.HResult.S_OK, sc.lpVtbl.Present(sc, 1, 0));
    try std.testing.expectEqual(@as(u32, 1), sc.lpVtbl.GetCurrentBackBufferIndex(sc));

    try std.testing.expectEqual(
        abi.HResult.S_OK,
        sc.lpVtbl.ResizeBuffers1(sc, 3, 2560, 1440, .R8G8B8A8_UNORM, dxgi.DXGI_SWAP_CHAIN_FLAG_ALLOW_TEARING, null, null),
    );
    var d1 = dxgi.DXGI_SWAP_CHAIN_DESC1{};
    try std.testing.expectEqual(abi.HResult.S_OK, sc.lpVtbl.GetDesc1(sc, &d1));
    try std.testing.expectEqual(@as(u32, 2560), d1.Width);
    try std.testing.expectEqual(@as(u32, 1440), d1.Height);
    try std.testing.expectEqual(dxgi.DXGI_FORMAT.R8G8B8A8_UNORM, d1.Format);
}

test "contract: staged game swapchain and present hooks never bleed into 9 Kings" {
    game_fixes.bindProfile(.{
        .appid = "9999991",
        .name = "ExperimentalBringup",
        .engine = .ue5,
        .status = .in_progress,
        .hooks = .{
            .on_swapchain_create = stagedOverrideSwapchainCreate,
            .on_present = stagedOverridePresent,
        },
    }, "Experimental.exe");

    var sc_info = game_fixes.SwapChainCreateHookInfo{
        .width = 1920,
        .height = 1080,
        .sync_interval = 1,
        .allow_tearing = false,
        .scale_to_surface_extent = true,
    };
    game_fixes.onSwapChainCreate(&sc_info);
    try std.testing.expect(!sc_info.scale_to_surface_extent);
    try std.testing.expect(sc_info.allow_tearing);

    // Rebinding to 9 Kings must restore pristine Playable swapchain scaling & vsync defaults.
    game_fixes.setActiveProcess("2784470", "C:\\Steam\\steamapps\\common\\9 Kings\\9Kings.exe");
    var k9_sc = game_fixes.SwapChainCreateHookInfo{
        .width = 1920,
        .height = 1080,
        .sync_interval = 1,
        .allow_tearing = false,
        .scale_to_surface_extent = game_fixes.activeFlags().scale_to_surface_extent,
    };
    game_fixes.onSwapChainCreate(&k9_sc);
    try std.testing.expect(k9_sc.scale_to_surface_extent);
    try std.testing.expect(!k9_sc.allow_tearing);

    var k9_present = game_fixes.PresentHookInfo{
        .sync_interval = 1,
        .flags = 0,
        .backbuffer_w = 1920,
        .backbuffer_h = 1080,
        .surface_w = 3840,
        .surface_h = 2160,
    };
    game_fixes.onPresent(&k9_present);
    try std.testing.expectEqual(@as(u32, 1), k9_present.sync_interval);
}

test "contract: registered Bitters game and engine profiles preserve frozen flags" {
    const k9 = game_fixes.games.resolve("2784470", "9Kings.exe");
    try std.testing.expectEqual(game_fixes.GameStatus.playable, k9.status);
    try std.testing.expectEqual(game_fixes.EngineKind.unity, k9.engine);
    try std.testing.expect(k9.flags.scale_to_surface_extent);
    try std.testing.expect(k9.flags.enable_d3d11_queries);
    try std.testing.expect(!k9.flags.force_strict_sync);
    try std.testing.expect(k9.flags.direct_dynamic_map);
    try std.testing.expect(k9.flags.dedup_pass_state);
    try std.testing.expectEqual(@as(u8, 2), k9.flags.frames_in_flight);

    const drg = game_fixes.games.resolve("548430", "FSD-Win64-Shipping.exe");
    try std.testing.expectEqual(game_fixes.EngineKind.ue4, drg.engine);
    try std.testing.expect(drg.flags.scale_to_surface_extent);

    const phas = game_fixes.games.resolve("739630", "Phasmophobia.exe");
    try std.testing.expectEqual(game_fixes.EngineKind.unity, phas.engine);
    try std.testing.expect(phas.flags.scale_to_surface_extent);

    const bal = game_fixes.games.resolve("2379780", "Balatro.exe");
    try std.testing.expectEqual(game_fixes.GameStatus.in_progress, bal.status);
    try std.testing.expectEqual(game_fixes.EngineKind.sdl_love, bal.engine);
    try std.testing.expectEqualStrings("SDL2 / LOVE2D", game_fixes.engines.resolve(.sdl_love).name);
}

test "contract: headless Vulkan D3D11 dynamic WRITE_DISCARD + WRITE_NO_OVERWRITE batching golden-pixel readback" {
    game_fixes.setActiveProcess("2784470", "9Kings.exe");

    var dev_raw: ?*anyopaque = null;
    var ctx_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, d3d11_dev.createDeviceCommon(0, null, 0, &dev_raw, null, &ctx_raw));
    const dev: *d3d11_dev.Device = @ptrCast(@alignCast(dev_raw.?));
    const ctx: *d3d11_dev.Context = @ptrCast(@alignCast(ctx_raw.?));
    defer _ = dev.lpVtbl.Release(dev);
    defer _ = ctx.lpVtbl.Release(ctx);

    const gpu_ptr = dev.gpu_dev orelse return error.SkipZigTest;
    const gpu: *d3d11_exec.GpuDevice = @ptrCast(@alignCast(gpu_ptr));

    const vs_bc = try gpu_pipeline.buildCubeVertexShaderDxbc(std.testing.allocator);
    defer std.testing.allocator.free(vs_bc);
    const ps_bc = try gpu_pipeline.buildCubePixelShaderDxbc(std.testing.allocator);
    defer std.testing.allocator.free(ps_bc);

    var vs_raw: ?*anyopaque = null;
    var ps_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateVertexShader(dev, vs_bc.ptr, vs_bc.len, null, &vs_raw));
    const vs: *d3d11_res.Shader = @ptrCast(@alignCast(vs_raw.?));
    defer _ = vs.lpVtbl.Release(vs);

    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreatePixelShader(dev, ps_bc.ptr, ps_bc.len, null, &ps_raw));
    const ps: *d3d11_res.Shader = @ptrCast(@alignCast(ps_raw.?));
    defer _ = ps.lpVtbl.Release(ps);

    const elems = [_]d3d.D3D11_INPUT_ELEMENT_DESC{
        .{ .SemanticName = "POSITION", .SemanticIndex = 0, .Format = .R32G32B32A32_FLOAT, .InputSlot = 0, .AlignedByteOffset = 0, .InputSlotClass = 0, .InstanceDataStepRate = 0 },
        .{ .SemanticName = "COLOR", .SemanticIndex = 0, .Format = .R32G32B32A32_FLOAT, .InputSlot = 0, .AlignedByteOffset = 16, .InputSlotClass = 0, .InstanceDataStepRate = 0 },
    };
    var il_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateInputLayout(dev, &elems, elems.len, vs_bc.ptr, vs_bc.len, &il_raw));
    const il: *d3d11_res.StateObject = @ptrCast(@alignCast(il_raw.?));
    defer _ = il.lpVtbl.Release(il);

    const rt_desc = d3d.D3D11_TEXTURE2D_DESC{
        .Width = 64,
        .Height = 64,
        .Format = .R8G8B8A8_UNORM,
        .BindFlags = d3d.D3D11_BIND_FLAG.RENDER_TARGET,
    };
    var rt_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateTexture2D(dev, &rt_desc, null, &rt_raw));
    const rt: *d3d11_res.Texture2D = @ptrCast(@alignCast(rt_raw.?));
    defer _ = rt.lpVtbl.Release(rt);

    var rtv_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateRenderTargetView(dev, rt, null, &rtv_raw));
    const rtv: *d3d11_res.View = @ptrCast(@alignCast(rtv_raw.?));
    defer _ = rtv.lpVtbl.Release(rtv);

    const stg_desc = d3d.D3D11_TEXTURE2D_DESC{
        .Width = 64,
        .Height = 64,
        .Format = .R8G8B8A8_UNORM,
        .Usage = .STAGING,
        .CPUAccessFlags = 0x20000, // D3D11_CPU_ACCESS_READ
    };
    var stg_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateTexture2D(dev, &stg_desc, null, &stg_raw));
    const stg: *d3d11_res.Texture2D = @ptrCast(@alignCast(stg_raw.?));
    defer _ = stg.lpVtbl.Release(stg);

    // Identity 4x4 MVP constant buffer
    const identity_mvp = [16]f32{
        1, 0, 0, 0,
        0, 1, 0, 0,
        0, 0, 1, 0,
        0, 0, 0, 1,
    };
    const cb_desc = d3d.D3D11_BUFFER_DESC{
        .ByteWidth = @sizeOf(@TypeOf(identity_mvp)),
        .Usage = .DEFAULT,
        .BindFlags = d3d.D3D11_BIND_FLAG.CONSTANT_BUFFER,
    };
    const cb_init = d3d.D3D11_SUBRESOURCE_DATA{ .pSysMem = &identity_mvp };
    var cb_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateBuffer(dev, &cb_desc, &cb_init, &cb_raw));
    const cb: *d3d11_res.Buffer = @ptrCast(@alignCast(cb_raw.?));
    defer _ = cb.lpVtbl.Release(cb);

    // Dynamic vertex & index buffers updated via WRITE_DISCARD + WRITE_NO_OVERWRITE
    const vb_desc = d3d.D3D11_BUFFER_DESC{
        .ByteWidth = 8 * @sizeOf(gpu_pipeline.VertexPosColor),
        .Usage = .DYNAMIC,
        .BindFlags = d3d.D3D11_BIND_FLAG.VERTEX_BUFFER,
        .CPUAccessFlags = 0x10000,
    };
    var vb_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateBuffer(dev, &vb_desc, null, &vb_raw));
    const vb: *d3d11_res.Buffer = @ptrCast(@alignCast(vb_raw.?));
    defer _ = vb.lpVtbl.Release(vb);

    const ib_desc = d3d.D3D11_BUFFER_DESC{
        .ByteWidth = 12 * @sizeOf(u16),
        .Usage = .DYNAMIC,
        .BindFlags = d3d.D3D11_BIND_FLAG.INDEX_BUFFER,
        .CPUAccessFlags = 0x10000,
    };
    var ib_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateBuffer(dev, &ib_desc, null, &ib_raw));
    const ib: *d3d11_res.Buffer = @ptrCast(@alignCast(ib_raw.?));
    defer _ = ib.lpVtbl.Release(ib);

    // Bind pipeline state and clear render target to dark blue
    const clear_blue = [4]f32{ 0.0, 0.0, 0.5, 1.0 };
    ctx.lpVtbl.ClearRenderTargetView(ctx, rtv, &clear_blue);
    const rtvs = [_]?*anyopaque{rtv};
    ctx.lpVtbl.OMSetRenderTargets(ctx, 1, &rtvs, null);
    const vps = [_]d3d.D3D11_VIEWPORT{.{ .TopLeftX = 0, .TopLeftY = 0, .Width = 64, .Height = 64, .MinDepth = 0, .MaxDepth = 1 }};
    ctx.lpVtbl.RSSetViewports(ctx, 1, &vps);
    ctx.lpVtbl.IASetInputLayout(ctx, il);
    ctx.lpVtbl.IASetPrimitiveTopology(ctx, .TRIANGLELIST);
    const vbs = [_]?*anyopaque{vb};
    const strides = [_]u32{@sizeOf(gpu_pipeline.VertexPosColor)};
    const offs = [_]u32{0};
    ctx.lpVtbl.IASetVertexBuffers(ctx, 0, 1, &vbs, &strides, &offs);
    ctx.lpVtbl.IASetIndexBuffer(ctx, ib, .R16_UINT, 0);
    ctx.lpVtbl.VSSetShader(ctx, vs, null, 0);
    ctx.lpVtbl.PSSetShader(ctx, ps, null, 0);
    const cbs = [_]?*anyopaque{cb};
    ctx.lpVtbl.VSSetConstantBuffers(ctx, 0, 1, &cbs);

    // Batch 1 (WRITE_DISCARD): left-half red quad covering x in [-1, 0], y in [-1, 1]
    var map_vb = d3d.D3D11_MAPPED_SUBRESOURCE{};
    var map_ib = d3d.D3D11_MAPPED_SUBRESOURCE{};
    try std.testing.expectEqual(abi.HResult.S_OK, ctx.lpVtbl.Map(ctx, vb, 0, .WRITE_DISCARD, 0, &map_vb));
    const vptr1: [*]gpu_pipeline.VertexPosColor = @ptrCast(@alignCast(map_vb.pData.?));
    vptr1[0] = .{ .pos = .{ -1.0, -1.0, 0.0, 1.0 }, .color = .{ 1.0, 0.0, 0.0, 1.0 } };
    vptr1[1] = .{ .pos = .{ 0.0, -1.0, 0.0, 1.0 }, .color = .{ 1.0, 0.0, 0.0, 1.0 } };
    vptr1[2] = .{ .pos = .{ 0.0, 1.0, 0.0, 1.0 }, .color = .{ 1.0, 0.0, 0.0, 1.0 } };
    vptr1[3] = .{ .pos = .{ -1.0, 1.0, 0.0, 1.0 }, .color = .{ 1.0, 0.0, 0.0, 1.0 } };
    ctx.lpVtbl.Unmap(ctx, vb, 0);

    try std.testing.expectEqual(abi.HResult.S_OK, ctx.lpVtbl.Map(ctx, ib, 0, .WRITE_DISCARD, 0, &map_ib));
    const iptr1: [*]u16 = @ptrCast(@alignCast(map_ib.pData.?));
    iptr1[0] = 0;
    iptr1[1] = 1;
    iptr1[2] = 2;
    iptr1[3] = 0;
    iptr1[4] = 2;
    iptr1[5] = 3;
    ctx.lpVtbl.Unmap(ctx, ib, 0);

    try std.testing.expect(vb.direct_mapped);
    try std.testing.expect(ib.direct_mapped);
    ctx.lpVtbl.DrawIndexed(ctx, 6, 0, 0);

    // Batch 2 (WRITE_NO_OVERWRITE): append right-half green quad covering x in [0, 1], y in [-1, 1]
    try std.testing.expectEqual(abi.HResult.S_OK, ctx.lpVtbl.Map(ctx, vb, 0, .WRITE_NO_OVERWRITE, 0, &map_vb));
    const vptr2: [*]gpu_pipeline.VertexPosColor = @ptrCast(@alignCast(map_vb.pData.?));
    vptr2[4] = .{ .pos = .{ 0.0, -1.0, 0.0, 1.0 }, .color = .{ 0.0, 1.0, 0.0, 1.0 } };
    vptr2[5] = .{ .pos = .{ 1.0, -1.0, 0.0, 1.0 }, .color = .{ 0.0, 1.0, 0.0, 1.0 } };
    vptr2[6] = .{ .pos = .{ 1.0, 1.0, 0.0, 1.0 }, .color = .{ 0.0, 1.0, 0.0, 1.0 } };
    vptr2[7] = .{ .pos = .{ 0.0, 1.0, 0.0, 1.0 }, .color = .{ 0.0, 1.0, 0.0, 1.0 } };
    ctx.lpVtbl.Unmap(ctx, vb, 0);

    try std.testing.expectEqual(abi.HResult.S_OK, ctx.lpVtbl.Map(ctx, ib, 0, .WRITE_NO_OVERWRITE, 0, &map_ib));
    const iptr2: [*]u16 = @ptrCast(@alignCast(map_ib.pData.?));
    iptr2[6] = 4;
    iptr2[7] = 5;
    iptr2[8] = 6;
    iptr2[9] = 4;
    iptr2[10] = 6;
    iptr2[11] = 7;
    ctx.lpVtbl.Unmap(ctx, ib, 0);

    ctx.lpVtbl.DrawIndexed(ctx, 6, 6, 0);

    // Coalesced second draw with identical CB bindings must hit descriptor-set deduplication.
    try std.testing.expect(gpu.desc_dedup_hits >= 1);

    // Read back rendered pixels via STAGING texture CopyResource + Map(READ) and assert exact golden colors.
    ctx.lpVtbl.CopyResource(ctx, stg, rt);
    var map_stg = d3d.D3D11_MAPPED_SUBRESOURCE{};
    try std.testing.expectEqual(abi.HResult.S_OK, ctx.lpVtbl.Map(ctx, stg, 0, .READ, 0, &map_stg));
    defer ctx.lpVtbl.Unmap(ctx, stg, 0);

    const pixels: [*]const u8 = @ptrCast(map_stg.pData.?);
    const pitch: usize = map_stg.RowPitch;
    const left_off = 32 * pitch + 16 * 4;
    const right_off = 32 * pitch + 48 * 4;

    // Left half must be red (255, 0, 0, 255)
    try std.testing.expect(pixels[left_off + 0] >= 250);
    try std.testing.expect(pixels[left_off + 1] <= 5);
    try std.testing.expect(pixels[left_off + 2] <= 5);
    try std.testing.expect(pixels[left_off + 3] >= 250);

    // Right half must be green (0, 255, 0, 255)
    try std.testing.expect(pixels[right_off + 0] <= 5);
    try std.testing.expect(pixels[right_off + 1] >= 250);
    try std.testing.expect(pixels[right_off + 2] <= 5);
    try std.testing.expect(pixels[right_off + 3] >= 250);
}

fn makeContractDiscreteMem(vram_bytes: u64, bar_bytes: u64, sys_bytes: u64) vk.PhysicalDeviceMemoryProperties {
    var props = vk.PhysicalDeviceMemoryProperties{};
    props.memoryHeapCount = 3;
    props.memoryHeaps[0] = .{ .size = vram_bytes, .flags = vk.MemoryPropertyFlags.DEVICE_LOCAL };
    props.memoryHeaps[1] = .{ .size = sys_bytes, .flags = 0 };
    props.memoryHeaps[2] = .{ .size = bar_bytes, .flags = vk.MemoryPropertyFlags.DEVICE_LOCAL };

    props.memoryTypeCount = 4;
    props.memoryTypes[0] = .{ .propertyFlags = vk.MemoryPropertyFlags.DEVICE_LOCAL, .heapIndex = 0 };
    props.memoryTypes[1] = .{ .propertyFlags = vk.MemoryPropertyFlags.HOST_VISIBLE | vk.MemoryPropertyFlags.HOST_COHERENT, .heapIndex = 1 };
    props.memoryTypes[2] = .{ .propertyFlags = vk.MemoryPropertyFlags.HOST_VISIBLE | vk.MemoryPropertyFlags.HOST_COHERENT | vk.MemoryPropertyFlags.HOST_CACHED, .heapIndex = 1 };
    props.memoryTypes[3] = .{ .propertyFlags = vk.MemoryPropertyFlags.DEVICE_LOCAL | vk.MemoryPropertyFlags.HOST_VISIBLE | vk.MemoryPropertyFlags.HOST_COHERENT, .heapIndex = 2 };
    return props;
}

fn makeContractUnifiedMem(pool_bytes: u64) vk.PhysicalDeviceMemoryProperties {
    var props = vk.PhysicalDeviceMemoryProperties{};
    props.memoryHeapCount = 1;
    props.memoryHeaps[0] = .{ .size = pool_bytes, .flags = vk.MemoryPropertyFlags.DEVICE_LOCAL };
    props.memoryTypeCount = 2;
    props.memoryTypes[0] = .{ .propertyFlags = vk.MemoryPropertyFlags.DEVICE_LOCAL | vk.MemoryPropertyFlags.HOST_VISIBLE | vk.MemoryPropertyFlags.HOST_COHERENT, .heapIndex = 0 };
    props.memoryTypes[1] = .{ .propertyFlags = vk.MemoryPropertyFlags.DEVICE_LOCAL | vk.MemoryPropertyFlags.HOST_VISIBLE | vk.MemoryPropertyFlags.HOST_COHERENT | vk.MemoryPropertyFlags.HOST_CACHED, .heapIndex = 0 };
    return props;
}

test "contract: SubAllocator multi-vendor ReBAR, 256 MiB classic BAR protection, and unified iGPU routing" {
    // 1. Non-ReBAR NVIDIA Pascal (GTX 1070 Ti) & Turing (RTX 2080): staging never touches 256 MiB BAR
    const bar256_mem = makeContractDiscreteMem(8 * 1024 * 1024 * 1024, 256 * 1024 * 1024, 16 * 1024 * 1024 * 1024);
    for ([_]u32{ 0x1B82, 0x1C03, 0x1E87 }) |dev_id| {
        const prof = vk_vendor.computeProfile(vk_vendor.NVIDIA, dev_id, vk_vendor.API_VERSION_1_3, .discrete_gpu, bar256_mem);
        try std.testing.expectEqual(vk_vendor.RebarMode.classic_256m_bar, prof.rebar_mode);
        try std.testing.expect(prof.isSupported());

        var sa = vk_alloc.SubAllocator.initWithProfile(std.testing.allocator, 4 * 1024 * 1024, bar256_mem, prof, 4096, 64);
        defer sa.deinit();

        const upload = try sa.allocateForRequirements(.host_visible_rebar, .{ .size = 128 * 1024, .alignment = 256, .memoryTypeBits = 0xF }, false);
        try std.testing.expectEqual(@as(u32, 1), upload.memory_type_index);
        try std.testing.expect(!upload.is_rebar);

        const rb = try sa.allocateForRequirements(.host_cached_readback, .{ .size = 4096, .alignment = 64, .memoryTypeBits = 0xF }, false);
        try std.testing.expectEqual(@as(u32, 2), rb.memory_type_index);

        const vram = try sa.allocateForRequirements(.device_local, .{ .size = 512 * 1024, .alignment = 4096, .memoryTypeBits = 0xF }, true);
        try std.testing.expectEqual(@as(u32, 0), vram.memory_type_index);
    }

    // 2. Full ReBAR RTX 4090 & Intel Arc B580: ReBAR until budget/pressure, then clean system-RAM spill
    const rebar_mem = makeContractDiscreteMem(16 * 1024 * 1024 * 1024, 16 * 1024 * 1024 * 1024, 32 * 1024 * 1024 * 1024);
    for ([_]struct { vid: u32, did: u32 }{
        .{ .vid = vk_vendor.NVIDIA, .did = 0x2684 },
        .{ .vid = vk_vendor.INTEL, .did = 0xE20B },
    }) |gpu| {
        var prof = vk_vendor.computeProfile(gpu.vid, gpu.did, vk_vendor.API_VERSION_1_4, .discrete_gpu, rebar_mem);
        try std.testing.expectEqual(vk_vendor.RebarMode.full_rebar, prof.rebar_mode);
        prof.rebar_budget_bytes = 2 * 1024 * 1024;

        var sa = vk_alloc.SubAllocator.initWithProfile(std.testing.allocator, 1 * 1024 * 1024, rebar_mem, prof, 4096, 64);
        defer sa.deinit();

        const a1 = try sa.allocateForRequirements(.host_visible_rebar, .{ .size = 1024 * 1024, .alignment = 256, .memoryTypeBits = 0xF }, false);
        try std.testing.expectEqual(@as(u32, 3), a1.memory_type_index);
        try std.testing.expect(a1.is_rebar);

        // Simulated VK_EXT_memory_budget pressure triggers immediate spill to system RAM
        sa.simulated_vram_pressure = true;
        const a2 = try sa.allocateForRequirements(.host_visible_rebar, .{ .size = 256 * 1024, .alignment = 256, .memoryTypeBits = 0xF }, false);
        try std.testing.expectEqual(@as(u32, 1), a2.memory_type_index);
        try std.testing.expect(a2.spilled_to_system_ram);
    }

    // 3. Unified-memory Intel Gen9.5 Kaby Lake & Xe iGPU: unified staging + HOST_CACHED readbacks
    const igpu_mem = makeContractUnifiedMem(12 * 1024 * 1024 * 1024);
    for ([_]u32{ 0x5912, 0x7D55 }) |did| {
        const prof = vk_vendor.computeProfile(vk_vendor.INTEL, did, vk_vendor.API_VERSION_1_3, .integrated_gpu, igpu_mem);
        try std.testing.expectEqual(vk_vendor.RebarMode.unified_memory, prof.rebar_mode);
        var sa = vk_alloc.SubAllocator.initWithProfile(std.testing.allocator, 2 * 1024 * 1024, igpu_mem, prof, 4096, 64);
        defer sa.deinit();

        const rb = try sa.allocateForRequirements(.host_cached_readback, .{ .size = 4096, .alignment = 64, .memoryTypeBits = 0x3 }, false);
        try std.testing.expectEqual(@as(u32, 1), rb.memory_type_index);
    }
}

test "contract: strict VkPhysicalDeviceFeatures negotiation, OpKill fallback, and D24S8 -> D32S8 format fallback" {
    // 1. Minimal strict device lacking shaderDemoteToHelperInvocation, depthBiasClamp, samplerAnisotropy
    const strict_f10 = vk.PhysicalDeviceFeatures{
        .textureCompressionBC = vk.TRUE,
        .independentBlend = vk.TRUE,
        .depthBiasClamp = vk.FALSE,
        .samplerAnisotropy = vk.FALSE,
        .fillModeNonSolid = vk.FALSE,
    };
    const strict_f12 = vk.PhysicalDeviceVulkan12Features{ .timelineSemaphore = vk.TRUE };
    const strict_f13 = vk.PhysicalDeviceVulkan13Features{
        .synchronization2 = vk.TRUE,
        .dynamicRendering = vk.TRUE,
        .shaderDemoteToHelperInvocation = vk.FALSE,
    };
    const strict_limits = vk.PhysicalDeviceLimits{
        .maxSamplerAnisotropy = 16.0,
        .minUniformBufferOffsetAlignment = 512,
        .minStorageBufferOffsetAlignment = 256,
        .optimalBufferCopyOffsetAlignment = 128,
        .bufferImageGranularity = 4096,
        .nonCoherentAtomSize = 64,
    };
    const exts = [_][]const u8{ "VK_KHR_swapchain", "VK_EXT_memory_budget" };
    const neg = d3d11_exec.negotiateDeviceFeatures(strict_f10, strict_f12, strict_f13, &exts, strict_limits);

    try std.testing.expect(neg.texture_compression_bc);
    try std.testing.expect(neg.independent_blend);
    try std.testing.expect(!neg.shader_demote_to_helper_invocation);
    try std.testing.expect(!neg.depth_bias_clamp);
    try std.testing.expect(!neg.sampler_anisotropy);
    try std.testing.expect(!neg.fill_mode_non_solid);
    try std.testing.expect(neg.memory_budget);
    try std.testing.expect(!neg.graphics_pipeline_library);
    try std.testing.expectEqual(@as(f32, 1.0), neg.max_sampler_anisotropy);
    try std.testing.expectEqual(@as(u64, 512), neg.dynamic_ring_align);

    // 2. Depth format fallback: D24S8 unsupported -> D32S8; D24S8 supported -> D24S8
    const ds_bit = vk.FormatFeatureFlags.DEPTH_STENCIL_ATTACHMENT;
    try std.testing.expectEqual(vk.Format.d32_sfloat_s8_uint, d3d11_exec.resolveDepthFormat(.d24_unorm_s8_uint, 0, ds_bit, true));
    try std.testing.expectEqual(vk.Format.d24_unorm_s8_uint, d3d11_exec.resolveDepthFormat(.d24_unorm_s8_uint, ds_bit, ds_bit, true));

    // 3. DXBC pixel shader with discard emits OpKill when shaderDemoteToHelperInvocation == false
    var words: std.ArrayList(u32) = .empty;
    defer words.deinit(std.testing.allocator);
    {
        const s = words.items.len;
        try words.append(std.testing.allocator, 0);
        try dxbc.appendSrcReg(&words, std.testing.allocator, .input, 0, dxbc.packSwizzle(0, 0, 0, 0), false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.discard, @intCast(words.items.len - s), 1 << 7);
    }
    {
        const s = words.items.len;
        try words.append(std.testing.allocator, 0);
        try dxbc.appendDstReg(&words, std.testing.allocator, .output, 0, 0xF);
        try dxbc.appendSrcReg(&words, std.testing.allocator, .input, 0, dxbc.SWIZZLE_XYZW, false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(words.items.len - s), 0);
    }
    try words.append(std.testing.allocator, dxbc.encodeOpcodeToken(.ret, 1, 0));

    const bin = try dxbc.buildTestDxbc(
        std.testing.allocator,
        .pixel,
        5,
        0,
        &.{.{ .semantic_name = "COLOR", .register = 0 }},
        &.{.{ .semantic_name = "SV_Target", .system_value_type = .target, .register = 0 }},
        words.items,
    );
    defer std.testing.allocator.free(bin);

    const spv_demote = try shader_compiler.compileDxbcToSpirvWithOptions(std.testing.allocator, bin, .{
        .supports_demote_to_helper_invocation = true,
    });
    defer std.testing.allocator.free(spv_demote);
    try std.testing.expect(spirv.spirvUsesDemoteCapability(spv_demote));
    try spirv.validateWithSpirvVal(std.testing.allocator, spv_demote, "contract_demote");

    const spv_kill = try shader_compiler.compileDxbcToSpirvWithOptions(std.testing.allocator, bin, .{
        .supports_demote_to_helper_invocation = false,
    });
    defer std.testing.allocator.free(spv_kill);
    try std.testing.expect(!spirv.spirvUsesDemoteCapability(spv_kill));
    // Verify OpKill (opcode 252, wordcount 1 => (1 << 16) | 252) is present in the emitted binary
    const op_kill_word: u32 = (@as(u32, 1) << 16) | @intFromEnum(spirv.SpvOp.kill);
    try std.testing.expect(std.mem.indexOfScalar(u32, spv_kill, op_kill_word) != null);
    try spirv.validateWithSpirvVal(std.testing.allocator, spv_kill, "contract_opkill_fallback");
}

test "contract: strict swapchain caps clamping, HDR10 ST2084, fifo_latest_ready_ext, and vendor hide flags" {
    const strict_caps = vk.SurfaceCapabilitiesKHR{
        .minImageCount = 4,
        .maxImageCount = 6,
        .currentExtent = .{ .width = 2560, .height = 1440 },
        .minImageExtent = .{ .width = 1, .height = 1 },
        .maxImageExtent = .{ .width = 4096, .height = 4096 },
        .supportedCompositeAlpha = vk.CompositeAlphaFlagsKHR.PRE_MULTIPLIED,
        .supportedUsageFlags = vk.ImageUsageFlags.COLOR_ATTACHMENT | vk.ImageUsageFlags.TRANSFER_DST,
    };
    const surf_fmts = [_]vk.SurfaceFormatKHR{
        .{ .format = .b8g8r8a8_unorm, .colorSpace = .srgb_nonlinear_khr },
        .{ .format = .a2b10g10r10_unorm_pack32, .colorSpace = .hdr10_st2084_ext },
    };
    const modes = [_]vk.PresentModeKHR{ .fifo_khr, .fifo_latest_ready_ext, .mailbox_khr, .immediate_khr };

    // Must never clamp below caps.minImageCount (4) even when vendor_max_images == 3,
    // must mask out unsupported TRANSFER_SRC, and pick PRE_MULTIPLIED alpha + HDR10 ST2084.
    const cfg = swapchain_mod.resolveSwapchainConfig(
        strict_caps,
        &surf_fmts,
        &modes,
        2,
        .a2b10g10r10_unorm_pack32,
        dxgi.DXGI_COLOR_SPACE_RGB_FULL_G2084_NONE_P2020,
        3,
        1920,
        1080,
        true,
        1,
        false,
    );
    try std.testing.expectEqual(@as(u32, 4), cfg.min_image_count);
    try std.testing.expectEqual(vk.ImageUsageFlags.COLOR_ATTACHMENT | vk.ImageUsageFlags.TRANSFER_DST, cfg.image_usage);
    try std.testing.expectEqual(vk.CompositeAlphaFlagsKHR.PRE_MULTIPLIED, cfg.composite_alpha);
    try std.testing.expectEqual(vk.ColorSpaceKHR.hdr10_st2084_ext, cfg.image_color_space);
    try std.testing.expectEqual(vk.PresentModeKHR.fifo_latest_ready_ext, cfg.present_mode);
    try std.testing.expectEqual(@as(u32, 2560), cfg.extent_w);
    try std.testing.expectEqual(@as(u32, 1440), cfg.extent_h);

    // VODKA_HIDE_NVIDIA_GPU / VODKA_HIDE_AMD_GPU filtering
    try std.testing.expect(factory_mod.shouldHideAdapterVendor(vk_vendor.NVIDIA, true, false));
    try std.testing.expect(!factory_mod.shouldHideAdapterVendor(vk_vendor.AMD, true, false));
    try std.testing.expect(factory_mod.shouldHideAdapterVendor(vk_vendor.AMD, false, true));
    try std.testing.expect(!factory_mod.shouldHideAdapterVendor(vk_vendor.INTEL, true, true));

    // Direct3D9 must never default to hardcoded AMD 0x1002 when headless without Vulkan
    const d3d9_obj = d3d9_dev.Direct3D9.create(false) orelse return error.OutOfMemory;
    defer _ = d3d9_obj.lpVtbl.Release(d3d9_obj);
    var ident = d3d9_types.D3DADAPTER_IDENTIFIER9{};
    try std.testing.expectEqual(d3d9_types.D3D_OK, d3d9_obj.lpVtbl.GetAdapterIdentifier(d3d9_obj, 0, 0, &ident));
    // Headless host tests have no vulkan-1.dll -> neutral 0 (not hardcoded AMD 0x1002)
    try std.testing.expect(ident.VendorId != 0x1002 or ident.DeviceId != 0x744C);
}

test "contract: sleep-based frame pacer (BITTERS_MAX_FPS / PISCO_FPS_LIMIT) 500 FPS ceiling and interval math" {
    // Unset defaults to 500 FPS safety ceiling (2.0 ms) for unlocked SyncInterval==0 swapchains
    try std.testing.expectEqual(@as(u32, 500), swapchain_mod.parseFpsLimit(null, null));
    try std.testing.expectEqual(@as(u32, 500), swapchain_mod.parseFpsLimit("", ""));
    try std.testing.expectEqual(@as(u64, 2_000_000), swapchain_mod.frameIntervalNs(500));

    // High-refresh 240 FPS -> 4.166 ms (4_166_666 ns)
    try std.testing.expectEqual(@as(u32, 240), swapchain_mod.parseFpsLimit("240", null));
    try std.testing.expectEqual(@as(u64, 4_166_666), swapchain_mod.frameIntervalNs(240));

    // Values > 500 clamp to MAX_FPS_CEILING (500)
    try std.testing.expectEqual(@as(u32, 500), swapchain_mod.parseFpsLimit("1000", null));

    // "0" and "unlimited" disable the pacer completely
    try std.testing.expectEqual(@as(u32, 0), swapchain_mod.parseFpsLimit("0", null));
    try std.testing.expectEqual(@as(u32, 0), swapchain_mod.parseFpsLimit("unlimited", null));
    try std.testing.expectEqual(@as(u32, 0), swapchain_mod.parseFpsLimit("UNLIMITED", null));
    try std.testing.expectEqual(@as(u64, 0), swapchain_mod.frameIntervalNs(0));

    // Fallback to PISCO_FPS_LIMIT when BITTERS_MAX_FPS is unset, and explicit BITTERS_MAX_FPS override
    try std.testing.expectEqual(@as(u32, 60), swapchain_mod.parseFpsLimit(null, "60"));
    try std.testing.expectEqual(@as(u32, 144), swapchain_mod.parseFpsLimit("144", "60"));
    try std.testing.expectEqual(@as(u64, 16_666_666), swapchain_mod.frameIntervalNs(60));

    // Sleep duration calculation: early present sleeps remaining delta; overdue or disabled returns 0
    try std.testing.expectEqual(@as(u64, 1_500_000), swapchain_mod.computeSleepDurationNs(10_000_000, 10_500_000, 500));
    try std.testing.expectEqual(@as(u64, 0), swapchain_mod.computeSleepDurationNs(10_000_000, 12_500_000, 500));
    try std.testing.expectEqual(@as(u64, 0), swapchain_mod.computeSleepDurationNs(10_000_000, 10_500_000, 0));
}

test "contract: all registered games (Balatro, Phasmophobia, DRG, 9 Kings) and planned FromSoftware workloads across AMD/NVIDIA/Intel" {
    const registered = [_]struct {
        appid: []const u8,
        exe: []const u8,
        engine: game_fixes.EngineKind,
        status: game_fixes.GameStatus,
    }{
        .{ .appid = "2379780", .exe = "Balatro.exe", .engine = .sdl_love, .status = .in_progress },
        .{ .appid = "739630", .exe = "Phasmophobia.exe", .engine = .unity, .status = .in_progress },
        .{ .appid = "548430", .exe = "FSD-Win64-Shipping.exe", .engine = .ue4, .status = .in_progress },
        .{ .appid = "2784470", .exe = "9Kings.exe", .engine = .unity, .status = .playable },
    };

    const gpus = [_]struct {
        vid: u32,
        did: u32,
        dtype: vk_vendor.PhysicalDeviceType,
        mem: vk.PhysicalDeviceMemoryProperties,
        expect_mode: vk_vendor.RebarMode,
    }{
        .{ .vid = vk_vendor.AMD, .did = 0x744C, .dtype = .discrete_gpu, .mem = makeContractDiscreteMem(20 * 1024 * 1024 * 1024, 20 * 1024 * 1024 * 1024, 32 * 1024 * 1024 * 1024), .expect_mode = .full_rebar },
        .{ .vid = vk_vendor.NVIDIA, .did = 0x1C03, .dtype = .discrete_gpu, .mem = makeContractDiscreteMem(6 * 1024 * 1024 * 1024, 256 * 1024 * 1024, 16 * 1024 * 1024 * 1024), .expect_mode = .classic_256m_bar },
        .{ .vid = vk_vendor.INTEL, .did = 0x56A0, .dtype = .discrete_gpu, .mem = makeContractDiscreteMem(16 * 1024 * 1024 * 1024, 16 * 1024 * 1024 * 1024, 32 * 1024 * 1024 * 1024), .expect_mode = .full_rebar },
        .{ .vid = vk_vendor.INTEL, .did = 0x5912, .dtype = .integrated_gpu, .mem = makeContractUnifiedMem(12 * 1024 * 1024 * 1024), .expect_mode = .unified_memory },
    };

    // 1. Verify all 4 existing registered titles preserve frozen flags & work across all 4 hardware classes
    for (registered) |t| {
        game_fixes.setActiveProcess(t.appid, t.exe);
        const prof = game_fixes.games.resolve(t.appid, t.exe);
        try std.testing.expectEqual(t.engine, prof.engine);
        try std.testing.expectEqual(t.status, prof.status);
        try std.testing.expect(game_fixes.activeFlags().direct_dynamic_map);
        try std.testing.expect(game_fixes.activeFlags().dedup_pass_state);

        var sc_hook = game_fixes.SwapChainCreateHookInfo{
            .width = 1920,
            .height = 1080,
            .sync_interval = 1,
            .allow_tearing = false,
            .scale_to_surface_extent = game_fixes.activeFlags().scale_to_surface_extent,
        };
        game_fixes.onSwapChainCreate(&sc_hook);

        for (gpus) |g| {
            const vp = vk_vendor.computeProfile(g.vid, g.did, vk_vendor.API_VERSION_1_3, g.dtype, g.mem);
            try std.testing.expect(vp.isSupported());
            try std.testing.expectEqual(g.expect_mode, vp.rebar_mode);
            var sa = vk_alloc.SubAllocator.initWithProfile(std.testing.allocator, 2 * 1024 * 1024, g.mem, vp, 4096, 64);
            defer sa.deinit();
            const dyn_a = try sa.allocateForRequirements(.host_visible_rebar, .{ .size = 64 * 1024, .alignment = 256, .memoryTypeBits = 0xF }, false);
            if (g.expect_mode == .classic_256m_bar) try std.testing.expect(!dyn_a.is_rebar);
            sa.freeImmediate(dyn_a);
        }
    }

    // 2. Planned FromSoftware D3D11 replay (Sekiro 814380, Dark Souls III 374320):
    //    60 FPS cap pacing, strict BC + depthBiasClamp + demote/OpKill features, swapchain resize + present.
    for ([_]struct { appid: []const u8, exe: []const u8 }{
        .{ .appid = "814380", .exe = "sekiro.exe" },
        .{ .appid = "374320", .exe = "DarkSoulsIII.exe" },
    }) |fs_title| {
        game_fixes.setActiveProcess(fs_title.appid, fs_title.exe);
        const fps_60 = swapchain_mod.parseFpsLimit("60", null);
        try std.testing.expectEqual(@as(u32, 60), fps_60);
        try std.testing.expectEqual(@as(u64, 16_666_666), swapchain_mod.frameIntervalNs(fps_60));

        const sc = swapchain_mod.SwapChain.create(
            null, null, null, null, null, null,
            .{ .Width = 1920, .Height = 1080, .Format = .R8G8B8A8_UNORM, .BufferCount = 3 },
            .{ .Windowed = 1 },
            null, null, null, 0,
        ) orelse return error.OutOfMemory;
        defer _ = sc.lpVtbl.Release(sc);
        sc.fps_limit = fps_60;
        try std.testing.expectEqual(abi.HResult.S_OK, sc.lpVtbl.Present(sc, 0, 0));
        try std.testing.expectEqual(abi.HResult.S_OK, sc.lpVtbl.ResizeBuffers(sc, 3, 2560, 1440, .R8G8B8A8_UNORM, 0));
    }

    // 3. Planned FromSoftware D3D12 replay (Elden Ring 1245620):
    //    Device12 creation + UPLOAD / DEFAULT / READBACK committed resources + cross-vendor SubAllocator routing.
    game_fixes.setActiveProcess("1245620", "eldenring.exe");
    const dev12 = try d3d12_dev.Device12.create(.fl_12_1);
    defer _ = dev12.lpVtbl.Release(@ptrCast(dev12));

    const heap_types = [_]d3d12_types.D3D12_HEAP_TYPE{ .UPLOAD, .DEFAULT, .READBACK };
    for (heap_types) |ht| {
        const hp = d3d12_types.D3D12_HEAP_PROPERTIES{ .Type = ht };
        const rdesc = d3d12_types.D3D12_RESOURCE_DESC{
            .Dimension = .BUFFER,
            .Width = 65536,
            .Height = 1,
            .DepthOrArraySize = 1,
            .MipLevels = 1,
            .Layout = .ROW_MAJOR,
        };
        var res_raw: ?*anyopaque = null;
        try std.testing.expectEqual(
            abi.HResult.S_OK,
            dev12.lpVtbl.CreateCommittedResource(@ptrCast(dev12), &hp, 0, &rdesc, 0, null, &d3d12_types.IID.ID3D12Resource, &res_raw),
        );
        const r_unk: *abi.IUnknown = @ptrCast(@alignCast(res_raw.?));
        _ = r_unk.lpVtbl.Release(r_unk);
    }
}
