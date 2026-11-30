#!/usr/bin/env python3
"""Build the same vendored core and frontend bridge for a native host smoke test."""
from pathlib import Path
import concurrent.futures, hashlib, os, subprocess, tempfile
root = Path(__file__).resolve().parents[1]
build = Path(tempfile.gettempdir()) / 'DuoArcade-core-tests'
build.mkdir(exist_ok=True)
includes = ['Vendor/Stella2014', 'Vendor/Stella2014/stella', 'Vendor/Stella2014/stella/src', 'Vendor/Stella2014/stella/stubs', 'Vendor/Stella2014/stella/src/emucore', 'Vendor/Stella2014/stella/src/common', 'Vendor/Stella2014/stella/src/gui', 'Vendor/Stella2014/libretro-common/include', 'DuoArcade/Emulation']
flags = ['-O2', '-fno-strict-overflow', '-D__LIBRETRO__', '-DTHUMB_SUPPORT'] + ['-I'+str(root/p) for p in includes]
sources = (root/'Scripts/core-sources.txt').read_text().splitlines() + ['DuoArcade/Emulation/AtariBridge.cpp', 'Tests/atari-smoke.cpp']
def compile(source):
    path = root/source
    output = build/(hashlib.sha1(source.encode()).hexdigest()+'.o')
    # Header edits must invalidate the host test build too.
    compiler = 'clang' if path.suffix == '.c' else 'clang++'
    language = ['-std=c11'] if compiler == 'clang' else ['-std=gnu++17']
    result = subprocess.run([compiler, *language, *flags, '-c', str(path), '-o', str(output)], capture_output=True, text=True)
    if result.returncode: raise RuntimeError(source+'\n'+result.stderr)
    return output
with concurrent.futures.ThreadPoolExecutor(max_workers=min(6, os.cpu_count() or 2)) as pool:
    objects = list(pool.map(compile, sources))
executable = build/'atari-smoke'
subprocess.run(['clang++', *map(str, objects), '-o', str(executable)], check=True)
subprocess.run([str(executable), str(root/'DuoArcade/Emulation/DuoColorTest.a26')], check=True)
