// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Typed SSA/CFG shader intermediate representation, DXBC lowering, and
// optimization passes (constant folding + dead-code elimination) built from scratch in Zig.

const std = @import("std");
const dxbc = @import("dxbc.zig");
const ir_h = @import("ir_core_h");

pub const ValueId = u32;
pub const BlockId = u32;
// Sentinel SSA value ID: if this bastard ever leaks into an emitted operand, the entire CFG gets yeeted straight into the sun with its pants around its ankles.
pub const INVALID_VALUE: ValueId = std.math.maxInt(ValueId);

pub const ShaderStage = enum {
    vertex,
    geometry,
    fragment,
    compute,
};

pub const ScalarType = enum {
    void,
    bool,
    f32,
    i32,
    u32,
};

pub const Type = union(enum) {
    scalar: ScalarType,
    vector: struct {
        elem: ScalarType,
        count: u8,
    },

    pub const void_ty: Type = .{ .scalar = .void };
    pub const bool_ty: Type = .{ .scalar = .bool };
    pub const f32_ty: Type = .{ .scalar = .f32 };
    pub const i32_ty: Type = .{ .scalar = .i32 };
    pub const u32_ty: Type = .{ .scalar = .u32 };
    pub const vec2f: Type = .{ .vector = .{ .elem = .f32, .count = 2 } };
    pub const vec3f: Type = .{ .vector = .{ .elem = .f32, .count = 3 } };
    pub const vec4f: Type = .{ .vector = .{ .elem = .f32, .count = 4 } };
    pub const vec2u: Type = .{ .vector = .{ .elem = .u32, .count = 2 } };
    pub const vec3u: Type = .{ .vector = .{ .elem = .u32, .count = 3 } };
    pub const vec4u: Type = .{ .vector = .{ .elem = .u32, .count = 4 } };
    pub const vec2i: Type = .{ .vector = .{ .elem = .i32, .count = 2 } };
    pub const vec3i: Type = .{ .vector = .{ .elem = .i32, .count = 3 } };
    pub const vec4i: Type = .{ .vector = .{ .elem = .i32, .count = 4 } };
    pub const vec4b: Type = .{ .vector = .{ .elem = .bool, .count = 4 } };

    pub fn eql(a: Type, b: Type) bool {
        return std.meta.eql(a, b);
    }
};

pub const Builtin = enum {
    none,
    position,
    frag_coord,
    frag_color,
    frag_depth,
    front_facing,
    vertex_id,
    instance_id,
    global_invocation_id,
    workgroup_id,
    local_invocation_id,
    local_invocation_index,
    primitive_id,
    sample_mask,
    layer,
    gs_invocation_id,
};

pub const IoDirection = enum {
    input,
    output,
};

pub const IoVar = struct {
    register: u32,
    direction: IoDirection,
    location: u32,
    builtin: Builtin,
    ty: Type,
    semantic_name: []const u8,
    semantic_index: u32,
    mask: u4 = 0xF,
    interp: dxbc.InterpolationMode = .undefined,
};

pub const ResourceReturnType = enum(u8) {
    float = 0,
    uint = 1,
    sint = 2,
};

pub const DescriptorKind = enum {
    uniform_buffer,
    sampled_image_2d,
    sampled_image_3d,
    sampled_image_cube,
    sampled_image_2d_array,
    sampled_image_cube_array,
    uniform_texel_buffer,
    sampler,
    storage_buffer_ro,
    storage_buffer_rw,
    storage_image_2d,
    storage_image_2d_array,
    storage_image_3d,
    storage_texel_buffer,
    uav_counter,
};

/// Flat Vulkan descriptor set 0 binding layout bases:
/// - VS/CS: b# 0..15, t# 16..143, s# 144..159, u# 160..223
/// - PS:    offset by +256 so VS and PS slots never collide in Set 0
pub const BindingBase = struct {
    pub const cbuffer: u32 = 0;
    pub const srv: u32 = 16;
    pub const sampler: u32 = 144;
    pub const uav: u32 = 160;
    pub const uav_counter: u32 = 224;
    pub const fragment_offset: u32 = 256;
    pub const geometry_offset: u32 = 512;

    pub fn stageOffset(stage: ShaderStage) u32 {
        return ir_h.ir_core_h__ir_binding_stage_offset(@intFromEnum(stage));
    }

    pub fn bindingFor(stage: ShaderStage, kind: DescriptorKind, slot: u32) u32 {
        return ir_h.ir_core_h__ir_binding_for(@intFromEnum(stage), @intFromEnum(kind), slot);
    }
};

pub const DescriptorBinding = struct {
    kind: DescriptorKind,
    d3d_slot: u32,
    set: u32 = 0,
    binding: u32,
    cbuffer_vec4_count: u32 = 0,
    stride_bytes: u32 = 4,
    ret_type: ResourceReturnType = .float,
    is_typed_uav_buf: bool = false,
    is_structured: bool = false,
    is_depth_compare: bool = false,
    is_1d: bool = false,
};

pub const BinaryOp = struct { lhs: ValueId, rhs: ValueId };
pub const BitfieldExtractOp = struct { width: ValueId, offset: ValueId, src: ValueId };
pub const SampleDrefOp = struct { texture_binding: u32, sampler_binding: u32, coord: ValueId, dref: ValueId, const_offset: ?[3]i8 = null };
pub const AtomicKind = enum { iadd, bit_and, bit_or, bit_xor, xchg, cmp_xchg, imin, imax, umin, umax };
pub const SwitchCase = struct { literal: u32, target: BlockId };
pub const TgsmDecl = struct { reg: u32, word_count: u32, stride_bytes: u32, is_structured: bool = false };

pub const IrOp = union(enum) {
    dead,
    const_f32: f32,
    const_u32: u32,
    const_i32: i32,
    const_bool: bool,
    const_vec4f: [4]f32,
    const_vec4u: [4]u32,
    const_vec4i: [4]i32,

    load_input: struct { io_index: u32 },
    load_gs_input: struct { io_index: u32, vertex_index: ValueId },
    store_output: struct { io_index: u32, value: ValueId },
    emit_vertex: void,
    end_primitive: void,
    load_temp: struct { temp_reg: u32 },
    store_temp: struct { temp_reg: u32, value: ValueId },

    load_cbuffer: struct { binding_index: u32, vec4_index: u32 },
    load_cbuffer_dynamic: struct { binding_index: u32, vec4_index: ValueId },
    load_icb: struct { index: ValueId },
    load_indexable_temp: struct { array_index: u32, elem_index: ValueId },
    store_indexable_temp: struct { array_index: u32, elem_index: ValueId, value: ValueId },
    bool_to_vec4f_mask: ValueId,
    sample_2d: struct { texture_binding: u32, sampler_binding: u32, coord: ValueId, const_offset: ?[3]i8 = null },
    sample_2d_lod: struct { texture_binding: u32, sampler_binding: u32, coord: ValueId, lod: ValueId, const_offset: ?[3]i8 = null },
    sample_2d_bias: struct { texture_binding: u32, sampler_binding: u32, coord: ValueId, bias: ValueId, const_offset: ?[3]i8 = null },
    sample_2d_grad: struct { texture_binding: u32, sampler_binding: u32, coord: ValueId, ddx: ValueId, ddy: ValueId, const_offset: ?[3]i8 = null },
    sample_2d_dref: SampleDrefOp,
    sample_2d_dref_lz: SampleDrefOp,
    texel_fetch_2d: struct { texture_binding: u32, coord: ValueId, lod: ValueId, const_offset: ?[3]i8 = null },
    resinfo_2d: struct { texture_binding: u32, mip_level: ValueId, return_type: dxbc.ResinfoReturnType },
    gather4: struct { texture_binding: u32, sampler_binding: u32, coord: ValueId, component: u32, const_offset: ?[3]i8 = null, dyn_offset: ?ValueId = null },
    gather4_c: struct { texture_binding: u32, sampler_binding: u32, coord: ValueId, dref: ValueId, const_offset: ?[3]i8 = null, dyn_offset: ?ValueId = null },
    lod_query: struct { texture_binding: u32, sampler_binding: u32, coord: ValueId },
    load_uav_typed: struct { binding_index: u32, coord: ValueId },
    store_uav_typed: struct { binding_index: u32, coord: ValueId, value: ValueId },
    load_tgsm_raw: struct { tgsm_index: u32, byte_offset: ValueId },
    store_tgsm_raw: struct { tgsm_index: u32, byte_offset: ValueId, value: ValueId, write_mask: u4 },
    load_tgsm_structured: struct { tgsm_index: u32, elem_index: ValueId, byte_offset: ValueId },
    store_tgsm_structured: struct { tgsm_index: u32, elem_index: ValueId, byte_offset: ValueId, value: ValueId, write_mask: u4 },
    sync_barrier: u4,
    uav_counter_op: struct { counter_binding: u32, is_consume: bool },
    atomic_uav: struct {
        binding_index: u32,
        elem_index: ValueId,
        byte_offset: ValueId,
        op: AtomicKind,
        src0: ValueId,
        src1: ValueId,
        is_structured: bool,
        returns_old: bool,
    },
    atomic_tgsm: struct {
        tgsm_index: u32,
        elem_index: ValueId,
        byte_offset: ValueId,
        op: AtomicKind,
        src0: ValueId,
        src1: ValueId,
        is_structured: bool,
        returns_old: bool,
    },
    load_structured: struct { binding_index: u32, elem_index: ValueId, byte_offset: ValueId },
    store_structured: struct {
        binding_index: u32,
        elem_index: ValueId,
        byte_offset: ValueId,
        value: ValueId,
        write_mask: u4,
    },
    load_raw: struct { binding_index: u32, byte_offset: ValueId },
    store_raw: struct {
        binding_index: u32,
        byte_offset: ValueId,
        value: ValueId,
        write_mask: u4,
    },

    demote,
    ddx: ValueId,
    ddx_coarse: ValueId,
    ddx_fine: ValueId,
    ddy: ValueId,
    ddy_coarse: ValueId,
    ddy_fine: ValueId,

    swizzle: struct { src: ValueId, swizzle: [4]u2, out_count: u8 },
    write_mask_merge: struct { dst: ValueId, src: ValueId, mask: u4 },
    extract: struct { src: ValueId, index: u8 },
    splat_f32_to_vec4: ValueId,
    vec3u_to_vec4f_bits: ValueId,
    bitcast_f32_to_u32: ValueId,
    bitcast_u32_to_f32: ValueId,
    bitcast_u32_to_i32: ValueId,
    bitcast_i32_to_u32: ValueId,
    bitcast_vec4f_to_vec4u: ValueId,
    bitcast_vec4f_to_vec4i: ValueId,
    bitcast_vec4u_to_vec4f: ValueId,
    bitcast_vec4i_to_vec4f: ValueId,
    bitcast_vec4u_to_vec4i: ValueId,
    bitcast_vec4i_to_vec4u: ValueId,

    ftoi: ValueId,
    ftou: ValueId,
    itof: ValueId,
    utof: ValueId,

    fadd: BinaryOp,
    fmul: BinaryOp,
    fdiv: BinaryOp,
    fmad: struct { a: ValueId, b: ValueId, c: ValueId },
    fmin: BinaryOp,
    fmax: BinaryOp,
    fneg: ValueId,
    fabs: ValueId,
    fsat: ValueId,
    fsqrt: ValueId,
    frsq: ValueId,
    fsin: ValueId,
    fcos: ValueId,
    flog2: ValueId,
    fexp2: ValueId,
    ffrc: ValueId,
    fround_ne: ValueId,
    fround_ni: ValueId,
    fround_pi: ValueId,
    fround_z: ValueId,
    dp2: BinaryOp,
    dp3: BinaryOp,
    dp4: BinaryOp,
    movc: struct { cond: ValueId, true_val: ValueId, false_val: ValueId },
    feq: BinaryOp,
    fne: BinaryOp,
    flt: BinaryOp,
    fge: BinaryOp,

    uadd: BinaryOp,
    umul: BinaryOp,
    iadd: BinaryOp,
    imul_lo: BinaryOp,
    smul_hi: BinaryOp,
    umul_lo: BinaryOp,
    umul_hi: BinaryOp,
    udiv: BinaryOp,
    umod: BinaryOp,
    ishl: BinaryOp,
    ishr: BinaryOp,
    ushr: BinaryOp,
    bit_and: BinaryOp,
    bit_or: BinaryOp,
    bit_xor: BinaryOp,
    bit_not: ValueId,
    ineg: ValueId,
    iabs: ValueId,
    ieq: BinaryOp,
    ine: BinaryOp,
    ilt: BinaryOp,
    ige: BinaryOp,
    ult: BinaryOp,
    uge: BinaryOp,
    imin: BinaryOp,
    imax: BinaryOp,
    umin: BinaryOp,
    umax: BinaryOp,

    test_nonzero: ValueId, // scalar f32 or u32 -> bool (bitcast u32 != 0)
    test_zero: ValueId, // scalar f32 or u32 -> bool (bitcast u32 == 0)

    f32tof16: ValueId,
    f16tof32: ValueId,
    uaddc_sum: BinaryOp,
    uaddc_carry: BinaryOp,
    usubb_diff: BinaryOp,
    usubb_borrow: BinaryOp,
    countbits: ValueId,
    firstbit_hi: ValueId,
    firstbit_lo: ValueId,
    firstbit_shi: ValueId,
    bfrev: ValueId,
    ubfe: BitfieldExtractOp,
    ibfe: BitfieldExtractOp,
    bfi: struct { width: ValueId, offset: ValueId, insert: ValueId, base: ValueId },
};

pub const IrInst = struct {
    ty: Type,
    op: IrOp,
};

pub const MergeHint = union(enum) {
    none,
    selection: struct { merge_block: BlockId },
    loop: struct { merge_block: BlockId, continue_block: BlockId },
};

pub const Terminator = union(enum) {
    none,
    ret,
    branch: BlockId,
    cond_branch: struct {
        cond: ValueId,
        true_block: BlockId,
        false_block: BlockId,
    },
    switch_branch: struct {
        selector: ValueId,
        default_block: BlockId,
        cases: []SwitchCase,
    },
};

pub const BasicBlock = struct {
    id: BlockId,
    insts: std.ArrayList(ValueId) = .empty,
    merge: MergeHint = .none,
    terminator: Terminator = .none,

    pub fn deinit(self: *BasicBlock, allocator: std.mem.Allocator) void {
        self.insts.deinit(allocator);
        switch (self.terminator) {
            .switch_branch => |sb| if (sb.cases.len > 0) allocator.free(sb.cases),
            else => {},
        }
    }
};

pub const IndexableTempDecl = struct {
    reg: u32,
    count: u32,
};

pub const IrModule = struct {
    stage: ShaderStage,
    workgroup_size: [3]u32 = .{ 1, 1, 1 },
    gs_input_vertices: u32 = 3,
    gs_input_primitive: u32 = 3,
    gs_output_topology: u32 = 5,
    gs_max_output_vertices: u32 = 3,
    gs_invocations: u32 = 1,
    temp_count: u32 = 0,
    uses_temp_slots: bool = false,
    io_vars: std.ArrayList(IoVar) = .empty,
    bindings: std.ArrayList(DescriptorBinding) = .empty,
    icb_data: [][4]u32 = &.{},
    indexable_temps: std.ArrayList(IndexableTempDecl) = .empty,
    tgsm_decls: std.ArrayList(TgsmDecl) = .empty,
    values: std.ArrayList(IrInst) = .empty,
    blocks: std.ArrayList(BasicBlock) = .empty,

    pub fn deinit(self: *IrModule, allocator: std.mem.Allocator) void {
        self.io_vars.deinit(allocator);
        self.bindings.deinit(allocator);
        if (self.icb_data.len > 0) allocator.free(self.icb_data);
        self.indexable_temps.deinit(allocator);
        self.tgsm_decls.deinit(allocator);
        self.values.deinit(allocator);
        for (self.blocks.items) |*blk| blk.deinit(allocator);
        self.blocks.deinit(allocator);
    }

    pub fn addBlock(self: *IrModule, allocator: std.mem.Allocator) !BlockId {
        const id: BlockId = @intCast(self.blocks.items.len);
        try self.blocks.append(allocator, .{ .id = id });
        return id;
    }

    pub fn emit(self: *IrModule, allocator: std.mem.Allocator, block_id: BlockId, ty: Type, op: IrOp) !ValueId {
        const id: ValueId = @intCast(self.values.items.len);
        try self.values.append(allocator, .{ .ty = ty, .op = op });
        try self.blocks.items[block_id].insts.append(allocator, id);
        return id;
    }
};

pub const LowerError = error{
    UnsupportedStage,
    UnsupportedOpcode,
    UnsupportedOperand,
    UnbalancedControlFlow,
    InvalidRegister,
    MissingBinding,
    OutOfMemory,
};

fn mapStage(pt: dxbc.ProgramType) LowerError!ShaderStage {
    const mapped = ir_h.ir_core_h__ir_map_stage(@intFromEnum(pt));
    if (mapped < 0) return error.UnsupportedStage;
    return @enumFromInt(@as(u32, @intCast(mapped)));
}

fn mapBuiltin(stage: ShaderStage, dir: IoDirection, sv: dxbc.SystemValueType, sem: []const u8) Builtin {
    const sp: [*c]u8 = if (sem.len == 0) null else @constCast(sem.ptr);
    const b = ir_h.ir_core_h__ir_map_builtin(@intFromEnum(stage), @intFromEnum(dir), @intFromEnum(sv), sp, sem.len);
    return @enumFromInt(b);
}

fn mapIoType(comp: dxbc.RegisterComponentType, builtin: Builtin) Type {
    return switch (ir_h.ir_core_h__ir_map_io_type_tag(@intFromEnum(comp), @intFromEnum(builtin))) {
        0 => Type.u32_ty,
        1 => Type.i32_ty,
        2 => Type.bool_ty,
        3 => Type.f32_ty,
        4 => Type.vec3u,
        5 => Type.vec4u,
        6 => Type.vec4i,
        else => Type.vec4f,
    };
}

const CfFrame = union(enum) {
    if_block: struct {
        else_block: BlockId,
        merge_block: BlockId,
        has_else: bool,
    },
    loop_block: struct {
        header_block: BlockId,
        continue_block: BlockId,
        merge_block: BlockId,
    },
    switch_block: struct {
        header_block: BlockId,
        merge_block: BlockId,
        default_block: ?BlockId,
        selector: ValueId,
        cases: std.ArrayList(SwitchCase),
        has_cur_body: bool,
    },
};

