// SPDX-License-Identifier: BSD-3-Clause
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
    return compileDxbcToSpirvWithOptions(allocator, bytes, .{});
}

pub const RET_TYPE_MASK: u8 = 0x03;
pub const RET_TYPE_DEPTH_COMPARE: u8 = 0x80;

pub const BindingReflection = extern struct {
    kind: u8 = 0, // @intFromEnum(ir.DescriptorKind)
    d3d_slot: u16 = 0,
    ret_type: u8 = 0, // (@intFromEnum(ir.ResourceReturnType) & RET_TYPE_MASK) | optional RET_TYPE_DEPTH_COMPARE
    binding: u32 = 0,
};

pub const CompiledSpirv = struct {
    words: []u32,
    bindings: []BindingReflection,
};

/// Compiles a DXBC SM 4.0/5.0 shader bytecode container into SPIR-V 1.6 words plus
/// declared descriptor binding reflection for exact Vulkan descriptor layout construction.
pub fn compileDxbcWithReflection(allocator: std.mem.Allocator, bytes: []const u8, options: spirv.EmitOptions) !CompiledSpirv {
    var decoded = try dxbc.decodeModule(allocator, bytes);
    defer decoded.deinit(allocator);

    var ir_mod = try ir.lowerDxbcToIr(allocator, &decoded);
    defer ir_mod.deinit(allocator);

    _ = try ir.optimize(allocator, &ir_mod);

    const words = try spirv.emitSpirvWithOptions(allocator, &ir_mod, options);
    errdefer allocator.free(words);

    const refl = try allocator.alloc(BindingReflection, ir_mod.bindings.items.len);
    for (ir_mod.bindings.items, 0..) |b, i| {
        refl[i] = .{
            .kind = @intFromEnum(b.kind),
            .d3d_slot = @intCast(@min(b.d3d_slot, std.math.maxInt(u16))),
            .ret_type = @intFromEnum(b.ret_type) | (if (b.is_depth_compare) RET_TYPE_DEPTH_COMPARE else 0),
            .binding = b.binding,
        };
    }
    return .{ .words = words, .bindings = refl };
}

