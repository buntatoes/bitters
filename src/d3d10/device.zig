// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Core Direct3D 10 / 10.1 ID3D10Device (98 COM slots) and ID3D10Device1 (101 COM slots)
// COM implementations layered directly over Bitters' D3D11 Device/Context, DXBC SM 4.0
// to SPIR-V 1.6 compiler, DXGI swapchain, and Vulkan 1.3/1.4 GpuDevice executor.

const std = @import("std");
const abi = @import("../com/abi.zig");
const dxgi = @import("../dxgi/types.zig");
const dxgi_adapter = @import("../dxgi/adapter.zig");
const dxgi_factory = @import("../dxgi/factory.zig");
const dxgi_swapchain = @import("../dxgi/swapchain.zig");
const d3d11_types = @import("../d3d11/types.zig");
const d3d11_res = @import("../d3d11/resources.zig");
const d3d11_dev = @import("../d3d11/device.zig");
const dxbc = @import("../shader/dxbc.zig");
const d3d10 = @import("types.zig");
const d3d10_h = @import("d3d10_core_h");

const win_cc = abi.win_cc;
const HResult = abi.HResult;

/// Exact Windows ID3D10Device COM vtable (98 slots: 0..97).
pub const ID3D10DeviceVtbl = extern struct {
    // IUnknown (0..2)
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    // ID3D10Device pipeline state & drawing (3..38)
    VSSetConstantBuffers: *const fn (*anyopaque, u32, u32, ?[*]const ?*anyopaque) callconv(win_cc) void,
    PSSetShaderResources: *const fn (*anyopaque, u32, u32, ?[*]const ?*anyopaque) callconv(win_cc) void,
    PSSetShader: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) void,
    PSSetSamplers: *const fn (*anyopaque, u32, u32, ?[*]const ?*anyopaque) callconv(win_cc) void,
    VSSetShader: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) void,
    DrawIndexed: *const fn (*anyopaque, u32, u32, i32) callconv(win_cc) void,
    Draw: *const fn (*anyopaque, u32, u32) callconv(win_cc) void,
    PSSetConstantBuffers: *const fn (*anyopaque, u32, u32, ?[*]const ?*anyopaque) callconv(win_cc) void,
    IASetInputLayout: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) void,
    IASetVertexBuffers: *const fn (*anyopaque, u32, u32, ?[*]const ?*anyopaque, ?[*]const u32, ?[*]const u32) callconv(win_cc) void,
    IASetIndexBuffer: *const fn (*anyopaque, ?*anyopaque, dxgi.DXGI_FORMAT, u32) callconv(win_cc) void,
    DrawIndexedInstanced: *const fn (*anyopaque, u32, u32, u32, i32, u32) callconv(win_cc) void,
    DrawInstanced: *const fn (*anyopaque, u32, u32, u32, u32) callconv(win_cc) void,
    GSSetConstantBuffers: *const fn (*anyopaque, u32, u32, ?[*]const ?*anyopaque) callconv(win_cc) void,
    GSSetShader: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) void,
    IASetPrimitiveTopology: *const fn (*anyopaque, d3d10.D3D10_PRIMITIVE_TOPOLOGY) callconv(win_cc) void,
    VSSetShaderResources: *const fn (*anyopaque, u32, u32, ?[*]const ?*anyopaque) callconv(win_cc) void,
    VSSetSamplers: *const fn (*anyopaque, u32, u32, ?[*]const ?*anyopaque) callconv(win_cc) void,
    SetPredication: *const fn (*anyopaque, ?*anyopaque, i32) callconv(win_cc) void,
    GSSetShaderResources: *const fn (*anyopaque, u32, u32, ?[*]const ?*anyopaque) callconv(win_cc) void,
    GSSetSamplers: *const fn (*anyopaque, u32, u32, ?[*]const ?*anyopaque) callconv(win_cc) void,
    OMSetRenderTargets: *const fn (*anyopaque, u32, ?[*]const ?*anyopaque, ?*anyopaque) callconv(win_cc) void,
    OMSetBlendState: *const fn (*anyopaque, ?*anyopaque, ?*const [4]f32, u32) callconv(win_cc) void,
    OMSetDepthStencilState: *const fn (*anyopaque, ?*anyopaque, u32) callconv(win_cc) void,
    SOSetTargets: *const fn (*anyopaque, u32, ?[*]const ?*anyopaque, ?[*]const u32) callconv(win_cc) void,
    DrawAuto: *const fn (*anyopaque) callconv(win_cc) void,
    RSSetState: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) void,
    RSSetViewports: *const fn (*anyopaque, u32, ?[*]const d3d10.D3D10_VIEWPORT) callconv(win_cc) void,
    RSSetScissorRects: *const fn (*anyopaque, u32, ?[*]const d3d10.D3D10_RECT) callconv(win_cc) void,
    CopySubresourceRegion: *const fn (*anyopaque, ?*anyopaque, u32, u32, u32, u32, ?*anyopaque, u32, ?*const d3d10.D3D10_BOX) callconv(win_cc) void,
    CopyResource: *const fn (*anyopaque, ?*anyopaque, ?*anyopaque) callconv(win_cc) void,
    UpdateSubresource: *const fn (*anyopaque, ?*anyopaque, u32, ?*const d3d10.D3D10_BOX, ?*const anyopaque, u32, u32) callconv(win_cc) void,
    ClearRenderTargetView: *const fn (*anyopaque, ?*anyopaque, *const [4]f32) callconv(win_cc) void,
    ClearDepthStencilView: *const fn (*anyopaque, ?*anyopaque, u32, f32, u8) callconv(win_cc) void,
    GenerateMips: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) void,
    ResolveSubresource: *const fn (*anyopaque, ?*anyopaque, u32, ?*anyopaque, u32, dxgi.DXGI_FORMAT) callconv(win_cc) void,
    // State getters (39..62)
    VSGetConstantBuffers: *const fn (*anyopaque, u32, u32, ?[*]?*anyopaque) callconv(win_cc) void,
    PSGetShaderResources: *const fn (*anyopaque, u32, u32, ?[*]?*anyopaque) callconv(win_cc) void,
    PSGetShader: *const fn (*anyopaque, ?*?*anyopaque) callconv(win_cc) void,
    PSGetSamplers: *const fn (*anyopaque, u32, u32, ?[*]?*anyopaque) callconv(win_cc) void,
    VSGetShader: *const fn (*anyopaque, ?*?*anyopaque) callconv(win_cc) void,
    PSGetConstantBuffers: *const fn (*anyopaque, u32, u32, ?[*]?*anyopaque) callconv(win_cc) void,
    IAGetInputLayout: *const fn (*anyopaque, ?*?*anyopaque) callconv(win_cc) void,
    IAGetVertexBuffers: *const fn (*anyopaque, u32, u32, ?[*]?*anyopaque, ?[*]u32, ?[*]u32) callconv(win_cc) void,
    IAGetIndexBuffer: *const fn (*anyopaque, ?*?*anyopaque, ?*dxgi.DXGI_FORMAT, ?*u32) callconv(win_cc) void,
    GSGetConstantBuffers: *const fn (*anyopaque, u32, u32, ?[*]?*anyopaque) callconv(win_cc) void,
    GSGetShader: *const fn (*anyopaque, ?*?*anyopaque) callconv(win_cc) void,
    IAGetPrimitiveTopology: *const fn (*anyopaque, ?*d3d10.D3D10_PRIMITIVE_TOPOLOGY) callconv(win_cc) void,
    VSGetShaderResources: *const fn (*anyopaque, u32, u32, ?[*]?*anyopaque) callconv(win_cc) void,
    VSGetSamplers: *const fn (*anyopaque, u32, u32, ?[*]?*anyopaque) callconv(win_cc) void,
    GetPredication: *const fn (*anyopaque, ?*?*anyopaque, ?*i32) callconv(win_cc) void,
    GSGetShaderResources: *const fn (*anyopaque, u32, u32, ?[*]?*anyopaque) callconv(win_cc) void,
    GSGetSamplers: *const fn (*anyopaque, u32, u32, ?[*]?*anyopaque) callconv(win_cc) void,
    OMGetRenderTargets: *const fn (*anyopaque, u32, ?[*]?*anyopaque, ?*?*anyopaque) callconv(win_cc) void,
    OMGetBlendState: *const fn (*anyopaque, ?*?*anyopaque, ?*[4]f32, ?*u32) callconv(win_cc) void,
    OMGetDepthStencilState: *const fn (*anyopaque, ?*?*anyopaque, ?*u32) callconv(win_cc) void,
    SOGetTargets: *const fn (*anyopaque, u32, ?[*]?*anyopaque, ?[*]u32) callconv(win_cc) void,
    RSGetState: *const fn (*anyopaque, ?*?*anyopaque) callconv(win_cc) void,
    RSGetViewports: *const fn (*anyopaque, *u32, ?[*]d3d10.D3D10_VIEWPORT) callconv(win_cc) void,
    RSGetScissorRects: *const fn (*anyopaque, *u32, ?[*]d3d10.D3D10_RECT) callconv(win_cc) void,
    // Device status, private data, flush & clear state (63..70)
    GetDeviceRemovedReason: *const fn (*anyopaque) callconv(win_cc) i32,
    SetExceptionMode: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    GetExceptionMode: *const fn (*anyopaque) callconv(win_cc) u32,
    GetPrivateData: *const fn (*anyopaque, *const abi.Guid, *u32, ?*anyopaque) callconv(win_cc) i32,
    SetPrivateData: *const fn (*anyopaque, *const abi.Guid, u32, ?*const anyopaque) callconv(win_cc) i32,
    SetPrivateDataInterface: *const fn (*anyopaque, *const abi.Guid, ?*const anyopaque) callconv(win_cc) i32,
    ClearState: *const fn (*anyopaque) callconv(win_cc) void,
    Flush: *const fn (*anyopaque) callconv(win_cc) void,
    // Resource, view, shader, state, and query creation (71..89)
    CreateBuffer: *const fn (*anyopaque, *const d3d10.D3D10_BUFFER_DESC, ?*const d3d10.D3D10_SUBRESOURCE_DATA, ?*?*anyopaque) callconv(win_cc) i32,
    CreateTexture1D: *const fn (*anyopaque, *const anyopaque, ?*const anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CreateTexture2D: *const fn (*anyopaque, *const d3d10.D3D10_TEXTURE2D_DESC, ?*const d3d10.D3D10_SUBRESOURCE_DATA, ?*?*anyopaque) callconv(win_cc) i32,
    CreateTexture3D: *const fn (*anyopaque, *const anyopaque, ?*const anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CreateShaderResourceView: *const fn (*anyopaque, ?*anyopaque, ?*const d3d10.D3D10_SHADER_RESOURCE_VIEW_DESC, ?*?*anyopaque) callconv(win_cc) i32,
    CreateRenderTargetView: *const fn (*anyopaque, ?*anyopaque, ?*const d3d10.D3D10_RENDER_TARGET_VIEW_DESC, ?*?*anyopaque) callconv(win_cc) i32,
    CreateDepthStencilView: *const fn (*anyopaque, ?*anyopaque, ?*const d3d10.D3D10_DEPTH_STENCIL_VIEW_DESC, ?*?*anyopaque) callconv(win_cc) i32,
    CreateInputLayout: *const fn (*anyopaque, ?[*]const d3d10.D3D10_INPUT_ELEMENT_DESC, u32, ?*const anyopaque, usize, ?*?*anyopaque) callconv(win_cc) i32,
    CreateVertexShader: *const fn (*anyopaque, ?*const anyopaque, usize, ?*?*anyopaque) callconv(win_cc) i32,
    CreateGeometryShader: *const fn (*anyopaque, ?*const anyopaque, usize, ?*?*anyopaque) callconv(win_cc) i32,
    CreateGeometryShaderWithStreamOutput: *const fn (*anyopaque, ?*const anyopaque, usize, ?*const anyopaque, u32, u32, ?*?*anyopaque) callconv(win_cc) i32,
    CreatePixelShader: *const fn (*anyopaque, ?*const anyopaque, usize, ?*?*anyopaque) callconv(win_cc) i32,
    CreateBlendState: *const fn (*anyopaque, *const d3d10.D3D10_BLEND_DESC, ?*?*anyopaque) callconv(win_cc) i32,
    CreateDepthStencilState: *const fn (*anyopaque, *const d3d10.D3D10_DEPTH_STENCIL_DESC, ?*?*anyopaque) callconv(win_cc) i32,
    CreateRasterizerState: *const fn (*anyopaque, *const d3d10.D3D10_RASTERIZER_DESC, ?*?*anyopaque) callconv(win_cc) i32,
    CreateSamplerState: *const fn (*anyopaque, *const d3d10.D3D10_SAMPLER_DESC, ?*?*anyopaque) callconv(win_cc) i32,
    CreateQuery: *const fn (*anyopaque, ?*const anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CreatePredicate: *const fn (*anyopaque, ?*const anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CreateCounter: *const fn (*anyopaque, ?*const anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    // Capability queries, flags, shared resources, text filter (90..97)
    CheckFormatSupport: *const fn (*anyopaque, dxgi.DXGI_FORMAT, *u32) callconv(win_cc) i32,
    CheckMultisampleQualityLevels: *const fn (*anyopaque, dxgi.DXGI_FORMAT, u32, *u32) callconv(win_cc) i32,
    CheckCounterInfo: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) void,
    CheckCounter: *const fn (*anyopaque, ?*const anyopaque, ?*anyopaque, ?*anyopaque, ?*anyopaque, ?*u32, ?*anyopaque, ?*u32, ?*anyopaque, ?*u32) callconv(win_cc) i32,
    GetCreationFlags: *const fn (*anyopaque) callconv(win_cc) u32,
    OpenSharedResource: *const fn (*anyopaque, ?*anyopaque, *const abi.Guid, ?*?*anyopaque) callconv(win_cc) i32,
    SetTextFilterSize: *const fn (*anyopaque, u32, u32) callconv(win_cc) void,
    GetTextFilterSize: *const fn (*anyopaque, ?*u32, ?*u32) callconv(win_cc) void,
};

/// Exact Windows ID3D10Device1 COM vtable (101 slots: 0..100).
pub const ID3D10Device1Vtbl = extern struct {
    // IUnknown (0..2)
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    // ID3D10Device (3..97)
    VSSetConstantBuffers: *const fn (*anyopaque, u32, u32, ?[*]const ?*anyopaque) callconv(win_cc) void,
    PSSetShaderResources: *const fn (*anyopaque, u32, u32, ?[*]const ?*anyopaque) callconv(win_cc) void,
    PSSetShader: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) void,
    PSSetSamplers: *const fn (*anyopaque, u32, u32, ?[*]const ?*anyopaque) callconv(win_cc) void,
    VSSetShader: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) void,
    DrawIndexed: *const fn (*anyopaque, u32, u32, i32) callconv(win_cc) void,
    Draw: *const fn (*anyopaque, u32, u32) callconv(win_cc) void,
    PSSetConstantBuffers: *const fn (*anyopaque, u32, u32, ?[*]const ?*anyopaque) callconv(win_cc) void,
    IASetInputLayout: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) void,
    IASetVertexBuffers: *const fn (*anyopaque, u32, u32, ?[*]const ?*anyopaque, ?[*]const u32, ?[*]const u32) callconv(win_cc) void,
    IASetIndexBuffer: *const fn (*anyopaque, ?*anyopaque, dxgi.DXGI_FORMAT, u32) callconv(win_cc) void,
    DrawIndexedInstanced: *const fn (*anyopaque, u32, u32, u32, i32, u32) callconv(win_cc) void,
    DrawInstanced: *const fn (*anyopaque, u32, u32, u32, u32) callconv(win_cc) void,
    GSSetConstantBuffers: *const fn (*anyopaque, u32, u32, ?[*]const ?*anyopaque) callconv(win_cc) void,
    GSSetShader: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) void,
    IASetPrimitiveTopology: *const fn (*anyopaque, d3d10.D3D10_PRIMITIVE_TOPOLOGY) callconv(win_cc) void,
    VSSetShaderResources: *const fn (*anyopaque, u32, u32, ?[*]const ?*anyopaque) callconv(win_cc) void,
    VSSetSamplers: *const fn (*anyopaque, u32, u32, ?[*]const ?*anyopaque) callconv(win_cc) void,
    SetPredication: *const fn (*anyopaque, ?*anyopaque, i32) callconv(win_cc) void,
    GSSetShaderResources: *const fn (*anyopaque, u32, u32, ?[*]const ?*anyopaque) callconv(win_cc) void,
    GSSetSamplers: *const fn (*anyopaque, u32, u32, ?[*]const ?*anyopaque) callconv(win_cc) void,
    OMSetRenderTargets: *const fn (*anyopaque, u32, ?[*]const ?*anyopaque, ?*anyopaque) callconv(win_cc) void,
    OMSetBlendState: *const fn (*anyopaque, ?*anyopaque, ?*const [4]f32, u32) callconv(win_cc) void,
    OMSetDepthStencilState: *const fn (*anyopaque, ?*anyopaque, u32) callconv(win_cc) void,
    SOSetTargets: *const fn (*anyopaque, u32, ?[*]const ?*anyopaque, ?[*]const u32) callconv(win_cc) void,
    DrawAuto: *const fn (*anyopaque) callconv(win_cc) void,
    RSSetState: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) void,
    RSSetViewports: *const fn (*anyopaque, u32, ?[*]const d3d10.D3D10_VIEWPORT) callconv(win_cc) void,
    RSSetScissorRects: *const fn (*anyopaque, u32, ?[*]const d3d10.D3D10_RECT) callconv(win_cc) void,
    CopySubresourceRegion: *const fn (*anyopaque, ?*anyopaque, u32, u32, u32, u32, ?*anyopaque, u32, ?*const d3d10.D3D10_BOX) callconv(win_cc) void,
    CopyResource: *const fn (*anyopaque, ?*anyopaque, ?*anyopaque) callconv(win_cc) void,
    UpdateSubresource: *const fn (*anyopaque, ?*anyopaque, u32, ?*const d3d10.D3D10_BOX, ?*const anyopaque, u32, u32) callconv(win_cc) void,
    ClearRenderTargetView: *const fn (*anyopaque, ?*anyopaque, *const [4]f32) callconv(win_cc) void,
    ClearDepthStencilView: *const fn (*anyopaque, ?*anyopaque, u32, f32, u8) callconv(win_cc) void,
    GenerateMips: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) void,
    ResolveSubresource: *const fn (*anyopaque, ?*anyopaque, u32, ?*anyopaque, u32, dxgi.DXGI_FORMAT) callconv(win_cc) void,
    VSGetConstantBuffers: *const fn (*anyopaque, u32, u32, ?[*]?*anyopaque) callconv(win_cc) void,
    PSGetShaderResources: *const fn (*anyopaque, u32, u32, ?[*]?*anyopaque) callconv(win_cc) void,
    PSGetShader: *const fn (*anyopaque, ?*?*anyopaque) callconv(win_cc) void,
    PSGetSamplers: *const fn (*anyopaque, u32, u32, ?[*]?*anyopaque) callconv(win_cc) void,
    VSGetShader: *const fn (*anyopaque, ?*?*anyopaque) callconv(win_cc) void,
    PSGetConstantBuffers: *const fn (*anyopaque, u32, u32, ?[*]?*anyopaque) callconv(win_cc) void,
    IAGetInputLayout: *const fn (*anyopaque, ?*?*anyopaque) callconv(win_cc) void,
    IAGetVertexBuffers: *const fn (*anyopaque, u32, u32, ?[*]?*anyopaque, ?[*]u32, ?[*]u32) callconv(win_cc) void,
    IAGetIndexBuffer: *const fn (*anyopaque, ?*?*anyopaque, ?*dxgi.DXGI_FORMAT, ?*u32) callconv(win_cc) void,
    GSGetConstantBuffers: *const fn (*anyopaque, u32, u32, ?[*]?*anyopaque) callconv(win_cc) void,
    GSGetShader: *const fn (*anyopaque, ?*?*anyopaque) callconv(win_cc) void,
    IAGetPrimitiveTopology: *const fn (*anyopaque, ?*d3d10.D3D10_PRIMITIVE_TOPOLOGY) callconv(win_cc) void,
    VSGetShaderResources: *const fn (*anyopaque, u32, u32, ?[*]?*anyopaque) callconv(win_cc) void,
    VSGetSamplers: *const fn (*anyopaque, u32, u32, ?[*]?*anyopaque) callconv(win_cc) void,
    GetPredication: *const fn (*anyopaque, ?*?*anyopaque, ?*i32) callconv(win_cc) void,
    GSGetShaderResources: *const fn (*anyopaque, u32, u32, ?[*]?*anyopaque) callconv(win_cc) void,
    GSGetSamplers: *const fn (*anyopaque, u32, u32, ?[*]?*anyopaque) callconv(win_cc) void,
    OMGetRenderTargets: *const fn (*anyopaque, u32, ?[*]?*anyopaque, ?*?*anyopaque) callconv(win_cc) void,
    OMGetBlendState: *const fn (*anyopaque, ?*?*anyopaque, ?*[4]f32, ?*u32) callconv(win_cc) void,
    OMGetDepthStencilState: *const fn (*anyopaque, ?*?*anyopaque, ?*u32) callconv(win_cc) void,
    SOGetTargets: *const fn (*anyopaque, u32, ?[*]?*anyopaque, ?[*]u32) callconv(win_cc) void,
    RSGetState: *const fn (*anyopaque, ?*?*anyopaque) callconv(win_cc) void,
    RSGetViewports: *const fn (*anyopaque, *u32, ?[*]d3d10.D3D10_VIEWPORT) callconv(win_cc) void,
    RSGetScissorRects: *const fn (*anyopaque, *u32, ?[*]d3d10.D3D10_RECT) callconv(win_cc) void,
    GetDeviceRemovedReason: *const fn (*anyopaque) callconv(win_cc) i32,
    SetExceptionMode: *const fn (*anyopaque, u32) callconv(win_cc) i32,
    GetExceptionMode: *const fn (*anyopaque) callconv(win_cc) u32,
    GetPrivateData: *const fn (*anyopaque, *const abi.Guid, *u32, ?*anyopaque) callconv(win_cc) i32,
    SetPrivateData: *const fn (*anyopaque, *const abi.Guid, u32, ?*const anyopaque) callconv(win_cc) i32,
    SetPrivateDataInterface: *const fn (*anyopaque, *const abi.Guid, ?*const anyopaque) callconv(win_cc) i32,
    ClearState: *const fn (*anyopaque) callconv(win_cc) void,
    Flush: *const fn (*anyopaque) callconv(win_cc) void,
    CreateBuffer: *const fn (*anyopaque, *const d3d10.D3D10_BUFFER_DESC, ?*const d3d10.D3D10_SUBRESOURCE_DATA, ?*?*anyopaque) callconv(win_cc) i32,
    CreateTexture1D: *const fn (*anyopaque, *const anyopaque, ?*const anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CreateTexture2D: *const fn (*anyopaque, *const d3d10.D3D10_TEXTURE2D_DESC, ?*const d3d10.D3D10_SUBRESOURCE_DATA, ?*?*anyopaque) callconv(win_cc) i32,
    CreateTexture3D: *const fn (*anyopaque, *const anyopaque, ?*const anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CreateShaderResourceView: *const fn (*anyopaque, ?*anyopaque, ?*const d3d10.D3D10_SHADER_RESOURCE_VIEW_DESC, ?*?*anyopaque) callconv(win_cc) i32,
    CreateRenderTargetView: *const fn (*anyopaque, ?*anyopaque, ?*const d3d10.D3D10_RENDER_TARGET_VIEW_DESC, ?*?*anyopaque) callconv(win_cc) i32,
    CreateDepthStencilView: *const fn (*anyopaque, ?*anyopaque, ?*const d3d10.D3D10_DEPTH_STENCIL_VIEW_DESC, ?*?*anyopaque) callconv(win_cc) i32,
    CreateInputLayout: *const fn (*anyopaque, ?[*]const d3d10.D3D10_INPUT_ELEMENT_DESC, u32, ?*const anyopaque, usize, ?*?*anyopaque) callconv(win_cc) i32,
    CreateVertexShader: *const fn (*anyopaque, ?*const anyopaque, usize, ?*?*anyopaque) callconv(win_cc) i32,
    CreateGeometryShader: *const fn (*anyopaque, ?*const anyopaque, usize, ?*?*anyopaque) callconv(win_cc) i32,
    CreateGeometryShaderWithStreamOutput: *const fn (*anyopaque, ?*const anyopaque, usize, ?*const anyopaque, u32, u32, ?*?*anyopaque) callconv(win_cc) i32,
    CreatePixelShader: *const fn (*anyopaque, ?*const anyopaque, usize, ?*?*anyopaque) callconv(win_cc) i32,
    CreateBlendState: *const fn (*anyopaque, *const d3d10.D3D10_BLEND_DESC, ?*?*anyopaque) callconv(win_cc) i32,
    CreateDepthStencilState: *const fn (*anyopaque, *const d3d10.D3D10_DEPTH_STENCIL_DESC, ?*?*anyopaque) callconv(win_cc) i32,
    CreateRasterizerState: *const fn (*anyopaque, *const d3d10.D3D10_RASTERIZER_DESC, ?*?*anyopaque) callconv(win_cc) i32,
    CreateSamplerState: *const fn (*anyopaque, *const d3d10.D3D10_SAMPLER_DESC, ?*?*anyopaque) callconv(win_cc) i32,
    CreateQuery: *const fn (*anyopaque, ?*const anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CreatePredicate: *const fn (*anyopaque, ?*const anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CreateCounter: *const fn (*anyopaque, ?*const anyopaque, ?*?*anyopaque) callconv(win_cc) i32,
    CheckFormatSupport: *const fn (*anyopaque, dxgi.DXGI_FORMAT, *u32) callconv(win_cc) i32,
    CheckMultisampleQualityLevels: *const fn (*anyopaque, dxgi.DXGI_FORMAT, u32, *u32) callconv(win_cc) i32,
    CheckCounterInfo: *const fn (*anyopaque, ?*anyopaque) callconv(win_cc) void,
    CheckCounter: *const fn (*anyopaque, ?*const anyopaque, ?*anyopaque, ?*anyopaque, ?*anyopaque, ?*u32, ?*anyopaque, ?*u32, ?*anyopaque, ?*u32) callconv(win_cc) i32,
    GetCreationFlags: *const fn (*anyopaque) callconv(win_cc) u32,
    OpenSharedResource: *const fn (*anyopaque, ?*anyopaque, *const abi.Guid, ?*?*anyopaque) callconv(win_cc) i32,
    SetTextFilterSize: *const fn (*anyopaque, u32, u32) callconv(win_cc) void,
    GetTextFilterSize: *const fn (*anyopaque, ?*u32, ?*u32) callconv(win_cc) void,
    // ID3D10Device1 (98..100)
    CreateShaderResourceView1: *const fn (*anyopaque, ?*anyopaque, ?*const d3d10.D3D10_SHADER_RESOURCE_VIEW_DESC1, ?*?*anyopaque) callconv(win_cc) i32,
    CreateBlendState1: *const fn (*anyopaque, *const d3d10.D3D10_BLEND_DESC1, ?*?*anyopaque) callconv(win_cc) i32,
    GetFeatureLevel: *const fn (*anyopaque) callconv(win_cc) u32,
};

/// Exact Windows ID3D10Buffer COM vtable (13 slots: 0..12).
pub const ID3D10BufferVtbl = extern struct {
    // IUnknown (0..2)
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    // ID3D10DeviceChild (3..6)
    GetDevice: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) void,
    GetPrivateData: *const fn (*anyopaque, *const abi.Guid, *u32, ?*anyopaque) callconv(win_cc) i32,
    SetPrivateData: *const fn (*anyopaque, *const abi.Guid, u32, ?*const anyopaque) callconv(win_cc) i32,
    SetPrivateDataInterface: *const fn (*anyopaque, *const abi.Guid, ?*const anyopaque) callconv(win_cc) i32,
    // ID3D10Resource (7..9)
    GetType: *const fn (*anyopaque, *d3d10.D3D10_RESOURCE_DIMENSION) callconv(win_cc) void,
    SetEvictionPriority: *const fn (*anyopaque, u32) callconv(win_cc) void,
    GetEvictionPriority: *const fn (*anyopaque) callconv(win_cc) u32,
    // ID3D10Buffer (10..12)
    Map: *const fn (*anyopaque, d3d10.D3D10_MAP, u32, *?*anyopaque) callconv(win_cc) i32,
    Unmap: *const fn (*anyopaque) callconv(win_cc) void,
    GetDesc: *const fn (*anyopaque, *d3d10.D3D10_BUFFER_DESC) callconv(win_cc) void,
};

/// Exact Windows ID3D10Texture2D COM vtable (13 slots: 0..12).
pub const ID3D10Texture2DVtbl = extern struct {
    // IUnknown (0..2)
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    // ID3D10DeviceChild (3..6)
    GetDevice: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) void,
    GetPrivateData: *const fn (*anyopaque, *const abi.Guid, *u32, ?*anyopaque) callconv(win_cc) i32,
    SetPrivateData: *const fn (*anyopaque, *const abi.Guid, u32, ?*const anyopaque) callconv(win_cc) i32,
    SetPrivateDataInterface: *const fn (*anyopaque, *const abi.Guid, ?*const anyopaque) callconv(win_cc) i32,
    // ID3D10Resource (7..9)
    GetType: *const fn (*anyopaque, *d3d10.D3D10_RESOURCE_DIMENSION) callconv(win_cc) void,
    SetEvictionPriority: *const fn (*anyopaque, u32) callconv(win_cc) void,
    GetEvictionPriority: *const fn (*anyopaque) callconv(win_cc) u32,
    // ID3D10Texture2D (10..12)
    Map: *const fn (*anyopaque, u32, d3d10.D3D10_MAP, u32, *d3d10.D3D10_MAPPED_TEXTURE2D) callconv(win_cc) i32,
    Unmap: *const fn (*anyopaque, u32) callconv(win_cc) void,
    GetDesc: *const fn (*anyopaque, *d3d10.D3D10_TEXTURE2D_DESC) callconv(win_cc) void,
};

/// Exact Windows ID3D10View / RTV / DSV / SRV / SRV1 COM vtable (10 slots: 0..9).
pub const ID3D10ViewVtbl = extern struct {
    // IUnknown (0..2)
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    // ID3D10DeviceChild (3..6)
    GetDevice: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) void,
    GetPrivateData: *const fn (*anyopaque, *const abi.Guid, *u32, ?*anyopaque) callconv(win_cc) i32,
    SetPrivateData: *const fn (*anyopaque, *const abi.Guid, u32, ?*const anyopaque) callconv(win_cc) i32,
    SetPrivateDataInterface: *const fn (*anyopaque, *const abi.Guid, ?*const anyopaque) callconv(win_cc) i32,
    // ID3D10View (7)
    GetResource: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) void,
    // ID3D10RenderTargetView / DepthStencilView / ShaderResourceView (8)
    GetDesc: *const fn (*anyopaque, *anyopaque) callconv(win_cc) void,
    // ID3D10ShaderResourceView1 (9)
    GetDesc1: *const fn (*anyopaque, *d3d10.D3D10_SHADER_RESOURCE_VIEW_DESC1) callconv(win_cc) void,
};