const LowerCtx = struct {
    allocator: std.mem.Allocator,
    ir: *IrModule,
    cur_block: BlockId,
    block_terminated: bool = false,
    has_control_flow: bool = false,
    ssa_regs: std.ArrayList(ValueId) = .empty,
    reg_dirty: std.ArrayList(bool) = .empty,
    out_regs: std.ArrayList(ValueId) = .empty,
    out_shadow_temps: std.ArrayList(u32) = .empty,
    cf_stack: std.ArrayList(CfFrame) = .empty,
    thread_id_io: ?u32 = null,
    workgroup_id_io: ?u32 = null,
    local_id_io: ?u32 = null,
    local_idx_io: ?u32 = null,
    prim_id_io: ?u32 = null,
    sample_mask_io: ?u32 = null,
    gs_invoc_io: ?u32 = null,

    fn deinit(self: *LowerCtx) void {
        self.ssa_regs.deinit(self.allocator);
        self.reg_dirty.deinit(self.allocator);
        self.out_regs.deinit(self.allocator);
        self.out_shadow_temps.deinit(self.allocator);
        for (self.cf_stack.items) |*f| {
            switch (f.*) {
                .switch_block => |*sb| sb.cases.deinit(self.allocator),
                else => {},
            }
        }
        self.cf_stack.deinit(self.allocator);
    }

    fn ensureOutShadowTemp(self: *LowerCtx, io_idx: u32) !u32 {
        while (self.out_shadow_temps.items.len <= io_idx) {
            try self.out_shadow_temps.append(self.allocator, INVALID_VALUE);
        }
        if (self.out_shadow_temps.items[io_idx] == INVALID_VALUE) {
            const slot = self.ir.temp_count;
            try self.ensureTempCount(slot + 1);
            self.out_shadow_temps.items[io_idx] = slot;
            self.ir.uses_temp_slots = true;
        }
        return self.out_shadow_temps.items[io_idx];
    }

    fn ensureTempCount(self: *LowerCtx, count: u32) !void {
        if (count > self.ir.temp_count) self.ir.temp_count = count;
        while (self.ssa_regs.items.len < self.ir.temp_count) {
            try self.ssa_regs.append(self.allocator, INVALID_VALUE);
            try self.reg_dirty.append(self.allocator, false);
        }
    }

    fn flushDirtyTemps(self: *LowerCtx) !void {
        if (!self.has_control_flow or self.block_terminated) return;
        for (self.ssa_regs.items, 0..) |val, idx| {
            if (self.reg_dirty.items[idx] and val != INVALID_VALUE) {
                self.ir.uses_temp_slots = true;
                _ = try self.ir.emit(self.allocator, self.cur_block, Type.void_ty, .{
                    .store_temp = .{ .temp_reg = @intCast(idx), .value = val },
                });
                self.reg_dirty.items[idx] = false;
            }
        }
    }

    fn invalidateSsaCache(self: *LowerCtx) void {
        @memset(self.ssa_regs.items, INVALID_VALUE);
        @memset(self.reg_dirty.items, false);
    }

    fn findOrCreateIo(self: *LowerCtx, dir: IoDirection, reg: u32) !u32 {
        for (self.ir.io_vars.items, 0..) |io, idx| {
            if (io.direction == dir and io.register == reg) return @intCast(idx);
        }
        const idx: u32 = @intCast(self.ir.io_vars.items.len);
        const builtin: Builtin = if (self.ir.stage == .fragment and dir == .output) .frag_color else .none;
        try self.ir.io_vars.append(self.allocator, .{
            .register = reg,
            .direction = dir,
            .location = reg,
            .builtin = builtin,
            .ty = Type.vec4f,
            .semantic_name = "",
            .semantic_index = 0,
        });
        return idx;
    }

    fn ensureThreadIdIo(self: *LowerCtx) !u32 {
        if (self.thread_id_io) |idx| return idx;
        const idx: u32 = @intCast(self.ir.io_vars.items.len);
        try self.ir.io_vars.append(self.allocator, .{
            .register = std.math.maxInt(u32),
            .direction = .input,
            .location = 0,
            .builtin = .global_invocation_id,
            .ty = Type.vec3u,
            .semantic_name = "SV_DispatchThreadID",
            .semantic_index = 0,
        });
        self.thread_id_io = idx;
        return idx;
    }

    fn ensureBuiltinVec3uIo(self: *LowerCtx, cache: *?u32, reg_tag: u32, builtin: Builtin, sem: []const u8) !u32 {
        if (cache.*) |idx| return idx;
        const idx: u32 = @intCast(self.ir.io_vars.items.len);
        try self.ir.io_vars.append(self.allocator, .{
            .register = reg_tag,
            .direction = .input,
            .location = 0,
            .builtin = builtin,
            .ty = if (builtin == .local_invocation_index or builtin == .primitive_id or builtin == .sample_mask) Type.u32_ty else Type.vec3u,
            .semantic_name = sem,
            .semantic_index = 0,
        });
        cache.* = idx;
        return idx;
    }

    fn findOrCreateTgsm(self: *LowerCtx, reg: u32, word_count: u32, stride_bytes: u32) !u32 {
        const safe_stride = @max(stride_bytes, 4);
        const safe_words = @max(word_count, 1);
        for (self.ir.tgsm_decls.items, 0..) |*t, i| {
            if (t.reg == reg) {
                if (safe_words > t.word_count) t.word_count = safe_words;
                if (t.stride_bytes == 0) t.stride_bytes = safe_stride;
                return @intCast(i);
            }
        }
        const idx: u32 = @intCast(self.ir.tgsm_decls.items.len);
        try self.ir.tgsm_decls.append(self.allocator, .{
            .reg = reg,
            .word_count = safe_words,
            .stride_bytes = safe_stride,
        });
        return idx;
    }

    fn findOrCreateSrvTexture(self: *LowerCtx, slot: u32) !u32 {
        for (self.ir.bindings.items, 0..) |b, idx| {
            if (b.d3d_slot == slot) {
                switch (b.kind) {
                    .sampled_image_2d, .sampled_image_3d, .sampled_image_cube, .sampled_image_2d_array, .sampled_image_cube_array, .uniform_texel_buffer => return @intCast(idx),
                    else => {},
                }
            }
        }
        return self.findOrCreateBinding(.sampled_image_2d, slot, 0, 0);
    }

    fn findUavBinding(self: *LowerCtx, slot: u32) !u32 {
        for (self.ir.bindings.items, 0..) |b, idx| {
            if (b.d3d_slot == slot) {
                switch (b.kind) {
                    .storage_buffer_rw, .storage_image_2d, .storage_image_2d_array, .storage_image_3d, .storage_texel_buffer => return @intCast(idx),
                    else => {},
                }
            }
        }
        return self.findOrCreateBinding(.storage_buffer_rw, slot, 0, 16);
    }

    fn findOrCreateBinding(
        self: *LowerCtx,
        kind: DescriptorKind,
        slot: u32,
        cbuffer_vec4_count: u32,
        stride_bytes: u32,
    ) !u32 {
        for (self.ir.bindings.items, 0..) |*b, idx| {
            if (b.kind == kind and b.d3d_slot == slot) {
                if (cbuffer_vec4_count > b.cbuffer_vec4_count) b.cbuffer_vec4_count = cbuffer_vec4_count;
                if (b.stride_bytes == 0 and stride_bytes != 0) b.stride_bytes = stride_bytes;
                return @intCast(idx);
            }
        }
        const binding_num = BindingBase.bindingFor(self.ir.stage, kind, slot);
        const idx: u32 = @intCast(self.ir.bindings.items.len);
        try self.ir.bindings.append(self.allocator, .{
            .kind = kind,
            .d3d_slot = slot,
            .set = 0,
            .binding = binding_num,
            .cbuffer_vec4_count = cbuffer_vec4_count,
            .stride_bytes = if (stride_bytes == 0) 4 else stride_bytes,
        });
        return idx;
    }

    fn readTemp(self: *LowerCtx, reg: u32) !ValueId {
        try self.ensureTempCount(reg + 1);
        if (self.ssa_regs.items[reg] != INVALID_VALUE) {
            return self.ssa_regs.items[reg];
        }
        if (self.has_control_flow or self.ir.uses_temp_slots) {
            self.ir.uses_temp_slots = true;
            const v = try self.ir.emit(self.allocator, self.cur_block, Type.vec4f, .{
                .load_temp = .{ .temp_reg = reg },
            });
            self.ssa_regs.items[reg] = v;
            return v;
        }
        // Uninitialized straight-line temp defaults to vec4(0).
        const z = try self.ir.emit(self.allocator, self.cur_block, Type.vec4f, .{
            .const_vec4f = .{ 0.0, 0.0, 0.0, 0.0 },
        });
        self.ssa_regs.items[reg] = z;
        return z;
    }

    fn applySwizzle(self: *LowerCtx, val: ValueId, sw: [4]u2) LowerError!ValueId {
        if (sw[0] == 0 and sw[1] == 1 and sw[2] == 2 and sw[3] == 3) return val;
        return self.ir.emit(self.allocator, self.cur_block, Type.vec4f, .{
            .swizzle = .{ .src = val, .swizzle = sw, .out_count = 4 },
        });
    }

    fn safeMinCount(offset_raw: u32) u32 {
        const signed: i32 = @bitCast(offset_raw);
        if (signed < 0 or signed >= 4096) return 1;
        return @as(u32, @intCast(signed)) + 1;
    }

    fn findOrCreateIndexableTemp(self: *LowerCtx, reg: u32, min_count: u32) !u32 {
        const safe_count = @max(min_count, 1);
        for (self.ir.indexable_temps.items, 0..) |*it, i| {
            if (it.reg == reg) {
                if (safe_count > it.count) it.count = safe_count;
                return @intCast(i);
            }
        }
        const idx: u32 = @intCast(self.ir.indexable_temps.items.len);
        try self.ir.indexable_temps.append(self.allocator, .{ .reg = reg, .count = safe_count });
        return idx;
    }

    fn ensureFragDepthIo(self: *LowerCtx) !u32 {
        for (self.ir.io_vars.items, 0..) |io, i| {
            if (io.direction == .output and io.builtin == .frag_depth) return @intCast(i);
        }
        const idx: u32 = @intCast(self.ir.io_vars.items.len);
        try self.ir.io_vars.append(self.allocator, .{
            .register = std.math.maxInt(u32) - 1,
            .direction = .output,
            .location = 0,
            .builtin = .frag_depth,
            .ty = Type.f32_ty,
            .semantic_name = "SV_Depth",
            .semantic_index = 0,
        });
        return idx;
    }

    fn readRelIndexU32(self: *LowerCtx, base_imm: u32, rel: dxbc.RelIndex) LowerError!ValueId {
        if (!rel.present) {
            return self.ir.emit(self.allocator, self.cur_block, Type.u32_ty, .{ .const_u32 = base_imm });
        }
        const vec_val: ValueId = switch (rel.operand_type) {
            .temp => try self.readTemp(rel.reg),
            .input => blk: {
                const sub_op = dxbc.Operand{
                    .operand_type = .input,
                    .index_dim = 1,
                    .indices = .{ rel.reg, 0, 0 },
                };
                break :blk try self.readSourceVec4Raw(sub_op);
            },
            .constant_buffer => blk: {
                const b_idx = try self.findOrCreateBinding(.uniform_buffer, rel.reg, safeMinCount(rel.sub_index), 16);
                break :blk try self.ir.emit(self.allocator, self.cur_block, Type.vec4f, .{
                    .load_cbuffer = .{ .binding_index = b_idx, .vec4_index = rel.sub_index },
                });
            },
            .input_thread_id, .input_thread_group_id, .input_thread_id_in_group, .input_thread_id_in_group_flattened => blk: {
                const sub_op = dxbc.Operand{
                    .operand_type = rel.operand_type,
                };
                break :blk try self.readSourceVec4Raw(sub_op);
            },
            else => {
                dxbc.recordDiag(2, 0, @intFromEnum(rel.operand_type), 99, 0);
                return error.UnsupportedOperand;
            },
        };
        const lane_f = try self.ir.emit(self.allocator, self.cur_block, Type.f32_ty, .{
            .extract = .{ .src = vec_val, .index = rel.component },
        });
        const dyn_u = try self.ir.emit(self.allocator, self.cur_block, Type.u32_ty, .{
            .bitcast_f32_to_u32 = lane_f,
        });
        if (base_imm == 0) return dyn_u;
        const base_c = try self.ir.emit(self.allocator, self.cur_block, Type.u32_ty, .{ .const_u32 = base_imm });
        return self.ir.emit(self.allocator, self.cur_block, Type.u32_ty, .{
            .uadd = .{ .lhs = dyn_u, .rhs = base_c },
        });
    }

    fn loadInputIoAsVec4(self: *LowerCtx, io_idx: u32, is_gs_2d: bool, op: dxbc.Operand) LowerError!ValueId {
        const io_ty = self.ir.io_vars.items[io_idx].ty;
        const loaded = if (is_gs_2d) blk_gs: {
            const vtx_idx = try self.readRelIndexU32(op.indices[0], op.rel_indices[0]);
            break :blk_gs try self.ir.emit(self.allocator, self.cur_block, io_ty, .{
                .load_gs_input = .{ .io_index = io_idx, .vertex_index = vtx_idx },
            });
        } else try self.ir.emit(self.allocator, self.cur_block, io_ty, .{
            .load_input = .{ .io_index = io_idx },
        });
        if (io_ty.eql(Type.vec4u)) {
            return try self.ir.emit(self.allocator, self.cur_block, Type.vec4f, .{
                .bitcast_vec4u_to_vec4f = loaded,
            });
        } else if (io_ty.eql(Type.vec4i)) {
            return try self.ir.emit(self.allocator, self.cur_block, Type.vec4f, .{
                .bitcast_vec4i_to_vec4f = loaded,
            });
        } else if (io_ty.eql(Type.u32_ty)) {
            const as_f = try self.ir.emit(self.allocator, self.cur_block, Type.f32_ty, .{
                .bitcast_u32_to_f32 = loaded,
            });
            return try self.ir.emit(self.allocator, self.cur_block, Type.vec4f, .{
                .splat_f32_to_vec4 = as_f,
            });
        } else if (io_ty.eql(Type.i32_ty)) {
            const as_u = try self.ir.emit(self.allocator, self.cur_block, Type.u32_ty, .{
                .bitcast_i32_to_u32 = loaded,
            });
            const as_f = try self.ir.emit(self.allocator, self.cur_block, Type.f32_ty, .{
                .bitcast_u32_to_f32 = as_u,
            });
            return try self.ir.emit(self.allocator, self.cur_block, Type.vec4f, .{
                .splat_f32_to_vec4 = as_f,
            });
        } else if (io_ty.eql(Type.bool_ty)) {
            return try self.ir.emit(self.allocator, self.cur_block, Type.vec4f, .{
                .bool_to_vec4f_mask = loaded,
            });
        } else if (io_ty.eql(Type.f32_ty)) {
            return try self.ir.emit(self.allocator, self.cur_block, Type.vec4f, .{
                .splat_f32_to_vec4 = loaded,
            });
        }
        return loaded;
    }

    fn readSourceVec4Raw(self: *LowerCtx, op: dxbc.Operand) LowerError!ValueId {
        var base: ValueId = switch (op.operand_type) {
            .temp => try self.readTemp(op.indices[0]),
            .input => blk: {
                const is_gs_2d = (self.ir.stage == .geometry and op.index_dim >= 2);
                const reg_num: u32 = if (is_gs_2d) op.indices[1] else op.indices[0];
                var matches: [4]u32 = undefined;
                var match_count: usize = 0;
                for (self.ir.io_vars.items, 0..) |io, idx| {
                    if (io.direction == .input and io.register == reg_num) {
                        if (match_count < matches.len) {
                            matches[match_count] = @intCast(idx);
                            match_count += 1;
                        }
                    }
                }
                if (match_count == 0) {
                    const io_idx = try self.findOrCreateIo(.input, reg_num);
                    break :blk try self.loadInputIoAsVec4(io_idx, is_gs_2d, op);
                }
                if (match_count == 1) {
                    break :blk try self.loadInputIoAsVec4(matches[0], is_gs_2d, op);
                }
                // Multiple packed IoVars share this register (e.g. semantic in .xyz + SV_IsFrontFace in .w).
                const op_mask: u4 = @truncate(ir_h.ir_core_h__ir_operand_read_mask(op.swizzle[0], op.swizzle[1], op.swizzle[2], op.swizzle[3]));
                var acc: ValueId = INVALID_VALUE;
                for (matches[0..match_count]) |io_idx| {
                    const io_mask = self.ir.io_vars.items[io_idx].mask;
                    if ((io_mask & op_mask) == 0) continue;
                    const loaded_v4 = try self.loadInputIoAsVec4(io_idx, is_gs_2d, op);
                    if (acc == INVALID_VALUE) {
                        acc = loaded_v4;
                    } else {
                        acc = try self.ir.emit(self.allocator, self.cur_block, Type.vec4f, .{
                            .write_mask_merge = .{ .dst = acc, .src = loaded_v4, .mask = io_mask },
                        });
                    }
                }
                if (acc == INVALID_VALUE) {
                    acc = try self.loadInputIoAsVec4(matches[0], is_gs_2d, op);
                }
                break :blk acc;
            },
            .input_thread_id => blk: {
                const io_idx = try self.ensureThreadIdIo();
                const tid = try self.ir.emit(self.allocator, self.cur_block, Type.vec3u, .{
                    .load_input = .{ .io_index = io_idx },
                });
                break :blk try self.ir.emit(self.allocator, self.cur_block, Type.vec4f, .{
                    .vec3u_to_vec4f_bits = tid,
                });
            },
            .input_thread_group_id => blk: {
                const io_idx = try self.ensureBuiltinVec3uIo(&self.workgroup_id_io, std.math.maxInt(u32) - 2, .workgroup_id, "SV_GroupID");
                const gid = try self.ir.emit(self.allocator, self.cur_block, Type.vec3u, .{
                    .load_input = .{ .io_index = io_idx },
                });
                break :blk try self.ir.emit(self.allocator, self.cur_block, Type.vec4f, .{
                    .vec3u_to_vec4f_bits = gid,
                });
            },
            .input_thread_id_in_group => blk: {
                const io_idx = try self.ensureBuiltinVec3uIo(&self.local_id_io, std.math.maxInt(u32) - 3, .local_invocation_id, "SV_GroupThreadID");
                const lid = try self.ir.emit(self.allocator, self.cur_block, Type.vec3u, .{
                    .load_input = .{ .io_index = io_idx },
                });
                break :blk try self.ir.emit(self.allocator, self.cur_block, Type.vec4f, .{
                    .vec3u_to_vec4f_bits = lid,
                });
            },
            .input_thread_id_in_group_flattened => blk: {
                const io_idx = try self.ensureBuiltinVec3uIo(&self.local_idx_io, std.math.maxInt(u32) - 4, .local_invocation_index, "SV_GroupIndex");
                const lidx = try self.ir.emit(self.allocator, self.cur_block, Type.u32_ty, .{
                    .load_input = .{ .io_index = io_idx },
                });
                const as_f = try self.ir.emit(self.allocator, self.cur_block, Type.f32_ty, .{
                    .bitcast_u32_to_f32 = lidx,
                });
                break :blk try self.ir.emit(self.allocator, self.cur_block, Type.vec4f, .{
                    .splat_f32_to_vec4 = as_f,
                });
            },
            .input_gs_instance_id => blk: {
                const io_idx = blk_io: {
                    if (self.gs_invoc_io) |ex| break :blk_io ex;
                    const idx: u32 = @intCast(self.ir.io_vars.items.len);
                    try self.ir.io_vars.append(self.allocator, .{
                        .register = std.math.maxInt(u32) - 7,
                        .direction = .input,
                        .location = 0,
                        .builtin = .gs_invocation_id,
                        .ty = Type.i32_ty,
                        .semantic_name = "SV_GSInstanceID",
                        .semantic_index = 0,
                    });
                    self.gs_invoc_io = idx;
                    break :blk_io idx;
                };
                const inv_i = try self.ir.emit(self.allocator, self.cur_block, Type.i32_ty, .{
                    .load_input = .{ .io_index = io_idx },
                });
                const as_u = try self.ir.emit(self.allocator, self.cur_block, Type.u32_ty, .{ .bitcast_i32_to_u32 = inv_i });
                const as_f = try self.ir.emit(self.allocator, self.cur_block, Type.f32_ty, .{ .bitcast_u32_to_f32 = as_u });
                break :blk try self.ir.emit(self.allocator, self.cur_block, Type.vec4f, .{ .splat_f32_to_vec4 = as_f });
            },
            .constant_buffer => blk: {
                const slot = op.indices[0];
                if (op.rel_indices[1].present) {
                    const b_idx = try self.findOrCreateBinding(.uniform_buffer, slot, safeMinCount(op.indices[1]), 16);
                    const idx_u = try self.readRelIndexU32(op.indices[1], op.rel_indices[1]);
                    break :blk try self.ir.emit(self.allocator, self.cur_block, Type.vec4f, .{
                        .load_cbuffer_dynamic = .{ .binding_index = b_idx, .vec4_index = idx_u },
                    });
                }
                const vec4_idx = op.indices[1];
                const b_idx = try self.findOrCreateBinding(.uniform_buffer, slot, safeMinCount(vec4_idx), 16);
                break :blk try self.ir.emit(self.allocator, self.cur_block, Type.vec4f, .{
                    .load_cbuffer = .{ .binding_index = b_idx, .vec4_index = vec4_idx },
                });
            },
            .immediate_constant_buffer => blk: {
                const idx_u = try self.readRelIndexU32(op.indices[0], op.rel_indices[0]);
                break :blk try self.ir.emit(self.allocator, self.cur_block, Type.vec4f, .{
                    .load_icb = .{ .index = idx_u },
                });
            },
            .indexable_temp => blk: {
                const arr_idx = try self.findOrCreateIndexableTemp(op.indices[0], safeMinCount(op.indices[1]));
                const idx_u = try self.readRelIndexU32(op.indices[1], op.rel_indices[1]);
                break :blk try self.ir.emit(self.allocator, self.cur_block, Type.vec4f, .{
                    .load_indexable_temp = .{ .array_index = arr_idx, .elem_index = idx_u },
                });
            },
            .output => blk: {
                const reg = op.indices[0];
                const io_idx = try self.findOrCreateIo(.output, reg);
                if (self.has_control_flow) {
                    const shadow = try self.ensureOutShadowTemp(io_idx);
                    break :blk try self.readTemp(shadow);
                }
                if (io_idx < self.out_regs.items.len and self.out_regs.items[io_idx] != INVALID_VALUE) {
                    break :blk self.out_regs.items[io_idx];
                }
                break :blk try self.ir.emit(self.allocator, self.cur_block, Type.vec4f, .{
                    .const_vec4f = .{ 0.0, 0.0, 0.0, 0.0 },
                });
            },
            .input_coverage_mask => blk: {
                const all_ones: f32 = @bitCast(@as(u32, 0xFFFF_FFFF));
                break :blk try self.ir.emit(self.allocator, self.cur_block, Type.vec4f, .{
                    .const_vec4f = .{ all_ones, all_ones, all_ones, all_ones },
                });
            },
            .input_primitive_id => try self.ir.emit(self.allocator, self.cur_block, Type.vec4f, .{
                .const_vec4f = .{ 0.0, 0.0, 0.0, 0.0 },
            }),
            .null_reg, .cycle_counter => try self.ir.emit(self.allocator, self.cur_block, Type.vec4f, .{
                .const_vec4f = .{ 0.0, 0.0, 0.0, 0.0 },
            }),
            .immediate32 => try self.ir.emit(self.allocator, self.cur_block, Type.vec4f, .{
                .const_vec4f = .{
                    op.immFloat(0),
                    op.immFloat(1),
                    op.immFloat(2),
                    op.immFloat(3),
                },
            }),
            else => {
                dxbc.recordDiag(2, 0, @intFromEnum(op.operand_type), @intFromEnum(op.selection_mode), @intFromEnum(op.num_components));
                return error.UnsupportedOperand;
            },
        };

        // Apply swizzle if non-identity.
        if (!(op.swizzle[0] == 0 and op.swizzle[1] == 1 and op.swizzle[2] == 2 and op.swizzle[3] == 3)) {
            base = try self.ir.emit(self.allocator, self.cur_block, Type.vec4f, .{
                .swizzle = .{ .src = base, .swizzle = op.swizzle, .out_count = 4 },
            });
        }
        return base;
    }

    fn readSourceVec4(self: *LowerCtx, op: dxbc.Operand) LowerError!ValueId {
        var base = try self.readSourceVec4Raw(op);

        // Apply source modifiers (`abs` is applied before `neg` in D3D SM 4/5).
        if (op.abs) {
            base = try self.ir.emit(self.allocator, self.cur_block, Type.vec4f, .{ .fabs = base });
        }
        if (op.neg) {
            base = try self.ir.emit(self.allocator, self.cur_block, Type.vec4f, .{ .fneg = base });
        }
        return base;
    }

    fn readSourceVec4U32(self: *LowerCtx, op: dxbc.Operand) LowerError!ValueId {
        var base: ValueId = if (op.operand_type == .immediate32)
            try self.ir.emit(self.allocator, self.cur_block, Type.vec4u, .{
                .const_vec4u = op.imm32,
            })
        else blk: {
            const raw = try self.readSourceVec4Raw(op);
            break :blk try self.ir.emit(self.allocator, self.cur_block, Type.vec4u, .{
                .bitcast_vec4f_to_vec4u = raw,
            });
        };
        if (op.abs or op.neg) {
            var si = try self.ir.emit(self.allocator, self.cur_block, Type.vec4i, .{
                .bitcast_vec4u_to_vec4i = base,
            });
            if (op.abs) {
                si = try self.ir.emit(self.allocator, self.cur_block, Type.vec4i, .{ .iabs = si });
            }
            if (op.neg) {
                si = try self.ir.emit(self.allocator, self.cur_block, Type.vec4i, .{ .ineg = si });
            }
            base = try self.ir.emit(self.allocator, self.cur_block, Type.vec4u, .{
                .bitcast_vec4i_to_vec4u = si,
            });
        }
        return base;
    }

    fn readSourceVec4I32(self: *LowerCtx, op: dxbc.Operand) LowerError!ValueId {
        var base: ValueId = if (op.operand_type == .immediate32)
            try self.ir.emit(self.allocator, self.cur_block, Type.vec4i, .{
                .const_vec4i = .{
                    @bitCast(op.imm32[0]),
                    @bitCast(op.imm32[1]),
                    @bitCast(op.imm32[2]),
                    @bitCast(op.imm32[3]),
                },
            })
        else blk: {
            const raw = try self.readSourceVec4Raw(op);
            break :blk try self.ir.emit(self.allocator, self.cur_block, Type.vec4i, .{
                .bitcast_vec4f_to_vec4i = raw,
            });
        };
        if (op.abs) {
            base = try self.ir.emit(self.allocator, self.cur_block, Type.vec4i, .{ .iabs = base });
        }
        if (op.neg) {
            base = try self.ir.emit(self.allocator, self.cur_block, Type.vec4i, .{ .ineg = base });
        }
        return base;
    }

    fn readSourceScalarF32(self: *LowerCtx, op: dxbc.Operand) LowerError!ValueId {
        if (op.operand_type == .immediate32) {
            var v = op.immFloat(0);
            if (op.abs) v = @abs(v);
            if (op.neg) v = -v;
            return self.ir.emit(self.allocator, self.cur_block, Type.f32_ty, .{
                .const_f32 = v,
            });
        }
        const v4 = try self.readSourceVec4(op);
        return self.ir.emit(self.allocator, self.cur_block, Type.f32_ty, .{
            .extract = .{ .src = v4, .index = 0 },
        });
    }

    fn readSourceScalarU32(self: *LowerCtx, op: dxbc.Operand) LowerError!ValueId {
        if (op.operand_type == .immediate32) {
            return self.ir.emit(self.allocator, self.cur_block, Type.u32_ty, .{
                .const_u32 = op.imm32[0],
            });
        }
        if (op.operand_type == .input_thread_id) {
            const io_idx = try self.ensureThreadIdIo();
            const tid = try self.ir.emit(self.allocator, self.cur_block, Type.vec3u, .{
                .load_input = .{ .io_index = io_idx },
            });
            const lane: u8 = @min(op.swizzle[0], 2);
            return self.ir.emit(self.allocator, self.cur_block, Type.u32_ty, .{
                .extract = .{ .src = tid, .index = lane },
            });
        }
        const v4 = try self.readSourceVec4Raw(op);
        const f = try self.ir.emit(self.allocator, self.cur_block, Type.f32_ty, .{
            .extract = .{ .src = v4, .index = 0 },
        });
        return self.ir.emit(self.allocator, self.cur_block, Type.u32_ty, .{
            .bitcast_f32_to_u32 = f,
        });
    }

    fn readSourceScalarI32(self: *LowerCtx, op: dxbc.Operand) LowerError!ValueId {
        if (op.operand_type == .immediate32) {
            return self.ir.emit(self.allocator, self.cur_block, Type.i32_ty, .{
                .const_i32 = @bitCast(op.imm32[0]),
            });
        }
        const u = try self.readSourceScalarU32(op);
        return self.ir.emit(self.allocator, self.cur_block, Type.i32_ty, .{
            .bitcast_u32_to_i32 = u,
        });
    }

    fn writeDest(self: *LowerCtx, dst: dxbc.Operand, value_in: ValueId, saturate: bool) LowerError!void {
        var val = value_in;
        if (saturate) {
            val = try self.ir.emit(self.allocator, self.cur_block, Type.vec4f, .{ .fsat = val });
        }

        switch (dst.operand_type) {
            .null_reg => return,
            .temp => {
                const reg = dst.indices[0];
                try self.ensureTempCount(reg + 1);
                if (dst.write_mask != 0xF) {
                    const prev = try self.readTemp(reg);
                    val = try self.ir.emit(self.allocator, self.cur_block, Type.vec4f, .{
                        .write_mask_merge = .{ .dst = prev, .src = val, .mask = dst.write_mask },
                    });
                }
                self.ssa_regs.items[reg] = val;
                self.reg_dirty.items[reg] = true;
            },
            .output => {
                const reg = dst.indices[0];
                var target_ios: [4]u32 = undefined;
                var target_count: usize = 0;
                for (self.ir.io_vars.items, 0..) |io, idx| {
                    if (io.direction == .output and io.register == reg and (io.mask & dst.write_mask) != 0) {
                        if (target_count < target_ios.len) {
                            target_ios[target_count] = @intCast(idx);
                            target_count += 1;
                        }
                    }
                }
                if (target_count == 0) {
                    target_ios[0] = try self.findOrCreateIo(.output, reg);
                    target_count = 1;
                }
                for (target_ios[0..target_count]) |io_idx| {
                    var io_val = val;
                    if (self.has_control_flow) {
                        const shadow = try self.ensureOutShadowTemp(io_idx);
                        if (dst.write_mask != 0xF) {
                            const prev = try self.readTemp(shadow);
                            io_val = try self.ir.emit(self.allocator, self.cur_block, Type.vec4f, .{
                                .write_mask_merge = .{ .dst = prev, .src = io_val, .mask = dst.write_mask },
                            });
                        }
                        self.ssa_regs.items[shadow] = io_val;
                        self.reg_dirty.items[shadow] = true;
                    } else {
                        while (self.out_regs.items.len <= io_idx) {
                            try self.out_regs.append(self.allocator, INVALID_VALUE);
                        }
                        if (dst.write_mask != 0xF) {
                            const prev = if (self.out_regs.items[io_idx] != INVALID_VALUE)
                                self.out_regs.items[io_idx]
                            else
                                try self.ir.emit(self.allocator, self.cur_block, Type.vec4f, .{
                                    .const_vec4f = .{ 0.0, 0.0, 0.0, 0.0 },
                                });
                            io_val = try self.ir.emit(self.allocator, self.cur_block, Type.vec4f, .{
                                .write_mask_merge = .{ .dst = prev, .src = io_val, .mask = dst.write_mask },
                            });
                        }
                        self.out_regs.items[io_idx] = io_val;
                    }
                    const io_var = self.ir.io_vars.items[io_idx];
                    const io_ty = io_var.ty;
                    const scalar_lane: u8 = ir_h.ir_core_h__ir_io_first_lane(io_var.mask);
                    const store_val: ValueId = if (io_ty.eql(Type.vec4u))
                        try self.ir.emit(self.allocator, self.cur_block, Type.vec4u, .{
                            .bitcast_vec4f_to_vec4u = io_val,
                        })
                    else if (io_ty.eql(Type.vec4i))
                        try self.ir.emit(self.allocator, self.cur_block, Type.vec4i, .{
                            .bitcast_vec4f_to_vec4i = io_val,
                        })
                    else if (io_ty.eql(Type.f32_ty))
                        try self.ir.emit(self.allocator, self.cur_block, Type.f32_ty, .{
                            .extract = .{ .src = io_val, .index = scalar_lane },
                        })
                    else if (io_ty.eql(Type.u32_ty)) blk_u: {
                        const lane_v = try self.ir.emit(self.allocator, self.cur_block, Type.f32_ty, .{
                            .extract = .{ .src = io_val, .index = scalar_lane },
                        });
                        break :blk_u try self.ir.emit(self.allocator, self.cur_block, Type.u32_ty, .{
                            .bitcast_f32_to_u32 = lane_v,
                        });
                    } else if (io_ty.eql(Type.i32_ty)) blk_i: {
                        const lane_v = try self.ir.emit(self.allocator, self.cur_block, Type.f32_ty, .{
                            .extract = .{ .src = io_val, .index = scalar_lane },
                        });
                        const as_u = try self.ir.emit(self.allocator, self.cur_block, Type.u32_ty, .{
                            .bitcast_f32_to_u32 = lane_v,
                        });
                        break :blk_i try self.ir.emit(self.allocator, self.cur_block, Type.i32_ty, .{
                            .bitcast_u32_to_i32 = as_u,
                        });
                    } else io_val;
                    _ = try self.ir.emit(self.allocator, self.cur_block, Type.void_ty, .{
                        .store_output = .{ .io_index = io_idx, .value = store_val },
                    });
                }
            },
            .indexable_temp => {
                const arr_idx = try self.findOrCreateIndexableTemp(dst.indices[0], safeMinCount(dst.indices[1]));
                const idx_u = try self.readRelIndexU32(dst.indices[1], dst.rel_indices[1]);
                if (dst.write_mask != 0xF) {
                    const prev = try self.ir.emit(self.allocator, self.cur_block, Type.vec4f, .{
                        .load_indexable_temp = .{ .array_index = arr_idx, .elem_index = idx_u },
                    });
                    val = try self.ir.emit(self.allocator, self.cur_block, Type.vec4f, .{
                        .write_mask_merge = .{ .dst = prev, .src = val, .mask = dst.write_mask },
                    });
                }
                _ = try self.ir.emit(self.allocator, self.cur_block, Type.void_ty, .{
                    .store_indexable_temp = .{ .array_index = arr_idx, .elem_index = idx_u, .value = val },
                });
            },
            .output_depth, .output_depth_greater_equal, .output_depth_less_equal => {
                const io_idx = try self.ensureFragDepthIo();
                const depth_f = try self.ir.emit(self.allocator, self.cur_block, Type.f32_ty, .{
                    .extract = .{ .src = val, .index = 0 },
                });
                _ = try self.ir.emit(self.allocator, self.cur_block, Type.void_ty, .{
                    .store_output = .{ .io_index = io_idx, .value = depth_f },
                });
            },
            else => return error.UnsupportedOperand,
        }
    }

    fn findEnclosingLoop(self: *const LowerCtx) ?struct { continue_block: BlockId, merge_block: BlockId } {
        findEnclosingLoop_lbl: {
            var i = self.cf_stack.items.len;
            while (i > 0) {
                i -= 1;
                switch (self.cf_stack.items[i]) {
                    .loop_block => |lb| return .{
                        .continue_block = lb.continue_block,
                        .merge_block = lb.merge_block,
                    },
                    else => {},
                }
            }
            break :findEnclosingLoop_lbl;
        }
        return null;
    }

    fn findEnclosingBreakMerge(self: *const LowerCtx) ?BlockId {
        var i = self.cf_stack.items.len;
        while (i > 0) {
            i -= 1;
            switch (self.cf_stack.items[i]) {
                .loop_block => |lb| return lb.merge_block,
                .switch_block => |sb| return sb.merge_block,
                else => {},
            }
        }
        return null;
    }

    fn extractSampleCoord(self: *LowerCtx, addr: ValueId, b: DescriptorBinding) LowerError!ValueId {
        if (b.is_1d) {
            const half_v = try self.ir.emit(self.allocator, self.cur_block, Type.vec4f, .{
                .const_vec4f = .{ 0.5, 0.5, 0.5, 0.5 },
            });
            if (b.kind == .sampled_image_2d_array) {
                const merged = try self.ir.emit(self.allocator, self.cur_block, Type.vec4f, .{
                    .write_mask_merge = .{ .dst = addr, .src = half_v, .mask = 0b0100 },
                });
                return self.ir.emit(self.allocator, self.cur_block, Type.vec3f, .{
                    .swizzle = .{ .src = merged, .swizzle = .{ 0, 2, 1, 0 }, .out_count = 3 },
                });
            }
            const merged = try self.ir.emit(self.allocator, self.cur_block, Type.vec4f, .{
                .write_mask_merge = .{ .dst = addr, .src = half_v, .mask = 0b0010 },
            });
            return self.ir.emit(self.allocator, self.cur_block, Type.vec2f, .{
                .swizzle = .{ .src = merged, .swizzle = .{ 0, 1, 0, 0 }, .out_count = 2 },
            });
        }
        return switch (b.kind) {
            .sampled_image_2d => self.ir.emit(self.allocator, self.cur_block, Type.vec2f, .{
                .swizzle = .{ .src = addr, .swizzle = .{ 0, 1, 0, 0 }, .out_count = 2 },
            }),
            .sampled_image_3d, .sampled_image_cube, .sampled_image_2d_array => self.ir.emit(self.allocator, self.cur_block, Type.vec3f, .{
                .swizzle = .{ .src = addr, .swizzle = .{ 0, 1, 2, 0 }, .out_count = 3 },
            }),
            .sampled_image_cube_array => addr,
            else => addr,
        };
    }

    fn sanitize1dOffset(b: DescriptorBinding, off_opt: ?[3]i8) ?[3]i8 {
        if (!b.is_1d) return off_opt;
        const off = off_opt orelse return null;
        return .{ off[0], 0, 0 };
    }

    fn extract1dIntCoord(self: *LowerCtx, addr_i4: ValueId, is_array_3d: bool) LowerError!ValueId {
        const as_f = try self.ir.emit(self.allocator, self.cur_block, Type.vec4f, .{
            .bitcast_vec4i_to_vec4f = addr_i4,
        });
        const zero_f = try self.ir.emit(self.allocator, self.cur_block, Type.vec4f, .{
            .const_vec4f = .{ 0.0, 0.0, 0.0, 0.0 },
        });
        if (is_array_3d) {
            const merged_f = try self.ir.emit(self.allocator, self.cur_block, Type.vec4f, .{
                .write_mask_merge = .{ .dst = as_f, .src = zero_f, .mask = 0b0100 },
            });
            const merged_i = try self.ir.emit(self.allocator, self.cur_block, Type.vec4i, .{
                .bitcast_vec4f_to_vec4i = merged_f,
            });
            return self.ir.emit(self.allocator, self.cur_block, Type.vec3i, .{
                .swizzle = .{ .src = merged_i, .swizzle = .{ 0, 2, 1, 0 }, .out_count = 3 },
            });
        }
        const merged_f = try self.ir.emit(self.allocator, self.cur_block, Type.vec4f, .{
            .write_mask_merge = .{ .dst = as_f, .src = zero_f, .mask = 0b0010 },
        });
        const merged_i = try self.ir.emit(self.allocator, self.cur_block, Type.vec4i, .{
            .bitcast_vec4f_to_vec4i = merged_f,
        });
        return self.ir.emit(self.allocator, self.cur_block, Type.vec2i, .{
            .swizzle = .{ .src = merged_i, .swizzle = .{ 0, 1, 0, 0 }, .out_count = 2 },
        });
    }
};

