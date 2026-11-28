// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Typed SSA/CFG shader intermediate representation, DXBC lowering, and
// optimization passes (constant folding + dead-code elimination) built from scratch in Zig.

const std = @import("std");
const dxbc = @import("dxbc.zig");

pub const ValueId = u32;
pub const BlockId = u32;
pub const INVALID_VALUE: ValueId = std.math.maxInt(ValueId);

pub const ShaderStage = enum {
    vertex,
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
    pub const vec3u: Type = .{ .vector = .{ .elem = .u32, .count = 3 } };
    pub const vec4u: Type = .{ .vector = .{ .elem = .u32, .count = 4 } };
    pub const vec4i: Type = .{ .vector = .{ .elem = .i32, .count = 4 } };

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
};

pub const DescriptorKind = enum {
    uniform_buffer,
    sampled_image_2d,
    sampler,
    storage_buffer_ro,
    storage_buffer_rw,
};

/// Flat Vulkan descriptor set 0 binding layout bases:
/// - b# (cbuffers):          0 .. 15
/// - t# (SRVs / textures):  16 .. 143
/// - s# (samplers):        144 .. 159
/// - u# (UAVs):            160 .. 223
pub const BindingBase = struct {
    pub const cbuffer: u32 = 0;
    pub const srv: u32 = 16;
    pub const sampler: u32 = 144;
    pub const uav: u32 = 160;
};

pub const DescriptorBinding = struct {
    kind: DescriptorKind,
    d3d_slot: u32,
    set: u32 = 0,
    binding: u32,
    cbuffer_vec4_count: u32 = 0,
    stride_bytes: u32 = 4,
};

pub const BinaryOp = struct { lhs: ValueId, rhs: ValueId };

pub const IrOp = union(enum) {
    dead,
    const_f32: f32,
    const_u32: u32,
    const_i32: i32,
    const_bool: bool,
    const_vec4f: [4]f32,
    const_vec4u: [4]u32,

    load_input: struct { io_index: u32 },
    store_output: struct { io_index: u32, value: ValueId },
    load_temp: struct { temp_reg: u32 },
    store_temp: struct { temp_reg: u32, value: ValueId },

    load_cbuffer: struct { binding_index: u32, vec4_index: u32 },
    sample_2d: struct { texture_binding: u32, sampler_binding: u32, coord: ValueId },
    load_structured: struct { binding_index: u32, elem_index: ValueId, byte_offset: ValueId },
    store_structured: struct {
        binding_index: u32,
        elem_index: ValueId,
        byte_offset: ValueId,
        value: ValueId,
        write_mask: u4,
    },

    swizzle: struct { src: ValueId, swizzle: [4]u2, out_count: u8 },
    write_mask_merge: struct { dst: ValueId, src: ValueId, mask: u4 },
    extract: struct { src: ValueId, index: u8 },
    splat_f32_to_vec4: ValueId,
    vec3u_to_vec4f_bits: ValueId,
    bitcast_f32_to_u32: ValueId,
    bitcast_u32_to_f32: ValueId,

    fadd: BinaryOp,
    fmul: BinaryOp,
    fmad: struct { a: ValueId, b: ValueId, c: ValueId },
    fmin: BinaryOp,
    fmax: BinaryOp,
    fneg: ValueId,
    fabs: ValueId,
    fsat: ValueId,
    fsqrt: ValueId,
    frsq: ValueId,
    dp2: BinaryOp,
    dp3: BinaryOp,
    dp4: BinaryOp,

    uadd: BinaryOp,
    umul: BinaryOp,
    test_nonzero: ValueId, // scalar f32 or u32 -> bool (bitcast u32 != 0)
    test_zero: ValueId, // scalar f32 or u32 -> bool (bitcast u32 == 0)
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
};

pub const BasicBlock = struct {
    id: BlockId,
    insts: std.ArrayList(ValueId) = .empty,
    merge: MergeHint = .none,
    terminator: Terminator = .none,

    pub fn deinit(self: *BasicBlock, allocator: std.mem.Allocator) void {
        self.insts.deinit(allocator);
    }
};

