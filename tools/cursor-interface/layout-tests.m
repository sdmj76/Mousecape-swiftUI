// Self-contained offline tests. Uses synthetic instructions, not captured OS code.
// Never loads SkyLight or registers a cursor.
#import <Foundation/Foundation.h>
#include "NativeCursorProfiles.h"

static void require(BOOL condition, const char *message) {
    if (!condition) { fprintf(stderr, "FAIL: %s\n", message); exit(1); }
}

static void digest(const void *bytes, size_t length, char hex[65]) {
    unsigned char hash[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(bytes, (CC_LONG)length, hash);
    for (size_t i = 0; i < sizeof hash; ++i) snprintf(hex + i * 2, 3, "%02x", hash[i]);
}

int main(void) { @autoreleasepool {
    // ADRP + ADD, external BL, internal B, RET.
    uint32_t source[] = {0x90000000, 0x91000000, 0x94000040, 0x14000001, 0xd65f03c0};
    uint32_t normalized[] = {0x90000000, 0x91000000, 0x94000000, 0x14000001, 0xd65f03c0};
    char expected[65];
    digest(normalized, sizeof normalized, expected);
    require(NativeCursorLayoutDigestMatches((uint8_t *)source, sizeof source, expected), "reference normalization");

    uint32_t relocated[5];
    memcpy(relocated, source, sizeof source);
    relocated[0] ^= 1u << 5; // ADRP page address.
    relocated[1] |= 7u << 10; // Consuming ADD page offset.
    relocated[2] = 0x94000080; // External call address.
    require(NativeCursorLayoutDigestMatches((uint8_t *)relocated, sizeof relocated, expected), "address relocation");
    relocated[3] = 0x14000000;
    require(!NativeCursorLayoutDigestMatches((uint8_t *)relocated, sizeof relocated, expected), "internal branch change rejected");
    memcpy(relocated, source, sizeof source);
    relocated[2] = 0x14000040;
    require(!NativeCursorLayoutDigestMatches((uint8_t *)relocated, sizeof relocated, expected), "call opcode change rejected");
    memcpy(relocated, source, sizeof source);
    relocated[1] ^= 1u << 5;
    require(!NativeCursorLayoutDigestMatches((uint8_t *)relocated, sizeof relocated, expected), "register change rejected");
    require(!NativeCursorLayoutDigestMatches(NULL, sizeof source, expected), "null input rejected");
    require(!NativeCursorLayoutDigestMatches((uint8_t *)source, 0, expected), "empty input rejected");
    require(!NativeCursorLayoutDigestMatches((uint8_t *)source, sizeof source - 1, expected), "unaligned input rejected");
    require(!NativeCursorLayoutDigestMatches((uint8_t *)source, 2052, expected), "oversized input rejected");
    require(!NativeCursorLayoutDigestMatches((uint8_t *)source, sizeof source - 4, expected), "truncation rejected");

    for (size_t i = 0; i < sizeof nativeCursorProfiles / sizeof nativeCursorProfiles[0]; ++i) {
        const NativeCursorProfile *profile = &nativeCursorProfiles[i];
        const bool legacy = !strcmp(profile->entryName, "SLSRegisterCursorWithImages");
        uint32_t pad[] = {0xd503201f, 0xd503201f, 0xd503201f, 0xd503201f};
        const uint8_t *tail = (const uint8_t *)pad;
        size_t n = profile->entryLength;
        uint64_t end = 0x10000;
        require(NativeCursorExtentMatches(profile, end-n, n, n, NULL, 0), "exact span");
        for (size_t extra = 4; extra <= 12; extra += 4) {
            require(NativeCursorExtentMatches(profile, end-n-extra, n, n+extra, tail, extra) == legacy,
                    "only legacy layouts accept up to three alignment NOPs");
        }
        require(!NativeCursorExtentMatches(profile, end-n, n, n+4, tail, 4), "misaligned next symbol");
        require(!NativeCursorExtentMatches(profile, end-n-16, n, n+16, tail, 16), "excess padding");
        require(!NativeCursorExtentMatches(profile, end-n-8, n, n+8, tail, 4), "partial tail read");
        require(!NativeCursorExtentMatches(profile, end-n-4, n, n+4, NULL, 4), "missing tail bytes");
        require(!NativeCursorExtentMatches(profile, end-n, n, n-4, NULL, 0), "short extent");
        require(!NativeCursorExtentMatches(profile, UINT64_MAX-3, n, n+4, tail, 4), "overflow");
        pad[1] = 0xd65f03c0;
        require(!NativeCursorExtentMatches(profile, end-n-12, n, n+12, tail, 12), "code in padding");
        NSMutableData *data = [NSMutableData dataWithLength:profile->entryLength];
        uint32_t *words = data.mutableBytes;
        words[profile->guardOffset / 4] = profile->guardSubtract;
        words[profile->guardOffset / 4 + 1] = 0xb100611f;
        words[profile->guardOffset / 4 + 2] = profile->guardBranch;
        words[profile->connectionOffset / 4] = 0x94000000;
        words[profile->ipcOffset / 4] = 0x94000000;
        require(NativeCursorEntryLayoutMatches(profile, data.bytes, data.length), "synthetic guard layout");
        require(!NativeCursorEntryLayoutMatches(profile, data.bytes, data.length - 4), "entry truncation rejected");
        words[profile->guardOffset / 4 + 2] ^= 1;
        require(!NativeCursorEntryLayoutMatches(profile, data.bytes, data.length), "guard change rejected");
        words[profile->guardOffset / 4 + 2] ^= 1;
        words[profile->ipcOffset / 4] = 0xd503201f;
        require(!NativeCursorEntryLayoutMatches(profile, data.bytes, data.length), "missing IPC call rejected");
    }
    require(!NativeCursorReferenceProfileForBuild(NULL), "missing build rejected");
    require(!NativeCursorReferenceProfileForBuild("unknown"), "unknown build rejected");
    puts("PASS: synthetic layout normalization, relocation, tampering and guard validation");
    return 0;
}}
