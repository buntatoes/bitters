// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Windows Direct3D 12 COM ABI definitions, IIDs/CLSIDs, enums, and exact
// cross-architecture (x86_64, i386, aarch64) descriptor structs.

const std = @import("std");
const abi = @import("../com/abi.zig");
const dxgi = @import("../dxgi/types.zig");
const d3d12_h = @import("d3d12_core_h");

pub const Guid = abi.Guid;
pub const win_cc = abi.win_cc;
pub const D3D12_SDK_VERSION: u32 = 614;

/// Exact public Windows COM IIDs & CLSIDs for Direct3D 12.
pub const IID = struct {
    pub const ID3DBlob = Guid.from(0x8BA5FB08, 0x5195, 0x40E2, 0xAC, 0x58, 0x0D, 0x98, 0x9C, 0x3A, 0x01, 0x02);

    pub const ID3D12Object = Guid.from(0xC4FEC28F, 0x7966, 0x4E95, 0x9F, 0x94, 0xF4, 0x31, 0xCB, 0x56, 0xC3, 0xB8);
    pub const ID3D12DeviceChild = Guid.from(0x905DB94B, 0xA00C, 0x4140, 0x9D, 0xF5, 0x2B, 0x64, 0xCA, 0x9E, 0xA3, 0x57);
    pub const ID3D12Pageable = Guid.from(0x63EE58FB, 0x1268, 0x4835, 0x86, 0xDA, 0xF0, 0x08, 0xCE, 0x62, 0xF0, 0xD6);

    pub const ID3D12RootSignature = Guid.from(0xC54A6B66, 0x72DF, 0x4EE8, 0x8B, 0xE5, 0xA9, 0x46, 0xA1, 0x42, 0x92, 0x14);
    pub const ID3D12RootSignatureDeserializer = Guid.from(0x34AB647B, 0x3CC8, 0x46AC, 0x84, 0x1B, 0xC0, 0x96, 0x56, 0x45, 0xC0, 0x46);
    pub const ID3D12VersionedRootSignatureDeserializer = Guid.from(0x7F91CE67, 0x090C, 0x4BB7, 0xB7, 0x8E, 0xED, 0x8F, 0xF2, 0xE3, 0x1D, 0xA0);

    pub const ID3D12Heap = Guid.from(0x6B3B2502, 0x6E51, 0x45B3, 0x90, 0xEE, 0x98, 0x84, 0x26, 0x5E, 0x8D, 0xF3);
    pub const ID3D12Resource = Guid.from(0x696442BE, 0xA72E, 0x4059, 0xBC, 0x79, 0x5B, 0x5C, 0x98, 0x04, 0x0F, 0xAD);
    pub const ID3D12Resource1 = Guid.from(0x9D5E227A, 0x4430, 0x4161, 0x88, 0xB3, 0x3E, 0xCA, 0x6B, 0xB1, 0x6E, 0x19);
    pub const ID3D12Resource2 = Guid.from(0xBE36EC3B, 0xEA85, 0x4AEB, 0xA4, 0x5A, 0xE9, 0xD7, 0x64, 0x04, 0xA4, 0x95);

    pub const ID3D12CommandAllocator = Guid.from(0x6102DEE4, 0xAF59, 0x4B09, 0xB9, 0x99, 0xB4, 0x4D, 0x73, 0xF0, 0x9B, 0x24);
    pub const ID3D12Fence = Guid.from(0x0A753DCF, 0xC4D8, 0x4B91, 0xAD, 0xF6, 0xBE, 0x5A, 0x60, 0xD9, 0x5A, 0x76);
    pub const ID3D12Fence1 = Guid.from(0x433685FE, 0xE22B, 0x4CA0, 0xA8, 0xDB, 0xB5, 0xB4, 0xF4, 0xDD, 0x0E, 0x4A);
    pub const ID3D12PipelineState = Guid.from(0x765A30F3, 0xF624, 0x4C6F, 0xA8, 0x28, 0xAC, 0xE9, 0x48, 0x62, 0x24, 0x45);
    pub const ID3D12DescriptorHeap = Guid.from(0x8EFB471D, 0x616C, 0x4F49, 0x90, 0xF7, 0x12, 0x7B, 0xB7, 0x63, 0xFA, 0x51);
    pub const ID3D12QueryHeap = Guid.from(0x0D9658AE, 0xED45, 0x469E, 0xA6, 0x1D, 0x97, 0x0E, 0xC5, 0x83, 0xCA, 0xB4);
    pub const ID3D12CommandSignature = Guid.from(0xC36A797C, 0xEC80, 0x4F0A, 0x89, 0x85, 0xA7, 0xB2, 0x47, 0x50, 0x82, 0xD1);

    pub const ID3D12CommandList = Guid.from(0x7116D91C, 0xE7E4, 0x47CE, 0xB8, 0xC6, 0xEC, 0x81, 0x68, 0xF4, 0x37, 0xE5);
    pub const ID3D12GraphicsCommandList = Guid.from(0x5B160D0F, 0xAC1B, 0x4185, 0x8B, 0xA8, 0xB3, 0xAE, 0x42, 0xA5, 0xA4, 0x55);
    pub const ID3D12GraphicsCommandList1 = Guid.from(0x553103FB, 0x1FE7, 0x4557, 0xBB, 0x38, 0x94, 0x6D, 0x7D, 0x0E, 0x7C, 0xA7);
    pub const ID3D12GraphicsCommandList2 = Guid.from(0x38C3E585, 0xFF17, 0x412C, 0x91, 0x50, 0x4F, 0xC6, 0xF9, 0xD7, 0x2A, 0x28);
    pub const ID3D12GraphicsCommandList3 = Guid.from(0x6FDA83A7, 0xB84C, 0x4E38, 0x9A, 0xC8, 0xC7, 0xBD, 0x22, 0x01, 0x6B, 0x3D);
    pub const ID3D12GraphicsCommandList4 = Guid.from(0x8754318E, 0xD3A9, 0x4541, 0x98, 0xCF, 0x64, 0x5B, 0x50, 0xDC, 0x48, 0x74);
    pub const ID3D12GraphicsCommandList5 = Guid.from(0x55050859, 0x4024, 0x474C, 0x87, 0xF5, 0x64, 0x72, 0xEA, 0xEE, 0x44, 0xEA);
    pub const ID3D12GraphicsCommandList6 = Guid.from(0xC3827890, 0xE548, 0x4CFA, 0x96, 0xCF, 0x56, 0x89, 0xA9, 0x37, 0x0F, 0x80);
    pub const ID3D12GraphicsCommandList7 = Guid.from(0xDD171223, 0x8B61, 0x4769, 0x90, 0xE3, 0x16, 0x0C, 0xCD, 0xE4, 0xE2, 0xC1);

    pub const ID3D12CommandQueue = Guid.from(0x0EC870A6, 0x5D7E, 0x4C22, 0x8C, 0xFC, 0x5B, 0xAA, 0xE0, 0x76, 0x16, 0xED);

    pub const ID3D12Device = Guid.from(0x189819F1, 0x1DB6, 0x4B57, 0xBE, 0x54, 0x18, 0x21, 0x33, 0x9B, 0x85, 0xF7);
    pub const ID3D12Device1 = Guid.from(0x77ACCE80, 0x638E, 0x4E65, 0x88, 0x95, 0xC1, 0xF2, 0x33, 0x86, 0x86, 0x3E);
    pub const ID3D12Device2 = Guid.from(0x30BAA41E, 0xB15B, 0x475C, 0xA0, 0xBB, 0x1A, 0xF5, 0xC5, 0xB6, 0x43, 0x28);
    pub const ID3D12Device3 = Guid.from(0x81DADC15, 0x2BAD, 0x4392, 0x93, 0xC5, 0x10, 0x13, 0x45, 0xC4, 0xAA, 0x98);
    pub const ID3D12Device4 = Guid.from(0xE865DF17, 0xA9EE, 0x46F9, 0xA4, 0x63, 0x30, 0x98, 0x31, 0x5A, 0xA2, 0xE5);
    pub const ID3D12Device5 = Guid.from(0x8B4F173B, 0x2FEA, 0x4B80, 0x8F, 0x58, 0x43, 0x07, 0x19, 0x1A, 0xB9, 0x5D);
    pub const ID3D12Device6 = Guid.from(0xC70B221B, 0x40E4, 0x4A17, 0x89, 0xAF, 0x02, 0x5A, 0x07, 0x27, 0xA6, 0xDC);
    pub const ID3D12Device7 = Guid.from(0x5C014B53, 0x68A1, 0x4B9B, 0x8B, 0xD1, 0xDD, 0x60, 0x46, 0xB9, 0x35, 0x8B);
    pub const ID3D12Device8 = Guid.from(0x9218E6BB, 0xF944, 0x4F7E, 0xA7, 0x5C, 0xB1, 0xB2, 0xC7, 0xB7, 0x01, 0xF3);
    pub const ID3D12Device9 = Guid.from(0x4C80E962, 0xF032, 0x4F60, 0xBC, 0x9E, 0xEB, 0xC2, 0xCF, 0xA1, 0xD8, 0x3C);
    pub const ID3D12Device10 = Guid.from(0x517F8718, 0xAA66, 0x49F9, 0xB0, 0x2B, 0xA7, 0xAB, 0x89, 0xC0, 0x60, 0x31);

    pub const ID3D12Debug = Guid.from(0x344488B7, 0x6846, 0x474B, 0xB9, 0x89, 0xF0, 0x27, 0x44, 0x82, 0x45, 0xE0);
    pub const ID3D12Debug1 = Guid.from(0xAFFAA4CA, 0x63FE, 0x4D8E, 0xB8, 0xAD, 0x15, 0x90, 0x00, 0xAF, 0x43, 0x04);
    pub const ID3D12Debug3 = Guid.from(0x5CF4E58F, 0xF671, 0x4FF1, 0xA5, 0x42, 0x36, 0x86, 0xE3, 0xD1, 0x53, 0xD1);
    pub const ID3D12SDKConfiguration = Guid.from(0xE9EB5314, 0x33AA, 0x42B2, 0xA7, 0x18, 0xD7, 0x7F, 0x58, 0xB1, 0xF1, 0xC7);
    pub const ID3D12DeviceFactory = Guid.from(0x61F307D3, 0xD34E, 0x4E7C, 0x83, 0x74, 0x3B, 0xA4, 0xDE, 0x23, 0xCC, 0xCB);

    pub const CLSID_D3D12Debug = Guid.from(0xF2352AEB, 0xDD84, 0x49FE, 0xB9, 0x7B, 0xA5, 0xDB, 0xDD, 0x69, 0xF2, 0x10);
    pub const CLSID_D3D12SDKConfiguration = Guid.from(0x7CDA6ACA, 0xA03E, 0x49C8, 0x94, 0x58, 0x03, 0x34, 0xD2, 0x0E, 0x07, 0xCE);
    pub const CLSID_D3D12DeviceFactory = Guid.from(0x114863BF, 0xC386, 0x4AEE, 0xB3, 0x9D, 0x8F, 0x0B, 0xBF, 0x06, 0x74, 0x63);
};

