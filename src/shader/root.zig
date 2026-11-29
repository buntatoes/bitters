// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Bitters Shader Compiler (DXBC -> Typed SSA/CFG IR -> SPIR-V 1.6)
// built from scratch in Zig.

const std = @import("std");

pub const dxbc = @import("dxbc.zig");
pub const dxil = @import("dxil.zig");
pub const dxso = @import("dxso.zig");
pub const ir = @import("ir.zig");
pub const spirv = @import("spirv.zig");

/// Compiles a DXIL SM 6.0+ shader bytecode container into a validated-layout
/// SPIR-V 1.6 binary word slice (`[]u32`). Caller owns the returned memory.
pub fn compileDxilToSpirv(allocator: std.mem.Allocator, bytes: []const u8) ![]u32 {
    return dxil.dxilToSpirv(allocator, bytes);
}

/// Compiles a DXBC SM 4.0/5.0 shader bytecode container into a validated-layout
/// SPIR-V 1.6 binary word slice (`[]u32`). Caller owns the returned memory.
pub fn compileDxbcToSpirv(allocator: std.mem.Allocator, bytes: []const u8) ![]u32 {
    var decoded = try dxbc.decodeModule(allocator, bytes);
    defer decoded.deinit(allocator);

    var ir_mod = try ir.lowerDxbcToIr(allocator, &decoded);
    defer ir_mod.deinit(allocator);

    _ = try ir.optimize(allocator, &ir_mod);

    return spirv.emitSpirv(allocator, &ir_mod);
}

/// Compiles a DXSO SM 1.x–3.0 shader bytecode blob into a validated-layout
/// SPIR-V 1.6 binary word slice (`[]u32`). Caller owns the returned memory.
pub fn compileDxsoToSpirv(allocator: std.mem.Allocator, bytes: []const u8) ![]u32 {
    return dxso.compileDxsoToSpirv(allocator, bytes);
}

