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
        for command, output in (
            ("git diff a...b", ""),
            ("gh pr diff 12 | head -50", "error connecting to api.github.com"),
            ("git diff a...b; echo done > log.txt", ""),
            ("git diff a...b || echo done > log.txt", ""),
            ("gh pr diff 12 2>err.txt", ""),
            ("gh pr diff 12 | awk 'NR>2000'", ""),
            ("git diff a...b > /dev/null", ""),
            ("git diff a...b > $null", ""),
            ("gh api repos/o/n/pulls/5/files --jq '.[] | .patch'", ""),
        ):
            with self.subTest(command=command, output=output):
                calls = status.parse_log(self._bash(command, output))[0]
                self.assertEqual(calls, ["NO PATCH: Bash " + command])
                self.assertFalse(status.fetched_diff(calls[0]))

    def test_patches_are_seen_in_every_form(self):
        for output in (
            PATCH,
            "     1\tdiff --git a/x b/x",
            "@@ -3,4 +3,5 @@ void main() {",
            "diff --cc lib/a.dart\n@@@ -1,2 -1,2 +1,3 @@@",
            '[{"patch": "@@ -1 +1 @@"}]',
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
            ("gh pr diff 12", "Exit code 1", True, "FAILED: "),
            ("gh pr diff 12 | head -50", "could not find pull request diff: HTTP 406: too large", False, "NO PATCH: "),
            ("git diff a...b || true", "fatal: ambiguous argument 'a...b'", False, "NO PATCH: "),
            ("gh pr diff 12", [{"type": "text", "text": "gh: Not Found (HTTP 404)"}], False, "NO PATCH: "),
        )
        for command, output, error, mark in cases:
            with self.subTest(command=command, output=output):
                calls = status.parse_log(self._bash(command, output, error))[0]
                self.assertEqual(calls, [mark + "Bash " + command])
                self.assertFalse(status.fetched_diff(calls[0]))

    def test_a_patch_in_the_output_is_evidence_whatever_the_exit_code(self):
        output = "Exit code 1\ndiff --git a/x b/x\n@@ -1 +1 @@\n+error: HTTP 500"
        calls = status.parse_log(self._bash("git diff a...b; grep -q nothing x", output, True))[0]
        self.assertTrue(status.fetched_diff(calls[0]))

    def _then(self, first, output, error, second):
        """A diff command, then a Read whose output is `second`."""
        def call(id_, name, tool_input):
            return {"type": "assistant", "message": {"content": [{"type": "tool_use", "id": id_, "name": name, "input": tool_input}], "stop_reason": "tool_use"}}

        def answer(id_, text, is_error=False):
            return {"type": "user", "message": {"content": [{"type": "tool_result", "tool_use_id": id_, "is_error": is_error, "content": text}]}}

        entries = [call("t1", "Bash", {"command": first}), answer("t1", output, error)]
        entries += [call("t2", "Read", {"file_path": "x.diff"}), answer("t2", second)]
        return status.parse_log(self._log(entries))[0]

    def test_a_diff_in_a_file_counts_once_it_was_read(self):
        large = "<persisted-output>\nOutput too large (60KB). Full output saved to: C:\\t\\x.diff\n\nPreview:\n a | 9 +"
        for command, output, error in (
            ("gh pr diff 12 > x.diff", "", False),
            ("gh pr diff 12 > x.diff 2>&1; wc -l x.diff", "1510 x.diff", False),
            ("gh pr diff 12 > x.diff; grep -n TODO x.diff", "Exit code 1", True),
            ("gh pr diff 12 > x.diff; echo $?", "0", False),
            ('gh pr diff 12 > "my folder/x.diff"', "", False),
            ("(cd repo && git diff a...b > /t/x.diff)", "", False),
            ("gh pr diff 12 >| /t/x.diff", "", False),
            ("gh pr diff 12 1> /t/x.diff", "", False),
            ("gh pr diff 12 &> /t/x.diff", "", False),
            ("F=/t/x.diff; gh pr diff 12 > $F", "", False),
            ('F="$T/x.diff"; gh pr diff 12 > "$F"; wc -l "$F"', "12 /t/x.diff", False),
            ("git diff a...b | Out-File -FilePath x.diff", "", False),
            ("git diff a...b | Set-Content x.diff", "", False),
            ("git diff a...b | tee x.diff | wc -l", "40", False),
            ("git diff --output=x.diff a...b", "", False),
            ("git diff --stat a...b; git diff a...b", large, False),
        ):
            with self.subTest(command=command):
                calls = self._then(command, output, error, "     1\t" + PATCH)
                self.assertRegex(calls[0], r"^READ FROM A FILE \(.*\): Bash ")
                self.assertTrue(status.fetched_diff(calls[0]))
                self.assertEqual(calls[1], "READ A PATCH: Read x.diff")
                self.assertTrue(status.fetched_diff(calls[0]))
                for unread in ("", "could not find pull request diff: HTTP 406"):
                    calls = self._then(command, output, error, unread)
                    self.assertEqual(calls[0], "ONLY IN A FILE (x.diff): Bash " + command)
                    self.assertFalse(status.fetched_diff(calls[0]))

    def test_the_preview_of_a_large_diff_is_not_enough(self):
        large = "<persisted-output>\nOutput too large (60KB). Full output saved to: /t/abc.txt\n\nPreview:\n" + PATCH
        calls = status.parse_log(self._bash("gh pr diff 12", large))[0]
        self.assertEqual(calls, ["ONLY IN A FILE (abc.txt): Bash gh pr diff 12"])

    def test_another_patch_does_not_stand_for_the_saved_one(self):
        for target in ("other.diff", "/t/diff", "my-x.diff", "x.dif"):
            calls = self._then("gh pr diff 12 > " + target, "", False, PATCH)
            self.assertEqual(calls[0], "ONLY IN A FILE (%s): Bash gh pr diff 12 > %s" % (target.split("/")[-1], target))

    def test_an_unclear_file_name_takes_any_later_patch(self):
        for command in (
            "gh pr diff 12 > pr-$PR.diff",
            "F=$(mktemp); gh pr diff 12 > $F",
            "gh pr diff 12 > /t/my\\ x.diff",
            "gh pr diff 12 | Out-File -Encoding utf8 x.diff",
            "gh pr diff 12 | tee --append x.diff",
        ):
            with self.subTest(command=command):
                self.assertEqual(self._then(command, "", False, PATCH)[0], "READ FROM A FILE (?): Bash " + command)
                self.assertEqual(self._then(command, "", False, "")[0], "ONLY IN A FILE (?): Bash " + command)

    def test_a_saved_diff_beside_another_large_output(self):
        large = "<persisted-output>\nOutput too large (60KB). Full output saved to: /t/abc.txt\n\nPreview:\nint a;"
        command = "gh pr diff 12 > x.diff; cat lib/big.dart"
        self.assertEqual(self._then(command, large, False, PATCH)[0], "READ FROM A FILE (abc.txt, x.diff): Bash " + command)

    def test_a_saved_diff_shown_only_as_a_preview(self):
        large = "<persisted-output>\nOutput too large (60KB). Full output saved to: /t/abc.txt\n\nPreview:\n" + PATCH
        notes = large.replace(PATCH, "only notes")
        saved, last = ("gh pr diff 12 > x.diff", ""), ("cat /t/abc.txt", PATCH)
        for steps, read in (
            ([saved, ("cat x.diff", large)], False),
            ([saved, ("cat x.diff", large), last], True),
            ([saved, ("cat notes.txt x.diff", notes), last], True),
        ):
            with self.subTest(steps=steps):
                entries = []
                for number, (command, output) in enumerate(steps):
                    call = assistant([("Bash", {"command": command})])
                    call["message"]["content"][0]["id"] = "t%d" % number
                    answer = {"type": "tool_result", "tool_use_id": "t%d" % number, "content": output}
                    entries += [call, {"type": "user", "message": {"content": [answer]}}]
                calls = status.parse_log(self._log(entries))[0]
                self.assertEqual(status.diff_was_read([{"calls": calls}]), read)
                # The same when another agent had saved the diff.
                parent = [{"calls": ["ONLY IN A FILE (x.diff): Bash gh pr diff 12 > x.diff"]}]
                self.assertEqual(status.diff_was_read([{"calls": calls[1:]}], parent), read)
        # Every step in another agent.
        agents = [{"calls": ["ONLY IN A FILE (abc.txt): Bash cat x.diff"]}, {"calls": ["READ A PATCH: Read /t/abc.txt"]}]
        self.assertTrue(status.diff_was_read(agents, parent))
        self.assertFalse(status.diff_was_read(agents[1:], parent))

    def test_only_shell_calls_fetch_a_diff(self):
        for call in ("Agent Scan git diff for bugs", "Grep git diff lib", "FAILED: Skill git diff a b"):
            self.assertEqual(status.diff_commands(call), [])
        for call in ("PowerShell git diff a b", "ONLY IN A FILE (a (1).txt): Bash git diff a b > 'a (1).txt'"):
            self.assertEqual(len(status.diff_commands(call)), 1)

    def test_a_partial_read_is_recorded(self):
        path = self._log([assistant([("Read", {"file_path": "/t/x.diff", "offset": 1, "limit": 200})])])
        self.assertEqual(status.parse_log(path)[0], ["Read /t/x.diff (offset 1, limit 200)"])

    def test_a_copied_attachment_does_not_set_the_start(self):
        early = {"type": "attachment", "timestamp": "2026-12-21T08:00:00.000Z"}
        own = {"type": "user", "timestamp": "2026-12-21T10:00:00.000Z", "message": {"content": "go"}}
        first = status.parse_log(self._log([early, own]))[2]
        self.assertEqual(first, status.parse_timestamp(own["timestamp"]))

    def test_a_colored_patch_counts(self):
        colored = "\x1b[1mdiff --git a/a b/a\x1b[m\n\x1b[36m@@ -1 +1 @@\x1b[m\n"
        self.assertEqual(status.parse_log(self._bash("git diff a...b", colored))[0], ["Bash git diff a...b"])

    def test_many_blank_lines_take_no_time(self):
        start = time.perf_counter()
        self.assertFalse(status.has_patch("\n" * 100000))
        self.assertLess(time.perf_counter() - start, 2)

    def test_a_log_that_vanishes_is_skipped(self):
        with tempfile.TemporaryDirectory() as root:
            folder = os.path.join(root, "projects", "p", "s", "subagents")
            os.makedirs(folder)
            open(os.path.join(folder, "agent-abc.jsonl"), "w").close()
            with mock.patch.object(status, "parse_log", side_effect=FileNotFoundError):
                self.assertEqual(status.load(root, 2, "*"), [])

    def test_a_mentioned_file_is_not_read(self):
        calls = [
            "ONLY IN A FILE (full.diff): Bash gh pr diff 12 > full.diff",
            "ONLY IN A FILE (part.diff): Bash git diff a...b -- README.md > part.diff; wc -l full.diff",
        ]
        status.mark_opened(calls, "Read part.diff")
        self.assertTrue(calls[0].startswith("ONLY IN A FILE (full.diff)"))
        self.assertTrue(calls[1].startswith("READ FROM A FILE (part.diff)"))

    def test_a_search_is_recorded_with_its_path(self):
        path = self._log([assistant([("Grep", {"pattern": "^@@", "path": "/t/x.diff"})])])
        self.assertEqual(status.parse_log(path)[0], ["Grep ^@@ /t/x.diff"])

    def test_a_diff_saved_and_shown_in_one_call(self):
        calls = status.parse_log(self._bash("gh pr diff 12 > x.diff; head x.diff", PATCH))[0]
        self.assertTrue(status.fetched_diff(calls[0]))

    def test_a_later_patch_does_not_repair_a_failed_diff(self):
        calls = self._then("gh pr diff 12", "gh: command not found", True, PATCH)
        self.assertEqual(calls[0], "FAILED: Bash gh pr diff 12")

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
            "Bash git format-patch a..b",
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
            "Bash git show --format=format:%H abc123",
            "Bash git -P diff a...b",
            'Bash git -C "$ROOT"/sub diff a...b',
            "Bash git.exe diff a...b",
            "Bash git --git-dir /r/.git --work-tree '/my repo' diff a...b",
            'Bash "C:/Program Files/Git/bin/git.exe" diff a...b',
            "Bash git --no-optional-locks diff a...b",
            "Bash git format-patch --stdout a..b",
            "Bash git diff-index -p HEAD",
            "Bash gh pr -R o/n diff 5",
            "Bash gh pr diff https://github.com/o/n/pull/5 --repo o/n",
            'Bash gh api -H "Accept: application/vnd.github.v3.diff" repos/o/n/pulls/12',
        ):
            with self.subTest(call=call):
                self.agents[4]["calls"] = [call]
                self.assertTrue(status.newest_child(self.agents, "PR review 12")["diff_read"])

    def test_a_diff_saved_by_one_agent_and_read_by_another(self):
        self.agents.append(agent("sub4xx", parent="cr2x"))
        for saved, seen, read in (
            ("ONLY IN A FILE (x.diff): Bash git diff a...b > /t/x.diff", "READ A PATCH: Read /t/x.diff", True),
            ("ONLY IN A FILE (x.diff): Bash git diff a...b > /t/x.diff", "READ A PATCH: Read /t/y.patch", False),
            ("ONLY IN A FILE (x.diff): Bash git diff a...b > /t/x.diff", "Read /t/x.diff", False),
            ("FAILED: Bash git diff a...b", "READ A PATCH: Read y.patch", False),
        ):
            with self.subTest(saved=saved, seen=seen):
                self.agents[4]["calls"], self.agents[5]["calls"] = [saved], [seen]
                self.assertEqual(status.newest_child(self.agents, "PR review 12")["diff_read"], read)

    def test_a_diff_saved_by_the_review_agent_and_read_below_it(self):
        self.agents[0]["calls"] = ["ONLY IN A FILE (x.diff): Bash gh pr diff 12 > x.diff"]
        self.agents[4]["calls"] = ["READ A PATCH: Read x.diff"]
        self.assertTrue(status.tree(self.agents, "PR review 12")["diff_read"])
        self.assertTrue(status.newest_child(self.agents, "PR review 12")["diff_read"])
        # Also when the review agent had looked into it, but not for a name
        # the command does not tell.
        self.agents[0]["calls"] = ["READ FROM A FILE (x.diff): Bash gh pr diff 12 > x.diff"]
        self.assertTrue(status.tree(self.agents, "PR review 12")["diff_read"])
        self.agents[0]["calls"] = ["ONLY IN A FILE (?): Bash gh pr diff 12 > $T/x-$N.diff"]
        self.assertFalse(status.tree(self.agents, "PR review 12")["diff_read"])
        # What the review agent read itself says nothing about its reviewers.
        self.agents[0]["calls"], self.agents[4]["calls"] = ["Bash gh pr diff 12"], ["Bash ls"]
        self.assertFalse(status.tree(self.agents, "PR review 12")["diff_read"])

    def test_many_folders_take_no_time(self):
        start = time.perf_counter()
        status.fetched_diff("Bash git" + ' -C "a"' * 2000 + " status")
        status.fetched_diff("Bash git" + ' -C ""' * 2000 + " -c -c")
        status.fetched_diff("Bash git" + " -C a''b" * 2000 + " status")
        status.fetched_diff("Bash git -C " + "a''" * 2000)
        status.fetched_diff("Bash git" + " --git-dir a" * 2000 + " status")
        status.fetched_diff("Bash git --git-dir /home/someone/projects/" + "a" * 5000 + "/.git status")
        status.fetched_diff("Bash git" + " --git-dir -P" * 2000 + " status")
        status.fetched_diff("Bash git -C /home/someone/projects/" + "a" * 5000 + " status")
        status.fetched_diff("Bash git --" + "a" * 5000 + " status")
        self.assertLess(time.perf_counter() - start, 2)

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

            parent = os.path.join(folder, "agent-parent.jsonl")
            with open(parent, "w", encoding="utf-8") as fh:
                fh.write(json.dumps(assistant(stop="end_turn")) + "\n")
            os.utime(parent, (time.time() - 7200, time.time() - 7200))
            with open(os.path.join(folder, "agent-child.jsonl"), "w", encoding="utf-8") as fh:
                fh.write(json.dumps(assistant()) + "\n")
            with open(os.path.join(folder, "agent-child.meta.json"), "w", encoding="utf-8") as fh:
                json.dump({"parentAgentId": "parent"}, fh)

            broken = os.path.join(folder, "agent-list.jsonl")
            with open(broken, "w", encoding="utf-8") as fh:
                fh.write(json.dumps(assistant()) + "\n")
            with open(os.path.join(folder, "agent-list.meta.json"), "w", encoding="utf-8") as fh:
                json.dump(["not", "an", "object"], fh)

            agents = status.load(root, hours=1, session="*")
            self.assertEqual(sorted(a["id"] for a in agents), ["abc", "child", "list", "parent", "waiting"])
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
