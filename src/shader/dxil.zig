// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// DXBC `DXIL` chunk + LLVM 3.7 bitcode container/block/abbrev/record decoder
// and DXIL-to-Bitters-IR -> SPIR-V 1.6 compiler built from scratch in Zig.

const std = @import("std");
const dxbc = @import("dxbc.zig");
const ir = @import("ir.zig");
const spirv = @import("spirv.zig");

pub const DXIL_FOURCC: [4]u8 = .{ 'D', 'X', 'I', 'L' };
pub const DXIL_MAGIC: u32 = 0x4C49_5844; // "DXIL" little-endian
pub const BITCODE_WRAPPER_MAGIC: u32 = 0x0B17_C0DE;
pub const LLVM_IR_MAGIC: [4]u8 = .{ 'B', 'C', 0xC0, 0xDE };

pub const DxilError = error{
    TooShort,
    InvalidMagic,
    MissingDxilChunk,
    InvalidDxilHeader,
    InvalidBitcodeMagic,
    UnexpectedEndOfBitstream,
    InvalidAbbrevId,
    InvalidAbbrevEncoding,
    UnsupportedBlockDepth,
    InvalidTypeId,
    InvalidValueId,
    InvalidConstant,
    UnsupportedStage,
    MissingEntryPoint,
    UnsupportedOpcode,
    OutOfMemory,
};

/// DXIL program header stored at the start of the DXBC `DXIL` chunk.
pub const DxilProgramHeader = struct {
    program_version: u32,
    size_in_uint32: u32,
    dxil_magic: u32,
    dxil_version: u32,
    bitcode_offset: u32,
    bitcode_size: u32,

    pub fn programType(self: DxilProgramHeader) dxbc.ProgramType {
        return @enumFromInt((self.program_version >> 16) & 0xFFFF);
    }

    pub fn majorVersion(self: DxilProgramHeader) u32 {
        return (self.program_version >> 4) & 0xF;
    }

    pub fn minorVersion(self: DxilProgramHeader) u32 {
        return self.program_version & 0xF;
    }
};

/// LLVM 3.7 standard block IDs.
pub const BlockId = struct {
    pub const BLOCKINFO: u32 = 0;
    pub const MODULE: u32 = 8;
    pub const PARAMATTR: u32 = 9;
    pub const PARAMATTR_GROUP: u32 = 10;
    pub const CONSTANTS: u32 = 11;
    pub const FUNCTION: u32 = 12;
    pub const VALUE_SYMTAB: u32 = 14;
    pub const METADATA: u32 = 15;
    pub const METADATA_ATTACHMENT: u32 = 16;
    pub const TYPE_NEW: u32 = 17;
    pub const USELIST: u32 = 18;
};

/// Built-in LLVM bitstream abbrev IDs.
pub const BuiltinAbbrev = struct {
    pub const END_BLOCK: u32 = 0;
    pub const ENTER_SUBBLOCK: u32 = 1;
    pub const DEFINE_ABBREV: u32 = 2;
    pub const UNABBREV_RECORD: u32 = 3;
};

/// LLVM 3.7 `MODULE_BLOCK` record codes.
pub const ModuleCode = struct {
    pub const VERSION: u32 = 1;
    pub const TRIPLE: u32 = 2;
    pub const DATALAYOUT: u32 = 3;
    pub const GLOBALVAR: u32 = 7;
    pub const FUNCTION: u32 = 8;
};

/// LLVM 3.7 `TYPE_BLOCK_ID_NEW` record codes.
pub const TypeCode = struct {
    pub const NUMENTRY: u32 = 1;
    pub const VOID: u32 = 2;
    pub const FLOAT: u32 = 3;
    pub const DOUBLE: u32 = 4;
    pub const LABEL: u32 = 5;
    pub const OPAQUE: u32 = 6;
    pub const INTEGER: u32 = 7;
    pub const POINTER: u32 = 8;
    pub const FUNCTION_OLD: u32 = 9;
    pub const HALF: u32 = 10;
    pub const ARRAY: u32 = 11;
    pub const VECTOR: u32 = 12;
    pub const METADATA: u32 = 16;
    pub const STRUCT_ANON: u32 = 18;
    pub const STRUCT_NAME: u32 = 19;
    pub const STRUCT_NAMED: u32 = 20;
    pub const FUNCTION: u32 = 21;
};

/// LLVM 3.7 `CONSTANTS_BLOCK` record codes.
pub const ConstCode = struct {
    pub const SETTYPE: u32 = 1;
    pub const NULL: u32 = 2;
    pub const UNDEF: u32 = 3;
    pub const INTEGER: u32 = 4;
    pub const WIDE_INTEGER: u32 = 5;
    pub const FLOAT: u32 = 6;
    pub const AGGREGATE: u32 = 7;
    pub const STRING: u32 = 8;
    pub const CSTRING: u32 = 9;
    pub const DATA: u32 = 22;
};

/// LLVM 3.7 `FUNCTION_BLOCK` record codes.
pub const FuncCode = struct {
    pub const DECLAREBLOCKS: u32 = 1;
    pub const INST_BINOP: u32 = 2;
    pub const INST_CAST: u32 = 3;
    pub const INST_GEP_OLD: u32 = 4;
    pub const INST_SELECT: u32 = 5;
    pub const INST_EXTRACTELT: u32 = 6;
    pub const INST_INSERTELT: u32 = 7;
    pub const INST_SHUFFLEVEC: u32 = 8;
    pub const INST_CMP: u32 = 9;
    pub const INST_RET: u32 = 10;
    pub const INST_BR: u32 = 11;
    pub const INST_SWITCH: u32 = 12;
    pub const INST_UNREACHABLE: u32 = 15;
    pub const INST_PHI: u32 = 16;
    pub const INST_ALLOCA: u32 = 19;
    pub const INST_LOAD: u32 = 20;
    pub const INST_STORE_OLD: u32 = 24;
    pub const INST_EXTRACTVAL: u32 = 26;
    pub const INST_INSERTVAL: u32 = 27;
    pub const INST_CMP2: u32 = 28;
    pub const INST_VSELECT: u32 = 29;
    pub const INST_INBOUNDS_GEP_OLD: u32 = 30;
    pub const INST_CALL: u32 = 34;
    pub const INST_GEP: u32 = 43;
    pub const INST_STORE: u32 = 44;
};

/// LLVM 3.7 `VALUE_SYMTAB_BLOCK` record codes.
pub const SymtabCode = struct {
    pub const ENTRY: u32 = 1;
    pub const BBENTRY: u32 = 2;
};

/// LLVM 3.7 `METADATA_BLOCK` record codes.
pub const MetadataCode = struct {
    pub const STRING: u32 = 1;
    pub const VALUE: u32 = 2;
    pub const NODE: u32 = 3;
    pub const NAME: u32 = 4;
    pub const DISTINCT_NODE: u32 = 5;
    pub const KIND: u32 = 6;
    pub const NAMED_NODE: u32 = 10;
};

/// LLVM 3.7 binary opcode numbers inside `FUNC_CODE_INST_BINOP`.
pub const LlvmBinOp = struct {
    pub const ADD: u32 = 0; // add / fadd
    pub const SUB: u32 = 1; // sub / fsub
    pub const MUL: u32 = 2; // mul / fmul
    pub const UDIV: u32 = 3;
    pub const SDIV: u32 = 4; // sdiv / fdiv
    pub const UREM: u32 = 5;
    pub const SREM: u32 = 6; // srem / frem
    pub const SHL: u32 = 7;
    pub const LSHR: u32 = 8;
    pub const ASHR: u32 = 9;
    pub const AND: u32 = 10;
    pub const OR: u32 = 11;
    pub const XOR: u32 = 12;
};

/// LLVM 3.7 cast opcode numbers inside `FUNC_CODE_INST_CAST`.
pub const LlvmCastOp = struct {
    pub const TRUNC: u32 = 0;
    pub const ZEXT: u32 = 1;
    pub const SEXT: u32 = 2;
    pub const FPTOUI: u32 = 3;
    pub const FPTOSI: u32 = 4;
    pub const UITOFP: u32 = 5;
    pub const SITOFP: u32 = 6;
    pub const FPTRUNC: u32 = 7;
    pub const FPEXT: u32 = 8;
    pub const PTRTOINT: u32 = 9;
    pub const INTTOPTR: u32 = 10;
    pub const BITCAST: u32 = 11;
};

/// LLVM 3.7 comparison predicates inside `FUNC_CODE_INST_CMP2`.
pub const LlvmCmpPred = struct {
    // FCmp (0..15)
    pub const FCMP_FALSE: u32 = 0;
    pub const FCMP_OEQ: u32 = 1;
    pub const FCMP_OGT: u32 = 2;
    pub const FCMP_OGE: u32 = 3;
    pub const FCMP_OLT: u32 = 4;
    pub const FCMP_OLE: u32 = 5;
    pub const FCMP_ONE: u32 = 6;
    pub const FCMP_ORD: u32 = 7;
    pub const FCMP_UNO: u32 = 8;
    pub const FCMP_UEQ: u32 = 9;
    pub const FCMP_UGT: u32 = 10;
    pub const FCMP_UGE: u32 = 11;
    pub const FCMP_ULT: u32 = 12;
    pub const FCMP_ULE: u32 = 13;
    pub const FCMP_UNE: u32 = 14;
    pub const FCMP_TRUE: u32 = 15;
    // ICmp (32..41)
    pub const ICMP_EQ: u32 = 32;
    pub const ICMP_NE: u32 = 33;
    pub const ICMP_UGT: u32 = 34;
    pub const ICMP_UGE: u32 = 35;
    pub const ICMP_ULT: u32 = 36;
    pub const ICMP_ULE: u32 = 37;
    pub const ICMP_SGT: u32 = 38;
    pub const ICMP_SGE: u32 = 39;
    pub const ICMP_SLT: u32 = 40;
    pub const ICMP_SLE: u32 = 41;
};

/// Public DXIL `dx.op.*` intrinsic opcode numbers (Microsoft DXIL specification).
pub const DxOp = struct {
    pub const LOAD_INPUT: u32 = 4;
    pub const STORE_OUTPUT: u32 = 5;
    pub const FABS: u32 = 6;
    pub const SATURATE: u32 = 7;
    pub const COS: u32 = 12;
    pub const SIN: u32 = 13;
    pub const EXP: u32 = 21;
    pub const FRC: u32 = 22;
    pub const LOG: u32 = 23;
    pub const SQRT: u32 = 24;
    pub const RSQRT: u32 = 25;
    pub const ROUND_NE: u32 = 26;
    pub const ROUND_NI: u32 = 27;
    pub const ROUND_PI: u32 = 28;
    pub const ROUND_Z: u32 = 29;
    pub const FMAX: u32 = 35;
    pub const FMIN: u32 = 36;
    pub const IMAX: u32 = 37;
    pub const IMIN: u32 = 38;
    pub const UMAX: u32 = 39;
    pub const UMIN: u32 = 40;
    pub const FMA: u32 = 47;
    pub const DOT2: u32 = 54;
    pub const DOT3: u32 = 55;
    pub const DOT4: u32 = 56;
    pub const CREATE_HANDLE: u32 = 57;
    pub const CBUFFER_LOAD: u32 = 58;
    pub const CBUFFER_LOAD_LEGACY: u32 = 59;
    pub const SAMPLE: u32 = 60;
    pub const SAMPLE_BIAS: u32 = 61;
    pub const SAMPLE_LEVEL: u32 = 62;
    pub const SAMPLE_GRAD: u32 = 63;
    pub const SAMPLE_CMP: u32 = 64;
    pub const SAMPLE_CMP_LEVEL_ZERO: u32 = 65;
    pub const TEXTURE_LOAD: u32 = 66;
    pub const TEXTURE_STORE: u32 = 67;
    pub const BUFFER_LOAD: u32 = 68;
    pub const BUFFER_STORE: u32 = 69;
    pub const GET_DIMENSIONS: u32 = 72;
    pub const DISCARD: u32 = 82;
    pub const DERIV_COARSE_X: u32 = 83;
    pub const DERIV_COARSE_Y: u32 = 84;
    pub const DERIV_FINE_X: u32 = 85;
    pub const DERIV_FINE_Y: u32 = 86;
    pub const THREAD_ID: u32 = 93;
    pub const GROUP_ID: u32 = 94;
    pub const THREAD_ID_IN_GROUP: u32 = 95;
    pub const FLATTENED_THREAD_ID_IN_GROUP: u32 = 96;
    pub const RAW_BUFFER_LOAD: u32 = 139;
    pub const RAW_BUFFER_STORE: u32 = 140;
    pub const ANNOTATE_HANDLE: u32 = 216;
    pub const CREATE_HANDLE_FROM_BINDING: u32 = 217;
};

/// DXIL resource class values used in `dx.op.createHandle` / `dx.resources`.
pub const DxResourceClass = enum(u32) {
    srv = 0,
    uav = 1,
    cbv = 2,
    sampler = 3,
    _,
};

// ============================================================================
// LSB-first LLVM Bitstream Reader
// ============================================================================

pub const BitReader = struct {
    data: []const u8,
    bit_pos: usize = 0,

    pub fn init(data: []const u8) BitReader {
        return .{ .data = data, .bit_pos = 0 };
    }

    pub fn remainingBits(self: *const BitReader) usize {
        const total = self.data.len * 8;
        return if (self.bit_pos >= total) 0 else total - self.bit_pos;
    }

    pub fn readBits(self: *BitReader, count: u6) DxilError!u64 {
        if (count == 0) return 0;
        if (self.remainingBits() < count) return error.UnexpectedEndOfBitstream;

        var result: u64 = 0;
        var shift: u6 = 0;
        var rem: usize = count;
        while (rem > 0) {
            const byte_idx = self.bit_pos >> 3;
            const bit_off: u3 = @truncate(self.bit_pos & 7);
            const avail: usize = 8 - @as(usize, bit_off);
            const take: usize = @min(rem, avail);
            const mask: u8 = if (take == 8) 0xFF else (@as(u8, 1) << @intCast(take)) - 1;
            const chunk: u64 = (self.data[byte_idx] >> bit_off) & mask;
            result |= chunk << shift;
            self.bit_pos += take;
            shift +%= @intCast(take);
            rem -= take;
        }
        return result;
    }

    pub fn readBits32(self: *BitReader, count: u6) DxilError!u32 {
        return @truncate(try self.readBits(count));
    }

    pub fn readVbr(self: *BitReader, width: u6) DxilError!u64 {
        if (width < 2 or width > 32) return error.InvalidAbbrevEncoding;
        const data_bits: u6 = width - 1;
        const cont_mask: u64 = @as(u64, 1) << data_bits;
        const val_mask: u64 = cont_mask - 1;
        var result: u64 = 0;
        var shift: u7 = 0;
        while (true) {
            const piece = try self.readBits(width);
            if (shift < 64) {
                result |= (piece & val_mask) << @intCast(shift);
            }
            if ((piece & cont_mask) == 0) return result;
            shift += data_bits;
            if (shift >= 70) return error.InvalidAbbrevEncoding;
        }
    }

    pub fn align32(self: *BitReader) DxilError!void {
        const rem = self.bit_pos & 31;
        if (rem != 0) {
            const skip = 32 - rem;
            if (self.remainingBits() < skip) return error.UnexpectedEndOfBitstream;
            self.bit_pos += skip;
        }
    }

    pub fn decodeChar6(v: u64) u8 {
        const c: u8 = @truncate(v & 0x3F);
        if (c < 26) return 'a' + c;
        if (c < 52) return 'A' + (c - 26);
        if (c < 62) return '0' + (c - 52);
        if (c == 62) return '.';
        return '_';
    }

    pub fn decodeSignedVbr(v: u64) i64 {
        if ((v & 1) == 0) {
            return @bitCast(v >> 1);
        }
        const mag = v >> 1;
        return -@as(i64, @bitCast(mag));
    }
};

// ============================================================================
// LSB-first LLVM Bitstream Writer (for self-contained DXIL unit tests)
// ============================================================================

pub const BitWriter = struct {
    bytes: std.ArrayList(u8) = .empty,
    cur_byte: u8 = 0,
    cur_bits: u4 = 0,

    pub fn deinit(self: *BitWriter, allocator: std.mem.Allocator) void {
        self.bytes.deinit(allocator);
    }

    pub fn writeBits(self: *BitWriter, allocator: std.mem.Allocator, val: u64, count: u6) !void {
        var v = val;
        var rem: usize = count;
        while (rem > 0) {
            const space: usize = 8 - @as(usize, self.cur_bits);
            const take = @min(rem, space);
            const mask: u64 = if (take == 8) 0xFF else (@as(u64, 1) << @intCast(take)) - 1;
            const part: u8 = @truncate(v & mask);
            self.cur_byte |= part << @intCast(self.cur_bits);
            self.cur_bits += @intCast(take);
            v >>= @intCast(take);
            rem -= take;
            if (self.cur_bits == 8) {
                try self.bytes.append(allocator, self.cur_byte);
                self.cur_byte = 0;
                self.cur_bits = 0;
            }
        }
    }

    pub fn writeVbr(self: *BitWriter, allocator: std.mem.Allocator, val_in: u64, width: u6) !void {
        const data_bits: u6 = width - 1;
        const cont_bit: u64 = @as(u64, 1) << data_bits;
        const mask: u64 = cont_bit - 1;
        var v = val_in;
        while (true) {
            const chunk = v & mask;
            v >>= data_bits;
            if (v == 0) {
                try self.writeBits(allocator, chunk, width);
                return;
            }
            try self.writeBits(allocator, chunk | cont_bit, width);
        }
    }

    pub fn align32(self: *BitWriter, allocator: std.mem.Allocator) !void {
        if (self.cur_bits != 0) {
            try self.bytes.append(allocator, self.cur_byte);
            self.cur_byte = 0;
            self.cur_bits = 0;
        }
        while ((self.bytes.items.len & 3) != 0) {
            try self.bytes.append(allocator, 0);
        }
    }

    pub fn enterSubblock(self: *BitWriter, allocator: std.mem.Allocator, cur_abbrev_w: u6, block_id: u32, new_abbrev_w: u6) !usize {
        try self.writeBits(allocator, BuiltinAbbrev.ENTER_SUBBLOCK, cur_abbrev_w);
        try self.writeVbr(allocator, block_id, 8);
        try self.writeVbr(allocator, new_abbrev_w, 4);
        try self.align32(allocator);
        const len_offset = self.bytes.items.len;
        try self.bytes.appendSlice(allocator, &.{ 0, 0, 0, 0 });
        return len_offset;
    }

    pub fn endSubblock(self: *BitWriter, allocator: std.mem.Allocator, cur_abbrev_w: u6, len_offset: usize) !void {
        try self.writeBits(allocator, BuiltinAbbrev.END_BLOCK, cur_abbrev_w);
        try self.align32(allocator);
        const words: u32 = @intCast((self.bytes.items.len - (len_offset + 4)) / 4);
        std.mem.writeInt(u32, self.bytes.items[len_offset..][0..4], words, .little);
    }

    pub fn writeUnabbrevRecord(self: *BitWriter, allocator: std.mem.Allocator, cur_abbrev_w: u6, code: u32, ops: []const u64) !void {
        try self.writeBits(allocator, BuiltinAbbrev.UNABBREV_RECORD, cur_abbrev_w);
        try self.writeVbr(allocator, code, 6);
        try self.writeVbr(allocator, ops.len, 6);
        for (ops) |op| {
            try self.writeVbr(allocator, op, 6);
        }
    }
};

// ============================================================================
// Decoded LLVM 3.7 / DXIL Bitcode Model
// ============================================================================

const AbbrevOpKind = enum {
    literal,
    fixed,
    vbr,
    array,
    char6,
    blob,
};

const AbbrevOp = struct {
    kind: AbbrevOpKind,
    val: u64 = 0,
};

const AbbrevDef = struct {
    ops: std.ArrayList(AbbrevOp) = .empty,

    fn deinit(self: *AbbrevDef, allocator: std.mem.Allocator) void {
        self.ops.deinit(allocator);
    }
};

pub const BitcodeType = union(enum) {
    void_ty,
    float_ty,
    double_ty,
    half_ty,
    label_ty,
    metadata_ty,
    opaque_ty,
    integer: u32,
    pointer: u32,
    vector: struct { count: u32, elem: u32 },
    array: struct { count: u64, elem: u32 },
    struct_ty: struct { name: []const u8, fields: []const u32 },
    function: struct { ret_ty: u32, params: []const u32, is_vararg: bool },

    pub fn isFloat(self: BitcodeType) bool {
        return self == .float_ty or self == .half_ty or self == .double_ty;
    }
};

pub const GlobalFunc = struct {
    type_id: u32,
    is_proto: bool,
    name: []const u8 = "",
    value_id: u32 = 0,
};

pub const ConstantVal = union(enum) {
    zero: u32, // type_id
    undef: u32,
    int_val: struct { ty: u32, val: i64 },
    float_val: struct { ty: u32, val: f32 },
    aggregate: struct { ty: u32, elems: []const u32 },
};

pub const ValueEntry = struct {
    ty: u32 = 0,
    kind: union(enum) {
        global_var,
        function: u32, // index into module.functions
        constant: ConstantVal,
        param: u32,
        inst: u32, // index into func.insts
    },
};

pub const MetadataNode = union(enum) {
    string: []const u8,
    value: struct { ty: u32, val_id: u32 },
    tuple: []const ?u32, // nullable metadata IDs (1-based in bitcode -> 0-based here)
};

pub const NamedMetadata = struct {
    name: []const u8,
    nodes: []const u32,
};

pub const PhiIncoming = struct {
    val_id: u32,
    bb_idx: u32,
};

pub const BcInst = struct {
    bb_idx: u32,
    res_val_id: ?u32,
    res_ty: u32,
    op: union(enum) {
        binop: struct { opcode: u32, lhs: u32, rhs: u32 },
        cast: struct { opcode: u32, src: u32, dst_ty: u32 },
        cmp: struct { pred: u32, lhs: u32, rhs: u32 },
        select: struct { cond: u32, true_val: u32, false_val: u32 },
        call: struct { callee_val_id: u32, args: []const u32 },
        extract_value: struct { agg: u32, index: u32 },
        insert_value: struct { agg: u32, val: u32, index: u32 },
        phi: struct { incomings: []const PhiIncoming },
        br: struct { target_bb: u32 },
        cond_br: struct { cond: u32, true_bb: u32, false_bb: u32 },
        ret: struct { val: ?u32 },
        alloca: struct { elem_ty: u32 },
        load: struct { ptr: u32 },
        store: struct { val: u32, ptr: u32 },
        nop,
    },
};

pub const DecodedFunction = struct {
    func_index: u32,
    num_blocks: u32 = 0,
    first_local_val_id: u32 = 0,
    insts: std.ArrayList(BcInst) = .empty,
    local_values: std.ArrayList(ValueEntry) = .empty,

    pub fn deinit(self: *DecodedFunction, allocator: std.mem.Allocator) void {
        for (self.insts.items) |inst| {
            switch (inst.op) {
                .call => |c| allocator.free(c.args),
                .phi => |p| allocator.free(p.incomings),
                else => {},
            }
        }
        self.insts.deinit(allocator);
        self.local_values.deinit(allocator);
    }
};

pub const DxilResourceInfo = struct {
    class: DxResourceClass,
    id: u32,
    lower_bound: u32,
    range_size: u32,
    space: u32,
    stride_bytes: u32 = 4,
    is_buffer: bool = false,
};