test "End-to-end compileDxbcToSpirv for VS, PS, and CS" {
    _ = dxbc;
    _ = dxil;
    _ = dxso;
    _ = ir;
    _ = spirv;

    const allocator = std.testing.allocator;

    // 1. End-to-end Vertex Shader with dp2/dp3/min/max + constant folding + DCE
    {
        var words: std.ArrayList(u32) = .empty;
        defer words.deinit(allocator);

        try words.append(allocator, dxbc.encodeOpcodeToken(.dcl_temps, 2, 0));
        try words.append(allocator, 2);

        // r0 = min(max(v0, l(0,0,0,0)), l(1,1,1,1))
        {
            const s = words.items.len;
            try words.append(allocator, 0);
            try dxbc.appendDstReg(&words, allocator, .temp, 0, 0xF);
            try dxbc.appendSrcReg(&words, allocator, .input, 0, dxbc.SWIZZLE_XYZW, false, false);
            try dxbc.appendImm4f(&words, allocator, .{ 0.0, 0.0, 0.0, 0.0 });
            words.items[s] = dxbc.encodeOpcodeToken(.max, @intCast(words.items.len - s), 0);
        }
        {
            const s = words.items.len;
            try words.append(allocator, 0);
            try dxbc.appendDstReg(&words, allocator, .temp, 0, 0xF);
            try dxbc.appendSrcReg(&words, allocator, .temp, 0, dxbc.SWIZZLE_XYZW, false, false);
            try dxbc.appendImm4f(&words, allocator, .{ 1.0, 1.0, 1.0, 1.0 });
            words.items[s] = dxbc.encodeOpcodeToken(.min, @intCast(words.items.len - s), 0);
        }
        // dp3 o0.x, r0, l(1, 0, 0, 0); dp2 o0.y, r0, l(0, 1, 0, 0); mov o0.zw, r0.zw
        {
            const s = words.items.len;
            try words.append(allocator, 0);
            try dxbc.appendDstReg(&words, allocator, .output, 0, 0x1);
            try dxbc.appendSrcReg(&words, allocator, .temp, 0, dxbc.SWIZZLE_XYZW, false, false);
            try dxbc.appendImm4f(&words, allocator, .{ 1.0, 0.0, 0.0, 0.0 });
            words.items[s] = dxbc.encodeOpcodeToken(.dp3, @intCast(words.items.len - s), 0);
        }
        {
            const s = words.items.len;
            try words.append(allocator, 0);
            try dxbc.appendDstReg(&words, allocator, .output, 0, 0x2);
            try dxbc.appendSrcReg(&words, allocator, .temp, 0, dxbc.SWIZZLE_XYZW, false, false);
            try dxbc.appendImm4f(&words, allocator, .{ 0.0, 1.0, 0.0, 0.0 });
            words.items[s] = dxbc.encodeOpcodeToken(.dp2, @intCast(words.items.len - s), 0);
        }
        {
            const s = words.items.len;
            try words.append(allocator, 0);
            try dxbc.appendDstReg(&words, allocator, .output, 0, 0xC);
            try dxbc.appendSrcReg(&words, allocator, .temp, 0, dxbc.SWIZZLE_XYZW, false, false);
            words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(words.items.len - s), 0);
        }
        try words.append(allocator, dxbc.encodeOpcodeToken(.ret, 1, 0));

        const bin = try dxbc.buildTestDxbc(
            allocator,
            .vertex,
            5,
            0,
            &.{.{ .semantic_name = "POSITION", .register = 0 }},
            &.{.{ .semantic_name = "SV_Position", .system_value_type = .position, .register = 0 }},
            words.items,
        );
        defer allocator.free(bin);

        const spv = try compileDxbcToSpirv(allocator, bin);
        defer allocator.free(spv);
        try spirv.validateWithSpirvVal(allocator, spv, "e2e_vs");
    }

    // 2. End-to-end Pixel Shader
    {
        var words: std.ArrayList(u32) = .empty;
        defer words.deinit(allocator);

        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .output, 0, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .input, 0, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendImm4f(&words, allocator, .{ 0.25, 0.5, 0.75, 1.0 });
        words.items[s] = dxbc.encodeOpcodeToken(.mul, @intCast(words.items.len - s), 0);
        try words.append(allocator, dxbc.encodeOpcodeToken(.ret, 1, 0));

        const bin = try dxbc.buildTestDxbc(
            allocator,
            .pixel,
            5,
            0,
            &.{.{ .semantic_name = "COLOR", .register = 0 }},
            &.{.{ .semantic_name = "SV_Target", .system_value_type = .target, .register = 0 }},
            words.items,
        );
        defer allocator.free(bin);

        const spv = try compileDxbcToSpirv(allocator, bin);
        defer allocator.free(spv);
        try spirv.validateWithSpirvVal(allocator, spv, "e2e_ps");
    }

    // 3. End-to-end Compute Shader
    {
        var words: std.ArrayList(u32) = .empty;
        defer words.deinit(allocator);

        try words.append(allocator, dxbc.encodeOpcodeToken(.dcl_thread_group, 4, 0));
        try words.appendSlice(allocator, &.{ 8, 8, 1 });

        {
            const s = words.items.len;
            try words.append(allocator, 0);
            try dxbc.appendSlotOperand(&words, allocator, .unordered_access_view, 0);
            try words.append(allocator, 16);
            words.items[s] = dxbc.encodeOpcodeToken(.dcl_uav_structured, @intCast(words.items.len - s), 0);
        }
        {
            const s = words.items.len;
            try words.append(allocator, 0);
            try dxbc.appendDstReg(&words, allocator, .unordered_access_view, 0, 0xF);
            try dxbc.appendSpecialSrc(&words, allocator, .input_thread_id, dxbc.packSwizzle(0, 0, 0, 0));
            try dxbc.appendImm1u(&words, allocator, 0);
            try dxbc.appendImm4f(&words, allocator, .{ 1.0, 2.0, 3.0, 4.0 });
            words.items[s] = dxbc.encodeOpcodeToken(.store_structured, @intCast(words.items.len - s), 0);
        }
        try words.append(allocator, dxbc.encodeOpcodeToken(.ret, 1, 0));

        const bin = try dxbc.buildTestDxbc(allocator, .compute, 5, 0, &.{}, &.{}, words.items);
        defer allocator.free(bin);

        const spv = try compileDxbcToSpirv(allocator, bin);
        defer allocator.free(spv);
        try spirv.validateWithSpirvVal(allocator, spv, "e2e_cs");
    }
}