/// Exact Windows ID3D10DeviceChild COM vtable (7 slots: 0..6) for shaders and input layouts.
pub const ID3D10DeviceChildVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetDevice: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) void,
    GetPrivateData: *const fn (*anyopaque, *const abi.Guid, *u32, ?*anyopaque) callconv(win_cc) i32,
    SetPrivateData: *const fn (*anyopaque, *const abi.Guid, u32, ?*const anyopaque) callconv(win_cc) i32,
    SetPrivateDataInterface: *const fn (*anyopaque, *const abi.Guid, ?*const anyopaque) callconv(win_cc) i32,
};

/// Exact Windows ID3D10*State / ID3D10BlendState1 COM vtable (9 slots: 0..8).
pub const ID3D10StateVtbl = extern struct {
    QueryInterface: *const fn (*anyopaque, *const abi.Guid, *?*anyopaque) callconv(win_cc) i32,
    AddRef: *const fn (*anyopaque) callconv(win_cc) u32,
    Release: *const fn (*anyopaque) callconv(win_cc) u32,
    GetDevice: *const fn (*anyopaque, *?*anyopaque) callconv(win_cc) void,
    GetPrivateData: *const fn (*anyopaque, *const abi.Guid, *u32, ?*anyopaque) callconv(win_cc) i32,
    SetPrivateData: *const fn (*anyopaque, *const abi.Guid, u32, ?*const anyopaque) callconv(win_cc) i32,
    SetPrivateDataInterface: *const fn (*anyopaque, *const abi.Guid, ?*const anyopaque) callconv(win_cc) i32,
    GetDesc: *const fn (*anyopaque, *anyopaque) callconv(win_cc) void,
    GetDesc1: *const fn (*anyopaque, *d3d10.D3D10_BLEND_DESC1) callconv(win_cc) void,
};

comptime {
    abi.assertVtableCount(ID3D10DeviceVtbl, 98);
    abi.assertVtableSlot(ID3D10DeviceVtbl, "VSSetConstantBuffers", 3);
    abi.assertVtableSlot(ID3D10DeviceVtbl, "PSSetShader", 5);
    abi.assertVtableSlot(ID3D10DeviceVtbl, "VSSetShader", 7);
    abi.assertVtableSlot(ID3D10DeviceVtbl, "DrawIndexed", 8);
    abi.assertVtableSlot(ID3D10DeviceVtbl, "Draw", 9);
    abi.assertVtableSlot(ID3D10DeviceVtbl, "IASetPrimitiveTopology", 18);
    abi.assertVtableSlot(ID3D10DeviceVtbl, "OMSetRenderTargets", 24);
    abi.assertVtableSlot(ID3D10DeviceVtbl, "RSSetViewports", 30);
    abi.assertVtableSlot(ID3D10DeviceVtbl, "CopyResource", 33);
    abi.assertVtableSlot(ID3D10DeviceVtbl, "UpdateSubresource", 34);
    abi.assertVtableSlot(ID3D10DeviceVtbl, "ClearRenderTargetView", 35);
    abi.assertVtableSlot(ID3D10DeviceVtbl, "ClearDepthStencilView", 36);
    abi.assertVtableSlot(ID3D10DeviceVtbl, "VSGetConstantBuffers", 39);
    abi.assertVtableSlot(ID3D10DeviceVtbl, "RSGetScissorRects", 62);
    abi.assertVtableSlot(ID3D10DeviceVtbl, "GetDeviceRemovedReason", 63);
    abi.assertVtableSlot(ID3D10DeviceVtbl, "ClearState", 69);
    abi.assertVtableSlot(ID3D10DeviceVtbl, "Flush", 70);
    abi.assertVtableSlot(ID3D10DeviceVtbl, "CreateBuffer", 71);
    abi.assertVtableSlot(ID3D10DeviceVtbl, "CreateTexture2D", 73);
    abi.assertVtableSlot(ID3D10DeviceVtbl, "CreateRenderTargetView", 76);
    abi.assertVtableSlot(ID3D10DeviceVtbl, "CreateInputLayout", 78);
    abi.assertVtableSlot(ID3D10DeviceVtbl, "CreateVertexShader", 79);
    abi.assertVtableSlot(ID3D10DeviceVtbl, "CreatePixelShader", 82);
    abi.assertVtableSlot(ID3D10DeviceVtbl, "CreateBlendState", 83);
    abi.assertVtableSlot(ID3D10DeviceVtbl, "CreateSamplerState", 86);
    abi.assertVtableSlot(ID3D10DeviceVtbl, "CheckFormatSupport", 90);
    abi.assertVtableSlot(ID3D10DeviceVtbl, "GetCreationFlags", 94);
    abi.assertVtableSlot(ID3D10DeviceVtbl, "GetTextFilterSize", 97);

    abi.assertVtableCount(ID3D10Device1Vtbl, 101);
    abi.assertVtableSlot(ID3D10Device1Vtbl, "GetTextFilterSize", 97);
    abi.assertVtableSlot(ID3D10Device1Vtbl, "CreateShaderResourceView1", 98);
    abi.assertVtableSlot(ID3D10Device1Vtbl, "CreateBlendState1", 99);
    abi.assertVtableSlot(ID3D10Device1Vtbl, "GetFeatureLevel", 100);

    abi.assertVtableCount(ID3D10BufferVtbl, 13);
    abi.assertVtableSlot(ID3D10BufferVtbl, "GetType", 7);
    abi.assertVtableSlot(ID3D10BufferVtbl, "Map", 10);
    abi.assertVtableSlot(ID3D10BufferVtbl, "Unmap", 11);
    abi.assertVtableSlot(ID3D10BufferVtbl, "GetDesc", 12);

    abi.assertVtableCount(ID3D10Texture2DVtbl, 13);
    abi.assertVtableSlot(ID3D10Texture2DVtbl, "Map", 10);
    abi.assertVtableSlot(ID3D10Texture2DVtbl, "Unmap", 11);
    abi.assertVtableSlot(ID3D10Texture2DVtbl, "GetDesc", 12);

    abi.assertVtableCount(ID3D10ViewVtbl, 10);
    abi.assertVtableSlot(ID3D10ViewVtbl, "GetResource", 7);
    abi.assertVtableSlot(ID3D10ViewVtbl, "GetDesc", 8);
    abi.assertVtableSlot(ID3D10ViewVtbl, "GetDesc1", 9);

    abi.assertVtableCount(ID3D10DeviceChildVtbl, 7);
    abi.assertVtableCount(ID3D10StateVtbl, 9);
    abi.assertVtableSlot(ID3D10StateVtbl, "GetDesc", 7);
    abi.assertVtableSlot(ID3D10StateVtbl, "GetDesc1", 8);
}

const D3D10_WRAPPER_MAGIC: u32 = 0xD310_B177;

const WrapperKind = enum(u32) {
    buffer = 1,
    texture2d = 2,
    view = 3,
    shader = 4,
    state = 5,
};

const WrapperHeader = extern struct {
    lpVtbl: usize,
    magic: u32,
    kind: WrapperKind,
};

fn unwrapResource(raw: ?*anyopaque) ?*anyopaque {
    const p = raw orelse return null;
    const hdr: *const WrapperHeader = @ptrCast(@alignCast(p));
    if (hdr.magic == D3D10_WRAPPER_MAGIC) {
        return switch (hdr.kind) {
            .buffer => @as(*D3D10Buffer, @ptrCast(@alignCast(p))).inner,
            .texture2d => @as(*D3D10Texture2D, @ptrCast(@alignCast(p))).inner,
            else => p,
        };
    }
    return p;
}

fn unwrapView(raw: ?*anyopaque) ?*anyopaque {
    const p = raw orelse return null;
    const hdr: *const WrapperHeader = @ptrCast(@alignCast(p));
    if (hdr.magic == D3D10_WRAPPER_MAGIC and hdr.kind == .view) {
        return @as(*D3D10View, @ptrCast(@alignCast(p))).inner;
    }
    return p;
}

fn unwrapShader(raw: ?*anyopaque) ?*anyopaque {
    const p = raw orelse return null;
    const hdr: *const WrapperHeader = @ptrCast(@alignCast(p));
    if (hdr.magic == D3D10_WRAPPER_MAGIC and hdr.kind == .shader) {
        return @as(*D3D10Shader, @ptrCast(@alignCast(p))).inner;
    }
    return p;
}

fn unwrapState(raw: ?*anyopaque) ?*anyopaque {
    const p = raw orelse return null;
    const hdr: *const WrapperHeader = @ptrCast(@alignCast(p));
    if (hdr.magic == D3D10_WRAPPER_MAGIC and hdr.kind == .state) {
        return @as(*D3D10StateObject, @ptrCast(@alignCast(p))).inner;
    }
    return p;
}

