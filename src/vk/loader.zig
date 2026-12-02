// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Dynamic Vulkan 1.3 / 1.4 loader (vulkan-1.dll on Windows PE, optional mock/host loader in tests)
// with Vulkan 1.3 baseline + 1.4 opportunistic feature capability flags.

const std = @import("std");
const builtin = @import("builtin");
const vk = @import("types.zig");
const abi = @import("../com/abi.zig");

// Vulkan uses Win64 calling convention across the PE boundary — screw up vk_cc once and XMM6..XMM15 will quietly beat your stack frame like a rented piñata full of bees.
pub const vk_cc = abi.win_cc;

pub const PfnVoidFunction = *const fn () callconv(vk_cc) void;
pub const PfnGetInstanceProcAddr = *const fn (vk.Instance, [*:0]const u8) callconv(vk_cc) ?PfnVoidFunction;
pub const PfnGetDeviceProcAddr = *const fn (vk.Device, [*:0]const u8) callconv(vk_cc) ?PfnVoidFunction;
pub const PfnEnumerateInstanceVersion = *const fn (*u32) callconv(vk_cc) vk.Result;
pub const PfnEnumerateInstanceExtensionProperties = *const fn (?[*:0]const u8, *u32, ?[*]vk.ExtensionProperties) callconv(vk_cc) vk.Result;
pub const PfnCreateInstance = *const fn (*const vk.InstanceCreateInfo, ?*const anyopaque, *vk.Instance) callconv(vk_cc) vk.Result;
pub const PfnDestroyInstance = *const fn (vk.Instance, ?*const anyopaque) callconv(vk_cc) void;
pub const PfnEnumeratePhysicalDevices = *const fn (vk.Instance, *u32, ?[*]vk.PhysicalDevice) callconv(vk_cc) vk.Result;
pub const PfnGetPhysicalDeviceProperties = *const fn (vk.PhysicalDevice, *vk.PhysicalDeviceProperties) callconv(vk_cc) void;
pub const PfnGetPhysicalDeviceProperties2 = *const fn (vk.PhysicalDevice, *vk.PhysicalDeviceProperties2) callconv(vk_cc) void;
pub const PfnGetPhysicalDeviceFeatures = *const fn (vk.PhysicalDevice, *vk.PhysicalDeviceFeatures) callconv(vk_cc) void;
pub const PfnGetPhysicalDeviceFeatures2 = *const fn (vk.PhysicalDevice, *vk.PhysicalDeviceFeatures2) callconv(vk_cc) void;
pub const PfnGetPhysicalDeviceFormatProperties = *const fn (vk.PhysicalDevice, vk.Format, *vk.FormatProperties) callconv(vk_cc) void;
pub const PfnGetPhysicalDeviceMemoryProperties = *const fn (vk.PhysicalDevice, *vk.PhysicalDeviceMemoryProperties) callconv(vk_cc) void;
pub const PfnGetPhysicalDeviceMemoryProperties2 = *const fn (vk.PhysicalDevice, *vk.PhysicalDeviceMemoryProperties2) callconv(vk_cc) void;
pub const PfnGetPhysicalDeviceQueueFamilyProperties = *const fn (vk.PhysicalDevice, *u32, ?[*]vk.QueueFamilyProperties) callconv(vk_cc) void;
pub const PfnEnumerateDeviceExtensionProperties = *const fn (vk.PhysicalDevice, ?[*:0]const u8, *u32, ?[*]vk.ExtensionProperties) callconv(vk_cc) vk.Result;
pub const PfnCreateDevice = *const fn (vk.PhysicalDevice, *const vk.DeviceCreateInfo, ?*const anyopaque, *vk.Device) callconv(vk_cc) vk.Result;
pub const PfnDestroyDevice = *const fn (vk.Device, ?*const anyopaque) callconv(vk_cc) void;
pub const PfnGetDeviceQueue = *const fn (vk.Device, u32, u32, *vk.Queue) callconv(vk_cc) void;
pub const PfnDeviceWaitIdle = *const fn (vk.Device) callconv(vk_cc) vk.Result;
pub const PfnQueueWaitIdle = *const fn (vk.Queue) callconv(vk_cc) vk.Result;
pub const PfnCreateWin32SurfaceKHR = *const fn (vk.Instance, *const vk.Win32SurfaceCreateInfoKHR, ?*const anyopaque, *vk.SurfaceKHR) callconv(vk_cc) vk.Result;
pub const PfnDestroySurfaceKHR = *const fn (vk.Instance, vk.SurfaceKHR, ?*const anyopaque) callconv(vk_cc) void;
pub const PfnGetPhysicalDeviceSurfaceCapabilitiesKHR = *const fn (vk.PhysicalDevice, vk.SurfaceKHR, *vk.SurfaceCapabilitiesKHR) callconv(vk_cc) vk.Result;
pub const PfnGetPhysicalDeviceSurfaceFormatsKHR = *const fn (vk.PhysicalDevice, vk.SurfaceKHR, *u32, ?[*]vk.SurfaceFormatKHR) callconv(vk_cc) vk.Result;
pub const PfnGetPhysicalDeviceSurfacePresentModesKHR = *const fn (vk.PhysicalDevice, vk.SurfaceKHR, *u32, ?[*]vk.PresentModeKHR) callconv(vk_cc) vk.Result;
pub const PfnCreateSwapchainKHR = *const fn (vk.Device, *const vk.SwapchainCreateInfoKHR, ?*const anyopaque, *vk.SwapchainKHR) callconv(vk_cc) vk.Result;
pub const PfnDestroySwapchainKHR = *const fn (vk.Device, vk.SwapchainKHR, ?*const anyopaque) callconv(vk_cc) void;
pub const PfnGetSwapchainImagesKHR = *const fn (vk.Device, vk.SwapchainKHR, *u32, ?[*]vk.Image) callconv(vk_cc) vk.Result;
pub const PfnAcquireNextImageKHR = *const fn (vk.Device, vk.SwapchainKHR, u64, vk.Semaphore, vk.Fence, *u32) callconv(vk_cc) vk.Result;
pub const PfnQueuePresentKHR = *const fn (vk.Queue, *const vk.PresentInfoKHR) callconv(vk_cc) vk.Result;
pub const PfnCmdPipelineBarrier2 = *const fn (vk.CommandBuffer, *const vk.DependencyInfo) callconv(vk_cc) void;
pub const PfnCreateBuffer = *const fn (vk.Device, *const vk.BufferCreateInfo, ?*const anyopaque, *vk.Buffer) callconv(vk_cc) vk.Result;
pub const PfnDestroyBuffer = *const fn (vk.Device, vk.Buffer, ?*const anyopaque) callconv(vk_cc) void;
pub const PfnGetBufferMemoryRequirements = *const fn (vk.Device, vk.Buffer, *vk.MemoryRequirements) callconv(vk_cc) void;
pub const PfnCreateImage = *const fn (vk.Device, *const vk.ImageCreateInfo, ?*const anyopaque, *vk.Image) callconv(vk_cc) vk.Result;
pub const PfnDestroyImage = *const fn (vk.Device, vk.Image, ?*const anyopaque) callconv(vk_cc) void;
pub const PfnGetImageMemoryRequirements = *const fn (vk.Device, vk.Image, *vk.MemoryRequirements) callconv(vk_cc) void;
pub const PfnCreateImageView = *const fn (vk.Device, *const vk.ImageViewCreateInfo, ?*const anyopaque, *vk.ImageView) callconv(vk_cc) vk.Result;
pub const PfnDestroyImageView = *const fn (vk.Device, vk.ImageView, ?*const anyopaque) callconv(vk_cc) void;
pub const PfnCreateBufferView = *const fn (vk.Device, *const vk.BufferViewCreateInfo, ?*const anyopaque, *vk.BufferView) callconv(vk_cc) vk.Result;
pub const PfnDestroyBufferView = *const fn (vk.Device, vk.BufferView, ?*const anyopaque) callconv(vk_cc) void;
pub const PfnAllocateMemory = *const fn (vk.Device, *const vk.MemoryAllocateInfo, ?*const anyopaque, *vk.DeviceMemory) callconv(vk_cc) vk.Result;
pub const PfnFreeMemory = *const fn (vk.Device, vk.DeviceMemory, ?*const anyopaque) callconv(vk_cc) void;
pub const PfnBindBufferMemory = *const fn (vk.Device, vk.Buffer, vk.DeviceMemory, u64) callconv(vk_cc) vk.Result;
pub const PfnBindImageMemory = *const fn (vk.Device, vk.Image, vk.DeviceMemory, u64) callconv(vk_cc) vk.Result;
pub const PfnMapMemory = *const fn (vk.Device, vk.DeviceMemory, u64, u64, u32, *?*anyopaque) callconv(vk_cc) vk.Result;
pub const PfnUnmapMemory = *const fn (vk.Device, vk.DeviceMemory) callconv(vk_cc) void;
pub const PfnCreateShaderModule = *const fn (vk.Device, *const vk.ShaderModuleCreateInfo, ?*const anyopaque, *vk.ShaderModule) callconv(vk_cc) vk.Result;
pub const PfnDestroyShaderModule = *const fn (vk.Device, vk.ShaderModule, ?*const anyopaque) callconv(vk_cc) void;
pub const PfnCreateDescriptorSetLayout = *const fn (vk.Device, *const vk.DescriptorSetLayoutCreateInfo, ?*const anyopaque, *vk.DescriptorSetLayout) callconv(vk_cc) vk.Result;
pub const PfnDestroyDescriptorSetLayout = *const fn (vk.Device, vk.DescriptorSetLayout, ?*const anyopaque) callconv(vk_cc) void;
pub const PfnCreateDescriptorPool = *const fn (vk.Device, *const vk.DescriptorPoolCreateInfo, ?*const anyopaque, *vk.DescriptorPool) callconv(vk_cc) vk.Result;
pub const PfnDestroyDescriptorPool = *const fn (vk.Device, vk.DescriptorPool, ?*const anyopaque) callconv(vk_cc) void;
pub const PfnResetDescriptorPool = *const fn (vk.Device, vk.DescriptorPool, u32) callconv(vk_cc) vk.Result;
pub const PfnAllocateDescriptorSets = *const fn (vk.Device, *const vk.DescriptorSetAllocateInfo, [*]vk.DescriptorSet) callconv(vk_cc) vk.Result;
pub const PfnUpdateDescriptorSets = *const fn (vk.Device, u32, ?[*]const vk.WriteDescriptorSet, u32, ?*const anyopaque) callconv(vk_cc) void;
pub const PfnCreatePipelineLayout = *const fn (vk.Device, *const vk.PipelineLayoutCreateInfo, ?*const anyopaque, *vk.PipelineLayout) callconv(vk_cc) vk.Result;
pub const PfnDestroyPipelineLayout = *const fn (vk.Device, vk.PipelineLayout, ?*const anyopaque) callconv(vk_cc) void;
pub const PfnCreateGraphicsPipelines = *const fn (vk.Device, vk.PipelineCache, u32, [*]const vk.GraphicsPipelineCreateInfo, ?*const anyopaque, [*]vk.Pipeline) callconv(vk_cc) vk.Result;
pub const PfnCreateComputePipelines = *const fn (vk.Device, vk.PipelineCache, u32, [*]const vk.ComputePipelineCreateInfo, ?*const anyopaque, [*]vk.Pipeline) callconv(vk_cc) vk.Result;
pub const PfnDestroyPipeline = *const fn (vk.Device, vk.Pipeline, ?*const anyopaque) callconv(vk_cc) void;
pub const PfnCreatePipelineCache = *const fn (vk.Device, *const vk.PipelineCacheCreateInfo, ?*const anyopaque, *vk.PipelineCache) callconv(vk_cc) vk.Result;
pub const PfnGetPipelineCacheData = *const fn (vk.Device, vk.PipelineCache, *usize, ?*anyopaque) callconv(vk_cc) vk.Result;
pub const PfnDestroyPipelineCache = *const fn (vk.Device, vk.PipelineCache, ?*const anyopaque) callconv(vk_cc) void;
pub const PfnSetHdrMetadataEXT = *const fn (vk.Device, u32, [*]const vk.SwapchainKHR, [*]const vk.HdrMetadataEXT) callconv(vk_cc) void;
pub const PfnCreateCommandPool = *const fn (vk.Device, *const vk.CommandPoolCreateInfo, ?*const anyopaque, *vk.CommandPool) callconv(vk_cc) vk.Result;
pub const PfnDestroyCommandPool = *const fn (vk.Device, vk.CommandPool, ?*const anyopaque) callconv(vk_cc) void;
pub const PfnAllocateCommandBuffers = *const fn (vk.Device, *const vk.CommandBufferAllocateInfo, [*]vk.CommandBuffer) callconv(vk_cc) vk.Result;
pub const PfnBeginCommandBuffer = *const fn (vk.CommandBuffer, *const vk.CommandBufferBeginInfo) callconv(vk_cc) vk.Result;
pub const PfnEndCommandBuffer = *const fn (vk.CommandBuffer) callconv(vk_cc) vk.Result;
pub const PfnCmdBeginRendering = *const fn (vk.CommandBuffer, *const vk.RenderingInfo) callconv(vk_cc) void;
pub const PfnCmdEndRendering = *const fn (vk.CommandBuffer) callconv(vk_cc) void;
pub const PfnCmdBindPipeline = *const fn (vk.CommandBuffer, u32, vk.Pipeline) callconv(vk_cc) void;
pub const PfnCmdBindDescriptorSets = *const fn (vk.CommandBuffer, u32, vk.PipelineLayout, u32, u32, [*]const vk.DescriptorSet, u32, ?[*]const u32) callconv(vk_cc) void;
pub const PfnCmdSetViewport = *const fn (vk.CommandBuffer, u32, u32, [*]const vk.Viewport) callconv(vk_cc) void;
pub const PfnCmdSetScissor = *const fn (vk.CommandBuffer, u32, u32, [*]const vk.Rect2D) callconv(vk_cc) void;
pub const PfnCmdSetBlendConstants = *const fn (vk.CommandBuffer, *const [4]f32) callconv(vk_cc) void;
pub const PfnCmdSetStencilReference = *const fn (vk.CommandBuffer, u32, u32) callconv(vk_cc) void;
pub const PfnCmdBindVertexBuffers = *const fn (vk.CommandBuffer, u32, u32, [*]const vk.Buffer, [*]const u64) callconv(vk_cc) void;
pub const PfnCmdBindIndexBuffer = *const fn (vk.CommandBuffer, vk.Buffer, u64, vk.IndexType) callconv(vk_cc) void;
pub const PfnCmdDraw = *const fn (vk.CommandBuffer, u32, u32, u32, u32) callconv(vk_cc) void;
pub const PfnCmdDrawIndexed = *const fn (vk.CommandBuffer, u32, u32, u32, i32, u32) callconv(vk_cc) void;
pub const PfnCmdDrawIndirect = *const fn (vk.CommandBuffer, vk.Buffer, u64, u32, u32) callconv(vk_cc) void;
pub const PfnCmdDrawIndexedIndirect = *const fn (vk.CommandBuffer, vk.Buffer, u64, u32, u32) callconv(vk_cc) void;
pub const PfnCmdDispatch = *const fn (vk.CommandBuffer, u32, u32, u32) callconv(vk_cc) void;
pub const PfnCmdDispatchIndirect = *const fn (vk.CommandBuffer, vk.Buffer, u64) callconv(vk_cc) void;
pub const PfnCmdFillBuffer = *const fn (vk.CommandBuffer, vk.Buffer, u64, u64, u32) callconv(vk_cc) void;
pub const PfnCmdClearColorImage = *const fn (vk.CommandBuffer, vk.Image, vk.ImageLayout, *const vk.ClearColorValue, u32, [*]const vk.ImageSubresourceRange) callconv(vk_cc) void;
pub const PfnCmdCopyImageToBuffer = *const fn (vk.CommandBuffer, vk.Image, vk.ImageLayout, vk.Buffer, u32, [*]const vk.BufferImageCopy) callconv(vk_cc) void;
pub const PfnCmdCopyBuffer = *const fn (vk.CommandBuffer, vk.Buffer, vk.Buffer, u32, [*]const vk.BufferCopy) callconv(vk_cc) void;
pub const PfnCmdCopyBufferToImage = *const fn (vk.CommandBuffer, vk.Buffer, vk.Image, vk.ImageLayout, u32, [*]const vk.BufferImageCopy) callconv(vk_cc) void;
pub const PfnCmdCopyImage = *const fn (vk.CommandBuffer, vk.Image, vk.ImageLayout, vk.Image, vk.ImageLayout, u32, [*]const vk.ImageCopy) callconv(vk_cc) void;
pub const PfnCmdBlitImage = *const fn (vk.CommandBuffer, vk.Image, vk.ImageLayout, vk.Image, vk.ImageLayout, u32, [*]const vk.ImageBlit, u32) callconv(vk_cc) void;
pub const PfnFreeCommandBuffers = *const fn (vk.Device, vk.CommandPool, u32, [*]const vk.CommandBuffer) callconv(vk_cc) void;
pub const PfnResetCommandBuffer = *const fn (vk.CommandBuffer, u32) callconv(vk_cc) vk.Result;
pub const PfnCreateSampler = *const fn (vk.Device, *const vk.SamplerCreateInfo, ?*const anyopaque, *vk.Sampler) callconv(vk_cc) vk.Result;
pub const PfnDestroySampler = *const fn (vk.Device, vk.Sampler, ?*const anyopaque) callconv(vk_cc) void;
pub const PfnCreateSemaphore = *const fn (vk.Device, *const vk.SemaphoreCreateInfo, ?*const anyopaque, *vk.Semaphore) callconv(vk_cc) vk.Result;
pub const PfnDestroySemaphore = *const fn (vk.Device, vk.Semaphore, ?*const anyopaque) callconv(vk_cc) void;
pub const PfnQueueSubmit = *const fn (vk.Queue, u32, [*]const vk.SubmitInfo, vk.Fence) callconv(vk_cc) vk.Result;
pub const PfnCreateFence = *const fn (vk.Device, *const vk.FenceCreateInfo, ?*const anyopaque, *vk.Fence) callconv(vk_cc) vk.Result;
pub const PfnDestroyFence = *const fn (vk.Device, vk.Fence, ?*const anyopaque) callconv(vk_cc) void;
pub const PfnWaitForFences = *const fn (vk.Device, u32, [*]const vk.Fence, u32, u64) callconv(vk_cc) vk.Result;
pub const PfnResetFences = *const fn (vk.Device, u32, [*]const vk.Fence) callconv(vk_cc) vk.Result;
pub const PfnCreateQueryPool = *const fn (vk.Device, *const vk.QueryPoolCreateInfo, ?*const anyopaque, *vk.QueryPool) callconv(vk_cc) vk.Result;
pub const PfnDestroyQueryPool = *const fn (vk.Device, vk.QueryPool, ?*const anyopaque) callconv(vk_cc) void;
pub const PfnGetQueryPoolResults = *const fn (vk.Device, vk.QueryPool, u32, u32, usize, *anyopaque, u64, u32) callconv(vk_cc) vk.Result;
pub const PfnCmdResetQueryPool = *const fn (vk.CommandBuffer, vk.QueryPool, u32, u32) callconv(vk_cc) void;
pub const PfnCmdBeginQuery = *const fn (vk.CommandBuffer, vk.QueryPool, u32, u32) callconv(vk_cc) void;
pub const PfnCmdEndQuery = *const fn (vk.CommandBuffer, vk.QueryPool, u32) callconv(vk_cc) void;

