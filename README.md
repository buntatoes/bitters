<p align="center"><img src="assets/bitters-logo.png" alt="Bitters Logo" width="140" /></p>

<h1 align="center">Bitters</h1>

<p align="center"><strong>Direct3D 8–12 and DXGI to Vulkan translation layer for <a href="https://github.com/buntatoes/shochu">Shochu</a> on FreeBSD and Linux.</strong></p>

<p align="center">
  <a href="LICENSE"><img alt="License: BSD-3-Clause" src="assets/badges/license-bsd3.svg" /></a>
  <img alt="Backend: Vulkan 1.4" src="assets/badges/backend-vulkan14.svg" />
</p>

> [!NOTE]
> **Developer's Note:** AI was used throughout development of this project.

Bitters implements DXGI and Direct3D 8–12 on Vulkan 1.3 and 1.4. It is written from scratch in H, Zig, and assembly under the BSD 3-Clause License, with no translation code copied from other projects.

## Overview

- **Direct3D & DXGI DLLs**: Cross-compiles `dxgi.dll`, `d3d12.dll`, `d3d12core.dll`, `d3d11.dll`, `d3d10core.dll`, `d3d9.dll`, and `d3d8.dll` for `x86_64`, `i386`, and `aarch64` Windows targets.
- **Built-in Shader Translation**: Translates DXIL, DXBC, and DXSO shaders to SPIR-V 1.6 with no external shader-compiler dependencies.
- **Display & Caching**: Supports HDR10, VRR/tearing, high-refresh swapchains, persistent shader caching, and configurable frame rate limiting.
- **Platform Support**: Targets FreeBSD and Linux (`x86_64_v2` baseline) on Vulkan. Tested primarily on AMD Mesa RADV, with experimental NVIDIA and Intel profiles.

## Building & Testing

Requires `zig` and `hlc`:

```bash
git clone https://github.com/buntatoes/bitters.git
cd bitters
zig build -Doptimize=ReleaseSafe
zig build test
zig build test-gpu
zig build triage
```

## Documentation & Ecosystem

- **Docs**: [Architecture](docs/ARCHITECTURE.md) · [Game Hooks](docs/GAME_HOOKS.md) · [Shaders](docs/SHADERS.md) · [Inlined Subsystems](docs/INLINED_SUBSYSTEMS.md) · [Roadmap](docs/ROADMAP.md) · [Changelog](CHANGELOG.md) · [Releases](https://github.com/buntatoes/bitters/releases) · [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md)
- **Ecosystem**: [Shochu](https://github.com/buntatoes/shochu) (Windows compatibility runtime) · [Tonic](https://github.com/buntatoes/tonic) (SAPI 5 speech) · [Coupe](https://github.com/buntatoes/coupe), [Potato](https://github.com/buntatoes/potato), and [Tumbler](https://github.com/buntatoes/tumbler)

## Licensing & Trademarks

- **Source Code**: Copyright (c) 2026 buntatoes, licensed under the [BSD 3-Clause License](LICENSE).
- **Name & Logo**: The Bitters name and logo (`assets/bitters-logo.png`) are Copyright (c) 2026 buntatoes. All rights reserved. See [NOTICE](NOTICE).
- **Non-Affiliation**: Vulkan and SPIR-V are trademarks of The Khronos Group Inc. DirectX, Direct3D, DXGI, and Windows are trademarks of Microsoft Corporation. Steam, Steam Play, and Proton are trademarks of Valve Corporation. AMD, Radeon, and Ryzen are trademarks of Advanced Micro Devices, Inc. NVIDIA and GeForce are trademarks of NVIDIA Corporation. Intel and Arc are trademarks of Intel Corporation. Bitters is an independent project and is not affiliated with or endorsed by any of these companies.
