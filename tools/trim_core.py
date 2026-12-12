#!/usr/bin/env python3
"""
trim_core.py — derive the slim "core" variant of super_editor from the
maintained branch, by script, on demand.

Model: only the maintained branch (default: fork/composite-node) is kept
up to date. The trimmed branch (default: fork/composite-node-core) is a
disposable build artifact: every run RESETS it to the base branch and
re-applies the trim from scratch. Never commit anything onto the trimmed
branch by hand — change the script and re-run it.

What the trim removes (second_brain never uses any of it):
  1. Markdown serialization layer:
       lib/src/infrastructure/serialization/markdown/   (9 files)
       test/infrastructure/serialization/markdown/      (test suite)
       the nine "// Markdown Serialization" exports in lib/super_editor.dart
       "markdown: ^7.2.1" from super_editor/pubspec.yaml
  2. Quill serialization layer:
       lib/src/infrastructure/serialization/quill/      (8 files)
       test/infrastructure/serialization/quill/         (test suite)
       the "// Quill Serialization" exports in lib/super_editor.dart and
       lib/super_editor_test.dart
       "dart_quill_delta: ^9.4.1" from super_editor/pubspec.yaml
  3. The markdown surface of the BUNDLED test tools (they ship inside lib/
     and must keep analyzing clean):
       TestSuperEditorConfigurator.fromMarkdown / TestDocumentConfigurator.fromMarkdown
       equalsMarkdown() + DocumentEqualsMarkdownMatcher (both tool files)

Expected-by-design breakage on the trimmed branch (mainline keeps everything):
  * fork test files that built fixtures via fromMarkdown/equalsMarkdown no
    longer compile (~35 files),
  * markdown/quill example demos no longer compile,
  * super_editor_clipboard's pasteMarkdown referenced the removed
    deserializeMarkdownToDocument (that package is outside second_brain's
    dependency graph).

Failure mode: every surgery step asserts its target text exists. If the base
branch drifts and a block changes shape, the script STOPS with a clear
message — update the script, don't paper over it.

Usage (from anywhere; the script works on its own repo):
    python3 tools/trim_core.py
    python3 tools/trim_core.py --base fork/composite-node --target fork/composite-node-core

Run it from a clean tree (uncommitted example/ WIP and untracked files are fine;
tracked modifications under super_editor/ would collide with the reset).
The run ends with one local commit on the target branch. Nothing is pushed.
"""

import argparse
import re
import subprocess
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
SE = REPO / "super_editor"


def run(cmd: list[str], **kw) -> str:
    print(f"  $ {' '.join(cmd)}")
    r = subprocess.run(cmd, cwd=REPO, capture_output=True, text=True, **kw)
    if r.returncode != 0:
        print(r.stdout)
        print(r.stderr, file=sys.stderr)
        sys.exit(f"FAILED: {' '.join(cmd)}")
    return r.stdout