/// Lowers a decoded DXBC module into a typed SSA/CFG `IrModule`.
pub fn lowerDxbcToIr(allocator: std.mem.Allocator, mod: *const dxbc.DxbcModule) LowerError!IrModule {
    const stage = try mapStage(mod.version.program_type);
    var ir = IrModule{ .stage = stage };
    errdefer ir.deinit(allocator);
    if (mod.icb_data.len > 0) {
        ir.icb_data = try allocator.dupe([4]u32, mod.icb_data);
    }

    // Pre-register signature inputs and outputs using exact DXBC register indices as Vulkan
    // locations so VS outputs <-> PS inputs and InputLayout ISGN registers always match 1:1.
    for (mod.inputs) |el| {
        const builtin = mapBuiltin(stage, .input, el.system_value_type, el.semantic_name);
        const el_mask: u4 = @truncate(ir_h.ir_core_h__ir_normalize_sig_mask(el.mask));
        // Deduplicate packed semantics sharing the same input register (e.g. v1.xy + v1.zw).
        var exists = false;
        for (ir.io_vars.items) |*existing| {
            if (existing.direction == .input and existing.register == el.register and existing.builtin == builtin) {
                existing.mask |= el_mask;
                exists = true;
                break;
            }
        }
        if (exists) continue;
        const loc: u32 = if (builtin == .none) el.register else 0;
        try ir.io_vars.append(allocator, .{
            .register = el.register,
            .direction = .input,
            .location = loc,
            .builtin = builtin,
            .ty = mapIoType(el.component_type, builtin),
            .semantic_name = el.semantic_name,
            .semantic_index = el.semantic_index,
            .mask = el_mask,
        });
    }

    for (mod.outputs) |el| {
        const builtin = mapBuiltin(stage, .output, el.system_value_type, el.semantic_name);
        const el_mask: u4 = @truncate(ir_h.ir_core_h__ir_normalize_sig_mask(el.mask));
        var exists = false;
        for (ir.io_vars.items) |*existing| {
            if (existing.direction == .output and existing.register == el.register and existing.builtin == builtin) {
                existing.mask |= el_mask;
                exists = true;
                break;
            }
        }
        if (exists) continue;
        const loc: u32 = if (builtin == .frag_color)
            el.semantic_index
        else if (builtin == .none)
            el.register
        else
            0;
        try ir.io_vars.append(allocator, .{
            .register = el.register,
            .direction = .output,
            .location = loc,
            .builtin = builtin,
            .ty = mapIoType(el.component_type, builtin),
            .semantic_name = el.semantic_name,
            .semantic_index = el.semantic_index,
            .mask = el_mask,
        });
    }

    const entry = try ir.addBlock(allocator);
    var ctx = LowerCtx{
        .allocator = allocator,
        .ir = &ir,
        .cur_block = entry,
    };
    defer ctx.deinit();

    // Detect control flow and UAV slots targeted by atomic operations.
    var uav_has_atomic: u64 = 0;
    for (mod.instructions) |inst| {
        switch (inst.opcode) {
            .if_op, .loop, .switch_op, .discard, .retc => {
                ctx.has_control_flow = true;
                ir.uses_temp_slots = true;
            },
            .atomic_and, .atomic_or, .atomic_xor, .atomic_cmp_store, .atomic_iadd, .atomic_imax, .atomic_imin, .atomic_umax, .atomic_umin => {
                if (inst.operand_count > 0 and inst.operands[0].operand_type == .unordered_access_view) {
                    const s = inst.operands[0].indices[0];
                    if (s < 64) uav_has_atomic |= (@as(u64, 1) << @intCast(s));
                }
            },
            .imm_atomic_iadd, .imm_atomic_and, .imm_atomic_or, .imm_atomic_xor, .imm_atomic_exch, .imm_atomic_cmp_exch, .imm_atomic_imax, .imm_atomic_imin, .imm_atomic_umax, .imm_atomic_umin => {
                if (inst.operand_count > 1 and inst.operands[1].operand_type == .unordered_access_view) {
                    const s = inst.operands[1].indices[0];
                    if (s < 64) uav_has_atomic |= (@as(u64, 1) << @intCast(s));
                }
            },
            else => {},
        }
    }

    for (mod.instructions) |inst| {
        // Control-flow structural markers are always handled even if the current block terminated.
        switch (inst.opcode) {
            .else_op => {
                if (ctx.cf_stack.items.len == 0) return error.UnbalancedControlFlow;
                const top = &ctx.cf_stack.items[ctx.cf_stack.items.len - 1];
                switch (top.*) {
                    .if_block => |*ib| {
                        if (!ctx.block_terminated) {
                            try ctx.flushDirtyTemps();
                            ir.blocks.items[ctx.cur_block].terminator = .{ .branch = ib.merge_block };
                        }
                        ib.has_else = true;
                        ctx.cur_block = ib.else_block;
                        ctx.block_terminated = false;
                        ctx.invalidateSsaCache();
                    },
                    else => return error.UnbalancedControlFlow,
                }
                continue;
            },
            .endif => {
                if (ctx.cf_stack.items.len == 0) return error.UnbalancedControlFlow;
                const frame = ctx.cf_stack.pop().?;
                switch (frame) {
                    .if_block => |ib| {
                        if (!ctx.block_terminated) {
                            try ctx.flushDirtyTemps();
                            ir.blocks.items[ctx.cur_block].terminator = .{ .branch = ib.merge_block };
                        }
                        if (!ib.has_else) {
                            // No explicit else: wire empty else_block straight to merge_block.
                            ir.blocks.items[ib.else_block].terminator = .{ .branch = ib.merge_block };
                        }
                        ctx.cur_block = ib.merge_block;
                        ctx.block_terminated = false;
                        ctx.invalidateSsaCache();
                    },
                    else => return error.UnbalancedControlFlow,
                }
                continue;
            },
            .endloop => {
                if (ctx.cf_stack.items.len == 0) return error.UnbalancedControlFlow;
                const frame = ctx.cf_stack.pop().?;
                switch (frame) {
                    .loop_block => |lb| {
                        if (!ctx.block_terminated) {
                            try ctx.flushDirtyTemps();
                            ir.blocks.items[ctx.cur_block].terminator = .{ .branch = lb.continue_block };
                        }
                        ir.blocks.items[lb.continue_block].terminator = .{ .branch = lb.header_block };
                        ctx.cur_block = lb.merge_block;
                        ctx.block_terminated = false;
                        ctx.invalidateSsaCache();
                    },
                    else => return error.UnbalancedControlFlow,
                }
                continue;
            },
            .case_op => {
                if (ctx.cf_stack.items.len == 0) return error.UnbalancedControlFlow;
                const top = &ctx.cf_stack.items[ctx.cf_stack.items.len - 1];
                switch (top.*) {
                    .switch_block => |*sb| {
                        const lit: u32 = if (inst.operand_count >= 1) inst.operands[0].imm32[0] else 0;
                        var target_blk = ctx.cur_block;
                        if (ctx.block_terminated or sb.has_cur_body) {
                            target_blk = try ir.addBlock(allocator);
                            if (!ctx.block_terminated) {
                                try ctx.flushDirtyTemps();
                                ir.blocks.items[ctx.cur_block].terminator = .{ .branch = target_blk };
                            }
                            ctx.cur_block = target_blk;
                            ctx.block_terminated = false;
                            ctx.invalidateSsaCache();
                        }
                        var dup = false;
                        for (sb.cases.items) |c| {
                            if (c.literal == lit) {
                                dup = true;
                                break;
                            }
                        }
                        if (!dup) {
                            try sb.cases.append(allocator, .{ .literal = lit, .target = target_blk });
                        }
                        sb.has_cur_body = false;
                    },
                    else => return error.UnbalancedControlFlow,
                }
                continue;
            },
            .default_op => {
                if (ctx.cf_stack.items.len == 0) return error.UnbalancedControlFlow;
                const top = &ctx.cf_stack.items[ctx.cf_stack.items.len - 1];
                switch (top.*) {
                    .switch_block => |*sb| {
                        var target_blk = ctx.cur_block;
                        if (ctx.block_terminated or sb.has_cur_body) {
                            target_blk = try ir.addBlock(allocator);
                            if (!ctx.block_terminated) {
                                try ctx.flushDirtyTemps();
                                ir.blocks.items[ctx.cur_block].terminator = .{ .branch = target_blk };
                            }
                            ctx.cur_block = target_blk;
                            ctx.block_terminated = false;
                            ctx.invalidateSsaCache();
                        }
                        sb.default_block = target_blk;
                        sb.has_cur_body = false;
                    },
                    else => return error.UnbalancedControlFlow,
                }
                continue;
            },
            .endswitch => {
                if (ctx.cf_stack.items.len == 0) return error.UnbalancedControlFlow;
                var frame = ctx.cf_stack.pop().?;
                switch (frame) {
                    .switch_block => |*sb| {
                        if (!ctx.block_terminated) {
                            try ctx.flushDirtyTemps();
                            ir.blocks.items[ctx.cur_block].terminator = .{ .branch = sb.merge_block };
                        }
                        const def_blk = sb.default_block orelse sb.merge_block;
                        ir.blocks.items[sb.header_block].terminator = .{
                            .switch_branch = .{
                                .selector = sb.selector,
                                .default_block = def_blk,
                                .cases = try sb.cases.toOwnedSlice(allocator),
                            },
                        };
                        ctx.cur_block = sb.merge_block;
                        ctx.block_terminated = false;
                        ctx.invalidateSsaCache();
                    },
                    else => return error.UnbalancedControlFlow,
                }
                continue;
            },
            else => {},
        }

        // Track if switch case body has executed real instructions (for fallthrough detection).
        if (!ctx.block_terminated and ctx.cf_stack.items.len > 0) {
            const top = &ctx.cf_stack.items[ctx.cf_stack.items.len - 1];
            switch (top.*) {
                .switch_block => |*sb| switch (inst.opcode) {
                    .dcl_global_flags, .dcl_temps, .dcl_indexable_temp, .dcl_thread_group, .dcl_constantbuffer, .dcl_resource, .dcl_resource_raw, .dcl_resource_structured, .dcl_uav_structured, .dcl_uav_raw, .dcl_uav_typed, .dcl_tgsm_raw, .dcl_tgsm_structured, .dcl_sampler, .dcl_input, .dcl_input_sgv, .dcl_input_siv, .dcl_input_ps, .dcl_input_ps_sgv, .dcl_input_ps_siv, .dcl_output, .dcl_output_sgv, .dcl_output_siv => {},
                    else => sb.has_cur_body = true,
                },
                else => {},
            }
        }

        // Declarations can occur at top of shader; ignore dead code after unconditional terminator.
        switch (inst.opcode) {
            .dcl_global_flags, .dcl_input, .dcl_input_sgv, .dcl_input_siv, .dcl_input_ps, .dcl_input_ps_sgv, .dcl_input_ps_siv, .dcl_output, .dcl_output_sgv, .dcl_output_siv => {
                if (inst.operand_count >= 1) {
                    const op0 = inst.operands[0];
                    if (op0.operand_type == .input_thread_id) {
                        _ = try ctx.ensureThreadIdIo();
                    } else if ((inst.opcode == .dcl_input_ps or inst.opcode == .dcl_input_ps_sgv or inst.opcode == .dcl_input_ps_siv) and
                        op0.operand_type == .input and inst.interpolation_mode != .undefined)
                    {
                        const reg = op0.indices[0];
                        for (ir.io_vars.items) |*io| {
                            if (io.direction == .input and io.register == reg) {
                                io.interp = inst.interpolation_mode;
                            }
                        }
                    }
                }
                continue;
            },
            .dcl_temps => {
                try ctx.ensureTempCount(inst.temp_count);
                continue;
            },
            .dcl_indexable_temp => {
                _ = try ctx.findOrCreateIndexableTemp(inst.indexable_temp_reg, inst.indexable_temp_count);
                continue;
            },
            .dcl_thread_group => {
                ir.workgroup_size = inst.thread_group_size;
                continue;
            },
            .dcl_constantbuffer => {
                const op = inst.operands[0];
                const slot = op.indices[0];
                const vec4_count = if (op.index_dim >= 2 and op.indices[1] > 0) op.indices[1] else 1;
                _ = try ctx.findOrCreateBinding(.uniform_buffer, slot, vec4_count, 16);
                continue;
            },
            .dcl_resource => {
                const slot = inst.operands[0].indices[0];
                const kind: DescriptorKind = switch (inst.resource_dim) {
                    .structured_buffer, .raw_buffer => .storage_buffer_ro,
                    .buffer => .uniform_texel_buffer,
                    .texture3d => .sampled_image_3d,
                    .texturecube => .sampled_image_cube,
                    .texture1d_array, .texture2d_array => .sampled_image_2d_array,
                    .texturecube_array => .sampled_image_cube_array,
                    else => .sampled_image_2d,
                };
                const bi = try ctx.findOrCreateBinding(kind, slot, 0, 4);
                ir.bindings.items[bi].is_1d = (inst.resource_dim == .texture1d or inst.resource_dim == .texture1d_array);
                ir.bindings.items[bi].ret_type = switch (inst.resource_return_type[0]) {
                    3 => .sint,
                    4 => .uint,
                    else => .float,
                };
                continue;
            },
            .dcl_resource_raw => {
                const slot = inst.operands[0].indices[0];
                _ = try ctx.findOrCreateBinding(.storage_buffer_ro, slot, 0, 4);
                continue;
            },
            .dcl_resource_structured => {
                const slot = inst.operands[0].indices[0];
                const bi = try ctx.findOrCreateBinding(.storage_buffer_ro, slot, 0, inst.structured_stride);
                ir.bindings.items[bi].is_structured = true;
                continue;
            },
            .dcl_uav_structured => {
                const slot = inst.operands[0].indices[0];
                const bi = try ctx.findOrCreateBinding(.storage_buffer_rw, slot, 0, inst.structured_stride);
                ir.bindings.items[bi].is_structured = true;
                continue;
            },
            .dcl_uav_raw => {
                const slot = inst.operands[0].indices[0];
                _ = try ctx.findOrCreateBinding(.storage_buffer_rw, slot, 0, 4);
                continue;
            },
            .dcl_uav_typed => {
                const slot = inst.operands[0].indices[0];
                const is_atomic_buf = (inst.resource_dim == .buffer and slot < 64 and (uav_has_atomic & (@as(u64, 1) << @intCast(slot))) != 0);
                const kind: DescriptorKind = switch (inst.resource_dim) {
                    .texture1d, .texture2d => .storage_image_2d,
                    .texture1d_array, .texture2d_array => .storage_image_2d_array,
                    .texture3d => .storage_image_3d,
                    .buffer => if (is_atomic_buf) .storage_buffer_rw else .storage_texel_buffer,
                    else => .storage_buffer_rw,
                };
                const stride: u32 = if (is_atomic_buf) 4 else 16;
                const bi = try ctx.findOrCreateBinding(kind, slot, 0, stride);
                ir.bindings.items[bi].is_1d = (inst.resource_dim == .texture1d or inst.resource_dim == .texture1d_array);
                ir.bindings.items[bi].ret_type = switch (inst.resource_return_type[0]) {
                    3 => .sint,
                    4 => .uint,
                    else => .float,
                };
                ir.bindings.items[bi].is_typed_uav_buf = is_atomic_buf;
                continue;
            },
            .dcl_tgsm_raw => {
                const slot = inst.operands[0].indices[0];
                _ = try ctx.findOrCreateTgsm(slot, @max(inst.tgsm_count / 4, 1), 4);
                continue;
            },
            .dcl_tgsm_structured => {
                const slot = inst.operands[0].indices[0];
                const words_per_elem = @max(inst.structured_stride / 4, 1);
                const ti = try ctx.findOrCreateTgsm(slot, words_per_elem * @max(inst.tgsm_count, 1), inst.structured_stride);
                ir.tgsm_decls.items[ti].is_structured = true;
                continue;
            },
            .dcl_gs_input_primitive => {
                ir.gs_input_primitive = inst.gs_primitive;
                ir.gs_input_vertices = switch (inst.gs_primitive) {
                    1 => 1, // point
                    2 => 2, // line
                    3 => 3, // triangle
                    6 => 4, // line_adj
                    7 => 6, // triangle_adj
                    else => 3,
                };
                continue;
            },
            .dcl_gs_output_primitive_topology => {
                ir.gs_output_topology = inst.gs_topology;
                continue;
            },
            .dcl_max_output_vertex_count => {
                if (inst.gs_max_vertices > 0) ir.gs_max_output_vertices = inst.gs_max_vertices;
                continue;
            },
            .dcl_gs_instance_count => {
                ir.gs_invocations = @max(inst.gs_instance_count, 1);
                continue;
            },
            .dcl_indexrange,
            .dcl_function_body,
            .dcl_function_table,
            .dcl_interface,
            .dcl_stream,
            => continue,
            .dcl_sampler => {
                const slot = inst.operands[0].indices[0];
                _ = try ctx.findOrCreateBinding(.sampler, slot, 0, 0);
                continue;
            },
            else => {},
        }

        if (ctx.block_terminated) continue;

        switch (inst.opcode) {
            .nop => {},
            .emit, .emit_stream => {
                _ = try ir.emit(allocator, ctx.cur_block, Type.void_ty, .{ .emit_vertex = {} });
                @memset(ctx.out_regs.items, INVALID_VALUE);
            },
            .cut, .cut_stream => {
                _ = try ir.emit(allocator, ctx.cur_block, Type.void_ty, .{ .end_primitive = {} });
            },
            .emitthencut, .emitthencut_stream => {
                _ = try ir.emit(allocator, ctx.cur_block, Type.void_ty, .{ .emit_vertex = {} });
                _ = try ir.emit(allocator, ctx.cur_block, Type.void_ty, .{ .end_primitive = {} });
                @memset(ctx.out_regs.items, INVALID_VALUE);
            },
            .mov => {
                const src = try ctx.readSourceVec4(inst.operands[1]);
                try ctx.writeDest(inst.operands[0], src, inst.saturate);
            },
            .movc => {
                // movc dst, srcCond, srcTrue, srcFalse
                const cond = try ctx.readSourceVec4Raw(inst.operands[1]);
                const true_val = try ctx.readSourceVec4(inst.operands[2]);
                const false_val = try ctx.readSourceVec4(inst.operands[3]);
                const res = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{
                    .movc = .{ .cond = cond, .true_val = true_val, .false_val = false_val },
                });
                try ctx.writeDest(inst.operands[0], res, inst.saturate);
            },
            .add => {
                const a = try ctx.readSourceVec4(inst.operands[1]);
                const b = try ctx.readSourceVec4(inst.operands[2]);
                const res = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .fadd = .{ .lhs = a, .rhs = b } });
                try ctx.writeDest(inst.operands[0], res, inst.saturate);
            },
            .mul => {
                const a = try ctx.readSourceVec4(inst.operands[1]);
                const b = try ctx.readSourceVec4(inst.operands[2]);
                const res = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .fmul = .{ .lhs = a, .rhs = b } });
                try ctx.writeDest(inst.operands[0], res, inst.saturate);
            },
            .div => {
                const a = try ctx.readSourceVec4(inst.operands[1]);
                const b = try ctx.readSourceVec4(inst.operands[2]);
                const res = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .fdiv = .{ .lhs = a, .rhs = b } });
                try ctx.writeDest(inst.operands[0], res, inst.saturate);
            },
            .rcp => {
                const one = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{
                    .const_vec4f = .{ 1.0, 1.0, 1.0, 1.0 },
                });
                const b = try ctx.readSourceVec4(inst.operands[1]);
                const res = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .fdiv = .{ .lhs = one, .rhs = b } });
                try ctx.writeDest(inst.operands[0], res, inst.saturate);
            },
            .mad => {
                const a = try ctx.readSourceVec4(inst.operands[1]);
                const b = try ctx.readSourceVec4(inst.operands[2]);
                const c = try ctx.readSourceVec4(inst.operands[3]);
                const res = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .fmad = .{ .a = a, .b = b, .c = c } });
                try ctx.writeDest(inst.operands[0], res, inst.saturate);
            },
            .min => {
                const a = try ctx.readSourceVec4(inst.operands[1]);
                const b = try ctx.readSourceVec4(inst.operands[2]);
                const res = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .fmin = .{ .lhs = a, .rhs = b } });
                try ctx.writeDest(inst.operands[0], res, inst.saturate);
            },
            .max => {
                const a = try ctx.readSourceVec4(inst.operands[1]);
                const b = try ctx.readSourceVec4(inst.operands[2]);
                const res = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .fmax = .{ .lhs = a, .rhs = b } });
                try ctx.writeDest(inst.operands[0], res, inst.saturate);
            },
            .sqrt => {
                const a = try ctx.readSourceVec4(inst.operands[1]);
                const res = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .fsqrt = a });
                try ctx.writeDest(inst.operands[0], res, inst.saturate);
            },
            .rsq => {
                const a = try ctx.readSourceVec4(inst.operands[1]);
                const res = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .frsq = a });
                try ctx.writeDest(inst.operands[0], res, inst.saturate);
            },
            .log => {
                const a = try ctx.readSourceVec4(inst.operands[1]);
                const res = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .flog2 = a });
                try ctx.writeDest(inst.operands[0], res, inst.saturate);
            },
            .exp => {
                const a = try ctx.readSourceVec4(inst.operands[1]);
                const res = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .fexp2 = a });
                try ctx.writeDest(inst.operands[0], res, inst.saturate);
            },
            .frc => {
                const a = try ctx.readSourceVec4(inst.operands[1]);
                const res = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .ffrc = a });
                try ctx.writeDest(inst.operands[0], res, inst.saturate);
            },
            .round_ne => {
                const a = try ctx.readSourceVec4(inst.operands[1]);
                const res = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .fround_ne = a });
                try ctx.writeDest(inst.operands[0], res, inst.saturate);
            },
            .round_ni => {
                const a = try ctx.readSourceVec4(inst.operands[1]);
                const res = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .fround_ni = a });
                try ctx.writeDest(inst.operands[0], res, inst.saturate);
            },
            .round_pi => {
                const a = try ctx.readSourceVec4(inst.operands[1]);
                const res = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .fround_pi = a });
                try ctx.writeDest(inst.operands[0], res, inst.saturate);
            },
            .round_z => {
                const a = try ctx.readSourceVec4(inst.operands[1]);
                const res = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .fround_z = a });
                try ctx.writeDest(inst.operands[0], res, inst.saturate);
            },
            .sincos => {
                // sincos destSIN, destCOS, src0
                const src = try ctx.readSourceVec4(inst.operands[2]);
                if (inst.operands[0].operand_type != .null_reg) {
                    const s_val = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .fsin = src });
                    try ctx.writeDest(inst.operands[0], s_val, inst.saturate);
                }
                if (inst.operands[1].operand_type != .null_reg) {
                    const c_val = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .fcos = src });
                    try ctx.writeDest(inst.operands[1], c_val, inst.saturate);
                }
            },
            .eq, .ne, .lt, .ge => {
                const a = try ctx.readSourceVec4(inst.operands[1]);
                const b = try ctx.readSourceVec4(inst.operands[2]);
                const cmp_op: IrOp = switch (inst.opcode) {
                    .eq => .{ .feq = .{ .lhs = a, .rhs = b } },
                    .ne => .{ .fne = .{ .lhs = a, .rhs = b } },
                    .lt => .{ .flt = .{ .lhs = a, .rhs = b } },
                    .ge => .{ .fge = .{ .lhs = a, .rhs = b } },
                    else => unreachable,
                };
                const mask_u = try ir.emit(allocator, ctx.cur_block, Type.vec4u, cmp_op);
                const mask_f = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .bitcast_vec4u_to_vec4f = mask_u });
                try ctx.writeDest(inst.operands[0], mask_f, false);
            },
            .dp2, .dp3, .dp4 => {
                const a = try ctx.readSourceVec4(inst.operands[1]);
                const b = try ctx.readSourceVec4(inst.operands[2]);
                const dot_op: IrOp = switch (inst.opcode) {
                    .dp2 => .{ .dp2 = .{ .lhs = a, .rhs = b } },
                    .dp3 => .{ .dp3 = .{ .lhs = a, .rhs = b } },
                    .dp4 => .{ .dp4 = .{ .lhs = a, .rhs = b } },
                    else => unreachable,
                };
                const scalar = try ir.emit(allocator, ctx.cur_block, Type.f32_ty, dot_op);
                const splat = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .splat_f32_to_vec4 = scalar });
                try ctx.writeDest(inst.operands[0], splat, inst.saturate);
            },
            .deriv_rtx, .deriv_rtx_coarse, .deriv_rtx_fine, .deriv_rty, .deriv_rty_coarse, .deriv_rty_fine => {
                const a = try ctx.readSourceVec4(inst.operands[1]);
                const deriv_op: IrOp = switch (inst.opcode) {
                    .deriv_rtx => .{ .ddx = a },
                    .deriv_rtx_coarse => .{ .ddx_coarse = a },
                    .deriv_rtx_fine => .{ .ddx_fine = a },
                    .deriv_rty => .{ .ddy = a },
                    .deriv_rty_coarse => .{ .ddy_coarse = a },
                    .deriv_rty_fine => .{ .ddy_fine = a },
                    else => unreachable,
                };
                const res = try ir.emit(allocator, ctx.cur_block, Type.vec4f, deriv_op);
                try ctx.writeDest(inst.operands[0], res, inst.saturate);
            },
            .ftoi => {
                const a = try ctx.readSourceVec4(inst.operands[1]);
                const iv = try ir.emit(allocator, ctx.cur_block, Type.vec4i, .{ .ftoi = a });
                const fv = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .bitcast_vec4i_to_vec4f = iv });
                try ctx.writeDest(inst.operands[0], fv, false);
            },
            .ftou => {
                const a = try ctx.readSourceVec4(inst.operands[1]);
                const uv = try ir.emit(allocator, ctx.cur_block, Type.vec4u, .{ .ftou = a });
                const fv = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .bitcast_vec4u_to_vec4f = uv });
                try ctx.writeDest(inst.operands[0], fv, false);
            },
            .itof => {
                const a = try ctx.readSourceVec4I32(inst.operands[1]);
                const fv = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .itof = a });
                try ctx.writeDest(inst.operands[0], fv, inst.saturate);
            },
            .utof => {
                const a = try ctx.readSourceVec4U32(inst.operands[1]);
                const fv = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .utof = a });
                try ctx.writeDest(inst.operands[0], fv, inst.saturate);
            },
            .iadd => {
                const a = try ctx.readSourceVec4I32(inst.operands[1]);
                const b = try ctx.readSourceVec4I32(inst.operands[2]);
                const res = try ir.emit(allocator, ctx.cur_block, Type.vec4i, .{ .iadd = .{ .lhs = a, .rhs = b } });
                const fv = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .bitcast_vec4i_to_vec4f = res });
                try ctx.writeDest(inst.operands[0], fv, false);
            },
            .imul => {
                // imul destHI, destLO, src0, src1
                const a = try ctx.readSourceVec4I32(inst.operands[2]);
                const b = try ctx.readSourceVec4I32(inst.operands[3]);
                if (inst.operands[0].operand_type != .null_reg) {
                    const hi = try ir.emit(allocator, ctx.cur_block, Type.vec4i, .{ .smul_hi = .{ .lhs = a, .rhs = b } });
                    const hi_f = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .bitcast_vec4i_to_vec4f = hi });
                    try ctx.writeDest(inst.operands[0], hi_f, false);
                }
                if (inst.operands[1].operand_type != .null_reg) {
                    const lo = try ir.emit(allocator, ctx.cur_block, Type.vec4i, .{ .imul_lo = .{ .lhs = a, .rhs = b } });
                    const lo_f = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .bitcast_vec4i_to_vec4f = lo });
                    try ctx.writeDest(inst.operands[1], lo_f, false);
                }
            },
            .umul => {
                // umul destHI, destLO, src0, src1
                const a = try ctx.readSourceVec4U32(inst.operands[2]);
                const b = try ctx.readSourceVec4U32(inst.operands[3]);
                if (inst.operands[0].operand_type != .null_reg) {
                    const hi = try ir.emit(allocator, ctx.cur_block, Type.vec4u, .{ .umul_hi = .{ .lhs = a, .rhs = b } });
                    const hi_f = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .bitcast_vec4u_to_vec4f = hi });
                    try ctx.writeDest(inst.operands[0], hi_f, false);
                }
                if (inst.operands[1].operand_type != .null_reg) {
                    const lo = try ir.emit(allocator, ctx.cur_block, Type.vec4u, .{ .umul_lo = .{ .lhs = a, .rhs = b } });
                    const lo_f = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .bitcast_vec4u_to_vec4f = lo });
                    try ctx.writeDest(inst.operands[1], lo_f, false);
                }
            },
            .imad, .umad => {
                const a = try ctx.readSourceVec4I32(inst.operands[1]);
                const b = try ctx.readSourceVec4I32(inst.operands[2]);
                const c = try ctx.readSourceVec4I32(inst.operands[3]);
                const prod = try ir.emit(allocator, ctx.cur_block, Type.vec4i, .{ .imul_lo = .{ .lhs = a, .rhs = b } });
                const sum = try ir.emit(allocator, ctx.cur_block, Type.vec4i, .{ .iadd = .{ .lhs = prod, .rhs = c } });
                const fv = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .bitcast_vec4i_to_vec4f = sum });
                try ctx.writeDest(inst.operands[0], fv, false);
            },
            .udiv => {
                // udiv destQUOT, destREM, src0, src1
                const a = try ctx.readSourceVec4U32(inst.operands[2]);
                const b = try ctx.readSourceVec4U32(inst.operands[3]);
                if (inst.operands[0].operand_type != .null_reg) {
                    const q = try ir.emit(allocator, ctx.cur_block, Type.vec4u, .{ .udiv = .{ .lhs = a, .rhs = b } });
                    const q_f = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .bitcast_vec4u_to_vec4f = q });
                    try ctx.writeDest(inst.operands[0], q_f, false);
                }
                if (inst.operands[1].operand_type != .null_reg) {
                    const r = try ir.emit(allocator, ctx.cur_block, Type.vec4u, .{ .umod = .{ .lhs = a, .rhs = b } });
                    const r_f = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .bitcast_vec4u_to_vec4f = r });
                    try ctx.writeDest(inst.operands[1], r_f, false);
                }
            },
            .ishl => {
                const a = try ctx.readSourceVec4U32(inst.operands[1]);
                const b = try ctx.readSourceVec4U32(inst.operands[2]);
                const mask31 = try ir.emit(allocator, ctx.cur_block, Type.vec4u, .{
                    .const_vec4u = .{ 31, 31, 31, 31 },
                });
                const shift = try ir.emit(allocator, ctx.cur_block, Type.vec4u, .{ .bit_and = .{ .lhs = b, .rhs = mask31 } });
                const res = try ir.emit(allocator, ctx.cur_block, Type.vec4u, .{ .ishl = .{ .lhs = a, .rhs = shift } });
                const fv = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .bitcast_vec4u_to_vec4f = res });
                try ctx.writeDest(inst.operands[0], fv, false);
            },
            .ishr => {
                const a = try ctx.readSourceVec4I32(inst.operands[1]);
                const b = try ctx.readSourceVec4U32(inst.operands[2]);
                const mask31 = try ir.emit(allocator, ctx.cur_block, Type.vec4u, .{
                    .const_vec4u = .{ 31, 31, 31, 31 },
                });
                const shift = try ir.emit(allocator, ctx.cur_block, Type.vec4u, .{ .bit_and = .{ .lhs = b, .rhs = mask31 } });
                const res = try ir.emit(allocator, ctx.cur_block, Type.vec4i, .{ .ishr = .{ .lhs = a, .rhs = shift } });
                const fv = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .bitcast_vec4i_to_vec4f = res });
                try ctx.writeDest(inst.operands[0], fv, false);
            },
            .ushr => {
                const a = try ctx.readSourceVec4U32(inst.operands[1]);
                const b = try ctx.readSourceVec4U32(inst.operands[2]);
                const mask31 = try ir.emit(allocator, ctx.cur_block, Type.vec4u, .{
                    .const_vec4u = .{ 31, 31, 31, 31 },
                });
                const shift = try ir.emit(allocator, ctx.cur_block, Type.vec4u, .{ .bit_and = .{ .lhs = b, .rhs = mask31 } });
                const res = try ir.emit(allocator, ctx.cur_block, Type.vec4u, .{ .ushr = .{ .lhs = a, .rhs = shift } });
                const fv = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .bitcast_vec4u_to_vec4f = res });
                try ctx.writeDest(inst.operands[0], fv, false);
            },
            .and_op, .or_op, .xor_op => {
                const a = try ctx.readSourceVec4U32(inst.operands[1]);
                const b = try ctx.readSourceVec4U32(inst.operands[2]);
                const bit_op: IrOp = switch (inst.opcode) {
                    .and_op => .{ .bit_and = .{ .lhs = a, .rhs = b } },
                    .or_op => .{ .bit_or = .{ .lhs = a, .rhs = b } },
                    .xor_op => .{ .bit_xor = .{ .lhs = a, .rhs = b } },
                    else => unreachable,
                };
                const res = try ir.emit(allocator, ctx.cur_block, Type.vec4u, bit_op);
                const fv = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .bitcast_vec4u_to_vec4f = res });
                try ctx.writeDest(inst.operands[0], fv, false);
            },
            .not_op => {
                const a = try ctx.readSourceVec4U32(inst.operands[1]);
                const res = try ir.emit(allocator, ctx.cur_block, Type.vec4u, .{ .bit_not = a });
                const fv = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .bitcast_vec4u_to_vec4f = res });
                try ctx.writeDest(inst.operands[0], fv, false);
            },
            .ineg => {
                const a = try ctx.readSourceVec4I32(inst.operands[1]);
                const res = try ir.emit(allocator, ctx.cur_block, Type.vec4i, .{ .ineg = a });
                const fv = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .bitcast_vec4i_to_vec4f = res });
                try ctx.writeDest(inst.operands[0], fv, false);
            },
            .ieq, .ine, .ilt, .ige => {
                const a = try ctx.readSourceVec4I32(inst.operands[1]);
                const b = try ctx.readSourceVec4I32(inst.operands[2]);
                const cmp_op: IrOp = switch (inst.opcode) {
                    .ieq => .{ .ieq = .{ .lhs = a, .rhs = b } },
                    .ine => .{ .ine = .{ .lhs = a, .rhs = b } },
                    .ilt => .{ .ilt = .{ .lhs = a, .rhs = b } },
                    .ige => .{ .ige = .{ .lhs = a, .rhs = b } },
                    else => unreachable,
                };
                const mask_u = try ir.emit(allocator, ctx.cur_block, Type.vec4u, cmp_op);
                const mask_f = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .bitcast_vec4u_to_vec4f = mask_u });
                try ctx.writeDest(inst.operands[0], mask_f, false);
            },
            .ult, .uge => {
                const a = try ctx.readSourceVec4U32(inst.operands[1]);
                const b = try ctx.readSourceVec4U32(inst.operands[2]);
                const cmp_op: IrOp = switch (inst.opcode) {
                    .ult => .{ .ult = .{ .lhs = a, .rhs = b } },
                    .uge => .{ .uge = .{ .lhs = a, .rhs = b } },
                    else => unreachable,
                };
                const mask_u = try ir.emit(allocator, ctx.cur_block, Type.vec4u, cmp_op);
                const mask_f = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .bitcast_vec4u_to_vec4f = mask_u });
                try ctx.writeDest(inst.operands[0], mask_f, false);
            },
            .imin, .imax => {
                const a = try ctx.readSourceVec4I32(inst.operands[1]);
                const b = try ctx.readSourceVec4I32(inst.operands[2]);
                const mm_op: IrOp = if (inst.opcode == .imin)
                    .{ .imin = .{ .lhs = a, .rhs = b } }
                else
                    .{ .imax = .{ .lhs = a, .rhs = b } };
                const res = try ir.emit(allocator, ctx.cur_block, Type.vec4i, mm_op);
                const fv = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .bitcast_vec4i_to_vec4f = res });
                try ctx.writeDest(inst.operands[0], fv, false);
            },
            .umin, .umax => {
                const a = try ctx.readSourceVec4U32(inst.operands[1]);
                const b = try ctx.readSourceVec4U32(inst.operands[2]);
                const mm_op: IrOp = if (inst.opcode == .umin)
                    .{ .umin = .{ .lhs = a, .rhs = b } }
                else
                    .{ .umax = .{ .lhs = a, .rhs = b } };
                const res = try ir.emit(allocator, ctx.cur_block, Type.vec4u, mm_op);
                const fv = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .bitcast_vec4u_to_vec4f = res });
                try ctx.writeDest(inst.operands[0], fv, false);
            },
            .sample => {
                // sample dst, srcAddress, srcResource(t#), srcSampler(s#)
                const addr = try ctx.readSourceVec4(inst.operands[1]);
                const tex_slot = inst.operands[2].indices[0];
                const samp_slot = inst.operands[3].indices[0];
                const tex_b = try ctx.findOrCreateSrvTexture(tex_slot);
                const tb = ir.bindings.items[tex_b];
                const coord = try ctx.extractSampleCoord(addr, tb);
                const samp_b = try ctx.findOrCreateBinding(.sampler, samp_slot, 0, 0);
                const sampled = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{
                    .sample_2d = .{
                        .texture_binding = tex_b,
                        .sampler_binding = samp_b,
                        .coord = coord,
                        .const_offset = LowerCtx.sanitize1dOffset(tb, inst.texel_offset),
                    },
                });
                const swizzled = try ctx.applySwizzle(sampled, inst.operands[2].swizzle);
                try ctx.writeDest(inst.operands[0], swizzled, inst.saturate);
            },
            .sample_l => {
                // sample_l dst, srcAddress, srcResource(t#), srcSampler(s#), srcLOD
                const addr = try ctx.readSourceVec4(inst.operands[1]);
                const tex_b = try ctx.findOrCreateSrvTexture(inst.operands[2].indices[0]);
                const tb = ir.bindings.items[tex_b];
                const coord = try ctx.extractSampleCoord(addr, tb);
                const samp_b = try ctx.findOrCreateBinding(.sampler, inst.operands[3].indices[0], 0, 0);
                const lod = try ctx.readSourceScalarF32(inst.operands[4]);
                const sampled = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{
                    .sample_2d_lod = .{
                        .texture_binding = tex_b,
                        .sampler_binding = samp_b,
                        .coord = coord,
                        .lod = lod,
                        .const_offset = LowerCtx.sanitize1dOffset(tb, inst.texel_offset),
                    },
                });
                const swizzled = try ctx.applySwizzle(sampled, inst.operands[2].swizzle);
                try ctx.writeDest(inst.operands[0], swizzled, inst.saturate);
            },
            .sample_b => {
                // sample_b dst, srcAddress, srcResource(t#), srcSampler(s#), srcLODBias
                const addr = try ctx.readSourceVec4(inst.operands[1]);
                const tex_b = try ctx.findOrCreateSrvTexture(inst.operands[2].indices[0]);
                const tb = ir.bindings.items[tex_b];
                const coord = try ctx.extractSampleCoord(addr, tb);
                const samp_b = try ctx.findOrCreateBinding(.sampler, inst.operands[3].indices[0], 0, 0);
                const bias = try ctx.readSourceScalarF32(inst.operands[4]);
                const sampled = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{
                    .sample_2d_bias = .{
                        .texture_binding = tex_b,
                        .sampler_binding = samp_b,
                        .coord = coord,
                        .bias = bias,
                        .const_offset = LowerCtx.sanitize1dOffset(tb, inst.texel_offset),
                    },
                });
                const swizzled = try ctx.applySwizzle(sampled, inst.operands[2].swizzle);
                try ctx.writeDest(inst.operands[0], swizzled, inst.saturate);
            },
            .sample_d => {
                // sample_d dst, srcAddress, srcResource(t#), srcSampler(s#), srcXDerivatives, srcYDerivatives
                const addr = try ctx.readSourceVec4(inst.operands[1]);
                const tex_b = try ctx.findOrCreateSrvTexture(inst.operands[2].indices[0]);
                const tb = ir.bindings.items[tex_b];
                const coord = try ctx.extractSampleCoord(addr, tb);
                const samp_b = try ctx.findOrCreateBinding(.sampler, inst.operands[3].indices[0], 0, 0);
                var ddx_v4 = try ctx.readSourceVec4(inst.operands[4]);
                var ddy_v4 = try ctx.readSourceVec4(inst.operands[5]);
                if (tb.is_1d) {
                    const zero_v = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{
                        .const_vec4f = .{ 0.0, 0.0, 0.0, 0.0 },
                    });
                    ddx_v4 = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{
                        .write_mask_merge = .{ .dst = ddx_v4, .src = zero_v, .mask = 0b0110 },
                    });
                    ddy_v4 = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{
                        .write_mask_merge = .{ .dst = ddy_v4, .src = zero_v, .mask = 0b0110 },
                    });
                }
                const is_2d_grad = (tb.kind == .sampled_image_2d or tb.kind == .sampled_image_2d_array);
                const ddx_c = if (is_2d_grad)
                    try ir.emit(allocator, ctx.cur_block, Type.vec2f, .{
                        .swizzle = .{ .src = ddx_v4, .swizzle = .{ 0, 1, 0, 0 }, .out_count = 2 },
                    })
                else
                    try ir.emit(allocator, ctx.cur_block, Type.vec3f, .{
                        .swizzle = .{ .src = ddx_v4, .swizzle = .{ 0, 1, 2, 0 }, .out_count = 3 },
                    });
                const ddy_c = if (is_2d_grad)
                    try ir.emit(allocator, ctx.cur_block, Type.vec2f, .{
                        .swizzle = .{ .src = ddy_v4, .swizzle = .{ 0, 1, 0, 0 }, .out_count = 2 },
                    })
                else
                    try ir.emit(allocator, ctx.cur_block, Type.vec3f, .{
                        .swizzle = .{ .src = ddy_v4, .swizzle = .{ 0, 1, 2, 0 }, .out_count = 3 },
                    });
                const sampled = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{
                    .sample_2d_grad = .{
                        .texture_binding = tex_b,
                        .sampler_binding = samp_b,
                        .coord = coord,
                        .ddx = ddx_c,
                        .ddy = ddy_c,
                        .const_offset = LowerCtx.sanitize1dOffset(tb, inst.texel_offset),
                    },
                });
                const swizzled = try ctx.applySwizzle(sampled, inst.operands[2].swizzle);
                try ctx.writeDest(inst.operands[0], swizzled, inst.saturate);
            },
            .sample_c, .sample_c_lz => {
                // sample_c[_lz] dst, srcAddress, srcResource(t#), srcSampler(s#), srcReferenceValue
                const addr = try ctx.readSourceVec4(inst.operands[1]);
                const tex_b = try ctx.findOrCreateSrvTexture(inst.operands[2].indices[0]);
                ir.bindings.items[tex_b].is_depth_compare = true;
                const tb = ir.bindings.items[tex_b];
                const coord = try ctx.extractSampleCoord(addr, tb);
                const samp_b = try ctx.findOrCreateBinding(.sampler, inst.operands[3].indices[0], 0, 0);
                const dref = try ctx.readSourceScalarF32(inst.operands[4]);
                const off = LowerCtx.sanitize1dOffset(tb, inst.texel_offset);
                const cmp_op: IrOp = if (inst.opcode == .sample_c_lz)
                    .{ .sample_2d_dref_lz = .{
                        .texture_binding = tex_b,
                        .sampler_binding = samp_b,
                        .coord = coord,
                        .dref = dref,
                        .const_offset = off,
                    } }
                else
                    .{ .sample_2d_dref = .{
                        .texture_binding = tex_b,
                        .sampler_binding = samp_b,
                        .coord = coord,
                        .dref = dref,
                        .const_offset = off,
                    } };
                const scalar = try ir.emit(allocator, ctx.cur_block, Type.f32_ty, cmp_op);
                const splat = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .splat_f32_to_vec4 = scalar });
                try ctx.writeDest(inst.operands[0], splat, inst.saturate);
            },
            .ld => {
                // ld dst, srcAddress(ivec4: xy=coord, w=lod), srcResource(t#)
                const res_slot = inst.operands[2].indices[0];
                var existing_buf_b: ?u32 = null;
                for (ir.bindings.items, 0..) |b, bi| {
                    if (b.kind == .storage_buffer_ro and b.d3d_slot == res_slot) {
                        existing_buf_b = @intCast(bi);
                        break;
                    }
                }
                if (existing_buf_b) |buf_b| {
                    // Typed Buffer<T> SRV load: index by address.x with 16-byte vec4 stride.
                    if (ir.bindings.items[buf_b].stride_bytes < 16) {
                        ir.bindings.items[buf_b].stride_bytes = 16;
                    }
                    const elem_idx = try ctx.readSourceScalarU32(inst.operands[1]);
                    const zero_off = try ir.emit(allocator, ctx.cur_block, Type.u32_ty, .{ .const_u32 = 0 });
                    const loaded = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{
                        .load_structured = .{
                            .binding_index = buf_b,
                            .elem_index = elem_idx,
                            .byte_offset = zero_off,
                        },
                    });
                    const swizzled = try ctx.applySwizzle(loaded, inst.operands[2].swizzle);
                    try ctx.writeDest(inst.operands[0], swizzled, inst.saturate);
                } else {
                    const addr_i4 = try ctx.readSourceVec4I32(inst.operands[1]);
                    const tex_b = try ctx.findOrCreateSrvTexture(res_slot);
                    const tb = ir.bindings.items[tex_b];
                    const coord_i = if (tb.is_1d)
                        try ctx.extract1dIntCoord(addr_i4, tb.kind == .sampled_image_2d_array)
                    else switch (tb.kind) {
                        .uniform_texel_buffer => try ir.emit(allocator, ctx.cur_block, Type.i32_ty, .{
                            .extract = .{ .src = addr_i4, .index = 0 },
                        }),
                        .sampled_image_3d, .sampled_image_2d_array => try ir.emit(allocator, ctx.cur_block, Type.vec3i, .{
                            .swizzle = .{ .src = addr_i4, .swizzle = .{ 0, 1, 2, 0 }, .out_count = 3 },
                        }),
                        else => try ir.emit(allocator, ctx.cur_block, Type.vec2i, .{
                            .swizzle = .{ .src = addr_i4, .swizzle = .{ 0, 1, 0, 0 }, .out_count = 2 },
                        }),
                    };
                    const lod_i = try ir.emit(allocator, ctx.cur_block, Type.i32_ty, .{
                        .extract = .{ .src = addr_i4, .index = 3 },
                    });
                    const fetched = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{
                        .texel_fetch_2d = .{
                            .texture_binding = tex_b,
                            .coord = coord_i,
                            .lod = lod_i,
                            .const_offset = LowerCtx.sanitize1dOffset(tb, inst.texel_offset),
                        },
                    });
                    const swizzled = try ctx.applySwizzle(fetched, inst.operands[2].swizzle);
                    try ctx.writeDest(inst.operands[0], swizzled, inst.saturate);
                }
            },
            .ld_ms => {
                // ld_ms dst, srcAddress, srcResource(t#), sampleIndex -> fallback fetch LOD 0
                const res_slot = inst.operands[2].indices[0];
                const addr_i4 = try ctx.readSourceVec4I32(inst.operands[1]);
                const tex_b = try ctx.findOrCreateSrvTexture(res_slot);
                const coord_i2 = try ir.emit(allocator, ctx.cur_block, Type.vec2i, .{
                    .swizzle = .{ .src = addr_i4, .swizzle = .{ 0, 1, 0, 0 }, .out_count = 2 },
                });
                const lod0 = try ir.emit(allocator, ctx.cur_block, Type.i32_ty, .{ .const_i32 = 0 });
                const fetched = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{
                    .texel_fetch_2d = .{ .texture_binding = tex_b, .coord = coord_i2, .lod = lod0 },
                });
                const swizzled = try ctx.applySwizzle(fetched, inst.operands[2].swizzle);
                try ctx.writeDest(inst.operands[0], swizzled, inst.saturate);
            },
            .resinfo => {
                // resinfo[_rcpFloat|_uint] dst, srcMipLevel, srcResource(t# or u#)
                const mip_level = try ctx.readSourceScalarU32(inst.operands[1]);
                const tex_b = if (inst.operands[2].operand_type == .unordered_access_view)
                    try ctx.findUavBinding(inst.operands[2].indices[0])
                else
                    try ctx.findOrCreateSrvTexture(inst.operands[2].indices[0]);
                var info = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{
                    .resinfo_2d = .{
                        .texture_binding = tex_b,
                        .mip_level = mip_level,
                        .return_type = inst.resinfo_return_type,
                    },
                });
                const rb = ir.bindings.items[tex_b];
                if (rb.is_1d) {
                    if (rb.kind == .sampled_image_2d_array or rb.kind == .storage_image_2d_array) {
                        const shuf = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{
                            .swizzle = .{ .src = info, .swizzle = .{ 0, 2, 1, 3 }, .out_count = 4 },
                        });
                        const zero_v = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{
                            .const_vec4f = .{ 0.0, 0.0, 0.0, 0.0 },
                        });
                        info = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{
                            .write_mask_merge = .{ .dst = shuf, .src = zero_v, .mask = 0b0100 },
                        });
                    } else {
                        info = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{
                            .swizzle = .{ .src = info, .swizzle = .{ 0, 2, 2, 3 }, .out_count = 4 },
                        });
                    }
                }
                const swizzled = try ctx.applySwizzle(info, inst.operands[2].swizzle);
                try ctx.writeDest(inst.operands[0], swizzled, inst.saturate);
            },
            .bufinfo => {
                const res_op = inst.operands[1];
                if (res_op.operand_type == .unordered_access_view or res_op.operand_type == .resource) {
                    const slot = res_op.indices[0];
                    const b_idx = if (res_op.operand_type == .unordered_access_view)
                        try ctx.findUavBinding(slot)
                    else
                        try ctx.findOrCreateSrvTexture(slot);
                    const zero_u = try ir.emit(allocator, ctx.cur_block, Type.u32_ty, .{ .const_u32 = 0 });
                    const info = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{
                        .resinfo_2d = .{ .texture_binding = b_idx, .mip_level = zero_u, .return_type = .uint },
                    });
                    const swizzled = try ctx.applySwizzle(info, res_op.swizzle);
                    try ctx.writeDest(inst.operands[0], swizzled, inst.saturate);
                } else {
                    const zero = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .const_vec4f = .{ 0, 0, 0, 0 } });
                    try ctx.writeDest(inst.operands[0], zero, false);
                }
            },
            .gather4, .gather4_po => {
                // gather4[_po] dst, srcCoord, [offset,] srcResource(t#), srcSampler(s#)
                const is_po = (inst.opcode == .gather4_po);
                const t_idx: usize = if (is_po) 3 else 2;
                const s_idx: usize = if (is_po) 4 else 3;
                const addr = try ctx.readSourceVec4(inst.operands[1]);
                const dyn_off: ?ValueId = if (is_po) blk: {
                    const off_i4 = try ctx.readSourceVec4I32(inst.operands[2]);
                    break :blk try ir.emit(allocator, ctx.cur_block, Type.vec2i, .{
                        .swizzle = .{ .src = off_i4, .swizzle = .{ 0, 1, 0, 0 }, .out_count = 2 },
                    });
                } else null;
                const tex_b = try ctx.findOrCreateSrvTexture(inst.operands[t_idx].indices[0]);
                const coord = try ctx.extractSampleCoord(addr, ir.bindings.items[tex_b]);
                const samp_b = try ctx.findOrCreateBinding(.sampler, inst.operands[s_idx].indices[0], 0, 0);
                const comp: u32 = inst.operands[s_idx].swizzle[0];
                const gathered = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{
                    .gather4 = .{ .texture_binding = tex_b, .sampler_binding = samp_b, .coord = coord, .component = comp, .const_offset = inst.texel_offset, .dyn_offset = dyn_off },
                });
                const swizzled = try ctx.applySwizzle(gathered, inst.operands[t_idx].swizzle);
                try ctx.writeDest(inst.operands[0], swizzled, inst.saturate);
            },
            .gather4_c, .gather4_po_c => {
                const is_po = (inst.opcode == .gather4_po_c);
                const t_idx: usize = if (is_po) 3 else 2;
                const s_idx: usize = if (is_po) 4 else 3;
                const r_idx: usize = if (is_po) 5 else 4;
                const addr = try ctx.readSourceVec4(inst.operands[1]);
                const dyn_off: ?ValueId = if (is_po) blk: {
                    const off_i4 = try ctx.readSourceVec4I32(inst.operands[2]);
                    break :blk try ir.emit(allocator, ctx.cur_block, Type.vec2i, .{
                        .swizzle = .{ .src = off_i4, .swizzle = .{ 0, 1, 0, 0 }, .out_count = 2 },
                    });
                } else null;
                const tex_b = try ctx.findOrCreateSrvTexture(inst.operands[t_idx].indices[0]);
                ir.bindings.items[tex_b].is_depth_compare = true;
                const coord = try ctx.extractSampleCoord(addr, ir.bindings.items[tex_b]);
                const samp_b = try ctx.findOrCreateBinding(.sampler, inst.operands[s_idx].indices[0], 0, 0);
                const dref = try ctx.readSourceScalarF32(inst.operands[r_idx]);
                const gathered = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{
                    .gather4_c = .{ .texture_binding = tex_b, .sampler_binding = samp_b, .coord = coord, .dref = dref, .const_offset = inst.texel_offset, .dyn_offset = dyn_off },
                });
                const swizzled = try ctx.applySwizzle(gathered, inst.operands[t_idx].swizzle);
                try ctx.writeDest(inst.operands[0], swizzled, inst.saturate);
            },
            .lod => {
                const addr = try ctx.readSourceVec4(inst.operands[1]);
                const tex_b = try ctx.findOrCreateSrvTexture(inst.operands[2].indices[0]);
                const coord = try ctx.extractSampleCoord(addr, ir.bindings.items[tex_b]);
                const samp_b = try ctx.findOrCreateBinding(.sampler, inst.operands[3].indices[0], 0, 0);
                const queried = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{
                    .lod_query = .{ .texture_binding = tex_b, .sampler_binding = samp_b, .coord = coord },
                });
                const swizzled = try ctx.applySwizzle(queried, inst.operands[2].swizzle);
                try ctx.writeDest(inst.operands[0], swizzled, inst.saturate);
            },
            .ld_uav_typed => {
                const b_idx = try ctx.findUavBinding(inst.operands[2].indices[0]);
                const ub = ir.bindings.items[b_idx];
                const kind = ub.kind;
                if (kind == .storage_image_2d or kind == .storage_image_2d_array or kind == .storage_image_3d or kind == .storage_texel_buffer) {
                    const addr_i4 = try ctx.readSourceVec4I32(inst.operands[1]);
                    const coord = if (ub.is_1d and (kind == .storage_image_2d or kind == .storage_image_2d_array))
                        try ctx.extract1dIntCoord(addr_i4, kind == .storage_image_2d_array)
                    else switch (kind) {
                        .storage_texel_buffer => try ir.emit(allocator, ctx.cur_block, Type.i32_ty, .{
                            .extract = .{ .src = addr_i4, .index = 0 },
                        }),
                        .storage_image_2d_array, .storage_image_3d => try ir.emit(allocator, ctx.cur_block, Type.vec3i, .{
                            .swizzle = .{ .src = addr_i4, .swizzle = .{ 0, 1, 2, 0 }, .out_count = 3 },
                        }),
                        else => try ir.emit(allocator, ctx.cur_block, Type.vec2i, .{
                            .swizzle = .{ .src = addr_i4, .swizzle = .{ 0, 1, 0, 0 }, .out_count = 2 },
                        }),
                    };
                    const loaded = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{
                        .load_uav_typed = .{ .binding_index = b_idx, .coord = coord },
                    });
                    const swizzled = try ctx.applySwizzle(loaded, inst.operands[2].swizzle);
                    try ctx.writeDest(inst.operands[0], swizzled, inst.saturate);
                } else {
                    const elem_idx = try ctx.readSourceScalarU32(inst.operands[1]);
                    const zero_off = try ir.emit(allocator, ctx.cur_block, Type.u32_ty, .{ .const_u32 = 0 });
                    const loaded = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{
                        .load_structured = .{ .binding_index = b_idx, .elem_index = elem_idx, .byte_offset = zero_off },
                    });
                    const swizzled = try ctx.applySwizzle(loaded, inst.operands[2].swizzle);
                    try ctx.writeDest(inst.operands[0], swizzled, inst.saturate);
                }
            },
            .store_uav_typed => {
                const b_idx = try ctx.findUavBinding(inst.operands[0].indices[0]);
                const ub = ir.bindings.items[b_idx];
                const kind = ub.kind;
                const val = try ctx.readSourceVec4(inst.operands[2]);
                if (kind == .storage_image_2d or kind == .storage_image_2d_array or kind == .storage_image_3d or kind == .storage_texel_buffer) {
                    const addr_i4 = try ctx.readSourceVec4I32(inst.operands[1]);
                    const coord = if (ub.is_1d and (kind == .storage_image_2d or kind == .storage_image_2d_array))
                        try ctx.extract1dIntCoord(addr_i4, kind == .storage_image_2d_array)
                    else switch (kind) {
                        .storage_texel_buffer => try ir.emit(allocator, ctx.cur_block, Type.i32_ty, .{
                            .extract = .{ .src = addr_i4, .index = 0 },
                        }),
                        .storage_image_2d_array, .storage_image_3d => try ir.emit(allocator, ctx.cur_block, Type.vec3i, .{
                            .swizzle = .{ .src = addr_i4, .swizzle = .{ 0, 1, 2, 0 }, .out_count = 3 },
                        }),
                        else => try ir.emit(allocator, ctx.cur_block, Type.vec2i, .{
                            .swizzle = .{ .src = addr_i4, .swizzle = .{ 0, 1, 0, 0 }, .out_count = 2 },
                        }),
                    };
                    _ = try ir.emit(allocator, ctx.cur_block, Type.void_ty, .{
                        .store_uav_typed = .{ .binding_index = b_idx, .coord = coord, .value = val },
                    });
                } else {
                    const elem_idx = try ctx.readSourceScalarU32(inst.operands[1]);
                    const zero_off = try ir.emit(allocator, ctx.cur_block, Type.u32_ty, .{ .const_u32 = 0 });
                    _ = try ir.emit(allocator, ctx.cur_block, Type.void_ty, .{
                        .store_structured = .{
                            .binding_index = b_idx,
                            .elem_index = elem_idx,
                            .byte_offset = zero_off,
                            .value = val,
                            .write_mask = inst.operands[0].write_mask,
                        },
                    });
                }
            },
            .ld_structured => {
                // ld_structured dst, srcAddress(elem_idx), srcByteOffset, srcSRV/UAV/TGSM
                const elem_idx = try ctx.readSourceScalarU32(inst.operands[1]);
                const byte_off = try ctx.readSourceScalarU32(inst.operands[2]);
                const res_op = inst.operands[3];
                const loaded = if (res_op.operand_type == .thread_group_shared_memory) blk_tgsm: {
                    const tg_idx = try ctx.findOrCreateTgsm(res_op.indices[0], 64, 16);
                    break :blk_tgsm try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{
                        .load_tgsm_structured = .{
                            .tgsm_index = tg_idx,
                            .elem_index = elem_idx,
                            .byte_offset = byte_off,
                        },
                    });
                } else blk_buf: {
                    const kind: DescriptorKind = if (res_op.operand_type == .unordered_access_view)
                        .storage_buffer_rw
                    else
                        .storage_buffer_ro;
                    const b_idx = try ctx.findOrCreateBinding(kind, res_op.indices[0], 0, 16);
                    break :blk_buf try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{
                        .load_structured = .{
                            .binding_index = b_idx,
                            .elem_index = elem_idx,
                            .byte_offset = byte_off,
                        },
                    });
                };
                const swizzled = try ctx.applySwizzle(loaded, res_op.swizzle);
                try ctx.writeDest(inst.operands[0], swizzled, inst.saturate);
            },
            .store_structured => {
                // store_structured dstUAV/TGSM, dstAddress(elem_idx), dstByteOffset, srcValue
                const elem_idx = try ctx.readSourceScalarU32(inst.operands[1]);
                const byte_off = try ctx.readSourceScalarU32(inst.operands[2]);
                const val = try ctx.readSourceVec4(inst.operands[3]);
                if (inst.operands[0].operand_type == .thread_group_shared_memory) {
                    const tg_idx = try ctx.findOrCreateTgsm(inst.operands[0].indices[0], 64, 16);
                    _ = try ir.emit(allocator, ctx.cur_block, Type.void_ty, .{
                        .store_tgsm_structured = .{
                            .tgsm_index = tg_idx,
                            .elem_index = elem_idx,
                            .byte_offset = byte_off,
                            .value = val,
                            .write_mask = inst.operands[0].write_mask,
                        },
                    });
                } else {
                    const b_idx = try ctx.findOrCreateBinding(.storage_buffer_rw, inst.operands[0].indices[0], 0, 16);
                    _ = try ir.emit(allocator, ctx.cur_block, Type.void_ty, .{
                        .store_structured = .{
                            .binding_index = b_idx,
                            .elem_index = elem_idx,
                            .byte_offset = byte_off,
                            .value = val,
                            .write_mask = inst.operands[0].write_mask,
                        },
                    });
                }
            },
            .ld_raw => {
                // ld_raw dst, srcByteOffset, srcSRV/UAV/TGSM
                const byte_off = try ctx.readSourceScalarU32(inst.operands[1]);
                const res_op = inst.operands[2];
                const loaded = if (res_op.operand_type == .thread_group_shared_memory) blk_tgsm: {
                    const tg_idx = try ctx.findOrCreateTgsm(res_op.indices[0], 64, 4);
                    break :blk_tgsm try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{
                        .load_tgsm_raw = .{ .tgsm_index = tg_idx, .byte_offset = byte_off },
                    });
                } else blk_buf: {
                    const kind: DescriptorKind = if (res_op.operand_type == .unordered_access_view)
                        .storage_buffer_rw
                    else
                        .storage_buffer_ro;
                    const b_idx = try ctx.findOrCreateBinding(kind, res_op.indices[0], 0, 4);
                    break :blk_buf try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{
                        .load_raw = .{ .binding_index = b_idx, .byte_offset = byte_off },
                    });
                };
                const swizzled = try ctx.applySwizzle(loaded, res_op.swizzle);
                try ctx.writeDest(inst.operands[0], swizzled, inst.saturate);
            },
            .store_raw => {
                // store_raw dstUAV/TGSM, dstByteOffset, srcValue
                const byte_off = try ctx.readSourceScalarU32(inst.operands[1]);
                const val = try ctx.readSourceVec4(inst.operands[2]);
                if (inst.operands[0].operand_type == .thread_group_shared_memory) {
                    const tg_idx = try ctx.findOrCreateTgsm(inst.operands[0].indices[0], 64, 4);
                    _ = try ir.emit(allocator, ctx.cur_block, Type.void_ty, .{
                        .store_tgsm_raw = .{
                            .tgsm_index = tg_idx,
                            .byte_offset = byte_off,
                            .value = val,
                            .write_mask = inst.operands[0].write_mask,
                        },
                    });
                } else {
                    const b_idx = try ctx.findOrCreateBinding(.storage_buffer_rw, inst.operands[0].indices[0], 0, 4);
                    _ = try ir.emit(allocator, ctx.cur_block, Type.void_ty, .{
                        .store_raw = .{
                            .binding_index = b_idx,
                            .byte_offset = byte_off,
                            .value = val,
                            .write_mask = inst.operands[0].write_mask,
                        },
                    });
                }
            },
            .sync => {
                _ = try ir.emit(allocator, ctx.cur_block, Type.void_ty, .{ .sync_barrier = inst.sync_flags });
            },
            .f32tof16 => {
                const a = try ctx.readSourceVec4(inst.operands[1]);
                const res = try ir.emit(allocator, ctx.cur_block, Type.vec4u, .{ .f32tof16 = a });
                const fv = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .bitcast_vec4u_to_vec4f = res });
                try ctx.writeDest(inst.operands[0], fv, false);
            },
            .f16tof32 => {
                const a = try ctx.readSourceVec4U32(inst.operands[1]);
                const res = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .f16tof32 = a });
                try ctx.writeDest(inst.operands[0], res, inst.saturate);
            },
            .uaddc => {
                // uaddc dst0, dst1(carry), src0, src1
                const a = try ctx.readSourceVec4U32(inst.operands[2]);
                const b = try ctx.readSourceVec4U32(inst.operands[3]);
                if (inst.operands[0].operand_type != .null_reg) {
                    const sum = try ir.emit(allocator, ctx.cur_block, Type.vec4u, .{ .uaddc_sum = .{ .lhs = a, .rhs = b } });
                    const sf = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .bitcast_vec4u_to_vec4f = sum });
                    try ctx.writeDest(inst.operands[0], sf, false);
                }
                if (inst.operands[1].operand_type != .null_reg) {
                    const cy = try ir.emit(allocator, ctx.cur_block, Type.vec4u, .{ .uaddc_carry = .{ .lhs = a, .rhs = b } });
                    const cf = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .bitcast_vec4u_to_vec4f = cy });
                    try ctx.writeDest(inst.operands[1], cf, false);
                }
            },
            .usubb => {
                const a = try ctx.readSourceVec4U32(inst.operands[2]);
                const b = try ctx.readSourceVec4U32(inst.operands[3]);
                if (inst.operands[0].operand_type != .null_reg) {
                    const diff = try ir.emit(allocator, ctx.cur_block, Type.vec4u, .{ .usubb_diff = .{ .lhs = a, .rhs = b } });
                    const df = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .bitcast_vec4u_to_vec4f = diff });
                    try ctx.writeDest(inst.operands[0], df, false);
                }
                if (inst.operands[1].operand_type != .null_reg) {
                    const bw = try ir.emit(allocator, ctx.cur_block, Type.vec4u, .{ .usubb_borrow = .{ .lhs = a, .rhs = b } });
                    const bf = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .bitcast_vec4u_to_vec4f = bw });
                    try ctx.writeDest(inst.operands[1], bf, false);
                }
            },
            .countbits => {
                const a = try ctx.readSourceVec4U32(inst.operands[1]);
                const res = try ir.emit(allocator, ctx.cur_block, Type.vec4u, .{ .countbits = a });
                const fv = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .bitcast_vec4u_to_vec4f = res });
                try ctx.writeDest(inst.operands[0], fv, false);
            },
            .firstbit_hi => {
                const a = try ctx.readSourceVec4U32(inst.operands[1]);
                const res = try ir.emit(allocator, ctx.cur_block, Type.vec4u, .{ .firstbit_hi = a });
                const fv = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .bitcast_vec4u_to_vec4f = res });
                try ctx.writeDest(inst.operands[0], fv, false);
            },
            .firstbit_lo => {
                const a = try ctx.readSourceVec4U32(inst.operands[1]);
                const res = try ir.emit(allocator, ctx.cur_block, Type.vec4u, .{ .firstbit_lo = a });
                const fv = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .bitcast_vec4u_to_vec4f = res });
                try ctx.writeDest(inst.operands[0], fv, false);
            },
            .firstbit_shi => {
                const a = try ctx.readSourceVec4I32(inst.operands[1]);
                const res = try ir.emit(allocator, ctx.cur_block, Type.vec4i, .{ .firstbit_shi = a });
                const fv = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .bitcast_vec4i_to_vec4f = res });
                try ctx.writeDest(inst.operands[0], fv, false);
            },
            .bfrev => {
                const a = try ctx.readSourceVec4U32(inst.operands[1]);
                const res = try ir.emit(allocator, ctx.cur_block, Type.vec4u, .{ .bfrev = a });
                const fv = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .bitcast_vec4u_to_vec4f = res });
                try ctx.writeDest(inst.operands[0], fv, false);
            },
            .ubfe => {
                const w = try ctx.readSourceVec4U32(inst.operands[1]);
                const o = try ctx.readSourceVec4U32(inst.operands[2]);
                const s = try ctx.readSourceVec4U32(inst.operands[3]);
                const res = try ir.emit(allocator, ctx.cur_block, Type.vec4u, .{ .ubfe = .{ .width = w, .offset = o, .src = s } });
                const fv = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .bitcast_vec4u_to_vec4f = res });
                try ctx.writeDest(inst.operands[0], fv, false);
            },
            .ibfe => {
                const w = try ctx.readSourceVec4U32(inst.operands[1]);
                const o = try ctx.readSourceVec4U32(inst.operands[2]);
                const s = try ctx.readSourceVec4I32(inst.operands[3]);
                const res = try ir.emit(allocator, ctx.cur_block, Type.vec4i, .{ .ibfe = .{ .width = w, .offset = o, .src = s } });
                const fv = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .bitcast_vec4i_to_vec4f = res });
                try ctx.writeDest(inst.operands[0], fv, false);
            },
            .bfi => {
                const w = try ctx.readSourceVec4U32(inst.operands[1]);
                const o = try ctx.readSourceVec4U32(inst.operands[2]);
                const ins = try ctx.readSourceVec4U32(inst.operands[3]);
                const b = try ctx.readSourceVec4U32(inst.operands[4]);
                const res = try ir.emit(allocator, ctx.cur_block, Type.vec4u, .{
                    .bfi = .{ .width = w, .offset = o, .insert = ins, .base = b },
                });
                const fv = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .bitcast_vec4u_to_vec4f = res });
                try ctx.writeDest(inst.operands[0], fv, false);
            },
            .swapc => {
                // swapc dst0, dst1, cond, src0, src1
                const cond = try ctx.readSourceVec4Raw(inst.operands[2]);
                const s0 = try ctx.readSourceVec4(inst.operands[3]);
                const s1 = try ctx.readSourceVec4(inst.operands[4]);
                if (inst.operands[0].operand_type != .null_reg) {
                    const out0 = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{
                        .movc = .{ .cond = cond, .true_val = s1, .false_val = s0 },
                    });
                    try ctx.writeDest(inst.operands[0], out0, inst.saturate);
                }
                if (inst.operands[1].operand_type != .null_reg) {
                    const out1 = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{
                        .movc = .{ .cond = cond, .true_val = s0, .false_val = s1 },
                    });
                    try ctx.writeDest(inst.operands[1], out1, inst.saturate);
                }
            },
            .eval_snapped, .eval_sample_index, .eval_centroid => {
                const v = try ctx.readSourceVec4(inst.operands[1]);
                try ctx.writeDest(inst.operands[0], v, inst.saturate);
            },
            .abort_op, .debug_break => {},
            .sample_pos => {
                const zero = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .const_vec4f = .{ 0, 0, 0, 0 } });
                try ctx.writeDest(inst.operands[0], zero, inst.saturate);
            },
            .sample_info => {
                const one_val: f32 = if (inst.resinfo_return_type == .uint) @bitCast(@as(u32, 1)) else 1.0;
                const info = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .const_vec4f = .{ one_val, 0, 0, 0 } });
                const swizzled = if (inst.operand_count >= 2) try ctx.applySwizzle(info, inst.operands[1].swizzle) else info;
                try ctx.writeDest(inst.operands[0], swizzled, inst.saturate);
            },
            .imm_atomic_alloc, .imm_atomic_consume => {
                const uav_slot = inst.operands[1].indices[0];
                const cnt_b = try ctx.findOrCreateBinding(.uav_counter, uav_slot, 0, 4);
                const cnt_u = try ir.emit(allocator, ctx.cur_block, Type.u32_ty, .{
                    .uav_counter_op = .{
                        .counter_binding = cnt_b,
                        .is_consume = (inst.opcode == .imm_atomic_consume),
                    },
                });
                if (inst.operands[0].operand_type != .null_reg) {
                    const rf = try ir.emit(allocator, ctx.cur_block, Type.f32_ty, .{ .bitcast_u32_to_f32 = cnt_u });
                    const rv = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .splat_f32_to_vec4 = rf });
                    try ctx.writeDest(inst.operands[0], rv, false);
                }
            },
            .atomic_and,
            .atomic_or,
            .atomic_xor,
            .atomic_cmp_store,
            .atomic_iadd,
            .atomic_imax,
            .atomic_imin,
            .atomic_umax,
            .atomic_umin,
            .imm_atomic_iadd,
            .imm_atomic_and,
            .imm_atomic_or,
            .imm_atomic_xor,
            .imm_atomic_exch,
            .imm_atomic_cmp_exch,
            .imm_atomic_imax,
            .imm_atomic_imin,
            .imm_atomic_umax,
            .imm_atomic_umin,
            => {
                const returns_old = @intFromEnum(inst.opcode) >= @intFromEnum(dxbc.Opcode.imm_atomic_iadd);
                const dst_op = inst.operands[if (returns_old) @as(usize, 1) else 0];
                const addr_op = inst.operands[if (returns_old) @as(usize, 2) else 1];
                const src0_op = inst.operands[if (returns_old) @as(usize, 3) else 2];
                const has_src1 = inst.operand_count > (if (returns_old) @as(u8, 4) else 3);
                const ak: AtomicKind = switch (inst.opcode) {
                    .atomic_and, .imm_atomic_and => .bit_and,
                    .atomic_or, .imm_atomic_or => .bit_or,
                    .atomic_xor, .imm_atomic_xor => .bit_xor,
                    .atomic_cmp_store, .imm_atomic_cmp_exch => .cmp_xchg,
                    .imm_atomic_exch => .xchg,
                    .atomic_imax, .imm_atomic_imax => .imax,
                    .atomic_imin, .imm_atomic_imin => .imin,
                    .atomic_umax, .imm_atomic_umax => .umax,
                    .atomic_umin, .imm_atomic_umin => .umin,
                    else => .iadd,
                };
                const addr_v4 = try ctx.readSourceVec4Raw(addr_op);
                const elem_f = try ir.emit(allocator, ctx.cur_block, Type.f32_ty, .{ .extract = .{ .src = addr_v4, .index = 0 } });
                const elem_u = try ir.emit(allocator, ctx.cur_block, Type.u32_ty, .{ .bitcast_f32_to_u32 = elem_f });
                const off_f = try ir.emit(allocator, ctx.cur_block, Type.f32_ty, .{ .extract = .{ .src = addr_v4, .index = 1 } });
                const off_u = try ir.emit(allocator, ctx.cur_block, Type.u32_ty, .{ .bitcast_f32_to_u32 = off_f });
                const src0_u = try ctx.readSourceScalarU32(src0_op);
                const src1_u = if (has_src1)
                    try ctx.readSourceScalarU32(inst.operands[if (returns_old) @as(usize, 4) else 3])
                else
                    try ir.emit(allocator, ctx.cur_block, Type.u32_ty, .{ .const_u32 = 0 });

                if (dst_op.operand_type == .thread_group_shared_memory) {
                    const tg_idx = try ctx.findOrCreateTgsm(dst_op.indices[0], 64, 4);
                    const is_struct = ir.tgsm_decls.items[tg_idx].is_structured;
                    const res_ty = if (returns_old) Type.u32_ty else Type.void_ty;
                    const r = try ir.emit(allocator, ctx.cur_block, res_ty, .{
                        .atomic_tgsm = .{
                            .tgsm_index = tg_idx,
                            .elem_index = elem_u,
                            .byte_offset = if (is_struct) off_u else elem_u,
                            .op = ak,
                            .src0 = src0_u,
                            .src1 = src1_u,
                            .is_structured = is_struct,
                            .returns_old = returns_old,
                        },
                    });
                    if (returns_old and inst.operands[0].operand_type != .null_reg) {
                        const rf = try ir.emit(allocator, ctx.cur_block, Type.f32_ty, .{ .bitcast_u32_to_f32 = r });
                        const rv = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .splat_f32_to_vec4 = rf });
                        try ctx.writeDest(inst.operands[0], rv, false);
                    }
                } else {
                    const b_idx = try ctx.findUavBinding(dst_op.indices[0]);
                    const is_typed_buf = ir.bindings.items[b_idx].is_typed_uav_buf;
                    const is_struct = ir.bindings.items[b_idx].is_structured or is_typed_buf;
                    const byte_off_val = if (is_typed_buf)
                        try ir.emit(allocator, ctx.cur_block, Type.u32_ty, .{ .const_u32 = 0 })
                    else if (is_struct)
                        off_u
                    else
                        elem_u;
                    const res_ty = if (returns_old) Type.u32_ty else Type.void_ty;
                    const r = try ir.emit(allocator, ctx.cur_block, res_ty, .{
                        .atomic_uav = .{
                            .binding_index = b_idx,
                            .elem_index = elem_u,
                            .byte_offset = byte_off_val,
                            .op = ak,
                            .src0 = src0_u,
                            .src1 = src1_u,
                            .is_structured = is_struct,
                            .returns_old = returns_old,
                        },
                    });
                    if (returns_old and inst.operands[0].operand_type != .null_reg) {
                        const rf = try ir.emit(allocator, ctx.cur_block, Type.f32_ty, .{ .bitcast_u32_to_f32 = r });
                        const rv = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{ .splat_f32_to_vec4 = rf });
                        try ctx.writeDest(inst.operands[0], rv, false);
                    }
                }
            },
            .discard => {
                const cond_vec = try ctx.readSourceVec4Raw(inst.operands[0]);
                const cond_scalar = try ir.emit(allocator, ctx.cur_block, Type.f32_ty, .{
                    .extract = .{ .src = cond_vec, .index = 0 },
                });
                const cond_bool = try ir.emit(allocator, ctx.cur_block, Type.bool_ty, if (inst.test_nonzero)
                    .{ .test_nonzero = cond_scalar }
                else
                    .{ .test_zero = cond_scalar });
                try ctx.flushDirtyTemps();

                const discard_blk = try ir.addBlock(allocator);
                const merge_blk = try ir.addBlock(allocator);

                ir.blocks.items[ctx.cur_block].merge = .{ .selection = .{ .merge_block = merge_blk } };
                ir.blocks.items[ctx.cur_block].terminator = .{
                    .cond_branch = .{
                        .cond = cond_bool,
                        .true_block = discard_blk,
                        .false_block = merge_blk,
                    },
                };

                _ = try ir.emit(allocator, discard_blk, Type.void_ty, .demote);
                ir.blocks.items[discard_blk].terminator = .{ .branch = merge_blk };

                ctx.cur_block = merge_blk;
                ctx.block_terminated = false;
                ctx.invalidateSsaCache();
            },
            .if_op => {
                const cond_vec = try ctx.readSourceVec4Raw(inst.operands[0]);
                const cond_scalar = try ir.emit(allocator, ctx.cur_block, Type.f32_ty, .{
                    .extract = .{ .src = cond_vec, .index = 0 },
                });
                const cond_bool = try ir.emit(allocator, ctx.cur_block, Type.bool_ty, if (inst.test_nonzero)
                    .{ .test_nonzero = cond_scalar }
                else
                    .{ .test_zero = cond_scalar });
                try ctx.flushDirtyTemps();

                const true_blk = try ir.addBlock(allocator);
                const else_blk = try ir.addBlock(allocator);
                const merge_blk = try ir.addBlock(allocator);

                ir.blocks.items[ctx.cur_block].merge = .{ .selection = .{ .merge_block = merge_blk } };
                ir.blocks.items[ctx.cur_block].terminator = .{
                    .cond_branch = .{
                        .cond = cond_bool,
                        .true_block = true_blk,
                        .false_block = else_blk,
                    },
                };

                try ctx.cf_stack.append(allocator, .{ .if_block = .{
                    .else_block = else_blk,
                    .merge_block = merge_blk,
                    .has_else = false,
                } });
                ctx.cur_block = true_blk;
                ctx.block_terminated = false;
                ctx.invalidateSsaCache();
            },
            .loop => {
                try ctx.flushDirtyTemps();
                const header_blk = try ir.addBlock(allocator);
                const body_blk = try ir.addBlock(allocator);
                const continue_blk = try ir.addBlock(allocator);
                const merge_blk = try ir.addBlock(allocator);

                ir.blocks.items[ctx.cur_block].terminator = .{ .branch = header_blk };
                ir.blocks.items[header_blk].merge = .{
                    .loop = .{ .merge_block = merge_blk, .continue_block = continue_blk },
                };
                ir.blocks.items[header_blk].terminator = .{ .branch = body_blk };

                try ctx.cf_stack.append(allocator, .{ .loop_block = .{
                    .header_block = header_blk,
                    .continue_block = continue_blk,
                    .merge_block = merge_blk,
                } });
                ctx.cur_block = body_blk;
                ctx.block_terminated = false;
                ctx.invalidateSsaCache();
            },
            .switch_op => {
                const sel_u = try ctx.readSourceScalarU32(inst.operands[0]);
                try ctx.flushDirtyTemps();
                const hdr_blk = ctx.cur_block;
                const first_blk = try ir.addBlock(allocator);
                const merge_blk = try ir.addBlock(allocator);
                ir.blocks.items[hdr_blk].merge = .{ .selection = .{ .merge_block = merge_blk } };
                try ctx.cf_stack.append(allocator, .{ .switch_block = .{
                    .header_block = hdr_blk,
                    .merge_block = merge_blk,
                    .default_block = null,
                    .selector = sel_u,
                    .cases = .empty,
                    .has_cur_body = false,
                } });
                ctx.cur_block = first_blk;
                ctx.block_terminated = false;
                ctx.invalidateSsaCache();
            },
            .break_op => {
                const merge_blk = ctx.findEnclosingBreakMerge() orelse return error.UnbalancedControlFlow;
                try ctx.flushDirtyTemps();
                ir.blocks.items[ctx.cur_block].terminator = .{ .branch = merge_blk };
                ctx.block_terminated = true;
            },
            .breakc => {
                const merge_blk = ctx.findEnclosingBreakMerge() orelse return error.UnbalancedControlFlow;
                const cond_vec = try ctx.readSourceVec4Raw(inst.operands[0]);
                const cond_scalar = try ir.emit(allocator, ctx.cur_block, Type.f32_ty, .{
                    .extract = .{ .src = cond_vec, .index = 0 },
                });
                const cond_bool = try ir.emit(allocator, ctx.cur_block, Type.bool_ty, if (inst.test_nonzero)
                    .{ .test_nonzero = cond_scalar }
                else
                    .{ .test_zero = cond_scalar });
                try ctx.flushDirtyTemps();

                const cont_after = try ir.addBlock(allocator);
                ir.blocks.items[ctx.cur_block].merge = .{ .selection = .{ .merge_block = cont_after } };
                ir.blocks.items[ctx.cur_block].terminator = .{
                    .cond_branch = .{
                        .cond = cond_bool,
                        .true_block = merge_blk,
                        .false_block = cont_after,
                    },
                };
                ctx.cur_block = cont_after;
                ctx.block_terminated = false;
                ctx.invalidateSsaCache();
            },
            .continue_op => {
                const loop = ctx.findEnclosingLoop() orelse return error.UnbalancedControlFlow;
                try ctx.flushDirtyTemps();
                ir.blocks.items[ctx.cur_block].terminator = .{ .branch = loop.continue_block };
                ctx.block_terminated = true;
            },
            .continuec => {
                const loop = ctx.findEnclosingLoop() orelse return error.UnbalancedControlFlow;
                const cond_vec = try ctx.readSourceVec4Raw(inst.operands[0]);
                const cond_scalar = try ir.emit(allocator, ctx.cur_block, Type.f32_ty, .{
                    .extract = .{ .src = cond_vec, .index = 0 },
                });
                const cond_bool = try ir.emit(allocator, ctx.cur_block, Type.bool_ty, if (inst.test_nonzero)
                    .{ .test_nonzero = cond_scalar }
                else
                    .{ .test_zero = cond_scalar });
                try ctx.flushDirtyTemps();

                const cont_after = try ir.addBlock(allocator);
                ir.blocks.items[ctx.cur_block].merge = .{ .selection = .{ .merge_block = cont_after } };
                ir.blocks.items[ctx.cur_block].terminator = .{
                    .cond_branch = .{
                        .cond = cond_bool,
                        .true_block = loop.continue_block,
                        .false_block = cont_after,
                    },
                };
                ctx.cur_block = cont_after;
                ctx.block_terminated = false;
                ctx.invalidateSsaCache();
            },
            .ret => {
                ir.blocks.items[ctx.cur_block].terminator = .ret;
                ctx.block_terminated = true;
                ctx.invalidateSsaCache();
            },
            .retc => {
                const cond_vec = try ctx.readSourceVec4Raw(inst.operands[0]);
                const cond_scalar = try ir.emit(allocator, ctx.cur_block, Type.f32_ty, .{
                    .extract = .{ .src = cond_vec, .index = 0 },
                });
                const cond_bool = try ir.emit(allocator, ctx.cur_block, Type.bool_ty, if (inst.test_nonzero)
                    .{ .test_nonzero = cond_scalar }
                else
                    .{ .test_zero = cond_scalar });
                try ctx.flushDirtyTemps();

                const ret_blk = try ir.addBlock(allocator);
                const cont_after = try ir.addBlock(allocator);
                ir.blocks.items[ctx.cur_block].merge = .{ .selection = .{ .merge_block = cont_after } };
                ir.blocks.items[ctx.cur_block].terminator = .{
                    .cond_branch = .{
                        .cond = cond_bool,
                        .true_block = ret_blk,
                        .false_block = cont_after,
                    },
                };
                ir.blocks.items[ret_blk].terminator = .ret;
                ctx.cur_block = cont_after;
                ctx.block_terminated = false;
                ctx.invalidateSsaCache();
            },
            else => {
                dxbc.recordDiag(2, @intFromEnum(inst.opcode), 0, 0, inst.operand_count);
                return error.UnsupportedOpcode;
            },
        }
    }

    if (ctx.cf_stack.items.len != 0) return error.UnbalancedControlFlow;
    if (!ctx.block_terminated) {
        ir.blocks.items[ctx.cur_block].terminator = .ret;
    }

    return ir;
}

