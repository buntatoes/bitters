# Bitters Architecture

Bitters is structured as a modular, clean-room Direct3D-to-Vulkan translation stack written in **Zig**, cross-compiled into standard Windows PE DLLs (`dxgi.dll`, `d3d11.dll`, `d3d10core.dll`, `d3d9.dll`, `d3d8.dll`) that execute directly under **Vodka** and **Pisco**.

---

## Layered Architecture

```
+-------------------------------------------------------------------+
|  Windows Application / Game (x86_64 / i386 / aarch64 PE)          |
+-------------------------------------------------------------------+
|  COM Frontends (Win64 / stdcall ABI vtables)                      |
|   - dxgi.dll     (IDXGIFactory1..6, IDXGIAdapter1..4, SwapChain)  |
|   - d3d11.dll    (ID3D11Device, Immediate/Deferred Context, Views)|
|   - d3d10core.dll(ID3D10Device -> shared D3D11 core)              |
|   - d3d9.dll     (IDirect3D9Ex, IDirect3DDevice9Ex, Fixed-Func)   |
|   - d3d8.dll     (IDirect3D8 -> D3D9 core bridge)                 |
+-------------------------------------------------------------------+
|  Shader Translation Engine (Pure Zig)                             |
|   - DXBC (SM 4.0 - 5.1) -> Bitters IR -> SPIR-V 1.6               |
|   - DXSO (SM 1.1 - 3.0) -> Bitters IR -> SPIR-V 1.6               |
|   - Fixed-Function D3D9/D3D8 Vertex/Pixel Shader Synthesizer      |
+-------------------------------------------------------------------+
|  Core Rendering & Command Engine                                  |
|   - Command Stream (CS) Worker Thread & Lock-Free Ring Queue      |
|   - Sub-Allocated GPU Memory & Staging Ring Allocator             |
|   - Pipeline Library & Disk Shader Cache (BLAKE3-keyed)           |
|   - Automatic Image Layout & Sync2 Barrier Tracker                |
+-------------------------------------------------------------------+
|  Vulkan 1.4 Backend (vulkan-1.dll -> Vodka -> Host Vulkan ICD)    |
|   - VK_KHR_win32_surface -> Vodka Wayland WSI                     |
|   - Dynamic Rendering (vkCmdBeginRendering)                       |
|   - Synchronization2 (vkCmdPipelineBarrier2 / vkQueueSubmit2)     |
|   - Timeline Semaphores & Dynamic State 3                         |
+-------------------------------------------------------------------+
```

---

## 1. COM ABI & Multi-Architecture PE Exports

Every Direct3D and DXGI interface is defined with explicit `extern struct` vtables matching the exact Windows COM slot order and calling convention (`win64` on `x86_64-windows`, `stdcall` on `i386-windows`, `aapcs` on `aarch64-windows`).

- Reference counting (`AddRef` / `Release`) uses lock-free atomic counters (`std.atomic.Value(u32)`).
- `QueryInterface` validates exact 16-byte `GUID` values and supports interface inheritance hierarchies (`IUnknown` → `IDXGIObject` → `IDXGIDeviceSubObject` → `IDXGISwapChain3`, etc.).
- Cross-DLL internal interfaces (such as `IDXGIDevice` ↔ `ID3D11Device` ↔ `IDXGISwapChain`) share a private Bitters interface GUID so `dxgi.dll` and `d3d11.dll` coordinate directly on the same underlying Vulkan device and queues.

---

## 2. Vulkan 1.4 Device & Memory Subsystem

Bitters targets **Vulkan 1.4** (with graceful fallback to Vulkan 1.3 + KHR extensions where needed):

- **Queue Topology**: Dedicated graphics+compute queue, optional async compute queue, and dedicated transfer queue when exposed by the physical device.
- **Memory Allocator**: Segregated free-list / buddy sub-allocator over large `VkDeviceMemory` chunks (`64 MiB`–`256 MiB`) separated by memory domain:
  - `DEVICE_LOCAL` (textures, static vertex/index buffers, render targets)
  - `HOST_VISIBLE | HOST_COHERENT | DEVICE_LOCAL` (ReBAR / resizable BAR fast dynamic buffers)
  - `HOST_VISIBLE | HOST_CACHED` (GPU → CPU readback staging buffers)
- **Resource Lifetime Tracking**: Resources destroyed by the application are queued onto a timeline-semaphore retirement list and freed only once the GPU reaches the submission timeline value that last referenced them.

---

## 3. Command Stream (CS) & Automatic Barrier Tracking

To avoid stalling the application thread during draw-call submission:

1. `ID3D11DeviceContext` / `IDirect3DDevice9` methods record compact, cache-friendly command packets into a per-frame ring buffer.
2. A dedicated **Command Stream (CS) thread** drains packets, resolves dirty pipeline state, emits optimal `VkImageMemoryBarrier2` / `VkBufferMemoryBarrier2` transitions, and records `VkCommandBuffer` batches.
3. `D3D11_MAP_WRITE_DISCARD` maps directly into a lock-free per-frame staging slice without waiting for prior GPU frames to retire.

---

## 4. Pipeline State & Disk Cache

Pipeline stutter is minimized through three mechanisms:

- **Extended Dynamic State**: Viewport, scissor, cull mode, front face, primitive topology, depth/stencil enables, and blend constants are set dynamically via Vulkan 1.3/1.4 commands rather than baking permutations into pipelines.
- **Graphics Pipeline Library (`VK_EXT_graphics_pipeline_library`)**: Vertex input, pre-rasterization shaders, fragment shader, and fragment output state are compiled independently and linked asynchronously.
- **Persistent Disk Cache**: Compiled SPIR-V modules and `VkPipelineCache` blobs are keyed by BLAKE3 hash of the input bytecode + driver UUID and stored in `$BITTERS_CACHE_DIR` (or `$STEAM_COMPAT_SHADER_PATH` when launched by Pisco).

---

## 5. WSI & Vodka Integration

Bitters creates swapchains via `VK_KHR_win32_surface` + `VK_KHR_swapchain` on the application's `HWND`:

- Under **Vodka**, `VK_KHR_win32_surface` transparently maps to native Wayland (`VK_KHR_wayland_surface`) with fractional scaling (`wp_fractional_scale_v1`) or headless offscreen GPU swapchains during automated testing.
- Present modes map `SyncInterval == 0` to `IMMEDIATE` / `MAILBOX` (when tearing is allowed) and `SyncInterval >= 1` to `FIFO`.
