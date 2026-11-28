"""Pack a folder of built data files into one file for the app to bundle.

usage: python pack_out.py <built folder> <pack file>
"""
import sys

from raindrop_pipeline.pack import write_pack

if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    count, size = write_pack(sys.argv[1], sys.argv[2])
    print(f"packed {count} files, {size / 1e6:.1f} MB, into {sys.argv[2]}")
