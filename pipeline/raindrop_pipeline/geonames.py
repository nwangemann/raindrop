"""Named water features from the GeoNames gazetteer.

GeoNames publishes one tab-separated text file of every place it knows
(`allCountries.zip`, 1.8 GB unpacked). Each row is a point with a name, a
feature class and a feature code. Water is class H; this module keeps the
streams and the lakes.

A stream's point is where the stream ends: its mouth. A lake's point is
somewhere on the lake.

The gazetteer says nothing about a feature's size. The number of alternate
names (other languages, older spellings) is kept as a rough sign of how well
known a feature is: Lake Powell has dozens, a stock pond none.
"""

from __future__ import annotations

import io
import os
import zipfile
from dataclasses import dataclass

import numpy as np

# Feature codes kept, from https://www.geonames.org/export/codes.html
STREAM_CODES = ("STM", "STMI", "STMC", "WAD")  # stream, intermittent stream, canalized stream, wadi
LAKE_CODES = ("LK", "LKI", "LKN", "LKNI", "RSV", "RSVI")  # lake, intermittent, salt, salt intermittent, reservoir

_ID, _NAME, _ALTERNATES, _LAT, _LON, _CLASS, _CODE, _COUNTRY = 0, 1, 3, 4, 5, 6, 7, 8


@dataclass
class Places:
    ids: np.ndarray  # int64 GeoNames id
    names: list[str]
    lon: np.ndarray  # float64 degrees
    lat: np.ndarray
    codes: np.ndarray  # str
    countries: np.ndarray  # str, ISO 3166 two-letter code
    alternates: np.ndarray  # int32, how many alternate names the gazetteer lists

    def __len__(self) -> int:
        return len(self.ids)

    def select(self, mask: np.ndarray) -> "Places":
        keep = np.flatnonzero(mask)
        return Places(
            self.ids[keep], [self.names[i] for i in keep.tolist()], self.lon[keep], self.lat[keep],
            self.codes[keep], self.countries[keep], self.alternates[keep],
        )

    def within(self, west: float, south: float, east: float, north: float) -> "Places":
        return self.select((self.lon >= west) & (self.lon <= east) & (self.lat >= south) & (self.lat <= north))

    def with_codes(self, codes: tuple[str, ...]) -> "Places":
        return self.select(np.isin(self.codes, codes))


def water_rows(lines, codes: tuple[str, ...] = STREAM_CODES + LAKE_CODES):
    """Yield (id, name, lat, lon, code, country, alternate name count) text fields for the wanted water features."""
    wanted = {code.encode() for code in codes}
    for raw in lines:
        fields = raw.rstrip(b"\r\n").split(b"\t")
        if len(fields) > _COUNTRY and fields[_CLASS] == b"H" and fields[_CODE] in wanted and fields[_NAME]:
            alternates = len([name for name in fields[_ALTERNATES].split(b",") if name])
            yield tuple(fields[i].decode("utf-8") for i in (_ID, _NAME, _LAT, _LON, _CODE, _COUNTRY)) + (str(alternates),)


def _parse(rows) -> Places:
    ids, names, lon, lat, codes, countries, alternates = [], [], [], [], [], [], []
    for place_id, name, latitude, longitude, code, country, alternate_count in rows:
        ids.append(int(place_id))
        names.append(name)
        lat.append(float(latitude))
        lon.append(float(longitude))
        codes.append(code)
        countries.append(country)
        alternates.append(int(alternate_count))
    return Places(
        np.array(ids, dtype=np.int64), names, np.array(lon, dtype=np.float64), np.array(lat, dtype=np.float64),
        np.array(codes, dtype="U5"), np.array(countries, dtype="U2"), np.array(alternates, dtype=np.int32),
    )


def read_zip(path: str) -> Places:
    """Streams and lakes from a GeoNames dump (`allCountries.zip` or one country's file)."""
    with zipfile.ZipFile(path) as archive:
        members = [name for name in archive.namelist() if name.endswith(".txt") and "readme" not in name.lower()]
        if len(members) != 1:
            raise ValueError(f"expected one data file in {path}, found {len(members)}")
        with archive.open(members[0]) as handle:
            return _parse(water_rows(handle))


def load_cached(zip_path: str) -> Places:
    """Like `read_zip`, keeping the extracted rows in a small file beside the archive."""
    cache = zip_path + ".water.v2.tsv"
    if not (os.path.exists(cache) and os.path.getmtime(cache) >= os.path.getmtime(zip_path)):
        with zipfile.ZipFile(zip_path) as archive:
            members = [name for name in archive.namelist() if name.endswith(".txt") and "readme" not in name.lower()]
            if len(members) != 1:
                raise ValueError(f"expected one data file in {zip_path}, found {len(members)}")
            with archive.open(members[0]) as handle, open(cache + ".part", "w", encoding="utf-8") as out:
                for row in water_rows(handle):
                    out.write("\t".join(row) + "\n")
        os.replace(cache + ".part", cache)
    with io.open(cache, encoding="utf-8") as handle:
        return _parse(tuple(line.rstrip("\n").split("\t")) for line in handle)