def edit(path: Path, pattern: str, replacement: str, *, regex: bool = False, expect: int = 1) -> None:
    """Apply one surgery step with an exact-count assertion."""
    content = path.read_text()
    if regex:
        new, n = re.subn(pattern, replacement, content, flags=re.S | re.M)
    else:
        n = content.count(pattern)
        new = content.replace(pattern, replacement)
    if n != expect:
        sys.exit(
            f"FAILED: {path.relative_to(REPO)}: expected {expect} match(es) of "
            f"{'pattern' if regex else 'text'}, found {n}. The base branch drifted — "
            "update trim_core.py."
        )
    path.write_text(new)
    print(f"  edited {path.relative_to(REPO)} ({n} replacement(s))")


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--base", default="fork/composite-node", help="maintained branch to trim from")
    ap.add_argument("--target", default="fork/composite-node-core", help="disposable trimmed branch (reset each run)")
    args = ap.parse_args()

    # 0. Reset the target branch to the base (regeneration semantics).
    print(f"[0] reset {args.target} <- {args.base}")
    run(["git", "checkout", "-B", args.target, args.base])

    # 1. Delete the serialization layers (lib + tests).
    print("[1] remove serialization layers")
    for d in [
        "super_editor/lib/src/infrastructure/serialization/markdown",
        "super_editor/test/infrastructure/serialization/markdown",
        "super_editor/lib/src/infrastructure/serialization/quill",
        "super_editor/test/infrastructure/serialization/quill",
    ]:
        run(["git", "rm", "-r", "-q", d])

    # 2. Drop the exports from the public barrels.
    print("[2] clean exports")
    edit(
        SE / "lib/super_editor.dart",
        r"// Markdown Serialization\n(?:export 'src/infrastructure/serialization/markdown/[^']+';\n|\n)+",
        "",
        regex=True,
    )
    edit(
        SE / "lib/super_editor.dart",
        r"// Quill Serialization\n(?:export 'src/infrastructure/serialization/quill/[^']+';\n|\n)+",
        "",
        regex=True,
    )
    edit(
        SE / "lib/super_editor_test.dart",
        r"\n// Quill Serialization\nexport 'src/infrastructure/serialization/quill/testing/quill_delta_comparison.dart';\n",
        "",
        regex=True,
    )

    # 3. Drop the two dependencies from the package pubspec.
    print("[3] trim pubspec")
    edit(SE / "pubspec.yaml", "  dart_quill_delta: ^9.4.1\n", "")
    edit(SE / "pubspec.yaml", "  markdown: ^7.2.1\n", "")

    # 4. Remove the markdown surface from the bundled test tools.
    print("[4] strip markdown API from bundled test tools")
    for tool, cfg in [
        ("lib/src/test/super_editor_test/supereditor_test_tools.dart", "TestSuperEditorConfigurator"),
        ("lib/src/test/super_reader_test/reader_test_tools.dart", "TestDocumentConfigurator"),
    ]:
        edit(
            SE / tool,
            rf"  /// Configures the editor with a \[Document\] that's parsed from the\n"
            rf"  /// given \[markdown\]\.\n"
            rf"  {cfg} fromMarkdown\(String markdown\) \{{.*?\n  \}}\n\n"
            rf"(?=  {cfg} withSingleEmptyParagraph)",
            "",
            regex=True,
        )
        edit(
            SE / tool,
            r"Matcher equalsMarkdown\(String markdown\) => DocumentEqualsMarkdownMatcher\(markdown\);\n"
            r"\nclass DocumentEqualsMarkdownMatcher extends Matcher \{.*?\n\}\n\n"
            r"(?=Matcher documentEquivalentTo)",
            "",
            regex=True,
        )

    # 5. Verify: nothing in lib/ may reference the removed layers.
    print("[5] verify lib/ is clean")
    subprocess.run(["flutter", "pub", "get"], cwd=SE, capture_output=True, text=True, check=True)
    bad = []
    for f in (SE / "lib").rglob("*.dart"):
        t = f.read_text()
        for needle in ("package:markdown", "package:dart_quill_delta", "serialization/markdown", "serialization/quill"):
            if needle in t:
                bad.append(f"{f.relative_to(REPO)}: {needle}")
    if bad:
        sys.exit("FAILED: dangling references in lib/:\n" + "\n".join(bad))
    pubspec = (SE / "pubspec.yaml").read_text()
    for dep in ("  markdown: ^", "  dart_quill_delta:"):
        if dep in pubspec:
            sys.exit(f"FAILED: pubspec still declares {dep!r}")

    # Analyze: package lib/ must have zero errors (test/example breakage is by design).
    out = subprocess.run(["flutter", "analyze"], cwd=SE, capture_output=True, text=True).stdout
    lib_errors = [ln for ln in out.splitlines() if ln.strip().startswith("error") and "• lib/" in ln]
    if lib_errors:
        sys.exit("FAILED: lib/ analyze errors:\n" + "\n".join(lib_errors[:20]))
    print("  lib/ analyzes with zero errors")

    # 6. Commit the trim on the target branch.
    print("[6] commit")
    base_sha = run(["git", "rev-parse", "--short", args.base]).strip()
    run(["git", "add",
         "super_editor/lib/super_editor.dart",
         "super_editor/lib/super_editor_test.dart",
         "super_editor/pubspec.yaml",
         "super_editor/lib/src/test/super_editor_test/supereditor_test_tools.dart",
         "super_editor/lib/src/test/super_reader_test/reader_test_tools.dart"])
    run(["git", "commit", "-m",
         f"Trim: remove markdown + quill serialization layers — generated from {base_sha} by tools/trim_core.py\n"
         "\n"
         "Disposable variant branch for a slim dependency graph (second_brain resolves the\n"
         "package via local path). Dropped: serialization/markdown (9 lib files + tests),\n"
         "serialization/quill (8 lib files + tests), their exports from super_editor.dart and\n"
         "super_editor_test.dart, the markdown surface of the bundled test tools (fromMarkdown,\n"
         "equalsMarkdown, DocumentEqualsMarkdownMatcher), and the 'markdown' +\n"
         "'dart_quill_delta' pubspec dependencies. Package lib/ analyzes with zero errors.\n"
         "\n"
         "By design on this branch: fork test files using fromMarkdown/equalsMarkdown fixtures\n"
         "and the markdown/quill example demos no longer compile. Mainline keeps everything."])
    print(f"\nDone: {args.target} = {run(['git', 'log', '--oneline', '-1']).strip()}")
    print("Nothing was pushed. Re-run the script any time to regenerate from the base branch.")


if __name__ == "__main__":
    main()
