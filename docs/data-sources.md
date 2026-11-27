# Data sources

**Status: under evaluation.** No dataset is downloaded or bundled yet. Licences below were read from the providers' own documents on 2026-11-27.

## River network (needs downstream links)

| Candidate | Licence | Fit |
|---|---|---|
| **GEOGLOWS v2** hydrography (about 7 million reaches, derived from TDX-Hydro) | CC BY 4.0 for GEOGLOWS; it lists its source, TDX-Hydro (US National Geospatial-Intelligence Agency), as CC BY-SA 4.0 | Open. Commercial use and redistribution of derived files are allowed with attribution. Derived data files are probably share-alike. Large downloads: per-region GeoPackages of 0.4 to 1.2 GB, or one simplified global file of 2.1 GB. |
| **HydroRIVERS v1.0** (HydroSHEDS; 8.5 million reaches) | HydroSHEDS v1 licence agreement (WWF), a custom licence | Free for commercial use, but restrictive: no stand-alone distribution, end users must be bound by an equally protective licence, the licensee must guard against copying and keep end-user records, and WWF may terminate at will. A poor match for openly hosted data files and a public repository. Small downloads (66 MB for North America, 544 MB global). |

Sources: the `licenses.md` file at the root of the public `geoglows-v2` bucket; Appendix A and Exhibit B of the HydroSHEDS Technical Documentation v1.4.

## Other layers

| Need | Candidate | Licence |
|---|---|---|
| Lakes and reservoirs | HydroLAKES v1.0 | CC BY 4.0 (stated on its product page) |
| Lakes (alternative) | GEOGLOWS v2 lakes | As GEOGLOWS above |
| Names of major rivers | Natural Earth 10m rivers and lake centerlines | Public domain; no attribution required |
| Names of smaller streams | GeoNames (hydrographic features as named points) | CC BY 4.0 |
| Names (fallback) | OpenStreetMap | ODbL: attribution, and share-alike for data built on it |
| Base map | Apple MapKit | Apple's terms; attribution is drawn by the map |

## Known limits of this approach

- Small streams are often unnamed in the source data.
- About a fifth of land drains to inland basins and never reaches the sea.
- Dams, canals, diversions and underground drainage are not modelled.
- The first leg, from the tapped point to the first mapped channel, is an approximation.
