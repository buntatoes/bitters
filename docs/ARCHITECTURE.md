# Bitters Architecture

Bitters is structured as a modular Direct3D-to-Vulkan translation stack built from scratch in **Zig**, cross-compiled into standard Windows PE DLLs (`dxgi.dll`, `d3d12.dll`, `d3d12core.dll`, `d3d11.dll`, `d3d10core.dll`, `d3d9.dll`, `d3d8.dll`) that execute directly under **Vodka** and **Pisco**.

---

## Layered Architecture

```text
+-------------------------------------------------------------------+
|  Windows Application / Game (x86_64 / i386 / aarch64 PE)          |
+-------------------------------------------------------------------+
|  COM Frontends (Win64 / stdcall / aapcs ABI vtables)              |
|   - dxgi.dll       (IDXGIFactory1..6, IDXGIAdapter1..4, SwapChain)|
|   - d3d12.dll /    (ID3D12Device, CommandQueue/List, RootSig,     |
|     d3d12core.dll   PSO, DescriptorHeaps, Fences)                 |
|   - d3d11.dll      (ID3D11Device, Context, Views, ID3D11Query)    |
|   - d3d10core.dll  (ID3D10Device -> shared D3D11 core)            |
|   - d3d9.dll       (IDirect3D9Ex, IDirect3DDevice9Ex, Fixed-Func) |
|   - d3d8.dll       (IDirect3D8 -> D3D9 core bridge)               |
+-------------------------------------------------------------------+
|  Shader Translation Engine (Pure Zig, src/shader/)                |
|   - DXIL (SM 6.x)       -> Bitters IR -> SPIR-V 1.6               |
|   - DXBC (SM 4.0 - 5.1) -> Bitters IR -> SPIR-V 1.6               |
|   - DXSO (SM 1.1 - 3.0) -> Bitters IR -> SPIR-V 1.6               |
|   - Fixed-Function D3D9/D3D8 Vertex/Pixel Shader Synthesizer      |
+-------------------------------------------------------------------+
|  Core Rendering, Command & Profile Engine                         |
|   - Dynamic Render Pass Coalescing & Async Flush / Blit Present   |
|   - Sub-Allocated GPU Memory & Staging Ring Allocator             |
|   - Automatic Image Layout & Sync2 Barrier Tracker                |
|   - Modular Per-Game Profiles (src/games/ + src/game_fixes.zig)   |
|   - Inlined Soju Vulkan 1.4 / SPIR-V 1.6 Specs (src/soju/)        |
+-------------------------------------------------------------------+
|  Vulkan 1.3/1.4 Backend (vulkan-1.dll -> Vodka -> Host ICD)       |
|   - VK_KHR_win32_surface -> Vodka X11/XWayland (VK_KHR_xlib_surf) |
|     or opt-in Wayland WSI (VK_KHR_wayland_surface)                |
|   - Dynamic Rendering (vkCmdBeginRendering)                       |
|   - Synchronization2 (vkCmdPipelineBarrier2 / vkQueueSubmit2)     |
|   - Timeline Semaphores & Extended Dynamic State                  |
+-------------------------------------------------------------------+
```

---

## 1. COM ABI & Multi-Architecture PE Exports

Every Direct3D and DXGI interface is defined with explicit `extern struct` vtables matching the exact Windows COM slot order and calling convention (`win64` on `x86_64-windows`, `stdcall` on `i386-windows`, `aapcs` on `aarch64-windows`).

- Reference counting (`AddRef` / `Release`) uses lock-free atomic counters (`std.atomic.Value(u32)`).
- `QueryInterface` validates exact 16-byte `GUID` values and supports interface inheritance hierarchies (`IUnknown` → `IDXGIObject` → `IDXGIDeviceSubObject` → `IDXGISwapChain3`, etc.).
- Cross-DLL internal interfaces (such as `IDXGIDevice` ↔ `ID3D11Device` ↔ `IDXGISwapChain`) share a private Bitters interface GUID so `dxgi.dll`, `d3d12.dll`/`d3d12core.dll`, and `d3d11.dll` coordinate directly on the same underlying Vulkan device and queues.

---

## 2. Vulkan 1.3/1.4 Device, Soju & Memory Subsystem

Bitters targets **Vulkan 1.4** (with graceful fallback to Vulkan 1.3 + KHR extensions where needed), backed by inlined **Soju** (`src/soju/root.zig` and `include/vulkan/` C headers):

