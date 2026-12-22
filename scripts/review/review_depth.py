#!/usr/bin/env python3
"""Count a diff's lines of code, flag fixed risks and pick the review depth (#6027).

Part of the submersion-review skill (.claude/skills/submersion-review/). The
depth must not depend on who runs the review or on a model's judgement, so
it follows fixed rules here; the reasons and the data behind them are in
docs/design/specs/2026-12-22-submersion-review-skill-design.md.

* Only hand-written code counts. Tests, generated files, translations and
  docs change a lot of lines without adding much to review.
* `low` when no line of code changed, otherwise `high`. Every review run has
  a fixed base cost, so a middle depth would save little on small PRs but
  review them less thoroughly.
* Two risks are detected by fixed rules rather than asked of a model, so the
  extra `xhigh` pass does not flip between runs: a schema or migration
  change, and native code or a platform channel. The migrations folder
  counts whole, because data-only migrations carry no schema keyword.

Input, one of:
  --pr N [--repo OWNER/NAME]  the PR's file list from the GitHub REST API,
                              page by page (cloud sessions block GraphQL
                              and `gh api --paginate`)
  --git RANGE                 a local diff in the current directory
  stdin                       a JSON list shaped like `pulls/N/files`

Output: JSON with the counts, the fixed risks and the depth.
"""

import argparse
import json
import re
import subprocess
import sys

DEFAULT_REPO = "submersion-app/submersion"
PAGE_SIZE = 100
MAX_PAGES = 30  # GitHub lists at most 3,000 files of a PR

GENERATED = re.compile(
    r"(\.g\.dart$|\.freezed\.dart$|\.mocks\.dart$|generated_plugin|"
    r"GeneratedPluginRegistrant|\.lock$|drift_schemas/|^lib/l10n/.*\.dart$)"
)
TEST = re.compile(r"(^|/)(test|integration_test|test_driver)/")
CODE = re.compile(
    r"\.(dart|kt|kts|java|swift|m|mm|c|cc|cpp|h|py|sh|ya?ml|gradle|cmake)$"
)
NATIVE = re.compile(r"\.(kt|java|swift|m|mm|c|cc|cpp|h)$")
CHANNEL = re.compile(r"\b(MethodChannel|EventChannel|BasicMessageChannel)\b")
# Drift table definitions, migration steps, the schema version, and SQL run
# through customStatement(), which is how most migrations in this repo work.
SCHEMA = re.compile(
    r"(extends\s+Table\b|schemaVersion|MigrationStrategy|"
    r"\b(createTable|addColumn|alterTable|renameColumn|deleteTable)\(|"
    r"\b(ALTER|CREATE|DROP)\s+TABLE\b|\b(CREATE|DROP)\s+(UNIQUE\s+)?INDEX\b|"
    r"\bfrom\s*<\s*\d+)",
    re.IGNORECASE,
)
MIGRATIONS = re.compile(r"^lib/core/database/migrations/")


def classify(path):
    """generated, l10n, test, docs, code or other."""
    if GENERATED.search(path):
        return "generated"
    if path.endswith(".arb"):
        return "l10n"
    if TEST.search(path):
        return "test"
    if path.endswith(".md") or path.startswith("docs/"):
        return "docs"
    if CODE.search(path):
        return "code"
    return "other"


def changed_lines(patch):
    """The added and removed lines of a unified diff, without the +/- sign."""
    return [
        line[1:]
        for line in (patch or "").splitlines()
        if line[:1] in ("+", "-") and not line.startswith(("+++", "---"))
    ]


def to_int(value):
    try:
        return int(value)
    except (TypeError, ValueError):
        return 0  # git --numstat prints "-" for binary files


def summarize(files):
    code_lines, code_files, schema, native, no_patch = 0, [], [], [], []
    for entry in files:
        path = entry.get("filename") if isinstance(entry, dict) else None
        if not path or classify(path) != "code":
            continue
        code_lines += to_int(entry.get("additions")) + to_int(entry.get("deletions"))
        code_files.append(path)
        patch = entry.get("patch")
        if not patch:
            no_patch.append(path)  # GitHub leaves out the patch of very large files
        lines = changed_lines(patch)
        if NATIVE.search(path) or any(CHANNEL.search(x) for x in lines):
            native.append(path)
        if MIGRATIONS.search(path) or (
            path.endswith(".dart") and any(SCHEMA.search(x) for x in lines)
        ):
            schema.append(path)
    return {
        "code_lines": code_lines,
        "code_files": len(code_files),
        "files_total": len(files),
        "depth": "low" if code_lines == 0 else "high",
        "risk_fixed": {"schema": schema, "native": native},
        "no_patch": no_patch,
    }


def _run(args):
    # git and gh print UTF-8; Windows would decode as cp1252 otherwise.
    return subprocess.run(
        args,
        capture_output=True,
        text=True,
        check=True,
        encoding="utf-8",
        errors="replace",
    ).stdout


def files_from_git(rng, run=None):
    run = run or (lambda args: _run(["git", *args]))
    files = []
    for row in run(["diff", "--numstat", rng]).splitlines():
        parts = row.split("\t")
        if len(parts) != 3:
            continue
        additions, deletions, path = parts
        patch = run(["diff", "-U0", rng, "--", path])
        files.append(
            {"filename": path, "additions": additions, "deletions": deletions, "patch": patch}
        )
    return files


def files_from_pr(number, repo, run=None):
    run = run or _run
    files = []
    for page in range(1, MAX_PAGES + 1):
        url = "repos/%s/pulls/%s/files?per_page=%d&page=%d" % (repo, number, PAGE_SIZE, page)
        part = json.loads(run(["gh", "api", url]))
        if not isinstance(part, list):
            raise ValueError("unexpected answer from the GitHub API: %r" % (part,))
        files.extend(part)
        if len(part) < PAGE_SIZE:
            break
    return files


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--pr")
    parser.add_argument("--repo", default=DEFAULT_REPO)
    parser.add_argument("--git")
    args = parser.parse_args(argv)
    if args.pr:
        files = files_from_pr(args.pr, args.repo)
    elif args.git:
        files = files_from_git(args.git)
    else:
        sys.stdin.reconfigure(encoding="utf-8")
        files = json.load(sys.stdin)
    if not isinstance(files, list):
        sys.exit("Expected a JSON list of files.")
    print(json.dumps(summarize(files), indent=2, ensure_ascii=False))


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    main()
