#pragma once
#include <stdbool.h>
#include <stdint.h>

static inline int keyboardglow_hexDigit(unsigned int c) {
    if (c >= '0' && c <= '9') return (int)(c - '0');
    if (c >= 'a' && c <= 'f') return (int)(c - 'a' + 10);
    if (c >= 'A' && c <= 'F') return (int)(c - 'A' + 10);
    return -1;
}

static inline bool keyboardglow_parseRGBA(const char *s, unsigned length, uint32_t *rgba) {
    if (!s || !rgba || (length != 7 && length != 9) || s[0] != '#') return false;
    uint32_t n = 0;
    for (unsigned i = 1; i < 7; ++i) {
        int digit = keyboardglow_hexDigit((unsigned char)s[i]);
        if (digit < 0) return false;
        n = (n << 4) | (uint32_t)digit;
    }
    uint32_t alpha = 255;
    if (length == 9) {
        int high = keyboardglow_hexDigit((unsigned char)s[7]);
        int low = keyboardglow_hexDigit((unsigned char)s[8]);
        if (high < 0 || low < 0) return false;
        alpha = (uint32_t)((high << 4) | low);
    }
    *rgba = (n << 8) | alpha;
    return true;
}

static inline bool keyboardglow_parseRGB(const char *s, unsigned length, uint32_t *rgb) {
    if (!rgb) return false;
    uint32_t rgba;
    if (!keyboardglow_parseRGBA(s, length, &rgba)) return false;
    *rgb = rgba >> 8;
    return true;
}

// Renderer evidence: exactly 1 = background on the isolated standard path;
// exactly 4 = primary glyph. Combined planes and alternative blend forms are not edited.
enum keyboardglow_resting_key_role {
    KEYBOARDGLOW_REST_NONE = 0,
    KEYBOARDGLOW_REST_SHIFT = 1,
    KEYBOARDGLOW_REST_NUMBER = 2,
    KEYBOARDGLOW_REST_SPACE = 3,
    KEYBOARDGLOW_REST_DELETE = 4,
    KEYBOARDGLOW_REST_RETURN = 5
};

static inline int keyboardglow_restingRole(int displayType, bool isSpace, bool isNumberPlane,
                                           bool isDelete, bool isReturn) {
    if (isSpace) return KEYBOARDGLOW_REST_SPACE;
    if (displayType == 23) return KEYBOARDGLOW_REST_SHIFT;
    if (displayType == 3 || isDelete) return KEYBOARDGLOW_REST_DELETE;
    if (isNumberPlane) return KEYBOARDGLOW_REST_NUMBER;
    if (isReturn) return KEYBOARDGLOW_REST_RETURN;
    return KEYBOARDGLOW_REST_NONE;
}

static inline unsigned keyboardglow_backgroundFlag(unsigned separate, unsigned combined) {
    return (separate & 5u) == 5u && !(combined & 7u) ? 1u : 0u;
}

static inline bool keyboardglow_canReplaceGlyph(unsigned separate, unsigned combined) {
    return keyboardglow_backgroundFlag(separate, combined) != 0;
}

static inline int keyboardglow_actionMatch(int keyDisplayType, int keyHint,
                                            int currentType, bool enabled,
                                            int searchType, int sendType, int doneType) {
    if (!enabled || keyDisplayType != 21 || currentType != keyHint) return 0;
    return (currentType == searchType || currentType == sendType || currentType == doneType) ? 1 : 0;
}
