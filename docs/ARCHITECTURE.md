# Bitters Architecture

Bitters is structured as a modular Direct3D-to-Vulkan translation stack built from scratch in **Zig**, cross-compiled into standard Windows PE DLLs (`dxgi.dll`, `d3d12.dll`, `d3d12core.dll`, `d3d11.dll`, `d3d10core.dll`, `d3d9.dll`, `d3d8.dll`) that execute directly under **Shochu** and **Pisco**.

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
|  Vulkan 1.3/1.4 Backend (vulkan-1.dll -> Shochu -> Host ICD)       |
|   - VK_KHR_win32_surface -> Shochu X11/XWayland (VK_KHR_xlib_surf) |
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

Bitters targets **Vulkan 1.4** (with strict Vulkan 1.3 spec-compliant negotiation and fallbacks across RADV, NVIDIA proprietary 555–580+, Mesa NVK, Intel ANV, VirtIO-GPU Venus, and `lavapipe`), backed by inlined **Soju** (`src/soju/root.zig` and `include/vulkan/` C headers):

- **Strict Feature, Limit & Format Negotiation (`src/vk/types.zig`, `src/vk/loader.zig`, `src/d3d11/executor.zig`, `src/d3d12/device.zig`)**:
  - Probes `vkGetPhysicalDeviceFeatures2` (chaining `VkPhysicalDeviceVulkan12Features` + `VkPhysicalDeviceVulkan13Features`), `vkGetPhysicalDeviceProperties2` (`VkPhysicalDeviceDriverProperties` for real `driverID`/`driverName` ICD detection), `vkEnumerateDeviceExtensionProperties`, and `vkGetPhysicalDeviceFormatProperties`.
  - Enables only host-supported features (`shaderDemoteToHelperInvocation`, `depthBiasClamp`, `textureCompressionBC`, `samplerAnisotropy`, `independentBlend`, `depthClamp`, `fillModeNonSolid`, `dualSrcBlend`, `shaderClipDistance`, `imageCubeArray`, `fragmentStoresAndAtomics`, `vertexPipelineStoresAndAtomics`, `robustBufferAccess`, plus optional `VK_EXT_graphics_pipeline_library`, `VK_EXT_memory_budget`, `VK_EXT_robustness2`, `VK_EXT_custom_border_color`, `VK_EXT_depth_clip_enable`).
  - Queries hardware limits (`minUniformBufferOffsetAlignment`, `minStorageBufferOffsetAlignment`, `optimalBufferCopyOffsetAlignment`, `nonCoherentAtomSize`, `maxMemoryAllocationCount`) instead of assuming RADV-only constants, and builds per-device format fallbacks (e.g., mapping `D24_UNORM_S8_UINT` → `D32_SFLOAT_S8_UINT` when unsupported).
- **Queue Topology**: Dedicated graphics+compute queue, optional async compute queue, and dedicated transfer queue when exposed by the physical device.
- **ReBAR-Aware Sub-Allocator (`src/vk/allocator.zig`, `src/vk/vendor.zig`)**: Live `vkAllocateMemory` / `vkFreeMemory` / persistent `vkMapMemory` chunk sub-allocator respecting `bufferImageGranularity`, `nonCoherentAtomSize`, and NVIDIA's 4096 `maxMemoryAllocationCount` ceiling across three hardware-aware domains:
  - `.device_local` (`DEVICE_LOCAL`, preferring non-`HOST_VISIBLE` VRAM on discrete GPUs to preserve BAR aperture)
  - `.host_visible_rebar`: When `rebar_mode == .full_rebar`, allocates dynamic/staging buffers in `DEVICE_LOCAL | HOST_VISIBLE | HOST_COHERENT` up to `rebar_budget_bytes` and spills cleanly to system RAM on budget limit or `VK_EXT_memory_budget` pressure; when `rebar_mode == .classic_256m_bar` (GTX 1000 Pascal, RTX 2000, or non-ReBAR GPUs), **strictly forbids `DEVICE_LOCAL`** staging to protect the 256 MiB PCIe BAR; when `rebar_mode == .unified_memory` (Intel iGPU / AMD APU), uses unified `DEVICE_LOCAL | HOST_VISIBLE | HOST_COHERENT`
  - `.host_cached_readback` (`HOST_VISIBLE | HOST_CACHED | HOST_COHERENT` for fast GPU → CPU readbacks on Intel iGPUs/Arc and NVIDIA)
- **Resource Lifetime Tracking**: Resources destroyed by the application are queued onto a timeline-semaphore retirement list and freed only once the GPU reaches the submission timeline value that last referenced them.

---

## 3. Command Recording, Render Pass Coalescing & Queries

