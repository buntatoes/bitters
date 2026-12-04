// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// DXBC container parser & Shader Model 4.0/5.0 bytecode decoder built from scratch in Zig.

const std = @import("std");

/// Direct3D bytecode container magic ("DXBC").
// Parsing DXBC chunks is like performing a blind colonoscopy on a haunted vending machine from 2006 — if the FourCC table smells like bullshit, bail immediately before it shits all over the allocator.
pub const DXBC_MAGIC: [4]u8 = .{ 'D', 'X', 'B', 'C' };

/// Known DXBC chunk FourCC tags.
pub const FourCC = struct {
    pub const ISGN: [4]u8 = .{ 'I', 'S', 'G', 'N' };
    pub const OSGN: [4]u8 = .{ 'O', 'S', 'G', 'N' };
    pub const OSG5: [4]u8 = .{ 'O', 'S', 'G', '5' };
    pub const ISG1: [4]u8 = .{ 'I', 'S', 'G', '1' };
    pub const OSG1: [4]u8 = .{ 'O', 'S', 'G', '1' };
    pub const RDEF: [4]u8 = .{ 'R', 'D', 'E', 'F' };
    pub const SHDR: [4]u8 = .{ 'S', 'H', 'D', 'R' };
    pub const SHEX: [4]u8 = .{ 'S', 'H', 'E', 'X' };
};

pub const ParseError = error{
    TooShort,
    InvalidMagic,
    InvalidContainerSize,
    InvalidChunkTable,
    InvalidChunkBounds,
    MissingShaderChunk,
    InvalidShaderHeader,
    InvalidSignatureChunk,
    InvalidStringOffset,
    InvalidInstructionLength,
    UnexpectedEndOfStream,
    UnsupportedOpcode,
    UnsupportedOperand,
    TooManyOperands,
    OutOfMemory,
};

// Parsing DXBC operand bitfields feels like defusing a pipe bomb built by a drunk wizard in 2009.
pub const DiagInfo = struct {
    stage: u8 = 0, // 0=none, 1=dxbc, 2=ir, 3=spirv
    opcode: u32 = 0,
    operand_type: u32 = 0,
    index_repr: u32 = 0,
    num_components: u32 = 0,
};

pub threadlocal var last_diag: DiagInfo = .{};

pub fn recordDiag(stage: u8, opcode: u32, operand_type: u32, index_repr: u32, num_components: u32) void {
    last_diag = .{
        .stage = stage,
        .opcode = opcode,
        .operand_type = operand_type,
        .index_repr = index_repr,
        .num_components = num_components,
    };
}

/// Zero-copy view of a single DXBC chunk.
pub const ChunkView = struct {
    fourcc: [4]u8,
    data: []const u8,

    pub fn is(self: ChunkView, tag: [4]u8) bool {
        return std.mem.eql(u8, &self.fourcc, &tag);
    }
};

/// Zero-copy DXBC container header + chunk lookup wrapper.
pub const DxbcContainer = struct {
    bytes: []const u8,
    checksum: [16]u8,
    version: u32,
    total_size: u32,
    chunk_count: u32,

    /// Validates container magic, total size, chunk count, and every chunk offset/size
    /// without allocating.
    pub fn parse(bytes: []const u8) ParseError!DxbcContainer {
        if (bytes.len < 32) return error.TooShort;
        if (!std.mem.eql(u8, bytes[0..4], &DXBC_MAGIC)) return error.InvalidMagic;

        var checksum: [16]u8 = undefined;
        @memcpy(&checksum, bytes[4..20]);

        const version = std.mem.readInt(u32, bytes[20..24], .little);
        const total_size = std.mem.readInt(u32, bytes[24..28], .little);
        const chunk_count = std.mem.readInt(u32, bytes[28..32], .little);

        if (total_size < 32 or total_size > bytes.len) return error.InvalidContainerSize;

        const table_bytes = std.math.mul(usize, chunk_count, 4) catch return error.InvalidChunkTable;
        const table_end = std.math.add(usize, 32, table_bytes) catch return error.InvalidChunkTable;
        if (table_end > total_size) return error.InvalidChunkTable;

        // Validate every chunk offset and payload bounds up-front.
        var i: u32 = 0;
        while (i < chunk_count) : (i += 1) {
            const off_pos = 32 + @as(usize, i) * 4;
            const chunk_off = std.mem.readInt(u32, bytes[off_pos..][0..4], .little);
            const hdr_end = std.math.add(usize, chunk_off, 8) catch return error.InvalidChunkBounds;
            if (hdr_end > total_size) return error.InvalidChunkBounds;

            const chunk_size = std.mem.readInt(u32, bytes[chunk_off + 4 ..][0..4], .little);
            const payload_end = std.math.add(usize, hdr_end, chunk_size) catch return error.InvalidChunkBounds;
            if (payload_end > total_size) return error.InvalidChunkBounds;
        }

        return .{
            .bytes = bytes[0..total_size],
            .checksum = checksum,
            .version = version,
            .total_size = total_size,
            .chunk_count = chunk_count,
        };
    }

    /// Returns chunk at `index` (zero-copy slice into `self.bytes`).
    pub fn getChunk(self: DxbcContainer, index: u32) ?ChunkView {
        if (index >= self.chunk_count) return null;
        const off_pos = 32 + @as(usize, index) * 4;
        const chunk_off = std.mem.readInt(u32, self.bytes[off_pos..][0..4], .little);
        const chunk_size = std.mem.readInt(u32, self.bytes[chunk_off + 4 ..][0..4], .little);
        return .{
            .fourcc = self.bytes[chunk_off..][0..4].*,
            .data = self.bytes[chunk_off + 8 .. chunk_off + 8 + chunk_size],
        };
    }

    /// Finds the first chunk matching `tag`.
    pub fn findChunk(self: DxbcContainer, tag: [4]u8) ?ChunkView {
        var i: u32 = 0;
        while (i < self.chunk_count) : (i += 1) {
            const c = self.getChunk(i).?;
            if (c.is(tag)) return c;
        }
        return null;
    }

    /// Returns the shader bytecode chunk (`SHEX` preferred over `SHDR`).
    pub fn shaderChunk(self: DxbcContainer) ?ChunkView {
        return self.findChunk(FourCC.SHEX) orelse self.findChunk(FourCC.SHDR);
    }

    /// Returns the input signature chunk (`ISG1` preferred over `ISGN`).
    pub fn inputSignatureChunk(self: DxbcContainer) ?ChunkView {
        return self.findChunk(FourCC.ISG1) orelse self.findChunk(FourCC.ISGN);
    }

    /// Returns the output signature chunk (`OSG1` > `OSG5` > `OSGN`).
    pub fn outputSignatureChunk(self: DxbcContainer) ?ChunkView {
        return self.findChunk(FourCC.OSG1) orelse self.findChunk(FourCC.OSG5) orelse self.findChunk(FourCC.OSGN);
    }
};

/// D3D system-value semantic types (`D3D_NAME`).
pub const SystemValueType = enum(u32) {
    undefined = 0,
    position = 1,
    clip_distance = 2,
    cull_distance = 3,
    render_target_array_index = 4,
    viewport_array_index = 5,
    vertex_id = 6,
    primitive_id = 7,
    instance_id = 8,
    is_front_face = 9,
    sample_index = 10,
    target = 64,
    depth = 65,
    coverage = 66,
    depth_greater_equal = 67,
    depth_less_equal = 68,
    _,
};

