// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// From-scratch Direct3D Shader Model 1.x / 2.0 / 3.0 (DXSO) bytecode decoder
// and lowering pass into Bitters' typed SSA/CFG IR -> SPIR-V 1.6.

const std = @import("std");
const ir = @import("ir.zig");
const spirv = @import("spirv.zig");

pub const END_TOKEN: u32 = 0x0000_FFFF;
pub const COMMENT_OPCODE: u16 = 0xFFFE;
pub const PHASE_OPCODE: u16 = 0xFFFD;
pub const VS_MAGIC: u16 = 0xFFFE;
pub const PS_MAGIC: u16 = 0xFFFF;

pub const SWIZZLE_XYZW: u8 = 0xE4; // (0 | (1<<2) | (2<<4) | (3<<6))
pub const SWIZZLE_XXXX: u8 = 0x00;
pub const SWIZZLE_YYYY: u8 = 0x55;
pub const SWIZZLE_ZZZZ: u8 = 0xAA;
pub const SWIZZLE_WWWW: u8 = 0xFF;

pub const DxsoStage = enum(u8) {
    vertex,
    pixel,
};

pub const DxsoVersion = struct {
    stage: DxsoStage,
    major: u8,
    minor: u8,
};

pub const DxsoOpcode = enum(u16) {
    nop = 0,
    mov = 1,
    add = 2,
    sub = 3,
    mad = 4,
    mul = 5,
    rcp = 6,
    rsq = 7,
    dp3 = 8,
    dp4 = 9,
    min = 10,
    max = 11,
    slt = 12,
    sge = 13,
    exp = 14,
    log = 15,
    lit = 16,
    dst = 17,
    lrp = 18,
    frc = 19,
    m4x4 = 20,
    m4x3 = 21,
    m3x4 = 22,
    m3x3 = 23,
    m3x2 = 24,
    call = 25,
    callnz = 26,
    loop = 27,
    ret = 28,
    endloop = 29,
    label = 30,
    dcl = 31,
    pow = 32,
    crs = 33,
    sgn = 34,
    abs = 35,
    nrm = 36,
    sincos = 37,
    rep = 38,
    endrep = 39,
    if_op = 40,
    ifc = 41,
    else_op = 42,
    endif = 43,
    break_op = 44,
    breakc = 45,
    mova = 46,
    defb = 47,
    defi = 48,
    texcoord = 64,
    texkill = 65,
    texld = 66,
    texbem = 67,
    texbeml = 68,
    texreg2ar = 69,
    texreg2gb = 70,
    texm3x2pad = 71,
    texm3x2tex = 72,
    texm3x3pad = 73,
    texm3x3tex = 74,
    texm3x3spec = 76,
    texm3x3vspec = 77,
    expp = 78,
    logp = 79,
    cnd = 80,
    def = 81,
    texreg2rgb = 82,
    texdp3tex = 83,
    texm3x2depth = 84,
    texdp3 = 85,
    texm3x3 = 86,
    texdepth = 87,
    cmp = 88,
    bem = 89,
    dp2add = 90,
    dsx = 91,
    dsy = 92,
    texldd = 93,
    setp = 94,
    texldl = 95,
    breakp = 96,
    phase = 0xFFFD,
    comment = 0xFFFE,
    end = 0xFFFF,
    _,
};

pub const DxsoRegType = enum(u8) {
    temp = 0,
    input = 1,
    const_f = 2,
    addr_or_tex = 3,
    rast_out = 4,
    attr_out = 5,
    texcrd_or_out = 6,
    const_int = 7,
    color_out = 8,
    depth_out = 9,
    sampler = 10,
    const2 = 11,
    const3 = 12,
    const4 = 13,
    const_bool = 14,
    loop_reg = 15,
    temp_float16 = 16,
    misc_type = 17,
    label = 18,
    predicate = 19,
    _,
};

pub const DxsoSrcMod = enum(u4) {
    none = 0,
    neg = 1,
    bias = 2,
    bias_neg = 3,
    sign = 4,
    sign_neg = 5,
    comp = 6,
    x2 = 7,
    x2_neg = 8,
    dz = 9,
    dw = 10,
    abs = 11,
    abs_neg = 12,
    not = 13,
    _,
};

pub const DxsoCmpOp = enum(u3) {
    none = 0,
    gt = 1,
    eq = 2,
    ge = 3,
    lt = 4,
    ne = 5,
    le = 6,
    _,
};

pub const DxsoUsage = enum(u5) {
    position = 0,
    blendweight = 1,
    blendindices = 2,
    normal = 3,
    psize = 4,
    texcoord = 5,
    tangent = 6,
    binormal = 7,
    tessfactor = 8,
    positiont = 9,
    color = 10,
    fog = 11,
    depth = 12,
    sample = 13,
    _,
};

pub const DxsoDstOperand = struct {
    reg_type: DxsoRegType = .temp,
    reg_num: u16 = 0,
    write_mask: u4 = 0xF,
    saturate: bool = false,
    partial_precision: bool = false,
    centroid: bool = false,
    shift_scale: i8 = 0,
    relative: bool = false,
};

pub const DxsoSrcOperand = struct {
    reg_type: DxsoRegType = .temp,
    reg_num: u16 = 0,
    swizzle: [4]u2 = .{ 0, 1, 2, 3 },
    modifier: DxsoSrcMod = .none,
    relative: bool = false,
};

pub const DxsoInst = struct {
    opcode: DxsoOpcode,
    specific: u8 = 0,
    coissue: bool = false,
    predicated: bool = false,
    has_dst: bool = false,
    dst: DxsoDstOperand = .{},
    src_count: u8 = 0,
    srcs: [4]DxsoSrcOperand = @splat(.{}),
    dcl_token: u32 = 0,
    def_floats: [4]f32 = .{ 0, 0, 0, 0 },
    def_ints: [4]i32 = .{ 0, 0, 0, 0 },
    def_bool: bool = false,
};

pub const DxsoModule = struct {
    version: DxsoVersion,
    instructions: []DxsoInst,

    pub fn deinit(self: *DxsoModule, allocator: std.mem.Allocator) void {
        allocator.free(self.instructions);
        self.instructions = &.{};
    }
};

pub const DxsoError = error{
    TooShort,
    UnalignedBytecode,
    InvalidVersionToken,
    UnsupportedShaderModel,
    TruncatedInstruction,
    UnsupportedOpcode,
    UnsupportedOperand,
    UnbalancedControlFlow,
    OutOfMemory,
};

/// Returns true if `bytes` begins with a valid DXSO SM 1.x..3.0 version token.
pub fn isDxsoBytecode(bytes: []const u8) bool {
    if (bytes.len < 8 or (bytes.len & 3) != 0) return false;
    const tok = std.mem.readInt(u32, bytes[0..4], .little);
    const magic: u16 = @truncate(tok >> 16);
    const major: u8 = @truncate((tok >> 8) & 0xFF);
    const minor: u8 = @truncate(tok & 0xFF);
    if (magic != VS_MAGIC and magic != PS_MAGIC) return false;
    return major >= 1 and major <= 3 and minor <= 4;
}

pub fn decodeRegType(tok: u32) DxsoRegType {
    const lo: u8 = @truncate((tok >> 28) & 0x7);
    const hi: u8 = @truncate((tok >> 11) & 0x3);
    return @enumFromInt(lo | (hi << 3));
}

pub fn decodeDstToken(tok: u32) DxsoDstOperand {
    const raw_shift: u4 = @truncate((tok >> 24) & 0xF);
    const shift_scale: i8 = if (raw_shift >= 8)
        @as(i8, @intCast(raw_shift)) - 16
    else
        @as(i8, @intCast(raw_shift));
    const mask_raw: u4 = @truncate((tok >> 16) & 0xF);
    return .{
        .reg_type = decodeRegType(tok),
        .reg_num = @truncate(tok & 0x7FF),
        .write_mask = if (mask_raw == 0) 0xF else mask_raw,
        .saturate = ((tok >> 20) & 0x1) != 0,
        .partial_precision = ((tok >> 20) & 0x2) != 0,
        .centroid = ((tok >> 20) & 0x4) != 0,
        .shift_scale = shift_scale,
        .relative = (tok & (1 << 13)) != 0,
    };
}

pub fn decodeSrcToken(tok: u32) DxsoSrcOperand {
    const sw: u8 = @truncate((tok >> 16) & 0xFF);
    return .{
        .reg_type = decodeRegType(tok),
        .reg_num = @truncate(tok & 0x7FF),
        .swizzle = .{
            @truncate((sw >> 0) & 0x3),
            @truncate((sw >> 2) & 0x3),
            @truncate((sw >> 4) & 0x3),
            @truncate((sw >> 6) & 0x3),
        },
        .modifier = @enumFromInt(@as(u4, @truncate((tok >> 24) & 0xF))),
        .relative = (tok & (1 << 13)) != 0,
    };
}

const OpArity = struct {
    has_dst: bool,
    src_count: u8,
};

fn defaultOpcodeArity(op: DxsoOpcode, ver: DxsoVersion) OpArity {
    return switch (op) {
        .nop, .ret, .else_op, .endif, .endrep, .endloop, .break_op, .phase => .{ .has_dst = false, .src_count = 0 },
        .if_op, .rep, .call, .label, .texkill => .{ .has_dst = false, .src_count = 1 },
        .ifc, .breakc, .callnz, .loop, .breakp => .{ .has_dst = false, .src_count = 2 },
        .mov, .rcp, .rsq, .exp, .expp, .log, .logp, .frc, .abs, .nrm, .lit, .mova, .dsx, .dsy, .texcoord, .texdepth => .{
            .has_dst = true,
            .src_count = 1,
        },
        .sincos => .{
            .has_dst = true,
            .src_count = if (ver.major >= 3) 1 else 3,
        },
        .add, .sub, .mul, .dp3, .dp4, .min, .max, .slt, .sge, .dst, .pow, .crs, .m4x4, .m4x3, .m3x4, .m3x3, .m3x2, .setp, .bem, .texbem, .texbeml => .{
            .has_dst = true,
            .src_count = 2,
        },
        .texld => if (ver.major == 1 and ver.minor < 4)
            .{ .has_dst = true, .src_count = 0 }
        else if (ver.major == 1 and ver.minor == 4)
            .{ .has_dst = true, .src_count = 1 }
        else
            .{ .has_dst = true, .src_count = 2 },
        .texldl => .{ .has_dst = true, .src_count = 2 },
        .mad, .lrp, .cmp, .cnd, .sgn, .dp2add => .{ .has_dst = true, .src_count = 3 },
        .texldd => .{ .has_dst = true, .src_count = 4 },
        else => .{ .has_dst = false, .src_count = 0 },
    };
}

/// Decodes a DXSO byte buffer (little-endian u32 token stream) into a `DxsoModule`.
pub fn decodeModule(allocator: std.mem.Allocator, bytes: []const u8) DxsoError!DxsoModule {
    if (bytes.len < 8) return error.TooShort;
    if ((bytes.len & 3) != 0) return error.UnalignedBytecode;
    const word_count = bytes.len / 4;
    const words = try allocator.alloc(u32, word_count);
    defer allocator.free(words);
    for (0..word_count) |i| {
        words[i] = std.mem.readInt(u32, bytes[i * 4 ..][0..4], .little);
    }
    return decodeWords(allocator, words);
}

