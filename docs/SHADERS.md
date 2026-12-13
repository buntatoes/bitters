# Bitters Shader Compiler Design

Bitters includes a zero-dependency shader compiler built from scratch in **Zig** (`src/shader/`) that translates Direct3D binary shader formats (**DXIL**, **DXBC**, and **DXSO**) directly into **SPIR-V 1.6**.

---

## Supported Bytecode Formats

| Input Format | Direct3D APIs | Shader Models | Source Module | Target Output |
| :--- | :--- | :--- | :--- | :--- |
| **DXIL** (LLVM bitcode in DXBC `DXIL` container) | D3D12 | SM 6.0 – 6.x | `src/shader/dxil.zig` | SPIR-V 1.6 |
| **DXBC** (`"DXBC"` container + `SHDR`/`SHEX` chunks) | D3D10, D3D10.1, D3D11 | SM 4.0, 4.1, 5.0, 5.1 | `src/shader/dxbc.zig` | SPIR-V 1.6 |
| **DXSO** (D3D9 binary token stream) | D3D8, D3D9 | VS/PS 1.1 – 3.0 | `src/shader/dxso.zig` | SPIR-V 1.6 |
| **Fixed-Function Pipeline State** | D3D8, D3D9 | FFP T&L + Texture Stages | `src/d3d9/` | SPIR-V 1.6 |

---

## Compiler Pipeline

```text
  DXIL / DXBC / DXSO Bytecode
          |
          v
  [1. Container & Front-End Parser]
   - DXIL: Parses DXBC DXIL chunk, LLVM bitcode blocks, metadata & dx.op intrinsics
   - DXBC: Validates header, chunk offsets, ISGN/OSGN/OSG5/PCSG/RDEF/SHDR/SHEX
   - DXSO: Decodes D3D8/D3D9 shader version token, declarations & instruction stream
   - Extracts input/output semantics, resource bindings, and constant buffers
          |
          v
  [2. Instruction Decoder -> Bitters SSA/CFG IR (src/shader/ir.zig)]
   - Normalizes swizzles, write masks, modifiers (abs, neg, sat)
   - Reconstructs structured control flow (if/else/endif, loop/break/continue, switch)
   - Tracks register types (f32, i32, u32, f64) for typeless DXBC registers
   - Preserves declared structured buffer (`dcl_resource_structured`) and TGSM
     (`dcl_tgsm_structured`) strides in `findOrCreateBinding` / `findOrCreateTgsm`
     so fallback defaults never overwrite explicit byte strides
          |
          v
  [3. Optimization & Legalization Passes]
   - Dead code elimination & constant folding
   - Coordinate-system legalization (Direct3D top-left / [0,1] depth -> Vulkan)
   - Binding slot remapping to flat Vulkan descriptor sets
   - Sample/Gather/Load/Store coordinate & LOD legalization
          |
          v
  [4. SPIR-V 1.6 Binary Emitter (src/shader/spirv.zig)]
   - Emits valid SPIR-V header (magic 0x07230203, version 1.6)
   - Generates Capability, MemoryModel, EntryPoint, ExecutionMode, Decoration,
     Type, Constant, Global Variable, and Function sections in strict spec order
   - Emits SPIR-V `Invariant` on `SV_Position` and lowers pixel shader
     interpolation qualifiers (`NoPerspective`, `Flat`, `Centroid`, `Sample`)
   - Clamps out-of-stride `.load_structured` vector lanes to preserve valid
     structured buffer element boundaries
```

---

## Descriptor & Binding Layout

Bitters maps Direct3D shader resource slots onto a predictable Vulkan descriptor layout so pipeline layouts can be shared across shaders:

