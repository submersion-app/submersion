#!/usr/bin/env python3
"""Tell CI when a pull request push only merges main into a built head.

A `pull_request` run already tests the merge of the branch into the current
main, so merging main into the branch adds a commit without adding coverage.
A contributor whose tooling does that on every merge to main, across every
open pull request, starts a full pipeline per branch each time. The Linux jobs
absorb it; the macOS runners do not. On 2026-12-29 three such waves left the
iOS and macOS builds of every other pull request queued for close to an hour
(issue #6301).

This script lets the `changes` job skip the iOS, macOS and Windows builds for
such a push. Windows runners did not queue in those waves; that build is
skipped because it too repeats a result the pull request already has.
It answers `merge_only=true` only when all of these hold:

  1. The head commit is a clean merge of main: two parents, exactly one of
     them on main, and a tree identical to the one `git merge-tree` produces
     from those parents. A resolved conflict or an edit slipped into the merge
     gives a different tree, so it is built like any other change.
  2. An earlier head of this pull request, reached by walking back through
     clean merges of main only, already passed every job being skipped.
  3. Everything main has changed since that earlier head last met it lies in
     paths the jobs that still run also compile (SHARED_PREFIXES), or that no
     build reads. The earlier builds ran against an older main, so the merge
     puts a combination in front of the skipped builds that they never saw.
     For a Dart or docs change, analyze, the tests and the Android, Linux and
     web builds see the same combination. A change to ios/, macos/, windows/,
     the pubspec files, a plugin, the build scripts or any unlisted path is
     one only the skipped builds would compile, so the builds run.
  4. The pull request does not change what the macOS integration tests cover
     (MACOS_NATIVE). Those tests run on macOS only, so nothing that still
     runs stands in for them, and such a pull request is built in full.

The second condition matters because a new push cancels the run before it.
Without it, a real commit followed minutes later by a merge of main would have
its builds cancelled by the merge and then skipped for the merge, and would
never be built at all. A run trimmed by this script has skipped builds, so it
cannot vouch for the next one: the walk continues to the head that was built,
and the third condition then covers everything main changed since that head.

On `merge_only=true` the script also writes `reused_run_id`, the run whose
builds stand in. The artifact-links workflow uses it to keep that run's macOS
and Windows downloads on the pull request.

Fail-safe throughout: an unknown commit, a git too old for `merge-tree
--write-tree`, an API error or a missing token all answer `merge_only=false`,
and the builds run. The script always exits 0. Standard library only.

Environment: HEAD_SHA (the pull request's head commit), MAIN_REFS (space
separated refs or shas that are on main; default `origin/main`), MACOS_NATIVE
(`true` when the pull request changes what the macOS integration tests cover),
GITHUB_REPOSITORY, GITHUB_WORKFLOW_REF, GITHUB_OUTPUT, GH_TOKEN or
GITHUB_TOKEN (needs actions: read), GITHUB_API_URL (optional).
"""

import json
import os
import subprocess
import sys
import urllib.request

# The builds a merge-only push skips on every code pull request: the two that
# take a macOS runner, and the Windows one. A test in merge_only_push_test.py
# fails if these names and the jobs ci.yaml lets such a push skip drift apart.
SKIPPED_BUILD_JOBS = ("Build iOS", "Build macOS", "Build Windows")

# Where a commit on main can land without changing what only the skipped
# builds compile. lib/, test/ and integration_test/ are Dart that analyze, the
# tests and the Android, Linux and web builds compile too; docs/ is read by no
# build; android/, linux/ and web/ feed only builds that still run. This is an
# allowlist on purpose: a path added to the repository later counts as a
# native build input until someone lists it here.
SHARED_PREFIXES = (
    "lib/",
    "test/",
    "integration_test/",
    "docs/",
    "android/",
    "linux/",
    "web/",
)

# Blocking paths named in the log before the rest are counted.
_PATHS_SHOWN = 3

# Earlier heads tried before giving up. Each costs at least one API call, and
# a branch this many merges past its last built head is due a build anyway.
MAX_CHAIN = 10

_PAGE = 100