// ============================================================================
// Optimization Passes: Constant Folding + Dead-Code Elimination
// ============================================================================

pub const OptStats = struct {
    folded_constants: usize = 0,
    eliminated_insts: usize = 0,
};

fn getConstVec4f(ir: *const IrModule, id: ValueId) ?[4]f32 {
    return switch (ir.values.items[id].op) {
        .const_vec4f => |v| v,
        else => null,
    };
}

fn getConstF32(ir: *const IrModule, id: ValueId) ?f32 {
    return switch (ir.values.items[id].op) {
        .const_f32 => |v| v,
        else => null,
    };
}

fn isSideEffecting(op: IrOp) bool {
    return switch (op) {
        .store_output,
        .store_temp,
        .store_indexable_temp,
        .store_structured,
        .store_raw,
        .store_uav_typed,
        .store_tgsm_raw,
        .store_tgsm_structured,
        .sync_barrier,
        .uav_counter_op,
        .atomic_uav,
        .atomic_tgsm,
        .demote,
        .emit_vertex,
        .end_primitive,
        => true,
        else => false,
    };
}

fn markValueRefs(op: IrOp, worklist: *std.ArrayList(ValueId), live: []bool, allocator: std.mem.Allocator) !void {
    const push = struct {
        fn f(id: ValueId, wl: *std.ArrayList(ValueId), lv: []bool, alloc: std.mem.Allocator) !void {
            if (id < lv.len and !lv[id]) {
                lv[id] = true;
                try wl.append(alloc, id);
            }
        }
    }.f;

    switch (op) {
        .dead,
        .const_f32,
        .const_u32,
        .const_i32,
        .const_bool,
        .const_vec4f,
        .const_vec4u,
        .const_vec4i,
        .load_input,
        .load_temp,
        .load_cbuffer,
        .demote,
        .emit_vertex,
        .end_primitive,
        => {},

        .load_gs_input => |s| try push(s.vertex_index, worklist, live, allocator),
        .store_output => |s| try push(s.value, worklist, live, allocator),
        .store_temp => |s| try push(s.value, worklist, live, allocator),
        .load_cbuffer_dynamic => |s| try push(s.vec4_index, worklist, live, allocator),
        .load_icb => |s| try push(s.index, worklist, live, allocator),
        .load_indexable_temp => |s| try push(s.elem_index, worklist, live, allocator),
        .store_indexable_temp => |s| {
            try push(s.elem_index, worklist, live, allocator);
            try push(s.value, worklist, live, allocator);
        },
        .bool_to_vec4f_mask => |v| try push(v, worklist, live, allocator),
        .sample_2d => |s| try push(s.coord, worklist, live, allocator),
        .sample_2d_lod => |s| {
            try push(s.coord, worklist, live, allocator);
            try push(s.lod, worklist, live, allocator);
        },
        .sample_2d_bias => |s| {
            try push(s.coord, worklist, live, allocator);
            try push(s.bias, worklist, live, allocator);
        },
        .sample_2d_grad => |s| {
            try push(s.coord, worklist, live, allocator);
            try push(s.ddx, worklist, live, allocator);
            try push(s.ddy, worklist, live, allocator);
        },
        .sample_2d_dref, .sample_2d_dref_lz => |s| {
            try push(s.coord, worklist, live, allocator);
            try push(s.dref, worklist, live, allocator);
        },
        .texel_fetch_2d => |s| {
            try push(s.coord, worklist, live, allocator);
            try push(s.lod, worklist, live, allocator);
        },
        .resinfo_2d => |s| try push(s.mip_level, worklist, live, allocator),
        .gather4 => |s| {
            try push(s.coord, worklist, live, allocator);
            if (s.dyn_offset) |off| try push(off, worklist, live, allocator);
        },
        .lod_query => |s| try push(s.coord, worklist, live, allocator),
        .gather4_c => |s| {
            try push(s.coord, worklist, live, allocator);
            try push(s.dref, worklist, live, allocator);
            if (s.dyn_offset) |off| try push(off, worklist, live, allocator);
        },
        .load_uav_typed => |s| try push(s.coord, worklist, live, allocator),
        .store_uav_typed => |s| {
            try push(s.coord, worklist, live, allocator);
            try push(s.value, worklist, live, allocator);
        },
        .load_tgsm_raw => |s| try push(s.byte_offset, worklist, live, allocator),
        .store_tgsm_raw => |s| {
            try push(s.byte_offset, worklist, live, allocator);
            try push(s.value, worklist, live, allocator);
        },
        .load_tgsm_structured => |s| {
            try push(s.elem_index, worklist, live, allocator);
            try push(s.byte_offset, worklist, live, allocator);
        },
        .store_tgsm_structured => |s| {
            try push(s.elem_index, worklist, live, allocator);
            try push(s.byte_offset, worklist, live, allocator);
            try push(s.value, worklist, live, allocator);
        },
        .sync_barrier => {},
        .uav_counter_op => {},
        .atomic_uav => |s| {
            try push(s.elem_index, worklist, live, allocator);
            try push(s.byte_offset, worklist, live, allocator);
            try push(s.src0, worklist, live, allocator);
            try push(s.src1, worklist, live, allocator);
        },
        .atomic_tgsm => |s| {
            try push(s.elem_index, worklist, live, allocator);
            try push(s.byte_offset, worklist, live, allocator);
            try push(s.src0, worklist, live, allocator);
            try push(s.src1, worklist, live, allocator);
        },
        .load_structured => |s| {
            try push(s.elem_index, worklist, live, allocator);
            try push(s.byte_offset, worklist, live, allocator);
        },
        .store_structured => |s| {
            try push(s.elem_index, worklist, live, allocator);
            try push(s.byte_offset, worklist, live, allocator);
            try push(s.value, worklist, live, allocator);
        },
        .load_raw => |s| try push(s.byte_offset, worklist, live, allocator),
        .store_raw => |s| {
            try push(s.byte_offset, worklist, live, allocator);
            try push(s.value, worklist, live, allocator);
        },
        .swizzle => |s| try push(s.src, worklist, live, allocator),
        .write_mask_merge => |m| {
            try push(m.dst, worklist, live, allocator);
            try push(m.src, worklist, live, allocator);
        },
        .extract => |e| try push(e.src, worklist, live, allocator),
        .movc => |m| {
            try push(m.cond, worklist, live, allocator);
            try push(m.true_val, worklist, live, allocator);
            try push(m.false_val, worklist, live, allocator);
        },
        .splat_f32_to_vec4,
        .vec3u_to_vec4f_bits,
        .bitcast_f32_to_u32,
        .bitcast_u32_to_f32,
        .bitcast_u32_to_i32,
        .bitcast_i32_to_u32,
        .bitcast_vec4f_to_vec4u,
        .bitcast_vec4f_to_vec4i,
        .bitcast_vec4u_to_vec4f,
        .bitcast_vec4i_to_vec4f,
        .bitcast_vec4u_to_vec4i,
        .bitcast_vec4i_to_vec4u,
        .ftoi,
        .ftou,
        .itof,
        .utof,
        .fneg,
        .fabs,
        .fsat,
        .fsqrt,
        .frsq,
        .fsin,
        .fcos,
        .flog2,
        .fexp2,
        .ffrc,
        .fround_ne,
        .fround_ni,
        .fround_pi,
        .fround_z,
        .ddx,
        .ddx_coarse,
        .ddx_fine,
        .ddy,
        .ddy_coarse,
        .ddy_fine,
        .bit_not,
        .ineg,
        .iabs,
        .test_nonzero,
        .test_zero,
        .f32tof16,
        .f16tof32,
        .countbits,
        .firstbit_hi,
        .firstbit_lo,
        .firstbit_shi,
        .bfrev,
        => |v| try push(v, worklist, live, allocator),
        .ubfe, .ibfe => |b| {
            try push(b.width, worklist, live, allocator);
            try push(b.offset, worklist, live, allocator);
            try push(b.src, worklist, live, allocator);
        },
        .bfi => |b| {
            try push(b.width, worklist, live, allocator);
            try push(b.offset, worklist, live, allocator);
            try push(b.insert, worklist, live, allocator);
            try push(b.base, worklist, live, allocator);
        },
        .fadd,
        .fmul,
        .fdiv,
        .fmin,
        .fmax,
        .dp2,
        .dp3,
        .dp4,
        .feq,
        .fne,
        .flt,
        .fge,
        .uadd,
        .umul,
        .iadd,
        .imul_lo,
        .smul_hi,
        .umul_lo,
        .umul_hi,
        .udiv,
        .umod,
        .ishl,
        .ishr,
        .ushr,
        .bit_and,
        .bit_or,
        .bit_xor,
        .ieq,
        .ine,
        .ilt,
        .ige,
        .ult,
        .uge,
        .imin,
        .imax,
        .umin,
        .umax,
        .uaddc_sum,
        .uaddc_carry,
        .usubb_diff,
        .usubb_borrow,
        => |b| {
            try push(b.lhs, worklist, live, allocator);
            try push(b.rhs, worklist, live, allocator);
        },
        .fmad => |m| {
            try push(m.a, worklist, live, allocator);
            try push(m.b, worklist, live, allocator);
            try push(m.c, worklist, live, allocator);
        },
    }
}

