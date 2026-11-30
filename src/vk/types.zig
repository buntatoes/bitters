// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Pure-Zig Vulkan 1.3 / 1.4 core, Synchronization2, Dynamic Rendering,
// Timeline Semaphore, and Win32 WSI ABI definitions (from the Khronos Vulkan spec).

const std = @import("std");
const abi = @import("../com/abi.zig");

pub const vk_cc = abi.win_cc;

pub inline fn makeApiVersion(variant: u32, major: u32, minor: u32, patch: u32) u32 {
    return (variant << 29) | (major << 22) | (minor << 12) | patch;
}

pub const API_VERSION_1_0: u32 = makeApiVersion(0, 1, 0, 0);
pub const API_VERSION_1_3: u32 = makeApiVersion(0, 1, 3, 0);
pub const API_VERSION_1_4: u32 = makeApiVersion(0, 1, 4, 0);

pub const TRUE: u32 = 1;
pub const FALSE: u32 = 0;
pub const MAX_PHYSICAL_DEVICE_NAME_SIZE: usize = 256;
pub const UUID_SIZE: usize = 16;
pub const LUID_SIZE: usize = 8;
pub const MAX_MEMORY_TYPES: usize = 32;
pub const MAX_MEMORY_HEAPS: usize = 16;
pub const MAX_EXTENSION_NAME_SIZE: usize = 256;
pub const QUEUE_FAMILY_IGNORED: u32 = 0xFFFF_FFFF;
pub const REMAINING_MIP_LEVELS: u32 = 0xFFFF_FFFF;
pub const REMAINING_ARRAY_LAYERS: u32 = 0xFFFF_FFFF;
pub const WHOLE_SIZE: u64 = 0xFFFF_FFFF_FFFF_FFFF;

// Dispatchable handles (pointer-sized)
pub const Instance = ?*anyopaque;
pub const PhysicalDevice = ?*anyopaque;
pub const Device = ?*anyopaque;
pub const Queue = ?*anyopaque;
pub const CommandBuffer = ?*anyopaque;

// Non-dispatchable handles (always 64-bit per Vulkan spec across 32-bit and 64-bit targets)
pub const DeviceMemory = u64;
pub const Buffer = u64;
pub const Image = u64;
pub const ImageView = u64;
pub const Sampler = u64;
pub const Semaphore = u64;
pub const Fence = u64;
pub const CommandPool = u64;
pub const Pipeline = u64;
pub const PipelineLayout = u64;
pub const PipelineCache = u64;
pub const ShaderModule = u64;
pub const DescriptorSetLayout = u64;
pub const DescriptorPool = u64;
pub const DescriptorSet = u64;
pub const SurfaceKHR = u64;
pub const SwapchainKHR = u64;

pub const NULL_HANDLE: u64 = 0;

pub const Result = enum(i32) {
    success = 0,
    not_ready = 1,
    timeout = 2,
    event_set = 3,
    event_reset = 4,
    incomplete = 5,
    suboptimal_khr = 1000001003,
    error_out_of_host_memory = -1,
    error_out_of_device_memory = -2,
    error_initialization_failed = -3,
    error_device_lost = -4,
    error_memory_map_failed = -5,
    error_layer_not_present = -6,
    error_extension_not_present = -7,
    error_feature_not_present = -8,
    error_incompatible_driver = -9,
    error_too_many_objects = -10,
    error_format_not_supported = -11,
    error_surface_lost_khr = -1000000000,
    error_out_of_date_khr = -1000001004,
    _,
};

pub const StructureType = enum(u32) {
    application_info = 0,
    instance_create_info = 1,
    device_queue_create_info = 2,
    device_create_info = 3,
    submit_info = 4,
    memory_allocate_info = 5,
    fence_create_info = 8,
    semaphore_create_info = 9,
    buffer_create_info = 12,
    image_create_info = 14,
    image_view_create_info = 15,
    command_pool_create_info = 39,
    command_buffer_allocate_info = 40,
    command_buffer_begin_info = 42,
    shader_module_create_info = 16,
    pipeline_shader_stage_create_info = 18,
    pipeline_vertex_input_state_create_info = 19,
    pipeline_input_assembly_state_create_info = 20,
    pipeline_viewport_state_create_info = 22,
    pipeline_rasterization_state_create_info = 23,
    pipeline_multisample_state_create_info = 24,
    pipeline_depth_stencil_state_create_info = 25,
    pipeline_color_blend_state_create_info = 26,
    pipeline_dynamic_state_create_info = 27,
    graphics_pipeline_create_info = 28,
    pipeline_layout_create_info = 30,
    sampler_create_info = 31,
    descriptor_set_layout_create_info = 32,
    descriptor_pool_create_info = 33,
    descriptor_set_allocate_info = 34,
    write_descriptor_set = 35,
    pipeline_rendering_create_info = 1000044002,
    physical_device_features_2 = 1000059000,
    physical_device_properties_2 = 1000059001,
    physical_device_id_properties = 1000071004,
    physical_device_timeline_semaphore_features = 1000207000,
    semaphore_type_create_info = 1000207002,
    timeline_semaphore_submit_info = 1000207003,
    semaphore_wait_info = 1000207004,
    semaphore_signal_info = 1000207005,
    physical_device_vulkan_1_2_features = 51,
    physical_device_vulkan_1_3_features = 53,
    physical_device_vulkan_1_4_features = 55,
    memory_barrier_2 = 1000314000,
    buffer_memory_barrier_2 = 1000314001,
    image_memory_barrier_2 = 1000314002,
    dependency_info = 1000314003,
    submit_info_2 = 1000314004,
    semaphore_submit_info = 1000314005,
    command_buffer_submit_info = 1000314006,
    rendering_info = 1000044000,
    rendering_attachment_info = 1000044001,
    swapchain_create_info_khr = 1000001000,
    present_info_khr = 1000001001,
    win32_surface_create_info_khr = 1000009000,
    _,
};

