// Offline regression for the macOS 15 shared-unwind-range failure.
#include "NativeCursorFunctionStarts.h"
#include <stdio.h>
#include <stdlib.h>
static void require(bool condition, const char *message) {
    if (!condition) { fprintf(stderr,"FAIL: %s\n",message); exit(1); }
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
    puts("PASS: individual function starts, shared unwind ranges, ASLR, interior targets and malformed metadata");
    return 0;
}
