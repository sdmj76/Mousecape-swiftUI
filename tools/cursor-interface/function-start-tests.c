// Offline regression for the macOS 15 shared-unwind-range failure, the
// LC_FUNCTION_STARTS table matcher and the Mach-O discovery of that table.
#include "NativeCursorFunctionStarts.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static void require(bool condition, const char *message) {
    if (!condition) { fprintf(stderr,"FAIL: %s\n",message); exit(1); }
}

typedef struct {
    struct mach_header_64 header;
    struct segment_command_64 text;
    struct segment_command_64 link;
    struct linkedit_data_command starts;
} SyntheticImage;

// Builds the bytes an in-memory Mach-O image would expose to the discovery
// helper. Nothing here is read from a real process; the helper is pure.
static SyntheticImage synthetic(uint64_t imageBase, int64_t textDelta, uint64_t linkDelta,
                                uint64_t linkOffset, uint64_t linkSize,
                                uint64_t startsOffset, uint64_t startsSize,
                                bool includeStarts, uint32_t magic) {
    SyntheticImage image;
    memset(&image, 0, sizeof image);
    image.header.magic = magic;
    image.header.ncmds = includeStarts ? 3 : 2;
    image.header.sizeofcmds = (uint32_t)(sizeof image.text + sizeof image.link +
        (includeStarts ? sizeof image.starts : 0));
    image.text.cmd = LC_SEGMENT_64;
    image.text.cmdsize = sizeof image.text;
    strcpy(image.text.segname, "__TEXT");
    image.text.vmaddr = (uint64_t)((int64_t)imageBase + textDelta);
    image.text.vmsize = 0x2000;
    image.text.filesize = 0x2000;
    image.text.initprot = VM_PROT_READ | VM_PROT_EXECUTE;
    image.link.cmd = LC_SEGMENT_64;
    image.link.cmdsize = sizeof image.link;
    strcpy(image.link.segname, "__LINKEDIT");
    image.link.vmaddr = image.text.vmaddr + linkDelta;
    image.link.vmsize = linkSize;
    image.link.fileoff = linkOffset;
    image.link.filesize = linkSize;
    image.link.initprot = VM_PROT_READ;
    image.starts.cmd = LC_FUNCTION_STARTS;
    image.starts.cmdsize = sizeof image.starts;
    image.starts.dataoff = (uint32_t)startsOffset;
    image.starts.datasize = (uint32_t)startsSize;
    return image;
}

static bool locateCommands(const SyntheticImage *image, uint64_t imageBase, size_t commandLength,
                           NativeCursorFunctionStartsLocation *location) {
    return NativeCursorFindFunctionStarts((const uint8_t *)image, sizeof image->header,
        (const uint8_t *)image + sizeof image->header, commandLength, imageBase, location);
}

static bool locate(const SyntheticImage *image, uint64_t imageBase,
                   NativeCursorFunctionStartsLocation *location) {
    return locateCommands(image, imageBase, image->header.sizeofcmds, location);
}

