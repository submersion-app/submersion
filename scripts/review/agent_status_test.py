#!/usr/bin/env python3
"""Unit tests for agent_status.py."""

import contextlib
import importlib.util
import io
import json
import os
import tempfile
import time
import unittest
from unittest import mock

_HERE = os.path.dirname(os.path.abspath(__file__))
_spec = importlib.util.spec_from_file_location(
    "agent_status", os.path.join(_HERE, "agent_status.py")
)
status = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(status)


def assistant(tools=(), stop="tool_use", ts="2026-12-22T10:00:00.000Z"):
    content = [{"type": "tool_use", "name": n, "input": i} for n, i in tools]
    return {"type": "assistant", "timestamp": ts, "message": {"content": content, "stop_reason": stop}}


def user(ts="2026-12-22T10:00:01.000Z", content="ok"):
    return {"type": "user", "timestamp": ts, "message": {"content": content}}


TOOL_RESULT = [{"type": "tool_result", "tool_use_id": "other", "content": "ok"}]
PATCH = "diff --git a/x b/x\n@@ -1 +1 @@\n+y"


def agent(id_, parent=None, state="done", description=None, calls=()):
    return {
        "id": id_,
        "parent": parent,
        "description": description,
        "model": "m",
        "depth": 1,
        "state": state,
        "duration": "0:01",
        "start": float(len(id_)),
        "calls": list(calls),
    }


