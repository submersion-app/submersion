#!/usr/bin/env python3
"""Count a diff's lines of code, flag fixed risks and pick the review depth (#6027).

Part of the submersion-review skill (.claude/skills/submersion-review/). The
depth must not depend on who runs the review or on a model's judgement, so
it follows fixed rules here; the reasons and the data behind them are in
docs/design/specs/2026-12-22-submersion-review-skill-design.md.

* Only hand-written code counts. Tests, generated files, translations and
  docs change a lot of lines without adding much to review. Build and
  platform files (manifests, Podfile, CMakeLists.txt, ...), the
  libdivecomputer patches and the submodule pointer count as code.
* `low` when no line of code changed, otherwise `high`. Every review run has
  a fixed base cost, so a middle depth would save little on small PRs but
  review them less thoroughly.
* Two risks are detected by fixed rules rather than asked of a model, so the
  extra `xhigh` pass does not flip between runs: a schema or migration
  change (a changed column or key included), and native code or the boundary to it (platform channels, FFI,
  Pigeon). The migrations folder counts whole, because data-only migrations
  carry no schema keyword.
* A file whose patch GitHub leaves out (very large changes) cannot be
  scanned. A Dart file like that is listed under `risk_unknown`, so the
  review sends it to the extra pass instead of skipping it silently.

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
import os
import posixpath
import re
import subprocess
import sys

DEFAULT_REPO = "submersion-app/submersion"
PAGE_SIZE = 100
MAX_PAGES = 30  # GitHub lists at most 3,000 files of a PR

GENERATED = re.compile(
    r"(\.(g|freezed|mocks|generated|pb|pbenum|pbjson|pbgrpc|gr)\.\w+$|"
    r"generated_plugin|GeneratedPluginRegistrant|(?<!sqlite3_wasm)\.lock$|drift_schemas/|"
    r"^lib/l10n/arb/app_localizations.*\.dart$)"
)
# Native tests too: RunnerTests/, androidTest/ and a plugin's Tests/ folder.
TEST = re.compile(
    r"((^|/)(test|integration_test|test_driver|androidTest|\w*Tests)/|"
    r"_test\.(dart|py|sh|rb|cc|cpp)$|[a-z0-9]Tests?\.(swift|kt|java)$)"
)
CODE = re.compile(
    r"(\.(dart|kt|kts|java|aidl|swift|m|mm|c|cc|cpp|h|hpp|py|sh|rb|js|ya?ml|"
    r"gradle|cmake|pro|xml|plist|entitlements|xcconfig|pbxproj|podspec|iss|"
    r"frag|vert|glsl|fmat|patch|storyboard|xib|xcprivacy|xcscheme|properties|rc|"
    r"manifest)$|"
    r"(^|/)(CMakeLists\.txt|Podfile|Fastfile|Appfile|Gemfile|Dockerfile|Makefile)$|"
    r"^hooks/|^\.gitmodules$|"
    r"^web_hosting/(Caddyfile|_headers|[^/]+\.conf)$|"
    r"^web/([^/]+\.html|manifest\.json)$|"
    # Data the app shows as facts (emergency numbers, chambers), and the SDK.
    r"^(assets/data|config|scripts|tool)/.+\.json$|^scripts/(.+/)?requirements[\w-]*\.txt$|^\.github/flutter-version\.txt$|"
    # URL and checksum of the web database, kept by hand.
    r"^scripts/web/sqlite3_wasm\.lock$|"
    # Instructions an agent carries out are code, not documentation.
    r"^\.claude/skills/|^CLAUDE\.md$|^\.github/copilot-instructions\.md$)"
)
INSTRUCTIONS = re.compile(r"^\.claude/skills/|^CLAUDE\.md$|^\.github/copilot-instructions\.md$")
NATIVE = re.compile(
    r"(\.(kt|java|aidl|swift|m|mm|c|cc|cpp|h|hpp|patch)$|"
    r"(^|/)CMakeLists\.txt$|(^|/)pigeons/)"
)
# The Dart side of the native boundary: platform channels, FFI and Pigeon.
CHANNEL = re.compile(
    r"(\b(\w*MethodChannel|EventChannel|BasicMessageChannel|invoke(Map|List)?Method|receiveBroadcastStream|"
    r"setMethodCallHandler|DynamicLibrary|lookupFunction|NativeFunction|NativeCallable|asFunction)\b|"
    r"dart:ffi|@(HostApi|FlutterApi|Native)\b|\bextends\s+(ffi\.)?(Struct|Union|Opaque)\b)"
)
# Drift table definitions, their columns and keys, migration steps and the schema version (Dart,
# case-sensitive), SQL run through customStatement(), which is how most
# migrations in this repo work (SQL, any case), and version checks such as
# `if (from < 42)`, counted only in database code where they mean a schema
# version rather than, say, a date range.
SCHEMA_DART = re.compile(
    r"(extends\s+Table\b|@TableIndex\b|\b(Text|Int|Int64|BigInt|Real|Bool|DateTime|Blob)Column\s+get\b|"
    r"\bget\s+(primaryKey|uniqueKeys)\b|[sS]chemaVersion|MigrationStrategy|\bMigrator\b|"
    r"\b(createAll|createTable|addColumn|alterTable|renameColumn|deleteTable|createIndex|"
    r"createTrigger|createView)\(|\bm\.drop\()"
)
SCHEMA_SQL = re.compile(
    r"(\b(ALTER|DROP)\s+(TABLE|INDEX|TRIGGER|VIEW)\b|"
    r"\bCREATE\s+(TEMP(ORARY)?\s+|UNIQUE\s+|VIRTUAL\s+)?(TABLE|INDEX|TRIGGER|VIEW)\b)",
    re.IGNORECASE,
)
# The end of a column definition, which may span several lines.
COLUMN_END = re.compile(r"\)\(\)\s*;|\.(withDefault|clientDefault|references|customConstraint)\(")
SCHEMA_VERSION_CHECK = re.compile(r"\bfrom\s*<\s*\d+")
DATABASE = re.compile(r"^lib/core/database/")
MIGRATIONS = re.compile(r"^lib/core/database/migrations/")
# Files that hold only table definitions: a column can span several lines, so
# there every changed line counts, except comments and blank lines.
TABLES = re.compile(r"^lib/core/database/(tables/|local_cache_(\w+_tables?|database)\.dart$)")
# Steps of a migration by name, for one this checkout does not know yet: a PR
# is read from GitHub, and the local folder may lag behind.
STEP_NAME = re.compile(
    r"^lib/core/database/\w*(repairs?|backfill|heal|upgrade|scrub|shift|move|fill|relink|seed|stamp|"
    r"uniqueness|adoption|identity|staging|schema)\.dart$"
)
COMMENT = re.compile(r"^\s*(//|$)")


def is_schema_line(path, line):
    if COMMENT.match(line):
        return False
    if SCHEMA_DART.search(line) or SCHEMA_SQL.search(line):
        return True
    if TABLES.search(path):
        return True
    return bool(DATABASE.search(path) and (SCHEMA_VERSION_CHECK.search(line) or COLUMN_END.search(line)))


def submodule_paths(root):
    """Submodule paths from .gitmodules; a changed pointer is native code."""
    try:
        with open(os.path.join(root, ".gitmodules"), encoding="utf-8") as fh:
            text = fh.read()
    except OSError:
        return set()
    return {m.strip() for m in re.findall(r"^\s*path\s*=\s*(.+)$", text, re.MULTILINE)}


def imported_files(root, path):
    """The repository files a Dart file imports."""
    try:
        with open(os.path.join(root, path), encoding="utf-8") as fh:
            text = fh.read()
    except OSError:
        return set()
    found = set()
    for target in re.findall(r"^\s*import\s+['\"]([^'\"]+)['\"]", text, re.MULTILINE):
        if target.startswith("package:submersion/"):
            found.add("lib/" + target[len("package:submersion/"):])
        elif ":" not in target:
            found.add(posixpath.normpath(posixpath.join(posixpath.dirname(path), target)))
    return found


def migration_steps(root):
    """The database files the migrations import, directly or through another
    step. The steps that rewrite stored rows live there, mostly without a
    schema keyword in the changed line."""
    folder = "lib/core/database/migrations"
    try:
        pending = ["%s/%s" % (folder, n) for n in os.listdir(os.path.join(root, folder)) if n.endswith(".dart")]
    except OSError:
        return set()
    steps = set()
    while pending:
        for path in imported_files(root, pending.pop()):
            # database.dart is mostly other things; its lines are scanned.
            if DATABASE.search(path) and path != "lib/core/database/database.dart" and path not in steps:
                steps.add(path)
                pending.append(path)
    return steps


def is_migration_step(path):
    if path in MIGRATION_STEPS:
        return True
    return bool(STEP_NAME.search(path)) and not os.path.exists(os.path.join(ROOT, path))


ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
SUBMODULES = submodule_paths(ROOT)
MIGRATION_STEPS = migration_steps(ROOT)


def classify(path):
    """generated, l10n, test, docs, code or other."""
    if path in SUBMODULES:
        return "code"
    if GENERATED.search(path):
        return "generated"
    if path.endswith(".arb"):
        return "l10n"
    if TEST.search(path):
        return "test"
    if (path.endswith(".md") and not INSTRUCTIONS.search(path)) or path.startswith("docs/"):
        return "docs"
    if CODE.search(path):
        return "code"
    return "other"


def changed_lines(patch):
    """The added and removed lines of a unified diff, without the +/- sign.

    File headers (`--- a/x`, `+++ b/x`) only come before the first hunk, so a
    removed line that itself starts with `--` is still counted.
    """
    lines, in_hunk = [], False
    # Not splitlines(): it also breaks at a form feed or U+2028 inside a line.
    for line in (patch or "").split("\n"):
        if line.startswith("@@"):
            in_hunk = True
        elif line.startswith("diff --git"):
            in_hunk = False
        elif in_hunk and line[:1] in ("+", "-"):
            lines.append(line[1:])
    return lines


def to_int(value):
    try:
        return int(value)
    except (TypeError, ValueError):
        return 0  # git --numstat prints "-" for binary files


def summarize(files, truncated=False):
    code_lines, code_files = 0, []
    schema, native, no_patch, unknown = [], [], [], []
    for entry in files:
        path = entry.get("filename") if isinstance(entry, dict) else None
        if not isinstance(path, str) or not path:
            continue
        # A moved file is judged by its old path too: code moved to a test or
        # docs folder is gone from the app.
        old = entry.get("previous_filename")
        paths = [path] + ([old] if isinstance(old, str) and old else [])
        kinds = [classify(p) for p in paths]
        patch = entry.get("patch")
        if not isinstance(patch, str):
            patch = ""
        lines = changed_lines(patch)
        # Also one that .gitmodules here does not list: new, or removed.
        submodule = path in SUBMODULES or any(x.startswith("Subproject commit ") for x in lines)
        if submodule:
            kinds = ["code"]
        if "code" not in kinds:
            continue
        code_files.append(path)
        changes = to_int(entry.get("additions")) + to_int(entry.get("deletions"))
        if submodule:
            changes = max(changes, 1)  # a moved pointer reports no lines
        if not patch and changes:
            no_patch.append(path)  # GitHub leaves out the patch of very large files
            if path.endswith(".dart"):
                unknown.append(path)
        if set(kinds) != {"code"}:
            changes = max(changes, 1)  # code came or went, even without a changed line
        dart = path.endswith(".dart")
        if any(NATIVE.search(p) for p in paths) or submodule or (
            dart and any(CHANNEL.search(x) for x in lines)
        ):
            native.append(path)
        code_lines += changes
        if any(MIGRATIONS.search(p) or is_migration_step(p) for p in paths) or (
            dart and any(is_schema_line(p, x) for p in paths for x in lines)
        ):
            schema.append(path)
    return {
        "code_lines": code_lines,
        "code_files": len(code_files),
        "code_paths": code_files,
        "files_total": len(files),
        "depth": "low" if code_lines == 0 else "high",
        "risk_fixed": {"schema": schema, "native": native},
        "risk_unknown": [p for p in unknown if p not in schema and p not in native],
        "no_patch": no_patch,
        "truncated": truncated,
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


# Plain output whatever the user's git config says: no colour, no external
# diff tool, no quoted non-ASCII paths. Renames are found as GitHub finds them,
# so a moved file counts the same for a branch as for its PR.
_GIT = ["git", "-c", "core.quotePath=false", "-c", "color.ui=never"]
_DIFF = ["diff", "--no-color", "--no-ext-diff", "--find-renames"]


def files_from_git(rng, run=None):
    run = run or (lambda args: _run(_GIT + args))
    files = []
    rows = iter(run(_DIFF + ["--numstat", "-z", rng]).split("\0"))
    for row in rows:
        parts = row.strip("\n").split("\t")
        if len(parts) != 3:
            continue
        additions, deletions, path = parts
        paths = [path]
        if not path:  # a rename: the old and the new path follow as own fields
            paths = [next(rows, ""), next(rows, "")]
            path = paths[1]
        if not path:
            continue
        # numstat names paths from the top of the repository; :(top) reads
        # them from there too when the script runs in a subfolder.
        patch = run(_DIFF + ["-U0", rng, "--"] + [":(top)" + p for p in paths])
        entry = {"filename": path, "additions": additions, "deletions": deletions, "patch": patch}
        if len(paths) == 2:
            entry["previous_filename"] = paths[0]  # the name GitHub's API uses
        files.append(entry)
    return files


def files_from_pr(number, repo, run=None):
    """The PR's files and whether the list was cut off at GitHub's limit."""
    run = run or _run
    files = []
    for page in range(1, MAX_PAGES + 1):
        url = "repos/%s/pulls/%s/files?per_page=%d&page=%d" % (repo, number, PAGE_SIZE, page)
        part = json.loads(run(["gh", "api", url]))
        if not isinstance(part, list):
            raise ValueError("unexpected answer from the GitHub API: %r" % (part,))
        files.extend(part)
        if len(part) < PAGE_SIZE:
            return files, False
    return files, True


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    source = parser.add_mutually_exclusive_group()
    source.add_argument("--pr")
    source.add_argument("--git")
    parser.add_argument("--repo", default=DEFAULT_REPO)
    args = parser.parse_args(argv)
    if args.pr == "" or args.git == "":
        parser.error("--pr and --git need a value")
    truncated = False
    try:
        if args.pr:
            files, truncated = files_from_pr(args.pr, args.repo)
        elif args.git:
            files = files_from_git(args.git)
        else:
            sys.stdin.reconfigure(encoding="utf-8")
            files = json.load(sys.stdin)
    except FileNotFoundError as error:
        sys.exit("Command not found: %s" % error.filename)
    except subprocess.CalledProcessError as error:
        sys.exit("%s failed: %s" % (" ".join(error.cmd[:3]), (error.stderr or "").strip()))
    except ValueError as error:
        sys.exit("Unreadable input: %s" % error)
    if not isinstance(files, list):
        sys.exit("Expected a JSON list of files.")
    print(json.dumps(summarize(files, truncated), indent=2, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    sys.exit(main())