pub const D3D_FEATURE_LEVEL = enum(u32) {
    fl_11_0 = 0xB000,
    fl_11_1 = 0xB100,
    fl_12_0 = 0xC000,
    fl_12_1 = 0xC100,
    fl_12_2 = 0xC200,
    _,
};

pub const D3D_SHADER_MODEL = enum(u32) {
    sm_5_1 = 0x51,
    sm_6_0 = 0x60,
    sm_6_1 = 0x61,
    sm_6_2 = 0x62,
    sm_6_3 = 0x63,
    sm_6_4 = 0x64,
    sm_6_5 = 0x65,
    sm_6_6 = 0x66,
    sm_6_7 = 0x67,
    _,
};

pub const D3D_PRIMITIVE_TOPOLOGY = enum(u32) {
    UNDEFINED = 0,
    POINTLIST = 1,
    LINELIST = 2,
    LINESTRIP = 3,
    TRIANGLELIST = 4,
    TRIANGLESTRIP = 5,
    _,
};

pub const D3D12_COMMAND_LIST_TYPE = enum(u32) {
    DIRECT = 0,
    BUNDLE = 1,
    COMPUTE = 2,
    COPY = 3,
    VIDEO_DECODE = 4,
    VIDEO_PROCESS = 5,
    VIDEO_ENCODE = 6,
    _,
};

