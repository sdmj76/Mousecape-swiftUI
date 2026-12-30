#import "CursorIPCReport.h"

#if defined(__arm64__)
#import "../NativeCursorProfiles.h"
#import "../NativeCursorFunctionStarts.h"
#include <libunwind.h>
#import <CommonCrypto/CommonDigest.h>
#include <dlfcn.h>
#include <mach/mach.h>
#include <mach/mach_vm.h>
#include <mach-o/loader.h>
#include <sys/sysctl.h>
#include <stdint.h>
#include <string.h>

// Read only our own process. No private function is ever invoked.
static NSData *readMemory(uint64_t address, size_t length) {
    if (!address || !length || length > 16*1024*1024) return nil;
    NSMutableData *data = [NSMutableData dataWithLength:length];
    mach_vm_size_t actual = 0;
    kern_return_t kr = mach_vm_read_overwrite(mach_task_self(), address, length,
        (mach_vm_address_t)data.mutableBytes, &actual);
    return kr == KERN_SUCCESS && actual == length ? data : nil;
}
// This check describes a candidate call layout only. Use the same trailing
// alignment rule as the bridge without loading or invoking a registration API.
static BOOL spanMatches(NSDictionary *function, const NativeCursorProfile *p, size_t expected) {
    NSString *address = function[@"address"];
    size_t extent = [function[@"byteCount"] unsignedIntegerValue];
    if (!address || extent < expected || extent - expected > 12) return NO;
    if ([function[@"boundary"] isEqual:@"unwind"]) return extent == expected;
    uint64_t start = strtoull(address.UTF8String, NULL, 0);
    if (!start || start > UINT64_MAX - extent) return NO;
    NSData *tail = extent > expected ? readMemory(start + expected, extent - expected) : nil;
    return NativeCursorExtentMatches(p, start, expected, extent, tail.bytes, tail.length);
}

static NSString *hex(uint64_t n) { return [NSString stringWithFormat:@"0x%llx", (unsigned long long)n]; }
static NSString *sysString(const char *key) {
    char b[512] = {0}; size_t n = sizeof(b);
    return sysctlbyname(key, b, &n, NULL, 0) == 0 ? @(b) : @"unknown";
}
static NSString *digest(NSData *data) {
    unsigned char bytes[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes, (CC_LONG)data.length, bytes);
    NSMutableString *s = [NSMutableString new];
    for (int i=0; i<CC_SHA256_DIGEST_LENGTH; i++) [s appendFormat:@"%02x", bytes[i]];
    return s;
}
static NSDictionary *symbol(uint64_t address) {
    Dl_info info = {0};
    if (!dladdr((void *)(uintptr_t)address, &info)) return @{ @"address":hex(address) };
    return @{ @"address":hex(address), @"image":info.dli_fname ? @(info.dli_fname) : @"",
        @"imageOffset":hex(address-(uintptr_t)info.dli_fbase),
        @"nearestSymbol":info.dli_sname ? @(info.dli_sname) : @"",
        @"symbolDelta":info.dli_saddr ? hex(address-(uintptr_t)info.dli_saddr) : @"unknown" };
}
static int64_t signExtend(uint64_t value, unsigned bits) {
    return (int64_t)(value << (64-bits)) >> (64-bits);
}
static uint64_t branch(uint64_t pc, uint32_t w) {
    return pc + signExtend(w & 0x03ffffff, 26)*4;
}
typedef void *(*CreateDisasm)(const char *,void *,int,void *,void *);
typedef size_t (*DisasmInstruction)(void *,uint8_t *,uint64_t,uint64_t,char *,size_t);
typedef void (*DisposeDisasm)(void *);

