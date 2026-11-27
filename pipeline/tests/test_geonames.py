import os
import zipfile

import pytest

from raindrop_pipeline import geonames

# id, name, asciiname, alternatenames, lat, lon, class, code, country, then ten more columns.
ROWS = [
    ("5777561", "Logan River", "41.74132", "-111.95467", "H", "STM", "US"),
    ("5775376", "Great Salt Lake", "41.16266", "-112.53491", "H", "LK", "US"),
    ("5780993", "Salt Lake City", "40.76078", "-111.89105", "P", "PPLA", "US"),
    ("101", "Wādī al Ḩamḑ", "25.9", "36.6", "H", "WAD", "SA"),
    ("102", "Some Bay", "10.0", "10.0", "H", "BAY", "XX"),
    ("103", "", "10.0", "10.0", "H", "STM", "XX"),
    ("104", "Río Niño", "-5.5", "-80.25", "H", "STMI", "PE"),
]


def dump(path: str) -> str:
    lines = []
    for place_id, name, lat, lon, feature_class, code, country in ROWS:
        fields = [place_id, name, name, "alt1,alt2" if code == "LK" else "", lat, lon, feature_class, code, country] + [""] * 10
        lines.append("\t".join(fields))
    with zipfile.ZipFile(path, "w") as archive:
        archive.writestr("allCountries.txt", "\n".join(lines) + "\n")
    return path


def test_reads_named_streams_and_lakes_only(tmp_path):
    places = geonames.read_zip(dump(str(tmp_path / "allCountries.zip")))
    assert places.names == ["Logan River", "Great Salt Lake", "Wādī al Ḩamḑ", "Río Niño"]
    assert places.ids.tolist() == [5777561, 5775376, 101, 104]
    assert places.codes.tolist() == ["STM", "LK", "WAD", "STMI"]
    assert places.countries.tolist() == ["US", "US", "SA", "PE"]
    assert places.alternates.tolist() == [0, 2, 0, 0]
    assert places.lon[0] == pytest.approx(-111.95467) and places.lat[0] == pytest.approx(41.74132)


def test_filters_by_code_and_box(tmp_path):
    places = geonames.read_zip(dump(str(tmp_path / "allCountries.zip")))
    assert places.with_codes(geonames.STREAM_CODES).names == ["Logan River", "Wādī al Ḩamḑ", "Río Niño"]
    assert places.with_codes(geonames.LAKE_CODES).names == ["Great Salt Lake"]
    assert places.within(-113, 40, -111, 42).names == ["Logan River", "Great Salt Lake"]
    assert len(places.within(0, 0, 1, 1)) == 0


def test_cache_is_written_once_and_gives_the_same_places(tmp_path):
    path = dump(str(tmp_path / "allCountries.zip"))
    first = geonames.load_cached(path)
    cache = path + ".water.v2.tsv"
    assert os.path.exists(cache)
    stamp = os.path.getmtime(cache)
    second = geonames.load_cached(path)
    assert os.path.getmtime(cache) == stamp
    assert second.names == first.names == geonames.read_zip(path).names
    assert second.lon.tolist() == first.lon.tolist() and second.codes.tolist() == first.codes.tolist()
    assert second.alternates.tolist() == first.alternates.tolist() == [0, 2, 0, 0]


def test_rejects_archive_without_one_data_file(tmp_path):
    path = str(tmp_path / "empty.zip")
    with zipfile.ZipFile(path, "w") as archive:
        archive.writestr("readme.txt", "nothing here")
    with pytest.raises(ValueError):
        geonames.read_zip(path)
