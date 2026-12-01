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
const dxgi = @import("dxgi/types.zig");
const swapchain_mod = @import("dxgi/swapchain.zig");
const d3d = @import("d3d11/types.zig");
const d3d11_res = @import("d3d11/resources.zig");
const d3d11_dev = @import("d3d11/device.zig");
const d3d11_exec = @import("d3d11/executor.zig");
const gpu_pipeline = @import("d3d11/gpu_pipeline.zig");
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
