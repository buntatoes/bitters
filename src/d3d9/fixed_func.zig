// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Direct3D 9 / 8 fixed-function pipeline shader generator lowering standard FVF
// combinations (XYZ/XYZRHW, DIFFUSE, TEX1, WVP transform in cb0) into Bitters
// SSA IR -> SPIR-V 1.6 and matching input layouts.

const std = @import("std");
const ir = @import("../shader/ir.zig");
const spirv = @import("../shader/spirv.zig");
const simd_hash = @import("../simd/hash.zig");
const d3d11_types = @import("../d3d11/types.zig");
const res = @import("../d3d11/resources.zig");
const d3d9 = @import("types.zig");

pub const FvfKey = packed struct(u32) {
    is_rhw: bool = false,
    has_diffuse: bool = false,
    has_tex1: bool = false,
    has_texture_bound: bool = false,
    _pad: u28 = 0,

    pub fn fromFvf(fvf: u32, texture_bound: bool) FvfKey {
        const pos = fvf & d3d9.D3DFVF.POSITION_MASK;
        const tex_count = (fvf & d3d9.D3DFVF.TEXCOUNT_MASK) >> d3d9.D3DFVF.TEXCOUNT_SHIFT;
        return .{
            .is_rhw = (pos == d3d9.D3DFVF.XYZRHW),
            .has_diffuse = (fvf & d3d9.D3DFVF.DIFFUSE) != 0,
            .has_tex1 = tex_count >= 1,
            .has_texture_bound = texture_bound and tex_count >= 1,
        };
    }

    pub fn raw(self: FvfKey) u32 {
        return @bitCast(self);
    }
};

