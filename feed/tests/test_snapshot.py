"""Snapshot tooling: registry sanity, PDF link discovery and the committed fixtures."""

import json
from pathlib import Path

import pytest
from snapshot import find_pdf_links

from shinnyfeed import USER_AGENT
from shinnyfeed.sources.registry import SOURCES, by_id

FIXTURES = Path(__file__).resolve().parent.parent / "fixtures"
DEC1 = FIXTURES / "2026-12-01"


def test_registry_ids_unique_and_https():
    ids = [s.id for s in SOURCES]
    assert len(ids) == len(set(ids))
    assert all(s.url.startswith("https://") for s in SOURCES)
    assert "github.com/dansauve/Shinny" in USER_AGENT


def test_no_hardcoded_pdf_urls():
    assert not [s.id for s in SOURCES if s.url.lower().endswith(".pdf")]


def read(source_id: str) -> str:
    return (DEC1 / source_id / "page.html").read_text(encoding="utf-8")


@pytest.mark.parametrize(
    ("source_id", "expected"),
    [
        (
            "dorval-conditions",
            {
                "season": ["horaire_covered_rink_winter_2026-2027-web.pdf"],
                "holiday": ["horaire_covered_rink_holiday2026-2027-web.pdf"],
            },
        ),
        (
            "beaconsfield-schedule",
            {"this-week": ["43-%2030NO-6DE.pdf"], "next-week": ["44-%207DE-13DE.pdf"]},
        ),
        (
            "pointe-claire-bob-birnie",
            {
                "monthly": ["1226_Horaire_EN.pdf"],
                "holiday": ["Holiday_Public-Activities_2627_EN.pdf"],
            },
        ),
    ],
)
def test_pdf_links_discovered_by_text(source_id, expected):
    source = by_id(source_id)
    links = find_pdf_links(source, read(source_id), source.url)
    for rule_id, names in expected.items():
        got = sorted(link.url.rsplit("/", 1)[-1] for link in links if link.rule_id == rule_id)
        assert got == names, rule_id


def test_dorval_rules_links_are_link_only():
    source = by_id("dorval-conditions")
    rules = [
        link
        for link in find_pdf_links(source, read(source.id), source.url)
        if link.rule_id == "rules"
    ]
    assert len(rules) >= 6
    assert not any(link.download for link in rules)


def test_manifest_covers_every_source():
    manifest = json.loads((DEC1 / "manifest.json").read_text())
    seen = {e["source_id"] for e in manifest["entries"]}
    assert seen == {s.id for s in SOURCES}
    for entry in manifest["entries"]:
        if "file" in entry:
            assert (DEC1 / entry["file"]).is_file(), entry["file"]
            assert entry["status"] == 200