- **Queue Topology**: Dedicated graphics+compute queue, optional async compute queue, and dedicated transfer queue when exposed by the physical device.
- **Memory Allocator**: Segregated free-list / buddy sub-allocator over large `VkDeviceMemory` chunks (`64 MiB`–`256 MiB`) separated by memory domain:
  - `DEVICE_LOCAL` (textures, static vertex/index buffers, render targets)
  - `HOST_VISIBLE | HOST_COHERENT | DEVICE_LOCAL` (ReBAR / resizable BAR fast dynamic buffers)
  - `HOST_VISIBLE | HOST_CACHED` (GPU → CPU readback staging buffers)
- **Resource Lifetime Tracking**: Resources destroyed by the application are queued onto a timeline-semaphore retirement list and freed only once the GPU reaches the submission timeline value that last referenced them.

---

## 3. Command Recording, Render Pass Coalescing & Queries

### Current Implementation
- **Direct Command Recording with Dynamic Render Pass Coalescing**: `ID3D11DeviceContext` batches consecutive draws targeting the same render target / depth-stencil attachment set inside a single `vkCmdBeginRendering` dynamic render pass, ending and re-beginning only on target changes, clears, resource copies, or barrier hazards.
- **Async `Flush` & GPU-to-GPU Blit `Present`**: Command buffers are submitted asynchronously without stalling the CPU on `Flush`, and swapchain `Present` performs GPU-to-GPU blits into the acquired swapchain image (scaling cleanly to the live surface extent when the backbuffer resolution differs from the fullscreen/window surface).
- **Queries (`ID3D11Query`)**: Supports event, occlusion, and timestamp queries for engine synchronization and GPU profiling.
- **Diagnostic Tracing (`BITTERS_TRACE=1`)**: Opt-in tracing in `src/d3d11/trace.zig` emits structured D3D11/DXGI diagnostics when `BITTERS_TRACE=1` is set in the environment.
- **Per-Game Profiles (`src/games/` + `src/game_fixes.zig`)**: Universal fixes stay in core modules; game-specific behavioral overrides (such as strict sync, mailbox preference, query flags, or surface-extent scaling) are isolated in per-title files under `src/games/`.

### Planned Enhancements
- **Dedicated Command Stream (CS) Worker Thread**: Offload command-packet draining and `VkCommandBuffer` recording from the game thread onto a lock-free ring queue worker thread.

---

## 4. Pipeline State & Caching

### Current Implementation
- **Extended Dynamic State**: Viewport, scissor, cull mode, front face, primitive topology, depth/stencil enables, and blend constants are set dynamically via Vulkan 1.3/1.4 commands to reduce pipeline permutations.
- **In-Memory Pipeline & Shader Caching**: Compiled SPIR-V modules and graphics/compute pipelines are keyed with `@Vector` state hashes and BLAKE3 shader keys inside the device session.

### Planned Enhancements
- **Graphics Pipeline Library (`VK_EXT_graphics_pipeline_library`)**: Independent asynchronous compilation and linking of vertex input, pre-rasterization, fragment shader, and fragment output pipeline libraries.
- **Persistent Disk Shader Cache**: Persist BLAKE3-keyed compiled SPIR-V modules and `VkPipelineCache` blobs on disk across game launches.

---

## 5. WSI & Vodka Integration

Bitters creates swapchains via `VK_KHR_win32_surface` + `VK_KHR_swapchain` on the application's `HWND`:

- **Dual X11/XWayland + Wayland WSI**: Under **Vodka**, `VK_KHR_win32_surface` maps by default to **X11 / XWayland** (`VK_KHR_xlib_surface`) for Steam Overlay `LD_PRELOAD` compatibility, or to native **Wayland** (`VK_KHR_wayland_surface`, with `wp_fractional_scale_v1`) when opted in (`PISCO_ENABLE_WAYLAND=1` / `PROTON_ENABLE_WAYLAND=1` / `VODKA_FORCE_WAYLAND=1` / `GAMESCOPE_WAYLAND_DISPLAY`), as well as headless offscreen GPU swapchains during automated testing.
- **High-FPS Triple-Buffered `SyncInterval` Swapchain Handling**: Supports high-refresh displays (**90–240Hz**) with triple-buffered swapchain image counts, fullscreen X11/XWayland surface-extent scaling, and `SyncInterval` mapping (`0` → `IMMEDIATE` / `MAILBOX` when available, `>= 1` → `FIFO`).