/// Compiles a DXBC SM 4.0/5.0 shader bytecode container with explicit SPIR-V emission options
/// (such as gating `OpDemoteToHelperInvocation` -> `OpKill` fallback on devices lacking the feature).
pub fn compileDxbcToSpirvWithOptions(allocator: std.mem.Allocator, bytes: []const u8, options: spirv.EmitOptions) ![]u32 {
    const res = try compileDxbcWithReflection(allocator, bytes, options);
    allocator.free(res.bindings);
    return res.words;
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

test "End-to-end compileDxbcToSpirv with dynamic cbuffer, ICB, indexable temp, and oDepth" {
    const allocator = std.testing.allocator;
    var words: std.ArrayList(u32) = .empty;
    defer words.deinit(allocator);

    // dcl_immediateConstantBuffer { {1,0,0,1}, {0,1,0,1} }
    try words.append(allocator, @bitCast(dxbc.OpcodeToken{ .opcode = .customdata, .controls = 0, .length = 0 }));
    try words.append(allocator, 10); // 2 header dwords + 2 * 4 data dwords
    for ([8]f32{ 1.0, 0.0, 0.0, 1.0, 0.0, 1.0, 0.0, 1.0 }) |f| {
        try words.append(allocator, @bitCast(f));
    }

    // dcl_constantbuffer cb0[8], dynamicIndexed
    try words.append(allocator, dxbc.encodeOpcodeToken(.dcl_constantbuffer, 4, 1));
    try dxbc.appendCbufferSrc(&words, allocator, 0, 8, dxbc.SWIZZLE_XYZW);

    // dcl_temps 2
    try words.append(allocator, dxbc.encodeOpcodeToken(.dcl_temps, 2, 0));
    try words.append(allocator, 2);

    // dcl_indexableTemp x0[4], 4
    try words.append(allocator, dxbc.encodeOpcodeToken(.dcl_indexable_temp, 4, 0));
    try words.appendSlice(allocator, &.{ 0, 4, 4 });

    // mov r0.x, l(1)
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, 0, 0x1);
        try dxbc.appendImm1u(&words, allocator, 1);
        words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(words.items.len - s), 0);
    }

    // mov x0[r0.x], cb0[r0.x + 1]
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        // dst: x0[r0.x] (index0=imm32 0, index1=relative r0.x)
        try words.append(allocator, @bitCast(dxbc.OperandToken{
            .num_components = .four,
            .selection_mode = .mask,
            .comp_sel = 0xF,
            .operand_type = .indexable_temp,
            .index_dim = 2,
            .index0_repr = .immediate32,
            .index1_repr = .relative,
        }));
        try words.append(allocator, 0);
        try words.append(allocator, dxbc.encodeOperandToken(.temp, .four, .select1, 0, 1, false));
        try words.append(allocator, 0);
        // src: cb0[r0.x + 1] (index0=imm32 0, index1=immediate32_plus_relative 1 + r0.x)
        try words.append(allocator, @bitCast(dxbc.OperandToken{
            .num_components = .four,
            .selection_mode = .swizzle,
            .comp_sel = dxbc.SWIZZLE_XYZW,
            .operand_type = .constant_buffer,
            .index_dim = 2,
            .index0_repr = .immediate32,
            .index1_repr = .immediate32_plus_relative,
        }));
        try words.append(allocator, 0);
        try words.append(allocator, 1);
        try words.append(allocator, dxbc.encodeOperandToken(.temp, .four, .select1, 0, 1, false));
        try words.append(allocator, 0);
        words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(words.items.len - s), 0);
    }

    // add o0, x0[r0.x], icb[r0.x]
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .output, 0, 0xF);
        // src0: x0[r0.x]
        try words.append(allocator, @bitCast(dxbc.OperandToken{
            .num_components = .four,
            .selection_mode = .swizzle,
            .comp_sel = dxbc.SWIZZLE_XYZW,
            .operand_type = .indexable_temp,
            .index_dim = 2,
            .index0_repr = .immediate32,
            .index1_repr = .relative,
        }));
        try words.append(allocator, 0);
        try words.append(allocator, dxbc.encodeOperandToken(.temp, .four, .select1, 0, 1, false));
        try words.append(allocator, 0);
        // src1: icb[r0.x]
        try words.append(allocator, @bitCast(dxbc.OperandToken{
            .num_components = .four,
            .selection_mode = .swizzle,
            .comp_sel = dxbc.SWIZZLE_XYZW,
            .operand_type = .immediate_constant_buffer,
            .index_dim = 1,
            .index0_repr = .relative,
        }));
        try words.append(allocator, dxbc.encodeOperandToken(.temp, .four, .select1, 0, 1, false));
        try words.append(allocator, 0);
        words.items[s] = dxbc.encodeOpcodeToken(.add, @intCast(words.items.len - s), 0);
    }

    // mov oDepth, l(0.5)
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try words.append(allocator, dxbc.encodeOperandToken(.output_depth, .one, .mask, 0x1, 0, false));
        try dxbc.appendImm1f(&words, allocator, 0.5);
        words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(words.items.len - s), 0);
    }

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
    try spirv.validateWithSpirvVal(allocator, spv, "e2e_dyn_cb_icb_xtemp_odepth");
}

test "End-to-end compileDxbcToSpirv preserves SPIR-V RPO dominance for nested loop, breakc, if/else, and discard" {
    const allocator = std.testing.allocator;
    var words: std.ArrayList(u32) = .empty;
    defer words.deinit(allocator);

    // dcl_temps 2
    try words.append(allocator, dxbc.encodeOpcodeToken(.dcl_temps, 2, 0));
    try words.append(allocator, 2);

    // mov r0, v0
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, 0, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .input, 0, dxbc.SWIZZLE_XYZW, false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(words.items.len - s), 0);
    }

    // loop
    try words.append(allocator, dxbc.encodeOpcodeToken(.loop, 1, 0));

    // breakc_nz r0.x
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendSrcReg(&words, allocator, .temp, 0, dxbc.packSwizzle(0, 0, 0, 0), false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.breakc, @intCast(words.items.len - s), 1 << 7);
    }

    // if_nz r0.y
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendSrcReg(&words, allocator, .temp, 0, dxbc.packSwizzle(1, 1, 1, 1), false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.if_op, @intCast(words.items.len - s), 1 << 7);
    }

    // discard_nz r0.z
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendSrcReg(&words, allocator, .temp, 0, dxbc.packSwizzle(2, 2, 2, 2), false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.discard, @intCast(words.items.len - s), 1 << 7);
    }

    // add r0, r0, l(1, 0, 0, 0)
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, 0, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .temp, 0, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendImm4f(&words, allocator, .{ 1.0, 0.0, 0.0, 0.0 });
        words.items[s] = dxbc.encodeOpcodeToken(.add, @intCast(words.items.len - s), 0);
    }

    // else
    try words.append(allocator, dxbc.encodeOpcodeToken(.else_op, 1, 0));

    // break
    try words.append(allocator, dxbc.encodeOpcodeToken(.break_op, 1, 0));

    // endif
    try words.append(allocator, dxbc.encodeOpcodeToken(.endif, 1, 0));

    // endloop
    try words.append(allocator, dxbc.encodeOpcodeToken(.endloop, 1, 0));

    // mov o0, r0
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .output, 0, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .temp, 0, dxbc.SWIZZLE_XYZW, false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(words.items.len - s), 0);
    }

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
    try spirv.validateWithSpirvVal(allocator, spv, "e2e_rpo_loop_breakc_if_discard");
}