### Current Implementation
- **Direct Command Recording, Pass Coalescing & State Deduplication (`src/d3d11/executor.zig`, `src/d3d11/resources.zig`, `src/d3d11/device.zig`)**:
  - `ID3D11DeviceContext` batches consecutive draws (up to `MAX_DRAWS_PER_BATCH = 65536` across `DESCRIPTOR_POOL_MAX_SETS = 32768` per slot) targeting the same render target / depth-stencil attachment set inside a single `vkCmdBeginRendering` dynamic render pass (`rendering_active`), ending and re-beginning only on target changes, clears, resource copies, or barrier hazards.
  - `PassBoundState` tracks active viewport, scissor, blend factor, stencil ref, vertex/index buffers, and descriptor-set binding signatures (`DescBindingSig`) to skip redundant Vulkan state and descriptor bindings across consecutive coalesced draws (gated by `GameFixFlags.dedup_pass_state`).
  - Double-buffered `FrameSlot` submission slots (`FRAMES_IN_FLIGHT = 2`, configurable to serial via `GameFixFlags.frames_in_flight = 1` or `force_strict_sync`) overlap CPU command recording with GPU execution, each owning an independent command buffer, fence, descriptor pool, upload ring, and deferred staging list.
  - Zero-copy `D3D11_MAP_WRITE_DISCARD` / `WRITE_NO_OVERWRITE` dynamic buffer mapping (`BufferBacking`, `MAX_BUFFER_BACKINGS = 8`, `mapBufferForCpu` / `unmapBufferForCpu`, gated by `GameFixFlags.direct_dynamic_map`): for dynamic non-UAV buffers while a frame slot is active, `WRITE_DISCARD` sub-allocates directly from the active slot's persistently-mapped `64 MiB` (`DYNAMIC_RING_SIZE`) upload ring (`active_is_ring`) for zero-copy CPU→GPU writes without per-map `vkWaitForFences` stalls, while UAV-capable buffers retain their single persistent `VkBuffer` so compute/PS UAV writes stay coherent; released buffers and textures reclaim GPU resources safely via epoch-tracked retirement (`g_buffer_release_hook` / `RetiredImage`).
  - **sRGB View Aliasing, `Texture3D`, Compute Pipelines & `VkBufferView` Texel Buffers (`src/d3d11/executor.zig`, `src/d3d11/resources.zig`)**: Non-depth `Texture2D` and `Texture3D` images are created with `VK_IMAGE_CREATE_MUTABLE_FORMAT_BIT | VK_IMAGE_CREATE_EXTENDED_USAGE_BIT` so `_SRGB` RTV/SRV views alias cleanly via `VkImageViewUsageCreateInfo` (omitting `STORAGE` on sRGB views). Dedicated compute pipeline caching (`compute_pipeline_cache`, `DispatchState`), up to 32 SRVs / 16 samplers / 8 UAVs (plus OM UAVs), and `VkBufferView` texel buffers back D3D11 `Dispatch` and shader UAV/SRV workloads.
  - **GPU-Ordered Buffer Copies, In-Flight Staging, Sync2 RAW Barriers & Multi-Mip/DSV Tracking (`src/vk/types.zig`, `src/vk/loader.zig`, `src/d3d11/executor.zig`, `src/d3d11/device.zig`)**: Buffer `CopyResource`, `CopySubresourceRegion`, `UpdateSubresource`, and staging readbacks execute via GPU-ordered `vkCmdCopyBuffer` commands with in-flight buffer staging and Vulkan Sync2 read-after-write (RAW) CB/VB/IB barriers rather than CPU shadow overwrites, ensuring compute/UAV-written and dynamically updated buffer contents remain coherent across draws, resizes, partial updates, and CPU readbacks; image layout and barrier tracking maintains per-mip / depth-stencil view (DSV) subresource state across multi-mip textures and depth attachments.
  - **Depth-Comparison Sampler Fallback (`src/shader/ir.zig`, `src/shader/root.zig`, `src/d3d11/executor.zig`)**: `DescriptorBinding.is_depth_compare` (for `sample_c`, `sample_c_lz`, `gather4_c`, `gather4_po_c`) is packed into bit 7 (`RET_TYPE_DEPTH_COMPARE = 0x80`, alongside `RET_TYPE_MASK = 0x03`) of `BindingReflection.ret_type`. `executor.zig` maintains a 1x1 6-layer `VK_FORMAT_D16_UNORM` dummy depth texture (cleared to `1.0`, exposing 2D/2DArray/Cube/CubeArray views), promotes uncreated SRV-only `R16_UNORM`/`R16_TYPELESS` textures bound to depth-compare slots to `.d16_unorm`, and falls back to the dummy depth view when an incompatible format is bound — verified at 0 unique `VK_LAYER_KHRONOS_validation` errors (eliminating `VUID-vkCmdDraw-None-06479`).