/// Translates D3D10_BLEND_DESC into D3D11_BLEND_DESC (via freestanding H d3d10_core.hln).
pub fn translateBlendDesc(src: *const d3d10.D3D10_BLEND_DESC) d3d11_types.D3D11_BLEND_DESC {
    var dst = d3d11_types.D3D11_BLEND_DESC{
        .AlphaToCoverageEnable = src.AlphaToCoverageEnable,
        .IndependentBlendEnable = 0,
    };
    const scalars = d3d10_h.D3d10BlendScalarDesc{
        .alpha_to_coverage = src.AlphaToCoverageEnable,
        .src_blend = src.SrcBlend,
        .dest_blend = src.DestBlend,
        .blend_op = src.BlendOp,
        .src_blend_alpha = src.SrcBlendAlpha,
        .dest_blend_alpha = src.DestBlendAlpha,
        .blend_op_alpha = src.BlendOpAlpha,
    };
    const out_rts: [*c]d3d10_h.D3d11RtBlendRaw = @ptrCast(&dst.RenderTarget);
    dst.IndependentBlendEnable = d3d10_h.d3d10_core_h__d3d10_translate_blend_desc(
        scalars,
        @constCast(&src.BlendEnable),
        @constCast(&src.RenderTargetWriteMask),
        out_rts,
    );
    return dst;
}

/// Translates D3D10_BLEND_DESC1 into D3D11_BLEND_DESC (via freestanding H d3d10_core.hln).
pub fn translateBlendDesc1(src: *const d3d10.D3D10_BLEND_DESC1) d3d11_types.D3D11_BLEND_DESC {
    var dst = d3d11_types.D3D11_BLEND_DESC{
        .AlphaToCoverageEnable = src.AlphaToCoverageEnable,
        .IndependentBlendEnable = src.IndependentBlendEnable,
    };
    const src_rts: [*c]d3d10_h.D3d11RtBlendRaw = @ptrCast(@constCast(&src.RenderTarget));
    const out_rts: [*c]d3d10_h.D3d11RtBlendRaw = @ptrCast(&dst.RenderTarget);
    d3d10_h.d3d10_core_h__d3d10_translate_blend_desc1_rts(src_rts, out_rts);
    return dst;
}

fn translateBufferDesc(src: *const d3d10.D3D10_BUFFER_DESC) d3d11_types.D3D11_BUFFER_DESC {
    const r = d3d10_h.d3d10_core_h__d3d10_translate_buffer_desc(.{
        .byte_width = src.ByteWidth,
        .usage = @intFromEnum(src.Usage),
        .bind_flags = src.BindFlags,
        .cpu_access_flags = src.CPUAccessFlags,
        .misc_flags = src.MiscFlags,
    });
    return .{
        .ByteWidth = r.byte_width,
        .Usage = @enumFromInt(r.usage),
        .BindFlags = r.bind_flags,
        .CPUAccessFlags = r.cpu_access_flags,
        .MiscFlags = r.misc_flags,
        .StructureByteStride = r.structure_byte_stride,
    };
}

fn translateTexture2DDesc(src: *const d3d10.D3D10_TEXTURE2D_DESC) d3d11_types.D3D11_TEXTURE2D_DESC {
    const r = d3d10_h.d3d10_core_h__d3d10_translate_tex2d_desc(.{
        .width = src.Width,
        .height = src.Height,
        .mip_levels = src.MipLevels,
        .array_size = src.ArraySize,
        .format = @intFromEnum(src.Format),
        .sample_count = src.SampleDesc.Count,
        .sample_quality = src.SampleDesc.Quality,
        .usage = @intFromEnum(src.Usage),
        .bind_flags = src.BindFlags,
        .cpu_access_flags = src.CPUAccessFlags,
        .misc_flags = src.MiscFlags,
    });
    return .{
        .Width = r.width,
        .Height = r.height,
        .MipLevels = r.mip_levels,
        .ArraySize = r.array_size,
        .Format = @enumFromInt(r.format),
        .SampleDesc = .{ .Count = r.sample_count, .Quality = r.sample_quality },
        .Usage = @enumFromInt(r.usage),
        .BindFlags = r.bind_flags,
        .CPUAccessFlags = r.cpu_access_flags,
        .MiscFlags = r.misc_flags,
    };
}

fn translateSubresourceData(src: ?*const d3d10.D3D10_SUBRESOURCE_DATA) ?d3d11_types.D3D11_SUBRESOURCE_DATA {
    const s = src orelse return null;
    return .{
        .pSysMem = s.pSysMem,
        .SysMemPitch = s.SysMemPitch,
        .SysMemSlicePitch = s.SysMemSlicePitch,
    };
}

fn translateBox(src: ?*const d3d10.D3D10_BOX) ?d3d11_types.D3D11_BOX {
    const b = src orelse return null;
    return .{
        .left = b.left,
        .top = b.top,
        .front = b.front,
        .right = b.right,
        .bottom = b.bottom,
        .back = b.back,
    };
}

/// D3D10 Buffer wrapper implementing ID3D10Buffer::Map / Unmap / GetDesc over Bitters d3d11.resources.Buffer.
pub const D3D10Buffer = extern struct {
    lpVtbl: *const ID3D10BufferVtbl = &d3d10_buffer_vtbl,
    magic: u32 = D3D10_WRAPPER_MAGIC,
    kind: WrapperKind = .buffer,
    refs: abi.ComRefCount = .{},
    inner: *d3d11_res.Buffer,
    owner_dev: ?*Device = null,
    desc: d3d10.D3D10_BUFFER_DESC = .{},

    pub fn create(owner_dev: ?*Device, inner: *d3d11_res.Buffer, desc: d3d10.D3D10_BUFFER_DESC) ?*D3D10Buffer {
        const self = std.heap.page_allocator.create(D3D10Buffer) catch return null;
        if (owner_dev) |d| _ = d.refs.addRef();
        self.* = .{
            .inner = inner,
            .owner_dev = owner_dev,
            .desc = desc,
        };
        return self;
    }

    fn fromOpaque(p: *anyopaque) *D3D10Buffer {
        return @ptrCast(@alignCast(p));
    }

    fn qi(self_raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (riid.eql(abi.IID.IUnknown) or
            riid.eql(d3d10.IID_ID3D10DeviceChild) or
            riid.eql(d3d10.IID_ID3D10Resource) or
            riid.eql(d3d10.IID_ID3D10Buffer))
        {
            _ = self.refs.addRef();
            ppv.* = self;
            return HResult.S_OK;
        }
        if (riid.eql(abi.IID.ID3D11Resource) or riid.eql(abi.IID.ID3D11Buffer)) {
            return self.inner.lpVtbl.QueryInterface(self.inner, riid, ppv);
        }
        ppv.* = null;
        return HResult.E_NOINTERFACE;
    }

    fn addRef(self_raw: *anyopaque) callconv(win_cc) u32 {
        return fromOpaque(self_raw).refs.addRef();
    }

    pub fn release(self_raw: *anyopaque) callconv(win_cc) u32 {
        const self = fromOpaque(self_raw);
        const rem = self.refs.release();
        if (rem == 0) {
            _ = self.inner.lpVtbl.Release(self.inner);
            if (self.owner_dev) |d| _ = Device.release(d);
            std.heap.page_allocator.destroy(self);
        }
        return rem;
    }

    fn getDevice(self_raw: *anyopaque, out: *?*anyopaque) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        if (self.owner_dev) |d| {
            _ = d.refs.addRef();
            out.* = d;
        } else {
            out.* = null;
        }
    }

    fn getPriv(self_raw: *anyopaque, guid: *const abi.Guid, size: *u32, data: ?*anyopaque) callconv(win_cc) i32 {
        const inner = fromOpaque(self_raw).inner;
        return inner.lpVtbl.GetPrivateData(inner, guid, size, data);
    }

    fn setPriv(self_raw: *anyopaque, guid: *const abi.Guid, size: u32, data: ?*const anyopaque) callconv(win_cc) i32 {
        const inner = fromOpaque(self_raw).inner;
        return inner.lpVtbl.SetPrivateData(inner, guid, size, data);
    }

    fn setPrivIface(self_raw: *anyopaque, guid: *const abi.Guid, data: ?*const anyopaque) callconv(win_cc) i32 {
        const inner = fromOpaque(self_raw).inner;
        return inner.lpVtbl.SetPrivateDataInterface(inner, guid, data);
    }

    fn getType(_: *anyopaque, out: *d3d10.D3D10_RESOURCE_DIMENSION) callconv(win_cc) void {
        out.* = .BUFFER;
    }

    fn setEvict(self_raw: *anyopaque, prio: u32) callconv(win_cc) void {
        const inner = fromOpaque(self_raw).inner;
        inner.lpVtbl.SetEvictionPriority(inner, prio);
    }

    fn getEvict(self_raw: *anyopaque) callconv(win_cc) u32 {
        const inner = fromOpaque(self_raw).inner;
        return inner.lpVtbl.GetEvictionPriority(inner);
    }

    fn map(self_raw: *anyopaque, map_type: d3d10.D3D10_MAP, map_flags: u32, pp_data: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (self.owner_dev) |dev| {
            if (dev.inner_ctx) |ctx| {
                var mapped = d3d11_types.D3D11_MAPPED_SUBRESOURCE{};
                const hr = ctx.lpVtbl.Map(ctx, self.inner, 0, @enumFromInt(@intFromEnum(map_type)), map_flags, &mapped);
                if (HResult.succeeded(hr)) {
                    pp_data.* = mapped.pData;
                } else {
                    pp_data.* = null;
                }
                return hr;
            }
        }
        if (map_type != .READ) self.inner.gpu_dirty = true;
        pp_data.* = self.inner.data_ptr;
        return HResult.S_OK;
    }

    fn unmap(self_raw: *anyopaque) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        if (self.owner_dev) |dev| {
            if (dev.inner_ctx) |ctx| {
                ctx.lpVtbl.Unmap(ctx, self.inner, 0);
                return;
            }
        }
        self.inner.gpu_dirty = true;
    }

    fn getDesc(self_raw: *anyopaque, out: *d3d10.D3D10_BUFFER_DESC) callconv(win_cc) void {
        out.* = fromOpaque(self_raw).desc;
    }
};

const d3d10_buffer_vtbl = ID3D10BufferVtbl{
    .QueryInterface = D3D10Buffer.qi,
    .AddRef = D3D10Buffer.addRef,
    .Release = D3D10Buffer.release,
    .GetDevice = D3D10Buffer.getDevice,
    .GetPrivateData = D3D10Buffer.getPriv,
    .SetPrivateData = D3D10Buffer.setPriv,
    .SetPrivateDataInterface = D3D10Buffer.setPrivIface,
    .GetType = D3D10Buffer.getType,
    .SetEvictionPriority = D3D10Buffer.setEvict,
    .GetEvictionPriority = D3D10Buffer.getEvict,
    .Map = D3D10Buffer.map,
    .Unmap = D3D10Buffer.unmap,
    .GetDesc = D3D10Buffer.getDesc,
};

/// D3D10 Texture2D wrapper implementing ID3D10Texture2D::Map / Unmap / GetDesc over Bitters d3d11.resources.Texture2D.
pub const D3D10Texture2D = extern struct {
    lpVtbl: *const ID3D10Texture2DVtbl = &d3d10_tex2d_vtbl,
    magic: u32 = D3D10_WRAPPER_MAGIC,
    kind: WrapperKind = .texture2d,
    refs: abi.ComRefCount = .{},
    inner: *d3d11_res.Texture2D,
    owner_dev: ?*Device = null,
    desc: d3d10.D3D10_TEXTURE2D_DESC = .{},

    pub fn create(owner_dev: ?*Device, inner: *d3d11_res.Texture2D, desc: d3d10.D3D10_TEXTURE2D_DESC) ?*D3D10Texture2D {
        const self = std.heap.page_allocator.create(D3D10Texture2D) catch return null;
        if (owner_dev) |d| _ = d.refs.addRef();
        self.* = .{
            .inner = inner,
            .owner_dev = owner_dev,
            .desc = desc,
        };
        return self;
    }

    pub fn slice(self: *D3D10Texture2D) []u8 {
        return self.inner.slice();
    }

    fn fromOpaque(p: *anyopaque) *D3D10Texture2D {
        return @ptrCast(@alignCast(p));
    }

    fn qi(self_raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (riid.eql(abi.IID.IUnknown) or
            riid.eql(d3d10.IID_ID3D10DeviceChild) or
            riid.eql(d3d10.IID_ID3D10Resource) or
            riid.eql(d3d10.IID_ID3D10Texture2D))
        {
            _ = self.refs.addRef();
            ppv.* = self;
            return HResult.S_OK;
        }
        if (riid.eql(abi.IID.ID3D11Resource) or riid.eql(abi.IID.ID3D11Texture2D)) {
            return self.inner.lpVtbl.QueryInterface(self.inner, riid, ppv);
        }
        ppv.* = null;
        return HResult.E_NOINTERFACE;
    }

    fn addRef(self_raw: *anyopaque) callconv(win_cc) u32 {
        return fromOpaque(self_raw).refs.addRef();
    }

    pub fn release(self_raw: *anyopaque) callconv(win_cc) u32 {
        const self = fromOpaque(self_raw);
        const rem = self.refs.release();
        if (rem == 0) {
            _ = self.inner.lpVtbl.Release(self.inner);
            if (self.owner_dev) |d| _ = Device.release(d);
            std.heap.page_allocator.destroy(self);
        }
        return rem;
    }

    fn getDevice(self_raw: *anyopaque, out: *?*anyopaque) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        if (self.owner_dev) |d| {
            _ = d.refs.addRef();
            out.* = d;
        } else {
            out.* = null;
        }
    }

    fn getPriv(self_raw: *anyopaque, guid: *const abi.Guid, size: *u32, data: ?*anyopaque) callconv(win_cc) i32 {
        const inner = fromOpaque(self_raw).inner;
        return inner.lpVtbl.GetPrivateData(inner, guid, size, data);
    }

    fn setPriv(self_raw: *anyopaque, guid: *const abi.Guid, size: u32, data: ?*const anyopaque) callconv(win_cc) i32 {
        const inner = fromOpaque(self_raw).inner;
        return inner.lpVtbl.SetPrivateData(inner, guid, size, data);
    }

    fn setPrivIface(self_raw: *anyopaque, guid: *const abi.Guid, data: ?*const anyopaque) callconv(win_cc) i32 {
        const inner = fromOpaque(self_raw).inner;
        return inner.lpVtbl.SetPrivateDataInterface(inner, guid, data);
    }

    fn getType(_: *anyopaque, out: *d3d10.D3D10_RESOURCE_DIMENSION) callconv(win_cc) void {
        out.* = .TEXTURE2D;
    }

    fn setEvict(self_raw: *anyopaque, prio: u32) callconv(win_cc) void {
        const inner = fromOpaque(self_raw).inner;
        inner.lpVtbl.SetEvictionPriority(inner, prio);
    }

    fn getEvict(self_raw: *anyopaque) callconv(win_cc) u32 {
        const inner = fromOpaque(self_raw).inner;
        return inner.lpVtbl.GetEvictionPriority(inner);
    }

    fn map(self_raw: *anyopaque, subresource: u32, map_type: d3d10.D3D10_MAP, map_flags: u32, out_mapped: *d3d10.D3D10_MAPPED_TEXTURE2D) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (self.owner_dev) |dev| {
            if (dev.inner_ctx) |ctx| {
                var mapped = d3d11_types.D3D11_MAPPED_SUBRESOURCE{};
                const hr = ctx.lpVtbl.Map(ctx, self.inner, subresource, @enumFromInt(@intFromEnum(map_type)), map_flags, &mapped);
                if (HResult.succeeded(hr)) {
                    out_mapped.* = .{
                        .pData = mapped.pData,
                        .RowPitch = mapped.RowPitch,
                    };
                } else {
                    out_mapped.* = .{};
                }
                return hr;
            }
        }
        out_mapped.* = .{
            .pData = self.inner.data_ptr,
            .RowPitch = self.inner.row_pitch,
        };
        return HResult.S_OK;
    }

    fn unmap(self_raw: *anyopaque, subresource: u32) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        if (self.owner_dev) |dev| {
            if (dev.inner_ctx) |ctx| {
                ctx.lpVtbl.Unmap(ctx, self.inner, subresource);
                return;
            }
        }
        self.inner.has_contents = true;
        self.inner.gpu_dirty = true;
        self.inner.cpu_stale = false;
    }

    fn getDesc(self_raw: *anyopaque, out: *d3d10.D3D10_TEXTURE2D_DESC) callconv(win_cc) void {
        out.* = fromOpaque(self_raw).desc;
    }
};

const d3d10_tex2d_vtbl = ID3D10Texture2DVtbl{
    .QueryInterface = D3D10Texture2D.qi,
    .AddRef = D3D10Texture2D.addRef,
    .Release = D3D10Texture2D.release,
    .GetDevice = D3D10Texture2D.getDevice,
    .GetPrivateData = D3D10Texture2D.getPriv,
    .SetPrivateData = D3D10Texture2D.setPriv,
    .SetPrivateDataInterface = D3D10Texture2D.setPrivIface,
    .GetType = D3D10Texture2D.getType,
    .SetEvictionPriority = D3D10Texture2D.setEvict,
    .GetEvictionPriority = D3D10Texture2D.getEvict,
    .Map = D3D10Texture2D.map,
    .Unmap = D3D10Texture2D.unmap,
    .GetDesc = D3D10Texture2D.getDesc,
};

/// D3D10 View wrapper (RTV, DSV, SRV, SRV1) over Bitters d3d11.resources.View.
pub const D3D10View = extern struct {
    lpVtbl: *const ID3D10ViewVtbl = &d3d10_view_vtbl,
    magic: u32 = D3D10_WRAPPER_MAGIC,
    kind: WrapperKind = .view,
    refs: abi.ComRefCount = .{},
    view_kind: d3d11_res.ViewKind = .rtv,
    inner: *d3d11_res.View,
    owner_dev: ?*Device = null,
    resource_unk: ?*abi.IUnknown = null,
    rtv_desc: d3d10.D3D10_RENDER_TARGET_VIEW_DESC = .{},
    dsv_desc: d3d10.D3D10_DEPTH_STENCIL_VIEW_DESC = .{},
    srv_desc: d3d10.D3D10_SHADER_RESOURCE_VIEW_DESC = .{},

    pub fn create(
        owner_dev: ?*Device,
        view_kind: d3d11_res.ViewKind,
        inner: *d3d11_res.View,
        resource_raw: ?*anyopaque,
    ) ?*D3D10View {
        const self = std.heap.page_allocator.create(D3D10View) catch return null;
        if (owner_dev) |d| _ = d.refs.addRef();
        const res_unk: ?*abi.IUnknown = if (resource_raw) |r| @ptrCast(@alignCast(r)) else null;
        if (res_unk) |u| _ = u.lpVtbl.AddRef(u);
        self.* = .{
            .view_kind = view_kind,
            .inner = inner,
            .owner_dev = owner_dev,
            .resource_unk = res_unk,
        };
        return self;
    }

    fn fromOpaque(p: *anyopaque) *D3D10View {
        return @ptrCast(@alignCast(p));
    }

    fn qi(self_raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        const match = riid.eql(abi.IID.IUnknown) or
            riid.eql(d3d10.IID_ID3D10DeviceChild) or
            riid.eql(d3d10.IID_ID3D10View) or
            switch (self.view_kind) {
                .rtv => riid.eql(d3d10.IID_ID3D10RenderTargetView),
                .dsv => riid.eql(d3d10.IID_ID3D10DepthStencilView),
                .srv => riid.eql(d3d10.IID_ID3D10ShaderResourceView) or riid.eql(d3d10.IID_ID3D10ShaderResourceView1),
                .uav => false,
            };
        if (match) {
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

    pub fn release(self_raw: *anyopaque) callconv(win_cc) u32 {
        const self = fromOpaque(self_raw);
        const rem = self.refs.release();
        if (rem == 0) {
            if (self.resource_unk) |u| _ = u.lpVtbl.Release(u);
            _ = self.inner.lpVtbl.Release(self.inner);
            if (self.owner_dev) |d| _ = Device.release(d);
            std.heap.page_allocator.destroy(self);
        }
        return rem;
    }

    fn getDevice(self_raw: *anyopaque, out: *?*anyopaque) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        if (self.owner_dev) |d| {
            _ = d.refs.addRef();
            out.* = d;
        } else {
            out.* = null;
        }
    }

    fn getPriv(_: *anyopaque, _: *const abi.Guid, _: *u32, _: ?*anyopaque) callconv(win_cc) i32 {
        return HResult.DXGI_ERROR_NOT_FOUND;
    }
    fn setPriv(_: *anyopaque, _: *const abi.Guid, _: u32, _: ?*const anyopaque) callconv(win_cc) i32 {
        return HResult.S_OK;
    }
    fn setPrivIface(_: *anyopaque, _: *const abi.Guid, _: ?*const anyopaque) callconv(win_cc) i32 {
        return HResult.S_OK;
    }

    fn getResource(self_raw: *anyopaque, out: *?*anyopaque) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        if (self.resource_unk) |u| {
            _ = u.lpVtbl.AddRef(u);
            out.* = u;
        } else {
            out.* = null;
        }
    }

    fn getDesc(self_raw: *anyopaque, out_raw: *anyopaque) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        switch (self.view_kind) {
            .rtv => @as(*d3d10.D3D10_RENDER_TARGET_VIEW_DESC, @ptrCast(@alignCast(out_raw))).* = self.rtv_desc,
            .dsv => @as(*d3d10.D3D10_DEPTH_STENCIL_VIEW_DESC, @ptrCast(@alignCast(out_raw))).* = self.dsv_desc,
            .srv => @as(*d3d10.D3D10_SHADER_RESOURCE_VIEW_DESC, @ptrCast(@alignCast(out_raw))).* = self.srv_desc,
            .uav => {},
        }
    }

    fn getDesc1(self_raw: *anyopaque, out: *d3d10.D3D10_SHADER_RESOURCE_VIEW_DESC1) callconv(win_cc) void {
        out.* = fromOpaque(self_raw).srv_desc;
    }
};