test "End-to-end compileDxbcToSpirv bitcasts integer vertex shader outputs cleanly" {
    const allocator = std.testing.allocator;
    var words: std.ArrayList(u32) = .empty;
    defer words.deinit(allocator);

    // mov o0, v0
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .output, 0, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .input, 0, dxbc.SWIZZLE_XYZW, false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(words.items.len - s), 0);
    }
    // mov o1.x, v1.x (uint output from SV_InstanceID)
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .output, 1, 0x1);
        try dxbc.appendSrcReg(&words, allocator, .input, 1, dxbc.packSwizzle(0, 0, 0, 0), false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(words.items.len - s), 0);
    }
    // mov o2, l(1, 2, 3, 4) (sint output)
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .output, 2, 0xF);
        try dxbc.appendImm4f(&words, allocator, .{ 1.0, 2.0, 3.0, 4.0 });
        words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(words.items.len - s), 0);
    }
    try words.append(allocator, dxbc.encodeOpcodeToken(.ret, 1, 0));

    const bin = try dxbc.buildTestDxbc(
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
            .{ .semantic_name = "TEXCOORD", .semantic_index = 6, .component_type = .uint32, .register = 1 },
            .{ .semantic_name = "TEXCOORD", .semantic_index = 7, .component_type = .sint32, .register = 2 },
        },
        words.items,
    );
    defer allocator.free(bin);

    const spv = try compileDxbcToSpirv(allocator, bin);
    defer allocator.free(spv);
    try spirv.validateWithSpirvVal(allocator, spv, "e2e_vs_int_outputs");
}

test "End-to-end compileDxbcToSpirv preserves partial output writes across if/else control flow" {
    const allocator = std.testing.allocator;
    var words: std.ArrayList(u32) = .empty;
    defer words.deinit(allocator);

    // mov o0, v0
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .output, 0, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .input, 0, dxbc.SWIZZLE_XYZW, false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(words.items.len - s), 0);
    }
    // mov o1.xy, l(1.0, 2.0, 0.0, 0.0)
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .output, 1, 0x3);
        try dxbc.appendImm4f(&words, allocator, .{ 1.0, 2.0, 0.0, 0.0 });
        words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(words.items.len - s), 0);
    }
    // if_nz v0.x
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendSrcReg(&words, allocator, .input, 0, dxbc.packSwizzle(0, 0, 0, 0), false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.if_op, @intCast(words.items.len - s), 1 << 7);
    }
    // mov o1.z, l(3.0, 3.0, 3.0, 3.0)
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .output, 1, 0x4);
        try dxbc.appendImm4f(&words, allocator, .{ 3.0, 3.0, 3.0, 3.0 });
        words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(words.items.len - s), 0);
    }
    try words.append(allocator, dxbc.encodeOpcodeToken(.else_op, 1, 0));
    // mov o1.z, l(4.0, 4.0, 4.0, 4.0)
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .output, 1, 0x4);
        try dxbc.appendImm4f(&words, allocator, .{ 4.0, 4.0, 4.0, 4.0 });
        words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(words.items.len - s), 0);
    }
    try words.append(allocator, dxbc.encodeOpcodeToken(.endif, 1, 0));
    // mov o1.w, l(5.0, 5.0, 5.0, 5.0)
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .output, 1, 0x8);
        try dxbc.appendImm4f(&words, allocator, .{ 5.0, 5.0, 5.0, 5.0 });
        words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(words.items.len - s), 0);
    }
    try words.append(allocator, dxbc.encodeOpcodeToken(.ret, 1, 0));

    const bin = try dxbc.buildTestDxbc(
        allocator,
        .vertex,
        5,
        0,
        &.{.{ .semantic_name = "POSITION", .register = 0 }},
        &.{
            .{ .semantic_name = "SV_Position", .system_value_type = .position, .register = 0 },
            .{ .semantic_name = "TEXCOORD", .semantic_index = 0, .register = 1 },
        },
        words.items,
    );
    defer allocator.free(bin);

    const spv = try compileDxbcToSpirv(allocator, bin);
    defer allocator.free(spv);
    try spirv.validateWithSpirvVal(allocator, spv, "e2e_partial_output_cf");
}

