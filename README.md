<p align="center">
  <img src="assets/bitters-logo.png" alt="Bitters Logo" width="140" />
</p>

<h1 align="center">Bitters</h1>

<p align="center">
  <strong>Clean-room Direct3D 8/9/10/11 &amp; DXGI to Vulkan 1.4 translation layer written from scratch in Zig for <a href="https://github.com/buntatoes/pisco">Pisco</a> and <a href="https://github.com/buntatoes/vodka">Vodka</a>.</strong>
</p>

<p align="center">
  <a href="LICENSE"><img alt="License: Apache-2.0" src="https://img.shields.io/badge/License-Apache--2.0-D94626.svg" /></a>
  <img alt="Language: Zig" src="https://img.shields.io/badge/Language-Zig-F7A41D.svg" />
  <img alt="Target: Vulkan 1.4" src="https://img.shields.io/badge/Backend-Vulkan%201.4-AC162C.svg" />
</p>

---

## Overview

**Bitters** is a ground-up, clean-room implementation of **DXGI**, **Direct3D 11**, **Direct3D 10**, **Direct3D 9**, and **Direct3D 8** on top of **Vulkan 1.4** (`VK_KHR_dynamic_rendering`, `VK_KHR_synchronization2`, `VK_EXT_graphics_pipeline_library`, and timeline semaphores).

Designed as the graphics translation layer for the **Pisco** compatibility stack alongside the **Vodka** standalone Windows runtime, Bitters is authored completely from scratch in **Zig** under the **Apache License 2.0 (Apache-2.0)** — with zero third-party translation source copied from upstream projects.

> [!IMPORTANT]
> **Early Development Status:** Bitters is currently in its initial foundation stage. Architecture specifications, ABI definitions, and core Zig build scaffolding are established; full DXGI/D3D11/D3D9 execution and DXBC/DXSO-to-SPIR-V shader compilation are actively being built milestone by milestone. See [docs/ROADMAP.md](docs/ROADMAP.md) for current progress.

> [!NOTE]
> **Hardware Testing Status:** Development and validation are performed on an **AMD Ryzen CPU** and **AMD Radeon RX 7900 XT (Mesa RADV)** on Linux (Wayland). Testing reports and patches for NVIDIA, Intel, and ARM64 Vulkan drivers are welcome — see [CONTRIBUTING.md](CONTRIBUTING.md).

---

## Key Design Goals

- **100% Clean-Room Zig Implementation**: Cross-compiles directly to Windows PE DLLs (`dxgi.dll`, `d3d11.dll`, `d3d10core.dll`, `d3d9.dll`, `d3d8.dll`) for `x86_64-windows`, `i386-windows`, and `aarch64-windows` using Zig's built-in cross-compiler — no MinGW/Meson container required.
- **Vulkan 1.4-First Backend**: Targets modern Vulkan 1.4 features natively (`vkCmdBeginRendering`, `vkCmdPipelineBarrier2`, dynamic state 3, timeline semaphores, buffer device address, and descriptor updates) to minimize CPU overhead and pipeline hitching.
- **Clean-Room Shader Compiler**: Translates Direct3D bytecode (**DXBC** Shader Model 4.0–5.1 and **DXSO** Shader Model 1.1–3.0) directly into validated **SPIR-V 1.6** with zero external LLVM or glslang runtime dependencies.
- **First-Class Vodka & Pisco Integration**: Built to pair seamlessly with Vodka's native Wayland WSI (`VK_KHR_win32_surface` → `VK_KHR_wayland_surface`) and dynamic Vulkan 1.4 dispatch bridge.

---

## Branches

| Branch | Purpose |
| :--- | :--- |
| **`stable`** | Tested, verified milestone snapshots intended for integration into **Pisco**. |
| **`unstable`** | Active day-to-day development, shader compiler experiments, and new Direct3D API bring-up. |

---

## Building & Testing

Requires **Zig 0.17+**:

```bash
git clone https://github.com/buntatoes/bitters.git
cd bitters
zig build
zig build test
```

---

## Documentation

- [Architecture Overview](docs/ARCHITECTURE.md) — Layer stack, COM ABI layout, Vulkan 1.4 backend, memory allocator, and Vodka WSI integration.
- [Shader Compiler Design](docs/SHADERS.md) — Clean-room DXBC (SM4/5) and DXSO (SM1–3) to SPIR-V 1.6 compiler pipeline.
- [Engineering Roadmap](docs/ROADMAP.md) — Phased delivery milestones from DXGI swapchains to full D3D11/D3D9 game rendering.
- [Contributing Guidelines](CONTRIBUTING.md) — Clean-room engineering rules, coding conventions, and PR process.
- [Security Policy](SECURITY.md) — Responsible vulnerability reporting.

---

## Licensing & Attribution

- **Source Code (Apache-2.0)**: All source code in this repository is `Copyright (c) 2026 buntatoes` and licensed under the **Apache License, Version 2.0** — see [LICENSE](LICENSE).
- **Name & Logo (All Rights Reserved)**: The **Bitters** name, wordmark, and logo (`assets/bitters-logo.png`) are `Copyright (c) 2026 buntatoes. All rights reserved.` The Apache-2.0 license does not grant trademark rights to use the Bitters name or logo except as required for reasonable and customary attribution.