- **Async `Flush`, Window Liveness & Bounded `Present` (`src/d3d11/executor.zig`, `src/dxgi/swapchain.zig`)**: Command buffers submit asynchronously without stalling the CPU on `Flush`. `SwapChain.present` verifies window liveness via `IsWindow` (`isWindowValid`) and acquires swapchain images using a bounded `100ms` (`100_000_000` ns) `vkAcquireNextImageKHR` timeout so closing or unmapped Wayland/XWayland surfaces cannot deadlock render threads during shutdown, then performs GPU-to-GPU blits (`presentBackbufferToImage`) scaled to the live surface extent (with CPU staging fallback when needed).
- **Queries (`ID3D11Query`)**: Supports event, occlusion, and timestamp queries for engine synchronization and GPU profiling.
- **Diagnostic Tracing (`BITTERS_TRACE=1`)**: Opt-in tracing in `src/d3d11/trace.zig` emits structured D3D11/DXGI diagnostics when `BITTERS_TRACE=1` is set in the environment.
- **3-Tier Compatibility & Direct-Hook Architecture (`src/game_fixes.zig`, `src/engines/`, `src/games/`)**: Universal fixes stay in core modules; engine-wide policies and hooks (`generic.zig`, `unity.zig`, `ue4.zig`, `ue5.zig`, `sdl_love.zig`) and per-title profiles/hooks (`games/g<appid>_<slug>.zig`) are bound once at `DllMain` attach (`initFromProcess`) with zero overhead when `null` and zero cross-game bleed. See Section 6 and [docs/GAME_HOOKS.md](GAME_HOOKS.md).
- **Contract & Headless GPU Verification (`src/contracts_test.zig`, `src/d3d11/gpu_pipeline.zig`)**: `src/contracts_test.zig` locks down `IDXGISwapChain`–`IDXGISwapChain3` COM lifecycle invariants, swapchain/present hook isolation, frozen `CorePolicy`/`PolicyOverrides` flags, `StructuredBuffer<uint>` / TGSM 4-byte stride preservation and `sample_c_lz` `RET_TYPE_DEPTH_COMPARE` reflection, a headless Vulkan D3D11 `WRITE_DISCARD` + `WRITE_NO_OVERWRITE` dynamic batching golden-pixel readback test, and a headless Vulkan GPU-ordered `CopyResource` / `CopySubresourceRegion` / partial `UpdateSubresource` test preserving `ClearUnorderedAccessViewUint` GPU writes — alongside `src/d3d11/gpu_pipeline.zig` SPIR-V 1.6 render verification (`zig build test`).

### Planned Enhancements
- **Dedicated Command Stream (CS) Worker Thread**: Offload command-packet draining and `VkCommandBuffer` recording from the game thread onto a lock-free ring queue worker thread.

---

## 4. Pipeline State & Caching

### Current Implementation
- **Extended Dynamic State**: Viewport, scissor, cull mode, front face, primitive topology, depth/stencil enables, and blend constants are set dynamically via Vulkan 1.3/1.4 commands to reduce pipeline permutations.
- **In-Memory & Persistent Disk `VkPipelineCache`**: Compiled SPIR-V modules and graphics/compute pipelines are keyed with `@Vector` state hashes (with runtime CPUID/`XGETBV(0)` AVX2/FMA dispatch over a portable `x86_64_v2` baseline) and BLAKE3 shader keys, backed by per-GPU (`vendorID_deviceID_pipelineCacheUUID.bin`) persistent disk `VkPipelineCache` files via `BITTERS_SHADER_CACHE_PATH` to minimize shader stutter on NVIDIA proprietary and Intel ANV.
- **Graphics Pipeline Library (`VK_EXT_graphics_pipeline_library`)**: Negotiates `VK_EXT_graphics_pipeline_library` when exposed by the host ICD and wires `vendor_profile.prefer_gpl_fast_link` for fast pipeline linking.

---

## 5. WSI, HDR10, VRR & Shochu Integration

Bitters creates swapchains via `VK_KHR_win32_surface` + `VK_KHR_swapchain` on the application's `HWND`:

