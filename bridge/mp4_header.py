"""Make a song's file say how long it really is."""

from __future__ import annotations

from collections.abc import AsyncIterator

_PARENTS = {b"moov", b"trak", b"edts", b"mdia", b"minf", b"stbl"}
# Where a box keeps its length: offset and width, in the 32-bit and the 64-bit layout.
_LENGTHS = {
    b"mvhd": ((16, 4), (24, 8)),
    b"tkhd": ((20, 4), (28, 8)),
    b"mdhd": ((16, 4), (24, 8)),
    b"elst": ((8, 4), (8, 8)),
}


def _boxes(data: bytes, at: int, end: int):
    while at + 8 <= end:
        size = int.from_bytes(data[at:at + 4], "big")
        if not 8 <= size <= end - at:
            return
        kind = data[at + 4:at + 8]
        yield kind, at + 8
        if kind in _PARENTS:
            yield from _boxes(data, at + 8, at + size)
        at += size


def honest_length(start: bytes) -> bytes:
    """Clear the length a header claims for sound that comes after it.

    YouTube sends a song in pieces and still writes its full length in the header.
    Apple's player adds the two up, so every song would be followed by a silence as
    long as the song. The size stays the same, so byte ranges still fit.
    """
    boxes = list(_boxes(start, 0, len(start)))
    in_header = sum(int.from_bytes(start[body + 8:body + 12], "big") for kind, body in boxes if kind == b"stsz")
    if in_header or not any(kind == b"mvex" for kind, _ in boxes):
        return start
    fixed = bytearray(start)
    for kind, body in boxes:
        if kind not in _LENGTHS or start[body] > 1:
            continue
        if kind == b"elst" and int.from_bytes(start[body + 4:body + 8], "big") != 1:
            continue
        offset, width = _LENGTHS[kind][start[body]]
        fixed[body + offset:body + offset + width] = bytes(width)
    return bytes(fixed)


async def from_start(chunks: AsyncIterator[bytes]) -> AsyncIterator[bytes]:
    """Pass a file on from its first byte. The whole header is in the first chunk."""
    first = True
    async for chunk in chunks:
        yield honest_length(chunk) if first else chunk
        first = False
