// MARK: - probe.c
// Copyright © 2026 avenged110.
// SPDX-License-Identifier: GPL-3.0-only
//
// Loads one build of the core and prints what it says about a file, so two builds can be compared.
//
//   probe LIBRARY LANGUAGE.csv report FORMAT[,OPTION=VALUE...] FILE...   one text report
//   probe LIBRARY LANGUAGE.csv fields FILE...                            every field with all its attributes
//   probe LIBRARY LANGUAGE.csv option NAME[=VALUE]                       answer to one option
//
// LANGUAGE.csv may be "-" for the core's built-in labels.

#include <dlfcn.h>
#include <locale.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wchar.h>

typedef const wchar_t *Text;
static void *(*New)(void);
static void (*Delete)(void *);
static size_t (*Open)(void *, Text, int);
static Text (*Inform)(void *, size_t, size_t);
static Text (*GetI)(void *, size_t, int, size_t, size_t, int);
static Text (*Option)(void *, Text, Text);
static size_t (*Count)(void *, size_t, int, size_t);

static void put(Text text) {
    // UTF-8 by hand: independent of the locale, and shows invalid values instead of stopping.
    for (; text && *text; text++) {
        unsigned c = (unsigned)*text;
        if (c < 0x80) putchar((int)c);
        else if (c < 0x800) { putchar(0xC0 | c >> 6); putchar(0x80 | (c & 63)); }
        else if (c < 0x10000) { putchar(0xE0 | c >> 12); putchar(0x80 | (c >> 6 & 63)); putchar(0x80 | (c & 63)); }
        else { putchar(0xF0 | (c >> 18 & 7)); putchar(0x80 | (c >> 12 & 63)); putchar(0x80 | (c >> 6 & 63)); putchar(0x80 | (c & 63)); }
    }
}

static wchar_t *wide(const char *s) {
    size_t n = mbstowcs(NULL, s, 0);
    if (n == (size_t)-1) { fprintf(stderr, "probe: not UTF-8: %s\n", s); exit(2); }
    wchar_t *w = calloc(n + 1, sizeof *w);
    mbstowcs(w, s, n + 1);
    return w;
}

static void setOption(void *handle, char *pair) {
    char *eq = strchr(pair, '=');
    if (eq) *eq = 0;
    Option(handle, wide(pair), eq ? wide(eq + 1) : L"");
}

int main(int argc, char **argv) {
    if (argc < 5) return fprintf(stderr, "see probe.c for usage\n"), 2;
    setlocale(LC_CTYPE, "UTF-8");
    void *lib = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
    if (!lib) return fprintf(stderr, "probe: %s\n", dlerror()), 2;
#define LOAD(f) if (!(*(void **)&f = dlsym(lib, "MediaInfoList_" #f))) return fprintf(stderr, "probe: no MediaInfoList_" #f "\n"), 2;
    LOAD(New) LOAD(Delete) LOAD(Open) LOAD(Inform) LOAD(GetI) LOAD(Option)
    if (!(*(void **)&Count = dlsym(lib, "MediaInfoList_Count_Get"))) return 2;

    void *h = New();
    Option(h, L"setlocale_LC_CTYPE", L"UTF-8");
    if (strcmp(argv[2], "-")) {
        FILE *f = fopen(argv[2], "rb");
        if (!f) return perror(argv[2]), 2;
        fseek(f, 0, SEEK_END);
        long size = ftell(f);
        rewind(f);
        char *csv = calloc((size_t)size + 1, 1);
        if (fread(csv, 1, (size_t)size, f) != (size_t)size) return 2;
        fclose(f);
        Option(h, L"Language", wide(csv));
    }

    const char *mode = argv[3];
    int first = 4;
    if (!strcmp(mode, "option")) {
        char *eq = strchr(argv[4], '=');
        if (eq) *eq = 0;
        put(Option(h, wide(argv[4]), eq ? wide(eq + 1) : L""));
        Delete(h);
        return 0;
    }
    char *format = NULL;
    if (!strcmp(mode, "report")) {
        char *save, *part = strtok_r(argv[4], ",", &save);
        format = part;
        while ((part = strtok_r(NULL, ",", &save))) setOption(h, part);
        first = 5;
    }
    size_t files = 0;
    for (int i = first; i < argc; i++) files += Open(h, wide(argv[i]), 0);
    printf("files: %zu\n", files);

    if (format) {
        Option(h, L"Inform", strcmp(format, "Text") ? wide(format) : L"");
        put(Inform(h, (size_t)-1, 0));
    } else {
        for (size_t f = 0; f < files; f++)
            for (int kind = 0; kind < 7; kind++) {
                size_t streams = Count(h, f, kind, (size_t)-1);
                for (size_t s = 0; s < streams; s++) {
                    size_t fields = Count(h, f, kind, s);
                    for (size_t p = 0; p < fields; p++) {
                        // Text (1) last, everything on one line. 8 attributes, see MediaInfo_info_C.
                        Text value = GetI(h, f, kind, s, p, 1);
                        if (!value || !*value) continue;
                        static const int order[] = {0, 2, 3, 4, 5, 6, 7, 1};
                        printf("%zu.%d.%zu.%zu", f, kind, s, p);
                        for (int a = 0; a < 8; a++) { putchar('\t'); put(GetI(h, f, kind, s, p, order[a])); }
                        putchar('\n');
                    }
                }
            }
    }
    Delete(h);
    return 0;
}
