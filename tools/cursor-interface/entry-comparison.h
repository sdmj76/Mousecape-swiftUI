// Diagnostic comparison of the named SkyLight entry only. Its result never
// enables registration. A matching caller cannot establish a callee's ABI.
#pragma once
#import "NativeCursorBridge.h"
#include <stdio.h>

#if defined(__arm64__)
#include "NativeCursorProfiles.h"
#include <libunwind.h>
#include <dlfcn.h>
#include <mach/mach.h>
#include <mach/mach_vm.h>
#include <stdint.h>
#include <string.h>

// LC_FUNCTION_STARTS gives individual function extents even where macOS 14/15
// compact-unwind ranges cover several adjacent functions. Unwind metadata is
// only consulted when the table is unavailable.
static void printEntryComparison(void *symbol, const char *entryName) {
    if (!symbol) {
        puts("entry_comparison=unavailable reason=missing-symbol");
        return;
    }
    Dl_info info;
    if (!dladdr(symbol, &info) || info.dli_saddr != symbol || !info.dli_sname || strcmp(info.dli_sname, entryName)) {
        puts("entry_comparison=unavailable reason=symbol-mismatch");
        return;
    }
    uintptr_t start = (uintptr_t)symbol;
    size_t length = 0;
    const char *boundary = "function-starts";
    BOOL absent = NO;
    if (!NativeCursorFunctionBounds(symbol, &length, &absent)) {
        if (!absent) {
            puts("entry_comparison=unavailable reason=invalid-function-starts");
            return;
        }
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
    bool exact = false;
    const NativeCursorProfile *profile = NativeCursorCompareEntry(entryName, start,
        (const uint8_t *)words, length, !strcmp(boundary, "function-starts"), &exact);
    printf("entry_comparison=%s reference=%s bytes=%zu boundary=%s padding=%zu\n",
           !profile ? "different" : exact ? "identical-body" : "matching-layout",
           profile ? profile->referenceBuild : "none", length, boundary,
           profile ? length - profile->entryLength : 0);
    puts("入口比较仅供诊断。请以完整桥接校验和注册回读为准。");
}
#else
static void printEntryComparison(void *symbol, const char *entryName) {
    (void)symbol;
    (void)entryName;
    puts("entry_comparison=unavailable reason=non-arm64");
}
#endif
