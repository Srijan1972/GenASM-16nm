# Golden-model dump format

| | |
|---|---|
| Version | 1.0, frozen 2026-11-28 (approved by Srijan, M0 task L-2). Changes need a `docs/decisions.md` entry. Added 2026-12-11 without changing any record or hex layout: the results-only note in §5, the D-012 note in §6 item 2, and §6 item 9 |
| Owner | Lixuan |
| Written by | `genasm_dump`, `genasm_filter_dump` (`model/genasm_dump/`, built by `make model`) |
| Read by | `model/tools/genasm_dumpfile.py` (reference parser), `check_dump.py`, `dump2hex.py`, the testbenches |

A dump is the record of one run of the C model: every bitvector GenASM-DC computes, every step
GenASM-TB takes, and the result. It is the contract between the model and the RTL testbenches.
The RTL is correct when it reproduces these values.

The model is the upstream GenASM C code (`model/genasm`, never edited). The dump tools are
instrumented rewrites of it; `make model-test` checks that they give upstream's results on
14,000 random pairs and the paper's Figure 3 and Figure 6 values. Where upstream and the paper
disagree, **the C code is the reference** (section 6).

## 1. Producing a dump

```sh
make model
B=runs/model/bin

# one case
$B/genasm_dump --text CGTGA --pattern CTGA -k 1 --name fig3 --out fig3.dump

# many cases: pairs.tsv has the columns id, text, pattern, k (gen_pairs.py writes it)
python3 -I model/tools/gen_pairs.py --count 100 --len 100:250 --error 0.05 --seed 1 --out pairs.tsv
$B/genasm_dump --pairs pairs.tsv --out dumps/          # dumps/<id>.dump and dumps/index.tsv

# check dumps against an independent Python re-computation, then convert for $readmemh
python3 -I model/tools/check_dump.py dumps/*.dump
python3 -I model/tools/dump2hex.py --out hex/ dumps/*.dump
```

`-W` and `-O` default to the values of `rtl/pkg/genasm_pkg.sv` (64 and 24). `--level` limits
what is written: 0 = result only, 1 = + per-window summary, 2 = + traceback steps,
3 = + DC bitvectors (default). A level-3 dump has `n_w × (k_w + 1)` DC lines per window, about
0.5 MB per window at k = 64, so use lower levels for long reads when the bitvectors aren't needed.

File naming: `<case>.dump`, where `<case>` is the case name (`--name`, or the `id` column).
Names may contain letters, digits, `_`, `-` and `.`.

## 2. Conventions

- Plain ASCII, one record per line, fields separated by single spaces, `\n` line ends.
  A record is a keyword, positional integers, then `key=value` fields in a fixed order.
- Records are keyed by **(window, text index i, error level d)**, never by clock cycle. The
  testbench scoreboard maps the hardware's systolic schedule onto (i, d).
- **Bitvectors** are hexadecimal, 16 digits per 64-bit word, most-significant word first, no
  prefix. With W ≤ 64 (the hardware) a bitvector is exactly one word.
- **Bit order.** Bit j of a bitvector (j = 0 is the LSB) belongs to pattern character
  `m_w − 1 − j` of the window's sub-pattern: the last pattern character is bit 0, the first is
  bit `m_w − 1`. A **0** means "match"; all ones means "nothing matches".
- **Bits above `m_w − 1`** (when the sub-pattern is shorter than the word) are not masked. They
  hold what the 64-bit shift/AND/OR operations produce and are part of the reference: hardware
  that does the same operations on 64-bit words reproduces all 64 bits.
- **Text index i** counts from the start of the window's sub-text. DC processes the text
  backwards, so records appear with i descending from `n_w − 1` to 0.
- Sequences are upper-case `ACGT` only (section 6.4).

## 3. Records

A file contains these records, in this order. `<w>` is the window index, from 0.

