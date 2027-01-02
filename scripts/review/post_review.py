#!/usr/bin/env python3
"""Build a GitHub review from a submersion-review result file; never send it (#6027).

Part of the submersion-review skill (.claude/skills/submersion-review/); see
docs/design/specs/2026-12-22-submersion-review-skill-design.md.

The review agent writes its findings to a JSON result file. This script
turns them into the payload for `POST repos/OWNER/NAME/pulls/N/reviews`:

* one review with event COMMENT, pinned to the reviewed head commit, so it
  cannot land on code that changed after the review;
* an inline comment per finding on a changed line, each starting with its
  weight; findings outside the changed lines go into the review body,
  because GitHub rejects the whole review over one inline comment there.
  With --repo the PR's real diff decides which is which, not the reviewer;
* pre-existing findings and points other reviewers already raised are never
  posted;
* a header line in the style of the Copilot review that names the depth. The
  model is left out; a review run with another model than the skill's own
  choice says "non-default model". --with-model names the model instead, by
  family and version only (for example `opus-<version>`), without the vendor
  prefix of its ID.

Sending is left to the caller (`gh api ... --input <payload>`), so the
skill can show what will be posted and stop on a problem. Every comment is
checked, header included, for text that must not reach GitHub in this
project: tool attribution, local absolute paths and e-mail addresses. The
repository's instruction file is named `CLAUDE.md`, so a reference to that
file is allowed. A bare @name outside code spans (usually a Dart annotation)
is put into a code span instead, so it notifies nobody.

Usage:
  post_review.py RESULT.json [--repo OWNER/NAME] [--only 1,3] [--with-model] [--as-text]

Writes RESULT.payload.json next to the result file. --as-text prints one
Markdown comment to paste by hand instead, for sessions without GitHub
access. Exit code 0 when fine, 1 when a problem was found (the payload is
still written, but must not be sent), 2 when the call itself was wrong, 3 when
the PR's diff could not be read (no payload is written), 4 when there is
nothing to post.
"""

import argparse
import json
import re
import subprocess
import sys
import time
import urllib.parse
from pathlib import Path

# `python -I` leaves the script's own folder out of the import path.
sys.path.insert(0, str(Path(__file__).resolve().parent))
from review_depth import files_from_pr  # noqa: E402

