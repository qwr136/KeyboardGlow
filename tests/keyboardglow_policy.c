#include <assert.h>
#include <stdio.h>
#include <string.h>
#include "KeyboardGlowPolicy.h"

int main(void) {
    uint32_t rgb = 0, rgba = 0;
    assert(keyboardglow_parseRGB("#11A3fF", 7, &rgb) && rgb == 0x11A3FF);
    assert(keyboardglow_parseRGB("#000000", 7, &rgb) && !rgb);
    assert(keyboardglow_parseRGB("#FFFFFF", 7, &rgb) && rgb == 0xFFFFFF);
    assert(keyboardglow_parseRGBA("#A1b2C3", 7, &rgba) && rgba == 0xA1B2C3FF);
    assert(keyboardglow_parseRGBA("#11223344", 9, &rgba) && rgba == 0x11223344);
    assert(keyboardglow_parseRGBA("#12345600", 9, &rgba) && rgba == 0x12345600);
    assert(keyboardglow_parseRGBA("#123456FF", 9, &rgba) && rgba == 0x123456FF);
    const char *bad[] = {"", "FFEE44", "#10x00f", "#1234 ", "#1234560", "#123456000", "#123456GG", "#-13333", "#11\xC2\xA0" "00"};
    for (unsigned i = 0; i < sizeof bad / sizeof *bad; ++i) {
        rgb = 123; rgba = 456;
        assert(!keyboardglow_parseRGB(bad[i], (unsigned)strlen(bad[i]), &rgb) && rgb == 123);
        assert(!keyboardglow_parseRGBA(bad[i], (unsigned)strlen(bad[i]), &rgba) && rgba == 456);
    }
    assert(!keyboardglow_parseRGBA(NULL, 7, &rgba));
    assert(!keyboardglow_parseRGBA("#123456", 7, NULL));
    assert(keyboardglow_backgroundFlag(5, 0) == 1);
    assert(keyboardglow_backgroundFlag(7, 0) == 1);
    assert(keyboardglow_canReplaceGlyph(5, 0));
    for (unsigned flags = 0; flags < 32; ++flags) {
        assert(!keyboardglow_backgroundFlag(flags, 5));
        assert(!keyboardglow_canReplaceGlyph(flags, 5));
    }
    assert(!keyboardglow_backgroundFlag(1, 0));
    assert(!keyboardglow_backgroundFlag(4, 0));
    assert(keyboardglow_restingRole(true, false, false, false, false) == KEYBOARDGLOW_REST_SHIFT);
    assert(keyboardglow_restingRole(false, false, true, false, false) == KEYBOARDGLOW_REST_NUMBER);
    assert(keyboardglow_restingRole(false, true, false, false, false) == KEYBOARDGLOW_REST_SPACE);
    assert(keyboardglow_restingRole(false, false, false, true, false) == KEYBOARDGLOW_REST_DELETE);
    assert(keyboardglow_restingRole(false, false, false, false, true) == KEYBOARDGLOW_REST_RETURN);
    // displayType alone must never color symbols such as colon, yen, or quotes.
    assert(keyboardglow_restingRole(false, false, false, false, false) == KEYBOARDGLOW_REST_NONE);
    assert(keyboardglow_restingRole(false, false, false, false, false) == KEYBOARDGLOW_REST_NONE);
    // Search, Send and Done are labels/actions for the same physical return key.
    assert(keyboardglow_actionMatch(21, 6, 6, true, 6, 7, 9) == 1);
    assert(keyboardglow_actionMatch(21, 7, 7, true, 6, 7, 9) == 1);
    assert(keyboardglow_actionMatch(21, 9, 9, true, 6, 7, 9) == 1);
    assert(!keyboardglow_actionMatch(21, 6, 6, false, 6, 7, 9));
    assert(!keyboardglow_actionMatch(21, 9, 6, true, 6, 7, 9));
    assert(!keyboardglow_actionMatch(20, 6, 6, true, 6, 7, 9));
    assert(!keyboardglow_actionMatch(21, 10, 10, true, 6, 7, 9));
    puts("KeyboardGlow native policy passed");
    return 0;
}