- **Constant Buffers (`b0..b13`)**: Uniform buffers (or push descriptors / dynamic UBOs for small frequently updated constants).
- **Shader Resource Views (`t0..t127`)**: Sampled images and storage/uniform texel buffers.
- **Samplers (`s0..s15`)**: Separate `VkSampler` descriptors matching Direct3D's decoupled texture + sampler model.
- **Unordered Access Views (`u0..u63`), Typed UAVs & Atomics**: Storage images, storage buffers (`coherent` when marked globally coherent), typed UAV loads/stores (`ld_uav_typed`, `store_uav_typed`), and integer/immediate UAV atomics (`atomic_and`/`or`/`xor`/`iadd`/`imax`/`imin`/`umax`/`umin`/`cmp_store` and `imm_atomic_*`).
- **Geometry Shaders (`GS`) & Gather Ops**: Supports DXBC Geometry Shader stream declarations and emission (`dcl_stream`, `emit`, `cut`, `emitthencut`, `emit_stream`, `cut_stream`, `emitthencut_stream`) alongside `gather4`, `gather4_c`, `gather4_po`, and `gather4_po_c`.
- **Structured Buffers & Threadgroup Shared Memory (TGSM)**: `src/shader/ir.zig` supports raw and structured TGSM (`dcl_tgsm_raw`, `dcl_tgsm_structured`) and preserves declared byte strides for `dcl_resource_structured` (`findOrCreateBinding`) and `dcl_tgsm_structured` (`findOrCreateTgsm`) rather than allowing fallback default strides to overwrite them, and `src/shader/spirv.zig` clamps out-of-stride `.load_structured` lanes when loading multi-component vectors from structured elements.
- **Depth-Comparison Sampler Reflection (`sample_c` / `gather4_c`)**: `src/shader/ir.zig` tracks `is_depth_compare` on `DescriptorBinding` for `sample_c`, `sample_c_lz`, `gather4_c`, and `gather4_po_c`, and `src/shader/root.zig` packs that flag into bit 7 (`RET_TYPE_DEPTH_COMPARE = 0x80`, masked alongside `RET_TYPE_MASK = 0x03`) of `BindingReflection.ret_type` without expanding the ABI struct size. `src/d3d11/executor.zig` uses this metadata to promote SRV-only `R16_UNORM`/`R16_TYPELESS` textures bound to depth-compare slots to `VK_FORMAT_D16_UNORM` and to fall back to a 1x1 6-layer `VK_FORMAT_D16_UNORM` dummy depth texture (2D/2DArray/Cube/CubeArray views cleared to `1.0`) when an incompatible format is bound, eliminating `VUID-vkCmdDraw-None-06479` validation errors.

---

## Coordinate & Convention Differences Handled

1. **Viewport Y-Axis**: Handled via Vulkan 1.1+ negative viewport height (`height = -vp.Height`, `y = vp.TopLeftY + vp.Height`) so shaders do not need per-draw Y-flip patching.
2. **Depth Range**: Direct3D `[0, 1]` clip-space Z matches Vulkan's native `[0, 1]` depth range directly (zero Z-remap overhead).
3. **Half-Pixel Offset (D3D9)**: Compensated cleanly in the vertex shader epilogue for D3D9/D3D8 titles.
4. **Clip/Cull Distances & Point Size**: Lowered to `BuiltIn ClipDistance`, `BuiltIn CullDistance`, and `BuiltIn PointSize`.
5. **Fragment Discard (`OpDemoteToHelperInvocation` vs `OpKill`)**: Uses `OpDemoteToHelperInvocation` when `shaderDemoteToHelperInvocation` is negotiated on the host Vulkan device, falling back cleanly to `OpKill` on ICDs/hardware that do not expose helper-invocation demotion.
6. **Position Invariance & Interpolation Qualifiers (`SV_Position` & PS Inputs)**: Decorates vertex `SV_Position` outputs with SPIR-V `Invariant` to prevent Z-fighting across multi-pass depth pre-passes, and lowers DXBC pixel shader input interpolation modes (`nointerpolation`, `noperspective`, `centroid`, `sample`) to matching SPIR-V decorations.

---

## Testing Strategy

Every compiler stage is covered by deterministic Zig unit tests (`zig build test`) verifying:
- DXIL, DXBC, and DXSO container parsing on malformed and valid streams.
- Exact SPIR-V binary structural validity (magic, section ordering, SSA ID bounds, and `spirv-val` conformance checks when available on the host).
- End-to-end GPU execution under Shochu against real Vulkan 1.3/1.4 hardware (triangle, textured quad, compute buffer, depth-tested 3D mesh, and commercial game shaders).