/// Runs constant folding followed by dead-code elimination on `ir`.
pub fn optimize(allocator: std.mem.Allocator, ir: *IrModule) !OptStats {
    var stats = OptStats{};

    // Pass 1: Constant folding across SSA values.
    for (ir.values.items) |*inst| {
        switch (inst.op) {
            .fadd => |b| {
                if (getConstVec4f(ir, b.lhs)) |lhs| {
                    if (getConstVec4f(ir, b.rhs)) |rhs| {
                        inst.op = .{ .const_vec4f = .{ lhs[0] + rhs[0], lhs[1] + rhs[1], lhs[2] + rhs[2], lhs[3] + rhs[3] } };
                        stats.folded_constants += 1;
                    }
                }
            },
            .fmul => |b| {
                if (getConstVec4f(ir, b.lhs)) |lhs| {
                    if (getConstVec4f(ir, b.rhs)) |rhs| {
                        inst.op = .{ .const_vec4f = .{ lhs[0] * rhs[0], lhs[1] * rhs[1], lhs[2] * rhs[2], lhs[3] * rhs[3] } };
                        stats.folded_constants += 1;
                    }
                }
            },
            .fmad => |m| {
                if (getConstVec4f(ir, m.a)) |a| {
                    if (getConstVec4f(ir, m.b)) |b| {
                        if (getConstVec4f(ir, m.c)) |c| {
                            inst.op = .{ .const_vec4f = .{
                                a[0] * b[0] + c[0],
                                a[1] * b[1] + c[1],
                                a[2] * b[2] + c[2],
                                a[3] * b[3] + c[3],
                            } };
                            stats.folded_constants += 1;
                        }
                    }
                }
            },
            .fmin => |b| {
                if (getConstVec4f(ir, b.lhs)) |lhs| {
                    if (getConstVec4f(ir, b.rhs)) |rhs| {
                        inst.op = .{ .const_vec4f = .{
                            @min(lhs[0], rhs[0]),
                            @min(lhs[1], rhs[1]),
                            @min(lhs[2], rhs[2]),
                            @min(lhs[3], rhs[3]),
                        } };
                        stats.folded_constants += 1;
                    }
                }
            },
            .fmax => |b| {
                if (getConstVec4f(ir, b.lhs)) |lhs| {
                    if (getConstVec4f(ir, b.rhs)) |rhs| {
                        inst.op = .{ .const_vec4f = .{
                            @max(lhs[0], rhs[0]),
                            @max(lhs[1], rhs[1]),
                            @max(lhs[2], rhs[2]),
                            @max(lhs[3], rhs[3]),
                        } };
                        stats.folded_constants += 1;
                    }
                }
            },
            .fneg => |v| {
                if (getConstVec4f(ir, v)) |c| {
                    inst.op = .{ .const_vec4f = .{ -c[0], -c[1], -c[2], -c[3] } };
                    stats.folded_constants += 1;
                }
            },
            .fabs => |v| {
                if (getConstVec4f(ir, v)) |c| {
                    inst.op = .{ .const_vec4f = .{ @abs(c[0]), @abs(c[1]), @abs(c[2]), @abs(c[3]) } };
                    stats.folded_constants += 1;
                }
            },
            .fsat => |v| {
                if (getConstVec4f(ir, v)) |c| {
                    inst.op = .{ .const_vec4f = .{
                        std.math.clamp(c[0], 0.0, 1.0),
                        std.math.clamp(c[1], 0.0, 1.0),
                        std.math.clamp(c[2], 0.0, 1.0),
                        std.math.clamp(c[3], 0.0, 1.0),
                    } };
                    stats.folded_constants += 1;
                }
            },
            .fsqrt => |v| {
                if (getConstVec4f(ir, v)) |c| {
                    if (c[0] >= 0 and c[1] >= 0 and c[2] >= 0 and c[3] >= 0) {
                        inst.op = .{ .const_vec4f = .{ @sqrt(c[0]), @sqrt(c[1]), @sqrt(c[2]), @sqrt(c[3]) } };
                        stats.folded_constants += 1;
                    }
                }
            },
            .frsq => |v| {
                if (getConstVec4f(ir, v)) |c| {
                    if (c[0] > 0 and c[1] > 0 and c[2] > 0 and c[3] > 0) {
                        inst.op = .{ .const_vec4f = .{
                            1.0 / @sqrt(c[0]),
                            1.0 / @sqrt(c[1]),
                            1.0 / @sqrt(c[2]),
                            1.0 / @sqrt(c[3]),
                        } };
                        stats.folded_constants += 1;
                    }
                }
            },
            .dp2 => |b| {
                if (getConstVec4f(ir, b.lhs)) |lhs| {
                    if (getConstVec4f(ir, b.rhs)) |rhs| {
                        inst.op = .{ .const_f32 = lhs[0] * rhs[0] + lhs[1] * rhs[1] };
                        stats.folded_constants += 1;
                    }
                }
            },
            .dp3 => |b| {
                if (getConstVec4f(ir, b.lhs)) |lhs| {
                    if (getConstVec4f(ir, b.rhs)) |rhs| {
                        inst.op = .{ .const_f32 = lhs[0] * rhs[0] + lhs[1] * rhs[1] + lhs[2] * rhs[2] };
                        stats.folded_constants += 1;
                    }
                }
            },
            .dp4 => |b| {
                if (getConstVec4f(ir, b.lhs)) |lhs| {
                    if (getConstVec4f(ir, b.rhs)) |rhs| {
                        inst.op = .{ .const_f32 = lhs[0] * rhs[0] + lhs[1] * rhs[1] + lhs[2] * rhs[2] + lhs[3] * rhs[3] };
                        stats.folded_constants += 1;
                    }
                }
            },
            .splat_f32_to_vec4 => |v| {
                if (getConstF32(ir, v)) |s| {
                    inst.op = .{ .const_vec4f = .{ s, s, s, s } };
                    stats.folded_constants += 1;
                }
            },
            .swizzle => |s| {
                if (s.out_count == 4) {
                    if (getConstVec4f(ir, s.src)) |c| {
                        inst.op = .{ .const_vec4f = .{
                            c[s.swizzle[0]],
                            c[s.swizzle[1]],
                            c[s.swizzle[2]],
                            c[s.swizzle[3]],
                        } };
                        stats.folded_constants += 1;
                    }
                }
            },
            .write_mask_merge => |m| {
                if (getConstVec4f(ir, m.dst)) |dst| {
                    if (getConstVec4f(ir, m.src)) |src| {
                        inst.op = .{ .const_vec4f = .{
                            if ((m.mask & 1) != 0) src[0] else dst[0],
                            if ((m.mask & 2) != 0) src[1] else dst[1],
                            if ((m.mask & 4) != 0) src[2] else dst[2],
                            if ((m.mask & 8) != 0) src[3] else dst[3],
                        } };
                        stats.folded_constants += 1;
                    }
                }
            },
            .extract => |e| {
                if (getConstVec4f(ir, e.src)) |c| {
                    inst.op = .{ .const_f32 = c[e.index] };
                    stats.folded_constants += 1;
                }
            },
            .test_nonzero => |v| {
                if (getConstF32(ir, v)) |f| {
                    const bits: u32 = @bitCast(f);
                    inst.op = .{ .const_bool = bits != 0 };
                    stats.folded_constants += 1;
                }
            },
            .test_zero => |v| {
                if (getConstF32(ir, v)) |f| {
                    const bits: u32 = @bitCast(f);
                    inst.op = .{ .const_bool = bits == 0 };
                    stats.folded_constants += 1;
                }
            },
            else => {},
        }
    }

    // Pass 2: Dead-code elimination (backwards reachability from roots).
    const live = try allocator.alloc(bool, ir.values.items.len);
    defer allocator.free(live);
    @memset(live, false);

    var worklist: std.ArrayList(ValueId) = .empty;
    defer worklist.deinit(allocator);

    for (ir.blocks.items) |blk| {
        for (blk.insts.items) |id| {
            if (isSideEffecting(ir.values.items[id].op)) {
                if (!live[id]) {
                    live[id] = true;
                    try worklist.append(allocator, id);
                }
            }
        }
        switch (blk.terminator) {
            .cond_branch => |cb| {
                if (cb.cond < live.len and !live[cb.cond]) {
                    live[cb.cond] = true;
                    try worklist.append(allocator, cb.cond);
                }
            },
            .switch_branch => |sb| {
                if (sb.selector < live.len and !live[sb.selector]) {
                    live[sb.selector] = true;
                    try worklist.append(allocator, sb.selector);
                }
            },
            else => {},
        }
    }

    while (worklist.pop()) |id| {
        try markValueRefs(ir.values.items[id].op, &worklist, live, allocator);
    }

    for (ir.blocks.items) |*blk| {
        var write_idx: usize = 0;
        for (blk.insts.items) |id| {
            if (live[id]) {
                blk.insts.items[write_idx] = id;
                write_idx += 1;
            } else {
                ir.values.items[id].op = .dead;
                stats.eliminated_insts += 1;
            }
        }
        blk.insts.items.len = write_idx;
    }

    return stats;
}

