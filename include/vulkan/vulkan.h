/*
 * SPDX-License-Identifier: BSD-3-Clause
 * Copyright (c) 2026 buntatoes
 *
 * Soju (Inlined in Bitters): Umbrella Vulkan C interoperability header.
 *
 * Trademark notice: Compatible with the Khronos Vulkan specification
 * (Apache-2.0 spec/registry). Vulkan is a registered trademark of
 * The Khronos Group Inc.
 */

#ifndef VULKAN_H_
#define VULKAN_H_ 1

#include "vk_platform.h"
#include "vulkan_core.h"

#ifdef VK_USE_PLATFORM_WIN32_KHR
#include <windows.h>
#include "vulkan_win32.h"
#endif

#endif /* VULKAN_H_ */
