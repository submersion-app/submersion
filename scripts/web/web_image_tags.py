#!/usr/bin/env python3
"""Chooses the tags for the published web app image (issue #4164).

`.github/workflows/publish-web-image.yml` publishes each stable release's
web bundle as `ghcr.io/submersion-app/submersion-web`. A release always gets
its own full version as a tag. The short version and `latest` move only when
the release is the one GitHub marks Latest, so publishing an older release
again by hand never takes anyone back to it: an older app cannot open a
library a newer one has already upgraded in the visitor's browser.

Usage: web_image_tags.py RELEASE_TAG LATEST_TAG
LATEST_TAG may be empty when no release is marked Latest.
Prints one tag per line; prints an ::error:: annotation and exits 1 for a
tag that is not a stable release's.
"""

import re
import sys

# ASCII digits only: \d also matches digits no registry accepts in a tag.
_STABLE_TAG = re.compile(r"v([0-9]+\.[0-9]+\.[0-9]+)(?:\.[0-9]+)?")


class TagError(Exception):
    """The tag does not name a stable release; the message says so."""


def image_tags(release_tag, latest_tag):
    """The image tags for `release_tag`, the full version first."""
    match = _STABLE_TAG.fullmatch(release_tag)
    if match is None:
        raise TagError(
            f"{release_tag!r} is not a stable release tag such as "
            "v1.8.9.10100; only stable releases get an image"
        )
    tags = [release_tag[1:]]
    if release_tag == latest_tag:
        short = match.group(1)
        if short not in tags:
            tags.append(short)
        tags.append("latest")
    return tags


def main(argv):
    if len(argv) != 2:
        print("usage: web_image_tags.py RELEASE_TAG LATEST_TAG", file=sys.stderr)
        return 2
    try:
        tags = image_tags(*argv)
    except TagError as error:
        print(f"::error::{error}", file=sys.stderr)
        return 1
    print("\n".join(tags))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
