#!/usr/bin/env python3
"""Turns Nix's internal-json log back into something readable, for the
terminal running scripts/rebuild.sh (and for reading the log afterwards)."""
import json
import re
import sys

BUILD, SUBSTITUTE = 105, 108
names = {}

def short(path: str) -> str:
    name = re.sub(r"^/nix/store/[a-z0-9]{32}-", "", path)
    return re.sub(r"\.drv$", "", name)

def out(text: str) -> None:
    sys.stdout.write(text + "\n")
    sys.stdout.flush()

for raw in sys.stdin:
    line = raw.rstrip("\n")
    if line.startswith("@qs "):
        continue
    if not line.startswith("@nix "):
        out(line)
        continue
    try:
        e = json.loads(line[5:])
    except ValueError:
        continue
    act = e.get("action")
    if act == "msg" and e.get("level", 9) <= 1:
        out(e.get("msg", ""))
    elif act == "start":
        kind, fields = e.get("type"), e.get("fields") or []
        if kind == BUILD and fields:
            out("\033[1;34m  build\033[0m " + short(fields[0]))
        elif kind == SUBSTITUTE and fields:
            out("\033[1;32m  fetch\033[0m " + short(fields[0]))