```
GENASM_DUMP 1.0 aligner
CASE <name> n=<text_len> m=<pattern_len> k=<k> W=<W> O=<O>
TEXT <text>
PATTERN <pattern>
  -- then, per window --
WIN <w> text_start=<t0> pat_start=<p0> n=<n_w> m=<m_w> k=<k_w> words=<words>
PM <w> A=<hex> C=<hex> G=<hex> T=<hex>
  -- per text index i = n_w-1 .. 0 --
ITER <w> <i> c=<base>
DC <w> <i> <d> R=<hex> oldR=<hex> M=<hex> S=<hex> D=<hex> I=<hex>      (d = 0 .. k_w)
  -- end of DC --
HIT <w> loc=0 ed=<d>            or      MISS <w>
TB <w> <step> patternI=<x> textI=<y> curError=<z> op=<M|S|D|I>         (step = 0, 1, ..)
CIGAR <w> <cigar>
NEXT <w> text_consumed=<tc> pat_consumed=<pc>
  -- after the last window --
WARN - <code>
RESULT status=ok ed=<ed> score=<as> cigar=<c> cigar2=<c2> md=<md> text_end=<te> pat_end=<pe> nM=<> nS=<> nI=<> nD=<> nOpen=<> nExt=<>
END
```

| Record | Level | Meaning |
|---|---|---|
| `GENASM_DUMP` | 0 | Format version and tool: `aligner` or `filter`. Always the first line. |
| `CASE` | 0 | Case name and inputs. The filter has no `W` and `O`. |
| `TEXT`, `PATTERN` | 1 | The full sequences. |
| `WIN` | 1 | Window `w` covers `text[t0 .. t0+n_w)` and `pattern[p0 .. p0+m_w)`. `n_w = min(W, n − t0)`, `m_w = min(W, m − p0)`, `k_w = min(k, W)`, `words = ceil(m_w / 64)`. |
| `PM` | 3 | The window's four pattern bitmasks. Bit j of `A` is 0 iff sub-pattern character `m_w−1−j` is `A`. |
| `ITER` | 3 | Text iteration i starts; `c` is sub-text character i, so the iteration uses bitmask `PM[c]`. |
| `DC` | 3 | Error level d of text iteration i. See 3.1. |
| `HIT` | 1 | DC found the sub-pattern with `ed` errors: the smallest d whose final `R[d]` (after i = 0) has a 0 at bit `m_w − 1`. `loc` is always 0 (section 6.5). |
| `MISS` | 1 | No `R[d]`, d ≤ k_w, has that 0. The alignment is abandoned; `RESULT status=no_alignment` follows. |
| `TB` | 2 | One traceback step. See 3.2. |
| `CIGAR` | 1 | The steps of this window, run-length encoded with M, S, D, I (`*` if none). Runs are not merged across windows here; they are in `RESULT`. |
| `NEXT` | 1 | Text and pattern characters this window's traceback consumed. The next window starts at `t0 + tc`, `p0 + pc`. |
| `WARN` | 1 | `<w>` or `-` (whole case), then a code. See section 6.3. |
| `RESULT` | 0 | See 3.3. |
| `END` | 0 | Always the last line. A file without it is truncated. |

### 3.1 DC

For text iteration i, with `oldR[d]` the value of `R[d]` after iteration i+1 (all ones before
the first iteration) and `PM = PM[c]`:

```
d = 0:   M = (oldR[0] << 1) | PM        S = D = I = all ones        R[0] = M
d > 0:   D = oldR[d-1]
         S = oldR[d-1] << 1
         I = R[d-1] << 1                (R[d-1] of this same iteration)
         M = (oldR[d] << 1) | PM
         R[d] = D & S & I & M
```

`R` and `oldR` in the record are `R[d]` and `oldR[d]`. `M`, `S`, `D`, `I` are what upstream
stores in `tracebackMatrix[i][d][0..3]`, in the order **0 = M, 1 = S, 2 = D, 3 = I**. The
hardware stores only M, I and D per PE and recovers S as `D << 1`; the dump gives S anyway so
the recovered value can be checked.

