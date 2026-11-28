# Contributing to Bitters

Thank you for your interest in contributing to **Bitters**!

## Clean-Room Engineering Rules

1. **License (Apache-2.0)**: All contributions must be original code licensed under the Apache License, Version 2.0 (`SPDX-License-Identifier: Apache-2.0`).
2. **Original Implementation Only**: Bitters is built from scratch in **Zig** against public specifications (Microsoft Direct3D 8/9/10/11 & DXGI documentation, Vulkan 1.4 specification, SPIR-V 1.6 specification, and clean-room conformance tests). Do **not** copy source code from upstream DXVK or any third-party translation layer.
3. **Zero External Runtime Bloat**: Keep the shader compiler, COM frontends, and Vulkan backend self-contained in pure Zig with zero Python, C++, or LLVM runtime dependencies.

## Branch Workflow

- Target pull requests against **`unstable`** (never directly to `stable`).
- **`stable`** is updated only from verified milestones that pass `zig build` and `zig build test` cleanly across all targets.

## Development & Testing

```bash
zig build
zig build test
```

## Hardware & Bug Reports

Current development is validated on an **AMD Ryzen CPU** and **AMD Radeon RX 7900 XT (Mesa RADV)** on Linux/Wayland. When reporting issues, please include:
- GPU model and Vulkan driver version (`vulkaninfo --summary`).
- Direct3D API version (D3D8 / D3D9 / D3D10 / D3D11) and architecture (`x86_64` / `i386` / `aarch64`).
- Minimal reproduction steps and relevant log output.
