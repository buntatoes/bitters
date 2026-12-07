// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Spec-compliant Khronos SPIR-V 1.6 binary word emitter built from scratch in Zig.

const std = @import("std");
const ir = @import("ir.zig");

// SPIR-V 1.6 magic header: four sacred bytes proving we summoned Khronos's ancient binary eldritch shit-goblin instead of feeding the driver raw potato salad.
pub const SPIRV_MAGIC: u32 = 0x0723_0203;
pub const SPIRV_VERSION_1_6: u32 = 0x0001_0600;
pub const SPIRV_GENERATOR: u32 = 0;

/// Khronos SPIR-V 1.6 instruction opcodes.
// Every single SPIR-V SSA ID must obey strict RPO dominance or spirv-val will kick our teeth straight into our ass.
pub const SpvOp = enum(u16) {
    nop = 0,
    name = 5,
    ext_inst_import = 11,
    ext_inst = 12,
    memory_model = 14,
    entry_point = 15,
    execution_mode = 16,
    capability = 17,
    type_void = 19,
    type_bool = 20,
    type_int = 21,
    type_float = 22,
    type_vector = 23,
    type_image = 25,
    type_sampler = 26,
    type_sampled_image = 27,
    type_array = 28,
    type_runtime_array = 29,
    type_struct = 30,
    type_pointer = 32,
    type_function = 33,
    constant_true = 41,
    constant_false = 42,
    constant = 43,
    constant_composite = 44,
    constant_null = 46,
    function = 54,
    function_end = 56,
    variable = 59,
    load = 61,
    store = 62,
    access_chain = 65,
    decorate = 71,
    member_decorate = 72,
    vector_shuffle = 79,
    composite_construct = 80,
    composite_extract = 81,
    sampled_image = 86,
    image_sample_implicit_lod = 87,
    image_sample_explicit_lod = 88,
    image_sample_dref_implicit_lod = 89,
    image_sample_dref_explicit_lod = 90,
    image_fetch = 95,
    image_gather = 96,
    image_dref_gather = 97,
    image_read = 98,
    image_write = 99,
    image_query_size_lod = 103,
    image_query_size = 104,
    image_query_lod = 105,
    image_query_levels = 106,
    convert_f_to_u = 109,
    convert_f_to_s = 110,
    convert_s_to_f = 111,
    convert_u_to_f = 112,
    bitcast = 124,
    s_negate = 126,
    f_negate = 127,
    i_add = 128,
    f_add = 129,
    i_sub = 130,
    i_mul = 132,
    f_mul = 133,
    u_div = 134,
    f_div = 136,
    u_mod = 137,
    dot = 148,
    i_add_carry = 149,
    i_sub_borrow = 150,
    u_mul_extended = 151,
    s_mul_extended = 152,
    select = 169,
    i_equal = 170,
    i_not_equal = 171,
    u_greater_than_equal = 174,
    s_greater_than_equal = 175,
    u_less_than = 176,
    s_less_than = 177,
    f_ord_equal = 180,
    f_unord_not_equal = 183,
    f_ord_less_than = 184,
    f_ord_greater_than_equal = 190,
    shift_right_logical = 194,
    shift_right_arithmetic = 195,
    shift_left_logical = 196,
    bitwise_or = 197,
    bitwise_xor = 198,
    bitwise_and = 199,
    not = 200,
    bit_field_insert = 201,
    bit_field_s_extract = 202,
    bit_field_u_extract = 203,
    bit_reverse = 204,
    bit_count = 205,
    dpdx = 207,
    dpdy = 208,
    dpdx_fine = 210,
    dpdy_fine = 211,
    dpdx_coarse = 212,
    dpdy_coarse = 213,
    emit_vertex = 218,
    end_primitive = 219,
    control_barrier = 224,
    memory_barrier = 225,
    atomic_exchange = 229,
    atomic_compare_exchange = 230,
    atomic_i_add = 234,
    atomic_s_min = 236,
    atomic_u_min = 237,
    atomic_s_max = 238,
    atomic_u_max = 239,
    atomic_and = 242,
    atomic_or = 243,
    atomic_xor = 244,
    loop_merge = 246,
    selection_merge = 247,
    label = 248,
    branch = 249,
    branch_conditional = 250,
    switch_op = 251,
    kill = 252,
    ret = 253,
    demote_to_helper_invocation = 5380,
};

pub const Capability = struct {
    pub const shader: u32 = 1;
    pub const geometry: u32 = 2;
    pub const image_gather_extended: u32 = 25;
    pub const sample_rate_shading: u32 = 35;
    pub const sampled_cube_array: u32 = 45;
    pub const sampled_buffer: u32 = 46;
    pub const image_buffer: u32 = 47;
    pub const image_query: u32 = 50;
    pub const derivative_control: u32 = 51;
    pub const storage_image_read_without_format: u32 = 55;
    pub const storage_image_write_without_format: u32 = 56;
    pub const demote_to_helper_invocation: u32 = 5379;
};

pub const ImageOperands = struct {
    pub const bias: u32 = 0x01;
    pub const lod: u32 = 0x02;
    pub const grad: u32 = 0x04;
    pub const const_offset: u32 = 0x08;
    pub const offset: u32 = 0x10;
};

pub const AddressingModel = struct {
    pub const logical: u32 = 0;
};

pub const MemoryModel = struct {
    pub const glsl450: u32 = 1;
};

pub const ExecutionModel = struct {
    pub const vertex: u32 = 0;
    pub const geometry: u32 = 3;
    pub const fragment: u32 = 4;
    pub const gl_compute: u32 = 5;
};

pub const ExecutionMode = struct {
    pub const invocations: u32 = 0;
    pub const origin_upper_left: u32 = 7;
    pub const depth_replacing: u32 = 12;
    pub const local_size: u32 = 17;
    pub const input_points: u32 = 19;
    pub const input_lines: u32 = 20;
    pub const input_lines_adjacency: u32 = 21;
    pub const triangles: u32 = 22;
    pub const input_triangles_adjacency: u32 = 23;
    pub const output_vertices: u32 = 26;
    pub const output_points: u32 = 27;
    pub const output_line_strip: u32 = 28;
    pub const output_triangle_strip: u32 = 29;
};

pub const StorageClass = enum(u32) {
    uniform_constant = 0,
    input = 1,
    uniform = 2,
    output = 3,
    workgroup = 4,
    function = 7,
    storage_buffer = 12,
};

pub const Decoration = struct {
    pub const block: u32 = 2;
    pub const array_stride: u32 = 6;
    pub const built_in: u32 = 11;
    pub const no_perspective: u32 = 13;
    pub const flat: u32 = 14;
    pub const centroid: u32 = 16;
    pub const sample: u32 = 17;
    pub const invariant: u32 = 18;
    pub const non_writable: u32 = 24;
    pub const location: u32 = 30;
    pub const binding: u32 = 33;
    pub const descriptor_set: u32 = 34;
    pub const offset: u32 = 35;
};

pub const BuiltIn = struct {
    pub const position: u32 = 0;
    pub const primitive_id: u32 = 7;
    pub const invocation_id: u32 = 8;
    pub const layer: u32 = 9;
    pub const frag_coord: u32 = 15;
    pub const front_facing: u32 = 17;
    pub const frag_depth: u32 = 22;
    pub const workgroup_id: u32 = 26;
    pub const local_invocation_id: u32 = 27;
    pub const global_invocation_id: u32 = 28;
    pub const local_invocation_index: u32 = 29;
    pub const vertex_index: u32 = 42;
    pub const instance_index: u32 = 43;
};

pub const GlslStd450 = struct {
    pub const round_even: u32 = 2;
    pub const trunc: u32 = 3;
    pub const f_abs: u32 = 4;
    pub const s_abs: u32 = 5;
    pub const floor: u32 = 8;
    pub const ceil: u32 = 9;
    pub const fract: u32 = 10;
    pub const sin: u32 = 13;
    pub const cos: u32 = 14;
    pub const exp2: u32 = 29;
    pub const log2: u32 = 30;
    pub const sqrt: u32 = 31;
    pub const inverse_sqrt: u32 = 32;
    pub const f_min: u32 = 37;
    pub const u_min: u32 = 38;
    pub const s_min: u32 = 39;
    pub const f_max: u32 = 40;
    pub const u_max: u32 = 41;
    pub const s_max: u32 = 42;
    pub const f_clamp: u32 = 43;
    pub const n_min: u32 = 79;
    pub const n_max: u32 = 80;
    pub const n_clamp: u32 = 81;
    pub const fma: u32 = 50;
    pub const pack_half_2x16: u32 = 58;
    pub const unpack_half_2x16: u32 = 62;
    pub const find_i_lsb: u32 = 73;
    pub const find_s_msb: u32 = 74;
    pub const find_u_msb: u32 = 75;
};

const PtrKey = struct {
    sc: StorageClass,
    pointee: u32,
};

const BindingResources = struct {
    var_id: u32,
    kind: ir.DescriptorKind,
    stride_bytes: u32,
    ret_type: ir.ResourceReturnType = .float,
};

const Emitter = struct {
    allocator: std.mem.Allocator,
    next_id: u32 = 1,

    // Strict Khronos SPIR-V 1.6 logical sections:
    sec_caps: std.ArrayList(u32) = .empty,
    sec_ext: std.ArrayList(u32) = .empty,
    sec_mem: std.ArrayList(u32) = .empty,
    sec_entry: std.ArrayList(u32) = .empty,
    sec_modes: std.ArrayList(u32) = .empty,
    sec_debug: std.ArrayList(u32) = .empty,
    sec_decorations: std.ArrayList(u32) = .empty,
    sec_types_globals: std.ArrayList(u32) = .empty,
    sec_func: std.ArrayList(u32) = .empty,

    // Canonical type IDs
    glsl_ext_id: u32 = 0,
    ty_void: u32 = 0,
    ty_bool: u32 = 0,
    ty_u32: u32 = 0,
    ty_i32: u32 = 0,
    ty_f32: u32 = 0,
    ty_vec4b: u32 = 0,
    ty_vec2f: u32 = 0,
    ty_vec3f: u32 = 0,
    ty_vec4f: u32 = 0,
    ty_vec2u: u32 = 0,
    ty_vec3u: u32 = 0,
    ty_vec4u: u32 = 0,
    ty_vec2i: u32 = 0,
    ty_vec3i: u32 = 0,
    ty_vec4i: u32 = 0,
    ty_struct_vec4i_x2: u32 = 0,
    ty_struct_vec4u_x2: u32 = 0,
    ty_img_2d: u32 = 0,
    ty_sampler: u32 = 0,
    ty_sampled_img_2d: u32 = 0,
    img_kind_types: [16][3]u32 = @splat(@splat(0)),
    sampled_img_kind_types: [16][3]u32 = @splat(@splat(0)),
    ty_fn_void: u32 = 0,

    // Deduplication caches
    ptr_types: std.AutoHashMapUnmanaged(PtrKey, u32) = .empty,
    const_f32_map: std.AutoHashMapUnmanaged(u32, u32) = .empty,
    const_u32_map: std.AutoHashMapUnmanaged(u32, u32) = .empty,
    const_i32_map: std.AutoHashMapUnmanaged(u32, u32) = .empty,
    const_vec4f_map: std.AutoHashMapUnmanaged([4]u32, u32) = .empty,
    const_vec4u_map: std.AutoHashMapUnmanaged([4]u32, u32) = .empty,
    const_vec4i_map: std.AutoHashMapUnmanaged([4]u32, u32) = .empty,
    const_true_id: u32 = 0,
    const_false_id: u32 = 0,

    fn deinit(self: *Emitter) void {
        self.sec_caps.deinit(self.allocator);
        self.sec_ext.deinit(self.allocator);
        self.sec_mem.deinit(self.allocator);
        self.sec_entry.deinit(self.allocator);
        self.sec_modes.deinit(self.allocator);
        self.sec_debug.deinit(self.allocator);
        self.sec_decorations.deinit(self.allocator);
        self.sec_types_globals.deinit(self.allocator);
        self.sec_func.deinit(self.allocator);
        self.ptr_types.deinit(self.allocator);
        self.const_f32_map.deinit(self.allocator);
        self.const_u32_map.deinit(self.allocator);
        self.const_i32_map.deinit(self.allocator);
        self.const_vec4f_map.deinit(self.allocator);
        self.const_vec4u_map.deinit(self.allocator);
        self.const_vec4i_map.deinit(self.allocator);
    }

    fn allocId(self: *Emitter) u32 {
        const id = self.next_id;
        self.next_id += 1;
        return id;
    }

    fn emitInst(self: *Emitter, buf: *std.ArrayList(u32), op: SpvOp, operands: []const u32) !void {
        const wc: u32 = @intCast(1 + operands.len);
        try buf.append(self.allocator, (wc << 16) | @intFromEnum(op));
        try buf.appendSlice(self.allocator, operands);
    }

    fn stringWordCount(s: []const u8) usize {
        return (s.len + 1 + 3) / 4;
    }

    fn appendStringWords(self: *Emitter, buf: *std.ArrayList(u32), s: []const u8) !void {
        const words = stringWordCount(s);
        var w_idx: usize = 0;
        while (w_idx < words) : (w_idx += 1) {
            var word: u32 = 0;
            var b: usize = 0;
            while (b < 4) : (b += 1) {
                const pos = w_idx * 4 + b;
                const ch: u32 = if (pos < s.len) s[pos] else 0;
                word |= ch << @intCast(b * 8);
            }
            try buf.append(self.allocator, word);
        }
    }

    fn emitExtInstImport(self: *Emitter, name: []const u8) !u32 {
        const id = self.allocId();
        const wc: u32 = @intCast(2 + stringWordCount(name));
        try self.sec_ext.append(self.allocator, (wc << 16) | @intFromEnum(SpvOp.ext_inst_import));
        try self.sec_ext.append(self.allocator, id);
        try self.appendStringWords(&self.sec_ext, name);
        return id;
    }

    fn emitEntryPoint(self: *Emitter, exec_model: u32, fn_id: u32, name: []const u8, iface: []const u32) !void {
        const wc: u32 = @intCast(3 + stringWordCount(name) + iface.len);
        try self.sec_entry.append(self.allocator, (wc << 16) | @intFromEnum(SpvOp.entry_point));
        try self.sec_entry.append(self.allocator, exec_model);
        try self.sec_entry.append(self.allocator, fn_id);
        try self.appendStringWords(&self.sec_entry, name);
        try self.sec_entry.appendSlice(self.allocator, iface);
    }

    fn emitName(self: *Emitter, target: u32, name: []const u8) !void {
        const wc: u32 = @intCast(2 + stringWordCount(name));
        try self.sec_debug.append(self.allocator, (wc << 16) | @intFromEnum(SpvOp.name));
        try self.sec_debug.append(self.allocator, target);
        try self.appendStringWords(&self.sec_debug, name);
    }

    fn emitDecorate(self: *Emitter, target: u32, dec: u32, literals: []const u32) !void {
        const wc: u32 = @intCast(3 + literals.len);
        try self.sec_decorations.append(self.allocator, (wc << 16) | @intFromEnum(SpvOp.decorate));
        try self.sec_decorations.append(self.allocator, target);
        try self.sec_decorations.append(self.allocator, dec);
        try self.sec_decorations.appendSlice(self.allocator, literals);
    }

    fn emitMemberDecorate(self: *Emitter, struct_ty: u32, member: u32, dec: u32, literals: []const u32) !void {
        const wc: u32 = @intCast(4 + literals.len);
        try self.sec_decorations.append(self.allocator, (wc << 16) | @intFromEnum(SpvOp.member_decorate));
        try self.sec_decorations.append(self.allocator, struct_ty);
        try self.sec_decorations.append(self.allocator, member);
        try self.sec_decorations.append(self.allocator, dec);
        try self.sec_decorations.appendSlice(self.allocator, literals);
    }

    fn initCoreTypes(self: *Emitter) !void {
        self.ty_void = self.allocId();
        try self.emitInst(&self.sec_types_globals, .type_void, &.{self.ty_void});

        self.ty_bool = self.allocId();
        try self.emitInst(&self.sec_types_globals, .type_bool, &.{self.ty_bool});

        self.ty_u32 = self.allocId();
        try self.emitInst(&self.sec_types_globals, .type_int, &.{ self.ty_u32, 32, 0 });

        self.ty_i32 = self.allocId();
        try self.emitInst(&self.sec_types_globals, .type_int, &.{ self.ty_i32, 32, 1 });

        self.ty_f32 = self.allocId();
        try self.emitInst(&self.sec_types_globals, .type_float, &.{ self.ty_f32, 32 });

        self.ty_vec4b = self.allocId();
        try self.emitInst(&self.sec_types_globals, .type_vector, &.{ self.ty_vec4b, self.ty_bool, 4 });

        self.ty_vec2f = self.allocId();
        try self.emitInst(&self.sec_types_globals, .type_vector, &.{ self.ty_vec2f, self.ty_f32, 2 });

        self.ty_vec3f = self.allocId();
        try self.emitInst(&self.sec_types_globals, .type_vector, &.{ self.ty_vec3f, self.ty_f32, 3 });

        self.ty_vec4f = self.allocId();
        try self.emitInst(&self.sec_types_globals, .type_vector, &.{ self.ty_vec4f, self.ty_f32, 4 });

        self.ty_vec2u = self.allocId();
        try self.emitInst(&self.sec_types_globals, .type_vector, &.{ self.ty_vec2u, self.ty_u32, 2 });

        self.ty_vec3u = self.allocId();
        try self.emitInst(&self.sec_types_globals, .type_vector, &.{ self.ty_vec3u, self.ty_u32, 3 });

        self.ty_vec4u = self.allocId();
        try self.emitInst(&self.sec_types_globals, .type_vector, &.{ self.ty_vec4u, self.ty_u32, 4 });

        self.ty_vec2i = self.allocId();
        try self.emitInst(&self.sec_types_globals, .type_vector, &.{ self.ty_vec2i, self.ty_i32, 2 });

        self.ty_vec3i = self.allocId();
        try self.emitInst(&self.sec_types_globals, .type_vector, &.{ self.ty_vec3i, self.ty_i32, 3 });

        self.ty_vec4i = self.allocId();
        try self.emitInst(&self.sec_types_globals, .type_vector, &.{ self.ty_vec4i, self.ty_i32, 4 });

        self.ty_fn_void = self.allocId();
        try self.emitInst(&self.sec_types_globals, .type_function, &.{ self.ty_fn_void, self.ty_void });
    }

    fn getStructVec4iX2Type(self: *Emitter) !u32 {
        if (self.ty_struct_vec4i_x2 == 0) {
            self.ty_struct_vec4i_x2 = self.allocId();
            try self.emitInst(&self.sec_types_globals, .type_struct, &.{
                self.ty_struct_vec4i_x2, self.ty_vec4i, self.ty_vec4i,
            });
        }
        return self.ty_struct_vec4i_x2;
    }

    fn getStructVec4uX2Type(self: *Emitter) !u32 {
        if (self.ty_struct_vec4u_x2 == 0) {
            self.ty_struct_vec4u_x2 = self.allocId();
            try self.emitInst(&self.sec_types_globals, .type_struct, &.{
                self.ty_struct_vec4u_x2, self.ty_vec4u, self.ty_vec4u,
            });
        }
        return self.ty_struct_vec4u_x2;
    }

    fn getImage2dType(self: *Emitter) !u32 {
        return self.getImageTypeForKind(.sampled_image_2d, .float);
    }

    fn getImageTypeForKind(self: *Emitter, kind: ir.DescriptorKind, ret_type: ir.ResourceReturnType) !u32 {
        const ki = @intFromEnum(kind);
        const ri = @intFromEnum(ret_type);
        if (self.img_kind_types[ki][ri] == 0) {
            const id = self.allocId();
            const scalar_ty = switch (ret_type) {
                .uint => self.ty_u32,
                .sint => self.ty_i32,
                .float => self.ty_f32,
            };
            switch (kind) {
                .sampled_image_3d => try self.emitInst(&self.sec_types_globals, .type_image, &.{ id, scalar_ty, 2, 2, 0, 0, 1, 0 }),
                .sampled_image_cube => try self.emitInst(&self.sec_types_globals, .type_image, &.{ id, scalar_ty, 3, 2, 0, 0, 1, 0 }),
                .sampled_image_2d_array => try self.emitInst(&self.sec_types_globals, .type_image, &.{ id, scalar_ty, 1, 2, 1, 0, 1, 0 }),
                .sampled_image_cube_array => try self.emitInst(&self.sec_types_globals, .type_image, &.{ id, scalar_ty, 3, 2, 1, 0, 1, 0 }),
                .uniform_texel_buffer => try self.emitInst(&self.sec_types_globals, .type_image, &.{ id, scalar_ty, 5, 0, 0, 0, 1, 0 }),
                .storage_texel_buffer => try self.emitInst(&self.sec_types_globals, .type_image, &.{ id, scalar_ty, 5, 0, 0, 0, 2, 0 }),
                .storage_image_2d => try self.emitInst(&self.sec_types_globals, .type_image, &.{ id, scalar_ty, 1, 0, 0, 0, 2, 0 }),
                .storage_image_2d_array => try self.emitInst(&self.sec_types_globals, .type_image, &.{ id, scalar_ty, 1, 0, 1, 0, 2, 0 }),
                .storage_image_3d => try self.emitInst(&self.sec_types_globals, .type_image, &.{ id, scalar_ty, 2, 0, 0, 0, 2, 0 }),
                else => try self.emitInst(&self.sec_types_globals, .type_image, &.{ id, scalar_ty, 1, 2, 0, 0, 1, 0 }),
            }
            self.img_kind_types[ki][ri] = id;
            if (kind == .sampled_image_2d and ret_type == .float) self.ty_img_2d = id;
        }
        return self.img_kind_types[ki][ri];
    }

    fn getSamplerType(self: *Emitter) !u32 {
        if (self.ty_sampler == 0) {
            self.ty_sampler = self.allocId();
            try self.emitInst(&self.sec_types_globals, .type_sampler, &.{self.ty_sampler});
        }
        return self.ty_sampler;
    }

    fn getSampledImage2dType(self: *Emitter) !u32 {
        return self.getSampledImageTypeForKind(.sampled_image_2d, .float);
    }

    fn getSampledImageTypeForKind(self: *Emitter, kind: ir.DescriptorKind, ret_type: ir.ResourceReturnType) !u32 {
        const ki = @intFromEnum(kind);
        const ri = @intFromEnum(ret_type);
        if (self.sampled_img_kind_types[ki][ri] == 0) {
            const img = try self.getImageTypeForKind(kind, ret_type);
            const id = self.allocId();
            try self.emitInst(&self.sec_types_globals, .type_sampled_image, &.{ id, img });
            self.sampled_img_kind_types[ki][ri] = id;
            if (kind == .sampled_image_2d and ret_type == .float) self.ty_sampled_img_2d = id;
        }
        return self.sampled_img_kind_types[ki][ri];
    }

    fn mapIrType(self: *Emitter, ty: ir.Type) u32 {
        return switch (ty) {
            .scalar => |s| switch (s) {
                .void => self.ty_void,
                .bool => self.ty_bool,
                .f32 => self.ty_f32,
                .i32 => self.ty_i32,
                .u32 => self.ty_u32,
            },
            .vector => |v| switch (v.elem) {
                .bool => self.ty_vec4b,
                .f32 => switch (v.count) {
                    2 => self.ty_vec2f,
                    3 => self.ty_vec3f,
                    else => self.ty_vec4f,
                },
                .u32 => switch (v.count) {
                    2 => self.ty_vec2u,
                    3 => self.ty_vec3u,
                    else => self.ty_vec4u,
                },
                .i32 => switch (v.count) {
                    2 => self.ty_vec2i,
                    3 => self.ty_vec3i,
                    else => self.ty_vec4i,
                },
                else => self.ty_vec4f,
            },
        };
    }

    fn getPtrType(self: *Emitter, sc: StorageClass, pointee: u32) !u32 {
        const key = PtrKey{ .sc = sc, .pointee = pointee };
        if (self.ptr_types.get(key)) |existing| return existing;
        const id = self.allocId();
        try self.emitInst(&self.sec_types_globals, .type_pointer, &.{ id, @intFromEnum(sc), pointee });
        try self.ptr_types.put(self.allocator, key, id);
        return id;
    }

    fn getConstU32(self: *Emitter, val: u32) !u32 {
        if (self.const_u32_map.get(val)) |id| return id;
        const id = self.allocId();
        try self.emitInst(&self.sec_types_globals, .constant, &.{ self.ty_u32, id, val });
        try self.const_u32_map.put(self.allocator, val, id);
        return id;
    }

    fn getConstI32(self: *Emitter, val: i32) !u32 {
        const bits: u32 = @bitCast(val);
        if (self.const_i32_map.get(bits)) |id| return id;
        const id = self.allocId();
        try self.emitInst(&self.sec_types_globals, .constant, &.{ self.ty_i32, id, bits });
        try self.const_i32_map.put(self.allocator, bits, id);
        return id;
    }

    fn getConstF32(self: *Emitter, val: f32) !u32 {
        const bits: u32 = @bitCast(val);
        if (self.const_f32_map.get(bits)) |id| return id;
        const id = self.allocId();
        try self.emitInst(&self.sec_types_globals, .constant, &.{ self.ty_f32, id, bits });
        try self.const_f32_map.put(self.allocator, bits, id);
        return id;
    }

    fn getConstBool(self: *Emitter, val: bool) !u32 {
        if (val) {
            if (self.const_true_id == 0) {
                self.const_true_id = self.allocId();
                try self.emitInst(&self.sec_types_globals, .constant_true, &.{ self.ty_bool, self.const_true_id });
            }
            return self.const_true_id;
        } else {
            if (self.const_false_id == 0) {
                self.const_false_id = self.allocId();
                try self.emitInst(&self.sec_types_globals, .constant_false, &.{ self.ty_bool, self.const_false_id });
            }
            return self.const_false_id;
        }
    }

    fn getConstVec4f(self: *Emitter, vals: [4]f32) !u32 {
        const key = [4]u32{
            @bitCast(vals[0]),
            @bitCast(vals[1]),
            @bitCast(vals[2]),
            @bitCast(vals[3]),
        };
        if (self.const_vec4f_map.get(key)) |id| return id;
        const c0 = try self.getConstF32(vals[0]);
        const c1 = try self.getConstF32(vals[1]);
        const c2 = try self.getConstF32(vals[2]);
        const c3 = try self.getConstF32(vals[3]);
        const id = self.allocId();
        try self.emitInst(&self.sec_types_globals, .constant_composite, &.{ self.ty_vec4f, id, c0, c1, c2, c3 });
        try self.const_vec4f_map.put(self.allocator, key, id);
        return id;
    }

    fn getConstVec4u(self: *Emitter, vals: [4]u32) !u32 {
        if (self.const_vec4u_map.get(vals)) |id| return id;
        const c0 = try self.getConstU32(vals[0]);
        const c1 = try self.getConstU32(vals[1]);
        const c2 = try self.getConstU32(vals[2]);
        const c3 = try self.getConstU32(vals[3]);
        const id = self.allocId();
        try self.emitInst(&self.sec_types_globals, .constant_composite, &.{ self.ty_vec4u, id, c0, c1, c2, c3 });
        try self.const_vec4u_map.put(self.allocator, vals, id);
        return id;
    }

    fn getConstVec4i(self: *Emitter, vals: [4]i32) !u32 {
        const key = [4]u32{
            @bitCast(vals[0]),
            @bitCast(vals[1]),
            @bitCast(vals[2]),
            @bitCast(vals[3]),
        };
        if (self.const_vec4i_map.get(key)) |id| return id;
        const c0 = try self.getConstI32(vals[0]);
        const c1 = try self.getConstI32(vals[1]);
        const c2 = try self.getConstI32(vals[2]);
        const c3 = try self.getConstI32(vals[3]);
        const id = self.allocId();
        try self.emitInst(&self.sec_types_globals, .constant_composite, &.{ self.ty_vec4i, id, c0, c1, c2, c3 });
        try self.const_vec4i_map.put(self.allocator, key, id);
        return id;
    }

    fn getConstImageOffset(self: *Emitter, kind: ir.DescriptorKind, offset_opt: ?[3]i8) !?u32 {
        const off = offset_opt orelse return null;
        if (off[0] == 0 and off[1] == 0 and off[2] == 0) return null;
        return switch (kind) {
            .sampled_image_2d, .sampled_image_2d_array => blk: {
                const c0 = try self.getConstI32(off[0]);
                const c1 = try self.getConstI32(off[1]);
                const id = self.allocId();
                try self.emitInst(&self.sec_types_globals, .constant_composite, &.{ self.ty_vec2i, id, c0, c1 });
                break :blk id;
            },
            .sampled_image_3d => blk: {
                const c0 = try self.getConstI32(off[0]);
                const c1 = try self.getConstI32(off[1]);
                const c2 = try self.getConstI32(off[2]);
                const id = self.allocId();
                try self.emitInst(&self.sec_types_globals, .constant_composite, &.{ self.ty_vec3i, id, c0, c1, c2 });
                break :blk id;
            },
            // SPIR-V forbids ConstOffset on Cube, CubeArray, and Buffer images.
            else => null,
        };
    }

    fn loadSampledImageForKind(self: *Emitter, tex_var: u32, samp_var: u32, kind: ir.DescriptorKind, ret_type: ir.ResourceReturnType) !u32 {
        const img_ty = try self.getImageTypeForKind(kind, ret_type);
        const samp_ty = try self.getSamplerType();
        const si_ty = try self.getSampledImageTypeForKind(kind, ret_type);

        const img_val = self.allocId();
        try self.emitInst(&self.sec_func, .load, &.{ img_ty, img_val, tex_var });

        const samp_val = self.allocId();
        try self.emitInst(&self.sec_func, .load, &.{ samp_ty, samp_val, samp_var });

        const si_val = self.allocId();
        try self.emitInst(&self.sec_func, .sampled_image, &.{ si_ty, si_val, img_val, samp_val });
        return si_val;
    }

    fn emitCmpMask(self: *Emitter, cmp_op: SpvOp, lhs: u32, rhs: u32) !u32 {
        const cmp = self.allocId();
        try self.emitInst(&self.sec_func, cmp_op, &.{ self.ty_vec4b, cmp, lhs, rhs });
        const all_ones = try self.getConstVec4u(.{ 0xFFFF_FFFF, 0xFFFF_FFFF, 0xFFFF_FFFF, 0xFFFF_FFFF });
        const all_zeros = try self.getConstVec4u(.{ 0, 0, 0, 0 });
        const res = self.allocId();
        try self.emitInst(&self.sec_func, .select, &.{ self.ty_vec4u, res, cmp, all_ones, all_zeros });
        return res;
    }
};