WEIGHTS = ("Critical", "Medium", "Low")
# Tool and vendor names in any case, except the repository's own names that
# contain them: the instruction file CLAUDE.md, the .claude/ folder and the
# CLAUDE_CONFIG_DIR variable. After a dot the name is that folder, unless the
# dot belongs to a host name. Joined to another word it still counts.
FORBIDDEN_NAMES = re.compile(
    r"(((?<!\.)|(?<=[\w-]\.))claude(?!\.md\b|_CONFIG_DIR\b)|(?<![a-z])anthropic|co-authored-by)", re.IGNORECASE
)
# Local absolute paths, which show where and under which name a checkout
# lives, and e-mail addresses. Any drive-letter path, also in its /c/ form,
# but not a quoted regular expression such as `x:\d+`;
# POSIX paths only below folders that hold checkouts, because the app's own
# routes (`/settings/diver-profile/new`) look like paths too. A home folder
# names a person, so it counts wherever it starts (`HOME=/home/x`,
# `file:///home/x`), in either slash style and without anything after the
# name, except CI's /home/runner/. Windows network paths (`\\server\share\x`)
# cover a checkout inside WSL. An image for a pixel density (`icon@2x.png`) and
# a Git remote (`git@host:x`) are no address. An address is one even after
# defuse_mentions() has put its second half into a code span. After a placeholder or a glob
# (`<feature>/data/models`, `**/data/models`) a path is a relative one; only a
# home folder counts even there.
FORBIDDEN_PERSONAL = re.compile(
    r"((?<![\w])[A-Za-z]:(?:/|\\(?![dwsbDWSB](?![\w-])(?![\\/](?![dwsbDWSB](?![\w-]))[\w.-])))[^\s`]*|"
    r"(?<![\w.~-])(?:/mnt|/cygdrive|/export|/usr|/var|/private|/Volumes/[\w.-]+)?(?:/[A-Za-z])?[\\/]{1,2}(?:Users|home)[\\/]{1,2}(?!runner(?![\w-]))\w|"
    r"(?<!\\)\\\\[\w.$-]+\\[\w.$-]+\\\w|"
    r"\b(?!git@)[\w.+-]+`?@(?!\d(?:\.\d)?x\.)[\w-]+`?\.[A-Za-z]{2,}\b)"
)
FORBIDDEN_FOLDER = re.compile(
    r"(?:(?<![\w.:/~}*-])|(?<=file://)|(?<=\w:))/(?:(?:srv|mnt|media|run|opt|var|tmp|data|root|private|Volumes|workspaces?)/[\w.-]|[A-Za-z]/[\w.-]+/)"
)
# `<feature>/data/models` is a relative path, `<code>/tmp/x</code>` is not.
PLACEHOLDER = re.compile(r"<(?!(?:b|i|a|p|em|strong|code|pre|kbd|li|td|th|sub|sup|summary|details|br|div|span)>)[\w -]+>(?=/)")
# A bare @name would notify a GitHub user; Dart annotations look the same.
# Wrapping it in a code span keeps the text and notifies nobody. The
# lookbehind leaves e-mail addresses alone (`+@x` in a diff is a mention),
# the lookahead a pixel density (@2x).
MENTION = re.compile(r"(?:(?<!\w)|(?<![^\W_]_)(?<=_))@(?!\d(?:\.\d)?x\b)([A-Za-z0-9][\w-]*)")
# A fenced block, or an inline span between two equally long runs of backticks.
# An inline span ends with its block, so a stray backtick protects nothing
# beyond the next blank line, list item, heading or quote.
CODE_SPAN = re.compile(
    r"^ {0,3}(?P<fence>`{3,}(?=[^`\n]*\n)|~{3,})[^\n]*\n.*?^ {0,3}(?P=fence)[`~]*[ \t]*$|"
    r"(?<!`)(?P<ticks>`+)(?!`)(?:(?!\n[ \t]*(?:\n|[-*+>]|\d+[.)]|#)).)+?(?<!`)(?P=ticks)(?!`)|"
    r"https?://[^\s<>)]+",  # a link such as medium.com/@name stays whole
    re.DOTALL | re.MULTILINE,
)
REQUIRED = ("head", "model", "depth", "files_changed", "status", "findings")
FINDING_KEYS = ("path", "line", "comment", "example", "weight")
HUNK = re.compile(r"^@@ -\d+(?:,\d+)? \+(\d+)(?:,\d+)? @@")
MAX_TEXT = 65536  # characters GitHub takes in one review or comment
SHA = re.compile(r"[0-9a-f]{40}")
# Model IDs carry the vendor name as a prefix; the header names the model
# by family and version only.
VENDOR_PREFIX = re.compile(r"^[a-z]+-(?=(opus|sonnet|haiku|fable)\b)", re.IGNORECASE)


def model_name(model_id):
    return VENDOR_PREFIX.sub("", str(model_id))


def weight_of(finding):
    """The weight in its canonical spelling, or None."""
    value = str(finding.get("weight") or "").strip().lower()
    for weight in WEIGHTS + ("Pre-existing",):
        if weight.lower() == value:
            return weight
    return None


def severity_of(finding):
    """As /code-review spells it; `pre-existing` and `Pre existing` are the same."""
    return re.sub(r"[\s-]+", "_", str(finding.get("severity") or "").strip().lower())


def defuse_mentions(text):
    """Wrap bare @names in code spans; text already in a code span stays."""
    text = str(text)
    parts, last = [], 0
    for span in CODE_SPAN.finditer(text):
        parts.append(MENTION.sub(r"`@\1`", text[last : span.start()]))
        parts.append(span.group(0))
        last = span.end()
    parts.append(MENTION.sub(r"`@\1`", text[last:]))
    return "".join(parts)


