// MARK: - brotli/decode.h
// Copyright © 2026 avenged110.
// SPDX-License-Identifier: GPL-3.0-only
//
// The core reads Brotli with Google's library. This header has the same name and offers the few functions the core
// uses, on top of the decoder that is part of macOS (Compression framework). So the app needs no copy of that library.
//
// Written from the documented behavior of the functions, not from Google's code. If a release of the core uses more
// of the library, it no longer compiles, and what is missing has to be added here.

#pragma once

#include <compression.h>
#include <cstddef>
#include <cstdint>
#include <new>

enum BrotliDecoderResult {
    BROTLI_DECODER_RESULT_ERROR = 0,
    BROTLI_DECODER_RESULT_SUCCESS = 1,
    BROTLI_DECODER_RESULT_NEEDS_MORE_INPUT = 2,
    BROTLI_DECODER_RESULT_NEEDS_MORE_OUTPUT = 3
};

struct BrotliDecoderState {
    compression_stream stream;
};

/// Only for the standard allocator: a request for another one fails.
static inline BrotliDecoderState* BrotliDecoderCreateInstance(void* (*allocate)(void*, size_t), void (*release)(void*, void*), void*) {
    if (allocate || release) return nullptr;
    auto state = new (std::nothrow) BrotliDecoderState{};
    if (state && compression_stream_init(&state->stream, COMPRESSION_STREAM_DECODE, COMPRESSION_BROTLI) != COMPRESSION_STATUS_OK) {
        delete state;
        return nullptr;
    }
    return state;
}

static inline void BrotliDecoderDestroyInstance(BrotliDecoderState* state) {
    if (!state) return;
    compression_stream_destroy(&state->stream);
    delete state;
}

static inline BrotliDecoderResult BrotliDecoderDecompressStream(BrotliDecoderState* state, size_t* available_in, const uint8_t** next_in,
                                                                size_t* available_out, uint8_t** next_out, size_t* total_out) {
    if (total_out) return BROTLI_DECODER_RESULT_ERROR;  // the core does not ask for it
    auto& stream = state->stream;
    stream.src_ptr = *next_in;
    stream.src_size = *available_in;
    stream.dst_ptr = *next_out;
    stream.dst_size = *available_out;
    compression_status status;
    size_t in, out;
    do {
        in = stream.src_size;
        out = stream.dst_size;
        status = compression_stream_process(&stream, 0);
    } while (status == COMPRESSION_STATUS_OK && stream.dst_size && (stream.src_size != in || stream.dst_size != out));
    *next_in = stream.src_ptr;
    *available_in = stream.src_size;
    *next_out = stream.dst_ptr;
    *available_out = stream.dst_size;
    if (status == COMPRESSION_STATUS_END) return BROTLI_DECODER_RESULT_SUCCESS;
    if (status != COMPRESSION_STATUS_OK) return BROTLI_DECODER_RESULT_ERROR;
    return stream.dst_size ? BROTLI_DECODER_RESULT_NEEDS_MORE_INPUT : BROTLI_DECODER_RESULT_NEEDS_MORE_OUTPUT;
}
