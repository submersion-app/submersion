#!/usr/bin/env python3
"""Report when the contract files shared with the catalogue repositories drift.

The app and the repositories that build two of its datasets,
submersion-app/equipment-catalogue and submersion-app/firmware-catalogue, each
keep a copy of the same contract files: a sample of the format, the attribute
keys an equipment type may carry, and the list of equipment type names. The
copies are made by hand (issue #6350).

The app changes first, so an app pull request is rightly ahead of the
catalogue until the catalogue copies the change. This check therefore runs on
a schedule and writes an issue; it does not fail pull requests. It compares:

- the two sample files, byte for byte;
- the attribute keys, as JSON, so formatting does not count;
- the names in `enum EquipmentType`, as a set, with the schema of each
  catalogue.

The catalogue side is read from each public repository's main branch over
plain HTTPS with no credential. A file that cannot be fetched or read ends the
run with an error and nothing written: it is never reported as drift.

Run from anywhere; the report and the workflow outputs are optional::

    python3 scripts/datasets/catalogue_contracts/catalogue_contract_drift.py \
      --issues /tmp/open-issues.json \
      --report /tmp/contract-drift-report.md \
      --github-output "$GITHUB_OUTPUT"
"""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
from dataclasses import dataclass
from datetime import UTC, datetime
from difflib import SequenceMatcher
from http.client import HTTPException
from pathlib import Path
from typing import Callable, Iterable
from urllib.request import Request, urlopen


RAW_URL = "https://raw.githubusercontent.com/submersion-app/{repo}/main/{path}"
BLOB_URL = "https://github.com/submersion-app/{repo}/blob/main/{path}"
WORKFLOW_URL = (
    "https://github.com/submersion-app/submersion/actions/workflows/"
    "catalogue-contract-drift.yml"
)
USER_AGENT = "catalogue-contract-drift/1.0"
APP_ENUM_PATH = "lib/core/constants/app_enums.dart"
STATE_MARKER = "contract-drift-state:"
_STATE = re.compile(r"<!--\s*" + re.escape(STATE_MARKER) + r"\s*(\{.*?\})\s*-->")
# An issue body holds 65536 characters. Two files that share nothing would
# otherwise list every value of both.
MAX_LISTED = 50
MAX_VALUE_CHARS = 60

# Which side has something the other lacks. A value that differs on both
# sides says nothing about which one moved.
APP, CATALOGUE, UNCLEAR = "app", "catalogue", "unclear"
_AHEAD_LABEL = {APP: "App ahead", CATALOGUE: "Catalogue ahead", UNCLEAR: "Side unclear"}

BYTES, JSON, TYPES = "bytes", "json", "equipment-types"


@dataclass(frozen=True)
class Difference:
    detail: str
    ahead: str


@dataclass(frozen=True)
class Contract:
    key: str
    title: str
    kind: str
    app_path: str
    repo: str
    catalogue_path: str

    @property
    def url(self) -> str:
        return RAW_URL.format(repo=self.repo, path=self.catalogue_path)


@dataclass(frozen=True)
class Finding:
    contract: Contract
    differences: tuple[Difference, ...]


CONTRACTS = (
    Contract(
        "equipment-sample",
        "Equipment catalogue sample",
        BYTES,
        "test/fixtures/equipment_catalogue/sample.json",
        "equipment-catalogue",
        "schema/sample.json",
    ),
    Contract(
        "equipment-attribute-keys",
        "Equipment attribute keys",
        JSON,
        "test/fixtures/equipment_catalogue/attribute-keys.json",
        "equipment-catalogue",
        "schema/attribute-keys.json",
    ),
    Contract(
        "firmware-sample",
        "Firmware catalogue sample",
        BYTES,
        "test/fixtures/firmware_catalogue/sample.json",
        "firmware-catalogue",
        "schema/sample.json",
    ),
    Contract(
        "equipment-types-equipment",
        "Equipment type names (equipment catalogue)",
        TYPES,
        APP_ENUM_PATH,
        "equipment-catalogue",
        "schema/format-1.schema.json",
    ),
    Contract(
        "equipment-types-firmware",
        "Equipment type names (firmware catalogue)",
        TYPES,
        APP_ENUM_PATH,
        "firmware-catalogue",
        "schema/format-1.schema.json",
    ),
)