/// Register component numeric type (`D3D_REGISTER_COMPONENT_TYPE`).
pub const RegisterComponentType = enum(u32) {
    unknown = 0,
    uint32 = 1,
    sint32 = 2,
    float32 = 3,
    _,
};

/// Parsed signature element from `ISGN`, `OSGN`, `ISG1`, or `OSG1`.
pub const SignatureElement = struct {
    semantic_name: []const u8,
    semantic_index: u32,
    system_value_type: SystemValueType,
    component_type: RegisterComponentType,
    register: u32,
    mask: u8,
    read_write_mask: u8,
    stream: u32 = 0,
    min_precision: u32 = 0,
};

fn readCString(data: []const u8, offset: u32) ParseError![]const u8 {
    if (offset >= data.len) return error.InvalidStringOffset;
    const tail = data[offset..];
    const nul = std.mem.indexOfScalar(u8, tail, 0) orelse return error.InvalidStringOffset;
    return tail[0..nul];
}

/// Parses an `ISGN`/`OSGN`/`ISG1`/`OSG1` signature chunk into `SignatureElement`s.
/// `semantic_name` slices point directly into `chunk.data` (zero-copy strings).
pub fn parseSignatureChunk(allocator: std.mem.Allocator, chunk: ChunkView) ParseError![]SignatureElement {
    const data = chunk.data;
    if (data.len < 8) return error.InvalidSignatureChunk;

    const is_v1 = chunk.is(FourCC.ISG1) or chunk.is(FourCC.OSG1);
    const is_osg5 = chunk.is(FourCC.OSG5);
    const elem_size: usize = if (is_v1) 32 else if (is_osg5) 28 else 24;
    const elem_count = std.mem.readInt(u32, data[0..4], .little);
    const table_bytes = std.math.mul(usize, elem_count, elem_size) catch return error.InvalidSignatureChunk;
    if (8 + table_bytes > data.len) return error.InvalidSignatureChunk;

    const out = try allocator.alloc(SignatureElement, elem_count);
    errdefer allocator.free(out);

    var i: u32 = 0;
    while (i < elem_count) : (i += 1) {
        const base = 8 + @as(usize, i) * elem_size;
        if (is_v1 or is_osg5) {
            const stream = std.mem.readInt(u32, data[base + 0 ..][0..4], .little);
            const name_off = std.mem.readInt(u32, data[base + 4 ..][0..4], .little);
            const sem_idx = std.mem.readInt(u32, data[base + 8 ..][0..4], .little);
            const sv_raw = std.mem.readInt(u32, data[base + 12 ..][0..4], .little);
            const comp_raw = std.mem.readInt(u32, data[base + 16 ..][0..4], .little);
            const reg = std.mem.readInt(u32, data[base + 20 ..][0..4], .little);
            const masks = std.mem.readInt(u32, data[base + 24 ..][0..4], .little);
            const min_prec: u32 = if (is_v1) std.mem.readInt(u32, data[base + 28 ..][0..4], .little) else 0;
            out[i] = .{
                .semantic_name = try readCString(data, name_off),
                .semantic_index = sem_idx,
                .system_value_type = @enumFromInt(sv_raw),
                .component_type = @enumFromInt(comp_raw),
                .register = reg,
                .mask = @truncate(masks & 0x0F),
                .read_write_mask = @truncate((masks >> 8) & 0x0F),
                .stream = stream,
                .min_precision = min_prec,
            };
        } else {
            const name_off = std.mem.readInt(u32, data[base + 0 ..][0..4], .little);
            const sem_idx = std.mem.readInt(u32, data[base + 4 ..][0..4], .little);
            const sv_raw = std.mem.readInt(u32, data[base + 8 ..][0..4], .little);
            const comp_raw = std.mem.readInt(u32, data[base + 12 ..][0..4], .little);
            const reg = std.mem.readInt(u32, data[base + 16 ..][0..4], .little);
            const masks = std.mem.readInt(u32, data[base + 20 ..][0..4], .little);
            out[i] = .{
                .semantic_name = try readCString(data, name_off),
                .semantic_index = sem_idx,
                .system_value_type = @enumFromInt(sv_raw),
                .component_type = @enumFromInt(comp_raw),
                .register = reg,
                .mask = @truncate(masks & 0x0F),
                .read_write_mask = @truncate((masks >> 8) & 0x0F),
            };
        }
    }
    return out;
}

/// Minimal zero-copy `RDEF` resource definition header.
pub const RdefHeader = struct {
    cbuffer_count: u32,
    cbuffer_offset: u32,
    resource_binding_count: u32,
    resource_binding_offset: u32,
    target_version: u32,
    flags: u32,
    creator: []const u8,
};

pub fn parseRdefHeader(chunk: ChunkView) ParseError!RdefHeader {
    const data = chunk.data;
    if (data.len < 28) return error.InvalidChunkBounds;
    const creator_off = std.mem.readInt(u32, data[24..28], .little);
    return .{
        .cbuffer_count = std.mem.readInt(u32, data[0..4], .little),
        .cbuffer_offset = std.mem.readInt(u32, data[4..8], .little),
        .resource_binding_count = std.mem.readInt(u32, data[8..12], .little),
        .resource_binding_offset = std.mem.readInt(u32, data[12..16], .little),
        .target_version = std.mem.readInt(u32, data[16..20], .little),
        .flags = std.mem.readInt(u32, data[20..24], .little),
        .creator = try readCString(data, creator_off),
    };
}

/// Shader Model 4.0 / 5.0 program stage type (`D3D10_SB_TOKENIZED_PROGRAM_TYPE`).
pub const ProgramType = enum(u16) {
    pixel = 0,
    vertex = 1,
    geometry = 2,
    hull = 3,
    domain = 4,
    compute = 5,
    _,
};

/// Program version token (first dword of `SHDR`/`SHEX`).
pub const VersionToken = packed struct(u32) {
    minor: u4,
    major: u4,
    reserved: u8 = 0,
    program_type: ProgramType,
};

