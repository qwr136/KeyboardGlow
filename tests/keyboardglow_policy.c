#include <assert.h>
#include <stdio.h>
#include <string.h>
#include "KeyboardGlowPolicy.h"

int main(void) {
    uint32_t rgb = 0;
    assert(keyboardglow_parseRGB("#11A3fF", 7, &rgb) && rgb == 0x11A3FF);
    assert(keyboardglow_parseRGB("#000000", 7, &rgb) && !rgb);
    assert(keyboardglow_parseRGB("#FFFFFF", 7, &rgb) && rgb == 0xFFFFFF);
    const char *bad[] = {"", "FFEE44", "#10x00f", "#1234 ", "#12345600", "#-13333", "#11\xC2\xA0" "00"};
    for (unsigned i = 0; i < sizeof bad / sizeof *bad; ++i) {
        rgb = 123;
        assert(!keyboardglow_parseRGB(bad[i], (unsigned)strlen(bad[i]), &rgb) && rgb == 123);
    }
    assert(!keyboardglow_parseRGB(NULL, 7, &rgb));
    assert(!keyboardglow_parseRGB("#123456", 7, NULL));
    assert(keyboardglow_backgroundFlag(5, 0) == 1);
    assert(keyboardglow_backgroundFlag(7, 0) == 1);
    assert(keyboardglow_canReplaceGlyph(5, 0));
    for (unsigned flags = 0; flags < 32; ++flags) {
        assert(!keyboardglow_backgroundFlag(flags, 5));
        assert(!keyboardglow_canReplaceGlyph(flags, 5));
    }
    assert(!keyboardglow_backgroundFlag(1, 0));
    assert(!keyboardglow_backgroundFlag(4, 0));
    assert(keyboardglow_actionMatch(21, 6, 6, true, 6, 9) == 1);
    assert(keyboardglow_actionMatch(21, 9, 9, true, 6, 9) == 2);
    assert(!keyboardglow_actionMatch(21, 6, 6, false, 6, 9));
    assert(!keyboardglow_actionMatch(21, 9, 6, true, 6, 9));
    assert(!keyboardglow_actionMatch(20, 6, 6, true, 6, 9));
    assert(!keyboardglow_actionMatch(21, 7, 7, true, 6, 9));
    puts("KeyboardGlow native policy passed");
    return 0;
}
