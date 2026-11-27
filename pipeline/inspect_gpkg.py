"""Print tables, row counts and extents of GeoPackage files. Pass -v for columns and sample rows."""

import sqlite3
import sys

verbose = "-v" in sys.argv
for path in (a for a in sys.argv[1:] if not a.startswith("-")):
    db = sqlite3.connect(f"file:{path}?mode=ro", uri=True)
    print("##", path.split("/")[-1])
    for name, kind, minx, miny, maxx, maxy in db.execute(
        "select table_name, data_type, min_x, min_y, max_x, max_y from gpkg_contents"
    ):
        count = db.execute(f'select count(*) from "{name}"').fetchone()[0]
        print(f"  {name} ({kind}) rows={count} bbox=({minx},{miny},{maxx},{maxy})")
        if verbose:
            cursor = db.execute(f'select * from "{name}" limit 3')
            print("   columns:", ", ".join(d[0] for d in cursor.description))
            for row in cursor:
                print("   ", [f"<{len(v)} bytes>" if isinstance(v, bytes) else v for v in row])
    db.close()
