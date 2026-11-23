// model/tools/ref_cli.c -- command-line front end for the unmodified upstream aligner.
//
// Upstream's main() is hard-coded to one example. This file includes the upstream source as
// is (model/genasm is never edited, decision D-007), renames its main, and adds one that
// takes the inputs from the command line. Its output is the reference that
// model/genasm_dump/genasm_dump.c must reproduce.
//
//   ref_cli --text T --pattern P -k K [-W 64] [-O 24]
//   ref_cli --pairs FILE [-W 64] [-O 24]      TSV: id, text, pattern, k, ...
//
// With --pairs, every case is preceded by a line "@ <id>" and followed by an empty line
// (upstream prints "No alignment found!" without a newline).
//
// Upstream has undefined behavior when a CIGAR or MD string needs m+k characters or more (it
// overflows its char[m+k] buffers; common for patterns shorter than about 20 bases).
// genasm_dump lists those cases with --undef-out; do not feed them to this program.

#define main upstream_main
#include "../genasm/genasm_aligner_withDQ.c"
#undef main

#include <errno.h>

static int to_int(const char *s)
{
    char *end;
    errno = 0;
    long v = strtol(s, &end, 10);
    if (errno || end == s || *end != '\0') {
        fprintf(stderr, "error: '%s' is not an integer\n", s);
        exit(2);
    }
    return (int)v;
}

int main(int argc, char **argv)
{
    char *text = NULL, *pattern = NULL, *pairs = NULL;
    int k = -1, W = 64, O = 24;

    for (int i = 1; i + 1 < argc; i += 2) {
        if (!strcmp(argv[i], "--text"))         text = argv[i + 1];
        else if (!strcmp(argv[i], "--pattern")) pattern = argv[i + 1];
        else if (!strcmp(argv[i], "--pairs"))   pairs = argv[i + 1];
        else if (!strcmp(argv[i], "-k"))        k = to_int(argv[i + 1]);
        else if (!strcmp(argv[i], "-W"))        W = to_int(argv[i + 1]);
        else if (!strcmp(argv[i], "-O"))        O = to_int(argv[i + 1]);
        else {
            fprintf(stderr, "error: unknown option '%s'\n", argv[i]);
            return 2;
        }
    }

    if (pairs) {
        FILE *in = fopen(pairs, "r");
        if (!in) {
            fprintf(stderr, "error: cannot open %s\n", pairs);
            return 2;
        }
        char *line = NULL;
        size_t cap = 0;
        ssize_t len;
        while ((len = getline(&line, &cap, in)) >= 0) {
            while (len > 0 && (line[len - 1] == '\n' || line[len - 1] == '\r')) line[--len] = '\0';
            if (len == 0 || line[0] == '#') continue;
            char *save = NULL;
            char *id = strtok_r(line, "\t", &save);
            char *t = strtok_r(NULL, "\t", &save);
            char *p = strtok_r(NULL, "\t", &save);
            char *ks = strtok_r(NULL, "\t", &save);
            if (!id || !t || !p || !ks) {
                fprintf(stderr, "error: %s: expected id, text, pattern, k\n", pairs);
                return 2;
            }
            printf("@ %s\n", id);
            genasm_aligner(t, p, to_int(ks), W, O, 1, 4, 6, 1);
            printf("\n");
        }
        free(line);
        fclose(in);
        return 0;
    }

    if (!text || !pattern || k < 0) {
        fprintf(stderr, "usage: ref_cli --text T --pattern P -k K [-W 64] [-O 24] | --pairs FILE [-W 64] [-O 24]\n");
        return 2;
    }
    genasm_aligner(text, pattern, k, W, O, 1, 4, 6, 1);
    return 0;
}