def run_git(*args):
    """Run git in the current directory; the caller reads the return code."""
    return subprocess.run(
        ["git", *args], capture_output=True, text=True, check=False
    )


def on_main(git, commit, main_refs):
    """Whether any of main_refs contains commit. An unknown ref contains nothing."""
    return any(
        git("merge-base", "--is-ancestor", commit, ref).returncode == 0
        for ref in main_refs
    )


def branch_parent(git, commit, main_refs):
    """The pull request's side of commit, if commit is a clean merge of main.

    None for anything else: an ordinary commit, an octopus merge, a merge of
    another branch, a merge whose two parents are both on main, or a merge
    whose tree differs from the automatic one.
    """
    listed = git("rev-list", "--parents", "-n", "1", commit)
    if listed.returncode != 0:
        return None
    parents = listed.stdout.split()[1:]
    if len(parents) != 2:
        return None
    branch_side = [p for p in parents if not on_main(git, p, main_refs)]
    if len(branch_side) != 1:
        return None
    tree = git("rev-parse", "--verify", "--quiet", f"{commit}^{{tree}}")
    merged = git("merge-tree", "--write-tree", *parents)
    if tree.returncode != 0 or merged.returncode != 0:
        return None
    automatic = merged.stdout.splitlines()[0].strip() if merged.stdout else ""
    if automatic != tree.stdout.strip():
        return None
    return branch_side[0]


def merge_chain(git, head, main_refs, limit=MAX_CHAIN):
    """Earlier heads that head differs from only by clean merges of main.

    Nearest first. Empty when head is not itself a clean merge of main.
    """
    chain = []
    commit = head
    while len(chain) < limit:
        parent = branch_parent(git, commit, main_refs)
        if parent is None:
            break
        chain.append(parent)
        commit = parent
    return chain


def shared_with_running_jobs(path):
    """Whether a change to path on main is one the remaining jobs also see."""
    return path.endswith(".md") or path.startswith(SHARED_PREFIXES)


def main_changes(git, built, main_refs):
    """Paths main has changed since the newest main commit that built contains.

    An earlier run of `built` tested it merged into main as main stood then,
    which was at least that recent. So this list covers everything that can
    separate the tree that run built from the tree being tested now; it may
    name more, never less. Sorted. None when no main ref can be compared.
    """
    paths = None
    for ref in main_refs:
        base = git("merge-base", built, ref)
        if base.returncode != 0:
            continue
        # --no-renames lists both sides of a move; -z keeps a path with
        # unusual characters unquoted.
        listed = git("diff", "--no-renames", "--name-only", "-z", base.stdout.strip(), ref)
        if listed.returncode != 0:
            return None
        found = {name for name in listed.stdout.split("\0") if name}
        paths = found if paths is None else paths | found
    return None if paths is None else sorted(paths)


def api_get(path, env=os.environ):
    """GET a GitHub REST path and decode its JSON body."""
    base = env.get("GITHUB_API_URL", "https://api.github.com")
    token = env.get("GH_TOKEN") or env.get("GITHUB_TOKEN", "")
    request = urllib.request.Request(base + path)
    request.add_header("Accept", "application/vnd.github+json")
    request.add_header("X-GitHub-Api-Version", "2022-11-28")
    if token:
        request.add_header("Authorization", f"Bearer {token}")
    with urllib.request.urlopen(request, timeout=30) as response:
        return json.load(response)


def list_jobs(fetch, repo, run_id):
    """Every job of a run, latest attempt only, across pages."""
    jobs = []
    page = 1
    while True:
        body = fetch(
            f"/repos/{repo}/actions/runs/{run_id}/jobs"
            f"?filter=latest&per_page={_PAGE}&page={page}"
        )
        batch = body.get("jobs", [])
        jobs.extend(batch)
        if len(batch) < _PAGE or len(jobs) >= body.get("total_count", 0):
            return jobs
        page += 1


def workflow_file(env):
    """The workflow's file name, from GITHUB_WORKFLOW_REF."""
    ref = env.get("GITHUB_WORKFLOW_REF", "")
    path = ref.split("@", 1)[0]
    return path.rsplit("/", 1)[-1] or "ci.yaml"


