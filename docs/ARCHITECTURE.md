# Bitters Architecture

Bitters is structured as a modular Direct3D-to-Vulkan translation stack built from scratch in **Zig**, cross-compiled into standard Windows PE DLLs (`dxgi.dll`, `d3d12.dll`, `d3d12core.dll`, `d3d11.dll`, `d3d10core.dll`, `d3d9.dll`, `d3d8.dll`) that execute directly under **Vodka** and **Pisco**.

---

## Layered Architecture

```text
+-------------------------------------------------------------------+
|  Windows Application / Game (x86_64 / i386 PE)                    |
+-------------------------------------------------------------------+
|  COM Frontends (Win64 / stdcall ABI vtables)                      |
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
|   - 3-Tier Engine & Per-Game Hook Registry (src/game_fixes.zig,   |
|     src/engines/, src/games/ - direct GameHooks seams)            |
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

Every Direct3D and DXGI interface is defined with explicit `extern struct` vtables matching the exact Windows COM slot order and calling convention (`win64` on `x86_64-windows`, `stdcall` on `i386-windows`).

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
- **Direct Command Recording, Pass Coalescing & State Deduplication (`src/d3d11/executor.zig`, `src/d3d11/resources.zig`, `src/d3d11/device.zig`)**:
  - `ID3D11DeviceContext` batches consecutive draws (up to `MAX_DRAWS_PER_BATCH = 65536` across `DESCRIPTOR_POOL_MAX_SETS = 32768` per slot) targeting the same render target / depth-stencil attachment set inside a single `vkCmdBeginRendering` dynamic render pass (`rendering_active`), ending and re-beginning only on target changes, clears, resource copies, or barrier hazards.
  - `PassBoundState` tracks active viewport, scissor, blend factor, stencil ref, vertex/index buffers, and descriptor-set binding signatures (`DescBindingSig`) to skip redundant Vulkan state and descriptor bindings across consecutive coalesced draws (gated by `GameFixFlags.dedup_pass_state`).
  - Double-buffered `FrameSlot` submission slots (`FRAMES_IN_FLIGHT = 2`, configurable to serial via `GameFixFlags.frames_in_flight = 1` or `force_strict_sync`) overlap CPU command recording with GPU execution, each owning an independent command buffer, fence, descriptor pool, upload ring, and deferred staging list.
  - Persistent multi-buffered direct-mapped `D3D11_MAP_WRITE_DISCARD` / `WRITE_NO_OVERWRITE` buffers (`BufferBacking`, `MAX_BUFFER_BACKINGS = 8`, `mapBufferForCpu` / `unmapBufferForCpu`, gated by `GameFixFlags.direct_dynamic_map`) write directly into host-coherent Vulkan memory or the `64 MiB` (`DYNAMIC_RING_SIZE`) upload ring, eliminating full-buffer copies and mid-frame fence stalls; released buffers reclaim backings safely via epoch-tracked `g_buffer_release_hook` retirement.
- **Async `Flush`, Window Liveness & Bounded `Present` (`src/d3d11/executor.zig`, `src/dxgi/swapchain.zig`)**: Command buffers submit asynchronously without stalling the CPU on `Flush`. `SwapChain.present` verifies window liveness via `IsWindow` (`isWindowValid`) and acquires swapchain images using a bounded `100ms` (`100_000_000` ns) `vkAcquireNextImageKHR` timeout so closing or unmapped Wayland/XWayland surfaces cannot deadlock render threads during shutdown, then performs GPU-to-GPU blits (`presentBackbufferToImage`) scaled to the live surface extent (with CPU staging fallback when needed).
- **Queries (`ID3D11Query`)**: Supports event, occlusion, and timestamp queries for engine synchronization and GPU profiling.
- **Diagnostic Tracing (`BITTERS_TRACE=1`)**: Opt-in tracing in `src/d3d11/trace.zig` emits structured D3D11/DXGI diagnostics when `BITTERS_TRACE=1` is set in the environment.
- **3-Tier Compatibility & Direct-Hook Architecture (`src/game_fixes.zig`, `src/engines/`, `src/games/`)**: Universal fixes stay in core modules; engine-wide hooks (`unity.zig`, `ue4.zig`, `ue5.zig`, `sdl_love.zig`) and per-title profiles/hooks (`games/g<appid>_<slug>.zig`) are bound once at `DllMain` attach (`initFromProcess`) with zero overhead when `null` and zero cross-game bleed. See Section 6 and [docs/GAME_HOOKS.md](GAME_HOOKS.md).
- **Contract & Headless GPU Verification (`src/contracts_test.zig`, `src/d3d11/gpu_pipeline.zig`)**: `src/contracts_test.zig` locks down `IDXGISwapChain`–`IDXGISwapChain3` COM lifecycle invariants, swapchain/present hook isolation, frozen profile flags, and a headless Vulkan D3D11 `WRITE_DISCARD` + `WRITE_NO_OVERWRITE` dynamic batching golden-pixel readback test (verifying descriptor deduplication and staging texture readback), alongside `src/d3d11/gpu_pipeline.zig` SPIR-V 1.6 render verification (`zig build test`).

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

---

## 6. 3-Tier Compatibility & Direct-Hook (`GameHooks`) Architecture

Bitters isolates engine-specific and title-specific graphics workarounds from universal DXGI/D3D/Vulkan core code using three tiers coordinated by `src/game_fixes.zig`:

- **Tier 1 (Universal Core)**: `src/dxgi/`, `src/d3d12/`, `src/d3d11/`, `src/d3d10/`, `src/d3d9/`, `src/d3d8/`, `src/shader/`, and `src/vk/` implement standard API behavior with zero title-specific branches.
- **Tier 2 (Engine Modules)**: `src/engines/` (`registry.zig`, `unity.zig`, `ue4.zig`, `ue5.zig`, `sdl_love.zig`) provides reusable `EngineProfile` hook bundles resolved by `EngineKind`.
- **Tier 3 (Isolated Per-Game Modules)**: `src/games/` (`types.zig`, `registry.zig`, `g<appid>_<slug>.zig`) binds per-title `GameProfile` metadata, `GameFixFlags` (`force_strict_sync`, `prefer_mailbox_present`, `enable_d3d11_queries`, `scale_to_surface_extent`, `direct_dynamic_map`, `dedup_pass_state`, `frames_in_flight`), and optional `GameHooks` (`on_init`, `on_swapchain_create`, `on_present`, `on_create_shader`) for registered titles (`g2784470_9kings.zig`, `g2379780_balatro.zig`, `g548430_drg.zig`, `g739630_phasmophobia.zig`).

At `DLL_PROCESS_ATTACH` (`src/dxgi/dllmain.zig`, `src/d3d11/dllmain.zig`), `game_fixes.initFromProcess()` resolves the single active profile by Steam AppID (`PISCO_APPID` → `STEAM_COMPAT_APP_ID` → `SteamAppId`) or executable basename and composes per-game hooks over engine hooks (per-game takes final precedence; unbound `null` hooks incur zero overhead). Core swapchain paths in `src/dxgi/swapchain.zig` invoke `game_fixes.onSwapChainCreate` and `game_fixes.onPresent` directly. For full hook signatures, precedence rules, zero-bleed guarantees, and the staging-to-core promotion workflow, see [GAME_HOOKS.md](GAME_HOOKS.md).
