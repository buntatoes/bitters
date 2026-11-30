# Contributing to Bitters

Thank you for your interest in contributing to **Bitters**!

## Engineering Guidelines

1. **License (Apache-2.0)**: All contributions must be original code licensed under the Apache License, Version 2.0 (`SPDX-License-Identifier: Apache-2.0`).
2. **Original Implementation Only**: Bitters is built from scratch in **Zig** against public specifications (Microsoft Direct3D 8/9/10/11/12 & DXGI documentation, DXIL/DXBC/DXSO specifications, Vulkan 1.4 specification, SPIR-V 1.6 specification, and conformance tests). Do **not** copy source code from upstream DXVK, vkd3d-proton, or any third-party translation layer.
3. **Zero External Runtime Bloat**: Keep the shader compiler (DXIL/DXBC/DXSO), COM frontends, Soju spec module (`src/soju/root.zig` + `include/vulkan/`), and Vulkan backend self-contained in pure Zig with zero Python, C++, or LLVM runtime dependencies.
4. **Compartmentalized Per-Game Profiles**: Put universal Direct3D, DXGI, SPIR-V, and Vulkan fixes in core modules so all games benefit; isolate title-specific overrides strictly inside modular profile files under `src/games/` (registered via `src/games/registry.zig` and `src/game_fixes.zig`).

## Branch Workflow

- Target pull requests against **`unstable`** (never directly to `stable`).
- **`stable`** is updated only from verified milestones that pass `zig build` and `zig build test` cleanly across all targets.

## Development & Testing

Requires **Zig 0.17.1+**:

```bash
# Full build (host static library, Soju C headers, and multi-arch PE DLLs)
zig build -Doptimize=ReleaseSafe
zig build test

# Fast iteration on host + x86_64 PE DLLs only
zig build -Doptimize=ReleaseSafe -Dpe-archs=x86_64

# Host static library + Soju headers only (skip PE DLL cross-compilation)
zig build -Dpe-dlls=false
```

## Hardware & Bug Reports

Current development is validated on an **AMD Ryzen CPU** and **AMD Radeon RX 7900 XT (Mesa RADV)** on Linux (X11/XWayland and Wayland). When reporting issues, please include:
- GPU model and Vulkan driver version (`vulkaninfo --summary`).
- Display server (**X11/XWayland** vs. native **Wayland** + compositor).
- Direct3D API version (D3D8 / D3D9 / D3D10 / D3D11 / D3D12) and architecture (`x86_64` / `i386` / `aarch64`).
- Minimal reproduction steps and relevant log output (run with `BITTERS_TRACE=1` for opt-in D3D11 diagnostic tracing, scrubbed of personal paths or credentials).