/// Shader Model 4.0 / 5.0 opcode identifiers (`D3D10_SB_OPCODE_TYPE`).
pub const Opcode = enum(u11) {
    add = 0,
    and_op = 1,
    break_op = 2,
    breakc = 3,
    call = 4,
    callc = 5,
    case_op = 6,
    continue_op = 7,
    continuec = 8,
    cut = 9,
    default_op = 10,
    deriv_rtx = 11,
    deriv_rty = 12,
    discard = 13,
    div = 14,
    dp2 = 15,
    dp3 = 16,
    dp4 = 17,
    else_op = 18,
    emit = 19,
    emitthencut = 20,
    endif = 21,
    endloop = 22,
    endswitch = 23,
    eq = 24,
    exp = 25,
    frc = 26,
    ftoi = 27,
    ftou = 28,
    ge = 29,
    iadd = 30,
    if_op = 31,
    ieq = 32,
    ige = 33,
    ilt = 34,
    imad = 35,
    imax = 36,
    imin = 37,
    imul = 38,
    ine = 39,
    ineg = 40,
    ishl = 41,
    ishr = 42,
    itof = 43,
    label = 44,
    ld = 45,
    ld_ms = 46,
    log = 47,
    loop = 48,
    lt = 49,
    mad = 50,
    min = 51,
    max = 52,
    customdata = 53,
    mov = 54,
    movc = 55,
    mul = 56,
    ne = 57,
    nop = 58,
    not_op = 59,
    or_op = 60,
    resinfo = 61,
    ret = 62,
    retc = 63,
    round_ne = 64,
    round_ni = 65,
    round_pi = 66,
    round_z = 67,
    rsq = 68,
    sample = 69,
    sample_c = 70,
    sample_c_lz = 71,
    sample_l = 72,
    sample_d = 73,
    sample_b = 74,
    sqrt = 75,
    switch_op = 76,
    sincos = 77,
    udiv = 78,
    ult = 79,
    uge = 80,
    umul = 81,
    umad = 82,
    umax = 83,
    umin = 84,
    ushr = 85,
    utof = 86,
    xor_op = 87,
    dcl_resource = 88,
    dcl_constantbuffer = 89,
    dcl_sampler = 90,
    dcl_indexrange = 91,
    dcl_gs_output_primitive_topology = 92,
    dcl_gs_input_primitive = 93,
    dcl_max_output_vertex_count = 94,
    dcl_input = 95,
    dcl_input_sgv = 96,
    dcl_input_siv = 97,
    dcl_input_ps = 98,
    dcl_input_ps_sgv = 99,
    dcl_input_ps_siv = 100,
    dcl_output = 101,
    dcl_output_sgv = 102,
    dcl_output_siv = 103,
    dcl_temps = 104,
    dcl_indexable_temp = 105,
    dcl_global_flags = 106,
    lod = 108,
    gather4 = 109,
    sample_pos = 110,
    sample_info = 111,
    hs_decls = 113,
    hs_control_point_phase = 114,
    hs_fork_phase = 115,
    hs_join_phase = 116,
    emit_stream = 117,
    cut_stream = 118,
    emitthencut_stream = 119,
    interface_call = 120,
    bufinfo = 121,
    deriv_rtx_coarse = 122,
    deriv_rtx_fine = 123,
    deriv_rty_coarse = 124,
    deriv_rty_fine = 125,
    gather4_c = 126,
    gather4_po = 127,
    gather4_po_c = 128,
    rcp = 129,
    f32tof16 = 130,
    f16tof32 = 131,
    uaddc = 132,
    usubb = 133,
    countbits = 134,
    firstbit_hi = 135,
    firstbit_lo = 136,
    firstbit_shi = 137,
    ubfe = 138,
    ibfe = 139,
    bfi = 140,
    bfrev = 141,
    swapc = 142,
    dcl_stream = 143,
    dcl_function_body = 144,
    dcl_function_table = 145,
    dcl_interface = 146,
    dcl_input_control_point_count = 147,
    dcl_output_control_point_count = 148,
    dcl_tess_domain = 149,
    dcl_tess_partitioning = 150,
    dcl_tess_output_primitive = 151,
    dcl_hs_max_tessfactor = 152,
    dcl_hs_fork_phase_instance_count = 153,
    dcl_hs_join_phase_instance_count = 154,
    dcl_thread_group = 155,
    dcl_uav_typed = 156,
    dcl_uav_raw = 157,
    dcl_uav_structured = 158,
    dcl_tgsm_raw = 159,
    dcl_tgsm_structured = 160,
    dcl_resource_raw = 161,
    dcl_resource_structured = 162,
    ld_uav_typed = 163,
    store_uav_typed = 164,
    ld_raw = 165,
    store_raw = 166,
    ld_structured = 167,
    store_structured = 168,
    atomic_and = 169,
    atomic_or = 170,
    atomic_xor = 171,
    atomic_cmp_store = 172,
    atomic_iadd = 173,
    atomic_imax = 174,
    atomic_imin = 175,
    atomic_umax = 176,
    atomic_umin = 177,
    imm_atomic_alloc = 178,
    imm_atomic_consume = 179,
    imm_atomic_iadd = 180,
    imm_atomic_and = 181,
    imm_atomic_or = 182,
    imm_atomic_xor = 183,
    imm_atomic_exch = 184,
    imm_atomic_cmp_exch = 185,
    imm_atomic_imax = 186,
    imm_atomic_imin = 187,
    imm_atomic_umax = 188,
    imm_atomic_umin = 189,
    sync = 190,
    eval_snapped = 203,
    eval_sample_index = 204,
    eval_centroid = 205,
    dcl_gs_instance_count = 206,
    abort_op = 207,
    debug_break = 208,
    _,
};

/// Return type modifier for `resinfo` (`D3D10_SB_RESINFO_INSTRUCTION_RETURN_TYPE`).
pub const ResinfoReturnType = enum(u2) {
    float = 0,
    rcp_float = 1,
    uint = 2,
    _,
};

/// Instruction opcode token bitfield (`packed struct(u32)`).
pub const OpcodeToken = packed struct(u32) {
    opcode: Opcode,
    controls: u13 = 0,
    length: u7,
    extended: bool = false,

    pub fn saturate(self: OpcodeToken) bool {
        // Bit 13 overall = bit 2 of `controls`.
        return (self.controls & (1 << 2)) != 0;
    }

    pub fn testNonZero(self: OpcodeToken) bool {
        // Bit 18 overall = bit 7 of `controls`.
        return (self.controls & (1 << 7)) != 0;
    }

    pub fn resourceDim(self: OpcodeToken) ResourceDim {
        // Bits 11..15 overall = bits 0..4 of `controls`.
        return @enumFromInt(@as(u5, @truncate(self.controls & 0x1F)));
    }

    pub fn resinfoReturnType(self: OpcodeToken) ResinfoReturnType {
        // Bits 11..12 overall = bits 0..1 of `controls`.
        return @enumFromInt(@as(u2, @truncate(self.controls & 0x3)));
    }

    pub fn cbDynamicIndexed(self: OpcodeToken) bool {
        // Bit 11 overall = bit 0 of `controls`.
        return (self.controls & 1) != 0;
    }

    pub fn interpolationMode(self: OpcodeToken) InterpolationMode {
        // Bits 11..14 overall = bits 0..3 of `controls` (`D3D10_SB_INTERPOLATION_MODE`).
        return @enumFromInt(@as(u4, @truncate(self.controls & 0xF)));
    }
};

/// Pixel shader input interpolation mode (`D3D10_SB_INTERPOLATION_MODE`).
pub const InterpolationMode = enum(u4) {
    undefined = 0,
    constant = 1,
    linear = 2,
    linear_centroid = 3,
    linear_noperspective = 4,
    linear_noperspective_centroid = 5,
    linear_sample = 6,
    linear_noperspective_sample = 7,
    _,
};

/// Extended opcode token bitfield.
pub const ExtendedOpcodeToken = packed struct(u32) {
    ext_type: u6,
    payload: u25 = 0,
    extended: bool = false,
};

/// Resource dimension (`D3D10_SB_RESOURCE_DIMENSION`).
pub const ResourceDim = enum(u5) {
    unknown = 0,
    buffer = 1,
    texture1d = 2,
    texture2d = 3,
    texture2d_ms = 4,
    texture3d = 5,
    texturecube = 6,
    texture1d_array = 7,
    texture2d_array = 8,
    texture2d_ms_array = 9,
    texturecube_array = 10,
    raw_buffer = 11,
    structured_buffer = 12,
    _,
};

/// Operand component count (`D3D10_SB_OPERAND_NUM_COMPONENTS`).
pub const ComponentCount = enum(u2) {
    zero = 0,
    one = 1,
    four = 2,
    n = 3,
};

