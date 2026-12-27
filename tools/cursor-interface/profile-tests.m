// Offline regression using captured instruction bytes; never calls private APIs.
// Usage: profile-tests FIXTURE_DIRECTORY containing BUILD-{entry,port,ipc}.bin
#import <Foundation/Foundation.h>
#include "NativeCursorProfiles.h"

static void require(BOOL condition, NSString *message) {
    if (!condition) { fprintf(stderr, "FAIL: %s\n", message.UTF8String); exit(1); }
}
static uint64_t target(uint64_t pc, const uint8_t *bytes) {
    uint32_t word; memcpy(&word, bytes, 4);
    int64_t delta = word & 0x03ffffff;
    if (delta & (1 << 25)) delta -= 1 << 26;
    return pc + delta * 4;
}
int main(int argc, const char **argv) { @autoreleasepool {
    if (argc != 2) return 2;
    require(!NativeCursorReferenceProfileForBuild("25G242"), @"unlisted build has no reference fixture");
    require(!NativeCursorReferenceProfileForBuild("26B132"), @"adjacent build has no reference fixture");
    require(!NativeCursorReferenceProfileForBuild(NULL), @"missing reference name rejected");
    for (NSString *build in @[@"26C5035r", @"25G241", @"26B131", @"24H241", @"23J520"]) {
        const NativeCursorProfile *p = NativeCursorReferenceProfileForBuild(build.UTF8String);
        require(p != NULL, @"known profile missing");
        NSArray *tags = @[@"entry", @"port", @"ipc"];
        size_t lengths[] = {p->entryLength, p->connectionLength, p->ipcLength};
        const char *hashes[] = {p->entrySHA256, p->connectionSHA256, p->ipcSHA256};
        const char *layouts[] = {p->layout->entry, p->layout->connection, p->layout->ipc};
        for (NSUInteger i = 0; i < tags.count; ++i) {
            NSString *path = [@(argv[1]) stringByAppendingPathComponent:[NSString stringWithFormat:@"%@-%@.bin", build, tags[i]]];
            NSMutableData *data = [[NSData dataWithContentsOfFile:path] mutableCopy];
            require(data.length == lengths[i], path);
            require(NativeCursorCodeMatches(data.bytes, data.length, hashes[i]), @"captured function fingerprint mismatch");
            require(!NativeCursorCodeMatches(data.bytes, data.length-4, hashes[i]), @"truncated code accepted");
            require(NativeCursorLayoutDigestMatches(data.bytes, data.length, layouts[i]), @"captured structure mismatch");
            require(!NativeCursorLayoutDigestMatches(data.bytes, data.length - 4, layouts[i]), @"truncated structure accepted");

            // Relocate an ADRP to a new page as a shared-cache rebuild would.
            NSMutableData *relocated = [data mutableCopy];
            uint32_t *words = relocated.mutableBytes;
            for (NSUInteger j = 0; j < relocated.length / 4; j++) {
                if ((words[j] & 0x9f000000) == 0x90000000) {
                    words[j] ^= 1u << 5;
                    break;
                }
            }
            require(!NativeCursorCodeMatches(words, relocated.length, hashes[i]), @"relocation fixture unchanged");
            require(NativeCursorLayoutDigestMatches(relocated.bytes, relocated.length, layouts[i]), @"address-only change rejected");
            if (!strcmp(p->entryName, "SLSRegisterCursorWithImages")) {
                // Simulate a different image layout for every legacy function.
                uint32_t pad[] = {0xd503201f, 0xd503201f};
                size_t n = data.length;
                uint64_t start = 0x10000 - n - sizeof pad;
                [relocated appendBytes:pad length:sizeof pad];
                const uint8_t *body = relocated.bytes;
                require(NativeCursorExtentMatches(p, start, n, relocated.length, body+n, sizeof pad) &&
                        NativeCursorLayoutDigestMatches(body, n, layouts[i]), @"relocated legacy body with padding");
                if (i == 0) {
                    bool exact = false;
                    require(NativeCursorCompareEntry(p->entryName, start, data.bytes, n, true, &exact) == p && exact,
                            @"wrong exact legacy reference");
                    require(NativeCursorCompareEntry(p->entryName, start, body, relocated.length, true, &exact) == p && !exact,
                            @"relocated legacy entry should resolve without build metadata");
                    require(!NativeCursorCompareEntry(p->entryName, start, body, relocated.length, false, &exact),
                            @"unwind metadata cannot justify ignoring trailing bytes");
                    require(!NativeCursorCompareEntry("SLSRegisterCursorWithImages2", start, body, relocated.length, true, &exact),
                            @"wrong entry family");
                    ((uint8_t *)relocated.mutableBytes)[n] ^= 1;
                    require(!NativeCursorCompareEntry(p->entryName, start, relocated.bytes, relocated.length, true, &exact),
                            @"accepted changed tail");
                }
            }
            if (i == 0) {
                require(NativeCursorEntryLayoutMatches(p, data.bytes, data.length), @"captured layout mismatch");
                require(!NativeCursorEntryLayoutMatches(p, data.bytes, data.length-4), @"truncated layout accepted");
                if ([build isEqualToString:@"23J520"]) {
                    const uint8_t *bytes = data.bytes;
                    require(!strcmp(p->entryName, "SLSRegisterCursorWithImages"), @"wrong Sonoma entry");
                    require(target(0x276fc8 + p->connectionOffset, bytes+p->connectionOffset) == 0x4ab8, @"wrong Sonoma connection target");
                    require(target(0x276fc8 + p->ipcOffset, bytes+p->ipcOffset) == 0xec34, @"wrong Sonoma IPC target");
                    const NativeCursorProfile *sequoia = NativeCursorReferenceProfileForBuild("24H241");
                    require(sequoia != NULL, @"missing Sequoia reference");
                    NativeCursorProfile stale = *p; stale.guardOffset = sequoia->guardOffset;
                    require(!NativeCursorEntryLayoutMatches(&stale, bytes, data.length), @"Sequoia guard accepted on Sonoma");
                    stale = *p; stale.ipcOffset = sequoia->ipcOffset;
                    require(!NativeCursorEntryLayoutMatches(&stale, bytes, data.length), @"Sequoia IPC site accepted on Sonoma");
                } else if ([build isEqualToString:@"24H241"]) {
                    const uint8_t *bytes = data.bytes;
                    require(!strcmp(p->entryName, "SLSRegisterCursorWithImages"), @"legacy entry name missing");
                    require(target(0x18d041e64 + p->connectionOffset, bytes+p->connectionOffset) == 0x18cd725ac, @"wrong macOS 15 connection target");
                    require(target(0x18d041e64 + p->ipcOffset, bytes+p->ipcOffset) == 0x18cd7c6cc, @"wrong macOS 15 IPC target");
                    NativeCursorProfile stale = *p; stale.guardOffset = 0x1e0;
                    require(!NativeCursorEntryLayoutMatches(&stale, bytes, data.length), @"Images2 guard accepted on legacy entry");
                } else if ([build isEqualToString:@"25G241"]) {
                    const uint8_t *bytes = data.bytes;
                    require(target(0x18c5f60c0 + p->connectionOffset, bytes+p->connectionOffset) == 0x18c479b04, @"wrong target connection function");
                    require(target(0x18c5f60c0 + p->ipcOffset, bytes+p->ipcOffset) == 0x18c483e70, @"wrong target IPC function");
                    NativeCursorProfile stale = *p; stale.ipcOffset = 0x468;
                    require(!NativeCursorEntryLayoutMatches(&stale, bytes, data.length), @"old-build IPC offset accepted on 25G241");
                } else if ([build isEqualToString:@"26B131"]) {
                    const uint8_t *bytes = data.bytes;
                    require(target(0x19b9ab058 + p->connectionOffset, bytes+p->connectionOffset) == 0x19b84f4b0, @"wrong 26B131 connection target");
                    require(target(0x19b9ab058 + p->ipcOffset, bytes+p->ipcOffset) == 0x19b859254, @"wrong 26B131 IPC target");
                    NativeCursorProfile stale = *p; stale.ipcOffset = 0x450;
                    require(!NativeCursorEntryLayoutMatches(&stale, bytes, data.length), @"25G241 IPC offset accepted on 26B131");
                    require(!NativeCursorCodeMatches(bytes, data.length, NativeCursorReferenceProfileForBuild("26C5035r")->entrySHA256), @"same-length different-build entry accepted");
                }
            }
            ((uint8_t *)data.mutableBytes)[0] ^= 1;
            require(!NativeCursorCodeMatches(data.bytes, data.length, hashes[i]), @"modified function accepted");
            require(!NativeCursorLayoutDigestMatches(data.bytes, data.length, layouts[i]), @"modified function structure accepted");
        }
        printf("PASS: %s captured entry/connection/IPC, truncation and tampering rejection\n", build.UTF8String);
    }
    puts("PASS: reference-fixture lookup and stale IPC offset rejection"); return 0;
}}