pub const EmitOptions = struct {
    /// When true, fragment `discard` emits `OpDemoteToHelperInvocation` (Vulkan 1.3
    /// `shaderDemoteToHelperInvocation`). When false, falls back to core `OpKill`.
    supports_demote_to_helper_invocation: bool = true,
};

/// Returns true if a SPIR-V word stream declares `Capability DemoteToHelperInvocation`.
pub fn spirvUsesDemoteCapability(words: []const u32) bool {
    if (words.len < 5 or words[0] != SPIRV_MAGIC) return false;
    var i: usize = 5;
    while (i < words.len) {
        const w = words[i];
        const wc: usize = w >> 16;
        const op: u16 = @truncate(w);
        if (wc == 0 or i + wc > words.len) break;
        if (op == @intFromEnum(SpvOp.capability) and wc >= 2) {
            if (words[i + 1] == Capability.demote_to_helper_invocation) return true;
        } else if (op != @intFromEnum(SpvOp.capability)) {
            // Capabilities always appear at the start of the SPIR-V module.
            break;
        }
        i += wc;
    }
    return false;
}

/// Emits a spec-compliant SPIR-V 1.6 binary word stream from `ir_mod` using default options.
pub fn emitSpirv(allocator: std.mem.Allocator, ir_mod: *const ir.IrModule) ![]u32 {
    return emitSpirvWithOptions(allocator, ir_mod, .{});
}

