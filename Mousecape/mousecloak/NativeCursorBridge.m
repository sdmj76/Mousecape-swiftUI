// Resolve the reviewed cursor registration layout in the currently loaded SkyLight.
// Calls the existing IPC routine; never modifies executable memory or system files.
#import "NativeCursorBridge.h"
#import "MCLogger.h"
#import <dlfcn.h>
#import <stdint.h>
#import <string.h>
#import <CommonCrypto/CommonDigest.h>
#import <mach/mach_vm.h>
#import <mach-o/loader.h>
#import <libunwind.h>
#import "NativeCursorProfiles.h"
#import "NativeCursorFunctionStarts.h"
#if defined(__arm64__)
typedef mach_port_t (*ConnectionPort)(int);
typedef CGError (*RegisterIPC)(mach_port_t,const char*,uint32_t,uint32_t,float,float,float,float,uint32_t,float,const int32_t*,uint32_t,const uint32_t*,uint32_t,int*);
static ConnectionPort connectionPort;
static RegisterIPC registerIPC;
static const char *fullFrameStatus;
static void *branchTarget(const uint8_t *site) {
    uint32_t word;
    memcpy(&word, site, sizeof word);
    if ((word & 0xfc000000) != 0x94000000) return NULL;
    int32_t displacement = word & 0x03ffffff;
    if (displacement & 0x02000000) displacement -= 0x04000000;
    return (void *)((uintptr_t)site + 4LL * displacement);
}

static BOOL copyCode(const void *address, size_t length, uint8_t buffer[2048]) {
    if (!address || !length || length > 2048) return NO;
    mach_vm_size_t copied = 0;
    return mach_vm_read_overwrite(mach_task_self(), (mach_vm_address_t)address, length,
                                 (mach_vm_address_t)buffer, &copied) == KERN_SUCCESS && copied == length;
}

static NSData *copyImageBytes(uint64_t address, size_t length) {
    if (!address || !length || length > 4 * 1024 * 1024 || address > UINT64_MAX - length) return nil;
    NSMutableData *data = [NSMutableData dataWithLength:length];
    mach_vm_size_t copied = 0;
    return mach_vm_read_overwrite(mach_task_self(), address, length,
        (mach_vm_address_t)data.mutableBytes, &copied) == KERN_SUCCESS && copied == length ? data : nil;
}

static NSData *copyFunctionStarts(void *imageBase, BOOL *absent) {
    *absent = NO;
    uint64_t base = (uintptr_t)imageBase;
    NSData *headerBytes = copyImageBytes(base, sizeof(struct mach_header_64));
    struct mach_header_64 header = {0};
    if (headerBytes) memcpy(&header, headerBytes.bytes, sizeof header);
    if (header.magic != MH_MAGIC_64 || !header.sizeofcmds ||
        header.sizeofcmds > NativeCursorMaxFunctionStarts) return nil;
    NSData *commands = copyImageBytes(base + sizeof header, header.sizeofcmds);
    if (!commands) return nil;
    NativeCursorFunctionStartsLocation location = {0};
    if (!NativeCursorFindFunctionStarts(headerBytes.bytes, headerBytes.length,
        commands.bytes, commands.length, base, &location)) {
        *absent = location.absent;
        return nil;
    }
    return copyImageBytes(location.address, location.length);
}

// Structural matching is independent of the OS build. Prefer individual Mach-O
// function starts; unwind ranges are only a fallback when that table is absent.
// A positive table extent is authoritative, even for an exact prefix.
// In particular, added instructions must not be mistaken for padding.
static BOOL reviewedExtent(const NativeCursorProfile *profile, NSData *starts, void *base,
                           void *address, size_t expected) {
    size_t extent = 0;
    if (!NativeCursorFunctionStartsLength(starts.bytes, starts.length, (uintptr_t)base,
            (uintptr_t)address, &extent) || extent < expected || extent - expected > 12) return NO;
    size_t extra = extent - expected;
    NSData *tail = extra ? copyImageBytes((uintptr_t)address + expected, extra) : nil;
    return NativeCursorExtentMatches(profile, (uintptr_t)address, expected, extent,
                                     tail.bytes, tail.length);
}

static BOOL verifiedBoundary(void *address, const char *name, size_t length, NSData *functionStarts,
                             const NativeCursorProfile *profile, BOOL legacy) {
    Dl_info symbol;
    if (!dladdr(address, &symbol) || symbol.dli_saddr != address || !symbol.dli_sname ||
        strcmp(symbol.dli_sname, name)) return NO;
    uintptr_t start = (uintptr_t)address;
    if (functionStarts) {
        if (legacy) return reviewedExtent(profile, functionStarts, symbol.dli_fbase, address, length);
        if (!NativeCursorFunctionStartsMatch(functionStarts.bytes, functionStarts.length,
            (uintptr_t)symbol.dli_fbase, start, length)) return NO;
    } else {
        unw_context_t context;
        unw_cursor_t cursor;
        unw_proc_info_t bounds;
        if (unw_getcontext(&context) || unw_init_local(&cursor, &context) ||
            unw_set_reg(&cursor, UNW_REG_IP, start + 4) || unw_get_proc_info(&cursor, &bounds) ||
            bounds.start_ip != start || bounds.end_ip != start + length) return NO;
    }
    return YES;
}