pub const Format = enum(u32) {
    undefined = 0,
    r4g4_unorm_pack8 = 1,
    r5g6b5_unorm_pack16 = 4,
    b5g6r5_unorm_pack16 = 5,
    a1r5g5b5_unorm_pack16 = 8,
    r8_unorm = 9,
    r8_snorm = 10,
    r8_uint = 13,
    r8_sint = 14,
    r8g8_unorm = 16,
    r8g8_snorm = 17,
    r8g8_uint = 20,
    r8g8_sint = 21,
    r8g8b8a8_unorm = 37,
    r8g8b8a8_snorm = 38,
    r8g8b8a8_uint = 41,
    r8g8b8a8_sint = 42,
    r8g8b8a8_srgb = 43,
    b8g8r8a8_unorm = 44,
    b8g8r8a8_srgb = 50,
    a2b10g10r10_unorm_pack32 = 64,
    a2b10g10r10_uint_pack32 = 68,
    r16_unorm = 70,
    r16_snorm = 71,
    r16_uint = 74,
    r16_sint = 75,
    r16_sfloat = 76,
    r16g16_unorm = 77,
    r16g16_snorm = 78,
    r16g16_uint = 81,
    r16g16_sint = 82,
    r16g16_sfloat = 83,
    r16g16b16a16_unorm = 91,
    r16g16b16a16_snorm = 92,
    r16g16b16a16_uint = 95,
    r16g16b16a16_sint = 96,
    r16g16b16a16_sfloat = 97,
    r32_uint = 98,
    r32_sint = 99,
    r32_sfloat = 100,
    r32g32_uint = 101,
    r32g32_sint = 102,
    r32g32_sfloat = 103,
    r32g32b32_uint = 104,
    r32g32b32_sint = 105,
    r32g32b32_sfloat = 106,
    r32g32b32a32_uint = 107,
    r32g32b32a32_sint = 108,
    r32g32b32a32_sfloat = 109,
    b10g11r11_ufloat_pack32 = 122,
    e5b9g9r9_ufloat_pack32 = 123,
    d16_unorm = 124,
    d32_sfloat = 126,
    d24_unorm_s8_uint = 129,
    d32_sfloat_s8_uint = 130,
    bc1_rgba_unorm_block = 133,
    bc1_rgba_srgb_block = 134,
    bc2_unorm_block = 135,
    bc2_srgb_block = 136,
    bc3_unorm_block = 137,
    bc3_srgb_block = 138,
    bc4_unorm_block = 139,
    bc4_snorm_block = 140,
    bc5_unorm_block = 141,
    bc5_snorm_block = 142,
    bc6h_ufloat_block = 143,
    bc6h_sfloat_block = 144,
    bc7_unorm_block = 145,
    bc7_srgb_block = 146,
    _,
};

pub const ImageLayout = enum(u32) {
    undefined = 0,
    general = 1,
    color_attachment_optimal = 2,
    depth_stencil_attachment_optimal = 3,
    depth_stencil_read_only_optimal = 4,
    shader_read_only_optimal = 5,
    transfer_src_optimal = 6,
    transfer_dst_optimal = 7,
    preinitialized = 8,
    present_src_khr = 1000001002,
    _,
};

pub const PresentModeKHR = enum(u32) {
    immediate_khr = 0,
    mailbox_khr = 1,
    fifo_khr = 2,
    fifo_relaxed_khr = 3,
    _,
};

pub const ColorSpaceKHR = enum(u32) {
    srgb_nonlinear_khr = 0,
    extended_srgb_linear_ext = 1000104002,
    hdr10_st2084_ext = 1000104008,
    _,
};

pub const SharingMode = enum(u32) {
    exclusive = 0,
    concurrent = 1,
};

pub const PhysicalDeviceType = enum(u32) {
    other = 0,
    integrated_gpu = 1,
    discrete_gpu = 2,
    virtual_gpu = 3,
    cpu = 4,
    _,
};

pub const QueueFlags = struct {
    pub const GRAPHICS: u32 = 0x0000_0001;
    pub const COMPUTE: u32 = 0x0000_0002;
    pub const TRANSFER: u32 = 0x0000_0004;
};

pub const MemoryPropertyFlags = struct {
    pub const DEVICE_LOCAL: u32 = 0x0000_0001;
    pub const HOST_VISIBLE: u32 = 0x0000_0002;
    pub const HOST_COHERENT: u32 = 0x0000_0004;
    pub const HOST_CACHED: u32 = 0x0000_0008;
};

pub const ImageUsageFlags = struct {
    pub const TRANSFER_SRC: u32 = 0x0000_0001;
    pub const TRANSFER_DST: u32 = 0x0000_0002;
    pub const SAMPLED: u32 = 0x0000_0004;
    pub const STORAGE: u32 = 0x0000_0008;
    pub const COLOR_ATTACHMENT: u32 = 0x0000_0010;
    pub const DEPTH_STENCIL_ATTACHMENT: u32 = 0x0000_0020;
};

pub const ImageAspectFlags = struct {
    pub const COLOR: u32 = 0x0000_0001;
    pub const DEPTH: u32 = 0x0000_0002;
    pub const STENCIL: u32 = 0x0000_0004;
};

pub const CompositeAlphaFlagsKHR = struct {
    pub const OPAQUE: u32 = 0x0000_0001;
};

pub const SurfaceTransformFlagsKHR = struct {
    pub const IDENTITY: u32 = 0x0000_0001;
};