pub const D3D12_COMMAND_QUEUE_FLAGS = struct {
    pub const NONE: u32 = 0;
    pub const DISABLE_GPU_TIMEOUT: u32 = 0x1;
};

pub const D3D12_COMMAND_QUEUE_DESC = extern struct {
    Type: D3D12_COMMAND_LIST_TYPE = .DIRECT,
    Priority: i32 = 0,
    Flags: u32 = 0,
    NodeMask: u32 = 0,
};

pub const D3D12_DESCRIPTOR_HEAP_TYPE = enum(u32) {
    CBV_SRV_UAV = 0,
    SAMPLER = 1,
    RTV = 2,
    DSV = 3,
    NUM_TYPES = 4,
    _,
};

pub const D3D12_DESCRIPTOR_HEAP_FLAGS = struct {
    pub const NONE: u32 = 0;
    pub const SHADER_VISIBLE: u32 = 0x1;
};

pub const D3D12_DESCRIPTOR_HEAP_DESC = extern struct {
    Type: D3D12_DESCRIPTOR_HEAP_TYPE = .CBV_SRV_UAV,
    NumDescriptors: u32 = 0,
    Flags: u32 = 0,
    NodeMask: u32 = 0,
};

pub const D3D12_CPU_DESCRIPTOR_HANDLE = extern struct {
    ptr: usize = 0,
};

pub const D3D12_GPU_DESCRIPTOR_HANDLE = extern struct {
    ptr: u64 = 0,
};

pub const D3D12_GPU_VIRTUAL_ADDRESS = u64;

pub const D3D12_HEAP_TYPE = enum(u32) {
    DEFAULT = 1,
    UPLOAD = 2,
    READBACK = 3,
    CUSTOM = 4,
    _,
};

pub const D3D12_CPU_PAGE_PROPERTY = enum(u32) {
    UNKNOWN = 0,
    NOT_AVAILABLE = 1,
    WRITE_COMBINE = 2,
    WRITE_BACK = 3,
    _,
};

pub const D3D12_MEMORY_POOL = enum(u32) {
    UNKNOWN = 0,
    L0 = 1,
    L1 = 2,
    _,
};

pub const D3D12_HEAP_PROPERTIES = extern struct {
    Type: D3D12_HEAP_TYPE = .DEFAULT,
    CPUPageProperty: D3D12_CPU_PAGE_PROPERTY = .UNKNOWN,
    MemoryPoolPreference: D3D12_MEMORY_POOL = .UNKNOWN,
    CreationNodeMask: u32 = 0,
    VisibleNodeMask: u32 = 0,
};

pub const D3D12_HEAP_DESC = extern struct {
    SizeInBytes: u64 = 0,
    Properties: D3D12_HEAP_PROPERTIES = .{},
    Alignment: u64 = 0,
    Flags: u32 = 0,
};

pub const D3D12_RESOURCE_DIMENSION = enum(u32) {
    UNKNOWN = 0,
    BUFFER = 1,
    TEXTURE1D = 2,
    TEXTURE2D = 3,
    TEXTURE3D = 4,
    _,
};

pub const D3D12_TEXTURE_LAYOUT = enum(u32) {
    UNKNOWN = 0,
    ROW_MAJOR = 1,
    UNDEFINED_SWIZZLE_64KB = 2,
    STANDARD_SWIZZLE_64KB = 3,
    _,
};

pub const D3D12_RESOURCE_FLAGS = struct {
    pub const NONE: u32 = 0;
    pub const ALLOW_RENDER_TARGET: u32 = 0x1;
    pub const ALLOW_DEPTH_STENCIL: u32 = 0x2;
    pub const ALLOW_UNORDERED_ACCESS: u32 = 0x4;
    pub const DENY_SHADER_RESOURCE: u32 = 0x8;
    pub const ALLOW_CROSS_ADAPTER: u32 = 0x10;
    pub const ALLOW_SIMULTANEOUS_ACCESS: u32 = 0x20;
};

pub const D3D12_RESOURCE_DESC = extern struct {
    Dimension: D3D12_RESOURCE_DIMENSION = .BUFFER,
    Alignment: u64 = 0,
    Width: u64 = 0,
    Height: u32 = 1,
    DepthOrArraySize: u16 = 1,
    MipLevels: u16 = 1,
    Format: dxgi.DXGI_FORMAT = .UNKNOWN,
    SampleDesc: dxgi.DXGI_SAMPLE_DESC = .{ .Count = 1, .Quality = 0 },
    Layout: D3D12_TEXTURE_LAYOUT = .UNKNOWN,
    Flags: u32 = 0,
};

pub const D3D12_RESOURCE_ALLOCATION_INFO = extern struct {
    SizeInBytes: u64 = 0,
    Alignment: u64 = 65536,
};

