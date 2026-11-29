// Mach-O function starts describe individual functions; compact-unwind ranges
// may cover several adjacent functions. Pure bounded parser, no memory reads.
#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

static inline bool NativeCursorReadFunctionDelta(const uint8_t *bytes, size_t length,
                                                 size_t *offset, uint64_t *value) {
    uint64_t result = 0;
    for (unsigned shift = 0; shift < 64 && *offset < length; shift += 7) {
        uint8_t byte = bytes[(*offset)++];
        if (shift == 63 && (byte & 0xfe)) return false;
        result |= (uint64_t)(byte & 127) << shift;
        if (!(byte & 128)) { *value = result; return true; }
    }
    return false;
}

static inline bool NativeCursorFunctionStartsMatch(const uint8_t *bytes, size_t length,
                                                    uint64_t imageBase, uint64_t address,
                                                    size_t functionLength) {
    if (!bytes || !length || length > 4 * 1024 * 1024 || !functionLength ||
        address < imageBase || address > UINT64_MAX - functionLength) return false;
    size_t offset = 0;
    uint64_t current = imageBase;
    bool found = false;
    while (offset < length) {
        uint64_t delta = 0;
        if (!NativeCursorReadFunctionDelta(bytes, length, &offset, &delta) || !delta ||
            delta > UINT64_MAX - current) return false;
        current += delta;
        if (found) return current - address == functionLength;
        if (current == address) found = true;
        else if (current > address) return false;
    }
    return false; // No following start: the function's extent is unproven.
}