pub const PipelineStageFlags2 = struct {
    pub const NONE: u64 = 0;
    pub const TOP_OF_PIPE: u64 = 1 << 0;
    pub const DRAW_INDIRECT: u64 = 1 << 1;
    pub const VERTEX_INPUT: u64 = 1 << 2;
    pub const VERTEX_SHADER: u64 = 1 << 3;
    pub const FRAGMENT_SHADER: u64 = 1 << 7;
    pub const EARLY_FRAGMENT_TESTS: u64 = 1 << 8;
    pub const LATE_FRAGMENT_TESTS: u64 = 1 << 9;
    pub const COLOR_ATTACHMENT_OUTPUT: u64 = 1 << 10;
    pub const COMPUTE_SHADER: u64 = 1 << 11;
    pub const ALL_TRANSFER: u64 = 1 << 12;
    pub const BOTTOM_OF_PIPE: u64 = 1 << 13;
    pub const HOST: u64 = 1 << 14;
    pub const ALL_GRAPHICS: u64 = 1 << 15;
    pub const ALL_COMMANDS: u64 = 1 << 16;
    pub const COPY: u64 = 1 << 32;
    pub const RESOLVE: u64 = 1 << 33;
    pub const BLIT: u64 = 1 << 34;
    pub const CLEAR: u64 = 1 << 35;
};

pub const AccessFlags2 = struct {
    pub const NONE: u64 = 0;
    pub const INDIRECT_COMMAND_READ: u64 = 1 << 0;
    pub const INDEX_READ: u64 = 1 << 1;
    pub const VERTEX_ATTRIBUTE_READ: u64 = 1 << 2;
    pub const UNIFORM_READ: u64 = 1 << 3;
    pub const SHADER_READ: u64 = 1 << 5;
    pub const SHADER_WRITE: u64 = 1 << 6;
    pub const COLOR_ATTACHMENT_READ: u64 = 1 << 7;
    pub const COLOR_ATTACHMENT_WRITE: u64 = 1 << 8;
    pub const DEPTH_STENCIL_ATTACHMENT_READ: u64 = 1 << 9;
    pub const DEPTH_STENCIL_ATTACHMENT_WRITE: u64 = 1 << 10;
    pub const TRANSFER_READ: u64 = 1 << 11;
    pub const TRANSFER_WRITE: u64 = 1 << 12;
    pub const HOST_READ: u64 = 1 << 13;
    pub const HOST_WRITE: u64 = 1 << 14;
    pub const MEMORY_READ: u64 = 1 << 15;
    pub const MEMORY_WRITE: u64 = 1 << 16;
    pub const SHADER_SAMPLED_READ: u64 = 1 << 32;
    pub const SHADER_STORAGE_READ: u64 = 1 << 33;
    pub const SHADER_STORAGE_WRITE: u64 = 1 << 34;
};

pub const Extent2D = extern struct {
    width: u32 = 0,
    height: u32 = 0,
};

pub const Extent3D = extern struct {
    width: u32 = 0,
    height: u32 = 0,
    depth: u32 = 1,
};

pub const ApplicationInfo = extern struct {
    sType: StructureType = .application_info,
    pNext: ?*const anyopaque = null,
    pApplicationName: ?[*:0]const u8 = null,
    applicationVersion: u32 = 0,
    pEngineName: ?[*:0]const u8 = null,
    engineVersion: u32 = 0,
    apiVersion: u32 = API_VERSION_1_3,
};

pub const InstanceCreateInfo = extern struct {
    sType: StructureType = .instance_create_info,
    pNext: ?*const anyopaque = null,
    flags: u32 = 0,
    pApplicationInfo: ?*const ApplicationInfo = null,
    enabledLayerCount: u32 = 0,
    ppEnabledLayerNames: ?[*]const [*:0]const u8 = null,
    enabledExtensionCount: u32 = 0,
    ppEnabledExtensionNames: ?[*]const [*:0]const u8 = null,
};

pub const ExtensionProperties = extern struct {
    extensionName: [MAX_EXTENSION_NAME_SIZE]u8 = @splat(0),
    specVersion: u32 = 0,
};

pub const PhysicalDeviceLimits = extern struct {
    // 504 bytes of standard Vulkan 1.0 VkPhysicalDeviceLimits (8-byte aligned due to VkDeviceSize fields).
    maxImageDimension1D: u32 = 0,
    maxImageDimension2D: u32 = 0,
    maxImageDimension3D: u32 = 0,
    maxImageDimensionCube: u32 = 0,
    _rest_head: [480]u8 = @splat(0),
    _align_tail: u64 = 0,
};

pub const PhysicalDeviceSparseProperties = extern struct {
    residencyStandard2DBlockShape: u32 = 0,
    residencyStandard2DMultisampleBlockShape: u32 = 0,
    residencyStandard3DBlockShape: u32 = 0,
    residencyAlignedMipSize: u32 = 0,
    residencyNonResidentStrict: u32 = 0,
};

pub const PhysicalDeviceProperties = extern struct {
    apiVersion: u32 = 0,
    driverVersion: u32 = 0,
    vendorID: u32 = 0,
    deviceID: u32 = 0,
    deviceType: PhysicalDeviceType = .other,
    deviceName: [MAX_PHYSICAL_DEVICE_NAME_SIZE]u8 = @splat(0),
    pipelineCacheUUID: [UUID_SIZE]u8 = @splat(0),
    limits: PhysicalDeviceLimits = .{},
    sparseProperties: PhysicalDeviceSparseProperties = .{},
};

pub const MemoryType = extern struct {
    propertyFlags: u32 = 0,
    heapIndex: u32 = 0,
};

