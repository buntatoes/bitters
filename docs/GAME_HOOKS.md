# Bitters 3-Tier Graphics Compatibility & Direct-Hook (`GameHooks`) Architecture

Bitters uses a **3-Tier Core + Engine + Direct-Hook (`GameHooks`) Architecture** to isolate title-specific DXGI, Direct3D, and Vulkan workarounds without introducing game-specific branches into universal graphics subsystems or risking regressions in verified playable titles.

---

## 1. The 3-Tier Architecture

```text
+-------------------------------------------------------------------------+
| Tier 3: Isolated Per-Game Modules (`src/games/`)                        |
|   - One file per title: `g<appid>_<slug>.hln`                           |
|   - Registered in `src/games/registry.hln` (`game_profile_at`)          |
|   - Declares `GameProfile` (metadata, `PolicyOverrides`, `GameHooks`)   |
+------------------------------------+------------------------------------+
                                     | composed over (per-game wins)
+------------------------------------v------------------------------------+
| Tier 2: Engine Modules (`src/engines/`)                                 |
|   - Reusable bundles: `generic.hln`, `unity.hln`, `ue4.hln`, `ue5.hln`, |
|     `sdl_love.hln`, `source.hln`                                        |
|   - Resolved by `EngineKind` via `src/engines/registry.hln`             |
|   - Declares `EngineProfile` (`kind`, `name`, `PolicyOverrides`, hooks) |
+------------------------------------+------------------------------------+
                                     | bound at DllMain attach via
                                     | `src/game_fixes.hln`
+------------------------------------v------------------------------------+
| Tier 1: Universal Core (`src/dxgi/`, `src/d3d11/`, `src/d3d12/`, etc.)  |
|   - Standard DXGI / D3D8–12 / SPIR-V 1.6 / Vulkan 1.4 implementations   |
|   - Zero game-specific `if (is_game_x)` branches                        |
|   - Invokes direct hook seams (`swapchain.zig`, `dllmain.zig`, etc.)    |
+-------------------------------------------------------------------------+
```

### Tier Breakdown

| Tier | Location | Responsibility |
| :--- | :--- | :--- |
| **Tier 1 — Universal Core** | `src/dxgi/`, `src/d3d12/`, `src/d3d11/`, `src/d3d10/`, `src/d3d9/`, `src/d3d8/`, `src/shader/`, `src/vk/` | Standard DXGI, Direct3D, shader translation, and Vulkan behavior with concrete `CorePolicy` defaults benefiting every game. Contains **zero** title-specific branches; calls into `src/game_fixes.zig` only at explicit hook seams. |
| **Tier 2 — Engine Modules** | `src/engines/` (`registry.hln`, `generic.hln`, `unity.hln`, `ue4.hln`, `ue5.hln`, `sdl_love.hln`, `source.hln`) | Reusable graphics `PolicyOverrides` and hooks scoped to an engine (`EngineKind`: `.unity`, `.ue4`, `.ue5`, `.sdl_love`, `.source`, `.custom`, `.generic`; also selectable via `SHOCHU_ENGINE`). Automatically composed beneath any game profile targeting that engine. |
| **Tier 3 — Isolated Per-Game Modules** | `src/games/` (`types.hln`, `registry.hln`, `g<appid>_<slug>.hln`) | Title-specific metadata, optional `PolicyOverrides` (`CorePolicy |> Engine.overrides |> Game.overrides`), and optional `GameHooks` function pointers. Current profiles include `g2784470_9kings.hln` (9 Kings, Unity, `playable`), `g2379780_balatro.hln` (Balatro, SDL2/LOVE2D, `playable`), `g548430_drg.hln` (Deep Rock Galactic, UE4, `in_progress`), `g739630_phasmophobia.hln` (Phasmophobia, Unity 6, `in_progress`), `g374320_ds3.hln` (DARK SOULS III, Generic, `in_progress`), and `g550_l4d2.hln` (Left 4 Dead 2, Source, `playable`). |

---

## 2. Profile Resolution & `DllMain` Process Binding

When a game loads Bitters (`dxgi.dll` or `d3d11.dll`), `src/dxgi/dllmain.zig` and `src/d3d11/dllmain.zig` invoke `core.game_fixes.initFromProcess()` on `DLL_PROCESS_ATTACH` (`reason == 1`):

