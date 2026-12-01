"""Generate a two-frame, single-layer LWF clip with no upstream game content."""
import lzma
import struct
import sys
from pathlib import Path

def words(*values):
    return struct.pack(f"<{len(values)}i", *values)

# GREE Format::Header table order. Keep empty tables explicit.
tables = [
    (b"_root\0pixel.png\0", 16), (b"", 0),
    (struct.pack("<4f", 0, 0, 2, 0), 2), (b"", 0), (b"", 0),
    (struct.pack("<f", 1), 1), (b"", 0),
    (words(3, 0), 1), (words(1, 1, 1, 1) + struct.pack("<f", 1), 1),
    (words(1, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1), 1),
    (words(0, 0), 1),
]
tables += [(b"", 0)] * 15  # bitmapEx through eventData
tables += [
    (words(0, 0, -1, 0, 0, 0, -1, 1), 2),  # place
    (b"", 0), (b"", 0), (b"", 0), (b"", 0),  # controlMove variants
    (words(0, 0, 0, 1), 2), (words(0, 1, 1, 1), 2),
    (b"", 0), (words(1, 0, 0, 0, 2, 0, 0), 1), (b"", 0),
    (words(0, 5, 6, 9), 2),
]
assert len(tables) == 37
header_size = 332
cursor = header_size
header = b"LWF\0\x14\x12\x11\x02" + words(4, 2, 30, 0, 0, 0)
for data, count in tables:
    header += words(cursor, count)
    cursor += len(data)
header += words(cursor)
assert len(header) == header_size
body = b"".join(data for data, _ in tables)
target = Path(sys.argv[1])
target.write_bytes(header + body)
compressed = bytearray(lzma.compress(body, format=lzma.FORMAT_ALONE))
struct.pack_into("<Q", compressed, 5, len(body))
target.with_suffix(".compressed.lwf").write_bytes(header[:7] + b"\x06" + header[8:] + compressed)
