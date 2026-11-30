"""One-time deterministic Xcode source integration; no generated binaries required."""
from pathlib import Path
import re, hashlib
root = Path(__file__).resolve().parents[1]
project = root/'DuoArcade.xcodeproj/project.pbxproj'
s = project.read_text()
if 'name = \"Atari 2600\"' in s:
    raise SystemExit('Atari core sources are already integrated.')
def uid(key): return hashlib.sha1(key.encode()).hexdigest()[:24].upper()
makefile = (root/'Vendor/Stella2014/Makefile.common').read_text()
sources = re.findall(r'\$\((?:CORE_DIR|LIBRETRO_DIR|LIBRETRO_COMM_DIR)\)/[^\s\\]+\.(?:cxx|c)', makefile)
sources = [p.replace('$(CORE_DIR)', 'Vendor/Stella2014/stella').replace('$(LIBRETRO_DIR)', 'Vendor/Stella2014').replace('$(LIBRETRO_COMM_DIR)', 'Vendor/Stella2014/libretro-common') for p in sources]
sources += ['DuoArcade/Emulation/AtariBridge.cpp', 'DuoArcade/Emulation/AtariEmulator.swift', 'DuoArcade/Emulation/AtariScreen.swift']
resources = ['DuoArcade/Emulation/DuoColorTest.a26', 'DuoArcade/Emulation/StellaLicense.txt']
entries = []
for path in sources + resources:
    ref, build = uid('ref:'+path), uid('build:'+path)
    ext = Path(path).suffix
    kind = {'.cxx':'sourcecode.cpp.cpp', '.cpp':'sourcecode.cpp.cpp', '.c':'sourcecode.c.c', '.swift':'sourcecode.swift', '.txt':'text', '.a26':'file'}[ext]
    entries.append(f'  {ref} = {{isa = PBXFileReference; lastKnownFileType = {kind}; path = "{path}"; sourceTree = SOURCE_ROOT; }};')
    flags = ' settings = {COMPILER_FLAGS = "-O2 -fno-strict-overflow"; };' if path.startswith('Vendor/') else ''
    entries.append(f'  {build} = {{isa = PBXBuildFile; fileRef = {ref};{flags} }};')
group = uid('atari-group')
entries.append(f'  {group} = {{isa = PBXGroup; name = "Atari 2600"; children = ({", ".join(uid("ref:"+p) for p in sources+resources)}); sourceTree = "<group>"; }};')
s = s.replace('children = (A10000000000000000000013,', f'children = ({group}, A10000000000000000000013,')
s = s.replace('files = (A10000000000000000000021,', 'files = ('+', '.join(uid('build:'+p) for p in sources)+', A10000000000000000000021,')
s = s.replace('files = (A10000000000000000000026)', 'files = ('+', '.join(uid('build:'+p) for p in resources)+', A10000000000000000000026)')
settings = '''CLANG_CXX_LANGUAGE_STANDARD = "gnu++17"; CLANG_CXX_LIBRARY = "libc++"; GCC_PREPROCESSOR_DEFINITIONS = ("$(inherited)", "__LIBRETRO__=1", "THUMB_SUPPORT=1"); HEADER_SEARCH_PATHS = ("$(SRCROOT)/Vendor/Stella2014", "$(SRCROOT)/Vendor/Stella2014/stella", "$(SRCROOT)/Vendor/Stella2014/stella/src", "$(SRCROOT)/Vendor/Stella2014/stella/stubs", "$(SRCROOT)/Vendor/Stella2014/stella/src/emucore", "$(SRCROOT)/Vendor/Stella2014/stella/src/common", "$(SRCROOT)/Vendor/Stella2014/stella/src/gui", "$(SRCROOT)/Vendor/Stella2014/libretro-common/include"); SWIFT_OBJC_BRIDGING_HEADER = "DuoArcade/DuoArcade-Bridging-Header.h"; OTHER_LDFLAGS = ("$(inherited)", "-lc++"); '''
s = s.replace('ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME =', settings+'ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME =')
s = s.replace('\n };\n rootObject', '\n'+'\n'.join(entries)+'\n };\n rootObject')
assert all((root/p).exists() for p in sources if not p.endswith('.swift'))
project.write_text(s)
(root/'Scripts/core-sources.txt').write_text('\n'.join(p for p in sources if p.startswith('Vendor/'))+'\n')
print(f'Integrated {len(sources)} source files and {len(resources)} resources')
