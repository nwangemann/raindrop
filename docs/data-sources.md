# Data sources

**Status: candidates, not yet in use.** No dataset is downloaded or bundled yet. Licences below are to be confirmed against each provider's current terms before anything is built on them.

| Need | Candidate | Notes |
|---|---|---|
| River network with downstream links | HydroRIVERS (HydroSHEDS) | Global except Antarctica. Each segment points to the next one downstream. About 500 m source resolution. Has no river names. |
| Lakes and reservoirs | HydroLAKES | To recognise when a path passes through a lake. |
| River and lake names | OpenStreetMap, Natural Earth | Matched onto the network by position. OSM is ODbL and needs attribution. |
| Base map | Apple MapKit | Shown under Apple's terms; attribution is drawn by the map itself. |

## Known limits of this approach

- Small streams are often unnamed in the source data.
- About a fifth of land drains to inland basins and never reaches the sea.
- Dams, canals, diversions and underground drainage are not modelled.
- The first leg, from the tapped point to the first mapped channel, is an approximation.
