#!/usr/bin/env python3
"""Unit tests for web_image_tags.py."""

import contextlib
import importlib.util
import io
import os
import unittest

_HERE = os.path.dirname(os.path.abspath(__file__))
_spec = importlib.util.spec_from_file_location(
    "web_image_tags", os.path.join(_HERE, "web_image_tags.py")
)
web_image_tags = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(web_image_tags)


class ImageTagsTest(unittest.TestCase):
    def test_the_latest_release_moves_the_short_tag_and_latest(self):
        self.assertEqual(
            web_image_tags.image_tags("v1.8.9.10100", "v1.8.9.10100"),
            ["1.8.9.10100", "1.8.9", "latest"],
        )

    def test_an_older_release_gets_only_its_own_tag(self):
        self.assertEqual(
            web_image_tags.image_tags("v1.8.8.10056", "v1.8.9.10100"),
            ["1.8.8.10056"],
        )

    def test_a_tag_without_a_build_number_is_listed_once(self):
        self.assertEqual(
            web_image_tags.image_tags("v1.8.9", "v1.8.9"), ["1.8.9", "latest"]
        )

    def test_an_unknown_latest_release_moves_nothing(self):
        self.assertEqual(
            web_image_tags.image_tags("v1.8.9.10100", ""), ["1.8.9.10100"]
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
                    web_image_tags.image_tags(tag, "v1.8.9.10100")


class MainTest(unittest.TestCase):
    def _run(self, *argv):
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            code = web_image_tags.main(list(argv))
        return code, out.getvalue(), err.getvalue()

    def test_prints_one_tag_per_line(self):
        code, out, err = self._run("v1.8.9.10100", "v1.8.9.10100")
        self.assertEqual((code, err), (0, ""))
        self.assertEqual(out, "1.8.9.10100\n1.8.9\nlatest\n")

    def test_a_refused_tag_is_an_annotation_and_prints_no_tags(self):
        code, out, err = self._run("v1.8.9-beta.1", "v1.8.9.10100")
        self.assertEqual((code, out), (1, ""))
        self.assertTrue(err.startswith("::error::"), err)
        self.assertIn("v1.8.9-beta.1", err)


if __name__ == "__main__":
    unittest.main()
