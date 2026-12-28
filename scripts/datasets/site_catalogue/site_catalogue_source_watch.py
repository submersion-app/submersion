#!/usr/bin/env python3
"""Detect changes to the OpenCaves source used by the catalogue.

The site-catalogue repository owns the researched records and their review
process. This small watcher does not copy source text into the app. It keeps a
stable fingerprint of the public catalogue page so a maintainer gets one
review issue when OpenCaves changes, after which the normal
site-catalogue release intake can take the approved result into the app.

The page lists cave names, system names and counts only. Access status,
position and depth are on each cave's own page, which is not watched, so a
cave that closes or moves raises no alert.

Run from the repository root with::

    python3 scripts/datasets/site_catalogue/site_catalogue_source_watch.py \
      --previous-body /tmp/previous-issue.md \
      --report /tmp/source-watch-report.md \
      --output /tmp/source-watch.json
"""

from __future__ import annotations

import argparse
import hashlib
import html
import json
import re
import sys
from dataclasses import dataclass
from datetime import UTC, datetime
from html.parser import HTMLParser
from pathlib import Path
from typing import Iterable
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen


SOURCES = (("opencaves", "OpenCaves cave catalogue", "https://opencaves.org/caves"),)
USER_AGENT = "dive-site-harvester/1.0"
STATE_MARKER = "source-watch-state:"
_STATE_START = re.compile(r"<!--\s*" + re.escape(STATE_MARKER))
INTAKE_WORKFLOW = (
    "https://github.com/submersion-app/submersion/actions/workflows/"
    "site-catalogue-release.yml"
)
# A page shorter than this share of its last length is taken for an outage
# or an error page served with status 200, not for a new catalogue.
MIN_SHARE_OF_LAST_LENGTH = 0.5


class _VisibleText(HTMLParser):
    """Extract visible page text while ignoring executable/style content."""

    _ignored = {"script", "style", "noscript", "template", "svg"}

    def __init__(self) -> None:
        super().__init__(convert_charrefs=True)
        self._ignored_depth = 0
        self.parts: list[str] = []

    def handle_starttag(self, tag: str, attrs: list[tuple[str, str | None]]) -> None:
        if tag.lower() in self._ignored:
            self._ignored_depth += 1

    def handle_endtag(self, tag: str) -> None:
        if tag.lower() in self._ignored and self._ignored_depth:
            self._ignored_depth -= 1

    def handle_data(self, data: str) -> None:
        if not self._ignored_depth:
            self.parts.append(data)


def visible_text(document: str) -> str:
    parser = _VisibleText()
    parser.feed(document)
    parser.close()
    return " ".join(html.unescape(" ".join(parser.parts)).split())


def content_hash(document: str) -> str:
    normalized = visible_text(document).encode("utf-8")
    return hashlib.sha256(normalized).hexdigest()


def fetch(url: str) -> str:
    request = Request(url, headers={"User-Agent": USER_AGENT})
    try:
        with urlopen(request, timeout=30) as response:  # noqa: S310
            return response.read().decode(response.headers.get_content_charset() or "utf-8")
    except (HTTPError, URLError, TimeoutError, UnicodeError) as error:
        raise RuntimeError(f"could not fetch {url}: {error}") from error


def make_snapshot(documents: dict[str, str], checked_at: str) -> dict[str, object]:
    sources = []
    for key, name, url in SOURCES:
        document = documents[key]
        sources.append(
            {
                "key": key,
                "name": name,
                "url": url,
                "sha256": content_hash(document),
                "visible_chars": len(visible_text(document)),
            }
        )
    return {"checked_at": checked_at, "sources": sources}


def watch_issue(issues: Iterable[dict[str, object]]) -> dict[str, object] | None:
    """Return the first (newest) issue this watcher wrote, or None.

    The label alone does not say who wrote an issue, and the workflow replaces
    the body of the one it is given, so only a body holding the state counts.
    """
    return next(
        (issue for issue in issues if _STATE_START.search(str(issue.get("body") or ""))),
        None,
    )


def _require_state_shape(state: object) -> None:
    """Raise ValueError unless every saved source has a key, a hash and a length.

    A length of 0 is allowed: it is how a maintainer accepts a shorter page.
    """
    sources = state.get("sources") if isinstance(state, dict) else None
    if not isinstance(sources, list) or not sources:
        raise ValueError("it lists no sources")
    for source in sources:
        if not isinstance(source, dict):
            raise ValueError("a source is not an object")
        for field, kind in (("key", str), ("sha256", str), ("visible_chars", int)):
            # type() and not isinstance(): True is an int.
            if type(source.get(field)) is not kind:
                raise ValueError(f"a source has no valid {field}")


