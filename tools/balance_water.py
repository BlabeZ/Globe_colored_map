"""Restore vanilla water topology on Mercator 1.1.0's projected province raster.

North of the vanilla map, the Arctic Ocean would spuriously connect the
Atlantic and Pacific. Extend *impassable* neighbours across the ice instead
of adding water provinces or making the Gulf of Alaska reach northern Canada.
The rendering pass retains the original water mask over those extensions.
"""
import numpy as np
from PIL import Image, ImageDraw, ImageFilter


def _fill(ids, mask):
    """Grow surrounding provinces into removed lake or island pixels."""
    y, x = np.nonzero(mask)
    ids[y, x] = 0
    while y.size:
        for dy, dx in ((0, -1), (0, 1), (-1, 0), (1, 0)):
            value = ids[(y + dy).clip(0, ids.shape[0] - 1), (x + dx) % ids.shape[1]]
            changed = value != 0
            ids[y[changed], x[changed]] = value[changed]
            y, x = y[~changed], x[~changed]


def _line(rows, points):
    """Interpolate a meridian along (row, column) control points."""
    y, x = zip(*points)
    return np.interp(rows, y, x).round().astype(int)


def _canada(ids):
    # Keep a barrier between Hudson and Baffin bays. Follow the water through
    # the archipelago, separating western and eastern Hudson Bay catchments.
    seam = [
        (648, 0), (648, 553), (654, 576), (662, 583), (664, 626), (670, 632),
        (671, 639), (682, 648), (691, 660), (705, 660), (707, 662), (708, 674),
        (715, 681), (730, 682), (742, 702), (804, 700), (805, 704), (834, 704),
        (834, 715), (818, 747), (819, 808), (824, 813), (825, 826), (831, 837),
        (856, 860), (865, 860), (874, 855), (901, 856), (902, 861), (916, 861),
        (924, 868), (924, 873), (927, 875), (925, 952)
    ]
    a = ids[:953, :1200]
    y, x = np.ogrid[:a.shape[0], :a.shape[1]]
    coast = Image.new("L", (a.shape[1], a.shape[0]))
    ImageDraw.Draw(coast).polygon([(0, 0), *seam, (0, 952)], 255)
    west = np.asarray(coast) != 0
    water = np.isin(a, [1487, 1488, 1489, 1560, 4958, 4959, 4960])
    # Stop the northern pieces of the Pacific sea zones at Alaska.
    # Beyond the coast, continue the neighbouring wastelands across the ice.
    shelf = (y < 900) & np.isin(a, [1444, 1560, 1561, 1562, 1677, 1678, 1807, 4958, 4959, 4960])
    a[shelf & (x < 283)] = 1810
    a[shelf & (x >= 283) & (x < 316)] = 1814
    a[shelf & (x >= 316) & (x < 534)] = 1812
    a[west & (a == 1488)] = 1487
    arm = (a == 1807) | (a == 1811) | np.isin(a, [4958, 4959, 4960])
    arm |= (y < 850) & np.isin(a, [1487, 1488, 1489])
    arm |= (a == 1560) & (y < 900)
    a[arm & west] = 1811
    a[arm & ~west] = 1807
    # Keep a one-pixel minimum on each side through the narrowest gaps.
    # Widen only onto existing water in open areas.
    for r in (1, 10):
        band = np.asarray(coast.filter(ImageFilter.MaxFilter(2*r+1))) != np.asarray(
            coast.filter(ImageFilter.MinFilter(2*r+1)))
        if r > 1:
            band &= water
        a[band & west] = 1487
        a[band & ~west] = 1488

    # Assign the small offshore islands on either side of the bay to
    # the nearest mainland until the coast stops changing. A one-pixel
    # channel cannot carry both sea provinces between two different shores.
    a = ids[940:1040, 660:970]
    while True:
        west = Image.fromarray((a == 1811).astype(np.uint8))
        near = np.asarray(west.filter(ImageFilter.MaxFilter(5))) != 0
        islet = near & (a == 1807)
        if not islet.any():
            break
        a[islet] = 1811
    a[near & (a == 1488)] = 1487
    east = Image.fromarray((a == 1807).astype(np.uint8))
    across = np.asarray(east.filter(ImageFilter.MaxFilter(3))) != 0
    a[across & (a == 1487)] = 1488
    # The easternmost tip of Great Slave Lake only touches the Northwest
    # Territories in vanilla. The Mercator shoreline clips Nunavut here.
    tip = ids[1011:1014, 619:623]
    tip[tip == 1811] = 1812


