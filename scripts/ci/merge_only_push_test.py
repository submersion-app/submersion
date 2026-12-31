#!/usr/bin/env python3
"""Unit tests for merge_only_push.py."""

import contextlib
import importlib.util
import io
import os
import re
import runpy
import subprocess
import tempfile
import unittest
from unittest import mock

_HERE = os.path.dirname(os.path.abspath(__file__))
_ROOT = os.path.dirname(os.path.dirname(_HERE))
_SCRIPT = os.path.join(_HERE, "merge_only_push.py")
_spec = importlib.util.spec_from_file_location("merge_only_push", _SCRIPT)
mop = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(mop)

REPO = "o/r"
WORKFLOW = "ci.yaml"
MAIN = ["main"]


class Repo:
    """A throwaway repository: a `main` branch and a `feature` branch off it."""

    def __init__(self, root):
        self.path = os.path.join(root, "repo")
        os.mkdir(self.path)
        # An empty global config, so the developer's own (signing, hooks,
        # merge drivers) cannot change what these merges produce.
        config = os.path.join(root, "gitconfig")
        with open(config, "w", encoding="utf-8"):
            pass
        self._env = dict(
            os.environ,
            GIT_CONFIG_GLOBAL=config,
            GIT_CONFIG_NOSYSTEM="1",
            GIT_AUTHOR_NAME="Test",
            GIT_AUTHOR_EMAIL="test@example.com",
            GIT_COMMITTER_NAME="Test",
            GIT_COMMITTER_EMAIL="test@example.com",
        )
        self.run("init", "-q", "-b", "main")
        self.commit("base.txt", "base\n")
        self.run("checkout", "-q", "-b", "feature")
        self.commit("feature.txt", "feature\n")

    def run(self, *args, check=True):
        result = subprocess.run(
            ["git", *args],
            cwd=self.path,
            env=self._env,
            capture_output=True,
            text=True,
            check=False,
        )
        if check and result.returncode != 0:
            raise AssertionError(f"git {' '.join(args)}: {result.stderr}")
        return result

    def git(self, *args):
        """The script's view of this repository: never raises."""
        return self.run(*args, check=False)

    def head(self):
        return self.run("rev-parse", "HEAD").stdout.strip()

    def write(self, name, content):
        path = os.path.join(self.path, *name.split("/"))
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8") as handle:
            handle.write(content)

    def commit(self, name, content):
        self.write(name, content)
        self.run("add", name)
        self.run("commit", "-q", "-m", f"change {name}")
        return self.head()

    def advance_main(self, name, content):
        """Add a commit to main, then return to the feature branch."""
        self.run("checkout", "-q", "main")
        self.commit(name, content)
        self.run("checkout", "-q", "feature")

    def merge_main(self):
        self.run("merge", "-q", "--no-ff", "--no-edit", "main")
        return self.head()