const d3d10_view_vtbl = ID3D10ViewVtbl{
    .QueryInterface = D3D10View.qi,
    .AddRef = D3D10View.addRef,
    .Release = D3D10View.release,
    .GetDevice = D3D10View.getDevice,
    .GetPrivateData = D3D10View.getPriv,
    .SetPrivateData = D3D10View.setPriv,
    .SetPrivateDataInterface = D3D10View.setPrivIface,
    .GetResource = D3D10View.getResource,
    .GetDesc = D3D10View.getDesc,
    .GetDesc1 = D3D10View.getDesc1,
};

/// D3D10 Shader wrapper (ID3D10VertexShader / ID3D10PixelShader) over Bitters d3d11.resources.Shader.
pub const D3D10Shader = extern struct {
    lpVtbl: *const ID3D10DeviceChildVtbl = &d3d10_shader_vtbl,
    magic: u32 = D3D10_WRAPPER_MAGIC,
    kind: WrapperKind = .shader,
    refs: abi.ComRefCount = .{},
    shader_kind: d3d11_res.ShaderKind = .vertex,
    inner: *d3d11_res.Shader,
    owner_dev: ?*Device = null,

    pub fn create(owner_dev: ?*Device, shader_kind: d3d11_res.ShaderKind, inner: *d3d11_res.Shader) ?*D3D10Shader {
        const self = std.heap.page_allocator.create(D3D10Shader) catch return null;
        if (owner_dev) |d| _ = d.refs.addRef();
        self.* = .{
            .shader_kind = shader_kind,
            .inner = inner,
            .owner_dev = owner_dev,
        };
        return self;
    }

    pub fn spirvWords(self: *const D3D10Shader) []const u32 {
        return self.inner.spirvWords();
    }

    fn fromOpaque(p: *anyopaque) *D3D10Shader {
        return @ptrCast(@alignCast(p));
    }

    fn qi(self_raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        const match = riid.eql(abi.IID.IUnknown) or
            riid.eql(d3d10.IID_ID3D10DeviceChild) or
            switch (self.shader_kind) {
                .vertex => riid.eql(d3d10.IID_ID3D10VertexShader),
                .pixel => riid.eql(d3d10.IID_ID3D10PixelShader),
                .compute, .geometry, .hull, .domain => false,
            };
        if (match) {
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

    pub fn release(self_raw: *anyopaque) callconv(win_cc) u32 {
        const self = fromOpaque(self_raw);
        const rem = self.refs.release();
        if (rem == 0) {
            _ = self.inner.lpVtbl.Release(self.inner);
            if (self.owner_dev) |d| _ = Device.release(d);
            std.heap.page_allocator.destroy(self);
        }
        return rem;
    }

    fn getDevice(self_raw: *anyopaque, out: *?*anyopaque) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        if (self.owner_dev) |d| {
            _ = d.refs.addRef();
            out.* = d;
        } else {
            out.* = null;
        }
    }

    fn getPriv(_: *anyopaque, _: *const abi.Guid, _: *u32, _: ?*anyopaque) callconv(win_cc) i32 {
        return HResult.DXGI_ERROR_NOT_FOUND;
    }
    fn setPriv(_: *anyopaque, _: *const abi.Guid, _: u32, _: ?*const anyopaque) callconv(win_cc) i32 {
        return HResult.S_OK;
    }
    fn setPrivIface(_: *anyopaque, _: *const abi.Guid, _: ?*const anyopaque) callconv(win_cc) i32 {
        return HResult.S_OK;
    }
};

const d3d10_shader_vtbl = ID3D10DeviceChildVtbl{
    .QueryInterface = D3D10Shader.qi,
    .AddRef = D3D10Shader.addRef,
    .Release = D3D10Shader.release,
    .GetDevice = D3D10Shader.getDevice,
    .GetPrivateData = D3D10Shader.getPriv,
    .SetPrivateData = D3D10Shader.setPriv,
    .SetPrivateDataInterface = D3D10Shader.setPrivIface,
};

/// D3D10 StateObject wrapper (InputLayout, BlendState/1, DepthStencilState, RasterizerState, SamplerState).
pub const D3D10StateObject = extern struct {
    lpVtbl: *const ID3D10StateVtbl = &d3d10_state_vtbl,
    magic: u32 = D3D10_WRAPPER_MAGIC,
    kind: WrapperKind = .state,
    refs: abi.ComRefCount = .{},
    state_kind: d3d11_res.StateKind = .rasterizer,
    inner: *d3d11_res.StateObject,
    owner_dev: ?*Device = null,
    blend_desc: d3d10.D3D10_BLEND_DESC = .{},
    blend_desc1: d3d10.D3D10_BLEND_DESC1 = .{},
    ds_desc: d3d10.D3D10_DEPTH_STENCIL_DESC = .{},
    rs_desc: d3d10.D3D10_RASTERIZER_DESC = .{},
    sampler_desc: d3d10.D3D10_SAMPLER_DESC = .{},

    pub fn create(owner_dev: ?*Device, state_kind: d3d11_res.StateKind, inner: *d3d11_res.StateObject) ?*D3D10StateObject {
        const self = std.heap.page_allocator.create(D3D10StateObject) catch return null;
        if (owner_dev) |d| _ = d.refs.addRef();
        self.* = .{
            .state_kind = state_kind,
            .inner = inner,
            .owner_dev = owner_dev,
        };
        return self;
    }

    fn fromOpaque(p: *anyopaque) *D3D10StateObject {
        return @ptrCast(@alignCast(p));
    }

    fn qi(self_raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        const match = riid.eql(abi.IID.IUnknown) or
            riid.eql(d3d10.IID_ID3D10DeviceChild) or
            switch (self.state_kind) {
                .blend => riid.eql(d3d10.IID_ID3D10BlendState) or riid.eql(d3d10.IID_ID3D10BlendState1),
                .depth_stencil => riid.eql(d3d10.IID_ID3D10DepthStencilState),
                .rasterizer => riid.eql(d3d10.IID_ID3D10RasterizerState),
                .sampler => riid.eql(d3d10.IID_ID3D10SamplerState),
                .input_layout => riid.eql(d3d10.IID_ID3D10InputLayout),
            };
        if (match) {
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

    pub fn release(self_raw: *anyopaque) callconv(win_cc) u32 {
        const self = fromOpaque(self_raw);
        const rem = self.refs.release();
        if (rem == 0) {
            _ = self.inner.lpVtbl.Release(self.inner);
            if (self.owner_dev) |d| _ = Device.release(d);
            std.heap.page_allocator.destroy(self);
        }
        return rem;
    }

    fn getDevice(self_raw: *anyopaque, out: *?*anyopaque) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        if (self.owner_dev) |d| {
            _ = d.refs.addRef();
            out.* = d;
        } else {
            out.* = null;
        }
    }

    fn getPriv(_: *anyopaque, _: *const abi.Guid, _: *u32, _: ?*anyopaque) callconv(win_cc) i32 {
        return HResult.DXGI_ERROR_NOT_FOUND;
    }
    fn setPriv(_: *anyopaque, _: *const abi.Guid, _: u32, _: ?*const anyopaque) callconv(win_cc) i32 {
        return HResult.S_OK;
    }
    fn setPrivIface(_: *anyopaque, _: *const abi.Guid, _: ?*const anyopaque) callconv(win_cc) i32 {
        return HResult.S_OK;
    }

    fn getDesc(self_raw: *anyopaque, out_raw: *anyopaque) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        switch (self.state_kind) {
            .blend => @as(*d3d10.D3D10_BLEND_DESC, @ptrCast(@alignCast(out_raw))).* = self.blend_desc,
            .depth_stencil => @as(*d3d10.D3D10_DEPTH_STENCIL_DESC, @ptrCast(@alignCast(out_raw))).* = self.ds_desc,
            .rasterizer => @as(*d3d10.D3D10_RASTERIZER_DESC, @ptrCast(@alignCast(out_raw))).* = self.rs_desc,
            .sampler => @as(*d3d10.D3D10_SAMPLER_DESC, @ptrCast(@alignCast(out_raw))).* = self.sampler_desc,
            .input_layout => {},
        }
    }

    fn getDesc1(self_raw: *anyopaque, out: *d3d10.D3D10_BLEND_DESC1) callconv(win_cc) void {
        out.* = fromOpaque(self_raw).blend_desc1;
    }
};

const d3d10_state_vtbl = ID3D10StateVtbl{
    .QueryInterface = D3D10StateObject.qi,
    .AddRef = D3D10StateObject.addRef,
    .Release = D3D10StateObject.release,
    .GetDevice = D3D10StateObject.getDevice,
    .GetPrivateData = D3D10StateObject.getPriv,
    .SetPrivateData = D3D10StateObject.setPriv,
    .SetPrivateDataInterface = D3D10StateObject.setPrivIface,
    .GetDesc = D3D10StateObject.getDesc,
    .GetDesc1 = D3D10StateObject.getDesc1,
};

/// Embedded IDXGIDevice / IDXGIDevice1 / IDXGIDevice2 / IDXGIDevice3 subobject on D3D10 Device,
/// forwarding DXGI operations to the inner Bitters D3D11 Device while maintaining COM identity.
pub const DxgiDeviceSub = extern struct {
    lpVtbl: *const d3d11_dev.IDXGIDevice3Vtbl = &d3d10_dxgi_device_vtbl,

    fn owner(self_raw: *anyopaque) *Device {
        const sub: *DxgiDeviceSub = @ptrCast(@alignCast(self_raw));
        return @fieldParentPtr("dxgi_iface", sub);
    }

    fn innerDxgi(self_raw: *anyopaque) *d3d11_dev.DxgiDeviceSub {
        return &owner(self_raw).inner_dev.dxgi_iface;
    }

    fn qi(self_raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        return Device.qi(owner(self_raw), riid, ppv);
    }
    fn addRef(self_raw: *anyopaque) callconv(win_cc) u32 {
        return Device.addRef(owner(self_raw));
    }
    fn release(self_raw: *anyopaque) callconv(win_cc) u32 {
        return Device.release(owner(self_raw));
    }
    fn setPrivateData(self_raw: *anyopaque, g: *const abi.Guid, s: u32, d: ?*const anyopaque) callconv(win_cc) i32 {
        const sub = innerDxgi(self_raw);
        return sub.lpVtbl.SetPrivateData(sub, g, s, d);
    }
    fn setPrivateDataInterface(self_raw: *anyopaque, g: *const abi.Guid, d: ?*const anyopaque) callconv(win_cc) i32 {
        const sub = innerDxgi(self_raw);
        return sub.lpVtbl.SetPrivateDataInterface(sub, g, d);
    }
    fn getPrivateData(self_raw: *anyopaque, g: *const abi.Guid, s: *u32, d: ?*anyopaque) callconv(win_cc) i32 {
        const sub = innerDxgi(self_raw);
        return sub.lpVtbl.GetPrivateData(sub, g, s, d);
    }
    fn getParent(self_raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const sub = innerDxgi(self_raw);
        return sub.lpVtbl.GetParent(sub, riid, ppv);
    }
    fn getAdapter(self_raw: *anyopaque, pp_adapter: *?*anyopaque) callconv(win_cc) i32 {
        const sub = innerDxgi(self_raw);
        return sub.lpVtbl.GetAdapter(sub, pp_adapter);
    }
    fn createSurface(self_raw: *anyopaque, a: ?*const anyopaque, b: u32, c: u32, d: ?*const anyopaque, out: *?*anyopaque) callconv(win_cc) i32 {
        const sub = innerDxgi(self_raw);
        return sub.lpVtbl.CreateSurface(sub, a, b, c, d, out);
    }
    fn queryResourceResidency(self_raw: *anyopaque, res: ?[*]const ?*anyopaque, status: ?[*]u32, num: u32) callconv(win_cc) i32 {
        const sub = innerDxgi(self_raw);
        return sub.lpVtbl.QueryResourceResidency(sub, res, status, num);
    }
    fn setGpuThreadPriority(self_raw: *anyopaque, prio: i32) callconv(win_cc) i32 {
        const sub = innerDxgi(self_raw);
        return sub.lpVtbl.SetGPUThreadPriority(sub, prio);
    }
    fn getGpuThreadPriority(self_raw: *anyopaque, out: *i32) callconv(win_cc) i32 {
        const sub = innerDxgi(self_raw);
        return sub.lpVtbl.GetGPUThreadPriority(sub, out);
    }
    fn setMaximumFrameLatency(self_raw: *anyopaque, lat: u32) callconv(win_cc) i32 {
        const sub = innerDxgi(self_raw);
        return sub.lpVtbl.SetMaximumFrameLatency(sub, lat);
    }
    fn getMaximumFrameLatency(self_raw: *anyopaque, out: *u32) callconv(win_cc) i32 {
        const sub = innerDxgi(self_raw);
        return sub.lpVtbl.GetMaximumFrameLatency(sub, out);
    }
    fn offerResources(self_raw: *anyopaque, num: u32, res: ?[*]const ?*anyopaque, prio: u32) callconv(win_cc) i32 {
        const sub = innerDxgi(self_raw);
        return sub.lpVtbl.OfferResources(sub, num, res, prio);
    }
    fn reclaimResources(self_raw: *anyopaque, num: u32, res: ?[*]const ?*anyopaque, disc: ?*i32) callconv(win_cc) i32 {
        const sub = innerDxgi(self_raw);
        return sub.lpVtbl.ReclaimResources(sub, num, res, disc);
    }
    fn enqueueSetEvent(self_raw: *anyopaque, ev: ?*anyopaque) callconv(win_cc) i32 {
        const sub = innerDxgi(self_raw);
        return sub.lpVtbl.EnqueueSetEvent(sub, ev);
    }
    fn trim(self_raw: *anyopaque) callconv(win_cc) void {
        const sub = innerDxgi(self_raw);
        sub.lpVtbl.Trim(sub);
    }
};

const d3d10_dxgi_device_vtbl = d3d11_dev.IDXGIDevice3Vtbl{
    .QueryInterface = DxgiDeviceSub.qi,
    .AddRef = DxgiDeviceSub.addRef,
    .Release = DxgiDeviceSub.release,
    .SetPrivateData = DxgiDeviceSub.setPrivateData,
    .SetPrivateDataInterface = DxgiDeviceSub.setPrivateDataInterface,
    .GetPrivateData = DxgiDeviceSub.getPrivateData,
    .GetParent = DxgiDeviceSub.getParent,
    .GetAdapter = DxgiDeviceSub.getAdapter,
    .CreateSurface = DxgiDeviceSub.createSurface,
    .QueryResourceResidency = DxgiDeviceSub.queryResourceResidency,
    .SetGPUThreadPriority = DxgiDeviceSub.setGpuThreadPriority,
    .GetGPUThreadPriority = DxgiDeviceSub.getGpuThreadPriority,
    .SetMaximumFrameLatency = DxgiDeviceSub.setMaximumFrameLatency,
    .GetMaximumFrameLatency = DxgiDeviceSub.getMaximumFrameLatency,
    .OfferResources = DxgiDeviceSub.offerResources,
    .ReclaimResources = DxgiDeviceSub.reclaimResources,
    .EnqueueSetEvent = DxgiDeviceSub.enqueueSetEvent,
    .Trim = DxgiDeviceSub.trim,
};

/// Embedded IBittersVulkanBridge subobject on D3D10 Device so DXGI SwapChain::GetBuffer
/// returns D3D10Texture2D-compatible backbuffers and Present flushes the real Vulkan GpuDevice.
pub const VulkanBridgeSub = extern struct {
    lpVtbl: *const abi.IBittersVulkanBridgeVtbl = &d3d10_vulkan_bridge_vtbl,

    fn owner(self_raw: *anyopaque) *Device {
        const sub: *VulkanBridgeSub = @ptrCast(@alignCast(self_raw));
        return @fieldParentPtr("bridge_iface", sub);
    }

    fn qi(self_raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        return Device.qi(owner(self_raw), riid, ppv);
    }
    fn addRef(self_raw: *anyopaque) callconv(win_cc) u32 {
        return Device.addRef(owner(self_raw));
    }
    fn release(self_raw: *anyopaque) callconv(win_cc) u32 {
        return Device.release(owner(self_raw));
    }

    fn createBackbufferTexture(
        self_raw: *anyopaque,
        width: u32,
        height: u32,
        dxgi_format: u32,
        sample_count: u32,
        sample_quality: u32,
        out_info: *abi.BittersBackbufferInfo,
    ) callconv(win_cc) i32 {
        const dev = owner(self_raw);
        const fmt: dxgi.DXGI_FORMAT = @enumFromInt(dxgi_format);
        const eff_fmt: dxgi.DXGI_FORMAT = if (fmt == .UNKNOWN) .B8G8R8A8_UNORM else fmt;
        const d10_desc = d3d10.D3D10_TEXTURE2D_DESC{
            .Width = @max(width, 1),
            .Height = @max(height, 1),
            .MipLevels = 1,
            .ArraySize = 1,
            .Format = eff_fmt,
            .SampleDesc = .{ .Count = @max(sample_count, 1), .Quality = sample_quality },
            .Usage = .DEFAULT,
            .BindFlags = d3d10.D3D10_BIND_FLAG.RENDER_TARGET,
        };
        const d11_desc = translateTexture2DDesc(&d10_desc);
        const inner_bb = d3d11_res.Texture2D.create(d11_desc, null) orelse {
            out_info.* = .{};
            return HResult.E_OUTOFMEMORY;
        };
        const wrapped_bb = D3D10Texture2D.create(dev, inner_bb, d10_desc) orelse {
            _ = d3d11_res.Texture2D.release(inner_bb);
            out_info.* = .{};
            return HResult.E_OUTOFMEMORY;
        };
        const is_rgba = inner_bb.desc.Format == .R8G8B8A8_UNORM or inner_bb.desc.Format == .R8G8B8A8_UNORM_SRGB;
        out_info.* = .{
            .texture_unk = @ptrCast(wrapped_bb),
            .pixels_ptr = inner_bb.slice().ptr,
            .pixels_len = inner_bb.slice().len,
            .row_pitch = inner_bb.row_pitch,
            .is_rgba = if (is_rgba) 1 else 0,
        };
        return HResult.S_OK;
    }

    fn flushForPresent(self_raw: *anyopaque, backbuffer_unk: ?*anyopaque) callconv(win_cc) void {
        const dev = owner(self_raw);
        const inner_bb = unwrapResource(backbuffer_unk);
        const br = &dev.inner_dev.bridge_iface;
        br.lpVtbl.FlushForPresent(br, inner_bb);
    }

    fn getVulkanDevice(self_raw: *anyopaque, out_info: *abi.BittersVulkanDeviceInfo) callconv(win_cc) i32 {
        const dev = owner(self_raw);
        const br = &dev.inner_dev.bridge_iface;
        return br.lpVtbl.GetVulkanDevice(br, out_info);
    }

    fn presentToSwapchainImage(
        self_raw: *anyopaque,
        backbuffer_unk: ?*anyopaque,
        dst_vk_image: u64,
        dst_width: u32,
        dst_height: u32,
        wait_sem: u64,
        signal_sem: u64,
    ) callconv(win_cc) i32 {
        const dev = owner(self_raw);
        const inner_bb = unwrapResource(backbuffer_unk);
        const br = &dev.inner_dev.bridge_iface;
        return br.lpVtbl.PresentToSwapchainImage(br, inner_bb, dst_vk_image, dst_width, dst_height, wait_sem, signal_sem);
    }
};

const d3d10_vulkan_bridge_vtbl = abi.IBittersVulkanBridgeVtbl{
    .QueryInterface = VulkanBridgeSub.qi,
    .AddRef = VulkanBridgeSub.addRef,
    .Release = VulkanBridgeSub.release,
    .CreateBackbufferTexture = VulkanBridgeSub.createBackbufferTexture,
    .FlushForPresent = VulkanBridgeSub.flushForPresent,
    .GetVulkanDevice = VulkanBridgeSub.getVulkanDevice,
    .PresentToSwapchainImage = VulkanBridgeSub.presentToSwapchainImage,
};

/// Direct3D 10 / 10.1 COM Device wrapping a real Bitters D3D11 Device + immediate Context.
pub const Device = extern struct {
    lpVtbl: *const ID3D10Device1Vtbl = &d3d10_device_vtbl,
    dxgi_iface: DxgiDeviceSub = .{},
    bridge_iface: VulkanBridgeSub = .{},
    refs: abi.ComRefCount = .{},
    inner_dev: *d3d11_dev.Device,
    inner_ctx: ?*d3d11_dev.Context = null,
    feature_level: u32 = @intFromEnum(d3d10.D3D10_FEATURE_LEVEL1.FL_10_1),
    text_filter_width: u32 = 1,
    text_filter_height: u32 = 1,

    pub fn create(adapter_raw: ?*anyopaque, feature_level: u32, creation_flags: u32) ?*Device {
        const fl = if (feature_level == 0) @intFromEnum(d3d10.D3D10_FEATURE_LEVEL1.FL_10_0) else feature_level;
        const d11 = d3d11_dev.Device.createWithAdapter(adapter_raw, fl, creation_flags) orelse return null;
        var ctx_raw: ?*anyopaque = null;
        d11.lpVtbl.GetImmediateContext(d11, &ctx_raw);

        const self = std.heap.page_allocator.create(Device) catch {
            if (ctx_raw) |c| _ = d3d11_dev.Context.release(c);
            _ = d3d11_dev.Device.release(d11);
            return null;
        };
        self.* = .{
            .inner_dev = d11,
            .inner_ctx = if (ctx_raw) |c| @ptrCast(@alignCast(c)) else null,
            .feature_level = fl,
        };
        return self;
    }

    fn fromOpaque(p: *anyopaque) *Device {
        return @ptrCast(@alignCast(p));
    }

    fn qi(self_raw: *anyopaque, riid: *const abi.Guid, ppv: *?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (riid.eql(abi.IID.IUnknown) or
            riid.eql(d3d10.IID_ID3D10Device) or
            riid.eql(d3d10.IID_ID3D10Device1))
        {
            _ = self.refs.addRef();
            ppv.* = self;
            return HResult.S_OK;
        }
        if (riid.eql(abi.IID.IDXGIObject) or
            riid.eql(abi.IID.IDXGIDevice) or
            riid.eql(abi.IID.IDXGIDevice1) or
            riid.eql(abi.IID.IDXGIDevice2) or
            riid.eql(abi.IID.IDXGIDevice3))
        {
            _ = self.refs.addRef();
            ppv.* = &self.dxgi_iface;
            return HResult.S_OK;
        }
        if (riid.eql(abi.IID.IBittersVulkanBridge)) {
            _ = self.refs.addRef();
            ppv.* = &self.bridge_iface;
            return HResult.S_OK;
        }
        ppv.* = null;
        return HResult.E_NOINTERFACE;
    }

    fn addRef(self_raw: *anyopaque) callconv(win_cc) u32 {
        return fromOpaque(self_raw).refs.addRef();
    }

    pub fn release(self_raw: *anyopaque) callconv(win_cc) u32 {
        const self = fromOpaque(self_raw);
        const rem = self.refs.release();
        if (rem == 0) {
            if (self.inner_ctx) |c| _ = d3d11_dev.Context.release(c);
            _ = d3d11_dev.Device.release(self.inner_dev);
            std.heap.page_allocator.destroy(self);
        }
        return rem;
    }

    // Pipeline state & drawing methods (slots 3..38)

    fn vsSetConstantBuffers(self_raw: *anyopaque, start_slot: u32, num_buffers: u32, buffers: ?[*]const ?*anyopaque) callconv(win_cc) void {
        const ctx = fromOpaque(self_raw).inner_ctx orelse return;
        const count = @min(num_buffers, 16);
        var unwrapped: [16]?*anyopaque = @splat(null);
        if (buffers) |arr| {
            for (0..count) |i| unwrapped[i] = unwrapResource(arr[i]);
            ctx.lpVtbl.VSSetConstantBuffers(ctx, start_slot, count, &unwrapped);
        } else {
            ctx.lpVtbl.VSSetConstantBuffers(ctx, start_slot, count, null);
        }
    }

    fn psSetShaderResources(self_raw: *anyopaque, start_slot: u32, num_views: u32, views: ?[*]const ?*anyopaque) callconv(win_cc) void {
        const ctx = fromOpaque(self_raw).inner_ctx orelse return;
        const count = @min(num_views, 16);
        var unwrapped: [16]?*anyopaque = @splat(null);
        if (views) |arr| {
            for (0..count) |i| unwrapped[i] = unwrapView(arr[i]);
            ctx.lpVtbl.PSSetShaderResources(ctx, start_slot, count, &unwrapped);
        } else {
            ctx.lpVtbl.PSSetShaderResources(ctx, start_slot, count, null);
        }
    }

    fn psSetShader(self_raw: *anyopaque, ps: ?*anyopaque) callconv(win_cc) void {
        const ctx = fromOpaque(self_raw).inner_ctx orelse return;
        ctx.lpVtbl.PSSetShader(ctx, unwrapShader(ps), null, 0);
    }

    fn psSetSamplers(self_raw: *anyopaque, start_slot: u32, num_samplers: u32, samplers: ?[*]const ?*anyopaque) callconv(win_cc) void {
        const ctx = fromOpaque(self_raw).inner_ctx orelse return;
        const count = @min(num_samplers, 16);
        var unwrapped: [16]?*anyopaque = @splat(null);
        if (samplers) |arr| {
            for (0..count) |i| unwrapped[i] = unwrapState(arr[i]);
            ctx.lpVtbl.PSSetSamplers(ctx, start_slot, count, &unwrapped);
        } else {
            ctx.lpVtbl.PSSetSamplers(ctx, start_slot, count, null);
        }
    }

    fn vsSetShader(self_raw: *anyopaque, vs: ?*anyopaque) callconv(win_cc) void {
        const ctx = fromOpaque(self_raw).inner_ctx orelse return;
        ctx.lpVtbl.VSSetShader(ctx, unwrapShader(vs), null, 0);
    }

    fn drawIndexed(self_raw: *anyopaque, index_count: u32, start_index: u32, base_vertex: i32) callconv(win_cc) void {
        const ctx = fromOpaque(self_raw).inner_ctx orelse return;
        ctx.lpVtbl.DrawIndexed(ctx, index_count, start_index, base_vertex);
    }

    fn draw(self_raw: *anyopaque, vertex_count: u32, start_vertex: u32) callconv(win_cc) void {
        const ctx = fromOpaque(self_raw).inner_ctx orelse return;
        ctx.lpVtbl.Draw(ctx, vertex_count, start_vertex);
    }

    fn psSetConstantBuffers(self_raw: *anyopaque, start_slot: u32, num_buffers: u32, buffers: ?[*]const ?*anyopaque) callconv(win_cc) void {
        const ctx = fromOpaque(self_raw).inner_ctx orelse return;
        const count = @min(num_buffers, 16);
        var unwrapped: [16]?*anyopaque = @splat(null);
        if (buffers) |arr| {
            for (0..count) |i| unwrapped[i] = unwrapResource(arr[i]);
            ctx.lpVtbl.PSSetConstantBuffers(ctx, start_slot, count, &unwrapped);
        } else {
            ctx.lpVtbl.PSSetConstantBuffers(ctx, start_slot, count, null);
        }
    }

    fn iaSetInputLayout(self_raw: *anyopaque, il: ?*anyopaque) callconv(win_cc) void {
        const ctx = fromOpaque(self_raw).inner_ctx orelse return;
        ctx.lpVtbl.IASetInputLayout(ctx, unwrapState(il));
    }

    fn iaSetVertexBuffers(
        self_raw: *anyopaque,
        start_slot: u32,
        num_buffers: u32,
        buffers: ?[*]const ?*anyopaque,
        strides: ?[*]const u32,
        offsets: ?[*]const u32,
    ) callconv(win_cc) void {
        const ctx = fromOpaque(self_raw).inner_ctx orelse return;
        const count = @min(num_buffers, 16);
        var unwrapped: [16]?*anyopaque = @splat(null);
        if (buffers) |arr| {
            for (0..count) |i| unwrapped[i] = unwrapResource(arr[i]);
            ctx.lpVtbl.IASetVertexBuffers(ctx, start_slot, count, &unwrapped, strides, offsets);
        } else {
            ctx.lpVtbl.IASetVertexBuffers(ctx, start_slot, count, null, strides, offsets);
        }
    }

    fn iaSetIndexBuffer(self_raw: *anyopaque, buffer: ?*anyopaque, format: dxgi.DXGI_FORMAT, offset: u32) callconv(win_cc) void {
        const ctx = fromOpaque(self_raw).inner_ctx orelse return;
        ctx.lpVtbl.IASetIndexBuffer(ctx, unwrapResource(buffer), format, offset);
    }

    fn drawIndexedInstanced(self_raw: *anyopaque, index_count: u32, instance_count: u32, start_index: u32, base_vertex: i32, first_instance: u32) callconv(win_cc) void {
        const ctx = fromOpaque(self_raw).inner_ctx orelse return;
        ctx.lpVtbl.DrawIndexedInstanced(ctx, index_count, instance_count, start_index, base_vertex, first_instance);
    }

    fn drawInstanced(self_raw: *anyopaque, vertex_count: u32, instance_count: u32, start_vertex: u32, first_instance: u32) callconv(win_cc) void {
        const ctx = fromOpaque(self_raw).inner_ctx orelse return;
        ctx.lpVtbl.DrawInstanced(ctx, vertex_count, instance_count, start_vertex, first_instance);
    }

    fn iaSetPrimitiveTopology(self_raw: *anyopaque, topo: d3d10.D3D10_PRIMITIVE_TOPOLOGY) callconv(win_cc) void {
        const ctx = fromOpaque(self_raw).inner_ctx orelse return;
        ctx.lpVtbl.IASetPrimitiveTopology(ctx, @enumFromInt(@intFromEnum(topo)));
    }

    fn omSetRenderTargets(self_raw: *anyopaque, num_views: u32, rtvs: ?[*]const ?*anyopaque, dsv: ?*anyopaque) callconv(win_cc) void {
        const ctx = fromOpaque(self_raw).inner_ctx orelse return;
        const count = @min(num_views, 8);
        var unwrapped: [8]?*anyopaque = @splat(null);
        if (rtvs) |arr| {
            for (0..count) |i| unwrapped[i] = unwrapView(arr[i]);
            ctx.lpVtbl.OMSetRenderTargets(ctx, count, &unwrapped, unwrapView(dsv));
        } else {
            ctx.lpVtbl.OMSetRenderTargets(ctx, count, null, unwrapView(dsv));
        }
    }

    fn omSetBlendState(self_raw: *anyopaque, blend_state: ?*anyopaque, blend_factor: ?*const [4]f32, sample_mask: u32) callconv(win_cc) void {
        const ctx = fromOpaque(self_raw).inner_ctx orelse return;
        ctx.lpVtbl.OMSetBlendState(ctx, unwrapState(blend_state), blend_factor, sample_mask);
    }

    fn omSetDepthStencilState(self_raw: *anyopaque, ds_state: ?*anyopaque, stencil_ref: u32) callconv(win_cc) void {
        const ctx = fromOpaque(self_raw).inner_ctx orelse return;
        ctx.lpVtbl.OMSetDepthStencilState(ctx, unwrapState(ds_state), stencil_ref);
    }

    fn rsSetState(self_raw: *anyopaque, rs_state: ?*anyopaque) callconv(win_cc) void {
        const ctx = fromOpaque(self_raw).inner_ctx orelse return;
        ctx.lpVtbl.RSSetState(ctx, unwrapState(rs_state));
    }

    fn rsSetViewports(self_raw: *anyopaque, num_viewports: u32, vps: ?[*]const d3d10.D3D10_VIEWPORT) callconv(win_cc) void {
        const ctx = fromOpaque(self_raw).inner_ctx orelse return;
        const count = @min(num_viewports, 16);
        var d11_vps: [16]d3d11_types.D3D11_VIEWPORT = @splat(.{});
        if (vps) |arr| {
            for (0..count) |i| {
                d11_vps[i] = .{
                    .TopLeftX = @floatFromInt(arr[i].TopLeftX),
                    .TopLeftY = @floatFromInt(arr[i].TopLeftY),
                    .Width = @floatFromInt(arr[i].Width),
                    .Height = @floatFromInt(arr[i].Height),
                    .MinDepth = arr[i].MinDepth,
                    .MaxDepth = arr[i].MaxDepth,
                };
            }
            ctx.lpVtbl.RSSetViewports(ctx, count, &d11_vps);
        } else {
            ctx.lpVtbl.RSSetViewports(ctx, count, null);
        }
    }

    fn rsSetScissorRects(self_raw: *anyopaque, num_rects: u32, rects: ?[*]const d3d10.D3D10_RECT) callconv(win_cc) void {
        const ctx = fromOpaque(self_raw).inner_ctx orelse return;
        const count = @min(num_rects, 16);
        var d11_rects: [16]d3d11_types.D3D11_RECT = @splat(.{});
        if (rects) |arr| {
            for (0..count) |i| {
                d11_rects[i] = .{
                    .left = arr[i].left,
                    .top = arr[i].top,
                    .right = arr[i].right,
                    .bottom = arr[i].bottom,
                };
            }
            ctx.lpVtbl.RSSetScissorRects(ctx, count, &d11_rects);
        } else {
            ctx.lpVtbl.RSSetScissorRects(ctx, count, null);
        }
    }

    fn copySubresourceRegion(
        self_raw: *anyopaque,
        dst_res: ?*anyopaque,
        dst_sub: u32,
        dst_x: u32,
        dst_y: u32,
        dst_z: u32,
        src_res: ?*anyopaque,
        src_sub: u32,
        src_box: ?*const d3d10.D3D10_BOX,
    ) callconv(win_cc) void {
        const ctx = fromOpaque(self_raw).inner_ctx orelse return;
        const box_opt = translateBox(src_box);
        ctx.lpVtbl.CopySubresourceRegion(
            ctx,
            unwrapResource(dst_res),
            dst_sub,
            dst_x,
            dst_y,
            dst_z,
            unwrapResource(src_res),
            src_sub,
            if (box_opt) |*b| b else null,
        );
    }

    fn copyResource(self_raw: *anyopaque, dst_res: ?*anyopaque, src_res: ?*anyopaque) callconv(win_cc) void {
        const ctx = fromOpaque(self_raw).inner_ctx orelse return;
        ctx.lpVtbl.CopyResource(ctx, unwrapResource(dst_res), unwrapResource(src_res));
    }

    fn updateSubresource(
        self_raw: *anyopaque,
        dst_res: ?*anyopaque,
        dst_sub: u32,
        dst_box: ?*const d3d10.D3D10_BOX,
        src_data: ?*const anyopaque,
        src_row_pitch: u32,
        src_depth_pitch: u32,
    ) callconv(win_cc) void {
        const ctx = fromOpaque(self_raw).inner_ctx orelse return;
        const box_opt = translateBox(dst_box);
        ctx.lpVtbl.UpdateSubresource(
            ctx,
            unwrapResource(dst_res),
            dst_sub,
            if (box_opt) |*b| b else null,
            src_data,
            src_row_pitch,
            src_depth_pitch,
        );
    }

    fn clearRenderTargetView(self_raw: *anyopaque, rtv: ?*anyopaque, color: *const [4]f32) callconv(win_cc) void {
        const ctx = fromOpaque(self_raw).inner_ctx orelse return;
        ctx.lpVtbl.ClearRenderTargetView(ctx, unwrapView(rtv), color);
    }

    fn clearDepthStencilView(self_raw: *anyopaque, dsv: ?*anyopaque, flags: u32, depth: f32, stencil: u8) callconv(win_cc) void {
        const ctx = fromOpaque(self_raw).inner_ctx orelse return;
        ctx.lpVtbl.ClearDepthStencilView(ctx, unwrapView(dsv), flags, depth, stencil);
    }

    // Noop pipeline methods for unsupported optional stages
    fn noopSetSlots(_: *anyopaque, _: u32, _: u32, _: ?[*]const ?*anyopaque) callconv(win_cc) void {}
    fn noopSetSingle(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) void {}
    fn noopSetPred(_: *anyopaque, _: ?*anyopaque, _: i32) callconv(win_cc) void {}
    fn noopSoSetTargets(_: *anyopaque, _: u32, _: ?[*]const ?*anyopaque, _: ?[*]const u32) callconv(win_cc) void {}
    fn noopVoid(_: *anyopaque) callconv(win_cc) void {}
    fn noopResolve(_: *anyopaque, _: ?*anyopaque, _: u32, _: ?*anyopaque, _: u32, _: dxgi.DXGI_FORMAT) callconv(win_cc) void {}

    // State getters (slots 39..62)
    fn noopGetSlots(_: *anyopaque, _: u32, num: u32, out: ?[*]?*anyopaque) callconv(win_cc) void {
        if (out) |arr| {
            for (0..num) |i| arr[i] = null;
        }
    }
    fn noopGetSingle(_: *anyopaque, out: ?*?*anyopaque) callconv(win_cc) void {
        if (out) |o| o.* = null;
    }
    fn noopGetVbs(_: *anyopaque, _: u32, num: u32, out_bufs: ?[*]?*anyopaque, out_strides: ?[*]u32, out_offsets: ?[*]u32) callconv(win_cc) void {
        for (0..num) |i| {
            if (out_bufs) |b| b[i] = null;
            if (out_strides) |s| s[i] = 0;
            if (out_offsets) |o| o[i] = 0;
        }
    }
    fn noopGetIb(_: *anyopaque, out_ib: ?*?*anyopaque, out_fmt: ?*dxgi.DXGI_FORMAT, out_off: ?*u32) callconv(win_cc) void {
        if (out_ib) |b| b.* = null;
        if (out_fmt) |f| f.* = .UNKNOWN;
        if (out_off) |o| o.* = 0;
    }
    fn iaGetPrimitiveTopology(self_raw: *anyopaque, out_topo: ?*d3d10.D3D10_PRIMITIVE_TOPOLOGY) callconv(win_cc) void {
        const out = out_topo orelse return;
        const ctx = fromOpaque(self_raw).inner_ctx orelse {
            out.* = .UNDEFINED;
            return;
        };
        out.* = @enumFromInt(@intFromEnum(ctx.topology));
    }
    fn noopGetPred(_: *anyopaque, out_p: ?*?*anyopaque, out_v: ?*i32) callconv(win_cc) void {
        if (out_p) |p| p.* = null;
        if (out_v) |v| v.* = 0;
    }
    fn noopGetOmRtvs(_: *anyopaque, num: u32, out_rtvs: ?[*]?*anyopaque, out_dsv: ?*?*anyopaque) callconv(win_cc) void {
        if (out_rtvs) |arr| {
            for (0..num) |i| arr[i] = null;
        }
        if (out_dsv) |d| d.* = null;
    }
    fn noopGetOmBlend(_: *anyopaque, out_bs: ?*?*anyopaque, out_fac: ?*[4]f32, out_mask: ?*u32) callconv(win_cc) void {
        if (out_bs) |b| b.* = null;
        if (out_fac) |f| f.* = .{ 1, 1, 1, 1 };
        if (out_mask) |m| m.* = 0xFFFF_FFFF;
    }
    fn noopGetOmDs(_: *anyopaque, out_ds: ?*?*anyopaque, out_ref: ?*u32) callconv(win_cc) void {
        if (out_ds) |d| d.* = null;
        if (out_ref) |r| r.* = 0;
    }
    fn noopGetSo(_: *anyopaque, num: u32, out_bufs: ?[*]?*anyopaque, out_offs: ?[*]u32) callconv(win_cc) void {
        for (0..num) |i| {
            if (out_bufs) |b| b[i] = null;
            if (out_offs) |o| o[i] = 0;
        }
    }
    fn rsGetViewports(self_raw: *anyopaque, num_vp: *u32, out_vps: ?[*]d3d10.D3D10_VIEWPORT) callconv(win_cc) void {
        const ctx = fromOpaque(self_raw).inner_ctx orelse {
            num_vp.* = 0;
            return;
        };
        if (out_vps == null) {
            num_vp.* = ctx.viewport_count;
            return;
        }
        const n = @min(num_vp.*, ctx.viewport_count);
        for (0..n) |i| {
            const vp = ctx.viewports[i];
            out_vps.?[i] = .{
                .TopLeftX = @intFromFloat(vp.TopLeftX),
                .TopLeftY = @intFromFloat(vp.TopLeftY),
                .Width = @intFromFloat(@max(vp.Width, 0.0)),
                .Height = @intFromFloat(@max(vp.Height, 0.0)),
                .MinDepth = vp.MinDepth,
                .MaxDepth = vp.MaxDepth,
            };
        }
        num_vp.* = n;
    }
    fn rsGetScissorRects(self_raw: *anyopaque, num_rects: *u32, out_rects: ?[*]d3d10.D3D10_RECT) callconv(win_cc) void {
        const ctx = fromOpaque(self_raw).inner_ctx orelse {
            num_rects.* = 0;
            return;
        };
        if (out_rects == null) {
            num_rects.* = ctx.scissor_count;
            return;
        }
        const n = @min(num_rects.*, ctx.scissor_count);
        for (0..n) |i| {
            const r = ctx.scissors[i];
            out_rects.?[i] = .{ .left = r.left, .top = r.top, .right = r.right, .bottom = r.bottom };
        }
        num_rects.* = n;
    }

    // Status, private data, ClearState, Flush (slots 63..70)

    fn getDeviceRemovedReason(self_raw: *anyopaque) callconv(win_cc) i32 {
        const d11 = fromOpaque(self_raw).inner_dev;
        return d11.lpVtbl.GetDeviceRemovedReason(d11);
    }

    fn setExceptionMode(self_raw: *anyopaque, mode: u32) callconv(win_cc) i32 {
        const d11 = fromOpaque(self_raw).inner_dev;
        return d11.lpVtbl.SetExceptionMode(d11, mode);
    }

    fn getExceptionMode(self_raw: *anyopaque) callconv(win_cc) u32 {
        const d11 = fromOpaque(self_raw).inner_dev;
        return d11.lpVtbl.GetExceptionMode(d11);
    }

    fn getPrivateData(self_raw: *anyopaque, guid: *const abi.Guid, size: *u32, data: ?*anyopaque) callconv(win_cc) i32 {
        const d11 = fromOpaque(self_raw).inner_dev;
        return d11.lpVtbl.GetPrivateData(d11, guid, size, data);
    }

    fn setPrivateData(self_raw: *anyopaque, guid: *const abi.Guid, size: u32, data: ?*const anyopaque) callconv(win_cc) i32 {
        const d11 = fromOpaque(self_raw).inner_dev;
        return d11.lpVtbl.SetPrivateData(d11, guid, size, data);
    }

    fn setPrivateDataInterface(self_raw: *anyopaque, guid: *const abi.Guid, data: ?*const anyopaque) callconv(win_cc) i32 {
        const d11 = fromOpaque(self_raw).inner_dev;
        return d11.lpVtbl.SetPrivateDataInterface(d11, guid, data);
    }

    fn clearState(self_raw: *anyopaque) callconv(win_cc) void {
        const ctx = fromOpaque(self_raw).inner_ctx orelse return;
        ctx.topology = .UNDEFINED;
        ctx.viewport_count = 0;
        ctx.scissor_count = 0;
        ctx.bound_rtvs = @splat(null);
        ctx.bound_dsv = null;
        ctx.bound_vs = null;
        ctx.bound_ps = null;
        ctx.bound_cs = null;
        ctx.bound_il = null;
        ctx.bound_blend = null;
        ctx.bound_ds = null;
        ctx.bound_rs = null;
        ctx.bound_vbs = @splat(null);
        ctx.vb_strides = @splat(0);
        ctx.vb_offsets = @splat(0);
        ctx.bound_ib = null;
        ctx.bound_vs_cbs = @splat(null);
        ctx.bound_ps_cbs = @splat(null);
        ctx.bound_ps_srvs = @splat(null);
        ctx.bound_ps_samplers = @splat(null);
        ctx.lpVtbl.ClearState(ctx);
    }

    fn flush(self_raw: *anyopaque) callconv(win_cc) void {
        const ctx = fromOpaque(self_raw).inner_ctx orelse return;
        ctx.lpVtbl.Flush(ctx);
    }

    // Resource, view, shader, and state creation (slots 71..89)

    fn createBuffer(
        self_raw: *anyopaque,
        desc: *const d3d10.D3D10_BUFFER_DESC,
        init_data: ?*const d3d10.D3D10_SUBRESOURCE_DATA,
        out: ?*?*anyopaque,
    ) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (out == null) return HResult.S_FALSE;
        const d11_desc = translateBufferDesc(desc);
        const init_opt = translateSubresourceData(init_data);
        var inner_raw: ?*anyopaque = null;
        const hr = self.inner_dev.lpVtbl.CreateBuffer(
            self.inner_dev,
            &d11_desc,
            if (init_opt) |*d| d else null,
            &inner_raw,
        );
        if (HResult.failed(hr) or inner_raw == null) {
            out.?.* = null;
            return hr;
        }
        const inner_buf: *d3d11_res.Buffer = @ptrCast(@alignCast(inner_raw.?));
        const wrapped = D3D10Buffer.create(self, inner_buf, desc.*) orelse {
            _ = d3d11_res.Buffer.release(inner_buf);
            out.?.* = null;
            return HResult.E_OUTOFMEMORY;
        };
        out.?.* = wrapped;
        return HResult.S_OK;
    }

    fn createTexture1D(_: *anyopaque, _: *const anyopaque, _: ?*const anyopaque, out: ?*?*anyopaque) callconv(win_cc) i32 {
        if (out) |o| o.* = null;
        return HResult.E_NOTIMPL;
    }

    fn createTexture2D(
        self_raw: *anyopaque,
        desc: *const d3d10.D3D10_TEXTURE2D_DESC,
        init_data: ?*const d3d10.D3D10_SUBRESOURCE_DATA,
        out: ?*?*anyopaque,
    ) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (out == null) return HResult.S_FALSE;
        const d11_desc = translateTexture2DDesc(desc);
        const init_opt = translateSubresourceData(init_data);
        var inner_raw: ?*anyopaque = null;
        const hr = self.inner_dev.lpVtbl.CreateTexture2D(
            self.inner_dev,
            &d11_desc,
            if (init_opt) |*d| d else null,
            &inner_raw,
        );
        if (HResult.failed(hr) or inner_raw == null) {
            out.?.* = null;
            return hr;
        }
        const inner_tex: *d3d11_res.Texture2D = @ptrCast(@alignCast(inner_raw.?));
        var norm_desc = desc.*;
        norm_desc.Width = inner_tex.desc.Width;
        norm_desc.Height = inner_tex.desc.Height;
        norm_desc.MipLevels = inner_tex.desc.MipLevels;
        norm_desc.ArraySize = inner_tex.desc.ArraySize;
        const wrapped = D3D10Texture2D.create(self, inner_tex, norm_desc) orelse {
            _ = d3d11_res.Texture2D.release(inner_tex);
            out.?.* = null;
            return HResult.E_OUTOFMEMORY;
        };
        out.?.* = wrapped;
        return HResult.S_OK;
    }

    fn createTexture3D(_: *anyopaque, _: *const anyopaque, _: ?*const anyopaque, out: ?*?*anyopaque) callconv(win_cc) i32 {
        if (out) |o| o.* = null;
        return HResult.E_NOTIMPL;
    }

    fn createShaderResourceView(
        self_raw: *anyopaque,
        resource_raw: ?*anyopaque,
        desc: ?*const d3d10.D3D10_SHADER_RESOURCE_VIEW_DESC,
        out: ?*?*anyopaque,
    ) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (out == null) return HResult.S_FALSE;
        var d11_desc_storage = d3d11_types.D3D11_SHADER_RESOURCE_VIEW_DESC{};
        const d11_desc_ptr: ?*const d3d11_types.D3D11_SHADER_RESOURCE_VIEW_DESC = if (desc) |d| blk: {
            d11_desc_storage = .{
                .Format = d.Format,
                .ViewDimension = d.ViewDimension,
                .u0 = d.u0,
                .u1 = d.u1,
                .u2 = d.u2,
                .u3 = d.u3,
            };
            break :blk &d11_desc_storage;
        } else null;

        var inner_raw: ?*anyopaque = null;
        const hr = self.inner_dev.lpVtbl.CreateShaderResourceView(
            self.inner_dev,
            unwrapResource(resource_raw),
            d11_desc_ptr,
            &inner_raw,
        );
        if (HResult.failed(hr) or inner_raw == null) {
            out.?.* = null;
            return hr;
        }
        const inner_view: *d3d11_res.View = @ptrCast(@alignCast(inner_raw.?));
        const wrapped = D3D10View.create(self, .srv, inner_view, resource_raw) orelse {
            _ = d3d11_res.View.release(inner_view);
            out.?.* = null;
            return HResult.E_OUTOFMEMORY;
        };
        if (desc) |d| wrapped.srv_desc = d.*;
        out.?.* = wrapped;
        return HResult.S_OK;
    }

    fn createRenderTargetView(
        self_raw: *anyopaque,
        resource_raw: ?*anyopaque,
        desc: ?*const d3d10.D3D10_RENDER_TARGET_VIEW_DESC,
        out: ?*?*anyopaque,
    ) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (out == null) return HResult.S_FALSE;
        var d11_desc_storage = d3d11_types.D3D11_RENDER_TARGET_VIEW_DESC{};
        const d11_desc_ptr: ?*const d3d11_types.D3D11_RENDER_TARGET_VIEW_DESC = if (desc) |d| blk: {
            d11_desc_storage = .{
                .Format = d.Format,
                .ViewDimension = d.ViewDimension,
                .u0 = d.u0,
                .u1 = d.u1,
                .u2 = d.u2,
            };
            break :blk &d11_desc_storage;
        } else null;

        var inner_raw: ?*anyopaque = null;
        const hr = self.inner_dev.lpVtbl.CreateRenderTargetView(
            self.inner_dev,
            unwrapResource(resource_raw),
            d11_desc_ptr,
            &inner_raw,
        );
        if (HResult.failed(hr) or inner_raw == null) {
            out.?.* = null;
            return hr;
        }
        const inner_view: *d3d11_res.View = @ptrCast(@alignCast(inner_raw.?));
        const wrapped = D3D10View.create(self, .rtv, inner_view, resource_raw) orelse {
            _ = d3d11_res.View.release(inner_view);
            out.?.* = null;
            return HResult.E_OUTOFMEMORY;
        };
        if (desc) |d| wrapped.rtv_desc = d.*;
        out.?.* = wrapped;
        return HResult.S_OK;
    }

    fn createDepthStencilView(
        self_raw: *anyopaque,
        resource_raw: ?*anyopaque,
        desc: ?*const d3d10.D3D10_DEPTH_STENCIL_VIEW_DESC,
        out: ?*?*anyopaque,
    ) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (out == null) return HResult.S_FALSE;
        var d11_desc_storage = d3d11_types.D3D11_DEPTH_STENCIL_VIEW_DESC{};
        const d11_desc_ptr: ?*const d3d11_types.D3D11_DEPTH_STENCIL_VIEW_DESC = if (desc) |d| blk: {
            d11_desc_storage = .{
                .Format = d.Format,
                .ViewDimension = d.ViewDimension,
                .Flags = 0,
                .u0 = d.u0,
                .u1 = d.u1,
                .u2 = d.u2,
            };
            break :blk &d11_desc_storage;
        } else null;

        var inner_raw: ?*anyopaque = null;
        const hr = self.inner_dev.lpVtbl.CreateDepthStencilView(
            self.inner_dev,
            unwrapResource(resource_raw),
            d11_desc_ptr,
            &inner_raw,
        );
        if (HResult.failed(hr) or inner_raw == null) {
            out.?.* = null;
            return hr;
        }
        const inner_view: *d3d11_res.View = @ptrCast(@alignCast(inner_raw.?));
        const wrapped = D3D10View.create(self, .dsv, inner_view, resource_raw) orelse {
            _ = d3d11_res.View.release(inner_view);
            out.?.* = null;
            return HResult.E_OUTOFMEMORY;
        };
        if (desc) |d| wrapped.dsv_desc = d.*;
        out.?.* = wrapped;
        return HResult.S_OK;
    }

    fn createInputLayout(
        self_raw: *anyopaque,
        elems: ?[*]const d3d10.D3D10_INPUT_ELEMENT_DESC,
        num_elements: u32,
        bytecode: ?*const anyopaque,
        bytecode_len: usize,
        out: ?*?*anyopaque,
    ) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (out == null) return HResult.S_FALSE;
        const count = @min(num_elements, 16);
        var d11_elems: [16]d3d11_types.D3D11_INPUT_ELEMENT_DESC = @splat(.{});
        if (elems) |arr| {
            for (0..count) |i| {
                d11_elems[i] = .{
                    .SemanticName = arr[i].SemanticName,
                    .SemanticIndex = arr[i].SemanticIndex,
                    .Format = arr[i].Format,
                    .InputSlot = arr[i].InputSlot,
                    .AlignedByteOffset = arr[i].AlignedByteOffset,
                    .InputSlotClass = arr[i].InputSlotClass,
                    .InstanceDataStepRate = arr[i].InstanceDataStepRate,
                };
            }
        }
        var inner_raw: ?*anyopaque = null;
        const hr = self.inner_dev.lpVtbl.CreateInputLayout(
            self.inner_dev,
            if (elems != null) &d11_elems else null,
            count,
            bytecode,
            bytecode_len,
            &inner_raw,
        );
        if (HResult.failed(hr) or inner_raw == null) {
            out.?.* = null;
            return hr;
        }
        const inner_il: *d3d11_res.StateObject = @ptrCast(@alignCast(inner_raw.?));
        const wrapped = D3D10StateObject.create(self, .input_layout, inner_il) orelse {
            _ = d3d11_res.StateObject.release(inner_il);
            out.?.* = null;
            return HResult.E_OUTOFMEMORY;
        };
        out.?.* = wrapped;
        return HResult.S_OK;
    }

    fn createVertexShader(self_raw: *anyopaque, bytecode: ?*const anyopaque, bytecode_len: usize, out: ?*?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (out == null) return HResult.S_FALSE;
        var inner_raw: ?*anyopaque = null;
        const hr = self.inner_dev.lpVtbl.CreateVertexShader(self.inner_dev, bytecode, bytecode_len, null, &inner_raw);
        if (HResult.failed(hr) or inner_raw == null) {
            out.?.* = null;
            return hr;
        }
        const inner_sh: *d3d11_res.Shader = @ptrCast(@alignCast(inner_raw.?));
        const wrapped = D3D10Shader.create(self, .vertex, inner_sh) orelse {
            _ = d3d11_res.Shader.release(inner_sh);
            out.?.* = null;
            return HResult.E_OUTOFMEMORY;
        };
        out.?.* = wrapped;
        return HResult.S_OK;
    }

    fn createGeometryShader(_: *anyopaque, _: ?*const anyopaque, _: usize, out: ?*?*anyopaque) callconv(win_cc) i32 {
        if (out) |o| o.* = null;
        return HResult.E_NOTIMPL;
    }

    fn createGeometryShaderWithStreamOutput(_: *anyopaque, _: ?*const anyopaque, _: usize, _: ?*const anyopaque, _: u32, _: u32, out: ?*?*anyopaque) callconv(win_cc) i32 {
        if (out) |o| o.* = null;
        return HResult.E_NOTIMPL;
    }

    fn createPixelShader(self_raw: *anyopaque, bytecode: ?*const anyopaque, bytecode_len: usize, out: ?*?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (out == null) return HResult.S_FALSE;
        var inner_raw: ?*anyopaque = null;
        const hr = self.inner_dev.lpVtbl.CreatePixelShader(self.inner_dev, bytecode, bytecode_len, null, &inner_raw);
        if (HResult.failed(hr) or inner_raw == null) {
            out.?.* = null;
            return hr;
        }
        const inner_sh: *d3d11_res.Shader = @ptrCast(@alignCast(inner_raw.?));
        const wrapped = D3D10Shader.create(self, .pixel, inner_sh) orelse {
            _ = d3d11_res.Shader.release(inner_sh);
            out.?.* = null;
            return HResult.E_OUTOFMEMORY;
        };
        out.?.* = wrapped;
        return HResult.S_OK;
    }

    fn createBlendState(self_raw: *anyopaque, desc: *const d3d10.D3D10_BLEND_DESC, out: ?*?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (out == null) return HResult.S_FALSE;
        const d11_desc = translateBlendDesc(desc);
        var inner_raw: ?*anyopaque = null;
        const hr = self.inner_dev.lpVtbl.CreateBlendState(self.inner_dev, &d11_desc, &inner_raw);
        if (HResult.failed(hr) or inner_raw == null) {
            out.?.* = null;
            return hr;
        }
        const inner_st: *d3d11_res.StateObject = @ptrCast(@alignCast(inner_raw.?));
        const wrapped = D3D10StateObject.create(self, .blend, inner_st) orelse {
            _ = d3d11_res.StateObject.release(inner_st);
            out.?.* = null;
            return HResult.E_OUTOFMEMORY;
        };
        wrapped.blend_desc = desc.*;
        wrapped.blend_desc1.AlphaToCoverageEnable = d11_desc.AlphaToCoverageEnable;
        wrapped.blend_desc1.IndependentBlendEnable = d11_desc.IndependentBlendEnable;
        for (0..8) |i| {
            const rt = d11_desc.RenderTarget[i];
            wrapped.blend_desc1.RenderTarget[i] = .{
                .BlendEnable = rt.BlendEnable,
                .SrcBlend = rt.SrcBlend,
                .DestBlend = rt.DestBlend,
                .BlendOp = rt.BlendOp,
                .SrcBlendAlpha = rt.SrcBlendAlpha,
                .DestBlendAlpha = rt.DestBlendAlpha,
                .BlendOpAlpha = rt.BlendOpAlpha,
                .RenderTargetWriteMask = rt.RenderTargetWriteMask,
            };
        }
        out.?.* = wrapped;
        return HResult.S_OK;
    }

    fn createDepthStencilState(self_raw: *anyopaque, desc: *const d3d10.D3D10_DEPTH_STENCIL_DESC, out: ?*?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (out == null) return HResult.S_FALSE;
        const d11_desc = d3d11_types.D3D11_DEPTH_STENCIL_DESC{
            .DepthEnable = desc.DepthEnable,
            .DepthWriteMask = desc.DepthWriteMask,
            .DepthFunc = desc.DepthFunc,
            .StencilEnable = desc.StencilEnable,
            .StencilReadMask = desc.StencilReadMask,
            .StencilWriteMask = desc.StencilWriteMask,
            .FrontFace = .{
                .StencilFailOp = desc.FrontFace.StencilFailOp,
                .StencilDepthFailOp = desc.FrontFace.StencilDepthFailOp,
                .StencilPassOp = desc.FrontFace.StencilPassOp,
                .StencilFunc = desc.FrontFace.StencilFunc,
            },
            .BackFace = .{
                .StencilFailOp = desc.BackFace.StencilFailOp,
                .StencilDepthFailOp = desc.BackFace.StencilDepthFailOp,
                .StencilPassOp = desc.BackFace.StencilPassOp,
                .StencilFunc = desc.BackFace.StencilFunc,
            },
        };
        var inner_raw: ?*anyopaque = null;
        const hr = self.inner_dev.lpVtbl.CreateDepthStencilState(self.inner_dev, &d11_desc, &inner_raw);
        if (HResult.failed(hr) or inner_raw == null) {
            out.?.* = null;
            return hr;
        }
        const inner_st: *d3d11_res.StateObject = @ptrCast(@alignCast(inner_raw.?));
        const wrapped = D3D10StateObject.create(self, .depth_stencil, inner_st) orelse {
            _ = d3d11_res.StateObject.release(inner_st);
            out.?.* = null;
            return HResult.E_OUTOFMEMORY;
        };
        wrapped.ds_desc = desc.*;
        out.?.* = wrapped;
        return HResult.S_OK;
    }

    fn createRasterizerState(self_raw: *anyopaque, desc: *const d3d10.D3D10_RASTERIZER_DESC, out: ?*?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (out == null) return HResult.S_FALSE;
        const d11_desc = d3d11_types.D3D11_RASTERIZER_DESC{
            .FillMode = desc.FillMode,
            .CullMode = desc.CullMode,
            .FrontCounterClockwise = desc.FrontCounterClockwise,
            .DepthBias = desc.DepthBias,
            .DepthBiasClamp = desc.DepthBiasClamp,
            .SlopeScaledDepthBias = desc.SlopeScaledDepthBias,
            .DepthClipEnable = desc.DepthClipEnable,
            .ScissorEnable = desc.ScissorEnable,
            .MultisampleEnable = desc.MultisampleEnable,
            .AntialiasedLineEnable = desc.AntialiasedLineEnable,
        };
        var inner_raw: ?*anyopaque = null;
        const hr = self.inner_dev.lpVtbl.CreateRasterizerState(self.inner_dev, &d11_desc, &inner_raw);
        if (HResult.failed(hr) or inner_raw == null) {
            out.?.* = null;
            return hr;
        }
        const inner_st: *d3d11_res.StateObject = @ptrCast(@alignCast(inner_raw.?));
        const wrapped = D3D10StateObject.create(self, .rasterizer, inner_st) orelse {
            _ = d3d11_res.StateObject.release(inner_st);
            out.?.* = null;
            return HResult.E_OUTOFMEMORY;
        };
        wrapped.rs_desc = desc.*;
        out.?.* = wrapped;
        return HResult.S_OK;
    }

    fn createSamplerState(self_raw: *anyopaque, desc: *const d3d10.D3D10_SAMPLER_DESC, out: ?*?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (out == null) return HResult.S_FALSE;
        const d11_desc = d3d11_types.D3D11_SAMPLER_DESC{
            .Filter = desc.Filter,
            .AddressU = desc.AddressU,
            .AddressV = desc.AddressV,
            .AddressW = desc.AddressW,
            .MipLODBias = desc.MipLODBias,
            .MaxAnisotropy = desc.MaxAnisotropy,
            .ComparisonFunc = desc.ComparisonFunc,
            .BorderColor = desc.BorderColor,
            .MinLOD = desc.MinLOD,
            .MaxLOD = desc.MaxLOD,
        };
        var inner_raw: ?*anyopaque = null;
        const hr = self.inner_dev.lpVtbl.CreateSamplerState(self.inner_dev, &d11_desc, &inner_raw);
        if (HResult.failed(hr) or inner_raw == null) {
            out.?.* = null;
            return hr;
        }
        const inner_st: *d3d11_res.StateObject = @ptrCast(@alignCast(inner_raw.?));
        const wrapped = D3D10StateObject.create(self, .sampler, inner_st) orelse {
            _ = d3d11_res.StateObject.release(inner_st);
            out.?.* = null;
            return HResult.E_OUTOFMEMORY;
        };
        wrapped.sampler_desc = desc.*;
        out.?.* = wrapped;
        return HResult.S_OK;
    }

    fn createQueryNotImpl(_: *anyopaque, _: ?*const anyopaque, out: ?*?*anyopaque) callconv(win_cc) i32 {
        if (out) |o| o.* = null;
        return HResult.E_NOTIMPL;
    }

    // Capabilities & misc (slots 90..97)

    fn checkFormatSupport(self_raw: *anyopaque, fmt: dxgi.DXGI_FORMAT, out: *u32) callconv(win_cc) i32 {
        const d11 = fromOpaque(self_raw).inner_dev;
        return d11.lpVtbl.CheckFormatSupport(d11, fmt, out);
    }

    fn checkMultisampleQualityLevels(self_raw: *anyopaque, fmt: dxgi.DXGI_FORMAT, sample_count: u32, out: *u32) callconv(win_cc) i32 {
        const d11 = fromOpaque(self_raw).inner_dev;
        return d11.lpVtbl.CheckMultisampleQualityLevels(d11, fmt, sample_count, out);
    }

    fn checkCounterInfo(_: *anyopaque, _: ?*anyopaque) callconv(win_cc) void {}

    fn checkCounter(_: *anyopaque, _: ?*const anyopaque, _: ?*anyopaque, _: ?*anyopaque, _: ?*anyopaque, _: ?*u32, _: ?*anyopaque, _: ?*u32, _: ?*anyopaque, _: ?*u32) callconv(win_cc) i32 {
        return HResult.E_NOTIMPL;
    }

    fn getCreationFlags(self_raw: *anyopaque) callconv(win_cc) u32 {
        const d11 = fromOpaque(self_raw).inner_dev;
        return d11.lpVtbl.GetCreationFlags(d11);
    }

    fn openSharedResource(_: *anyopaque, _: ?*anyopaque, _: *const abi.Guid, out: ?*?*anyopaque) callconv(win_cc) i32 {
        if (out) |o| o.* = null;
        return HResult.E_NOTIMPL;
    }

    fn setTextFilterSize(self_raw: *anyopaque, width: u32, height: u32) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        self.text_filter_width = width;
        self.text_filter_height = height;
    }

    fn getTextFilterSize(self_raw: *anyopaque, width: ?*u32, height: ?*u32) callconv(win_cc) void {
        const self = fromOpaque(self_raw);
        if (width) |w| w.* = self.text_filter_width;
        if (height) |h| h.* = self.text_filter_height;
    }

    // ID3D10Device1 (slots 98..100)

    fn createShaderResourceView1(
        self_raw: *anyopaque,
        resource_raw: ?*anyopaque,
        desc: ?*const d3d10.D3D10_SHADER_RESOURCE_VIEW_DESC1,
        out: ?*?*anyopaque,
    ) callconv(win_cc) i32 {
        return createShaderResourceView(self_raw, resource_raw, desc, out);
    }

    fn createBlendState1(self_raw: *anyopaque, desc1: *const d3d10.D3D10_BLEND_DESC1, out: ?*?*anyopaque) callconv(win_cc) i32 {
        const self = fromOpaque(self_raw);
        if (out == null) return HResult.S_FALSE;
        const d11_desc = translateBlendDesc1(desc1);
        var inner_raw: ?*anyopaque = null;
        const hr = self.inner_dev.lpVtbl.CreateBlendState(self.inner_dev, &d11_desc, &inner_raw);
        if (HResult.failed(hr) or inner_raw == null) {
            out.?.* = null;
            return hr;
        }
        const inner_st: *d3d11_res.StateObject = @ptrCast(@alignCast(inner_raw.?));
        const wrapped = D3D10StateObject.create(self, .blend, inner_st) orelse {
            _ = d3d11_res.StateObject.release(inner_st);
            out.?.* = null;
            return HResult.E_OUTOFMEMORY;
        };
        wrapped.blend_desc1 = desc1.*;
        wrapped.blend_desc.AlphaToCoverageEnable = desc1.AlphaToCoverageEnable;
        wrapped.blend_desc.SrcBlend = desc1.RenderTarget[0].SrcBlend;
        wrapped.blend_desc.DestBlend = desc1.RenderTarget[0].DestBlend;
        wrapped.blend_desc.BlendOp = desc1.RenderTarget[0].BlendOp;
        wrapped.blend_desc.SrcBlendAlpha = desc1.RenderTarget[0].SrcBlendAlpha;
        wrapped.blend_desc.DestBlendAlpha = desc1.RenderTarget[0].DestBlendAlpha;
        wrapped.blend_desc.BlendOpAlpha = desc1.RenderTarget[0].BlendOpAlpha;
        for (0..8) |i| {
            wrapped.blend_desc.BlendEnable[i] = desc1.RenderTarget[i].BlendEnable;
            wrapped.blend_desc.RenderTargetWriteMask[i] = desc1.RenderTarget[i].RenderTargetWriteMask;
        }
        out.?.* = wrapped;
        return HResult.S_OK;
    }

    fn getFeatureLevel(self_raw: *anyopaque) callconv(win_cc) u32 {
        return fromOpaque(self_raw).feature_level;
    }
};

