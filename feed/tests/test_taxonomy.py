import pytest

from shinnyfeed.taxonomy import classify

# Every label documented in docs/SOURCES.md, EN and FR -> (activity, title, ageMin, ageMax, registration)
CASES = [
    # Beaconsfield HTML
    ("* ADULT SHINNY HOCKEY (15+)", ("shinny", "Adult Shinny (15+)", 15, None, True)),
    ("FIGURE SKATE", ("other", "Figure Skating", None, None, False)),
    ("PUBLIC SKATE", ("public_skate", "Public Skate", None, None, False)),
    ("* SHINNY HOCKEY 35+", ("shinny", "Shinny 35+", 35, None, True)),
    ("* MINI SHINNY / RINGUETTE (4-7)", ("shinny", "Mini Shinny / Ringette (4–7)", 4, 7, True)),
    ("***** JUNIOR SHINNY HOCKEY (8-14)", ("shinny", "Junior Shinny (8–14)", 8, 14, True)),
    # Beaconsfield PDF (French first)
    ("PATIN LIBRE | PUBLIC SKATE", ("public_skate", "Public Skate", None, None, False)),
    ("* HOCKEY SHINNY ADULTE (15+)", ("shinny", "Adult Shinny (15+)", 15, None, True)),
    ("* HOCKEY SHINNY 35+", ("shinny", "Shinny 35+", 35, None, True)),
    ("* HOCKEY SHINNY JUNIOR (8-14)", ("shinny", "Junior Shinny (8–14)", 8, 14, True)),
    ("* MINI HOCKEY/RINGUETTE (4-7)", ("shinny", "Mini Shinny / Ringette (4–7)", 4, 7, True)),
    ("PATIN ARTISTIQUE | FIGURE SKATE", ("other", "Figure Skating", None, None, False)),
    ("LES LUTINS AVENTURIERS | THE ADVENTURING ELVES",
     ("public_skate", "Public Skate: The Adventuring Elves", None, None, False)),
    # Dorval grid (bilingual)
    ("Patinage libre Recreational skating", ("public_skate", "Public Skate", None, None, False)),
    ("Hockey familial Family hockey", ("family_hockey", "Family Hockey", None, None, False)),
    ("Hockey libre Shinny hockey", ("shinny", "Shinny", None, None, False)),
    ("Bâton et rondelle/anneau Stick and Puck/ Ring", ("stick_puck", "Stick & Puck / Ring", None, None, False)),
    ("Ringuette libre Recreational ringette", ("ringette", "Ringette", None, None, False)),
    # Bob-Birnie
    ("PUBLIC SKATING", ("public_skate", "Public Skate", None, None, False)),
    ("Skating for 55 yearsand over", ("public_skate", "Public Skate 55+", 55, None, False)),
    ("FAMILY HOCKEY", ("family_hockey", "Family Hockey", None, None, False)),
    ("HOCKEY 12+", ("shinny", "Hockey 12+", 12, None, False)),
    ("OPEN RINGETTE", ("ringette", "Ringette", None, None, False)),
    ("PUBLIC FIGURE SKATING", ("other", "Figure Skating", None, None, False)),
    ("STICK AND PUCK", ("stick_puck", "Stick & Puck", None, None, False)),
    ("Bâton-rondelle", ("stick_puck", "Stick & Puck", None, None, False)),
    ("Hockey libre famille", ("family_hockey", "Family Hockey", None, None, False)),
    ("Preschool Skating", ("other", "Preschool Skating", None, None, False)),
    # Kirkland Holleuffer legend (the colour's label)
    ("HOCKEY & RINGUETTE LIBRE SHINNY HOCKEY & RINGETTE",
     ("shinny", "Shinny & Ringette", None, None, False)),
    ("PATIN LIBRE PUBLIC SKATING", ("public_skate", "Public Skate", None, None, False)),
]  # fmt: skip


@pytest.mark.parametrize(("label", "expected"), CASES)
def test_known_labels(label, expected):
    c = classify(label)
    assert c is not None and c.matched
    assert (c.activity, c.title, c.age_min, c.age_max, c.registration) == expected


# Labels that also count as another activity: anything with ringette in it, and Dorval's
# stick and puck, where a ringette ring is allowed too.
ALSO = {
    "* MINI SHINNY / RINGUETTE (4-7)": ["ringette"],
    "* MINI HOCKEY/RINGUETTE (4-7)": ["ringette"],
    "Bâton et rondelle/anneau Stick and Puck/ Ring": ["ringette"],
    "HOCKEY & RINGUETTE LIBRE SHINNY HOCKEY & RINGETTE": ["ringette"],
}


@pytest.mark.parametrize(("label", "expected"), CASES)
def test_also_activities(label, expected):
    assert classify(label).also == ALSO.get(label, [])


@pytest.mark.parametrize(
    "label",
    ["NO PUBLIC ACTIVITY", "NOPUBLICACTIVITY", "PASD’ACTIVITÉ LIBRE", "PAS D’ACTIVITÉ LIBRE",
     "Entretien Maintenance", "FERMÉ CLOSED", "CLOSED", "NO SKATING", "NO PUBLIC SKATING"],
)  # fmt: skip
def test_non_sessions_are_skipped(label):
    assert classify(label) is None


def test_unknown_label_maps_to_other_and_is_flagged():
    c = classify("Curling bonspiel")
    assert c.activity == "other" and not c.matched
