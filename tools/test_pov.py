"""Run the upstream Lua 5.1 camera suite with an isolated mock APPDATA."""
from itertools import count
from pathlib import Path
import re
import subprocess
import sys
import tempfile

from lupa.lua51 import LuaRuntime


def run_suite():
    source = Path(__file__).resolve().parents[1] / "projects/Helldiver-POV-BF4-F3/Source"
    lua = LuaRuntime(unpack_returned_tuples=True)
    ids = count()
    def make_directory(command):
        match = re.fullmatch(r'mkdir -p "([^"]+)"', command)
        if not match:
            raise ValueError(command)
        dest = Path(match[1]).resolve()
        if not dest.is_relative_to(Path.cwd()):
            raise ValueError(command)
        dest.mkdir(parents=True, exist_ok=True)
        return 0

    # Relative ASCII filenames also work with Lua 5.1 on Windows.
    for file in ("helldiver_pov.lua", "test/mock_engine.lua"):
        (Path.cwd() / Path(file).name).write_bytes((source / file).read_bytes())
    lua.globals().arg = lua.table_from({1: "helldiver_pov.lua", 2: "mock_engine.lua"})
    lua.globals().print = lambda *parts: report(" ".join(map(str, parts)))
    lua.globals().mkdir = make_directory
    lua.globals().tmpname = lambda: f"case-{next(ids)}"
    lua.execute("os.execute=mkdir; os.tmpname=tmpname; os.exit=function(n) TEST_EXIT=n end")
    lua.execute((source / "test/run_tests.lua").read_text(encoding="utf-8"))
    if lua.globals().TEST_EXIT != 0:
        raise RuntimeError("POV suite failed")


def report(line):
    if "TOTAL:" in line or "FAIL:" in line:
        print(line)


if __name__ == "__main__":
    if sys.argv[1:] == ["--worker"]:
        run_suite()
    else:
        # Closing the worker releases all Lua file handles before Windows cleanup.
        with tempfile.TemporaryDirectory() as directory:
            subprocess.run([sys.executable, "-B", str(Path(__file__).resolve()), "--worker"],
                           cwd=directory, check=True)
