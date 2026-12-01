"""Small helpers over pdfplumber words."""

from __future__ import annotations

import re


def inside(word: dict, x0: float, top: float, x1: float, bottom: float, pad: float = 1.0) -> bool:
    cx = (word["x0"] + word["x1"]) / 2
    cy = (word["top"] + word["bottom"]) / 2
    return x0 - pad <= cx <= x1 + pad and top - pad <= cy <= bottom + pad


def lines(words: list[dict], tol: float = 3.0) -> list[list[dict]]:
    """Group words into lines by `top` (within tol), each line sorted left to right."""
    out: list[list[dict]] = []
    for w in sorted(words, key=lambda w: (round(w["top"]), w["x0"])):
        if out and abs(out[-1][0]["top"] - w["top"]) <= tol:
            out[-1].append(w)
        else:
            out.append([w])
    return [sorted(line, key=lambda w: w["x0"]) for line in out]


def text_of(words: list[dict]) -> str:
    return " ".join(" ".join(w["text"] for w in line) for line in lines(words))


def dedupe_overprint(text: str) -> str:
    """'LLLLEEEESSSS' (fake-bold overprint) -> 'LES'."""
    return re.sub(r"(.)\1{3}", r"\1", text)
