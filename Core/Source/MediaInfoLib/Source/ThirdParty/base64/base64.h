// MARK: - base64.h
// Copyright © 2026 avenged110.
// SPDX-License-Identifier: GPL-3.0-only
//
// Stands in for the file of the same name in MediaInfoLib, which states no license.
// Core/update-core puts it in place. Same results, also for text that is not valid base64.

#pragma once

#include <cstdint>
#include <string>

namespace Base64 {

inline std::string encode(const std::string &data) {
    static const char digits[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    std::string text;
    text.reserve((data.size() + 2) / 3 * 4);
    for (size_t at = 0; at < data.size(); at += 3) {
        const size_t left = data.size() - at;
        uint32_t group = uint32_t(uint8_t(data[at])) << 16;
        if (left > 1) group |= uint32_t(uint8_t(data[at + 1])) << 8;
        if (left > 2) group |= uint8_t(data[at + 2]);
        text += digits[group >> 18];
        text += digits[group >> 12 & 63];
        text += left > 1 ? digits[group >> 6 & 63] : '=';
        text += left > 2 ? digits[group & 63] : '=';
    }
    return text;
}

/// The value of a digit. Anything else counts as 255: the core relies on no error being reported.
inline uint8_t value(char digit) {
    if (digit >= 'A' && digit <= 'Z') return uint8_t(digit - 'A');
    if (digit >= 'a' && digit <= 'z') return uint8_t(digit - 'a' + 26);
    if (digit >= '0' && digit <= '9') return uint8_t(digit - '0' + 52);
    return digit == '+' ? 62 : digit == '/' ? 63 : 255;
}

inline std::string decode(const std::string &text) {
    std::string data;
    data.reserve(text.size() / 4 * 3 + 3);
    for (size_t at = 0; at < text.size(); at += 4) {
        const size_t left = text.size() - at;
        const uint8_t first = value(text[at]), second = left > 1 ? value(text[at + 1]) : 255;
        data += char(uint8_t(first << 2 | (second >> 4 & 3)));
        if (left < 3 || text[at + 2] == '=') break;
        const uint8_t third = value(text[at + 2]);
        data += char(uint8_t(second << 4 | (third >> 2 & 15)));
        if (left < 4 || text[at + 3] == '=') break;
        data += char(uint8_t(third << 6 | value(text[at + 3])));
    }
    return data;
}

}  // namespace Base64