/// Emits a spec-compliant SPIR-V 1.6 binary word stream from `ir_mod` honoring device capability options.
pub fn emitSpirvWithOptions(allocator: std.mem.Allocator, ir_mod: *const ir.IrModule, options: EmitOptions) ![]u32 {
    var em = Emitter{ .allocator = allocator };
    defer em.deinit();

    // 1. Capabilities (scan live instructions and bindings for optional capabilities)
    var needs_image_query = false;
    var needs_image_gather_extended = false;
    var needs_deriv_control = false;
    var needs_demote = false;
    var needs_cube_array = false;
    var needs_sampled_buffer = false;
    var needs_image_buffer = false;
    var needs_storage_read = false;
    var needs_storage_write = false;
    for (ir_mod.bindings.items) |b| {
        if (b.kind == .sampled_image_cube_array) needs_cube_array = true;
        if (b.kind == .uniform_texel_buffer) needs_sampled_buffer = true;
        if (b.kind == .storage_texel_buffer) needs_image_buffer = true;
    }
    for (ir_mod.blocks.items) |blk| {
        for (blk.insts.items) |vid| {
            switch (ir_mod.values.items[vid].op) {
                .resinfo_2d, .lod_query => needs_image_query = true,
                .ddx_coarse, .ddx_fine, .ddy_coarse, .ddy_fine => needs_deriv_control = true,
                .demote => needs_demote = true,
                .load_uav_typed => needs_storage_read = true,
                .store_uav_typed => needs_storage_write = true,
                .gather4 => |g| {
                    if (g.dyn_offset != null) needs_image_gather_extended = true;
                },
                .gather4_c => |g| {
                    if (g.dyn_offset != null) needs_image_gather_extended = true;
                },
                else => {},
            }
        }
    }
    var needs_geometry_cap = (ir_mod.stage == .geometry);
    var needs_sample_rate_shading = false;
    for (ir_mod.io_vars.items) |io| {
        if (io.builtin == .layer) {
            needs_geometry_cap = true;
        }
        if (ir_mod.stage == .fragment and io.direction == .input and
            (io.interp == .linear_sample or io.interp == .linear_noperspective_sample))
        {
            needs_sample_rate_shading = true;
        }
    }
    try em.emitInst(&em.sec_caps, .capability, &.{Capability.shader});
    if (needs_geometry_cap) {
        try em.emitInst(&em.sec_caps, .capability, &.{Capability.geometry});
    }
    if (needs_sample_rate_shading) {
        try em.emitInst(&em.sec_caps, .capability, &.{Capability.sample_rate_shading});
    }
    if (needs_sampled_buffer) {
        try em.emitInst(&em.sec_caps, .capability, &.{Capability.sampled_buffer});
    }
    if (needs_image_buffer) {
        try em.emitInst(&em.sec_caps, .capability, &.{Capability.image_buffer});
    }
    if (needs_cube_array) {
        try em.emitInst(&em.sec_caps, .capability, &.{Capability.sampled_cube_array});
    }
    if (needs_image_query) {
        try em.emitInst(&em.sec_caps, .capability, &.{Capability.image_query});
    }
    if (needs_image_gather_extended) {
        try em.emitInst(&em.sec_caps, .capability, &.{Capability.image_gather_extended});
    }
    if (needs_deriv_control) {
        try em.emitInst(&em.sec_caps, .capability, &.{Capability.derivative_control});
    }
    if (needs_storage_read) {
        try em.emitInst(&em.sec_caps, .capability, &.{Capability.storage_image_read_without_format});
    }
    if (needs_storage_write) {
        try em.emitInst(&em.sec_caps, .capability, &.{Capability.storage_image_write_without_format});
    }
    if (needs_demote and options.supports_demote_to_helper_invocation) {
        try em.emitInst(&em.sec_caps, .capability, &.{Capability.demote_to_helper_invocation});
    }

    // 2. Extended instruction imports
    em.glsl_ext_id = try em.emitExtInstImport("GLSL.std.450");

    // 3. Memory model
    try em.emitInst(&em.sec_mem, .memory_model, &.{ AddressingModel.logical, MemoryModel.glsl450 });

    // 4. Core types
    try em.initCoreTypes();

    // Entry point function ID
    const main_fn_id = em.allocId();
    try em.emitName(main_fn_id, "main");

    // Track all global OpVariables for SPIR-V 1.4/1.6 OpEntryPoint interface list.
    var interface_vars: std.ArrayList(u32) = .empty;
    defer interface_vars.deinit(allocator);

    // 5. Global I/O variables + decorations
    const io_var_ids = try allocator.alloc(u32, ir_mod.io_vars.items.len);
    defer allocator.free(io_var_ids);
    const io_is_gs_pos_block = try allocator.alloc(bool, ir_mod.io_vars.items.len);
    defer allocator.free(io_is_gs_pos_block);
    @memset(io_is_gs_pos_block, false);
    var has_frag_depth = false;

    for (ir_mod.io_vars.items, 0..) |io, idx| {
        const sc: StorageClass = if (io.direction == .input) .input else .output;
        const elem_ty = em.mapIrType(io.ty);
        const is_gs_arrayed_in = (ir_mod.stage == .geometry and io.direction == .input and
            io.builtin != .primitive_id and io.builtin != .gs_invocation_id);

        if (is_gs_arrayed_in) {
            const vtx_cnt_id = try em.getConstU32(@max(ir_mod.gs_input_vertices, 1));
            if (io.builtin == .position) {
                // Vulkan SPIR-V requires Geometry Shader input BuiltIn Position inside a Block struct array.
                const blk_ty = em.allocId();
                try em.emitInst(&em.sec_types_globals, .type_struct, &.{ blk_ty, elem_ty });
                try em.emitDecorate(blk_ty, Decoration.block, &.{});
                try em.emitMemberDecorate(blk_ty, 0, Decoration.built_in, &.{BuiltIn.position});
                const arr_ty = em.allocId();
                try em.emitInst(&em.sec_types_globals, .type_array, &.{ arr_ty, blk_ty, vtx_cnt_id });
                const ptr_ty = try em.getPtrType(.input, arr_ty);
                const var_id = em.allocId();
                try em.emitInst(&em.sec_types_globals, .variable, &.{ ptr_ty, var_id, @intFromEnum(StorageClass.input) });
                io_var_ids[idx] = var_id;
                io_is_gs_pos_block[idx] = true;
                try interface_vars.append(allocator, var_id);
                continue;
            }
            const arr_ty = em.allocId();
            try em.emitInst(&em.sec_types_globals, .type_array, &.{ arr_ty, elem_ty, vtx_cnt_id });
            const ptr_ty = try em.getPtrType(.input, arr_ty);
            const var_id = em.allocId();
            try em.emitInst(&em.sec_types_globals, .variable, &.{ ptr_ty, var_id, @intFromEnum(StorageClass.input) });
            io_var_ids[idx] = var_id;
            try interface_vars.append(allocator, var_id);
            try em.emitDecorate(var_id, Decoration.location, &.{io.location});
            continue;
        }

        const ptr_ty = try em.getPtrType(sc, elem_ty);
        const var_id = em.allocId();
        try em.emitInst(&em.sec_types_globals, .variable, &.{ ptr_ty, var_id, @intFromEnum(sc) });
        io_var_ids[idx] = var_id;
        try interface_vars.append(allocator, var_id);

        switch (io.builtin) {
            .position => {
                try em.emitDecorate(var_id, Decoration.built_in, &.{BuiltIn.position});
                // Mark vertex/geometry BuiltIn Position invariant so depth prepass and base pass
                // shaders produce bit-identical clip-space Z for D3D11_COMPARISON_EQUAL depth tests.
                if (io.direction == .output and (ir_mod.stage == .vertex or ir_mod.stage == .geometry)) {
                    try em.emitDecorate(var_id, Decoration.invariant, &.{});
                }
            },
            .frag_coord => try em.emitDecorate(var_id, Decoration.built_in, &.{BuiltIn.frag_coord}),
            .frag_depth => {
                try em.emitDecorate(var_id, Decoration.built_in, &.{BuiltIn.frag_depth});
                has_frag_depth = true;
            },
            .front_facing => try em.emitDecorate(var_id, Decoration.built_in, &.{BuiltIn.front_facing}),
            .vertex_id => try em.emitDecorate(var_id, Decoration.built_in, &.{BuiltIn.vertex_index}),
            .instance_id => try em.emitDecorate(var_id, Decoration.built_in, &.{BuiltIn.instance_index}),
            .global_invocation_id => try em.emitDecorate(var_id, Decoration.built_in, &.{BuiltIn.global_invocation_id}),
            .workgroup_id => try em.emitDecorate(var_id, Decoration.built_in, &.{BuiltIn.workgroup_id}),
            .local_invocation_id => try em.emitDecorate(var_id, Decoration.built_in, &.{BuiltIn.local_invocation_id}),
            .local_invocation_index => try em.emitDecorate(var_id, Decoration.built_in, &.{BuiltIn.local_invocation_index}),
            .layer => {
                try em.emitDecorate(var_id, Decoration.built_in, &.{BuiltIn.layer});
                if (ir_mod.stage == .fragment and io.direction == .input) {
                    try em.emitDecorate(var_id, Decoration.flat, &.{});
                }
            },
            .gs_invocation_id => try em.emitDecorate(var_id, Decoration.built_in, &.{BuiltIn.invocation_id}),
            .primitive_id => {
                if (ir_mod.stage == .geometry) {
                    try em.emitDecorate(var_id, Decoration.built_in, &.{BuiltIn.primitive_id});
                } else {
                    try em.emitDecorate(var_id, Decoration.location, &.{io.location});
                    if (ir_mod.stage == .fragment and io.direction == .input) {
                        try em.emitDecorate(var_id, Decoration.flat, &.{});
                    }
                }
            },
            .sample_mask, .frag_color, .none => {
                try em.emitDecorate(var_id, Decoration.location, &.{io.location});
                if (ir_mod.stage == .fragment and io.direction == .input) {
                    const is_int = switch (io.ty) {
                        .scalar => |s| s == .i32 or s == .u32,
                        .vector => |v| v.elem == .i32 or v.elem == .u32,
                    };
                    if (is_int or io.interp == .constant) {
                        try em.emitDecorate(var_id, Decoration.flat, &.{});
                    } else {
                        switch (io.interp) {
                            .linear_centroid => try em.emitDecorate(var_id, Decoration.centroid, &.{}),
                            .linear_noperspective => try em.emitDecorate(var_id, Decoration.no_perspective, &.{}),
                            .linear_noperspective_centroid => {
                                try em.emitDecorate(var_id, Decoration.no_perspective, &.{});
                                try em.emitDecorate(var_id, Decoration.centroid, &.{});
                            },
                            .linear_sample => try em.emitDecorate(var_id, Decoration.sample, &.{}),
                            .linear_noperspective_sample => {
                                try em.emitDecorate(var_id, Decoration.no_perspective, &.{});
                                try em.emitDecorate(var_id, Decoration.sample, &.{});
                            },
                            else => {},
                        }
                    }
                }
            },
        }
    }

    // 6. Descriptor bindings (DescriptorSet 0)
    const binding_res = try allocator.alloc(BindingResources, ir_mod.bindings.items.len);
    defer allocator.free(binding_res);

    for (ir_mod.bindings.items, 0..) |b, idx| {
        const var_id: u32 = switch (b.kind) {
            .uniform_buffer => blk: {
                const count: u32 = if (b.cbuffer_vec4_count > 0) b.cbuffer_vec4_count else 1;
                const len_const = try em.getConstU32(count);
                const arr_ty = em.allocId();
                try em.emitInst(&em.sec_types_globals, .type_array, &.{ arr_ty, em.ty_vec4f, len_const });
                try em.emitDecorate(arr_ty, Decoration.array_stride, &.{16});

                const struct_ty = em.allocId();
                try em.emitInst(&em.sec_types_globals, .type_struct, &.{ struct_ty, arr_ty });
                try em.emitDecorate(struct_ty, Decoration.block, &.{});
                try em.emitMemberDecorate(struct_ty, 0, Decoration.offset, &.{0});

                const ptr_ty = try em.getPtrType(.uniform, struct_ty);
                const v = em.allocId();
                try em.emitInst(&em.sec_types_globals, .variable, &.{ ptr_ty, v, @intFromEnum(StorageClass.uniform) });
                break :blk v;
            },
            .sampled_image_2d,
            .sampled_image_3d,
            .sampled_image_cube,
            .sampled_image_2d_array,
            .sampled_image_cube_array,
            .uniform_texel_buffer,
            .storage_texel_buffer,
            .storage_image_2d,
            .storage_image_2d_array,
            .storage_image_3d,
            => blk: {
                const img_ty = try em.getImageTypeForKind(b.kind, b.ret_type);
                const ptr_ty = try em.getPtrType(.uniform_constant, img_ty);
                const v = em.allocId();
                try em.emitInst(&em.sec_types_globals, .variable, &.{ ptr_ty, v, @intFromEnum(StorageClass.uniform_constant) });
                break :blk v;
            },
            .sampler => blk: {
                const samp_ty = try em.getSamplerType();
                const ptr_ty = try em.getPtrType(.uniform_constant, samp_ty);
                const v = em.allocId();
                try em.emitInst(&em.sec_types_globals, .variable, &.{ ptr_ty, v, @intFromEnum(StorageClass.uniform_constant) });
                break :blk v;
            },
            .storage_buffer_ro, .storage_buffer_rw, .uav_counter => blk: {
                const rta_ty = em.allocId();
                try em.emitInst(&em.sec_types_globals, .type_runtime_array, &.{ rta_ty, em.ty_u32 });
                try em.emitDecorate(rta_ty, Decoration.array_stride, &.{4});

                const struct_ty = em.allocId();
                try em.emitInst(&em.sec_types_globals, .type_struct, &.{ struct_ty, rta_ty });
                try em.emitDecorate(struct_ty, Decoration.block, &.{});
                try em.emitMemberDecorate(struct_ty, 0, Decoration.offset, &.{0});
                if (b.kind == .storage_buffer_ro) {
                    try em.emitMemberDecorate(struct_ty, 0, Decoration.non_writable, &.{});
                }

                const ptr_ty = try em.getPtrType(.storage_buffer, struct_ty);
                const v = em.allocId();
                try em.emitInst(&em.sec_types_globals, .variable, &.{ ptr_ty, v, @intFromEnum(StorageClass.storage_buffer) });
                break :blk v;
            },
        };

        try em.emitDecorate(var_id, Decoration.descriptor_set, &.{b.set});
        try em.emitDecorate(var_id, Decoration.binding, &.{b.binding});
        try interface_vars.append(allocator, var_id);

        binding_res[idx] = .{
            .var_id = var_id,
            .kind = b.kind,
            .stride_bytes = if (b.stride_bytes >= 4) b.stride_bytes else 4,
            .ret_type = b.ret_type,
        };
    }

    // 6b. Workgroup TGSM globals (g#)
    const tgsm_var_ids = try allocator.alloc(u32, ir_mod.tgsm_decls.items.len);
    defer allocator.free(tgsm_var_ids);
    for (ir_mod.tgsm_decls.items, 0..) |td, ti| {
        const len_const = try em.getConstU32(@max(td.word_count, 1));
        const arr_ty = em.allocId();
        try em.emitInst(&em.sec_types_globals, .type_array, &.{ arr_ty, em.ty_u32, len_const });
        const ptr_ty = try em.getPtrType(.workgroup, arr_ty);
        const v = em.allocId();
        try em.emitInst(&em.sec_types_globals, .variable, &.{ ptr_ty, v, @intFromEnum(StorageClass.workgroup) });
        tgsm_var_ids[ti] = v;
        try interface_vars.append(allocator, v);
    }

    // 7. EntryPoint + ExecutionModes
    const exec_model: u32 = switch (ir_mod.stage) {
        .vertex => ExecutionModel.vertex,
        .geometry => ExecutionModel.geometry,
        .fragment => ExecutionModel.fragment,
        .compute => ExecutionModel.gl_compute,
    };
    try em.emitEntryPoint(exec_model, main_fn_id, "main", interface_vars.items);

    switch (ir_mod.stage) {
        .geometry => {
            const in_mode: u32 = switch (ir_mod.gs_input_primitive) {
                1 => ExecutionMode.input_points,
                2 => ExecutionMode.input_lines,
                6 => ExecutionMode.input_lines_adjacency,
                7 => ExecutionMode.input_triangles_adjacency,
                else => ExecutionMode.triangles,
            };
            const out_mode: u32 = switch (ir_mod.gs_output_topology) {
                1 => ExecutionMode.output_points,
                3 => ExecutionMode.output_line_strip,
                else => ExecutionMode.output_triangle_strip,
            };
            try em.emitInst(&em.sec_modes, .execution_mode, &.{ main_fn_id, in_mode });
            try em.emitInst(&em.sec_modes, .execution_mode, &.{ main_fn_id, ExecutionMode.invocations, @max(ir_mod.gs_invocations, 1) });
            try em.emitInst(&em.sec_modes, .execution_mode, &.{ main_fn_id, out_mode });
            try em.emitInst(&em.sec_modes, .execution_mode, &.{ main_fn_id, ExecutionMode.output_vertices, @max(ir_mod.gs_max_output_vertices, 1) });
        },
        .fragment => {
            try em.emitInst(&em.sec_modes, .execution_mode, &.{ main_fn_id, ExecutionMode.origin_upper_left });
            if (has_frag_depth) {
                try em.emitInst(&em.sec_modes, .execution_mode, &.{ main_fn_id, ExecutionMode.depth_replacing });
            }
        },
        .compute => {
            try em.emitInst(&em.sec_modes, .execution_mode, &.{
                main_fn_id,
                ExecutionMode.local_size,
                @max(ir_mod.workgroup_size[0], 1),
                @max(ir_mod.workgroup_size[1], 1),
                @max(ir_mod.workgroup_size[2], 1),
            });
        },
        .vertex => {},
    }

    // 8. Function body emission
    const block_labels = try allocator.alloc(u32, ir_mod.blocks.items.len);
    defer allocator.free(block_labels);
    for (block_labels) |*lbl| lbl.* = em.allocId();

    const val_ids = try allocator.alloc(u32, ir_mod.values.items.len);
    defer allocator.free(val_ids);
    @memset(val_ids, 0);

    const temp_var_ids = try allocator.alloc(u32, if (ir_mod.uses_temp_slots) ir_mod.temp_count else 0);
    defer allocator.free(temp_var_ids);

    // Prepare ICB constant array type/initializer (emitted as Function variable in entry block).
    var icb_var_id: u32 = 0;
    var icb_ptr_ty: u32 = 0;
    var icb_const_id: u32 = 0;
    if (ir_mod.icb_data.len > 0) {
        if (ir_mod.icb_data.len > 16380) return error.OutOfMemory;
        const icb_len = try em.getConstU32(@intCast(ir_mod.icb_data.len));
        const icb_arr_ty = em.allocId();
        try em.emitInst(&em.sec_types_globals, .type_array, &.{ icb_arr_ty, em.ty_vec4u, icb_len });
        icb_ptr_ty = try em.getPtrType(.function, icb_arr_ty);

        const elems = try allocator.alloc(u32, 2 + ir_mod.icb_data.len);
        defer allocator.free(elems);
        icb_const_id = em.allocId();
        elems[0] = icb_arr_ty;
        elems[1] = icb_const_id;
        for (ir_mod.icb_data, 0..) |entry, i| {
            elems[2 + i] = try em.getConstVec4u(entry);
        }
        try em.emitInst(&em.sec_types_globals, .constant_composite, elems);
    }

    // Prepare indexable temp arrays (`x#[N]`).
    const idx_temp_var_ids = try allocator.alloc(u32, ir_mod.indexable_temps.items.len);
    defer allocator.free(idx_temp_var_ids);
    const idx_temp_ptr_tys = try allocator.alloc(u32, ir_mod.indexable_temps.items.len);
    defer allocator.free(idx_temp_ptr_tys);
    const idx_temp_null_ids = try allocator.alloc(u32, ir_mod.indexable_temps.items.len);
    defer allocator.free(idx_temp_null_ids);
    for (ir_mod.indexable_temps.items, 0..) |it, i| {
        const cnt_c = try em.getConstU32(@max(it.count, 1));
        const arr_ty = em.allocId();
        try em.emitInst(&em.sec_types_globals, .type_array, &.{ arr_ty, em.ty_vec4f, cnt_c });
        idx_temp_ptr_tys[i] = try em.getPtrType(.function, arr_ty);
        idx_temp_null_ids[i] = em.allocId();
        try em.emitInst(&em.sec_types_globals, .constant_null, &.{ arr_ty, idx_temp_null_ids[i] });
    }

    try em.emitInst(&em.sec_func, .function, &.{ em.ty_void, main_fn_id, 0, em.ty_fn_void });

    // Compute Reverse Post-Order (RPO) over CFG + structured merge edges starting from
    // entry block 0. SPIR-V 2.16.1 requires every dominating block to appear before all
    // blocks it dominates; visiting merge/continue targets before body successors ensures
    // loop continue/merge and selection merge blocks always follow their structured bodies.
    var rpo_order: std.ArrayList(usize) = .empty;
    defer rpo_order.deinit(allocator);
    {
        const n_blocks = ir_mod.blocks.items.len;
        const visited = try allocator.alloc(bool, n_blocks);
        defer allocator.free(visited);
        @memset(visited, false);

        const Frame = struct { blk: usize, stage: usize };
        var stack: std.ArrayList(Frame) = .empty;
        defer stack.deinit(allocator);

        if (n_blocks > 0) {
            visited[0] = true;
            try stack.append(allocator, .{ .blk = 0, .stage = 0 });
        }

        while (stack.items.len > 0) {
            const top = &stack.items[stack.items.len - 1];
            const b = &ir_mod.blocks.items[top.blk];
            var next_succ: ?usize = null;
            const max_stage: usize = 4 + switch (b.terminator) {
                .switch_branch => |sb| sb.cases.len,
                else => 0,
            };

            while (top.stage < max_stage and next_succ == null) {
                const st = top.stage;
                top.stage += 1;
                switch (st) {
                    0 => switch (b.merge) {
                        .selection => |s| next_succ = s.merge_block,
                        .loop => |l| next_succ = l.merge_block,
                        .none => {},
                    },
                    1 => switch (b.merge) {
                        .loop => |l| next_succ = l.continue_block,
                        else => {},
                    },
                    2 => switch (b.terminator) {
                        .branch => |t| next_succ = t,
                        .cond_branch => |cb| next_succ = cb.false_block,
                        .switch_branch => |sb| next_succ = sb.default_block,
                        .ret, .none => {},
                    },
                    3 => switch (b.terminator) {
                        .cond_branch => |cb| next_succ = cb.true_block,
                        else => {},
                    },
                    else => {
                        const case_idx = st - 4;
                        switch (b.terminator) {
                            .switch_branch => |sb| {
                                if (case_idx < sb.cases.len) next_succ = sb.cases[case_idx].target;
                            },
                            else => {},
                        }
                    },
                }
                if (next_succ) |ns| {
                    if (ns >= n_blocks or visited[ns]) next_succ = null;
                }
            }

            if (next_succ) |ns| {
                visited[ns] = true;
                try stack.append(allocator, .{ .blk = ns, .stage = 0 });
            } else {
                const done_blk = stack.pop().?.blk;
                try rpo_order.append(allocator, done_blk);
            }
        }
        std.mem.reverse(usize, rpo_order.items);
    }

    for (rpo_order.items) |b_idx| {
        const blk = ir_mod.blocks.items[b_idx];
        var terminated_by_kill = false;
        try em.emitInst(&em.sec_func, .label, &.{block_labels[b_idx]});

        // SPIR-V rule: all Function storage class OpVariables MUST appear first in entry block.
        if (b_idx == 0) {
            if (temp_var_ids.len > 0) {
                const ptr_fn_v4 = try em.getPtrType(.function, em.ty_vec4f);
                const zero_v4 = try em.getConstVec4f(.{ 0.0, 0.0, 0.0, 0.0 });
                for (temp_var_ids) |*tv| {
                    tv.* = em.allocId();
                    try em.emitInst(&em.sec_func, .variable, &.{
                        ptr_fn_v4, tv.*, @intFromEnum(StorageClass.function), zero_v4,
                    });
                }
            }
            if (ir_mod.icb_data.len > 0) {
                icb_var_id = em.allocId();
                try em.emitInst(&em.sec_func, .variable, &.{
                    icb_ptr_ty, icb_var_id, @intFromEnum(StorageClass.function), icb_const_id,
                });
            }
            for (idx_temp_var_ids, 0..) |*iv, i| {
                iv.* = em.allocId();
                try em.emitInst(&em.sec_func, .variable, &.{
                    idx_temp_ptr_tys[i], iv.*, @intFromEnum(StorageClass.function), idx_temp_null_ids[i],
                });
            }
        }

        for (blk.insts.items) |vid| {
            const inst = ir_mod.values.items[vid];
            switch (inst.op) {
                .dead => {},
                .const_f32 => |v| val_ids[vid] = try em.getConstF32(v),
                .const_u32 => |v| val_ids[vid] = try em.getConstU32(v),
                .const_i32 => |v| val_ids[vid] = try em.getConstI32(v),
                .const_bool => |v| val_ids[vid] = try em.getConstBool(v),
                .const_vec4f => |v| val_ids[vid] = try em.getConstVec4f(v),
                .const_vec4u => |v| val_ids[vid] = try em.getConstVec4u(v),
                .const_vec4i => |v| val_ids[vid] = try em.getConstVec4i(v),

                .load_input => |li| {
                    const res_ty = em.mapIrType(inst.ty);
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .load, &.{ res_ty, res, io_var_ids[li.io_index] });
                    val_ids[vid] = res;
                },
                .load_gs_input => |lgi| {
                    const res_ty = em.mapIrType(inst.ty);
                    const ptr_ty = try em.getPtrType(.input, res_ty);
                    const ptr_id = em.allocId();
                    if (io_is_gs_pos_block[lgi.io_index]) {
                        const c0 = try em.getConstU32(0);
                        try em.emitInst(&em.sec_func, .access_chain, &.{ ptr_ty, ptr_id, io_var_ids[lgi.io_index], val_ids[lgi.vertex_index], c0 });
                    } else {
                        try em.emitInst(&em.sec_func, .access_chain, &.{ ptr_ty, ptr_id, io_var_ids[lgi.io_index], val_ids[lgi.vertex_index] });
                    }
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .load, &.{ res_ty, res, ptr_id });
                    val_ids[vid] = res;
                },
                .emit_vertex => {
                    try em.emitInst(&em.sec_func, .emit_vertex, &.{});
                },
                .end_primitive => {
                    try em.emitInst(&em.sec_func, .end_primitive, &.{});
                },
                .store_output => |so| {
                    const io_ty = ir_mod.io_vars.items[so.io_index].ty;
                    const val_ty = ir_mod.values.items[so.value].ty;
                    var store_id = val_ids[so.value];
                    if (!io_ty.eql(val_ty)) {
                        const target_spv_ty = em.mapIrType(io_ty);
                        const cast_id = em.allocId();
                        try em.emitInst(&em.sec_func, .bitcast, &.{ target_spv_ty, cast_id, store_id });
                        store_id = cast_id;
                    }
                    try em.emitInst(&em.sec_func, .store, &.{ io_var_ids[so.io_index], store_id });
                },
                .load_temp => |lt| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .load, &.{ em.ty_vec4f, res, temp_var_ids[lt.temp_reg] });
                    val_ids[vid] = res;
                },
                .store_temp => |st| {
                    try em.emitInst(&em.sec_func, .store, &.{ temp_var_ids[st.temp_reg], val_ids[st.value] });
                },
                .load_cbuffer => |lc| {
                    const c0 = try em.getConstU32(0);
                    const c_idx = try em.getConstU32(lc.vec4_index);
                    const ptr_ty = try em.getPtrType(.uniform, em.ty_vec4f);
                    const ptr = em.allocId();
                    try em.emitInst(&em.sec_func, .access_chain, &.{
                        ptr_ty, ptr, binding_res[lc.binding_index].var_id, c0, c_idx,
                    });
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .load, &.{ em.ty_vec4f, res, ptr });
                    val_ids[vid] = res;
                },
                .load_cbuffer_dynamic => |lc| {
                    const c0 = try em.getConstU32(0);
                    const ptr_ty = try em.getPtrType(.uniform, em.ty_vec4f);
                    const ptr = em.allocId();
                    try em.emitInst(&em.sec_func, .access_chain, &.{
                        ptr_ty, ptr, binding_res[lc.binding_index].var_id, c0, val_ids[lc.vec4_index],
                    });
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .load, &.{ em.ty_vec4f, res, ptr });
                    val_ids[vid] = res;
                },
                .load_icb => |li| {
                    if (icb_var_id == 0) {
                        val_ids[vid] = try em.getConstVec4f(.{ 0.0, 0.0, 0.0, 0.0 });
                    } else {
                        const ptr_ty = try em.getPtrType(.function, em.ty_vec4u);
                        const ptr = em.allocId();
                        try em.emitInst(&em.sec_func, .access_chain, &.{
                            ptr_ty, ptr, icb_var_id, val_ids[li.index],
                        });
                        const raw_u = em.allocId();
                        try em.emitInst(&em.sec_func, .load, &.{ em.ty_vec4u, raw_u, ptr });
                        const res = em.allocId();
                        try em.emitInst(&em.sec_func, .bitcast, &.{ em.ty_vec4f, res, raw_u });
                        val_ids[vid] = res;
                    }
                },
                .load_indexable_temp => |lt| {
                    const ptr_ty = try em.getPtrType(.function, em.ty_vec4f);
                    const ptr = em.allocId();
                    try em.emitInst(&em.sec_func, .access_chain, &.{
                        ptr_ty, ptr, idx_temp_var_ids[lt.array_index], val_ids[lt.elem_index],
                    });
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .load, &.{ em.ty_vec4f, res, ptr });
                    val_ids[vid] = res;
                },
                .store_indexable_temp => |st| {
                    const ptr_ty = try em.getPtrType(.function, em.ty_vec4f);
                    const ptr = em.allocId();
                    try em.emitInst(&em.sec_func, .access_chain, &.{
                        ptr_ty, ptr, idx_temp_var_ids[st.array_index], val_ids[st.elem_index],
                    });
                    try em.emitInst(&em.sec_func, .store, &.{ ptr, val_ids[st.value] });
                },
                .bool_to_vec4f_mask => |bv| {
                    const ones = try em.getConstU32(0xFFFF_FFFF);
                    const zeros = try em.getConstU32(0);
                    const sel_u = em.allocId();
                    try em.emitInst(&em.sec_func, .select, &.{ em.ty_u32, sel_u, val_ids[bv], ones, zeros });
                    const as_f = em.allocId();
                    try em.emitInst(&em.sec_func, .bitcast, &.{ em.ty_f32, as_f, sel_u });
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .composite_construct, &.{ em.ty_vec4f, res, as_f, as_f, as_f, as_f });
                    val_ids[vid] = res;
                },
                .sample_2d => |s| {
                    const br = binding_res[s.texture_binding];
                    const si_val = try em.loadSampledImageForKind(
                        br.var_id,
                        binding_res[s.sampler_binding].var_id,
                        br.kind,
                        br.ret_type,
                    );
                    const off_id = try em.getConstImageOffset(br.kind, s.const_offset);
                    const res = em.allocId();
                    if (ir_mod.stage == .fragment) {
                        if (off_id) |oid| {
                            try em.emitInst(&em.sec_func, .image_sample_implicit_lod, &.{
                                em.ty_vec4f, res, si_val, val_ids[s.coord], ImageOperands.const_offset, oid,
                            });
                        } else {
                            try em.emitInst(&em.sec_func, .image_sample_implicit_lod, &.{
                                em.ty_vec4f, res, si_val, val_ids[s.coord],
                            });
                        }
                    } else {
                        const lod0 = try em.getConstF32(0.0);
                        if (off_id) |oid| {
                            try em.emitInst(&em.sec_func, .image_sample_explicit_lod, &.{
                                em.ty_vec4f, res, si_val, val_ids[s.coord], ImageOperands.lod | ImageOperands.const_offset, lod0, oid,
                            });
                        } else {
                            try em.emitInst(&em.sec_func, .image_sample_explicit_lod, &.{
                                em.ty_vec4f, res, si_val, val_ids[s.coord], ImageOperands.lod, lod0,
                            });
                        }
                    }
                    val_ids[vid] = res;
                },
                .sample_2d_lod => |s| {
                    const br = binding_res[s.texture_binding];
                    const si_val = try em.loadSampledImageForKind(
                        br.var_id,
                        binding_res[s.sampler_binding].var_id,
                        br.kind,
                        br.ret_type,
                    );
                    const off_id = try em.getConstImageOffset(br.kind, s.const_offset);
                    const res = em.allocId();
                    if (off_id) |oid| {
                        try em.emitInst(&em.sec_func, .image_sample_explicit_lod, &.{
                            em.ty_vec4f, res, si_val, val_ids[s.coord], ImageOperands.lod | ImageOperands.const_offset, val_ids[s.lod], oid,
                        });
                    } else {
                        try em.emitInst(&em.sec_func, .image_sample_explicit_lod, &.{
                            em.ty_vec4f, res, si_val, val_ids[s.coord], ImageOperands.lod, val_ids[s.lod],
                        });
                    }
                    val_ids[vid] = res;
                },
                .sample_2d_bias => |s| {
                    const br = binding_res[s.texture_binding];
                    const si_val = try em.loadSampledImageForKind(
                        br.var_id,
                        binding_res[s.sampler_binding].var_id,
                        br.kind,
                        br.ret_type,
                    );
                    const off_id = try em.getConstImageOffset(br.kind, s.const_offset);
                    const res = em.allocId();
                    if (ir_mod.stage == .fragment) {
                        if (off_id) |oid| {
                            try em.emitInst(&em.sec_func, .image_sample_implicit_lod, &.{
                                em.ty_vec4f, res, si_val, val_ids[s.coord], ImageOperands.bias | ImageOperands.const_offset, val_ids[s.bias], oid,
                            });
                        } else {
                            try em.emitInst(&em.sec_func, .image_sample_implicit_lod, &.{
                                em.ty_vec4f, res, si_val, val_ids[s.coord], ImageOperands.bias, val_ids[s.bias],
                            });
                        }
                    } else {
                        if (off_id) |oid| {
                            try em.emitInst(&em.sec_func, .image_sample_explicit_lod, &.{
                                em.ty_vec4f, res, si_val, val_ids[s.coord], ImageOperands.lod | ImageOperands.const_offset, val_ids[s.bias], oid,
                            });
                        } else {
                            try em.emitInst(&em.sec_func, .image_sample_explicit_lod, &.{
                                em.ty_vec4f, res, si_val, val_ids[s.coord], ImageOperands.lod, val_ids[s.bias],
                            });
                        }
                    }
                    val_ids[vid] = res;
                },
                .sample_2d_grad => |s| {
                    const br = binding_res[s.texture_binding];
                    const si_val = try em.loadSampledImageForKind(
                        br.var_id,
                        binding_res[s.sampler_binding].var_id,
                        br.kind,
                        br.ret_type,
                    );
                    const off_id = try em.getConstImageOffset(br.kind, s.const_offset);
                    const res = em.allocId();
                    if (off_id) |oid| {
                        try em.emitInst(&em.sec_func, .image_sample_explicit_lod, &.{
                            em.ty_vec4f, res, si_val, val_ids[s.coord], ImageOperands.grad | ImageOperands.const_offset, val_ids[s.ddx], val_ids[s.ddy], oid,
                        });
                    } else {
                        try em.emitInst(&em.sec_func, .image_sample_explicit_lod, &.{
                            em.ty_vec4f, res, si_val, val_ids[s.coord], ImageOperands.grad, val_ids[s.ddx], val_ids[s.ddy],
                        });
                    }
                    val_ids[vid] = res;
                },
                .sample_2d_dref => |s| {
                    const br = binding_res[s.texture_binding];
                    const si_val = try em.loadSampledImageForKind(
                        br.var_id,
                        binding_res[s.sampler_binding].var_id,
                        br.kind,
                        br.ret_type,
                    );
                    const off_id = try em.getConstImageOffset(br.kind, s.const_offset);
                    const res = em.allocId();
                    if (ir_mod.stage == .fragment) {
                        if (off_id) |oid| {
                            try em.emitInst(&em.sec_func, .image_sample_dref_implicit_lod, &.{
                                em.ty_f32, res, si_val, val_ids[s.coord], val_ids[s.dref], ImageOperands.const_offset, oid,
                            });
                        } else {
                            try em.emitInst(&em.sec_func, .image_sample_dref_implicit_lod, &.{
                                em.ty_f32, res, si_val, val_ids[s.coord], val_ids[s.dref],
                            });
                        }
                    } else {
                        const lod0 = try em.getConstF32(0.0);
                        if (off_id) |oid| {
                            try em.emitInst(&em.sec_func, .image_sample_dref_explicit_lod, &.{
                                em.ty_f32, res, si_val, val_ids[s.coord], val_ids[s.dref], ImageOperands.lod | ImageOperands.const_offset, lod0, oid,
                            });
                        } else {
                            try em.emitInst(&em.sec_func, .image_sample_dref_explicit_lod, &.{
                                em.ty_f32, res, si_val, val_ids[s.coord], val_ids[s.dref], ImageOperands.lod, lod0,
                            });
                        }
                    }
                    val_ids[vid] = res;
                },
                .sample_2d_dref_lz => |s| {
                    const br = binding_res[s.texture_binding];
                    const si_val = try em.loadSampledImageForKind(
                        br.var_id,
                        binding_res[s.sampler_binding].var_id,
                        br.kind,
                        br.ret_type,
                    );
                    const off_id = try em.getConstImageOffset(br.kind, s.const_offset);
                    const lod0 = try em.getConstF32(0.0);
                    const res = em.allocId();
                    if (off_id) |oid| {
                        try em.emitInst(&em.sec_func, .image_sample_dref_explicit_lod, &.{
                            em.ty_f32, res, si_val, val_ids[s.coord], val_ids[s.dref], ImageOperands.lod | ImageOperands.const_offset, lod0, oid,
                        });
                    } else {
                        try em.emitInst(&em.sec_func, .image_sample_dref_explicit_lod, &.{
                            em.ty_f32, res, si_val, val_ids[s.coord], val_ids[s.dref], ImageOperands.lod, lod0,
                        });
                    }
                    val_ids[vid] = res;
                },
                .texel_fetch_2d => |f| {
                    const br = binding_res[f.texture_binding];
                    const img_ty = try em.getImageTypeForKind(br.kind, br.ret_type);
                    const img_val = em.allocId();
                    try em.emitInst(&em.sec_func, .load, &.{ img_ty, img_val, br.var_id });

                    const raw_ty = switch (br.ret_type) {
                        .uint => em.ty_vec4u,
                        .sint => em.ty_vec4i,
                        .float => em.ty_vec4f,
                    };
                    const off_id = try em.getConstImageOffset(br.kind, f.const_offset);
                    const raw_res = em.allocId();
                    if (br.kind == .uniform_texel_buffer) {
                        try em.emitInst(&em.sec_func, .image_fetch, &.{
                            raw_ty, raw_res, img_val, val_ids[f.coord],
                        });
                    } else if (off_id) |oid| {
                        try em.emitInst(&em.sec_func, .image_fetch, &.{
                            raw_ty, raw_res, img_val, val_ids[f.coord], ImageOperands.lod | ImageOperands.const_offset, val_ids[f.lod], oid,
                        });
                    } else {
                        try em.emitInst(&em.sec_func, .image_fetch, &.{
                            raw_ty, raw_res, img_val, val_ids[f.coord], ImageOperands.lod, val_ids[f.lod],
                        });
                    }
                    if (br.ret_type != .float) {
                        const cast_res = em.allocId();
                        try em.emitInst(&em.sec_func, .bitcast, &.{ em.ty_vec4f, cast_res, raw_res });
                        val_ids[vid] = cast_res;
                    } else {
                        val_ids[vid] = raw_res;
                    }
                },
                .resinfo_2d => |ri| {
                    const br = binding_res[ri.texture_binding];
                    const img_ty = try em.getImageTypeForKind(br.kind, br.ret_type);
                    const img_val = em.allocId();
                    try em.emitInst(&em.sec_func, .load, &.{ img_ty, img_val, br.var_id });

                    var w_u: u32 = 0;
                    var h_u: u32 = 0;
                    var d_u: u32 = 0;
                    var levels: u32 = 0;
                    if (br.kind == .uniform_texel_buffer or br.kind == .storage_texel_buffer) {
                        w_u = em.allocId();
                        try em.emitInst(&em.sec_func, .image_query_size, &.{ em.ty_u32, w_u, img_val });
                        h_u = try em.getConstU32(0);
                        d_u = try em.getConstU32(0);
                        levels = try em.getConstU32(0);
                    } else if (br.kind == .storage_image_2d or br.kind == .storage_image_2d_array or br.kind == .storage_image_3d) {
                        const is_3c = (br.kind == .storage_image_2d_array or br.kind == .storage_image_3d);
                        const size_u = em.allocId();
                        try em.emitInst(&em.sec_func, .image_query_size, &.{
                            if (is_3c) em.ty_vec3u else em.ty_vec2u, size_u, img_val,
                        });
                        levels = try em.getConstU32(1);
                        w_u = em.allocId();
                        try em.emitInst(&em.sec_func, .composite_extract, &.{ em.ty_u32, w_u, size_u, 0 });
                        h_u = em.allocId();
                        try em.emitInst(&em.sec_func, .composite_extract, &.{ em.ty_u32, h_u, size_u, 1 });
                        d_u = if (is_3c) blk_du: {
                            const du = em.allocId();
                            try em.emitInst(&em.sec_func, .composite_extract, &.{ em.ty_u32, du, size_u, 2 });
                            break :blk_du du;
                        } else try em.getConstU32(0);
                    } else {
                        const size_u = switch (br.kind) {
                            .sampled_image_3d, .sampled_image_2d_array, .sampled_image_cube_array => blk_s3: {
                                const s3 = em.allocId();
                                try em.emitInst(&em.sec_func, .image_query_size_lod, &.{
                                    em.ty_vec3u, s3, img_val, val_ids[ri.mip_level],
                                });
                                break :blk_s3 s3;
                            },
                            else => blk_s2: {
                                const s2 = em.allocId();
                                try em.emitInst(&em.sec_func, .image_query_size_lod, &.{
                                    em.ty_vec2u, s2, img_val, val_ids[ri.mip_level],
                                });
                                break :blk_s2 s2;
                            },
                        };
                        levels = em.allocId();
                        try em.emitInst(&em.sec_func, .image_query_levels, &.{ em.ty_u32, levels, img_val });

                        w_u = em.allocId();
                        try em.emitInst(&em.sec_func, .composite_extract, &.{ em.ty_u32, w_u, size_u, 0 });
                        h_u = em.allocId();
                        try em.emitInst(&em.sec_func, .composite_extract, &.{ em.ty_u32, h_u, size_u, 1 });
                        d_u = if (br.kind == .sampled_image_3d or br.kind == .sampled_image_2d_array or br.kind == .sampled_image_cube_array) blk_du: {
                            const du = em.allocId();
                            try em.emitInst(&em.sec_func, .composite_extract, &.{ em.ty_u32, du, size_u, 2 });
                            break :blk_du du;
                        } else try em.getConstU32(0);
                    }

                    const res = em.allocId();
                    switch (ri.return_type) {
                        .uint => {
                            const w_f = em.allocId();
                            try em.emitInst(&em.sec_func, .bitcast, &.{ em.ty_f32, w_f, w_u });
                            const h_f = em.allocId();
                            try em.emitInst(&em.sec_func, .bitcast, &.{ em.ty_f32, h_f, h_u });
                            const z_f = em.allocId();
                            try em.emitInst(&em.sec_func, .bitcast, &.{ em.ty_f32, z_f, d_u });
                            const l_f = em.allocId();
                            try em.emitInst(&em.sec_func, .bitcast, &.{ em.ty_f32, l_f, levels });
                            try em.emitInst(&em.sec_func, .composite_construct, &.{
                                em.ty_vec4f, res, w_f, h_f, z_f, l_f,
                            });
                        },
                        .rcp_float => {
                            const one = try em.getConstF32(1.0);
                            const wf = em.allocId();
                            try em.emitInst(&em.sec_func, .convert_u_to_f, &.{ em.ty_f32, wf, w_u });
                            const hf = em.allocId();
                            try em.emitInst(&em.sec_func, .convert_u_to_f, &.{ em.ty_f32, hf, h_u });
                            const lf = em.allocId();
                            try em.emitInst(&em.sec_func, .convert_u_to_f, &.{ em.ty_f32, lf, levels });
                            const rw = em.allocId();
                            try em.emitInst(&em.sec_func, .f_div, &.{ em.ty_f32, rw, one, wf });
                            const rh = em.allocId();
                            try em.emitInst(&em.sec_func, .f_div, &.{ em.ty_f32, rh, one, hf });
                            const z_f = if (br.kind == .sampled_image_3d or br.kind == .storage_image_3d) blk_rd: {
                                const df = em.allocId();
                                try em.emitInst(&em.sec_func, .convert_u_to_f, &.{ em.ty_f32, df, d_u });
                                const rd = em.allocId();
                                try em.emitInst(&em.sec_func, .f_div, &.{ em.ty_f32, rd, one, df });
                                break :blk_rd rd;
                            } else if (br.kind == .sampled_image_2d_array or br.kind == .sampled_image_cube_array or br.kind == .storage_image_2d_array) blk_arr: {
                                const df = em.allocId();
                                try em.emitInst(&em.sec_func, .convert_u_to_f, &.{ em.ty_f32, df, d_u });
                                break :blk_arr df;
                            } else try em.getConstF32(0.0);
                            try em.emitInst(&em.sec_func, .composite_construct, &.{
                                em.ty_vec4f, res, rw, rh, z_f, lf,
                            });
                        },
                        else => {
                            const wf = em.allocId();
                            try em.emitInst(&em.sec_func, .convert_u_to_f, &.{ em.ty_f32, wf, w_u });
                            const hf = em.allocId();
                            try em.emitInst(&em.sec_func, .convert_u_to_f, &.{ em.ty_f32, hf, h_u });
                            const df = em.allocId();
                            try em.emitInst(&em.sec_func, .convert_u_to_f, &.{ em.ty_f32, df, d_u });
                            const lf = em.allocId();
                            try em.emitInst(&em.sec_func, .convert_u_to_f, &.{ em.ty_f32, lf, levels });
                            try em.emitInst(&em.sec_func, .composite_construct, &.{
                                em.ty_vec4f, res, wf, hf, df, lf,
                            });
                        },
                    }
                    val_ids[vid] = res;
                },
                .gather4 => |g| {
                    const br = binding_res[g.texture_binding];
                    const si_val = try em.loadSampledImageForKind(br.var_id, binding_res[g.sampler_binding].var_id, br.kind, br.ret_type);
                    const comp_c = try em.getConstU32(g.component);
                    const raw_ty = switch (br.ret_type) {
                        .uint => em.ty_vec4u,
                        .sint => em.ty_vec4i,
                        .float => em.ty_vec4f,
                    };
                    const is_2d_gather = (br.kind == .sampled_image_2d or br.kind == .sampled_image_2d_array);
                    const raw_res = em.allocId();
                    if (is_2d_gather and g.dyn_offset != null) {
                        try em.emitInst(&em.sec_func, .image_gather, &.{
                            raw_ty, raw_res, si_val, val_ids[g.coord], comp_c, ImageOperands.offset, val_ids[g.dyn_offset.?],
                        });
                    } else if (is_2d_gather) {
                        if (try em.getConstImageOffset(br.kind, g.const_offset)) |oid| {
                            try em.emitInst(&em.sec_func, .image_gather, &.{
                                raw_ty, raw_res, si_val, val_ids[g.coord], comp_c, ImageOperands.const_offset, oid,
                            });
                        } else {
                            try em.emitInst(&em.sec_func, .image_gather, &.{
                                raw_ty, raw_res, si_val, val_ids[g.coord], comp_c,
                            });
                        }
                    } else {
                        try em.emitInst(&em.sec_func, .image_gather, &.{
                            raw_ty, raw_res, si_val, val_ids[g.coord], comp_c,
                        });
                    }
                    if (br.ret_type != .float) {
                        const cast_res = em.allocId();
                        try em.emitInst(&em.sec_func, .bitcast, &.{ em.ty_vec4f, cast_res, raw_res });
                        val_ids[vid] = cast_res;
                    } else {
                        val_ids[vid] = raw_res;
                    }
                },
                .gather4_c => |g| {
                    const br = binding_res[g.texture_binding];
                    const si_val = try em.loadSampledImageForKind(br.var_id, binding_res[g.sampler_binding].var_id, br.kind, br.ret_type);
                    const is_2d_gather = (br.kind == .sampled_image_2d or br.kind == .sampled_image_2d_array);
                    const res = em.allocId();
                    if (is_2d_gather and g.dyn_offset != null) {
                        try em.emitInst(&em.sec_func, .image_dref_gather, &.{
                            em.ty_vec4f, res, si_val, val_ids[g.coord], val_ids[g.dref], ImageOperands.offset, val_ids[g.dyn_offset.?],
                        });
                    } else if (is_2d_gather) {
                        if (try em.getConstImageOffset(br.kind, g.const_offset)) |oid| {
                            try em.emitInst(&em.sec_func, .image_dref_gather, &.{
                                em.ty_vec4f, res, si_val, val_ids[g.coord], val_ids[g.dref], ImageOperands.const_offset, oid,
                            });
                        } else {
                            try em.emitInst(&em.sec_func, .image_dref_gather, &.{
                                em.ty_vec4f, res, si_val, val_ids[g.coord], val_ids[g.dref],
                            });
                        }
                    } else {
                        try em.emitInst(&em.sec_func, .image_dref_gather, &.{
                            em.ty_vec4f, res, si_val, val_ids[g.coord], val_ids[g.dref],
                        });
                    }
                    val_ids[vid] = res;
                },
                .lod_query => |lq| {
                    const br = binding_res[lq.texture_binding];
                    const si_val = try em.loadSampledImageForKind(br.var_id, binding_res[lq.sampler_binding].var_id, br.kind, br.ret_type);
                    const l2 = em.allocId();
                    try em.emitInst(&em.sec_func, .image_query_lod, &.{
                        em.ty_vec2f, l2, si_val, val_ids[lq.coord],
                    });
                    const l0 = em.allocId();
                    try em.emitInst(&em.sec_func, .composite_extract, &.{ em.ty_f32, l0, l2, 0 });
                    const l1 = em.allocId();
                    try em.emitInst(&em.sec_func, .composite_extract, &.{ em.ty_f32, l1, l2, 1 });
                    const zf = try em.getConstF32(0.0);
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .composite_construct, &.{ em.ty_vec4f, res, l0, l1, zf, zf });
                    val_ids[vid] = res;
                },
                .load_uav_typed => |lu| {
                    const br = binding_res[lu.binding_index];
                    const img_ty = try em.getImageTypeForKind(br.kind, br.ret_type);
                    const img_val = em.allocId();
                    try em.emitInst(&em.sec_func, .load, &.{ img_ty, img_val, br.var_id });
                    const raw_ty = switch (br.ret_type) {
                        .uint => em.ty_vec4u,
                        .sint => em.ty_vec4i,
                        .float => em.ty_vec4f,
                    };
                    const raw_res = em.allocId();
                    try em.emitInst(&em.sec_func, .image_read, &.{ raw_ty, raw_res, img_val, val_ids[lu.coord] });
                    if (br.ret_type != .float) {
                        const cast_res = em.allocId();
                        try em.emitInst(&em.sec_func, .bitcast, &.{ em.ty_vec4f, cast_res, raw_res });
                        val_ids[vid] = cast_res;
                    } else {
                        val_ids[vid] = raw_res;
                    }
                },
                .store_uav_typed => |su| {
                    const br = binding_res[su.binding_index];
                    const img_ty = try em.getImageTypeForKind(br.kind, br.ret_type);
                    const img_val = em.allocId();
                    try em.emitInst(&em.sec_func, .load, &.{ img_ty, img_val, br.var_id });
                    var store_val = val_ids[su.value];
                    if (br.ret_type != .float) {
                        const cast_ty = if (br.ret_type == .uint) em.ty_vec4u else em.ty_vec4i;
                        const cast_val = em.allocId();
                        try em.emitInst(&em.sec_func, .bitcast, &.{ cast_ty, cast_val, store_val });
                        store_val = cast_val;
                    }
                    try em.emitInst(&em.sec_func, .image_write, &.{ img_val, val_ids[su.coord], store_val });
                },
                .load_tgsm_raw => |lr| {
                    const tg_var = tgsm_var_ids[lr.tgsm_index];
                    const c_shift2 = try em.getConstU32(2);
                    const ptr_wg_u32 = try em.getPtrType(.workgroup, em.ty_u32);
                    const base_word = em.allocId();
                    try em.emitInst(&em.sec_func, .shift_right_logical, &.{ em.ty_u32, base_word, val_ids[lr.byte_offset], c_shift2 });
                    var lanes: [4]u32 = undefined;
                    for (0..4) |lane_i| {
                        const lane: u32 = @intCast(lane_i);
                        const word_idx = if (lane == 0) base_word else blk_idx: {
                            const c_lane = try em.getConstU32(lane);
                            const id = em.allocId();
                            try em.emitInst(&em.sec_func, .i_add, &.{ em.ty_u32, id, base_word, c_lane });
                            break :blk_idx id;
                        };
                        const ptr = em.allocId();
                        try em.emitInst(&em.sec_func, .access_chain, &.{ ptr_wg_u32, ptr, tg_var, word_idx });
                        const u_val = em.allocId();
                        try em.emitInst(&em.sec_func, .load, &.{ em.ty_u32, u_val, ptr });
                        const f_val = em.allocId();
                        try em.emitInst(&em.sec_func, .bitcast, &.{ em.ty_f32, f_val, u_val });
                        lanes[lane_i] = f_val;
                    }
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .composite_construct, &.{ em.ty_vec4f, res, lanes[0], lanes[1], lanes[2], lanes[3] });
                    val_ids[vid] = res;
                },
                .store_tgsm_raw => |sr| {
                    const tg_var = tgsm_var_ids[sr.tgsm_index];
                    const c_shift2 = try em.getConstU32(2);
                    const ptr_wg_u32 = try em.getPtrType(.workgroup, em.ty_u32);
                    const base_word = em.allocId();
                    try em.emitInst(&em.sec_func, .shift_right_logical, &.{ em.ty_u32, base_word, val_ids[sr.byte_offset], c_shift2 });
                    var out_offset: u32 = 0;
                    for (0..4) |lane_i| {
                        const lane: u32 = @intCast(lane_i);
                        if ((sr.write_mask & (@as(u4, 1) << @intCast(lane))) == 0) continue;
                        const word_idx = if (out_offset == 0) base_word else blk_idx: {
                            const c_off = try em.getConstU32(out_offset);
                            const id = em.allocId();
                            try em.emitInst(&em.sec_func, .i_add, &.{ em.ty_u32, id, base_word, c_off });
                            break :blk_idx id;
                        };
                        const f_val = em.allocId();
                        try em.emitInst(&em.sec_func, .composite_extract, &.{ em.ty_f32, f_val, val_ids[sr.value], lane });
                        const u_val = em.allocId();
                        try em.emitInst(&em.sec_func, .bitcast, &.{ em.ty_u32, u_val, f_val });
                        const ptr = em.allocId();
                        try em.emitInst(&em.sec_func, .access_chain, &.{ ptr_wg_u32, ptr, tg_var, word_idx });
                        try em.emitInst(&em.sec_func, .store, &.{ ptr, u_val });
                        out_offset += 1;
                    }
                },
                .load_tgsm_structured => |ls| {
                    const tg_var = tgsm_var_ids[ls.tgsm_index];
                    const stride_words = @max(ir_mod.tgsm_decls.items[ls.tgsm_index].stride_bytes / 4, 1);
                    const c_shift2 = try em.getConstU32(2);
                    const c_stride = try em.getConstU32(stride_words);
                    const ptr_wg_u32 = try em.getPtrType(.workgroup, em.ty_u32);
                    const base_elem = em.allocId();
                    try em.emitInst(&em.sec_func, .i_mul, &.{ em.ty_u32, base_elem, val_ids[ls.elem_index], c_stride });
                    const word_off = em.allocId();
                    try em.emitInst(&em.sec_func, .shift_right_logical, &.{ em.ty_u32, word_off, val_ids[ls.byte_offset], c_shift2 });
                    const base_word = em.allocId();
                    try em.emitInst(&em.sec_func, .i_add, &.{ em.ty_u32, base_word, base_elem, word_off });
                    var lanes: [4]u32 = undefined;
                    const zf = try em.getConstF32(0.0);
                    for (0..4) |lane_i| {
                        const lane: u32 = @intCast(lane_i);
                        if (lane >= stride_words) {
                            lanes[lane_i] = zf;
                            continue;
                        }
                        const word_idx = if (lane == 0) base_word else blk_idx: {
                            const c_lane = try em.getConstU32(lane);
                            const id = em.allocId();
                            try em.emitInst(&em.sec_func, .i_add, &.{ em.ty_u32, id, base_word, c_lane });
                            break :blk_idx id;
                        };
                        const ptr = em.allocId();
                        try em.emitInst(&em.sec_func, .access_chain, &.{ ptr_wg_u32, ptr, tg_var, word_idx });
                        const u_val = em.allocId();
                        try em.emitInst(&em.sec_func, .load, &.{ em.ty_u32, u_val, ptr });
                        const f_val = em.allocId();
                        try em.emitInst(&em.sec_func, .bitcast, &.{ em.ty_f32, f_val, u_val });
                        lanes[lane_i] = f_val;
                    }
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .composite_construct, &.{ em.ty_vec4f, res, lanes[0], lanes[1], lanes[2], lanes[3] });
                    val_ids[vid] = res;
                },
                .store_tgsm_structured => |ss| {
                    const tg_var = tgsm_var_ids[ss.tgsm_index];
                    const stride_words = @max(ir_mod.tgsm_decls.items[ss.tgsm_index].stride_bytes / 4, 1);
                    const c_shift2 = try em.getConstU32(2);
                    const c_stride = try em.getConstU32(stride_words);
                    const ptr_wg_u32 = try em.getPtrType(.workgroup, em.ty_u32);
                    const base_elem = em.allocId();
                    try em.emitInst(&em.sec_func, .i_mul, &.{ em.ty_u32, base_elem, val_ids[ss.elem_index], c_stride });
                    const word_off = em.allocId();
                    try em.emitInst(&em.sec_func, .shift_right_logical, &.{ em.ty_u32, word_off, val_ids[ss.byte_offset], c_shift2 });
                    const base_word = em.allocId();
                    try em.emitInst(&em.sec_func, .i_add, &.{ em.ty_u32, base_word, base_elem, word_off });
                    var out_offset: u32 = 0;
                    for (0..4) |lane_i| {
                        const lane: u32 = @intCast(lane_i);
                        if ((ss.write_mask & (@as(u4, 1) << @intCast(lane))) == 0) continue;
                        const word_idx = if (out_offset == 0) base_word else blk_idx: {
                            const c_off = try em.getConstU32(out_offset);
                            const id = em.allocId();
                            try em.emitInst(&em.sec_func, .i_add, &.{ em.ty_u32, id, base_word, c_off });
                            break :blk_idx id;
                        };
                        const f_val = em.allocId();
                        try em.emitInst(&em.sec_func, .composite_extract, &.{ em.ty_f32, f_val, val_ids[ss.value], lane });
                        const u_val = em.allocId();
                        try em.emitInst(&em.sec_func, .bitcast, &.{ em.ty_u32, u_val, f_val });
                        const ptr = em.allocId();
                        try em.emitInst(&em.sec_func, .access_chain, &.{ ptr_wg_u32, ptr, tg_var, word_idx });
                        try em.emitInst(&em.sec_func, .store, &.{ ptr, u_val });
                        out_offset += 1;
                    }
                },
                .sync_barrier => |flags| {
                    const exec_scope = try em.getConstU32(2); // Workgroup
                    const mem_scope = try em.getConstU32(if ((flags & 8) != 0) 1 else 2); // Device or Workgroup
                    var sem_bits: u32 = 0x8; // AcquireRelease
                    if ((flags & 2) != 0) sem_bits |= 0x100; // WorkgroupMemory
                    if ((flags & 12) != 0) sem_bits |= 0x40 | 0x800; // UniformMemory | ImageMemory
                    if (sem_bits == 0x8) sem_bits |= 0x100;
                    const sem_c = try em.getConstU32(sem_bits);
                    if ((flags & 1) != 0) {
                        try em.emitInst(&em.sec_func, .control_barrier, &.{ exec_scope, mem_scope, sem_c });
                    } else {
                        try em.emitInst(&em.sec_func, .memory_barrier, &.{ mem_scope, sem_c });
                    }
                },
                .uav_counter_op => |uc| {
                    const br = binding_res[uc.counter_binding];
                    const c0 = try em.getConstU32(0);
                    const ptr_ssbo_u32 = try em.getPtrType(.storage_buffer, em.ty_u32);
                    const ptr = em.allocId();
                    try em.emitInst(&em.sec_func, .access_chain, &.{ ptr_ssbo_u32, ptr, br.var_id, c0, c0 });
                    const scope_dev = try em.getConstU32(1);
                    const sem0 = try em.getConstU32(0);
                    if (uc.is_consume) {
                        const neg1 = try em.getConstU32(0xFFFF_FFFF);
                        const c1 = try em.getConstU32(1);
                        const old_u = em.allocId();
                        try em.emitInst(&em.sec_func, .atomic_i_add, &.{ em.ty_u32, old_u, ptr, scope_dev, sem0, neg1 });
                        const new_u = em.allocId();
                        try em.emitInst(&em.sec_func, .i_sub, &.{ em.ty_u32, new_u, old_u, c1 });
                        val_ids[vid] = new_u;
                    } else {
                        const c1 = try em.getConstU32(1);
                        const old_u = em.allocId();
                        try em.emitInst(&em.sec_func, .atomic_i_add, &.{ em.ty_u32, old_u, ptr, scope_dev, sem0, c1 });
                        val_ids[vid] = old_u;
                    }
                },
                .atomic_uav => |au| {
                    const br = binding_res[au.binding_index];
                    const stride_words = @max(br.stride_bytes / 4, 1);
                    const c0 = try em.getConstU32(0);
                    const c_shift2 = try em.getConstU32(2);
                    const ptr_ssbo_u32 = try em.getPtrType(.storage_buffer, em.ty_u32);
                    const word_idx = blk_w: {
                        if (au.is_structured and stride_words == 1) break :blk_w val_ids[au.elem_index];
                        const off_w = em.allocId();
                        try em.emitInst(&em.sec_func, .shift_right_logical, &.{ em.ty_u32, off_w, val_ids[au.byte_offset], c_shift2 });
                        if (!au.is_structured) break :blk_w off_w;
                        const c_st = try em.getConstU32(stride_words);
                        const e_w = em.allocId();
                        try em.emitInst(&em.sec_func, .i_mul, &.{ em.ty_u32, e_w, val_ids[au.elem_index], c_st });
                        const w = em.allocId();
                        try em.emitInst(&em.sec_func, .i_add, &.{ em.ty_u32, w, e_w, off_w });
                        break :blk_w w;
                    };
                    const ptr = em.allocId();
                    try em.emitInst(&em.sec_func, .access_chain, &.{ ptr_ssbo_u32, ptr, br.var_id, c0, word_idx });
                    const scope_dev = try em.getConstU32(1);
                    const sem0 = try em.getConstU32(0);
                    const res = em.allocId();
                    switch (au.op) {
                        .bit_and => try em.emitInst(&em.sec_func, .atomic_and, &.{ em.ty_u32, res, ptr, scope_dev, sem0, val_ids[au.src0] }),
                        .bit_or => try em.emitInst(&em.sec_func, .atomic_or, &.{ em.ty_u32, res, ptr, scope_dev, sem0, val_ids[au.src0] }),
                        .bit_xor => try em.emitInst(&em.sec_func, .atomic_xor, &.{ em.ty_u32, res, ptr, scope_dev, sem0, val_ids[au.src0] }),
                        .xchg => try em.emitInst(&em.sec_func, .atomic_exchange, &.{ em.ty_u32, res, ptr, scope_dev, sem0, val_ids[au.src0] }),
                        .cmp_xchg => try em.emitInst(&em.sec_func, .atomic_compare_exchange, &.{ em.ty_u32, res, ptr, scope_dev, sem0, sem0, val_ids[au.src1], val_ids[au.src0] }),
                        .imin => try em.emitInst(&em.sec_func, .atomic_s_min, &.{ em.ty_u32, res, ptr, scope_dev, sem0, val_ids[au.src0] }),
                        .imax => try em.emitInst(&em.sec_func, .atomic_s_max, &.{ em.ty_u32, res, ptr, scope_dev, sem0, val_ids[au.src0] }),
                        .umin => try em.emitInst(&em.sec_func, .atomic_u_min, &.{ em.ty_u32, res, ptr, scope_dev, sem0, val_ids[au.src0] }),
                        .umax => try em.emitInst(&em.sec_func, .atomic_u_max, &.{ em.ty_u32, res, ptr, scope_dev, sem0, val_ids[au.src0] }),
                        .iadd => try em.emitInst(&em.sec_func, .atomic_i_add, &.{ em.ty_u32, res, ptr, scope_dev, sem0, val_ids[au.src0] }),
                    }
                    if (au.returns_old) val_ids[vid] = res;
                },
                .atomic_tgsm => |at| {
                    const tg_var = tgsm_var_ids[at.tgsm_index];
                    const stride_words = @max(ir_mod.tgsm_decls.items[at.tgsm_index].stride_bytes / 4, 1);
                    const c_shift2 = try em.getConstU32(2);
                    const ptr_wg_u32 = try em.getPtrType(.workgroup, em.ty_u32);
                    const word_idx = blk_w: {
                        if (at.is_structured and stride_words == 1) break :blk_w val_ids[at.elem_index];
                        const off_w = em.allocId();
                        try em.emitInst(&em.sec_func, .shift_right_logical, &.{ em.ty_u32, off_w, val_ids[at.byte_offset], c_shift2 });
                        if (!at.is_structured) break :blk_w off_w;
                        const c_st = try em.getConstU32(stride_words);
                        const e_w = em.allocId();
                        try em.emitInst(&em.sec_func, .i_mul, &.{ em.ty_u32, e_w, val_ids[at.elem_index], c_st });
                        const w = em.allocId();
                        try em.emitInst(&em.sec_func, .i_add, &.{ em.ty_u32, w, e_w, off_w });
                        break :blk_w w;
                    };
                    const ptr = em.allocId();
                    try em.emitInst(&em.sec_func, .access_chain, &.{ ptr_wg_u32, ptr, tg_var, word_idx });
                    const scope_wg = try em.getConstU32(2);
                    const sem0 = try em.getConstU32(0);
                    const res = em.allocId();
                    switch (at.op) {
                        .bit_and => try em.emitInst(&em.sec_func, .atomic_and, &.{ em.ty_u32, res, ptr, scope_wg, sem0, val_ids[at.src0] }),
                        .bit_or => try em.emitInst(&em.sec_func, .atomic_or, &.{ em.ty_u32, res, ptr, scope_wg, sem0, val_ids[at.src0] }),
                        .bit_xor => try em.emitInst(&em.sec_func, .atomic_xor, &.{ em.ty_u32, res, ptr, scope_wg, sem0, val_ids[at.src0] }),
                        .xchg => try em.emitInst(&em.sec_func, .atomic_exchange, &.{ em.ty_u32, res, ptr, scope_wg, sem0, val_ids[at.src0] }),
                        .cmp_xchg => try em.emitInst(&em.sec_func, .atomic_compare_exchange, &.{ em.ty_u32, res, ptr, scope_wg, sem0, sem0, val_ids[at.src1], val_ids[at.src0] }),
                        .imin => try em.emitInst(&em.sec_func, .atomic_s_min, &.{ em.ty_u32, res, ptr, scope_wg, sem0, val_ids[at.src0] }),
                        .imax => try em.emitInst(&em.sec_func, .atomic_s_max, &.{ em.ty_u32, res, ptr, scope_wg, sem0, val_ids[at.src0] }),
                        .umin => try em.emitInst(&em.sec_func, .atomic_u_min, &.{ em.ty_u32, res, ptr, scope_wg, sem0, val_ids[at.src0] }),
                        .umax => try em.emitInst(&em.sec_func, .atomic_u_max, &.{ em.ty_u32, res, ptr, scope_wg, sem0, val_ids[at.src0] }),
                        .iadd => try em.emitInst(&em.sec_func, .atomic_i_add, &.{ em.ty_u32, res, ptr, scope_wg, sem0, val_ids[at.src0] }),
                    }
                    if (at.returns_old) val_ids[vid] = res;
                },
                .load_structured => |ls| {
                    const br = binding_res[ls.binding_index];
                    const stride_words = @max(br.stride_bytes / 4, 1);
                    const c0 = try em.getConstU32(0);
                    const c_shift2 = try em.getConstU32(2);
                    const c_stride = try em.getConstU32(stride_words);
                    const ptr_ssbo_u32 = try em.getPtrType(.storage_buffer, em.ty_u32);

                    const base_elem = em.allocId();
                    try em.emitInst(&em.sec_func, .i_mul, &.{ em.ty_u32, base_elem, val_ids[ls.elem_index], c_stride });

                    const word_off = em.allocId();
                    try em.emitInst(&em.sec_func, .shift_right_logical, &.{ em.ty_u32, word_off, val_ids[ls.byte_offset], c_shift2 });

                    const base_word = em.allocId();
                    try em.emitInst(&em.sec_func, .i_add, &.{ em.ty_u32, base_word, base_elem, word_off });

                    var lanes: [4]u32 = undefined;
                    var lane: u32 = 0;
                    const zf = try em.getConstF32(0.0);
                    while (lane < 4) : (lane += 1) {
                        if (lane >= stride_words) {
                            lanes[lane] = zf;
                            continue;
                        }
                        const word_idx = if (lane == 0) base_word else blk_idx: {
                            const c_lane = try em.getConstU32(lane);
                            const id = em.allocId();
                            try em.emitInst(&em.sec_func, .i_add, &.{ em.ty_u32, id, base_word, c_lane });
                            break :blk_idx id;
                        };
                        const ptr = em.allocId();
                        try em.emitInst(&em.sec_func, .access_chain, &.{ ptr_ssbo_u32, ptr, br.var_id, c0, word_idx });
                        const u_val = em.allocId();
                        try em.emitInst(&em.sec_func, .load, &.{ em.ty_u32, u_val, ptr });
                        const f_val = em.allocId();
                        try em.emitInst(&em.sec_func, .bitcast, &.{ em.ty_f32, f_val, u_val });
                        lanes[lane] = f_val;
                    }

                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .composite_construct, &.{
                        em.ty_vec4f, res, lanes[0], lanes[1], lanes[2], lanes[3],
                    });
                    val_ids[vid] = res;
                },
                .store_structured => |ss| {
                    const br = binding_res[ss.binding_index];
                    const stride_words = @max(br.stride_bytes / 4, 1);
                    const c0 = try em.getConstU32(0);
                    const c_shift2 = try em.getConstU32(2);
                    const c_stride = try em.getConstU32(stride_words);
                    const ptr_ssbo_u32 = try em.getPtrType(.storage_buffer, em.ty_u32);

                    const base_elem = em.allocId();
                    try em.emitInst(&em.sec_func, .i_mul, &.{ em.ty_u32, base_elem, val_ids[ss.elem_index], c_stride });

                    const word_off = em.allocId();
                    try em.emitInst(&em.sec_func, .shift_right_logical, &.{ em.ty_u32, word_off, val_ids[ss.byte_offset], c_shift2 });

                    const base_word = em.allocId();
                    try em.emitInst(&em.sec_func, .i_add, &.{ em.ty_u32, base_word, base_elem, word_off });

                    var lane: u32 = 0;
                    var out_offset: u32 = 0;
                    while (lane < 4) : (lane += 1) {
                        if ((ss.write_mask & (@as(u4, 1) << @intCast(lane))) == 0) continue;
                        const word_idx = if (out_offset == 0) base_word else blk_idx: {
                            const c_off = try em.getConstU32(out_offset);
                            const id = em.allocId();
                            try em.emitInst(&em.sec_func, .i_add, &.{ em.ty_u32, id, base_word, c_off });
                            break :blk_idx id;
                        };
                        const f_val = em.allocId();
                        try em.emitInst(&em.sec_func, .composite_extract, &.{ em.ty_f32, f_val, val_ids[ss.value], lane });
                        const u_val = em.allocId();
                        try em.emitInst(&em.sec_func, .bitcast, &.{ em.ty_u32, u_val, f_val });
                        const ptr = em.allocId();
                        try em.emitInst(&em.sec_func, .access_chain, &.{ ptr_ssbo_u32, ptr, br.var_id, c0, word_idx });
                        try em.emitInst(&em.sec_func, .store, &.{ ptr, u_val });
                        out_offset += 1;
                    }
                },
                .load_raw => |lr| {
                    const br = binding_res[lr.binding_index];
                    const c0 = try em.getConstU32(0);
                    const c_shift2 = try em.getConstU32(2);
                    const ptr_ssbo_u32 = try em.getPtrType(.storage_buffer, em.ty_u32);

                    const base_word = em.allocId();
                    try em.emitInst(&em.sec_func, .shift_right_logical, &.{ em.ty_u32, base_word, val_ids[lr.byte_offset], c_shift2 });

                    var lanes: [4]u32 = undefined;
                    var lane: u32 = 0;
                    while (lane < 4) : (lane += 1) {
                        const word_idx = if (lane == 0) base_word else blk_idx: {
                            const c_lane = try em.getConstU32(lane);
                            const id = em.allocId();
                            try em.emitInst(&em.sec_func, .i_add, &.{ em.ty_u32, id, base_word, c_lane });
                            break :blk_idx id;
                        };
                        const ptr = em.allocId();
                        try em.emitInst(&em.sec_func, .access_chain, &.{ ptr_ssbo_u32, ptr, br.var_id, c0, word_idx });
                        const u_val = em.allocId();
                        try em.emitInst(&em.sec_func, .load, &.{ em.ty_u32, u_val, ptr });
                        const f_val = em.allocId();
                        try em.emitInst(&em.sec_func, .bitcast, &.{ em.ty_f32, f_val, u_val });
                        lanes[lane] = f_val;
                    }

                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .composite_construct, &.{
                        em.ty_vec4f, res, lanes[0], lanes[1], lanes[2], lanes[3],
                    });
                    val_ids[vid] = res;
                },
                .store_raw => |sr| {
                    const br = binding_res[sr.binding_index];
                    const c0 = try em.getConstU32(0);
                    const c_shift2 = try em.getConstU32(2);
                    const ptr_ssbo_u32 = try em.getPtrType(.storage_buffer, em.ty_u32);

                    const base_word = em.allocId();
                    try em.emitInst(&em.sec_func, .shift_right_logical, &.{ em.ty_u32, base_word, val_ids[sr.byte_offset], c_shift2 });

                    var lane: u32 = 0;
                    var out_offset: u32 = 0;
                    while (lane < 4) : (lane += 1) {
                        if ((sr.write_mask & (@as(u4, 1) << @intCast(lane))) == 0) continue;
                        const word_idx = if (out_offset == 0) base_word else blk_idx: {
                            const c_off = try em.getConstU32(out_offset);
                            const id = em.allocId();
                            try em.emitInst(&em.sec_func, .i_add, &.{ em.ty_u32, id, base_word, c_off });
                            break :blk_idx id;
                        };
                        const f_val = em.allocId();
                        try em.emitInst(&em.sec_func, .composite_extract, &.{ em.ty_f32, f_val, val_ids[sr.value], lane });
                        const u_val = em.allocId();
                        try em.emitInst(&em.sec_func, .bitcast, &.{ em.ty_u32, u_val, f_val });
                        const ptr = em.allocId();
                        try em.emitInst(&em.sec_func, .access_chain, &.{ ptr_ssbo_u32, ptr, br.var_id, c0, word_idx });
                        try em.emitInst(&em.sec_func, .store, &.{ ptr, u_val });
                        out_offset += 1;
                    }
                },
                .demote => {
                    if (options.supports_demote_to_helper_invocation) {
                        try em.emitInst(&em.sec_func, .demote_to_helper_invocation, &.{});
                    } else {
                        // If the GPU doesn't advertise shaderDemoteToHelperInvocation, fall back to OpKill instead of emitting illegal SPIR-V and praying a rogue raccoon inside the shader compiler forgives our sins.
                        try em.emitInst(&em.sec_func, .kill, &.{});
                        terminated_by_kill = true;
                        break;
                    }
                },
                .ddx => |v| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .dpdx, &.{ em.ty_vec4f, res, val_ids[v] });
                    val_ids[vid] = res;
                },
                .ddx_coarse => |v| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .dpdx_coarse, &.{ em.ty_vec4f, res, val_ids[v] });
                    val_ids[vid] = res;
                },
                .ddx_fine => |v| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .dpdx_fine, &.{ em.ty_vec4f, res, val_ids[v] });
                    val_ids[vid] = res;
                },
                .ddy => |v| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .dpdy, &.{ em.ty_vec4f, res, val_ids[v] });
                    val_ids[vid] = res;
                },
                .ddy_coarse => |v| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .dpdy_coarse, &.{ em.ty_vec4f, res, val_ids[v] });
                    val_ids[vid] = res;
                },
                .ddy_fine => |v| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .dpdy_fine, &.{ em.ty_vec4f, res, val_ids[v] });
                    val_ids[vid] = res;
                },
                .swizzle => |sw| {
                    const src = val_ids[sw.src];
                    const res_ty = em.mapIrType(inst.ty);
                    const res = em.allocId();
                    switch (sw.out_count) {
                        2 => try em.emitInst(&em.sec_func, .vector_shuffle, &.{
                            res_ty, res, src, src, sw.swizzle[0], sw.swizzle[1],
                        }),
                        3 => try em.emitInst(&em.sec_func, .vector_shuffle, &.{
                            res_ty, res, src, src, sw.swizzle[0], sw.swizzle[1], sw.swizzle[2],
                        }),
                        else => try em.emitInst(&em.sec_func, .vector_shuffle, &.{
                            res_ty, res, src, src, sw.swizzle[0], sw.swizzle[1], sw.swizzle[2], sw.swizzle[3],
                        }),
                    }
                    val_ids[vid] = res;
                },
                .write_mask_merge => |m| {
                    const dst = val_ids[m.dst];
                    const src = val_ids[m.src];
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .vector_shuffle, &.{
                        em.ty_vec4f,
                        res,
                        dst,
                        src,
                        if ((m.mask & 1) != 0) @as(u32, 4) else 0,
                        if ((m.mask & 2) != 0) @as(u32, 5) else 1,
                        if ((m.mask & 4) != 0) @as(u32, 6) else 2,
                        if ((m.mask & 8) != 0) @as(u32, 7) else 3,
                    });
                    val_ids[vid] = res;
                },
                .extract => |e| {
                    const res_ty = em.mapIrType(inst.ty);
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .composite_extract, &.{ res_ty, res, val_ids[e.src], e.index });
                    val_ids[vid] = res;
                },
                .splat_f32_to_vec4 => |v| {
                    const s = val_ids[v];
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .composite_construct, &.{ em.ty_vec4f, res, s, s, s, s });
                    val_ids[vid] = res;
                },
                .vec3u_to_vec4f_bits => |v| {
                    const tid = val_ids[v];
                    var f_lanes: [3]u32 = undefined;
                    var i: u32 = 0;
                    while (i < 3) : (i += 1) {
                        const u_lane = em.allocId();
                        try em.emitInst(&em.sec_func, .composite_extract, &.{ em.ty_u32, u_lane, tid, i });
                        const f_lane = em.allocId();
                        try em.emitInst(&em.sec_func, .bitcast, &.{ em.ty_f32, f_lane, u_lane });
                        f_lanes[i] = f_lane;
                    }
                    const zero = try em.getConstF32(0.0);
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .composite_construct, &.{
                        em.ty_vec4f, res, f_lanes[0], f_lanes[1], f_lanes[2], zero,
                    });
                    val_ids[vid] = res;
                },
                .bitcast_f32_to_u32 => |v| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .bitcast, &.{ em.ty_u32, res, val_ids[v] });
                    val_ids[vid] = res;
                },
                .bitcast_u32_to_f32 => |v| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .bitcast, &.{ em.ty_f32, res, val_ids[v] });
                    val_ids[vid] = res;
                },
                .bitcast_u32_to_i32 => |v| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .bitcast, &.{ em.ty_i32, res, val_ids[v] });
                    val_ids[vid] = res;
                },
                .bitcast_i32_to_u32 => |v| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .bitcast, &.{ em.ty_u32, res, val_ids[v] });
                    val_ids[vid] = res;
                },
                .bitcast_vec4f_to_vec4u => |v| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .bitcast, &.{ em.ty_vec4u, res, val_ids[v] });
                    val_ids[vid] = res;
                },
                .bitcast_vec4f_to_vec4i => |v| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .bitcast, &.{ em.ty_vec4i, res, val_ids[v] });
                    val_ids[vid] = res;
                },
                .bitcast_vec4u_to_vec4f => |v| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .bitcast, &.{ em.ty_vec4f, res, val_ids[v] });
                    val_ids[vid] = res;
                },
                .bitcast_vec4i_to_vec4f => |v| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .bitcast, &.{ em.ty_vec4f, res, val_ids[v] });
                    val_ids[vid] = res;
                },
                .bitcast_vec4u_to_vec4i => |v| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .bitcast, &.{ em.ty_vec4i, res, val_ids[v] });
                    val_ids[vid] = res;
                },
                .bitcast_vec4i_to_vec4u => |v| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .bitcast, &.{ em.ty_vec4u, res, val_ids[v] });
                    val_ids[vid] = res;
                },
                .ftoi => |v| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .convert_f_to_s, &.{ em.ty_vec4i, res, val_ids[v] });
                    val_ids[vid] = res;
                },
                .ftou => |v| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .convert_f_to_u, &.{ em.ty_vec4u, res, val_ids[v] });
                    val_ids[vid] = res;
                },
                .itof => |v| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .convert_s_to_f, &.{ em.ty_vec4f, res, val_ids[v] });
                    val_ids[vid] = res;
                },
                .utof => |v| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .convert_u_to_f, &.{ em.ty_vec4f, res, val_ids[v] });
                    val_ids[vid] = res;
                },
                .fadd => |b| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .f_add, &.{ em.ty_vec4f, res, val_ids[b.lhs], val_ids[b.rhs] });
                    val_ids[vid] = res;
                },
                .fmul => |b| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .f_mul, &.{ em.ty_vec4f, res, val_ids[b.lhs], val_ids[b.rhs] });
                    val_ids[vid] = res;
                },
                .fdiv => |b| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .f_div, &.{ em.ty_vec4f, res, val_ids[b.lhs], val_ids[b.rhs] });
                    val_ids[vid] = res;
                },
                .fmad => |m| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .ext_inst, &.{
                        em.ty_vec4f, res, em.glsl_ext_id, GlslStd450.fma, val_ids[m.a], val_ids[m.b], val_ids[m.c],
                    });
                    val_ids[vid] = res;
                },
                .fmin => |b| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .ext_inst, &.{
                        em.ty_vec4f, res, em.glsl_ext_id, GlslStd450.n_min, val_ids[b.lhs], val_ids[b.rhs],
                    });
                    val_ids[vid] = res;
                },
                .fmax => |b| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .ext_inst, &.{
                        em.ty_vec4f, res, em.glsl_ext_id, GlslStd450.n_max, val_ids[b.lhs], val_ids[b.rhs],
                    });
                    val_ids[vid] = res;
                },
                .fneg => |v| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .f_negate, &.{ em.ty_vec4f, res, val_ids[v] });
                    val_ids[vid] = res;
                },
                .fabs => |v| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .ext_inst, &.{
                        em.ty_vec4f, res, em.glsl_ext_id, GlslStd450.f_abs, val_ids[v],
                    });
                    val_ids[vid] = res;
                },
                .fsat => |v| {
                    const c0 = try em.getConstVec4f(.{ 0.0, 0.0, 0.0, 0.0 });
                    const c1 = try em.getConstVec4f(.{ 1.0, 1.0, 1.0, 1.0 });
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .ext_inst, &.{
                        em.ty_vec4f, res, em.glsl_ext_id, GlslStd450.n_clamp, val_ids[v], c0, c1,
                    });
                    val_ids[vid] = res;
                },
                .fsqrt => |v| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .ext_inst, &.{
                        em.ty_vec4f, res, em.glsl_ext_id, GlslStd450.sqrt, val_ids[v],
                    });
                    val_ids[vid] = res;
                },
                .frsq => |v| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .ext_inst, &.{
                        em.ty_vec4f, res, em.glsl_ext_id, GlslStd450.inverse_sqrt, val_ids[v],
                    });
                    val_ids[vid] = res;
                },
                .fsin => |v| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .ext_inst, &.{
                        em.ty_vec4f, res, em.glsl_ext_id, GlslStd450.sin, val_ids[v],
                    });
                    val_ids[vid] = res;
                },
                .fcos => |v| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .ext_inst, &.{
                        em.ty_vec4f, res, em.glsl_ext_id, GlslStd450.cos, val_ids[v],
                    });
                    val_ids[vid] = res;
                },
                .flog2 => |v| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .ext_inst, &.{
                        em.ty_vec4f, res, em.glsl_ext_id, GlslStd450.log2, val_ids[v],
                    });
                    val_ids[vid] = res;
                },
                .fexp2 => |v| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .ext_inst, &.{
                        em.ty_vec4f, res, em.glsl_ext_id, GlslStd450.exp2, val_ids[v],
                    });
                    val_ids[vid] = res;
                },
                .ffrc => |v| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .ext_inst, &.{
                        em.ty_vec4f, res, em.glsl_ext_id, GlslStd450.fract, val_ids[v],
                    });
                    val_ids[vid] = res;
                },
                .fround_ne => |v| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .ext_inst, &.{
                        em.ty_vec4f, res, em.glsl_ext_id, GlslStd450.round_even, val_ids[v],
                    });
                    val_ids[vid] = res;
                },
                .fround_ni => |v| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .ext_inst, &.{
                        em.ty_vec4f, res, em.glsl_ext_id, GlslStd450.floor, val_ids[v],
                    });
                    val_ids[vid] = res;
                },
                .fround_pi => |v| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .ext_inst, &.{
                        em.ty_vec4f, res, em.glsl_ext_id, GlslStd450.ceil, val_ids[v],
                    });
                    val_ids[vid] = res;
                },
                .fround_z => |v| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .ext_inst, &.{
                        em.ty_vec4f, res, em.glsl_ext_id, GlslStd450.trunc, val_ids[v],
                    });
                    val_ids[vid] = res;
                },
                .dp2 => |b| {
                    const a2 = em.allocId();
                    try em.emitInst(&em.sec_func, .vector_shuffle, &.{ em.ty_vec2f, a2, val_ids[b.lhs], val_ids[b.lhs], 0, 1 });
                    const b2 = em.allocId();
                    try em.emitInst(&em.sec_func, .vector_shuffle, &.{ em.ty_vec2f, b2, val_ids[b.rhs], val_ids[b.rhs], 0, 1 });
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .dot, &.{ em.ty_f32, res, a2, b2 });
                    val_ids[vid] = res;
                },
                .dp3 => |b| {
                    const a3 = em.allocId();
                    try em.emitInst(&em.sec_func, .vector_shuffle, &.{ em.ty_vec3f, a3, val_ids[b.lhs], val_ids[b.lhs], 0, 1, 2 });
                    const b3 = em.allocId();
                    try em.emitInst(&em.sec_func, .vector_shuffle, &.{ em.ty_vec3f, b3, val_ids[b.rhs], val_ids[b.rhs], 0, 1, 2 });
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .dot, &.{ em.ty_f32, res, a3, b3 });
                    val_ids[vid] = res;
                },
                .dp4 => |b| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .dot, &.{ em.ty_f32, res, val_ids[b.lhs], val_ids[b.rhs] });
                    val_ids[vid] = res;
                },
                .movc => |m| {
                    const cond_u = em.allocId();
                    try em.emitInst(&em.sec_func, .bitcast, &.{ em.ty_vec4u, cond_u, val_ids[m.cond] });
                    const zero_u = try em.getConstVec4u(.{ 0, 0, 0, 0 });
                    const mask_b = em.allocId();
                    try em.emitInst(&em.sec_func, .i_not_equal, &.{ em.ty_vec4b, mask_b, cond_u, zero_u });
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .select, &.{
                        em.ty_vec4f, res, mask_b, val_ids[m.true_val], val_ids[m.false_val],
                    });
                    val_ids[vid] = res;
                },
                .feq => |b| val_ids[vid] = try em.emitCmpMask(.f_ord_equal, val_ids[b.lhs], val_ids[b.rhs]),
                .fne => |b| val_ids[vid] = try em.emitCmpMask(.f_unord_not_equal, val_ids[b.lhs], val_ids[b.rhs]),
                .flt => |b| val_ids[vid] = try em.emitCmpMask(.f_ord_less_than, val_ids[b.lhs], val_ids[b.rhs]),
                .fge => |b| val_ids[vid] = try em.emitCmpMask(.f_ord_greater_than_equal, val_ids[b.lhs], val_ids[b.rhs]),
                .uadd => |b| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .i_add, &.{ em.ty_u32, res, val_ids[b.lhs], val_ids[b.rhs] });
                    val_ids[vid] = res;
                },
                .umul => |b| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .i_mul, &.{ em.ty_u32, res, val_ids[b.lhs], val_ids[b.rhs] });
                    val_ids[vid] = res;
                },
                .iadd => |b| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .i_add, &.{ em.ty_vec4i, res, val_ids[b.lhs], val_ids[b.rhs] });
                    val_ids[vid] = res;
                },
                .imul_lo => |b| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .i_mul, &.{ em.ty_vec4i, res, val_ids[b.lhs], val_ids[b.rhs] });
                    val_ids[vid] = res;
                },
                .smul_hi => |b| {
                    const st_ty = try em.getStructVec4iX2Type();
                    const pair = em.allocId();
                    try em.emitInst(&em.sec_func, .s_mul_extended, &.{ st_ty, pair, val_ids[b.lhs], val_ids[b.rhs] });
                    const hi = em.allocId();
                    try em.emitInst(&em.sec_func, .composite_extract, &.{ em.ty_vec4i, hi, pair, 1 });
                    val_ids[vid] = hi;
                },
                .umul_lo => |b| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .i_mul, &.{ em.ty_vec4u, res, val_ids[b.lhs], val_ids[b.rhs] });
                    val_ids[vid] = res;
                },
                .umul_hi => |b| {
                    const st_ty = try em.getStructVec4uX2Type();
                    const pair = em.allocId();
                    try em.emitInst(&em.sec_func, .u_mul_extended, &.{ st_ty, pair, val_ids[b.lhs], val_ids[b.rhs] });
                    const hi = em.allocId();
                    try em.emitInst(&em.sec_func, .composite_extract, &.{ em.ty_vec4u, hi, pair, 1 });
                    val_ids[vid] = hi;
                },
                .udiv => |b| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .u_div, &.{ em.ty_vec4u, res, val_ids[b.lhs], val_ids[b.rhs] });
                    val_ids[vid] = res;
                },
                .umod => |b| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .u_mod, &.{ em.ty_vec4u, res, val_ids[b.lhs], val_ids[b.rhs] });
                    val_ids[vid] = res;
                },
                .ishl => |b| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .shift_left_logical, &.{ em.ty_vec4u, res, val_ids[b.lhs], val_ids[b.rhs] });
                    val_ids[vid] = res;
                },
                .ishr => |b| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .shift_right_arithmetic, &.{ em.ty_vec4i, res, val_ids[b.lhs], val_ids[b.rhs] });
                    val_ids[vid] = res;
                },
                .ushr => |b| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .shift_right_logical, &.{ em.ty_vec4u, res, val_ids[b.lhs], val_ids[b.rhs] });
                    val_ids[vid] = res;
                },
                .bit_and => |b| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .bitwise_and, &.{ em.ty_vec4u, res, val_ids[b.lhs], val_ids[b.rhs] });
                    val_ids[vid] = res;
                },
                .bit_or => |b| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .bitwise_or, &.{ em.ty_vec4u, res, val_ids[b.lhs], val_ids[b.rhs] });
                    val_ids[vid] = res;
                },
                .bit_xor => |b| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .bitwise_xor, &.{ em.ty_vec4u, res, val_ids[b.lhs], val_ids[b.rhs] });
                    val_ids[vid] = res;
                },
                .bit_not => |v| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .not, &.{ em.ty_vec4u, res, val_ids[v] });
                    val_ids[vid] = res;
                },
                .ineg => |v| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .s_negate, &.{ em.ty_vec4i, res, val_ids[v] });
                    val_ids[vid] = res;
                },
                .iabs => |v| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .ext_inst, &.{
                        em.ty_vec4i, res, em.glsl_ext_id, GlslStd450.s_abs, val_ids[v],
                    });
                    val_ids[vid] = res;
                },
                .ieq => |b| val_ids[vid] = try em.emitCmpMask(.i_equal, val_ids[b.lhs], val_ids[b.rhs]),
                .ine => |b| val_ids[vid] = try em.emitCmpMask(.i_not_equal, val_ids[b.lhs], val_ids[b.rhs]),
                .ilt => |b| val_ids[vid] = try em.emitCmpMask(.s_less_than, val_ids[b.lhs], val_ids[b.rhs]),
                .ige => |b| val_ids[vid] = try em.emitCmpMask(.s_greater_than_equal, val_ids[b.lhs], val_ids[b.rhs]),
                .ult => |b| val_ids[vid] = try em.emitCmpMask(.u_less_than, val_ids[b.lhs], val_ids[b.rhs]),
                .uge => |b| val_ids[vid] = try em.emitCmpMask(.u_greater_than_equal, val_ids[b.lhs], val_ids[b.rhs]),
                .imin => |b| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .ext_inst, &.{
                        em.ty_vec4i, res, em.glsl_ext_id, GlslStd450.s_min, val_ids[b.lhs], val_ids[b.rhs],
                    });
                    val_ids[vid] = res;
                },
                .imax => |b| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .ext_inst, &.{
                        em.ty_vec4i, res, em.glsl_ext_id, GlslStd450.s_max, val_ids[b.lhs], val_ids[b.rhs],
                    });
                    val_ids[vid] = res;
                },
                .umin => |b| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .ext_inst, &.{
                        em.ty_vec4u, res, em.glsl_ext_id, GlslStd450.u_min, val_ids[b.lhs], val_ids[b.rhs],
                    });
                    val_ids[vid] = res;
                },
                .umax => |b| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .ext_inst, &.{
                        em.ty_vec4u, res, em.glsl_ext_id, GlslStd450.u_max, val_ids[b.lhs], val_ids[b.rhs],
                    });
                    val_ids[vid] = res;
                },
                .test_nonzero => |v| {
                    const src_ty = ir_mod.values.items[v].ty;
                    const u_val = if (src_ty.eql(ir.Type.u32_ty)) val_ids[v] else blk_cast: {
                        const c = em.allocId();
                        try em.emitInst(&em.sec_func, .bitcast, &.{ em.ty_u32, c, val_ids[v] });
                        break :blk_cast c;
                    };
                    const c0 = try em.getConstU32(0);
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .i_not_equal, &.{ em.ty_bool, res, u_val, c0 });
                    val_ids[vid] = res;
                },
                .test_zero => |v| {
                    const src_ty = ir_mod.values.items[v].ty;
                    const u_val = if (src_ty.eql(ir.Type.u32_ty)) val_ids[v] else blk_cast: {
                        const c = em.allocId();
                        try em.emitInst(&em.sec_func, .bitcast, &.{ em.ty_u32, c, val_ids[v] });
                        break :blk_cast c;
                    };
                    const c0 = try em.getConstU32(0);
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .i_equal, &.{ em.ty_bool, res, u_val, c0 });
                    val_ids[vid] = res;
                },
                .f32tof16 => |v| {
                    const zero_f = try em.getConstF32(0.0);
                    const mask16 = try em.getConstU32(0xFFFF);
                    var lanes: [4]u32 = undefined;
                    for (0..4) |li| {
                        const fl = em.allocId();
                        try em.emitInst(&em.sec_func, .composite_extract, &.{ em.ty_f32, fl, val_ids[v], @intCast(li) });
                        const v2 = em.allocId();
                        try em.emitInst(&em.sec_func, .composite_construct, &.{ em.ty_vec2f, v2, fl, zero_f });
                        const pk = em.allocId();
                        try em.emitInst(&em.sec_func, .ext_inst, &.{ em.ty_u32, pk, em.glsl_ext_id, GlslStd450.pack_half_2x16, v2 });
                        const masked = em.allocId();
                        try em.emitInst(&em.sec_func, .bitwise_and, &.{ em.ty_u32, masked, pk, mask16 });
                        lanes[li] = masked;
                    }
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .composite_construct, &.{ em.ty_vec4u, res, lanes[0], lanes[1], lanes[2], lanes[3] });
                    val_ids[vid] = res;
                },
                .f16tof32 => |v| {
                    var lanes: [4]u32 = undefined;
                    for (0..4) |li| {
                        const ul = em.allocId();
                        try em.emitInst(&em.sec_func, .composite_extract, &.{ em.ty_u32, ul, val_ids[v], @intCast(li) });
                        const v2 = em.allocId();
                        try em.emitInst(&em.sec_func, .ext_inst, &.{ em.ty_vec2f, v2, em.glsl_ext_id, GlslStd450.unpack_half_2x16, ul });
                        const fl = em.allocId();
                        try em.emitInst(&em.sec_func, .composite_extract, &.{ em.ty_f32, fl, v2, 0 });
                        lanes[li] = fl;
                    }
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .composite_construct, &.{ em.ty_vec4f, res, lanes[0], lanes[1], lanes[2], lanes[3] });
                    val_ids[vid] = res;
                },
                .uaddc_sum, .uaddc_carry => |b| {
                    const st_ty = try em.getStructVec4uX2Type();
                    const pair = em.allocId();
                    try em.emitInst(&em.sec_func, .i_add_carry, &.{ st_ty, pair, val_ids[b.lhs], val_ids[b.rhs] });
                    const part = em.allocId();
                    const idx: u32 = if (inst.op == .uaddc_sum) 0 else 1;
                    try em.emitInst(&em.sec_func, .composite_extract, &.{ em.ty_vec4u, part, pair, idx });
                    val_ids[vid] = part;
                },
                .usubb_diff, .usubb_borrow => |b| {
                    const st_ty = try em.getStructVec4uX2Type();
                    const pair = em.allocId();
                    try em.emitInst(&em.sec_func, .i_sub_borrow, &.{ st_ty, pair, val_ids[b.lhs], val_ids[b.rhs] });
                    const part = em.allocId();
                    const idx: u32 = if (inst.op == .usubb_diff) 0 else 1;
                    try em.emitInst(&em.sec_func, .composite_extract, &.{ em.ty_vec4u, part, pair, idx });
                    val_ids[vid] = part;
                },
                .countbits => |v| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .bit_count, &.{ em.ty_vec4u, res, val_ids[v] });
                    val_ids[vid] = res;
                },
                .firstbit_hi => |v| {
                    // DXBC firstbit_hi counts from bit 31 downward (0 = MSB, 31 = LSB, 0xFFFFFFFF = zero).
                    // GLSL FindUMsb returns LSB-indexed position (31 = MSB, 0 = LSB, 0xFFFFFFFF = zero).
                    const msb = em.allocId();
                    try em.emitInst(&em.sec_func, .ext_inst, &.{ em.ty_vec4u, msb, em.glsl_ext_id, GlslStd450.find_u_msb, val_ids[v] });
                    const neg1 = try em.getConstVec4u(.{ 0xFFFF_FFFF, 0xFFFF_FFFF, 0xFFFF_FFFF, 0xFFFF_FFFF });
                    const c31 = try em.getConstVec4u(.{ 31, 31, 31, 31 });
                    const is_neg1 = em.allocId();
                    try em.emitInst(&em.sec_func, .i_equal, &.{ em.ty_vec4b, is_neg1, msb, neg1 });
                    const inv = em.allocId();
                    try em.emitInst(&em.sec_func, .i_sub, &.{ em.ty_vec4u, inv, c31, msb });
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .select, &.{ em.ty_vec4u, res, is_neg1, neg1, inv });
                    val_ids[vid] = res;
                },
                .firstbit_lo => |v| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .ext_inst, &.{ em.ty_vec4u, res, em.glsl_ext_id, GlslStd450.find_i_lsb, val_ids[v] });
                    val_ids[vid] = res;
                },
                .firstbit_shi => |v| {
                    // DXBC firstbit_shi counts from bit 31 downward (-1 if 0 or -1).
                    // GLSL FindSMsb returns LSB-indexed position (-1 if 0 or -1).
                    const msb = em.allocId();
                    try em.emitInst(&em.sec_func, .ext_inst, &.{ em.ty_vec4i, msb, em.glsl_ext_id, GlslStd450.find_s_msb, val_ids[v] });
                    const neg1 = try em.getConstVec4i(.{ -1, -1, -1, -1 });
                    const c31 = try em.getConstVec4i(.{ 31, 31, 31, 31 });
                    const is_neg1 = em.allocId();
                    try em.emitInst(&em.sec_func, .i_equal, &.{ em.ty_vec4b, is_neg1, msb, neg1 });
                    const inv = em.allocId();
                    try em.emitInst(&em.sec_func, .i_sub, &.{ em.ty_vec4i, inv, c31, msb });
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .select, &.{ em.ty_vec4i, res, is_neg1, neg1, inv });
                    val_ids[vid] = res;
                },
                .bfrev => |v| {
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .bit_reverse, &.{ em.ty_vec4u, res, val_ids[v] });
                    val_ids[vid] = res;
                },
                .ubfe => |b| {
                    var lanes: [4]u32 = undefined;
                    const mask31 = try em.getConstU32(31);
                    for (0..4) |li| {
                        const s = em.allocId();
                        try em.emitInst(&em.sec_func, .composite_extract, &.{ em.ty_u32, s, val_ids[b.src], @intCast(li) });
                        const o0 = em.allocId();
                        try em.emitInst(&em.sec_func, .composite_extract, &.{ em.ty_u32, o0, val_ids[b.offset], @intCast(li) });
                        const o = em.allocId();
                        try em.emitInst(&em.sec_func, .bitwise_and, &.{ em.ty_u32, o, o0, mask31 });
                        const w0 = em.allocId();
                        try em.emitInst(&em.sec_func, .composite_extract, &.{ em.ty_u32, w0, val_ids[b.width], @intCast(li) });
                        const w = em.allocId();
                        try em.emitInst(&em.sec_func, .bitwise_and, &.{ em.ty_u32, w, w0, mask31 });
                        const r = em.allocId();
                        try em.emitInst(&em.sec_func, .bit_field_u_extract, &.{ em.ty_u32, r, s, o, w });
                        lanes[li] = r;
                    }
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .composite_construct, &.{ em.ty_vec4u, res, lanes[0], lanes[1], lanes[2], lanes[3] });
                    val_ids[vid] = res;
                },
                .ibfe => |b| {
                    var lanes: [4]u32 = undefined;
                    const mask31 = try em.getConstU32(31);
                    for (0..4) |li| {
                        const s = em.allocId();
                        try em.emitInst(&em.sec_func, .composite_extract, &.{ em.ty_i32, s, val_ids[b.src], @intCast(li) });
                        const o0 = em.allocId();
                        try em.emitInst(&em.sec_func, .composite_extract, &.{ em.ty_u32, o0, val_ids[b.offset], @intCast(li) });
                        const o = em.allocId();
                        try em.emitInst(&em.sec_func, .bitwise_and, &.{ em.ty_u32, o, o0, mask31 });
                        const w0 = em.allocId();
                        try em.emitInst(&em.sec_func, .composite_extract, &.{ em.ty_u32, w0, val_ids[b.width], @intCast(li) });
                        const w = em.allocId();
                        try em.emitInst(&em.sec_func, .bitwise_and, &.{ em.ty_u32, w, w0, mask31 });
                        const r = em.allocId();
                        try em.emitInst(&em.sec_func, .bit_field_s_extract, &.{ em.ty_i32, r, s, o, w });
                        lanes[li] = r;
                    }
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .composite_construct, &.{ em.ty_vec4i, res, lanes[0], lanes[1], lanes[2], lanes[3] });
                    val_ids[vid] = res;
                },
                .bfi => |b| {
                    var lanes: [4]u32 = undefined;
                    const mask31 = try em.getConstU32(31);
                    for (0..4) |li| {
                        const base_s = em.allocId();
                        try em.emitInst(&em.sec_func, .composite_extract, &.{ em.ty_u32, base_s, val_ids[b.base], @intCast(li) });
                        const ins_s = em.allocId();
                        try em.emitInst(&em.sec_func, .composite_extract, &.{ em.ty_u32, ins_s, val_ids[b.insert], @intCast(li) });
                        const o0 = em.allocId();
                        try em.emitInst(&em.sec_func, .composite_extract, &.{ em.ty_u32, o0, val_ids[b.offset], @intCast(li) });
                        const o = em.allocId();
                        try em.emitInst(&em.sec_func, .bitwise_and, &.{ em.ty_u32, o, o0, mask31 });
                        const w0 = em.allocId();
                        try em.emitInst(&em.sec_func, .composite_extract, &.{ em.ty_u32, w0, val_ids[b.width], @intCast(li) });
                        const w = em.allocId();
                        try em.emitInst(&em.sec_func, .bitwise_and, &.{ em.ty_u32, w, w0, mask31 });
                        const r = em.allocId();
                        try em.emitInst(&em.sec_func, .bit_field_insert, &.{ em.ty_u32, r, base_s, ins_s, o, w });
                        lanes[li] = r;
                    }
                    const res = em.allocId();
                    try em.emitInst(&em.sec_func, .composite_construct, &.{ em.ty_vec4u, res, lanes[0], lanes[1], lanes[2], lanes[3] });
                    val_ids[vid] = res;
                },
            }
        }

        if (!terminated_by_kill) {
            // Structured merge instruction immediately precedes branch terminator.
            switch (blk.merge) {
                .none => {},
                .selection => |s| {
                    if (blk.terminator == .cond_branch or blk.terminator == .switch_branch) {
                        try em.emitInst(&em.sec_func, .selection_merge, &.{ block_labels[s.merge_block], 0 });
                    }
                },
                .loop => |l| {
                    if (blk.terminator == .branch or blk.terminator == .cond_branch) {
                        try em.emitInst(&em.sec_func, .loop_merge, &.{ block_labels[l.merge_block], block_labels[l.continue_block], 0 });
                    }
                },
            }

            // Block terminator
            switch (blk.terminator) {
                .ret, .none => try em.emitInst(&em.sec_func, .ret, &.{}),
                .branch => |target| try em.emitInst(&em.sec_func, .branch, &.{block_labels[target]}),
                .cond_branch => |cb| {
                    if (val_ids[cb.cond] == 0) return error.InvalidSpirv;
                    try em.emitInst(&em.sec_func, .branch_conditional, &.{
                        val_ids[cb.cond], block_labels[cb.true_block], block_labels[cb.false_block],
                    });
                },
                .switch_branch => |sb| {
                    var sw_ops: std.ArrayList(u32) = .empty;
                    defer sw_ops.deinit(allocator);
                    try sw_ops.append(allocator, val_ids[sb.selector]);
                    try sw_ops.append(allocator, block_labels[sb.default_block]);
                    for (sb.cases) |c| {
                        try sw_ops.append(allocator, c.literal);
                        try sw_ops.append(allocator, block_labels[c.target]);
                    }
                    try em.emitInst(&em.sec_func, .switch_op, sw_ops.items);
                },
            }
        }
    }

    try em.emitInst(&em.sec_func, .function_end, &.{});

    // 9. Assemble final SPIR-V 1.6 word stream in strict Khronos section order.
    const total_words = 5 +
        em.sec_caps.items.len +
        em.sec_ext.items.len +
        em.sec_mem.items.len +
        em.sec_entry.items.len +
        em.sec_modes.items.len +
        em.sec_debug.items.len +
        em.sec_decorations.items.len +
        em.sec_types_globals.items.len +
        em.sec_func.items.len;

    var out = try std.ArrayList(u32).initCapacity(allocator, total_words);
    errdefer out.deinit(allocator);

    // 5-word SPIR-V 1.6 header
    out.appendSliceAssumeCapacity(&.{
        SPIRV_MAGIC,
        SPIRV_VERSION_1_6,
        SPIRV_GENERATOR,
        em.next_id, // bound (strictly greater than max ID)
        0, // schema
    });
    out.appendSliceAssumeCapacity(em.sec_caps.items);
    out.appendSliceAssumeCapacity(em.sec_ext.items);
    out.appendSliceAssumeCapacity(em.sec_mem.items);
    out.appendSliceAssumeCapacity(em.sec_entry.items);
    out.appendSliceAssumeCapacity(em.sec_modes.items);
    out.appendSliceAssumeCapacity(em.sec_debug.items);
    out.appendSliceAssumeCapacity(em.sec_decorations.items);
    out.appendSliceAssumeCapacity(em.sec_types_globals.items);
    out.appendSliceAssumeCapacity(em.sec_func.items);

    return out.toOwnedSlice(allocator);
}

