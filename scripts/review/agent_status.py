#!/usr/bin/env python3
"""Show whether the agents of a submersion-review run are working, waiting or stuck (#6027).

Part of the submersion-review skill (.claude/skills/submersion-review/); see
docs/design/specs/2026-12-22-submersion-review-skill-design.md.

The review runs as a background agent that starts further agents (the risk
checklist and one or two code reviews). A review can take ten minutes and
more, so the session needs a way to tell a busy agent from a stuck one,
and the review agent needs proof that a code review really read the diff:
an empty answer from it looks the same whether it found nothing or failed.
Both come from the agents' own logs, read here; nothing is written.

An agent is
  done                  its metadata says finished, its last answer ended the turn,
                        or it handed its result back
  working               its log changed in the last two minutes
  waiting on sub-agent  one of its descendants is working (not stuck)
  silent for M:SS       none of the above

Usage:
  agent_status.py [--hours 2] [--session ID] [--root DIR]
      table of all agents
  agent_status.py --tree "DESCRIPTION"
      JSON: the newest agent with this description and all its descendants,
      their tool calls, and whether one of them fetched a diff
  agent_status.py --newest-child "DESCRIPTION" [--exclude "PREFIX" ...]
      JSON: the same for the newest direct child of that agent only, which is
      the code review the review agent started last; --exclude skips
      children whose description starts with PREFIX

--root defaults to $CLAUDE_CONFIG_DIR, else ~/.claude; logs are read from
<root>/projects/*/<session>/subagents/agent-*.jsonl.
"""

import argparse
import json
import os
import re
import sys
import time
from datetime import datetime
from pathlib import Path

ACTIVE_SECONDS = 120
# Commands that print a patch. Global git options may come first (`git -C
# <dir> diff`, `git --no-pager diff`); `git show-ref` is another command.
GIT_COMMAND = re.compile(
    r"\bgit(?:\.exe)?[\"']?(?:\s+(?:-C\s+(?:\"[^\"]*\"|'[^']*'|[^\s\"'])+|-c\s+[^\s-]\S*|-P|"
    r"--(?:git-dir|work-tree|namespace)\s+"
    r"(?:\"[^\"]*\"|'[^']*'|[^\s\"'-])(?:\"[^\"]*\"|'[^']*'|[^\s\"'])*|--[\w-]+(?:=\S+)?))*"
    r"\s+(diff-tree|diff-index|diff|show|log|format-patch)(?![\w-])([^|\n]*)"
)
GH_DIFF = re.compile(r"\bgh\s+pr\s+(?:(?:-R|--repo)[\s=]\s*\S+\s+)*diff\b(?![^|\n]*--name-only)")
API_DIFF = re.compile(r"application/vnd\.github(\.v3)?\.(diff|patch)\b")
ASKS_FOR_PATCH = re.compile(r"\s(-p|-u|--patch|--patch-with-stat|-U\d+|--unified(=\d+)?)(?!\S)")
# Options that leave the patch out unless it is asked for by name.
NO_PATCH_OPTION = re.compile(
    r"\s(--stat|--shortstat|--numstat|--name-only|--name-status|--no-patch|--quiet|--raw|--dirstat|"
    r"--summary|--compact-summary|--check|-s)(?![\w-])"
)
# One file's content at a commit (`git show <rev>:<path>`); a drive letter
# (`C:/`) is a path, not `<rev>:<path>`.
LONG_OPTION = re.compile(r"\s--\S+")
FILE_AT_COMMIT = re.compile(r"[\w.~^@{}-]{2,}:(?![/\\])\S")
# The file list of a PR carries the patches, unless a jq filter drops them.
PULL_FILES = re.compile(r"pulls/\d+/files")
JQ_FILTER = re.compile(r"(--jq|\s-q|\bjq)\b")
JQ_EXPRESSION = re.compile(
    r"(?:--jq|\s-q|\bjq)\b[\s=]*(?:-{1,2}[\w-]+\s+)*('[^']*'|\"(?:\\.|[^\"\\])*\"|\S+)"
)
QUOTED = re.compile(r"'[^']*'|\"(?:\\.|[^\"\\])*\"")
COMMAND_END = re.compile(r";|\n|&&|\|\|")
# A patch in what a tool printed, also behind line numbers (`| cat -n`). Only
# this proves that a diff was read: exit codes get lost behind a pipe, and
# error texts take too many forms to list.
PATCH = re.compile(r"^[ \t]*(\d+[\t: ][ \t]*)?(diff --(git|cc|combined) |@@+ -\d)|\"patch\":\s*\"", re.MULTILINE)
COLOR = re.compile(r"\x1b\[[\d;]*[mK]")  # `color.ui=always`
# The patch may be in a file: sent there by the command, or kept there because
# the output was large. It counts once a later call that names the file shows
# it. Errors alone (`2>x`) are no such file.
TO_FILE = re.compile(
    r"(?:(?:(?<![\d&>=-])|(?<=\s1)|(?<=\s&))>{1,2}\|?\s*|\|\s*tee\s+|\s--output[=\s]\s*|"
    r"\|\s*(?:Out-File|Set-Content|Add-Content|Tee-Object)\s+(?:-(?:FilePath|Path|LiteralPath)\s+)?)([^\s&>|]+)",
    re.IGNORECASE,
)
NOWHERE = ("/dev/null", "$null", "nul")
# A name that cannot be told from the command: a variable, an option in front
# of it, an escaped space.
UNCLEAR = re.compile(r"[$`(*?\\]|^-|^$")
ANY_FILE = "?"
SHORTENED = re.compile(r"\A\s*<persisted-output>\s*Output too large[^\n]*?saved to:\s*([^\n]+)")
REFUSED = re.compile(r"\"success\"\s*:\s*false")
# Marks on a recorded call that is no evidence of a diff that was read: it
# brought an error, it printed no patch, its answer never came, or the patch
# went to a file that nobody has opened.
FAILED = "FAILED: "
NO_PATCH = "NO PATCH: "
NO_ANSWER = "NO ANSWER: "
IN_FILE = "ONLY IN A FILE (%s): "
SAVED = re.compile(r"^ONLY IN A FILE \((.*?)\): ")
# The same, once a later call showed the patch from that file.
READ_FILE = "READ FROM A FILE (%s): "
HELD = re.compile(r"^(?:ONLY IN|READ FROM) A FILE \((.*?)\): ")
# Another call whose output shows a patch, such as a Read of a saved diff.
READ_PATCH = "READ A PATCH: "
SHELL = re.compile(r"^(?:[A-Z ]+(?: \(.*?\))?: )?(?:Bash|PowerShell) ")
# The tool an agent calls to hand its result back; after it, the agent is done.
HAND_BACK = "SubagentHandback"
RUNNING = ("working", "waiting on sub-agent")