pub const D3D12_RESOURCE_STATES = struct {
    pub const COMMON: u32 = 0;
    pub const VERTEX_AND_CONSTANT_BUFFER: u32 = 0x1;
    pub const INDEX_BUFFER: u32 = 0x2;
    pub const RENDER_TARGET: u32 = 0x4;
    pub const UNORDERED_ACCESS: u32 = 0x8;
    pub const DEPTH_WRITE: u32 = 0x10;
    pub const DEPTH_READ: u32 = 0x20;
    pub const NON_PIXEL_SHADER_RESOURCE: u32 = 0x40;
    pub const PIXEL_SHADER_RESOURCE: u32 = 0x80;
    pub const STREAM_OUT: u32 = 0x100;
    pub const INDIRECT_ARGUMENT: u32 = 0x200;
    pub const COPY_DEST: u32 = 0x400;
    pub const COPY_SOURCE: u32 = 0x800;
    pub const RESOLVE_DEST: u32 = 0x1000;
    pub const RESOLVE_SOURCE: u32 = 0x2000;
    pub const GENERIC_READ: u32 = 0x1 | 0x2 | 0x40 | 0x80 | 0x200 | 0x800;
    pub const PRESENT: u32 = 0;
};

pub const D3D12_RESOURCE_BARRIER_TYPE = enum(u32) {
    TRANSITION = 0,
    ALIASING = 1,
    UAV = 2,
    _,
};

pub const D3D12_RESOURCE_TRANSITION_BARRIER = extern struct {
    pResource: ?*anyopaque = null,
    Subresource: u32 = 0xFFFF_FFFF,
    StateBefore: u32 = 0,
    StateAfter: u32 = 0,
};

pub const D3D12_RESOURCE_ALIASING_BARRIER = extern struct {
    pResourceBefore: ?*anyopaque = null,
    pResourceAfter: ?*anyopaque = null,
};

pub const D3D12_RESOURCE_UAV_BARRIER = extern struct {
    pResource: ?*anyopaque = null,
};

pub const D3D12_RESOURCE_BARRIER = extern struct {
    Type: D3D12_RESOURCE_BARRIER_TYPE = .TRANSITION,
    Flags: u32 = 0,
    u: extern union {
        Transition: D3D12_RESOURCE_TRANSITION_BARRIER,
        Aliasing: D3D12_RESOURCE_ALIASING_BARRIER,
        UAV: D3D12_RESOURCE_UAV_BARRIER,
    } = .{ .Transition = .{} },
};

pub const D3D12_RANGE = extern struct {
    Begin: usize = 0,
    End: usize = 0,
};

pub const D3D12_BOX = extern struct {
    left: u32 = 0,
    top: u32 = 0,
    front: u32 = 0,
    right: u32 = 0,
    bottom: u32 = 0,
    back: u32 = 1,
};

pub const D3D12_VIEWPORT = extern struct {
    TopLeftX: f32 = 0,
    TopLeftY: f32 = 0,
    Width: f32 = 0,
    Height: f32 = 0,
    MinDepth: f32 = 0,
    MaxDepth: f32 = 1,
};

pub const D3D12_RECT = dxgi.RECT;

pub const D3D12_DEPTH_STENCIL_VALUE = extern struct {
    Depth: f32 = 1.0,
    Stencil: u8 = 0,
};

pub const D3D12_CLEAR_VALUE = extern struct {
    Format: dxgi.DXGI_FORMAT = .UNKNOWN,
    u: extern union {
        Color: [4]f32,
        DepthStencil: D3D12_DEPTH_STENCIL_VALUE,
    } = .{ .Color = .{ 0, 0, 0, 0 } },
};

pub const D3D12_VERTEX_BUFFER_VIEW = extern struct {
    BufferLocation: D3D12_GPU_VIRTUAL_ADDRESS = 0,
    SizeInBytes: u32 = 0,
    StrideInBytes: u32 = 0,
};

pub const D3D12_INDEX_BUFFER_VIEW = extern struct {
    BufferLocation: D3D12_GPU_VIRTUAL_ADDRESS = 0,
    SizeInBytes: u32 = 0,
    Format: dxgi.DXGI_FORMAT = .R32_UINT,
};

pub const D3D12_SHADER_BYTECODE = extern struct {
    pShaderBytecode: ?*const anyopaque = null,
    BytecodeLength: usize = 0,
};

pub const D3D12_INPUT_ELEMENT_DESC = extern struct {
    SemanticName: ?[*:0]const u8 = null,
    SemanticIndex: u32 = 0,
    Format: dxgi.DXGI_FORMAT = .UNKNOWN,
    InputSlot: u32 = 0,
    AlignedByteOffset: u32 = 0,
    InputSlotClass: u32 = 0, // 0=PER_VERTEX_DATA, 1=PER_INSTANCE_DATA
    InstanceDataStepRate: u32 = 0,
};

pub const D3D12_INPUT_LAYOUT_DESC = extern struct {
    pInputElementDescs: ?[*]const D3D12_INPUT_ELEMENT_DESC = null,
    NumElements: u32 = 0,
};

pub const D3D12_SO_DECLARATION_ENTRY = extern struct {
    Stream: u32 = 0,
    SemanticName: ?[*:0]const u8 = null,
    SemanticIndex: u32 = 0,
    StartComponent: u8 = 0,
    ComponentCount: u8 = 0,
    OutputSlot: u8 = 0,
};

pub const D3D12_STREAM_OUTPUT_DESC = extern struct {
    pSODeclaration: ?[*]const D3D12_SO_DECLARATION_ENTRY = null,
    NumEntries: u32 = 0,
    pBufferStrides: ?[*]const u32 = null,
    NumStrides: u32 = 0,
    RasterizedStream: u32 = 0,
};