def passed_run(fetch, repo, workflow, sha, required):
    """A pull-request run at sha in which every required job succeeded.

    Judged by the jobs, not the run: a run cancelled by the next push still
    counts if its builds had finished, and a green run that skipped them does
    not. None when there is no such run.
    """
    listing = fetch(
        f"/repos/{repo}/actions/workflows/{workflow}/runs"
        f"?head_sha={sha}&event=pull_request&per_page=20"
    )
    for run in listing.get("workflow_runs", []):
        if run.get("head_sha") != sha or run.get("event") != "pull_request":
            continue
        succeeded = {
            j.get("name")
            for j in list_jobs(fetch, repo, run["id"])
            if j.get("conclusion") == "success"
        }
        if all(name in succeeded for name in required):
            return run
    return None


def decide(env, fetch, git):
    """(run, message) for the push that put HEAD_SHA on the pull request.

    run is the earlier run whose builds stand in for this push, or None when
    the builds must run.
    """
    head = env.get("HEAD_SHA", "")
    if not head:
        return None, "No head commit was given, so the builds run."
    main_refs = env.get("MAIN_REFS", "origin/main").split()
    chain = merge_chain(git, head, main_refs)
    if not chain:
        return None, "The head commit is not a clean merge of main, so the builds run."
    if env.get("MACOS_NATIVE") == "true":
        return None, (
            "This pull request changes what the macOS integration tests "
            "cover, so a merge of main is built in full."
        )
    required = list(SKIPPED_BUILD_JOBS)
    repo = env["GITHUB_REPOSITORY"]
    workflow = workflow_file(env)
    for sha in chain:
        # Checked before the API is asked: the list only grows for an older
        # head, so the first head it rules out rules out the rest.
        changed = main_changes(git, sha, main_refs)
        if changed is None:
            return None, (
                f"Could not list what main has changed since {sha[:9]}, so "
                "the builds run."
            )
        blocking = [path for path in changed if not shared_with_running_jobs(path)]
        if blocking:
            shown = ", ".join(blocking[:_PATHS_SHOWN])
            if len(blocking) > _PATHS_SHOWN:
                shown += f" and {len(blocking) - _PATHS_SHOWN} more"
            return None, (
                f"The head commit is a clean merge of main, but main has "
                f"changed {shown} since {sha[:9]} last met it. Only the "
                f"{', '.join(required)} jobs compile that, so the builds run."
            )
        run = passed_run(fetch, repo, workflow, sha, required)
        if run is not None:
            return run, (
                f"This push only merges main into {sha[:9]}, whose "
                f"{', '.join(required)} jobs already passed in "
                f"{run.get('html_url', 'an earlier run')}. Main has since "
                "changed only Dart sources, tests and docs, which the jobs "
                "still running here compile too, so those three are skipped "
                "to keep their runners free. Put [full-ci] in a commit "
                "message or the pull request title to run them."
            )
    return None, (
        "The head commit is a clean merge of main, but no earlier head it "
        f"leads back to passed {', '.join(required)}, so the builds run."
    )


def escape_data(text):
    """Escape a workflow command's message."""
    return text.replace("%", "%25").replace("\r", "%0D").replace("\n", "%0A")


def main(env=None, fetch=None, git=None):
    env = os.environ if env is None else env
    fetch = (lambda path: api_get(path, env)) if fetch is None else fetch
    git = run_git if git is None else git
    try:
        run, message = decide(env, fetch, git)
    except Exception as error:  # Any doubt runs the builds.
        run, message = None, f"Could not check for a merge-only push: {error}"
    if run is not None:
        print("::notice title=Builds skipped for a merge of main::" + escape_data(message))
    else:
        print(message)
    output = env.get("GITHUB_OUTPUT")
    if output:
        with open(output, "a", encoding="utf-8") as handle:
            if run is not None:
                handle.write(f"merge_only=true\nreused_run_id={run['id']}\n")
            else:
                handle.write("merge_only=false\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
