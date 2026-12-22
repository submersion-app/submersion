#!/usr/bin/env python3
"""Detect changes to the OpenCaves source used by the catalogue.

The site-catalogue repository owns the researched records and their review
process. This small watcher does not copy source text into the app. It keeps a
stable fingerprint of the public catalogue page so a maintainer gets one
review issue when OpenCaves changes, after which the normal
site-catalogue release intake can take the approved result into the app.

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


def load_previous_body(path: Path | None) -> dict[str, object] | None:
    if path is None or not path.exists():
        return None
    body = path.read_text(encoding="utf-8")
    match = re.search(r"<!--\s*%s\s*(\{.*?\})\s*-->" % re.escape(STATE_MARKER), body)
    if not match:
        return None
    try:
        value = json.loads(match.group(1))
    except json.JSONDecodeError:
        return None
    return value if isinstance(value, dict) else None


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
            "3. Publish a catalogue release. The scheduled [site catalogue intake workflow](../../actions/workflows/site-catalogue-release.yml) will open a draft app PR for that release.",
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
    changed = changed_sources(load_previous_body(args.previous_body), snapshot)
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
