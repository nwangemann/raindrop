import numpy as np

from raindrop_pipeline import encode


def test_simplify_drops_collinear_points():
    line = np.array([[0, 0], [1, 0], [2, 0], [3, 0]])
    assert encode.simplify(line, 0.1).tolist() == [[0, 0], [3, 0]]


def test_simplify_keeps_corners_beyond_tolerance():
    line = np.array([[0, 0], [5, 4], [10, 0]])
    assert len(encode.simplify(line, 3.9)) == 3
    assert len(encode.simplify(line, 4.1)) == 2


def test_simplify_keeps_endpoints_of_closed_loop():
    line = np.array([[0, 0], [5, 5], [0, 0]])
    assert encode.simplify(line, 1).tolist() == line.tolist()


def test_zigzag_round_trip():
    values = np.array([0, -1, 1, -2, 2, 2**40, -(2**40)])
    assert encode.zigzag(values).tolist()[:5] == [0, 1, 2, 3, 4]
    assert encode.unzigzag(encode.zigzag(values)).tolist() == values.tolist()


def test_varint_sizes_and_round_trip():
    values = np.array([0, 127, 128, 16383, 16384, 2**35], dtype=np.uint64)
    data = encode.varints(values)
    assert len(data) == 1 + 1 + 2 + 2 + 3 + 6
    decoded, pos = encode.read_varints(data, len(values))
    assert decoded.tolist() == values.tolist() and pos == len(data)


def test_line_round_trip():
    line = np.array([[-10499030, 3973920], [-10499000, 3973900], [-10498000, 3975000]])
    data = encode.encode_line(line)
    decoded, pos = encode.decode_line(data)
    assert decoded.tolist() == line.tolist() and pos == len(data)
    # Two lines back to back decode independently.
    both = data + encode.encode_line(line[::-1])
    first, pos = encode.decode_line(both)
    second, _ = encode.decode_line(both, pos)
    assert second.tolist() == line[::-1].tolist()