def parse_timestamp(value):
    try:
        return datetime.fromisoformat(str(value).replace("Z", "+00:00")).timestamp()
    except ValueError:
        return None


def one_line(command):
    """A command on one line; its own lines stay apart as separate commands,
    except where a quote, a pipe or a backslash carries on to the next line."""
    text = re.sub(r"\\\r?\n", " ", command)
    text = re.sub(r"(\||&&)[ \t]*\r?\n", r"\1 ", text)
    parts, quote, start = [], None, 0
    for i, char in enumerate(text):
        if quote:
            quote = None if char == quote else quote
        elif char in "'\"":
            quote = char
        elif char == "\n":
            parts.append(text[start:i])
            start = i + 1
    parts.append(text[start:])
    if quote:  # an apostrophe, not a quote: every line counts on its own
        parts = text.split("\n")
    return " ; ".join(x for x in (" ".join(part.split()) for part in parts) if x)


def result_text(content):
    if isinstance(content, list):
        return "\n".join(str(b.get("text") or "") for b in content if isinstance(b, dict))
    return str(content or "")


def _keeps_patches(part):
    """Whether a PR's file list is printed with its patches. Only the jq
    expression counts: `--jq '.[].filename' | grep patch` prints none."""
    if not PULL_FILES.search(part):
        return False
    if not JQ_FILTER.search(part):
        return True
    return any("patch" in expression for expression in JQ_EXPRESSION.findall(part))


def mask_quotes(text):
    return QUOTED.sub(lambda quoted: "_" * len(quoted.group(0)), text)


def split_commands(call):
    """The single commands of a call. A separator inside quotes, such as the
    `;` of a jq expression, does not split."""
    masked = mask_quotes(call)
    parts, start = [], 0
    for end in COMMAND_END.finditer(masked):
        parts.append(call[start : end.start()])
        start = end.end()
    return parts + [call[start:]]


def _prints_patch(part):
    """Whether one command asks git or GitHub for a patch."""
    if GH_DIFF.search(part) or API_DIFF.search(part) or _keeps_patches(part):
        return True
    for command in GIT_COMMAND.finditer(part):
        name, options = command.group(1), mask_quotes(command.group(2))
        if name == "show" and FILE_AT_COMMIT.search(LONG_OPTION.sub(" ", command.group(2))):
            continue
        if ASKS_FOR_PATCH.search(options) or (name == "format-patch" and "--stdout" in options):
            return True
        if name in ("diff", "show") and not NO_PATCH_OPTION.search(options):
            return True
    return False