pub const D3D12_RENDER_TARGET_BLEND_DESC = extern struct {
    BlendEnable: i32 = 0,
    LogicOpEnable: i32 = 0,
    SrcBlend: u32 = 2, // ONE
    DestBlend: u32 = 1, // ZERO
    BlendOp: u32 = 1, // ADD
    SrcBlendAlpha: u32 = 2,
    DestBlendAlpha: u32 = 1,
    BlendOpAlpha: u32 = 1,
    LogicOp: u32 = 4, // NOOP
    RenderTargetWriteMask: u8 = 0xF,
};

pub const D3D12_BLEND_DESC = extern struct {
    AlphaToCoverageEnable: i32 = 0,
    IndependentBlendEnable: i32 = 0,
    RenderTarget: [8]D3D12_RENDER_TARGET_BLEND_DESC = @splat(.{}),
};

pub const D3D12_RASTERIZER_DESC = extern struct {
    FillMode: u32 = 3, // SOLID
    CullMode: u32 = 3, // BACK
    FrontCounterClockwise: i32 = 0,
    DepthBias: i32 = 0,
    DepthBiasClamp: f32 = 0.0,
    SlopeScaledDepthBias: f32 = 0.0,
    DepthClipEnable: i32 = 1,
    MultisampleEnable: i32 = 0,
    AntialiasedLineEnable: i32 = 0,
    ForcedSampleCount: u32 = 0,
    ConservativeRaster: u32 = 0,
};

pub const D3D12_DEPTH_STENCILOP_DESC = extern struct {
    StencilFailOp: u32 = 1,
    StencilDepthFailOp: u32 = 1,
    StencilPassOp: u32 = 1,
    StencilFunc: u32 = 8, // ALWAYS
};

pub const D3D12_DEPTH_STENCIL_DESC = extern struct {
    DepthEnable: i32 = 0,
    DepthWriteMask: u32 = 1, // ALL
    DepthFunc: u32 = 2, // LESS
    StencilEnable: i32 = 0,
    StencilReadMask: u8 = 0xFF,
    StencilWriteMask: u8 = 0xFF,
    FrontFace: D3D12_DEPTH_STENCILOP_DESC = .{},
    BackFace: D3D12_DEPTH_STENCILOP_DESC = .{},
};

pub const D3D12_PRIMITIVE_TOPOLOGY_TYPE = enum(u32) {
    UNDEFINED = 0,
    POINT = 1,
    LINE = 2,
    TRIANGLE = 3,
    PATCH = 4,
    _,
};

pub const D3D12_CACHED_PIPELINE_STATE = extern struct {
    pCachedBlob: ?*const anyopaque = null,
    CachedBlobSizeInBytes: usize = 0,
};

pub const D3D12_GRAPHICS_PIPELINE_STATE_DESC = extern struct {
    pRootSignature: ?*anyopaque = null,
    VS: D3D12_SHADER_BYTECODE = .{},
    PS: D3D12_SHADER_BYTECODE = .{},
    DS: D3D12_SHADER_BYTECODE = .{},
    HS: D3D12_SHADER_BYTECODE = .{},
    GS: D3D12_SHADER_BYTECODE = .{},
    StreamOutput: D3D12_STREAM_OUTPUT_DESC = .{},
    BlendState: D3D12_BLEND_DESC = .{},
    SampleMask: u32 = 0xFFFF_FFFF,
    RasterizerState: D3D12_RASTERIZER_DESC = .{},
    DepthStencilState: D3D12_DEPTH_STENCIL_DESC = .{},
    InputLayout: D3D12_INPUT_LAYOUT_DESC = .{},
    IBStripCutValue: u32 = 0,
    PrimitiveTopologyType: D3D12_PRIMITIVE_TOPOLOGY_TYPE = .TRIANGLE,
    NumRenderTargets: u32 = 0,
    RTVFormats: [8]dxgi.DXGI_FORMAT = @splat(.UNKNOWN),
    DSVFormat: dxgi.DXGI_FORMAT = .UNKNOWN,
    SampleDesc: dxgi.DXGI_SAMPLE_DESC = .{ .Count = 1, .Quality = 0 },
    NodeMask: u32 = 0,
    CachedPSO: D3D12_CACHED_PIPELINE_STATE = .{},
    Flags: u32 = 0,
};

pub const D3D12_COMPUTE_PIPELINE_STATE_DESC = extern struct {
    pRootSignature: ?*anyopaque = null,
    CS: D3D12_SHADER_BYTECODE = .{},
    NodeMask: u32 = 0,
    CachedPSO: D3D12_CACHED_PIPELINE_STATE = .{},
    Flags: u32 = 0,
};

// ============================================================================
// Root Signature ABI Structs (v1.0, v1.1, Versioned)
// ============================================================================

pub const D3D_ROOT_SIGNATURE_VERSION = enum(u32) {
    v1_0 = 1,
    v1_1 = 2,
    _,
};

pub const D3D12_ROOT_PARAMETER_TYPE = enum(u32) {
    DESCRIPTOR_TABLE = 0,
    CONSTANTS_32BIT = 1,
    CBV = 2,
    SRV = 3,
    UAV = 4,
    _,
};

pub const D3D12_DESCRIPTOR_RANGE_TYPE = enum(u32) {
    SRV = 0,
    UAV = 1,
    CBV = 2,
    SAMPLER = 3,
    _,
};

pub const D3D12_SHADER_VISIBILITY = enum(u32) {
    ALL = 0,
    VERTEX = 1,
    HULL = 2,
    DOMAIN = 3,
    GEOMETRY = 4,
    PIXEL = 5,
    AMPLIFICATION = 6,
    MESH = 7,
    _,
};

pub const D3D12_DESCRIPTOR_RANGE = extern struct {
    RangeType: D3D12_DESCRIPTOR_RANGE_TYPE = .SRV,
    NumDescriptors: u32 = 1,
    BaseShaderRegister: u32 = 0,
    RegisterSpace: u32 = 0,
    OffsetInDescriptorsFromTableStart: u32 = 0xFFFF_FFFF, // APPEND
};

