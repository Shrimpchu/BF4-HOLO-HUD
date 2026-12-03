"""Build using an x64 MSVC developer shell and a local HellForge SDK, without manager CLI.

Example: python tools/build_native.py --sdk D:/HellForge/app/sdk
--test and --fixture target synthetic test binaries, never the shipped bridge.
"""
from pathlib import Path
import argparse
import subprocess

ROOT = Path(__file__).resolve().parents[1]


def main():
    p = argparse.ArgumentParser()
    p.add_argument('--sdk', required=True, type=Path)
    p.add_argument('--out', type=Path, default=ROOT / '.native-build')
    kind = p.add_mutually_exclusive_group()
    kind.add_argument('--test', action='store_true')
    kind.add_argument('--fixture', action='store_true')
    args = p.parse_args()
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=True)
    source = ROOT / 'native/bf4hud_bridge.c'
    dest = ROOT / 'bf4hud_hf.dll'
    if args.test:
        source, dest = ROOT / 'tests/native_test.c', out / 'native_test.exe'
    elif args.fixture:
        source, dest = ROOT / 'tests/native_fixture.c', out / 'native_fixture.dll'
    command = ['cl', '/nologo', '/MT', '/std:c11', '/utf-8', '/O2', '/W4', '/WX',
               '/I' + str(args.sdk.resolve()), '/Fo' + str(out / (dest.stem + '.obj')),
               '/Fe' + str(dest), str(source)]
    if not args.test:
        command += ['/LD']
    command += ['/link', '/IMPLIB:' + str(out / (dest.stem + '.lib')),
                '/PDB:' + str(out / (dest.stem + '.pdb'))]
    subprocess.run(command, check=True)
    if args.test:
        subprocess.run([str(dest)], check=True)


if __name__ == '__main__':
    main()