/// Negotiated Vulkan 1.3 baseline + Vulkan 1.4 opportunistic capability summary.
pub const FeatureProfile = struct {
    api_version: u32 = vk.API_VERSION_1_3,
    has_vulkan_1_4: bool = false,
    dynamic_rendering: bool = true,
    synchronization2: bool = true,
    timeline_semaphore: bool = true,
    extended_dynamic_state: bool = true,
    extended_dynamic_state3: bool = false,
    graphics_pipeline_library: bool = false,
    push_descriptor: bool = false,
    win32_surface: bool = false,
    swapchain: bool = false,

    pub fn fromApiVersion(api_version: u32) FeatureProfile {
        const is_1_4 = api_version >= vk.API_VERSION_1_4;
        const is_1_3 = api_version >= vk.API_VERSION_1_3;
        return .{
            .api_version = api_version,
            .has_vulkan_1_4 = is_1_4,
            .dynamic_rendering = is_1_3,
            .synchronization2 = is_1_3,
            .timeline_semaphore = is_1_3,
            .extended_dynamic_state = is_1_3,
            .push_descriptor = is_1_4,
        };
    }
};

/// Dynamic Vulkan loader and resolved instance/device dispatch tables.
pub const Loader = struct {
    module: ?*anyopaque = null,
    vkGetInstanceProcAddr: ?PfnGetInstanceProcAddr = null,
    vkEnumerateInstanceVersion: ?PfnEnumerateInstanceVersion = null,
    vkEnumerateInstanceExtensionProperties: ?PfnEnumerateInstanceExtensionProperties = null,
    vkCreateInstance: ?PfnCreateInstance = null,
    vkDestroyInstance: ?PfnDestroyInstance = null,
    vkEnumeratePhysicalDevices: ?PfnEnumeratePhysicalDevices = null,
    vkGetPhysicalDeviceProperties: ?PfnGetPhysicalDeviceProperties = null,
    vkGetPhysicalDeviceProperties2: ?PfnGetPhysicalDeviceProperties2 = null,
    vkGetPhysicalDeviceFeatures: ?PfnGetPhysicalDeviceFeatures = null,
    vkGetPhysicalDeviceFeatures2: ?PfnGetPhysicalDeviceFeatures2 = null,
    vkGetPhysicalDeviceFormatProperties: ?PfnGetPhysicalDeviceFormatProperties = null,
    vkGetPhysicalDeviceMemoryProperties: ?PfnGetPhysicalDeviceMemoryProperties = null,
    vkGetPhysicalDeviceMemoryProperties2: ?PfnGetPhysicalDeviceMemoryProperties2 = null,
    vkGetPhysicalDeviceQueueFamilyProperties: ?PfnGetPhysicalDeviceQueueFamilyProperties = null,
    vkEnumerateDeviceExtensionProperties: ?PfnEnumerateDeviceExtensionProperties = null,
    vkCreateDevice: ?PfnCreateDevice = null,
    vkDestroyDevice: ?PfnDestroyDevice = null,
    vkGetDeviceQueue: ?PfnGetDeviceQueue = null,
    vkDeviceWaitIdle: ?PfnDeviceWaitIdle = null,
    vkQueueWaitIdle: ?PfnQueueWaitIdle = null,
    vkCreateWin32SurfaceKHR: ?PfnCreateWin32SurfaceKHR = null,
    vkDestroySurfaceKHR: ?PfnDestroySurfaceKHR = null,
    vkGetPhysicalDeviceSurfaceCapabilitiesKHR: ?PfnGetPhysicalDeviceSurfaceCapabilitiesKHR = null,
    vkGetPhysicalDeviceSurfaceFormatsKHR: ?PfnGetPhysicalDeviceSurfaceFormatsKHR = null,
    vkGetPhysicalDeviceSurfacePresentModesKHR: ?PfnGetPhysicalDeviceSurfacePresentModesKHR = null,
    vkCreateSwapchainKHR: ?PfnCreateSwapchainKHR = null,
    vkDestroySwapchainKHR: ?PfnDestroySwapchainKHR = null,
    vkGetSwapchainImagesKHR: ?PfnGetSwapchainImagesKHR = null,
    vkAcquireNextImageKHR: ?PfnAcquireNextImageKHR = null,
    vkQueuePresentKHR: ?PfnQueuePresentKHR = null,
    vkCmdPipelineBarrier2: ?PfnCmdPipelineBarrier2 = null,
    vkCreateBuffer: ?PfnCreateBuffer = null,
    vkDestroyBuffer: ?PfnDestroyBuffer = null,
    vkGetBufferMemoryRequirements: ?PfnGetBufferMemoryRequirements = null,
    vkCreateImage: ?PfnCreateImage = null,
    vkDestroyImage: ?PfnDestroyImage = null,
    vkGetImageMemoryRequirements: ?PfnGetImageMemoryRequirements = null,
    vkCreateImageView: ?PfnCreateImageView = null,
    vkDestroyImageView: ?PfnDestroyImageView = null,
    vkCreateBufferView: ?PfnCreateBufferView = null,
    vkDestroyBufferView: ?PfnDestroyBufferView = null,
    vkAllocateMemory: ?PfnAllocateMemory = null,
    vkFreeMemory: ?PfnFreeMemory = null,
    vkBindBufferMemory: ?PfnBindBufferMemory = null,
    vkBindImageMemory: ?PfnBindImageMemory = null,
    vkMapMemory: ?PfnMapMemory = null,
    vkUnmapMemory: ?PfnUnmapMemory = null,
    vkCreateShaderModule: ?PfnCreateShaderModule = null,
    vkDestroyShaderModule: ?PfnDestroyShaderModule = null,
    vkCreateDescriptorSetLayout: ?PfnCreateDescriptorSetLayout = null,
    vkDestroyDescriptorSetLayout: ?PfnDestroyDescriptorSetLayout = null,
    vkCreateDescriptorPool: ?PfnCreateDescriptorPool = null,
    vkDestroyDescriptorPool: ?PfnDestroyDescriptorPool = null,
    vkResetDescriptorPool: ?PfnResetDescriptorPool = null,
    vkAllocateDescriptorSets: ?PfnAllocateDescriptorSets = null,
    vkUpdateDescriptorSets: ?PfnUpdateDescriptorSets = null,
    vkCreatePipelineLayout: ?PfnCreatePipelineLayout = null,
    vkDestroyPipelineLayout: ?PfnDestroyPipelineLayout = null,
    vkCreateGraphicsPipelines: ?PfnCreateGraphicsPipelines = null,
    vkCreateComputePipelines: ?PfnCreateComputePipelines = null,
    vkDestroyPipeline: ?PfnDestroyPipeline = null,
    vkCreatePipelineCache: ?PfnCreatePipelineCache = null,
    vkGetPipelineCacheData: ?PfnGetPipelineCacheData = null,
    vkDestroyPipelineCache: ?PfnDestroyPipelineCache = null,
    vkSetHdrMetadataEXT: ?PfnSetHdrMetadataEXT = null,
    vkCreateCommandPool: ?PfnCreateCommandPool = null,
    vkDestroyCommandPool: ?PfnDestroyCommandPool = null,
    vkAllocateCommandBuffers: ?PfnAllocateCommandBuffers = null,
    vkBeginCommandBuffer: ?PfnBeginCommandBuffer = null,
    vkEndCommandBuffer: ?PfnEndCommandBuffer = null,
    vkCmdBeginRendering: ?PfnCmdBeginRendering = null,
    vkCmdEndRendering: ?PfnCmdEndRendering = null,
    vkCmdBindPipeline: ?PfnCmdBindPipeline = null,
    vkCmdBindDescriptorSets: ?PfnCmdBindDescriptorSets = null,
    vkCmdSetViewport: ?PfnCmdSetViewport = null,
    vkCmdSetScissor: ?PfnCmdSetScissor = null,
    vkCmdSetBlendConstants: ?PfnCmdSetBlendConstants = null,
    vkCmdSetStencilReference: ?PfnCmdSetStencilReference = null,
    vkCmdBindVertexBuffers: ?PfnCmdBindVertexBuffers = null,
    vkCmdBindIndexBuffer: ?PfnCmdBindIndexBuffer = null,
    vkCmdDraw: ?PfnCmdDraw = null,
    vkCmdDrawIndexed: ?PfnCmdDrawIndexed = null,
    vkCmdDrawIndirect: ?PfnCmdDrawIndirect = null,
    vkCmdDrawIndexedIndirect: ?PfnCmdDrawIndexedIndirect = null,
    vkCmdDispatch: ?PfnCmdDispatch = null,
    vkCmdDispatchIndirect: ?PfnCmdDispatchIndirect = null,
    vkCmdFillBuffer: ?PfnCmdFillBuffer = null,
    vkCmdClearColorImage: ?PfnCmdClearColorImage = null,
    vkCmdCopyImageToBuffer: ?PfnCmdCopyImageToBuffer = null,
    vkCmdCopyBuffer: ?PfnCmdCopyBuffer = null,
    vkCmdCopyBufferToImage: ?PfnCmdCopyBufferToImage = null,
    vkCmdCopyImage: ?PfnCmdCopyImage = null,
    vkCmdBlitImage: ?PfnCmdBlitImage = null,
    vkFreeCommandBuffers: ?PfnFreeCommandBuffers = null,
    vkResetCommandBuffer: ?PfnResetCommandBuffer = null,
    vkCreateSampler: ?PfnCreateSampler = null,
    vkDestroySampler: ?PfnDestroySampler = null,
    vkCreateSemaphore: ?PfnCreateSemaphore = null,
    vkDestroySemaphore: ?PfnDestroySemaphore = null,
    vkQueueSubmit: ?PfnQueueSubmit = null,
    vkCreateFence: ?PfnCreateFence = null,
    vkDestroyFence: ?PfnDestroyFence = null,
    vkWaitForFences: ?PfnWaitForFences = null,
    vkResetFences: ?PfnResetFences = null,
    vkCreateQueryPool: ?PfnCreateQueryPool = null,
    vkDestroyQueryPool: ?PfnDestroyQueryPool = null,
    vkGetQueryPoolResults: ?PfnGetQueryPoolResults = null,
    vkCmdResetQueryPool: ?PfnCmdResetQueryPool = null,
    vkCmdBeginQuery: ?PfnCmdBeginQuery = null,
    vkCmdEndQuery: ?PfnCmdEndQuery = null,

    pub fn loadSystem() ?Loader {
        if (builtin.os.tag == .windows) {
            return loadWindows();
        }
        if (builtin.os.tag == .linux and builtin.link_libc) {
            return loadLinux();
        }
        return null;
    }

    fn loadLinux() ?Loader {
        const dl = struct {
            extern "c" fn dlopen(filename: [*:0]const u8, flags: c_int) ?*anyopaque;
            extern "c" fn dlsym(handle: ?*anyopaque, symbol: [*:0]const u8) ?*anyopaque;
        };
        const RTLD_NOW: c_int = 2;
        const mod = dl.dlopen("libvulkan.so.1", RTLD_NOW) orelse return null;
        var self = Loader{ .module = mod };
        inline for (@typeInfo(Loader).@"struct".field_names) |fname| {
            if (comptime std.mem.startsWith(u8, fname, "vk")) {
                if (dl.dlsym(mod, fname.ptr)) |raw| {
                    @field(self, fname) = @ptrCast(@alignCast(raw));
                }
            }
        }
        return self;
    }

    fn loadWindows() ?Loader {
        const k32 = struct {
            extern "kernel32" fn LoadLibraryA(name: [*:0]const u8) callconv(.winapi) ?*anyopaque;
            extern "kernel32" fn GetProcAddress(mod: *anyopaque, name: [*:0]const u8) callconv(.winapi) ?*anyopaque;
        };

        const mod = k32.LoadLibraryA("vulkan-1.dll") orelse return null;
        var self = Loader{ .module = mod };

        self.vkGetInstanceProcAddr = resolveMod(PfnGetInstanceProcAddr, k32.GetProcAddress, mod, "vkGetInstanceProcAddr");
        self.vkEnumerateInstanceVersion = resolveMod(PfnEnumerateInstanceVersion, k32.GetProcAddress, mod, "vkEnumerateInstanceVersion");
        self.vkEnumerateInstanceExtensionProperties = resolveMod(PfnEnumerateInstanceExtensionProperties, k32.GetProcAddress, mod, "vkEnumerateInstanceExtensionProperties");
        self.vkCreateInstance = resolveMod(PfnCreateInstance, k32.GetProcAddress, mod, "vkCreateInstance");
        self.vkDestroyInstance = resolveMod(PfnDestroyInstance, k32.GetProcAddress, mod, "vkDestroyInstance");
        self.vkEnumeratePhysicalDevices = resolveMod(PfnEnumeratePhysicalDevices, k32.GetProcAddress, mod, "vkEnumeratePhysicalDevices");
        self.vkGetPhysicalDeviceProperties = resolveMod(PfnGetPhysicalDeviceProperties, k32.GetProcAddress, mod, "vkGetPhysicalDeviceProperties");
        self.vkGetPhysicalDeviceProperties2 = resolveMod(PfnGetPhysicalDeviceProperties2, k32.GetProcAddress, mod, "vkGetPhysicalDeviceProperties2");
        self.vkGetPhysicalDeviceFeatures = resolveMod(PfnGetPhysicalDeviceFeatures, k32.GetProcAddress, mod, "vkGetPhysicalDeviceFeatures");
        self.vkGetPhysicalDeviceFeatures2 = resolveMod(PfnGetPhysicalDeviceFeatures2, k32.GetProcAddress, mod, "vkGetPhysicalDeviceFeatures2");
        self.vkGetPhysicalDeviceFormatProperties = resolveMod(PfnGetPhysicalDeviceFormatProperties, k32.GetProcAddress, mod, "vkGetPhysicalDeviceFormatProperties");
        self.vkGetPhysicalDeviceMemoryProperties = resolveMod(PfnGetPhysicalDeviceMemoryProperties, k32.GetProcAddress, mod, "vkGetPhysicalDeviceMemoryProperties");
        self.vkGetPhysicalDeviceMemoryProperties2 = resolveMod(PfnGetPhysicalDeviceMemoryProperties2, k32.GetProcAddress, mod, "vkGetPhysicalDeviceMemoryProperties2");
        self.vkGetPhysicalDeviceQueueFamilyProperties = resolveMod(PfnGetPhysicalDeviceQueueFamilyProperties, k32.GetProcAddress, mod, "vkGetPhysicalDeviceQueueFamilyProperties");
        self.vkEnumerateDeviceExtensionProperties = resolveMod(PfnEnumerateDeviceExtensionProperties, k32.GetProcAddress, mod, "vkEnumerateDeviceExtensionProperties");
        self.vkCreateDevice = resolveMod(PfnCreateDevice, k32.GetProcAddress, mod, "vkCreateDevice");
        self.vkDestroyDevice = resolveMod(PfnDestroyDevice, k32.GetProcAddress, mod, "vkDestroyDevice");
        self.vkGetDeviceQueue = resolveMod(PfnGetDeviceQueue, k32.GetProcAddress, mod, "vkGetDeviceQueue");
        self.vkDeviceWaitIdle = resolveMod(PfnDeviceWaitIdle, k32.GetProcAddress, mod, "vkDeviceWaitIdle");
        self.vkQueueWaitIdle = resolveMod(PfnQueueWaitIdle, k32.GetProcAddress, mod, "vkQueueWaitIdle");
        self.vkCreateWin32SurfaceKHR = resolveMod(PfnCreateWin32SurfaceKHR, k32.GetProcAddress, mod, "vkCreateWin32SurfaceKHR");
        self.vkDestroySurfaceKHR = resolveMod(PfnDestroySurfaceKHR, k32.GetProcAddress, mod, "vkDestroySurfaceKHR");
        self.vkGetPhysicalDeviceSurfaceCapabilitiesKHR = resolveMod(PfnGetPhysicalDeviceSurfaceCapabilitiesKHR, k32.GetProcAddress, mod, "vkGetPhysicalDeviceSurfaceCapabilitiesKHR");
        self.vkGetPhysicalDeviceSurfaceFormatsKHR = resolveMod(PfnGetPhysicalDeviceSurfaceFormatsKHR, k32.GetProcAddress, mod, "vkGetPhysicalDeviceSurfaceFormatsKHR");
        self.vkGetPhysicalDeviceSurfacePresentModesKHR = resolveMod(PfnGetPhysicalDeviceSurfacePresentModesKHR, k32.GetProcAddress, mod, "vkGetPhysicalDeviceSurfacePresentModesKHR");
        self.vkCreateSwapchainKHR = resolveMod(PfnCreateSwapchainKHR, k32.GetProcAddress, mod, "vkCreateSwapchainKHR");
        self.vkDestroySwapchainKHR = resolveMod(PfnDestroySwapchainKHR, k32.GetProcAddress, mod, "vkDestroySwapchainKHR");
        self.vkGetSwapchainImagesKHR = resolveMod(PfnGetSwapchainImagesKHR, k32.GetProcAddress, mod, "vkGetSwapchainImagesKHR");
        self.vkAcquireNextImageKHR = resolveMod(PfnAcquireNextImageKHR, k32.GetProcAddress, mod, "vkAcquireNextImageKHR");
        self.vkQueuePresentKHR = resolveMod(PfnQueuePresentKHR, k32.GetProcAddress, mod, "vkQueuePresentKHR");
        self.vkCmdPipelineBarrier2 = resolveMod(PfnCmdPipelineBarrier2, k32.GetProcAddress, mod, "vkCmdPipelineBarrier2");
        self.vkCreateBuffer = resolveMod(PfnCreateBuffer, k32.GetProcAddress, mod, "vkCreateBuffer");
        self.vkDestroyBuffer = resolveMod(PfnDestroyBuffer, k32.GetProcAddress, mod, "vkDestroyBuffer");
        self.vkGetBufferMemoryRequirements = resolveMod(PfnGetBufferMemoryRequirements, k32.GetProcAddress, mod, "vkGetBufferMemoryRequirements");
        self.vkCreateImage = resolveMod(PfnCreateImage, k32.GetProcAddress, mod, "vkCreateImage");
        self.vkDestroyImage = resolveMod(PfnDestroyImage, k32.GetProcAddress, mod, "vkDestroyImage");
        self.vkGetImageMemoryRequirements = resolveMod(PfnGetImageMemoryRequirements, k32.GetProcAddress, mod, "vkGetImageMemoryRequirements");
        self.vkCreateImageView = resolveMod(PfnCreateImageView, k32.GetProcAddress, mod, "vkCreateImageView");
        self.vkDestroyImageView = resolveMod(PfnDestroyImageView, k32.GetProcAddress, mod, "vkDestroyImageView");
        self.vkCreateBufferView = resolveMod(PfnCreateBufferView, k32.GetProcAddress, mod, "vkCreateBufferView");
        self.vkDestroyBufferView = resolveMod(PfnDestroyBufferView, k32.GetProcAddress, mod, "vkDestroyBufferView");
        self.vkAllocateMemory = resolveMod(PfnAllocateMemory, k32.GetProcAddress, mod, "vkAllocateMemory");
        self.vkFreeMemory = resolveMod(PfnFreeMemory, k32.GetProcAddress, mod, "vkFreeMemory");
        self.vkBindBufferMemory = resolveMod(PfnBindBufferMemory, k32.GetProcAddress, mod, "vkBindBufferMemory");
        self.vkBindImageMemory = resolveMod(PfnBindImageMemory, k32.GetProcAddress, mod, "vkBindImageMemory");
        self.vkMapMemory = resolveMod(PfnMapMemory, k32.GetProcAddress, mod, "vkMapMemory");
        self.vkUnmapMemory = resolveMod(PfnUnmapMemory, k32.GetProcAddress, mod, "vkUnmapMemory");
        self.vkCreateShaderModule = resolveMod(PfnCreateShaderModule, k32.GetProcAddress, mod, "vkCreateShaderModule");
        self.vkDestroyShaderModule = resolveMod(PfnDestroyShaderModule, k32.GetProcAddress, mod, "vkDestroyShaderModule");
        self.vkCreateDescriptorSetLayout = resolveMod(PfnCreateDescriptorSetLayout, k32.GetProcAddress, mod, "vkCreateDescriptorSetLayout");
        self.vkDestroyDescriptorSetLayout = resolveMod(PfnDestroyDescriptorSetLayout, k32.GetProcAddress, mod, "vkDestroyDescriptorSetLayout");
        self.vkCreateDescriptorPool = resolveMod(PfnCreateDescriptorPool, k32.GetProcAddress, mod, "vkCreateDescriptorPool");
        self.vkDestroyDescriptorPool = resolveMod(PfnDestroyDescriptorPool, k32.GetProcAddress, mod, "vkDestroyDescriptorPool");
        self.vkResetDescriptorPool = resolveMod(PfnResetDescriptorPool, k32.GetProcAddress, mod, "vkResetDescriptorPool");
        self.vkAllocateDescriptorSets = resolveMod(PfnAllocateDescriptorSets, k32.GetProcAddress, mod, "vkAllocateDescriptorSets");
        self.vkUpdateDescriptorSets = resolveMod(PfnUpdateDescriptorSets, k32.GetProcAddress, mod, "vkUpdateDescriptorSets");
        self.vkCreatePipelineLayout = resolveMod(PfnCreatePipelineLayout, k32.GetProcAddress, mod, "vkCreatePipelineLayout");
        self.vkDestroyPipelineLayout = resolveMod(PfnDestroyPipelineLayout, k32.GetProcAddress, mod, "vkDestroyPipelineLayout");
        self.vkCreateGraphicsPipelines = resolveMod(PfnCreateGraphicsPipelines, k32.GetProcAddress, mod, "vkCreateGraphicsPipelines");
        self.vkCreateComputePipelines = resolveMod(PfnCreateComputePipelines, k32.GetProcAddress, mod, "vkCreateComputePipelines");
        self.vkDestroyPipeline = resolveMod(PfnDestroyPipeline, k32.GetProcAddress, mod, "vkDestroyPipeline");
        self.vkCreatePipelineCache = resolveMod(PfnCreatePipelineCache, k32.GetProcAddress, mod, "vkCreatePipelineCache");
        self.vkGetPipelineCacheData = resolveMod(PfnGetPipelineCacheData, k32.GetProcAddress, mod, "vkGetPipelineCacheData");
        self.vkDestroyPipelineCache = resolveMod(PfnDestroyPipelineCache, k32.GetProcAddress, mod, "vkDestroyPipelineCache");
        self.vkSetHdrMetadataEXT = resolveMod(PfnSetHdrMetadataEXT, k32.GetProcAddress, mod, "vkSetHdrMetadataEXT");
        self.vkCreateCommandPool = resolveMod(PfnCreateCommandPool, k32.GetProcAddress, mod, "vkCreateCommandPool");
        self.vkDestroyCommandPool = resolveMod(PfnDestroyCommandPool, k32.GetProcAddress, mod, "vkDestroyCommandPool");
        self.vkAllocateCommandBuffers = resolveMod(PfnAllocateCommandBuffers, k32.GetProcAddress, mod, "vkAllocateCommandBuffers");
        self.vkBeginCommandBuffer = resolveMod(PfnBeginCommandBuffer, k32.GetProcAddress, mod, "vkBeginCommandBuffer");
        self.vkEndCommandBuffer = resolveMod(PfnEndCommandBuffer, k32.GetProcAddress, mod, "vkEndCommandBuffer");
        self.vkCmdBeginRendering = resolveMod(PfnCmdBeginRendering, k32.GetProcAddress, mod, "vkCmdBeginRendering");
        self.vkCmdEndRendering = resolveMod(PfnCmdEndRendering, k32.GetProcAddress, mod, "vkCmdEndRendering");
        self.vkCmdBindPipeline = resolveMod(PfnCmdBindPipeline, k32.GetProcAddress, mod, "vkCmdBindPipeline");
        self.vkCmdBindDescriptorSets = resolveMod(PfnCmdBindDescriptorSets, k32.GetProcAddress, mod, "vkCmdBindDescriptorSets");
        self.vkCmdSetViewport = resolveMod(PfnCmdSetViewport, k32.GetProcAddress, mod, "vkCmdSetViewport");
        self.vkCmdSetScissor = resolveMod(PfnCmdSetScissor, k32.GetProcAddress, mod, "vkCmdSetScissor");
        self.vkCmdSetBlendConstants = resolveMod(PfnCmdSetBlendConstants, k32.GetProcAddress, mod, "vkCmdSetBlendConstants");
        self.vkCmdSetStencilReference = resolveMod(PfnCmdSetStencilReference, k32.GetProcAddress, mod, "vkCmdSetStencilReference");
        self.vkCmdBindVertexBuffers = resolveMod(PfnCmdBindVertexBuffers, k32.GetProcAddress, mod, "vkCmdBindVertexBuffers");
        self.vkCmdBindIndexBuffer = resolveMod(PfnCmdBindIndexBuffer, k32.GetProcAddress, mod, "vkCmdBindIndexBuffer");
        self.vkCmdDraw = resolveMod(PfnCmdDraw, k32.GetProcAddress, mod, "vkCmdDraw");
        self.vkCmdDrawIndexed = resolveMod(PfnCmdDrawIndexed, k32.GetProcAddress, mod, "vkCmdDrawIndexed");
        self.vkCmdDrawIndirect = resolveMod(PfnCmdDrawIndirect, k32.GetProcAddress, mod, "vkCmdDrawIndirect");
        self.vkCmdDrawIndexedIndirect = resolveMod(PfnCmdDrawIndexedIndirect, k32.GetProcAddress, mod, "vkCmdDrawIndexedIndirect");
        self.vkCmdDispatch = resolveMod(PfnCmdDispatch, k32.GetProcAddress, mod, "vkCmdDispatch");
        self.vkCmdDispatchIndirect = resolveMod(PfnCmdDispatchIndirect, k32.GetProcAddress, mod, "vkCmdDispatchIndirect");
        self.vkCmdFillBuffer = resolveMod(PfnCmdFillBuffer, k32.GetProcAddress, mod, "vkCmdFillBuffer");
        self.vkCmdClearColorImage = resolveMod(PfnCmdClearColorImage, k32.GetProcAddress, mod, "vkCmdClearColorImage");
        self.vkCmdCopyImageToBuffer = resolveMod(PfnCmdCopyImageToBuffer, k32.GetProcAddress, mod, "vkCmdCopyImageToBuffer");
        self.vkCmdCopyBuffer = resolveMod(PfnCmdCopyBuffer, k32.GetProcAddress, mod, "vkCmdCopyBuffer");
        self.vkCmdCopyBufferToImage = resolveMod(PfnCmdCopyBufferToImage, k32.GetProcAddress, mod, "vkCmdCopyBufferToImage");
        self.vkCmdCopyImage = resolveMod(PfnCmdCopyImage, k32.GetProcAddress, mod, "vkCmdCopyImage");
        self.vkCmdBlitImage = resolveMod(PfnCmdBlitImage, k32.GetProcAddress, mod, "vkCmdBlitImage");
        self.vkFreeCommandBuffers = resolveMod(PfnFreeCommandBuffers, k32.GetProcAddress, mod, "vkFreeCommandBuffers");
        self.vkResetCommandBuffer = resolveMod(PfnResetCommandBuffer, k32.GetProcAddress, mod, "vkResetCommandBuffer");
        self.vkCreateSampler = resolveMod(PfnCreateSampler, k32.GetProcAddress, mod, "vkCreateSampler");
        self.vkDestroySampler = resolveMod(PfnDestroySampler, k32.GetProcAddress, mod, "vkDestroySampler");
        self.vkCreateSemaphore = resolveMod(PfnCreateSemaphore, k32.GetProcAddress, mod, "vkCreateSemaphore");
        self.vkDestroySemaphore = resolveMod(PfnDestroySemaphore, k32.GetProcAddress, mod, "vkDestroySemaphore");
        self.vkQueueSubmit = resolveMod(PfnQueueSubmit, k32.GetProcAddress, mod, "vkQueueSubmit");
        self.vkCreateFence = resolveMod(PfnCreateFence, k32.GetProcAddress, mod, "vkCreateFence");
        self.vkDestroyFence = resolveMod(PfnDestroyFence, k32.GetProcAddress, mod, "vkDestroyFence");
        self.vkWaitForFences = resolveMod(PfnWaitForFences, k32.GetProcAddress, mod, "vkWaitForFences");
        self.vkResetFences = resolveMod(PfnResetFences, k32.GetProcAddress, mod, "vkResetFences");
        self.vkCreateQueryPool = resolveMod(PfnCreateQueryPool, k32.GetProcAddress, mod, "vkCreateQueryPool");
        self.vkDestroyQueryPool = resolveMod(PfnDestroyQueryPool, k32.GetProcAddress, mod, "vkDestroyQueryPool");
        self.vkGetQueryPoolResults = resolveMod(PfnGetQueryPoolResults, k32.GetProcAddress, mod, "vkGetQueryPoolResults");
        self.vkCmdResetQueryPool = resolveMod(PfnCmdResetQueryPool, k32.GetProcAddress, mod, "vkCmdResetQueryPool");
        self.vkCmdBeginQuery = resolveMod(PfnCmdBeginQuery, k32.GetProcAddress, mod, "vkCmdBeginQuery");
        self.vkCmdEndQuery = resolveMod(PfnCmdEndQuery, k32.GetProcAddress, mod, "vkCmdEndQuery");

        return self;
    }

    /// Resolves instance-scoped extension functions once a VkInstance has been created.
    pub fn loadInstanceFns(self: *Loader, instance: vk.Instance) void {
        const gipa = self.vkGetInstanceProcAddr orelse return;
        if (self.vkDestroyImageView == null) {
            self.vkDestroyImageView = castProc(PfnDestroyImageView, gipa(instance, "vkDestroyImageView"));
        }
        if (self.vkCreateBufferView == null) {
            self.vkCreateBufferView = castProc(PfnCreateBufferView, gipa(instance, "vkCreateBufferView"));
        }
        if (self.vkDestroyBufferView == null) {
            self.vkDestroyBufferView = castProc(PfnDestroyBufferView, gipa(instance, "vkDestroyBufferView"));
        }
        if (self.vkCreateWin32SurfaceKHR == null) {
            self.vkCreateWin32SurfaceKHR = castProc(PfnCreateWin32SurfaceKHR, gipa(instance, "vkCreateWin32SurfaceKHR"));
        }
        if (self.vkDestroySurfaceKHR == null) {
            self.vkDestroySurfaceKHR = castProc(PfnDestroySurfaceKHR, gipa(instance, "vkDestroySurfaceKHR"));
        }
        if (self.vkGetPhysicalDeviceSurfaceCapabilitiesKHR == null) {
            self.vkGetPhysicalDeviceSurfaceCapabilitiesKHR = castProc(PfnGetPhysicalDeviceSurfaceCapabilitiesKHR, gipa(instance, "vkGetPhysicalDeviceSurfaceCapabilitiesKHR"));
        }
        if (self.vkGetPhysicalDeviceSurfaceFormatsKHR == null) {
            self.vkGetPhysicalDeviceSurfaceFormatsKHR = castProc(PfnGetPhysicalDeviceSurfaceFormatsKHR, gipa(instance, "vkGetPhysicalDeviceSurfaceFormatsKHR"));
        }
        if (self.vkGetPhysicalDeviceSurfacePresentModesKHR == null) {
            self.vkGetPhysicalDeviceSurfacePresentModesKHR = castProc(PfnGetPhysicalDeviceSurfacePresentModesKHR, gipa(instance, "vkGetPhysicalDeviceSurfacePresentModesKHR"));
        }
        if (self.vkCreateSwapchainKHR == null) {
            self.vkCreateSwapchainKHR = castProc(PfnCreateSwapchainKHR, gipa(instance, "vkCreateSwapchainKHR"));
        }
        if (self.vkDestroySwapchainKHR == null) {
            self.vkDestroySwapchainKHR = castProc(PfnDestroySwapchainKHR, gipa(instance, "vkDestroySwapchainKHR"));
        }
        if (self.vkGetSwapchainImagesKHR == null) {
            self.vkGetSwapchainImagesKHR = castProc(PfnGetSwapchainImagesKHR, gipa(instance, "vkGetSwapchainImagesKHR"));
        }
        if (self.vkAcquireNextImageKHR == null) {
            self.vkAcquireNextImageKHR = castProc(PfnAcquireNextImageKHR, gipa(instance, "vkAcquireNextImageKHR"));
        }
        if (self.vkQueuePresentKHR == null) {
            self.vkQueuePresentKHR = castProc(PfnQueuePresentKHR, gipa(instance, "vkQueuePresentKHR"));
        }
        if (self.vkCmdPipelineBarrier2 == null) {
            self.vkCmdPipelineBarrier2 = castProc(PfnCmdPipelineBarrier2, gipa(instance, "vkCmdPipelineBarrier2"));
        }
        if (self.vkResetDescriptorPool == null) {
            self.vkResetDescriptorPool = castProc(PfnResetDescriptorPool, gipa(instance, "vkResetDescriptorPool"));
        }
        if (self.vkCmdBlitImage == null) {
            self.vkCmdBlitImage = castProc(PfnCmdBlitImage, gipa(instance, "vkCmdBlitImage"));
        }
        if (self.vkCmdSetBlendConstants == null) {
            self.vkCmdSetBlendConstants = castProc(PfnCmdSetBlendConstants, gipa(instance, "vkCmdSetBlendConstants"));
        }
        if (self.vkCmdSetStencilReference == null) {
            self.vkCmdSetStencilReference = castProc(PfnCmdSetStencilReference, gipa(instance, "vkCmdSetStencilReference"));
        }
        if (self.vkGetPhysicalDeviceFeatures == null) {
            self.vkGetPhysicalDeviceFeatures = castProc(PfnGetPhysicalDeviceFeatures, gipa(instance, "vkGetPhysicalDeviceFeatures"));
        }
        if (self.vkGetPhysicalDeviceFeatures2 == null) {
            self.vkGetPhysicalDeviceFeatures2 = castProc(PfnGetPhysicalDeviceFeatures2, gipa(instance, "vkGetPhysicalDeviceFeatures2"));
        }
        if (self.vkGetPhysicalDeviceProperties2 == null) {
            self.vkGetPhysicalDeviceProperties2 = castProc(PfnGetPhysicalDeviceProperties2, gipa(instance, "vkGetPhysicalDeviceProperties2"));
        }
        if (self.vkGetPhysicalDeviceFormatProperties == null) {
            self.vkGetPhysicalDeviceFormatProperties = castProc(PfnGetPhysicalDeviceFormatProperties, gipa(instance, "vkGetPhysicalDeviceFormatProperties"));
        }
        if (self.vkGetPhysicalDeviceMemoryProperties2 == null) {
            self.vkGetPhysicalDeviceMemoryProperties2 = castProc(PfnGetPhysicalDeviceMemoryProperties2, gipa(instance, "vkGetPhysicalDeviceMemoryProperties2"));
        }
        if (self.vkCreatePipelineCache == null) {
            self.vkCreatePipelineCache = castProc(PfnCreatePipelineCache, gipa(instance, "vkCreatePipelineCache"));
        }
        if (self.vkGetPipelineCacheData == null) {
            self.vkGetPipelineCacheData = castProc(PfnGetPipelineCacheData, gipa(instance, "vkGetPipelineCacheData"));
        }
        if (self.vkDestroyPipelineCache == null) {
            self.vkDestroyPipelineCache = castProc(PfnDestroyPipelineCache, gipa(instance, "vkDestroyPipelineCache"));
        }
        if (self.vkSetHdrMetadataEXT == null) {
            self.vkSetHdrMetadataEXT = castProc(PfnSetHdrMetadataEXT, gipa(instance, "vkSetHdrMetadataEXT"));
        }
        if (self.vkCmdDrawIndirect == null) {
            self.vkCmdDrawIndirect = castProc(PfnCmdDrawIndirect, gipa(instance, "vkCmdDrawIndirect"));
        }
        if (self.vkCmdDrawIndexedIndirect == null) {
            self.vkCmdDrawIndexedIndirect = castProc(PfnCmdDrawIndexedIndirect, gipa(instance, "vkCmdDrawIndexedIndirect"));
        }
        if (self.vkCmdDispatchIndirect == null) {
            self.vkCmdDispatchIndirect = castProc(PfnCmdDispatchIndirect, gipa(instance, "vkCmdDispatchIndirect"));
        }
        if (self.vkCmdFillBuffer == null) {
            self.vkCmdFillBuffer = castProc(PfnCmdFillBuffer, gipa(instance, "vkCmdFillBuffer"));
        }
        if (self.vkCmdCopyBuffer == null) {
            self.vkCmdCopyBuffer = castProc(PfnCmdCopyBuffer, gipa(instance, "vkCmdCopyBuffer"));
        }
        if (self.vkCmdClearColorImage == null) {
            self.vkCmdClearColorImage = castProc(PfnCmdClearColorImage, gipa(instance, "vkCmdClearColorImage"));
        }
    }

    pub fn queryInstanceVersion(self: *const Loader) u32 {
        if (self.vkEnumerateInstanceVersion) |f| {
            var ver: u32 = vk.API_VERSION_1_0;
            if (f(&ver) == .success and ver >= vk.API_VERSION_1_0) {
                return ver;
            }
        }
        return vk.API_VERSION_1_3;
    }

    fn resolveMod(
        comptime Fn: type,
        get_proc: *const fn (*anyopaque, [*:0]const u8) callconv(.winapi) ?*anyopaque,
        mod: *anyopaque,
        name: [*:0]const u8,
    ) ?Fn {
        const ptr = get_proc(mod, name) orelse return null;
        return @ptrCast(@alignCast(ptr));
    }

    fn castProc(comptime Fn: type, proc: ?PfnVoidFunction) ?Fn {
        const p = proc orelse return null;
        return @ptrCast(p);
    }
};