// ============================================================================
// Validation Helper & Unit Tests (with /usr/bin/spirv-val when installed)
// ============================================================================

/// Validates a SPIR-V 1.6 binary with `/usr/bin/spirv-val` under Vulkan 1.3 and SPIR-V 1.6
/// semantics when `/usr/bin/spirv-val` is installed on the host.
pub fn validateWithSpirvVal(allocator: std.mem.Allocator, words: []const u32, tag: []const u8) !void {
    try std.testing.expect(words.len >= 5);
    try std.testing.expectEqual(SPIRV_MAGIC, words[0]);
    try std.testing.expectEqual(SPIRV_VERSION_1_6, words[1]);
    try std.testing.expect(words[3] > 1);

    const io = std.testing.io;
    var tmp_dir = std.testing.tmpDir(.{});
    defer tmp_dir.cleanup();

    const filename = try std.fmt.allocPrint(allocator, "{s}.spv", .{tag});
    defer allocator.free(filename);

    const byte_slice: []const u8 = std.mem.sliceAsBytes(words);
    try tmp_dir.dir.writeFile(io, .{ .sub_path = filename, .data = byte_slice });

    const target_envs = [_][]const u8{ "spv1.6", "vulkan1.3", "vulkan1.4" };
    for (target_envs) |env| {
        const res = std.process.run(allocator, io, .{
            .argv = &.{ "/usr/bin/spirv-val", "--target-env", env, filename },
            .cwd = .{ .dir = tmp_dir.dir },
        }) catch |err| switch (err) {
            error.FileNotFound => return, // spirv-val not installed on this host
            else => return err,
        };
        defer allocator.free(res.stdout);
        defer allocator.free(res.stderr);

        switch (res.term) {
            .exited => |code| {
                if (code != 0) {
                    std.debug.print("spirv-val ({s}, {s}) failed (exit {d}):\n{s}\n", .{ tag, env, code, res.stderr });
                    return error.SpirvValidationFailed;
                }
            },
            else => return error.SpirvValidationFailed,
        }
    }
}

