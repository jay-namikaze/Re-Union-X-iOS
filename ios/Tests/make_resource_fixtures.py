"""Write tiny synthetic fixtures, without data from any game."""
import plistlib
import struct
import sys
import zlib
import zipfile
from pathlib import Path

root = Path(sys.argv[1])
tree = root / "resources"
tiles = tree / "map" / "FIXTURE" / "FIXTURE_base1"
tiles.mkdir(parents=True)

def btf(kind, width, height, raw):
    header = bytearray(38 if kind == 8 else 40)
    header[:4] = b"\x89BTF"
    header[16] = kind
    struct.pack_into("<6H", header, 22, width, height, 0, 0, width, height)
    if kind != 8:
        struct.pack_into("<H", header, 34, 1)
    return bytes(header) + (raw if kind == 1 else zlib.compress(raw))

for i, kind in enumerate((8, 9), 1):
    raw = bytes([24, 40, 50, 255])
    raw = raw * 256 * 256 if kind == 8 else raw + bytes(256 * 256)
    (tiles / f"FIXTURE_base1_{i:03}.png").write_bytes(btf(kind, 256, 256, raw))

(tiles / "FIXTURE_base1_003.png").write_bytes(btf(1, 1, 1, bytes(5)))

info = bytearray(40 + 52)
info[:4] = b"BMI\0"
info[16:23] = b"FIXTURE"
struct.pack_into("<H", info, 12, 1)
info[40:47] = b"FIXTURE"
info[56:63] = b"overlay"
struct.pack_into("<IIiiI", info, 72, 2, 1, 10, -2, 0)
(tiles.parent / "FIXTURE_overlay.png").write_bytes(btf(1, 2, 1, bytes([0, 0, 32, 64, 0, 0])))
(tiles.parent / "room_cls.bin").write_bytes(struct.pack("<4s3I", b"CLS\0", 2, 1, 1) + bytes([0x80]))
(tiles.parent / "room_jmp.bin").write_bytes(struct.pack("<4s10i", b"JMP\0", 1, 0, 0, 0, 1, 1, 2, 3, 4, 5))
struct.pack_into("<II", info, 32, 600, 256)
(tiles.parent / "room_info.bin").write_bytes(info)
(tree / "sprite.btf").write_bytes(btf(1, 2, 1, bytes([0, 0, 32, 64, 0, 0])))
(tree / "sprite.plist").write_bytes(plistlib.dumps({
    "metadata": {"format": 2, "textureFileName": "sprite.btf"},
    "frames": {
        "frame_1": {"frame": "{{0,0},{1,1}}", "rotated": False},
        "frame_2": {"frame": "{{1,0},{1,1}}", "rotated": False},
    },
}))
with zipfile.ZipFile(root / "resources.zip", "w", compression=zipfile.ZIP_DEFLATED) as archive:
    for file in tree.rglob("*"):
        if file.is_file():
            archive.write(file, "bundle/" + file.relative_to(tree).as_posix())