/// Operand 4-component selection mode (`D3D10_SB_OPERAND_4_COMPONENT_SELECTION_MODE`).
pub const SelectionMode = enum(u2) {
    mask = 0,
    swizzle = 1,
    select1 = 2,
    reserved = 3,
};

/// Operand index representation (`D3D10_SB_OPERAND_INDEX_REPRESENTATION`).
pub const IndexRepr = enum(u3) {
    immediate32 = 0,
    immediate64 = 1,
    relative = 2,
    immediate32_plus_relative = 3,
    immediate64_plus_relative = 4,
    _,
};

/// SM 4.0 / 5.0 operand register / value type (`D3D10_SB_OPERAND_TYPE`).
pub const OperandType = enum(u8) {
    temp = 0, // r#
    input = 1, // v#
    output = 2, // o#
    indexable_temp = 3, // x#
    immediate32 = 4, // l(...)
    immediate64 = 5, // d(...)
    sampler = 6, // s#
    resource = 7, // t#
    constant_buffer = 8, // cb#
    immediate_constant_buffer = 9,
    label = 10,
    input_primitive_id = 11,
    output_depth = 12,
    null_reg = 13,
    stream = 14,
    input_coverage_mask = 15,
    function_table = 16,
    interface_reg = 17,
    unordered_access_view = 30, // u#
    thread_group_shared_memory = 31, // g#
    input_thread_id = 32, // vThreadID (SV_DispatchThreadID)
    input_thread_group_id = 33, // vThreadGroupID
    input_thread_id_in_group = 34, // vThreadIDInGroup
    inner_coverage = 35,
    input_thread_id_in_group_flattened = 36,
    input_gs_instance_id = 37,
    output_depth_greater_equal = 38,
    output_depth_less_equal = 39,
    cycle_counter = 40,
    _,
};

/// Operand token bitfield (`packed struct(u32)`).
pub const OperandToken = packed struct(u32) {
    num_components: ComponentCount,
    selection_mode: SelectionMode,
    comp_sel: u8,
    operand_type: OperandType,
    index_dim: u2,
    index0_repr: IndexRepr = .immediate32,
    index1_repr: IndexRepr = .immediate32,
    index2_repr: IndexRepr = .immediate32,
    extended: bool = false,

    pub fn writeMask(self: OperandToken) u4 {
        return @truncate(self.comp_sel & 0x0F);
    }

    pub fn swizzle(self: OperandToken) [4]u2 {
        return switch (self.selection_mode) {
            .swizzle => .{
                @truncate((self.comp_sel >> 0) & 0x3),
                @truncate((self.comp_sel >> 2) & 0x3),
                @truncate((self.comp_sel >> 4) & 0x3),
                @truncate((self.comp_sel >> 6) & 0x3),
            },
            .select1 => blk: {
                const c: u2 = @truncate(self.comp_sel & 0x3);
                break :blk .{ c, c, c, c };
            },
            else => .{ 0, 1, 2, 3 },
        };
    }

    pub fn indexRepr(self: OperandToken, dim: usize) IndexRepr {
        return switch (dim) {
            0 => self.index0_repr,
            1 => self.index1_repr,
            2 => self.index2_repr,
            else => .immediate32,
        };
    }
};

/// Extended operand token bitfield (modifiers `neg` and `abs`).
pub const ExtendedOperandToken = packed struct(u32) {
    ext_type: u6 = 1, // 1 = operand modifier
    neg: bool = false,
    abs: bool = false,
    reserved: u23 = 0,
    extended: bool = false,
};

/// Compact non-recursive descriptor for a relative index sub-operand (e.g. `r0.x` in `cb0[r0.x + 1]`).
pub const RelIndex = struct {
    present: bool = false,
    operand_type: OperandType = .temp,
    reg: u32 = 0,
    sub_index: u32 = 0,
    component: u2 = 0,
};

/// Decoded instruction operand.
pub const Operand = struct {
    operand_type: OperandType = .null_reg,
    num_components: ComponentCount = .four,
    selection_mode: SelectionMode = .swizzle,
    write_mask: u4 = 0xF,
    swizzle: [4]u2 = .{ 0, 1, 2, 3 },
    index_dim: u2 = 0,
    indices: [3]u32 = .{ 0, 0, 0 },
    rel_indices: [3]RelIndex = @splat(.{}),
    imm32: [4]u32 = .{ 0, 0, 0, 0 },
    neg: bool = false,
    abs: bool = false,

    pub fn immFloat(self: Operand, lane: usize) f32 {
        return @bitCast(self.imm32[lane]);
    }
};

/// Decoded SM 4.0 / 5.0 instruction.
pub const Instruction = struct {
    opcode: Opcode,
    saturate: bool = false,
    test_nonzero: bool = false,
    sync_flags: u4 = 0,
    resource_dim: ResourceDim = .unknown,
    resinfo_return_type: ResinfoReturnType = .float,
    resource_return_type: [4]u4 = .{ 0, 0, 0, 0 },
    cb_dynamic_indexed: bool = false,
    interpolation_mode: InterpolationMode = .undefined,
    texel_offset: ?[3]i8 = null,
    temp_count: u32 = 0,
    indexable_temp_reg: u32 = 0,
    indexable_temp_count: u32 = 0,
    indexable_temp_components: u32 = 4,
    thread_group_size: [3]u32 = .{ 1, 1, 1 },
    structured_stride: u32 = 0,
    tgsm_count: u32 = 0,
    gs_primitive: u32 = 0,
    gs_topology: u32 = 0,
    gs_max_vertices: u32 = 0,
    gs_instance_count: u32 = 1,
    sys_val_name: SystemValueType = .undefined,
    operand_count: u8 = 0,
    operands: [8]Operand = @splat(.{}),

    pub fn operandSlice(self: *const Instruction) []const Operand {
        return self.operands[0..self.operand_count];
    }
};

/// Fully decoded DXBC shader module (header, signatures, and SM 4/5 instructions).
pub const DxbcModule = struct {
    container: DxbcContainer,
    version: VersionToken,
    inputs: []SignatureElement,
    outputs: []SignatureElement,
    instructions: []Instruction,
    icb_data: [][4]u32 = &.{},

    pub fn deinit(self: *DxbcModule, allocator: std.mem.Allocator) void {
        allocator.free(self.inputs);
        allocator.free(self.outputs);
        allocator.free(self.instructions);
        if (self.icb_data.len > 0) allocator.free(self.icb_data);
        self.* = undefined;
    }
};

fn readDword(data: []const u8, dword_idx: usize) ParseError!u32 {
    const byte_off = dword_idx * 4;
    if (byte_off + 4 > data.len) return error.UnexpectedEndOfStream;
    return std.mem.readInt(u32, data[byte_off..][0..4], .little);
}