def comment_body(finding):
    head = "**%s**" % weight_of(finding)
    if finding.get("raised"):
        head += " (raised from %s: %s)" % (finding.get("severity") or "unknown", finding["raised"])
    text = _labelled(head, finding["comment"])
    if finding["example"]:
        text += "\n\n" + _labelled("Example", finding["example"])
    return defuse_mentions(text)


def _labelled(label, text):
    """`Label: text`. A code block starts on a line of its own, otherwise it
    is none and its closing fence opens one."""
    text = str(text).lstrip("\n")
    return label + (":\n\n" if text.lstrip().startswith(("```", "~~~")) else ": ") + text


def place_of(finding):
    line = finding.get("line")
    return "`%s%s`" % (finding.get("path"), "" if line is None else ":%s" % line)


def _plural(count, word):
    return "%s %s%s" % (count, word, "" if count == 1 else "s")


def header(result, selected, with_model=False):
    counts = {w: sum(1 for f in selected if weight_of(f) == w) for w in WEIGHTS}
    text = "Automated review · %s · %s (%d Critical, %d Medium, %d Low)" % (
        _plural(result["files_changed"], "changed file"),
        _plural(len(selected), "comment"),
        counts["Critical"],
        counts["Medium"],
        counts["Low"],
    )
    if with_model:
        text += " · model: %s%s" % (
            model_name(result["model"]),
            " (user-selected)" if result.get("model_user_selected") else "",
        )
    elif result.get("model_user_selected"):
        text += " · non-default model"
    text += " · depth: %s%s" % (
        result["depth"],
        " (user-selected)" if result.get("depth_user_selected") else "",
    )
    # The files are listed also when no extra run took place.
    if result.get("xhigh_run") is True and result.get("xhigh_files"):
        text += ", plus an xhigh run on the whole change (%s)" % _plural(len(result["xhigh_files"]), "risk-flagged file")
    # Posted only after the user agreed; readers must see it too.
    if result.get("status", "ok") != "ok":
        text += " · incomplete review"
    return text


def right_lines(patch):
    """The lines of the new file an inline comment can sit on: added and
    context lines inside a hunk."""
    lines, current = set(), None
    # Not splitlines(): it also breaks at a form feed or U+2028 inside a line.
    for row in (patch if isinstance(patch, str) else "").split("\n"):
        hunk = HUNK.match(row)
        if hunk:
            current = int(hunk.group(1))
        elif current is not None and row[:1] in ("+", " "):
            lines.add(current)
            current += 1
    return lines


def diff_lines_of(files):
    return {f["filename"]: right_lines(f.get("patch")) for f in files if isinstance(f, dict) and f.get("filename")}


def read_diff_lines(repo, number):
    """The PR's commentable lines by path, or None when they cannot be read.
    One retry, because GitHub answers with a passing 502 now and then."""
    for attempt in (1, 2):
        try:
            files, truncated = files_from_pr(number, repo)
            if truncated:
                print("PR diff incomplete, no payload built: GitHub lists only part of the files")
                return None
            return diff_lines_of(files)
        except (OSError, subprocess.CalledProcessError, ValueError) as error:
            detail = (getattr(error, "stderr", None) or str(error)).strip()
        if attempt == 1:
            time.sleep(2)
    print("PR diff not readable, no payload built: %s" % detail)
    return None


def is_inline(finding, diff_lines):
    path, line = finding.get("path"), finding.get("line")
    if not isinstance(path, str) or not isinstance(line, int):
        return False
    if diff_lines is None:
        return bool(finding.get("in_diff"))
    return line in diff_lines.get(path, ())