# Comments and string literals, in the order they start: a comment that holds
# an apostrophe is taken whole before the apostrophe can open a string. Triple
# quotes come before single ones, and a raw string has no escapes, so its
# backslash does not hide the closing quote.
_DART_NOISE = re.compile(
    r"//[^\n]*|/\*.*?\*/"
    r"|(?<![\w$])r?'''.*?'''|(?<![\w$])r?\"\"\".*?\"\"\""
    r"|(?<![\w$])r'[^'\n]*'|(?<![\w$])r\"[^\"\n]*\""
    r"|'(?:\\.|[^'\\])*'|\"(?:\\.|[^\"\\])*\"",
    re.DOTALL,
)
_ENUM_START = re.compile(r"\benum\s+EquipmentType\b[^{;]*\{")
_ARGUMENTS = re.compile(r"\([^()]*\)")
_NAME = re.compile(r"[A-Za-z_]\w*")


def equipment_type_names(dart_source: str) -> list[str]:
    """Return the value names of `enum EquipmentType`, in source order.

    Raises ValueError when the enum is missing or a member is not a plain
    name: a list read wrongly would be reported as drift.
    """
    code = _DART_NOISE.sub(lambda match: " " if match.group()[0] == "/" else "''", dart_source)
    start = _ENUM_START.search(code)
    if start is None:
        raise ValueError("it has no enum EquipmentType")
    # The values end at the first semicolon, or at the closing brace of an
    # enum that has no members after them.
    values = re.split(r"[;}]", code[start.end() :], maxsplit=1)[0]
    while _ARGUMENTS.search(values):
        values = _ARGUMENTS.sub("", values)
    names = [name.strip() for name in values.split(",") if name.strip()]
    for name in names:
        if not _NAME.fullmatch(name):
            raise ValueError(f"cannot read the enum EquipmentType member {name!r}")
    if not names:
        raise ValueError("its enum EquipmentType has no values")
    return names


def schema_equipment_types(schema_text: str) -> list[str]:
    """Return `$defs.equipmentType.enum` of a catalogue schema, or raise ValueError."""
    schema = json.loads(schema_text)
    try:
        names = schema["$defs"]["equipmentType"]["enum"]
    except (KeyError, TypeError) as error:
        raise ValueError("it has no $defs.equipmentType.enum") from error
    if not isinstance(names, list) or not names:
        raise ValueError("its $defs.equipmentType.enum is not a list of names")
    if not all(isinstance(name, str) for name in names):
        raise ValueError("its $defs.equipmentType.enum holds a value that is not a name")
    return names


def _code(text: str) -> str:
    """Put text read from a file in a code span it cannot leave.

    The report becomes an issue body. Past a backtick the rest of a value
    would be read as markdown, where an @name notifies that person.
    """
    # An empty code span is no span at all: the backticks would show.
    return "`" + (re.sub(r"\s", " ", text).replace("`", "'") or '""') + "`"


def compare_names(app: Iterable[str], catalogue: Iterable[str]) -> list[Difference]:
    """Compare two lists of names as sets; the order of a list is not a contract."""
    # dict.fromkeys: a name listed twice is still one name.
    app, catalogue = list(dict.fromkeys(app)), list(dict.fromkeys(catalogue))
    return [
        *(
            Difference(f"{_code(name)} is only in the app", APP)
            for name in app
            if name not in catalogue
        ),
        *(
            Difference(f"{_code(name)} is only in the catalogue", CATALOGUE)
            for name in catalogue
            if name not in app
        ),
    ]


def _digest(payload: bytes) -> str:
    return hashlib.sha256(payload).hexdigest()[:8]


def _shown(value: object) -> str:
    """Show a value, cut when long.

    A cut value carries its length and a digest: two long values that open
    alike must still read differently, and a later change to one of them
    must change the text the fingerprint is made from.
    """
    text = json.dumps(value, ensure_ascii=False)
    if len(text) <= MAX_VALUE_CHARS:
        return _code(text)
    cut = _code(text[:MAX_VALUE_CHARS] + "...")
    return f"{cut} ({len(text)} characters, sha256 {_digest(text.encode('utf-8'))})"