def load_previous_body(path: Path | None) -> dict[str, object] | None:
    """Return the state saved in an issue body, or None when it holds none.

    A state that is there but cannot be read, or lacks a field, raises: taken
    for a first run, it would switch off the check on the page's length.
    """
    if path is None or not path.exists():
        return None
    body = path.read_text(encoding="utf-8")
    if not _STATE_START.search(body):
        return None
    match = re.search(_STATE_START.pattern + r"\s*(\{.*?\})\s*-->", body)
    try:
        state = json.loads(match.group(1) if match else "")
        _require_state_shape(state)
    except ValueError as error:  # JSONDecodeError is one too.
        raise RuntimeError(
            f"the state saved in the watch issue cannot be read ({error}); keeping it as "
            "it is. Correct the hidden comment at the top of the issue (its edit history "
            "has the last good one), or delete the comment to start again."
        ) from error
    return state


def require_plausible(previous: dict[str, object] | None, current: dict[str, object]) -> None:
    """Raise when a page is empty or far shorter than last time.

    Raising ends the job before anything is written, so the issue keeps the
    last good fingerprint and the page is compared with it again next week.
    """
    last_length = {
        source.get("key"): source.get("visible_chars")
        for source in (previous or {}).get("sources") or []
        if isinstance(source, dict)
    }
    for source in current["sources"]:  # type: ignore[index]
        length = source["visible_chars"]
        if not length:
            raise RuntimeError(f"{source['url']} has no visible text; keeping the last state")
        last = last_length.get(source["key"])
        if isinstance(last, int) and length < last * MIN_SHARE_OF_LAST_LENGTH:
            raise RuntimeError(
                f"{source['url']} has {length} visible characters, down from {last}; "
                "keeping the last state. If the page really is this short now, set "
                "visible_chars to 0 in the hidden state of the watch issue and run again."
            )


def changed_sources(previous: dict[str, object] | None, current: dict[str, object]) -> list[dict[str, str]]:
    if previous is None:
        return [source for source in current["sources"]]  # type: ignore[index]
    old = {
        source["key"]: source["sha256"]
        for source in previous.get("sources", [])  # type: ignore[union-attr]
        if isinstance(source, dict) and "key" in source and "sha256" in source
    }
    return [
        source
        for source in current["sources"]  # type: ignore[index]
        if old.get(source["key"]) != source["sha256"]  # type: ignore[index]
    ]


def render_report(snapshot: dict[str, object], changed: Iterable[dict[str, str]]) -> str:
    changed = list(changed)
    state = json.dumps(snapshot, sort_keys=True, separators=(",", ":"))
    lines = [
        "<!-- source-watch-state: " + state + " -->",
        "# Dive-site source update detected",
        "",
        "The scheduled source watcher found a changed catalogue page. This is a review signal, not an automatic data import.",
        "",
        "The watched page lists cave names only. A cave that closes, or whose position or depth is corrected, does not raise this alert: check the pages of the caves the catalogue ships as well.",
        "",
        "Changed source(s):",
        "",
    ]
    for source in changed:
        lines.append(f"- [{source['name']}]({source['url']}) (`sha256:{source['sha256'][:12]}…`)")
    lines.extend(
        [
            "",
            "Next steps:",
            "",
            "1. Review the changed source and identify additions, removals, aliases, or changed access details.",
            "2. Add or update the evidence in [submersion-app/site-catalogue](https://github.com/submersion-app/site-catalogue), following its research and review rules.",
            f"3. Publish a catalogue release. The scheduled [site catalogue intake workflow]({INTAKE_WORKFLOW}) will open a draft app PR for that release.",
            "",
            f"Last checked: `{snapshot['checked_at']}`.",
        ]
    )
    return "\n".join(lines) + "\n"


def parse_args(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument("--previous-body", type=Path)
    parser.add_argument("--report", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv or sys.argv[1:])
    documents = {key: fetch(url) for key, _name, url in SOURCES}
    snapshot = make_snapshot(
        documents, datetime.now(UTC).replace(microsecond=0).isoformat().replace("+00:00", "Z")
    )
    previous = load_previous_body(args.previous_body)
    require_plausible(previous, snapshot)
    changed = changed_sources(previous, snapshot)
    args.report.write_text(render_report(snapshot, changed), encoding="utf-8")
    args.output.write_text(
        json.dumps({"changed": bool(changed), "snapshot": snapshot}, indent=2) + "\n",
        encoding="utf-8",
    )
    print(f"changed={bool(changed)}")
    if changed:
        print("changed_sources=" + ",".join(source["key"] for source in changed))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