test "End-to-end compileDxbcToSpirv for SM5 switch, half-float, bitops, and gather4" {
    const allocator = std.testing.allocator;
    var words: std.ArrayList(u32) = .empty;
    defer words.deinit(allocator);

    try words.append(allocator, dxbc.encodeOpcodeToken(.dcl_temps, 2, 0));
    try words.append(allocator, 3);
    // dcl_resource t0, dcl_sampler s0
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendSlotOperand(&words, allocator, .resource, 0);
        try words.append(allocator, 0x5555);
        words.items[s] = dxbc.encodeOpcodeToken(.dcl_resource, @intCast(words.items.len - s), @intFromEnum(dxbc.ResourceDim.texture2d));
    }
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendSlotOperand(&words, allocator, .sampler, 0);
        words.items[s] = dxbc.encodeOpcodeToken(.dcl_sampler, @intCast(words.items.len - s), 0);
    }

    // f32tof16 r0, v0; f16tof32 r0, r0
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, 0, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .input, 0, dxbc.SWIZZLE_XYZW, false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.f32tof16, @intCast(words.items.len - s), 0);
    }
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, 0, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .temp, 0, dxbc.SWIZZLE_XYZW, false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.f16tof32, @intCast(words.items.len - s), 0);
    }
    // bfi r1, l(4,4,4,4), l(2,2,2,2), l(3,3,3,3), l(0,0,0,0); ubfe r1, l(4,4,4,4), l(2,2,2,2), r1
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, 1, 0xF);
        try dxbc.appendImm4u(&words, allocator, .{ 4, 4, 4, 4 });
        try dxbc.appendImm4u(&words, allocator, .{ 2, 2, 2, 2 });
        try dxbc.appendImm4u(&words, allocator, .{ 3, 3, 3, 3 });
        try dxbc.appendImm4u(&words, allocator, .{ 0, 0, 0, 0 });
        words.items[s] = dxbc.encodeOpcodeToken(.bfi, @intCast(words.items.len - s), 0);
    }
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, 1, 0xF);
        try dxbc.appendImm4u(&words, allocator, .{ 4, 4, 4, 4 });
        try dxbc.appendImm4u(&words, allocator, .{ 2, 2, 2, 2 });
        try dxbc.appendSrcReg(&words, allocator, .temp, 1, dxbc.SWIZZLE_XYZW, false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.ubfe, @intCast(words.items.len - s), 0);
    }
    // countbits r1, r1; firstbit_lo r1, r1
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, 1, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .temp, 1, dxbc.SWIZZLE_XYZW, false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.countbits, @intCast(words.items.len - s), 0);
    }
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, 1, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .temp, 1, dxbc.SWIZZLE_XYZW, false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.firstbit_lo, @intCast(words.items.len - s), 0);
    }
    // gather4 r2, v0, t0, s0
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, 2, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .input, 0, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendSlotOperand(&words, allocator, .resource, 0);
        try dxbc.appendSlotOperand(&words, allocator, .sampler, 0);
        words.items[s] = dxbc.encodeOpcodeToken(.gather4, @intCast(words.items.len - s), 0);
    }
    // switch r1.x -> case 0 -> mov o0, r0 -> break -> default -> mov o0, r2 -> break -> endswitch
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendSrcReg(&words, allocator, .temp, 1, dxbc.packSwizzle(0, 0, 0, 0), false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.switch_op, @intCast(words.items.len - s), 0);
    }
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendImm1u(&words, allocator, 0);
        words.items[s] = dxbc.encodeOpcodeToken(.case_op, @intCast(words.items.len - s), 0);
    }
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .output, 0, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .temp, 0, dxbc.SWIZZLE_XYZW, false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(words.items.len - s), 0);
    }
    try words.append(allocator, dxbc.encodeOpcodeToken(.break_op, 1, 0));
    try words.append(allocator, dxbc.encodeOpcodeToken(.default_op, 1, 0));
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .output, 0, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .temp, 2, dxbc.SWIZZLE_XYZW, false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(words.items.len - s), 0);
    }
    try words.append(allocator, dxbc.encodeOpcodeToken(.break_op, 1, 0));
    try words.append(allocator, dxbc.encodeOpcodeToken(.endswitch, 1, 0));
    try words.append(allocator, dxbc.encodeOpcodeToken(.ret, 1, 0));

    const bin = try dxbc.buildTestDxbc(
        allocator,
        .pixel,
        5,
        0,
        &.{.{ .semantic_name = "TEXCOORD", .register = 0 }},
        &.{.{ .semantic_name = "SV_Target", .system_value_type = .target, .register = 0 }},
        words.items,
    );
    defer allocator.free(bin);

    const spv = try compileDxbcToSpirv(allocator, bin);
    defer allocator.free(spv);
    try spirv.validateWithSpirvVal(allocator, spv, "e2e_sm5_switch_bitops");
}

