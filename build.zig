// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes

const std = @import("std");
const builtin = @import("builtin");

const PeDllSpec = struct {
    name: []const u8,
    src: []const u8,
    out_file: []const u8,
    def_file: ?[]const u8 = null,
};

const pe_dlls = [_]PeDllSpec{
    .{ .name = "dxgi", .src = "src/dxgi/dllmain.zig", .out_file = "dxgi.dll" },
    .{ .name = "d3d12", .src = "src/d3d12/dllmain.zig", .out_file = "d3d12.dll", .def_file = "src/d3d12/d3d12.def" },
    .{ .name = "d3d12core", .src = "src/d3d12/core_dllmain.zig", .out_file = "d3d12core.dll" },
    .{ .name = "d3d11", .src = "src/d3d11/dllmain.zig", .out_file = "d3d11.dll" },
    .{ .name = "d3d10core", .src = "src/d3d10/dllmain.zig", .out_file = "d3d10core.dll" },
    .{ .name = "d3d9", .src = "src/d3d9/dllmain.zig", .out_file = "d3d9.dll" },
    .{ .name = "d3d8", .src = "src/d3d8/dllmain.zig", .out_file = "d3d8.dll" },
};

const WinArch = struct {
    key: []const u8,
    arch: std.Target.Cpu.Arch,
    dir: []const u8,
};

const win_arches = [_]WinArch{
    .{ .key = "x86_64", .arch = .x86_64, .dir = "x86_64-windows" },
    .{ .key = "i386", .arch = .x86, .dir = "i386-windows" },
    .{ .key = "aarch64", .arch = .aarch64, .dir = "aarch64-windows" },
};

fn archRequested(filter: []const u8, key: []const u8) bool {
    if (std.mem.eql(u8, filter, "all")) return true;
    var it = std.mem.splitScalar(u8, filter, ',');
    while (it.next()) |part| {
        if (std.mem.eql(u8, std.mem.trim(u8, part, " "), key)) return true;
    }
    return false;
}

pub fn build(b: *std.Build) void {
    // Default x86_64 host and release builds to portable x86_64_v2 (SSE4.2 + POPCNT + CMPXCHG16B)
    // so release binaries never emit unguarded AVX2/AVX-512 instructions on Intel 7000+ Celeron/Pentium,
    // older Intel/AMD CPUs, or AVX-masked VMs; callers may still pass -Dcpu=x86_64_v3 or -Dcpu=native.
    const default_target: std.Target.Query = if (builtin.cpu.arch == .x86_64)
        .{ .cpu_model = .{ .explicit = &std.Target.x86.cpu.x86_64_v2 } }
    else
        .{};
    const target = b.standardTargetOptions(.{ .default_target = default_target });
    const optimize = b.standardOptimizeOption(.{});
    const with_pe_dlls = b.option(bool, "pe-dlls", "Build multi-arch Windows PE DLLs (default: true)") orelse true;
    const pe_archs = b.option([]const u8, "pe-archs", "Comma-separated Windows PE architectures: x86_64,i386,aarch64 (default: all)") orelse "all";

    // Host core static library & unit tests.
    const bitters_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    const lib = b.addLibrary(.{
        .name = "bitters",
        .root_module = bitters_mod,
        .linkage = .static,
    });
    b.installArtifact(lib);

    // Install Soju C interoperability headers (<vulkan/vulkan.h>, etc.) into zig-out/include/.
    b.installDirectory(.{
        .source_dir = b.path("include"),
        .install_dir = .header,
        .install_subdir = "",
    });

    const test_step = b.step("test", "Run Bitters host unit tests");
    const unit_tests = b.addTest(.{ .root_module = bitters_mod });
    test_step.dependOn(&b.addRunArtifact(unit_tests).step);

    // Multi-architecture Windows PE DLL cross-compilation (x86_64, i386, aarch64).
    if (with_pe_dlls) {
        for (win_arches) |wa| {
            if (!archRequested(pe_archs, wa.key)) continue;

            const win_query: std.Target.Query = if (wa.arch == .x86_64) .{
                .cpu_arch = wa.arch,
                .os_tag = .windows,
                .abi = .gnu,
                .cpu_model = if (target.result.cpu.arch == .x86_64)
                    target.query.cpu_model
                else
                    .{ .explicit = &std.Target.x86.cpu.x86_64_v2 },
                .cpu_features_add = if (target.result.cpu.arch == .x86_64) target.query.cpu_features_add else .empty,
                .cpu_features_sub = if (target.result.cpu.arch == .x86_64) target.query.cpu_features_sub else .empty,
            } else .{
                .cpu_arch = wa.arch,
                .os_tag = .windows,
                .abi = .gnu,
            };
            const win_target = b.resolveTargetQuery(win_query);

            const core_mod = b.createModule(.{
                .root_source_file = b.path("src/root.zig"),
                .target = win_target,
                .optimize = optimize,
                .link_libc = false,
            });

            for (pe_dlls) |ds| {
                const dll_mod = b.createModule(.{
                    .root_source_file = b.path(ds.src),
                    .target = win_target,
                    .optimize = optimize,
                    .link_libc = false,
                    .strip = (optimize != .debug),
                });
                dll_mod.addImport("bitters_core", core_mod);

                const dll = b.addLibrary(.{
                    .name = ds.name,
                    .linkage = .dynamic,
                    .root_module = dll_mod,
                });
                if (ds.def_file) |df| {
                    dll.win32_module_definition = b.path(df);
                }

                const inst = b.addInstallFileWithDir(
                    dll.getEmittedBin(),
                    .{ .custom = b.fmt("lib/bitters/{s}", .{wa.dir}) },
                    ds.out_file,
                );
                b.getInstallStep().dependOn(&inst.step);
            }
        }
    }
}
