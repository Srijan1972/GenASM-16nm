// model/genasm_dump/genasm_filter_dump.c -- instrumented GenASM pre-alignment filter.
//
// Same algorithm as upstream model/genasm/genasm_filter.c: GenASM-DC over the whole text and
// the whole pattern (no windows, no traceback), returning the smallest error level d <= k at
// which the pattern matches the text from its first character, or "no match".
// Records follow docs/spec/dump_format.md. model/tests checks the result against upstream on
// random inputs (tools/ref_filter_cli.c).
//
// It differs from the aligner's DC (genasm_dump.c) in three ways:
//   * R[d] starts as ~0 << d instead of all ones, so up to d pattern characters may be
//     inserted after the end of the text;
//   * it is not windowed: bitvectors are ceil(m/64) words wide;
//   * the M/S/D/I bitvectors are computed but not stored (there is no traceback).
//
// Differences from upstream: sequences must be ACGT (upper-cased on input). Upstream skips
// non-ACGT text characters and treats N in the pattern as a wildcard; the chip encodes a base
// in 2 bits and cannot represent N, so the tool rejects it.

#include "dump_common.h"

#define LVL_RESULT 0 // CASE, RESULT, END
#define LVL_WINDOW 1 // + TEXT, PATTERN, WIN, HIT/MISS
#define LVL_DC     3 // + PM, ITER, DC

// Returns the edit distance (0..k), or -1 if the pattern does not match within k errors.
static int filter(const char *name, const char *text, const char *pattern, int k, FILE *out, int level)
{
    int n = (int)strlen(text);
    int m = (int)strlen(pattern);
    int count = word_count(m);
    u64 msb = 1ULL << ((m - 1) % 64);

    u64 *pm = pattern_bitmasks(pattern, m, true);
    u64 *R = xmalloc((size_t)(k + 1) * (size_t)count * sizeof(u64));
    u64 *oldR = xmalloc((size_t)(k + 1) * (size_t)count * sizeof(u64));
    u64 *del = xmalloc((size_t)count * sizeof(u64));
    u64 *sub = xmalloc((size_t)count * sizeof(u64));
    u64 *ins = xmalloc((size_t)count * sizeof(u64));
    u64 *mat = xmalloc((size_t)count * sizeof(u64));
    u64 *ones = xmalloc((size_t)count * sizeof(u64));
    for (int x = 0; x < count; x++) ones[x] = ALL_ONES;

    // R[d] = ~0 << d over the whole multi-word vector.
    for (int x = 0; x < (k + 1) * count; x++) R[x] = ALL_ONES;
    for (int d = 1; d <= k; d++) {
        int zero_words = d / 64; // whole low words that become 0
        int ind = count - 1 - zero_words;
        for (int y = count - 1; y > ind && y >= 0; y--) R[d * count + y] = 0ULL;
        if (ind >= 0 && d % 64 != 0) R[d * count + ind] = ALL_ONES << (d % 64);
    }

    if (out) {
        fprintf(out, "GENASM_DUMP %s filter\n", DUMP_FORMAT_VERSION);
        fprintf(out, "CASE %s n=%d m=%d k=%d\n", name, n, m, k);
        if (level >= LVL_WINDOW) {
            fprintf(out, "TEXT %s\n", text);
            fprintf(out, "PATTERN %s\n", pattern);
            fprintf(out, "WIN 0 text_start=0 pat_start=0 n=%d m=%d k=%d words=%d\n", n, m, k, count);
        }
        if (level >= LVL_DC) {
            fprintf(out, "PM 0");
            put_field(out, "A", pm + 0 * count, count);
            put_field(out, "C", pm + 1 * count, count);
            put_field(out, "G", pm + 2 * count, count);
            put_field(out, "T", pm + 3 * count, count);
            fputc('\n', out);
        }
    }

    for (int i = n - 1; i >= 0; i--) {
        const u64 *cur = pm + base_index(text[i]) * count;

        memcpy(oldR, R, (size_t)(k + 1) * (size_t)count * sizeof(u64));
        if (out && level >= LVL_DC) fprintf(out, "ITER 0 %d c=%c\n", i, text[i]);

        shl1(R, oldR, count);
        for (int x = 0; x < count; x++) R[x] |= cur[x];
        if (out && level >= LVL_DC) {
            fprintf(out, "DC 0 %d 0", i);
            put_field(out, "R", R, count);
            put_field(out, "oldR", oldR, count);
            put_field(out, "M", R, count);
            put_field(out, "S", ones, count);
            put_field(out, "D", ones, count);
            put_field(out, "I", ones, count);
            fputc('\n', out);
        }

        for (int d = 1; d <= k; d++) {
            const u64 *oldR_dm1 = oldR + (d - 1) * count;
            const u64 *R_dm1 = R + (d - 1) * count;
            const u64 *oldR_d = oldR + d * count;
            u64       *R_d = R + d * count;

            memcpy(del, oldR_dm1, (size_t)count * sizeof(u64));
            shl1(sub, del, count);
            shl1(ins, R_dm1, count);
            shl1(mat, oldR_d, count);
            for (int x = 0; x < count; x++) mat[x] |= cur[x];
            for (int x = 0; x < count; x++) R_d[x] = del[x] & sub[x] & ins[x] & mat[x];

            if (out && level >= LVL_DC) {
                fprintf(out, "DC 0 %d %d", i, d);
                put_field(out, "R", R_d, count);
                put_field(out, "oldR", oldR_d, count);
                put_field(out, "M", mat, count);
                put_field(out, "S", sub, count);
                put_field(out, "D", del, count);
                put_field(out, "I", ins, count);
                fputc('\n', out);
            }
        }
    }

    int minError = -1;
    for (int t = 0; t <= k; t++) {
        if ((R[t * count] & msb) == 0) {
            minError = t;
            break;
        }
    }

    if (out) {
        if (level >= LVL_WINDOW) {
            if (minError >= 0) fprintf(out, "HIT 0 loc=0 ed=%d\n", minError);
            else               fprintf(out, "MISS 0\n");
        }
        if (minError >= 0) fprintf(out, "RESULT status=ok ed=%d\n", minError);
        else               fprintf(out, "RESULT status=no_alignment win=0\n");
        fprintf(out, "END\n");
    }

    free(ones);
    free(mat);
    free(ins);
    free(sub);
    free(del);
    free(oldR);
    free(R);
    free(pm);
    return minError;
}