/// Generates a SPIR-V 1.6 fixed-function vertex shader for `key`.
/// Constant buffer `cb0` layout:
/// - `cb0[0..3]`: transposed World * View * Projection matrix rows (for XYZ)
/// - `cb0[4]`: viewport transform params `(2.0 / vp_w, -2.0 / vp_h, vp_x, vp_y)` (for XYZRHW)
/// Vertex input locations:
/// - location 0: POSITION (`vec4f`, padded by Vulkan vertex fetch for XYZ)
/// - location 1: COLOR0 (diffuse, when `has_diffuse`)
/// - location 2: TEXCOORD0 (UV, when `has_tex1`)
/// Outputs:
/// - `gl_Position` (builtin `.position`)
/// - location 0: COLOR0 (`vec4f`)
/// - location 2: TEXCOORD0 (`vec4f`, when `has_tex1`)
pub fn generateFixedFuncVsSpirv(allocator: std.mem.Allocator, key: FvfKey) ![]u32 {
    var mod = ir.IrModule{ .stage = .vertex };
    defer mod.deinit(allocator);

    const blk = try mod.addBlock(allocator);

    // Input 0: POSITION at location 0
    // Resurrecting 2002 fixed-function vertex math in SPIR-V 1.6 because nostalgia refuses to fucking die.
    const in_pos_idx: u32 = @intCast(mod.io_vars.items.len);
    try mod.io_vars.append(allocator, .{
        .register = 0,
        .direction = .input,
        .location = 0,
        .builtin = .none,
        .ty = ir.Type.vec4f,
        .semantic_name = "POSITION",
        .semantic_index = 0,
    });

    var in_col_idx: ?u32 = null;
    if (key.has_diffuse) {
        in_col_idx = @intCast(mod.io_vars.items.len);
        try mod.io_vars.append(allocator, .{
            .register = 1,
            .direction = .input,
            .location = 1,
            .builtin = .none,
            .ty = ir.Type.vec4f,
            .semantic_name = "COLOR",
            .semantic_index = 0,
        });
    }

    var in_uv_idx: ?u32 = null;
    if (key.has_tex1) {
        in_uv_idx = @intCast(mod.io_vars.items.len);
        try mod.io_vars.append(allocator, .{
            .register = 2,
            .direction = .input,
            .location = 2,
            .builtin = .none,
            .ty = ir.Type.vec4f,
            .semantic_name = "TEXCOORD",
            .semantic_index = 0,
        });
    }

    // Output 0: SV_Position
    const out_pos_idx: u32 = @intCast(mod.io_vars.items.len);
    try mod.io_vars.append(allocator, .{
        .register = 0,
        .direction = .output,
        .location = 0,
        .builtin = .position,
        .ty = ir.Type.vec4f,
        .semantic_name = "SV_Position",
        .semantic_index = 0,
    });

    // Output 1: COLOR0 at location 0
    const out_col_idx: u32 = @intCast(mod.io_vars.items.len);
    try mod.io_vars.append(allocator, .{
        .register = 1,
        .direction = .output,
        .location = 0,
        .builtin = .none,
        .ty = ir.Type.vec4f,
        .semantic_name = "COLOR",
        .semantic_index = 0,
    });

    // Output 2: TEXCOORD0 at location 2 (if has_tex1)
    var out_uv_idx: ?u32 = null;
    if (key.has_tex1) {
        out_uv_idx = @intCast(mod.io_vars.items.len);
        try mod.io_vars.append(allocator, .{
            .register = 2,
            .direction = .output,
            .location = 2,
            .builtin = .none,
            .ty = ir.Type.vec4f,
            .semantic_name = "TEXCOORD",
            .semantic_index = 0,
        });
    }

    // Bind cb0 (5 vec4s: WVP rows 0..3 + viewport params at slot 4)
    const cb0_idx: u32 = @intCast(mod.bindings.items.len);
    try mod.bindings.append(allocator, .{
        .kind = .uniform_buffer,
        .d3d_slot = 0,
        .set = 0,
        .binding = ir.BindingBase.cbuffer + 0,
        .cbuffer_vec4_count = 5,
        .stride_bytes = 16,
    });

    const raw_pos = try mod.emit(allocator, blk, ir.Type.vec4f, .{ .load_input = .{ .io_index = in_pos_idx } });
    const ones = try mod.emit(allocator, blk, ir.Type.vec4f, .{ .const_vec4f = .{ 1.0, 1.0, 1.0, 1.0 } });

    const out_pos = if (key.is_rhw) blk_rhw: {
        // Screen-space XYZRHW -> NDC:
        // cb0[4] = (2/vp_w, -2/vp_h, vp_x, vp_y)
        // ndc.x = (pos.x - vp_x) * (2/vp_w) - 1
        // ndc.y = (pos.y - vp_y) * (-2/vp_h) + 1
        // ndc.z = pos.z, ndc.w = 1.0
        const vp = try mod.emit(allocator, blk, ir.Type.vec4f, .{
            .load_cbuffer = .{ .binding_index = cb0_idx, .vec4_index = 4 },
        });
        const vp_off = try mod.emit(allocator, blk, ir.Type.vec4f, .{
            .swizzle = .{ .src = vp, .swizzle = .{ 2, 3, 2, 3 }, .out_count = 4 },
        });
        const neg_off = try mod.emit(allocator, blk, ir.Type.vec4f, .{ .fneg = vp_off });
        const shifted = try mod.emit(allocator, blk, ir.Type.vec4f, .{ .fadd = .{ .lhs = raw_pos, .rhs = neg_off } });
        const vp_scale = try mod.emit(allocator, blk, ir.Type.vec4f, .{
            .swizzle = .{ .src = vp, .swizzle = .{ 0, 1, 0, 1 }, .out_count = 4 },
        });
        const ndc_bias = try mod.emit(allocator, blk, ir.Type.vec4f, .{ .const_vec4f = .{ -1.0, 1.0, 0.0, 0.0 } });
        const scaled_xy = try mod.emit(allocator, blk, ir.Type.vec4f, .{
            .fmad = .{ .a = shifted, .b = vp_scale, .c = ndc_bias },
        });
        // Combine xy from scaled_xy, z from raw_pos, w = 1.0
        const with_z = try mod.emit(allocator, blk, ir.Type.vec4f, .{
            .write_mask_merge = .{ .dst = scaled_xy, .src = raw_pos, .mask = 0b0100 },
        });
        break :blk_rhw try mod.emit(allocator, blk, ir.Type.vec4f, .{
            .write_mask_merge = .{ .dst = with_z, .src = ones, .mask = 0b1000 },
        });
    } else blk_xyz: {
        // Force pos.w = 1.0 before multiplying by WVP matrix in cb0[0..3].
        const pos4 = try mod.emit(allocator, blk, ir.Type.vec4f, .{
            .write_mask_merge = .{ .dst = raw_pos, .src = ones, .mask = 0b1000 },
        });
        var acc = ones;
        for (0..4) |row| {
            const mrow = try mod.emit(allocator, blk, ir.Type.vec4f, .{
                .load_cbuffer = .{ .binding_index = cb0_idx, .vec4_index = @intCast(row) },
            });
            const d = try mod.emit(allocator, blk, ir.Type.f32_ty, .{ .dp4 = .{ .lhs = pos4, .rhs = mrow } });
            const splat = try mod.emit(allocator, blk, ir.Type.vec4f, .{ .splat_f32_to_vec4 = d });
            acc = try mod.emit(allocator, blk, ir.Type.vec4f, .{
                .write_mask_merge = .{ .dst = acc, .src = splat, .mask = @as(u4, 1) << @intCast(row) },
            });
        }
        break :blk_xyz acc;
    };

    _ = try mod.emit(allocator, blk, ir.Type.void_ty, .{
        .store_output = .{ .io_index = out_pos_idx, .value = out_pos },
    });

    const out_col = if (in_col_idx) |ci|
        try mod.emit(allocator, blk, ir.Type.vec4f, .{ .load_input = .{ .io_index = ci } })
    else
        ones;
    _ = try mod.emit(allocator, blk, ir.Type.void_ty, .{
        .store_output = .{ .io_index = out_col_idx, .value = out_col },
    });

    if (in_uv_idx) |ui| {
        const uv = try mod.emit(allocator, blk, ir.Type.vec4f, .{ .load_input = .{ .io_index = ui } });
        _ = try mod.emit(allocator, blk, ir.Type.void_ty, .{
            .store_output = .{ .io_index = out_uv_idx.?, .value = uv },
        });
    }

    mod.blocks.items[blk].terminator = .ret;
    return spirv.emitSpirv(allocator, &mod);
}

