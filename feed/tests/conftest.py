from datetime import date
from pathlib import Path

import pytest

from shinnyfeed.catalogue import load
from shinnyfeed.sources.base import Context

FIXTURES = Path(__file__).resolve().parent.parent / "fixtures"
DEC1 = FIXTURES / "2026-12-01"
DEC2 = FIXTURES / "2026-12-02"  # Kirkland only: outdoor status JSON, arena page saved from Safari
DEC3 = FIXTURES / "2026-12-03"  # Kirkland only: outdoor rinks page and the Holleuffer schedule PDF
DEC4 = FIXTURES / "2026-12-04"  # DDO arenas page only: Friday sessions added for Jan 8 to Feb 19
OBSERVED = "2026-12-01T17:00:00Z"


@pytest.fixture(scope="session")
def catalogue():
    return load()


@pytest.fixture
def ctx(catalogue):
    return Context(today=date(2026, 12, 1), observed_at=OBSERVED, catalogue=catalogue)


def page(page_id: str) -> str:
    return (DEC1 / page_id / "page.html").read_text(encoding="utf-8")
