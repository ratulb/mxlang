#!/usr/bin/env python3
"""Tag-reference drift guard: docs/TAGS.md must match the frozen registry.

Regenerates the reference with ``tools/gen_tag_reference.mojo`` (embedding
registry merged with the shipped extension providers, frozen once) and
compares it byte-for-byte with the committed ``docs/TAGS.md``. Any tag,
attribute or grammar change in the registry fails here until the reference
is regenerated with ``pixi run gen-tag-reference``.
"""
from __future__ import annotations

import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
REFERENCE = ROOT / "docs" / "TAGS.md"


def main() -> int:
    proc = subprocess.run(
        ["mojo", "run", "-I", ".", "tools/gen_tag_reference.mojo"],
        cwd=ROOT,
        capture_output=True,
        text=True,
    )
    if proc.returncode != 0:
        print("tag reference generator failed:", file=sys.stderr)
        print(proc.stderr[-2000:], file=sys.stderr)
        return 1
    generated = proc.stdout
    committed = REFERENCE.read_text() if REFERENCE.exists() else ""
    if generated != committed:
        print(
            "docs/TAGS.md drifts from the frozen registry; "
            "regenerate with `pixi run gen-tag-reference`",
            file=sys.stderr,
        )
        return 1
    print("tag reference ok: docs/TAGS.md matches the frozen registry")
    return 0


if __name__ == "__main__":
    sys.exit(main())