class ParseLogTest(unittest.TestCase):
    def _log(self, entries, extra=""):
        handle = tempfile.NamedTemporaryFile("w", suffix=".jsonl", delete=False, encoding="utf-8")
        with handle:
            for e in entries:
                handle.write(json.dumps(e) + "\n")
            handle.write(extra)
        self.addCleanup(os.unlink, handle.name)
        return handle.name

    def test_collects_calls_and_sees_the_end(self):
        path = self._log(
            [
                assistant([("Bash", {"command": "gh pr diff 12"})]),
                user(),
                assistant(stop="end_turn", ts="2026-12-22T10:05:00.000Z"),
            ],
            extra="not json\n",
        )
        calls, done, first = status.parse_log(path)
        self.assertEqual(calls, ["NO ANSWER: Bash gh pr diff 12"])
        self.assertTrue(done)
        self.assertAlmostEqual(first, status.parse_timestamp("2026-12-22T10:00:00.000Z"))

    def test_hand_back_finishes(self):
        path = self._log([assistant([("SubagentHandback", {})])])
        self.assertTrue(status.parse_log(path)[1])

    def test_failed_hand_back_does_not_finish(self):
        entries = [
            {"type": "assistant", "message": {"content": [{"type": "tool_use", "id": "t1", "name": "SubagentHandback", "input": {}}], "stop_reason": "tool_use"}},
            {"type": "user", "message": {"content": [{"type": "tool_result", "tool_use_id": "t1", "is_error": True, "content": "not active"}]}},
        ]
        self.assertFalse(status.parse_log(self._log(entries))[1])

    def test_a_refused_hand_back_does_not_finish(self):
        entries = [
            {"type": "assistant", "message": {"content": [{"type": "tool_use", "id": "t1", "name": "SubagentHandback", "input": {}}], "stop_reason": "tool_use"}},
            {"type": "user", "message": {"content": [{"type": "tool_result", "tool_use_id": "t1", "content": [{"type": "text", "text": '{"success":false,"message":"Nothing was sent"}'}]}]}},
        ]
        self.assertFalse(status.parse_log(self._log(entries))[1])

    def test_hand_back_stays_finished_after_its_tool_result(self):
        path = self._log([assistant([("SubagentHandback", {})]), user(content=TOOL_RESULT)])
        self.assertTrue(status.parse_log(path)[1])

    def test_a_follow_up_after_the_hand_back_reopens(self):
        for content in ("Look once more.", [{"type": "text", "text": "Look once more."}]):
            with self.subTest(content=content):
                entries = [assistant([("SubagentHandback", {})]), user(content=TOOL_RESULT), user(content=content)]
                self.assertFalse(status.parse_log(self._log(entries))[1])
                entries.append(assistant([("SubagentHandback", {})]))
                self.assertTrue(status.parse_log(self._log(entries))[1])

    def test_long_commands_are_kept_whole(self):
        command = "cd " + "x" * 200 + " && git diff a...b"
        calls = status.parse_log(self._bash(command, PATCH))[0]
        self.assertEqual(calls, ["Bash " + command])
        self.assertTrue(status.fetched_diff(calls[0]))

    def test_a_diff_without_an_answer_is_no_evidence(self):
        for entry in (
            assistant([("Bash", {"command": "git diff a...b"})]),
            {"type": "assistant", "message": {"content": [{"type": "tool_use", "id": "t1", "name": "Bash", "input": {"command": "git diff a...b"}}]}},
        ):
            calls = status.parse_log(self._log([entry]))[0]
            self.assertEqual(calls, ["NO ANSWER: Bash git diff a...b"])
            self.assertFalse(status.fetched_diff(calls[0]))

    def test_a_diff_that_printed_no_patch_is_no_evidence(self):
        for command, output, mark in (
            ("git diff a...b", "", "NO PATCH: "),
            ("gh pr diff 12 | head -50", "error connecting to api.github.com", "FAILED: "),
            ("gh pr diff 12 | head -50", "some new message", "NO PATCH: "),
            ("git diff a...b ; echo done > log.txt", "", "NO PATCH: "),
            ("git diff a...b; echo done > log.txt", "", "NO PATCH: "),
            ("git diff a...b || echo done > log.txt", "", "NO PATCH: "),
            ("git diff a...b | tee x.diff", "", "NO PATCH: "),
            ("gh pr diff 12 | awk 'NR>2000'", "", "NO PATCH: "),
            ("gh pr diff 12 > x.diff 2>/dev/null; wc -l x.diff", "0 x.diff", "NO PATCH: "),
            ("gh pr diff 12 > x.diff 2>/dev/null", "", "NO PATCH: "),
            ("gh pr diff 12 > x.diff 2>&1", "", "NO PATCH: "),
            (
                "gh pr diff 12 > x.diff 2>/dev/null; wc -l x.diff lib/a.dart",
                "  0 x.diff\n500 lib/a.dart\n500 total",
                "NO PATCH: ",
            ),
            ("gh pr diff 12 > x.diff 2>&1; wc -l x.diff", "1 x.diff", "NO PATCH: "),
            ("gh pr diff 12 > x.diff; wc -l x.diff", "0 x.diff", "NO PATCH: "),
            (
                "git diff bad...b; cat big.json",
                "<persisted-output>\nOutput too large (60KB).\n\nPreview:\nfatal: bad revision 'bad...b'\n{",
                "FAILED: ",
            ),
            ("git diff a...b > /dev/null", "", "NO PATCH: "),
            ("gh api repos/o/n/pulls/5/files --jq '.[] | .patch'", "", "NO PATCH: "),
        ):
            with self.subTest(command=command, output=output):
                calls = status.parse_log(self._bash(command, output))[0]
                self.assertEqual(calls, [mark + "Bash " + command])
                self.assertFalse(status.fetched_diff(calls[0]))

    def test_patches_are_seen_in_every_form(self):
        for output in (
            PATCH,
            "     1\tdiff --git a/x b/x",
            "@@ -3,4 +3,5 @@ void main() {",
            "diff --cc lib/a.dart\n@@@ -1,2 -1,2 +1,3 @@@",
            '[{"patch": "@@ -1 +1 @@"}]',
            "<persisted-output>\nOutput too large (60.7KB). Full output saved to: x\n\nPreview:\n a.dart | 9 +",
            "<persisted-output>\nOutput too large (60KB).\n\nPreview:\nError handling is new.\ngit is used",
        ):
            with self.subTest(output=output):
                calls = status.parse_log(self._bash("git diff a...b", output))[0]
                self.assertTrue(status.fetched_diff(calls[0]))

    def test_names_filtered_for_patch_are_no_diff(self):
        command = "gh api repos/o/n/pulls/5/files --jq '.[].filename' | grep patch > names.txt"
        calls = status.parse_log(self._bash(command, ""))[0]
        self.assertFalse(status.fetched_diff(calls[0]))

    def _bash(self, command, output, error=False):
        return self._log(
            [
                {"type": "assistant", "message": {"content": [{"type": "tool_use", "id": "t1", "name": "Bash", "input": {"command": command}}], "stop_reason": "tool_use"}},
                {"type": "user", "message": {"content": [{"type": "tool_result", "tool_use_id": "t1", "is_error": error, "content": output}]}},
            ]
        )

    def test_lines_of_a_command_stay_apart(self):
        for second in ("git diff --stat a...b", "git show abc123:lib/x.dart"):
            with self.subTest(second=second):
                path = self._bash("git diff a...b\n" + second, "diff --git a/x b/x")
                calls = status.parse_log(path)[0]
                self.assertEqual(calls, ["Bash git diff a...b ; " + second])
                self.assertTrue(status.fetched_diff(calls[0]))

    def test_a_continued_line_is_one_command(self):
        calls = status.parse_log(self._bash("git diff \\\n  --stat a...b", " x | 1 +"))[0]
        self.assertEqual(calls, ["Bash git diff --stat a...b"])
        self.assertFalse(status.fetched_diff(calls[0]))

    def test_a_failed_diff_is_no_evidence(self):
        cases = (
            ("gh pr diff 12", "Exit code 1", True),
            ("gh pr diff 12 | head -50", "could not find pull request diff: HTTP 406: too large", False),
            ("git diff a...b || true", "fatal: ambiguous argument 'a...b'", False),
            ("gh pr diff 12", [{"type": "text", "text": "gh: Not Found (HTTP 404)"}], False),
        )
        for command, output, error in cases:
            with self.subTest(command=command, output=output):
                calls = status.parse_log(self._bash(command, output, error))[0]
                self.assertEqual(calls, ["FAILED: Bash " + command])
                self.assertFalse(status.fetched_diff(calls[0]))

    def test_a_patch_in_the_output_is_evidence_whatever_the_exit_code(self):
        output = "Exit code 1\ndiff --git a/x b/x\n@@ -1 +1 @@\n+error: HTTP 500"
        calls = status.parse_log(self._bash("git diff a...b; grep -q nothing x", output, True))[0]
        self.assertTrue(status.fetched_diff(calls[0]))

    def test_a_diff_written_to_a_file_is_evidence(self):
        cases = (
            ("gh pr diff 12 > x.diff", "", False),
            ("gh pr diff 12 > x.diff; wc -l x.diff", "40 x.diff", False),
            ("git diff a...b | Out-File -FilePath x.diff", "", False),
            ("git diff a...b | Set-Content x.diff", "", False),
            ('gh pr diff 12 > "my file.diff"', "", False),
            ("git diff a...b > x.diff 2>&1; wc -l x.diff", "1510 x.diff", False),
            ("git diff a...b > /t/x.diff 2>&1; wc -l /t/x.diff lib/a", "1510 /t/x.diff\n3 lib/a\n1513 total", False),
            ("F=/t/x.diff; git diff a...b > $F 2>&1; wc -l $F", "1510 /t/x.diff", False),
            ("gh pr diff 12 > x.diff; echo $?", "0", False),
            ("gh pr diff 12 > x.diff; grep -c TODO x.diff", "2", False),
            ("git diff a...b > x.diff 2>&1 && wc -l < x.diff", "1510", False),
            ("git diff --output=x.diff a...b", "", False),
            ("git diff a...b | tee x.diff | wc -l", "40", False),
            ("gh pr diff 12 > x.diff; head x.diff; grep -n TODO x.diff", "Exit code 1\n" + PATCH, True),
        )
        for command, output, error in cases:
            with self.subTest(command=command):
                calls = status.parse_log(self._bash(command, output, error))[0]
                self.assertTrue(status.fetched_diff(calls[0]))

    def test_a_failed_diff_into_a_file_is_no_evidence(self):
        for command, output in (
            ("gh pr diff 12 > x.diff", "Exit code 1\ncould not find pull request diff: HTTP 406: x"),
            ("gh pr diff 12 2>/dev/null", "Exit code 1"),
            ("gh pr diff 12 > x.diff", "Exit code 127"),
            ("gh pr diff 12 > x.diff; grep -n TODO x.diff", "Exit code 1"),
            ("gh api repos/o/n/pulls/5/files", '{"message":"Not Found"}gh: Not Found (HTTP 404)'),
        ):
            with self.subTest(command=command):
                calls = status.parse_log(self._bash(command, output, True))[0]
                self.assertFalse(status.fetched_diff(calls[0]))

    def test_an_error_behind_a_diff_sent_to_a_file(self):
        for output in ("bash: gh: command not found", "error connecting to api.github.com", "gh: Forbidden (HTTP 403)"):
            with self.subTest(output=output):
                calls = status.parse_log(self._bash("gh pr diff 12 > x.diff; wc -l x.diff", output + "\n0 x.diff"))[0]
                self.assertFalse(status.fetched_diff(calls[0]))

    def test_error_texts_inside_a_patch_are_no_error(self):
        for command, output in (
            ("gh api repos/o/n/pulls/5/files", '[{"filename":"a","patch":"@@ -1 +1 @@\\n+// (HTTP 404)"}]'),
            ("git diff a...b | cat -n", "     1\t@@ -1 +1 @@\n     2\t+// answers with HTTP 404"),
        ):
            with self.subTest(command=command):
                calls = status.parse_log(self._bash(command, output))[0]
                self.assertTrue(status.fetched_diff(calls[0]))

    def test_a_pipe_or_quote_over_two_lines_is_one_command(self):
        url = "gh api repos/o/n/pulls/5/files "
        for command, read in (
            (url + "|\n  jq -r '.[].filename'", False),
            (url + "--jq '.[] |\n  {filename, patch}'", True),
            (url + "--jq '.[]\n  | .filename'", False),
            # An apostrophe in a comment opens no quote.
            ("# don't stop\ngit diff a...b\ngit diff --stat a...b", True),
        ):
            with self.subTest(command=command):
                calls = status.parse_log(self._bash(command, PATCH))[0]
                self.assertEqual(status.fetched_diff(calls[0]), read)

    def test_odd_lines_are_skipped(self):
        path = self._log(
            [[], {"type": "assistant", "message": "text"}, assistant([("Bash", "not a dict")])]
        )
        self.assertEqual(status.parse_log(path)[0], ["Bash "])

    def test_a_new_user_turn_reopens(self):
        path = self._log([assistant(stop="end_turn"), user()])
        self.assertFalse(status.parse_log(path)[1])

    def test_detail_falls_back_through_the_input_fields(self):
        path = self._log([assistant([("Skill", {"skill": "code-review"}), ("Read", {"file_path": "a b\nc"})])])
        self.assertEqual(status.parse_log(path)[0], ["Skill code-review", "Read a b c"])


