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

    // Emit zero-std Zig modules on the fly from H (.hln) sources via `hlc --no-gc --freestanding --emit-zig`.
    const vendor_core_zig = emitHZigFile(b, "vendor_core_h", "src/vk/vendor_core.hln");
    const dxbc_container_zig = emitHZigFile(b, "dxbc_container_h", "src/shader/dxbc_container.hln");

    const host_vendor_h = b.createModule(.{
        .root_source_file = vendor_core_zig,
        .target = target,
        .optimize = optimize,
    });
    const host_dxbc_h = b.createModule(.{
        .root_source_file = dxbc_container_zig,
        .target = target,
        .optimize = optimize,
    });

    // Host core static library & unit tests.
    const bitters_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    bitters_mod.addImport("vendor_core_h", host_vendor_h);
    bitters_mod.addImport("dxbc_container_h", host_dxbc_h);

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

    // Headless Vulkan golden-pixel test step (uses build.zig H modules + libc + x86_64_v2).
    const test_gpu_step = b.step("test-gpu", "Run Bitters headless Vulkan golden-pixel contract tests");
    const gpu_test_mod = b.createModule(.{
        .root_source_file = b.path("src/contracts_test.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    gpu_test_mod.addImport("vendor_core_h", host_vendor_h);
    gpu_test_mod.addImport("dxbc_container_h", host_dxbc_h);
    const gpu_tests = b.addTest(.{
        .root_module = gpu_test_mod,
        .filters = &.{"headless Vulkan"},
    });
    test_gpu_step.dependOn(&b.addRunArtifact(gpu_tests).step);

    // Native H log triage CLI tool (replaces legacy F# bitters-triage.fsx).
    const triage_step = b.step("triage", "Build and self-test the native H bitters-triage CLI");
    const triage_cmd = b.addSystemCommand(&.{ "hlc", "-O2", "--cpu", "x86-64-v2" });
    triage_cmd.addFileArg(b.path("tools/bitters_triage.hln"));
    triage_cmd.addArg("-o");
    const triage_bin = triage_cmd.addOutputFileArg("bitters-triage");
    const triage_install = b.addInstallBinFile(triage_bin, "bitters-triage");
    triage_step.dependOn(&triage_install.step);
    const triage_self_test = std.Build.Step.Run.create(b, "bitters-triage --self-test");
    triage_self_test.addFileArg(triage_bin);
    triage_self_test.addArg("--self-test");
    triage_step.dependOn(&triage_self_test.step);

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

            const win_vendor_h = b.createModule(.{
                .root_source_file = vendor_core_zig,
                .target = win_target,
                .optimize = optimize,
                .link_libc = false,
            });
            const win_dxbc_h = b.createModule(.{
                .root_source_file = dxbc_container_zig,
                .target = win_target,
                .optimize = optimize,
                .link_libc = false,
            });

            const core_mod = b.createModule(.{
                .root_source_file = b.path("src/root.zig"),
                .target = win_target,
                .optimize = optimize,
                .link_libc = false,
            });
            core_mod.addImport("vendor_core_h", win_vendor_h);
            core_mod.addImport("dxbc_container_h", win_dxbc_h);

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

fn emitHZigFile(b: *std.Build, name: []const u8, h_src: []const u8) std.Build.LazyPath {
    const cmd = b.addSystemCommand(&.{ "hlc", "--no-gc", "--freestanding", "--emit-zig" });
    cmd.addFileArg(b.path(h_src));
    cmd.addArg("-o");
    return cmd.addOutputFileArg(b.fmt("{s}.zig", .{name}));
}
