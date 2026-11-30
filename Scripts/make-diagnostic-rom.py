#!/usr/bin/env python3
"""Assemble Duo Color Test: original 4K 6507 video/input/audio diagnostic (CC0)."""
from pathlib import Path
code = bytearray()
labels = {}
fixups = []
def emit(*values): code.extend(values)
def label(name): labels[name] = len(code)
def branch(opcode, target):
    emit(opcode, 0); fixups.append((len(code)-1, target, True))
def jump(target):
    emit(0x4c, 0, 0); fixups.append((len(code)-2, target, False))
emit(0x78, 0xd8, 0xa2, 0xff, 0x9a)  # SEI, CLD, stack=$FF
emit(0xa9, 0x00, 0xa2, 0x7f)
label('clear')
emit(0x95, 0x00, 0xca)  # Clear TIA registers.
branch(0x10, 'clear')
emit(0xa9, 0x04, 0x85, 0x15, 0xa9, 0x0c, 0x85, 0x17)  # tone
label('frame')
emit(0xa9, 0x02, 0x85, 0x00, 0x85, 0x01)  # VSYNC, VBLANK
emit(0x85, 0x02, 0x85, 0x02, 0x85, 0x02)
emit(0xa9, 0, 0x85, 0x00, 0xa0, 37)
label('blank')
emit(0x85, 0x02, 0x88); branch(0xd0, 'blank')
emit(0x85, 0x01, 0xa0, 192)  # VBLANK off
label('scanline')
emit(0x84, 0x09)  # COLUBK = scanline: rainbow bands
emit(0xad, 0x80, 0x02, 0x29, 0xf0, 0x09, 0x0e, 0x85, 0x08)  # SWCHA -> COLUPF
emit(0xa9, 0xf0, 0x85, 0x0d, 0xa9, 0xaa, 0x85, 0x0e, 0xa9, 0x55, 0x85, 0x0f)
emit(0xa9, 0, 0x85, 0x19, 0xa5, 0x0c)  # silence, read INPT4 fire
branch(0x30, 'no_fire')
emit(0xa9, 0x0e, 0x85, 0x09, 0xa9, 0x04, 0x85, 0x19)  # white, tone when held
label('no_fire')
emit(0x85, 0x02, 0x88); branch(0xd0, 'scanline')
emit(0xa9, 0x02, 0x85, 0x01, 0xa0, 30)
label('overscan')
emit(0x85, 0x02, 0x88); branch(0xd0, 'overscan')
jump('frame')
for position, target, relative in fixups:
    if relative:
        offset = labels[target] - position - 1
        assert -128 <= offset <= 127
        code[position] = offset & 255
    else:
        address = 0xf000 + labels[target]
        code[position:position+2] = address.to_bytes(2, 'little')
rom = bytearray([0xff]*4096)
rom[:len(code)] = code
for offset in (0xffa, 0xffc, 0xffe): rom[offset:offset+2] = b'\x00\xf0'
path = Path(__file__).resolve().parents[1] / 'DuoArcade/Emulation/DuoColorTest.a26'
path.write_bytes(rom)
print(f'Wrote {path.name}: {len(code)} bytes of original code in a 4K cartridge')