class HelpersTest(unittest.TestCase):
    def test_a_separator_in_quotes_does_not_split(self):
        self.assertEqual(
            status.split_commands("a --jq '.x; .y' ;b \"c && d\"|| e"), ["a --jq '.x; .y' ", 'b "c && d"', " e"]
        )
        self.assertEqual(status.split_commands("don't; git diff a"), ["don't", " git diff a"])

    def test_a_long_description_keeps_its_run_id(self):
        runs = ["PR review github-issue-1800-fix-import-of-everything 1015%02d-abc123" % n for n in (1, 2)]
        short = [status.shorten(r) for r in runs]
        self.assertEqual([len(x) for x in short], [48, 48])
        self.assertTrue(short[0].endswith("101501-abc123"))
        self.assertNotEqual(*short)
        self.assertEqual(status.shorten("PR review 12"), "PR review 12")

    def test_duration(self):
        self.assertEqual(status.fmt_duration(125.9), "2:05")

    def test_bad_timestamp(self):
        self.assertIsNone(status.parse_timestamp("yesterday"))
        self.assertIsNone(status.parse_timestamp(None))

    def test_state_of(self):
        self.assertEqual(status.state_of(True, False, 999), "done")
        self.assertEqual(status.state_of(False, True, 999), "done")
        self.assertEqual(status.state_of(False, False, 30), "working")
        self.assertEqual(status.state_of(False, False, 300), "silent for 5:00")

    def test_mark_waiting_walks_up_the_tree(self):
        agents = [
            agent("a", state="silent for 9:00"),
            agent("bb", parent="a", state="silent for 3:00"),
            agent("ccc", parent="bb", state="working"),
            agent("dddd", state="silent for 9:00"),
        ]
        status.mark_waiting(agents)
        self.assertEqual(
            [a["state"] for a in agents],
            ["waiting on sub-agent", "waiting on sub-agent", "working", "silent for 9:00"],
        )

    def test_an_agent_that_ended_its_turn_to_wait_is_not_done(self):
        agents = [agent("a", state="done"), agent("bb", parent="a", state="working"), agent("ccc", parent="bb")]
        status.mark_waiting(agents)
        self.assertEqual([a["state"] for a in agents], ["waiting on sub-agent", "working", "done"])


