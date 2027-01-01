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
# A patch was asked for: not a summary (--stat and friends) and not one file's
# content at a commit (`git show <rev>:<path>`). Global git options may come
# first (`git -C <dir> diff`, `git --no-pager diff`); a drive letter (`C:/`)
# is a path, not `<rev>:<path>`.
DIFF_FETCHED = re.compile(
    r"(gh pr diff\b(?![^|&;\n]*--name-only)|vnd\.github\.diff|"
    r"\bgit(\s+(-C\s+(\"[^\"]*\"|'[^']*'|\S+)|-c\s+\S+|--no-pager|--git-dir=\S+|--work-tree=\S+))*"
    r"\s+(diff|show)\b"
    r"(?![^|&;\n]*(--stat|--shortstat|--numstat|--name-only|--name-status|"
    r"[\w.~^@{}-]{2,}:(?![/\\])\S)))"
)
# The file list of a PR carries the patches, unless a jq filter drops them.
PULL_FILES = re.compile(r"pulls/\d+/files")
JQ_FILTER = re.compile(r"(--jq|\s-q|\bjq)\b")
COMMAND_END = re.compile(r"\s;\s|\n|&&")
# What a tool printed: a patch, or the error of a command that got none. A
# pipe (`gh pr diff 1 | head`) hides the exit code, so the text counts too.
# Only the error lines of git and gh themselves: a diff can talk about HTTP 404.
PATCH = re.compile(r"^(diff --git |@@ -)|\"patch\":\s*\"", re.MULTILINE)
COMMAND_ERROR = re.compile(
    r"^(fatal|error): |\bgh: [^\n]*\(HTTP [45]\d\d\)|^(could not [^\n]*)?HTTP [45]\d\d\b",
    re.MULTILINE,
)
# Output sent to a file, but not errors alone (`2>/dev/null`).
TO_FILE = re.compile(r"(?<![\d&>=-])>{1,2}\s*[^\s&>]")
FAILED = "FAILED: "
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


def call_failed(result, call):
    """Whether a call brought an error and no patch. The exit code alone may
    come from a later command of the same call, so it does not count against
    a patch in the output or a diff that went to a file."""
    text = result_text(result.get("content"))
    if PATCH.search(text):
        return False
    if COMMAND_ERROR.search(text):
        return True
    return bool(result.get("is_error")) and not TO_FILE.search(call)


def fetched_diff(call):
    """Whether a recorded call fetched a patch."""
    if call.startswith(FAILED):
        return False
    return any(
        DIFF_FETCHED.search(part)
        or (PULL_FILES.search(part) and ("patch" in part or not JQ_FILTER.search(part)))
        for part in COMMAND_END.split(call)
    )


def parse_log(path):
    """Tool calls, whether the agent finished, earliest timestamp.

    Calls are kept whole; only the table shortens them, so a diff fetched at
    the end of a long command line still counts as evidence. A call that
    failed is marked, so it does not.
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
            stamp = parse_timestamp(entry.get("timestamp")) if entry.get("timestamp") else None
            if stamp is not None and (first is None or stamp < first):
                first = stamp
            message = entry.get("message")
            if not isinstance(message, dict):
                continue
            content = message.get("content")
            if entry.get("type") == "user":
                done = False
                for block in content if isinstance(content, list) else []:
                    if not isinstance(block, dict) or block.get("type") != "tool_result":
                        continue
                    # A hand-back that failed ("not active") does not end the agent.
                    if block.get("tool_use_id") == hand_back_id and block.get("is_error"):
                        handed_back = False
                    index = call_by_id.pop(block.get("tool_use_id"), None)
                    if index is not None and call_failed(block, calls[index]):
                        calls[index] = FAILED + calls[index]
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
                        or tool_input.get("pattern")
                        or ""
                    )
                    if block.get("id"):
                        call_by_id[block["id"]] = len(calls)
                    calls.append("%s %s" % (block.get("name"), " ".join(str(detail).split())))
    return calls, done or handed_back, first


def fmt_duration(seconds):
    seconds = int(seconds)
    return "%d:%02d" % (seconds // 60, seconds % 60)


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
        stat = path.stat()
        age = now - stat.st_mtime
        if age >= max(hours, UNFINISHED_HOURS) * 3600:
            continue
        try:
            meta = json.loads(path.with_suffix("").with_suffix(".meta.json").read_text(encoding="utf-8"))
        except (OSError, ValueError):
            meta = {}
        if not isinstance(meta, dict):
            meta = {}
        calls, ended, first = parse_log(path)
        state = state_of(meta.get("finished"), ended, age)
        if state == "done" and age >= hours * 3600:
            continue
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
                "calls": calls,
            }
        )
    agents.sort(key=lambda a: a["start"])
    mark_waiting(agents)
    return agents


def mark_waiting(agents):
    """An agent with a running descendant waits; it is not stuck."""
    changed = True
    while changed:
        changed = False
        for parent in agents:
            if parent["state"] in ("done", "waiting on sub-agent"):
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


def _report(selected, checked):
    read = any(fetched_diff(call) for a in checked for call in a["calls"])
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
    return _report(selected, selected[1:])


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
    return _report(selected, selected)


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
                str(a["description"] or "-")[:40],
                last,
            )
        )


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    main()