pub const MemoryHeap = extern struct {
    size: u64 = 0,
    flags: u32 = 0,
};

pub const PhysicalDeviceMemoryProperties = extern struct {
    memoryTypeCount: u32 = 0,
    memoryTypes: [MAX_MEMORY_TYPES]MemoryType = @splat(.{}),
    memoryHeapCount: u32 = 0,
    memoryHeaps: [MAX_MEMORY_HEAPS]MemoryHeap = @splat(.{}),
};

pub const QueueFamilyProperties = extern struct {
    queueFlags: u32 = 0,
    queueCount: u32 = 0,
    timestampValidBits: u32 = 0,
    minImageTransferGranularity: Extent3D = .{},
};

pub const DeviceQueueCreateInfo = extern struct {
    sType: StructureType = .device_queue_create_info,
    pNext: ?*const anyopaque = null,
    flags: u32 = 0,
    queueFamilyIndex: u32 = 0,
    queueCount: u32 = 1,
    pQueuePriorities: [*]const f32,
};

pub const DeviceCreateInfo = extern struct {
    sType: StructureType = .device_create_info,
    pNext: ?*const anyopaque = null,
    flags: u32 = 0,
    queueCreateInfoCount: u32 = 0,
    pQueueCreateInfos: ?[*]const DeviceQueueCreateInfo = null,
    enabledLayerCount: u32 = 0,
    ppEnabledLayerNames: ?[*]const [*:0]const u8 = null,
    enabledExtensionCount: u32 = 0,
    ppEnabledExtensionNames: ?[*]const [*:0]const u8 = null,
    pEnabledFeatures: ?*const anyopaque = null,
};

pub const Win32SurfaceCreateInfoKHR = extern struct {
    sType: StructureType = .win32_surface_create_info_khr,
    pNext: ?*const anyopaque = null,
    flags: u32 = 0,
    hinstance: ?*anyopaque = null,
    hwnd: ?*anyopaque = null,
};

pub const SurfaceCapabilitiesKHR = extern struct {
    minImageCount: u32 = 2,
    maxImageCount: u32 = 8,
    currentExtent: Extent2D = .{},
    minImageExtent: Extent2D = .{},
    maxImageExtent: Extent2D = .{ .width = 16384, .height = 16384 },
    maxImageArrayLayers: u32 = 1,
    supportedTransforms: u32 = SurfaceTransformFlagsKHR.IDENTITY,
    currentTransform: u32 = SurfaceTransformFlagsKHR.IDENTITY,
    supportedCompositeAlpha: u32 = CompositeAlphaFlagsKHR.OPAQUE,
    supportedUsageFlags: u32 = ImageUsageFlags.COLOR_ATTACHMENT | ImageUsageFlags.TRANSFER_DST,
};

pub const SurfaceFormatKHR = extern struct {
    format: Format = .b8g8r8a8_unorm,
    colorSpace: ColorSpaceKHR = .srgb_nonlinear_khr,
};

pub const SwapchainCreateInfoKHR = extern struct {
    sType: StructureType = .swapchain_create_info_khr,
    pNext: ?*const anyopaque = null,
    flags: u32 = 0,
    surface: SurfaceKHR = NULL_HANDLE,
    minImageCount: u32 = 2,
    imageFormat: Format = .b8g8r8a8_unorm,
    imageColorSpace: ColorSpaceKHR = .srgb_nonlinear_khr,
    imageExtent: Extent2D = .{},
    imageArrayLayers: u32 = 1,
    imageUsage: u32 = ImageUsageFlags.COLOR_ATTACHMENT,
    imageSharingMode: SharingMode = .exclusive,
    queueFamilyIndexCount: u32 = 0,
    pQueueFamilyIndices: ?[*]const u32 = null,
    preTransform: u32 = SurfaceTransformFlagsKHR.IDENTITY,
    compositeAlpha: u32 = CompositeAlphaFlagsKHR.OPAQUE,
    presentMode: PresentModeKHR = .fifo_khr,
    clipped: u32 = TRUE,
    oldSwapchain: SwapchainKHR = NULL_HANDLE,
};

pub const PresentInfoKHR = extern struct {
    sType: StructureType = .present_info_khr,
    pNext: ?*const anyopaque = null,
    waitSemaphoreCount: u32 = 0,
    pWaitSemaphores: ?[*]const Semaphore = null,
    swapchainCount: u32 = 1,
    pSwapchains: [*]const SwapchainKHR,
    pImageIndices: [*]const u32,
    pResults: ?[*]Result = null,
};

pub const ImageSubresourceRange = extern struct {
    aspectMask: u32 = ImageAspectFlags.COLOR,
    baseMipLevel: u32 = 0,
    levelCount: u32 = REMAINING_MIP_LEVELS,
    baseArrayLayer: u32 = 0,
    layerCount: u32 = REMAINING_ARRAY_LAYERS,
};

pub const BufferMemoryBarrier2 = extern struct {
    sType: StructureType = .buffer_memory_barrier_2,
    pNext: ?*const anyopaque = null,
    srcStageMask: u64 = PipelineStageFlags2.NONE,
    srcAccessMask: u64 = AccessFlags2.NONE,
    dstStageMask: u64 = PipelineStageFlags2.NONE,
    dstAccessMask: u64 = AccessFlags2.NONE,
    srcQueueFamilyIndex: u32 = QUEUE_FAMILY_IGNORED,
    dstQueueFamilyIndex: u32 = QUEUE_FAMILY_IGNORED,
    buffer: Buffer = NULL_HANDLE,
    offset: u64 = 0,
    size: u64 = WHOLE_SIZE,
};