def _where(path: str) -> str:
    return _code(path) if path else "the whole file"


_PLAIN_KEY = re.compile(r"[^\s.\[\]]+")


def _child(path: str, key: str) -> str:
    """Return the path of a key under `path`.

    A key that is empty, or holds a dot, a bracket or a space, is written
    as `["key"]`: joined with a dot, an empty key at the top would read as
    the whole file and `a.b` as a key one level down.
    """
    if not _PLAIN_KEY.fullmatch(key):
        return f"{path}[{json.dumps(key, ensure_ascii=False)}]"
    return f"{path}.{key}" if path else key


def _is_plain(values: list[object]) -> bool:
    return not any(isinstance(value, (dict, list)) for value in values)


def _compare_plain_lists(app: list[object], catalogue: list[object], where: str) -> list[Difference]:
    # Compared by their JSON text: True and 1 are equal in Python, not in JSON.
    app_texts = [json.dumps(value) for value in app]
    catalogue_texts = [json.dumps(value) for value in catalogue]
    if app_texts == catalogue_texts:
        return []
    added = [
        *(
            Difference(f"{where} has {_shown(value)} only in the app", APP)
            for value, text in zip(app, app_texts)
            if text not in catalogue_texts
        ),
        *(
            Difference(f"{where} has {_shown(value)} only in the catalogue", CATALOGUE)
            for value, text in zip(catalogue, catalogue_texts)
            if text not in app_texts
        ),
    ]
    # The values both sides hold are compared as well: an added value must
    # not hide that the rest stand in another order.
    shared_app = [text for text in app_texts if text in catalogue_texts]
    shared_catalogue = [text for text in catalogue_texts if text in app_texts]
    if shared_app == shared_catalogue:
        return added
    shared = "the values both sides have" if added else "the same values"
    how = (
        "in another order"
        if sorted(shared_app) == sorted(shared_catalogue)
        else "a different number of times"
    )
    return [*added, Difference(f"{where} holds {shared} {how}", UNCLEAR)]


def _positions(texts: list[str], stretches: Iterable[range]) -> dict[str, list[int]]:
    """Return where each text stands within the stretches, in ascending order."""
    loose = [index for stretch in stretches for index in stretch]
    return {
        text: [index for index in loose if texts[index] == text]
        for text in {texts[index] for index in loose}
    }


def _compare_item_lists(app: list[object], catalogue: list[object], path: str) -> list[Difference]:
    """Compare two lists that hold objects, lining up the items they share.

    Paired by position alone, one item added at the front would make every
    later item look changed and the last one look new. Positions in the
    paths are the app's, except for an item only the catalogue has.
    """
    # sort_keys: the order of an object's keys does not make it another item.
    app_texts = [json.dumps(item, sort_keys=True) for item in app]
    catalogue_texts = [json.dumps(item, sort_keys=True) for item in catalogue]
    matcher = SequenceMatcher(None, app_texts, catalogue_texts, autojunk=False)
    # The stretches with no partner on the other side, as positions.
    stretches = [
        (range(app_from, app_to), range(catalogue_from, catalogue_to))
        for tag, app_from, app_to, catalogue_from, catalogue_to in matcher.get_opcodes()
        if tag != "equal"
    ]
    # An item with no partner where it stands may stand elsewhere on the
    # other side. That is one item that moved, not one added on each side,
    # so it is taken out before anything is called new. Equal items are
    # paired in order: the first loose one here with the first loose one there.
    app_loose = _positions(app_texts, [app_stretch for app_stretch, _ in stretches])
    catalogue_loose = _positions(catalogue_texts, [stretch for _, stretch in stretches])
    moved = {
        app_index: catalogue_index
        for item, app_indices in app_loose.items()
        for app_index, catalogue_index in zip(app_indices, catalogue_loose.get(item, []))
    }
    moved_to = set(moved.values())

    differences: list[Difference] = []
    for app_stretch, catalogue_stretch in stretches:
        differences.extend(
            Difference(
                f"{_code(f'{path}[{index}]')} is at {_code(f'{path}[{moved[index]}]')} "
                "in the catalogue",
                UNCLEAR,
            )
            for index in app_stretch
            if index in moved
        )
        # What is left differs on both sides: its items are paired in order
        # as changed ones, and the longer side's extra items are new.
        app_left = [index for index in app_stretch if index not in moved]
        catalogue_left = [index for index in catalogue_stretch if index not in moved_to]
        for app_index, catalogue_index in zip(app_left, catalogue_left):
            differences.extend(
                compare_json(app[app_index], catalogue[catalogue_index], f"{path}[{app_index}]")
            )
        paired = min(len(app_left), len(catalogue_left))
        differences.extend(
            Difference(f"{_code(f'{path}[{index}]')} is only in the app", APP)
            for index in app_left[paired:]
        )
        differences.extend(
            Difference(f"{_code(f'{path}[{index}]')} is only in the catalogue", CATALOGUE)
            for index in catalogue_left[paired:]
        )
    return differences


