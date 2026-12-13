<p align="center">
  <img src="assets/bitters-logo.png" alt="Bitters Logo" width="140" />
</p>

<h1 align="center">Bitters</h1>

<p align="center">
  <strong>Direct3D 8–12 &amp; DXGI to Vulkan 1.4 translation layer built from scratch in Zig and H for <a href="https://github.com/buntatoes/pisco">Pisco</a> and <a href="https://github.com/buntatoes/shochu">Shochu</a> (currently aimed exclusively at FreeBSD).</strong>
</p>

<p align="center">
  <a href="LICENSE"><img alt="License: BSD-3-Clause" src="assets/badges/license-bsd3.svg" /></a>
  <img alt="Language: Zig" src="assets/badges/language-zig.svg" />
  <img alt="Backend: Vulkan 1.4" src="assets/badges/backend-vulkan14.svg" />
  <img alt="Status: Alpha" src="assets/badges/status-alpha.svg" />
</p>

---

> [!NOTE]
> **Developer's Note:** This project is in heavy development, things may break constantly, also keep in mind this is a solo dev'd project until more contribution occurs. Also note; i personally designed this project and bounced ideas off of AI, which assisted in its development.

**Bitters** is an early-alpha, from-scratch implementation of **DXGI**, **Direct3D 12** (`d3d12.dll` + `d3d12core.dll`), **Direct3D 11 / 11.1** (`d3d11.dll`), **Direct3D 10 / 10.1** (`d3d10core.dll`), **Direct3D 9 / 9Ex** (`d3d9.dll`), and **Direct3D 8** (`d3d8.dll`) on top of **Vulkan 1.3/1.4** (`VK_KHR_dynamic_rendering`, `VK_KHR_synchronization2`, `VK_EXT_graphics_pipeline_library`, and timeline semaphores).