pub const ImageMemoryBarrier2 = extern struct {
    sType: StructureType = .image_memory_barrier_2,
    pNext: ?*const anyopaque = null,
    srcStageMask: u64 = PipelineStageFlags2.NONE,
    srcAccessMask: u64 = AccessFlags2.NONE,
    dstStageMask: u64 = PipelineStageFlags2.NONE,
    dstAccessMask: u64 = AccessFlags2.NONE,
    oldLayout: ImageLayout = .undefined,
    newLayout: ImageLayout = .undefined,
    srcQueueFamilyIndex: u32 = QUEUE_FAMILY_IGNORED,
    dstQueueFamilyIndex: u32 = QUEUE_FAMILY_IGNORED,
    image: Image = NULL_HANDLE,
    subresourceRange: ImageSubresourceRange = .{},
};

pub const DependencyInfo = extern struct {
    sType: StructureType = .dependency_info,
    pNext: ?*const anyopaque = null,
    dependencyFlags: u32 = 0,
    memoryBarrierCount: u32 = 0,
    pMemoryBarriers: ?*const anyopaque = null,
    bufferMemoryBarrierCount: u32 = 0,
    pBufferMemoryBarriers: ?[*]const BufferMemoryBarrier2 = null,
    imageMemoryBarrierCount: u32 = 0,
    pImageMemoryBarriers: ?[*]const ImageMemoryBarrier2 = null,
};

pub const BufferUsageFlags = struct {
    pub const TRANSFER_SRC: u32 = 0x0000_0001;
    pub const TRANSFER_DST: u32 = 0x0000_0002;
    pub const UNIFORM_BUFFER: u32 = 0x0000_0010;
    pub const STORAGE_BUFFER: u32 = 0x0000_0020;
    pub const INDEX_BUFFER: u32 = 0x0000_0040;
    pub const VERTEX_BUFFER: u32 = 0x0000_0080;
};

pub const ShaderStageFlags = struct {
    pub const VERTEX: u32 = 0x0000_0001;
    pub const FRAGMENT: u32 = 0x0000_0010;
    pub const COMPUTE: u32 = 0x0000_0020;
    pub const ALL_GRAPHICS: u32 = 0x0000_001F;
};

pub const DescriptorType = enum(u32) {
    sampler = 0,
    sampled_image = 2,
    storage_image = 3,
    uniform_buffer = 6,
    storage_buffer = 7,
};

pub const IndexType = enum(u32) {
    uint16 = 0,
    uint32 = 1,
};

pub const DynamicState = enum(u32) {
    viewport = 0,
    scissor = 1,
    blend_constants = 4,
    stencil_reference = 8,
};

pub const AttachmentLoadOp = enum(u32) {
    load = 0,
    clear = 1,
    dont_care = 2,
};

pub const AttachmentStoreOp = enum(u32) {
    store = 0,
    dont_care = 1,
};

pub const Offset2D = extern struct { x: i32 = 0, y: i32 = 0 };
pub const Offset3D = extern struct { x: i32 = 0, y: i32 = 0, z: i32 = 0 };
pub const Rect2D = extern struct { offset: Offset2D = .{}, extent: Extent2D = .{} };

pub const Viewport = extern struct {
    x: f32 = 0,
    y: f32 = 0,
    width: f32 = 0,
    height: f32 = 0,
    minDepth: f32 = 0,
    maxDepth: f32 = 1,
};

pub const PhysicalDeviceVulkan13Features = extern struct {
    sType: StructureType = .physical_device_vulkan_1_3_features,
    pNext: ?*anyopaque = null,
    robustImageAccess: u32 = 0,
    inlineUniformBlock: u32 = 0,
    descriptorBindingInlineUniformBlockUpdateAfterBind: u32 = 0,
    pipelineCreationCacheControl: u32 = 0,
    privateData: u32 = 0,
    shaderDemoteToHelperInvocation: u32 = 0,
    shaderTerminateInvocation: u32 = 0,
    subgroupSizeControl: u32 = 0,
    computeFullSubgroups: u32 = 0,
    synchronization2: u32 = TRUE,
    textureCompressionASTC_HDR: u32 = 0,
    shaderZeroInitializeWorkgroupMemory: u32 = 0,
    dynamicRendering: u32 = TRUE,
    shaderIntegerDotProduct: u32 = 0,
    maintenance4: u32 = 0,
};

pub const BufferCreateInfo = extern struct {
    sType: StructureType = .buffer_create_info,
    pNext: ?*const anyopaque = null,
    flags: u32 = 0,
    size: u64 = 0,
    usage: u32 = 0,
    sharingMode: SharingMode = .exclusive,
    queueFamilyIndexCount: u32 = 0,
    pQueueFamilyIndices: ?[*]const u32 = null,
};

pub const ImageCreateInfo = extern struct {
    sType: StructureType = .image_create_info,
    pNext: ?*const anyopaque = null,
    flags: u32 = 0,
    imageType: u32 = 1, // 2D
    format: Format = .r8g8b8a8_unorm,
    extent: Extent3D = .{},
    mipLevels: u32 = 1,
    arrayLayers: u32 = 1,
    samples: u32 = 1,
    tiling: u32 = 0, // OPTIMAL
    usage: u32 = 0,
    sharingMode: SharingMode = .exclusive,
    queueFamilyIndexCount: u32 = 0,
    pQueueFamilyIndices: ?[*]const u32 = null,
    initialLayout: ImageLayout = .undefined,
};

pub const ComponentMapping = extern struct {
    r: u32 = 0,
    g: u32 = 0,
    b: u32 = 0,
    a: u32 = 0,
};