const d3d10_device_vtbl = ID3D10Device1Vtbl{
    .QueryInterface = Device.qi,
    .AddRef = Device.addRef,
    .Release = Device.release,
    .VSSetConstantBuffers = Device.vsSetConstantBuffers,
    .PSSetShaderResources = Device.psSetShaderResources,
    .PSSetShader = Device.psSetShader,
    .PSSetSamplers = Device.psSetSamplers,
    .VSSetShader = Device.vsSetShader,
    .DrawIndexed = Device.drawIndexed,
    .Draw = Device.draw,
    .PSSetConstantBuffers = Device.psSetConstantBuffers,
    .IASetInputLayout = Device.iaSetInputLayout,
    .IASetVertexBuffers = Device.iaSetVertexBuffers,
    .IASetIndexBuffer = Device.iaSetIndexBuffer,
    .DrawIndexedInstanced = Device.drawIndexedInstanced,
    .DrawInstanced = Device.drawInstanced,
    .GSSetConstantBuffers = Device.noopSetSlots,
    .GSSetShader = Device.noopSetSingle,
    .IASetPrimitiveTopology = Device.iaSetPrimitiveTopology,
    .VSSetShaderResources = Device.noopSetSlots,
    .VSSetSamplers = Device.noopSetSlots,
    .SetPredication = Device.noopSetPred,
    .GSSetShaderResources = Device.noopSetSlots,
    .GSSetSamplers = Device.noopSetSlots,
    .OMSetRenderTargets = Device.omSetRenderTargets,
    .OMSetBlendState = Device.omSetBlendState,
    .OMSetDepthStencilState = Device.omSetDepthStencilState,
    .SOSetTargets = Device.noopSoSetTargets,
    .DrawAuto = Device.noopVoid,
    .RSSetState = Device.rsSetState,
    .RSSetViewports = Device.rsSetViewports,
    .RSSetScissorRects = Device.rsSetScissorRects,
    .CopySubresourceRegion = Device.copySubresourceRegion,
    .CopyResource = Device.copyResource,
    .UpdateSubresource = Device.updateSubresource,
    .ClearRenderTargetView = Device.clearRenderTargetView,
    .ClearDepthStencilView = Device.clearDepthStencilView,
    .GenerateMips = Device.noopSetSingle,
    .ResolveSubresource = Device.noopResolve,
    .VSGetConstantBuffers = Device.noopGetSlots,
    .PSGetShaderResources = Device.noopGetSlots,
    .PSGetShader = Device.noopGetSingle,
    .PSGetSamplers = Device.noopGetSlots,
    .VSGetShader = Device.noopGetSingle,
    .PSGetConstantBuffers = Device.noopGetSlots,
    .IAGetInputLayout = Device.noopGetSingle,
    .IAGetVertexBuffers = Device.noopGetVbs,
    .IAGetIndexBuffer = Device.noopGetIb,
    .GSGetConstantBuffers = Device.noopGetSlots,
    .GSGetShader = Device.noopGetSingle,
    .IAGetPrimitiveTopology = Device.iaGetPrimitiveTopology,
    .VSGetShaderResources = Device.noopGetSlots,
    .VSGetSamplers = Device.noopGetSlots,
    .GetPredication = Device.noopGetPred,
    .GSGetShaderResources = Device.noopGetSlots,
    .GSGetSamplers = Device.noopGetSlots,
    .OMGetRenderTargets = Device.noopGetOmRtvs,
    .OMGetBlendState = Device.noopGetOmBlend,
    .OMGetDepthStencilState = Device.noopGetOmDs,
    .SOGetTargets = Device.noopGetSo,
    .RSGetState = Device.noopGetSingle,
    .RSGetViewports = Device.rsGetViewports,
    .RSGetScissorRects = Device.rsGetScissorRects,
    .GetDeviceRemovedReason = Device.getDeviceRemovedReason,
    .SetExceptionMode = Device.setExceptionMode,
    .GetExceptionMode = Device.getExceptionMode,
    .GetPrivateData = Device.getPrivateData,
    .SetPrivateData = Device.setPrivateData,
    .SetPrivateDataInterface = Device.setPrivateDataInterface,
    .ClearState = Device.clearState,
    .Flush = Device.flush,
    .CreateBuffer = Device.createBuffer,
    .CreateTexture1D = Device.createTexture1D,
    .CreateTexture2D = Device.createTexture2D,
    .CreateTexture3D = Device.createTexture3D,
    .CreateShaderResourceView = Device.createShaderResourceView,
    .CreateRenderTargetView = Device.createRenderTargetView,
    .CreateDepthStencilView = Device.createDepthStencilView,
    .CreateInputLayout = Device.createInputLayout,
    .CreateVertexShader = Device.createVertexShader,
    .CreateGeometryShader = Device.createGeometryShader,
    .CreateGeometryShaderWithStreamOutput = Device.createGeometryShaderWithStreamOutput,
    .CreatePixelShader = Device.createPixelShader,
    .CreateBlendState = Device.createBlendState,
    .CreateDepthStencilState = Device.createDepthStencilState,
    .CreateRasterizerState = Device.createRasterizerState,
    .CreateSamplerState = Device.createSamplerState,
    .CreateQuery = Device.createQueryNotImpl,
    .CreatePredicate = Device.createQueryNotImpl,
    .CreateCounter = Device.createQueryNotImpl,
    .CheckFormatSupport = Device.checkFormatSupport,
    .CheckMultisampleQualityLevels = Device.checkMultisampleQualityLevels,
    .CheckCounterInfo = Device.checkCounterInfo,
    .CheckCounter = Device.checkCounter,
    .GetCreationFlags = Device.getCreationFlags,
    .OpenSharedResource = Device.openSharedResource,
    .SetTextFilterSize = Device.setTextFilterSize,
    .GetTextFilterSize = Device.getTextFilterSize,
    .CreateShaderResourceView1 = Device.createShaderResourceView1,
    .CreateBlendState1 = Device.createBlendState1,
    .GetFeatureLevel = Device.getFeatureLevel,
};