pub const DxilModule = struct {
    header: DxilProgramHeader,
    inputs: []dxbc.SignatureElement,
    outputs: []dxbc.SignatureElement,
    types: std.ArrayList(BitcodeType) = .empty,
    functions: std.ArrayList(GlobalFunc) = .empty,
    global_values: std.ArrayList(ValueEntry) = .empty,
    metadata: std.ArrayList(MetadataNode) = .empty,
    named_metadata: std.ArrayList(NamedMetadata) = .empty,
    defined_funcs: std.ArrayList(DecodedFunction) = .empty,
    resources: std.ArrayList(DxilResourceInfo) = .empty,
    owned_strings: std.ArrayList([]u8) = .empty,
    workgroup_size: [3]u32 = .{ 1, 1, 1 },
    entry_func_val_id: ?u32 = null,

    pub fn deinit(self: *DxilModule, allocator: std.mem.Allocator) void {
        allocator.free(self.inputs);
        allocator.free(self.outputs);
        for (self.types.items) |t| {
            switch (t) {
                .struct_ty => |s| allocator.free(s.fields),
                .function => |f| allocator.free(f.params),
                else => {},
            }
        }
        self.types.deinit(allocator);
        self.functions.deinit(allocator);
        for (self.global_values.items) |gv| {
            if (gv.kind == .constant) {
                if (gv.kind.constant == .aggregate) {
                    allocator.free(gv.kind.constant.aggregate.elems);
                }
            }
        }
        self.global_values.deinit(allocator);
        for (self.metadata.items) |m| {
            if (m == .tuple) allocator.free(m.tuple);
        }
        self.metadata.deinit(allocator);
        for (self.named_metadata.items) |nm| {
            allocator.free(nm.nodes);
        }
        self.named_metadata.deinit(allocator);
        for (self.defined_funcs.items) |*df| df.deinit(allocator);
        self.defined_funcs.deinit(allocator);
        self.resources.deinit(allocator);
        for (self.owned_strings.items) |s| allocator.free(s);
        self.owned_strings.deinit(allocator);
    }

    fn internString(self: *DxilModule, allocator: std.mem.Allocator, bytes: []const u8) ![]const u8 {
        const copy = try allocator.dupe(u8, bytes);
        try self.owned_strings.append(allocator, copy);
        return copy;
    }

    fn getType(self: *const DxilModule, id: u32) BitcodeType {
        if (id < self.types.items.len) return self.types.items[id];
        return .void_ty;
    }

    fn getFunctionName(self: *const DxilModule, val_id: u32) ?[]const u8 {
        if (val_id < self.global_values.items.len) {
            switch (self.global_values.items[val_id].kind) {
                .function => |f_idx| {
                    if (f_idx < self.functions.items.len) return self.functions.items[f_idx].name;
                },
                else => {},
            }
        }
        return null;
    }
};

// ============================================================================
// Bitstream Decoder Implementation
// ============================================================================

const BlockInfoEntry = struct {
    block_id: u32,
    abbrevs: std.ArrayList(AbbrevDef) = .empty,

    fn deinit(self: *BlockInfoEntry, allocator: std.mem.Allocator) void {
        for (self.abbrevs.items) |*a| a.deinit(allocator);
        self.abbrevs.deinit(allocator);
    }
};

const BcDecoder = struct {
    allocator: std.mem.Allocator,
    reader: BitReader,
    mod: *DxilModule,
    block_infos: std.ArrayList(BlockInfoEntry) = .empty,
    next_def_func_cursor: usize = 0,
    pending_struct_name: []const u8 = "",
    pending_md_name: []const u8 = "",

    fn deinit(self: *BcDecoder) void {
        for (self.block_infos.items) |*bi| bi.deinit(self.allocator);
        self.block_infos.deinit(self.allocator);
    }

    fn getOrCreateBlockInfo(self: *BcDecoder, block_id: u32) !*BlockInfoEntry {
        for (self.block_infos.items) |*bi| {
            if (bi.block_id == block_id) return bi;
        }
        try self.block_infos.append(self.allocator, .{ .block_id = block_id });
        return &self.block_infos.items[self.block_infos.items.len - 1];
    }

    fn findBlockInfo(self: *const BcDecoder, block_id: u32) ?*const BlockInfoEntry {
        for (self.block_infos.items) |*bi| {
            if (bi.block_id == block_id) return bi;
        }
        return null;
    }

    fn parseAbbrevDef(self: *BcDecoder) DxilError!AbbrevDef {
        var def = AbbrevDef{};
        errdefer def.deinit(self.allocator);
        const num_ops = try self.reader.readVbr(5);
        var i: u64 = 0;
        while (i < num_ops) : (i += 1) {
            const is_lit = try self.reader.readBits(1);
            if (is_lit != 0) {
                const lit_val = try self.reader.readVbr(8);
                try def.ops.append(self.allocator, .{ .kind = .literal, .val = lit_val });
            } else {
                const enc = try self.reader.readBits(3);
                switch (enc) {
                    1 => { // Fixed
                        const w = try self.reader.readVbr(5);
                        try def.ops.append(self.allocator, .{ .kind = .fixed, .val = w });
                    },
                    2 => { // VBR
                        const w = try self.reader.readVbr(5);
                        try def.ops.append(self.allocator, .{ .kind = .vbr, .val = w });
                    },
                    3 => { // Array (next op is element encoding)
                        try def.ops.append(self.allocator, .{ .kind = .array });
                    },
                    4 => { // Char6
                        try def.ops.append(self.allocator, .{ .kind = .char6 });
                    },
                    5 => { // Blob
                        try def.ops.append(self.allocator, .{ .kind = .blob });
                    },
                    else => return error.InvalidAbbrevEncoding,
                }
            }
        }
        return def;
    }

    fn readAbbrevOpValue(self: *BcDecoder, op: AbbrevOp) DxilError!u64 {
        return switch (op.kind) {
            .literal => op.val,
            .fixed => if (op.val <= 64) try self.reader.readBits(@intCast(op.val)) else return error.InvalidAbbrevEncoding,
            .vbr => if (op.val >= 2 and op.val <= 32) try self.reader.readVbr(@intCast(op.val)) else return error.InvalidAbbrevEncoding,
            .char6 => BitReader.decodeChar6(try self.reader.readBits(6)),
            else => error.InvalidAbbrevEncoding,
        };
    }

    fn readRecord(
        self: *BcDecoder,
        abbrev_id: u32,
        block_id: u32,
        local_abbrevs: []const AbbrevDef,
        out_ops: *std.ArrayList(u64),
    ) DxilError!u32 {
        out_ops.clearRetainingCapacity();
        if (abbrev_id == BuiltinAbbrev.UNABBREV_RECORD) {
            const code: u32 = @truncate(try self.reader.readVbr(6));
            const num_ops = try self.reader.readVbr(6);
            var i: u64 = 0;
            while (i < num_ops) : (i += 1) {
                try out_ops.append(self.allocator, try self.reader.readVbr(6));
            }
            return code;
        }

        const idx = abbrev_id - 4;
        var def_opt: ?*const AbbrevDef = null;
        var bi_count: usize = 0;
        if (self.findBlockInfo(block_id)) |bi| {
            bi_count = bi.abbrevs.items.len;
            if (idx < bi_count) {
                def_opt = &bi.abbrevs.items[idx];
            }
        }
        if (def_opt == null) {
            const loc_idx = idx - bi_count;
            if (loc_idx < local_abbrevs.len) {
                def_opt = &local_abbrevs[loc_idx];
            }
        }
        const def = def_opt orelse return error.InvalidAbbrevId;
        if (def.ops.items.len == 0) return error.InvalidAbbrevId;

        const code: u32 = @truncate(try self.readAbbrevOpValue(def.ops.items[0]));
        var i: usize = 1;
        while (i < def.ops.items.len) : (i += 1) {
            const op = def.ops.items[i];
            switch (op.kind) {
                .array => {
                    if (i + 1 >= def.ops.items.len) return error.InvalidAbbrevEncoding;
                    const elem_op = def.ops.items[i + 1];
                    const len = try self.reader.readVbr(6);
                    var k: u64 = 0;
                    while (k < len) : (k += 1) {
                        try out_ops.append(self.allocator, try self.readAbbrevOpValue(elem_op));
                    }
                    i += 1;
                },
                .blob => {
                    const len = try self.reader.readVbr(6);
                    try self.reader.align32();
                    var k: u64 = 0;
                    while (k < len) : (k += 1) {
                        try out_ops.append(self.allocator, try self.reader.readBits(8));
                    }
                    try self.reader.align32();
                },
                else => {
                    try out_ops.append(self.allocator, try self.readAbbrevOpValue(op));
                },
            }
        }
        return code;
    }

    fn decodeTopLevel(self: *BcDecoder) DxilError!void {
        while (self.reader.remainingBits() >= 2) {
            const id = try self.reader.readBits32(2);
            if (id == BuiltinAbbrev.ENTER_SUBBLOCK) {
                const block_id: u32 = @truncate(try self.reader.readVbr(8));
                const abbrev_w: u6 = @intCast(try self.reader.readVbr(4));
                try self.reader.align32();
                const word_len = try self.reader.readBits32(32);
                const end_bit = self.reader.bit_pos + @as(usize, word_len) * 32;
                if (block_id == BlockId.MODULE) {
                    try self.decodeModuleBlock(abbrev_w, end_bit);
                } else {
                    self.reader.bit_pos = @min(end_bit, self.reader.data.len * 8);
                }
            } else if (id == BuiltinAbbrev.END_BLOCK) {
                try self.reader.align32();
                break;
            } else {
                break;
            }
        }
    }

    fn decodeBlockInfoBlock(self: *BcDecoder, abbrev_w: u6, end_bit: usize) DxilError!void {
        var cur_bid: u32 = 0;
        var ops: std.ArrayList(u64) = .empty;
        defer ops.deinit(self.allocator);
        while (self.reader.bit_pos < end_bit) {
            const id = try self.reader.readBits32(abbrev_w);
            switch (id) {
                BuiltinAbbrev.END_BLOCK => {
                    try self.reader.align32();
                    return;
                },
                BuiltinAbbrev.DEFINE_ABBREV => {
                    const def = try self.parseAbbrevDef();
                    const bi = try self.getOrCreateBlockInfo(cur_bid);
                    try bi.abbrevs.append(self.allocator, def);
                },
                BuiltinAbbrev.UNABBREV_RECORD => {
                    const code = try self.readRecord(id, BlockId.BLOCKINFO, &.{}, &ops);
                    if (code == 1 and ops.items.len >= 1) { // SETBID
                        cur_bid = @truncate(ops.items[0]);
                    }
                },
                else => {
                    _ = try self.readRecord(id, BlockId.BLOCKINFO, &.{}, &ops);
                },
            }
        }
    }

    fn decodeModuleBlock(self: *BcDecoder, abbrev_w: u6, end_bit: usize) DxilError!void {
        var local_abbrevs: std.ArrayList(AbbrevDef) = .empty;
        defer {
            for (local_abbrevs.items) |*a| a.deinit(self.allocator);
            local_abbrevs.deinit(self.allocator);
        }
        var ops: std.ArrayList(u64) = .empty;
        defer ops.deinit(self.allocator);

        while (self.reader.bit_pos < end_bit) {
            const id = try self.reader.readBits32(abbrev_w);
            switch (id) {
                BuiltinAbbrev.END_BLOCK => {
                    try self.reader.align32();
                    return;
                },
                BuiltinAbbrev.ENTER_SUBBLOCK => {
                    const sub_id: u32 = @truncate(try self.reader.readVbr(8));
                    const sub_w: u6 = @intCast(try self.reader.readVbr(4));
                    try self.reader.align32();
                    const word_len = try self.reader.readBits32(32);
                    const sub_end = self.reader.bit_pos + @as(usize, word_len) * 32;
                    switch (sub_id) {
                        BlockId.BLOCKINFO => try self.decodeBlockInfoBlock(sub_w, sub_end),
                        BlockId.TYPE_NEW => try self.decodeTypeBlock(sub_w, sub_end),
                        BlockId.CONSTANTS => try self.decodeConstantsBlock(sub_w, sub_end, null),
                        BlockId.VALUE_SYMTAB => try self.decodeSymtabBlock(sub_w, sub_end),
                        BlockId.METADATA => try self.decodeMetadataBlock(sub_w, sub_end),
                        BlockId.FUNCTION => try self.decodeFunctionBlock(sub_w, sub_end),
                        else => self.reader.bit_pos = @min(sub_end, self.reader.data.len * 8),
                    }
                    if (self.reader.bit_pos < sub_end) {
                        self.reader.bit_pos = @min(sub_end, self.reader.data.len * 8);
                    }
                },
                BuiltinAbbrev.DEFINE_ABBREV => {
                    try local_abbrevs.append(self.allocator, try self.parseAbbrevDef());
                },
                else => {
                    const code = try self.readRecord(id, BlockId.MODULE, local_abbrevs.items, &ops);
                    switch (code) {
                        ModuleCode.GLOBALVAR => {
                            const ty_id: u32 = if (ops.items.len > 0) @truncate(ops.items[0]) else 0;
                            try self.mod.global_values.append(self.allocator, .{
                                .ty = ty_id,
                                .kind = .global_var,
                            });
                        },
                        ModuleCode.FUNCTION => {
                            // [type, callingconv, isproto, linkage, ...]
                            const ty_id: u32 = if (ops.items.len > 0) @truncate(ops.items[0]) else 0;
                            const is_proto: bool = if (ops.items.len > 2) ops.items[2] != 0 else true;
                            const f_idx: u32 = @intCast(self.mod.functions.items.len);
                            const v_id: u32 = @intCast(self.mod.global_values.items.len);
                            try self.mod.functions.append(self.allocator, .{
                                .type_id = ty_id,
                                .is_proto = is_proto,
                                .value_id = v_id,
                            });
                            try self.mod.global_values.append(self.allocator, .{
                                .ty = ty_id,
                                .kind = .{ .function = f_idx },
                            });
                        },
                        else => {},
                    }
                },
            }
        }
    }

    fn decodeTypeBlock(self: *BcDecoder, abbrev_w: u6, end_bit: usize) DxilError!void {
        var local_abbrevs: std.ArrayList(AbbrevDef) = .empty;
        defer {
            for (local_abbrevs.items) |*a| a.deinit(self.allocator);
            local_abbrevs.deinit(self.allocator);
        }
        var ops: std.ArrayList(u64) = .empty;
        defer ops.deinit(self.allocator);

        while (self.reader.bit_pos < end_bit) {
            const id = try self.reader.readBits32(abbrev_w);
            switch (id) {
                BuiltinAbbrev.END_BLOCK => {
                    try self.reader.align32();
                    return;
                },
                BuiltinAbbrev.DEFINE_ABBREV => try local_abbrevs.append(self.allocator, try self.parseAbbrevDef()),
                BuiltinAbbrev.ENTER_SUBBLOCK => {
                    _ = try self.reader.readVbr(8);
                    _ = try self.reader.readVbr(4);
                    try self.reader.align32();
                    const wl = try self.reader.readBits32(32);
                    self.reader.bit_pos = @min(self.reader.bit_pos + @as(usize, wl) * 32, self.reader.data.len * 8);
                },
                else => {
                    const code = try self.readRecord(id, BlockId.TYPE_NEW, local_abbrevs.items, &ops);
                    switch (code) {
                        TypeCode.NUMENTRY => {},
                        TypeCode.VOID => try self.mod.types.append(self.allocator, .void_ty),
                        TypeCode.FLOAT => try self.mod.types.append(self.allocator, .float_ty),
                        TypeCode.DOUBLE => try self.mod.types.append(self.allocator, .double_ty),
                        TypeCode.HALF => try self.mod.types.append(self.allocator, .half_ty),
                        TypeCode.LABEL => try self.mod.types.append(self.allocator, .label_ty),
                        TypeCode.METADATA => try self.mod.types.append(self.allocator, .metadata_ty),
                        TypeCode.OPAQUE => try self.mod.types.append(self.allocator, .opaque_ty),
                        TypeCode.INTEGER => {
                            const bits: u32 = if (ops.items.len > 0) @truncate(ops.items[0]) else 32;
                            try self.mod.types.append(self.allocator, .{ .integer = bits });
                        },
                        TypeCode.POINTER => {
                            const pointee: u32 = if (ops.items.len > 0) @truncate(ops.items[0]) else 0;
                            try self.mod.types.append(self.allocator, .{ .pointer = pointee });
                        },
                        TypeCode.VECTOR => {
                            const count: u32 = if (ops.items.len > 0) @truncate(ops.items[0]) else 4;
                            const elem: u32 = if (ops.items.len > 1) @truncate(ops.items[1]) else 0;
                            try self.mod.types.append(self.allocator, .{ .vector = .{ .count = count, .elem = elem } });
                        },
                        TypeCode.ARRAY => {
                            const count: u64 = if (ops.items.len > 0) ops.items[0] else 0;
                            const elem: u32 = if (ops.items.len > 1) @truncate(ops.items[1]) else 0;
                            try self.mod.types.append(self.allocator, .{ .array = .{ .count = count, .elem = elem } });
                        },
                        TypeCode.STRUCT_NAME => {
                            var tmp: std.ArrayList(u8) = .empty;
                            defer tmp.deinit(self.allocator);
                            for (ops.items) |ch| try tmp.append(self.allocator, @truncate(ch));
                            self.pending_struct_name = try self.mod.internString(self.allocator, tmp.items);
                        },
                        TypeCode.STRUCT_ANON, TypeCode.STRUCT_NAMED => {
                            const start_idx: usize = if (ops.items.len > 0) 1 else 0; // ops[0] = isPacked
                            const fields = try self.allocator.alloc(u32, ops.items.len - start_idx);
                            for (ops.items[start_idx..], 0..) |f, fi| fields[fi] = @truncate(f);
                            const name = if (code == TypeCode.STRUCT_NAMED) self.pending_struct_name else "";
                            self.pending_struct_name = "";
                            try self.mod.types.append(self.allocator, .{
                                .struct_ty = .{ .name = name, .fields = fields },
                            });
                        },
                        TypeCode.FUNCTION, TypeCode.FUNCTION_OLD => {
                            const is_vararg = ops.items.len > 0 and ops.items[0] != 0;
                            const ret_off: usize = if (code == TypeCode.FUNCTION) 1 else 2;
                            const ret_ty: u32 = if (ops.items.len > ret_off) @truncate(ops.items[ret_off]) else 0;
                            const p_start = ret_off + 1;
                            const p_len = if (ops.items.len > p_start) ops.items.len - p_start else 0;
                            const params = try self.allocator.alloc(u32, p_len);
                            for (0..p_len) |pi| params[pi] = @truncate(ops.items[p_start + pi]);
                            try self.mod.types.append(self.allocator, .{
                                .function = .{ .ret_ty = ret_ty, .params = params, .is_vararg = is_vararg },
                            });
                        },
                        else => try self.mod.types.append(self.allocator, .void_ty),
                    }
                },
            }
        }
    }

    fn decodeConstantsBlock(self: *BcDecoder, abbrev_w: u6, end_bit: usize, func_opt: ?*DecodedFunction) DxilError!void {
        var local_abbrevs: std.ArrayList(AbbrevDef) = .empty;
        defer {
            for (local_abbrevs.items) |*a| a.deinit(self.allocator);
            local_abbrevs.deinit(self.allocator);
        }
        var ops: std.ArrayList(u64) = .empty;
        defer ops.deinit(self.allocator);
        var cur_ty: u32 = 0;

        while (self.reader.bit_pos < end_bit) {
            const id = try self.reader.readBits32(abbrev_w);
            switch (id) {
                BuiltinAbbrev.END_BLOCK => {
                    try self.reader.align32();
                    return;
                },
                BuiltinAbbrev.DEFINE_ABBREV => try local_abbrevs.append(self.allocator, try self.parseAbbrevDef()),
                BuiltinAbbrev.ENTER_SUBBLOCK => {
                    _ = try self.reader.readVbr(8);
                    _ = try self.reader.readVbr(4);
                    try self.reader.align32();
                    const wl = try self.reader.readBits32(32);
                    self.reader.bit_pos = @min(self.reader.bit_pos + @as(usize, wl) * 32, self.reader.data.len * 8);
                },
                else => {
                    const code = try self.readRecord(id, BlockId.CONSTANTS, local_abbrevs.items, &ops);
                    if (code == ConstCode.SETTYPE) {
                        if (ops.items.len > 0) cur_ty = @truncate(ops.items[0]);
                        continue;
                    }
                    const cval: ConstantVal = switch (code) {
                        ConstCode.NULL => .{ .zero = cur_ty },
                        ConstCode.UNDEF => .{ .undef = cur_ty },
                        ConstCode.INTEGER => .{
                            .int_val = .{
                                .ty = cur_ty,
                                .val = if (ops.items.len > 0) BitReader.decodeSignedVbr(ops.items[0]) else 0,
                            },
                        },
                        ConstCode.FLOAT => blk: {
                            const raw: u32 = if (ops.items.len > 0) @truncate(ops.items[0]) else 0;
                            const fv: f32 = switch (self.mod.getType(cur_ty)) {
                                .double_ty => blk_d: {
                                    const d: f64 = @bitCast(if (ops.items.len > 0) ops.items[0] else @as(u64, 0));
                                    break :blk_d @floatCast(d);
                                },
                                else => @bitCast(raw),
                            };
                            break :blk .{ .float_val = .{ .ty = cur_ty, .val = fv } };
                        },
                        ConstCode.AGGREGATE => blk: {
                            const elems = try self.allocator.alloc(u32, ops.items.len);
                            for (ops.items, 0..) |e, ei| elems[ei] = @truncate(e);
                            break :blk .{ .aggregate = .{ .ty = cur_ty, .elems = elems } };
                        },
                        else => .{ .zero = cur_ty },
                    };
                    const entry = ValueEntry{ .ty = cur_ty, .kind = .{ .constant = cval } };
                    if (func_opt) |f| {
                        try f.local_values.append(self.allocator, entry);
                    } else {
                        try self.mod.global_values.append(self.allocator, entry);
                    }
                },
            }
        }
    }

    fn decodeSymtabBlock(self: *BcDecoder, abbrev_w: u6, end_bit: usize) DxilError!void {
        var local_abbrevs: std.ArrayList(AbbrevDef) = .empty;
        defer {
            for (local_abbrevs.items) |*a| a.deinit(self.allocator);
            local_abbrevs.deinit(self.allocator);
        }
        var ops: std.ArrayList(u64) = .empty;
        defer ops.deinit(self.allocator);

        while (self.reader.bit_pos < end_bit) {
            const id = try self.reader.readBits32(abbrev_w);
            switch (id) {
                BuiltinAbbrev.END_BLOCK => {
                    try self.reader.align32();
                    return;
                },
                BuiltinAbbrev.DEFINE_ABBREV => try local_abbrevs.append(self.allocator, try self.parseAbbrevDef()),
                else => {
                    const code = try self.readRecord(id, BlockId.VALUE_SYMTAB, local_abbrevs.items, &ops);
                    if (code == SymtabCode.ENTRY and ops.items.len >= 2) {
                        const val_id: u32 = @truncate(ops.items[0]);
                        var name_buf: std.ArrayList(u8) = .empty;
                        defer name_buf.deinit(self.allocator);
                        for (ops.items[1..]) |c| try name_buf.append(self.allocator, @truncate(c));
                        const interned = try self.mod.internString(self.allocator, name_buf.items);
                        if (val_id < self.mod.global_values.items.len) {
                            if (self.mod.global_values.items[val_id].kind == .function) {
                                const f_idx = self.mod.global_values.items[val_id].kind.function;
                                self.mod.functions.items[f_idx].name = interned;
                            }
                        }
                    }
                },
            }
        }
    }

    fn decodeMetadataBlock(self: *BcDecoder, abbrev_w: u6, end_bit: usize) DxilError!void {
        var local_abbrevs: std.ArrayList(AbbrevDef) = .empty;
        defer {
            for (local_abbrevs.items) |*a| a.deinit(self.allocator);
            local_abbrevs.deinit(self.allocator);
        }
        var ops: std.ArrayList(u64) = .empty;
        defer ops.deinit(self.allocator);

        while (self.reader.bit_pos < end_bit) {
            const id = try self.reader.readBits32(abbrev_w);
            switch (id) {
                BuiltinAbbrev.END_BLOCK => {
                    try self.reader.align32();
                    return;
                },
                BuiltinAbbrev.DEFINE_ABBREV => try local_abbrevs.append(self.allocator, try self.parseAbbrevDef()),
                else => {
                    const code = try self.readRecord(id, BlockId.METADATA, local_abbrevs.items, &ops);
                    switch (code) {
                        MetadataCode.STRING => {
                            var sbuf: std.ArrayList(u8) = .empty;
                            defer sbuf.deinit(self.allocator);
                            for (ops.items) |c| try sbuf.append(self.allocator, @truncate(c));
                            const s = try self.mod.internString(self.allocator, sbuf.items);
                            try self.mod.metadata.append(self.allocator, .{ .string = s });
                        },
                        MetadataCode.VALUE => {
                            const ty: u32 = if (ops.items.len > 0) @truncate(ops.items[0]) else 0;
                            const vid: u32 = if (ops.items.len > 1) @truncate(ops.items[1]) else 0;
                            try self.mod.metadata.append(self.allocator, .{ .value = .{ .ty = ty, .val_id = vid } });
                        },
                        MetadataCode.NODE, MetadataCode.DISTINCT_NODE => {
                            const tup = try self.allocator.alloc(?u32, ops.items.len);
                            for (ops.items, 0..) |raw, idx| {
                                tup[idx] = if (raw == 0) null else @as(u32, @truncate(raw - 1));
                            }
                            try self.mod.metadata.append(self.allocator, .{ .tuple = tup });
                        },
                        MetadataCode.NAME => {
                            var sbuf: std.ArrayList(u8) = .empty;
                            defer sbuf.deinit(self.allocator);
                            for (ops.items) |c| try sbuf.append(self.allocator, @truncate(c));
                            self.pending_md_name = try self.mod.internString(self.allocator, sbuf.items);
                        },
                        MetadataCode.NAMED_NODE => {
                            const nodes = try self.allocator.alloc(u32, ops.items.len);
                            for (ops.items, 0..) |n, idx| nodes[idx] = @truncate(n);
                            try self.mod.named_metadata.append(self.allocator, .{
                                .name = self.pending_md_name,
                                .nodes = nodes,
                            });
                            self.pending_md_name = "";
                        },
                        else => {},
                    }
                },
            }
        }
    }

    fn decodeFunctionBlock(self: *BcDecoder, abbrev_w: u6, end_bit: usize) DxilError!void {
        // Find next non-prototype function in module.functions
        var target_func_idx: u32 = 0;
        while (self.next_def_func_cursor < self.mod.functions.items.len) {
            const idx = self.next_def_func_cursor;
            self.next_def_func_cursor += 1;
            if (!self.mod.functions.items[idx].is_proto) {
                target_func_idx = @intCast(idx);
                break;
            }
        }

        const first_local: u32 = @intCast(self.mod.global_values.items.len);
        var func = DecodedFunction{
            .func_index = target_func_idx,
            .first_local_val_id = first_local,
        };
        errdefer func.deinit(self.allocator);

        // Add function parameters to local value table
        if (target_func_idx < self.mod.functions.items.len) {
            const fn_ty_id = self.mod.functions.items[target_func_idx].type_id;
            const resolved_ty = switch (self.mod.getType(fn_ty_id)) {
                .pointer => |pt| self.mod.getType(pt),
                else => |t| t,
            };
            if (resolved_ty == .function) {
                for (resolved_ty.function.params, 0..) |p_ty, p_i| {
                    try func.local_values.append(self.allocator, .{
                        .ty = p_ty,
                        .kind = .{ .param = @intCast(p_i) },
                    });
                }
            }
        }

        var local_abbrevs: std.ArrayList(AbbrevDef) = .empty;
        defer {
            for (local_abbrevs.items) |*a| a.deinit(self.allocator);
            local_abbrevs.deinit(self.allocator);
        }
        var ops: std.ArrayList(u64) = .empty;
        defer ops.deinit(self.allocator);

        var cur_bb: u32 = 0;

        while (self.reader.bit_pos < end_bit) {
            const id = try self.reader.readBits32(abbrev_w);
            switch (id) {
                BuiltinAbbrev.END_BLOCK => {
                    try self.reader.align32();
                    break;
                },
                BuiltinAbbrev.ENTER_SUBBLOCK => {
                    const sub_id: u32 = @truncate(try self.reader.readVbr(8));
                    const sub_w: u6 = @intCast(try self.reader.readVbr(4));
                    try self.reader.align32();
                    const wl = try self.reader.readBits32(32);
                    const sub_end = self.reader.bit_pos + @as(usize, wl) * 32;
                    if (sub_id == BlockId.CONSTANTS) {
                        try self.decodeConstantsBlock(sub_w, sub_end, &func);
                    } else {
                        self.reader.bit_pos = @min(sub_end, self.reader.data.len * 8);
                    }
                    if (self.reader.bit_pos < sub_end) {
                        self.reader.bit_pos = @min(sub_end, self.reader.data.len * 8);
                    }
                },
                BuiltinAbbrev.DEFINE_ABBREV => try local_abbrevs.append(self.allocator, try self.parseAbbrevDef()),
                else => {
                    const code = try self.readRecord(id, BlockId.FUNCTION, local_abbrevs.items, &ops);
                    const next_val_id: u32 = first_local + @as(u32, @intCast(func.local_values.items.len));
                    try self.decodeInstruction(&func, &cur_bb, next_val_id, code, ops.items);
                },
            }
        }

        try self.mod.defined_funcs.append(self.allocator, func);
    }

    fn resolveRelValue(next_val_id: u32, raw_op: u64) u32 {
        // LLVM 3.7 bitcode encodes instruction operands relative to current value ID.
        const rel: i64 = @intCast(raw_op);
        const abs_val: i64 = @as(i64, next_val_id) - rel;
        return if (abs_val >= 0) @intCast(abs_val) else 0;
    }

    fn getValueType(self: *const BcDecoder, func: *const DecodedFunction, val_id: u32) u32 {
        if (val_id < self.mod.global_values.items.len) {
            return self.mod.global_values.items[val_id].ty;
        }
        const loc = val_id - func.first_local_val_id;
        if (loc < func.local_values.items.len) {
            return func.local_values.items[loc].ty;
        }
        return 0;
    }

    fn decodeInstruction(
        self: *BcDecoder,
        func: *DecodedFunction,
        cur_bb: *u32,
        next_val_id: u32,
        code: u32,
        ops: []const u64,
    ) DxilError!void {
        switch (code) {
            FuncCode.DECLAREBLOCKS => {
                if (ops.len > 0) func.num_blocks = @truncate(ops[0]);
            },
            FuncCode.INST_BINOP => {
                if (ops.len < 3) return;
                const lhs = resolveRelValue(next_val_id, ops[0]);
                const rhs = resolveRelValue(next_val_id, ops[1]);
                const opc: u32 = @truncate(ops[2]);
                const ty = self.getValueType(func, lhs);
                const inst_idx: u32 = @intCast(func.insts.items.len);
                try func.insts.append(self.allocator, .{
                    .bb_idx = cur_bb.*,
                    .res_val_id = next_val_id,
                    .res_ty = ty,
                    .op = .{ .binop = .{ .opcode = opc, .lhs = lhs, .rhs = rhs } },
                });
                try func.local_values.append(self.allocator, .{ .ty = ty, .kind = .{ .inst = inst_idx } });
            },
            FuncCode.INST_CAST => {
                if (ops.len < 3) return;
                const src = resolveRelValue(next_val_id, ops[0]);
                const dst_ty: u32 = @truncate(ops[1]);
                const opc: u32 = @truncate(ops[2]);
                const inst_idx: u32 = @intCast(func.insts.items.len);
                try func.insts.append(self.allocator, .{
                    .bb_idx = cur_bb.*,
                    .res_val_id = next_val_id,
                    .res_ty = dst_ty,
                    .op = .{ .cast = .{ .opcode = opc, .src = src, .dst_ty = dst_ty } },
                });
                try func.local_values.append(self.allocator, .{ .ty = dst_ty, .kind = .{ .inst = inst_idx } });
            },
            FuncCode.INST_CMP2, FuncCode.INST_CMP => {
                if (ops.len < 3) return;
                const lhs = resolveRelValue(next_val_id, ops[0]);
                const rhs = resolveRelValue(next_val_id, ops[1]);
                const pred: u32 = @truncate(ops[2]);
                const bool_ty = self.findIntType(1);
                const inst_idx: u32 = @intCast(func.insts.items.len);
                try func.insts.append(self.allocator, .{
                    .bb_idx = cur_bb.*,
                    .res_val_id = next_val_id,
                    .res_ty = bool_ty,
                    .op = .{ .cmp = .{ .pred = pred, .lhs = lhs, .rhs = rhs } },
                });
                try func.local_values.append(self.allocator, .{ .ty = bool_ty, .kind = .{ .inst = inst_idx } });
            },
            FuncCode.INST_SELECT, FuncCode.INST_VSELECT => {
                if (ops.len < 3) return;
                const tval = resolveRelValue(next_val_id, ops[0]);
                const fval = resolveRelValue(next_val_id, ops[1]);
                const cond = resolveRelValue(next_val_id, ops[2]);
                const ty = self.getValueType(func, tval);
                const inst_idx: u32 = @intCast(func.insts.items.len);
                try func.insts.append(self.allocator, .{
                    .bb_idx = cur_bb.*,
                    .res_val_id = next_val_id,
                    .res_ty = ty,
                    .op = .{ .select = .{ .cond = cond, .true_val = tval, .false_val = fval } },
                });
                try func.local_values.append(self.allocator, .{ .ty = ty, .kind = .{ .inst = inst_idx } });
            },
            FuncCode.INST_EXTRACTVAL => {
                if (ops.len < 2) return;
                const agg = resolveRelValue(next_val_id, ops[0]);
                const idx: u32 = @truncate(ops[1]);
                const agg_ty = self.mod.getType(self.getValueType(func, agg));
                const elem_ty: u32 = switch (agg_ty) {
                    .struct_ty => |s| if (idx < s.fields.len) s.fields[idx] else 0,
                    .array => |a| a.elem,
                    else => 0,
                };
                const inst_idx: u32 = @intCast(func.insts.items.len);
                try func.insts.append(self.allocator, .{
                    .bb_idx = cur_bb.*,
                    .res_val_id = next_val_id,
                    .res_ty = elem_ty,
                    .op = .{ .extract_value = .{ .agg = agg, .index = idx } },
                });
                try func.local_values.append(self.allocator, .{ .ty = elem_ty, .kind = .{ .inst = inst_idx } });
            },
            FuncCode.INST_INSERTVAL => {
                if (ops.len < 3) return;
                const agg = resolveRelValue(next_val_id, ops[0]);
                const val = resolveRelValue(next_val_id, ops[1]);
                const idx: u32 = @truncate(ops[2]);
                const ty = self.getValueType(func, agg);
                const inst_idx: u32 = @intCast(func.insts.items.len);
                try func.insts.append(self.allocator, .{
                    .bb_idx = cur_bb.*,
                    .res_val_id = next_val_id,
                    .res_ty = ty,
                    .op = .{ .insert_value = .{ .agg = agg, .val = val, .index = idx } },
                });
                try func.local_values.append(self.allocator, .{ .ty = ty, .kind = .{ .inst = inst_idx } });
            },
            FuncCode.INST_PHI => {
                if (ops.len < 3) return;
                const ty: u32 = @truncate(ops[0]);
                const pair_count = (ops.len - 1) / 2;
                const incomings = try self.allocator.alloc(PhiIncoming, pair_count);
                for (0..pair_count) |pi| {
                    // LLVM 3.7 PHI uses signed VBR delta from next_val_id!
                    const delta = BitReader.decodeSignedVbr(ops[1 + pi * 2]);
                    const abs_v: i64 = @as(i64, next_val_id) - delta;
                    incomings[pi] = .{
                        .val_id = if (abs_v >= 0) @intCast(abs_v) else 0,
                        .bb_idx = @truncate(ops[2 + pi * 2]),
                    };
                }
                const inst_idx: u32 = @intCast(func.insts.items.len);
                try func.insts.append(self.allocator, .{
                    .bb_idx = cur_bb.*,
                    .res_val_id = next_val_id,
                    .res_ty = ty,
                    .op = .{ .phi = .{ .incomings = incomings } },
                });
                try func.local_values.append(self.allocator, .{ .ty = ty, .kind = .{ .inst = inst_idx } });
            },
            FuncCode.INST_CALL => {
                // LLVM 3.7 INST_CALL: [paramattr, ccinfo, (fnty if explicit bit 15 set), fnid, args...]
                if (ops.len < 3) return;
                const ccinfo = ops[1];
                const has_explicit_ty = ((ccinfo >> 15) & 1) != 0;
                const fn_pos: usize = if (has_explicit_ty) 3 else 2;
                if (ops.len <= fn_pos) return;
                const callee = resolveRelValue(next_val_id, ops[fn_pos]);
                const arg_start = fn_pos + 1;
                const args = try self.allocator.alloc(u32, ops.len - arg_start);
                for (ops[arg_start..], 0..) |a, ai| {
                    args[ai] = resolveRelValue(next_val_id, a);
                }
                const fn_ty_id: u32 = if (has_explicit_ty) @truncate(ops[2]) else self.getValueType(func, callee);
                const resolved_fn_ty = switch (self.mod.getType(fn_ty_id)) {
                    .pointer => |p| self.mod.getType(p),
                    else => |t| t,
                };
                const ret_ty: u32 = switch (resolved_fn_ty) {
                    .function => |ft| ft.ret_ty,
                    else => 0,
                };
                const is_void = self.mod.getType(ret_ty) == .void_ty;
                const inst_idx: u32 = @intCast(func.insts.items.len);
                try func.insts.append(self.allocator, .{
                    .bb_idx = cur_bb.*,
                    .res_val_id = if (is_void) null else next_val_id,
                    .res_ty = ret_ty,
                    .op = .{ .call = .{ .callee_val_id = callee, .args = args } },
                });
                if (!is_void) {
                    try func.local_values.append(self.allocator, .{ .ty = ret_ty, .kind = .{ .inst = inst_idx } });
                }
            },
            FuncCode.INST_BR => {
                if (ops.len == 1) {
                    try func.insts.append(self.allocator, .{
                        .bb_idx = cur_bb.*,
                        .res_val_id = null,
                        .res_ty = 0,
                        .op = .{ .br = .{ .target_bb = @truncate(ops[0]) } },
                    });
                } else if (ops.len >= 3) {
                    try func.insts.append(self.allocator, .{
                        .bb_idx = cur_bb.*,
                        .res_val_id = null,
                        .res_ty = 0,
                        .op = .{ .cond_br = .{
                            .true_bb = @truncate(ops[0]),
                            .false_bb = @truncate(ops[1]),
                            .cond = resolveRelValue(next_val_id, ops[2]),
                        } },
                    });
                }
                cur_bb.* += 1;
            },
            FuncCode.INST_RET => {
                const ret_val: ?u32 = if (ops.len >= 1) resolveRelValue(next_val_id, ops[0]) else null;
                try func.insts.append(self.allocator, .{
                    .bb_idx = cur_bb.*,
                    .res_val_id = null,
                    .res_ty = 0,
                    .op = .{ .ret = .{ .val = ret_val } },
                });
                cur_bb.* += 1;
            },
            FuncCode.INST_UNREACHABLE => {
                try func.insts.append(self.allocator, .{
                    .bb_idx = cur_bb.*,
                    .res_val_id = null,
                    .res_ty = 0,
                    .op = .{ .ret = .{ .val = null } },
                });
                cur_bb.* += 1;
            },
            FuncCode.INST_ALLOCA => {
                const ty: u32 = if (ops.len > 0) @truncate(ops[0]) else 0;
                const inst_idx: u32 = @intCast(func.insts.items.len);
                try func.insts.append(self.allocator, .{
                    .bb_idx = cur_bb.*,
                    .res_val_id = next_val_id,
                    .res_ty = ty,
                    .op = .{ .alloca = .{ .elem_ty = ty } },
                });
                try func.local_values.append(self.allocator, .{ .ty = ty, .kind = .{ .inst = inst_idx } });
            },
            FuncCode.INST_LOAD => {
                if (ops.len < 1) return;
                const ptr = resolveRelValue(next_val_id, ops[0]);
                const pty = self.mod.getType(self.getValueType(func, ptr));
                const elem_ty: u32 = if (pty == .pointer) pty.pointer else 0;
                const inst_idx: u32 = @intCast(func.insts.items.len);
                try func.insts.append(self.allocator, .{
                    .bb_idx = cur_bb.*,
                    .res_val_id = next_val_id,
                    .res_ty = elem_ty,
                    .op = .{ .load = .{ .ptr = ptr } },
                });
                try func.local_values.append(self.allocator, .{ .ty = elem_ty, .kind = .{ .inst = inst_idx } });
            },
            FuncCode.INST_STORE, FuncCode.INST_STORE_OLD => {
                if (ops.len < 2) return;
                const ptr = resolveRelValue(next_val_id, ops[0]);
                const val = resolveRelValue(next_val_id, ops[1]);
                try func.insts.append(self.allocator, .{
                    .bb_idx = cur_bb.*,
                    .res_val_id = null,
                    .res_ty = 0,
                    .op = .{ .store = .{ .val = val, .ptr = ptr } },
                });
            },
            else => {},
        }
    }

    fn findIntType(self: *const BcDecoder, bits: u32) u32 {
        for (self.mod.types.items, 0..) |t, idx| {
            if (t == .integer and t.integer == bits) return @intCast(idx);
        }
        return 0;
    }
};

