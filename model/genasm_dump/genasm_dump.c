// model/genasm_dump/genasm_dump.c -- instrumented GenASM aligner (golden model for the RTL).
//
// Same algorithm as upstream model/genasm/genasm_aligner_withDQ.c (GenASM-DC + GenASM-TB with
// the divide-and-conquer windows), restructured so that it can
//   * take its inputs from the command line or from a pairs file,
//   * write every intermediate value in the format of docs/spec/dump_format.md,
//   * stay well defined where upstream is not (see "Differences from upstream" below).
// model/tests checks that its results equal upstream's on random inputs (tools/ref_cli.c).
//
// Differences from upstream, none of which change a result that upstream defines:
//   1. CIGAR/MD strings are built with a growable buffer. Upstream appends with
//      sprintf(buf, "%s..", buf, ..) (overlapping arguments) into char[m+k] arrays, which
//      overflow when the strings need m+k characters or more. Such cases get
//      "WARN - upstream_buffer_overflow"; the result printed here is still the correct one.
//   2. Traceback checks two things upstream assumes: that the row it reads was written by DC
//      in the current window (upstream would read an earlier window's data or uninitialized
//      memory), and that at least one edge is a 0 (upstream would loop forever). Neither can
//      fail while DC and TB are consistent, because the path of zeros TB follows never leaves
//      the rows DC wrote. They are reported as status=tb_unwritten_row / tb_stuck and mean a
//      bug in this tool.
//   3. Sequences must be ACGT (either case; upper-cased on input). Upstream skips non-ACGT text
//      characters without writing their traceback row, and an N in the pattern matches nothing.
//      The chip encodes a base in 2 bits and cannot represent N, so the tool rejects it.
//   4. The traceback mask is not computed for curPattern = -1 (upstream shifts by -1 there and
//      never uses the value).

#include "dump_common.h"
#include "params.h"

#include <sys/stat.h>

// Scoring used for the "AS" field; the same values as upstream's main() and tools/ref_cli.c.
#define SCORE_M      1
#define SCORE_S      4
#define SCORE_OPEN   6
#define SCORE_EXTEND 1

// Record levels (--level): each level adds to the previous one.
#define LVL_RESULT 0 // CASE, RESULT, END
#define LVL_WINDOW 1 // + TEXT, PATTERN, WIN, HIT/MISS, CIGAR, NEXT, WARN
#define LVL_TB     2 // + TB
#define LVL_DC     3 // + PM, ITER, DC

typedef enum {
    ST_OK,
    ST_NO_ALIGNMENT,     // some window found no match within its error threshold
    ST_TB_UNWRITTEN_ROW, // internal check: traceback needed a row DC did not write
    ST_TB_STUCK          // internal check: no edge to follow
} status_t;

static const char *status_name(status_t s)
{
    switch (s) {
    case ST_OK:               return "ok";
    case ST_NO_ALIGNMENT:     return "no_alignment";
    case ST_TB_UNWRITTEN_ROW: return "tb_unwritten_row";
    default:                  return "tb_stuck";
    }
}

typedef struct {
    // Traceback output state, carried across windows (same variables as upstream).
    sb_t cigar;  // M, S, I, D
    sb_t cigar2; // M (match or substitution), I, D
    sb_t md;     // SAM MD tag
    int  charCount, charCount2, charCount3;
    char lastChar, lastChar2, lastChar3;
    bool isFirst;
    int  ed, countM, countS, countI, countD, countOpen, countExtend;

    status_t status;
    int      status_win;        // window in which a non-ok status arose
    int      windows;           // windows started
    int      text_end, pat_end; // text and pattern characters the alignment covers
    bool     upstream_overflow; // upstream's char[m+k] buffers would have overflowed
} aln_t;

static void aln_init(aln_t *a)
{
    memset(a, 0, sizeof *a);
    sb_init(&a->cigar);
    sb_init(&a->cigar2);
    sb_init(&a->md);
}