Designed as the graphics translation layer for the **[Pisco](https://github.com/buntatoes/pisco)** compatibility stack alongside **[Shochu](https://github.com/buntatoes/shochu)** and **[Tonic](https://github.com/buntatoes/tonic)**, Bitters is written in **Zig**, **H**, and assembly under the **BSD 3-Clause License**, with zero third-party translation source copied from upstream projects.

## Key Capabilities

- **From-Scratch Cross-Compiled PE DLLs:** Cross-compiles directly to `dxgi.dll`, `d3d12.dll`, `d3d12core.dll`, `d3d11.dll`, `d3d10core.dll`, `d3d9.dll`, and `d3d8.dll` for `x86_64-windows`, `i386-windows`, and `aarch64-windows` using Zig's built-in cross-compiler and H (`hlc --emit-zig`) freestanding core modules (`src/vk/vendor_core.hln`, `src/shader/dxbc_container.hln`), alongside a host static library (`libbitters.a`), native H log-triage CLI (`tools/bitters_triage.hln`), and standard Vulkan C-ABI interop headers in `include/vulkan/`.
- **Vulkan 1.3/1.4 Backend:** Uses dynamic rendering with render pass coalescing, `vkCmdPipelineBarrier2`, extended dynamic state, timeline semaphores, persistent per-GPU `VkPipelineCache` (`BITTERS_SHADER_CACHE_PATH`), ReBAR sub-allocation with classic BAR fallback, HDR10 (ST2084), VRR/tearing, and configurable frame pacing (`BITTERS_MAX_FPS` / `PISCO_FPS_LIMIT`).
- **Built-In Shader Compilers:** Translates **DXIL** (SM 6.x), **DXBC** (SM 4.0–5.1), and **DXSO** (SM 1.1–3.0) directly into validated **SPIR-V 1.6** with zero external LLVM or shader-compiler runtime dependencies.
- **Inlined Subsystems:** Houses **Soju** (`src/soju/root.zig` + `include/vulkan/` for Vulkan 1.4 & SPIR-V 1.6) and **Schnapps** (reserved GLSL frontend) — see [docs/INLINED_SUBSYSTEMS.md](docs/INLINED_SUBSYSTEMS.md).
- **3-Tier Compatibility & `GameHooks` Architecture:** Pure spec behavior lives in Tier 1 core subsystems (`CorePolicy`), reusable engine policies and hooks live in Tier 2 `src/engines/`, and isolated per-title overrides live in Tier 3 `src/games/g<appid>_<slug>.zig` — see [docs/GAME_HOOKS.md](docs/GAME_HOOKS.md).
- **Hardware Support:** Currently aimed exclusively at FreeBSD `x86_64` (portable `x86_64_v2` baseline with runtime CPUID/`XGETBV(0)` AVX2/FMA SIMD dispatch; Linux targeting is paused for now). Primary live verification runs on AMD Mesa RADV, with built-in experimental vendor profiles (`src/vk/vendor.zig`) for NVIDIA (proprietary and Mesa NVK) and Intel (Mesa ANV).

## Branches

| Branch | Purpose |
| :--- | :--- |
| **`stable`** | Tested milestone snapshots intended for integration into **Pisco**. |
| **`unstable`** | Active day-to-day development, shader compiler work, and Direct3D API bring-up. |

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

Useful `build.zig` options:
- `-Doptimize=ReleaseSafe` — optimized build with safety checks (`x86_64_v2` baseline by default; override locally with `-Dcpu=x86_64_v3` or `-Dcpu=native`).
- `-Dpe-dlls=false` — build only the host static library (`libbitters.a`) and Soju C headers (`zig-out/include/vulkan/`).
- `-Dpe-archs=x86_64` — comma-separated subset of PE target architectures (`x86_64`, `i386`, `aarch64`; default: `all`).

## Documentation

- [Architecture Overview](docs/ARCHITECTURE.md) — Layer stack, COM ABI layout, Vulkan 1.4 backend, memory allocator, and Shochu WSI integration.
- [3-Tier Compatibility & Game Hooks](docs/GAME_HOOKS.md) — Tier 1 Core, Tier 2 Engine Modules, Tier 3 Per-Game Modules, and `GameHooks` seams.
- [Shader Compiler Design](docs/SHADERS.md) — From-scratch DXIL, DXBC, and DXSO to SPIR-V 1.6 compiler pipeline.
- [Engineering Roadmap](docs/ROADMAP.md) — Milestones and planned work across DXGI and Direct3D 8–12.
- [Inlined Subsystems](docs/INLINED_SUBSYSTEMS.md) — Soju and Schnapps namespaces.
- [Changelog](CHANGELOG.md) · [GitHub Releases](https://github.com/buntatoes/bitters/releases) · [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md)

## Ecosystem

Bitters is the Direct3D/DXGI graphics layer of the BSD-3-Clause Pisco compatibility stack:

- **[Pisco](https://github.com/buntatoes/pisco)** — Steam Play compatibility tool, native H launcher & regression gate (`pisco`, `pisco-regress`), V cleanup CLI (`pisco-clean`), native Zig prefix/PE tooling, and inlined **Campari** / **Cask** / **Decant**.
- **[Shochu](https://github.com/buntatoes/shochu)** — Standalone Windows compatibility runtime built from scratch in Zig, inline assembly, and H.
- **[Tonic](https://github.com/buntatoes/tonic)** — From-scratch SAPI 5 (`sapi.dll`) speech synthesis (Klatt formant TTS, optional host `libspeechd` bridge) & finite-grammar MFCC/DTW ASR engine in H.
- **[Coupe](https://github.com/buntatoes/coupe)**, **[Potato](https://github.com/buntatoes/potato)**, & **[Tumbler](https://github.com/buntatoes/tumbler)** — Companion geometry/math (`libgraphene-1.0` in H, `BSD-3-Clause`), OpenXR 1.1 loader/bridge (`libopenxr_loader.so` + `shochuopenxr` in Zig, `BSD-3-Clause`), and AV1 decoder (`libdav1d` C-ABI in Zig/Assembly, `BSD-3-Clause`) libraries.

## Licensing & Attribution

- **Source Code (BSD-3-Clause):** All source code in this repository is `Copyright (c) 2026 buntatoes` and licensed under the **BSD 3-Clause License** — see [LICENSE](LICENSE).
- **Name & Logo (All Rights Reserved):** The **Bitters** name, wordmark, and logo (`assets/bitters-logo.png`) are `Copyright (c) 2026 buntatoes. All rights reserved.` The BSD 3-Clause License does not grant trademark rights to use the Bitters name or logo except as required for reasonable and customary attribution.

## Trademarks & Non-Affiliation

- Vulkan, SPIR-V, and the Vulkan logo are trademarks or registered trademarks of The Khronos Group Inc.
- DirectX, Direct3D, DXGI, and Windows are trademarks or registered trademarks of Microsoft Corporation. Steam, Steam Play, and Proton are trademarks or registered trademarks of Valve Corporation. AMD, Radeon, and Ryzen are trademarks of Advanced Micro Devices, Inc. NVIDIA and GeForce are trademarks of NVIDIA Corporation. Intel and Arc are trademarks of Intel Corporation. All other trademarks and product names are the property of their respective owners.
- Bitters is an independent open-source project by `buntatoes` and is not affiliated with, endorsed by, or sponsored by The Khronos Group Inc., Microsoft Corporation, Valve Corporation, AMD, NVIDIA, or Intel.
