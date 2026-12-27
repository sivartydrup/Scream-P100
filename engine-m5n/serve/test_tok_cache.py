#!/usr/bin/env python3
"""CPU-only unit checks for m5n_server.py's Tok cache (no model or GPU needed).

Run: python3 engine-m5n/serve/test_tok_cache.py
The real Tok class is extracted from m5n_server.py; only the tokenizer RPC is faked.
"""
import os
import re
import sys
import threading
from pathlib import Path

HERE = Path(__file__).resolve().parent


def load_tok_class():
    src = (HERE / "m5n_server.py").read_text(encoding="utf-8")
    start = src.index("class Tok:")
    end = src.index("\n\nTOK = Tok()", start)
    ns = {"threading": threading, "re": re}
    exec(src[start:end], ns)
    return ns["Tok"], ns


SPECIALS = ["<s>", "</s>", "[INST]", "[/INST]", "[TOOL_RESULTS]", "[/TOOL_RESULTS]",
            "[THINK]", "[/THINK]", "[IMG]", "[IMG_BREAK]", "[IMG_END]"]
TOKS = SPECIALS + ["x"]
TYPES = [3] * len(SPECIALS) + [1]
TEMPLATE = "".join(SPECIALS)
PAT = re.compile("(" + "|".join(re.escape(t) for t in sorted(SPECIALS, key=len, reverse=True)) + ")")


def raw_ref(text, bos):
    ids = [0] if bos else []
    for part in PAT.split(text):
        if not part:
            continue
        if part in SPECIALS:
            ids.append(SPECIALS.index(part))
        else:
            ids.extend(100 + ord(ch) for ch in part)
    return ids


def make_tok(tok_cls, fail_times=0):
    class FakeTok(tok_cls):
        def __init__(self):
            tok_cls.__init__(self)
            self.fail_times = fail_times
            self.raw_calls = 0

        def raw(self, text, bos):
            self.raw_calls += 1
            if self.fail_times:
                self.fail_times -= 1
                raise RuntimeError("transient tokenizer failure")
            return raw_ref(text, bos)

    return FakeTok()


def main():
    tok_cls, ns = load_tok_class()
    ns.update(TOKS=TOKS, TYPES=TYPES, TEMPLATE=TEMPLATE)

    # 1. A failed _cache_init must not poison the cache; retry must work.
    tok = make_tok(tok_cls, fail_times=1)
    try:
        tok.ids_and_csv("[INST]hello[/INST]", True)
        raise AssertionError("expected transient failure")
    except RuntimeError:
        pass
    assert tok.specials is None and tok.bos is None, "partial cache initialization was published"
    got, csv = tok.ids_and_csv("[INST]hello[/INST]", True)
    assert got == raw_ref("[INST]hello[/INST]", True), (got, raw_ref("[INST]hello[/INST]", True))
    assert csv == ",".join(map(str, got))

    # 2. Parity for new prompts, turns, forks and bos variants.
    tok = make_tok(tok_cls)
    cases = [
        "[INST]hello[/INST]",
        "[INST]hello[/INST]<s>world",
        "[TOOL_RESULTS]abc[/TOOL_RESULTS][INST]next[/INST]",
        "plain text",
        "<s>starts with bos text",
        "[IMG][IMG_BREAK]tail",
    ]
    for text in cases:
        for bos in (False, True):
            want = raw_ref(text, bos)
            got, csv = tok.ids_and_csv(text, bos)
            assert got == want, (text, bos, got[:12], want[:12])
            assert csv == ",".join(map(str, want))
    base = "[INST]one[/INST]"
    tok.ids_and_csv(base, True)
    for suffix in (" two", "[INST]three[/INST]", "</s>"):
        got, _ = tok.ids_and_csv(base + suffix, True)
        assert got == raw_ref(base + suffix, True), ("append", suffix)

    # 3. Piece and prompt caches obey byte/id limits.
    tok = make_tok(tok_cls)
    tok.ids_and_csv("seed[INST]", True)   # creates a prompt-cache entry
    for n in range(12):
        pieces = "".join("[INST]" + f"{n:02d}" + "x" * 998 for _ in range(40))
        got, _ = tok.ids_and_csv(pieces, True)
        assert got == raw_ref(pieces, True)
    assert tok.piece_bytes <= tok.MAX_PIECE_BYTES, tok.piece_bytes
    assert tok.prompt_bytes <= tok.MAX_PROMPT_BYTES, tok.prompt_bytes

    tok = make_tok(tok_cls)
    for n in range(20):
        text = f"[INST]{n:03d}" + "a" * 400 + "</s>"
        got, _ = tok.ids_and_csv(text, True)
        assert got == raw_ref(text, True)
    assert tok.prompt_bytes <= tok.MAX_PROMPT_BYTES, tok.prompt_bytes
    assert tok.prompt_ids_n <= tok.MAX_PROMPT_IDS
    assert len(tok.prompts) <= tok.MAX_PROMPT_ENTRIES

    # 4. /tokenize path (Tok.ids) must not build or populate either cache.
    tok = make_tok(tok_cls)
    tok.ids_and_csv("seed[INST]", True)
    before_prompts = list(tok.prompts)
    before_pieces = dict(tok.piece_cache)
    before_calls = tok.raw_calls
    got = tok.ids("[INST]" + "z" * 20000, True)
    assert got == raw_ref("[INST]" + "z" * 20000, True)
    assert tok.prompts == before_prompts and tok.piece_cache == before_pieces
    assert tok.raw_calls == before_calls + 1

    # 5. Many new special pieces must fall back to one raw tokenization, exact output.
    tok = make_tok(tok_cls)
    tok.ids_and_csv("seed[INST]", True)
    big = "".join(f"[INST]p{i:03d}" for i in range(100))
    before = tok.raw_calls
    got, _ = tok.ids_and_csv(big, True)
    assert got == raw_ref(big, True)
    assert tok.raw_calls == before + 1, ("expected one raw RPC, got", tok.raw_calls - before)

    print("test_tok_cache: OK")


if __name__ == "__main__":
    main()
