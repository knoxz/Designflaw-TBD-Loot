"""Runs the Designflaw <TBD> Loot tests with Lua 5.1 (pip install lupa).

Usage: python tests/run.py [-v]
  1. Core acceptance tests (tests/run.lua)
  2. Smoke test of the whole addon against a stubbed WoW API (tests/smoke.lua), in a fresh Lua state
"""
import os
import sys

import lupa.lua51 as lua51

addon_dir = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
os.chdir(addon_dir)


def run(script, verbose=False):
    rt = lua51.LuaRuntime(unpack_returned_tuples=True)
    rt.globals().arg_verbose = verbose
    with open(os.path.join("tests", script), encoding="utf-8") as f:
        return rt.execute(f.read())


failed = run("run.lua", "-v" in sys.argv)
try:
    run("smoke.lua")
except Exception as e:  # lupa raises LuaError
    print("SMOKE FAILED:", e)
    failed = (failed or 0) + 1
sys.exit(1 if failed else 0)
