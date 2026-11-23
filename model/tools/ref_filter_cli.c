// model/tools/ref_filter_cli.c -- command-line front end for the unmodified upstream filter.
//
// Same idea as ref_cli.c, for model/genasm/genasm_filter.c. Its output is the reference that
// model/genasm_dump/genasm_filter_dump.c must reproduce.
//
//   ref_filter_cli --text T --pattern P -k K
//   ref_filter_cli --pairs FILE                TSV: id, text, pattern, k, ...
//
// Upstream prints the edit distance, or 0 if the pattern does not match within k errors.
// With --pairs, every case is preceded by a line "@ <id>".

#define main upstream_main
#include "../genasm/genasm_filter.c"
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
    int k = -1;

    for (int i = 1; i + 1 < argc; i += 2) {
        if (!strcmp(argv[i], "--text"))         text = argv[i + 1];
        else if (!strcmp(argv[i], "--pattern")) pattern = argv[i + 1];
        else if (!strcmp(argv[i], "--pairs"))   pairs = argv[i + 1];
        else if (!strcmp(argv[i], "-k"))        k = to_int(argv[i + 1]);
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
            genasm_filter(t, p, to_int(ks));
        }
        free(line);
        fclose(in);
        return 0;
    }

    if (!text || !pattern || k < 0) {
        fprintf(stderr, "usage: ref_filter_cli --text T --pattern P -k K | --pairs FILE\n");
        return 2;
    }
    genasm_filter(text, pattern, k);
    return 0;
}
