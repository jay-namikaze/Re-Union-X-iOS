#!/usr/bin/env python3
"""Report bundle and Mach-O metadata from a locally held IPA without extracting it."""

import argparse
import json
import plistlib
import struct
import sys
import zipfile
from pathlib import PurePosixPath

ARM64 = 0x0100000C
CPU_NAMES = {ARM64: "arm64", 12: "arm", 0x01000007: "x86_64", 7: "x86"}
PLATFORMS = {1: "macOS", 2: "iOS", 6: "Mac Catalyst", 7: "iOS Simulator"}
FAT_MAGICS = {
    b"\xca\xfe\xba\xbe": (">", "IIIII"),
    b"\xca\xfe\xba\xbf": (">", "IIQQII"),
    b"\xbe\xba\xfe\xca": ("<", "IIIII"),
    b"\xbf\xba\xfe\xca": ("<", "IIQQII"),
}
THIN_MAGICS = {
    b"\xce\xfa\xed\xfe": ("<", 28),
    b"\xcf\xfa\xed\xfe": ("<", 32),
    b"\xfe\xed\xfa\xce": (">", 28),
    b"\xfe\xed\xfa\xcf": (">", 32),
}


def read_exact(stream, count):
    data = stream.read(count)
    if len(data) != count:
        raise ValueError("truncated executable metadata")
    return data


def version(value):
    return f"{value >> 16}.{(value >> 8) & 255}.{value & 255}"


def inspect_slice(stream, offset, size):
    if size < 28:
        raise ValueError("invalid Mach-O slice size")
    stream.seek(offset)
    magic = read_exact(stream, 4)
    if magic not in THIN_MAGICS:
        raise ValueError("unsupported Mach-O slice magic")
    endian, header_size = THIN_MAGICS[magic]
    if size < header_size:
        raise ValueError("truncated Mach-O header")
    cpu, subtype, file_type, count, length = struct.unpack_from(
        endian + "5I", read_exact(stream, header_size - 4)
    )
    if length > min(size - header_size, 1024 * 1024) or count > length // 8:
        raise ValueError("invalid Mach-O load command table")
    commands = read_exact(stream, length)
    result = {
        "cpu": CPU_NAMES.get(cpu, hex(cpu)),
        "cpu_subtype": subtype,
        "file_type": file_type,
        "platform": None,
        "minimum_os": None,
        "sdk": None,
        "cryptid": None,
        "linked_libraries": [],
    }
    cursor = 0
    for _ in range(count):
        if cursor + 8 > length:
            raise ValueError("truncated load command header")
        command, command_size = struct.unpack_from(endian + "II", commands, cursor)
        if command_size < 8 or cursor + command_size > length:
            raise ValueError("invalid load command size")
        record = commands[cursor:cursor + command_size]
        if command == 0x32:
            platform, minimum, sdk = struct.unpack_from(endian + "III", record, 8)
            result.update(platform=PLATFORMS.get(platform, platform),
                          minimum_os=version(minimum), sdk=version(sdk))
        elif command == 0x25 and result["platform"] is None:
            minimum, sdk = struct.unpack_from(endian + "II", record, 8)
            platform = "iOS Simulator" if cpu in (7, 0x01000007) else "iOS (legacy load command)"
            result.update(platform=platform, minimum_os=version(minimum), sdk=version(sdk))
        elif command in (0x21, 0x2C):
            result["cryptid"] = struct.unpack_from(endian + "I", record, 16)[0]
        elif command in (0xC, 0x80000018, 0x8000001F, 0x20, 0x80000023):
            name_offset = struct.unpack_from(endian + "I", record, 8)[0]
            if not 24 <= name_offset < command_size:
                raise ValueError("invalid dylib name offset")
            name, separator, _ = record[name_offset:].partition(b"\0")
            if not name or not separator:
                raise ValueError("invalid dylib name")
            result["linked_libraries"].append(name.decode("utf-8", errors="replace"))
        cursor += command_size
    if cursor != length:
        raise ValueError("load command size does not match Mach-O header")
    return result


def inspect_executable(stream, size):
    magic = read_exact(stream, 4)
    if magic not in FAT_MAGICS:
        return [inspect_slice(stream, 0, size)]
    endian, layout = FAT_MAGICS[magic]
    entry = struct.Struct(endian + layout)
    count = struct.unpack(endian + "I", read_exact(stream, 4))[0]
    table_end = 8 + count * entry.size
    if not 1 <= count <= 64 or table_end > size:
        raise ValueError("invalid universal Mach-O slice table")
    entries = list(entry.iter_unpack(read_exact(stream, count * entry.size)))
    slices = []
    for cpu, subtype, offset, length, *_ in sorted(entries, key=lambda fields: fields[2]):
        if offset < table_end or length > size - offset:
            raise ValueError("invalid or overlapping universal Mach-O slice")
        result = inspect_slice(stream, offset, length)
        if result["cpu"] != CPU_NAMES.get(cpu, hex(cpu)) or result["cpu_subtype"] != subtype:
            raise ValueError("universal Mach-O architecture disagrees with slice header")
        slices.append(result)
        table_end = offset + length
    return slices


def inspect_ipa(path):
    with zipfile.ZipFile(path) as ipa:
        names = ipa.namelist()
        plists = [
            name for name in names
            if len(PurePosixPath(name).parts) == 3
            and PurePosixPath(name).parts[0] == "Payload"
            and PurePosixPath(name).parts[1].endswith(".app")
            and PurePosixPath(name).name == "Info.plist"
        ]
        if len(plists) != 1:
            raise ValueError("expected exactly one top-level application Info.plist")
        if ipa.getinfo(plists[0]).file_size > 1024 * 1024:
            raise ValueError("application Info.plist exceeds 1 MiB")
        info = plistlib.loads(ipa.read(plists[0]))
        if not isinstance(info, dict) or info.get("CFBundlePackageType") != "APPL":
            raise ValueError("expected an application bundle plist")
        executable = info.get("CFBundleExecutable")
        if not isinstance(executable, str) or not executable or "/" in executable or executable in (".", ".."):
            raise ValueError("invalid CFBundleExecutable")
        name = str(PurePosixPath(plists[0]).with_name(executable))
        if names.count(name) != 1:
            raise ValueError("expected exactly one main executable")
        with ipa.open(name) as stream:
            slices = inspect_executable(stream, ipa.getinfo(name).file_size)
        return {
            "evidence": "local bundle metadata only",
            "bundle_id": info.get("CFBundleIdentifier"),
            "version": info.get("CFBundleShortVersionString"),
            "build": info.get("CFBundleVersion"),
            "minimum_os": info.get("MinimumOSVersion"),
            "slices": slices,
        }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("ipa", help="local IPA path")
    args = parser.parse_args()
    try:
        report = json.dumps(inspect_ipa(args.ipa), indent=2)
    except (OSError, KeyError, ValueError, TypeError, struct.error,
            plistlib.InvalidFileException, zipfile.BadZipFile, RuntimeError) as exc:
        print(f"IPA inspection failed: {exc}", file=sys.stderr)
        return 1
    print(report)
    return 0


if __name__ == "__main__":
    sys.exit(main())
