"""Reader for GenASM dump files (docs/spec/dump_format.md), shared by the model tools.

    case = read_dump(path)

Bitvectors become Python integers (word 0 of the dump is the most significant). This module is
the reference parser of the format: a field or record it does not know is an error.
"""

FORMAT_VERSION = "1.0"

BITVECTORS = ("R", "oldR", "M", "S", "D", "I")
OPS = "MSDI"  # index = op code used in the hex files and in upstream's traceback matrix


class DumpError(Exception):
    pass


class Window:
    def __init__(self, index, fields):
        self.index = index
        self.text_start = fields["text_start"]
        self.pat_start = fields["pat_start"]
        self.n = fields["n"]
        self.m = fields["m"]
        self.k = fields["k"]
        self.words = fields["words"]
        self.pm = None          # {"A": int, "C": int, "G": int, "T": int}
        self.iters = []         # [(i, base)], in dump order (i descending)
        self.dc = {}            # {(i, d): {"R": int, "oldR": int, "M": int, "S": int, "D": int, "I": int}}
        self.dc_order = []      # [(i, d)], in dump order
        self.hit_ed = None      # int after HIT, None after MISS or if absent
        self.missed = False
        self.tb = []            # [{"step", "patternI", "textI", "curError", "op"}]
        self.cigar = None       # window-local CIGAR, "*" if empty
        self.text_consumed = None
        self.pat_consumed = None


class Case:
    def __init__(self):
        self.kind = None        # "aligner" or "filter"
        self.name = None
        self.params = {}        # n, m, k, and for the aligner W, O
        self.text = None
        self.pattern = None
        self.windows = []
        self.warnings = []      # [(window or None, code)]
        self.result = None      # {"status": ..., ...}; numbers are ints
        self.complete = False   # END seen


def _fields(tokens, where, ints=True, hexes=()):
    out = {}
    for token in tokens:
        key, sep, value = token.partition("=")
        if not sep or not key:
            raise DumpError("%s: expected key=value, got '%s'" % (where, token))
        if key in out:
            raise DumpError("%s: field '%s' given twice" % (where, key))
        if key in hexes:
            out[key] = int(value, 16)
        elif ints:
            out[key] = int(value)
        else:
            out[key] = value
    return out


def _need(fields, keys, where):
    if sorted(fields) != sorted(keys):
        raise DumpError("%s: expected fields %s, got %s" % (where, " ".join(keys), " ".join(fields)))


