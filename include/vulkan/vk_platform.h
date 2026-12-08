/*
 * SPDX-License-Identifier: BSD-3-Clause
 * Copyright (c) 2026 buntatoes
 *
 * Soju (Inlined in Bitters): Vulkan C ABI platform calling conventions and
 * fundamental integer/size type includes.
 *
 * Trademark notice: Compatible with the Khronos Vulkan specification
 * (Apache-2.0 spec/registry). Vulkan is a registered trademark of
 * The Khronos Group Inc.
 */

#ifndef VK_PLATFORM_H_
#define VK_PLATFORM_H_ 1

#ifdef __cplusplus
extern "C" {
#endif

#if !defined(VK_NO_STDDEF_H)
#include <stddef.h>
#endif

#if !defined(VK_NO_STDINT_H)
#include <stdint.h>
#endif

/*
 * Calling convention annotations matching the public Vulkan C ABI:
 * - Windows (MSVC / MinGW, 32-bit and 64-bit): __stdcall
 * - Android ARMv7 32-bit hard-float: aapcs-vfp
 * - Linux / POSIX / other targets: default C calling convention
 */
#if defined(_WIN32)
    #define VKAPI_ATTR
    #define VKAPI_CALL __stdcall
    #define VKAPI_PTR  VKAPI_CALL
#elif defined(__ANDROID__) && defined(__ARM_ARCH) && __ARM_ARCH < 7
    #error "Vulkan is not supported for the ARMv5/ARMv6 Android ABI"
#elif defined(__ANDROID__) && defined(__ARM_ARCH) && __ARM_ARCH >= 7 && defined(__ARM_32BIT_STATE)
    #define VKAPI_ATTR __attribute__((pcs("aapcs-vfp")))
    #define VKAPI_CALL
    #define VKAPI_PTR  VKAPI_ATTR
#else
    #define VKAPI_ATTR
    #define VKAPI_CALL
    #define VKAPI_PTR
#endif

#ifdef __cplusplus
}
#endif

#endif /* VK_PLATFORM_H_ */