// ============================================================================
// DXIL Metadata Parsing (dx.entryPoints & dx.resources)
// ============================================================================

fn mdConstU32(mod: *const DxilModule, md_idx: ?u32) ?u32 {
    const idx = md_idx orelse return null;
    if (idx >= mod.metadata.items.len) return null;
    switch (mod.metadata.items[idx]) {
        .value => |v| {
            if (v.val_id < mod.global_values.items.len) {
                const gv = mod.global_values.items[v.val_id];
                if (gv.kind == .constant) {
                    return switch (gv.kind.constant) {
                        .int_val => |iv| @truncate(@as(u64, @bitCast(iv.val))),
                        .zero => 0,
                        else => null,
                    };
                }
            }
        },
        else => {},
    }
    return null;
}

fn parseDxilMetadata(allocator: std.mem.Allocator, mod: *DxilModule) !void {
    for (mod.named_metadata.items) |nm| {
        if (std.mem.eql(u8, nm.name, "dx.entryPoints")) {
            if (nm.nodes.len > 0 and nm.nodes[0] < mod.metadata.items.len) {
                const ep_md = mod.metadata.items[nm.nodes[0]];
                if (ep_md == .tuple) {
                    // Tuple: [fn_val, name_str, sigs_tuple, resources_tuple, props_tuple]
                    if (ep_md.tuple.len >= 1) {
                        if (ep_md.tuple[0]) |fn_md_idx| {
                            if (fn_md_idx < mod.metadata.items.len and mod.metadata.items[fn_md_idx] == .value) {
                                mod.entry_func_val_id = mod.metadata.items[fn_md_idx].value.val_id;
                            }
                        }
                    }
                    // Extract numthreads from props_tuple (tag 4 -> [x, y, z])
                    if (ep_md.tuple.len >= 5) {
                        if (ep_md.tuple[4]) |props_idx| {
                            if (props_idx < mod.metadata.items.len and mod.metadata.items[props_idx] == .tuple) {
                                const props = mod.metadata.items[props_idx].tuple;
                                var i: usize = 0;
                                while (i + 1 < props.len) : (i += 2) {
                                    const tag = mdConstU32(mod, props[i]) orelse continue;
                                    if (tag == 4) { // DXIL entry property: NumThreads
                                        if (props[i + 1]) |nt_idx| {
                                            if (nt_idx < mod.metadata.items.len and mod.metadata.items[nt_idx] == .tuple) {
                                                const nt = mod.metadata.items[nt_idx].tuple;
                                                if (nt.len >= 3) {
                                                    mod.workgroup_size[0] = @max(mdConstU32(mod, nt[0]) orelse 1, 1);
                                                    mod.workgroup_size[1] = @max(mdConstU32(mod, nt[1]) orelse 1, 1);
                                                    mod.workgroup_size[2] = @max(mdConstU32(mod, nt[2]) orelse 1, 1);
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        } else if (std.mem.eql(u8, nm.name, "dx.resources")) {
            if (nm.nodes.len > 0 and nm.nodes[0] < mod.metadata.items.len) {
                const res_root = mod.metadata.items[nm.nodes[0]];
                if (res_root == .tuple) {
                    const classes = [_]DxResourceClass{ .srv, .uav, .cbv, .sampler };
                    for (classes, 0..) |cls, ci| {
                        if (ci >= res_root.tuple.len) break;
                        const list_idx = res_root.tuple[ci] orelse continue;
                        if (list_idx >= mod.metadata.items.len) continue;
                        const list_md = mod.metadata.items[list_idx];
                        if (list_md != .tuple) continue;
                        for (list_md.tuple) |item_idx_opt| {
                            const item_idx = item_idx_opt orelse continue;
                            if (item_idx >= mod.metadata.items.len) continue;
                            const item = mod.metadata.items[item_idx];
                            if (item != .tuple or item.tuple.len < 6) continue;
                            // DXIL resource record: [id, sym, name, space, lower_bound, range_size, ...]
                            const res_id = mdConstU32(mod, item.tuple[0]) orelse 0;
                            const space = mdConstU32(mod, item.tuple[3]) orelse 0;
                            const lower = mdConstU32(mod, item.tuple[4]) orelse 0;
                            const rsize = mdConstU32(mod, item.tuple[5]) orelse 1;
                            const shape = if (item.tuple.len > 6) mdConstU32(mod, item.tuple[6]) orelse 0 else 0;
                            // DXIL ResourceKind: 10=TypedBuffer, 11=RawBuffer, 12=StructuredBuffer
                            const is_buf = (shape == 10 or shape == 11 or shape == 12);
                            try mod.resources.append(allocator, .{
                                .class = cls,
                                .id = res_id,
                                .lower_bound = lower,
                                .range_size = rsize,
                                .space = space,
                                .is_buffer = is_buf,
                            });
                        }
                    }
                }
            }
        }
    }
}

/// Returns true if `bytes` is a DXBC container holding a `DXIL` chunk.
pub fn isDxilContainer(bytes: []const u8) bool {
    const container = dxbc.DxbcContainer.parse(bytes) catch return false;
    return container.findChunk(DXIL_FOURCC) != null;
}

/// Decodes a DXBC `DXIL` container (parsing signatures + LLVM 3.7 bitcode).
pub fn decodeDxil(allocator: std.mem.Allocator, bytes: []const u8) DxilError!DxilModule {
    const container = dxbc.DxbcContainer.parse(bytes) catch return error.InvalidMagic;
    const dxil_chunk = container.findChunk(DXIL_FOURCC) orelse return error.MissingDxilChunk;
    const data = dxil_chunk.data;
    if (data.len < 24) return error.InvalidDxilHeader;

    const header = DxilProgramHeader{
        .program_version = std.mem.readInt(u32, data[0..4], .little),
        .size_in_uint32 = std.mem.readInt(u32, data[4..8], .little),
        .dxil_magic = std.mem.readInt(u32, data[8..12], .little),
        .dxil_version = std.mem.readInt(u32, data[12..16], .little),
        .bitcode_offset = std.mem.readInt(u32, data[16..20], .little),
        .bitcode_size = std.mem.readInt(u32, data[20..24], .little),
    };
    if (header.dxil_magic != DXIL_MAGIC) return error.InvalidDxilHeader;

    // Bitcode offset in DXIL header is relative to byte 8 (start of DxilBitcodeHeader).
    const bc_start: usize = 8 + @as(usize, header.bitcode_offset);
    const bc_end: usize = bc_start + @as(usize, header.bitcode_size);
    if (bc_end > data.len or header.bitcode_size < 4) return error.InvalidDxilHeader;

    var bc_bytes = data[bc_start..bc_end];
    // Unwrap LLVM bitcode wrapper (0x0B17C0DE) if present.
    if (bc_bytes.len >= 20 and std.mem.readInt(u32, bc_bytes[0..4], .little) == BITCODE_WRAPPER_MAGIC) {
        const inner_off = std.mem.readInt(u32, bc_bytes[8..12], .little);
        const inner_size = std.mem.readInt(u32, bc_bytes[12..16], .little);
        if (@as(usize, inner_off) + @as(usize, inner_size) > bc_bytes.len) return error.InvalidBitcodeMagic;
        bc_bytes = bc_bytes[inner_off .. inner_off + inner_size];
    }
    if (bc_bytes.len < 4 or !std.mem.eql(u8, bc_bytes[0..4], &LLVM_IR_MAGIC)) {
        return error.InvalidBitcodeMagic;
    }

    const inputs = if (container.inputSignatureChunk()) |ich|
        dxbc.parseSignatureChunk(allocator, ich) catch return error.InvalidDxilHeader
    else
        try allocator.alloc(dxbc.SignatureElement, 0);
    errdefer allocator.free(inputs);

    const outputs = if (container.outputSignatureChunk()) |och|
        dxbc.parseSignatureChunk(allocator, och) catch return error.InvalidDxilHeader
    else
        try allocator.alloc(dxbc.SignatureElement, 0);
    errdefer allocator.free(outputs);

    var mod = DxilModule{
        .header = header,
        .inputs = inputs,
        .outputs = outputs,
    };
    errdefer mod.deinit(allocator);

    var dec = BcDecoder{
        .allocator = allocator,
        .reader = BitReader.init(bc_bytes[4..]),
        .mod = &mod,
    };
    defer dec.deinit();

    try dec.decodeTopLevel();
    try parseDxilMetadata(allocator, &mod);
    return mod;
}

// ============================================================================
// DXIL -> Bitters Typed SSA/CFG IR Lowering
// ============================================================================

const HandleBinding = struct {
    class: DxResourceClass,
    slot: u32,
    is_buffer: bool = false,
};

const AggregateVal = struct {
    lanes: [4]ir.ValueId = .{ ir.INVALID_VALUE, ir.INVALID_VALUE, ir.INVALID_VALUE, ir.INVALID_VALUE },
    vec4: ir.ValueId = ir.INVALID_VALUE,
};

const Lowerer = struct {
    allocator: std.mem.Allocator,
    mod: *const DxilModule,
    func: *const DecodedFunction,
    ir_mod: *ir.IrModule,

    // Map LLVM value ID -> vec4f IR ValueId (scalar values replicated in lane 0 of vec4f)
    val_map: std.AutoHashMapUnmanaged(u32, ir.ValueId) = .empty,
    // Map LLVM value ID -> aggregate result (e.g. cbResRet / ResRet -> vec4f + lanes)
    agg_map: std.AutoHashMapUnmanaged(u32, AggregateVal) = .empty,
    // Map LLVM value ID -> DXIL handle binding (result of dx.op.createHandle)
    handle_map: std.AutoHashMapUnmanaged(u32, HandleBinding) = .empty,
    // Map LLVM PHI value ID -> Bitters IR temp_reg slot
    phi_temp_map: std.AutoHashMapUnmanaged(u32, u32) = .empty,
    // Map LLVM alloca value ID -> Bitters IR temp_reg slot
    alloca_temp_map: std.AutoHashMapUnmanaged(u32, u32) = .empty,
    // Map output signature index -> accumulated vec4f temp_reg (for per-component storeOutput)
    out_accum_temp: std.AutoHashMapUnmanaged(u32, u32) = .empty,
    // Map LLVM BB index -> Bitters IR BlockId
    bb_map: std.ArrayList(ir.BlockId) = .empty,

    tid_io_idx: ?u32 = null,

    fn deinit(self: *Lowerer) void {
        self.val_map.deinit(self.allocator);
        self.agg_map.deinit(self.allocator);
        self.handle_map.deinit(self.allocator);
        self.phi_temp_map.deinit(self.allocator);
        self.alloca_temp_map.deinit(self.allocator);
        self.out_accum_temp.deinit(self.allocator);
        self.bb_map.deinit(self.allocator);
    }

    fn allocTemp(self: *Lowerer) u32 {
        const reg = self.ir_mod.temp_count;
        self.ir_mod.temp_count += 1;
        self.ir_mod.uses_temp_slots = true;
        return reg;
    }

    fn getConstInt(self: *const Lowerer, val_id: u32) ?i64 {
        if (val_id < self.mod.global_values.items.len) {
            const gv = self.mod.global_values.items[val_id];
            if (gv.kind == .constant) {
                return switch (gv.kind.constant) {
                    .int_val => |iv| iv.val,
                    .zero => 0,
                    else => null,
                };
            }
        }
        if (val_id >= self.func.first_local_val_id) {
            const loc = val_id - self.func.first_local_val_id;
            if (loc < self.func.local_values.items.len) {
                const lv = self.func.local_values.items[loc];
                if (lv.kind == .constant) {
                    return switch (lv.kind.constant) {
                        .int_val => |iv| iv.val,
                        .zero => 0,
                        else => null,
                    };
                }
            }
        }
        return null;
    }

    fn getValType(self: *const Lowerer, val_id: u32) BitcodeType {
        if (val_id < self.mod.global_values.items.len) {
            return self.mod.getType(self.mod.global_values.items[val_id].ty);
        }
        if (val_id >= self.func.first_local_val_id) {
            const loc = val_id - self.func.first_local_val_id;
            if (loc < self.func.local_values.items.len) {
                return self.mod.getType(self.func.local_values.items[loc].ty);
            }
        }
        return .float_ty;
    }

    fn emitVec4Const(self: *Lowerer, blk: ir.BlockId, vals: [4]f32) !ir.ValueId {
        return self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{ .const_vec4f = vals });
    }

    fn splatScalarF32(self: *Lowerer, blk: ir.BlockId, scalar_f: ir.ValueId) !ir.ValueId {
        return self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{ .splat_f32_to_vec4 = scalar_f });
    }

    fn extractLaneF32(self: *Lowerer, blk: ir.BlockId, vec4_id: ir.ValueId, lane: u8) !ir.ValueId {
        return self.ir_mod.emit(self.allocator, blk, ir.Type.f32_ty, .{ .extract = .{ .src = vec4_id, .index = lane } });
    }

    fn getValueAsVec4f(self: *Lowerer, blk: ir.BlockId, val_id: u32) !ir.ValueId {
        if (self.val_map.get(val_id)) |existing| return existing;
        // Materialize constants on demand in `blk`
        const c_entry: ?ConstantVal = blk_c: {
            if (val_id < self.mod.global_values.items.len and self.mod.global_values.items[val_id].kind == .constant) {
                break :blk_c self.mod.global_values.items[val_id].kind.constant;
            }
            if (val_id >= self.func.first_local_val_id) {
                const loc = val_id - self.func.first_local_val_id;
                if (loc < self.func.local_values.items.len and self.func.local_values.items[loc].kind == .constant) {
                    break :blk_c self.func.local_values.items[loc].kind.constant;
                }
            }
            break :blk_c null;
        };
        if (c_entry) |cv| {
            return switch (cv) {
                .zero, .undef => try self.emitVec4Const(blk, .{ 0, 0, 0, 0 }),
                .float_val => |fv| try self.emitVec4Const(blk, .{ fv.val, fv.val, fv.val, fv.val }),
                .int_val => |iv| blk_iv: {
                    const u32_bits: u32 = @truncate(@as(u64, @bitCast(iv.val)));
                    const f_bits: f32 = @bitCast(u32_bits);
                    break :blk_iv try self.emitVec4Const(blk, .{ f_bits, f_bits, f_bits, f_bits });
                },
                .aggregate => try self.emitVec4Const(blk, .{ 0, 0, 0, 0 }),
            };
        }
        return try self.emitVec4Const(blk, .{ 0, 0, 0, 0 });
    }

    fn getValueAsVec4u(self: *Lowerer, blk: ir.BlockId, val_id: u32) !ir.ValueId {
        if (self.getConstInt(val_id)) |iv| {
            const u: u32 = @truncate(@as(u64, @bitCast(iv)));
            return self.ir_mod.emit(self.allocator, blk, ir.Type.vec4u, .{ .const_vec4u = .{ u, u, u, u } });
        }
        const v4f = try self.getValueAsVec4f(blk, val_id);
        return self.ir_mod.emit(self.allocator, blk, ir.Type.vec4u, .{ .bitcast_vec4f_to_vec4u = v4f });
    }

    fn getValueAsVec4i(self: *Lowerer, blk: ir.BlockId, val_id: u32) !ir.ValueId {
        if (self.getConstInt(val_id)) |iv| {
            const s: i32 = @truncate(iv);
            return self.ir_mod.emit(self.allocator, blk, ir.Type.vec4i, .{ .const_vec4i = .{ s, s, s, s } });
        }
        const v4f = try self.getValueAsVec4f(blk, val_id);
        return self.ir_mod.emit(self.allocator, blk, ir.Type.vec4i, .{ .bitcast_vec4f_to_vec4i = v4f });
    }

    fn getValueAsScalarU32(self: *Lowerer, blk: ir.BlockId, val_id: u32) !ir.ValueId {
        if (self.getConstInt(val_id)) |iv| {
            return self.ir_mod.emit(self.allocator, blk, ir.Type.u32_ty, .{
                .const_u32 = @truncate(@as(u64, @bitCast(iv))),
            });
        }
        const v4f = try self.getValueAsVec4f(blk, val_id);
        const f0 = try self.extractLaneF32(blk, v4f, 0);
        return self.ir_mod.emit(self.allocator, blk, ir.Type.u32_ty, .{ .bitcast_f32_to_u32 = f0 });
    }

    fn findOrCreateBinding(
        self: *Lowerer,
        kind: ir.DescriptorKind,
        slot: u32,
        cbuffer_vec4_count: u32,
        stride_bytes: u32,
    ) !u32 {
        for (self.ir_mod.bindings.items, 0..) |*b, idx| {
            if (b.kind == kind and b.d3d_slot == slot) {
                if (cbuffer_vec4_count > b.cbuffer_vec4_count) b.cbuffer_vec4_count = cbuffer_vec4_count;
                if (stride_bytes > b.stride_bytes) b.stride_bytes = stride_bytes;
                return @intCast(idx);
            }
        }
        const binding_num = ir.BindingBase.bindingFor(self.ir_mod.stage, kind, slot);
        const idx: u32 = @intCast(self.ir_mod.bindings.items.len);
        try self.ir_mod.bindings.append(self.allocator, .{
            .kind = kind,
            .d3d_slot = slot,
            .set = 0,
            .binding = binding_num,
            .cbuffer_vec4_count = cbuffer_vec4_count,
            .stride_bytes = if (stride_bytes == 0) 4 else stride_bytes,
        });
        return idx;
    }

    fn ensureThreadIdIo(self: *Lowerer) !u32 {
        if (self.tid_io_idx) |idx| return idx;
        const idx: u32 = @intCast(self.ir_mod.io_vars.items.len);
        try self.ir_mod.io_vars.append(self.allocator, .{
            .register = std.math.maxInt(u32),
            .direction = .input,
            .location = 0,
            .builtin = .global_invocation_id,
            .ty = ir.Type.vec3u,
            .semantic_name = "SV_DispatchThreadID",
            .semantic_index = 0,
        });
        self.tid_io_idx = idx;
        return idx;
    }

    fn findOrCreateIo(self: *Lowerer, dir: ir.IoDirection, reg: u32) !u32 {
        for (self.ir_mod.io_vars.items, 0..) |io, idx| {
            if (io.direction == dir and io.register == reg) return @intCast(idx);
        }
        const idx: u32 = @intCast(self.ir_mod.io_vars.items.len);
        const builtin: ir.Builtin = if (self.ir_mod.stage == .fragment and dir == .output) .frag_color else .none;
        try self.ir_mod.io_vars.append(self.allocator, .{
            .register = reg,
            .direction = dir,
            .location = reg,
            .builtin = builtin,
            .ty = ir.Type.vec4f,
            .semantic_name = "",
            .semantic_index = 0,
        });
        return idx;
    }

    fn makeVec4From4Scalars(self: *Lowerer, blk: ir.BlockId, x: u32, y: u32, z: u32, w: u32) !ir.ValueId {
        var acc = try self.getValueAsVec4f(blk, x);
        const vy = try self.getValueAsVec4f(blk, y);
        const vz = try self.getValueAsVec4f(blk, z);
        const vw = try self.getValueAsVec4f(blk, w);
        const vy_s = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{
            .swizzle = .{ .src = vy, .swizzle = .{ 0, 0, 0, 0 }, .out_count = 4 },
        });
        acc = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{
            .write_mask_merge = .{ .dst = acc, .src = vy_s, .mask = 0x2 },
        });
        const vz_s = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{
            .swizzle = .{ .src = vz, .swizzle = .{ 0, 0, 0, 0 }, .out_count = 4 },
        });
        acc = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{
            .write_mask_merge = .{ .dst = acc, .src = vz_s, .mask = 0x4 },
        });
        const vw_s = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{
            .swizzle = .{ .src = vw, .swizzle = .{ 0, 0, 0, 0 }, .out_count = 4 },
        });
        acc = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{
            .write_mask_merge = .{ .dst = acc, .src = vw_s, .mask = 0x8 },
        });
        return acc;
    }

    fn makeVec2From2Scalars(self: *Lowerer, blk: ir.BlockId, x: u32, y: u32) !ir.ValueId {
        const vx = try self.getValueAsVec4f(blk, x);
        const vy = try self.getValueAsVec4f(blk, y);
        const vy_s = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{
            .swizzle = .{ .src = vy, .swizzle = .{ 0, 0, 0, 0 }, .out_count = 4 },
        });
        const merged = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{
            .write_mask_merge = .{ .dst = vx, .src = vy_s, .mask = 0x2 },
        });
        return self.ir_mod.emit(self.allocator, blk, ir.Type.vec2f, .{
            .swizzle = .{ .src = merged, .swizzle = .{ 0, 1, 0, 0 }, .out_count = 2 },
        });
    }

    fn emitPhiCopiesForEdge(self: *Lowerer, src_bb_idx: u32, dst_bb_idx: u32, blk: ir.BlockId) !void {
        for (self.func.insts.items) |inst| {
            if (inst.bb_idx != dst_bb_idx) continue;
            if (inst.op != .phi) continue;
            const phi_val_id = inst.res_val_id orelse continue;
            const temp_reg = self.phi_temp_map.get(phi_val_id) orelse continue;
            for (inst.op.phi.incomings) |inc| {
                if (inc.bb_idx == src_bb_idx) {
                    const v = try self.getValueAsVec4f(blk, inc.val_id);
                    _ = try self.ir_mod.emit(self.allocator, blk, ir.Type.void_ty, .{
                        .store_temp = .{ .temp_reg = temp_reg, .value = v },
                    });
                    break;
                }
            }
        }
    }

    fn lowerDxOp(self: *Lowerer, blk: ir.BlockId, res_val_id: ?u32, args: []const u32) DxilError!void {
        if (args.len == 0) return;
        const op_code: u32 = @intCast(self.getConstInt(args[0]) orelse return);

        switch (op_code) {
            DxOp.LOAD_INPUT => {
                // dx.op.loadInput(op, inputSigId, rowIndex, colIndex, gsVertexAxis)
                if (args.len < 4) return;
                const sig_id: u32 = @intCast(self.getConstInt(args[1]) orelse 0);
                const col: u8 = @intCast(@min(self.getConstInt(args[3]) orelse 0, 3));
                const reg = if (sig_id < self.mod.inputs.len) self.mod.inputs[sig_id].register else sig_id;
                const io_idx = try self.findOrCreateIo(.input, reg);
                const io_ty = self.ir_mod.io_vars.items[io_idx].ty;
                const loaded = try self.ir_mod.emit(self.allocator, blk, io_ty, .{
                    .load_input = .{ .io_index = io_idx },
                });
                const as_v4f: ir.ValueId = if (io_ty.eql(ir.Type.vec4f))
                    loaded
                else if (io_ty.eql(ir.Type.vec4u))
                    try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{ .bitcast_vec4u_to_vec4f = loaded })
                else if (io_ty.eql(ir.Type.vec4i))
                    try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{ .bitcast_vec4i_to_vec4f = loaded })
                else if (io_ty.eql(ir.Type.u32_ty)) blk_u: {
                    const bf = try self.ir_mod.emit(self.allocator, blk, ir.Type.f32_ty, .{ .bitcast_u32_to_f32 = loaded });
                    break :blk_u try self.splatScalarF32(blk, bf);
                } else if (io_ty.eql(ir.Type.f32_ty))
                    try self.splatScalarF32(blk, loaded)
                else
                    try self.emitVec4Const(blk, .{ 0, 0, 0, 0 });

                const lane_f = try self.extractLaneF32(blk, as_v4f, col);
                const splatted = try self.splatScalarF32(blk, lane_f);
                if (res_val_id) |rid| try self.val_map.put(self.allocator, rid, splatted);
            },
            DxOp.STORE_OUTPUT => {
                // dx.op.storeOutput(op, outputSigId, rowIndex, colIndex, value)
                if (args.len < 5) return;
                const sig_id: u32 = @intCast(self.getConstInt(args[1]) orelse 0);
                const col: u2 = @intCast(@min(self.getConstInt(args[3]) orelse 0, 3));
                const reg = if (sig_id < self.mod.outputs.len) self.mod.outputs[sig_id].register else sig_id;
                const io_idx = try self.findOrCreateIo(.output, reg);
                const val = try self.getValueAsVec4f(blk, args[4]);
                const val_splat = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{
                    .swizzle = .{ .src = val, .swizzle = .{ 0, 0, 0, 0 }, .out_count = 4 },
                });

                const acc_temp = blk_t: {
                    if (self.out_accum_temp.get(io_idx)) |t| break :blk_t t;
                    const t = self.allocTemp();
                    try self.out_accum_temp.put(self.allocator, io_idx, t);
                    break :blk_t t;
                };
                const prev = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{
                    .load_temp = .{ .temp_reg = acc_temp },
                });
                const mask: u4 = @as(u4, 1) << col;
                const merged = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{
                    .write_mask_merge = .{ .dst = prev, .src = val_splat, .mask = mask },
                });
                _ = try self.ir_mod.emit(self.allocator, blk, ir.Type.void_ty, .{
                    .store_temp = .{ .temp_reg = acc_temp, .value = merged },
                });
                const io_ty = self.ir_mod.io_vars.items[io_idx].ty;
                const store_v = if (io_ty.eql(ir.Type.f32_ty))
                    try self.extractLaneF32(blk, merged, 0)
                else
                    merged;
                _ = try self.ir_mod.emit(self.allocator, blk, ir.Type.void_ty, .{
                    .store_output = .{ .io_index = io_idx, .value = store_v },
                });
            },
            DxOp.CREATE_HANDLE => {
                // dx.op.createHandle(op, resourceClass, rangeId, index, nonUniform)
                if (args.len < 4) return;
                const cls_raw: u32 = @intCast(self.getConstInt(args[1]) orelse 0);
                const range_id: u32 = @intCast(self.getConstInt(args[2]) orelse 0);
                const idx_val: u32 = @intCast(self.getConstInt(args[3]) orelse 0);
                const cls: DxResourceClass = @enumFromInt(cls_raw);
                var slot: u32 = idx_val;
                var is_buf = false;
                for (self.mod.resources.items) |r| {
                    if (r.class == cls and r.id == range_id) {
                        slot = r.lower_bound + (idx_val -| r.lower_bound);
                        is_buf = r.is_buffer;
                        break;
                    }
                }
                if (res_val_id) |rid| {
                    try self.handle_map.put(self.allocator, rid, .{ .class = cls, .slot = slot, .is_buffer = is_buf });
                }
            },
            DxOp.CREATE_HANDLE_FROM_BINDING => {
                // dx.op.createHandleFromBinding(op, bind, index, nonUniform)
                if (args.len < 3) return;
                const idx_val: u32 = @intCast(self.getConstInt(args[2]) orelse 0);
                if (res_val_id) |rid| {
                    try self.handle_map.put(self.allocator, rid, .{ .class = .srv, .slot = idx_val });
                }
            },
            DxOp.ANNOTATE_HANDLE => {
                // dx.op.annotateHandle(op, handle, props)
                if (args.len < 2) return;
                if (self.handle_map.get(args[1])) |hb| {
                    if (res_val_id) |rid| try self.handle_map.put(self.allocator, rid, hb);
                }
            },
            DxOp.CBUFFER_LOAD_LEGACY, DxOp.CBUFFER_LOAD => {
                // dx.op.cbufferLoadLegacy(op, handle, regIndex) -> cbResRet (4 lanes)
                if (args.len < 3) return;
                const hb = self.handle_map.get(args[1]) orelse HandleBinding{ .class = .cbv, .slot = 0 };
                const reg_idx: u32 = @intCast(self.getConstInt(args[2]) orelse 0);
                const vec4_idx = if (op_code == DxOp.CBUFFER_LOAD) reg_idx / 16 else reg_idx;
                const b_idx = try self.findOrCreateBinding(.uniform_buffer, hb.slot, vec4_idx + 1, 16);
                const loaded = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{
                    .load_cbuffer = .{ .binding_index = b_idx, .vec4_index = vec4_idx },
                });
                if (res_val_id) |rid| {
                    try self.val_map.put(self.allocator, rid, loaded);
                    try self.agg_map.put(self.allocator, rid, .{ .vec4 = loaded });
                }
            },
            DxOp.SAMPLE => {
                // dx.op.sample(op, srv, sampler, coord0, coord1, coord2, coord3, off0, off1, off2, clamp)
                if (args.len < 5) return;
                const srv = self.handle_map.get(args[1]) orelse HandleBinding{ .class = .srv, .slot = 0 };
                const smp = self.handle_map.get(args[2]) orelse HandleBinding{ .class = .sampler, .slot = 0 };
                const tex_b = try self.findOrCreateBinding(.sampled_image_2d, srv.slot, 0, 4);
                const smp_b = try self.findOrCreateBinding(.sampler, smp.slot, 0, 4);
                const coord = try self.makeVec2From2Scalars(blk, args[3], args[4]);
                const res = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{
                    .sample_2d = .{ .texture_binding = tex_b, .sampler_binding = smp_b, .coord = coord },
                });
                if (res_val_id) |rid| {
                    try self.val_map.put(self.allocator, rid, res);
                    try self.agg_map.put(self.allocator, rid, .{ .vec4 = res });
                }
            },
            DxOp.SAMPLE_LEVEL => {
                // dx.op.sampleLevel(op, srv, sampler, c0, c1, c2, c3, off0, off1, off2, lod)
                if (args.len < 11) return;
                const srv = self.handle_map.get(args[1]) orelse HandleBinding{ .class = .srv, .slot = 0 };
                const smp = self.handle_map.get(args[2]) orelse HandleBinding{ .class = .sampler, .slot = 0 };
                const tex_b = try self.findOrCreateBinding(.sampled_image_2d, srv.slot, 0, 4);
                const smp_b = try self.findOrCreateBinding(.sampler, smp.slot, 0, 4);
                const coord = try self.makeVec2From2Scalars(blk, args[3], args[4]);
                const lod_v4 = try self.getValueAsVec4f(blk, args[10]);
                const lod = try self.extractLaneF32(blk, lod_v4, 0);
                const res = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{
                    .sample_2d_lod = .{ .texture_binding = tex_b, .sampler_binding = smp_b, .coord = coord, .lod = lod },
                });
                if (res_val_id) |rid| {
                    try self.val_map.put(self.allocator, rid, res);
                    try self.agg_map.put(self.allocator, rid, .{ .vec4 = res });
                }
            },
            DxOp.SAMPLE_BIAS => {
                // dx.op.sampleBias(op, srv, sampler, c0, c1, c2, c3, off0, off1, off2, bias, clamp)
                if (args.len < 11) return;
                const srv = self.handle_map.get(args[1]) orelse HandleBinding{ .class = .srv, .slot = 0 };
                const smp = self.handle_map.get(args[2]) orelse HandleBinding{ .class = .sampler, .slot = 0 };
                const tex_b = try self.findOrCreateBinding(.sampled_image_2d, srv.slot, 0, 4);
                const smp_b = try self.findOrCreateBinding(.sampler, smp.slot, 0, 4);
                const coord = try self.makeVec2From2Scalars(blk, args[3], args[4]);
                const bias_v4 = try self.getValueAsVec4f(blk, args[10]);
                const bias = try self.extractLaneF32(blk, bias_v4, 0);
                const res = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{
                    .sample_2d_bias = .{ .texture_binding = tex_b, .sampler_binding = smp_b, .coord = coord, .bias = bias },
                });
                if (res_val_id) |rid| {
                    try self.val_map.put(self.allocator, rid, res);
                    try self.agg_map.put(self.allocator, rid, .{ .vec4 = res });
                }
            },
            DxOp.SAMPLE_GRAD => {
                // dx.op.sampleGrad(op, srv, smp, c0, c1, c2, c3, off0, off1, off2, ddx0, ddx1, ddx2, ddy0, ddy1, ddy2, clamp)
                if (args.len < 15) return;
                const srv = self.handle_map.get(args[1]) orelse HandleBinding{ .class = .srv, .slot = 0 };
                const smp = self.handle_map.get(args[2]) orelse HandleBinding{ .class = .sampler, .slot = 0 };
                const tex_b = try self.findOrCreateBinding(.sampled_image_2d, srv.slot, 0, 4);
                const smp_b = try self.findOrCreateBinding(.sampler, smp.slot, 0, 4);
                const coord = try self.makeVec2From2Scalars(blk, args[3], args[4]);
                const ddx = try self.makeVec2From2Scalars(blk, args[10], args[11]);
                const ddy = try self.makeVec2From2Scalars(blk, args[13], args[14]);
                const res = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{
                    .sample_2d_grad = .{ .texture_binding = tex_b, .sampler_binding = smp_b, .coord = coord, .ddx = ddx, .ddy = ddy },
                });
                if (res_val_id) |rid| {
                    try self.val_map.put(self.allocator, rid, res);
                    try self.agg_map.put(self.allocator, rid, .{ .vec4 = res });
                }
            },
            DxOp.SAMPLE_CMP, DxOp.SAMPLE_CMP_LEVEL_ZERO => {
                if (args.len < 11) return;
                const srv = self.handle_map.get(args[1]) orelse HandleBinding{ .class = .srv, .slot = 0 };
                const smp = self.handle_map.get(args[2]) orelse HandleBinding{ .class = .sampler, .slot = 0 };
                const tex_b = try self.findOrCreateBinding(.sampled_image_2d, srv.slot, 0, 4);
                const smp_b = try self.findOrCreateBinding(.sampler, smp.slot, 0, 4);
                const coord = try self.makeVec2From2Scalars(blk, args[3], args[4]);
                const cmp_v4 = try self.getValueAsVec4f(blk, args[10]);
                const dref = try self.extractLaneF32(blk, cmp_v4, 0);
                const scalar_res = if (op_code == DxOp.SAMPLE_CMP_LEVEL_ZERO)
                    try self.ir_mod.emit(self.allocator, blk, ir.Type.f32_ty, .{
                        .sample_2d_dref_lz = .{ .texture_binding = tex_b, .sampler_binding = smp_b, .coord = coord, .dref = dref },
                    })
                else
                    try self.ir_mod.emit(self.allocator, blk, ir.Type.f32_ty, .{
                        .sample_2d_dref = .{ .texture_binding = tex_b, .sampler_binding = smp_b, .coord = coord, .dref = dref },
                    });
                const res = try self.splatScalarF32(blk, scalar_res);
                if (res_val_id) |rid| {
                    try self.val_map.put(self.allocator, rid, res);
                    try self.agg_map.put(self.allocator, rid, .{ .vec4 = res });
                }
            },
            DxOp.TEXTURE_LOAD => {
                // dx.op.textureLoad(op, srv, mipLevel, c0, c1, c2, off0, off1, off2)
                if (args.len < 5) return;
                const srv = self.handle_map.get(args[1]) orelse HandleBinding{ .class = .srv, .slot = 0 };
                const tex_b = try self.findOrCreateBinding(.sampled_image_2d, srv.slot, 0, 4);
                const cx = try self.getValueAsVec4i(blk, args[3]);
                const cy = try self.getValueAsVec4i(blk, args[4]);
                const cx_f = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{ .bitcast_vec4i_to_vec4f = cx });
                const cy_f = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{ .bitcast_vec4i_to_vec4f = cy });
                const cy_s = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{
                    .swizzle = .{ .src = cy_f, .swizzle = .{ 0, 0, 0, 0 }, .out_count = 4 },
                });
                const m_f = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{
                    .write_mask_merge = .{ .dst = cx_f, .src = cy_s, .mask = 0x2 },
                });
                const m_i = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4i, .{ .bitcast_vec4f_to_vec4i = m_f });
                const coord2i = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec2i, .{
                    .swizzle = .{ .src = m_i, .swizzle = .{ 0, 1, 0, 0 }, .out_count = 2 },
                });
                const lod_u = try self.getValueAsScalarU32(blk, args[2]);
                const lod_i = try self.ir_mod.emit(self.allocator, blk, ir.Type.i32_ty, .{ .bitcast_u32_to_i32 = lod_u });
                const res = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{
                    .texel_fetch_2d = .{ .texture_binding = tex_b, .coord = coord2i, .lod = lod_i },
                });
                if (res_val_id) |rid| {
                    try self.val_map.put(self.allocator, rid, res);
                    try self.agg_map.put(self.allocator, rid, .{ .vec4 = res });
                }
            },
            DxOp.BUFFER_LOAD, DxOp.RAW_BUFFER_LOAD => {
                // dx.op.bufferLoad(op, handle, index, elementOffset)
                if (args.len < 4) return;
                const hb = self.handle_map.get(args[1]) orelse HandleBinding{ .class = .srv, .slot = 0, .is_buffer = true };
                const dkind: ir.DescriptorKind = if (hb.class == .uav) .storage_buffer_rw else .storage_buffer_ro;
                const b_idx = try self.findOrCreateBinding(dkind, hb.slot, 0, 16);
                const idx_u = try self.getValueAsScalarU32(blk, args[2]);
                const off_u = try self.getValueAsScalarU32(blk, args[3]);
                const res = if (op_code == DxOp.RAW_BUFFER_LOAD)
                    try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{
                        .load_raw = .{ .binding_index = b_idx, .byte_offset = idx_u },
                    })
                else
                    try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{
                        .load_structured = .{ .binding_index = b_idx, .elem_index = idx_u, .byte_offset = off_u },
                    });
                if (res_val_id) |rid| {
                    try self.val_map.put(self.allocator, rid, res);
                    try self.agg_map.put(self.allocator, rid, .{ .vec4 = res });
                }
            },
            DxOp.BUFFER_STORE, DxOp.RAW_BUFFER_STORE => {
                // dx.op.bufferStore(op, handle, index, elemOff, v0, v1, v2, v3, mask)
                if (args.len < 9) return;
                const hb = self.handle_map.get(args[1]) orelse HandleBinding{ .class = .uav, .slot = 0, .is_buffer = true };
                const b_idx = try self.findOrCreateBinding(.storage_buffer_rw, hb.slot, 0, 16);
                const idx_u = try self.getValueAsScalarU32(blk, args[2]);
                const off_u = try self.getValueAsScalarU32(blk, args[3]);
                const v4 = try self.makeVec4From4Scalars(blk, args[4], args[5], args[6], args[7]);
                const mask: u4 = @truncate(@as(u64, @bitCast(self.getConstInt(args[8]) orelse 0xF)));
                if (op_code == DxOp.RAW_BUFFER_STORE) {
                    _ = try self.ir_mod.emit(self.allocator, blk, ir.Type.void_ty, .{
                        .store_raw = .{ .binding_index = b_idx, .byte_offset = idx_u, .value = v4, .write_mask = mask },
                    });
                } else {
                    _ = try self.ir_mod.emit(self.allocator, blk, ir.Type.void_ty, .{
                        .store_structured = .{ .binding_index = b_idx, .elem_index = idx_u, .byte_offset = off_u, .value = v4, .write_mask = mask },
                    });
                }
            },
            DxOp.THREAD_ID, DxOp.GROUP_ID, DxOp.THREAD_ID_IN_GROUP, DxOp.FLATTENED_THREAD_ID_IN_GROUP => {
                const io_idx = try self.ensureThreadIdIo();
                const tid = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec3u, .{
                    .load_input = .{ .io_index = io_idx },
                });
                const comp: u8 = if (args.len >= 2) @intCast(@min(self.getConstInt(args[1]) orelse 0, 2)) else 0;
                const lane_u = try self.ir_mod.emit(self.allocator, blk, ir.Type.u32_ty, .{
                    .extract = .{ .src = tid, .index = comp },
                });
                const lane_f = try self.ir_mod.emit(self.allocator, blk, ir.Type.f32_ty, .{
                    .bitcast_u32_to_f32 = lane_u,
                });
                const splat = try self.splatScalarF32(blk, lane_f);
                if (res_val_id) |rid| try self.val_map.put(self.allocator, rid, splat);
            },
            DxOp.FABS => {
                if (args.len < 2) return;
                const a = try self.getValueAsVec4f(blk, args[1]);
                const res = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{ .fabs = a });
                if (res_val_id) |rid| try self.val_map.put(self.allocator, rid, res);
            },
            DxOp.SATURATE => {
                if (args.len < 2) return;
                const a = try self.getValueAsVec4f(blk, args[1]);
                const res = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{ .fsat = a });
                if (res_val_id) |rid| try self.val_map.put(self.allocator, rid, res);
            },
            DxOp.SIN => {
                if (args.len < 2) return;
                const a = try self.getValueAsVec4f(blk, args[1]);
                const res = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{ .fsin = a });
                if (res_val_id) |rid| try self.val_map.put(self.allocator, rid, res);
            },
            DxOp.COS => {
                if (args.len < 2) return;
                const a = try self.getValueAsVec4f(blk, args[1]);
                const res = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{ .fcos = a });
                if (res_val_id) |rid| try self.val_map.put(self.allocator, rid, res);
            },
            DxOp.EXP => {
                if (args.len < 2) return;
                const a = try self.getValueAsVec4f(blk, args[1]);
                const res = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{ .fexp2 = a });
                if (res_val_id) |rid| try self.val_map.put(self.allocator, rid, res);
            },
            DxOp.LOG => {
                if (args.len < 2) return;
                const a = try self.getValueAsVec4f(blk, args[1]);
                const res = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{ .flog2 = a });
                if (res_val_id) |rid| try self.val_map.put(self.allocator, rid, res);
            },
            DxOp.FRC => {
                if (args.len < 2) return;
                const a = try self.getValueAsVec4f(blk, args[1]);
                const res = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{ .ffrc = a });
                if (res_val_id) |rid| try self.val_map.put(self.allocator, rid, res);
            },
            DxOp.SQRT => {
                if (args.len < 2) return;
                const a = try self.getValueAsVec4f(blk, args[1]);
                const res = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{ .fsqrt = a });
                if (res_val_id) |rid| try self.val_map.put(self.allocator, rid, res);
            },
            DxOp.RSQRT => {
                if (args.len < 2) return;
                const a = try self.getValueAsVec4f(blk, args[1]);
                const res = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{ .frsq = a });
                if (res_val_id) |rid| try self.val_map.put(self.allocator, rid, res);
            },
            DxOp.ROUND_NE => {
                if (args.len < 2) return;
                const a = try self.getValueAsVec4f(blk, args[1]);
                const res = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{ .fround_ne = a });
                if (res_val_id) |rid| try self.val_map.put(self.allocator, rid, res);
            },
            DxOp.ROUND_NI => {
                if (args.len < 2) return;
                const a = try self.getValueAsVec4f(blk, args[1]);
                const res = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{ .fround_ni = a });
                if (res_val_id) |rid| try self.val_map.put(self.allocator, rid, res);
            },
            DxOp.ROUND_PI => {
                if (args.len < 2) return;
                const a = try self.getValueAsVec4f(blk, args[1]);
                const res = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{ .fround_pi = a });
                if (res_val_id) |rid| try self.val_map.put(self.allocator, rid, res);
            },
            DxOp.ROUND_Z => {
                if (args.len < 2) return;
                const a = try self.getValueAsVec4f(blk, args[1]);
                const res = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{ .fround_z = a });
                if (res_val_id) |rid| try self.val_map.put(self.allocator, rid, res);
            },
            DxOp.FMIN => {
                if (args.len < 3) return;
                const a = try self.getValueAsVec4f(blk, args[1]);
                const b = try self.getValueAsVec4f(blk, args[2]);
                const res = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{ .fmin = .{ .lhs = a, .rhs = b } });
                if (res_val_id) |rid| try self.val_map.put(self.allocator, rid, res);
            },
            DxOp.FMAX => {
                if (args.len < 3) return;
                const a = try self.getValueAsVec4f(blk, args[1]);
                const b = try self.getValueAsVec4f(blk, args[2]);
                const res = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{ .fmax = .{ .lhs = a, .rhs = b } });
                if (res_val_id) |rid| try self.val_map.put(self.allocator, rid, res);
            },
            DxOp.IMIN, DxOp.IMAX => {
                if (args.len < 3) return;
                const a = try self.getValueAsVec4i(blk, args[1]);
                const b = try self.getValueAsVec4i(blk, args[2]);
                const ri = if (op_code == DxOp.IMIN)
                    try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4i, .{ .imin = .{ .lhs = a, .rhs = b } })
                else
                    try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4i, .{ .imax = .{ .lhs = a, .rhs = b } });
                const rf = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{ .bitcast_vec4i_to_vec4f = ri });
                if (res_val_id) |rid| try self.val_map.put(self.allocator, rid, rf);
            },
            DxOp.UMIN, DxOp.UMAX => {
                if (args.len < 3) return;
                const a = try self.getValueAsVec4u(blk, args[1]);
                const b = try self.getValueAsVec4u(blk, args[2]);
                const ru = if (op_code == DxOp.UMIN)
                    try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4u, .{ .umin = .{ .lhs = a, .rhs = b } })
                else
                    try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4u, .{ .umax = .{ .lhs = a, .rhs = b } });
                const rf = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{ .bitcast_vec4u_to_vec4f = ru });
                if (res_val_id) |rid| try self.val_map.put(self.allocator, rid, rf);
            },
            DxOp.FMA => {
                if (args.len < 4) return;
                const a = try self.getValueAsVec4f(blk, args[1]);
                const b = try self.getValueAsVec4f(blk, args[2]);
                const c = try self.getValueAsVec4f(blk, args[3]);
                const res = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{ .fmad = .{ .a = a, .b = b, .c = c } });
                if (res_val_id) |rid| try self.val_map.put(self.allocator, rid, res);
            },
            DxOp.DOT2 => {
                if (args.len < 5) return;
                const a = try self.makeVec4From4Scalars(blk, args[1], args[2], args[1], args[2]);
                const b = try self.makeVec4From4Scalars(blk, args[3], args[4], args[3], args[4]);
                const d = try self.ir_mod.emit(self.allocator, blk, ir.Type.f32_ty, .{ .dp2 = .{ .lhs = a, .rhs = b } });
                const splat = try self.splatScalarF32(blk, d);
                if (res_val_id) |rid| try self.val_map.put(self.allocator, rid, splat);
            },
            DxOp.DOT3 => {
                if (args.len < 7) return;
                const a = try self.makeVec4From4Scalars(blk, args[1], args[2], args[3], args[3]);
                const b = try self.makeVec4From4Scalars(blk, args[4], args[5], args[6], args[6]);
                const d = try self.ir_mod.emit(self.allocator, blk, ir.Type.f32_ty, .{ .dp3 = .{ .lhs = a, .rhs = b } });
                const splat = try self.splatScalarF32(blk, d);
                if (res_val_id) |rid| try self.val_map.put(self.allocator, rid, splat);
            },
            DxOp.DOT4 => {
                if (args.len < 9) return;
                const a = try self.makeVec4From4Scalars(blk, args[1], args[2], args[3], args[4]);
                const b = try self.makeVec4From4Scalars(blk, args[5], args[6], args[7], args[8]);
                const d = try self.ir_mod.emit(self.allocator, blk, ir.Type.f32_ty, .{ .dp4 = .{ .lhs = a, .rhs = b } });
                const splat = try self.splatScalarF32(blk, d);
                if (res_val_id) |rid| try self.val_map.put(self.allocator, rid, splat);
            },
            DxOp.DISCARD => {
                // dx.op.discard(op, cond): emit conditional demote block if cond provided
                if (args.len >= 2) {
                    const cond_v4 = try self.getValueAsVec4f(blk, args[1]);
                    const cond_f0 = try self.extractLaneF32(blk, cond_v4, 0);
                    const cond_b = try self.ir_mod.emit(self.allocator, blk, ir.Type.bool_ty, .{ .test_nonzero = cond_f0 });
                    _ = cond_b;
                }
                _ = try self.ir_mod.emit(self.allocator, blk, ir.Type.void_ty, .demote);
            },
            DxOp.DERIV_COARSE_X => {
                if (args.len < 2) return;
                const a = try self.getValueAsVec4f(blk, args[1]);
                const r = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{ .ddx_coarse = a });
                if (res_val_id) |rid| try self.val_map.put(self.allocator, rid, r);
            },
            DxOp.DERIV_COARSE_Y => {
                if (args.len < 2) return;
                const a = try self.getValueAsVec4f(blk, args[1]);
                const r = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{ .ddy_coarse = a });
                if (res_val_id) |rid| try self.val_map.put(self.allocator, rid, r);
            },
            DxOp.DERIV_FINE_X => {
                if (args.len < 2) return;
                const a = try self.getValueAsVec4f(blk, args[1]);
                const r = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{ .ddx_fine = a });
                if (res_val_id) |rid| try self.val_map.put(self.allocator, rid, r);
            },
            DxOp.DERIV_FINE_Y => {
                if (args.len < 2) return;
                const a = try self.getValueAsVec4f(blk, args[1]);
                const r = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{ .ddy_fine = a });
                if (res_val_id) |rid| try self.val_map.put(self.allocator, rid, r);
            },
            else => {
                if (res_val_id) |rid| {
                    try self.val_map.put(self.allocator, rid, try self.emitVec4Const(blk, .{ 0, 0, 0, 0 }));
                }
            },
        }
    }

    fn lowerAll(self: *Lowerer) DxilError!void {
        // Count basic blocks in the entry function
        var max_bb: u32 = @max(self.func.num_blocks, 1);
        for (self.func.insts.items) |inst| {
            if (inst.bb_idx + 1 > max_bb) max_bb = inst.bb_idx + 1;
        }
        for (0..max_bb) |_| {
            try self.bb_map.append(self.allocator, try self.ir_mod.addBlock(self.allocator));
        }

        // Pre-allocate temp slots for all PHI nodes and allocas
        for (self.func.insts.items) |inst| {
            const rid = inst.res_val_id orelse continue;
            if (inst.op == .phi) {
                try self.phi_temp_map.put(self.allocator, rid, self.allocTemp());
            } else if (inst.op == .alloca) {
                try self.alloca_temp_map.put(self.allocator, rid, self.allocTemp());
            }
        }

        // Lower instructions in order
        for (self.func.insts.items) |inst| {
            const blk = self.bb_map.items[inst.bb_idx];
            switch (inst.op) {
                .binop => |b| {
                    const is_fp = self.mod.getType(inst.res_ty).isFloat();
                    const res: ir.ValueId = if (is_fp) blk_fp: {
                        const lhs = try self.getValueAsVec4f(blk, b.lhs);
                        const rhs = try self.getValueAsVec4f(blk, b.rhs);
                        break :blk_fp switch (b.opcode) {
                            LlvmBinOp.ADD => try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{ .fadd = .{ .lhs = lhs, .rhs = rhs } }),
                            LlvmBinOp.SUB => blk_sub: {
                                const neg_r = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{ .fneg = rhs });
                                break :blk_sub try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{ .fadd = .{ .lhs = lhs, .rhs = neg_r } });
                            },
                            LlvmBinOp.MUL => try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{ .fmul = .{ .lhs = lhs, .rhs = rhs } }),
                            LlvmBinOp.SDIV => try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{ .fdiv = .{ .lhs = lhs, .rhs = rhs } }),
                            else => try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{ .fadd = .{ .lhs = lhs, .rhs = rhs } }),
                        };
                    } else blk_int: {
                        const res_vec: ir.ValueId = switch (b.opcode) {
                            LlvmBinOp.ADD => blk_op: {
                                const l = try self.getValueAsVec4i(blk, b.lhs);
                                const r = try self.getValueAsVec4i(blk, b.rhs);
                                const v = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4i, .{ .iadd = .{ .lhs = l, .rhs = r } });
                                break :blk_op try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{ .bitcast_vec4i_to_vec4f = v });
                            },
                            LlvmBinOp.SUB => blk_op: {
                                const l = try self.getValueAsVec4i(blk, b.lhs);
                                const r = try self.getValueAsVec4i(blk, b.rhs);
                                const nr = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4i, .{ .ineg = r });
                                const v = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4i, .{ .iadd = .{ .lhs = l, .rhs = nr } });
                                break :blk_op try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{ .bitcast_vec4i_to_vec4f = v });
                            },
                            LlvmBinOp.MUL => blk_op: {
                                const l = try self.getValueAsVec4i(blk, b.lhs);
                                const r = try self.getValueAsVec4i(blk, b.rhs);
                                const v = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4i, .{ .imul_lo = .{ .lhs = l, .rhs = r } });
                                break :blk_op try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{ .bitcast_vec4i_to_vec4f = v });
                            },
                            LlvmBinOp.UDIV, LlvmBinOp.SDIV => blk_op: {
                                const l = try self.getValueAsVec4u(blk, b.lhs);
                                const r = try self.getValueAsVec4u(blk, b.rhs);
                                const v = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4u, .{ .udiv = .{ .lhs = l, .rhs = r } });
                                break :blk_op try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{ .bitcast_vec4u_to_vec4f = v });
                            },
                            LlvmBinOp.UREM, LlvmBinOp.SREM => blk_op: {
                                const l = try self.getValueAsVec4u(blk, b.lhs);
                                const r = try self.getValueAsVec4u(blk, b.rhs);
                                const v = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4u, .{ .umod = .{ .lhs = l, .rhs = r } });
                                break :blk_op try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{ .bitcast_vec4u_to_vec4f = v });
                            },
                            LlvmBinOp.SHL => blk_op: {
                                const l = try self.getValueAsVec4u(blk, b.lhs);
                                const r = try self.getValueAsVec4u(blk, b.rhs);
                                const v = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4u, .{ .ishl = .{ .lhs = l, .rhs = r } });
                                break :blk_op try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{ .bitcast_vec4u_to_vec4f = v });
                            },
                            LlvmBinOp.LSHR => blk_op: {
                                const l = try self.getValueAsVec4u(blk, b.lhs);
                                const r = try self.getValueAsVec4u(blk, b.rhs);
                                const v = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4u, .{ .ushr = .{ .lhs = l, .rhs = r } });
                                break :blk_op try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{ .bitcast_vec4u_to_vec4f = v });
                            },
                            LlvmBinOp.ASHR => blk_op: {
                                const l = try self.getValueAsVec4i(blk, b.lhs);
                                const r = try self.getValueAsVec4i(blk, b.rhs);
                                const v = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4i, .{ .ishr = .{ .lhs = l, .rhs = r } });
                                break :blk_op try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{ .bitcast_vec4i_to_vec4f = v });
                            },
                            LlvmBinOp.AND => blk_op: {
                                const l = try self.getValueAsVec4u(blk, b.lhs);
                                const r = try self.getValueAsVec4u(blk, b.rhs);
                                const v = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4u, .{ .bit_and = .{ .lhs = l, .rhs = r } });
                                break :blk_op try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{ .bitcast_vec4u_to_vec4f = v });
                            },
                            LlvmBinOp.OR => blk_op: {
                                const l = try self.getValueAsVec4u(blk, b.lhs);
                                const r = try self.getValueAsVec4u(blk, b.rhs);
                                const v = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4u, .{ .bit_or = .{ .lhs = l, .rhs = r } });
                                break :blk_op try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{ .bitcast_vec4u_to_vec4f = v });
                            },
                            LlvmBinOp.XOR => blk_op: {
                                const l = try self.getValueAsVec4u(blk, b.lhs);
                                const r = try self.getValueAsVec4u(blk, b.rhs);
                                const v = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4u, .{ .bit_xor = .{ .lhs = l, .rhs = r } });
                                break :blk_op try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{ .bitcast_vec4u_to_vec4f = v });
                            },
                            else => try self.emitVec4Const(blk, .{ 0, 0, 0, 0 }),
                        };
                        break :blk_int res_vec;
                    };
                    if (inst.res_val_id) |rid| try self.val_map.put(self.allocator, rid, res);
                },
                .cast => |c| {
                    const res: ir.ValueId = switch (c.opcode) {
                        LlvmCastOp.FPTOUI => blk_c: {
                            const s = try self.getValueAsVec4f(blk, c.src);
                            const u = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4u, .{ .ftou = s });
                            break :blk_c try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{ .bitcast_vec4u_to_vec4f = u });
                        },
                        LlvmCastOp.FPTOSI => blk_c: {
                            const s = try self.getValueAsVec4f(blk, c.src);
                            const si = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4i, .{ .ftoi = s });
                            break :blk_c try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{ .bitcast_vec4i_to_vec4f = si });
                        },
                        LlvmCastOp.UITOFP => blk_c: {
                            const u = try self.getValueAsVec4u(blk, c.src);
                            break :blk_c try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{ .utof = u });
                        },
                        LlvmCastOp.SITOFP => blk_c: {
                            const si = try self.getValueAsVec4i(blk, c.src);
                            break :blk_c try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{ .itof = si });
                        },
                        else => try self.getValueAsVec4f(blk, c.src),
                    };
                    if (inst.res_val_id) |rid| try self.val_map.put(self.allocator, rid, res);
                },
                .cmp => |cm| {
                    const mask_u: ir.ValueId = if (cm.pred < 16) blk_fc: {
                        const l = try self.getValueAsVec4f(blk, cm.lhs);
                        const r = try self.getValueAsVec4f(blk, cm.rhs);
                        break :blk_fc switch (cm.pred) {
                            LlvmCmpPred.FCMP_OEQ, LlvmCmpPred.FCMP_UEQ => try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4u, .{ .feq = .{ .lhs = l, .rhs = r } }),
                            LlvmCmpPred.FCMP_ONE, LlvmCmpPred.FCMP_UNE => try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4u, .{ .fne = .{ .lhs = l, .rhs = r } }),
                            LlvmCmpPred.FCMP_OLT, LlvmCmpPred.FCMP_ULT => try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4u, .{ .flt = .{ .lhs = l, .rhs = r } }),
                            LlvmCmpPred.FCMP_OGE, LlvmCmpPred.FCMP_UGE => try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4u, .{ .fge = .{ .lhs = l, .rhs = r } }),
                            LlvmCmpPred.FCMP_OGT, LlvmCmpPred.FCMP_UGT => try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4u, .{ .flt = .{ .lhs = r, .rhs = l } }),
                            LlvmCmpPred.FCMP_OLE, LlvmCmpPred.FCMP_ULE => try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4u, .{ .fge = .{ .lhs = r, .rhs = l } }),
                            else => try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4u, .{ .const_vec4u = .{ 0, 0, 0, 0 } }),
                        };
                    } else blk_ic: {
                        const is_unsigned = (cm.pred >= LlvmCmpPred.ICMP_UGT and cm.pred <= LlvmCmpPred.ICMP_ULE);
                        if (is_unsigned) {
                            const l = try self.getValueAsVec4u(blk, cm.lhs);
                            const r = try self.getValueAsVec4u(blk, cm.rhs);
                            break :blk_ic switch (cm.pred) {
                                LlvmCmpPred.ICMP_ULT => try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4u, .{ .ult = .{ .lhs = l, .rhs = r } }),
                                LlvmCmpPred.ICMP_UGE => try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4u, .{ .uge = .{ .lhs = l, .rhs = r } }),
                                LlvmCmpPred.ICMP_UGT => try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4u, .{ .ult = .{ .lhs = r, .rhs = l } }),
                                LlvmCmpPred.ICMP_ULE => try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4u, .{ .uge = .{ .lhs = r, .rhs = l } }),
                                else => try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4u, .{ .const_vec4u = .{ 0, 0, 0, 0 } }),
                            };
                        } else {
                            const l = try self.getValueAsVec4i(blk, cm.lhs);
                            const r = try self.getValueAsVec4i(blk, cm.rhs);
                            break :blk_ic switch (cm.pred) {
                                LlvmCmpPred.ICMP_EQ => try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4u, .{ .ieq = .{ .lhs = l, .rhs = r } }),
                                LlvmCmpPred.ICMP_NE => try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4u, .{ .ine = .{ .lhs = l, .rhs = r } }),
                                LlvmCmpPred.ICMP_SLT => try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4u, .{ .ilt = .{ .lhs = l, .rhs = r } }),
                                LlvmCmpPred.ICMP_SGE => try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4u, .{ .ige = .{ .lhs = l, .rhs = r } }),
                                LlvmCmpPred.ICMP_SGT => try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4u, .{ .ilt = .{ .lhs = r, .rhs = l } }),
                                LlvmCmpPred.ICMP_SLE => try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4u, .{ .ige = .{ .lhs = r, .rhs = l } }),
                                else => try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4u, .{ .const_vec4u = .{ 0, 0, 0, 0 } }),
                            };
                        }
                    };
                    const mask_f = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{ .bitcast_vec4u_to_vec4f = mask_u });
                    if (inst.res_val_id) |rid| try self.val_map.put(self.allocator, rid, mask_f);
                },
                .select => |sel| {
                    const cond = try self.getValueAsVec4f(blk, sel.cond);
                    const tv = try self.getValueAsVec4f(blk, sel.true_val);
                    const fv = try self.getValueAsVec4f(blk, sel.false_val);
                    const res = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{
                        .movc = .{ .cond = cond, .true_val = tv, .false_val = fv },
                    });
                    if (inst.res_val_id) |rid| try self.val_map.put(self.allocator, rid, res);
                },
                .call => |c| {
                    const name = self.mod.getFunctionName(c.callee_val_id) orelse "";
                    if (std.mem.startsWith(u8, name, "dx.op.")) {
                        try self.lowerDxOp(blk, inst.res_val_id, c.args);
                    } else if (inst.res_val_id) |rid| {
                        try self.val_map.put(self.allocator, rid, try self.emitVec4Const(blk, .{ 0, 0, 0, 0 }));
                    }
                },
                .extract_value => |ev| {
                    const lane: u8 = @intCast(@min(ev.index, 3));
                    if (self.agg_map.get(ev.agg)) |agg| {
                        const base = if (agg.vec4 != ir.INVALID_VALUE) agg.vec4 else try self.emitVec4Const(blk, .{ 0, 0, 0, 0 });
                        const f = try self.extractLaneF32(blk, base, lane);
                        const sp = try self.splatScalarF32(blk, f);
                        if (inst.res_val_id) |rid| try self.val_map.put(self.allocator, rid, sp);
                    } else {
                        const base = try self.getValueAsVec4f(blk, ev.agg);
                        const f = try self.extractLaneF32(blk, base, lane);
                        const sp = try self.splatScalarF32(blk, f);
                        if (inst.res_val_id) |rid| try self.val_map.put(self.allocator, rid, sp);
                    }
                },
                .insert_value => |iv| {
                    const base = try self.getValueAsVec4f(blk, iv.agg);
                    const v = try self.getValueAsVec4f(blk, iv.val);
                    const lane: u2 = @intCast(@min(iv.index, 3));
                    const vs = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{
                        .swizzle = .{ .src = v, .swizzle = .{ 0, 0, 0, 0 }, .out_count = 4 },
                    });
                    const merged = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{
                        .write_mask_merge = .{ .dst = base, .src = vs, .mask = @as(u4, 1) << lane },
                    });
                    if (inst.res_val_id) |rid| {
                        try self.val_map.put(self.allocator, rid, merged);
                        try self.agg_map.put(self.allocator, rid, .{ .vec4 = merged });
                    }
                },
                .phi => {
                    if (inst.res_val_id) |rid| {
                        if (self.phi_temp_map.get(rid)) |t_reg| {
                            const loaded = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{
                                .load_temp = .{ .temp_reg = t_reg },
                            });
                            try self.val_map.put(self.allocator, rid, loaded);
                        }
                    }
                },
                .alloca => {},
                .load => |ld| {
                    if (self.alloca_temp_map.get(ld.ptr)) |t_reg| {
                        const v = try self.ir_mod.emit(self.allocator, blk, ir.Type.vec4f, .{ .load_temp = .{ .temp_reg = t_reg } });
                        if (inst.res_val_id) |rid| try self.val_map.put(self.allocator, rid, v);
                    } else if (inst.res_val_id) |rid| {
                        try self.val_map.put(self.allocator, rid, try self.emitVec4Const(blk, .{ 0, 0, 0, 0 }));
                    }
                },
                .store => |st| {
                    if (self.alloca_temp_map.get(st.ptr)) |t_reg| {
                        const v = try self.getValueAsVec4f(blk, st.val);
                        _ = try self.ir_mod.emit(self.allocator, blk, ir.Type.void_ty, .{
                            .store_temp = .{ .temp_reg = t_reg, .value = v },
                        });
                    }
                },
                .br => |br| {
                    if (br.target_bb < self.bb_map.items.len) {
                        try self.emitPhiCopiesForEdge(inst.bb_idx, br.target_bb, blk);
                        self.ir_mod.blocks.items[blk].terminator = .{ .branch = self.bb_map.items[br.target_bb] };
                    }
                },
                .cond_br => |cb| {
                    const cond_v4 = try self.getValueAsVec4f(blk, cb.cond);
                    const cond_f0 = try self.extractLaneF32(blk, cond_v4, 0);
                    const cond_b = try self.ir_mod.emit(self.allocator, blk, ir.Type.bool_ty, .{ .test_nonzero = cond_f0 });
                    const t_bb = if (cb.true_bb < self.bb_map.items.len) self.bb_map.items[cb.true_bb] else blk;
                    const f_bb = if (cb.false_bb < self.bb_map.items.len) self.bb_map.items[cb.false_bb] else blk;

                    // Emit structured selection merge pointing to the common post-dominator (last BB if diamond)
                    const merge_bb = self.findSelectionMerge(cb.true_bb, cb.false_bb);
                    if (merge_bb) |mb| {
                        self.ir_mod.blocks.items[blk].merge = .{ .selection = .{ .merge_block = self.bb_map.items[mb] } };
                    }
                    self.ir_mod.blocks.items[blk].terminator = .{
                        .cond_branch = .{ .cond = cond_b, .true_block = t_bb, .false_block = f_bb },
                    };
                },
                .ret => {
                    self.ir_mod.blocks.items[blk].terminator = .ret;
                },
                .nop => {},
            }
        }

        // Ensure every basic block has a valid terminator.
        for (self.ir_mod.blocks.items) |*b| {
            if (b.terminator == .none) b.terminator = .ret;
        }
    }

    fn findSelectionMerge(self: *const Lowerer, t_bb: u32, f_bb: u32) ?u32 {
        var t_target: ?u32 = null;
        var f_target: ?u32 = null;
        for (self.func.insts.items) |inst| {
            if (inst.bb_idx == t_bb and inst.op == .br) t_target = inst.op.br.target_bb;
            if (inst.bb_idx == f_bb and inst.op == .br) f_target = inst.op.br.target_bb;
        }
        if (t_target != null and f_target != null and t_target.? == f_target.?) return t_target.?;
        if (t_target != null and t_target.? == f_bb) return f_bb;
        if (f_target != null and f_target.? == t_bb) return t_bb;
        if (self.bb_map.items.len > 0) return @intCast(self.bb_map.items.len - 1);
        return null;
    }
};