// Recognize common dyld shared-cache branch islands, without executing them.
static NSDictionary *stubInfo(uint64_t address, void *dc, DisasmInstruction dis) {
    NSData *data=readMemory(address,16); if(!data)return @{};
    uint32_t w[4];memcpy(w,data.bytes,sizeof w);
    NSMutableArray *lines=[NSMutableArray new];
    for(int i=0;i<4;i++){char s[256]={0};if(dc)dis(dc,(uint8_t *)data.bytes+4*i,4,address+4*i,s,sizeof s);
        [lines addObject:[NSString stringWithFormat:@"%@ %08x %s",hex(address+4*i),w[i],s]];}
    NSMutableDictionary *result=[@{@"stubWindow":lines} mutableCopy];
    uint64_t target=0;
    if((w[0]&0xfc000000)==0x14000000)target=branch(address,w[0]);
    else if((w[0]&0x9f000000)==0x90000000) {
        unsigned reg=w[0]&31;
        uint64_t imm=((uint64_t)((w[0]>>5)&0x7ffff)<<2)|((w[0]>>29)&3);
        uint64_t page=(address&~0xfffULL)+signExtend(imm,21)*4096;
        unsigned destination=w[1]&31; uint64_t value=0; BOOL recognized=NO;
        if((w[1]&0xffc00000)==0x91000000 && ((w[1]>>5)&31)==reg) {
            value=page+((w[1]>>10)&4095);recognized=YES;
        } else if((w[1]&0xffc00000)==0xf9400000 && ((w[1]>>5)&31)==reg) {
            NSData *pointer=readMemory(page+(((w[1]>>10)&4095)*8),8);
            if(pointer){memcpy(&value,pointer.bytes,8);recognized=YES;}
        }
        if(recognized && (w[2]&0xfffffc1f)==0xd61f0000 && ((w[2]>>5)&31)==destination)target=value;
    }
    if(target && target!=address){result[@"resolvedTarget"]=symbol(target);result[@"resolution"]=@"recognized B or ADRP+(ADD/LDR)+BR stub";}
    return result;
}