pub const ImageViewCreateInfo = extern struct {
    sType: StructureType = .image_view_create_info,
    pNext: ?*const anyopaque = null,
    flags: u32 = 0,
    image: Image = NULL_HANDLE,
    viewType: u32 = 1, // 2D
    format: Format = .r8g8b8a8_unorm,
    components: ComponentMapping = .{},
    subresourceRange: ImageSubresourceRange = .{},
};

pub const MemoryRequirements = extern struct {
    size: u64 = 0,
    alignment: u64 = 0,
    memoryTypeBits: u32 = 0,
};

pub const MemoryAllocateInfo = extern struct {
    sType: StructureType = .memory_allocate_info,
    pNext: ?*const anyopaque = null,
    allocationSize: u64 = 0,
    memoryTypeIndex: u32 = 0,
};

pub const ShaderModuleCreateInfo = extern struct {
    sType: StructureType = .shader_module_create_info,
    pNext: ?*const anyopaque = null,
    flags: u32 = 0,
    codeSize: usize = 0,
    pCode: [*]const u32,
};

pub const PipelineShaderStageCreateInfo = extern struct {
    sType: StructureType = .pipeline_shader_stage_create_info,
    pNext: ?*const anyopaque = null,
    flags: u32 = 0,
    stage: u32 = ShaderStageFlags.VERTEX,
    module: ShaderModule = NULL_HANDLE,
    pName: [*:0]const u8 = "main",
    pSpecializationInfo: ?*const anyopaque = null,
};

pub const VertexInputBindingDescription = extern struct {
    binding: u32 = 0,
    stride: u32 = 0,
    inputRate: u32 = 0, // VERTEX
};

pub const VertexInputAttributeDescription = extern struct {
    location: u32 = 0,
    binding: u32 = 0,
    format: Format = .r32g32b32_sfloat,
    offset: u32 = 0,
};

pub const PipelineVertexInputStateCreateInfo = extern struct {
    sType: StructureType = .pipeline_vertex_input_state_create_info,
    pNext: ?*const anyopaque = null,
    flags: u32 = 0,
    vertexBindingDescriptionCount: u32 = 0,
    pVertexBindingDescriptions: ?[*]const VertexInputBindingDescription = null,
    vertexAttributeDescriptionCount: u32 = 0,
    pVertexAttributeDescriptions: ?[*]const VertexInputAttributeDescription = null,
};

pub const PipelineInputAssemblyStateCreateInfo = extern struct {
    sType: StructureType = .pipeline_input_assembly_state_create_info,
    pNext: ?*const anyopaque = null,
    flags: u32 = 0,
    topology: u32 = 3, // TRIANGLE_LIST
    primitiveRestartEnable: u32 = FALSE,
};

pub const PipelineViewportStateCreateInfo = extern struct {
    sType: StructureType = .pipeline_viewport_state_create_info,
    pNext: ?*const anyopaque = null,
    flags: u32 = 0,
    viewportCount: u32 = 1,
    pViewports: ?[*]const Viewport = null,
    scissorCount: u32 = 1,
    pScissors: ?[*]const Rect2D = null,
};

pub const PipelineRasterizationStateCreateInfo = extern struct {
    sType: StructureType = .pipeline_rasterization_state_create_info,
    pNext: ?*const anyopaque = null,
    flags: u32 = 0,
    depthClampEnable: u32 = FALSE,
    rasterizerDiscardEnable: u32 = FALSE,
    polygonMode: u32 = 0, // FILL
    cullMode: u32 = 0, // NONE
    frontFace: u32 = 1, // CLOCKWISE
    depthBiasEnable: u32 = FALSE,
    depthBiasConstantFactor: f32 = 0,
    depthBiasClamp: f32 = 0,
    depthBiasSlopeFactor: f32 = 0,
    lineWidth: f32 = 1.0,
};

pub const PipelineMultisampleStateCreateInfo = extern struct {
    sType: StructureType = .pipeline_multisample_state_create_info,
    pNext: ?*const anyopaque = null,
    flags: u32 = 0,
    rasterizationSamples: u32 = 1,
    sampleShadingEnable: u32 = FALSE,
    minSampleShading: f32 = 1.0,
    pSampleMask: ?*const u32 = null,
    alphaToCoverageEnable: u32 = FALSE,
    alphaToOneEnable: u32 = FALSE,
};

pub const StencilOpState = extern struct {
    failOp: u32 = 0,
    passOp: u32 = 0,
    depthFailOp: u32 = 0,
    compareOp: u32 = 0,
    compareMask: u32 = 0,
    writeMask: u32 = 0,
    reference: u32 = 0,
};

pub const PipelineDepthStencilStateCreateInfo = extern struct {
    sType: StructureType = .pipeline_depth_stencil_state_create_info,
    pNext: ?*const anyopaque = null,
    flags: u32 = 0,
    depthTestEnable: u32 = FALSE,
    depthWriteEnable: u32 = FALSE,
    depthCompareOp: u32 = 1, // LESS
    depthBoundsTestEnable: u32 = FALSE,
    stencilTestEnable: u32 = FALSE,
    front: StencilOpState = .{},
    back: StencilOpState = .{},
    minDepthBounds: f32 = 0.0,
    maxDepthBounds: f32 = 1.0,
};

pub const PipelineColorBlendAttachmentState = extern struct {
    blendEnable: u32 = FALSE,
    srcColorBlendFactor: u32 = 1,
    dstColorBlendFactor: u32 = 0,
    colorBlendOp: u32 = 0,
    srcAlphaBlendFactor: u32 = 1,
    dstAlphaBlendFactor: u32 = 0,
    alphaBlendOp: u32 = 0,
    colorWriteMask: u32 = 0xF,
};