fn decodeRelIndex(data: []const u8, cursor: *usize, end_dword: usize) ParseError!RelIndex {
    if (cursor.* >= end_dword) return error.UnexpectedEndOfStream;
    const sub_tok: OperandToken = @bitCast(try readDword(data, cursor.*));
    cursor.* += 1;

    var ext = sub_tok.extended;
    while (ext) {
        if (cursor.* >= end_dword) return error.UnexpectedEndOfStream;
        const ext_tok: ExtendedOperandToken = @bitCast(try readDword(data, cursor.*));
        cursor.* += 1;
        ext = ext_tok.extended;
    }

    var rel = RelIndex{
        .present = true,
        .operand_type = sub_tok.operand_type,
        .component = sub_tok.swizzle()[0],
    };

    var dim: usize = 0;
    while (dim < sub_tok.index_dim) : (dim += 1) {
        const val: u32 = switch (sub_tok.indexRepr(dim)) {
            .immediate32 => blk: {
                if (cursor.* >= end_dword) return error.UnexpectedEndOfStream;
                const v = try readDword(data, cursor.*);
                cursor.* += 1;
                break :blk v;
            },
            .immediate64 => blk: {
                if (cursor.* + 1 >= end_dword) return error.UnexpectedEndOfStream;
                const v = try readDword(data, cursor.*);
                cursor.* += 2;
                break :blk v;
            },
            else => {
                recordDiag(1, 0, @intFromEnum(sub_tok.operand_type), @intFromEnum(sub_tok.indexRepr(dim)), @intFromEnum(sub_tok.num_components));
                return error.UnsupportedOperand;
            },
        };
        if (dim == 0) rel.reg = val else if (dim == 1) rel.sub_index = val;
    }

    return rel;
}

fn decodeOperand(data: []const u8, cursor: *usize, end_dword: usize) ParseError!Operand {
    if (cursor.* >= end_dword) return error.UnexpectedEndOfStream;
    const tok: OperandToken = @bitCast(try readDword(data, cursor.*));
    cursor.* += 1;

    var op = Operand{
        .operand_type = tok.operand_type,
        .num_components = tok.num_components,
        .selection_mode = tok.selection_mode,
        .write_mask = if (tok.selection_mode == .mask) tok.writeMask() else 0xF,
        .swizzle = tok.swizzle(),
        .index_dim = tok.index_dim,
    };

    var ext = tok.extended;
    while (ext) {
        if (cursor.* >= end_dword) return error.UnexpectedEndOfStream;
        const ext_tok: ExtendedOperandToken = @bitCast(try readDword(data, cursor.*));
        cursor.* += 1;
        if (ext_tok.ext_type == 1) {
            op.neg = ext_tok.neg;
            op.abs = ext_tok.abs;
        }
        ext = ext_tok.extended;
    }

    if (tok.operand_type == .immediate32) {
        const count: usize = switch (tok.num_components) {
            .one => 1,
            .four => 4,
            else => {
                recordDiag(1, 0, @intFromEnum(tok.operand_type), 0, @intFromEnum(tok.num_components));
                return error.UnsupportedOperand;
            },
        };
        var lane: usize = 0;
        while (lane < count) : (lane += 1) {
            if (cursor.* >= end_dword) return error.UnexpectedEndOfStream;
            op.imm32[lane] = try readDword(data, cursor.*);
            cursor.* += 1;
        }
        if (count == 1) {
            // Broadcast scalar immediate for convenient uniform 4-lane access.
            op.imm32[1] = op.imm32[0];
            op.imm32[2] = op.imm32[0];
            op.imm32[3] = op.imm32[0];
        }
        return op;
    }

    if (tok.operand_type == .immediate64) {
        const count: usize = switch (tok.num_components) {
            .one => 2,
            .four => 8,
            else => {
                recordDiag(1, 0, @intFromEnum(tok.operand_type), 0, @intFromEnum(tok.num_components));
                return error.UnsupportedOperand;
            },
        };
        if (cursor.* + count > end_dword) return error.UnexpectedEndOfStream;
        cursor.* += count;
        return op;
    }

    var dim: usize = 0;
    while (dim < tok.index_dim) : (dim += 1) {
        switch (tok.indexRepr(dim)) {
            .immediate32 => {
                if (cursor.* >= end_dword) return error.UnexpectedEndOfStream;
                op.indices[dim] = try readDword(data, cursor.*);
                cursor.* += 1;
            },
            .immediate64 => {
                if (cursor.* + 1 >= end_dword) return error.UnexpectedEndOfStream;
                op.indices[dim] = try readDword(data, cursor.*);
                cursor.* += 2;
            },
            .relative => {
                op.indices[dim] = 0;
                op.rel_indices[dim] = try decodeRelIndex(data, cursor, end_dword);
            },
            .immediate32_plus_relative => {
                if (cursor.* >= end_dword) return error.UnexpectedEndOfStream;
                op.indices[dim] = try readDword(data, cursor.*);
                cursor.* += 1;
                op.rel_indices[dim] = try decodeRelIndex(data, cursor, end_dword);
            },
            .immediate64_plus_relative => {
                if (cursor.* + 1 >= end_dword) return error.UnexpectedEndOfStream;
                op.indices[dim] = try readDword(data, cursor.*);
                cursor.* += 2;
                op.rel_indices[dim] = try decodeRelIndex(data, cursor, end_dword);
            },
            else => {
                recordDiag(1, 0, @intFromEnum(tok.operand_type), @intFromEnum(tok.indexRepr(dim)), @intFromEnum(tok.num_components));
                return error.UnsupportedOperand;
            },
        }
    }

    return op;
}

