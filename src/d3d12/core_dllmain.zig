// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Windows PE d3d12core.dll (Agility SDK runtime) entry points
// (x86_64-windows, i386-windows, aarch64-windows).

const std = @import("std");
const builtin = @import("builtin");
const core = @import("bitters_core");
const abi = core.com;
const d3d = core.d3d12.types;
const rs = core.d3d12.root_sig;
const dev = core.d3d12.device;

pub const panic = if (builtin.is_test) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.no_panic;

const win_cc = abi.win_cc;

pub export const D3D12SDKVersion: u32 = d3d.D3D12_SDK_VERSION;

pub export fn DllMain(_: ?*anyopaque, _: u32, _: ?*anyopaque) callconv(win_cc) abi.DllBool {
    return abi.DLL_TRUE;
}

pub export fn D3D12CreateDevice(
    p_adapter: ?*anyopaque,
    minimum_feature_level: d3d.D3D_FEATURE_LEVEL,
    riid: ?*const abi.Guid,
    pp_device: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return dev.d3d12CreateDevice(p_adapter, minimum_feature_level, riid, pp_device);
}

pub export fn D3D12GetDebugInterface(
    riid: ?*const abi.Guid,
    ppv_debug: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return dev.d3d12GetDebugInterface(riid, ppv_debug);
}

pub export fn D3D12SerializeRootSignature(
    p_root_signature: ?*const d3d.D3D12_ROOT_SIGNATURE_DESC,
    version: d3d.D3D_ROOT_SIGNATURE_VERSION,
    pp_blob: ?*?*anyopaque,
    pp_error_blob: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return rs.serializeRootSignature(p_root_signature, version, pp_blob, pp_error_blob);
}

pub export fn D3D12SerializeVersionedRootSignature(
    p_root_signature: ?*const d3d.D3D12_VERSIONED_ROOT_SIGNATURE_DESC,
    pp_blob: ?*?*anyopaque,
    pp_error_blob: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return rs.serializeVersionedRootSignature(p_root_signature, pp_blob, pp_error_blob);
}

pub export fn D3D12CreateRootSignatureDeserializer(
    p_src_data: ?*const anyopaque,
    src_data_size_in_bytes: usize,
    p_root_signature_deserializer_interface: ?*const abi.Guid,
    pp_root_signature_deserializer: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return rs.createRootSignatureDeserializer(p_src_data, src_data_size_in_bytes, p_root_signature_deserializer_interface, pp_root_signature_deserializer);
}

pub export fn D3D12CreateVersionedRootSignatureDeserializer(
    p_src_data: ?*const anyopaque,
    src_data_size_in_bytes: usize,
    p_root_signature_deserializer_interface: ?*const abi.Guid,
    pp_root_signature_deserializer: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return rs.createVersionedRootSignatureDeserializer(p_src_data, src_data_size_in_bytes, p_root_signature_deserializer_interface, pp_root_signature_deserializer);
}

pub export fn D3D12GetInterface(
    rclsid: ?*const abi.Guid,
    riid: ?*const abi.Guid,
    ppv_debug: ?*?*anyopaque,
) callconv(win_cc) i32 {
    return dev.d3d12GetInterface(rclsid, riid, ppv_debug);
}

pub export fn D3D12EnableExperimentalFeatures(
    num_features: u32,
    p_iids: ?*const anyopaque,
    p_configuration_structs: ?*anyopaque,
    p_configuration_struct_sizes: ?*const u32,
) callconv(win_cc) i32 {
    return dev.d3d12EnableExperimentalFeatures(num_features, p_iids, p_configuration_structs, p_configuration_struct_sizes);
}