def compare_json(app: object, catalogue: object, path: str = "") -> list[Difference]:
    """Name every difference between two JSON values by its path.

    Something one side has and the other lacks puts that side ahead. A value
    present on both sides and different is reported with no side.
    """
    if isinstance(app, dict) and isinstance(catalogue, dict):
        differences: list[Difference] = []
        for key, value in app.items():
            child = _child(path, key)
            if key in catalogue:
                differences.extend(compare_json(value, catalogue[key], child))
            else:
                differences.append(Difference(f"{_code(child)} is only in the app", APP))
        differences.extend(
            Difference(f"{_code(_child(path, key))} is only in the catalogue", CATALOGUE)
            for key in catalogue
            if key not in app
        )
        return differences
    if isinstance(app, list) and isinstance(catalogue, list):
        if _is_plain(app) and _is_plain(catalogue):
            return _compare_plain_lists(app, catalogue, _where(path))
        return _compare_item_lists(app, catalogue, path)
    if json.dumps(app) == json.dumps(catalogue):
        return []
    return [
        Difference(
            f"{_where(path)} is {_shown(app)} in the app and {_shown(catalogue)} in the catalogue",
            UNCLEAR,
        )
    ]


def _text(payload: bytes) -> str:
    """Decode a file, with or without a byte order mark.

    Refused, a mark would make a file unreadable, and the run would fail
    every week over a sample that simply differs by three bytes.
    """
    return payload.decode("utf-8-sig")


def _json(payload: bytes) -> object:
    return json.loads(_text(payload))


def compare_bytes(app: bytes, catalogue: bytes) -> list[Difference]:
    """Compare two JSON files byte for byte, naming the values that differ.

    Raises ValueError when the files differ and one is not JSON: that is a
    file that could not be read, not a contract that moved.
    """
    if app == catalogue:
        return []
    return compare_json(_json(app), _json(catalogue)) or [
        Difference(
            "the files hold the same JSON but differ byte for byte (whitespace, key "
            "order, line endings or a byte order mark; sha256 "
            f"{_digest(app)} in the app and {_digest(catalogue)} in the catalogue)",
            UNCLEAR,
        )
    ]


def _json_file(payload: bytes) -> bytes:
    """Return the bytes of a JSON file as they are, or raise ValueError.

    A sample is compared byte for byte, but only once both sides are known
    to be samples: an error page answered with status 200 must end the run,
    not be reported as a sample that differs.
    """
    _json(payload)
    return payload


# How each kind of contract reads the app's side and the catalogue's side, and
# how it compares what it read.
_KINDS: dict[str, tuple[Callable, Callable, Callable]] = {
    BYTES: (_json_file, _json_file, compare_bytes),
    JSON: (_json, _json, compare_json),
    TYPES: (
        lambda payload: equipment_type_names(_text(payload)),
        lambda payload: schema_equipment_types(_text(payload)),
        compare_names,
    ),
}


def _read(parse: Callable, payload: bytes, where: str) -> object:
    try:
        return parse(payload)
    except ValueError as error:
        raise RuntimeError(f"cannot read {where}: {error}") from error