def diff_commands(call):
    """The parts of a shell call that ask for a patch. A search pattern or the
    description of an agent may name `git diff` too."""
    if not SHELL.match(call):
        return []
    return [part for part in split_commands(call) if _prints_patch(part)]


def file_name(path):
    return re.split(r"[\\/]", path.strip().strip("\"'"))[-1]


def saved_files(text, call):
    """The names of the files that hold the diff a call asked for; ANY_FILE for
    one that the command does not tell."""
    shortened = SHORTENED.search(text)
    names = [file_name(shortened.group(1))] if shortened else []
    for part in diff_commands(call):
        # Positions are the same in both: a `>` in quotes is no redirect, but
        # the file name itself may be quoted.
        for match in TO_FILE.finditer(mask_quotes(part)):
            target = part[match.start(1) : match.end(1)].strip("\"'")
            variable = re.fullmatch(r"\$\{?(\w+)\}?", target)
            if variable:  # `F=/tmp/x.diff; gh pr diff 1 > $F`
                value = re.search(r"(?<!\w)%s\s*=\s*(\"[^\"]*\"|'[^']*'|[^\s;]+)" % variable.group(1), call)
                target = value.group(1) if value else target
            if target.lower() not in NOWHERE:
                name = "" if target.endswith("\\") else file_name(target).rstrip(")")
                names.append(ANY_FILE if UNCLEAR.search(name) else name)
    return names


def opens(call, saved, unclear=True):
    """Whether a call names a file of a call marked as saved. A file whose name
    is not known takes any call, unless `unclear` is off."""
    return any(
        unclear if name == ANY_FILE else re.search(r"(?<![\w.-])%s(?![\w-])" % re.escape(name), call)
        for name in HELD.match(saved).group(1).split(", ")
    )


def mark_opened(calls, opener):
    """Mark the saved diffs as read that a call showed. One of them may itself
    have opened another (`cat x.diff`, too large and saved again)."""
    for index, call in enumerate(calls):
        if SAVED.match(calls[index]) and opens(opener, call):
            calls[index] = READ_FILE % SAVED.match(call).group(1) + SAVED.sub("", call)
            if not diff_commands(call):  # a diff command may only mention another file
                mark_opened(calls, calls[index])


def has_patch(text):
    return bool(PATCH.search(COLOR.sub("", text)))


def mark_of(text, is_error, call):
    """The mark an answered call gets, or "" when nothing speaks against it."""
    wanted = diff_commands(call)
    shows_patch = has_patch(text)
    # Of a large output the log shows only the start; the rest is in a file.
    shortened = bool(SHORTENED.search(text))
    names = saved_files(text, call) if wanted or shortened else []
    if wanted and shows_patch and not shortened:
        return READ_FILE % ", ".join(names) if names else ""
    if names:
        return IN_FILE % ", ".join(names)
    if is_error:
        return FAILED
    if wanted:
        return NO_PATCH
    return READ_PATCH if shows_patch else ""


def fetched_diff(call):
    """Whether a recorded call fetched a patch."""
    return not call.startswith((FAILED, NO_PATCH, NO_ANSWER)) and not SAVED.match(call) and bool(diff_commands(call))