// ============================================================================
// Unit Tests
// ============================================================================

test "IR lowering, constant folding, and dead-code elimination" {
    const allocator = std.testing.allocator;
    var words: std.ArrayList(u32) = .empty;
    defer words.deinit(allocator);

    // dcl_temps 2
    try words.append(allocator, dxbc.encodeOpcodeToken(.dcl_temps, 2, 0));
    try words.append(allocator, 2);

    // Dead computation in r1: mul r1, l(2,2,2,2), l(3,3,3,3)
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, 1, 0xF);
        try dxbc.appendImm4f(&words, allocator, .{ 2, 2, 2, 2 });
        try dxbc.appendImm4f(&words, allocator, .{ 3, 3, 3, 3 });
        words.items[s] = dxbc.encodeOpcodeToken(.mul, @intCast(words.items.len - s), 0);
    }

    // Folded constant in r0: add r0, l(1,2,3,4), l(0.5,0.5,0.5,0.5)
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, 0, 0xF);
        try dxbc.appendImm4f(&words, allocator, .{ 1, 2, 3, 4 });
        try dxbc.appendImm4f(&words, allocator, .{ 0.5, 0.5, 0.5, 0.5 });
        words.items[s] = dxbc.encodeOpcodeToken(.add, @intCast(words.items.len - s), 0);
    }

    // mov o0, r0
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .output, 0, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .temp, 0, dxbc.SWIZZLE_XYZW, false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(words.items.len - s), 0);
    }

    // ret
    try words.append(allocator, dxbc.encodeOpcodeToken(.ret, 1, 0));

    const bin = try dxbc.buildTestDxbc(
        allocator,
        .pixel,
        5,
        0,
        &.{},
        &.{.{ .semantic_name = "SV_Target", .system_value_type = .target, .register = 0 }},
        words.items,
    );
    defer allocator.free(bin);

    var mod = try dxbc.decodeModule(allocator, bin);
    defer mod.deinit(allocator);

    var ir_mod = try lowerDxbcToIr(allocator, &mod);
    defer ir_mod.deinit(allocator);

    const stats = try optimize(allocator, &ir_mod);
    try std.testing.expect(stats.folded_constants >= 2);
    try std.testing.expect(stats.eliminated_insts >= 4);

    // Remaining live instructions in entry block should just be the folded const_vec4f + store_output!
    try std.testing.expectEqual(@as(usize, 2), ir_mod.blocks.items[0].insts.items.len);
    const val_id = ir_mod.blocks.items[0].insts.items[0];
    switch (ir_mod.values.items[val_id].op) {
        .const_vec4f => |v| {
            try std.testing.expectEqual(@as(f32, 1.5), v[0]);
            try std.testing.expectEqual(@as(f32, 2.5), v[1]);
            try std.testing.expectEqual(@as(f32, 3.5), v[2]);
            try std.testing.expectEqual(@as(f32, 4.5), v[3]);
        },
        else => return error.TestUnexpectedResult,
    }
}

