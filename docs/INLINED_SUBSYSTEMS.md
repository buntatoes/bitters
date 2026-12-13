# Bitters — Inlined Subsystems

To keep graphics specifications, shader compilation, and Direct3D-to-Vulkan translation unified without repository bloat, the following **from-scratch Zig subsystems** are inlined directly inside **Bitters**.

---

## 1. Soju (`src/soju/root.zig` + `include/vulkan/` + `src/vk/` + `src/shader/`)
- **Replaces:** `Vulkan-Headers` and `SPIRV-Headers` submodules in Pisco
- **What It Is:** Bitters' inlined **Vulkan 1.4 and SPIR-V 1.6 specification definitions, Zig ABI bindings, and exported C interoperability headers**. `src/soju/root.zig` unifies Bitters' Vulkan type/loader definitions (`src/vk/types.zig`, `src/vk/loader.zig`) and SPIR-V 1.6 definitions (`src/shader/spirv.zig`), while `include/vulkan/` (`vulkan.h`, `vulkan_core.h`, `vulkan_win32.h`, `vk_platform.h`) is installed into `zig-out/include/vulkan/` by `zig build`. Keeping Soju inside Bitters eliminates external header submodules while giving Pisco, Shochu, and VR bridges (`Campari` / `Potato`) a single authoritative source of Vulkan and SPIR-V constants and struct layouts.
- **Trademark Note:** Compatible with the Khronos Vulkan and SPIR-V specifications (Apache-2.0 spec/registry). Vulkan and SPIR-V are registered trademarks of The Khronos Group Inc.

## 2. Schnapps (`src/shader/` — Optional Future GLSL Frontend)
- **Replaces:** `glslang` submodule in Pisco *(dropped from Pisco's active build; zero current dependents)*
- **What It Is:** Reserved inlined namespace for a future **from-scratch Zig GLSL / ESSL frontend** (`src/shader/glsl.zig`) feeding Bitters' existing typed SSA IR (`src/shader/ir.zig`) → SPIR-V 1.6 emitter (`src/shader/spirv.zig`). Bitters already compiles DXBC (SM 4/5), DXIL (SM 6+), and DXSO (SM 1–3) natively without `glslang`; adding GLSL support later only requires a frontend parser module inside Bitters rather than a standalone repository.