/// Core implementation backing `D3D10CoreCreateDevice`.
pub fn createCoreDeviceCommon(
    _: ?*anyopaque,
    adapter_raw: ?*anyopaque,
    flags: u32,
    feature_level: u32,
    pp_device: ?*?*anyopaque,
) i32 {
    const fl = if (feature_level == 0) @intFromEnum(d3d10.D3D10_FEATURE_LEVEL1.FL_10_0) else feature_level;
    const dev = Device.create(adapter_raw, fl, flags) orelse {
        if (pp_device) |d| d.* = null;
        return HResult.E_OUTOFMEMORY;
    };
    if (pp_device) |dev_out| {
        dev_out.* = dev;
    } else {
        _ = Device.release(dev);
    }
    return HResult.S_OK;
}

/// Core implementation backing `D3D10CreateDevice` and `D3D10CreateDevice1`.
pub fn createDeviceCommon(
    adapter_raw: ?*anyopaque,
    _: u32,
    _: ?*anyopaque,
    flags: u32,
    feature_level: u32,
    _: u32,
    pp_device: ?*?*anyopaque,
) i32 {
    return createCoreDeviceCommon(null, adapter_raw, flags, feature_level, pp_device);
}

/// Core implementation backing `D3D10CreateDeviceAndSwapChain` and `D3D10CreateDeviceAndSwapChain1`.
pub fn createDeviceAndSwapChainCommon(
    adapter_raw: ?*anyopaque,
    driver_type: u32,
    software: ?*anyopaque,
    flags: u32,
    feature_level: u32,
    sdk_version: u32,
    swapchain_desc: ?*const dxgi.DXGI_SWAP_CHAIN_DESC,
    pp_swapchain: ?*?*anyopaque,
    pp_device: ?*?*anyopaque,
) i32 {
    var dev_raw: ?*anyopaque = null;
    const hr = createDeviceCommon(adapter_raw, driver_type, software, flags, feature_level, sdk_version, &dev_raw);
    if (HResult.failed(hr)) {
        if (pp_swapchain) |s| s.* = null;
        if (pp_device) |d| d.* = null;
        return hr;
    }

    if (pp_swapchain) |sc_out| {
        if (swapchain_desc) |scd| {
            var fac_raw: ?*anyopaque = null;
            const fhr = dxgi_factory.createFactoryCommon(&abi.IID.IDXGIFactory1, &fac_raw);
            if (HResult.succeeded(fhr) and fac_raw != null) {
                const fac: *dxgi_factory.Factory = @ptrCast(@alignCast(fac_raw.?));
                var desc_copy = scd.*;
                var sc_raw: ?*anyopaque = null;
                const schr = fac.lpVtbl.CreateSwapChain(fac, dev_raw, &desc_copy, &sc_raw);
                sc_out.* = if (HResult.succeeded(schr)) sc_raw else null;
                _ = fac.lpVtbl.Release(fac);
            } else {
                sc_out.* = null;
            }
        } else {
            sc_out.* = null;
        }
    }

    if (pp_device) |dev_out| {
        dev_out.* = dev_raw;
    } else if (dev_raw) |d| {
        _ = Device.release(d);
    }
    return HResult.S_OK;
}