class RepoTestCase(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.repo = Repo(tmp.name)


class MergeChainTest(RepoTestCase):
    def chain(self, head, main_refs=None, **kwargs):
        refs = MAIN if main_refs is None else main_refs
        return mop.merge_chain(self.repo.git, head, refs, **kwargs)

    def test_an_ordinary_commit_has_no_chain(self):
        self.assertEqual(self.chain(self.repo.head()), [])

    def test_a_clean_merge_of_main_leads_to_the_head_before_it(self):
        before = self.repo.head()
        self.repo.advance_main("main1.txt", "one\n")
        merged = self.repo.merge_main()
        self.assertEqual(self.chain(merged), [before])

    def test_stacked_merges_list_every_earlier_head_nearest_first(self):
        before = self.repo.head()
        self.repo.advance_main("main1.txt", "one\n")
        first = self.repo.merge_main()
        self.repo.advance_main("main2.txt", "two\n")
        second = self.repo.merge_main()
        self.assertEqual(self.chain(second), [first, before])

    def test_the_chain_stops_at_the_limit(self):
        self.repo.advance_main("main1.txt", "one\n")
        first = self.repo.merge_main()
        self.repo.advance_main("main2.txt", "two\n")
        second = self.repo.merge_main()
        self.assertEqual(self.chain(second, limit=1), [first])

    def test_a_commit_after_the_merge_ends_the_chain(self):
        self.repo.advance_main("main1.txt", "one\n")
        self.repo.merge_main()
        after = self.repo.commit("feature.txt", "feature, edited\n")
        self.assertEqual(self.chain(after), [])

    def test_a_resolved_conflict_is_not_a_clean_merge(self):
        self.repo.advance_main("feature.txt", "main's version\n")
        conflicted = self.repo.run(
            "merge", "--no-ff", "--no-edit", "main", check=False
        )
        self.assertNotEqual(conflicted.returncode, 0)
        self.repo.write("feature.txt", "resolved by hand\n")
        self.repo.run("add", "feature.txt")
        self.repo.run("commit", "-q", "--no-edit")
        self.assertEqual(self.chain(self.repo.head()), [])

    def test_a_merge_with_a_hand_edit_is_not_a_clean_merge(self):
        self.repo.advance_main("main1.txt", "one\n")
        self.repo.run("merge", "-q", "--no-ff", "--no-commit", "main")
        self.repo.write("feature.txt", "slipped in with the merge\n")
        self.repo.run("add", "feature.txt")
        self.repo.run("commit", "-q", "--no-edit")
        self.assertEqual(self.chain(self.repo.head()), [])

    def test_a_merge_of_another_branch_is_not_a_merge_of_main(self):
        self.repo.run("checkout", "-q", "-b", "other", "main")
        self.repo.commit("other.txt", "other\n")
        self.repo.run("checkout", "-q", "feature")
        self.repo.run("merge", "-q", "--no-ff", "--no-edit", "other")
        self.assertEqual(self.chain(self.repo.head()), [])

    def test_main_as_the_first_parent_counts_too(self):
        before = self.repo.head()
        self.repo.advance_main("main1.txt", "one\n")
        self.repo.run("checkout", "-q", "--detach", "main")
        self.repo.run("merge", "-q", "--no-ff", "--no-edit", "feature")
        self.assertEqual(self.chain(self.repo.head()), [before])

    def test_a_branch_with_nothing_of_its_own_has_no_chain(self):
        # Both parents are on main, so neither is the pull request's side.
        self.repo.run("checkout", "-q", "main")
        self.repo.run("merge", "-q", "--no-ff", "--no-edit", "feature")
        self.assertEqual(self.chain(self.repo.head()), [])

    def test_any_of_the_main_refs_can_place_a_parent_on_main(self):
        before = self.repo.head()
        self.repo.advance_main("main1.txt", "one\n")
        merged = self.repo.merge_main()
        self.assertEqual(self.chain(merged, ["no-such-ref", "main"]), [before])

    def test_an_unknown_main_ref_gives_no_chain(self):
        self.repo.advance_main("main1.txt", "one\n")
        merged = self.repo.merge_main()
        self.assertEqual(self.chain(merged, ["no-such-ref"]), [])

    def test_an_unknown_head_gives_no_chain(self):
        self.assertEqual(self.chain("0" * 40), [])


class SharedWithRunningJobsTest(unittest.TestCase):
    def test_dart_sources_tests_and_docs_are_shared(self):
        for path in (
            "lib/features/buddies/buddy.dart",
            "lib/l10n/arb/app_en.arb",
            "test/features/buddies/buddy_test.dart",
            "integration_test/app_test.dart",
            "docs/developer/testing.md",
            "README.md",
            "ios/README.md",
        ):
            self.assertTrue(mop.shared_with_running_jobs(path), path)

    def test_the_platforms_that_still_build_are_shared(self):
        for path in ("android/app/build.gradle", "linux/CMakeLists.txt", "web/index.html"):
            self.assertTrue(mop.shared_with_running_jobs(path), path)

    def test_native_inputs_are_not_shared(self):
        for path in (
            "ios/Podfile",
            "macos/Runner/AppDelegate.swift",
            "windows/runner/main.cpp",
            "pubspec.yaml",
            "pubspec.lock",
            "packages/submersion_transcoder/darwin/Classes/Transcoder.swift",
            "packages/submersion_vision/lib/vision.dart",
            "assets/species/pack.json",
            "shaders/water.frag",
            "scripts/ci/pull_image.py",
            "tool/build_catalogue.dart",
            ".github/workflows/ci.yaml",
            ".github/flutter-version.txt",
        ):
            self.assertFalse(mop.shared_with_running_jobs(path), path)

    def test_an_unfamiliar_path_is_not_shared(self):
        self.assertFalse(mop.shared_with_running_jobs("brand_new_folder/thing.txt"))
        self.assertFalse(mop.shared_with_running_jobs("library/not_lib.dart"))


class MainChangesTest(RepoTestCase):
    def changes(self, built, main_refs=None):
        refs = MAIN if main_refs is None else main_refs
        return mop.main_changes(self.repo.git, built, refs)

    def test_lists_what_main_changed_since_the_head_last_met_it(self):
        before = self.repo.head()
        self.repo.advance_main("lib/a.dart", "a\n")
        self.repo.advance_main("ios/Podfile", "pod\n")
        self.assertEqual(self.changes(before), ["ios/Podfile", "lib/a.dart"])

    def test_what_the_head_already_merged_is_not_listed(self):
        self.repo.advance_main("ios/Podfile", "pod\n")
        merged = self.repo.merge_main()
        self.repo.advance_main("lib/b.dart", "b\n")
        self.assertEqual(self.changes(merged), ["lib/b.dart"])

    def test_the_branch_own_changes_are_not_listed(self):
        self.repo.commit("macos/Runner/Info.plist", "plist\n")
        self.repo.advance_main("lib/a.dart", "a\n")
        self.assertEqual(self.changes(self.repo.head()), ["lib/a.dart"])

    def test_a_file_main_moved_lists_both_paths(self):
        before = self.repo.head()
        self.repo.run("checkout", "-q", "main")
        self.repo.run("mv", "base.txt", "moved.md")
        self.repo.run("commit", "-q", "-m", "move base")
        self.repo.run("checkout", "-q", "feature")
        self.assertEqual(self.changes(before), ["base.txt", "moved.md"])

    def test_a_path_with_unusual_characters_is_listed_as_it_is(self):
        before = self.repo.head()
        self.repo.advance_main("lib/caf\u00e9 notes.dart", "x\n")
        self.assertEqual(self.changes(before), ["lib/caf\u00e9 notes.dart"])

    def test_every_main_ref_adds_to_the_list(self):
        before = self.repo.head()
        self.repo.advance_main("lib/a.dart", "a\n")
        older = self.repo.run("rev-parse", "main").stdout.strip()
        self.repo.advance_main("ios/Podfile", "pod\n")
        self.assertEqual(self.changes(before, [older]), ["lib/a.dart"])
        self.assertEqual(self.changes(before, [older, "main"]), ["ios/Podfile", "lib/a.dart"])

    def test_an_unknown_main_ref_is_passed_over(self):
        before = self.repo.head()
        self.repo.advance_main("lib/a.dart", "a\n")
        self.assertEqual(self.changes(before, ["nowhere", "main"]), ["lib/a.dart"])

    def test_no_known_main_ref_is_none(self):
        self.assertIsNone(self.changes(self.repo.head(), ["nowhere"]))

    def test_main_unchanged_since_then_is_an_empty_list(self):
        self.assertEqual(self.changes(self.repo.head()), [])

    def test_a_failed_diff_is_none(self):
        def git(*args):
            if args[0] == "diff":
                return subprocess.CompletedProcess(args, 128, "", "bad object")
            return self.repo.git(*args)

        self.assertIsNone(mop.main_changes(git, self.repo.head(), MAIN))


def job(name, conclusion):
    return {"name": name, "conclusion": conclusion}


def passing_jobs(**overrides):
    names = list(mop.SKIPPED_BUILD_JOBS) + ["Build Linux"]
    return [job(name, overrides.get(name, "success")) for name in names]


def ci_run(run_id, sha, event="pull_request", path=".github/workflows/ci.yaml"):
    return {
        "id": run_id,
        "head_sha": sha,
        "event": event,
        "path": path,
        "html_url": f"https://github.com/{REPO}/actions/runs/{run_id}",
    }


class FakeApi:
    """Answers the two REST paths the script reads, and records them."""

    def __init__(self, runs=(), jobs=None, error=None):
        self._runs = list(runs)
        self._jobs = jobs or {}
        self._error = error
        self.paths = []

    def __call__(self, path):
        self.paths.append(path)
        if self._error:
            raise self._error
        listing = re.search(r"/runs\?head_sha=([0-9a-f]+)&", path)
        if listing:
            matching = [r for r in self._runs if r["head_sha"] == listing.group(1)]
            return {"workflow_runs": matching}
        run_id = int(re.search(r"/runs/(\d+)/jobs", path).group(1))
        jobs = self._jobs.get(run_id, [])
        return {"jobs": jobs, "total_count": len(jobs)}


class PassedRunTest(unittest.TestCase):
    SHA = "a" * 40

    def passed(self, api, required=mop.SKIPPED_BUILD_JOBS):
        return mop.passed_run(api, REPO, WORKFLOW, self.SHA, required)

    def test_a_run_whose_required_jobs_all_passed_is_returned(self):
        api = FakeApi([ci_run(1, self.SHA)], {1: passing_jobs()})
        self.assertEqual(self.passed(api)["id"], 1)

    def test_no_run_at_that_commit_is_none(self):
        self.assertIsNone(self.passed(FakeApi()))

    def test_a_cancelled_required_job_does_not_count(self):
        jobs = passing_jobs(**{"Build iOS": "cancelled"})
        api = FakeApi([ci_run(1, self.SHA)], {1: jobs})
        self.assertIsNone(self.passed(api))

    def test_a_skipped_required_job_does_not_count(self):
        # A run this script trimmed itself must not vouch for the next one.
        jobs = passing_jobs(**{"Build macOS": "skipped"})
        api = FakeApi([ci_run(1, self.SHA)], {1: jobs})
        self.assertIsNone(self.passed(api))

    def test_a_missing_required_job_does_not_count(self):
        api = FakeApi([ci_run(1, self.SHA)], {1: [job("Build iOS", "success")]})
        self.assertIsNone(self.passed(api))

    def test_a_later_run_at_the_same_commit_can_vouch(self):
        runs = [ci_run(1, self.SHA), ci_run(2, self.SHA)]
        jobs = {1: passing_jobs(**{"Build iOS": "failure"}), 2: passing_jobs()}
        self.assertEqual(self.passed(FakeApi(runs, jobs))["id"], 2)

    def test_a_run_of_another_event_is_ignored(self):
        api = FakeApi([ci_run(1, self.SHA, event="push")], {1: passing_jobs()})
        self.assertIsNone(self.passed(api))

    def test_a_run_reported_for_another_commit_is_ignored(self):
        # The filter is the server's; a run it returns anyway is checked here.
        def fetch(path):
            if "head_sha=" in path:
                return {"workflow_runs": [ci_run(1, "b" * 40)]}
            return {"jobs": passing_jobs(), "total_count": len(passing_jobs())}

        self.assertIsNone(
            mop.passed_run(fetch, REPO, WORKFLOW, self.SHA, mop.SKIPPED_BUILD_JOBS)
        )

    def test_the_run_list_is_asked_for_this_workflow_and_commit(self):
        api = FakeApi()
        self.passed(api)
        self.assertEqual(len(api.paths), 1)
        self.assertIn(f"/repos/{REPO}/actions/workflows/{WORKFLOW}/runs", api.paths[0])
        self.assertIn(f"head_sha={self.SHA}", api.paths[0])


class RunGitTest(unittest.TestCase):
    def test_returns_the_result_without_raising(self):
        self.assertEqual(mop.run_git("--version").returncode, 0)
        failed = mop.run_git("no-such-git-command")
        self.assertNotEqual(failed.returncode, 0)


class ApiGetTest(unittest.TestCase):
    """api_get builds the request; urlopen is stubbed, nothing leaves the host."""

    def call(self, env):
        seen = {}

        def fake_urlopen(request, timeout):
            seen["request"] = request
            seen["timeout"] = timeout
            return io.BytesIO(b'{"ok": true}')

        with mock.patch.object(mop.urllib.request, "urlopen", fake_urlopen):
            body = mop.api_get("/repos/o/r/actions/runs/1/jobs", env)
        return body, seen["request"], seen["timeout"]

    def test_sends_the_token_and_decodes_the_body(self):
        body, request, timeout = self.call({"GH_TOKEN": "t0k"})
        self.assertEqual(body, {"ok": True})
        self.assertEqual(
            request.full_url, "https://api.github.com/repos/o/r/actions/runs/1/jobs"
        )
        self.assertEqual(request.get_header("Authorization"), "Bearer t0k")
        self.assertEqual(request.get_header("Accept"), "application/vnd.github+json")
        self.assertGreater(timeout, 0)

    def test_falls_back_to_github_token_and_honors_the_api_url(self):
        env = {"GITHUB_TOKEN": "gh", "GITHUB_API_URL": "https://ghe.example/api/v3"}
        _, request, _ = self.call(env)
        self.assertEqual(
            request.full_url, "https://ghe.example/api/v3/repos/o/r/actions/runs/1/jobs"
        )
        self.assertEqual(request.get_header("Authorization"), "Bearer gh")

    def test_sends_no_authorization_without_a_token(self):
        _, request, _ = self.call({})
        self.assertIsNone(request.get_header("Authorization"))


class ListJobsTest(unittest.TestCase):
    def test_reads_every_page(self):
        pages = {
            1: [job(f"job {n}", "success") for n in range(100)],
            2: [job("last", "success")],
        }
        seen = []

        def fetch(path):
            seen.append(path)
            page = int(re.search(r"&page=(\d+)", path).group(1))
            return {"jobs": pages[page], "total_count": 101}

        self.assertEqual(len(mop.list_jobs(fetch, REPO, 7)), 101)
        self.assertEqual(len(seen), 2)
        self.assertIn("filter=latest", seen[0])


class WorkflowFileTest(unittest.TestCase):
    def test_reads_the_file_name_from_the_workflow_ref(self):
        ref = "o/r/.github/workflows/checks.yml@refs/pull/9/merge"
        self.assertEqual(mop.workflow_file({"GITHUB_WORKFLOW_REF": ref}), "checks.yml")

    def test_defaults_to_the_ci_workflow(self):
        self.assertEqual(mop.workflow_file({}), "ci.yaml")


class MainTest(RepoTestCase):
    def setUp(self):
        super().setUp()
        self.before = self.repo.head()
        self.repo.advance_main("lib/main1.dart", "one\n")
        self.merged = self.repo.merge_main()
        handle, self.output = tempfile.mkstemp(dir=os.path.dirname(self.repo.path))
        os.close(handle)

    def env(self, **overrides):
        env = {
            "GITHUB_REPOSITORY": REPO,
            "GITHUB_WORKFLOW_REF": f"{REPO}/.github/workflows/ci.yaml@refs/pull/9/merge",
            "GITHUB_OUTPUT": self.output,
            "HEAD_SHA": self.merged,
            "MAIN_REFS": "main",
        }
        env.update(overrides)
        return env

    def run_main(self, api, **overrides):
        stdout = io.StringIO()
        with contextlib.redirect_stdout(stdout):
            code = mop.main(self.env(**overrides), api, self.repo.git)
        self.assertEqual(code, 0)
        with open(self.output, encoding="utf-8") as handle:
            return handle.read(), stdout.getvalue()

    def test_a_merge_of_main_onto_a_built_head_is_merge_only(self):
        api = FakeApi([ci_run(1, self.before)], {1: passing_jobs()})
        output, log = self.run_main(api)
        self.assertEqual(output, "merge_only=true\nreused_run_id=1\n")
        self.assertIn("::notice title=", log)
        self.assertIn(self.before[:9], log)
        self.assertIn("/actions/runs/1", log)
        self.assertIn("[full-ci]", log)

    def test_a_head_that_was_never_built_is_not_merge_only(self):
        output, log = self.run_main(FakeApi())
        self.assertEqual(output, "merge_only=false\n")
        self.assertNotIn("::notice", log)

    def test_a_head_whose_builds_were_cancelled_is_not_merge_only(self):
        jobs = passing_jobs(**{"Build iOS": "cancelled", "Build macOS": "cancelled"})
        api = FakeApi([ci_run(1, self.before)], {1: jobs})
        output, _ = self.run_main(api)
        self.assertEqual(output, "merge_only=false\n")

    def test_a_trimmed_run_in_between_is_passed_over_for_the_built_one(self):
        self.repo.advance_main("lib/main2.dart", "two\n")
        second = self.repo.merge_main()
        trimmed = passing_jobs(**{name: "skipped" for name in mop.SKIPPED_BUILD_JOBS})
        api = FakeApi(
            [ci_run(1, self.before), ci_run(2, self.merged)],
            {1: passing_jobs(), 2: trimmed},
        )
        output, log = self.run_main(api, HEAD_SHA=second)
        self.assertEqual(output, "merge_only=true\nreused_run_id=1\n")
        self.assertIn("/actions/runs/1", log)

    def test_main_changing_a_native_input_runs_the_builds(self):
        self.repo.advance_main("ios/Podfile", "pod\n")
        second = self.repo.merge_main()
        api = FakeApi(
            [ci_run(1, self.before), ci_run(2, self.merged)],
            {1: passing_jobs(), 2: passing_jobs()},
        )
        output, log = self.run_main(api, HEAD_SHA=second)
        self.assertEqual(output, "merge_only=false\n")
        self.assertIn("ios/Podfile", log)
        self.assertNotIn("::notice", log)
        self.assertEqual(api.paths, [])

    def test_main_changing_the_dependency_lock_runs_the_builds(self):
        self.repo.advance_main("pubspec.lock", "packages:\n")
        second = self.repo.merge_main()
        api = FakeApi([ci_run(2, self.merged)], {2: passing_jobs()})
        output, log = self.run_main(api, HEAD_SHA=second)
        self.assertEqual(output, "merge_only=false\n")
        self.assertIn("pubspec.lock", log)

    def test_an_unfamiliar_path_on_main_runs_the_builds(self):
        self.repo.advance_main("brand_new_folder/thing.txt", "x\n")
        second = self.repo.merge_main()
        api = FakeApi([ci_run(2, self.merged)], {2: passing_jobs()})
        output, _ = self.run_main(api, HEAD_SHA=second)
        self.assertEqual(output, "merge_only=false\n")

    def test_main_changes_shared_with_the_running_jobs_are_merge_only(self):
        for name in ("lib/a.dart", "test/a_test.dart", "docs/a.md", "android/a.gradle"):
            self.repo.advance_main(name, "x\n")
        second = self.repo.merge_main()
        api = FakeApi([ci_run(2, self.merged)], {2: passing_jobs()})
        output, log = self.run_main(api, HEAD_SHA=second)
        self.assertEqual(output, "merge_only=true\nreused_run_id=2\n")
        self.assertIn("/actions/runs/2", log)

    def test_a_native_change_merged_since_the_built_head_still_counts(self):
        # before was built; the merge that brought ios/Podfile never finished
        # its builds; a later merge brings only Dart. The last native build
        # predates the Podfile change, so this push is built.
        self.repo.advance_main("ios/Podfile", "pod\n")
        unbuilt = self.repo.merge_main()
        self.repo.advance_main("lib/later.dart", "x\n")
        latest = self.repo.merge_main()
        cancelled = passing_jobs(**{name: "cancelled" for name in mop.SKIPPED_BUILD_JOBS})
        api = FakeApi(
            [ci_run(1, self.before), ci_run(2, self.merged), ci_run(3, unbuilt)],
            {1: passing_jobs(), 2: passing_jobs(), 3: cancelled},
        )
        output, log = self.run_main(api, HEAD_SHA=latest)
        self.assertEqual(output, "merge_only=false\n")
        self.assertIn("ios/Podfile", log)

    def test_many_blocking_paths_are_summarised(self):
        for name in ("ios/a", "ios/b", "macos/c", "windows/d", "pubspec.yaml"):
            self.repo.advance_main(name, "x\n")
        second = self.repo.merge_main()
        output, log = self.run_main(FakeApi(), HEAD_SHA=second)
        self.assertEqual(output, "merge_only=false\n")
        self.assertIn("ios/a", log)
        self.assertIn("and 2 more", log)
        self.assertNotIn("windows/d", log)

    def test_no_known_main_to_compare_with_runs_the_builds(self):
        def git(*args):
            if args[0] == "diff":
                return subprocess.CompletedProcess(args, 128, "", "bad object")
            return self.repo.git(*args)

        api = FakeApi([ci_run(1, self.before)], {1: passing_jobs()})
        stdout = io.StringIO()
        with contextlib.redirect_stdout(stdout):
            mop.main(self.env(), api, git)
        with open(self.output, encoding="utf-8") as handle:
            self.assertEqual(handle.read(), "merge_only=false\n")
        self.assertEqual(api.paths, [])

    def test_an_ordinary_push_asks_the_api_nothing(self):
        api = FakeApi([ci_run(1, self.before)], {1: passing_jobs()})
        output, _ = self.run_main(api, HEAD_SHA=self.before)
        self.assertEqual(output, "merge_only=false\n")
        self.assertEqual(api.paths, [])

    def test_a_pull_request_the_macos_integration_tests_cover_is_always_built(self):
        api = FakeApi([ci_run(1, self.before)], {1: passing_jobs()})
        output, log = self.run_main(api, MACOS_NATIVE="true")
        self.assertEqual(output, "merge_only=false\n")
        self.assertIn("macOS integration tests", log)
        self.assertEqual(api.paths, [])
        with open(self.output, "w", encoding="utf-8"):
            pass
        output, _ = self.run_main(api, MACOS_NATIVE="false")
        self.assertEqual(output, "merge_only=true\nreused_run_id=1\n")

    def test_an_api_error_runs_the_builds(self):
        output, log = self.run_main(FakeApi(error=OSError("rate limited")))
        self.assertEqual(output, "merge_only=false\n")
        self.assertIn("rate limited", log)

    def test_no_head_commit_runs_the_builds(self):
        api = FakeApi()
        output, _ = self.run_main(api, HEAD_SHA="")
        self.assertEqual(output, "merge_only=false\n")
        self.assertEqual(api.paths, [])

    def test_no_output_file_is_not_an_error(self):
        stdout = io.StringIO()
        with contextlib.redirect_stdout(stdout):
            code = mop.main(self.env(GITHUB_OUTPUT=""), FakeApi(), self.repo.git)
        self.assertEqual(code, 0)


class EntryPointTest(unittest.TestCase):
    def test_running_the_file_reads_the_process_environment_and_exits_zero(self):
        with tempfile.TemporaryDirectory() as tmp:
            output = os.path.join(tmp, "output")
            # patch.dict puts the environment back, HEAD_SHA included. With no
            # head commit the script answers before it touches git or the API.
            env = {"HEAD_SHA": "", "GITHUB_OUTPUT": output}
            stdout = io.StringIO()
            with mock.patch.dict(os.environ, env), contextlib.redirect_stdout(stdout):
                with self.assertRaises(SystemExit) as exited:
                    runpy.run_path(_SCRIPT, run_name="__main__")
            self.assertEqual(exited.exception.code, 0)
            with open(output, encoding="utf-8") as handle:
                self.assertEqual(handle.read(), "merge_only=false\n")


class WorkflowWiringTest(unittest.TestCase):
    """The jobs the script vouches for are the jobs ci.yaml lets it skip."""

    CONDITION = "needs.changes.outputs.merge_only != 'true'"

    def job_blocks(self):
        path = os.path.join(_ROOT, ".github", "workflows", "ci.yaml")
        with open(path, encoding="utf-8") as handle:
            text = handle.read()
        jobs = text.split("\njobs:\n", 1)[1]
        starts = list(re.finditer(r"^  ([A-Za-z0-9_-]+):[ \t]*$", jobs, re.MULTILINE))
        blocks = {}
        for index, match in enumerate(starts):
            end = starts[index + 1].start() if index + 1 < len(starts) else len(jobs)
            blocks[match.group(1)] = jobs[match.start() : end]
        return blocks

    def test_exactly_the_vouched_jobs_are_skipped_on_a_merge_only_push(self):
        skippable = set()
        for block in self.job_blocks().values():
            if self.CONDITION in block:
                skippable.add(re.search(r"^    name: (.+)$", block, re.MULTILINE).group(1))
        self.assertEqual(skippable, set(mop.SKIPPED_BUILD_JOBS))

    def test_each_skippable_job_needs_the_changes_job(self):
        # Without it the output reads as empty and the job never skips.
        for job_id, block in self.job_blocks().items():
            if self.CONDITION not in block:
                continue
            needs = re.search(r"^    needs: \[([^\]]*)\]", block, re.MULTILINE)
            self.assertIsNotNone(needs, job_id)
            self.assertIn("changes", [n.strip() for n in needs.group(1).split(",")], job_id)

    def test_the_changes_job_publishes_the_output(self):
        changes = self.job_blocks()["changes"]
        self.assertIn("merge_only: ${{ steps.merge-only.outputs.merge_only }}", changes)
        self.assertIn("scripts/ci/merge_only_push.py", changes)

    def test_the_reused_run_reaches_the_artifact_links_workflow(self):
        # The changes job uploads the run id under this name; the links
        # workflow downloads it by the same name and reads the same file.
        changes = self.job_blocks()["changes"]
        self.assertIn("steps.merge-only.outputs.reused_run_id", changes)
        self.assertIn("name: reused-builds-run\n", changes)
        self.assertIn("path: reused-builds-run.txt\n", changes)
        path = os.path.join(_ROOT, ".github", "workflows", "artifact-links.yml")
        with open(path, encoding="utf-8") as handle:
            links = handle.read()
        self.assertIn("name: reused-builds-run\n", links)
        self.assertIn("reused-builds-run.txt", links)


if __name__ == "__main__":
    unittest.main()