class TreeTest(unittest.TestCase):
    def setUp(self):
        self.agents = [
            agent("r", description="PR review 12"),
            agent("w1", parent="r", calls=["Skill code-review"]),
            agent("cr1", parent="w1", calls=["Bash git log"]),
            agent("w2x", parent="r", calls=["Skill code-review"]),
            agent("cr2x", parent="w2x", calls=["Bash gh pr diff 12"], state="working"),
        ]

    def test_tree_includes_every_descendant(self):
        out = status.tree(self.agents, "PR review 12")
        self.assertEqual([a["id"] for a in out["agents"]], ["r", "w1", "w2x", "cr2x", "cr1"])
        self.assertTrue(out["diff_read"])
        self.assertFalse(out["all_done"])
        self.assertNotIn("start", out["agents"][0])

    def test_newest_child_only_looks_at_the_last_run(self):
        out = status.newest_child(self.agents, "PR review 12")
        self.assertEqual([a["id"] for a in out["agents"]], ["w2x", "cr2x"])
        self.assertTrue(out["diff_read"])

    def test_newest_child_skips_excluded_descriptions(self):
        self.agents.append(agent("chk", parent="r", description="Risk checklist 12"))
        out = status.newest_child(self.agents, "PR review 12", exclude=["Risk checklist"])
        self.assertEqual(out["agents"][0]["id"], "w2x")

    def test_diff_fetched_through_the_api(self):
        self.agents[4]["calls"] = ['Bash gh api -H "Accept: application/vnd.github.diff" repos/o/n/pulls/12']
        self.assertTrue(status.newest_child(self.agents, "PR review 12")["diff_read"])

    def test_summaries_and_single_files_are_not_a_diff(self):
        for call in ("Bash git diff --stat a...b", "Bash git show abc123:lib/a.dart", "Bash git diff --name-only a b",
            "Bash gh pr diff 5 --name-only",
            "Bash gh api repos/o/n/pulls/5/files --jq '.[].filename'",
            "Bash gh api 'repos/o/n/pulls/5/files?per_page=100&page=1' --jq '.[] | .filename'",
            "Bash gh api repos/o/n/pulls/5/files | jq -r '.[].filename'",
            "Bash gh api repos/o/n/pulls/5/files --jq '.[].filename' | grep patch",
            "Bash git diff --no-patch a...b",
            "Bash git show --no-patch abc123",
            "Bash git show -s abc123",
            "Bash git diff --quiet a...b",
            "Bash git diff --raw a...b",
            "Bash git diff --check a...b",
            "Bash git log --oneline a..b",
            "Bash git log --stat a..b",
            "Bash git show-ref",
            "Bash git diff-index HEAD",
            "Bash git diff-tree -r a b",
            "Bash gh pr -R o/n diff 5 --name-only",
        ):
            with self.subTest(call=call):
                self.agents[4]["calls"] = [call]
                self.assertFalse(status.newest_child(self.agents, "PR review 12")["diff_read"])
        for call in (
            "Bash git show abc123",
            "Bash git -C C:/work/repo diff upstream/main...abc",
            "Bash git --no-pager diff a...b -- C:/work/repo/lib",
            "Bash cd C:/work/repo && git diff a...b",
            'Bash git -C "C:/work/my repo" diff a...b',
            "Bash gh pr diff 5 --name-only ; gh pr diff 5",
            "Bash gh api 'repos/o/n/pulls/5/files?per_page=100&page=1'",
            "Bash gh api repos/o/n/pulls/5/files --jq '.[] | {filename, patch}'",
            'Bash gh api repos/o/n/pulls/5/files --jq ".[] | \\"\\(.filename) \\(.patch)\\""',
            "Bash gh api repos/o/n/pulls/5/files | jq -r '.[].patch'",
            "Bash git diff a...b -- lib/x-s.dart",
            "Bash git diff -p --stat a...b",
            "Bash git diff --stat --patch a...b",
            "Bash git log -p a..b",
            "Bash git diff-tree -p a b",
            "Bash git diff-index -p HEAD",
            "Bash gh pr -R o/n diff 5",
            "Bash gh pr diff https://github.com/o/n/pull/5 --repo o/n",
            'Bash gh api -H "Accept: application/vnd.github.v3.diff" repos/o/n/pulls/12',
        ):
            with self.subTest(call=call):
                self.agents[4]["calls"] = [call]
                self.assertTrue(status.newest_child(self.agents, "PR review 12")["diff_read"])

    def test_newest_child_without_a_diff(self):
        agents = self.agents[:3]
        self.assertFalse(status.newest_child(agents, "PR review 12")["diff_read"])

    def test_unknown_description(self):
        self.assertFalse(status.tree(self.agents, "nope")["found"])
        self.assertFalse(status.newest_child(self.agents, "nope")["found"])