/// Generates a SPIR-V 1.6 fixed-function pixel shader for `key`.
/// - Always reads COLOR0 at location 0
/// - When `has_texture_bound`, reads TEXCOORD0 at location 2, samples `t0`/`s0`, and multiplies with COLOR0.
pub fn generateFixedFuncPsSpirv(allocator: std.mem.Allocator, key: FvfKey) ![]u32 {
    var mod = ir.IrModule{ .stage = .fragment };
    defer mod.deinit(allocator);

    const blk = try mod.addBlock(allocator);

    const in_col_idx: u32 = @intCast(mod.io_vars.items.len);
    try mod.io_vars.append(allocator, .{
        .register = 0,
        .direction = .input,
        .location = 0,
        .builtin = .none,
        .ty = ir.Type.vec4f,
        .semantic_name = "COLOR",
        .semantic_index = 0,
    });

    const out_col_idx: u32 = @intCast(mod.io_vars.items.len);
    try mod.io_vars.append(allocator, .{
        .register = 0,
        .direction = .output,
        .location = 0,
        .builtin = .frag_color,
        .ty = ir.Type.vec4f,
        .semantic_name = "SV_Target",
        .semantic_index = 0,
    });

    var color = try mod.emit(allocator, blk, ir.Type.vec4f, .{ .load_input = .{ .io_index = in_col_idx } });

    if (key.has_texture_bound) {
        const in_uv_idx: u32 = @intCast(mod.io_vars.items.len);
        try mod.io_vars.append(allocator, .{
            .register = 1,
            .direction = .input,
            .location = 2,
            .builtin = .none,
            .ty = ir.Type.vec4f,
            .semantic_name = "TEXCOORD",
            .semantic_index = 0,
        });

        const tex_b: u32 = @intCast(mod.bindings.items.len);
        try mod.bindings.append(allocator, .{
            .kind = .sampled_image_2d,
            .d3d_slot = 0,
            .set = 0,
            .binding = ir.BindingBase.stageOffset(.fragment) + ir.BindingBase.srv + 0,
        });
        const samp_b: u32 = @intCast(mod.bindings.items.len);
        try mod.bindings.append(allocator, .{
            .kind = .sampler,
            .d3d_slot = 0,
            .set = 0,
            .binding = ir.BindingBase.stageOffset(.fragment) + ir.BindingBase.sampler + 0,
        });

        const uv4 = try mod.emit(allocator, blk, ir.Type.vec4f, .{ .load_input = .{ .io_index = in_uv_idx } });
        const uv2 = try mod.emit(allocator, blk, ir.Type.vec2f, .{
            .swizzle = .{ .src = uv4, .swizzle = .{ 0, 1, 0, 0 }, .out_count = 2 },
        });
        const texel = try mod.emit(allocator, blk, ir.Type.vec4f, .{
            .sample_2d = .{
                .texture_binding = tex_b,
                .sampler_binding = samp_b,
                .coord = uv2,
            },
        });
        color = try mod.emit(allocator, blk, ir.Type.vec4f, .{ .fmul = .{ .lhs = color, .rhs = texel } });
    }

    _ = try mod.emit(allocator, blk, ir.Type.void_ty, .{
        .store_output = .{ .io_index = out_col_idx, .value = color },
    });

    mod.blocks.items[blk].terminator = .ret;
    return spirv.emitSpirv(allocator, &mod);
}

