#!/usr/bin/env python3
"""Pack MADS's XEX-style segments into a flat 32K Atari 5200 cartridge image.

Every segment lands at its load address in a $4000-$BFFF image filled with
$FF. The build fails if a segment:
  - overlaps another one,
  - touches the FujiNet mailbox ($B000-$B7FF),
  - lies outside the cartridge, except RAM segments that are wholly inside
    the uninitialised range the label file names (A52_TILE_RAM..A52_TILE_END:
    tables the game fills at run time; nothing loads them),
and the image must carry the "FUJI" claim, $02 at $BFE7, $FF at $BFFD and an
entry address inside the ROM at $BFFE.

usage: mka52.py GAME.xex GAME.lab OUT.a52
"""

import sys
from pathlib import Path

ROM_LO, ROM_HI = 0x4000, 0xC000
HOLE_LO, HOLE_HI = 0xB000, 0xB800


def segments(data: bytes):
    i = 0
    while i < len(data):
        if data[i:i + 2] == b"\xff\xff":
            i += 2
        if i + 4 > len(data):
            raise SystemExit("mka52: truncated segment header")
        start = data[i] | data[i + 1] << 8
        end = data[i + 2] | data[i + 3] << 8
        i += 4
        n = end - start + 1
        if n <= 0 or i + n > len(data):
            raise SystemExit(f"mka52: bad segment ${start:04X}-${end:04X}")
        yield start, data[i:i + n]
        i += n


def labels(path: Path) -> dict[str, int]:
    out = {}
    for line in path.read_text().splitlines():
        parts = line.split()
        if len(parts) == 3:
            try:
                out[parts[2].upper()] = int(parts[1], 16)
            except ValueError:
                pass
    return out


def main() -> None:
    if len(sys.argv) != 4:
        raise SystemExit(__doc__)
    xex, lab, out = Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3])
    syms = labels(lab)
    uninit = (syms["A52_TILE_RAM"], syms["A52_TILE_END"])
    image = bytearray(b"\xff" * (ROM_HI - ROM_LO))
    used = bytearray(ROM_HI - ROM_LO)
    errors = []
    rom_bytes = 0
    for start, chunk in segments(xex.read_bytes()):
        end = start + len(chunk)
        if start < ROM_LO:
            if not (uninit[0] <= start and end <= uninit[1]):
                errors.append(f"RAM segment ${start:04X}-${end - 1:04X} would never load")
            continue
        if end > ROM_HI:
            errors.append(f"segment ${start:04X}-${end - 1:04X} runs past $BFFF")
            continue
        if start < HOLE_HI and end > HOLE_LO:
            errors.append(f"segment ${start:04X}-${end - 1:04X} overlaps the mailbox $B000-$B7FF")
        for a in range(start, end):
            if used[a - ROM_LO]:
                errors.append(f"segment ${start:04X}-${end - 1:04X} overlaps another at ${a:04X}")
                break
        for k, b in enumerate(chunk):
            image[start - ROM_LO + k] = b
            used[start - ROM_LO + k] = 1
        rom_bytes += len(chunk)

    def at(a: int) -> int:
        return image[a - ROM_LO]

    if bytes(image[0xBFE0 - ROM_LO:0xBFE4 - ROM_LO]) != b"FUJI":
        errors.append("no FUJI claim at $BFE0")
    if at(0xBFE7) != 0x02:
        errors.append("$BFE7 must be $02")
    if at(0xBFFD) != 0xFF:
        errors.append("$BFFD must be $FF (skip the BIOS title)")
    entry = at(0xBFFE) | at(0xBFFF) << 8
    if not (ROM_LO <= entry < HOLE_LO):
        errors.append(f"entry ${entry:04X} is not in the ROM")
    if errors:
        raise SystemExit("mka52: " + "\n mka52: ".join(errors))
    out.write_bytes(image)
    free = (HOLE_LO - syms["A52_ROM_END"])
    print(f"{out}: 32768 bytes, {rom_bytes} used, ${free:04X} ({free}) free below the mailbox, "
          f"variables end ${syms['A52_VARS_END']:04X}")


if __name__ == "__main__":
    main()