test "End-to-end compileDxbcToSpirv for SM5 CS with TGSM, sync, atomics, and typed UAV image" {
    const allocator = std.testing.allocator;
    var words: std.ArrayList(u32) = .empty;
    defer words.deinit(allocator);

    try words.append(allocator, dxbc.encodeOpcodeToken(.dcl_thread_group, 4, 0));
    try words.appendSlice(allocator, &.{ 8, 8, 1 });
    try words.append(allocator, dxbc.encodeOpcodeToken(.dcl_temps, 2, 0));
    try words.append(allocator, 1);

    // dcl_tgsm_structured g0, 16, 64
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendSlotOperand(&words, allocator, .thread_group_shared_memory, 0);
        try words.appendSlice(allocator, &.{ 16, 64 });
        words.items[s] = dxbc.encodeOpcodeToken(.dcl_tgsm_structured, @intCast(words.items.len - s), 0);
    }
    // dcl_uav_typed_texture2d u0
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendSlotOperand(&words, allocator, .unordered_access_view, 0);
        try words.append(allocator, 0x5555);
        words.items[s] = dxbc.encodeOpcodeToken(.dcl_uav_typed, @intCast(words.items.len - s), @intFromEnum(dxbc.ResourceDim.texture2d));
    }
    // store_tgsm_structured g0, vThreadIDInGroup.x, l(0), l(1,2,3,4)
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .thread_group_shared_memory, 0, 0xF);
        try dxbc.appendSpecialSrc(&words, allocator, .input_thread_id_in_group, dxbc.packSwizzle(0, 0, 0, 0));
        try dxbc.appendImm1u(&words, allocator, 0);
        try dxbc.appendImm4f(&words, allocator, .{ 1.0, 2.0, 3.0, 4.0 });
        words.items[s] = dxbc.encodeOpcodeToken(.store_structured, @intCast(words.items.len - s), 0);
    }
    // sync_g_t (controls bits 0|1 = 3)
    try words.append(allocator, dxbc.encodeOpcodeToken(.sync, 1, 3));
    // atomic_iadd g0, l(0, 0, 0, 0), l(1)
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendSlotOperand(&words, allocator, .thread_group_shared_memory, 0);
        try dxbc.appendImm4u(&words, allocator, .{ 0, 0, 0, 0 });
        try dxbc.appendImm1u(&words, allocator, 1);
        words.items[s] = dxbc.encodeOpcodeToken(.atomic_iadd, @intCast(words.items.len - s), 0);
    }
    // ld_uav_typed r0, vThreadGroupID.xyzw, u0
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, 0, 0xF);
        try dxbc.appendSpecialSrc(&words, allocator, .input_thread_group_id, dxbc.SWIZZLE_XYZW);
        try dxbc.appendSlotOperand(&words, allocator, .unordered_access_view, 0);
        words.items[s] = dxbc.encodeOpcodeToken(.ld_uav_typed, @intCast(words.items.len - s), 0);
    }
    // store_uav_typed u0, vThreadID.xyzw, r0
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .unordered_access_view, 0, 0xF);
        try dxbc.appendSpecialSrc(&words, allocator, .input_thread_id, dxbc.SWIZZLE_XYZW);
        try dxbc.appendSrcReg(&words, allocator, .temp, 0, dxbc.SWIZZLE_XYZW, false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.store_uav_typed, @intCast(words.items.len - s), 0);
    }
    try words.append(allocator, dxbc.encodeOpcodeToken(.ret, 1, 0));

    const bin = try dxbc.buildTestDxbc(allocator, .compute, 5, 0, &.{}, &.{}, words.items);
    defer allocator.free(bin);

    const spv = try compileDxbcToSpirv(allocator, bin);
    defer allocator.free(spv);
    try spirv.validateWithSpirvVal(allocator, spv, "e2e_sm5_cs_tgsm_uav");
}