static int capture(NSString *out, void *sky, void *cg) {
    NSError *error = nil;
    if (![[NSFileManager defaultManager] createDirectoryAtPath:out withIntermediateDirectories:YES attributes:nil error:&error]) {
        fprintf(stderr,"%s\n",error.description.UTF8String); return 2;
    }
    NSArray *names = @[@"CGSRegisterCursorWithImages",@"SLSRegisterCursorWithImages2",
        @"SLSRegisterCursorWithImages",@"SLSRegisterCursorWithData2",@"SLSRegisterCursorWithData"];
    NSMutableArray *entries=[NSMutableArray new], *queue=[NSMutableArray new], *missing=[NSMutableArray new];
    uint64_t skyBase=0; NSString *anchorSymbol=nil;
    for (NSString *name in names) {
        void *p = dlsym(sky,name.UTF8String); if (!p && cg) p=dlsym(cg,name.UTF8String);
        if (!p) { [missing addObject:name]; continue; }
        NSMutableDictionary *s=[symbol((uintptr_t)p) mutableCopy]; s[@"requestedSymbol"]=name; [entries addObject:s];
        [queue addObject:@{@"address":@((uintptr_t)p),@"depth":@0}];
        if (!skyBase) {
            Dl_info di;
            if (dladdr(p,&di) && di.dli_fname &&
                [[@(di.dli_fname) lastPathComponent] isEqual:@"SkyLight"]) {
                skyBase=(uintptr_t)di.dli_fbase; anchorSymbol=name;
            }
        }
    }
    if (!skyBase) { fprintf(stderr,"No cursor entry could anchor SkyLight.\n"); return 3; }
    NSData *headerData=readMemory(skyBase,sizeof(struct mach_header_64));
    if (!headerData) return 3;
    struct mach_header_64 h; memcpy(&h,headerData.bytes,sizeof h);
    if (h.magic!=MH_MAGIC_64 || h.sizeofcmds>4*1024*1024) return 3;
    NSData *commands=readMemory(skyBase+sizeof h,h.sizeofcmds); if(!commands) return 3;
    NativeCursorFunctionStartsLocation location;
    BOOL hasStarts = NativeCursorFindFunctionStarts(headerData.bytes, headerData.length,
        commands.bytes, commands.length, skyBase, &location);
    if (!hasStarts && !location.absent) return 3;
    uint64_t textVM=0;
    NSString *uuid=@"unknown"; NSMutableArray *execVM=[NSMutableArray new];
    size_t cursor=0;
    for(uint32_t i=0;i<h.ncmds;i++) {
        if(cursor+sizeof(struct load_command)>commands.length) return 3;
        const struct load_command *lc=(const void *)((const uint8_t *)commands.bytes+cursor);
        if(lc->cmdsize<sizeof(*lc) || cursor+lc->cmdsize>commands.length) return 3;
        if(lc->cmd==LC_SEGMENT_64 && lc->cmdsize>=sizeof(struct segment_command_64)) {
            const struct segment_command_64 *s=(const void *)lc;
            if(!strncmp(s->segname,"__TEXT",16)) textVM=s->vmaddr;
            if(s->initprot & VM_PROT_EXECUTE) [execVM addObject:@[@(s->vmaddr),@(s->vmsize)]];
        } else if(lc->cmd==LC_UUID && lc->cmdsize>=sizeof(struct uuid_command)) {
            uuid=[[NSUUID alloc] initWithUUIDBytes:((const struct uuid_command *)lc)->uuid].UUIDString;
        }
        cursor+=lc->cmdsize;
    }
    uint64_t slide=skyBase-textVM;
    NSMutableArray<NSNumber *> *starts=[NSMutableArray new];
    if (hasStarts) {
        NSData *startData = readMemory(location.address, location.length);
        if (!startData) return 3;
        size_t offset = 0;
        uint64_t address = skyBase;
        while (offset < startData.length) {
            uint64_t delta = 0;
            if (!NativeCursorReadFunctionDelta(startData.bytes, startData.length, &offset, &delta) ||
                delta > UINT64_MAX - address) return 3;
            if (!delta) break;
            address += delta;
            [starts addObject:@(address)];
        }
    }
    uint64_t (^executableEnd)(uint64_t)=^uint64_t(uint64_t a) {
        for(NSArray *r in execVM){uint64_t lo=[r[0] unsignedLongLongValue]+slide, hi=lo+[r[1] unsignedLongLongValue]; if(a>=lo && a<hi)return hi;}
        return 0;
    };
    // LLVM is optional: raw instruction words and resolved direct branches remain usable without it.
    NSMutableArray *llvmPaths=[NSMutableArray new];
    [llvmPaths addObjectsFromArray:@[@"/Library/Developer/CommandLineTools/usr/lib/libLTO.dylib",
      @"/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/lib/libLTO.dylib"]];
    void *llvm=NULL,*dc=NULL; DisasmInstruction dis=NULL; DisposeDisasm dispose=NULL; NSString *llvmPath=@"unavailable";
    for(NSString *path in llvmPaths) {
        void *lib=dlopen(path.UTF8String,RTLD_LAZY|RTLD_LOCAL); if(!lib)continue;
        void (*initialize)(void)=(void (*)(void))dlsym(lib,"lto_initialize_disassembler");
        if(initialize)initialize();
        CreateDisasm create=(CreateDisasm)dlsym(lib,"LLVMCreateDisasm");
        dis=(DisasmInstruction)dlsym(lib,"LLVMDisasmInstruction"); dispose=(DisposeDisasm)dlsym(lib,"LLVMDisasmDispose");
        if(create && dis && (dc=create("arm64-apple-macosx",NULL,0,NULL,NULL))) {llvm=lib;llvmPath=path;break;}
        dlclose(lib); dis=NULL;dispose=NULL;
    }
    NSMutableArray *functions=[NSMutableArray new],*candidates=[NSMutableArray new];
    NSMutableSet *visited=[NSMutableSet new];
    NSMutableString *listing=[NSMutableString stringWithFormat:@"Read-only SkyLight IPC path survey\nBuild: %@  UUID: %@\nLLVM: %@\nFunction starts: %lu\n\n",sysString("kern.osversion"),uuid,llvmPath,(unsigned long)starts.count];
    NSUInteger head=0;
    while(head<queue.count && functions.count<100) {
        NSDictionary *item=queue[head++]; uint64_t addr=[item[@"address"] unsignedLongLongValue]; NSUInteger depth=[item[@"depth"] unsignedIntegerValue];
        if([visited containsObject:@(addr)])continue; [visited addObject:@(addr)];
        uint64_t segmentEnd=executableEnd(addr); if(!segmentEnd)continue;
        NSUInteger index=[starts indexOfObject:@(addr)]; BOOL exact=index!=NSNotFound && index+1<starts.count;
        uint64_t end=exact ? starts[index+1].unsignedLongLongValue : MIN(addr+2048,segmentEnd);
        NSString *boundary = exact ? @"LC_FUNCTION_STARTS" : @"bounded-window";
        if (location.absent) {
            unw_context_t context;
            unw_cursor_t unwind;
            unw_proc_info_t bounds;
            if (!unw_getcontext(&context) && !unw_init_local(&unwind, &context) &&
                !unw_set_reg(&unwind, UNW_REG_IP, addr + 4) && !unw_get_proc_info(&unwind, &bounds) &&
                bounds.start_ip == addr && bounds.end_ip > addr && bounds.end_ip <= segmentEnd) {
                end = bounds.end_ip;
                boundary = @"unwind";
            }
        }
        BOOL capped=end>segmentEnd || end-addr>16384;
        end=MIN(MIN(end,segmentEnd),addr+16384);
        NSData *bytes=readMemory(addr,(size_t)(end-addr)); if(!bytes)continue;
        NSDictionary *si=symbol(addr); NSString *name=si[@"nearestSymbol"] ?: @"";
        NSMutableArray *calls=[NSMutableArray new],*hints=[NSMutableArray new];
        [listing appendFormat:@"FUNCTION %@ +%@ (%@) depth=%lu boundary=%@ bytes=%lu sha256=%@\n",name,si[@"symbolDelta"],hex(addr),(unsigned long)depth,boundary,(unsigned long)bytes.length,digest(bytes)];
        for(size_t off=0;off+4<=bytes.length;off+=4) {
            uint32_t w;memcpy(&w,(const uint8_t *)bytes.bytes+off,4); uint64_t pc=addr+off;
            char asmText[512]={0}; if(dc)dis(dc,(uint8_t *)bytes.bytes+off,4,pc,asmText,sizeof asmText);
            NSMutableString *annotation=[NSMutableString new];
            BOOL bl=(w&0xfc000000)==0x94000000, b=(w&0xfc000000)==0x14000000;
            if(bl || b) {
                uint64_t target=branch(pc,w); BOOL outside=target<addr || target>=end;
                if(bl || outside) {
                    NSDictionary *ts=symbol(target); NSMutableDictionary *call=[ts mutableCopy];
                    if(!executableEnd(target)) {
                        NSDictionary *stub=stubInfo(target,dc,dis);[call addEntriesFromDictionary:stub];
                        if(stub[@"resolvedTarget"]) ts=stub[@"resolvedTarget"];
                    }
                    call[@"kind"]=bl?@"BL":@"B/tail-or-branch";call[@"siteOffset"]=hex(off); [calls addObject:call];
                    [annotation appendFormat:@" -> %@ %@ +%@",hex(target),ts[@"nearestSymbol"] ?: @"?",ts[@"symbolDelta"] ?: @"?"];
                    NSString *tn=ts[@"nearestSymbol"] ?: @"";
                    if([tn rangeOfString:@"mach_msg" options:NSCaseInsensitiveSearch].location!=NSNotFound ||
                       [tn rangeOfString:@"CursorImages" options:NSCaseInsensitiveSearch].location!=NSNotFound ||
                       [tn rangeOfString:@"ConnectionPort" options:NSCaseInsensitiveSearch].location!=NSNotFound)
                        [hints addObject:@{@"reason":@"relevant branch target name (nearest symbol may not be exact)",@"call":call}];
                    BOOL cursorRoutine = [tn containsString:@"Cursor"] || [tn isEqualToString:@"CGSGetConnectionPortById"];
                    if(cursorRoutine && depth<3 && executableEnd(target) && queue.count<1000 && ![visited containsObject:@(target)])
                        [queue addObject:@{@"address":@(target),@"depth":@(depth+1)}];
                }
            }
            // ADD/SUB immediate: 23/24/25 are clues, not proof of a frame-count check.
            if((w&0x1f000000)==0x11000000) {
                uint32_t imm=(w>>10)&4095; if(w&(1u<<22))imm<<=12;
                if(imm>=23 && imm<=25) {
                    [hints addObject:@{@"reason":@"ADD/SUB immediate 23/24/25; requires data-flow review",@"offset":hex(off),@"word":hex(w)}];
                    [annotation appendString:@" [24-frame-limit candidate; NOT confirmed]"];
                }
            }
            if((w&0xfffffc1f)==0xd63f0000 || (w&0xfffffc1f)==0xd61f0000)
                [annotation appendString:@" [indirect branch unresolved]"];
            [listing appendFormat:@"  +%04zx %@ %08x %-48s%@\n",off,hex(pc),w,asmText,annotation];
        }
        NSMutableDictionary *f=[si mutableCopy]; f[@"depth"]=@(depth);f[@"byteCount"]=@(bytes.length);f[@"sha256"]=digest(bytes);
        f[@"boundary"]=boundary;f[@"capped"]=@(capped);f[@"calls"]=calls;f[@"hints"]=hints;
        [functions addObject:f]; if(hints.count)[candidates addObject:f];
        [listing appendString:@"\n"];
    }
    // Diagnostic evidence only. Lengths and named call sites are independent
    // of ASLR but cannot establish the implementation or service protocol.
    NSMutableDictionary *byName = [NSMutableDictionary new];
    for (NSDictionary *function in functions) {
        if (([function[@"boundary"] isEqual:@"LC_FUNCTION_STARTS"] || [function[@"boundary"] isEqual:@"unwind"]) &&
            [function[@"symbolDelta"] isEqual:@"0x0"] && ![function[@"capped"] boolValue]) {
            byName[function[@"nearestSymbol"]] = function;
        }
    }
    NSDictionary *portFunction = byName[@"CGSGetConnectionPortById"];
    NSDictionary *ipcFunction = byName[@"_CGSRegisterCursorImages"];
    NSString *layout = @"unrecognized";
    NSMutableArray<NSString *> *references = [NSMutableArray new];
    for (size_t i = 0; i < sizeof nativeCursorProfiles / sizeof nativeCursorProfiles[0]; ++i) {
        const NativeCursorProfile *p = &nativeCursorProfiles[i];
        NSDictionary *entryFunction = byName[@(p->entryName)];
        BOOL portSite = NO, ipcSite = NO;
        for (NSDictionary *call in entryFunction[@"calls"]) {
            NSString *name = call[@"nearestSymbol"];
            if (!name || ![call[@"kind"] isEqual:@"BL"] || ![call[@"symbolDelta"] isEqual:@"0x0"] ||
                ![call[@"address"] isEqual:byName[name][@"address"]]) continue;
            portSite |= [name isEqual:@"CGSGetConnectionPortById"] && [call[@"siteOffset"] isEqual:hex(p->connectionOffset)];
            ipcSite |= [name isEqual:@"_CGSRegisterCursorImages"] && [call[@"siteOffset"] isEqual:hex(p->ipcOffset)];
        }
        if (portSite && ipcSite &&
            spanMatches(entryFunction, p, p->entryLength) &&
            spanMatches(portFunction, p, p->connectionLength) &&
            spanMatches(ipcFunction, p, p->ipcLength)) {
            [references addObject:@(p->referenceBuild)];
        }
    }
    if (references.count) layout = [[references sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@"/"];
    NSDictionary *report=@{@"schema":@2,@"referenceCallLayout":layout,@"mode":@"read-only static analysis of locally loaded images; no cursor registration",
        @"osVersion":sysString("kern.osproductversion"),@"build":sysString("kern.osversion"),@"architecture":@"arm64",
        @"skyLightUUID":uuid,@"skyLightBase":hex(skyBase),@"anchorSymbol":anchorSymbol ?: @"unknown",
        @"functionStartsCount":@(starts.count),@"disassembler":llvmPath,
        @"entries":entries,@"missingSymbols":missing,@"functions":functions,@"candidates":candidates,
        @"limits":@{@"depth":@3,@"functions":@100,@"bytesPerFunction":@16384,@"fallbackWindowBytes":@2048},
        @"queueNotExhausted":@(head<queue.count),
        @"warning":@"Candidate discovery only. Addresses are process-specific. No ABI, frame-limit bypass or server acceptance has been verified. Indirect/PAC branches and absent function starts require manual review."};
    NSData *json=[NSJSONSerialization dataWithJSONObject:report options:NSJSONWritingPrettyPrinted|NSJSONWritingSortedKeys error:&error];
    BOOL ok=json && [json writeToFile:[out stringByAppendingPathComponent:@"report.json"] options:NSDataWritingAtomic error:&error];
    ok=ok && [listing writeToFile:[out stringByAppendingPathComponent:@"disassembly.txt"] atomically:YES encoding:NSUTF8StringEncoding error:&error];
    if(dc && dispose)dispose(dc); if(llvm)dlclose(llvm);
    if(!ok){fprintf(stderr,"Write failed: %s\n",error.description.UTF8String);return 4;}
    return functions.count ? 0 : 3;
}
#endif

int MCCaptureCursorIPCReport(NSString *directory) {
#if defined(__arm64__)
    @autoreleasepool {
        void *sky = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY | RTLD_LOCAL);
        if (!sky) return 2;
        void *cg = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_LAZY | RTLD_LOCAL);
        int status = capture(directory, sky, cg);
        if (cg) dlclose(cg);
        dlclose(sky);
        return status;
    }
#else
    return 5;
#endif
}
