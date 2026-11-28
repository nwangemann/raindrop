import pytest

from raindrop_pipeline.pack import read_index, write_pack


def test_a_pack_gives_back_every_file(tmp_path):
    root = tmp_path / "out"
    (root / "tiles" / "-105").mkdir(parents=True)
    (root / "trunk").mkdir()
    (root / "tiles" / "-105" / "39.bin").write_bytes(b"tile bytes")
    (root / "trunk" / "714.bin").write_bytes(b"\x00\x01trunk")
    (root / ".DS_Store").write_bytes(b"junk")
    pack = tmp_path / "rivers.pack"

    count, size = write_pack(str(root), str(pack))

    data = pack.read_bytes()
    assert (count, size) == (2, len(data))
    index = read_index(data)
    assert sorted(index) == ["tiles/-105/39.bin", "trunk/714.bin"]
    offset, length = index["tiles/-105/39.bin"]
    assert data[offset : offset + length] == b"tile bytes"
    offset, length = index["trunk/714.bin"]
    assert data[offset : offset + length] == b"\x00\x01trunk"


def test_an_empty_folder_makes_an_empty_pack(tmp_path):
    (tmp_path / "out").mkdir()
    pack = tmp_path / "rivers.pack"
    assert write_pack(str(tmp_path / "out"), str(pack))[0] == 0
    assert read_index(pack.read_bytes()) == {}


def test_a_damaged_pack_is_refused(tmp_path):
    root = tmp_path / "out"
    root.mkdir()
    (root / "a.bin").write_bytes(b"12345678")
    pack = tmp_path / "rivers.pack"
    write_pack(str(root), str(pack))
    data = pack.read_bytes()
    with pytest.raises(ValueError):
        read_index(b"nope" + data[4:])
    with pytest.raises(ValueError):
        read_index(data[:-3])
    with pytest.raises(ValueError):
        read_index(data[:4] + b"\x09" + data[5:])