fn mapStage(pt: dxbc.ProgramType) DxilError!ir.ShaderStage {
    return switch (pt) {
        .vertex => .vertex,
        .pixel => .fragment,
        .compute => .compute,
        else => error.UnsupportedStage,
    };
}

fn mapBuiltin(stage: ir.ShaderStage, dir: ir.IoDirection, sv: dxbc.SystemValueType, sem: []const u8) ir.Builtin {
    switch (sv) {
        .position => {
            if (stage == .fragment and dir == .input) return .frag_coord;
            if ((stage == .vertex and dir == .output) or stage == .geometry) return .position;
            return .none;
        },
        .target => return if (stage == .fragment and dir == .output) .frag_color else .none,
        .depth => return if (stage == .fragment and dir == .output) .frag_depth else .none,
        .is_front_face => return if (stage == .fragment and dir == .input) .front_facing else .none,
        .vertex_id => return if (stage == .vertex and dir == .input) .vertex_id else .none,
        .instance_id => return if (stage == .vertex and dir == .input) .instance_id else .none,
        else => {},
    }
    if (std.ascii.eqlIgnoreCase(sem, "SV_Position")) {
        if (stage == .fragment and dir == .input) return .frag_coord;
        if ((stage == .vertex and dir == .output) or stage == .geometry) return .position;
        return .none;
    }
    if (std.ascii.eqlIgnoreCase(sem, "SV_Target")) return if (stage == .fragment and dir == .output) .frag_color else .none;
    if (std.ascii.eqlIgnoreCase(sem, "SV_Depth")) return if (stage == .fragment and dir == .output) .frag_depth else .none;
    if (std.ascii.eqlIgnoreCase(sem, "SV_IsFrontFace")) return if (stage == .fragment and dir == .input) .front_facing else .none;
    if (std.ascii.eqlIgnoreCase(sem, "SV_VertexID")) return if (stage == .vertex and dir == .input) .vertex_id else .none;
    if (std.ascii.eqlIgnoreCase(sem, "SV_InstanceID")) return if (stage == .vertex and dir == .input) .instance_id else .none;
    return .none;
}

