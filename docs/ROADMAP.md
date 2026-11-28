# Bitters Engineering Roadmap

Bitters is developed cleanly from scratch in focused, verifiable phases. Each milestone is tested live against real Windows PE64/PE32 test binaries under **Vodka** and validated on real Vulkan 1.4 hardware before promotion from `unstable` to `stable`.

---

## Phase 0 — Foundation & Documentation *(Current)*
- [x] Repository setup (`stable` & `unstable` branches, Apache-2.0 license, architecture & shader compiler specs).
- [x] Zig build scaffolding (`build.zig`) with multi-architecture PE target definitions (`x86_64-windows`, `i386-windows`, `aarch64-windows`).
- [ ] Minimalist branding & CI test workflow.

## Phase 1 — DXGI & Vulkan 1.4 Core Backend
- [ ] Pure-Zig Vulkan 1.4 dynamic loader (`vulkan-1.dll`) with extension negotiation.
- [ ] `dxgi.dll`: `CreateDXGIFactory` / `CreateDXGIFactory1` / `CreateDXGIFactory2`, `IDXGIAdapter1..4`, `IDXGIOutput`, `IDXGISwapChain` / `IDXGISwapChain1..3`.
- [ ] Segregated GPU memory allocator + timeline-semaphore resource retirement.
- [ ] Live windowed swapchain presentation (`VK_KHR_win32_surface` → Vodka Wayland WSI) with `FIFO` / `MAILBOX` / `IMMEDIATE` present modes.

## Phase 2 — Direct3D 11 Core & DXBC → SPIR-V Compiler
- [ ] `d3d11.dll`: `D3D11CreateDevice`, `D3D11CreateDeviceAndSwapChain`, `ID3D11Device`, `ID3D11DeviceContext` (immediate & deferred).
- [ ] Core resources: `Buffer`, `Texture1D/2D/3D`, `RenderTargetView`, `DepthStencilView`, `ShaderResourceView`, `UnorderedAccessView`, `SamplerState`, `InputLayout`.
- [ ] State objects: `BlendState`, `DepthStencilState`, `RasterizerState` lowered via Vulkan 1.4 dynamic rendering & dynamic state.
- [ ] Clean-room **DXBC (SM 4.0 / 5.0) → SPIR-V 1.6** compiler covering VS, PS, and CS stages.
- [ ] **Milestone Verification**: Compile and render real D3D11 HLSL shaders (indexed 3D mesh, textures, constant buffers, compute shader) live under Vodka.

## Phase 3 — Direct3D 10 & Direct3D 9 + DXSO Compiler
- [ ] `d3d10core.dll` & `d3d10_1.dll` thin frontends sharing the D3D11 backend.
- [ ] `d3d9.dll`: `Direct3DCreate9` / `Direct3DCreate9Ex`, `IDirect3DDevice9Ex`, vertex declarations, FVF, state blocks, queries, and surfaces.
- [ ] Clean-room **DXSO (SM 1.1 – 3.0) → SPIR-V 1.6** compiler + fixed-function pipeline synthesizer.
- [ ] `d3d8.dll` frontend layered over the D3D9 core.

## Phase 4 — Performance, Caching & Pisco Integration
- [ ] Dedicated Command Stream (CS) worker thread & lock-free staging ring.
- [ ] `VK_EXT_graphics_pipeline_library` async pipeline compilation + persistent BLAKE3 disk shader cache.
- [ ] Configuration file (`bitters.conf`) & HUD overlay (FPS, frametime, GPU load, shader compilation count).
- [ ] Full submodule integration into **Pisco** replacing upstream DXVK builds.
