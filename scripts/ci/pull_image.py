#!/usr/bin/env python3
"""Pull a pinned Docker Hub image, from a mirror before Docker Hub itself.

Docker Hub limits anonymous pulls per IP, and GitHub-hosted runners share
IPs. It also puts a bot check in front of some of them: on PR #6113 it
answered the MinIO pull with an HTML challenge page, so Web Smoke failed
before any browser started, while the same pull worked in another job of
the same run. mirror.gcr.io, Google's cache of Docker Hub, is asked first
and Docker Hub second, each three times with a pause in between.

The image has to be pinned by digest. Docker checks what it pulled against
that digest, so the choice of registry cannot change what runs.

The reference that pulled is the only thing printed to stdout, for
`docker run`; docker's own output and the progress lines go to stderr.

Usage: image="$(python3 scripts/ci/pull_image.py name:tag@sha256:...)"
"""

import re
import subprocess
import sys
import time

REGISTRIES = ("mirror.gcr.io", "docker.io")
ATTEMPTS = 3
_PINNED = re.compile(r"@sha256:[0-9a-f]{64}$")


def docker_pull(reference):
    """Pull reference and return whether it worked."""
    command = ["docker", "pull", "--quiet", reference]
    return subprocess.run(command, stdout=sys.stderr, check=False).returncode == 0


def pull_first(image, pull, sleep):
    """Return the first registry's reference that pulls, or None."""
    for registry in REGISTRIES:
        reference = f"{registry}/{image}"
        for attempt in range(1, ATTEMPTS + 1):
            if pull(reference):
                return reference
            print(
                f"pull of {reference} failed (attempt {attempt}/{ATTEMPTS})",
                file=sys.stderr,
            )
            if attempt < ATTEMPTS:
                sleep(10 * attempt)
    return None


def main(argv, pull=docker_pull, sleep=time.sleep):
    if len(argv) != 1 or not _PINNED.search(argv[0]):
        print("::error::name one image pinned by its sha256 digest", file=sys.stderr)
        return 2
    reference = pull_first(argv[0], pull, sleep)
    if reference is None:
        print(f"::error::no registry could serve {argv[0]}", file=sys.stderr)
        return 1
    print(reference)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