pub const PipelineColorBlendStateCreateInfo = extern struct {
    sType: StructureType = .pipeline_color_blend_state_create_info,
    pNext: ?*const anyopaque = null,
    flags: u32 = 0,
    logicOpEnable: u32 = FALSE,
    logicOp: u32 = 0,
    attachmentCount: u32 = 1,
    pAttachments: ?[*]const PipelineColorBlendAttachmentState = null,
    blendConstants: [4]f32 = .{ 0, 0, 0, 0 },
};

pub const PipelineDynamicStateCreateInfo = extern struct {
    sType: StructureType = .pipeline_dynamic_state_create_info,
    pNext: ?*const anyopaque = null,
    flags: u32 = 0,
    dynamicStateCount: u32 = 0,
    pDynamicStates: ?[*]const DynamicState = null,
};

pub const DescriptorSetLayoutBinding = extern struct {
    binding: u32 = 0,
    descriptorType: DescriptorType = .uniform_buffer,
    descriptorCount: u32 = 1,
    stageFlags: u32 = ShaderStageFlags.ALL_GRAPHICS,
    pImmutableSamplers: ?[*]const Sampler = null,
};

pub const DescriptorSetLayoutCreateInfo = extern struct {
    sType: StructureType = .descriptor_set_layout_create_info,
    pNext: ?*const anyopaque = null,
    flags: u32 = 0,
    bindingCount: u32 = 0,
    pBindings: ?[*]const DescriptorSetLayoutBinding = null,
};

pub const DescriptorPoolSize = extern struct {
    type: DescriptorType = .uniform_buffer,
    descriptorCount: u32 = 1,
};

pub const DescriptorPoolCreateInfo = extern struct {
    sType: StructureType = .descriptor_pool_create_info,
    pNext: ?*const anyopaque = null,
    flags: u32 = 0,
    maxSets: u32 = 1,
    poolSizeCount: u32 = 0,
    pPoolSizes: ?[*]const DescriptorPoolSize = null,
};

pub const DescriptorSetAllocateInfo = extern struct {
    sType: StructureType = .descriptor_set_allocate_info,
    pNext: ?*const anyopaque = null,
    descriptorPool: DescriptorPool = NULL_HANDLE,
    descriptorSetCount: u32 = 1,
    pSetLayouts: [*]const DescriptorSetLayout,
};

pub const DescriptorImageInfo = extern struct {
    sampler: Sampler = NULL_HANDLE,
    imageView: ImageView = NULL_HANDLE,
    imageLayout: ImageLayout = .shader_read_only_optimal,
};

pub const DescriptorBufferInfo = extern struct {
    buffer: Buffer = NULL_HANDLE,
    offset: u64 = 0,
    range: u64 = WHOLE_SIZE,
};

pub const SamplerCreateInfo = extern struct {
    sType: StructureType = .sampler_create_info,
    pNext: ?*const anyopaque = null,
    flags: u32 = 0,
    magFilter: u32 = 1, // LINEAR
    minFilter: u32 = 1, // LINEAR
    mipmapMode: u32 = 1, // LINEAR
    addressModeU: u32 = 0, // REPEAT
    addressModeV: u32 = 0, // REPEAT
    addressModeW: u32 = 0, // REPEAT
    mipLodBias: f32 = 0.0,
    anisotropyEnable: u32 = FALSE,
    maxAnisotropy: f32 = 1.0,
    compareEnable: u32 = FALSE,
    compareOp: u32 = 0,
    minLod: f32 = 0.0,
    maxLod: f32 = 1000.0,
    borderColor: u32 = 0,
    unnormalizedCoordinates: u32 = FALSE,
};

pub const SemaphoreCreateInfo = extern struct {
    sType: StructureType = .semaphore_create_info,
    pNext: ?*const anyopaque = null,
    flags: u32 = 0,
};

pub const WriteDescriptorSet = extern struct {
    sType: StructureType = .write_descriptor_set,
    pNext: ?*const anyopaque = null,
    dstSet: DescriptorSet = NULL_HANDLE,
    dstBinding: u32 = 0,
    dstArrayElement: u32 = 0,
    descriptorCount: u32 = 1,
    descriptorType: DescriptorType = .uniform_buffer,
    pImageInfo: ?[*]const DescriptorImageInfo = null,
    pBufferInfo: ?[*]const DescriptorBufferInfo = null,
    pTexelBufferView: ?*const anyopaque = null,
};

pub const PipelineLayoutCreateInfo = extern struct {
    sType: StructureType = .pipeline_layout_create_info,
    pNext: ?*const anyopaque = null,
    flags: u32 = 0,
    setLayoutCount: u32 = 0,
    pSetLayouts: ?[*]const DescriptorSetLayout = null,
    pushConstantRangeCount: u32 = 0,
    pPushConstantRanges: ?*const anyopaque = null,
};

pub const PipelineRenderingCreateInfo = extern struct {
    sType: StructureType = .pipeline_rendering_create_info,
    pNext: ?*const anyopaque = null,
    viewMask: u32 = 0,
    colorAttachmentCount: u32 = 1,
    pColorAttachmentFormats: ?[*]const Format = null,
    depthAttachmentFormat: Format = .undefined,
    stencilAttachmentFormat: Format = .undefined,
};

