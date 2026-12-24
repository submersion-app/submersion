#!/usr/bin/env python3
"""Unit tests for web_image_tags.py."""

import contextlib
import importlib.util
import io
import os
import runpy
import unittest
from unittest import mock

_HERE = os.path.dirname(os.path.abspath(__file__))
_spec = importlib.util.spec_from_file_location(
    "web_image_tags", os.path.join(_HERE, "web_image_tags.py")
)
web_image_tags = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(web_image_tags)


# What `gh release list` gives for this repository: newest first, with a
# release that is not a version among them.
STABLE = ("v1.8.9.10100", "v1.8.8.10056", "demo-data", "v1.8.7.9898")


class ImageTagsTest(unittest.TestCase):
    def test_the_latest_release_moves_the_short_tag_and_latest(self):
        self.assertEqual(
            web_image_tags.image_tags("v1.8.9.10100", "v1.8.9.10100", STABLE),
            ["1.8.9.10100", "1.8.9", "latest"],
        )

    def test_an_older_release_gets_only_its_own_tag(self):
        self.assertEqual(
            web_image_tags.image_tags("v1.8.8.10056", "v1.8.9.10100", STABLE),
            ["1.8.8.10056"],
        )

    def test_an_older_release_marked_latest_moves_nothing(self):
        # promote.yml marks whatever it promotes Latest, and GitHub does the
        # same for a tag pushed by hand, so the mark alone does not mean newest.
        for tag in ("v1.8.9.10050", "v1.7.11.8300"):
            with self.subTest(tag=tag):
                self.assertEqual(
                    web_image_tags.image_tags(tag, tag, (tag, *STABLE)), [tag[1:]]
                )

    def test_versions_compare_as_numbers(self):
        self.assertEqual(
            web_image_tags.image_tags(
                "v1.10.0.11000", "v1.10.0.11000", ("v1.9.0.10900", "v1.10.0.11000")
            ),
            ["1.10.0.11000", "1.10.0", "latest"],
        )

    def test_a_tag_without_a_build_number_is_listed_once(self):
        self.assertEqual(
            web_image_tags.image_tags("v1.8.9", "v1.8.9", ("v1.8.9", "v1.8.8.10056")),
            ["1.8.9", "latest"],
        )

    def test_a_tag_without_a_build_number_never_takes_the_short_tag_back(self):
        # Its full version is the short tag itself, which already names the
        # newer build, so there is no tag left to publish it under.
        for latest in ("v1.8.9", "v1.8.9.10100", ""):
            with self.subTest(latest=latest):
                with self.assertRaisesRegex(
                    web_image_tags.TagError, r"v1\.8\.9\.10100"
                ):
                    web_image_tags.image_tags("v1.8.9", latest, ("v1.8.9", *STABLE))

    def test_a_tag_without_a_build_number_is_published_beside_newer_versions(self):
        self.assertEqual(
            web_image_tags.image_tags("v1.8.6", "v1.8.9.10100", ("v1.8.6", *STABLE)),
            ["1.8.6"],
        )

    def test_an_unknown_latest_release_moves_nothing(self):
        self.assertEqual(
            web_image_tags.image_tags("v1.8.9.10100", "", STABLE), ["1.8.9.10100"]
        )

    def test_anything_but_a_stable_release_tag_is_refused(self):
        for tag in (
            "v1.8.9-beta.1",
            "1.8.9.10100",
            "v1.8",
            "v1.8.9.10100\nlatest",
            "v1.8.9.10100\n",
            "v1.8.\u0669",
            "",
        ):
            with self.subTest(tag=tag):
                with self.assertRaises(web_image_tags.TagError):
                    web_image_tags.image_tags(tag, "v1.8.9.10100", STABLE)

    def test_a_release_that_is_not_a_published_stable_one_is_refused(self):
        # A pre-release or a draft can carry a tag that looks stable. The list
        # leaves both out, and a tag with no release at all.
        for tag, latest in (
            ("v1.8.10.10200", "v1.8.9.10100"),
            ("v1.8.10.10200", "v1.8.10.10200"),
            ("v1.8.6", ""),
        ):
            with self.subTest(tag=tag, latest=latest):
                with self.assertRaisesRegex(
                    web_image_tags.TagError, "not a published stable release"
                ):
                    web_image_tags.image_tags(tag, latest, STABLE)


class MainTest(unittest.TestCase):
    def _run(self, *argv):
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            code = web_image_tags.main(list(argv))
        return code, out.getvalue(), err.getvalue()

    def test_prints_one_tag_per_line(self):
        code, out, err = self._run("v1.8.9.10100", "v1.8.9.10100", *STABLE)
        self.assertEqual((code, err), (0, ""))
        self.assertEqual(out, "1.8.9.10100\n1.8.9\nlatest\n")

    def test_a_refused_tag_is_an_annotation_and_prints_no_tags(self):
        code, out, err = self._run("v1.8.9-beta.1", "v1.8.9.10100", *STABLE)
        self.assertEqual((code, out), (1, ""))
        self.assertTrue(err.startswith("::error::"), err)
        self.assertIn("v1.8.9-beta.1", err)

    def test_an_older_release_marked_latest_says_why_latest_stays(self):
        tag = "v1.8.9.10050"
        code, out, err = self._run(tag, tag, tag, *STABLE)
        self.assertEqual((code, out), (0, "1.8.9.10050\n"))
        self.assertTrue(err.startswith("::warning::"), err)
        self.assertIn("v1.8.9.10100", err)

    def test_republishing_an_older_release_is_no_warning(self):
        code, out, err = self._run("v1.8.8.10056", "v1.8.9.10100", *STABLE)
        self.assertEqual((code, out, err), (0, "1.8.8.10056\n", ""))

    def test_a_wrong_number_of_arguments_prints_the_usage(self):
        # Without the list of releases nothing can be compared, so it is a
        # wrong call and not a release that happens to be the newest.
        for argv in ((), ("v1.8.9.10100",), ("v1.8.9.10100", "v1.8.9.10100")):
            with self.subTest(argv=argv):
                code, out, err = self._run(*argv)
                self.assertEqual((code, out), (2, ""))
                self.assertTrue(err.startswith("usage: "), err)

    def test_run_as_a_script_it_exits_with_the_result(self):
        # The workflow stops on this exit code, so a refused tag must not
        # leave the script with 0.
        script = os.path.join(_HERE, "web_image_tags.py")
        err = io.StringIO()
        with mock.patch("sys.argv", [script, "v1.8.9-beta.1", "", *STABLE]):
            with contextlib.redirect_stderr(err):
                with self.assertRaises(SystemExit) as exit_:
                    runpy.run_path(script, run_name="__main__")
        self.assertEqual(exit_.exception.code, 1)
        self.assertTrue(err.getvalue().startswith("::error::"), err.getvalue())


if __name__ == "__main__":
    unittest.main()
