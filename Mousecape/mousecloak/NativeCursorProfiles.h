// Exact-build profiles from captured arm64 SkyLight code, not version ranges.
// 25G241 registration/readback confirmed by target logs; 26B131 remains beta
// pending target-machine registration/readback (captured code verified).
#pragma once
#include <CommonCrypto/CommonDigest.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

// Digests of the three functions after normalizing ARM64 address relocations.
typedef struct {
    const char *entry, *connection, *ipc;
} NativeCursorLayout;

static const NativeCursorLayout images2LayoutA = {
    "d5216a0ffbe99724ee9610f7f691af670a9693392ffe62db26598dd05dfe45a4",
    "cc305fdf7ece5dbc3f3e52d8be1669420f0ee9acaed785c408249ab303cced4a",
    "fb66ab4df2529dbcf9cf1f003d1fa2211df6d5784e197da55db2cf280543a310"
};
static const NativeCursorLayout images2LayoutB = {
    "b7360ec9f3e4db7d41a13397aa9e9069c1954a9481413cfd088f2dadb90ca601",
    "35d591e7523372e34b1cba3d27101970d76fc68ec3380eed74d6ce0c02b26a85",
    "6f30f72e5f08bb9c9e2474d4303e6b8eb61549d81fcb0636c1f89e20e1210a41"
};

typedef struct {
    const char *build;
    size_t entryLength, connectionOffset, ipcOffset;
    uint32_t guardBranch;
    const char *entrySHA256;
    size_t connectionLength;
    const char *connectionSHA256;
    size_t ipcLength;
    const char *ipcSHA256;
    const NativeCursorLayout *layout;
} NativeCursorProfile;

static const NativeCursorProfile nativeCursorProfiles[] = {
    {"26C5035r", 1160, 0x120, 0x468, 0x540005a3,
     "4a6c8dbf457ee7b2123ca3eeb87a046f57e8416e01bd073e289d71fe3cbd0773",
     196, "208723f215a2bc675a11a6e4d3b9eb00ded32904bba38e00fb0fa39979922726",
     704, "ba838e342d1f642d6131bea050a856d5ec5e272752fb48fb61a17843cc1387c1", &images2LayoutA},
    {"25G241", 1136, 0x120, 0x450, 0x54000603,
     "d3d348d5f2e0f7c40af41f67f0e97fcf5080d71d6459a96d9ef30e7526423aa7",
     264, "959abfca491c08a449d1515ed9106a0d304e787ced6947fdf7451e5c4a6ea460",
     704, "f1073a34a53455605a4f3cc95ca8114b3b8d3ab72e7f189fdb436441cf0fcd9b", &images2LayoutB},
    {"26B131", 1160, 0x120, 0x468, 0x540005a3,
     "c8e576cdc8b0423d9698070ad113c4ac94fc56b63d5dcd0c25061e1412f4cdaa",
     196, "89e63c4f14b904ed8620e129baae9185d52dd1691075e1cf1c6605557f63da59",
     704, "ac9541256994a038a3d6ce8985302617f2aa837a6572d5a569c9e8d5db77f7a4", &images2LayoutA},
};

static inline const NativeCursorProfile *NativeCursorProfileForBuild(const char *build) {
    if (!build) return NULL;
    for (size_t i = 0; i < sizeof(nativeCursorProfiles)/sizeof(nativeCursorProfiles[0]); ++i)
        if (!strcmp(build, nativeCursorProfiles[i].build)) return &nativeCursorProfiles[i];
    return NULL;
}

static inline bool NativeCursorCodeMatches(const void *bytes, size_t length, const char *expected) {
    if (!bytes || !length || length > 2048 || !expected) return false;
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    char hex[CC_SHA256_DIGEST_LENGTH * 2 + 1];
    CC_SHA256(bytes, (CC_LONG)length, digest);
    for (size_t i = 0; i < sizeof digest; ++i) snprintf(hex + i*2, 3, "%02x", digest[i]);
    return !strcmp(hex, expected);
}

static inline bool NativeCursorLayoutDigestMatches(const uint8_t *bytes, size_t length,
                                                    const char *expected) {
    uint32_t words[512];
    if (!bytes || length == 0 || length > sizeof words || length % 4) return false;
    uint32_t previous = 0;
    for (size_t offset = 0; offset < length; offset += 4) {
        uint32_t word;
        memcpy(&word, bytes + offset, sizeof word);
        uint32_t normalized = word;
        if ((word & 0x7c000000) == 0x14000000) { // B or BL
            int32_t displacement = word & 0x03ffffff;
            if (displacement & 0x02000000) displacement -= 0x04000000;
            int64_t target = (int64_t)offset + 4LL * displacement;
            if (target < 0 || target >= (int64_t)length) normalized &= 0xfc000000;
        } else if ((word & 0x9f000000) == 0x90000000) { // ADRP
            normalized &= 0x9f00001f;
        } else if ((previous & 0x9f000000) == 0x90000000 &&
                   (previous & 31) == ((word >> 5) & 31) &&
                   ((word & 0xffc00000) == 0x91000000 || (word & 0x3b400000) == 0x39400000)) {
            // Page offset in ADD/LDR immediately consuming the ADRP result.
            normalized &= ~0x003ffc00u;
        }
        words[offset / 4] = normalized;
        previous = word;
    }
    return NativeCursorCodeMatches(words, length, expected);
}

static inline bool NativeCursorEntryLayoutMatches(const NativeCursorProfile *profile,
                                                   const uint8_t *bytes, size_t length) {
    if (!profile || !bytes || length != profile->entryLength || length < 0x1ec ||
        profile->connectionOffset + 4 > length || profile->ipcOffset + 4 > length) return false;
    uint32_t guards[3], connection, ipc;
    memcpy(guards, bytes + 0x1e0, sizeof guards);
    memcpy(&connection, bytes + profile->connectionOffset, 4);
    memcpy(&ipc, bytes + profile->ipcOffset, 4);
    return guards[0] == 0xd1006668 && guards[1] == 0xb100611f && guards[2] == profile->guardBranch &&
           (connection & 0xfc000000) == 0x94000000 && (ipc & 0xfc000000) == 0x94000000;
}