1. **One-Time Process Identification**: `initFromProcess()` guards against repeated initialization (`g_initialized`), reads the active Steam AppID via `GetEnvironmentVariableA` in priority order (`SHOCHU_APPID`, then `STEAM_COMPAT_APP_ID`, then `SteamAppId`), reads `SHOCHU_ENGINE` for Tier-2 engine inheritance, and queries the host executable path via `GetModuleFileNameA(null, ...)`.
2. **Profile Resolution (`src/games/registry.hln`)**: `set_active_process_with_engine` extracts the executable basename and calls `games.resolve_game`. Resolution checks registered profiles by exact `appid` first, then falls back to a case-insensitive executable basename match. Unmatched titles inherit the `SHOCHU_ENGINE` engine module when set (otherwise `.generic`), with all hooks `nil`.
3. **Layered Policy & Hook Composition (`src/game_fixes.hln`)**: `bind_profile` resolves the matching `EngineProfile` via `engines.resolve_engine`, computes `CorePolicy |> Engine.overrides |> Game.overrides`, composes the active hook table via `compose_hooks`, and invokes `on_init` if bound. Remaining Zig callers reach the H router through the ABI bridge in `src/game_fixes.zig`.

---

## 3. Core Hook Seams (`GameHooks`) & Composition Precedence

Shared types live in `src/games/types.hln` and are bridged into Zig by `src/game_fixes.zig`.

### `GameHooks` VTable

```zig
pub const GameHooks = struct {
    /// Called once when the active profile is bound during DllMain attach.
    on_init: ?*const fn (exe_basename: []const u8) void = null,
    /// Called right before creating/recreating the Vulkan swapchain.
    on_swapchain_create: ?*const fn (info: *SwapChainCreateHookInfo) void = null,
    /// Called at the start of IDXGISwapChain::Present (can adjust sync_interval or flags).
    on_present: ?*const fn (info: *PresentHookInfo) void = null,
    /// Called right before GPU swapchain presentation with active GPU/backbuffer handles.
    on_present_frame: ?*const fn (info: *PresentFrameHookInfo) void = null,
    /// Called when creating a D3D shader (stage: 0=VS,1=PS,2=CS,3=GS,4=HS,5=DS).
    on_create_shader: ?*const fn (stage: u8, bytecode_len: usize) void = null,
    /// Called before recording a D3D11 draw into Vulkan.
    on_draw: ?*const fn (info: *DrawHookInfo) void = null,
    /// Called when clearing an RTV or DSV.
    on_clear: ?*const fn (info: *ClearHookInfo) void = null,
    /// Called before recording a D3D11 compute dispatch.
    on_dispatch: ?*const fn (info: *DispatchHookInfo) void = null,
};
```

Supporting types:
- `SwapChainCreateHookInfo`: `{ width: u32, height: u32, sync_interval: u32, allow_tearing: bool, scale_to_surface_extent: bool }`
- `PresentHookInfo`: `{ sync_interval: u32, flags: u32, backbuffer_w: u32, backbuffer_h: u32, surface_w: u32, surface_h: u32 }`
- `CorePolicy` (alias `GameFixFlags`) & `PolicyOverrides` (`?T = null`, layered via `CorePolicy |> Engine.overrides |> Game.overrides`):
  - `force_strict_sync: bool = false`
  - `prefer_mailbox_present: bool = false`
  - `enable_d3d11_queries: bool = true`
  - `scale_to_surface_extent: bool = true`
  - `direct_dynamic_map: bool = true` (kill-switch for persistent multi-buffered `BufferBacking` direct mapping on `D3D11_MAP_WRITE_DISCARD` / `WRITE_NO_OVERWRITE`)
  - `dedup_pass_state: bool = true` (kill-switch for `PassBoundState` dynamic-rendering viewport/scissor/VB/IB/descriptor deduplication)
  - `frames_in_flight: u8 = 2` (overlapped `FrameSlot` submission count; set to `1` to force strict serial submission per title)
  - `enable_geometry_shaders: bool = true`
  - `enable_reflected_descriptors: bool = true`
  - `enable_depth_only_null_ps: bool = true`
  - `enable_trace_frame_dump: bool = false`

### Direct Core Wiring & Precedence

Every hook defaults to `null`. When unbound (`null`), dispatch reduces to a null-pointer check with **zero heap allocation and zero runtime overhead**.

