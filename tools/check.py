"""Usage: python tools/check.py [--native] from any directory."""
import argparse
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
PROJECTS = ROOT / "projects"
HF = PROJECTS / "BF4-HoloHUD-HellForge"


def run(*args, cwd=ROOT):
    subprocess.run([sys.executable, "-B", *map(str, args)], cwd=cwd, check=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--native", action="store_true",
                        help="Also rebuild the HellForge DLL and run C/FFI tests (MSVC x64)")
    args = parser.parse_args()
    for project in (PROJECTS / "BF4-HoloHUD", HF):
        print(f"Testing {project.name}", flush=True)
        run("-m", "unittest", "discover", "-s", project / "tests")
    run(ROOT / "tools/test_pov.py")
    camera = PROJECTS / "Helldiver-POV-BF4-F3"
    run(camera / "Source/test/test_native_mdl.py", cwd=camera)
    if args.native:
        with tempfile.TemporaryDirectory() as build_dir:
            command = [HF / "tools/build_native.py", "--sdk", ROOT / "sdk/hellforge-16", "--out", build_dir]
            for flags in ([], ["--test"], ["--fixture"]):
                run(*command, *flags, cwd=build_dir)
            run(ROOT / "tools/test_ffi.py", Path(build_dir) / "native_fixture.dll")
    print("All selected suites passed.")


if __name__ == "__main__":
    main()
