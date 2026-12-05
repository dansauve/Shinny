"""Snapshot tooling: registry sanity, PDF link discovery and the committed fixtures."""

import json
from pathlib import Path

import httpx
import pytest
from snapshot import GOOGLE_API_KEY, find_pdf_links, redact_keys, snapshot_source

from shinnyfeed import USER_AGENT
from shinnyfeed.sources.registry import SOURCES, by_id

FIXTURES = Path(__file__).resolve().parent.parent / "fixtures"
DEC1 = FIXTURES / "2026-12-01"
DEC2 = FIXTURES / "2026-12-02"
DEC3 = FIXTURES / "2026-12-03"
DEC4 = FIXTURES / "2026-12-04"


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


@pytest.mark.parametrize("folder", [DEC1, DEC2, DEC3, DEC4])
def test_manifest_files_exist(folder):
    for entry in json.loads((folder / "manifest.json").read_text())["entries"]:
        if "file" in entry:
            assert (folder / entry["file"]).is_file(), entry["file"]
            assert entry["status"] == 200


def test_manifests_cover_every_source():
    """Dec 1 is the full snapshot; Dec 2 adds the Kirkland outdoor JSON found that day, Dec 3
    the Kirkland outdoor rinks page with the Holleuffer schedule PDF, and the Sainte-Anne-de-
    Bellevue parks page and Baie-D'Urfé skating rinks page."""
    seen = {
        e["source_id"]
        for folder in (DEC1, DEC2, DEC3)
        for e in json.loads((folder / "manifest.json").read_text())["entries"]
    }
    assert seen == {s.id for s in SOURCES}


def test_json_source_saved_as_page_json():
    entries = json.loads((DEC2 / "manifest.json").read_text())["entries"]
    (entry,) = [e for e in entries if e["source_id"] == "kirkland-outdoor"]
    assert entry["file"] == "kirkland-outdoor/page.json"
    assert entry["content_type"] == "application/json"


FAKE_KEY = b"AIza" + b"x" * 35  # built, not written out, so this file isn't flagged either
MAPS_PAGE = b'<script src="https://maps.googleapis.com/maps/api/js?key=' + FAKE_KEY + b'"></script>'


def test_redact_keys():
    out, n = redact_keys(MAPS_PAGE + MAPS_PAGE)
    assert n == 2
    assert FAKE_KEY not in out
    assert out.count(b"key=REDACTED_GOOGLE_API_KEY") == 2
    assert redact_keys(b"<p>no keys</p>") == (b"<p>no keys</p>", 0)


class FakeFetcher:
    def allowed(self, url):
        return True

    def get(self, url):
        return httpx.Response(200, content=MAPS_PAGE, request=httpx.Request("GET", url))


def test_snapshot_saves_page_without_keys(tmp_path):
    (entry,) = snapshot_source(FakeFetcher(), by_id("sainte-anne-parks"), tmp_path)
    saved = (tmp_path / entry["file"]).read_bytes()
    assert FAKE_KEY not in saved
    assert entry["redacted_keys"] == 1
    assert entry["bytes"] == len(MAPS_PAGE)  # the manifest still describes the response


def test_no_google_keys_in_fixtures():
    """City pages carry their own Maps keys; GitHub's secret scanning flags them if committed."""
    found = [
        str(p.relative_to(FIXTURES))
        for p in FIXTURES.rglob("*")
        if p.is_file() and GOOGLE_API_KEY.search(p.read_bytes())
    ]
    assert not found
