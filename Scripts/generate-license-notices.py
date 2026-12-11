#!/usr/bin/env python3
"""Collect unmodified copyright/permission blocks from the vendored snapshot."""
from pathlib import Path
import re

root = Path(__file__).resolve().parents[1]
blocks = {}
for path in sorted((root / 'Vendor/Stella2014').rglob('*')):
    if path.suffix not in {'.c', '.h', '.cpp', '.hpp', '.cxx', '.hxx'}:
        continue
    for block in re.findall(r'/\*[\s\S]*?\*/|(?://[^\n]*\n?)+', path.read_text(errors='strict')):
        if not re.search(r'copyright|permission is (?:hereby )?granted|redistribution and use|public domain', block, re.I):
            continue
        # The common Stella notice is reproduced below; RSA's extra block is
        # retained separately.
        if 'Bradford W. Mott' in block and 'Stella Team' in block and 'See the file' in block:
            continue
        blocks.setdefault(block.strip(), []).append(str(path.relative_to(root)))

archive_license = root / 'Vendor/LibArchive'
archive_notices = '\n\n'.join((archive_license / name).read_text() for name in ('LICENSE', 'COPYING.libarchive'))

header = f'''2600 Arcade — Third-party copyright and license notices

STELLA 2014 / LIBRETRO
Copyright (c) 1995-2014 by Bradford W. Mott, Stephen Anthony
and the Stella Team. Additional contributions by the libretro contributors.

Source: https://github.com/libretro/stella2014-libretro
Snapshot: 7d1361e407e63f29e52892655069e5fb4096e691
License: GNU GPL version 2; full text is supplied as License.txt.
Individual upstream grants, including any later-version permissions, remain
intact in the corresponding source.

This program is provided WITHOUT ANY WARRANTY, including merchantability or
fitness for a particular purpose. You may redistribute and modify it under
the applicable GPL terms. See License.txt and COPYRIGHT.txt.

Stella contains code derived from the RSA Data Security, Inc. MD5
Message-Digest Algorithm. Its attribution and permission notice appear below.

CORRESPONDING SOURCE
Source code is not bundled in the app. The Source code button in Settings >
Licenses will link to the application repository once its URL is configured.
The repository URL has not yet been provided. Binary redistributors must make
complete matching corresponding source available separately under GPLv2,
including the application/frontend, core, interface definitions, and build
scripts. The upstream core repository alone is not the full application source.

DUO COLOR TEST
The original diagnostic ROM and Scripts/make-diagnostic-rom.py are dedicated
to the public domain under CC0 1.0:
https://creativecommons.org/publicdomain/zero/1.0/
No commercial game ROMs are bundled. ROM import does not grant rights to games.

LIBARCHIVE-SWIFT 0.1.11 / LIBARCHIVE
https://github.com/kmworks/libarchive-swift

{archive_notices}
STELLA UPSTREAM SOURCE-NOTICE INVENTORY
The following original blocks also cover optional/platform-specific files in
the distributed source snapshot; their inclusion does not imply runtime use.
All original per-file notices are retained in the vendored source tree.
'''
text = [header]
for block, paths in blocks.items():
    text += ['\n' + '=' * 72 + '\n', '\n'.join(paths) + '\n\n', block + '\n']
(root / 'ThirdPartyNotices.txt').write_text(''.join(text))
print(f'Collected {len(blocks)} original notice blocks.')