pub const IrModule = struct {
    stage: ShaderStage,
    workgroup_size: [3]u32 = .{ 1, 1, 1 },
    temp_count: u32 = 0,
    uses_temp_slots: bool = false,
    io_vars: std.ArrayList(IoVar) = .empty,
    bindings: std.ArrayList(DescriptorBinding) = .empty,
    values: std.ArrayList(IrInst) = .empty,
    blocks: std.ArrayList(BasicBlock) = .empty,

    pub fn deinit(self: *IrModule, allocator: std.mem.Allocator) void {
        self.io_vars.deinit(allocator);
        self.bindings.deinit(allocator);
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
    return switch (pt) {
        .vertex => .vertex,
        .pixel => .fragment,
        .compute => .compute,
        else => error.UnsupportedStage,
    };
}

fn mapBuiltin(stage: ShaderStage, dir: IoDirection, sv: dxbc.SystemValueType, sem: []const u8) Builtin {
    switch (sv) {
        .position => return if (stage == .fragment and dir == .input) .frag_coord else .position,
        .target => return .frag_color,
        .depth => return .frag_depth,
        .is_front_face => return .front_facing,
        .vertex_id => return .vertex_id,
        .instance_id => return .instance_id,
        else => {},
    }
    if (std.ascii.eqlIgnoreCase(sem, "SV_Position")) {
        return if (stage == .fragment and dir == .input) .frag_coord else .position;
    }
    if (std.ascii.eqlIgnoreCase(sem, "SV_Target")) return .frag_color;
    if (std.ascii.eqlIgnoreCase(sem, "SV_Depth")) return .frag_depth;
    if (std.ascii.eqlIgnoreCase(sem, "SV_IsFrontFace")) return .front_facing;
    if (std.ascii.eqlIgnoreCase(sem, "SV_VertexID")) return .vertex_id;
    if (std.ascii.eqlIgnoreCase(sem, "SV_InstanceID")) return .instance_id;
    return .none;
}

fn mapIoType(comp: dxbc.RegisterComponentType, builtin: Builtin) Type {
    return switch (builtin) {
        .vertex_id, .instance_id => Type.u32_ty,
        .front_facing => Type.bool_ty,
        .frag_depth => Type.f32_ty,
        .global_invocation_id => Type.vec3u,
        else => switch (comp) {
            .uint32 => Type.vec4u,
            .sint32 => Type.vec4i,
            else => Type.vec4f,
        },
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
    cf_stack: std.ArrayList(CfFrame) = .empty,
    thread_id_io: ?u32 = null,

    fn deinit(self: *LowerCtx) void {
        self.ssa_regs.deinit(self.allocator);
        self.reg_dirty.deinit(self.allocator);
        self.out_regs.deinit(self.allocator);
        self.cf_stack.deinit(self.allocator);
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
                if (stride_bytes > b.stride_bytes) b.stride_bytes = stride_bytes;
                return @intCast(idx);
            }
        }
        const binding_num: u32 = switch (kind) {
            .uniform_buffer => BindingBase.cbuffer + slot,
            .sampled_image_2d, .storage_buffer_ro => BindingBase.srv + slot,
            .sampler => BindingBase.sampler + slot,
            .storage_buffer_rw => BindingBase.uav + slot,
        };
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

    fn readSourceVec4(self: *LowerCtx, op: dxbc.Operand) LowerError!ValueId {
        var base: ValueId = switch (op.operand_type) {
            .temp => try self.readTemp(op.indices[0]),
            .input => blk: {
                const io_idx = try self.findOrCreateIo(.input, op.indices[0]);
                const io_ty = self.ir.io_vars.items[io_idx].ty;
                break :blk try self.ir.emit(self.allocator, self.cur_block, io_ty, .{
                    .load_input = .{ .io_index = io_idx },
                });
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
            .constant_buffer => blk: {
                const slot = op.indices[0];
                const vec4_idx = op.indices[1];
                const b_idx = try self.findOrCreateBinding(.uniform_buffer, slot, vec4_idx + 1, 16);
                break :blk try self.ir.emit(self.allocator, self.cur_block, Type.vec4f, .{
                    .load_cbuffer = .{ .binding_index = b_idx, .vec4_index = vec4_idx },
                });
            },
            .immediate32 => try self.ir.emit(self.allocator, self.cur_block, Type.vec4f, .{
                .const_vec4f = .{
                    op.immFloat(0),
                    op.immFloat(1),
                    op.immFloat(2),
                    op.immFloat(3),
                },
            }),
            else => return error.UnsupportedOperand,
        };

        // Apply swizzle if non-identity.
        if (!(op.swizzle[0] == 0 and op.swizzle[1] == 1 and op.swizzle[2] == 2 and op.swizzle[3] == 3)) {
            base = try self.ir.emit(self.allocator, self.cur_block, Type.vec4f, .{
                .swizzle = .{ .src = base, .swizzle = op.swizzle, .out_count = 4 },
            });
        }

        // Apply source modifiers (`abs` is applied before `neg` in D3D SM 4/5).
        if (op.abs) {
            base = try self.ir.emit(self.allocator, self.cur_block, Type.vec4f, .{ .fabs = base });
        }
        if (op.neg) {
            base = try self.ir.emit(self.allocator, self.cur_block, Type.vec4f, .{ .fneg = base });
        }
        return base;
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
        const v4 = try self.readSourceVec4(op);
        const f = try self.ir.emit(self.allocator, self.cur_block, Type.f32_ty, .{
            .extract = .{ .src = v4, .index = 0 },
        });
        return self.ir.emit(self.allocator, self.cur_block, Type.u32_ty, .{
            .bitcast_f32_to_u32 = f,
        });
    }

    fn writeDest(self: *LowerCtx, dst: dxbc.Operand, value_in: ValueId, saturate: bool) LowerError!void {
        var val = value_in;
        if (saturate) {
            val = try self.ir.emit(self.allocator, self.cur_block, Type.vec4f, .{ .fsat = val });
        }

        switch (dst.operand_type) {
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
                const io_idx = try self.findOrCreateIo(.output, reg);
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
                    val = try self.ir.emit(self.allocator, self.cur_block, Type.vec4f, .{
                        .write_mask_merge = .{ .dst = prev, .src = val, .mask = dst.write_mask },
                    });
                }
                self.out_regs.items[io_idx] = val;
                _ = try self.ir.emit(self.allocator, self.cur_block, Type.void_ty, .{
                    .store_output = .{ .io_index = io_idx, .value = val },
                });
            },
            .null_reg => {},
            else => return error.UnsupportedOperand,
        }
    }

    fn findEnclosingLoop(self: *const LowerCtx) ?struct { continue_block: BlockId, merge_block: BlockId } {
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
        return null;
    }
};

