#!/usr/bin/env python3
"""Reject mxlang dependencies on mxcore/mxactors/mxdb/mxpersist/mx-http/mxwork."""
from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SKIP_DIRS = {".git", ".pixi", "dist", ".venv"}
FORBIDDEN = [
    r"\bmxcore\b",
    r"\bmxactors\b",
    r"\bmxdb-mongo\b",
    r"\bmxdb-pg\b",
    r"\bmxdb\b",
    r"\bmxpersist\b",
    r"\bmx-http\b",
    r"\bmx_http\b",
    r"\bmxwork\b",
    r"\bmxlang\.db\b",
    r"\bmxlang\.std\b",
    r"\bmxlang\.kernel\b",
    r"\bmxlang::mxcore\b",
    r"\bmxlang::db\b",
    r"\bmxlang::std\b",
    r"\bmxlang::kernel\b",
]
PATTERN = re.compile("|".join(FORBIDDEN), re.IGNORECASE)


def skipped(path: Path) -> bool:
    return any(part in SKIP_DIRS for part in path.parts)


def main() -> int:
    hits: list[str] = []
    for path in ROOT.rglob("*.mojo"):
        if skipped(path):
            continue
        text = path.read_text(encoding="utf-8", errors="ignore")
        for lineno, line in enumerate(text.splitlines(), 1):
            if PATTERN.search(line):
                hits.append(f"{path.relative_to(ROOT)}:{lineno}:{line.strip()}")
    pixi = ROOT / "pixi.toml"
    if pixi.exists():
        text = pixi.read_text(encoding="utf-8", errors="ignore")
        for lineno, line in enumerate(text.splitlines(), 1):
            if PATTERN.search(line):
                hits.append(f"pixi.toml:{lineno}:{line.strip()}")
    if hits:
        print("Forbidden mxlang dependency/import detected:", file=sys.stderr)
        for hit in hits:
            print(hit, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