def build(result, only=None, with_model=False, diff_lines=None):
    findings = result.get("findings")
    if not isinstance(findings, list):
        raise ValueError("result file has no list of findings")
    selected, inline, outside, repeated = [], [], [], []
    for number, finding in enumerate(findings, 1):
        # A bug that was there before stays out, whatever weight it was given.
        if weight_of(finding) not in WEIGHTS or severity_of(finding) == "pre_existing":
            continue
        # Named also with --only, or a review sent in groups would lose it.
        if finding.get("already_reported"):
            repeated.append(finding)
            continue
        if only is not None and number not in only:
            continue
        selected.append(finding)
        body = comment_body(finding)
        if is_inline(finding, diff_lines):
            inline.append(
                {"path": finding["path"], "line": finding["line"], "side": "RIGHT", "body": body}
            )
        else:
            # Indented, so the example stays part of the list item.
            outside.append("- %s: %s" % (place_of(finding), body.replace("\n", "\n  ")))
    head = header(result, selected, with_model) if selected else ""
    body = head
    if outside:
        body += "\n\nFindings outside the changed lines:\n\n" + "\n\n".join(outside)
    # Named in one line, so a point whose thread was closed without a fix does
    # not vanish from the count.
    note = ""
    if repeated:
        note = "Already reported in an earlier comment and still in the code: %s" % ", ".join(
            # A wrong path must not hold back the findings that are fine.
            "%s (%s)" % ("a place without a valid path" if relative_path_problems([f]) else place_of(f), weight_of(f))
            for f in repeated
        )
    if selected and note:
        body += "\n\n" + note
    return {
        "selected": selected,
        "inline": inline,
        "outside": outside,
        "repeated": repeated,
        "note": note,
        "header": head,
        "body": body,
    }


def problems(texts):
    found = []
    for text in texts:
        relative = PLACEHOLDER.sub("{}", text)
        checks = [(FORBIDDEN_NAMES, text), (FORBIDDEN_PERSONAL, text), (FORBIDDEN_FOLDER, relative)]
        decoded = urllib.parse.unquote(text)  # file:///c%3A/Users/...
        if decoded != text:
            relative = PLACEHOLDER.sub("{}", decoded)
            checks += [(FORBIDDEN_NAMES, decoded), (FORBIDDEN_PERSONAL, decoded), (FORBIDDEN_FOLDER, relative)]
        for pattern, checked in checks:
            for match in pattern.finditer(checked):
                found.append("forbidden text %r in: %s" % (match.group(0), text[:60]))
    return found


def missing_keys(result):
    """What the result file lacks, so a broken file fails with a message."""
    missing = [k for k in REQUIRED if k not in result]
    if "findings" in result and not isinstance(result["findings"], list):
        missing.append("findings is not a list")
    findings = result.get("findings") if isinstance(result.get("findings"), list) else []
    for number, finding in enumerate(findings, 1):
        if not isinstance(finding, dict):
            missing.append("finding %d is not an object" % number)
            continue
        missing.extend("finding %d: %s" % (number, k) for k in FINDING_KEYS if k not in finding)
        # A weight this script does not know would drop the finding silently.
        if "weight" in finding and weight_of(finding) is None:
            missing.append("finding %d: unknown weight %r" % (number, finding["weight"]))
        if "comment" in finding and not (isinstance(finding["comment"], str) and finding["comment"].strip()):
            missing.append("finding %d: no comment" % number)
        if severity_of(finding) not in ("", "important", "nit", "pre_existing"):
            missing.append("finding %d: unknown severity %r" % (number, finding["severity"]))
        line = finding.get("line")
        if line is not None and (isinstance(line, bool) or not isinstance(line, int)):
            missing.append("finding %d: line is not a whole number: %r" % (number, line))
        if finding.get("already_reported") not in (None, True, False):
            missing.append("finding %d: already_reported is not true or false" % number)
    return missing


def normal_path(path):
    """`lib\\a.dart` and `./lib/a.dart` as GitHub spells them: `lib/a.dart`.
    Anything that is not text stays, for relative_path_problems()."""
    if not isinstance(path, str):
        return path
    path = path.strip().replace("\\", "/")
    while path.startswith("./"):
        path = path[2:]
    return path


