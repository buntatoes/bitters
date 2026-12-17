# Changelog

All notable changes to Bitters will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

### Added
- From-scratch Zig implementations of DXGI (`dxgi.dll`), Direct3D 12 (`d3d12.dll`, `d3d12core.dll`), Direct3D 11 (`d3d11.dll`), Direct3D 10 (`d3d10core.dll`), Direct3D 9 (`d3d9.dll`), and Direct3D 8 (`d3d8.dll`) targeting Vulkan 1.3/1.4.
- Built-in shader compilers translating DXIL (SM 6.x), DXBC (SM 4.0–5.1), and DXSO (SM 1.1–3.0) directly into SPIR-V 1.6.
- Native H freestanding core modules compiled directly to native LLVM ELF/COFF object files (`.o`/`.obj`) via `hlc -c --no-gc --freestanding --symbol-prefix ... --emit-c-header` and linked live in `build.zig` across host and all Windows PE target architectures (`x86_64`, `i386`, `aarch64`): `src/vk/vendor_core.hln`, `src/vk/barriers_core.hln`, `src/vk/allocator_core.hln`, `src/dxgi/format_core.hln`, `src/dxgi/swapchain_core.hln`, `src/dxgi/adapter_core.hln`, `src/simd/{cpuid,hash,pixel,vertex,simd_core}.hln`, `src/d3d11/state_core.hln`, `src/d3d11/view_core.hln`, `src/d3d11/resources_core.hln`, `src/d3d10/d3d10_core.hln`, `src/d3d9/d3d9_core.hln`, `src/d3d12/root_sig_core.hln`, `src/d3d12/d3d12_core.hln`, `src/shader/dxbc_container.hln`, `src/shader/dxbc_token.hln`, `src/shader/dxso_core.hln`, `src/shader/dxil_core.hln`, `src/shader/ir_core.hln`, `src/shader/spirv_core.hln`, `src/engines/*.hln`, `src/games/*.hln`, and `src/game_fixes.hln`.
- Pure-H regression test suite (`tests/bitters_h_migration_test.hln`) covering Tier 2 engine profiles, Tier 3 per-game profiles, policy inheritance, hook isolation, CPUID/XCR0 capability detection, BLAKE3 golden vectors, and SIMD pixel/vertex kernels.
- Native H graphics log triage CLI (`tools/bitters_triage.hln`, `zig build triage`) and dedicated headless Vulkan golden-pixel test step (`zig build test-gpu`).
- Inlined Soju Vulkan 1.4 / SPIR-V 1.6 module (`src/soju/`) and standard Vulkan C-ABI interop headers (`include/vulkan/`).
- Frame-batched D3D11 Vulkan executor with dynamic render pass coalescing, shared-attachment coalescing, async `Flush`, GPU-to-GPU blit present, `Texture1D`, `Texture3D`, hardware occlusion queries, compute UAV atomic counters, and sRGB `TYPELESS` + UAV view support.
- Strict Vulkan 1.3/1.4 feature negotiation, ReBAR `SubAllocator` with classic BAR protection, persistent disk `VkPipelineCache`, HDR10 (ST2084), VRR/tearing, high-refresh swapchains (90/120/240Hz+), frame latency wait handles, and default 500 FPS frame pacer.
- Multi-GPU detection and vendor profiles for AMD (RADV), NVIDIA (Pascal through Blackwell on proprietary and NVK), and Intel (Gen9.5 through Arc/Xe3 on ANV).
- 3-tier layered compatibility registry (`Game -> Engine -> Core`) with isolated profiles for 9 Kings, Deep Rock Galactic, Phasmophobia, and DARK SOULS III, plus GPU frame probe and contract tests.

### Changed
- Migrated the entire 3-tier compatibility routing subsystem (`src/engines/*.hln`, `src/games/*.hln`, `src/game_fixes.hln`) and the modular SIMD subsystem (`src/simd/{cpuid,hash,pixel,vertex,simd_core}.hln`, including CPUID/XGETBV capability detection, `Simd[T, N]` portable vectors, and runtime-gated AVX2 paths) to standalone H, deleting 18 replaced Zig source files and leaving thin ABI bridges in `src/game_fixes.zig` and `src/simd/root.zig` for remaining Zig callers.
- Replaced the legacy F# log reader (`tools/bitters-triage.fsx`) with the native H `bitters-triage` binary, removing the `.NET fsi` dependency.
- Isolated per-game graphics profiles and hooks from Tier 1 core rendering paths to prevent cross-title regressions.
- Accelerated texture uploads and shader loading while reducing GPU memory usage.
- Standardized repository licensing, architecture/shader documentation, and static `README.md`.
- Relicensed Bitters from `Apache-2.0` to `BSD-3-Clause` across `LICENSE`, `NOTICE`, badges, documentation, and source SPDX headers.

### Fixed
- SPIR-V shader bitcast and crash issues in 9 Kings and regressions during 9 Kings exit handling.
- DXBC resource operand swizzles, zero-stride constant vertex buffers, `BC*_TYPELESS` mutable views, `CopySubresourceRegion`, relative indexing/ICB/`x#` operands, and control-flow output shadows.
- D3D11 depth/stencil, MRT, SSBO, and blend-state bugs, plus D3D12 Win32 ordinal exports.
- Automatic swapchain resolution fallback to the game window size and Unity 6 black screen in Phasmophobia.
- Texture rendering issues in Deep Rock Galactic.