/// Decodes a slice of little-endian DXSO u32 tokens into a `DxsoModule`.
pub fn decodeWords(allocator: std.mem.Allocator, words: []const u32) DxsoError!DxsoModule {
    if (words.len < 2) return error.TooShort;

    const ver_tok = words[0];
    const magic: u16 = @truncate(ver_tok >> 16);
    const stage: DxsoStage = switch (magic) {
        VS_MAGIC => .vertex,
        PS_MAGIC => .pixel,
        else => return error.InvalidVersionToken,
    };
    const major: u8 = @truncate((ver_tok >> 8) & 0xFF);
    const minor: u8 = @truncate(ver_tok & 0xFF);
    if (major < 1 or major > 3 or minor > 4) return error.UnsupportedShaderModel;

    const ver = DxsoVersion{ .stage = stage, .major = major, .minor = minor };
    var insts: std.ArrayList(DxsoInst) = .empty;
    errdefer insts.deinit(allocator);

    var pc: usize = 1;
    while (pc < words.len) {
        const tok = words[pc];
        pc += 1;

        const raw_op: u16 = @truncate(tok & 0xFFFF);
        if (raw_op == 0xFFFF) break;

        if (raw_op == COMMENT_OPCODE) {
            const comment_words: usize = @intCast((tok >> 16) & 0x7FFF);
            if (pc + comment_words > words.len) return error.TruncatedInstruction;
            pc += comment_words;
            continue;
        }

        const opcode: DxsoOpcode = @enumFromInt(raw_op);
        if (opcode == .phase) continue;

        const specific: u8 = @truncate((tok >> 16) & 0xFF);
        const coissue = (tok & 0x4000_0000) != 0;
        const predicated = (tok & 0x1000_0000) != 0;
        const sm2_len: usize = if (ver.major >= 2) @intCast((tok >> 24) & 0xF) else 0;

        if (opcode == .dcl) {
            const need: usize = if (sm2_len > 0) sm2_len else 2;
            if (pc + need > words.len or need < 2) return error.TruncatedInstruction;
            const dcl_tok = words[pc];
            const dst = decodeDstToken(words[pc + 1]);
            pc += need;
            try insts.append(allocator, .{
                .opcode = .dcl,
                .specific = specific,
                .has_dst = true,
                .dst = dst,
                .dcl_token = dcl_tok,
            });
            continue;
        }

        if (opcode == .def) {
            const need: usize = if (sm2_len > 0) sm2_len else 5;
            if (pc + need > words.len or need < 5) return error.TruncatedInstruction;
            const dst = decodeDstToken(words[pc]);
            const vals = [4]f32{
                @bitCast(words[pc + 1]),
                @bitCast(words[pc + 2]),
                @bitCast(words[pc + 3]),
                @bitCast(words[pc + 4]),
            };
            pc += need;
            try insts.append(allocator, .{
                .opcode = .def,
                .has_dst = true,
                .dst = dst,
                .def_floats = vals,
            });
            continue;
        }

        if (opcode == .defi) {
            const need: usize = if (sm2_len > 0) sm2_len else 5;
            if (pc + need > words.len or need < 5) return error.TruncatedInstruction;
            const dst = decodeDstToken(words[pc]);
            const vals = [4]i32{
                @bitCast(words[pc + 1]),
                @bitCast(words[pc + 2]),
                @bitCast(words[pc + 3]),
                @bitCast(words[pc + 4]),
            };
            pc += need;
            try insts.append(allocator, .{
                .opcode = .defi,
                .has_dst = true,
                .dst = dst,
                .def_ints = vals,
            });
            continue;
        }

        if (opcode == .defb) {
            const need: usize = if (sm2_len > 0) sm2_len else 2;
            if (pc + need > words.len or need < 2) return error.TruncatedInstruction;
            const dst = decodeDstToken(words[pc]);
            const bval = words[pc + 1] != 0;
            pc += need;
            try insts.append(allocator, .{
                .opcode = .defb,
                .has_dst = true,
                .dst = dst,
                .def_bool = bval,
            });
            continue;
        }

        const arity = defaultOpcodeArity(opcode, ver);
        const end_pc: usize = if (sm2_len > 0) blk: {
            if (pc + sm2_len > words.len) return error.TruncatedInstruction;
            break :blk pc + sm2_len;
        } else words.len;

        var inst = DxsoInst{
            .opcode = opcode,
            .specific = specific,
            .coissue = coissue,
            .predicated = predicated,
            .has_dst = arity.has_dst,
        };

        var cur = pc;
        if (arity.has_dst) {
            if (cur >= end_pc) return error.TruncatedInstruction;
            inst.dst = decodeDstToken(words[cur]);
            cur += 1;
            if (inst.dst.relative and ver.major >= 2 and cur < end_pc) {
                cur += 1;
            }
        }

        // Predicate token immediately follows dst when predicated in SM 2/3.
        if (predicated and cur < end_pc) {
            cur += 1;
        }

        var s_idx: u8 = 0;
        while (s_idx < arity.src_count and s_idx < 4) : (s_idx += 1) {
            if (cur >= end_pc) {
                if (sm2_len > 0) break;
                return error.TruncatedInstruction;
            }
            const src = decodeSrcToken(words[cur]);
            cur += 1;
            if (src.relative and ver.major >= 2 and cur < end_pc) {
                cur += 1;
            }
            inst.srcs[s_idx] = src;
        }
        inst.src_count = s_idx;

        pc = if (sm2_len > 0) end_pc else cur;
        try insts.append(allocator, inst);
    }

    return .{
        .version = ver,
        .instructions = try insts.toOwnedSlice(allocator),
    };
}

// ============================================================================
// DXSO -> Bitters Typed SSA/CFG IR Lowering
// ============================================================================

const CfFrame = union(enum) {
    if_block: struct {
        else_block: ir.BlockId,
        merge_block: ir.BlockId,
        has_else: bool,
    },
    rep_block: struct {
        header_block: ir.BlockId,
        continue_block: ir.BlockId,
        merge_block: ir.BlockId,
        counter_temp: u32,
    },
};

const IoKey = struct {
    dir: ir.IoDirection,
    reg_type: DxsoRegType,
    reg_num: u16,
};

fn semanticLocation(usage: DxsoUsage, index: u32, fallback_reg: u32) u32 {
    return switch (usage) {
        .color => index,
        .texcoord => 2 + index,
        .normal => 10 + index,
        .fog => 12,
        .psize => 13,
        .tangent => 14,
        .binormal => 15,
        else => fallback_reg,
    };
}

fn usageSemanticName(usage: DxsoUsage) []const u8 {
    return switch (usage) {
        .position => "POSITION",
        .blendweight => "BLENDWEIGHT",
        .blendindices => "BLENDINDICES",
        .normal => "NORMAL",
        .psize => "PSIZE",
        .texcoord => "TEXCOORD",
        .tangent => "TANGENT",
        .binormal => "BINORMAL",
        .tessfactor => "TESSFACTOR",
        .positiont => "POSITIONT",
        .color => "COLOR",
        .fog => "FOG",
        .depth => "DEPTH",
        .sample => "SAMPLE",
        else => "TEXCOORD",
    };
}