pub const D3D12_DESCRIPTOR_RANGE1 = extern struct {
    RangeType: D3D12_DESCRIPTOR_RANGE_TYPE = .SRV,
    NumDescriptors: u32 = 1,
    BaseShaderRegister: u32 = 0,
    RegisterSpace: u32 = 0,
    Flags: u32 = 0,
    OffsetInDescriptorsFromTableStart: u32 = 0xFFFF_FFFF,
};

pub const D3D12_ROOT_DESCRIPTOR_TABLE = extern struct {
    NumDescriptorRanges: u32 = 0,
    pDescriptorRanges: ?[*]const D3D12_DESCRIPTOR_RANGE = null,
};

pub const D3D12_ROOT_DESCRIPTOR_TABLE1 = extern struct {
    NumDescriptorRanges: u32 = 0,
    pDescriptorRanges: ?[*]const D3D12_DESCRIPTOR_RANGE1 = null,
};

pub const D3D12_ROOT_CONSTANTS = extern struct {
    ShaderRegister: u32 = 0,
    RegisterSpace: u32 = 0,
    Num32BitValues: u32 = 0,
};

pub const D3D12_ROOT_DESCRIPTOR = extern struct {
    ShaderRegister: u32 = 0,
    RegisterSpace: u32 = 0,
};

pub const D3D12_ROOT_DESCRIPTOR1 = extern struct {
    ShaderRegister: u32 = 0,
    RegisterSpace: u32 = 0,
    Flags: u32 = 0,
};

pub const D3D12_ROOT_PARAMETER = extern struct {
    ParameterType: D3D12_ROOT_PARAMETER_TYPE = .DESCRIPTOR_TABLE,
    u: extern union {
        DescriptorTable: D3D12_ROOT_DESCRIPTOR_TABLE,
        Constants: D3D12_ROOT_CONSTANTS,
        Descriptor: D3D12_ROOT_DESCRIPTOR,
    } = .{ .Constants = .{} },
    ShaderVisibility: D3D12_SHADER_VISIBILITY = .ALL,
};

pub const D3D12_ROOT_PARAMETER1 = extern struct {
    ParameterType: D3D12_ROOT_PARAMETER_TYPE = .DESCRIPTOR_TABLE,
    u: extern union {
        DescriptorTable: D3D12_ROOT_DESCRIPTOR_TABLE1,
        Constants: D3D12_ROOT_CONSTANTS,
        Descriptor: D3D12_ROOT_DESCRIPTOR1,
    } = .{ .Constants = .{} },
    ShaderVisibility: D3D12_SHADER_VISIBILITY = .ALL,
};

pub const D3D12_STATIC_SAMPLER_DESC = extern struct {
    Filter: u32 = 0x15, // MIN_MAG_MIP_LINEAR
    AddressU: u32 = 1, // WRAP
    AddressV: u32 = 1,
    AddressW: u32 = 1,
    MipLODBias: f32 = 0.0,
    MaxAnisotropy: u32 = 16,
    ComparisonFunc: u32 = 8, // ALWAYS
    BorderColor: u32 = 2, // OPAQUE_WHITE
    MinLOD: f32 = 0.0,
    MaxLOD: f32 = 3.402823466e+38,
    ShaderRegister: u32 = 0,
    RegisterSpace: u32 = 0,
    ShaderVisibility: D3D12_SHADER_VISIBILITY = .ALL,
};

pub const D3D12_ROOT_SIGNATURE_DESC = extern struct {
    NumParameters: u32 = 0,
    pParameters: ?[*]const D3D12_ROOT_PARAMETER = null,
    NumStaticSamplers: u32 = 0,
    pStaticSamplers: ?[*]const D3D12_STATIC_SAMPLER_DESC = null,
    Flags: u32 = 0,
};

pub const D3D12_ROOT_SIGNATURE_DESC1 = extern struct {
    NumParameters: u32 = 0,
    pParameters: ?[*]const D3D12_ROOT_PARAMETER1 = null,
    NumStaticSamplers: u32 = 0,
    pStaticSamplers: ?[*]const D3D12_STATIC_SAMPLER_DESC = null,
    Flags: u32 = 0,
};

pub const D3D12_VERSIONED_ROOT_SIGNATURE_DESC = extern struct {
    Version: D3D_ROOT_SIGNATURE_VERSION = .v1_0,
    u: extern union {
        Desc_1_0: D3D12_ROOT_SIGNATURE_DESC,
        Desc_1_1: D3D12_ROOT_SIGNATURE_DESC1,
    } = .{ .Desc_1_0 = .{} },
};

// ============================================================================
// Views, Textures, Footprints, Queries, Feature Checks
// ============================================================================

pub const D3D12_CONSTANT_BUFFER_VIEW_DESC = extern struct {
    BufferLocation: D3D12_GPU_VIRTUAL_ADDRESS = 0,
    SizeInBytes: u32 = 0,
};

pub const D3D12_SHADER_RESOURCE_VIEW_DESC = extern struct {
    Format: dxgi.DXGI_FORMAT = .UNKNOWN,
    ViewDimension: u32 = 0,
    Shader4ComponentMapping: u32 = 0x1688, // DEFAULT_SHADER_4_COMPONENT_MAPPING
    u: [4]u64 = @splat(0),
};

pub const D3D12_UNORDERED_ACCESS_VIEW_DESC = extern struct {
    Format: dxgi.DXGI_FORMAT = .UNKNOWN,
    ViewDimension: u32 = 0,
    u: [5]u64 = @splat(0),
};

pub const D3D12_RENDER_TARGET_VIEW_DESC = extern struct {
    Format: dxgi.DXGI_FORMAT = .UNKNOWN,
    ViewDimension: u32 = 0,
    u: [3]u32 = @splat(0),
};