/// Supported Direct3D 10 / 10.1 DDI version table for `D3D10CoreGetSupportedVersions`.
pub const supported_versions = [_]u64{
    0x000A_0000_0000_0000, // Direct3D 10.0
    0x000A_0001_0000_0000, // Direct3D 10.1
};

pub fn getSupportedVersionsCommon(
    _: ?*anyopaque,
    p_entries: ?*u32,
    p_versions: ?[*]u64,
) i32 {
    const entries = p_entries orelse return HResult.E_INVALIDARG;
    if (p_versions == null) {
        entries.* = supported_versions.len;
        return HResult.S_OK;
    }
    if (entries.* < supported_versions.len) {
        entries.* = supported_versions.len;
        return HResult.DXGI_ERROR_MORE_DATA;
    }
    for (supported_versions, 0..) |ver, i| {
        p_versions.?[i] = ver;
    }
    entries.* = supported_versions.len;
    return HResult.S_OK;
}

pub fn registerLayersCommon(_: ?*const anyopaque, _: u32) i32 {
    return HResult.S_OK;
}

// ---------------------------------------------------------------------------
// Unit Tests
// ---------------------------------------------------------------------------

test "D3D10CoreCreateDevice, ID3D10Device/ID3D10Device1 QI, and IDXGIDevice -> GetAdapter -> SwapChain" {
    var dev_raw: ?*anyopaque = null;
    try std.testing.expectEqual(
        HResult.S_OK,
        createCoreDeviceCommon(null, null, 0, @intFromEnum(d3d10.D3D10_FEATURE_LEVEL1.FL_10_1), &dev_raw),
    );
    const dev: *Device = @ptrCast(@alignCast(dev_raw.?));
    defer _ = dev.lpVtbl.Release(dev);

    try std.testing.expectEqual(@as(u32, 0xA100), dev.lpVtbl.GetFeatureLevel(dev));

    // QI for ID3D10Device and ID3D10Device1.
    var d10_raw: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, dev.lpVtbl.QueryInterface(dev, &d3d10.IID_ID3D10Device, &d10_raw));
    try std.testing.expectEqual(@as(?*anyopaque, dev), d10_raw);
    _ = dev.lpVtbl.Release(d10_raw.?);

    var d10_1_raw: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, dev.lpVtbl.QueryInterface(dev, &d3d10.IID_ID3D10Device1, &d10_1_raw));
    try std.testing.expectEqual(@as(?*anyopaque, dev), d10_1_raw);
    _ = dev.lpVtbl.Release(d10_1_raw.?);

    // QI for IDXGIDevice -> verify COM identity + GetAdapter + GetParent(IDXGIFactory2).
    var dxgi_raw: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, dev.lpVtbl.QueryInterface(dev, &abi.IID.IDXGIDevice, &dxgi_raw));
    const dxgi_dev: *DxgiDeviceSub = @ptrCast(@alignCast(dxgi_raw.?));
    defer _ = dxgi_dev.lpVtbl.Release(dxgi_dev);

    var unk_from_d10: ?*anyopaque = null;
    var unk_from_dxgi: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, dev.lpVtbl.QueryInterface(dev, &abi.IID.IUnknown, &unk_from_d10));
    try std.testing.expectEqual(HResult.S_OK, dxgi_dev.lpVtbl.QueryInterface(dxgi_dev, &abi.IID.IUnknown, &unk_from_dxgi));
    try std.testing.expectEqual(unk_from_d10, unk_from_dxgi);
    _ = dev.lpVtbl.Release(unk_from_d10.?);
    _ = dev.lpVtbl.Release(unk_from_dxgi.?);

    var ad_raw: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, dxgi_dev.lpVtbl.GetAdapter(dxgi_dev, &ad_raw));
    const ad: *dxgi_adapter.Adapter = @ptrCast(@alignCast(ad_raw.?));
    defer _ = ad.lpVtbl.Release(ad);

    var fac_raw: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, ad.lpVtbl.GetParent(ad, &abi.IID.IDXGIFactory2, &fac_raw));
    const fac: *dxgi_factory.Factory = @ptrCast(@alignCast(fac_raw.?));
    defer _ = fac.lpVtbl.Release(fac);

    // CreateSwapChain using the ID3D10Device -> GetBuffer(0, IID_ID3D10Texture2D) -> CreateRTV -> Clear -> Present.
    var sc_desc = dxgi.DXGI_SWAP_CHAIN_DESC{
        .BufferDesc = .{ .Width = 64, .Height = 64, .Format = .R8G8B8A8_UNORM },
        .BufferCount = 2,
        .Windowed = 1,
    };
    var sc_raw: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, fac.lpVtbl.CreateSwapChain(fac, dev, &sc_desc, &sc_raw));
    const sc: *dxgi_swapchain.SwapChain = @ptrCast(@alignCast(sc_raw.?));
    defer _ = sc.lpVtbl.Release(sc);

    var bb_raw: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, sc.lpVtbl.GetBuffer(sc, 0, &d3d10.IID_ID3D10Texture2D, &bb_raw));
    const bb: *D3D10Texture2D = @ptrCast(@alignCast(bb_raw.?));
    defer _ = bb.lpVtbl.Release(bb);

    var bb_desc = d3d10.D3D10_TEXTURE2D_DESC{};
    bb.lpVtbl.GetDesc(bb, &bb_desc);
    try std.testing.expectEqual(@as(u32, 64), bb_desc.Width);
    try std.testing.expectEqual(@as(u32, 64), bb_desc.Height);

    var rtv_raw: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, dev.lpVtbl.CreateRenderTargetView(dev, bb, null, &rtv_raw));
    const rtv: *D3D10View = @ptrCast(@alignCast(rtv_raw.?));
    defer _ = rtv.lpVtbl.Release(rtv);

    const clear_col = [4]f32{ 0.25, 0.5, 1.0, 1.0 };
    dev.lpVtbl.ClearRenderTargetView(dev, rtv, &clear_col);
    try std.testing.expectEqual(@as(u8, 63), bb.slice()[0]);
    try std.testing.expectEqual(@as(u8, 127), bb.slice()[1]);
    try std.testing.expectEqual(@as(u8, 255), bb.slice()[2]);
    try std.testing.expectEqual(@as(u8, 255), bb.slice()[3]);
    try std.testing.expectEqual(HResult.S_OK, sc.lpVtbl.Present(sc, 1, 0));

    // Verify D3D10CoreGetSupportedVersions and D3D10CoreRegisterLayers helpers.
    var ver_count: u32 = 0;
    try std.testing.expectEqual(HResult.S_OK, getSupportedVersionsCommon(ad, &ver_count, null));
    try std.testing.expectEqual(@as(u32, 2), ver_count);
    var vers: [2]u64 = .{ 0, 0 };
    try std.testing.expectEqual(HResult.S_OK, getSupportedVersionsCommon(ad, &ver_count, &vers));
    try std.testing.expectEqual(supported_versions[0], vers[0]);
    try std.testing.expectEqual(supported_versions[1], vers[1]);
    try std.testing.expectEqual(HResult.S_OK, registerLayersCommon(null, 0));
}

