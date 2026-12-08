#!/usr/bin/env python3
"""M2 kernel-seam guard: extensions stay outside the kernel.

The kernel is every module under ``mxlang/`` except the additive extension
surface (``mxlang/extensions/`` and ``mxlang/composition.mojo``). The kernel
must not import an extension or name an extension tag, and an extension may
import only the public contract surface -- never the runtime loop, a store, or
another extension's internals.

Structural checks always run. ``--baseline REV`` additionally proves that no
pre-existing kernel file was modified since ``REV`` (only additions allowed):

    python3 tools/check_kernel_seam.py --baseline 719fdd5
"""
from __future__ import annotations

import argparse
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PACKAGE = ROOT / "mxlang"
EXTENSION_DIR = PACKAGE / "extensions"
COMPOSITION = PACKAGE / "composition.mojo"

EXTENSION_TAGS = ("GET_DOCUMENT", "PUT_DOCUMENT", "SEND")

# What an extension provider may import: the authoring/runtime contracts only.
EXTENSION_CONTRACT = {
    "mxlang.activation",
    "mxlang.capability",
    "mxlang.common",
    "mxlang.directive",
    "mxlang.effect",
    "mxlang.effect_result",
    "mxlang.fault",
    "mxlang.invokables",
    "mxlang.native_ctx",
    "mxlang.numbers",
    "mxlang.op_spec",
    "mxlang.paths",
    "mxlang.registry",
    "mxlang.seq",
    "mxlang.tag_ctx",
    "mxlang.unit",
}
COMPOSITION_CONTRACT = {"mxlang.capability", "mxlang.invokables", "mxlang.registry"}
EXTERNAL_CONTRACT = {"mxtree"}

# Names an extension must not mention: no context handle, no store.
EXTENSION_FORBIDDEN_NAMES = re.compile(r"\b(Machine|DocStore|DBStore|Scheduler)\b")
TOP_LEVEL_STATE = re.compile(r"^(var|comptime)\s+\w+\s*(:|=).*\b(Registry|Machine)\b")
KERNEL_CAP_CONSTANT = re.compile(r"\bCAP_[A-Z0-9_]+\b")
IMPORT_LINE = re.compile(r"^\s*(?:from|import)\s+([\w.]+)")


def mojo_files() -> list[Path]:
    return sorted(PACKAGE.rglob("*.mojo"))


def kernel_files() -> list[Path]:
    return [
        path
        for path in mojo_files()
        if EXTENSION_DIR not in path.parents and path != COMPOSITION
    ]


def extension_files() -> list[Path]:
    return sorted(EXTENSION_DIR.rglob("*.mojo"))


def normalize(module: str, path: Path) -> str:
    if not module.startswith("."):
        return module
    level = len(module) - len(module.lstrip("."))
    rest = module.lstrip(".")
    base = "mxlang.extensions" if EXTENSION_DIR in path.parents else "mxlang"
    if level >= 2:
        base = "mxlang"
    return base + ("." + rest if rest else "")


def imports_of(path: Path) -> list[tuple[int, str]]:
    out: list[tuple[int, str]] = []
    for lineno, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        match = IMPORT_LINE.match(line)
        if match:
            out.append((lineno, normalize(match.group(1), path)))
    return out


def check_kernel(errors: list[str]) -> None:
    for path in kernel_files():
        text = path.read_text(encoding="utf-8")
        rel = path.relative_to(ROOT)
        for lineno, module in imports_of(path):
            if module == "mxlang.extensions" or module.startswith("mxlang.extensions."):
                errors.append(f"{rel}:{lineno}: kernel imports extension '{module}'")
        for tag in EXTENSION_TAGS:
            if re.search(r"\b" + tag + r"\b", text):
                errors.append(f"{rel}: kernel names extension tag '{tag}'")
        for match in KERNEL_CAP_CONSTANT.finditer(text):
            lineno = text.count("\n", 0, match.start()) + 1
            errors.append(
                f"{rel}:{lineno}: kernel defines capability constant "
                f"'{match.group(0)}' (capabilities are names)"
            )


def check_extensions(errors: list[str]) -> None:
    for path in extension_files():
        rel = path.relative_to(ROOT)
        text = path.read_text(encoding="utf-8")
        is_package_init = path.name == "__init__.mojo"
        for lineno, module in imports_of(path):
            if module in EXTERNAL_CONTRACT:
                continue
            if is_package_init and module.startswith("mxlang.extensions."):
                continue
            if module not in EXTENSION_CONTRACT:
                errors.append(
                    f"{rel}:{lineno}: extension imports non-contract '{module}'"
                )
        for lineno, line in enumerate(text.splitlines(), 1):
            if EXTENSION_FORBIDDEN_NAMES.search(line):
                errors.append(
                    f"{rel}:{lineno}: extension mentions a kernel handle or store"
                )
            if TOP_LEVEL_STATE.match(line):
                errors.append(f"{rel}:{lineno}: extension declares global state")


def check_composition(errors: list[str]) -> None:
    if not COMPOSITION.exists():
        errors.append("mxlang/composition.mojo is missing")
        return
    for lineno, module in imports_of(COMPOSITION):
        if module not in COMPOSITION_CONTRACT:
            errors.append(
                f"mxlang/composition.mojo:{lineno}: imports non-contract '{module}'"
            )


def check_baseline(rev: str, errors: list[str]) -> None:
    result = subprocess.run(
        ["git", "diff", "--name-only", "--diff-filter=MDR", rev, "--", "mxlang"],
        cwd=ROOT,
        capture_output=True,
        text=True,
    )
    if result.returncode != 0:
        errors.append(f"git diff against '{rev}' failed: {result.stderr.strip()}")
        return
    changed = [line for line in result.stdout.splitlines() if line]
    for path in changed:
        errors.append(f"{path}: kernel file changed since {rev}")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--baseline", default="")
    args = parser.parse_args()

    errors: list[str] = []
    check_kernel(errors)
    check_extensions(errors)
    check_composition(errors)
    if args.baseline:
        check_baseline(args.baseline, errors)
    if errors:
        print("Kernel seam guard failed:", file=sys.stderr)
        for error in errors:
            print(error, file=sys.stderr)
        return 1
    print(
        f"kernel seam ok: {len(kernel_files())} kernel files, "
        f"{len(extension_files())} extension files"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