static void check_inputs(char *text, char *pattern, int k, const char *where)
{
    int bad;
    if (!text[0] || !pattern[0]) die("%s: text and pattern must not be empty", where);
    if ((bad = normalize_seq(text, false)) >= 0)
        die("%s: text[%d] = '%c' is not one of ACGT", where, bad, text[bad]);
    if ((bad = normalize_seq(pattern, false)) >= 0)
        die("%s: pattern[%d] = '%c' is not one of ACGT", where, bad, pattern[bad]);
    if (k < 0) die("%s: k must be >= 0", where);
}

static void usage(FILE *f)
{
    fprintf(f,
        "usage:\n"
        "  genasm_filter_dump --text T --pattern P -k K [options]   one case\n"
        "  genasm_filter_dump --pairs FILE [options]                one case per line of a TSV\n"
        "options:\n"
        "  --level N        0 result, 1 +window summary, 3 +DC bitvectors (default 3)\n"
        "  --name NAME      case name, one case only (default 'case')\n"
        "  --out FILE       one case: dump file (default stdout)\n"
        "  --ref-format     one case: print upstream's output instead of a dump\n"
        "  --ref-out FILE   pairs: upstream-format output, each case preceded by '@ <id>'\n"
        "Upstream prints the edit distance, or 0 when there is no match within k (so 0 is\n"
        "ambiguous there). Dump format: docs/spec/dump_format.md\n");
}

int main(int argc, char **argv)
{
    const char *text_arg = NULL, *pattern_arg = NULL, *pairs = NULL, *out_path = NULL;
    const char *ref_out_path = NULL, *name = "case";
    int  k = -1, level = LVL_DC;
    bool ref_format = false, have_k = false;

    for (int i = 1; i < argc; i++) {
        const char *arg = argv[i];
        bool has_value = i + 1 < argc;
        if (!strcmp(arg, "-h") || !strcmp(arg, "--help")) {
            usage(stdout);
            return 0;
        } else if (!strcmp(arg, "--ref-format")) {
            ref_format = true;
        } else if (!has_value) {
            usage(stderr);
            die("option '%s' is unknown or needs a value", arg);
        } else if (!strcmp(arg, "--text")) {
            text_arg = argv[++i];
        } else if (!strcmp(arg, "--pattern")) {
            pattern_arg = argv[++i];
        } else if (!strcmp(arg, "--pairs")) {
            pairs = argv[++i];
        } else if (!strcmp(arg, "--out")) {
            out_path = argv[++i];
        } else if (!strcmp(arg, "--ref-out")) {
            ref_out_path = argv[++i];
        } else if (!strcmp(arg, "--name")) {
            name = argv[++i];
        } else if (!strcmp(arg, "-k")) {
            k = parse_int(argv[++i], "-k");
            have_k = true;
        } else if (!strcmp(arg, "--level")) {
            level = parse_int(argv[++i], "--level");
        } else {
            usage(stderr);
            die("unknown option '%s'", arg);
        }
    }
    if (level < 0 || level > 3) die("--level must be 0..3");

    if (pairs) {
        if (text_arg || pattern_arg || have_k || ref_format || out_path)
            die("--pairs cannot be combined with --text, --pattern, -k, --ref-format or --out");
        if (!ref_out_path) die("--pairs needs --ref-out");

        FILE *in = xfopen(pairs, "r");
        FILE *ref_out = xfopen(ref_out_path, "w");
        pair_reader_t r = {0};
        char where[64];
        while (next_pair(in, &r, pairs)) {
            snprintf(where, sizeof where, "line %ld", r.lineno);
            check_inputs(r.text, r.pattern, r.k, where);
            int ed = filter(r.id, r.text, r.pattern, r.k, NULL, 0);
            fprintf(ref_out, "@ %s\n%d\n", r.id, ed < 0 ? 0 : ed);
        }
        free(r.line);
        fclose(ref_out);
        fclose(in);
    } else {
        if (!text_arg || !pattern_arg || !have_k) {
            usage(stderr);
            die("need --text, --pattern and -k, or --pairs");
        }
        if (ref_out_path) die("--ref-out needs --pairs");

        char *text = xstrdup(text_arg);
        char *pattern = xstrdup(pattern_arg);
        check_inputs(text, pattern, k, "command line");

        if (ref_format) {
            int ed = filter(name, text, pattern, k, NULL, 0);
            printf("%d\n", ed < 0 ? 0 : ed);
        } else {
            FILE *out = out_path ? xfopen(out_path, "w") : stdout;
            filter(name, text, pattern, k, out, level);
            if (out_path) fclose(out);
        }
        free(pattern);
        free(text);
    }
    return 0;
}
