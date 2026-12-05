<p align="center">
  <img src="assets/bitters-logo.png" alt="Bitters Logo" width="140" />
</p>

<h1 align="center">Bitters</h1>

<p align="center">
  <strong>Direct3D 8–12 &amp; DXGI to Vulkan 1.4 translation layer built from scratch in Zig for <a href="https://github.com/buntatoes/pisco">Pisco</a> and <a href="https://github.com/buntatoes/vodka">Vodka</a>.</strong>
</p>

<p align="center">
  <a href="LICENSE"><img alt="License: Apache-2.0" src="assets/badges/license-apache2.svg" /></a>
  <img alt="Language: Zig" src="assets/badges/language-zig.svg" />
  <img alt="Backend: Vulkan 1.4" src="assets/badges/backend-vulkan14.svg" />
  <img alt="Status: Alpha" src="assets/badges/status-alpha.svg" />
</p>

---

> [!NOTE]
> **Developer's Note:** I am currently in college for Computer Science and learning programming, with an understanding of the core concepts behind low-level languages and other programming languages. I personally designed this project and bounced ideas off of AI (Google Gemini / Antigravity), which assisted in its development.

## Overview

**Bitters** is a from-scratch implementation of **DXGI**, **Direct3D 12** (`d3d12.dll` + `d3d12core.dll`), **Direct3D 11**, **Direct3D 10**, **Direct3D 9**, and **Direct3D 8** on top of **Vulkan 1.4** (`VK_KHR_dynamic_rendering`, `VK_KHR_synchronization2`, `VK_EXT_graphics_pipeline_library`, and timeline semaphores).

