# Third-party software and distribution

The original 2600 Arcade application/frontend is licensed under GPL-2.0-only;
see `COPYRIGHT.txt` and the complete, unmodified GNU GPLv2 in `License.txt`.
Third-party notices and broader per-file grants remain in effect.

## Stella 2014 / libretro

- Source: https://github.com/libretro/stella2014-libretro
- Pinned commit: `7d1361e407e63f29e52892655069e5fb4096e691`
- Copyright (c) 1995–2014 Bradford W. Mott, Stephen Anthony, and the Stella Team;
  additional contributions by libretro contributors. Original file notices are retained.
- License: GNU General Public License version 2. Some files separately permit
  later GPL versions; those permissions are preserved. The upstream license
  remains at `Vendor/Stella2014/stella/license.txt`.
- The vendored source is in `Vendor/Stella2014`. The native frontend, save-state
  bridge, SwiftUI UI, build definitions, and source-packaging scripts are maintained
  outside that tree.
- Stella is statically linked into the app. No core or commercial ROM downloads
  occur at runtime. This program is provided without any warranty, including
  merchantability or fitness for a particular purpose; see the GPL text.

## Archive import

2600 Arcade uses libarchive-swift 0.1.11 to unpack ZIP and RAR files. Its BSD 2-Clause license and upstream libarchive notices are in `Vendor/LibArchive` and the bundled `ThirdPartyNotices.txt`. [Package source and build scripts](https://github.com/kmworks/libarchive-swift/tree/0.1.11)

## Additional upstream notices

Stella's MD5 implementation is derived from the **RSA Data Security, Inc. MD5
Message-Digest Algorithm**, copyright (C) 1991–2 RSA Data Security, Inc.
Its original attribution, permission conditions, and disclaimer are reproduced
in `ThirdPartyNotices.txt`.

`libretro-common` and its API headers carry MIT-style permission notices,
including copyright (C) 2010–2020 the RetroArch team and other per-file holders.
The distributed snapshot also includes zlib and platform-specific BSD-style
notices. `ThirdPartyNotices.txt` preserves the original copyright/permission
blocks, including optional source files, and is bundled with the binary.
Regenerate it after updating the vendor snapshot with:

```sh
python3 Scripts/generate-license-notices.py
```

## Corresponding source supplied separately

The app bundles license texts and notices, but no source code or source archive.
**Settings → Licenses + source → Source code** will link to the application's
GitHub repository once its URL is supplied. It is disabled until configured in
`ArcadeLinks.sourceCodeRepository`.

Before distributing binaries, provide the complete matching corresponding
source separately under GPLv2, including the application/frontend, vendored
core, interface definitions, resources, Xcode project, and build scripts. The
upstream core repository alone is not this app's full corresponding source.
The pending repository button is not a substitute for making that source
available. Retain copyright and license notices, mark changes and dates in
modified GPL-covered files, and preserve recipients' GPL rights. No written
source offer is made by these documents.

## Duo Color Test

`DuoArcade/Emulation/DuoColorTest.a26` and its original generator
`Scripts/make-diagnostic-rom.py` are dedicated to the public domain under CC0 1.0:
https://creativecommons.org/publicdomain/zero/1.0/.

This is an original diagnostic cartridge, not a commercial Atari game. Importing
a ROM does not grant rights to that game. Third-party names remain the property
of their respective owners; no endorsement by Atari, Stella, or libretro is implied.
