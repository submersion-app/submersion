#!/usr/bin/env python3
"""Unit tests for pull_image.py."""

import contextlib
import importlib.util
import io
import os
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

_HERE = os.path.dirname(os.path.abspath(__file__))


def _load(name):
    spec = importlib.util.spec_from_file_location(
        name, os.path.join(_HERE, f"{name}.py")
    )
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


puller = _load("pull_image")

IMAGE = "pgsty/minio:RELEASE.2026@sha256:" + "a" * 64
MIRROR = f"mirror.gcr.io/{IMAGE}"
HUB = f"docker.io/{IMAGE}"


class PullImageTest(unittest.TestCase):
    def setUp(self):
        self.pulled, self.slept = [], []

    def _main(self, image, answers):
        """Run main with docker answering each pull from answers, in order."""
        answers = iter(answers)

        def pull(reference):
            self.pulled.append(reference)
            return next(answers)

        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            code = puller.main([image], pull=pull, sleep=self.slept.append)
        return code, out.getvalue(), err.getvalue()

    def test_the_mirror_is_asked_first(self):
        code, out, _ = self._main(IMAGE, [True])
        self.assertEqual((code, out), (0, f"{MIRROR}\n"))
        self.assertEqual(self.pulled, [MIRROR])
        self.assertEqual(self.slept, [])

    def test_a_brief_refusal_is_retried(self):
        code, out, _ = self._main(IMAGE, [False, True])
        self.assertEqual((code, out), (0, f"{MIRROR}\n"))
        self.assertEqual(self.pulled, [MIRROR, MIRROR])
        self.assertEqual(self.slept, [10])

    def test_docker_hub_serves_what_the_mirror_does_not(self):
        code, out, _ = self._main(IMAGE, [False, False, False, True])
        self.assertEqual((code, out), (0, f"{HUB}\n"))
        self.assertEqual(self.pulled, [MIRROR] * 3 + [HUB])
        self.assertEqual(self.slept, [10, 20])

    def test_no_registry_answering_fails_and_prints_no_reference(self):
        code, out, err = self._main(IMAGE, [False] * 6)
        self.assertEqual((code, out), (1, ""))
        self.assertIn(f"::error::no registry could serve {IMAGE}", err)

    def test_an_image_without_a_digest_is_refused(self):
        code, out, err = self._main("pgsty/minio:latest", [])
        self.assertEqual((code, out), (2, ""))
        self.assertEqual(self.pulled, [])
        self.assertIn("digest", err)

    def test_docker_prints_beside_the_reference_not_into_it(self):
        # The workflow takes all of stdout for the image to run.
        with tempfile.TemporaryDirectory() as folder:
            docker = os.path.join(folder, "docker")
            with open(docker, "w", encoding="utf-8") as fh:
                fh.write('#!/bin/sh\necho "docker says $*"\n')
            os.chmod(docker, 0o755)
            path = os.pathsep.join([folder, os.environ["PATH"]])
            ran = subprocess.run(
                [sys.executable, os.path.join(_HERE, "pull_image.py"), IMAGE],
                env={**os.environ, "PATH": path},
                capture_output=True,
                text=True,
                check=False,
            )
        self.assertEqual((ran.returncode, ran.stdout), (0, f"{MIRROR}\n"))
        self.assertIn(f"docker says pull --quiet {MIRROR}", ran.stderr)

    def test_a_pull_worked_only_if_docker_says_so(self):
        for code, worked in ((0, True), (125, False)):
            with mock.patch.object(puller.subprocess, "run") as run:
                run.return_value.returncode = code
                self.assertEqual(puller.docker_pull(MIRROR), worked)


if __name__ == "__main__":
    unittest.main()