Designed as the graphics translation layer for the **[Pisco](https://github.com/buntatoes/pisco)** compatibility stack alongside the **[Vodka](https://github.com/buntatoes/vodka)** standalone Windows runtime and the **[Tonic](https://github.com/buntatoes/tonic)** SAPI 5 speech engine, Bitters is authored completely from scratch in **Zig** under the **Apache License 2.0 (Apache-2.0)** — with zero third-party translation source copied from upstream projects.

> [!IMPORTANT]
> **Early-Alpha Development Status:** Bitters includes from-scratch Vulkan 1.3/1.4 implementations for **DXGI** (`IDXGIFactory`–`6`, `IDXGISwapChain`), **Direct3D 12** (`d3d12.dll` + `d3d12core.dll`), **Direct3D 11 / 11.1** (`d3d11.dll`), **Direct3D 10 / 10.1** (`d3d10core.dll`), **Direct3D 9 / 9Ex** (`d3d9.dll` with fixed-function FVF + programmable pipelines), **Direct3D 8** (`d3d8.dll`), and built-in **DXIL (SM 6.x)**, **DXBC (SM 4.0–5.1)**, and **DXSO (SM 1.x–3.0)** to **SPIR-V 1.6** shader compilers. It is under active bring-up for real-world games and is not yet ready for general daily-driver gaming. See [docs/ROADMAP.md](docs/ROADMAP.md) for current progress.

> [!NOTE]
> **Hardware Support Matrix:**
> - **Distro-Agnostic Linux `x86_64` & CPUs:** Portable **`glibc 2.31`** + **`x86_64_v2`** default release builds (SSE4.2 + POPCNT + CMPXCHG16B, overridable via `-Dcpu=x86_64_v3` or `-Dcpu=native`) with runtime CPUID/`XGETBV(0)` AVX2/FMA SIMD dispatch (`src/simd/`) supporting **Intel 7000-series (7th Gen Kaby Lake) and up**, **AMD Ryzen / FX**, and VMs across **Arch / Manjaro**, **Pop!_OS / Ubuntu**, **Debian**, **Fedora**, **openSUSE**, and **standalone Solus Linux** with zero `SIGILL`.
> - **AMD (Verified):** Live-verified on an **AMD Ryzen CPU** and **AMD Radeon RX 7900 XT (Mesa RADV NAVI31)** on Linux (X11/XWayland and Wayland), with full **ReBAR** sub-allocation and GCN/RDNA/APU profiles.
> - **NVIDIA GTX 1000 – RTX 5000 (Experimental):** Built-in vendor profiles (`src/vk/vendor.zig`) support **NVIDIA Pascal (GTX 1050/1060/1070/1070 Ti/1080/1080 Ti+, GT 1030, MX150–350, Volta)** through **Blackwell (RTX 5000)** on proprietary 555–580+ and **Mesa NVK**, with strict Vulkan 1.3/1.4 feature negotiation, `OpKill` fallback, strict **256 MiB classic BAR protection** vs full **ReBAR** budget/spill (`VK_EXT_memory_budget`), persistent disk `VkPipelineCache` (`BITTERS_SHADER_CACHE_PATH`), `VK_EXT_graphics_pipeline_library`, HDR10 (ST2084), and VRR/tearing.
> - **Intel Gen9.5 – Arc / Xe3 (Experimental):** Built-in vendor profiles support **Intel Gen9.5 (HD/UHD 610–630)**, **Gen11 (Ice Lake)**, **Gen12 Xe**, **Arc Alchemist / Battlemage**, and **Xe2 / Xe3** on Mesa ANV Vulkan 1.3+, with unified-memory `HOST_CACHED` readbacks, hardware-queried alignments/format fallbacks, and full ReBAR / classic BAR handling. Hardware reports and patches are welcome — see [CONTRIBUTING.md](CONTRIBUTING.md).

---

## Key Design Goals

- **100% From-Scratch Zig Implementation**: Cross-compiles directly to Windows PE DLLs (`dxgi.dll`, `d3d12.dll`, `d3d12core.dll`, `d3d11.dll`, `d3d10core.dll`, `d3d9.dll`, `d3d8.dll`) for `x86_64-windows` and `i386-windows` (Win64 + WoW64 on Linux `x86_64`) using Zig's built-in cross-compiler — no MinGW/Meson container required. The entire implementation is pure Zig + Assembly with zero C/C++ source code; the only C-header files in the repository are 4 standard Vulkan ABI interop headers in `include/vulkan/` (`vulkan.h`, `vulkan_core.h`, `vulkan_win32.h`, `vk_platform.h`).
- **Vulkan 1.4-First Backend**: Targets modern Vulkan 1.3/1.4 features natively (`vkCmdBeginRendering` with dynamic render pass coalescing, `vkCmdPipelineBarrier2`, extended dynamic state, timeline semaphores, `ID3D11Query`, sRGB view aliasing via `VK_IMAGE_CREATE_EXTENDED_USAGE_BIT`, `Texture3D`, compute pipelines & UAVs, `VkBufferView` texel buffers, zero-copy `D3D11_MAP_WRITE_DISCARD` upload-ring sub-allocation, async `Flush`, and GPU-to-GPU blit `Present`) to minimize CPU overhead and pipeline hitching.
- **Built-In Shader Compiler**: Translates Direct3D bytecode (**DXIL** Shader Model 6.x, **DXBC** Shader Model 4.0–5.1 including VS/PS/GS/CS, TGSM, typed UAVs, UAV atomics, and `gather4*`, and **DXSO** Shader Model 1.1–3.0) directly into validated **SPIR-V 1.6** with zero external LLVM or third-party shader compiler runtime dependencies.
- **Inlined Graphics Spec & Frontend Modules**: Houses **Soju** (`src/soju/root.zig` + `include/vulkan/` C headers for Vulkan 1.4 & SPIR-V 1.6) and **Schnapps** (reserved future GLSL frontend) — see [docs/INLINED_SUBSYSTEMS.md](docs/INLINED_SUBSYSTEMS.md).
- **3-Tier Layered Compatibility & Direct-Hook (`GameHooks`) Architecture (`src/game_fixes.zig`, `src/engines/`, `src/games/`)**: Universal DXGI, Direct3D, SPIR-V, and Vulkan fixes stay in Tier 1 core subsystems with concrete `CorePolicy` defaults; reusable engine `PolicyOverrides` & hook bundles (`generic.zig`, `unity.zig`, `ue4.zig`, `ue5.zig`, `sdl_love.zig`, selectable via `PISCO_ENGINE`) live in Tier 2 `src/engines/`; and title-specific `PolicyOverrides` (`CorePolicy |> Engine.overrides |> Game.overrides`) and zero-overhead optional `GameHooks` (`on_init`, `on_swapchain_create`, `on_present`, `on_present_frame`, `on_create_shader`, `on_draw`, `on_clear`, `on_dispatch`) are isolated in Tier 3 `src/games/g<appid>_<slug>.zig` modules with zero cross-game bleed — see [docs/GAME_HOOKS.md](docs/GAME_HOOKS.md).
- **First-Class Vodka & Pisco Integration**: Pairs seamlessly with Vodka's dual **X11/XWayland** (`VK_KHR_xlib_surface`, default for Steam Overlay `LD_PRELOAD`) and opt-in native **Wayland** (`VK_KHR_wayland_surface`) WSI bridges, high-refresh **240Hz / 360Hz / 480Hz** triple-buffered swapchains, HDR10 (ST2084) & VRR/tearing, sleep-based frame pacing via `BITTERS_MAX_FPS` / `PISCO_FPS_LIMIT` (**500 FPS default ceiling**, `1`–`500` configurable, `0` or `unlimited` to disable — preventing runaway 3000+ FPS menu thermal spikes while letting games hit up to 500 FPS), persistent per-GPU `VkPipelineCache` (`BITTERS_SHADER_CACHE_PATH`), and fullscreen surface-extent scaling. Set `BITTERS_TRACE=1` for opt-in D3D11 diagnostic tracing.

---

## Branches

| Branch | Purpose |
| :--- | :--- |
| **`stable`** | Tested, verified milestone snapshots intended for integration into **Pisco**. |
| **`unstable`** | Active day-to-day development, shader compiler experiments, and new Direct3D API bring-up. |

---

## Building & Testing

Requires **Zig 0.17.1+**:

```bash
git clone https://github.com/buntatoes/bitters.git
cd bitters
zig build -Doptimize=ReleaseSafe
zig build test
```

Useful `build.zig` options:
- `-Doptimize=ReleaseSafe` — optimized build with safety checks (strips PE DLLs; omit or use `Debug` to preserve debug symbols). Default `x86_64` release targets use portable `x86_64_v2` (SSE4.2 + POPCNT + CMPXCHG16B) with runtime CPUID/`XGETBV(0)` AVX2/FMA dispatch (override locally with `-Dcpu=x86_64_v3` or `-Dcpu=native`).
- `-Dpe-dlls=false` — build only the host static library (`libbitters.a`) and Soju C headers (`zig-out/include/vulkan/`) without cross-compiling Windows PE DLLs.
- `-Dpe-archs=x86_64` — comma-separated subset of PE target architectures (`x86_64`, `i386`; default: `all`).

---

## Documentation

- [Architecture Overview](docs/ARCHITECTURE.md) — Layer stack, COM ABI layout, Vulkan 1.4 backend, memory allocator, and Vodka X11/XWayland + Wayland WSI integration.
- [3-Tier Compatibility & Game Hooks](docs/GAME_HOOKS.md) — Tier 1 Core, Tier 2 Engine Modules (`src/engines/`), Tier 3 Per-Game Modules (`src/games/`), `GameHooks` seams, and staging-to-core promotion workflow.
- [Shader Compiler Design](docs/SHADERS.md) — From-scratch DXIL (SM 6.x), DXBC (SM 4/5), and DXSO (SM 1–3) to SPIR-V 1.6 compiler pipeline.
- [Engineering Roadmap](docs/ROADMAP.md) — Completed milestones and planned work across DXGI and Direct3D 8–12.
- [Inlined Subsystems](docs/INLINED_SUBSYSTEMS.md) — Soju (`src/soju/root.zig` + `include/vulkan/`) and Schnapps.
- [Contributing Guidelines](CONTRIBUTING.md) — Engineering guidelines, coding conventions, and PR process.
- [Security Policy](SECURITY.md) — Responsible vulnerability reporting.

---

## Ecosystem

Bitters is the Direct3D/DXGI graphics layer of an Apache-2.0 Zig compatibility stack:

- **[Pisco](https://github.com/buntatoes/pisco)** — Steam Play compatibility tool, static Go launcher & companion CLIs (`pisco`, `pisco-regress`, `pisco-clean`), native Zig prefix/PE tooling, and inlined **Campari** / **Cask** / **Decant**.
- **[Vodka](https://github.com/buntatoes/vodka)** — Standalone Windows compatibility runtime built from scratch in Zig and inline assembly.
- **[Tonic](https://github.com/buntatoes/tonic)** — From-scratch SAPI 5 (`sapi.dll`) speech synthesis (Klatt formant TTS, optional host `libspeechd` bridge) & finite-grammar MFCC/DTW voice-command engine in Zig (early alpha).
- **[Coupe](https://github.com/buntatoes/coupe)**, **[Potato](https://github.com/buntatoes/potato)**, & **[Tumbler](https://github.com/buntatoes/tumbler)** — Companion Apache-2.0 Zig SIMD math (`libgraphene-1.0`), XR 1.1 loader/bridge (`libopenxr_loader.so` + `vodkaopenxr`), and AV1 decoder (`libdav1d` C-ABI) libraries.

---

## Licensing & Attribution

- **Source Code (Apache-2.0)**: All source code in this repository is `Copyright (c) 2026 buntatoes` and licensed under the **Apache License, Version 2.0** — see [LICENSE](LICENSE).
- **Name & Logo (All Rights Reserved)**: The **Bitters** name, wordmark, and logo (`assets/bitters-logo.png`) are `Copyright (c) 2026 buntatoes. All rights reserved.` The Apache-2.0 license does not grant trademark rights to use the Bitters name or logo except as required for reasonable and customary attribution.

## Trademarks & Non-Affiliation

- Vulkan, SPIR-V, and the Vulkan logo are trademarks or registered trademarks of The Khronos Group Inc.
- DirectX, Direct3D, DXGI, and Windows are trademarks or registered trademarks of Microsoft Corporation. Steam, Steam Play, and Proton are trademarks or registered trademarks of Valve Corporation. AMD, Radeon, and Ryzen are trademarks of Advanced Micro Devices, Inc. NVIDIA and GeForce are trademarks of NVIDIA Corporation. Intel and Arc are trademarks of Intel Corporation. All other trademarks and product names are the property of their respective owners.
- Bitters is an independent open-source project by `buntatoes` and is not affiliated with, endorsed by, or sponsored by The Khronos Group Inc., Microsoft Corporation, Valve Corporation, AMD, NVIDIA, or Intel.
