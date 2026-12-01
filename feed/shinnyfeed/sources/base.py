"""Shared types for source parsers."""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass, field
from datetime import date

from selectolax.lexbor import LexborHTMLParser

from shinnyfeed.catalogue import Catalogue
from shinnyfeed.models import SourceKind, SourceResult


class ParseError(Exception):
    """The page doesn't look like we expect. The build keeps last good data."""


@dataclass(frozen=True)
class Context:
    today: date
    observed_at: str  # ISO UTC, the same for every record in a run
    catalogue: Catalogue
    states: dict[str, str] = field(default_factory=dict)  # facility id -> current status state


Parser = Callable[[dict[str, str], Context], SourceResult]


@dataclass(frozen=True)
class LogicalSource:
    """One entry in feed.json `sources`, built from one or more fetched pages."""

    id: str
    kind: SourceKind
    url: str  # the page shown to people (first page for multi-page sources)
    pages: tuple[str, ...]  # registry ids
    matcher: str  # key in facilities.yaml `match`
    parse: Parser


def html(text: str) -> LexborHTMLParser:
    return LexborHTMLParser(text)


def best_state(states: list[str]) -> str:
    """Best state among a park's rinks: good > open > fair > poor > closed > unknown."""
    rank = {"good": 5, "open": 4, "fair": 3, "poor": 2, "closed": 1, "unknown": 0}
    return max(states, key=lambda s: rank.get(s, 0)) if states else "unknown"