/// Parses a DXBC container and decodes its signatures and SM 4.0/5.0 instructions.
pub fn decodeModule(allocator: std.mem.Allocator, bytes: []const u8) ParseError!DxbcModule {
    const container = try DxbcContainer.parse(bytes);
    const shader_chunk = container.shaderChunk() orelse return error.MissingShaderChunk;

    if (shader_chunk.data.len < 8) return error.InvalidShaderHeader;
    const version: VersionToken = @bitCast(try readDword(shader_chunk.data, 0));
    const total_dwords = try readDword(shader_chunk.data, 1);
    if (total_dwords < 2 or @as(usize, total_dwords) * 4 > shader_chunk.data.len) {
        return error.InvalidShaderHeader;
    }

    const inputs = if (container.inputSignatureChunk()) |c|
        try parseSignatureChunk(allocator, c)
    else
        try allocator.alloc(SignatureElement, 0);
    errdefer allocator.free(inputs);

    const outputs = if (container.outputSignatureChunk()) |c|
        try parseSignatureChunk(allocator, c)
    else
        try allocator.alloc(SignatureElement, 0);
    errdefer allocator.free(outputs);

    var insts: std.ArrayList(Instruction) = .empty;
    errdefer insts.deinit(allocator);
    var icb_entries: std.ArrayList([4]u32) = .empty;
    errdefer icb_entries.deinit(allocator);

    var pc: usize = 2;
    while (pc < total_dwords) {
        const raw_op = try readDword(shader_chunk.data, pc);
        const op_tok: OpcodeToken = @bitCast(raw_op);
        if (op_tok.opcode == .customdata) {
            if (pc + 1 >= total_dwords) return error.UnexpectedEndOfStream;
            const custom_len: usize = try readDword(shader_chunk.data, pc + 1);
            if (custom_len < 2 or pc + custom_len > total_dwords) return error.InvalidInstructionLength;
            const custom_class: u32 = raw_op >> 11;
            if (custom_class == 0) {
                // D3D10_SB_CUSTOMDATA_DCL_IMMEDIATE_CONSTANT_BUFFER: groups of 4 dwords.
                var d: usize = pc + 2;
                while (d + 4 <= pc + custom_len) : (d += 4) {
                    try icb_entries.append(allocator, .{
                        try readDword(shader_chunk.data, d),
                        try readDword(shader_chunk.data, d + 1),
                        try readDword(shader_chunk.data, d + 2),
                        try readDword(shader_chunk.data, d + 3),
                    });
                }
            }
            pc += custom_len;
            continue;
        }
        const inst_len: usize = op_tok.length;
        if (inst_len == 0 or pc + inst_len > total_dwords) return error.InvalidInstructionLength;

        const inst_end = pc + inst_len;
        var cursor = pc + 1;

        var texel_offset: ?[3]i8 = null;
        var ext = op_tok.extended;
        while (ext) {
            if (cursor >= inst_end) return error.UnexpectedEndOfStream;
            const ext_raw = try readDword(shader_chunk.data, cursor);
            const ext_tok: ExtendedOpcodeToken = @bitCast(ext_raw);
            cursor += 1;
            if (ext_tok.ext_type == 1) { // D3D10_SB_EXTENDED_OPCODE_SAMPLE_CONTROLS (_aoffimmi)
                const ou: i4 = @bitCast(@as(u4, @truncate(ext_raw >> 9)));
                const ov: i4 = @bitCast(@as(u4, @truncate(ext_raw >> 13)));
                const ow: i4 = @bitCast(@as(u4, @truncate(ext_raw >> 17)));
                if (ou != 0 or ov != 0 or ow != 0) {
                    texel_offset = .{ @as(i8, ou), @as(i8, ov), @as(i8, ow) };
                }
            }
            ext = ext_tok.extended;
        }

        var inst = Instruction{
            .opcode = op_tok.opcode,
            .saturate = op_tok.saturate(),
            .test_nonzero = op_tok.testNonZero(),
            .resource_dim = op_tok.resourceDim(),
            .resinfo_return_type = op_tok.resinfoReturnType(),
            .cb_dynamic_indexed = op_tok.cbDynamicIndexed(),
            .interpolation_mode = op_tok.interpolationMode(),
            .texel_offset = texel_offset,
        };

        switch (op_tok.opcode) {
            .dcl_global_flags => {
                // Controls-only declaration.
            },
            .dcl_temps => {
                if (cursor >= inst_end) return error.UnexpectedEndOfStream;
                inst.temp_count = try readDword(shader_chunk.data, cursor);
                cursor += 1;
            },
            .dcl_indexable_temp => {
                if (cursor + 3 > inst_end) return error.UnexpectedEndOfStream;
                inst.indexable_temp_reg = try readDword(shader_chunk.data, cursor);
                inst.indexable_temp_count = try readDword(shader_chunk.data, cursor + 1);
                inst.indexable_temp_components = try readDword(shader_chunk.data, cursor + 2);
                cursor += 3;
            },
            .dcl_thread_group => {
                if (cursor + 3 > inst_end) return error.UnexpectedEndOfStream;
                inst.thread_group_size = .{
                    try readDword(shader_chunk.data, cursor),
                    try readDword(shader_chunk.data, cursor + 1),
                    try readDword(shader_chunk.data, cursor + 2),
                };
                cursor += 3;
            },
            .dcl_resource, .dcl_uav_typed => {
                inst.operands[0] = try decodeOperand(shader_chunk.data, &cursor, inst_end);
                inst.operand_count = 1;
                if (cursor < inst_end) {
                    const ret_tok = try readDword(shader_chunk.data, cursor);
                    cursor += 1;
                    inst.resource_return_type = .{
                        @truncate((ret_tok >> 0) & 0xF),
                        @truncate((ret_tok >> 4) & 0xF),
                        @truncate((ret_tok >> 8) & 0xF),
                        @truncate((ret_tok >> 12) & 0xF),
                    };
                }
            },
            .dcl_resource_raw, .dcl_uav_raw => {
                inst.operands[0] = try decodeOperand(shader_chunk.data, &cursor, inst_end);
                inst.operand_count = 1;
                cursor = inst_end;
            },
            .dcl_resource_structured, .dcl_uav_structured => {
                inst.operands[0] = try decodeOperand(shader_chunk.data, &cursor, inst_end);
                inst.operand_count = 1;
                if (cursor >= inst_end) return error.UnexpectedEndOfStream;
                inst.structured_stride = try readDword(shader_chunk.data, cursor);
                cursor += 1;
            },
            .dcl_tgsm_raw => {
                inst.operands[0] = try decodeOperand(shader_chunk.data, &cursor, inst_end);
                inst.operand_count = 1;
                if (cursor >= inst_end) return error.UnexpectedEndOfStream;
                inst.tgsm_count = try readDword(shader_chunk.data, cursor);
                inst.structured_stride = 4;
                cursor += 1;
            },
            .dcl_tgsm_structured => {
                inst.operands[0] = try decodeOperand(shader_chunk.data, &cursor, inst_end);
                inst.operand_count = 1;
                if (cursor + 2 > inst_end) return error.UnexpectedEndOfStream;
                inst.structured_stride = try readDword(shader_chunk.data, cursor);
                inst.tgsm_count = try readDword(shader_chunk.data, cursor + 1);
                cursor += 2;
            },
            .dcl_indexrange => {
                inst.operands[0] = try decodeOperand(shader_chunk.data, &cursor, inst_end);
                inst.operand_count = 1;
                if (cursor < inst_end) {
                    inst.tgsm_count = try readDword(shader_chunk.data, cursor);
                    cursor += 1;
                }
            },
            .sync => {
                inst.sync_flags = @truncate(op_tok.controls & 0xF);
                cursor = inst_end;
            },
            .dcl_gs_output_primitive_topology => {
                inst.gs_topology = op_tok.controls & 0x3F;
                cursor = inst_end;
            },
            .dcl_gs_input_primitive => {
                inst.gs_primitive = op_tok.controls & 0x3F;
                cursor = inst_end;
            },
            .dcl_max_output_vertex_count => {
                if (cursor < inst_end) {
                    inst.gs_max_vertices = try readDword(shader_chunk.data, cursor);
                }
                cursor = inst_end;
            },
            .dcl_gs_instance_count => {
                if (cursor < inst_end) {
                    inst.gs_instance_count = @max(try readDword(shader_chunk.data, cursor), 1);
                }
                cursor = inst_end;
            },
            .dcl_function_body,
            .dcl_function_table,
            .dcl_interface,
            .dcl_input_control_point_count,
            .dcl_output_control_point_count,
            .dcl_tess_domain,
            .dcl_tess_partitioning,
            .dcl_tess_output_primitive,
            .dcl_hs_max_tessfactor,
            .dcl_hs_fork_phase_instance_count,
            .dcl_hs_join_phase_instance_count,
            => {
                cursor = inst_end;
            },
            .dcl_input_sgv, .dcl_input_siv, .dcl_input_ps_sgv, .dcl_input_ps_siv, .dcl_output_sgv, .dcl_output_siv => {
                inst.operands[0] = try decodeOperand(shader_chunk.data, &cursor, inst_end);
                inst.operand_count = 1;
                if (cursor < inst_end) {
                    inst.sys_val_name = @enumFromInt(try readDword(shader_chunk.data, cursor));
                    cursor += 1;
                }
            },
            else => {
                while (cursor < inst_end) {
                    if (inst.operand_count >= inst.operands.len) return error.TooManyOperands;
                    inst.operands[inst.operand_count] = decodeOperand(shader_chunk.data, &cursor, inst_end) catch |e| {
                        last_diag.opcode = @intFromEnum(op_tok.opcode);
                        return e;
                    };
                    inst.operand_count += 1;
                }
            },
        }

        try insts.append(allocator, inst);
        pc = inst_end;
    }

    return .{
        .container = container,
        .version = version,
        .inputs = inputs,
        .outputs = outputs,
        .instructions = try insts.toOwnedSlice(allocator),
        .icb_data = try icb_entries.toOwnedSlice(allocator),
    };
}