static void aln_reset(aln_t *a)
{
    sb_t c = a->cigar, c2 = a->cigar2, md = a->md;
    memset(a, 0, sizeof *a);
    a->cigar = c;
    a->cigar2 = c2;
    a->md = md;
    sb_reset(&a->cigar);
    sb_reset(&a->cigar2);
    sb_reset(&a->md);
    a->lastChar = a->lastChar2 = a->lastChar3 = '0';
    a->isFirst = true;
    a->status = ST_OK;
    a->status_win = -1;
}

static void aln_free(aln_t *a)
{
    sb_free(&a->cigar);
    sb_free(&a->cigar2);
    sb_free(&a->md);
}

// Appends one operation to the M/S/I/D CIGAR. `gap` operations (I, D) are also counted as a
// gap open or a gap extension.
static void cigar_push(aln_t *a, char op, bool gap)
{
    if (a->lastChar == op) {
        a->charCount += 1;
        if (gap) a->countExtend += 1;
    } else {
        if (!a->isFirst) sb_printf(&a->cigar, "%d%c", a->charCount, a->lastChar);
        a->charCount = 1;
        a->lastChar = op;
        if (gap) a->countOpen += 1;
    }
}

// Appends one operation to the M/I/D CIGAR (substitutions are written as M).
static void cigar2_push(aln_t *a, char op)
{
    if (a->lastChar2 == op) {
        a->charCount2 += 1;
    } else {
        if (!a->isFirst) sb_printf(&a->cigar2, "%d%c", a->charCount2, a->lastChar2);
        a->charCount2 = 1;
        a->lastChar2 = op;
    }
}

// Applies one traceback operation to the output state. `ref` is the text character the
// operation consumed (unused for I).
static void apply_op(aln_t *a, char op, char ref)
{
    switch (op) {
    case 'M':
        cigar_push(a, 'M', false);
        cigar2_push(a, 'M');
        if (a->lastChar3 == 'M') {
            a->charCount3 += 1;
        } else {
            a->charCount3 = 1;
            a->lastChar3 = 'M';
        }
        a->countM += 1;
        break;
    case 'S':
        cigar_push(a, 'S', false);
        cigar2_push(a, 'M');
        if (a->lastChar3 == 'M') sb_printf(&a->md, "%d%c", a->charCount3, ref);
        else                     sb_printf(&a->md, "%c", ref);
        a->lastChar3 = 'S';
        a->charCount3 = 0;
        a->countS += 1;
        a->ed += 1;
        break;
    case 'D':
        cigar_push(a, 'D', true);
        cigar2_push(a, 'D');
        if (a->lastChar3 == 'M')      sb_printf(&a->md, "%d^%c", a->charCount3, ref);
        else if (a->lastChar3 == 'D') sb_printf(&a->md, "%c", ref);
        else                          sb_printf(&a->md, "^%c", ref);
        a->lastChar3 = 'D';
        a->charCount3 = 0;
        a->countD += 1;
        a->ed += 1;
        break;
    default: // 'I'
        cigar_push(a, 'I', true);
        cigar2_push(a, 'I');
        a->countI += 1;
        a->ed += 1;
        break;
    }
}

// Run-length encodes a string of operations ("MMMSD" -> "3M1S1D"); "*" if it is empty.
static void put_rle(FILE *f, const char *ops)
{
    if (!ops[0]) {
        fputc('*', f);
        return;
    }
    for (size_t i = 0; ops[i];) {
        size_t j = i;
        while (ops[j] == ops[i]) j++;
        fprintf(f, "%zu%c", j - i, ops[i]);
        i = j;
    }
}

