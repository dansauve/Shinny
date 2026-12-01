import copy
import json
from pathlib import Path

import pytest

from shinnyfeed.validate import ValidationError, check_feed, reference_errors, schema_errors

SAMPLE = Path(__file__).resolve().parents[2] / "docs" / "feed.sample.json"


@pytest.fixture
def sample():
    return json.loads(SAMPLE.read_text(encoding="utf-8"))


def test_sample_feed_validates(sample):
    assert schema_errors(sample) == []
    assert reference_errors(sample) == []
    check_feed(sample)


@pytest.mark.parametrize(
    ("path", "value"),
    [
        (("status", 0, "state"), "melting"),
        (("facilities", 0, "kind"), "pond"),
        (("sessions", 0, "activity"), "curling"),
        (("sessions", 0, "start"), "Saturday 9am"),
        (("version",), 2),
        (("facilities", 0, "id"), "Dorval Covered Rink"),
    ],
)
def test_schema_rejects_bad_values(sample, path, value):
    broken = copy.deepcopy(sample)
    target = broken
    for key in path[:-1]:
        target = target[key]
    target[path[-1]] = value
    assert schema_errors(broken)


@pytest.mark.parametrize("field", ["sources", "facilities", "status", "family", "generatedAt"])
def test_schema_requires_top_level_fields(sample, field):
    broken = copy.deepcopy(sample)
    del broken[field]
    assert schema_errors(broken)


def test_unknown_extra_fields_are_allowed(sample):
    extended = copy.deepcopy(sample)
    extended["status"][0]["windChill"] = -20
    extended["newSection"] = []
    assert schema_errors(extended) == []


def test_cross_references_checked(sample):
    broken = copy.deepcopy(sample)
    broken["status"][0]["facilityId"] = "nowhere-rink"
    broken["family"]["favourites"].append("ghost-arena")
    errors = reference_errors(broken)
    assert any("nowhere-rink" in e for e in errors)
    assert any("ghost-arena" in e for e in errors)
    with pytest.raises(ValidationError):
        check_feed(broken)
