"""Verify the executable's ARM64 Mach-O LC_MAIN stack request, without running it."""
import argparse
import struct
from pathlib import Path

HEADER = struct.Struct("<8I")
COMMAND = struct.Struct("<2I")
ENTRY = struct.Struct("<IIQQ")
LC_MAIN = 0x80000028
ARM64 = 0x0100000C
MH_EXECUTE = 2


def requested_stack(path):
    with path.open("rb") as stream:
        header = stream.read(HEADER.size)
        if len(header) != HEADER.size:
            raise ValueError("incomplete Mach-O header")
        magic, cpu, _, kind, count, size, _, _ = HEADER.unpack(header)
        if (magic, cpu, kind) != (0xFEEDFACF, ARM64, MH_EXECUTE):
            raise ValueError("expected an ARM64 Mach-O executable")
        if not count or size < count * COMMAND.size or size > 16 * 1024 * 1024:
            raise ValueError("invalid load command table size")
        data = stream.read(size)
    if len(data) != size:
        raise ValueError("truncated Mach-O load commands")
    cursor = 0
    found = []
    for _ in range(count):
        if cursor + COMMAND.size > size:
            raise ValueError("truncated load command")
        command, length = COMMAND.unpack_from(data, cursor)
        if length < COMMAND.size or length % 8 or length > size - cursor:
            raise ValueError("invalid load command length")
        if command == LC_MAIN:
            if length != ENTRY.size:
                raise ValueError("invalid LC_MAIN size")
            found.append(ENTRY.unpack_from(data, cursor)[3])
        cursor += length
    if cursor != size or len(found) != 1:
        raise ValueError("expected exactly one LC_MAIN in the load command table")
    return found[0]


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("executable", type=Path)
    parser.add_argument("expected", type=lambda v: int(v, 0))
    args = parser.parse_args()
    try:
        actual = requested_stack(args.executable)
        if actual != args.expected:
            raise ValueError(f"LC_MAIN stack request is {actual}, expected {args.expected} bytes")
    except (OSError, ValueError) as error:
        parser.exit(1, f"error: {error}\n")
    print(f"Verified LC_MAIN stack request: {actual} bytes.")