def parse_log(path):
    """Tool calls, whether the agent finished, earliest timestamp.

    Calls are kept whole; only the table shortens them, so a diff fetched at
    the end of a long command line still counts as evidence. A call that
    brought no patch is marked, so it does not.
    """
    calls, done, handed_back, first = [], False, False, None
    call_by_id = {}
    hand_back_id = None
    with open(path, encoding="utf-8", errors="replace") as fh:
        for line in fh:
            try:
                entry = json.loads(line)
            except ValueError:
                continue
            if not isinstance(entry, dict):
                continue
            # An attachment may be copied from the session, with its old time.
            own = entry.get("timestamp") and entry.get("type") != "attachment"
            stamp = parse_timestamp(entry["timestamp"]) if own else None
            if stamp is not None and (first is None or stamp < first):
                first = stamp
            message = entry.get("message")
            if not isinstance(message, dict):
                continue
            content = message.get("content")
            if entry.get("type") == "user":
                done = False
                answers = content if isinstance(content, list) else []
                # A new message after the hand-back sets the agent to work again.
                if not any(isinstance(b, dict) and b.get("type") == "tool_result" for b in answers):
                    handed_back = False
                for block in answers:
                    if not isinstance(block, dict) or block.get("type") != "tool_result":
                        continue
                    # A refused hand-back ("not active") does not end the agent;
                    # the refusal is in the text, not marked as an error.
                    if block.get("tool_use_id") == hand_back_id and (
                        block.get("is_error") or REFUSED.search(result_text(block.get("content")))
                    ):
                        handed_back = False
                    index = call_by_id.pop(block.get("tool_use_id"), None)
                    if index is not None:
                        text = result_text(block.get("content"))
                        if has_patch(text) and not SHORTENED.search(text):
                            mark_opened(calls, calls[index])  # a diff saved before is read now
                        calls[index] = mark_of(text, block.get("is_error"), calls[index]) + calls[index]
            if entry.get("type") != "assistant" or not isinstance(content, list):
                continue
            done = message.get("stop_reason") == "end_turn"
            for block in content:
                if isinstance(block, dict) and block.get("type") == "tool_use":
                    if block.get("name") == HAND_BACK:
                        handed_back = True
                        hand_back_id = block.get("id")
                    tool_input = block.get("input")
                    if not isinstance(tool_input, dict):
                        tool_input = {}
                    detail = (
                        one_line(str(tool_input.get("command") or ""))
                        or tool_input.get("file_path")
                        or tool_input.get("description")
                        or tool_input.get("skill")
                        or " ".join(str(tool_input[k]) for k in ("pattern", "path") if tool_input.get(k))
                    )
                    # A Read of one page of a saved diff is not all of it.
                    part = ["%s %s" % (k, tool_input[k]) for k in ("offset", "limit") if tool_input.get(k)]
                    if part:
                        detail = "%s (%s)" % (detail, ", ".join(part))
                    call_by_id[block.get("id") or "call %d" % len(calls)] = len(calls)
                    calls.append("%s %s" % (block.get("name"), " ".join(str(detail).split())))
    for index in call_by_id.values():  # still running, or the agent stopped here
        if diff_commands(calls[index]):
            calls[index] = NO_ANSWER + calls[index]
    return calls, done or handed_back, first