/// Builds a Bitters `res.Shader` populated with precompiled SPIR-V 1.6 words.
pub fn createShaderFromSpirv(kind: res.ShaderKind, spv_words: []u32) ?*res.Shader {
    const sh = std.heap.page_allocator.create(res.Shader) catch return null;
    sh.* = .{
        .kind = kind,
        .blake3_key = simd_hash.hashBytecodeBlake3(std.mem.sliceAsBytes(spv_words)),
        .spirv_ptr = spv_words.ptr,
        .spirv_word_count = spv_words.len,
    };
    return sh;
}

/// Builds a Bitters `res.StateObject` input layout from a D3D9/D3D8 FVF bitmask.
pub fn buildInputLayoutFromFvf(fvf: u32) ?*res.StateObject {
    var elems: [8]res.ResolvedInputElement = @splat(.{});
    var count: u32 = 0;
    var offset: u32 = 0;

    const pos = fvf & d3d9.D3DFVF.POSITION_MASK;
    if (pos == d3d9.D3DFVF.XYZRHW or pos == d3d9.D3DFVF.XYZW) {
        elems[count] = .{ .location = 0, .input_slot = 0, .format = .R32G32B32A32_FLOAT, .byte_offset = offset };
        count += 1;
        offset += 16;
    } else if (pos == d3d9.D3DFVF.XYZ or pos == 0) {
        elems[count] = .{ .location = 0, .input_slot = 0, .format = .R32G32B32_FLOAT, .byte_offset = offset };
        count += 1;
        offset += 12;
    } else if (pos == d3d9.D3DFVF.XYZB1) {
        elems[count] = .{ .location = 0, .input_slot = 0, .format = .R32G32B32_FLOAT, .byte_offset = offset };
        count += 1;
        offset += 16;
    }

    if ((fvf & d3d9.D3DFVF.NORMAL) != 0) {
        offset += 12;
    }
    if ((fvf & d3d9.D3DFVF.PSIZE) != 0) {
        offset += 4;
    }
    if ((fvf & d3d9.D3DFVF.DIFFUSE) != 0) {
        elems[count] = .{ .location = 1, .input_slot = 0, .format = .B8G8R8A8_UNORM, .byte_offset = offset };
        count += 1;
        offset += 4;
    }
    if ((fvf & d3d9.D3DFVF.SPECULAR) != 0) {
        offset += 4;
    }
    const tex_count = (fvf & d3d9.D3DFVF.TEXCOUNT_MASK) >> d3d9.D3DFVF.TEXCOUNT_SHIFT;
    if (tex_count >= 1) {
        elems[count] = .{ .location = 2, .input_slot = 0, .format = .R32G32_FLOAT, .byte_offset = offset };
        count += 1;
    }

    const hash = simd_hash.hashStateBytes(std.mem.sliceAsBytes(elems[0..count]), fvf ^ 0xF0F0_1234);
    const il = res.StateObject.create(.input_layout, hash, count) orelse return null;
    for (0..count) |i| {
        il.input_elements[i] = elems[i];
    }
    return il;
}

/// Builds a Bitters `res.StateObject` input layout from a D3D9 `D3DVERTEXELEMENT9` array.
pub fn buildInputLayoutFromDecl(decl_elems: []const d3d9.D3DVERTEXELEMENT9) ?*res.StateObject {
    const n = @min(decl_elems.len, 16);
    var resolved: [16]res.ResolvedInputElement = @splat(.{});
    var count: u32 = 0;
    for (0..n) |i| {
        const e = decl_elems[i];
        if (e.isEnd()) break;
        const dt: d3d9.D3DDECLTYPE = @enumFromInt(e.Type);
        resolved[count] = .{
            .location = count,
            .input_slot = @min(e.Stream, 15),
            .format = d3d9.declTypeToDxgiFormat(dt),
            .byte_offset = e.Offset,
            .instance_step = 0,
        };
        count += 1;
    }
    const hash = simd_hash.hashStateBytes(std.mem.sliceAsBytes(resolved[0..count]), 0xDEC1_0009);
    const il = res.StateObject.create(.input_layout, hash, count) orelse return null;
    for (0..count) |i| {
        il.input_elements[i] = resolved[i];
    }
    return il;
}