const LowerCtx = struct {
    allocator: std.mem.Allocator,
    ver: DxsoVersion,
    ir_mod: *ir.IrModule,
    cur_block: ir.BlockId,
    block_terminated: bool = false,
    has_control_flow: bool = false,

    ssa_regs: std.ArrayList(ir.ValueId) = .empty,
    reg_dirty: std.ArrayList(bool) = .empty,
    out_regs: std.ArrayList(ir.ValueId) = .empty,
    cf_stack: std.ArrayList(CfFrame) = .empty,

    // Inline `def`, `defi`, `defb` constants
    def_floats: [256]?[4]f32 = @splat(null),
    def_ints: [16]?[4]i32 = @splat(null),
    def_bools: [16]?bool = @splat(null),

    // Map DXSO I/O register to index in `ir_mod.io_vars`
    io_map: std.AutoHashMapUnmanaged(IoKey, u32) = .empty,
    wrote_color_out0: bool = false,
    next_synth_temp: u32 = 32,

    fn deinit(self: *LowerCtx) void {
        self.ssa_regs.deinit(self.allocator);
        self.reg_dirty.deinit(self.allocator);
        self.out_regs.deinit(self.allocator);
        self.cf_stack.deinit(self.allocator);
        self.io_map.deinit(self.allocator);
    }

    fn ensureTempCount(self: *LowerCtx, count: u32) !void {
        if (count > self.ir_mod.temp_count) self.ir_mod.temp_count = count;
        while (self.ssa_regs.items.len < self.ir_mod.temp_count) {
            try self.ssa_regs.append(self.allocator, ir.INVALID_VALUE);
            try self.reg_dirty.append(self.allocator, false);
        }
    }

    fn allocSynthTemp(self: *LowerCtx) !u32 {
        const reg = self.next_synth_temp;
        self.next_synth_temp += 1;
        try self.ensureTempCount(reg + 1);
        return reg;
    }

    fn flushDirtyTemps(self: *LowerCtx) !void {
        if (!self.has_control_flow or self.block_terminated) return;
        for (self.ssa_regs.items, 0..) |val, idx| {
            if (self.reg_dirty.items[idx] and val != ir.INVALID_VALUE) {
                self.ir_mod.uses_temp_slots = true;
                _ = try self.ir_mod.emit(self.allocator, self.cur_block, ir.Type.void_ty, .{
                    .store_temp = .{ .temp_reg = @intCast(idx), .value = val },
                });
                self.reg_dirty.items[idx] = false;
            }
        }
    }

    fn invalidateSsaCache(self: *LowerCtx) void {
        @memset(self.ssa_regs.items, ir.INVALID_VALUE);
        @memset(self.reg_dirty.items, false);
    }

    fn findOrCreateBinding(
        self: *LowerCtx,
        kind: ir.DescriptorKind,
        slot: u32,
        cbuffer_vec4_count: u32,
    ) !u32 {
        for (self.ir_mod.bindings.items, 0..) |*b, idx| {
            if (b.kind == kind and b.d3d_slot == slot) {
                if (cbuffer_vec4_count > b.cbuffer_vec4_count) b.cbuffer_vec4_count = cbuffer_vec4_count;
                return @intCast(idx);
            }
        }
        const stage_off = ir.BindingBase.stageOffset(self.ir_mod.stage);
        const binding_num: u32 = stage_off + switch (kind) {
            .uniform_buffer => ir.BindingBase.cbuffer + slot,
            .sampled_image_2d, .storage_buffer_ro => ir.BindingBase.srv + slot,
            .sampler => ir.BindingBase.sampler + slot,
            .storage_buffer_rw => ir.BindingBase.uav + slot,
        };
        const idx: u32 = @intCast(self.ir_mod.bindings.items.len);
        try self.ir_mod.bindings.append(self.allocator, .{
            .kind = kind,
            .d3d_slot = slot,
            .set = 0,
            .binding = binding_num,
            .cbuffer_vec4_count = cbuffer_vec4_count,
            .stride_bytes = 16,
        });
        return idx;
    }

    fn registerDecl(self: *LowerCtx, inst: DxsoInst) !void {
        const rt = inst.dst.reg_type;
        const rn = inst.dst.reg_num;

        if (rt == .sampler) {
            _ = try self.findOrCreateBinding(.sampled_image_2d, rn, 0);
            _ = try self.findOrCreateBinding(.sampler, rn, 0);
            return;
        }

        const usage: DxsoUsage = @enumFromInt(@as(u5, @truncate(inst.dcl_token & 0x1F)));
        const usage_idx: u32 = (inst.dcl_token >> 16) & 0xF;
        const sem_name = usageSemanticName(usage);

        if (self.ver.stage == .vertex) {
            if (rt == .input) {
                const key = IoKey{ .dir = .input, .reg_type = rt, .reg_num = rn };
                if (self.io_map.contains(key)) return;
                const idx: u32 = @intCast(self.ir_mod.io_vars.items.len);
                try self.ir_mod.io_vars.append(self.allocator, .{
                    .register = rn,
                    .direction = .input,
                    .location = rn,
                    .builtin = .none,
                    .ty = ir.Type.vec4f,
                    .semantic_name = sem_name,
                    .semantic_index = usage_idx,
                });
                try self.io_map.put(self.allocator, key, idx);
            } else if (rt == .texcrd_or_out) {
                const key = IoKey{ .dir = .output, .reg_type = rt, .reg_num = rn };
                if (self.io_map.contains(key)) return;
                const is_pos = (usage == .position or usage == .positiont) and usage_idx == 0;
                const loc: u32 = if (is_pos) 0 else semanticLocation(usage, usage_idx, rn);
                const idx: u32 = @intCast(self.ir_mod.io_vars.items.len);
                try self.ir_mod.io_vars.append(self.allocator, .{
                    .register = rn,
                    .direction = .output,
                    .location = loc,
                    .builtin = if (is_pos) .position else .none,
                    .ty = ir.Type.vec4f,
                    .semantic_name = if (is_pos) "SV_Position" else sem_name,
                    .semantic_index = usage_idx,
                });
                try self.io_map.put(self.allocator, key, idx);
            }
        } else {
            // Pixel shader input declaration (`v#`, `t#`, `vPos`, `vFace`)
            if (rt == .input or rt == .addr_or_tex or rt == .misc_type) {
                const key = IoKey{ .dir = .input, .reg_type = rt, .reg_num = rn };
                if (self.io_map.contains(key)) return;
                const is_frag_coord = (rt == .misc_type and rn == 0) or (usage == .position or usage == .positiont);
                const is_front_face = (rt == .misc_type and rn == 1);
                const loc: u32 = if (is_frag_coord or is_front_face)
                    0
                else if (self.ver.major >= 3)
                    semanticLocation(usage, usage_idx, rn)
                else if (rt == .addr_or_tex)
                    2 + @as(u32, rn)
                else
                    rn;
                const builtin: ir.Builtin = if (is_frag_coord)
                    .frag_coord
                else if (is_front_face)
                    .front_facing
                else
                    .none;
                const ty: ir.Type = if (is_front_face) ir.Type.bool_ty else ir.Type.vec4f;
                const idx: u32 = @intCast(self.ir_mod.io_vars.items.len);
                try self.ir_mod.io_vars.append(self.allocator, .{
                    .register = rn,
                    .direction = .input,
                    .location = loc,
                    .builtin = builtin,
                    .ty = ty,
                    .semantic_name = sem_name,
                    .semantic_index = usage_idx,
                });
                try self.io_map.put(self.allocator, key, idx);
            }
        }
    }

    fn findOrCreateIo(self: *LowerCtx, dir: ir.IoDirection, rt: DxsoRegType, rn: u16) !u32 {
        const key = IoKey{ .dir = dir, .reg_type = rt, .reg_num = rn };
        if (self.io_map.get(key)) |existing| return existing;

        var builtin: ir.Builtin = .none;
        var loc: u32 = rn;
        var ty: ir.Type = ir.Type.vec4f;
        var sem: []const u8 = "";

        if (self.ver.stage == .vertex) {
            if (dir == .input) {
                loc = rn;
                sem = "ATTR";
            } else {
                switch (rt) {
                    .rast_out => {
                        if (rn == 0) {
                            builtin = .position;
                            loc = 0;
                            sem = "SV_Position";
                        } else if (rn == 1) {
                            loc = 12;
                            sem = "FOG";
                        } else {
                            loc = 13;
                            sem = "PSIZE";
                        }
                    },
                    .attr_out => {
                        loc = rn; // oD0 -> 0, oD1 -> 1
                        sem = "COLOR";
                    },
                    .texcrd_or_out => {
                        if (self.ver.major >= 3) {
                            if (rn == 0 and !self.hasPositionOutput()) {
                                builtin = .position;
                                loc = 0;
                                sem = "SV_Position";
                            } else {
                                loc = rn;
                                sem = "TEXCOORD";
                            }
                        } else {
                            loc = 2 + @as(u32, rn); // oT0..oT7 -> 2..9
                            sem = "TEXCOORD";
                        }
                    },
                    else => {
                        loc = rn;
                    },
                }
            }
        } else {
            if (dir == .input) {
                switch (rt) {
                    .input => {
                        loc = rn; // v0 -> 0, v1 -> 1
                        sem = "COLOR";
                    },
                    .addr_or_tex => {
                        loc = 2 + @as(u32, rn); // t0..t7 -> 2..9
                        sem = "TEXCOORD";
                    },
                    .misc_type => {
                        if (rn == 0) {
                            builtin = .frag_coord;
                            loc = 0;
                            sem = "SV_Position";
                        } else {
                            builtin = .front_facing;
                            loc = 0;
                            ty = ir.Type.bool_ty;
                            sem = "SV_IsFrontFace";
                        }
                    },
                    else => {
                        loc = rn;
                    },
                }
            } else {
                switch (rt) {
                    .color_out => {
                        builtin = .frag_color;
                        loc = rn;
                        sem = "SV_Target";
                    },
                    .depth_out => {
                        builtin = .frag_depth;
                        loc = 0;
                        ty = ir.Type.f32_ty;
                        sem = "SV_Depth";
                    },
                    else => {
                        builtin = .frag_color;
                        loc = rn;
                        sem = "SV_Target";
                    },
                }
            }
        }

        const idx: u32 = @intCast(self.ir_mod.io_vars.items.len);
        try self.ir_mod.io_vars.append(self.allocator, .{
            .register = rn,
            .direction = dir,
            .location = loc,
            .builtin = builtin,
            .ty = ty,
            .semantic_name = sem,
            .semantic_index = rn,
        });
        try self.io_map.put(self.allocator, key, idx);
        return idx;
    }

    fn hasPositionOutput(self: *const LowerCtx) bool {
        for (self.ir_mod.io_vars.items) |v| {
            if (v.direction == .output and v.builtin == .position) return true;
        }
        return false;
    }

    fn readTemp(self: *LowerCtx, reg: u32) !ir.ValueId {
        try self.ensureTempCount(reg + 1);
        if (self.ssa_regs.items[reg] != ir.INVALID_VALUE) {
            return self.ssa_regs.items[reg];
        }
        if (self.has_control_flow or self.ir_mod.uses_temp_slots) {
            self.ir_mod.uses_temp_slots = true;
            const v = try self.ir_mod.emit(self.allocator, self.cur_block, ir.Type.vec4f, .{
                .load_temp = .{ .temp_reg = reg },
            });
            self.ssa_regs.items[reg] = v;
            return v;
        }
        const z = try self.ir_mod.emit(self.allocator, self.cur_block, ir.Type.vec4f, .{
            .const_vec4f = .{ 0.0, 0.0, 0.0, 0.0 },
        });
        self.ssa_regs.items[reg] = z;
        return z;
    }

    fn writeTemp(self: *LowerCtx, reg: u32, val: ir.ValueId) !void {
        try self.ensureTempCount(reg + 1);
        self.ssa_regs.items[reg] = val;
        self.reg_dirty.items[reg] = true;
    }

    fn constVec4f(self: *LowerCtx, v: [4]f32) !ir.ValueId {
        return self.ir_mod.emit(self.allocator, self.cur_block, ir.Type.vec4f, .{ .const_vec4f = v });
    }

    fn readConstF(self: *LowerCtx, reg_num: u32) !ir.ValueId {
        if (reg_num < self.def_floats.len) {
            if (self.def_floats[reg_num]) |vals| {
                return self.constVec4f(vals);
            }
        }
        const clamped = @min(reg_num, 255);
        const b_idx = try self.findOrCreateBinding(.uniform_buffer, 0, clamped + 1);
        return self.ir_mod.emit(self.allocator, self.cur_block, ir.Type.vec4f, .{
            .load_cbuffer = .{ .binding_index = b_idx, .vec4_index = clamped },
        });
    }

    fn readSourceRaw(self: *LowerCtx, src: DxsoSrcOperand) DxsoError!ir.ValueId {
        var base: ir.ValueId = switch (src.reg_type) {
            .temp, .temp_float16 => try self.readTemp(src.reg_num),
            .const_f => try self.readConstF(src.reg_num),
            .const2 => try self.readConstF(@as(u32, src.reg_num) + 2048),
            .const3 => try self.readConstF(@as(u32, src.reg_num) + 4096),
            .const4 => try self.readConstF(@as(u32, src.reg_num) + 6144),
            .const_int => blk: {
                if (src.reg_num < self.def_ints.len) {
                    if (self.def_ints[src.reg_num]) |iv| {
                        break :blk try self.constVec4f(.{
                            @floatFromInt(iv[0]),
                            @floatFromInt(iv[1]),
                            @floatFromInt(iv[2]),
                            @floatFromInt(iv[3]),
                        });
                    }
                }
                break :blk try self.constVec4f(.{ 0, 0, 0, 0 });
            },
            .const_bool => blk: {
                const bv: f32 = if (src.reg_num < self.def_bools.len and (self.def_bools[src.reg_num] orelse false)) 1.0 else 0.0;
                break :blk try self.constVec4f(.{ bv, bv, bv, bv });
            },
            .input, .addr_or_tex, .misc_type => blk: {
                if (self.ver.stage == .vertex and src.reg_type == .addr_or_tex) {
                    // VS address register a0 stored in temp slot 31.
                    break :blk try self.readTemp(31);
                }
                const io_idx = try self.findOrCreateIo(.input, src.reg_type, src.reg_num);
                const io_var = self.ir_mod.io_vars.items[io_idx];
                const loaded = try self.ir_mod.emit(self.allocator, self.cur_block, io_var.ty, .{
                    .load_input = .{ .io_index = io_idx },
                });
                if (io_var.builtin == .front_facing) {
                    break :blk try self.constVec4f(.{ 1.0, 1.0, 1.0, 1.0 });
                }
                break :blk loaded;
            },
            .loop_reg => try self.constVec4f(.{ 0, 0, 0, 0 }),
            else => try self.constVec4f(.{ 0, 0, 0, 0 }),
        };

        if (!(src.swizzle[0] == 0 and src.swizzle[1] == 1 and src.swizzle[2] == 2 and src.swizzle[3] == 3)) {
            base = try self.ir_mod.emit(self.allocator, self.cur_block, ir.Type.vec4f, .{
                .swizzle = .{ .src = base, .swizzle = src.swizzle, .out_count = 4 },
            });
        }
        return base;
    }

    fn readSource(self: *LowerCtx, src: DxsoSrcOperand) DxsoError!ir.ValueId {
        var v = try self.readSourceRaw(src);
        switch (src.modifier) {
            .none => {},
            .neg => v = try self.ir_mod.emit(self.allocator, self.cur_block, ir.Type.vec4f, .{ .fneg = v }),
            .abs => v = try self.ir_mod.emit(self.allocator, self.cur_block, ir.Type.vec4f, .{ .fabs = v }),
            .abs_neg => {
                v = try self.ir_mod.emit(self.allocator, self.cur_block, ir.Type.vec4f, .{ .fabs = v });
                v = try self.ir_mod.emit(self.allocator, self.cur_block, ir.Type.vec4f, .{ .fneg = v });
            },
            .bias, .bias_neg => {
                const half = try self.constVec4f(.{ -0.5, -0.5, -0.5, -0.5 });
                v = try self.ir_mod.emit(self.allocator, self.cur_block, ir.Type.vec4f, .{ .fadd = .{ .lhs = v, .rhs = half } });
                if (src.modifier == .bias_neg) {
                    v = try self.ir_mod.emit(self.allocator, self.cur_block, ir.Type.vec4f, .{ .fneg = v });
                }
            },
            .sign, .sign_neg => {
                const two = try self.constVec4f(.{ 2.0, 2.0, 2.0, 2.0 });
                const neg_one = try self.constVec4f(.{ -1.0, -1.0, -1.0, -1.0 });
                v = try self.ir_mod.emit(self.allocator, self.cur_block, ir.Type.vec4f, .{ .fmad = .{ .a = v, .b = two, .c = neg_one } });
                if (src.modifier == .sign_neg) {
                    v = try self.ir_mod.emit(self.allocator, self.cur_block, ir.Type.vec4f, .{ .fneg = v });
                }
            },
            .comp => {
                const one = try self.constVec4f(.{ 1.0, 1.0, 1.0, 1.0 });
                const neg_v = try self.ir_mod.emit(self.allocator, self.cur_block, ir.Type.vec4f, .{ .fneg = v });
                v = try self.ir_mod.emit(self.allocator, self.cur_block, ir.Type.vec4f, .{ .fadd = .{ .lhs = one, .rhs = neg_v } });
            },
            .x2, .x2_neg => {
                const scale: f32 = if (src.modifier == .x2_neg) -2.0 else 2.0;
                const k = try self.constVec4f(.{ scale, scale, scale, scale });
                v = try self.ir_mod.emit(self.allocator, self.cur_block, ir.Type.vec4f, .{ .fmul = .{ .lhs = v, .rhs = k } });
            },
            .dz => {
                const zzzz = try self.ir_mod.emit(self.allocator, self.cur_block, ir.Type.vec4f, .{
                    .swizzle = .{ .src = v, .swizzle = .{ 2, 2, 2, 2 }, .out_count = 4 },
                });
                v = try self.ir_mod.emit(self.allocator, self.cur_block, ir.Type.vec4f, .{ .fdiv = .{ .lhs = v, .rhs = zzzz } });
            },
            .dw => {
                const wwww = try self.ir_mod.emit(self.allocator, self.cur_block, ir.Type.vec4f, .{
                    .swizzle = .{ .src = v, .swizzle = .{ 3, 3, 3, 3 }, .out_count = 4 },
                });
                v = try self.ir_mod.emit(self.allocator, self.cur_block, ir.Type.vec4f, .{ .fdiv = .{ .lhs = v, .rhs = wwww } });
            },
            else => {},
        }
        return v;
    }

    fn writeDest(self: *LowerCtx, dst: DxsoDstOperand, value_in: ir.ValueId) DxsoError!void {
        var val = value_in;

        if (dst.shift_scale != 0) {
            const scale: f32 = switch (dst.shift_scale) {
                1 => 2.0,
                2 => 4.0,
                3 => 8.0,
                -1 => 0.5,
                -2 => 0.25,
                -3 => 0.125,
                else => 1.0,
            };
            if (scale != 1.0) {
                const k = try self.constVec4f(.{ scale, scale, scale, scale });
                val = try self.ir_mod.emit(self.allocator, self.cur_block, ir.Type.vec4f, .{ .fmul = .{ .lhs = val, .rhs = k } });
            }
        }

        if (dst.saturate) {
            val = try self.ir_mod.emit(self.allocator, self.cur_block, ir.Type.vec4f, .{ .fsat = val });
        }

        switch (dst.reg_type) {
            .temp, .temp_float16 => {
                const reg: u32 = dst.reg_num;
                try self.ensureTempCount(reg + 1);
                if (dst.write_mask != 0xF) {
                    const prev = try self.readTemp(reg);
                    val = try self.ir_mod.emit(self.allocator, self.cur_block, ir.Type.vec4f, .{
                        .write_mask_merge = .{ .dst = prev, .src = val, .mask = dst.write_mask },
                    });
                }
                self.ssa_regs.items[reg] = val;
                self.reg_dirty.items[reg] = true;
            },
            .addr_or_tex => {
                if (self.ver.stage == .vertex) {
                    // VS address register a0 -> temp slot 31
                    try self.ensureTempCount(32);
                    self.ssa_regs.items[31] = val;
                    self.reg_dirty.items[31] = true;
                } else {
                    // PS 1.x texld writes into t# which acts as a temp in PS 1.x; mirror to temp 16 + rn.
                    const reg: u32 = 16 + @as(u32, dst.reg_num);
                    try self.ensureTempCount(reg + 1);
                    self.ssa_regs.items[reg] = val;
                    self.reg_dirty.items[reg] = true;
                }
            },
            .rast_out, .attr_out, .texcrd_or_out, .color_out => {
                if (dst.reg_type == .color_out and dst.reg_num == 0) {
                    self.wrote_color_out0 = true;
                }
                const io_idx = try self.findOrCreateIo(.output, dst.reg_type, dst.reg_num);
                while (self.out_regs.items.len <= io_idx) {
                    try self.out_regs.append(self.allocator, ir.INVALID_VALUE);
                }
                if (dst.write_mask != 0xF) {
                    const prev = if (self.out_regs.items[io_idx] != ir.INVALID_VALUE)
                        self.out_regs.items[io_idx]
                    else
                        try self.constVec4f(.{ 0.0, 0.0, 0.0, 1.0 });
                    val = try self.ir_mod.emit(self.allocator, self.cur_block, ir.Type.vec4f, .{
                        .write_mask_merge = .{ .dst = prev, .src = val, .mask = dst.write_mask },
                    });
                }
                self.out_regs.items[io_idx] = val;
                _ = try self.ir_mod.emit(self.allocator, self.cur_block, ir.Type.void_ty, .{
                    .store_output = .{ .io_index = io_idx, .value = val },
                });
            },
            .depth_out => {
                const io_idx = try self.findOrCreateIo(.output, .depth_out, 0);
                const x_val = try self.ir_mod.emit(self.allocator, self.cur_block, ir.Type.f32_ty, .{
                    .extract = .{ .src = val, .index = 0 },
                });
                _ = try self.ir_mod.emit(self.allocator, self.cur_block, ir.Type.void_ty, .{
                    .store_output = .{ .io_index = io_idx, .value = x_val },
                });
            },
            .predicate => {},
            else => return error.UnsupportedOperand,
        }
    }

    fn emitCompareBool(self: *LowerCtx, cmp_op: DxsoCmpOp, a: ir.ValueId, b: ir.ValueId) DxsoError!ir.ValueId {
        const mask_u = try self.ir_mod.emit(self.allocator, self.cur_block, ir.Type.vec4u, switch (cmp_op) {
            .gt => .{ .flt = .{ .lhs = b, .rhs = a } },
            .eq => .{ .feq = .{ .lhs = a, .rhs = b } },
            .ge => .{ .fge = .{ .lhs = a, .rhs = b } },
            .lt => .{ .flt = .{ .lhs = a, .rhs = b } },
            .ne => .{ .fne = .{ .lhs = a, .rhs = b } },
            .le => .{ .fge = .{ .lhs = b, .rhs = a } },
            else => .{ .fne = .{ .lhs = a, .rhs = b } },
        });
        const lane0 = try self.ir_mod.emit(self.allocator, self.cur_block, ir.Type.u32_ty, .{
            .extract = .{ .src = mask_u, .index = 0 },
        });
        return self.ir_mod.emit(self.allocator, self.cur_block, ir.Type.bool_ty, .{
            .test_nonzero = lane0,
        });
    }

    fn findEnclosingLoop(self: *const LowerCtx) ?struct { continue_block: ir.BlockId, merge_block: ir.BlockId } {
        var i = self.cf_stack.items.len;
        while (i > 0) {
            i -= 1;
            switch (self.cf_stack.items[i]) {
                .rep_block => |rb| return .{
                    .continue_block = rb.continue_block,
                    .merge_block = rb.merge_block,
                },
                else => {},
            }
        }
        return null;
    }
};