// ============================================================================
// DXBC Test / Synthesis Helpers
// ============================================================================

pub const TestSigSpec = struct {
    semantic_name: []const u8,
    semantic_index: u32 = 0,
    system_value_type: SystemValueType = .undefined,
    component_type: RegisterComponentType = .float32,
    register: u32,
    mask: u8 = 0xF,
    read_write_mask: u8 = 0xF,
};

/// Encodes an opcode token dword.
pub fn encodeOpcodeToken(opcode: Opcode, length: u7, controls: u13) u32 {
    return @bitCast(OpcodeToken{
        .opcode = opcode,
        .controls = controls,
        .length = length,
        .extended = false,
    });
}

/// Encodes an operand token dword.
pub fn encodeOperandToken(
    op_type: OperandType,
    num_components: ComponentCount,
    selection_mode: SelectionMode,
    comp_sel: u8,
    index_dim: u2,
    extended: bool,
) u32 {
    return @bitCast(OperandToken{
        .num_components = num_components,
        .selection_mode = selection_mode,
        .comp_sel = comp_sel,
        .operand_type = op_type,
        .index_dim = index_dim,
        .extended = extended,
    });
}

/// Helper to pack a 4-component swizzle (x, y, z, w in 0..3) into `comp_sel`.
pub fn packSwizzle(x: u2, y: u2, z: u2, w: u2) u8 {
    return @as(u8, x) | (@as(u8, y) << 2) | (@as(u8, z) << 4) | (@as(u8, w) << 6);
}

pub const SWIZZLE_XYZW: u8 = packSwizzle(0, 1, 2, 3);

/// Helper to encode a destination register operand (masked write).
pub fn appendDstReg(out: *std.ArrayList(u32), allocator: std.mem.Allocator, op_type: OperandType, reg: u32, mask: u4) !void {
    try out.append(allocator, encodeOperandToken(op_type, .four, .mask, mask, 1, false));
    try out.append(allocator, reg);
}

/// Helper to encode a 1D-indexed source register operand (swizzled read, optional neg/abs).
pub fn appendSrcReg(
    out: *std.ArrayList(u32),
    allocator: std.mem.Allocator,
    op_type: OperandType,
    reg: u32,
    swizzle: u8,
    neg: bool,
    abs: bool,
) !void {
    const ext = neg or abs;
    try out.append(allocator, encodeOperandToken(op_type, .four, .swizzle, swizzle, 1, ext));
    if (ext) {
        try out.append(allocator, @bitCast(ExtendedOperandToken{ .neg = neg, .abs = abs }));
    }
    try out.append(allocator, reg);
}

/// Helper to encode a 2D-indexed constant buffer operand `cb<slot>[<vec4_idx>]`.
pub fn appendCbufferSrc(
    out: *std.ArrayList(u32),
    allocator: std.mem.Allocator,
    slot: u32,
    vec4_idx: u32,
    swizzle: u8,
) !void {
    try out.append(allocator, encodeOperandToken(.constant_buffer, .four, .swizzle, swizzle, 2, false));
    try out.append(allocator, slot);
    try out.append(allocator, vec4_idx);
}

/// Helper to encode a 4-lane immediate32 float operand.
pub fn appendImm4f(out: *std.ArrayList(u32), allocator: std.mem.Allocator, vals: [4]f32) !void {
    try out.append(allocator, encodeOperandToken(.immediate32, .four, .mask, 0, 0, false));
    for (vals) |v| try out.append(allocator, @bitCast(v));
}

/// Helper to encode a 1-lane immediate32 u32 operand.
pub fn appendImm1u(out: *std.ArrayList(u32), allocator: std.mem.Allocator, val: u32) !void {
    try out.append(allocator, encodeOperandToken(.immediate32, .one, .mask, 0, 0, false));
    try out.append(allocator, val);
}

/// Helper to encode a 1-lane immediate32 f32 operand.
pub fn appendImm1f(out: *std.ArrayList(u32), allocator: std.mem.Allocator, val: f32) !void {
    try out.append(allocator, encodeOperandToken(.immediate32, .one, .mask, 0, 0, false));
    try out.append(allocator, @bitCast(val));
}

/// Helper to encode a 4-lane immediate32 u32 operand.
pub fn appendImm4u(out: *std.ArrayList(u32), allocator: std.mem.Allocator, vals: [4]u32) !void {
    try out.append(allocator, encodeOperandToken(.immediate32, .four, .mask, 0, 0, false));
    for (vals) |v| try out.append(allocator, v);
}

/// Helper to encode a 4-lane immediate32 i32 operand.
pub fn appendImm4i(out: *std.ArrayList(u32), allocator: std.mem.Allocator, vals: [4]i32) !void {
    try out.append(allocator, encodeOperandToken(.immediate32, .four, .mask, 0, 0, false));
    for (vals) |v| try out.append(allocator, @bitCast(v));
}

/// Helper to encode a `null` destination operand (for unused dual-output slots).
pub fn appendNullDst(out: *std.ArrayList(u32), allocator: std.mem.Allocator) !void {
    try out.append(allocator, encodeOperandToken(.null_reg, .zero, .mask, 0, 0, false));
}

/// Helper to encode an unindexed register operand (e.g. `vThreadID`).
pub fn appendSpecialSrc(out: *std.ArrayList(u32), allocator: std.mem.Allocator, op_type: OperandType, swizzle: u8) !void {
    try out.append(allocator, encodeOperandToken(op_type, .four, .swizzle, swizzle, 0, false));
}

/// Helper to encode a resource / sampler / UAV declaration operand (`t#`, `s#`, `u#`).
pub fn appendSlotOperand(out: *std.ArrayList(u32), allocator: std.mem.Allocator, op_type: OperandType, slot: u32) !void {
    try out.append(allocator, encodeOperandToken(op_type, .zero, .mask, 0, 1, false));
    try out.append(allocator, slot);
}

fn buildSigChunkPayload(allocator: std.mem.Allocator, elems: []const TestSigSpec) ![]u8 {
    var buf: std.ArrayList(u8) = .empty;
    errdefer buf.deinit(allocator);

    const header_and_table_size: usize = 8 + elems.len * 24;
    var string_offsets = try allocator.alloc(u32, elems.len);
    defer allocator.free(string_offsets);

    var str_buf: std.ArrayList(u8) = .empty;
    defer str_buf.deinit(allocator);

    for (elems, 0..) |el, idx| {
        string_offsets[idx] = @intCast(header_and_table_size + str_buf.items.len);
        try str_buf.appendSlice(allocator, el.semantic_name);
        try str_buf.append(allocator, 0);
    }
    // Pad string table to 4-byte boundary.
    while ((str_buf.items.len & 3) != 0) try str_buf.append(allocator, 0);

    var tmp4: [4]u8 = undefined;
    std.mem.writeInt(u32, &tmp4, @intCast(elems.len), .little);
    try buf.appendSlice(allocator, &tmp4);
    std.mem.writeInt(u32, &tmp4, 8, .little);
    try buf.appendSlice(allocator, &tmp4);

    for (elems, 0..) |el, idx| {
        const words = [6]u32{
            string_offsets[idx],
            el.semantic_index,
            @intFromEnum(el.system_value_type),
            @intFromEnum(el.component_type),
            el.register,
            @as(u32, el.mask) | (@as(u32, el.read_write_mask) << 8),
        };
        for (words) |w| {
            std.mem.writeInt(u32, &tmp4, w, .little);
            try buf.appendSlice(allocator, &tmp4);
        }
    }
    try buf.appendSlice(allocator, str_buf.items);
    return buf.toOwnedSlice(allocator);
}