/// Keeps a small cached table of fixed-function VS/PS `res.Shader` pairs keyed by `FvfKey`.
pub const FixedFuncCache = struct {
    const Entry = struct {
        key: u32 = 0,
        used: bool = false,
        vs: ?*res.Shader = null,
        ps: ?*res.Shader = null,
    };

    entries: [16]Entry = @splat(.{}),

    pub fn deinit(self: *FixedFuncCache) void {
        for (&self.entries) |*e| {
            if (e.vs) |v| _ = res.Shader.release(v);
            if (e.ps) |p| _ = res.Shader.release(p);
            e.* = .{};
        }
    }

    pub fn getOrCreate(self: *FixedFuncCache, key: FvfKey) ?struct { vs: *res.Shader, ps: *res.Shader } {
        const raw_k = key.raw();
        for (&self.entries) |*e| {
            if (e.used and e.key == raw_k) {
                return .{ .vs = e.vs.?, .ps = e.ps.? };
            }
        }
        const vs_spv = generateFixedFuncVsSpirv(std.heap.page_allocator, key) catch return null;
        const vs_sh = createShaderFromSpirv(.vertex, vs_spv) orelse {
            std.heap.page_allocator.free(vs_spv);
            return null;
        };
        const ps_spv = generateFixedFuncPsSpirv(std.heap.page_allocator, key) catch {
            _ = res.Shader.release(vs_sh);
            return null;
        };
        const ps_sh = createShaderFromSpirv(.pixel, ps_spv) orelse {
            std.heap.page_allocator.free(ps_spv);
            _ = res.Shader.release(vs_sh);
            return null;
        };

        for (&self.entries) |*e| {
            if (!e.used) {
                e.* = .{ .key = raw_k, .used = true, .vs = vs_sh, .ps = ps_sh };
                return .{ .vs = vs_sh, .ps = ps_sh };
            }
        }
        // Evict slot 0 if cache full.
        if (self.entries[0].vs) |old| _ = res.Shader.release(old);
        if (self.entries[0].ps) |old| _ = res.Shader.release(old);
        self.entries[0] = .{ .key = raw_k, .used = true, .vs = vs_sh, .ps = ps_sh };
        return .{ .vs = vs_sh, .ps = ps_sh };
    }
};

// Keep d3d11_types referenced cleanly if needed for future extensions.
comptime {
    _ = d3d11_types;
}

test "Fixed-function FVF vertex & pixel shaders validate with spirv-val" {
    const allocator = std.testing.allocator;
    const cases = [_]struct { fvf: u32, tex: bool, tag: []const u8 }{
        .{ .fvf = d3d9.D3DFVF.XYZ | d3d9.D3DFVF.DIFFUSE, .tex = false, .tag = "ff_xyz_diffuse" },
        .{ .fvf = d3d9.D3DFVF.XYZ | d3d9.D3DFVF.DIFFUSE | d3d9.D3DFVF.TEX1, .tex = true, .tag = "ff_xyz_diff_tex1" },
        .{ .fvf = d3d9.D3DFVF.XYZRHW | d3d9.D3DFVF.DIFFUSE, .tex = false, .tag = "ff_rhw_diffuse" },
        .{ .fvf = d3d9.D3DFVF.XYZRHW | d3d9.D3DFVF.TEX1, .tex = true, .tag = "ff_rhw_tex1" },
    };

    for (cases) |c| {
        const key = FvfKey.fromFvf(c.fvf, c.tex);
        const vs = try generateFixedFuncVsSpirv(allocator, key);
        defer allocator.free(vs);
        try spirv.validateWithSpirvVal(allocator, vs, c.tag);

        const ps = try generateFixedFuncPsSpirv(allocator, key);
        defer allocator.free(ps);
        try spirv.validateWithSpirvVal(allocator, ps, c.tag);

        const il = buildInputLayoutFromFvf(c.fvf) orelse return error.OutOfMemory;
        defer _ = res.StateObject.release(il);
        try std.testing.expect(il.element_count >= 1);
    }
}