def check(
    read_app: Callable[[str], bytes], fetch: Callable[[str], bytes]
) -> list[Finding]:
    """Compare every contract and return one finding each, in step or not.

    `read_app` takes a repository path and `fetch` a URL. Either may raise
    RuntimeError, and so does a file that cannot be read as what it should
    be; nothing is returned then, so no difference is ever made up.
    """
    findings = []
    for contract in CONTRACTS:
        parse_app, parse_catalogue, compare = _KINDS[contract.kind]
        app = _read(parse_app, read_app(contract.app_path), contract.app_path)
        catalogue = _read(parse_catalogue, fetch(contract.url), contract.url)
        findings.append(Finding(contract, tuple(compare(app, catalogue))))
    return findings


def fingerprint(findings: Iterable[Finding]) -> str:
    """Identify a set of differences, so a later run can tell whether it moved."""
    # Sorted: differences are found in the order of a file's keys, and a
    # file whose keys were only reordered has not drifted any further.
    drifted = [
        [finding.contract.key, sorted([item.detail, item.ahead] for item in finding.differences)]
        for finding in findings
        if finding.differences
    ]
    return hashlib.sha256(json.dumps(drifted, sort_keys=True).encode("utf-8")).hexdigest()


def previous_fingerprint(body: str) -> str | None:
    """Return the fingerprint saved in an issue body, or None when it holds none."""
    match = _STATE.search(body)
    try:
        saved = json.loads(match.group(1) if match else "").get("fingerprint")
    except ValueError:
        return None
    return saved if isinstance(saved, str) else None


def watch_issues(issues: Iterable[dict[str, object]]) -> list[dict[str, object]]:
    """Return the issues this check wrote, in the order given (newest first).

    The label alone does not say who wrote an issue, and the workflow replaces
    the body of the one it keeps, so only a body holding the state counts. A
    pull request never does: the list of a repository's issues holds those
    too, and one that quotes the report must not be rewritten or closed.
    """
    return [
        issue
        for issue in issues
        if "pull_request" not in issue and _STATE.search(str(issue.get("body") or ""))
    ]


def _pair(contract: Contract) -> str:
    link = BLOB_URL.format(repo=contract.repo, path=contract.catalogue_path)
    what = ("`enum EquipmentType` in ", "`$defs.equipmentType.enum` in ")
    app_what, catalogue_what = what if contract.kind == TYPES else ("", "")
    return (
        f"{app_what}`{contract.app_path}` against {catalogue_what}"
        f"[`{contract.catalogue_path}`]({link}) of submersion-app/{contract.repo}"
    )


def render_report(findings: Iterable[Finding], checked_at: str) -> str:
    """Render the issue body, or a short note when nothing differs."""
    findings = list(findings)
    state = json.dumps({"fingerprint": fingerprint(findings)}, separators=(",", ":"))
    in_step = [f"- {_pair(finding.contract)}" for finding in findings if not finding.differences]
    last_checked = f"Last checked: `{checked_at}`."
    if len(in_step) == len(findings):
        return "\n".join(
            [
                f"<!-- {STATE_MARKER} {state} -->",
                "# Catalogue contracts in step",
                "",
                "The check compared the contract files the app shares with the "
                "catalogue repositories and found no differences.",
                "",
                "## In step",
                "",
                *in_step,
                "",
                last_checked,
                "",
            ]
        )
    lines = [
        f"<!-- {STATE_MARKER} {state} -->",
        "# Catalogue contract drift",
        "",
        "The weekly check compared the contract files the app shares with the "
        "catalogue repositories and found that they no longer match. The app "
        "changes first, so a catalogue that has yet to copy a change is the "
        "usual cause.",
        "",
        "## Out of step",
    ]
    for finding in findings:
        if not finding.differences:
            continue
        lines.extend(["", f"### {finding.contract.title}", "", _pair(finding.contract) + ".", ""])
        lines.extend(
            f"- {_AHEAD_LABEL[item.ahead]}: {item.detail}"
            for item in finding.differences[:MAX_LISTED]
        )
        hidden = len(finding.differences) - MAX_LISTED
        if hidden > 0:
            lines.extend(["", f"The first {MAX_LISTED} are listed, and {hidden} more are not."])
    lines.extend(["", "## In step", "", *(in_step or ["None."])])
    lines.extend(
        [
            "",
            "## What to do",
            "",
            "- **App ahead:** copy the app's side into the catalogue repository "
            "and merge it there.",
            "- **Catalogue ahead:** the catalogue has something the app lacks. "
            "Find out whether the app dropped it or the catalogue was edited "
            "on its own, then bring the two together.",
            "- **Side unclear:** both sides have it, but not alike: a value that "
            "differs, another order or position, or the same JSON in other bytes. "
            "The files alone do not say which side moved; compare the history of each.",
            "",
            f"The [weekly workflow]({WORKFLOW_URL}) rewrites this issue while the "
            "files differ and closes it once they match again.",
            "",
            last_checked,
        ]
    )
    return "\n".join(lines) + "\n"