/// Lowers a decoded DXBC module into a typed SSA/CFG `IrModule`.
pub fn lowerDxbcToIr(allocator: std.mem.Allocator, mod: *const dxbc.DxbcModule) LowerError!IrModule {
    const stage = try mapStage(mod.version.program_type);
    var ir = IrModule{ .stage = stage };
    errdefer ir.deinit(allocator);

    // Pre-register signature inputs and outputs.
    var next_in_loc: u32 = 0;
    for (mod.inputs) |el| {
        const builtin = mapBuiltin(stage, .input, el.system_value_type, el.semantic_name);
        const loc = if (builtin == .none) blk: {
            const l = next_in_loc;
            next_in_loc += 1;
            break :blk l;
        } else 0;
        try ir.io_vars.append(allocator, .{
            .register = el.register,
            .direction = .input,
            .location = loc,
            .builtin = builtin,
            .ty = mapIoType(el.component_type, builtin),
            .semantic_name = el.semantic_name,
            .semantic_index = el.semantic_index,
        });
    }

    var next_out_loc: u32 = 0;
    for (mod.outputs) |el| {
        const builtin = mapBuiltin(stage, .output, el.system_value_type, el.semantic_name);
        const loc = if (builtin == .none or builtin == .frag_color) blk: {
            const l = if (builtin == .frag_color) el.semantic_index else next_out_loc;
            next_out_loc += 1;
            break :blk l;
        } else 0;
        try ir.io_vars.append(allocator, .{
            .register = el.register,
            .direction = .output,
            .location = loc,
            .builtin = builtin,
            .ty = mapIoType(el.component_type, builtin),
            .semantic_name = el.semantic_name,
            .semantic_index = el.semantic_index,
        });
    }

    const entry = try ir.addBlock(allocator);
    var ctx = LowerCtx{
        .allocator = allocator,
        .ir = &ir,
        .cur_block = entry,
    };
    defer ctx.deinit();

    // Detect if control flow exists so temps stay consistent across blocks.
    for (mod.instructions) |inst| {
        switch (inst.opcode) {
            .if_op, .loop => {
                ctx.has_control_flow = true;
                ir.uses_temp_slots = true;
                break;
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
                        try ctx.flushDirtyTemps();
                        if (!ctx.block_terminated) {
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
                        try ctx.flushDirtyTemps();
                        if (!ctx.block_terminated) {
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
                        try ctx.flushDirtyTemps();
                        if (!ctx.block_terminated) {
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
            else => {},
        }

        // Declarations can occur at top of shader; ignore dead code after unconditional terminator.
        switch (inst.opcode) {
            .dcl_global_flags, .dcl_input, .dcl_input_sgv, .dcl_input_siv, .dcl_input_ps, .dcl_input_ps_sgv, .dcl_input_ps_siv, .dcl_output, .dcl_output_sgv, .dcl_output_siv => {
                if (inst.operand_count >= 1 and inst.operands[0].operand_type == .input_thread_id) {
                    _ = try ctx.ensureThreadIdIo();
                }
                continue;
            },
            .dcl_temps => {
                try ctx.ensureTempCount(inst.temp_count);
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
                    .structured_buffer, .raw_buffer, .buffer => .storage_buffer_ro,
                    else => .sampled_image_2d,
                };
                _ = try ctx.findOrCreateBinding(kind, slot, 0, 4);
                continue;
            },
            .dcl_resource_structured => {
                const slot = inst.operands[0].indices[0];
                _ = try ctx.findOrCreateBinding(.storage_buffer_ro, slot, 0, inst.structured_stride);
                continue;
            },
            .dcl_uav_structured, .dcl_uav_raw, .dcl_uav_typed => {
                const slot = inst.operands[0].indices[0];
                _ = try ctx.findOrCreateBinding(.storage_buffer_rw, slot, 0, inst.structured_stride);
                continue;
            },
            .dcl_sampler => {
                const slot = inst.operands[0].indices[0];
                _ = try ctx.findOrCreateBinding(.sampler, slot, 0, 0);
                continue;
            },
            else => {},
        }

        if (ctx.block_terminated) continue;

        switch (inst.opcode) {
            .mov => {
                const src = try ctx.readSourceVec4(inst.operands[1]);
                try ctx.writeDest(inst.operands[0], src, inst.saturate);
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
            .sample => {
                // sample dst, srcAddress, srcResource(t#), srcSampler(s#)
                const addr = try ctx.readSourceVec4(inst.operands[1]);
                const coord = try ir.emit(allocator, ctx.cur_block, Type.vec2f, .{
                    .swizzle = .{ .src = addr, .swizzle = .{ 0, 1, 0, 0 }, .out_count = 2 },
                });
                const tex_slot = inst.operands[2].indices[0];
                const samp_slot = inst.operands[3].indices[0];
                const tex_b = try ctx.findOrCreateBinding(.sampled_image_2d, tex_slot, 0, 0);
                const samp_b = try ctx.findOrCreateBinding(.sampler, samp_slot, 0, 0);
                const sampled = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{
                    .sample_2d = .{
                        .texture_binding = tex_b,
                        .sampler_binding = samp_b,
                        .coord = coord,
                    },
                });
                try ctx.writeDest(inst.operands[0], sampled, inst.saturate);
            },
            .ld_structured => {
                // ld_structured dst, srcAddress(elem_idx), srcByteOffset, srcSRV(t#)
                const elem_idx = try ctx.readSourceScalarU32(inst.operands[1]);
                const byte_off = try ctx.readSourceScalarU32(inst.operands[2]);
                const srv_slot = inst.operands[3].indices[0];
                const b_idx = try ctx.findOrCreateBinding(.storage_buffer_ro, srv_slot, 0, 16);
                const loaded = try ir.emit(allocator, ctx.cur_block, Type.vec4f, .{
                    .load_structured = .{
                        .binding_index = b_idx,
                        .elem_index = elem_idx,
                        .byte_offset = byte_off,
                    },
                });
                try ctx.writeDest(inst.operands[0], loaded, inst.saturate);
            },
            .store_structured => {
                // store_structured dstUAV(u#), dstAddress(elem_idx), dstByteOffset, srcValue
                const uav_slot = inst.operands[0].indices[0];
                const b_idx = try ctx.findOrCreateBinding(.storage_buffer_rw, uav_slot, 0, 16);
                const elem_idx = try ctx.readSourceScalarU32(inst.operands[1]);
                const byte_off = try ctx.readSourceScalarU32(inst.operands[2]);
                const val = try ctx.readSourceVec4(inst.operands[3]);
                _ = try ir.emit(allocator, ctx.cur_block, Type.void_ty, .{
                    .store_structured = .{
                        .binding_index = b_idx,
                        .elem_index = elem_idx,
                        .byte_offset = byte_off,
                        .value = val,
                        .write_mask = inst.operands[0].write_mask,
                    },
                });
            },
            .if_op => {
                const cond_vec = try ctx.readSourceVec4(inst.operands[0]);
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
            .break_op => {
                const loop = ctx.findEnclosingLoop() orelse return error.UnbalancedControlFlow;
                try ctx.flushDirtyTemps();
                ir.blocks.items[ctx.cur_block].terminator = .{ .branch = loop.merge_block };
                ctx.block_terminated = true;
            },
            .breakc => {
                const loop = ctx.findEnclosingLoop() orelse return error.UnbalancedControlFlow;
                const cond_vec = try ctx.readSourceVec4(inst.operands[0]);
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
                        .true_block = loop.merge_block,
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
            },
            else => return error.UnsupportedOpcode,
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
        .store_output, .store_temp, .store_structured => true,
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
        .store_output => |s| try push(s.value, worklist, live, allocator),
        .store_temp => |s| try push(s.value, worklist, live, allocator),
        .sample_2d => |s| try push(s.coord, worklist, live, allocator),
        .load_structured => |s| {
            try push(s.elem_index, worklist, live, allocator);
            try push(s.byte_offset, worklist, live, allocator);
        },
        .store_structured => |s| {
            try push(s.elem_index, worklist, live, allocator);
            try push(s.byte_offset, worklist, live, allocator);
            try push(s.value, worklist, live, allocator);
        },
        .swizzle => |s| try push(s.src, worklist, live, allocator),
        .write_mask_merge => |m| {
            try push(m.dst, worklist, live, allocator);
            try push(m.src, worklist, live, allocator);
        },
        .extract => |e| try push(e.src, worklist, live, allocator),
        .splat_f32_to_vec4,
        .vec3u_to_vec4f_bits,
        .bitcast_f32_to_u32,
        .bitcast_u32_to_f32,
        .fneg,
        .fabs,
        .fsat,
        .fsqrt,
        .frsq,
        .test_nonzero,
        .test_zero,
        => |v| try push(v, worklist, live, allocator),
        .fadd, .fmul, .fmin, .fmax, .dp2, .dp3, .dp4, .uadd, .umul => |b| {
            try push(b.lhs, worklist, live, allocator);
            try push(b.rhs, worklist, live, allocator);
        },
        .fmad => |m| {
            try push(m.a, worklist, live, allocator);
            try push(m.b, worklist, live, allocator);
            try push(m.c, worklist, live, allocator);
        },
        else => {},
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
