# Bitters Engineering Roadmap

Bitters is developed from scratch with incremental, testable milestones. Each feature set is tested live against real Windows PE64/PE32 binaries and games under **Shochu** and **Pisco** and validated on real Vulkan 1.3/1.4 hardware before promotion from `unstable` to `stable`.

---

## Foundation, Soju & Per-Game Profiles *(Complete)*
- [x] Repository setup (`stable` & `unstable` branches, Apache-2.0 license, architecture & shader compiler specs).
- [x] Zig build system (`build.zig`) with Windows PE target definitions (`-Dpe-dlls`, `-Dpe-archs=x86_64,i386`, `-Doptimize=ReleaseSafe`).
- [x] **Soju** (`src/soju/root.zig` + `include/vulkan/` C headers) providing authoritative Vulkan 1.4 & SPIR-V 1.6 definitions and exported headers.
- [x] Minimalist branding (`assets/bitters-logo.png`) & `@Vector` SIMD kernel test suite (`src/simd/`).
- [x] Modular per-game graphics profiles under `src/games/` (dispatched via `src/game_fixes.zig`) isolating game-specific overrides from universal subsystems.

## DXGI, WSI & Vulkan 1.4 Core Backend *(Live-Verified on Shochu)*
- [x] Pure-Zig Vulkan 1.3/1.4 dynamic loader (`vulkan-1.dll`) with strict `VkPhysicalDeviceFeatures2`, `VkPhysicalDeviceDriverProperties`, hardware limit, and format-property negotiation.
- [x] `dxgi.dll`: `CreateDXGIFactory` / `CreateDXGIFactory1` / `CreateDXGIFactory2`, `IDXGIAdapter1`, `IDXGIOutput`, `IDXGISwapChain` / `IDXGISwapChain1`–`3` (HDR10 ST2084 color space, `VK_EXT_present_mode_fifo_latest_ready` / VRR tearing, surface-cap clamping, and `SHOCHU_HIDE_*_GPU` filtering).
- [x] Live ReBAR-aware GPU sub-allocator (`src/vk/allocator.zig`) with `VK_EXT_memory_budget` pressure tracking, strict 256 MiB classic BAR protection, unified iGPU `HOST_CACHED` readbacks, Sync2 barrier tracker, & timeline-semaphore resource retirement.
- [x] Dual WSI presentation via `VK_KHR_win32_surface` → Shochu **X11/XWayland** (`VK_KHR_xlib_surface`, default for Steam Overlay) and native **Wayland** (`VK_KHR_wayland_surface`) with `FIFO` / `FIFO_LATEST_READY` / `MAILBOX` / `IMMEDIATE` present modes.
- [x] High-refresh **90–480Hz** triple-buffered `SyncInterval` swapchain support, sleep-based `BITTERS_MAX_FPS` / `PISCO_FPS_LIMIT` frame pacer (**500 FPS default ceiling**), and X11/XWayland fullscreen surface-extent scaling.