test "Emit & spirv-val validate Vertex Shader (MVP matrix + DP4 + cbuffer)" {
    const dxbc = @import("dxbc.zig");
    const allocator = std.testing.allocator;
    var words: std.ArrayList(u32) = .empty;
    defer words.deinit(allocator);

    try words.append(allocator, dxbc.encodeOpcodeToken(.dcl_temps, 2, 0));
    try words.append(allocator, 1);

    // dcl_constantbuffer cb0[4]
    try words.append(allocator, dxbc.encodeOpcodeToken(.dcl_constantbuffer, 4, 0));
    try dxbc.appendCbufferSrc(&words, allocator, 0, 4, dxbc.SWIZZLE_XYZW);

    // dp4 o0.x, v0, cb0[0] .. o0.w, v0, cb0[3]
    var row: u32 = 0;
    while (row < 4) : (row += 1) {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .output, 0, @as(u4, 1) << @intCast(row));
        try dxbc.appendSrcReg(&words, allocator, .input, 0, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendCbufferSrc(&words, allocator, 0, row, dxbc.SWIZZLE_XYZW);
        words.items[s] = dxbc.encodeOpcodeToken(.dp4, @intCast(words.items.len - s), 0);
    }

    // mov o1.xyzw, v1.xyzw (pass-through UV/color)
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .output, 1, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .input, 1, dxbc.SWIZZLE_XYZW, false, false);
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
            .{ .semantic_name = "TEXCOORD", .register = 1 },
        },
        &.{
            .{ .semantic_name = "SV_Position", .system_value_type = .position, .register = 0 },
            .{ .semantic_name = "TEXCOORD", .register = 1 },
        },
        words.items,
    );
    defer allocator.free(bin);

    var mod = try dxbc.decodeModule(allocator, bin);
    defer mod.deinit(allocator);

    var ir_mod = try ir.lowerDxbcToIr(allocator, &mod);
    defer ir_mod.deinit(allocator);

    _ = try ir.optimize(allocator, &ir_mod);

    const spv = try emitSpirv(allocator, &ir_mod);
    defer allocator.free(spv);

    try validateWithSpirvVal(allocator, spv, "vs_mvp");
}