| Hook Seam | Dispatcher in `src/game_fixes.zig` | Core Call Site | Composition / Precedence |
| :--- | :--- | :--- | :--- |
| `on_init` | `bindProfile` | `src/dxgi/dllmain.zig`, `src/d3d11/dllmain.zig` (`initFromProcess`) | `game.on_init orelse engine.on_init` (per-game replaces engine). |
| `on_swapchain_create` | `onSwapChainCreate` | `src/dxgi/swapchain.zig` (before Vulkan present-mode selection and swapchain creation/recreation) | Engine runs first, then per-game, so per-game adjustments to `*SwapChainCreateHookInfo` take final precedence. |
| `on_present` | `onPresent` | `src/dxgi/swapchain.zig` (`present` — start of `IDXGISwapChain::Present`) | Engine runs first, then per-game, so per-game adjustments to `*PresentHookInfo` (`sync_interval`, `flags`) take final precedence. |
| `on_present_frame` | `onPresentFrame` | `src/d3d11/device.zig` (prior to GPU swapchain presentation) | Engine runs first, then per-game, gated by `activeHooks().on_present_frame != null`. |
| `on_create_shader` | `onCreateShader` | Exposed by `src/game_fixes.zig` for D3D shader creation paths (`stage`: `0=VS, 1=PS, 2=CS, 3=GS, 4=HS, 5=DS`) | Engine runs first, then per-game, so per-game shader hooks observe/override after engine hooks. |
| `on_draw` | `onDraw` | `src/d3d11/device.zig` (before recording a D3D11 draw into Vulkan) | Engine runs first, then per-game, gated by `activeHooks().on_draw != null`. |
| `on_clear` | `onClear` | `src/d3d11/device.zig` (on RTV/DSV clears) | Engine runs first, then per-game, gated by `activeHooks().on_clear != null`. |
| `on_dispatch` | `onDispatch` | `src/d3d11/device.zig` (before recording a D3D11 compute dispatch) | Engine runs first, then per-game, gated by `activeHooks().on_dispatch != null`. |

Declarative `GameFixFlags` are also queried via `game_fixes.activeFlags()` in Core — for example, `scale_to_surface_extent` in `src/dxgi/swapchain.zig`, `enable_d3d11_queries` in `src/d3d11/device.zig`, and `direct_dynamic_map` / `dedup_pass_state` / `frames_in_flight` in `src/d3d11/executor.zig`. Any game profile can opt out of a fast-path in one line without touching Core.

---

## 4. Zero Cross-Game Bleed Guarantee

- **Single Active Binding**: Exactly one `GameProfile` and its associated `EngineProfile` are bound in process state (`g_active_profile`, `g_active_engine`, `g_active_hooks`) at `DllMain` attach. Hooks belonging to any other game are never referenced or executed.
- **Verified Isolation & Behavioral Contracts (`src/contracts_test.zig`, `src/d3d11/gpu_pipeline.zig`)**: Binding a new profile completely replaces the previous profile's hooks with zero residual state; `src/contracts_test.zig` locks down `IDXGISwapChain`–`IDXGISwapChain3` COM invariants, swapchain/present hook isolation, frozen profile flags, and a headless Vulkan D3D11 `WRITE_DISCARD` + `WRITE_NO_OVERWRITE` dynamic batching golden-pixel readback test alongside `src/d3d11/gpu_pipeline.zig` (`zig build test`).
- **Clean Core**: Core swapchain, device, and shader code interacts only with the generic hook dispatchers in `src/game_fixes.zig`, never branching on AppIDs or executable names.

---

## 5. Staging-to-Core Promotion Workflow

The 3-tier model provides a disciplined path from initial game bring-up to universal graphics improvements:

1. **Stage in Tier 3 (`src/games/g<appid>_<slug>.hln`)**: Prototype title-specific swapchain, present, or shader hooks strictly inside the title's isolated module. Verified playable games cannot be regressed by in-progress bring-up work.
2. **Generalize to Tier 2 (`src/engines/<engine>.hln`)**: When multiple games on the same engine (Unity, UE4, UE5, SDL2 / LOVE2D, or Source) require the same graphics adjustment, lift the hook into the corresponding engine module so all titles on that engine share it cleanly while retaining per-game override capability.
3. **Promote to Tier 1 (Universal Core)**: Once root-caused to standard DXGI, Direct3D, SPIR-V, or Vulkan semantics and verified against existing playable titles and `zig build test`, implement the proper behavior in Core and remove the temporary Tier 2/3 hook.

---

## 6. Example: Adding a Per-Game Module with a Direct Hook

1. Create `src/games/g123456_example.zig`:

```zig
// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes

const types = @import("types.zig");

fn onSwapChainCreate(info: *types.SwapChainCreateHookInfo) void {
    // Example: force tearing-capable presentation for a title that stalls under FIFO.
    info.allow_tearing = true;
}

fn onPresent(info: *types.PresentHookInfo) void {
    // Example: unlock VSync on Present for this title only.
    info.sync_interval = 0;
}

pub const profile = types.GameProfile{
    .appid = "123456",
    .name = "Example Title",
    .engine = .ue4,
    .status = .in_progress,
    .executables = &.{"ExampleGame-Win64-Shipping.exe"},
    .overrides = .{
        .enable_d3d11_queries = true,
        .scale_to_surface_extent = true,
    },
    .hooks = .{
        .on_swapchain_create = onSwapChainCreate,
        .on_present = onPresent,
    },
};
```

2. Register it in `src/games/registry.zig`:

```zig
const g123456_example = @import("g123456_example.zig");

pub const all_profiles = [_]types.GameProfile{
    g2784470_9kings.profile,
    g548430_drg.profile,
    g123456_example.profile,
};
```

3. Verify compilation and hook isolation with `zig build test`.
