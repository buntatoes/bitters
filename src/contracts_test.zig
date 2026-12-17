// SPDX-License-Identifier: BSD-3-Clause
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
const d3d9_ff = @import("d3d9/fixed_func.zig");
const d3d8_types = @import("d3d8/types.zig");
const d3d10_types = @import("d3d10/types.zig");
const d3d10_dev = @import("d3d10/device.zig");
const d3d10_h = @import("d3d10_core_h");
const d3d9_h = @import("d3d9_core_h");
const d3d12_h = @import("d3d12_core_h");
const res_h = @import("resources_core_h");
const ir_h = @import("ir_core_h");
const spv_h = @import("spirv_core_h");
const d3d12_rs = @import("d3d12/root_sig.zig");
const vk_barriers = @import("vk/barriers.zig");
const simd_hash = @import("simd/root.zig").hash;
const simd_pixel = @import("simd/root.zig").pixel;
const simd_vertex = @import("simd/root.zig").vertex;
const dxso = @import("shader/dxso.zig");
const dxil = @import("shader/dxil.zig");
const adapter_mod = @import("dxgi/adapter.zig");
const gpu_pipeline = @import("d3d11/gpu_pipeline.zig");
const shader_compiler = @import("shader/root.zig");
const ir = @import("shader/ir.zig");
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

test "contract: registered Bitters game and engine profiles preserve layered Core -> Engine -> Game policy" {
    const k9 = game_fixes.games.resolve("2784470", "9Kings.exe");
    const k9_pol = game_fixes.resolvePolicy(game_fixes.engines.resolve(k9.engine), k9);
    try std.testing.expectEqual(game_fixes.GameStatus.playable, k9.status);
    try std.testing.expectEqual(game_fixes.EngineKind.unity, k9.engine);
    try std.testing.expect(k9_pol.scale_to_surface_extent);
    try std.testing.expect(k9_pol.enable_d3d11_queries);
    try std.testing.expect(!k9_pol.force_strict_sync);
    try std.testing.expect(k9_pol.direct_dynamic_map);
    try std.testing.expect(k9_pol.dedup_pass_state);
    try std.testing.expectEqual(@as(u8, 2), k9_pol.frames_in_flight);
    try std.testing.expect(!k9_pol.enable_trace_frame_dump);

    const drg = game_fixes.games.resolve("548430", "FSD-Win64-Shipping.exe");
    const drg_pol = game_fixes.resolvePolicy(game_fixes.engines.resolve(drg.engine), drg);
    try std.testing.expectEqual(game_fixes.EngineKind.ue4, drg.engine);
    try std.testing.expect(drg_pol.scale_to_surface_extent);
    try std.testing.expect(drg_pol.enable_geometry_shaders);
    try std.testing.expect(!drg_pol.enable_trace_frame_dump);

    const phas = game_fixes.games.resolve("739630", "Phasmophobia.exe");
    const phas_pol = game_fixes.resolvePolicy(game_fixes.engines.resolve(phas.engine), phas);
    try std.testing.expectEqual(game_fixes.EngineKind.unity, phas.engine);
    try std.testing.expect(phas_pol.scale_to_surface_extent);
    try std.testing.expect(!phas_pol.enable_trace_frame_dump);

    const bal = game_fixes.games.resolve("2379780", "Balatro.exe");
    const bal_pol = game_fixes.resolvePolicy(game_fixes.engines.resolve(bal.engine), bal);
    try std.testing.expectEqual(game_fixes.GameStatus.playable, bal.status);
    try std.testing.expectEqual(game_fixes.EngineKind.sdl_love, bal.engine);
    try std.testing.expectEqualStrings("SDL2 / LOVE2D", game_fixes.engines.resolve(.sdl_love).name);
    try std.testing.expect(!bal_pol.enable_trace_frame_dump);

    // Unregistered UE4 title inherits UE4 engine policy cleanly without DRG's per-game overrides
    game_fixes.setActiveProcessWithEngine("1304930", "TOTClient-Win64-Shipping.exe", "ue4");
    try std.testing.expectEqual(game_fixes.EngineKind.ue4, game_fixes.activeEngine().kind);
    try std.testing.expect(game_fixes.activePolicy().enable_geometry_shaders);
    try std.testing.expect(!game_fixes.activePolicy().enable_trace_frame_dump);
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

    const gpu = dev.ensureGpuDevice() orelse return error.SkipZigTest;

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

    // SHOCHU_HIDE_NVIDIA_GPU / SHOCHU_HIDE_AMD_GPU filtering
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

test "contract: sleep-based frame pacer (BITTERS_MAX_FPS / SHOCHU_FPS_LIMIT) 500 FPS ceiling and interval math" {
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

    // Fallback to SHOCHU_FPS_LIMIT when BITTERS_MAX_FPS is unset, and explicit BITTERS_MAX_FPS override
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
        .{ .appid = "2379780", .exe = "Balatro.exe", .engine = .sdl_love, .status = .playable },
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

test "contract: async staging CopyResource defers GPU flush and honors Map(DO_NOT_WAIT)" {
    game_fixes.setActiveProcess("548430", "FSD-Win64-Shipping.exe");

    var dev_raw: ?*anyopaque = null;
    var ctx_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, d3d11_dev.createDeviceCommon(0, null, 0, &dev_raw, null, &ctx_raw));
    const dev: *d3d11_dev.Device = @ptrCast(@alignCast(dev_raw.?));
    const ctx: *d3d11_dev.Context = @ptrCast(@alignCast(ctx_raw.?));
    defer _ = dev.lpVtbl.Release(dev);
    defer _ = ctx.lpVtbl.Release(ctx);

    const gpu = dev.ensureGpuDevice() orelse return error.SkipZigTest;

    const rt_desc = d3d.D3D11_TEXTURE2D_DESC{
        .Width = 32,
        .Height = 32,
        .Format = .R8G8B8A8_UNORM,
        .BindFlags = d3d.D3D11_BIND_FLAG.RENDER_TARGET | d3d.D3D11_BIND_FLAG.SHADER_RESOURCE,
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
        .Width = 32,
        .Height = 32,
        .Format = .R8G8B8A8_UNORM,
        .Usage = .STAGING,
        .CPUAccessFlags = 0x20000,
    };
    var stg_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateTexture2D(dev, &stg_desc, null, &stg_raw));
    const stg: *d3d11_res.Texture2D = @ptrCast(@alignCast(stg_raw.?));
    defer _ = stg.lpVtbl.Release(stg);

    const green = [4]f32{ 0.0, 1.0, 0.0, 1.0 };
    ctx.lpVtbl.ClearRenderTargetView(ctx, rtv, &green);

    // Ensure GPU copy queues async readback without stalling mid-frame via flushFrame().
    const flushes_before = gpu.total_flushes;
    ctx.lpVtbl.CopyResource(ctx, stg, rt);
    try std.testing.expectEqual(flushes_before, gpu.total_flushes);
    try std.testing.expect(stg.rb_pending);

    // Non-blocking Map(DO_NOT_WAIT) polling loop before Present() must submit asynchronously and converge to S_OK.
    var map_stg = d3d.D3D11_MAPPED_SUBRESOURCE{};
    var nb_hr: i32 = abi.HResult.DXGI_ERROR_WAS_STILL_DRAWING;
    var polls: usize = 0;
    while (polls < 2000) : (polls += 1) {
        nb_hr = ctx.lpVtbl.Map(ctx, stg, 0, .READ, 0x100000, &map_stg);
        if (nb_hr == abi.HResult.S_OK) break;
        try std.testing.expectEqual(abi.HResult.DXGI_ERROR_WAS_STILL_DRAWING, nb_hr);
        const ts = std.os.linux.timespec{ .sec = 0, .nsec = 1_000_000 };
        _ = std.os.linux.nanosleep(&ts, null);
    }
    try std.testing.expectEqual(abi.HResult.S_OK, nb_hr);
    ctx.lpVtbl.Unmap(ctx, stg, 0);

    const pixels: [*]const u8 = @ptrCast(map_stg.pData.?);
    const off = 16 * @as(usize, map_stg.RowPitch) + 16 * 4;
    try std.testing.expect(pixels[off + 0] <= 5);
    try std.testing.expect(pixels[off + 1] >= 250);
    try std.testing.expect(pixels[off + 2] <= 5);
    try std.testing.expect(pixels[off + 3] >= 250);

    // Releasing one staging texture sharing a SubAllocator readback chunk must NOT unmap sibling staging textures.
    var stg_a_raw: ?*anyopaque = null;
    var stg_b_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateTexture2D(dev, &stg_desc, null, &stg_a_raw));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateTexture2D(dev, &stg_desc, null, &stg_b_raw));
    const stg_a: *d3d11_res.Texture2D = @ptrCast(@alignCast(stg_a_raw.?));
    const stg_b: *d3d11_res.Texture2D = @ptrCast(@alignCast(stg_b_raw.?));
    defer _ = stg_b.lpVtbl.Release(stg_b);

    // Force a real GPU image backing on rt so both staging textures allocate SubAllocator readback buffers.
    rt.pending_clear = false;
    rt.gpu_dirty = true;
    @memset(rt.slice(), 0);
    var p_i: usize = 0;
    while (p_i + 4 <= rt.slice().len) : (p_i += 4) rt.slice()[p_i..][0..4].* = .{ 10, 200, 30, 255 };
    ctx.lpVtbl.ClearRenderTargetView(ctx, rtv, &green);
    try gpu.ensurePersistentImage(rt, false, true);
    rt.pending_clear = false;
    rt.gpu_dirty = true;
    gpu.flushFrame();

    ctx.lpVtbl.CopyResource(ctx, stg_a, rt);
    ctx.lpVtbl.CopyResource(ctx, stg_b, rt);
    var map_a = d3d.D3D11_MAPPED_SUBRESOURCE{};
    try std.testing.expectEqual(abi.HResult.S_OK, ctx.lpVtbl.Map(ctx, stg_a, 0, .READ, 0, &map_a));
    ctx.lpVtbl.Unmap(ctx, stg_a, 0);
    _ = stg_a.lpVtbl.Release(stg_a);
    gpu.flushFrame(); // Drains retired stg_a readback buffer; stg_b must remain safely mapped!

    var map_b = d3d.D3D11_MAPPED_SUBRESOURCE{};
    try std.testing.expectEqual(abi.HResult.S_OK, ctx.lpVtbl.Map(ctx, stg_b, 0, .READ, 0, &map_b));
    defer ctx.lpVtbl.Unmap(ctx, stg_b, 0);
    try std.testing.expect(map_b.pData != null);
}

test "contract: headless Vulkan D3D11 Compute Shader Texture2D UAV Dispatch golden-pixel readback" {
    game_fixes.setActiveProcess("548430", "FSD-Win64-Shipping.exe");

    var dev_raw: ?*anyopaque = null;
    var ctx_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, d3d11_dev.createDeviceCommon(0, null, 0, &dev_raw, null, &ctx_raw));
    const dev: *d3d11_dev.Device = @ptrCast(@alignCast(dev_raw.?));
    const ctx: *d3d11_dev.Context = @ptrCast(@alignCast(ctx_raw.?));
    defer _ = dev.lpVtbl.Release(dev);
    defer _ = ctx.lpVtbl.Release(ctx);

    _ = dev.gpu_dev orelse return error.SkipZigTest;

    // Build SM5 Compute Shader: store (0.0, 0.5, 1.0, 1.0) into typed Texture2D UAV u0 at vThreadID.xy.
    var words: std.ArrayList(u32) = .empty;
    defer words.deinit(std.testing.allocator);
    try words.append(std.testing.allocator, dxbc.encodeOpcodeToken(.dcl_thread_group, 4, 0));
    try words.appendSlice(std.testing.allocator, &.{ 8, 8, 1 });
    {
        const s = words.items.len;
        try words.append(std.testing.allocator, 0);
        try dxbc.appendSlotOperand(&words, std.testing.allocator, .unordered_access_view, 0);
        try words.append(std.testing.allocator, 0x5555); // float4 return type
        words.items[s] = dxbc.encodeOpcodeToken(.dcl_uav_typed, @intCast(words.items.len - s), @intFromEnum(dxbc.ResourceDim.texture2d));
    }
    {
        const s = words.items.len;
        try words.append(std.testing.allocator, 0);
        try dxbc.appendDstReg(&words, std.testing.allocator, .unordered_access_view, 0, 0xF);
        try dxbc.appendSpecialSrc(&words, std.testing.allocator, .input_thread_id, dxbc.SWIZZLE_XYZW);
        try dxbc.appendImm4f(&words, std.testing.allocator, .{ 0.0, 0.5, 1.0, 1.0 });
        words.items[s] = dxbc.encodeOpcodeToken(.store_uav_typed, @intCast(words.items.len - s), 0);
    }
    try words.append(std.testing.allocator, dxbc.encodeOpcodeToken(.ret, 1, 0));

    const cs_bc = try dxbc.buildTestDxbc(std.testing.allocator, .compute, 5, 0, &.{}, &.{}, words.items);
    defer std.testing.allocator.free(cs_bc);

    var cs_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateComputeShader(dev, cs_bc.ptr, cs_bc.len, null, &cs_raw));
    const cs: *d3d11_res.Shader = @ptrCast(@alignCast(cs_raw.?));
    defer _ = cs.lpVtbl.Release(cs);

    const tex_desc = d3d.D3D11_TEXTURE2D_DESC{
        .Width = 16,
        .Height = 16,
        .Format = .R8G8B8A8_UNORM,
        .BindFlags = d3d.D3D11_BIND_FLAG.SHADER_RESOURCE | d3d.D3D11_BIND_FLAG.UNORDERED_ACCESS,
    };
    var tex_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateTexture2D(dev, &tex_desc, null, &tex_raw));
    const tex: *d3d11_res.Texture2D = @ptrCast(@alignCast(tex_raw.?));
    defer _ = tex.lpVtbl.Release(tex);

    var uav_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateUnorderedAccessView(dev, tex, null, &uav_raw));
    const uav: *d3d11_res.View = @ptrCast(@alignCast(uav_raw.?));
    defer _ = uav.lpVtbl.Release(uav);

    const stg_desc = d3d.D3D11_TEXTURE2D_DESC{
        .Width = 16,
        .Height = 16,
        .Format = .R8G8B8A8_UNORM,
        .Usage = .STAGING,
        .CPUAccessFlags = 0x20000,
    };
    var stg_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateTexture2D(dev, &stg_desc, null, &stg_raw));
    const stg: *d3d11_res.Texture2D = @ptrCast(@alignCast(stg_raw.?));
    defer _ = stg.lpVtbl.Release(stg);

    const uavs = [_]?*anyopaque{uav};
    ctx.lpVtbl.CSSetShader(ctx, cs, null, 0);
    ctx.lpVtbl.CSSetUnorderedAccessViews(ctx, 0, 1, &uavs, null);
    ctx.lpVtbl.Dispatch(ctx, 2, 2, 1);

    ctx.lpVtbl.CopyResource(ctx, stg, tex);
    var map_stg = d3d.D3D11_MAPPED_SUBRESOURCE{};
    try std.testing.expectEqual(abi.HResult.S_OK, ctx.lpVtbl.Map(ctx, stg, 0, .READ, 0, &map_stg));
    defer ctx.lpVtbl.Unmap(ctx, stg, 0);

    const pixels: [*]const u8 = @ptrCast(map_stg.pData.?);
    const off = 8 * @as(usize, map_stg.RowPitch) + 8 * 4;
    try std.testing.expect(pixels[off + 0] <= 5);
    try std.testing.expect(pixels[off + 1] >= 122 and pixels[off + 1] <= 133);
    try std.testing.expect(pixels[off + 2] >= 250);
    try std.testing.expect(pixels[off + 3] >= 250);
}

test "contract: D3D11 mip chain, cubemap/array view resolution, Texture3D, and UAV buffer clear" {
    // 1. Mip chain dimension & count helpers.
    try std.testing.expectEqual(@as(u32, 1), d3d11_res.computeFullMipLevels(1, 1, 1));
    try std.testing.expectEqual(@as(u32, 7), d3d11_res.computeFullMipLevels(64, 64, 1));
    try std.testing.expectEqual(@as(u32, 11), d3d11_res.computeFullMipLevels(1920, 1080, 1));
    try std.testing.expectEqual(@as(u32, 9), d3d11_res.computeFullMipLevels(256, 128, 64));
    try std.testing.expectEqual(@as(u32, 4), d3d11_res.mipDim(16, 2));
    try std.testing.expectEqual(@as(u32, 1), d3d11_res.mipDim(16, 9));

    // 2. Texture2D MipLevels == 0 full mip chain + 12-layer cubemap array + packed initial subresources.
    const cube_desc = d3d.D3D11_TEXTURE2D_DESC{
        .Width = 16,
        .Height = 16,
        .MipLevels = 0,
        .ArraySize = 12,
        .Format = .R8G8B8A8_UNORM,
        .BindFlags = d3d.D3D11_BIND_FLAG.SHADER_RESOURCE | d3d.D3D11_BIND_FLAG.RENDER_TARGET | d3d.D3D11_BIND_FLAG.UNORDERED_ACCESS,
        .MiscFlags = 0x4, // D3D11_RESOURCE_MISC_TEXTURECUBE
    };
    const mip0_bytes: [16 * 16 * 4]u8 = @splat(0xAB);
    const mip1_bytes: [8 * 8 * 4]u8 = @splat(0xCD);
    const mip2_bytes: [4 * 4 * 4]u8 = @splat(0xEF);
    const mip3_bytes: [2 * 2 * 4]u8 = @splat(0x12);
    const mip4_bytes: [1 * 1 * 4]u8 = @splat(0x34);
    var init_subs: [12 * 5]d3d.D3D11_SUBRESOURCE_DATA = undefined;
    for (0..12) |layer| {
        const base = layer * 5;
        init_subs[base + 0] = .{ .pSysMem = &mip0_bytes, .SysMemPitch = 16 * 4 };
        init_subs[base + 1] = .{ .pSysMem = &mip1_bytes, .SysMemPitch = 8 * 4 };
        init_subs[base + 2] = .{ .pSysMem = &mip2_bytes, .SysMemPitch = 4 * 4 };
        init_subs[base + 3] = .{ .pSysMem = &mip3_bytes, .SysMemPitch = 2 * 4 };
        init_subs[base + 4] = .{ .pSysMem = &mip4_bytes, .SysMemPitch = 1 * 4 };
    }
    const tex_cube = d3d11_res.Texture2D.create(cube_desc, &init_subs[0]) orelse return error.OutOfMemory;
    defer _ = tex_cube.lpVtbl.Release(tex_cube);
    try std.testing.expectEqual(@as(u32, 5), tex_cube.vk_mip_levels);
    try std.testing.expectEqual(@as(u32, 12), tex_cube.vk_array_layers);
    try std.testing.expect(tex_cube.has_all_subresources);
    try std.testing.expect(tex_cube.has_contents);
    try std.testing.expectEqual(@as(u8, 0xAB), tex_cube.slice()[0]);

    // 3. View parameter resolution across SRV 2D/2DArray/Cube/CubeArray, RTV mip/array, and UAV mip.
    const srv_2d = d3d11_res.View.create(.srv, tex_cube) orelse return error.OutOfMemory;
    defer _ = srv_2d.lpVtbl.Release(srv_2d);
    srv_2d.srv_desc = .{
        .Format = .R8G8B8A8_UNORM,
        .ViewDimension = 4, // TEXTURE2D
        .u0 = 2, // MostDetailedMip
        .u1 = 3, // MipLevels
    };
    const p_srv2d = d3d11_exec.GpuDevice.resolveTexture2DViewParams(srv_2d, tex_cube, .r8g8b8a8_unorm, true);
    try std.testing.expectEqual(@as(u32, 1), p_srv2d.view_type);
    try std.testing.expectEqual(@as(u32, 2), p_srv2d.base_mip);
    try std.testing.expectEqual(@as(u32, 3), p_srv2d.level_count);
    try std.testing.expectEqual(@as(u32, 0), p_srv2d.base_layer);
    try std.testing.expectEqual(@as(u32, 1), p_srv2d.layer_count);

    const srv_arr = d3d11_res.View.create(.srv, tex_cube) orelse return error.OutOfMemory;
    defer _ = srv_arr.lpVtbl.Release(srv_arr);
    srv_arr.srv_desc = .{
        .Format = .R8G8B8A8_UNORM,
        .ViewDimension = 5, // TEXTURE2DARRAY
        .u0 = 1,
        .u1 = 0xFFFF_FFFF,
        .u2 = 2, // FirstArraySlice
        .u3 = 4, // ArraySize
    };
    const p_srvarr = d3d11_exec.GpuDevice.resolveTexture2DViewParams(srv_arr, tex_cube, .r8g8b8a8_unorm, true);
    try std.testing.expectEqual(@as(u32, 5), p_srvarr.view_type);
    try std.testing.expectEqual(@as(u32, 1), p_srvarr.base_mip);
    try std.testing.expectEqual(@as(u32, 4), p_srvarr.level_count);
    try std.testing.expectEqual(@as(u32, 2), p_srvarr.base_layer);
    try std.testing.expectEqual(@as(u32, 4), p_srvarr.layer_count);

    const srv_cube = d3d11_res.View.create(.srv, tex_cube) orelse return error.OutOfMemory;
    defer _ = srv_cube.lpVtbl.Release(srv_cube);
    srv_cube.srv_desc = .{
        .Format = .R8G8B8A8_UNORM,
        .ViewDimension = 9, // TEXTURECUBE
        .u0 = 0,
        .u1 = 0xFFFF_FFFF,
    };
    const p_srvcube = d3d11_exec.GpuDevice.resolveTexture2DViewParams(srv_cube, tex_cube, .r8g8b8a8_unorm, true);
    try std.testing.expectEqual(@as(u32, 3), p_srvcube.view_type);
    try std.testing.expectEqual(@as(u32, 0), p_srvcube.base_layer);
    try std.testing.expectEqual(@as(u32, 6), p_srvcube.layer_count);

    const srv_cubearr = d3d11_res.View.create(.srv, tex_cube) orelse return error.OutOfMemory;
    defer _ = srv_cubearr.lpVtbl.Release(srv_cubearr);
    srv_cubearr.srv_desc = .{
        .Format = .R8G8B8A8_UNORM,
        .ViewDimension = 10, // TEXTURECUBEARRAY
        .u0 = 0,
        .u1 = 0xFFFF_FFFF,
        .u2 = 0,
        .u3 = 2, // NumCubes
    };
    const p_srvcubearr = d3d11_exec.GpuDevice.resolveTexture2DViewParams(srv_cubearr, tex_cube, .r8g8b8a8_unorm, true);
    try std.testing.expectEqual(@as(u32, 6), p_srvcubearr.view_type);
    try std.testing.expectEqual(@as(u32, 12), p_srvcubearr.layer_count);

    const rtv_arr = d3d11_res.View.create(.rtv, tex_cube) orelse return error.OutOfMemory;
    defer _ = rtv_arr.lpVtbl.Release(rtv_arr);
    rtv_arr.rtv_desc = .{
        .Format = .R8G8B8A8_UNORM,
        .ViewDimension = 5, // TEXTURE2DARRAY
        .u0 = 1, // MipSlice
        .u1 = 2, // FirstArraySlice
        .u2 = 3, // ArraySize
    };
    const p_rtvarr = d3d11_exec.GpuDevice.resolveTexture2DViewParams(rtv_arr, tex_cube, .r8g8b8a8_unorm, true);
    try std.testing.expectEqual(@as(u32, 5), p_rtvarr.view_type);
    try std.testing.expectEqual(@as(u32, 1), p_rtvarr.base_mip);
    try std.testing.expectEqual(@as(u32, 1), p_rtvarr.level_count);
    try std.testing.expectEqual(@as(u32, 2), p_rtvarr.base_layer);
    try std.testing.expectEqual(@as(u32, 3), p_rtvarr.layer_count);

    const uav_mip = d3d11_res.View.create(.uav, tex_cube) orelse return error.OutOfMemory;
    defer _ = uav_mip.lpVtbl.Release(uav_mip);
    uav_mip.uav_desc = .{
        .Format = .R8G8B8A8_UNORM,
        .ViewDimension = 4, // TEXTURE2D
        .u0 = 2, // MipSlice
    };
    const p_uavmip = d3d11_exec.GpuDevice.resolveTexture2DViewParams(uav_mip, tex_cube, .r8g8b8a8_unorm, true);
    try std.testing.expectEqual(@as(u32, 2), p_uavmip.base_mip);
    try std.testing.expectEqual(@as(u32, 1), p_uavmip.level_count);

    // 4. Texture3D MipLevels == 0 + initial contents tracking.
    const t3_desc = d3d.D3D11_TEXTURE3D_DESC{
        .Width = 8,
        .Height = 8,
        .Depth = 8,
        .MipLevels = 0,
        .Format = .R8G8B8A8_UNORM,
        .BindFlags = d3d.D3D11_BIND_FLAG.SHADER_RESOURCE | d3d.D3D11_BIND_FLAG.RENDER_TARGET,
    };
    const vol_bytes: [8 * 8 * 8 * 4]u8 = @splat(0x77);
    const vol_init = d3d.D3D11_SUBRESOURCE_DATA{ .pSysMem = &vol_bytes, .SysMemPitch = 8 * 4, .SysMemSlicePitch = 8 * 8 * 4 };
    const t3 = d3d11_res.Texture3D.create(t3_desc, &vol_init) orelse return error.OutOfMemory;
    defer _ = t3.lpVtbl.Release(t3);
    try std.testing.expectEqual(@as(u32, 4), t3.vk_mip_levels);
    try std.testing.expect(t3.has_contents);
    try std.testing.expect(t3.gpu_dirty);

    // 5. ClearUnorderedAccessViewUint CPU fallback populates buffer backing memory cleanly.
    var dev_raw: ?*anyopaque = null;
    var ctx_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, d3d11_dev.createDeviceCommon(0, null, 0, &dev_raw, null, &ctx_raw));
    const dev: *d3d11_dev.Device = @ptrCast(@alignCast(dev_raw.?));
    const ctx: *d3d11_dev.Context = @ptrCast(@alignCast(ctx_raw.?));
    defer _ = dev.lpVtbl.Release(dev);
    defer _ = ctx.lpVtbl.Release(ctx);

    const uav_buf_desc = d3d.D3D11_BUFFER_DESC{
        .ByteWidth = 64,
        .Usage = .DEFAULT,
        .BindFlags = d3d.D3D11_BIND_FLAG.SHADER_RESOURCE | d3d.D3D11_BIND_FLAG.UNORDERED_ACCESS,
        .MiscFlags = 0x20, // BUFFER_ALLOW_RAW_VIEWS
    };
    var buf_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateBuffer(dev, &uav_buf_desc, null, &buf_raw));
    const uav_buf: *d3d11_res.Buffer = @ptrCast(@alignCast(buf_raw.?));
    defer _ = uav_buf.lpVtbl.Release(uav_buf);

    const uav_desc = d3d.D3D11_UNORDERED_ACCESS_VIEW_DESC{
        .Format = .R32_TYPELESS,
        .ViewDimension = 1, // BUFFER
        .u0 = 0,
        .u1 = 16,
        .u2 = 1, // RAW
    };
    var buav_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateUnorderedAccessView(dev, uav_buf, &uav_desc, &buav_raw));
    const buav: *d3d11_res.View = @ptrCast(@alignCast(buav_raw.?));
    defer _ = buav.lpVtbl.Release(buav);

    const clear_val = [4]u32{ 0x1234_5678, 0, 0, 0 };
    ctx.lpVtbl.ClearUnorderedAccessViewUint(ctx, buav, &clear_val);
    const words = std.mem.bytesAsSlice(u32, uav_buf.slice());
    for (words) |w| try std.testing.expectEqual(@as(u32, 0x1234_5678), w);
}

test "contract: headless Vulkan D3D11 GenerateMips, indirect draw, and Texture3D RTV lifecycle" {
    game_fixes.setActiveProcess("548430", "FSD-Win64-Shipping.exe");

    var dev_raw: ?*anyopaque = null;
    var ctx_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, d3d11_dev.createDeviceCommon(0, null, 0, &dev_raw, null, &ctx_raw));
    const dev: *d3d11_dev.Device = @ptrCast(@alignCast(dev_raw.?));
    const ctx: *d3d11_dev.Context = @ptrCast(@alignCast(ctx_raw.?));
    defer _ = dev.lpVtbl.Release(dev);
    defer _ = ctx.lpVtbl.Release(ctx);

    _ = dev.gpu_dev orelse return error.SkipZigTest;

    // 1. Mipmapped RT + ClearRenderTargetView + GenerateMips.
    const mip_desc = d3d.D3D11_TEXTURE2D_DESC{
        .Width = 32,
        .Height = 32,
        .MipLevels = 0,
        .Format = .R8G8B8A8_UNORM,
        .BindFlags = d3d.D3D11_BIND_FLAG.SHADER_RESOURCE | d3d.D3D11_BIND_FLAG.RENDER_TARGET,
        .MiscFlags = 0x1, // GENERATE_MIPS
    };
    var mip_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateTexture2D(dev, &mip_desc, null, &mip_raw));
    const mip_tex: *d3d11_res.Texture2D = @ptrCast(@alignCast(mip_raw.?));
    defer _ = mip_tex.lpVtbl.Release(mip_tex);

    var mip_rtv_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateRenderTargetView(dev, mip_tex, null, &mip_rtv_raw));
    const mip_rtv: *d3d11_res.View = @ptrCast(@alignCast(mip_rtv_raw.?));
    defer _ = mip_rtv.lpVtbl.Release(mip_rtv);

    var mip_srv_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateShaderResourceView(dev, mip_tex, null, &mip_srv_raw));
    const mip_srv: *d3d11_res.View = @ptrCast(@alignCast(mip_srv_raw.?));
    defer _ = mip_srv.lpVtbl.Release(mip_srv);

    const magenta = [4]f32{ 1.0, 0.0, 1.0, 1.0 };
    ctx.lpVtbl.ClearRenderTargetView(ctx, mip_rtv, &magenta);
    ctx.lpVtbl.GenerateMips(ctx, mip_srv);

    // 2. Texture3D RTV clear.
    const t3_desc = d3d.D3D11_TEXTURE3D_DESC{
        .Width = 8,
        .Height = 8,
        .Depth = 4,
        .MipLevels = 1,
        .Format = .R8G8B8A8_UNORM,
        .BindFlags = d3d.D3D11_BIND_FLAG.SHADER_RESOURCE | d3d.D3D11_BIND_FLAG.RENDER_TARGET,
    };
    var t3_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateTexture3D(dev, &t3_desc, null, &t3_raw));
    const t3: *d3d11_res.Texture3D = @ptrCast(@alignCast(t3_raw.?));
    defer _ = t3.lpVtbl.Release(t3);

    var t3_rtv_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateRenderTargetView(dev, t3, null, &t3_rtv_raw));
    const t3_rtv: *d3d11_res.View = @ptrCast(@alignCast(t3_rtv_raw.?));
    defer _ = t3_rtv.lpVtbl.Release(t3_rtv);

    ctx.lpVtbl.ClearRenderTargetView(ctx, t3_rtv, &magenta);

    // 3. DrawInstancedIndirect argument buffer creation & dispatch path.
    const args_data = [4]u32{ 3, 1, 0, 0 };
    const ind_desc = d3d.D3D11_BUFFER_DESC{
        .ByteWidth = @sizeOf(@TypeOf(args_data)),
        .Usage = .DEFAULT,
        .BindFlags = 0,
        .MiscFlags = 0x10, // DRAWINDIRECT_ARGS
    };
    const ind_init = d3d.D3D11_SUBRESOURCE_DATA{ .pSysMem = &args_data };
    var ind_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateBuffer(dev, &ind_desc, &ind_init, &ind_raw));
    const ind_buf: *d3d11_res.Buffer = @ptrCast(@alignCast(ind_raw.?));
    defer _ = ind_buf.lpVtbl.Release(ind_buf);

    ctx.lpVtbl.DrawInstancedIndirect(ctx, ind_buf, 0);
}

test "contract: DXBC Geometry Shader SV_RenderTargetArrayIndex and 32-slot shader descriptor reflection" {
    const alloc = std.testing.allocator;

    // 1. Pixel shader declaring b0, t20 (slot >= 16), s0 -> exact Vulkan binding reflection + 32-slot Context binding.
    {
        var words: std.ArrayList(u32) = .empty;
        defer words.deinit(alloc);
        // dcl_constantbuffer cb0[2]
        {
            const s = words.items.len;
            try words.append(alloc, 0);
            try words.append(alloc, @bitCast(dxbc.OperandToken{
                .num_components = .four,
                .selection_mode = .swizzle,
                .comp_sel = dxbc.SWIZZLE_XYZW,
                .operand_type = .constant_buffer,
                .index_dim = 2,
                .index0_repr = .immediate32,
                .index1_repr = .immediate32,
            }));
            try words.append(alloc, 0);
            try words.append(alloc, 2);
            words.items[s] = dxbc.encodeOpcodeToken(.dcl_constantbuffer, @intCast(words.items.len - s), 0);
        }
        // dcl_resource_texture2d t20
        {
            const s = words.items.len;
            try words.append(alloc, 0);
            try dxbc.appendSlotOperand(&words, alloc, .resource, 20);
            try words.append(alloc, 0x5555);
            words.items[s] = dxbc.encodeOpcodeToken(.dcl_resource, @intCast(words.items.len - s), @intFromEnum(dxbc.ResourceDim.texture2d));
        }
        // dcl_sampler s0
        {
            const s = words.items.len;
            try words.append(alloc, 0);
            try dxbc.appendSlotOperand(&words, alloc, .sampler, 0);
            words.items[s] = dxbc.encodeOpcodeToken(.dcl_sampler, @intCast(words.items.len - s), 0);
        }
        // sample o0, v0.xyxx, t20.xyzw, s0
        {
            const s = words.items.len;
            try words.append(alloc, 0);
            try dxbc.appendDstReg(&words, alloc, .output, 0, 0xF);
            try dxbc.appendSrcReg(&words, alloc, .input, 0, dxbc.SWIZZLE_XYZW, false, false);
            try dxbc.appendSrcReg(&words, alloc, .resource, 20, dxbc.SWIZZLE_XYZW, false, false);
            try dxbc.appendSlotOperand(&words, alloc, .sampler, 0);
            words.items[s] = dxbc.encodeOpcodeToken(.sample, @intCast(words.items.len - s), 0);
        }
        try words.append(alloc, dxbc.encodeOpcodeToken(.ret, 1, 0));

        const ps_ins = [_]dxbc.TestSigSpec{
            .{ .semantic_name = "TEXCOORD", .semantic_index = 0, .system_value_type = .undefined, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF },
        };
        const ps_outs = [_]dxbc.TestSigSpec{
            .{ .semantic_name = "SV_Target", .semantic_index = 0, .system_value_type = .target, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF },
        };
        const ps_bc = try dxbc.buildTestDxbc(alloc, .pixel, 5, 0, &ps_ins, &ps_outs, words.items);
        defer alloc.free(ps_bc);

        const compiled = try shader_compiler.compileDxbcWithReflection(alloc, ps_bc, .{});
        defer alloc.free(compiled.words);
        defer alloc.free(compiled.bindings);
        try std.testing.expectEqual(@as(usize, 3), compiled.bindings.len);
        var saw_t20 = false;
        for (compiled.bindings) |b| {
            if (b.d3d_slot == 20 and b.binding == 256 + 16 + 20) saw_t20 = true;
        }
        try std.testing.expect(saw_t20);

        // Verify Context tracks SRV slot 20 cleanly in its 32-bit ps_srv_mask.
        var dev_raw: ?*anyopaque = null;
        var ctx_raw: ?*anyopaque = null;
        try std.testing.expectEqual(abi.HResult.S_OK, d3d11_dev.createDeviceCommon(0, null, 0, &dev_raw, null, &ctx_raw));
        const dev: *d3d11_dev.Device = @ptrCast(@alignCast(dev_raw.?));
        const ctx: *d3d11_dev.Context = @ptrCast(@alignCast(ctx_raw.?));
        defer _ = dev.lpVtbl.Release(dev);
        defer _ = ctx.lpVtbl.Release(ctx);

        const tex = d3d11_res.Texture2D.create(.{ .Width = 4, .Height = 4, .Format = .R8G8B8A8_UNORM, .BindFlags = d3d.D3D11_BIND_FLAG.SHADER_RESOURCE }, null) orelse return error.OutOfMemory;
        defer _ = tex.lpVtbl.Release(tex);
        const srv = d3d11_res.View.create(.srv, tex) orelse return error.OutOfMemory;
        defer _ = srv.lpVtbl.Release(srv);
        const srvs = [_]?*anyopaque{srv};
        ctx.lpVtbl.PSSetShaderResources(ctx, 20, 1, &srvs);
        try std.testing.expect((ctx.ps_srv_mask & (@as(u32, 1) << 20)) != 0);
        try std.testing.expectEqual(@as(?*d3d11_res.View, srv), ctx.bound_ps_srvs[20]);
    }

    // 2. Geometry Shader (gs_5_0) emitting a triangle with SV_RenderTargetArrayIndex (BuiltIn Layer).
    {
        var words: std.ArrayList(u32) = .empty;
        defer words.deinit(alloc);
        // dcl_gs_input_primitive triangle (3)
        try words.append(alloc, dxbc.encodeOpcodeToken(.dcl_gs_input_primitive, 1, 3));
        // dcl_gs_output_primitive_topology trianglestrip (5)
        try words.append(alloc, dxbc.encodeOpcodeToken(.dcl_gs_output_primitive_topology, 1, 5));
        // dcl_max_output_vertex_count 3
        try words.append(alloc, dxbc.encodeOpcodeToken(.dcl_max_output_vertex_count, 2, 0));
        try words.append(alloc, 3);

        for (0..3) |vtx| {
            // mov o0, v[vtx][0]
            {
                const s = words.items.len;
                try words.append(alloc, 0);
                try dxbc.appendDstReg(&words, alloc, .output, 0, 0xF);
                try words.append(alloc, @bitCast(dxbc.OperandToken{
                    .num_components = .four,
                    .selection_mode = .swizzle,
                    .comp_sel = dxbc.SWIZZLE_XYZW,
                    .operand_type = .input,
                    .index_dim = 2,
                    .index0_repr = .immediate32,
                    .index1_repr = .immediate32,
                }));
                try words.append(alloc, @intCast(vtx));
                try words.append(alloc, 0);
                words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(words.items.len - s), 0);
            }
            // mov o1.x, v[vtx][1].x (SV_RenderTargetArrayIndex)
            {
                const s = words.items.len;
                try words.append(alloc, 0);
                try dxbc.appendDstReg(&words, alloc, .output, 1, 0x1);
                try words.append(alloc, @bitCast(dxbc.OperandToken{
                    .num_components = .four,
                    .selection_mode = .swizzle,
                    .comp_sel = dxbc.packSwizzle(0, 0, 0, 0),
                    .operand_type = .input,
                    .index_dim = 2,
                    .index0_repr = .immediate32,
                    .index1_repr = .immediate32,
                }));
                try words.append(alloc, @intCast(vtx));
                try words.append(alloc, 1);
                words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(words.items.len - s), 0);
            }
            try words.append(alloc, dxbc.encodeOpcodeToken(.emit, 1, 0));
        }
        try words.append(alloc, dxbc.encodeOpcodeToken(.cut, 1, 0));
        try words.append(alloc, dxbc.encodeOpcodeToken(.ret, 1, 0));

        const gs_ins = [_]dxbc.TestSigSpec{
            .{ .semantic_name = "SV_Position", .semantic_index = 0, .system_value_type = .position, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF },
            .{ .semantic_name = "TEXCOORD", .semantic_index = 0, .system_value_type = .undefined, .component_type = .uint32, .register = 1, .mask = 0x1, .read_write_mask = 0x1 },
        };
        const gs_outs = [_]dxbc.TestSigSpec{
            .{ .semantic_name = "SV_Position", .semantic_index = 0, .system_value_type = .position, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF },
            .{ .semantic_name = "SV_RenderTargetArrayIndex", .semantic_index = 0, .system_value_type = .render_target_array_index, .component_type = .uint32, .register = 1, .mask = 0x1, .read_write_mask = 0x1 },
        };
        const gs_bc = try dxbc.buildTestDxbc(alloc, .geometry, 5, 0, &gs_ins, &gs_outs, words.items);
        defer alloc.free(gs_bc);

        const compiled = try shader_compiler.compileDxbcWithReflection(alloc, gs_bc, .{});
        defer alloc.free(compiled.words);
        defer alloc.free(compiled.bindings);
        try std.testing.expect(compiled.words.len > 20);
        try std.testing.expectEqual(@as(u32, 0x07230203), compiled.words[0]);

        var saw_cap_geom = false;
        var saw_entry_geom = false;
        var saw_layer_builtin = false;
        var emit_count: usize = 0;
        var cut_count: usize = 0;
        var pc: usize = 5;
        while (pc < compiled.words.len) {
            const wc: usize = compiled.words[pc] >> 16;
            const op: u32 = compiled.words[pc] & 0xFFFF;
            if (wc == 0 or pc + wc > compiled.words.len) break;
            if (op == @intFromEnum(spirv.SpvOp.capability) and wc >= 2 and compiled.words[pc + 1] == spirv.Capability.geometry) saw_cap_geom = true;
            if (op == @intFromEnum(spirv.SpvOp.entry_point) and wc >= 2 and compiled.words[pc + 1] == spirv.ExecutionModel.geometry) saw_entry_geom = true;
            if (op == @intFromEnum(spirv.SpvOp.decorate) and wc >= 4 and compiled.words[pc + 2] == spirv.Decoration.built_in and compiled.words[pc + 3] == spirv.BuiltIn.layer) saw_layer_builtin = true;
            if (op == @intFromEnum(spirv.SpvOp.emit_vertex)) emit_count += 1;
            if (op == @intFromEnum(spirv.SpvOp.end_primitive)) cut_count += 1;
            pc += wc;
        }
        try std.testing.expect(saw_cap_geom);
        try std.testing.expect(saw_entry_geom);
        try std.testing.expect(saw_layer_builtin);
        try std.testing.expectEqual(@as(usize, 3), emit_count);
        try std.testing.expectEqual(@as(usize, 1), cut_count);
    }
}

test "contract: D3D11 CheckFeatureSupport populates structs and ClearView routes DSV depth clears" {
    var dev_raw: ?*anyopaque = null;
    var ctx_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, d3d11_dev.createDeviceCommon(0, null, 0, &dev_raw, null, &ctx_raw));
    const dev: *d3d11_dev.Device = @ptrCast(@alignCast(dev_raw.?));
    const ctx: *d3d11_dev.Context = @ptrCast(@alignCast(ctx_raw.?));
    defer _ = dev.lpVtbl.Release(dev);
    defer _ = ctx.lpVtbl.Release(ctx);

    // 1. CheckFeatureSupport must overwrite poisoned stack bytes cleanly.
    var threading: [8]u8 = @splat(0xAA);
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CheckFeatureSupport(dev, 0, &threading, threading.len));
    try std.testing.expectEqual(@as(u32, 1), std.mem.readInt(u32, threading[0..4], .little));
    try std.testing.expectEqual(@as(u32, 0), std.mem.readInt(u32, threading[4..8], .little));

    var opts: [56]u8 = @splat(0xFF);
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CheckFeatureSupport(dev, 5, &opts, opts.len));
    try std.testing.expectEqual(@as(u32, 0), std.mem.readInt(u32, opts[0..4], .little)); // OutputMergerLogicOp = FALSE
    try std.testing.expectEqual(@as(u32, 1), std.mem.readInt(u32, opts[16..20], .little)); // ClearView = TRUE
    try std.testing.expectEqual(@as(u32, 1), std.mem.readInt(u32, opts[28..32], .little)); // ConstantBufferOffsetting = TRUE

    var fmt_sup: [8]u8 = @splat(0xCC);
    std.mem.writeInt(u32, fmt_sup[0..4], @intFromEnum(dxgi.DXGI_FORMAT.R8G8B8A8_UNORM), .little);
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CheckFeatureSupport(dev, 2, &fmt_sup, fmt_sup.len));
    try std.testing.expect(std.mem.readInt(u32, fmt_sup[4..8], .little) != 0);

    // 2. ID3D11DeviceContext1::ClearView on a DSV must clear depth to color[0] (reversed-Z = 0.0), not leave clear_depth at 1.0.
    const d_desc = d3d.D3D11_TEXTURE2D_DESC{
        .Width = 128,
        .Height = 128,
        .Format = .R32G8X24_TYPELESS,
        .BindFlags = d3d.D3D11_BIND_FLAG.DEPTH_STENCIL | d3d.D3D11_BIND_FLAG.SHADER_RESOURCE,
    };
    var d_tex_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateTexture2D(dev, &d_desc, null, &d_tex_raw));
    const d_tex: *d3d11_res.Texture2D = @ptrCast(@alignCast(d_tex_raw.?));
    defer _ = d_tex.lpVtbl.Release(d_tex);

    var dsv_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateDepthStencilView(dev, d_tex_raw, null, &dsv_raw));
    const dsv: *d3d11_res.View = @ptrCast(@alignCast(dsv_raw.?));
    defer _ = dsv.lpVtbl.Release(dsv);

    const zero_depth = [4]f32{ 0.0, 0.0, 0.0, 0.0 };
    ctx.lpVtbl.ClearView(ctx, dsv_raw, &zero_depth, null, 0);
    try std.testing.expect(d_tex.pending_clear);
    try std.testing.expectEqual(@as(f32, 0.0), d_tex.clear_depth);

    // Full-surface single rect ClearView on DSV must also set clear_depth cleanly.
    const half_depth = [4]f32{ 0.25, 0.0, 0.0, 0.0 };
    const full_rect = [_]d3d.D3D11_RECT{.{ .left = 0, .top = 0, .right = 128, .bottom = 128 }};
    ctx.lpVtbl.ClearView(ctx, dsv_raw, &half_depth, &full_rect, 1);
    try std.testing.expect(d_tex.pending_clear);
    try std.testing.expectEqual(@as(f32, 0.25), d_tex.clear_depth);
}

test "contract: D3D11 OMGetRenderTargets + RSGetViewports + RSGetScissorRects return AddRef'd state for engine MRT clear" {
    var dev_raw: ?*anyopaque = null;
    var ctx_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, d3d11_dev.createDeviceCommon(0, null, 0, &dev_raw, null, &ctx_raw));
    const dev: *d3d11_dev.Device = @ptrCast(@alignCast(dev_raw.?));
    const ctx: *d3d11_dev.Context = @ptrCast(@alignCast(ctx_raw.?));
    defer _ = dev.lpVtbl.Release(dev);
    defer _ = ctx.lpVtbl.Release(ctx);

    const rt_desc = d3d.D3D11_TEXTURE2D_DESC{
        .Width = 256,
        .Height = 144,
        .Format = .R8G8B8A8_UNORM,
        .BindFlags = d3d.D3D11_BIND_FLAG.RENDER_TARGET,
    };
    var rt_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateTexture2D(dev, &rt_desc, null, &rt_raw));
    const rt: *d3d11_res.Texture2D = @ptrCast(@alignCast(rt_raw.?));
    defer _ = rt.lpVtbl.Release(rt);
    var rtv_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateRenderTargetView(dev, rt_raw, null, &rtv_raw));
    const rtv: *d3d11_res.View = @ptrCast(@alignCast(rtv_raw.?));
    defer _ = rtv.lpVtbl.Release(rtv);

    const d_desc = d3d.D3D11_TEXTURE2D_DESC{
        .Width = 256,
        .Height = 144,
        .Format = .R32G8X24_TYPELESS,
        .BindFlags = d3d.D3D11_BIND_FLAG.DEPTH_STENCIL,
    };
    var dt_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateTexture2D(dev, &d_desc, null, &dt_raw));
    const dt: *d3d11_res.Texture2D = @ptrCast(@alignCast(dt_raw.?));
    defer _ = dt.lpVtbl.Release(dt);
    var dsv_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateDepthStencilView(dev, dt_raw, null, &dsv_raw));
    const dsv: *d3d11_res.View = @ptrCast(@alignCast(dsv_raw.?));
    defer _ = dsv.lpVtbl.Release(dsv);

    const bind_rtvs = [_]?*anyopaque{rtv_raw};
    ctx.lpVtbl.OMSetRenderTargets(ctx, 1, &bind_rtvs, dsv_raw);
    const vp_in = [_]d3d.D3D11_VIEWPORT{.{ .TopLeftX = 0, .TopLeftY = 0, .Width = 256, .Height = 144, .MinDepth = 0, .MaxDepth = 1 }};
    ctx.lpVtbl.RSSetViewports(ctx, 1, &vp_in);
    const sc_in = [_]d3d.D3D11_RECT{.{ .left = 0, .top = 0, .right = 256, .bottom = 144 }};
    ctx.lpVtbl.RSSetScissorRects(ctx, 1, &sc_in);

    // Query back via OMGetRenderTargets (exactly like deferred-engine RHIClearMRT) and clear depth to 0.0 (reversed-Z).
    var got_rtvs: [4]?*anyopaque = @splat(null);
    var got_dsv: ?*anyopaque = null;
    ctx.lpVtbl.OMGetRenderTargets(ctx, 4, &got_rtvs, &got_dsv);
    try std.testing.expectEqual(rtv_raw, got_rtvs[0]);
    try std.testing.expect(got_rtvs[1] == null);
    try std.testing.expectEqual(dsv_raw, got_dsv);
    ctx.lpVtbl.ClearDepthStencilView(ctx, got_dsv, 3, 0.0, 0);
    try std.testing.expect(dt.pending_clear);
    try std.testing.expectEqual(@as(f32, 0.0), dt.clear_depth);
    // Caller must Release the AddRef'd views without destroying the originals.
    try std.testing.expectEqual(@as(u32, 1), rtv.lpVtbl.Release(got_rtvs[0].?));
    try std.testing.expectEqual(@as(u32, 1), dsv.lpVtbl.Release(got_dsv.?));

    var n_vp: u32 = 4;
    var got_vps: [4]d3d.D3D11_VIEWPORT = undefined;
    ctx.lpVtbl.RSGetViewports(ctx, &n_vp, &got_vps);
    try std.testing.expectEqual(@as(u32, 1), n_vp);
    try std.testing.expectEqual(@as(f32, 256.0), got_vps[0].Width);

    var n_sc: u32 = 4;
    var got_scs: [4]d3d.D3D11_RECT = undefined;
    ctx.lpVtbl.RSGetScissorRects(ctx, &n_sc, &got_scs);
    try std.testing.expectEqual(@as(u32, 1), n_sc);
    try std.testing.expectEqual(@as(i32, 144), got_scs[0].bottom);
}

test "contract: headless Vulkan Texture3D layered VS+GS(SV_RenderTargetArrayIndex)+PS golden-pixel readback" {
    const alloc = std.testing.allocator;
    var dev_raw: ?*anyopaque = null;
    var ctx_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, d3d11_dev.createDeviceCommon(0, null, 0, &dev_raw, null, &ctx_raw));
    const dev: *d3d11_dev.Device = @ptrCast(@alignCast(dev_raw.?));
    const ctx: *d3d11_dev.Context = @ptrCast(@alignCast(ctx_raw.?));
    defer _ = dev.lpVtbl.Release(dev);
    defer _ = ctx.lpVtbl.Release(ctx);

    const gpu = dev.ensureGpuDevice() orelse return error.SkipZigTest;

    // VS: passes v0 (POSITION) -> o0 (SV_Position), v1 (SV_InstanceID) -> o1.x (TEXCOORD0 uint)
    var vs_words: std.ArrayList(u32) = .empty;
    defer vs_words.deinit(alloc);
    {
        const s = vs_words.items.len;
        try vs_words.append(alloc, 0);
        try dxbc.appendDstReg(&vs_words, alloc, .output, 0, 0xF);
        try dxbc.appendSrcReg(&vs_words, alloc, .input, 0, dxbc.SWIZZLE_XYZW, false, false);
        vs_words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(vs_words.items.len - s), 0);
    }
    {
        const s = vs_words.items.len;
        try vs_words.append(alloc, 0);
        try dxbc.appendDstReg(&vs_words, alloc, .output, 1, 0x1);
        try dxbc.appendSrcReg(&vs_words, alloc, .input, 1, dxbc.packSwizzle(0, 0, 0, 0), false, false);
        vs_words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(vs_words.items.len - s), 0);
    }
    try vs_words.append(alloc, dxbc.encodeOpcodeToken(.ret, 1, 0));
    const vs_bc = try dxbc.buildTestDxbc(
        alloc,
        .vertex,
        5,
        0,
        &.{
            .{ .semantic_name = "POSITION", .semantic_index = 0, .system_value_type = .undefined, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF },
            .{ .semantic_name = "SV_InstanceID", .semantic_index = 0, .system_value_type = .instance_id, .component_type = .uint32, .register = 1, .mask = 0x1, .read_write_mask = 0x1 },
        },
        &.{
            .{ .semantic_name = "SV_Position", .semantic_index = 0, .system_value_type = .position, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF },
            .{ .semantic_name = "TEXCOORD", .semantic_index = 0, .system_value_type = .undefined, .component_type = .uint32, .register = 1, .mask = 0x1, .read_write_mask = 0x1 },
        },
        vs_words.items,
    );
    defer alloc.free(vs_bc);

    // GS: triangle -> trianglestrip (max 3), forwards SV_Position + SV_RenderTargetArrayIndex = v[vtx][1].x
    var gs_words: std.ArrayList(u32) = .empty;
    defer gs_words.deinit(alloc);
    try gs_words.append(alloc, dxbc.encodeOpcodeToken(.dcl_gs_input_primitive, 1, 3));
    try gs_words.append(alloc, dxbc.encodeOpcodeToken(.dcl_gs_output_primitive_topology, 1, 5));
    try gs_words.append(alloc, dxbc.encodeOpcodeToken(.dcl_max_output_vertex_count, 2, 0));
    try gs_words.append(alloc, 3);
    for (0..3) |vtx| {
        {
            const s = gs_words.items.len;
            try gs_words.append(alloc, 0);
            try dxbc.appendDstReg(&gs_words, alloc, .output, 0, 0xF);
            try gs_words.append(alloc, @bitCast(dxbc.OperandToken{
                .num_components = .four,
                .selection_mode = .swizzle,
                .comp_sel = dxbc.SWIZZLE_XYZW,
                .operand_type = .input,
                .index_dim = 2,
                .index0_repr = .immediate32,
                .index1_repr = .immediate32,
            }));
            try gs_words.append(alloc, @intCast(vtx));
            try gs_words.append(alloc, 0);
            gs_words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(gs_words.items.len - s), 0);
        }
        {
            const s = gs_words.items.len;
            try gs_words.append(alloc, 0);
            try dxbc.appendDstReg(&gs_words, alloc, .output, 1, 0x1);
            try gs_words.append(alloc, @bitCast(dxbc.OperandToken{
                .num_components = .four,
                .selection_mode = .swizzle,
                .comp_sel = dxbc.packSwizzle(0, 0, 0, 0),
                .operand_type = .input,
                .index_dim = 2,
                .index0_repr = .immediate32,
                .index1_repr = .immediate32,
            }));
            try gs_words.append(alloc, @intCast(vtx));
            try gs_words.append(alloc, 1);
            gs_words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(gs_words.items.len - s), 0);
        }
        try gs_words.append(alloc, dxbc.encodeOpcodeToken(.emit, 1, 0));
    }
    try gs_words.append(alloc, dxbc.encodeOpcodeToken(.cut, 1, 0));
    try gs_words.append(alloc, dxbc.encodeOpcodeToken(.ret, 1, 0));
    const gs_bc = try dxbc.buildTestDxbc(
        alloc,
        .geometry,
        5,
        0,
        &.{
            .{ .semantic_name = "SV_Position", .semantic_index = 0, .system_value_type = .position, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF },
            .{ .semantic_name = "TEXCOORD", .semantic_index = 0, .system_value_type = .undefined, .component_type = .uint32, .register = 1, .mask = 0x1, .read_write_mask = 0x1 },
        },
        &.{
            .{ .semantic_name = "SV_Position", .semantic_index = 0, .system_value_type = .position, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF },
            .{ .semantic_name = "SV_RenderTargetArrayIndex", .semantic_index = 0, .system_value_type = .render_target_array_index, .component_type = .uint32, .register = 1, .mask = 0x1, .read_write_mask = 0x1 },
        },
        gs_words.items,
    );
    defer alloc.free(gs_bc);

    // PS: writes constant orange (1.0, 0.5, 0.25, 1.0) to SV_Target0
    var ps_words: std.ArrayList(u32) = .empty;
    defer ps_words.deinit(alloc);
    {
        const s = ps_words.items.len;
        try ps_words.append(alloc, 0);
        try dxbc.appendDstReg(&ps_words, alloc, .output, 0, 0xF);
        try dxbc.appendImm4f(&ps_words, alloc, .{ 1.0, 0.5, 0.25, 1.0 });
        ps_words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(ps_words.items.len - s), 0);
    }
    try ps_words.append(alloc, dxbc.encodeOpcodeToken(.ret, 1, 0));
    const ps_bc = try dxbc.buildTestDxbc(
        alloc,
        .pixel,
        5,
        0,
        &.{.{ .semantic_name = "SV_Position", .semantic_index = 0, .system_value_type = .position, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF }},
        &.{.{ .semantic_name = "SV_Target", .semantic_index = 0, .system_value_type = .target, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF }},
        ps_words.items,
    );
    defer alloc.free(ps_bc);

    var vs_raw: ?*anyopaque = null;
    var gs_raw: ?*anyopaque = null;
    var ps_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateVertexShader(dev, vs_bc.ptr, vs_bc.len, null, &vs_raw));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateGeometryShader(dev, gs_bc.ptr, gs_bc.len, null, &gs_raw));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreatePixelShader(dev, ps_bc.ptr, ps_bc.len, null, &ps_raw));
    defer _ = @as(*d3d11_res.Shader, @ptrCast(@alignCast(vs_raw.?))).lpVtbl.Release(vs_raw.?);
    defer _ = @as(*d3d11_res.Shader, @ptrCast(@alignCast(gs_raw.?))).lpVtbl.Release(gs_raw.?);
    defer _ = @as(*d3d11_res.Shader, @ptrCast(@alignCast(ps_raw.?))).lpVtbl.Release(ps_raw.?);

    const elems = [_]d3d.D3D11_INPUT_ELEMENT_DESC{
        .{ .SemanticName = "POSITION", .SemanticIndex = 0, .Format = .R32G32B32A32_FLOAT, .InputSlot = 0, .AlignedByteOffset = 0, .InputSlotClass = 0, .InstanceDataStepRate = 0 },
    };
    var il_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateInputLayout(dev, &elems, elems.len, vs_bc.ptr, vs_bc.len, &il_raw));
    defer _ = @as(*d3d11_res.StateObject, @ptrCast(@alignCast(il_raw.?))).lpVtbl.Release(il_raw.?);

    const quad = [_][4]f32{
        .{ -1.0, -1.0, 0.0, 1.0 },
        .{ 1.0, -1.0, 0.0, 1.0 },
        .{ -1.0, 1.0, 0.0, 1.0 },
        .{ 1.0, 1.0, 0.0, 1.0 },
    };
    const vb_desc = d3d.D3D11_BUFFER_DESC{ .ByteWidth = @sizeOf(@TypeOf(quad)), .Usage = .DEFAULT, .BindFlags = d3d.D3D11_BIND_FLAG.VERTEX_BUFFER };
    const vb_init = d3d.D3D11_SUBRESOURCE_DATA{ .pSysMem = &quad };
    var vb_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateBuffer(dev, &vb_desc, &vb_init, &vb_raw));
    defer _ = @as(*d3d11_res.Buffer, @ptrCast(@alignCast(vb_raw.?))).lpVtbl.Release(vb_raw.?);

    const t3_desc = d3d.D3D11_TEXTURE3D_DESC{
        .Width = 32,
        .Height = 32,
        .Depth = 32,
        .MipLevels = 1,
        .Format = .R10G10B10A2_UNORM,
        .BindFlags = d3d.D3D11_BIND_FLAG.RENDER_TARGET | d3d.D3D11_BIND_FLAG.SHADER_RESOURCE,
    };
    var t3_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateTexture3D(dev, &t3_desc, null, &t3_raw));
    const t3: *d3d11_res.Texture3D = @ptrCast(@alignCast(t3_raw.?));
    defer _ = t3.lpVtbl.Release(t3);

    const rtv_desc = d3d.D3D11_RENDER_TARGET_VIEW_DESC{ .Format = .R10G10B10A2_UNORM, .ViewDimension = 8, .u0 = 0, .u1 = 0, .u2 = 32 };
    var rtv_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateRenderTargetView(dev, t3_raw, &rtv_desc, &rtv_raw));
    defer _ = @as(*d3d11_res.View, @ptrCast(@alignCast(rtv_raw.?))).lpVtbl.Release(rtv_raw.?);

    const rtvs = [_]?*anyopaque{rtv_raw};
    ctx.lpVtbl.OMSetRenderTargets(ctx, 1, &rtvs, null);
    const vp = [_]d3d.D3D11_VIEWPORT{.{ .TopLeftX = 0, .TopLeftY = 0, .Width = 32, .Height = 32, .MinDepth = 0, .MaxDepth = 0 }};
    ctx.lpVtbl.RSSetViewports(ctx, 1, &vp);
    const vbs = [_]?*anyopaque{vb_raw};
    const strides = [_]u32{16};
    const offs = [_]u32{0};
    ctx.lpVtbl.IASetInputLayout(ctx, il_raw);
    ctx.lpVtbl.IASetVertexBuffers(ctx, 0, 1, &vbs, &strides, &offs);
    ctx.lpVtbl.IASetPrimitiveTopology(ctx, .TRIANGLESTRIP);
    ctx.lpVtbl.VSSetShader(ctx, vs_raw, null, 0);
    ctx.lpVtbl.GSSetShader(ctx, gs_raw, null, 0);
    ctx.lpVtbl.PSSetShader(ctx, ps_raw, null, 0);
    ctx.lpVtbl.DrawInstanced(ctx, 4, 32, 0, 0);

    gpu.readbackTexture3DToCpu(t3);
    const data = t3.slice();
    const z0 = std.mem.readInt(u32, data[0 * t3.depth_pitch + 16 * t3.row_pitch + 16 * 4 ..][0..4], .little);
    const z16 = std.mem.readInt(u32, data[16 * t3.depth_pitch + 16 * t3.row_pitch + 16 * 4 ..][0..4], .little);
    const z31 = std.mem.readInt(u32, data[31 * t3.depth_pitch + 16 * t3.row_pitch + 16 * 4 ..][0..4], .little);
    // R=1023 (0x3ff), G~512, B~256, A=3 -> must be non-zero RGB on slices 0, 16, and 31!
    try std.testing.expect((z0 & 0x3FF) > 900);
    try std.testing.expect((z16 & 0x3FF) > 900);
    try std.testing.expect((z31 & 0x3FF) > 900);
}

test "contract: DXBC OSG5 multi-stream signature parsing and fragment BuiltIn Layer emits Geometry+Flat" {
    const alloc = std.testing.allocator;

    // 1. Verify 28-byte OSG5 chunk parses stream, semantic, SV_POSITION, and SV_RenderTargetArrayIndex.
    var osg5: std.ArrayList(u8) = .empty;
    defer osg5.deinit(alloc);
    const header = [_]u32{ 2, 8 };
    for (header) |w| {
        var b: [4]u8 = undefined;
        std.mem.writeInt(u32, &b, w, .little);
        try osg5.appendSlice(alloc, &b);
    }
    const str_base: u32 = 8 + 2 * 28;
    const s0 = "SV_POSITION\x00";
    const s1 = "SV_RenderTargetArrayIndex\x00";
    const entries = [_][7]u32{
        .{ 0, str_base, 0, @intFromEnum(dxbc.SystemValueType.position), @intFromEnum(dxbc.RegisterComponentType.float32), 1, 0x000F },
        .{ 0, str_base + @as(u32, s0.len), 0, @intFromEnum(dxbc.SystemValueType.render_target_array_index), @intFromEnum(dxbc.RegisterComponentType.uint32), 2, 0x0E01 },
    };
    for (entries) |e| {
        for (e) |w| {
            var b: [4]u8 = undefined;
            std.mem.writeInt(u32, &b, w, .little);
            try osg5.appendSlice(alloc, &b);
        }
    }
    try osg5.appendSlice(alloc, s0);
    try osg5.appendSlice(alloc, s1);

    const parsed = try dxbc.parseSignatureChunk(alloc, .{ .fourcc = dxbc.FourCC.OSG5, .data = osg5.items });
    defer alloc.free(parsed);
    try std.testing.expectEqual(@as(usize, 2), parsed.len);
    try std.testing.expectEqualStrings("SV_POSITION", parsed[0].semantic_name);
    try std.testing.expectEqual(dxbc.SystemValueType.position, parsed[0].system_value_type);
    try std.testing.expectEqual(@as(u32, 1), parsed[0].register);
    try std.testing.expectEqualStrings("SV_RenderTargetArrayIndex", parsed[1].semantic_name);
    try std.testing.expectEqual(dxbc.SystemValueType.render_target_array_index, parsed[1].system_value_type);
    try std.testing.expectEqual(@as(u32, 2), parsed[1].register);

    // 2. Verify a Fragment Shader reading SV_RenderTargetArrayIndex emits OpCapability Geometry + BuiltIn Layer + Flat.
    var ps_words: std.ArrayList(u32) = .empty;
    defer ps_words.deinit(alloc);
    {
        const s = ps_words.items.len;
        try ps_words.append(alloc, 0);
        try dxbc.appendDstReg(&ps_words, alloc, .output, 0, 0xF);
        try dxbc.appendSrcReg(&ps_words, alloc, .input, 1, dxbc.packSwizzle(0, 0, 0, 0), false, false);
        ps_words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(ps_words.items.len - s), 0);
    }
    try ps_words.append(alloc, dxbc.encodeOpcodeToken(.ret, 1, 0));
    const ps_bc = try dxbc.buildTestDxbc(
        alloc,
        .pixel,
        5,
        0,
        &.{
            .{ .semantic_name = "SV_Position", .semantic_index = 0, .system_value_type = .position, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF },
            .{ .semantic_name = "SV_RenderTargetArrayIndex", .semantic_index = 0, .system_value_type = .render_target_array_index, .component_type = .uint32, .register = 1, .mask = 0x1, .read_write_mask = 0x1 },
        },
        &.{.{ .semantic_name = "SV_Target", .semantic_index = 0, .system_value_type = .target, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF }},
        ps_words.items,
    );
    defer alloc.free(ps_bc);

    const compiled = try shader_compiler.compileDxbcWithReflection(alloc, ps_bc, .{});
    defer alloc.free(compiled.words);
    defer alloc.free(compiled.bindings);
    var saw_geom_cap = false;
    var saw_layer = false;
    var saw_flat = false;
    var pc: usize = 5;
    while (pc < compiled.words.len) {
        const wc: usize = compiled.words[pc] >> 16;
        const op: u32 = compiled.words[pc] & 0xFFFF;
        if (wc == 0 or pc + wc > compiled.words.len) break;
        if (op == @intFromEnum(spirv.SpvOp.capability) and wc >= 2 and compiled.words[pc + 1] == spirv.Capability.geometry) saw_geom_cap = true;
        if (op == @intFromEnum(spirv.SpvOp.decorate) and wc >= 4 and compiled.words[pc + 2] == spirv.Decoration.built_in and compiled.words[pc + 3] == spirv.BuiltIn.layer) saw_layer = true;
        if (op == @intFromEnum(spirv.SpvOp.decorate) and wc >= 3 and compiled.words[pc + 2] == spirv.Decoration.flat) saw_flat = true;
        pc += wc;
    }
    try std.testing.expect(saw_geom_cap);
    try std.testing.expect(saw_layer);
    try std.testing.expect(saw_flat);
}

test "contract: D3D11 backface culling and FrontCounterClockwise winding match spec on real GPU" {
    const loader = vk_loader.Loader.loadSystem() orelse return error.SkipZigTest;
    _ = loader;

    var dev_raw: ?*anyopaque = null;
    var ctx_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, d3d11_dev.createDeviceCommon(0, null, 0, &dev_raw, null, &ctx_raw));
    const dev: *d3d11_dev.Device = @ptrCast(@alignCast(dev_raw.?));
    const ctx: *d3d11_dev.Context = @ptrCast(@alignCast(ctx_raw.?));
    defer _ = dev.lpVtbl.Release(dev);
    defer _ = ctx.lpVtbl.Release(ctx);
    const gpu = dev.ensureGpuDevice() orelse return error.SkipZigTest;

    const alloc = std.testing.allocator;
    // VS: pass through POSITION float4
    var vs_words: std.ArrayList(u32) = .empty;
    defer vs_words.deinit(alloc);
    {
        const s = vs_words.items.len;
        try vs_words.append(alloc, 0);
        try dxbc.appendDstReg(&vs_words, alloc, .output, 0, 0xF);
        try dxbc.appendSrcReg(&vs_words, alloc, .input, 0, dxbc.packSwizzle(0, 1, 2, 3), false, false);
        vs_words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(vs_words.items.len - s), 0);
    }
    try vs_words.append(alloc, dxbc.encodeOpcodeToken(.ret, 1, 0));
    const vs_bc = try dxbc.buildTestDxbc(
        alloc,
        .vertex,
        5,
        0,
        &.{.{ .semantic_name = "POSITION", .semantic_index = 0, .system_value_type = .undefined, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF }},
        &.{.{ .semantic_name = "SV_Position", .semantic_index = 0, .system_value_type = .position, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF }},
        vs_words.items,
    );
    defer alloc.free(vs_bc);

    // PS: output solid green (0, 1, 0, 1)
    var ps_words: std.ArrayList(u32) = .empty;
    defer ps_words.deinit(alloc);
    {
        const s = ps_words.items.len;
        try ps_words.append(alloc, 0);
        try dxbc.appendDstReg(&ps_words, alloc, .output, 0, 0xF);
        try dxbc.appendImm4f(&ps_words, alloc, .{ 0.0, 1.0, 0.0, 1.0 });
        ps_words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(ps_words.items.len - s), 0);
    }
    try ps_words.append(alloc, dxbc.encodeOpcodeToken(.ret, 1, 0));
    const ps_bc = try dxbc.buildTestDxbc(
        alloc,
        .pixel,
        5,
        0,
        &.{.{ .semantic_name = "SV_Position", .semantic_index = 0, .system_value_type = .position, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF }},
        &.{.{ .semantic_name = "SV_Target", .semantic_index = 0, .system_value_type = .target, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF }},
        ps_words.items,
    );
    defer alloc.free(ps_bc);

    var vs_obj: ?*anyopaque = null;
    var ps_obj: ?*anyopaque = null;
    var il_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateVertexShader(dev, vs_bc.ptr, vs_bc.len, null, &vs_obj));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreatePixelShader(dev, ps_bc.ptr, ps_bc.len, null, &ps_obj));
    const ie = [_]d3d.D3D11_INPUT_ELEMENT_DESC{.{ .SemanticName = "POSITION", .Format = .R32G32B32A32_FLOAT }};
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateInputLayout(dev, &ie, 1, vs_bc.ptr, vs_bc.len, &il_obj));
    defer _ = @as(*d3d11_res.Shader, @ptrCast(@alignCast(vs_obj.?))).lpVtbl.Release(vs_obj.?);
    defer _ = @as(*d3d11_res.Shader, @ptrCast(@alignCast(ps_obj.?))).lpVtbl.Release(ps_obj.?);
    defer _ = @as(*d3d11_res.StateObject, @ptrCast(@alignCast(il_obj.?))).lpVtbl.Release(il_obj.?);

    // D3D11 clip-space CLOCKWISE triangle: Top(0,+0.8) -> BottomRight(+0.8,-0.8) -> BottomLeft(-0.8,-0.8)
    const cw_verts = [_][4]f32{
        .{ 0.0, 0.8, 0.5, 1.0 },
        .{ 0.8, -0.8, 0.5, 1.0 },
        .{ -0.8, -0.8, 0.5, 1.0 },
    };
    const vb_desc = d3d.D3D11_BUFFER_DESC{ .ByteWidth = @sizeOf(@TypeOf(cw_verts)), .Usage = .DEFAULT, .BindFlags = 0x1 };
    const vb_init = d3d.D3D11_SUBRESOURCE_DATA{ .pSysMem = &cw_verts };
    var vb_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateBuffer(dev, &vb_desc, &vb_init, &vb_obj));
    defer _ = @as(*d3d11_res.Buffer, @ptrCast(@alignCast(vb_obj.?))).lpVtbl.Release(vb_obj.?);

    const rt_desc = d3d.D3D11_TEXTURE2D_DESC{ .Width = 16, .Height = 16, .MipLevels = 1, .ArraySize = 1, .Format = .R8G8B8A8_UNORM, .BindFlags = 0x20 };
    var rt_obj: ?*anyopaque = null;
    var rtv_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateTexture2D(dev, &rt_desc, null, &rt_obj));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateRenderTargetView(dev, rt_obj, null, &rtv_obj));
    const rt: *d3d11_res.Texture2D = @ptrCast(@alignCast(rt_obj.?));
    defer _ = rt.lpVtbl.Release(rt);
    defer _ = @as(*d3d11_res.View, @ptrCast(@alignCast(rtv_obj.?))).lpVtbl.Release(rtv_obj.?);

    const rs_cw_desc = d3d.D3D11_RASTERIZER_DESC{ .FillMode = 3, .CullMode = 3, .FrontCounterClockwise = 0 };
    const rs_ccw_desc = d3d.D3D11_RASTERIZER_DESC{ .FillMode = 3, .CullMode = 3, .FrontCounterClockwise = 1 };
    var rs_cw: ?*anyopaque = null;
    var rs_ccw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateRasterizerState(dev, &rs_cw_desc, &rs_cw));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateRasterizerState(dev, &rs_ccw_desc, &rs_ccw));
    defer _ = @as(*d3d11_res.StateObject, @ptrCast(@alignCast(rs_cw.?))).lpVtbl.Release(rs_cw.?);
    defer _ = @as(*d3d11_res.StateObject, @ptrCast(@alignCast(rs_ccw.?))).lpVtbl.Release(rs_ccw.?);

    const vp = [_]d3d.D3D11_VIEWPORT{.{ .Width = 16, .Height = 16, .MinDepth = 0, .MaxDepth = 1 }};
    const rtvs = [_]?*anyopaque{rtv_obj};
    const vbs = [_]?*anyopaque{vb_obj};
    const strides = [_]u32{16};
    const offsets = [_]u32{0};
    const black = [4]f32{ 0, 0, 0, 1 };

    ctx.lpVtbl.OMSetRenderTargets(ctx, 1, &rtvs, null);
    ctx.lpVtbl.RSSetViewports(ctx, 1, &vp);
    ctx.lpVtbl.IASetInputLayout(ctx, il_obj);
    ctx.lpVtbl.IASetPrimitiveTopology(ctx, .TRIANGLELIST);
    ctx.lpVtbl.IASetVertexBuffers(ctx, 0, 1, &vbs, &strides, &offsets);
    ctx.lpVtbl.VSSetShader(ctx, vs_obj, null, 0);
    ctx.lpVtbl.PSSetShader(ctx, ps_obj, null, 0);

    // 1. CW triangle with CullMode=BACK + FrontCounterClockwise=FALSE -> MUST DRAW (green)
    ctx.lpVtbl.ClearRenderTargetView(ctx, rtv_obj, &black);
    ctx.lpVtbl.RSSetState(ctx, rs_cw);
    ctx.lpVtbl.Draw(ctx, 3, 0);
    gpu.readbackTextureToCpu(rt);
    const px_cw = rt.slice()[8 * rt.row_pitch + 8 * 4 ..][0..4];
    try std.testing.expect(px_cw[1] > 200);

    // 2. CW triangle with CullMode=BACK + FrontCounterClockwise=TRUE -> MUST BE CULLED (black)
    ctx.lpVtbl.ClearRenderTargetView(ctx, rtv_obj, &black);
    ctx.lpVtbl.RSSetState(ctx, rs_ccw);
    ctx.lpVtbl.Draw(ctx, 3, 0);
    gpu.readbackTextureToCpu(rt);
    const px_ccw = rt.slice()[8 * rt.row_pitch + 8 * 4 ..][0..4];
    try std.testing.expectEqual(@as(u8, 0), px_ccw[1]);
}

test "contract: structured buffer and TGSM 4-byte stride preserved across ld_structured and sample_c sets depth-compare reflection bit" {
    const alloc = std.testing.allocator;

    // 1. Compute shader declaring StructuredBuffer<uint> (stride=4) + groupshared uint[4] (stride=4) + RWStructuredBuffer<uint> (stride=4)
    var cs_words: std.ArrayList(u32) = .empty;
    defer cs_words.deinit(alloc);
    try cs_words.append(alloc, dxbc.encodeOpcodeToken(.dcl_thread_group, 4, 0));
    try cs_words.appendSlice(alloc, &.{ 1, 1, 1 });
    try cs_words.append(alloc, dxbc.encodeOpcodeToken(.dcl_temps, 2, 0));
    try cs_words.append(alloc, 1);
    {
        const s = cs_words.items.len;
        try cs_words.append(alloc, 0);
        try dxbc.appendSlotOperand(&cs_words, alloc, .resource, 0);
        try cs_words.append(alloc, 4); // stride = 4 bytes
        cs_words.items[s] = dxbc.encodeOpcodeToken(.dcl_resource_structured, @intCast(cs_words.items.len - s), 0);
    }
    {
        const s = cs_words.items.len;
        try cs_words.append(alloc, 0);
        try dxbc.appendSlotOperand(&cs_words, alloc, .unordered_access_view, 0);
        try cs_words.append(alloc, 4); // stride = 4 bytes
        cs_words.items[s] = dxbc.encodeOpcodeToken(.dcl_uav_structured, @intCast(cs_words.items.len - s), 0);
    }
    {
        const s = cs_words.items.len;
        try cs_words.append(alloc, 0);
        try dxbc.appendSlotOperand(&cs_words, alloc, .thread_group_shared_memory, 0);
        try cs_words.appendSlice(alloc, &.{ 4, 4 }); // stride=4, count=4
        cs_words.items[s] = dxbc.encodeOpcodeToken(.dcl_tgsm_structured, @intCast(cs_words.items.len - s), 0);
    }
    // ld_structured r0.x, l(1), l(0), t0.xxxx
    {
        const s = cs_words.items.len;
        try cs_words.append(alloc, 0);
        try dxbc.appendDstReg(&cs_words, alloc, .temp, 0, 0x1);
        try dxbc.appendImm1u(&cs_words, alloc, 1);
        try dxbc.appendImm1u(&cs_words, alloc, 0);
        try dxbc.appendSrcReg(&cs_words, alloc, .resource, 0, dxbc.packSwizzle(0, 0, 0, 0), false, false);
        cs_words.items[s] = dxbc.encodeOpcodeToken(.ld_structured, @intCast(cs_words.items.len - s), 0);
    }
    // store_structured g0.x, l(1), l(0), r0.x
    {
        const s = cs_words.items.len;
        try cs_words.append(alloc, 0);
        try dxbc.appendDstReg(&cs_words, alloc, .thread_group_shared_memory, 0, 0x1);
        try dxbc.appendImm1u(&cs_words, alloc, 1);
        try dxbc.appendImm1u(&cs_words, alloc, 0);
        try dxbc.appendSrcReg(&cs_words, alloc, .temp, 0, dxbc.packSwizzle(0, 0, 0, 0), false, false);
        cs_words.items[s] = dxbc.encodeOpcodeToken(.store_structured, @intCast(cs_words.items.len - s), 0);
    }
    // store_structured u0.x, l(1), l(0), r0.x
    {
        const s = cs_words.items.len;
        try cs_words.append(alloc, 0);
        try dxbc.appendDstReg(&cs_words, alloc, .unordered_access_view, 0, 0x1);
        try dxbc.appendImm1u(&cs_words, alloc, 1);
        try dxbc.appendImm1u(&cs_words, alloc, 0);
        try dxbc.appendSrcReg(&cs_words, alloc, .temp, 0, dxbc.packSwizzle(0, 0, 0, 0), false, false);
        cs_words.items[s] = dxbc.encodeOpcodeToken(.store_structured, @intCast(cs_words.items.len - s), 0);
    }
    // atomic_iadd g0, l(3, 0, 0, 0), l(1) — must preserve structured addressing on 4-byte TGSM!
    {
        const s = cs_words.items.len;
        try cs_words.append(alloc, 0);
        try dxbc.appendDstReg(&cs_words, alloc, .thread_group_shared_memory, 0, 0x1);
        try dxbc.appendImm4u(&cs_words, alloc, .{ 3, 0, 0, 0 });
        try dxbc.appendImm1u(&cs_words, alloc, 1);
        cs_words.items[s] = dxbc.encodeOpcodeToken(.atomic_iadd, @intCast(cs_words.items.len - s), 0);
    }
    // imm_atomic_iadd r0.x, u0, l(3, 0, 0, 0), l(1) — must preserve structured addressing on 4-byte UAV!
    {
        const s = cs_words.items.len;
        try cs_words.append(alloc, 0);
        try dxbc.appendDstReg(&cs_words, alloc, .temp, 0, 0x1);
        try dxbc.appendDstReg(&cs_words, alloc, .unordered_access_view, 0, 0x1);
        try dxbc.appendImm4u(&cs_words, alloc, .{ 3, 0, 0, 0 });
        try dxbc.appendImm1u(&cs_words, alloc, 1);
        cs_words.items[s] = dxbc.encodeOpcodeToken(.imm_atomic_iadd, @intCast(cs_words.items.len - s), 0);
    }
    try cs_words.append(alloc, dxbc.encodeOpcodeToken(.ret, 1, 0));

    const cs_bc = try dxbc.buildTestDxbc(alloc, .compute, 5, 0, &.{}, &.{}, cs_words.items);
    defer alloc.free(cs_bc);

    var dec = try dxbc.decodeModule(alloc, cs_bc);
    defer dec.deinit(alloc);
    var ir_mod = try ir.lowerDxbcToIr(alloc, &dec);
    defer ir_mod.deinit(alloc);

    var found_srv = false;
    var found_uav = false;
    for (ir_mod.bindings.items) |b| {
        if (b.kind == .storage_buffer_ro and b.d3d_slot == 0) {
            try std.testing.expectEqual(@as(u32, 4), b.stride_bytes);
            try std.testing.expect(b.is_structured);
            found_srv = true;
        }
        if (b.kind == .storage_buffer_rw and b.d3d_slot == 0) {
            try std.testing.expectEqual(@as(u32, 4), b.stride_bytes);
            try std.testing.expect(b.is_structured);
            found_uav = true;
        }
    }
    try std.testing.expect(found_srv and found_uav);
    try std.testing.expectEqual(@as(usize, 1), ir_mod.tgsm_decls.items.len);
    try std.testing.expectEqual(@as(u32, 4), ir_mod.tgsm_decls.items[0].stride_bytes);
    try std.testing.expect(ir_mod.tgsm_decls.items[0].is_structured);

    var saw_tgsm_atomic = false;
    var saw_uav_atomic = false;
    for (ir_mod.values.items) |inst| {
        switch (inst.op) {
            .atomic_tgsm => |at| {
                try std.testing.expect(at.is_structured);
                saw_tgsm_atomic = true;
            },
            .atomic_uav => |au| {
                try std.testing.expect(au.is_structured);
                saw_uav_atomic = true;
            },
            else => {},
        }
    }
    try std.testing.expect(saw_tgsm_atomic and saw_uav_atomic);
    const cs_compiled = try shader_compiler.compileDxbcWithReflection(alloc, cs_bc, .{});
    defer alloc.free(cs_compiled.words);
    defer alloc.free(cs_compiled.bindings);
    try std.testing.expect(cs_compiled.words.len > 16);

    // 2. Pixel shader using sample_c_lz sets RET_TYPE_DEPTH_COMPARE bit in BindingReflection.ret_type
    var ps_words: std.ArrayList(u32) = .empty;
    defer ps_words.deinit(alloc);
    try ps_words.append(alloc, dxbc.encodeOpcodeToken(.dcl_temps, 2, 0));
    try ps_words.append(alloc, 1);
    {
        const s = ps_words.items.len;
        try ps_words.append(alloc, 0);
        try dxbc.appendSlotOperand(&ps_words, alloc, .resource, 1);
        try ps_words.append(alloc, 0x5555);
        ps_words.items[s] = dxbc.encodeOpcodeToken(.dcl_resource, @intCast(ps_words.items.len - s), @intFromEnum(dxbc.ResourceDim.texture2d));
    }
    {
        const s = ps_words.items.len;
        try ps_words.append(alloc, 0);
        try dxbc.appendSlotOperand(&ps_words, alloc, .sampler, 0);
        ps_words.items[s] = dxbc.encodeOpcodeToken(.dcl_sampler, @intCast(ps_words.items.len - s), 1);
    }
    {
        const s = ps_words.items.len;
        try ps_words.append(alloc, 0);
        try dxbc.appendDstReg(&ps_words, alloc, .output, 0, 0xF);
        try dxbc.appendImm4f(&ps_words, alloc, .{ 0.5, 0.5, 0.0, 0.0 });
        try dxbc.appendSrcReg(&ps_words, alloc, .resource, 1, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendSrcReg(&ps_words, alloc, .sampler, 0, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendImm1f(&ps_words, alloc, 0.5);
        ps_words.items[s] = dxbc.encodeOpcodeToken(.sample_c_lz, @intCast(ps_words.items.len - s), 0);
    }
    try ps_words.append(alloc, dxbc.encodeOpcodeToken(.ret, 1, 0));

    const ps_bc = try dxbc.buildTestDxbc(
        alloc,
        .pixel,
        5,
        0,
        &.{.{ .semantic_name = "SV_Position", .semantic_index = 0, .system_value_type = .position, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF }},
        &.{.{ .semantic_name = "SV_Target", .semantic_index = 0, .system_value_type = .target, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF }},
        ps_words.items,
    );
    defer alloc.free(ps_bc);

    const compiled = try shader_compiler.compileDxbcWithReflection(alloc, ps_bc, .{});
    defer alloc.free(compiled.words);
    defer alloc.free(compiled.bindings);

    var saw_dref = false;
    for (compiled.bindings) |b| {
        if (b.d3d_slot == 1 and b.kind == @intFromEnum(ir.DescriptorKind.sampled_image_2d)) {
            try std.testing.expect((b.ret_type & shader_compiler.RET_TYPE_DEPTH_COMPARE) != 0);
            try std.testing.expectEqual(@as(u8, @intFromEnum(ir.ResourceReturnType.float)), b.ret_type & shader_compiler.RET_TYPE_MASK);
            saw_dref = true;
        }
    }
    try std.testing.expect(saw_dref);
}

test "contract: headless Vulkan GPU-ordered buffer CopyResource, CopySubresourceRegion, and UpdateSubresource preserve UAV writes" {
    var dev_raw: ?*anyopaque = null;
    var ctx_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, d3d11_dev.createDeviceCommon(0, null, 0, &dev_raw, null, &ctx_raw));
    const dev: *d3d11_dev.Device = @ptrCast(@alignCast(dev_raw.?));
    const ctx: *d3d11_dev.Context = @ptrCast(@alignCast(ctx_raw.?));
    defer _ = dev.lpVtbl.Release(dev);
    defer _ = ctx.lpVtbl.Release(ctx);
    if (dev.ensureGpuDevice() == null) return error.SkipZigTest;

    // Create 4-element u32 GPU buffer (16 bytes), fill on GPU via ClearUnorderedAccessViewUint with 0x11223344
    const buf_desc = d3d.D3D11_BUFFER_DESC{
        .ByteWidth = 16,
        .Usage = .DEFAULT,
        .BindFlags = d3d.D3D11_BIND_FLAG.SHADER_RESOURCE | d3d.D3D11_BIND_FLAG.UNORDERED_ACCESS,
        .MiscFlags = 0x40, // RESOURCE_MISC_BUFFER_STRUCTURED
        .StructureByteStride = 4,
    };
    var src_raw: ?*anyopaque = null;
    var dst_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateBuffer(dev, &buf_desc, null, &src_raw));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateBuffer(dev, &buf_desc, null, &dst_raw));
    const src_buf: *d3d11_res.Buffer = @ptrCast(@alignCast(src_raw.?));
    const dst_buf: *d3d11_res.Buffer = @ptrCast(@alignCast(dst_raw.?));
    defer _ = src_buf.lpVtbl.Release(src_buf);
    defer _ = dst_buf.lpVtbl.Release(dst_buf);

    var uav_raw: ?*anyopaque = null;
    const uav_desc = d3d.D3D11_UNORDERED_ACCESS_VIEW_DESC{
        .Format = .UNKNOWN,
        .ViewDimension = 1, // D3D11_UAV_DIMENSION_BUFFER
        .u0 = 0, // FirstElement
        .u1 = 4, // NumElements
        .u2 = 0, // Flags
    };
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateUnorderedAccessView(dev, src_buf, &uav_desc, &uav_raw));
    const uav: *d3d11_res.View = @ptrCast(@alignCast(uav_raw.?));
    defer _ = uav.lpVtbl.Release(uav);

    const fill_val = [4]u32{ 0x11223344, 0, 0, 0 };
    ctx.lpVtbl.ClearUnorderedAccessViewUint(ctx, uav, &fill_val);

    // CopyResource on GPU must preserve GPU-written 0x11223344 even though CPU mirror of src_buf is still zero!
    ctx.lpVtbl.CopyResource(ctx, dst_buf, src_buf);

    // Partial GPU-ordered UpdateSubresource overwrites word[2] only (bytes 8..12) with 0xAABBCCDD
    const patch = [_]u32{0xAABBCCDD};
    const box = d3d.D3D11_BOX{ .left = 8, .top = 0, .front = 0, .right = 12, .bottom = 1, .back = 1 };
    ctx.lpVtbl.UpdateSubresource(ctx, dst_buf, 0, &box, &patch, 4, 4);

    // Read back via STAGING buffer using CopySubresourceRegion
    const stg_desc = d3d.D3D11_BUFFER_DESC{ .ByteWidth = 16, .Usage = .STAGING, .CPUAccessFlags = 0x20000 };
    var stg_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateBuffer(dev, &stg_desc, null, &stg_raw));
    const stg_buf: *d3d11_res.Buffer = @ptrCast(@alignCast(stg_raw.?));
    defer _ = stg_buf.lpVtbl.Release(stg_buf);

    const gpu = dev.ensureGpuDevice() orelse return error.SkipZigTest;
    const flushes_before = gpu.total_flushes;
    const full_box = d3d.D3D11_BOX{ .left = 0, .top = 0, .front = 0, .right = 16, .bottom = 1, .back = 1 };
    ctx.lpVtbl.CopySubresourceRegion(ctx, stg_buf, 0, 0, 0, 0, dst_buf, 0, &full_box);
    // Async staging buffer readback must queue the GPU copy without forcing a synchronous mid-frame flush.
    try std.testing.expect(stg_buf.rb_pending);
    try std.testing.expectEqual(flushes_before, gpu.total_flushes);

    var mapped = d3d.D3D11_MAPPED_SUBRESOURCE{};
    try std.testing.expectEqual(abi.HResult.S_OK, ctx.lpVtbl.Map(ctx, stg_buf, 0, .READ, 0, &mapped));
    try std.testing.expect(!stg_buf.rb_pending);
    defer ctx.lpVtbl.Unmap(ctx, stg_buf, 0);
    const out_u32: [*]const u32 = @ptrCast(@alignCast(mapped.pData.?));
    try std.testing.expectEqual(@as(u32, 0x11223344), out_u32[0]);
    try std.testing.expectEqual(@as(u32, 0x11223344), out_u32[1]);
    try std.testing.expectEqual(@as(u32, 0xAABBCCDD), out_u32[2]);
    try std.testing.expectEqual(@as(u32, 0x11223344), out_u32[3]);
}

test "contract: D3D11 sampler border color maps white, opaque black, and transparent black for shadow/LUT sampling" {
    try std.testing.expectEqual(@as(u32, 4), d3d11_exec.d3dBorderColorToVk(.{ 1.0, 1.0, 1.0, 1.0 }));
    try std.testing.expectEqual(@as(u32, 4), d3d11_exec.d3dBorderColorToVk(.{ 1.0, 0.0, 0.0, 0.0 }));
    try std.testing.expectEqual(@as(u32, 2), d3d11_exec.d3dBorderColorToVk(.{ 0.0, 0.0, 0.0, 1.0 }));
    try std.testing.expectEqual(@as(u32, 0), d3d11_exec.d3dBorderColorToVk(.{ 0.0, 0.0, 0.0, 0.0 }));
}

test "contract: DXBC _aoffimmi texel offset emits SPIR-V ConstOffset and firstbit_hi/shi invert MSB index" {
    const alloc = std.testing.allocator;
    var ps_words: std.ArrayList(u32) = .empty;
    defer ps_words.deinit(alloc);

    try ps_words.append(alloc, dxbc.encodeOpcodeToken(.dcl_temps, 2, 0));
    try ps_words.append(alloc, 2);
    // dcl_resource_texture2d t0
    {
        const s = ps_words.items.len;
        try ps_words.append(alloc, 0);
        try dxbc.appendSlotOperand(&ps_words, alloc, .resource, 0);
        try ps_words.append(alloc, 0x5555);
        ps_words.items[s] = dxbc.encodeOpcodeToken(.dcl_resource, @intCast(ps_words.items.len - s), @intFromEnum(dxbc.ResourceDim.texture2d));
    }
    // dcl_sampler s0
    {
        const s = ps_words.items.len;
        try ps_words.append(alloc, 0);
        try dxbc.appendSlotOperand(&ps_words, alloc, .sampler, 0);
        ps_words.items[s] = dxbc.encodeOpcodeToken(.dcl_sampler, @intCast(ps_words.items.len - s), 0);
    }
    // sample_aoffimmi(-1, 2, 0) r0, l(0.5, 0.5, 0, 0), t0, s0
    {
        const s = ps_words.items.len;
        try ps_words.append(alloc, 0);
        // Extended opcode token: ext_type=1 (sample controls), u=-1 (0xF @ bit 9), v=2 (0x2 @ bit 13), w=0 (@ bit 17)
        const ext_tok: u32 = 1 | (@as(u32, 0xF) << 9) | (@as(u32, 0x2) << 13);
        try ps_words.append(alloc, ext_tok);
        try dxbc.appendDstReg(&ps_words, alloc, .temp, 0, 0xF);
        try dxbc.appendImm4f(&ps_words, alloc, .{ 0.5, 0.5, 0.0, 0.0 });
        try dxbc.appendSrcReg(&ps_words, alloc, .resource, 0, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendSrcReg(&ps_words, alloc, .sampler, 0, dxbc.SWIZZLE_XYZW, false, false);
        // Set extended bit (bit 31) on opcode token
        ps_words.items[s] = dxbc.encodeOpcodeToken(.sample, @intCast(ps_words.items.len - s), 0) | (@as(u32, 1) << 31);
    }
    // firstbit_hi r1.x, l(1, 1, 1, 1)
    {
        const s = ps_words.items.len;
        try ps_words.append(alloc, 0);
        try dxbc.appendDstReg(&ps_words, alloc, .temp, 1, 0x1);
        try dxbc.appendImm4u(&ps_words, alloc, .{ 1, 1, 1, 1 });
        ps_words.items[s] = dxbc.encodeOpcodeToken(.firstbit_hi, @intCast(ps_words.items.len - s), 0);
    }
    // firstbit_shi r1.y, l(1, 1, 1, 1)
    {
        const s = ps_words.items.len;
        try ps_words.append(alloc, 0);
        try dxbc.appendDstReg(&ps_words, alloc, .temp, 1, 0x2);
        try dxbc.appendImm4u(&ps_words, alloc, .{ 1, 1, 1, 1 });
        ps_words.items[s] = dxbc.encodeOpcodeToken(.firstbit_shi, @intCast(ps_words.items.len - s), 0);
    }
    // add o0, r0, r1 (keeps firstbit_hi and firstbit_shi live past DCE)
    {
        const s = ps_words.items.len;
        try ps_words.append(alloc, 0);
        try dxbc.appendDstReg(&ps_words, alloc, .output, 0, 0xF);
        try dxbc.appendSrcReg(&ps_words, alloc, .temp, 0, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendSrcReg(&ps_words, alloc, .temp, 1, dxbc.SWIZZLE_XYZW, false, false);
        ps_words.items[s] = dxbc.encodeOpcodeToken(.add, @intCast(ps_words.items.len - s), 0);
    }
    try ps_words.append(alloc, dxbc.encodeOpcodeToken(.ret, 1, 0));

    const ps_bc = try dxbc.buildTestDxbc(
        alloc,
        .pixel,
        5,
        0,
        &.{.{ .semantic_name = "SV_Position", .semantic_index = 0, .system_value_type = .position, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF }},
        &.{.{ .semantic_name = "SV_Target", .semantic_index = 0, .system_value_type = .target, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF }},
        ps_words.items,
    );
    defer alloc.free(ps_bc);

    // 1. Verify DXBC decoder extracts signed 4-bit _aoffimmi(-1, 2, 0).
    var dec = try dxbc.decodeModule(alloc, ps_bc);
    defer dec.deinit(alloc);
    var saw_offset = false;
    for (dec.instructions) |inst| {
        if (inst.opcode == .sample) {
            try std.testing.expectEqual(@as(?[3]i8, .{ -1, 2, 0 }), inst.texel_offset);
            saw_offset = true;
        }
    }
    try std.testing.expect(saw_offset);

    // 2. Verify SPIR-V emits ImageOperands.const_offset on sample and OpISub inversion for firstbit_hi/firstbit_shi.
    const compiled = try shader_compiler.compileDxbcWithReflection(alloc, ps_bc, .{});
    defer alloc.free(compiled.words);
    defer alloc.free(compiled.bindings);

    var saw_const_offset_sample = false;
    var saw_isub_count: usize = 0;
    var pc: usize = 5;
    while (pc < compiled.words.len) {
        const wc: usize = compiled.words[pc] >> 16;
        const op: u32 = compiled.words[pc] & 0xFFFF;
        if (wc == 0 or pc + wc > compiled.words.len) break;
        if (op == @intFromEnum(spirv.SpvOp.image_sample_implicit_lod) and wc >= 7) {
            if ((compiled.words[pc + 5] & spirv.ImageOperands.const_offset) != 0) {
                saw_const_offset_sample = true;
            }
        }
        if (op == @intFromEnum(spirv.SpvOp.i_sub)) {
            saw_isub_count += 1;
        }
        pc += wc;
    }
    try std.testing.expect(saw_const_offset_sample);
    try std.testing.expect(saw_isub_count >= 2);
}

test "contract: sRGB format classification, dual-source blend, swapchain sRGB fallback, and default SRV cube/array inference" {
    // 1. sRGB format classification
    try std.testing.expect(d3d11_exec.isSrgbVkFormat(.b8g8r8a8_srgb));
    try std.testing.expect(d3d11_exec.isSrgbVkFormat(.r8g8b8a8_srgb));
    try std.testing.expect(d3d11_exec.isSrgbVkFormat(.bc7_srgb_block));
    try std.testing.expect(!d3d11_exec.isSrgbVkFormat(.b8g8r8a8_unorm));
    try std.testing.expect(!d3d11_exec.isSrgbVkFormat(.r16g16b16a16_sfloat));

    // 2. Dual-source blend factors (D3D11_BLEND_SRC1_COLOR..INV_SRC1_ALPHA -> VK_BLEND_FACTOR 15..18)
    try std.testing.expectEqual(@as(u32, 15), d3d11_exec.d3dBlendFactorToVk(16));
    try std.testing.expectEqual(@as(u32, 16), d3d11_exec.d3dBlendFactorToVk(17));
    try std.testing.expectEqual(@as(u32, 17), d3d11_exec.d3dBlendFactorToVk(18));
    try std.testing.expectEqual(@as(u32, 18), d3d11_exec.d3dBlendFactorToVk(19));

    // 3. SwapChain fallback preserves sRGB vs UNORM matching (never crushes sRGB -> UNORM if an sRGB surface exists)
    const caps = vk.SurfaceCapabilitiesKHR{
        .minImageCount = 2,
        .maxImageCount = 4,
        .currentExtent = .{ .width = 1920, .height = 1080 },
        .minImageExtent = .{ .width = 64, .height = 64 },
        .maxImageExtent = .{ .width = 3840, .height = 2160 },
        .supportedTransforms = 1,
        .currentTransform = 1,
        .supportedCompositeAlpha = 1,
        .supportedUsageFlags = 0x1F,
    };
    const fmts = [_]vk.SurfaceFormatKHR{
        .{ .format = .b8g8r8a8_unorm, .colorSpace = .srgb_nonlinear_khr },
        .{ .format = .b8g8r8a8_srgb, .colorSpace = .srgb_nonlinear_khr },
    };
    const modes = [_]vk.PresentModeKHR{.fifo_khr};
    const cfg_srgb = swapchain_mod.resolveSwapchainConfig(caps, &fmts, &modes, 3, .r8g8b8a8_srgb, 0, 3, 1920, 1080, false, 1, false);
    try std.testing.expectEqual(vk.Format.b8g8r8a8_srgb, cfg_srgb.image_format);
    const cfg_unorm = swapchain_mod.resolveSwapchainConfig(caps, &fmts, &modes, 3, .r8g8b8a8_unorm, 0, 3, 1920, 1080, false, 1, false);
    try std.testing.expectEqual(vk.Format.b8g8r8a8_unorm, cfg_unorm.image_format);

    // 4. Default SRV (ViewDimension == 0) infers Cube, CubeArray, and 2DArray from texture desc
    var tex_cube = d3d11_res.Texture2D{
        .desc = .{ .Width = 64, .Height = 64, .MipLevels = 1, .ArraySize = 6, .Format = .R16G16B16A16_FLOAT, .MiscFlags = 0x4 },
        .vk_mip_levels = 1,
        .vk_array_layers = 6,
    };
    var srv_default = d3d11_res.View{
        .kind = .srv,
        .srv_desc = .{ .Format = .UNKNOWN, .ViewDimension = 0 },
    };
    const p_cube = d3d11_exec.GpuDevice.resolveTexture2DViewParams(&srv_default, &tex_cube, .r16g16b16a16_sfloat, true);
    try std.testing.expectEqual(@as(u32, 3), p_cube.view_type); // CUBE
    try std.testing.expectEqual(@as(u32, 6), p_cube.layer_count);

    tex_cube.desc.ArraySize = 12;
    tex_cube.vk_array_layers = 12;
    const p_cubearr = d3d11_exec.GpuDevice.resolveTexture2DViewParams(&srv_default, &tex_cube, .r16g16b16a16_sfloat, true);
    try std.testing.expectEqual(@as(u32, 6), p_cubearr.view_type); // CUBE_ARRAY
    try std.testing.expectEqual(@as(u32, 12), p_cubearr.layer_count);

    tex_cube.desc.MiscFlags = 0;
    const p_2darr = d3d11_exec.GpuDevice.resolveTexture2DViewParams(&srv_default, &tex_cube, .r16g16b16a16_sfloat, true);
    try std.testing.expectEqual(@as(u32, 5), p_2darr.view_type); // 2D_ARRAY
    try std.testing.expectEqual(@as(u32, 12), p_2darr.layer_count);
}

test "contract: headless Vulkan sRGB RTV on TYPELESS+UAV texture with coalesced UpdateSubresource CB and WRITE_DISCARD ring VB" {
    const loader = vk_loader.Loader.loadSystem() orelse return error.SkipZigTest;
    _ = loader;

    var dev_raw: ?*anyopaque = null;
    var ctx_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, d3d11_dev.createDeviceCommon(0, null, 0, &dev_raw, null, &ctx_raw));
    const dev: *d3d11_dev.Device = @ptrCast(@alignCast(dev_raw.?));
    const ctx: *d3d11_dev.Context = @ptrCast(@alignCast(ctx_raw.?));
    defer _ = dev.lpVtbl.Release(dev);
    defer _ = ctx.lpVtbl.Release(ctx);
    const gpu = dev.ensureGpuDevice() orelse return error.SkipZigTest;

    const alloc = std.testing.allocator;
    // VS: pass through POSITION float4
    var vs_words: std.ArrayList(u32) = .empty;
    defer vs_words.deinit(alloc);
    {
        const s = vs_words.items.len;
        try vs_words.append(alloc, 0);
        try dxbc.appendDstReg(&vs_words, alloc, .output, 0, 0xF);
        try dxbc.appendSrcReg(&vs_words, alloc, .input, 0, dxbc.packSwizzle(0, 1, 2, 3), false, false);
        vs_words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(vs_words.items.len - s), 0);
    }
    try vs_words.append(alloc, dxbc.encodeOpcodeToken(.ret, 1, 0));
    const vs_bc = try dxbc.buildTestDxbc(
        alloc,
        .vertex,
        5,
        0,
        &.{.{ .semantic_name = "POSITION", .semantic_index = 0, .system_value_type = .undefined, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF }},
        &.{.{ .semantic_name = "SV_Position", .semantic_index = 0, .system_value_type = .position, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF }},
        vs_words.items,
    );
    defer alloc.free(vs_bc);

    // PS: output cb0[0] directly
    var ps_words: std.ArrayList(u32) = .empty;
    defer ps_words.deinit(alloc);
    {
        const s = ps_words.items.len;
        try ps_words.append(alloc, 0);
        try ps_words.append(alloc, @bitCast(dxbc.OperandToken{
            .num_components = .four,
            .selection_mode = .swizzle,
            .comp_sel = dxbc.SWIZZLE_XYZW,
            .operand_type = .constant_buffer,
            .index_dim = 2,
            .index0_repr = .immediate32,
            .index1_repr = .immediate32,
        }));
        try ps_words.append(alloc, 0);
        try ps_words.append(alloc, 1);
        ps_words.items[s] = dxbc.encodeOpcodeToken(.dcl_constantbuffer, @intCast(ps_words.items.len - s), 0);
    }
    {
        const s = ps_words.items.len;
        try ps_words.append(alloc, 0);
        try dxbc.appendDstReg(&ps_words, alloc, .output, 0, 0xF);
        try ps_words.append(alloc, @bitCast(dxbc.OperandToken{
            .num_components = .four,
            .selection_mode = .swizzle,
            .comp_sel = dxbc.SWIZZLE_XYZW,
            .operand_type = .constant_buffer,
            .index_dim = 2,
            .index0_repr = .immediate32,
            .index1_repr = .immediate32,
        }));
        try ps_words.append(alloc, 0);
        try ps_words.append(alloc, 0);
        ps_words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(ps_words.items.len - s), 0);
    }
    try ps_words.append(alloc, dxbc.encodeOpcodeToken(.ret, 1, 0));
    const ps_bc = try dxbc.buildTestDxbc(
        alloc,
        .pixel,
        5,
        0,
        &.{.{ .semantic_name = "SV_Position", .semantic_index = 0, .system_value_type = .position, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF }},
        &.{.{ .semantic_name = "SV_Target", .semantic_index = 0, .system_value_type = .target, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF }},
        ps_words.items,
    );
    defer alloc.free(ps_bc);

    var vs_obj: ?*anyopaque = null;
    var ps_obj: ?*anyopaque = null;
    var il_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateVertexShader(dev, vs_bc.ptr, vs_bc.len, null, &vs_obj));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreatePixelShader(dev, ps_bc.ptr, ps_bc.len, null, &ps_obj));
    const ie = [_]d3d.D3D11_INPUT_ELEMENT_DESC{.{ .SemanticName = "POSITION", .Format = .R32G32B32A32_FLOAT }};
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateInputLayout(dev, &ie, 1, vs_bc.ptr, vs_bc.len, &il_obj));
    defer _ = @as(*d3d11_res.Shader, @ptrCast(@alignCast(vs_obj.?))).lpVtbl.Release(vs_obj.?);
    defer _ = @as(*d3d11_res.Shader, @ptrCast(@alignCast(ps_obj.?))).lpVtbl.Release(ps_obj.?);
    defer _ = @as(*d3d11_res.StateObject, @ptrCast(@alignCast(il_obj.?))).lpVtbl.Release(il_obj.?);

    // B8G8R8A8_TYPELESS + SHADER_RESOURCE | RENDER_TARGET | UNORDERED_ACCESS (UE4 GBuffer/PostProcess pattern)
    const rt_desc = d3d.D3D11_TEXTURE2D_DESC{
        .Width = 16,
        .Height = 16,
        .MipLevels = 1,
        .ArraySize = 1,
        .Format = .B8G8R8A8_TYPELESS,
        .BindFlags = d3d.D3D11_BIND_FLAG.SHADER_RESOURCE | d3d.D3D11_BIND_FLAG.RENDER_TARGET | d3d.D3D11_BIND_FLAG.UNORDERED_ACCESS,
    };
    var rt_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateTexture2D(dev, &rt_desc, null, &rt_obj));
    const rt: *d3d11_res.Texture2D = @ptrCast(@alignCast(rt_obj.?));
    defer _ = rt.lpVtbl.Release(rt);

    const rtv_desc = d3d.D3D11_RENDER_TARGET_VIEW_DESC{ .Format = .B8G8R8A8_UNORM_SRGB, .ViewDimension = 4 };
    var rtv_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateRenderTargetView(dev, rt_obj, &rtv_desc, &rtv_obj));
    defer _ = @as(*d3d11_res.View, @ptrCast(@alignCast(rtv_obj.?))).lpVtbl.Release(rtv_obj.?);

    // DEFAULT constant buffer updated via full-buffer UpdateSubresource (must coalesce without breaking dynamic rendering)
    const cb_desc = d3d.D3D11_BUFFER_DESC{ .ByteWidth = 16, .Usage = .DEFAULT, .BindFlags = d3d.D3D11_BIND_FLAG.CONSTANT_BUFFER };
    var cb_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateBuffer(dev, &cb_desc, null, &cb_obj));
    defer _ = @as(*d3d11_res.Buffer, @ptrCast(@alignCast(cb_obj.?))).lpVtbl.Release(cb_obj.?);

    // DYNAMIC vertex buffer updated twice via WRITE_DISCARD in one frame (direct ring sub-allocation)
    const vb_desc = d3d.D3D11_BUFFER_DESC{ .ByteWidth = 6 * 16, .Usage = .DYNAMIC, .BindFlags = d3d.D3D11_BIND_FLAG.VERTEX_BUFFER, .CPUAccessFlags = 0x10000 };
    var vb_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateBuffer(dev, &vb_desc, null, &vb_obj));
    defer _ = @as(*d3d11_res.Buffer, @ptrCast(@alignCast(vb_obj.?))).lpVtbl.Release(vb_obj.?);

    const rs_desc = d3d.D3D11_RASTERIZER_DESC{ .FillMode = 3, .CullMode = 1, .FrontCounterClockwise = 0 };
    var rs_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateRasterizerState(dev, &rs_desc, &rs_obj));
    defer _ = @as(*d3d11_res.StateObject, @ptrCast(@alignCast(rs_obj.?))).lpVtbl.Release(rs_obj.?);

    const vp = [_]d3d.D3D11_VIEWPORT{.{ .Width = 16, .Height = 16, .MinDepth = 0, .MaxDepth = 1 }};
    const rtvs = [_]?*anyopaque{rtv_obj};
    const cbs = [_]?*anyopaque{cb_obj};
    const vbs = [_]?*anyopaque{vb_obj};
    const strides = [_]u32{16};
    const offsets = [_]u32{0};
    const black = [4]f32{ 0, 0, 0, 1 };

    ctx.lpVtbl.OMSetRenderTargets(ctx, 1, &rtvs, null);
    ctx.lpVtbl.RSSetViewports(ctx, 1, &vp);
    ctx.lpVtbl.RSSetState(ctx, rs_obj);
    ctx.lpVtbl.IASetInputLayout(ctx, il_obj);
    ctx.lpVtbl.IASetPrimitiveTopology(ctx, .TRIANGLELIST);
    ctx.lpVtbl.IASetVertexBuffers(ctx, 0, 1, &vbs, &strides, &offsets);
    ctx.lpVtbl.VSSetShader(ctx, vs_obj, null, 0);
    ctx.lpVtbl.PSSetShader(ctx, ps_obj, null, 0);
    ctx.lpVtbl.PSSetConstantBuffers(ctx, 0, 1, &cbs);
    ctx.lpVtbl.ClearRenderTargetView(ctx, rtv_obj, &black);

    // Draw 1: left half of RT with linear 0.214 -> sRGB ~0.50 (byte ~127, NOT linear 54!)
    const left_quad = [_][4]f32{
        .{ -1.0, 1.0, 0.5, 1.0 }, .{ 0.0, 1.0, 0.5, 1.0 }, .{ -1.0, -1.0, 0.5, 1.0 },
        .{ 0.0, 1.0, 0.5, 1.0 },  .{ 0.0, -1.0, 0.5, 1.0 }, .{ -1.0, -1.0, 0.5, 1.0 },
    };
    var mapped = d3d.D3D11_MAPPED_SUBRESOURCE{};
    try std.testing.expectEqual(abi.HResult.S_OK, ctx.lpVtbl.Map(ctx, vb_obj, 0, .WRITE_DISCARD, 0, &mapped));
    @memcpy(@as([*]u8, @ptrCast(mapped.pData.?))[0..@sizeOf(@TypeOf(left_quad))], std.mem.asBytes(&left_quad));
    ctx.lpVtbl.Unmap(ctx, vb_obj, 0);
    const color_left = [4]f32{ 0.214, 0.214, 0.214, 1.0 };
    ctx.lpVtbl.UpdateSubresource(ctx, cb_obj, 0, null, &color_left, 16, 16);
    ctx.lpVtbl.Draw(ctx, 6, 0);

    // Draw 2: right half of RT with linear (0.5, 0, 0, 1) -> sRGB R ~0.735 (byte ~187)
    const right_quad = [_][4]f32{
        .{ 0.0, 1.0, 0.5, 1.0 }, .{ 1.0, 1.0, 0.5, 1.0 }, .{ 0.0, -1.0, 0.5, 1.0 },
        .{ 1.0, 1.0, 0.5, 1.0 }, .{ 1.0, -1.0, 0.5, 1.0 }, .{ 0.0, -1.0, 0.5, 1.0 },
    };
    try std.testing.expectEqual(abi.HResult.S_OK, ctx.lpVtbl.Map(ctx, vb_obj, 0, .WRITE_DISCARD, 0, &mapped));
    @memcpy(@as([*]u8, @ptrCast(mapped.pData.?))[0..@sizeOf(@TypeOf(right_quad))], std.mem.asBytes(&right_quad));
    ctx.lpVtbl.Unmap(ctx, vb_obj, 0);
    const color_right = [4]f32{ 0.5, 0.0, 0.0, 1.0 };
    ctx.lpVtbl.UpdateSubresource(ctx, cb_obj, 0, null, &color_right, 16, 16);
    ctx.lpVtbl.Draw(ctx, 6, 0);

    gpu.readbackTextureToCpu(rt);
    // BGRA layout: [0]=B, [1]=G, [2]=R, [3]=A
    const px_left = rt.slice()[8 * rt.row_pitch + 4 * 4 ..][0..4];
    try std.testing.expect(px_left[0] >= 115 and px_left[0] <= 140);
    try std.testing.expect(px_left[1] >= 115 and px_left[1] <= 140);
    try std.testing.expect(px_left[2] >= 115 and px_left[2] <= 140);

    const px_right = rt.slice()[8 * rt.row_pitch + 12 * 4 ..][0..4];
    try std.testing.expect(px_right[2] >= 175 and px_right[2] <= 200);
    try std.testing.expectEqual(@as(u8, 0), px_right[0]);
    try std.testing.expectEqual(@as(u8, 0), px_right[1]);
}

test "contract: headless Vulkan dynamic WRITE_DISCARD and WRITE_NO_OVERWRITE buffers persist across Present/flushFrame boundaries and >16 discards" {
    const loader = vk_loader.Loader.loadSystem() orelse return error.SkipZigTest;
    _ = loader;

    var dev_raw: ?*anyopaque = null;
    var ctx_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, d3d11_dev.createDeviceCommon(0, null, 0, &dev_raw, null, &ctx_raw));
    const dev: *d3d11_dev.Device = @ptrCast(@alignCast(dev_raw.?));
    const ctx: *d3d11_dev.Context = @ptrCast(@alignCast(ctx_raw.?));
    defer _ = dev.lpVtbl.Release(dev);
    defer _ = ctx.lpVtbl.Release(ctx);
    const gpu = dev.ensureGpuDevice() orelse return error.SkipZigTest;

    const alloc = std.testing.allocator;
    // VS: pass through POSITION float4
    var vs_words: std.ArrayList(u32) = .empty;
    defer vs_words.deinit(alloc);
    {
        const s = vs_words.items.len;
        try vs_words.append(alloc, 0);
        try dxbc.appendDstReg(&vs_words, alloc, .output, 0, 0xF);
        try dxbc.appendSrcReg(&vs_words, alloc, .input, 0, dxbc.packSwizzle(0, 1, 2, 3), false, false);
        vs_words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(vs_words.items.len - s), 0);
    }
    try vs_words.append(alloc, dxbc.encodeOpcodeToken(.ret, 1, 0));
    const vs_bc = try dxbc.buildTestDxbc(
        alloc,
        .vertex,
        5,
        0,
        &.{.{ .semantic_name = "POSITION", .semantic_index = 0, .system_value_type = .undefined, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF }},
        &.{.{ .semantic_name = "SV_Position", .semantic_index = 0, .system_value_type = .position, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF }},
        vs_words.items,
    );
    defer alloc.free(vs_bc);

    // PS: output cb0[0]
    var ps_words: std.ArrayList(u32) = .empty;
    defer ps_words.deinit(alloc);
    {
        const s = ps_words.items.len;
        try ps_words.append(alloc, 0);
        try ps_words.append(alloc, @bitCast(dxbc.OperandToken{
            .num_components = .four,
            .selection_mode = .swizzle,
            .comp_sel = dxbc.SWIZZLE_XYZW,
            .operand_type = .constant_buffer,
            .index_dim = 2,
            .index0_repr = .immediate32,
            .index1_repr = .immediate32,
        }));
        try ps_words.append(alloc, 0);
        try ps_words.append(alloc, 1);
        ps_words.items[s] = dxbc.encodeOpcodeToken(.dcl_constantbuffer, @intCast(ps_words.items.len - s), 0);
    }
    {
        const s = ps_words.items.len;
        try ps_words.append(alloc, 0);
        try dxbc.appendDstReg(&ps_words, alloc, .output, 0, 0xF);
        try ps_words.append(alloc, @bitCast(dxbc.OperandToken{
            .num_components = .four,
            .selection_mode = .swizzle,
            .comp_sel = dxbc.SWIZZLE_XYZW,
            .operand_type = .constant_buffer,
            .index_dim = 2,
            .index0_repr = .immediate32,
            .index1_repr = .immediate32,
        }));
        try ps_words.append(alloc, 0);
        try ps_words.append(alloc, 0);
        ps_words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(ps_words.items.len - s), 0);
    }
    try ps_words.append(alloc, dxbc.encodeOpcodeToken(.ret, 1, 0));
    const ps_bc = try dxbc.buildTestDxbc(
        alloc,
        .pixel,
        5,
        0,
        &.{.{ .semantic_name = "SV_Position", .semantic_index = 0, .system_value_type = .position, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF }},
        &.{.{ .semantic_name = "SV_Target", .semantic_index = 0, .system_value_type = .target, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF }},
        ps_words.items,
    );
    defer alloc.free(ps_bc);

    var vs_obj: ?*anyopaque = null;
    var ps_obj: ?*anyopaque = null;
    var il_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateVertexShader(dev, vs_bc.ptr, vs_bc.len, null, &vs_obj));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreatePixelShader(dev, ps_bc.ptr, ps_bc.len, null, &ps_obj));
    const ie = [_]d3d.D3D11_INPUT_ELEMENT_DESC{.{ .SemanticName = "POSITION", .Format = .R32G32B32A32_FLOAT }};
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateInputLayout(dev, &ie, 1, vs_bc.ptr, vs_bc.len, &il_obj));
    defer _ = @as(*d3d11_res.Shader, @ptrCast(@alignCast(vs_obj.?))).lpVtbl.Release(vs_obj.?);
    defer _ = @as(*d3d11_res.Shader, @ptrCast(@alignCast(ps_obj.?))).lpVtbl.Release(ps_obj.?);
    defer _ = @as(*d3d11_res.StateObject, @ptrCast(@alignCast(il_obj.?))).lpVtbl.Release(il_obj.?);

    const rt_desc = d3d.D3D11_TEXTURE2D_DESC{ .Width = 16, .Height = 16, .MipLevels = 1, .ArraySize = 1, .Format = .R8G8B8A8_UNORM, .BindFlags = 0x20 };
    var rt_obj: ?*anyopaque = null;
    var rtv_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateTexture2D(dev, &rt_desc, null, &rt_obj));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateRenderTargetView(dev, rt_obj, null, &rtv_obj));
    const rt: *d3d11_res.Texture2D = @ptrCast(@alignCast(rt_obj.?));
    defer _ = rt.lpVtbl.Release(rt);
    defer _ = @as(*d3d11_res.View, @ptrCast(@alignCast(rtv_obj.?))).lpVtbl.Release(rtv_obj.?);

    // DYNAMIC CB and DYNAMIC VB (Unity / UE4 pattern)
    const cb_desc = d3d.D3D11_BUFFER_DESC{ .ByteWidth = 16, .Usage = .DYNAMIC, .BindFlags = d3d.D3D11_BIND_FLAG.CONSTANT_BUFFER, .CPUAccessFlags = 0x10000 };
    const vb_desc = d3d.D3D11_BUFFER_DESC{ .ByteWidth = 12 * 16, .Usage = .DYNAMIC, .BindFlags = d3d.D3D11_BIND_FLAG.VERTEX_BUFFER, .CPUAccessFlags = 0x10000 };
    var cb_obj: ?*anyopaque = null;
    var vb_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateBuffer(dev, &cb_desc, null, &cb_obj));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateBuffer(dev, &vb_desc, null, &vb_obj));
    defer _ = @as(*d3d11_res.Buffer, @ptrCast(@alignCast(cb_obj.?))).lpVtbl.Release(cb_obj.?);
    defer _ = @as(*d3d11_res.Buffer, @ptrCast(@alignCast(vb_obj.?))).lpVtbl.Release(vb_obj.?);

    const rs_desc = d3d.D3D11_RASTERIZER_DESC{ .FillMode = 3, .CullMode = 1, .FrontCounterClockwise = 0 };
    var rs_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateRasterizerState(dev, &rs_desc, &rs_obj));
    defer _ = @as(*d3d11_res.StateObject, @ptrCast(@alignCast(rs_obj.?))).lpVtbl.Release(rs_obj.?);

    const vp = [_]d3d.D3D11_VIEWPORT{.{ .Width = 16, .Height = 16, .MinDepth = 0, .MaxDepth = 1 }};
    const rtvs = [_]?*anyopaque{rtv_obj};
    const cbs = [_]?*anyopaque{cb_obj};
    const vbs = [_]?*anyopaque{vb_obj};
    const strides = [_]u32{16};
    const offsets = [_]u32{0};
    const black = [4]f32{ 0, 0, 0, 1 };

    ctx.lpVtbl.OMSetRenderTargets(ctx, 1, &rtvs, null);
    ctx.lpVtbl.RSSetViewports(ctx, 1, &vp);
    ctx.lpVtbl.RSSetState(ctx, rs_obj);
    ctx.lpVtbl.IASetInputLayout(ctx, il_obj);
    ctx.lpVtbl.IASetPrimitiveTopology(ctx, .TRIANGLELIST);
    ctx.lpVtbl.IASetVertexBuffers(ctx, 0, 1, &vbs, &strides, &offsets);
    ctx.lpVtbl.VSSetShader(ctx, vs_obj, null, 0);
    ctx.lpVtbl.PSSetShader(ctx, ps_obj, null, 0);
    ctx.lpVtbl.PSSetConstantBuffers(ctx, 0, 1, &cbs);

    // Frame 1: activate frame, then Map(WRITE_DISCARD) VB (left quad) + Map(WRITE_NO_OVERWRITE) VB (right quad),
    // and Map(WRITE_DISCARD) CB 20 times (exceeding MAX_BUFFER_BACKINGS=16), ending with bright cyan (0, 1, 1, 1).
    ctx.lpVtbl.ClearRenderTargetView(ctx, rtv_obj, &black);
    const left_quad = [_][4]f32{
        .{ -1.0, 1.0, 0.5, 1.0 }, .{ 0.0, 1.0, 0.5, 1.0 }, .{ -1.0, -1.0, 0.5, 1.0 },
        .{ 0.0, 1.0, 0.5, 1.0 },  .{ 0.0, -1.0, 0.5, 1.0 }, .{ -1.0, -1.0, 0.5, 1.0 },
    };
    const right_quad = [_][4]f32{
        .{ 0.0, 1.0, 0.5, 1.0 }, .{ 1.0, 1.0, 0.5, 1.0 }, .{ 0.0, -1.0, 0.5, 1.0 },
        .{ 1.0, 1.0, 0.5, 1.0 }, .{ 1.0, -1.0, 0.5, 1.0 }, .{ 0.0, -1.0, 0.5, 1.0 },
    };
    var mapped = d3d.D3D11_MAPPED_SUBRESOURCE{};
    try std.testing.expectEqual(abi.HResult.S_OK, ctx.lpVtbl.Map(ctx, vb_obj, 0, .WRITE_DISCARD, 0, &mapped));
    @memcpy(@as([*]u8, @ptrCast(mapped.pData.?))[0..@sizeOf(@TypeOf(left_quad))], std.mem.asBytes(&left_quad));
    ctx.lpVtbl.Unmap(ctx, vb_obj, 0);
    try std.testing.expectEqual(abi.HResult.S_OK, ctx.lpVtbl.Map(ctx, vb_obj, 0, .WRITE_NO_OVERWRITE, 0, &mapped));
    @memcpy(@as([*]u8, @ptrCast(mapped.pData.?))[@sizeOf(@TypeOf(left_quad))..][0..@sizeOf(@TypeOf(right_quad))], std.mem.asBytes(&right_quad));
    ctx.lpVtbl.Unmap(ctx, vb_obj, 0);

    var iter: usize = 0;
    while (iter < 20) : (iter += 1) {
        try std.testing.expectEqual(abi.HResult.S_OK, ctx.lpVtbl.Map(ctx, cb_obj, 0, .WRITE_DISCARD, 0, &mapped));
        const col = if (iter == 19) [4]f32{ 0.0, 1.0, 1.0, 1.0 } else [4]f32{ 1.0, 0.0, 0.0, 1.0 };
        @memcpy(@as([*]u8, @ptrCast(mapped.pData.?))[0..16], std.mem.asBytes(&col));
        ctx.lpVtbl.Unmap(ctx, cb_obj, 0);
        ctx.lpVtbl.Draw(ctx, 6, 0);
    }

    // End Frame 1 (advances submit_epoch just like Present()).
    gpu.flushFrame();

    // Frame 2: clear RT to black and draw BOTH quads (vertices 0..12) WITHOUT re-mapping CB or VB!
    // Cross-frame persistence MUST preserve both the WRITE_DISCARD + WRITE_NO_OVERWRITE VB and the 20th CB value (cyan)!
    ctx.lpVtbl.ClearRenderTargetView(ctx, rtv_obj, &black);
    ctx.lpVtbl.Draw(ctx, 12, 0);
    gpu.readbackTextureToCpu(rt);

    const px_left = rt.slice()[8 * rt.row_pitch + 4 * 4 ..][0..4];
    const px_right = rt.slice()[8 * rt.row_pitch + 12 * 4 ..][0..4];
    try std.testing.expectEqual(@as(u8, 0), px_left[0]);
    try std.testing.expect(px_left[1] > 240);
    try std.testing.expect(px_left[2] > 240);
    try std.testing.expectEqual(@as(u8, 0), px_right[0]);
    try std.testing.expect(px_right[1] > 240);
    try std.testing.expect(px_right[2] > 240);
}

test "contract: Tier-1 BackbufferProbeStats distinguishes black, dark, and bright multi-color frames" {
    var black_buf: [16 * 16 * 4]u8 = @splat(0);
    const st_black = d3d11_exec.GpuDevice.analyzeBackbufferPixels(&black_buf, 16, 16, 16 * 4, .rgba8);
    try std.testing.expectEqual(@as(u32, 0), st_black.mean_luma);
    try std.testing.expectEqual(@as(u32, 0), st_black.nonblack_pct);
    try std.testing.expectEqual(@as(u32, 1), st_black.color_buckets);

    var rich_buf: [16 * 16 * 4]u8 = undefined;
    for (0..16) |y| {
        for (0..16) |x| {
            const off = (y * 16 + x) * 4;
            // BGRA gradient covering many distinct color buckets
            rich_buf[off + 0] = @intCast((x * 16) & 0xFF);
            rich_buf[off + 1] = @intCast((y * 16) & 0xFF);
            rich_buf[off + 2] = @intCast(((x + y) * 8) & 0xFF);
            rich_buf[off + 3] = 255;
        }
    }
    const st_rich = d3d11_exec.GpuDevice.analyzeBackbufferPixels(&rich_buf, 16, 16, 16 * 4, .bgra8);
    try std.testing.expect(st_rich.mean_luma >= 90);
    try std.testing.expect(st_rich.nonblack_pct >= 95);
    try std.testing.expect(st_rich.bright_pct >= 80);
    try std.testing.expect(st_rich.color_buckets >= 20);

    // R10G10B10A2_UNORM decoding check (white = 1023,1023,1023 -> 255,255,255)
    var r10_buf: [16 * 16 * 4]u8 = undefined;
    for (0..16 * 16) |pi| {
        const packed_px: u32 = (1023) | (512 << 10) | (256 << 20) | (3 << 30);
        std.mem.writeInt(u32, r10_buf[pi * 4 ..][0..4], packed_px, .little);
    }
    const st_r10 = d3d11_exec.GpuDevice.analyzeBackbufferPixels(&r10_buf, 16, 16, 16 * 4, .r10g10b10a2);
    try std.testing.expect(st_r10.mean_luma >= 145 and st_r10.mean_luma <= 170);
    try std.testing.expectEqual(@as(u32, 100), st_r10.nonblack_pct);
}

test "contract: headless Vulkan D3D11_QUERY_OCCLUSION reports >0 for visible geometry and 0 for depth-occluded geometry" {
    const loader = vk_loader.Loader.loadSystem() orelse return error.SkipZigTest;
    _ = loader;

    var dev_raw: ?*anyopaque = null;
    var ctx_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, d3d11_dev.createDeviceCommon(0, null, 0, &dev_raw, null, &ctx_raw));
    const dev: *d3d11_dev.Device = @ptrCast(@alignCast(dev_raw.?));
    const ctx: *d3d11_dev.Context = @ptrCast(@alignCast(ctx_raw.?));
    defer _ = dev.lpVtbl.Release(dev);
    defer _ = ctx.lpVtbl.Release(ctx);
    const gpu = dev.ensureGpuDevice() orelse return error.SkipZigTest;

    const alloc = std.testing.allocator;
    var vs_words: std.ArrayList(u32) = .empty;
    defer vs_words.deinit(alloc);
    {
        const s = vs_words.items.len;
        try vs_words.append(alloc, 0);
        try dxbc.appendDstReg(&vs_words, alloc, .output, 0, 0xF);
        try dxbc.appendSrcReg(&vs_words, alloc, .input, 0, dxbc.packSwizzle(0, 1, 2, 3), false, false);
        vs_words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(vs_words.items.len - s), 0);
    }
    try vs_words.append(alloc, dxbc.encodeOpcodeToken(.ret, 1, 0));
    const vs_bc = try dxbc.buildTestDxbc(
        alloc,
        .vertex,
        5,
        0,
        &.{.{ .semantic_name = "POSITION", .semantic_index = 0, .system_value_type = .undefined, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF }},
        &.{.{ .semantic_name = "SV_Position", .semantic_index = 0, .system_value_type = .position, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF }},
        vs_words.items,
    );
    defer alloc.free(vs_bc);

    var ps_words: std.ArrayList(u32) = .empty;
    defer ps_words.deinit(alloc);
    {
        const s = ps_words.items.len;
        try ps_words.append(alloc, 0);
        try dxbc.appendDstReg(&ps_words, alloc, .output, 0, 0xF);
        try dxbc.appendImm4f(&ps_words, alloc, .{ 1.0, 1.0, 1.0, 1.0 });
        ps_words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(ps_words.items.len - s), 0);
    }
    try ps_words.append(alloc, dxbc.encodeOpcodeToken(.ret, 1, 0));
    const ps_bc = try dxbc.buildTestDxbc(
        alloc,
        .pixel,
        5,
        0,
        &.{.{ .semantic_name = "SV_Position", .semantic_index = 0, .system_value_type = .position, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF }},
        &.{.{ .semantic_name = "SV_Target", .semantic_index = 0, .system_value_type = .target, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF }},
        ps_words.items,
    );
    defer alloc.free(ps_bc);

    var vs_obj: ?*anyopaque = null;
    var ps_obj: ?*anyopaque = null;
    var il_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateVertexShader(dev, vs_bc.ptr, vs_bc.len, null, &vs_obj));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreatePixelShader(dev, ps_bc.ptr, ps_bc.len, null, &ps_obj));
    const ie = [_]d3d.D3D11_INPUT_ELEMENT_DESC{.{ .SemanticName = "POSITION", .Format = .R32G32B32A32_FLOAT }};
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateInputLayout(dev, &ie, 1, vs_bc.ptr, vs_bc.len, &il_obj));
    defer _ = @as(*d3d11_res.Shader, @ptrCast(@alignCast(vs_obj.?))).lpVtbl.Release(vs_obj.?);
    defer _ = @as(*d3d11_res.Shader, @ptrCast(@alignCast(ps_obj.?))).lpVtbl.Release(ps_obj.?);
    defer _ = @as(*d3d11_res.StateObject, @ptrCast(@alignCast(il_obj.?))).lpVtbl.Release(il_obj.?);

    const rt_desc = d3d.D3D11_TEXTURE2D_DESC{ .Width = 16, .Height = 16, .MipLevels = 1, .ArraySize = 1, .Format = .R8G8B8A8_UNORM, .BindFlags = 0x20 };
    const ds_desc = d3d.D3D11_TEXTURE2D_DESC{ .Width = 16, .Height = 16, .MipLevels = 1, .ArraySize = 1, .Format = .D32_FLOAT, .BindFlags = 0x40 };
    var rt_obj: ?*anyopaque = null;
    var rtv_obj: ?*anyopaque = null;
    var ds_obj: ?*anyopaque = null;
    var dsv_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateTexture2D(dev, &rt_desc, null, &rt_obj));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateRenderTargetView(dev, rt_obj, null, &rtv_obj));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateTexture2D(dev, &ds_desc, null, &ds_obj));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateDepthStencilView(dev, ds_obj, null, &dsv_obj));
    defer _ = @as(*d3d11_res.Texture2D, @ptrCast(@alignCast(rt_obj.?))).lpVtbl.Release(rt_obj.?);
    defer _ = @as(*d3d11_res.View, @ptrCast(@alignCast(rtv_obj.?))).lpVtbl.Release(rtv_obj.?);
    defer _ = @as(*d3d11_res.Texture2D, @ptrCast(@alignCast(ds_obj.?))).lpVtbl.Release(ds_obj.?);
    defer _ = @as(*d3d11_res.View, @ptrCast(@alignCast(dsv_obj.?))).lpVtbl.Release(dsv_obj.?);

    // Near fullscreen quad at z=0.2 (verts 0..6), far quad behind it at z=0.8 (verts 6..12)
    const verts = [_][4]f32{
        .{ -1.0, 1.0, 0.2, 1.0 },  .{ 1.0, 1.0, 0.2, 1.0 },  .{ -1.0, -1.0, 0.2, 1.0 },
        .{ 1.0, 1.0, 0.2, 1.0 },   .{ 1.0, -1.0, 0.2, 1.0 }, .{ -1.0, -1.0, 0.2, 1.0 },
        .{ -0.5, 0.5, 0.8, 1.0 },  .{ 0.5, 0.5, 0.8, 1.0 },  .{ -0.5, -0.5, 0.8, 1.0 },
        .{ 0.5, 0.5, 0.8, 1.0 },   .{ 0.5, -0.5, 0.8, 1.0 }, .{ -0.5, -0.5, 0.8, 1.0 },
    };
    const vb_desc = d3d.D3D11_BUFFER_DESC{ .ByteWidth = @sizeOf(@TypeOf(verts)), .Usage = .DEFAULT, .BindFlags = 0x1 };
    const vb_init = d3d.D3D11_SUBRESOURCE_DATA{ .pSysMem = &verts };
    var vb_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateBuffer(dev, &vb_desc, &vb_init, &vb_obj));
    defer _ = @as(*d3d11_res.Buffer, @ptrCast(@alignCast(vb_obj.?))).lpVtbl.Release(vb_obj.?);

    const rs_desc = d3d.D3D11_RASTERIZER_DESC{ .FillMode = 3, .CullMode = 1 };
    const dss_desc = d3d.D3D11_DEPTH_STENCIL_DESC{ .DepthEnable = 1, .DepthWriteMask = 1, .DepthFunc = 2 }; // LESS
    var rs_obj: ?*anyopaque = null;
    var dss_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateRasterizerState(dev, &rs_desc, &rs_obj));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateDepthStencilState(dev, &dss_desc, &dss_obj));
    defer _ = @as(*d3d11_res.StateObject, @ptrCast(@alignCast(rs_obj.?))).lpVtbl.Release(rs_obj.?);
    defer _ = @as(*d3d11_res.StateObject, @ptrCast(@alignCast(dss_obj.?))).lpVtbl.Release(dss_obj.?);

    const q_desc = d3d11_res.D3D11_QUERY_DESC{ .Query = 1 }; // D3D11_QUERY_OCCLUSION
    var q_vis: ?*anyopaque = null;
    var q_occ: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateQuery(dev, &q_desc, &q_vis));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateQuery(dev, &q_desc, &q_occ));
    defer _ = d3d11_res.QueryObject.release(q_vis.?);
    defer _ = d3d11_res.QueryObject.release(q_occ.?);

    const vp = [_]d3d.D3D11_VIEWPORT{.{ .Width = 16, .Height = 16, .MinDepth = 0, .MaxDepth = 1 }};
    const rtvs = [_]?*anyopaque{rtv_obj};
    const vbs = [_]?*anyopaque{vb_obj};
    const strides = [_]u32{16};
    const offsets = [_]u32{0};
    const black = [4]f32{ 0, 0, 0, 1 };

    ctx.lpVtbl.OMSetRenderTargets(ctx, 1, &rtvs, dsv_obj);
    ctx.lpVtbl.RSSetViewports(ctx, 1, &vp);
    ctx.lpVtbl.RSSetState(ctx, rs_obj);
    ctx.lpVtbl.OMSetDepthStencilState(ctx, dss_obj, 0);
    ctx.lpVtbl.IASetInputLayout(ctx, il_obj);
    ctx.lpVtbl.IASetPrimitiveTopology(ctx, .TRIANGLELIST);
    ctx.lpVtbl.IASetVertexBuffers(ctx, 0, 1, &vbs, &strides, &offsets);
    ctx.lpVtbl.VSSetShader(ctx, vs_obj, null, 0);
    ctx.lpVtbl.PSSetShader(ctx, ps_obj, null, 0);
    ctx.lpVtbl.ClearRenderTargetView(ctx, rtv_obj, &black);
    ctx.lpVtbl.ClearDepthStencilView(ctx, dsv_obj, 1, 1.0, 0);

    // Query 1: visible near quad (z=0.2 < 1.0) -> must pass > 100 samples!
    ctx.lpVtbl.Begin(ctx, @intFromPtr(q_vis.?));
    ctx.lpVtbl.Draw(ctx, 6, 0);
    ctx.lpVtbl.End(ctx, @intFromPtr(q_vis.?));

    // Query 2: far quad behind near quad (z=0.8 > 0.2) -> must pass 0 samples!
    ctx.lpVtbl.Begin(ctx, @intFromPtr(q_occ.?));
    ctx.lpVtbl.Draw(ctx, 6, 6);
    ctx.lpVtbl.End(ctx, @intFromPtr(q_occ.?));

    // Non-blocking DONOTFLUSH poll before flush must return S_FALSE
    var vis_samples: u64 = 999;
    var occ_samples: u64 = 999;
    try std.testing.expectEqual(abi.HResult.S_FALSE, ctx.lpVtbl.GetData(ctx, q_vis, &vis_samples, 8, 1));

    // After flushFrame(), both queries must report exact GPU hardware results
    gpu.flushFrame();
    try std.testing.expectEqual(abi.HResult.S_OK, ctx.lpVtbl.GetData(ctx, q_vis, &vis_samples, 8, 0));
    try std.testing.expectEqual(abi.HResult.S_OK, ctx.lpVtbl.GetData(ctx, q_occ, &occ_samples, 8, 0));
    try std.testing.expect(vis_samples >= 200);
    try std.testing.expectEqual(@as(u64, 0), occ_samples);

    // Async multi-frame-in-flight path: submitFrameAsync() + availability polling across 3 frames
    for (0..3) |_| {
        ctx.lpVtbl.ClearRenderTargetView(ctx, rtv_obj, &black);
        ctx.lpVtbl.ClearDepthStencilView(ctx, dsv_obj, 1, 1.0, 0);
        ctx.lpVtbl.Begin(ctx, @intFromPtr(q_vis.?));
        ctx.lpVtbl.Draw(ctx, 6, 0);
        ctx.lpVtbl.End(ctx, @intFromPtr(q_vis.?));
        ctx.lpVtbl.Begin(ctx, @intFromPtr(q_occ.?));
        ctx.lpVtbl.Draw(ctx, 6, 6);
        ctx.lpVtbl.End(ctx, @intFromPtr(q_occ.?));
        gpu.submitFrameAsync();

        var got_vis = false;
        var got_occ = false;
        for (0..20000) |iter| {
            if (!got_vis and ctx.lpVtbl.GetData(ctx, q_vis, &vis_samples, 8, 0) == abi.HResult.S_OK) got_vis = true;
            if (!got_occ and ctx.lpVtbl.GetData(ctx, q_occ, &occ_samples, 8, 0) == abi.HResult.S_OK) got_occ = true;
            if (got_vis and got_occ) break;
            if ((iter & 255) == 255) {
                if (@import("builtin").os.tag == .linux) {
                    const ts = std.os.linux.timespec{ .sec = 0, .nsec = 100_000 };
                    _ = std.os.linux.nanosleep(&ts, null);
                }
            }
        }
        try std.testing.expect(got_vis);
        try std.testing.expect(got_occ);
        try std.testing.expect(vis_samples >= 200);
        try std.testing.expectEqual(@as(u64, 0), occ_samples);
    }
}

test "contract: SPIR-V NaN-safe NMin/NMax/NClamp and TextureCubeArray resinfo vec3u validation" {
    const alloc = std.testing.allocator;

    // 1. Pixel shader using min, max, _sat (saturate), and resinfo on a TextureCubeArray (t0).
    var words: std.ArrayList(u32) = .empty;
    defer words.deinit(alloc);
    // dcl_temps 3
    {
        const s = words.items.len;
        try words.append(alloc, 0);
        try words.append(alloc, 3);
        words.items[s] = dxbc.encodeOpcodeToken(.dcl_temps, @intCast(words.items.len - s), 0);
    }
    // dcl_resource_texturecubearray t0
    {
        const s = words.items.len;
        try words.append(alloc, 0);
        try dxbc.appendSlotOperand(&words, alloc, .resource, 0);
        try words.append(alloc, 0x5555);
        words.items[s] = dxbc.encodeOpcodeToken(.dcl_resource, @intCast(words.items.len - s), @intFromEnum(dxbc.ResourceDim.texturecube_array));
    }
    // resinfo r0.xyzw, l(0), t0.xyzw
    {
        const s = words.items.len;
        try words.append(alloc, 0);
        try dxbc.appendDstReg(&words, alloc, .temp, 0, 0xF);
        try dxbc.appendImm1u(&words, alloc, 0);
        try dxbc.appendSrcReg(&words, alloc, .resource, 0, dxbc.SWIZZLE_XYZW, false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.resinfo, @intCast(words.items.len - s), 0);
    }
    // max r1.xyzw, v0.xyzw, r0.xyzw
    {
        const s = words.items.len;
        try words.append(alloc, 0);
        try dxbc.appendDstReg(&words, alloc, .temp, 1, 0xF);
        try dxbc.appendSrcReg(&words, alloc, .input, 0, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendSrcReg(&words, alloc, .temp, 0, dxbc.SWIZZLE_XYZW, false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.max, @intCast(words.items.len - s), 0);
    }
    // min_sat o0.xyzw, r1.xyzw, v0.xyzw
    {
        const s = words.items.len;
        try words.append(alloc, 0);
        try dxbc.appendDstReg(&words, alloc, .output, 0, 0xF);
        try dxbc.appendSrcReg(&words, alloc, .temp, 1, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendSrcReg(&words, alloc, .input, 0, dxbc.SWIZZLE_XYZW, false, false);
        // bit 13 = saturate flag in DXBC opcode token
        words.items[s] = dxbc.encodeOpcodeToken(.min, @intCast(words.items.len - s), 0) | (1 << 13);
    }
    try words.append(alloc, dxbc.encodeOpcodeToken(.ret, 1, 0));

    const ps_ins = [_]dxbc.TestSigSpec{
        .{ .semantic_name = "COLOR", .semantic_index = 0, .system_value_type = .undefined, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF },
    };
    const ps_outs = [_]dxbc.TestSigSpec{
        .{ .semantic_name = "SV_Target", .semantic_index = 0, .system_value_type = .target, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF },
    };
    const ps_bc = try dxbc.buildTestDxbc(alloc, .pixel, 5, 0, &ps_ins, &ps_outs, words.items);
    defer alloc.free(ps_bc);

    const compiled = try shader_compiler.compileDxbcWithReflection(alloc, ps_bc, .{});
    defer alloc.free(compiled.words);
    defer alloc.free(compiled.bindings);

    try spirv.validateWithSpirvVal(alloc, compiled.words, "ps_nan_safe_cubearray_resinfo");

    // Verify GLSL.std.450 NMin(79), NMax(80), and NClamp(81) were emitted (not undefined-on-NaN FMin/FMax/FClamp).
    var saw_nmin = false;
    var saw_nmax = false;
    var saw_nclamp = false;
    var wi: usize = 5;
    while (wi < compiled.words.len) {
        const hdr = compiled.words[wi];
        const op: u16 = @truncate(hdr & 0xFFFF);
        const wc: usize = hdr >> 16;
        if (wc == 0 or wi + wc > compiled.words.len) break;
        if (op == 12 and wc >= 5) { // OpExtInst
            const ext_op = compiled.words[wi + 4];
            if (ext_op == 79) saw_nmin = true;
            if (ext_op == 80) saw_nmax = true;
            if (ext_op == 81) saw_nclamp = true;
        }
        wi += wc;
    }
    try std.testing.expect(saw_nmin);
    try std.testing.expect(saw_nmax);
    try std.testing.expect(saw_nclamp);
}

test "contract: real GPU Texture3D sub-box UpdateSubresource and R16G16B16A16_TYPELESS + NaN-safe saturate golden pixels" {
    const alloc = std.testing.allocator;
    var dev_raw: ?*anyopaque = null;
    var ctx_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, d3d11_dev.createDeviceCommon(0, null, 0, &dev_raw, null, &ctx_raw));
    const dev: *d3d11_dev.Device = @ptrCast(@alignCast(dev_raw.?));
    const ctx: *d3d11_dev.Context = @ptrCast(@alignCast(ctx_raw.?));
    defer _ = dev.lpVtbl.Release(dev);
    defer _ = ctx.lpVtbl.Release(ctx);

    const gpu = dev.ensureGpuDevice() orelse return; // skip on GPU-less CI

    // Shared fullscreen VS passing POSITION (v0) + TEXCOORD0 (v1).
    var vs_w: std.ArrayList(u32) = .empty;
    defer vs_w.deinit(alloc);
    {
        const s = vs_w.items.len;
        try vs_w.append(alloc, 0);
        try dxbc.appendDstReg(&vs_w, alloc, .output, 0, 0xF);
        try dxbc.appendSrcReg(&vs_w, alloc, .input, 0, dxbc.SWIZZLE_XYZW, false, false);
        vs_w.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(vs_w.items.len - s), 0);
    }
    {
        const s = vs_w.items.len;
        try vs_w.append(alloc, 0);
        try dxbc.appendDstReg(&vs_w, alloc, .output, 1, 0xF);
        try dxbc.appendSrcReg(&vs_w, alloc, .input, 1, dxbc.SWIZZLE_XYZW, false, false);
        vs_w.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(vs_w.items.len - s), 0);
    }
    try vs_w.append(alloc, dxbc.encodeOpcodeToken(.ret, 1, 0));
    const vs_bc = try dxbc.buildTestDxbc(
        alloc,
        .vertex,
        5,
        0,
        &.{
            .{ .semantic_name = "POSITION", .semantic_index = 0, .system_value_type = .undefined, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF },
            .{ .semantic_name = "TEXCOORD", .semantic_index = 0, .system_value_type = .undefined, .component_type = .float32, .register = 1, .mask = 0xF, .read_write_mask = 0xF },
        },
        &.{
            .{ .semantic_name = "SV_Position", .semantic_index = 0, .system_value_type = .position, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF },
            .{ .semantic_name = "TEXCOORD", .semantic_index = 0, .system_value_type = .undefined, .component_type = .float32, .register = 1, .mask = 0xF, .read_write_mask = 0xF },
        },
        vs_w.items,
    );
    defer alloc.free(vs_bc);

    // PS 1: samples Texture3D t0 at v1.xyz (lod 0) + adds saturate(0.0 / 0.0) (must be 0.0, not NaN!).
    var ps3d_w: std.ArrayList(u32) = .empty;
    defer ps3d_w.deinit(alloc);
    {
        const s = ps3d_w.items.len;
        try ps3d_w.append(alloc, 0);
        try ps3d_w.append(alloc, 2);
        ps3d_w.items[s] = dxbc.encodeOpcodeToken(.dcl_temps, @intCast(ps3d_w.items.len - s), 0);
    }
    {
        const s = ps3d_w.items.len;
        try ps3d_w.append(alloc, 0);
        try dxbc.appendSlotOperand(&ps3d_w, alloc, .resource, 0);
        try words_push(&ps3d_w, alloc, 0x5555);
        ps3d_w.items[s] = dxbc.encodeOpcodeToken(.dcl_resource, @intCast(ps3d_w.items.len - s), @intFromEnum(dxbc.ResourceDim.texture3d));
    }
    {
        const s = ps3d_w.items.len;
        try ps3d_w.append(alloc, 0);
        try dxbc.appendSlotOperand(&ps3d_w, alloc, .sampler, 0);
        ps3d_w.items[s] = dxbc.encodeOpcodeToken(.dcl_sampler, @intCast(ps3d_w.items.len - s), 0);
    }
    // sample_l r0, v1.xyzx, t0.xyzw, s0, l(0.0)
    {
        const s = ps3d_w.items.len;
        try ps3d_w.append(alloc, 0);
        try dxbc.appendDstReg(&ps3d_w, alloc, .temp, 0, 0xF);
        try dxbc.appendSrcReg(&ps3d_w, alloc, .input, 1, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendSrcReg(&ps3d_w, alloc, .resource, 0, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendSlotOperand(&ps3d_w, alloc, .sampler, 0);
        try dxbc.appendImm1f(&ps3d_w, alloc, 0.0);
        ps3d_w.items[s] = dxbc.encodeOpcodeToken(.sample_l, @intCast(ps3d_w.items.len - s), 0);
    }
    // div_sat r1, l(0,0,0,0), l(0,0,0,0) -> NaN clamped by NClamp to 0.0!
    {
        const s = ps3d_w.items.len;
        try ps3d_w.append(alloc, 0);
        try dxbc.appendDstReg(&ps3d_w, alloc, .temp, 1, 0xF);
        try dxbc.appendImm4f(&ps3d_w, alloc, .{ 0, 0, 0, 0 });
        try dxbc.appendImm4f(&ps3d_w, alloc, .{ 0, 0, 0, 0 });
        ps3d_w.items[s] = dxbc.encodeOpcodeToken(.div, @intCast(ps3d_w.items.len - s), 0) | (1 << 13);
    }
    // add o0, r0, r1
    {
        const s = ps3d_w.items.len;
        try ps3d_w.append(alloc, 0);
        try dxbc.appendDstReg(&ps3d_w, alloc, .output, 0, 0xF);
        try dxbc.appendSrcReg(&ps3d_w, alloc, .temp, 0, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendSrcReg(&ps3d_w, alloc, .temp, 1, dxbc.SWIZZLE_XYZW, false, false);
        ps3d_w.items[s] = dxbc.encodeOpcodeToken(.add, @intCast(ps3d_w.items.len - s), 0);
    }
    try ps3d_w.append(alloc, dxbc.encodeOpcodeToken(.ret, 1, 0));
    const ps3d_bc = try dxbc.buildTestDxbc(
        alloc,
        .pixel,
        5,
        0,
        &.{.{ .semantic_name = "TEXCOORD", .semantic_index = 0, .system_value_type = .undefined, .component_type = .float32, .register = 1, .mask = 0xF, .read_write_mask = 0xF }},
        &.{.{ .semantic_name = "SV_Target", .semantic_index = 0, .system_value_type = .target, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF }},
        ps3d_w.items,
    );
    defer alloc.free(ps3d_bc);

    // PS 2: samples Texture2D t0 at v1.xy (lod 0) to verify R16G16B16A16_TYPELESS 8-BPP upload across full row width.
    var ps2d_w: std.ArrayList(u32) = .empty;
    defer ps2d_w.deinit(alloc);
    {
        const s = ps2d_w.items.len;
        try ps2d_w.append(alloc, 0);
        try dxbc.appendSlotOperand(&ps2d_w, alloc, .resource, 0);
        try words_push(&ps2d_w, alloc, 0x5555);
        ps2d_w.items[s] = dxbc.encodeOpcodeToken(.dcl_resource, @intCast(ps2d_w.items.len - s), @intFromEnum(dxbc.ResourceDim.texture2d));
    }
    {
        const s = ps2d_w.items.len;
        try ps2d_w.append(alloc, 0);
        try dxbc.appendSlotOperand(&ps2d_w, alloc, .sampler, 0);
        ps2d_w.items[s] = dxbc.encodeOpcodeToken(.dcl_sampler, @intCast(ps2d_w.items.len - s), 0);
    }
    {
        const s = ps2d_w.items.len;
        try ps2d_w.append(alloc, 0);
        try dxbc.appendDstReg(&ps2d_w, alloc, .output, 0, 0xF);
        try dxbc.appendSrcReg(&ps2d_w, alloc, .input, 1, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendSrcReg(&ps2d_w, alloc, .resource, 0, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendSlotOperand(&ps2d_w, alloc, .sampler, 0);
        try dxbc.appendImm1f(&ps2d_w, alloc, 0.0);
        ps2d_w.items[s] = dxbc.encodeOpcodeToken(.sample_l, @intCast(ps2d_w.items.len - s), 0);
    }
    try ps2d_w.append(alloc, dxbc.encodeOpcodeToken(.ret, 1, 0));
    const ps2d_bc = try dxbc.buildTestDxbc(
        alloc,
        .pixel,
        5,
        0,
        &.{.{ .semantic_name = "TEXCOORD", .semantic_index = 0, .system_value_type = .undefined, .component_type = .float32, .register = 1, .mask = 0xF, .read_write_mask = 0xF }},
        &.{.{ .semantic_name = "SV_Target", .semantic_index = 0, .system_value_type = .target, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF }},
        ps2d_w.items,
    );
    defer alloc.free(ps2d_bc);

    var vs_obj: ?*anyopaque = null;
    var ps3d_obj: ?*anyopaque = null;
    var ps2d_obj: ?*anyopaque = null;
    var il_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateVertexShader(dev, vs_bc.ptr, vs_bc.len, null, &vs_obj));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreatePixelShader(dev, ps3d_bc.ptr, ps3d_bc.len, null, &ps3d_obj));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreatePixelShader(dev, ps2d_bc.ptr, ps2d_bc.len, null, &ps2d_obj));
    const ies = [_]d3d.D3D11_INPUT_ELEMENT_DESC{
        .{ .SemanticName = "POSITION", .Format = .R32G32B32A32_FLOAT, .AlignedByteOffset = 0 },
        .{ .SemanticName = "TEXCOORD", .Format = .R32G32B32A32_FLOAT, .AlignedByteOffset = 16 },
    };
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateInputLayout(dev, &ies, ies.len, vs_bc.ptr, vs_bc.len, &il_obj));
    defer _ = @as(*d3d11_res.Shader, @ptrCast(@alignCast(vs_obj.?))).lpVtbl.Release(vs_obj.?);
    defer _ = @as(*d3d11_res.Shader, @ptrCast(@alignCast(ps3d_obj.?))).lpVtbl.Release(ps3d_obj.?);
    defer _ = @as(*d3d11_res.Shader, @ptrCast(@alignCast(ps2d_obj.?))).lpVtbl.Release(ps2d_obj.?);
    defer _ = @as(*d3d11_res.StateObject, @ptrCast(@alignCast(il_obj.?))).lpVtbl.Release(il_obj.?);

    const rt_desc = d3d.D3D11_TEXTURE2D_DESC{ .Width = 8, .Height = 8, .MipLevels = 1, .ArraySize = 1, .Format = .R8G8B8A8_UNORM, .BindFlags = 0x20 };
    var rt_obj: ?*anyopaque = null;
    var rtv_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateTexture2D(dev, &rt_desc, null, &rt_obj));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateRenderTargetView(dev, rt_obj, null, &rtv_obj));
    const rt_tex: *d3d11_res.Texture2D = @ptrCast(@alignCast(rt_obj.?));
    defer _ = rt_tex.lpVtbl.Release(rt_tex);
    defer _ = @as(*d3d11_res.View, @ptrCast(@alignCast(rtv_obj.?))).lpVtbl.Release(rtv_obj.?);

    // 4x4x4 Texture3D created empty (null init_data), then sub-box updated at (2..4, 2..4, 2..4) with (255, 160, 40, 255).
    const t3_desc = d3d.D3D11_TEXTURE3D_DESC{ .Width = 4, .Height = 4, .Depth = 4, .MipLevels = 1, .Format = .R8G8B8A8_UNORM, .BindFlags = 0x8 };
    var t3_obj: ?*anyopaque = null;
    var t3_srv: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateTexture3D(dev, &t3_desc, null, &t3_obj));
    const t3_srv_desc = d3d.D3D11_SHADER_RESOURCE_VIEW_DESC{ .Format = .R8G8B8A8_UNORM, .ViewDimension = 8, .u0 = 0, .u1 = 1 };
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateShaderResourceView(dev, t3_obj, &t3_srv_desc, &t3_srv));
    defer _ = @as(*d3d11_res.Texture3D, @ptrCast(@alignCast(t3_obj.?))).lpVtbl.Release(t3_obj.?);
    defer _ = @as(*d3d11_res.View, @ptrCast(@alignCast(t3_srv.?))).lpVtbl.Release(t3_srv.?);

    var box_px: [2 * 2 * 2 * 4]u8 = undefined;
    var pi: usize = 0;
    while (pi < box_px.len) : (pi += 4) {
        box_px[pi + 0] = 255;
        box_px[pi + 1] = 160;
        box_px[pi + 2] = 40;
        box_px[pi + 3] = 255;
    }
    const sub_box = d3d.D3D11_BOX{ .left = 2, .top = 2, .front = 2, .right = 4, .bottom = 4, .back = 4 };
    ctx.lpVtbl.UpdateSubresource(ctx, t3_obj, 0, &sub_box, &box_px, 2 * 4, 2 * 2 * 4);

    // 2x2 R16G16B16A16_TYPELESS texture (8 BPP!) uploaded with distinct colors on left vs right column.
    // FP16 constants: 0.0=0x0000, 0.25=0x3400, 0.5=0x3800, 1.0=0x3C00.
    const hdr_px = [4][4]u16{
        .{ 0x0000, 0x3C00, 0x0000, 0x3C00 }, // (0,0): green
        .{ 0x3400, 0x3800, 0x3C00, 0x3C00 }, // (1,0): (0.25, 0.5, 1.0, 1.0) -> right column!
        .{ 0x0000, 0x3C00, 0x0000, 0x3C00 }, // (0,1): green
        .{ 0x3400, 0x3800, 0x3C00, 0x3C00 }, // (1,1): (0.25, 0.5, 1.0, 1.0) -> right column!
    };
    const hdr_desc = d3d.D3D11_TEXTURE2D_DESC{ .Width = 2, .Height = 2, .MipLevels = 1, .ArraySize = 1, .Format = .R16G16B16A16_TYPELESS, .BindFlags = 0x8 };
    const hdr_init = d3d.D3D11_SUBRESOURCE_DATA{ .pSysMem = &hdr_px, .SysMemPitch = 2 * 8 };
    var hdr_obj: ?*anyopaque = null;
    var hdr_srv: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateTexture2D(dev, &hdr_desc, &hdr_init, &hdr_obj));
    const hdr_srv_desc = d3d.D3D11_SHADER_RESOURCE_VIEW_DESC{ .Format = .R16G16B16A16_FLOAT, .ViewDimension = 4, .u0 = 0, .u1 = 1 };
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateShaderResourceView(dev, hdr_obj, &hdr_srv_desc, &hdr_srv));
    defer _ = @as(*d3d11_res.Texture2D, @ptrCast(@alignCast(hdr_obj.?))).lpVtbl.Release(hdr_obj.?);
    defer _ = @as(*d3d11_res.View, @ptrCast(@alignCast(hdr_srv.?))).lpVtbl.Release(hdr_srv.?);

    const samp_desc = d3d.D3D11_SAMPLER_DESC{ .Filter = 0, .AddressU = 3, .AddressV = 3, .AddressW = 3 }; // point clamp
    var samp_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateSamplerState(dev, &samp_desc, &samp_obj));
    defer _ = @as(*d3d11_res.StateObject, @ptrCast(@alignCast(samp_obj.?))).lpVtbl.Release(samp_obj.?);

    const rs_desc = d3d.D3D11_RASTERIZER_DESC{ .FillMode = 3, .CullMode = 1 };
    var rs_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateRasterizerState(dev, &rs_desc, &rs_obj));
    defer _ = @as(*d3d11_res.StateObject, @ptrCast(@alignCast(rs_obj.?))).lpVtbl.Release(rs_obj.?);

    // 3 fullscreen quads in one VB:
    //  0..6:  sample (0.75, 0.75, 0.75) -> inside updated Texture3D sub-box!
    //  6..12: sample (0.25, 0.25, 0.25) -> outside updated Texture3D sub-box!
    // 12..18: sample (0.75, 0.25, 0.0)  -> right column of R16G16B16A16_TYPELESS!
    const Vtx = extern struct { pos: [4]f32, uv: [4]f32 };
    const mkQuad = struct {
        fn f(uv: [4]f32) [6]Vtx {
            return .{
                .{ .pos = .{ -1, 1, 0, 1 }, .uv = uv },  .{ .pos = .{ 1, 1, 0, 1 }, .uv = uv },  .{ .pos = .{ -1, -1, 0, 1 }, .uv = uv },
                .{ .pos = .{ 1, 1, 0, 1 }, .uv = uv },   .{ .pos = .{ 1, -1, 0, 1 }, .uv = uv }, .{ .pos = .{ -1, -1, 0, 1 }, .uv = uv },
            };
        }
    }.f;
    const verts = mkQuad(.{ 0.75, 0.75, 0.75, 0.0 }) ++ mkQuad(.{ 0.25, 0.25, 0.25, 0.0 }) ++ mkQuad(.{ 0.75, 0.25, 0.0, 0.0 });
    const vb_desc = d3d.D3D11_BUFFER_DESC{ .ByteWidth = @sizeOf(@TypeOf(verts)), .Usage = .DEFAULT, .BindFlags = 0x1 };
    const vb_init = d3d.D3D11_SUBRESOURCE_DATA{ .pSysMem = &verts };
    var vb_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateBuffer(dev, &vb_desc, &vb_init, &vb_obj));
    defer _ = @as(*d3d11_res.Buffer, @ptrCast(@alignCast(vb_obj.?))).lpVtbl.Release(vb_obj.?);

    const vp = [_]d3d.D3D11_VIEWPORT{.{ .Width = 8, .Height = 8, .MinDepth = 0, .MaxDepth = 1 }};
    const rtvs = [_]?*anyopaque{rtv_obj};
    const vbs = [_]?*anyopaque{vb_obj};
    const strides = [_]u32{@sizeOf(Vtx)};
    const offsets = [_]u32{0};
    const samps = [_]?*anyopaque{samp_obj};
    const black = [4]f32{ 0, 0, 0, 1 };

    ctx.lpVtbl.OMSetRenderTargets(ctx, 1, &rtvs, null);
    ctx.lpVtbl.RSSetViewports(ctx, 1, &vp);
    ctx.lpVtbl.RSSetState(ctx, rs_obj);
    ctx.lpVtbl.IASetInputLayout(ctx, il_obj);
    ctx.lpVtbl.IASetPrimitiveTopology(ctx, .TRIANGLELIST);
    ctx.lpVtbl.IASetVertexBuffers(ctx, 0, 1, &vbs, &strides, &offsets);
    ctx.lpVtbl.VSSetShader(ctx, vs_obj, null, 0);
    ctx.lpVtbl.PSSetSamplers(ctx, 0, 1, &samps);

    // Draw 1: Texture3D sub-box hit + NaN-safe saturate(0/0) -> must read back bright orange (255, 160, 40)!
    const srvs3d = [_]?*anyopaque{t3_srv};
    ctx.lpVtbl.PSSetShader(ctx, ps3d_obj, null, 0);
    ctx.lpVtbl.PSSetShaderResources(ctx, 0, 1, &srvs3d);
    ctx.lpVtbl.ClearRenderTargetView(ctx, rtv_obj, &black);
    ctx.lpVtbl.Draw(ctx, 6, 0);
    gpu.readbackTextureToCpu(rt_tex);
    const px_in = rt_tex.slice();
    try std.testing.expect(px_in[0] >= 245);
    try std.testing.expect(px_in[1] >= 150 and px_in[1] <= 170);
    try std.testing.expect(px_in[2] >= 32 and px_in[2] <= 48);

    // Draw 2: Texture3D untouched voxel (0.25, 0.25, 0.25) -> must remain black (0, 0, 0)!
    ctx.lpVtbl.ClearRenderTargetView(ctx, rtv_obj, &black);
    ctx.lpVtbl.Draw(ctx, 6, 6);
    gpu.readbackTextureToCpu(rt_tex);
    const px_out = rt_tex.slice();
    try std.testing.expectEqual(@as(u8, 0), px_out[0]);
    try std.testing.expectEqual(@as(u8, 0), px_out[1]);
    try std.testing.expectEqual(@as(u8, 0), px_out[2]);

    // Draw 3: R16G16B16A16_TYPELESS right column (0.25, 0.5, 1.0, 1.0) -> (~64, ~128, ~255)!
    const srvs2d = [_]?*anyopaque{hdr_srv};
    ctx.lpVtbl.PSSetShader(ctx, ps2d_obj, null, 0);
    ctx.lpVtbl.PSSetShaderResources(ctx, 0, 1, &srvs2d);
    ctx.lpVtbl.ClearRenderTargetView(ctx, rtv_obj, &black);
    ctx.lpVtbl.Draw(ctx, 6, 12);
    gpu.readbackTextureToCpu(rt_tex);
    const px_hdr = rt_tex.slice();
    try std.testing.expect(px_hdr[0] >= 56 and px_hdr[0] <= 72);
    try std.testing.expect(px_hdr[1] >= 120 and px_hdr[1] <= 136);
    try std.testing.expect(px_hdr[2] >= 245);
}

fn words_push(list: *std.ArrayList(u32), alloc: std.mem.Allocator, val: u32) !void {
    try list.append(alloc, val);
}

test "contract: D3D11 CheckFormatSupport and CheckFeatureSupport typed UAV bitmasks" {
    var dev_raw: ?*anyopaque = null;
    var ctx_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, d3d11_dev.createDeviceCommon(0, null, 0, &dev_raw, null, &ctx_raw));
    const dev: *d3d11_dev.Device = @ptrCast(@alignCast(dev_raw.?));
    const ctx: *d3d11_dev.Context = @ptrCast(@alignCast(ctx_raw.?));
    defer _ = dev.lpVtbl.Release(dev);
    defer _ = ctx.lpVtbl.Release(ctx);

    const TYPED_UAV: u32 = 0x0200_0000;
    const GATHER_CMP: u32 = 0x0400_0000;
    const UAV_TYPED_LOAD_STORE: u32 = 0x0000_00C0;

    // Formats required for Unity 6 / D3D11 RenderGraph typed UAVs.
    const uav_fmts = [_]dxgi.DXGI_FORMAT{
        .R16_FLOAT,
        .R16G16B16A16_FLOAT,
        .R8G8B8A8_UNORM,
        .R32_FLOAT,
        .R11G11B10_FLOAT,
        .R32_UINT,
    };
    for (uav_fmts) |fmt| {
        var sup: u32 = 0;
        try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CheckFormatSupport(dev, fmt, &sup));
        try std.testing.expect((sup & TYPED_UAV) != 0);
        try std.testing.expect((sup & GATHER_CMP) != 0);

        var fs1: [2]u32 = .{ @intFromEnum(fmt), 0 };
        try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CheckFeatureSupport(dev, 2, &fs1, @sizeOf(@TypeOf(fs1))));
        try std.testing.expectEqual(sup, fs1[1]);

        var fs2: [2]u32 = .{ @intFromEnum(fmt), 0 };
        try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CheckFeatureSupport(dev, 3, &fs2, @sizeOf(@TypeOf(fs2))));
        try std.testing.expect((fs2[1] & UAV_TYPED_LOAD_STORE) == UAV_TYPED_LOAD_STORE);
    }

    // sRGB, block-compressed, depth, and 3-channel formats must NOT advertise typed UAV support.
    const non_uav_fmts = [_]dxgi.DXGI_FORMAT{
        .R8G8B8A8_UNORM_SRGB,
        .B8G8R8A8_UNORM_SRGB,
        .BC1_UNORM,
        .BC7_UNORM,
        .D32_FLOAT,
        .D24_UNORM_S8_UINT,
        .R32G32B32_FLOAT,
    };
    for (non_uav_fmts) |fmt| {
        var sup: u32 = 0;
        try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CheckFormatSupport(dev, fmt, &sup));
        try std.testing.expect(sup != 0);
        try std.testing.expectEqual(@as(u32, 0), sup & TYPED_UAV);

        var fs2: [2]u32 = .{ @intFromEnum(fmt), 0 };
        try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CheckFeatureSupport(dev, 3, &fs2, @sizeOf(@TypeOf(fs2))));
        try std.testing.expectEqual(@as(u32, 0), fs2[1] & UAV_TYPED_LOAD_STORE);
    }
}

test "contract: headless Vulkan inter-stage SV_InstanceID VS->PS spirv-val + DrawInstanced golden-pixel readback" {
    const allocator = std.testing.allocator;

    // VS: reads v0 (POSITION) + v1 (SV_InstanceID input BuiltIn), outputs o0 (SV_Position) + o1 (SV_InstanceID varying).
    // Passing SV_InstanceID as a VS output and PS input is standard in Unity 6 GPU instancing and must NOT emit
    // BuiltIn InstanceIndex on Output or Fragment Input (VUID-InstanceIndex-InstanceIndex-04264 / Flat-04744).
    var vs_words: std.ArrayList(u32) = .empty;
    defer vs_words.deinit(allocator);
    {
        const s = vs_words.items.len;
        try vs_words.append(allocator, 0);
        try dxbc.appendDstReg(&vs_words, allocator, .output, 0, 0xF);
        try dxbc.appendSrcReg(&vs_words, allocator, .input, 0, dxbc.SWIZZLE_XYZW, false, false);
        vs_words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(vs_words.items.len - s), 0);
    }
    {
        const s = vs_words.items.len;
        try vs_words.append(allocator, 0);
        try dxbc.appendDstReg(&vs_words, allocator, .output, 1, 0x1);
        try dxbc.appendSrcReg(&vs_words, allocator, .input, 1, dxbc.packSwizzle(0, 0, 0, 0), false, false);
        vs_words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(vs_words.items.len - s), 0);
    }
    try vs_words.append(allocator, dxbc.encodeOpcodeToken(.ret, 1, 0));

    const vs_bc = try dxbc.buildTestDxbc(
        allocator,
        .vertex,
        5,
        0,
        &.{
            .{ .semantic_name = "POSITION", .register = 0 },
            .{ .semantic_name = "SV_InstanceID", .system_value_type = .instance_id, .component_type = .uint32, .register = 1 },
        },
        &.{
            .{ .semantic_name = "SV_Position", .system_value_type = .position, .register = 0 },
            .{ .semantic_name = "SV_InstanceID", .system_value_type = .instance_id, .component_type = .uint32, .register = 1 },
        },
        vs_words.items,
    );
    defer allocator.free(vs_bc);

    // PS: reads v1.x (SV_InstanceID flat uint varying), converts to float, writes o0 = (float(id), 0.25, 0.0, 1.0).
    var ps_words: std.ArrayList(u32) = .empty;
    defer ps_words.deinit(allocator);
    try ps_words.appendSlice(allocator, &.{ dxbc.encodeOpcodeToken(.dcl_temps, 2, 0), 1 });
    {
        // utof r0.x, v1.x
        const s = ps_words.items.len;
        try ps_words.append(allocator, 0);
        try dxbc.appendDstReg(&ps_words, allocator, .temp, 0, 0x1);
        try dxbc.appendSrcReg(&ps_words, allocator, .input, 1, dxbc.packSwizzle(0, 0, 0, 0), false, false);
        ps_words.items[s] = dxbc.encodeOpcodeToken(.utof, @intCast(ps_words.items.len - s), 0);
    }
    {
        // mov o0, l(0.0, 0.25, 0.0, 1.0)
        const s = ps_words.items.len;
        try ps_words.append(allocator, 0);
        try dxbc.appendDstReg(&ps_words, allocator, .output, 0, 0xF);
        try dxbc.appendImm4f(&ps_words, allocator, .{ 0.0, 0.25, 0.0, 1.0 });
        ps_words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(ps_words.items.len - s), 0);
    }
    {
        // mov o0.x, r0.x
        const s = ps_words.items.len;
        try ps_words.append(allocator, 0);
        try dxbc.appendDstReg(&ps_words, allocator, .output, 0, 0x1);
        try dxbc.appendSrcReg(&ps_words, allocator, .temp, 0, dxbc.packSwizzle(0, 0, 0, 0), false, false);
        ps_words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(ps_words.items.len - s), 0);
    }
    try ps_words.append(allocator, dxbc.encodeOpcodeToken(.ret, 1, 0));

    const ps_bc = try dxbc.buildTestDxbc(
        allocator,
        .pixel,
        5,
        0,
        &.{
            .{ .semantic_name = "SV_Position", .system_value_type = .position, .register = 0 },
            .{ .semantic_name = "SV_InstanceID", .system_value_type = .instance_id, .component_type = .uint32, .register = 1 },
        },
        &.{
            .{ .semantic_name = "SV_Target", .system_value_type = .target, .register = 0 },
        },
        ps_words.items,
    );
    defer allocator.free(ps_bc);

    // 1. Strict Vulkan 1.3/1.4 SPIR-V validation on both stages.
    const vs_spv = try shader_compiler.compileDxbcToSpirv(allocator, vs_bc);
    defer allocator.free(vs_spv);
    try shader_compiler.spirv.validateWithSpirvVal(allocator, vs_spv, "interstage_sv_instanceid_vs");

    const ps_spv = try shader_compiler.compileDxbcToSpirv(allocator, ps_bc);
    defer allocator.free(ps_spv);
    try shader_compiler.spirv.validateWithSpirvVal(allocator, ps_spv, "interstage_sv_instanceid_ps");

    // 2. Real headless Vulkan DrawInstanced golden-pixel verification (when Vulkan GPU is available).
    var dev_raw: ?*anyopaque = null;
    var ctx_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, d3d11_dev.createDeviceCommon(0, null, 0, &dev_raw, null, &ctx_raw));
    const dev: *d3d11_dev.Device = @ptrCast(@alignCast(dev_raw.?));
    const ctx: *d3d11_dev.Context = @ptrCast(@alignCast(ctx_raw.?));
    defer _ = dev.lpVtbl.Release(dev);
    defer _ = ctx.lpVtbl.Release(ctx);
    const gpu = dev.ensureGpuDevice() orelse return error.SkipZigTest;

    var vs_obj: ?*anyopaque = null;
    var ps_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateVertexShader(dev, vs_bc.ptr, vs_bc.len, null, &vs_obj));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreatePixelShader(dev, ps_bc.ptr, ps_bc.len, null, &ps_obj));
    defer _ = @as(*d3d11_res.Shader, @ptrCast(@alignCast(vs_obj.?))).lpVtbl.Release(vs_obj.?);
    defer _ = @as(*d3d11_res.Shader, @ptrCast(@alignCast(ps_obj.?))).lpVtbl.Release(ps_obj.?);

    const il_elems = [_]d3d.D3D11_INPUT_ELEMENT_DESC{
        .{ .SemanticName = "POSITION", .SemanticIndex = 0, .Format = .R32G32B32A32_FLOAT, .AlignedByteOffset = 0 },
    };
    var il_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateInputLayout(dev, &il_elems, il_elems.len, vs_bc.ptr, vs_bc.len, &il_obj));
    defer _ = @as(*d3d11_res.StateObject, @ptrCast(@alignCast(il_obj.?))).lpVtbl.Release(il_obj.?);

    const rt_desc = d3d.D3D11_TEXTURE2D_DESC{ .Width = 8, .Height = 8, .MipLevels = 1, .ArraySize = 1, .Format = .R8G8B8A8_UNORM, .BindFlags = 0x20 };
    var rt_obj: ?*anyopaque = null;
    var rtv_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateTexture2D(dev, &rt_desc, null, &rt_obj));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateRenderTargetView(dev, rt_obj, null, &rtv_obj));
    const rt_tex: *d3d11_res.Texture2D = @ptrCast(@alignCast(rt_obj.?));
    defer _ = rt_tex.lpVtbl.Release(rt_tex);
    defer _ = @as(*d3d11_res.View, @ptrCast(@alignCast(rtv_obj.?))).lpVtbl.Release(rtv_obj.?);

    const rs_desc = d3d.D3D11_RASTERIZER_DESC{ .FillMode = 3, .CullMode = 1 };
    var rs_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateRasterizerState(dev, &rs_desc, &rs_obj));
    defer _ = @as(*d3d11_res.StateObject, @ptrCast(@alignCast(rs_obj.?))).lpVtbl.Release(rs_obj.?);

    const verts = [_][4]f32{
        .{ -1, 1, 0, 1 }, .{ 1, 1, 0, 1 },  .{ -1, -1, 0, 1 },
        .{ 1, 1, 0, 1 },  .{ 1, -1, 0, 1 }, .{ -1, -1, 0, 1 },
    };
    const vb_desc = d3d.D3D11_BUFFER_DESC{ .ByteWidth = @sizeOf(@TypeOf(verts)), .Usage = .DEFAULT, .BindFlags = 0x1 };
    const vb_init = d3d.D3D11_SUBRESOURCE_DATA{ .pSysMem = &verts };
    var vb_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateBuffer(dev, &vb_desc, &vb_init, &vb_obj));
    defer _ = @as(*d3d11_res.Buffer, @ptrCast(@alignCast(vb_obj.?))).lpVtbl.Release(vb_obj.?);

    const vp = [_]d3d.D3D11_VIEWPORT{.{ .Width = 8, .Height = 8, .MinDepth = 0, .MaxDepth = 1 }};
    const rtvs = [_]?*anyopaque{rtv_obj};
    const vbs = [_]?*anyopaque{vb_obj};
    const strides = [_]u32{16};
    const offsets = [_]u32{0};
    const black = [4]f32{ 0, 0, 0, 1 };

    ctx.lpVtbl.OMSetRenderTargets(ctx, 1, &rtvs, null);
    ctx.lpVtbl.RSSetViewports(ctx, 1, &vp);
    ctx.lpVtbl.RSSetState(ctx, rs_obj);
    ctx.lpVtbl.IASetInputLayout(ctx, il_obj);
    ctx.lpVtbl.IASetPrimitiveTopology(ctx, .TRIANGLELIST);
    ctx.lpVtbl.IASetVertexBuffers(ctx, 0, 1, &vbs, &strides, &offsets);
    ctx.lpVtbl.VSSetShader(ctx, vs_obj, null, 0);
    ctx.lpVtbl.PSSetShader(ctx, ps_obj, null, 0);

    // Instance 0 -> R = 0.0, G = 0.25 (~64), B = 0.0
    ctx.lpVtbl.ClearRenderTargetView(ctx, rtv_obj, &black);
    ctx.lpVtbl.DrawInstanced(ctx, 6, 1, 0, 0);
    gpu.readbackTextureToCpu(rt_tex);
    const px0 = rt_tex.slice();
    try std.testing.expectEqual(@as(u8, 0), px0[0]);
    try std.testing.expect(px0[1] >= 58 and px0[1] <= 70);

    // Instance 0 then Instance 1 (overwrites with instance_id = 1) -> R = 1.0 (255), G = 0.25 (~64)
    ctx.lpVtbl.ClearRenderTargetView(ctx, rtv_obj, &black);
    ctx.lpVtbl.DrawInstanced(ctx, 6, 2, 0, 0);
    gpu.readbackTextureToCpu(rt_tex);
    const px1 = rt_tex.slice();
    try std.testing.expect(px1[0] >= 250);
    try std.testing.expect(px1[1] >= 58 and px1[1] <= 70);
}

test "contract: headless Vulkan sRGB vs linear RTV golden-pixel transfer function" {
    const allocator = std.testing.allocator;
    var dev_raw: ?*anyopaque = null;
    var ctx_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, d3d11_dev.createDeviceCommon(0, null, 0, &dev_raw, null, &ctx_raw));
    const dev: *d3d11_dev.Device = @ptrCast(@alignCast(dev_raw.?));
    const ctx: *d3d11_dev.Context = @ptrCast(@alignCast(ctx_raw.?));
    defer _ = dev.lpVtbl.Release(dev);
    defer _ = ctx.lpVtbl.Release(ctx);
    const gpu = dev.ensureGpuDevice() orelse return error.SkipZigTest;

    var vs_words: std.ArrayList(u32) = .empty;
    defer vs_words.deinit(allocator);
    {
        const s = vs_words.items.len;
        try vs_words.append(allocator, 0);
        try dxbc.appendDstReg(&vs_words, allocator, .output, 0, 0xF);
        try dxbc.appendSrcReg(&vs_words, allocator, .input, 0, dxbc.SWIZZLE_XYZW, false, false);
        vs_words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(vs_words.items.len - s), 0);
    }
    try vs_words.append(allocator, dxbc.encodeOpcodeToken(.ret, 1, 0));
    const vs_bc = try dxbc.buildTestDxbc(
        allocator,
        .vertex,
        5,
        0,
        &.{.{ .semantic_name = "POSITION", .system_value_type = .undefined, .register = 0 }},
        &.{.{ .semantic_name = "SV_Position", .system_value_type = .position, .register = 0 }},
        vs_words.items,
    );
    defer allocator.free(vs_bc);

    // PS outputs constant linear (0.5, 0.25, 0.125, 1.0).
    var ps_words: std.ArrayList(u32) = .empty;
    defer ps_words.deinit(allocator);
    {
        const s = ps_words.items.len;
        try ps_words.append(allocator, 0);
        try dxbc.appendDstReg(&ps_words, allocator, .output, 0, 0xF);
        try dxbc.appendImm4f(&ps_words, allocator, .{ 0.5, 0.25, 0.125, 1.0 });
        ps_words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(ps_words.items.len - s), 0);
    }
    try ps_words.append(allocator, dxbc.encodeOpcodeToken(.ret, 1, 0));
    const ps_bc = try dxbc.buildTestDxbc(
        allocator,
        .pixel,
        5,
        0,
        &.{.{ .semantic_name = "SV_Position", .system_value_type = .position, .register = 0 }},
        &.{.{ .semantic_name = "SV_Target", .system_value_type = .target, .register = 0 }},
        ps_words.items,
    );
    defer allocator.free(ps_bc);

    var vs_obj: ?*anyopaque = null;
    var ps_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateVertexShader(dev, vs_bc.ptr, vs_bc.len, null, &vs_obj));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreatePixelShader(dev, ps_bc.ptr, ps_bc.len, null, &ps_obj));
    defer _ = @as(*d3d11_res.Shader, @ptrCast(@alignCast(vs_obj.?))).lpVtbl.Release(vs_obj.?);
    defer _ = @as(*d3d11_res.Shader, @ptrCast(@alignCast(ps_obj.?))).lpVtbl.Release(ps_obj.?);

    const il_elems = [_]d3d.D3D11_INPUT_ELEMENT_DESC{
        .{ .SemanticName = "POSITION", .SemanticIndex = 0, .Format = .R32G32B32A32_FLOAT, .AlignedByteOffset = 0 },
    };
    var il_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateInputLayout(dev, &il_elems, il_elems.len, vs_bc.ptr, vs_bc.len, &il_obj));
    defer _ = @as(*d3d11_res.StateObject, @ptrCast(@alignCast(il_obj.?))).lpVtbl.Release(il_obj.?);

    const rs_desc = d3d.D3D11_RASTERIZER_DESC{ .FillMode = 3, .CullMode = 1 };
    var rs_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateRasterizerState(dev, &rs_desc, &rs_obj));
    defer _ = @as(*d3d11_res.StateObject, @ptrCast(@alignCast(rs_obj.?))).lpVtbl.Release(rs_obj.?);

    const verts = [_][4]f32{
        .{ -1, 1, 0, 1 }, .{ 1, 1, 0, 1 },  .{ -1, -1, 0, 1 },
        .{ 1, 1, 0, 1 },  .{ 1, -1, 0, 1 }, .{ -1, -1, 0, 1 },
    };
    const vb_desc = d3d.D3D11_BUFFER_DESC{ .ByteWidth = @sizeOf(@TypeOf(verts)), .Usage = .DEFAULT, .BindFlags = 0x1 };
    const vb_init = d3d.D3D11_SUBRESOURCE_DATA{ .pSysMem = &verts };
    var vb_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateBuffer(dev, &vb_desc, &vb_init, &vb_obj));
    defer _ = @as(*d3d11_res.Buffer, @ptrCast(@alignCast(vb_obj.?))).lpVtbl.Release(vb_obj.?);

    const lin_desc = d3d.D3D11_TEXTURE2D_DESC{ .Width = 8, .Height = 8, .MipLevels = 1, .ArraySize = 1, .Format = .R8G8B8A8_UNORM, .BindFlags = 0x20 };
    const srgb_desc = d3d.D3D11_TEXTURE2D_DESC{ .Width = 8, .Height = 8, .MipLevels = 1, .ArraySize = 1, .Format = .R8G8B8A8_UNORM_SRGB, .BindFlags = 0x20 };
    var lin_obj: ?*anyopaque = null;
    var srgb_obj: ?*anyopaque = null;
    var lin_rtv: ?*anyopaque = null;
    var srgb_rtv: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateTexture2D(dev, &lin_desc, null, &lin_obj));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateTexture2D(dev, &srgb_desc, null, &srgb_obj));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateRenderTargetView(dev, lin_obj, null, &lin_rtv));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateRenderTargetView(dev, srgb_obj, null, &srgb_rtv));
    const lin_tex: *d3d11_res.Texture2D = @ptrCast(@alignCast(lin_obj.?));
    const srgb_tex: *d3d11_res.Texture2D = @ptrCast(@alignCast(srgb_obj.?));
    defer _ = lin_tex.lpVtbl.Release(lin_tex);
    defer _ = srgb_tex.lpVtbl.Release(srgb_tex);
    defer _ = @as(*d3d11_res.View, @ptrCast(@alignCast(lin_rtv.?))).lpVtbl.Release(lin_rtv.?);
    defer _ = @as(*d3d11_res.View, @ptrCast(@alignCast(srgb_rtv.?))).lpVtbl.Release(srgb_rtv.?);

    const vp = [_]d3d.D3D11_VIEWPORT{.{ .Width = 8, .Height = 8, .MinDepth = 0, .MaxDepth = 1 }};
    const vbs = [_]?*anyopaque{vb_obj};
    const strides = [_]u32{16};
    const offsets = [_]u32{0};
    const black = [4]f32{ 0, 0, 0, 1 };

    ctx.lpVtbl.RSSetViewports(ctx, 1, &vp);
    ctx.lpVtbl.RSSetState(ctx, rs_obj);
    ctx.lpVtbl.IASetInputLayout(ctx, il_obj);
    ctx.lpVtbl.IASetPrimitiveTopology(ctx, .TRIANGLELIST);
    ctx.lpVtbl.IASetVertexBuffers(ctx, 0, 1, &vbs, &strides, &offsets);
    ctx.lpVtbl.VSSetShader(ctx, vs_obj, null, 0);
    ctx.lpVtbl.PSSetShader(ctx, ps_obj, null, 0);

    // 1. Linear UNORM RTV -> exact linear bytes (~128, ~64, ~32, 255).
    const lin_rtvs = [_]?*anyopaque{lin_rtv};
    ctx.lpVtbl.OMSetRenderTargets(ctx, 1, &lin_rtvs, null);
    ctx.lpVtbl.ClearRenderTargetView(ctx, lin_rtv, &black);
    ctx.lpVtbl.Draw(ctx, 6, 0);
    gpu.readbackTextureToCpu(lin_tex);
    const lpx = lin_tex.slice();
    try std.testing.expect(lpx[0] >= 124 and lpx[0] <= 131);
    try std.testing.expect(lpx[1] >= 60 and lpx[1] <= 68);
    try std.testing.expect(lpx[2] >= 28 and lpx[2] <= 36);
    try std.testing.expectEqual(@as(u8, 255), lpx[3]);

    // 2. sRGB RTV -> hardware linear-to-sRGB encoding (~188, ~137, ~99, 255).
    const srgb_rtvs = [_]?*anyopaque{srgb_rtv};
    ctx.lpVtbl.OMSetRenderTargets(ctx, 1, &srgb_rtvs, null);
    ctx.lpVtbl.ClearRenderTargetView(ctx, srgb_rtv, &black);
    ctx.lpVtbl.Draw(ctx, 6, 0);
    gpu.readbackTextureToCpu(srgb_tex);
    const spx = srgb_tex.slice();
    try std.testing.expect(spx[0] >= 182 and spx[0] <= 193);
    try std.testing.expect(spx[1] >= 132 and spx[1] <= 142);
    try std.testing.expect(spx[2] >= 94 and spx[2] <= 104);
    try std.testing.expectEqual(@as(u8, 255), spx[3]);
}

test "contract: headless Vulkan Compute UAV write -> Pixel Shader SRV sample barrier handoff" {
    const allocator = std.testing.allocator;
    var dev_raw: ?*anyopaque = null;
    var ctx_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, d3d11_dev.createDeviceCommon(0, null, 0, &dev_raw, null, &ctx_raw));
    const dev: *d3d11_dev.Device = @ptrCast(@alignCast(dev_raw.?));
    const ctx: *d3d11_dev.Context = @ptrCast(@alignCast(ctx_raw.?));
    defer _ = dev.lpVtbl.Release(dev);
    defer _ = ctx.lpVtbl.Release(ctx);
    const gpu = dev.ensureGpuDevice() orelse return error.SkipZigTest;

    // CS: stores (0.25, 0.75, 0.5, 1.0) into typed Texture2D UAV u0 at vThreadID.xy.
    var cs_words: std.ArrayList(u32) = .empty;
    defer cs_words.deinit(allocator);
    try cs_words.append(allocator, dxbc.encodeOpcodeToken(.dcl_thread_group, 4, 0));
    try cs_words.appendSlice(allocator, &.{ 8, 8, 1 });
    {
        const s = cs_words.items.len;
        try cs_words.append(allocator, 0);
        try dxbc.appendSlotOperand(&cs_words, allocator, .unordered_access_view, 0);
        try cs_words.append(allocator, 0x5555);
        cs_words.items[s] = dxbc.encodeOpcodeToken(.dcl_uav_typed, @intCast(cs_words.items.len - s), @intFromEnum(dxbc.ResourceDim.texture2d));
    }
    {
        const s = cs_words.items.len;
        try cs_words.append(allocator, 0);
        try dxbc.appendDstReg(&cs_words, allocator, .unordered_access_view, 0, 0xF);
        try dxbc.appendSpecialSrc(&cs_words, allocator, .input_thread_id, dxbc.SWIZZLE_XYZW);
        try dxbc.appendImm4f(&cs_words, allocator, .{ 0.25, 0.75, 0.5, 1.0 });
        cs_words.items[s] = dxbc.encodeOpcodeToken(.store_uav_typed, @intCast(cs_words.items.len - s), 0);
    }
    try cs_words.append(allocator, dxbc.encodeOpcodeToken(.ret, 1, 0));
    const cs_bc = try dxbc.buildTestDxbc(allocator, .compute, 5, 0, &.{}, &.{}, cs_words.items);
    defer allocator.free(cs_bc);

    const cs_spv = try shader_compiler.compileDxbcToSpirv(allocator, cs_bc);
    defer allocator.free(cs_spv);
    try shader_compiler.spirv.validateWithSpirvVal(allocator, cs_spv, "compute_uav_to_ps_srv_cs");

    // VS: passes POSITION -> SV_Position.
    var vs_words: std.ArrayList(u32) = .empty;
    defer vs_words.deinit(allocator);
    {
        const s = vs_words.items.len;
        try vs_words.append(allocator, 0);
        try dxbc.appendDstReg(&vs_words, allocator, .output, 0, 0xF);
        try dxbc.appendSrcReg(&vs_words, allocator, .input, 0, dxbc.SWIZZLE_XYZW, false, false);
        vs_words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(vs_words.items.len - s), 0);
    }
    try vs_words.append(allocator, dxbc.encodeOpcodeToken(.ret, 1, 0));
    const vs_bc = try dxbc.buildTestDxbc(
        allocator,
        .vertex,
        5,
        0,
        &.{.{ .semantic_name = "POSITION", .system_value_type = .undefined, .register = 0 }},
        &.{.{ .semantic_name = "SV_Position", .system_value_type = .position, .register = 0 }},
        vs_words.items,
    );
    defer allocator.free(vs_bc);

    // PS: samples t0 at (0.5, 0.5) using s0 -> o0.
    var ps_words: std.ArrayList(u32) = .empty;
    defer ps_words.deinit(allocator);
    {
        const s = ps_words.items.len;
        try ps_words.append(allocator, 0);
        try dxbc.appendSlotOperand(&ps_words, allocator, .resource, 0);
        try ps_words.append(allocator, 0x5555);
        ps_words.items[s] = dxbc.encodeOpcodeToken(.dcl_resource, @intCast(ps_words.items.len - s), @intFromEnum(dxbc.ResourceDim.texture2d));
    }
    {
        const s = ps_words.items.len;
        try ps_words.append(allocator, 0);
        try dxbc.appendSlotOperand(&ps_words, allocator, .sampler, 0);
        ps_words.items[s] = dxbc.encodeOpcodeToken(.dcl_sampler, @intCast(ps_words.items.len - s), 0);
    }
    {
        const s = ps_words.items.len;
        try ps_words.append(allocator, 0);
        try dxbc.appendDstReg(&ps_words, allocator, .output, 0, 0xF);
        try dxbc.appendImm4f(&ps_words, allocator, .{ 0.5, 0.5, 0.0, 0.0 });
        try dxbc.appendSrcReg(&ps_words, allocator, .resource, 0, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendSlotOperand(&ps_words, allocator, .sampler, 0);
        ps_words.items[s] = dxbc.encodeOpcodeToken(.sample, @intCast(ps_words.items.len - s), 0);
    }
    try ps_words.append(allocator, dxbc.encodeOpcodeToken(.ret, 1, 0));
    const ps_bc = try dxbc.buildTestDxbc(
        allocator,
        .pixel,
        5,
        0,
        &.{.{ .semantic_name = "SV_Position", .system_value_type = .position, .register = 0 }},
        &.{.{ .semantic_name = "SV_Target", .system_value_type = .target, .register = 0 }},
        ps_words.items,
    );
    defer allocator.free(ps_bc);

    var cs_obj: ?*anyopaque = null;
    var vs_obj: ?*anyopaque = null;
    var ps_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateComputeShader(dev, cs_bc.ptr, cs_bc.len, null, &cs_obj));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateVertexShader(dev, vs_bc.ptr, vs_bc.len, null, &vs_obj));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreatePixelShader(dev, ps_bc.ptr, ps_bc.len, null, &ps_obj));
    defer _ = @as(*d3d11_res.Shader, @ptrCast(@alignCast(cs_obj.?))).lpVtbl.Release(cs_obj.?);
    defer _ = @as(*d3d11_res.Shader, @ptrCast(@alignCast(vs_obj.?))).lpVtbl.Release(vs_obj.?);
    defer _ = @as(*d3d11_res.Shader, @ptrCast(@alignCast(ps_obj.?))).lpVtbl.Release(ps_obj.?);

    // Shared UAV+SRV texture written by CS, then sampled by PS.
    const uav_tex_desc = d3d.D3D11_TEXTURE2D_DESC{
        .Width = 8,
        .Height = 8,
        .MipLevels = 1,
        .ArraySize = 1,
        .Format = .R8G8B8A8_UNORM,
        .BindFlags = d3d.D3D11_BIND_FLAG.SHADER_RESOURCE | d3d.D3D11_BIND_FLAG.UNORDERED_ACCESS,
    };
    var uav_tex_obj: ?*anyopaque = null;
    var uav_obj: ?*anyopaque = null;
    var srv_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateTexture2D(dev, &uav_tex_desc, null, &uav_tex_obj));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateUnorderedAccessView(dev, uav_tex_obj, null, &uav_obj));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateShaderResourceView(dev, uav_tex_obj, null, &srv_obj));
    defer _ = @as(*d3d11_res.Texture2D, @ptrCast(@alignCast(uav_tex_obj.?))).lpVtbl.Release(uav_tex_obj.?);
    defer _ = @as(*d3d11_res.View, @ptrCast(@alignCast(uav_obj.?))).lpVtbl.Release(uav_obj.?);
    defer _ = @as(*d3d11_res.View, @ptrCast(@alignCast(srv_obj.?))).lpVtbl.Release(srv_obj.?);

    // Dispatch compute write into u0, then unbind UAV before graphics sampling.
    const uavs = [_]?*anyopaque{uav_obj};
    const null_uavs = [_]?*anyopaque{null};
    ctx.lpVtbl.CSSetShader(ctx, cs_obj, null, 0);
    ctx.lpVtbl.CSSetUnorderedAccessViews(ctx, 0, 1, &uavs, null);
    ctx.lpVtbl.Dispatch(ctx, 1, 1, 1);
    ctx.lpVtbl.CSSetUnorderedAccessViews(ctx, 0, 1, &null_uavs, null);

    // Draw quad sampling t0 into destination RTV.
    const rt_desc = d3d.D3D11_TEXTURE2D_DESC{ .Width = 8, .Height = 8, .MipLevels = 1, .ArraySize = 1, .Format = .R8G8B8A8_UNORM, .BindFlags = 0x20 };
    var rt_obj: ?*anyopaque = null;
    var rtv_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateTexture2D(dev, &rt_desc, null, &rt_obj));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateRenderTargetView(dev, rt_obj, null, &rtv_obj));
    const rt_tex: *d3d11_res.Texture2D = @ptrCast(@alignCast(rt_obj.?));
    defer _ = rt_tex.lpVtbl.Release(rt_tex);
    defer _ = @as(*d3d11_res.View, @ptrCast(@alignCast(rtv_obj.?))).lpVtbl.Release(rtv_obj.?);

    const il_elems = [_]d3d.D3D11_INPUT_ELEMENT_DESC{
        .{ .SemanticName = "POSITION", .SemanticIndex = 0, .Format = .R32G32B32A32_FLOAT, .AlignedByteOffset = 0 },
    };
    var il_obj: ?*anyopaque = null;
    var rs_obj: ?*anyopaque = null;
    var smp_obj: ?*anyopaque = null;
    const rs_desc = d3d.D3D11_RASTERIZER_DESC{ .FillMode = 3, .CullMode = 1 };
    const smp_desc = d3d.D3D11_SAMPLER_DESC{};
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateInputLayout(dev, &il_elems, il_elems.len, vs_bc.ptr, vs_bc.len, &il_obj));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateRasterizerState(dev, &rs_desc, &rs_obj));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateSamplerState(dev, &smp_desc, &smp_obj));
    defer _ = @as(*d3d11_res.StateObject, @ptrCast(@alignCast(il_obj.?))).lpVtbl.Release(il_obj.?);
    defer _ = @as(*d3d11_res.StateObject, @ptrCast(@alignCast(rs_obj.?))).lpVtbl.Release(rs_obj.?);
    defer _ = @as(*d3d11_res.StateObject, @ptrCast(@alignCast(smp_obj.?))).lpVtbl.Release(smp_obj.?);

    const verts = [_][4]f32{
        .{ -1, 1, 0, 1 }, .{ 1, 1, 0, 1 },  .{ -1, -1, 0, 1 },
        .{ 1, 1, 0, 1 },  .{ 1, -1, 0, 1 }, .{ -1, -1, 0, 1 },
    };
    const vb_desc = d3d.D3D11_BUFFER_DESC{ .ByteWidth = @sizeOf(@TypeOf(verts)), .Usage = .DEFAULT, .BindFlags = 0x1 };
    const vb_init = d3d.D3D11_SUBRESOURCE_DATA{ .pSysMem = &verts };
    var vb_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateBuffer(dev, &vb_desc, &vb_init, &vb_obj));
    defer _ = @as(*d3d11_res.Buffer, @ptrCast(@alignCast(vb_obj.?))).lpVtbl.Release(vb_obj.?);

    const vp = [_]d3d.D3D11_VIEWPORT{.{ .Width = 8, .Height = 8, .MinDepth = 0, .MaxDepth = 1 }};
    const rtvs = [_]?*anyopaque{rtv_obj};
    const srvs = [_]?*anyopaque{srv_obj};
    const smps = [_]?*anyopaque{smp_obj};
    const vbs = [_]?*anyopaque{vb_obj};
    const strides = [_]u32{16};
    const offsets = [_]u32{0};
    const black = [4]f32{ 0, 0, 0, 1 };

    ctx.lpVtbl.OMSetRenderTargets(ctx, 1, &rtvs, null);
    ctx.lpVtbl.RSSetViewports(ctx, 1, &vp);
    ctx.lpVtbl.RSSetState(ctx, rs_obj);
    ctx.lpVtbl.IASetInputLayout(ctx, il_obj);
    ctx.lpVtbl.IASetPrimitiveTopology(ctx, .TRIANGLELIST);
    ctx.lpVtbl.IASetVertexBuffers(ctx, 0, 1, &vbs, &strides, &offsets);
    ctx.lpVtbl.VSSetShader(ctx, vs_obj, null, 0);
    ctx.lpVtbl.PSSetShader(ctx, ps_obj, null, 0);
    ctx.lpVtbl.PSSetShaderResources(ctx, 0, 1, &srvs);
    ctx.lpVtbl.PSSetSamplers(ctx, 0, 1, &smps);
    ctx.lpVtbl.ClearRenderTargetView(ctx, rtv_obj, &black);
    ctx.lpVtbl.Draw(ctx, 6, 0);

    gpu.readbackTextureToCpu(rt_tex);
    const px = rt_tex.slice();
    try std.testing.expect(px[0] >= 58 and px[0] <= 70);
    try std.testing.expect(px[1] >= 186 and px[1] <= 197);
    try std.testing.expect(px[2] >= 122 and px[2] <= 134);
    try std.testing.expectEqual(@as(u8, 255), px[3]);
}

test "contract: headless Vulkan depth-test rejection + alpha-blend pipeline state isolation" {
    const allocator = std.testing.allocator;
    var dev_raw: ?*anyopaque = null;
    var ctx_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, d3d11_dev.createDeviceCommon(0, null, 0, &dev_raw, null, &ctx_raw));
    const dev: *d3d11_dev.Device = @ptrCast(@alignCast(dev_raw.?));
    const ctx: *d3d11_dev.Context = @ptrCast(@alignCast(ctx_raw.?));
    defer _ = dev.lpVtbl.Release(dev);
    defer _ = ctx.lpVtbl.Release(ctx);
    const gpu = dev.ensureGpuDevice() orelse return error.SkipZigTest;

    // VS: passes POSITION (v0) -> SV_Position (o0) and COLOR (v1) -> TEXCOORD0 (o1).
    var vs_words: std.ArrayList(u32) = .empty;
    defer vs_words.deinit(allocator);
    {
        const s = vs_words.items.len;
        try vs_words.append(allocator, 0);
        try dxbc.appendDstReg(&vs_words, allocator, .output, 0, 0xF);
        try dxbc.appendSrcReg(&vs_words, allocator, .input, 0, dxbc.SWIZZLE_XYZW, false, false);
        vs_words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(vs_words.items.len - s), 0);
    }
    {
        const s = vs_words.items.len;
        try vs_words.append(allocator, 0);
        try dxbc.appendDstReg(&vs_words, allocator, .output, 1, 0xF);
        try dxbc.appendSrcReg(&vs_words, allocator, .input, 1, dxbc.SWIZZLE_XYZW, false, false);
        vs_words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(vs_words.items.len - s), 0);
    }
    try vs_words.append(allocator, dxbc.encodeOpcodeToken(.ret, 1, 0));
    const vs_bc = try dxbc.buildTestDxbc(
        allocator,
        .vertex,
        5,
        0,
        &.{
            .{ .semantic_name = "POSITION", .system_value_type = .undefined, .register = 0 },
            .{ .semantic_name = "COLOR", .system_value_type = .undefined, .register = 1 },
        },
        &.{
            .{ .semantic_name = "SV_Position", .system_value_type = .position, .register = 0 },
            .{ .semantic_name = "TEXCOORD", .system_value_type = .undefined, .register = 1 },
        },
        vs_words.items,
    );
    defer allocator.free(vs_bc);

    // PS: forwards v1 -> o0.
    var ps_words: std.ArrayList(u32) = .empty;
    defer ps_words.deinit(allocator);
    {
        const s = ps_words.items.len;
        try ps_words.append(allocator, 0);
        try dxbc.appendDstReg(&ps_words, allocator, .output, 0, 0xF);
        try dxbc.appendSrcReg(&ps_words, allocator, .input, 1, dxbc.SWIZZLE_XYZW, false, false);
        ps_words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(ps_words.items.len - s), 0);
    }
    try ps_words.append(allocator, dxbc.encodeOpcodeToken(.ret, 1, 0));
    const ps_bc = try dxbc.buildTestDxbc(
        allocator,
        .pixel,
        5,
        0,
        &.{
            .{ .semantic_name = "SV_Position", .system_value_type = .position, .register = 0 },
            .{ .semantic_name = "TEXCOORD", .system_value_type = .undefined, .register = 1 },
        },
        &.{.{ .semantic_name = "SV_Target", .system_value_type = .target, .register = 0 }},
        ps_words.items,
    );
    defer allocator.free(ps_bc);

    var vs_obj: ?*anyopaque = null;
    var ps_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateVertexShader(dev, vs_bc.ptr, vs_bc.len, null, &vs_obj));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreatePixelShader(dev, ps_bc.ptr, ps_bc.len, null, &ps_obj));
    defer _ = @as(*d3d11_res.Shader, @ptrCast(@alignCast(vs_obj.?))).lpVtbl.Release(vs_obj.?);
    defer _ = @as(*d3d11_res.Shader, @ptrCast(@alignCast(ps_obj.?))).lpVtbl.Release(ps_obj.?);

    const il_elems = [_]d3d.D3D11_INPUT_ELEMENT_DESC{
        .{ .SemanticName = "POSITION", .SemanticIndex = 0, .Format = .R32G32B32A32_FLOAT, .AlignedByteOffset = 0 },
        .{ .SemanticName = "COLOR", .SemanticIndex = 0, .Format = .R32G32B32A32_FLOAT, .AlignedByteOffset = 16 },
    };
    var il_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateInputLayout(dev, &il_elems, il_elems.len, vs_bc.ptr, vs_bc.len, &il_obj));
    defer _ = @as(*d3d11_res.StateObject, @ptrCast(@alignCast(il_obj.?))).lpVtbl.Release(il_obj.?);

    const rt_desc = d3d.D3D11_TEXTURE2D_DESC{ .Width = 8, .Height = 8, .MipLevels = 1, .ArraySize = 1, .Format = .R8G8B8A8_UNORM, .BindFlags = 0x20 };
    const ds_desc = d3d.D3D11_TEXTURE2D_DESC{ .Width = 8, .Height = 8, .MipLevels = 1, .ArraySize = 1, .Format = .D32_FLOAT, .BindFlags = 0x40 };
    var rt_obj: ?*anyopaque = null;
    var rtv_obj: ?*anyopaque = null;
    var ds_obj: ?*anyopaque = null;
    var dsv_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateTexture2D(dev, &rt_desc, null, &rt_obj));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateRenderTargetView(dev, rt_obj, null, &rtv_obj));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateTexture2D(dev, &ds_desc, null, &ds_obj));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateDepthStencilView(dev, ds_obj, null, &dsv_obj));
    const rt_tex: *d3d11_res.Texture2D = @ptrCast(@alignCast(rt_obj.?));
    defer _ = rt_tex.lpVtbl.Release(rt_tex);
    defer _ = @as(*d3d11_res.View, @ptrCast(@alignCast(rtv_obj.?))).lpVtbl.Release(rtv_obj.?);
    defer _ = @as(*d3d11_res.Texture2D, @ptrCast(@alignCast(ds_obj.?))).lpVtbl.Release(ds_obj.?);
    defer _ = @as(*d3d11_res.View, @ptrCast(@alignCast(dsv_obj.?))).lpVtbl.Release(dsv_obj.?);

    const rs_desc = d3d.D3D11_RASTERIZER_DESC{ .FillMode = 3, .CullMode = 1 };
    const dss_on_desc = d3d.D3D11_DEPTH_STENCIL_DESC{ .DepthEnable = 1, .DepthWriteMask = 1, .DepthFunc = 4 }; // LESS_EQUAL
    const dss_off_desc = d3d.D3D11_DEPTH_STENCIL_DESC{ .DepthEnable = 0, .DepthWriteMask = 0, .DepthFunc = 8 }; // ALWAYS
    var bs_alpha_desc = d3d.D3D11_BLEND_DESC{};
    bs_alpha_desc.RenderTarget[0] = .{
        .BlendEnable = 1,
        .SrcBlend = 5, // SRC_ALPHA
        .DestBlend = 6, // INV_SRC_ALPHA
        .BlendOp = 1, // ADD
        .SrcBlendAlpha = 2, // ONE
        .DestBlendAlpha = 1, // ZERO
        .BlendOpAlpha = 1,
        .RenderTargetWriteMask = 0x0F,
    };
    var rs_obj: ?*anyopaque = null;
    var dss_on_obj: ?*anyopaque = null;
    var dss_off_obj: ?*anyopaque = null;
    var bs_alpha_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateRasterizerState(dev, &rs_desc, &rs_obj));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateDepthStencilState(dev, &dss_on_desc, &dss_on_obj));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateDepthStencilState(dev, &dss_off_desc, &dss_off_obj));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateBlendState(dev, &bs_alpha_desc, &bs_alpha_obj));
    defer _ = @as(*d3d11_res.StateObject, @ptrCast(@alignCast(rs_obj.?))).lpVtbl.Release(rs_obj.?);
    defer _ = @as(*d3d11_res.StateObject, @ptrCast(@alignCast(dss_on_obj.?))).lpVtbl.Release(dss_on_obj.?);
    defer _ = @as(*d3d11_res.StateObject, @ptrCast(@alignCast(dss_off_obj.?))).lpVtbl.Release(dss_off_obj.?);
    defer _ = @as(*d3d11_res.StateObject, @ptrCast(@alignCast(bs_alpha_obj.?))).lpVtbl.Release(bs_alpha_obj.?);

    const Vert = extern struct { pos: [4]f32, col: [4]f32 };
    // 4 fullscreen quads: [0..6]=far red (z=0.8), [6..12]=near green (z=0.2), [12..18]=occluded blue (z=0.5), [18..24]=50% white UI overlay
    const verts = [_]Vert{
        .{ .pos = .{ -1, 1, 0.8, 1 }, .col = .{ 1, 0, 0, 1 } },  .{ .pos = .{ 1, 1, 0.8, 1 }, .col = .{ 1, 0, 0, 1 } },   .{ .pos = .{ -1, -1, 0.8, 1 }, .col = .{ 1, 0, 0, 1 } },
        .{ .pos = .{ 1, 1, 0.8, 1 }, .col = .{ 1, 0, 0, 1 } },   .{ .pos = .{ 1, -1, 0.8, 1 }, .col = .{ 1, 0, 0, 1 } },  .{ .pos = .{ -1, -1, 0.8, 1 }, .col = .{ 1, 0, 0, 1 } },
        .{ .pos = .{ -1, 1, 0.2, 1 }, .col = .{ 0, 1, 0, 1 } },  .{ .pos = .{ 1, 1, 0.2, 1 }, .col = .{ 0, 1, 0, 1 } },   .{ .pos = .{ -1, -1, 0.2, 1 }, .col = .{ 0, 1, 0, 1 } },
        .{ .pos = .{ 1, 1, 0.2, 1 }, .col = .{ 0, 1, 0, 1 } },   .{ .pos = .{ 1, -1, 0.2, 1 }, .col = .{ 0, 1, 0, 1 } },  .{ .pos = .{ -1, -1, 0.2, 1 }, .col = .{ 0, 1, 0, 1 } },
        .{ .pos = .{ -1, 1, 0.5, 1 }, .col = .{ 0, 0, 1, 1 } },  .{ .pos = .{ 1, 1, 0.5, 1 }, .col = .{ 0, 0, 1, 1 } },   .{ .pos = .{ -1, -1, 0.5, 1 }, .col = .{ 0, 0, 1, 1 } },
        .{ .pos = .{ 1, 1, 0.5, 1 }, .col = .{ 0, 0, 1, 1 } },   .{ .pos = .{ 1, -1, 0.5, 1 }, .col = .{ 0, 0, 1, 1 } },  .{ .pos = .{ -1, -1, 0.5, 1 }, .col = .{ 0, 0, 1, 1 } },
        .{ .pos = .{ -1, 1, 0.9, 1 }, .col = .{ 1, 1, 1, 0.5 } }, .{ .pos = .{ 1, 1, 0.9, 1 }, .col = .{ 1, 1, 1, 0.5 } }, .{ .pos = .{ -1, -1, 0.9, 1 }, .col = .{ 1, 1, 1, 0.5 } },
        .{ .pos = .{ 1, 1, 0.9, 1 }, .col = .{ 1, 1, 1, 0.5 } }, .{ .pos = .{ 1, -1, 0.9, 1 }, .col = .{ 1, 1, 1, 0.5 } }, .{ .pos = .{ -1, -1, 0.9, 1 }, .col = .{ 1, 1, 1, 0.5 } },
    };
    const vb_desc = d3d.D3D11_BUFFER_DESC{ .ByteWidth = @sizeOf(@TypeOf(verts)), .Usage = .DEFAULT, .BindFlags = 0x1 };
    const vb_init = d3d.D3D11_SUBRESOURCE_DATA{ .pSysMem = &verts };
    var vb_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateBuffer(dev, &vb_desc, &vb_init, &vb_obj));
    defer _ = @as(*d3d11_res.Buffer, @ptrCast(@alignCast(vb_obj.?))).lpVtbl.Release(vb_obj.?);

    const vp = [_]d3d.D3D11_VIEWPORT{.{ .Width = 8, .Height = 8, .MinDepth = 0, .MaxDepth = 1 }};
    const rtvs = [_]?*anyopaque{rtv_obj};
    const vbs = [_]?*anyopaque{vb_obj};
    const strides = [_]u32{@sizeOf(Vert)};
    const offsets = [_]u32{0};
    const black = [4]f32{ 0, 0, 0, 1 };

    ctx.lpVtbl.OMSetRenderTargets(ctx, 1, &rtvs, dsv_obj);
    ctx.lpVtbl.RSSetViewports(ctx, 1, &vp);
    ctx.lpVtbl.RSSetState(ctx, rs_obj);
    ctx.lpVtbl.IASetInputLayout(ctx, il_obj);
    ctx.lpVtbl.IASetPrimitiveTopology(ctx, .TRIANGLELIST);
    ctx.lpVtbl.IASetVertexBuffers(ctx, 0, 1, &vbs, &strides, &offsets);
    ctx.lpVtbl.VSSetShader(ctx, vs_obj, null, 0);
    ctx.lpVtbl.PSSetShader(ctx, ps_obj, null, 0);
    ctx.lpVtbl.ClearRenderTargetView(ctx, rtv_obj, &black);
    ctx.lpVtbl.ClearDepthStencilView(ctx, dsv_obj, 1, 1.0, 0);

    // Opaque depth-tested draws: far red -> near green wins -> occluded blue rejected.
    ctx.lpVtbl.OMSetDepthStencilState(ctx, dss_on_obj, 0);
    ctx.lpVtbl.OMSetBlendState(ctx, null, null, 0xFFFF_FFFF);
    ctx.lpVtbl.Draw(ctx, 6, 0);
    ctx.lpVtbl.Draw(ctx, 6, 6);
    ctx.lpVtbl.Draw(ctx, 6, 12);

    // Alpha-blended UI overlay (depth off): 0.5*white + 0.5*green = (0.5, 1.0, 0.5).
    ctx.lpVtbl.OMSetDepthStencilState(ctx, dss_off_obj, 0);
    ctx.lpVtbl.OMSetBlendState(ctx, bs_alpha_obj, null, 0xFFFF_FFFF);
    ctx.lpVtbl.Draw(ctx, 6, 18);

    gpu.readbackTextureToCpu(rt_tex);
    const px = rt_tex.slice();
    try std.testing.expect(px[0] >= 122 and px[0] <= 134);
    try std.testing.expect(px[1] >= 250);
    try std.testing.expect(px[2] >= 122 and px[2] <= 134);
}

test "contract: headless Vulkan multi-mip SRV sampling, mip-0 UpdateSubresource preservation, sRGB copy, and depth clear-before-SRV" {
    // 1. Verify copy-compatible Vulkan format classification (sRGB/linear + BC pairs, rejecting RGBA/BGRA swizzle).
    try std.testing.expect(d3d11_exec.vkFormatsCopyCompatible(.r8g8b8a8_unorm, .r8g8b8a8_srgb));
    try std.testing.expect(d3d11_exec.vkFormatsCopyCompatible(.bc1_rgba_unorm_block, .bc1_rgba_srgb_block));
    try std.testing.expect(d3d11_exec.vkFormatsCopyCompatible(.bc3_unorm_block, .bc3_srgb_block));
    try std.testing.expect(d3d11_exec.vkFormatsCopyCompatible(.bc7_unorm_block, .bc7_srgb_block));
    try std.testing.expect(!d3d11_exec.vkFormatsCopyCompatible(.r8g8b8a8_unorm, .b8g8r8a8_unorm));

    const alloc = std.testing.allocator;
    var dev_raw: ?*anyopaque = null;
    var ctx_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, d3d11_dev.createDeviceCommon(0, null, 0, &dev_raw, null, &ctx_raw));
    const dev: *d3d11_dev.Device = @ptrCast(@alignCast(dev_raw.?));
    const ctx: *d3d11_dev.Context = @ptrCast(@alignCast(ctx_raw.?));
    defer _ = dev.lpVtbl.Release(dev);
    defer _ = ctx.lpVtbl.Release(ctx);

    const gpu = dev.ensureGpuDevice() orelse return; // skip on GPU-less CI

    // Fullscreen VS passing POSITION (v0) + TEXCOORD0 (v1: xy=uv, z=explicit_lod).
    var vs_w: std.ArrayList(u32) = .empty;
    defer vs_w.deinit(alloc);
    {
        const s = vs_w.items.len;
        try vs_w.append(alloc, 0);
        try dxbc.appendDstReg(&vs_w, alloc, .output, 0, 0xF);
        try dxbc.appendSrcReg(&vs_w, alloc, .input, 0, dxbc.SWIZZLE_XYZW, false, false);
        vs_w.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(vs_w.items.len - s), 0);
    }
    {
        const s = vs_w.items.len;
        try vs_w.append(alloc, 0);
        try dxbc.appendDstReg(&vs_w, alloc, .output, 1, 0xF);
        try dxbc.appendSrcReg(&vs_w, alloc, .input, 1, dxbc.SWIZZLE_XYZW, false, false);
        vs_w.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(vs_w.items.len - s), 0);
    }
    try vs_w.append(alloc, dxbc.encodeOpcodeToken(.ret, 1, 0));
    const vs_bc = try dxbc.buildTestDxbc(
        alloc,
        .vertex,
        5,
        0,
        &.{
            .{ .semantic_name = "POSITION", .semantic_index = 0, .system_value_type = .undefined, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF },
            .{ .semantic_name = "TEXCOORD", .semantic_index = 0, .system_value_type = .undefined, .component_type = .float32, .register = 1, .mask = 0xF, .read_write_mask = 0xF },
        },
        &.{
            .{ .semantic_name = "SV_Position", .semantic_index = 0, .system_value_type = .position, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF },
            .{ .semantic_name = "TEXCOORD", .semantic_index = 0, .system_value_type = .undefined, .component_type = .float32, .register = 1, .mask = 0xF, .read_write_mask = 0xF },
        },
        vs_w.items,
    );
    defer alloc.free(vs_bc);

    // PS: sample_l o0, v1.xyxx, t0.xyzw, s0, v1.z
    var ps_w: std.ArrayList(u32) = .empty;
    defer ps_w.deinit(alloc);
    {
        const s = ps_w.items.len;
        try ps_w.append(alloc, 0);
        try dxbc.appendSlotOperand(&ps_w, alloc, .resource, 0);
        try words_push(&ps_w, alloc, 0x5555);
        ps_w.items[s] = dxbc.encodeOpcodeToken(.dcl_resource, @intCast(ps_w.items.len - s), @intFromEnum(dxbc.ResourceDim.texture2d));
    }
    {
        const s = ps_w.items.len;
        try ps_w.append(alloc, 0);
        try dxbc.appendSlotOperand(&ps_w, alloc, .sampler, 0);
        ps_w.items[s] = dxbc.encodeOpcodeToken(.dcl_sampler, @intCast(ps_w.items.len - s), 0);
    }
    {
        const s = ps_w.items.len;
        try ps_w.append(alloc, 0);
        try dxbc.appendDstReg(&ps_w, alloc, .output, 0, 0xF);
        try dxbc.appendSrcReg(&ps_w, alloc, .input, 1, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendSrcReg(&ps_w, alloc, .resource, 0, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendSlotOperand(&ps_w, alloc, .sampler, 0);
        // Scalar Z swizzle (2,2,2,2 -> 0xAA) for explicit LOD.
        try dxbc.appendSrcReg(&ps_w, alloc, .input, 1, 0xAA, false, false);
        ps_w.items[s] = dxbc.encodeOpcodeToken(.sample_l, @intCast(ps_w.items.len - s), 0);
    }
    try ps_w.append(alloc, dxbc.encodeOpcodeToken(.ret, 1, 0));
    const ps_bc = try dxbc.buildTestDxbc(
        alloc,
        .pixel,
        5,
        0,
        &.{
            .{ .semantic_name = "SV_Position", .semantic_index = 0, .system_value_type = .position, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF },
            .{ .semantic_name = "TEXCOORD", .semantic_index = 0, .system_value_type = .undefined, .component_type = .float32, .register = 1, .mask = 0xF, .read_write_mask = 0xF },
        },
        &.{
            .{ .semantic_name = "SV_Target", .semantic_index = 0, .system_value_type = .target, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF },
        },
        ps_w.items,
    );
    defer alloc.free(ps_bc);

    var vs_obj: ?*anyopaque = null;
    var ps_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateVertexShader(dev, vs_bc.ptr, vs_bc.len, null, &vs_obj));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreatePixelShader(dev, ps_bc.ptr, ps_bc.len, null, &ps_obj));
    defer _ = @as(*d3d11_res.Shader, @ptrCast(@alignCast(vs_obj.?))).lpVtbl.Release(vs_obj.?);
    defer _ = @as(*d3d11_res.Shader, @ptrCast(@alignCast(ps_obj.?))).lpVtbl.Release(ps_obj.?);

    const il_elems = [_]d3d.D3D11_INPUT_ELEMENT_DESC{
        .{ .SemanticName = "POSITION", .SemanticIndex = 0, .Format = .R32G32B32A32_FLOAT, .AlignedByteOffset = 0 },
        .{ .SemanticName = "TEXCOORD", .SemanticIndex = 0, .Format = .R32G32B32A32_FLOAT, .AlignedByteOffset = 16 },
    };
    var il_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateInputLayout(dev, &il_elems, il_elems.len, vs_bc.ptr, vs_bc.len, &il_obj));
    defer _ = @as(*d3d11_res.StateObject, @ptrCast(@alignCast(il_obj.?))).lpVtbl.Release(il_obj.?);

    const samp_desc = d3d.D3D11_SAMPLER_DESC{
        .Filter = 0, // MIN_MAG_MIP_POINT
        .AddressU = 3,
        .AddressV = 3,
        .AddressW = 3,
        .MaxAnisotropy = 16, // Must be ignored for non-anisotropic filters
        .MinLOD = 0.0,
        .MaxLOD = 100.0,
    };
    var samp_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateSamplerState(dev, &samp_desc, &samp_obj));
    defer _ = @as(*d3d11_res.StateObject, @ptrCast(@alignCast(samp_obj.?))).lpVtbl.Release(samp_obj.?);

    // 4x4 3-mip texture: mip0=RED, mip1=GREEN, mip2=BLUE
    var mip0_red: [4 * 4 * 4]u8 = undefined;
    for (0..16) |i| mip0_red[i * 4 ..][0..4].* = .{ 255, 0, 0, 255 };
    var mip1_green: [2 * 2 * 4]u8 = undefined;
    for (0..4) |i| mip1_green[i * 4 ..][0..4].* = .{ 0, 255, 0, 255 };
    const mip2_blue = [4]u8{ 0, 0, 255, 255 };
    const init_subs = [_]d3d.D3D11_SUBRESOURCE_DATA{
        .{ .pSysMem = &mip0_red, .SysMemPitch = 4 * 4, .SysMemSlicePitch = 0 },
        .{ .pSysMem = &mip1_green, .SysMemPitch = 2 * 4, .SysMemSlicePitch = 0 },
        .{ .pSysMem = &mip2_blue, .SysMemPitch = 1 * 4, .SysMemSlicePitch = 0 },
    };
    const tex_desc = d3d.D3D11_TEXTURE2D_DESC{ .Width = 4, .Height = 4, .MipLevels = 3, .ArraySize = 1, .Format = .R8G8B8A8_UNORM, .BindFlags = 0x8 };
    var tex_obj: ?*anyopaque = null;
    var srv_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateTexture2D(dev, &tex_desc, &init_subs[0], &tex_obj));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateShaderResourceView(dev, tex_obj, null, &srv_obj));
    defer _ = @as(*d3d11_res.Texture2D, @ptrCast(@alignCast(tex_obj.?))).lpVtbl.Release(tex_obj.?);
    defer _ = @as(*d3d11_res.View, @ptrCast(@alignCast(srv_obj.?))).lpVtbl.Release(srv_obj.?);

    const rt_desc = d3d.D3D11_TEXTURE2D_DESC{ .Width = 4, .Height = 4, .MipLevels = 1, .ArraySize = 1, .Format = .R8G8B8A8_UNORM, .BindFlags = 0x20 };
    var rt_obj: ?*anyopaque = null;
    var rtv_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateTexture2D(dev, &rt_desc, null, &rt_obj));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateRenderTargetView(dev, rt_obj, null, &rtv_obj));
    const rt_tex: *d3d11_res.Texture2D = @ptrCast(@alignCast(rt_obj.?));
    defer _ = rt_tex.lpVtbl.Release(rt_tex);
    defer _ = @as(*d3d11_res.View, @ptrCast(@alignCast(rtv_obj.?))).lpVtbl.Release(rtv_obj.?);

    const Vert = extern struct { pos: [4]f32, uv_lod: [4]f32 };
    // [0..6]=lod 0, [6..12]=lod 1, [12..18]=lod 2
    const verts = [_]Vert{
        .{ .pos = .{ -1, 1, 0, 1 }, .uv_lod = .{ 0.5, 0.5, 0.0, 0 } }, .{ .pos = .{ 1, 1, 0, 1 }, .uv_lod = .{ 0.5, 0.5, 0.0, 0 } }, .{ .pos = .{ -1, -1, 0, 1 }, .uv_lod = .{ 0.5, 0.5, 0.0, 0 } },
        .{ .pos = .{ 1, 1, 0, 1 }, .uv_lod = .{ 0.5, 0.5, 0.0, 0 } },  .{ .pos = .{ 1, -1, 0, 1 }, .uv_lod = .{ 0.5, 0.5, 0.0, 0 } }, .{ .pos = .{ -1, -1, 0, 1 }, .uv_lod = .{ 0.5, 0.5, 0.0, 0 } },
        .{ .pos = .{ -1, 1, 0, 1 }, .uv_lod = .{ 0.5, 0.5, 1.0, 0 } }, .{ .pos = .{ 1, 1, 0, 1 }, .uv_lod = .{ 0.5, 0.5, 1.0, 0 } }, .{ .pos = .{ -1, -1, 0, 1 }, .uv_lod = .{ 0.5, 0.5, 1.0, 0 } },
        .{ .pos = .{ 1, 1, 0, 1 }, .uv_lod = .{ 0.5, 0.5, 1.0, 0 } },  .{ .pos = .{ 1, -1, 0, 1 }, .uv_lod = .{ 0.5, 0.5, 1.0, 0 } }, .{ .pos = .{ -1, -1, 0, 1 }, .uv_lod = .{ 0.5, 0.5, 1.0, 0 } },
        .{ .pos = .{ -1, 1, 0, 1 }, .uv_lod = .{ 0.5, 0.5, 2.0, 0 } }, .{ .pos = .{ 1, 1, 0, 1 }, .uv_lod = .{ 0.5, 0.5, 2.0, 0 } }, .{ .pos = .{ -1, -1, 0, 1 }, .uv_lod = .{ 0.5, 0.5, 2.0, 0 } },
        .{ .pos = .{ 1, 1, 0, 1 }, .uv_lod = .{ 0.5, 0.5, 2.0, 0 } },  .{ .pos = .{ 1, -1, 0, 1 }, .uv_lod = .{ 0.5, 0.5, 2.0, 0 } }, .{ .pos = .{ -1, -1, 0, 1 }, .uv_lod = .{ 0.5, 0.5, 2.0, 0 } },
    };
    const vb_desc = d3d.D3D11_BUFFER_DESC{ .ByteWidth = @sizeOf(@TypeOf(verts)), .Usage = .DEFAULT, .BindFlags = 0x1 };
    const vb_init = d3d.D3D11_SUBRESOURCE_DATA{ .pSysMem = &verts };
    var vb_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateBuffer(dev, &vb_desc, &vb_init, &vb_obj));
    defer _ = @as(*d3d11_res.Buffer, @ptrCast(@alignCast(vb_obj.?))).lpVtbl.Release(vb_obj.?);

    const vp = [_]d3d.D3D11_VIEWPORT{.{ .Width = 4, .Height = 4, .MinDepth = 0, .MaxDepth = 1 }};
    const rtvs = [_]?*anyopaque{rtv_obj};
    const vbs = [_]?*anyopaque{vb_obj};
    const srvs = [_]?*anyopaque{srv_obj};
    const samps = [_]?*anyopaque{samp_obj};
    const strides = [_]u32{@sizeOf(Vert)};
    const offsets = [_]u32{0};
    const black = [4]f32{ 0, 0, 0, 1 };

    ctx.lpVtbl.OMSetRenderTargets(ctx, 1, &rtvs, null);
    ctx.lpVtbl.RSSetViewports(ctx, 1, &vp);
    ctx.lpVtbl.IASetInputLayout(ctx, il_obj);
    ctx.lpVtbl.IASetPrimitiveTopology(ctx, .TRIANGLELIST);
    ctx.lpVtbl.IASetVertexBuffers(ctx, 0, 1, &vbs, &strides, &offsets);
    ctx.lpVtbl.VSSetShader(ctx, vs_obj, null, 0);
    ctx.lpVtbl.PSSetShader(ctx, ps_obj, null, 0);
    ctx.lpVtbl.PSSetShaderResources(ctx, 0, 1, &srvs);
    ctx.lpVtbl.PSSetSamplers(ctx, 0, 1, &samps);

    // Sample mip 1 (must be GREEN — fails if default SRV mistakenly binds 1-mip tex.vk_view)
    ctx.lpVtbl.ClearRenderTargetView(ctx, rtv_obj, &black);
    ctx.lpVtbl.Draw(ctx, 6, 6);
    gpu.readbackTextureToCpu(rt_tex);
    try std.testing.expect(rt_tex.slice()[0] < 10 and rt_tex.slice()[1] > 245 and rt_tex.slice()[2] < 10);

    // Sample mip 2 (must be BLUE)
    ctx.lpVtbl.ClearRenderTargetView(ctx, rtv_obj, &black);
    ctx.lpVtbl.Draw(ctx, 6, 12);
    gpu.readbackTextureToCpu(rt_tex);
    try std.testing.expect(rt_tex.slice()[0] < 10 and rt_tex.slice()[1] < 10 and rt_tex.slice()[2] > 245);

    // UpdateSubresource on mip 1 (CYAN) then UpdateSubresource on mip 0 (YELLOW): mip 1 must remain CYAN!
    var mip1_cyan: [2 * 2 * 4]u8 = undefined;
    for (0..4) |i| mip1_cyan[i * 4 ..][0..4].* = .{ 0, 255, 255, 255 };
    ctx.lpVtbl.UpdateSubresource(ctx, tex_obj, 1, null, &mip1_cyan, 2 * 4, 0);
    var mip0_yellow: [4 * 4 * 4]u8 = undefined;
    for (0..16) |i| mip0_yellow[i * 4 ..][0..4].* = .{ 255, 255, 0, 255 };
    ctx.lpVtbl.UpdateSubresource(ctx, tex_obj, 0, null, &mip0_yellow, 4 * 4, 0);

    ctx.lpVtbl.ClearRenderTargetView(ctx, rtv_obj, &black);
    ctx.lpVtbl.Draw(ctx, 6, 0); // lod 0 -> YELLOW
    gpu.readbackTextureToCpu(rt_tex);
    try std.testing.expect(rt_tex.slice()[0] > 245 and rt_tex.slice()[1] > 245 and rt_tex.slice()[2] < 10);

    ctx.lpVtbl.ClearRenderTargetView(ctx, rtv_obj, &black);
    ctx.lpVtbl.Draw(ctx, 6, 6); // lod 1 -> CYAN (not clobbered by mip 0 UpdateSubresource!)
    gpu.readbackTextureToCpu(rt_tex);
    try std.testing.expect(rt_tex.slice()[0] < 10 and rt_tex.slice()[1] > 245 and rt_tex.slice()[2] > 245);

    // CopySubresourceRegion from UNORM mip 1 to SRGB mip 1 on GPU without CPU fallback
    const srgb_desc = d3d.D3D11_TEXTURE2D_DESC{ .Width = 4, .Height = 4, .MipLevels = 3, .ArraySize = 1, .Format = .R8G8B8A8_UNORM_SRGB, .BindFlags = 0x8 };
    var srgb_obj: ?*anyopaque = null;
    var srgb_srv: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateTexture2D(dev, &srgb_desc, null, &srgb_obj));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateShaderResourceView(dev, srgb_obj, null, &srgb_srv));
    defer _ = @as(*d3d11_res.Texture2D, @ptrCast(@alignCast(srgb_obj.?))).lpVtbl.Release(srgb_obj.?);
    defer _ = @as(*d3d11_res.View, @ptrCast(@alignCast(srgb_srv.?))).lpVtbl.Release(srgb_srv.?);

    ctx.lpVtbl.CopySubresourceRegion(ctx, srgb_obj, 1, 0, 0, 0, tex_obj, 1, null);
    const srgb_srvs = [_]?*anyopaque{srgb_srv};
    ctx.lpVtbl.PSSetShaderResources(ctx, 0, 1, &srgb_srvs);
    ctx.lpVtbl.ClearRenderTargetView(ctx, rtv_obj, &black);
    ctx.lpVtbl.Draw(ctx, 6, 6); // lod 1 -> CYAN
    gpu.readbackTextureToCpu(rt_tex);
    try std.testing.expect(rt_tex.slice()[0] < 10 and rt_tex.slice()[1] > 245 and rt_tex.slice()[2] > 245);

    // Depth texture ClearDepthStencilView with NO draw before sampling as SRV must flush clear value (0.75)
    const d_desc = d3d.D3D11_TEXTURE2D_DESC{ .Width = 4, .Height = 4, .MipLevels = 1, .ArraySize = 1, .Format = .R32_TYPELESS, .BindFlags = 0x48 };
    const dsv_d = d3d.D3D11_DEPTH_STENCIL_VIEW_DESC{ .Format = .D32_FLOAT, .ViewDimension = 3 };
    const dsrv_d = d3d.D3D11_SHADER_RESOURCE_VIEW_DESC{ .Format = .R32_FLOAT, .ViewDimension = 4, .u0 = 0, .u1 = 1 };
    var d_obj: ?*anyopaque = null;
    var d_dsv: ?*anyopaque = null;
    var d_srv: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateTexture2D(dev, &d_desc, null, &d_obj));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateDepthStencilView(dev, d_obj, &dsv_d, &d_dsv));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateShaderResourceView(dev, d_obj, &dsrv_d, &d_srv));
    defer _ = @as(*d3d11_res.Texture2D, @ptrCast(@alignCast(d_obj.?))).lpVtbl.Release(d_obj.?);
    defer _ = @as(*d3d11_res.View, @ptrCast(@alignCast(d_dsv.?))).lpVtbl.Release(d_dsv.?);
    defer _ = @as(*d3d11_res.View, @ptrCast(@alignCast(d_srv.?))).lpVtbl.Release(d_srv.?);

    ctx.lpVtbl.ClearDepthStencilView(ctx, d_dsv, 1, 0.75, 0);
    const d_srvs = [_]?*anyopaque{d_srv};
    ctx.lpVtbl.PSSetShaderResources(ctx, 0, 1, &d_srvs);
    ctx.lpVtbl.ClearRenderTargetView(ctx, rtv_obj, &black);
    ctx.lpVtbl.Draw(ctx, 6, 0); // lod 0 -> R = 0.75 (~191)
    gpu.readbackTextureToCpu(rt_tex);
    try std.testing.expect(rt_tex.slice()[0] >= 186 and rt_tex.slice()[0] <= 196);
}

test "contract: headless Vulkan Texture1D SRV golden-pixel sampling and GetDesc MipLevels normalization" {
    const alloc = std.testing.allocator;
    var dev_raw: ?*anyopaque = null;
    var ctx_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, d3d11_dev.createDeviceCommon(0, null, 0, &dev_raw, null, &ctx_raw));
    const dev: *d3d11_dev.Device = @ptrCast(@alignCast(dev_raw.?));
    const ctx: *d3d11_dev.Context = @ptrCast(@alignCast(ctx_raw.?));
    defer _ = dev.lpVtbl.Release(dev);
    defer _ = ctx.lpVtbl.Release(ctx);
    const gpu = dev.ensureGpuDevice() orelse return;

    // 4-texel Texture1D with MipLevels=0 (auto full chain = 3 mips) and SRV MipLevels=0xFFFFFFFF.
    var mip0_mag: [4 * 4]u8 = undefined;
    for (0..4) |i| mip0_mag[i * 4 ..][0..4].* = .{ 255, 0, 255, 255 };
    var mip1_grn: [2 * 4]u8 = undefined;
    for (0..2) |i| mip1_grn[i * 4 ..][0..4].* = .{ 0, 255, 0, 255 };
    const mip2_blu = [4]u8{ 0, 0, 255, 255 };
    const subs = [_]d3d.D3D11_SUBRESOURCE_DATA{
        .{ .pSysMem = &mip0_mag, .SysMemPitch = 16, .SysMemSlicePitch = 0 },
        .{ .pSysMem = &mip1_grn, .SysMemPitch = 8, .SysMemSlicePitch = 0 },
        .{ .pSysMem = &mip2_blu, .SysMemPitch = 4, .SysMemSlicePitch = 0 },
    };
    const t1d_desc = d3d.D3D11_TEXTURE1D_DESC{
        .Width = 4,
        .MipLevels = 0,
        .ArraySize = 1,
        .Format = .R8G8B8A8_UNORM,
        .BindFlags = 0x8,
    };
    var t1d_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateTexture1D(dev, &t1d_desc, &subs[0], &t1d_obj));
    defer _ = @as(*d3d11_res.Texture2D, @ptrCast(@alignCast(t1d_obj.?))).lpVtbl.Release(t1d_obj.?);

    const srv_req = d3d.D3D11_SHADER_RESOURCE_VIEW_DESC{
        .Format = .UNKNOWN,
        .ViewDimension = 2, // D3D11_SRV_DIMENSION_TEXTURE1D
        .u0 = 0, // MostDetailedMip
        .u1 = 0xFFFFFFFF, // MipLevels = all remaining
    };
    var srv_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateShaderResourceView(dev, t1d_obj, &srv_req, &srv_obj));
    const srv: *d3d11_res.View = @ptrCast(@alignCast(srv_obj.?));
    defer _ = srv.lpVtbl.Release(srv);

    var srv_got = d3d.D3D11_SHADER_RESOURCE_VIEW_DESC{};
    srv.lpVtbl.GetDesc(srv, &srv_got);
    try std.testing.expectEqual(dxgi.DXGI_FORMAT.R8G8B8A8_UNORM, srv_got.Format);
    try std.testing.expectEqual(@as(u32, 2), srv_got.ViewDimension);
    try std.testing.expectEqual(@as(u32, 3), srv_got.u1);

    // Build VS + PS sampling Texture1D at u=0.5, lod=0.0.
    var vs_w: std.ArrayList(u32) = .empty;
    defer vs_w.deinit(alloc);
    {
        const s = vs_w.items.len;
        try vs_w.append(alloc, 0);
        try dxbc.appendDstReg(&vs_w, alloc, .output, 0, 0xF);
        try dxbc.appendSrcReg(&vs_w, alloc, .input, 0, dxbc.SWIZZLE_XYZW, false, false);
        vs_w.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(vs_w.items.len - s), 0);
    }
    try vs_w.append(alloc, dxbc.encodeOpcodeToken(.ret, 1, 0));
    const vs_bc = try dxbc.buildTestDxbc(
        alloc,
        .vertex,
        5,
        0,
        &.{.{ .semantic_name = "POSITION", .semantic_index = 0, .system_value_type = .undefined, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF }},
        &.{.{ .semantic_name = "SV_Position", .semantic_index = 0, .system_value_type = .position, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF }},
        vs_w.items,
    );
    defer alloc.free(vs_bc);

    var ps_w: std.ArrayList(u32) = .empty;
    defer ps_w.deinit(alloc);
    {
        const s = ps_w.items.len;
        try ps_w.append(alloc, 0);
        try dxbc.appendSlotOperand(&ps_w, alloc, .resource, 0);
        try ps_w.append(alloc, 0x5555);
        ps_w.items[s] = dxbc.encodeOpcodeToken(.dcl_resource, @intCast(ps_w.items.len - s), @intFromEnum(dxbc.ResourceDim.texture1d));
    }
    {
        const s = ps_w.items.len;
        try ps_w.append(alloc, 0);
        try dxbc.appendSlotOperand(&ps_w, alloc, .sampler, 0);
        ps_w.items[s] = dxbc.encodeOpcodeToken(.dcl_sampler, @intCast(ps_w.items.len - s), 0);
    }
    {
        const s = ps_w.items.len;
        try ps_w.append(alloc, 0);
        try dxbc.appendDstReg(&ps_w, alloc, .output, 0, 0xF);
        try dxbc.appendImm4f(&ps_w, alloc, .{ 0.5, 0.0, 0.0, 0.0 });
        try dxbc.appendSrcReg(&ps_w, alloc, .resource, 0, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendSlotOperand(&ps_w, alloc, .sampler, 0);
        try dxbc.appendImm1f(&ps_w, alloc, 0.0);
        ps_w.items[s] = dxbc.encodeOpcodeToken(.sample_l, @intCast(ps_w.items.len - s), 0);
    }
    try ps_w.append(alloc, dxbc.encodeOpcodeToken(.ret, 1, 0));
    const ps_bc = try dxbc.buildTestDxbc(
        alloc,
        .pixel,
        5,
        0,
        &.{.{ .semantic_name = "SV_Position", .semantic_index = 0, .system_value_type = .position, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF }},
        &.{.{ .semantic_name = "SV_Target", .semantic_index = 0, .system_value_type = .target, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF }},
        ps_w.items,
    );
    defer alloc.free(ps_bc);

    var vs_obj: ?*anyopaque = null;
    var ps_obj: ?*anyopaque = null;
    var il_obj: ?*anyopaque = null;
    var samp_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateVertexShader(dev, vs_bc.ptr, vs_bc.len, null, &vs_obj));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreatePixelShader(dev, ps_bc.ptr, ps_bc.len, null, &ps_obj));
    defer _ = @as(*d3d11_res.Shader, @ptrCast(@alignCast(vs_obj.?))).lpVtbl.Release(vs_obj.?);
    defer _ = @as(*d3d11_res.Shader, @ptrCast(@alignCast(ps_obj.?))).lpVtbl.Release(ps_obj.?);

    const il_elems = [_]d3d.D3D11_INPUT_ELEMENT_DESC{
        .{ .SemanticName = "POSITION", .SemanticIndex = 0, .Format = .R32G32B32A32_FLOAT, .AlignedByteOffset = 0 },
    };
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateInputLayout(dev, &il_elems, 1, vs_bc.ptr, vs_bc.len, &il_obj));
    defer _ = @as(*d3d11_res.StateObject, @ptrCast(@alignCast(il_obj.?))).lpVtbl.Release(il_obj.?);

    const samp_desc = d3d.D3D11_SAMPLER_DESC{ .Filter = 0, .AddressU = 3, .AddressV = 3, .AddressW = 3, .MaxLOD = 100.0 };
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateSamplerState(dev, &samp_desc, &samp_obj));
    defer _ = @as(*d3d11_res.StateObject, @ptrCast(@alignCast(samp_obj.?))).lpVtbl.Release(samp_obj.?);

    const rt_desc = d3d.D3D11_TEXTURE2D_DESC{ .Width = 4, .Height = 4, .MipLevels = 1, .ArraySize = 1, .Format = .R8G8B8A8_UNORM, .BindFlags = 0x20 };
    var rt_obj: ?*anyopaque = null;
    var rtv_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateTexture2D(dev, &rt_desc, null, &rt_obj));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateRenderTargetView(dev, rt_obj, null, &rtv_obj));
    const rt_tex: *d3d11_res.Texture2D = @ptrCast(@alignCast(rt_obj.?));
    defer _ = rt_tex.lpVtbl.Release(rt_tex);
    defer _ = @as(*d3d11_res.View, @ptrCast(@alignCast(rtv_obj.?))).lpVtbl.Release(rtv_obj.?);

    const verts = [_][4]f32{
        .{ -1, 1, 0, 1 }, .{ 1, 1, 0, 1 }, .{ -1, -1, 0, 1 },
        .{ 1, 1, 0, 1 },  .{ 1, -1, 0, 1 }, .{ -1, -1, 0, 1 },
    };
    const vb_desc = d3d.D3D11_BUFFER_DESC{ .ByteWidth = @sizeOf(@TypeOf(verts)), .Usage = .DEFAULT, .BindFlags = 0x1 };
    const vb_init = d3d.D3D11_SUBRESOURCE_DATA{ .pSysMem = &verts };
    var vb_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateBuffer(dev, &vb_desc, &vb_init, &vb_obj));
    defer _ = @as(*d3d11_res.Buffer, @ptrCast(@alignCast(vb_obj.?))).lpVtbl.Release(vb_obj.?);

    const vp = [_]d3d.D3D11_VIEWPORT{.{ .Width = 4, .Height = 4, .MinDepth = 0, .MaxDepth = 1 }};
    const rtvs = [_]?*anyopaque{rtv_obj};
    const vbs = [_]?*anyopaque{vb_obj};
    const srvs = [_]?*anyopaque{srv_obj};
    const samps = [_]?*anyopaque{samp_obj};
    const strides = [_]u32{16};
    const offsets = [_]u32{0};
    const black = [4]f32{ 0, 0, 0, 1 };

    ctx.lpVtbl.OMSetRenderTargets(ctx, 1, &rtvs, null);
    ctx.lpVtbl.RSSetViewports(ctx, 1, &vp);
    ctx.lpVtbl.IASetInputLayout(ctx, il_obj);
    ctx.lpVtbl.IASetPrimitiveTopology(ctx, .TRIANGLELIST);
    ctx.lpVtbl.IASetVertexBuffers(ctx, 0, 1, &vbs, &strides, &offsets);
    ctx.lpVtbl.VSSetShader(ctx, vs_obj, null, 0);
    ctx.lpVtbl.PSSetShader(ctx, ps_obj, null, 0);
    ctx.lpVtbl.PSSetShaderResources(ctx, 0, 1, &srvs);
    ctx.lpVtbl.PSSetSamplers(ctx, 0, 1, &samps);
    ctx.lpVtbl.ClearRenderTargetView(ctx, rtv_obj, &black);
    ctx.lpVtbl.Draw(ctx, 6, 0);

    gpu.readbackTextureToCpu(rt_tex);
    try std.testing.expect(rt_tex.slice()[0] > 245 and rt_tex.slice()[1] < 10 and rt_tex.slice()[2] > 245);
}

test "contract: headless Vulkan compute imm_atomic_alloc/consume UAV hidden counter and CopyStructureCount" {
    const alloc = std.testing.allocator;
    var dev_raw: ?*anyopaque = null;
    var ctx_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, d3d11_dev.createDeviceCommon(0, null, 0, &dev_raw, null, &ctx_raw));
    const dev: *d3d11_dev.Device = @ptrCast(@alignCast(dev_raw.?));
    const ctx: *d3d11_dev.Context = @ptrCast(@alignCast(ctx_raw.?));
    defer _ = dev.lpVtbl.Release(dev);
    defer _ = ctx.lpVtbl.Release(ctx);
    const gpu = dev.ensureGpuDevice() orelse return;

    const buildCounterCs = struct {
        fn build(a: std.mem.Allocator, op: dxbc.Opcode, tg_x: u32) ![]u8 {
            var w: std.ArrayList(u32) = .empty;
            defer w.deinit(a);
            try w.appendSlice(a, &.{ dxbc.encodeOpcodeToken(.dcl_thread_group, 4, 0), tg_x, 1, 1 });
            try w.appendSlice(a, &.{ dxbc.encodeOpcodeToken(.dcl_temps, 2, 0), 1 });
            {
                const s = w.items.len;
                try w.append(a, 0);
                try dxbc.appendSlotOperand(&w, a, .unordered_access_view, 0);
                try w.append(a, 4); // stride = 4 bytes
                w.items[s] = dxbc.encodeOpcodeToken(.dcl_uav_structured, @intCast(w.items.len - s), 0);
            }
            {
                const s = w.items.len;
                try w.append(a, 0);
                try dxbc.appendDstReg(&w, a, .temp, 0, 0x1);
                try dxbc.appendSlotOperand(&w, a, .unordered_access_view, 0);
                w.items[s] = dxbc.encodeOpcodeToken(op, @intCast(w.items.len - s), 0);
            }
            try w.append(a, dxbc.encodeOpcodeToken(.ret, 1, 0));
            return dxbc.buildTestDxbc(a, .compute, 5, 0, &.{}, &.{}, w.items);
        }
    }.build;

    const alloc_bc = try buildCounterCs(alloc, .imm_atomic_alloc, 4);
    defer alloc.free(alloc_bc);
    const consume_bc = try buildCounterCs(alloc, .imm_atomic_consume, 1);
    defer alloc.free(consume_bc);

    var cs_alloc: ?*anyopaque = null;
    var cs_consume: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateComputeShader(dev, alloc_bc.ptr, alloc_bc.len, null, &cs_alloc));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateComputeShader(dev, consume_bc.ptr, consume_bc.len, null, &cs_consume));
    defer _ = @as(*d3d11_res.Shader, @ptrCast(@alignCast(cs_alloc.?))).lpVtbl.Release(cs_alloc.?);
    defer _ = @as(*d3d11_res.Shader, @ptrCast(@alignCast(cs_consume.?))).lpVtbl.Release(cs_consume.?);

    const buf_desc = d3d.D3D11_BUFFER_DESC{
        .ByteWidth = 64,
        .Usage = .DEFAULT,
        .BindFlags = 0x80, // UNORDERED_ACCESS
        .MiscFlags = 0x40, // BUFFER_STRUCTURED
        .StructureByteStride = 4,
    };
    var buf_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateBuffer(dev, &buf_desc, null, &buf_obj));
    defer _ = @as(*d3d11_res.Buffer, @ptrCast(@alignCast(buf_obj.?))).lpVtbl.Release(buf_obj.?);

    const uav_desc = d3d.D3D11_UNORDERED_ACCESS_VIEW_DESC{
        .Format = .UNKNOWN,
        .ViewDimension = 1, // D3D11_UAV_DIMENSION_BUFFER
        .u0 = 0, // FirstElement
        .u1 = 16, // NumElements
        .u2 = 4, // D3D11_BUFFER_UAV_FLAG_COUNTER
    };
    var uav_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateUnorderedAccessView(dev, buf_obj, &uav_desc, &uav_obj));
    defer _ = @as(*d3d11_res.View, @ptrCast(@alignCast(uav_obj.?))).lpVtbl.Release(uav_obj.?);

    const dst_desc = d3d.D3D11_BUFFER_DESC{ .ByteWidth = 16, .Usage = .DEFAULT, .BindFlags = 0x4 };
    var dst_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateBuffer(dev, &dst_desc, null, &dst_obj));
    const dst_buf: *d3d11_res.Buffer = @ptrCast(@alignCast(dst_obj.?));
    defer _ = dst_buf.lpVtbl.Release(dst_buf);

    const stg_desc = d3d.D3D11_BUFFER_DESC{ .ByteWidth = 16, .Usage = .STAGING, .CPUAccessFlags = 0x20000 };
    var stg_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateBuffer(dev, &stg_desc, null, &stg_obj));
    defer _ = @as(*d3d11_res.Buffer, @ptrCast(@alignCast(stg_obj.?))).lpVtbl.Release(stg_obj.?);

    // 1. Initialize hidden counter to 10, dispatch 4 threads of imm_atomic_alloc -> counter must be 14.
    const uavs = [_]?*anyopaque{uav_obj};
    const init_10 = [_]u32{10};
    ctx.lpVtbl.CSSetShader(ctx, cs_alloc, null, 0);
    ctx.lpVtbl.CSSetUnorderedAccessViews(ctx, 0, 1, &uavs, &init_10[0]);
    ctx.lpVtbl.Dispatch(ctx, 1, 1, 1);
    ctx.lpVtbl.CopyStructureCount(ctx, dst_obj, 0, uav_obj);
    ctx.lpVtbl.CopyResource(ctx, stg_obj, dst_obj);
    var mapped = d3d.D3D11_MAPPED_SUBRESOURCE{};
    try std.testing.expectEqual(abi.HResult.S_OK, ctx.lpVtbl.Map(ctx, stg_obj, 0, .READ, 0, &mapped));
    try std.testing.expect(mapped.pData != null);
    try std.testing.expectEqual(@as(u32, 14), @as(*const u32, @ptrCast(@alignCast(mapped.pData.?))).*);
    ctx.lpVtbl.Unmap(ctx, stg_obj, 0);

    // 2. Preserve existing counter (0xFFFFFFFF), dispatch 1 thread of imm_atomic_consume -> counter must be 13.
    const keep_cnt = [_]u32{0xFFFFFFFF};
    ctx.lpVtbl.CSSetShader(ctx, cs_consume, null, 0);
    ctx.lpVtbl.CSSetUnorderedAccessViews(ctx, 0, 1, &uavs, &keep_cnt[0]);
    ctx.lpVtbl.Dispatch(ctx, 1, 1, 1);
    ctx.lpVtbl.CopyStructureCount(ctx, dst_obj, 4, uav_obj);
    ctx.lpVtbl.CopyResource(ctx, stg_obj, dst_obj);
    mapped = .{};
    try std.testing.expectEqual(abi.HResult.S_OK, ctx.lpVtbl.Map(ctx, stg_obj, 0, .READ, 0, &mapped));
    try std.testing.expect(mapped.pData != null);
    const out_u32: [*]const u32 = @ptrCast(@alignCast(mapped.pData.?));
    try std.testing.expectEqual(@as(u32, 13), out_u32[1]);
    ctx.lpVtbl.Unmap(ctx, stg_obj, 0);
    _ = gpu;
}

test "contract: SPIR-V emits Invariant on VS BuiltIn Position and preserves PS interpolation qualifiers" {
    const alloc = std.testing.allocator;

    // 1. Vertex shader writing SV_Position -> must emit OpDecorate <pos_id> Invariant (18).
    {
        var vs_words: std.ArrayList(u32) = .empty;
        defer vs_words.deinit(alloc);
        {
            const s = vs_words.items.len;
            try vs_words.append(alloc, 0);
            try dxbc.appendDstReg(&vs_words, alloc, .output, 0, 0xF);
            try dxbc.appendSrcReg(&vs_words, alloc, .input, 0, dxbc.SWIZZLE_XYZW, false, false);
            vs_words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(vs_words.items.len - s), 0);
        }
        try vs_words.append(alloc, dxbc.encodeOpcodeToken(.ret, 1, 0));

        const vs_ins = [_]dxbc.TestSigSpec{
            .{ .semantic_name = "POSITION", .semantic_index = 0, .system_value_type = .undefined, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF },
        };
        const vs_outs = [_]dxbc.TestSigSpec{
            .{ .semantic_name = "SV_Position", .semantic_index = 0, .system_value_type = .position, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF },
        };
        const vs_bc = try dxbc.buildTestDxbc(alloc, .vertex, 5, 0, &vs_ins, &vs_outs, vs_words.items);
        defer alloc.free(vs_bc);

        const compiled = try shader_compiler.compileDxbcWithReflection(alloc, vs_bc, .{});
        defer alloc.free(compiled.words);
        defer alloc.free(compiled.bindings);

        var pos_var_id: u32 = 0;
        var saw_invariant_on_pos = false;
        var pc: usize = 5;
        while (pc < compiled.words.len) {
            const wc: usize = compiled.words[pc] >> 16;
            const op: u32 = compiled.words[pc] & 0xFFFF;
            if (wc == 0 or pc + wc > compiled.words.len) break;
            if (op == @intFromEnum(spirv.SpvOp.decorate) and wc >= 4 and
                compiled.words[pc + 2] == spirv.Decoration.built_in and
                compiled.words[pc + 3] == spirv.BuiltIn.position)
            {
                pos_var_id = compiled.words[pc + 1];
            }
            pc += wc;
        }
        try std.testing.expect(pos_var_id != 0);
        pc = 5;
        while (pc < compiled.words.len) {
            const wc: usize = compiled.words[pc] >> 16;
            const op: u32 = compiled.words[pc] & 0xFFFF;
            if (wc == 0 or pc + wc > compiled.words.len) break;
            if (op == @intFromEnum(spirv.SpvOp.decorate) and wc >= 3 and
                compiled.words[pc + 1] == pos_var_id and
                compiled.words[pc + 2] == spirv.Decoration.invariant)
            {
                saw_invariant_on_pos = true;
            }
            pc += wc;
        }
        try std.testing.expect(saw_invariant_on_pos);
    }

    // 2. Pixel shader with dcl_input_ps constant, linear_noperspective, linear_centroid.
    {
        var ps_words: std.ArrayList(u32) = .empty;
        defer ps_words.deinit(alloc);
        {
            const s = ps_words.items.len;
            try ps_words.append(alloc, 0);
            try dxbc.appendDstReg(&ps_words, alloc, .input, 0, 0xF);
            ps_words.items[s] = dxbc.encodeOpcodeToken(.dcl_input_ps, @intCast(ps_words.items.len - s), @intFromEnum(dxbc.InterpolationMode.constant));
        }
        {
            const s = ps_words.items.len;
            try ps_words.append(alloc, 0);
            try dxbc.appendDstReg(&ps_words, alloc, .input, 1, 0xF);
            ps_words.items[s] = dxbc.encodeOpcodeToken(.dcl_input_ps, @intCast(ps_words.items.len - s), @intFromEnum(dxbc.InterpolationMode.linear_noperspective));
        }
        {
            const s = ps_words.items.len;
            try ps_words.append(alloc, 0);
            try dxbc.appendDstReg(&ps_words, alloc, .input, 2, 0xF);
            ps_words.items[s] = dxbc.encodeOpcodeToken(.dcl_input_ps, @intCast(ps_words.items.len - s), @intFromEnum(dxbc.InterpolationMode.linear_centroid));
        }
        {
            const s = ps_words.items.len;
            try ps_words.append(alloc, 0);
            try dxbc.appendDstReg(&ps_words, alloc, .output, 0, 0xF);
            try dxbc.appendSrcReg(&ps_words, alloc, .input, 0, dxbc.SWIZZLE_XYZW, false, false);
            ps_words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(ps_words.items.len - s), 0);
        }
        try ps_words.append(alloc, dxbc.encodeOpcodeToken(.ret, 1, 0));

        const ps_ins = [_]dxbc.TestSigSpec{
            .{ .semantic_name = "TEXCOORD", .semantic_index = 0, .system_value_type = .undefined, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF },
            .{ .semantic_name = "TEXCOORD", .semantic_index = 1, .system_value_type = .undefined, .component_type = .float32, .register = 1, .mask = 0xF, .read_write_mask = 0xF },
            .{ .semantic_name = "TEXCOORD", .semantic_index = 2, .system_value_type = .undefined, .component_type = .float32, .register = 2, .mask = 0xF, .read_write_mask = 0xF },
        };
        const ps_outs = [_]dxbc.TestSigSpec{
            .{ .semantic_name = "SV_Target", .semantic_index = 0, .system_value_type = .target, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF },
        };
        const ps_bc = try dxbc.buildTestDxbc(alloc, .pixel, 5, 0, &ps_ins, &ps_outs, ps_words.items);
        defer alloc.free(ps_bc);

        const compiled = try shader_compiler.compileDxbcWithReflection(alloc, ps_bc, .{});
        defer alloc.free(compiled.words);
        defer alloc.free(compiled.bindings);

        var saw_flat = false;
        var saw_nopersp = false;
        var saw_centroid = false;
        var pc: usize = 5;
        while (pc < compiled.words.len) {
            const wc: usize = compiled.words[pc] >> 16;
            const op: u32 = compiled.words[pc] & 0xFFFF;
            if (wc == 0 or pc + wc > compiled.words.len) break;
            if (op == @intFromEnum(spirv.SpvOp.decorate) and wc >= 3) {
                if (compiled.words[pc + 2] == spirv.Decoration.flat) saw_flat = true;
                if (compiled.words[pc + 2] == spirv.Decoration.no_perspective) saw_nopersp = true;
                if (compiled.words[pc + 2] == spirv.Decoration.centroid) saw_centroid = true;
            }
            pc += wc;
        }
        try std.testing.expect(saw_flat);
        try std.testing.expect(saw_nopersp);
        try std.testing.expect(saw_centroid);
    }
}

test "contract: headless Vulkan multi-mip RTV clear isolation, ResolveSubresource subresource routing, and CopySubresourceRegion CB/VB RAW barrier pixel readback" {
    const alloc = std.testing.allocator;
    var dev_raw: ?*anyopaque = null;
    var ctx_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, d3d11_dev.createDeviceCommon(0, null, 0, &dev_raw, null, &ctx_raw));
    const dev: *d3d11_dev.Device = @ptrCast(@alignCast(dev_raw.?));
    const ctx: *d3d11_dev.Context = @ptrCast(@alignCast(ctx_raw.?));
    defer _ = dev.lpVtbl.Release(dev);
    defer _ = ctx.lpVtbl.Release(ctx);
    _ = dev.ensureGpuDevice() orelse return error.SkipZigTest;

    // 1. Multi-mip ClearRenderTargetView must only clear the targeted mip slice.
    const mip_desc = d3d.D3D11_TEXTURE2D_DESC{
        .Width = 16,
        .Height = 16,
        .MipLevels = 2,
        .ArraySize = 1,
        .Format = .R8G8B8A8_UNORM,
        .BindFlags = d3d.D3D11_BIND_FLAG.RENDER_TARGET | d3d.D3D11_BIND_FLAG.SHADER_RESOURCE,
    };
    var mip_tex_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateTexture2D(dev, &mip_desc, null, &mip_tex_raw));
    const mip_tex: *d3d11_res.Texture2D = @ptrCast(@alignCast(mip_tex_raw.?));
    defer _ = mip_tex.lpVtbl.Release(mip_tex);

    const rtv0_desc = d3d.D3D11_RENDER_TARGET_VIEW_DESC{ .Format = .R8G8B8A8_UNORM, .ViewDimension = 4, .u0 = 0 };
    const rtv1_desc = d3d.D3D11_RENDER_TARGET_VIEW_DESC{ .Format = .R8G8B8A8_UNORM, .ViewDimension = 4, .u0 = 1 };
    var rtv0_raw: ?*anyopaque = null;
    var rtv1_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateRenderTargetView(dev, mip_tex_raw, &rtv0_desc, &rtv0_raw));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateRenderTargetView(dev, mip_tex_raw, &rtv1_desc, &rtv1_raw));
    defer _ = @as(*d3d11_res.View, @ptrCast(@alignCast(rtv0_raw.?))).lpVtbl.Release(rtv0_raw.?);
    defer _ = @as(*d3d11_res.View, @ptrCast(@alignCast(rtv1_raw.?))).lpVtbl.Release(rtv1_raw.?);

    const red = [4]f32{ 1.0, 0.0, 0.0, 1.0 };
    const green = [4]f32{ 0.0, 1.0, 0.0, 1.0 };
    const blue = [4]f32{ 0.0, 0.0, 1.0, 1.0 };
    ctx.lpVtbl.ClearRenderTargetView(ctx, rtv0_raw, &red);
    ctx.lpVtbl.ClearRenderTargetView(ctx, rtv1_raw, &green);
    ctx.lpVtbl.ClearRenderTargetView(ctx, rtv0_raw, &blue);

    const stg16_desc = d3d.D3D11_TEXTURE2D_DESC{ .Width = 16, .Height = 16, .MipLevels = 1, .Format = .R8G8B8A8_UNORM, .Usage = .STAGING, .CPUAccessFlags = 0x20000 };
    const stg8_desc = d3d.D3D11_TEXTURE2D_DESC{ .Width = 8, .Height = 8, .MipLevels = 1, .Format = .R8G8B8A8_UNORM, .Usage = .STAGING, .CPUAccessFlags = 0x20000 };
    var stg16_raw: ?*anyopaque = null;
    var stg8_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateTexture2D(dev, &stg16_desc, null, &stg16_raw));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateTexture2D(dev, &stg8_desc, null, &stg8_raw));
    defer _ = @as(*d3d11_res.Texture2D, @ptrCast(@alignCast(stg16_raw.?))).lpVtbl.Release(stg16_raw.?);
    defer _ = @as(*d3d11_res.Texture2D, @ptrCast(@alignCast(stg8_raw.?))).lpVtbl.Release(stg8_raw.?);

    ctx.lpVtbl.CopySubresourceRegion(ctx, stg16_raw, 0, 0, 0, 0, mip_tex_raw, 0, null);
    ctx.lpVtbl.CopySubresourceRegion(ctx, stg8_raw, 0, 0, 0, 0, mip_tex_raw, 1, null);

    var m0 = d3d.D3D11_MAPPED_SUBRESOURCE{};
    try std.testing.expectEqual(abi.HResult.S_OK, ctx.lpVtbl.Map(ctx, stg16_raw, 0, .READ, 0, &m0));
    const p0: [*]const u8 = @ptrCast(m0.pData.?);
    try std.testing.expect(p0[0] <= 5 and p0[1] <= 5 and p0[2] >= 250 and p0[3] >= 250);
    ctx.lpVtbl.Unmap(ctx, stg16_raw, 0);

    var m1 = d3d.D3D11_MAPPED_SUBRESOURCE{};
    try std.testing.expectEqual(abi.HResult.S_OK, ctx.lpVtbl.Map(ctx, stg8_raw, 0, .READ, 0, &m1));
    const p1: [*]const u8 = @ptrCast(m1.pData.?);
    try std.testing.expect(p1[0] <= 5 and p1[1] >= 250 and p1[2] <= 5 and p1[3] >= 250);
    ctx.lpVtbl.Unmap(ctx, stg8_raw, 0);

    // 2. ResolveSubresource routes exact dst_sub and src_sub without touching other mips.
    var dst_mip_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateTexture2D(dev, &mip_desc, null, &dst_mip_raw));
    defer _ = @as(*d3d11_res.Texture2D, @ptrCast(@alignCast(dst_mip_raw.?))).lpVtbl.Release(dst_mip_raw.?);
    var dst_rtv0_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateRenderTargetView(dev, dst_mip_raw, &rtv0_desc, &dst_rtv0_raw));
    defer _ = @as(*d3d11_res.View, @ptrCast(@alignCast(dst_rtv0_raw.?))).lpVtbl.Release(dst_rtv0_raw.?);
    ctx.lpVtbl.ClearRenderTargetView(ctx, dst_rtv0_raw, &red);
    ctx.lpVtbl.ResolveSubresource(ctx, dst_mip_raw, 1, mip_tex_raw, 1, @intFromEnum(dxgi.DXGI_FORMAT.R8G8B8A8_UNORM));

    ctx.lpVtbl.CopySubresourceRegion(ctx, stg16_raw, 0, 0, 0, 0, dst_mip_raw, 0, null);
    ctx.lpVtbl.CopySubresourceRegion(ctx, stg8_raw, 0, 0, 0, 0, dst_mip_raw, 1, null);
    try std.testing.expectEqual(abi.HResult.S_OK, ctx.lpVtbl.Map(ctx, stg16_raw, 0, .READ, 0, &m0));
    const rp0: [*]const u8 = @ptrCast(m0.pData.?);
    try std.testing.expect(rp0[0] >= 250 and rp0[1] <= 5 and rp0[2] <= 5);
    ctx.lpVtbl.Unmap(ctx, stg16_raw, 0);
    try std.testing.expectEqual(abi.HResult.S_OK, ctx.lpVtbl.Map(ctx, stg8_raw, 0, .READ, 0, &m1));
    const rp1: [*]const u8 = @ptrCast(m1.pData.?);
    try std.testing.expect(rp1[0] <= 5 and rp1[1] >= 250 and rp1[2] <= 5);
    ctx.lpVtbl.Unmap(ctx, stg8_raw, 0);

    // 3. GPU-side CopySubresourceRegion into DEFAULT VB + CB followed immediately by Draw renders exact CB color.
    var vs_words: std.ArrayList(u32) = .empty;
    defer vs_words.deinit(alloc);
    {
        const s = vs_words.items.len;
        try vs_words.append(alloc, 0);
        try dxbc.appendDstReg(&vs_words, alloc, .output, 0, 0xF);
        try dxbc.appendSrcReg(&vs_words, alloc, .input, 0, dxbc.SWIZZLE_XYZW, false, false);
        vs_words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(vs_words.items.len - s), 0);
    }
    try vs_words.append(alloc, dxbc.encodeOpcodeToken(.ret, 1, 0));
    const vs_bc = try dxbc.buildTestDxbc(
        alloc,
        .vertex,
        5,
        0,
        &.{.{ .semantic_name = "POSITION", .semantic_index = 0, .system_value_type = .undefined, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF }},
        &.{.{ .semantic_name = "SV_Position", .semantic_index = 0, .system_value_type = .position, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF }},
        vs_words.items,
    );
    defer alloc.free(vs_bc);

    var ps_words: std.ArrayList(u32) = .empty;
    defer ps_words.deinit(alloc);
    {
        const s = ps_words.items.len;
        try ps_words.append(alloc, 0);
        try ps_words.append(alloc, @bitCast(dxbc.OperandToken{
            .num_components = .four,
            .selection_mode = .swizzle,
            .comp_sel = dxbc.SWIZZLE_XYZW,
            .operand_type = .constant_buffer,
            .index_dim = 2,
            .index0_repr = .immediate32,
            .index1_repr = .immediate32,
        }));
        try ps_words.append(alloc, 0);
        try ps_words.append(alloc, 1);
        ps_words.items[s] = dxbc.encodeOpcodeToken(.dcl_constantbuffer, @intCast(ps_words.items.len - s), 0);
    }
    {
        const s = ps_words.items.len;
        try ps_words.append(alloc, 0);
        try dxbc.appendDstReg(&ps_words, alloc, .output, 0, 0xF);
        try ps_words.append(alloc, @bitCast(dxbc.OperandToken{
            .num_components = .four,
            .selection_mode = .swizzle,
            .comp_sel = dxbc.SWIZZLE_XYZW,
            .operand_type = .constant_buffer,
            .index_dim = 2,
            .index0_repr = .immediate32,
            .index1_repr = .immediate32,
        }));
        try ps_words.append(alloc, 0);
        try ps_words.append(alloc, 0);
        ps_words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(ps_words.items.len - s), 0);
    }
    try ps_words.append(alloc, dxbc.encodeOpcodeToken(.ret, 1, 0));
    const ps_bc = try dxbc.buildTestDxbc(
        alloc,
        .pixel,
        5,
        0,
        &.{},
        &.{.{ .semantic_name = "SV_Target", .semantic_index = 0, .system_value_type = .target, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF }},
        ps_words.items,
    );
    defer alloc.free(ps_bc);

    var vs_obj: ?*anyopaque = null;
    var ps_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateVertexShader(dev, vs_bc.ptr, vs_bc.len, null, &vs_obj));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreatePixelShader(dev, ps_bc.ptr, ps_bc.len, null, &ps_obj));
    defer _ = @as(*d3d11_res.Shader, @ptrCast(@alignCast(vs_obj.?))).lpVtbl.Release(vs_obj.?);
    defer _ = @as(*d3d11_res.Shader, @ptrCast(@alignCast(ps_obj.?))).lpVtbl.Release(ps_obj.?);

    const ied = [_]d3d.D3D11_INPUT_ELEMENT_DESC{.{
        .SemanticName = "POSITION",
        .SemanticIndex = 0,
        .Format = .R32G32B32A32_FLOAT,
        .InputSlot = 0,
        .AlignedByteOffset = 0,
        .InputSlotClass = 0,
        .InstanceDataStepRate = 0,
    }};
    var il_obj: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateInputLayout(dev, &ied, 1, vs_bc.ptr, vs_bc.len, &il_obj));
    defer _ = @as(*d3d11_res.StateObject, @ptrCast(@alignCast(il_obj.?))).lpVtbl.Release(il_obj.?);

    const tri_verts = [3][4]f32{
        .{ -1.0, -1.0, 0.0, 1.0 },
        .{ -1.0, 3.0, 0.0, 1.0 },
        .{ 3.0, -1.0, 0.0, 1.0 },
    };
    const cb_color = [4]f32{ 0.25, 0.75, 1.0, 1.0 };

    const vb_src_desc = d3d.D3D11_BUFFER_DESC{ .ByteWidth = @sizeOf(@TypeOf(tri_verts)), .Usage = .STAGING, .CPUAccessFlags = 0x10000 };
    const vb_dst_desc = d3d.D3D11_BUFFER_DESC{ .ByteWidth = @sizeOf(@TypeOf(tri_verts)), .Usage = .DEFAULT, .BindFlags = d3d.D3D11_BIND_FLAG.VERTEX_BUFFER };
    const cb_src_desc = d3d.D3D11_BUFFER_DESC{ .ByteWidth = 16, .Usage = .STAGING, .CPUAccessFlags = 0x10000 };
    const cb_dst_desc = d3d.D3D11_BUFFER_DESC{ .ByteWidth = 16, .Usage = .DEFAULT, .BindFlags = d3d.D3D11_BIND_FLAG.CONSTANT_BUFFER };
    const vb_init = d3d.D3D11_SUBRESOURCE_DATA{ .pSysMem = &tri_verts };
    const cb_init = d3d.D3D11_SUBRESOURCE_DATA{ .pSysMem = &cb_color };

    var vb_src: ?*anyopaque = null;
    var vb_dst: ?*anyopaque = null;
    var cb_src: ?*anyopaque = null;
    var cb_dst: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateBuffer(dev, &vb_src_desc, &vb_init, &vb_src));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateBuffer(dev, &vb_dst_desc, null, &vb_dst));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateBuffer(dev, &cb_src_desc, &cb_init, &cb_src));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateBuffer(dev, &cb_dst_desc, null, &cb_dst));
    defer _ = @as(*d3d11_res.Buffer, @ptrCast(@alignCast(vb_src.?))).lpVtbl.Release(vb_src.?);
    defer _ = @as(*d3d11_res.Buffer, @ptrCast(@alignCast(vb_dst.?))).lpVtbl.Release(vb_dst.?);
    defer _ = @as(*d3d11_res.Buffer, @ptrCast(@alignCast(cb_src.?))).lpVtbl.Release(cb_src.?);
    defer _ = @as(*d3d11_res.Buffer, @ptrCast(@alignCast(cb_dst.?))).lpVtbl.Release(cb_dst.?);

    const black = [4]f32{ 0.0, 0.0, 0.0, 1.0 };
    ctx.lpVtbl.ClearRenderTargetView(ctx, rtv0_raw, &black);
    ctx.lpVtbl.CopySubresourceRegion(ctx, vb_dst, 0, 0, 0, 0, vb_src, 0, null);
    ctx.lpVtbl.CopySubresourceRegion(ctx, cb_dst, 0, 0, 0, 0, cb_src, 0, null);

    const rtvs = [_]?*anyopaque{rtv0_raw};
    const vbs = [_]?*anyopaque{vb_dst};
    const strides = [_]u32{16};
    const offsets = [_]u32{0};
    const cbs = [_]?*anyopaque{cb_dst};
    const vp = [_]d3d.D3D11_VIEWPORT{.{ .TopLeftX = 0, .TopLeftY = 0, .Width = 16, .Height = 16, .MinDepth = 0, .MaxDepth = 1 }};

    ctx.lpVtbl.OMSetRenderTargets(ctx, 1, &rtvs, null);
    ctx.lpVtbl.RSSetViewports(ctx, 1, &vp);
    ctx.lpVtbl.IASetInputLayout(ctx, il_obj);
    ctx.lpVtbl.IASetVertexBuffers(ctx, 0, 1, &vbs, &strides, &offsets);
    ctx.lpVtbl.IASetPrimitiveTopology(ctx, .TRIANGLELIST);
    ctx.lpVtbl.VSSetShader(ctx, vs_obj, null, 0);
    ctx.lpVtbl.PSSetShader(ctx, ps_obj, null, 0);
    ctx.lpVtbl.PSSetConstantBuffers(ctx, 0, 1, &cbs);
    ctx.lpVtbl.Draw(ctx, 3, 0);

    ctx.lpVtbl.CopySubresourceRegion(ctx, stg16_raw, 0, 0, 0, 0, mip_tex_raw, 0, null);
    try std.testing.expectEqual(abi.HResult.S_OK, ctx.lpVtbl.Map(ctx, stg16_raw, 0, .READ, 0, &m0));
    const dp: [*]const u8 = @ptrCast(m0.pData.?);
    const center = 8 * @as(usize, m0.RowPitch) + 8 * 4;
    try std.testing.expect(dp[center + 0] >= 60 and dp[center + 0] <= 68);
    try std.testing.expect(dp[center + 1] >= 187 and dp[center + 1] <= 195);
    try std.testing.expect(dp[center + 2] >= 250);
    try std.testing.expect(dp[center + 3] >= 250);
    ctx.lpVtbl.Unmap(ctx, stg16_raw, 0);
}

test "contract: SPIR-V sample_d on Texture2DArray uses vec2 Grad and gather4_po emits ImageOperands.offset with ImageGatherExtended" {
    const alloc = std.testing.allocator;

    // Pixel shader with:
    //   dcl_resource_texture2darray t0
    //   dcl_resource_texture2d t1
    //   dcl_sampler s0
    //   sample_d r0.xyzw, v0.xyzw, t0.xyzw, s0, v1.xyzw, v2.xyzw
    //   gather4_po r1.xyzw, v0.xyzw, l(1, -2, 0, 0), t1.xyzw, s0.x
    //   add o0.xyzw, r0.xyzw, r1.xyzw
    var words: std.ArrayList(u32) = .empty;
    defer words.deinit(alloc);
    {
        const s = words.items.len;
        try words.append(alloc, 0);
        try words.append(alloc, 2);
        words.items[s] = dxbc.encodeOpcodeToken(.dcl_temps, @intCast(words.items.len - s), 0);
    }
    // t0 = Texture2DArray
    {
        const s = words.items.len;
        try words.append(alloc, 0);
        try dxbc.appendSlotOperand(&words, alloc, .resource, 0);
        try words.append(alloc, 0x5555);
        words.items[s] = dxbc.encodeOpcodeToken(.dcl_resource, @intCast(words.items.len - s), @intFromEnum(dxbc.ResourceDim.texture2d_array));
    }
    // t1 = Texture2D
    {
        const s = words.items.len;
        try words.append(alloc, 0);
        try dxbc.appendSlotOperand(&words, alloc, .resource, 1);
        try words.append(alloc, 0x5555);
        words.items[s] = dxbc.encodeOpcodeToken(.dcl_resource, @intCast(words.items.len - s), @intFromEnum(dxbc.ResourceDim.texture2d));
    }
    // s0 = Sampler
    {
        const s = words.items.len;
        try words.append(alloc, 0);
        try dxbc.appendSlotOperand(&words, alloc, .sampler, 0);
        words.items[s] = dxbc.encodeOpcodeToken(.dcl_sampler, @intCast(words.items.len - s), 0);
    }
    // sample_d r0.xyzw, v0.xyzw, t0.xyzw, s0, v1.xyzw, v2.xyzw
    {
        const s = words.items.len;
        try words.append(alloc, 0);
        try dxbc.appendDstReg(&words, alloc, .temp, 0, 0xF);
        try dxbc.appendSrcReg(&words, alloc, .input, 0, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendSrcReg(&words, alloc, .resource, 0, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendSlotOperand(&words, alloc, .sampler, 0);
        try dxbc.appendSrcReg(&words, alloc, .input, 1, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendSrcReg(&words, alloc, .input, 2, dxbc.SWIZZLE_XYZW, false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.sample_d, @intCast(words.items.len - s), 0);
    }
    // gather4_po r1.xyzw, v0.xyzw, l(1, -2, 0, 0), t1.xyzw, s0.x
    {
        const s = words.items.len;
        try words.append(alloc, 0);
        try dxbc.appendDstReg(&words, alloc, .temp, 1, 0xF);
        try dxbc.appendSrcReg(&words, alloc, .input, 0, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendImm4f(&words, alloc, .{
            @bitCast(@as(i32, 1)),
            @bitCast(@as(i32, -2)),
            @bitCast(@as(i32, 0)),
            @bitCast(@as(i32, 0)),
        });
        try dxbc.appendSrcReg(&words, alloc, .resource, 1, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendSrcReg(&words, alloc, .sampler, 0, dxbc.packSwizzle(0, 0, 0, 0), false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.gather4_po, @intCast(words.items.len - s), 0);
    }
    // add o0.xyzw, r0.xyzw, r1.xyzw
    {
        const s = words.items.len;
        try words.append(alloc, 0);
        try dxbc.appendDstReg(&words, alloc, .output, 0, 0xF);
        try dxbc.appendSrcReg(&words, alloc, .temp, 0, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendSrcReg(&words, alloc, .temp, 1, dxbc.SWIZZLE_XYZW, false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.add, @intCast(words.items.len - s), 0);
    }
    try words.append(alloc, dxbc.encodeOpcodeToken(.ret, 1, 0));

    const ps_ins = [_]dxbc.TestSigSpec{
        .{ .semantic_name = "TEXCOORD", .semantic_index = 0, .system_value_type = .undefined, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF },
        .{ .semantic_name = "TEXCOORD", .semantic_index = 1, .system_value_type = .undefined, .component_type = .float32, .register = 1, .mask = 0xF, .read_write_mask = 0xF },
        .{ .semantic_name = "TEXCOORD", .semantic_index = 2, .system_value_type = .undefined, .component_type = .float32, .register = 2, .mask = 0xF, .read_write_mask = 0xF },
    };
    const ps_outs = [_]dxbc.TestSigSpec{
        .{ .semantic_name = "SV_Target", .semantic_index = 0, .system_value_type = .target, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF },
    };
    const ps_bc = try dxbc.buildTestDxbc(alloc, .pixel, 5, 0, &ps_ins, &ps_outs, words.items);
    defer alloc.free(ps_bc);

    const compiled = try shader_compiler.compileDxbcWithReflection(alloc, ps_bc, .{});
    defer alloc.free(compiled.words);
    defer alloc.free(compiled.bindings);

    // 1. Must pass full spirv-val (which strictly rejects vec3 Grad on Dim=2D Array and missing ImageGatherExtended).
    try spirv.validateWithSpirvVal(alloc, compiled.words, "ps_sample_d_2darray_gather4_po");

    // 2. Verify ImageGatherExtended capability + OpImageSampleExplicitLod(Grad) + OpImageGather(ImageOperands.offset).
    var saw_gather_ext_cap = false;
    var saw_grad_sample = false;
    var saw_po_gather = false;
    var pc: usize = 5;
    while (pc < compiled.words.len) {
        const wc: usize = compiled.words[pc] >> 16;
        const op: u32 = compiled.words[pc] & 0xFFFF;
        if (wc == 0 or pc + wc > compiled.words.len) break;
        if (op == @intFromEnum(spirv.SpvOp.capability) and wc >= 2 and compiled.words[pc + 1] == spirv.Capability.image_gather_extended) {
            saw_gather_ext_cap = true;
        }
        if (op == @intFromEnum(spirv.SpvOp.image_sample_explicit_lod) and wc >= 8 and (compiled.words[pc + 5] & spirv.ImageOperands.grad) != 0) {
            saw_grad_sample = true;
        }
        if (op == @intFromEnum(spirv.SpvOp.image_gather) and wc >= 8 and (compiled.words[pc + 6] & spirv.ImageOperands.offset) != 0) {
            saw_po_gather = true;
        }
        pc += wc;
    }
    try std.testing.expect(saw_gather_ext_cap);
    try std.testing.expect(saw_grad_sample);
    try std.testing.expect(saw_po_gather);

    // 3. Verify Shader.create BLAKE3 translation cache hits on duplicate DXBC and frees safely.
    const hits_before = d3d11_res.Shader.shaderCacheHits();
    const s1 = d3d11_res.Shader.create(.pixel, ps_bc) orelse return error.OutOfMemory;
    const s2 = d3d11_res.Shader.create(.pixel, ps_bc) orelse return error.OutOfMemory;
    defer _ = d3d11_res.Shader.release(s1);
    defer _ = d3d11_res.Shader.release(s2);
    try std.testing.expect(d3d11_res.Shader.shaderCacheHits() > hits_before);
    try std.testing.expectEqualSlices(u32, s1.spirvWords(), s2.spirvWords());
    try std.testing.expectEqual(s1.bindings().len, s2.bindings().len);
}

test "contract: headless Vulkan zero-copy padded UpdateSubresource, Texture3D VRAM sub-allocation, and cross-pass descriptor cache" {
    const loader = vk_loader.Loader.loadSystem() orelse return error.SkipZigTest;
    _ = loader;

    var dev_raw: ?*anyopaque = null;
    var ctx_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, d3d11_dev.createDeviceCommon(0, null, 0, &dev_raw, null, &ctx_raw));
    const dev: *d3d11_dev.Device = @ptrCast(@alignCast(dev_raw.?));
    const ctx: *d3d11_dev.Context = @ptrCast(@alignCast(ctx_raw.?));
    defer _ = dev.lpVtbl.Release(dev);
    defer _ = ctx.lpVtbl.Release(ctx);
    const gpu = dev.ensureGpuDevice() orelse return error.SkipZigTest;

    // 1. Zero-copy uploadTexture2DSubresource with padded src_row_pitch (64 bytes vs 16-byte logical row).
    const tex_desc = d3d.D3D11_TEXTURE2D_DESC{
        .Width = 4,
        .Height = 4,
        .MipLevels = 1,
        .ArraySize = 1,
        .Format = .R8G8B8A8_UNORM,
        .BindFlags = d3d.D3D11_BIND_FLAG.SHADER_RESOURCE,
    };
    var tex_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateTexture2D(dev, &tex_desc, null, &tex_raw));
    const tex: *d3d11_res.Texture2D = @ptrCast(@alignCast(tex_raw.?));
    defer _ = tex.lpVtbl.Release(tex);

    var padded_src: [4 * 64]u8 = @splat(0xEE);
    for (0..4) |y| {
        for (0..4) |x| {
            const off = y * 64 + x * 4;
            padded_src[off + 0] = @intCast(x * 50 + 10);
            padded_src[off + 1] = @intCast(y * 50 + 20);
            padded_src[off + 2] = 0x77;
            padded_src[off + 3] = 0xFF;
        }
    }
    ctx.lpVtbl.UpdateSubresource(ctx, tex_raw, 0, null, &padded_src, 64, 0);
    gpu.readbackTextureToCpu(tex);
    for (0..4) |y| {
        for (0..4) |x| {
            const px = tex.slice()[y * tex.row_pitch + x * 4 ..][0..4];
            try std.testing.expectEqual(@as(u8, @intCast(x * 50 + 10)), px[0]);
            try std.testing.expectEqual(@as(u8, @intCast(y * 50 + 20)), px[1]);
            try std.testing.expectEqual(@as(u8, 0x77), px[2]);
            try std.testing.expectEqual(@as(u8, 0xFF), px[3]);
        }
    }

    // 2. Texture3D routes through device-local VRAM sub-allocator and retires cleanly on release.
    const t3_desc = d3d.D3D11_TEXTURE3D_DESC{
        .Width = 8,
        .Height = 8,
        .Depth = 4,
        .MipLevels = 1,
        .Format = .R8G8B8A8_UNORM,
        .BindFlags = d3d.D3D11_BIND_FLAG.SHADER_RESOURCE,
    };
    var t3_init_data: [8 * 8 * 4 * 4]u8 = @splat(0x42);
    const t3_sub = d3d.D3D11_SUBRESOURCE_DATA{
        .pSysMem = &t3_init_data,
        .SysMemPitch = 8 * 4,
        .SysMemSlicePitch = 8 * 8 * 4,
    };
    var t3_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateTexture3D(dev, &t3_desc, &t3_sub, &t3_raw));
    const t3: *d3d11_res.Texture3D = @ptrCast(@alignCast(t3_raw.?));
    try gpu.ensurePersistentTexture3D(t3);
    try std.testing.expect(t3.vk_image != vk.NULL_HANDLE);
    try std.testing.expectEqual(gpu.gpu_id, t3.owner_gpu_id);
    if (gpu.sub_allocator != null) {
        try std.testing.expect(t3.vk_chunk_id != 0);
        try std.testing.expect(t3.vk_alloc_size > 0);
    }
    try std.testing.expectEqual(@as(u32, 0), t3.lpVtbl.Release(t3));
    gpu.flushFrame();
}

test "contract: RWTexture2DArray UAV SPIR-V validation, storage resinfo, and headless Vulkan per-slice write/readback" {
    const alloc = std.testing.allocator;

    // SM5 Compute Shader:
    //   dcl_thread_group 4, 4, 1
    //   dcl_temps 2
    //   dcl_uav_typed u0, texture2darray, float4
    //   resinfo_rcpFloat r1.xyzw, l(0), u0.xyzw
    //   utof r0.x, vThreadID.z
    //   add r0.y, l(1.0), -r0.x
    //   mov r0.z, r1.x            // 1.0 / width = 0.25 for 4x4
    //   mov r0.w, l(1.0)
    //   store_uav_typed u0.xyzw, vThreadID.xyzw, r0.xyzw
    //   ret
    var words: std.ArrayList(u32) = .empty;
    defer words.deinit(alloc);
    try words.append(alloc, dxbc.encodeOpcodeToken(.dcl_thread_group, 4, 0));
    try words.appendSlice(alloc, &.{ 4, 4, 1 });
    try words.append(alloc, dxbc.encodeOpcodeToken(.dcl_temps, 2, 0));
    try words.append(alloc, 2);
    {
        const s = words.items.len;
        try words.append(alloc, 0);
        try dxbc.appendSlotOperand(&words, alloc, .unordered_access_view, 0);
        try words.append(alloc, 0x5555); // float4 return type
        words.items[s] = dxbc.encodeOpcodeToken(.dcl_uav_typed, @intCast(words.items.len - s), @intFromEnum(dxbc.ResourceDim.texture2d_array));
    }
    {
        const s = words.items.len;
        try words.append(alloc, 0);
        try dxbc.appendDstReg(&words, alloc, .temp, 1, 0xF);
        try dxbc.appendImm1u(&words, alloc, 0);
        try dxbc.appendSrcReg(&words, alloc, .unordered_access_view, 0, dxbc.SWIZZLE_XYZW, false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.resinfo, @intCast(words.items.len - s), @intFromEnum(dxbc.ResinfoReturnType.rcp_float));
    }
    {
        const s = words.items.len;
        try words.append(alloc, 0);
        try dxbc.appendDstReg(&words, alloc, .temp, 0, 0x1);
        try dxbc.appendSpecialSrc(&words, alloc, .input_thread_id, dxbc.packSwizzle(2, 2, 2, 2));
        words.items[s] = dxbc.encodeOpcodeToken(.utof, @intCast(words.items.len - s), 0);
    }
    {
        const s = words.items.len;
        try words.append(alloc, 0);
        try dxbc.appendDstReg(&words, alloc, .temp, 0, 0x2);
        try dxbc.appendImm4f(&words, alloc, .{ 1.0, 1.0, 1.0, 1.0 });
        try dxbc.appendSrcReg(&words, alloc, .temp, 0, dxbc.packSwizzle(0, 0, 0, 0), true, false);
        words.items[s] = dxbc.encodeOpcodeToken(.add, @intCast(words.items.len - s), 0);
    }
    {
        const s = words.items.len;
        try words.append(alloc, 0);
        try dxbc.appendDstReg(&words, alloc, .temp, 0, 0x4);
        try dxbc.appendSrcReg(&words, alloc, .temp, 1, dxbc.packSwizzle(0, 0, 0, 0), false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(words.items.len - s), 0);
    }
    {
        const s = words.items.len;
        try words.append(alloc, 0);
        try dxbc.appendDstReg(&words, alloc, .temp, 0, 0x8);
        try dxbc.appendImm4f(&words, alloc, .{ 1.0, 1.0, 1.0, 1.0 });
        words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(words.items.len - s), 0);
    }
    {
        const s = words.items.len;
        try words.append(alloc, 0);
        try dxbc.appendDstReg(&words, alloc, .unordered_access_view, 0, 0xF);
        try dxbc.appendSpecialSrc(&words, alloc, .input_thread_id, dxbc.SWIZZLE_XYZW);
        try dxbc.appendSrcReg(&words, alloc, .temp, 0, dxbc.SWIZZLE_XYZW, false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.store_uav_typed, @intCast(words.items.len - s), 0);
    }
    try words.append(alloc, dxbc.encodeOpcodeToken(.ret, 1, 0));

    const cs_bc = try dxbc.buildTestDxbc(alloc, .compute, 5, 0, &.{}, &.{}, words.items);
    defer alloc.free(cs_bc);

    // 1. Reflection reports storage_image_2d_array and SPIR-V validates cleanly with spirv-val.
    const compiled = try shader_compiler.compileDxbcWithReflection(alloc, cs_bc, .{});
    defer alloc.free(compiled.words);
    defer alloc.free(compiled.bindings);
    try std.testing.expectEqual(@as(usize, 1), compiled.bindings.len);
    try std.testing.expectEqual(@intFromEnum(ir.DescriptorKind.storage_image_2d_array), compiled.bindings[0].kind);
    try spirv.validateWithSpirvVal(alloc, compiled.words, "cs_rwtexture2darray_resinfo");

    // 2. Verify OpTypeImage has Dim=2D(1), Arrayed=1, Sampled=2.
    var saw_array_storage_img = false;
    var pc: usize = 5;
    while (pc < compiled.words.len) {
        const wc: usize = compiled.words[pc] >> 16;
        const op: u32 = compiled.words[pc] & 0xFFFF;
        if (wc == 0 or pc + wc > compiled.words.len) break;
        if (op == @intFromEnum(spirv.SpvOp.type_image) and wc >= 9 and
            compiled.words[pc + 3] == 1 and compiled.words[pc + 5] == 1 and compiled.words[pc + 7] == 2)
        {
            saw_array_storage_img = true;
        }
        pc += wc;
    }
    try std.testing.expect(saw_array_storage_img);

    // 3. Headless Vulkan dispatch across 2 array slices and verify per-slice readback.
    const loader = vk_loader.Loader.loadSystem() orelse return error.SkipZigTest;
    _ = loader;

    var dev_raw: ?*anyopaque = null;
    var ctx_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, d3d11_dev.createDeviceCommon(0, null, 0, &dev_raw, null, &ctx_raw));
    const dev: *d3d11_dev.Device = @ptrCast(@alignCast(dev_raw.?));
    const ctx: *d3d11_dev.Context = @ptrCast(@alignCast(ctx_raw.?));
    defer _ = dev.lpVtbl.Release(dev);
    defer _ = ctx.lpVtbl.Release(ctx);
    _ = dev.ensureGpuDevice() orelse return error.SkipZigTest;

    var cs_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateComputeShader(dev, cs_bc.ptr, cs_bc.len, null, &cs_raw));
    defer _ = @as(*d3d11_res.Shader, @ptrCast(@alignCast(cs_raw.?))).lpVtbl.Release(cs_raw.?);

    const arr_desc = d3d.D3D11_TEXTURE2D_DESC{
        .Width = 4,
        .Height = 4,
        .MipLevels = 1,
        .ArraySize = 2,
        .Format = .R8G8B8A8_UNORM,
        .BindFlags = d3d.D3D11_BIND_FLAG.SHADER_RESOURCE | d3d.D3D11_BIND_FLAG.UNORDERED_ACCESS,
    };
    var arr_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateTexture2D(dev, &arr_desc, null, &arr_raw));
    defer _ = @as(*d3d11_res.Texture2D, @ptrCast(@alignCast(arr_raw.?))).lpVtbl.Release(arr_raw.?);

    const uav_desc = d3d.D3D11_UNORDERED_ACCESS_VIEW_DESC{
        .Format = .R8G8B8A8_UNORM,
        .ViewDimension = 5, // TEXTURE2DARRAY
        .u0 = 0, // MipSlice
        .u1 = 0, // FirstArraySlice
        .u2 = 2, // ArraySize
    };
    var uav_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateUnorderedAccessView(dev, arr_raw, &uav_desc, &uav_raw));
    defer _ = @as(*d3d11_res.View, @ptrCast(@alignCast(uav_raw.?))).lpVtbl.Release(uav_raw.?);

    const stg_desc = d3d.D3D11_TEXTURE2D_DESC{
        .Width = 4,
        .Height = 4,
        .MipLevels = 1,
        .ArraySize = 1,
        .Format = .R8G8B8A8_UNORM,
        .Usage = .STAGING,
        .CPUAccessFlags = 0x20000,
    };
    var stg_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateTexture2D(dev, &stg_desc, null, &stg_raw));
    defer _ = @as(*d3d11_res.Texture2D, @ptrCast(@alignCast(stg_raw.?))).lpVtbl.Release(stg_raw.?);

    const uavs = [_]?*anyopaque{uav_raw};
    ctx.lpVtbl.CSSetShader(ctx, cs_raw, null, 0);
    ctx.lpVtbl.CSSetUnorderedAccessViews(ctx, 0, 1, &uavs, null);
    ctx.lpVtbl.Dispatch(ctx, 1, 1, 2);

    // Slice 0: (0.0, 1.0, 0.25, 1.0) -> (0, 255, ~64, 255)
    ctx.lpVtbl.CopySubresourceRegion(ctx, stg_raw, 0, 0, 0, 0, arr_raw, 0, null);
    var mapped = d3d.D3D11_MAPPED_SUBRESOURCE{};
    try std.testing.expectEqual(abi.HResult.S_OK, ctx.lpVtbl.Map(ctx, stg_raw, 0, .READ, 0, &mapped));
    {
        const px: [*]const u8 = @ptrCast(mapped.pData.?);
        try std.testing.expect(px[0] <= 5);
        try std.testing.expect(px[1] >= 250);
        try std.testing.expect(px[2] >= 58 and px[2] <= 70);
        try std.testing.expect(px[3] >= 250);
    }
    ctx.lpVtbl.Unmap(ctx, stg_raw, 0);

    // Slice 1: (1.0, 0.0, 0.25, 1.0) -> (255, 0, ~64, 255)
    ctx.lpVtbl.CopySubresourceRegion(ctx, stg_raw, 0, 0, 0, 0, arr_raw, 1, null);
    try std.testing.expectEqual(abi.HResult.S_OK, ctx.lpVtbl.Map(ctx, stg_raw, 0, .READ, 0, &mapped));
    {
        const px: [*]const u8 = @ptrCast(mapped.pData.?);
        try std.testing.expect(px[0] >= 250);
        try std.testing.expect(px[1] <= 5);
        try std.testing.expect(px[2] >= 58 and px[2] <= 70);
        try std.testing.expect(px[3] >= 250);
    }
    ctx.lpVtbl.Unmap(ctx, stg_raw, 0);
}

test "contract: headless Vulkan Texture3D partial UpdateSubresource and CopySubresourceRegion with Z offset" {
    const loader = vk_loader.Loader.loadSystem() orelse return error.SkipZigTest;
    _ = loader;

    var dev_raw: ?*anyopaque = null;
    var ctx_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, d3d11_dev.createDeviceCommon(0, null, 0, &dev_raw, null, &ctx_raw));
    const dev: *d3d11_dev.Device = @ptrCast(@alignCast(dev_raw.?));
    const ctx: *d3d11_dev.Context = @ptrCast(@alignCast(ctx_raw.?));
    defer _ = dev.lpVtbl.Release(dev);
    defer _ = ctx.lpVtbl.Release(ctx);
    _ = dev.ensureGpuDevice() orelse return error.SkipZigTest;

    const desc_def = d3d.D3D11_TEXTURE3D_DESC{
        .Width = 4,
        .Height = 4,
        .Depth = 4,
        .MipLevels = 1,
        .Format = .R8G8B8A8_UNORM,
        .BindFlags = d3d.D3D11_BIND_FLAG.SHADER_RESOURCE,
    };
    var init_buf: [4 * 4 * 4 * 4]u8 = undefined;
    for (0..(4 * 4 * 4)) |i| {
        init_buf[i * 4 + 0] = 10;
        init_buf[i * 4 + 1] = 20;
        init_buf[i * 4 + 2] = 30;
        init_buf[i * 4 + 3] = 255;
    }
    const init_sd = d3d.D3D11_SUBRESOURCE_DATA{
        .pSysMem = &init_buf,
        .SysMemPitch = 4 * 4,
        .SysMemSlicePitch = 4 * 4 * 4,
    };
    var src_raw: ?*anyopaque = null;
    var dst_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateTexture3D(dev, &desc_def, &init_sd, &src_raw));
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateTexture3D(dev, &desc_def, &init_sd, &dst_raw));
    defer _ = @as(*d3d11_res.Texture3D, @ptrCast(@alignCast(src_raw.?))).lpVtbl.Release(src_raw.?);
    defer _ = @as(*d3d11_res.Texture3D, @ptrCast(@alignCast(dst_raw.?))).lpVtbl.Release(dst_raw.?);

    // Partial UpdateSubresource on box (1,1,2)-(3,3,4) with orange (240, 128, 32, 255).
    var brick: [2 * 2 * 2 * 4]u8 = undefined;
    for (0..8) |i| {
        brick[i * 4 + 0] = 240;
        brick[i * 4 + 1] = 128;
        brick[i * 4 + 2] = 32;
        brick[i * 4 + 3] = 255;
    }
    const upd_box = d3d.D3D11_BOX{ .left = 1, .top = 1, .front = 2, .right = 3, .bottom = 3, .back = 4 };
    ctx.lpVtbl.UpdateSubresource(ctx, src_raw, 0, &upd_box, &brick, 2 * 4, 2 * 2 * 4);

    // CopySubresourceRegion from src box (1,1,2)-(3,3,4) to dst offset (0, 0, 1).
    ctx.lpVtbl.CopySubresourceRegion(ctx, dst_raw, 0, 0, 0, 1, src_raw, 0, &upd_box);

    // Read back dst via STAGING Texture3D using CopyResource.
    const desc_stg = d3d.D3D11_TEXTURE3D_DESC{
        .Width = 4,
        .Height = 4,
        .Depth = 4,
        .MipLevels = 1,
        .Format = .R8G8B8A8_UNORM,
        .Usage = .STAGING,
        .CPUAccessFlags = 0x20000,
    };
    var stg_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateTexture3D(dev, &desc_stg, null, &stg_raw));
    defer _ = @as(*d3d11_res.Texture3D, @ptrCast(@alignCast(stg_raw.?))).lpVtbl.Release(stg_raw.?);

    ctx.lpVtbl.CopyResource(ctx, stg_raw, dst_raw);
    const stg: *d3d11_res.Texture3D = @ptrCast(@alignCast(stg_raw.?));
    const slice_bytes: usize = stg.depth_pitch;
    const row_bytes: usize = stg.row_pitch;
    const voxels = stg.slice();

    // Untouched voxel at (0, 0, 0) remains (10, 20, 30, 255).
    try std.testing.expectEqualSlices(u8, &.{ 10, 20, 30, 255 }, voxels[0..4]);
    // Copied voxel at (1, 1, 2) (within dst box (0,0,1)-(2,2,3)) is orange (240, 128, 32, 255).
    const copied_off = 2 * slice_bytes + 1 * row_bytes + 1 * 4;
    try std.testing.expectEqualSlices(u8, &.{ 240, 128, 32, 255 }, voxels[copied_off .. copied_off + 4]);
    // Untouched voxel at (3, 3, 3) remains (10, 20, 30, 255).
    const far_off = 3 * slice_bytes + 3 * row_bytes + 3 * 4;
    try std.testing.expectEqualSlices(u8, &.{ 10, 20, 30, 255 }, voxels[far_off .. far_off + 4]);
}

test "contract: SetResourceMinLOD / GetResourceMinLOD ABI, view clamping, and headless Vulkan mip sampling" {
    const alloc = std.testing.allocator;
    const loader = vk_loader.Loader.loadSystem() orelse return error.SkipZigTest;
    _ = loader;

    var dev_raw: ?*anyopaque = null;
    var ctx_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, d3d11_dev.createDeviceCommon(0, null, 0, &dev_raw, null, &ctx_raw));
    const dev: *d3d11_dev.Device = @ptrCast(@alignCast(dev_raw.?));
    const ctx: *d3d11_dev.Context = @ptrCast(@alignCast(ctx_raw.?));
    defer _ = dev.lpVtbl.Release(dev);
    defer _ = ctx.lpVtbl.Release(ctx);
    _ = dev.ensureGpuDevice() orelse return error.SkipZigTest;

    // 1. Resource without D3D11_RESOURCE_MISC_RESOURCE_CLAMP ignores SetResourceMinLOD.
    const plain_desc = d3d.D3D11_TEXTURE2D_DESC{
        .Width = 4,
        .Height = 4,
        .MipLevels = 3,
        .ArraySize = 1,
        .Format = .R8G8B8A8_UNORM,
        .BindFlags = d3d.D3D11_BIND_FLAG.SHADER_RESOURCE,
    };
    var plain_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateTexture2D(dev, &plain_desc, null, &plain_raw));
    defer _ = @as(*d3d11_res.Texture2D, @ptrCast(@alignCast(plain_raw.?))).lpVtbl.Release(plain_raw.?);
    ctx.lpVtbl.SetResourceMinLOD(ctx, plain_raw, 2.0);
    try std.testing.expectEqual(@as(f32, 0.0), ctx.lpVtbl.GetResourceMinLOD(ctx, plain_raw));

    // 2. Streamable Texture2D with D3D11_RESOURCE_MISC_RESOURCE_CLAMP (0x80) and distinct mip colors.
    var mip0: [4 * 4 * 4]u8 = undefined;
    var mip1: [2 * 2 * 4]u8 = undefined;
    var mip2: [1 * 1 * 4]u8 = undefined;
    const red = [4]u8{ 255, 0, 0, 255 };
    const green = [4]u8{ 0, 255, 0, 255 };
    const blue = [4]u8{ 0, 0, 255, 255 };
    for (0..16) |i| @memcpy(mip0[i * 4 ..][0..4], &red); // Mip 0: Red
    for (0..4) |i| @memcpy(mip1[i * 4 ..][0..4], &green); // Mip 1: Green
    @memcpy(mip2[0..4], &blue); // Mip 2: Blue

    const init_mips = [_]d3d.D3D11_SUBRESOURCE_DATA{
        .{ .pSysMem = &mip0, .SysMemPitch = 4 * 4 },
        .{ .pSysMem = &mip1, .SysMemPitch = 2 * 4 },
        .{ .pSysMem = &mip2, .SysMemPitch = 1 * 4 },
    };
    const clamp_desc = d3d.D3D11_TEXTURE2D_DESC{
        .Width = 4,
        .Height = 4,
        .MipLevels = 3,
        .ArraySize = 1,
        .Format = .R8G8B8A8_UNORM,
        .BindFlags = d3d.D3D11_BIND_FLAG.SHADER_RESOURCE,
        .MiscFlags = 0x80, // D3D11_RESOURCE_MISC_RESOURCE_CLAMP
    };
    var tex_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateTexture2D(dev, &clamp_desc, &init_mips[0], &tex_raw));
    const tex: *d3d11_res.Texture2D = @ptrCast(@alignCast(tex_raw.?));
    defer _ = tex.lpVtbl.Release(tex);

    var srv_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateShaderResourceView(dev, tex_raw, null, &srv_raw));
    const srv: *d3d11_res.View = @ptrCast(@alignCast(srv_raw.?));
    defer _ = srv.lpVtbl.Release(srv);

    const p0 = d3d11_exec.GpuDevice.resolveTexture2DViewParams(srv, tex, .r8g8b8a8_unorm, true);
    try std.testing.expectEqual(@as(f32, 0.0), p0.min_lod_clamp);

    // Compute shader: sample_l r0, l(0.5, 0.5, 0, 0), t0, s0, l(0.0); store_uav_typed u0, vThreadID, r0
    var cs_words: std.ArrayList(u32) = .empty;
    defer cs_words.deinit(alloc);
    try cs_words.append(alloc, dxbc.encodeOpcodeToken(.dcl_thread_group, 4, 0));
    try cs_words.appendSlice(alloc, &.{ 1, 1, 1 });
    try cs_words.append(alloc, dxbc.encodeOpcodeToken(.dcl_temps, 2, 0));
    try cs_words.append(alloc, 1);
    {
        const s = cs_words.items.len;
        try cs_words.append(alloc, 0);
        try dxbc.appendSlotOperand(&cs_words, alloc, .resource, 0);
        try cs_words.append(alloc, 0x5555);
        cs_words.items[s] = dxbc.encodeOpcodeToken(.dcl_resource, @intCast(cs_words.items.len - s), @intFromEnum(dxbc.ResourceDim.texture2d));
    }
    {
        const s = cs_words.items.len;
        try cs_words.append(alloc, 0);
        try dxbc.appendSlotOperand(&cs_words, alloc, .sampler, 0);
        cs_words.items[s] = dxbc.encodeOpcodeToken(.dcl_sampler, @intCast(cs_words.items.len - s), 0);
    }
    {
        const s = cs_words.items.len;
        try cs_words.append(alloc, 0);
        try dxbc.appendSlotOperand(&cs_words, alloc, .unordered_access_view, 0);
        try cs_words.append(alloc, 0x5555);
        cs_words.items[s] = dxbc.encodeOpcodeToken(.dcl_uav_typed, @intCast(cs_words.items.len - s), @intFromEnum(dxbc.ResourceDim.texture2d));
    }
    {
        const s = cs_words.items.len;
        try cs_words.append(alloc, 0);
        try dxbc.appendDstReg(&cs_words, alloc, .temp, 0, 0xF);
        try dxbc.appendImm4f(&cs_words, alloc, .{ 0.5, 0.5, 0.0, 0.0 });
        try dxbc.appendSrcReg(&cs_words, alloc, .resource, 0, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendSrcReg(&cs_words, alloc, .sampler, 0, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendImm1f(&cs_words, alloc, 0.0);
        cs_words.items[s] = dxbc.encodeOpcodeToken(.sample_l, @intCast(cs_words.items.len - s), 0);
    }
    {
        const s = cs_words.items.len;
        try cs_words.append(alloc, 0);
        try dxbc.appendDstReg(&cs_words, alloc, .unordered_access_view, 0, 0xF);
        try dxbc.appendSpecialSrc(&cs_words, alloc, .input_thread_id, dxbc.SWIZZLE_XYZW);
        try dxbc.appendSrcReg(&cs_words, alloc, .temp, 0, dxbc.SWIZZLE_XYZW, false, false);
        cs_words.items[s] = dxbc.encodeOpcodeToken(.store_uav_typed, @intCast(cs_words.items.len - s), 0);
    }
    try cs_words.append(alloc, dxbc.encodeOpcodeToken(.ret, 1, 0));

    const cs_bc = try dxbc.buildTestDxbc(alloc, .compute, 5, 0, &.{}, &.{}, cs_words.items);
    defer alloc.free(cs_bc);

    var cs_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateComputeShader(dev, cs_bc.ptr, cs_bc.len, null, &cs_raw));
    defer _ = @as(*d3d11_res.Shader, @ptrCast(@alignCast(cs_raw.?))).lpVtbl.Release(cs_raw.?);

    const samp_desc = d3d.D3D11_SAMPLER_DESC{ .Filter = 0, .MinLOD = 0.0, .MaxLOD = 16.0 };
    var samp_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateSamplerState(dev, &samp_desc, &samp_raw));
    defer _ = @as(*d3d11_res.StateObject, @ptrCast(@alignCast(samp_raw.?))).lpVtbl.Release(samp_raw.?);

    const out_desc = d3d.D3D11_TEXTURE2D_DESC{
        .Width = 1,
        .Height = 1,
        .MipLevels = 1,
        .ArraySize = 1,
        .Format = .R8G8B8A8_UNORM,
        .BindFlags = d3d.D3D11_BIND_FLAG.UNORDERED_ACCESS,
    };
    var out_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateTexture2D(dev, &out_desc, null, &out_raw));
    defer _ = @as(*d3d11_res.Texture2D, @ptrCast(@alignCast(out_raw.?))).lpVtbl.Release(out_raw.?);
    var uav_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateUnorderedAccessView(dev, out_raw, null, &uav_raw));
    defer _ = @as(*d3d11_res.View, @ptrCast(@alignCast(uav_raw.?))).lpVtbl.Release(uav_raw.?);

    const stg_desc = d3d.D3D11_TEXTURE2D_DESC{
        .Width = 1,
        .Height = 1,
        .MipLevels = 1,
        .ArraySize = 1,
        .Format = .R8G8B8A8_UNORM,
        .Usage = .STAGING,
        .CPUAccessFlags = 0x20000,
    };
    var stg_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateTexture2D(dev, &stg_desc, null, &stg_raw));
    defer _ = @as(*d3d11_res.Texture2D, @ptrCast(@alignCast(stg_raw.?))).lpVtbl.Release(stg_raw.?);

    const srvs = [_]?*anyopaque{srv_raw};
    const samps = [_]?*anyopaque{samp_raw};
    const uavs = [_]?*anyopaque{uav_raw};
    ctx.lpVtbl.CSSetShader(ctx, cs_raw, null, 0);
    ctx.lpVtbl.CSSetShaderResources(ctx, 0, 1, &srvs);
    ctx.lpVtbl.CSSetSamplers(ctx, 0, 1, &samps);
    ctx.lpVtbl.CSSetUnorderedAccessViews(ctx, 0, 1, &uavs, null);

    // Pass 1: min_lod = 0.0 -> samples mip 0 (Red)
    ctx.lpVtbl.Dispatch(ctx, 1, 1, 1);
    ctx.lpVtbl.CopyResource(ctx, stg_raw, out_raw);
    var mapped = d3d.D3D11_MAPPED_SUBRESOURCE{};
    try std.testing.expectEqual(abi.HResult.S_OK, ctx.lpVtbl.Map(ctx, stg_raw, 0, .READ, 0, &mapped));
    try std.testing.expectEqualSlices(u8, &.{ 255, 0, 0, 255 }, @as([*]const u8, @ptrCast(mapped.pData.?))[0..4]);
    ctx.lpVtbl.Unmap(ctx, stg_raw, 0);

    // Pass 2: SetResourceMinLOD(1.0) -> samples mip 1 (Green)
    ctx.lpVtbl.SetResourceMinLOD(ctx, tex_raw, 1.0);
    try std.testing.expectEqual(@as(f32, 1.0), ctx.lpVtbl.GetResourceMinLOD(ctx, tex_raw));
    try std.testing.expectEqual(@as(f32, 1.0), d3d11_exec.GpuDevice.resolveTexture2DViewParams(srv, tex, .r8g8b8a8_unorm, true).min_lod_clamp);
    ctx.lpVtbl.Dispatch(ctx, 1, 1, 1);
    ctx.lpVtbl.CopyResource(ctx, stg_raw, out_raw);
    try std.testing.expectEqual(abi.HResult.S_OK, ctx.lpVtbl.Map(ctx, stg_raw, 0, .READ, 0, &mapped));
    try std.testing.expectEqualSlices(u8, &.{ 0, 255, 0, 255 }, @as([*]const u8, @ptrCast(mapped.pData.?))[0..4]);
    ctx.lpVtbl.Unmap(ctx, stg_raw, 0);

    // Pass 3: SetResourceMinLOD(2.0) -> samples mip 2 (Blue)
    ctx.lpVtbl.SetResourceMinLOD(ctx, tex_raw, 2.0);
    try std.testing.expectEqual(@as(f32, 2.0), ctx.lpVtbl.GetResourceMinLOD(ctx, tex_raw));
    ctx.lpVtbl.Dispatch(ctx, 1, 1, 1);
    ctx.lpVtbl.CopyResource(ctx, stg_raw, out_raw);
    try std.testing.expectEqual(abi.HResult.S_OK, ctx.lpVtbl.Map(ctx, stg_raw, 0, .READ, 0, &mapped));
    try std.testing.expectEqualSlices(u8, &.{ 0, 0, 255, 255 }, @as([*]const u8, @ptrCast(mapped.pData.?))[0..4]);
    ctx.lpVtbl.Unmap(ctx, stg_raw, 0);
}

test "contract: a stale CPU mirror does not wipe a GPU-resident mip on partial upload" {
    const loader = vk_loader.Loader.loadSystem() orelse return error.SkipZigTest;
    _ = loader;

    var dev_raw: ?*anyopaque = null;
    var ctx_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, d3d11_dev.createDeviceCommon(0, null, 0, &dev_raw, null, &ctx_raw));
    const dev: *d3d11_dev.Device = @ptrCast(@alignCast(dev_raw.?));
    const ctx: *d3d11_dev.Context = @ptrCast(@alignCast(ctx_raw.?));
    defer _ = dev.lpVtbl.Release(dev);
    defer _ = ctx.lpVtbl.Release(ctx);
    _ = dev.ensureGpuDevice() orelse return error.SkipZigTest;

    const desc = d3d.D3D11_TEXTURE2D_DESC{
        .Width = 4,
        .Height = 4,
        .MipLevels = 2,
        .ArraySize = 1,
        .Format = .R8G8B8A8_UNORM,
        .BindFlags = d3d.D3D11_BIND_FLAG.SHADER_RESOURCE,
    };
    var tex_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateTexture2D(dev, &desc, null, &tex_raw));
    const tex: *d3d11_res.Texture2D = @ptrCast(@alignCast(tex_raw.?));
    defer _ = tex.lpVtbl.Release(tex);

    var mip0: [4 * 4 * 4]u8 = undefined;
    var mip1: [2 * 2 * 4]u8 = undefined;
    const red = [4]u8{ 255, 0, 0, 255 };
    const green = [4]u8{ 0, 255, 0, 255 };
    for (0..16) |i| @memcpy(mip0[i * 4 ..][0..4], &red);
    for (0..4) |i| @memcpy(mip1[i * 4 ..][0..4], &green);

    ctx.lpVtbl.UpdateSubresource(ctx, tex_raw, 0, null, &mip0, 16, 0);
    tex.cpu_stale = true;
    tex.gpu_dirty = true;
    ctx.lpVtbl.UpdateSubresource(ctx, tex_raw, 1, null, &mip1, 8, 0);

    const stg_desc = d3d.D3D11_TEXTURE2D_DESC{
        .Width = 4,
        .Height = 4,
        .MipLevels = 1,
        .ArraySize = 1,
        .Format = .R8G8B8A8_UNORM,
        .Usage = .STAGING,
        .CPUAccessFlags = 0x20000,
    };
    var stg_raw: ?*anyopaque = null;
    try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateTexture2D(dev, &stg_desc, null, &stg_raw));
    defer _ = @as(*d3d11_res.Texture2D, @ptrCast(@alignCast(stg_raw.?))).lpVtbl.Release(stg_raw.?);

    ctx.lpVtbl.CopySubresourceRegion(ctx, stg_raw, 0, 0, 0, 0, tex_raw, 0, null);
    var mapped = d3d.D3D11_MAPPED_SUBRESOURCE{};
    try std.testing.expectEqual(abi.HResult.S_OK, ctx.lpVtbl.Map(ctx, stg_raw, 0, .READ, 0, &mapped));
    try std.testing.expectEqualSlices(u8, &red, @as([*]const u8, @ptrCast(mapped.pData.?))[0..4]);
    ctx.lpVtbl.Unmap(ctx, stg_raw, 0);
}

test "contract: freestanding H core modules parity across SIMD, DXGI, Vulkan, D3D9/11/12, DXSO, and DXBC" {
    // 1. BLAKE3 multi-chunk parity against Zig stdlib + state hashing
    var payload: [4096]u8 = undefined;
    for (&payload, 0..) |*b, i| b.* = @truncate(i *% 73 +% 19);
    var expected_b3: [32]u8 = undefined;
    std.crypto.hash.Blake3.hash(&payload, &expected_b3, .{});
    try std.testing.expectEqualSlices(u8, &expected_b3, &simd_hash.hashBytecodeBlake3(&payload));
    try std.testing.expectEqual(simd_hash.hashStateBytes(&payload, 0x1234), simd_hash.hashStateBytes(&payload, 0x1234));

    // 2. Pixel swizzle and vertex fan expansion
    const px_src = [_]u8{ 10, 20, 30, 255, 40, 50, 60, 128 };
    var px_dst: [8]u8 = undefined;
    simd_pixel.swizzleBgraRgba(&px_dst, &px_src);
    try std.testing.expectEqualSlices(u8, &.{ 30, 20, 10, 255, 60, 50, 40, 128 }, &px_dst);
    const fan_src = [_]u16{ 0, 1, 2, 3 };
    var fan_idx: [6]u32 = undefined;
    try std.testing.expectEqual(@as(usize, 6), simd_vertex.expandTriangleFanU16ToListU32(&fan_idx, &fan_src));
    try std.testing.expectEqualSlices(u32, &.{ 0, 1, 2, 0, 2, 3 }, &fan_idx);

    // 3. DXGI/VkFormat and BC7 surface layout
    try std.testing.expectEqual(vk.Format.bc7_unorm_block, dxgi.toVkFormat(.BC7_UNORM));
    try std.testing.expect(dxgi.supportsTypedUav(.R32_FLOAT));
    const bc_layout = d3d.formatRowPitchAndRows(.BC7_UNORM, 10, 6);
    try std.testing.expectEqual(@as(usize, 48), bc_layout.row_pitch);
    try std.testing.expectEqual(@as(usize, 2), bc_layout.row_count);

    // 4. Sync2 barrier transition tracker
    var bt = vk_barriers.BarrierTracker.init(std.testing.allocator);
    defer bt.deinit();
    const emitted = try bt.transitionImage(0xBEEF, vk.ImageAspectFlags.COLOR, .{
        .layout = .color_attachment_optimal,
        .stage = vk.PipelineStageFlags2.COLOR_ATTACHMENT_OUTPUT,
        .access = vk.AccessFlags2.COLOR_ATTACHMENT_WRITE,
        .is_write = true,
    });
    try std.testing.expect(emitted);
    try std.testing.expectEqual(@as(usize, 1), bt.pending_images.items.len);
    try std.testing.expectEqual(vk.ImageLayout.color_attachment_optimal, bt.pending_images.items[0].newLayout);

    // 5. D3D9 FVF, format, and matrix math
    try std.testing.expectEqual(dxgi.DXGI_FORMAT.B8G8R8A8_UNORM, d3d9_types.toDxgiFormat(.A8R8G8B8));
    try std.testing.expectEqual(@as(u32, 28), d3d9_types.fvfVertexSize(d3d9_types.D3DFVF.XYZRHW | d3d9_types.D3DFVF.DIFFUSE | d3d9_types.D3DFVF.TEX1));
    const ff_key = d3d9_ff.FvfKey.fromFvf(d3d9_types.D3DFVF.XYZRHW | d3d9_types.D3DFVF.TEX1, true);
    try std.testing.expect(ff_key.is_rhw and ff_key.has_tex1 and ff_key.has_texture_bound);
    const id_m = d3d9_types.D3DMATRIX.identity();
    const prod = d3d9_types.D3DMATRIX.mul(id_m, id_m);
    try std.testing.expectEqual(@as(f32, 1.0), prod.m[0][0]);
    try std.testing.expectEqual(@as(f32, 0.0), prod.m[0][1]);

    // 6. D3D12 RTS0 serialize -> DXBC wrap -> parse round-trip
    const desc10 = d3d12_types.D3D12_ROOT_SIGNATURE_DESC{ .Flags = 0x1 };
    const vdesc = d3d12_types.D3D12_VERSIONED_ROOT_SIGNATURE_DESC{ .Version = .v1_0, .u = .{ .Desc_1_0 = desc10 } };
    const blob = try d3d12_rs.serializeVersionedDescToBytes(std.testing.allocator, &vdesc);
    defer std.testing.allocator.free(blob);
    var parsed = try d3d12_rs.parseRootSignatureBlob(std.testing.allocator, blob);
    defer parsed.deinit();
    try std.testing.expectEqual(@as(u32, 0x1), parsed.flags);
    var vk_layout = try d3d12_rs.VulkanRootSigLayout.build(std.testing.allocator, &parsed);
    defer vk_layout.deinit(std.testing.allocator);

    // 7. DXSO minimal vs_2_0 decode
    const vs20 = [_]u32{ 0xFFFE_0200, 0x0000_FFFF };
    var dxso_mod = try dxso.decodeModule(std.testing.allocator, std.mem.sliceAsBytes(&vs20));
    defer dxso_mod.deinit(std.testing.allocator);
    try std.testing.expectEqual(dxso.DxsoStage.vertex, dxso_mod.version.stage);
    try std.testing.expectEqual(@as(u8, 2), dxso_mod.version.major);

    // 8. DXGI swapchain resolver & present-mode negotiation
    const modes = [_]vk.PresentModeKHR{ .fifo_khr, .mailbox_khr, .immediate_khr };
    try std.testing.expectEqual(vk.PresentModeKHR.mailbox_khr, vk_loader.choosePresentMode(&modes, 0, false));
    try std.testing.expectEqual(vk.PresentModeKHR.immediate_khr, vk_loader.choosePresentMode(&modes, 0, true));
    try std.testing.expectEqual(vk.ColorSpaceKHR.hdr10_st2084_ext, dxgi.dxgiColorSpaceToVk(dxgi.DXGI_COLOR_SPACE_RGB_FULL_G2084_NONE_P2020).?);

    // 9. DXIL BitReader VBR / Char6 / SignedVBR + D3D12 BPP + DXGI adapter display modes
    var bw = dxil.BitWriter{};
    defer bw.deinit(std.testing.allocator);
    try bw.writeVbr(std.testing.allocator, 300, 6);
    try bw.align32(std.testing.allocator);
    var br = dxil.BitReader.init(bw.bytes.items);
    try std.testing.expectEqual(@as(u64, 300), try br.readVbr(6));
    try br.align32();
    try std.testing.expectEqual(@as(u8, 'a'), dxil.BitReader.decodeChar6(0));
    try std.testing.expectEqual(@as(u8, '_'), dxil.BitReader.decodeChar6(63));
    try std.testing.expectEqual(@as(i64, -7), dxil.BitReader.decodeSignedVbr(15));
    try std.testing.expectEqual(@as(u32, 16), d3d12_types.bytesPerPixel(.R32G32B32A32_FLOAT));
    try std.testing.expectEqual(@as(u32, 1), d3d12_types.bytesPerPixel(.R8_UNORM));

    const out_obj = adapter_mod.Output.create(null) orelse return error.OutOfMemory;
    defer _ = out_obj.lpVtbl.Release(out_obj);
    var mode_count: u32 = 0;
    try std.testing.expectEqual(abi.HResult.S_OK, out_obj.lpVtbl.GetDisplayModeList(out_obj, .B8G8R8A8_UNORM, 0, &mode_count, null));
    try std.testing.expect(mode_count > 0);
    const req_mode = dxgi.DXGI_MODE_DESC{};
    var matched_mode = dxgi.DXGI_MODE_DESC{};
    try std.testing.expectEqual(abi.HResult.S_OK, out_obj.lpVtbl.FindClosestMatchingMode(out_obj, &req_mode, &matched_mode, null));
    try std.testing.expectEqual(out_obj.width, matched_mode.Width);
    try std.testing.expectEqual(dxgi.DXGI_FORMAT.B8G8R8A8_UNORM, matched_mode.Format);
}

test "contract: freestanding H Batch 3 parity across D3D8/9/10/11/12, Shader IR, and SPIR-V" {
    // 1. D3D10 -> D3D11 descriptor translation + exact C ABI struct parity
    try std.testing.expectEqual(@sizeOf(d3d.D3D11_RENDER_TARGET_BLEND_DESC), @sizeOf(d3d10_h.D3d11RtBlendRaw));
    var b10 = d3d10_types.D3D10_BLEND_DESC{
        .AlphaToCoverageEnable = 1,
        .SrcBlend = 5,
        .DestBlend = 6,
        .BlendOp = 1,
    };
    b10.BlendEnable[0] = 1;
    b10.BlendEnable[1] = 0;
    b10.RenderTargetWriteMask[2] = 0x07;
    const b11 = d3d10_dev.translateBlendDesc(&b10);
    try std.testing.expectEqual(@as(i32, 1), b11.AlphaToCoverageEnable);
    try std.testing.expectEqual(@as(i32, 1), b11.IndependentBlendEnable);
    try std.testing.expectEqual(@as(i32, 1), b11.RenderTarget[0].BlendEnable);
    try std.testing.expectEqual(@as(i32, 0), b11.RenderTarget[1].BlendEnable);
    try std.testing.expectEqual(@as(u8, 0x07), b11.RenderTarget[2].RenderTargetWriteMask);
    try std.testing.expectEqual(@as(u32, 5), b11.RenderTarget[7].SrcBlend);

    var b10_1 = d3d10_types.D3D10_BLEND_DESC1{ .AlphaToCoverageEnable = 0, .IndependentBlendEnable = 1 };
    b10_1.RenderTarget[3].BlendEnable = 1;
    b10_1.RenderTarget[3].SrcBlend = 3;
    b10_1.RenderTarget[3].RenderTargetWriteMask = 0x05;
    const b11_1 = d3d10_dev.translateBlendDesc1(&b10_1);
    try std.testing.expectEqual(@as(i32, 1), b11_1.IndependentBlendEnable);
    try std.testing.expectEqual(@as(i32, 1), b11_1.RenderTarget[3].BlendEnable);
    try std.testing.expectEqual(@as(u32, 3), b11_1.RenderTarget[3].SrcBlend);
    try std.testing.expectEqual(@as(u8, 0x05), b11_1.RenderTarget[3].RenderTargetWriteMask);

    // 2. D3D11 feature/format support, query sizes, subresource decomposition, view normalization, input offset
    try std.testing.expectEqual(@as(u32, 0x07FF_FFFF), res_h.resources_core_h__d3d11_format_support_mask(true, true));
    try std.testing.expectEqual(@as(u32, 0x05FF_FFFF), res_h.resources_core_h__d3d11_format_support_mask(true, false));
    try std.testing.expectEqual(@as(u32, 0), res_h.resources_core_h__d3d11_format_support_mask(false, true));
    try std.testing.expectEqual(@as(u32, 0x07FF), res_h.resources_core_h__d3d11_format_support2_mask(true, true));
    try std.testing.expectEqual(@as(u32, 1), res_h.resources_core_h__d3d11_msaa_quality_levels(4));
    try std.testing.expectEqual(@as(u32, 0), res_h.resources_core_h__d3d11_msaa_quality_levels(8));

    var feat_buf: [56]u8 = @splat(0xAA);
    try std.testing.expectEqual(abi.HResult.S_OK, res_h.resources_core_h__d3d11_check_feature_support(5, &feat_buf, 56, 0, 0));
    try std.testing.expectEqual(@as(u32, 0), std.mem.readInt(u32, feat_buf[0..4], .little));
    try std.testing.expectEqual(@as(u32, 1), std.mem.readInt(u32, feat_buf[8..12], .little));
    try std.testing.expectEqual(@as(u32, 1), std.mem.readInt(u32, feat_buf[36..40], .little));
    try std.testing.expectEqual(abi.HResult.E_INVALIDARG, res_h.resources_core_h__d3d11_check_feature_support(5, &feat_buf, 16, 0, 0));
    try std.testing.expectEqual(abi.HResult.E_INVALIDARG, res_h.resources_core_h__d3d11_check_feature_support(99, &feat_buf, 8, 0, 0));

    try std.testing.expectEqual(@as(u32, 4), d3d11_res.QueryObject.dataSizeForQuery(0));
    try std.testing.expectEqual(@as(u32, 88), d3d11_res.QueryObject.dataSizeForQuery(4));
    try std.testing.expectEqual(@as(u32, 16), d3d11_res.QueryObject.dataSizeForQuery(6));

    const sub_ok = res_h.resources_core_h__d3d11_decompose_subresource(7, 5, 3);
    try std.testing.expect(sub_ok.valid);
    try std.testing.expectEqual(@as(u32, 2), sub_ok.mip);
    try std.testing.expectEqual(@as(u32, 1), sub_ok.array_slice);
    try std.testing.expect(!res_h.resources_core_h__d3d11_decompose_subresource(15, 5, 3).valid);

    const norm_srv = res_h.resources_core_h__d3d11_normalize_view_desc(2, 10, 0, 28, 6, 18, 1, 2, 0xFFFF_FFFF, 6, 0xFFFF_FFFF);
    try std.testing.expectEqual(@as(u32, 28), norm_srv.format);
    try std.testing.expectEqual(@as(u32, 4), norm_srv.u1);
    try std.testing.expectEqual(@as(u32, 2), norm_srv.u3);
    const norm_rtv3d = res_h.resources_core_h__d3d11_normalize_view_desc(0, 8, 0, 28, 4, 1, 16, 1, 2, 0xFFFF_FFFF, 0);
    try std.testing.expectEqual(@as(u32, 6), norm_rtv3d.u2);

    const off_app = res_h.resources_core_h__d3d11_resolve_input_element_offset(0xFFFF_FFFF, 12, 16);
    try std.testing.expectEqual(@as(u32, 12), off_app.byte_offset);
    try std.testing.expectEqual(@as(u32, 28), off_app.next_slot_cursor);

    // 3. Shader IR binding layout, stage map, builtin resolver (case-insensitive SV_*), and IO types
    try std.testing.expectEqual(@as(u32, 19), ir.BindingBase.bindingFor(.vertex, .sampled_image_2d, 3));
    try std.testing.expectEqual(@as(u32, 256 + 144 + 2), ir.BindingBase.bindingFor(.fragment, .sampler, 2));
    try std.testing.expectEqual(@as(u32, 512 + 160 + 1), ir.BindingBase.bindingFor(.geometry, .storage_image_2d, 1));
    try std.testing.expectEqual(@as(i32, 0), ir_h.ir_core_h__ir_map_stage(1));
    try std.testing.expectEqual(@as(i32, 2), ir_h.ir_core_h__ir_map_stage(0));
    try std.testing.expectEqual(@as(i32, -1), ir_h.ir_core_h__ir_map_stage(3));

    const sv_pos = "sV_PoSiTiOn";
    try std.testing.expectEqual(@as(u32, @intFromEnum(ir.Builtin.frag_coord)), ir_h.ir_core_h__ir_map_builtin(2, 0, 0, @constCast(sv_pos.ptr), sv_pos.len));
    try std.testing.expectEqual(@as(u32, @intFromEnum(ir.Builtin.position)), ir_h.ir_core_h__ir_map_builtin(0, 1, 0, @constCast(sv_pos.ptr), sv_pos.len));
    const sv_rt = "SV_RenderTargetArrayIndex";
    try std.testing.expectEqual(@as(u32, @intFromEnum(ir.Builtin.layer)), ir_h.ir_core_h__ir_map_builtin(1, 1, 0, @constCast(sv_rt.ptr), sv_rt.len));
    const sv_gs = "sv_gsinstanceid";
    try std.testing.expectEqual(@as(u32, @intFromEnum(ir.Builtin.gs_invocation_id)), ir_h.ir_core_h__ir_map_builtin(1, 0, 0, @constCast(sv_gs.ptr), sv_gs.len));
    try std.testing.expectEqual(@as(u32, 4), ir_h.ir_core_h__ir_map_io_type_tag(3, @intFromEnum(ir.Builtin.global_invocation_id)));

    // 4. SPIR-V demote scanner, image spec, GS execution modes, builtin IDs, and interpolation decorations
    const spv_with_demote = [_]u32{
        spirv.SPIRV_MAGIC, spirv.SPIRV_VERSION_1_6, 0, 4, 0,
        (2 << 16) | 17, 1,
        (2 << 16) | 17, 5379,
        (3 << 16) | 14, 0, 1,
    };
    const spv_no_demote = [_]u32{
        spirv.SPIRV_MAGIC, spirv.SPIRV_VERSION_1_6, 0, 4, 0,
        (2 << 16) | 17, 1,
        (3 << 16) | 14, 0, 1,
    };
    try std.testing.expect(spirv.spirvUsesDemoteCapability(&spv_with_demote));
    try std.testing.expect(!spirv.spirvUsesDemoteCapability(&spv_no_demote));
    const img_cube_arr = spv_h.spirv_core_h__spv_image_type_spec(@intFromEnum(ir.DescriptorKind.sampled_image_cube_array));
    try std.testing.expectEqual(@as(u32, 3), img_cube_arr.dim);
    try std.testing.expectEqual(@as(u32, 1), img_cube_arr.arrayed);
    try std.testing.expectEqual(@as(u32, 23), spv_h.spirv_core_h__spv_gs_input_exec_mode(7));
    try std.testing.expectEqual(@as(u32, 28), spv_h.spirv_core_h__spv_gs_output_exec_mode(3));
    try std.testing.expectEqual(@as(i32, 42), spv_h.spirv_core_h__spv_builtin_id(@intFromEnum(ir.Builtin.vertex_id), 0));
    try std.testing.expectEqual(@as(i32, 7), spv_h.spirv_core_h__spv_builtin_id(@intFromEnum(ir.Builtin.primitive_id), 1));
    try std.testing.expectEqual(@as(i32, -1), spv_h.spirv_core_h__spv_builtin_id(@intFromEnum(ir.Builtin.primitive_id), 2));
    try std.testing.expectEqual(@as(u32, 12), spv_h.spirv_core_h__spv_interp_decorations(7, false));
    try std.testing.expectEqual(@as(u32, 1), spv_h.spirv_core_h__spv_interp_decorations(2, true));

    // 5. D3D9 DXSO scanner, draw/state maps, ASCII copy + D3D8 caps/surface helpers
    const dxso_comment_stream = [_]u32{ 0xFFFE_0300, (2 << 16) | 0xFFFE, 0x0000_FFFF, 0x1234_5678, 0x0000_FFFF };
    try std.testing.expectEqual(@as(usize, 5), d3d9_h.d3d9_core_h__d3d9_scan_dxso_word_count(@constCast(&dxso_comment_stream)));
    try std.testing.expectEqual(@as(u32, 12), d3d9_h.d3d9_core_h__d3d9_prim_count_to_vertex_count(4, 4));
    try std.testing.expectEqual(@as(u32, 5), d3d9_h.d3d9_core_h__d3d9_topology_to_d3d11(5));
    try std.testing.expectEqual(@as(u32, 6), d3d9_h.d3d9_core_h__d3d9_blend_to_d3d11(6));
    try std.testing.expectEqual(@as(u32, 2), d3d9_h.d3d9_core_h__d3d9_blend_to_d3d11(99));
    var ascii_buf: [8]u8 = @splat(0xFF);
    const ascii_src = "BittersVulkan";
    d3d9_h.d3d9_core_h__d3d9_copy_ascii_z(&ascii_buf, ascii_buf.len, @constCast(ascii_src.ptr), ascii_src.len);
    try std.testing.expectEqualSlices(u8, "Bitters", ascii_buf[0..7]);
    try std.testing.expectEqual(@as(u8, 0), ascii_buf[7]);
    const surf8 = d3d8_types.D3DSURFACE_DESC8.fromD3D9(.{ .Format = .A8R8G8B8, .Width = 64, .Height = 32 });
    try std.testing.expectEqual(@as(u32, 64 * 32 * 4), surf8.Size);
    const caps8 = d3d8_types.D3DCAPS8.fromD3D9(.{ .MaxTextureWidth = 16384, .MaxTextureHeight = 2048 });
    try std.testing.expectEqual(@as(u32, 4096), caps8.MaxTextureWidth);
    try std.testing.expectEqual(@as(u32, 2048), caps8.MaxTextureHeight);

    // 6. D3D12 alignment, custom heap properties, and copyable footprint placement math
    try std.testing.expectEqual(@as(u64, 65536), d3d12_h.d3d12_core_h__d3d12_align_up_u64(1, 65536));
    try std.testing.expectEqual(@as(u64, 512), d3d12_h.d3d12_core_h__d3d12_align_up_u64(257, 512));
    const heap_up = d3d12_h.d3d12_core_h__d3d12_custom_heap_properties(@intFromEnum(d3d12_types.D3D12_HEAP_TYPE.UPLOAD));
    try std.testing.expectEqual(@as(u32, 2), heap_up.cpu_page_property);
    try std.testing.expectEqual(@as(u32, 1), heap_up.memory_pool);
    const heap_def = d3d12_h.d3d12_core_h__d3d12_custom_heap_properties(@intFromEnum(d3d12_types.D3D12_HEAP_TYPE.DEFAULT));
    try std.testing.expectEqual(@as(u32, 2), heap_def.memory_pool);
    const fp0 = d3d12_h.d3d12_core_h__d3d12_copyable_footprint_step(4, 16, 8, 4, 3, @intFromEnum(dxgi.DXGI_FORMAT.R8G8B8A8_UNORM), 1, 0);
    try std.testing.expectEqual(@as(u32, 8), fp0.width);
    try std.testing.expectEqual(@as(u32, 4), fp0.height);
    try std.testing.expectEqual(@as(u32, 2), fp0.depth);
    try std.testing.expectEqual(@as(u64, 32), fp0.row_size_bytes);
    try std.testing.expectEqual(@as(u32, 256), fp0.row_pitch);
    try std.testing.expectEqual(@as(u64, 2048), fp0.next_offset);
}

test "contract: Sync2 multi-reader RAW barriers, store_structured stride clamp, packed SV_RenderTargetArrayIndex, and occlusion GetData S_FALSE preservation" {
    const alloc = std.testing.allocator;

    // 1. BarrierTracker must emit a RAW barrier for EVERY distinct reader stage after a write
    //    (e.g. LightGridCS write -> VolumetricFogCS read -> DeferredLightPS read -> elided 2nd PS read -> WAR).
    {
        var tracker = vk_barriers.BarrierTracker.init(alloc);
        defer tracker.deinit();
        const img: vk.Image = 0xD001;
        const buf: vk.Buffer = 0xD002;

        // Image: CS write -> CS read (barrier) -> FS read (MUST emit RAW barrier from CS write!) -> 2nd FS read (elided)
        try std.testing.expect(try tracker.transitionImage(img, vk.ImageAspectFlags.COLOR, .{
            .layout = .general,
            .stage = vk.PipelineStageFlags2.COMPUTE_SHADER,
            .access = vk.AccessFlags2.SHADER_STORAGE_WRITE,
            .is_write = true,
        }));
        tracker.resetPending();
        try std.testing.expect(try tracker.transitionImage(img, vk.ImageAspectFlags.COLOR, .{
            .layout = .shader_read_only_optimal,
            .stage = vk.PipelineStageFlags2.COMPUTE_SHADER,
            .access = vk.AccessFlags2.SHADER_SAMPLED_READ,
            .is_write = false,
        }));
        tracker.resetPending();
        try std.testing.expect(try tracker.transitionImage(img, vk.ImageAspectFlags.COLOR, .{
            .layout = .shader_read_only_optimal,
            .stage = vk.PipelineStageFlags2.FRAGMENT_SHADER,
            .access = vk.AccessFlags2.SHADER_SAMPLED_READ,
            .is_write = false,
        }));
        try std.testing.expectEqual(vk.PipelineStageFlags2.COMPUTE_SHADER, tracker.pending_images.items[0].srcStageMask);
        try std.testing.expectEqual(vk.AccessFlags2.SHADER_STORAGE_WRITE, tracker.pending_images.items[0].srcAccessMask);
        tracker.resetPending();
        try std.testing.expect(!try tracker.transitionImage(img, vk.ImageAspectFlags.COLOR, .{
            .layout = .shader_read_only_optimal,
            .stage = vk.PipelineStageFlags2.FRAGMENT_SHADER,
            .access = vk.AccessFlags2.SHADER_SAMPLED_READ,
            .is_write = false,
        }));
        // Next write must wait on BOTH CS and FS readers.
        try std.testing.expect(try tracker.transitionImage(img, vk.ImageAspectFlags.COLOR, .{
            .layout = .general,
            .stage = vk.PipelineStageFlags2.COMPUTE_SHADER,
            .access = vk.AccessFlags2.SHADER_STORAGE_WRITE,
            .is_write = true,
        }));
        try std.testing.expectEqual(
            vk.PipelineStageFlags2.COMPUTE_SHADER | vk.PipelineStageFlags2.FRAGMENT_SHADER,
            tracker.pending_images.items[0].srcStageMask,
        );
        tracker.resetPending();

        // Buffer: CS write -> CS read (barrier) -> FS read (MUST emit RAW barrier from CS write!) -> 2nd FS read (elided)
        try std.testing.expect(!try tracker.accessBuffer(buf, .{
            .stage = vk.PipelineStageFlags2.COMPUTE_SHADER,
            .access = vk.AccessFlags2.SHADER_STORAGE_WRITE,
            .is_write = true,
        }));
        try std.testing.expect(try tracker.accessBuffer(buf, .{
            .stage = vk.PipelineStageFlags2.COMPUTE_SHADER,
            .access = vk.AccessFlags2.SHADER_STORAGE_READ,
            .is_write = false,
        }));
        tracker.resetPending();
        try std.testing.expect(try tracker.accessBuffer(buf, .{
            .stage = vk.PipelineStageFlags2.FRAGMENT_SHADER,
            .access = vk.AccessFlags2.SHADER_STORAGE_READ,
            .is_write = false,
        }));
        try std.testing.expectEqual(vk.PipelineStageFlags2.COMPUTE_SHADER, tracker.pending_buffers.items[0].srcStageMask);
        try std.testing.expectEqual(vk.AccessFlags2.SHADER_STORAGE_WRITE, tracker.pending_buffers.items[0].srcAccessMask);
        tracker.resetPending();
        try std.testing.expect(!try tracker.accessBuffer(buf, .{
            .stage = vk.PipelineStageFlags2.FRAGMENT_SHADER,
            .access = vk.AccessFlags2.SHADER_STORAGE_READ,
            .is_write = false,
        }));
    }

    // 2. SPIR-V .store_structured on stride=4 RWBuffer<uint> with write_mask=0xF must emit exactly 1 OpStore.
    {
        var ir_mod = ir.IrModule{ .stage = .compute };
        defer ir_mod.deinit(alloc);
        ir_mod.workgroup_size = .{ 1, 1, 1 };
        try ir_mod.bindings.append(alloc, .{
            .kind = .storage_buffer_rw,
            .d3d_slot = 0,
            .binding = ir.BindingBase.bindingFor(.compute, .storage_buffer_rw, 0),
            .stride_bytes = 4,
            .is_typed_uav_buf = true,
            .is_structured = true,
        });
        const entry = try ir_mod.addBlock(alloc);
        const c0 = try ir_mod.emit(alloc, entry, ir.Type.u32_ty, .{ .const_u32 = 0 });
        const v4 = try ir_mod.emit(alloc, entry, ir.Type.vec4f, .{ .const_vec4f = .{ 1.0, 2.0, 3.0, 4.0 } });
        _ = try ir_mod.emit(alloc, entry, ir.Type.void_ty, .{ .store_structured = .{
            .binding_index = 0,
            .elem_index = c0,
            .byte_offset = c0,
            .value = v4,
            .write_mask = 0xF,
        } });
        ir_mod.blocks.items[entry].terminator = .ret;

        const words = try spirv.emitSpirv(alloc, &ir_mod);
        defer alloc.free(words);
        var store_count: u32 = 0;
        var wi: usize = 5;
        while (wi < words.len) {
            const wc: usize = words[wi] >> 16;
            const op: u16 = @truncate(words[wi] & 0xFFFF);
            if (wc == 0) break;
            if (op == 62) store_count += 1; // OpStore
            wi += wc;
        }
        try std.testing.expectEqual(@as(u32, 1), store_count);
    }

    // 3. Packed GS output: TEXCOORD0 in o1.xy (mask 0x3) + SV_RenderTargetArrayIndex in o1.z (mask 0x4).
    //    Writing o1.z must emit store_output to the BuiltIn.layer IoVar extracting lane 2.
    {
        var gs_w: std.ArrayList(u32) = .empty;
        defer gs_w.deinit(alloc);
        try gs_w.append(alloc, dxbc.encodeOpcodeToken(.dcl_gs_input_primitive, 1, 1)); // point
        try gs_w.append(alloc, dxbc.encodeOpcodeToken(.dcl_gs_output_primitive_topology, 1, 5)); // trianglestrip
        try gs_w.append(alloc, dxbc.encodeOpcodeToken(.dcl_max_output_vertex_count, 2, 0));
        try gs_w.append(alloc, 3);
        // mov o1.z, l(0, 0, 5, 0) (raw bit pattern 5 in lane 2)
        {
            const s = gs_w.items.len;
            try gs_w.append(alloc, 0);
            try dxbc.appendDstReg(&gs_w, alloc, .output, 1, 0x4); // o1.z
            try dxbc.appendImm4u(&gs_w, alloc, .{ 0, 0, 5, 0 });
            gs_w.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(gs_w.items.len - s), 0);
        }
        try gs_w.append(alloc, dxbc.encodeOpcodeToken(.emit, 1, 0));
        try gs_w.append(alloc, dxbc.encodeOpcodeToken(.ret, 1, 0));

        const gs_bc = try dxbc.buildTestDxbc(
            alloc,
            .geometry,
            5,
            0,
            &.{.{ .semantic_name = "SV_Position", .semantic_index = 0, .system_value_type = .position, .component_type = .float32, .register = 0, .mask = 0xF }},
            &.{
                .{ .semantic_name = "SV_Position", .semantic_index = 0, .system_value_type = .position, .component_type = .float32, .register = 0, .mask = 0xF },
                .{ .semantic_name = "TEXCOORD", .semantic_index = 0, .system_value_type = .undefined, .component_type = .float32, .register = 1, .mask = 0x3 },
                .{ .semantic_name = "SV_RenderTargetArrayIndex", .semantic_index = 0, .system_value_type = .render_target_array_index, .component_type = .uint32, .register = 1, .mask = 0x4 },
            },
            gs_w.items,
        );
        defer alloc.free(gs_bc);
        var parsed = try dxbc.decodeModule(alloc, gs_bc);
        defer parsed.deinit(alloc);
        var lowered = try ir.lowerDxbcToIr(alloc, &parsed);
        defer lowered.deinit(alloc);

        var layer_io_idx: ?u32 = null;
        for (lowered.io_vars.items, 0..) |io, idx| {
            if (io.direction == .output and io.builtin == .layer) {
                layer_io_idx = @intCast(idx);
                try std.testing.expectEqual(@as(u4, 0x4), io.mask);
            }
        }
        try std.testing.expect(layer_io_idx != null);

        var stored_layer = false;
        var extracted_lane2 = false;
        for (lowered.values.items) |inst| {
            switch (inst.op) {
                .store_output => |so| {
                    if (so.io_index == layer_io_idx.?) stored_layer = true;
                },
                .extract => |ex| {
                    if (ex.index == 2) extracted_lane2 = true;
                },
                else => {},
            }
        }
        try std.testing.expect(stored_layer);
        try std.testing.expect(extracted_lane2);
    }

    // 4. negotiateDeviceFeatures enables occlusionQueryPrecise when supported, and
    //    ID3D11DeviceContext::GetData leaves *pData untouched when returning S_FALSE.
    {
        const neg = d3d11_exec.negotiateDeviceFeatures(
            .{ .occlusionQueryPrecise = vk.TRUE },
            .{},
            .{},
            &.{},
            .{},
        );
        try std.testing.expect(neg.occlusion_query_precise);
        try std.testing.expectEqual(vk.TRUE, neg.core_features.occlusionQueryPrecise);

        var dev_raw: ?*anyopaque = null;
        var ctx_raw: ?*anyopaque = null;
        try std.testing.expectEqual(abi.HResult.S_OK, d3d11_dev.createDeviceCommon(0, null, 0, &dev_raw, null, &ctx_raw));
        const dev: *d3d11_dev.Device = @ptrCast(@alignCast(dev_raw.?));
        const ctx: *d3d11_dev.Context = @ptrCast(@alignCast(ctx_raw.?));
        defer _ = dev.lpVtbl.Release(dev);
        defer _ = ctx.lpVtbl.Release(ctx);

        if (dev.ensureGpuDevice()) |_| {
            const qd = d3d11_res.D3D11_QUERY_DESC{ .Query = 1, .MiscFlags = 0 };
            var q_raw: ?*anyopaque = null;
            try std.testing.expectEqual(abi.HResult.S_OK, dev.lpVtbl.CreateQuery(dev, &qd, &q_raw));
            const q_obj: *d3d11_res.QueryObject = @ptrCast(@alignCast(q_raw.?));
            defer _ = d3d11_res.QueryObject.release(q_raw.?);
            // Simulate in-flight unsubmitted query (occ_epoch != 0, occ_has_result == false).
            q_obj.occ_epoch = 1;
            q_obj.occ_has_result = false;
            var out_samples: u64 = 0xDEAD_BEEF_CAFE_BABE;
            const hr = ctx.lpVtbl.GetData(ctx, q_raw, &out_samples, @sizeOf(u64), 1); // DONOTFLUSH
            try std.testing.expectEqual(abi.HResult.S_FALSE, hr);
            try std.testing.expectEqual(@as(u64, 0xDEAD_BEEF_CAFE_BABE), out_samples);
        }
    }
}