test "Emit & spirv-val validate Pixel Shader (texture sample + ALU + if/else)" {
    const dxbc = @import("dxbc.zig");
    const allocator = std.testing.allocator;
    var words: std.ArrayList(u32) = .empty;
    defer words.deinit(allocator);

    // dcl_temps 2
    try words.append(allocator, dxbc.encodeOpcodeToken(.dcl_temps, 2, 0));
    try words.append(allocator, 2);

    // dcl_resource_texture2d t0
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendSlotOperand(&words, allocator, .resource, 0);
        try words.append(allocator, 0x5555); // float4 return type
        words.items[s] = dxbc.encodeOpcodeToken(.dcl_resource, @intCast(words.items.len - s), @intFromEnum(dxbc.ResourceDim.texture2d));
    }

    // dcl_sampler s0
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendSlotOperand(&words, allocator, .sampler, 0);
        words.items[s] = dxbc.encodeOpcodeToken(.dcl_sampler, @intCast(words.items.len - s), 0);
    }

    // sample r0.xyzw, v0.xyzw, t0, s0
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, 0, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .input, 0, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendSlotOperand(&words, allocator, .resource, 0);
        try dxbc.appendSlotOperand(&words, allocator, .sampler, 0);
        words.items[s] = dxbc.encodeOpcodeToken(.sample, @intCast(words.items.len - s), 0);
    }

    // if_nz r0.x
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendSrcReg(&words, allocator, .temp, 0, dxbc.packSwizzle(0, 0, 0, 0), false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.if_op, @intCast(words.items.len - s), 1 << 7);
    }
    // sqrt r1.xyzw, |r0.xyzw|
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, 1, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .temp, 0, dxbc.SWIZZLE_XYZW, false, true);
        words.items[s] = dxbc.encodeOpcodeToken(.sqrt, @intCast(words.items.len - s), 0);
    }
    // else
    try words.append(allocator, dxbc.encodeOpcodeToken(.else_op, 1, 0));
    // mad_sat r1.xyzw, r0.xyzw, l(0.5, 0.5, 0.5, 1.0), l(0.1, 0.1, 0.1, 0.0)
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, 1, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .temp, 0, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendImm4f(&words, allocator, .{ 0.5, 0.5, 0.5, 1.0 });
        try dxbc.appendImm4f(&words, allocator, .{ 0.1, 0.1, 0.1, 0.0 });
        words.items[s] = dxbc.encodeOpcodeToken(.mad, @intCast(words.items.len - s), 1 << 2);
    }
    // endif
    try words.append(allocator, dxbc.encodeOpcodeToken(.endif, 1, 0));

    // mov o0.xyzw, r1.xyzw
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .output, 0, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .temp, 1, dxbc.SWIZZLE_XYZW, false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(words.items.len - s), 0);
    }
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

    var mod = try dxbc.decodeModule(allocator, bin);
    defer mod.deinit(allocator);

    var ir_mod = try ir.lowerDxbcToIr(allocator, &mod);
    defer ir_mod.deinit(allocator);

    _ = try ir.optimize(allocator, &ir_mod);

    const spv = try emitSpirv(allocator, &ir_mod);
    defer allocator.free(spv);

    try validateWithSpirvVal(allocator, spv, "ps_sample_if");
}