def fetch(url: str) -> bytes:
    request = Request(url, headers={"User-Agent": USER_AGENT})
    try:
        with urlopen(request, timeout=30) as response:  # noqa: S310
            payload = response.read()
    # HTTPError, URLError, TimeoutError and a reset connection are all OSError.
    except (OSError, HTTPException) as error:
        raise RuntimeError(f"could not fetch {url}: {error}") from error
    if not payload:
        # None of these files is empty. Compared as it is, an empty answer
        # would be reported as a file that differs.
        raise RuntimeError(f"could not fetch {url}: the response was empty")
    return payload


def parse_args(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--root", type=Path, default=Path(__file__).resolve().parents[3])
    parser.add_argument("--issues", type=Path, help="JSON list of open issues (number, body)")
    parser.add_argument(
        "--report", type=Path, help="where to write the report (the issue body when files differ)"
    )
    parser.add_argument("--github-output", type=Path, help="file to add the step outputs to")
    return parser.parse_args(argv)


def _say(line: str) -> None:
    """Print a line, escaping what the stream cannot encode.

    The differences keep the characters of the files. Piped or redirected on
    Windows, stdout is the locale's code page, and a run whose comparison
    succeeded would end in a traceback over one such character.
    """
    encoding = getattr(sys.stdout, "encoding", None) or "utf-8"
    print(line.encode(encoding, "backslashreplace").decode(encoding))


def main(argv: list[str] | None = None) -> int:
    args = parse_args(sys.argv[1:] if argv is None else argv)

    def read_app(path: str) -> bytes:
        try:
            return args.root.joinpath(*path.split("/")).read_bytes()
        except OSError as error:
            raise RuntimeError(f"cannot read {path}: {error}") from error

    try:
        findings = check(read_app, fetch)
    except RuntimeError as error:
        print(
            f"::error::{error}. Nothing was compared, so this is not reported as drift.",
            file=sys.stderr,
        )
        return 1

    issues = json.loads(args.issues.read_text(encoding="utf-8")) if args.issues else []
    # One issue is kept: the newest. Older ones of its own are named so the
    # workflow can close them; nothing else would update them.
    issue, *older = watch_issues(issues) or [None]
    known = (
        fingerprint([]) if issue is None else previous_fingerprint(str(issue.get("body") or ""))
    )
    drift = any(finding.differences for finding in findings)
    outputs = [
        f"drift={str(drift).lower()}",
        f"changed={str(fingerprint(findings) != known).lower()}",
        f"issue={'' if issue is None else issue['number']}",
        "older=" + " ".join(str(other["number"]) for other in older),
    ]
    # Written in step or not: a report left from an earlier run would go on
    # listing differences this run did not find.
    if args.report:
        checked_at = datetime.now(UTC).replace(microsecond=0).isoformat().replace("+00:00", "Z")
        args.report.write_text(render_report(findings, checked_at), encoding="utf-8")
    if args.github_output:
        with args.github_output.open("a", encoding="utf-8") as output:
            output.write("\n".join(outputs) + "\n")
    print("\n".join(outputs))
    for finding in findings:
        for item in finding.differences:
            _say(f"{finding.contract.key}: {item.detail} ({_AHEAD_LABEL[item.ahead]})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
