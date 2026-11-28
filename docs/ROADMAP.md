# Bitters Engineering Roadmap

Bitters is developed cleanly from scratch in focused, verifiable phases. Each milestone is tested live against real Windows PE64/PE32 test binaries under **Vodka** and validated on real Vulkan 1.4 hardware before promotion from `unstable` to `stable`.

---

## Phase 0 — Foundation & Documentation *(Complete)*
- [x] Repository setup (`stable` & `unstable` branches, Apache-2.0 license, architecture & shader compiler specs).
- [x] Zig build scaffolding (`build.zig`) with multi-architecture PE target definitions (`x86_64-windows`, `i386-windows`, `aarch64-windows`).
- [x] Minimalist branding (`assets/bitters-logo.png`) & `@Vector` SIMD kernel test suite (`src/simd/`).

## Phase 1 — DXGI & Vulkan 1.4 Core Backend *(Live-Verified on Vodka)*
- [x] Pure-Zig Vulkan 1.3/1.4 dynamic loader (`vulkan-1.dll`) with feature negotiation.
- [x] `dxgi.dll`: `CreateDXGIFactory` / `CreateDXGIFactory1` / `CreateDXGIFactory2`, `IDXGIAdapter1`, `IDXGIOutput`, `IDXGISwapChain` / `IDXGISwapChain1`.
- [x] Segregated GPU memory allocator, staging ring, Sync2 barrier tracker & timeline-semaphore resource retirement.
- [x] Live PE64 adapter enumeration & swapchain presentation (`VK_KHR_win32_surface` → Vodka Wayland WSI) with `FIFO` / `MAILBOX` / `IMMEDIATE` present modes.

## Phase 2 — Direct3D 11 Core & DXBC → SPIR-V Compiler *(In Progress)*
- [x] `d3d11.dll`: `D3D11CreateDevice`, `D3D11CreateDeviceAndSwapChain`, `ID3D11Device`, `ID3D11DeviceContext` (exact Windows COM vtable layouts, live-verified under Vodka).
- [x] Core resources & state objects: `Buffer`, `Texture2D`, `RenderTargetView`, `DepthStencilView`, `ShaderResourceView`, `UnorderedAccessView`, `SamplerState`, `InputLayout`, `BlendState`, `DepthStencilState`, `RasterizerState` (`@Vector` state hashing & BLAKE3 shader keys).
- [x] From-scratch **DXBC (SM 4.0 / 5.0) → SSA IR → SPIR-V 1.6** compiler covering VS, PS, and CS stages (`spirv-val` verified for SPIR-V 1.6 / Vulkan 1.3 / Vulkan 1.4).
- [x] Experimental **NVIDIA (RTX 2000+)** and **Intel (Arc / Xe)** vendor profiles (`src/vk/vendor.zig`).
- [x] **Milestone Verification**: Live-verified full Vulkan 1.3/1.4 dynamic rendering 3D cube draw (`DXBC -> SPIR-V 1.6 -> vkCmdBeginRendering + vkCmdDrawIndexed + Sync2 barriers + MVP constant buffer`) on AMD Radeon RX 7900 XT (RADV NAVI31) under Vodka (`19,712` lit framebuffer pixels read back).

## Phase 3 — Direct3D 10 & Direct3D 9 + DXSO Compiler
- [ ] `d3d10core.dll` & `d3d10_1.dll` thin frontends sharing the D3D11 backend.
- [ ] `d3d9.dll`: `Direct3DCreate9` / `Direct3DCreate9Ex`, `IDirect3DDevice9Ex`, vertex declarations, FVF, state blocks, queries, and surfaces.
- [ ] From-scratch **DXSO (SM 1.1 – 3.0) → SPIR-V 1.6** compiler + fixed-function pipeline synthesizer.
- [ ] `d3d8.dll` frontend layered over the D3D9 core.

## Phase 4 — Performance, Caching & Pisco Integration
- [ ] Dedicated Command Stream (CS) worker thread & lock-free staging ring.
- [ ] `VK_EXT_graphics_pipeline_library` async pipeline compilation + persistent BLAKE3 disk shader cache.
- [ ] Configuration file (`bitters.conf`) & HUD overlay (FPS, frametime, GPU load, shader compilation count).
- [ ] Full submodule integration into **Pisco** replacing upstream DXVK builds.