test "D3D10 Buffer/Texture2D Map/Unmap, Blend/State translation, SM 4.0 DXBC -> SPIR-V 1.6 shaders, DrawIndexed, Flush" {
    const allocator = std.testing.allocator;

    var dev_raw: ?*anyopaque = null;
    var sc_raw: ?*anyopaque = null;
    const sc_desc = dxgi.DXGI_SWAP_CHAIN_DESC{
        .BufferDesc = .{ .Width = 32, .Height = 32, .Format = .R8G8B8A8_UNORM },
        .BufferCount = 2,
        .Windowed = 1,
    };
    try std.testing.expectEqual(
        HResult.S_OK,
        createDeviceAndSwapChainCommon(
            null,
            @intFromEnum(d3d10.D3D10_DRIVER_TYPE.HARDWARE),
            null,
            0,
            @intFromEnum(d3d10.D3D10_FEATURE_LEVEL1.FL_10_0),
            d3d10.D3D10_SDK_VERSION,
            &sc_desc,
            &sc_raw,
            &dev_raw,
        ),
    );
    const dev: *Device = @ptrCast(@alignCast(dev_raw.?));
    const sc: *dxgi_swapchain.SwapChain = @ptrCast(@alignCast(sc_raw.?));
    defer _ = dev.lpVtbl.Release(dev);
    defer _ = sc.lpVtbl.Release(sc);

    // Prevent GPU execution attempts during pure unit tests while still verifying full pipeline wiring & SPIR-V compilation.
    dev.inner_dev.gpu_init_attempted = true;

    // 1. Create vertex & index buffers and test D3D10Buffer::Map/Unmap/GetDesc.
    const verts = [_]f32{ -0.5, -0.5, 0.0, 0.5, -0.5, 0.0, 0.0, 0.5, 0.0 };
    const vb_desc = d3d10.D3D10_BUFFER_DESC{
        .ByteWidth = @sizeOf(@TypeOf(verts)),
        .Usage = .DYNAMIC,
        .BindFlags = d3d10.D3D10_BIND_FLAG.VERTEX_BUFFER,
        .CPUAccessFlags = d3d10.D3D10_CPU_ACCESS_FLAG.WRITE,
    };
    const vb_init = d3d10.D3D10_SUBRESOURCE_DATA{ .pSysMem = &verts };
    var vb_raw: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, dev.lpVtbl.CreateBuffer(dev, &vb_desc, &vb_init, &vb_raw));
    const vb: *D3D10Buffer = @ptrCast(@alignCast(vb_raw.?));
    defer _ = vb.lpVtbl.Release(vb);

    var vb_mapped: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, vb.lpVtbl.Map(vb, .READ, 0, &vb_mapped));
    const read_v: [*]const f32 = @ptrCast(@alignCast(vb_mapped.?));
    try std.testing.expectApproxEqAbs(@as(f32, -0.5), read_v[0], 1e-6);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), read_v[7], 1e-6);
    vb.lpVtbl.Unmap(vb);

    var out_vb_desc = d3d10.D3D10_BUFFER_DESC{};
    vb.lpVtbl.GetDesc(vb, &out_vb_desc);
    try std.testing.expectEqual(vb_desc.ByteWidth, out_vb_desc.ByteWidth);

    const indices = [_]u16{ 0, 1, 2 };
    const ib_desc = d3d10.D3D10_BUFFER_DESC{
        .ByteWidth = @sizeOf(@TypeOf(indices)),
        .Usage = .IMMUTABLE,
        .BindFlags = d3d10.D3D10_BIND_FLAG.INDEX_BUFFER,
    };
    const ib_init = d3d10.D3D10_SUBRESOURCE_DATA{ .pSysMem = &indices };
    var ib_raw: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, dev.lpVtbl.CreateBuffer(dev, &ib_desc, &ib_init, &ib_raw));
    const ib: *D3D10Buffer = @ptrCast(@alignCast(ib_raw.?));
    defer _ = ib.lpVtbl.Release(ib);

    // 2. Create 8x8 RGBA8 Texture2D + RTV + SRV and test D3D10Texture2D::Map/Unmap & ClearRenderTargetView.
    const tex_desc = d3d10.D3D10_TEXTURE2D_DESC{
        .Width = 8,
        .Height = 8,
        .Format = .R8G8B8A8_UNORM,
        .BindFlags = d3d10.D3D10_BIND_FLAG.RENDER_TARGET | d3d10.D3D10_BIND_FLAG.SHADER_RESOURCE,
    };
    var tex_raw: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, dev.lpVtbl.CreateTexture2D(dev, &tex_desc, null, &tex_raw));
    const tex: *D3D10Texture2D = @ptrCast(@alignCast(tex_raw.?));
    defer _ = tex.lpVtbl.Release(tex);

    var tex_mapped = d3d10.D3D10_MAPPED_TEXTURE2D{};
    try std.testing.expectEqual(HResult.S_OK, tex.lpVtbl.Map(tex, 0, .WRITE, 0, &tex_mapped));
    try std.testing.expect(tex_mapped.pData != null);
    try std.testing.expectEqual(@as(u32, 32), tex_mapped.RowPitch);
    tex.lpVtbl.Unmap(tex, 0);

    var rtv_raw: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, dev.lpVtbl.CreateRenderTargetView(dev, tex, null, &rtv_raw));
    const rtv: *D3D10View = @ptrCast(@alignCast(rtv_raw.?));
    defer _ = rtv.lpVtbl.Release(rtv);

    var srv_raw: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, dev.lpVtbl.CreateShaderResourceView(dev, tex, null, &srv_raw));
    const srv: *D3D10View = @ptrCast(@alignCast(srv_raw.?));
    defer _ = srv.lpVtbl.Release(srv);

    const clear_col = [4]f32{ 0.0, 1.0, 0.5, 1.0 };
    dev.lpVtbl.ClearRenderTargetView(dev, rtv, &clear_col);
    try std.testing.expectEqual(@as(u8, 0), tex.slice()[0]);
    try std.testing.expectEqual(@as(u8, 255), tex.slice()[1]);
    try std.testing.expectEqual(@as(u8, 127), tex.slice()[2]);
    try std.testing.expectEqual(@as(u8, 255), tex.slice()[3]);

    // 3. Build real SM 4.0 DXBC Vertex & Pixel Shaders -> verify SPIR-V 1.6 compilation!
    var vs_words: std.ArrayList(u32) = .empty;
    defer vs_words.deinit(allocator);
    {
        const s = vs_words.items.len;
        try vs_words.append(allocator, 0);
        try dxbc.appendDstReg(&vs_words, allocator, .output, 0, 0xF);
        try dxbc.appendSrcReg(&vs_words, allocator, .input, 0, dxbc.SWIZZLE_XYZW, false, false);
        vs_words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(vs_words.items.len - s), 0);
        try vs_words.append(allocator, dxbc.encodeOpcodeToken(.ret, 1, 0));
    }
    const vs_dxbc = try dxbc.buildTestDxbc(
        allocator,
        .vertex,
        4,
        0,
        &.{.{ .semantic_name = "POSITION", .register = 0 }},
        &.{.{ .semantic_name = "SV_Position", .system_value_type = .position, .register = 0 }},
        vs_words.items,
    );
    defer allocator.free(vs_dxbc);

    var ps_words: std.ArrayList(u32) = .empty;
    defer ps_words.deinit(allocator);
    {
        const s = ps_words.items.len;
        try ps_words.append(allocator, 0);
        try dxbc.appendDstReg(&ps_words, allocator, .output, 0, 0xF);
        try dxbc.appendImm4f(&ps_words, allocator, .{ 1.0, 0.25, 0.0, 1.0 });
        ps_words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(ps_words.items.len - s), 0);
        try ps_words.append(allocator, dxbc.encodeOpcodeToken(.ret, 1, 0));
    }
    const ps_dxbc = try dxbc.buildTestDxbc(
        allocator,
        .pixel,
        4,
        0,
        &.{},
        &.{.{ .semantic_name = "SV_Target", .system_value_type = .target, .register = 0 }},
        ps_words.items,
    );
    defer allocator.free(ps_dxbc);

    var vs_raw: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, dev.lpVtbl.CreateVertexShader(dev, vs_dxbc.ptr, vs_dxbc.len, &vs_raw));
    const vs: *D3D10Shader = @ptrCast(@alignCast(vs_raw.?));
    defer _ = vs.lpVtbl.Release(vs);
    try std.testing.expect(vs.spirvWords().len > 5);
    try std.testing.expectEqual(@as(u32, 0x0723_0203), vs.spirvWords()[0]);

    var ps_raw: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, dev.lpVtbl.CreatePixelShader(dev, ps_dxbc.ptr, ps_dxbc.len, &ps_raw));
    const ps: *D3D10Shader = @ptrCast(@alignCast(ps_raw.?));
    defer _ = ps.lpVtbl.Release(ps);
    try std.testing.expect(ps.spirvWords().len > 5);
    try std.testing.expectEqual(@as(u32, 0x0723_0203), ps.spirvWords()[0]);

    // 4. Input layout, BlendState (D3D10 -> D3D11 translation), BlendState1, DepthStencil, Rasterizer, Sampler.
    const il_elems = [_]d3d10.D3D10_INPUT_ELEMENT_DESC{.{
        .SemanticName = "POSITION",
        .SemanticIndex = 0,
        .Format = .R32G32B32_FLOAT,
        .InputSlot = 0,
        .AlignedByteOffset = 0,
    }};
    var il_raw: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, dev.lpVtbl.CreateInputLayout(dev, &il_elems, 1, vs_dxbc.ptr, vs_dxbc.len, &il_raw));
    const il: *D3D10StateObject = @ptrCast(@alignCast(il_raw.?));
    defer _ = il.lpVtbl.Release(il);

    var bdesc = d3d10.D3D10_BLEND_DESC{
        .SrcBlend = 5, // SRC_ALPHA
        .DestBlend = 6, // INV_SRC_ALPHA
    };
    bdesc.BlendEnable[0] = 1;
    bdesc.BlendEnable[1] = 0;
    var bs_raw: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, dev.lpVtbl.CreateBlendState(dev, &bdesc, &bs_raw));
    const bs: *D3D10StateObject = @ptrCast(@alignCast(bs_raw.?));
    defer _ = bs.lpVtbl.Release(bs);
    try std.testing.expectEqual(@as(i32, 1), bs.inner.blend_desc.IndependentBlendEnable);
    try std.testing.expectEqual(@as(i32, 1), bs.inner.blend_desc.RenderTarget[0].BlendEnable);
    try std.testing.expectEqual(@as(i32, 0), bs.inner.blend_desc.RenderTarget[1].BlendEnable);
    try std.testing.expectEqual(@as(u32, 5), bs.inner.blend_desc.RenderTarget[0].SrcBlend);

    const ds_desc = d3d10.D3D10_DEPTH_STENCIL_DESC{};
    var ds_raw: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, dev.lpVtbl.CreateDepthStencilState(dev, &ds_desc, &ds_raw));
    const ds: *D3D10StateObject = @ptrCast(@alignCast(ds_raw.?));
    defer _ = ds.lpVtbl.Release(ds);

    const rs_desc = d3d10.D3D10_RASTERIZER_DESC{};
    var rs_raw: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, dev.lpVtbl.CreateRasterizerState(dev, &rs_desc, &rs_raw));
    const rs: *D3D10StateObject = @ptrCast(@alignCast(rs_raw.?));
    defer _ = rs.lpVtbl.Release(rs);

    const smp_desc = d3d10.D3D10_SAMPLER_DESC{};
    var smp_raw: ?*anyopaque = null;
    try std.testing.expectEqual(HResult.S_OK, dev.lpVtbl.CreateSamplerState(dev, &smp_desc, &smp_raw));
    const smp: *D3D10StateObject = @ptrCast(@alignCast(smp_raw.?));
    defer _ = smp.lpVtbl.Release(smp);

    // 5. Bind full pipeline state, set viewport/scissor, DrawIndexed, Flush, ClearState!
    const vbs = [_]?*anyopaque{vb};
    const strides = [_]u32{12};
    const offsets = [_]u32{0};
    const rtvs = [_]?*anyopaque{rtv};
    const srvs = [_]?*anyopaque{srv};
    const smps = [_]?*anyopaque{smp};
    const vp = [_]d3d10.D3D10_VIEWPORT{.{ .TopLeftX = 0, .TopLeftY = 0, .Width = 8, .Height = 8, .MinDepth = 0.0, .MaxDepth = 1.0 }};
    const scissor = [_]d3d10.D3D10_RECT{.{ .left = 0, .top = 0, .right = 8, .bottom = 8 }};

    dev.lpVtbl.IASetInputLayout(dev, il);
    dev.lpVtbl.IASetVertexBuffers(dev, 0, 1, &vbs, &strides, &offsets);
    dev.lpVtbl.IASetIndexBuffer(dev, ib, .R16_UINT, 0);
    dev.lpVtbl.IASetPrimitiveTopology(dev, .TRIANGLELIST);
    dev.lpVtbl.VSSetShader(dev, vs);
    dev.lpVtbl.PSSetShader(dev, ps);
    dev.lpVtbl.PSSetShaderResources(dev, 0, 1, &srvs);
    dev.lpVtbl.PSSetSamplers(dev, 0, 1, &smps);
    dev.lpVtbl.OMSetRenderTargets(dev, 1, &rtvs, null);
    dev.lpVtbl.OMSetBlendState(dev, bs, null, 0xFFFF_FFFF);
    dev.lpVtbl.OMSetDepthStencilState(dev, ds, 0);
    dev.lpVtbl.RSSetState(dev, rs);
    dev.lpVtbl.RSSetViewports(dev, 1, &vp);
    dev.lpVtbl.RSSetScissorRects(dev, 1, &scissor);

    var vp_count: u32 = 1;
    var read_vp = [_]d3d10.D3D10_VIEWPORT{.{}};
    dev.lpVtbl.RSGetViewports(dev, &vp_count, &read_vp);
    try std.testing.expectEqual(@as(u32, 1), vp_count);
    try std.testing.expectEqual(@as(u32, 8), read_vp[0].Width);

    dev.lpVtbl.DrawIndexed(dev, 3, 0, 0);
    dev.lpVtbl.Flush(dev);

    const ctx = dev.inner_ctx.?;
    try std.testing.expectEqual(@as(u64, 1), ctx.draw_calls);
    try std.testing.expectEqual(@as(u64, 1), ctx.clear_calls);
    try std.testing.expectEqual(@as(?*d3d11_res.Shader, vs.inner), ctx.bound_vs);
    try std.testing.expectEqual(@as(?*d3d11_res.Shader, ps.inner), ctx.bound_ps);

    dev.lpVtbl.ClearState(dev);
    try std.testing.expectEqual(@as(?*d3d11_res.Shader, null), ctx.bound_vs);
    try std.testing.expectEqual(@as(u32, 0), ctx.viewport_count);

    var fmt_support: u32 = 0;
    try std.testing.expectEqual(HResult.S_OK, dev.lpVtbl.CheckFormatSupport(dev, .R8G8B8A8_UNORM, &fmt_support));
    try std.testing.expect(fmt_support != 0);
}