test "Emit & spirv-val validate Compute Shader (thread group + structured SRV/UAV + loop/breakc)" {
    const dxbc = @import("dxbc.zig");
    const allocator = std.testing.allocator;
    var words: std.ArrayList(u32) = .empty;
    defer words.deinit(allocator);

    // dcl_thread_group 64, 1, 1
    try words.append(allocator, dxbc.encodeOpcodeToken(.dcl_thread_group, 4, 0));
    try words.appendSlice(allocator, &.{ 64, 1, 1 });

    // dcl_temps 2
    try words.append(allocator, dxbc.encodeOpcodeToken(.dcl_temps, 2, 0));
    try words.append(allocator, 2);

    // dcl_resource_structured t0, 16
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendSlotOperand(&words, allocator, .resource, 0);
        try words.append(allocator, 16);
        words.items[s] = dxbc.encodeOpcodeToken(.dcl_resource_structured, @intCast(words.items.len - s), 0);
    }

    // dcl_uav_structured u0, 16
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendSlotOperand(&words, allocator, .unordered_access_view, 0);
        try words.append(allocator, 16);
        words.items[s] = dxbc.encodeOpcodeToken(.dcl_uav_structured, @intCast(words.items.len - s), 0);
    }

    // ld_structured r0.xyzw, vThreadID.x, l(0), t0
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, 0, 0xF);
        try dxbc.appendSpecialSrc(&words, allocator, .input_thread_id, dxbc.packSwizzle(0, 0, 0, 0));
        try dxbc.appendImm1u(&words, allocator, 0);
        try dxbc.appendSlotOperand(&words, allocator, .resource, 0);
        words.items[s] = dxbc.encodeOpcodeToken(.ld_structured, @intCast(words.items.len - s), 0);
    }

    // loop / rsq / breakc_nz / endloop
    try words.append(allocator, dxbc.encodeOpcodeToken(.loop, 1, 0));
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, 1, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .temp, 0, dxbc.SWIZZLE_XYZW, false, true);
        words.items[s] = dxbc.encodeOpcodeToken(.rsq, @intCast(words.items.len - s), 0);
    }
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendSrcReg(&words, allocator, .temp, 1, dxbc.packSwizzle(0, 0, 0, 0), false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.breakc, @intCast(words.items.len - s), 1 << 7);
    }
    try words.append(allocator, dxbc.encodeOpcodeToken(.break_op, 1, 0));
    try words.append(allocator, dxbc.encodeOpcodeToken(.endloop, 1, 0));

    // store_structured u0.xyzw, vThreadID.x, l(0), r1.xyzw
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .unordered_access_view, 0, 0xF);
        try dxbc.appendSpecialSrc(&words, allocator, .input_thread_id, dxbc.packSwizzle(0, 0, 0, 0));
        try dxbc.appendImm1u(&words, allocator, 0);
        try dxbc.appendSrcReg(&words, allocator, .temp, 1, dxbc.SWIZZLE_XYZW, false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.store_structured, @intCast(words.items.len - s), 0);
    }

    try words.append(allocator, dxbc.encodeOpcodeToken(.ret, 1, 0));

    const bin = try dxbc.buildTestDxbc(allocator, .compute, 5, 0, &.{}, &.{}, words.items);
    defer allocator.free(bin);

    var mod = try dxbc.decodeModule(allocator, bin);
    defer mod.deinit(allocator);

    var ir_mod = try ir.lowerDxbcToIr(allocator, &mod);
    defer ir_mod.deinit(allocator);

    _ = try ir.optimize(allocator, &ir_mod);

    const spv = try emitSpirv(allocator, &ir_mod);
    defer allocator.free(spv);

    try validateWithSpirvVal(allocator, spv, "cs_structured_loop");
}

