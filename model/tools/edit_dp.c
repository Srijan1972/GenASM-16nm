// model/tools/edit_dp.c -- textbook edit distance by dynamic programming, as an oracle that
// shares no code and no algorithm with GenASM (the role Edlib has in the execution plan;
// Edlib is not installed on the server).
//
//   edit_dp --pairs FILE          TSV: id, text, pattern, ... (the gen_pairs.py format)
//
// One output line per pair:  <id> TAB <prefix> TAB <global>
//   prefix  min over j of ED(pattern, text[0..j)): the whole pattern against the best prefix
//           of the text. The alignment starts at the first text character and may stop
//           anywhere in the text. This is Edlib's SHW mode, and what GenASM computes: a match
//           is only reported at text position 0 (docs/spec/dump_format.md section 6.5).
//   global  ED(pattern, text): both strings used completely (Edlib's NW mode).
// Unit costs for substitution, insertion and deletion (Wagner-Fischer, two rows, O(n*m) time).
// Sequences are compared as upper-case characters; nothing is assumed about the alphabet.

#include <ctype.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int min3(int a, int b, int c)
{
    int m = a < b ? a : b;
    return m < c ? m : c;
}

// Fills *prefix and *global for pattern p (length m) against text t (length n).
static void edit_distance(const char *t, int n, const char *p, int m, int *prefix, int *global)
{
    // row[j] = ED(p[0..i), t[0..j)) for the current i.
    int *prev = malloc((size_t)(n + 1) * sizeof(int));
    int *row = malloc((size_t)(n + 1) * sizeof(int));
    if (!prev || !row) {
        fprintf(stderr, "error: out of memory\n");
        exit(1);
    }
    for (int j = 0; j <= n; j++) prev[j] = j;
    for (int i = 1; i <= m; i++) {
        row[0] = i;
        for (int j = 1; j <= n; j++) {
            int same = toupper((unsigned char)p[i - 1]) == toupper((unsigned char)t[j - 1]);
            row[j] = min3(prev[j - 1] + (same ? 0 : 1), // match or substitution
                          prev[j] + 1,                  // pattern character without a text character
                          row[j - 1] + 1);              // text character without a pattern character
        }
        int *swap = prev;
        prev = row;
        row = swap;
    }
    int best = prev[0];
    for (int j = 1; j <= n; j++)
        if (prev[j] < best) best = prev[j];
    *prefix = best;
    *global = prev[n];
    free(prev);
    free(row);
}

int main(int argc, char **argv)
{
    if (argc != 3 || strcmp(argv[1], "--pairs") != 0) {
        fprintf(stderr, "usage: edit_dp --pairs FILE   (TSV: id, text, pattern, ...)\n");
        return 2;
    }
    FILE *f = fopen(argv[2], "r");
    if (!f) {
        perror(argv[2]);
        return 1;
    }
    char   *line = NULL;
    size_t  cap = 0;
    ssize_t len;
    long    lineno = 0;
    while ((len = getline(&line, &cap, f)) >= 0) {
        lineno++;
        while (len > 0 && (line[len - 1] == '\n' || line[len - 1] == '\r')) line[--len] = '\0';
        if (len == 0 || line[0] == '#') continue;
        char *save = NULL;
        char *id = strtok_r(line, "\t", &save);
        char *text = strtok_r(NULL, "\t", &save);
        char *pattern = strtok_r(NULL, "\t", &save);
        if (!id || !text || !pattern) {
            fprintf(stderr, "error: %s line %ld: need id, text and pattern\n", argv[2], lineno);
            return 1;
        }
        int prefix, global;
        edit_distance(text, (int)strlen(text), pattern, (int)strlen(pattern), &prefix, &global);
        printf("%s\t%d\t%d\n", id, prefix, global);
    }
    free(line);
    fclose(f);
    return 0;
}
