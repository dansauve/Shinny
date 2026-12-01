"""Golden tests on the Dec 1 fixtures, plus synthetic pages for states not seen yet."""

import pytest
from conftest import OBSERVED, page

from shinnyfeed.sources import ddo, dorval, montreal, pointe_claire
from shinnyfeed.sources.base import ParseError
from shinnyfeed.validate import check_status_result


def states(result):
    return {s.facility_id: (s.state, s.raw_label) for s in result.status}


# ---------- Dorval (golden table from docs/SOURCES.md section 1) ----------


def test_dorval_golden(ctx):
    result = dorval.parse({"dorval-conditions": page("dorval-conditions")}, ctx)
    assert states(result) == {
        "dorval-covered-rink": ("open", "Open"),
        "dorval-surrey-rink": ("closed", "Closed"),
        "dorval-courtland-park-rink": ("closed", "Closed"),
        "dorval-saint-charles-park-rink": ("closed", "Closed"),
        "dorval-pine-beach-ice": ("closed", "Fermée"),  # class wins over the French word
        "dorval-arboretum-ice": ("closed", "Closed"),
    }
    assert result.warnings == []
    assert all(s.observed_at == OBSERVED and s.city_updated_at is None for s in result.status)
    check_status_result(result, set(ctx.catalogue.by_match("dorval").values()))


def test_dorval_ignores_snow_hills_and_trails(ctx):
    result = dorval.parse({"dorval-conditions": page("dorval-conditions")}, ctx)
    assert len(result.status) == 6


def test_dorval_broken_page_raises(ctx):
    with pytest.raises(ParseError):
        dorval.parse({"dorval-conditions": "<html><body>Maintenance</body></html>"}, ctx)


# ---------- DDO ----------


def test_ddo_golden(ctx):
    result = ddo.parse({"ddo-outdoor-en": page("ddo-outdoor-en")}, ctx)
    got = {s.facility_id: s for s in result.status}
    assert len(got) == 14 and result.warnings == []
    assert all(s.state == "closed" for s in got.values())
    terry = got["ddo-terry-fox-park"]
    assert terry.raw_label == "Hockey rink: Closed · Public skating: Closed"
    assert terry.city_updated_at == "2026-03-25T16:27:00-04:00"
    # latest inspection among the park's rows
    assert got["ddo-sunnybrooke-park"].city_updated_at == "2026-03-26T07:41:00-04:00"
    assert got["ddo-centenaire-park"].raw_label == "Skating rink: Closed"  # skiing/toboggan ignored


DDO_SYNTH = """
<table class="etat-table"><tbody>
<tr class="etat-Good"><td>Good</td></tr></tbody></table>
<table class="etat-table"><thead><tr><th class="group-name">Hockey rink</th></tr></thead><tbody>
<tr class="etat-Passable row-hover"><th title="Inspected: Tuesday December 1, 8:15 AM">Terry-Fox Park </th></tr>
<tr class="etat-Snowy row-hover"><th title="Inspected: Tuesday December 1, 8:15 AM">Elm Park</th></tr>
</tbody></table>
<table class="etat-table"><thead><tr><th class="group-name">Public skating</th></tr></thead><tbody>
<tr class="etat-Good row-hover"><th title="Inspected: Tuesday December 1, 9:30 AM">Terry-Fox Park</th></tr>
<tr class="etat-Good row-hover"><th title="Inspected: Tuesday December 1, 9:30 AM">Brand New Park</th></tr>
</tbody></table>
"""


def test_ddo_open_season_states_and_aggregation(ctx):
    result = ddo.parse({"ddo-outdoor-en": DDO_SYNTH}, ctx)
    got = {s.facility_id: s for s in result.status}
    assert got["ddo-terry-fox-park"].state == "good"  # best of fair + good
    assert got["ddo-terry-fox-park"].raw_label == "Hockey rink: Fair · Public skating: Good"
    assert got["ddo-terry-fox-park"].city_updated_at == "2026-12-01T09:30:00-05:00"
    assert got["ddo-elm-park"].state == "unknown"
    assert any("etat-Snowy" in w for w in result.warnings)
    assert any("Brand New Park" in w for w in result.warnings)