static const char *resolveNativeCursorRegistration(void *library) {
    BOOL foundEntry = NO;
    uint8_t entryCode[2048], portCode[2048], ipcCode[2048];
    for (size_t i = 0; i < sizeof nativeCursorProfiles / sizeof nativeCursorProfiles[0]; ++i) {
        const NativeCursorProfile *p = &nativeCursorProfiles[i];
        const char *entryName = p->entryName;
        uint8_t *entry = dlsym(library, entryName);
        if (!entry) continue;
        foundEntry = YES;
        Dl_info image;
        if (!dladdr(entry, &image)) continue;
        if (!copyCode(entry, p->entryLength, entryCode) ||
            !NativeCursorEntryLayoutMatches(p, entryCode, p->entryLength)) continue;
        BOOL absent = NO;
        NSData *functionStarts = copyFunctionStarts(image.dli_fbase, &absent);
        if (!functionStarts && !absent) continue;
        BOOL legacy = !strcmp(entryName, "SLSRegisterCursorWithImages");
        BOOL entryOK = verifiedBoundary(entry, entryName, p->entryLength, functionStarts, p, legacy);
        if (legacy && !entryOK) continue;
        BOOL structural = entryOK && NativeCursorLayoutDigestMatches(entryCode, p->entryLength, p->layout->entry);
        BOOL exact = NativeCursorCodeMatches(entryCode, p->entryLength, p->entrySHA256);
        if (!structural && !exact) continue;

        void *port = branchTarget(entry + p->connectionOffset);
        void *send = branchTarget(entry + p->ipcOffset);
        Dl_info portImage, sendImage;
        if (!dladdr(port, &portImage) || !dladdr(send, &sendImage) ||
            portImage.dli_fbase != image.dli_fbase || sendImage.dli_fbase != image.dli_fbase ||
            !copyCode(port, p->connectionLength, portCode) || !copyCode(send, p->ipcLength, ipcCode)) continue;

        BOOL targetsOK =
            verifiedBoundary(port, "CGSGetConnectionPortById", p->connectionLength, functionStarts, p, legacy) &&
            verifiedBoundary(send, "_CGSRegisterCursorImages", p->ipcLength, functionStarts, p, legacy);
        if (legacy && !targetsOK) continue;
        structural = structural && targetsOK &&
            NativeCursorLayoutDigestMatches(portCode, p->connectionLength, p->layout->connection) &&
            NativeCursorLayoutDigestMatches(ipcCode, p->ipcLength, p->layout->ipc);
        if (!structural && !(exact &&
            NativeCursorCodeMatches(portCode, p->connectionLength, p->connectionSHA256) &&
            NativeCursorCodeMatches(ipcCode, p->ipcLength, p->ipcSHA256))) continue;

        MCLoggerWrite("Full-frame probe | stage=resolve-ipc-targets match=%s family=%s reference=%s entry=%s boundaries=%s",
                      structural ? "structure" : "exact",
                      legacy ? "legacy-images" : "images2",
                      p->referenceBuild, entryName,
                      (legacy || structural) ? (functionStarts ? "function-starts" : "unwind") : "fingerprint");
        connectionPort = (ConnectionPort)port;
        registerIPC = (RegisterIPC)send;
        return "available";
    }
    return foundEntry ? "unsupported-layout" : "entry-symbol-missing";
}

#endif

const char *NativeCursorFullFrameStatus(void) {
#if defined(__arm64__)
    static NSObject *lock;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ lock = [NSObject new]; });
    @synchronized (lock) {
        if (registerIPC) return fullFrameStatus;
        MCLoggerWrite("Full-frame probe | stage=load-skylight status=begin");
        void *library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY | RTLD_LOCAL);
        fullFrameStatus = library ? resolveNativeCursorRegistration(library) : "skylight-load-failed";
        if (library && !registerIPC) dlclose(library);
        MCLoggerWrite("Full-frame probe | stage=complete status=%s", fullFrameStatus);
        return fullFrameStatus;
    }
#else
    return "unsupported-architecture";
#endif
}

BOOL NativeCursorSupportsFullFrames(void) {
    return strcmp(NativeCursorFullFrameStatus(), "available") == 0;
}

BOOL NativeCursorFunctionLength(const void *function, size_t *length) {
    BOOL absent = NO;
    return NativeCursorFunctionBounds(function, length, &absent);
}

BOOL NativeCursorFunctionBounds(const void *function, size_t *length, BOOL *tableAbsent) {
    if (!tableAbsent) return NO;
    *tableAbsent = NO;
#if defined(__arm64__)
    if (!function || !length) return NO;
    Dl_info image = {0};
    if (!dladdr(function, &image) || !image.dli_fbase) return NO;
    NSData *functionStarts = copyFunctionStarts(image.dli_fbase, tableAbsent);
    if (!functionStarts) return NO;
    return NativeCursorFunctionStartsLength(functionStarts.bytes, functionStarts.length,
        (uintptr_t)image.dli_fbase, (uintptr_t)function, length);
#else
    (void)function;
    (void)length;
    return NO;
#endif
}