test "Emit & spirv-val validate Pixel Shader (sample_l, sample_b, sample_d, sample_c, sample_c_lz, ld, resinfo)" {
    const dxbc = @import("dxbc.zig");
    const allocator = std.testing.allocator;
    var words: std.ArrayList(u32) = .empty;
    defer words.deinit(allocator);

    // dcl_temps 10
    try words.append(allocator, dxbc.encodeOpcodeToken(.dcl_temps, 2, 0));
    try words.append(allocator, 10);

    // dcl_resource_texture2d t0, t1
    inline for ([_]u32{ 0, 1 }) |slot| {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendSlotOperand(&words, allocator, .resource, slot);
        try words.append(allocator, 0x5555);
        words.items[s] = dxbc.encodeOpcodeToken(.dcl_resource, @intCast(words.items.len - s), @intFromEnum(dxbc.ResourceDim.texture2d));
    }

    // dcl_sampler s0, s1
    inline for ([_]u32{ 0, 1 }) |slot| {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendSlotOperand(&words, allocator, .sampler, slot);
        words.items[s] = dxbc.encodeOpcodeToken(.dcl_sampler, @intCast(words.items.len - s), 0);
    }

    // sample_l r0, v0, t0, s0, v0.z
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, 0, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .input, 0, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendSlotOperand(&words, allocator, .resource, 0);
        try dxbc.appendSlotOperand(&words, allocator, .sampler, 0);
        try dxbc.appendSrcReg(&words, allocator, .input, 0, dxbc.packSwizzle(2, 2, 2, 2), false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.sample_l, @intCast(words.items.len - s), 0);
    }

    // sample_b r1, v0, t0, s0, v0.w
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, 1, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .input, 0, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendSlotOperand(&words, allocator, .resource, 0);
        try dxbc.appendSlotOperand(&words, allocator, .sampler, 0);
        try dxbc.appendSrcReg(&words, allocator, .input, 0, dxbc.packSwizzle(3, 3, 3, 3), false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.sample_b, @intCast(words.items.len - s), 0);
    }

    // sample_d r2, v0, t0, s0, v1, v1
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, 2, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .input, 0, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendSlotOperand(&words, allocator, .resource, 0);
        try dxbc.appendSlotOperand(&words, allocator, .sampler, 0);
        try dxbc.appendSrcReg(&words, allocator, .input, 1, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendSrcReg(&words, allocator, .input, 1, dxbc.packSwizzle(2, 3, 0, 1), false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.sample_d, @intCast(words.items.len - s), 0);
    }

    // sample_c r3, v0, t1, s1, v0.z
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, 3, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .input, 0, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendSlotOperand(&words, allocator, .resource, 1);
        try dxbc.appendSlotOperand(&words, allocator, .sampler, 1);
        try dxbc.appendSrcReg(&words, allocator, .input, 0, dxbc.packSwizzle(2, 2, 2, 2), false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.sample_c, @intCast(words.items.len - s), 0);
    }

    // sample_c_lz r4, v0, t1, s1, v0.w
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, 4, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .input, 0, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendSlotOperand(&words, allocator, .resource, 1);
        try dxbc.appendSlotOperand(&words, allocator, .sampler, 1);
        try dxbc.appendSrcReg(&words, allocator, .input, 0, dxbc.packSwizzle(3, 3, 3, 3), false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.sample_c_lz, @intCast(words.items.len - s), 0);
    }

    // ftoi r5, v0; ld r6, r5, t0
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, 5, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .input, 0, dxbc.SWIZZLE_XYZW, false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.ftoi, @intCast(words.items.len - s), 0);
    }
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, 6, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .temp, 5, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendSlotOperand(&words, allocator, .resource, 0);
        words.items[s] = dxbc.encodeOpcodeToken(.ld, @intCast(words.items.len - s), 0);
    }

    // resinfo (float), resinfo_rcpFloat, resinfo_uint
    inline for (.{ .{ 7, 0 }, .{ 8, 1 }, .{ 9, 2 } }) |pair| {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, pair[0], 0xF);
        try dxbc.appendImm1u(&words, allocator, 0);
        try dxbc.appendSlotOperand(&words, allocator, .resource, 0);
        words.items[s] = dxbc.encodeOpcodeToken(.resinfo, @intCast(words.items.len - s), pair[1]);
    }

    // utof r9, r9 (convert uint resinfo result to float before accumulating)
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, 9, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .temp, 9, dxbc.SWIZZLE_XYZW, false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.utof, @intCast(words.items.len - s), 0);
    }

    // Accumulate r0 + r1 + r2 + r3 + r4 + r6 + r7 + r8 + r9 into r0
    inline for ([_]u32{ 1, 2, 3, 4, 6, 7, 8, 9 }) |reg| {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, 0, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .temp, 0, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendSrcReg(&words, allocator, .temp, reg, dxbc.SWIZZLE_XYZW, false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.add, @intCast(words.items.len - s), 0);
    }

    // mov o0, r0; ret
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
        &.{
            .{ .semantic_name = "TEXCOORD", .semantic_index = 0, .register = 0 },
            .{ .semantic_name = "TEXCOORD", .semantic_index = 1, .register = 1 },
        },
        &.{.{ .semantic_name = "SV_Target", .system_value_type = .target, .register = 0 }},
        words.items,
    );
    defer allocator.free(bin);

    var mod = try dxbc.decodeModule(allocator, bin);
    defer mod.deinit(allocator);
    var ir_mod = try ir.lowerDxbcToIr(allocator, &mod);
    defer ir_mod.deinit(allocator);
    _ = try ir.optimize(allocator, &ir_mod);

    const spv = try emitSpirv(allocator, &ir_mod);
    defer allocator.free(spv);
    try validateWithSpirvVal(allocator, spv, "ps_tex_sampling_suite");
}

test "Emit & spirv-val validate Pixel Shader (discard_nz, discard_z, coarse/fine derivatives)" {
    const dxbc = @import("dxbc.zig");
    const allocator = std.testing.allocator;
    var words: std.ArrayList(u32) = .empty;
    defer words.deinit(allocator);

    try words.append(allocator, dxbc.encodeOpcodeToken(.dcl_temps, 2, 0));
    try words.append(allocator, 7);

    // lt r0.x, v0.w, l(0.5); discard_nz r0.x
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, 0, 0x1);
        try dxbc.appendSrcReg(&words, allocator, .input, 0, dxbc.packSwizzle(3, 3, 3, 3), false, false);
        try dxbc.appendImm1f(&words, allocator, 0.5);
        words.items[s] = dxbc.encodeOpcodeToken(.lt, @intCast(words.items.len - s), 0);
    }
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendSrcReg(&words, allocator, .temp, 0, dxbc.packSwizzle(0, 0, 0, 0), false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.discard, @intCast(words.items.len - s), 1 << 7);
    }

    // discard_z v0.z
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendSrcReg(&words, allocator, .input, 0, dxbc.packSwizzle(2, 2, 2, 2), false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.discard, @intCast(words.items.len - s), 0);
    }

    // All 6 derivative ops: deriv_rtx/y, coarse, fine
    const deriv_ops = [_]dxbc.Opcode{
        .deriv_rtx,
        .deriv_rtx_coarse,
        .deriv_rtx_fine,
        .deriv_rty,
        .deriv_rty_coarse,
        .deriv_rty_fine,
    };
    for (deriv_ops, 0..) |op, i| {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, @intCast(1 + i), 0xF);
        try dxbc.appendSrcReg(&words, allocator, .input, 0, dxbc.SWIZZLE_XYZW, false, false);
        words.items[s] = dxbc.encodeOpcodeToken(op, @intCast(words.items.len - s), 0);
    }

    // Sum r1..r6 into r1
    inline for ([_]u32{ 2, 3, 4, 5, 6 }) |reg| {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, 1, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .temp, 1, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendSrcReg(&words, allocator, .temp, reg, dxbc.SWIZZLE_XYZW, false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.add, @intCast(words.items.len - s), 0);
    }

    // mov o0, r1; ret
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .output, 0, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .temp, 1, dxbc.SWIZZLE_XYZW, false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(words.items.len - s), 0);
    }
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

    var mod = try dxbc.decodeModule(allocator, bin);
    defer mod.deinit(allocator);
    var ir_mod = try ir.lowerDxbcToIr(allocator, &mod);
    defer ir_mod.deinit(allocator);
    _ = try ir.optimize(allocator, &ir_mod);

    const spv = try emitSpirv(allocator, &ir_mod);
    defer allocator.free(spv);
    try validateWithSpirvVal(allocator, spv, "ps_discard_derivatives");
}

test "Emit & spirv-val validate Compute Shader (integer, bitwise, conversions, comparisons, min/max, ld_raw/store_raw)" {
    const dxbc = @import("dxbc.zig");
    const allocator = std.testing.allocator;
    var words: std.ArrayList(u32) = .empty;
    defer words.deinit(allocator);

    // dcl_thread_group 32, 1, 1
    try words.append(allocator, dxbc.encodeOpcodeToken(.dcl_thread_group, 4, 0));
    try words.appendSlice(allocator, &.{ 32, 1, 1 });

    // dcl_temps 12
    try words.append(allocator, dxbc.encodeOpcodeToken(.dcl_temps, 2, 0));
    try words.append(allocator, 12);

    // dcl_resource_raw t0; dcl_uav_raw u0
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendSlotOperand(&words, allocator, .resource, 0);
        words.items[s] = dxbc.encodeOpcodeToken(.dcl_resource_raw, @intCast(words.items.len - s), 0);
    }
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendSlotOperand(&words, allocator, .unordered_access_view, 0);
        words.items[s] = dxbc.encodeOpcodeToken(.dcl_uav_raw, @intCast(words.items.len - s), 0);
    }

    // ld_raw r0, vThreadID.x, t0
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, 0, 0xF);
        try dxbc.appendSpecialSrc(&words, allocator, .input_thread_id, dxbc.packSwizzle(0, 0, 0, 0));
        try dxbc.appendSlotOperand(&words, allocator, .resource, 0);
        words.items[s] = dxbc.encodeOpcodeToken(.ld_raw, @intCast(words.items.len - s), 0);
    }

    // ftoi r1, r0; ftou r2, r0; itof r3, r1; utof r4, r2
    inline for (.{
        .{ dxbc.Opcode.ftoi, 1, 0 },
        .{ dxbc.Opcode.ftou, 2, 0 },
        .{ dxbc.Opcode.itof, 3, 1 },
        .{ dxbc.Opcode.utof, 4, 2 },
    }) |cfg| {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, cfg[1], 0xF);
        try dxbc.appendSrcReg(&words, allocator, .temp, cfg[2], dxbc.SWIZZLE_XYZW, false, false);
        words.items[s] = dxbc.encodeOpcodeToken(cfg[0], @intCast(words.items.len - s), 0);
    }

    // iadd r5, r1, -r2 (integer subtract via neg modifier!)
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, 5, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .temp, 1, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendSrcReg(&words, allocator, .temp, 2, dxbc.SWIZZLE_XYZW, true, false);
        words.items[s] = dxbc.encodeOpcodeToken(.iadd, @intCast(words.items.len - s), 0);
    }

    // imul r6, r7, r1, r5 (both hi and lo)
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, 6, 0xF);
        try dxbc.appendDstReg(&words, allocator, .temp, 7, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .temp, 1, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendSrcReg(&words, allocator, .temp, 5, dxbc.SWIZZLE_XYZW, false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.imul, @intCast(words.items.len - s), 0);
    }

    // umul r8, r9, r2, r7 (both hi and lo)
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, 8, 0xF);
        try dxbc.appendDstReg(&words, allocator, .temp, 9, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .temp, 2, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendSrcReg(&words, allocator, .temp, 7, dxbc.SWIZZLE_XYZW, false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.umul, @intCast(words.items.len - s), 0);
    }

    // udiv r10, r11, r9, l(3, 5, 7, 11) (both quot and rem)
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, 10, 0xF);
        try dxbc.appendDstReg(&words, allocator, .temp, 11, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .temp, 9, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendImm4u(&words, allocator, .{ 3, 5, 7, 11 });
        words.items[s] = dxbc.encodeOpcodeToken(.udiv, @intCast(words.items.len - s), 0);
    }

    // Shifts, bitwise, unary not/ineg, comparisons, min/max folded into r6
    const bin_int_ops = [_]dxbc.Opcode{
        .ishl,
        .ishr,
        .ushr,
        .and_op,
        .or_op,
        .xor_op,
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
    };
    for (bin_int_ops) |op| {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, 5, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .temp, 6, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendSrcReg(&words, allocator, .temp, 10, dxbc.SWIZZLE_XYZW, false, false);
        words.items[s] = dxbc.encodeOpcodeToken(op, @intCast(words.items.len - s), 0);

        const s2 = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, 6, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .temp, 6, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendSrcReg(&words, allocator, .temp, 5, dxbc.SWIZZLE_XYZW, false, false);
        words.items[s2] = dxbc.encodeOpcodeToken(.xor_op, @intCast(words.items.len - s2), 0);
    }

    // not r6, r6; ineg r6, r6; iadd r6, r6, r8; iadd r6, r6, r11
    inline for ([_]dxbc.Opcode{ .not_op, .ineg }) |op| {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, 6, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .temp, 6, dxbc.SWIZZLE_XYZW, false, false);
        words.items[s] = dxbc.encodeOpcodeToken(op, @intCast(words.items.len - s), 0);
    }
    inline for ([_]u32{ 3, 4, 8, 11 }) |reg| {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, 6, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .temp, 6, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendSrcReg(&words, allocator, .temp, reg, dxbc.SWIZZLE_XYZW, false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.iadd, @intCast(words.items.len - s), 0);
    }

    // store_raw u0.xyzw, vThreadID.x, r6.xyzw
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .unordered_access_view, 0, 0xF);
        try dxbc.appendSpecialSrc(&words, allocator, .input_thread_id, dxbc.packSwizzle(0, 0, 0, 0));
        try dxbc.appendSrcReg(&words, allocator, .temp, 6, dxbc.SWIZZLE_XYZW, false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.store_raw, @intCast(words.items.len - s), 0);
    }
    try words.append(allocator, dxbc.encodeOpcodeToken(.ret, 1, 0));

    const bin = try dxbc.buildTestDxbc(allocator, .compute, 5, 0, &.{}, &.{}, words.items);
    defer allocator.free(bin);

    var mod = try dxbc.decodeModule(allocator, bin);
    defer mod.deinit(allocator);
    var ir_mod = try ir.lowerDxbcToIr(allocator, &mod);
    defer ir_mod.deinit(allocator);
    _ = try ir.optimize(allocator, &ir_mod);

    const spv = try emitSpirv(allocator, &ir_mod);
    defer allocator.free(spv);
    try validateWithSpirvVal(allocator, spv, "cs_int_bitwise_raw");
}

test "Emit & spirv-val validate Pixel Shader (movc, sincos, log, exp, frc, round_ne/ni/pi/z, div, rcp, float compares)" {
    const dxbc = @import("dxbc.zig");
    const allocator = std.testing.allocator;
    var words: std.ArrayList(u32) = .empty;
    defer words.deinit(allocator);

    try words.append(allocator, dxbc.encodeOpcodeToken(.dcl_temps, 2, 0));
    try words.append(allocator, 12);

    // sincos r0, r1, v0
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, 0, 0xF);
        try dxbc.appendDstReg(&words, allocator, .temp, 1, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .input, 0, dxbc.SWIZZLE_XYZW, false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.sincos, @intCast(words.items.len - s), 0);
    }

    // sincos null, r2, v1 (single-output cosine with null sin dest)
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendNullDst(&words, allocator);
        try dxbc.appendDstReg(&words, allocator, .temp, 2, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .input, 1, dxbc.SWIZZLE_XYZW, false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.sincos, @intCast(words.items.len - s), 0);
    }

    // Unary math ops: log, exp, frc, round_ne, round_ni, round_pi, round_z, rcp
    const unary_ops = [_]struct { op: dxbc.Opcode, dst: u32 }{
        .{ .op = .log, .dst = 3 },
        .{ .op = .exp, .dst = 4 },
        .{ .op = .frc, .dst = 5 },
        .{ .op = .round_ne, .dst = 6 },
        .{ .op = .round_ni, .dst = 7 },
        .{ .op = .round_pi, .dst = 8 },
        .{ .op = .round_z, .dst = 9 },
        .{ .op = .rcp, .dst = 10 },
    };
    for (unary_ops) |u| {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, u.dst, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .input, 0, dxbc.SWIZZLE_XYZW, false, true);
        words.items[s] = dxbc.encodeOpcodeToken(u.op, @intCast(words.items.len - s), 0);
    }

    // div r11, r0, r1
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, 11, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .temp, 0, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendSrcReg(&words, allocator, .temp, 1, dxbc.SWIZZLE_XYZW, false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.div, @intCast(words.items.len - s), 0);
    }

    // Float comparisons (eq, ne, lt, ge) + movc selection chain
    inline for (.{
        .{ dxbc.Opcode.eq, 2, 3 },
        .{ dxbc.Opcode.ne, 4, 5 },
        .{ dxbc.Opcode.lt, 6, 7 },
        .{ dxbc.Opcode.ge, 8, 9 },
    }) |cfg| {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, 0, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .temp, cfg[1], dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendSrcReg(&words, allocator, .temp, cfg[2], dxbc.SWIZZLE_XYZW, false, false);
        words.items[s] = dxbc.encodeOpcodeToken(cfg[0], @intCast(words.items.len - s), 0);

        const sm = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, 11, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .temp, 0, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendSrcReg(&words, allocator, .temp, cfg[1], dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendSrcReg(&words, allocator, .temp, 11, dxbc.SWIZZLE_XYZW, false, false);
        words.items[sm] = dxbc.encodeOpcodeToken(.movc, @intCast(words.items.len - sm), 0);
    }

    // add r11, r11, r10; mov_sat o0, r11; ret
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, 11, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .temp, 11, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendSrcReg(&words, allocator, .temp, 10, dxbc.SWIZZLE_XYZW, false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.add, @intCast(words.items.len - s), 0);
    }
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .output, 0, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .temp, 11, dxbc.SWIZZLE_XYZW, false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.mov, @intCast(words.items.len - s), 1 << 2);
    }
    try words.append(allocator, dxbc.encodeOpcodeToken(.ret, 1, 0));

    const bin = try dxbc.buildTestDxbc(
        allocator,
        .pixel,
        5,
        0,
        &.{
            .{ .semantic_name = "TEXCOORD", .semantic_index = 0, .register = 0 },
            .{ .semantic_name = "TEXCOORD", .semantic_index = 1, .register = 1 },
        },
        &.{.{ .semantic_name = "SV_Target", .system_value_type = .target, .register = 0 }},
        words.items,
    );
    defer allocator.free(bin);

    var mod = try dxbc.decodeModule(allocator, bin);
    defer mod.deinit(allocator);
    var ir_mod = try ir.lowerDxbcToIr(allocator, &mod);
    defer ir_mod.deinit(allocator);
    _ = try ir.optimize(allocator, &ir_mod);

    const spv = try emitSpirv(allocator, &ir_mod);
    defer allocator.free(spv);
    try validateWithSpirvVal(allocator, spv, "ps_math_movc_sincos");
}

test "Emit & spirv-val validate Vertex Shader (explicit-LOD texture sample/dref/ld/resinfo + imad/umad + retc)" {
    const dxbc = @import("dxbc.zig");
    const allocator = std.testing.allocator;
    var words: std.ArrayList(u32) = .empty;
    defer words.deinit(allocator);

    try words.append(allocator, dxbc.encodeOpcodeToken(.dcl_temps, 2, 0));
    try words.append(allocator, 6);

    // dcl_resource_texture2d t0; dcl_sampler s0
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

    // sample_l r0, v0, t0, s0, l(1.0)
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, 0, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .input, 0, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendSlotOperand(&words, allocator, .resource, 0);
        try dxbc.appendSlotOperand(&words, allocator, .sampler, 0);
        try dxbc.appendImm1f(&words, allocator, 1.0);
        words.items[s] = dxbc.encodeOpcodeToken(.sample_l, @intCast(words.items.len - s), 0);
    }

    // sample_b r1, v0, t0, s0, l(0.5) (non-fragment explicit-LOD fallback)
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, 1, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .input, 0, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendSlotOperand(&words, allocator, .resource, 0);
        try dxbc.appendSlotOperand(&words, allocator, .sampler, 0);
        try dxbc.appendImm1f(&words, allocator, 0.5);
        words.items[s] = dxbc.encodeOpcodeToken(.sample_b, @intCast(words.items.len - s), 0);
    }

    // sample_c r2, v0, t0, s0, l(0.5) (non-fragment DrefExplicitLod fallback)
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, 2, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .input, 0, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendSlotOperand(&words, allocator, .resource, 0);
        try dxbc.appendSlotOperand(&words, allocator, .sampler, 0);
        try dxbc.appendImm1f(&words, allocator, 0.5);
        words.items[s] = dxbc.encodeOpcodeToken(.sample_c, @intCast(words.items.len - s), 0);
    }

    // ftoi r3, r0; imad r4, r3, l(2, 2, 2, 2), l(1, 1, 1, 1); umad r5, r4, l(3, 3, 3, 3), r3; itof r5, r5
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, 3, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .temp, 0, dxbc.SWIZZLE_XYZW, false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.ftoi, @intCast(words.items.len - s), 0);
    }
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, 4, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .temp, 3, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendImm4i(&words, allocator, .{ 2, 2, 2, 2 });
        try dxbc.appendImm4i(&words, allocator, .{ 1, 1, 1, 1 });
        words.items[s] = dxbc.encodeOpcodeToken(.imad, @intCast(words.items.len - s), 0);
    }
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, 5, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .temp, 4, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendImm4u(&words, allocator, .{ 3, 3, 3, 3 });
        try dxbc.appendSrcReg(&words, allocator, .temp, 3, dxbc.SWIZZLE_XYZW, false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.umad, @intCast(words.items.len - s), 0);
    }
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, 5, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .temp, 5, dxbc.SWIZZLE_XYZW, false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.itof, @intCast(words.items.len - s), 0);
    }

    // add r0, r0, r1; add r0, r0, r2; add o0, r0, r5; retc_nz v0.w; ret
    inline for ([_]u32{ 1, 2 }) |reg| {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .temp, 0, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .temp, 0, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendSrcReg(&words, allocator, .temp, reg, dxbc.SWIZZLE_XYZW, false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.add, @intCast(words.items.len - s), 0);
    }
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendDstReg(&words, allocator, .output, 0, 0xF);
        try dxbc.appendSrcReg(&words, allocator, .temp, 0, dxbc.SWIZZLE_XYZW, false, false);
        try dxbc.appendSrcReg(&words, allocator, .temp, 5, dxbc.SWIZZLE_XYZW, false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.add, @intCast(words.items.len - s), 0);
    }
    {
        const s = words.items.len;
        try words.append(allocator, 0);
        try dxbc.appendSrcReg(&words, allocator, .input, 0, dxbc.packSwizzle(3, 3, 3, 3), false, false);
        words.items[s] = dxbc.encodeOpcodeToken(.retc, @intCast(words.items.len - s), 1 << 7);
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

    var mod = try dxbc.decodeModule(allocator, bin);
    defer mod.deinit(allocator);
    var ir_mod = try ir.lowerDxbcToIr(allocator, &mod);
    defer ir_mod.deinit(allocator);
    _ = try ir.optimize(allocator, &ir_mod);

    const spv = try emitSpirv(allocator, &ir_mod);
    defer allocator.free(spv);
    try validateWithSpirvVal(allocator, spv, "vs_tex_imad_retc");
}
