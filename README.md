<p align="center">
  <img src="assets/bitters-logo.png" alt="Bitters Logo" width="140" />
</p>

<h1 align="center">Bitters</h1>

<p align="center">
  <strong>Direct3D 8–12 and DXGI to Vulkan translation layer for <a href="https://github.com/buntatoes/pisco">Pisco</a> and <a href="https://github.com/buntatoes/shochu">Shochu</a> on FreeBSD.</strong>
</p>

<p align="center">
  <a href="LICENSE"><img alt="License: BSD-3-Clause" src="assets/badges/license-bsd3.svg" /></a>
  <img alt="Language: Zig" src="assets/badges/language-zig.svg" />
  <img alt="Backend: Vulkan 1.4" src="assets/badges/backend-vulkan14.svg" />
  <img alt="Status: Alpha" src="assets/badges/status-alpha.svg" />
</p>

---

> [!NOTE]
> **Developer's Note:** Bitters is early-alpha software under active development. Things break often. AI was used throughout this project for coding/development.

Bitters implements DXGI and Direct3D 8–12 on top of Vulkan 1.3 and 1.4. It is written from scratch in Zig, H, and assembly under the BSD 3-Clause License, with no translation code copied from other projects.

## Overview

- **Direct3D and DXGI DLLs**: Cross-compiles `dxgi.dll`, `d3d12.dll`, `d3d12core.dll`, `d3d11.dll`, `d3d10core.dll`, `d3d9.dll`, and `d3d8.dll` for `x86_64`, `i386`, and `aarch64` Windows targets.
- **Built-in Shader Translation**: Compiles DXIL, DXBC, and DXSO shaders to SPIR-V 1.6 with no external LLVM or shader-compiler dependencies.
- **Display and Frame Pacing**: Supports HDR10, VRR/tearing, high-refresh swapchains, persistent shader caching (`BITTERS_SHADER_CACHE_PATH`), and frame rate limiting (`BITTERS_MAX_FPS`).
- **Platform Support**: Targets FreeBSD `x86_64` (`x86_64_v2` baseline). Tested primarily on AMD Mesa RADV, with experimental NVIDIA and Intel profiles.

## Branches

| Branch | Purpose |
| :--- | :--- |
| `stable` | Tested milestone snapshots for Pisco integration. |
| `unstable` | Active development and API bring-up. |

## Building & Testing

Requires **Zig 0.17.1+** and **H (`hlc`)**:

```bash
git clone https://github.com/buntatoes/bitters.git
cd bitters
zig build -Doptimize=ReleaseSafe
zig build test
zig build test-gpu
zig build triage
```

Build options:
- `-Dpe-dlls=false`: build only `libbitters.a` and the C headers in `zig-out/include/vulkan/`.
- `-Dpe-archs=x86_64`: build PE DLLs for specific architectures (`x86_64`, `i386`, `aarch64`; default is `all`).
- `-Dcpu=x86_64_v3` or `-Dcpu=native`: override the default `x86_64_v2` CPU baseline.

## Documentation

- [Architecture Overview](docs/ARCHITECTURE.md): Layer stack, COM ABI, Vulkan backend, memory allocator, and WSI integration.
- [3-Tier Compatibility & Game Hooks](docs/GAME_HOOKS.md): Core, engine, and per-game profile layout.
- [Shader Compiler Design](docs/SHADERS.md): DXIL, DXBC, and DXSO to SPIR-V 1.6 translation.
- [Inlined Subsystems](docs/INLINED_SUBSYSTEMS.md): Soju and Schnapps namespaces.
- [Engineering Roadmap](docs/ROADMAP.md): Milestones and planned work.
- [Changelog](CHANGELOG.md) · [Releases](https://github.com/buntatoes/bitters/releases) · [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md)

## Ecosystem

Bitters is the graphics layer of the Pisco compatibility stack:

- [Pisco](https://github.com/buntatoes/pisco): Compatibility tool, launcher, and prefix tooling.
- [Shochu](https://github.com/buntatoes/shochu): Windows compatibility runtime.
- [Tonic](https://github.com/buntatoes/tonic): SAPI 5 speech synthesis and recognition runtime.
- [Coupe](https://github.com/buntatoes/coupe), [Potato](https://github.com/buntatoes/potato), and [Tumbler](https://github.com/buntatoes/tumbler): Companion geometry, OpenXR, and AV1 decoder libraries.

## Licensing & Trademarks

- **Source Code**: Copyright (c) 2026 buntatoes, licensed under the [BSD 3-Clause License](LICENSE).
- **Name & Logo**: The Bitters name and logo (`assets/bitters-logo.png`) are Copyright (c) 2026 buntatoes. All rights reserved.
- **Non-Affiliation**: Vulkan and SPIR-V are trademarks of The Khronos Group Inc. DirectX, Direct3D, DXGI, and Windows are trademarks of Microsoft Corporation. Steam, Steam Play, and Proton are trademarks of Valve Corporation. AMD, Radeon, and Ryzen are trademarks of Advanced Micro Devices, Inc. NVIDIA and GeForce are trademarks of NVIDIA Corporation. Intel and Arc are trademarks of Intel Corporation. Bitters is an independent project and is not affiliated with or endorsed by any of these companies.
