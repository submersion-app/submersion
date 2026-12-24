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

Pure stdlib, like check_ci_success_gate.py, whose job parser this reuses.

Usage: check_release_environment.py [workflow.yml ...]
"""

import glob
import os
import re
import sys

from check_ci_success_gate import _job_lines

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

_SECRET = re.compile(r"\bsecrets(?:\.|\[['\"])([A-Za-z_][A-Za-z0-9_]*)")
_USES = re.compile(r"^    uses:")
_ENVIRONMENT = re.compile(r"^    environment:\s*([^\s#]*)")
_ENVIRONMENT_NAME = re.compile(r"^      name:\s*([^\s#]+)")


def _environment(body):
    """Return the environment a job names, or None."""
    for index, line in enumerate(body):
        match = _ENVIRONMENT.match(line)
        if not match:
            continue
        if match.group(1):
            return match.group(1).strip("'\"")
        for child in body[index + 1:]:
            if not child.startswith("      "):
                return None
            name = _ENVIRONMENT_NAME.match(child)
            if name:
                return name.group(1).strip("'\"")
    return None


def _release_secrets(lines):
    """Return the sorted release secrets the lines use, comments aside."""
    code = [line for line in lines if not line.lstrip().startswith("#")]
    return sorted(set(_SECRET.findall("\n".join(code))) - REPOSITORY_SECRETS)


def workflow_level_secrets(text):
    """Return the release secrets used outside the `jobs:` block."""
    outside, in_jobs = [], False
    for line in text.splitlines():
        if re.match(r"[^\s#]", line):
            in_jobs = line.startswith("jobs:")
        if not in_jobs:
            outside.append(line)
    return _release_secrets(outside)


def release_jobs(text):
    """Return (job, [secret names], environment) for each job that uses one."""
    found = []
    for job, lines in _job_lines(text):
        body = [ln for ln in lines if not ln.lstrip().startswith("#")]
        if any(_USES.match(line) for line in body):
            continue
        names = _release_secrets(body)
        if names:
            found.append((job, names, _environment(body)))
    return found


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
    ]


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
