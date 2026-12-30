// Mach-O function starts describe individual functions; compact-unwind ranges
// may cover several adjacent functions (observed on macOS 15). The table matcher
// is a pure bounded parser; the image helper only inspects caller-supplied bytes
// and never reads process memory.
#pragma once
#include <mach-o/loader.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>

#define NativeCursorMaxFunctionStarts (4 * 1024 * 1024)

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

// Extent of the function that starts exactly at `address`, derived from the next
// function start. Failures stay closed: no following start means unproven.
static inline bool NativeCursorFunctionStartsLength(const uint8_t *bytes, size_t length,
                                                    uint64_t imageBase, uint64_t address,
                                                    size_t *functionLength) {
    if (!bytes || !length || length > NativeCursorMaxFunctionStarts || !functionLength ||
        address < imageBase) return false;
    size_t offset = 0;
    uint64_t current = imageBase;
    bool found = false;
    while (offset < length) {
        uint64_t delta = 0;
        if (!NativeCursorReadFunctionDelta(bytes, length, &offset, &delta) || !delta ||
            delta > UINT64_MAX - current) return false;
        current += delta;
        if (found) {
            *functionLength = (size_t)(current - address);
            return true;
        }
        if (current == address) found = true;
        else if (current > address) return false;
    }
    return false;
}

static inline bool NativeCursorFunctionStartsMatch(const uint8_t *bytes, size_t length,
                                                   uint64_t imageBase, uint64_t address,
                                                   size_t functionLength) {
    if (!functionLength) return false;
    size_t extent = 0;
    return NativeCursorFunctionStartsLength(bytes, length, imageBase, address, &extent) &&
           extent == functionLength;
}

typedef struct {
    uint64_t address;
    size_t length;
    bool absent; // True only after a complete, well-formed scan without LC_FUNCTION_STARTS.
} NativeCursorFunctionStartsLocation;

// Locate LC_FUNCTION_STARTS in an already-read image header and load commands.
// The returned address is absolute for the supplied image base.
static inline bool NativeCursorFindFunctionStarts(const uint8_t *headerBytes, size_t headerLength,
                                                  const uint8_t *commandBytes, size_t commandLength,
                                                  uint64_t imageBase,
                                                  NativeCursorFunctionStartsLocation *location) {
    if (location) *location = (NativeCursorFunctionStartsLocation){0};
    if (!headerBytes || headerLength < sizeof(struct mach_header_64) ||
        !commandBytes || !location) return false;
    struct mach_header_64 header;
    memcpy(&header, headerBytes, sizeof header);
    if (header.magic != MH_MAGIC_64 || header.ncmds > 65536 ||
        header.sizeofcmds > NativeCursorMaxFunctionStarts ||
        header.sizeofcmds > commandLength) return false;
    uint64_t textVM = 0, linkVM = 0, linkSize = 0, linkOffset = 0;
    uint64_t startsOffset = 0, startsSize = 0;
    bool hasText = false, hasLink = false, hasStarts = false;
    size_t offset = 0;
    for (uint32_t i = 0; i < header.ncmds; ++i) {
        if (offset > header.sizeofcmds ||
            header.sizeofcmds - offset < sizeof(struct load_command)) return false;
        const struct load_command *command = (const void *)(commandBytes + offset);
        if (command->cmdsize < sizeof(*command) ||
            command->cmdsize > header.sizeofcmds - offset) return false;
        if (command->cmdsize % 8) return false;
        if (command->cmd == LC_SEGMENT_64) {
            if (command->cmdsize < sizeof(struct segment_command_64)) return false;
            const struct segment_command_64 *segment = (const void *)command;
            if (!strncmp(segment->segname, "__TEXT", 16)) {
                textVM = segment->vmaddr;
                hasText = true;
            }
            if (!strncmp(segment->segname, "__LINKEDIT", 16)) {
                linkVM = segment->vmaddr;
                linkSize = segment->vmsize;
                linkOffset = segment->fileoff;
                hasLink = true;
            }
        } else if (command->cmd == LC_FUNCTION_STARTS) {
            if (hasStarts || command->cmdsize != sizeof(struct linkedit_data_command)) return false;
            hasStarts = true;
            const struct linkedit_data_command *data = (const void *)command;
            startsOffset = data->dataoff;
            startsSize = data->datasize;
        }
        offset += command->cmdsize;
    }
    if (offset != header.sizeofcmds || !hasText || !hasLink || imageBase < textVM) return false;
    if (!hasStarts) {
        location->absent = true;
        return false;
    }
    if (!startsSize || startsSize > NativeCursorMaxFunctionStarts || startsOffset < linkOffset) return false;
    uint64_t relative = startsOffset - linkOffset;
    if (relative > linkSize || startsSize > linkSize - relative) return false;
    uint64_t slide = imageBase - textVM;
    if (linkVM > UINT64_MAX - slide) return false;
    uint64_t linkBase = linkVM + slide;
    if (relative > UINT64_MAX - linkBase) return false;
    location->address = linkBase + relative;
    location->length = (size_t)startsSize;
    return true;
}