## Direct3D 11 Core & DXBC → SPIR-V Compiler *(Active Bring-Up)*
- [x] `d3d11.dll`: `D3D11CreateDevice`, `D3D11CreateDeviceAndSwapChain`, `ID3D11Device`, `ID3D11DeviceContext` (exact Windows COM vtable layouts, live-verified under Shochu).
- [x] Core resources, queries & state objects: `Buffer`, `Texture2D`, `Texture3D`, `RenderTargetView`, `DepthStencilView`, `ShaderResourceView`, `UnorderedAccessView`, `VkBufferView` texel buffers, sRGB view aliasing (`VK_IMAGE_CREATE_MUTABLE_FORMAT_BIT | VK_IMAGE_CREATE_EXTENDED_USAGE_BIT` + `VkImageViewUsageCreateInfo`), `SamplerState`, `InputLayout`, `BlendState`, `DepthStencilState`, `RasterizerState`, and `ID3D11Query` (event / occlusion / timestamp queries, portable `x86_64_v2` + runtime AVX2 `@Vector` state hashing & BLAKE3 shader keys).
- [x] Dynamic render pass coalescing across consecutive draws sharing render targets, zero-copy `D3D11_MAP_WRITE_DISCARD` upload-ring sub-allocation for dynamic non-UAV buffers, dedicated compute pipeline caching (`Dispatch` + OM/CS UAVs), GPU-ordered `vkCmdCopyBuffer` paths with in-flight buffer staging and Vulkan Sync2 RAW CB/VB/IB barriers for buffer `CopyResource` / `CopySubresourceRegion` / `UpdateSubresource` / staging readbacks, multi-mip/DSV subresource tracking, deferred `RetiredImage` reclamation, plus async `Flush` and GPU-to-GPU blit `Present` path.
- [x] Opt-in D3D11 diagnostic tracing (`BITTERS_TRACE=1`).
- [x] From-scratch **DXBC (SM 4.0 / 5.1) → SSA IR → SPIR-V 1.6** compiler covering VS, PS, GS (`emit`/`cut`/`dcl_stream`), and CS stages (`spirv-val` verified for SPIR-V 1.6 / Vulkan 1.3 / Vulkan 1.4, with SPIR-V `Invariant` on `SV_Position`, PS interpolation qualifiers, `OpDemoteToHelperInvocation` → `OpKill` fallback, `dcl_tgsm_raw` / `dcl_tgsm_structured` and `dcl_resource_structured` stride preservation in `src/shader/ir.zig`, out-of-stride `.load_structured` lane clamping in `src/shader/spirv.zig`, typed UAV loads/stores & integer/immediate UAV atomics, `gather4`/`gather4_c`/`gather4_po`/`gather4_po_c`, and `sample_c`/`gather4_c` `RET_TYPE_DEPTH_COMPARE` reflection + 1x1 6-layer `VK_FORMAT_D16_UNORM` dummy depth fallback eliminating `VUID-vkCmdDraw-None-06479`).
- [x] Multi-vendor profiles (`src/vk/vendor.zig`) covering **AMD GCN / RDNA / APU (verified)**, **NVIDIA GTX 1000 (Pascal) – RTX 5000 (Blackwell)** (proprietary 555–580+ & Mesa NVK), **Intel Gen9.5 / Gen11 / Gen12 Xe / Arc / Xe2 / Xe3** (Mesa ANV), VirtIO-GPU Venus, and `lavapipe`.
- [x] Persistent per-GPU disk `VkPipelineCache` (`BITTERS_SHADER_CACHE_PATH`) & `VK_EXT_graphics_pipeline_library` hook.
- [x] **3D Rendering & Real-Game Verification**: Live-verified full Vulkan 1.3/1.4 dynamic rendering 3D draws, full commercial Unity D3D11 gameplay (**9 Kings**, Playable), full UE 4.27 D3D11 3D Space Rig & UI rendering with 0 unique `VK_LAYER_KHRONOS_validation` errors plus recent SPIR-V `Invariant`/interpolation, Sync2 RAW CB/VB/IB barrier, in-flight buffer staging, and multi-mip/DSV tracking fixes (**Deep Rock Galactic**, AppID `548430`, In Progress), and Unity 6 Main Menu GPU frame presentation (**Phasmophobia**, AppID `739630`, In Progress) on AMD Radeon RX 7900 XT (RADV NAVI31) under Shochu/Pisco; active D3D11/D3D12 bring-up also tracks **Kletka** (`1699480`, UE5), **Hunt: Showdown** (`594650`, CryEngine D3D12), and **Lethal Company** (`1966720`, Unity D3D11).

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
- [x] Persistent disk `VkPipelineCache` (`BITTERS_SHADER_CACHE_PATH`) & `VK_EXT_graphics_pipeline_library` device negotiation.
- [ ] Dedicated Command Stream (CS) worker thread & lock-free staging ring.
- [ ] Full asynchronous multi-stage `VK_EXT_graphics_pipeline_library` background linking pool.
- [ ] Configuration file (`bitters.conf`) & HUD overlay (FPS, frametime, GPU load, shader compilation count).