class StartedTest(unittest.TestCase):
    class Stat:
        def __init__(self, **values):
            self.st_ctime = values.get("ctime", 10.0)
            self.st_mtime = values.get("mtime", 20.0)
            if "birth" in values:
                self.st_birthtime = values["birth"]

    def test_birth_time_wins(self):
        self.assertEqual(status._started(self.Stat(birth=5.0), 7.0), 5.0)

    def test_windows_uses_ctime(self):
        with mock.patch.object(status.os, "name", "nt"):
            self.assertEqual(status._started(self.Stat(), 7.0), 10.0)

    def test_elsewhere_the_first_entry_then_mtime(self):
        with mock.patch.object(status.os, "name", "posix"):
            self.assertEqual(status._started(self.Stat(), 7.0), 7.0)
            self.assertEqual(status._started(self.Stat(), None), 20.0)


class LoadTest(unittest.TestCase):
    def test_reads_logs_and_metadata(self):
        with tempfile.TemporaryDirectory() as root:
            folder = os.path.join(root, "projects", "p", "session1", "subagents")
            os.makedirs(folder)
            log = os.path.join(folder, "agent-abc.jsonl")
            with open(log, "w", encoding="utf-8") as fh:
                fh.write(json.dumps(assistant(stop="end_turn")) + "\n")
            with open(os.path.join(folder, "agent-abc.meta.json"), "w", encoding="utf-8") as fh:
                json.dump({"description": "PR review 12", "model": "m1", "spawnDepth": 1}, fh)
            old = os.path.join(folder, "agent-old.jsonl")
            with open(old, "w", encoding="utf-8") as fh:
                fh.write(json.dumps(assistant(stop="end_turn")) + "\n")
            os.utime(old, (time.time() - 7200, time.time() - 7200))
            waiting = os.path.join(folder, "agent-waiting.jsonl")
            with open(waiting, "w", encoding="utf-8") as fh:
                fh.write(json.dumps(assistant([("Agent", {"description": "long run"})])) + "\n")
            os.utime(waiting, (time.time() - 7200, time.time() - 7200))

            broken = os.path.join(folder, "agent-list.jsonl")
            with open(broken, "w", encoding="utf-8") as fh:
                fh.write(json.dumps(assistant()) + "\n")
            with open(os.path.join(folder, "agent-list.meta.json"), "w", encoding="utf-8") as fh:
                json.dump(["not", "an", "object"], fh)

            agents = status.load(root, hours=1, session="*")
            self.assertEqual(sorted(a["id"] for a in agents), ["abc", "list", "waiting"])
            agents = [a for a in agents if a["id"] == "abc"]
            self.assertEqual(len(agents), 1)
            self.assertEqual(agents[0]["id"], "abc")
            self.assertEqual(agents[0]["description"], "PR review 12")
            self.assertEqual(agents[0]["state"], "done")

    def test_main_with_agents(self):
        with tempfile.TemporaryDirectory() as root:
            folder = os.path.join(root, "projects", "p", "s", "subagents")
            os.makedirs(folder)
            with open(os.path.join(folder, "agent-r.jsonl"), "w", encoding="utf-8") as fh:
                fh.write(json.dumps(assistant([("Bash", {"command": "gh pr diff 12"})])) + "\n")
            with open(os.path.join(folder, "agent-r.meta.json"), "w", encoding="utf-8") as fh:
                json.dump({"description": "PR review 12"}, fh)
            with open(os.path.join(folder, "agent-c.jsonl"), "w", encoding="utf-8") as fh:
                fh.write("")
            with open(os.path.join(folder, "agent-c.meta.json"), "w", encoding="utf-8") as fh:
                json.dump({"description": "child", "parentAgentId": "r"}, fh)
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                status.main(["--root", root])
            self.assertIn("PR review 12 / NO ANSWER: Bash gh pr diff 12", out.getvalue())
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                status.main(["--root", root, "--newest-child", "PR review 12"])
            self.assertEqual(json.loads(out.getvalue())["agents"][0]["id"], "c")

    def test_main_prints_a_table_or_json(self):
        with tempfile.TemporaryDirectory() as root:
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                status.main(["--root", root])
            self.assertIn("No agents", out.getvalue())
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                status.main(["--root", root, "--tree", "x"])
            self.assertFalse(json.loads(out.getvalue())["found"])


if __name__ == "__main__":
    unittest.main()