fn mapIoType(comp: dxbc.RegisterComponentType, builtin: ir.Builtin) ir.Type {
    return switch (builtin) {
        .vertex_id, .instance_id => ir.Type.u32_ty,
        .front_facing => ir.Type.bool_ty,
        .frag_depth => ir.Type.f32_ty,
        .global_invocation_id => ir.Type.vec3u,
        else => switch (comp) {
            .uint32 => ir.Type.vec4u,
            .sint32 => ir.Type.vec4i,
            else => ir.Type.vec4f,
        },
    };
}

/// Lowers a decoded `DxilModule` into a Bitters `ir.IrModule`.
pub fn lowerDxilToIr(allocator: std.mem.Allocator, mod: *const DxilModule) DxilError!ir.IrModule {
    const stage = try mapStage(mod.header.programType());
    if (mod.defined_funcs.items.len == 0) return error.MissingEntryPoint;

    // Pick entry function (matching dx.entryPoints if present, else first defined function).
    var entry_func: *const DecodedFunction = &mod.defined_funcs.items[0];
    if (mod.entry_func_val_id) |ep_vid| {
        for (mod.defined_funcs.items) |*df| {
            if (df.func_index < mod.functions.items.len and mod.functions.items[df.func_index].value_id == ep_vid) {
                entry_func = df;
                break;
            }
        }
    }

    var ir_mod = ir.IrModule{
        .stage = stage,
        .workgroup_size = mod.workgroup_size,
    };
    errdefer ir_mod.deinit(allocator);

    // Register input/output signature variables matching Bitters DXBC register-to-location convention.
    for (mod.inputs) |el| {
        const builtin = mapBuiltin(stage, .input, el.system_value_type, el.semantic_name);
        var exists = false;
        for (ir_mod.io_vars.items) |existing| {
            if (existing.direction == .input and existing.register == el.register and existing.builtin == builtin) {
                exists = true;
                break;
            }
        }
        if (exists) continue;
        try ir_mod.io_vars.append(allocator, .{
            .register = el.register,
            .direction = .input,
            .location = if (builtin == .none) el.register else 0,
            .builtin = builtin,
            .ty = mapIoType(el.component_type, builtin),
            .semantic_name = el.semantic_name,
            .semantic_index = el.semantic_index,
        });
    }
    for (mod.outputs) |el| {
        const builtin = mapBuiltin(stage, .output, el.system_value_type, el.semantic_name);
        var exists = false;
        for (ir_mod.io_vars.items) |existing| {
            if (existing.direction == .output and existing.register == el.register and existing.builtin == builtin) {
                exists = true;
                break;
            }
        }
        if (exists) continue;
        try ir_mod.io_vars.append(allocator, .{
            .register = el.register,
            .direction = .output,
            .location = if (builtin == .none or builtin == .frag_color) el.register else 0,
            .builtin = builtin,
            .ty = mapIoType(el.component_type, builtin),
            .semantic_name = el.semantic_name,
            .semantic_index = el.semantic_index,
        });
    }

    var lowerer = Lowerer{
        .allocator = allocator,
        .mod = mod,
        .func = entry_func,
        .ir_mod = &ir_mod,
    };
    defer lowerer.deinit();

    try lowerer.lowerAll();
    return ir_mod;
}

