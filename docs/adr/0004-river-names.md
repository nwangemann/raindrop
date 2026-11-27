# ADR 4: River names from Natural Earth lines and GeoNames points

Date: 2026-11-27. Status: accepted; implemented in the pipeline (`names.py`, `shapefile.py`, `geonames.py`) and measured on two regions. The names are not yet written into the data files.

## Context

The river network (ADR 2) has no names. A journey is told as named stages ("South Platte, Platte, Missouri, Mississippi"), so every reach needs the name of its river where one exists. Two open sources carry names and neither is tied to the network:

- **Natural Earth** 10m river and lake centrelines (public domain): about 6,400 line features, drawn for maps at 1:10 million, so a line can lie a kilometre or two from the real channel. Large rivers only. Names are bare ("Missouri"); the North America supplement also has full names.
- **GeoNames** (CC BY 4.0): about 1.3 million named streams worldwide, each a single point with a full name ("Cherry Creek"). The point is the stream's mouth.

OpenStreetMap has names on lines for far more streams, but its share-alike licence would extend to the data files, and matching lines to lines at that scale is a larger job. It stays the fallback.

## Decision

Name reaches in two passes, lines first.

**Lines.** Sample five points along each reach. A reach takes a line's name when at least three samples have that line as their nearest within 3 km. The votes are then made consistent along *main-stem chains* (going upstream, a chain follows the tributary that drains the larger area):

- a short stretch between two stretches of one name takes that name, and so does a short unnamed gap;
- a named stretch under 10 km takes its neighbour's name or loses its name;
- a short stretch at the foot of a tributary that carries the name of the river it joins loses it, since the larger river's line was simply the nearest;
- a river keeps its name across a junction with a larger tributary and to the end of the network.

**Points.** A point is used only if it lies within 300 m of the downstream end of a reach at a junction or at the end of the network. There:

- one name and one unnamed tributary: the name is that tributary's, and with the main river unnamed too it goes to the smaller stream;
- two names and two unnamed tributaries are paired only by compass words (North Fork from the north); otherwise both are left unnamed;
- a name runs up the stream's main stem until another name begins, and stops below a fork whose other branch is unnamed and of similar size.

A point with the same name as a line-named stretch, within 10 km of that stretch's downstream end, supplies its full name ("Missouri" becomes "Missouri River").

**Showing a line name.** A name that came from a line alone is bare ("Platte"). The North America archive has a full-name column; the full name is used when it is the same river ("Platte River"). Otherwise "River" is added unless a word in the name already says what it is ("Rio Grande" stays). Names confirmed by a gazetteer point keep the gazetteer's spelling.

**Lakes.** The lake outlines (ADR 2's dataset) have no names. Two sources name them, in this order:

- Natural Earth's 10m lakes and its North America supplement (public domain): about 1,700 named outlines, each marked lake or reservoir. A reach whose middle lies inside one takes its name, so a chain of reservoirs that the river dataset draws as one water body still gets each reservoir's name. The body's other reaches take the name too when all its named reaches agree, because these outlines are coarse and miss narrow arms.
- GeoNames lake and reservoir points, for a water body no outline names. The points inside it are candidates. One candidate wins outright. Among several, one wins only if the gazetteer lists at least twice as many alternate names for it as for any other, a rough sign of how well known it is: a big lake's outline also holds drowned ponds and side reservoirs. Otherwise the lake stays unnamed.

A reach in a lake carries the lake's name, or none, never the river's.

No new dependency: the shapefile and GeoNames readers are a few dozen lines each on the standard library and numpy.

## Result

On the two regions built so far (`pipeline/build_names.py`, a few seconds per region):

| Stream order | Mississippi region: reaches named | Colorado and Great Basin: reaches named |
|---|---|---|
| 2 | 32% | 15% |
| 3 | 41% | 22% |
| 4 | 51% | 28% |
| 5 | 77% | 45% |
| 6 | 94% | 72% |
| 7 and above | 100% | 88 to 100% |
| 4 and above together | 68% | 43% |

Eleven known journeys get the expected sequence of rivers, for example Denver: Cherry Creek, South Platte, Platte River, Missouri River, Mississippi; Aspen: Roaring Fork River, Colorado River.

## Consequences

- Large rivers are named almost everywhere; small streams about a third of the time in a wet region and less in a dry one. This coverage is accepted: no further name source is added, and an unnamed stretch is described by the river it leads to ("a tributary of the Colorado River").
- How often a name from a point lands on the wrong stream is not measured. The rules above prefer leaving a stream unnamed. The cases known to go wrong: a tributary larger than the named river it joins takes the river's name upstream of the junction when the gazetteer has no point there, and a stream missing from the network whose mouth happens to lie at another junction gives that junction's tributary its name.
- Natural Earth has its own oddities, which are copied: a stretch above the South Fork Republican is labelled Republican. About one journey in 200 in the Mississippi region meets a name, then another, then the first again.
- Adding "River" to a bare name is right for English names and clumsy for others ("Chang Jiang River"). Outside North America the line archive has English names in another column, not yet used.
- Lakes: 81% of in-lake reaches are named in the Mississippi region and 87% in the Colorado and Great Basin region (242 of 314 and 35 of 52 water bodies with a traced reach; Natural Earth names 138 and 26 of them, GeoNames points the rest). How often a lake name is wrong is not measured. The points alone got Lake Barkley and Blue Mesa Reservoir wrong and left reservoir chains unnamed; the outlines fixed those. Known to remain: one Mississippi navigation pool named after a backwater ("Bay De Charles"), Lake Sharpe unnamed (it is in neither outline file), and Lake Havasu marked as a lake, not a reservoir, as Natural Earth has it. Small gaps between pieces of one lake are closed in the app.
- GeoNames requires attribution in the app. The gazetteer download is 423 MB; the pipeline keeps an 84 MB extract of streams and lakes beside it.
