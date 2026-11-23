// model/genasm_dump/dump_common.h -- helpers shared by genasm_dump.c and genasm_filter_dump.c.
//
// Everything here is static so each tool stays a single translation unit (model/Makefile
// builds every genasm_dump/*.c into its own binary).
//
// Bitvector layout, identical to upstream GenASM: a bitvector of `count` 64-bit words is stored
// most-significant word first (word 0 is the top word). Bit j of the whole vector (j = 0 is the
// LSB of the last word) belongs to pattern character m-1-j, so the last pattern character sits
// at bit 0 and the first one at bit m-1.

#ifndef GENASM_DUMP_COMMON_H
#define GENASM_DUMP_COMMON_H

#include <ctype.h>
#include <errno.h>
#include <limits.h>
#include <stdarg.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define DUMP_FORMAT_VERSION "1.0"

typedef unsigned long long u64;

#define ALL_ONES ULLONG_MAX

__attribute__((format(printf, 1, 2), noreturn))
static void die(const char *fmt, ...)
{
    va_list ap;
    va_start(ap, fmt);
    fputs("error: ", stderr);
    vfprintf(stderr, fmt, ap);
    fputc('\n', stderr);
    va_end(ap);
    exit(2);
}

static void *xmalloc(size_t n)
{
    void *p = malloc(n ? n : 1);
    if (!p) die("out of memory");
    return p;
}

static char *xstrdup(const char *s)
{
    char *p = xmalloc(strlen(s) + 1);
    strcpy(p, s);
    return p;
}

static FILE *xfopen(const char *path, const char *mode)
{
    FILE *f = fopen(path, mode);
    if (!f) die("cannot open %s: %s", path, strerror(errno));
    return f;
}

static int parse_int(const char *s, const char *what)
{
    char *end;
    errno = 0;
    long v = strtol(s, &end, 10);
    if (errno || end == s || *end != '\0' || v < INT_MIN || v > INT_MAX)
        die("%s: '%s' is not an integer", what, s);
    return (int)v;
}

// ---------------------------------------------------------------- growable string
// Replaces upstream's sprintf(buf, "%s...", buf, ...), which passes overlapping source and
// destination (undefined behavior) and writes into buffers of only m+k bytes.

typedef struct {
    char  *s;
    size_t len, cap;
} sb_t;

static void sb_init(sb_t *b)
{
    b->cap = 64;
    b->len = 0;
    b->s = xmalloc(b->cap);
    b->s[0] = '\0';
}

static void sb_reset(sb_t *b)
{
    b->len = 0;
    b->s[0] = '\0';
}

static void sb_free(sb_t *b)
{
    free(b->s);
    b->s = NULL;
}

__attribute__((format(printf, 2, 3)))
static void sb_printf(sb_t *b, const char *fmt, ...)
{
    for (;;) {
        va_list ap;
        va_start(ap, fmt);
        int n = vsnprintf(b->s + b->len, b->cap - b->len, fmt, ap);
        va_end(ap);
        if (n < 0) die("vsnprintf failed");
        if ((size_t)n < b->cap - b->len) {
            b->len += (size_t)n;
            return;
        }
        b->cap = (b->cap + (size_t)n) * 2;
        b->s = realloc(b->s, b->cap);
        if (!b->s) die("out of memory");
    }
}

// ---------------------------------------------------------------- sequences

// Upper-cases `s` in place. Returns the index of the first character that is not one of
// ACGT, or -1 if the whole string is valid. `allow_n` also accepts N.
static int normalize_seq(char *s, bool allow_n)
{
    for (int i = 0; s[i]; i++) {
        s[i] = (char)toupper((unsigned char)s[i]);
        if (s[i] == 'A' || s[i] == 'C' || s[i] == 'G' || s[i] == 'T') continue;
        if (allow_n && s[i] == 'N') continue;
        return i;
    }
    return -1;
}

static int base_index(char c)
{
    switch (c) {
    case 'A': return 0;
    case 'C': return 1;
    case 'G': return 2;
    case 'T': return 3;
    default:  return -1;
    }
}

static int word_count(int bits)
{
    return (bits + 63) / 64;
}

// Pattern bitmasks, laid out as upstream does: pm[b*count + word], b in A,C,G,T order.
// A 0 bit means "pattern character at this position equals base b". With `n_wildcard`, an N in
// the pattern matches every base (upstream genasm_filter.c); without it an N matches nothing
// (upstream genasm_aligner*.c).
static u64 *pattern_bitmasks(const char *pattern, int m, bool n_wildcard)
{
    int  count = word_count(m);
    u64 *pm = xmalloc((size_t)(4 * count) * sizeof(u64));

    for (int i = 0; i < 4 * count; i++) pm[i] = ALL_ONES;
    for (int i = 0; i < m; i++) {
        int word = count - ((m - i - 1) / 64) - 1;
        u64 bit = 1ULL << ((m - i - 1) % 64);
        int b = base_index(pattern[i]);
        if (b >= 0) {
            pm[b * count + word] &= ~bit;
        } else if (n_wildcard && pattern[i] == 'N') {
            for (b = 0; b < 4; b++) pm[b * count + word] &= ~bit;
        }
    }
    return pm;
}

// dst = src << 1 across `count` words (word 0 is the most significant). dst != src.
static void shl1(u64 *dst, const u64 *src, int count)
{
    dst[0] = src[0] << 1;
    for (int a = 1; a < count; a++) {
        dst[a - 1] |= src[a] >> 63;
        dst[a] = src[a] << 1;
    }
}

// Prints a bitvector as 16 hex digits per word, most-significant word first.
static void put_hex(FILE *f, const u64 *v, int count)
{
    for (int a = 0; a < count; a++) fprintf(f, "%016llx", v[a]);
}

static void put_field(FILE *f, const char *key, const u64 *v, int count)
{
    fprintf(f, " %s=", key);
    put_hex(f, v, count);
}

// ---------------------------------------------------------------- pairs file (TSV)
// Columns: id, text, pattern, k, then anything (gen_pairs.py adds the seed). Lines that are
// empty or start with '#' are skipped.

typedef struct {
    char *line;
    size_t cap;
    long   lineno;
    char  *id, *text, *pattern;
    int    k;
} pair_reader_t;

static bool next_pair(FILE *f, pair_reader_t *r, const char *path)
{
    ssize_t len;
    while ((len = getline(&r->line, &r->cap, f)) >= 0) {
        r->lineno++;
        while (len > 0 && (r->line[len - 1] == '\n' || r->line[len - 1] == '\r')) r->line[--len] = '\0';
        if (len == 0 || r->line[0] == '#') continue;

        char *save = NULL;
        char *kstr;
        r->id      = strtok_r(r->line, "\t", &save);
        r->text    = strtok_r(NULL, "\t", &save);
        r->pattern = strtok_r(NULL, "\t", &save);
        kstr       = strtok_r(NULL, "\t", &save);
        if (!r->id || !r->text || !r->pattern || !kstr)
            die("%s:%ld: expected 'id<TAB>text<TAB>pattern<TAB>k'", path, r->lineno);
        r->k = parse_int(kstr, "k");
        return true;
    }
    return false;
}

#endif