def _atlantic(ids):
    # Where the northernmost part of Greenland was absent in vanilla, extend
    # its ice cap north so that Baffin Bay cannot touch the east coast.
    a = ids[:880, 980:2120]
    y, x = np.ogrid[:a.shape[0], 980:2120]
    a[(x < 1160) & (a == 1481)] = 1484
    a[(x >= 1160) & (x < 1330) & (y < 330) & np.isin(a, [1481, 1480])] = 1804
    # Follow the gap between Greenland/Jan Mayen and Svalbard. Keep the
    # existing chain of sea borders, including the approaches to Iceland.
    greenland = _line(y, [(0, 1500), (160, 1540), (285, 1675), (400, 1665),
                           (600, 1610), (720, 1610), (820, 1710), (830, 1705),
                           (865, 1495), (880, 1462)])
    svalbard = _line(y, [(0, 1930), (250, 1910), (450, 1880), (640, 1895),
                          (740, 1930), (820, 2045), (880, 2067)])
    water = np.isin(a, [1481, 1480, 1477, 1475, 1474, 1265, 1264, 1263]) & (x >= 1160)
    a[water] = 1481
    k = ((y - 833) / 47).clip(0, 1)
    for i, key in enumerate([1480, 1477, 1475, 1474, 1265, 1264, 1263]):
        f = i / 6
        # Approach the original projected divisions at row 880.
        start = greenland + f * (svalbard - greenland)
        target = [1462, 1555, 1587, 1731, 1861, 1943, 2067][i]
        a[water & (x >= start * (1-k) + k*target)] = key


def _pacific(ids):
    # Restore the lake (1888) and keep it separated from the Barents Sea.
    a = ids[:890, 2370:3710]
    y, x = np.ogrid[:a.shape[0], 2370:3710]
    a[(a == 1263) & (x > 2500)] = 2426
    frozen = np.isin(a, [1381, 1382, 1444]) | ((a == 1888) & (x > 2760))
    a[frozen & (x < 2940)] = 1781
    a[frozen & (x >= 2940) & (x < 3175)] = 1782
    a[frozen & (x >= 3175)] = 1783
    # The Bering Strait narrows at the dateline. Keep Anadyr Bay on the
    # Siberian side and the vanilla Pacific zones off the Alaskan shore.
    a = ids[:1040, 3670:]
    y, x = np.ogrid[:a.shape[0], 3670:3840]
    sea = np.isin(a, [1444, 1678, 1677])
    siberia = _line(y, [(0, 3750), (850, 3720), (920, 3690)])
    a[sea & (x < siberia) & (y < 890)] = 1783
    sea &= a != 1783
    west = _line(y, [(0, 3790), (900, 3770), (940, 3798), (965, 3820),
                      (970, 3814), (980, 3798), (1007, 3790), (1038, 3742)])
    east = _line(y, [(0, 3840), (900, 3840), (965, 3828), (980, 3810),
                      (1007, 3800), (1038, 3795)])
    a[sea & (x < west)] = 1444
    a[sea & (x >= west) & (x < east)] = 1678
    a[sea & (x >= east)] = 1677


def apply(original, ids):
    """Restore vanilla ice, lakes and navigable contacts after balance_land."""
    if original.shape != (2048, 5632) or ids.shape != (2816, 3840):
        raise ValueError("Expected EU4 1.37.5 and Mercator 1.1.0 province rasters")
    # The eight new lake IDs and Antarctic Peninsula (4956) have no
    # counterpart among vanilla province IDs.
    _fill(ids, (ids >= 4949) & (ids <= 4957))
    _canada(ids)
    _atlantic(ids)
    _pacific(ids)
    # Restore the original ocean junctions south of the Cape of Good Hope
    # and in the western South Atlantic by correcting six raster cells.
    ids[2811:, 2099] = 1459
    ids[2248, 1409] = 1591
