#pragma once
#include <stdbool.h>
#include <stdint.h>

static inline int keyboardglow_hexDigit(unsigned int c) {
    if (c >= '0' && c <= '9') return (int)(c - '0');
    if (c >= 'a' && c <= 'f') return (int)(c - 'a' + 10);
    if (c >= 'A' && c <= 'F') return (int)(c - 'A' + 10);
    return -1;
}

static inline bool keyboardglow_parseRGB(const char *s, unsigned length, uint32_t *rgb) {
    if (!s || !rgb || length != 7 || s[0] != '#') return false;
    uint32_t n = 0;
    for (unsigned i = 1; i < 7; ++i) {
        int digit = keyboardglow_hexDigit((unsigned char)s[i]);
        if (digit < 0) return false;
        n = (n << 4) | (uint32_t)digit;
    }
    *rgb = n;
    return true;
}

// Renderer evidence: exactly 1 = background on the isolated standard path;
// exactly 4 = primary glyph. Combined planes and alternative blend forms are not edited.
static inline unsigned keyboardglow_backgroundFlag(unsigned separate, unsigned combined) {
    return (separate & 5u) == 5u && !(combined & 7u) ? 1u : 0u;
}

static inline bool keyboardglow_canReplaceGlyph(unsigned separate, unsigned combined) {
    return keyboardglow_backgroundFlag(separate, combined) != 0;
}

static inline int keyboardglow_actionMatch(int keyDisplayType, int keyHint,
                                            int currentType, bool enabled,
                                            int searchType, int doneType) {
    if (!enabled || keyDisplayType != 21 || currentType != keyHint) return 0;
    if (currentType == searchType) return 1;
    if (currentType == doneType) return 2;
    return 0;
}
