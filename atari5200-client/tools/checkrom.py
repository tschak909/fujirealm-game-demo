#!/usr/bin/env python3
"""Lint the 5200 build's listing for things that only break on a real console.

Fails on any instruction that
  - stores to, or read-modify-writes, $4000-$BFFF (the cart cannot be written:
    on the 5200 that is a bus write into the cartridge, mailbox included),
  - reaches a mailbox hotspot page ($B500-$B7FF) from outside mailbox.asm, or
    with anything but LDA/LDX/LDY/BIT absolute or absolute-indexed,
  - uses an address that only means something on the 800: $D000-$D3FF
    (800 GTIA/PIA/POKEY), $E400-$E7FF (800 OS entry points), $02B0-$02FF
    (800 OS shadows).
Indirect stores cannot be checked here; the emulator rig traps those.

usage: checkrom.py GAME.lst GAME.lab
"""

import re
import sys
from pathlib import Path

MNEMONICS = set(
    "adc and asl bcc bcs beq bit bmi bne bpl brk bvc bvs clc cld cli clv cmp cpx cpy "
    "dec dex dey eor inc inx iny jmp jsr lda ldx ldy lsr nop ora pha php pla plp rol "
    "ror rti rts sbc sec sed sei sta stx sty tax tay tsx txa txs tya".split()
)
# Opcodes with a 16-bit operand, by kind.
ABS_STORE = {0x8D, 0x8E, 0x8C, 0x9D, 0x99}
ABS_RMW = {0xEE, 0xCE, 0x0E, 0x4E, 0x2E, 0x6E, 0xFE, 0xDE, 0x1E, 0x5E, 0x3E, 0x7E}
HOTSPOT_OK = {0xAD, 0xBD, 0xB9, 0xAE, 0xBE, 0xAC, 0xBC, 0x2C}  # LDA/LDX/LDY/BIT abs(,x/y)
ABS_ANY = ABS_STORE | ABS_RMW | HOTSPOT_OK | {
    0x6D, 0x7D, 0x79, 0x2D, 0x3D, 0x39, 0xCD, 0xDD, 0xD9, 0xEC, 0xCC, 0x4D, 0x5D, 0x59,
    0x0D, 0x1D, 0x19, 0xED, 0xFD, 0xF9, 0x4C, 0x20, 0x6C,
}

LINE = re.compile(r"^\s*\d+\s+(?:FFFF>\s+)?([0-9A-F]{4})(?:-[0-9A-F]{4}>)?\s+((?:[0-9A-F]{2}\s)+)\s*\+?\s*(.*)$")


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
    if len(sys.argv) != 3:
        raise SystemExit(__doc__)
    lst, lab = Path(sys.argv[1]), Path(sys.argv[2])
    syms = labels(lab)
    mbx = (syms["A52_MBX_START"], syms["A52_MBX_END"])
    errors = []
    checked = 0
    for n, raw in enumerate(lst.read_text(errors="replace").splitlines(), 1):
        m = LINE.match(raw)
        if not m:
            continue
        addr = int(m.group(1), 16)
        code = [int(b, 16) for b in m.group(2).split()]
        words = m.group(3).split(";")[0].split()
        if not words:
            continue
        op = words[0].lower() if words[0].lower() in MNEMONICS else (
            words[1].lower() if len(words) > 1 and words[1].lower() in MNEMONICS else None)
        if op is None or len(code) != 3 or code[0] not in ABS_ANY:
            continue
        checked += 1
        opc, target = code[0], code[1] | code[2] << 8
        where = f"{lst.name}:{n} ${addr:04X} {' '.join(words)}"
        if (opc in ABS_STORE or opc in ABS_RMW) and 0x4000 <= target < 0xC000:
            errors.append(f"{where}: writes the cartridge ${target:04X}")
        if opc == 0x4C and target == 0xB5F0 and mbx[0] <= addr < mbx[1]:
            continue                    # the hand-over: JMP to the cart's stub
        if 0xB500 <= target < 0xB800:
            if opc not in HOTSPOT_OK:
                errors.append(f"{where}: hotspot ${target:04X} reached by a non-load")
            elif not (mbx[0] <= addr < mbx[1]):
                errors.append(f"{where}: hotspot ${target:04X} read outside mailbox.asm")
        if 0xD000 <= target < 0xD400 or 0xE400 <= target < 0xE800 or 0x02B0 <= target < 0x0300:
            errors.append(f"{where}: ${target:04X} is an Atari 800 address")
    if errors:
        raise SystemExit("checkrom: " + "\n checkrom: ".join(errors))
    print(f"checkrom: {checked} absolute-address instructions clean")


if __name__ == "__main__":
    main()
