// MARK: - Reader-Bridging-Header.h
// Copyright © 2026 avenged110.
// SPDX-License-Identifier: GPL-3.0-only
//
// The part of the core's C interface that the reader uses. This is the only place where our code touches
// the core, and MediaArea has kept this interface stable since 2007. If an update ever changed it, the
// reader would not link, or Tests/run-tests would fail.
//
// Text is wchar_t in the core, which is UTF-32 on macOS: declared as uint32_t here, because Swift can
// then see and replace invalid values.

#ifndef Reader_Bridging_Header_h
#define Reader_Bridging_Header_h

#include <stddef.h>
#include <stdint.h>

void *_Nonnull MediaInfoList_New(void);
void MediaInfoList_Delete(void *_Nonnull handle);
size_t MediaInfoList_Open(void *_Nonnull handle, const uint32_t *_Nonnull path, int options);
void MediaInfoList_Close(void *_Nonnull handle, size_t file);
const uint32_t *_Nullable MediaInfoList_Inform(void *_Nonnull handle, size_t file, size_t reserved);
const uint32_t *_Nullable MediaInfoList_GetI(void *_Nonnull handle, size_t file, int kind, size_t stream, size_t field, int info);
const uint32_t *_Nullable MediaInfoList_Get(void *_Nonnull handle, size_t file, int kind, size_t stream, const uint32_t *_Nonnull field, int info, int search);
const uint32_t *_Nullable MediaInfoList_Option(void *_Nullable handle, const uint32_t *_Nonnull option, const uint32_t *_Nonnull value);
size_t MediaInfoList_Count_Get(void *_Nonnull handle, size_t file, int kind, size_t stream);
size_t MediaInfoList_Count_Get_Files(void *_Nonnull handle);

#endif
