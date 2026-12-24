#!/usr/bin/env python3
"""Chooses the tags for the published web app image (issue #4164).

`.github/workflows/publish-web-image.yml` publishes each stable release's
web bundle as `ghcr.io/submersion-app/submersion-web`. A release always gets
its own full version as a tag. The short version and `latest` move only when
the release is the one GitHub marks Latest and no stable release is newer, so
publishing an older release never takes anyone back to it: an older app
cannot open a library a newer one has already upgraded in the visitor's
browser. The mark alone is not enough, since promote.yml puts it on whatever
it promotes and GitHub on any new release, older version or not. A release
tagged without a build number (v1.8.9) has only the short version for a tag,
so it is refused once a newer build of that version is out. So is a release
that is not among the published stable ones: a pre-release or a draft can carry
a tag that looks stable.

Usage: web_image_tags.py RELEASE_TAG LATEST_TAG STABLE_TAG...
LATEST_TAG may be empty when no release is marked Latest. The STABLE_TAGs are
every published stable release's; one that is not a version is passed over.
Prints one tag per line, with a ::warning:: on stderr when the release marked
Latest is not the newest; prints an ::error:: annotation and exits 1 for a
release that cannot be published.
"""

import re
import sys

# ASCII digits only: \d also matches digits no registry accepts in a tag.
_STABLE_TAG = re.compile(r"v([0-9]+\.[0-9]+\.[0-9]+)(?:\.[0-9]+)?")


class TagError(Exception):
    """The release cannot be published; the message says why."""


def _version(tag):
    """The numbers in a stable release's tag, or None for any other tag."""
    if _STABLE_TAG.fullmatch(tag) is None:
        return None
    return tuple(int(part) for part in tag[1:].split("."))


def newer_release(release_tag, stable_tags):
    """The newest of `stable_tags` if it is newer than `release_tag`, or None."""
    newest = max(filter(_version, stable_tags), key=_version, default=release_tag)
    return newest if _version(newest) > _version(release_tag) else None


def image_tags(release_tag, latest_tag, stable_tags):
    """The image tags for `release_tag`, the full version first."""
    match = _STABLE_TAG.fullmatch(release_tag)
    if match is None:
        raise TagError(
            f"{release_tag!r} is not a stable release tag such as "
            "v1.8.9.10100; only stable releases get an image"
        )
    if release_tag not in stable_tags:
        raise TagError(
            f"{release_tag} is not a published stable release: it is a "
            "pre-release, a draft, or has no release at all"
        )
    short = match.group(1)
    tags = [release_tag[1:]]
    if short in tags:
        builds = [tag for tag in stable_tags if tag.startswith(f"v{short}.")]
        newer = newer_release(release_tag, builds)
        if newer is not None:
            raise TagError(
                f"{release_tag} has no build number, so its only image tag would "
                f"be `{short}`, and that must not go back from the newer {newer}"
            )
    if release_tag == latest_tag and newer_release(release_tag, stable_tags) is None:
        if short not in tags:
            tags.append(short)
        tags.append("latest")
    return tags


def main(argv):
    if len(argv) < 3:
        print(
            "usage: web_image_tags.py RELEASE_TAG LATEST_TAG STABLE_TAG...",
            file=sys.stderr,
        )
        return 2
    release_tag, latest_tag, *stable_tags = argv
    try:
        tags = image_tags(release_tag, latest_tag, stable_tags)
    except TagError as error:
        print(f"::error::{error}", file=sys.stderr)
        return 1
    newer = newer_release(release_tag, stable_tags)
    if release_tag == latest_tag and newer is not None:
        print(
            f"::warning::{release_tag} is marked Latest but {newer} is newer, so "
            "the image's `latest` and short version tags stay where they are; "
            "an older app cannot open a library a newer one has upgraded.",
            file=sys.stderr,
        )
    print("\n".join(tags))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