CGError NativeRegisterCursor(int cid, const char *name, bool global, bool instantly, CGSize size,
                             CGPoint hotspot, NSUInteger frames, double duration, NSArray *images, int *seed) {
#if !defined(__arm64__)
    return kCGErrorNotImplemented;
#else
    const char *cursor = name ?: "(null)";
    if (!name || strlen(name) >= 128 || !seed || frames < 1 || frames > 512 || images.count < 1 || images.count > 64 ||
        !isfinite(size.width) || !isfinite(size.height) || !isfinite(hotspot.x) || !isfinite(hotspot.y) ||
        size.width <= 0 || size.height <= 0 || hotspot.x < 0 || hotspot.y < 0 || hotspot.x >= size.width ||
        hotspot.y >= size.height || !isfinite(duration) || duration < 0) {
        MCLoggerWrite("Native registration | cursor=%s stage=validate-metadata status=rejected frames=%lu duration=%.9f reps=%lu size=%.2fx%.2f hotspot=%.2f,%.2f",
                      cursor, (unsigned long)frames, duration, (unsigned long)images.count,
                      size.width, size.height, hotspot.x, hotspot.y);
        return kCGErrorIllegalArgument;
    }
    if (!NativeCursorSupportsFullFrames()) {
        MCLoggerWrite("Native registration | cursor=%s stage=compatibility status=rejected reason=%s",
                      cursor, NativeCursorFullFrameStatus());
        return kCGErrorNotImplemented;
    }

    int32_t descriptors[64 * 4] = {0};
    size_t totalPixels = 0;
    for (NSUInteger i = 0; i < images.count; i++) {
        CGImageRef image = (__bridge CGImageRef)images[i];
        size_t width = CGImageGetWidth(image);
        size_t height = CGImageGetHeight(image);
        if (!width || !height || height % frames || width > 512 || height / frames > 512 || totalPixels + width * height > (1u << 26)) {
            MCLoggerWrite("Native registration | cursor=%s stage=validate-sprite-sheet status=rejected rep=%lu pixels=%zux%zu frames=%lu",
                          cursor, (unsigned long)i, width, height, (unsigned long)frames);
            return kCGErrorIllegalArgument;
        }
        descriptors[i * 4] = (int32_t)width;
        descriptors[i * 4 + 1] = (int32_t)height;
        descriptors[i * 4 + 2] = (int32_t)totalPixels;
        descriptors[i * 4 + 3] = (int32_t)(width * height);
        totalPixels += width * height;
    }

    MCLoggerWrite("Native registration | cursor=%s stage=prepare-pixels status=begin bytes=%zu", cursor, totalPixels * sizeof(uint32_t));
    uint32_t *pixels = calloc(totalPixels, sizeof(*pixels));
    if (!pixels) {
        MCLoggerWrite("Native registration | cursor=%s stage=prepare-pixels status=failed reason=allocation", cursor);
        return kCGErrorCannotComplete;
    }
    CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
    for (NSUInteger i = 0; i < images.count; i++) {
        int32_t *descriptor = descriptors + i * 4;
        CGContextRef context = CGBitmapContextCreate(pixels + descriptor[2], descriptor[0], descriptor[1], 8,
            descriptor[0] * sizeof(*pixels), colorSpace, kCGBitmapByteOrder32Little | (CGBitmapInfo)kCGImageAlphaPremultipliedFirst);
        if (!context) {
            MCLoggerWrite("Native registration | cursor=%s stage=prepare-pixels status=failed reason=bitmap-context rep=%lu",
                          cursor, (unsigned long)i);
            CGColorSpaceRelease(colorSpace);
            free(pixels);
            return kCGErrorCannotComplete;
        }
        CGContextSetBlendMode(context, kCGBlendModeCopy);
        CGContextDrawImage(context, CGRectMake(0, 0, descriptor[0], descriptor[1]), (__bridge CGImageRef)images[i]);
        CGContextRelease(context);
    }
    CGColorSpaceRelease(colorSpace);

    char paddedName[128] = {0};
    strlcpy(paddedName, name, sizeof paddedName);
    *seed = 0;
    MCLoggerWrite("Native registration | cursor=%s stage=resolve-connection status=begin", cursor);
    mach_port_t port = connectionPort(cid);
    if (!port) {
        MCLoggerWrite("Native registration | cursor=%s stage=resolve-connection status=failed reason=no-port", cursor);
        free(pixels);
        return kCGErrorInvalidConnection;
    }
    MCLoggerWrite("Native registration | cursor=%s stage=send-ipc status=begin frames=%lu", cursor, (unsigned long)frames);
    CGError result = registerIPC(port, paddedName, global, instantly, size.width, size.height, hotspot.x, hotspot.y,
                                (uint32_t)frames, (float)duration, descriptors, (uint32_t)images.count * 4, pixels, (uint32_t)totalPixels, seed);
    MCLoggerWrite("Native registration | cursor=%s stage=send-ipc status=returned CGError=%d", cursor, result);
    free(pixels);
    return result;
#endif
}