def test_ddo_without_ice_groups_raises(ctx):
    with pytest.raises(ParseError):
        ddo.parse({"ddo-outdoor-en": "<table class='etat-table'></table>"}, ctx)


# ---------- Pointe-Claire ----------


def test_pointe_claire_not_yet_published(ctx):
    result = pointe_claire.parse({"pointe-claire-outdoor": page("pointe-claire-outdoor")}, ctx)
    assert len(result.status) == 10
    assert {(s.state, s.raw_label, s.city_updated_at) for s in result.status} == {
        ("unknown", "Not yet published", None)
    }


PC_SYNTH = """<main><h1>Outdoor Rinks</h1>
<p>Last modification: December 14 – 8:54 a.m.</p>
<table><tr><th>Location</th><th>Facility</th><th>Status</th></tr>
<tr><td>Valois Park</td><td>Refrigerated rink</td><td>OPEN</td></tr>
<tr><td>Northview Park</td><td>Hockey rink</td><td>CLOSED</td></tr>
<tr><td>Mystery Park</td><td>Rink</td><td>OPEN</td></tr>
</table></main>"""


def test_pointe_claire_table_format(ctx):
    from datetime import date

    from shinnyfeed.sources.base import Context

    later = Context(date(2026, 12, 14), OBSERVED, ctx.catalogue)
    result = pointe_claire.parse({"pointe-claire-outdoor": PC_SYNTH}, later)
    got = {s.facility_id: s for s in result.status}
    assert got["pointe-claire-valois-park"].state == "open"
    assert got["pointe-claire-valois-park"].city_updated_at == "2026-12-14T08:54:00-05:00"
    assert got["pointe-claire-northview-park"].state == "closed"
    assert got["pointe-claire-ovide-park"].state == "unknown"
    assert any("Mystery Park" in w for w in result.warnings)


# ---------- Montreal ----------


def test_montreal_golden(ctx):
    pages = {
        f"montreal-lieu-{slug}": page(f"montreal-lieu-{slug}")
        for slug in ctx.catalogue.by_match("montreal")
    }
    result = montreal.parse(pages, ctx)
    got = {s.facility_id: s for s in result.status}
    assert len(got) == 6 and result.warnings == []
    assert all(s.state == "closed" for s in got.values())
    grier = got["pierrefonds-grier-park"]
    assert grier.raw_label == "Patinoire avec bandes: Fermé · Patinoire de patin libre: Fermé"
    assert grier.city_updated_at == "2026-03-04T14:49:00-05:00"


MTL_SYNTH = """<div class="encart"><strong class="h4">Patinoire avec bandes</strong>
<div class="list-item-content"><div class="list-item-label">État de l'installation</div>
Mis à jour le 2&nbsp;décembre à 7&nbsp;h&nbsp;10<div><span class="badge badge-success">Ouvert</span></div></div></div>
<div class="encart"><strong class="h4">Patinoire de patin libre</strong>
<div class="list-item-content"><div class="list-item-label">État de l'installation</div>
Mis à jour le 1&nbsp;décembre à 16&nbsp;h<div><span class="badge badge-info">Bonne</span></div></div></div>"""


def test_montreal_open_and_unknown_badges(ctx):
    from datetime import date

    from shinnyfeed.sources.base import Context

    later = Context(date(2026, 12, 2), OBSERVED, ctx.catalogue)
    result = montreal.parse({"montreal-lieu-parc-grier": MTL_SYNTH}, later)
    (s,) = result.status
    assert s.state == "open"
    assert s.city_updated_at == "2026-12-02T07:10:00-05:00"
    assert any("badge-info" in w for w in result.warnings)


def test_montreal_page_without_cards_raises(ctx):
    with pytest.raises(ParseError):
        montreal.parse({"montreal-lieu-parc-grier": "<html></html>"}, ctx)
