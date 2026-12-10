// Diagnostic comparison of the named SkyLight entry only. Its result never
// enables registration. A matching caller cannot establish a callee's ABI.
#pragma once
#import "NativeCursorBridge.h"
#include <stdio.h>

#if defined(__arm64__)
#include <CommonCrypto/CommonDigest.h>
#include <libunwind.h>
#include <mach/mach.h>
#include <mach/mach_vm.h>
#include <stdint.h>
#include <string.h>

// Retain register operands, stack offsets and local branch destinations.
// Ignore only address displacements in these PC-relative instruction forms.
static uint32_t comparableWord(uint32_t word, size_t offset, size_t length) {
    if ((word & 0x7c000000u) == 0x14000000u) { // B, BL
        int64_t imm = word & 0x03ffffffu;
        if (imm & (1u << 25)) imm -= (1u << 26);
        int64_t destination = (int64_t)offset + 4 * imm;
        if (destination < 0 || destination >= (int64_t)length) return word & 0xfc000000u;
    }
    if ((word & 0x1f000000u) == 0x10000000u) // ADR, ADRP
        return word & ~0x60ffffe0u;
    if ((word & 0x3b000000u) == 0x18000000u) // literal load / prefetch
        return word & ~0x00ffffe0u;
    return word;
}

// LC_FUNCTION_STARTS gives individual function extents even where macOS 15
// compact-unwind ranges cover several adjacent functions. Unwind metadata is
// only consulted when the table is unavailable.
static void printEntryComparison(void *symbol) {
    if (!symbol) {
        puts("entry_comparison=unavailable reason=missing-symbol");
        return;
    }
    uintptr_t start = (uintptr_t)symbol;
    size_t length = 0;
    const char *boundary = "function-starts";
    if (!NativeCursorFunctionLength(symbol, &length)) {
        boundary = "unwind";
        unw_context_t context;
        unw_cursor_t cursor;
        unw_proc_info_t bounds;
        if (unw_getcontext(&context) || unw_init_local(&cursor, &context) ||
            unw_set_reg(&cursor, UNW_REG_IP, start + 4) || unw_get_proc_info(&cursor, &bounds) ||
            bounds.start_ip != start || bounds.end_ip <= start) {
            puts("entry_comparison=unavailable reason=unknown-function-bounds");
            return;
        }
        length = bounds.end_ip - start;
    }
    uint32_t words[4096];
    if (length > sizeof(words) || length % sizeof(*words)) {
        printf("entry_comparison=unavailable reason=unexpected-size bytes=%zu\n", length);
        return;
    }
    mach_vm_size_t copied = 0;
    if (mach_vm_read_overwrite(mach_task_self(), start, length, (mach_vm_address_t)words,
                               &copied) != KERN_SUCCESS || copied != length) {
        puts("entry_comparison=unavailable reason=read-failed");
        return;
    }
    uint8_t raw[CC_SHA256_DIGEST_LENGTH], normalized[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(words, (CC_LONG)length, raw);
    for (size_t i = 0; i < length / sizeof(*words); ++i)
        words[i] = comparableWord(words[i], i * sizeof(*words), length);
    CC_SHA256(words, (CC_LONG)length, normalized);
    char rawHex[65], normalizedHex[65];
    for (size_t i = 0; i < sizeof(raw); ++i) {
        snprintf(rawHex + i * 2, 3, "%02x", raw[i]);
        snprintf(normalizedHex + i * 2, 3, "%02x", normalized[i]);
    }
    // Baseline measured on macOS 27.3 (26C5035r), arm64.
    const char *referenceRaw = "4a6c8dbf457ee7b2123ca3eeb87a046f57e8416e01bd073e289d71fe3cbd0773";
    const char *referenceNormalized = "09a8322cef1e558192fca9970554f6bc1d28a11c031fcb49dded1fe1f5d48edf";
    const char *comparison = "different";
    if (length == 1160 && !strcmp(rawHex, referenceRaw)) comparison = "identical-bytes";
    else if (length == 1160 && !strcmp(normalizedHex, referenceNormalized))
        comparison = "pc-relative-fields-only";
    printf("entry_comparison=%s reference=26C5035r-arm64 bytes=%zu boundary=%s normalized_sha256=%s\n",
           comparison, length, boundary, normalizedHex);
    if (!strcmp(comparison, "pc-relative-fields-only"))
        puts("入口的差异仅见于所比较的地址字段；被调用接口的参数与数据格式仍待验证。");
    else if (!strcmp(comparison, "different"))
        puts("入口长度或保留的指令字段与参考系统不同；此结果无法判定底层接口能否共用。");
}
#else
static void printEntryComparison(void *symbol) {
    (void)symbol;
    puts("entry_comparison=unavailable reason=non-arm64");
}
#endif
