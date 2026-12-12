"""Fold Mercator 1.1.0's northern land polygons back into EU4 1.37.5.

The input has already been projected. Keeping each polygon's exact footprint
preserves the detailed coastline, while reuniting the pieces restores vanilla
land borders, including those with impassable provinces. The water pass owns
the eight extra lakes, three sea regions and the Antarctic peninsula (4956).
"""

import numpy as np


# (Vanilla ID, inclusive first Mercator ID, inclusive last Mercator ID).
# Single-island groups with no vanilla equivalent join nearby wastelands,
# never a coastal state's playable provinces.
LAND_GROUPS = (
    # High Arctic islands, from Novaya Zemlya to Jan Mayen.
    (2425, 4942, 4943),
    (1783, 4944, 4944),
    (1781, 4945, 4945),
    (1783, 4946, 4946),
    (2425, 4947, 4947),
    (1804, 4948, 4948),
    # Greenland, the Canadian Arctic, northern mainland and Alaska.
    (1804, 4961, 4968),
    (1807, 4969, 5001),
    (1811, 5002, 5007),
    (1812, 5008, 5013),
    (1814, 5014, 5017),
    (1805, 5018, 5019),
    (1810, 5020, 5029),
    # Mainland Russia, from the Pechora basin east to Chukotka.
    (2425, 5030, 5032),
    (2426, 5033, 5034),
    (1781, 5035, 5039),
    (1782, 5040, 5043),
    (1783, 5044, 5049),
    # Reunite the split playable provinces, including North Penzhina.
    (2445, 5050, 5050),
    (2438, 5051, 5051),
    (1037, 5052, 5052),
    (2440, 5053, 5053),
    (1035, 5054, 5054),
    # Russian Arctic archipelagos.
    (2425, 5055, 5057),
    (1781, 5058, 5060),
    (2426, 5061, 5061),
    (1781, 5062, 5063),
    (1783, 5064, 5066),
    (1781, 5067, 5067),
    # Hålogaland, Finnmark, Kola and the Svalbard group.
    (21, 5068, 5068),
    (315, 5069, 5069),
    (1777, 5070, 5070),
    (2425, 5071, 5073),
    # Canadian Shield, Liard, British Columbia, Quebec and Greenland ice.
    (1811, 5074, 5078),
    (1812, 5079, 5081),
    (1814, 5082, 5084),
    (1805, 5085, 5091),
    (1804, 5092, 5135),
)


# A few near-diagonal borders round to the wrong side of a pixel when
# reprojected. Coordinates are (x, y from the TOP, expected ID, restored ID).
# Move sea boundaries in preference to coastlines. Six water pixels must
# become land, so the subsequent height and terrain pass must see these IDs.
CONTACTS = (
    # Borneo, Groningen, Taiwan and Sri Lanka each lost a sea neighbour.
    (2947, 1907, 1361, 1360),
    (1854, 1235, 1268, 1269),
    (3088, 1638, 1392, 1393),
    (2636, 1836, 1340, 1614),
    # Mindanao and Jutland: close false channels across continuous land.
    (3105, 1824, 1397, 4354),
    (3105, 1825, 1397, 4354),
    (3104, 1825, 1397, 4354),
    (1872, 1175, 1268, 15),
    (1873, 1175, 1259, 1984),
    # Ormond is inland. Return its single pixel on the coast to Leinster.
    (1711, 1259, 4377, 374),
    # Lesbos, Madura, Kyushu, Honshu and Newfoundland.
    (2066, 1443, 1320, 1319),
    (2066, 1444, 1320, 1319),
    (3004, 1982, 1358, 1355),
    (3005, 1982, 1358, 1355),
    (3167, 1535, 1376, 1389),
    (3168, 1535, 1376, 1389),
    (3255, 1517, 4224, 1391),
    (3256, 1517, 4224, 1391),
    (1212, 1328, 1495, 980),
    (1212, 1329, 1495, 1494),
    (1212, 1330, 1495, 1494),
    # Three inland borders split into lone pixels and ambiguous four-way
    # corners. Consolidate the tiny contacts without changing any neighbour.
    (1946, 1279, 2970, 60),
    (1947, 1281, 1771, 2970),
    (938, 1453, 4928, 2555),
    (939, 1453, 2555, 4928),
    (2850, 1477, 2184, 2194),
    (2851, 1478, 708, 2184),
)


def apply(original, ids):
    """Restore vanilla land IDs and small border contacts in place."""
    if original.shape != (2048, 5632) or ids.shape != (2816, 3840):
        raise ValueError("Expected EU4 1.37.5 and Mercator 1.1.0 province rasters")
    lookup = np.arange(5136, dtype=ids.dtype)
    for parent, first, last in LAND_GROUPS:
        lookup[first:last + 1] = parent
    ids[:] = lookup[ids]
    for x, y, expected, restored in CONTACTS:
        if ids[y, x] != expected:
            raise ValueError(f"Unexpected Mercator border at {(x, y)}: {ids[y, x]} != {expected}")
        ids[y, x] = restored