### 3.2 TB

Traceback starts at `patternI = m_w − 1`, `textI = 0`, `curError = ed` from `HIT`. A `TB` record
gives the three indices **before** the step and the operation chosen. With
`bit(X) = X[textI][curError] bit patternI` and `prev` the previous operation of the whole
alignment (carried across windows, none at the very start), the first true line wins:

| # | Condition | op | patternI | textI | curError |
|---|---|---|---|---|---|
| 1 | `prev = I` and `bit(I) = 0` | I | −1 | | −1 |
| 2 | `prev = D` and `bit(D) = 0` | D | | +1 | −1 |
| 3 | `bit(M) = 0` | M | −1 | +1 | |
| 4 | `bit(S) = 0` | S | −1 | +1 | −1 |
| 5 | `bit(D) = 0` | D | | +1 | −1 |
| 6 | `bit(I) = 0` | I | −1 | | −1 |

M, S, D consume a text character; M, S, I consume a pattern character. The window's traceback
stops when it has consumed `W − O` text characters, or `W − O` pattern characters, or
`patternI < 0`. Op codes in the hex files: M = 0, S = 1, D = 2, I = 3.

### 3.3 RESULT

`status=ok`:

| Field | Meaning |
|---|---|
| `ed` | Edit distance of the reported alignment: the number of S, D and I steps. |
| `cigar` | All steps, run-length encoded, with M, S, D, I. Upstream's first CIGAR string. |
| `cigar2` | The same with S written as M (the SAM convention). Upstream's second string. |
| `md` | SAM MD tag; `*` if empty. |
| `text_end`, `pat_end` | Text and pattern characters the alignment covers. `pat_end < m` when the text ran out first. |
| `score` | Alignment score with match +1, substitution −4, gap open −6, gap extend −1 (upstream's `AS`). |
| `nM`, `nS`, `nI`, `nD` | Number of steps of each kind. |
| `nOpen`, `nExt` | Gap runs opened and gap steps that extend a run. |

Other statuses have only `win=<w>`, the window where it happened:
`no_alignment` (a window's DC found no match within `k_w`; upstream prints
"No alignment found!") and `tb_unwritten_row` / `tb_stuck` (internal consistency checks of the
dump tool; they cannot occur and mean a tool bug).

### 3.4 Filter dumps

`genasm_filter_dump` writes the same records for upstream's `genasm_filter.c`: one window (`WIN 0`)
that covers the whole text and pattern, `PM`, `ITER`, `DC`, then `HIT`/`MISS`,
`RESULT status=ok ed=<d>` or `RESULT status=no_alignment win=0`, and `END`. There are no `TB`,
`CIGAR` or `NEXT` records. The DC equations are those of 3.1 with one difference: `R[d]` starts
as `all ones << d`, not all ones (section 6.2).

## 4. Example

`genasm_dump --text CGTGA --pattern CTGA -k 1` (the paper's Figure 3; the paper prints the low
4 bits). Committed as `model/tests/golden/fig3.dump`.

```
GENASM_DUMP 1.0 aligner
CASE fig3 n=5 m=4 k=1 W=64 O=24
TEXT CGTGA
PATTERN CTGA
WIN 0 text_start=0 pat_start=0 n=5 m=4 k=1 words=1
PM 0 A=fffffffffffffffe C=fffffffffffffff7 G=fffffffffffffffd T=fffffffffffffffb
ITER 0 4 c=A
DC 0 4 0 R=fffffffffffffffe oldR=ffffffffffffffff M=fffffffffffffffe S=ffffffffffffffff D=ffffffffffffffff I=ffffffffffffffff
DC 0 4 1 R=fffffffffffffffc oldR=ffffffffffffffff M=fffffffffffffffe S=fffffffffffffffe D=ffffffffffffffff I=fffffffffffffffc
...
ITER 0 0 c=C
DC 0 0 0 R=ffffffffffffffff oldR=ffffffffffffffff M=ffffffffffffffff S=ffffffffffffffff D=ffffffffffffffff I=ffffffffffffffff
DC 0 0 1 R=fffffffffffffff6 oldR=fffffffffffffff0 M=fffffffffffffff7 S=fffffffffffffffe D=ffffffffffffffff I=fffffffffffffffe
HIT 0 loc=0 ed=1
TB 0 0 patternI=3 textI=0 curError=1 op=M
TB 0 1 patternI=2 textI=1 curError=1 op=D
TB 0 2 patternI=2 textI=2 curError=0 op=M
TB 0 3 patternI=1 textI=3 curError=0 op=M
TB 0 4 patternI=0 textI=4 curError=0 op=M
CIGAR 0 1M1D3M
NEXT 0 text_consumed=5 pat_consumed=4
WARN - upstream_buffer_overflow
RESULT status=ok ed=1 score=-3 cigar=1M1D3M cigar2=1M1D3M md=1^G3 text_end=5 pat_end=4 nM=4 nS=0 nI=0 nD=1 nOpen=1 nExt=0
END
```

## 5. Hex files (`dump2hex.py`)

`dump2hex.py --out DIR a.dump b.dump ...` writes one directory per case, plus `DIR/index.txt`
(one case name per line, for `$fscanf`) and `DIR/index.tsv` (names and record counts, for
people). Every `.hex` file has one hexadecimal word per line and loads with `$readmemh`. Fields
are listed most-significant first. Only level-3 dumps with one-word bitvectors (W ≤ 64) convert.

| File | Lines | Word | Fields |
|---|---|---|---|
| `case.hex` | 11 | 32 | in order: `n`, `m`, `k`, `W`, `O`, number of windows, number of DC records, number of TB steps, status (0 ok, 1 no_alignment), `ed` (`ffffffff` if not ok), kind (0 aligner, 1 filter) |
| `text.hex`, `pattern.hex` | n, m | 2 | one base per line: A = 0, C = 1, G = 2, T = 3 |
| `win.hex` | windows | 256 | 8 × 32 bits: `text_start`, `pat_start`, `n_w`, `m_w`, `k_w`, hit `ed`, `text_consumed`, `pat_consumed` (`ffffffff` = none) |
| `pm.hex` | windows | 256 | 4 × 64 bits: `PM[A]`, `PM[C]`, `PM[G]`, `PM[T]` |
| `dc.hex` | DC records | 448 | `w`[16], `i`[16], `d`[16], 0[16], then `R`, `oldR`, `M`, `S`, `D`, `I` (64 each), in dump order |
| `tb.hex` | TB steps | 96 | `w`[16], `step`[16], `patternI`[16], `textI`[16], `curError`[16], 0[12], `op`[4] |
| `result.txt` | 1 | – | the `RESULT` fields as text, for people |

**Results-only vectors.** `dump2hex.py --results-only` also accepts dumps written with
`--level 1` or `2`. It writes the same files with the same layout, but `dc.hex` and `tb.hex` are
empty, `case.hex` says 0 DC records and 0 traceback steps, and a window's line in `pm.hex` is
all `x` if the dump has no `PM` record. The chip-level tests use them: they compare results
only, and a level-3 dump of a 16384-base text would be hundreds of megabytes.

## 6. What the model does that the paper doesn't say

Found while instrumenting the C code. Each one changes what the RTL has to do, so they are
listed here for the spec freeze (E-3).

1. **Traceback priority: the C code and the paper differ.** Algorithm 2 in the paper tries an
   insertion-open before a deletion-open. The C code tries the deletion first (table in 3.2,
   lines 5 and 6). The dumps follow the C code, since the proposal promises bit-exact agreement
   with the software.
2. **The filter and the aligner run different DCs.** `genasm_filter.c` starts `R[d]` at
   `all ones << d` (up to d pattern characters may hang over the end of the text) and is not
   windowed: for m > 64 its bitvectors are multi-word. The aligner starts every `R[d]` at all
   ones and works on windows of W. **Open question for M1 (Srijan):** which one is the filter
   chip, the first window of the aligner's DC, or `genasm_filter.c` limited to m ≤ 64? Both
   dump tools exist; the testbench needs to know which to compare with.
   **Decided (D-012, 2026-12-11):** both, chosen per task. A FILTER task is compared with
   `genasm_filter_dump` (m ≤ 64, n ≤ 16384), a WINDOW task with window 0 of `genasm_dump`
   (n and m ≤ 64). The two differ in their results only in the case of item 9.
3. **Upstream overflows its output buffers.** The CIGAR and MD strings are `char[m+k]`; a string
   of m+k characters or more overflows them, which is common for patterns under about 20 bases
   (the paper's own Figure 3 input does it: `1M1D3M` is 6 characters, m+k is 5). The dump tool
   has no such limit and marks these cases `WARN - upstream_buffer_overflow`; its result is the
   reference there, and upstream's output must not be used. The equivalence test leaves these
   cases out (4 of 14,000).
4. **Only ACGT.** Upstream skips a non-ACGT text character without writing its traceback row
   and without advancing R; in the pattern, N matches nothing in the aligner and everything in
   the filter. The chip encodes a base in 2 bits and cannot represent N at all, so the dump
   tools reject anything but ACGT (either case). Proposal for spec §1: the host replaces or
   removes N before sending a task.
5. **A window only matches at its first text character.** DC runs over the whole sub-text and
   tests `R[d]` once, after i = 0. So `loc` is always 0, there is no search over text positions,
   and the per-iteration "Alignment Found" marks of Figure 3 are not something the model reports.
6. **k is per window.** Each window uses `k_w = min(k, W)`, not a share of a total budget, so
   `ed` in `RESULT` can exceed k. One window without a match abandons the whole alignment.
7. **The alignment can stop before the pattern ends.** The window loop ends when the text or
   the pattern is used up. If the text runs out first, `status` is still `ok` and `pat_end < m`.
8. **Windowing is a heuristic.** Each window commits to `W − O` characters before the next one
   is computed, so `ed` is not always the optimal edit distance. Comparisons with Edlib need a
   tolerance; comparisons with these dumps do not.
9. **The aligner's DC cannot end an alignment after the text has ended.** The filter starts
   `R[d]` at `all ones << d`: before any text character is read, up to d pattern characters
   are already accounted for as errors, so the last characters of the pattern may lie beyond
   the last text character at one error each. The aligner starts `R[d]` at all ones, which
   has no such state: every pattern character must be placed at or before the last text
   character. When the text of a window ends before the pattern does, the aligner's DC
   (`genasm_dump`, and a WINDOW task of the M1 chip) therefore reports a **larger** edit
   distance than the filter, or no match where the filter finds one. It never reports a
   smaller one. Examples (`model/tools/gen_m1_corners.py`): `ends_cut3`, a 40-base pattern
   against the first 37 bases of its own text, is 3 for the filter and 4 for the aligner;
   `ends_cut10` is 10 and 11; `n1` (text `A`, pattern `ACGT`) is 3 and 4.
   The filter's result is the true edit distance of the pattern against the best prefix of
   the text: it equals a dynamic-programming oracle (`model/tools/edit_dp.c`) on every pair
   tried, 11,200 random ones and the 48 corner cases. The aligner's window 0 equals the oracle
   whenever the text is long enough to cover the pattern (4,582 of 4,582 random pairs); with
   texts that end at the pattern's own end it was larger on 2 of 2,375 random pairs and on 3
   of the 38 corner cases (`model/tests/suite_40_oracle.sh`, `suite_50_m1.sh`). In the full
   aligner this only concerns the last window of a text, and a caller normally passes more
   text than the pattern needs. The chip reproduces both tools bit for bit (D-012), so this is
   a property of the algorithm's two start values, not a difference between model and RTL;
   Edlib-style comparisons of WINDOW results need this tolerance, comparisons with the dumps
   do not.