pub const D3D12_DEPTH_STENCIL_VIEW_DESC = extern struct {
    Format: dxgi.DXGI_FORMAT = .UNKNOWN,
    ViewDimension: u32 = 0,
    Flags: u32 = 0,
    u: [3]u32 = @splat(0),
};

pub const D3D12_SAMPLER_DESC = extern struct {
    Filter: u32 = 0x15,
    AddressU: u32 = 1,
    AddressV: u32 = 1,
    AddressW: u32 = 1,
    MipLODBias: f32 = 0,
    MaxAnisotropy: u32 = 1,
    ComparisonFunc: u32 = 8,
    BorderColor: [4]f32 = .{ 0, 0, 0, 0 },
    MinLOD: f32 = 0,
    MaxLOD: f32 = 3.402823466e+38,
};

pub const D3D12_SUBRESOURCE_FOOTPRINT = extern struct {
    Format: dxgi.DXGI_FORMAT = .UNKNOWN,
    Width: u32 = 0,
    Height: u32 = 0,
    Depth: u32 = 1,
    RowPitch: u32 = 0,
};

pub const D3D12_PLACED_SUBRESOURCE_FOOTPRINT = extern struct {
    Offset: u64 = 0,
    Footprint: D3D12_SUBRESOURCE_FOOTPRINT = .{},
};

pub const D3D12_TEXTURE_COPY_TYPE = enum(u32) {
    SUBRESOURCE_INDEX = 0,
    PLACED_FOOTPRINT = 1,
    _,
};

pub const D3D12_TEXTURE_COPY_LOCATION = extern struct {
    pResource: ?*anyopaque = null,
    Type: D3D12_TEXTURE_COPY_TYPE = .SUBRESOURCE_INDEX,
    u: extern union {
        PlacedFootprint: D3D12_PLACED_SUBRESOURCE_FOOTPRINT,
        SubresourceIndex: u32,
    } = .{ .SubresourceIndex = 0 },
};

pub const D3D12_QUERY_HEAP_TYPE = enum(u32) {
    OCCLUSION = 0,
    TIMESTAMP = 1,
    PIPELINE_STATISTICS = 2,
    SO_STATISTICS = 3,
    _,
};

pub const D3D12_QUERY_HEAP_DESC = extern struct {
    Type: D3D12_QUERY_HEAP_TYPE = .OCCLUSION,
    Count: u32 = 0,
    NodeMask: u32 = 0,
};

pub const D3D12_FEATURE = enum(u32) {
    D3D12_OPTIONS = 0,
    ARCHITECTURE = 1,
    FEATURE_LEVELS = 2,
    FORMAT_SUPPORT = 3,
    MULTISAMPLE_QUALITY_LEVELS = 4,
    FORMAT_INFO = 5,
    GPU_VIRTUAL_ADDRESS_SUPPORT = 6,
    SHADER_MODEL = 7,
    D3D12_OPTIONS1 = 8,
    ROOT_SIGNATURE = 12,
    ARCHITECTURE1 = 16,
    D3D12_OPTIONS2 = 18,
    SHADER_CACHE = 19,
    D3D12_OPTIONS3 = 21,
    D3D12_OPTIONS4 = 23,
    D3D12_OPTIONS5 = 27,
    D3D12_OPTIONS6 = 30,
    D3D12_OPTIONS7 = 32,
    D3D12_OPTIONS12 = 41,
    _,
};

pub const D3D12_FEATURE_DATA_D3D12_OPTIONS = extern struct {
    DoublePrecisionFloatShaderOps: i32 = 1,
    OutputMergerLogicOp: i32 = 1,
    MinPrecisionSupport: u32 = 0,
    TiledResourcesTier: u32 = 2,
    ResourceBindingTier: u32 = 3,
    PSSpecifiedStencilRefSupported: i32 = 1,
    TypedUAVLoadAdditionalFormats: i32 = 1,
    ROVsSupported: i32 = 0,
    ConservativeRasterizationTier: u32 = 0,
    MaxGPUVirtualAddressBitsPerResource: u32 = 40,
    StandardSwizzle64KBSupported: i32 = 0,
    CrossNodeSharingTier: u32 = 0,
    CrossAdapterRowMajorTextureSupported: i32 = 0,
    VPAndRTArrayIndexFromAnyShaderFeedingRasterizerSupportedWithoutGSEmulation: i32 = 1,
    ResourceHeapTier: u32 = 2,
};

pub const D3D12_FEATURE_DATA_FEATURE_LEVELS = extern struct {
    NumFeatureLevels: u32 = 0,
    pFeatureLevelsRequested: ?[*]const D3D_FEATURE_LEVEL = null,
    MaxSupportedFeatureLevel: D3D_FEATURE_LEVEL = .fl_12_1,
};

pub const D3D12_FEATURE_DATA_SHADER_MODEL = extern struct {
    HighestShaderModel: D3D_SHADER_MODEL = .sm_6_6,
};

pub const D3D12_FEATURE_DATA_ROOT_SIGNATURE = extern struct {
    HighestVersion: D3D_ROOT_SIGNATURE_VERSION = .v1_1,
};

pub const D3D12_FEATURE_DATA_ARCHITECTURE1 = extern struct {
    NodeIndex: u32 = 0,
    TileBasedRenderer: i32 = 0,
    UMA: i32 = 0,
    CacheCoherentUMA: i32 = 0,
    IsolatedMMU: i32 = 0,
};

pub const D3D12_FEATURE_DATA_FORMAT_SUPPORT = extern struct {
    Format: dxgi.DXGI_FORMAT = .UNKNOWN,
    Support1: u32 = 0,
    Support2: u32 = 0,
};