/// Synthesizes a valid DXBC binary container with `ISGN`, `OSGN`, and `SHEX` chunks.
pub fn buildTestDxbc(
    allocator: std.mem.Allocator,
    program_type: ProgramType,
    major: u4,
    minor: u4,
    inputs: []const TestSigSpec,
    outputs: []const TestSigSpec,
    instruction_words: []const u32,
) ![]u8 {
    const isgn = try buildSigChunkPayload(allocator, inputs);
    defer allocator.free(isgn);
    const osgn = try buildSigChunkPayload(allocator, outputs);
    defer allocator.free(osgn);

    const total_dwords: u32 = @intCast(2 + instruction_words.len);
    const shex = try allocator.alloc(u8, @as(usize, total_dwords) * 4);
    defer allocator.free(shex);

    const ver_word: u32 = @bitCast(VersionToken{
        .minor = minor,
        .major = major,
        .program_type = program_type,
    });
    std.mem.writeInt(u32, shex[0..4], ver_word, .little);
    std.mem.writeInt(u32, shex[4..8], total_dwords, .little);
    for (instruction_words, 0..) |w, i| {
        std.mem.writeInt(u32, shex[(2 + i) * 4 ..][0..4], w, .little);
    }

    const chunks = [_]ChunkView{
        .{ .fourcc = FourCC.ISGN, .data = isgn },
        .{ .fourcc = FourCC.OSGN, .data = osgn },
        .{ .fourcc = FourCC.SHEX, .data = shex },
    };

    const header_size: usize = 32 + chunks.len * 4;
    var total_size: usize = header_size;
    var offsets: [chunks.len]u32 = undefined;
    for (chunks, 0..) |c, i| {
        offsets[i] = @intCast(total_size);
        total_size += 8 + c.data.len;
    }

    const out = try allocator.alloc(u8, total_size);
    @memset(out, 0);
    @memcpy(out[0..4], &DXBC_MAGIC);
    std.mem.writeInt(u32, out[20..24], 1, .little); // DXBC container version 1
    std.mem.writeInt(u32, out[24..28], @intCast(total_size), .little);
    std.mem.writeInt(u32, out[28..32], @intCast(chunks.len), .little);
    for (offsets, 0..) |off, i| {
        std.mem.writeInt(u32, out[32 + i * 4 ..][0..4], off, .little);
    }
    for (chunks, 0..) |c, i| {
        const off = offsets[i];
        @memcpy(out[off .. off + 4], &c.fourcc);
        std.mem.writeInt(u32, out[off + 4 ..][0..4], @intCast(c.data.len), .little);
        @memcpy(out[off + 8 .. off + 8 + c.data.len], c.data);
    }
    return out;
}

// ============================================================================
// Unit Tests
// ============================================================================

test "DXBC container validation rejects corrupt inputs" {
    try std.testing.expectError(error.TooShort, DxbcContainer.parse("DXBC"));
    var bad_magic: [32]u8 = @splat(0);
    @memcpy(bad_magic[0..4], "NOPE");
    try std.testing.expectError(error.InvalidMagic, DxbcContainer.parse(&bad_magic));

    var bad_size: [32]u8 = @splat(0);
    @memcpy(bad_size[0..4], "DXBC");
    std.mem.writeInt(u32, bad_size[24..28], 1024, .little);
    try std.testing.expectError(error.InvalidContainerSize, DxbcContainer.parse(&bad_size));
}

test "DXBC synthesis and SM 5.0 instruction + modifier decoding" {
    const allocator = std.testing.allocator;
    var words: std.ArrayList(u32) = .empty;
    defer words.deinit(allocator);

    // dcl_temps 2
    try words.append(allocator, encodeOpcodeToken(.dcl_temps, 2, 0));
    try words.append(allocator, 2);

    // dcl_constantbuffer cb0[4], immediateIndexed
    try words.append(allocator, encodeOpcodeToken(.dcl_constantbuffer, 4, 0));
    try appendCbufferSrc(&words, allocator, 0, 4, SWIZZLE_XYZW);

    // mad_sat r0.xyzw, -|v0.xyzw|, cb0[0].xyzw, l(1.0, 2.0, 3.0, 4.0)
    const mad_start = words.items.len;
    try words.append(allocator, 0); // placeholder for opcode token
    try appendDstReg(&words, allocator, .temp, 0, 0xF);
    try appendSrcReg(&words, allocator, .input, 0, SWIZZLE_XYZW, true, true);
    try appendCbufferSrc(&words, allocator, 0, 0, SWIZZLE_XYZW);
    try appendImm4f(&words, allocator, .{ 1.0, 2.0, 3.0, 4.0 });
    words.items[mad_start] = encodeOpcodeToken(.mad, @intCast(words.items.len - mad_start), 1 << 2);

    // mov o0.xyzw, r0.xyzw
    const mov_start = words.items.len;
    try words.append(allocator, 0);
    try appendDstReg(&words, allocator, .output, 0, 0xF);
    try appendSrcReg(&words, allocator, .temp, 0, SWIZZLE_XYZW, false, false);
    words.items[mov_start] = encodeOpcodeToken(.mov, @intCast(words.items.len - mov_start), 0);

    // ret
    try words.append(allocator, encodeOpcodeToken(.ret, 1, 0));

    const bin = try buildTestDxbc(
        allocator,
        .vertex,
        5,
        0,
        &.{.{ .semantic_name = "POSITION", .register = 0 }},
        &.{.{ .semantic_name = "SV_Position", .system_value_type = .position, .register = 0 }},
        words.items,
    );
    defer allocator.free(bin);

    var mod = try decodeModule(allocator, bin);
    defer mod.deinit(allocator);

    try std.testing.expectEqual(ProgramType.vertex, mod.version.program_type);
    try std.testing.expectEqual(@as(u4, 5), mod.version.major);
    try std.testing.expectEqual(@as(usize, 1), mod.inputs.len);
    try std.testing.expectEqualStrings("POSITION", mod.inputs[0].semantic_name);
    try std.testing.expectEqual(@as(usize, 1), mod.outputs.len);
    try std.testing.expectEqual(SystemValueType.position, mod.outputs[0].system_value_type);
    try std.testing.expectEqual(@as(usize, 5), mod.instructions.len);

    const mad = mod.instructions[2];
    try std.testing.expectEqual(Opcode.mad, mad.opcode);
    try std.testing.expect(mad.saturate);
    try std.testing.expectEqual(@as(u8, 4), mad.operand_count);
    try std.testing.expect(mad.operands[1].neg);
    try std.testing.expect(mad.operands[1].abs);
    try std.testing.expectEqual(OperandType.constant_buffer, mad.operands[2].operand_type);
    try std.testing.expectEqual(@as(u32, 0), mad.operands[2].indices[0]);
    try std.testing.expectEqual(@as(u32, 0), mad.operands[2].indices[1]);
    try std.testing.expectEqual(@as(f32, 3.0), mad.operands[3].immFloat(2));
}