/// End-to-end DXIL -> Bitters IR -> SPIR-V 1.6 compiler.
/// Caller owns the returned `[]u32` SPIR-V binary word slice.
pub fn dxilToSpirv(allocator: std.mem.Allocator, bytes: []const u8) ![]u32 {
    var decoded = try decodeDxil(allocator, bytes);
    defer decoded.deinit(allocator);

    var ir_mod = try lowerDxilToIr(allocator, &decoded);
    defer ir_mod.deinit(allocator);

    _ = try ir.optimize(allocator, &ir_mod);
    return spirv.emitSpirv(allocator, &ir_mod);
}

// ============================================================================
// Self-contained DXIL Container Builder & Unit Tests
// ============================================================================

fn buildSignatureBytes(allocator: std.mem.Allocator, elems: []const dxbc.SignatureElement) ![]u8 {
    var buf: std.ArrayList(u8) = .empty;
    errdefer buf.deinit(allocator);
    try buf.appendSlice(allocator, &std.mem.toBytes(std.mem.nativeToLittle(u32, @intCast(elems.len))));
    try buf.appendSlice(allocator, &std.mem.toBytes(std.mem.nativeToLittle(u32, 8)));

    const table_end: u32 = 8 + @as(u32, @intCast(elems.len)) * 24;
    var name_offs = try allocator.alloc(u32, elems.len);
    defer allocator.free(name_offs);
    var cur_off: u32 = table_end;
    for (elems, 0..) |el, i| {
        name_offs[i] = cur_off;
        cur_off += @intCast(el.semantic_name.len + 1);
    }

    for (elems, 0..) |el, i| {
        try buf.appendSlice(allocator, &std.mem.toBytes(std.mem.nativeToLittle(u32, name_offs[i])));
        try buf.appendSlice(allocator, &std.mem.toBytes(std.mem.nativeToLittle(u32, el.semantic_index)));
        try buf.appendSlice(allocator, &std.mem.toBytes(std.mem.nativeToLittle(u32, @intFromEnum(el.system_value_type))));
        try buf.appendSlice(allocator, &std.mem.toBytes(std.mem.nativeToLittle(u32, @intFromEnum(el.component_type))));
        try buf.appendSlice(allocator, &std.mem.toBytes(std.mem.nativeToLittle(u32, el.register)));
        const masks: u32 = @as(u32, el.mask) | (@as(u32, el.read_write_mask) << 8);
        try buf.appendSlice(allocator, &std.mem.toBytes(std.mem.nativeToLittle(u32, masks)));
    }
    for (elems) |el| {
        try buf.appendSlice(allocator, el.semantic_name);
        try buf.append(allocator, 0);
    }
    while ((buf.items.len & 3) != 0) try buf.append(allocator, 0);
    return buf.toOwnedSlice(allocator);
}