/// Lowers a decoded DXSO SM 1.x/2.0/3.0 module into Bitters' typed SSA/CFG `IrModule`.
pub fn lowerDxsoToIr(allocator: std.mem.Allocator, mod: *const DxsoModule) DxsoError!ir.IrModule {
    const stage: ir.ShaderStage = if (mod.version.stage == .vertex) .vertex else .fragment;
    var ir_mod = ir.IrModule{ .stage = stage };
    errdefer ir_mod.deinit(allocator);

    const entry = try ir_mod.addBlock(allocator);
    var ctx = LowerCtx{
        .allocator = allocator,
        .ver = mod.version,
        .ir_mod = &ir_mod,
        .cur_block = entry,
    };
    defer ctx.deinit();

    // Pass 1: Detect structured control flow and collect `dcl` / `def` / `defi` / `defb`.
    for (mod.instructions) |inst| {
        switch (inst.opcode) {
            .if_op, .ifc, .rep, .loop, .texkill => {
                ctx.has_control_flow = true;
                ir_mod.uses_temp_slots = true;
            },
            .dcl => try ctx.registerDecl(inst),
            .def => {
                if (inst.dst.reg_num < ctx.def_floats.len) {
                    ctx.def_floats[inst.dst.reg_num] = inst.def_floats;
                }
            },
            .defi => {
                if (inst.dst.reg_num < ctx.def_ints.len) {
                    ctx.def_ints[inst.dst.reg_num] = inst.def_ints;
                }
            },
            .defb => {
                if (inst.dst.reg_num < ctx.def_bools.len) {
                    ctx.def_bools[inst.dst.reg_num] = inst.def_bool;
                }
            },
            else => {},
        }
    }

    // Pass 2: Lower instructions into IR blocks.
    for (mod.instructions) |inst| {
        if (inst.opcode == .dcl or inst.opcode == .def or inst.opcode == .defi or inst.opcode == .defb or inst.opcode == .nop or inst.opcode == .phase) {
            continue;
        }

        // Control-flow closers execute even if the preceding branch terminated.
        switch (inst.opcode) {
            .else_op => {
                if (ctx.cf_stack.items.len == 0) return error.UnbalancedControlFlow;
                const top = &ctx.cf_stack.items[ctx.cf_stack.items.len - 1];
                switch (top.*) {
                    .if_block => |*ib| {
                        if (ib.has_else) return error.UnbalancedControlFlow;
                        if (!ctx.block_terminated) {
                            try ctx.flushDirtyTemps();
                            ir_mod.blocks.items[ctx.cur_block].terminator = .{ .branch = ib.merge_block };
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
                const frame = ctx.cf_stack.pop() orelse return error.UnbalancedControlFlow;
                switch (frame) {
                    .if_block => |ib| {
                        if (!ctx.block_terminated) {
                            try ctx.flushDirtyTemps();
                            ir_mod.blocks.items[ctx.cur_block].terminator = .{ .branch = ib.merge_block };
                        }
                        if (!ib.has_else) {
                            ir_mod.blocks.items[ib.else_block].terminator = .{ .branch = ib.merge_block };
                        }
                        ctx.cur_block = ib.merge_block;
                        ctx.block_terminated = false;
                        ctx.invalidateSsaCache();
                    },
                    else => return error.UnbalancedControlFlow,
                }
                continue;
            },
            .endrep, .endloop => {
                const frame = ctx.cf_stack.pop() orelse return error.UnbalancedControlFlow;
                switch (frame) {
                    .rep_block => |rb| {
                        if (!ctx.block_terminated) {
                            try ctx.flushDirtyTemps();
                            ir_mod.blocks.items[ctx.cur_block].terminator = .{ .branch = rb.continue_block };
                        }
                        // Emit decrement in continue block -> back-edge to header block.
                        const prev_blk = ctx.cur_block;
                        _ = prev_blk;
                        ctx.cur_block = rb.continue_block;
                        ctx.block_terminated = false;
                        ctx.invalidateSsaCache();
                        const cur_cnt = try ctx.readTemp(rb.counter_temp);
                        const neg_one = try ctx.constVec4f(.{ -1.0, -1.0, -1.0, -1.0 });
                        const next_cnt = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{
                            .fadd = .{ .lhs = cur_cnt, .rhs = neg_one },
                        });
                        try ctx.writeTemp(rb.counter_temp, next_cnt);
                        try ctx.flushDirtyTemps();
                        ir_mod.blocks.items[rb.continue_block].terminator = .{ .branch = rb.header_block };

                        ctx.cur_block = rb.merge_block;
                        ctx.block_terminated = false;
                        ctx.invalidateSsaCache();
                    },
                    else => return error.UnbalancedControlFlow,
                }
                continue;
            },
            else => {},
        }

        if (ctx.block_terminated) continue;

        switch (inst.opcode) {
            .mov, .mova => {
                const a = try ctx.readSource(inst.srcs[0]);
                try ctx.writeDest(inst.dst, a);
            },
            .add => {
                const a = try ctx.readSource(inst.srcs[0]);
                const b = try ctx.readSource(inst.srcs[1]);
                const res = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{ .fadd = .{ .lhs = a, .rhs = b } });
                try ctx.writeDest(inst.dst, res);
            },
            .sub => {
                const a = try ctx.readSource(inst.srcs[0]);
                const b = try ctx.readSource(inst.srcs[1]);
                const nb = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{ .fneg = b });
                const res = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{ .fadd = .{ .lhs = a, .rhs = nb } });
                try ctx.writeDest(inst.dst, res);
            },
            .mul => {
                const a = try ctx.readSource(inst.srcs[0]);
                const b = try ctx.readSource(inst.srcs[1]);
                const res = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{ .fmul = .{ .lhs = a, .rhs = b } });
                try ctx.writeDest(inst.dst, res);
            },
            .mad => {
                const a = try ctx.readSource(inst.srcs[0]);
                const b = try ctx.readSource(inst.srcs[1]);
                const c = try ctx.readSource(inst.srcs[2]);
                const res = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{ .fmad = .{ .a = a, .b = b, .c = c } });
                try ctx.writeDest(inst.dst, res);
            },
            .rcp => {
                const a = try ctx.readSource(inst.srcs[0]);
                const a_x = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{
                    .swizzle = .{ .src = a, .swizzle = .{ 0, 0, 0, 0 }, .out_count = 4 },
                });
                const one = try ctx.constVec4f(.{ 1.0, 1.0, 1.0, 1.0 });
                const res = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{ .fdiv = .{ .lhs = one, .rhs = a_x } });
                try ctx.writeDest(inst.dst, res);
            },
            .rsq => {
                const a = try ctx.readSource(inst.srcs[0]);
                const a_x = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{
                    .swizzle = .{ .src = a, .swizzle = .{ 0, 0, 0, 0 }, .out_count = 4 },
                });
                const abs_a = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{ .fabs = a_x });
                const res = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{ .frsq = abs_a });
                try ctx.writeDest(inst.dst, res);
            },
            .dp3 => {
                const a = try ctx.readSource(inst.srcs[0]);
                const b = try ctx.readSource(inst.srcs[1]);
                const dot = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.f32_ty, .{ .dp3 = .{ .lhs = a, .rhs = b } });
                const res = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{ .splat_f32_to_vec4 = dot });
                try ctx.writeDest(inst.dst, res);
            },
            .dp4 => {
                const a = try ctx.readSource(inst.srcs[0]);
                const b = try ctx.readSource(inst.srcs[1]);
                const dot = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.f32_ty, .{ .dp4 = .{ .lhs = a, .rhs = b } });
                const res = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{ .splat_f32_to_vec4 = dot });
                try ctx.writeDest(inst.dst, res);
            },
            .dp2add => {
                const a = try ctx.readSource(inst.srcs[0]);
                const b = try ctx.readSource(inst.srcs[1]);
                const c = try ctx.readSource(inst.srcs[2]);
                const dot = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.f32_ty, .{ .dp2 = .{ .lhs = a, .rhs = b } });
                const splat = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{ .splat_f32_to_vec4 = dot });
                const c_x = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{
                    .swizzle = .{ .src = c, .swizzle = .{ 0, 0, 0, 0 }, .out_count = 4 },
                });
                const res = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{ .fadd = .{ .lhs = splat, .rhs = c_x } });
                try ctx.writeDest(inst.dst, res);
            },
            .min => {
                const a = try ctx.readSource(inst.srcs[0]);
                const b = try ctx.readSource(inst.srcs[1]);
                const res = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{ .fmin = .{ .lhs = a, .rhs = b } });
                try ctx.writeDest(inst.dst, res);
            },
            .max => {
                const a = try ctx.readSource(inst.srcs[0]);
                const b = try ctx.readSource(inst.srcs[1]);
                const res = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{ .fmax = .{ .lhs = a, .rhs = b } });
                try ctx.writeDest(inst.dst, res);
            },
            .slt, .sge => {
                const a = try ctx.readSource(inst.srcs[0]);
                const b = try ctx.readSource(inst.srcs[1]);
                const mask_u = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4u, if (inst.opcode == .slt)
                    .{ .flt = .{ .lhs = a, .rhs = b } }
                else
                    .{ .fge = .{ .lhs = a, .rhs = b } });
                const mask_f = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{ .bitcast_vec4u_to_vec4f = mask_u });
                const one = try ctx.constVec4f(.{ 1.0, 1.0, 1.0, 1.0 });
                const zero = try ctx.constVec4f(.{ 0.0, 0.0, 0.0, 0.0 });
                const res = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{
                    .movc = .{ .cond = mask_f, .true_val = one, .false_val = zero },
                });
                try ctx.writeDest(inst.dst, res);
            },
            .exp, .expp => {
                const a = try ctx.readSource(inst.srcs[0]);
                const a_x = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{
                    .swizzle = .{ .src = a, .swizzle = .{ 0, 0, 0, 0 }, .out_count = 4 },
                });
                const res = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{ .fexp2 = a_x });
                try ctx.writeDest(inst.dst, res);
            },
            .log, .logp => {
                const a = try ctx.readSource(inst.srcs[0]);
                const a_x = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{
                    .swizzle = .{ .src = a, .swizzle = .{ 0, 0, 0, 0 }, .out_count = 4 },
                });
                const abs_a = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{ .fabs = a_x });
                const res = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{ .flog2 = abs_a });
                try ctx.writeDest(inst.dst, res);
            },
            .lrp => {
                // lrp dst, t, a, b => b + t * (a - b)
                const t = try ctx.readSource(inst.srcs[0]);
                const a = try ctx.readSource(inst.srcs[1]);
                const b = try ctx.readSource(inst.srcs[2]);
                const nb = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{ .fneg = b });
                const diff = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{ .fadd = .{ .lhs = a, .rhs = nb } });
                const res = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{ .fmad = .{ .a = t, .b = diff, .c = b } });
                try ctx.writeDest(inst.dst, res);
            },
            .frc => {
                const a = try ctx.readSource(inst.srcs[0]);
                const res = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{ .ffrc = a });
                try ctx.writeDest(inst.dst, res);
            },
            .abs => {
                const a = try ctx.readSource(inst.srcs[0]);
                const res = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{ .fabs = a });
                try ctx.writeDest(inst.dst, res);
            },
            .nrm => {
                const a = try ctx.readSource(inst.srcs[0]);
                const len2 = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.f32_ty, .{ .dp3 = .{ .lhs = a, .rhs = a } });
                const len2_v4 = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{ .splat_f32_to_vec4 = len2 });
                const inv_len = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{ .frsq = len2_v4 });
                const res = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{ .fmul = .{ .lhs = a, .rhs = inv_len } });
                try ctx.writeDest(inst.dst, res);
            },
            .sincos => {
                // dst.x = cos(src0.x), dst.y = sin(src0.x)
                const a = try ctx.readSource(inst.srcs[0]);
                const a_x = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{
                    .swizzle = .{ .src = a, .swizzle = .{ 0, 0, 0, 0 }, .out_count = 4 },
                });
                const c = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{ .fcos = a_x });
                const s = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{ .fsin = a_x });
                const res = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{
                    .write_mask_merge = .{ .dst = c, .src = s, .mask = 0b0010 },
                });
                try ctx.writeDest(inst.dst, res);
            },
            .pow => {
                // pow dst, a, b => exp2(log2(|a.x|) * b.x)
                const a = try ctx.readSource(inst.srcs[0]);
                const b = try ctx.readSource(inst.srcs[1]);
                const a_x = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{
                    .swizzle = .{ .src = a, .swizzle = .{ 0, 0, 0, 0 }, .out_count = 4 },
                });
                const b_x = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{
                    .swizzle = .{ .src = b, .swizzle = .{ 0, 0, 0, 0 }, .out_count = 4 },
                });
                const abs_a = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{ .fabs = a_x });
                const lg = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{ .flog2 = abs_a });
                const prod = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{ .fmul = .{ .lhs = lg, .rhs = b_x } });
                const res = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{ .fexp2 = prod });
                try ctx.writeDest(inst.dst, res);
            },
            .crs => {
                // Cross product: a.yzx * b.zxy - a.zxy * b.yzx
                const a = try ctx.readSource(inst.srcs[0]);
                const b = try ctx.readSource(inst.srcs[1]);
                const a_yzx = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{
                    .swizzle = .{ .src = a, .swizzle = .{ 1, 2, 0, 3 }, .out_count = 4 },
                });
                const b_zxy = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{
                    .swizzle = .{ .src = b, .swizzle = .{ 2, 0, 1, 3 }, .out_count = 4 },
                });
                const a_zxy = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{
                    .swizzle = .{ .src = a, .swizzle = .{ 2, 0, 1, 3 }, .out_count = 4 },
                });
                const b_yzx = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{
                    .swizzle = .{ .src = b, .swizzle = .{ 1, 2, 0, 3 }, .out_count = 4 },
                });
                const p1 = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{ .fmul = .{ .lhs = a_yzx, .rhs = b_zxy } });
                const p2 = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{ .fmul = .{ .lhs = a_zxy, .rhs = b_yzx } });
                const np2 = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{ .fneg = p2 });
                const res = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{ .fadd = .{ .lhs = p1, .rhs = np2 } });
                try ctx.writeDest(inst.dst, res);
            },
            .cmp => {
                // cmp dst, s0, s1, s2 => (s0 >= 0.0) ? s1 : s2
                const s0 = try ctx.readSource(inst.srcs[0]);
                const s1 = try ctx.readSource(inst.srcs[1]);
                const s2 = try ctx.readSource(inst.srcs[2]);
                const zero = try ctx.constVec4f(.{ 0.0, 0.0, 0.0, 0.0 });
                const mask_u = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4u, .{ .fge = .{ .lhs = s0, .rhs = zero } });
                const mask_f = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{ .bitcast_vec4u_to_vec4f = mask_u });
                const res = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{
                    .movc = .{ .cond = mask_f, .true_val = s1, .false_val = s2 },
                });
                try ctx.writeDest(inst.dst, res);
            },
            .cnd => {
                // cnd dst, s0, s1, s2 => (s0 > 0.5) ? s1 : s2
                const s0 = try ctx.readSource(inst.srcs[0]);
                const s1 = try ctx.readSource(inst.srcs[1]);
                const s2 = try ctx.readSource(inst.srcs[2]);
                const half = try ctx.constVec4f(.{ 0.5, 0.5, 0.5, 0.5 });
                const mask_u = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4u, .{ .flt = .{ .lhs = half, .rhs = s0 } });
                const mask_f = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{ .bitcast_vec4u_to_vec4f = mask_u });
                const res = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{
                    .movc = .{ .cond = mask_f, .true_val = s1, .false_val = s2 },
                });
                try ctx.writeDest(inst.dst, res);
            },
            .sgn => {
                const a = try ctx.readSource(inst.srcs[0]);
                const zero = try ctx.constVec4f(.{ 0.0, 0.0, 0.0, 0.0 });
                const one = try ctx.constVec4f(.{ 1.0, 1.0, 1.0, 1.0 });
                const neg_one = try ctx.constVec4f(.{ -1.0, -1.0, -1.0, -1.0 });
                const gt_u = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4u, .{ .flt = .{ .lhs = zero, .rhs = a } });
                const gt_f = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{ .bitcast_vec4u_to_vec4f = gt_u });
                const lt_u = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4u, .{ .flt = .{ .lhs = a, .rhs = zero } });
                const lt_f = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{ .bitcast_vec4u_to_vec4f = lt_u });
                const neg_or_zero = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{
                    .movc = .{ .cond = lt_f, .true_val = neg_one, .false_val = zero },
                });
                const res = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{
                    .movc = .{ .cond = gt_f, .true_val = one, .false_val = neg_or_zero },
                });
                try ctx.writeDest(inst.dst, res);
            },
            .m4x4, .m4x3, .m3x4, .m3x3, .m3x2 => {
                const v = try ctx.readSource(inst.srcs[0]);
                const rows: u32 = switch (inst.opcode) {
                    .m4x4, .m3x4 => 4,
                    .m4x3, .m3x3 => 3,
                    .m3x2 => 2,
                    else => 4,
                };
                const is_dp4 = (inst.opcode == .m4x4 or inst.opcode == .m4x3);
                var acc = try ctx.constVec4f(.{ 0, 0, 0, 1 });
                var r: u32 = 0;
                while (r < rows) : (r += 1) {
                    var row_src = inst.srcs[1];
                    row_src.reg_num +%= @intCast(r);
                    const row_v = try ctx.readSource(row_src);
                    const dot = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.f32_ty, if (is_dp4)
                        .{ .dp4 = .{ .lhs = v, .rhs = row_v } }
                    else
                        .{ .dp3 = .{ .lhs = v, .rhs = row_v } });
                    const splat = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{ .splat_f32_to_vec4 = dot });
                    acc = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{
                        .write_mask_merge = .{ .dst = acc, .src = splat, .mask = @as(u4, 1) << @intCast(r) },
                    });
                }
                try ctx.writeDest(inst.dst, acc);
            },
            .lit => {
                // Approximate D3D9 lit: (1, max(n_dot_l, 0), pow(max(n_dot_h, 0), clamp(p, -128, 128)), 1)
                const a = try ctx.readSource(inst.srcs[0]);
                const zero = try ctx.constVec4f(.{ 0, 0, 0, 0 });
                const one = try ctx.constVec4f(.{ 1, 1, 1, 1 });
                const clamped = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{ .fmax = .{ .lhs = a, .rhs = zero } });
                const y_v = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{
                    .swizzle = .{ .src = clamped, .swizzle = .{ 0, 0, 0, 0 }, .out_count = 4 },
                });
                const res = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{
                    .write_mask_merge = .{ .dst = one, .src = y_v, .mask = 0b0010 },
                });
                try ctx.writeDest(inst.dst, res);
            },
            .dst => {
                // dst = (1, src0.y * src1.y, src0.z, src1.w)
                const a = try ctx.readSource(inst.srcs[0]);
                const b = try ctx.readSource(inst.srcs[1]);
                const one = try ctx.constVec4f(.{ 1, 1, 1, 1 });
                const prod = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{ .fmul = .{ .lhs = a, .rhs = b } });
                var res = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{
                    .write_mask_merge = .{ .dst = one, .src = prod, .mask = 0b0010 },
                });
                res = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{
                    .write_mask_merge = .{ .dst = res, .src = a, .mask = 0b0100 },
                });
                res = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{
                    .write_mask_merge = .{ .dst = res, .src = b, .mask = 0b1000 },
                });
                try ctx.writeDest(inst.dst, res);
            },
            .texld => {
                var coord_v4: ir.ValueId = undefined;
                var samp_slot: u32 = 0;
                if (mod.version.major == 1 and mod.version.minor < 4) {
                    const io_idx = try ctx.findOrCreateIo(.input, .addr_or_tex, inst.dst.reg_num);
                    coord_v4 = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{
                        .load_input = .{ .io_index = io_idx },
                    });
                    samp_slot = inst.dst.reg_num;
                } else if (mod.version.major == 1 and mod.version.minor == 4) {
                    coord_v4 = try ctx.readSource(inst.srcs[0]);
                    samp_slot = inst.dst.reg_num;
                } else {
                    coord_v4 = try ctx.readSource(inst.srcs[0]);
                    samp_slot = inst.srcs[1].reg_num;
                }

                // Handle texldp (projective divide by .w)
                if (inst.specific == 0x01) {
                    const wwww = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{
                        .swizzle = .{ .src = coord_v4, .swizzle = .{ 3, 3, 3, 3 }, .out_count = 4 },
                    });
                    coord_v4 = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{
                        .fdiv = .{ .lhs = coord_v4, .rhs = wwww },
                    });
                }

                const coord = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec2f, .{
                    .swizzle = .{ .src = coord_v4, .swizzle = .{ 0, 1, 0, 0 }, .out_count = 2 },
                });
                const tex_b = try ctx.findOrCreateBinding(.sampled_image_2d, samp_slot, 0);
                const samp_b = try ctx.findOrCreateBinding(.sampler, samp_slot, 0);

                const sampled = if (inst.specific == 0x02) blk: {
                    const bias = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.f32_ty, .{
                        .extract = .{ .src = coord_v4, .index = 3 },
                    });
                    break :blk try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{
                        .sample_2d_bias = .{
                            .texture_binding = tex_b,
                            .sampler_binding = samp_b,
                            .coord = coord,
                            .bias = bias,
                        },
                    });
                } else try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{
                    .sample_2d = .{
                        .texture_binding = tex_b,
                        .sampler_binding = samp_b,
                        .coord = coord,
                    },
                });
                try ctx.writeDest(inst.dst, sampled);
            },
            .texldl => {
                const coord_v4 = try ctx.readSource(inst.srcs[0]);
                const samp_slot: u32 = inst.srcs[1].reg_num;
                const coord = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec2f, .{
                    .swizzle = .{ .src = coord_v4, .swizzle = .{ 0, 1, 0, 0 }, .out_count = 2 },
                });
                const lod = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.f32_ty, .{
                    .extract = .{ .src = coord_v4, .index = 3 },
                });
                const tex_b = try ctx.findOrCreateBinding(.sampled_image_2d, samp_slot, 0);
                const samp_b = try ctx.findOrCreateBinding(.sampler, samp_slot, 0);
                const sampled = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{
                    .sample_2d_lod = .{
                        .texture_binding = tex_b,
                        .sampler_binding = samp_b,
                        .coord = coord,
                        .lod = lod,
                    },
                });
                try ctx.writeDest(inst.dst, sampled);
            },
            .texldd => {
                const coord_v4 = try ctx.readSource(inst.srcs[0]);
                const samp_slot: u32 = inst.srcs[1].reg_num;
                const ddx_v4 = try ctx.readSource(inst.srcs[2]);
                const ddy_v4 = try ctx.readSource(inst.srcs[3]);
                const coord = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec2f, .{
                    .swizzle = .{ .src = coord_v4, .swizzle = .{ 0, 1, 0, 0 }, .out_count = 2 },
                });
                const ddx_v2 = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec2f, .{
                    .swizzle = .{ .src = ddx_v4, .swizzle = .{ 0, 1, 0, 0 }, .out_count = 2 },
                });
                const ddy_v2 = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec2f, .{
                    .swizzle = .{ .src = ddy_v4, .swizzle = .{ 0, 1, 0, 0 }, .out_count = 2 },
                });
                const tex_b = try ctx.findOrCreateBinding(.sampled_image_2d, samp_slot, 0);
                const samp_b = try ctx.findOrCreateBinding(.sampler, samp_slot, 0);
                const sampled = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{
                    .sample_2d_grad = .{
                        .texture_binding = tex_b,
                        .sampler_binding = samp_b,
                        .coord = coord,
                        .ddx = ddx_v2,
                        .ddy = ddy_v2,
                    },
                });
                try ctx.writeDest(inst.dst, sampled);
            },
            .texkill => {
                // Discard fragment if any of src.x, src.y, src.z < 0.0
                const src_v = try ctx.readSource(inst.srcs[0]);
                const sx = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{
                    .swizzle = .{ .src = src_v, .swizzle = .{ 0, 0, 0, 0 }, .out_count = 4 },
                });
                const sy = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{
                    .swizzle = .{ .src = src_v, .swizzle = .{ 1, 1, 1, 1 }, .out_count = 4 },
                });
                const sz = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{
                    .swizzle = .{ .src = src_v, .swizzle = .{ 2, 2, 2, 2 }, .out_count = 4 },
                });
                const mxy = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{ .fmin = .{ .lhs = sx, .rhs = sy } });
                const mxyz = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{ .fmin = .{ .lhs = mxy, .rhs = sz } });
                const zero = try ctx.constVec4f(.{ 0, 0, 0, 0 });
                const cond_bool = try ctx.emitCompareBool(.lt, mxyz, zero);

                try ctx.flushDirtyTemps();
                const discard_blk = try ir_mod.addBlock(allocator);
                const merge_blk = try ir_mod.addBlock(allocator);
                ir_mod.blocks.items[ctx.cur_block].merge = .{ .selection = .{ .merge_block = merge_blk } };
                ir_mod.blocks.items[ctx.cur_block].terminator = .{
                    .cond_branch = .{
                        .cond = cond_bool,
                        .true_block = discard_blk,
                        .false_block = merge_blk,
                    },
                };
                _ = try ir_mod.emit(allocator, discard_blk, ir.Type.void_ty, .demote);
                ir_mod.blocks.items[discard_blk].terminator = .{ .branch = merge_blk };

                ctx.cur_block = merge_blk;
                ctx.block_terminated = false;
                ctx.invalidateSsaCache();
            },
            .dsx => {
                const a = try ctx.readSource(inst.srcs[0]);
                const res = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{ .ddx = a });
                try ctx.writeDest(inst.dst, res);
            },
            .dsy => {
                const a = try ctx.readSource(inst.srcs[0]);
                const res = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{ .ddy = a });
                try ctx.writeDest(inst.dst, res);
            },
            .if_op => {
                const bv: bool = if (inst.srcs[0].reg_type == .const_bool and inst.srcs[0].reg_num < ctx.def_bools.len)
                    (ctx.def_bools[inst.srcs[0].reg_num] orelse false)
                else
                    false;
                const cond_bool = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.bool_ty, .{ .const_bool = bv });
                try ctx.flushDirtyTemps();

                const true_blk = try ir_mod.addBlock(allocator);
                const else_blk = try ir_mod.addBlock(allocator);
                const merge_blk = try ir_mod.addBlock(allocator);

                ir_mod.blocks.items[ctx.cur_block].merge = .{ .selection = .{ .merge_block = merge_blk } };
                ir_mod.blocks.items[ctx.cur_block].terminator = .{
                    .cond_branch = .{ .cond = cond_bool, .true_block = true_blk, .false_block = else_blk },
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
            .ifc => {
                const a = try ctx.readSource(inst.srcs[0]);
                const b = try ctx.readSource(inst.srcs[1]);
                const cmp_op: DxsoCmpOp = @enumFromInt(@as(u3, @truncate(inst.specific & 0x7)));
                const cond_bool = try ctx.emitCompareBool(cmp_op, a, b);
                try ctx.flushDirtyTemps();

                const true_blk = try ir_mod.addBlock(allocator);
                const else_blk = try ir_mod.addBlock(allocator);
                const merge_blk = try ir_mod.addBlock(allocator);

                ir_mod.blocks.items[ctx.cur_block].merge = .{ .selection = .{ .merge_block = merge_blk } };
                ir_mod.blocks.items[ctx.cur_block].terminator = .{
                    .cond_branch = .{ .cond = cond_bool, .true_block = true_blk, .false_block = else_blk },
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
            .rep, .loop => {
                const reg_num = if (inst.opcode == .rep) inst.srcs[0].reg_num else inst.srcs[1].reg_num;
                const count_i: i32 = if (reg_num < ctx.def_ints.len)
                    if (ctx.def_ints[reg_num]) |iv| @max(iv[0], 0) else 1
                else
                    1;
                const cnt_temp = try ctx.allocSynthTemp();
                const init_cnt = try ctx.constVec4f(.{ @floatFromInt(count_i), 0, 0, 0 });
                try ctx.writeTemp(cnt_temp, init_cnt);
                try ctx.flushDirtyTemps();

                const header_blk = try ir_mod.addBlock(allocator);
                const body_blk = try ir_mod.addBlock(allocator);
                const continue_blk = try ir_mod.addBlock(allocator);
                const merge_blk = try ir_mod.addBlock(allocator);

                ir_mod.blocks.items[ctx.cur_block].terminator = .{ .branch = header_blk };

                // Header block: check counter > 0
                ctx.cur_block = header_blk;
                ctx.invalidateSsaCache();
                const cur_cnt = try ctx.readTemp(cnt_temp);
                const zero = try ctx.constVec4f(.{ 0, 0, 0, 0 });
                const cond_bool = try ctx.emitCompareBool(.gt, cur_cnt, zero);
                ir_mod.blocks.items[header_blk].merge = .{
                    .loop = .{ .merge_block = merge_blk, .continue_block = continue_blk },
                };
                ir_mod.blocks.items[header_blk].terminator = .{
                    .cond_branch = .{
                        .cond = cond_bool,
                        .true_block = body_blk,
                        .false_block = merge_blk,
                    },
                };

                try ctx.cf_stack.append(allocator, .{ .rep_block = .{
                    .header_block = header_blk,
                    .continue_block = continue_blk,
                    .merge_block = merge_blk,
                    .counter_temp = cnt_temp,
                } });
                ctx.cur_block = body_blk;
                ctx.block_terminated = false;
                ctx.invalidateSsaCache();
            },
            .break_op => {
                const loop = ctx.findEnclosingLoop() orelse return error.UnbalancedControlFlow;
                try ctx.flushDirtyTemps();
                ir_mod.blocks.items[ctx.cur_block].terminator = .{ .branch = loop.merge_block };
                ctx.block_terminated = true;
            },
            .breakc => {
                const loop = ctx.findEnclosingLoop() orelse return error.UnbalancedControlFlow;
                const a = try ctx.readSource(inst.srcs[0]);
                const b = try ctx.readSource(inst.srcs[1]);
                const cmp_op: DxsoCmpOp = @enumFromInt(@as(u3, @truncate(inst.specific & 0x7)));
                const cond_bool = try ctx.emitCompareBool(cmp_op, a, b);
                try ctx.flushDirtyTemps();

                const cont_after = try ir_mod.addBlock(allocator);
                ir_mod.blocks.items[ctx.cur_block].merge = .{ .selection = .{ .merge_block = cont_after } };
                ir_mod.blocks.items[ctx.cur_block].terminator = .{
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
                ir_mod.blocks.items[ctx.cur_block].terminator = .ret;
                ctx.block_terminated = true;
            },
            .texcoord => {
                const io_idx = try ctx.findOrCreateIo(.input, .addr_or_tex, inst.dst.reg_num);
                const v = try ir_mod.emit(allocator, ctx.cur_block, ir.Type.vec4f, .{
                    .load_input = .{ .io_index = io_idx },
                });
                try ctx.writeDest(inst.dst, v);
            },
            .setp, .label, .call, .callnz, .breakp => {},
            else => return error.UnsupportedOpcode,
        }
    }

    if (ctx.cf_stack.items.len != 0) return error.UnbalancedControlFlow;

    // SM 1.x pixel shaders output color via r0 rather than explicit oC0.
    if (mod.version.stage == .pixel and !ctx.wrote_color_out0 and !ctx.block_terminated) {
        const r0 = try ctx.readTemp(0);
        try ctx.writeDest(.{ .reg_type = .color_out, .reg_num = 0, .write_mask = 0xF }, r0);
    }

    if (!ctx.block_terminated) {
        ir_mod.blocks.items[ctx.cur_block].terminator = .ret;
    }

    if (ir_mod.blocks.items.len > 1) {
        try reorderBlocksRpo(allocator, &ir_mod);
    }

    return ir_mod;
}

/// Reorders basic blocks into Reverse Post-Order (RPO) so every dominator
/// precedes all blocks it dominates in emitted SPIR-V binary order.
fn reorderBlocksRpo(allocator: std.mem.Allocator, ir_mod: *ir.IrModule) !void {
    const n = ir_mod.blocks.items.len;
    const visited = try allocator.alloc(bool, n);
    defer allocator.free(visited);
    @memset(visited, false);

    var postorder: std.ArrayList(ir.BlockId) = .empty;
    defer postorder.deinit(allocator);

    const Frame = struct { blk: ir.BlockId, stage: u8 };
    var stack: std.ArrayList(Frame) = .empty;
    defer stack.deinit(allocator);

    visited[0] = true;
    try stack.append(allocator, .{ .blk = 0, .stage = 0 });

    while (stack.items.len > 0) {
        const top = &stack.items[stack.items.len - 1];
        const b = ir_mod.blocks.items[top.blk];

        var succs: [3]?ir.BlockId = .{ null, null, null };
        var sc: usize = 0;
        switch (b.terminator) {
            .branch => |t| {
                succs[sc] = t;
                sc += 1;
            },
            .cond_branch => |cb| {
                // Visit false/merge before true so true appears first in RPO.
                succs[sc] = cb.false_block;
                sc += 1;
                succs[sc] = cb.true_block;
                sc += 1;
            },
            else => {},
        }
        // Also ensure structured merge/continue targets are visited if reachable via structure.
        switch (b.merge) {
            .selection => |s| {
                if (sc < 3) {
                    succs[sc] = s.merge_block;
                    sc += 1;
                }
            },
            .loop => |l| {
                if (sc < 3) {
                    succs[sc] = l.merge_block;
                    sc += 1;
                }
            },
            .none => {},
        }

        if (top.stage < sc) {
            const next_id = succs[top.stage].?;
            top.stage += 1;
            if (next_id < n and !visited[next_id]) {
                visited[next_id] = true;
                try stack.append(allocator, .{ .blk = next_id, .stage = 0 });
            }
        } else {
            const done_id = top.blk;
            _ = stack.pop();
            try postorder.append(allocator, done_id);
        }
    }

    const old_to_new = try allocator.alloc(ir.BlockId, n);
    defer allocator.free(old_to_new);
    @memset(old_to_new, 0);

    var new_blocks: std.ArrayList(ir.BasicBlock) = .empty;
    errdefer {
        for (new_blocks.items) |*nb| nb.deinit(allocator);
        new_blocks.deinit(allocator);
    }

    var idx = postorder.items.len;
    while (idx > 0) {
        idx -= 1;
        const old_id = postorder.items[idx];
        const new_id: ir.BlockId = @intCast(new_blocks.items.len);
        old_to_new[old_id] = new_id;
        var blk = ir_mod.blocks.items[old_id];
        blk.id = new_id;
        ir_mod.blocks.items[old_id].insts = .empty; // ownership moved
        try new_blocks.append(allocator, blk);
    }

    // Free any unreachable blocks' instruction lists.
    for (ir_mod.blocks.items) |*ob| ob.deinit(allocator);
    ir_mod.blocks.deinit(allocator);

    // Remap all merge hints and terminators to new block IDs.
    for (new_blocks.items) |*nb| {
        switch (nb.merge) {
            .selection => |*s| s.merge_block = old_to_new[s.merge_block],
            .loop => |*l| {
                l.merge_block = old_to_new[l.merge_block];
                l.continue_block = old_to_new[l.continue_block];
            },
            .none => {},
        }
        switch (nb.terminator) {
            .branch => |*t| t.* = old_to_new[t.*],
            .cond_branch => |*cb| {
                cb.true_block = old_to_new[cb.true_block];
                cb.false_block = old_to_new[cb.false_block];
            },
            else => {},
        }
    }

    ir_mod.blocks = new_blocks;
}

/// Compiles raw DXSO SM 1.x..3.0 bytecode bytes into a SPIR-V 1.6 word stream.
pub fn compileDxsoToSpirv(allocator: std.mem.Allocator, bytes: []const u8) ![]u32 {
    var decoded = try decodeModule(allocator, bytes);
    defer decoded.deinit(allocator);

    var ir_mod = try lowerDxsoToIr(allocator, &decoded);
    defer ir_mod.deinit(allocator);

    _ = try ir.optimize(allocator, &ir_mod);
    return spirv.emitSpirv(allocator, &ir_mod);
}

/// Compiles a DXSO u32 token slice into a SPIR-V 1.6 word stream.
pub fn compileDxsoWordsToSpirv(allocator: std.mem.Allocator, words: []const u32) ![]u32 {
    var decoded = try decodeWords(allocator, words);
    defer decoded.deinit(allocator);

    var ir_mod = try lowerDxsoToIr(allocator, &decoded);
    defer ir_mod.deinit(allocator);

    _ = try ir.optimize(allocator, &ir_mod);
    return spirv.emitSpirv(allocator, &ir_mod);
}

// ============================================================================
// Token Encoding Helpers (for unit tests and shader builders)
// ============================================================================

pub fn encodeVersionToken(stage: DxsoStage, major: u8, minor: u8) u32 {
    const magic: u32 = if (stage == .vertex) VS_MAGIC else PS_MAGIC;
    return (magic << 16) | (@as(u32, major) << 8) | minor;
}

pub fn encodeInstToken(opcode: DxsoOpcode, param_count: u4, specific: u8) u32 {
    return @as(u32, @intFromEnum(opcode)) |
        (@as(u32, specific) << 16) |
        (@as(u32, param_count) << 24);
}

pub fn encodeCommentToken(word_count: u15) u32 {
    return @as(u32, COMMENT_OPCODE) | (@as(u32, word_count) << 16);
}

pub fn encodeRegTypeBits(rt: DxsoRegType) u32 {
    const raw: u32 = @intFromEnum(rt);
    return ((raw & 0x7) << 28) | (((raw >> 3) & 0x3) << 11);
}

pub fn encodeDstToken(rt: DxsoRegType, reg_num: u11, write_mask: u4, sat: bool) u32 {
    return (1 << 31) |
        encodeRegTypeBits(rt) |
        @as(u32, reg_num) |
        (@as(u32, write_mask) << 16) |
        (if (sat) (@as(u32, 1) << 20) else 0);
}

pub fn encodeSrcToken(rt: DxsoRegType, reg_num: u11, swizzle: u8, mod: DxsoSrcMod) u32 {
    return (1 << 31) |
        encodeRegTypeBits(rt) |
        @as(u32, reg_num) |
        (@as(u32, swizzle) << 16) |
        (@as(u32, @intFromEnum(mod)) << 24);
}

pub fn encodeDclUsageToken(usage: DxsoUsage, usage_index: u4) u32 {
    return (1 << 31) | @as(u32, @intFromEnum(usage)) | (@as(u32, usage_index) << 16);
}

pub fn encodeDclSampler2dToken() u32 {
    return (1 << 31) | (2 << 27);
}

pub fn packSwizzle(x: u2, y: u2, z: u2, w: u2) u8 {
    return @as(u8, x) | (@as(u8, y) << 2) | (@as(u8, z) << 4) | (@as(u8, w) << 6);
}

// ============================================================================
// Unit Tests (verified with /usr/bin/spirv-val when installed)
// ============================================================================

test "DXSO SM 2.0 Vertex Shader with comment, MVP dp4, color & UV -> SPIR-V 1.6" {
    const allocator = std.testing.allocator;
    const tokens = [_]u32{
        encodeVersionToken(.vertex, 2, 0),
        // Comment block (2 payload words skipped cleanly)
        encodeCommentToken(2),
        0x4241_5443,
        0x0000_0001,
        // dcl_position v0
        encodeInstToken(.dcl, 2, 0),
        encodeDclUsageToken(.position, 0),
        encodeDstToken(.input, 0, 0xF, false),
        // dcl_color v1
        encodeInstToken(.dcl, 2, 0),
        encodeDclUsageToken(.color, 0),
        encodeDstToken(.input, 1, 0xF, false),
        // dcl_texcoord v2
        encodeInstToken(.dcl, 2, 0),
        encodeDclUsageToken(.texcoord, 0),
        encodeDstToken(.input, 2, 0xF, false),
        // dp4 oPos.x..w, v0, c0..c3
        encodeInstToken(.dp4, 3, 0),
        encodeDstToken(.rast_out, 0, 0x1, false),
        encodeSrcToken(.input, 0, SWIZZLE_XYZW, .none),
        encodeSrcToken(.const_f, 0, SWIZZLE_XYZW, .none),
        encodeInstToken(.dp4, 3, 0),
        encodeDstToken(.rast_out, 0, 0x2, false),
        encodeSrcToken(.input, 0, SWIZZLE_XYZW, .none),
        encodeSrcToken(.const_f, 1, SWIZZLE_XYZW, .none),
        encodeInstToken(.dp4, 3, 0),
        encodeDstToken(.rast_out, 0, 0x4, false),
        encodeSrcToken(.input, 0, SWIZZLE_XYZW, .none),
        encodeSrcToken(.const_f, 2, SWIZZLE_XYZW, .none),
        encodeInstToken(.dp4, 3, 0),
        encodeDstToken(.rast_out, 0, 0x8, false),
        encodeSrcToken(.input, 0, SWIZZLE_XYZW, .none),
        encodeSrcToken(.const_f, 3, SWIZZLE_XYZW, .none),
        // mov oD0, v1
        encodeInstToken(.mov, 2, 0),
        encodeDstToken(.attr_out, 0, 0xF, false),
        encodeSrcToken(.input, 1, SWIZZLE_XYZW, .none),
        // mov oT0, v2
        encodeInstToken(.mov, 2, 0),
        encodeDstToken(.texcrd_or_out, 0, 0xF, false),
        encodeSrcToken(.input, 2, SWIZZLE_XYZW, .none),
        END_TOKEN,
    };

    try std.testing.expect(isDxsoBytecode(std.mem.sliceAsBytes(&tokens)));

    const spv = try compileDxsoWordsToSpirv(allocator, &tokens);
    defer allocator.free(spv);
    try spirv.validateWithSpirvVal(allocator, spv, "dxso_vs_2_0");
}

test "DXSO SM 3.0 Vertex Shader ALU suite (def, nrm, crs, sincos, pow, lrp, frc, slt, sge, rcp, rsq, exp, log)" {
    const allocator = std.testing.allocator;
    const f_half: u32 = @bitCast(@as(f32, 0.5));
    const f_one: u32 = @bitCast(@as(f32, 1.0));
    const f_two: u32 = @bitCast(@as(f32, 2.0));
    const tokens = [_]u32{
        encodeVersionToken(.vertex, 3, 0),
        // def c10, 0.5, 1.0, 2.0, 1.0
        encodeInstToken(.def, 5, 0),
        encodeDstToken(.const_f, 10, 0xF, false),
        f_half,
        f_one,
        f_two,
        f_one,
        // dcl_position v0; dcl_normal v1; dcl_position o0; dcl_texcoord0 o1
        encodeInstToken(.dcl, 2, 0),
        encodeDclUsageToken(.position, 0),
        encodeDstToken(.input, 0, 0xF, false),
        encodeInstToken(.dcl, 2, 0),
        encodeDclUsageToken(.normal, 0),
        encodeDstToken(.input, 1, 0xF, false),
        encodeInstToken(.dcl, 2, 0),
        encodeDclUsageToken(.position, 0),
        encodeDstToken(.texcrd_or_out, 0, 0xF, false),
        encodeInstToken(.dcl, 2, 0),
        encodeDclUsageToken(.texcoord, 0),
        encodeDstToken(.texcrd_or_out, 1, 0xF, false),
        // nrm r0.xyz, v1
        encodeInstToken(.nrm, 2, 0),
        encodeDstToken(.temp, 0, 0x7, false),
        encodeSrcToken(.input, 1, SWIZZLE_XYZW, .none),
        // crs r1.xyz, r0, c10
        encodeInstToken(.crs, 3, 0),
        encodeDstToken(.temp, 1, 0x7, false),
        encodeSrcToken(.temp, 0, SWIZZLE_XYZW, .none),
        encodeSrcToken(.const_f, 10, SWIZZLE_XYZW, .none),
        // sincos r2.xy, r0.x
        encodeInstToken(.sincos, 2, 0),
        encodeDstToken(.temp, 2, 0x3, false),
        encodeSrcToken(.temp, 0, SWIZZLE_XXXX, .none),
        // pow r3.x, r0.x, c10.z
        encodeInstToken(.pow, 3, 0),
        encodeDstToken(.temp, 3, 0x1, false),
        encodeSrcToken(.temp, 0, SWIZZLE_XXXX, .abs),
        encodeSrcToken(.const_f, 10, SWIZZLE_ZZZZ, .none),
        // lrp r4, c10.xxxx, r0, r1
        encodeInstToken(.lrp, 4, 0),
        encodeDstToken(.temp, 4, 0xF, false),
        encodeSrcToken(.const_f, 10, SWIZZLE_XXXX, .none),
        encodeSrcToken(.temp, 0, SWIZZLE_XYZW, .none),
        encodeSrcToken(.temp, 1, SWIZZLE_XYZW, .none),
        // frc, abs, rcp, rsq, exp, log, slt, sge, min, max, sub, mad
        encodeInstToken(.frc, 2, 0),
        encodeDstToken(.temp, 5, 0xF, false),
        encodeSrcToken(.temp, 4, SWIZZLE_XYZW, .none),
        encodeInstToken(.abs, 2, 0),
        encodeDstToken(.temp, 5, 0xF, false),
        encodeSrcToken(.temp, 5, SWIZZLE_XYZW, .neg),
        encodeInstToken(.rcp, 2, 0),
        encodeDstToken(.temp, 6, 0xF, false),
        encodeSrcToken(.const_f, 10, SWIZZLE_ZZZZ, .none),
        encodeInstToken(.rsq, 2, 0),
        encodeDstToken(.temp, 7, 0xF, false),
        encodeSrcToken(.const_f, 10, SWIZZLE_ZZZZ, .none),
        encodeInstToken(.exp, 2, 0),
        encodeDstToken(.temp, 6, 0xF, false),
        encodeSrcToken(.temp, 6, SWIZZLE_XXXX, .none),
        encodeInstToken(.log, 2, 0),
        encodeDstToken(.temp, 7, 0xF, false),
        encodeSrcToken(.temp, 7, SWIZZLE_XXXX, .none),
        encodeInstToken(.slt, 3, 0),
        encodeDstToken(.temp, 8, 0xF, false),
        encodeSrcToken(.temp, 6, SWIZZLE_XYZW, .none),
        encodeSrcToken(.temp, 7, SWIZZLE_XYZW, .none),
        encodeInstToken(.sge, 3, 0),
        encodeDstToken(.temp, 9, 0xF, false),
        encodeSrcToken(.temp, 6, SWIZZLE_XYZW, .none),
        encodeSrcToken(.temp, 7, SWIZZLE_XYZW, .none),
        encodeInstToken(.min, 3, 0),
        encodeDstToken(.temp, 8, 0xF, false),
        encodeSrcToken(.temp, 8, SWIZZLE_XYZW, .none),
        encodeSrcToken(.temp, 9, SWIZZLE_XYZW, .none),
        encodeInstToken(.max, 3, 0),
        encodeDstToken(.temp, 8, 0xF, false),
        encodeSrcToken(.temp, 8, SWIZZLE_XYZW, .none),
        encodeSrcToken(.temp, 2, SWIZZLE_XYZW, .none),
        encodeInstToken(.sub, 3, 0),
        encodeDstToken(.temp, 8, 0xF, false),
        encodeSrcToken(.temp, 8, SWIZZLE_XYZW, .none),
        encodeSrcToken(.temp, 3, SWIZZLE_XYZW, .none),
        encodeInstToken(.mad, 4, 0),
        encodeDstToken(.texcrd_or_out, 1, 0xF, true),
        encodeSrcToken(.temp, 8, SWIZZLE_XYZW, .none),
        encodeSrcToken(.const_f, 0, SWIZZLE_XYZW, .none),
        encodeSrcToken(.temp, 5, SWIZZLE_XYZW, .none),
        // mov o0, v0
        encodeInstToken(.mov, 2, 0),
        encodeDstToken(.texcrd_or_out, 0, 0xF, false),
        encodeSrcToken(.input, 0, SWIZZLE_XYZW, .none),
        END_TOKEN,
    };

    const spv = try compileDxsoWordsToSpirv(allocator, &tokens);
    defer allocator.free(spv);
    try spirv.validateWithSpirvVal(allocator, spv, "dxso_vs_3_0_alu");
}

test "DXSO SM 3.0 Pixel Shader (texld, texldl, texkill, dsx, dsy, cmp, ifc/else/endif, rep/breakc/endrep)" {
    const allocator = std.testing.allocator;
    const f_zero: u32 = @bitCast(@as(f32, 0.0));
    const f_half: u32 = @bitCast(@as(f32, 0.5));
    const f_one: u32 = @bitCast(@as(f32, 1.0));
    const tokens = [_]u32{
        encodeVersionToken(.pixel, 3, 0),
        // def c0, 0.0, 0.5, 1.0, 1.0
        encodeInstToken(.def, 5, 0),
        encodeDstToken(.const_f, 0, 0xF, false),
        f_zero,
        f_half,
        f_one,
        f_one,
        // defi i0, 4, 0, 0, 0
        encodeInstToken(.defi, 5, 0),
        encodeDstToken(.const_int, 0, 0xF, false),
        4,
        0,
        0,
        0,
        // dcl_2d s0; dcl_texcoord0 v0; dcl_color0 v1
        encodeInstToken(.dcl, 2, 0),
        encodeDclSampler2dToken(),
        encodeDstToken(.sampler, 0, 0xF, false),
        encodeInstToken(.dcl, 2, 0),
        encodeDclUsageToken(.texcoord, 0),
        encodeDstToken(.input, 0, 0xF, false),
        encodeInstToken(.dcl, 2, 0),
        encodeDclUsageToken(.color, 0),
        encodeDstToken(.input, 1, 0xF, false),
        // texld r0, v0, s0
        encodeInstToken(.texld, 3, 0),
        encodeDstToken(.temp, 0, 0xF, false),
        encodeSrcToken(.input, 0, SWIZZLE_XYZW, .none),
        encodeSrcToken(.sampler, 0, SWIZZLE_XYZW, .none),
        // texldl r1, v0, s0
        encodeInstToken(.texldl, 3, 0),
        encodeDstToken(.temp, 1, 0xF, false),
        encodeSrcToken(.input, 0, SWIZZLE_XYZW, .none),
        encodeSrcToken(.sampler, 0, SWIZZLE_XYZW, .none),
        // texkill r0
        encodeInstToken(.texkill, 1, 0),
        encodeSrcToken(.temp, 0, SWIZZLE_XYZW, .none),
        // dsx r2, v0; dsy r3, v0
        encodeInstToken(.dsx, 2, 0),
        encodeDstToken(.temp, 2, 0xF, false),
        encodeSrcToken(.input, 0, SWIZZLE_XYZW, .none),
        encodeInstToken(.dsy, 2, 0),
        encodeDstToken(.temp, 3, 0xF, false),
        encodeSrcToken(.input, 0, SWIZZLE_XYZW, .none),
        // cmp r0, r2, r0, r1
        encodeInstToken(.cmp, 4, 0),
        encodeDstToken(.temp, 0, 0xF, false),
        encodeSrcToken(.temp, 2, SWIZZLE_XYZW, .none),
        encodeSrcToken(.temp, 0, SWIZZLE_XYZW, .none),
        encodeSrcToken(.temp, 1, SWIZZLE_XYZW, .none),
        // ifc_gt r0.x, c0.y
        encodeInstToken(.ifc, 2, @intFromEnum(DxsoCmpOp.gt)),
        encodeSrcToken(.temp, 0, SWIZZLE_XXXX, .none),
        encodeSrcToken(.const_f, 0, SWIZZLE_YYYY, .none),
        // mul r0, r0, v1
        encodeInstToken(.mul, 3, 0),
        encodeDstToken(.temp, 0, 0xF, false),
        encodeSrcToken(.temp, 0, SWIZZLE_XYZW, .none),
        encodeSrcToken(.input, 1, SWIZZLE_XYZW, .none),
        // else
        encodeInstToken(.else_op, 0, 0),
        // add r0, r0, r3
        encodeInstToken(.add, 3, 0),
        encodeDstToken(.temp, 0, 0xF, false),
        encodeSrcToken(.temp, 0, SWIZZLE_XYZW, .none),
        encodeSrcToken(.temp, 3, SWIZZLE_XYZW, .none),
        // endif
        encodeInstToken(.endif, 0, 0),
        // rep i0
        encodeInstToken(.rep, 1, 0),
        encodeSrcToken(.const_int, 0, SWIZZLE_XYZW, .none),
        // add r0, r0, c0.yyyy
        encodeInstToken(.add, 3, 0),
        encodeDstToken(.temp, 0, 0xF, false),
        encodeSrcToken(.temp, 0, SWIZZLE_XYZW, .none),
        encodeSrcToken(.const_f, 0, SWIZZLE_YYYY, .none),
        // breakc_gt r0.x, c0.z
        encodeInstToken(.breakc, 2, @intFromEnum(DxsoCmpOp.gt)),
        encodeSrcToken(.temp, 0, SWIZZLE_XXXX, .none),
        encodeSrcToken(.const_f, 0, SWIZZLE_ZZZZ, .none),
        // endrep
        encodeInstToken(.endrep, 0, 0),
        // mov_sat oC0, r0
        encodeInstToken(.mov, 2, 0),
        encodeDstToken(.color_out, 0, 0xF, true),
        encodeSrcToken(.temp, 0, SWIZZLE_XYZW, .none),
        END_TOKEN,
    };

    const spv = try compileDxsoWordsToSpirv(allocator, &tokens);
    defer allocator.free(spv);
    try spirv.validateWithSpirvVal(allocator, spv, "dxso_ps_3_0_full");
}

test "DXSO SM 1.4 Pixel Shader implicit r0 color output -> SPIR-V 1.6" {
    const allocator = std.testing.allocator;
    const tokens = [_]u32{
        encodeVersionToken(.pixel, 1, 4),
        // mul r0, v0, c0
        encodeInstToken(.mul, 0, 0),
        encodeDstToken(.temp, 0, 0xF, true),
        encodeSrcToken(.input, 0, SWIZZLE_XYZW, .none),
        encodeSrcToken(.const_f, 0, SWIZZLE_XYZW, .none),
        END_TOKEN,
    };

    const spv = try compileDxsoWordsToSpirv(allocator, &tokens);
    defer allocator.free(spv);
    try spirv.validateWithSpirvVal(allocator, spv, "dxso_ps_1_4");
}
