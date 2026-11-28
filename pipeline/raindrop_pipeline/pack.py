"""One file holding a whole folder of built data files, for bundling in the app.

Layout, little-endian:

    magic    4 bytes  b"RDPK"
    version  u8       1
    padding  3 bytes  zero
    count    u32      number of files
    then for each file, sorted by path:
        path length  u16
        path         UTF-8, relative to the data root, with forward slashes ("tiles/-105/39.bin")
        offset       u64  from the start of the pack
        length       u32
    then the files' bytes, in the same order.

The app reads the index once and takes each file's bytes straight out of the pack.
"""
import os
import struct

MAGIC = b"RDPK"
VERSION = 1


def collect(root):
    """Every file below root as (path with forward slashes, absolute path), sorted by path."""
    found = []
    for folder, _, names in os.walk(root):
        for name in names:
            if name.startswith("."):
                continue
            full = os.path.join(folder, name)
            found.append((os.path.relpath(full, root).replace(os.sep, "/"), full))
    return sorted(found)


def write_pack(root, destination):
    """Pack every file below root into destination. Returns (file count, bytes written)."""
    files = collect(root)
    paths = [path.encode("utf-8") for path, _ in files]
    sizes = [os.path.getsize(full) for _, full in files]
    offset = 12 + sum(2 + len(path) + 8 + 4 for path in paths)
    with open(destination, "wb") as out:
        out.write(MAGIC + struct.pack("<B3xI", VERSION, len(files)))
        for path, size in zip(paths, sizes):
            out.write(struct.pack("<H", len(path)) + path + struct.pack("<QI", offset, size))
            offset += size
        for _, full in files:
            with open(full, "rb") as source:
                out.write(source.read())
    return len(files), offset


def read_index(data):
    """The pack's index as {path: (offset, length)}. Raises ValueError on anything malformed."""
    if len(data) < 12 or data[:4] != MAGIC:
        raise ValueError("not a pack")
    version, count = struct.unpack_from("<B3xI", data, 4)
    if version != VERSION:
        raise ValueError(f"unsupported pack version {version}")
    index, position = {}, 12
    for _ in range(count):
        (length,) = struct.unpack_from("<H", data, position)
        path = data[position + 2 : position + 2 + length].decode("utf-8")
        offset, size = struct.unpack_from("<QI", data, position + 2 + length)
        if offset + size > len(data):
            raise ValueError(f"{path} runs past the end of the pack")
        index[path] = (offset, size)
        position += 2 + length + 12
    return index