/// Builds a valid DXBC container containing ISGN, OSGN, and a DXIL chunk wrapping `bitcode_bytes`.
pub fn buildTestDxilContainer(
    allocator: std.mem.Allocator,
    prog_type: dxbc.ProgramType,
    major: u32,
    minor: u32,
    inputs: []const dxbc.SignatureElement,
    outputs: []const dxbc.SignatureElement,
    bitcode_bytes: []const u8,
) ![]u8 {
    const isgn = try buildSignatureBytes(allocator, inputs);
    defer allocator.free(isgn);
    const osgn = try buildSignatureBytes(allocator, outputs);
    defer allocator.free(osgn);

    // Build DXIL chunk payload: 24-byte header + bitcode (4-byte aligned)
    var dxil_chunk: std.ArrayList(u8) = .empty;
    defer dxil_chunk.deinit(allocator);

    const prog_ver: u32 = (@as(u32, @intFromEnum(prog_type)) << 16) | ((major & 0xF) << 4) | (minor & 0xF);
    const bc_padded_len: u32 = @intCast((bitcode_bytes.len + 3) & ~@as(usize, 3));
    const total_u32s: u32 = (24 + bc_padded_len) / 4;

    try dxil_chunk.appendSlice(allocator, &std.mem.toBytes(std.mem.nativeToLittle(u32, prog_ver)));
    try dxil_chunk.appendSlice(allocator, &std.mem.toBytes(std.mem.nativeToLittle(u32, total_u32s)));
    try dxil_chunk.appendSlice(allocator, &std.mem.toBytes(std.mem.nativeToLittle(u32, DXIL_MAGIC)));
    try dxil_chunk.appendSlice(allocator, &std.mem.toBytes(std.mem.nativeToLittle(u32, (1 << 8) | 0))); // DXIL 1.0
    try dxil_chunk.appendSlice(allocator, &std.mem.toBytes(std.mem.nativeToLittle(u32, 16))); // bitcode_offset relative to byte 8
    try dxil_chunk.appendSlice(allocator, &std.mem.toBytes(std.mem.nativeToLittle(u32, @intCast(bitcode_bytes.len))));
    try dxil_chunk.appendSlice(allocator, bitcode_bytes);
    while ((dxil_chunk.items.len & 3) != 0) try dxil_chunk.append(allocator, 0);

    const chunks = [_]struct { tag: [4]u8, data: []const u8 }{
        .{ .tag = dxbc.FourCC.ISGN, .data = isgn },
        .{ .tag = dxbc.FourCC.OSGN, .data = osgn },
        .{ .tag = DXIL_FOURCC, .data = dxil_chunk.items },
    };

    const header_size: u32 = 32 + @as(u32, chunks.len) * 4;
    var total_size: u32 = header_size;
    var offsets: [chunks.len]u32 = undefined;
    for (chunks, 0..) |c, i| {
        offsets[i] = total_size;
        total_size += 8 + @as(u32, @intCast(c.data.len));
    }

    var out = try allocator.alloc(u8, total_size);
    @memset(out, 0);
    @memcpy(out[0..4], &dxbc.DXBC_MAGIC);
    std.mem.writeInt(u32, out[20..24], 1, .little);
    std.mem.writeInt(u32, out[24..28], total_size, .little);
    std.mem.writeInt(u32, out[28..32], chunks.len, .little);
    for (chunks, 0..) |c, i| {
        std.mem.writeInt(u32, out[32 + i * 4 ..][0..4], offsets[i], .little);
        @memcpy(out[offsets[i] .. offsets[i] + 4], &c.tag);
        std.mem.writeInt(u32, out[offsets[i] + 4 ..][0..4], @intCast(c.data.len), .little);
        @memcpy(out[offsets[i] + 8 .. offsets[i] + 8 + c.data.len], c.data);
    }
    return out;
}

fn writeSymEntry(bw: *BitWriter, allocator: std.mem.Allocator, aw: u6, val_id: u32, name: []const u8) !void {
    var ops = try allocator.alloc(u64, 1 + name.len);
    defer allocator.free(ops);
    ops[0] = val_id;
    for (name, 0..) |ch, i| ops[1 + i] = ch;
    try bw.writeUnabbrevRecord(allocator, aw, SymtabCode.ENTRY, ops);
}

fn writeMdStr(bw: *BitWriter, allocator: std.mem.Allocator, aw: u6, code: u32, s: []const u8) !void {
    var ops = try allocator.alloc(u64, s.len);
    defer allocator.free(ops);
    for (s, 0..) |ch, i| ops[i] = ch;
    try bw.writeUnabbrevRecord(allocator, aw, code, ops);
}

fn encodeSignedVbr(v: i64) u64 {
    if (v >= 0) return @as(u64, @intCast(v)) << 1;
    return (@as(u64, @intCast(-v)) << 1) | 1;
}

test "DXIL SM 6.0 Vertex Shader (loadInput + fma + storeOutput) compiles to valid SPIR-V 1.6" {
    const allocator = std.testing.allocator;
    var bw = BitWriter{};
    defer bw.deinit(allocator);
    try bw.bytes.appendSlice(allocator, &LLVM_IR_MAGIC);

    const mod_len = try bw.enterSubblock(allocator, 2, BlockId.MODULE, 3);

    // TYPE_BLOCK: 0=void, 1=f32, 2=i32, 3=i8, 4=fn()->void, 5=fn(i32,i32,i32,i8,i32)->f32, 6=fn(i32,i32,i32,i8,f32)->void, 7=fn(i32,f32,f32,f32)->f32
    const ty_len = try bw.enterSubblock(allocator, 3, BlockId.TYPE_NEW, 4);
    try bw.writeUnabbrevRecord(allocator, 4, TypeCode.VOID, &.{}); // 0
    try bw.writeUnabbrevRecord(allocator, 4, TypeCode.FLOAT, &.{}); // 1
    try bw.writeUnabbrevRecord(allocator, 4, TypeCode.INTEGER, &.{32}); // 2
    try bw.writeUnabbrevRecord(allocator, 4, TypeCode.INTEGER, &.{8}); // 3
    try bw.writeUnabbrevRecord(allocator, 4, TypeCode.FUNCTION, &.{ 0, 0 }); // 4: ()->void
    try bw.writeUnabbrevRecord(allocator, 4, TypeCode.FUNCTION, &.{ 0, 1, 2, 2, 2, 3, 2 }); // 5: loadInput
    try bw.writeUnabbrevRecord(allocator, 4, TypeCode.FUNCTION, &.{ 0, 0, 2, 2, 2, 3, 1 }); // 6: storeOutput
    try bw.writeUnabbrevRecord(allocator, 4, TypeCode.FUNCTION, &.{ 0, 1, 2, 1, 1, 1 }); // 7: fma
    try bw.endSubblock(allocator, 4, ty_len);

    // Functions (global values 0..3):
    // 0: main (def), 1: dx.op.loadInput.f32 (proto), 2: dx.op.storeOutput.f32 (proto), 3: dx.op.tertiary.f32 (proto)
    try bw.writeUnabbrevRecord(allocator, 3, ModuleCode.FUNCTION, &.{ 4, 0, 0, 0 });
    try bw.writeUnabbrevRecord(allocator, 3, ModuleCode.FUNCTION, &.{ 5, 0, 1, 0 });
    try bw.writeUnabbrevRecord(allocator, 3, ModuleCode.FUNCTION, &.{ 6, 0, 1, 0 });
    try bw.writeUnabbrevRecord(allocator, 3, ModuleCode.FUNCTION, &.{ 7, 0, 1, 0 });

    // Global constants (values 4..12):
    const c_len = try bw.enterSubblock(allocator, 3, BlockId.CONSTANTS, 4);
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.SETTYPE, &.{2}); // i32
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.INTEGER, &.{encodeSignedVbr(DxOp.LOAD_INPUT)}); // 4
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.INTEGER, &.{encodeSignedVbr(DxOp.STORE_OUTPUT)}); // 5
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.INTEGER, &.{encodeSignedVbr(DxOp.FMA)}); // 6
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.INTEGER, &.{encodeSignedVbr(0)}); // 7: i32 0
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.SETTYPE, &.{3}); // i8
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.INTEGER, &.{encodeSignedVbr(0)}); // 8: col 0
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.INTEGER, &.{encodeSignedVbr(1)}); // 9: col 1
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.INTEGER, &.{encodeSignedVbr(2)}); // 10: col 2
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.INTEGER, &.{encodeSignedVbr(3)}); // 11: col 3
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.SETTYPE, &.{1}); // f32
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.FLOAT, &.{@as(u32, @bitCast(@as(f32, 2.0)))}); // 12: 2.0f
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.FLOAT, &.{@as(u32, @bitCast(@as(f32, 0.5)))}); // 13: 0.5f
    try bw.endSubblock(allocator, 4, c_len);

    // Value symtab
    const sym_len = try bw.enterSubblock(allocator, 3, BlockId.VALUE_SYMTAB, 4);
    try writeSymEntry(&bw, allocator, 4, 0, "main");
    try writeSymEntry(&bw, allocator, 4, 1, "dx.op.loadInput.f32");
    try writeSymEntry(&bw, allocator, 4, 2, "dx.op.storeOutput.f32");
    try writeSymEntry(&bw, allocator, 4, 3, "dx.op.tertiary.f32");
    try bw.endSubblock(allocator, 4, sym_len);

    // Function body for main (first local value ID = 14)
    const fn_len = try bw.enterSubblock(allocator, 3, BlockId.FUNCTION, 4);
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.DECLAREBLOCKS, &.{1});
    // val 14: x = loadInput(4, 0, 0, col0=8, 0)
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.INST_CALL, &.{ 0, 0, 14 - 1, 14 - 4, 14 - 7, 14 - 7, 14 - 8, 14 - 7 });
    // val 15: y = loadInput(4, 0, 0, col1=9, 0)
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.INST_CALL, &.{ 0, 0, 15 - 1, 15 - 4, 15 - 7, 15 - 7, 15 - 9, 15 - 7 });
    // val 16: x2 = fma(47, x=14, 2.0=12, 0.5=13)
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.INST_CALL, &.{ 0, 0, 16 - 3, 16 - 6, 16 - 14, 16 - 12, 16 - 13 });
    // void: storeOutput(5, 0, 0, col0=8, x2=16) (next_val_id = 17)
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.INST_CALL, &.{ 0, 0, 17 - 2, 17 - 5, 17 - 7, 17 - 7, 17 - 8, 17 - 16 });
    // void: storeOutput(5, 0, 0, col1=9, y=15)
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.INST_CALL, &.{ 0, 0, 17 - 2, 17 - 5, 17 - 7, 17 - 7, 17 - 9, 17 - 15 });
    // ret void
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.INST_RET, &.{});
    try bw.endSubblock(allocator, 4, fn_len);

    try bw.endSubblock(allocator, 3, mod_len);

    const container = try buildTestDxilContainer(
        allocator,
        .vertex,
        6,
        0,
        &.{.{ .semantic_name = "POSITION", .semantic_index = 0, .system_value_type = .undefined, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF }},
        &.{.{ .semantic_name = "SV_Position", .semantic_index = 0, .system_value_type = .position, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF }},
        bw.bytes.items,
    );
    defer allocator.free(container);

    try std.testing.expect(isDxilContainer(container));
    const spv = try dxilToSpirv(allocator, container);
    defer allocator.free(spv);
    try std.testing.expectEqual(spirv.SPIRV_MAGIC, spv[0]);
    try spirv.validateWithSpirvVal(allocator, spv, "dxil_vs_fma");
}

test "DXIL SM 6.0 Pixel Shader (cbufferLoadLegacy + sample + saturate + discard) compiles to valid SPIR-V 1.6" {
    const allocator = std.testing.allocator;
    var bw = BitWriter{};
    defer bw.deinit(allocator);
    try bw.bytes.appendSlice(allocator, &LLVM_IR_MAGIC);

    const mod_len = try bw.enterSubblock(allocator, 2, BlockId.MODULE, 3);

    // TYPE_BLOCK:
    // 0=void, 1=f32, 2=i32, 3=i8, 4=i1, 5=handle(opaque), 6=cbResRet({f32,f32,f32,f32}),
    // 7=fn()->void, 8=fn(i32,i8,i32,i32,i1)->handle, 9=fn(i32,handle,i32)->cbResRet,
    // 10=fn(i32,handle,handle,f32,f32,f32,f32,i32,i32,i32,f32)->cbResRet,
    // 11=fn(i32,i32,i32,i8,i32)->f32, 12=fn(i32,i32,i32,i8,f32)->void,
    // 13=fn(i32,f32)->f32, 14=fn(i32,i1)->void
    const ty_len = try bw.enterSubblock(allocator, 3, BlockId.TYPE_NEW, 4);
    try bw.writeUnabbrevRecord(allocator, 4, TypeCode.VOID, &.{}); // 0
    try bw.writeUnabbrevRecord(allocator, 4, TypeCode.FLOAT, &.{}); // 1
    try bw.writeUnabbrevRecord(allocator, 4, TypeCode.INTEGER, &.{32}); // 2
    try bw.writeUnabbrevRecord(allocator, 4, TypeCode.INTEGER, &.{8}); // 3
    try bw.writeUnabbrevRecord(allocator, 4, TypeCode.INTEGER, &.{1}); // 4
    try bw.writeUnabbrevRecord(allocator, 4, TypeCode.OPAQUE, &.{}); // 5
    try bw.writeUnabbrevRecord(allocator, 4, TypeCode.STRUCT_ANON, &.{ 0, 1, 1, 1, 1 }); // 6
    try bw.writeUnabbrevRecord(allocator, 4, TypeCode.FUNCTION, &.{ 0, 0 }); // 7
    try bw.writeUnabbrevRecord(allocator, 4, TypeCode.FUNCTION, &.{ 0, 5, 2, 3, 2, 2, 4 }); // 8: createHandle
    try bw.writeUnabbrevRecord(allocator, 4, TypeCode.FUNCTION, &.{ 0, 6, 2, 5, 2 }); // 9: cbufferLoadLegacy
    try bw.writeUnabbrevRecord(allocator, 4, TypeCode.FUNCTION, &.{ 0, 6, 2, 5, 5, 1, 1, 1, 1, 2, 2, 2, 1 }); // 10: sample
    try bw.writeUnabbrevRecord(allocator, 4, TypeCode.FUNCTION, &.{ 0, 1, 2, 2, 2, 3, 2 }); // 11: loadInput
    try bw.writeUnabbrevRecord(allocator, 4, TypeCode.FUNCTION, &.{ 0, 0, 2, 2, 2, 3, 1 }); // 12: storeOutput
    try bw.writeUnabbrevRecord(allocator, 4, TypeCode.FUNCTION, &.{ 0, 1, 2, 1 }); // 13: unary f32
    try bw.writeUnabbrevRecord(allocator, 4, TypeCode.FUNCTION, &.{ 0, 0, 2, 4 }); // 14: discard
    try bw.endSubblock(allocator, 4, ty_len);

    // Functions 0..7
    try bw.writeUnabbrevRecord(allocator, 3, ModuleCode.FUNCTION, &.{ 7, 0, 0, 0 }); // 0: main
    try bw.writeUnabbrevRecord(allocator, 3, ModuleCode.FUNCTION, &.{ 8, 0, 1, 0 }); // 1: createHandle
    try bw.writeUnabbrevRecord(allocator, 3, ModuleCode.FUNCTION, &.{ 9, 0, 1, 0 }); // 2: cbufferLoadLegacy
    try bw.writeUnabbrevRecord(allocator, 3, ModuleCode.FUNCTION, &.{ 10, 0, 1, 0 }); // 3: sample
    try bw.writeUnabbrevRecord(allocator, 3, ModuleCode.FUNCTION, &.{ 11, 0, 1, 0 }); // 4: loadInput
    try bw.writeUnabbrevRecord(allocator, 3, ModuleCode.FUNCTION, &.{ 12, 0, 1, 0 }); // 5: storeOutput
    try bw.writeUnabbrevRecord(allocator, 3, ModuleCode.FUNCTION, &.{ 13, 0, 1, 0 }); // 6: unary
    try bw.writeUnabbrevRecord(allocator, 3, ModuleCode.FUNCTION, &.{ 14, 0, 1, 0 }); // 7: discard

    // Constants (global values 8..20):
    const c_len = try bw.enterSubblock(allocator, 3, BlockId.CONSTANTS, 4);
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.SETTYPE, &.{2});
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.INTEGER, &.{encodeSignedVbr(DxOp.CREATE_HANDLE)}); // 8
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.INTEGER, &.{encodeSignedVbr(DxOp.CBUFFER_LOAD_LEGACY)}); // 9
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.INTEGER, &.{encodeSignedVbr(DxOp.SAMPLE)}); // 10
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.INTEGER, &.{encodeSignedVbr(DxOp.LOAD_INPUT)}); // 11
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.INTEGER, &.{encodeSignedVbr(DxOp.STORE_OUTPUT)}); // 12
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.INTEGER, &.{encodeSignedVbr(DxOp.SATURATE)}); // 13
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.INTEGER, &.{encodeSignedVbr(DxOp.DISCARD)}); // 14
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.INTEGER, &.{encodeSignedVbr(0)}); // 15: i32 0
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.SETTYPE, &.{3});
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.INTEGER, &.{encodeSignedVbr(0)}); // 16: i8 0 (SRV / col0)
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.INTEGER, &.{encodeSignedVbr(1)}); // 17: i8 1 (col1)
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.INTEGER, &.{encodeSignedVbr(2)}); // 18: i8 2 (CBV)
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.INTEGER, &.{encodeSignedVbr(3)}); // 19: i8 3 (Sampler)
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.SETTYPE, &.{1});
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.FLOAT, &.{@as(u32, @bitCast(@as(f32, 0.0)))}); // 20: 0.0f
    try bw.endSubblock(allocator, 4, c_len);

    const sym_len = try bw.enterSubblock(allocator, 3, BlockId.VALUE_SYMTAB, 4);
    try writeSymEntry(&bw, allocator, 4, 0, "main");
    try writeSymEntry(&bw, allocator, 4, 1, "dx.op.createHandle");
    try writeSymEntry(&bw, allocator, 4, 2, "dx.op.cbufferLoadLegacy.f32");
    try writeSymEntry(&bw, allocator, 4, 3, "dx.op.sample.f32");
    try writeSymEntry(&bw, allocator, 4, 4, "dx.op.loadInput.f32");
    try writeSymEntry(&bw, allocator, 4, 5, "dx.op.storeOutput.f32");
    try writeSymEntry(&bw, allocator, 4, 6, "dx.op.unary.f32");
    try writeSymEntry(&bw, allocator, 4, 7, "dx.op.discard");
    try bw.endSubblock(allocator, 4, sym_len);

    // Function body (first local = 21)
    const fn_len = try bw.enterSubblock(allocator, 3, BlockId.FUNCTION, 4);
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.DECLAREBLOCKS, &.{1});
    // 21: cb_h = createHandle(57, CBV=18, 0=15, 0=15, 0=15)
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.INST_CALL, &.{ 0, 0, 21 - 1, 21 - 8, 21 - 18, 21 - 15, 21 - 15, 21 - 15 });
    // 22: srv_h = createHandle(57, SRV=16, 0=15, 0=15, 0=15)
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.INST_CALL, &.{ 0, 0, 22 - 1, 22 - 8, 22 - 16, 22 - 15, 22 - 15, 22 - 15 });
    // 23: smp_h = createHandle(57, SMP=19, 0=15, 0=15, 0=15)
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.INST_CALL, &.{ 0, 0, 23 - 1, 23 - 8, 23 - 19, 23 - 15, 23 - 15, 23 - 15 });
    // 24: u = loadInput(4, 0, 0, col0=16, 0)
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.INST_CALL, &.{ 0, 0, 24 - 4, 24 - 11, 24 - 15, 24 - 15, 24 - 16, 24 - 15 });
    // 25: v = loadInput(4, 0, 0, col1=17, 0)
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.INST_CALL, &.{ 0, 0, 25 - 4, 25 - 11, 25 - 15, 25 - 15, 25 - 17, 25 - 15 });
    // 26: cb_ret = cbufferLoadLegacy(59, cb_h=21, 0=15)
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.INST_CALL, &.{ 0, 0, 26 - 2, 26 - 9, 26 - 21, 26 - 15 });
    // 27: tint_r = extractvalue(cb_ret=26, 0)
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.INST_EXTRACTVAL, &.{ 27 - 26, 0 });
    // 28: tex_ret = sample(60, srv_h=22, smp_h=23, u=24, v=25, 0, 0, 0, 0, 0, 0)
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.INST_CALL, &.{ 0, 0, 28 - 3, 28 - 10, 28 - 22, 28 - 23, 28 - 24, 28 - 25, 28 - 20, 28 - 20, 28 - 15, 28 - 15, 28 - 15, 28 - 20 });
    // 29: tex_r = extractvalue(tex_ret=28, 0)
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.INST_EXTRACTVAL, &.{ 29 - 28, 0 });
    // 30: prod = fmul(tex_r=29, tint_r=27)
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.INST_BINOP, &.{ 30 - 29, 30 - 27, LlvmBinOp.MUL });
    // 31: sat = saturate(7, prod=30)
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.INST_CALL, &.{ 0, 0, 31 - 6, 31 - 13, 31 - 30 });
    // void: storeOutput(5, 0, 0, col0=16, sat=31)
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.INST_CALL, &.{ 0, 0, 32 - 5, 32 - 12, 32 - 15, 32 - 15, 32 - 16, 32 - 31 });
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.INST_RET, &.{});
    try bw.endSubblock(allocator, 4, fn_len);

    try bw.endSubblock(allocator, 3, mod_len);

    const container = try buildTestDxilContainer(
        allocator,
        .pixel,
        6,
        0,
        &.{.{ .semantic_name = "TEXCOORD", .semantic_index = 0, .system_value_type = .undefined, .component_type = .float32, .register = 0, .mask = 0x3, .read_write_mask = 0x3 }},
        &.{.{ .semantic_name = "SV_Target", .semantic_index = 0, .system_value_type = .target, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF }},
        bw.bytes.items,
    );
    defer allocator.free(container);

    const spv = try dxilToSpirv(allocator, container);
    defer allocator.free(spv);
    try spirv.validateWithSpirvVal(allocator, spv, "dxil_ps_sample_cb");
}

