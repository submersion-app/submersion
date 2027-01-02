#!/usr/bin/env python3
"""Verify every job that uses a release secret names the release environment.

The signing certificates, store keys and publishing tokens are secrets of the
`release` environment, not of the repository (issue #6037). GitHub hands a job
that does not name the environment an empty string instead, with no error, so
a forgotten line would only show up as a failed or unsigned release build.

A job that calls a reusable workflow is exempt: GitHub does not allow
`environment` there. The called workflow's own jobs name it.

A release secret at the workflow level (a top-level `env:`) is refused
outright: it reaches every job, including those that name no environment.

Pure stdlib, like check_workflow_run_guard.py, whose job parser this reuses.
It reads any indentation. In a workflow that uses a release secret, a job it
cannot read is a violation, never a pass: a header that is not a plain job id,
or content from a YAML alias in a job that does not name the environment.

Usage: check_release_environment.py [workflow.yml ...]
"""

import glob
import os
import re
import sys

from check_workflow_run_guard import (
    _JOBS_KEY,
    _indent,
    _is_blank,
    _is_top_level_key,
    _parse_jobs,
)

ENVIRONMENT = "release"

# Secrets that stay at the repository level, because pull request builds use
# them and a pull request's ref may not use the environment. Everything else
# needs the environment, so a new secret is covered without an edit here.
REPOSITORY_SECRETS = frozenset(
    {
        "GITHUB_TOKEN",
        "CODECOV_TOKEN",
        "GOOGLE_DRIVE_CLIENT_SECRET",
        "APPLE_DEVELOPMENT_CERTIFICATE_BASE64",
        "APPLE_DEVELOPMENT_CERTIFICATE_PASSWORD",
    }
)

# GitHub reads context and secret names in any letter case.
_SECRET = re.compile(
    r"\bsecrets(?:\.|\[['\"])([A-Za-z_][A-Za-z0-9_]*)", re.IGNORECASE
)
# The context used any other way, as in `toJSON(secrets)` or
# `secrets[matrix.key]`, can reach every secret. Only inside `${{ }}`, since
# `secrets:` is also a key. `outputs.secrets` is another context's property.
_EXPRESSION = re.compile(r"\$\{\{(.*?)\}\}", re.DOTALL)
_UNNAMED_SECRET = re.compile(
    r"(?<![\w.-])secrets\b(?!\.[A-Za-z_]|\[['\"])", re.IGNORECASE
)
UNNAMED = "secrets it does not name"

# A job's own keys, matched only at the indentation of the job's first key.
_USES = re.compile(r"^\s+uses:")
_ENVIRONMENT = re.compile(r"^\s+environment:\s*([^\s#]*)")
_ENVIRONMENT_NAME = re.compile(r"^\s+name:\s*([^\s#]+)")
# A line whose whole value is an alias: `steps: *steps`, `- *step`, `<<: *job`.
_ALIAS = re.compile(r"^\s*(?:-\s+)?(?:[\w<-]+\s*:\s*)?\*[\w-]+\s*(?:#.*)?$")


def _has_key(body, key):
    """Return True if the job itself, not a step in it, has the key."""
    return any(
        _indent(line) == _indent(body[0]) and key.match(line) for line in body
    )


def _environment(body):
    """Return the environment a job names, or None."""
    for index, line in enumerate(body):
        match = _ENVIRONMENT.match(line)
        if not match or _indent(line) != _indent(body[0]):
            continue
        if match.group(1):
            return match.group(1).strip("'\"")
        for child in body[index + 1:]:
            if _indent(child) <= _indent(line):
                return None
            name = _ENVIRONMENT_NAME.match(child)
            if name and _indent(child) == _indent(body[index + 1]):
                return name.group(1).strip("'\"")
    return None


def _release_secrets(lines):
    """Return the sorted release secrets the lines use, comments aside."""
    code = "\n".join(line for line in lines if not _is_blank(line))
    names = {name.upper() for name in _SECRET.findall(code)} - REPOSITORY_SECRETS
    unnamed = any(map(_UNNAMED_SECRET.search, _EXPRESSION.findall(code)))
    return sorted(names) + ([UNNAMED] if unnamed else [])


def workflow_level_secrets(text):
    """Return the release secrets used outside the `jobs:` block."""
    outside, in_jobs = [], False
    for line in text.splitlines():
        if _is_top_level_key(line):
            in_jobs = bool(_JOBS_KEY.match(line))
        if not in_jobs:
            outside.append(line)
    return _release_secrets(outside)


def _own_jobs(text):
    """Yield (job, its lines) for each job that runs here, blank lines aside.

    Left out are the jobs that call a reusable workflow.
    """
    for job, lines in _parse_jobs(text)[0]:
        body = [line for line in lines if not _is_blank(line)]
        if body and not _has_key(body, _USES):
            yield job, body


def release_jobs(text):
    """Return (job, [secret names], environment) for each job that uses one."""
    found = [
        (job, _release_secrets(body), _environment(body))
        for job, body in _own_jobs(text)
    ]
    return [entry for entry in found if entry[1]]


def unreadable(text):
    """Return one message per job that may use a release secret unseen."""
    if not _release_secrets(text.splitlines()):
        return []
    return _parse_jobs(text)[1] + [
        f"{job}: takes part of itself from a YAML alias, which may use a"
        f" release secret, but does not set `environment: {ENVIRONMENT}`"
        for job, body in _own_jobs(text)
        if _environment(body) != ENVIRONMENT and any(map(_ALIAS.match, body))
    ]


def problems(text):
    """Return one message per place that uses a release secret unprotected."""
    names = workflow_level_secrets(text)
    found = [
        f"workflow level: uses {', '.join(names)}; bind it in the job that"
        f" needs it, which can set `environment: {ENVIRONMENT}`"
    ] if names else []
    return found + [
        f"{job}: uses {', '.join(names)} but does not set"
        f" `environment: {ENVIRONMENT}`"
        for job, names, environment in release_jobs(text)
        if environment != ENVIRONMENT
    ] + unreadable(text)


def workflow_files(root="."):
    """Return every workflow file under the given repository root."""
    folder = os.path.join(root, ".github", "workflows")
    return sorted(
        glob.glob(os.path.join(folder, "*.yml"))
        + glob.glob(os.path.join(folder, "*.yaml"))
    )


def main(paths):
    failures, covered = [], 0
    for path in paths:
        with open(path, encoding="utf-8") as handle:
            text = handle.read()
        covered += len(release_jobs(text))
        failures += [f"{path}: {problem}" for problem in problems(text)]
    for failure in failures:
        print(f"::error::{failure}")
    if failures:
        print("See docs/developer/release-secrets-setup.md.")
        return 1
    if not covered:
        print("::error::Found no job that uses a release secret; the parser is stale.")
        return 1
    print(f"OK: all {covered} jobs that use a release secret name the environment.")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:] or workflow_files()))