/// Selects the optimal present mode for a given DXGI SyncInterval.
/// SyncInterval == 0 prefers IMMEDIATE (when tearing allowed), then MAILBOX,
/// then FIFO_LATEST_READY_EXT, then IMMEDIATE, then FIFO.
/// SyncInterval >= 1 selects FIFO_LATEST_READY_EXT (if advertised for low-latency VRR/vsync)
/// or FIFO (standard vsync).
pub fn choosePresentMode(available: []const vk.PresentModeKHR, sync_interval: u32, allow_tearing: bool) vk.PresentModeKHR {
    if (sync_interval >= 1) {
        for (available) |m| {
            if (m == .fifo_latest_ready_ext) return .fifo_latest_ready_ext;
        }
        return .fifo_khr;
    }

    if (allow_tearing) {
        for (available) |m| {
            if (m == .immediate_khr) return .immediate_khr;
        }
    }
    for (available) |m| {
        if (m == .mailbox_khr) return .mailbox_khr;
    }
    for (available) |m| {
        if (m == .fifo_latest_ready_ext) return .fifo_latest_ready_ext;
    }
    for (available) |m| {
        if (m == .immediate_khr) return .immediate_khr;
    }
    return .fifo_khr;
}

test "Vulkan 1.3 baseline + 1.4 fast-path FeatureProfile and present mode negotiation" {
    const p13 = FeatureProfile.fromApiVersion(vk.API_VERSION_1_3);
    try std.testing.expect(!p13.has_vulkan_1_4);
    try std.testing.expect(p13.dynamic_rendering);
    try std.testing.expect(p13.synchronization2);
    try std.testing.expect(p13.timeline_semaphore);
    try std.testing.expect(!p13.push_descriptor);

    const p14 = FeatureProfile.fromApiVersion(vk.API_VERSION_1_4);
    try std.testing.expect(p14.has_vulkan_1_4);
    try std.testing.expect(p14.push_descriptor);

    const modes = [_]vk.PresentModeKHR{ .fifo_khr, .mailbox_khr, .immediate_khr };
    try std.testing.expectEqual(vk.PresentModeKHR.fifo_khr, choosePresentMode(&modes, 1, false));
    try std.testing.expectEqual(vk.PresentModeKHR.mailbox_khr, choosePresentMode(&modes, 0, false));
    try std.testing.expectEqual(vk.PresentModeKHR.immediate_khr, choosePresentMode(&modes, 0, true));
}