def read_dump(path):
    case = Case()
    win = None
    with open(path, encoding="ascii") as f:
        lines = f.read().split("\n")
    if lines and lines[-1] == "":
        lines.pop()

    for lineno, line in enumerate(lines, 1):
        where = "%s:%d" % (path, lineno)
        if case.complete:
            raise DumpError("%s: text after END" % where)
        tok = line.split(" ")
        rec = tok[0]
        try:
            if lineno == 1:
                if len(tok) != 3 or rec != "GENASM_DUMP":
                    raise DumpError("%s: not a GenASM dump (first line must be 'GENASM_DUMP <version> <kind>')" % where)
                if tok[1] != FORMAT_VERSION:
                    raise DumpError("%s: format version %s, this reader handles %s" % (where, tok[1], FORMAT_VERSION))
                if tok[2] not in ("aligner", "filter"):
                    raise DumpError("%s: unknown kind '%s'" % (where, tok[2]))
                case.kind = tok[2]
            elif rec == "CASE":
                case.name = tok[1]
                case.params = _fields(tok[2:], where)
                _need(case.params, ("n", "m", "k", "W", "O") if case.kind == "aligner" else ("n", "m", "k"), where)
            elif rec == "TEXT":
                case.text = tok[1]
            elif rec == "PATTERN":
                case.pattern = tok[1]
            elif rec == "WIN":
                if int(tok[1]) != len(case.windows):
                    raise DumpError("%s: window %s out of order" % (where, tok[1]))
                fields = _fields(tok[2:], where)
                _need(fields, ("text_start", "pat_start", "n", "m", "k", "words"), where)
                win = Window(len(case.windows), fields)
                case.windows.append(win)
            elif rec in ("PM", "ITER", "DC", "HIT", "MISS", "TB", "CIGAR", "NEXT"):
                if win is None or int(tok[1]) != win.index:
                    raise DumpError("%s: %s outside its window" % (where, rec))
                if rec == "PM":
                    win.pm = _fields(tok[2:], where, hexes=("A", "C", "G", "T"))
                    _need(win.pm, ("A", "C", "G", "T"), where)
                elif rec == "ITER":
                    fields = _fields(tok[3:], where, ints=False)
                    _need(fields, ("c",), where)
                    win.iters.append((int(tok[2]), fields["c"]))
                elif rec == "DC":
                    key = (int(tok[2]), int(tok[3]))
                    if key in win.dc:
                        raise DumpError("%s: DC record (i=%d, d=%d) given twice" % ((where,) + key))
                    fields = _fields(tok[4:], where, hexes=BITVECTORS)
                    _need(fields, BITVECTORS, where)
                    for name in BITVECTORS:
                        if len(tok[4 + BITVECTORS.index(name)]) != len(name) + 1 + 16 * win.words:
                            raise DumpError("%s: %s must have %d hex digits" % (where, name, 16 * win.words))
                    win.dc[key] = fields
                    win.dc_order.append(key)
                elif rec == "HIT":
                    fields = _fields(tok[2:], where)
                    _need(fields, ("loc", "ed"), where)
                    win.hit_ed = fields["ed"]
                elif rec == "MISS":
                    win.missed = True
                elif rec == "TB":
                    fields = _fields(tok[3:], where, ints=False)
                    _need(fields, ("patternI", "textI", "curError", "op"), where)
                    if int(tok[2]) != len(win.tb):
                        raise DumpError("%s: traceback step %s out of order" % (where, tok[2]))
                    if fields["op"] not in OPS:
                        raise DumpError("%s: unknown op '%s'" % (where, fields["op"]))
                    win.tb.append({"step": int(tok[2]), "patternI": int(fields["patternI"]),
                                   "textI": int(fields["textI"]), "curError": int(fields["curError"]),
                                   "op": fields["op"]})
                elif rec == "CIGAR":
                    win.cigar = tok[2]
                else:  # NEXT
                    fields = _fields(tok[2:], where)
                    _need(fields, ("text_consumed", "pat_consumed"), where)
                    win.text_consumed = fields["text_consumed"]
                    win.pat_consumed = fields["pat_consumed"]
            elif rec == "WARN":
                case.warnings.append((None if tok[1] == "-" else int(tok[1]), tok[2]))
            elif rec == "RESULT":
                fields = _fields(tok[1:], where, ints=False)
                for key in fields:
                    if key not in ("status", "cigar", "cigar2", "md"):
                        fields[key] = int(fields[key])
                if "status" not in fields:
                    raise DumpError("%s: RESULT without status" % where)
                case.result = fields
            elif rec == "END":
                case.complete = True
            else:
                raise DumpError("%s: unknown record '%s'" % (where, rec))
        except (IndexError, ValueError) as exc:
            raise DumpError("%s: malformed %s record (%s)" % (where, rec, exc))

    if case.name is None:
        raise DumpError("%s: no CASE record" % path)
    if not case.complete:
        raise DumpError("%s: no END record (truncated file?)" % path)
    if case.result is None:
        raise DumpError("%s: no RESULT record" % path)
    return case


def rle(ops):
    """'MMMSD' -> '3M1S1D'; '' -> '*'."""
    if not ops:
        return "*"
    out = []
    start = 0
    for i in range(1, len(ops) + 1):
        if i == len(ops) or ops[i] != ops[start]:
            out.append("%d%s" % (i - start, ops[start]))
            start = i
    return "".join(out)
