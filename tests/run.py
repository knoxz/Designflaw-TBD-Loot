"""Runs the Designflaw <TBD> Loot tests with Lua 5.1 (pip install lupa).

Usage: python tests/run.py [-v]
  1. Core acceptance tests (tests/run.lua)
  2. Smoke test of the whole addon against a stubbed WoW API (tests/smoke.lua), in a fresh Lua state
  3. Version check: the TOC's ## Version, ns.VERSION in Core/Init.lua and the newest CHANGELOG.md section agree
"""
import os
import re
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


def read(path):
    with open(path, encoding="utf-8") as f:
        return f.read()


def versions():
    toc = re.search(r"^## Version:\s*(\S+)", read("Designflaw TBD Loot.toc"), re.M)
    init = re.search(r'^ns\.VERSION = "([^"]+)"', read(os.path.join("Core", "Init.lua")), re.M)
    log = re.search(r"^## (\d+\.\d+\.\d+\S*)", read("CHANGELOG.md"), re.M)
    return {
        "TOC ## Version": toc and toc.group(1),
        "Core/Init.lua ns.VERSION": init and init.group(1),
        "CHANGELOG.md newest section": log and log.group(1),
    }


found = versions()
if len(set(found.values())) != 1 or None in found.values():
    print("VERSION MISMATCH: " + ", ".join("%s = %s" % kv for kv in found.items()))
    failed = (failed or 0) + 1
else:
    print("version ok: " + next(iter(found.values())))
sys.exit(1 if failed else 0)