test "IR lowering applies resource operand swizzle on sample_b" {
    const allocator = std.testing.allocator;
    var words: std.ArrayList(u32) = .empty;
    defer words.deinit(allocator);

    // dcl_temps 1
    try words.append(allocator, dxbc.encodeOpcodeToken(.dcl_temps, 2, 0));
    try words.append(allocator, 1);

    // dcl_resource_texture2d t0
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try words.append(allocator, dxbc.encodeOperandToken(.resource, .zero, .mask, 0, 1, false));
        try words.append(allocator, 0);
        try words.append(allocator, 0x5555); // float4 return type
        words.items[s] = dxbc.encodeOpcodeToken(.dcl_resource, @intCast(words.items.len - s), @intFromEnum(dxbc.ResourceDim.texture2d));
    }
    // dcl_sampler s0
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try words.append(allocator, dxbc.encodeOperandToken(.sampler, .zero, .mask, 0, 1, false));
        try words.append(allocator, 0);
        words.items[s] = dxbc.encodeOpcodeToken(.dcl_sampler, @intCast(words.items.len - s), 0);
    }

    // sample_b r0.xyzw, l(0.5,0.5,0,0), t0.yzxw, s0, l(0.0)
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, 0, 0xF);
        try dxbc.appendImm4f(&words, allocator, .{ 0.5, 0.5, 0.0, 0.0 });
        try dxbc.appendSrcReg(&words, allocator, .resource, 0, dxbc.packSwizzle(1, 2, 0, 3), false, false);
        try words.append(allocator, dxbc.encodeOperandToken(.sampler, .zero, .mask, 0, 1, false));
        try words.append(allocator, 0);
        try dxbc.appendImm4f(&words, allocator, .{ 0.0, 0.0, 0.0, 0.0 });
        words.items[s] = dxbc.encodeOpcodeToken(.sample_b, @intCast(words.items.len - s), 0);
    }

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
        &.{},
        &.{.{ .semantic_name = "SV_Target", .system_value_type = .target, .register = 0 }},
        words.items,
    );
    defer allocator.free(bin);

    var mod = try dxbc.decodeModule(allocator, bin);
    defer mod.deinit(allocator);

    var ir_mod = try lowerDxbcToIr(allocator, &mod);
    defer ir_mod.deinit(allocator);

    var saw_sample_bias = false;
    var saw_res_swizzle = false;
    for (ir_mod.blocks.items[0].insts.items) |vid| {
        switch (ir_mod.values.items[vid].op) {
            .sample_2d_bias => saw_sample_bias = true,
            .swizzle => |sw| {
                if (sw.out_count == 4 and sw.swizzle[0] == 1 and sw.swizzle[1] == 2 and sw.swizzle[2] == 0 and sw.swizzle[3] == 3) {
                    saw_res_swizzle = true;
                }
            },
            else => {},
        }
    }
    try std.testing.expect(saw_sample_bias);
    try std.testing.expect(saw_res_swizzle);
}