int main(void) {
    // Starts at image + 0x100, +0x314 and +0x638: lengths 532 and 804.
    const uint8_t table[] = {0x80,0x02,0x94,0x04,0xa4,0x06,0};
    const uint64_t base = 0x100000000;
    require(NativeCursorFunctionStartsMatch(table,sizeof table,base,base+0x314,804), "804-byte legacy entry rejected");
    require(NativeCursorFunctionStartsMatch(table,sizeof table,base,base+0x100,532), "preceding function rejected");
    require(!NativeCursorFunctionStartsMatch(table,sizeof table,base,base+0x100,1336), "merged unwind range mistaken for one function");
    require(!NativeCursorFunctionStartsMatch(table,sizeof table,base,base+0x318,800), "interior call target accepted");
    require(!NativeCursorFunctionStartsMatch(table,sizeof table,base,base+0x314,800), "wrong function length accepted");
    require(!NativeCursorFunctionStartsMatch(table,4,base,base+0x314,804), "missing end boundary accepted");
    require(NativeCursorFunctionStartsMatch(table,sizeof table,base+0x500000,base+0x500314,804), "ASLR slide changed range matching");
    const uint8_t truncated[] = {0x80};
    const uint8_t overflow[] = {255,255,255,255,255,255,255,255,255,2};
    require(!NativeCursorFunctionStartsMatch(truncated,sizeof truncated,base,base+0x100,532), "truncated ULEB accepted");
    require(!NativeCursorFunctionStartsMatch(overflow,sizeof overflow,base,base+0x100,532), "overflowing ULEB accepted");
    require(!NativeCursorFunctionStartsMatch(table,sizeof table,UINT64_MAX-16,UINT64_MAX-8,32), "address overflow accepted");
    require(!NativeCursorFunctionStartsMatch(NULL,0,base,base+0x314,804), "absent starts accepted");
    require(!NativeCursorFunctionStartsMatch(table,sizeof table,base,base+0x314,0), "empty extent accepted");

    size_t extent = 0;
    require(NativeCursorFunctionStartsLength(table,sizeof table,base,base+0x314,&extent) && extent == 804,
            "extent of the 804-byte function rejected");
    require(NativeCursorFunctionStartsLength(table,sizeof table,base,base+0x100,&extent) && extent == 532,
            "extent of the 532-byte function rejected");
    const uint8_t lastOnly[] = {0x80,0x02,0};
    require(!NativeCursorFunctionStartsLength(lastOnly,sizeof lastOnly,base,base+0x100,&extent),
            "last function without a following start accepted");
    require(!NativeCursorFunctionStartsLength(NULL,0,base,base+0x100,&extent), "absent table extent accepted");

    NativeCursorFunctionStartsLocation location = {0};
    SyntheticImage normal = synthetic(base, 0, 0x2000, 0x2000, 0x1000, 0x2000,
        sizeof table, true, MH_MAGIC_64);
    require(locate(&normal, base, &location), "synthetic Mach-O function starts not located");
    require(location.address == base + 0x2000 && location.length == sizeof table,
            "synthetic Mach-O starts address/length wrong");
    require(NativeCursorFunctionStartsMatch(table,sizeof table,base,base+0x314,804),
            "synthetic table no longer matches");

    SyntheticImage slid = synthetic(base, -(int64_t)0x40000000, 0x2000, 0x2000, 0x1000, 0x2000,
        sizeof table, true, MH_MAGIC_64);
    require(locate(&slid, base, &location) && location.address == base + 0x2000,
            "ASLR slide not applied to starts address");

    SyntheticImage innerOffset = synthetic(base, 0, 0x2000, 0x2000, 0x1000, 0x2010,
        sizeof table, true, MH_MAGIC_64);
    require(locate(&innerOffset, base, &location) && location.address == base + 0x2010,
            "dataoff offset within __LINKEDIT not applied");

    SyntheticImage noStarts = synthetic(base, 0, 0x2000, 0x2000, 0x1000, 0x2000,
        sizeof table, false, MH_MAGIC_64);
    require(!locate(&noStarts, base, &location) && location.absent, "missing table should allow unwind");
    SyntheticImage invalid = normal;
    invalid.starts.datasize = 0;
    require(!locate(&invalid, base, &location) && !location.absent, "empty table treated as absent");
    invalid.starts.cmdsize = 8;
    require(!locate(&invalid, base, &location) && !location.absent, "malformed command treated as absent");

    require(!locateCommands(&normal, base, sizeof normal.text + sizeof normal.link, &location),
            "truncated load commands accepted");
    require(!NativeCursorFindFunctionStarts((const uint8_t *)&normal, sizeof normal.header - 16,
        (const uint8_t *)&normal + sizeof normal.header, normal.header.sizeofcmds, base, &location),
        "truncated Mach-O header accepted");

    SyntheticImage badMagic = normal;
    badMagic.header.magic = 0xdeadbeef;
    require(!locate(&badMagic, base, &location), "wrong Mach-O magic accepted");

    SyntheticImage manyCommands = normal;
    manyCommands.header.ncmds = 4;
    require(!locate(&manyCommands, base, &location), "command count past sizeofcmds accepted");

    SyntheticImage tinyCommand = normal;
    tinyCommand.text.cmdsize = 4;
    require(!locate(&tinyCommand, base, &location), "undersized load command accepted");

    SyntheticImage hugeCommands = normal;
    hugeCommands.header.sizeofcmds = NativeCursorMaxFunctionStarts + 8;
    require(!locate(&hugeCommands, base, &location), "oversized load commands accepted");

    SyntheticImage noText = normal;
    strcpy(noText.text.segname, "__DATA");
    require(!locate(&noText, base, &location), "missing __TEXT accepted");

    SyntheticImage noLinkedit = normal;
    strcpy(noLinkedit.link.segname, "__DATA");
    require(!locate(&noLinkedit, base, &location), "missing __LINKEDIT accepted");

    SyntheticImage outside = synthetic(base, 0, 0x2000, 0x2000, 0x1000, 0x3000,
        sizeof table, true, MH_MAGIC_64);
    require(!locate(&outside, base, &location), "starts outside __LINKEDIT accepted");

    SyntheticImage tooBig = synthetic(base, 0, 0x2000, 0x2000, 4, 0x2000,
        sizeof table, true, MH_MAGIC_64);
    require(!locate(&tooBig, base, &location), "startsSize past __LINKEDIT end accepted");

    SyntheticImage emptyTable = synthetic(base, 0, 0x2000, 0x2000, 0x1000, 0x2000,
        0, true, MH_MAGIC_64);
    require(!locate(&emptyTable, base, &location), "empty function starts table accepted");

    SyntheticImage behindText = synthetic(base, 0x1000, 0x2000, 0x2000, 0x1000, 0x2000,
        sizeof table, true, MH_MAGIC_64);
    require(!locate(&behindText, base, &location), "image base below __TEXT accepted");

    SyntheticImage overflowLink = synthetic(base, 0, 0, 0x2000, 0x10000, 0x2020,
        sizeof table, true, MH_MAGIC_64);
    overflowLink.link.vmaddr = UINT64_MAX - 8;
    require(!locate(&overflowLink, base, &location), "linkedit address overflow accepted");

    puts("PASS: individual function starts, shared unwind ranges, ASLR, interior targets,"
         " malformed metadata and Mach-O function-starts discovery");
    return 0;
}