def fmt_duration(seconds):
    seconds = int(seconds)
    return "%d:%02d" % (seconds // 60, seconds % 60)


def shorten(text, width=48):
    """Cut in the middle: a review's description ends with its run ID."""
    if len(text) <= width:
        return text
    tail = width // 2
    return text[: width - tail - 3] + "..." + text[-tail:]


def state_of(finished, ended_turn, silent_seconds):
    if finished or ended_turn:
        return "done"
    if silent_seconds < ACTIVE_SECONDS:
        return "working"
    return "silent for %s" % fmt_duration(silent_seconds)


def _started(stat, first_timestamp):
    # The log is created when the agent starts. Only some platforms keep the
    # creation time: st_birthtime (macOS, some Linux builds), st_ctime on
    # Windows. Elsewhere st_ctime is the last metadata change, so fall back
    # to the log's earliest entry.
    birth = getattr(stat, "st_birthtime", None)
    if birth:
        return birth
    if os.name == "nt":
        return stat.st_ctime
    return first_timestamp or stat.st_mtime


# An agent that waits on a long sub-agent writes nothing for a while; it stays
# listed this long, however small --hours is.
UNFINISHED_HOURS = 24


def load(root, hours, session, now=None):
    now = now or time.time()
    agents = []
    for path in Path(root, "projects").glob("*/%s/subagents/agent-*.jsonl" % session):
        try:
            stat = path.stat()
            age = now - stat.st_mtime
            if age >= max(hours, UNFINISHED_HOURS) * 3600:
                continue
            calls, ended, first = parse_log(path)
        except OSError:
            continue  # removed or locked by another session
        try:
            meta = json.loads(path.with_suffix("").with_suffix(".meta.json").read_text(encoding="utf-8"))
        except (OSError, ValueError):
            meta = {}
        if not isinstance(meta, dict):
            meta = {}
        state = state_of(meta.get("finished"), ended, age)
        start = _started(stat, first)
        # A waiting agent writes nothing, so a running one counts until now.
        end = stat.st_mtime if state == "done" else now
        agents.append(
            {
                "id": path.stem[len("agent-"):],
                "parent": meta.get("parentAgentId"),
                "description": meta.get("description"),
                "model": meta.get("model"),
                "depth": meta.get("spawnDepth"),
                "state": state,
                "duration": fmt_duration(max(0, end - start)),
                "start": start,
                "age": age,
                "calls": calls,
            }
        )
    agents.sort(key=lambda a: a["start"])
    mark_waiting(agents)
    # Only now: an agent that ended its turn to wait is not done.
    return [
        {k: v for k, v in a.items() if k != "age"}
        for a in agents
        if a["state"] != "done" or a["age"] < hours * 3600
    ]


def mark_waiting(agents):
    """An agent with a running descendant waits; it is not stuck, and it is
    not done either when it only ended its turn to wait."""
    changed = True
    while changed:
        changed = False
        for parent in agents:
            if parent["state"] == "waiting on sub-agent":
                continue
            if any(a["parent"] == parent["id"] and a["state"] in RUNNING for a in agents):
                parent["state"] = "waiting on sub-agent"
                changed = True


def subtree(agents, root):
    selected, pending = [root], [root["id"]]
    while pending:
        parent = pending.pop()
        for a in agents:
            if a["parent"] == parent:
                selected.append(a)
                pending.append(a["id"])
    return selected


def diff_was_read(agents, saved_by=()):
    """Whether one of the agents saw the diff. One may save it and leave the
    reading to its sub-agents, so a saved diff counts when any of them opened
    it. `saved_by` are agents that only saved one, such as the review agent;
    their files count by name only, or any patch would pass for the diff."""

    def held(group):
        return [call for a in group for call in a["calls"] if HELD.match(call) and diff_commands(call)]

    calls = [call for a in agents for call in a["calls"]]
    own, others = held(agents), held(saved_by)

    def opens_diff(call):
        return any(opens(call, s) for s in own) or any(opens(call, s, unclear=False) for s in others)

    # Too large to show, a saved diff is saved again: `cat x.diff` to abc.txt,
    # which another agent may have read.
    copies = [call for call in calls if HELD.match(call) and not diff_commands(call)]
    while True:
        more = [call for call in copies if call not in own and opens_diff(call)]
        if not more:
            break
        own = own + more
    return any(
        fetched_diff(call)
        or ((call.startswith(READ_PATCH) or (HELD.match(call) and not SAVED.match(call))) and opens_diff(call))
        for call in calls
    )


def _report(selected, checked, saved_by=()):
    read = diff_was_read(checked, saved_by)
    clean = [{k: v for k, v in a.items() if k != "start"} for a in selected]
    return {
        "found": True,
        "agents": clean,
        "diff_read": read,
        "all_done": all(a["state"] == "done" for a in selected),
    }


def _by_description(agents, description):
    matches = [a for a in agents if a["description"] == description]
    return matches[-1] if matches else None  # the newest of equal names


def tree(agents, description):
    root = _by_description(agents, description)
    if root is None:
        return {"found": False, "agents": [], "diff_read": False}
    selected = subtree(agents, root)
    return _report(selected, selected[1:], saved_by=[root])


def newest_child(agents, description, exclude=()):
    """The newest direct child, skipping children whose description starts
    with one of `exclude` (the risk checklist runs beside the review runs)."""
    parent = _by_description(agents, description)
    children = [
        a
        for a in agents
        if parent
        and a["parent"] == parent["id"]
        and not any(str(a["description"] or "").startswith(e) for e in exclude)
    ]
    if not children:
        return {"found": False, "agents": [], "diff_read": False}
    selected = subtree(agents, children[-1])
    return _report(selected, selected, saved_by=[parent])


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--hours", type=float, default=2)
    parser.add_argument("--session", default="*")
    parser.add_argument(
        "--root", default=os.environ.get("CLAUDE_CONFIG_DIR") or str(Path.home() / ".claude")
    )
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--tree")
    group.add_argument("--newest-child")
    parser.add_argument(
        "--exclude", action="append", default=[], help="skip children whose description starts with this"
    )
    args = parser.parse_args(argv)

    agents = load(args.root, args.hours, args.session)
    if args.tree is not None:
        print(json.dumps(tree(agents, args.tree), indent=2, ensure_ascii=False))
        return
    if args.newest_child is not None:
        print(json.dumps(newest_child(agents, args.newest_child, args.exclude), indent=2, ensure_ascii=False))
        return
    if not agents:
        print("No agents in the last %g hours." % args.hours)
        return
    print("State                  | Model             | Depth | Time  | Steps | Description / last step")
    for a in agents:
        last = a["calls"][-1][:55] if a["calls"] else "-"
        print(
            "%-22s | %-17s | %5s | %5s | %5d | %s / %s"
            % (
                a["state"],
                str(a["model"] or "?")[:17],
                a["depth"] or "?",
                a["duration"],
                len(a["calls"]),
                shorten(str(a["description"] or "-")),
                last,
            )
        )


if __name__ == "__main__":
    # Half an emoji in some log must not end the whole table.
    sys.stdout.reconfigure(encoding="utf-8", errors="backslashreplace")
    main()