test "DXIL SM 6.0 Compute Shader (threadId + bufferLoad/bufferStore + CFG/PHI) compiles to valid SPIR-V 1.6" {
    const allocator = std.testing.allocator;
    var bw = BitWriter{};
    defer bw.deinit(allocator);
    try bw.bytes.appendSlice(allocator, &LLVM_IR_MAGIC);

    const mod_len = try bw.enterSubblock(allocator, 2, BlockId.MODULE, 3);

    const ty_len = try bw.enterSubblock(allocator, 3, BlockId.TYPE_NEW, 4);
    try bw.writeUnabbrevRecord(allocator, 4, TypeCode.VOID, &.{}); // 0
    try bw.writeUnabbrevRecord(allocator, 4, TypeCode.FLOAT, &.{}); // 1
    try bw.writeUnabbrevRecord(allocator, 4, TypeCode.INTEGER, &.{32}); // 2
    try bw.writeUnabbrevRecord(allocator, 4, TypeCode.INTEGER, &.{8}); // 3
    try bw.writeUnabbrevRecord(allocator, 4, TypeCode.INTEGER, &.{1}); // 4
    try bw.writeUnabbrevRecord(allocator, 4, TypeCode.OPAQUE, &.{}); // 5
    try bw.writeUnabbrevRecord(allocator, 4, TypeCode.STRUCT_ANON, &.{ 0, 1, 1, 1, 1 }); // 6
    try bw.writeUnabbrevRecord(allocator, 4, TypeCode.FUNCTION, &.{ 0, 0 }); // 7
    try bw.writeUnabbrevRecord(allocator, 4, TypeCode.FUNCTION, &.{ 0, 5, 2, 3, 2, 2, 4 }); // 8: createHandle
    try bw.writeUnabbrevRecord(allocator, 4, TypeCode.FUNCTION, &.{ 0, 2, 2, 2 }); // 9: threadId
    try bw.writeUnabbrevRecord(allocator, 4, TypeCode.FUNCTION, &.{ 0, 6, 2, 5, 2, 2 }); // 10: bufferLoad
    try bw.writeUnabbrevRecord(allocator, 4, TypeCode.FUNCTION, &.{ 0, 0, 2, 5, 2, 2, 1, 1, 1, 1, 3 }); // 11: bufferStore
    try bw.endSubblock(allocator, 4, ty_len);

    // Functions 0..4
    try bw.writeUnabbrevRecord(allocator, 3, ModuleCode.FUNCTION, &.{ 7, 0, 0, 0 }); // 0: cs_main
    try bw.writeUnabbrevRecord(allocator, 3, ModuleCode.FUNCTION, &.{ 8, 0, 1, 0 }); // 1: createHandle
    try bw.writeUnabbrevRecord(allocator, 3, ModuleCode.FUNCTION, &.{ 9, 0, 1, 0 }); // 2: threadId
    try bw.writeUnabbrevRecord(allocator, 3, ModuleCode.FUNCTION, &.{ 10, 0, 1, 0 }); // 3: bufferLoad
    try bw.writeUnabbrevRecord(allocator, 3, ModuleCode.FUNCTION, &.{ 11, 0, 1, 0 }); // 4: bufferStore

    // Constants (values 5..16)
    const c_len = try bw.enterSubblock(allocator, 3, BlockId.CONSTANTS, 4);
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.SETTYPE, &.{2});
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.INTEGER, &.{encodeSignedVbr(DxOp.CREATE_HANDLE)}); // 5
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.INTEGER, &.{encodeSignedVbr(DxOp.THREAD_ID)}); // 6
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.INTEGER, &.{encodeSignedVbr(DxOp.BUFFER_LOAD)}); // 7
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.INTEGER, &.{encodeSignedVbr(DxOp.BUFFER_STORE)}); // 8
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.INTEGER, &.{encodeSignedVbr(0)}); // 9: 0
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.INTEGER, &.{encodeSignedVbr(64)}); // 10: 64
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.INTEGER, &.{encodeSignedVbr(1)}); // 11: 1
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.INTEGER, &.{encodeSignedVbr(4)}); // 12: 4 (numthreads prop tag)
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.SETTYPE, &.{3});
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.INTEGER, &.{encodeSignedVbr(1)}); // 13: UAV class
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.INTEGER, &.{encodeSignedVbr(15)}); // 14: mask 0xF
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.SETTYPE, &.{1});
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.FLOAT, &.{@as(u32, @bitCast(@as(f32, 1.0)))}); // 15: 1.0f
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.FLOAT, &.{@as(u32, @bitCast(@as(f32, 2.0)))}); // 16: 2.0f
    try bw.endSubblock(allocator, 4, c_len);

    // Metadata for dx.entryPoints with NumThreads = (64, 1, 1)
    const md_len = try bw.enterSubblock(allocator, 3, BlockId.METADATA, 4);
    try bw.writeUnabbrevRecord(allocator, 4, MetadataCode.VALUE, &.{ 7, 0 }); // md 0: fn cs_main
    try writeMdStr(&bw, allocator, 4, MetadataCode.STRING, "cs_main"); // md 1
    try bw.writeUnabbrevRecord(allocator, 4, MetadataCode.VALUE, &.{ 2, 12 }); // md 2: tag 4
    try bw.writeUnabbrevRecord(allocator, 4, MetadataCode.VALUE, &.{ 2, 10 }); // md 3: 64
    try bw.writeUnabbrevRecord(allocator, 4, MetadataCode.VALUE, &.{ 2, 11 }); // md 4: 1
    try bw.writeUnabbrevRecord(allocator, 4, MetadataCode.NODE, &.{ 4, 5, 5 }); // md 5: [64, 1, 1] (1-based)
    try bw.writeUnabbrevRecord(allocator, 4, MetadataCode.NODE, &.{ 3, 6 }); // md 6: props [tag4, [64,1,1]]
    try bw.writeUnabbrevRecord(allocator, 4, MetadataCode.NODE, &.{ 1, 2, 0, 0, 7 }); // md 7: entryPoint tuple
    try writeMdStr(&bw, allocator, 4, MetadataCode.NAME, "dx.entryPoints");
    try bw.writeUnabbrevRecord(allocator, 4, MetadataCode.NAMED_NODE, &.{7});
    try bw.endSubblock(allocator, 4, md_len);

    const sym_len = try bw.enterSubblock(allocator, 3, BlockId.VALUE_SYMTAB, 4);
    try writeSymEntry(&bw, allocator, 4, 0, "cs_main");
    try writeSymEntry(&bw, allocator, 4, 1, "dx.op.createHandle");
    try writeSymEntry(&bw, allocator, 4, 2, "dx.op.threadId.i32");
    try writeSymEntry(&bw, allocator, 4, 3, "dx.op.bufferLoad.f32");
    try writeSymEntry(&bw, allocator, 4, 4, "dx.op.bufferStore.f32");
    try bw.endSubblock(allocator, 4, sym_len);

    // Function body with diamond CFG + PHI (4 blocks, first local = 17)
    const fn_len = try bw.enterSubblock(allocator, 3, BlockId.FUNCTION, 4);
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.DECLAREBLOCKS, &.{4});
    // BB0:
    // 17: uav_h = createHandle(57, UAV=13, 0=9, 0=9, 0=9)
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.INST_CALL, &.{ 0, 0, 17 - 1, 17 - 5, 17 - 13, 17 - 9, 17 - 9, 17 - 9 });
    // 18: tid = threadId(93, 0=9)
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.INST_CALL, &.{ 0, 0, 18 - 2, 18 - 6, 18 - 9 });
    // 19: buf = bufferLoad(68, uav_h=17, tid=18, 0=9)
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.INST_CALL, &.{ 0, 0, 19 - 3, 19 - 7, 19 - 17, 19 - 18, 19 - 9 });
    // 20: val0 = extractvalue(buf=19, 0)
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.INST_EXTRACTVAL, &.{ 20 - 19, 0 });
    // 21: cond = fcmp ogt val0=20, 1.0=15
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.INST_CMP2, &.{ 21 - 20, 21 - 15, LlvmCmpPred.FCMP_OGT });
    // cond_br true=BB1, false=BB2, cond=21 (next_val_id = 22)
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.INST_BR, &.{ 1, 2, 22 - 21 });
    // BB1:
    // 22: t_res = fadd(val0=20, 1.0=15)
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.INST_BINOP, &.{ 22 - 20, 22 - 15, LlvmBinOp.ADD });
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.INST_BR, &.{3});
    // BB2:
    // 23: f_res = fmul(val0=20, 2.0=16)
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.INST_BINOP, &.{ 23 - 20, 23 - 16, LlvmBinOp.MUL });
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.INST_BR, &.{3});
    // BB3 (merge):
    // 24: merged = phi f32 [t_res=22, BB1], [f_res=23, BB2]
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.INST_PHI, &.{ 1, encodeSignedVbr(24 - 22), 1, encodeSignedVbr(24 - 23), 2 });
    // void: bufferStore(69, uav_h=17, tid=18, 0=9, merged=24, merged=24, merged=24, merged=24, mask=14)
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.INST_CALL, &.{ 0, 0, 25 - 4, 25 - 8, 25 - 17, 25 - 18, 25 - 9, 25 - 24, 25 - 24, 25 - 24, 25 - 24, 25 - 14 });
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.INST_RET, &.{});
    try bw.endSubblock(allocator, 4, fn_len);

    try bw.endSubblock(allocator, 3, mod_len);

    const container = try buildTestDxilContainer(allocator, .compute, 6, 0, &.{}, &.{}, bw.bytes.items);
    defer allocator.free(container);

    var dec = try decodeDxil(allocator, container);
    defer dec.deinit(allocator);
    try std.testing.expectEqual(@as(u32, 64), dec.workgroup_size[0]);
    try std.testing.expectEqual(@as(u32, 1), dec.workgroup_size[1]);

    const spv = try dxilToSpirv(allocator, container);
    defer allocator.free(spv);
    try spirv.validateWithSpirvVal(allocator, spv, "dxil_cs_cfg_phi");
}

test "DXIL bitcode wrapper + DEFINE_ABBREV + sampleLevel/sampleBias/sampleGrad/textureLoad/math/select/discard" {
    const allocator = std.testing.allocator;
    var bw = BitWriter{};
    defer bw.deinit(allocator);
    try bw.bytes.appendSlice(allocator, &LLVM_IR_MAGIC);

    const mod_len = try bw.enterSubblock(allocator, 2, BlockId.MODULE, 3);

    // TYPE_BLOCK with an abbreviated record (DEFINE_ABBREV id=4 for INTEGER: [lit(7), vbr(5)])
    const ty_len = try bw.enterSubblock(allocator, 3, BlockId.TYPE_NEW, 4);
    // DEFINE_ABBREV: num_ops=2, op0=lit(7), op1=vbr(5)
    try bw.writeBits(allocator, BuiltinAbbrev.DEFINE_ABBREV, 4);
    try bw.writeVbr(allocator, 2, 5);
    try bw.writeBits(allocator, 1, 1); // is_lit
    try bw.writeVbr(allocator, TypeCode.INTEGER, 8);
    try bw.writeBits(allocator, 0, 1); // not lit
    try bw.writeBits(allocator, 2, 3); // VBR
    try bw.writeVbr(allocator, 5, 5); // width=5

    try bw.writeUnabbrevRecord(allocator, 4, TypeCode.VOID, &.{}); // 0
    try bw.writeUnabbrevRecord(allocator, 4, TypeCode.FLOAT, &.{}); // 1
    // Use abbrev id 4 for i32 (type 2), i8 (type 3), i1 (type 4)
    try bw.writeBits(allocator, 4, 4);
    try bw.writeVbr(allocator, 32, 5);
    try bw.writeBits(allocator, 4, 4);
    try bw.writeVbr(allocator, 8, 5);
    try bw.writeBits(allocator, 4, 4);
    try bw.writeVbr(allocator, 1, 5);
    try bw.writeUnabbrevRecord(allocator, 4, TypeCode.OPAQUE, &.{}); // 5: handle
    try bw.writeUnabbrevRecord(allocator, 4, TypeCode.STRUCT_ANON, &.{ 0, 1, 1, 1, 1 }); // 6: resRet
    try bw.writeUnabbrevRecord(allocator, 4, TypeCode.FUNCTION, &.{ 0, 0 }); // 7: ()->void
    try bw.writeUnabbrevRecord(allocator, 4, TypeCode.FUNCTION, &.{ 0, 5, 2, 3, 2, 2, 4 }); // 8: createHandle
    try bw.writeUnabbrevRecord(allocator, 4, TypeCode.FUNCTION, &.{ 0, 1, 2, 2, 2, 3, 2 }); // 9: loadInput
    try bw.writeUnabbrevRecord(allocator, 4, TypeCode.FUNCTION, &.{ 0, 0, 2, 2, 2, 3, 1 }); // 10: storeOutput
    try bw.writeUnabbrevRecord(allocator, 4, TypeCode.FUNCTION, &.{ 0, 6, 2, 5, 5, 1, 1, 1, 1, 2, 2, 2, 1 }); // 11: sampleLevel/Bias
    try bw.writeUnabbrevRecord(allocator, 4, TypeCode.FUNCTION, &.{ 0, 6, 2, 5, 5, 1, 1, 1, 1, 2, 2, 2, 1, 1, 1, 1, 1, 1, 1 }); // 12: sampleGrad
    try bw.writeUnabbrevRecord(allocator, 4, TypeCode.FUNCTION, &.{ 0, 6, 2, 5, 2, 2, 2, 2, 2, 2, 2 }); // 13: textureLoad
    try bw.writeUnabbrevRecord(allocator, 4, TypeCode.FUNCTION, &.{ 0, 1, 2, 1 }); // 14: unary
    try bw.writeUnabbrevRecord(allocator, 4, TypeCode.FUNCTION, &.{ 0, 1, 2, 1, 1 }); // 15: binary
    try bw.writeUnabbrevRecord(allocator, 4, TypeCode.FUNCTION, &.{ 0, 1, 2, 1, 1, 1, 1, 1, 1 }); // 16: dot3
    try bw.writeUnabbrevRecord(allocator, 4, TypeCode.FUNCTION, &.{ 0, 0, 2, 4 }); // 17: discard
    try bw.endSubblock(allocator, 4, ty_len);

    // Functions 0..10
    try bw.writeUnabbrevRecord(allocator, 3, ModuleCode.FUNCTION, &.{ 7, 0, 0, 0 }); // 0: main
    try bw.writeUnabbrevRecord(allocator, 3, ModuleCode.FUNCTION, &.{ 8, 0, 1, 0 }); // 1: createHandle
    try bw.writeUnabbrevRecord(allocator, 3, ModuleCode.FUNCTION, &.{ 9, 0, 1, 0 }); // 2: loadInput
    try bw.writeUnabbrevRecord(allocator, 3, ModuleCode.FUNCTION, &.{ 10, 0, 1, 0 }); // 3: storeOutput
    try bw.writeUnabbrevRecord(allocator, 3, ModuleCode.FUNCTION, &.{ 11, 0, 1, 0 }); // 4: sampleLevel
    try bw.writeUnabbrevRecord(allocator, 3, ModuleCode.FUNCTION, &.{ 11, 0, 1, 0 }); // 5: sampleBias
    try bw.writeUnabbrevRecord(allocator, 3, ModuleCode.FUNCTION, &.{ 12, 0, 1, 0 }); // 6: sampleGrad
    try bw.writeUnabbrevRecord(allocator, 3, ModuleCode.FUNCTION, &.{ 13, 0, 1, 0 }); // 7: textureLoad
    try bw.writeUnabbrevRecord(allocator, 3, ModuleCode.FUNCTION, &.{ 14, 0, 1, 0 }); // 8: unary
    try bw.writeUnabbrevRecord(allocator, 3, ModuleCode.FUNCTION, &.{ 15, 0, 1, 0 }); // 9: binary
    try bw.writeUnabbrevRecord(allocator, 3, ModuleCode.FUNCTION, &.{ 16, 0, 1, 0 }); // 10: dot3
    try bw.writeUnabbrevRecord(allocator, 3, ModuleCode.FUNCTION, &.{ 17, 0, 1, 0 }); // 11: discard

    // Constants (global values 12..30)
    const c_len = try bw.enterSubblock(allocator, 3, BlockId.CONSTANTS, 4);
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.SETTYPE, &.{2});
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.INTEGER, &.{encodeSignedVbr(DxOp.CREATE_HANDLE)}); // 12
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.INTEGER, &.{encodeSignedVbr(DxOp.LOAD_INPUT)}); // 13
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.INTEGER, &.{encodeSignedVbr(DxOp.STORE_OUTPUT)}); // 14
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.INTEGER, &.{encodeSignedVbr(DxOp.SAMPLE_LEVEL)}); // 15
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.INTEGER, &.{encodeSignedVbr(DxOp.SAMPLE_BIAS)}); // 16
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.INTEGER, &.{encodeSignedVbr(DxOp.SAMPLE_GRAD)}); // 17
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.INTEGER, &.{encodeSignedVbr(DxOp.TEXTURE_LOAD)}); // 18
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.INTEGER, &.{encodeSignedVbr(DxOp.SIN)}); // 19
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.INTEGER, &.{encodeSignedVbr(DxOp.COS)}); // 20
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.INTEGER, &.{encodeSignedVbr(DxOp.SQRT)}); // 21
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.INTEGER, &.{encodeSignedVbr(DxOp.RSQRT)}); // 22
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.INTEGER, &.{encodeSignedVbr(DxOp.FABS)}); // 23
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.INTEGER, &.{encodeSignedVbr(DxOp.FMIN)}); // 24
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.INTEGER, &.{encodeSignedVbr(DxOp.FMAX)}); // 25
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.INTEGER, &.{encodeSignedVbr(DxOp.DOT3)}); // 26
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.INTEGER, &.{encodeSignedVbr(DxOp.DISCARD)}); // 27
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.INTEGER, &.{encodeSignedVbr(0)}); // 28: i32 0
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.SETTYPE, &.{3});
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.INTEGER, &.{encodeSignedVbr(0)}); // 29: i8 0 (SRV/col0)
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.INTEGER, &.{encodeSignedVbr(3)}); // 30: i8 3 (Sampler)
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.SETTYPE, &.{1});
    try bw.writeUnabbrevRecord(allocator, 4, ConstCode.FLOAT, &.{@as(u32, @bitCast(@as(f32, 0.5)))}); // 31: 0.5f
    try bw.endSubblock(allocator, 4, c_len);

    const sym_len = try bw.enterSubblock(allocator, 3, BlockId.VALUE_SYMTAB, 4);
    try writeSymEntry(&bw, allocator, 4, 0, "main");
    try writeSymEntry(&bw, allocator, 4, 1, "dx.op.createHandle");
    try writeSymEntry(&bw, allocator, 4, 2, "dx.op.loadInput.f32");
    try writeSymEntry(&bw, allocator, 4, 3, "dx.op.storeOutput.f32");
    try writeSymEntry(&bw, allocator, 4, 4, "dx.op.sampleLevel.f32");
    try writeSymEntry(&bw, allocator, 4, 5, "dx.op.sampleBias.f32");
    try writeSymEntry(&bw, allocator, 4, 6, "dx.op.sampleGrad.f32");
    try writeSymEntry(&bw, allocator, 4, 7, "dx.op.textureLoad.f32");
    try writeSymEntry(&bw, allocator, 4, 8, "dx.op.unary.f32");
    try writeSymEntry(&bw, allocator, 4, 9, "dx.op.binary.f32");
    try writeSymEntry(&bw, allocator, 4, 10, "dx.op.dot3.f32");
    try writeSymEntry(&bw, allocator, 4, 11, "dx.op.discard");
    try bw.endSubblock(allocator, 4, sym_len);

    // Function body (first local = 32)
    const fn_len = try bw.enterSubblock(allocator, 3, BlockId.FUNCTION, 4);
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.DECLAREBLOCKS, &.{1});
    // 32: srv, 33: smp, 34: in_x
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.INST_CALL, &.{ 0, 0, 32 - 1, 32 - 12, 32 - 29, 32 - 28, 32 - 28, 32 - 28 });
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.INST_CALL, &.{ 0, 0, 33 - 1, 33 - 12, 33 - 30, 33 - 28, 33 - 28, 33 - 28 });
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.INST_CALL, &.{ 0, 0, 34 - 2, 34 - 13, 34 - 28, 34 - 28, 34 - 29, 34 - 28 });
    // 35: sampleLevel
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.INST_CALL, &.{ 0, 0, 35 - 4, 35 - 15, 35 - 32, 35 - 33, 35 - 34, 35 - 31, 35 - 31, 35 - 31, 35 - 28, 35 - 28, 35 - 28, 35 - 31 });
    // 36: sampleBias
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.INST_CALL, &.{ 0, 0, 36 - 5, 36 - 16, 36 - 32, 36 - 33, 36 - 34, 36 - 31, 36 - 31, 36 - 31, 36 - 28, 36 - 28, 36 - 28, 36 - 31 });
    // 37: sampleGrad
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.INST_CALL, &.{ 0, 0, 37 - 6, 37 - 17, 37 - 32, 37 - 33, 37 - 34, 37 - 31, 37 - 31, 37 - 31, 37 - 28, 37 - 28, 37 - 28, 37 - 31, 37 - 31, 37 - 31, 37 - 31, 37 - 31, 37 - 31, 37 - 31 });
    // 38: textureLoad
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.INST_CALL, &.{ 0, 0, 38 - 7, 38 - 18, 38 - 32, 38 - 28, 38 - 28, 38 - 28, 38 - 28, 38 - 28, 38 - 28, 38 - 28 });
    // 39: sin(in_x), 40: cos(39), 41: fabs(40), 42: sqrt(41), 43: rsqrt(42)
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.INST_CALL, &.{ 0, 0, 39 - 8, 39 - 19, 39 - 34 });
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.INST_CALL, &.{ 0, 0, 40 - 8, 40 - 20, 40 - 39 });
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.INST_CALL, &.{ 0, 0, 41 - 8, 41 - 23, 41 - 40 });
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.INST_CALL, &.{ 0, 0, 42 - 8, 42 - 21, 42 - 41 });
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.INST_CALL, &.{ 0, 0, 43 - 8, 43 - 22, 43 - 42 });
    // 44: fmin(43, 31), 45: fmax(44, 31), 46: dot3(45,45,45, 31,31,31)
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.INST_CALL, &.{ 0, 0, 44 - 9, 44 - 24, 44 - 43, 44 - 31 });
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.INST_CALL, &.{ 0, 0, 45 - 9, 45 - 25, 45 - 44, 45 - 31 });
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.INST_CALL, &.{ 0, 0, 46 - 10, 46 - 26, 46 - 45, 46 - 45, 46 - 45, 46 - 31, 46 - 31, 46 - 31 });
    // 47: cmp = fcmp olt 46, 31; 48: sel = select(46, 31, 47)
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.INST_CMP2, &.{ 47 - 46, 47 - 31, LlvmCmpPred.FCMP_OLT });
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.INST_SELECT, &.{ 48 - 46, 48 - 31, 48 - 47 });
    // void: discard(82, 47)
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.INST_CALL, &.{ 0, 0, 49 - 11, 49 - 27, 49 - 47 });
    // void: storeOutput(5, 0, 0, 0, sel=48)
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.INST_CALL, &.{ 0, 0, 49 - 3, 49 - 14, 49 - 28, 49 - 28, 49 - 29, 49 - 48 });
    try bw.writeUnabbrevRecord(allocator, 4, FuncCode.INST_RET, &.{});
    try bw.endSubblock(allocator, 4, fn_len);

    try bw.endSubblock(allocator, 3, mod_len);

    // Wrap raw LLVM bitcode inside an LLVM Bitcode Wrapper (0x0B17C0DE, 20-byte header)
    var wrapped = try allocator.alloc(u8, 20 + bw.bytes.items.len);
    defer allocator.free(wrapped);
    std.mem.writeInt(u32, wrapped[0..4], BITCODE_WRAPPER_MAGIC, .little);
    std.mem.writeInt(u32, wrapped[4..8], 0, .little);
    std.mem.writeInt(u32, wrapped[8..12], 20, .little);
    std.mem.writeInt(u32, wrapped[12..16], @intCast(bw.bytes.items.len), .little);
    std.mem.writeInt(u32, wrapped[16..20], 0, .little);
    @memcpy(wrapped[20..], bw.bytes.items);

    const container = try buildTestDxilContainer(
        allocator,
        .pixel,
        6,
        0,
        &.{.{ .semantic_name = "TEXCOORD", .semantic_index = 0, .system_value_type = .undefined, .component_type = .float32, .register = 0, .mask = 0x3, .read_write_mask = 0x3 }},
        &.{.{ .semantic_name = "SV_Target", .semantic_index = 0, .system_value_type = .target, .component_type = .float32, .register = 0, .mask = 0xF, .read_write_mask = 0xF }},
        wrapped,
    );
    defer allocator.free(container);

    const spv = try dxilToSpirv(allocator, container);
    defer allocator.free(spv);
    try spirv.validateWithSpirvVal(allocator, spv, "dxil_ps_wrapped_abbrev_math");
}