def relative_path_problems(findings):
    """GitHub needs repository-relative paths, and an absolute one would show
    where the reviewer's checkout lives."""
    found = []
    for number, finding in enumerate(findings, 1):
        path = normal_path(finding.get("path"))
        if (
            not isinstance(path, str)
            or re.match(r"^[A-Za-z]:", path)
            or any(part in ("", ".", "..") for part in path.split("/"))
        ):
            # Its number in the result file, where others may have been left out.
            number = finding.get("number", number)
            found.append("finding %d: path is not repository-relative: %r" % (number, finding.get("path")))
    return found


def as_text(built):
    parts = [built["header"]]
    for finding in built["selected"]:
        parts.append("%s\n\n%s" % (place_of(finding), comment_body(finding)))
    if built["note"]:
        parts.append(built["note"])
    return "\n\n---\n\n".join(parts)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("result")
    parser.add_argument("--repo", help="OWNER/NAME; checks the lines against the PR's diff")
    parser.add_argument("--only", help="comma-separated finding numbers")
    parser.add_argument("--with-model", action="store_true", help="name the model in the header")
    parser.add_argument("--as-text", action="store_true")
    args = parser.parse_args(argv)

    path = Path(args.result)
    try:
        result = json.loads(path.read_text(encoding="utf-8-sig"))
    except (OSError, ValueError) as error:
        print("PROBLEM: result file unreadable: %s" % error)
        return 1
    if not isinstance(result, dict) or missing_keys(result):
        print("PROBLEM: result file incomplete: %s" % (missing_keys(result) if isinstance(result, dict) else "not an object"))
        return 1
    result["findings"] = [
        dict(f, path=normal_path(f["path"]), number=n) for n, f in enumerate(result["findings"], 1)
    ]
    only = None
    if args.only is not None:
        try:
            only = {int(x) for x in args.only.split(",")}
        except ValueError:
            parser.error("--only takes finding numbers separated by commas, such as 1,3")
        unknown = sorted(only - set(range(1, len(result["findings"]) + 1)))
        if unknown:
            parser.error("--only names findings that do not exist: %s" % ", ".join(map(str, unknown)))
    diff_lines = None
    if args.repo and not args.as_text:
        if not result.get("pr"):
            print("PROBLEM: result file incomplete: pr")
            return 1
        diff_lines = read_diff_lines(args.repo, result.get("pr"))
        if diff_lines is None:
            return 3
    built = build(result, only, with_model=args.with_model, diff_lines=diff_lines)
    if not built["selected"]:
        print("Nothing to post.")
        if built["note"]:
            print(built["note"])
        return 4
    if not SHA.fullmatch(str(result.get("head", ""))):
        print("PROBLEM: head is not a full commit SHA: %r" % result.get("head"))
        return 1
    found = relative_path_problems(built["selected"]) + problems(
        [built["body"]] + [c["body"] for c in built["inline"]] + [str(c["path"]) for c in built["inline"]]
    )
    texts = [as_text(built)] if args.as_text else [built["body"]] + [c["body"] for c in built["inline"]]
    if max(map(len, texts)) > MAX_TEXT:
        found.append(
            "text of %d characters, GitHub takes %d: split the findings with --only" % (max(map(len, texts)), MAX_TEXT)
        )

    if args.as_text:
        # Text with a problem is not handed out for pasting either.
        for problem in found:
            print("PROBLEM:", problem)
        if found:
            return 1
        print(as_text(built))
        return 0

    payload = {
        "commit_id": result["head"],
        "event": "COMMENT",
        "body": built["body"],
        "comments": built["inline"],
    }
    target = path.with_suffix(".payload.json")
    target.write_text(json.dumps(payload, indent=2), encoding="utf-8")
    print("Payload:", target)
    print("Header:", built["header"])
    print("Inline: %d, in the review body: %d" % (len(built["inline"]), len(built["outside"])))
    if diff_lines is not None:
        # Fine for a caller the PR breaks, but a misspelt path ends up here too.
        for path in sorted({f["path"] for f in built["selected"] if isinstance(f["path"], str)} - set(diff_lines)):
            print("Note: not a file of this PR: %s" % path)
    for problem in found:
        print("PROBLEM:", problem)
    return 1 if found else 0


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8", errors="backslashreplace")
    sys.exit(main())
