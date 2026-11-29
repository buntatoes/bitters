<p align="center">
  <img src="assets/bitters-logo.png" alt="Bitters Logo" width="140" />
</p>

<h1 align="center">Bitters</h1>

<p align="center">
  <strong>Direct3D 8/9/10/11 &amp; DXGI to Vulkan 1.4 translation layer built from scratch in Zig for <a href="https://github.com/buntatoes/pisco">Pisco</a> and <a href="https://github.com/buntatoes/vodka">Vodka</a>.</strong>
</p>

<p align="center">
  <a href="LICENSE"><img alt="License: Apache-2.0" src="assets/badges/license-apache2.svg" /></a>
  <img alt="Language: Zig" src="assets/badges/language-zig.svg" />
  <img alt="Backend: Vulkan 1.4" src="assets/badges/backend-vulkan14.svg" />
  <img alt="Status: Alpha" src="assets/badges/status-alpha.svg" />
</p>

---

> [!NOTE]
> **Developer's Note:** I started this project simply because I enjoy building things—it was never intended for, nor expected to see, widespread adoption. I built it as a gamer as personal insurance in case Valve ever steps away from Proton or Linux gaming. Because Proton's GPL and licensing constraints are difficult to work around, this stack is meant to serve as a cleaner, faster alternative.

## Overview

**Bitters** is a from-scratch implementation of **DXGI**, **Direct3D 11**, **Direct3D 10**, **Direct3D 9**, and **Direct3D 8** on top of **Vulkan 1.4** (`VK_KHR_dynamic_rendering`, `VK_KHR_synchronization2`, `VK_EXT_graphics_pipeline_library`, and timeline semaphores).

Designed as the graphics translation layer for the **[Pisco](https://github.com/buntatoes/pisco)** compatibility stack alongside the **[Vodka](https://github.com/buntatoes/vodka)** standalone Windows runtime and the **[Tonic](https://github.com/buntatoes/tonic)** SAPI 5 speech engine, Bitters is authored completely from scratch in **Zig** under the **Apache License 2.0 (Apache-2.0)** — with zero third-party translation source copied from upstream projects.

> [!IMPORTANT]
> **Early-Alpha Development Status:** Bitters now includes from-scratch Vulkan 1.3/1.4 implementations for **DXGI** (`IDXGIFactory`–`6`, `IDXGISwapChain`), **Direct3D 11 / 11.1** (`d3d11.dll`), **Direct3D 10 / 10.1** (`d3d10core.dll`), **Direct3D 9 / 9Ex** (`d3d9.dll` with fixed-function FVF + programmable pipelines), **Direct3D 8** (`d3d8.dll`), and built-in **DXBC (SM 4.0–5.0)** and **DXSO (SM 1.x–3.0)** to **SPIR-V 1.6** shader compilers. It is under active bring-up for real-world games and is not yet ready for general daily-driver gaming. See [docs/ROADMAP.md](docs/ROADMAP.md) for current progress.

> [!NOTE]
> **Hardware Support Matrix:**
> - **AMD (Verified):** Live-verified on an **AMD Ryzen CPU** and **AMD Radeon RX 7900 XT (Mesa RADV NAVI31)** on Linux (Wayland).
> - **NVIDIA RTX 2000+ & Intel Arc / Xe (Experimental):** Built-in vendor profiles (`src/vk/vendor.zig`) support **NVIDIA Turing / RTX 2000+** (explicit sync Wayland, ReBAR vs 256 MiB BAR staging guards, warp-32 metadata) and **Intel Arc / Gen12+ Xe** (unified memory DXGI VRAM/shared split, SIMD16 metadata) targeting Vulkan 1.3 baseline + 1.4 fast path. Hardware reports and patches are welcome — see [CONTRIBUTING.md](CONTRIBUTING.md).

---

## Key Design Goals

- **100% From-Scratch Zig Implementation**: Cross-compiles directly to Windows PE DLLs (`dxgi.dll`, `d3d11.dll`, `d3d10core.dll`, `d3d9.dll`, `d3d8.dll`) for `x86_64-windows`, `i386-windows`, and `aarch64-windows` using Zig's built-in cross-compiler — no MinGW/Meson container required.
- **Vulkan 1.4-First Backend**: Targets modern Vulkan 1.4 features natively (`vkCmdBeginRendering`, `vkCmdPipelineBarrier2`, dynamic state 3, timeline semaphores, buffer device address, and descriptor updates) to minimize CPU overhead and pipeline hitching.
- **Built-In Shader Compiler**: Translates Direct3D bytecode (**DXBC** Shader Model 4.0–5.1 and **DXSO** Shader Model 1.1–3.0) directly into validated **SPIR-V 1.6** with zero external LLVM or glslang runtime dependencies.
- **Inlined Graphics Spec & Frontend Modules**: Houses **Soju** (Vulkan 1.4 & SPIR-V 1.6 bindings/headers replacing `Vulkan-Headers` & `SPIRV-Headers`) and **Schnapps** (reserved future GLSL frontend replacing unused `glslang`) — see [docs/INLINED_SUBSYSTEMS.md](docs/INLINED_SUBSYSTEMS.md).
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
- [Shader Compiler Design](docs/SHADERS.md) — From-scratch DXBC (SM4/5) and DXSO (SM1–3) to SPIR-V 1.6 compiler pipeline.
- [Engineering Roadmap](docs/ROADMAP.md) — Development milestones from DXGI swapchains to full D3D11/D3D9 game rendering.
- [Contributing Guidelines](CONTRIBUTING.md) — Engineering guidelines, coding conventions, and PR process.
- [Security Policy](SECURITY.md) — Responsible vulnerability reporting.

---

## Ecosystem

Bitters is the Direct3D/DXGI graphics layer of an Apache-2.0 Zig compatibility stack:

- **[Pisco](https://github.com/buntatoes/pisco)** — Steam Play compatibility tool and zero-Python native Zig launcher/tooling.
- **[Vodka](https://github.com/buntatoes/vodka)** — Standalone Windows compatibility runtime built from scratch in Zig and inline assembly.
- **[Tonic](https://github.com/buntatoes/tonic)** — From-scratch SAPI 5 (`sapi.dll`) speech synthesis (Klatt formant TTS, optional host `libspeechd` bridge) & finite-grammar MFCC/DTW voice-command engine in Zig (early alpha).

---

## Licensing & Attribution

- **Source Code (Apache-2.0)**: All source code in this repository is `Copyright (c) 2026 buntatoes` and licensed under the **Apache License, Version 2.0** — see [LICENSE](LICENSE).
- **Name & Logo (All Rights Reserved)**: The **Bitters** name, wordmark, and logo (`assets/bitters-logo.png`) are `Copyright (c) 2026 buntatoes. All rights reserved.` The Apache-2.0 license does not grant trademark rights to use the Bitters name or logo except as required for reasonable and customary attribution.

## Trademarks

- Vulkan and the Vulkan logo are registered trademarks of the Khronos Group Inc.
- DirectX, Direct3D, DXGI, and Windows are trademarks or registered trademarks of Microsoft Corporation. AMD, Radeon, and Ryzen are trademarks of Advanced Micro Devices, Inc. NVIDIA and GeForce are trademarks of NVIDIA Corporation. Intel and Arc are trademarks of Intel Corporation. All other trademarks and product names are the property of their respective owners.
- Bitters is an independent open-source project and is not affiliated with, endorsed by, or sponsored by the Khronos Group, Microsoft, AMD, NVIDIA, or Intel.