pub const GraphicsPipelineCreateInfo = extern struct {
    sType: StructureType = .graphics_pipeline_create_info,
    pNext: ?*const anyopaque = null,
    flags: u32 = 0,
    stageCount: u32 = 0,
    pStages: [*]const PipelineShaderStageCreateInfo,
    pVertexInputState: ?*const PipelineVertexInputStateCreateInfo = null,
    pInputAssemblyState: ?*const PipelineInputAssemblyStateCreateInfo = null,
    pTessellationState: ?*const anyopaque = null,
    pViewportState: ?*const PipelineViewportStateCreateInfo = null,
    pRasterizationState: ?*const PipelineRasterizationStateCreateInfo = null,
    pMultisampleState: ?*const PipelineMultisampleStateCreateInfo = null,
    pDepthStencilState: ?*const PipelineDepthStencilStateCreateInfo = null,
    pColorBlendState: ?*const PipelineColorBlendStateCreateInfo = null,
    pDynamicState: ?*const PipelineDynamicStateCreateInfo = null,
    layout: PipelineLayout = NULL_HANDLE,
    renderPass: u64 = NULL_HANDLE,
    subpass: u32 = 0,
    basePipelineHandle: Pipeline = NULL_HANDLE,
    basePipelineIndex: i32 = -1,
};

pub const CommandPoolCreateInfo = extern struct {
    sType: StructureType = .command_pool_create_info,
    pNext: ?*const anyopaque = null,
    flags: u32 = 0,
    queueFamilyIndex: u32 = 0,
};

pub const CommandBufferAllocateInfo = extern struct {
    sType: StructureType = .command_buffer_allocate_info,
    pNext: ?*const anyopaque = null,
    commandPool: CommandPool = NULL_HANDLE,
    level: u32 = 0, // PRIMARY
    commandBufferCount: u32 = 1,
};

pub const CommandBufferBeginInfo = extern struct {
    sType: StructureType = .command_buffer_begin_info,
    pNext: ?*const anyopaque = null,
    flags: u32 = 1, // ONE_TIME_SUBMIT
    pInheritanceInfo: ?*const anyopaque = null,
};

pub const ClearValue = extern union {
    color: [4]f32,
    depthStencil: extern struct { depth: f32, stencil: u32 },
};

pub const RenderingAttachmentInfo = extern struct {
    sType: StructureType = .rendering_attachment_info,
    pNext: ?*const anyopaque = null,
    imageView: ImageView = NULL_HANDLE,
    imageLayout: ImageLayout = .color_attachment_optimal,
    resolveMode: u32 = 0,
    resolveImageView: ImageView = NULL_HANDLE,
    resolveImageLayout: ImageLayout = .undefined,
    loadOp: AttachmentLoadOp = .clear,
    storeOp: AttachmentStoreOp = .store,
    clearValue: ClearValue = .{ .color = .{ 0, 0, 0, 1 } },
};

pub const RenderingInfo = extern struct {
    sType: StructureType = .rendering_info,
    pNext: ?*const anyopaque = null,
    flags: u32 = 0,
    renderArea: Rect2D = .{},
    layerCount: u32 = 1,
    viewMask: u32 = 0,
    colorAttachmentCount: u32 = 1,
    pColorAttachments: ?[*]const RenderingAttachmentInfo = null,
    pDepthAttachment: ?*const RenderingAttachmentInfo = null,
    pStencilAttachment: ?*const RenderingAttachmentInfo = null,
};

pub const ImageSubresourceLayers = extern struct {
    aspectMask: u32 = ImageAspectFlags.COLOR,
    mipLevel: u32 = 0,
    baseArrayLayer: u32 = 0,
    layerCount: u32 = 1,
};

pub const BufferImageCopy = extern struct {
    bufferOffset: u64 = 0,
    bufferRowLength: u32 = 0,
    bufferImageHeight: u32 = 0,
    imageSubresource: ImageSubresourceLayers = .{},
    imageOffset: Offset3D = .{},
    imageExtent: Extent3D = .{},
};

pub const ImageBlit = extern struct {
    srcSubresource: ImageSubresourceLayers = .{},
    srcOffsets: [2]Offset3D = .{ .{}, .{} },
    dstSubresource: ImageSubresourceLayers = .{},
    dstOffsets: [2]Offset3D = .{ .{}, .{} },
};

pub const SubmitInfo = extern struct {
    sType: StructureType = .submit_info,
    pNext: ?*const anyopaque = null,
    waitSemaphoreCount: u32 = 0,
    pWaitSemaphores: ?[*]const Semaphore = null,
    pWaitDstStageMask: ?[*]const u32 = null,
    commandBufferCount: u32 = 1,
    pCommandBuffers: ?[*]const CommandBuffer = null,
    signalSemaphoreCount: u32 = 0,
    pSignalSemaphores: ?[*]const Semaphore = null,
};

pub const FenceCreateInfo = extern struct {
    sType: StructureType = .fence_create_info,
    pNext: ?*const anyopaque = null,
    flags: u32 = 0,
};

test "Vulkan ABI struct sizes and API version packing" {
    try std.testing.expectEqual(@as(u32, (1 << 22) | (3 << 12)), API_VERSION_1_3);
    try std.testing.expectEqual(@as(u32, (1 << 22) | (4 << 12)), API_VERSION_1_4);
    try std.testing.expectEqual(@as(usize, 8), @sizeOf(Image));
    try std.testing.expectEqual(@as(usize, 8), @sizeOf(SwapchainKHR));
    try std.testing.expectEqual(@as(usize, 504), @sizeOf(PhysicalDeviceLimits));
    try std.testing.expectEqual(@as(usize, 8), @alignOf(PhysicalDeviceLimits));
    try std.testing.expectEqual(@as(usize, 296), @offsetOf(PhysicalDeviceProperties, "limits"));
    try std.testing.expectEqual(@as(usize, 800), @offsetOf(PhysicalDeviceProperties, "sparseProperties"));
    try std.testing.expectEqual(@as(usize, 824), @sizeOf(PhysicalDeviceProperties));
}