// Runs the windowed aligner on one (text, pattern) pair. Records go to `out` (may be NULL)
// up to `level`; the result is left in `a`.
static void align(const char *name, const char *text, const char *pattern, int k, int W, int O,
                  FILE *out, int level, aln_t *a)
{
    int n = (int)strlen(text);
    int m = (int)strlen(pattern);
    int kw = (W > k) ? k : W;  // per-window error threshold (upstream: newError)
    int cnt = word_count(W);   // words reserved per stored bitvector

    aln_reset(a);

    // Traceback matrix: tb[text index][error level][0=M,1=S,2=D,3=I][word]. As in upstream it
    // is allocated once and reused by every window; row_win[i] remembers which window wrote
    // row i last, so that a read of a row this window did not write can be detected.
    size_t stride_z = (size_t)cnt;
    size_t stride_d = 4 * stride_z;
    size_t stride_i = (size_t)(kw + 1) * stride_d;
    u64   *tb = xmalloc((size_t)W * stride_i * sizeof(u64));
    int   *row_win = xmalloc((size_t)W * sizeof(int));
    for (int i = 0; i < W; i++) row_win[i] = -1;

    u64 *R = xmalloc((size_t)(kw + 1) * (size_t)cnt * sizeof(u64));
    u64 *oldR = xmalloc((size_t)(kw + 1) * (size_t)cnt * sizeof(u64));
    u64 *del = xmalloc((size_t)cnt * sizeof(u64));
    u64 *sub = xmalloc((size_t)cnt * sizeof(u64));
    u64 *ins = xmalloc((size_t)cnt * sizeof(u64));
    u64 *mat = xmalloc((size_t)cnt * sizeof(u64));
    u64 *ones = xmalloc((size_t)cnt * sizeof(u64));
    for (int x = 0; x < cnt; x++) ones[x] = ALL_ONES;

    sb_t win_ops;
    sb_init(&win_ops);

    if (out) {
        fprintf(out, "GENASM_DUMP %s aligner\n", DUMP_FORMAT_VERSION);
        fprintf(out, "CASE %s n=%d m=%d k=%d W=%d O=%d\n", name, n, m, k, W, O);
        if (level >= LVL_WINDOW) {
            fprintf(out, "TEXT %s\n", text);
            fprintf(out, "PATTERN %s\n", pattern);
        }
    }

    int textCur = 0, patternCur = 0;
    int w = 0;

    while (patternCur < m && textCur < n) {
        int textEnd = (textCur + W > n) ? n : textCur + W;
        int patternEnd = (patternCur + W > m) ? m : patternCur + W;
        int n_sub = textEnd - textCur;
        int m_sub = patternEnd - patternCur;
        const char *subText = text + textCur;
        int count = word_count(m_sub);
        u64 msb = 1ULL << ((m_sub - 1) % 64); // bit of the first pattern character, in word 0

        a->windows = w + 1;

        char *subPattern = xmalloc((size_t)m_sub + 1);
        memcpy(subPattern, pattern + patternCur, (size_t)m_sub);
        subPattern[m_sub] = '\0';
        u64 *pm = pattern_bitmasks(subPattern, m_sub, false);
        free(subPattern);

        if (out && level >= LVL_WINDOW)
            fprintf(out, "WIN %d text_start=%d pat_start=%d n=%d m=%d k=%d words=%d\n",
                    w, textCur, patternCur, n_sub, m_sub, kw, count);
        if (out && level >= LVL_DC) {
            fprintf(out, "PM %d", w);
            put_field(out, "A", pm + 0 * count, count);
            put_field(out, "C", pm + 1 * count, count);
            put_field(out, "G", pm + 2 * count, count);
            put_field(out, "T", pm + 3 * count, count);
            fputc('\n', out);
        }

        // ---------------------------------------------------------------- GenASM-DC
        for (int x = 0; x < (kw + 1) * count; x++) R[x] = ALL_ONES;

        for (int i = n_sub - 1; i >= 0; i--) {
            const u64 *cur = pm + base_index(subText[i]) * count;
            u64 *row = tb + (size_t)i * stride_i;

            memcpy(oldR, R, (size_t)(kw + 1) * (size_t)count * sizeof(u64));
            row_win[i] = w;

            if (out && level >= LVL_DC) fprintf(out, "ITER %d %d c=%c\n", w, i, subText[i]);

            // d = 0: exact match only. R[0] = (oldR[0] << 1) | PM
            shl1(R, oldR, count);
            for (int x = 0; x < count; x++) R[x] |= cur[x];
            for (int x = 0; x < count; x++) {
                row[0 * stride_z + x] = R[x];
                row[1 * stride_z + x] = ALL_ONES;
                row[2 * stride_z + x] = ALL_ONES;
                row[3 * stride_z + x] = ALL_ONES;
            }
            if (out && level >= LVL_DC) {
                fprintf(out, "DC %d %d 0", w, i);
                put_field(out, "R", R, count);
                put_field(out, "oldR", oldR, count);
                put_field(out, "M", R, count);
                put_field(out, "S", ones, count);
                put_field(out, "D", ones, count);
                put_field(out, "I", ones, count);
                fputc('\n', out);
            }

            for (int d = 1; d <= kw; d++) {
                const u64 *oldR_dm1 = oldR + (d - 1) * count;
                const u64 *R_dm1 = R + (d - 1) * count;
                const u64 *oldR_d = oldR + d * count;
                u64       *R_d = R + d * count;

                memcpy(del, oldR_dm1, (size_t)count * sizeof(u64)); // D = oldR[d-1]
                shl1(sub, del, count);                              // S = oldR[d-1] << 1
                shl1(ins, R_dm1, count);                            // I = R[d-1] << 1
                shl1(mat, oldR_d, count);                           // M = (oldR[d] << 1) | PM
                for (int x = 0; x < count; x++) mat[x] |= cur[x];
                for (int x = 0; x < count; x++) R_d[x] = del[x] & sub[x] & ins[x] & mat[x];

                u64 *e = row + (size_t)d * stride_d;
                for (int x = 0; x < count; x++) {
                    e[0 * stride_z + x] = mat[x];
                    e[1 * stride_z + x] = sub[x];
                    e[2 * stride_z + x] = del[x];
                    e[3 * stride_z + x] = ins[x];
                }
                if (out && level >= LVL_DC) {
                    fprintf(out, "DC %d %d %d", w, i, d);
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
        free(pm);

        // Smallest error level whose R has a 0 at the first pattern character: the whole
        // sub-pattern matches the sub-text starting at its first character.
        int minError = -1;
        for (int t = 0; t <= kw; t++) {
            if ((R[t * count] & msb) == 0) {
                minError = t;
                break;
            }
        }
        if (minError < 0) {
            if (out && level >= LVL_WINDOW) fprintf(out, "MISS %d\n", w);
            a->status = ST_NO_ALIGNMENT;
            a->status_win = w;
            break;
        }
        if (out && level >= LVL_WINDOW) fprintf(out, "HIT %d loc=0 ed=%d\n", w, minError);

        // ---------------------------------------------------------------- GenASM-TB
        int curPattern = m_sub - 1;
        int curText = 0;
        int curError = minError;
        int textConsumed = 0, patternConsumed = 0;
        int step = 0;
        u64 mask = msb;

        sb_reset(&win_ops);

        while (textConsumed < (W - O) && patternConsumed < (W - O) && curPattern >= 0 && curError >= 0) {
            if (row_win[curText] != w) {
                a->status = ST_TB_UNWRITTEN_ROW;
                a->status_win = w;
                break;
            }

            int ind = count - (curPattern / 64) - 1;
            const u64 *e = tb + (size_t)curText * stride_i + (size_t)curError * stride_d;
            bool zM = (e[0 * stride_z + ind] & mask) == 0;
            bool zS = (e[1 * stride_z + ind] & mask) == 0;
            bool zD = (e[2 * stride_z + ind] & mask) == 0;
            bool zI = (e[3 * stride_z + ind] & mask) == 0;

            // Fixed priority: extend an open gap first (affine), then M, S, D, I.
            char op;
            if (a->lastChar == 'I' && zI)      op = 'I';
            else if (a->lastChar == 'D' && zD) op = 'D';
            else if (zM)                       op = 'M';
            else if (zS)                       op = 'S';
            else if (zD)                       op = 'D';
            else if (zI)                       op = 'I';
            else {
                a->status = ST_TB_STUCK;
                a->status_win = w;
                break;
            }

            if (out && level >= LVL_TB)
                fprintf(out, "TB %d %d patternI=%d textI=%d curError=%d op=%c\n",
                        w, step, curPattern, curText, curError, op);

            bool takesText = (op != 'I');
            bool takesPattern = (op != 'D');
            if (takesText) {
                curText += 1;
                textConsumed += 1;
            }
            if (takesPattern) {
                curPattern -= 1;
                patternConsumed += 1;
            }
            if (op != 'M') curError -= 1;
            if (curPattern >= 0) mask = 1ULL << (curPattern % 64);

            apply_op(a, op, takesText ? subText[curText - 1] : '\0');
            sb_printf(&win_ops, "%c", op);
            a->isFirst = false;
            step++;
        }

        if (out && level >= LVL_WINDOW) {
            fprintf(out, "CIGAR %d ", w);
            put_rle(out, win_ops.s);
            fputc('\n', out);
        }
        if (a->status != ST_OK) break;
        if (out && level >= LVL_WINDOW)
            fprintf(out, "NEXT %d text_consumed=%d pat_consumed=%d\n", w, textConsumed, patternConsumed);

        textCur += textConsumed;
        patternCur += patternConsumed;
        w++;
    }
    a->text_end = textCur;
    a->pat_end = patternCur;

    // Close the last run of each string (upstream does this even if no operation was emitted).
    sb_printf(&a->cigar, "%d%c", a->charCount, a->lastChar);
    sb_printf(&a->cigar2, "%d%c", a->charCount2, a->lastChar2);
    if (a->lastChar3 == 'M') sb_printf(&a->md, "%d", a->charCount3);

    size_t upstream_buf = (size_t)m + (size_t)k; // upstream: char CIGARstr[m+k], CIGARstr2[m+k], MD[m+k]
    a->upstream_overflow = a->status == ST_OK
        && (a->cigar.len >= upstream_buf || a->cigar2.len >= upstream_buf || a->md.len >= upstream_buf);

    if (out) {
        if (a->upstream_overflow && level >= LVL_WINDOW) fprintf(out, "WARN - upstream_buffer_overflow\n");
        if (a->status == ST_OK) {
            int score = a->countM * SCORE_M - a->countS * SCORE_S
                      - a->countOpen * (SCORE_OPEN + SCORE_EXTEND) - a->countExtend * SCORE_EXTEND;
            fprintf(out, "RESULT status=ok ed=%d score=%d cigar=%s cigar2=%s md=%s text_end=%d pat_end=%d nM=%d nS=%d nI=%d nD=%d nOpen=%d nExt=%d\n",
                    a->ed, score, a->cigar.s, a->cigar2.s, a->md.len ? a->md.s : "*", a->text_end, a->pat_end,
                    a->countM, a->countS, a->countI, a->countD, a->countOpen, a->countExtend);
        } else {
            fprintf(out, "RESULT status=%s win=%d\n", status_name(a->status), a->status_win);
        }
        fprintf(out, "END\n");
    }

    sb_free(&win_ops);
    free(ones);
    free(mat);
    free(ins);
    free(sub);
    free(del);
    free(oldR);
    free(R);
    free(row_win);
    free(tb);
}

// True if upstream's behavior on this case is undefined, so its output cannot be a reference.
static const char *undefined_reason(const aln_t *a)
{
    if (a->status == ST_TB_UNWRITTEN_ROW) return "tb_unwritten_row";
    if (a->status == ST_TB_STUCK)         return "tb_stuck";
    if (a->upstream_overflow)             return "upstream_buffer_overflow";
    return NULL;
}

// Prints the result exactly as upstream genasm_aligner_withDQ.c prints it.
static void put_ref_format(FILE *f, const aln_t *a)
{
    if (a->status == ST_NO_ALIGNMENT) {
        fprintf(f, "No alignment found!\t");
        return;
    }
    int score = a->countM * SCORE_M - a->countS * SCORE_S
              - a->countOpen * (SCORE_OPEN + SCORE_EXTEND) - a->countExtend * SCORE_EXTEND;
    fprintf(f, "ED:%d\tAS:%d\t%s\t%s\t%s\n", a->ed, score, a->cigar.s, a->cigar2.s, a->md.s);
    fprintf(f, "#M:%d\t#S:%d\t#O:%d\t#E:%d\n", a->countM, a->countS, a->countOpen, a->countExtend);
}

static void check_inputs(char *text, char *pattern, int k, int W, int O, const char *where)
{
    int bad;
    if (!text[0] || !pattern[0]) die("%s: text and pattern must not be empty", where);
    if ((bad = normalize_seq(text, false)) >= 0)
        die("%s: text[%d] = '%c' is not one of ACGT", where, bad, text[bad]);
    if ((bad = normalize_seq(pattern, false)) >= 0)
        die("%s: pattern[%d] = '%c' is not one of ACGT", where, bad, pattern[bad]);
    if (k < 0) die("%s: k must be >= 0", where);
    if (W < 1) die("%s: W must be >= 1", where);
    if (O < 0 || O >= W) die("%s: O must satisfy 0 <= O < W", where);
}

static void check_name(const char *name, const char *where)
{
    if (!name[0]) die("%s: empty case name", where);
    for (const char *p = name; *p; p++)
        if (!(isalnum((unsigned char)*p) || *p == '_' || *p == '-' || *p == '.'))
            die("%s: case name '%s' may only contain letters, digits, '_', '-' and '.'", where, name);
    if (name[0] == '.') die("%s: case name '%s' must not start with '.'", where, name);
}

static void usage(FILE *f)
{
    fprintf(f,
        "usage:\n"
        "  genasm_dump --text T --pattern P -k K [options]          one case\n"
        "  genasm_dump --pairs FILE [options]                       one case per line of a TSV\n"
        "                                                           (id, text, pattern, k, ...)\n"
        "options:\n"
        "  -W N              window size                            (default %d)\n"
        "  -O N              window overlap                         (default %d)\n"
        "  --level N         0 result, 1 +windows, 2 +traceback steps, 3 +DC bitvectors (default 3)\n"
        "  --name NAME       case name, one case only               (default 'case')\n"
        "  --out PATH        one case: dump file (default stdout);\n"
        "                    pairs: directory for <id>.dump and index.tsv\n"
        "  --ref-format      one case: print upstream's output instead of a dump\n"
        "  --ref-out FILE    pairs: upstream-format output of every case upstream defines,\n"
        "                    each preceded by a line '@ <id>' and followed by an empty line\n"
        "  --undef-out FILE  pairs: '<id><TAB><reason>' for every case upstream does not define\n"
        "Dump format: docs/spec/dump_format.md\n",
        GENASM_W, GENASM_O);
}

int main(int argc, char **argv)
{
    const char *text_arg = NULL, *pattern_arg = NULL, *pairs = NULL, *out_path = NULL;
    const char *ref_out_path = NULL, *undef_out_path = NULL, *name = "case";
    int  k = -1, W = GENASM_W, O = GENASM_O, level = LVL_DC;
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
        } else if (!strcmp(arg, "--undef-out")) {
            undef_out_path = argv[++i];
        } else if (!strcmp(arg, "--name")) {
            name = argv[++i];
        } else if (!strcmp(arg, "-k")) {
            k = parse_int(argv[++i], "-k");
            have_k = true;
        } else if (!strcmp(arg, "-W")) {
            W = parse_int(argv[++i], "-W");
        } else if (!strcmp(arg, "-O")) {
            O = parse_int(argv[++i], "-O");
        } else if (!strcmp(arg, "--level")) {
            level = parse_int(argv[++i], "--level");
        } else {
            usage(stderr);
            die("unknown option '%s'", arg);
        }
    }
    if (level < LVL_RESULT || level > LVL_DC) die("--level must be 0..3");

    aln_t a;
    aln_init(&a);

    if (pairs) {
        if (text_arg || pattern_arg || have_k || ref_format)
            die("--pairs cannot be combined with --text, --pattern, -k or --ref-format");

        FILE *in = xfopen(pairs, "r");
        FILE *ref_out = ref_out_path ? xfopen(ref_out_path, "w") : NULL;
        FILE *undef_out = undef_out_path ? xfopen(undef_out_path, "w") : NULL;
        FILE *index = NULL;
        sb_t  path;
        sb_init(&path);

        if (out_path) {
            if (mkdir(out_path, 0777) != 0 && errno != EEXIST)
                die("cannot create directory %s: %s", out_path, strerror(errno));
            sb_printf(&path, "%s/index.tsv", out_path);
            index = xfopen(path.s, "w");
            fprintf(index, "#id\tfile\tstatus\ted\twindows\n");
        }

        pair_reader_t r = {0};
        long cases = 0, undefined = 0;
        while (next_pair(in, &r, pairs)) {
            sb_reset(&path);
            sb_printf(&path, "%s:%ld", pairs, r.lineno);
            char *where = xstrdup(path.s);
            check_name(r.id, where);
            check_inputs(r.text, r.pattern, r.k, W, O, where);
            free(where);

            FILE *out = NULL;
            if (out_path) {
                sb_reset(&path);
                sb_printf(&path, "%s/%s.dump", out_path, r.id);
                out = xfopen(path.s, "w");
            }
            align(r.id, r.text, r.pattern, r.k, W, O, out, level, &a);
            if (out) fclose(out);

            const char *why = undefined_reason(&a);
            if (index) {
                fprintf(index, "%s\t%s.dump\t%s\t", r.id, r.id, status_name(a.status));
                if (a.status == ST_OK) fprintf(index, "%d", a.ed);
                else                   fprintf(index, "-");
                fprintf(index, "\t%d\n", a.windows);
            }
            if (why) {
                undefined++;
                if (undef_out) fprintf(undef_out, "%s\t%s\n", r.id, why);
            } else if (ref_out) {
                fprintf(ref_out, "@ %s\n", r.id);
                put_ref_format(ref_out, &a);
                fprintf(ref_out, "\n");
            }
            cases++;
        }
        free(r.line);
        sb_free(&path);
        if (index) fclose(index);
        if (undef_out) fclose(undef_out);
        if (ref_out) fclose(ref_out);
        fclose(in);
        fprintf(stderr, "genasm_dump: %ld cases, %ld not defined by upstream\n", cases, undefined);
    } else {
        if (!text_arg || !pattern_arg || !have_k) {
            usage(stderr);
            die("need --text, --pattern and -k, or --pairs");
        }
        if (ref_out_path || undef_out_path) die("--ref-out and --undef-out need --pairs");

        char *text = xstrdup(text_arg);
        char *pattern = xstrdup(pattern_arg);
        check_name(name, "--name");
        check_inputs(text, pattern, k, W, O, "command line");

        if (ref_format) {
            align(name, text, pattern, k, W, O, NULL, level, &a);
            const char *why = undefined_reason(&a);
            if (why) {
                fprintf(stderr, "genasm_dump: upstream does not define this case (%s)\n", why);
                return 3;
            }
            put_ref_format(stdout, &a);
        } else {
            FILE *out = out_path ? xfopen(out_path, "w") : stdout;
            align(name, text, pattern, k, W, O, out, level, &a);
            if (out_path) fclose(out);
        }
        free(pattern);
        free(text);
    }

    aln_free(&a);
    return 0;
}