pub const D3D12_FEATURE_DATA_GPU_VIRTUAL_ADDRESS_SUPPORT = extern struct {
    MaxGPUVirtualAddressBitsPerResource: u32 = 40,
    MaxGPUVirtualAddressBitsPerProcess: u32 = 40,
};

pub const D3D12_FEATURE_DATA_D3D12_OPTIONS1 = extern struct {
    WaveOps: i32 = 1,
    WaveLaneCountMin: u32 = 32,
    WaveLaneCountMax: u32 = 64,
    TotalLaneCount: u32 = 64,
    ExpandedComputeResourceStates: i32 = 1,
    Int64ShaderOps: i32 = 1,
};

pub const D3D12_MIP_REGION = extern struct {
    Width: u32 = 0,
    Height: u32 = 0,
    Depth: u32 = 0,
};

pub const D3D12_RESOURCE_DESC1 = extern struct {
    Dimension: D3D12_RESOURCE_DIMENSION = .BUFFER,
    Alignment: u64 = 0,
    Width: u64 = 0,
    Height: u32 = 1,
    DepthOrArraySize: u16 = 1,
    MipLevels: u16 = 1,
    Format: dxgi.DXGI_FORMAT = .UNKNOWN,
    SampleDesc: dxgi.DXGI_SAMPLE_DESC = .{ .Count = 1, .Quality = 0 },
    Layout: D3D12_TEXTURE_LAYOUT = .UNKNOWN,
    Flags: u32 = 0,
    SamplerFeedbackMipRegion: D3D12_MIP_REGION = .{},
};

pub const D3D12_INDIRECT_ARGUMENT_TYPE = enum(u32) {
    DRAW = 0,
    DRAW_INDEXED = 1,
    DISPATCH = 2,
    VERTEX_BUFFER_VIEW = 3,
    INDEX_BUFFER_VIEW = 4,
    CONSTANT = 5,
    CONSTANT_BUFFER_VIEW = 6,
    SHADER_RESOURCE_VIEW = 7,
    UNORDERED_ACCESS_VIEW = 8,
    DISPATCH_RAYS = 9,
    DISPATCH_MESH = 10,
    _,
};

pub const D3D12_INDIRECT_ARGUMENT_DESC = extern struct {
    Type: D3D12_INDIRECT_ARGUMENT_TYPE = .DRAW,
    u: extern union {
        VertexBuffer: extern struct { Slot: u32 },
        Constant: extern struct {
            RootParameterIndex: u32,
            DestOffsetIn32BitValues: u32,
            Num32BitValuesToSet: u32,
        },
        ConstantBufferView: extern struct { RootParameterIndex: u32 },
        ShaderResourceView: extern struct { RootParameterIndex: u32 },
        UnorderedAccessView: extern struct { RootParameterIndex: u32 },
    } = .{ .Constant = .{ .RootParameterIndex = 0, .DestOffsetIn32BitValues = 0, .Num32BitValuesToSet = 0 } },
};

pub const D3D12_COMMAND_SIGNATURE_DESC = extern struct {
    ByteStride: u32 = 0,
    NumArgumentDescs: u32 = 0,
    pArgumentDescs: ?[*]const D3D12_INDIRECT_ARGUMENT_DESC = null,
    NodeMask: u32 = 0,
};

pub const D3D12_PIPELINE_STATE_STREAM_DESC = extern struct {
    SizeInBytes: usize = 0,
    pPipelineStateSubobjectStream: ?*const anyopaque = null,
};

pub const D3D12_RT_FORMAT_ARRAY = extern struct {
    RTFormats: [8]dxgi.DXGI_FORMAT = @splat(.UNKNOWN),
    NumRenderTargets: u32 = 0,
};

/// Returns bytes per pixel (or block bytes for BC formats) for footprint calculations.
pub fn bytesPerPixel(fmt: dxgi.DXGI_FORMAT) u32 {
    return d3d12_h.d3d12_core_h__d3d12_bytes_per_pixel(@intFromEnum(fmt));
}

test "D3D12 ABI IID uniqueness and struct layout invariants" {
    try std.testing.expectEqual(@as(usize, 16), @sizeOf(Guid));
    try std.testing.expect(!IID.ID3D12Device.eql(IID.ID3D12CommandQueue));
    try std.testing.expect(!IID.ID3D12Device.eql(IID.ID3D12Device1));
    try std.testing.expect(!IID.ID3D12GraphicsCommandList.eql(IID.ID3D12GraphicsCommandList7));
    try std.testing.expect(!IID.ID3D12Resource.eql(IID.ID3D12Heap));

    try std.testing.expectEqual(@as(usize, 56), @sizeOf(D3D12_RESOURCE_DESC));
    try std.testing.expectEqual(@as(usize, 20), @sizeOf(D3D12_HEAP_PROPERTIES));
    try std.testing.expectEqual(@as(usize, 24), @sizeOf(D3D12_VIEWPORT));
    try std.testing.expectEqual(@as(usize, 16), @sizeOf(D3D12_VERTEX_BUFFER_VIEW));
    try std.testing.expectEqual(@as(usize, 16), @sizeOf(D3D12_INDEX_BUFFER_VIEW));
    try std.testing.expectEqual(@as(usize, 52), @sizeOf(D3D12_STATIC_SAMPLER_DESC));
    try std.testing.expectEqual(@as(usize, 8), @sizeOf(D3D12_GPU_DESCRIPTOR_HANDLE));
    try std.testing.expectEqual(@as(usize, 16), @sizeOf(D3D12_INDIRECT_ARGUMENT_DESC));
    try std.testing.expectEqual(@as(usize, 36), @sizeOf(D3D12_RT_FORMAT_ARRAY));
    try std.testing.expectEqual(@as(u32, 4), bytesPerPixel(.R8G8B8A8_UNORM));
    try std.testing.expectEqual(@as(u32, 16), bytesPerPixel(.R32G32B32A32_FLOAT));
}
