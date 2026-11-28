# Data sources

**Status: all sources are chosen and in use on two regions.** The river network and its lakes are GEOGLOWS v2 (see ADR 2). Names come from Natural Earth and GeoNames (see ADR 4), and the coastline and sea names from Natural Earth. No data is bundled in the app: it fetches the built files, and its about screen credits every source below that requires it. Licences were read from the providers' own documents on 2026-11-27.

## River network (needs downstream links)

| Candidate | Licence | Fit |
|---|---|---|
| **GEOGLOWS v2** hydrography (about 7 million reaches, derived from TDX-Hydro) | CC BY 4.0 for GEOGLOWS; it lists its source, TDX-Hydro (US National Geospatial-Intelligence Agency), as CC BY-SA 4.0 | Open. Commercial use and redistribution of derived files are allowed with attribution. Derived data files are probably share-alike. Large downloads: per-region GeoPackages of 0.4 to 1.2 GB, or one simplified global file of 2.1 GB. |
| **HydroRIVERS v1.0** (HydroSHEDS; 8.5 million reaches) | HydroSHEDS v1 licence agreement (WWF), a custom licence | Free for commercial use, but restrictive: no stand-alone distribution, end users must be bound by an equally protective licence, the licensee must guard against copying and keep end-user records, and WWF may terminate at will. A poor match for openly hosted data files and a public repository. Small downloads (66 MB for North America, 544 MB global). |

Sources: the `licenses.md` file at the root of the public `geoglows-v2` bucket; Appendix A and Exhibit B of the HydroSHEDS Technical Documentation v1.4.

## Other layers

| Need | Candidate | Licence |
|---|---|---|
| Lakes and reservoirs (considered, not used) | HydroLAKES v1.0 | CC BY 4.0 (stated on its product page) |
| Lakes and reservoirs: outlines, inflows and outflow (in use) | GEOGLOWS v2 lakes | As GEOGLOWS above |
| Names of major rivers (in use) | Natural Earth 10m rivers and lake centerlines, plus its North America supplement; 2 MB and 3 MB from `naciscdn.org/naturalearth/10m/physical/` | Public domain; no attribution required |
| Names of large lakes and reservoirs (in use) | Natural Earth 10m lakes, plus its North America supplement; 2 MB and 1 MB from the same folder | Public domain; no attribution required |
| Coastline, to tell a river mouth from an inland end (in use) | Natural Earth 10m coastline; 3 MB from the same folder | Public domain; no attribution required |
| Names of seas, gulfs and bays (in use) | Natural Earth 10m marine areas (`ne_10m_geography_marine_polys`); 1 MB from the same folder | Public domain; no attribution required |
| Names of smaller streams and of lakes (in use) | GeoNames `allCountries.zip` (423 MB): streams, lakes and reservoirs as named points | CC BY 4.0: the app must credit GeoNames |
| Names (considered, not used) | OpenStreetMap | ODbL: attribution, and share-alike for data built on it |
| Base map, and the name of the sea for a drop that lands in it | Apple MapKit and the system's place lookup | Apple's terms; attribution is drawn by the map |

## Names

Neither name source is tied to the river network, so names are matched onto reaches by position: a reach running along a Natural Earth line takes its name, and a GeoNames stream point, which marks the stream's mouth, names the tributary that ends there. The rules and their limits are in [ADR 4](adr/0004-river-names.md).

Measured coverage: in the Mississippi region 94 percent of reaches of stream order 6 and every reach of order 7 and above are named, 68 percent of order 4 and above, and 44 percent of all reaches. In the drier Colorado and Great Basin region the figures are 72 percent at order 6, 43 percent at order 4 and above, and 24 percent overall. How often a small stream gets the wrong name has not been measured.

## What the river data looks like

Measured on region 714 (the Mississippi basin): 223,906 reaches, stream orders 2 to 9 (the smallest headwater channels are not in the data), 91 million vertices, 829,000 km of channel. Every reach leads to an outlet and there are no cycles. The companion lakes file marks 314 lakes with the reaches that run through them and their outlet; it has no lake names.

Two properties of the geometry that the pipeline has to handle: each reach is a multi-part line whose parts run downstream to upstream, and a lowest-order reach includes its headwater streams as extra parts (102,032 of them in this region). After separating main channels from headwaters, every reach ends exactly where the next begins, and geometry lengths match the length attribute to within 0.2 percent.

A second region, 703 (the Colorado River and the Great Basin), has 74,226 reaches and builds into 145 tiles (median 40 KB) and a 141 KB trunk. Thirteen of those tiles lie on the Continental Divide and are shared with region 714; each holds both regions' reaches, and a journey from either side of the divide reads only its own region's trunk. The two regions together are 556 tiles, 22.1 MB. It confirms the same properties, and that inland endings work: journeys from Salt Lake City, Provo and Logan end in the Great Salt Lake, Palm Springs ends in the Salton Sea, and Furnace Creek ends in Death Valley's Badwater Basin. Journeys on the Colorado reach the head of the Gulf of California.

In both regions no reach flows into another region. Whether that holds for every region is not yet checked.

The data marks the end of a network but not what kind of end it is. The lakes file gives each lake's outline, the reaches that feed it and the reach that leaves it. From these the pipeline marks every reach that runs through a lake (7,396 reaches in region 714, 2,188 in region 703) and every network that ends inside one (16 and 11): journeys from Salt Lake City and Provo end in the Great Salt Lake, Palm Springs in the Salton Sea, and a journey down the Colorado passes through Lake Powell, Lake Mead, Lake Mohave and Lake Havasu. Both marks are stored in the data files. The file's own inland-lake flag is not used: it is set on lakes that the network flows out of. An inland sink with no lake, such as Badwater Basin, looks the same as a river mouth; telling them apart will need a coastline. Lakes are not named yet, and only the larger ones are in the file (none of Denver's reservoirs, for example).

## Known limits of this approach

- Small streams are often unnamed in the source data.
- About a fifth of land drains to inland basins and never reaches the sea.
- Dams, canals, diversions and underground drainage are not modelled.
- The first leg, from the tapped point to the first mapped channel, is an approximation.

## Test fixtures

`RaindropCore/Tests/RaindropCoreTests/Fixtures/` holds three tiles and two trunk files built from GEOGLOWS v2 hydrography (derived from TDX-Hydro), simplified and re-encoded by this project's pipeline, with names from Natural Earth and GeoNames (CC BY 4.0). They are distributed under CC BY-SA 4.0.

## Data packed into the app

`scripts/pack-data.sh` writes `Raindrop/rivers.pack`, the built data files in one file, for a demo build that needs no server. It is made from the sources above and carries their terms: GEOGLOWS v2 (CC BY 4.0) derived from TDX-Hydro (CC BY-SA 4.0), with names from Natural Earth (public domain) and GeoNames (CC BY 4.0). It is not checked into this repository, and a build that contains it should be shared only with the credits the about screen already shows and on share-alike terms for the data.
