# Bitters Engineering Roadmap

Bitters is developed from scratch with incremental, testable milestones. Each feature set is tested live against real Windows PE64/PE32 binaries and games under **Vodka** and **Pisco** and validated on real Vulkan 1.3/1.4 hardware before promotion from `unstable` to `stable`.

---

## Foundation, Soju & Per-Game Profiles *(Complete)*
- [x] Repository setup (`stable` & `unstable` branches, Apache-2.0 license, architecture & shader compiler specs).
- [x] Zig build system (`build.zig`) with multi-architecture PE target definitions (`-Dpe-dlls`, `-Dpe-archs=x86_64,i386,aarch64`, `-Doptimize=ReleaseSafe`).
- [x] **Soju** (`src/soju/root.zig` + `include/vulkan/` C headers) providing authoritative Vulkan 1.4 & SPIR-V 1.6 definitions and exported headers.
- [x] Minimalist branding (`assets/bitters-logo.png`) & `@Vector` SIMD kernel test suite (`src/simd/`).
- [x] Modular per-game graphics profiles under `src/games/` (dispatched via `src/game_fixes.zig`) isolating game-specific overrides from universal subsystems.

## DXGI, WSI & Vulkan 1.4 Core Backend *(Live-Verified on Vodka)*
- [x] Pure-Zig Vulkan 1.3/1.4 dynamic loader (`vulkan-1.dll`) with feature negotiation.
- [x] `dxgi.dll`: `CreateDXGIFactory` / `CreateDXGIFactory1` / `CreateDXGIFactory2`, `IDXGIAdapter1`, `IDXGIOutput`, `IDXGISwapChain` / `IDXGISwapChain1`.
- [x] Segregated GPU memory allocator, staging ring, Sync2 barrier tracker & timeline-semaphore resource retirement.
- [x] Dual WSI presentation via `VK_KHR_win32_surface` → Vodka **X11/XWayland** (`VK_KHR_xlib_surface`, default for Steam Overlay) and native **Wayland** (`VK_KHR_wayland_surface`) with `FIFO` / `MAILBOX` / `IMMEDIATE` present modes.
- [x] High-refresh **90–240Hz** triple-buffered `SyncInterval` swapchain support and X11/XWayland fullscreen surface-extent scaling.

## Direct3D 11 Core & DXBC → SPIR-V Compiler *(Active Bring-Up)*
- [x] `d3d11.dll`: `D3D11CreateDevice`, `D3D11CreateDeviceAndSwapChain`, `ID3D11Device`, `ID3D11DeviceContext` (exact Windows COM vtable layouts, live-verified under Vodka).
- [x] Core resources, queries & state objects: `Buffer`, `Texture2D`, `RenderTargetView`, `DepthStencilView`, `ShaderResourceView`, `UnorderedAccessView`, `SamplerState`, `InputLayout`, `BlendState`, `DepthStencilState`, `RasterizerState`, and `ID3D11Query` (event / occlusion / timestamp queries, `@Vector` state hashing & BLAKE3 shader keys).
- [x] Dynamic render pass coalescing across consecutive draws sharing render targets, plus async `Flush` and GPU-to-GPU blit `Present` path.
- [x] Opt-in D3D11 diagnostic tracing (`BITTERS_TRACE=1`).
- [x] From-scratch **DXBC (SM 4.0 / 5.1) → SSA IR → SPIR-V 1.6** compiler covering VS, PS, and CS stages (`spirv-val` verified for SPIR-V 1.6 / Vulkan 1.3 / Vulkan 1.4).
- [x] Experimental **NVIDIA (RTX 2000+)** and **Intel (Arc / Xe)** vendor profiles (`src/vk/vendor.zig`).
- [x] **3D Rendering & Real-Game Verification**: Live-verified full Vulkan 1.3/1.4 dynamic rendering 3D draws and full commercial Unity D3D11 gameplay (**9 Kings**, Playable) on AMD Radeon RX 7900 XT (RADV NAVI31) under Vodka/Pisco.

## Direct3D 12 & DXIL Compiler *(Implemented / Active Bring-Up)*
- [x] `d3d12.dll` & `d3d12core.dll`: Core D3D12 device, command queue, command allocator/list, root signature, pipeline state, descriptor heap, and fence frontends over Vulkan 1.3/1.4.
- [x] From-scratch **DXIL (Shader Model 6.x) → Bitters IR → SPIR-V 1.6** shader compiler (`src/shader/dxil.zig`).

## Direct3D 10, Direct3D 9 & Direct3D 8 + DXSO Compiler *(Implemented)*
- [x] `d3d10core.dll` thin frontend sharing the D3D11 backend (`src/d3d10/`).
- [x] `d3d9.dll`: `Direct3DCreate9` / `Direct3DCreate9Ex`, `IDirect3DDevice9Ex`, vertex declarations, FVF, state blocks, queries, and surfaces (`src/d3d9/`).
- [x] From-scratch **DXSO (SM 1.1 – 3.0) → SPIR-V 1.6** compiler (`src/shader/dxso.zig`) + fixed-function pipeline synthesizer.
- [x] `d3d8.dll` frontend layered over the D3D9 core (`src/d3d8/`).

## Pisco Integration & Planned Performance Features
- [x] Full submodule integration into **Pisco** (`bitters/`) replacing upstream Direct3D/DXGI translation layers.
- [ ] Dedicated Command Stream (CS) worker thread & lock-free staging ring.
- [ ] `VK_EXT_graphics_pipeline_library` async pipeline linking + persistent BLAKE3 disk shader cache.
- [ ] Configuration file (`bitters.conf`) & HUD overlay (FPS, frametime, GPU load, shader compilation count).
