"""Rebuild four local release archives using the source tree and bundled headers/tools."""
from pathlib import Path
import subprocess
import sys
import zipfile

ROOT = Path(__file__).resolve().parents[1]
PROJECTS = ROOT / "projects"


def main():
    jobs = [
        ("BF4-HoloHUD/tools/build.py", ["--sdk", ROOT / "sdk/mdl3-dev57"], "BF4-HoloHUD-release1.1-dev57.zip"),
        ("BF4-HoloHUD-HellForge/tools/build.py", [], "BF4-HoloHUD-HellForge-0.1.0-test6.zip"),
        ("Helldiver-POV-BF4-F3/Source/tools/build.py", [PROJECTS / "Helldiver-POV-BF4-F3"],
         "Helldiver-POV-1.1.3-bf4.1-F3.zip"),
        ("Webbox-FPC-HellForge-BF4-F3/tools/build.py", [], "Webbox-FPC-HellForge-1.0.347-bf4.1-F3.zip"),
    ]
    for script, args, output in jobs:
        subprocess.run([sys.executable, "-B", PROJECTS / script, *args], cwd=PROJECTS, check=True)
        with zipfile.ZipFile(PROJECTS / output) as archive:
            bad_entry = archive.testzip()
            if bad_entry is not None:
                raise ValueError(f"{output}: corrupt entry {bad_entry}")


if __name__ == "__main__":
    main()