- **Dual X11/XWayland + Wayland WSI**: Under **Shochu**, `VK_KHR_win32_surface` maps by default to **X11 / XWayland** (`VK_KHR_xlib_surface`) for Steam Overlay `LD_PRELOAD` compatibility, or to native **Wayland** (`VK_KHR_wayland_surface`, with `wp_fractional_scale_v1`, `wp_linux_drm_syncobj_manager_v1` explicit sync, and `wp_tearing_control_manager_v1`) when opted in (`PISCO_ENABLE_WAYLAND=1` / `PROTON_ENABLE_WAYLAND=1` / `SHOCHU_FORCE_WAYLAND=1` / `GAMESCOPE_WAYLAND_DISPLAY`), as well as headless offscreen GPU swapchains during automated testing.
- **Strict Surface Capability Clamping**: Intersects optional `imageUsage` flags (such as `TRANSFER_SRC`) with `caps.supportedUsageFlags`, selects `compositeAlpha` from `caps.supportedCompositeAlpha`, and clamps `max_swapchain_images` strictly within `[caps.minImageCount, caps.maxImageCount]`.
- **HDR10, High-Refresh VRR / Tearing & Sleep-Based Frame Pacing**: Supports **HDR10** (`DXGI_COLOR_SPACE_RGB_FULL_G2084_NONE_P2020` <-> `VK_COLOR_SPACE_HDR10_ST2084_EXT` via `VK_EXT_swapchain_colorspace` and `vkSetHdrMetadataEXT`), high-refresh displays (**90–480Hz**, including 240Hz/360Hz/480Hz) with `VK_EXT_present_mode_fifo_latest_ready` and VRR/tearing present modes (`SyncInterval` `0` → `IMMEDIATE` / `MAILBOX`, `>= 1` → `FIFO` / `FIFO_LATEST_READY`), OS-sleep frame pacing driven by `BITTERS_MAX_FPS` (falling back to `PISCO_FPS_LIMIT`: **500 FPS default ceiling** when unset, `1`–`500` configurable, `0` or `unlimited` to disable, never CPU busy-wait spinning — guarding against runaway 3000+ FPS menu GPU thermal spikes while letting games hit up to 500 FPS), and fullscreen X11/XWayland surface-extent scaling.
- **Real Adapter Identity & Visibility Filters (`src/dxgi/adapter.zig`, `src/dxgi/factory.zig`, `src/d3d9/device.zig`)**: Reports real queried Vulkan physical-device vendor/device IDs across DXGI and D3D9 and honors `SHOCHU_HIDE_NVIDIA_GPU` / `SHOCHU_HIDE_AMD_GPU`.

---

## 6. 3-Tier Compatibility & Direct-Hook (`GameHooks`) Architecture

Bitters isolates engine-specific and title-specific graphics workarounds from universal DXGI/D3D/Vulkan core code using three tiers coordinated by `src/game_fixes.zig`:

- **Tier 1 (Universal Core)**: `src/dxgi/`, `src/d3d12/`, `src/d3d11/`, `src/d3d10/`, `src/d3d9/`, `src/d3d8/`, `src/shader/`, and `src/vk/` implement standard API behavior with concrete `CorePolicy` defaults and zero title-specific branches.
- **Tier 2 (Engine Modules)**: `src/engines/` (`registry.zig`, `generic.zig`, `unity.zig`, `ue4.zig`, `ue5.zig`, `sdl_love.zig`) provides reusable `EngineProfile` `PolicyOverrides` and hook bundles resolved by `EngineKind` or `PISCO_ENGINE`.
- **Tier 3 (Isolated Per-Game Modules)**: `src/games/` (`types.zig`, `registry.zig`, `g<appid>_<slug>.zig`) binds per-title `GameProfile` metadata, optional `PolicyOverrides` (resolved via `CorePolicy |> Engine.overrides |> Game.overrides`), and optional `GameHooks` (`on_init`, `on_swapchain_create`, `on_present`, `on_present_frame`, `on_create_shader`, `on_draw`, `on_clear`, `on_dispatch`) for registered titles (`g2784470_9kings.zig`, `g2379780_balatro.zig`, `g548430_drg.zig`, `g739630_phasmophobia.zig`) in cross-repo parity with Pisco, Shochu, and Tonic.

At `DLL_PROCESS_ATTACH` (`src/dxgi/dllmain.zig`, `src/d3d11/dllmain.zig`), `game_fixes.initFromProcess()` resolves the single active profile by Steam AppID (`PISCO_APPID` → `STEAM_COMPAT_APP_ID` → `SteamAppId`) or executable basename and composes per-game hooks over engine hooks (per-game takes final precedence; unbound `null` hooks incur zero overhead). Core swapchain paths in `src/dxgi/swapchain.zig` invoke `game_fixes.onSwapChainCreate` and `game_fixes.onPresent` directly. For full hook signatures, precedence rules, zero-bleed guarantees, and the staging-to-core promotion workflow, see [GAME_HOOKS.md](GAME_HOOKS.md).
