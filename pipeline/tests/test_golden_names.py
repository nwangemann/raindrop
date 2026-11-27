"""River names along known journeys, from the real name sources.

These need the downloaded GEOGLOWS region files, the Natural Earth river
archives and the GeoNames dump, and are skipped without them.
"""

import glob
import os

import numpy as np
import pytest

from raindrop_pipeline import geonames, names
from raindrop_pipeline.network import COORD_SCALE, load_cached

DATA = os.path.join(os.path.dirname(__file__), "..", "data")
NATURAL_EARTH = sorted(glob.glob(os.path.join(DATA, "naturalearth", "ne_10m_rivers_*.zip")))
GEONAMES = os.path.join(DATA, "geonames", "allCountries.zip")


def streams_file(region: int) -> str:
    return os.path.join(DATA, "geoglows", f"streams_{region}.gpkg")


pytestmark = pytest.mark.skipif(
    len(NATURAL_EARTH) < 2 or not os.path.exists(GEONAMES), reason="name sources not downloaded"
)


@pytest.fixture(scope="module")
def sources():
    return names.natural_earth_lines(NATURAL_EARTH), geonames.load_cached(GEONAMES).with_codes(geonames.STREAM_CODES)


@pytest.fixture(scope="module")
def named(sources):
    lines, streams = sources
    cache = {}

    def region(number: int):
        if number not in cache:
            if not os.path.exists(streams_file(number)):
                pytest.skip(f"streams_{number}.gpkg not downloaded")
            net = load_cached(streams_file(number))
            lon, lat = net.coords[:, 0] / COORD_SCALE, net.coords[:, 1] / COORD_SCALE
            local = streams.within(lon.min(), lat.min(), lon.max(), lat.max())
            result, stats = names.name_reaches(net, lines, np.stack([local.lon, local.lat], axis=1), local.names)
            cache[number] = (net, result, stats)
        return cache[number]

    return region


# region, start (lon, lat), the names met on the way down, in order
JOURNEYS = [
    (714, "Denver", (-104.9903, 39.7392), ["Cherry Creek", "South Platte", "Platte River", "Missouri River", "Mississippi"]),
    (714, "Minneapolis", (-93.265, 44.978), ["Mississippi"]),
    (714, "Pittsburgh", (-80.01, 40.44), ["Monongahela River", "Ohio River", "Mississippi"]),
    (714, "Billings", (-108.50, 45.78), ["Yellowstone River", "Missouri River", "Mississippi"]),
    (714, "Tulsa", (-95.99, 36.15), ["Arkansas River", "Mississippi"]),
    (714, "Nashville", (-86.78, 36.16), ["Cumberland River", "Ohio River", "Mississippi"]),
    (703, "Grand Junction", (-108.5506, 39.0639), ["Colorado River"]),
    (703, "Aspen", (-106.82, 39.19), ["Roaring Fork River", "Colorado River"]),
    (703, "Flagstaff", (-111.65, 35.2), ["Little Colorado River", "Colorado River"]),
    (703, "Salt Lake City", (-111.891, 40.7608), ["Jordan River"]),
    (703, "Logan", (-111.8338, 41.737), ["Bear River"]),
]


@pytest.mark.parametrize("region,place,start,expected", JOURNEYS, ids=[j[1] for j in JOURNEYS])
def test_names_along_journey(named, region, place, start, expected):
    net, result, _ = named(region)
    reach, _ = net.nearest_reach(*start)
    met = []
    for index in net.trace(reach):
        name = result.names[result.index[index]] if result.index[index] != names.NO_NAME else None
        if name is not None and (not met or met[-1] != name):
            met.append(name)
    assert met == expected


def test_a_name_rarely_returns_after_another_river_took_over(named):
    """Down a journey a river's stretch should be unbroken: no Missouri, Kansas, Missouri.

    The sources themselves break this in a few places (Natural Earth labels a
    stretch above the South Fork Republican as the Republican), so it is held
    to a small share of journeys rather than to none.
    """
    for region in (714, 703):
        net, result, _ = named(region)
        starts = range(0, len(net), max(1, len(net) // 2000))
        broken = 0
        for start in starts:
            seen, last = set(), None
            for index in net.trace(start):
                name = int(result.index[index])
                if name == names.NO_NAME or name == last:
                    continue
                if name in seen:
                    broken += 1
                    break
                seen.add(name)
                last = name
        assert broken / len(starts) < 0.01, f"region {region}: {broken} of {len(starts)} journeys"


@pytest.mark.parametrize("region,order_6_up,order_4_up", [(714, 0.95, 0.65), (703, 0.75, 0.40)])
def test_named_coverage(named, region, order_6_up, order_4_up):
    net, result, stats = named(region)
    has_name = result.index != names.NO_NAME
    assert has_name[net.order >= 6].mean() > order_6_up
    assert has_name[net.order >= 4].mean() > order_4_up
    assert stats["ambiguous"] < 0.2 * stats["named_stream"]
